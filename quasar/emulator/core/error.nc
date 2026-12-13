// emulator.core.error: the emulator's error type (docs/ARCHITECTURE.md §6).
// An Error is a plain value: a kind, an optional errno and a message of at
// most MESSAGE_MAX bytes (longer messages are cut, never overflowed), so it
// can travel in results without allocation.
@mode(controlled) module emulator.core.error;
import core.fmt;
import core.ffi;

extern "C" c_char* strerror(c_int errnum);

public enum Kind : u8 {
    Check,          // a check failed (doctor): exit 1
    Usage,          // bad command line: exit 2
    Config,         // bad configuration: exit 3
    Io,             // an operating-system call failed: exit 4
    Unsupported,    // the input or host is not supported: exit 5
    NotImplemented, // the feature is planned but not written yet: exit 6
    Invalid,        // an input file is malformed: exit 7
    Internal,       // a bug in Quasar: exit 70
}

public constexpr usize MESSAGE_MAX = 200;

// A Write sink over a fixed buffer that drops what does not fit.
struct Buffer { u8[200] bytes; usize len; bool cut; }
impl fmt.Write for Buffer {
    void write_str(Self& self, str s) {
        for (usize i = 0; i < s.len; i++) {
            if (self->len == MESSAGE_MAX) {
                self->cut = true;
                return;
            }
            self->bytes[self->len] = s[i];
            self->len++;
        }
    }
}

public struct Error {
    public Kind kind;
    public i32 os_code; // errno, or 0
    u8[200] msg;
    usize len;
    bool cut;
}

impl Error {
    public str message(const Self& self) {
        str all = &self->msg;
        return all.sub(0, self->len);
    }
    // True when the message was longer than MESSAGE_MAX and was cut.
    public bool truncated(const Self& self) { return self->cut; }
    public i32 exit_status(const Self& self) { return exit_status_of(self->kind); }
}

public i32 exit_status_of(Kind k) {
    switch (k) {
        case Kind.Check: return 1;
        case Kind.Usage: return 2;
        case Kind.Config: return 3;
        case Kind.Io: return 4;
        case Kind.Unsupported: return 5;
        case Kind.NotImplemented: return 6;
        case Kind.Invalid: return 7;
        case Kind.Internal: return 70;
    }
}

Error from_buffer(Kind k, i32 code, const Buffer& b) {
    Error e = Error{.kind = k, .os_code = code, .len = b->len, .cut = b->cut};
    for (usize i = 0; i < b->len; i++) { e.msg[i] = b->bytes[i]; }
    return e;
}

// error.make(Kind.Config, "{}:{}: unknown key '{}'", file, line, key)
@format public Error make(Kind k, fmt.Args args) {
    Buffer b = Buffer{.len = 0, .cut = false};
    fmt.write(&mut b, &args);
    return from_buffer(k, 0, &b);
}

// error.invalid("...") is error.make(Kind.Invalid, "...").
@format public Error invalid(fmt.Args args) {
    Buffer b = Buffer{.len = 0, .cut = false};
    fmt.write(&mut b, &args);
    return from_buffer(Kind.Invalid, 0, &b);
}

// An Io error carrying errno; Display appends the C library's text for it.
@format public Error os(i32 code, fmt.Args args) {
    Buffer b = Buffer{.len = 0, .cut = false};
    fmt.write(&mut b, &args);
    return from_buffer(Kind.Io, code, &b);
}

// The C library's description of errno code.
public str<'static> describe_errno(i32 code) {
    unsafe { return ffi.to_str(strerror(c_int(code))); }
}

impl fmt.Display for Error {
    void fmt(const Self& self, fmt.Out& o) {
        o->write_str(self->message());
        if (self->os_code != 0) { fmt.put(o, ": {}", describe_errno(self->os_code)); }
    }
}
