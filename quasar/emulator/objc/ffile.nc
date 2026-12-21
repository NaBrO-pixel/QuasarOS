// emulator.objc.ffile: NSFileManager, NSDirectoryEnumerator, the file
// attribute keys, and reading and writing NSData and NSString with files
// and file URLs (docs/FOUNDATION.md F3b), after Apple's documentation of
// these classes and of the Cocoa error codes.
//
// - Paths are used on the host as given (Quasar does not translate them;
//   FD-4 only moves the search-path directories).
// - Errors are NSErrors in NSCocoaErrorDomain with the documented codes
//   (4 no such file for removing, moving and linking; 256/257/258/260 for
//   reading; 512/513/514/516/640/642 for writing; 261 and 517 for text
//   encodings; 262 and 518 for URLs that are not file URLs), userInfo
//   NSFilePath and NSUnderlyingError (NSPOSIXErrorDomain, the macOS errno).
// - Directory listings are sorted by name (macOS gives the file system's
//   order, which programs may not rely on).
// - Atomic writes go to a temporary file beside the destination, then
//   rename(2) it into place.
@mode(controlled) module emulator.objc.ffile;
import core.ffi;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.date;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.error;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.url;
import emulator.libraries.foundation;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fstring;
import emulator.objc.fvalue;
import emulator.objc.nsobject;
import emulator.runtime.darwin;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    i64 read(c_int fd, c_void* buf, usize n);
    i64 write(c_int fd, const c_void* buf, usize n);
    c_int close(c_int fd);
    c_int stat(const c_char* path, u8* st);
    c_int lstat(const c_char* path, u8* st);
    c_int fstat(c_int fd, u8* st);
    c_int mkdir(const c_char* path, u32 mode);
    c_int rmdir(const c_char* path);
    c_int unlink(const c_char* path);
    c_int rename(const c_char* from, const c_char* to);
    c_int symlink(const c_char* target, const c_char* path);
    isize readlink(const c_char* path, c_char* buf, usize n);
    c_int link(const c_char* from, const c_char* to);
    c_void* opendir(const c_char* path);
    u8* readdir(c_void* dir);
    c_int closedir(c_void* dir);
    c_int access(const c_char* path, c_int mode);
    c_char* getcwd(c_char* buf, usize size);
    c_int chdir(const c_char* path);
    c_int chmod(const c_char* path, u32 mode);
    c_int fchmod(c_int fd, u32 mode);
    c_int utimensat(c_int dirfd, const c_char* path, const i64* times, c_int flags);
    c_int fsync(c_int fd);
    c_void* getpwuid(u32 uid);
    c_void* getgrgid(u32 gid);
    u32 umask(u32 mask);
    c_int* __errno_location();
    i32 getpid();
}
i32 darwin_pid() { unsafe { return getpid(); } }

// ---- host helpers ---------------------------------------------------------------------------

constexpr c_int O_RDONLY = 0;
constexpr c_int O_WRONLY = 1;
constexpr c_int O_CREAT = 0x40;
constexpr c_int O_EXCL = 0x80;
constexpr c_int O_TRUNC = 0x200;
constexpr c_int O_CLOEXEC = 0x80000;
constexpr c_int O_NOFOLLOW = 0x20000;
constexpr u32 S_IFMT = 0xf000;
constexpr u32 S_IFDIR = 0x4000;
constexpr u32 S_IFREG = 0x8000;
constexpr u32 S_IFLNK = 0xa000;
constexpr u32 S_IFCHR = 0x2000;
constexpr u32 S_IFBLK = 0x6000;
constexpr u32 S_IFSOCK = 0xc000;
constexpr u32 S_IFIFO = 0x1000;

public i32 host_errno() { unsafe { return i32(*__errno_location()); } }
const c_char* cp(u64 a) { unsafe { return ptr_from_addr::<c_char>(usize(a)); } }

// A NUL-terminated copy of CFString s's UTF-8 bytes in b; its address.
public u64 cpath(u64 s, buf.Buf& b) {
    b->len = 0;
    string.utf8(s, b);
    buf.byte(b, 0);
    return b->p;
}

// struct stat on x86_64 Linux (144 bytes).
public struct Stat {
    public u8[144] b;
}
public u64 st64(const Stat& s, usize at) {
    u64 v = 0;
    for (usize i = 0; i < 8; i++) v = v | (u64(s->b[at + i]) << (8 * u64(i)));
    return v;
}
public u32 st_mode(const Stat& s) { return u32(st64(s, 24) & 0xffffffff); }
public u32 st_uid(const Stat& s) { return u32(st64(s, 28) & 0xffffffff); }
public u32 st_gid(const Stat& s) { return u32(st64(s, 32) & 0xffffffff); }
// stat (follow true) or lstat of NUL-terminated path at p; false with errno set.
public bool host_stat(u64 p, bool follow, Stat& s) {
    c_int r = 0;
    unsafe {
        if (follow) {
            r = stat(cp(p), &mut s->b[0]);
        } else {
            r = lstat(cp(p), &mut s->b[0]);
        }
    }
    return r == 0;
}

// ---- errors ------------------------------------------------------------------------------------

public constexpr i64 E_NO_SUCH_FILE = 4;
public constexpr i64 E_READ_UNKNOWN = 256;
public constexpr i64 E_READ_NO_PERMISSION = 257;
public constexpr i64 E_READ_INVALID_NAME = 258;
public constexpr i64 E_READ_NO_SUCH_FILE = 260;
public constexpr i64 E_READ_ENCODING = 261;
public constexpr i64 E_READ_SCHEME = 262;
public constexpr i64 E_WRITE_UNKNOWN = 512;
public constexpr i64 E_WRITE_NO_PERMISSION = 513;
public constexpr i64 E_WRITE_INVALID_NAME = 514;
public constexpr i64 E_WRITE_EXISTS = 516;
public constexpr i64 E_WRITE_ENCODING = 517;
public constexpr i64 E_WRITE_SCHEME = 518;
public constexpr i64 E_WRITE_NO_SPACE = 640;
public constexpr i64 E_WRITE_READ_ONLY = 642;

// The Cocoa code for host errno e in a reading (write false) or writing operation.
public i64 code_for(i32 e, bool writing) {
    if (!writing) {
        if (e == 2 || e == 20) return E_READ_NO_SUCH_FILE;   // ENOENT, ENOTDIR on a component
        if (e == 13 || e == 1) return E_READ_NO_PERMISSION;
        if (e == 36) return E_READ_INVALID_NAME;
        return E_READ_UNKNOWN;
    }
    if (e == 2) return E_NO_SUCH_FILE;
    if (e == 17 || e == 39) return E_WRITE_EXISTS;   // EEXIST, ENOTEMPTY
    if (e == 13 || e == 1) return E_WRITE_NO_PERMISSION;
    if (e == 36) return E_WRITE_INVALID_NAME;
    if (e == 28) return E_WRITE_NO_SPACE;
    if (e == 30) return E_WRITE_READ_ONLY;
    return E_WRITE_UNKNOWN;
}

// A Cocoa error (+1): code, the path (a CFString, or 0) and, when errno e
// is not 0, the underlying POSIX error with macOS's number.
public u64 make_error(i64 code, u64 path, i32 e) {
    u64 info = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    if (path != 0) dictionary.add(info, error.constant(error.FILE_PATH), path);
    if (e != 0) {
        u64 under = error.make(error.constant(error.DOMAIN_POSIX), i64(darwin.errno_to_darwin(e)), 0);
        dictionary.add(info, error.constant(error.UNDERLYING_ERROR), under);
        object.release(under);
    }
    u64 r = error.make(error.constant(error.DOMAIN_COCOA), code, info);
    object.release(info);
    return r;
}
// Stores an autoreleased error at out (an NSError **, may be 0).
public void put_error(u64 out, i64 code, u64 path, i32 e) {
    if (out == 0) return;
    classes.wr(out, fbase.ar(make_error(code, path, e)));
}
// The same for the current errno, reading or writing.
public void put_errno(u64 out, u64 path, bool writing) {
    i32 e = host_errno();
    put_error(out, code_for(e, writing), path, e);
}

void need_path(u64 p, str what) {
    if (p == 0 || !string.is_string(p)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** ");
        buf.text(&mut b, what);
        buf.text(&mut b, p == 0 ? ": nil path" : ": the path is not a string");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

// ---- whole files --------------------------------------------------------------------------------

// Reads the file at NUL-terminated path p into a new CFData (+1), or 0
// with errno set.
public u64 read_file(u64 p) {
    c_int fd = 0;
    unsafe { fd = open(cp(p), O_RDONLY | O_CLOEXEC); }
    if (fd < 0) return 0;
    u64 d = cfdata.quasar_CFDataCreateMutable(0, 0);
    u8[65536] chunk = {};
    bool ok = true;
    while (true) {
        i64 n = 0;
        unsafe { n = read(fd, ptr_cast::<c_void*>(&mut chunk[0]), 65536); }
        if (n < 0) {
            if (host_errno() == 4) continue;
            ok = false;
            break;
        }
        if (n == 0) break;
        unsafe { cfdata.quasar_CFDataAppendBytes(d, u64(usize(addr(&chunk[0]))), n); }
    }
    i32 saved = host_errno();
    unsafe { close(fd); }
    if (!ok) {
        object.release(d);
        unsafe { *__errno_location() = c_int(saved); }
        return 0;
    }
    return d;
}

c_int write_all(c_int fd, u64 bytes, i64 n) {
    i64 done = 0;
    while (done < n) {
        i64 w = 0;
        unsafe { w = write(fd, ptr_from_addr::<c_void>(usize(bytes + u64(done))), usize(n - done)); }
        if (w < 0) {
            if (host_errno() == 4) continue;
            return -1;
        }
        done = done + w;
    }
    return 0;
}

// The mode a new file gets: an existing file's, else 0666 less the umask.
u32 new_mode(u64 p) {
    Stat s = Stat{.b = {}};
    if (host_stat(p, true, &mut s)) return st_mode(&s) & 0xfff;
    u32 m = 0;
    unsafe {
        m = umask(0o22);
        umask(m);
    }
    return 0o666 & ~m;
}

// Writes n bytes at bytes to NUL-terminated path p. atomic: through a
// temporary file renamed into place; exclusive: fail if p exists. False
// with errno set.
public bool write_file(u64 p, u64 bytes, i64 n, bool atomic, bool exclusive) {
    if (exclusive) {
        Stat s = Stat{.b = {}};
        if (host_stat(p, false, &mut s)) {
            unsafe { *__errno_location() = 17; }
            return false;
        }
    }
    u32 mode = new_mode(p);
    if (!atomic) {
        c_int fd = 0;
        unsafe { fd = open(cp(p), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | (exclusive ? O_EXCL : 0), mode); }
        if (fd < 0) return false;
        bool ok = write_all(fd, bytes, n) == 0;
        i32 e = host_errno();
        unsafe { close(fd); }
        unsafe { *__errno_location() = c_int(e); }
        return ok;
    }
    // "<path>.quasar-<pid>-<k>" beside the file.
    buf.Buf t = buf.make();
    usize plen = 0;
    while (base.load8(p + u64(plen)) != 0) plen++;
    c_int fd = -1;
    for (u32 k = 0; k < 100 && fd < 0; k++) {
        t.len = 0;
        buf.bytes(&mut t, p, plen);
        buf.text(&mut t, ".quasar-");
        buf.unsigned(&mut t, u64(darwin_pid()));
        buf.byte(&mut t, u8('-'));
        buf.unsigned(&mut t, u64(k));
        buf.byte(&mut t, 0);
        unsafe { fd = open(cp(t.p), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode); }
        if (fd < 0 && host_errno() != 17) break;
    }
    if (fd < 0) {
        buf.release(&mut t);
        return false;
    }
    bool ok = write_all(fd, bytes, n) == 0;
    unsafe {
        if (ok) ok = fsync(fd) == 0;
    }
    i32 e = host_errno();
    unsafe { close(fd); }
    if (ok) {
        unsafe { ok = rename(cp(t.p), cp(p)) == 0; }
        e = host_errno();
    }
    if (!ok) {
        unsafe { unlink(cp(t.p)); }
    }
    buf.release(&mut t);
    unsafe { *__errno_location() = c_int(e); }
    return ok;
}

// The path of URL u (a file URL) as a CFString (+1), or 0.
public u64 url_path(u64 u) {
    if (u == 0 || !url.is_url(u)) return 0;
    buf.Buf b = buf.make();
    u64 r = 0;
    if (url.file_path_into(u, &mut b)) {
        r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        if (r == 0) r = string.from_bytes(b.p, b.len, string.ENC_LATIN1);
    }
    buf.release(&mut b);
    return r;
}

// ---- NSData and NSString with files ------------------------------------------------------------

public u64 data_from_path(u64 path, u64 err_out) {
    buf.Buf b = buf.make();
    u64 d = read_file(cpath(path, &mut b));
    if (d == 0) put_errno(err_out, path, false);
    buf.release(&mut b);
    return d;
}
public u64 data_from_url(u64 u, u64 err_out, str what) {
    if (u == 0) fbase.raise(fbase.INVALID_ARGUMENT, what);
    u64 p = url_path(u);
    if (p == 0) {
        put_error(err_out, E_READ_SCHEME, 0, 0);
        return 0;
    }
    u64 d = data_from_path(p, err_out);
    object.release(p);
    return d;
}
u64 immutable(u64 d) {
    if (d == 0) return 0;
    u64 c = cfdata.quasar_CFDataCreateCopy(0, d);
    object.release(d);
    return c;
}
extern "C" u64 quasar_NSData_withContentsOfFile(u64 c, u64 cmd, u64 p) {
    need_path(p, "+[NSData dataWithContentsOfFile:]");
    u64 d = immutable(data_from_path(p, 0));
    return d == 0 ? 0 : fbase.ar(d);
}
extern "C" u64 quasar_NSData_withContentsOfFileOptions(u64 c, u64 cmd, u64 p, u64 opts, u64 err) {
    need_path(p, "+[NSData dataWithContentsOfFile:options:error:]");
    u64 d = immutable(data_from_path(p, err));
    return d == 0 ? 0 : fbase.ar(d);
}
extern "C" u64 quasar_NSData_withContentsOfURL(u64 c, u64 cmd, u64 u) {
    u64 d = immutable(data_from_url(u, 0, "*** +[NSData dataWithContentsOfURL:]: nil URL"));
    return d == 0 ? 0 : fbase.ar(d);
}
extern "C" u64 quasar_NSData_withContentsOfURLOptions(u64 c, u64 cmd, u64 u, u64 opts, u64 err) {
    u64 d = immutable(data_from_url(u, err, "*** +[NSData dataWithContentsOfURL:options:error:]: nil URL"));
    return d == 0 ? 0 : fbase.ar(d);
}
extern "C" u64 quasar_NSData_initWithContentsOfFile(u64 o, u64 cmd, u64 p) {
    bool m = fvalue.mutable_placeholder(o);
    fbase.drop(o);
    need_path(p, "-[NSData initWithContentsOfFile:]");
    u64 d = data_from_path(p, 0);
    return m ? d : immutable(d);
}
extern "C" u64 quasar_NSData_initWithContentsOfURL(u64 o, u64 cmd, u64 u) {
    bool m = fvalue.mutable_placeholder(o);
    fbase.drop(o);
    u64 d = data_from_url(u, 0, "*** -[NSData initWithContentsOfURL:]: nil URL");
    return m ? d : immutable(d);
}
extern "C" u64 quasar_NSMutableData_withContentsOfFile(u64 c, u64 cmd, u64 p) {
    need_path(p, "+[NSMutableData dataWithContentsOfFile:]");
    u64 d = data_from_path(p, 0);
    return d == 0 ? 0 : fbase.ar(d);
}

// NSDataWritingAtomic 1, NSDataWritingWithoutOverwriting 2.
public bool data_to_path(u64 d, u64 path, u64 opts, u64 err_out) {
    buf.Buf b = buf.make();
    bool ok = write_file(cpath(path, &mut b), cfdata.bytes(d), cfdata.length(d), (opts & 1) != 0, (opts & 2) != 0);
    if (!ok) put_errno(err_out, path, true);
    buf.release(&mut b);
    return ok;
}
public bool data_to_url(u64 d, u64 u, u64 opts, u64 err_out) {
    u64 p = url_path(u);
    if (p == 0) {
        put_error(err_out, E_WRITE_SCHEME, 0, 0);
        return false;
    }
    bool ok = data_to_path(d, p, opts, err_out);
    object.release(p);
    return ok;
}
extern "C" u8 quasar_NSData_writeToFile(u64 d, u64 cmd, u64 p, u8 atomic) {
    need_path(p, "-[NSData writeToFile:atomically:]");
    return data_to_path(d, p, atomic != 0 ? 1 : 0, 0) ? 1 : 0;
}
extern "C" u8 quasar_NSData_writeToFileOptions(u64 d, u64 cmd, u64 p, u64 opts, u64 err) {
    need_path(p, "-[NSData writeToFile:options:error:]");
    return data_to_path(d, p, opts, err) ? 1 : 0;
}
extern "C" u8 quasar_NSData_writeToURL(u64 d, u64 cmd, u64 u, u8 atomic) { return data_to_url(d, u, atomic != 0 ? 1 : 0, 0) ? 1 : 0; }
extern "C" u8 quasar_NSData_writeToURLOptions(u64 d, u64 cmd, u64 u, u64 opts, u64 err) { return data_to_url(d, u, opts, err) ? 1 : 0; }

// Text from file bytes: in NSStringEncoding enc, or (enc 0) guessed from
// a byte order mark, else UTF-8; *used gets the encoding. +1 or 0.
u64 text_of(u64 d, u64 enc, u64 used) {
    u64 p = cfdata.bytes(d);
    i64 n = cfdata.length(d);
    u64 e = enc;
    u64 skip = 0;
    if (e == 0) {
        e = 4;
        if (n >= 2 && base.load8(p) == 0xff && base.load8(p + 1) == 0xfe) {
            e = 0x94000100;
            skip = 2;
        } else if (n >= 2 && base.load8(p) == 0xfe && base.load8(p + 1) == 0xff) {
            e = 0x90000100;
            skip = 2;
        } else if (n >= 3 && base.load8(p) == 0xef && base.load8(p + 1) == 0xbb && base.load8(p + 2) == 0xbf) {
            skip = 3;
        }
    }
    u32 cf = fstring.cf_encoding(e);
    if (cf == 0xffffffff) return 0;
    u64 s = n - i64(skip) == 0 ? string.from_str("") : string.from_bytes(p + skip, usize(n - i64(skip)), cf);
    if (s != 0 && used != 0) classes.wr(used, e);
    return s;
}
u64 string_from(u64 path, u64 u, u64 enc, u64 used, u64 err_out) {
    u64 d = 0;
    u64 p = path;
    if (u != 0) {
        p = url_path(u);
        if (p == 0) {
            put_error(err_out, E_READ_SCHEME, 0, 0);
            return 0;
        }
    }
    d = data_from_path(p, err_out);
    u64 s = 0;
    if (d != 0) {
        s = text_of(d, enc, used);
        if (s == 0) put_error(err_out, E_READ_ENCODING, p, 0);
        object.release(d);
    }
    if (u != 0) object.release(p);
    return s;
}
extern "C" u64 quasar_NSString_withContentsOfFile(u64 c, u64 cmd, u64 p, u64 enc, u64 err) {
    need_path(p, "+[NSString stringWithContentsOfFile:encoding:error:]");
    u64 s = string_from(p, 0, enc == 0 ? 0xffff : enc, 0, err);
    return s == 0 ? 0 : fbase.ar(fstring.of_class(c, s));
}
extern "C" u64 quasar_NSString_withContentsOfFileUsed(u64 c, u64 cmd, u64 p, u64 used, u64 err) {
    need_path(p, "+[NSString stringWithContentsOfFile:usedEncoding:error:]");
    u64 s = string_from(p, 0, 0, used, err);
    return s == 0 ? 0 : fbase.ar(fstring.of_class(c, s));
}
extern "C" u64 quasar_NSString_withContentsOfURL(u64 c, u64 cmd, u64 u, u64 enc, u64 err) {
    if (u == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSString stringWithContentsOfURL:encoding:error:]: nil URL");
    u64 s = string_from(0, u, enc == 0 ? 0xffff : enc, 0, err);
    return s == 0 ? 0 : fbase.ar(fstring.of_class(c, s));
}
extern "C" u64 quasar_NSString_initWithContentsOfFile(u64 o, u64 cmd, u64 p, u64 enc, u64 err) {
    need_path(p, "-[NSString initWithContentsOfFile:encoding:error:]");
    u64 s = string_from(p, 0, enc == 0 ? 0xffff : enc, 0, err);
    if (s == 0) {
        fbase.drop(o);
        return 0;
    }
    return fstring.init_result(o, s);
}
extern "C" u64 quasar_NSString_initWithContentsOfURL(u64 o, u64 cmd, u64 u, u64 enc, u64 err) {
    if (u == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSString initWithContentsOfURL:encoding:error:]: nil URL");
    u64 s = string_from(0, u, enc == 0 ? 0xffff : enc, 0, err);
    if (s == 0) {
        fbase.drop(o);
        return 0;
    }
    return fstring.init_result(o, s);
}
bool string_to(u64 s, u64 path, u64 u, u8 atomic, u64 enc, u64 err_out) {
    u64 p = path;
    if (u != 0) {
        p = url_path(u);
        if (p == 0) {
            put_error(err_out, E_WRITE_SCHEME, 0, 0);
            return false;
        }
    }
    buf.Buf b = buf.make();
    bool ok = false;
    u32 cf = fstring.cf_encoding(enc);
    if (cf == 0xffffffff || !string.encode(s, cf, &mut b)) {
        put_error(err_out, E_WRITE_ENCODING, p, 0);
    } else {
        buf.Buf z = buf.make();
        ok = write_file(cpath(p, &mut z), b.p, i64(b.len), atomic != 0, false);
        if (!ok) put_errno(err_out, p, true);
        buf.release(&mut z);
    }
    buf.release(&mut b);
    if (u != 0) object.release(p);
    return ok;
}
extern "C" u8 quasar_NSString_writeToFile(u64 s, u64 cmd, u64 p, u8 atomic, u64 enc, u64 err) {
    need_path(p, "-[NSString writeToFile:atomically:encoding:error:]");
    return string_to(s, p, 0, atomic, enc, err) ? 1 : 0;
}
extern "C" u8 quasar_NSString_writeToURL(u64 s, u64 cmd, u64 u, u8 atomic, u64 enc, u64 err) {
    if (u == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSString writeToURL:atomically:encoding:error:]: nil URL");
    return string_to(s, 0, u, atomic, enc, err) ? 1 : 0;
}

// ---- attribute keys ------------------------------------------------------------------------------

public constexpr u32 K_TYPE = 0;
public constexpr u32 K_SIZE = 1;
public constexpr u32 K_MODIFIED = 2;
public constexpr u32 K_CREATED = 3;
public constexpr u32 K_PERMISSIONS = 4;
public constexpr u32 K_OWNER_ID = 5;
public constexpr u32 K_GROUP_ID = 6;
public constexpr u32 K_OWNER_NAME = 7;
public constexpr u32 K_GROUP_NAME = 8;
public constexpr u32 K_LINKS = 9;
public constexpr u32 K_SYSTEM_NUMBER = 10;
public constexpr u32 K_FILE_NUMBER = 11;
public constexpr u32 K_T_DIRECTORY = 12;
public constexpr u32 K_T_REGULAR = 13;
public constexpr u32 K_T_SYMLINK = 14;
public constexpr u32 K_T_CHARACTER = 15;
public constexpr u32 K_T_BLOCK = 16;
public constexpr u32 K_T_SOCKET = 17;
public constexpr u32 K_T_UNKNOWN = 18;
public constexpr u32 KEYS = 19;

public str<'static> key_text(u32 k) {
    switch (k) {
        case 0: return "NSFileType";
        case 1: return "NSFileSize";
        case 2: return "NSFileModificationDate";
        case 3: return "NSFileCreationDate";
        case 4: return "NSFilePosixPermissions";
        case 5: return "NSFileOwnerAccountID";
        case 6: return "NSFileGroupOwnerAccountID";
        case 7: return "NSFileOwnerAccountName";
        case 8: return "NSFileGroupOwnerAccountName";
        case 9: return "NSFileReferenceCount";
        case 10: return "NSFileSystemNumber";
        case 11: return "NSFileSystemFileNumber";
        case 12: return "NSFileTypeDirectory";
        case 13: return "NSFileTypeRegular";
        case 14: return "NSFileTypeSymbolicLink";
        case 15: return "NSFileTypeCharacterSpecial";
        case 16: return "NSFileTypeBlockSpecial";
        case 17: return "NSFileTypeSocket";
        default: return "NSFileTypeUnknown";
    }
}
static u64[19] KEY_CELLS = {};
public u64 key_cell(u32 k) {
    unsafe {
        if (KEY_CELLS[usize(k)] == 0) {
            u64 s = string.from_str(key_text(k));
            base.store32(s + 12, 0xffffffff);
            KEY_CELLS[usize(k)] = s;
        }
        return u64(addr(&KEY_CELLS[usize(k)]));
    }
}
public u64 key(u32 k) { return base.load64(key_cell(k)); }

u64 type_value(u32 mode) {
    u32 t = mode & S_IFMT;
    if (t == S_IFDIR) return key(K_T_DIRECTORY);
    if (t == S_IFREG) return key(K_T_REGULAR);
    if (t == S_IFLNK) return key(K_T_SYMLINK);
    if (t == S_IFCHR) return key(K_T_CHARACTER);
    if (t == S_IFBLK) return key(K_T_BLOCK);
    if (t == S_IFSOCK) return key(K_T_SOCKET);
    return key(K_T_UNKNOWN);
}
void put_num(u64 d, u32 k, i64 v) {
    u64 n = number.make_int(v);
    dictionary.add(d, key(k), n);
    object.release(n);
}
void put_name(u64 d, u32 k, c_void* entry) {
    if (entry == null) return;
    c_char* name = null;
    unsafe { name = *ptr_cast::<c_char**>(entry); }
    if (name == null) return;
    u64 s = 0;
    unsafe { s = string.from_str(ffi.to_str(name)); }
    dictionary.add(d, key(k), s);
    object.release(s);
}
f64 stat_time(const Stat& s, usize at) {
    i64 sec = base.int64(st64(s, at));
    i64 nsec = base.int64(st64(s, at + 8));
    return f64(sec) + f64(nsec) / 1000000000.0 - f64(civil.SINCE_1970);
}
// The attribute dictionary (+1) of a stat result.
public u64 attributes(const Stat& s) {
    u64 d = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    u32 mode = st_mode(s);
    dictionary.add(d, key(K_TYPE), type_value(mode));
    put_num(d, K_SIZE, base.int64(st64(s, 48)));
    u64 m = date.make(stat_time(s, 88));
    dictionary.add(d, key(K_MODIFIED), m);
    object.release(m);
    // Linux's stat has no creation time; the status-change time stands in.
    u64 c = date.make(stat_time(s, 104));
    dictionary.add(d, key(K_CREATED), c);
    object.release(c);
    put_num(d, K_PERMISSIONS, i64(mode & 0xfff));
    put_num(d, K_OWNER_ID, i64(st_uid(s)));
    put_num(d, K_GROUP_ID, i64(st_gid(s)));
    unsafe {
        put_name(d, K_OWNER_NAME, getpwuid(st_uid(s)));
        put_name(d, K_GROUP_NAME, getgrgid(st_gid(s)));
    }
    put_num(d, K_LINKS, base.int64(st64(s, 16)));
    put_num(d, K_SYSTEM_NUMBER, base.int64(st64(s, 0)));
    put_num(d, K_FILE_NUMBER, base.int64(st64(s, 8)));
    return d;
}

// ---- directory listings ------------------------------------------------------------------------

// The names in directory p (NUL-terminated), sorted, without "." and "..":
// a CFArray (+1), or 0 with errno set.
public u64 list_dir(u64 p) {
    c_void* dir = null;
    unsafe { dir = opendir(cp(p)); }
    if (dir == null) return 0;
    u64 a = array.make(object.array_callbacks(), true);
    while (true) {
        u8* e = null;
        unsafe { e = readdir(dir); }
        if (e == null) break;
        str<'static> name = "";
        unsafe { name = ffi.to_str(ptr_from_addr::<c_char>(addr(e) + 19)); }
        if (base.same(name, ".") || base.same(name, "..")) continue;
        u64 s = string.from_bytes(u64(usize(addr(name.as_ptr()))), name.len, string.ENC_UTF8);
        if (s == 0) s = string.from_bytes(u64(usize(addr(name.as_ptr()))), name.len, string.ENC_LATIN1);
        // Insertion in order.
        i64 at = array.count(a);
        while (at > 0 && string.compare_range(array.value(a, at - 1), 0, string.length(array.value(a, at - 1)), s, 0) > 0) at--;
        array.insert(a, at, s);
        object.release(s);
    }
    unsafe { closedir(dir); }
    return a;
}

// path + "/" + name as a new CFString (+1).
public u64 join(u64 path, u64 name) {
    u64 m = string.empty_mutable();
    string.append(m, path);
    i64 n = string.length(path);
    if (n == 0 || string.at(path, n - 1) != u16('/')) string.append_str(m, "/");
    string.append(m, name);
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return r;
}

// Appends to out (a mutable CFArray) every path below dir (CFString)
// relative to it, prefixed with rel, in pre-order; levels gets each
// entry's depth (1 for the top). Symbolic links are not followed.
void walk(u64 dir, u64 rel, i64 level, u64 out, u64 levels) {
    buf.Buf b = buf.make();
    u64 names = list_dir(cpath(dir, &mut b));
    buf.release(&mut b);
    if (names == 0) return;
    for (i64 i = 0; i < array.count(names); i++) {
        u64 name = array.value(names, i);
        u64 r = rel == 0 ? string.quasar_CFStringCreateCopy(0, name) : join(rel, name);
        array.append(out, r);
        if (levels != 0) {
            u64 lv = number.make_int(level);
            array.append(levels, lv);
            object.release(lv);
        }
        u64 full = join(dir, name);
        Stat s = Stat{.b = {}};
        buf.Buf z = buf.make();
        if (host_stat(cpath(full, &mut z), false, &mut s) && (st_mode(&s) & S_IFMT) == S_IFDIR) walk(full, r, level + 1, out, levels);
        buf.release(&mut z);
        object.release(full);
        object.release(r);
    }
    object.release(names);
}

// ---- recursive operations ------------------------------------------------------------------------

// Copies src to dst (NUL-terminated paths in CFStrings), recursively;
// symbolic links are copied as links. False with errno set.
public bool copy_tree(u64 src, u64 dst) {
    buf.Buf a = buf.make();
    buf.Buf b = buf.make();
    u64 sp = cpath(src, &mut a);
    u64 dp = cpath(dst, &mut b);
    Stat s = Stat{.b = {}};
    bool ok = host_stat(sp, false, &mut s);
    if (ok) {
        u32 t = st_mode(&s) & S_IFMT;
        if (t == S_IFLNK) {
            u8[4096] target = {};
            isize n = 0;
            unsafe { n = readlink(cp(sp), ptr_cast::<c_char*>(&mut target[0]), 4095); }
            ok = n >= 0;
            if (ok) {
                target[usize(n)] = 0;
                unsafe { ok = symlink(ptr_cast::<const c_char*>(&target[0]), cp(dp)) == 0; }
            }
        } else if (t == S_IFDIR) {
            unsafe { ok = mkdir(cp(dp), st_mode(&s) & 0xfff) == 0; }
            if (ok) {
                u64 names = list_dir(sp);
                ok = names != 0;
                for (i64 i = 0; ok && i < array.count(names); i++) {
                    u64 cs = join(src, array.value(names, i));
                    u64 cd = join(dst, array.value(names, i));
                    ok = copy_tree(cs, cd);
                    object.release(cs);
                    object.release(cd);
                }
                if (names != 0) object.release(names);
            }
        } else {
            u64 d = read_file(sp);
            ok = d != 0;
            if (ok) {
                c_int fd = 0;
                unsafe { fd = open(cp(dp), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, st_mode(&s) & 0xfff); }
                ok = fd >= 0;
                if (ok) {
                    ok = write_all(fd, cfdata.bytes(d), cfdata.length(d)) == 0;
                    i32 e = host_errno();
                    unsafe {
                        fchmod(fd, st_mode(&s) & 0xfff);
                        close(fd);
                        *__errno_location() = c_int(e);
                    }
                }
                object.release(d);
            }
        }
    }
    buf.release(&mut b);
    buf.release(&mut a);
    return ok;
}

// Removes path (a CFString) and everything below it. False with errno set.
public bool remove_tree(u64 path) {
    buf.Buf a = buf.make();
    u64 p = cpath(path, &mut a);
    Stat s = Stat{.b = {}};
    bool ok = host_stat(p, false, &mut s);
    if (ok) {
        if ((st_mode(&s) & S_IFMT) == S_IFDIR) {
            u64 names = list_dir(p);
            ok = names != 0;
            for (i64 i = 0; ok && i < array.count(names); i++) {
                u64 c = join(path, array.value(names, i));
                ok = remove_tree(c);
                object.release(c);
            }
            if (names != 0) object.release(names);
            unsafe {
                if (ok) ok = rmdir(cp(p)) == 0;
            }
        } else {
            unsafe { ok = unlink(cp(p)) == 0; }
        }
    }
    buf.release(&mut a);
    return ok;
}

// mkdir -p of path (a CFString) with mode. False with errno set.
bool make_dirs(u64 path, u32 mode, bool intermediate) {
    buf.Buf a = buf.make();
    u64 p = cpath(path, &mut a);
    bool ok = false;
    unsafe { ok = mkdir(cp(p), mode) == 0; }
    if (!ok && intermediate) {
        i32 e = host_errno();
        Stat s = Stat{.b = {}};
        if (e == 17 && host_stat(p, true, &mut s) && (st_mode(&s) & S_IFMT) == S_IFDIR) {
            ok = true;
        } else if (e == 2) {
            // Make the parent, then this one.
            usize n = a.len - 1;
            while (n > 0 && base.load8(p + u64(n - 1)) == u8('/')) n--;
            while (n > 0 && base.load8(p + u64(n - 1)) != u8('/')) n--;
            if (n > 1) {
                u64 parent = string.from_bytes(p, n - 1, string.ENC_UTF8);
                if (parent != 0) {
                    ok = make_dirs(parent, 0o777, true);
                    object.release(parent);
                }
                if (ok) {
                    unsafe { ok = mkdir(cp(p), mode) == 0; }
                }
            } else {
                unsafe { *__errno_location() = c_int(e); }
            }
        } else {
            unsafe { *__errno_location() = c_int(e); }
        }
    }
    buf.release(&mut a);
    return ok;
}

// ---- NSFileManager -----------------------------------------------------------------------------

static u64 DEFAULT = 0;
extern "C" u64 quasar_NSFileManager_defaultManager(u64 c, u64 cmd) {
    unsafe {
        u64 cur = atomic_load::<u64>(&DEFAULT, seq_cst);
        if (cur != 0) return cur;
        u64 o = nsobject.create(fbase.cls(fbase.NSFILEMANAGER), 0);
        if (atomic_cas::<u64>(&mut DEFAULT, 0, o, seq_cst, seq_cst) == 0) return o;
        nsobject.dispose(o);
        return atomic_load::<u64>(&DEFAULT, seq_cst);
    }
}

// The NUL-terminated path of p (a string, or 0) in b; 0 for nil.
u64 opt_path(u64 p, buf.Buf& b) {
    if (p == 0 || !string.is_string(p)) return 0;
    return cpath(p, b);
}
extern "C" u8 quasar_NSFileManager_fileExists(u64 o, u64 cmd, u64 p) {
    buf.Buf b = buf.make();
    u64 z = opt_path(p, &mut b);
    Stat s = Stat{.b = {}};
    bool r = z != 0 && host_stat(z, true, &mut s);
    buf.release(&mut b);
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSFileManager_fileExistsDir(u64 o, u64 cmd, u64 p, u64 is_dir) {
    buf.Buf b = buf.make();
    u64 z = opt_path(p, &mut b);
    Stat s = Stat{.b = {}};
    bool r = z != 0 && host_stat(z, true, &mut s);
    if (r && is_dir != 0) base.store8(is_dir, (st_mode(&s) & S_IFMT) == S_IFDIR ? 1 : 0);
    buf.release(&mut b);
    return r ? 1 : 0;
}
u8 accessible(u64 p, c_int mode) {
    buf.Buf b = buf.make();
    u64 z = opt_path(p, &mut b);
    bool r = false;
    if (z != 0) {
        unsafe { r = access(cp(z), mode) == 0; }
    }
    buf.release(&mut b);
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSFileManager_readable(u64 o, u64 cmd, u64 p) { return accessible(p, 4); }
extern "C" u8 quasar_NSFileManager_writable(u64 o, u64 cmd, u64 p) { return accessible(p, 2); }
extern "C" u8 quasar_NSFileManager_executable(u64 o, u64 cmd, u64 p) { return accessible(p, 1); }
// Deletable when the parent directory is writable.
extern "C" u8 quasar_NSFileManager_deletable(u64 o, u64 cmd, u64 p) {
    if (p == 0 || !string.is_string(p) || quasar_NSFileManager_fileExists(o, cmd, p) == 0) return 0;
    i64 n = string.length(p);
    while (n > 1 && string.at(p, n - 1) == u16('/')) n--;
    i64 k = n;
    while (k > 0 && string.at(p, k - 1) != u16('/')) k--;
    u64 parent = k == 0 ? string.from_str(".") : string.quasar_CFStringCreateWithSubstring(0, p, string.Range{.loc = 0, .len = k == 1 ? 1 : k - 1});
    u8 r = accessible(parent, 3);
    object.release(parent);
    return r;
}

u64 attrs_of(u64 p, bool follow, u64 err, str what) {
    need_path(p, what);
    buf.Buf b = buf.make();
    Stat s = Stat{.b = {}};
    u64 r = 0;
    if (host_stat(cpath(p, &mut b), follow, &mut s)) {
        r = fbase.ar(attributes(&s));
    } else {
        put_errno(err, p, false);
    }
    buf.release(&mut b);
    return r;
}
// attributesOfItemAtPath: does not follow a final symbolic link.
extern "C" u64 quasar_NSFileManager_attributes(u64 o, u64 cmd, u64 p, u64 err) {
    return attrs_of(p, false, err, "-[NSFileManager attributesOfItemAtPath:error:]");
}
extern "C" u8 quasar_NSFileManager_setAttributes(u64 o, u64 cmd, u64 attrs, u64 p, u64 err) {
    need_path(p, "-[NSFileManager setAttributes:ofItemAtPath:error:]");
    if (attrs == 0 || base.type_of(attrs) != base.TYPE_DICTIONARY) {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSFileManager setAttributes:ofItemAtPath:error:]: the attributes are not a dictionary");
    }
    buf.Buf b = buf.make();
    u64 z = cpath(p, &mut b);
    bool ok = true;
    u64 perm = dictionary.quasar_CFDictionaryGetValue(attrs, key(K_PERMISSIONS));
    if (perm != 0 && base.type_of(perm) == base.TYPE_NUMBER) {
        unsafe { ok = chmod(cp(z), u32(number.int_value(perm)) & 0xfff) == 0; }
    }
    u64 mod = dictionary.quasar_CFDictionaryGetValue(attrs, key(K_MODIFIED));
    if (ok && mod != 0 && date.is_date(mod)) {
        f64 t = date.time(mod) + f64(civil.SINCE_1970);
        i64 sec = i64(t);
        if (f64(sec) > t) sec--;
        i64 nsec = i64((t - f64(sec)) * 1000000000.0);
        // atime left alone (UTIME_OMIT), mtime set.
        i64[4] times = {0, 0x3ffffffe, sec, nsec};
        unsafe { ok = utimensat(-100, cp(z), &times[0], 0) == 0; }
    }
    if (!ok) put_errno(err, p, true);
    buf.release(&mut b);
    return ok ? 1 : 0;
}

extern "C" u64 quasar_NSFileManager_contents(u64 o, u64 cmd, u64 p, u64 err) {
    need_path(p, "-[NSFileManager contentsOfDirectoryAtPath:error:]");
    buf.Buf b = buf.make();
    u64 a = list_dir(cpath(p, &mut b));
    if (a == 0) put_errno(err, p, false);
    buf.release(&mut b);
    if (a == 0) return 0;
    u64 c = array.quasar_CFArrayCreateCopy(0, a);
    object.release(a);
    return fbase.ar(c);
}
extern "C" u64 quasar_NSFileManager_subpaths(u64 o, u64 cmd, u64 p, u64 err) {
    need_path(p, "-[NSFileManager subpathsOfDirectoryAtPath:error:]");
    buf.Buf b = buf.make();
    Stat s = Stat{.b = {}};
    bool ok = host_stat(cpath(p, &mut b), true, &mut s);
    buf.release(&mut b);
    if (!ok) {
        put_errno(err, p, false);
        return 0;
    }
    if ((st_mode(&s) & S_IFMT) != S_IFDIR) {
        put_error(err, E_READ_UNKNOWN, p, 20);
        return 0;
    }
    u64 a = array.make(object.array_callbacks(), true);
    walk(p, 0, 1, a, 0);
    return fbase.ar(a);
}
extern "C" u64 quasar_NSFileManager_subpathsAtPath(u64 o, u64 cmd, u64 p) {
    if (p == 0 || !string.is_string(p)) return 0;
    return quasar_NSFileManager_subpaths(o, cmd, p, 0);
}
// URLs of a directory's entries; option NSDirectoryEnumerationSkipsHiddenFiles (4).
extern "C" u64 quasar_NSFileManager_contentsOfURL(u64 o, u64 cmd, u64 u, u64 keys, u64 opts, u64 err) {
    u64 p = url_path(u);
    if (p == 0) {
        put_error(err, E_READ_SCHEME, 0, 0);
        return 0;
    }
    buf.Buf b = buf.make();
    u64 names = list_dir(cpath(p, &mut b));
    buf.release(&mut b);
    if (names == 0) {
        put_errno(err, p, false);
        object.release(p);
        return 0;
    }
    u64 a = array.make(object.array_callbacks(), true);
    for (i64 i = 0; i < array.count(names); i++) {
        u64 name = array.value(names, i);
        if ((opts & 4) != 0 && string.at(name, 0) == u16('.')) continue;
        u64 full = join(p, name);
        buf.Buf z = buf.make();
        string.utf8(full, &mut z);
        u64 fu = url.file_url(buf.view(&z), -1);
        buf.release(&mut z);
        if (fu != 0) {
            array.append(a, fu);
            object.release(fu);
        }
        object.release(full);
    }
    object.release(names);
    object.release(p);
    return fbase.ar(a);
}

u32 mode_from(u64 attrs, u32 dflt) {
    if (attrs == 0 || base.type_of(attrs) != base.TYPE_DICTIONARY) return dflt;
    u64 perm = dictionary.quasar_CFDictionaryGetValue(attrs, key(K_PERMISSIONS));
    if (perm != 0 && base.type_of(perm) == base.TYPE_NUMBER) return u32(number.int_value(perm)) & 0xfff;
    return dflt;
}
u8 create_dir(u64 p, u8 intermediate, u64 attrs, u64 err) {
    u32 mode = mode_from(attrs, 0o777);
    bool ok = make_dirs(p, mode, intermediate != 0);
    if (!ok) put_errno(err, p, true);
    if (ok && attrs != 0) {
        buf.Buf b = buf.make();
        unsafe { chmod(cp(cpath(p, &mut b)), mode); }
        buf.release(&mut b);
    }
    return ok ? 1 : 0;
}
extern "C" u8 quasar_NSFileManager_createDirectory(u64 o, u64 cmd, u64 p, u8 inter, u64 attrs, u64 err) {
    need_path(p, "-[NSFileManager createDirectoryAtPath:withIntermediateDirectories:attributes:error:]");
    return create_dir(p, inter, attrs, err);
}
extern "C" u8 quasar_NSFileManager_createDirectoryURL(u64 o, u64 cmd, u64 u, u8 inter, u64 attrs, u64 err) {
    u64 p = url_path(u);
    if (p == 0) {
        put_error(err, E_WRITE_SCHEME, 0, 0);
        return 0;
    }
    u8 r = create_dir(p, inter, attrs, err);
    object.release(p);
    return r;
}
extern "C" u8 quasar_NSFileManager_createFile(u64 o, u64 cmd, u64 p, u64 contents, u64 attrs) {
    if (p == 0 || !string.is_string(p)) return 0;
    buf.Buf b = buf.make();
    u64 z = cpath(p, &mut b);
    u64 bytes = contents != 0 ? cfdata.bytes(contents) : 0;
    i64 n = contents != 0 ? cfdata.length(contents) : 0;
    bool ok = write_file(z, bytes, n, true, false);
    if (ok && attrs != 0) {
        unsafe { chmod(cp(z), mode_from(attrs, 0o644)); }
    }
    buf.release(&mut b);
    return ok ? 1 : 0;
}
extern "C" u64 quasar_NSFileManager_contentsAtPath(u64 o, u64 cmd, u64 p) {
    if (p == 0 || !string.is_string(p)) return 0;
    u64 d = immutable(data_from_path(p, 0));
    return d == 0 ? 0 : fbase.ar(d);
}
extern "C" u8 quasar_NSFileManager_contentsEqual(u64 o, u64 cmd, u64 a, u64 b) {
    if (a == 0 || b == 0) return 0;
    u64 da = data_from_path(a, 0);
    u64 db = data_from_path(b, 0);
    bool eq = da != 0 && db != 0 && object.equal(da, db);
    if (da != 0) object.release(da);
    if (db != 0) object.release(db);
    return eq ? 1 : 0;
}

u8 copy_item(u64 src, u64 dst, u64 err) {
    buf.Buf a = buf.make();
    Stat s = Stat{.b = {}};
    bool exists = host_stat(cpath(src, &mut a), false, &mut s);
    if (!exists) {
        put_errno(err, src, false);
        buf.release(&mut a);
        return 0;
    }
    if (host_stat(cpath(dst, &mut a), false, &mut s)) {
        put_error(err, E_WRITE_EXISTS, dst, 17);
        buf.release(&mut a);
        return 0;
    }
    buf.release(&mut a);
    bool ok = copy_tree(src, dst);
    if (!ok) put_errno(err, dst, true);
    return ok ? 1 : 0;
}
u8 move_item(u64 src, u64 dst, u64 err) {
    buf.Buf a = buf.make();
    buf.Buf b = buf.make();
    u64 sp = cpath(src, &mut a);
    u64 dp = cpath(dst, &mut b);
    Stat s = Stat{.b = {}};
    u8 r = 0;
    if (!host_stat(sp, false, &mut s)) {
        put_error(err, E_NO_SUCH_FILE, src, host_errno());
    } else if (host_stat(dp, false, &mut s)) {
        put_error(err, E_WRITE_EXISTS, dst, 17);
    } else {
        bool ok = false;
        unsafe { ok = rename(cp(sp), cp(dp)) == 0; }
        if (!ok && host_errno() == 18) {
            // EXDEV: copy, then remove the source.
            ok = copy_tree(src, dst) && remove_tree(src);
        }
        if (!ok) put_errno(err, dst, true);
        r = ok ? 1 : 0;
    }
    buf.release(&mut b);
    buf.release(&mut a);
    return r;
}
u8 remove_item(u64 p, u64 err) {
    bool ok = remove_tree(p);
    if (!ok) {
        i32 e = host_errno();
        put_error(err, e == 2 ? E_NO_SUCH_FILE : code_for(e, true), p, e);
    }
    return ok ? 1 : 0;
}
u8 link_item(u64 src, u64 dst, u64 err) {
    buf.Buf a = buf.make();
    buf.Buf b = buf.make();
    bool ok = false;
    unsafe { ok = link(cp(cpath(src, &mut a)), cp(cpath(dst, &mut b))) == 0; }
    if (!ok) {
        i32 e = host_errno();
        put_error(err, e == 2 ? E_NO_SUCH_FILE : code_for(e, true), e == 2 ? src : dst, e);
    }
    buf.release(&mut b);
    buf.release(&mut a);
    return ok ? 1 : 0;
}
void need_two(u64 a, u64 b, str what) {
    need_path(a, what);
    need_path(b, what);
}
extern "C" u8 quasar_NSFileManager_copy(u64 o, u64 cmd, u64 s, u64 d, u64 err) {
    need_two(s, d, "-[NSFileManager copyItemAtPath:toPath:error:]");
    return copy_item(s, d, err);
}
extern "C" u8 quasar_NSFileManager_move(u64 o, u64 cmd, u64 s, u64 d, u64 err) {
    need_two(s, d, "-[NSFileManager moveItemAtPath:toPath:error:]");
    return move_item(s, d, err);
}
extern "C" u8 quasar_NSFileManager_remove(u64 o, u64 cmd, u64 p, u64 err) {
    need_path(p, "-[NSFileManager removeItemAtPath:error:]");
    return remove_item(p, err);
}
extern "C" u8 quasar_NSFileManager_link(u64 o, u64 cmd, u64 s, u64 d, u64 err) {
    need_two(s, d, "-[NSFileManager linkItemAtPath:toPath:error:]");
    return link_item(s, d, err);
}
// The URL forms: both URLs must be file URLs (else NSFileWriteUnsupportedSchemeError).
u8 two_urls(u64 su, u64 du, u64 err, u32 op) {
    u64 s = url_path(su);
    u64 d = du != 0 ? url_path(du) : 0;
    u8 r = 0;
    if (s == 0 || (op != 2 && d == 0)) {
        put_error(err, E_WRITE_SCHEME, 0, 0);
    } else if (op == 0) {
        r = copy_item(s, d, err);
    } else if (op == 1) {
        r = move_item(s, d, err);
    } else if (op == 2) {
        r = remove_item(s, err);
    } else {
        r = link_item(s, d, err);
    }
    if (s != 0) object.release(s);
    if (d != 0) object.release(d);
    return r;
}
extern "C" u8 quasar_NSFileManager_copyURL(u64 o, u64 cmd, u64 s, u64 d, u64 err) { return two_urls(s, d, err, 0); }
extern "C" u8 quasar_NSFileManager_moveURL(u64 o, u64 cmd, u64 s, u64 d, u64 err) { return two_urls(s, d, err, 1); }
extern "C" u8 quasar_NSFileManager_removeURL(u64 o, u64 cmd, u64 u, u64 err) { return two_urls(u, 0, err, 2); }
extern "C" u8 quasar_NSFileManager_linkURL(u64 o, u64 cmd, u64 s, u64 d, u64 err) { return two_urls(s, d, err, 3); }

extern "C" u8 quasar_NSFileManager_createSymlink(u64 o, u64 cmd, u64 p, u64 dest, u64 err) {
    need_two(p, dest, "-[NSFileManager createSymbolicLinkAtPath:withDestinationPath:error:]");
    buf.Buf a = buf.make();
    buf.Buf b = buf.make();
    bool ok = false;
    unsafe { ok = symlink(cp(cpath(dest, &mut b)), cp(cpath(p, &mut a))) == 0; }
    if (!ok) put_errno(err, p, true);
    buf.release(&mut b);
    buf.release(&mut a);
    return ok ? 1 : 0;
}
extern "C" u64 quasar_NSFileManager_destinationOfSymlink(u64 o, u64 cmd, u64 p, u64 err) {
    need_path(p, "-[NSFileManager destinationOfSymbolicLinkAtPath:error:]");
    buf.Buf a = buf.make();
    u8[4096] t = {};
    isize n = 0;
    unsafe { n = readlink(cp(cpath(p, &mut a)), ptr_cast::<c_char*>(&mut t[0]), 4096); }
    buf.release(&mut a);
    if (n < 0) {
        put_errno(err, p, false);
        return 0;
    }
    u64 s = string.from_bytes(u64(usize(addr(&t[0]))), usize(n), string.ENC_UTF8);
    return s == 0 ? 0 : fbase.ar(s);
}

extern "C" u64 quasar_NSFileManager_currentDirectory(u64 o, u64 cmd) {
    u8[4096] d = {};
    c_char* r = null;
    unsafe { r = getcwd(ptr_cast::<c_char*>(&mut d[0]), 4096); }
    if (r == null) return fbase.ar(string.from_str(""));
    u64 s = 0;
    unsafe { s = string.from_str(ffi.to_str(r)); }
    return fbase.ar(s);
}
extern "C" u8 quasar_NSFileManager_changeDirectory(u64 o, u64 cmd, u64 p) {
    if (p == 0 || !string.is_string(p)) return 0;
    buf.Buf b = buf.make();
    bool ok = false;
    unsafe { ok = chdir(cp(cpath(p, &mut b))) == 0; }
    buf.release(&mut b);
    return ok ? 1 : 0;
}
// NSSearchPathForDirectoriesInDomains as directory file URLs.
extern "C" u64 quasar_NSFileManager_URLsForDirectory(u64 o, u64 cmd, u64 dir, u64 domains) {
    u64 paths = foundation.quasar_NSSearchPathForDirectoriesInDomains(dir, domains, 1);
    u64 a = array.make(object.array_callbacks(), true);
    for (i64 i = 0; i < array.count(paths); i++) {
        buf.Buf b = buf.make();
        string.utf8(array.value(paths, i), &mut b);
        u64 u = url.file_url(buf.view(&b), 1);
        buf.release(&mut b);
        if (u != 0) {
            array.append(a, u);
            object.release(u);
        }
    }
    return fbase.ar(a);
}
extern "C" u64 quasar_NSFileManager_temporaryDirectory(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    string.utf8(foundation.quasar_NSTemporaryDirectory(), &mut b);
    u64 u = url.file_url(buf.view(&b), 1);
    buf.release(&mut b);
    return fbase.ar(u);
}
extern "C" u64 quasar_NSFileManager_home(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    string.utf8(foundation.quasar_NSHomeDirectory(), &mut b);
    u64 u = url.file_url(buf.view(&b), 1);
    buf.release(&mut b);
    return fbase.ar(u);
}
extern "C" u64 quasar_NSFileManager_displayName(u64 o, u64 cmd, u64 p) {
    need_path(p, "-[NSFileManager displayNameAtPath:]");
    i64 n = string.length(p);
    while (n > 1 && string.at(p, n - 1) == u16('/')) n--;
    i64 k = n;
    while (k > 0 && string.at(p, k - 1) != u16('/')) k--;
    if (n - k == 0) return p;
    return fbase.ar(string.quasar_CFStringCreateWithSubstring(0, p, string.Range{.loc = k, .len = n - k}));
}
extern "C" u64 quasar_NSFileManager_fsRepresentation(u64 o, u64 cmd, u64 p) {
    need_path(p, "-[NSFileManager fileSystemRepresentationWithPath:]");
    buf.Buf b = buf.make();
    cpath(p, &mut b);
    u64 d = cfdata.quasar_CFDataCreate(0, b.p, i64(b.len));
    buf.release(&mut b);
    fbase.ar(d);
    return cfdata.quasar_CFDataGetBytePtr(d);
}
extern "C" u64 quasar_NSFileManager_stringWithFsRepresentation(u64 o, u64 cmd, u64 p, u64 n) {
    if (p == 0) return 0;
    u64 s = string.from_bytes(p, usize(n), string.ENC_UTF8);
    return s == 0 ? 0 : fbase.ar(s);
}

// ---- NSDirectoryEnumerator ---------------------------------------------------------------------

// isa, +8 the root (CFString), +16 relative paths (CFArray), +24 their
// levels (CFArray of numbers), +32 the next index, +40 the level whose
// descendants to skip (or 0), +48 the current index (or -1).
constexpr u32 DE_SIZE = 56;
extern "C" u64 quasar_NSFileManager_enumerator(u64 o, u64 cmd, u64 p) {
    if (p == 0 || !string.is_string(p)) return 0;
    buf.Buf b = buf.make();
    Stat s = Stat{.b = {}};
    bool ok = host_stat(cpath(p, &mut b), true, &mut s) && (st_mode(&s) & S_IFMT) == S_IFDIR;
    buf.release(&mut b);
    if (!ok) return 0;
    u64 e = nsobject.create(fbase.cls(fbase.NSDIRECTORYENUMERATOR), 0);
    u64 paths = array.make(object.array_callbacks(), true);
    u64 levels = array.make(object.array_callbacks(), true);
    walk(p, 0, 1, paths, levels);
    classes.wr(e + 8, string.quasar_CFStringCreateCopy(0, p));
    classes.wr(e + 16, paths);
    classes.wr(e + 24, levels);
    classes.wr(e + 32, 0);
    classes.wr(e + 40, 0);
    classes.wr(e + 48, error.word(i64(-1)));
    return fbase.ar(e);
}
i64 level_at(u64 e, i64 i) { return number.int_value(array.value(classes.rd(e + 24), i)); }
extern "C" u64 quasar_NSDirectoryEnumerator_nextObject(u64 e, u64 cmd) {
    u64 paths = classes.rd(e + 16);
    i64 i = base.int64(classes.rd(e + 32));
    i64 skip = base.int64(classes.rd(e + 40));
    while (skip > 0 && i < array.count(paths) && level_at(e, i) > skip) i++;
    classes.wr(e + 40, 0);
    if (i >= array.count(paths)) {
        classes.wr(e + 32, error.word(i));
        classes.wr(e + 48, error.word(i64(-1)));
        return 0;
    }
    classes.wr(e + 32, error.word(i + 1));
    classes.wr(e + 48, error.word(i));
    return array.value(paths, i);
}
extern "C" void quasar_NSDirectoryEnumerator_skipDescendants(u64 e, u64 cmd) {
    i64 cur = base.int64(classes.rd(e + 48));
    if (cur >= 0) classes.wr(e + 40, error.word(level_at(e, cur)));
}
extern "C" u64 quasar_NSDirectoryEnumerator_level(u64 e, u64 cmd) {
    i64 cur = base.int64(classes.rd(e + 48));
    return cur >= 0 ? u64(level_at(e, cur)) : 0;
}
extern "C" u64 quasar_NSDirectoryEnumerator_fileAttributes(u64 e, u64 cmd) {
    i64 cur = base.int64(classes.rd(e + 48));
    if (cur < 0) return 0;
    u64 full = join(classes.rd(e + 8), array.value(classes.rd(e + 16), cur));
    buf.Buf b = buf.make();
    Stat s = Stat{.b = {}};
    u64 r = host_stat(cpath(full, &mut b), false, &mut s) ? fbase.ar(attributes(&s)) : 0;
    buf.release(&mut b);
    object.release(full);
    return r;
}
extern "C" u64 quasar_NSDirectoryEnumerator_allObjects(u64 e, u64 cmd) {
    u64 a = array.make(object.array_callbacks(), true);
    while (true) {
        u64 x = quasar_NSDirectoryEnumerator_nextObject(e, cmd);
        if (x == 0) break;
        array.append(a, x);
    }
    return fbase.ar(a);
}
extern "C" void quasar_NSDirectoryEnumerator_dealloc(u64 e, u64 cmd) {
    for (u64 f = 8; f <= 24; f = f + 8) {
        if (classes.rd(e + f) != 0) object.release(classes.rd(e + f));
    }
    nsobject.dispose(e);
}

// ---- exports and installation ------------------------------------------------------------------

public constexpr u32 COUNT = 19;
public str<'static> name(u32 i) { return symbol_text(i); }
str<'static> symbol_text(u32 i) {
    switch (i) {
        case 0: return "_NSFileType";
        case 1: return "_NSFileSize";
        case 2: return "_NSFileModificationDate";
        case 3: return "_NSFileCreationDate";
        case 4: return "_NSFilePosixPermissions";
        case 5: return "_NSFileOwnerAccountID";
        case 6: return "_NSFileGroupOwnerAccountID";
        case 7: return "_NSFileOwnerAccountName";
        case 8: return "_NSFileGroupOwnerAccountName";
        case 9: return "_NSFileReferenceCount";
        case 10: return "_NSFileSystemNumber";
        case 11: return "_NSFileSystemFileNumber";
        case 12: return "_NSFileTypeDirectory";
        case 13: return "_NSFileTypeRegular";
        case 14: return "_NSFileTypeSymbolicLink";
        case 15: return "_NSFileTypeCharacterSpecial";
        case 16: return "_NSFileTypeBlockSpecial";
        case 17: return "_NSFileTypeSocket";
        default: return "_NSFileTypeUnknown";
    }
}
public u64 address(u32 i) { return key_cell(i); }
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_text(i), n)) return some(address(i));
    }
    return none;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 fm = fbase.define("NSFileManager", root, 0, 16);
    fbase.set_cls(fbase.NSFILEMANAGER, fm);
    fbase.cm(fm, "defaultManager", "@16@0:8", base.fn_addr(quasar_NSFileManager_defaultManager));
    fbase.im(fm, "fileExistsAtPath:", "c24@0:8@16", base.fn_addr(quasar_NSFileManager_fileExists));
    fbase.im(fm, "fileExistsAtPath:isDirectory:", "c32@0:8@16^c24", base.fn_addr(quasar_NSFileManager_fileExistsDir));
    fbase.im(fm, "isReadableFileAtPath:", "c24@0:8@16", base.fn_addr(quasar_NSFileManager_readable));
    fbase.im(fm, "isWritableFileAtPath:", "c24@0:8@16", base.fn_addr(quasar_NSFileManager_writable));
    fbase.im(fm, "isExecutableFileAtPath:", "c24@0:8@16", base.fn_addr(quasar_NSFileManager_executable));
    fbase.im(fm, "isDeletableFileAtPath:", "c24@0:8@16", base.fn_addr(quasar_NSFileManager_deletable));
    fbase.im(fm, "attributesOfItemAtPath:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSFileManager_attributes));
    fbase.im(fm, "setAttributes:ofItemAtPath:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_setAttributes));
    fbase.im(fm, "contentsOfDirectoryAtPath:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSFileManager_contents));
    fbase.im(fm, "subpathsOfDirectoryAtPath:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSFileManager_subpaths));
    fbase.im(fm, "subpathsAtPath:", "@24@0:8@16", base.fn_addr(quasar_NSFileManager_subpathsAtPath));
    fbase.im(fm, "contentsOfDirectoryAtURL:includingPropertiesForKeys:options:error:", "@48@0:8@16@24Q32^@40",
             base.fn_addr(quasar_NSFileManager_contentsOfURL));
    fbase.im(fm, "createDirectoryAtPath:withIntermediateDirectories:attributes:error:", "c44@0:8@16c24@28^@36",
             base.fn_addr(quasar_NSFileManager_createDirectory));
    fbase.im(fm, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", "c44@0:8@16c24@28^@36",
             base.fn_addr(quasar_NSFileManager_createDirectoryURL));
    fbase.im(fm, "createFileAtPath:contents:attributes:", "c40@0:8@16@24@32", base.fn_addr(quasar_NSFileManager_createFile));
    fbase.im(fm, "contentsAtPath:", "@24@0:8@16", base.fn_addr(quasar_NSFileManager_contentsAtPath));
    fbase.im(fm, "contentsEqualAtPath:andPath:", "c32@0:8@16@24", base.fn_addr(quasar_NSFileManager_contentsEqual));
    fbase.im(fm, "copyItemAtPath:toPath:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_copy));
    fbase.im(fm, "moveItemAtPath:toPath:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_move));
    fbase.im(fm, "removeItemAtPath:error:", "c32@0:8@16^@24", base.fn_addr(quasar_NSFileManager_remove));
    fbase.im(fm, "linkItemAtPath:toPath:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_link));
    fbase.im(fm, "copyItemAtURL:toURL:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_copyURL));
    fbase.im(fm, "moveItemAtURL:toURL:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_moveURL));
    fbase.im(fm, "removeItemAtURL:error:", "c32@0:8@16^@24", base.fn_addr(quasar_NSFileManager_removeURL));
    fbase.im(fm, "linkItemAtURL:toURL:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_linkURL));
    fbase.im(fm, "createSymbolicLinkAtPath:withDestinationPath:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSFileManager_createSymlink));
    fbase.im(fm, "destinationOfSymbolicLinkAtPath:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSFileManager_destinationOfSymlink));
    fbase.im(fm, "currentDirectoryPath", "@16@0:8", base.fn_addr(quasar_NSFileManager_currentDirectory));
    fbase.im(fm, "changeCurrentDirectoryPath:", "c24@0:8@16", base.fn_addr(quasar_NSFileManager_changeDirectory));
    fbase.im(fm, "URLsForDirectory:inDomains:", "@32@0:8Q16Q24", base.fn_addr(quasar_NSFileManager_URLsForDirectory));
    fbase.im(fm, "temporaryDirectory", "@16@0:8", base.fn_addr(quasar_NSFileManager_temporaryDirectory));
    fbase.im(fm, "homeDirectoryForCurrentUser", "@16@0:8", base.fn_addr(quasar_NSFileManager_home));
    fbase.im(fm, "displayNameAtPath:", "@24@0:8@16", base.fn_addr(quasar_NSFileManager_displayName));
    fbase.im(fm, "fileSystemRepresentationWithPath:", "r*24@0:8@16", base.fn_addr(quasar_NSFileManager_fsRepresentation));
    fbase.im(fm, "stringWithFileSystemRepresentation:length:", "@32@0:8r*16Q24", base.fn_addr(quasar_NSFileManager_stringWithFsRepresentation));
    fbase.im(fm, "enumeratorAtPath:", "@24@0:8@16", base.fn_addr(quasar_NSFileManager_enumerator));

    u64 en = fbase.cls(fbase.NSENUMERATOR);
    u64 de = fbase.define("NSDirectoryEnumerator", en, 0, DE_SIZE);
    fbase.set_cls(fbase.NSDIRECTORYENUMERATOR, de);
    fbase.im(de, "nextObject", "@16@0:8", base.fn_addr(quasar_NSDirectoryEnumerator_nextObject));
    fbase.im(de, "skipDescendants", "v16@0:8", base.fn_addr(quasar_NSDirectoryEnumerator_skipDescendants));
    fbase.im(de, "skipDescendents", "v16@0:8", base.fn_addr(quasar_NSDirectoryEnumerator_skipDescendants));
    fbase.im(de, "level", "Q16@0:8", base.fn_addr(quasar_NSDirectoryEnumerator_level));
    fbase.im(de, "fileAttributes", "@16@0:8", base.fn_addr(quasar_NSDirectoryEnumerator_fileAttributes));
    fbase.im(de, "allObjects", "@16@0:8", base.fn_addr(quasar_NSDirectoryEnumerator_allObjects));
    fbase.im(de, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDirectoryEnumerator_dealloc));

    u64 dat = fbase.cls(fbase.NSDATA);
    fbase.cm(dat, "dataWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSData_withContentsOfFile));
    fbase.cm(dat, "dataWithContentsOfFile:options:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSData_withContentsOfFileOptions));
    fbase.cm(dat, "dataWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSData_withContentsOfURL));
    fbase.cm(dat, "dataWithContentsOfURL:options:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSData_withContentsOfURLOptions));
    fbase.im(dat, "initWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSData_initWithContentsOfFile));
    fbase.im(dat, "initWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSData_initWithContentsOfURL));
    fbase.im(dat, "writeToFile:atomically:", "c28@0:8@16c24", base.fn_addr(quasar_NSData_writeToFile));
    fbase.im(dat, "writeToFile:options:error:", "c40@0:8@16Q24^@32", base.fn_addr(quasar_NSData_writeToFileOptions));
    fbase.im(dat, "writeToURL:atomically:", "c28@0:8@16c24", base.fn_addr(quasar_NSData_writeToURL));
    fbase.im(dat, "writeToURL:options:error:", "c40@0:8@16Q24^@32", base.fn_addr(quasar_NSData_writeToURLOptions));
    fbase.cm(fbase.cls(fbase.NSMUTABLEDATA), "dataWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSMutableData_withContentsOfFile));

    u64 ns = fbase.cls(fbase.NSSTRING);
    fbase.cm(ns, "stringWithContentsOfFile:encoding:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSString_withContentsOfFile));
    fbase.cm(ns, "stringWithContentsOfFile:usedEncoding:error:", "@40@0:8@16^Q24^@32", base.fn_addr(quasar_NSString_withContentsOfFileUsed));
    fbase.cm(ns, "stringWithContentsOfURL:encoding:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSString_withContentsOfURL));
    fbase.im(ns, "initWithContentsOfFile:encoding:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSString_initWithContentsOfFile));
    fbase.im(ns, "initWithContentsOfURL:encoding:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSString_initWithContentsOfURL));
    fbase.im(ns, "writeToFile:atomically:encoding:error:", "c44@0:8@16c24Q28^@36", base.fn_addr(quasar_NSString_writeToFile));
    fbase.im(ns, "writeToURL:atomically:encoding:error:", "c44@0:8@16c24Q28^@36", base.fn_addr(quasar_NSString_writeToURL));
}
