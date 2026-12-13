// emulator.system.mapfile: read-only memory maps of whole files, the input
// of the Mach-O parser. The map lives until the MappedFile is dropped.
@mode(controlled) module emulator.system.mapfile;
import core.ffi;
import emulator.core.error;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    c_int close(c_int fd);
    c_int fstat(c_int fd, u8* st);
    c_void* mmap(c_void* addr, usize len, c_int prot, c_int flags, c_int fd, i64 off);
    c_int munmap(c_void* addr, usize len);
    c_int* __errno_location();
}

i32 last_errno() { unsafe { return i32(*__errno_location()); } }

// struct stat on x86_64 glibc: 144 bytes, st_mode (u32) at 24, st_size
// (i64) at 48. Quasar's host is x86_64 Linux (ARCHITECTURE.md §2.1).
constexpr usize STAT_SIZE = 144;
constexpr usize ST_MODE = 24;
constexpr usize ST_SIZE = 48;
constexpr u32 S_IFMT = 0xf000;
constexpr u32 S_IFREG = 0x8000;
constexpr u32 S_IFDIR = 0x4000;
constexpr c_int O_RDONLY_CLOEXEC = 0x80000;
constexpr c_int PROT_READ = 1;
constexpr c_int MAP_PRIVATE = 2;

static u8[1] EMPTY = {0};

@nocopy public struct MappedFile { u8* data; usize len; }

impl MappedFile {
    public Self empty() { return Self{null, 0}; }
    public usize len(const Self& self) { return self->len; }
    // The file's bytes (empty for an empty file).
    public slice<const u8> bytes(const Self& self) {
        unsafe {
            if (self->data == null) {
                const u8* e = &EMPTY[0];
                return slice_from_raw(e, 0);
            }
            const u8* p = self->data;
            return slice_from_raw(p, self->len);
        }
    }
    // Gives the map up for the rest of the process (the loader keeps the
    // images it runs mapped until exit) and returns its bytes.
    public slice<const u8, 'static> keep(Self& self) {
        unsafe {
            if (self->data == null) {
                const u8* e = &EMPTY[0];
                return slice_from_raw(e, 0);
            }
            const u8* p = self->data;
            usize n = self->len;
            self->data = null;
            self->len = 0;
            return slice_from_raw(p, n);
        }
    }
    void drop(Self& self) {
        if (self->data != null) {
            unsafe { munmap(ptr_cast::<c_void*>(self->data), self->len); }
        }
    }
}

// What a path names, as far as inspection cares.
public enum Kind : u8 { Missing, Regular, Directory, Other }

public result<Kind, error.Error> kind_of(str path) {
    u8[4096] buf = {};
    const c_char* c = null;
    if (ffi.to_cstr(path, &mut buf) is some(p)) { c = p; } else {
        return err(error.make(error.Kind.Usage, "path is too long or contains a NUL byte"));
    }
    unsafe {
        c_int fd = open(c, O_RDONLY_CLOEXEC);
        if (fd < 0) {
            i32 e = last_errno();
            if (e == 2) return ok(Kind.Missing);
            return err(error.os(e, "{}", path));
        }
        u8[144] st = {};
        c_int r = fstat(fd, &mut st[0]);
        i32 e = last_errno();
        close(fd);
        if (r != 0) return err(error.os(e, "fstat {}", path));
        u32 mode = u32(st[ST_MODE]) | (u32(st[ST_MODE + 1]) << 8) | (u32(st[ST_MODE + 2]) << 16) | (u32(st[ST_MODE + 3]) << 24);
        if ((mode & S_IFMT) == S_IFREG) return ok(Kind.Regular);
        if ((mode & S_IFMT) == S_IFDIR) return ok(Kind.Directory);
        return ok(Kind.Other);
    }
}

// Maps the regular file at path read-only into out.
public result<void, error.Error> map(str path, MappedFile& out) {
    u8[4096] buf = {};
    const c_char* c = null;
    if (ffi.to_cstr(path, &mut buf) is some(p)) { c = p; } else {
        return err(error.make(error.Kind.Usage, "path is too long or contains a NUL byte"));
    }
    unsafe {
        c_int fd = open(c, O_RDONLY_CLOEXEC);
        if (fd < 0) return err(error.os(last_errno(), "cannot open {}", path));
        u8[144] st = {};
        if (fstat(fd, &mut st[0]) != 0) {
            i32 e = last_errno();
            close(fd);
            return err(error.os(e, "fstat {}", path));
        }
        u32 mode = u32(st[ST_MODE]) | (u32(st[ST_MODE + 1]) << 8) | (u32(st[ST_MODE + 2]) << 16) | (u32(st[ST_MODE + 3]) << 24);
        if ((mode & S_IFMT) != S_IFREG) {
            close(fd);
            return err(error.make(error.Kind.Unsupported, "{} is not a regular file", path));
        }
        u64 size = 0;
        for (usize i = 0; i < 8; i++) size = size | (u64(st[ST_SIZE + i]) << u64(8 * i));
        if (size == 0) {
            close(fd);
            out->data = null;
            out->len = 0;
            return ok();
        }
        c_void* p = mmap(null, usize(size), PROT_READ, MAP_PRIVATE, fd, 0);
        i32 e = last_errno();
        close(fd);
        if (addr(p) == ~usize(0)) return err(error.os(e, "cannot map {}", path));
        if (out->data != null) munmap(ptr_cast::<c_void*>(out->data), out->len);
        out->data = ptr_cast::<u8*>(p);
        out->len = usize(size);
    }
    return ok();
}
