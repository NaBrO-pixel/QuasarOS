// emulator.cpu.guest: native execution of guest x86_64 code
// (docs/ARCHITECTURE.md §2, docs/CPU_AND_MEMORY.md).
//
// Guest code runs on the host CPU, in this process, on a guest stack. A
// call enters it through quasar_guest_call (below), which saves the host's
// callee-saved registers and stack pointer in a Frame and switches stacks.
// The guest returns normally, or it faults: then the fault handler records
// the fault in the Frame and resumes the thread at quasar_guest_exit, which
// restores the host stack. Quasar itself is never left in a broken state
// by a guest fault.
//
// Faults are attributed to the guest only when the faulting instruction is
// in guest memory (or in __PAGEZERO, a jump through a NULL pointer). Any
// other fault is Quasar's own and takes the default action.
@mode(kernel) module emulator.cpu.guest;
import core.ffi;
import emulator.core.error;
import emulator.memory.regions;
import emulator.memory.space;

// The Frame layout is shared with the assembly: host_rsp at offset 0.
//
// u64 quasar_guest_call(u64 entry, const u64* args, u64 stack_top, Frame* frame)
// saves rbp, rbx, r12-r15 and the host rsp, switches to the guest stack,
// loads the six argument registers and calls entry (rax and rbp zeroed).
// quasar_guest_exit is reached by the guest's return, or with rip set
// there by the fault handler (r12 = frame, rax = 0); it restores the host
// stack and registers and returns to the caller of quasar_guest_call.
asm(".text\n.globl quasar_guest_call\n.type quasar_guest_call, @function\nquasar_guest_call:\n  push %rbp\n  push %rbx\n  push %r12\n  push %r13\n  push %r14\n  push %r15\n  mov %rcx, %r12\n  mov %rsp, (%r12)\n  mov %rdi, %r11\n  mov %rsi, %rax\n  mov %rdx, %rsp\n  mov (%rax), %rdi\n  mov 8(%rax), %rsi\n  mov 16(%rax), %rdx\n  mov 24(%rax), %rcx\n  mov 32(%rax), %r8\n  mov 40(%rax), %r9\n  xor %eax, %eax\n  xor %ebp, %ebp\n  call *%r11\n.globl quasar_guest_exit\nquasar_guest_exit:\n  mov (%r12), %rsp\n  pop %r15\n  pop %r14\n  pop %r13\n  pop %r12\n  pop %rbx\n  pop %rbp\n  ret\n.size quasar_guest_call, . - quasar_guest_call\n.globl quasar_guest_leave\n.type quasar_guest_leave, @function\nquasar_guest_leave:\n  mov %rdi, %r12\n  mov %rsi, %rax\n  jmp quasar_guest_exit\n.size quasar_guest_leave, . - quasar_guest_leave\n");

extern "C" {
    u64 quasar_guest_call(u64 entry, const u64* args, u64 stack_top, Frame* frame);
    void quasar_guest_leave(Frame* frame, u64 value);
    static u8 quasar_guest_exit;
    c_int sigaction(c_int sig, const c_void* act, c_void* old);
    c_int sigaltstack(const stack_t* ss, stack_t* old);
    c_void* mmap(c_void* addr, usize len, c_int prot, c_int flags, c_int fd, i64 off);
    c_long syscall(c_long nr, ...);
    c_int* __errno_location();
}

i32 last_errno() { unsafe { return i32(*__errno_location()); } }

struct sigaction_t {
    @callconv(c) void fn(c_int, c_void*, c_void*) handler;
    u64[16] mask;
    c_int flags;
    u64 restorer;
}
// The same layout with the handler as an integer, for SIG_DFL (0), which a
// function-pointer field cannot hold.
struct sigaction_raw { u64 handler; u64[16] mask; c_int flags; u64 restorer; }
struct stack_t { c_void* sp; c_int flags; usize size; }

unsafe c_int set_action(c_int sig, const sigaction_t* sa) {
    return sigaction(sig, ptr_from_addr::<c_void>(addr(sa)), null);
}

void reset_default(c_int sig) {
    sigaction_raw dfl = sigaction_raw{.handler = 0, .mask = {}, .flags = 0, .restorer = 0};
    unsafe { sigaction(sig, ptr_from_addr::<c_void>(addr(&dfl)), null); }
}

public struct Frame {
    u64 host_rsp;          // offset 0: written by quasar_guest_call
    public i32 signal;     // 0: the guest returned
    public i32 code;       // si_code
    public u64 addr;       // si_addr: the faulting data address (SIGSEGV, SIGBUS)
    public u64 rip;
    public u64 rsp;
}

// A guest fault: the signal and where it happened.
public struct Fault {
    public i32 signal;
    public i32 code;
    public u64 addr;
    public u64 rip;
    public u64 rsp;
}

public str<'static> signal_name(i32 s) {
    switch (s) {
        case 4: return "SIGILL";
        case 5: return "SIGTRAP";
        case 7: return "SIGBUS";
        case 8: return "SIGFPE";
        case 11: return "SIGSEGV";
    }
    return "signal";
}

public constexpr i32 SIGILL = 4;
public constexpr i32 SIGTRAP = 5;
public constexpr i32 SIGBUS = 7;
public constexpr i32 SIGFPE = 8;
public constexpr i32 SIGSEGV = 11;

constexpr c_int SA_SIGINFO = 4;
constexpr c_int SA_ONSTACK = 0x08000000;
// The alternate signal stack also runs the Darwin system-call dispatcher
// (cpu.trap's SIGSYS handler), which may map memory through memory.space;
// unoptimised builds need well over 64 KiB for that. Pages that are never
// touched cost nothing.
constexpr usize ALT_STACK = 1024 * 1024;

// ucontext_t on x86_64 glibc: mcontext's gregs start at offset 40; each
// is 8 bytes. Register indices from <sys/ucontext.h>.
constexpr usize GREGS = 40;
public constexpr usize REG_R8 = 0;
public constexpr usize REG_R9 = 1;
public constexpr usize REG_R10 = 2;
public constexpr usize REG_R12 = 4;
public constexpr usize REG_RDI = 8;
public constexpr usize REG_RSI = 9;
public constexpr usize REG_RDX = 12;
public constexpr usize REG_RAX = 13;
public constexpr usize REG_RSP = 15;
public constexpr usize REG_RIP = 16;
public constexpr usize REG_EFL = 17;

// Register i of a signal handler's ucontext.
public unsafe u64* greg(c_void* uctx, usize i) {
    return ptr_from_addr::<u64>(addr(uctx) + GREGS + 8 * i);
}

// The innermost active guest call on this thread, or null.
@thread_local static Frame* CURRENT = null;
@thread_local static bool ALT_READY = false;
static bool INSTALLED = false;

// Whether rip is guest code: inside a guest region, or in __PAGEZERO
// (a call through a NULL or small pointer).
bool guest_rip(u64 rip) {
    if (rip < space.PAGEZERO_END) return true;
    if (space.lookup(rip) is some(r)) return true;
    return false;
}

extern "C" void quasar_guest_fault(c_int sig, c_void* info, c_void* uctx) {
    unsafe {
        Frame* f = CURRENT;
        u64 rip = *greg(uctx, REG_RIP);
        if (f == null || !guest_rip(rip)) {
            // Quasar's own fault: restore the default action; returning
            // re-executes the instruction, which then ends the process with
            // the usual signal (and core dump).
            reset_default(sig);
            return;
        }
        f->signal = i32(sig);
        f->code = *ptr_from_addr::<i32>(addr(info) + 8);
        f->addr = *ptr_from_addr::<u64>(addr(info) + 16);
        f->rip = rip;
        f->rsp = *greg(uctx, REG_RSP);
        *greg(uctx, REG_RIP) = u64(addr(&quasar_guest_exit));
        *greg(uctx, REG_R12) = u64(addr(f));
        *greg(uctx, REG_RAX) = 0;
    }
}

// Installs the guest fault handlers for SIGSEGV, SIGBUS, SIGILL, SIGFPE and
// SIGTRAP, process-wide. Idempotent.
public result<void, error.Error> install() {
    unsafe {
        if (INSTALLED) return ok();
        i32[5] sigs = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP};
        for (usize i = 0; i < 5; i++) {
            sigaction_t sa = sigaction_t{.handler = quasar_guest_fault, .mask = {}, .flags = SA_SIGINFO | SA_ONSTACK, .restorer = 0};
            if (set_action(c_int(sigs[i]), &sa) != 0) {
                return err(error.os(last_errno(), "sigaction({})", signal_name(sigs[i])));
            }
        }
        INSTALLED = true;
    }
    return ok();
}

// Gives this thread an alternate signal stack, so that a fault on a bad
// guest stack (an overflow into its guard page) can still be handled.
// Idempotent per thread; the stack is host memory and is never freed.
public result<void, error.Error> prepare_thread() {
    unsafe {
        if (ALT_READY) return ok();
        c_void* p = mmap(null, ALT_STACK, 3, 0x22, -1, 0);
        if (addr(p) == ~usize(0)) return err(error.os(last_errno(), "mmap of a signal stack"));
        stack_t ss = stack_t{p, 0, ALT_STACK};
        if (sigaltstack(&ss, null) != 0) return err(error.os(last_errno(), "sigaltstack"));
        ALT_READY = true;
    }
    return ok();
}

// Calls guest code at entry with up to six integer arguments (System V
// AMD64, as on macOS), on the guest stack whose top is stack_top. Returns
// the guest's rax, or the fault that ended the call. install() and
// prepare_thread() must have run.
public result<u64, Fault> call(u64 entry, const u64[6]& args, u64 stack_top) {
    if ((stack_top & 15) != 0) {
        return err(Fault{0, 0, stack_top, entry, stack_top});
    }
    Frame f = Frame{.host_rsp = 0, .signal = 0, .code = 0, .addr = 0, .rip = 0, .rsp = 0};
    unsafe {
        Frame* outer = CURRENT;
        CURRENT = &mut f;
        u64 v = quasar_guest_call(entry, &(*args)[0], stack_top, &mut f);
        CURRENT = outer;
        if (f.signal != 0) return err(Fault{f.signal, f.code, f.addr, f.rip, f.rsp});
        return ok(v);
    }
}

// True while this thread is inside guest.call.
public bool in_guest() { unsafe { return CURRENT != null; } }

// Ends the innermost guest.call on this thread as if the guest had
// returned value (pthread_exit). The host frames between are abandoned;
// they belong to C-convention shims that hold no resources. Returns only
// when this thread is not running guest code.
public void leave(u64 value) {
    unsafe {
        Frame* f = CURRENT;
        if (f == null) return;
        quasar_guest_leave(f, value);
    }
}

// ---- %gs: the guest thread's TSD base ----------------------------------------------

constexpr c_long SYS_arch_prctl = 158;
constexpr c_int ARCH_SET_GS = 0x1001;
constexpr c_int ARCH_GET_GS = 0x1004;

// Sets this thread's %gs base, which Darwin x86_64 code uses to reach its
// thread-specific data (TSD) slots. glibc uses %fs and never reads %gs.
public result<void, error.Error> set_gs_base(u64 base) {
    unsafe {
        if (syscall(SYS_arch_prctl, ARCH_SET_GS, base) != 0) return err(error.os(last_errno(), "arch_prctl(ARCH_SET_GS)"));
    }
    return ok();
}

public result<u64, error.Error> gs_base() {
    u64 v = 0;
    unsafe {
        if (syscall(SYS_arch_prctl, ARCH_GET_GS, addr(&mut v)) != 0) return err(error.os(last_errno(), "arch_prctl(ARCH_GET_GS)"));
    }
    return ok(v);
}
