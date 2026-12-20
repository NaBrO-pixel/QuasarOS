// emulator.libraries.cf.string: CFString (docs/FRAMEWORKS.md §3).
//
// Layout (offsets from the object):
//   0  isa, 8 flags, 12 retain count   (base.Header)
//  16  characters: 8-bit units (ASCII, NUL-terminated) or UTF-16 units
//  24  length in UTF-16 units (CFIndex)
//  32  capacity in units (mutable strings)
// which is also the layout of clang's constant strings (CFSTR), whose
// flags are 0x7c8 (8-bit) or 0x7d0 (UTF-16). WIDE (0x10) is the flag
// bit those two differ in, and Quasar uses it the same way.
//
// Immutable strings are 8-bit when every character is ASCII, else UTF-16.
// Mutable strings are always UTF-16. Indexes and lengths count UTF-16
// units, as CoreFoundation's do. Encodings: ASCII, UTF-8, ISO Latin-1,
// UTF-16 (host order, BE, LE), and Mac Roman for ASCII text only (its
// upper half is not translated: such text is refused, as an unconvertible
// string is). Case mapping is Unicode's full mapping for the root locale
// (the locale argument is ignored; Final_Sigma applied); case-insensitive
// comparison and search use simple case folding of UTF-16 units (so "ß"
// does not match "ss"). CFStringFold folds case fully. A misuse that CoreFoundation stops on (an index out of
// range, changing an immutable string) is reported and aborts.
@mode(controlled) module emulator.libraries.cf.string;
import core.ffi;
import emulator.core.log;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.unicode;
import std.heap.{Heap};
import alloc.vec.{Vec};

extern "C" {
    f64 strtod(const u8* s, u64* end);
}

public constexpr u32 WIDE = 0x10;
public constexpr usize SIZE = 40;

public constexpr u32 ENC_MACROMAN = 0;
public constexpr u32 ENC_UNICODE = 0x0100;
public constexpr u32 ENC_UTF8 = 0x08000100;
public constexpr u32 ENC_LATIN1 = 0x0201;
public constexpr u32 ENC_ASCII = 0x0600;
public constexpr u32 ENC_UTF16BE = 0x10000100;
public constexpr u32 ENC_UTF16LE = 0x14000100;

public constexpr u64 COMPARE_CASE_INSENSITIVE = 1;
public constexpr u64 COMPARE_BACKWARDS = 4;
public constexpr u64 COMPARE_ANCHORED = 8;

public struct Range {
    public i64 loc;
    public i64 len;
}

public bool is_string(u64 o) { return base.type_of(o) == base.TYPE_STRING; }

public bool supported(u32 enc) {
    return enc == ENC_MACROMAN || enc == ENC_UNICODE || enc == ENC_UTF8 || enc == ENC_LATIN1 ||
           enc == ENC_ASCII || enc == ENC_UTF16BE || enc == ENC_UTF16LE;
}

// ---- reading ----------------------------------------------------------------------

public u64 chars(u64 o) { return base.load64(o + 16); }
public i64 length(u64 o) { return base.int64(base.load64(o + 24)); }
public bool wide(u64 o) { return (base.flags(o) & WIDE) != 0; }

public u16 at(u64 o, i64 i) {
    if (wide(o)) return base.load16(chars(o) + u64(i) * 2);
    return u16(base.load8(chars(o) + u64(i)));
}

public void check(u64 o, str what) {
    if (!is_string(o)) base.fatal_in(what, "the argument is not a CFString");
}

void check_range(u64 o, Range r, str what) {
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > length(o)) base.fatal_in(what, "range out of bounds");
}

// The string's text as UTF-8 (lone surrogates become U+FFFD).
public void utf8(u64 o, buf.Buf& b) {
    i64 n = length(o);
    if (!wide(o)) {
        buf.bytes(b, chars(o), usize(n));
        return;
    }
    i64 i = 0;
    while (i < n) {
        u32 c = u32(at(o, i));
        i++;
        if (c >= 0xd800 && c < 0xdc00 && i < n) {
            u32 d = u32(at(o, i));
            if (d >= 0xdc00 && d < 0xe000) {
                c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
                i++;
            }
        }
        if (c >= 0xd800 && c < 0xe000) c = 0xfffd;
        buf.scalar(b, c);
    }
}

// ---- creating ---------------------------------------------------------------------

// A new immutable string from n UTF-16 units at src (8-bit when all are ASCII).
public u64 from_units(u64 src, i64 n) {
    bool ascii = true;
    for (i64 i = 0; i < n; i++) {
        if (base.load16(src + u64(i) * 2) >= 0x80) { ascii = false; break; }
    }
    u64 o = base.create(base.TYPE_STRING, SIZE, ascii ? 0 : WIDE);
    if (ascii) {
        u64 p = base.mem_alloc(usize(n) + 1);
        for (i64 i = 0; i < n; i++) base.store8(p + u64(i), u8(base.load16(src + u64(i) * 2)));
        base.store8(p + u64(n), 0);
        base.store64(o + 16, p);
    } else {
        u64 p = base.mem_alloc(usize(n) * 2);
        base.copy(p, src, usize(n) * 2);
        base.store64(o + 16, p);
    }
    base.store64(o + 24, u64(n));
    base.store64(o + 32, u64(n));
    return o;
}

// A new immutable string from n ASCII bytes at src.
public u64 from_ascii(u64 src, usize n) {
    u64 o = base.create(base.TYPE_STRING, SIZE, 0);
    u64 p = base.mem_alloc(n + 1);
    base.copy(p, src, n);
    base.store8(p + u64(n), 0);
    base.store64(o + 16, p);
    base.store64(o + 24, u64(n));
    base.store64(o + 32, u64(n));
    return o;
}

// Growable UTF-16 units, while decoding.
struct Units {
    u64 p;
    i64 len;
    i64 cap;
}

void put(Units& u, u32 c) {
    if (u->len + 2 > u->cap) {
        u->cap = u->cap < 16 ? 32 : u->cap * 2;
        u->p = base.mem_grow(u->p, usize(u->cap) * 2);
    }
    if (c >= 0x10000) {
        u32 v = c - 0x10000;
        base.store16(u->p + u64(u->len) * 2, u16(0xd800 + (v >> 10)));
        base.store16(u->p + u64(u->len) * 2 + 2, u16(0xdc00 + (v & 0x3ff)));
        u->len = u->len + 2;
    } else {
        base.store16(u->p + u64(u->len) * 2, u16(c));
        u->len++;
    }
}

// Decodes n bytes at src in encoding enc into UTF-16 units; false when
// they are not valid in it (or the encoding is not supported).
bool decode(u64 src, usize n, u32 enc, Units& u) {
    if (enc == ENC_ASCII || enc == ENC_MACROMAN) {
        for (usize i = 0; i < n; i++) {
            u8 c = base.load8(src + u64(i));
            if (c >= 0x80) return false;
            put(u, u32(c));
        }
        return true;
    }
    if (enc == ENC_LATIN1) {
        for (usize i = 0; i < n; i++) put(u, u32(base.load8(src + u64(i))));
        return true;
    }
    if (enc == ENC_UNICODE || enc == ENC_UTF16BE || enc == ENC_UTF16LE) {
        if (n % 2 != 0) return false;
        usize i = 0;
        bool big = enc == ENC_UTF16BE;
        if (enc == ENC_UNICODE && n >= 2) {
            // A byte-order mark decides; without one, host order (little).
            u16 bom = base.load16(src);
            if (bom == 0xfeff) { i = 2; } else if (bom == 0xfffe) { i = 2; big = true; }
        }
        while (i < n) {
            u16 v = base.load16(src + u64(i));
            if (big) v = u16(((v & 0xff) << 8) | (v >> 8));
            put(u, u32(v));
            i = i + 2;
        }
        return true;
    }
    if (enc == ENC_UTF8) {
        usize i = 0;
        while (i < n) {
            u32 c = u32(base.load8(src + u64(i)));
            usize more = 0;
            u32 min = 0;
            if (c < 0x80) {
                more = 0;
            } else if ((c & 0xe0) == 0xc0) {
                more = 1; c = c & 0x1f; min = 0x80;
            } else if ((c & 0xf0) == 0xe0) {
                more = 2; c = c & 0x0f; min = 0x800;
            } else if ((c & 0xf8) == 0xf0) {
                more = 3; c = c & 0x07; min = 0x10000;
            } else {
                return false;
            }
            if (i + more >= n && more > 0) return false;
            for (usize k = 1; k <= more; k++) {
                u32 d = u32(base.load8(src + u64(i + k)));
                if ((d & 0xc0) != 0x80) return false;
                c = (c << 6) | (d & 0x3f);
            }
            if (c < min || c > 0x10ffff || (c >= 0xd800 && c < 0xe000)) return false;
            put(u, c);
            i = i + 1 + more;
        }
        return true;
    }
    return false;
}

// A new immutable string from n bytes at src in encoding enc, or 0.
public u64 from_bytes(u64 src, usize n, u32 enc) {
    Units u = Units{.p = 0, .len = 0, .cap = 0};
    if (!decode(src, n, enc, &mut u)) {
        base.mem_free(u.p);
        return 0;
    }
    u64 o = from_units(u.p, u.len);
    base.mem_free(u.p);
    return o;
}

// A new immutable string with NovaC text s (UTF-8).
public u64 from_str(str s) {
    if (s.len == 0) return from_ascii(0, 0);
    return from_bytes(u64(addr(s.as_ptr())), s.len, ENC_UTF8);
}

public u64 empty_mutable() {
    u64 o = base.create(base.TYPE_STRING, SIZE, WIDE | base.MUTABLE);
    base.store64(o + 16, base.mem_alloc(32));
    base.store64(o + 24, 0);
    base.store64(o + 32, 16);
    return o;
}

public bool is_mutable(u64 o) { return (base.flags(o) & base.MUTABLE) != 0; }

void check_mutable(u64 o, str what) {
    check(o, what);
    if (!is_mutable(o)) base.fatal_in(what, "the string is not mutable");
}

void reserve(u64 m, i64 more) {
    i64 need = length(m) + more;
    i64 cap = base.int64(base.load64(m + 32));
    if (need <= cap) return;
    while (cap < need) cap = cap * 2 + 16;
    base.store64(m + 16, base.mem_grow(chars(m), usize(cap) * 2));
    base.store64(m + 32, u64(cap));
}

// Replaces units [loc, loc+len) of mutable m with n units from string s
// starting at s_loc (s may be m itself, read before it changes).
public void replace(u64 m, i64 loc, i64 len, u64 s, i64 s_loc, i64 n) {
    u64 tmp = 0;
    if (n > 0) {
        tmp = base.mem_alloc(usize(n) * 2);
        for (i64 i = 0; i < n; i++) base.store16(tmp + u64(i) * 2, at(s, s_loc + i));
    }
    replace_units(m, loc, len, tmp, n);
    base.mem_free(tmp);
}

void replace_units(u64 m, i64 loc, i64 len, u64 src, i64 n) {
    i64 old = length(m);
    if (n > len) reserve(m, n - len);
    u64 p = chars(m);
    i64 tail = old - loc - len;
    // Move the tail, then copy the new units in.
    if (n != len && tail > 0) {
        if (n > len) {
            i64 k = tail - 1;
            while (k >= 0) {
                base.store16(p + u64(loc + n + k) * 2, base.load16(p + u64(loc + len + k) * 2));
                k--;
            }
        } else {
            for (i64 k = 0; k < tail; k++) base.store16(p + u64(loc + n + k) * 2, base.load16(p + u64(loc + len + k) * 2));
        }
    }
    for (i64 i = 0; i < n; i++) base.store16(p + u64(loc + i) * 2, base.load16(src + u64(i) * 2));
    base.store64(m + 24, u64(old - len + n));
}

public void append(u64 m, u64 s) { replace(m, length(m), 0, s, 0, length(s)); }

// Appends UTF-8 text to a mutable string.
public void append_str(u64 m, str s) {
    Units u = Units{.p = 0, .len = 0, .cap = 0};
    if (decode(u64(addr(s.as_ptr())), s.len, ENC_UTF8, &mut u)) replace_units(m, length(m), 0, u.p, u.len);
    base.mem_free(u.p);
}

// ---- comparing --------------------------------------------------------------------

public u16 fold(u16 c) {
    if (c < 0x80) return c >= u16('A') && c <= u16('Z') ? c + 32 : c;
    if (c >= 0xd800 && c < 0xe000) return c;
    u32 f = unicode.simple_fold(u32(c));
    return f < 0x10000 ? u16(f) : c;
}

static bool WARNED_OPTIONS = false;

// Options other than case-insensitive, backwards and anchored (nonliteral,
// localized, numerically, ...) are ignored, with one warning.
void check_options(u64 opts) {
    if ((opts & ~(COMPARE_CASE_INSENSITIVE | COMPARE_BACKWARDS | COMPARE_ANCHORED)) == 0) return;
    unsafe {
        if (WARNED_OPTIONS) return;
        WARNED_OPTIONS = true;
    }
    log.warn("CFString comparison options 0x{:x} are not supported and are ignored (docs/FRAMEWORKS.md §3)", opts & ~(COMPARE_CASE_INSENSITIVE | COMPARE_BACKWARDS | COMPARE_ANCHORED));
}

public i64 compare_range(u64 a, i64 aloc, i64 alen, u64 b, u64 opts) {
    bool ci = (opts & COMPARE_CASE_INSENSITIVE) != 0;
    i64 bn = length(b);
    i64 n = alen < bn ? alen : bn;
    for (i64 i = 0; i < n; i++) {
        u16 x = at(a, aloc + i);
        u16 y = at(b, i);
        if (ci) { x = fold(x); y = fold(y); }
        if (x < y) return -1;
        if (x > y) return 1;
    }
    if (alen < bn) return -1;
    if (alen > bn) return 1;
    return 0;
}

public bool equal(u64 a, u64 b) { return compare_range(a, 0, length(a), b, 0) == 0; }

@overflow(wrap) public u64 hash(u64 o) {
    u64 h = 0xcbf29ce484222325;
    i64 n = length(o);
    for (i64 i = 0; i < n; i++) {
        h = (h ^ u64(at(o, i))) * 0x100000001b3;
    }
    return h;
}

// Where find occurs in s within [loc, loc+len), or loc -1.
public Range find(u64 s, u64 f, i64 loc, i64 len, u64 opts) {
    i64 flen = length(f);
    Range missing = Range{.loc = -1, .len = 0};
    if (flen == 0 || flen > len) return missing;
    bool back = (opts & COMPARE_BACKWARDS) != 0;
    bool anchored = (opts & COMPARE_ANCHORED) != 0;
    i64 last = loc + len - flen;
    i64 i = back ? last : loc;
    while (i >= loc && i <= last) {
        if (compare_range(s, i, flen, f, opts) == 0) return Range{.loc = i, .len = flen};
        if (anchored) break;
        i = back ? i - 1 : i + 1;
    }
    return missing;
}

// ---- the C interface ------------------------------------------------------------------

public extern "C" u64 quasar_CFStringGetTypeID() { return base.TYPE_STRING; }

public extern "C" u64 quasar_CFStringCreateWithCString(u64 alloc, const c_char* s, u32 enc) {
    if (s == null) return 0;
    usize n = 0;
    unsafe { n = ffi.strlen(s); }
    return from_bytes(u64(addr(s)), n, enc);
}

public extern "C" u64 quasar_CFStringCreateWithBytes(u64 alloc, u64 bytes, i64 n, u32 enc, u64 external) {
    if (n < 0 || (bytes == 0 && n > 0)) return 0;
    return from_bytes(bytes, usize(n), enc);
}

public extern "C" u64 quasar_CFStringCreateWithCharacters(u64 alloc, u64 units, i64 n) {
    if (n < 0 || (units == 0 && n > 0)) return 0;
    return from_units(units, n);
}

public extern "C" u64 quasar_CFStringCreateCopy(u64 alloc, u64 s) {
    check(s, "CFStringCreateCopy");
    if (!is_mutable(s)) {
        base.retain(s);
        return s;
    }
    return from_units(chars(s), length(s));
}

public extern "C" u64 quasar_CFStringCreateWithSubstring(u64 alloc, u64 s, Range r) {
    check(s, "CFStringCreateWithSubstring");
    check_range(s, r, "CFStringCreateWithSubstring");
    u64 tmp = base.mem_alloc(usize(r.len) * 2 + 2);
    for (i64 i = 0; i < r.len; i++) base.store16(tmp + u64(i) * 2, at(s, r.loc + i));
    u64 o = from_units(tmp, r.len);
    base.mem_free(tmp);
    return o;
}

public extern "C" u64 quasar_CFStringCreateMutable(u64 alloc, i64 max) { return empty_mutable(); }

public extern "C" u64 quasar_CFStringCreateMutableCopy(u64 alloc, i64 max, u64 s) {
    check(s, "CFStringCreateMutableCopy");
    u64 m = empty_mutable();
    append(m, s);
    return m;
}

public extern "C" i64 quasar_CFStringGetLength(u64 s) {
    check(s, "CFStringGetLength");
    return length(s);
}

public extern "C" u16 quasar_CFStringGetCharacterAtIndex(u64 s, i64 i) {
    check(s, "CFStringGetCharacterAtIndex");
    if (i < 0 || i >= length(s)) base.fatal_in("CFStringGetCharacterAtIndex", "index out of bounds");
    return at(s, i);
}

public extern "C" void quasar_CFStringGetCharacters(u64 s, Range r, u64 out) {
    check(s, "CFStringGetCharacters");
    check_range(s, r, "CFStringGetCharacters");
    for (i64 i = 0; i < r.len; i++) base.store16(out + u64(i) * 2, at(s, r.loc + i));
}

// The string in encoding enc, into b; false when a character has no
// representation in it.
public bool encode(u64 s, u32 enc, buf.Buf& b) {
    if (enc == ENC_UTF8) {
        // Lone surrogates have no UTF-8 form.
        i64 n = length(s);
        for (i64 i = 0; i < n; i++) {
            u16 c = at(s, i);
            if (c >= 0xd800 && c < 0xdc00) {
                if (i + 1 >= n) return false;
                u16 d = at(s, i + 1);
                if (d < 0xdc00 || d >= 0xe000) return false;
                i++;
            } else if (c >= 0xdc00 && c < 0xe000) {
                return false;
            }
        }
        utf8(s, b);
        return true;
    }
    i64 n = length(s);
    if (enc == ENC_ASCII || enc == ENC_MACROMAN || enc == ENC_LATIN1) {
        u16 limit = enc == ENC_LATIN1 ? 0x100 : 0x80;
        for (i64 i = 0; i < n; i++) {
            u16 c = at(s, i);
            if (c >= limit) return false;
            buf.byte(b, u8(c));
        }
        return true;
    }
    if (enc == ENC_UNICODE || enc == ENC_UTF16LE || enc == ENC_UTF16BE) {
        for (i64 i = 0; i < n; i++) {
            u16 c = at(s, i);
            if (enc == ENC_UTF16BE) {
                buf.byte(b, u8(c >> 8));
                buf.byte(b, u8(c & 0xff));
            } else {
                buf.byte(b, u8(c & 0xff));
                buf.byte(b, u8(c >> 8));
            }
        }
        return true;
    }
    return false;
}

public extern "C" bool quasar_CFStringGetCString(u64 s, u64 out, i64 size, u32 enc) {
    check(s, "CFStringGetCString");
    if (out == 0 || size <= 0) return false;
    buf.Buf b = buf.make();
    bool ok = encode(s, enc, &mut b) && enc != ENC_UNICODE && enc != ENC_UTF16LE && enc != ENC_UTF16BE;
    if (ok && i64(b.len) + 1 <= size) {
        base.copy(out, b.p, b.len);
        base.store8(out + u64(b.len), 0);
    } else {
        ok = false;
    }
    buf.release(&mut b);
    return ok;
}

// The 8-bit characters themselves, for an 8-bit (ASCII) string and an
// encoding ASCII is a subset of; else NULL, which CoreFoundation allows.
public extern "C" u64 quasar_CFStringGetCStringPtr(u64 s, u32 enc) {
    check(s, "CFStringGetCStringPtr");
    if (wide(s) || is_mutable(s)) return 0;
    if (enc == ENC_ASCII || enc == ENC_UTF8 || enc == ENC_MACROMAN || enc == ENC_LATIN1) return chars(s);
    return 0;
}

public extern "C" i64 quasar_CFStringGetMaximumSizeForEncoding(i64 len, u32 enc) {
    if (len < 0) return -1;
    if (enc == ENC_UTF8) return len * 3;
    if (enc == ENC_UNICODE || enc == ENC_UTF16BE || enc == ENC_UTF16LE) return len * 2;
    return len;
}

public extern "C" u32 quasar_CFStringGetSystemEncoding() { return ENC_MACROMAN; }

public extern "C" bool quasar_CFStringIsEncodingAvailable(u32 enc) { return supported(enc); }

public extern "C" i64 quasar_CFStringCompare(u64 a, u64 b, u64 opts) {
    check(a, "CFStringCompare");
    check(b, "CFStringCompare");
    check_options(opts);
    return compare_range(a, 0, length(a), b, opts);
}

public extern "C" bool quasar_CFStringHasPrefix(u64 s, u64 p) {
    check(s, "CFStringHasPrefix");
    check(p, "CFStringHasPrefix");
    i64 n = length(p);
    if (n > length(s)) return false;
    return compare_range(s, 0, n, p, 0) == 0;
}

public extern "C" bool quasar_CFStringHasSuffix(u64 s, u64 p) {
    check(s, "CFStringHasSuffix");
    check(p, "CFStringHasSuffix");
    i64 n = length(p);
    i64 m = length(s);
    if (n > m) return false;
    return compare_range(s, m - n, n, p, 0) == 0;
}

public extern "C" Range quasar_CFStringFind(u64 s, u64 f, u64 opts) {
    check(s, "CFStringFind");
    check(f, "CFStringFind");
    check_options(opts);
    Range r = find(s, f, 0, length(s), opts);
    if (r.loc < 0) return Range{.loc = -1, .len = 0};   // kCFNotFound
    return r;
}

public extern "C" void quasar_CFStringAppend(u64 m, u64 s) {
    check_mutable(m, "CFStringAppend");
    check(s, "CFStringAppend");
    append(m, s);
}

public extern "C" void quasar_CFStringAppendCString(u64 m, const c_char* s, u32 enc) {
    check_mutable(m, "CFStringAppendCString");
    if (s == null) return;
    usize n = 0;
    unsafe { n = ffi.strlen(s); }
    Units u = Units{.p = 0, .len = 0, .cap = 0};
    if (decode(u64(addr(s)), n, enc, &mut u)) replace_units(m, length(m), 0, u.p, u.len);
    base.mem_free(u.p);
}

public extern "C" void quasar_CFStringAppendCharacters(u64 m, u64 units, i64 n) {
    check_mutable(m, "CFStringAppendCharacters");
    if (n > 0) replace_units(m, length(m), 0, units, n);
}

public extern "C" void quasar_CFStringInsert(u64 m, i64 i, u64 s) {
    check_mutable(m, "CFStringInsert");
    check(s, "CFStringInsert");
    if (i < 0 || i > length(m)) base.fatal_in("CFStringInsert", "index out of bounds");
    replace(m, i, 0, s, 0, length(s));
}

public extern "C" void quasar_CFStringDelete(u64 m, Range r) {
    check_mutable(m, "CFStringDelete");
    check_range(m, r, "CFStringDelete");
    replace_units(m, r.loc, r.len, 0, 0);
}

public extern "C" void quasar_CFStringReplaceAll(u64 m, u64 s) {
    check_mutable(m, "CFStringReplaceAll");
    check(s, "CFStringReplaceAll");
    replace(m, 0, length(m), s, 0, length(s));
}

// ---- code points ----------------------------------------------------------------

public Vec<u32, Heap> points_vec() { return Vec::<u32, Heap>.with(Heap.new()); }

// Appends the code points of units [loc, loc+len) of s; a lone surrogate
// is kept as its own value.
public void points(u64 s, i64 loc, i64 len, Vec<u32, Heap>& out) {
    i64 i = loc;
    i64 end = loc + len;
    while (i < end) {
        u32 c = u32(at(s, i));
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < end) {
            u32 d = u32(at(s, i + 1));
            if (d >= 0xdc00 && d < 0xe000) {
                out->push(0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00));
                i = i + 2;
                continue;
            }
        }
        out->push(c);
        i++;
    }
}

void units_of(slice<const u32> cps, Units& u) {
    for (usize i = 0; i < cps.len; i++) put(u, cps[i]);
}

// A new immutable string of the code points.
public u64 from_points(slice<const u32> cps) {
    Units u = Units{.p = 0, .len = 0, .cap = 0};
    units_of(cps, &mut u);
    u64 o = from_units(u.p, u.len);
    base.mem_free(u.p);
    return o;
}

// Replaces the whole content of mutable m with the code points.
public void set_points(u64 m, slice<const u32> cps) {
    Units u = Units{.p = 0, .len = 0, .cap = 0};
    units_of(cps, &mut u);
    replace_units(m, 0, length(m), u.p, u.len);
    base.mem_free(u.p);
}

// ---- case, normalization, trimming -------------------------------------------------------

public constexpr u64 COMPARE_DIACRITIC_INSENSITIVE = 128;
public constexpr u64 COMPARE_WIDTH_INSENSITIVE = 256;

public constexpr i64 NORM_D = 0;
public constexpr i64 NORM_KD = 1;
public constexpr i64 NORM_C = 2;
public constexpr i64 NORM_KC = 3;

void change_case(u64 m, bool upper) {
    Vec<u32, Heap> src = points_vec();
    points(m, 0, length(m), &mut src);
    Vec<u32, Heap> out = points_vec();
    if (upper) unicode.upper_into(src.as_slice(), &mut out); else unicode.lower_into(src.as_slice(), &mut out);
    set_points(m, out.as_slice());
}

// Word separators of capitalizing: white space and line terminators.
public bool is_space_or_newline(u32 c) {
    if (c == 0x20 || (c >= 0x09 && c <= 0x0d) || c == 0x85 || c == 0xA0) return true;
    return unicode.is_separator(c);
}

// The first character of each word src title case, the others src lower case.
public void capitalize_points(slice<const u32> src, Vec<u32, Heap>& out) {
    bool start = true;
    for (usize i = 0; i < src.len; i++) {
        u32 c = src[i];
        if (is_space_or_newline(c)) {
            out->push(c);
            start = true;
            continue;
        }
        if (start) {
            unicode.full_title(c, out);
            start = false;
        } else if (c == 0x03A3) {
            out->push(unicode.final_sigma(src, i) ? 0x03C2 : 0x03C3);
        } else {
            unicode.full_lower(c, out);
        }
    }
}

public void normalize_points(slice<const u32> src, i64 form, Vec<u32, Heap>& out) {
    unicode.normalize(src, form == NORM_KD || form == NORM_KC, form == NORM_C || form == NORM_KC, out);
}

// CFStringFold's options: case (full folding), diacritics (marks removed
// after canonical decomposition, then recomposed) and width (compatibility
// mappings of the halfwidth and fullwidth forms, U+FF00-U+FFEF).
public void fold_points(slice<const u32> src, u64 opts, Vec<u32, Heap>& out) {
    Vec<u32, Heap> cur = points_vec();
    for (usize i = 0; i < src.len; i++) cur.push(src[i]);
    if ((opts & COMPARE_WIDTH_INSENSITIVE) != 0) {
        Vec<u32, Heap> w = points_vec();
        for (usize i = 0; i < cur.len(); i++) {
            u32 c = *cur.at(i);
            if (c >= 0xFF00 && c <= 0xFFEF) unicode.decompose_into(c, true, &mut w); else w.push(c);
        }
        cur = w;
    }
    if ((opts & COMPARE_DIACRITIC_INSENSITIVE) != 0) {
        Vec<u32, Heap> d = points_vec();
        unicode.normalize(cur.as_slice(), false, false, &mut d);
        Vec<u32, Heap> bare = points_vec();
        for (usize i = 0; i < d.len(); i++) {
            u32 c = *d.at(i);
            if (unicode.category(c) != unicode.MN) bare.push(c);
        }
        Vec<u32, Heap> c2 = points_vec();
        unicode.normalize(bare.as_slice(), false, true, &mut c2);
        cur = c2;
    }
    if ((opts & COMPARE_CASE_INSENSITIVE) != 0) {
        unicode.fold_into(cur.as_slice(), out);
        return;
    }
    for (usize i = 0; i < cur.len(); i++) out->push(*cur.at(i));
}

void apply(u64 m, u32 what, i64 form, u64 opts) {
    Vec<u32, Heap> src = points_vec();
    points(m, 0, length(m), &mut src);
    Vec<u32, Heap> out = points_vec();
    if (what == 0) capitalize_points(src.as_slice(), &mut out);
    if (what == 1) normalize_points(src.as_slice(), form, &mut out);
    if (what == 2) fold_points(src.as_slice(), opts, &mut out);
    set_points(m, out.as_slice());
}

public extern "C" void quasar_CFStringUppercase(u64 m, u64 locale) {
    check_mutable(m, "CFStringUppercase");
    change_case(m, true);
}

public extern "C" void quasar_CFStringLowercase(u64 m, u64 locale) {
    check_mutable(m, "CFStringLowercase");
    change_case(m, false);
}

public extern "C" void quasar_CFStringCapitalize(u64 m, u64 locale) {
    check_mutable(m, "CFStringCapitalize");
    apply(m, 0, 0, 0);
}

public extern "C" void quasar_CFStringNormalize(u64 m, i64 form) {
    check_mutable(m, "CFStringNormalize");
    if (form < NORM_D || form > NORM_KC) base.fatal_in("CFStringNormalize", "the normalization form is not one of D, KD, C and KC");
    apply(m, 1, form, 0);
}

public extern "C" void quasar_CFStringFold(u64 m, u64 opts, u64 locale) {
    check_mutable(m, "CFStringFold");
    apply(m, 2, 0, opts);
}

// Removes every leading and trailing occurrence of t from m.
public extern "C" void quasar_CFStringTrim(u64 m, u64 t) {
    check_mutable(m, "CFStringTrim");
    check(t, "CFStringTrim");
    i64 tl = length(t);
    if (tl == 0) return;
    i64 a = 0;
    i64 n = length(m);
    while (a + tl <= n && compare_range(m, a, tl, t, 0) == 0) a = a + tl;
    i64 b = n;
    while (b - tl >= a && compare_range(m, b - tl, tl, t, 0) == 0) b = b - tl;
    replace_units(m, b, n - b, 0, 0);
    replace_units(m, 0, a, 0, 0);
}

// Removes leading and trailing white space and line terminators.
public extern "C" void quasar_CFStringTrimWhitespace(u64 m) {
    check_mutable(m, "CFStringTrimWhitespace");
    i64 n = length(m);
    i64 a = 0;
    while (a < n && is_space_or_newline(u32(at(m, a)))) a++;
    i64 b = n;
    while (b > a && is_space_or_newline(u32(at(m, b - 1)))) b--;
    replace_units(m, b, n - b, 0, 0);
    replace_units(m, 0, a, 0, 0);
}

// Leading white space, an optional sign and decimal digits; 0 when there
// are none. Values beyond 32 bits saturate.
public extern "C" i32 quasar_CFStringGetIntValue(u64 s) {
    check(s, "CFStringGetIntValue");
    i64 n = length(s);
    i64 i = 0;
    while (i < n && (at(s, i) == u16(' ') || at(s, i) == u16('\t') || at(s, i) == u16('\n'))) i++;
    bool neg = false;
    if (i < n && (at(s, i) == u16('-') || at(s, i) == u16('+'))) {
        neg = at(s, i) == u16('-');
        i++;
    }
    i64 v = 0;
    while (i < n && at(s, i) >= u16('0') && at(s, i) <= u16('9')) {
        if (v < 0x100000000) v = v * 10 + i64(at(s, i) - u16('0'));
        i++;
    }
    if (neg) v = -v;
    if (v > 0x7fffffff) return 0x7fffffff;
    if (v < -0x80000000) return -0x7fffffff - 1;
    return i32(v);
}

public extern "C" f64 quasar_CFStringGetDoubleValue(u64 s) {
    check(s, "CFStringGetDoubleValue");
    buf.Buf b = buf.make();
    i64 n = length(s);
    for (i64 i = 0; i < n && i < 512; i++) {
        u16 c = at(s, i);
        buf.byte(&mut b, c < 0x80 ? u8(c) : u8('?'));
    }
    buf.byte(&mut b, 0);
    f64 v = 0.0;
    unsafe { v = strtod(ptr_from_addr::<u8>(usize(b.p)), null); }
    buf.release(&mut b);
    return v;
}

// Strings made by __CFStringMakeConstantString live for the whole process
// and are shared by content.
static u64[256] CONSTANTS = {};
static usize NCONSTANTS = 0;

public extern "C" u64 quasar___CFStringMakeConstantString(const c_char* s) {
    if (s == null) return 0;
    usize n = 0;
    unsafe { n = ffi.strlen(s); }
    u64 fresh = from_bytes(u64(addr(s)), n, ENC_UTF8);
    if (fresh == 0) fresh = from_bytes(u64(addr(s)), n, ENC_LATIN1);
    unsafe {
        for (usize i = 0; i < NCONSTANTS; i++) {
            if (equal(CONSTANTS[i], fresh)) {
                quasar_cf_string_finalize(fresh);
                base.free_object(fresh);
                return CONSTANTS[i];
            }
        }
        base.set_flags(fresh, base.flags(fresh) & ~base.HEAP);
        if (NCONSTANTS < 256) {
            CONSTANTS[NCONSTANTS] = fresh;
            NCONSTANTS++;
        }
    }
    return fresh;
}

// ---- registered operations --------------------------------------------------------------

public extern "C" void quasar_cf_string_finalize(u64 o) { base.mem_free(chars(o)); }
public extern "C" bool quasar_cf_string_equal_op(u64 a, u64 b) { return equal(a, b); }
public extern "C" u64 quasar_cf_string_hash_op(u64 o) { return hash(o); }
public extern "C" u64 quasar_cf_string_describe_op(u64 o) { return quasar_CFStringCreateCopy(0, o); }

public void init() {
    base.register(base.TYPE_STRING, "CFString", base.fn_addr(quasar_cf_string_finalize), base.fn_addr(quasar_cf_string_equal_op),
                  base.fn_addr(quasar_cf_string_hash_op), base.fn_addr(quasar_cf_string_describe_op));
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 37;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFStringGetTypeID";
        case 1: return "_CFStringCreateWithCString";
        case 2: return "_CFStringCreateWithBytes";
        case 3: return "_CFStringCreateWithCharacters";
        case 4: return "_CFStringCreateCopy";
        case 5: return "_CFStringCreateWithSubstring";
        case 6: return "_CFStringCreateMutable";
        case 7: return "_CFStringCreateMutableCopy";
        case 8: return "_CFStringGetLength";
        case 9: return "_CFStringGetCharacterAtIndex";
        case 10: return "_CFStringGetCharacters";
        case 11: return "_CFStringGetCString";
        case 12: return "_CFStringGetCStringPtr";
        case 13: return "_CFStringGetMaximumSizeForEncoding";
        case 14: return "_CFStringGetSystemEncoding";
        case 15: return "_CFStringIsEncodingAvailable";
        case 16: return "_CFStringCompare";
        case 17: return "_CFStringHasPrefix";
        case 18: return "_CFStringHasSuffix";
        case 19: return "_CFStringFind";
        case 20: return "_CFStringAppend";
        case 21: return "_CFStringAppendCString";
        case 22: return "_CFStringAppendCharacters";
        case 23: return "_CFStringInsert";
        case 24: return "_CFStringDelete";
        case 25: return "_CFStringReplaceAll";
        case 26: return "_CFStringUppercase";
        case 27: return "_CFStringLowercase";
        case 28: return "_CFStringGetIntValue";
        case 29: return "_CFStringGetDoubleValue";
        case 30: return "___CFStringMakeConstantString";
        case 31: return "___CFConstantStringClassReference";
        case 32: return "_CFStringCapitalize";
        case 33: return "_CFStringNormalize";
        case 34: return "_CFStringFold";
        case 35: return "_CFStringTrim";
        case 36: return "_CFStringTrimWhitespace";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFStringGetTypeID);
        case 1: return base.fn_addr(quasar_CFStringCreateWithCString);
        case 2: return base.fn_addr(quasar_CFStringCreateWithBytes);
        case 3: return base.fn_addr(quasar_CFStringCreateWithCharacters);
        case 4: return base.fn_addr(quasar_CFStringCreateCopy);
        case 5: return base.fn_addr(quasar_CFStringCreateWithSubstring);
        case 6: return base.fn_addr(quasar_CFStringCreateMutable);
        case 7: return base.fn_addr(quasar_CFStringCreateMutableCopy);
        case 8: return base.fn_addr(quasar_CFStringGetLength);
        case 9: return base.fn_addr(quasar_CFStringGetCharacterAtIndex);
        case 10: return base.fn_addr(quasar_CFStringGetCharacters);
        case 11: return base.fn_addr(quasar_CFStringGetCString);
        case 12: return base.fn_addr(quasar_CFStringGetCStringPtr);
        case 13: return base.fn_addr(quasar_CFStringGetMaximumSizeForEncoding);
        case 14: return base.fn_addr(quasar_CFStringGetSystemEncoding);
        case 15: return base.fn_addr(quasar_CFStringIsEncodingAvailable);
        case 16: return base.fn_addr(quasar_CFStringCompare);
        case 17: return base.fn_addr(quasar_CFStringHasPrefix);
        case 18: return base.fn_addr(quasar_CFStringHasSuffix);
        case 19: return base.fn_addr(quasar_CFStringFind);
        case 20: return base.fn_addr(quasar_CFStringAppend);
        case 21: return base.fn_addr(quasar_CFStringAppendCString);
        case 22: return base.fn_addr(quasar_CFStringAppendCharacters);
        case 23: return base.fn_addr(quasar_CFStringInsert);
        case 24: return base.fn_addr(quasar_CFStringDelete);
        case 25: return base.fn_addr(quasar_CFStringReplaceAll);
        case 26: return base.fn_addr(quasar_CFStringUppercase);
        case 27: return base.fn_addr(quasar_CFStringLowercase);
        case 28: return base.fn_addr(quasar_CFStringGetIntValue);
        case 29: return base.fn_addr(quasar_CFStringGetDoubleValue);
        case 30: return base.fn_addr(quasar___CFStringMakeConstantString);
        case 31: return base.class_word(base.TYPE_STRING);
        case 32: return base.fn_addr(quasar_CFStringCapitalize);
        case 33: return base.fn_addr(quasar_CFStringNormalize);
        case 34: return base.fn_addr(quasar_CFStringFold);
        case 35: return base.fn_addr(quasar_CFStringTrim);
        case 36: return base.fn_addr(quasar_CFStringTrimWhitespace);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
