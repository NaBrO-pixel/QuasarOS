// emulator.runtime.errors: errno messages for Darwin errno values
// (docs/RUNTIME.md §2). errno holds Darwin values after Quasar's shims, so
// strerror and perror translate back to Linux's value to ask glibc for the
// text; Darwin-only values have their own messages.
@mode(controlled) module emulator.runtime.errors;
import core.ffi;
import emulator.core.text;
import emulator.runtime.darwin;
import emulator.runtime.libc;

extern "C" {
    c_char* strerror(c_int e);
    i64 write(c_int fd, const u8* buf, usize n);
}

// The message for a Darwin errno value, into out (NUL-terminated, cut to
// fit); false for a value Darwin does not define ("Unknown error: N").
public bool message(i32 d, slice<u8> out) {
    text.Fixed m = text.Fixed.empty();
    bool known = true;
    if (darwin.darwin_only_message(d) is some(s)) {
        bool a = m.set(s);
    } else {
        i32 l = darwin.errno_to_linux(d);
        if (d == 0) {
            bool a = m.set("Undefined error: 0");
        } else if (l <= 0) {
            known = false;
            bool a = m.set("Unknown error: ");
            push_int(&mut m, d);
        } else {
            unsafe { bool a = m.set(ffi.to_str(strerror(c_int(l)))); }
        }
    }
    str s = m.as_str();
    if (out.len == 0) return known;
    usize n = s.len < out.len - 1 ? s.len : out.len - 1;
    for (usize i = 0; i < n; i++) out[i] = s[i];
    out[n] = 0;
    return known;
}

void push_int(text.Fixed& m, i32 v) {
    u8[12] d = {};
    usize n = 0;
    bool neg = v < 0;
    i64 x = neg ? -i64(v) : i64(v);
    while (true) {
        d[n] = u8(i64('0') + x % 10);
        n++;
        x = x / 10;
        if (x == 0) break;
    }
    if (neg) bool a = m->push("-");
    for (usize i = 0; i < n; i++) {
        str one = &d;
        bool b = m->push(one.sub(n - 1 - i, n - i));
    }
}

@thread_local static u8[256] BUFFER = {};

extern "C" u64 quasar_strerror(c_int d) {
    unsafe {
        bool known = message(i32(d), &mut BUFFER);
        return u64(addr(&BUFFER[0]));
    }
}

// Darwin's strerror_r is the XSI one: 0, EINVAL (unknown value, message
// still written) or ERANGE (buffer too small, message cut).
extern "C" c_int quasar_strerror_r(c_int d, u8* buf, usize n) {
    if (buf == null || n == 0) return c_int(darwin.ERANGE);
    u8[256] full = {};
    bool known = message(i32(d), &mut full);
    usize len = 0;
    while (full[len] != 0) len++;
    slice<u8> out = libc.bytes_at(u64(addr(buf)), n);
    usize k = len < n - 1 ? len : n - 1;
    for (usize i = 0; i < k; i++) out[i] = full[i];
    out[k] = 0;
    if (!known) return c_int(darwin.EINVAL);
    return len >= n ? c_int(darwin.ERANGE) : 0;
}

// "prefix: message\n" on standard error, for the current (Darwin) errno.
extern "C" void quasar_perror(const c_char* prefix) {
    i32 saved = libc.errno();
    u8[256] msg = {};
    bool known = message(saved, &mut msg);
    text.Fixed line = text.Fixed.empty();
    if (prefix != null) {
        unsafe {
            str p = ffi.to_str(prefix);
            if (p.len > 0) {
                bool a = line.push(p);
                bool b = line.push(": ");
            }
        }
    }
    usize n = 0;
    while (msg[n] != 0) n++;
    str m = &msg;
    bool c = line.push(m.sub(0, n));
    bool d = line.push("\n");
    str all = line.as_str();
    unsafe { write(2, all.as_ptr(), all.len); }
    libc.set_errno(saved);
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "_strerror")) return some(libc.fn_addr(quasar_strerror));
    if (text.equals(n, "_strerror_r")) return some(libc.fn_addr(quasar_strerror_r));
    if (text.equals(n, "_perror")) return some(libc.fn_addr(quasar_perror));
    return none;
}
