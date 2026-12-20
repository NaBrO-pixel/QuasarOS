// emulator.system.host: facts about the Linux host and probes of the
// kernel facilities the execution strategy depends on
// (docs/ARCHITECTURE.md §2). Every probe performs the real operation; the
// ones that would change the process irreversibly (the seccomp filter) run
// in a forked child.
@mode(controlled) module emulator.system.host;
import core.ffi;
import core.num;
import alloc.string.{String};
import std.heap.{Heap};
import std.fs;
import std.io;
import emulator.core.text;
import emulator.core.error;

struct utsname {
    c_char[65] sysname; c_char[65] nodename; c_char[65] release;
    c_char[65] version; c_char[65] machine; c_char[65] domainname;
}

struct sock_filter { u16 code; u8 jt; u8 jf; u32 k; }
struct sock_fprog { u16 len; const sock_filter* filter; }

struct sigaction_t {
    @callconv(c) void fn(c_int, c_void*, c_void*) handler;
    u64[16] mask;
    c_int flags;
    u64 restorer;
}

extern "C" {
    c_int uname(utsname* u);
    c_char* getenv(const c_char* name);
    const c_char* gnu_get_libc_version();
    c_void* mmap(c_void* addr, usize len, c_int prot, c_int flags, c_int fd, i64 off);
    c_int munmap(c_void* addr, usize len);
    c_int prctl(c_int op, u64 a, u64 b, u64 c, u64 d);
    u64 getauxval(u64 type);
    c_long syscall(c_long nr, ...);
    c_void* dlopen(const c_char* name, c_int flags);
    c_void* dlsym(c_void* handle, const c_char* name);
    c_int dlclose(c_void* handle);
    c_int fork();
    c_int waitpid(c_int pid, c_int* status, c_int options);
    @noreturn void _exit(c_int status);
    c_int sigaction(c_int sig, const sigaction_t* act, sigaction_t* old);
    c_int* __errno_location();
    c_int personality(u64 persona);
    c_int execv(const c_char* path, const u64* argv);
    c_int open(const c_char* path, c_int flags, ...);
    i64 read(c_int fd, c_void* buf, usize n);
    c_int close(c_int fd);
}

i32 last_errno() { unsafe { return i32(*__errno_location()); } }

// ---- environment -------------------------------------------------------------------

// The environment variable name, when it is set.
public optional<str<'static>> env(str name) {
    u8[256] buf = {};
    if (ffi.to_cstr(name, &mut buf) is some(c)) {
        unsafe {
            c_char* v = getenv(c);
            if (v == null) return none;
            return some(ffi.to_str(v));
        }
    }
    return none;
}

// ---- identity ----------------------------------------------------------------------

public constexpr usize FIELD = 65;
public struct Uname { u8[65] sys; u8[65] rel; u8[65] mach; }

str field(const u8[65]& f) {
    str all = f;
    usize n = 0;
    while (n < all.len && all[n] != 0) n++;
    return all.sub(0, n);
}

impl Uname {
    public str sysname(const Self& self) { return field(&self->sys); }
    public str release(const Self& self) { return field(&self->rel); }
    public str machine(const Self& self) { return field(&self->mach); }
}

public result<Uname, error.Error> uname_info() {
    utsname u = {};
    Uname out = {};
    unsafe {
        if (uname(&mut u) != 0) return err(error.os(last_errno(), "uname"));
        for (usize i = 0; i < FIELD; i++) {
            out.sys[i] = u8(u.sysname[i]);
            out.rel[i] = u8(u.release[i]);
            out.mach[i] = u8(u.machine[i]);
        }
    }
    return ok(out);
}

public str<'static> glibc_version() { unsafe { return ffi.to_str(gnu_get_libc_version()); } }

public struct KernelVersion { public u32 major; public u32 minor; }

// "6.18.44-fc" -> 6.18; none when release does not start with N.N.
public optional<KernelVersion> parse_kernel_version(str release) {
    usize i = 0;
    u64 major = 0;
    u64 minor = 0;
    usize start = 0;
    while (i < release.len && release[i] >= '0' && release[i] <= '9') i++;
    if (i == start || i >= release.len || release[i] != '.') return none;
    if (num.parse_u64(release.sub(start, i)) is ok(v)) { major = v; } else { return none; }
    i++;
    start = i;
    while (i < release.len && release[i] >= '0' && release[i] <= '9') i++;
    if (i == start) return none;
    if (num.parse_u64(release.sub(start, i)) is ok(v)) { minor = v; } else { return none; }
    if (major > 0xffffffff || minor > 0xffffffff) return none;
    return some(KernelVersion{u32(major), u32(minor)});
}

public bool at_least(KernelVersion v, u32 major, u32 minor) {
    return v.major > major || (v.major == major && v.minor >= minor);
}

// ---- memory probes -----------------------------------------------------------------

constexpr c_int PROT_NONE = 0;
constexpr c_int PROT_RW = 3;
constexpr c_int MAP_PRIVATE_ANON = 0x22;
constexpr c_int MAP_NORESERVE = 0x4000;
constexpr c_int MAP_FIXED_NOREPLACE = 0x100000;

// Maps len bytes at exactly `at` (never replacing an existing mapping),
// writes and reads one byte when writable, then unmaps.
public result<void, error.Error> probe_fixed_map(u64 at, usize len, bool writable) {
    unsafe {
        c_int flags = MAP_PRIVATE_ANON | MAP_FIXED_NOREPLACE | (writable ? 0 : MAP_NORESERVE);
        c_void* p = mmap(ptr_from_addr::<c_void>(usize(at)), len, writable ? PROT_RW : PROT_NONE, flags, -1, 0);
        usize got = addr(p);
        if (got == ~usize(0)) return err(error.os(last_errno(), "mmap at 0x{:x}", at));
        if (got != usize(at)) {
            munmap(p, len);
            return err(error.make(error.Kind.Unsupported, "mmap at 0x{:x} returned 0x{:x} (kernel without MAP_FIXED_NOREPLACE)", at, got));
        }
        if (writable) {
            u8* b = ptr_cast::<u8*>(p);
            *b = 0x5a;
            bool same = *b == 0x5a;
            munmap(p, len);
            if (!same) return err(error.make(error.Kind.Internal, "memory at 0x{:x} did not keep a written byte", at));
            return ok();
        }
        munmap(p, len);
    }
    return ok();
}

// ---- fixed-address relaunch ----------------------------------------------------------
//
// Linux randomizes the top of the main-thread stack over about 16 GiB
// below 0x7ffffffff000; rarely (about once in 8000 runs) the stack VMA
// covers an address the guest layout needs at a fixed place (the commpage
// at 0x7fffffe00000). The remedy is the one setarch -R applies: turn on
// ADDR_NO_RANDOMIZE in the personality and execute this program again,
// which places the stack at its top-most position. The flag is inherited
// by the new image, so a second collision is reported, never looped on.

public constexpr u64 ADDR_NO_RANDOMIZE = 0x0040000;
constexpr u64 PERSONALITY_QUERY = 0xffffffff;
constexpr usize CMDLINE_MAX = 65536;
constexpr usize ARGS_MAX = 1024;

// The test hook QUASAR_TEST_FIXED_TAKEN: "random" reports the address
// taken while the layout is randomized, "always" reports it taken always.
bool hook_taken(bool randomized) {
    if (env("QUASAR_TEST_FIXED_TAKEN") is some(v)) {
        if (text.equals(v, "always")) return true;
        if (text.equals(v, "random")) return randomized;
    }
    return false;
}

// Makes sure the len bytes at the fixed address at are free before the
// layout is built. When they are taken and the layout is randomized, this
// program is executed again with randomization off (the call returns only
// if that fails); when randomization is already off, the error names the
// region.
public result<void, error.Error> ensure_fixed_free(u64 at, usize len, str what) {
    c_int now = 0;
    unsafe { now = personality(PERSONALITY_QUERY); }
    u64 cur = now < 0 ? 0 : u64(now);
    bool randomized = (cur & ADDR_NO_RANDOMIZE) == 0;
    bool taken = hook_taken(randomized);
    if (!taken) {
        if (probe_fixed_map(at, len, false) is err(e)) {
            if (e.kind == error.Kind.Unsupported) return ok();
            taken = true;
        }
    }
    if (!taken) return ok();
    if (!randomized) {
        return err(error.make(error.Kind.Unsupported,
            "the {} at 0x{:x}-0x{:x} is already in use, and address randomization is already off",
            what, at, at + u64(len)));
    }
    u8[65536] buf = {};
    u64[1024] argv = {};
    usize n = 0;
    unsafe {
        c_int fd = open(ptr_cast::<const c_char*>("/proc/self/cmdline\0".as_ptr()), 0);
        if (fd >= 0) {
            while (n < CMDLINE_MAX - 1) {
                i64 r = read(fd, ptr_from_addr::<c_void>(addr(&mut buf[0]) + n), CMDLINE_MAX - 1 - n);
                if (r <= 0) break;
                n += usize(r);
            }
            close(fd);
        }
    }
    usize argc = 0;
    usize start = 0;
    bool fits = n > 0 && n < CMDLINE_MAX - 1;
    for (usize i = 0; fits && i < n; i++) {
        if (buf[i] != 0) continue;
        if (argc == ARGS_MAX - 1) { fits = false; break; }
        argv[argc] = u64(addr(&mut buf[start]));
        argc++;
        start = i + 1;
    }
    if (!fits || argc == 0) {
        return err(error.make(error.Kind.Unsupported,
            "the {} at 0x{:x}-0x{:x} is already in use, and the command line could not be read to run again without address randomization",
            what, at, at + u64(len)));
    }
    argv[argc] = 0;
    io.eprintln("quasar: the {} address is in use; running again with address randomization off", what);
    unsafe {
        personality(cur | ADDR_NO_RANDOMIZE);
        execv(ptr_cast::<const c_char*>("/proc/self/exe\0".as_ptr()), &argv[0]);
        i32 code = last_errno();
        personality(cur);
        return err(error.os(code, "cannot run /proc/self/exe again without address randomization"));
    }
}

// vm.mmap_min_addr: the lowest address a process may map.
public result<u64, error.Error> mmap_min_addr() {
    result<String<Heap>, fs.Error> whole = fs.read_to_string("/proc/sys/vm/mmap_min_addr");
    auto r = whole.as_ref();
    if (r is ok(s)) {
        if (num.parse_u64(text.trim(s->as_str())) is ok(v)) return ok(v);
        return err(error.make(error.Kind.Unsupported, "/proc/sys/vm/mmap_min_addr: not a number"));
    }
    if (r is err(e)) return err(error.os(e->code, "/proc/sys/vm/mmap_min_addr"));
    return err(error.make(error.Kind.Internal, "unreachable"));
}

// ---- execution probes --------------------------------------------------------------

constexpr c_int PR_SET_NO_NEW_PRIVS = 38;
constexpr c_int PR_SET_SECCOMP = 22;
constexpr c_int PR_GET_SECCOMP = 21;
constexpr u64 SECCOMP_MODE_FILTER = 2;
constexpr c_int PR_SET_SYSCALL_USER_DISPATCH = 59;
constexpr u32 AUDIT_ARCH_X86_64 = 0xc000003e;
constexpr c_int SIGSYS = 31;
constexpr c_int SA_SIGINFO = 4;

// The first Darwin syscall number: every x86_64 Darwin syscall carries a
// class in bits 24 and up (Mach 1, BSD 2, machine-dependent 3).
public constexpr u32 DARWIN_SYSCALL_MIN = 0x1000000;
// BSD getpid (20) as a Darwin x86_64 program issues it.
public constexpr u32 DARWIN_GETPID = 0x2000014;

static i32 TRAPPED_NR = -1;

extern "C" void quasar_probe_sigsys(c_int sig, c_void* info, c_void* uctx) {
    unsafe {
        // siginfo_t for SIGSYS: si_syscall is the int at offset 24.
        const i32* nr = ptr_from_addr::<i32>(addr(info) + 24);
        TRAPPED_NR = *nr;
    }
}

// Whether the seccomp filter of ARCHITECTURE.md §2.3 works: a child
// process installs it, issues a Darwin-numbered syscall and checks that
// SIGSYS reported exactly that number.
public result<void, error.Error> probe_seccomp_trap() {
    unsafe {
        if (prctl(PR_GET_SECCOMP, 0, 0, 0, 0) < 0) {
            return err(error.os(last_errno(), "prctl(PR_GET_SECCOMP)"));
        }
        c_int pid = fork();
        if (pid < 0) return err(error.os(last_errno(), "fork"));
        if (pid == 0) {
            sock_filter[6] prog = {
                {0x20, 0, 0, 4},                    // A = arch
                {0x15, 0, 3, AUDIT_ARCH_X86_64},    // arch == x86_64 ? next : allow
                {0x20, 0, 0, 0},                    // A = nr
                {0x35, 0, 1, DARWIN_SYSCALL_MIN},   // nr >= min ? trap : allow
                {0x06, 0, 0, 0x00030000},           // SECCOMP_RET_TRAP
                {0x06, 0, 0, 0x7fff0000},           // SECCOMP_RET_ALLOW
            };
            sock_fprog fp = sock_fprog{6, &prog[0]};
            sigaction_t sa = sigaction_t{.handler = quasar_probe_sigsys, .mask = {}, .flags = SA_SIGINFO, .restorer = 0};
            if (sigaction(SIGSYS, &sa, null) != 0) _exit(10);
            if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) _exit(11);
            if (prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, u64(addr(&fp)), 0, 0) != 0) _exit(12);
            syscall(c_long(DARWIN_GETPID));
            _exit(TRAPPED_NR == i32(DARWIN_GETPID) ? 0 : 13);
        }
        c_int status = 0;
        if (waitpid(pid, &mut status, 0) != pid) return err(error.os(last_errno(), "waitpid"));
        if ((status & 0x7f) != 0) {
            return err(error.make(error.Kind.Unsupported, "the probe process was killed by signal {}", status & 0x7f));
        }
        i32 code = i32((status >> 8) & 0xff);
        if (code == 0) return ok();
        if (code == 10) return err(error.make(error.Kind.Unsupported, "sigaction(SIGSYS) failed"));
        if (code == 11) return err(error.make(error.Kind.Unsupported, "prctl(PR_SET_NO_NEW_PRIVS) failed"));
        if (code == 12) return err(error.make(error.Kind.Unsupported, "seccomp filters are not available"));
        return err(error.make(error.Kind.Unsupported, "the filter did not report the Darwin syscall"));
    }
}

// Whether Syscall User Dispatch (Linux 5.11+) is available; turning it
// off when it was never on changes nothing.
public result<void, error.Error> probe_syscall_user_dispatch() {
    unsafe {
        if (prctl(PR_SET_SYSCALL_USER_DISPATCH, 0, 0, 0, 0) != 0) {
            return err(error.os(last_errno(), "prctl(PR_SET_SYSCALL_USER_DISPATCH)"));
        }
    }
    return ok();
}

constexpr u64 AT_HWCAP2 = 26;
constexpr u64 HWCAP2_FSGSBASE = 2;
constexpr c_long SYS_arch_prctl = 158;
constexpr c_int ARCH_GET_GS = 0x1004;

// Whether user code may use rdgsbase/wrgsbase (CPU and kernel both).
public bool fsgsbase_enabled() { unsafe { return (getauxval(AT_HWCAP2) & HWCAP2_FSGSBASE) != 0; } }

// The thread's %gs base, through arch_prctl.
public result<u64, error.Error> gs_base() {
    u64 v = 0;
    unsafe {
        if (syscall(SYS_arch_prctl, ARCH_GET_GS, addr(&mut v)) != 0) {
            return err(error.os(last_errno(), "arch_prctl(ARCH_GET_GS)"));
        }
    }
    return ok(v);
}

// Loads name with dlopen and looks up sym.
public result<void, error.Error> probe_dlsym(const c_char* name, const c_char* sym) {
    unsafe {
        c_void* h = dlopen(name, 2);
        if (h == null) return err(error.make(error.Kind.Unsupported, "dlopen({}) failed", ffi.to_str(name)));
        c_void* p = dlsym(h, sym);
        dlclose(h);
        if (p == null) return err(error.make(error.Kind.Unsupported, "dlsym({}) failed", ffi.to_str(sym)));
    }
    return ok();
}
