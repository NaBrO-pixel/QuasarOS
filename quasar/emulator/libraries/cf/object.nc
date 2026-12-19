// emulator.libraries.cf.object: the functions every CoreFoundation type
// shares (CFRetain, CFRelease, CFEqual, CFHash, CFCopyDescription, CFShow),
// allocators, the standard collection callbacks and absolute time
// (docs/FRAMEWORKS.md §2).
//
// Allocators: every object is allocated with malloc. kCFAllocatorDefault
// (NULL), kCFAllocatorSystemDefault and kCFAllocatorMalloc are accepted
// everywhere and behave the same; kCFAllocatorNull's Allocate returns
// NULL. Quasar has no CFAllocatorCreate, so a guest holds no other
// allocator.
@mode(controlled) module emulator.libraries.cf.object;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.string;

extern "C" {
    c_int gettimeofday(u64* tv, c_void* tz);
    c_int write(c_int fd, const u8* buf, usize n);
}

// ---- retain, release, identity ------------------------------------------------------

// o must be a CF object or (bridged) an Objective-C object.
void check(u64 o, str what) {
    if (o == 0) base.fatal_in(what, "NULL argument");
    if (base.type_of(o) == 0 && !base.is_objc(o)) base.fatal_in(what, "the argument is not a CoreFoundation object Quasar created");
}

// Retain and release for any object: CF's count, or the Objective-C
// object's own retain and release.
public void retain(u64 o) {
    if (base.type_of(o) == 0 && base.is_objc(o)) {
        u64 r = base.call1(base.objc_fn(base.OBJC_RETAIN), o);
        return;
    }
    base.retain(o);
}

public extern "C" u64 quasar_CFRetain(u64 o) {
    check(o, "CFRetain");
    retain(o);
    return o;
}

public void release(u64 o) {
    if (base.type_of(o) == 0 && base.is_objc(o)) {
        u64 r = base.call1(base.objc_fn(base.OBJC_RELEASE), o);
        return;
    }
    if (base.release(o)) {
        u64 f = base.op(base.type_of(o), base.OP_FINALIZE);
        if (f != 0) base.call1(f, o);
        u64 g = base.objc_fn(base.OBJC_FREEING);
        if (g != 0) base.call1(g, o);
        base.free_object(o);
    }
}

public extern "C" void quasar_CFRelease(u64 o) {
    check(o, "CFRelease");
    release(o);
}

public extern "C" i64 quasar_CFGetRetainCount(u64 o) {
    check(o, "CFGetRetainCount");
    if (base.type_of(o) == 0) return base.int64(base.call1(base.objc_fn(base.OBJC_RETAIN_COUNT), o));
    return base.int64(base.retain_count(o));
}

public extern "C" u64 quasar_CFGetTypeID(u64 o) {
    check(o, "CFGetTypeID");
    return base.type_of(o);
}

public bool equal(u64 a, u64 b) {
    if (a == b) return true;
    if (base.is_objc(a)) return base.boolean(base.call2(base.objc_fn(base.OBJC_EQUAL), a, b));
    u64 t = base.type_of(a);
    if (t == 0 || t != base.type_of(b)) return false;
    u64 f = base.op(t, base.OP_EQUAL);
    if (f == 0) return false;
    return base.boolean(base.call2(f, a, b));
}

public extern "C" bool quasar_CFEqual(u64 a, u64 b) {
    check(a, "CFEqual");
    check(b, "CFEqual");
    return equal(a, b);
}

public u64 hash(u64 o) {
    if (base.is_objc(o)) return base.call1(base.objc_fn(base.OBJC_HASH), o);
    u64 f = base.op(base.type_of(o), base.OP_HASH);
    if (f == 0) return o;
    return base.call1(f, o);
}

public extern "C" u64 quasar_CFHash(u64 o) {
    check(o, "CFHash");
    return hash(o);
}

// A new string describing o (+1): the type's description, or
// "<CFType 0x...>" for a type without one.
public u64 describe(u64 o) {
    if (base.is_objc(o)) return base.call1(base.objc_fn(base.OBJC_DESCRIBE), o);
    u64 t = base.type_of(o);
    u64 f = base.op(t, base.OP_DESCRIBE);
    if (f != 0) return base.call1(f, o);
    buf.Buf b = buf.make();
    buf.byte(&mut b, '<');
    buf.text(&mut b, base.type_name(t));
    buf.text(&mut b, " 0x");
    buf.hex(&mut b, o);
    buf.byte(&mut b, '>');
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}

public extern "C" u64 quasar_CFCopyDescription(u64 o) {
    check(o, "CFCopyDescription");
    return describe(o);
}

public extern "C" u64 quasar_CFCopyTypeIDDescription(u64 t) {
    if (t == 0 || t >= base.MAX_TYPES) return 0;
    return string.from_str(base.type_name(t));
}

// Writes o's description and a newline to standard error.
public extern "C" void quasar_CFShow(u64 o) {
    buf.Buf b = buf.make();
    if (o == 0) {
        buf.text(&mut b, "(null)");
    } else if (base.type_of(o) == 0 && !base.is_objc(o)) {
        buf.text(&mut b, "<0x");
        buf.hex(&mut b, o);
        buf.byte(&mut b, '>');
    } else {
        u64 d = describe(o);
        string.utf8(d, &mut b);
        release(d);
    }
    buf.byte(&mut b, '\n');
    unsafe { write(2, ptr_from_addr::<u8>(usize(b.p)), b.len); }
    buf.release(&mut b);
}

// ---- allocators ------------------------------------------------------------------------

static u64[2] SYSTEM_ALLOCATOR = {};
static u64[2] MALLOC_ALLOCATOR = {};
static u64[2] NULL_ALLOCATOR = {};
static u64 DEFAULT_VAR = 0;
static u64 SYSTEM_VAR = 0;
static u64 MALLOC_VAR = 0;
static u64 NULL_VAR = 0;

u64 system_allocator() { unsafe { return u64(addr(&SYSTEM_ALLOCATOR[0])); } }
u64 null_allocator() { unsafe { return u64(addr(&NULL_ALLOCATOR[0])); } }

public extern "C" u64 quasar_CFAllocatorGetTypeID() { return base.TYPE_ALLOCATOR; }
public extern "C" u64 quasar_CFAllocatorGetDefault() { return system_allocator(); }

public extern "C" u64 quasar_CFGetAllocator(u64 o) {
    check(o, "CFGetAllocator");
    return system_allocator();
}

public extern "C" u64 quasar_CFAllocatorAllocate(u64 a, i64 size, u64 hint) {
    if (a == null_allocator() || size <= 0) return 0;
    return base.mem_alloc(usize(size));
}

public extern "C" u64 quasar_CFAllocatorReallocate(u64 a, u64 p, i64 size, u64 hint) {
    if (a == null_allocator()) return 0;
    if (size <= 0) {
        base.mem_free(p);
        return 0;
    }
    return base.mem_grow(p, usize(size));
}

public extern "C" void quasar_CFAllocatorDeallocate(u64 a, u64 p) {
    if (a != null_allocator()) base.mem_free(p);
}

// ---- standard callbacks -------------------------------------------------------------------

public extern "C" u64 quasar_cf_retain_callback(u64 alloc, u64 v) {
    retain(v);
    return v;
}
public extern "C" void quasar_cf_release_callback(u64 alloc, u64 v) { release(v); }
public extern "C" u64 quasar_cf_copy_string_callback(u64 alloc, u64 v) {
    if (string.is_string(v)) return quasar_CFStringCreateCopy_shim(v);
    retain(v);
    return v;
}
u64 quasar_CFStringCreateCopy_shim(u64 v) {
    if (!string.is_mutable(v)) {
        base.retain(v);
        return v;
    }
    return string.from_units(string.chars(v), string.length(v));
}
public extern "C" u64 quasar_cf_describe_callback(u64 v) { return describe(v); }
public extern "C" bool quasar_cf_equal_callback(u64 a, u64 b) { return equal(a, b); }
public extern "C" u64 quasar_cf_hash_callback(u64 v) { return hash(v); }

// kCFTypeArrayCallBacks {version, retain, release, copyDescription, equal}
static u64[5] TYPE_ARRAY_CALLBACKS = {};
// kCFTypeDictionaryKeyCallBacks {..., hash}
static u64[6] TYPE_KEY_CALLBACKS = {};
static u64[6] COPY_STRING_KEY_CALLBACKS = {};
// kCFTypeDictionaryValueCallBacks
static u64[5] TYPE_VALUE_CALLBACKS = {};

// Absolute time: seconds since 2001-01-01 00:00:00 UTC.
constexpr f64 SINCE_1970 = 978307200.0;
constexpr f64 SINCE_1904 = 3061152000.0;
static f64 SINCE_1970_VAR = 978307200.0;
static f64 SINCE_1904_VAR = 3061152000.0;

public extern "C" f64 quasar_CFAbsoluteTimeGetCurrent() {
    u64[2] tv = {0, 0};
    unsafe { gettimeofday(&mut tv[0], null); }
    return f64(tv[0]) + f64(tv[1]) / 1000000.0 - SINCE_1970;
}

public void init() {
    base.register(base.TYPE_ALLOCATOR, "CFAllocator", 0, 0, 0, 0);
    base.make_static(system_allocator(), base.TYPE_ALLOCATOR, 0);
    unsafe {
        base.make_static(u64(addr(&MALLOC_ALLOCATOR[0])), base.TYPE_ALLOCATOR, 0);
        base.make_static(null_allocator(), base.TYPE_ALLOCATOR, 0);
        DEFAULT_VAR = 0;
        SYSTEM_VAR = system_allocator();
        MALLOC_VAR = u64(addr(&MALLOC_ALLOCATOR[0]));
        NULL_VAR = null_allocator();
        u64 r = base.fn_addr(quasar_cf_retain_callback);
        u64 l = base.fn_addr(quasar_cf_release_callback);
        u64 d = base.fn_addr(quasar_cf_describe_callback);
        u64 e = base.fn_addr(quasar_cf_equal_callback);
        u64 h = base.fn_addr(quasar_cf_hash_callback);
        TYPE_ARRAY_CALLBACKS[0] = 0;
        TYPE_ARRAY_CALLBACKS[1] = r;
        TYPE_ARRAY_CALLBACKS[2] = l;
        TYPE_ARRAY_CALLBACKS[3] = d;
        TYPE_ARRAY_CALLBACKS[4] = e;
        TYPE_KEY_CALLBACKS[0] = 0;
        TYPE_KEY_CALLBACKS[1] = r;
        TYPE_KEY_CALLBACKS[2] = l;
        TYPE_KEY_CALLBACKS[3] = d;
        TYPE_KEY_CALLBACKS[4] = e;
        TYPE_KEY_CALLBACKS[5] = h;
        COPY_STRING_KEY_CALLBACKS[0] = 0;
        COPY_STRING_KEY_CALLBACKS[1] = base.fn_addr(quasar_cf_copy_string_callback);
        COPY_STRING_KEY_CALLBACKS[2] = l;
        COPY_STRING_KEY_CALLBACKS[3] = d;
        COPY_STRING_KEY_CALLBACKS[4] = e;
        COPY_STRING_KEY_CALLBACKS[5] = h;
        TYPE_VALUE_CALLBACKS[0] = 0;
        TYPE_VALUE_CALLBACKS[1] = r;
        TYPE_VALUE_CALLBACKS[2] = l;
        TYPE_VALUE_CALLBACKS[3] = d;
        TYPE_VALUE_CALLBACKS[4] = e;
    }
}

u64 data_symbol(u32 which) {
    unsafe {
        if (which == 0) return u64(addr(&DEFAULT_VAR));
        if (which == 1) return u64(addr(&SYSTEM_VAR));
        if (which == 2) return u64(addr(&MALLOC_VAR));
        if (which == 3) return u64(addr(&NULL_VAR));
        if (which == 4) return u64(addr(&TYPE_ARRAY_CALLBACKS[0]));
        if (which == 5) return u64(addr(&TYPE_KEY_CALLBACKS[0]));
        if (which == 6) return u64(addr(&COPY_STRING_KEY_CALLBACKS[0]));
        if (which == 7) return u64(addr(&TYPE_VALUE_CALLBACKS[0]));
        if (which == 8) return u64(addr(&SINCE_1970_VAR));
        return u64(addr(&SINCE_1904_VAR));
    }
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 26;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFRetain";
        case 1: return "_CFRelease";
        case 2: return "_CFGetRetainCount";
        case 3: return "_CFGetTypeID";
        case 4: return "_CFEqual";
        case 5: return "_CFHash";
        case 6: return "_CFCopyDescription";
        case 7: return "_CFCopyTypeIDDescription";
        case 8: return "_CFShow";
        case 9: return "_CFGetAllocator";
        case 10: return "_CFAllocatorGetTypeID";
        case 11: return "_CFAllocatorGetDefault";
        case 12: return "_CFAllocatorAllocate";
        case 13: return "_CFAllocatorReallocate";
        case 14: return "_CFAllocatorDeallocate";
        case 15: return "_CFAbsoluteTimeGetCurrent";
        case 16: return "_kCFAllocatorDefault";
        case 17: return "_kCFAllocatorSystemDefault";
        case 18: return "_kCFAllocatorMalloc";
        case 19: return "_kCFAllocatorNull";
        case 20: return "_kCFTypeArrayCallBacks";
        case 21: return "_kCFTypeDictionaryKeyCallBacks";
        case 22: return "_kCFCopyStringDictionaryKeyCallBacks";
        case 23: return "_kCFTypeDictionaryValueCallBacks";
        case 24: return "_kCFAbsoluteTimeIntervalSince1970";
        case 25: return "_kCFAbsoluteTimeIntervalSince1904";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFRetain);
        case 1: return base.fn_addr(quasar_CFRelease);
        case 2: return base.fn_addr(quasar_CFGetRetainCount);
        case 3: return base.fn_addr(quasar_CFGetTypeID);
        case 4: return base.fn_addr(quasar_CFEqual);
        case 5: return base.fn_addr(quasar_CFHash);
        case 6: return base.fn_addr(quasar_CFCopyDescription);
        case 7: return base.fn_addr(quasar_CFCopyTypeIDDescription);
        case 8: return base.fn_addr(quasar_CFShow);
        case 9: return base.fn_addr(quasar_CFGetAllocator);
        case 10: return base.fn_addr(quasar_CFAllocatorGetTypeID);
        case 11: return base.fn_addr(quasar_CFAllocatorGetDefault);
        case 12: return base.fn_addr(quasar_CFAllocatorAllocate);
        case 13: return base.fn_addr(quasar_CFAllocatorReallocate);
        case 14: return base.fn_addr(quasar_CFAllocatorDeallocate);
        case 15: return base.fn_addr(quasar_CFAbsoluteTimeGetCurrent);
        case 16: return data_symbol(0);
        case 17: return data_symbol(1);
        case 18: return data_symbol(2);
        case 19: return data_symbol(3);
        case 20: return data_symbol(4);
        case 21: return data_symbol(5);
        case 22: return data_symbol(6);
        case 23: return data_symbol(7);
        case 24: return data_symbol(8);
        case 25: return data_symbol(9);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

// The standard callback structures, for collections Quasar creates itself.
public u64 array_callbacks() { return data_symbol(4); }
public u64 key_callbacks() { return data_symbol(5); }
public u64 value_callbacks() { return data_symbol(7); }
public u64 copy_key_callbacks() { return data_symbol(6); }
