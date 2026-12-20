// emulator.libraries.cf.number: CFNumber, CFBoolean and CFNull
// (docs/FRAMEWORKS.md §3).
//
// A number keeps one 64-bit value: a signed integer, or a double. The
// type CFNumberGetType reports is the storage type for the type it was
// created with (Char -> SInt8, Int -> SInt32, Long, CFIndex and NSInteger
// -> SInt64, Float -> Float32, Double and CGFloat -> Float64), which
// Apple's documentation allows ("not necessarily preserved").
// CFNumberGetValue converts to any type and returns false when the
// conversion loses information (a fraction, a value out of range, or an
// integer a double cannot hold exactly).
//
// kCFBooleanTrue, kCFBooleanFalse and kCFNull are static objects.
@mode(controlled) module emulator.libraries.cf.number;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.string;

extern "C" {
    c_int snprintf(u8* out, usize n, const u8* fmt, ...);
    f64 strtod(const u8* s, u64* end);
}

public constexpr i64 SINT8 = 1;
public constexpr i64 SINT16 = 2;
public constexpr i64 SINT32 = 3;
public constexpr i64 SINT64 = 4;
public constexpr i64 FLOAT32 = 5;
public constexpr i64 FLOAT64 = 6;
public constexpr i64 CHAR = 7;
public constexpr i64 SHORT = 8;
public constexpr i64 INT = 9;
public constexpr i64 LONG = 10;
public constexpr i64 LONGLONG = 11;
public constexpr i64 FLOAT = 12;
public constexpr i64 DOUBLE = 13;
public constexpr i64 CFINDEX = 14;
public constexpr i64 NSINTEGER = 15;
public constexpr i64 CGFLOAT = 16;

constexpr usize SIZE = 40;   // header, storage type, value bits, is-float

// The storage type for a CFNumberType, or 0 for an unknown one.
public i64 storage(i64 t) {
    if (t == SINT8 || t == CHAR) return SINT8;
    if (t == SINT16 || t == SHORT) return SINT16;
    if (t == SINT32 || t == INT) return SINT32;
    if (t == SINT64 || t == LONG || t == LONGLONG || t == CFINDEX || t == NSINTEGER) return SINT64;
    if (t == FLOAT32 || t == FLOAT) return FLOAT32;
    if (t == FLOAT64 || t == DOUBLE || t == CGFLOAT) return FLOAT64;
    return 0;
}

public bool is_float_type(i64 st) { return st == FLOAT32 || st == FLOAT64; }

usize byte_size(i64 st) {
    if (st == SINT8) return 1;
    if (st == SINT16) return 2;
    if (st == SINT32 || st == FLOAT32) return 4;
    return 8;
}

public i64 type_of(u64 n) { return base.int64(base.load64(n + 16)); }
public bool is_float(u64 n) { return base.load64(n + 32) != 0; }
public i64 int_value(u64 n) { return base.int64(base.load64(n + 24)); }
public f64 float_value(u64 n) { return bitcast::<f64>(base.load64(n + 24)); }
public f64 as_double(u64 n) { return is_float(n) ? float_value(n) : f64(int_value(n)); }

// A number of storage type st from the value at p.
u64 read_value(i64 st, u64 p, u64 n) {
    if (st == FLOAT32) {
        f32 v = bitcast::<f32>(base.load32(p));
        base.store64(n + 24, bitcast::<u64>(f64(v)));
        return 1;
    }
    if (st == FLOAT64) {
        base.store64(n + 24, base.load64(p));
        return 1;
    }
    i64 v = 0;
    if (st == SINT8) v = i64(bitcast::<i8>(base.load8(p)));
    if (st == SINT16) v = i64(bitcast::<i16>(base.load16(p)));
    if (st == SINT32) v = i64(bitcast::<i32>(base.load32(p)));
    if (st == SINT64) v = base.int64(base.load64(p));
    base.store64(n + 24, bitcast::<u64>(v));
    return 0;
}

public u64 make_int(i64 v) {
    u64 n = base.create(base.TYPE_NUMBER, SIZE, 0);
    base.store64(n + 16, u64(SINT64));
    base.store64(n + 24, bitcast::<u64>(v));
    return n;
}

public u64 make_double(f64 v) {
    u64 n = base.create(base.TYPE_NUMBER, SIZE, 0);
    base.store64(n + 16, u64(FLOAT64));
    base.store64(n + 24, bitcast::<u64>(v));
    base.store64(n + 32, 1);
    return n;
}

bool in_range(i64 v, i64 st) {
    if (st == SINT8) return v >= -128 && v <= 127;
    if (st == SINT16) return v >= -32768 && v <= 32767;
    if (st == SINT32) return v >= -0x80000000 && v <= 0x7fffffff;
    return true;
}

void write_int(u64 out, i64 st, i64 v) {
    u64 bits = bitcast::<u64>(v);
    if (st == SINT8) base.store8(out, u8(bits & 0xff));
    if (st == SINT16) base.store16(out, u16(bits & 0xffff));
    if (st == SINT32) base.store32(out, u32(bits & 0xffffffff));
    if (st == SINT64) base.store64(out, bits);
}

// 2^63 as a double: integers from -2^63 to below it convert exactly.
constexpr f64 TWO63 = 9223372036854775808.0;

public bool get_value(u64 n, i64 t, u64 out) {
    i64 st = storage(t);
    if (st == 0 || out == 0) return false;
    if (st == FLOAT64 || st == FLOAT32) {
        f64 d = as_double(n);
        bool exact = true;
        if (!is_float(n)) {
            i64 v = int_value(n);
            exact = (v >= -0x20000000000000 && v <= 0x20000000000000);
        }
        if (st == FLOAT64) {
            base.store64(out, bitcast::<u64>(d));
            return exact;
        }
        f32 f = f32(d);
        base.store32(out, bitcast::<u32>(f));
        return exact && (d != d || f64(f) == d);
    }
    if (!is_float(n)) {
        i64 v = int_value(n);
        write_int(out, st, v);
        return in_range(v, st);
    }
    f64 d = float_value(n);
    if (d != d) {
        write_int(out, st, 0);
        return false;
    }
    if (d >= TWO63 || d < -TWO63) {
        write_int(out, st, d > 0.0 ? 0x7fffffffffffffff : -0x7fffffffffffffff - 1);
        return false;
    }
    i64 v = i64(d);   // truncates toward zero
    write_int(out, st, v);
    return f64(v) == d && in_range(v, st);
}

// Compares two numbers by value (an integer and a double compare as
// numbers; NaN sorts below everything, as in CoreFoundation's ordering).
public i64 compare(u64 a, u64 b) {
    if (!is_float(a) && !is_float(b)) {
        i64 x = int_value(a);
        i64 y = int_value(b);
        return x < y ? -1 : (x > y ? 1 : 0);
    }
    f64 x = as_double(a);
    f64 y = as_double(b);
    if (x != x || y != y) {
        if (x != x && y != y) return 0;
        return x != x ? -1 : 1;
    }
    return x < y ? -1 : (x > y ? 1 : 0);
}

// The shortest decimal text that reads back as d. %g writes an exponent
// once it is at least the precision (10 at precision 1 is "1e+01"); an
// exponent from 0 to 15 is written out instead ("10", "640"), as larger
// precisions would.
public void double_text(f64 d, buf.Buf& b) {
    u8[40] tmp = {};
    for (c_int prec = 1; prec <= 17; prec++) {
        unsafe {
            c_int k = snprintf(&mut tmp[0], 40, "%.*g".as_ptr(), prec, d);
            f64 back = strtod(&tmp[0], null);
            if (back == d || prec == 17 || d != d) {
                usize n = usize(k);
                i32 x = exponent_of(&tmp[0], n);
                if (x >= c_int(prec) && x <= 15) {
                    k = snprintf(&mut tmp[0], 40, "%.*g".as_ptr(), c_int(x + 1), d);
                    n = usize(k);
                }
                for (usize i = 0; i < n && i < 39; i++) buf.byte(b, tmp[i]);
                return;
            }
        }
    }
}

// The decimal exponent written after 'e' in the n bytes at p, or -1000.
i32 exponent_of(const u8* p, usize n) {
    unsafe {
        for (usize i = 0; i < n; i++) {
            if (p[i] != u8('e')) continue;
            bool neg = i + 1 < n && p[i + 1] == u8('-');
            i32 v = 0;
            for (usize j = i + 2; j < n; j++) v = v * 10 + i32(p[j] - u8('0'));
            return neg ? -v : v;
        }
    }
    return -1000;
}

// ---- booleans and null -----------------------------------------------------------

static u64[2] TRUE_OBJ = {};
static u64[2] FALSE_OBJ = {};
static u64[2] NULL_OBJ = {};
static u64 TRUE_VAR = 0;
static u64 FALSE_VAR = 0;
static u64 NULL_VAR = 0;

public u64 true_obj() { unsafe { return u64(addr(&TRUE_OBJ[0])); } }
public u64 false_obj() { unsafe { return u64(addr(&FALSE_OBJ[0])); } }
public u64 null_obj() { unsafe { return u64(addr(&NULL_OBJ[0])); } }

// ---- the C interface ------------------------------------------------------------------

public extern "C" u64 quasar_CFNumberGetTypeID() { return base.TYPE_NUMBER; }

public extern "C" u64 quasar_CFNumberCreate(u64 alloc, i64 t, u64 value) {
    i64 st = storage(t);
    if (st == 0 || value == 0) return 0;
    u64 n = base.create(base.TYPE_NUMBER, SIZE, 0);
    base.store64(n + 16, u64(st));
    base.store64(n + 32, read_value(st, value, n));
    return n;
}

void check(u64 n, str what) {
    if (base.type_of(n) != base.TYPE_NUMBER) base.fatal_in(what, "the argument is not a CFNumber");
}

public extern "C" i64 quasar_CFNumberGetType(u64 n) {
    check(n, "CFNumberGetType");
    return type_of(n);
}

public extern "C" i64 quasar_CFNumberGetByteSize(u64 n) {
    check(n, "CFNumberGetByteSize");
    return i64(byte_size(type_of(n)));
}

public extern "C" bool quasar_CFNumberIsFloatType(u64 n) {
    check(n, "CFNumberIsFloatType");
    return is_float(n);
}

public extern "C" bool quasar_CFNumberGetValue(u64 n, i64 t, u64 out) {
    check(n, "CFNumberGetValue");
    return get_value(n, t, out);
}

public extern "C" i64 quasar_CFNumberCompare(u64 a, u64 b, u64 context) {
    check(a, "CFNumberCompare");
    check(b, "CFNumberCompare");
    return compare(a, b);
}

public extern "C" u64 quasar_CFBooleanGetTypeID() { return base.TYPE_BOOLEAN; }

public extern "C" bool quasar_CFBooleanGetValue(u64 b) {
    if (base.type_of(b) != base.TYPE_BOOLEAN) base.fatal_in("CFBooleanGetValue", "the argument is not a CFBoolean");
    return b == true_obj();
}

public extern "C" u64 quasar_CFNullGetTypeID() { return base.TYPE_NULL; }

// ---- registered operations --------------------------------------------------------------

public extern "C" void quasar_cf_number_finalize(u64 o) {}
public extern "C" bool quasar_cf_number_equal_op(u64 a, u64 b) { return compare(a, b) == 0; }

public extern "C" u64 quasar_cf_number_hash_op(u64 o) {
    if (is_float(o)) {
        f64 d = float_value(o);
        if (d == d && d >= -TWO63 && d < TWO63 && f64(i64(d)) == d) return bitcast::<u64>(i64(d));
        return base.load64(o + 24);
    }
    return base.load64(o + 24);
}

public extern "C" u64 quasar_cf_number_describe_op(u64 o) {
    buf.Buf b = buf.make();
    if (is_float(o)) { double_text(float_value(o), &mut b); } else { buf.signed(&mut b, int_value(o)); }
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}

public extern "C" u64 quasar_cf_describe_boolean(u64 o) { return string.from_str(o == true_obj() ? "true" : "false"); }
public extern "C" u64 quasar_cf_describe_null(u64 o) { return string.from_str("<null>"); }
public extern "C" u64 quasar_cf_hash_boolean(u64 o) { return o == true_obj() ? 1 : 0; }

public void init() {
    base.register(base.TYPE_NUMBER, "CFNumber", base.fn_addr(quasar_cf_number_finalize), base.fn_addr(quasar_cf_number_equal_op),
                  base.fn_addr(quasar_cf_number_hash_op), base.fn_addr(quasar_cf_number_describe_op));
    base.register(base.TYPE_BOOLEAN, "CFBoolean", 0, 0, base.fn_addr(quasar_cf_hash_boolean), base.fn_addr(quasar_cf_describe_boolean));
    base.register(base.TYPE_NULL, "CFNull", 0, 0, 0, base.fn_addr(quasar_cf_describe_null));
    base.make_static(true_obj(), base.TYPE_BOOLEAN, 0);
    base.make_static(false_obj(), base.TYPE_BOOLEAN, 0);
    base.make_static(null_obj(), base.TYPE_NULL, 0);
    unsafe {
        TRUE_VAR = true_obj();
        FALSE_VAR = false_obj();
        NULL_VAR = null_obj();
    }
}

u64 var(u32 which) {
    unsafe {
        if (which == 0) return u64(addr(&TRUE_VAR));
        if (which == 1) return u64(addr(&FALSE_VAR));
        return u64(addr(&NULL_VAR));
    }
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 13;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFNumberGetTypeID";
        case 1: return "_CFNumberCreate";
        case 2: return "_CFNumberGetType";
        case 3: return "_CFNumberGetByteSize";
        case 4: return "_CFNumberIsFloatType";
        case 5: return "_CFNumberGetValue";
        case 6: return "_CFNumberCompare";
        case 7: return "_CFBooleanGetTypeID";
        case 8: return "_CFBooleanGetValue";
        case 9: return "_CFNullGetTypeID";
        case 10: return "_kCFBooleanTrue";
        case 11: return "_kCFBooleanFalse";
        case 12: return "_kCFNull";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFNumberGetTypeID);
        case 1: return base.fn_addr(quasar_CFNumberCreate);
        case 2: return base.fn_addr(quasar_CFNumberGetType);
        case 3: return base.fn_addr(quasar_CFNumberGetByteSize);
        case 4: return base.fn_addr(quasar_CFNumberIsFloatType);
        case 5: return base.fn_addr(quasar_CFNumberGetValue);
        case 6: return base.fn_addr(quasar_CFNumberCompare);
        case 7: return base.fn_addr(quasar_CFBooleanGetTypeID);
        case 8: return base.fn_addr(quasar_CFBooleanGetValue);
        case 9: return base.fn_addr(quasar_CFNullGetTypeID);
        case 10: return var(0);
        case 11: return var(1);
        case 12: return var(2);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
