// emulator.cpu.trap: catching the guest's raw Darwin system calls
// (docs/ARCHITECTURE.md §2.3, docs/CPU_AND_MEMORY.md).
//
// A seccomp filter makes every system call whose number is 0x1000000 or
// more (a Darwin class in bits 24 and up; never a valid Linux number) raise
// SIGSYS instead of reaching the kernel. The handler decodes the call from
// the interrupted registers, passes it to the dispatcher, and writes the
// result back the way XNU does: rax (and rdx) on success with the carry
// flag clear; a positive errno in rax with the carry flag set on failure.
// Linux-numbered system calls (glibc's) pass through untouched.
//
// Installing the filter cannot be undone for the process. Translating
// individual calls is Phase 5; until a dispatcher is set, every call
// fails with ENOSYS.
@mode(controlled) module emulator.cpu.trap;
import core.ffi;
import core.sync.{atomic, Ordering};
import emulator.core.error;
import emulator.cpu.guest;

extern "C" {
    c_int prctl(c_int op, u64 a, u64 b, u64 c, u64 d);
    c_long syscall(c_long nr, ...);
    c_int sigaction(c_int sig, const sigaction_t* act, sigaction_t* old);
    c_int* __errno_location();
}

i32 last_errno() { unsafe { return i32(*__errno_location()); } }

struct sigaction_t {
    @callconv(c) void fn(c_int, c_void*, c_void*) handler;
    u64[16] mask;
    c_int flags;
    u64 restorer;
}
struct sock_filter { u16 code; u8 jt; u8 jf; u32 k; }
struct sock_fprog { u16 len; const sock_filter* filter; }

// Darwin x86_64 system-call classes (the number's bits 24-31).
public constexpr u32 CLASS_MACH = 1;      // Mach traps
public constexpr u32 CLASS_BSD = 2;       // BSD system calls
public constexpr u32 CLASS_MACHDEP = 3;   // machine-dependent calls
public constexpr u32 CLASS_DIAG = 4;      // diagnostics calls
public constexpr u32 DARWIN_MIN = 0x1000000;

// Darwin's ENOSYS (Linux's is 38).
public constexpr u64 DARWIN_ENOSYS = 78;

public str<'static> class_name(u32 c) {
    switch (c) {
        case 1: return "Mach trap";
        case 2: return "BSD";
        case 3: return "machine-dependent";
        case 4: return "diagnostics";
    }
    return "unknown class";
}

// A trapped call: rax's class and number, and the six argument registers
// in Darwin's order (rdi, rsi, rdx, r10, r8, r9).
public struct Call {
    public u32 class;
    public u32 number;
    public u64[6] args;
    public u64 rip;   // the instruction after `syscall`
}

// What the call returns. failed: value is a (Darwin) errno.
public struct Reply {
    public u64 value;
    public u64 value2;   // rdx, for the calls that return two values
    public bool failed;
}

public Reply success(u64 v) { return Reply{v, 0, false}; }
public Reply failure(u64 errno) { return Reply{errno, 0, true}; }

static const atomic<u64> TRAPPED = {};
static const atomic<u64> UNHANDLED = {};
static const atomic<u64> LAST_UNHANDLED = {};
static bool INSTALLED = false;

// The dispatcher until one is set: every call fails with ENOSYS and is
// counted as unhandled.
public Reply no_dispatcher(const Call& c) {
    UNHANDLED.fetch_add(1, Ordering.relaxed);
    LAST_UNHANDLED.store((u64(c->class) << 24) | u64(c->number), Ordering.relaxed);
    return failure(DARWIN_ENOSYS);
}

static Reply fn(const Call&) DISPATCH = no_dispatcher;

// Sets the function every trapped call goes to (Phase 5's translation
// layer, or a test). It runs in the SIGSYS handler: it must be
// async-signal-safe.
public void set_dispatcher(Reply fn(const Call&) d) { unsafe { DISPATCH = d; } }
public void clear_dispatcher() { unsafe { DISPATCH = no_dispatcher; } }

public u64 trapped() { return TRAPPED.load(Ordering.relaxed); }
public u64 unhandled() { return UNHANDLED.load(Ordering.relaxed); }
// The full number (class and number) of the latest call nothing handled.
public u64 last_unhandled() { return LAST_UNHANDLED.load(Ordering.relaxed); }

constexpr i32 SYS_SECCOMP = 1;   // si_code of a seccomp SIGSYS
constexpr u64 CARRY = 1;

extern "C" void quasar_sigsys(c_int sig, c_void* info, c_void* uctx) {
    unsafe {
        if (*ptr_from_addr::<i32>(addr(info) + 8) != SYS_SECCOMP) return;
        // si_syscall: the int at offset 24.
        u32 nr = u32(*ptr_from_addr::<i32>(addr(info) + 24));
        TRAPPED.fetch_add(1, Ordering.relaxed);
        Call c = Call{
            .class = nr >> 24,
            .number = nr & 0xffffff,
            .args = {*guest.greg(uctx, guest.REG_RDI), *guest.greg(uctx, guest.REG_RSI), *guest.greg(uctx, guest.REG_RDX),
                     *guest.greg(uctx, guest.REG_R10), *guest.greg(uctx, guest.REG_R8), *guest.greg(uctx, guest.REG_R9)},
            .rip = *guest.greg(uctx, guest.REG_RIP),
        };
        Reply r = DISPATCH(&c);
        *guest.greg(uctx, guest.REG_RAX) = r.value;
        if (r.failed) {
            *guest.greg(uctx, guest.REG_EFL) = *guest.greg(uctx, guest.REG_EFL) | CARRY;
        } else {
            *guest.greg(uctx, guest.REG_RDX) = r.value2;
            *guest.greg(uctx, guest.REG_EFL) = *guest.greg(uctx, guest.REG_EFL) & ~CARRY;
        }
    }
}

constexpr c_int SIGSYS = 31;
constexpr c_int SA_SIGINFO = 4;
constexpr c_int SA_ONSTACK = 0x08000000;
constexpr c_int PR_SET_NO_NEW_PRIVS = 38;
constexpr c_long SYS_seccomp = 317;
constexpr u64 SECCOMP_SET_MODE_FILTER = 1;
constexpr u64 SECCOMP_FILTER_FLAG_TSYNC = 1;
constexpr u32 AUDIT_ARCH_X86_64 = 0xc000003e;

// Installs the SIGSYS handler and the filter on every thread of the
// process. Irreversible; idempotent.
public result<void, error.Error> install() {
    unsafe {
        if (INSTALLED) return ok();
        sigaction_t sa = sigaction_t{.handler = quasar_sigsys, .mask = {}, .flags = SA_SIGINFO | SA_ONSTACK, .restorer = 0};
        if (sigaction(SIGSYS, &sa, null) != 0) return err(error.os(last_errno(), "sigaction(SIGSYS)"));
        sock_filter[6] prog = {
            {0x20, 0, 0, 4},                    // A = seccomp_data.arch
            {0x15, 0, 3, AUDIT_ARCH_X86_64},    // x86_64 ? next : allow
            {0x20, 0, 0, 0},                    // A = seccomp_data.nr
            {0x35, 0, 1, DARWIN_MIN},           // nr >= 0x1000000 ? trap : allow
            {0x06, 0, 0, 0x00030000},           // SECCOMP_RET_TRAP
            {0x06, 0, 0, 0x7fff0000},           // SECCOMP_RET_ALLOW
        };
        sock_fprog fp = sock_fprog{6, &prog[0]};
        if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) return err(error.os(last_errno(), "prctl(PR_SET_NO_NEW_PRIVS)"));
        c_long r = syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, SECCOMP_FILTER_FLAG_TSYNC, addr(&fp));
        if (r != 0) {
            if (r > 0) return err(error.make(error.Kind.Unsupported, "seccomp: thread {} could not take the filter", r));
            return err(error.os(last_errno(), "seccomp(SECCOMP_SET_MODE_FILTER)"));
        }
        INSTALLED = true;
    }
    return ok();
}

public bool installed() { unsafe { return INSTALLED; } }
