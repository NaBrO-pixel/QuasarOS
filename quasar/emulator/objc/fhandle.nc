// emulator.objc.fhandle: NSFileHandle over a host file descriptor
// (docs/FOUNDATION.md F3b), after Apple's documentation of the class.
//
// - The older methods (readDataToEndOfFile, writeData:, seekToFileOffset:,
//   closeFile ...) raise NSFileHandleOperationException when the system
//   call fails or the handle is closed, as documented.
// - The newer methods with an error: argument return NO or nil and give
//   an NSError in NSCocoaErrorDomain (a read or write code) with the
//   underlying NSPOSIXErrorDomain error (macOS's errno). Which domain macOS
//   itself reports for these is not verified; programs that test only the
//   result and the underlying POSIX code behave the same either way.
// - Reading and writing are blocking, except readInBackgroundAndNotify
//   and readInBackgroundAndNotifyForModes: (REAL_APPLICATIONS.md R4c): the
//   current thread's run loop watches the descriptor (a CFFileDescriptor
//   in the default mode, or the modes given) and, when it is readable,
//   reads what is available (one read of at most 64 KiB, as
//   availableData) and posts NSFileHandleReadCompletionNotification with
//   the handle as object and the data under
//   NSFileHandleNotificationDataItem (empty at end of file); on a read
//   error the data is empty and @"NSFileHandleError" holds the errno
//   (Darwin's value), as Apple documents. One notification per call: the
//   observer calls again for more. Quasar's choices: a call while a read is
//   pending changes nothing; nil or empty modes raise
//   NSInvalidArgumentException; the handle is kept alive until the
//   notification is posted. The names' values are their own names (Apple
//   does not document them). readabilityHandler and the other background
//   methods (readToEndOfFileInBackgroundAndNotify, accept, wait) are not
//   provided.
@mode(controlled) module emulator.objc.fhandle;
import core.ffi;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.error;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.dispatch;
import emulator.objc.ffile;
import emulator.objc.fnotify;
import emulator.runtime.darwin;
import emulator.objc.nsobject;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    i64 read(c_int fd, c_void* buf, usize n);
    i64 write(c_int fd, const c_void* buf, usize n);
    i64 lseek(c_int fd, i64 off, c_int whence);
    c_int ftruncate(c_int fd, i64 len);
    c_int fsync(c_int fd);
    c_int close(c_int fd);
    c_int* __errno_location();
    c_char* strerror(c_int e);
    c_int fstat(c_int fd, u8* st);
}

constexpr c_int O_RDONLY = 0;
constexpr c_int O_WRONLY = 1;
constexpr c_int O_RDWR = 2;
constexpr c_int O_CLOEXEC = 0x80000;

// isa, +8 the descriptor, +16 flags: bit 0 close on dealloc, bit 1 closed,
// bit 2 a shared standard handle (never closed by dealloc); +24 the
// CFFileDescriptor of a pending background read, +32 its run loop source.
constexpr u32 SIZE = 40;
constexpr u64 H_WATCH = 24;
constexpr u64 H_SOURCE = 32;
constexpr u64 F_OWN = 1;
constexpr u64 F_CLOSED = 2;

c_int fd_of(u64 h) { return c_int(base.int64(classes.rd(h + 8))); }
bool closed(u64 h) { return (classes.rd(h + 16) & F_CLOSED) != 0; }
void set_errno(i32 e) { unsafe { *__errno_location() = c_int(e); } }

u64 make(u64 c, c_int fd, u64 flags) {
    u64 h = nsobject.create(c, 0);
    classes.wr(h + 8, error.word(i64(fd)));
    classes.wr(h + 16, flags);
    return h;
}

// Raises NSFileHandleOperationException for what with errno e's message.
void fail(str what, i32 e) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "*** -[NSConcreteFileHandle ");
    buf.text(&mut b, what);
    buf.text(&mut b, "]: ");
    unsafe { buf.text(&mut b, ffi.to_str(strerror(c_int(e)))); }
    u64 r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    fbase.raise_cf(fbase.FILE_HANDLE_OPERATION, r);
}

// ---- creating handles ---------------------------------------------------------------------------

u64 open_path(u64 c, u64 p, c_int flags) {
    if (p == 0 || !string.is_string(p)) return 0;
    buf.Buf b = buf.make();
    c_int fd = 0;
    unsafe { fd = open(ptr_from_addr::<c_char>(usize(ffile.cpath(p, &mut b))), flags | O_CLOEXEC); }
    buf.release(&mut b);
    if (fd < 0) return 0;
    return fbase.ar(make(c, fd, F_OWN));
}
extern "C" u64 quasar_NSFileHandle_forReadingAtPath(u64 c, u64 cmd, u64 p) { return open_path(c, p, O_RDONLY); }
extern "C" u64 quasar_NSFileHandle_forWritingAtPath(u64 c, u64 cmd, u64 p) { return open_path(c, p, O_WRONLY); }
extern "C" u64 quasar_NSFileHandle_forUpdatingAtPath(u64 c, u64 cmd, u64 p) { return open_path(c, p, O_RDWR); }

u64 open_url(u64 c, u64 u, c_int flags, u64 err) {
    u64 p = ffile.url_path(u);
    if (p == 0) {
        ffile.put_error(err, flags == O_RDONLY ? ffile.E_READ_SCHEME : ffile.E_WRITE_SCHEME, 0, 0);
        return 0;
    }
    u64 h = open_path(c, p, flags);
    if (h == 0) ffile.put_errno(err, p, flags != O_RDONLY);
    object.release(p);
    return h;
}
extern "C" u64 quasar_NSFileHandle_forReadingFromURL(u64 c, u64 cmd, u64 u, u64 err) { return open_url(c, u, O_RDONLY, err); }
extern "C" u64 quasar_NSFileHandle_forWritingToURL(u64 c, u64 cmd, u64 u, u64 err) { return open_url(c, u, O_WRONLY, err); }
extern "C" u64 quasar_NSFileHandle_forUpdatingURL(u64 c, u64 cmd, u64 u, u64 err) { return open_url(c, u, O_RDWR, err); }

static u64[4] STANDARD = {};
u64 standard(u64 c, u32 which) {
    unsafe {
        if (STANDARD[usize(which)] == 0) {
            c_int fd = c_int(which);
            if (which == 3) {
                fd = open(ptr_cast::<const c_char*>("/dev/null\0".as_ptr()), O_RDWR | O_CLOEXEC);
            }
            STANDARD[usize(which)] = make(c, fd, 0);
        }
        return STANDARD[usize(which)];
    }
}
extern "C" u64 quasar_NSFileHandle_standardInput(u64 c, u64 cmd) { return standard(c, 0); }
extern "C" u64 quasar_NSFileHandle_standardOutput(u64 c, u64 cmd) { return standard(c, 1); }
extern "C" u64 quasar_NSFileHandle_standardError(u64 c, u64 cmd) { return standard(c, 2); }
extern "C" u64 quasar_NSFileHandle_nullDevice(u64 c, u64 cmd) { return standard(c, 3); }

extern "C" u64 quasar_NSFileHandle_initWithFileDescriptorClose(u64 o, u64 cmd, u64 fd, u8 own) {
    classes.wr(o + 8, error.word(i64(base.int32(fd))));
    classes.wr(o + 16, own != 0 ? F_OWN : 0);
    return o;
}
extern "C" u64 quasar_NSFileHandle_initWithFileDescriptor(u64 o, u64 cmd, u64 fd) {
    return quasar_NSFileHandle_initWithFileDescriptorClose(o, cmd, fd, 0);
}
extern "C" u64 quasar_NSFileHandle_fileDescriptor(u64 h, u64 cmd) {
    if (closed(h)) fail("fileDescriptor", 9);
    return error.word(i64(fd_of(h)));
}
extern "C" void quasar_NSFileHandle_dealloc(u64 h, u64 cmd) {
    stop_watch(h);
    if ((classes.rd(h + 16) & (F_OWN | F_CLOSED)) == F_OWN) {
        unsafe { close(fd_of(h)); }
    }
    nsobject.dispose(h);
}

// ---- the operations (errno set on failure) ------------------------------------------------------

// Reads up to max bytes (all for -1) into a new CFData (+1), or 0. once:
// stop after the first read that returns data.
u64 read_up_to(u64 h, i64 max) { return reading(h, max, false); }
u64 reading(u64 h, i64 max, bool once) {
    if (closed(h)) {
        set_errno(9);
        return 0;
    }
    u64 d = cfdata.quasar_CFDataCreateMutable(0, 0);
    u8[65536] chunk = {};
    i64 got = 0;
    while (max < 0 || got < max) {
        i64 want = 65536;
        if (max >= 0 && max - got < want) want = max - got;
        i64 n = 0;
        unsafe { n = read(fd_of(h), ptr_cast::<c_void*>(&mut chunk[0]), usize(want)); }
        if (n < 0) {
            if (ffile.host_errno() == 4) continue;
            object.release(d);
            return 0;
        }
        if (n == 0) break;
        cfdata.quasar_CFDataAppendBytes(d, u64(usize(addr(&chunk[0]))), n);
        got = got + n;
        if (once) break;
    }
    u64 r = cfdata.quasar_CFDataCreateCopy(0, d);
    object.release(d);
    return r;
}
bool write_data(u64 h, u64 d) {
    if (closed(h)) {
        set_errno(9);
        return false;
    }
    u64 p = cfdata.bytes(d);
    i64 n = cfdata.length(d);
    i64 done = 0;
    while (done < n) {
        i64 w = 0;
        unsafe { w = write(fd_of(h), ptr_from_addr::<c_void>(usize(p + u64(done))), usize(n - done)); }
        if (w < 0) {
            if (ffile.host_errno() == 4) continue;
            return false;
        }
        done = done + w;
    }
    return true;
}
// lseek; -1 with errno set.
i64 seek(u64 h, i64 off, c_int whence) {
    if (closed(h)) {
        set_errno(9);
        return -1;
    }
    i64 r = 0;
    unsafe { r = lseek(fd_of(h), off, whence); }
    return r;
}
bool truncate_at(u64 h, i64 off) {
    if (closed(h)) {
        set_errno(9);
        return false;
    }
    bool ok = false;
    unsafe { ok = ftruncate(fd_of(h), off) == 0 && lseek(fd_of(h), off, 0) >= 0; }
    return ok;
}
bool sync(u64 h) {
    if (closed(h)) {
        set_errno(9);
        return false;
    }
    bool ok = false;
    unsafe { ok = fsync(fd_of(h)) == 0; }
    // fsync of a pipe or terminal is EINVAL; macOS's synchronizeFile
    // ignores that too.
    return ok || ffile.host_errno() == 22;
}
bool close_handle(u64 h) {
    if (closed(h)) return true;
    bool ok = false;
    unsafe { ok = close(fd_of(h)) == 0; }
    classes.wr(h + 16, classes.rd(h + 16) | F_CLOSED);
    return ok;
}

// ---- the older interface (exceptions) -----------------------------------------------------------

u64 or_raise(u64 d, str what) {
    if (d == 0) fail(what, ffile.host_errno());
    return fbase.ar(d);
}
extern "C" u64 quasar_NSFileHandle_readDataToEndOfFile(u64 h, u64 cmd) { return or_raise(read_up_to(h, -1), "readDataToEndOfFile"); }
// A regular file's rest; otherwise one read of what is there (blocking
// until something is, or until end of file), as documented.
extern "C" u64 quasar_NSFileHandle_availableData(u64 h, u64 cmd) {
    bool regular = false;
    if (!closed(h)) {
        ffile.Stat s = ffile.Stat{.b = {}};
        unsafe { regular = fstat(fd_of(h), &mut s.b[0]) == 0 && (ffile.st_mode(&s) & 0xf000) == 0x8000; }
    }
    return or_raise(reading(h, -1, !regular), "availableData");
}
extern "C" u64 quasar_NSFileHandle_readDataOfLength(u64 h, u64 cmd, u64 n) {
    return or_raise(read_up_to(h, base.int64(n) < 0 ? 0x7fffffffffffffff : base.int64(n)), "readDataOfLength:");
}
extern "C" void quasar_NSFileHandle_writeData(u64 h, u64 cmd, u64 d) {
    if (d == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSConcreteFileHandle writeData:]: nil data");
    if (!write_data(h, d)) fail("writeData:", ffile.host_errno());
}
extern "C" u64 quasar_NSFileHandle_offsetInFile(u64 h, u64 cmd) {
    i64 r = seek(h, 0, 1);
    if (r < 0) fail("offsetInFile", ffile.host_errno());
    return u64(r);
}
extern "C" u64 quasar_NSFileHandle_seekToEndOfFile(u64 h, u64 cmd) {
    i64 r = seek(h, 0, 2);
    if (r < 0) fail("seekToEndOfFile", ffile.host_errno());
    return u64(r);
}
extern "C" void quasar_NSFileHandle_seekToFileOffset(u64 h, u64 cmd, u64 off) {
    if (seek(h, base.int64(off), 0) < 0) fail("seekToFileOffset:", ffile.host_errno());
}
extern "C" void quasar_NSFileHandle_truncateFileAtOffset(u64 h, u64 cmd, u64 off) {
    if (!truncate_at(h, base.int64(off))) fail("truncateFileAtOffset:", ffile.host_errno());
}
extern "C" void quasar_NSFileHandle_synchronizeFile(u64 h, u64 cmd) {
    if (!sync(h)) fail("synchronizeFile", ffile.host_errno());
}
extern "C" void quasar_NSFileHandle_closeFile(u64 h, u64 cmd) {
    if (!close_handle(h)) fail("closeFile", ffile.host_errno());
}

// ---- the newer interface (NSError) --------------------------------------------------------------

void put(u64 err, bool writing) {
    i32 e = ffile.host_errno();
    ffile.put_error(err, ffile.code_for(e, writing), 0, e);
}
extern "C" u64 quasar_NSFileHandle_readToEndError(u64 h, u64 cmd, u64 err) {
    u64 d = read_up_to(h, -1);
    if (d == 0) {
        put(err, false);
        return 0;
    }
    return fbase.ar(d);
}
extern "C" u64 quasar_NSFileHandle_readUpToLengthError(u64 h, u64 cmd, u64 n, u64 err) {
    u64 d = read_up_to(h, base.int64(n) < 0 ? 0x7fffffffffffffff : base.int64(n));
    if (d == 0) {
        put(err, false);
        return 0;
    }
    return fbase.ar(d);
}
extern "C" u8 quasar_NSFileHandle_writeDataError(u64 h, u64 cmd, u64 d, u64 err) {
    if (d == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSConcreteFileHandle writeData:error:]: nil data");
    if (write_data(h, d)) return 1;
    put(err, true);
    return 0;
}
extern "C" u8 quasar_NSFileHandle_getOffsetError(u64 h, u64 cmd, u64 out, u64 err) {
    i64 r = seek(h, 0, 1);
    if (r < 0) {
        put(err, false);
        return 0;
    }
    if (out != 0) classes.wr(out, u64(r));
    return 1;
}
extern "C" u8 quasar_NSFileHandle_seekToEndError(u64 h, u64 cmd, u64 out, u64 err) {
    i64 r = seek(h, 0, 2);
    if (r < 0) {
        put(err, false);
        return 0;
    }
    if (out != 0) classes.wr(out, u64(r));
    return 1;
}
extern "C" u8 quasar_NSFileHandle_seekToOffsetError(u64 h, u64 cmd, u64 off, u64 err) {
    if (seek(h, base.int64(off), 0) >= 0) return 1;
    put(err, false);
    return 0;
}
extern "C" u8 quasar_NSFileHandle_truncateError(u64 h, u64 cmd, u64 off, u64 err) {
    if (truncate_at(h, base.int64(off))) return 1;
    put(err, true);
    return 0;
}
extern "C" u8 quasar_NSFileHandle_synchronizeError(u64 h, u64 cmd, u64 err) {
    if (sync(h)) return 1;
    put(err, true);
    return 0;
}
extern "C" u8 quasar_NSFileHandle_closeError(u64 h, u64 cmd, u64 err) {
    if (close_handle(h)) return 1;
    put(err, true);
    return 0;
}

// ---- background reads (R4c) ---------------------------------------------------------------

constexpr u32 NNAMES = 3;
static u64[3] NAMES = {};   // the notification name, the data key, the error key
str<'static> name_text(u32 i) {
    switch (i) {
        case 0: return "NSFileHandleReadCompletionNotification";
        case 1: return "NSFileHandleNotificationDataItem";
        default: return "NSFileHandleError";
    }
}
u64 name_of(u32 i) { unsafe { return NAMES[usize(i)]; } }

// Stops watching h's descriptor (the pending read is done or abandoned).
void stop_watch(u64 h) {
    u64 f = classes.rd(h + H_WATCH);
    u64 src = classes.rd(h + H_SOURCE);
    classes.wr(h + H_WATCH, 0);
    classes.wr(h + H_SOURCE, 0);
    if (f != 0) {
        runloop.quasar_CFFileDescriptorInvalidate(f);
        object.release(f);
    }
    if (src != 0) object.release(src);
}

// The CFFileDescriptor callout: h's descriptor is readable.
public extern "C" void quasar_fhandle_readable(u64 f, u64 types, u64 h) {
    if (h == 0) return;
    stop_watch(h);
    u64 d = reading(h, 65536, true);
    u64 err = 0;
    if (d == 0) {
        err = number.make_int(i64(darwin.errno_to_darwin(ffile.host_errno())));
        d = cfdata.quasar_CFDataCreate(0, 0, 0);
    }
    u64[2] ks = {name_of(1), name_of(2)};
    u64[2] vs = {d, err};
    i64 n = err != 0 ? 2 : 1;
    u64 info = dictionary.quasar_CFDictionaryCreate(0, u64(addr(&ks[0])), u64(addr(&vs[0])), n, object.copy_key_callbacks(), object.value_callbacks());
    object.release(d);
    if (err != 0) object.release(err);
    fnotify.post_name(name_of(0), h, info);
    object.release(info);
    fbase.release(h);   // kept since the read was asked for
}

void watch(u64 h, u64 modes) {
    if (closed(h)) fbase.raise_cf(fbase.FILE_HANDLE_OPERATION, string.from_str("*** -[NSFileHandle readInBackgroundAndNotify]: file handle closed"));
    if (classes.rd(h + H_WATCH) != 0) return;
    u64[5] ctx = {0, h, 0, 0, 0};
    u64 f = runloop.quasar_CFFileDescriptorCreate(0, i32(fd_of(h)), 0, base.fn_addr(quasar_fhandle_readable), u64(addr(&ctx[0])));
    if (f == 0) fbase.raise_cf(fbase.FILE_HANDLE_OPERATION, string.from_str("*** -[NSFileHandle readInBackgroundAndNotify]: not a descriptor"));
    u64 src = runloop.quasar_CFFileDescriptorCreateRunLoopSource(0, f, 0);
    fbase.retain(h);
    classes.wr(h + H_WATCH, f);
    classes.wr(h + H_SOURCE, src);
    u64 rl = runloop.quasar_CFRunLoopGetCurrent();
    if (modes == 0) {
        runloop.quasar_CFRunLoopAddSource(rl, src, runloop.default_mode());
    } else {
        u64 n = dispatch.send0(modes, fbase.sel("count"));
        for (u64 i = 0; i < n; i++) runloop.quasar_CFRunLoopAddSource(rl, src, dispatch.send1(modes, fbase.sel("objectAtIndex:"), i));
    }
    runloop.quasar_CFFileDescriptorEnableCallBacks(f, 1);
}
extern "C" void quasar_NSFileHandle_readInBackgroundAndNotify(u64 h, u64 cmd) { watch(h, 0); }
extern "C" void quasar_NSFileHandle_readInBackgroundAndNotifyForModes(u64 h, u64 cmd, u64 modes) {
    if (modes == 0 || dispatch.send0(modes, fbase.sel("count")) == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSFileHandle readInBackgroundAndNotifyForModes:]: no run loop modes");
    }
    watch(h, modes);
}

// ---- exports --------------------------------------------------------------------------------

public constexpr u32 COUNT = 2;
public str<'static> symbol_name(u32 i) { return i == 0 ? "_NSFileHandleReadCompletionNotification" : "_NSFileHandleNotificationDataItem"; }
public u64 address(u32 i) { unsafe { return u64(addr(&NAMES[usize(i)])); } }
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_name(i), n)) return some(address(i));
    }
    return none;
}

public void install() {
    unsafe {
        for (u32 i = 0; i < NNAMES; i++) {
            u64 s = string.from_str(name_text(i));
            base.store32(s + 12, 0xffffffff);   // immortal
            NAMES[usize(i)] = s;
        }
    }
    u64 root = nsobject.class_object();
    u64 fh = fbase.define("NSFileHandle", root, 0, SIZE);
    fbase.set_cls(fbase.NSFILEHANDLE, fh);
    fbase.cm(fh, "fileHandleForReadingAtPath:", "@24@0:8@16", base.fn_addr(quasar_NSFileHandle_forReadingAtPath));
    fbase.cm(fh, "fileHandleForWritingAtPath:", "@24@0:8@16", base.fn_addr(quasar_NSFileHandle_forWritingAtPath));
    fbase.cm(fh, "fileHandleForUpdatingAtPath:", "@24@0:8@16", base.fn_addr(quasar_NSFileHandle_forUpdatingAtPath));
    fbase.cm(fh, "fileHandleForReadingFromURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSFileHandle_forReadingFromURL));
    fbase.cm(fh, "fileHandleForWritingToURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSFileHandle_forWritingToURL));
    fbase.cm(fh, "fileHandleForUpdatingURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSFileHandle_forUpdatingURL));
    fbase.cm(fh, "fileHandleWithStandardInput", "@16@0:8", base.fn_addr(quasar_NSFileHandle_standardInput));
    fbase.cm(fh, "fileHandleWithStandardOutput", "@16@0:8", base.fn_addr(quasar_NSFileHandle_standardOutput));
    fbase.cm(fh, "fileHandleWithStandardError", "@16@0:8", base.fn_addr(quasar_NSFileHandle_standardError));
    fbase.cm(fh, "fileHandleWithNullDevice", "@16@0:8", base.fn_addr(quasar_NSFileHandle_nullDevice));
    fbase.im(fh, "initWithFileDescriptor:", "@20@0:8i16", base.fn_addr(quasar_NSFileHandle_initWithFileDescriptor));
    fbase.im(fh, "initWithFileDescriptor:closeOnDealloc:", "@24@0:8i16c20", base.fn_addr(quasar_NSFileHandle_initWithFileDescriptorClose));
    fbase.im(fh, "fileDescriptor", "i16@0:8", base.fn_addr(quasar_NSFileHandle_fileDescriptor));
    fbase.im(fh, "dealloc", "v16@0:8", base.fn_addr(quasar_NSFileHandle_dealloc));
    fbase.im(fh, "readDataToEndOfFile", "@16@0:8", base.fn_addr(quasar_NSFileHandle_readDataToEndOfFile));
    fbase.im(fh, "availableData", "@16@0:8", base.fn_addr(quasar_NSFileHandle_availableData));
    fbase.im(fh, "readDataOfLength:", "@24@0:8Q16", base.fn_addr(quasar_NSFileHandle_readDataOfLength));
    fbase.im(fh, "writeData:", "v24@0:8@16", base.fn_addr(quasar_NSFileHandle_writeData));
    fbase.im(fh, "offsetInFile", "Q16@0:8", base.fn_addr(quasar_NSFileHandle_offsetInFile));
    fbase.im(fh, "seekToEndOfFile", "Q16@0:8", base.fn_addr(quasar_NSFileHandle_seekToEndOfFile));
    fbase.im(fh, "seekToFileOffset:", "v24@0:8Q16", base.fn_addr(quasar_NSFileHandle_seekToFileOffset));
    fbase.im(fh, "truncateFileAtOffset:", "v24@0:8Q16", base.fn_addr(quasar_NSFileHandle_truncateFileAtOffset));
    fbase.im(fh, "synchronizeFile", "v16@0:8", base.fn_addr(quasar_NSFileHandle_synchronizeFile));
    fbase.im(fh, "closeFile", "v16@0:8", base.fn_addr(quasar_NSFileHandle_closeFile));
    fbase.im(fh, "readDataToEndOfFileAndReturnError:", "@24@0:8^@16", base.fn_addr(quasar_NSFileHandle_readToEndError));
    fbase.im(fh, "readDataUpToLength:error:", "@32@0:8Q16^@24", base.fn_addr(quasar_NSFileHandle_readUpToLengthError));
    fbase.im(fh, "writeData:error:", "c32@0:8@16^@24", base.fn_addr(quasar_NSFileHandle_writeDataError));
    fbase.im(fh, "getOffset:error:", "c32@0:8^Q16^@24", base.fn_addr(quasar_NSFileHandle_getOffsetError));
    fbase.im(fh, "seekToEndReturningOffset:error:", "c32@0:8^Q16^@24", base.fn_addr(quasar_NSFileHandle_seekToEndError));
    fbase.im(fh, "seekToOffset:error:", "c32@0:8Q16^@24", base.fn_addr(quasar_NSFileHandle_seekToOffsetError));
    fbase.im(fh, "truncateAtOffset:error:", "c32@0:8Q16^@24", base.fn_addr(quasar_NSFileHandle_truncateError));
    fbase.im(fh, "synchronizeAndReturnError:", "c24@0:8^@16", base.fn_addr(quasar_NSFileHandle_synchronizeError));
    fbase.im(fh, "closeAndReturnError:", "c24@0:8^@16", base.fn_addr(quasar_NSFileHandle_closeError));
    fbase.im(fh, "readInBackgroundAndNotify", "v16@0:8", base.fn_addr(quasar_NSFileHandle_readInBackgroundAndNotify));
    fbase.im(fh, "readInBackgroundAndNotifyForModes:", "v24@0:8@16", base.fn_addr(quasar_NSFileHandle_readInBackgroundAndNotifyForModes));
}
