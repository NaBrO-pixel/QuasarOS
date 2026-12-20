// emulator.objc.fvalue: NSValue, NSNumber, NSNull, NSData and
// NSMutableData over CFNumber, CFBoolean, CFNull and CFData
// (docs/OBJC_RUNTIME.md §7, milestone O5).
//
// __NSCFNumber and __NSCFBoolean (CFNumber's and CFBoolean's slots) are
// subclasses of NSNumber; numberWithBool: gives kCFBooleanTrue and
// kCFBooleanFalse, as on macOS. NSNull is CFNull's slot itself, and +null
// is kCFNull. __NSCFData is a subclass of NSMutableData. A number keeps the
// storage type it was made with (CFNumber's rule), which objCType reports.
@mode(controlled) module emulator.objc.fvalue;
import emulator.libraries.cf.base;
import emulator.libraries.cf.data;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

// ---- numbers ------------------------------------------------------------------------------

bool is_bool(u64 o) { return base.type_of(o) == base.TYPE_BOOLEAN; }
bool is_number(u64 o) { return base.type_of(o) == base.TYPE_NUMBER || is_bool(o); }

i64 as_int(u64 o) {
    if (is_bool(o)) return o == number.true_obj() ? 1 : 0;
    if (number.is_float(o)) return i64(number.float_value(o));
    return number.int_value(o);
}
f64 as_double(u64 o) {
    if (is_bool(o)) return o == number.true_obj() ? 1.0 : 0.0;
    return number.as_double(o);
}
bool is_float(u64 o) { return !is_bool(o) && number.is_float(o); }

// A new number (+1) holding v as CFNumber type t.
u64 make_int(i64 t, i64 v) {
    i64 x = v;
    unsafe { return number.quasar_CFNumberCreate(0, t, u64(addr(&mut x))); }
}
u64 make_double(i64 t, f64 v) {
    f64 x = v;
    f32 y = f32(v);
    unsafe {
        if (t == number.FLOAT32) return number.quasar_CFNumberCreate(0, t, u64(addr(&mut y)));
        return number.quasar_CFNumberCreate(0, t, u64(addr(&mut x)));
    }
}
i64 narrow(i64 t, u64 v) {
    if (t == number.SINT8) return i64(bitcast::<i8>(u8(v & 0xff)));
    if (t == number.SINT16) return i64(bitcast::<i16>(u16(v & 0xffff)));
    if (t == number.SINT32) return i64(bitcast::<i32>(u32(v & 0xffffffff)));
    return base.int64(v);
}

// The CFNumber type for each integer constructor: char, unsigned char,
// short, unsigned short, int, unsigned int, long, unsigned long, long
// long, unsigned long long, NSInteger, NSUInteger. Unsigned values are
// kept in the next wider signed type, as CFNumber has no unsigned types.
i64 int_type(u32 k) {
    switch (k) {
        case 0: return number.SINT8;
        case 1: return number.SINT16;
        case 2: return number.SINT16;
        case 3: return number.SINT32;
        case 4: return number.SINT32;
        case 5: return number.SINT64;
        default: return number.SINT64;
    }
}
u64 int_value_of(u32 k, u64 v) {
    if (k == 1) return v & 0xff;
    if (k == 3) return v & 0xffff;
    if (k == 5) return v & 0xffffffff;
    return v;
}
u64 make_kind(u32 k, u64 v) {
    i64 t = int_type(k);
    if (k == 1 || k == 3 || k == 5) return make_int(t, base.int64(int_value_of(k, v)));
    return make_int(t, narrow(t, v));
}

extern "C" u64 quasar_NSNumber_withChar(u64 c, u64 cmd, u64 v) { return fbase.ar(make_kind(0, v)); }
extern "C" u64 quasar_NSNumber_withUChar(u64 c, u64 cmd, u64 v) { return fbase.ar(make_kind(1, v)); }
extern "C" u64 quasar_NSNumber_withShort(u64 c, u64 cmd, u64 v) { return fbase.ar(make_kind(2, v)); }
extern "C" u64 quasar_NSNumber_withUShort(u64 c, u64 cmd, u64 v) { return fbase.ar(make_kind(3, v)); }
extern "C" u64 quasar_NSNumber_withInt(u64 c, u64 cmd, u64 v) { return fbase.ar(make_kind(4, v)); }
extern "C" u64 quasar_NSNumber_withUInt(u64 c, u64 cmd, u64 v) { return fbase.ar(make_kind(5, v)); }
extern "C" u64 quasar_NSNumber_withLong(u64 c, u64 cmd, u64 v) { return fbase.ar(make_kind(6, v)); }
extern "C" u64 quasar_NSNumber_withFloat(u64 c, u64 cmd, f32 v) { return fbase.ar(make_double(number.FLOAT32, f64(v))); }
extern "C" u64 quasar_NSNumber_withDouble(u64 c, u64 cmd, f64 v) { return fbase.ar(make_double(number.FLOAT64, v)); }
extern "C" u64 quasar_NSNumber_withBool(u64 c, u64 cmd, u64 v) { return (v & 0xff) != 0 ? number.true_obj() : number.false_obj(); }

extern "C" u64 quasar_NSNumber_initWithInt(u64 o, u64 cmd, u64 v) {
    fbase.drop(o);
    return make_kind(4, v);
}
extern "C" u64 quasar_NSNumber_initWithLong(u64 o, u64 cmd, u64 v) {
    fbase.drop(o);
    return make_kind(6, v);
}
extern "C" u64 quasar_NSNumber_initWithDouble(u64 o, u64 cmd, f64 v) {
    fbase.drop(o);
    return make_double(number.FLOAT64, v);
}
extern "C" u64 quasar_NSNumber_initWithBool(u64 o, u64 cmd, u64 v) {
    fbase.drop(o);
    return (v & 0xff) != 0 ? number.true_obj() : number.false_obj();
}

extern "C" i64 quasar_NSNumber_charValue(u64 o, u64 cmd) { return narrow(number.SINT8, bitcast::<u64>(as_int(o))); }
extern "C" u64 quasar_NSNumber_ucharValue(u64 o, u64 cmd) { return bitcast::<u64>(as_int(o)) & 0xff; }
extern "C" i64 quasar_NSNumber_shortValue(u64 o, u64 cmd) { return narrow(number.SINT16, bitcast::<u64>(as_int(o))); }
extern "C" u64 quasar_NSNumber_ushortValue(u64 o, u64 cmd) { return bitcast::<u64>(as_int(o)) & 0xffff; }
extern "C" i64 quasar_NSNumber_intValue(u64 o, u64 cmd) { return narrow(number.SINT32, bitcast::<u64>(as_int(o))); }
extern "C" u64 quasar_NSNumber_uintValue(u64 o, u64 cmd) { return bitcast::<u64>(as_int(o)) & 0xffffffff; }
extern "C" i64 quasar_NSNumber_longValue(u64 o, u64 cmd) { return as_int(o); }
extern "C" f32 quasar_NSNumber_floatValue(u64 o, u64 cmd) { return f32(as_double(o)); }
extern "C" f64 quasar_NSNumber_doubleValue(u64 o, u64 cmd) { return as_double(o); }
extern "C" u8 quasar_NSNumber_boolValue(u64 o, u64 cmd) { return is_float(o) ? (as_double(o) != 0.0 ? 1 : 0) : (as_int(o) != 0 ? 1 : 0); }

i64 compare(u64 a, u64 b) {
    if (is_float(a) || is_float(b)) {
        f64 x = as_double(a);
        f64 y = as_double(b);
        return x < y ? -1 : (x > y ? 1 : 0);
    }
    i64 x = as_int(a);
    i64 y = as_int(b);
    return x < y ? -1 : (x > y ? 1 : 0);
}
extern "C" i64 quasar_NSNumber_compare(u64 o, u64 cmd, u64 x) {
    if (x == 0 || !is_number(x)) fbase.raise(fbase.INVALID_ARGUMENT, "-[__NSCFNumber compare:]: nil argument");
    return compare(o, x);
}
extern "C" u8 quasar_NSNumber_isEqualToNumber(u64 o, u64 cmd, u64 x) { return x != 0 && is_number(x) && compare(o, x) == 0 ? 1 : 0; }
extern "C" u64 quasar_NSNumber_hash(u64 o, u64 cmd) { return is_float(o) ? bitcast::<u64>(i64(as_double(o))) : bitcast::<u64>(as_int(o)); }
extern "C" u64 quasar_NSNumber_stringValue(u64 o, u64 cmd) {
    if (is_bool(o)) return fbase.ar(string.from_str(o == number.true_obj() ? "1" : "0"));
    return fbase.ar(object.describe(o));
}

// objCType: the @encode of the storage type.
static u64[8] TYPES = {};
extern "C" u64 quasar_NSNumber_objCType(u64 o, u64 cmd) {
    unsafe {
        if (is_bool(o)) return TYPES[0];
        i64 t = number.type_of(o);
        if (t == number.SINT8) return TYPES[0];
        if (t == number.SINT16) return TYPES[1];
        if (t == number.SINT32) return TYPES[2];
        if (t == number.FLOAT32) return TYPES[4];
        if (t == number.FLOAT64) return TYPES[5];
        return TYPES[3];
    }
}

extern "C" u64 quasar_NSNumber_copy(u64 o, u64 cmd) {
    base.retain(o);
    return o;
}
extern "C" u64 quasar_NSNumber_copyWithZone(u64 o, u64 cmd, u64 z) { return quasar_NSNumber_copy(o, cmd); }

// ---- NSNull ----------------------------------------------------------------------------------

extern "C" u64 quasar_NSNull_null(u64 c, u64 cmd) { return number.null_obj(); }

// ---- data ------------------------------------------------------------------------------------

public bool mutable_placeholder(u64 o) { return fbase.placeholder(o) && fbase.kind_of(o, fbase.cls(fbase.NSMUTABLEDATA)); }
bool mutable_class(u64 c) { return c == fbase.cls(fbase.NSMUTABLEDATA) || classes.superclass(c) == fbase.cls(fbase.NSMUTABLEDATA); }

u64 new_data(bool mutable, u64 bytes, i64 n) {
    if (mutable) {
        u64 d = data.quasar_CFDataCreateMutable(0, 0);
        if (n > 0) data.quasar_CFDataAppendBytes(d, bytes, n);
        return d;
    }
    return data.quasar_CFDataCreate(0, bytes, n);
}

void need_mutable(u64 d, str what) {
    if ((base.flags(d) & base.MUTABLE) == 0) {
        u64 m = string.empty_mutable();
        string.append_str(m, "Attempt to mutate immutable object with ");
        string.append_str(m, what);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
}

extern "C" u64 quasar_NSData_data(u64 c, u64 cmd) { return fbase.ar(new_data(mutable_class(c), 0, 0)); }
extern "C" u64 quasar_NSData_dataWithBytes(u64 c, u64 cmd, u64 p, u64 n) { return fbase.ar(new_data(mutable_class(c), p, base.int64(n))); }
extern "C" u64 quasar_NSData_dataWithData(u64 c, u64 cmd, u64 d) {
    return fbase.ar(new_data(mutable_class(c), data.bytes(d), data.length(d)));
}
extern "C" u64 quasar_NSMutableData_dataWithLength(u64 c, u64 cmd, u64 n) {
    u64 d = data.quasar_CFDataCreateMutable(0, 0);
    data.quasar_CFDataSetLength(d, base.int64(n));
    return fbase.ar(d);
}
extern "C" u64 quasar_NSMutableData_dataWithCapacity(u64 c, u64 cmd, u64 n) { return fbase.ar(data.quasar_CFDataCreateMutable(0, 0)); }
extern "C" u64 quasar_NSData_init(u64 o, u64 cmd) {
    bool m = mutable_placeholder(o);
    fbase.drop(o);
    return new_data(m, 0, 0);
}
extern "C" u64 quasar_NSData_initWithBytes(u64 o, u64 cmd, u64 p, u64 n) {
    bool m = mutable_placeholder(o);
    fbase.drop(o);
    return new_data(m, p, base.int64(n));
}
extern "C" u64 quasar_NSData_length(u64 d, u64 cmd) { return u64(data.length(d)); }
extern "C" u64 quasar_NSData_bytes(u64 d, u64 cmd) { return data.bytes(d); }
extern "C" void quasar_NSData_getBytes(u64 d, u64 cmd, u64 out, u64 n) {
    i64 k = base.int64(n);
    if (k > data.length(d)) k = data.length(d);
    base.copy(out, data.bytes(d), usize(k));
}
extern "C" u8 quasar_NSData_isEqualToData(u64 d, u64 cmd, u64 o) { return o != 0 && object.equal(d, o) ? 1 : 0; }
extern "C" u64 quasar_NSData_subdataWithRange(u64 d, u64 cmd, string.Range r) {
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > data.length(d)) {
        fbase.raise(fbase.RANGE, "-[__NSCFData subdataWithRange:]: range out of bounds");
    }
    return fbase.ar(data.quasar_CFDataCreate(0, data.bytes(d) + u64(r.loc), r.len));
}
extern "C" u64 quasar_NSData_copy(u64 d, u64 cmd) { return data.quasar_CFDataCreateCopy(0, d); }
extern "C" u64 quasar_NSData_copyWithZone(u64 d, u64 cmd, u64 z) { return data.quasar_CFDataCreateCopy(0, d); }
extern "C" u64 quasar_NSData_mutableCopy(u64 d, u64 cmd) { return data.quasar_CFDataCreateMutableCopy(0, 0, d); }
extern "C" u64 quasar_NSData_mutableCopyWithZone(u64 d, u64 cmd, u64 z) { return data.quasar_CFDataCreateMutableCopy(0, 0, d); }
extern "C" u64 quasar_NSMutableData_mutableBytes(u64 d, u64 cmd) {
    need_mutable(d, "mutableBytes");
    return data.quasar_CFDataGetMutableBytePtr(d);
}
extern "C" void quasar_NSMutableData_appendBytes(u64 d, u64 cmd, u64 p, u64 n) {
    need_mutable(d, "appendBytes:length:");
    data.quasar_CFDataAppendBytes(d, p, base.int64(n));
}
extern "C" void quasar_NSMutableData_appendData(u64 d, u64 cmd, u64 o) {
    need_mutable(d, "appendData:");
    if (o != 0) data.quasar_CFDataAppendBytes(d, data.bytes(o), data.length(o));
}
extern "C" void quasar_NSMutableData_setLength(u64 d, u64 cmd, u64 n) {
    need_mutable(d, "setLength:");
    data.quasar_CFDataSetLength(d, base.int64(n));
}
extern "C" void quasar_NSMutableData_increaseLengthBy(u64 d, u64 cmd, u64 n) {
    need_mutable(d, "increaseLengthBy:");
    data.quasar_CFDataIncreaseLength(d, base.int64(n));
}

// ---- installing ------------------------------------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    unsafe {
        TYPES[0] = classes.copy_cstr("c");
        TYPES[1] = classes.copy_cstr("s");
        TYPES[2] = classes.copy_cstr("i");
        TYPES[3] = classes.copy_cstr("q");
        TYPES[4] = classes.copy_cstr("f");
        TYPES[5] = classes.copy_cstr("d");
    }
    u64 val = fbase.define("NSValue", root, 0, 8);
    u64 num = fbase.define("NSNumber", val, 0, 8);
    u64 cfn = fbase.define("__NSCFNumber", num, base.class_word(base.TYPE_NUMBER), 8);
    u64 cfb = fbase.define("__NSCFBoolean", num, base.class_word(base.TYPE_BOOLEAN), 8);
    u64 nul = fbase.define("NSNull", root, base.class_word(base.TYPE_NULL), 8);
    fbase.set_cls(fbase.NSVALUE, val);
    fbase.set_cls(fbase.NSNUMBER, num);
    fbase.set_cls(fbase.NSCFNUMBER, cfn);
    fbase.set_cls(fbase.NSCFBOOLEAN, cfb);
    fbase.set_cls(fbase.NSNULL, nul);
    fbase.bridged(cfn);
    fbase.bridged(cfb);
    // As NSNumber's -description: "1" or "0" (CF's own description of a
    // boolean, used by %@ in formats, stays "true" or "false").
    fbase.im(cfb, "description", "@16@0:8", base.fn_addr(quasar_NSNumber_stringValue));
    fbase.bridged(nul);

    fbase.cm(num, "numberWithChar:", "@20@0:8c16", base.fn_addr(quasar_NSNumber_withChar));
    fbase.cm(num, "numberWithUnsignedChar:", "@20@0:8C16", base.fn_addr(quasar_NSNumber_withUChar));
    fbase.cm(num, "numberWithShort:", "@20@0:8s16", base.fn_addr(quasar_NSNumber_withShort));
    fbase.cm(num, "numberWithUnsignedShort:", "@20@0:8S16", base.fn_addr(quasar_NSNumber_withUShort));
    fbase.cm(num, "numberWithInt:", "@20@0:8i16", base.fn_addr(quasar_NSNumber_withInt));
    fbase.cm(num, "numberWithUnsignedInt:", "@20@0:8I16", base.fn_addr(quasar_NSNumber_withUInt));
    fbase.cm(num, "numberWithLong:", "@24@0:8q16", base.fn_addr(quasar_NSNumber_withLong));
    fbase.cm(num, "numberWithUnsignedLong:", "@24@0:8Q16", base.fn_addr(quasar_NSNumber_withLong));
    fbase.cm(num, "numberWithLongLong:", "@24@0:8q16", base.fn_addr(quasar_NSNumber_withLong));
    fbase.cm(num, "numberWithUnsignedLongLong:", "@24@0:8Q16", base.fn_addr(quasar_NSNumber_withLong));
    fbase.cm(num, "numberWithInteger:", "@24@0:8q16", base.fn_addr(quasar_NSNumber_withLong));
    fbase.cm(num, "numberWithUnsignedInteger:", "@24@0:8Q16", base.fn_addr(quasar_NSNumber_withLong));
    fbase.cm(num, "numberWithFloat:", "@20@0:8f16", base.fn_addr(quasar_NSNumber_withFloat));
    fbase.cm(num, "numberWithDouble:", "@24@0:8d16", base.fn_addr(quasar_NSNumber_withDouble));
    fbase.cm(num, "numberWithBool:", "@20@0:8c16", base.fn_addr(quasar_NSNumber_withBool));
    fbase.im(num, "initWithInt:", "@20@0:8i16", base.fn_addr(quasar_NSNumber_initWithInt));
    fbase.im(num, "initWithInteger:", "@24@0:8q16", base.fn_addr(quasar_NSNumber_initWithLong));
    fbase.im(num, "initWithLong:", "@24@0:8q16", base.fn_addr(quasar_NSNumber_initWithLong));
    fbase.im(num, "initWithDouble:", "@24@0:8d16", base.fn_addr(quasar_NSNumber_initWithDouble));
    fbase.im(num, "initWithBool:", "@20@0:8c16", base.fn_addr(quasar_NSNumber_initWithBool));
    fbase.im(num, "charValue", "c16@0:8", base.fn_addr(quasar_NSNumber_charValue));
    fbase.im(num, "unsignedCharValue", "C16@0:8", base.fn_addr(quasar_NSNumber_ucharValue));
    fbase.im(num, "shortValue", "s16@0:8", base.fn_addr(quasar_NSNumber_shortValue));
    fbase.im(num, "unsignedShortValue", "S16@0:8", base.fn_addr(quasar_NSNumber_ushortValue));
    fbase.im(num, "intValue", "i16@0:8", base.fn_addr(quasar_NSNumber_intValue));
    fbase.im(num, "unsignedIntValue", "I16@0:8", base.fn_addr(quasar_NSNumber_uintValue));
    fbase.im(num, "longValue", "q16@0:8", base.fn_addr(quasar_NSNumber_longValue));
    fbase.im(num, "unsignedLongValue", "Q16@0:8", base.fn_addr(quasar_NSNumber_longValue));
    fbase.im(num, "longLongValue", "q16@0:8", base.fn_addr(quasar_NSNumber_longValue));
    fbase.im(num, "unsignedLongLongValue", "Q16@0:8", base.fn_addr(quasar_NSNumber_longValue));
    fbase.im(num, "integerValue", "q16@0:8", base.fn_addr(quasar_NSNumber_longValue));
    fbase.im(num, "unsignedIntegerValue", "Q16@0:8", base.fn_addr(quasar_NSNumber_longValue));
    fbase.im(num, "floatValue", "f16@0:8", base.fn_addr(quasar_NSNumber_floatValue));
    fbase.im(num, "doubleValue", "d16@0:8", base.fn_addr(quasar_NSNumber_doubleValue));
    fbase.im(num, "boolValue", "c16@0:8", base.fn_addr(quasar_NSNumber_boolValue));
    fbase.im(num, "compare:", "q24@0:8@16", base.fn_addr(quasar_NSNumber_compare));
    fbase.im(num, "isEqualToNumber:", "c24@0:8@16", base.fn_addr(quasar_NSNumber_isEqualToNumber));
    fbase.im(num, "stringValue", "@16@0:8", base.fn_addr(quasar_NSNumber_stringValue));
    fbase.im(num, "objCType", "r*16@0:8", base.fn_addr(quasar_NSNumber_objCType));
    fbase.im(num, "copy", "@16@0:8", base.fn_addr(quasar_NSNumber_copy));
    fbase.im(num, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSNumber_copyWithZone));
    // Numbers compare by value across CFNumber and CFBoolean.
    fbase.im(cfn, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSNumber_isEqualToNumber));
    fbase.im(cfb, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSNumber_isEqualToNumber));
    fbase.im(cfn, "hash", "Q16@0:8", base.fn_addr(quasar_NSNumber_hash));
    fbase.im(cfb, "hash", "Q16@0:8", base.fn_addr(quasar_NSNumber_hash));
    fbase.cm(nul, "null", "@16@0:8", base.fn_addr(quasar_NSNull_null));

    u64 dat = fbase.define("NSData", root, 0, 8);
    u64 mdat = fbase.define("NSMutableData", dat, 0, 8);
    u64 cfd = fbase.define("__NSCFData", mdat, base.class_word(base.TYPE_DATA), 8);
    fbase.set_cls(fbase.NSDATA, dat);
    fbase.set_cls(fbase.NSMUTABLEDATA, mdat);
    fbase.set_cls(fbase.NSCFDATA, cfd);
    fbase.bridged(cfd);
    fbase.cm(dat, "data", "@16@0:8", base.fn_addr(quasar_NSData_data));
    fbase.cm(dat, "dataWithBytes:length:", "@32@0:8r^v16Q24", base.fn_addr(quasar_NSData_dataWithBytes));
    fbase.cm(dat, "dataWithData:", "@24@0:8@16", base.fn_addr(quasar_NSData_dataWithData));
    fbase.cm(mdat, "dataWithLength:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableData_dataWithLength));
    fbase.cm(mdat, "dataWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableData_dataWithCapacity));
    fbase.im(dat, "init", "@16@0:8", base.fn_addr(quasar_NSData_init));
    fbase.im(dat, "initWithBytes:length:", "@32@0:8r^v16Q24", base.fn_addr(quasar_NSData_initWithBytes));
    fbase.im(dat, "length", "Q16@0:8", base.fn_addr(quasar_NSData_length));
    fbase.im(dat, "bytes", "r^v16@0:8", base.fn_addr(quasar_NSData_bytes));
    fbase.im(dat, "getBytes:length:", "v32@0:8^v16Q24", base.fn_addr(quasar_NSData_getBytes));
    fbase.im(dat, "isEqualToData:", "c24@0:8@16", base.fn_addr(quasar_NSData_isEqualToData));
    fbase.im(dat, "subdataWithRange:", "@32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSData_subdataWithRange));
    fbase.im(dat, "copy", "@16@0:8", base.fn_addr(quasar_NSData_copy));
    fbase.im(dat, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSData_copyWithZone));
    fbase.im(dat, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSData_mutableCopy));
    fbase.im(dat, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSData_mutableCopyWithZone));
    fbase.im(mdat, "mutableBytes", "^v16@0:8", base.fn_addr(quasar_NSMutableData_mutableBytes));
    fbase.im(mdat, "appendBytes:length:", "v32@0:8r^v16Q24", base.fn_addr(quasar_NSMutableData_appendBytes));
    fbase.im(mdat, "appendData:", "v24@0:8@16", base.fn_addr(quasar_NSMutableData_appendData));
    fbase.im(mdat, "setLength:", "v24@0:8Q16", base.fn_addr(quasar_NSMutableData_setLength));
    fbase.im(mdat, "increaseLengthBy:", "v24@0:8Q16", base.fn_addr(quasar_NSMutableData_increaseLengthBy));
}
