// emulator.objc.fcoder: NSCoder, NSKeyedArchiver and NSKeyedUnarchiver
// (docs/FOUNDATION.md F4d, FD-8), after Apple's documentation.
//
// An archive is a property list (binary by default, XML on request):
//   { $archiver = NSKeyedArchiver; $version = 100000;
//     $top = { root = UID }; $objects = ( "$null", ... ) }
// Each object is written once (later references are UIDs, so graphs and
// cycles survive). A string, number or (immutable) data is stored as
// itself; any other object is a dictionary of its keys with "$class", the
// UID of { $classname; $classes (the class and its superclasses) }.
//
// Classes Quasar archives itself, with the keys used in archives written
// on macOS as publicly described: NSString and NSMutableString
// (NS.string), NSNumber, NSData and NSMutableData (NS.data), NSDate
// (NS.time), NSArray, NSSet and their mutable forms (NS.objects),
// NSDictionary and NSMutableDictionary (NS.keys, NS.objects), NSNull,
// NSUUID (NS.uuidbytes), NSURL (NS.base, NS.relative). Any other object
// is sent -encodeWithCoder: (and decoded with +alloc and
// -initWithCoder:), so a program's own classes archive themselves; a
// class without those methods raises, as on macOS. Archives written on
// macOS are untested here (OW-1): FD-8.
//
// Geometry (NSCoder's NSGeometryCoding additions, docs/APPKIT.md AD-13):
// points, sizes and rectangles are encoded as the strings
// NSStringFromPoint, NSStringFromSize and NSStringFromRect write and
// decoded with NSPointFromString and its siblings, by any coder.
//
// Secure coding: with requiresSecureCoding, a class must answer YES to
// +supportsSecureCoding (Quasar's classes above do) and a decoded object
// must be of one of the allowed classes; a collection's elements must be
// too. Failures are NSCocoaErrorDomain 4864 (corrupt archive, unexpected
// class), 4865 (no root) and 4866 (a value that cannot be archived), or
// NSInvalidUnarchiveOperationException / NSInvalidArchiveOperationException
// when the coder's policy is to raise.
//
// Quasar's choices: -encodeConditionalObject:forKey: encodes the object
// (it is not left out when nothing else refers to it); unkeyed coding,
// -classForKeyedArchiver, -awakeAfterUsingCoder: and delegates are
// planned; a collection that contains itself (through no custom object)
// cannot be decoded and fails as corrupt; with requiresSecureCoding,
// -decodeObjectForKey: accepts any class that supports secure coding.
@mode(controlled) module emulator.objc.fcoder;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.date;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.error;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.plist;
import emulator.libraries.cf.set;
import emulator.libraries.cf.string;
import emulator.libraries.cf.url;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fgeometry;
import emulator.graphics.geometry;
import emulator.objc.nsobject;

public constexpr i64 E_CORRUPT = 4864;
public constexpr i64 E_NOT_FOUND = 4865;
public constexpr i64 E_INVALID = 4866;
constexpr u32 MAX_DEPTH = 512;

// ---- strings ----------------------------------------------------------------------------------

constexpr u32 S_UID = 0;
constexpr u32 S_CLASS = 1;
constexpr u32 S_CLASSNAME = 2;
constexpr u32 S_CLASSES = 3;
constexpr u32 S_ARCHIVER = 4;
constexpr u32 S_VERSION = 5;
constexpr u32 S_TOP = 6;
constexpr u32 S_OBJECTS = 7;
constexpr u32 S_ROOT = 8;
constexpr u32 S_NULL = 9;
constexpr u32 S_NSKEYEDARCHIVER = 10;
constexpr u32 S_NS_STRING = 11;
constexpr u32 S_NS_DATA = 12;
constexpr u32 S_NS_TIME = 13;
constexpr u32 S_NS_OBJECTS = 14;
constexpr u32 S_NS_KEYS = 15;
constexpr u32 S_NS_UUID = 16;
constexpr u32 S_NS_BASE = 17;
constexpr u32 S_NS_RELATIVE = 18;
constexpr u32 S_ARCHIVE_EXCEPTION = 19;
constexpr u32 S_UNARCHIVE_EXCEPTION = 20;
constexpr u32 NSTRINGS = 21;
static u64[21] STRINGS = {};
str<'static> text_of(u32 i) {
    switch (i) {
        case 0: return "CF$UID";
        case 1: return "$class";
        case 2: return "$classname";
        case 3: return "$classes";
        case 4: return "$archiver";
        case 5: return "$version";
        case 6: return "$top";
        case 7: return "$objects";
        case 8: return "root";
        case 9: return "$null";
        case 10: return "NSKeyedArchiver";
        case 11: return "NS.string";
        case 12: return "NS.data";
        case 13: return "NS.time";
        case 14: return "NS.objects";
        case 15: return "NS.keys";
        case 16: return "NS.uuidbytes";
        case 17: return "NS.base";
        case 18: return "NS.relative";
        case 19: return "NSInvalidArchiveOperationException";
        default: return "NSInvalidUnarchiveOperationException";
    }
}
u64 cell(u32 i) {
    unsafe {
        if (STRINGS[usize(i)] == 0) {
            u64 s = string.from_str(text_of(i));
            base.store32(s + 12, 0xffffffff);
            STRINGS[usize(i)] = s;
        }
        return u64(addr(&STRINGS[usize(i)]));
    }
}
u64 s(u32 i) { return base.load64(cell(i)); }

u64 new_dict() { return dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks()); }
u64 new_array() { return array.make(object.array_callbacks(), true); }
void put(u64 d, u64 k, u64 v) { dictionary.quasar_CFDictionarySetValue(d, k, v); }
// put with v released (+1).
void put_owned(u64 d, u64 k, u64 v) {
    put(d, k, v);
    object.release(v);
}
// Every lookup checks the kind first: any object in a damaged archive can
// stand where a dictionary is expected.
u64 get(u64 d, u64 k) { return d == 0 || base.type_of(d) != base.TYPE_DICTIONARY ? 0 : dictionary.quasar_CFDictionaryGetValue(d, k); }

// A UID as the property-list module reads and writes it: { CF$UID = n }.
u64 uid(u64 n) {
    u64 d = new_dict();
    put_owned(d, s(S_UID), number.make_int(i64(n)));
    return d;
}
// n when o is { CF$UID = n }, else -1.
i64 uid_of(u64 o) {
    if (o == 0 || base.type_of(o) != base.TYPE_DICTIONARY || dictionary.count(o) != 1) return -1;
    u64 v = get(o, s(S_UID));
    if (v == 0 || base.type_of(v) != base.TYPE_NUMBER || number.is_float(v) || number.int_value(v) < 0) return -1;
    return number.int_value(v);
}

bool mutable(u64 o) { return (base.flags(o) & base.MUTABLE) != 0; }
u64 sel(str n) { return fbase.sel(n); }
u64 cstring(u64 p) {
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    return string.from_bytes(p, n, string.ENC_UTF8);
}
u64 class_named(u64 name) {
    buf.Buf b = buf.make();
    string.utf8(name, &mut b);
    buf.byte(&mut b, 0);
    u64 c = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    return c;
}
bool is_kind(u64 c, u64 of) {
    u64 k = c;
    u32 guard = 0;
    while (k != 0 && guard < 1000) {
        if (k == of) return true;
        k = classes.superclass(k);
        guard++;
    }
    return false;
}
bool has_instance_method(u64 c, u64 sl) {
    classes.LOCK.lock();
    u64 m = classes.find_method(c, sl);
    classes.LOCK.unlock();
    return m != 0;
}
bool supports_secure(u64 c) {
    if (c == 0 || dispatch.responds(c, sel("supportsSecureCoding")) == 0) return false;
    return (fbase.send0(c, sel("supportsSecureCoding")) & 0xff) != 0;
}
void throw_named(u32 name, u64 reason) {
    u64 e = fbase.make_exception(fbase.cls(fbase.NSEXCEPTION), s(name), reason, 0);
    object.release(reason);
    dispatch.quasar_objc_exception_throw(fbase.ar(e));
}
u64 cocoa_error(i64 code, u64 why) {
    u64 info = new_dict();
    if (why != 0) put(info, error.constant(error.DEBUG_DESCRIPTION), why);
    u64 e = error.make(error.constant(error.DOMAIN_COCOA), code, info);
    object.release(info);
    return e;
}
u64 text(str a) { return string.from_str(a); }
// "a" + b (a CF string, may be 0) + "c" (+1).
u64 text3(str a, u64 b, str c) {
    u64 m = string.empty_mutable();
    string.append_str(m, a);
    if (b != 0) string.append(m, b);
    string.append_str(m, c);
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return r;
}

// Geometry for every coder (Foundation's NSCoder additions): stored as
// the strings NSStringFromPoint, NSStringFromSize and NSStringFromRect
// write (autoreleased: the coder keeps what it encodes).
extern "C" geometry.Point quasar_NSCoder_decodePoint(u64 c, u64 cmd, u64 key) {
    u64 s = fbase.send1(c, sel("decodeObjectForKey:"), key);
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return geometry.Point{0.0, 0.0};
    return fgeometry.quasar_NSPointFromString(s);
}
extern "C" geometry.Size quasar_NSCoder_decodeSize(u64 c, u64 cmd, u64 key) {
    u64 s = fbase.send1(c, sel("decodeObjectForKey:"), key);
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return geometry.Size{0.0, 0.0};
    return fgeometry.quasar_NSSizeFromString(s);
}
extern "C" geometry.Rect quasar_NSCoder_decodeRect(u64 c, u64 cmd, u64 key) {
    u64 s = fbase.send1(c, sel("decodeObjectForKey:"), key);
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    return fgeometry.quasar_NSRectFromString(s);
}
extern "C" void quasar_NSCoder_encodePoint(u64 c, u64 cmd, geometry.Point p, u64 key) {
    u64 s = fgeometry.quasar_NSStringFromPoint(p);
    dispatch.send2(c, sel("encodeObject:forKey:"), s, key);
}
extern "C" void quasar_NSCoder_encodeSize(u64 c, u64 cmd, geometry.Size z, u64 key) {
    u64 s = fgeometry.quasar_NSStringFromSize(z);
    dispatch.send2(c, sel("encodeObject:forKey:"), s, key);
}
extern "C" void quasar_NSCoder_encodeRect(u64 c, u64 cmd, geometry.Rect r, u64 key) {
    u64 s = fgeometry.quasar_NSStringFromRect(r);
    dispatch.send2(c, sel("encodeObject:forKey:"), s, key);
}

// ---- NSKeyedArchiver -------------------------------------------------------------------------

// isa; +8 $objects (mutable array); +16 object -> index + 1 (identity, no
// retain); +24 the objects written (retained, so their addresses stay
// theirs); +32 the dictionary being filled; +40 class name -> index + 1;
// +48 flags; +56 $top; +64 the finished archive (CFData); +72 the
// NSMutableData given to -initForWritingWithMutableData: (retained);
// +80 the failure (CFError, +1).
constexpr u32 A_SIZE = 88;
constexpr u64 A_SECURE = 1;
constexpr u64 A_FINISHED = 2;
constexpr u64 A_XML = 4;
constexpr u64 A_RAISE = 8;
constexpr u64 A_FAILED = 16;
u64 af(u64 a) { return classes.rd(a + 48); }
void set_af(u64 a, u64 f) { classes.wr(a + 48, f); }

u64 archiver_fill(u64 a, bool secure, bool raise) {
    classes.wr(a + 8, new_array());
    classes.wr(a + 16, dictionary.quasar_CFDictionaryCreateMutable(0, 0, 0, 0));
    classes.wr(a + 24, new_array());
    u64 top = new_dict();
    classes.wr(a + 56, top);
    classes.wr(a + 32, top);
    classes.wr(a + 40, dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), 0));
    set_af(a, (secure ? A_SECURE : 0) | (raise ? A_RAISE : 0));
    array.append(classes.rd(a + 8), s(S_NULL));
    return a;
}

// Records a failure; raises when the archiver's policy says so.
void archive_fail(u64 a, i64 code, u64 why) {
    if ((af(a) & A_FAILED) != 0) {
        object.release(why);
        return;
    }
    set_af(a, af(a) | A_FAILED);
    classes.wr(a + 80, cocoa_error(code, why));
    if ((af(a) & A_RAISE) != 0) {
        throw_named(S_ARCHIVE_EXCEPTION, why);
    }
    object.release(why);
}

// The index of the class entry for name with superclass names chain
// ("A,B,NSObject"), made on first use.
u64 class_index(u64 a, u64 name, u64 chain) {
    u64 map = classes.rd(a + 40);
    u64 have = get(map, name);
    if (have != 0) return have - 1;
    u64 d = new_dict();
    put(d, s(S_CLASSNAME), name);
    put(d, s(S_CLASSES), chain);
    u64 objs = classes.rd(a + 8);
    u64 n = u64(array.count(objs));
    array.append(objs, d);
    object.release(d);
    put(map, name, n + 1);
    return n;
}
u64 builtin_class(u64 a, str names) {
    u64 chain = new_array();
    usize start = 0;
    for (usize i = 0; i <= names.len; i++) {
        if (i == names.len || names[i] == u8(',')) {
            u64 n = string.from_str(names.sub(start, i));
            array.append(chain, n);
            object.release(n);
            start = i + 1;
        }
    }
    u64 r = class_index(a, array.value(chain, 0), chain);
    object.release(chain);
    return r;
}
u64 runtime_class(u64 a, u64 c) {
    u64 chain = new_array();
    u64 k = c;
    u32 guard = 0;
    while (k != 0 && guard < 1000) {
        u64 n = cstring(api.quasar_class_getName(k));
        array.append(chain, n);
        object.release(n);
        k = classes.superclass(k);
        guard++;
    }
    u64 r = class_index(a, array.value(chain, 0), chain);
    object.release(chain);
    return r;
}
// A dictionary entry with class index ci (+1).
u64 entry(u64 a, u64 ci) {
    u64 d = new_dict();
    put_owned(d, s(S_CLASS), uid(ci));
    return d;
}
// An array of UIDs for the values of CF array or set o (+1).
u64 uids_of(u64 a, u64 o, bool is_set, u32 depth) {
    u64 r = new_array();
    i64 n = is_set ? set.count(o) : array.count(o);
    for (i64 i = 0; i < n; i++) {
        u64 v = is_set ? set.value_at(o, i) : array.value(o, i);
        u64 u = uid(encode(a, v, depth + 1));
        array.append(r, u);
        object.release(u);
    }
    return r;
}

// The index of o in $objects, writing it first if needed.
u64 encode(u64 a, u64 o, u32 depth) {
    if (o == 0 || (af(a) & A_FAILED) != 0) return 0;
    u64 ids = classes.rd(a + 16);
    u64 have = get(ids, o);
    if (have != 0) return have - 1;
    if (depth > MAX_DEPTH) {
        archive_fail(a, E_INVALID, text("objects nested deeper than 512 levels"));
        return 0;
    }
    u64 objs = classes.rd(a + 8);
    u64 n = u64(array.count(objs));
    array.append(objs, s(S_NULL));      // the slot, filled below
    put(ids, o, n + 1);
    array.append(classes.rd(a + 24), o);
    u64 t = base.type_of(o);
    u64 e = 0;
    if (t == base.TYPE_STRING) {
        if (mutable(o)) {
            e = entry(a, builtin_class(a, "NSMutableString,NSString,NSObject"));
            put_owned(e, s(S_NS_STRING), string.quasar_CFStringCreateCopy(0, o));
        } else {
            e = string.quasar_CFStringCreateCopy(0, o);
        }
    } else if (t == base.TYPE_NUMBER || t == base.TYPE_BOOLEAN) {
        object.retain(o);
        e = o;
    } else if (t == base.TYPE_DATA) {
        u64 copy = cfdata.quasar_CFDataCreate(0, cfdata.bytes(o), cfdata.length(o));
        if (mutable(o)) {
            e = entry(a, builtin_class(a, "NSMutableData,NSData,NSObject"));
            put_owned(e, s(S_NS_DATA), copy);
        } else {
            e = copy;
        }
    } else if (t == base.TYPE_NULL) {
        e = entry(a, builtin_class(a, "NSNull,NSObject"));
    } else if (t == date.TYPE) {
        e = entry(a, builtin_class(a, "NSDate,NSObject"));
        put_owned(e, s(S_NS_TIME), number.make_double(date.quasar_CFDateGetAbsoluteTime(o)));
    } else if (t == base.TYPE_ARRAY) {
        e = entry(a, builtin_class(a, mutable(o) ? "NSMutableArray,NSArray,NSObject" : "NSArray,NSObject"));
        put_owned(e, s(S_NS_OBJECTS), uids_of(a, o, false, depth));
    } else if (t == base.TYPE_SET) {
        e = entry(a, builtin_class(a, mutable(o) ? "NSMutableSet,NSSet,NSObject" : "NSSet,NSObject"));
        put_owned(e, s(S_NS_OBJECTS), uids_of(a, o, true, depth));
    } else if (t == base.TYPE_DICTIONARY) {
        e = entry(a, builtin_class(a, mutable(o) ? "NSMutableDictionary,NSDictionary,NSObject" : "NSDictionary,NSObject"));
        u64 ks = new_array();
        u64 vs = new_array();
        for (i64 i = 0; i < dictionary.count(o); i++) {
            u64 ku = uid(encode(a, dictionary.key_at(o, i), depth + 1));
            u64 vu = uid(encode(a, dictionary.value_at(o, i), depth + 1));
            array.append(ks, ku);
            array.append(vs, vu);
            object.release(ku);
            object.release(vu);
        }
        put_owned(e, s(S_NS_KEYS), ks);
        put_owned(e, s(S_NS_OBJECTS), vs);
    } else if (t == url.TYPE) {
        e = entry(a, builtin_class(a, "NSURL,NSObject"));
        u64 b = url.base_of(o);
        put_owned(e, s(S_NS_BASE), uid(b != 0 ? encode(a, b, depth + 1) : 0));
        put_owned(e, s(S_NS_RELATIVE), uid(encode(a, url.text_of(o), depth + 1)));
    } else if (t == 0 && fbase.kind_of(o, fbase.cls(fbase.NSUUID))) {
        e = entry(a, builtin_class(a, "NSUUID,NSObject"));
        put_owned(e, s(S_NS_UUID), cfdata.quasar_CFDataCreate(0, o + 8, 16));
    } else {
        // Any other object archives itself.
        u64 c = classes.isa(o);
        if ((af(a) & A_SECURE) != 0 && !supports_secure(c)) {
            archive_fail(a, E_INVALID, text3("This coder requires that archived objects support secure coding: class '", cstring(api.quasar_class_getName(c)), "' does not"));
            return 0;
        }
        e = new_dict();
        u64 saved = classes.rd(a + 32);
        classes.wr(a + 32, e);
        u64 ignored = fbase.send1(o, sel("encodeWithCoder:"), a);
        classes.wr(a + 32, saved);
        put_owned(e, s(S_CLASS), uid(runtime_class(a, c)));
    }
    array.quasar_CFArraySetValueAtIndex(objs, i64(n), e);
    object.release(e);
    return n;
}

void need_key(u64 key, str what) {
    if (key == 0 || base.type_of(key) != base.TYPE_STRING) {
        u64 m = text3("*** -[NSKeyedArchiver ", 0, what);
        u64 r = text3("", m, "]: key is nil or not a string");
        object.release(m);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, r);
    }
}
void need_open(u64 a) {
    if ((af(a) & A_FINISHED) != 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSKeyedArchiver encode...]: archive already finished, cannot encode anything more");
}
// Sets key in the dictionary being filled to v (+1, consumed).
void encode_put(u64 a, u64 key, u64 v) {
    put_owned(classes.rd(a + 32), key, v);
}

extern "C" void quasar_NSKA_encodeObject(u64 a, u64 cmd, u64 o, u64 key) {
    need_key(key, "encodeObject:forKey:");
    need_open(a);
    u64 n = encode(a, o, 1);
    encode_put(a, key, uid(n));
}
extern "C" void quasar_NSKA_encodeBool(u64 a, u64 cmd, u8 v, u64 key) {
    need_key(key, "encodeBool:forKey:");
    need_open(a);
    u64 b = v != 0 ? number.true_obj() : number.false_obj();
    object.retain(b);
    encode_put(a, key, b);
}
extern "C" void quasar_NSKA_encodeInt(u64 a, u64 cmd, i32 v, u64 key) {
    need_key(key, "encodeInt:forKey:");
    need_open(a);
    encode_put(a, key, number.make_int(i64(v)));
}
extern "C" void quasar_NSKA_encodeInt64(u64 a, u64 cmd, i64 v, u64 key) {
    need_key(key, "encodeInt64:forKey:");
    need_open(a);
    encode_put(a, key, number.make_int(v));
}
extern "C" void quasar_NSKA_encodeDouble(u64 a, u64 cmd, f64 v, u64 key) {
    need_key(key, "encodeDouble:forKey:");
    need_open(a);
    encode_put(a, key, number.make_double(v));
}
extern "C" void quasar_NSKA_encodeFloat(u64 a, u64 cmd, f32 v, u64 key) {
    need_key(key, "encodeFloat:forKey:");
    need_open(a);
    encode_put(a, key, number.make_double(f64(v)));
}
extern "C" void quasar_NSKA_encodeBytes(u64 a, u64 cmd, u64 p, u64 n, u64 key) {
    need_key(key, "encodeBytes:length:forKey:");
    need_open(a);
    encode_put(a, key, cfdata.quasar_CFDataCreate(0, p, base.int64(n)));
}

// Writes the archive (once).
void finish(u64 a) {
    if ((af(a) & A_FINISHED) != 0) return;
    set_af(a, af(a) | A_FINISHED);
    if ((af(a) & A_FAILED) != 0) return;
    u64 root = new_dict();
    put(root, s(S_ARCHIVER), s(S_NSKEYEDARCHIVER));
    put_owned(root, s(S_VERSION), number.make_int(100000));
    put(root, s(S_TOP), classes.rd(a + 56));
    put(root, s(S_OBJECTS), classes.rd(a + 8));
    Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
    bool ok = plist.write(root, (af(a) & A_XML) != 0 ? plist.FORMAT_XML : plist.FORMAT_BINARY, &mut out);
    object.release(root);
    if (!ok) {
        archive_fail(a, E_INVALID, text("the archive cannot be written as a property list"));
        return;
    }
    u64 d = 0;
    unsafe { d = cfdata.quasar_CFDataCreate(0, u64(addr(out.as_slice().as_ptr())), i64(out.len())); }
    classes.wr(a + 64, d);
    u64 into = classes.rd(a + 72);
    if (into != 0) cfdata.quasar_CFDataAppendBytes(into, cfdata.bytes(d), cfdata.length(d));
}
extern "C" void quasar_NSKA_finishEncoding(u64 a, u64 cmd) { finish(a); }
extern "C" u64 quasar_NSKA_encodedData(u64 a, u64 cmd) {
    finish(a);
    return classes.rd(a + 64);
}
extern "C" u64 quasar_NSKA_initRequiringSecureCoding(u64 a, u64 cmd, u8 secure) { return archiver_fill(a, secure != 0, true); }
extern "C" u64 quasar_NSKA_init(u64 a, u64 cmd) { return archiver_fill(a, true, true); }
extern "C" u64 quasar_NSKA_initForWritingWithMutableData(u64 a, u64 cmd, u64 d) {
    if (d == 0 || base.type_of(d) != base.TYPE_DATA || !mutable(d)) {
        fbase.release(a);
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSKeyedArchiver initForWritingWithMutableData:]: data is nil or not mutable");
    }
    archiver_fill(a, false, true);
    object.retain(d);
    classes.wr(a + 72, d);
    return a;
}
extern "C" u8 quasar_NSKA_requiresSecureCoding(u64 a, u64 cmd) { return (af(a) & A_SECURE) != 0 ? 1 : 0; }
extern "C" void quasar_NSKA_setRequiresSecureCoding(u64 a, u64 cmd, u8 v) { set_af(a, v != 0 ? af(a) | A_SECURE : af(a) & ~A_SECURE); }
extern "C" u64 quasar_NSKA_outputFormat(u64 a, u64 cmd) { return (af(a) & A_XML) != 0 ? 100 : 200; }
extern "C" void quasar_NSKA_setOutputFormat(u64 a, u64 cmd, u64 f) {
    if (f == 100) set_af(a, af(a) | A_XML);
    else if (f == 200) set_af(a, af(a) & ~A_XML);
    else fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSKeyedArchiver setOutputFormat:]: the format must be XML or binary");
}
// +32 (the dictionary being filled) is $top or an entry held elsewhere;
// +48 is the flags.
extern "C" void quasar_NSKA_dealloc(u64 a, u64 cmd) {
    u64[8] offs = {8, 16, 24, 40, 56, 64, 72, 80};
    for (usize i = 0; i < 8; i++) {
        u64 v = classes.rd(a + offs[i]);
        if (v != 0) object.release(v);
    }
    nsobject.dispose(a);
}

// +archivedDataWithRootObject:requiringSecureCoding:error:
u64 archive(u64 root, bool secure, u64 err) {
    if (err != 0) classes.wr(err, 0);
    u64 a = archiver_fill(nsobject.create(fbase.cls(fbase.NSKEYEDARCHIVER), 0), secure, false);
    u64 n = encode(a, root, 1);
    if ((af(a) & A_FAILED) == 0) encode_put(a, s(S_ROOT), uid(n));
    finish(a);
    u64 r = classes.rd(a + 64);
    if (r != 0) {
        object.retain(r);
        r = fbase.ar(r);
    } else if (err != 0 && classes.rd(a + 80) != 0) {
        object.retain(classes.rd(a + 80));
        classes.wr(err, fbase.ar(classes.rd(a + 80)));
    }
    fbase.release(a);
    return r;
}
extern "C" u64 quasar_NSKA_archivedDataSecure(u64 c, u64 cmd, u64 root, u8 secure, u64 err) { return archive(root, secure != 0, err); }
extern "C" u64 quasar_NSKA_archivedData(u64 c, u64 cmd, u64 root) {
    u64 e = 0;
    u64 r = archive(root, false, u64(addr(&mut e)));
    if (r == 0) {
        u64 why = e != 0 ? error.info_value(e, error.DEBUG_DESCRIPTION) : 0;
        if (why != 0) object.retain(why);
        throw_named(S_ARCHIVE_EXCEPTION, why != 0 ? why : text("the object cannot be archived"));
    }
    return r;
}
extern "C" u8 quasar_NSKA_archiveRootObjectToFile(u64 c, u64 cmd, u64 root, u64 path) {
    u64 d = quasar_NSKA_archivedData(c, cmd, root);
    if (d == 0 || path == 0) return 0;
    return u8(dispatch.send2(d, sel("writeToFile:atomically:"), path, 1) & 0xff);
}

// ---- NSKeyedUnarchiver -----------------------------------------------------------------------

// isa; +8 the archive (dictionary, +1); +16 $objects (+0, inside it);
// +24 the decoded objects (C array of n words, each +1 or 0); +32 their
// states (C array of n bytes: 0 not yet, 1 being decoded, 2 done, 3 a
// custom object being initialized); +40 the dictionary being read (+0);
// +48 flags; +56 the failure (CFError, +1); +64 the classes allowed now
// (a CF array of classes, +0, or 0 for any); +72 depth; +80 n.
constexpr u32 U_SIZE = 88;
constexpr u64 U_SECURE = 1;
constexpr u64 U_FAILED = 2;
constexpr u64 U_RETURN = 4;     // NSDecodingFailurePolicySetErrorAndReturn
constexpr u64 U_FINISHED = 8;
u64 uf(u64 u) { return classes.rd(u + 48); }
void set_uf(u64 u, u64 f) { classes.wr(u + 48, f); }
u64 count_of(u64 u) { return classes.rd(u + 80); }
u64 slot(u64 u, u64 n) { return base.load64(classes.rd(u + 24) + n * 8); }
void set_slot(u64 u, u64 n, u64 v) { base.store64(classes.rd(u + 24) + n * 8, v); }
u8 state(u64 u, u64 n) { return base.load8(classes.rd(u + 32) + n); }
void set_state(u64 u, u64 n, u8 v) { base.store8(classes.rd(u + 32) + n, v); }

void unarchive_fail(u64 u, i64 code, u64 why) {
    if ((uf(u) & U_FAILED) != 0) {
        object.release(why);
        return;
    }
    set_uf(u, uf(u) | U_FAILED);
    if (classes.rd(u + 56) != 0) object.release(classes.rd(u + 56));
    classes.wr(u + 56, cocoa_error(code, why));
    if ((uf(u) & U_RETURN) == 0) {
        throw_named(S_UNARCHIVE_EXCEPTION, why);
    }
    object.release(why);
}

// Reads data d as a keyed archive into u; false (and a failure) when it
// is not one.
bool unarchiver_fill(u64 u, u64 d, bool secure, bool return_errors) {
    set_uf(u, (secure ? U_SECURE : 0) | (return_errors ? U_RETURN : 0));
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) {
        unarchive_fail(u, E_CORRUPT, text("the data is nil or not an NSData"));
        return false;
    }
    u64 e = 0;
    u64 r = plist.read_data(d, plist.IMMUTABLE, 0, u64(addr(&mut e)));
    if (r == 0) {
        u64 why = e != 0 ? error.info_value(e, error.DEBUG_DESCRIPTION) : 0;
        u64 m = text3("the data is not a property list (", why, ")");
        if (e != 0) object.release(e);
        unarchive_fail(u, E_CORRUPT, m);
        return false;
    }
    classes.wr(u + 8, r);
    u64 objs = get(r, s(S_OBJECTS));
    u64 top = get(r, s(S_TOP));
    u64 ver = get(r, s(S_VERSION));
    if (base.type_of(r) != base.TYPE_DICTIONARY || !object.equal(get(r, s(S_ARCHIVER)), s(S_NSKEYEDARCHIVER)) ||
        objs == 0 || base.type_of(objs) != base.TYPE_ARRAY || top == 0 || base.type_of(top) != base.TYPE_DICTIONARY ||
        ver == 0 || base.type_of(ver) != base.TYPE_NUMBER || number.as_double(ver) != 100000.0) {
        unarchive_fail(u, E_CORRUPT, text("the data is not a keyed archive (missing or wrong $archiver, $version, $objects or $top)"));
        return false;
    }
    u64 n = u64(array.count(objs));
    classes.wr(u + 16, objs);
    classes.wr(u + 24, base.mem_zalloc(usize(n * 8 + 8)));
    classes.wr(u + 32, base.mem_zalloc(usize(n + 8)));
    classes.wr(u + 80, n);
    classes.wr(u + 40, top);
    return true;
}

// Whether class c may be decoded now.
bool allowed(u64 u, u64 c, u64 name) {
    u64 list = classes.rd(u + 64);
    bool secure = (uf(u) & U_SECURE) != 0;
    if (list != 0 && array.count(list) > 0) {
        bool any = false;
        for (i64 i = 0; i < array.count(list) && !any; i++) any = is_kind(c, array.value(list, i));
        if (!any) {
            unarchive_fail(u, E_CORRUPT, text3("value was of unexpected class '", name, "'"));
            return false;
        }
    }
    if (secure && !supports_secure(c)) {
        unarchive_fail(u, E_CORRUPT, text3("class '", name, "' does not support secure coding"));
        return false;
    }
    return true;
}
bool allowed_builtin(u64 u, u32 id, str name) {
    u64 n = text(name);
    bool r = allowed(u, fbase.cls(id), n);
    object.release(n);
    return r;
}

// The object (+0, kept by u) for UID n, or 0.
u64 decode_index(u64 u, u64 n) {
    if ((uf(u) & U_FAILED) != 0 || n == 0) return 0;
    if (n >= count_of(u)) {
        unarchive_fail(u, E_CORRUPT, text("an object reference past the end of $objects"));
        return 0;
    }
    u8 st = state(u, n);
    u64 e = array.value(classes.rd(u + 16), i64(n));
    if (st == 3) return slot(u, n);
    if (st == 1) {
        unarchive_fail(u, E_CORRUPT, text("a collection that contains itself"));
        return 0;
    }
    if (st == 2) {
        // Decoded before: the class check still applies here.
        u64 v = slot(u, n);
        if (v != 0) {
            u64 c = v == number.null_obj() ? fbase.cls(fbase.NSNULL) : classes.isa(v);
            u64 cn = cstring(api.quasar_class_getName(c));
            bool ok = allowed(u, c, cn);
            object.release(cn);
            if (!ok) return 0;
        }
        return v;
    }
    u64 depth = classes.rd(u + 72);
    if (depth >= u64(MAX_DEPTH)) {
        unarchive_fail(u, E_CORRUPT, text("objects nested deeper than 512 levels"));
        return 0;
    }
    classes.wr(u + 72, depth + 1);
    set_state(u, n, 1);
    u64 r = decode_entry(u, n, e);
    if (state(u, n) != 2) {
        set_slot(u, n, r);
        set_state(u, n, 2);
    }
    classes.wr(u + 72, depth);
    return (uf(u) & U_FAILED) != 0 ? 0 : slot(u, n);
}

// The object (+1) at UID u_obj (a { CF$UID } dictionary) inside entry
// decoding; 0 for $null or a failure.
u64 decode_ref(u64 u, u64 ref) {
    i64 n = uid_of(ref);
    if (n < 0) {
        unarchive_fail(u, E_CORRUPT, text("an object reference that is not a UID"));
        return 0;
    }
    u64 v = decode_index(u, u64(n));
    if (v != 0) object.retain(v);
    return v;
}
// The objects (+1 CF array, may hold no nil) of an NS.objects/NS.keys
// array of UIDs; 0 on failure.
u64 decode_refs(u64 u, u64 refs) {
    if (refs == 0 || base.type_of(refs) != base.TYPE_ARRAY) {
        unarchive_fail(u, E_CORRUPT, text("a collection without its objects"));
        return 0;
    }
    u64 r = new_array();
    for (i64 i = 0; i < array.count(refs); i++) {
        u64 v = decode_ref(u, array.value(refs, i));
        if (v == 0) {
            if ((uf(u) & U_FAILED) == 0) unarchive_fail(u, E_CORRUPT, text("a collection holding nil"));
            object.release(r);
            return 0;
        }
        array.append(r, v);
        object.release(v);
    }
    return r;
}
bool named(u64 name, str t) {
    if (name == 0 || base.type_of(name) != base.TYPE_STRING) return false;
    buf.Buf b = buf.make();
    string.utf8(name, &mut b);
    bool r = base.same(buf.view(&b), t);
    buf.release(&mut b);
    return r;
}

// The object (+1) for entry e at index n, or 0.
u64 decode_entry(u64 u, u64 n, u64 e) {
    u64 t = base.type_of(e);
    if (t == base.TYPE_STRING) {
        if (!allowed_builtin(u, fbase.NSSTRING, "NSString")) return 0;
        object.retain(e);
        return e;
    }
    if (t == base.TYPE_NUMBER || t == base.TYPE_BOOLEAN) {
        if (!allowed_builtin(u, fbase.NSNUMBER, "NSNumber")) return 0;
        object.retain(e);
        return e;
    }
    if (t == base.TYPE_DATA) {
        if (!allowed_builtin(u, fbase.NSDATA, "NSData")) return 0;
        object.retain(e);
        return e;
    }
    if (t != base.TYPE_DICTIONARY) {
        unarchive_fail(u, E_CORRUPT, text("an object of a type archives do not have"));
        return 0;
    }
    i64 ci = uid_of(get(e, s(S_CLASS)));
    u64 cd = ci > 0 && u64(ci) < count_of(u) ? array.value(classes.rd(u + 16), ci) : 0;
    u64 name = cd != 0 && base.type_of(cd) == base.TYPE_DICTIONARY ? get(cd, s(S_CLASSNAME)) : 0;
    if (name == 0 || base.type_of(name) != base.TYPE_STRING) {
        unarchive_fail(u, E_CORRUPT, text("an object without a valid $class"));
        return 0;
    }
    u64 c = class_named(name);
    if (c == 0) {
        unarchive_fail(u, E_CORRUPT, text3("cannot decode object of class (", name, ")"));
        return 0;
    }
    if (!allowed(u, c, name)) return 0;
    bool m = named(name, "NSMutableString") || named(name, "NSMutableArray") || named(name, "NSMutableDictionary") ||
             named(name, "NSMutableSet") || named(name, "NSMutableData");
    if (named(name, "NSString") || named(name, "NSMutableString")) {
        u64 v = get(e, s(S_NS_STRING));
        if (v == 0 || base.type_of(v) != base.TYPE_STRING) {
            unarchive_fail(u, E_CORRUPT, text("a string without NS.string"));
            return 0;
        }
        if (!m) {
            object.retain(v);
            return v;
        }
        u64 r = string.empty_mutable();
        string.append(r, v);
        return r;
    }
    if (named(name, "NSData") || named(name, "NSMutableData")) {
        u64 v = get(e, s(S_NS_DATA));
        if (v == 0 || base.type_of(v) != base.TYPE_DATA) {
            unarchive_fail(u, E_CORRUPT, text("data without NS.data"));
            return 0;
        }
        if (!m) return cfdata.quasar_CFDataCreate(0, cfdata.bytes(v), cfdata.length(v));
        u64 r = cfdata.quasar_CFDataCreateMutable(0, 0);
        cfdata.quasar_CFDataAppendBytes(r, cfdata.bytes(v), cfdata.length(v));
        return r;
    }
    if (named(name, "NSDate")) {
        u64 v = get(e, s(S_NS_TIME));
        if (v == 0 || base.type_of(v) != base.TYPE_NUMBER) {
            unarchive_fail(u, E_CORRUPT, text("a date without NS.time"));
            return 0;
        }
        return date.make(number.as_double(v));
    }
    if (named(name, "NSNull")) {
        object.retain(number.null_obj());
        return number.null_obj();
    }
    if (named(name, "NSArray") || named(name, "NSMutableArray")) {
        u64 items = decode_refs(u, get(e, s(S_NS_OBJECTS)));
        if (items == 0) return 0;
        if (m) return items;
        u64 r = array.quasar_CFArrayCreateCopy(0, items);
        object.release(items);
        return r;
    }
    if (named(name, "NSSet") || named(name, "NSMutableSet")) {
        u64 items = decode_refs(u, get(e, s(S_NS_OBJECTS)));
        if (items == 0) return 0;
        u64 r = set.create(base.TYPE_SET, 0, 0, object.key_callbacks(), true);
        for (i64 i = 0; i < array.count(items); i++) set.add(r, array.value(items, i));
        object.release(items);
        if (m) return r;
        u64 f = set.copy(r, false);
        object.release(r);
        return f;
    }
    if (named(name, "NSDictionary") || named(name, "NSMutableDictionary")) {
        u64 ks = decode_refs(u, get(e, s(S_NS_KEYS)));
        u64 vs = ks != 0 ? decode_refs(u, get(e, s(S_NS_OBJECTS))) : 0;
        if (ks == 0 || vs == 0 || array.count(ks) != array.count(vs)) {
            if ((uf(u) & U_FAILED) == 0) unarchive_fail(u, E_CORRUPT, text("a dictionary whose keys and objects do not pair up"));
            if (ks != 0) object.release(ks);
            if (vs != 0) object.release(vs);
            return 0;
        }
        u64 r = new_dict();
        for (i64 i = 0; i < array.count(ks); i++) put(r, array.value(ks, i), array.value(vs, i));
        object.release(ks);
        object.release(vs);
        if (m) return r;
        u64 f = dictionary.quasar_CFDictionaryCreateCopy(0, r);
        object.release(r);
        return f;
    }
    if (named(name, "NSUUID")) {
        u64 v = get(e, s(S_NS_UUID));
        if (v == 0 || base.type_of(v) != base.TYPE_DATA || cfdata.length(v) != 16) {
            unarchive_fail(u, E_CORRUPT, text("a UUID without 16 bytes of NS.uuidbytes"));
            return 0;
        }
        u64 o = nsobject.create(fbase.cls(fbase.NSUUID), 0);
        base.copy(o + 8, cfdata.bytes(v), 16);
        return o;
    }
    if (named(name, "NSURL")) {
        u64 rel = decode_ref(u, get(e, s(S_NS_RELATIVE)));
        if (rel == 0 || base.type_of(rel) != base.TYPE_STRING) {
            if (rel != 0) object.release(rel);
            if ((uf(u) & U_FAILED) == 0) unarchive_fail(u, E_CORRUPT, text("a URL without its NS.relative string"));
            return 0;
        }
        u64 b = 0;
        if (get(e, s(S_NS_BASE)) != 0) {
            b = decode_ref(u, get(e, s(S_NS_BASE)));
            if (b != 0 && !url.is_url(b)) {
                object.release(b);
                object.release(rel);
                unarchive_fail(u, E_CORRUPT, text("a URL whose NS.base is not a URL"));
                return 0;
            }
        }
        if ((uf(u) & U_FAILED) != 0) {
            object.release(rel);
            if (b != 0) object.release(b);
            return 0;
        }
        buf.Buf t = buf.make();
        string.utf8(rel, &mut t);
        u64 r = url.from_text(buf.view(&t), b);
        buf.release(&mut t);
        object.release(rel);
        if (b != 0) object.release(b);
        if (r == 0) unarchive_fail(u, E_CORRUPT, text("a URL whose NS.relative is not a URI reference"));
        return r;
    }
    // A program's class: +alloc, then -initWithCoder: with this entry's
    // keys. The allocated object is what a reference back to it gets
    // while it is initialized.
    // (A damaged archive can name any class: one that does not decode
    // itself is refused rather than sent -initWithCoder:.)
    if (dispatch.responds(c, sel("alloc")) == 0 || !has_instance_method(c, sel("initWithCoder:"))) {
        unarchive_fail(u, E_CORRUPT, text3("class (", name, ") does not decode itself"));
        return 0;
    }
    u64 o = fbase.send0(c, sel("alloc"));
    set_slot(u, n, o);
    set_state(u, n, 3);
    u64 saved = classes.rd(u + 40);
    u64 saved_allowed = classes.rd(u + 64);
    classes.wr(u + 40, e);
    u64 r = fbase.send1(o, sel("initWithCoder:"), u);
    classes.wr(u + 40, saved);
    classes.wr(u + 64, saved_allowed);
    set_slot(u, n, r);
    set_state(u, n, 2);
    return r;
}

u64 value_for(u64 u, u64 key) {
    if (key == 0 || (uf(u) & U_FINISHED) != 0) return 0;
    return get(classes.rd(u + 40), key);
}
// decodeObject...ForKey: with the allowed classes list (0: any).
u64 decode_key(u64 u, u64 key, u64 list) {
    u64 ref = value_for(u, key);
    if (ref == 0 || (uf(u) & U_FAILED) != 0) return 0;
    u64 saved = classes.rd(u + 64);
    classes.wr(u + 64, list);
    i64 n = uid_of(ref);
    u64 r = 0;
    if (n < 0) {
        unarchive_fail(u, E_CORRUPT, text3("the value for key '", key, "' is not an object reference"));
    } else {
        r = decode_index(u, u64(n));
    }
    classes.wr(u + 64, saved);
    return r;
}
extern "C" u64 quasar_NSKU_decodeObject(u64 u, u64 cmd, u64 key) { return decode_key(u, key, 0); }
extern "C" u64 quasar_NSKU_decodeObjectOfClass(u64 u, u64 cmd, u64 c, u64 key) {
    u64 list = new_array();
    if (c != 0) array.append(list, c);
    u64 r = decode_key(u, key, list);
    object.release(list);
    return r;
}
// The classes of an NSSet or NSArray (+1 CF array).
u64 class_list(u64 cs) {
    u64 list = new_array();
    if (cs == 0) return list;
    u64 t = base.type_of(cs);
    if (t == base.TYPE_SET) {
        for (i64 i = 0; i < set.count(cs); i++) array.append(list, set.value_at(cs, i));
    } else if (t == base.TYPE_ARRAY) {
        for (i64 i = 0; i < array.count(cs); i++) array.append(list, array.value(cs, i));
    }
    return list;
}
extern "C" u64 quasar_NSKU_decodeObjectOfClasses(u64 u, u64 cmd, u64 cs, u64 key) {
    u64 list = class_list(cs);
    u64 r = decode_key(u, key, list);
    object.release(list);
    return r;
}
extern "C" u8 quasar_NSKU_containsValueForKey(u64 u, u64 cmd, u64 key) { return value_for(u, key) != 0 ? 1 : 0; }
extern "C" u8 quasar_NSKU_decodeBool(u64 u, u64 cmd, u64 key) {
    u64 v = value_for(u, key);
    if (v == number.true_obj()) return 1;
    if (v != 0 && base.type_of(v) == base.TYPE_NUMBER) return number.as_double(v) != 0.0 ? 1 : 0;
    return 0;
}
i64 int_value(u64 u, u64 key, i64 lo, i64 hi) {
    u64 v = value_for(u, key);
    if (v == 0) return 0;
    if (v == number.true_obj()) return 1;
    if (v == number.false_obj()) return 0;
    if (base.type_of(v) != base.TYPE_NUMBER) {
        unarchive_fail(u, E_CORRUPT, text3("the value for key '", key, "' is not a number"));
        return 0;
    }
    if (number.is_float(v)) {
        f64 f = number.float_value(v);
        if (f != f || f < f64(lo) || f > f64(hi)) {
            unarchive_fail(u, E_CORRUPT, text3("the value for key '", key, "' does not fit the integer type"));
            return 0;
        }
        return i64(f);
    }
    i64 x = number.int_value(v);
    if (x < lo || x > hi) {
        unarchive_fail(u, E_CORRUPT, text3("the value for key '", key, "' does not fit the integer type"));
        return 0;
    }
    return x;
}
constexpr i64 I64_MIN = -9223372036854775807 - 1;
extern "C" i32 quasar_NSKU_decodeInt(u64 u, u64 cmd, u64 key) { return i32(int_value(u, key, -2147483648, 2147483647)); }
extern "C" i64 quasar_NSKU_decodeInt64(u64 u, u64 cmd, u64 key) { return int_value(u, key, I64_MIN, 9223372036854775807); }
f64 real_value(u64 u, u64 key) {
    u64 v = value_for(u, key);
    if (v == 0 || v == number.false_obj()) return 0.0;
    if (v == number.true_obj()) return 1.0;
    if (base.type_of(v) != base.TYPE_NUMBER) {
        unarchive_fail(u, E_CORRUPT, text3("the value for key '", key, "' is not a number"));
        return 0.0;
    }
    return number.as_double(v);
}
extern "C" f64 quasar_NSKU_decodeDouble(u64 u, u64 cmd, u64 key) { return real_value(u, key); }
extern "C" f32 quasar_NSKU_decodeFloat(u64 u, u64 cmd, u64 key) { return f32(real_value(u, key)); }
extern "C" u64 quasar_NSKU_decodeBytes(u64 u, u64 cmd, u64 key, u64 len) {
    u64 v = value_for(u, key);
    if (len != 0) base.store64(len, 0);
    if (v == 0) return 0;
    if (base.type_of(v) != base.TYPE_DATA) {
        unarchive_fail(u, E_CORRUPT, text3("the value for key '", key, "' is not bytes"));
        return 0;
    }
    if (len != 0) base.store64(len, u64(cfdata.length(v)));
    return cfdata.bytes(v);
}
extern "C" void quasar_NSKU_finishDecoding(u64 u, u64 cmd) { set_uf(u, uf(u) | U_FINISHED); }
extern "C" u8 quasar_NSKU_requiresSecureCoding(u64 u, u64 cmd) { return (uf(u) & U_SECURE) != 0 ? 1 : 0; }
extern "C" void quasar_NSKU_setRequiresSecureCoding(u64 u, u64 cmd, u8 v) { set_uf(u, v != 0 ? uf(u) | U_SECURE : uf(u) & ~U_SECURE); }
extern "C" i64 quasar_NSKU_decodingFailurePolicy(u64 u, u64 cmd) { return (uf(u) & U_RETURN) != 0 ? 1 : 0; }
extern "C" void quasar_NSKU_setDecodingFailurePolicy(u64 u, u64 cmd, i64 p) { set_uf(u, p == 1 ? uf(u) | U_RETURN : uf(u) & ~U_RETURN); }
extern "C" u64 quasar_NSKU_error(u64 u, u64 cmd) { return classes.rd(u + 56); }
extern "C" void quasar_NSKU_dealloc(u64 u, u64 cmd) {
    u64 n = count_of(u);
    if (classes.rd(u + 24) != 0) {
        for (u64 i = 0; i < n; i++) {
            u64 v = slot(u, i);
            if (v != 0 && state(u, i) == 2) fbase.release(v);
        }
        base.mem_free(classes.rd(u + 24));
        base.mem_free(classes.rd(u + 32));
    }
    if (classes.rd(u + 8) != 0) object.release(classes.rd(u + 8));
    if (classes.rd(u + 56) != 0) object.release(classes.rd(u + 56));
    nsobject.dispose(u);
}
// -initForReadingFromData:error: (secure, errors returned) and the
// deprecated -initForReadingWithData: (not secure; raises).
extern "C" u64 quasar_NSKU_initForReadingFromData(u64 u, u64 cmd, u64 d, u64 err) {
    if (err != 0) classes.wr(err, 0);
    if (!unarchiver_fill(u, d, true, true)) {
        if (err != 0 && classes.rd(u + 56) != 0) {
            object.retain(classes.rd(u + 56));
            classes.wr(err, fbase.ar(classes.rd(u + 56)));
        }
        fbase.release(u);
        return 0;
    }
    return u;
}
extern "C" u64 quasar_NSKU_initForReadingWithData(u64 u, u64 cmd, u64 d) {
    set_uf(u, U_RETURN);
    if (!unarchiver_fill(u, d, false, true)) {
        fbase.release(u);
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSKeyedUnarchiver initForReadingWithData:]: incomprehensible archive");
    }
    set_uf(u, uf(u) & ~U_RETURN);
    return u;
}

// The root object (+1 autoreleased) of data, with the classes allowed
// (0: any) and secure coding; errors returned at err.
u64 unarchive(u64 d, u64 list, bool secure, u64 err) {
    if (err != 0) classes.wr(err, 0);
    u64 u = nsobject.create(fbase.cls(fbase.NSKEYEDUNARCHIVER), 0);
    u64 r = 0;
    if (unarchiver_fill(u, d, secure, true)) {
        u64 key = s(S_ROOT);
        if (value_for(u, key) == 0) {
            unarchive_fail(u, E_NOT_FOUND, text("the archive has no root object"));
        } else {
            r = decode_key(u, key, list);
        }
    }
    if ((uf(u) & U_FAILED) != 0) {
        r = 0;
        if (err != 0 && classes.rd(u + 56) != 0) {
            object.retain(classes.rd(u + 56));
            classes.wr(err, fbase.ar(classes.rd(u + 56)));
        }
    }
    if (r != 0) r = fbase.ar(fbase.retain(r));
    fbase.release(u);
    return r;
}
extern "C" u64 quasar_NSKU_unarchivedObjectOfClass(u64 c, u64 cmd, u64 cls, u64 d, u64 err) {
    u64 list = new_array();
    if (cls != 0) array.append(list, cls);
    u64 r = unarchive(d, list, true, err);
    object.release(list);
    return r;
}
extern "C" u64 quasar_NSKU_unarchivedObjectOfClasses(u64 c, u64 cmd, u64 cs, u64 d, u64 err) {
    u64 list = class_list(cs);
    u64 r = unarchive(d, list, true, err);
    object.release(list);
    return r;
}
extern "C" u64 quasar_NSKU_unarchiveTopLevelObjectWithData(u64 c, u64 cmd, u64 d, u64 err) { return unarchive(d, 0, false, err); }
extern "C" u64 quasar_NSKU_unarchiveObjectWithData(u64 c, u64 cmd, u64 d) {
    u64 e = 0;
    u64 r = unarchive(d, 0, false, u64(addr(&mut e)));
    if (r == 0 && e != 0) {
        u64 why = error.info_value(e, error.DEBUG_DESCRIPTION);
        if (why != 0) object.retain(why);
        throw_named(S_UNARCHIVE_EXCEPTION, why != 0 ? why : text("incomprehensible archive"));
    }
    return r;
}
extern "C" u64 quasar_NSKU_unarchiveObjectWithFile(u64 c, u64 cmd, u64 path) {
    if (path == 0) return 0;
    u64 d = fbase.send1(fbase.cls(fbase.NSDATA), sel("dataWithContentsOfFile:"), path);
    if (d == 0) return 0;
    return quasar_NSKU_unarchiveObjectWithData(c, cmd, d);
}

// ---- NSCoder and secure coding of Quasar's classes -------------------------------------------

extern "C" u8 quasar_yes(u64 o, u64 cmd) { return 1; }
extern "C" u8 quasar_no(u64 o, u64 cmd) { return 0; }

public constexpr u32 COUNT = 3;
public str<'static> symbol_name(u32 i) {
    switch (i) {
        case 0: return "_NSInvalidArchiveOperationException";
        case 1: return "_NSInvalidUnarchiveOperationException";
        default: return "_NSKeyedArchiveRootObjectKey";
    }
}
public u64 address(u32 i) {
    if (i == 0) return cell(S_ARCHIVE_EXCEPTION);
    if (i == 1) return cell(S_UNARCHIVE_EXCEPTION);
    return cell(S_ROOT);
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_name(i), n)) return some(address(i));
    }
    return none;
}

public void install() {
    for (u32 i = 0; i < NSTRINGS; i++) u64 ignored = cell(i);
    u64 root = nsobject.class_object();
    u64 coder = fbase.define("NSCoder", root, 0, 8);
    fbase.set_cls(fbase.NSCODER, coder);
    fbase.im(coder, "allowsKeyedCoding", "c16@0:8", base.fn_addr(quasar_no));
    fbase.im(coder, "requiresSecureCoding", "c16@0:8", base.fn_addr(quasar_no));
    fbase.im(coder, "decodePointForKey:", "{CGPoint=dd}24@0:8@16", base.fn_addr(quasar_NSCoder_decodePoint));
    fbase.im(coder, "decodeSizeForKey:", "{CGSize=dd}24@0:8@16", base.fn_addr(quasar_NSCoder_decodeSize));
    fbase.im(coder, "decodeRectForKey:", "{CGRect={CGPoint=dd}{CGSize=dd}}24@0:8@16", base.fn_addr(quasar_NSCoder_decodeRect));
    fbase.im(coder, "encodePoint:forKey:", "v40@0:8{CGPoint=dd}16@32", base.fn_addr(quasar_NSCoder_encodePoint));
    fbase.im(coder, "encodeSize:forKey:", "v40@0:8{CGSize=dd}16@32", base.fn_addr(quasar_NSCoder_encodeSize));
    fbase.im(coder, "encodeRect:forKey:", "v56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSCoder_encodeRect));

    u64 ka = fbase.define("NSKeyedArchiver", coder, 0, A_SIZE);
    fbase.set_cls(fbase.NSKEYEDARCHIVER, ka);
    fbase.cm(ka, "archivedDataWithRootObject:requiringSecureCoding:error:", "@36@0:8@16c24^@28", base.fn_addr(quasar_NSKA_archivedDataSecure));
    fbase.cm(ka, "archivedDataWithRootObject:", "@24@0:8@16", base.fn_addr(quasar_NSKA_archivedData));
    fbase.cm(ka, "archiveRootObject:toFile:", "c32@0:8@16@24", base.fn_addr(quasar_NSKA_archiveRootObjectToFile));
    fbase.im(ka, "init", "@16@0:8", base.fn_addr(quasar_NSKA_init));
    fbase.im(ka, "initRequiringSecureCoding:", "@20@0:8c16", base.fn_addr(quasar_NSKA_initRequiringSecureCoding));
    fbase.im(ka, "initForWritingWithMutableData:", "@24@0:8@16", base.fn_addr(quasar_NSKA_initForWritingWithMutableData));
    fbase.im(ka, "dealloc", "v16@0:8", base.fn_addr(quasar_NSKA_dealloc));
    fbase.im(ka, "allowsKeyedCoding", "c16@0:8", base.fn_addr(quasar_yes));
    fbase.im(ka, "requiresSecureCoding", "c16@0:8", base.fn_addr(quasar_NSKA_requiresSecureCoding));
    fbase.im(ka, "setRequiresSecureCoding:", "v20@0:8c16", base.fn_addr(quasar_NSKA_setRequiresSecureCoding));
    fbase.im(ka, "outputFormat", "Q16@0:8", base.fn_addr(quasar_NSKA_outputFormat));
    fbase.im(ka, "setOutputFormat:", "v24@0:8Q16", base.fn_addr(quasar_NSKA_setOutputFormat));
    fbase.im(ka, "encodeObject:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_NSKA_encodeObject));
    fbase.im(ka, "encodeConditionalObject:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_NSKA_encodeObject));
    fbase.im(ka, "encodeBool:forKey:", "v28@0:8c16@20", base.fn_addr(quasar_NSKA_encodeBool));
    fbase.im(ka, "encodeInt:forKey:", "v28@0:8i16@20", base.fn_addr(quasar_NSKA_encodeInt));
    fbase.im(ka, "encodeInt32:forKey:", "v28@0:8i16@20", base.fn_addr(quasar_NSKA_encodeInt));
    fbase.im(ka, "encodeInt64:forKey:", "v32@0:8q16@24", base.fn_addr(quasar_NSKA_encodeInt64));
    fbase.im(ka, "encodeInteger:forKey:", "v32@0:8q16@24", base.fn_addr(quasar_NSKA_encodeInt64));
    fbase.im(ka, "encodeDouble:forKey:", "v32@0:8d16@24", base.fn_addr(quasar_NSKA_encodeDouble));
    fbase.im(ka, "encodeFloat:forKey:", "v28@0:8f16@20", base.fn_addr(quasar_NSKA_encodeFloat));
    fbase.im(ka, "encodeBytes:length:forKey:", "v40@0:8r*16Q24@32", base.fn_addr(quasar_NSKA_encodeBytes));
    fbase.im(ka, "finishEncoding", "v16@0:8", base.fn_addr(quasar_NSKA_finishEncoding));
    fbase.im(ka, "encodedData", "@16@0:8", base.fn_addr(quasar_NSKA_encodedData));

    u64 ku = fbase.define("NSKeyedUnarchiver", coder, 0, U_SIZE);
    fbase.set_cls(fbase.NSKEYEDUNARCHIVER, ku);
    fbase.cm(ku, "unarchivedObjectOfClass:fromData:error:", "@40@0:8#16@24^@32", base.fn_addr(quasar_NSKU_unarchivedObjectOfClass));
    fbase.cm(ku, "unarchivedObjectOfClasses:fromData:error:", "@40@0:8@16@24^@32", base.fn_addr(quasar_NSKU_unarchivedObjectOfClasses));
    fbase.cm(ku, "unarchiveTopLevelObjectWithData:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSKU_unarchiveTopLevelObjectWithData));
    fbase.cm(ku, "unarchiveObjectWithData:", "@24@0:8@16", base.fn_addr(quasar_NSKU_unarchiveObjectWithData));
    fbase.cm(ku, "unarchiveObjectWithFile:", "@24@0:8@16", base.fn_addr(quasar_NSKU_unarchiveObjectWithFile));
    fbase.im(ku, "initForReadingFromData:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSKU_initForReadingFromData));
    fbase.im(ku, "initForReadingWithData:", "@24@0:8@16", base.fn_addr(quasar_NSKU_initForReadingWithData));
    fbase.im(ku, "dealloc", "v16@0:8", base.fn_addr(quasar_NSKU_dealloc));
    fbase.im(ku, "allowsKeyedCoding", "c16@0:8", base.fn_addr(quasar_yes));
    fbase.im(ku, "requiresSecureCoding", "c16@0:8", base.fn_addr(quasar_NSKU_requiresSecureCoding));
    fbase.im(ku, "setRequiresSecureCoding:", "v20@0:8c16", base.fn_addr(quasar_NSKU_setRequiresSecureCoding));
    fbase.im(ku, "decodingFailurePolicy", "q16@0:8", base.fn_addr(quasar_NSKU_decodingFailurePolicy));
    fbase.im(ku, "setDecodingFailurePolicy:", "v24@0:8q16", base.fn_addr(quasar_NSKU_setDecodingFailurePolicy));
    fbase.im(ku, "error", "@16@0:8", base.fn_addr(quasar_NSKU_error));
    fbase.im(ku, "decodeObjectForKey:", "@24@0:8@16", base.fn_addr(quasar_NSKU_decodeObject));
    fbase.im(ku, "decodeObjectOfClass:forKey:", "@32@0:8#16@24", base.fn_addr(quasar_NSKU_decodeObjectOfClass));
    fbase.im(ku, "decodeObjectOfClasses:forKey:", "@32@0:8@16@24", base.fn_addr(quasar_NSKU_decodeObjectOfClasses));
    fbase.im(ku, "containsValueForKey:", "c24@0:8@16", base.fn_addr(quasar_NSKU_containsValueForKey));
    fbase.im(ku, "decodeBoolForKey:", "c24@0:8@16", base.fn_addr(quasar_NSKU_decodeBool));
    fbase.im(ku, "decodeIntForKey:", "i24@0:8@16", base.fn_addr(quasar_NSKU_decodeInt));
    fbase.im(ku, "decodeInt32ForKey:", "i24@0:8@16", base.fn_addr(quasar_NSKU_decodeInt));
    fbase.im(ku, "decodeInt64ForKey:", "q24@0:8@16", base.fn_addr(quasar_NSKU_decodeInt64));
    fbase.im(ku, "decodeIntegerForKey:", "q24@0:8@16", base.fn_addr(quasar_NSKU_decodeInt64));
    fbase.im(ku, "decodeDoubleForKey:", "d24@0:8@16", base.fn_addr(quasar_NSKU_decodeDouble));
    fbase.im(ku, "decodeFloatForKey:", "f24@0:8@16", base.fn_addr(quasar_NSKU_decodeFloat));
    fbase.im(ku, "decodeBytesForKey:returnedLength:", "r*32@0:8@16^Q24", base.fn_addr(quasar_NSKU_decodeBytes));
    fbase.im(ku, "finishDecoding", "v16@0:8", base.fn_addr(quasar_NSKU_finishDecoding));

    // The classes Quasar archives support secure coding.
    u32[11] ids = {fbase.NSSTRING, fbase.NSNUMBER, fbase.NSDATA, fbase.NSDATE, fbase.NSARRAY, fbase.NSDICTIONARY,
                   fbase.NSSET, fbase.NSNULL, fbase.NSUUID, fbase.NSURL, fbase.NSVALUE};
    for (usize i = 0; i < 11; i++) fbase.cm(fbase.cls(ids[i]), "supportsSecureCoding", "c16@0:8", base.fn_addr(quasar_yes));
}
