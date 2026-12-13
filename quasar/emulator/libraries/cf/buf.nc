// emulator.libraries.cf.buf: a growable byte buffer on the C heap, for
// building UTF-8 text (formatting, descriptions, NSLog lines).
@mode(controlled) module emulator.libraries.cf.buf;
import emulator.libraries.cf.base;

public struct Buf {
    public u64 p;
    public usize len;
    public usize cap;
}

public Buf make() { return Buf{.p = 0, .len = 0, .cap = 0}; }

public void reserve(Buf& b, usize more) {
    if (b->len + more <= b->cap) return;
    usize c = b->cap == 0 ? 64 : b->cap;
    while (c < b->len + more) c = c * 2;
    b->p = base.mem_grow(b->p, c);
    b->cap = c;
}

public void byte(Buf& b, u8 v) {
    reserve(b, 1);
    base.store8(b->p + u64(b->len), v);
    b->len++;
}

public void bytes(Buf& b, u64 src, usize n) {
    reserve(b, n);
    base.copy(b->p + u64(b->len), src, n);
    b->len = b->len + n;
}

public void text(Buf& b, str s) {
    reserve(b, s.len);
    for (usize i = 0; i < s.len; i++) base.store8(b->p + u64(b->len + i), s[i]);
    b->len = b->len + s.len;
}

// A Unicode scalar value as UTF-8.
public void scalar(Buf& b, u32 c) {
    if (c < 0x80) {
        byte(b, u8(c));
    } else if (c < 0x800) {
        byte(b, u8(0xc0 | (c >> 6)));
        byte(b, u8(0x80 | (c & 0x3f)));
    } else if (c < 0x10000) {
        byte(b, u8(0xe0 | (c >> 12)));
        byte(b, u8(0x80 | ((c >> 6) & 0x3f)));
        byte(b, u8(0x80 | (c & 0x3f)));
    } else {
        byte(b, u8(0xf0 | (c >> 18)));
        byte(b, u8(0x80 | ((c >> 12) & 0x3f)));
        byte(b, u8(0x80 | ((c >> 6) & 0x3f)));
        byte(b, u8(0x80 | (c & 0x3f)));
    }
}

public void unsigned(Buf& b, u64 v) {
    u8[20] d = {};
    usize n = 0;
    while (true) {
        d[n] = u8(u64('0') + v % 10);
        n++;
        v = v / 10;
        if (v == 0) break;
    }
    for (usize i = 0; i < n; i++) byte(b, d[n - 1 - i]);
}

public void signed(Buf& b, i64 v) {
    if (v < 0) {
        byte(b, '-');
        unsigned(b, u64(-(v + 1)) + 1);
    } else {
        unsigned(b, u64(v));
    }
}

public void hex(Buf& b, u64 v) {
    str<'static> digits = "0123456789abcdef";
    u8[16] d = {};
    usize n = 0;
    while (true) {
        d[n] = digits[usize(v & 15)];
        n++;
        v = v >> 4;
        if (v == 0) break;
    }
    for (usize i = 0; i < n; i++) byte(b, d[n - 1 - i]);
}

// The bytes so far (valid until the buffer changes).
public str<'static> view(const Buf& b) {
    if (b->len == 0) return "";
    unsafe {
        const u8* p = ptr_from_addr::<u8>(usize(b->p));
        return slice_from_raw(p, b->len);
    }
}

public void release(Buf& b) {
    base.mem_free(b->p);
    b->p = 0;
    b->len = 0;
    b->cap = 0;
}
