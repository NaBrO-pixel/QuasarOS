// emulator.objc.fmisc: NSError, NSValue's structures, NSUUID and
// NSSortDescriptor (docs/FOUNDATION.md F1), written from Apple's
// documentation of Foundation.
//
// - NSError is toll-free bridged with CFError (libraries/cf/error.nc):
//   __NSCFError, CFError's class slot, is a subclass of NSError, and
//   +errorWithDomain:code:userInfo: makes a CFError. A nil domain raises
//   NSInvalidArgumentException (Quasar's choice: Apple documents that the
//   domain must not be nil). -localizedDescription is CFErrorCopyDescription.
// - NSValue: +valueWithBytes:objCType: copies a value of any type whose
//   encoding Quasar can size (NSMethodSignature's parser, fmethod.nc), into
//   a __NSValue. NSRange, NSPoint, NSSize and NSRect (macOS's x86-64
//   encodings {_NSRange=QQ}, {CGPoint=dd}, {CGSize=dd},
//   {CGRect={CGPoint=dd}{CGSize=dd}}), pointers and non-retained objects
//   have their own methods. Descriptions: "NSRange: {1, 2}",
//   "NSPoint: {1, 2}", "NSSize: {3, 4}", "NSRect: {{1, 2}, {3, 4}}", other
//   values as their bytes in hexadecimal ("<01000000 02000000>"); Apple
//   does not document these texts.
// - NSUUID is a plain class holding the 16 bytes (not bridged with
//   CFUUID, as on macOS); UUIDString is uppercase.
// - NSSortDescriptor compares objects with a selector (compare: by
//   default) or a comparator block, ascending or not. A descriptor with a
//   key asks each object for -valueForKeyPath: (key-value coding, F6a).
//   -sortedArrayUsingDescriptors: is a stable merge sort.
@mode(controlled) module emulator.objc.fmisc;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.error;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.uuid;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fcollect;
import emulator.objc.fmethod;
import emulator.objc.nsobject;

// ---- NSError ----------------------------------------------------------------------------------

u64 error_of(u64 dom, u64 code, u64 info, str what) {
    if (dom == 0 || base.type_of(dom) != base.TYPE_STRING) {
        u64 m = string.empty_mutable();
        string.append_str(m, "*** -[NSError ");
        string.append_str(m, what);
        string.append_str(m, "]: the domain is nil or not a string");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
    if (info != 0 && base.type_of(info) != base.TYPE_DICTIONARY) {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSError initWithDomain:code:userInfo:]: the user info is not a dictionary");
    }
    return error.make(dom, base.int64(code), info);
}

extern "C" u64 quasar_NSError_errorWithDomain(u64 c, u64 cmd, u64 dom, u64 code, u64 info) {
    return fbase.ar(error_of(dom, code, info, "errorWithDomain:code:userInfo:"));
}
extern "C" u64 quasar_NSError_initWithDomain(u64 o, u64 cmd, u64 dom, u64 code, u64 info) {
    fbase.drop(o);
    return error_of(dom, code, info, "initWithDomain:code:userInfo:");
}
extern "C" u64 quasar_NSError_domain(u64 e, u64 cmd) { return error.domain(e); }
extern "C" u64 quasar_NSError_code(u64 e, u64 cmd) { return error.word(error.code(e)); }
extern "C" u64 quasar_NSError_userInfo(u64 e, u64 cmd) { return error.user_info(e); }
extern "C" u64 quasar_NSError_localizedDescription(u64 e, u64 cmd) { return fbase.ar(error.description(e)); }
extern "C" u64 quasar_NSError_localizedFailureReason(u64 e, u64 cmd) { return fbase.ar(error.quasar_CFErrorCopyFailureReason(e)); }
extern "C" u64 quasar_NSError_localizedRecoverySuggestion(u64 e, u64 cmd) {
    return fbase.ar(error.quasar_CFErrorCopyRecoverySuggestion(e));
}
extern "C" u64 quasar_NSError_copy(u64 e, u64 cmd) {
    base.retain(e);
    return e;
}
extern "C" u64 quasar_NSError_copyWithZone(u64 e, u64 cmd, u64 z) { return quasar_NSError_copy(e, cmd); }

// Foundation's error constants: cells of error.nc's strings.
constexpr u32 NERROR_NAMES = 12;
str<'static> error_symbol(u32 i) {
    switch (i) {
        case 0: return "_NSPOSIXErrorDomain";
        case 1: return "_NSOSStatusErrorDomain";
        case 2: return "_NSMachErrorDomain";
        case 3: return "_NSCocoaErrorDomain";
        case 4: return "_NSLocalizedDescriptionKey";
        case 5: return "_NSLocalizedFailureReasonErrorKey";
        case 6: return "_NSLocalizedRecoverySuggestionErrorKey";
        case 7: return "_NSUnderlyingErrorKey";
        case 8: return "_NSURLErrorKey";
        case 9: return "_NSFilePathErrorKey";
        case 10: return "_NSDebugDescriptionErrorKey";
        default: return "_NSLocalizedFailureErrorKey";
    }
}
u32 error_constant(u32 i) {
    switch (i) {
        case 0: return error.DOMAIN_POSIX;
        case 1: return error.DOMAIN_OSSTATUS;
        case 2: return error.DOMAIN_MACH;
        case 3: return error.DOMAIN_COCOA;
        case 4: return error.LOCALIZED_DESCRIPTION;
        case 5: return error.LOCALIZED_FAILURE_REASON;
        case 6: return error.LOCALIZED_RECOVERY_SUGGESTION;
        case 7: return error.UNDERLYING_ERROR;
        case 8: return error.URL;
        case 9: return error.FILE_PATH;
        case 10: return error.DEBUG_DESCRIPTION;
        default: return error.LOCALIZED_FAILURE;
    }
}

// ---- NSValue ----------------------------------------------------------------------------------

// __NSValue: isa, +8 the encoding (a copied C string), +16 the bytes, +24
// their size.
constexpr u32 VALUE_SIZE = 32;

public struct Range {
    public u64 loc;
    public u64 len;
}
public struct Pair {
    public f64 a;
    public f64 b;
}
public struct Rect {
    public Pair origin;
    public Pair size;
}

static u64 VALUE_CLASS = 0;

u64 c_length(u64 p) {
    u64 n = 0;
    while (base.load8(p + n) != 0) n++;
    return n;
}
bool c_equal(u64 a, u64 b) {
    u64 i = 0;
    while (true) {
        u8 x = base.load8(a + i);
        if (x != base.load8(b + i)) return false;
        if (x == 0) return true;
        i++;
    }
    return true;
}
// The text of a C string literal-like str, as a new C string.
u64 c_copy_str(str s) {
    u64 p = base.mem_alloc(s.len + 1);
    unsafe { base.copy(p, u64(addr(s.as_ptr())), s.len); }
    base.store8(p + u64(s.len), 0);
    return p;
}

u64 value_new(u64 bytes, u64 size, u64 types) {
    u64 c = 0;
    unsafe { c = VALUE_CLASS; }
    u64 v = nsobject.create(c, 0);
    u64 n = c_length(types);
    u64 t = base.mem_alloc(usize(n + 1));
    base.copy(t, types, usize(n + 1));
    u64 b = base.mem_alloc(usize(size == 0 ? 1 : size));
    if (size > 0) base.copy(b, bytes, usize(size));
    classes.wr(v + 8, t);
    classes.wr(v + 16, b);
    classes.wr(v + 24, size);
    return v;
}
u64 value_with(u64 bytes, u64 types, str what) {
    if (bytes == 0 || types == 0) {
        u64 m = string.empty_mutable();
        string.append_str(m, "*** +[NSValue ");
        string.append_str(m, what);
        string.append_str(m, "]: the value or its type is NULL");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
    u64 size = fmethod.type_size(types);
    if (size == fmethod.bad()) {
        u64 m = string.empty_mutable();
        string.append_str(m, "*** +[NSValue ");
        string.append_str(m, what);
        string.append_str(m, "]: the type encoding is not one type Quasar can size");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
    return value_new(bytes, size, types);
}
u64 value_str(u64 bytes, u64 size, str types) {
    u64 t = c_copy_str(types);
    u64 v = value_new(bytes, size, t);
    base.mem_free(t);
    return v;
}

extern "C" u64 quasar_NSValue_valueWithBytes(u64 c, u64 cmd, u64 p, u64 types) { return fbase.ar(value_with(p, types, "valueWithBytes:objCType:")); }
extern "C" u64 quasar_NSValue_initWithBytes(u64 o, u64 cmd, u64 p, u64 types) {
    nsobject.dispose(o);
    return value_with(p, types, "initWithBytes:objCType:");
}
extern "C" u64 quasar_NSValue_valueWithRange(u64 c, u64 cmd, Range r) {
    Range x = r;
    unsafe { return fbase.ar(value_str(u64(addr(&x)), 16, "{_NSRange=QQ}")); }
}
extern "C" u64 quasar_NSValue_valueWithPoint(u64 c, u64 cmd, Pair p) {
    Pair x = p;
    unsafe { return fbase.ar(value_str(u64(addr(&x)), 16, "{CGPoint=dd}")); }
}
extern "C" u64 quasar_NSValue_valueWithSize(u64 c, u64 cmd, Pair p) {
    Pair x = p;
    unsafe { return fbase.ar(value_str(u64(addr(&x)), 16, "{CGSize=dd}")); }
}
extern "C" u64 quasar_NSValue_valueWithRect(u64 c, u64 cmd, Rect r) {
    Rect x = r;
    unsafe { return fbase.ar(value_str(u64(addr(&x)), 32, "{CGRect={CGPoint=dd}{CGSize=dd}}")); }
}
extern "C" u64 quasar_NSValue_valueWithPointer(u64 c, u64 cmd, u64 p) {
    u64 x = p;
    unsafe { return fbase.ar(value_str(u64(addr(&x)), 8, "^v")); }
}
extern "C" u64 quasar_NSValue_valueWithNonretainedObject(u64 c, u64 cmd, u64 o) {
    u64 x = o;
    unsafe { return fbase.ar(value_str(u64(addr(&x)), 8, "@")); }
}

u64 vtypes(u64 v) { return classes.rd(v + 8); }
u64 vbytes(u64 v) { return classes.rd(v + 16); }
u64 vsize(u64 v) { return classes.rd(v + 24); }

// Copies up to n bytes of v to p, zeroing what the value does not fill.
void read_into(u64 v, u64 p, u64 n) {
    for (u64 i = 0; i < n; i++) base.store8(p + i, i < vsize(v) ? base.load8(vbytes(v) + i) : 0);
}

extern "C" u64 quasar_NSValue_objCType(u64 v, u64 cmd) { return vtypes(v); }
extern "C" void quasar_NSValue_getValue(u64 v, u64 cmd, u64 p) {
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSValue getValue:]: the buffer is NULL");
    base.copy(p, vbytes(v), usize(vsize(v)));
}
extern "C" void quasar_NSValue_getValueSize(u64 v, u64 cmd, u64 p, u64 n) {
    if (n != vsize(v)) {
        fcollect.raise_text(fbase.INVALID_ARGUMENT, "*** -[NSValue getValue:size:]: the size ", n, " is not the value's size ", vsize(v), "");
    }
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSValue getValue:size:]: the buffer is NULL");
    base.copy(p, vbytes(v), usize(n));
}
extern "C" Range quasar_NSValue_rangeValue(u64 v, u64 cmd) {
    Range r = Range{.loc = 0, .len = 0};
    unsafe { read_into(v, u64(addr(&mut r)), 16); }
    return r;
}
extern "C" Pair quasar_NSValue_pairValue(u64 v, u64 cmd) {
    Pair r = Pair{.a = 0.0, .b = 0.0};
    unsafe { read_into(v, u64(addr(&mut r)), 16); }
    return r;
}
extern "C" Rect quasar_NSValue_rectValue(u64 v, u64 cmd) {
    Rect r = Rect{.origin = Pair{.a = 0.0, .b = 0.0}, .size = Pair{.a = 0.0, .b = 0.0}};
    unsafe { read_into(v, u64(addr(&mut r)), 32); }
    return r;
}
extern "C" u64 quasar_NSValue_pointerValue(u64 v, u64 cmd) {
    u64 r = 0;
    unsafe { read_into(v, u64(addr(&mut r)), 8); }
    return r;
}
bool same_value(u64 a, u64 b) {
    if (vsize(a) != vsize(b) || !c_equal(vtypes(a), vtypes(b))) return false;
    for (u64 i = 0; i < vsize(a); i++) {
        if (base.load8(vbytes(a) + i) != base.load8(vbytes(b) + i)) return false;
    }
    return true;
}
bool is_value(u64 o) {
    unsafe { return o != 0 && base.type_of(o) == 0 && classes.isa(o) == VALUE_CLASS; }
}
extern "C" u8 quasar_NSValue_isEqualToValue(u64 v, u64 cmd, u64 o) { return is_value(o) && same_value(v, o) ? 1 : 0; }
@overflow(wrap) u64 bytes_hash(u64 p, u64 n) {
    u64 h = n;
    for (u64 i = 0; i < n; i++) h = h * 31 + u64(base.load8(p + i));
    return h;
}
extern "C" u64 quasar_NSValue_hash(u64 v, u64 cmd) { return bytes_hash(vbytes(v), vsize(v)); }
void pair_text(buf.Buf& b, u64 p) {
    buf.byte(b, '{');
    number.double_text(f64_at(p), b);
    buf.text(b, ", ");
    number.double_text(f64_at(p + 8), b);
    buf.byte(b, '}');
}
f64 f64_at(u64 p) { unsafe { return *ptr_from_addr::<f64>(usize(p)); } }
extern "C" u64 quasar_NSValue_description(u64 v, u64 cmd) {
    buf.Buf b = buf.make();
    u64 p = vbytes(v);
    u64 t = vtypes(v);
    u64 r = 0;
    unsafe {
        if (c_equal(t, u64(addr("{_NSRange=QQ}\0".as_ptr())))) {
            buf.text(&mut b, "NSRange: {");
            buf.unsigned(&mut b, base.load64(p));
            buf.text(&mut b, ", ");
            buf.unsigned(&mut b, base.load64(p + 8));
            buf.byte(&mut b, '}');
        } else if (c_equal(t, u64(addr("{CGPoint=dd}\0".as_ptr())))) {
            buf.text(&mut b, "NSPoint: ");
            pair_text(&mut b, p);
        } else if (c_equal(t, u64(addr("{CGSize=dd}\0".as_ptr())))) {
            buf.text(&mut b, "NSSize: ");
            pair_text(&mut b, p);
        } else if (c_equal(t, u64(addr("{CGRect={CGPoint=dd}{CGSize=dd}}\0".as_ptr())))) {
            buf.text(&mut b, "NSRect: {");
            pair_text(&mut b, p);
            buf.text(&mut b, ", ");
            pair_text(&mut b, p + 16);
            buf.byte(&mut b, '}');
        } else {
            buf.byte(&mut b, '<');
            for (u64 i = 0; i < vsize(v); i++) {
                if (i > 0 && i % 4 == 0) buf.byte(&mut b, ' ');
                u8 x = base.load8(p + i);
                u8 h = x >> 4;
                u8 l = x & 15;
                buf.byte(&mut b, h < 10 ? u8('0') + h : u8('a') + h - 10);
                buf.byte(&mut b, l < 10 ? u8('0') + l : u8('a') + l - 10);
            }
            buf.byte(&mut b, '>');
        }
        r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    }
    buf.release(&mut b);
    return fbase.ar(r);
}
extern "C" u64 quasar_NSValue_copyWithZone(u64 v, u64 cmd, u64 z) { return fbase.retain(v); }
extern "C" void quasar_NSValue_dealloc(u64 v, u64 cmd) {
    base.mem_free(vtypes(v));
    base.mem_free(vbytes(v));
    nsobject.dispose(v);
}

// ---- NSUUID -----------------------------------------------------------------------------------

// NSUUID: isa, +8 the 16 bytes.
constexpr u32 UUID_SIZE = 24;

extern "C" u64 quasar_NSUUID_UUID(u64 c, u64 cmd) {
    u64 o = nsobject.create(c, 0);
    uuid.random_bytes(o + 8);
    return fbase.ar(o);
}
extern "C" u64 quasar_NSUUID_init(u64 o, u64 cmd) {
    uuid.random_bytes(o + 8);
    return o;
}
extern "C" u64 quasar_NSUUID_initWithUUIDString(u64 o, u64 cmd, u64 s) {
    if (s == 0 || base.type_of(s) != base.TYPE_STRING || !uuid.parse(s, o + 8)) {
        nsobject.dispose(o);
        return 0;
    }
    return o;
}
extern "C" u64 quasar_NSUUID_initWithUUIDBytes(u64 o, u64 cmd, u64 p) {
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSUUID initWithUUIDBytes:]: the bytes are NULL");
    base.copy(o + 8, p, 16);
    return o;
}
extern "C" void quasar_NSUUID_getUUIDBytes(u64 o, u64 cmd, u64 p) {
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSUUID getUUIDBytes:]: the buffer is NULL");
    base.copy(p, o + 8, 16);
}
extern "C" u64 quasar_NSUUID_UUIDString(u64 o, u64 cmd) { return fbase.ar(uuid.string_of(o + 8)); }
bool same_uuid(u64 a, u64 b) { return base.load64(a + 8) == base.load64(b + 8) && base.load64(a + 16) == base.load64(b + 16); }
extern "C" u8 quasar_NSUUID_isEqual(u64 o, u64 cmd, u64 x) {
    if (x == o) return 1;
    if (x == 0 || !fbase.kind_of(x, fbase.cls(fbase.NSUUID))) return 0;
    return same_uuid(o, x) ? 1 : 0;
}
extern "C" u64 quasar_NSUUID_hash(u64 o, u64 cmd) { return base.load64(o + 8) ^ base.load64(o + 16); }
// Byte by byte, as unsigned numbers.
extern "C" i64 quasar_NSUUID_compare(u64 o, u64 cmd, u64 x) {
    if (x == 0 || !fbase.kind_of(x, fbase.cls(fbase.NSUUID))) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSUUID compare:]: the argument is not an NSUUID");
    for (u64 i = 0; i < 16; i++) {
        u8 a = base.load8(o + 8 + i);
        u8 b = base.load8(x + 8 + i);
        if (a != b) return a < b ? -1 : 1;
    }
    return 0;
}
extern "C" u64 quasar_NSUUID_description(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    buf.byte(&mut b, '<');
    buf.text(&mut b, fbase.class_name(o));
    buf.text(&mut b, ": 0x");
    buf.hex(&mut b, o);
    buf.text(&mut b, "> ");
    uuid.text(&mut b, o + 8);
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return fbase.ar(s);
}
extern "C" u64 quasar_NSUUID_copy(u64 o, u64 cmd) { return fbase.retain(o); }
extern "C" u64 quasar_NSUUID_copyWithZone(u64 o, u64 cmd, u64 z) { return fbase.retain(o); }

// ---- NSSortDescriptor ---------------------------------------------------------------------------

// NSSortDescriptor: isa, +8 key (a copy, or 0), +16 ascending, +24
// selector, +32 comparator (a copied block, or 0).
constexpr u32 SORT_SIZE = 40;

u64 sort_fill(u64 o, u64 key, u64 asc, u64 sel, u64 block) {
    classes.wr(o + 8, key == 0 ? 0 : string.quasar_CFStringCreateCopy(0, key));
    classes.wr(o + 16, asc & 0xff);
    classes.wr(o + 24, sel == 0 ? fbase.sel("compare:") : sel);
    classes.wr(o + 32, block == 0 ? 0 : blocks.quasar_Block_copy(block));
    return o;
}
void need_key(u64 key) {
    if (key != 0 && base.type_of(key) != base.TYPE_STRING) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSSortDescriptor initWithKey:]: the key is not a string");
}
extern "C" u64 quasar_NSSortDescriptor_withKey(u64 c, u64 cmd, u64 key, u64 asc) {
    need_key(key);
    return fbase.ar(sort_fill(nsobject.create(c, 0), key, asc, 0, 0));
}
extern "C" u64 quasar_NSSortDescriptor_withKeySelector(u64 c, u64 cmd, u64 key, u64 asc, u64 sel) {
    need_key(key);
    return fbase.ar(sort_fill(nsobject.create(c, 0), key, asc, sel, 0));
}
extern "C" u64 quasar_NSSortDescriptor_withKeyComparator(u64 c, u64 cmd, u64 key, u64 asc, u64 block) {
    need_key(key);
    if (block == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSSortDescriptor sortDescriptorWithKey:ascending:comparator:]: the comparator is nil");
    return fbase.ar(sort_fill(nsobject.create(c, 0), key, asc, 0, block));
}
extern "C" u64 quasar_NSSortDescriptor_initWithKey(u64 o, u64 cmd, u64 key, u64 asc) {
    need_key(key);
    return sort_fill(o, key, asc, 0, 0);
}
extern "C" u64 quasar_NSSortDescriptor_initWithKeySelector(u64 o, u64 cmd, u64 key, u64 asc, u64 sel) {
    need_key(key);
    return sort_fill(o, key, asc, sel, 0);
}
extern "C" u64 quasar_NSSortDescriptor_initWithKeyComparator(u64 o, u64 cmd, u64 key, u64 asc, u64 block) {
    need_key(key);
    if (block == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSSortDescriptor initWithKey:ascending:comparator:]: the comparator is nil");
    return sort_fill(o, key, asc, 0, block);
}
extern "C" void quasar_NSSortDescriptor_dealloc(u64 o, u64 cmd) {
    if (classes.rd(o + 8) != 0) object.release(classes.rd(o + 8));
    if (classes.rd(o + 32) != 0) blocks.quasar_Block_release(classes.rd(o + 32));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSSortDescriptor_key(u64 o, u64 cmd) { return classes.rd(o + 8); }
extern "C" u8 quasar_NSSortDescriptor_ascending(u64 o, u64 cmd) { return u8(classes.rd(o + 16)); }
extern "C" u64 quasar_NSSortDescriptor_selector(u64 o, u64 cmd) { return classes.rd(o + 24); }
extern "C" u64 quasar_NSSortDescriptor_comparator(u64 o, u64 cmd) { return classes.rd(o + 32); }

// The result of descriptor d on a and b: -1, 0 or 1.
public i64 sort_compare(u64 d, u64 a, u64 b) {
    u64 x = a;
    u64 y = b;
    u64 key = classes.rd(d + 8);
    if (key != 0) {
        u64 vfk = fbase.sel("valueForKeyPath:");
        x = dispatch.send1(a, vfk, key);
        y = dispatch.send1(b, vfk, key);
    }
    i64 r = 0;
    u64 block = classes.rd(d + 32);
    if (block != 0) {
        r = base.int64(base.call3(fcollect.invoke(block), block, x, y));
    } else if (x == 0 || y == 0) {
        // nil sorts first, as messages to nil return 0 (NSOrderedSame)
        r = x == y ? 0 : (x == 0 ? -1 : 1);
    } else {
        r = base.int64(dispatch.send1(x, classes.rd(d + 24), y));
    }
    if (r < 0) r = -1;
    if (r > 0) r = 1;
    return classes.rd(d + 16) != 0 ? r : -r;
}
extern "C" i64 quasar_NSSortDescriptor_compareObject(u64 d, u64 cmd, u64 a, u64 b) { return sort_compare(d, a, b); }
extern "C" u64 quasar_NSSortDescriptor_reversed(u64 d, u64 cmd) {
    u64 r = nsobject.create(classes.isa(d), 0);
    sort_fill(r, classes.rd(d + 8), classes.rd(d + 16) == 0 ? 1 : 0, classes.rd(d + 24), classes.rd(d + 32));
    return fbase.ar(r);
}
// Equal descriptors have equal keys (or none), the same direction and the
// same selector, or the same comparator block.
extern "C" u8 quasar_NSSortDescriptor_isEqual(u64 d, u64 cmd, u64 o) {
    if (o == d) return 1;
    if (o == 0 || !fbase.kind_of(o, fbase.cls(fbase.NSSORTDESCRIPTOR))) return 0;
    u64 k1 = classes.rd(d + 8);
    u64 k2 = classes.rd(o + 8);
    if (k1 != k2 && (k1 == 0 || k2 == 0 || !object.equal(k1, k2))) return 0;
    return classes.rd(d + 16) == classes.rd(o + 16) && classes.rd(d + 24) == classes.rd(o + 24) && classes.rd(d + 32) == classes.rd(o + 32) ? 1 : 0;
}
extern "C" u64 quasar_NSSortDescriptor_hash(u64 d, u64 cmd) {
    u64 k = classes.rd(d + 8);
    u64 h = k != 0 ? dispatch.send0(k, fbase.sel("hash")) : 0;
    return h ^ (classes.rd(d + 16) != 0 ? 1 : 0);
}
extern "C" u64 quasar_NSSortDescriptor_copy(u64 o, u64 cmd) { return fbase.retain(o); }
extern "C" u64 quasar_NSSortDescriptor_copyWithZone(u64 o, u64 cmd, u64 z) { return fbase.retain(o); }

// The descriptors of NSArray ds, checked.
void need_descriptors(u64 ds) {
    if (ds == 0 || base.type_of(ds) != base.TYPE_ARRAY) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSArray sortedArrayUsingDescriptors:]: the descriptors are not an array");
    i64 n = array.count(ds);
    for (i64 i = 0; i < n; i++) {
        if (!fbase.kind_of(array.value(ds, i), fbase.cls(fbase.NSSORTDESCRIPTOR))) {
            fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSArray sortedArrayUsingDescriptors:]: an element is not an NSSortDescriptor");
        }
    }
}
i64 by_descriptors(u64 ds, u64 a, u64 b) {
    i64 n = array.count(ds);
    for (i64 i = 0; i < n; i++) {
        i64 r = sort_compare(array.value(ds, i), a, b);
        if (r != 0) return r;
    }
    return 0;
}
// Stable merge sort of n words at p (scratch t of n words).
void merge_sort(u64 ds, u64 p, u64 t, u64 n) {
    if (n < 2) return;
    u64 h = n / 2;
    merge_sort(ds, p, t, h);
    merge_sort(ds, p + h * 8, t, n - h);
    u64 i = 0;
    u64 j = h;
    u64 k = 0;
    while (i < h && j < n) {
        u64 a = base.load64(p + i * 8);
        u64 b = base.load64(p + j * 8);
        if (by_descriptors(ds, b, a) < 0) {
            base.store64(t + k * 8, b);
            j++;
        } else {
            base.store64(t + k * 8, a);
            i++;
        }
        k++;
    }
    while (i < h) {
        base.store64(t + k * 8, base.load64(p + i * 8));
        i++;
        k++;
    }
    while (j < n) {
        base.store64(t + k * 8, base.load64(p + j * 8));
        j++;
        k++;
    }
    base.copy(p, t, usize(n) * 8);
}
// Sorts the elements of CF array a into a new list (the caller frees it).
u64 sorted_items(u64 a, u64 ds) {
    u64 n = u64(array.count(a));
    u64 p = base.mem_alloc(usize(n + 1) * 8);
    u64 t = base.mem_alloc(usize(n + 1) * 8);
    for (u64 i = 0; i < n; i++) base.store64(p + i * 8, array.value(a, base.int64(i)));
    merge_sort(ds, p, t, n);
    base.mem_free(t);
    return p;
}
extern "C" u64 quasar_NSArray_sortedArrayUsingDescriptors(u64 a, u64 cmd, u64 ds) {
    need_descriptors(ds);
    u64 p = sorted_items(a, ds);
    u64 r = fcollect.array_of(false, p, u64(array.count(a)));
    base.mem_free(p);
    return fbase.ar(r);
}
extern "C" void quasar_NSMutableArray_sortUsingDescriptors(u64 a, u64 cmd, u64 ds) {
    fcollect.need_mutable(a, "sortUsingDescriptors:");
    need_descriptors(ds);
    u64 n = u64(array.count(a));
    u64 p = sorted_items(a, ds);
    // Retain the elements before the array lets them go.
    for (u64 i = 0; i < n; i++) object.retain(base.load64(p + i * 8));
    array.quasar_CFArrayRemoveAllValues(a);
    for (u64 i = 0; i < n; i++) {
        array.quasar_CFArrayAppendValue(a, base.load64(p + i * 8));
        object.release(base.load64(p + i * 8));
    }
    base.mem_free(p);
}

// ---- installing ---------------------------------------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    u64 ne = fbase.define("NSError", root, 0, 8);
    u64 cfe = fbase.define("__NSCFError", ne, base.class_word(error.TYPE), 8);
    fbase.set_cls(fbase.NSERROR, ne);
    fbase.bridged(cfe);
    fbase.cm(ne, "errorWithDomain:code:userInfo:", "@40@0:8@16q24@32", base.fn_addr(quasar_NSError_errorWithDomain));
    fbase.im(ne, "initWithDomain:code:userInfo:", "@40@0:8@16q24@32", base.fn_addr(quasar_NSError_initWithDomain));
    fbase.im(ne, "domain", "@16@0:8", base.fn_addr(quasar_NSError_domain));
    fbase.im(ne, "code", "q16@0:8", base.fn_addr(quasar_NSError_code));
    fbase.im(ne, "userInfo", "@16@0:8", base.fn_addr(quasar_NSError_userInfo));
    fbase.im(ne, "localizedDescription", "@16@0:8", base.fn_addr(quasar_NSError_localizedDescription));
    fbase.im(ne, "localizedFailureReason", "@16@0:8", base.fn_addr(quasar_NSError_localizedFailureReason));
    fbase.im(ne, "localizedRecoverySuggestion", "@16@0:8", base.fn_addr(quasar_NSError_localizedRecoverySuggestion));
    fbase.im(ne, "copy", "@16@0:8", base.fn_addr(quasar_NSError_copy));
    fbase.im(ne, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSError_copyWithZone));

    u64 nv = fbase.cls(fbase.NSVALUE);
    u64 cv = fbase.define("__NSValue", nv, 0, VALUE_SIZE);
    unsafe { VALUE_CLASS = cv; }
    fbase.cm(nv, "valueWithBytes:objCType:", "@32@0:8r^v16r*24", base.fn_addr(quasar_NSValue_valueWithBytes));
    fbase.cm(nv, "value:withObjCType:", "@32@0:8r^v16r*24", base.fn_addr(quasar_NSValue_valueWithBytes));
    fbase.im(nv, "initWithBytes:objCType:", "@32@0:8r^v16r*24", base.fn_addr(quasar_NSValue_initWithBytes));
    fbase.cm(nv, "valueWithRange:", "@32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSValue_valueWithRange));
    fbase.cm(nv, "valueWithPoint:", "@32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSValue_valueWithPoint));
    fbase.cm(nv, "valueWithSize:", "@32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSValue_valueWithSize));
    fbase.cm(nv, "valueWithRect:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSValue_valueWithRect));
    fbase.cm(nv, "valueWithPointer:", "@24@0:8r^v16", base.fn_addr(quasar_NSValue_valueWithPointer));
    fbase.cm(nv, "valueWithNonretainedObject:", "@24@0:8@16", base.fn_addr(quasar_NSValue_valueWithNonretainedObject));
    fbase.im(cv, "objCType", "r*16@0:8", base.fn_addr(quasar_NSValue_objCType));
    fbase.im(cv, "getValue:", "v24@0:8^v16", base.fn_addr(quasar_NSValue_getValue));
    fbase.im(cv, "getValue:size:", "v32@0:8^v16Q24", base.fn_addr(quasar_NSValue_getValueSize));
    fbase.im(cv, "rangeValue", "{_NSRange=QQ}16@0:8", base.fn_addr(quasar_NSValue_rangeValue));
    fbase.im(cv, "pointValue", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSValue_pairValue));
    fbase.im(cv, "sizeValue", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSValue_pairValue));
    fbase.im(cv, "rectValue", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSValue_rectValue));
    fbase.im(cv, "pointerValue", "^v16@0:8", base.fn_addr(quasar_NSValue_pointerValue));
    fbase.im(cv, "nonretainedObjectValue", "@16@0:8", base.fn_addr(quasar_NSValue_pointerValue));
    fbase.im(cv, "isEqualToValue:", "c24@0:8@16", base.fn_addr(quasar_NSValue_isEqualToValue));
    fbase.im(cv, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSValue_isEqualToValue));
    fbase.im(cv, "hash", "Q16@0:8", base.fn_addr(quasar_NSValue_hash));
    fbase.im(cv, "description", "@16@0:8", base.fn_addr(quasar_NSValue_description));
    fbase.im(cv, "copy", "@16@0:8", base.fn_addr(quasar_NSValue_copyWithZone));
    fbase.im(cv, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSValue_copyWithZone));
    fbase.im(cv, "dealloc", "v16@0:8", base.fn_addr(quasar_NSValue_dealloc));

    u64 nu = fbase.define("NSUUID", root, 0, UUID_SIZE);
    fbase.set_cls(fbase.NSUUID, nu);
    fbase.cm(nu, "UUID", "@16@0:8", base.fn_addr(quasar_NSUUID_UUID));
    fbase.im(nu, "init", "@16@0:8", base.fn_addr(quasar_NSUUID_init));
    fbase.im(nu, "initWithUUIDString:", "@24@0:8@16", base.fn_addr(quasar_NSUUID_initWithUUIDString));
    fbase.im(nu, "initWithUUIDBytes:", "@24@0:8r*16", base.fn_addr(quasar_NSUUID_initWithUUIDBytes));
    fbase.im(nu, "getUUIDBytes:", "v24@0:8*16", base.fn_addr(quasar_NSUUID_getUUIDBytes));
    fbase.im(nu, "UUIDString", "@16@0:8", base.fn_addr(quasar_NSUUID_UUIDString));
    fbase.im(nu, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSUUID_isEqual));
    fbase.im(nu, "hash", "Q16@0:8", base.fn_addr(quasar_NSUUID_hash));
    fbase.im(nu, "compare:", "q24@0:8@16", base.fn_addr(quasar_NSUUID_compare));
    fbase.im(nu, "description", "@16@0:8", base.fn_addr(quasar_NSUUID_description));
    fbase.im(nu, "copy", "@16@0:8", base.fn_addr(quasar_NSUUID_copy));
    fbase.im(nu, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSUUID_copyWithZone));

    u64 sd = fbase.define("NSSortDescriptor", root, 0, SORT_SIZE);
    fbase.set_cls(fbase.NSSORTDESCRIPTOR, sd);
    fbase.cm(sd, "sortDescriptorWithKey:ascending:", "@28@0:8@16c24", base.fn_addr(quasar_NSSortDescriptor_withKey));
    fbase.cm(sd, "sortDescriptorWithKey:ascending:selector:", "@36@0:8@16c24:28", base.fn_addr(quasar_NSSortDescriptor_withKeySelector));
    fbase.cm(sd, "sortDescriptorWithKey:ascending:comparator:", "@36@0:8@16c24@?28", base.fn_addr(quasar_NSSortDescriptor_withKeyComparator));
    fbase.im(sd, "initWithKey:ascending:", "@28@0:8@16c24", base.fn_addr(quasar_NSSortDescriptor_initWithKey));
    fbase.im(sd, "initWithKey:ascending:selector:", "@36@0:8@16c24:28", base.fn_addr(quasar_NSSortDescriptor_initWithKeySelector));
    fbase.im(sd, "initWithKey:ascending:comparator:", "@36@0:8@16c24@?28", base.fn_addr(quasar_NSSortDescriptor_initWithKeyComparator));
    fbase.im(sd, "dealloc", "v16@0:8", base.fn_addr(quasar_NSSortDescriptor_dealloc));
    fbase.im(sd, "key", "@16@0:8", base.fn_addr(quasar_NSSortDescriptor_key));
    fbase.im(sd, "ascending", "c16@0:8", base.fn_addr(quasar_NSSortDescriptor_ascending));
    fbase.im(sd, "selector", ":16@0:8", base.fn_addr(quasar_NSSortDescriptor_selector));
    fbase.im(sd, "comparator", "@?16@0:8", base.fn_addr(quasar_NSSortDescriptor_comparator));
    fbase.im(sd, "compareObject:toObject:", "q32@0:8@16@24", base.fn_addr(quasar_NSSortDescriptor_compareObject));
    fbase.im(sd, "reversedSortDescriptor", "@16@0:8", base.fn_addr(quasar_NSSortDescriptor_reversed));
    fbase.im(sd, "copy", "@16@0:8", base.fn_addr(quasar_NSSortDescriptor_copy));
    fbase.im(sd, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSSortDescriptor_isEqual));
    fbase.im(sd, "hash", "Q16@0:8", base.fn_addr(quasar_NSSortDescriptor_hash));
    fbase.im(sd, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSSortDescriptor_copyWithZone));
    fbase.im(fbase.cls(fbase.NSARRAY), "sortedArrayUsingDescriptors:", "@24@0:8@16", base.fn_addr(quasar_NSArray_sortedArrayUsingDescriptors));
    fbase.im(fbase.cls(fbase.NSMUTABLEARRAY), "sortUsingDescriptors:", "v24@0:8@16", base.fn_addr(quasar_NSMutableArray_sortUsingDescriptors));
}

// ---- exports ------------------------------------------------------------------------------------

// The empty array and dictionary clang's literals @[] and @{} load from
// the cells ___NSArray0__ and ___NSDictionary0__ when targeting macOS 11
// and later: immortal, shared objects.
static u64[2] EMPTY = {};
// The cell holding empty collection k, made on first use.
u64 empty_cell(u32 k) {
    u64 o = empty(k);
    unsafe { return u64(addr(&EMPTY[usize(k)])); }
}
u64 empty(u32 k) {
    unsafe {
        u64* slot = &mut EMPTY[usize(k)];
        u64 have = atomic_load::<u64>(slot, acquire);
        if (have != 0) return have;
        u64 o = 0;
        if (k == 0) {
            o = array.quasar_CFArrayCreate(0, 0, 0, object.array_callbacks());
        } else {
            o = dictionary.quasar_CFDictionaryCreate(0, 0, 0, 0, object.key_callbacks(), object.value_callbacks());
        }
        base.store32(o + 12, 0xffffffff);   // immortal
        u64 old = atomic_cas::<u64>(slot, 0, o, seq_cst, acquire);
        return old == 0 ? o : old;
    }
}

// Foundation's error constants (data symbols).
public constexpr u32 COUNT = 12;
public str<'static> name(u32 i) { return error_symbol(i); }
public u64 address(u32 i) { return error.cell(error_constant(i)); }

// The empty collections, which macOS's CoreFoundation exports (data
// symbols; frameworks.nc lists them with CoreFoundation's).
public constexpr u32 NEMPTY = 2;
public str<'static> empty_name(u32 i) { return i == 0 ? "___NSArray0__" : "___NSDictionary0__"; }
public optional<u64> empty_lookup(str n) {
    for (u32 i = 0; i < NEMPTY; i++) {
        if (base.same(empty_name(i), n)) return some(empty_cell(i));
    }
    return none;
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
