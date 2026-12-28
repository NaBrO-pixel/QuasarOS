// emulator.libraries.cf.plist: CFPropertyList (docs/FOUNDATION.md F4a)
// over emulator.support.plist (FD-7), after Apple's documentation of
// CFPropertyList and of the three formats.
//
// Quasar's choices where the documentation leaves room:
// - a UID (binary lists, keyed archives) becomes the dictionary
//   {CF$UID = n}, which is how the XML format writes one; such a
//   dictionary (one key, an integer from 0 to 2^32-1) is written back as a
//   UID in the binary format;
// - dictionary keys are written in CFStringCompare order;
// - reading with kCFPropertyListImmutable gives an object read once for
//   each binary object that several containers share; with the mutable
//   options each place gets its own copy, up to a budget (16 objects for
//   each object in the file, plus 65536), past which reading fails, so a
//   small file cannot expand without bound;
// - writing, an object that several containers share is one object in
//   the binary format (XML cannot share, so it is written in each place);
// - the OpenStep format can be read but not written, as on macOS.
@mode(controlled) module emulator.libraries.cf.plist;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.error;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.date;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.support.plist as pl;

u64 bytes_addr(slice<const u8> b) { return b.len == 0 ? 0 : u64(usize(addr(b.as_ptr()))); }

public constexpr i64 FORMAT_OPENSTEP = 1;
public constexpr i64 FORMAT_XML = 100;
public constexpr i64 FORMAT_BINARY = 200;
public constexpr u64 IMMUTABLE = 0;
public constexpr u64 MUTABLE_CONTAINERS = 1;
public constexpr u64 MUTABLE_CONTAINERS_AND_LEAVES = 2;
// NSCocoaErrorDomain codes.
public constexpr i64 E_READ_CORRUPT = 3840;
public constexpr i64 E_READ_UNKNOWN_VERSION = 3841;
public constexpr i64 E_WRITE_INVALID = 3852;
constexpr u32 MAX_WRITE_DEPTH = 512;

struct Ctx {
    Vec<u64, Heap> memo;   // the object made for each node (immutable reading), held
    u64 left;              // objects that may still be made
    str<'static> why;
}
// Node n of d as a new CF object (+1), or 0 (c.why says why).
u64 convert(const pl.Doc& d, u64 n, u64 options, Ctx& c) {
    if (options == IMMUTABLE) {
        u64 seen = *c->memo.at(usize(n));
        if (seen != 0) {
            object.retain(seen);
            return seen;
        }
    }
    // With the mutable options a binary object that several containers
    // share is copied for each; the budget keeps a small document from
    // expanding exponentially.
    if (c->left == 0) {
        c->why = "shared objects that expand to too many objects";
        return 0;
    }
    c->left--;
    u64 r = convert_new(d, n, options, c);
    if (r == 0 && c->why.len == 0) c->why = "a string that is not UTF-8";
    // The memo holds its own reference: the object may lose every other
    // owner (a repeated dictionary key replaces it) before a later
    // reference to the same node.
    if (options == IMMUTABLE && r != 0) {
        object.retain(r);
        *c->memo.at_mut(usize(n)) = r;
    }
    return r;
}
u64 convert_new(const pl.Doc& d, u64 n, u64 options, Ctx& c) {
    u64 k = pl.kind(d, n);
    bool leaves = options == MUTABLE_CONTAINERS_AND_LEAVES;
    bool containers = options != IMMUTABLE;
    if (k == pl.T_STRING) {
        slice<const u8> b = pl.bytes(d, n);
        u64 s = b.len == 0 ? string.from_str("") : string.from_bytes(bytes_addr(b), b.len, string.ENC_UTF8);
        if (s == 0 || !leaves) return s;
        u64 m = string.quasar_CFStringCreateMutableCopy(0, 0, s);
        object.release(s);
        return m;
    }
    if (k == pl.T_INTEGER) {
        // Values above i64's range keep their magnitude as a double (CF
        // keeps them as unsigned 128-bit numbers).
        if (pl.unsigned_big(d, n)) return number.make_double(f64(pl.word(d, n, 1)));
        return number.make_int(pl.integer(d, n));
    }
    if (k == pl.T_REAL) return number.make_double(pl.real(d, n));
    if (k == pl.T_TRUE) {
        object.retain(number.true_obj());
        return number.true_obj();
    }
    if (k == pl.T_FALSE) {
        object.retain(number.false_obj());
        return number.false_obj();
    }
    if (k == pl.T_DATE) return date.make(pl.date(d, n));
    if (k == pl.T_DATA) {
        slice<const u8> b = pl.bytes(d, n);
        u64 v = cfdata.quasar_CFDataCreate(0, bytes_addr(b), i64(b.len));
        if (!leaves) return v;
        u64 m = cfdata.quasar_CFDataCreateMutableCopy(0, 0, v);
        object.release(v);
        return m;
    }
    if (k == pl.T_UID) {
        // A UID is an index into an archive's objects: one beyond i64's
        // range is refused (found by the archive fuzz, F4d).
        if (pl.uid(d, n) > 0x7fffffffffffffff) {
            c->why = "a UID beyond the range of a signed 64-bit integer";
            return 0;
        }
        u64 m = dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), containers);
        u64 key = string.from_str("CF$UID");
        u64 v = number.make_int(i64(pl.uid(d, n)));
        dictionary.add(m, key, v);
        object.release(key);
        object.release(v);
        return m;
    }
    if (k == pl.T_ARRAY) {
        u64 a = array.make(object.array_callbacks(), containers);
        for (u64 i = 0; i < pl.count(d, n); i++) {
            u64 v = convert(d, pl.element(d, n, i), options, c);
            if (v == 0) {
                object.release(a);
                return 0;
            }
            array.append(a, v);
            object.release(v);
        }
        return a;
    }
    // A dictionary; a repeated key keeps its last value, as CF does. Keys
    // stay immutable.
    u64 m = dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), containers);
    for (u64 i = 0; i < pl.count(d, n); i++) {
        u64 key = convert(d, pl.key_at(d, n, i), IMMUTABLE, c);
        u64 v = key == 0 ? 0 : convert(d, pl.value_at(d, n, i), options, c);
        if (v == 0) {
            if (key != 0) object.release(key);
            object.release(m);
            return 0;
        }
        i64 at = dictionary.find(m, key);
        if (at >= 0) {
            dictionary.replace_value(m, at, v);
        } else {
            dictionary.add(m, key, v);
        }
        object.release(key);
        object.release(v);
    }
    return m;
}

// Node n of d as a CF object (+1) with options, or 0 (why says why).
public u64 object_why(const pl.Doc& d, u64 n, u64 options, str<'static>& why) {
    usize nodes = d->nodes.len() / 4;
    Ctx c = Ctx{.memo = Vec::<u64, Heap>.with(Heap.new()), .left = 16 * u64(nodes) + 65536, .why = ""};
    for (usize k = 0; k < nodes; k++) c.memo.push(0);
    u64 r = convert(d, n, options, &mut c);
    for (usize k = 0; k < nodes; k++) {
        u64 held = *c.memo.at(k);
        if (held != 0) object.release(held);
    }
    *why = c.why;
    return r;
}
public u64 object_with(const pl.Doc& d, u64 n, u64 options) {
    str<'static> why = "";
    return object_why(d, n, options, &mut why);
}
// Node n of d as a new immutable CF object (+1), or 0 when a string is
// not UTF-8.
public u64 object_of(const pl.Doc& d, u64 n) { return object_with(d, n, IMMUTABLE); }

// Bytes t in any format as a CF object (+1), or 0 (why and at get the
// reader's message and byte offset). format gets the format.
public u64 from_bytes(slice<const u8> t, u64 options, i64& format, str<'static>& why, usize& at) {
    u32 f = 0;
    pl.Doc d = pl.read(t, &mut f);
    *format = i64(f);
    if (!d.ok) {
        *why = d.error;
        *at = d.error_at;
        return 0;
    }
    u64 r = object_why(&d, d.root, options, why);
    if (r == 0) *at = 0;
    return r;
}
// An XML property list's bytes as a CF object (+1), or 0 when they are
// not one (why gets the reader's message, at its byte offset).
public u64 from_xml(slice<const u8> t, str<'static>& why, usize& at) {
    pl.Doc d = pl.read_xml(t);
    if (!d.ok) {
        *why = d.error;
        *at = d.error_at;
        return 0;
    }
    u64 r = object_of(&d, d.root);
    if (r == 0) {
        *why = "a string that is not UTF-8";
        *at = 0;
    }
    return r;
}

// ---- CF objects to documents --------------------------------------------------------------------

bool is_uid_dict(u64 o) {
    if (dictionary.count(o) != 1) return false;
    u64 k = dictionary.key_at(o, 0);
    u64 v = dictionary.value_at(o, 0);
    if (base.type_of(k) != base.TYPE_STRING || base.type_of(v) != base.TYPE_NUMBER || number.is_float(v)) return false;
    u64 want = string.from_str("CF$UID");
    bool same = string.equal(k, want);
    object.release(want);
    i64 x = number.int_value(v);
    return same && x >= 0 && x <= 0xffffffff;
}
// Sorts dictionary positions by key (CFStringCompare order).
void sort_keys(u64 o, Vec<i64, Heap>& at) {
    // Insertion sort: property list dictionaries are small; a long one
    // costs time, not correctness.
    for (usize i = 1; i < at->len(); i++) {
        i64 v = *at->at(i);
        u64 kv = dictionary.key_at(o, v);
        usize j = i;
        while (j > 0) {
            u64 kp = dictionary.key_at(o, *at->at(j - 1));
            if (string.compare_range(kp, 0, string.length(kp), kv, 0) <= 0) break;
            *at->at_mut(j) = *at->at(j - 1);
            j--;
        }
        *at->at_mut(j) = v;
    }
}
// The node made for each object (by address), so an object that several
// containers share is one node, and one object in the binary format.
struct Seen {
    Vec<u64, Heap> keys;   // open addressing; 0 is empty
    Vec<u64, Heap> vals;
    usize used;
}
Seen seen_new() {
    Seen t = Seen{.keys = Vec::<u64, Heap>.with(Heap.new()), .vals = Vec::<u64, Heap>.with(Heap.new()), .used = 0};
    for (usize i = 0; i < 64; i++) {
        t.keys.push(0);
        t.vals.push(0);
    }
    return t;
}
@overflow(wrap) usize slot_of(u64 o, usize cap) { return usize(((o >> 4) * 0x9E3779B97F4A7C15) >> 32) & (cap - 1); }
optional<u64> seen_get(const Seen& t, u64 o) {
    usize cap = t->keys.len();
    usize i = slot_of(o, cap);
    while (*t->keys.at(i) != 0) {
        if (*t->keys.at(i) == o) return some(*t->vals.at(i));
        i = (i + 1) & (cap - 1);
    }
    return none;
}
void seen_put(Seen& t, u64 o, u64 n) {
    if (2 * (t->used + 1) > t->keys.len()) {
        usize cap = 2 * t->keys.len();
        Vec<u64, Heap> k = Vec::<u64, Heap>.with(Heap.new());
        Vec<u64, Heap> v = Vec::<u64, Heap>.with(Heap.new());
        for (usize i = 0; i < cap; i++) {
            k.push(0);
            v.push(0);
        }
        for (usize i = 0; i < t->keys.len(); i++) {
            u64 key = *t->keys.at(i);
            if (key == 0) continue;
            usize j = slot_of(key, cap);
            while (*k.at(j) != 0) j = (j + 1) & (cap - 1);
            *k.at_mut(j) = key;
            *v.at_mut(j) = *t->vals.at(i);
        }
        t->keys = k;
        t->vals = v;
    }
    usize cap = t->keys.len();
    usize i = slot_of(o, cap);
    while (*t->keys.at(i) != 0) i = (i + 1) & (cap - 1);
    *t->keys.at_mut(i) = o;
    *t->vals.at_mut(i) = n;
    t->used++;
}

// Object o as nodes of d; bad is set when o (or something in it) is not
// a property list object.
public u64 node_of(u64 o, pl.Doc& d, u32 depth, bool& bad) {
    Seen t = seen_new();
    return node_in(o, d, depth, bad, &mut t);
}
u64 node_in(u64 o, pl.Doc& d, u32 depth, bool& bad, Seen& seen) {
    if (*bad) return 0;
    if (seen_get(seen, o) is some(n)) return n;
    u64 n = node_new(o, d, depth, bad, seen);
    if (!*bad) seen_put(seen, o, n);
    return n;
}
u64 node_new(u64 o, pl.Doc& d, u32 depth, bool& bad, Seen& seen) {
    if (depth > MAX_WRITE_DEPTH) {
        *bad = true;
        return 0;
    }
    u64 t = base.type_of(o);
    if (t == base.TYPE_STRING) {
        buf.Buf b = buf.make();
        string.utf8(o, &mut b);
        u64 n = 0;
        unsafe { n = pl.add_string(d, slice_from_raw(ptr_from_addr::<u8>(usize(b.p)), b.len)); }
        buf.release(&mut b);
        return n;
    }
    if (t == base.TYPE_BOOLEAN) return pl.add_bool(d, o == number.true_obj());
    if (t == base.TYPE_NUMBER) {
        if (number.is_float(o)) return pl.add_real(d, number.float_value(o));
        return pl.add_integer(d, number.int_value(o));
    }
    if (t == date.TYPE) return pl.add_date(d, date.time(o));
    if (t == base.TYPE_DATA) {
        u64 n = 0;
        unsafe { n = pl.add_data(d, slice_from_raw(ptr_from_addr::<u8>(usize(cfdata.bytes(o))), usize(cfdata.length(o)))); }
        return n;
    }
    if (t == base.TYPE_ARRAY) {
        Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
        for (i64 i = 0; i < array.count(o); i++) {
            items.push(node_in(array.value(o, i), d, depth + 1, bad, seen));
            if (*bad) return 0;
        }
        return pl.add_array(d, items.as_slice());
    }
    if (t == base.TYPE_DICTIONARY) {
        if (is_uid_dict(o)) return pl.add_uid(d, u64(number.int_value(dictionary.value_at(o, 0))));
        Vec<i64, Heap> at = Vec::<i64, Heap>.with(Heap.new());
        for (i64 i = 0; i < dictionary.count(o); i++) {
            if (base.type_of(dictionary.key_at(o, i)) != base.TYPE_STRING) {
                *bad = true;
                return 0;
            }
            at.push(i);
        }
        sort_keys(o, &mut at);
        Vec<u64, Heap> pairs = Vec::<u64, Heap>.with(Heap.new());
        for (usize i = 0; i < at.len(); i++) {
            i64 e = *at.at(i);
            pairs.push(node_in(dictionary.key_at(o, e), d, depth + 1, bad, seen));
            pairs.push(node_in(dictionary.value_at(o, e), d, depth + 1, bad, seen));
            if (*bad) return 0;
        }
        return pl.add_dict(d, pairs.as_slice());
    }
    *bad = true;
    return 0;
}

// Object o in format (XML or binary) as new bytes in out; false when o is
// not a property list or the format cannot be written.
public bool write(u64 o, i64 format, Vec<u8, Heap>& out) {
    if (format != FORMAT_XML && format != FORMAT_BINARY) return false;
    pl.Doc d = pl.empty_doc();
    bool bad = false;
    u64 root = o == 0 ? 0 : node_of(o, &mut d, 1, &mut bad);
    if (o == 0 || bad) return false;
    if (format == FORMAT_XML) {
        pl.write_xml(&d, root, out);
    } else {
        pl.write_binary(&d, root, out);
    }
    return true;
}
// Whether o is a property list object that format can hold.
public bool valid(u64 o, i64 format) {
    if (o == 0 || (format != FORMAT_XML && format != FORMAT_BINARY && format != FORMAT_OPENSTEP)) return false;
    pl.Doc d = pl.empty_doc();
    bool bad = false;
    u64 ignored = node_of(o, &mut d, 1, &mut bad);
    if (bad) return false;
    if (format != FORMAT_OPENSTEP) return true;
    // OpenStep holds only strings, data, arrays and dictionaries.
    for (usize n = 0; n < d.nodes.len() / 4; n++) {
        u64 k = pl.kind(&d, u64(n));
        if (k != pl.T_STRING && k != pl.T_DATA && k != pl.T_ARRAY && k != pl.T_DICT) return false;
    }
    return true;
}

// A CFError (+1) in NSCocoaErrorDomain with code and debug text.
public u64 make_error(i64 code, str why, usize at, bool with_at) {
    buf.Buf b = buf.make();
    buf.text(&mut b, why);
    if (with_at) {
        buf.text(&mut b, " (at byte ");
        buf.unsigned(&mut b, u64(at));
        buf.text(&mut b, ")");
    }
    u64 text = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    u64 info = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    if (text != 0) {
        dictionary.add(info, error.constant(error.DEBUG_DESCRIPTION), text);
        object.release(text);
    }
    u64 r = error.make(error.constant(error.DOMAIN_COCOA), code, info);
    object.release(info);
    return r;
}
// Reads data (a CFData) with options; format (may be 0) gets the format;
// a failure gives 0 and, when err is not 0, a +1 CFError there.
public u64 read_data(u64 dat, u64 options, u64 format_out, u64 err) {
    i64 f = 0;
    str<'static> why = "";
    usize at = 0;
    u64 r = 0;
    unsafe { r = from_bytes(slice_from_raw(ptr_from_addr::<u8>(usize(cfdata.bytes(dat))), usize(cfdata.length(dat))), options, &mut f, &mut why, &mut at); }
    if (r != 0 && format_out != 0) base.store64(format_out, u64(f));
    if (r == 0 && err != 0) base.store64(err, make_error(E_READ_CORRUPT, why, at, true));
    return r;
}

// ---- the exported functions ---------------------------------------------------------------------

public extern "C" u64 quasar_CFPropertyListCreateWithData(u64 alloc, u64 dat, u64 options, u64 format, u64 err) {
    if (dat == 0 || base.type_of(dat) != base.TYPE_DATA) base.fatal_in("CFPropertyListCreateWithData", "the data is NULL or not a CFData");
    if (err != 0) base.store64(err, 0);
    return read_data(dat, options, format, err);
}
public extern "C" u64 quasar_CFPropertyListCreateData(u64 alloc, u64 o, i64 format, u64 options, u64 err) {
    if (err != 0) base.store64(err, 0);
    Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
    if (!write(o, format, &mut out)) {
        if (err != 0) {
            str why = format == FORMAT_OPENSTEP ? "the OpenStep format cannot be written" : "not a property list object, or an unknown format";
            base.store64(err, make_error(E_WRITE_INVALID, why, 0, false));
        }
        return 0;
    }
    u64 r = 0;
    unsafe { r = cfdata.quasar_CFDataCreate(0, u64(addr(out.as_slice().as_ptr())), i64(out.len())); }
    return r;
}
public extern "C" bool quasar_CFPropertyListIsValid(u64 o, i64 format) { return valid(o, format); }
public extern "C" u64 quasar_CFPropertyListCreateDeepCopy(u64 alloc, u64 o, u64 options) {
    pl.Doc d = pl.empty_doc();
    bool bad = false;
    u64 root = o == 0 ? 0 : node_of(o, &mut d, 1, &mut bad);
    if (o == 0 || bad) return 0;
    return object_with(&d, root, options);
}
// The older functions (deprecated on macOS, still used).
public extern "C" u64 quasar_CFPropertyListCreateFromXMLData(u64 alloc, u64 dat, u64 options, u64 err_string) {
    if (err_string != 0) base.store64(err_string, 0);
    u64 e = 0;
    u64 r = read_data(dat, options, 0, err_string != 0 ? u64(addr(&mut e)) : 0);
    if (e != 0) {
        u64 text = error.info_value(e, error.DEBUG_DESCRIPTION);
        if (text != 0) {
            object.retain(text);
            base.store64(err_string, text);
        }
        object.release(e);
    }
    return r;
}
public extern "C" u64 quasar_CFPropertyListCreateXMLData(u64 alloc, u64 o) {
    return quasar_CFPropertyListCreateData(alloc, o, FORMAT_XML, 0, 0);
}

public constexpr u32 COUNT = 6;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFPropertyListCreateWithData";
        case 1: return "_CFPropertyListCreateData";
        case 2: return "_CFPropertyListIsValid";
        case 3: return "_CFPropertyListCreateDeepCopy";
        case 4: return "_CFPropertyListCreateFromXMLData";
        default: return "_CFPropertyListCreateXMLData";
    }
}
public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFPropertyListCreateWithData);
        case 1: return base.fn_addr(quasar_CFPropertyListCreateData);
        case 2: return base.fn_addr(quasar_CFPropertyListIsValid);
        case 3: return base.fn_addr(quasar_CFPropertyListCreateDeepCopy);
        case 4: return base.fn_addr(quasar_CFPropertyListCreateFromXMLData);
        default: return base.fn_addr(quasar_CFPropertyListCreateXMLData);
    }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
