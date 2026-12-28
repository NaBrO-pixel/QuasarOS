// Unit tests of emulator.support.nib (docs/APPKIT.md A9b, docs/NIBS.md):
// NIBArchive files written here byte by byte, keyed archives written with
// support/plist.nc, both read into the graph; each damage NIBS.md names
// refused with its reason. The studied applications' nibs are read by
// tests/appkit/nibs/run.sh.
@mode(controlled) module test_nib;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.support.nib;
import emulator.support.plist;
import emulator.tests.support.check;

slice<const u8> b(str s) { unsafe { return slice_from_raw(s.as_ptr(), s.len); } }
bool eq(slice<const u8> x, str y) {
    if (x.len != y.len) return false;
    for (usize i = 0; i < x.len; i++) {
        if (x[i] != y[i]) return false;
    }
    return true;
}

// ---- writing NIBArchive files -------------------------------------------------------------------

struct W {
    Vec<u8, Heap> objs;
    Vec<u8, Heap> keys;
    Vec<u8, Heap> vals;
    Vec<u8, Heap> classes;
    u32 no;
    u32 nk;
    u32 nv;
    u32 nc;
    u32 next_value;   // the next value's index, for object runs
}
W w_new() {
    return W{Vec::<u8, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()),
             Vec::<u8, Heap>.with(Heap.new()), 0, 0, 0, 0, 0};
}
void varint(Vec<u8, Heap>& out, u64 v) {
    u64 x = v;
    while (x >= 0x80) {
        out->push(u8(x & 0x7f));
        x = x >> 7;
    }
    out->push(u8(x | 0x80));
}
void le(Vec<u8, Heap>& out, u64 v, usize n) {
    for (usize k = 0; k < n; k++) out->push(u8((v >> u64(8 * k)) & 0xff));
}
u32 key(W& w, str k) {
    varint(&mut w->keys, u64(k.len));
    for (usize i = 0; i < k.len; i++) w->keys.push(k[i]);
    w->nk++;
    return w->nk - 1;
}
u32 class(W& w, str c) {
    varint(&mut w->classes, u64(c.len + 1));
    varint(&mut w->classes, 0);
    for (usize i = 0; i < c.len; i++) w->classes.push(c[i]);
    w->classes.push(0);
    w->nc++;
    return w->nc - 1;
}
// An object of class c whose n values are the next ones written.
void object(W& w, u32 c, u32 n) {
    varint(&mut w->objs, u64(c));
    varint(&mut w->objs, u64(w->next_value));
    varint(&mut w->objs, u64(n));
    w->next_value = w->next_value + n;
    w->no++;
}
void val_head(W& w, u32 k, u8 ty) {
    varint(&mut w->vals, u64(k));
    w->vals.push(ty);
    w->nv++;
}
void v_int(W& w, u32 k, i64 v) {
    // The smallest signed width.
    u8 ty = 3;
    usize n = 8;
    if (v >= -128 && v <= 127) { ty = 0; n = 1; } else if (v >= -32768 && v <= 32767) { ty = 1; n = 2; }
    else if (v >= -2147483648 && v <= 2147483647) { ty = 2; n = 4; }
    val_head(w, k, ty);
    u64 bits = v >= 0 ? u64(v) : ~u64(-(v + 1));
    le(&mut w->vals, bits, n);
}
void v_bool(W& w, u32 k, bool v) { val_head(w, k, v ? 5 : 4); }
void v_double(W& w, u32 k, f64 v) {
    val_head(w, k, 7);
    le(&mut w->vals, bitcast::<u64>(v), 8);
}
void v_float(W& w, u32 k, f32 v) {
    val_head(w, k, 6);
    le(&mut w->vals, u64(bitcast::<u32>(v)), 4);
}
void v_data(W& w, u32 k, str d) {
    val_head(w, k, 8);
    varint(&mut w->vals, u64(d.len));
    for (usize i = 0; i < d.len; i++) w->vals.push(d[i]);
}
void v_nil(W& w, u32 k) { val_head(w, k, 9); }
void v_ref(W& w, u32 k, u32 o) {
    val_head(w, k, 10);
    le(&mut w->vals, u64(o), 4);
}
Vec<u8, Heap> finish(const W& w) {
    Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
    slice<const u8> m = b("NIBArchive");
    for (usize i = 0; i < 10; i++) out.push(m[i]);
    le(&mut out, 1, 4);
    le(&mut out, 10, 4);
    u64 oo = 50;
    u64 ok = oo + u64(w->objs.len());
    u64 ov = ok + u64(w->keys.len());
    u64 oc = ov + u64(w->vals.len());
    le(&mut out, u64(w->no), 4);
    le(&mut out, oo, 4);
    le(&mut out, u64(w->nk), 4);
    le(&mut out, ok, 4);
    le(&mut out, u64(w->nv), 4);
    le(&mut out, ov, 4);
    le(&mut out, u64(w->nc), 4);
    le(&mut out, oc, 4);
    for (usize i = 0; i < w->objs.len(); i++) out.push(*w->objs.at(i));
    for (usize i = 0; i < w->keys.len(); i++) out.push(*w->keys.at(i));
    for (usize i = 0; i < w->vals.len(); i++) out.push(*w->vals.at(i));
    for (usize i = 0; i < w->classes.len(); i++) out.push(*w->classes.at(i));
    return out;
}

// A small window nib, as NIBS.md §3–§4 describe them:
// #0 NSObject { IB.objectdata -> #1, IB.systemFontUpdateVersion = 1 }
// #1 NSIBObjectData { NSRoot -> #2, NSConnections -> #4 }
// #2 NSCustomObject { NSClassName -> #3 }
// #3 NSString "NSApplication"
// #4 NSMutableArray [#5, #6]
// #5 NSNibOutletConnector { NSSource -> #2, NSDestination -> #7, NSLabel -> #8 }
// #6 NSNumber 42
// #7 NSWindowTemplate { NSWindowTitle -> #9, NSWindowStyleMask = 15, NSMinSize = 2.5 (f32), NSMaxValue = -1.5,
//                        NSWindowBacking = -1, NSWTFlags = 300000, NSHidden = false, NSFrameAutosaveName = nil,
//                        NSDict -> #10, NSData = "\x00\x01" }
// #8 NSString "delegate"
// #9 NSMutableString "Caf\xc3\xa9"
// #10 NSDictionary { "k" -> #11 }
// #11 NSNumber true
Vec<u8, Heap> sample() {
    W w = w_new();
    u32 c_obj = class(&mut w, "NSObject");
    u32 c_data = class(&mut w, "NSIBObjectData");
    u32 c_custom = class(&mut w, "NSCustomObject");
    u32 c_str = class(&mut w, "NSString");
    u32 c_marr = class(&mut w, "NSMutableArray");
    u32 c_out = class(&mut w, "NSNibOutletConnector");
    u32 c_num = class(&mut w, "NSNumber");
    u32 c_win = class(&mut w, "NSWindowTemplate");
    u32 c_mstr = class(&mut w, "NSMutableString");
    u32 c_dict = class(&mut w, "NSDictionary");
    u32 k_od = key(&mut w, "IB.objectdata");
    u32 k_sf = key(&mut w, "IB.systemFontUpdateVersion");
    u32 k_root = key(&mut w, "NSRoot");
    u32 k_conn = key(&mut w, "NSConnections");
    u32 k_cn = key(&mut w, "NSClassName");
    u32 k_bytes = key(&mut w, "NS.bytes");
    u32 k_in = key(&mut w, "NSInlinedValue");
    u32 k_el = key(&mut w, "UINibEncoderEmptyKey");
    u32 k_src = key(&mut w, "NSSource");
    u32 k_dst = key(&mut w, "NSDestination");
    u32 k_lab = key(&mut w, "NSLabel");
    u32 k_int = key(&mut w, "NS.intval");
    u32 k_bool = key(&mut w, "NS.boolval");
    u32 k_title = key(&mut w, "NSWindowTitle");
    u32 k_mask = key(&mut w, "NSWindowStyleMask");
    u32 k_min = key(&mut w, "NSMinSize");
    u32 k_max = key(&mut w, "NSMaxValue");
    u32 k_back = key(&mut w, "NSWindowBacking");
    u32 k_wt = key(&mut w, "NSWTFlags");
    u32 k_hid = key(&mut w, "NSHidden");
    u32 k_auto = key(&mut w, "NSFrameAutosaveName");
    u32 k_dict = key(&mut w, "NSDict");
    u32 k_dat = key(&mut w, "NSData");

    object(&mut w, c_obj, 2);
    v_ref(&mut w, k_od, 1);
    v_int(&mut w, k_sf, 1);
    object(&mut w, c_data, 2);
    v_ref(&mut w, k_root, 2);
    v_ref(&mut w, k_conn, 4);
    object(&mut w, c_custom, 1);
    v_ref(&mut w, k_cn, 3);
    object(&mut w, c_str, 1);
    v_data(&mut w, k_bytes, "NSApplication");
    object(&mut w, c_marr, 3);
    v_bool(&mut w, k_in, true);
    v_ref(&mut w, k_el, 5);
    v_ref(&mut w, k_el, 6);
    object(&mut w, c_out, 3);
    v_ref(&mut w, k_src, 2);
    v_ref(&mut w, k_dst, 7);
    v_ref(&mut w, k_lab, 8);
    object(&mut w, c_num, 1);
    v_int(&mut w, k_int, 42);
    object(&mut w, c_win, 10);
    v_ref(&mut w, k_title, 9);
    v_int(&mut w, k_mask, 15);
    v_float(&mut w, k_min, 2.5);
    v_double(&mut w, k_max, -1.5);
    v_int(&mut w, k_back, -1);
    v_int(&mut w, k_wt, 300000);
    v_bool(&mut w, k_hid, false);
    v_nil(&mut w, k_auto);
    v_ref(&mut w, k_dict, 10);
    v_data(&mut w, k_dat, "\x00\x01");
    object(&mut w, c_str, 1);
    v_data(&mut w, k_bytes, "delegate");
    object(&mut w, c_mstr, 1);
    v_data(&mut w, k_bytes, "Caf\xc3\xa9");
    object(&mut w, c_dict, 3);
    v_bool(&mut w, k_in, true);
    v_ref(&mut w, k_el, 3);
    v_ref(&mut w, k_el, 11);
    object(&mut w, c_num, 1);
    v_bool(&mut w, k_bool, true);
    return finish(&w);
}

// ---- checking a graph -----------------------------------------------------------------------------

// The object field key refers to, or a huge number.
u64 ref_of(const nib.Graph& g, u64 o, str k) {
    optional<u64> f = nib.find(g, o, k);
    if (f.is_none() || nib.field_word(g, f.unwrap(), 1) != nib.V_REF) return 0xffffffff;
    return nib.field_word(g, f.unwrap(), 2);
}
bool field_is(const nib.Graph& g, u64 o, str k, u64 kind, u64 a) {
    optional<u64> f = nib.find(g, o, k);
    return f.is_some() && nib.field_word(g, f.unwrap(), 1) == kind && nib.field_word(g, f.unwrap(), 2) == a;
}
bool string_is(const nib.Graph& g, u64 o, str k, str want) {
    optional<u64> f = nib.find(g, o, k);
    if (f.is_none() || nib.field_word(g, f.unwrap(), 1) != nib.V_STRING) return false;
    return eq(nib.pool_bytes(g, nib.field_word(g, f.unwrap(), 2), nib.field_word(g, f.unwrap(), 3)), want);
}
bool item_string_is(const nib.Graph& g, u64 i, str want) {
    return nib.item_word(g, i, 0) == nib.V_STRING && eq(nib.pool_bytes(g, nib.item_word(g, i, 1), nib.item_word(g, i, 2)), want);
}
u64 i64_bits(i64 v) { return v >= 0 ? u64(v) : ~u64(-(v + 1)); }

// The graph of sample(), whichever container it came from.
void check_sample(const nib.Graph& g, str what) {
    check.that(g->ok, what);
    if (!g->ok) return;
    u64 root = g->root;
    check.that(nib.is_class(g, root, "NSObject"), "the root is an NSObject");
    check.that(field_is(g, root, "IB.systemFontUpdateVersion", nib.V_INT, 1), "IB.systemFontUpdateVersion");
    u64 od = ref_of(g, root, "IB.objectdata");
    check.that(od < nib.object_count(g) && nib.is_class(g, od, "NSIBObjectData"), "IB.objectdata is the NSIBObjectData");
    if (od >= nib.object_count(g)) return;
    u64 owner = ref_of(g, od, "NSRoot");
    check.that(owner < nib.object_count(g) && nib.is_class(g, owner, "NSCustomObject"), "NSRoot is the custom object");
    check.that(string_is(g, owner, "NSClassName", "NSApplication"), "an NSString folded into a string value");
    u64 conn = ref_of(g, od, "NSConnections");
    check.that(conn < nib.object_count(g) && nib.is_class(g, conn, "NSMutableArray"), "the connections array");
    if (conn >= nib.object_count(g)) return;
    check.that(nib.field_count(g, conn) == 1, "a collection has one field");
    optional<u64> els = nib.find(g, conn, "NS.objects");
    check.that(els.is_some() && nib.field_word(g, els.unwrap(), 1) == nib.V_LIST && nib.field_word(g, els.unwrap(), 3) == 2,
               "its elements as NS.objects, a list of two");
    if (els.is_none()) return;
    u64 first = nib.field_word(g, els.unwrap(), 2);
    check.that(nib.item_word(g, first, 0) == nib.V_REF, "the first element is a reference");
    check.that(nib.item_word(g, first + 1, 0) == nib.V_INT && nib.item_word(g, first + 1, 1) == 42, "an NSNumber element folded into 42");
    u64 con = nib.item_word(g, first, 1);
    check.that(nib.is_class(g, con, "NSNibOutletConnector"), "the outlet connector");
    check.that(ref_of(g, con, "NSSource") == owner, "a shared object is one object (NSSource is NSRoot)");
    check.that(string_is(g, con, "NSLabel", "delegate"), "the outlet's name");
    u64 win = ref_of(g, con, "NSDestination");
    check.that(win < nib.object_count(g) && nib.is_class(g, win, "NSWindowTemplate"), "the window template");
    if (win >= nib.object_count(g)) return;
    check.that(field_is(g, win, "NSWindowStyleMask", nib.V_INT, 15), "a 1-byte integer");
    check.that(field_is(g, win, "NSWindowBacking", nib.V_INT, i64_bits(-1)), "a negative integer");
    check.that(field_is(g, win, "NSWTFlags", nib.V_INT, 300000), "a 4-byte integer");
    check.that(field_is(g, win, "NSHidden", nib.V_BOOL, 0), "false");
    check.that(field_is(g, win, "NSFrameAutosaveName", nib.V_NIL, 0), "nil");
    check.that(field_is(g, win, "NSMaxValue", nib.V_REAL, bitcast::<u64>(-1.5)), "a double");
    optional<u64> mn = nib.find(g, win, "NSMinSize");
    check.that(mn.is_some() && nib.field_word(g, mn.unwrap(), 1) == nib.V_REAL && nib.field_word(g, mn.unwrap(), 2) == bitcast::<u64>(2.5),
               "a float, as a real");
    optional<u64> dat = nib.find(g, win, "NSData");
    check.that(dat.is_some() && nib.field_word(g, dat.unwrap(), 1) == nib.V_DATA && nib.field_word(g, dat.unwrap(), 3) == 2, "data");
    u64 title = ref_of(g, win, "NSWindowTitle");
    check.that(title < nib.object_count(g) && nib.is_class(g, title, "NSMutableString"), "a mutable string stays an object");
    if (title < nib.object_count(g)) check.that(string_is(g, title, "NS.string", "Caf\xc3\xa9"), "with its text as NS.string");
    u64 dict = ref_of(g, win, "NSDict");
    check.that(dict < nib.object_count(g) && nib.is_class(g, dict, "NSDictionary"), "the dictionary");
    if (dict >= nib.object_count(g)) return;
    optional<u64> ks = nib.find(g, dict, "NS.keys");
    optional<u64> vs = nib.find(g, dict, "NS.objects");
    check.that(ks.is_some() && vs.is_some() && nib.field_word(g, ks.unwrap(), 3) == 1 && nib.field_word(g, vs.unwrap(), 3) == 1,
               "a dictionary as NS.keys and NS.objects");
    if (ks.is_some() && vs.is_some()) {
        check.that(item_string_is(g, nib.field_word(g, ks.unwrap(), 2), "NSApplication"), "its key (a shared string)");
        u64 v = nib.field_word(g, vs.unwrap(), 2);
        check.that(nib.item_word(g, v, 0) == nib.V_BOOL && nib.item_word(g, v, 1) == 1, "its value (a boolean NSNumber)");
    }
}

// Refused, with this reason.
void refused(slice<const u8> t, str why, str what) {
    nib.Graph g = nib.read(t);
    check.that(!g.ok, what);
    if (!g.ok) check.str_eq(g.error, why, what);
}

// The sample with byte at changed to v.
Vec<u8, Heap> with_byte(usize at, u8 v) {
    Vec<u8, Heap> t = sample();
    *t.at_mut(at) = v;
    return t;
}
// The sample with the 32-bit header field at p set to v.
Vec<u8, Heap> with_header(usize p, u64 v) {
    Vec<u8, Heap> t = sample();
    for (usize k = 0; k < 4; k++) *t.at_mut(p + k) = u8((v >> u64(8 * k)) & 0xff);
    return t;
}
u64 header(const Vec<u8, Heap>& t, usize p) {
    u64 v = 0;
    for (usize k = 0; k < 4; k++) v = v | (u64(*t->at(p + k)) << u64(8 * k));
    return v;
}

void nibarchive_tests() {
    Vec<u8, Heap> t = sample();
    nib.Graph g = nib.read(t.as_slice());
    check.that(g.container == nib.CONTAINER_NIBARCHIVE, "NIBArchive recognized");
    check_sample(&g, "a NIBArchive file reads");
    // Strings and numbers are folded: 12 objects, 4 of them values.
    check.that(nib.object_count(&g) == 8, "strings and numbers are not objects");
    // NSMinSize was written as a 32-bit float: marked (a keyed archive's
    // reals are not).
    u64 win = 0;
    for (u64 o = 0; o < nib.object_count(&g); o++) {
        if (nib.is_class(&g, o, "NSWindowTemplate")) win = o;
    }
    optional<u64> mn = nib.find(&g, win, "NSMinSize");
    optional<u64> mx = nib.find(&g, win, "NSMaxValue");
    check.that(mn.is_some() && nib.field_word(&g, mn.unwrap(), 3) == 1, "a 32-bit float is marked");
    check.that(mx.is_some() && nib.field_word(&g, mx.unwrap(), 3) == 0, "a double is not");

    refused(t.as_slice().sub(0, 49), "too short for a NIBArchive header", "a cut header");
    refused(with_header(14, 9).as_slice(), "NIBArchive header numbers other than 1 and 10", "other header numbers");
    refused(with_header(22, 51).as_slice(), "the objects do not follow the header", "objects elsewhere");
    refused(with_header(18, 100000).as_slice(), "a table count larger than its table", "a huge object count");
    refused(with_header(18, 0).as_slice(), "no objects", "no objects");
    u64 nk = header(&t, 26);
    refused(with_header(26, nk - 1).as_slice(), "the keys end before the values", "a key count one short");
    u64 oc = header(&t, 46);
    refused(with_header(46, oc - 1).as_slice(), "bytes run past their table", "the classes' offset moved back");
    refused(with_header(46, oc + 1).as_slice(), "the values end before the classes", "the classes' offset moved on");
    refused(with_header(46, u64(t.len()) + 1).as_slice(), "table offsets out of order or past the end", "a table past the end");
    // The last object's last value is a bool (type 5); its type byte is the
    // last byte of the values.
    usize last_type = usize(oc) - 1;
    refused(with_byte(last_type, 11).as_slice(), "a value type other than 0 to 10", "an unknown value type");
    // The first object's first value: key 0 at ov, type 10 at ov+1, then
    // the reference's 4 bytes.
    usize ov = usize(header(&t, 38));
    refused(with_byte(ov + 2, 200).as_slice(), "a reference to an object that does not exist", "a reference out of range");
    // A reference to object 12, one past the last (11).
    refused(with_byte(ov + 2, 12).as_slice(), "a reference to an object that does not exist", "a reference to the object count");
    nib.Graph g11 = nib.read(with_byte(ov + 2, 11).as_slice());
    check.that(g11.ok, "a reference to the last object reads");
    refused(with_byte(ov, 0x80 | 120).as_slice(), "a value with a key that does not exist", "a key out of range");
    // The first object's class index (its first byte) out of range.
    refused(with_byte(50, 0x80 | 50).as_slice(), "an object of a class that does not exist", "a class out of range");
    // The first object's value count 2 -> 3: two objects share a value.
    refused(with_byte(52, 0x80 | 3).as_slice(), "a value that belongs to two objects", "overlapping values");
    // Its count 2 -> 1: a value of no object.
    refused(with_byte(52, 0x80 | 1).as_slice(), "a value that belongs to no object", "a value of no object");
    // A number longer than 5 bytes, and one above 32 bits.
    Vec<u8, Heap> l = sample();
    for (usize k = 50; k < 56; k++) *l.at_mut(k) = 0x01;
    refused(l.as_slice(), "a number longer than 5 bytes", "a long number");
    Vec<u8, Heap> h = sample();
    for (usize k = 50; k < 54; k++) *h.at_mut(k) = 0x7f;
    *h.at_mut(54) = 0x9f;
    refused(h.as_slice(), "a number above 32 bits", "a number above 32 bits");
    // The classes' first entry: its length (9, "NSObject\0") is at oc;
    // the count of extra numbers at oc+1; the name from oc+2.
    usize c0 = usize(oc);
    refused(with_byte(c0 + 1, 0x81).as_slice(), "a class entry with extra numbers", "extra numbers in a class");
    refused(with_byte(c0 + 2 + 8, u8('x')).as_slice(), "a class name that is empty or does not end in NUL", "no NUL");
    refused(with_byte(c0 + 2 + 3, 0).as_slice(), "a NUL inside a class name", "a NUL inside");
    refused(with_byte(c0 + 2 + 3, 0xff).as_slice(), "a class name that is not UTF-8", "a class name that is not UTF-8");
    Vec<u8, Heap> more = sample();
    more.push(0);
    refused(more.as_slice(), "bytes after the classes", "trailing bytes");
    refused(t.as_slice().sub(0, t.len() - 1), "bytes run past their table", "a cut file");
}

// The shapes NIBS.md allows for strings, numbers and collections.
void shape_tests() {
    // An NSString with another key.
    W w = w_new();
    u32 c = class(&mut w, "NSObject");
    u32 cs = class(&mut w, "NSString");
    u32 k = key(&mut w, "x");
    u32 kb = key(&mut w, "NS.bytes");
    object(&mut w, c, 1);
    v_ref(&mut w, k, 1);
    object(&mut w, cs, 1);
    v_data(&mut w, k, "a");
    refused(finish(&w).as_slice(), "a string object that is not one NS.bytes", "an NSString without NS.bytes");
    // A string that is not UTF-8.
    W w2 = w_new();
    c = class(&mut w2, "NSObject");
    cs = class(&mut w2, "NSString");
    k = key(&mut w2, "x");
    kb = key(&mut w2, "NS.bytes");
    object(&mut w2, c, 1);
    v_ref(&mut w2, k, 1);
    object(&mut w2, cs, 1);
    v_data(&mut w2, kb, "\xc0\xaf");
    refused(finish(&w2).as_slice(), "a string that is not UTF-8", "an overlong UTF-8 form");
    // A string as the top object.
    W w3 = w_new();
    cs = class(&mut w3, "NSString");
    kb = key(&mut w3, "NS.bytes");
    object(&mut w3, cs, 1);
    v_data(&mut w3, kb, "a");
    refused(finish(&w3).as_slice(), "a string or number as the top object", "a string at the top");
    // A number with a string value.
    W w4 = w_new();
    c = class(&mut w4, "NSObject");
    u32 cn = class(&mut w4, "NSNumber");
    k = key(&mut w4, "x");
    u32 ki = key(&mut w4, "NS.intval");
    object(&mut w4, c, 1);
    v_ref(&mut w4, k, 1);
    object(&mut w4, cn, 1);
    v_data(&mut w4, ki, "7");
    refused(finish(&w4).as_slice(), "a number object that is not one NS.intval, NS.dblval or NS.boolval", "a number as data");
    // Collections: without NSInlinedValue, with another field, a
    // dictionary with an odd count, elements outside a collection.
    for (u32 variant = 0; variant < 4; variant++) {
        W wc = w_new();
        c = class(&mut wc, variant == 3 ? "NSView" : "NSObject");
        u32 ca = class(&mut wc, variant == 2 ? "NSDictionary" : "NSArray");
        k = key(&mut wc, "x");
        u32 kin = key(&mut wc, "NSInlinedValue");
        u32 kel = key(&mut wc, "UINibEncoderEmptyKey");
        if (variant == 3) {
            object(&mut wc, c, 2);
            v_bool(&mut wc, kin, true);
            v_int(&mut wc, kel, 1);
        } else {
            object(&mut wc, c, 1);
            v_ref(&mut wc, k, 1);
        }
        if (variant == 0) {
            object(&mut wc, ca, 1);
            v_int(&mut wc, kel, 1);
        } else if (variant == 1) {
            object(&mut wc, ca, 3);
            v_bool(&mut wc, kin, true);
            v_int(&mut wc, k, 3);
            v_int(&mut wc, kel, 1);
        } else if (variant == 2) {
            object(&mut wc, ca, 4);
            v_bool(&mut wc, kin, true);
            v_int(&mut wc, kel, 1);
            v_int(&mut wc, kel, 2);
            v_int(&mut wc, kel, 3);
        }
        str why = variant == 0 ? "a collection without one NSInlinedValue"
                  : (variant == 1 ? "a collection with a field other than its elements"
                                  : (variant == 2 ? "a dictionary with an odd number of elements" : "elements in an object that is not a collection"));
        refused(finish(&wc).as_slice(), why, why);
    }
    // NSInlinedValue false.
    W wf = w_new();
    c = class(&mut wf, "NSObject");
    u32 ca = class(&mut wf, "NSSet");
    k = key(&mut wf, "x");
    u32 kin = key(&mut wf, "NSInlinedValue");
    object(&mut wf, c, 1);
    v_ref(&mut wf, k, 1);
    object(&mut wf, ca, 1);
    v_bool(&mut wf, kin, false);
    refused(finish(&wf).as_slice(), "NSInlinedValue that is not true", "NSInlinedValue false");
    // A cycle (an object referring to itself) is a graph, not an error.
    W wy = w_new();
    c = class(&mut wy, "NSView");
    k = key(&mut wy, "NSSuperview");
    object(&mut wy, c, 1);
    v_ref(&mut wy, k, 0);
    nib.Graph gy = nib.read(finish(&wy).as_slice());
    check.that(gy.ok && field_is(&gy, 0, "NSSuperview", nib.V_REF, 0), "a cycle reads");
}

// ---- keyed archives -----------------------------------------------------------------------------

u64 str_node(plist.Doc& d, str s) { return plist.add_string(d, b(s)); }
u64 uid(plist.Doc& d, u64 v) { return plist.add_uid(d, v); }
u64 dict(plist.Doc& d, slice<const u64> pairs) { return plist.add_dict(d, pairs); }
u64 klass(plist.Doc& d, str name) {
    u64[2] cl = {str_node(d, name), str_node(d, "NSObject")};
    u64[4] p = {str_node(d, "$classname"), str_node(d, name), str_node(d, "$classes"), plist.add_array(d, &cl)};
    return dict(d, &p);
}

// sample() as a keyed archive: $objects entries
//  0 $null, 1 NSIBObjectData, 2 NSCustomObject, 3 "NSApplication",
//  4 NSMutableArray, 5 NSNibOutletConnector, 6 42, 7 NSWindowTemplate,
//  8 "delegate", 9 NSMutableString, 10 NSDictionary, 11 true, 12.. classes.
Vec<u8, Heap> keyed_sample(u32 damage) {
    plist.Doc d = plist.empty_doc();
    Vec<u64, Heap> o = Vec::<u64, Heap>.with(Heap.new());
    u64 C_DATA = 12;
    u64 C_CUSTOM = 13;
    u64 C_MARR = 14;
    u64 C_OUT = 15;
    u64 C_WIN = 16;
    u64 C_MSTR = 17;
    u64 C_DICT = 18;
    o.push(str_node(&mut d, damage == 1 ? "null" : "$null"));
    u64[6] od = {str_node(&mut d, "$class"), uid(&mut d, C_DATA), str_node(&mut d, "NSRoot"), uid(&mut d, 2), str_node(&mut d, "NSConnections"),
                 uid(&mut d, 4)};
    o.push(dict(&mut d, &od));
    u64[4] cu = {str_node(&mut d, "$class"), uid(&mut d, damage == 2 ? 3 : C_CUSTOM), str_node(&mut d, "NSClassName"), uid(&mut d, 3)};
    o.push(dict(&mut d, &cu));
    o.push(str_node(&mut d, "NSApplication"));
    u64[2] els = {uid(&mut d, 5), uid(&mut d, damage == 3 ? 99 : 6)};
    u64[4] ar = {str_node(&mut d, "$class"), uid(&mut d, C_MARR), str_node(&mut d, "NS.objects"), plist.add_array(&mut d, &els)};
    o.push(dict(&mut d, &ar));
    u64[8] oc = {str_node(&mut d, "$class"), uid(&mut d, C_OUT), str_node(&mut d, "NSSource"), uid(&mut d, 2), str_node(&mut d, "NSDestination"),
                 uid(&mut d, damage == 4 ? 12 : 7), str_node(&mut d, "NSLabel"), uid(&mut d, 8)};
    o.push(dict(&mut d, &oc));
    o.push(plist.add_integer(&mut d, 42));
    u64[2] inner = {plist.add_integer(&mut d, 1), plist.add_integer(&mut d, 2)};
    u64 nested = plist.add_array(&mut d, &inner);
    u64[1] outer = {nested};
    u64[22] wt = {str_node(&mut d, "$class"), uid(&mut d, C_WIN), str_node(&mut d, "NSWindowTitle"), uid(&mut d, 9),
                  str_node(&mut d, "NSWindowStyleMask"), plist.add_integer(&mut d, 15), str_node(&mut d, "NSMinSize"), plist.add_real(&mut d, 2.5),
                  str_node(&mut d, "NSMaxValue"), plist.add_real(&mut d, -1.5), str_node(&mut d, "NSWindowBacking"), plist.add_integer(&mut d, -1),
                  str_node(&mut d, "NSWTFlags"), damage == 5 ? plist.add_unsigned(&mut d, 18446744073709551615) : plist.add_integer(&mut d, 300000),
                  str_node(&mut d, "NSHidden"), plist.add_bool(&mut d, false), str_node(&mut d, "NSFrameAutosaveName"),
                  damage == 6 ? plist.add_array(&mut d, &outer) : uid(&mut d, 0), str_node(&mut d, "NSDict"), uid(&mut d, 10), str_node(&mut d, "NSData"),
                  damage == 7 ? plist.add_date(&mut d, 1.0) : plist.add_data(&mut d, b("\x00\x01"))};
    o.push(dict(&mut d, &wt));
    o.push(str_node(&mut d, "delegate"));
    u64[4] ms = {str_node(&mut d, "$class"), uid(&mut d, C_MSTR), str_node(&mut d, "NS.string"), uid(&mut d, 0)};
    u64 ms_dict = dict(&mut d, &ms);
    // NS.string -> "Café": an entry of its own, appended at 19.
    o.push(ms_dict);
    u64[1] dk = {uid(&mut d, 3)};
    u64[1] dv = {uid(&mut d, 11)};
    u64[6] dc = {str_node(&mut d, "$class"), uid(&mut d, C_DICT), str_node(&mut d, "NS.keys"), plist.add_array(&mut d, &dk), str_node(&mut d, "NS.objects"),
                 plist.add_array(&mut d, &dv)};
    o.push(dict(&mut d, &dc));
    o.push(plist.add_bool(&mut d, true));
    o.push(klass(&mut d, "NSIBObjectData"));
    o.push(damage == 8 ? str_node(&mut d, "no class") : klass(&mut d, "NSCustomObject"));
    o.push(klass(&mut d, "NSMutableArray"));
    o.push(klass(&mut d, "NSNibOutletConnector"));
    o.push(klass(&mut d, "NSWindowTemplate"));
    o.push(klass(&mut d, "NSMutableString"));
    o.push(klass(&mut d, "NSDictionary"));
    o.push(str_node(&mut d, "Caf\xc3\xa9"));
    // The mutable string's NS.string now points at entry 19.
    u64[4] ms2 = {str_node(&mut d, "$class"), uid(&mut d, C_MSTR), str_node(&mut d, "NS.string"), uid(&mut d, 19)};
    *o.at_mut(9) = dict(&mut d, &ms2);
    u64[4] top = {str_node(&mut d, "IB.objectdata"), uid(&mut d, 1), str_node(&mut d, "IB.systemFontUpdateVersion"), plist.add_integer(&mut d, 1)};
    u64 objects = plist.add_array(&mut d, o.as_slice());
    u64[8] root = {str_node(&mut d, "$archiver"), str_node(&mut d, damage == 9 ? "NSArchiver" : "NSKeyedArchiver"), str_node(&mut d, "$version"),
                   plist.add_integer(&mut d, damage == 10 ? 99999 : 100000), str_node(&mut d, "$top"), dict(&mut d, &top), str_node(&mut d, "$objects"),
                   objects};
    u64 r = dict(&mut d, &root);
    Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&d, r, &mut out);
    return out;
}

void keyed_tests() {
    Vec<u8, Heap> t = keyed_sample(0);
    nib.Graph g = nib.read(t.as_slice());
    check.that(g.container == nib.CONTAINER_KEYED, "a keyed archive recognized");
    if (!g.ok) io_fail(&g);
    check_sample(&g, "a keyed archive reads");
    // The root, and the 7 entries with a $class.
    check.that(nib.object_count(&g) == 8, "the keyed archive's objects: the root and seven");
    refused(keyed_sample(1).as_slice(), "a keyed archive whose first object is not $null", "no $null first");
    refused(keyed_sample(2).as_slice(), "a class description without a $classname", "$class pointing at a string");
    refused(keyed_sample(3).as_slice(), "a reference to an object that does not exist", "a reference out of range");
    refused(keyed_sample(4).as_slice(), "a reference to a class description", "a reference to a class");
    refused(keyed_sample(5).as_slice(), "an integer above the 64-bit signed range", "an unsigned 64-bit integer");
    refused(keyed_sample(6).as_slice(), "a list inside a list, a dictionary or a date", "nested lists");
    refused(keyed_sample(7).as_slice(), "a dictionary or a date as a value", "a date");
    refused(keyed_sample(8).as_slice(), "a class description without a $classname", "a class that is a string");
    refused(keyed_sample(9).as_slice(), "not a keyed archive (no $archiver NSKeyedArchiver)", "another archiver");
    refused(keyed_sample(10).as_slice(), "a keyed archive whose $version is not 100000", "another version");
    refused(b("bplist00"), "too short for a binary property list", "a cut property list");
    refused(b("neither"), "not a keyed archive (no $archiver NSKeyedArchiver)", "neither container");
}
void io_fail(const nib.Graph& g) { check.str_eq(g->error, "", "the keyed sample's error"); }

void choose_tests() {
    str[5] names = {"keyedobjects-101300.nib", "keyedobjects-110000.nib", "keyedobjects-140000.nib", "keyedobjects.nib", "info.plist"};
    optional<usize> c = nib.choose(&names, 11, 6);
    check.that(c.is_some() && c.unwrap() == 1, "11.6 takes the 11.0 file");
    c = nib.choose(&names, 14, 0);
    check.that(c.is_some() && c.unwrap() == 2, "14.0 takes the 14.0 file");
    c = nib.choose(&names, 10, 12);
    check.that(c.is_some() && c.unwrap() == 3, "below every version: keyedobjects.nib");
    str[2] few = {"keyedobjects-110000.nib", "keyedobjects-1100x0.nib"};
    check.that(nib.choose(&few, 10, 15).is_none(), "nothing suitable: none");
    str[1] odd = {"keyedobjects-1100000.nib"};
    check.that(nib.choose(&odd, 11, 6).is_none(), "seven digits are not a version");
}

void utf8_tests() {
    check.that(nib.utf8(b("plain")), "ASCII");
    check.that(nib.utf8(b("Caf\xc3\xa9 \xf0\x9f\x98\x80")), "two- and four-byte forms");
    check.that(!nib.utf8(b("\xc3")), "a cut form");
    check.that(!nib.utf8(b("\xed\xa0\x80")), "a surrogate");
    check.that(!nib.utf8(b("\xf4\x90\x80\x80")), "above U+10FFFF");
    check.that(!nib.utf8(b("\xe0\x80\xaf")), "overlong");
}

int main(void) {
    nibarchive_tests();
    shape_tests();
    keyed_tests();
    choose_tests();
    utf8_tests();
    return check.finish("test_nib");
}
