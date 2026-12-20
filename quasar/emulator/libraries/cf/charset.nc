// emulator.libraries.cf.charset: CFCharacterSet (docs/FRAMEWORKS.md §3,
// docs/FOUNDATION.md F1), written from Apple's documentation of
// CFCharacterSet and NSCharacterSet.
//
// A set is a sorted list of disjoint, non-adjacent ranges of code points
// [lo, end) within 0..U+10FFFF. The predefined sets are made on first use
// from the Unicode Character Database tables (libraries/cf/unicode.nc,
// UCD 15.1.0) by the definitions Apple documents for NSCharacterSet:
//   control              Cc, Cf
//   whitespace           Zs and U+0009
//   whitespaceAndNewline Z*, U+0009-U+000D and U+0085
//   decimalDigit         Nd
//   letter               L*, M*
//   lowercaseLetter      Ll
//   uppercaseLetter      Lu, Lt
//   nonBase              M*
//   decomposable         characters with a canonical decomposition
//   alphaNumeric         L*, M*, N*
//   punctuation          P*
//   illegal              Cn (unassigned code points, noncharacters)
//   capitalizedLetter    Lt
//   symbol               S*
//   newline              U+000A-U+000D, U+0085, U+2028, U+2029
// They are immortal and shared. The bitmap representation is the one
// CFCharacterSet documents: 8192 bytes for the Basic Multilingual Plane
// (bit c & 7 of byte c >> 3), then for each other plane that has members
// one byte with the plane number and its 8192 bytes.
@mode(controlled) module emulator.libraries.cf.charset;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data;
import emulator.libraries.cf.string;
import emulator.libraries.cf.unicode;

public constexpr u64 TYPE = 24;
constexpr u32 LIMIT = 0x110000;
constexpr usize SIZE = 40;

// The predefined sets (CFCharacterSetPredefinedSet).
public constexpr u64 CONTROL = 1;
public constexpr u64 WHITESPACE = 2;
public constexpr u64 WHITESPACE_AND_NEWLINE = 3;
public constexpr u64 DECIMAL_DIGIT = 4;
public constexpr u64 LETTER = 5;
public constexpr u64 LOWERCASE_LETTER = 6;
public constexpr u64 UPPERCASE_LETTER = 7;
public constexpr u64 NON_BASE = 8;
public constexpr u64 DECOMPOSABLE = 9;
public constexpr u64 ALPHANUMERIC = 10;
public constexpr u64 PUNCTUATION = 11;
public constexpr u64 ILLEGAL = 12;
public constexpr u64 CAPITALIZED_LETTER = 13;
public constexpr u64 SYMBOL = 14;
public constexpr u64 NEWLINE = 15;
constexpr u64 NPREDEFINED = 16;

static u64[16] PREDEFINED = {};

// Object: header, +16 ranges (pairs of u32: lo, end), +24 number of
// ranges, +32 capacity in ranges.
public u64 ranges(u64 s) { return base.load64(s + 16); }
public u64 nranges(u64 s) { return base.load64(s + 24); }
public u32 lo(u64 s, u64 k) { return base.load32(ranges(s) + k * 8); }
public u32 end(u64 s, u64 k) { return base.load32(ranges(s) + k * 8 + 4); }
void set_range(u64 s, u64 k, u32 a, u32 b) {
    base.store32(ranges(s) + k * 8, a);
    base.store32(ranges(s) + k * 8 + 4, b);
}
void reserve(u64 s, u64 n) {
    u64 cap = base.load64(s + 32);
    if (n <= cap) return;
    u64 c = cap < 8 ? 8 : cap * 2;
    if (c < n) c = n;
    base.store64(s + 16, base.mem_grow(ranges(s), usize(c) * 8));
    base.store64(s + 32, c);
}

public u64 make(bool mutable) {
    u64 s = base.create(TYPE, SIZE, mutable ? base.MUTABLE : 0);
    if (s == 0) base.fatal("CFCharacterSet: out of memory");
    return s;
}

void check(u64 s, str what) {
    if (base.type_of(s) != TYPE) base.fatal_in(what, "the argument is not a CFCharacterSet");
}
void check_mutable(u64 s, str what) {
    check(s, what);
    if ((base.flags(s) & base.MUTABLE) == 0) base.fatal_in(what, "the character set is not mutable");
}

// Whether code point c is a member.
public bool contains(u64 s, u32 c) {
    u64 a = 0;
    u64 b = nranges(s);
    while (a < b) {
        u64 m = (a + b) / 2;
        if (c < lo(s, m)) {
            b = m;
        } else if (c >= end(s, m)) {
            a = m + 1;
        } else {
            return true;
        }
    }
    return false;
}

// Adds [a, b), merging touching and overlapping ranges.
public void add_range(u64 s, u32 a, u32 b) {
    if (b > LIMIT) b = LIMIT;
    if (a >= b) return;
    u64 n = nranges(s);
    // Fast path: appending after the last range (the builders do this).
    if (n == 0 || a > end(s, n - 1)) {
        reserve(s, n + 1);
        set_range(s, n, a, b);
        base.store64(s + 24, n + 1);
        return;
    }
    u64 i = 0;
    while (i < n && end(s, i) < a) i++;
    u64 j = i;
    u32 l = a;
    u32 h = b;
    while (j < n && lo(s, j) <= b) {
        if (lo(s, j) < l) l = lo(s, j);
        if (end(s, j) > h) h = end(s, j);
        j++;
    }
    u64 merged = j - i;
    if (merged == 0) {
        reserve(s, n + 1);
        u64 k = n;
        while (k > i) {
            set_range(s, k, lo(s, k - 1), end(s, k - 1));
            k--;
        }
        set_range(s, i, l, h);
        base.store64(s + 24, n + 1);
        return;
    }
    set_range(s, i, l, h);
    for (u64 k = j; k < n; k++) set_range(s, k - merged + 1, lo(s, k), end(s, k));
    base.store64(s + 24, n - merged + 1);
}

// Removes [a, b).
public void remove_range(u64 s, u32 a, u32 b) {
    if (b > LIMIT) b = LIMIT;
    if (a >= b) return;
    u64 n = nranges(s);
    u64 tmp = base.mem_alloc(usize(n + 2) * 8);
    u64 m = 0;
    for (u64 k = 0; k < n; k++) {
        u32 x = lo(s, k);
        u32 y = end(s, k);
        if (y <= a || x >= b) {
            base.store32(tmp + m * 8, x);
            base.store32(tmp + m * 8 + 4, y);
            m++;
            continue;
        }
        if (x < a) {
            base.store32(tmp + m * 8, x);
            base.store32(tmp + m * 8 + 4, a);
            m++;
        }
        if (y > b) {
            base.store32(tmp + m * 8, b);
            base.store32(tmp + m * 8 + 4, y);
            m++;
        }
    }
    reserve(s, m);
    for (u64 k = 0; k < m; k++) set_range(s, k, base.load32(tmp + k * 8), base.load32(tmp + k * 8 + 4));
    base.store64(s + 24, m);
    base.mem_free(tmp);
}

// Replaces s's ranges by their complement in 0..U+10FFFF.
public void invert(u64 s) {
    u64 n = nranges(s);
    u64 tmp = base.mem_alloc(usize(n + 2) * 8);
    u64 m = 0;
    u32 at = 0;
    for (u64 k = 0; k < n; k++) {
        if (lo(s, k) > at) {
            base.store32(tmp + m * 8, at);
            base.store32(tmp + m * 8 + 4, lo(s, k));
            m++;
        }
        at = end(s, k);
    }
    if (at < LIMIT) {
        base.store32(tmp + m * 8, at);
        base.store32(tmp + m * 8 + 4, LIMIT);
        m++;
    }
    reserve(s, m);
    for (u64 k = 0; k < m; k++) set_range(s, k, base.load32(tmp + k * 8), base.load32(tmp + k * 8 + 4));
    base.store64(s + 24, m);
    base.mem_free(tmp);
}

public void union_with(u64 s, u64 o) {
    if (s == o) return;
    u64 n = nranges(o);
    for (u64 k = 0; k < n; k++) add_range(s, lo(o, k), end(o, k));
}

public void intersect_with(u64 s, u64 o) {
    if (s == o) return;
    u64 n = nranges(s);
    u64 p = nranges(o);
    u64 tmp = base.mem_alloc(usize(n + p + 1) * 8);
    u64 m = 0;
    u64 i = 0;
    u64 j = 0;
    while (i < n && j < p) {
        u32 a = lo(s, i) > lo(o, j) ? lo(s, i) : lo(o, j);
        u32 b = end(s, i) < end(o, j) ? end(s, i) : end(o, j);
        if (a < b) {
            base.store32(tmp + m * 8, a);
            base.store32(tmp + m * 8 + 4, b);
            m++;
        }
        if (end(s, i) < end(o, j)) { i++; } else { j++; }
    }
    reserve(s, m);
    for (u64 k = 0; k < m; k++) set_range(s, k, base.load32(tmp + k * 8), base.load32(tmp + k * 8 + 4));
    base.store64(s + 24, m);
    base.mem_free(tmp);
}

public u64 copy(u64 src, bool mutable) {
    u64 s = make(mutable);
    u64 n = nranges(src);
    reserve(s, n);
    for (u64 k = 0; k < n; k++) set_range(s, k, lo(src, k), end(src, k));
    base.store64(s + 24, n);
    return s;
}

// Whether every member of b is in a.
public bool superset(u64 a, u64 b) {
    u64 n = nranges(a);
    u64 i = 0;
    for (u64 k = 0; k < nranges(b); k++) {
        while (i < n && end(a, i) <= lo(b, k)) i++;
        if (i >= n || lo(a, i) > lo(b, k) || end(a, i) < end(b, k)) return false;
    }
    return true;
}

// Adds (or removes) the characters of string str: UTF-16 units, a valid
// surrogate pair counting as one code point.
public void edit_string(u64 s, u64 str, bool add) {
    i64 n = string.length(str);
    i64 i = 0;
    while (i < n) {
        u32 c = u32(string.at(str, i));
        i++;
        if (c >= 0xd800 && c < 0xdc00 && i < n) {
            u32 d = u32(string.at(str, i));
            if (d >= 0xdc00 && d < 0xe000) {
                c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
                i++;
            }
        }
        if (add) { add_range(s, c, c + 1); } else { remove_range(s, c, c + 1); }
    }
}

// ---- predefined sets ------------------------------------------------------------------------

bool member_of(u64 which, u32 c) {
    if (which == DECOMPOSABLE) return unicode.has_canonical_decomposition(c);
    if (which == NEWLINE) return (c >= 0x0a && c <= 0x0d) || c == 0x85 || c == 0x2028 || c == 0x2029;
    u8 g = unicode.category(c);
    switch (which) {
        case 1: return g == unicode.CC || g == unicode.CF;
        case 2: return g == unicode.ZS || c == 0x09;
        case 3: return (g >= unicode.ZS && g <= unicode.ZP) || (c >= 0x09 && c <= 0x0d) || c == 0x85;
        case 4: return g == unicode.ND;
        case 5: return g <= unicode.ME;
        case 6: return g == unicode.LL;
        case 7: return g == unicode.LU || g == unicode.LT;
        case 8: return g >= unicode.MN && g <= unicode.ME;
        case 10: return g <= unicode.NO;
        case 11: return g >= unicode.PC && g <= unicode.PO;
        case 12: return g == unicode.CN;
        case 13: return g == unicode.LT;
        default: return g >= unicode.SM && g <= unicode.SO;
    }
}

u64 build(u64 which) {
    u64 s = make(false);
    u32 c = 0;
    while (c < LIMIT) {
        if (!member_of(which, c)) {
            c++;
            continue;
        }
        u32 a = c;
        while (c < LIMIT && member_of(which, c)) c++;
        add_range(s, a, c);
    }
    // Immortal: retains and releases leave it alone.
    base.store32(s + 12, 0xffffffff);
    return s;
}

// Predefined set which (1-15), or 0 for another number.
public u64 predefined(u64 which) {
    if (which < 1 || which >= NPREDEFINED) return 0;
    unsafe {
        u64* slot = &mut PREDEFINED[usize(which)];
        u64 have = atomic_load::<u64>(slot, acquire);
        if (have != 0) return have;
        u64 s = build(which);
        u64 old = atomic_cas::<u64>(slot, 0, s, seq_cst, acquire);
        if (old == 0) return s;
        // Another thread made it first: keep theirs.
        base.mem_free(ranges(s));
        base.free_object(s);
        return old;
    }
}

// ---- functions --------------------------------------------------------------------------------

public extern "C" u64 quasar_CFCharacterSetGetTypeID() { return TYPE; }
public extern "C" u64 quasar_CFCharacterSetGetPredefined(i64 which) {
    u64 s = predefined(u64(which));
    if (s == 0) base.fatal_in("CFCharacterSetGetPredefined", "not a predefined character set");
    return s;
}
public extern "C" u64 quasar_CFCharacterSetCreateWithCharactersInRange(u64 alloc, string.Range r) {
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > i64(LIMIT)) base.fatal_in("CFCharacterSetCreateWithCharactersInRange", "the range is outside U+0000-U+10FFFF");
    u64 s = make(false);
    add_range(s, u32(r.loc), u32(r.loc + r.len));
    return s;
}
public extern "C" u64 quasar_CFCharacterSetCreateWithCharactersInString(u64 alloc, u64 str) {
    if (base.type_of(str) != base.TYPE_STRING) base.fatal_in("CFCharacterSetCreateWithCharactersInString", "the argument is not a CFString");
    u64 s = make(false);
    edit_string(s, str, true);
    return s;
}
// The documented bitmap: 8192 bytes for plane 0, then (plane byte, 8192
// bytes) for others. NULL for data of another length.
public extern "C" u64 quasar_CFCharacterSetCreateWithBitmapRepresentation(u64 alloc, u64 d) {
    u64 s = make(false);
    if (d == 0) return s;
    if (base.type_of(d) != base.TYPE_DATA) base.fatal_in("CFCharacterSetCreateWithBitmapRepresentation", "the argument is not a CFData");
    u64 p = data.bytes(d);
    u64 n = u64(data.length(d));
    if (n < 8192 || (n - 8192) % 8193 != 0) {
        base.free_object(s);
        return 0;
    }
    u64 at = 0;
    u32 plane = 0;
    while (at < n) {
        if (at > 0) {
            plane = u32(base.load8(p + at));
            at++;
            if (plane < 1 || plane > 16) {
                base.mem_free(ranges(s));
                base.free_object(s);
                return 0;
            }
        }
        for (u32 c = 0; c < 0x10000; c++) {
            if ((base.load8(p + at + u64(c >> 3)) & u8(1 << (c & 7))) != 0) {
                u32 cp = (plane << 16) | c;
                add_range(s, cp, cp + 1);
            }
        }
        at = at + 8192;
    }
    return s;
}
public extern "C" u64 quasar_CFCharacterSetCreateInvertedSet(u64 alloc, u64 src) {
    check(src, "CFCharacterSetCreateInvertedSet");
    u64 s = copy(src, true);
    invert(s);
    base.set_flags(s, base.flags(s) & ~base.MUTABLE);
    return s;
}
public extern "C" bool quasar_CFCharacterSetIsSupersetOfSet(u64 a, u64 b) {
    check(a, "CFCharacterSetIsSupersetOfSet");
    check(b, "CFCharacterSetIsSupersetOfSet");
    return superset(a, b);
}
public bool has_plane(u64 s, u32 plane) {
    u32 a = plane << 16;
    u32 b = a + 0x10000;
    for (u64 k = 0; k < nranges(s); k++) {
        if (lo(s, k) < b && end(s, k) > a) return true;
    }
    return false;
}
public extern "C" bool quasar_CFCharacterSetHasMemberInPlane(u64 s, i64 plane) {
    check(s, "CFCharacterSetHasMemberInPlane");
    if (plane < 0 || plane > 16) base.fatal_in("CFCharacterSetHasMemberInPlane", "the plane is not 0-16");
    return has_plane(s, u32(plane));
}
public extern "C" u64 quasar_CFCharacterSetCreateMutable(u64 alloc) { return make(true); }
public extern "C" u64 quasar_CFCharacterSetCreateCopy(u64 alloc, u64 s) {
    check(s, "CFCharacterSetCreateCopy");
    return copy(s, false);
}
public extern "C" u64 quasar_CFCharacterSetCreateMutableCopy(u64 alloc, u64 s) {
    check(s, "CFCharacterSetCreateMutableCopy");
    return copy(s, true);
}
public extern "C" bool quasar_CFCharacterSetIsCharacterMember(u64 s, u64 c) {
    check(s, "CFCharacterSetIsCharacterMember");
    return contains(s, u32(c & 0xffff));
}
public extern "C" bool quasar_CFCharacterSetIsLongCharacterMember(u64 s, u64 c) {
    check(s, "CFCharacterSetIsLongCharacterMember");
    return contains(s, u32(c & 0xffffffff));
}
public u64 bitmap(u64 s) {
    u64 d = data.quasar_CFDataCreateMutable(0, 0);
    for (u32 plane = 0; plane <= 16; plane++) {
        if (plane > 0 && !has_plane(s, plane)) continue;
        u64 start = u64(data.length(d));
        if (plane > 0) {
            data.quasar_CFDataIncreaseLength(d, 1);
            base.store8(data.bytes(d) + start, u8(plane));
            start++;
        }
        data.quasar_CFDataIncreaseLength(d, 8192);
        u64 p = data.bytes(d) + start;
        u32 a = plane << 16;
        for (u64 k = 0; k < nranges(s); k++) {
            u32 x = lo(s, k) < a ? a : lo(s, k);
            u32 y = end(s, k) > a + 0x10000 ? a + 0x10000 : end(s, k);
            for (u32 c = x; c < y; c++) {
                u32 b = c - a;
                base.store8(p + u64(b >> 3), base.load8(p + u64(b >> 3)) | u8(1 << (b & 7)));
            }
        }
    }
    base.set_flags(d, base.flags(d) & ~base.MUTABLE);
    return d;
}
public extern "C" u64 quasar_CFCharacterSetCreateBitmapRepresentation(u64 alloc, u64 s) {
    check(s, "CFCharacterSetCreateBitmapRepresentation");
    return bitmap(s);
}
public extern "C" void quasar_CFCharacterSetAddCharactersInRange(u64 s, string.Range r) {
    check_mutable(s, "CFCharacterSetAddCharactersInRange");
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > i64(LIMIT)) base.fatal_in("CFCharacterSetAddCharactersInRange", "the range is outside U+0000-U+10FFFF");
    add_range(s, u32(r.loc), u32(r.loc + r.len));
}
public extern "C" void quasar_CFCharacterSetRemoveCharactersInRange(u64 s, string.Range r) {
    check_mutable(s, "CFCharacterSetRemoveCharactersInRange");
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > i64(LIMIT)) base.fatal_in("CFCharacterSetRemoveCharactersInRange", "the range is outside U+0000-U+10FFFF");
    remove_range(s, u32(r.loc), u32(r.loc + r.len));
}
public extern "C" void quasar_CFCharacterSetAddCharactersInString(u64 s, u64 str) {
    check_mutable(s, "CFCharacterSetAddCharactersInString");
    edit_string(s, str, true);
}
public extern "C" void quasar_CFCharacterSetRemoveCharactersInString(u64 s, u64 str) {
    check_mutable(s, "CFCharacterSetRemoveCharactersInString");
    edit_string(s, str, false);
}
public extern "C" void quasar_CFCharacterSetUnionWithCharacterSet(u64 s, u64 o) {
    check_mutable(s, "CFCharacterSetUnionWithCharacterSet");
    check(o, "CFCharacterSetUnionWithCharacterSet");
    union_with(s, o);
}
public extern "C" void quasar_CFCharacterSetIntersectWithCharacterSet(u64 s, u64 o) {
    check_mutable(s, "CFCharacterSetIntersectWithCharacterSet");
    check(o, "CFCharacterSetIntersectWithCharacterSet");
    intersect_with(s, o);
}
public extern "C" void quasar_CFCharacterSetInvert(u64 s) {
    check_mutable(s, "CFCharacterSetInvert");
    invert(s);
}

// ---- registered operations -----------------------------------------------------------------

public extern "C" void quasar_cf_charset_finalize(u64 s) { base.mem_free(ranges(s)); }
public extern "C" bool quasar_cf_charset_equal_op(u64 a, u64 b) {
    if (nranges(a) != nranges(b)) return false;
    for (u64 k = 0; k < nranges(a); k++) {
        if (lo(a, k) != lo(b, k) || end(a, k) != end(b, k)) return false;
    }
    return true;
}
public extern "C" u64 quasar_cf_charset_hash_op(u64 s) {
    u64 h = nranges(s);
    if (h > 0) h = h * 31 + u64(lo(s, 0));
    return h;
}
void hex_point(buf.Buf& b, u32 c) {
    buf.text(b, "U+");
    u32 digits = c > 0xffff ? (c > 0xfffff ? 6 : 5) : 4;
    u32 i = digits;
    while (i > 0) {
        i--;
        u32 d = (c >> (i * 4)) & 15;
        buf.byte(b, d < 10 ? u8(u32('0') + d) : u8(u32('A') + d - 10));
    }
}
// "<CFCharacterSet Items(U+0041-U+005A U+0061)>", at most 16 ranges and
// then "..." (Quasar's text; macOS's is not documented).
public extern "C" u64 quasar_cf_charset_describe_op(u64 s) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "<CFCharacterSet Items(");
    u64 n = nranges(s);
    for (u64 k = 0; k < n && k < 16; k++) {
        if (k > 0) buf.byte(&mut b, ' ');
        hex_point(&mut b, lo(s, k));
        if (end(s, k) - lo(s, k) > 1) {
            buf.byte(&mut b, '-');
            hex_point(&mut b, end(s, k) - 1);
        }
    }
    if (n > 16) buf.text(&mut b, " ...");
    buf.text(&mut b, ")>");
    u64 r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return r;
}

public void init() {
    base.register(TYPE, "CFCharacterSet", base.fn_addr(quasar_cf_charset_finalize), base.fn_addr(quasar_cf_charset_equal_op),
                  base.fn_addr(quasar_cf_charset_hash_op), base.fn_addr(quasar_cf_charset_describe_op));
}

// ---- exports ---------------------------------------------------------------------------------

// ---- searching strings --------------------------------------------------------------

// The first (or, backwards, last) character of s within [loc, loc+len)
// in set: its range (2 units for a surrogate pair), or loc -1. Anchored
// looks only at the first (last) character.
public string.Range find_in(u64 s, u64 set, i64 loc, i64 len, u64 opts) {
    bool back = (opts & string.COMPARE_BACKWARDS) != 0;
    bool anchored = (opts & string.COMPARE_ANCHORED) != 0;
    i64 end = loc + len;
    i64 i = back ? end - 1 : loc;
    while (i >= loc && i < end) {
        u32 c = u32(string.at(s, i));
        i64 start = i;
        i64 n = 1;
        if (!back && c >= 0xd800 && c < 0xdc00 && i + 1 < end) {
            u32 d = u32(string.at(s, i + 1));
            if (d >= 0xdc00 && d < 0xe000) { c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00); n = 2; }
        }
        if (back && c >= 0xdc00 && c < 0xe000 && i - 1 >= loc) {
            u32 h = u32(string.at(s, i - 1));
            if (h >= 0xd800 && h < 0xdc00) { c = 0x10000 + ((h - 0xd800) << 10) + (c - 0xdc00); n = 2; start = i - 1; }
        }
        if (contains(set, c)) return string.Range{.loc = start, .len = n};
        if (anchored) break;
        i = back ? start - 1 : i + n;
    }
    return string.Range{.loc = -1, .len = 0};
}

public extern "C" bool quasar_CFStringFindCharacterFromSet(u64 s, u64 set, string.Range r, u64 opts, u64 result) {
    string.check(s, "CFStringFindCharacterFromSet");
    check(set, "CFStringFindCharacterFromSet");
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > string.length(s)) base.fatal_in("CFStringFindCharacterFromSet", "the range is outside the string");
    string.Range f = find_in(s, set, r.loc, r.len, opts);
    if (f.loc < 0) return false;
    if (result != 0) {
        base.store64(result, u64(f.loc));
        base.store64(result + 8, u64(f.len));
    }
    return true;
}

public constexpr u32 COUNT = 22;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFCharacterSetGetTypeID";
        case 1: return "_CFCharacterSetGetPredefined";
        case 2: return "_CFCharacterSetCreateWithCharactersInRange";
        case 3: return "_CFCharacterSetCreateWithCharactersInString";
        case 4: return "_CFCharacterSetCreateWithBitmapRepresentation";
        case 5: return "_CFCharacterSetCreateInvertedSet";
        case 6: return "_CFCharacterSetIsSupersetOfSet";
        case 7: return "_CFCharacterSetHasMemberInPlane";
        case 8: return "_CFCharacterSetCreateMutable";
        case 9: return "_CFCharacterSetCreateCopy";
        case 10: return "_CFCharacterSetCreateMutableCopy";
        case 11: return "_CFCharacterSetIsCharacterMember";
        case 12: return "_CFCharacterSetIsLongCharacterMember";
        case 13: return "_CFCharacterSetCreateBitmapRepresentation";
        case 14: return "_CFCharacterSetAddCharactersInRange";
        case 15: return "_CFCharacterSetRemoveCharactersInRange";
        case 16: return "_CFCharacterSetAddCharactersInString";
        case 17: return "_CFCharacterSetRemoveCharactersInString";
        case 18: return "_CFCharacterSetUnionWithCharacterSet";
        case 19: return "_CFCharacterSetIntersectWithCharacterSet";
        case 20: return "_CFCharacterSetInvert";
        case 21: return "_CFStringFindCharacterFromSet";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFCharacterSetGetTypeID);
        case 1: return base.fn_addr(quasar_CFCharacterSetGetPredefined);
        case 2: return base.fn_addr(quasar_CFCharacterSetCreateWithCharactersInRange);
        case 3: return base.fn_addr(quasar_CFCharacterSetCreateWithCharactersInString);
        case 4: return base.fn_addr(quasar_CFCharacterSetCreateWithBitmapRepresentation);
        case 5: return base.fn_addr(quasar_CFCharacterSetCreateInvertedSet);
        case 6: return base.fn_addr(quasar_CFCharacterSetIsSupersetOfSet);
        case 7: return base.fn_addr(quasar_CFCharacterSetHasMemberInPlane);
        case 8: return base.fn_addr(quasar_CFCharacterSetCreateMutable);
        case 9: return base.fn_addr(quasar_CFCharacterSetCreateCopy);
        case 10: return base.fn_addr(quasar_CFCharacterSetCreateMutableCopy);
        case 11: return base.fn_addr(quasar_CFCharacterSetIsCharacterMember);
        case 12: return base.fn_addr(quasar_CFCharacterSetIsLongCharacterMember);
        case 13: return base.fn_addr(quasar_CFCharacterSetCreateBitmapRepresentation);
        case 14: return base.fn_addr(quasar_CFCharacterSetAddCharactersInRange);
        case 15: return base.fn_addr(quasar_CFCharacterSetRemoveCharactersInRange);
        case 16: return base.fn_addr(quasar_CFCharacterSetAddCharactersInString);
        case 17: return base.fn_addr(quasar_CFCharacterSetRemoveCharactersInString);
        case 18: return base.fn_addr(quasar_CFCharacterSetUnionWithCharacterSet);
        case 19: return base.fn_addr(quasar_CFCharacterSetIntersectWithCharacterSet);
        case 20: return base.fn_addr(quasar_CFCharacterSetInvert);
        case 21: return base.fn_addr(quasar_CFStringFindCharacterFromSet);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
