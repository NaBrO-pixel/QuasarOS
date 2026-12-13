// emulator.runtime.syscalls: Darwin system calls made directly by guest
// code (a `syscall` instruction with a Darwin number), and libSystem's
// memory-mapping functions (docs/RUNTIME.md §8).
//
// cpu.trap catches the instruction and calls dispatch() in its SIGSYS
// handler with the call's class, number and argument registers. dispatch
// runs the Linux equivalent and answers as Darwin does: the result in rax
// (and rdx), the carry flag set and a Darwin errno in rax on failure. The
// handler's own errno is restored, so the guest's errno is not disturbed.
// Calls outside this subset fail with ENOSYS and are counted, as before.
//
// Guest mappings go through memory.space, so Quasar's region map (used to
// tell guest crashes from its own) stays right: an anonymous private
// mapping is made by space.map; a file or shared mapping is placed the
// same way and then replaced in place by the host mmap with the same flags.
@mode(controlled) module emulator.runtime.syscalls;
import emulator.core.error;
import emulator.core.text;
import emulator.cpu.trap;
import emulator.memory.regions;
import emulator.memory.space;
import emulator.runtime.darwin;
import emulator.runtime.files;
import emulator.runtime.libc;
import emulator.runtime.sysinfo;

extern "C" {
    c_long syscall(c_long nr, ...);
    c_void* mmap(c_void* a, usize len, c_int prot, c_int flags, c_int fd, i64 off);
}

// Linux x86_64 system-call numbers used here.
constexpr c_long L_READ = 0;
constexpr c_long L_WRITE = 1;
constexpr c_long L_CLOSE = 3;
constexpr c_long L_LSEEK = 8;
constexpr c_long L_ACCESS = 21;
constexpr c_long L_DUP = 32;
constexpr c_long L_DUP2 = 33;
constexpr c_long L_GETPID = 39;
constexpr c_long L_KILL = 62;
constexpr c_long L_GETUID = 102;
constexpr c_long L_GETGID = 104;
constexpr c_long L_GETEUID = 107;
constexpr c_long L_GETEGID = 108;
constexpr c_long L_GETPPID = 110;
constexpr c_long L_EXIT_GROUP = 231;
constexpr c_long L_OPENAT = 257;
constexpr c_long L_GETRANDOM = 318;

// ---- mappings ----------------------------------------------------------------------------

i32 errno_of(const error.Error& e) {
    return e->os_code != 0 ? darwin.errno_to_darwin(e->os_code) : darwin.EINVAL;
}

// Darwin mmap; returns the address or a Darwin errno.
public result<u64, i32> map(u64 at, u64 len, u32 prot, u32 flags, i32 fd, i64 off) {
    u32 lf = 0;
    if (darwin.mmap_flags_to_linux(flags) is some(v)) { lf = v; } else { return err(darwin.EINVAL); }
    if ((prot & ~u32(7)) != 0 || len == 0) return err(darwin.EINVAL);
    bool anon = (flags & darwin.MAP_ANON) != 0;
    bool shared = (flags & darwin.MAP_SHARED) != 0;
    if (shared == ((flags & darwin.MAP_PRIVATE) != 0)) return err(darwin.EINVAL);
    if (!anon && fd < 0) return err(darwin.EBADF);
    if ((off & 4095) != 0) return err(darwin.EINVAL);
    space.Place place = space.Place.Anywhere;
    if ((flags & darwin.MAP_FIXED) != 0) {
        place = space.Place.Exact;
    } else if (at != 0) {
        place = space.Place.Preferred;
        at = at & ~u64(4095);
    }
    space.Request req = space.Request{at, len, prot, regions.Kind.Anonymous, "mmap", place};
    auto r = space.map(&req);
    if (r is err(e)) return err(errno_of(&e));
    u64 got = r.unwrap();
    if (anon && !shared) return ok(got);
    // Replace the reservation in place with the file or shared mapping.
    c_void* p = null;
    i32 e2 = 0;
    unsafe {
        p = mmap(ptr_from_addr::<c_void>(usize(got)), usize(len), c_int(prot), c_int((lf & ~u32(0x20)) | 0x10 | (anon ? 0x20 : 0)), c_int(anon ? -1 : fd), off);
        e2 = libc.errno();
    }
    if (addr(p) == ~usize(0)) {
        auto gone = space.unmap(got, len);
        return err(darwin.errno_to_darwin(e2));
    }
    return ok(got);
}

public i32 unmap(u64 at, u64 len) {
    auto r = space.unmap(at, len);
    if (r is err(e)) return errno_of(&e);
    return 0;
}

public i32 protect(u64 at, u64 len, u32 prot) {
    auto r = space.protect(at, len, prot);
    if (r is err(e)) return errno_of(&e);
    return 0;
}

extern "C" u64 quasar_mmap(u64 at, usize len, c_int prot, c_int flags, c_int fd, i64 off) {
    auto r = map(at, u64(len), libc.bits(prot), libc.bits(flags), i32(fd), off);
    if (r is err(e)) {
        libc.set_errno(e);
        return ~u64(0);   // MAP_FAILED
    }
    return r.unwrap();
}

extern "C" c_int quasar_munmap(u64 at, usize len) {
    i32 e = unmap(at, u64(len));
    return e == 0 ? 0 : c_int(libc.fail(e));
}

extern "C" c_int quasar_mprotect(u64 at, usize len, c_int prot) {
    i32 e = protect(at, u64(len), libc.bits(prot));
    return e == 0 ? 0 : c_int(libc.fail(e));
}

// ---- the dispatcher ----------------------------------------------------------------------


// A Linux system call's raw result as a reply (negative values are -errno).
trap.Reply linux(c_long r) {
    if (r == -1) return trap.failure(u64(darwin.errno_to_darwin(libc.errno())));
    return trap.success(u64(r));
}

// A libSystem-style result (-1 with errno set) as a reply.
trap.Reply libc_style(i64 r) {
    if (r == -1) return trap.failure(u64(libc.errno()));
    return trap.success(u64(r));
}

// Fixed Mach port names for the traps that return the caller's own ports.
public constexpr u64 PORT_TASK_SELF = 0x103;
public constexpr u64 PORT_THREAD_SELF = 0x203;
public constexpr u64 PORT_HOST_SELF = 0x303;
public constexpr u64 PORT_REPLY = 0x403;

trap.Reply bsd(const trap.Call& c) {
    u64 a0 = c->args[0];
    u64 a1 = c->args[1];
    u64 a2 = c->args[2];
    unsafe {
        switch (c->number) {
            case 1: syscall(L_EXIT_GROUP, c_int(libc.int32(a0))); return trap.failure(u64(darwin.EINVAL));
            case 3: return linux(syscall(L_READ, c_int(libc.int32(a0)), a1, a2));
            case 4: return linux(syscall(L_WRITE, c_int(libc.int32(a0)), a1, a2));
            case 5: {
                if (darwin.open_flags_to_linux(u32(a1 & 0xffffffff)) is some(l)) {
                    return linux(syscall(L_OPENAT, c_int(darwin.L_AT_FDCWD), a0, c_int(l), c_int(libc.int32(a2))));
                }
                return trap.failure(u64(darwin.EINVAL));
            }
            case 6: return linux(syscall(L_CLOSE, c_int(libc.int32(a0))));
            case 20: return linux(syscall(L_GETPID));
            case 24: return linux(syscall(L_GETUID));
            case 25: return linux(syscall(L_GETEUID));
            case 33: return linux(syscall(L_ACCESS, a0, c_int(libc.int32(a1))));
            case 37: {
                i32 d = libc.int32(a1);
                i32 l = d == 0 ? 0 : darwin.signal_to_linux(d);
                if (d != 0 && l == 0) return trap.failure(u64(darwin.EINVAL));
                return linux(syscall(L_KILL, c_int(libc.int32(a0)), c_int(l)));
            }
            case 39: return linux(syscall(L_GETPPID));
            case 41: return linux(syscall(L_DUP, c_int(libc.int32(a0))));
            case 43: return linux(syscall(L_GETEGID));
            case 47: return linux(syscall(L_GETGID));
            case 73: {
                i32 e = unmap(a0, a1);
                return e == 0 ? trap.success(0) : trap.failure(u64(e));
            }
            case 74: {
                i32 e = protect(a0, a1, u32(a2 & 0xffffffff));
                return e == 0 ? trap.success(0) : trap.failure(u64(e));
            }
            case 90: return linux(syscall(L_DUP2, c_int(libc.int32(a0)), c_int(libc.int32(a1))));
            case 197: {
                auto r = map(a0, a1, u32(a2 & 0xffffffff), u32(c->args[3] & 0xffffffff), libc.int32(c->args[4]), libc.int64(c->args[5]));
                if (r is err(e)) return trap.failure(u64(e));
                return trap.success(r.unwrap());
            }
            case 199: {
                if (darwin.whence_to_linux(libc.int32(a2)) is some(w)) return linux(syscall(L_LSEEK, c_int(libc.int32(a0)), libc.int64(a1), c_int(w)));
                return trap.failure(u64(darwin.EINVAL));
            }
            case 202: return libc_style(i64(sysinfo.quasar_sysctl(ptr_from_addr::<i32>(usize(a0)), u32(a1 & 0xffffffff), a2, c->args[3], c->args[4], usize(c->args[5]))));
            case 327: return trap.success(u64(sysinfo.quasar_issetugid()));
            case 338: return libc_style(i64(files.quasar_stat(ptr_from_addr::<c_char>(usize(a0)), ptr_from_addr::<u8>(usize(a1)))));
            case 339: return libc_style(i64(files.quasar_fstat(c_int(libc.int32(a0)), ptr_from_addr::<u8>(usize(a1)))));
            case 340: return libc_style(i64(files.quasar_lstat(ptr_from_addr::<c_char>(usize(a0)), ptr_from_addr::<u8>(usize(a1)))));
            case 500: {
                if (a1 > 256) return trap.failure(u64(darwin.EIO));
                c_long r = syscall(L_GETRANDOM, a0, a1, 0);
                if (r == -1) return trap.failure(u64(darwin.errno_to_darwin(libc.errno())));
                return trap.success(0);
            }
        }
    }
    return trap.no_dispatcher(c);
}

trap.Reply mach(const trap.Call& c) {
    switch (c->number) {
        case 26: return trap.success(PORT_REPLY);         // mach_reply_port
        case 27: return trap.success(PORT_THREAD_SELF);   // thread_self_trap
        case 28: return trap.success(PORT_TASK_SELF);     // task_self_trap
        case 29: return trap.success(PORT_HOST_SELF);     // host_self_trap
    }
    return trap.no_dispatcher(c);
}

trap.Reply machdep(const trap.Call& c) {
    if (c->number == 3) {   // thread_fast_set_cthread_self: the %gs base
        unsafe { syscall(158, 0x1001, c->args[0]); }   // arch_prctl(ARCH_SET_GS)
        return trap.success(0);
    }
    return trap.no_dispatcher(c);
}

// Mach traps are numbered negatively in Darwin's sources; in rax the
// class is 1 and the number is positive.
public trap.Reply dispatch(const trap.Call& c) {
    i32 saved = libc.errno();
    trap.Reply r = trap.no_dispatcher(c);
    if (c->class == trap.CLASS_BSD) {
        r = bsd(c);
    } else if (c->class == trap.CLASS_MACH) {
        r = mach(c);
    } else if (c->class == trap.CLASS_MACHDEP) {
        r = machdep(c);
    }
    libc.set_errno(saved);
    return r;
}

public void install() { trap.set_dispatcher(dispatch); }

public optional<u64> lookup(str n) {
    if (text.equals(n, "_mmap")) return some(libc.fn_addr(quasar_mmap));
    if (text.equals(n, "_munmap")) return some(libc.fn_addr(quasar_munmap));
    if (text.equals(n, "_mprotect")) return some(libc.fn_addr(quasar_mprotect));
    return none;
}
