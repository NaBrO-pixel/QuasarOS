// desktop.common.sys: the host calls the desktop programs need that NovaC's
// standard library does not have yet (environment, running a command,
// directories, rename, symbolic links), made directly to glibc as the emulator's system/
// layer does. Every call checks its result; errors carry errno.
@mode(controlled) module desktop.common.sys;
import core.ffi;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};

extern "C" {
    c_char* getenv(const c_char* name);
    c_void* popen(const c_char* command, const c_char* mode);
    c_int pclose(c_void* stream);
    usize fread(u8* buf, usize size, usize n, c_void* stream);
    c_int mkdir(const c_char* path, u32 mode);
    c_int rename(const c_char* from, const c_char* to);
    c_void* opendir(const c_char* path);
    u8* readdir(c_void* dir);
    c_int closedir(c_void* dir);
    c_char* strerror(c_int code);
    c_int* __errno_location();
    c_int symlink(const c_char* target, const c_char* path);
    isize readlink(const c_char* path, u8* buf, usize size);
}

public i32 errno() { unsafe { return i32(*__errno_location()); } }
void clear_errno() { unsafe { *__errno_location() = 0; } }

// A description of errno code, from strerror.
public str<'static> describe(i32 code) {
    unsafe { return ffi.to_str(strerror(c_int(code))); }
}

constexpr usize PATH_BUF = 4096;

// The environment variable name, when it is set and not empty.
public optional<str<'static>> env(str name) {
    u8[256] buf = {};
    if (ffi.to_cstr(name, &mut buf) is some(c)) {
        unsafe {
            c_char* v = getenv(c);
            if (v == null) return none;
            str<'static> s = ffi.to_str(v);
            if (s.len == 0) return none;
            return some(s);
        }
    }
    return none;
}

// Runs command with /bin/sh (popen), appending its standard output to out.
// Its standard error is ours. Returns the exit status, 128 + the signal if
// it was killed, or -errno if it could not be started.
public i32 run(str command, String<Heap>& out) {
    u8[8192] buf = {};
    const c_char* c = null;
    if (ffi.to_cstr(command, &mut buf) is some(p)) { c = p; } else { return -22; }
    u8[2] mode = {'r', 0};
    c_void* f = null;
    unsafe { f = popen(c, ptr_cast::<const c_char*>(&mode[0])); }
    if (f == null) return -errno();
    u8[4096] chunk = {};
    while (true) {
        usize n = 0;
        unsafe { n = fread(&mut chunk[0], 1, 4096, f); }
        if (n == 0) break;
        str part = &chunk;
        out->push_str(part.sub(0, n));
    }
    c_int st = 0;
    unsafe { st = pclose(f); }
    if (st < 0) return -errno();
    i32 s = i32(st);
    if ((s & 0x7f) == 0) return (s >> 8) & 0xff;
    return 128 + (s & 0x7f);
}

// mkdir -p path (mode 0755 for what it creates). 0, or -errno.
public i32 make_dirs(str path) {
    if (path.len == 0 || path.len >= PATH_BUF) return -36;
    u8[4096] buf = {};
    for (usize i = 1; i <= path.len; i++) {
        if (i < path.len && path[i] != '/') continue;
        if (ffi.to_cstr(path.sub(0, i), &mut buf) is some(c)) {
            c_int r = 0;
            unsafe { r = mkdir(c, 0o755); }
            if (r != 0 && errno() != 17) return -errno();   // 17: EEXIST
        } else {
            return -22;
        }
    }
    return 0;
}

// rename(2). 0, or -errno.
public i32 move(str from, str to) {
    u8[4096] a = {};
    u8[4096] b = {};
    if (ffi.to_cstr(from, &mut a) is some(ca)) {
        if (ffi.to_cstr(to, &mut b) is some(cb)) {
            c_int r = 0;
            unsafe { r = rename(ca, cb); }
            return r == 0 ? 0 : -errno();
        }
    }
    return -22;
}

// Linux x86_64 struct dirent: d_name starts at byte 19.
constexpr usize D_NAME = 19;

// The names in directory path, except "." and "..", appended to out (in
// directory order). 0, or -errno.
public i32 names(str path, Vec<String<Heap>, Heap>& out) {
    u8[4096] buf = {};
    const c_char* c = null;
    if (ffi.to_cstr(path, &mut buf) is some(p)) { c = p; } else { return -22; }
    c_void* d = null;
    unsafe { d = opendir(c); }
    if (d == null) return -errno();
    while (true) {
        clear_errno();
        u8* e = null;
        unsafe { e = readdir(d); }
        if (e == null) {
            i32 code = errno();
            unsafe { closedir(d); }
            return code == 0 ? 0 : -code;
        }
        str name = "";
        unsafe { name = ffi.to_str(ptr_from_addr::<c_char>(addr(e) + D_NAME)); }
        if (name == "." || name == "..") continue;
        out->push(String::<Heap>.from(name, Heap.new()));
    }
    return 0;
}

// symlink(2): a symbolic link at path pointing to target. 0, or -errno.
public i32 make_link(str target, str path) {
    u8[4096] a = {};
    u8[4096] b = {};
    if (ffi.to_cstr(target, &mut a) is some(ct)) {
        if (ffi.to_cstr(path, &mut b) is some(cp)) {
            c_int r = 0;
            unsafe { r = symlink(ct, cp); }
            return r == 0 ? 0 : -errno();
        }
    }
    return -22;
}

// readlink(2): the target of the symbolic link at path, replacing out's
// contents. 0, or -errno (-22, EINVAL, when path is not a link; -2,
// ENOENT, when it does not exist).
public i32 link_target(str path, String<Heap>& out) {
    u8[4096] a = {};
    u8[4096] t = {};
    if (ffi.to_cstr(path, &mut a) is some(cp)) {
        isize n = 0;
        unsafe { n = readlink(cp, &mut t[0], 4096); }
        if (n < 0) return -errno();
        if (n >= 4096) return -36;   // ENAMETOOLONG
        str all = &t;
        out->clear();
        out->push_str(all.sub(0, usize(n)));
        return 0;
    }
    return -22;
}
