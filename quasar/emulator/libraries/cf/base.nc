// emulator.libraries.cf.base: the object model shared by Quasar's
// CoreFoundation types (docs/FRAMEWORKS.md §2).
//
// Every object starts with the same 16 bytes:
//
//     u64 isa     the address of the type's class word (below)
//     u32 flags   HEAP (reference counted), and per-type bits
//     u32 rc      the retain count, for HEAP objects
//
// The layout is Quasar's own, except that a constant string built by
// clang's CFSTR() (section __DATA,__cfstring: isa, flags 0x7c8 or 0x7d0,
// characters, length) must be a valid string object: so the string class
// word is what ___CFConstantStringClassReference names, the flag word sits
// at offset 8, and HEAP (bit 0) is clear in clang's flags, which makes
// such strings immortal.
//
// Types register their operations (finalize, equal, hash, describe) here
// by address, so that CFRelease, CFEqual, CFHash and CFCopyDescription
// (libraries.cf.object) dispatch without importing every type's module.
// Retain counts change atomically; the objects themselves are not
// thread-safe, as on macOS.
@mode(controlled) module emulator.libraries.cf.base;
import emulator.core.text;
import emulator.runtime.libc;

extern "C" {
    c_void* calloc(usize n, usize size);
    c_void* malloc(usize size);
    c_void* realloc(c_void* p, usize size);
    void free(c_void* p);
    c_int write(c_int fd, const u8* buf, usize n);
    void abort();
}

// Heap objects made by create and not yet freed (the leak check of
// docs/FOUNDATION.md §4: libraries.frameworks reports it at exit).
static u64 LIVE_OBJECTS = 0;
public u64 live_objects() { unsafe { return atomic_load::<u64>(&LIVE_OBJECTS, relaxed); } }

public struct Header {
    public u64 isa;
    public u32 flags;
    public u32 rc;
}

public constexpr u32 HEAP = 0x1;
public constexpr u32 MUTABLE = 0x2;

// Type IDs. CFGetTypeID's values are Quasar's own; programs compare them
// with the GetTypeID functions' results, as Apple's documentation asks.
public constexpr u64 TYPE_ALLOCATOR = 2;
public constexpr u64 TYPE_STRING = 7;
public constexpr u64 TYPE_NULL = 16;
public constexpr u64 TYPE_SET = 17;
public constexpr u64 TYPE_BAG = 23;
public constexpr u64 TYPE_DICTIONARY = 18;
public constexpr u64 TYPE_ARRAY = 19;
public constexpr u64 TYPE_DATA = 20;
public constexpr u64 TYPE_BOOLEAN = 21;
public constexpr u64 TYPE_NUMBER = 22;
public constexpr u64 TYPE_COLORSPACE = 40;
public constexpr u64 TYPE_CONTEXT = 41;
public constexpr u64 MAX_TYPES = 64;
constexpr usize NTYPES = 64;

// One class slot per type: an object's isa is the address of its type's
// slot. A slot is the size of an Objective-C class (5 words), so the
// Objective-C runtime can make it the type's bridged class
// (docs/OBJC_RUNTIME.md §7, milestone O5); nothing here reads its
// contents. The string slot is ___CFConstantStringClassReference.
static u64[16] STRING_CLASS = {};
static u64[NTYPES * 5] CLASS_WORDS = {};
static u8[NTYPES] REGISTERED = {};
constexpr u64 SLOT = 40;

// Registered operations, by type: finalize, equal, hash, describe (C
// function addresses or 0), and the type's name (address, length).
static u64[NTYPES * 6] OPS = {};

public u64 class_word(u64 type) {
    unsafe {
        if (type == TYPE_STRING) return u64(addr(&STRING_CLASS[0]));
        REGISTERED[usize(type)] = 1;
        return u64(addr(&CLASS_WORDS[0])) + type * SLOT;
    }
}

// The type of object o, or 0 when its isa is no class slot of Quasar's.
public u64 type_of(u64 o) {
    if (o == 0) return 0;
    unsafe {
        u64 isa = *ptr_from_addr::<u64>(usize(o));
        u64 s = u64(addr(&STRING_CLASS[0]));
        if (isa == s) return TYPE_STRING;
        u64 first = u64(addr(&CLASS_WORDS[0]));
        if (isa < first || isa >= first + MAX_TYPES * SLOT || (isa - first) % SLOT != 0) return 0;
        u64 t = (isa - first) / SLOT;
        return REGISTERED[usize(t)] != 0 ? t : 0;
    }
}

// ---- Objective-C objects in CF calls ----------------------------------------------

// Toll-free bridging the other way (milestone O5): CF functions that take
// any object (CFRetain, CFRelease, CFEqual, CFHash, CFCopyDescription, the
// kCFType callbacks, %@) accept Objective-C objects through these
// functions, which the Objective-C runtime sets: [0] whether o is an
// Objective-C object, [1] retain, [2] release, [3] isEqual: (a, b), [4]
// hash, [5] a +1 description string, [6] retainCount, [7] called with a
// CF object about to be freed (weak references to it are cleared).
static u64[8] OBJC = {};
public constexpr usize OBJC_RETAIN = 1;
public constexpr usize OBJC_RELEASE = 2;
public constexpr usize OBJC_EQUAL = 3;
public constexpr usize OBJC_HASH = 4;
public constexpr usize OBJC_DESCRIBE = 5;
public constexpr usize OBJC_RETAIN_COUNT = 6;
public constexpr usize OBJC_FREEING = 7;

// Whether type t has a class slot (it was registered).
public bool is_registered(u64 t) {
    if (t == TYPE_STRING) return true;
    if (t == 0 || t >= MAX_TYPES) return false;
    unsafe { return REGISTERED[usize(t)] != 0; }
}

public void set_objc(usize which, u64 f) { unsafe { OBJC[which] = f; } }
public u64 objc_fn(usize which) { unsafe { return OBJC[which]; } }

// Whether o is an Objective-C object that is not one of CF's own.
public bool is_objc(u64 o) {
    if (o == 0 || type_of(o) != 0) return false;
    u64 f = objc_fn(0);
    return f != 0 && boolean(call1(f, o));
}

public bool has_type(u64 o, u64 type) { return type_of(o) == type; }

public void register(u64 type, str<'static> name, u64 finalize, u64 equal, u64 hash, u64 describe) {
    u64 w = class_word(type);
    unsafe {
        usize b = usize(type) * 6;
        OPS[b] = finalize;
        OPS[b + 1] = equal;
        OPS[b + 2] = hash;
        OPS[b + 3] = describe;
        OPS[b + 4] = u64(addr(name.as_ptr()));
        OPS[b + 5] = u64(name.len);
    }
}

public u64 op(u64 type, usize which) {
    if (type >= MAX_TYPES) return 0;
    unsafe { return OPS[usize(type) * 6 + which]; }
}
public constexpr usize OP_FINALIZE = 0;
public constexpr usize OP_EQUAL = 1;
public constexpr usize OP_HASH = 2;
public constexpr usize OP_DESCRIBE = 3;

// The registered name of a type ("CFString"), or "CFType".
public str<'static> type_name(u64 type) {
    if (type == 0 || type >= MAX_TYPES) return "CFType";
    unsafe {
        usize b = usize(type) * 6;
        if (OPS[b + 4] == 0) return "CFType";
        const u8* p = ptr_from_addr::<u8>(usize(OPS[b + 4]));
        return slice_from_raw(p, usize(OPS[b + 5]));
    }
}

public Header* header(u64 o) { unsafe { return ptr_from_addr::<Header>(usize(o)); } }

// A new zeroed object of size bytes (at least the header), with retain
// count 1; 0 when memory is short.
public u64 create(u64 type, usize size, u32 flags) {
    unsafe {
        c_void* p = calloc(1, size);
        if (p == null) return 0;
        Header* h = ptr_from_addr::<Header>(addr(p));
        h->isa = class_word(type);
        h->flags = flags | HEAP;
        h->rc = 1;
        atomic_fetch_add::<u64>(&mut LIVE_OBJECTS, 1, relaxed);
        return u64(addr(p));
    }
}

// Sets up a static (immortal) object in place.
public void make_static(u64 o, u64 type, u32 flags) {
    Header* h = header(o);
    unsafe {
        h->isa = class_word(type);
        h->flags = flags & ~HEAP;
        h->rc = 0;
    }
}

public bool is_heap(u64 o) {
    unsafe { return (header(o)->flags & HEAP) != 0; }
}

public u32 flags(u64 o) { unsafe { return header(o)->flags; } }

public void set_flags(u64 o, u32 f) { unsafe { header(o)->flags = f; } }

u32* rc_word(u64 o) { unsafe { return ptr_from_addr::<u32>(usize(o + 12)); } }

public void retain(u64 o) {
    if (!is_heap(o)) return;
    u32* rc = rc_word(o);
    unsafe {
        while (true) {
            u32 v = atomic_load::<u32>(rc, relaxed);
            if (v == 0xffffffff) return;   // saturated: the object lives on
            if (atomic_cas::<u32>(rc, v, v + 1, seq_cst, relaxed) == v) return;
        }
    }
}

// Drops one reference; true when it was the last one (the caller then
// finalizes and frees the object).
public bool release(u64 o) {
    if (!is_heap(o)) return false;
    u32* rc = rc_word(o);
    unsafe {
        while (true) {
            u32 v = atomic_load::<u32>(rc, acquire);
            if (v == 0xffffffff) return false;
            if (v == 0) {
                fatal("CFRelease: an object was released more times than it was retained");
            }
            if (atomic_cas::<u32>(rc, v, v - 1, seq_cst, relaxed) == v) return v == 1;
        }
    }
    return false;
}

public u64 retain_count(u64 o) {
    if (!is_heap(o)) return 0x7fffffffffffffff;
    unsafe { return u64(atomic_load::<u32>(rc_word(o), relaxed)); }
}

// ---- memory ---------------------------------------------------------------------

public u64 mem_alloc(usize n) {
    unsafe {
        c_void* p = malloc(n == 0 ? 1 : n);
        if (p == null) fatal("CoreFoundation: out of memory");
        return u64(addr(p));
    }
}

public u64 mem_zalloc(usize n) {
    unsafe {
        c_void* p = calloc(1, n == 0 ? 1 : n);
        if (p == null) fatal("CoreFoundation: out of memory");
        return u64(addr(p));
    }
}

public u64 mem_grow(u64 p, usize n) {
    unsafe {
        c_void* q = realloc(p == 0 ? null : ptr_from_addr::<c_void>(usize(p)), n == 0 ? 1 : n);
        if (q == null) fatal("CoreFoundation: out of memory");
        return u64(addr(q));
    }
}

public void mem_free(u64 p) {
    if (p == 0) return;
    unsafe { free(ptr_from_addr::<c_void>(usize(p))); }
}

public void free_object(u64 o) {
    if (o == 0) return;
    unsafe { atomic_fetch_sub::<u64>(&mut LIVE_OBJECTS, 1, relaxed); }
    mem_free(o);
}

public void fatal_in(str function, str msg) {
    unsafe {
        write(2, "quasar: ".as_ptr(), 8);
        write(2, function.as_ptr(), function.len);
        write(2, ": ".as_ptr(), 2);
        write(2, msg.as_ptr(), msg.len);
        write(2, "\n".as_ptr(), 1);
        abort();
    }
}

public u64 fn_addr<F>(F f) { return libc.fn_addr(f); }
public i64 int64(u64 v) { return libc.int64(v); }
public i32 int32(u64 v) { return libc.int32(v); }
public bool same(str a, str b) { return text.equals(a, b); }

// A programming error in the guest that macOS would also stop on
// (CFRelease(NULL), an over-release): reports it and aborts, as
// CoreFoundation does.
public void fatal(str msg) {
    unsafe {
        write(2, "quasar: ".as_ptr(), 8);
        write(2, msg.as_ptr(), msg.len);
        write(2, "\n".as_ptr(), 1);
        abort();
    }
}

// ---- small helpers on guest memory ----------------------------------------------

public u64 load64(u64 a) { unsafe { return *ptr_from_addr::<u64>(usize(a)); } }
public void store64(u64 a, u64 v) { unsafe { *ptr_from_addr::<u64>(usize(a)) = v; } }
public u32 load32(u64 a) { unsafe { return *ptr_from_addr::<u32>(usize(a)); } }
public void store32(u64 a, u32 v) { unsafe { *ptr_from_addr::<u32>(usize(a)) = v; } }
public u16 load16(u64 a) { unsafe { return *ptr_from_addr::<u16>(usize(a)); } }
public void store16(u64 a, u16 v) { unsafe { *ptr_from_addr::<u16>(usize(a)) = v; } }
public u8 load8(u64 a) { unsafe { return *ptr_from_addr::<u8>(usize(a)); } }
public void store8(u64 a, u8 v) { unsafe { *ptr_from_addr::<u8>(usize(a)) = v; } }

public void copy(u64 dst, u64 src, usize n) {
    for (usize i = 0; i < n; i++) store8(dst + u64(i), load8(src + u64(i)));
}

// Calls a C function at address f with two arguments (a guest callback,
// or one of Quasar's own).
public u64 call2(u64 f, u64 a, u64 b) {
    @callconv(c) u64 fn(u64, u64) p = quasar_cf_pick2;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a, b); }
}
public u64 call3(u64 f, u64 a, u64 b, u64 c) {
    @callconv(c) u64 fn(u64, u64, u64) p = quasar_cf_pick3;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a, b, c); }
}
public u64 call1(u64 f, u64 a) { return libc.call1r(f, a); }

public extern "C" u64 quasar_cf_pick2(u64 a, u64 b) { return a; }
public extern "C" u64 quasar_cf_pick3(u64 a, u64 b, u64 c) { return a; }

// A guest Boolean (unsigned char) result: only the low byte is defined.
public bool boolean(u64 v) { return (v & 0xff) != 0; }
