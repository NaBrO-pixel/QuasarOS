// emulator.objc.fplist: NSPropertyListSerialization (docs/FOUNDATION.md
// F4a) over CFPropertyList (emulator.libraries.cf.plist), after Apple's
// documentation, and the property-list file methods of NSDictionary and
// NSArray (dictionaryWithContentsOfFile:, writeToFile:atomically: and the
// like; they write XML). The stream methods are planned (Quasar has no
// NSStream).
@mode(controlled) module emulator.objc.fplist;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.error;
import emulator.libraries.cf.object;
import emulator.libraries.cf.plist;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fcollect;
import emulator.objc.ffile;
import emulator.objc.nsobject;

void need_data(u64 d, str what) {
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) {
        str<'static> why = d == 0 ? ": data parameter is nil" : ": data parameter is not an NSData";
        u64 m = string_of(what, why);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
}
u64 string_of(str a, str b) {
    u64 m = string.empty_mutable();
    string.append_str(m, "*** ");
    string.append_str(m, a);
    string.append_str(m, b);
    return m;
}
// Moves a +1 CFError e (may be 0) to out (an NSError **, may be 0) as an
// autoreleased object, or releases it.
void hand_error(u64 e, u64 out) {
    if (e == 0) return;
    if (out == 0) {
        object.release(e);
        return;
    }
    classes.wr(out, fbase.ar(e));
}

extern "C" u64 quasar_NSPLS_propertyListWithData(u64 c, u64 cmd, u64 d, u64 options, u64 format, u64 err) {
    need_data(d, "+[NSPropertyListSerialization propertyListWithData:options:format:error:]");
    if (err != 0) classes.wr(err, 0);
    u64 e = 0;
    u64 r = plist.read_data(d, options, format, u64(addr(&mut e)));
    hand_error(e, err);
    return r == 0 ? 0 : fbase.ar(r);
}
extern "C" u64 quasar_NSPLS_dataWithPropertyList(u64 c, u64 cmd, u64 o, u64 format, u64 options, u64 err) {
    if (err != 0) classes.wr(err, 0);
    u64 e = 0;
    u64 r = plist.quasar_CFPropertyListCreateData(0, o, base.int64(format), options, u64(addr(&mut e)));
    hand_error(e, err);
    return r == 0 ? 0 : fbase.ar(r);
}
extern "C" bool quasar_NSPLS_propertyListIsValid(u64 c, u64 cmd, u64 o, u64 format) {
    return plist.valid(o, base.int64(format));
}
// The deprecated methods: errors come back as an autoreleased string.
void hand_text(u64 e, u64 out) {
    if (e == 0) return;
    if (out != 0) {
        u64 t = error.info_value(e, error.DEBUG_DESCRIPTION);
        if (t != 0) {
            object.retain(t);
            classes.wr(out, fbase.ar(t));
        }
    }
    object.release(e);
}
extern "C" u64 quasar_NSPLS_propertyListFromData(u64 c, u64 cmd, u64 d, u64 options, u64 format, u64 err) {
    need_data(d, "+[NSPropertyListSerialization propertyListFromData:mutabilityOption:format:errorDescription:]");
    if (err != 0) classes.wr(err, 0);
    u64 e = 0;
    u64 r = plist.read_data(d, options, format, u64(addr(&mut e)));
    hand_text(e, err);
    return r == 0 ? 0 : fbase.ar(r);
}
extern "C" u64 quasar_NSPLS_dataFromPropertyList(u64 c, u64 cmd, u64 o, u64 format, u64 err) {
    if (err != 0) classes.wr(err, 0);
    u64 e = 0;
    u64 r = plist.quasar_CFPropertyListCreateData(0, o, base.int64(format), 0, u64(addr(&mut e)));
    hand_text(e, err);
    return r == 0 ? 0 : fbase.ar(r);
}

// ---- NSDictionary and NSArray with files -----------------------------------------------------

// A dictionary or array (type) read from data d (+1, d released), mutable
// at the top when mutable, or 0 (an error at err).
u64 collection_of(u64 d, u64 type, bool mutable, u64 err) {
    if (d == 0) return 0;
    u64 e = 0;
    u64 r = plist.read_data(d, plist.IMMUTABLE, 0, u64(addr(&mut e)));
    object.release(d);
    if (r != 0 && base.type_of(r) != type) {
        object.release(r);
        r = 0;
        e = plist.make_error(plist.E_READ_CORRUPT, type == base.TYPE_DICTIONARY ? "the property list is not a dictionary" : "the property list is not an array", 0, false);
    }
    hand_error(e, err);
    if (r == 0 || !mutable) return r;
    u64 m = type == base.TYPE_DICTIONARY ? dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, r) : array.quasar_CFArrayCreateMutableCopy(0, 0, r);
    object.release(r);
    return m;
}
u64 from_path(u64 p, u64 type, bool mutable, str what) {
    if (p == 0 || base.type_of(p) != base.TYPE_STRING) return 0;
    return collection_of(ffile.data_from_path(p, 0), type, mutable, 0);
}
u64 from_url(u64 u, u64 type, bool mutable, u64 err, str what) {
    return collection_of(ffile.data_from_url(u, err, what), type, mutable, err);
}
u64 ar(u64 o) { return o == 0 ? 0 : fbase.ar(o); }
bool mutable_init(u64 o, u32 id) { return fbase.placeholder(o) && fbase.kind_of(o, fbase.cls(id)); }

extern "C" u64 quasar_NSDictionary_withContentsOfFile(u64 c, u64 cmd, u64 p) { return ar(from_path(p, base.TYPE_DICTIONARY, false, "")); }
extern "C" u64 quasar_NSMutableDictionary_withContentsOfFile(u64 c, u64 cmd, u64 p) { return ar(from_path(p, base.TYPE_DICTIONARY, true, "")); }
extern "C" u64 quasar_NSDictionary_withContentsOfURL(u64 c, u64 cmd, u64 u) {
    return ar(from_url(u, base.TYPE_DICTIONARY, false, 0, "*** +[NSDictionary dictionaryWithContentsOfURL:]: nil URL"));
}
extern "C" u64 quasar_NSMutableDictionary_withContentsOfURL(u64 c, u64 cmd, u64 u) {
    return ar(from_url(u, base.TYPE_DICTIONARY, true, 0, "*** +[NSMutableDictionary dictionaryWithContentsOfURL:]: nil URL"));
}
extern "C" u64 quasar_NSDictionary_withContentsOfURLError(u64 c, u64 cmd, u64 u, u64 err) {
    if (err != 0) classes.wr(err, 0);
    return ar(from_url(u, base.TYPE_DICTIONARY, false, err, "*** +[NSDictionary dictionaryWithContentsOfURL:error:]: nil URL"));
}
extern "C" u64 quasar_NSDictionary_initWithContentsOfFile(u64 o, u64 cmd, u64 p) {
    bool m = mutable_init(o, fbase.NSMUTABLEDICTIONARY);
    fbase.drop(o);
    return from_path(p, base.TYPE_DICTIONARY, m, "");
}
extern "C" u64 quasar_NSDictionary_initWithContentsOfURL(u64 o, u64 cmd, u64 u) {
    bool m = mutable_init(o, fbase.NSMUTABLEDICTIONARY);
    fbase.drop(o);
    return from_url(u, base.TYPE_DICTIONARY, m, 0, "*** -[NSDictionary initWithContentsOfURL:]: nil URL");
}
extern "C" u64 quasar_NSDictionary_initWithContentsOfURLError(u64 o, u64 cmd, u64 u, u64 err) {
    bool m = mutable_init(o, fbase.NSMUTABLEDICTIONARY);
    fbase.drop(o);
    if (err != 0) classes.wr(err, 0);
    return from_url(u, base.TYPE_DICTIONARY, m, err, "*** -[NSDictionary initWithContentsOfURL:error:]: nil URL");
}
extern "C" u64 quasar_NSArray_withContentsOfFile(u64 c, u64 cmd, u64 p) { return ar(from_path(p, base.TYPE_ARRAY, false, "")); }
extern "C" u64 quasar_NSMutableArray_withContentsOfFile(u64 c, u64 cmd, u64 p) { return ar(from_path(p, base.TYPE_ARRAY, true, "")); }
extern "C" u64 quasar_NSArray_withContentsOfURL(u64 c, u64 cmd, u64 u) {
    return ar(from_url(u, base.TYPE_ARRAY, false, 0, "*** +[NSArray arrayWithContentsOfURL:]: nil URL"));
}
extern "C" u64 quasar_NSMutableArray_withContentsOfURL(u64 c, u64 cmd, u64 u) {
    return ar(from_url(u, base.TYPE_ARRAY, true, 0, "*** +[NSMutableArray arrayWithContentsOfURL:]: nil URL"));
}
extern "C" u64 quasar_NSArray_withContentsOfURLError(u64 c, u64 cmd, u64 u, u64 err) {
    if (err != 0) classes.wr(err, 0);
    return ar(from_url(u, base.TYPE_ARRAY, false, err, "*** +[NSArray arrayWithContentsOfURL:error:]: nil URL"));
}
extern "C" u64 quasar_NSArray_initWithContentsOfFile(u64 o, u64 cmd, u64 p) {
    bool m = mutable_init(o, fbase.NSMUTABLEARRAY);
    fbase.drop(o);
    return from_path(p, base.TYPE_ARRAY, m, "");
}
extern "C" u64 quasar_NSArray_initWithContentsOfURL(u64 o, u64 cmd, u64 u) {
    bool m = mutable_init(o, fbase.NSMUTABLEARRAY);
    fbase.drop(o);
    return from_url(u, base.TYPE_ARRAY, m, 0, "*** -[NSArray initWithContentsOfURL:]: nil URL");
}
extern "C" u64 quasar_NSArray_initWithContentsOfURLError(u64 o, u64 cmd, u64 u, u64 err) {
    bool m = mutable_init(o, fbase.NSMUTABLEARRAY);
    fbase.drop(o);
    if (err != 0) classes.wr(err, 0);
    return from_url(u, base.TYPE_ARRAY, m, err, "*** -[NSArray initWithContentsOfURL:error:]: nil URL");
}

// o as XML (+1 CFData), or 0 (an error at err) when it is not a property list.
u64 xml_of(u64 o, u64 err) {
    u64 e = 0;
    u64 d = plist.quasar_CFPropertyListCreateData(0, o, plist.FORMAT_XML, 0, u64(addr(&mut e)));
    hand_error(e, err);
    return d;
}
extern "C" u8 quasar_NSCollection_writeToFile(u64 o, u64 cmd, u64 p, u8 atomic) {
    if (p == 0 || base.type_of(p) != base.TYPE_STRING) return 0;
    u64 d = xml_of(fcollect.view(o), 0);
    if (d == 0) return 0;
    bool ok = ffile.data_to_path(d, p, atomic != 0 ? 1 : 0, 0);
    object.release(d);
    return ok ? 1 : 0;
}
extern "C" u8 quasar_NSCollection_writeToURL(u64 o, u64 cmd, u64 u, u8 atomic) {
    if (u == 0) return 0;
    u64 d = xml_of(fcollect.view(o), 0);
    if (d == 0) return 0;
    bool ok = ffile.data_to_url(d, u, atomic != 0 ? 1 : 0, 0);
    object.release(d);
    return ok ? 1 : 0;
}
// -writeToURL:error: writes atomically.
extern "C" u8 quasar_NSCollection_writeToURLError(u64 o, u64 cmd, u64 u, u64 err) {
    if (err != 0) classes.wr(err, 0);
    if (u == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -writeToURL:error:: nil URL");
    u64 d = xml_of(fcollect.view(o), err);
    if (d == 0) return 0;
    bool ok = ffile.data_to_url(d, u, 1, err);
    object.release(d);
    return ok ? 1 : 0;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 k = fbase.define("NSPropertyListSerialization", root, 0, 8);
    fbase.set_cls(fbase.NSPROPERTYLISTSERIALIZATION, k);
    fbase.cm(k, "propertyListWithData:options:format:error:", "@48@0:8@16Q24^Q32^@40", base.fn_addr(quasar_NSPLS_propertyListWithData));
    fbase.cm(k, "dataWithPropertyList:format:options:error:", "@48@0:8@16Q24Q32^@40", base.fn_addr(quasar_NSPLS_dataWithPropertyList));
    fbase.cm(k, "propertyList:isValidForFormat:", "c32@0:8@16Q24", base.fn_addr(quasar_NSPLS_propertyListIsValid));
    fbase.cm(k, "propertyListFromData:mutabilityOption:format:errorDescription:", "@48@0:8@16Q24^Q32^@40",
             base.fn_addr(quasar_NSPLS_propertyListFromData));
    fbase.cm(k, "dataFromPropertyList:format:errorDescription:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSPLS_dataFromPropertyList));

    u64 nd = fbase.cls(fbase.NSDICTIONARY);
    u64 md = fbase.cls(fbase.NSMUTABLEDICTIONARY);
    fbase.cm(nd, "dictionaryWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_withContentsOfFile));
    fbase.cm(md, "dictionaryWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSMutableDictionary_withContentsOfFile));
    fbase.cm(nd, "dictionaryWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_withContentsOfURL));
    fbase.cm(md, "dictionaryWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSMutableDictionary_withContentsOfURL));
    fbase.cm(nd, "dictionaryWithContentsOfURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSDictionary_withContentsOfURLError));
    fbase.im(nd, "initWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_initWithContentsOfFile));
    fbase.im(nd, "initWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_initWithContentsOfURL));
    fbase.im(nd, "initWithContentsOfURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSDictionary_initWithContentsOfURLError));
    fbase.im(nd, "writeToFile:atomically:", "c28@0:8@16c24", base.fn_addr(quasar_NSCollection_writeToFile));
    fbase.im(nd, "writeToURL:atomically:", "c28@0:8@16c24", base.fn_addr(quasar_NSCollection_writeToURL));
    fbase.im(nd, "writeToURL:error:", "c32@0:8@16^@24", base.fn_addr(quasar_NSCollection_writeToURLError));
    u64 na = fbase.cls(fbase.NSARRAY);
    u64 ma = fbase.cls(fbase.NSMUTABLEARRAY);
    fbase.cm(na, "arrayWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSArray_withContentsOfFile));
    fbase.cm(ma, "arrayWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSMutableArray_withContentsOfFile));
    fbase.cm(na, "arrayWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSArray_withContentsOfURL));
    fbase.cm(ma, "arrayWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSMutableArray_withContentsOfURL));
    fbase.cm(na, "arrayWithContentsOfURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSArray_withContentsOfURLError));
    fbase.im(na, "initWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSArray_initWithContentsOfFile));
    fbase.im(na, "initWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSArray_initWithContentsOfURL));
    fbase.im(na, "initWithContentsOfURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSArray_initWithContentsOfURLError));
    fbase.im(na, "writeToFile:atomically:", "c28@0:8@16c24", base.fn_addr(quasar_NSCollection_writeToFile));
    fbase.im(na, "writeToURL:atomically:", "c28@0:8@16c24", base.fn_addr(quasar_NSCollection_writeToURL));
    fbase.im(na, "writeToURL:error:", "c32@0:8@16^@24", base.fn_addr(quasar_NSCollection_writeToURLError));
}
