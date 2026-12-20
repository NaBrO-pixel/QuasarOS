// emulator.support.plist: reading XML property lists (docs/FOUNDATION.md
// FD-7), written from Apple's public description of the format (the
// plist DTD's elements: plist, dict, key, array, string, integer, real,
// true, false, date, data). Pure NovaC: it gives a tree of values, which
// CoreFoundation (libraries/cf/plist.nc) and, in F4, the loader turn into
// what they need. Binary property lists, writing, and the old ASCII
// format come with F4.
//
// The input is untrusted (bundles are downloaded): every read is bounds
// checked, nesting is limited to MAX_DEPTH, and a malformed document is an
// error with the byte offset where it was found, never a crash.
@mode(controlled) module emulator.support.plist;
import std.heap.{Heap};
import alloc.vec.{Vec};

extern "C" {
    f64 strtod(const u8* s, u64* end);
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

public constexpr u32 MAX_DEPTH = 256;

// The tree: node i is words [4i, 4i+4) of nodes: kind, then
// - string, data, real: offset and length of its bytes in pool (a
//   string's are UTF-8 with entities replaced; a real's are its text);
// - integer: the value (two's complement), and 1 when it was written
//   as an unsigned value above i64's range;
// - date: seconds since 2001-01-01 00:00:00 UTC (two's complement);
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
// The bytes of a string, data or real node.
public slice<const u8> bytes(const Doc& d, u64 n) {
    usize a = usize(word(d, n, 1));
    usize len = usize(word(d, n, 2));
    if (len == 0) return d->pool.as_slice().sub(0, 0);
    return d->pool.as_slice().sub(a, a + len);
}
public i64 integer(const Doc& d, u64 n) { return as_i64(word(d, n, 1)); }
public bool unsigned_big(const Doc& d, u64 n) { return word(d, n, 2) == 1; }
public i64 date(const Doc& d, u64 n) { return as_i64(word(d, n, 1)); }
public f64 real(const Doc& d, u64 n) {
    slice<const u8> t = bytes(d, n);
    u8[64] z = {};
    if (t.len >= 64) return 0.0;
    for (usize i = 0; i < t.len; i++) z[i] = t[i];
    // strtod reads "nan", "inf" and "-inf" as CF writes them.
    unsafe { return strtod(&z[0], null); }
}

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
    return add(d, T_DATE, as_u64(t), 0);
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
        return add(d, T_REAL, u64(sp.a), u64(sp.b - sp.a));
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
