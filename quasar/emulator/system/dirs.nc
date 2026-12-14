// emulator.system.dirs: the names in a host directory, sorted bytewise, and
// the path of the running program. NovaC's std.fs has no directory listing
// yet, so this calls glibc's opendir/readdir/closedir directly.
@mode(controlled) module emulator.system.dirs;
import core.ffi;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import emulator.core.error;
import emulator.core.text;

extern "C" {
    c_void* opendir(const c_char* path);
    u8* readdir(c_void* dir);
    c_int closedir(c_void* dir);
    i64 readlink(const c_char* path, c_char* buf, usize n);
    c_int* __errno_location();
}

i32 last_errno() { unsafe { return i32(*__errno_location()); } }
void clear_errno() { unsafe { *__errno_location() = 0; } }

// Bytewise order: negative when a sorts before b.
public i32 compare(str a, str b) {
    usize n = a.len < b.len ? a.len : b.len;
    for (usize i = 0; i < n; i++) {
        if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    if (a.len == b.len) return 0;
    return a.len < b.len ? -1 : 1;
}

// Linux x86_64 struct dirent: d_name starts at byte 19.
constexpr usize D_NAME = 19;

// Appends the names in the directory at path, except "." and "..", to out
// in sorted order (out is cleared first).
public result<void, error.Error> names(str path, Vec<String<Heap>, Heap>& out) {
    out->clear();
    u8[4096] buf = {};
    const c_char* c = null;
    if (ffi.to_cstr(path, &mut buf) is some(p)) { c = p; } else {
        return err(error.make(error.Kind.Usage, "path is too long or contains a NUL byte"));
    }
    c_void* d = null;
    unsafe { d = opendir(c); }
    if (d == null) return err(error.os(last_errno(), "cannot open directory {}", path));
    while (true) {
        clear_errno();
        u8* e = null;
        unsafe { e = readdir(d); }
        if (e == null) {
            i32 code = last_errno();
            unsafe { closedir(d); }
            if (code != 0) return err(error.os(code, "cannot read directory {}", path));
            return ok();
        }
        str name = "";
        unsafe { name = ffi.to_str(ptr_from_addr::<c_char>(addr(e) + D_NAME)); }
        if (text.equals(name, ".") || text.equals(name, "..")) continue;
        usize at = out->len();
        while (at > 0 && compare(out->at(at - 1)->as_str(), name) > 0) at--;
        out->insert(at, String::<Heap>.from(name, Heap.new()));
    }
    return ok();
}

// The absolute path of the running program (/proc/self/exe) into out;
// false when it cannot be read.
public bool self_exe(text.Fixed& out) {
    out->clear();
    u8[16] name = {};
    const c_char* link = null;
    if (ffi.to_cstr("/proc/self/exe", &mut name) is some(p)) { link = p; } else { return false; }
    u8[4096] buf = {};
    i64 n = 0;
    unsafe { n = readlink(link, ptr_cast::<c_char*>(&mut buf[0]), 4095); }
    if (n <= 0 || n >= 4095) return false;
    str all = &buf;
    return out->set(all.sub(0, usize(n)));
}
