// emulator.support.nib: compiled interface files (docs/APPKIT.md A9b,
// docs/NIBS.md). Reads both containers a nib can be, keyed archives
// (a property list written by NSKeyedArchiver) and the NIBArchive binary
// format, into one graph that AppKit's decoding (A9c) reads the same way
// whichever container the file was. Pure NovaC, like support/plist.nc.
//
// The graph keeps the keyed archive's model, which Foundation already
// decodes (FOUNDATION.md F4d):
// - objects: a class name and its fields, in the file's order;
// - a field: a key and a value; values are nil, booleans, integers
//   (64-bit, two's complement), reals (marked when they were 32-bit),
//   data, strings (UTF-8), references to objects and lists of values;
// - strings and numbers are values, not objects (in a keyed archive they
//   are property-list values; NIBArchive's NSString and NSNumber objects
//   are folded into values, a NSMutableString's NS.bytes becomes the
//   keyed archive's NS.string);
// - collections (NSArray, NSSet, NSDictionary and their mutable forms)
//   have NS.objects, and dictionaries NS.keys, as lists (NIBArchive's
//   NSInlinedValue and repeated UINibEncoderEmptyKey become those);
// - the root is the archive's top-level object: NIBArchive's object 0, or
//   for a keyed archive an object made from $top, of class NSObject as in
//   NIBArchive files.
//
// The input is untrusted (applications are downloaded): every read is
// bounds checked, and a file that does not match what docs/NIBS.md
// describes is refused with the byte offset (NIBArchive) or the object
// (keyed archive) where it was found, never half read.
@mode(controlled) module emulator.support.nib;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.support.plist;

public constexpr u32 CONTAINER_KEYED = 1;
public constexpr u32 CONTAINER_NIBARCHIVE = 2;

public constexpr u64 V_NIL = 1;
public constexpr u64 V_BOOL = 2;      // a: 0 or 1
public constexpr u64 V_INT = 3;       // a: the value's two's complement bits
public constexpr u64 V_REAL = 4;      // a: an f64's bits; b: 1 when it was a 32-bit float
public constexpr u64 V_DATA = 5;      // a, b: offset and length in pool
public constexpr u64 V_STRING = 6;    // a, b: offset and length in pool (UTF-8)
public constexpr u64 V_REF = 7;       // a: an object
public constexpr u64 V_LIST = 8;      // a, b: first item and count in items

// The graph. Object o is words [3o, 3o+3) of objs: class name, first
// field, field count. Field f is words [4f, 4f+4) of fields: key name,
// value kind, a, b. List item i is words [3i, 3i+3) of items: kind, a, b.
// Name n is words [2n, 2n+2) of names: offset and length in pool.
public struct Graph {
    public Vec<u64, Heap> objs;
    public Vec<u64, Heap> fields;
    public Vec<u64, Heap> items;
    public Vec<u64, Heap> names;
    public Vec<u8, Heap> pool;
    public u64 root;
    public u32 container;
    public bool ok;
    public usize error_at;
    public str<'static> error;
}

public Graph empty_graph() {
    return Graph{Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()),
                 Vec::<u64, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()), 0, 0, false, 0, ""};
}

// ---- reading the graph ----------------------------------------------------------------------------

public u64 object_count(const Graph& g) { return u64(g->objs.len() / 3); }
public u64 field_count(const Graph& g, u64 o) { return *g->objs.at(usize(3 * o + 2)); }
// The global index of field i of object o.
public u64 field_of(const Graph& g, u64 o, u64 i) { return *g->objs.at(usize(3 * o + 1)) + i; }
public u64 field_word(const Graph& g, u64 f, u64 k) { return *g->fields.at(usize(4 * f + k)); }
public u64 item_count(const Graph& g) { return u64(g->items.len() / 3); }
public u64 item_word(const Graph& g, u64 i, u64 k) { return *g->items.at(usize(3 * i + k)); }

public slice<const u8> pool_bytes(const Graph& g, u64 a, u64 len) {
    if (len == 0) return g->pool.as_slice().sub(0, 0);
    return g->pool.as_slice().sub(usize(a), usize(a + len));
}
public slice<const u8> name(const Graph& g, u64 n) { return pool_bytes(g, *g->names.at(usize(2 * n)), *g->names.at(usize(2 * n + 1))); }
public slice<const u8> class_name(const Graph& g, u64 o) { return name(g, *g->objs.at(usize(3 * o))); }
public slice<const u8> field_key(const Graph& g, u64 f) { return name(g, field_word(g, f, 0)); }

bool same_text(slice<const u8> a, str b) {
    if (a.len != b.len) return false;
    for (usize k = 0; k < a.len; k++) {
        if (a[k] != b[k]) return false;
    }
    return true;
}
public bool is_class(const Graph& g, u64 o, str c) { return same_text(class_name(g, o), c); }

// The field of object o under key, as a global field index.
public optional<u64> find(const Graph& g, u64 o, str key) {
    u64 n = field_count(g, o);
    for (u64 i = 0; i < n; i++) {
        u64 f = field_of(g, o, i);
        if (same_text(field_key(g, f), key)) return some(f);
    }
    return none;
}

// ---- building ----------------------------------------------------------------------------------------

u64 add_name(Graph& g, slice<const u8> b) {
    u64 a = u64(g->pool.len());
    for (usize k = 0; k < b.len; k++) g->pool.push(b[k]);
    g->names.push(a);
    g->names.push(u64(b.len));
    return u64(g->names.len() / 2) - 1;
}
// Copies b into the pool; its offset.
u64 add_bytes(Graph& g, slice<const u8> b) {
    u64 a = u64(g->pool.len());
    for (usize k = 0; k < b.len; k++) g->pool.push(b[k]);
    return a;
}

// Whether b is UTF-8 (no overlong forms, surrogates or values above
// U+10FFFF).
public bool utf8(slice<const u8> b) {
    usize i = 0;
    while (i < b.len) {
        u8 c = b[i];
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
        if (i + k >= b.len) return false;
        for (usize j = 1; j <= k; j++) {
            u8 d = b[i + j];
            if ((d & 0xc0) != 0x80) return false;
            v = (v << 6) | u32(d & 0x3f);
        }
        if (v < least || v > 0x10ffff || (v >= 0xd800 && v < 0xe000)) return false;
        i = i + k + 1;
    }
    return true;
}

// ---- the NIBArchive container (docs/NIBS.md §3) ---------------------------------------------------

struct In {
    slice<const u8> t;
    usize i;
    usize end;      // the end of the table being read
    bool bad;
    usize bad_at;
    str<'static> why;
}
void fail(In& s, usize at, str<'static> why) {
    if (s->bad) return;
    s->bad = true;
    s->bad_at = at;
    s->why = why;
}
void fail_here(In& s, str<'static> why) {
    usize at = s->i;
    fail(s, at, why);
}
u64 le(slice<const u8> t, usize p, usize n) {
    u64 v = 0;
    for (usize k = 0; k < n; k++) v = v | (u64(t[p + k]) << u64(8 * k));
    return v;
}
// A variable-length number: 7 bits a byte, lowest first, the byte with
// its high bit set last. At most 5 bytes and 32 bits.
u64 varint(In& s) {
    u64 v = 0;
    u64 shift = 0;
    usize start = s->i;
    while (!s->bad) {
        if (s->i >= s->end) { fail(s, start, "a number runs past its table"); return 0; }
        u8 c = s->t[s->i];
        s->i++;
        v = v | (u64(c & 0x7f) << shift);
        shift = shift + 7;
        if ((c & 0x80) != 0) {
            if (v > 0xffffffff) { fail(s, start, "a number above 32 bits"); return 0; }
            return v;
        }
        if (shift >= 35) { fail(s, start, "a number longer than 5 bytes"); return 0; }
    }
    return 0;
}
// n bytes at the read position, inside the table.
bool take(In& s, u64 n, usize& at) {
    if (n > u64(s->end - s->i)) { fail_here(s, "bytes run past their table"); return false; }
    *at = s->i;
    s->i = s->i + usize(n);
    return true;
}

constexpr u64 NO_OBJECT = 0xffffffffffffffff;

// The raw tables, before the graph is made.
struct Raw {
    Vec<u64, Heap> objs;     // 3 words: class, first value, count
    Vec<u64, Heap> keys;     // 2 words: offset, length in the file
    Vec<u64, Heap> vals;     // 4 words: key, type, a, b (data: offset, length in the file)
    Vec<u64, Heap> classes;  // 2 words: offset, length (no NUL) in the file
}

slice<const u8> raw_bytes(slice<const u8> t, u64 a, u64 len) {
    if (len == 0) return t.sub(0, 0);
    return t.sub(usize(a), usize(a + len));
}
bool raw_key_is(const Raw& r, slice<const u8> t, u64 k, str want) {
    return same_text(raw_bytes(t, *r->keys.at(usize(2 * k)), *r->keys.at(usize(2 * k + 1))), want);
}
bool raw_class_is(const Raw& r, slice<const u8> t, u64 c, str want) {
    return same_text(raw_bytes(t, *r->classes.at(usize(2 * c)), *r->classes.at(usize(2 * c + 1))), want);
}

// Reads the four tables, with every check of NIBS.md §3.
bool read_tables(In& s, Raw& r) {
    slice<const u8> t = s->t;
    if (t.len < 50) { fail(s, t.len, "too short for a NIBArchive header"); return false; }
    if (le(t, 10, 4) != 1 || le(t, 14, 4) != 10) { fail(s, 10, "NIBArchive header numbers other than 1 and 10"); return false; }
    u64 no = le(t, 18, 4);
    u64 oo = le(t, 22, 4);
    u64 nk = le(t, 26, 4);
    u64 ok = le(t, 30, 4);
    u64 nv = le(t, 34, 4);
    u64 ov = le(t, 38, 4);
    u64 nc = le(t, 42, 4);
    u64 oc = le(t, 46, 4);
    u64 size = u64(t.len);
    if (oo != 50) { fail(s, 22, "the objects do not follow the header"); return false; }
    if (ok < oo || ov < ok || oc < ov || oc > size) { fail(s, 22, "table offsets out of order or past the end"); return false; }
    // The smallest entry of each table: 3, 1, 2 and 3 bytes.
    if (no * 3 > ok - oo || nk > ov - ok || nv * 2 > oc - ov || nc * 3 > size - oc) {
        fail(s, 18, "a table count larger than its table");
        return false;
    }
    if (no == 0) { fail(s, 18, "no objects"); return false; }

    s->i = usize(oo);
    s->end = usize(ok);
    for (u64 k = 0; k < no && !s->bad; k++) {
        r->objs.push(varint(s));
        r->objs.push(varint(s));
        r->objs.push(varint(s));
    }
    if (!s->bad && s->i != s->end) fail_here(s, "the objects end before the keys");

    s->end = usize(ov);
    for (u64 k = 0; k < nk && !s->bad; k++) {
        u64 n = varint(s);
        usize at = 0;
        if (!take(s, n, &mut at)) break;
        if (!utf8(t.sub(at, at + usize(n)))) { fail(s, at, "a key that is not UTF-8"); break; }
        r->keys.push(u64(at));
        r->keys.push(n);
    }
    if (!s->bad && s->i != s->end) fail_here(s, "the keys end before the values");

    s->end = usize(oc);
    for (u64 k = 0; k < nv && !s->bad; k++) {
        usize start = s->i;
        u64 key = varint(s);
        if (s->bad) break;
        if (key >= nk) { fail(s, start, "a value with a key that does not exist"); break; }
        usize tp = 0;
        if (!take(s, 1, &mut tp)) break;
        u8 ty = t[tp];
        u64 a = 0;
        u64 b = 0;
        usize at = 0;
        if (ty <= 3) {
            usize w = usize(1) << usize(ty);
            if (!take(s, u64(w), &mut at)) break;
            u64 v = le(t, at, w);
            // Signed, in the smallest width that holds the value.
            if (w < 8 && (v >> u64(8 * w - 1)) != 0) v = v | (0xffffffffffffffff << u64(8 * w));
            a = v;
        } else if (ty == 4 || ty == 5) {
            a = u64(ty - 4);
        } else if (ty == 6) {
            if (!take(s, 4, &mut at)) break;
            a = bitcast::<u64>(f64(bitcast::<f32>(u32(le(t, at, 4)))));
            b = 1;
        } else if (ty == 7) {
            if (!take(s, 8, &mut at)) break;
            a = le(t, at, 8);
        } else if (ty == 8) {
            u64 n = varint(s);
            if (!take(s, n, &mut at)) break;
            a = u64(at);
            b = n;
        } else if (ty == 9) {
        } else if (ty == 10) {
            if (!take(s, 4, &mut at)) break;
            a = le(t, at, 4);
            if (a >= no) { fail(s, at, "a reference to an object that does not exist"); break; }
        } else {
            fail(s, tp, "a value type other than 0 to 10");
            break;
        }
        r->vals.push(key);
        r->vals.push(u64(ty));
        r->vals.push(a);
        r->vals.push(b);
    }
    if (!s->bad && s->i != s->end) fail_here(s, "the values end before the classes");

    s->end = t.len;
    for (u64 k = 0; k < nc && !s->bad; k++) {
        usize start = s->i;
        u64 n = varint(s);
        u64 extra = varint(s);
        if (s->bad) break;
        if (extra != 0) { fail(s, start, "a class entry with extra numbers"); break; }
        usize at = 0;
        if (!take(s, n, &mut at)) break;
        if (n < 2 || t[at + usize(n) - 1] != 0) { fail(s, at, "a class name that is empty or does not end in NUL"); break; }
        if (!utf8(t.sub(at, at + usize(n) - 1))) { fail(s, at, "a class name that is not UTF-8"); break; }
        for (usize j = 0; j + 1 < usize(n); j++) {
            if (t[at + j] == 0) { fail(s, at, "a NUL inside a class name"); break; }
        }
        r->classes.push(u64(at));
        r->classes.push(n - 1);
    }
    if (!s->bad && s->i != t.len) fail_here(s, "bytes after the classes");
    if (s->bad) return false;

    // Each object's values are a run of the table; together the runs use
    // every value once (not necessarily in object order).
    Vec<u8, Heap> used = Vec::<u8, Heap>.with(Heap.new());
    for (u64 k = 0; k < nv; k++) used.push(0);
    for (u64 o = 0; o < no; o++) {
        u64 c = *r->objs.at(usize(3 * o));
        u64 first = *r->objs.at(usize(3 * o + 1));
        u64 n = *r->objs.at(usize(3 * o + 2));
        if (c >= nc) { fail(s, usize(oo), "an object of a class that does not exist"); return false; }
        if (first > nv || n > nv - first) { fail(s, usize(oo), "an object's values outside the value table"); return false; }
        for (u64 j = first; j < first + n; j++) {
            if (*used.at(usize(j)) != 0) { fail(s, usize(ov), "a value that belongs to two objects"); return false; }
            *used.at_mut(usize(j)) = 1;
        }
    }
    for (u64 k = 0; k < nv; k++) {
        if (*used.at(usize(k)) == 0) { fail(s, usize(ov), "a value that belongs to no object"); return false; }
    }
    return true;
}

constexpr u64 SHAPE_OBJECT = 0;
constexpr u64 SHAPE_STRING = 1;      // folded into a string value
constexpr u64 SHAPE_NUMBER = 2;      // folded into a number value
constexpr u64 SHAPE_COLLECTION = 3;
constexpr u64 SHAPE_DICTIONARY = 4;
constexpr u64 SHAPE_MUTABLE_STRING = 5;

// What object o is: folded into a value, a collection, or an ordinary
// object; refuses NSString, NSNumber and collection objects whose fields
// are not those NIBS.md describes.
u64 shape(In& s, const Raw& r, u64 o) {
    slice<const u8> t = s->t;
    u64 c = *r->objs.at(usize(3 * o));
    u64 first = *r->objs.at(usize(3 * o + 1));
    u64 n = *r->objs.at(usize(3 * o + 2));
    bool string = raw_class_is(r, t, c, "NSString");
    bool mstring = raw_class_is(r, t, c, "NSMutableString");
    if (string || mstring) {
        if (n != 1 || !raw_key_is(r, t, *r->vals.at(usize(4 * first)), "NS.bytes") || *r->vals.at(usize(4 * first + 1)) != 8) {
            fail(s, 50, "a string object that is not one NS.bytes");
            return SHAPE_OBJECT;
        }
        u64 a = *r->vals.at(usize(4 * first + 2));
        u64 len = *r->vals.at(usize(4 * first + 3));
        if (!utf8(raw_bytes(t, a, len))) { fail(s, usize(a), "a string that is not UTF-8"); return SHAPE_OBJECT; }
        return string ? SHAPE_STRING : SHAPE_MUTABLE_STRING;
    }
    if (raw_class_is(r, t, c, "NSNumber")) {
        u64 ty = n == 1 ? *r->vals.at(usize(4 * first + 1)) : 99;
        u64 k = n == 1 ? *r->vals.at(usize(4 * first)) : 0;
        bool fits = n == 1 && ((raw_key_is(r, t, k, "NS.intval") && ty <= 3) || (raw_key_is(r, t, k, "NS.dblval") && (ty == 6 || ty == 7)) ||
                               (raw_key_is(r, t, k, "NS.boolval") && (ty == 4 || ty == 5)));
        if (!fits) { fail(s, 50, "a number object that is not one NS.intval, NS.dblval or NS.boolval"); return SHAPE_OBJECT; }
        return SHAPE_NUMBER;
    }
    bool dict = raw_class_is(r, t, c, "NSDictionary") || raw_class_is(r, t, c, "NSMutableDictionary");
    bool coll = dict || raw_class_is(r, t, c, "NSArray") || raw_class_is(r, t, c, "NSMutableArray") || raw_class_is(r, t, c, "NSSet") ||
                raw_class_is(r, t, c, "NSMutableSet");
    u64 inlined = 0;
    u64 elements = 0;
    for (u64 j = first; j < first + n; j++) {
        u64 k = *r->vals.at(usize(4 * j));
        if (raw_key_is(r, t, k, "NSInlinedValue")) {
            if (*r->vals.at(usize(4 * j + 1)) != 5) { fail(s, 50, "NSInlinedValue that is not true"); return SHAPE_OBJECT; }
            inlined++;
        } else if (raw_key_is(r, t, k, "UINibEncoderEmptyKey")) {
            elements++;
        } else if (coll) {
            fail(s, 50, "a collection with a field other than its elements");
            return SHAPE_OBJECT;
        }
    }
    if (!coll) {
        if (inlined + elements != 0) { fail(s, 50, "elements in an object that is not a collection"); }
        return SHAPE_OBJECT;
    }
    if (inlined != 1) { fail(s, 50, "a collection without one NSInlinedValue"); return SHAPE_OBJECT; }
    if (dict && elements % 2 != 0) { fail(s, 50, "a dictionary with an odd number of elements"); return SHAPE_OBJECT; }
    return dict ? SHAPE_DICTIONARY : SHAPE_COLLECTION;
}

// Value j of the raw table as a graph value (kind, a, b); references to
// folded objects become their values.
void raw_value(const Raw& r, slice<const u8> t, Graph& g, const Vec<u64, Heap>& shapes, const Vec<u64, Heap>& index, u64 j,
               u64& kind, u64& a, u64& b) {
    u64 ty = *r->vals.at(usize(4 * j + 1));
    u64 va = *r->vals.at(usize(4 * j + 2));
    u64 vb = *r->vals.at(usize(4 * j + 3));
    if (ty <= 3) { *kind = V_INT; *a = va; *b = 0; return; }
    if (ty == 4 || ty == 5) { *kind = V_BOOL; *a = va; *b = 0; return; }
    if (ty == 6 || ty == 7) { *kind = V_REAL; *a = va; *b = vb; return; }
    if (ty == 8) { *kind = V_DATA; *a = add_bytes(g, raw_bytes(t, va, vb)); *b = vb; return; }
    if (ty == 9) { *kind = V_NIL; *a = 0; *b = 0; return; }
    // A reference.
    u64 sh = *shapes->at(usize(va));
    u64 first = *r->objs.at(usize(3 * va + 1));
    if (sh == SHAPE_STRING) {
        u64 sa = *r->vals.at(usize(4 * first + 2));
        u64 sl = *r->vals.at(usize(4 * first + 3));
        *kind = V_STRING;
        *a = add_bytes(g, raw_bytes(t, sa, sl));
        *b = sl;
        return;
    }
    if (sh == SHAPE_NUMBER) {
        raw_value(r, t, g, shapes, index, first, kind, a, b);
        return;
    }
    *kind = V_REF;
    *a = *index->at(usize(va));
    *b = 0;
}

void push_field(Graph& g, u64 key, u64 kind, u64 a, u64 b) {
    g->fields.push(key);
    g->fields.push(kind);
    g->fields.push(a);
    g->fields.push(b);
}

public Graph read_nibarchive(slice<const u8> t) {
    Graph g = empty_graph();
    g.container = CONTAINER_NIBARCHIVE;
    In s = In{.t = t, .i = 0, .end = 0, .bad = false, .bad_at = 0, .why = ""};
    Raw r = Raw{Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()),
                Vec::<u64, Heap>.with(Heap.new())};
    bool magic = t.len >= 10 && same_text(t.sub(0, 10), "NIBArchive");
    if (!magic) {
        fail(&mut s, 0, "not a NIBArchive file");
    } else if (read_tables(&mut s, &mut r)) {
        u64 no = u64(r.objs.len() / 3);
        Vec<u64, Heap> shapes = Vec::<u64, Heap>.with(Heap.new());
        Vec<u64, Heap> index = Vec::<u64, Heap>.with(Heap.new());
        u64 next = 0;
        for (u64 o = 0; o < no && !s.bad; o++) {
            u64 sh = shape(&mut s, &r, o);
            shapes.push(sh);
            if (sh == SHAPE_STRING || sh == SHAPE_NUMBER) {
                index.push(NO_OBJECT);
            } else {
                index.push(next);
                next++;
            }
        }
        if (!s.bad && *index.at(0) == NO_OBJECT) fail(&mut s, 50, "a string or number as the top object");
        // Names: the keys, then the classes, then the keyed archive's
        // names for collections.
        u64 nk = u64(r.keys.len() / 2);
        for (u64 k = 0; k < nk && !s.bad; k++) add_name(&mut g, raw_bytes(t, *r.keys.at(usize(2 * k)), *r.keys.at(usize(2 * k + 1))));
        u64 nc = u64(r.classes.len() / 2);
        for (u64 c = 0; c < nc && !s.bad; c++) add_name(&mut g, raw_bytes(t, *r.classes.at(usize(2 * c)), *r.classes.at(usize(2 * c + 1))));
        u64 n_objects = add_name(&mut g, bytes_of("NS.objects"));
        u64 n_keys = add_name(&mut g, bytes_of("NS.keys"));
        u64 n_string = add_name(&mut g, bytes_of("NS.string"));
        for (u64 o = 0; o < no && !s.bad; o++) {
            u64 sh = *shapes.at(usize(o));
            if (sh == SHAPE_STRING || sh == SHAPE_NUMBER) continue;
            u64 c = *r.objs.at(usize(3 * o));
            u64 first = *r.objs.at(usize(3 * o + 1));
            u64 n = *r.objs.at(usize(3 * o + 2));
            g.objs.push(nk + c);
            g.objs.push(u64(g.fields.len() / 4));
            if (sh == SHAPE_MUTABLE_STRING) {
                u64 sa = *r.vals.at(usize(4 * first + 2));
                u64 sl = *r.vals.at(usize(4 * first + 3));
                u64 sp = add_bytes(&mut g, raw_bytes(t, sa, sl));
                push_field(&mut g, n_string, V_STRING, sp, sl);
                g.objs.push(1);
            } else if (sh == SHAPE_COLLECTION || sh == SHAPE_DICTIONARY) {
                // The elements, in order; a dictionary's alternate key, value.
                Vec<u64, Heap> el = Vec::<u64, Heap>.with(Heap.new());
                for (u64 j = first; j < first + n; j++) {
                    if (raw_key_is(&r, t, *r.vals.at(usize(4 * j)), "UINibEncoderEmptyKey")) el.push(j);
                }
                if (sh == SHAPE_COLLECTION) {
                    u64 at = item_count(&g);
                    for (usize e = 0; e < el.len(); e++) push_item(&mut g, &r, t, &shapes, &index, *el.at(e));
                    push_field(&mut g, n_objects, V_LIST, at, u64(el.len()));
                    g.objs.push(1);
                } else {
                    u64 at_k = item_count(&g);
                    for (usize e = 0; e < el.len(); e = e + 2) push_item(&mut g, &r, t, &shapes, &index, *el.at(e));
                    u64 at_v = item_count(&g);
                    for (usize e = 1; e < el.len(); e = e + 2) push_item(&mut g, &r, t, &shapes, &index, *el.at(e));
                    push_field(&mut g, n_keys, V_LIST, at_k, u64(el.len() / 2));
                    push_field(&mut g, n_objects, V_LIST, at_v, u64(el.len() / 2));
                    g.objs.push(2);
                }
            } else {
                for (u64 j = first; j < first + n; j++) {
                    u64 kind = 0;
                    u64 a = 0;
                    u64 b = 0;
                    raw_value(&r, t, &mut g, &shapes, &index, j, &mut kind, &mut a, &mut b);
                    push_field(&mut g, *r.vals.at(usize(4 * j)), kind, a, b);
                }
                g.objs.push(n);
            }
        }
        g.root = 0;
    }
    g.ok = !s.bad;
    g.error_at = s.bad_at;
    unsafe { g.error = slice_from_raw(s.why.as_ptr(), s.why.len); }
    return g;
}
void push_item(Graph& g, const Raw& r, slice<const u8> t, const Vec<u64, Heap>& shapes, const Vec<u64, Heap>& index, u64 j) {
    u64 kind = 0;
    u64 a = 0;
    u64 b = 0;
    raw_value(r, t, g, shapes, index, j, &mut kind, &mut a, &mut b);
    g->items.push(kind);
    g->items.push(a);
    g->items.push(b);
}

slice<const u8> bytes_of(str s) { unsafe { return slice_from_raw(s.as_ptr(), s.len); } }

// ---- the keyed archive container (docs/NIBS.md §2) ------------------------------------------------

struct K {
    u64 objects;              // the $objects array
    Vec<u64, Heap> index;     // $objects entry -> graph object + 1, or 0
    Vec<u64, Heap> keymemo;   // plist node -> name + 1, or 0
    bool bad;
    usize bad_at;             // the $objects entry
    str<'static> why;
}
void kfail(K& k, u64 at, str<'static> why) {
    if (k->bad) return;
    k->bad = true;
    k->bad_at = usize(at);
    k->why = why;
}
bool node_is(const plist.Doc& d, u64 n, str want) { return plist.kind(d, n) == plist.T_STRING && same_text(plist.bytes(d, n), want); }

// The name for string node n (keys and class names), made once.
u64 key_name(K& k, const plist.Doc& d, Graph& g, u64 n) {
    u64 m = *k->keymemo.at(usize(n));
    if (m != 0) return m - 1;
    u64 v = add_name(g, plist.bytes(d, n));
    *k->keymemo.at_mut(usize(n)) = v + 1;
    return v;
}

// Property-list node n (a field's value or a list element) as a graph value.
void kvalue(K& k, const plist.Doc& d, Graph& g, u64 at, u64 n, bool in_list, u64& kind, u64& a, u64& b) {
    u64 t = plist.kind(d, n);
    *kind = V_NIL;
    *a = 0;
    *b = 0;
    if (t == plist.T_UID) {
        u64 u = plist.uid(d, n);
        u64 count = plist.count(d, k->objects);
        if (u >= count) { kfail(k, at, "a reference to an object that does not exist"); return; }
        if (u == 0) return;   // $null
        u64 e = plist.element(d, k->objects, u);
        u64 et = plist.kind(d, e);
        if (et == plist.T_DICT) {
            u64 o = *k->index.at(usize(u));
            if (o == 0) { kfail(k, at, "a reference to a class description"); return; }
            *kind = V_REF;
            *a = o - 1;
            return;
        }
        if (et == plist.T_ARRAY || et == plist.T_UID || et == plist.T_DATE) { kfail(k, at, "a reference to an entry that is not an object or a value"); return; }
        kvalue(k, d, g, u, e, in_list, kind, a, b);
        return;
    }
    if (t == plist.T_STRING) {
        slice<const u8> s = plist.bytes(d, n);
        *kind = V_STRING;
        *a = add_bytes(g, s);
        *b = u64(s.len);
    } else if (t == plist.T_DATA) {
        slice<const u8> s = plist.bytes(d, n);
        *kind = V_DATA;
        *a = add_bytes(g, s);
        *b = u64(s.len);
    } else if (t == plist.T_INTEGER) {
        if (plist.unsigned_big(d, n)) { kfail(k, at, "an integer above the 64-bit signed range"); return; }
        *kind = V_INT;
        *a = plist.word(d, n, 1);
    } else if (t == plist.T_REAL) {
        *kind = V_REAL;
        *a = plist.word(d, n, 1);
    } else if (t == plist.T_TRUE || t == plist.T_FALSE) {
        *kind = V_BOOL;
        *a = t == plist.T_TRUE ? 1 : 0;
    } else if (t == plist.T_ARRAY && !in_list) {
        u64 c = plist.count(d, n);
        Vec<u64, Heap> tmp = Vec::<u64, Heap>.with(Heap.new());
        for (u64 i = 0; i < c && !k->bad; i++) {
            u64 ik = 0;
            u64 ia = 0;
            u64 ib = 0;
            kvalue(k, d, g, at, plist.element(d, n, i), true, &mut ik, &mut ia, &mut ib);
            tmp.push(ik);
            tmp.push(ia);
            tmp.push(ib);
        }
        u64 first = item_count(g);
        for (usize i = 0; i < tmp.len(); i++) g->items.push(*tmp.at(i));
        *kind = V_LIST;
        *a = first;
        *b = c;
    } else {
        kfail(k, at, in_list ? "a list inside a list, a dictionary or a date" : "a dictionary or a date as a value");
    }
}

// The fields of dictionary node n (an object, or $top) appended to the
// graph; skips $class. Their number.
u64 kfields(K& k, const plist.Doc& d, Graph& g, u64 at, u64 n) {
    u64 c = plist.count(d, n);
    u64 added = 0;
    for (u64 i = 0; i < c && !k->bad; i++) {
        u64 key = plist.key_at(d, n, i);
        if (plist.kind(d, key) != plist.T_STRING) { kfail(k, at, "a key that is not a string"); return added; }
        if (node_is(d, key, "$class")) continue;
        u64 kind = 0;
        u64 a = 0;
        u64 b = 0;
        kvalue(k, d, g, at, plist.value_at(d, n, i), false, &mut kind, &mut a, &mut b);
        if (k->bad) return added;
        u64 kn = key_name(k, d, g, key);
        push_field(g, kn, kind, a, b);
        added++;
    }
    return added;
}

// The class name of object entry e, or none (failing).
optional<u64> kclass(K& k, const plist.Doc& d, u64 at, u64 e) {
    optional<u64> cl = plist.lookup(d, e, "$class");
    if (cl.is_none()) return none;
    u64 cu = cl.unwrap();
    if (plist.kind(d, cu) != plist.T_UID || plist.uid(d, cu) == 0 || plist.uid(d, cu) >= plist.count(d, k->objects)) {
        kfail(k, at, "a $class that is not a reference to a class description");
        return none;
    }
    u64 desc = plist.element(d, k->objects, plist.uid(d, cu));
    optional<u64> nm = plist.lookup(d, desc, "$classname");
    if (nm.is_none() || plist.kind(d, nm.unwrap()) != plist.T_STRING || plist.bytes(d, nm.unwrap()).len == 0) {
        kfail(k, at, "a class description without a $classname");
        return none;
    }
    return some(nm.unwrap());
}

public Graph read_keyed(slice<const u8> t) {
    Graph g = empty_graph();
    g.container = CONTAINER_KEYED;
    u32 format = 0;
    plist.Doc d = plist.read(t, &mut format);
    if (!d.ok) {
        g.error_at = d.error_at;
        unsafe { g.error = slice_from_raw(d.error.as_ptr(), d.error.len); }
        return g;
    }
    K k = K{.objects = 0, .index = Vec::<u64, Heap>.with(Heap.new()), .keymemo = Vec::<u64, Heap>.with(Heap.new()), .bad = false,
            .bad_at = 0, .why = ""};
    u64 root = d.root;
    optional<u64> archiver = plist.lookup(&d, root, "$archiver");
    optional<u64> version = plist.lookup(&d, root, "$version");
    optional<u64> top = plist.lookup(&d, root, "$top");
    optional<u64> objects = plist.lookup(&d, root, "$objects");
    if (plist.kind(&d, root) != plist.T_DICT || archiver.is_none() || !node_is(&d, archiver.unwrap(), "NSKeyedArchiver")) {
        kfail(&mut k, 0, "not a keyed archive (no $archiver NSKeyedArchiver)");
    } else if (version.is_none() || plist.kind(&d, version.unwrap()) != plist.T_INTEGER || plist.integer(&d, version.unwrap()) != 100000) {
        kfail(&mut k, 0, "a keyed archive whose $version is not 100000");
    } else if (top.is_none() || plist.kind(&d, top.unwrap()) != plist.T_DICT || objects.is_none() ||
               plist.kind(&d, objects.unwrap()) != plist.T_ARRAY || plist.count(&d, objects.unwrap()) == 0) {
        kfail(&mut k, 0, "a keyed archive without $top or $objects");
    } else {
        k.objects = objects.unwrap();
        u64 count = plist.count(&d, k.objects);
        if (!node_is(&d, plist.element(&d, k.objects, 0), "$null")) kfail(&mut k, 0, "a keyed archive whose first object is not $null");
        usize nn = d.nodes.len() / 4;
        for (usize i = 0; i < nn; i++) k.keymemo.push(0);
        // Objects: the root (made from $top), then every entry with a $class.
        Vec<u64, Heap> cls = Vec::<u64, Heap>.with(Heap.new());
        u64 next = 1;
        for (u64 u = 0; u < count && !k.bad; u++) {
            u64 e = plist.element(&d, k.objects, u);
            if (plist.kind(&d, e) == plist.T_DICT && plist.lookup(&d, e, "$class").is_some()) {
                optional<u64> c = kclass(&mut k, &d, u, e);
                if (c.is_none()) break;
                cls.push(c.unwrap());
                k.index.push(next + 1);
                next++;
            } else {
                k.index.push(0);
            }
        }
        if (!k.bad) {
            u64 nsobject = add_name(&mut g, bytes_of("NSObject"));
            g.objs.push(nsobject);
            g.objs.push(0);
            g.objs.push(0);
            // The objects' slots, filled in order below.
            usize ci = 0;
            for (u64 u = 0; u < count && !k.bad; u++) {
                if (*k.index.at(usize(u)) == 0) continue;
                u64 e = plist.element(&d, k.objects, u);
                u64 cn = key_name(&mut k, &d, &mut g, *cls.at(ci));
                g.objs.push(cn);
                ci++;
                g.objs.push(u64(g.fields.len() / 4));
                u64 n = kfields(&mut k, &d, &mut g, u, e);
                g.objs.push(n);
            }
            if (!k.bad) {
                *g.objs.at_mut(1) = u64(g.fields.len() / 4);
                u64 n = kfields(&mut k, &d, &mut g, 0, top.unwrap());
                *g.objs.at_mut(2) = n;
            }
        }
    }
    g.root = 0;
    g.ok = !k.bad;
    g.error_at = k.bad_at;
    unsafe { g.error = slice_from_raw(k.why.as_ptr(), k.why.len); }
    return g;
}

// Either container, by its first bytes.
public Graph read(slice<const u8> t) {
    if (t.len >= 10 && same_text(t.sub(0, 10), "NIBArchive")) return read_nibarchive(t);
    return read_keyed(t);
}

// ---- a nib directory (docs/NIBS.md §1) --------------------------------------------------------------

// Which of a nib directory's files to read for macOS version
// major.minor (Quasar reports 11.6): the keyedobjects-NNNNNN.nib with the
// highest NNNNNN not above the version, else keyedobjects.nib; none when
// neither is there. Other names are ignored.
public optional<usize> choose(slice<const str> names, u32 major, u32 minor) {
    u64 want = u64(major) * 10000 + u64(minor) * 100 + 99;
    optional<usize> best = none;
    u64 best_v = 0;
    optional<usize> plain = none;
    for (usize i = 0; i < names.len; i++) {
        str n = names[i];
        if (same_text(bytes_of(n), "keyedobjects.nib")) {
            plain = some(i);
            continue;
        }
        // keyedobjects-NNNNNN.nib: 13 + 6 + 4 bytes.
        if (n.len != 23 || !same_text(bytes_of(n).sub(0, 13), "keyedobjects-") || !same_text(bytes_of(n).sub(19, 23), ".nib")) continue;
        u64 v = 0;
        bool digits = true;
        for (usize j = 13; j < 19; j++) {
            u8 c = n[j];
            if (c < u8('0') || c > u8('9')) digits = false;
            v = v * 10 + u64(c - u8('0'));
        }
        if (!digits || v > want) continue;
        if (best.is_none() || v > best_v) {
            best = some(i);
            best_v = v;
        }
    }
    if (best.is_some()) return best;
    return plain;
}

// ---- writing NIBArchive files ----------------------------------------------------------------------

// Graph g as a NIBArchive file, the inverse of read_nibarchive: string
// values become NSString objects (one per place), numbers NSNumber
// objects, a collection's NS.objects (and a dictionary's NS.keys) its
// elements, a NSMutableString's NS.string its NS.bytes. Reading the file
// gives g's graph again, up to object order. Used by the validation
// checker (tests/validate/nibcheck.nc) and to make test nibs.
struct Out {
    Vec<u8, Heap> objs;
    Vec<u8, Heap> vals;
    Vec<u64, Heap> keys;      // graph name -> key index + 1
    Vec<u64, Heap> key_names; // key index -> graph name
    Vec<u64, Heap> classes;   // graph name -> class index + 1
    Vec<u64, Heap> class_names;
    Vec<u64, Heap> extra;     // the extra objects' classes, values (written after the graph's)
    u64 n_objects;
    u64 n_values;
    u64 n_string_class;
    u64 n_number_class;
    u64 n_bytes;
    u64 n_intval;
    u64 n_dblval;
    u64 n_boolval;
    u64 n_inlined;
    u64 n_element;
}
void put_varint(Vec<u8, Heap>& out, u64 v) {
    u64 x = v;
    while (x >= 0x80) {
        out->push(u8(x & 0x7f));
        x = x >> 7;
    }
    out->push(u8(x | 0x80));
}
void put_le(Vec<u8, Heap>& out, u64 v, usize n) {
    for (usize k = 0; k < n; k++) out->push(u8((v >> u64(8 * k)) & 0xff));
}
u64 out_key(Out& o, u64 name) {
    u64 m = *o->keys.at(usize(name));
    if (m != 0) return m - 1;
    o->key_names.push(name);
    u64 k = u64(o->key_names.len()) - 1;
    *o->keys.at_mut(usize(name)) = k + 1;
    return k;
}
u64 out_class(Out& o, u64 name) {
    u64 m = *o->classes.at(usize(name));
    if (m != 0) return m - 1;
    o->class_names.push(name);
    u64 c = u64(o->class_names.len()) - 1;
    *o->classes.at_mut(usize(name)) = c + 1;
    return c;
}
// One value (kind, a, b) under key k. A string or a number becomes a
// reference to an object of its own, written after the graph's.
void out_value(Out& o, const Graph& g, u64 k, u64 kind, u64 a, u64 b) {
    put_varint(&mut o->vals, k);
    o->n_values++;
    if (kind == V_NIL) { o->vals.push(9); return; }
    if (kind == V_BOOL) { o->vals.push(a != 0 ? 5 : 4); return; }
    if (kind == V_INT) { out_int(&mut o->vals, a); return; }
    if (kind == V_REAL) {
        if (b == 1) {
            o->vals.push(6);
            put_le(&mut o->vals, u64(bitcast::<u32>(f32(bitcast::<f64>(a)))), 4);
        } else {
            o->vals.push(7);
            put_le(&mut o->vals, a, 8);
        }
        return;
    }
    if (kind == V_DATA) {
        o->vals.push(8);
        put_varint(&mut o->vals, b);
        slice<const u8> d = pool_bytes(g, a, b);
        for (usize i = 0; i < d.len; i++) o->vals.push(d[i]);
        return;
    }
    if (kind == V_REF) {
        o->vals.push(10);
        put_le(&mut o->vals, a, 4);
        return;
    }
    // A string or a number: a reference to a new object, written later.
    o->vals.push(10);
    put_le(&mut o->vals, o->n_objects + u64(o->extra.len() / 4), 4);
    o->extra.push(kind);
    o->extra.push(a);
    o->extra.push(b);
    o->extra.push(0);
}
void out_int(Vec<u8, Heap>& out, u64 bits) {
    i64 v = bits < 0x8000000000000000 ? i64(bits) : -i64(~bits) - 1;
    if (v >= -128 && v <= 127) { out->push(0); put_le(out, bits, 1); }
    else if (v >= -32768 && v <= 32767) { out->push(1); put_le(out, bits, 2); }
    else if (v >= -2147483648 && v <= 2147483647) { out->push(2); put_le(out, bits, 4); }
    else { out->push(3); put_le(out, bits, 8); }
}
bool is_collection(const Graph& g, u64 o) {
    return is_class(g, o, "NSArray") || is_class(g, o, "NSMutableArray") || is_class(g, o, "NSSet") || is_class(g, o, "NSMutableSet") ||
           is_class(g, o, "NSDictionary") || is_class(g, o, "NSMutableDictionary");
}

// Whether g can be written: a collection has just NS.objects (and, for a
// dictionary, NS.keys of the same length) as lists, a NSMutableString
// just NS.string. (Graphs read from either container can.)
public bool writable(const Graph& g) {
    u64 n = object_count(g);
    for (u64 o = 0; o < n; o++) {
        if (is_collection(g, o)) {
            bool dict = is_class(g, o, "NSDictionary") || is_class(g, o, "NSMutableDictionary");
            optional<u64> vs = find(g, o, "NS.objects");
            if (vs.is_none() || field_word(g, vs.unwrap(), 1) != V_LIST || field_count(g, o) != (dict ? 2 : 1)) return false;
            if (dict) {
                optional<u64> ks = find(g, o, "NS.keys");
                if (ks.is_none() || field_word(g, ks.unwrap(), 1) != V_LIST || field_word(g, ks.unwrap(), 3) != field_word(g, vs.unwrap(), 3)) return false;
            }
        } else if (is_class(g, o, "NSMutableString")) {
            optional<u64> sv = find(g, o, "NS.string");
            if (field_count(g, o) != 1 || sv.is_none() || field_word(g, sv.unwrap(), 1) != V_STRING) return false;
        } else {
            for (u64 i = 0; i < field_count(g, o); i++) {
                if (field_word(g, field_of(g, o, i), 1) == V_LIST) return false;
            }
        }
    }
    return n > 0 && g->root == 0;
}

public bool write_nibarchive(const Graph& g, Vec<u8, Heap>& file) {
    if (!writable(g)) return false;
    Out o = Out{Vec::<u8, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()),
                Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new()), object_count(g), 0, 0, 0, 0, 0, 0,
                0, 0, 0};
    // Names the writer adds, looked up or appended in a copy of g's names.
    Graph names = empty_graph();
    usize gn = g->names.len() / 2;
    for (usize i = 0; i < gn; i++) add_name(&mut names, name(g, u64(i)));
    o.n_string_class = add_name(&mut names, bytes_of("NSString"));
    o.n_number_class = add_name(&mut names, bytes_of("NSNumber"));
    o.n_bytes = add_name(&mut names, bytes_of("NS.bytes"));
    o.n_intval = add_name(&mut names, bytes_of("NS.intval"));
    o.n_dblval = add_name(&mut names, bytes_of("NS.dblval"));
    o.n_boolval = add_name(&mut names, bytes_of("NS.boolval"));
    o.n_inlined = add_name(&mut names, bytes_of("NSInlinedValue"));
    o.n_element = add_name(&mut names, bytes_of("UINibEncoderEmptyKey"));
    usize nn = names.names.len() / 2;
    for (usize i = 0; i < nn; i++) {
        o.keys.push(0);
        o.classes.push(0);
    }
    u64 n = object_count(g);
    for (u64 ob = 0; ob < n; ob++) {
        u64 first_value = o.n_values;
        u64 cls = out_class(&mut o, *g->objs.at(usize(3 * ob)));
        if (is_collection(g, ob)) {
            bool dict = is_class(g, ob, "NSDictionary") || is_class(g, ob, "NSMutableDictionary");
            u64 vs = find(g, ob, "NS.objects").unwrap();
            u64 count = field_word(g, vs, 3);
            u64 vf = field_word(g, vs, 2);
            u64 kf = dict ? field_word(g, find(g, ob, "NS.keys").unwrap(), 2) : 0;
            u64 n_in = o.n_inlined;
            u64 ki = out_key(&mut o, n_in);
            put_varint(&mut o.vals, ki);
            o.vals.push(5);
            o.n_values++;
            u64 n_el = o.n_element;
            u64 ke = out_key(&mut o, n_el);
            for (u64 i = 0; i < count; i++) {
                if (dict) out_value(&mut o, g, ke, item_word(g, kf + i, 0), item_word(g, kf + i, 1), item_word(g, kf + i, 2));
                out_value(&mut o, g, ke, item_word(g, vf + i, 0), item_word(g, vf + i, 1), item_word(g, vf + i, 2));
            }
        } else if (is_class(g, ob, "NSMutableString")) {
            u64 f = field_of(g, ob, 0);
            u64 n_by = o.n_bytes;
            u64 kb = out_key(&mut o, n_by);
            out_value(&mut o, g, kb, V_DATA, field_word(g, f, 2), field_word(g, f, 3));
        } else {
            for (u64 i = 0; i < field_count(g, ob); i++) {
                u64 f = field_of(g, ob, i);
                u64 k = out_key(&mut o, field_word(g, f, 0));
                out_value(&mut o, g, k, field_word(g, f, 1), field_word(g, f, 2), field_word(g, f, 3));
            }
        }
        put_varint(&mut o.objs, cls);
        put_varint(&mut o.objs, first_value);
        put_varint(&mut o.objs, o.n_values - first_value);
    }
    // The strings' and numbers' objects, one value each.
    usize ne = o.extra.len() / 4;
    for (usize e = 0; e < ne; e++) {
        u64 kind = *o.extra.at(4 * e);
        u64 a = *o.extra.at(4 * e + 1);
        u64 b = *o.extra.at(4 * e + 2);
        u64 first_value = o.n_values;
        u64 cn = kind == V_STRING ? o.n_string_class : o.n_number_class;
        u64 cls = out_class(&mut o, cn);
        u64 k = 0;
        if (kind == V_STRING) {
            u64 n_by = o.n_bytes;
            k = out_key(&mut o, n_by);
            out_value(&mut o, g, k, V_DATA, a, b);
        } else {
            u64 n_num = kind == V_INT ? o.n_intval : (kind == V_REAL ? o.n_dblval : o.n_boolval);
            k = out_key(&mut o, n_num);
            out_value(&mut o, g, k, kind, a, b);
        }
        put_varint(&mut o.objs, cls);
        put_varint(&mut o.objs, first_value);
        put_varint(&mut o.objs, 1);
    }
    // Keys and classes.
    Vec<u8, Heap> keys = Vec::<u8, Heap>.with(Heap.new());
    for (usize i = 0; i < o.key_names.len(); i++) {
        slice<const u8> kn = name(&names, *o.key_names.at(i));
        put_varint(&mut keys, u64(kn.len));
        for (usize j = 0; j < kn.len; j++) keys.push(kn[j]);
    }
    Vec<u8, Heap> classes = Vec::<u8, Heap>.with(Heap.new());
    for (usize i = 0; i < o.class_names.len(); i++) {
        slice<const u8> cn = name(&names, *o.class_names.at(i));
        put_varint(&mut classes, u64(cn.len + 1));
        put_varint(&mut classes, 0);
        for (usize j = 0; j < cn.len; j++) classes.push(cn[j]);
        classes.push(0);
    }
    slice<const u8> magic = bytes_of("NIBArchive");
    for (usize i = 0; i < 10; i++) file->push(magic[i]);
    put_le(file, 1, 4);
    put_le(file, 10, 4);
    u64 oo = 50;
    u64 ok = oo + u64(o.objs.len());
    u64 ov = ok + u64(keys.len());
    u64 oc = ov + u64(o.vals.len());
    put_le(file, n + u64(ne), 4);
    put_le(file, oo, 4);
    put_le(file, u64(o.key_names.len()), 4);
    put_le(file, ok, 4);
    put_le(file, o.n_values, 4);
    put_le(file, ov, 4);
    put_le(file, u64(o.class_names.len()), 4);
    put_le(file, oc, 4);
    for (usize i = 0; i < o.objs.len(); i++) file->push(*o.objs.at(i));
    for (usize i = 0; i < keys.len(); i++) file->push(*keys.at(i));
    for (usize i = 0; i < o.vals.len(); i++) file->push(*o.vals.at(i));
    for (usize i = 0; i < classes.len(); i++) file->push(*classes.at(i));
    return true;
}
