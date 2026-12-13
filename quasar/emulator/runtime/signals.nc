// emulator.runtime.signals: Darwin signal numbers, masks, handlers and
// wait statuses over Linux's (docs/RUNTIME.md §6).
//
// A guest handler is installed with glibc's sigaction behind a host
// trampoline: the kernel delivers the Linux signal, the trampoline turns it
// into the Darwin number and calls the guest's handler with it. Handlers
// that take a siginfo_t (SA_SIGINFO) are not supported yet: Darwin's
// siginfo_t and ucontext layouts differ from Linux's and are not converted.
// The fault signals (SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP) and SIGSYS
// stay with Quasar, which uses them to report guest crashes and to trap
// Darwin system calls; a guest handler for them is refused with ENOTSUP.
@mode(controlled) module emulator.runtime.signals;
import emulator.core.log;
import emulator.core.text;
import emulator.runtime.convert;
import emulator.runtime.darwin;
import emulator.runtime.libc;

extern "C" {
    c_int sigaction(c_int sig, const u8* act, u8* old);
    c_int kill(c_int pid, c_int sig);
    c_int killpg(c_int pg, c_int sig);
    c_int raise(c_int sig);
    c_int sigprocmask(c_int how, const u8* set, u8* old);
    c_int pthread_sigmask(c_int how, const u8* set, u8* old);
    c_int pthread_kill(u64 thread, c_int sig);
    c_int sigpending(u8* set);
    c_int sigsuspend(const u8* set);
    c_int waitpid(c_int pid, c_int* status, c_int options);
    c_int wait4(c_int pid, c_int* status, c_int options, c_void* usage);
}

// glibc's struct sigaction on x86_64: handler 0, sa_mask (128 bytes) 8,
// sa_flags 136, sa_restorer 144.
constexpr usize L_SA_SIZE = 152;
constexpr usize L_SIGSET_SIZE = 128;
// Darwin's struct sigaction (the user one): handler 0, sa_mask (u32) 8,
// sa_flags (i32) 12.
public constexpr usize SA_SIZE = 16;

public constexpr u64 SIG_DFL = 0;
public constexpr u64 SIG_IGN = 1;
public constexpr u64 SIG_ERR = 0xffffffffffffffff;

// The guest's handlers, by Darwin signal number (0: none installed by the
// guest, so glibc's current disposition is the truth).
static u64[32] HANDLER = {};
static u32[32] MASK = {};
static u32[32] FLAGS = {};

// Signals the guest may not handle itself (Darwin numbers).
public bool reserved(i32 d) {
    return d == 4 || d == 5 || d == 8 || d == 10 || d == 11 || d == 12;
}

public bool valid(i32 d) { return d >= 1 && d < darwin.NSIG; }

extern "C" void quasar_signal_trampoline(c_int l) {
    i32 d = darwin.signal_from_linux(i32(l));
    if (!valid(d)) return;
    u64 h = 0;
    unsafe {
        h = HANDLER[usize(d)];
        if ((FLAGS[usize(d)] & darwin.SA_RESETHAND) != 0) HANDLER[usize(d)] = 0;
    }
    if (h > SIG_IGN) libc.call1(h, u64(d));
}

// The Darwin sigset at p (none if p is 0) -> a Linux sigset in out.
void linux_set(u64 p, slice<u8> out) {
    u32 d = 0;
    if (p != 0) d = u32(convert.get(libc.bytes_at(p, 4), 0, 4));
    convert.set(out, 0, 8, darwin.sigset_to_linux(d));
}

u32 darwin_set(slice<const u8> l) { return darwin.sigset_from_linux(convert.get(l, 0, 8)); }

extern "C" c_int quasar_sigaction(c_int sig, u64 act, u64 oact) {
    i32 d = i32(sig);
    if (!valid(d)) return c_int(libc.fail(darwin.EINVAL));
    i32 l = darwin.signal_to_linux(d);
    u8[152] old = {};
    if (oact != 0) {
        slice<u8> o = libc.bytes_at(oact, SA_SIZE);
        u64 mine = 0;
        unsafe { mine = HANDLER[usize(d)]; }
        if (mine != 0) {
            convert.set(o, 0, 8, mine);
            unsafe {
                convert.set(o, 8, 4, u64(MASK[usize(d)]));
                convert.set(o, 12, 4, u64(FLAGS[usize(d)]));
            }
        } else if (l == 0) {
            convert.set(o, 0, 8, 0);   // no handler (SIG_DFL)
            convert.set(o, 8, 8, 0);   // mask and flags
        } else {
            unsafe { sigaction(c_int(l), null, &mut old[0]); }
            u64 h = convert.get(&old, 0, 8);
            convert.set(o, 0, 8, h <= SIG_IGN ? h : SIG_DFL);
            slice<const u8> os = &old;
            convert.set(o, 8, 4, u64(darwin_set(os.sub(8, 16))));
            convert.set(o, 12, 4, 0);
        }
    }
    if (act == 0) return 0;
    slice<u8> a = libc.bytes_at(act, SA_SIZE);
    u64 h = convert.get(a, 0, 8);
    u32 mask = u32(convert.get(a, 8, 4));
    u32 flags = u32(convert.get(a, 12, 4));
    if (d == 9 || d == 17) return c_int(libc.fail(darwin.EINVAL));   // SIGKILL, SIGSTOP
    if (h > SIG_IGN && reserved(d)) {
        log.warn("a handler for signal {} is not supported: Quasar uses this signal itself", d);
        return c_int(libc.fail(darwin.ENOTSUP));
    }
    if ((flags & darwin.SA_SIGINFO) != 0 && h > SIG_IGN) {
        log.warn("SA_SIGINFO handlers are not supported yet (signal {})", d);
        return c_int(libc.fail(darwin.ENOTSUP));
    }
    optional<u64> lf = darwin.sa_flags_to_linux(flags & ~darwin.SA_SIGINFO);
    if (lf is none) return c_int(libc.fail(darwin.EINVAL));
    if (l == 0) {
        // SIGEMT and SIGINFO: Linux never delivers them, so only remember it.
        unsafe { HANDLER[usize(d)] = h > SIG_IGN ? h : 0; MASK[usize(d)] = mask; FLAGS[usize(d)] = flags; }
        return 0;
    }
    u8[152] na = {};
    u64 lflags = 0;
    if (lf is some(v)) lflags = v;
    if (h > SIG_IGN) {
        convert.set(&mut na, 0, 8, libc.fn_addr(quasar_signal_trampoline));
    } else {
        convert.set(&mut na, 0, 8, h);
    }
    slice<u8> nas = &mut na;
    linux_set(act + 8, nas.sub(8, 136));
    convert.set(&mut na, 136, 4, lflags);
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = sigaction(c_int(l), &na[0], null); }
    libc.leave(s);
    if (r == 0) {
        unsafe { HANDLER[usize(d)] = h > SIG_IGN ? h : 0; MASK[usize(d)] = mask; FLAGS[usize(d)] = flags; }
    }
    return r;
}

// BSD signal(): the handler stays installed and system calls restart.
extern "C" u64 quasar_signal(c_int sig, u64 handler) {
    u8[16] act = {};
    u8[16] old = {};
    convert.set(&mut act, 0, 8, handler);
    convert.set(&mut act, 12, 4, u64(darwin.SA_RESTART));
    if (quasar_sigaction(sig, u64(addr(&act[0])), u64(addr(&old[0]))) != 0) return SIG_ERR;
    return convert.get(&old, 0, 8);
}

c_int deliverable(i32 d) {
    if (d == 0) return 0;
    if (!valid(d)) return -1;
    i32 l = darwin.signal_to_linux(d);
    return l == 0 ? -1 : c_int(l);
}

extern "C" c_int quasar_kill(c_int pid, c_int sig) {
    c_int l = deliverable(i32(sig));
    if (l < 0) return c_int(libc.fail(darwin.EINVAL));
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = kill(pid, l); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_killpg(c_int pg, c_int sig) {
    c_int l = deliverable(i32(sig));
    if (l < 0) return c_int(libc.fail(darwin.EINVAL));
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = killpg(pg, l); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_raise(c_int sig) {
    c_int l = deliverable(i32(sig));
    if (l <= 0) return c_int(libc.fail(darwin.EINVAL));
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = raise(l); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_pthread_kill(u64 thread, c_int sig) {
    c_int l = deliverable(i32(sig));
    if (l < 0) return c_int(darwin.EINVAL);
    unsafe { return c_int(darwin.errno_to_darwin(i32(pthread_kill(thread, l)))); }
}

// ---- masks ---------------------------------------------------------------------------

extern "C" c_int quasar_sigemptyset(u32* set) {
    if (set == null) return c_int(libc.fail(darwin.EFAULT));
    unsafe { *set = 0; }
    return 0;
}
extern "C" c_int quasar_sigfillset(u32* set) {
    if (set == null) return c_int(libc.fail(darwin.EFAULT));
    unsafe { *set = 0xffffffff; }
    return 0;
}
extern "C" c_int quasar_sigaddset(u32* set, c_int sig) {
    if (set == null) return c_int(libc.fail(darwin.EFAULT));
    if (!valid(i32(sig))) return c_int(libc.fail(darwin.EINVAL));
    unsafe { *set = *set | (u32(1) << u32(sig - 1)); }
    return 0;
}
extern "C" c_int quasar_sigdelset(u32* set, c_int sig) {
    if (set == null) return c_int(libc.fail(darwin.EFAULT));
    if (!valid(i32(sig))) return c_int(libc.fail(darwin.EINVAL));
    unsafe { *set = *set & ~(u32(1) << u32(sig - 1)); }
    return 0;
}
extern "C" c_int quasar_sigismember(const u32* set, c_int sig) {
    if (set == null) return c_int(libc.fail(darwin.EFAULT));
    if (!valid(i32(sig))) return c_int(libc.fail(darwin.EINVAL));
    unsafe { return (*set & (u32(1) << u32(sig - 1))) != 0 ? 1 : 0; }
}

// Darwin SIG_BLOCK 1, SIG_UNBLOCK 2, SIG_SETMASK 3; Linux 0, 1, 2.
public optional<i32> how_to_linux(i32 how) {
    if (how >= 1 && how <= 3) return some(how - 1);
    return none;
}

// Shared by sigprocmask and pthread_sigmask; returns 0 or a Darwin errno.
i32 mask_common(bool thread, c_int how, u64 set, u64 old) {
    u8[128] lset = {};
    u8[128] lold = {};
    i32 lhow = 0;
    if (set != 0) {
        if (how_to_linux(i32(how)) is some(h)) { lhow = h; } else { return darwin.EINVAL; }
        linux_set(set, &mut lset);
    }
    c_int r = 0;
    unsafe {
        const u8* sp = set != 0 ? &lset[0] : null;
        if (thread) {
            r = pthread_sigmask(c_int(lhow), sp, &mut lold[0]);
        } else {
            r = sigprocmask(c_int(lhow), sp, &mut lold[0]);
            if (r != 0) r = c_int(libc.errno());
        }
    }
    if (r != 0) return darwin.errno_to_darwin(i32(r));
    if (old != 0) convert.set(libc.bytes_at(old, 4), 0, 4, u64(darwin_set(&lold)));
    return 0;
}

extern "C" c_int quasar_sigprocmask(c_int how, u64 set, u64 old) {
    i32 e = mask_common(false, how, set, old);
    return e == 0 ? 0 : c_int(libc.fail(e));
}

extern "C" c_int quasar_pthread_sigmask(c_int how, u64 set, u64 old) {
    return c_int(mask_common(true, how, set, old));
}

extern "C" c_int quasar_sigpending(u32* set) {
    if (set == null) return c_int(libc.fail(darwin.EFAULT));
    u8[128] l = {};
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = sigpending(&mut l[0]); }
    libc.leave(s);
    if (r == 0) unsafe { *set = darwin_set(&l); }
    return r;
}

extern "C" c_int quasar_sigsuspend(u64 set) {
    u8[128] l = {};
    linux_set(set, &mut l);
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = sigsuspend(&l[0]); }
    libc.leave(s);
    return r;
}

// ---- wait ------------------------------------------------------------------------------

// Darwin WNOHANG 1, WUNTRACED 2, WCONTINUED 0x10, WNOWAIT 0x20 (waitid only).
public optional<i32> wait_options_to_linux(i32 o) {
    if ((o & ~i32(0x13)) != 0) return none;
    i32 l = o & 3;
    if ((o & 0x10) != 0) l = l | 8;
    return some(l);
}

void store_status(c_int* status, c_int r) {
    if (status != null && r > 0) unsafe { *status = c_int(darwin.wait_status_from_linux(i32(*status))); }
}

extern "C" c_int quasar_waitpid(c_int pid, c_int* status, c_int options) {
    if (wait_options_to_linux(i32(options)) is some(lo)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = waitpid(pid, status, c_int(lo)); }
        libc.leave(s);
        store_status(status, r);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

extern "C" c_int quasar_wait(c_int* status) { return quasar_waitpid(-1, status, 0); }

// struct rusage has the same layout; it is passed through.
extern "C" c_int quasar_wait4(c_int pid, c_int* status, c_int options, c_void* usage) {
    if (wait_options_to_linux(i32(options)) is some(lo)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = wait4(pid, status, c_int(lo), usage); }
        libc.leave(s);
        store_status(status, r);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "_sigaction")) return some(libc.fn_addr(quasar_sigaction));
    if (text.equals(n, "_signal")) return some(libc.fn_addr(quasar_signal));
    if (text.equals(n, "_kill")) return some(libc.fn_addr(quasar_kill));
    if (text.equals(n, "_killpg")) return some(libc.fn_addr(quasar_killpg));
    if (text.equals(n, "_raise")) return some(libc.fn_addr(quasar_raise));
    if (text.equals(n, "_pthread_kill")) return some(libc.fn_addr(quasar_pthread_kill));
    if (text.equals(n, "_sigemptyset")) return some(libc.fn_addr(quasar_sigemptyset));
    if (text.equals(n, "_sigfillset")) return some(libc.fn_addr(quasar_sigfillset));
    if (text.equals(n, "_sigaddset")) return some(libc.fn_addr(quasar_sigaddset));
    if (text.equals(n, "_sigdelset")) return some(libc.fn_addr(quasar_sigdelset));
    if (text.equals(n, "_sigismember")) return some(libc.fn_addr(quasar_sigismember));
    if (text.equals(n, "_sigprocmask")) return some(libc.fn_addr(quasar_sigprocmask));
    if (text.equals(n, "_pthread_sigmask")) return some(libc.fn_addr(quasar_pthread_sigmask));
    if (text.equals(n, "_sigpending")) return some(libc.fn_addr(quasar_sigpending));
    if (text.equals(n, "_sigsuspend")) return some(libc.fn_addr(quasar_sigsuspend));
    if (text.equals(n, "_waitpid")) return some(libc.fn_addr(quasar_waitpid));
    if (text.equals(n, "_wait")) return some(libc.fn_addr(quasar_wait));
    if (text.equals(n, "_wait4")) return some(libc.fn_addr(quasar_wait4));
    return none;
}
