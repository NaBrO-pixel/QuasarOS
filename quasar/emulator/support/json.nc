// emulator.support.json: JSON text (RFC 8259) read into a tree
// (docs/FOUNDATION.md F4b), pure NovaC with no Objective-C, for
// NSJSONSerialization. Hostile input is expected: every error has a
// reason, a line and a column, and nesting stops at 512 levels.
//
// The text may be UTF-8, UTF-16 or UTF-32, either byte order, with or
// without a byte order mark (RFC 8259 §8.1 asks for UTF-8; Apple's
// reader also takes the others, telling them apart by where the zero
// bytes of the first characters are, as RFC 4627 §3 described). Strings
// must be well formed: escapes as RFC 8259 §7 lists them, a \u
// surrogate pair for characters above U+FFFF, no unpaired surrogate, no
// control character below U+0020 unescaped.
@mode(controlled) module emulator.support.json;
import std.heap.{Heap};
import alloc.vec.{Vec};

extern "C" {
    f64 strtod(const u8* s, u64* end);
}

public constexpr u64 T_OBJECT = 1;
public constexpr u64 T_ARRAY = 2;
public constexpr u64 T_STRING = 3;
public constexpr u64 T_INTEGER = 4;   // fits in i64
public constexpr u64 T_REAL = 5;      // a fraction, an exponent, or too big for i64
public constexpr u64 T_TRUE = 6;
public constexpr u64 T_FALSE = 7;
public constexpr u64 T_NULL = 8;
public constexpr u32 MAX_DEPTH = 512;

// Nodes are 3 words each: kind, then
// - object: first kid, pairs (kids: key, value, key, value ...);
// - array: first kid, count;
// - string: pool offset, byte count (UTF-8);
// - integer: the i64's bits; real: the f64's bits.
public struct Doc {
    public Vec<u64, Heap> nodes;
    public Vec<u64, Heap> kids;
    public Vec<u8, Heap> pool;
    public u64 root;
    public bool ok;
    public str<'static> error;
    public usize line;     // of the error, from 1
    public usize column;   // of the error, from 1, in characters
}

public u64 kind(const Doc& d, u64 n) { return *d->nodes.at(usize(3 * n)); }
public u64 word(const Doc& d, u64 n, u64 k) { return *d->nodes.at(usize(3 * n + k)); }
public u64 count(const Doc& d, u64 n) { return word(d, n, 2); }
public u64 element(const Doc& d, u64 n, u64 i) { return *d->kids.at(usize(word(d, n, 1) + i)); }
public u64 key_at(const Doc& d, u64 n, u64 i) { return *d->kids.at(usize(word(d, n, 1) + 2 * i)); }
public u64 value_at(const Doc& d, u64 n, u64 i) { return *d->kids.at(usize(word(d, n, 1) + 2 * i + 1)); }
public slice<const u8> bytes(const Doc& d, u64 n) {
    slice<const u8> all = d->pool.as_slice();
    return all.sub(usize(word(d, n, 1)), usize(word(d, n, 1) + word(d, n, 2)));
}
public i64 integer(const Doc& d, u64 n) { return bitcast::<i64>(word(d, n, 1)); }
public f64 real(const Doc& d, u64 n) { return bitcast::<f64>(word(d, n, 1)); }

u64 add(Doc& d, u64 k, u64 x, u64 y) {
    u64 n = u64(d->nodes.len() / 3);
    d->nodes.push(k);
    d->nodes.push(x);
    d->nodes.push(y);
    return n;
}

// ---- decoding the text to code points ------------------------------------------------------------

// The input as code points (after decoding UTF-8/16/32); positions in
// errors are counted in characters.
struct In {
    Vec<u32, Heap> c;
    usize i;
    bool bad;
    usize bad_at;   // index into c
    str<'static> why;
}
void fail(In& s, str<'static> why) {
    if (s->bad) return;
    s->bad = true;
    s->bad_at = s->i;
    s->why = why;
}
bool more(const In& s) { return s->i < s->c.len(); }
u32 peek(const In& s) { return s->i < s->c.len() ? *s->c.at(s->i) : 0; }

// Decodes t into s->c; false (with why) when it is not well formed.
bool decode(slice<const u8> t, In& s) {
    usize n = t.len;
    usize i = 0;
    // The encoding: a byte order mark, else the zero bytes of the first
    // four (a JSON text starts with two ASCII characters, or one).
    u32 enc = 8;      // 8, 16 or 32 bits
    bool big = false;
    if (n >= 4 && t[0] == 0 && t[1] == 0 && t[2] == 0xfe && t[3] == 0xff) { enc = 32; big = true; i = 4; }
    else if (n >= 4 && t[0] == 0xff && t[1] == 0xfe && t[2] == 0 && t[3] == 0) { enc = 32; i = 4; }
    else if (n >= 3 && t[0] == 0xef && t[1] == 0xbb && t[2] == 0xbf) { i = 3; }
    else if (n >= 2 && t[0] == 0xfe && t[1] == 0xff) { enc = 16; big = true; i = 2; }
    else if (n >= 2 && t[0] == 0xff && t[1] == 0xfe) { enc = 16; i = 2; }
    else if (n >= 4 && t[0] == 0 && t[1] == 0 && t[2] == 0 && t[3] != 0) { enc = 32; big = true; }
    else if (n >= 4 && t[0] != 0 && t[1] == 0 && t[2] == 0 && t[3] == 0) { enc = 32; }
    else if (n >= 2 && t[0] == 0 && t[1] != 0) { enc = 16; big = true; }
    else if (n >= 2 && t[0] != 0 && t[1] == 0) { enc = 16; }
    if (enc == 32) {
        if ((n - i) % 4 != 0) { s->why = "UTF-32 text whose length is not a multiple of 4"; return false; }
        while (i < n) {
            u32 v = big ? (u32(t[i]) << 24) | (u32(t[i + 1]) << 16) | (u32(t[i + 2]) << 8) | u32(t[i + 3])
                        : (u32(t[i + 3]) << 24) | (u32(t[i + 2]) << 16) | (u32(t[i + 1]) << 8) | u32(t[i]);
            if (v > 0x10ffff || (v >= 0xd800 && v < 0xe000)) { s->why = "UTF-32 text with a value that is not a character"; return false; }
            s->c.push(v);
            i = i + 4;
        }
        return true;
    }
    if (enc == 16) {
        if ((n - i) % 2 != 0) { s->why = "UTF-16 text whose length is odd"; return false; }
        while (i < n) {
            u32 v = big ? (u32(t[i]) << 8) | u32(t[i + 1]) : (u32(t[i + 1]) << 8) | u32(t[i]);
            i = i + 2;
            if (v >= 0xd800 && v < 0xdc00 && i < n) {
                u32 w = big ? (u32(t[i]) << 8) | u32(t[i + 1]) : (u32(t[i + 1]) << 8) | u32(t[i]);
                if (w >= 0xdc00 && w < 0xe000) {
                    v = 0x10000 + ((v - 0xd800) << 10) + (w - 0xdc00);
                    i = i + 2;
                }
            }
            if (v >= 0xd800 && v < 0xe000) { s->why = "UTF-16 text with an unpaired surrogate"; return false; }
            s->c.push(v);
        }
        return true;
    }
    while (i < n) {
        u8 c = t[i];
        if (c < 0x80) {
            s->c.push(u32(c));
            i++;
            continue;
        }
        usize k = 0;
        u32 v = 0;
        u32 least = 0;
        if (c >= 0xc2 && c <= 0xdf) { k = 1; v = u32(c & 0x1f); least = 0x80; }
        else if (c >= 0xe0 && c <= 0xef) { k = 2; v = u32(c & 0x0f); least = 0x800; }
        else if (c >= 0xf0 && c <= 0xf4) { k = 3; v = u32(c & 0x07); least = 0x10000; }
        else { s->why = "text that is not UTF-8"; return false; }
        if (i + k >= n) { s->why = "text that is not UTF-8"; return false; }
        for (usize j = 1; j <= k; j++) {
            u8 b = t[i + j];
            if ((b & 0xc0) != 0x80) { s->why = "text that is not UTF-8"; return false; }
            v = (v << 6) | u32(b & 0x3f);
        }
        if (v < least || v > 0x10ffff || (v >= 0xd800 && v < 0xe000)) { s->why = "text that is not UTF-8"; return false; }
        s->c.push(v);
        i = i + k + 1;
    }
    return true;
}

// ---- parsing -------------------------------------------------------------------------------------

void put_utf8(Doc& d, u32 c) {
    if (c < 0x80) {
        d->pool.push(u8(c));
    } else if (c < 0x800) {
        d->pool.push(u8(0xc0 | (c >> 6)));
        d->pool.push(u8(0x80 | (c & 0x3f)));
    } else if (c < 0x10000) {
        d->pool.push(u8(0xe0 | (c >> 12)));
        d->pool.push(u8(0x80 | ((c >> 6) & 0x3f)));
        d->pool.push(u8(0x80 | (c & 0x3f)));
    } else {
        d->pool.push(u8(0xf0 | (c >> 18)));
        d->pool.push(u8(0x80 | ((c >> 12) & 0x3f)));
        d->pool.push(u8(0x80 | ((c >> 6) & 0x3f)));
        d->pool.push(u8(0x80 | (c & 0x3f)));
    }
}
// RFC 8259 §2: white space is space, tab, line feed and carriage return.
void skip(In& s) {
    while (more(s)) {
        u32 c = peek(s);
        if (c != 0x20 && c != 0x09 && c != 0x0a && c != 0x0d) return;
        s->i++;
    }
}
i32 hex(u32 c) {
    if (c >= u32('0') && c <= u32('9')) return i32(c - u32('0'));
    if (c >= u32('a') && c <= u32('f')) return i32(c - u32('a')) + 10;
    if (c >= u32('A') && c <= u32('F')) return i32(c - u32('A')) + 10;
    return -1;
}
// Four hex digits after "\u"; -1 when they are not.
i64 four(In& s) {
    if (s->i + 4 > s->c.len()) return -1;
    i64 v = 0;
    for (usize k = 0; k < 4; k++) {
        i32 h = hex(*s->c.at(s->i + k));
        if (h < 0) return -1;
        v = v * 16 + i64(h);
    }
    s->i = s->i + 4;
    return v;
}
// A string at s->i (the opening quote).
u64 string(In& s, Doc& d) {
    usize start = s->i;
    s->i++;
    usize a = d->pool.len();
    while (true) {
        if (!more(s)) { s->i = start; fail(s, "an unterminated string"); return 0; }
        u32 c = peek(s);
        if (c == u32('"')) {
            s->i++;
            break;
        }
        if (c < 0x20) { fail(s, "a control character in a string (it must be escaped)"); return 0; }
        if (c != u32('\\')) {
            put_utf8(d, c);
            s->i++;
            continue;
        }
        s->i++;
        if (!more(s)) { s->i = start; fail(s, "an unterminated string"); return 0; }
        u32 e = peek(s);
        usize esc = s->i - 1;
        s->i++;
        if (e == u32('"') || e == u32('\\') || e == u32('/')) { put_utf8(d, e); }
        else if (e == u32('b')) { put_utf8(d, 8); }
        else if (e == u32('f')) { put_utf8(d, 12); }
        else if (e == u32('n')) { put_utf8(d, 10); }
        else if (e == u32('r')) { put_utf8(d, 13); }
        else if (e == u32('t')) { put_utf8(d, 9); }
        else if (e == u32('u')) {
            i64 v = four(s);
            if (v < 0) { s->i = esc; fail(s, "\\u without four hexadecimal digits"); return 0; }
            if (v >= 0xd800 && v < 0xdc00) {
                // A high surrogate needs "\uDC00".."\uDFFF" next.
                if (s->i + 1 < s->c.len() && *s->c.at(s->i) == u32('\\') && *s->c.at(s->i + 1) == u32('u')) {
                    s->i = s->i + 2;
                    i64 w = four(s);
                    if (w >= 0xdc00 && w < 0xe000) {
                        v = 0x10000 + ((v - 0xd800) << 10) + (w - 0xdc00);
                    } else {
                        s->i = esc;
                        fail(s, "an unpaired surrogate in \\u");
                        return 0;
                    }
                } else {
                    s->i = esc;
                    fail(s, "an unpaired surrogate in \\u");
                    return 0;
                }
            } else if (v >= 0xdc00 && v < 0xe000) {
                s->i = esc;
                fail(s, "an unpaired surrogate in \\u");
                return 0;
            }
            put_utf8(d, u32(v));
        } else {
            s->i = esc;
            fail(s, "an escape that JSON does not have");
            return 0;
        }
    }
    u64 len = u64(d->pool.len() - a);
    return add(d, T_STRING, u64(a), len);
}
bool digit(u32 c) { return c >= u32('0') && c <= u32('9'); }
// A number (RFC 8259 §6): -? (0 | [1-9][0-9]*) (. [0-9]+)? ([eE] [+-]? [0-9]+)?
u64 number(In& s, Doc& d) {
    usize start = s->i;
    bool neg = false;
    if (peek(s) == u32('-')) {
        neg = true;
        s->i++;
    }
    if (!more(s) || !digit(peek(s))) { s->i = start; fail(s, "a number without digits"); return 0; }
    if (peek(s) == u32('0') && s->i + 1 < s->c.len() && digit(*s->c.at(s->i + 1))) {
        fail(s, "a number with a leading zero");
        return 0;
    }
    while (more(s) && digit(peek(s))) s->i++;
    bool integral = true;
    if (more(s) && peek(s) == u32('.')) {
        integral = false;
        s->i++;
        if (!more(s) || !digit(peek(s))) { fail(s, "a number with no digits after the point"); return 0; }
        while (more(s) && digit(peek(s))) s->i++;
    }
    if (more(s) && (peek(s) == u32('e') || peek(s) == u32('E'))) {
        integral = false;
        s->i++;
        if (more(s) && (peek(s) == u32('+') || peek(s) == u32('-'))) s->i++;
        if (!more(s) || !digit(peek(s))) { fail(s, "a number with no digits in its exponent"); return 0; }
        while (more(s) && digit(peek(s))) s->i++;
    }
    usize end = s->i;
    if (integral) {
        // Exactly in i64, or else a real.
        u64 mag = 0;
        bool fits = true;
        for (usize k = start + (neg ? 1 : 0); k < end && fits; k++) {
            u64 dgt = u64(*s->c.at(k) - u32('0'));
            if (mag > (0xffffffffffffffff - dgt) / 10) { fits = false; } else { mag = mag * 10 + dgt; }
        }
        if (fits && !neg && mag <= 0x7fffffffffffffff) return add(d, T_INTEGER, mag, 0);
        if (fits && neg && mag <= 0x8000000000000000) return add(d, T_INTEGER, mag == 0 ? 0 : ~mag + 1, 0);
    }
    // strtod on the number's text (ASCII by the grammar), NUL-terminated.
    Vec<u8, Heap> z = Vec::<u8, Heap>.with(Heap.new());
    for (usize k = start; k < end; k++) z.push(u8(*s->c.at(k)));
    z.push(0);
    f64 v = 0.0;
    unsafe { v = strtod(z.as_slice().as_ptr(), null); }
    if (v != v || v > 1.7976931348623157e308 || v < -1.7976931348623157e308) {
        s->i = start;
        fail(s, "a number too large for a double");
        return 0;
    }
    return add(d, T_REAL, bitcast::<u64>(v), 0);
}
bool word_at(In& s, str w) {
    if (s->i + w.len > s->c.len()) return false;
    for (usize k = 0; k < w.len; k++) {
        if (*s->c.at(s->i + k) != u32(w[k])) return false;
    }
    s->i = s->i + w.len;
    return true;
}
u64 value(In& s, Doc& d, u32 depth) {
    skip(s);
    if (!more(s)) { fail(s, "expected a value"); return 0; }
    u32 c = peek(s);
    if (c == u32('{') || c == u32('[')) {
        if (depth > MAX_DEPTH) { fail(s, "nesting deeper than 512"); return 0; }
        bool obj = c == u32('{');
        u32 close = obj ? u32('}') : u32(']');
        s->i++;
        Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
        skip(s);
        if (more(s) && peek(s) == close) {
            s->i++;
        } else {
            while (!s->bad) {
                if (obj) {
                    skip(s);
                    bool left = more(s);
                    if (!left || peek(s) != u32('"')) { fail(s, left ? "an object key that is not a string" : "an unterminated object"); break; }
                    items.push(string(s, d));
                    skip(s);
                    if (s->bad) break;
                    if (!more(s) || peek(s) != u32(':')) { fail(s, "expected \":\" after an object key"); break; }
                    s->i++;
                }
                items.push(value(s, d, depth + 1));
                skip(s);
                if (s->bad) break;
                if (!more(s)) { fail(s, obj ? "an unterminated object" : "an unterminated array"); break; }
                u32 n = peek(s);
                s->i++;
                if (n == close) break;
                if (n != u32(',')) {
                    s->i--;
                    fail(s, obj ? "expected \",\" or \"}\" in an object" : "expected \",\" or \"]\" in an array");
                    break;
                }
            }
        }
        if (s->bad) return 0;
        usize first = d->kids.len();
        for (usize k = 0; k < items.len(); k++) d->kids.push(*items.at(k));
        u64 cnt = obj ? u64(items.len() / 2) : u64(items.len());
        return add(d, obj ? T_OBJECT : T_ARRAY, u64(first), cnt);
    }
    if (c == u32('"')) return string(s, d);
    if (c == u32('-') || digit(c)) return number(s, d);
    if (word_at(s, "true")) return add(d, T_TRUE, 0, 0);
    if (word_at(s, "false")) return add(d, T_FALSE, 0, 0);
    if (word_at(s, "null")) return add(d, T_NULL, 0, 0);
    fail(s, "an unexpected character");
    return 0;
}

// Reads JSON text t. A top-level value that is not an object or an array
// (a "fragment") is refused unless fragments.
public Doc read(slice<const u8> t, bool fragments) {
    Doc d = Doc{.nodes = Vec::<u64, Heap>.with(Heap.new()), .kids = Vec::<u64, Heap>.with(Heap.new()),
                .pool = Vec::<u8, Heap>.with(Heap.new()), .root = 0, .ok = false, .error = "", .line = 0, .column = 0};
    In s = In{.c = Vec::<u32, Heap>.with(Heap.new()), .i = 0, .bad = false, .bad_at = 0, .why = ""};
    if (!decode(t, &mut s)) {
        d.error = s.why;
        d.line = 1;
        d.column = 1;
        return d;
    }
    skip(&mut s);
    if (!more(&s)) {
        fail(&mut s, "no value");
    } else {
        u32 c = peek(&s);
        if (!fragments && c != u32('{') && c != u32('[')) {
            fail(&mut s, "a top-level value that is not an object or an array (a fragment)");
        } else {
            d.root = value(&mut s, &mut d, 1);
            skip(&mut s);
            if (!s.bad && more(&s)) fail(&mut s, "garbage after the value");
        }
    }
    d.ok = !s.bad;
    if (s.bad) {
        d.error = s.why;
        // Line and column of the error (LF, CR LF or CR end a line).
        usize line = 1;
        usize col = 1;
        for (usize k = 0; k < s.bad_at && k < s.c.len(); k++) {
            u32 c = *s.c.at(k);
            if (c == 0x0a || (c == 0x0d && !(k + 1 < s.c.len() && *s.c.at(k + 1) == 0x0a))) {
                line++;
                col = 1;
            } else if (c != 0x0d) {
                col++;
            }
        }
        d.line = line;
        d.column = col;
    }
    return d;
}
