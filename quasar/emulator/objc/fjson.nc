// emulator.objc.fjson: NSJSONSerialization (docs/FOUNDATION.md F4b),
// after Apple's documentation, over emulator.support.json (reading) and
// a writer here.
//
// Quasar's choices where the documentation leaves room:
// - an integer that does not fit in 64 bits, and every number with a
//   fraction or an exponent, is read as a double (Apple may give an
//   NSDecimalNumber, which Quasar does not have);
// - a repeated key keeps its last value;
// - errors are NSCocoaErrorDomain 3840 with NSDebugDescription naming the
//   problem, its line and its column (Apple's wording differs);
// - pretty-printed output indents by two spaces and writes "key" : value;
//   an empty array or object is written "[]" or "{}" (macOS's spelling of
//   empty containers when pretty-printing is not verified);
// - doubles are written in the shortest form that reads back the same;
// - NSJSONReadingJSON5Allowed and NSJSONReadingTopLevelDictionaryAssumed
//   are planned: with them, the text is still read as strict JSON;
// - the stream methods are planned (Quasar has no NSStream).
@mode(controlled) module emulator.objc.fjson;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.error;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.support.json;
import emulator.support.plist as pl;

public constexpr u64 READ_MUTABLE_CONTAINERS = 1;
public constexpr u64 READ_MUTABLE_LEAVES = 2;
public constexpr u64 READ_FRAGMENTS = 4;
public constexpr u64 WRITE_PRETTY = 1;
public constexpr u64 WRITE_SORTED = 2;
public constexpr u64 WRITE_FRAGMENTS = 4;
public constexpr u64 WRITE_NO_SLASH_ESCAPE = 8;
constexpr u32 MAX_WRITE_DEPTH = 512;

u64 bytes_addr(slice<const u8> b) { return b.len == 0 ? 0 : u64(usize(addr(b.as_ptr()))); }

// ---- reading -------------------------------------------------------------------------------------

// Node n of d as a CF object (+1) with the reading options, or 0 when a
// string cannot be made.
public u64 object_of(const json.Doc& d, u64 n, u64 options) {
    u64 k = json.kind(d, n);
    bool containers = (options & READ_MUTABLE_CONTAINERS) != 0;
    if (k == json.T_STRING) {
        slice<const u8> b = json.bytes(d, n);
        u64 s = b.len == 0 ? string.from_str("") : string.from_bytes(bytes_addr(b), b.len, string.ENC_UTF8);
        if (s == 0 || (options & READ_MUTABLE_LEAVES) == 0) return s;
        u64 m = string.quasar_CFStringCreateMutableCopy(0, 0, s);
        object.release(s);
        return m;
    }
    if (k == json.T_INTEGER) return number.make_int(json.integer(d, n));
    if (k == json.T_REAL) return number.make_double(json.real(d, n));
    if (k == json.T_TRUE || k == json.T_FALSE || k == json.T_NULL) {
        u64 o = k == json.T_TRUE ? number.true_obj() : (k == json.T_FALSE ? number.false_obj() : number.null_obj());
        object.retain(o);
        return o;
    }
    if (k == json.T_ARRAY) {
        u64 a = array.make(object.array_callbacks(), containers);
        for (u64 i = 0; i < json.count(d, n); i++) {
            u64 v = object_of(d, json.element(d, n, i), options);
            if (v == 0) {
                object.release(a);
                return 0;
            }
            array.append(a, v);
            object.release(v);
        }
        return a;
    }
    u64 m = dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), containers);
    for (u64 i = 0; i < json.count(d, n); i++) {
        u64 key = object_of(d, json.key_at(d, n, i), 0);
        u64 v = key == 0 ? 0 : object_of(d, json.value_at(d, n, i), options);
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

// A +1 CFError: NSCocoaErrorDomain 3840 with "why (line L, column C)".
u64 read_error(str why, usize line, usize column) {
    buf.Buf b = buf.make();
    buf.text(&mut b, why);
    buf.text(&mut b, " (line ");
    buf.unsigned(&mut b, u64(line));
    buf.text(&mut b, ", column ");
    buf.unsigned(&mut b, u64(column));
    buf.text(&mut b, ")");
    u64 text = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    u64 info = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    if (text != 0) {
        dictionary.add(info, error.constant(error.DEBUG_DESCRIPTION), text);
        object.release(text);
    }
    u64 r = error.make(error.constant(error.DOMAIN_COCOA), 3840, info);
    object.release(info);
    return r;
}

// Data d (a CFData) read with options: a +1 object, or 0 with a +1
// error at *e.
public u64 read_data(u64 d, u64 options, u64& e) {
    json.Doc doc = json.Doc{.nodes = Vec::<u64, Heap>.with(Heap.new()), .kids = Vec::<u64, Heap>.with(Heap.new()),
                            .pool = Vec::<u8, Heap>.with(Heap.new()), .root = 0, .ok = false, .error = "", .line = 0, .column = 0};
    unsafe { doc = json.read(slice_from_raw(ptr_from_addr::<u8>(usize(cfdata.bytes(d))), usize(cfdata.length(d))), (options & READ_FRAGMENTS) != 0); }
    if (!doc.ok) {
        *e = read_error(doc.error, doc.line, doc.column);
        return 0;
    }
    u64 r = object_of(&doc, doc.root, options);
    if (r == 0) *e = read_error("a string that cannot be made", 1, 1);
    return r;
}

// ---- writing -------------------------------------------------------------------------------------

// Why o cannot be written ("" when it can), with what to name it.
struct Writer {
    Vec<u8, Heap> out;
    u64 options;
    str<'static> why;
    u64 culprit;   // the object named in the reason, or 0
}
void text(Writer& w, str t) {
    for (usize k = 0; k < t.len; k++) w->out.push(t[k]);
}
void indent(Writer& w, u32 depth) {
    if ((w->options & WRITE_PRETTY) == 0) return;
    w->out.push(u8('\n'));
    for (u32 k = 0; k < depth; k++) text(w, "  ");
}
static const u8[16] HEX = {'0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f'};
void quoted(Writer& w, u64 s) {
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    w->out.push(u8('"'));
    for (usize k = 0; k < b.len; k++) {
        u8 c = base.load8(b.p + u64(k));
        if (c == u8('"')) { text(w, "\\\""); }
        else if (c == u8('\\')) { text(w, "\\\\"); }
        else if (c == u8('/') && (w->options & WRITE_NO_SLASH_ESCAPE) == 0) { text(w, "\\/"); }
        else if (c == 8) { text(w, "\\b"); }
        else if (c == 12) { text(w, "\\f"); }
        else if (c == 10) { text(w, "\\n"); }
        else if (c == 13) { text(w, "\\r"); }
        else if (c == 9) { text(w, "\\t"); }
        else if (c < 0x20) {
            text(w, "\\u00");
            unsafe {
                w->out.push(HEX[usize(c >> 4)]);
                w->out.push(HEX[usize(c & 15)]);
            }
        } else {
            w->out.push(c);
        }
    }
    w->out.push(u8('"'));
    buf.release(&mut b);
}
void decimal(Writer& w, i64 v) {
    buf.Buf b = buf.make();
    buf.signed(&mut b, v);
    for (usize k = 0; k < b.len; k++) w->out.push(base.load8(b.p + u64(k)));
    buf.release(&mut b);
}
// Sorts dictionary positions by key (CFStringCompare order).
void sort_keys(u64 o, Vec<i64, Heap>& at) {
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
bool bad(Writer& w, str<'static> why, u64 culprit) {
    if (w->why.len == 0) {
        w->why = why;
        w->culprit = culprit;
    }
    return false;
}
bool value(Writer& w, u64 o, u32 depth) {
    if (depth > MAX_WRITE_DEPTH) return bad(w, "nesting deeper than 512 in JSON write", 0);
    u64 t = base.type_of(o);
    if (t == base.TYPE_STRING) {
        quoted(w, o);
        return true;
    }
    if (t == base.TYPE_BOOLEAN) {
        text(w, o == number.true_obj() ? "true" : "false");
        return true;
    }
    if (t == base.TYPE_NULL) {
        text(w, "null");
        return true;
    }
    if (t == base.TYPE_NUMBER) {
        if (!number.is_float(o)) {
            decimal(w, number.int_value(o));
            return true;
        }
        f64 v = number.float_value(o);
        if (v != v) return bad(w, "Invalid number value (NaN) in JSON write", 0);
        if (v > 1.7976931348623157e308 || v < -1.7976931348623157e308) return bad(w, "Invalid number value (infinite) in JSON write", 0);
        Vec<u8, Heap> r = Vec::<u8, Heap>.with(Heap.new());
        pl.real_text(&mut r, v);
        for (usize k = 0; k < r.len(); k++) w->out.push(*r.at(k));
        return true;
    }
    if (t == base.TYPE_ARRAY) {
        w->out.push(u8('['));
        i64 n = array.count(o);
        for (i64 i = 0; i < n; i++) {
            if (i > 0) w->out.push(u8(','));
            indent(w, depth);
            if (!value(w, array.value(o, i), depth + 1)) return false;
        }
        if (n > 0) indent(w, depth - 1);
        w->out.push(u8(']'));
        return true;
    }
    if (t == base.TYPE_DICTIONARY) {
        Vec<i64, Heap> at = Vec::<i64, Heap>.with(Heap.new());
        for (i64 i = 0; i < dictionary.count(o); i++) {
            if (base.type_of(dictionary.key_at(o, i)) != base.TYPE_STRING) return bad(w, "Invalid (non-string) key in JSON dictionary", 0);
            at.push(i);
        }
        if ((w->options & WRITE_SORTED) != 0) sort_keys(o, &mut at);
        w->out.push(u8('{'));
        for (usize i = 0; i < at.len(); i++) {
            if (i > 0) w->out.push(u8(','));
            indent(w, depth);
            i64 e = *at.at(i);
            quoted(w, dictionary.key_at(o, e));
            bool pretty = (w->options & WRITE_PRETTY) != 0;
            text(w, pretty ? " : " : ":");
            if (!value(w, dictionary.value_at(o, e), depth + 1)) return false;
        }
        if (at.len() > 0) indent(w, depth - 1);
        w->out.push(u8('}'));
        return true;
    }
    return bad(w, "Invalid type in JSON write", o);
}
// Writes o with options into w; false (w.why says why) when o cannot be.
bool write(Writer& w, u64 o) {
    u64 t = o == 0 ? 0 : base.type_of(o);
    if (o == 0) return bad(w, "Invalid top-level type in JSON write", 0);
    if ((w->options & WRITE_FRAGMENTS) == 0 && t != base.TYPE_ARRAY && t != base.TYPE_DICTIONARY) {
        return bad(w, "Invalid top-level type in JSON write", 0);
    }
    return value(w, o, 1);
}
Writer writer(u64 options) { return Writer{.out = Vec::<u8, Heap>.with(Heap.new()), .options = options, .why = "", .culprit = 0}; }
// o as JSON text with the writing options, appended to out; false (and
// nothing to rely on in out) when o cannot be written.
public bool to_json(u64 o, u64 options, Vec<u8, Heap>& out) {
    Writer w = writer(options);
    if (!write(&mut w, o)) return false;
    for (usize k = 0; k < w.out.len(); k++) out->push(*w.out.at(k));
    return true;
}

// ---- the class -----------------------------------------------------------------------------------

void hand_error(u64 e, u64 out) {
    if (e == 0) return;
    if (out == 0) {
        object.release(e);
        return;
    }
    classes.wr(out, fbase.ar(e));
}
extern "C" u64 quasar_NSJSON_objectWithData(u64 c, u64 cmd, u64 d, u64 options, u64 err) {
    if (d == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSJSONSerialization JSONObjectWithData:options:error:]: data parameter is nil");
    if (base.type_of(d) != base.TYPE_DATA) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSJSONSerialization JSONObjectWithData:options:error:]: data parameter is not an NSData");
    if (err != 0) classes.wr(err, 0);
    u64 e = 0;
    u64 r = read_data(d, options, &mut e);
    hand_error(e, err);
    return r == 0 ? 0 : fbase.ar(r);
}
extern "C" u64 quasar_NSJSON_dataWithObject(u64 c, u64 cmd, u64 o, u64 options, u64 err) {
    if (err != 0) classes.wr(err, 0);
    Writer w = writer(options);
    if (!write(&mut w, o)) {
        // Apple raises for an object JSON cannot hold.
        u64 m = string.empty_mutable();
        string.append_str(m, "*** +[NSJSONSerialization dataWithJSONObject:options:error:]: ");
        string.append_str(m, w.why);
        if (w.culprit != 0) {
            string.append_str(m, " (");
            string.append_str(m, fbase.class_name(w.culprit));
            string.append_str(m, ")");
        }
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
    u64 r = 0;
    unsafe { r = cfdata.quasar_CFDataCreate(0, u64(addr(w.out.as_slice().as_ptr())), i64(w.out.len())); }
    return fbase.ar(r);
}
extern "C" bool quasar_NSJSON_isValid(u64 c, u64 cmd, u64 o) {
    Writer w = writer(0);
    return write(&mut w, o);
}

public void install() {
    u64 root = nsobject.class_object();
    u64 k = fbase.define("NSJSONSerialization", root, 0, 8);
    fbase.set_cls(fbase.NSJSONSERIALIZATION, k);
    fbase.cm(k, "JSONObjectWithData:options:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSJSON_objectWithData));
    fbase.cm(k, "dataWithJSONObject:options:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSJSON_dataWithObject));
    fbase.cm(k, "isValidJSONObject:", "c24@0:8@16", base.fn_addr(quasar_NSJSON_isValid));
}
