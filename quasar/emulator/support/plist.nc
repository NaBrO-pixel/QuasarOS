// emulator.support.plist: property lists (docs/FOUNDATION.md FD-7),
// written from the public descriptions of the three formats: XML (the
// plist DTD's elements: plist, dict, key, array, string, integer, real,
// true, false, date, data), binary ("bplist00": objects, an offset table
// and a 32-byte trailer) and the old OpenStep text format (also the
// format of .strings files). Pure NovaC: readers give a tree of values,
// which CoreFoundation (libraries/cf/plist.nc) and the loader turn into
// what they need; writers take such a tree, built with the add_ functions.
//
// The input is untrusted (bundles are downloaded): every read is bounds
// checked, nesting is limited to MAX_DEPTH, and a malformed document is an
// error with the byte offset where it was found, never a crash.
@mode(controlled) module emulator.support.plist;
import std.heap.{Heap};
import alloc.vec.{Vec};

extern "C" {
    f64 strtod(const u8* s, u64* end);
    c_int snprintf(u8* out, usize n, const u8* fmt, ...);
}

public constexpr u64 T_DICT = 1;
public constexpr u64 T_ARRAY = 2;
public constexpr u64 T_STRING = 3;
public constexpr u64 T_INTEGER = 4;
public constexpr u64 T_REAL = 5;
public constexpr u64 T_TRUE = 6;
public constexpr u64 T_FALSE = 7;
public constexpr u64 T_DATE = 8;
public constexpr u64 T_DATA = 9;
public constexpr u64 T_UID = 10;   // binary only (keyed archives); XML writes {CF$UID = n}

public constexpr u32 FORMAT_OPENSTEP = 1;
public constexpr u32 FORMAT_XML = 100;
public constexpr u32 FORMAT_BINARY = 200;

public constexpr u32 MAX_DEPTH = 256;

// The tree: node i is words [4i, 4i+4) of nodes: kind, then
// - string, data: offset and length of its bytes in pool (a string's are
//   UTF-8);
// - real: the f64's bits;
// - integer: the value (two's complement), and 1 when it was written
//   as an unsigned value above i64's range;
// - date: seconds since 2001-01-01 00:00:00 UTC, an f64's bits;
// - uid: the value;
// - array: offset and count of its elements in kids;
// - dict: offset and count of its pairs in kids (key node, value node).
// The root is the last node made.
public struct Doc {
    public Vec<u64, Heap> nodes;
    public Vec<u64, Heap> kids;
    public Vec<u8, Heap> pool;
    public u64 root;
    public bool ok;
    public usize error_at;
    public str<'static> error;
}

public Doc empty_doc() {
    return Doc{Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()), 0, false, 0, ""};
}

public u64 kind(const Doc& d, u64 n) { return *d->nodes.at(usize(4 * n)); }
public u64 word(const Doc& d, u64 n, u64 k) { return *d->nodes.at(usize(4 * n + k)); }
public u64 count(const Doc& d, u64 n) { return word(d, n, 2); }
// Element i of array n.
public u64 element(const Doc& d, u64 n, u64 i) { return *d->kids.at(usize(word(d, n, 1) + i)); }
// Key and value of pair i of dict n.
public u64 key_at(const Doc& d, u64 n, u64 i) { return *d->kids.at(usize(word(d, n, 1) + 2 * i)); }
public u64 value_at(const Doc& d, u64 n, u64 i) { return *d->kids.at(usize(word(d, n, 1) + 2 * i + 1)); }
// The bytes of a string or data node.
public slice<const u8> bytes(const Doc& d, u64 n) {
    usize a = usize(word(d, n, 1));
    usize len = usize(word(d, n, 2));
    if (len == 0) return d->pool.as_slice().sub(0, 0);
    return d->pool.as_slice().sub(a, a + len);
}
public i64 integer(const Doc& d, u64 n) { return as_i64(word(d, n, 1)); }
public bool unsigned_big(const Doc& d, u64 n) { return word(d, n, 2) == 1; }
public f64 date(const Doc& d, u64 n) { return bitcast::<f64>(word(d, n, 1)); }
public f64 real(const Doc& d, u64 n) { return bitcast::<f64>(word(d, n, 1)); }
public u64 uid(const Doc& d, u64 n) { return word(d, n, 1); }

i64 as_i64(u64 v) { return v < 0x8000000000000000 ? i64(v) : -i64(~v) - 1; }
u64 as_u64(i64 v) { return v >= 0 ? u64(v) : ~u64(-(v + 1)); }
u8 lower(u8 c) { return c >= u8('A') && c <= u8('Z') ? c + 32 : c; }

// ---- the reader ---------------------------------------------------------------------------------

struct In {
    slice<const u8> t;
    usize i;
    bool bad;
    usize bad_at;
    str<'static> why;
}

void fail(In& s, str<'static> why) {
    if (s->bad) return;
    s->bad = true;
    s->bad_at = s->i;
    s->why = why;
}
bool more(const In& s) { return s->i < s->t.len; }
u8 peek(const In& s, usize k) { return s->i + k < s->t.len ? s->t[s->i + k] : 0; }
bool space(u8 c) { return c == u8(' ') || c == u8('\t') || c == u8('\n') || c == u8('\r'); }
bool at_text(const In& s, str lit) {
    if (s->i + lit.len > s->t.len) return false;
    for (usize k = 0; k < lit.len; k++) {
        if (s->t[s->i + k] != lit[k]) return false;
    }
    return true;
}
// Skips white space, comments, processing instructions and the DOCTYPE.
void skip_misc(In& s) {
    while (!s->bad && more(s)) {
        if (space(peek(s, 0))) {
            s->i++;
        } else if (at_text(s, "<!--")) {
            s->i = s->i + 4;
            while (more(s) && !at_text(s, "-->")) s->i++;
            if (!more(s)) { fail(s, "unterminated comment"); return; }
            s->i = s->i + 3;
        } else if (at_text(s, "<?")) {
            while (more(s) && !at_text(s, "?>")) s->i++;
            if (!more(s)) { fail(s, "unterminated processing instruction"); return; }
            s->i = s->i + 2;
        } else if (at_text(s, "<!DOCTYPE")) {
            // No internal subset is accepted: "[" would declare entities.
            while (more(s) && peek(s, 0) != u8('>')) {
                if (peek(s, 0) == u8('[')) { fail(s, "a DOCTYPE with an internal subset"); return; }
                s->i++;
            }
            if (!more(s)) { fail(s, "unterminated DOCTYPE"); return; }
            s->i++;
        } else {
            return;
        }
    }
}

// A tag: "<name attrs>", "<name/>" or "</name>". name gets [a, b).
struct Tag {
    usize a;
    usize b;
    bool close;
    bool empty;
}
Tag read_tag(In& s) {
    Tag g = Tag{.a = 0, .b = 0, .close = false, .empty = false};
    if (peek(s, 0) != u8('<')) { fail(s, "expected a tag"); return g; }
    s->i++;
    if (peek(s, 0) == u8('/')) {
        g.close = true;
        s->i++;
    }
    g.a = s->i;
    while (more(s) && !space(peek(s, 0)) && peek(s, 0) != u8('>') && peek(s, 0) != u8('/')) s->i++;
    g.b = s->i;
    if (g.b == g.a) { fail(s, "a tag without a name"); return g; }
    // Attributes are skipped (plist's version="1.0"), quotes honoured.
    while (more(s) && peek(s, 0) != u8('>')) {
        u8 c = peek(s, 0);
        if (c == u8('"') || c == u8('\'')) {
            s->i++;
            while (more(s) && peek(s, 0) != c) s->i++;
            if (!more(s)) break;
            s->i++;
            continue;
        }
        if (c == u8('/') && peek(s, 1) == u8('>')) {
            if (g.close) { fail(s, "a closing tag ends with \"/>\""); return g; }
            g.empty = true;
            s->i++;
            continue;
        }
        if (c == u8('<')) { fail(s, "\"<\" inside a tag"); return g; }
        s->i++;
    }
    if (!more(s)) { fail(s, "unterminated tag"); return g; }
    s->i++;
    return g;
}
bool named(const In& s, const Tag& g, str n) {
    if (g->b - g->a != n.len) return false;
    for (usize k = 0; k < n.len; k++) {
        if (s->t[g->a + k] != n[k]) return false;
    }
    return true;
}

u64 add(Doc& d, u64 k, u64 x, u64 y) {
    u64 n = u64(d->nodes.len() / 4);
    d->nodes.push(k);
    d->nodes.push(x);
    d->nodes.push(y);
    d->nodes.push(0);
    return n;
}

// Appends scalar c as UTF-8 to the pool.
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

// The character data up to "</": entities and CDATA sections decoded into
// the pool. Returns the pool offset; the length is pool.len() - offset.
// Markup other than CDATA inside text is an error.
usize read_text(In& s, Doc& d) {
    usize start = d->pool.len();
    while (!s->bad && more(s)) {
        u8 c = peek(s, 0);
        if (c == u8('<')) {
            if (at_text(s, "<![CDATA[")) {
                s->i = s->i + 9;
                while (more(s) && !at_text(s, "]]>")) {
                    d->pool.push(peek(s, 0));
                    s->i++;
                }
                if (!more(s)) { fail(s, "unterminated CDATA section"); return start; }
                s->i = s->i + 3;
                continue;
            }
            if (at_text(s, "<!--")) {
                skip_misc(s);
                continue;
            }
            return start;
        }
        if (c == u8('&')) {
            entity(s, d);
            continue;
        }
        d->pool.push(c);
        s->i++;
    }
    if (!more(s)) fail(s, "the document ends inside a value");
    return start;
}
void entity(In& s, Doc& d) {
    usize semi = s->i + 1;
    while (semi < s->t.len && semi < s->i + 12 && s->t[semi] != u8(';')) semi++;
    if (semi >= s->t.len || s->t[semi] != u8(';')) { fail(s, "an \"&\" that starts no entity"); return; }
    usize a = s->i + 1;
    usize n = semi - a;
    s->i = semi + 1;
    if (n >= 2 && s->t[a] == u8('#')) {
        u32 v = 0;
        bool hex = s->t[a + 1] == u8('x');
        usize k = hex ? a + 2 : a + 1;
        if (k == semi) { s->i = a - 1; fail(s, "an empty character reference"); return; }
        while (k < semi) {
            u8 c = s->t[k];
            u32 dgt = 0;
            if (c >= u8('0') && c <= u8('9')) {
                dgt = u32(c - u8('0'));
            } else if (hex && lower(c) >= u8('a') && lower(c) <= u8('f')) {
                dgt = u32(lower(c) - u8('a')) + 10;
            } else {
                s->i = a - 1;
                fail(s, "a malformed character reference");
                return;
            }
            v = v * (hex ? 16 : 10) + dgt;
            if (v > 0x10ffff) { s->i = a - 1; fail(s, "a character reference beyond U+10FFFF"); return; }
            k++;
        }
        if (v == 0 || (v >= 0xd800 && v < 0xe000)) { s->i = a - 1; fail(s, "a character reference to NUL or a surrogate"); return; }
        put_utf8(d, v);
        return;
    }
    if (n == 2 && s->t[a] == u8('l') && s->t[a + 1] == u8('t')) { d->pool.push(u8('<')); return; }
    if (n == 2 && s->t[a] == u8('g') && s->t[a + 1] == u8('t')) { d->pool.push(u8('>')); return; }
    if (n == 3 && s->t[a] == u8('a') && s->t[a + 1] == u8('m') && s->t[a + 2] == u8('p')) { d->pool.push(u8('&')); return; }
    if (n == 4 && s->t[a] == u8('q') && s->t[a + 1] == u8('u') && s->t[a + 2] == u8('o') && s->t[a + 3] == u8('t')) {
        d->pool.push(u8('"'));
        return;
    }
    if (n == 4 && s->t[a] == u8('a') && s->t[a + 1] == u8('p') && s->t[a + 2] == u8('o') && s->t[a + 3] == u8('s')) {
        d->pool.push(u8('\''));
        return;
    }
    s->i = a - 1;
    fail(s, "an unknown entity");
}

// Expects "</name>" for the element opened by g.
void close_tag(In& s, const Tag& open) {
    if (s->bad) return;
    usize at = s->i;
    Tag g = read_tag(s);
    if (s->bad) return;
    if (!g.close || g.b - g.a != open->b - open->a) {
        s->i = at;
        fail(s, "an element is not closed by its own end tag");
        return;
    }
    for (usize k = 0; k < g.b - g.a; k++) {
        if (s->t[g.a + k] != s->t[open->a + k]) {
            s->i = at;
            fail(s, "an element is not closed by its own end tag");
            return;
        }
    }
}

// Character data that must be only white space (between elements).
void skip_space_only(In& s) {
    while (!s->bad && more(s)) {
        if (space(peek(s, 0))) {
            s->i++;
        } else if (at_text(s, "<!--")) {
            skip_misc(s);
        } else {
            if (peek(s, 0) != u8('<')) fail(s, "text between elements");
            return;
        }
    }
}

// The text of a simple element (integer, real, date, data) with spaces
// trimmed, decoded into the pool: [a, b).
struct Span {
    usize a;
    usize b;
}
Span simple_text(In& s, Doc& d, const Tag& g) {
    if (g->empty) return Span{.a = d->pool.len(), .b = d->pool.len()};
    usize a = read_text(s, d);
    usize b = d->pool.len();
    close_tag(s, g);
    while (a < b && space(*d->pool.at(a))) a++;
    while (b > a && space(*d->pool.at(b - 1))) b--;
    return Span{.a = a, .b = b};
}

u64 parse_integer(In& s, Doc& d, Span sp, usize at) {
    usize i = sp.a;
    bool neg = false;
    if (i < sp.b && (*d->pool.at(i) == u8('-') || *d->pool.at(i) == u8('+'))) {
        neg = *d->pool.at(i) == u8('-');
        i++;
    }
    u64 base = 10;
    if (i + 1 < sp.b && *d->pool.at(i) == u8('0') && lower(*d->pool.at(i + 1)) == u8('x')) {
        base = 16;
        i = i + 2;
    }
    if (i >= sp.b) { s->i = at; fail(s, "an empty or malformed <integer>"); return 0; }
    u64 v = 0;
    while (i < sp.b) {
        u8 c = lower(*d->pool.at(i));
        u64 dg = 0;
        if (c >= u8('0') && c <= u8('9')) {
            dg = u64(c - u8('0'));
        } else if (base == 16 && c >= u8('a') && c <= u8('f')) {
            dg = u64(c - u8('a')) + 10;
        } else {
            s->i = at;
            fail(s, "a malformed <integer>");
            return 0;
        }
        if (v > (0xffffffffffffffff - dg) / base) { s->i = at; fail(s, "an <integer> beyond 64 bits"); return 0; }
        v = v * base + dg;
        i++;
    }
    if (neg) {
        if (v > 0x8000000000000000) { s->i = at; fail(s, "an <integer> below the 64-bit range"); return 0; }
        return add(d, T_INTEGER, v == 0x8000000000000000 ? v : as_u64(-i64(v)), 0);
    }
    return add(d, T_INTEGER, v, v >= 0x8000000000000000 ? 1 : 0);
}

bool real_ok(const Doc& d, Span sp) {
    usize n = sp.b - sp.a;
    if (n == 0 || n >= 64) return false;
    // Special values as CF writes them; else digits, sign, '.', exponent.
    u8[4] w = {0, 0, 0, 0};
    for (usize k = 0; k < n && k < 4; k++) w[k] = lower(*d->pool.at(sp.a + k));
    if (n == 3 && w[0] == u8('n') && w[1] == u8('a') && w[2] == u8('n')) return true;
    usize i = sp.a;
    if (*d->pool.at(i) == u8('+') || *d->pool.at(i) == u8('-')) i++;
    if (sp.b - i == 3 && lower(*d->pool.at(i)) == u8('i') && lower(*d->pool.at(i + 1)) == u8('n') && lower(*d->pool.at(i + 2)) == u8('f')) {
        return true;
    }
    bool digits = false;
    bool dot = false;
    while (i < sp.b && ((*d->pool.at(i) >= u8('0') && *d->pool.at(i) <= u8('9')) || (*d->pool.at(i) == u8('.') && !dot))) {
        if (*d->pool.at(i) == u8('.')) dot = true; else digits = true;
        i++;
    }
    if (!digits) return false;
    if (i < sp.b && lower(*d->pool.at(i)) == u8('e')) {
        i++;
        if (i < sp.b && (*d->pool.at(i) == u8('+') || *d->pool.at(i) == u8('-'))) i++;
        bool ed = false;
        while (i < sp.b && *d->pool.at(i) >= u8('0') && *d->pool.at(i) <= u8('9')) {
            ed = true;
            i++;
        }
        if (!ed) return false;
    }
    return i == sp.b;
}

// "YYYY-MM-DDTHH:MM:SSZ" (the only form the DTD gives).
i64 days_from_civil(i64 y0, i64 m, i64 dd) {
    i64 y = m <= 2 ? y0 - 1 : y0;
    i64 era = (y >= 0 ? y : y - 399) / 400;
    i64 yoe = y - era * 400;
    i64 mp = m > 2 ? m - 3 : m + 9;
    i64 doy = (153 * mp + 2) / 5 + dd - 1;
    i64 doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}
i64 digits_at(const Doc& d, usize a, usize n) {
    i64 v = 0;
    for (usize k = 0; k < n; k++) {
        u8 c = *d->pool.at(a + k);
        if (c < u8('0') || c > u8('9')) return -1;
        v = v * 10 + i64(c - u8('0'));
    }
    return v;
}
u64 parse_date(In& s, Doc& d, Span sp, usize at) {
    if (sp.b - sp.a != 20) { s->i = at; fail(s, "a <date> not in the form YYYY-MM-DDTHH:MM:SSZ"); return 0; }
    usize a = sp.a;
    bool shape = *d->pool.at(a + 4) == u8('-') && *d->pool.at(a + 7) == u8('-') && *d->pool.at(a + 10) == u8('T') &&
                 *d->pool.at(a + 13) == u8(':') && *d->pool.at(a + 16) == u8(':') && *d->pool.at(a + 19) == u8('Z');
    i64 y = digits_at(d, a, 4);
    i64 mo = digits_at(d, a + 5, 2);
    i64 dd = digits_at(d, a + 8, 2);
    i64 h = digits_at(d, a + 11, 2);
    i64 mi = digits_at(d, a + 14, 2);
    i64 se = digits_at(d, a + 17, 2);
    if (!shape || y < 0 || mo < 1 || mo > 12 || dd < 1 || h < 0 || h > 23 || mi < 0 || mi > 59 || se < 0 || se > 60) {
        s->i = at;
        fail(s, "a <date> not in the form YYYY-MM-DDTHH:MM:SSZ");
        return 0;
    }
    i64 dim = 31;
    if (mo == 4 || mo == 6 || mo == 9 || mo == 11) dim = 30;
    if (mo == 2) dim = (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28;
    if (dd > dim) { s->i = at; fail(s, "a <date> with a day the month does not have"); return 0; }
    i64 t = (days_from_civil(y, mo, dd) - 11323) * 86400 + h * 3600 + mi * 60 + se;
    return add(d, T_DATE, bitcast::<u64>(f64(t)), 0);
}

i32 b64(u8 c) {
    if (c >= u8('A') && c <= u8('Z')) return i32(c - u8('A'));
    if (c >= u8('a') && c <= u8('z')) return i32(c - u8('a')) + 26;
    if (c >= u8('0') && c <= u8('9')) return i32(c - u8('0')) + 52;
    if (c == u8('+')) return 62;
    if (c == u8('/')) return 63;
    return -1;
}
// Base64 with white space anywhere and "=" padding; decoded in place at
// the end of the pool.
u64 parse_data(In& s, Doc& d, Span sp, usize at) {
    usize out = d->pool.len();
    u32 acc = 0;
    u32 bits = 0;
    u32 pad = 0;
    for (usize k = sp.a; k < sp.b; k++) {
        u8 c = *d->pool.at(k);
        if (space(c)) continue;
        if (c == u8('=')) {
            pad++;
            continue;
        }
        i32 v = b64(c);
        if (v < 0 || pad > 0) { s->i = at; fail(s, "<data> that is not base64"); return 0; }
        acc = (acc << 6) | u32(v);
        bits = bits + 6;
        if (bits >= 8) {
            bits = bits - 8;
            d->pool.push(u8((acc >> bits) & 0xff));
        }
    }
    if (pad > 2 || bits >= 6) { s->i = at; fail(s, "<data> that is not base64"); return 0; }
    u64 len = u64(d->pool.len() - out);
    return add(d, T_DATA, u64(out), len);
}

// Whether the pool from a on is UTF-8 (no overlong forms, surrogates or
// values above U+10FFFF). The binary writer relies on it.
public bool utf8_ok(const Doc& d, usize a) {
    usize n = d->pool.len();
    usize i = a;
    while (i < n) {
        u8 c = *d->pool.at(i);
        if (c < 0x80) {
            i++;
            continue;
        }
        usize k = 0;
        u32 v = 0;
        u32 least = 0;
        if (c >= 0xc2 && c <= 0xdf) {
            k = 1;
            v = u32(c & 0x1f);
            least = 0x80;
        } else if (c >= 0xe0 && c <= 0xef) {
            k = 2;
            v = u32(c & 0x0f);
            least = 0x800;
        } else if (c >= 0xf0 && c <= 0xf4) {
            k = 3;
            v = u32(c & 0x07);
            least = 0x10000;
        } else {
            return false;
        }
        if (i + k >= n) return false;
        for (usize j = 1; j <= k; j++) {
            u8 b = *d->pool.at(i + j);
            if ((b & 0xc0) != 0x80) return false;
            v = (v << 6) | u32(b & 0x3f);
        }
        if (v < least || v > 0x10ffff || (v >= 0xd800 && v < 0xe000)) return false;
        i = i + k + 1;
    }
    return true;
}

// One value; the opening tag has been read into g.
u64 value(In& s, Doc& d, const Tag& g, u32 depth) {
    usize at = g->a - 1;
    if (depth > MAX_DEPTH) { s->i = at; fail(s, "nesting deeper than 256"); return 0; }
    if (g->close) { s->i = at; fail(s, "an end tag where a value was expected"); return 0; }
    if (named(s, g, "string")) {
        usize a = d->pool.len();
        if (!g->empty) {
            a = read_text(s, d);
            close_tag(s, g);
        }
        if (!s->bad && !utf8_ok(d, a)) { s->i = at; fail(s, "a string that is not UTF-8"); return 0; }
        u64 len = u64(d->pool.len() - a);
        return add(d, T_STRING, u64(a), len);
    }
    if (named(s, g, "integer")) {
        Span sp = simple_text(s, d, g);
        return parse_integer(s, d, sp, at);
    }
    if (named(s, g, "real")) {
        Span sp = simple_text(s, d, g);
        if (!real_ok(d, sp)) { s->i = at; fail(s, "a malformed <real>"); return 0; }
        // strtod reads "nan", "inf" and "-inf" too.
        u8[64] z = {};
        for (usize k = 0; k < sp.b - sp.a; k++) z[k] = *d->pool.at(sp.a + k);
        f64 v = 0.0;
        unsafe { v = strtod(&z[0], null); }
        return add(d, T_REAL, bitcast::<u64>(v), 0);
    }
    if (named(s, g, "true") || named(s, g, "false")) {
        if (!g->empty) {
            skip_space_only(s);
            close_tag(s, g);
        }
        return add(d, named(s, g, "true") ? T_TRUE : T_FALSE, 0, 0);
    }
    if (named(s, g, "date")) {
        Span sp = simple_text(s, d, g);
        return parse_date(s, d, sp, at);
    }
    if (named(s, g, "data")) {
        Span sp = simple_text(s, d, g);
        return parse_data(s, d, sp, at);
    }
    if (named(s, g, "array") || named(s, g, "dict")) {
        bool dict = named(s, g, "dict");
        Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
        if (!g->empty) {
            while (!s->bad) {
                skip_space_only(s);
                if (s->bad) break;
                usize here = s->i;
                Tag e = read_tag(s);
                if (s->bad) break;
                if (e.close) {
                    s->i = here;
                    close_tag(s, g);
                    break;
                }
                if (dict) {
                    if (!named(s, &e, "key")) { s->i = here; fail(s, "a <dict> entry without a <key>"); break; }
                    usize ka = d->pool.len();
                    if (!e.empty) {
                        ka = read_text(s, d);
                        close_tag(s, &e);
                    }
                    if (!s->bad && !utf8_ok(d, ka)) { s->i = here; fail(s, "a string that is not UTF-8"); break; }
                    u64 klen = u64(d->pool.len() - ka);
                    items.push(add(d, T_STRING, u64(ka), klen));
                    skip_space_only(s);
                    if (s->bad) break;
                    usize vat = s->i;
                    Tag v = read_tag(s);
                    if (s->bad) break;
                    if (v.close || named(s, &v, "key")) { s->i = vat; fail(s, "a <key> without a value"); break; }
                    items.push(value(s, d, &v, depth + 1));
                } else {
                    if (named(s, &e, "key")) { s->i = here; fail(s, "a <key> outside a <dict>"); break; }
                    items.push(value(s, d, &e, depth + 1));
                }
            }
        }
        if (s->bad) return 0;
        usize first = d->kids.len();
        for (usize k = 0; k < items.len(); k++) d->kids.push(*items.at(k));
        return add(d, dict ? T_DICT : T_ARRAY, u64(first), u64(dict ? items.len() / 2 : items.len()));
    }
    s->i = at;
    fail(s, "an element that is not a property list value");
    return 0;
}

// Reads an XML property list. On failure, ok is false and error and
// error_at say what and where.
public Doc read_xml(slice<const u8> t) {
    Doc d = empty_doc();
    In s = In{.t = t, .i = 0, .bad = false, .bad_at = 0, .why = ""};
    if (t.len >= 3 && t[0] == 0xef && t[1] == 0xbb && t[2] == 0xbf) s.i = 3;
    skip_misc(&mut s);
    if (!s.bad && !at_text(&s, "<plist")) fail(&mut s, "not an XML property list (no <plist> element)");
    Tag top = Tag{.a = 0, .b = 0, .close = false, .empty = false};
    if (!s.bad) top = read_tag(&mut s);
    if (!s.bad && (!named(&s, &top, "plist") || top.empty)) fail(&mut s, "an empty <plist>");
    if (!s.bad) skip_space_only(&mut s);
    usize vat = s.i;
    Tag v = Tag{.a = 0, .b = 0, .close = false, .empty = false};
    if (!s.bad) v = read_tag(&mut s);
    if (!s.bad && v.close) {
        s.i = vat;
        fail(&mut s, "an empty <plist>");
    }
    u64 root = 0;
    if (!s.bad) root = value(&mut s, &mut d, &v, 1);
    if (!s.bad) skip_space_only(&mut s);
    if (!s.bad) close_tag(&mut s, &top);
    if (!s.bad) skip_misc(&mut s);
    if (!s.bad && more(&s)) fail(&mut s, "content after </plist>");
    d.root = root;
    d.ok = !s.bad;
    d.error_at = s.bad_at;
    // The messages are string literals; the copy only tells the checker
    // that d does not borrow from t.
    unsafe { d.error = slice_from_raw(s.why.as_ptr(), s.why.len); }
    return d;
}

// ---- building ------------------------------------------------------------------------------------

u64 put_bytes(Doc& d, slice<const u8> b) {
    usize a = d->pool.len();
    for (usize k = 0; k < b.len; k++) d->pool.push(b[k]);
    return u64(a);
}
// A string node for UTF-8 bytes b.
public u64 add_string(Doc& d, slice<const u8> b) {
    u64 a = put_bytes(d, b);
    return add(d, T_STRING, a, u64(b.len));
}
public u64 add_data(Doc& d, slice<const u8> b) {
    u64 a = put_bytes(d, b);
    return add(d, T_DATA, a, u64(b.len));
}
public u64 add_integer(Doc& d, i64 v) { return add(d, T_INTEGER, as_u64(v), 0); }
public u64 add_unsigned(Doc& d, u64 v) { return add(d, T_INTEGER, v, v >= 0x8000000000000000 ? 1 : 0); }
public u64 add_real(Doc& d, f64 v) { return add(d, T_REAL, bitcast::<u64>(v), 0); }
public u64 add_bool(Doc& d, bool v) { return add(d, v ? T_TRUE : T_FALSE, 0, 0); }
public u64 add_date(Doc& d, f64 t) { return add(d, T_DATE, bitcast::<u64>(t), 0); }
public u64 add_uid(Doc& d, u64 v) { return add(d, T_UID, v, 0); }
public u64 add_array(Doc& d, slice<const u64> items) {
    usize first = d->kids.len();
    for (usize k = 0; k < items.len; k++) d->kids.push(items[k]);
    return add(d, T_ARRAY, u64(first), u64(items.len));
}
// pairs: key node, value node, key node, ... (keys are string nodes).
public u64 add_dict(Doc& d, slice<const u64> pairs) {
    usize first = d->kids.len();
    for (usize k = 0; k < pairs.len; k++) d->kids.push(pairs[k]);
    return add(d, T_DICT, u64(first), u64(pairs.len / 2));
}

// ---- reading binary property lists ---------------------------------------------------------------

struct Bin {
    slice<const u8> t;
    usize offsets;     // the offset table
    usize off_size;
    usize ref_size;
    u64 count;
    bool bad;
    usize bad_at;
    str<'static> why;
}
void bfail(Bin& b, usize at, str<'static> why) {
    if (b->bad) return;
    b->bad = true;
    b->bad_at = at;
    b->why = why;
}
// The n-byte big-endian number at p (n <= 8; the caller checks bounds).
u64 be(slice<const u8> t, usize p, usize n) {
    u64 v = 0;
    for (usize k = 0; k < n; k++) v = (v << 8) | u64(t[p + k]);
    return v;
}
// The offset of object i, checked to lie between the header and the table.
usize offset_of(Bin& b, u64 i) {
    u64 o = be(b->t, b->offsets + usize(i) * b->off_size, b->off_size);
    if (o < 8 || o >= u64(b->offsets)) {
        usize at = b->offsets + usize(i) * b->off_size;
        bfail(b, at, "an object offset outside the objects");
        return 0;
    }
    return usize(o);
}
// The count in marker byte m at p: the low nibble, or (0xF) the integer
// object after it. *next gets the position after the count.
u64 count_at(Bin& b, usize p, usize& next) {
    u8 m = b->t[p];
    *next = p + 1;
    if ((m & 0x0f) != 0x0f) return u64(m & 0x0f);
    if (p + 1 >= b->offsets) { bfail(b, p, "a count past the objects"); return 0; }
    u8 im = b->t[p + 1];
    if ((im & 0xf0) != 0x10 || (im & 0x0f) > 3) { bfail(b, p + 1, "a count that is not an integer"); return 0; }
    usize n = usize(1) << usize(im & 0x0f);
    if (p + 2 + n > b->offsets) { bfail(b, p + 1, "a count past the objects"); return 0; }
    *next = p + 2 + n;
    return be(b->t, p + 2, n);
}
// Bytes [p, p + n) must lie in the object area.
bool fits(Bin& b, usize p, u64 n) {
    if (n > u64(b->offsets) || u64(p) + n > u64(b->offsets)) {
        bfail(b, p, "an object runs past the objects");
        return false;
    }
    return true;
}

// Object i as a node; memo holds each object's node (shared objects are
// read once), state marks objects being read (a reference back to one is
// a cycle).
u64 bobject(Bin& b, Doc& d, u64 i, u32 depth, Vec<u64, Heap>& memo, Vec<u8, Heap>& state) {
    if (b->bad) return 0;
    if (i >= b->count) { bfail(b, 0, "a reference to an object that does not exist"); return 0; }
    if (*state->at(usize(i)) == 2) return *memo->at(usize(i));
    if (*state->at(usize(i)) == 1) {
        usize at = offset_of(b, i);
        bfail(b, at, "an object that contains itself");
        return 0;
    }
    usize p = offset_of(b, i);
    if (b->bad) return 0;
    if (depth > MAX_DEPTH) { bfail(b, p, "nesting deeper than 256"); return 0; }
    *state->at_mut(usize(i)) = 1;
    u8 m = b->t[p];
    u8 hi = m >> 4;
    u64 n = 0;
    if (m == 0x08 || m == 0x09) {
        n = add(d, m == 0x09 ? T_TRUE : T_FALSE, 0, 0);
    } else if (hi == 0x1) {
        usize len = usize(1) << usize(m & 0x0f);
        if ((m & 0x0f) > 4) { bfail(b, p, "an integer wider than 128 bits"); return 0; }
        if (!fits(b, p + 1, u64(len))) return 0;
        if (len <= 4) {
            n = add(d, T_INTEGER, be(b->t, p + 1, len), 0);
        } else if (len == 8) {
            n = add(d, T_INTEGER, be(b->t, p + 1, 8), 0);
        } else {
            u64 high = be(b->t, p + 1, 8);
            u64 low = be(b->t, p + 9, 8);
            if (high == 0) {
                n = add(d, T_INTEGER, low, low >= 0x8000000000000000 ? 1 : 0);
            } else if (high == 0xffffffffffffffff && low >= 0x8000000000000000) {
                n = add(d, T_INTEGER, low, 0);
            } else {
                bfail(b, p, "an integer beyond 64 bits");
                return 0;
            }
        }
    } else if (hi == 0x2) {
        if (m == 0x22) {
            if (!fits(b, p + 1, 4)) return 0;
            f32 f = bitcast::<f32>(u32(be(b->t, p + 1, 4)));
            n = add(d, T_REAL, bitcast::<u64>(f64(f)), 0);
        } else if (m == 0x23) {
            if (!fits(b, p + 1, 8)) return 0;
            n = add(d, T_REAL, be(b->t, p + 1, 8), 0);
        } else {
            bfail(b, p, "a real that is not 4 or 8 bytes");
            return 0;
        }
    } else if (m == 0x33) {
        if (!fits(b, p + 1, 8)) return 0;
        n = add(d, T_DATE, be(b->t, p + 1, 8), 0);
    } else if (hi == 0x4 || hi == 0x5) {
        usize at = 0;
        u64 len = count_at(b, p, &mut at);
        if (b->bad || !fits(b, at, len)) return 0;
        usize a = d->pool.len();
        for (u64 k = 0; k < len; k++) {
            u8 c = b->t[at + usize(k)];
            if (hi == 0x5 && c >= 0x80) { bfail(b, at + usize(k), "an ASCII string with a byte above 0x7F"); return 0; }
            d->pool.push(c);
        }
        n = add(d, hi == 0x4 ? T_DATA : T_STRING, u64(a), len);
    } else if (hi == 0x6) {
        usize at = 0;
        u64 units = count_at(b, p, &mut at);
        if (b->bad) return 0;
        if (units > u64(b->offsets) || !fits(b, at, 2 * units)) return 0;
        usize a = d->pool.len();
        u64 k = 0;
        while (k < units) {
            u32 c = u32(be(b->t, at + usize(2 * k), 2));
            k++;
            if (c >= 0xd800 && c < 0xdc00 && k < units) {
                u32 c2 = u32(be(b->t, at + usize(2 * k), 2));
                if (c2 >= 0xdc00 && c2 < 0xe000) {
                    c = 0x10000 + ((c - 0xd800) << 10) + (c2 - 0xdc00);
                    k++;
                }
            }
            if (c >= 0xd800 && c < 0xe000) { bfail(b, at + usize(2 * (k - 1)), "a string with an unpaired surrogate"); return 0; }
            put_utf8(d, c);
        }
        u64 len = u64(d->pool.len() - a);
        n = add(d, T_STRING, u64(a), len);
    } else if (hi == 0x8) {
        usize len = usize(m & 0x0f) + 1;
        if (len > 8) { bfail(b, p, "a UID wider than 64 bits"); return 0; }
        if (!fits(b, p + 1, u64(len))) return 0;
        n = add(d, T_UID, be(b->t, p + 1, len), 0);
    } else if (hi == 0xa || hi == 0xd) {
        usize at = 0;
        u64 c = count_at(b, p, &mut at);
        u64 refs = hi == 0xd ? 2 * c : c;
        if (b->bad) return 0;
        u64 rs = u64(b->ref_size);
        if (c > u64(b->offsets) || !fits(b, at, refs * rs)) return 0;
        Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
        for (u64 k = 0; k < c && !b->bad; k++) {
            if (hi == 0xd) {
                u64 kr = be(b->t, at + usize(k) * b->ref_size, b->ref_size);
                u64 vr = be(b->t, at + usize(c + k) * b->ref_size, b->ref_size);
                u64 kn = bobject(b, d, kr, depth + 1, memo, state);
                if (b->bad) break;
                if (kind(d, kn) != T_STRING) { bfail(b, p, "a dictionary key that is not a string"); break; }
                u64 vn = bobject(b, d, vr, depth + 1, memo, state);
                items.push(kn);
                items.push(vn);
            } else {
                u64 r = be(b->t, at + usize(k) * b->ref_size, b->ref_size);
                items.push(bobject(b, d, r, depth + 1, memo, state));
            }
        }
        if (b->bad) return 0;
        usize first = d->kids.len();
        for (usize k = 0; k < items.len(); k++) d->kids.push(*items.at(k));
        n = add(d, hi == 0xd ? T_DICT : T_ARRAY, u64(first), c);
    } else if (m == 0x00) {
        bfail(b, p, "null, which property lists do not have");
        return 0;
    } else {
        bfail(b, p, "an unknown object type");
        return 0;
    }
    *state->at_mut(usize(i)) = 2;
    *memo->at_mut(usize(i)) = n;
    return n;
}

// Reads a binary property list ("bplist00").
public Doc read_binary(slice<const u8> t) {
    Doc d = empty_doc();
    Bin b = Bin{.t = t, .offsets = 0, .off_size = 0, .ref_size = 0, .count = 0, .bad = false, .bad_at = 0, .why = ""};
    bool head = t.len >= 8 && t[0] == u8('b') && t[1] == u8('p') && t[2] == u8('l') && t[3] == u8('i') && t[4] == u8('s') &&
                t[5] == u8('t') && t[6] == u8('0') && t[7] == u8('0');
    if (!head) {
        bfail(&mut b, 0, "not a binary property list (no bplist00)");
    } else if (t.len < 8 + 1 + 32) {
        bfail(&mut b, t.len, "too short for a binary property list");
    } else {
        usize tr = t.len - 32;
        b.off_size = usize(t[tr + 6]);
        b.ref_size = usize(t[tr + 7]);
        b.count = be(t, tr + 8, 8);
        u64 top = be(t, tr + 16, 8);
        u64 table = be(t, tr + 24, 8);
        if (b.off_size < 1 || b.off_size > 8 || b.ref_size < 1 || b.ref_size > 8) {
            bfail(&mut b, tr + 6, "offset or reference sizes outside 1 to 8");
        } else if (b.count == 0 || top >= b.count) {
            bfail(&mut b, tr + 8, "no objects, or a top object that does not exist");
        } else if (table < 9 || table > u64(tr) || b.count > (u64(tr) - table) / u64(b.off_size)) {
            bfail(&mut b, tr + 24, "an offset table outside the file");
        } else {
            b.offsets = usize(table);
            Vec<u64, Heap> memo = Vec::<u64, Heap>.with(Heap.new());
            Vec<u8, Heap> state = Vec::<u8, Heap>.with(Heap.new());
            for (u64 k = 0; k < b.count; k++) {
                memo.push(0);
                state.push(0);
            }
            d.root = bobject(&mut b, &mut d, top, 1, &mut memo, &mut state);
        }
    }
    d.ok = !b.bad;
    d.error_at = b.bad_at;
    unsafe { d.error = slice_from_raw(b.why.as_ptr(), b.why.len); }
    return d;
}

// ---- reading the OpenStep format (and .strings files) --------------------------------------------

bool bare_char(u8 c) {
    return (c >= u8('a') && c <= u8('z')) || (c >= u8('A') && c <= u8('Z')) || (c >= u8('0') && c <= u8('9')) || c == u8('_') ||
           c == u8('$') || c == u8('+') || c == u8('/') || c == u8(':') || c == u8('.') || c == u8('-');
}
// Skips white space and // and /* */ comments.
void skip_ascii(In& s) {
    while (!s->bad && more(s)) {
        u8 c = peek(s, 0);
        if (space(c) || c == 0x0b || c == 0x0c) {
            s->i++;
        } else if (c == u8('/') && peek(s, 1) == u8('/')) {
            while (more(s) && peek(s, 0) != u8('\n')) s->i++;
        } else if (c == u8('/') && peek(s, 1) == u8('*')) {
            s->i = s->i + 2;
            while (more(s) && !at_text(s, "*/")) s->i++;
            if (!more(s)) { fail(s, "unterminated comment"); return; }
            s->i = s->i + 2;
        } else {
            return;
        }
    }
}
i32 hexval(u8 c) {
    if (c >= u8('0') && c <= u8('9')) return i32(c - u8('0'));
    u8 l = lower(c);
    if (l >= u8('a') && l <= u8('f')) return i32(l - u8('a')) + 10;
    return -1;
}
// A quoted string ("..." or '...') at s->i, decoded into a string node.
u64 quoted(In& s, Doc& d) {
    u8 q = peek(s, 0);
    usize start = s->i;
    s->i++;
    usize a = d->pool.len();
    u32 pending = 0;   // a high surrogate from \U, waiting for its pair
    while (!s->bad) {
        if (!more(s)) { s->i = start; fail(s, "unterminated quoted string"); return 0; }
        u8 c = peek(s, 0);
        if (c == q) {
            s->i++;
            break;
        }
        if (c != u8('\\')) {
            if (pending != 0) { fail(s, "an unpaired surrogate in \\U"); return 0; }
            d->pool.push(c);
            s->i++;
            continue;
        }
        s->i++;
        u8 e = peek(s, 0);
        if (!more(s)) { s->i = start; fail(s, "unterminated quoted string"); return 0; }
        s->i++;
        u32 v = 0;
        if (e == u8('U')) {
            u32 nd = 0;
            while (nd < 4 && hexval(peek(s, 0)) >= 0 && more(s)) {
                v = v * 16 + u32(hexval(peek(s, 0)));
                s->i++;
                nd++;
            }
            if (nd == 0) { fail(s, "\\U without hexadecimal digits"); return 0; }
            if (v >= 0xd800 && v < 0xdc00) {
                if (pending != 0) { fail(s, "an unpaired surrogate in \\U"); return 0; }
                pending = v;
                continue;
            }
            if (v >= 0xdc00 && v < 0xe000) {
                if (pending == 0) { fail(s, "an unpaired surrogate in \\U"); return 0; }
                v = 0x10000 + ((pending - 0xd800) << 10) + (v - 0xdc00);
                pending = 0;
            }
            if (v == 0) { fail(s, "\\U0000 (NUL) in a string"); return 0; }
        } else if (e >= u8('0') && e <= u8('7')) {
            v = u32(e - u8('0'));
            u32 nd = 1;
            while (nd < 3 && peek(s, 0) >= u8('0') && peek(s, 0) <= u8('7') && more(s)) {
                v = v * 8 + u32(peek(s, 0) - u8('0'));
                s->i++;
                nd++;
            }
            // Octal escapes are bytes of the NeXTSTEP encoding; Quasar reads
            // them as Latin-1 (the same below 0x80).
            if (v == 0 || v > 0xff) { fail(s, "an octal escape that is NUL or above \\377"); return 0; }
        } else if (e == u8('a')) { v = 7; } else if (e == u8('b')) { v = 8; } else if (e == u8('f')) { v = 12; } else if (e == u8('n')) { v = 10; }
        else if (e == u8('r')) { v = 13; } else if (e == u8('t')) { v = 9; } else if (e == u8('v')) { v = 11; }
        else { v = u32(e); }   // \" \\ \' and any other character stand for themselves
        if (pending != 0) { fail(s, "an unpaired surrogate in \\U"); return 0; }
        put_utf8(d, v);
    }
    if (s->bad) return 0;
    if (pending != 0) { fail(s, "an unpaired surrogate in \\U"); return 0; }
    if (!utf8_ok(d, a)) { s->i = start; fail(s, "a string that is not UTF-8"); return 0; }
    u64 len = u64(d->pool.len() - a);
    return add(d, T_STRING, u64(a), len);
}
// A string, quoted or not; fails when there is none.
u64 ascii_string(In& s, Doc& d) {
    u8 c = peek(s, 0);
    if (more(s) && (c == u8('"') || c == u8('\''))) return quoted(s, d);
    if (!more(s) || !bare_char(c)) { fail(s, "expected a string"); return 0; }
    usize a = d->pool.len();
    while (more(s) && bare_char(peek(s, 0))) {
        d->pool.push(peek(s, 0));
        s->i++;
    }
    u64 len = u64(d->pool.len() - a);
    return add(d, T_STRING, u64(a), len);
}
// Pairs "key = value;" up to close (or the end, for a .strings file).
u64 ascii_pairs(In& s, Doc& d, u8 close, u32 depth) {
    Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
    while (!s->bad) {
        skip_ascii(s);
        if (s->bad) break;
        if (close == 0 ? !more(s) : (more(s) && peek(s, 0) == close)) {
            if (close != 0) s->i++;
            break;
        }
        if (!more(s)) { fail(s, "unterminated dictionary"); break; }
        u64 k = ascii_string(s, d);
        skip_ascii(s);
        if (s->bad) break;
        if (peek(s, 0) == u8(';') && more(s)) {
            // "key;" in a .strings file: the value is the key.
            s->i++;
            items.push(k);
            items.push(k);
            continue;
        }
        if (peek(s, 0) != u8('=') || !more(s)) { fail(s, "expected \"=\" after a key"); break; }
        s->i++;
        u64 v = ascii_value(s, d, depth + 1);
        skip_ascii(s);
        if (s->bad) break;
        if (peek(s, 0) != u8(';') || !more(s)) { fail(s, "expected \";\" after a value"); break; }
        s->i++;
        items.push(k);
        items.push(v);
    }
    if (s->bad) return 0;
    return add_dict(d, items.as_slice());
}
u64 ascii_value(In& s, Doc& d, u32 depth) {
    skip_ascii(s);
    if (s->bad) return 0;
    if (depth > MAX_DEPTH) { fail(s, "nesting deeper than 256"); return 0; }
    if (!more(s)) { fail(s, "expected a value"); return 0; }
    u8 c = peek(s, 0);
    if (c == u8('{')) {
        s->i++;
        return ascii_pairs(s, d, u8('}'), depth);
    }
    if (c == u8('(')) {
        s->i++;
        Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
        skip_ascii(s);
        if (more(s) && peek(s, 0) == u8(')')) {
            s->i++;
        } else {
            while (!s->bad) {
                items.push(ascii_value(s, d, depth + 1));
                skip_ascii(s);
                if (s->bad) break;
                if (!more(s)) { fail(s, "unterminated array"); break; }
                if (peek(s, 0) == u8(')')) {
                    s->i++;
                    break;
                }
                if (peek(s, 0) != u8(',')) { fail(s, "expected \",\" or \")\" in an array"); break; }
                s->i++;
                skip_ascii(s);
                if (more(s) && peek(s, 0) == u8(')')) {
                    s->i++;
                    break;
                }
            }
        }
        if (s->bad) return 0;
        return add_array(d, items.as_slice());
    }
    if (c == u8('<')) {
        usize start = s->i;
        s->i++;
        usize a = d->pool.len();
        i32 hi = -1;
        while (true) {
            skip_ascii(s);
            if (!more(s)) { s->i = start; fail(s, "unterminated <data>"); return 0; }
            u8 x = peek(s, 0);
            s->i++;
            if (x == u8('>')) break;
            i32 v = hexval(x);
            if (v < 0) { fail(s, "<data> with a character that is not hexadecimal"); return 0; }
            if (hi < 0) {
                hi = v;
            } else {
                d->pool.push(u8(hi * 16 + v));
                hi = -1;
            }
        }
        if (hi >= 0) { fail(s, "<data> with an odd number of digits"); return 0; }
        u64 len = u64(d->pool.len() - a);
        return add(d, T_DATA, u64(a), len);
    }
    return ascii_string(s, d);
}

// Reads the OpenStep format. A document whose top level is "key = value;"
// pairs without braces (a .strings file) is a dictionary; an empty one is
// an empty dictionary.
public Doc read_ascii(slice<const u8> t) {
    Doc d = empty_doc();
    In s = In{.t = t, .i = 0, .bad = false, .bad_at = 0, .why = ""};
    if (t.len >= 3 && t[0] == 0xef && t[1] == 0xbb && t[2] == 0xbf) s.i = 3;
    skip_ascii(&mut s);
    u64 root = 0;
    bool braceless = false;
    if (!s.bad) {
        if (!more(&s)) {
            braceless = true;
        } else {
            u8 c = peek(&s, 0);
            if (c != u8('{') && c != u8('(') && c != u8('<')) {
                // A string followed by "=" or ";" starts a .strings file.
                usize at = s.i;
                Doc scratch = empty_doc();
                u64 ignored = ascii_string(&mut s, &mut scratch);
                skip_ascii(&mut s);
                braceless = !s.bad && more(&s) && (peek(&s, 0) == u8('=') || peek(&s, 0) == u8(';'));
                s.i = at;
                s.bad = false;
            }
        }
    }
    if (!s.bad) {
        if (braceless) {
            root = ascii_pairs(&mut s, &mut d, 0, 1);
        } else {
            root = ascii_value(&mut s, &mut d, 1);
            skip_ascii(&mut s);
            if (!s.bad && more(&s)) fail(&mut s, "content after the value");
        }
    }
    d.root = root;
    d.ok = !s.bad;
    d.error_at = s.bad_at;
    unsafe { d.error = slice_from_raw(s.why.as_ptr(), s.why.len); }
    return d;
}

// Reads any of the three formats; format gets which one it was.
public Doc read(slice<const u8> t, u32& format) {
    if (t.len >= 8 && t[0] == u8('b') && t[1] == u8('p') && t[2] == u8('l') && t[3] == u8('i') && t[4] == u8('s') && t[5] == u8('t')) {
        *format = FORMAT_BINARY;
        return read_binary(t);
    }
    usize i = 0;
    if (t.len >= 3 && t[0] == 0xef && t[1] == 0xbb && t[2] == 0xbf) i = 3;
    while (i < t.len && space(t[i])) i++;
    bool xml = i + 1 < t.len && t[i] == u8('<') && (t[i + 1] == u8('?') || t[i + 1] == u8('!') || t[i + 1] == u8('p'));
    if (xml) {
        *format = FORMAT_XML;
        return read_xml(t);
    }
    *format = FORMAT_OPENSTEP;
    return read_ascii(t);
}

// The value of key in dictionary node n, or none.
public optional<u64> lookup(const Doc& d, u64 n, str key) {
    if (kind(d, n) != T_DICT) return none;
    for (u64 i = 0; i < count(d, n); i++) {
        slice<const u8> k = bytes(d, key_at(d, n, i));
        if (k.len != key.len) continue;
        bool same = true;
        for (usize j = 0; j < k.len && same; j++) same = k[j] == key[j];
        if (same) return some(value_at(d, n, i));
    }
    return none;
}

// ---- writing XML ---------------------------------------------------------------------------------

void text(Vec<u8, Heap>& out, str t) {
    for (usize k = 0; k < t.len; k++) out->push(t[k]);
}
void indent(Vec<u8, Heap>& out, u32 n) {
    for (u32 k = 0; k < n; k++) out->push(u8('\t'));
}
void escaped(Vec<u8, Heap>& out, slice<const u8> b) {
    for (usize k = 0; k < b.len; k++) {
        u8 c = b[k];
        if (c == u8('&')) { text(out, "&amp;"); } else if (c == u8('<')) { text(out, "&lt;"); } else if (c == u8('>')) { text(out, "&gt;"); }
        else { out->push(c); }
    }
}
void decimal(Vec<u8, Heap>& out, u64 v, bool neg) {
    u8[24] tmp = {};
    usize n = 0;
    u64 x = v;
    while (true) {
        tmp[n] = u8('0') + u8(x % 10);
        n++;
        x = x / 10;
        if (x == 0) break;
    }
    if (neg) out->push(u8('-'));
    while (n > 0) {
        n--;
        out->push(tmp[n]);
    }
}
// The shortest %g text that reads back as v ("nan", "inf", "-inf").
public void real_text(Vec<u8, Heap>& out, f64 v) {
    if (v != v) { text(out, "nan"); return; }
    if (v > 1.7976931348623157e308) { text(out, "inf"); return; }
    if (v < -1.7976931348623157e308) { text(out, "-inf"); return; }
    u8[40] tmp = {};
    for (c_int prec = 1; prec <= 17; prec++) {
        c_int k = 0;
        f64 back = 0.0;
        unsafe {
            k = snprintf(&mut tmp[0], 40, "%.*g".as_ptr(), prec, v);
            back = strtod(&tmp[0], null);
        }
        if (back == v || prec == 17) {
            for (usize i = 0; i < usize(k) && i < 39; i++) out->push(tmp[i]);
            return;
        }
    }
}
void two(Vec<u8, Heap>& out, i64 v) {
    out->push(u8('0') + u8(v / 10));
    out->push(u8('0') + u8(v % 10));
}
// "YYYY-MM-DDTHH:MM:SSZ" for seconds since 2001 (fractions dropped). A
// time outside years 0 to 9999 is written as the nearest one the form
// has; NaN as the 2001 epoch (a binary list can hold either).
public void date_text(Vec<u8, Heap>& out, f64 t) {
    f64 c = t;
    if (c != c) c = 0.0;
    if (c < -63145526400.0) c = -63145526400.0;
    if (c > 252423993599.0) c = 252423993599.0;
    i64 secs = i64(c);
    if (f64(secs) > c) secs--;
    i64 days = secs / 86400;
    i64 rem = secs - days * 86400;
    if (rem < 0) {
        rem = rem + 86400;
        days--;
    }
    // civil_from_days (days since 1970).
    i64 z = days + 11323 + 719468;
    i64 era = (z >= 0 ? z : z - 146096) / 146097;
    i64 doe = z - era * 146097;
    i64 yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    i64 y = yoe + era * 400;
    i64 doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    i64 mp = (5 * doy + 2) / 153;
    i64 dd = doy - (153 * mp + 2) / 5 + 1;
    i64 mo = mp < 10 ? mp + 3 : mp - 9;
    if (mo <= 2) y++;
    two(out, y / 100);
    two(out, y % 100);
    out->push(u8('-'));
    two(out, mo);
    out->push(u8('-'));
    two(out, dd);
    out->push(u8('T'));
    two(out, rem / 3600);
    out->push(u8(':'));
    two(out, (rem / 60) % 60);
    out->push(u8(':'));
    two(out, rem % 60);
    out->push(u8('Z'));
}
static const u8[64] B64 = {'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V',
                           'W', 'X', 'Y', 'Z', 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'o', 'p', 'q', 'r',
                           's', 't', 'u', 'v', 'w', 'x', 'y', 'z', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '+', '/'};
// Base64 in lines of 68 characters, each indented by depth tabs.
void base64(Vec<u8, Heap>& out, slice<const u8> b, u32 depth) {
    if (b.len == 0) return;
    usize line = 0;
    usize k = 0;
    indent(out, depth);
    while (k < b.len) {
        u32 v = u32(b[k]) << 16;
        usize have = 1;
        if (k + 1 < b.len) {
            v = v | (u32(b[k + 1]) << 8);
            have++;
        }
        if (k + 2 < b.len) {
            v = v | u32(b[k + 2]);
            have++;
        }
        unsafe {
            out->push(B64[usize((v >> 18) & 63)]);
            out->push(B64[usize((v >> 12) & 63)]);
            out->push(have > 1 ? B64[usize((v >> 6) & 63)] : u8('='));
            out->push(have > 2 ? B64[usize(v & 63)] : u8('='));
        }
        k = k + 3;
        line = line + 4;
        if (line >= 68 && k < b.len) {
            out->push(u8('\n'));
            indent(out, depth);
            line = 0;
        }
    }
    out->push(u8('\n'));
}
void xml_value(const Doc& d, u64 n, u32 depth, Vec<u8, Heap>& out) {
    u64 k = kind(d, n);
    indent(out, depth);
    if (k == T_STRING) {
        text(out, "<string>");
        escaped(out, bytes(d, n));
        text(out, "</string>\n");
    } else if (k == T_INTEGER) {
        text(out, "<integer>");
        u64 v = word(d, n, 1);
        if (unsigned_big(d, n) || v < 0x8000000000000000) { decimal(out, v, false); } else { decimal(out, ~v + 1, true); }
        text(out, "</integer>\n");
    } else if (k == T_REAL) {
        text(out, "<real>");
        real_text(out, real(d, n));
        text(out, "</real>\n");
    } else if (k == T_TRUE) {
        text(out, "<true/>\n");
    } else if (k == T_FALSE) {
        text(out, "<false/>\n");
    } else if (k == T_DATE) {
        text(out, "<date>");
        date_text(out, date(d, n));
        text(out, "</date>\n");
    } else if (k == T_DATA) {
        text(out, "<data>\n");
        base64(out, bytes(d, n), depth);
        indent(out, depth);
        text(out, "</data>\n");
    } else if (k == T_UID) {
        text(out, "<dict>\n");
        indent(out, depth + 1);
        text(out, "<key>CF$UID</key>\n");
        indent(out, depth + 1);
        text(out, "<integer>");
        decimal(out, uid(d, n), false);
        text(out, "</integer>\n");
        indent(out, depth);
        text(out, "</dict>\n");
    } else if (k == T_ARRAY) {
        if (count(d, n) == 0) {
            text(out, "<array/>\n");
            return;
        }
        text(out, "<array>\n");
        for (u64 i = 0; i < count(d, n); i++) xml_value(d, element(d, n, i), depth + 1, out);
        indent(out, depth);
        text(out, "</array>\n");
    } else {
        if (count(d, n) == 0) {
            text(out, "<dict/>\n");
            return;
        }
        text(out, "<dict>\n");
        for (u64 i = 0; i < count(d, n); i++) {
            indent(out, depth + 1);
            text(out, "<key>");
            escaped(out, bytes(d, key_at(d, n, i)));
            text(out, "</key>\n");
            xml_value(d, value_at(d, n, i), depth + 1, out);
        }
        indent(out, depth);
        text(out, "</dict>\n");
    }
}
// Writes node root of d as an XML property list.
public void write_xml(const Doc& d, u64 root, Vec<u8, Heap>& out) {
    text(out, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
    text(out, "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n");
    text(out, "<plist version=\"1.0\">\n");
    xml_value(d, root, 0, out);
    text(out, "</plist>\n");
}

// ---- writing binary --------------------------------------------------------------------------------

void put_be(Vec<u8, Heap>& out, u64 v, usize n) {
    usize k = n;
    while (k > 0) {
        k--;
        out->push(u8((v >> (8 * u64(k))) & 0xff));
    }
}
usize width_of(u64 v) {
    if (v < 0x100) return 1;
    if (v < 0x10000) return 2;
    if (v < 0x100000000) return 4;
    return 8;
}
void marker(Vec<u8, Heap>& out, u8 hi, u64 c) {
    if (c < 15) {
        out->push((hi << 4) | u8(c));
        return;
    }
    out->push((hi << 4) | 0x0f);
    usize w = width_of(c);
    out->push(w == 1 ? 0x10 : (w == 2 ? 0x11 : (w == 4 ? 0x12 : 0x13)));
    put_be(out, c, w);
}
// Numbers the objects reachable from n (shared nodes once), preorder.
void number_objects(const Doc& d, u64 n, Vec<u64, Heap>& index, Vec<u64, Heap>& order) {
    if (*index->at(usize(n)) != 0xffffffffffffffff) return;
    *index->at_mut(usize(n)) = u64(order->len());
    order->push(n);
    u64 k = kind(d, n);
    if (k == T_ARRAY) {
        for (u64 i = 0; i < count(d, n); i++) number_objects(d, element(d, n, i), index, order);
    } else if (k == T_DICT) {
        for (u64 i = 0; i < count(d, n); i++) number_objects(d, key_at(d, n, i), index, order);
        for (u64 i = 0; i < count(d, n); i++) number_objects(d, value_at(d, n, i), index, order);
    }
}
// Writes node root of d as a binary property list ("bplist00").
public void write_binary(const Doc& d, u64 root, Vec<u8, Heap>& out) {
    Vec<u64, Heap> index = Vec::<u64, Heap>.with(Heap.new());
    Vec<u64, Heap> order = Vec::<u64, Heap>.with(Heap.new());
    for (usize k = 0; k < d->nodes.len() / 4; k++) index.push(0xffffffffffffffff);
    number_objects(d, root, &mut index, &mut order);
    usize ref_size = width_of(u64(order.len()));
    Vec<u64, Heap> offsets = Vec::<u64, Heap>.with(Heap.new());
    usize base = out->len();
    text(out, "bplist00");
    for (usize o = 0; o < order.len(); o++) {
        u64 n = *order.at(o);
        offsets.push(u64(out->len() - base));
        u64 k = kind(d, n);
        if (k == T_TRUE || k == T_FALSE) {
            out->push(k == T_TRUE ? 0x09 : 0x08);
        } else if (k == T_INTEGER) {
            u64 v = word(d, n, 1);
            if (unsigned_big(d, n)) {
                out->push(0x14);
                put_be(out, 0, 8);
                put_be(out, v, 8);
            } else if (v < 0x100000000) {
                usize w = width_of(v);
                out->push(w == 1 ? 0x10 : (w == 2 ? 0x11 : 0x12));
                put_be(out, v, w);
            } else {
                out->push(0x13);
                put_be(out, v, 8);
            }
        } else if (k == T_REAL) {
            out->push(0x23);
            put_be(out, word(d, n, 1), 8);
        } else if (k == T_DATE) {
            out->push(0x33);
            put_be(out, word(d, n, 1), 8);
        } else if (k == T_DATA) {
            slice<const u8> b = bytes(d, n);
            marker(out, 0x4, u64(b.len));
            for (usize i = 0; i < b.len; i++) out->push(b[i]);
        } else if (k == T_STRING) {
            slice<const u8> b = bytes(d, n);
            bool ascii = true;
            for (usize i = 0; i < b.len && ascii; i++) ascii = b[i] < 0x80;
            if (ascii) {
                marker(out, 0x5, u64(b.len));
                for (usize i = 0; i < b.len; i++) out->push(b[i]);
            } else {
                // UTF-8 (well formed: the pool holds only what readers and
                // callers checked) to UTF-16 big-endian.
                Vec<u16, Heap> units = Vec::<u16, Heap>.with(Heap.new());
                usize i = 0;
                while (i < b.len) {
                    u32 c = u32(b[i]);
                    usize more_bytes = 0;
                    if (c >= 0xf0) { c = c & 7; more_bytes = 3; } else if (c >= 0xe0) { c = c & 15; more_bytes = 2; }
                    else if (c >= 0xc0) { c = c & 31; more_bytes = 1; }
                    i++;
                    for (usize j = 0; j < more_bytes && i < b.len; j++) {
                        c = (c << 6) | (u32(b[i]) & 0x3f);
                        i++;
                    }
                    if (c >= 0x10000) {
                        units.push(u16(0xd800 + ((c - 0x10000) >> 10)));
                        units.push(u16(0xdc00 + ((c - 0x10000) & 0x3ff)));
                    } else {
                        units.push(u16(c));
                    }
                }
                marker(out, 0x6, u64(units.len()));
                for (usize j = 0; j < units.len(); j++) put_be(out, u64(*units.at(j)), 2);
            }
        } else if (k == T_UID) {
            u64 v = uid(d, n);
            usize w = width_of(v);
            out->push(0x80 | u8(w - 1));
            put_be(out, v, w);
        } else if (k == T_ARRAY) {
            marker(out, 0xa, count(d, n));
            for (u64 i = 0; i < count(d, n); i++) put_be(out, *index.at(usize(element(d, n, i))), ref_size);
        } else {
            marker(out, 0xd, count(d, n));
            for (u64 i = 0; i < count(d, n); i++) put_be(out, *index.at(usize(key_at(d, n, i))), ref_size);
            for (u64 i = 0; i < count(d, n); i++) put_be(out, *index.at(usize(value_at(d, n, i))), ref_size);
        }
    }
    u64 table = u64(out->len() - base);
    usize off_size = width_of(table);
    for (usize o = 0; o < offsets.len(); o++) put_be(out, *offsets.at(o), off_size);
    put_be(out, 0, 6);
    out->push(u8(off_size));
    out->push(u8(ref_size));
    put_be(out, u64(order.len()), 8);
    put_be(out, 0, 8);
    put_be(out, table, 8);
}
