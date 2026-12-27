// emulator.objc.blocks: the block runtime (docs/OBJC_RUNTIME.md §7,
// milestone O4, OD-8), as clang's block ABI documents it ("Block
// Implementation Specification" in clang's documentation): what
// libSystem exports on macOS as _Block_copy, _Block_release,
// _Block_object_assign, _Block_object_dispose and the _NSConcrete*Block
// classes, and libobjc's objc_retainBlock.
//
// A block literal is {isa, flags (u32), reserved (u32), invoke,
// descriptor, captured variables}; its descriptor {reserved, size, then
// copy and dispose helpers when BLOCK_HAS_COPY_DISPOSE, then a signature
// when BLOCK_HAS_SIGNATURE}. A heap block keeps its reference count in
// bits 1-15 of its flags (counted in twos; at 0xfffe it is latched and
// never freed). A __block variable is a "byref" structure {isa,
// forwarding, flags (u32), size (u32), then keep and destroy helpers
// (at 24 and 32) when BLOCK_BYREF_HAS_COPY_DISPOSE, then a layout string
// when the layout is extended, then the variable}; copying the
// first block that uses it moves it to the heap, and the stack copy's
// forwarding then points there.
//
// Blocks are objects: _NSConcreteStackBlock, _NSConcreteMallocBlock and
// _NSConcreteGlobalBlock are Objective-C classes (__NSStackBlock__,
// __NSMallocBlock__ and __NSGlobalBlock__, subclasses of NSBlock, a
// subclass of NSObject) whose retain, release and copy go to the
// functions here.
@mode(controlled) module emulator.objc.blocks;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.memory;
import emulator.objc.nsobject;

extern "C" {
    c_void* malloc(usize n);
    void free(c_void* p);
    c_void* memmove(c_void* d, const c_void* s, usize n);
}

// Block flags.
public constexpr u32 DEALLOCATING = 0x1;
public constexpr u32 REFCOUNT_MASK = 0xfffe;
public constexpr u32 NEEDS_FREE = 0x1000000;
public constexpr u32 HAS_COPY_DISPOSE = 0x2000000;
public constexpr u32 IS_GLOBAL = 0x10000000;
public constexpr u32 USE_STRET = 0x20000000;
public constexpr u32 HAS_SIGNATURE = 0x40000000;
// __block variable flags.
public constexpr u32 BYREF_LAYOUT_MASK = 0xf0000000;
public constexpr u32 BYREF_LAYOUT_EXTENDED = 0x10000000;
// The kinds _Block_object_assign and _dispose are given.
public constexpr u32 FIELD_IS_OBJECT = 3;
public constexpr u32 FIELD_IS_BLOCK = 7;
public constexpr u32 FIELD_IS_BYREF = 8;
public constexpr u32 FIELD_IS_WEAK = 16;
public constexpr u32 BYREF_CALLER = 128;

// The classes: NSBlock, then the stack, malloc and global block classes,
// each a class_t of 5 words, and their metaclasses.
static u64[20] CLASSES = {};
static u64[20] METAS = {};
static bool READY = false;

u64 class_at(u64 i) { unsafe { return u64(addr(&CLASSES)) + 40 * i; } }
u64 meta_at(u64 i) { unsafe { return u64(addr(&METAS)) + 40 * i; } }
public u64 stack_class() { return class_at(1); }
public u64 malloc_class() { return class_at(2); }
public u64 global_class() { return class_at(3); }

// ---- the flags word ------------------------------------------------------------------------

u32* flags_ptr(u64 a) { unsafe { return ptr_from_addr::<u32>(usize(a)); } }
u32 load_flags(u64 a) { unsafe { return atomic_load::<u32>(flags_ptr(a), acquire); } }
u64 rd(u64 a) { return classes.rd(a); }
void wr(u64 a, u64 v) { classes.wr(a, v); }

// Adds one reference (2 in the field) unless the count is latched.
void latching_incr(u64 a) {
    while (true) {
        u32 old = load_flags(a);
        if ((old & REFCOUNT_MASK) == REFCOUNT_MASK) return;
        unsafe {
            if (atomic_cas::<u32>(flags_ptr(a), old, old + 2, acq_rel, acquire) == old) return;
        }
    }
}

// Drops one reference; true when that was the last one (the flags then
// say deallocating). A latched or zero count never deallocates.
bool latching_decr(u64 a) {
    while (true) {
        u32 old = load_flags(a);
        if ((old & REFCOUNT_MASK) == REFCOUNT_MASK) return false;
        if ((old & REFCOUNT_MASK) == 0) return false;
        u32 next = old - 2;
        bool last = false;
        if ((old & (REFCOUNT_MASK | DEALLOCATING)) == 2) {
            next = old - 1;
            last = true;
        }
        unsafe {
            if (atomic_cas::<u32>(flags_ptr(a), old, next, acq_rel, acquire) == old) return last;
        }
    }
}

// ---- blocks --------------------------------------------------------------------------------

public extern "C" u64 quasar_Block_copy(u64 b) {
    if (b == 0) return 0;
    u32 f = load_flags(b + 8);
    if ((f & NEEDS_FREE) != 0) {
        latching_incr(b + 8);
        return b;
    }
    if ((f & IS_GLOBAL) != 0) return b;
    u64 desc = rd(b + 24);
    u64 size = rd(desc + 8);
    u64 r = 0;
    unsafe {
        r = u64(addr(malloc(usize(size))));
        if (r == 0) return 0;
        c_void* m = memmove(ptr_from_addr::<c_void>(usize(r)), ptr_from_addr::<c_void>(usize(b)), usize(size));
        *flags_ptr(r + 8) = (f & ~(REFCOUNT_MASK | DEALLOCATING)) | NEEDS_FREE | 2;
    }
    if ((f & HAS_COPY_DISPOSE) != 0) {
        u64 x = base.call2(rd(desc + 16), r, b);
    }
    wr(r, malloc_class());
    return r;
}

// A heap block (+1) for the frameworks' own completion handlers: its
// invoke is f (called with the block and the handler's arguments) and
// the word at +32 is ctx (read with native_context). No copy or dispose
// helpers: ctx is not retained or released by the block.
static u64[2] NATIVE_DESCRIPTOR = {0, 40};
public u64 native_block(u64 f, u64 ctx) {
    u64 r = 0;
    unsafe {
        r = u64(addr(malloc(40)));
        if (r == 0) return 0;
        *flags_ptr(r + 8) = NEEDS_FREE | 2;
        *flags_ptr(r + 12) = 0;
        wr(r + 24, u64(addr(&NATIVE_DESCRIPTOR)));
    }
    wr(r, malloc_class());
    wr(r + 16, f);
    wr(r + 32, ctx);
    return r;
}
public u64 native_context(u64 b) { return rd(b + 32); }

public extern "C" void quasar_Block_release(u64 b) {
    if (b == 0) return;
    u32 f = load_flags(b + 8);
    if ((f & IS_GLOBAL) != 0 || (f & NEEDS_FREE) == 0) return;
    if (!latching_decr(b + 8)) return;
    if ((f & HAS_COPY_DISPOSE) != 0) {
        u64 x = base.call1(rd(rd(b + 24) + 24), b);
    }
    // As objc_destructInstance: weak references cleared, associated
    // objects released.
    memory.clear(b);
    unsafe { free(ptr_from_addr::<c_void>(usize(b))); }
}

public extern "C" u64 quasar_objc_retainBlock(u64 b) { return quasar_Block_copy(b); }

public extern "C" u8 quasar_Block_isDeallocating(u64 b) { return (load_flags(b + 8) & DEALLOCATING) != 0 ? 1 : 0; }

// A retain that fails once the block is being deallocated.
public extern "C" u8 quasar_Block_tryRetain(u64 b) {
    while (true) {
        u32 old = load_flags(b + 8);
        if ((old & DEALLOCATING) != 0) return 0;
        if ((old & REFCOUNT_MASK) == REFCOUNT_MASK) return 1;
        unsafe {
            if (atomic_cas::<u32>(flags_ptr(b + 8), old, old + 2, acq_rel, acquire) == old) return 1;
        }
    }
    return 0;
}

public extern "C" u8 quasar_Block_has_signature(u64 b) { return (load_flags(b + 8) & HAS_SIGNATURE) != 0 ? 1 : 0; }

// The block's Objective-C type encoding, or NULL.
public extern "C" u64 quasar_Block_signature(u64 b) {
    u32 f = load_flags(b + 8);
    if ((f & HAS_SIGNATURE) == 0) return 0;
    u64 off = (f & HAS_COPY_DISPOSE) != 0 ? 32 : 16;
    return rd(rd(b + 24) + off);
}

public extern "C" u8 quasar_Block_use_stret(u64 b) {
    u32 f = load_flags(b + 8);
    return (f & (HAS_SIGNATURE | USE_STRET)) == (HAS_SIGNATURE | USE_STRET) ? 1 : 0;
}

// ---- __block variables ---------------------------------------------------------------------

// The heap copy of byref variable v (made on the first copy, and counted
// after that).
u64 byref_copy(u64 v) {
    u64 fwd = rd(v + 8);
    u32 ff = load_flags(fwd + 16);
    if ((ff & REFCOUNT_MASK) == 0) {
        // Still on the stack: move it to the heap. Two references: the
        // caller's and the stack frame's (released when its scope ends).
        u32 sf = load_flags(v + 16);
        u64 size = u64(load_flags(v + 20));
        u64 c = 0;
        unsafe { c = u64(addr(malloc(usize(size)))); }
        if (c == 0) return 0;
        wr(c, 0);
        unsafe {
            *flags_ptr(c + 16) = sf | NEEDS_FREE | 4;
            *flags_ptr(c + 20) = u32(size);
        }
        wr(c + 8, c);
        wr(v + 8, c);
        if ((sf & HAS_COPY_DISPOSE) != 0) {
            wr(c + 24, rd(v + 24));
            wr(c + 32, rd(v + 32));
            if ((sf & BYREF_LAYOUT_MASK) == BYREF_LAYOUT_EXTENDED) wr(c + 40, rd(v + 40));
            u64 x = base.call2(rd(v + 24), c, v);
        } else if (size > 24) {
            unsafe {
                c_void* m = memmove(ptr_from_addr::<c_void>(usize(c + 24)), ptr_from_addr::<c_void>(usize(v + 24)), usize(size - 24));
            }
        }
        return c;
    }
    if ((ff & NEEDS_FREE) != 0) latching_incr(fwd + 16);
    return fwd;
}

void byref_release(u64 v) {
    u64 b = rd(v + 8);
    u32 f = load_flags(b + 16);
    if ((f & NEEDS_FREE) == 0) return;
    if (!latching_decr(b + 16)) return;
    if ((f & HAS_COPY_DISPOSE) != 0) {
        u64 x = base.call1(rd(b + 32), b);
    }
    unsafe { free(ptr_from_addr::<c_void>(usize(b))); }
}

// What a block's copy helper calls for each captured object, block and
// __block variable (BYREF_CALLER: from a __block variable's own helper,
// where the variable's value is copied as is).
public extern "C" void quasar_Block_object_assign(u64 dst, u64 o, i32 kind) {
    u32 k = u32(kind) & (FIELD_IS_OBJECT | FIELD_IS_BLOCK | FIELD_IS_BYREF | FIELD_IS_WEAK | BYREF_CALLER);
    switch (k) {
        case 3: wr(dst, arc.quasar_objc_retain(o)); break;
        case 7: wr(dst, quasar_Block_copy(o)); break;
        case 8: wr(dst, byref_copy(o)); break;
        case 24: wr(dst, byref_copy(o)); break;
        case 131: wr(dst, o); break;
        case 135: wr(dst, o); break;
        case 147: wr(dst, o); break;
        case 151: wr(dst, o); break;
        default: break;
    }
}

// What a block's dispose helper calls for the same fields.
public extern "C" void quasar_Block_object_dispose(u64 o, i32 kind) {
    u32 k = u32(kind) & (FIELD_IS_OBJECT | FIELD_IS_BLOCK | FIELD_IS_BYREF | FIELD_IS_WEAK | BYREF_CALLER);
    switch (k) {
        case 3: arc.quasar_objc_release(o); break;
        case 7: quasar_Block_release(o); break;
        case 8: byref_release(o); break;
        case 24: byref_release(o); break;
        default: break;
    }
}

// ---- the classes ---------------------------------------------------------------------------

extern "C" u64 quasar_NSBlock_copy(u64 b, u64 cmd) { return quasar_Block_copy(b); }
extern "C" u64 quasar_NSBlock_copyWithZone(u64 b, u64 cmd, u64 zone) { return quasar_Block_copy(b); }
extern "C" void quasar_NSBlock_invoke(u64 b, u64 cmd) { u64 x = base.call1(rd(b + 16), b); }
extern "C" u64 quasar_NSBlock_self(u64 b, u64 cmd) { return b; }
extern "C" void quasar_NSBlock_nothing(u64 b, u64 cmd) {}
extern "C" u64 quasar_NSBlock_one(u64 b, u64 cmd) { return 1; }
extern "C" u64 quasar_NSBlock_forever(u64 b, u64 cmd) { return 0xffffffffffffffff; }
extern "C" u64 quasar_NSMallocBlock_retain(u64 b, u64 cmd) { return quasar_Block_copy(b); }
extern "C" void quasar_NSMallocBlock_release(u64 b, u64 cmd) { quasar_Block_release(b); }
extern "C" u64 quasar_NSMallocBlock_retainCount(u64 b, u64 cmd) { return u64((load_flags(b + 8) & REFCOUNT_MASK) >> 1); }
extern "C" u8 quasar_NSMallocBlock_tryRetain(u64 b, u64 cmd) { return quasar_Block_tryRetain(b); }
extern "C" u8 quasar_NSMallocBlock_isDeallocating(u64 b, u64 cmd) { return quasar_Block_isDeallocating(b); }
extern "C" u8 quasar_NSMallocBlock_allowsWeak(u64 b, u64 cmd) { return quasar_Block_isDeallocating(b) == 0 ? 1 : 0; }

// Class i (name at name_addr) as a subclass of superclass sup (meta
// smeta).
void subclass(u64 i, str<'static> name, u64 sup, u64 smeta) {
    u64 c = class_at(i);
    u64 m = meta_at(i);
    u64 n = classes.copy_cstr(name);
    wr(c, m);
    wr(c + 8, sup);
    wr(m, nsobject.metaclass());
    wr(m + 8, smeta);
    classes.State& ms = classes.attach(m, n, classes.META | classes.REALIZED);
    ms->instance_size = 40;
    ms->instance_start = 40;
    classes.State& cs = classes.attach(c, n, classes.REALIZED);
    cs->instance_size = 32;
    cs->instance_start = 8;
    bool fresh = classes.register_name(c, name);
}

// Adds an instance method to class i.
void method(u64 i, str name, str types, u64 imp) {
    if (classes.state(class_at(i)) is some(s)) nsobject.method(s, name, types, imp);
}

// Sets up the classes (at load time, before guest code runs).
public void init() {
    unsafe {
        if (READY) return;
        READY = true;
    }
    nsobject.init();
    classes.LOCK.lock();
    subclass(0, "NSBlock", nsobject.class_object(), nsobject.metaclass());
    method(0, "copy", "@16@0:8", base.fn_addr(quasar_NSBlock_copy));
    method(0, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSBlock_copyWithZone));
    method(0, "invoke", "v16@0:8", base.fn_addr(quasar_NSBlock_invoke));

    subclass(1, "__NSStackBlock__", class_at(0), meta_at(0));
    method(1, "retain", "@16@0:8", base.fn_addr(quasar_NSBlock_self));
    method(1, "release", "v16@0:8", base.fn_addr(quasar_NSBlock_nothing));
    method(1, "autorelease", "@16@0:8", base.fn_addr(quasar_NSBlock_self));
    method(1, "retainCount", "Q16@0:8", base.fn_addr(quasar_NSBlock_one));

    subclass(2, "__NSMallocBlock__", class_at(0), meta_at(0));
    method(2, "retain", "@16@0:8", base.fn_addr(quasar_NSMallocBlock_retain));
    method(2, "release", "v16@0:8", base.fn_addr(quasar_NSMallocBlock_release));
    method(2, "retainCount", "Q16@0:8", base.fn_addr(quasar_NSMallocBlock_retainCount));
    method(2, "_tryRetain", "c16@0:8", base.fn_addr(quasar_NSMallocBlock_tryRetain));
    method(2, "_isDeallocating", "c16@0:8", base.fn_addr(quasar_NSMallocBlock_isDeallocating));
    method(2, "allowsWeakReference", "c16@0:8", base.fn_addr(quasar_NSMallocBlock_allowsWeak));
    method(2, "retainWeakReference", "c16@0:8", base.fn_addr(quasar_NSMallocBlock_tryRetain));

    subclass(3, "__NSGlobalBlock__", class_at(0), meta_at(0));
    method(3, "retain", "@16@0:8", base.fn_addr(quasar_NSBlock_self));
    method(3, "release", "v16@0:8", base.fn_addr(quasar_NSBlock_nothing));
    method(3, "autorelease", "@16@0:8", base.fn_addr(quasar_NSBlock_self));
    method(3, "retainCount", "Q16@0:8", base.fn_addr(quasar_NSBlock_forever));
    classes.LOCK.unlock();
}

// ---- libSystem's names ---------------------------------------------------------------------

public constexpr u32 COUNT = 12;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "__Block_copy";
        case 1: return "__Block_release";
        case 2: return "__Block_object_assign";
        case 3: return "__Block_object_dispose";
        case 4: return "__Block_signature";
        case 5: return "__Block_has_signature";
        case 6: return "__Block_use_stret";
        case 7: return "__Block_isDeallocating";
        case 8: return "__Block_tryRetain";
        case 9: return "__NSConcreteStackBlock";
        case 10: return "__NSConcreteMallocBlock";
        case 11: return "__NSConcreteGlobalBlock";
        default: return "";
    }
}

u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_Block_copy);
        case 1: return base.fn_addr(quasar_Block_release);
        case 2: return base.fn_addr(quasar_Block_object_assign);
        case 3: return base.fn_addr(quasar_Block_object_dispose);
        case 4: return base.fn_addr(quasar_Block_signature);
        case 5: return base.fn_addr(quasar_Block_has_signature);
        case 6: return base.fn_addr(quasar_Block_use_stret);
        case 7: return base.fn_addr(quasar_Block_isDeallocating);
        case 8: return base.fn_addr(quasar_Block_tryRetain);
        case 9: return stack_class();
        case 10: return malloc_class();
        case 11: return global_class();
        default: return 0;
    }
}

// The address of a libSystem block symbol (the classes set up first).
public optional<u64> resolve(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (text.equals(n, name(i))) {
            init();
            return some(address(i));
        }
    }
    return none;
}
