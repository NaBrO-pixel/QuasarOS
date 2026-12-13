// Unit tests of the runtime's translations (docs/RUNTIME.md): errno values
// and messages, open/at/fcntl/lseek arguments, clocks, signal numbers,
// sets, flags and wait statuses, mmap flags, pthread mutex types, the
// stat/dirent/flock/utsname conversions, sysctl answers, register
// conversions and the symbol tables — with the values each must refuse.
@mode(controlled) module test_runtime;
import emulator.core.text;
import emulator.loader.libsystem;
import emulator.runtime.convert;
import emulator.runtime.darwin;
import emulator.runtime.errors;
import emulator.runtime.libc;
import emulator.runtime.signals;
import emulator.runtime.strings;
import emulator.runtime.symbols;
import emulator.runtime.sysinfo;
import emulator.runtime.threads;
import emulator.tests.support.check;

extern "C" {
    c_int quasar_sigaction(c_int sig, u64 act, u64 oact);
    c_int quasar_pthread_cond_init(u64 c, u64 attr);
    c_int quasar_pthread_cond_destroy(u64 c);
}

// Found by the validation suite (docs/VALIDATION.md): both wrote 16 bytes
// through convert.set, which handles 8, and panicked.
void test_sixteen_byte_clears() {
    u8[16] oact = {};
    for (usize i = 0; i < 16; i++) oact[i] = 0xaa;
    c_int r = 0;
    unsafe { r = quasar_sigaction(29, 0, u64(addr(&oact[0]))); }   // SIGINFO: no Linux signal
    bool zero = true;
    for (usize i = 0; i < 16; i++) zero = zero && oact[i] == 0;
    check.that(r == 0 && zero, "sigaction: old action of SIGINFO is SIG_DFL, all 16 bytes cleared");
    u8[48] cond = {};
    unsafe { r = quasar_pthread_cond_init(u64(addr(&cond[0])), 0); }
    check.that(r == 0 && convert.get(&cond, 0, 8) != 0 && convert.get(&cond, 8, 8) != 0, "pthread_cond_init: signature and host condition set");
    unsafe { r = quasar_pthread_cond_destroy(u64(addr(&cond[0]))); }
    check.that(r == 0 && convert.get(&cond, 0, 8) == 0 && convert.get(&cond, 8, 8) == 0, "pthread_cond_destroy: signature and host condition cleared");
    unsafe { r = quasar_pthread_cond_init(u64(addr(&cond[0])), 1); }
    check.that(r == 22, "pthread_cond_init: attributes refused (EINVAL)");
}

void test_errno() {
    for (i32 e = 1; e <= 10; e++) check.that(darwin.errno_from_linux(e) == e, "errno: 1-10 are the same");
    check.that(darwin.errno_from_linux(11) == darwin.EAGAIN, "errno: Linux EAGAIN 11 is Darwin 35");
    check.that(darwin.errno_from_linux(35) == darwin.EDEADLK, "errno: Linux EDEADLK 35 is Darwin 11");
    check.that(darwin.errno_from_linux(38) == darwin.ENOSYS, "errno: Linux ENOSYS 38 is Darwin 78");
    check.that(darwin.errno_from_linux(95) == darwin.ENOTSUP, "errno: Linux EOPNOTSUPP 95 is Darwin ENOTSUP 45");
    check.that(darwin.errno_from_linux(36) == darwin.ENAMETOOLONG, "errno: ENAMETOOLONG");
    check.that(darwin.errno_from_linux(0) == 0, "errno: 0 stays 0");
    check.that(darwin.errno_to_darwin(16) == darwin.EBUSY, "errno: EBUSY is the same");
    // A Linux value with no Darwin counterpart (EHWPOISON) becomes EIO.
    check.that(darwin.errno_from_linux(133) == 0, "errno: EHWPOISON has no Darwin value");
    check.that(darwin.errno_to_darwin(133) == darwin.EIO, "errno: ... and is reported as EIO");
    check.that(darwin.errno_to_linux(35) == 11, "errno: back to Linux EAGAIN");
    check.that(darwin.errno_to_linux(11) == 35, "errno: back to Linux EDEADLK");
    check.that(darwin.errno_to_linux(88) == 0, "errno: EBADMACHO has no Linux value");
    check.that(darwin.darwin_only_message(88).is_some(), "errno: Darwin-only message for 88");
    check.that(darwin.darwin_only_message(2).is_none(), "errno: no Darwin-only message for ENOENT");
}

void test_messages() {
    u8[128] b = {};
    check.that(errors.message(35, &mut b), "strerror: 35 is known");
    check.str_eq(cstr(&b), "Resource temporarily unavailable", "strerror: 35 is EAGAIN's text");
    check.that(errors.message(11, &mut b), "strerror: 11 is known");
    check.str_eq(cstr(&b), "Resource deadlock avoided", "strerror: 11 is EDEADLK's text");
    check.that(errors.message(86, &mut b), "strerror: 86 is known");
    check.str_eq(cstr(&b), "Bad CPU type in executable", "strerror: Darwin-only EBADARCH");
    check.that(!errors.message(999, &mut b), "strerror: 999 is unknown");
    check.str_eq(cstr(&b), "Unknown error: 999", "strerror: unknown value text");
    check.that(!errors.message(-3, &mut b), "strerror: negative is unknown");
    check.str_eq(cstr(&b), "Unknown error: -3", "strerror: negative value text");
    check.that(errors.message(0, &mut b), "strerror: 0");
    check.str_eq(cstr(&b), "Undefined error: 0", "strerror: 0's text");
    u8[6] small = {};
    bool k = errors.message(2, &mut small);
    check.str_eq(cstr(&small), "No su", "strerror: cut to the buffer, NUL-terminated");
}

str cstr(slice<const u8> b) {
    usize n = 0;
    while (n < b.len && b[n] != 0) n++;
    return b.sub(0, n);
}

void test_open_flags() {
    check.that(darwin.open_flags_to_linux(0).unwrap() == 0, "open: O_RDONLY");
    check.that(darwin.open_flags_to_linux(darwin.O_CREAT | darwin.O_TRUNC | 1).unwrap() == u32(0x40 | 0x200 | 1), "open: O_CREAT|O_TRUNC|O_WRONLY");
    check.that(darwin.open_flags_to_linux(darwin.O_EXCL | 2).unwrap() == u32(0x80 | 2), "open: O_EXCL|O_RDWR");
    check.that(darwin.open_flags_to_linux(darwin.O_APPEND).unwrap() == 0x400, "open: O_APPEND");
    check.that(darwin.open_flags_to_linux(darwin.O_NONBLOCK).unwrap() == 0x800, "open: O_NONBLOCK");
    check.that(darwin.open_flags_to_linux(darwin.O_CLOEXEC).unwrap() == 0x80000, "open: O_CLOEXEC");
    check.that(darwin.open_flags_to_linux(darwin.O_DIRECTORY).unwrap() == 0x10000, "open: O_DIRECTORY");
    check.that(darwin.open_flags_to_linux(darwin.O_NOFOLLOW).unwrap() == 0x20000, "open: O_NOFOLLOW");
    check.that(darwin.open_flags_to_linux(darwin.O_NOCTTY).unwrap() == 0x100, "open: O_NOCTTY");
    check.that(darwin.open_flags_to_linux(3).is_none(), "open: access mode 3 is refused");
    check.that(darwin.open_flags_to_linux(darwin.O_SHLOCK).is_none(), "open: O_SHLOCK is refused");
    check.that(darwin.open_flags_to_linux(darwin.O_EXLOCK).is_none(), "open: O_EXLOCK is refused");
    check.that(darwin.open_flags_to_linux(darwin.O_SYMLINK).is_none(), "open: O_SYMLINK is refused");
    check.that(darwin.open_flags_to_linux(0x80000000).is_none(), "open: unknown bits are refused");
    check.that(darwin.status_flags_from_linux(0x400 | 0x800 | 2) == (darwin.O_APPEND | darwin.O_NONBLOCK | 2), "F_GETFL: back to Darwin bits");
    check.that(darwin.status_flags_to_linux(darwin.O_APPEND | darwin.O_NONBLOCK) == u32(0x400 | 0x800), "F_SETFL: Linux bits");
}

void test_at_and_fcntl() {
    check.that(darwin.dirfd_to_linux(-2) == -100, "at: AT_FDCWD");
    check.that(darwin.dirfd_to_linux(7) == 7, "at: a descriptor stays");
    check.that(darwin.at_flags_to_linux(darwin.AT_SYMLINK_NOFOLLOW).unwrap() == 0x100, "at: AT_SYMLINK_NOFOLLOW");
    check.that(darwin.at_flags_to_linux(darwin.AT_REMOVEDIR).unwrap() == 0x200, "at: AT_REMOVEDIR");
    check.that(darwin.at_flags_to_linux(darwin.AT_SYMLINK_FOLLOW).unwrap() == 0x400, "at: AT_SYMLINK_FOLLOW");
    check.that(darwin.at_flags_to_linux(0x1).is_none(), "at: unknown flags are refused");
    check.that(darwin.lock_type_to_linux(i16(darwin.F_RDLCK)).unwrap() == 0, "flock: F_RDLCK");
    check.that(darwin.lock_type_to_linux(i16(darwin.F_UNLCK)).unwrap() == 2, "flock: F_UNLCK");
    check.that(darwin.lock_type_to_linux(i16(darwin.F_WRLCK)).unwrap() == 1, "flock: F_WRLCK");
    check.that(darwin.lock_type_to_linux(9).is_none(), "flock: unknown type refused");
    check.that(i32(darwin.lock_type_from_linux(1)) == darwin.F_WRLCK, "flock: back from Linux F_WRLCK");
    check.that(darwin.whence_to_linux(0).unwrap() == 0 && darwin.whence_to_linux(2).unwrap() == 2, "lseek: SET, END");
    check.that(darwin.whence_to_linux(3).unwrap() == 4, "lseek: Darwin SEEK_HOLE is Linux 4");
    check.that(darwin.whence_to_linux(4).unwrap() == 3, "lseek: Darwin SEEK_DATA is Linux 3");
    check.that(darwin.whence_to_linux(5).is_none(), "lseek: unknown whence refused");
}

void test_clocks() {
    check.that(darwin.clock_to_linux(darwin.CLOCK_REALTIME).unwrap() == 0, "clock: REALTIME");
    check.that(darwin.clock_to_linux(darwin.CLOCK_MONOTONIC).unwrap() == 7, "clock: MONOTONIC counts sleep (BOOTTIME)");
    check.that(darwin.clock_to_linux(darwin.CLOCK_MONOTONIC_RAW).unwrap() == 4, "clock: MONOTONIC_RAW");
    check.that(darwin.clock_to_linux(darwin.CLOCK_UPTIME_RAW).unwrap() == 4, "clock: UPTIME_RAW");
    check.that(darwin.clock_to_linux(darwin.CLOCK_PROCESS_CPUTIME_ID).unwrap() == 2, "clock: PROCESS_CPUTIME");
    check.that(darwin.clock_to_linux(darwin.CLOCK_THREAD_CPUTIME_ID).unwrap() == 3, "clock: THREAD_CPUTIME");
    check.that(darwin.clock_to_linux(1).is_none(), "clock: 1 is not a Darwin clock");
    check.that(darwin.clock_to_linux(99).is_none(), "clock: unknown refused");
}

void test_signals() {
    check.that(darwin.signal_to_linux(2) == 2 && darwin.signal_to_linux(9) == 9 && darwin.signal_to_linux(15) == 15, "signal: INT, KILL, TERM are the same");
    check.that(darwin.signal_to_linux(30) == 10 && darwin.signal_to_linux(31) == 12, "signal: USR1, USR2");
    check.that(darwin.signal_to_linux(20) == 17, "signal: CHLD");
    check.that(darwin.signal_to_linux(10) == 7, "signal: BUS");
    check.that(darwin.signal_to_linux(17) == 19 && darwin.signal_to_linux(19) == 18, "signal: STOP, CONT");
    check.that(darwin.signal_to_linux(7) == 0 && darwin.signal_to_linux(29) == 0, "signal: EMT and INFO have no Linux number");
    check.that(darwin.signal_to_linux(0) == 0 && darwin.signal_to_linux(32) == 0, "signal: out of range");
    check.that(darwin.signal_from_linux(17) == 20 && darwin.signal_from_linux(10) == 30, "signal: back from Linux");
    check.that(darwin.signal_from_linux(16) == 0 && darwin.signal_from_linux(34) == 0, "signal: STKFLT and real-time have no Darwin number");
    u32 set = (u32(1) << 29) | (u32(1) << 1);   // USR1 (30), INT (2)
    u64 l = darwin.sigset_to_linux(set);
    check.that(l == ((u64(1) << 9) | (u64(1) << 1)), "sigset: to Linux bits");
    check.that(darwin.sigset_from_linux(l) == set, "sigset: round trip");
    check.that(darwin.sa_flags_to_linux(darwin.SA_RESTART).unwrap() == 0x10000000, "sigaction: SA_RESTART");
    check.that(darwin.sa_flags_to_linux(darwin.SA_RESETHAND | darwin.SA_NODEFER).unwrap() == (u64(0x80000000) | 0x40000000), "sigaction: RESETHAND, NODEFER");
    check.that(darwin.sa_flags_to_linux(darwin.SA_SIGINFO).is_none(), "sigaction: SA_SIGINFO refused");
    check.that(darwin.sa_flags_to_linux(0x80).is_none(), "sigaction: unknown flag refused");
    check.that(signals.reserved(11) && signals.reserved(10) && signals.reserved(12), "sigaction: SEGV, BUS, SYS are Quasar's");
    check.that(!signals.reserved(30) && !signals.reserved(2), "sigaction: USR1, INT are the guest's");
    check.that(signals.how_to_linux(1).unwrap() == 0 && signals.how_to_linux(3).unwrap() == 2, "sigprocmask: how");
    check.that(signals.how_to_linux(0).is_none() && signals.how_to_linux(4).is_none(), "sigprocmask: bad how refused");
}

void test_wait() {
    check.that(darwin.wait_status_from_linux(3 << 8) == (3 << 8), "wait: exit status unchanged");
    check.that(darwin.wait_status_from_linux(10) == 30, "wait: killed by USR1");
    check.that(darwin.wait_status_from_linux(10 | 0x80) == (30 | 0x80), "wait: core dump bit kept");
    check.that(darwin.wait_status_from_linux((19 << 8) | 0x7f) == ((17 << 8) | 0x7f), "wait: stopped by SIGSTOP");
    check.that(darwin.wait_status_from_linux(0xffff) == 0x137f, "wait: continued");
    check.that(signals.wait_options_to_linux(1 | 2).unwrap() == 3, "wait: WNOHANG, WUNTRACED");
    check.that(signals.wait_options_to_linux(0x10).unwrap() == 8, "wait: WCONTINUED");
    check.that(signals.wait_options_to_linux(0x40).is_none(), "wait: unknown option refused");
}

void test_mmap_and_mutex() {
    check.that(darwin.mmap_flags_to_linux(darwin.MAP_ANON | darwin.MAP_PRIVATE).unwrap() == 0x22, "mmap: anonymous private");
    check.that(darwin.mmap_flags_to_linux(darwin.MAP_SHARED | darwin.MAP_FIXED).unwrap() == 0x11, "mmap: shared fixed");
    check.that(darwin.mmap_flags_to_linux(darwin.MAP_PRIVATE | 0x40).unwrap() == 0x2, "mmap: NORESERVE is a hint");
    check.that(darwin.mmap_flags_to_linux(0x80000).is_none(), "mmap: unknown flag refused");
    check.that(darwin.mutex_type_to_linux(0).unwrap() == 0, "mutex: NORMAL");
    check.that(darwin.mutex_type_to_linux(1).unwrap() == 2, "mutex: Darwin ERRORCHECK is glibc 2");
    check.that(darwin.mutex_type_to_linux(2).unwrap() == 1, "mutex: Darwin RECURSIVE is glibc 1");
    check.that(darwin.mutex_type_to_linux(3).is_none(), "mutex: unknown type refused");
}

void test_stat() {
    u8[256] sx = {};
    slice<u8> x = &mut sx;
    convert.set(x, 0, 4, 0x7ff);            // mask without STATX_BTIME
    convert.set(x, 4, 4, 4096);             // blksize
    convert.set(x, 16, 4, 70000);           // nlink: clamped
    convert.set(x, 20, 4, 1000);            // uid
    convert.set(x, 24, 4, 100);             // gid
    convert.set(x, 28, 2, 0x81a4);          // mode: regular 0644
    convert.set(x, 32, 8, 123456789);       // ino
    convert.set(x, 40, 8, 5000);            // size
    convert.set(x, 48, 8, 16);              // blocks
    convert.set(x, 64, 8, 11);              // atime
    convert.set(x, 96, 8, 33);              // ctime
    convert.set(x, 104, 4, 7);              // ctime nsec
    convert.set(x, 112, 8, 44);             // mtime
    convert.set(x, 136, 4, 8);              // dev major
    convert.set(x, 140, 4, 1);              // dev minor
    u8[144] st = {};
    for (usize i = 0; i < 144; i++) st[i] = 0xaa;
    convert.stat_from_statx(&sx, &mut st);
    slice<const u8> s = &st;
    check.that(convert.get(s, 0, 4) == u64(convert.makedev(8, 1)), "stat: st_dev");
    check.that(convert.get(s, 4, 2) == 0x81a4, "stat: st_mode");
    check.that(convert.get(s, 6, 2) == 0xffff, "stat: st_nlink clamped");
    check.that(convert.get(s, 8, 8) == 123456789, "stat: st_ino");
    check.that(convert.get(s, 16, 4) == 1000 && convert.get(s, 20, 4) == 100, "stat: uid, gid");
    check.that(convert.get(s, 32, 8) == 11, "stat: atime");
    check.that(convert.get(s, 48, 8) == 44, "stat: mtime");
    check.that(convert.get(s, 64, 8) == 33 && convert.get(s, 72, 8) == 7, "stat: ctime");
    check.that(convert.get(s, 80, 8) == 33, "stat: birth time falls back to ctime");
    check.that(convert.get(s, 96, 8) == 5000 && convert.get(s, 104, 8) == 16, "stat: size, blocks");
    check.that(convert.get(s, 112, 4) == 4096, "stat: blksize");
    check.that(convert.get(s, 128, 8) == 0, "stat: spare fields zeroed");
    convert.set(&mut sx, 0, 4, 0xfff);
    convert.set(&mut sx, 80, 8, 22);
    convert.stat_from_statx(&sx, &mut st);
    check.that(convert.get(&st, 80, 8) == 22, "stat: birth time from statx");
}

void test_dirent_flock_uname() {
    u8[1048] d = {};
    convert.dirent(&mut d, 42, 7, 8, "hello");
    slice<const u8> b = &d;
    check.that(convert.get(b, 0, 8) == 42 && convert.get(b, 8, 8) == 7, "dirent: ino, seekoff");
    check.that(convert.get(b, 16, 2) == 28, "dirent: reclen rounded to 4");
    check.that(convert.get(b, 18, 2) == 5 && b[20] == 8, "dirent: namlen, type");
    check.str_eq(cstr(b.sub(21, 40)), "hello", "dirent: name");
    u8[24] fd = {};
    convert.set(&mut fd, 0, 8, 100);
    convert.set(&mut fd, 8, 8, 50);
    convert.set(&mut fd, 16, 4, 1234);
    convert.set(&mut fd, 20, 2, u64(darwin.F_WRLCK));
    convert.set(&mut fd, 22, 2, 1);
    u8[32] lf = {};
    check.that(convert.flock_to_linux(&fd, &mut lf), "flock: converts");
    check.that(convert.get(&lf, 0, 2) == 1 && convert.get(&lf, 2, 2) == 1, "flock: Linux type and whence");
    check.that(convert.get(&lf, 8, 8) == 100 && convert.get(&lf, 16, 8) == 50, "flock: start, len");
    u8[24] back = {};
    convert.flock_from_linux(&lf, &mut back);
    bool same = true;
    for (usize i = 0; i < 24; i++) same = same && back[i] == fd[i];
    check.that(same, "flock: round trip");
    convert.set(&mut fd, 22, 2, 7);
    check.that(!convert.flock_to_linux(&fd, &mut lf), "flock: bad whence refused");
    convert.set(&mut fd, 22, 2, 0);
    convert.set(&mut fd, 20, 2, 9);
    check.that(!convert.flock_to_linux(&fd, &mut lf), "flock: bad type refused");
    u8[1280] u = {};
    u8[300] long_name = {};
    for (usize i = 0; i < 300; i++) long_name[i] = 'x';
    str ln = &long_name;
    convert.utsname_field(&mut u, 1, ln);
    convert.utsname_field(&mut u, 0, "Darwin");
    slice<const u8> us = &u;
    check.str_eq(cstr(us.sub(0, 256)), "Darwin", "utsname: sysname");
    check.that(cstr(us.sub(256, 512)).len == 255, "utsname: field cut to 255 bytes");
}

void test_sysctl() {
    check.str_eq(sysinfo.mib_name(sysinfo.CTL_HW, sysinfo.HW_PAGESIZE).unwrap(), "hw.pagesize", "sysctl: MIB name");
    check.that(sysinfo.mib_name(sysinfo.CTL_KERN, 99).is_none(), "sysctl: unknown MIB");
    check.that(sysinfo.by_name("kern.nothing").is_none(), "sysctl: unknown name");
    check.that(sysinfo.by_name("hw.ncpu").is_some(), "sysctl: hw.ncpu");
    auto t = sysinfo.by_name("kern.ostype").unwrap();
    u8[16] buf = {};
    u64 len = 16;
    check.that(sysinfo.answer(&t, u64(addr(&buf[0])), u64(addr(&len)), 0) == 0, "sysctl: string answer");
    check.str_eq(cstr(&buf), "Darwin", "sysctl: kern.ostype");
    check.that(len == 7, "sysctl: length with the NUL");
    len = 0;
    check.that(sysinfo.answer(&t, 0, u64(addr(&len)), 0) == 0 && len == 7, "sysctl: size query");
    len = 3;
    check.that(sysinfo.answer(&t, u64(addr(&buf[0])), u64(addr(&len)), 0) == darwin.ENOMEM, "sysctl: buffer too small");
    check.that(sysinfo.answer(&t, u64(addr(&buf[0])), u64(addr(&len)), 1) == darwin.EPERM, "sysctl: setting is refused");
    auto pg = sysinfo.by_name("hw.pagesize").unwrap();
    u64 big = 0;
    len = 8;
    check.that(sysinfo.answer(&pg, u64(addr(&big)), u64(addr(&len)), 0) == 0 && big == 4096 && len == 8, "sysctl: 8-byte integer");
    u32 small = 0;
    len = 4;
    check.that(sysinfo.answer(&pg, u64(addr(&small)), u64(addr(&len)), 0) == 0 && small == 4096 && len == 4, "sysctl: integer in 4 bytes");
    u16 tiny = 0;
    len = 2;
    check.that(sysinfo.answer(&pg, u64(addr(&tiny)), u64(addr(&len)), 0) == darwin.ENOMEM, "sysctl: integer in 2 bytes refused");
}

void test_registers() {
    check.that(libc.int32(0xffffffff) == -1, "registers: low 32 bits signed");
    check.that(libc.int32(0xffffffff00000005) == 5, "registers: upper bits ignored");
    check.that(libc.int64(~u64(0)) == -1, "registers: 64-bit signed");
    check.that(libc.int64(0x7fffffffffffffff) == 0x7fffffffffffffff, "registers: largest positive");
    check.that(libc.bits(-1) == 0xffffffff, "registers: C int bits");
}

void test_symbols() {
    check.that(symbols.lookup("_open").is_some() && symbols.lookup("_stat$INODE64").is_some(), "symbols: file shims");
    check.that(symbols.lookup("_pthread_mutex_lock").is_some() && symbols.lookup("_sigaction").is_some(), "symbols: thread and signal shims");
    check.that(symbols.lookup("_mach_absolute_time").is_some() && symbols.lookup("_sysctlbyname").is_some(), "symbols: time and sysinfo shims");
    check.that(symbols.lookup("_stat").is_none(), "symbols: the 32-bit-inode stat is not provided");
    check.that(symbols.lookup("open").is_none(), "symbols: names need the Darwin underscore");
    check.str_eq(libsystem.provider("_open").unwrap(), "Quasar runtime", "provider: runtime shim");
    check.str_eq(libsystem.provider("_strlen").unwrap(), "glibc", "provider: bound to glibc");
    check.str_eq(libsystem.provider("___stack_chk_guard").unwrap(), "Quasar", "provider: Quasar's own");
    check.that(libsystem.provider("_frobnicate").is_none(), "provider: nothing");
    check.that(libsystem.count() > 200, "libsystem: subset size");
    check.that(symbols.COUNT == 146, "symbols: COUNT is the number of runtime names");
}

void test_memset_pattern() {
    u8[4] p4 = {1, 2, 3, 4};
    u8[16] p16 = {};
    for (usize i = 0; i < 16; i++) p16[i] = u8(0xa0 + i);
    u8[23] out = {};
    strings.quasar_memset_pattern4(u64(addr(&mut out[0])), u64(addr(&p4[0])), 10);
    check.that(out[0] == 1 && out[3] == 4 && out[4] == 1 && out[9] == 2, "memset_pattern4: repeats, last copy cut");
    check.that(out[10] == 0, "memset_pattern4: writes len bytes only");
    strings.quasar_memset_pattern16(u64(addr(&mut out[0])), u64(addr(&p16[0])), 23);
    check.that(out[0] == 0xa0 && out[15] == 0xaf && out[16] == 0xa0 && out[22] == 0xa6, "memset_pattern16: 16-byte pattern");
    strings.quasar_memset_pattern8(u64(addr(&mut out[0])), u64(addr(&p16[0])), 0);
    check.that(out[0] == 0xa0, "memset_pattern8: length 0 writes nothing");
    check.that(symbols.lookup("_memset_pattern16").is_some() && symbols.lookup("_memset_pattern").is_none(), "symbols: memset_pattern");
    check.str_eq(libsystem.provider("___bzero").unwrap(), "glibc", "provider: ___bzero is glibc's bzero");
}

int main(void) {
    test_errno();
    test_messages();
    test_open_flags();
    test_at_and_fcntl();
    test_clocks();
    test_signals();
    test_wait();
    test_mmap_and_mutex();
    test_stat();
    test_dirent_flock_uname();
    test_sysctl();
    test_registers();
    test_symbols();
    test_memset_pattern();
    test_sixteen_byte_clears();
    return check.finish("test_runtime");
}
