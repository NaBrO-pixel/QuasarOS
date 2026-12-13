// emulator.runtime.files: libSystem file, directory and stdio functions
// whose Darwin interface differs from glibc's, or which may set errno
// (docs/RUNTIME.md §3).
//
// Guest code calls these shims directly (they are C-convention functions);
// each translates flags, constants and structures, calls glibc, and makes
// errno Darwin's (runtime.libc). Darwin's variadic open, openat and fcntl
// pass their optional argument in a register like a fixed one on x86_64,
// so the shims take it as a fixed parameter and use it only when the call
// needs it.
@mode(controlled) module emulator.runtime.files;
import core.ffi;
import emulator.core.text;
import emulator.runtime.convert;
import emulator.runtime.darwin;
import emulator.runtime.libc;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    c_int openat(c_int fd, const c_char* path, c_int flags, ...);
    c_int close(c_int fd);
    i64 read(c_int fd, c_void* buf, usize n);
    i64 write(c_int fd, const c_void* buf, usize n);
    i64 pread(c_int fd, c_void* buf, usize n, i64 off);
    i64 pwrite(c_int fd, const c_void* buf, usize n, i64 off);
    i64 lseek(c_int fd, i64 off, c_int whence);
    c_int fsync(c_int fd);
    c_int ftruncate(c_int fd, i64 len);
    c_int truncate(const c_char* path, i64 len);
    c_int unlink(const c_char* path);
    c_int unlinkat(c_int fd, const c_char* path, c_int flags);
    c_int mkdir(const c_char* path, u32 mode);
    c_int mkdirat(c_int fd, const c_char* path, u32 mode);
    c_int rmdir(const c_char* path);
    c_int rename(const c_char* from, const c_char* to);
    c_int renameat(c_int fd1, const c_char* from, c_int fd2, const c_char* to);
    c_int access(const c_char* path, c_int mode);
    c_int faccessat(c_int fd, const c_char* path, c_int mode, c_int flags);
    c_int chdir(const c_char* path);
    c_int fchdir(c_int fd);
    c_char* getcwd(c_char* buf, usize size);
    c_int dup(c_int fd);
    c_int dup2(c_int fd, c_int to);
    c_int pipe(c_int* fds);
    c_int isatty(c_int fd);
    i64 readlink(const c_char* path, c_char* buf, usize n);
    c_int symlink(const c_char* target, const c_char* path);
    c_int link(const c_char* from, const c_char* to);
    c_int chmod(const c_char* path, u32 mode);
    c_int fchmod(c_int fd, u32 mode);
    c_char* realpath(const c_char* path, c_char* out);
    c_int statx(c_int fd, const c_char* path, c_int flags, u32 mask, u8* buf);
    c_int fcntl(c_int fd, c_int cmd, ...);
    c_void* opendir(const c_char* path);
    c_void* fdopendir(c_int fd);
    u8* readdir(c_void* dir);
    c_int closedir(c_void* dir);
    void rewinddir(c_void* dir);
    c_int dirfd(c_void* dir);
    c_void* malloc(usize n);
    void free(c_void* p);
    c_void* fopen(const c_char* path, const c_char* mode);
    c_void* fdopen(c_int fd, const c_char* mode);
    c_void* freopen(const c_char* path, const c_char* mode, c_void* f);
    c_int fclose(c_void* f);
    c_int fflush(c_void* f);
    usize fread(c_void* p, usize size, usize n, c_void* f);
    usize fwrite(const c_void* p, usize size, usize n, c_void* f);
    c_char* fgets(c_char* s, c_int n, c_void* f);
    c_int fputs(const c_char* s, c_void* f);
    c_int fgetc(c_void* f);
    c_int fputc(c_int c, c_void* f);
    c_int ungetc(c_int c, c_void* f);
    c_int fseeko(c_void* f, i64 off, c_int whence);
    i64 ftello(c_void* f);
    void rewind(c_void* f);
    c_int fileno(c_void* f);
    c_int remove(const c_char* path);
    c_void* tmpfile();
    c_void* popen(const c_char* cmd, const c_char* mode);
    c_int pclose(c_void* f);
    i64 getline(c_char** line, usize* cap, c_void* f);
    c_int setvbuf(c_void* f, c_char* buf, c_int mode, usize size);
}

// ---- open, close and I/O --------------------------------------------------------------

extern "C" c_int quasar_open(const c_char* path, c_int flags, u32 mode) {
    if (darwin.open_flags_to_linux(libc.bits(flags)) is some(l)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = open(path, c_int(l), mode); }
        libc.leave(s);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

extern "C" c_int quasar_openat(c_int fd, const c_char* path, c_int flags, u32 mode) {
    if (darwin.open_flags_to_linux(libc.bits(flags)) is some(l)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = openat(c_int(darwin.dirfd_to_linux(i32(fd))), path, c_int(l), mode); }
        libc.leave(s);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

extern "C" c_int quasar_creat(const c_char* path, u32 mode) {
    return quasar_open(path, c_int(darwin.O_CREAT | darwin.O_TRUNC | 1), mode);
}

extern "C" c_int quasar_close(c_int fd) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = close(fd); }
    libc.leave(s);
    return r;
}

extern "C" i64 quasar_read(c_int fd, c_void* buf, usize n) {
    i32 s = libc.enter();
    i64 r = 0;
    unsafe { r = read(fd, buf, n); }
    libc.leave(s);
    return r;
}

extern "C" i64 quasar_write(c_int fd, const c_void* buf, usize n) {
    i32 s = libc.enter();
    i64 r = 0;
    unsafe { r = write(fd, buf, n); }
    libc.leave(s);
    return r;
}

extern "C" i64 quasar_pread(c_int fd, c_void* buf, usize n, i64 off) {
    i32 s = libc.enter();
    i64 r = 0;
    unsafe { r = pread(fd, buf, n, off); }
    libc.leave(s);
    return r;
}

extern "C" i64 quasar_pwrite(c_int fd, const c_void* buf, usize n, i64 off) {
    i32 s = libc.enter();
    i64 r = 0;
    unsafe { r = pwrite(fd, buf, n, off); }
    libc.leave(s);
    return r;
}

extern "C" i64 quasar_lseek(c_int fd, i64 off, c_int whence) {
    if (darwin.whence_to_linux(i32(whence)) is some(w)) {
        i32 s = libc.enter();
        i64 r = 0;
        unsafe { r = lseek(fd, off, c_int(w)); }
        libc.leave(s);
        return r;
    }
    return i64(libc.fail(darwin.EINVAL));
}

extern "C" c_int quasar_fsync(c_int fd) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fsync(fd); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_ftruncate(c_int fd, i64 len) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = ftruncate(fd, len); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_truncate(const c_char* path, i64 len) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = truncate(path, len); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_dup(c_int fd) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = dup(fd); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_dup2(c_int fd, c_int to) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = dup2(fd, to); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_pipe(c_int* fds) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = pipe(fds); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_isatty(c_int fd) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = isatty(fd); }
    libc.leave(s);
    return r;
}

// ---- paths ------------------------------------------------------------------------------

extern "C" c_int quasar_unlink(const c_char* path) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = unlink(path); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_unlinkat(c_int fd, const c_char* path, c_int flags) {
    if (darwin.at_flags_to_linux(libc.bits(flags)) is some(l)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = unlinkat(c_int(darwin.dirfd_to_linux(i32(fd))), path, c_int(l)); }
        libc.leave(s);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

extern "C" c_int quasar_mkdir(const c_char* path, u32 mode) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = mkdir(path, mode & 0xffff); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_mkdirat(c_int fd, const c_char* path, u32 mode) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = mkdirat(c_int(darwin.dirfd_to_linux(i32(fd))), path, mode & 0xffff); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_rmdir(const c_char* path) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = rmdir(path); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_rename(const c_char* from, const c_char* to) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = rename(from, to); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_renameat(c_int fd1, const c_char* from, c_int fd2, const c_char* to) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = renameat(c_int(darwin.dirfd_to_linux(i32(fd1))), from, c_int(darwin.dirfd_to_linux(i32(fd2))), to); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_access(const c_char* path, c_int mode) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = access(path, mode); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_faccessat(c_int fd, const c_char* path, c_int mode, c_int flags) {
    if (darwin.at_flags_to_linux(libc.bits(flags)) is some(l)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = faccessat(c_int(darwin.dirfd_to_linux(i32(fd))), path, mode, c_int(l)); }
        libc.leave(s);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

extern "C" c_int quasar_chdir(const c_char* path) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = chdir(path); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fchdir(c_int fd) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fchdir(fd); }
    libc.leave(s);
    return r;
}

extern "C" c_char* quasar_getcwd(c_char* buf, usize size) {
    i32 s = libc.enter();
    c_char* r = null;
    unsafe { r = getcwd(buf, size); }
    libc.leave(s);
    return r;
}

extern "C" i64 quasar_readlink(const c_char* path, c_char* buf, usize n) {
    i32 s = libc.enter();
    i64 r = 0;
    unsafe { r = readlink(path, buf, n); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_symlink(const c_char* target, const c_char* path) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = symlink(target, path); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_link(const c_char* from, const c_char* to) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = link(from, to); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_chmod(const c_char* path, u32 mode) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = chmod(path, mode & 0xffff); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fchmod(c_int fd, u32 mode) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fchmod(fd, mode & 0xffff); }
    libc.leave(s);
    return r;
}

extern "C" c_char* quasar_realpath(const c_char* path, c_char* out) {
    i32 s = libc.enter();
    c_char* r = null;
    unsafe { r = realpath(path, out); }
    libc.leave(s);
    return r;
}

// ---- stat ---------------------------------------------------------------------------

constexpr c_int L_AT_SYMLINK_NOFOLLOW = 0x100;
constexpr c_int L_AT_EMPTY_PATH = 0x1000;
constexpr u32 STATX_BASIC_AND_BTIME = 0x7ff | 0x800;

// statx, then the Darwin stat at st.
c_int stat_common(c_int fd, const c_char* path, c_int flags, u8* st) {
    if (st == null) return c_int(libc.fail(darwin.EFAULT));
    u8[256] sx = {};
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = statx(fd, path, flags, STATX_BASIC_AND_BTIME, &mut sx[0]); }
    libc.leave(s);
    if (r == 0) {
        convert.stat_from_statx(&sx, libc.bytes_at(u64(addr(st)), convert.STAT_SIZE));
    }
    return r;
}

public extern "C" c_int quasar_stat(const c_char* path, u8* st) { return stat_common(c_int(darwin.L_AT_FDCWD), path, 0, st); }
public extern "C" c_int quasar_lstat(const c_char* path, u8* st) { return stat_common(c_int(darwin.L_AT_FDCWD), path, L_AT_SYMLINK_NOFOLLOW, st); }
public extern "C" c_int quasar_fstat(c_int fd, u8* st) {
    unsafe { return stat_common(fd, ptr_cast::<const c_char*>(&EMPTY[0]), L_AT_EMPTY_PATH, st); }
}
extern "C" c_int quasar_fstatat(c_int fd, const c_char* path, u8* st, c_int flags) {
    if (darwin.at_flags_to_linux(libc.bits(flags)) is some(l)) {
        return stat_common(c_int(darwin.dirfd_to_linux(i32(fd))), path, c_int(l), st);
    }
    return c_int(libc.fail(darwin.EINVAL));
}

static const u8[1] EMPTY = {0};

// ---- fcntl --------------------------------------------------------------------------

constexpr c_int L_F_GETLK = 5;
constexpr c_int L_F_SETLK = 6;
constexpr c_int L_F_SETLKW = 7;
constexpr c_int L_F_SETOWN = 8;
constexpr c_int L_F_GETOWN = 9;
constexpr c_int L_F_DUPFD_CLOEXEC = 1030;

c_int fcntl_int(c_int fd, c_int cmd, i64 arg) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fcntl(fd, cmd, arg); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fcntl(c_int fd, c_int cmd, u64 arg) {
    i32 c = i32(cmd);
    i64 iarg = i64(libc.int32(arg));   // an int argument: only the low 32 bits are defined
    if (c == darwin.F_DUPFD || c == darwin.F_GETFD || c == darwin.F_SETFD) return fcntl_int(fd, cmd, iarg);
    if (c == darwin.F_DUPFD_CLOEXEC) return fcntl_int(fd, L_F_DUPFD_CLOEXEC, iarg);
    if (c == darwin.F_GETOWN) return fcntl_int(fd, L_F_GETOWN, 0);
    if (c == darwin.F_SETOWN) return fcntl_int(fd, L_F_SETOWN, iarg);
    if (c == darwin.F_GETFL) {
        c_int r = fcntl_int(fd, 3, 0);
        if (r < 0) return r;
        return c_int(darwin.status_flags_from_linux(u32(r)));
    }
    if (c == darwin.F_SETFL) return fcntl_int(fd, 4, i64(darwin.status_flags_to_linux(u32(arg & 0xffffffff))));
    if (c == darwin.F_GETLK || c == darwin.F_SETLK || c == darwin.F_SETLKW) {
        if (arg == 0) return c_int(libc.fail(darwin.EFAULT));
        u8[32] l = {};
        slice<u8> d = libc.bytes_at(arg, convert.FLOCK_SIZE);
        if (!convert.flock_to_linux(d, &mut l)) return c_int(libc.fail(darwin.EINVAL));
        c_int lc = c == darwin.F_GETLK ? L_F_GETLK : (c == darwin.F_SETLK ? L_F_SETLK : L_F_SETLKW);
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = fcntl(fd, lc, &mut l[0]); }
        libc.leave(s);
        if (r == 0 && c == darwin.F_GETLK) convert.flock_from_linux(&l, d);
        return r;
    }
    if (c == darwin.F_GETPATH) {
        if (arg == 0) return c_int(libc.fail(darwin.EFAULT));
        u8[64] link = {};
        text.Fixed p = text.Fixed.empty();
        p.set("/proc/self/fd/");
        u8[12] digits = {};
        usize nd = 0;
        if (fd < 0) return c_int(libc.fail(darwin.EBADF));
        u32 v = u32(fd);
        while (true) {
            digits[nd] = u8(u32('0') + v % 10);
            nd++;
            v = v / 10;
            if (v == 0) break;
        }
        for (usize i = 0; i < nd; i++) link[i] = digits[nd - 1 - i];
        str num = &link;
        p.push(num.sub(0, nd));
        u8[64] cpath = {};
        if (ffi.to_cstr(p.as_str(), &mut cpath) is some(cp)) {
            i32 s = libc.enter();
            i64 n = 0;
            unsafe { n = readlink(cp, ptr_from_addr::<c_char>(usize(arg)), 1023); }
            libc.leave(s);
            if (n < 0) return -1;
            libc.bytes_at(arg, 1024)[usize(n)] = 0;
            return 0;
        }
        return c_int(libc.fail(darwin.EINVAL));
    }
    if (c == darwin.F_FULLFSYNC) return quasar_fsync(fd);
    if (c == darwin.F_NOCACHE) return 0;   // a caching hint: accepted, no effect
    return c_int(libc.fail(darwin.EINVAL));
}

// ---- directories ------------------------------------------------------------------------

// A Darwin DIR* is a block: glibc's DIR* at 0, the current Darwin dirent at 8.
constexpr usize DIR_BLOCK = 8 + 1048;

u64 wrap_dir(c_void* d) {
    if (d == null) return 0;
    c_void* b = null;
    unsafe { b = malloc(DIR_BLOCK); }
    if (b == null) {
        unsafe { closedir(d); }
        libc.set_errno(darwin.ENOMEM);
        return 0;
    }
    convert.set(libc.bytes_at(u64(addr(b)), 8), 0, 8, u64(addr(d)));
    return u64(addr(b));
}

c_void* host_dir(u64 block) {
    unsafe { return ptr_from_addr::<c_void>(usize(convert.get(libc.bytes_at(block, 8), 0, 8))); }
}

extern "C" u64 quasar_opendir(const c_char* path) {
    i32 s = libc.enter();
    c_void* d = null;
    unsafe { d = opendir(path); }
    libc.leave(s);
    return wrap_dir(d);
}

extern "C" u64 quasar_fdopendir(c_int fd) {
    i32 s = libc.enter();
    c_void* d = null;
    unsafe { d = fdopendir(fd); }
    libc.leave(s);
    return wrap_dir(d);
}

// Linux struct dirent: ino u64 0, off i64 8, reclen u16 16, type u8 18, name 19.
extern "C" u64 quasar_readdir(u64 block) {
    if (block == 0) return u64(libc.fail(darwin.EBADF));
    i32 s = libc.enter();
    u8* e = null;
    unsafe { e = readdir(host_dir(block)); }
    libc.leave(s);
    if (e == null) return 0;
    slice<u8> le = libc.bytes_at(u64(addr(e)), 19);
    str name = "";
    unsafe { name = ffi.to_str(ptr_from_addr::<c_char>(addr(e) + 19)); }
    convert.dirent(libc.bytes_at(block + 8, convert.DIRENT_SIZE), convert.get(le, 0, 8), convert.get(le, 8, 8), le[18], name);
    return block + 8;
}

extern "C" c_int quasar_closedir(u64 block) {
    if (block == 0) return c_int(libc.fail(darwin.EBADF));
    i32 s = libc.enter();
    c_int r = 0;
    unsafe {
        r = closedir(host_dir(block));
        free(ptr_from_addr::<c_void>(usize(block)));
    }
    libc.leave(s);
    return r;
}

extern "C" void quasar_rewinddir(u64 block) {
    if (block == 0) return;
    unsafe { rewinddir(host_dir(block)); }
}

extern "C" c_int quasar_dirfd(u64 block) {
    if (block == 0) return c_int(libc.fail(darwin.EBADF));
    unsafe { return dirfd(host_dir(block)); }
}

// ---- stdio (errno only; FILE* is glibc's) ------------------------------------------------

extern "C" c_void* quasar_fopen(const c_char* path, const c_char* mode) {
    i32 s = libc.enter();
    c_void* r = null;
    unsafe { r = fopen(path, mode); }
    libc.leave(s);
    return r;
}

extern "C" c_void* quasar_fdopen(c_int fd, const c_char* mode) {
    i32 s = libc.enter();
    c_void* r = null;
    unsafe { r = fdopen(fd, mode); }
    libc.leave(s);
    return r;
}

extern "C" c_void* quasar_freopen(const c_char* path, const c_char* mode, c_void* f) {
    i32 s = libc.enter();
    c_void* r = null;
    unsafe { r = freopen(path, mode, f); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fclose(c_void* f) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fclose(f); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fflush(c_void* f) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fflush(f); }
    libc.leave(s);
    return r;
}

extern "C" usize quasar_fread(c_void* p, usize size, usize n, c_void* f) {
    i32 s = libc.enter();
    usize r = 0;
    unsafe { r = fread(p, size, n, f); }
    libc.leave(s);
    return r;
}

extern "C" usize quasar_fwrite(const c_void* p, usize size, usize n, c_void* f) {
    i32 s = libc.enter();
    usize r = 0;
    unsafe { r = fwrite(p, size, n, f); }
    libc.leave(s);
    return r;
}

extern "C" c_char* quasar_fgets(c_char* str_, c_int n, c_void* f) {
    i32 s = libc.enter();
    c_char* r = null;
    unsafe { r = fgets(str_, n, f); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fputs(const c_char* str_, c_void* f) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fputs(str_, f); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fgetc(c_void* f) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fgetc(f); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fputc(c_int c, c_void* f) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = fputc(c, f); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_fseeko(c_void* f, i64 off, c_int whence) {
    if (darwin.whence_to_linux(i32(whence)) is some(w)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = fseeko(f, off, c_int(w)); }
        libc.leave(s);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

extern "C" i64 quasar_ftello(c_void* f) {
    i32 s = libc.enter();
    i64 r = 0;
    unsafe { r = ftello(f); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_remove(const c_char* path) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = remove(path); }
    libc.leave(s);
    return r;
}

extern "C" c_void* quasar_tmpfile() {
    i32 s = libc.enter();
    c_void* r = null;
    unsafe { r = tmpfile(); }
    libc.leave(s);
    return r;
}

extern "C" c_void* quasar_popen(const c_char* cmd, const c_char* mode) {
    i32 s = libc.enter();
    c_void* r = null;
    unsafe { r = popen(cmd, mode); }
    libc.leave(s);
    return r;
}

extern "C" c_int quasar_pclose(c_void* f) {
    i32 s = libc.enter();
    c_int r = 0;
    unsafe { r = pclose(f); }
    libc.leave(s);
    if (r > 0) return c_int(darwin.wait_status_from_linux(i32(r)));
    return r;
}

extern "C" i64 quasar_getline(c_char** line, usize* cap, c_void* f) {
    i32 s = libc.enter();
    i64 r = 0;
    unsafe { r = getline(line, cap, f); }
    libc.leave(s);
    return r;
}

// ---- the symbols ------------------------------------------------------------------------

// The shim for a Darwin symbol name, if this module has one.
public optional<u64> lookup(str n) {
    if (text.equals(n, "_open")) return some(libc.fn_addr(quasar_open));
    if (text.equals(n, "_openat")) return some(libc.fn_addr(quasar_openat));
    if (text.equals(n, "_creat")) return some(libc.fn_addr(quasar_creat));
    if (text.equals(n, "_close")) return some(libc.fn_addr(quasar_close));
    if (text.equals(n, "_read")) return some(libc.fn_addr(quasar_read));
    if (text.equals(n, "_write")) return some(libc.fn_addr(quasar_write));
    if (text.equals(n, "_pread")) return some(libc.fn_addr(quasar_pread));
    if (text.equals(n, "_pwrite")) return some(libc.fn_addr(quasar_pwrite));
    if (text.equals(n, "_lseek")) return some(libc.fn_addr(quasar_lseek));
    if (text.equals(n, "_fsync")) return some(libc.fn_addr(quasar_fsync));
    if (text.equals(n, "_ftruncate")) return some(libc.fn_addr(quasar_ftruncate));
    if (text.equals(n, "_truncate")) return some(libc.fn_addr(quasar_truncate));
    if (text.equals(n, "_dup")) return some(libc.fn_addr(quasar_dup));
    if (text.equals(n, "_dup2")) return some(libc.fn_addr(quasar_dup2));
    if (text.equals(n, "_pipe")) return some(libc.fn_addr(quasar_pipe));
    if (text.equals(n, "_isatty")) return some(libc.fn_addr(quasar_isatty));
    if (text.equals(n, "_unlink")) return some(libc.fn_addr(quasar_unlink));
    if (text.equals(n, "_unlinkat")) return some(libc.fn_addr(quasar_unlinkat));
    if (text.equals(n, "_mkdir")) return some(libc.fn_addr(quasar_mkdir));
    if (text.equals(n, "_mkdirat")) return some(libc.fn_addr(quasar_mkdirat));
    if (text.equals(n, "_rmdir")) return some(libc.fn_addr(quasar_rmdir));
    if (text.equals(n, "_rename")) return some(libc.fn_addr(quasar_rename));
    if (text.equals(n, "_renameat")) return some(libc.fn_addr(quasar_renameat));
    if (text.equals(n, "_access")) return some(libc.fn_addr(quasar_access));
    if (text.equals(n, "_faccessat")) return some(libc.fn_addr(quasar_faccessat));
    if (text.equals(n, "_chdir")) return some(libc.fn_addr(quasar_chdir));
    if (text.equals(n, "_fchdir")) return some(libc.fn_addr(quasar_fchdir));
    if (text.equals(n, "_getcwd")) return some(libc.fn_addr(quasar_getcwd));
    if (text.equals(n, "_readlink")) return some(libc.fn_addr(quasar_readlink));
    if (text.equals(n, "_symlink")) return some(libc.fn_addr(quasar_symlink));
    if (text.equals(n, "_link")) return some(libc.fn_addr(quasar_link));
    if (text.equals(n, "_chmod")) return some(libc.fn_addr(quasar_chmod));
    if (text.equals(n, "_fchmod")) return some(libc.fn_addr(quasar_fchmod));
    if (text.equals(n, "_realpath") || text.equals(n, "_realpath$DARWIN_EXTSN")) return some(libc.fn_addr(quasar_realpath));
    // Only the 64-bit-inode stat layout (what the macOS 10.6+ SDK uses on x86_64).
    if (text.equals(n, "_stat$INODE64")) return some(libc.fn_addr(quasar_stat));
    if (text.equals(n, "_lstat$INODE64")) return some(libc.fn_addr(quasar_lstat));
    if (text.equals(n, "_fstat$INODE64")) return some(libc.fn_addr(quasar_fstat));
    if (text.equals(n, "_fstatat$INODE64")) return some(libc.fn_addr(quasar_fstatat));
    if (text.equals(n, "_fcntl")) return some(libc.fn_addr(quasar_fcntl));
    if (text.equals(n, "_opendir$INODE64")) return some(libc.fn_addr(quasar_opendir));
    if (text.equals(n, "_fdopendir$INODE64")) return some(libc.fn_addr(quasar_fdopendir));
    if (text.equals(n, "_readdir$INODE64")) return some(libc.fn_addr(quasar_readdir));
    if (text.equals(n, "_closedir")) return some(libc.fn_addr(quasar_closedir));
    if (text.equals(n, "_rewinddir$INODE64")) return some(libc.fn_addr(quasar_rewinddir));
    if (text.equals(n, "_dirfd")) return some(libc.fn_addr(quasar_dirfd));
    if (text.equals(n, "_fopen")) return some(libc.fn_addr(quasar_fopen));
    if (text.equals(n, "_fdopen") || text.equals(n, "_fdopen$DARWIN_EXTSN")) return some(libc.fn_addr(quasar_fdopen));
    if (text.equals(n, "_freopen")) return some(libc.fn_addr(quasar_freopen));
    if (text.equals(n, "_fclose")) return some(libc.fn_addr(quasar_fclose));
    if (text.equals(n, "_fflush")) return some(libc.fn_addr(quasar_fflush));
    if (text.equals(n, "_fread")) return some(libc.fn_addr(quasar_fread));
    if (text.equals(n, "_fwrite")) return some(libc.fn_addr(quasar_fwrite));
    if (text.equals(n, "_fgets")) return some(libc.fn_addr(quasar_fgets));
    if (text.equals(n, "_fputs")) return some(libc.fn_addr(quasar_fputs));
    if (text.equals(n, "_fgetc") || text.equals(n, "_getc")) return some(libc.fn_addr(quasar_fgetc));
    if (text.equals(n, "_fputc") || text.equals(n, "_putc")) return some(libc.fn_addr(quasar_fputc));
    if (text.equals(n, "_fseeko")) return some(libc.fn_addr(quasar_fseeko));
    if (text.equals(n, "_ftello")) return some(libc.fn_addr(quasar_ftello));
    if (text.equals(n, "_remove")) return some(libc.fn_addr(quasar_remove));
    if (text.equals(n, "_tmpfile")) return some(libc.fn_addr(quasar_tmpfile));
    if (text.equals(n, "_popen") || text.equals(n, "_popen$DARWIN_EXTSN")) return some(libc.fn_addr(quasar_popen));
    if (text.equals(n, "_pclose")) return some(libc.fn_addr(quasar_pclose));
    if (text.equals(n, "_getline")) return some(libc.fn_addr(quasar_getline));
    return none;
}
