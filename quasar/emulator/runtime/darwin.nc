// emulator.runtime.darwin: Darwin x86_64 constants and their Linux
// equivalents (docs/RUNTIME.md). Pure functions, no state.
//
// The numbers are interface facts: Darwin's from the public headers of
// open-source xnu and Libc (sys/errno.h, sys/fcntl.h, sys/signal.h,
// sys/mman.h, time.h), Linux's from its UAPI headers. No code was copied.
@mode(controlled) module emulator.runtime.darwin;

// ---- errno ------------------------------------------------------------------------

public constexpr i32 EPERM = 1;
public constexpr i32 ENOENT = 2;
public constexpr i32 ESRCH = 3;
public constexpr i32 EIO = 5;
public constexpr i32 EBADF = 9;
public constexpr i32 EDEADLK = 11;
public constexpr i32 ENOMEM = 12;
public constexpr i32 EFAULT = 14;
public constexpr i32 EBUSY = 16;
public constexpr i32 EINVAL = 22;
public constexpr i32 ERANGE = 34;
public constexpr i32 EAGAIN = 35;
public constexpr i32 ENOTSUP = 45;
public constexpr i32 ENAMETOOLONG = 63;
public constexpr i32 ENOSYS = 78;

// Linux errno 1..133 -> Darwin errno; 0 where Darwin has no equivalent.
// Values 1-34 are the same except 11 (Linux EAGAIN, Darwin EDEADLK).
public i32 errno_from_linux(i32 e) {
    if (e <= 0) return e;
    if (e <= 34) return e == 11 ? EAGAIN : e;
    switch (e) {
        case 35: return 11;   // EDEADLK
        case 36: return 63;   // ENAMETOOLONG
        case 37: return 77;   // ENOLCK
        case 38: return 78;   // ENOSYS
        case 39: return 66;   // ENOTEMPTY
        case 40: return 62;   // ELOOP
        case 42: return 91;   // ENOMSG
        case 43: return 90;   // EIDRM
        case 60: return 99;   // ENOSTR
        case 61: return 96;   // ENODATA
        case 62: return 101;  // ETIME
        case 63: return 98;   // ENOSR
        case 66: return 71;   // EREMOTE
        case 67: return 97;   // ENOLINK
        case 71: return 100;  // EPROTO
        case 72: return 95;   // EMULTIHOP
        case 74: return 94;   // EBADMSG
        case 75: return 84;   // EOVERFLOW
        case 84: return 92;   // EILSEQ
        case 87: return 68;   // EUSERS
        case 88: return 38;   // ENOTSOCK
        case 89: return 39;   // EDESTADDRREQ
        case 90: return 40;   // EMSGSIZE
        case 91: return 41;   // EPROTOTYPE
        case 92: return 42;   // ENOPROTOOPT
        case 93: return 43;   // EPROTONOSUPPORT
        case 94: return 44;   // ESOCKTNOSUPPORT
        case 95: return 45;   // EOPNOTSUPP/ENOTSUP
        case 96: return 46;   // EPFNOSUPPORT
        case 97: return 47;   // EAFNOSUPPORT
        case 98: return 48;   // EADDRINUSE
        case 99: return 49;   // EADDRNOTAVAIL
        case 100: return 50;  // ENETDOWN
        case 101: return 51;  // ENETUNREACH
        case 102: return 52;  // ENETRESET
        case 103: return 53;  // ECONNABORTED
        case 104: return 54;  // ECONNRESET
        case 105: return 55;  // ENOBUFS
        case 106: return 56;  // EISCONN
        case 107: return 57;  // ENOTCONN
        case 108: return 58;  // ESHUTDOWN
        case 109: return 59;  // ETOOMANYREFS
        case 110: return 60;  // ETIMEDOUT
        case 111: return 61;  // ECONNREFUSED
        case 112: return 64;  // EHOSTDOWN
        case 113: return 65;  // EHOSTUNREACH
        case 114: return 37;  // EALREADY
        case 115: return 36;  // EINPROGRESS
        case 116: return 70;  // ESTALE
        case 122: return 69;  // EDQUOT
        case 125: return 89;  // ECANCELED
        case 130: return 105; // EOWNERDEAD
        case 131: return 104; // ENOTRECOVERABLE
    }
    return 0;
}

// Linux errno -> Darwin errno, with EIO for the Linux values Darwin lacks.
public i32 errno_to_darwin(i32 e) {
    i32 d = errno_from_linux(e);
    return d == 0 && e > 0 ? EIO : d;
}

// Darwin errno -> Linux errno (for strerror and perror); 0 if Linux has
// no equivalent.
public i32 errno_to_linux(i32 d) {
    if (d <= 0) return d;
    for (i32 e = 1; e <= 133; e++) {
        if (errno_from_linux(e) == d) return e;
    }
    return 0;
}

// The Darwin-only errno names, for strerror (Linux has no message).
public optional<str<'static>> darwin_only_message(i32 d) {
    switch (d) {
        case 67: return some("Too many processes");
        case 72: return some("RPC struct is bad");
        case 73: return some("RPC version wrong");
        case 74: return some("RPC prog. not avail");
        case 75: return some("Program version wrong");
        case 76: return some("Bad procedure for program");
        case 79: return some("Inappropriate file type or format");
        case 80: return some("Authentication error");
        case 81: return some("Need authenticator");
        case 82: return some("Device power is off");
        case 83: return some("Device error");
        case 85: return some("Bad executable (or shared library)");
        case 86: return some("Bad CPU type in executable");
        case 87: return some("Shared library version mismatch");
        case 88: return some("Malformed Mach-o file");
        case 93: return some("Attribute not found");
        case 102: return some("Operation not supported on socket");
        case 103: return some("Policy not found");
        case 106: return some("Interface output queue is full");
    }
    return none;
}

// ---- open(2) flags and *at() arguments ---------------------------------------------

public constexpr u32 O_ACCMODE = 3;
public constexpr u32 O_NONBLOCK = 0x4;
public constexpr u32 O_APPEND = 0x8;
public constexpr u32 O_SHLOCK = 0x10;
public constexpr u32 O_EXLOCK = 0x20;
public constexpr u32 O_ASYNC = 0x40;
public constexpr u32 O_SYNC = 0x80;
public constexpr u32 O_NOFOLLOW = 0x100;
public constexpr u32 O_CREAT = 0x200;
public constexpr u32 O_TRUNC = 0x400;
public constexpr u32 O_EXCL = 0x800;
public constexpr u32 O_EVTONLY = 0x8000;
public constexpr u32 O_NOCTTY = 0x20000;
public constexpr u32 O_DIRECTORY = 0x100000;
public constexpr u32 O_SYMLINK = 0x200000;
public constexpr u32 O_DSYNC = 0x400000;
public constexpr u32 O_CLOEXEC = 0x1000000;

constexpr u32 L_O_CREAT = 0x40;
constexpr u32 L_O_EXCL = 0x80;
constexpr u32 L_O_NOCTTY = 0x100;
constexpr u32 L_O_TRUNC = 0x200;
constexpr u32 L_O_APPEND = 0x400;
constexpr u32 L_O_NONBLOCK = 0x800;
constexpr u32 L_O_DSYNC = 0x1000;
constexpr u32 L_O_ASYNC = 0x2000;
constexpr u32 L_O_DIRECTORY = 0x10000;
constexpr u32 L_O_NOFOLLOW = 0x20000;
constexpr u32 L_O_CLOEXEC = 0x80000;
constexpr u32 L_O_SYNC = 0x101000;

struct Bit { u32 darwin; u32 linux; }

// Darwin open flags -> Linux; none for flags Quasar cannot honour
// (O_SHLOCK, O_EXLOCK, O_SYMLINK, O_EVTONLY or unknown bits).
public optional<u32> open_flags_to_linux(u32 d) {
    u32 known = O_ACCMODE | O_NONBLOCK | O_APPEND | O_ASYNC | O_SYNC | O_NOFOLLOW | O_CREAT | O_TRUNC | O_EXCL
              | O_NOCTTY | O_DIRECTORY | O_DSYNC | O_CLOEXEC;
    if ((d & ~known) != 0) return none;
    if ((d & O_ACCMODE) == 3) return none;
    u32 l = d & O_ACCMODE;
    Bit[12] map = {{O_NONBLOCK, L_O_NONBLOCK}, {O_APPEND, L_O_APPEND}, {O_ASYNC, L_O_ASYNC}, {O_SYNC, L_O_SYNC},
                   {O_NOFOLLOW, L_O_NOFOLLOW}, {O_CREAT, L_O_CREAT}, {O_TRUNC, L_O_TRUNC}, {O_EXCL, L_O_EXCL},
                   {O_NOCTTY, L_O_NOCTTY}, {O_DIRECTORY, L_O_DIRECTORY}, {O_DSYNC, L_O_DSYNC}, {O_CLOEXEC, L_O_CLOEXEC}};
    for (usize i = 0; i < 12; i++) {
        if ((d & map[i].darwin) != 0) l = l | map[i].linux;
    }
    return some(l);
}

// Linux file status flags (F_GETFL) -> Darwin.
public u32 status_flags_from_linux(u32 l) {
    u32 d = l & O_ACCMODE;
    if ((l & L_O_NONBLOCK) != 0) d = d | O_NONBLOCK;
    if ((l & L_O_APPEND) != 0) d = d | O_APPEND;
    if ((l & L_O_ASYNC) != 0) d = d | O_ASYNC;
    if ((l & L_O_SYNC) == L_O_SYNC) { d = d | O_SYNC; } else if ((l & L_O_DSYNC) != 0) { d = d | O_DSYNC; }
    return d;
}

// Darwin F_SETFL flags -> Linux (only the settable ones are kept).
public u32 status_flags_to_linux(u32 d) {
    u32 l = 0;
    if ((d & O_NONBLOCK) != 0) l = l | L_O_NONBLOCK;
    if ((d & O_APPEND) != 0) l = l | L_O_APPEND;
    if ((d & O_ASYNC) != 0) l = l | L_O_ASYNC;
    return l;
}

public constexpr i32 AT_FDCWD = -2;
public constexpr i32 L_AT_FDCWD = -100;
public constexpr u32 AT_EACCESS = 0x10;
public constexpr u32 AT_SYMLINK_NOFOLLOW = 0x20;
public constexpr u32 AT_SYMLINK_FOLLOW = 0x40;
public constexpr u32 AT_REMOVEDIR = 0x80;

public i32 dirfd_to_linux(i32 fd) { return fd == AT_FDCWD ? L_AT_FDCWD : fd; }

// Darwin AT_* flags -> Linux; none for unknown bits.
public optional<u32> at_flags_to_linux(u32 d) {
    if ((d & ~(AT_EACCESS | AT_SYMLINK_NOFOLLOW | AT_SYMLINK_FOLLOW | AT_REMOVEDIR)) != 0) return none;
    u32 l = 0;
    if ((d & AT_EACCESS) != 0) l = l | 0x200;
    if ((d & AT_SYMLINK_NOFOLLOW) != 0) l = l | 0x100;
    if ((d & AT_SYMLINK_FOLLOW) != 0) l = l | 0x400;
    if ((d & AT_REMOVEDIR) != 0) l = l | 0x200;
    return some(l);
}

// ---- fcntl(2) ---------------------------------------------------------------------

public constexpr i32 F_DUPFD = 0;
public constexpr i32 F_GETFD = 1;
public constexpr i32 F_SETFD = 2;
public constexpr i32 F_GETFL = 3;
public constexpr i32 F_SETFL = 4;
public constexpr i32 F_GETOWN = 5;
public constexpr i32 F_SETOWN = 6;
public constexpr i32 F_GETLK = 7;
public constexpr i32 F_SETLK = 8;
public constexpr i32 F_SETLKW = 9;
public constexpr i32 F_NOCACHE = 48;
public constexpr i32 F_GETPATH = 50;
public constexpr i32 F_FULLFSYNC = 51;
public constexpr i32 F_DUPFD_CLOEXEC = 67;

public constexpr i32 F_RDLCK = 1;
public constexpr i32 F_UNLCK = 2;
public constexpr i32 F_WRLCK = 3;

// Darwin lock type -> Linux (F_RDLCK 0, F_WRLCK 1, F_UNLCK 2).
public optional<i16> lock_type_to_linux(i16 d) {
    switch (d) {
        case 1: return some(i16(0));
        case 2: return some(i16(2));
        case 3: return some(i16(1));
    }
    return none;
}
public i16 lock_type_from_linux(i16 l) {
    switch (l) {
        case 0: return i16(F_RDLCK);
        case 1: return i16(F_WRLCK);
    }
    return i16(F_UNLCK);
}

// lseek whence: SEEK_SET/CUR/END are 0/1/2 on both; Darwin SEEK_HOLE 3 and
// SEEK_DATA 4 are Linux's 4 and 3.
public optional<i32> whence_to_linux(i32 w) {
    switch (w) {
        case 0: return some(0);
        case 1: return some(1);
        case 2: return some(2);
        case 3: return some(4);
        case 4: return some(3);
    }
    return none;
}

// ---- clocks -----------------------------------------------------------------------

public constexpr u32 CLOCK_REALTIME = 0;
public constexpr u32 CLOCK_MONOTONIC_RAW = 4;
public constexpr u32 CLOCK_MONOTONIC_RAW_APPROX = 5;
public constexpr u32 CLOCK_MONOTONIC = 6;
public constexpr u32 CLOCK_UPTIME_RAW = 8;
public constexpr u32 CLOCK_UPTIME_RAW_APPROX = 9;
public constexpr u32 CLOCK_PROCESS_CPUTIME_ID = 12;
public constexpr u32 CLOCK_THREAD_CPUTIME_ID = 16;

// Darwin clock id -> Linux. Darwin's CLOCK_MONOTONIC counts time asleep
// (Linux CLOCK_BOOTTIME); the *_RAW and UPTIME clocks do not adjust for
// NTP (Linux CLOCK_MONOTONIC_RAW; UPTIME also excludes sleep, as RAW does).
public optional<i32> clock_to_linux(u32 c) {
    switch (c) {
        case 0: return some(0);
        case 4: return some(4);
        case 5: return some(4);
        case 6: return some(7);
        case 8: return some(4);
        case 9: return some(4);
        case 12: return some(2);
        case 16: return some(3);
    }
    return none;
}

// ---- signals ----------------------------------------------------------------------

public constexpr i32 NSIG = 32;   // Darwin signals are 1..31

// Darwin signal -> Linux; 0 for SIGEMT (7) and SIGINFO (29), which Linux lacks.
public i32 signal_to_linux(i32 d) {
    switch (d) {
        case 7: return 0;     // SIGEMT
        case 10: return 7;    // SIGBUS
        case 12: return 31;   // SIGSYS
        case 16: return 23;   // SIGURG
        case 17: return 19;   // SIGSTOP
        case 18: return 20;   // SIGTSTP
        case 19: return 18;   // SIGCONT
        case 20: return 17;   // SIGCHLD
        case 23: return 29;   // SIGIO
        case 29: return 0;    // SIGINFO
        case 30: return 10;   // SIGUSR1
        case 31: return 12;   // SIGUSR2
    }
    if (d >= 1 && d <= 31) return d;   // 1-6, 8, 9, 11, 13-15, 21, 22, 24-28
    return 0;
}

// Linux signal -> Darwin; 0 where Darwin has none (SIGSTKFLT, SIGPWR,
// real-time signals).
public i32 signal_from_linux(i32 l) {
    for (i32 d = 1; d < NSIG; d++) {
        if (signal_to_linux(d) == l) return d;
    }
    return 0;
}

public constexpr u32 SA_ONSTACK = 0x1;
public constexpr u32 SA_RESTART = 0x2;
public constexpr u32 SA_RESETHAND = 0x4;
public constexpr u32 SA_NOCLDSTOP = 0x8;
public constexpr u32 SA_NODEFER = 0x10;
public constexpr u32 SA_NOCLDWAIT = 0x20;
public constexpr u32 SA_SIGINFO = 0x40;

// Darwin sigaction flags -> Linux; none if SA_SIGINFO or unknown bits are
// set (Darwin's siginfo_t layout is not provided yet).
public optional<u64> sa_flags_to_linux(u32 d) {
    if ((d & SA_SIGINFO) != 0) return none;
    if ((d & ~u32(0x3f)) != 0) return none;
    u64 l = 0;
    if ((d & SA_ONSTACK) != 0) l = l | 0x08000000;
    if ((d & SA_RESTART) != 0) l = l | 0x10000000;
    if ((d & SA_RESETHAND) != 0) l = l | 0x80000000;
    if ((d & SA_NOCLDSTOP) != 0) l = l | 0x1;
    if ((d & SA_NODEFER) != 0) l = l | 0x40000000;
    if ((d & SA_NOCLDWAIT) != 0) l = l | 0x2;
    return some(l);
}

// A Darwin sigset_t (u32, bit sig-1) -> the first word of a Linux sigset.
public u64 sigset_to_linux(u32 d) {
    u64 l = 0;
    for (i32 s = 1; s < NSIG; s++) {
        if ((d & (u32(1) << u32(s - 1))) != 0) {
            i32 ls = signal_to_linux(s);
            if (ls > 0) l = l | (u64(1) << u64(ls - 1));
        }
    }
    return l;
}
public u32 sigset_from_linux(u64 l) {
    u32 d = 0;
    for (i32 s = 1; s < NSIG; s++) {
        i32 ls = signal_to_linux(s);
        if (ls > 0 && (l & (u64(1) << u64(ls - 1))) != 0) d = d | (u32(1) << u32(s - 1));
    }
    return d;
}

// A wait(2) status from Linux, with the signal numbers made Darwin's (the
// layout of the status word is the same).
public i32 wait_status_from_linux(i32 st) {
    if (st == 0xffff) return 0x137f;               // continued: Darwin says stopped by SIGCONT
    i32 low = st & 0x7f;
    if (low == 0) return st;                       // exited
    if (low == 0x7f) {                             // stopped: signal in bits 8-15
        i32 sig = (st >> 8) & 0xff;
        i32 d = signal_from_linux(sig);
        return (st & ~i32(0xff00)) | ((d == 0 ? sig : d) << 8);
    }
    i32 d = signal_from_linux(low);                // killed: signal in bits 0-6
    return (st & ~i32(0x7f)) | (d == 0 ? low : d);
}

// ---- mmap(2) ----------------------------------------------------------------------

public constexpr u32 MAP_SHARED = 0x1;
public constexpr u32 MAP_PRIVATE = 0x2;
public constexpr u32 MAP_FIXED = 0x10;
public constexpr u32 MAP_ANON = 0x1000;

// Darwin mmap flags -> Linux; none for flags not supported.
public optional<u32> mmap_flags_to_linux(u32 d) {
    if ((d & ~(MAP_SHARED | MAP_PRIVATE | MAP_FIXED | MAP_ANON | 0x40 | 0x200)) != 0) return none;
    u32 l = d & (MAP_SHARED | MAP_PRIVATE | MAP_FIXED);
    if ((d & MAP_ANON) != 0) l = l | 0x20;
    return some(l);   // MAP_NORESERVE 0x40 and MAP_HASSEMAPHORE 0x200 are hints: dropped
}

// ---- pthreads -----------------------------------------------------------------------

// Static-initializer signatures in the first word of Darwin's types.
public constexpr u64 MUTEX_SIG_INIT = 0x32AAABA7;
public constexpr u64 MUTEX_SIG_ERRORCHECK_INIT = 0x32AAABA1;
public constexpr u64 MUTEX_SIG_RECURSIVE_INIT = 0x32AAABA2;
public constexpr u64 MUTEX_SIG_FIRSTFIT_INIT = 0x32AAABA3;
public constexpr u64 COND_SIG_INIT = 0x3CB0B1BB;
public constexpr u64 ONCE_SIG_INIT = 0x30B1BCBA;

public constexpr i32 PTHREAD_CREATE_JOINABLE = 1;
public constexpr i32 PTHREAD_CREATE_DETACHED = 2;
public constexpr i32 PTHREAD_MUTEX_NORMAL = 0;
public constexpr i32 PTHREAD_MUTEX_ERRORCHECK = 1;
public constexpr i32 PTHREAD_MUTEX_RECURSIVE = 2;

// Darwin mutex type -> glibc (NORMAL 0, RECURSIVE 1, ERRORCHECK 2).
public optional<i32> mutex_type_to_linux(i32 d) {
    switch (d) {
        case 0: return some(0);
        case 1: return some(2);
        case 2: return some(1);
    }
    return none;
}
