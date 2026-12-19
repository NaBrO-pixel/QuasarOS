// Unit tests of the Objective-C runtime's tables and C functions
// (emulator.objc.classes, emulator.objc.api, emulator.objc.dispatch), of
// its memory management's side tables (emulator.objc.memory) and of the
// block runtime's counting (emulator.objc.blocks) in
// host memory: classes made with objc_allocateClassPair, protocols built
// here, implementations that are plain numbers (never called). Messages
// to guest code are covered by tests/objc/runtime.sh. The unwinder's
// decoders (emulator.objc.unwind) are checked on tables built here.
@mode(controlled) module test_objcrt;
import emulator.core.text;
import emulator.objc.api;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.memory;
import emulator.objc.unwind;
import emulator.libraries.cf.base;
import emulator.tests.support.check;

u64 c(str s) { return classes.copy_cstr(s); }
u64 sel(str s) { return api.quasar_sel_registerName(c(s)); }
// The selector "mx" followed by two letters from i.
u64 nth(u32 i) {
    u64 n = classes.alloc(8);
    unsafe {
        u8* p = ptr_from_addr::<u8>(usize(n));
        *p = 'm';
        *(p + 1) = 'x';
        *(p + 2) = u8(u32(97) + i % 26);
        *(p + 3) = u8(u32(97) + i / 26);
    }
    return api.quasar_sel_registerName(n);
}

u64 lookup(u64 k, u64 s) {
    classes.LOCK.lock();
    u64 i = classes.lookup(k, s, true);
    classes.LOCK.unlock();
    return i;
}

void test_selectors() {
    u64 a = sel("frob:");
    u64 b = api.quasar_sel_registerName(c("frob:"));
    check.that(a != 0 && a == b, "selectors: one per name");
    check.that(a != sel("frob"), "selectors: names differ");
    check.that(text.equals(classes.cstr(api.quasar_sel_getName(a)), "frob:"), "selectors: name");
    check.that(api.quasar_sel_registerName(0) == 0, "selectors: NULL name");
    check.that(text.equals(classes.cstr(api.quasar_sel_getName(0)), "<null selector>"), "selectors: NULL selector's name");
    check.that(api.quasar_sel_isEqual(a, b) == 1 && api.quasar_sel_isEqual(a, sel("x")) == 0, "selectors: sel_isEqual");
}

void test_classes() {
    u64 root = api.quasar_objc_allocateClassPair(0, c("URoot"), 0);
    check.that(root != 0, "class pair: root made");
    u64 meta = classes.isa(root);
    check.that(classes.isa(meta) == meta && classes.superclass(meta) == root, "class pair: the root metaclass");
    check.that(api.quasar_objc_getClass(c("URoot")) == 0, "class pair: not found before registering");
    api.quasar_objc_registerClassPair(root);
    check.that(api.quasar_objc_getClass(c("URoot")) == root, "class pair: found after registering");
    check.that(api.quasar_objc_allocateClassPair(0, c("URoot"), 0) == 0, "class pair: name taken");
    check.that(api.quasar_class_getInstanceSize(root) == 8, "class pair: a root's instances hold isa");

    u64 sub = api.quasar_objc_allocateClassPair(root, c("USub"), 0);
    check.that(api.quasar_class_addIvar(sub, c("flag"), 1, 0, c("c")) == 1, "ivars: char");
    check.that(api.quasar_class_addIvar(sub, c("count"), 8, 3, c("q")) == 1, "ivars: long, aligned");
    check.that(api.quasar_class_addIvar(sub, c("count"), 8, 3, c("q")) == 0, "ivars: a second ivar of the same name");
    check.that(api.quasar_class_addIvar(sub, c("big"), 8, 16, c("q")) == 0, "ivars: alignment 2^16");
    check.that(api.quasar_class_addIvar(classes.isa(sub), c("m"), 8, 3, c("q")) == 0, "ivars: not on a metaclass");
    api.quasar_objc_registerClassPair(sub);
    check.that(api.quasar_class_addIvar(sub, c("late"), 4, 2, c("i")) == 0, "ivars: not after registering");
    check.that(api.quasar_class_getInstanceSize(sub) == 24, "ivars: instance size");
    check.that(api.quasar_ivar_getOffset(api.quasar_class_getInstanceVariable(sub, c("flag"))) == 8, "ivars: char at 8");
    check.that(api.quasar_ivar_getOffset(api.quasar_class_getInstanceVariable(sub, c("count"))) == 16, "ivars: long at 16");
    check.that(api.quasar_class_getInstanceVariable(sub, c("none")) == 0, "ivars: unknown name");
    check.that(classes.isa(classes.isa(sub)) == meta, "class pair: a subclass's metaclass has the root metaclass as isa");
    check.that(classes.superclass(classes.isa(sub)) == meta, "class pair: metaclass superclass");
    check.that(api.quasar_class_getSuperclass(sub) == root, "class_getSuperclass");
    check.that(api.quasar_class_isMetaClass(sub) == 0 && api.quasar_class_isMetaClass(classes.isa(sub)) == 1, "class_isMetaClass");
    check.that(text.equals(classes.cstr(api.quasar_class_getName(sub)), "USub"), "class_getName");
    check.that(text.equals(classes.cstr(api.quasar_class_getName(0)), "nil"), "class_getName(Nil)");

    // Methods: inherited, overridden, the cache flushed on every change.
    u64 s = sel("work");
    check.that(api.quasar_class_addMethod(root, s, 0x1000, c("v@:")) == 1, "methods: added");
    check.that(api.quasar_class_addMethod(root, s, 0x2000, c("v@:")) == 0, "methods: already there");
    check.that(lookup(sub, s) == 0x1000, "methods: inherited");
    check.that(api.quasar_class_addMethod(sub, s, 0x3000, c("v@:")) == 1, "methods: override added");
    check.that(lookup(sub, s) == 0x3000, "methods: the cache was flushed for the override");
    check.that(lookup(root, s) == 0x1000, "methods: the superclass keeps its own");
    u64 old = api.quasar_class_replaceMethod(root, s, 0x4000, c("i@:"));
    check.that(old == 0x1000 && lookup(root, s) == 0x4000, "methods: replaced");
    u64 m = api.quasar_class_getInstanceMethod(root, s);
    check.that(text.equals(classes.cstr(api.quasar_method_getTypeEncoding(m)), "v@:"), "methods: replacing keeps the types");
    u64 a = api.quasar_class_getInstanceMethod(sub, s);
    api.quasar_method_exchangeImplementations(a, m);
    check.that(lookup(sub, s) == 0x4000 && lookup(root, s) == 0x3000, "methods: exchanged, caches flushed");
    check.that(api.quasar_method_setImplementation(a, 0x5000) == 0x4000 && lookup(sub, s) == 0x5000, "methods: set");
    check.that(api.quasar_class_respondsToSelector(sub, sel("absent")) == 0, "methods: absent selector");
    check.that(api.quasar_class_getMethodImplementation(sub, sel("absent")) == dispatch.msgForward(), "methods: absent gives _objc_msgForward");
    check.that(api.quasar_class_getInstanceMethod(0, s) == 0 && api.quasar_class_addMethod(0, s, 1, 0) == 0, "methods: Nil class");

    // The cache: filled on request, emptied by any method change, grown
    // past its first 8 buckets.
    u64 cached = classes.cache_count(sub);
    check.that(lookup(sub, s) == 0x5000 && classes.cache_count(sub) == cached, "cache: a second lookup adds nothing");
    u64 unfilled = sel("unfilled");
    classes.LOCK.lock();
    u64 x = classes.lookup(sub, unfilled, false);
    classes.LOCK.unlock();
    check.that(x == 0 && classes.cache_count(sub) == cached, "cache: not filled without fill");
    for (u32 i = 0; i < 40; i++) {
        u64 si = nth(i);
        if (i == 0) api.quasar_class_addMethod(root, si, 0x7000, c("v@:"));
    }
    check.that(classes.cache_count(sub) == 0, "cache: emptied by class_addMethod");
    u32 good = 0;
    for (u32 i = 0; i < 40; i++) {
        u64 si = nth(i);
        api.quasar_class_addMethod(sub, si, 0x8000 + u64(i), c("v@:"));
    }
    for (u32 i = 0; i < 40; i++) {
        if (lookup(sub, nth(i)) == 0x8000 + u64(i)) good++;
    }
    check.that(good == 40, "cache: 40 selectors through growth");
    check.that(classes.cache_count(sub) == 40, "cache: 40 entries after growth");
    good = 0;
    for (u32 i = 0; i < 40; i++) {
        u64 si = nth(i);
        if (classes.cache_find(classes.rd(classes.rd(sub + 16)), si) == 0x8000 + u64(i)) good++;
    }
    check.that(good == 40, "cache: every entry found in the published table");

    // A message: +initialize (none here) is done once, then the method.
    u64 o = api.quasar_class_createInstance(sub, 0);
    check.that(o != 0 && classes.isa(o) == sub, "instances: made with their class");
    check.that(dispatch.implementation(o, classes.isa(o), s) == 0x5000, "dispatch: instance method");
    check.that(dispatch.implementation(o, root, s) == 0x3000, "dispatch: from the superclass (super)");
    check.that(api.quasar_object_getClass(o) == sub && api.quasar_object_getClass(0) == 0, "object_getClass");
    api.quasar_object_dispose(o);

    // A block of zeros is not a class.
    u64 fake = classes.alloc(64);
    check.that(!classes.is_class(fake) && api.quasar_class_getInstanceSize(fake) == 0, "not a class: zeros");
    check.that(api.quasar_objc_allocateClassPair(fake, c("Bad"), 0) == 0, "not a class: as a superclass");
}

// protocol_t with name and a protocol list holding the given protocols.
u64 protocol(str name) {
    u64 p = classes.alloc(96);
    classes.wr(p + 8, c(name));
    return p;
}
void includes(u64 p, u64 q) {
    u64 l = classes.alloc(24);
    classes.wr(l, 1);
    classes.wr(l + 8, q);
    classes.wr(p + 16, l);
}

void test_protocols() {
    u64 p1 = protocol("UP1");
    u64 p2 = protocol("UP2");
    u64 p3 = protocol("UP3");
    includes(p1, p2);
    includes(p2, p1);   // a cycle: the search must stop
    classes.LOCK.lock();
    classes.register_protocol(p1);
    classes.register_protocol(p2);
    classes.LOCK.unlock();
    check.that(api.quasar_objc_getProtocol(c("UP1")) == p1 && api.quasar_objc_getProtocol(c("UP3")) == 0, "protocols: by name");
    check.that(api.quasar_protocol_conformsToProtocol(p1, p2) == 1, "protocols: included");
    check.that(api.quasar_protocol_conformsToProtocol(p1, p3) == 0, "protocols: not included, through a cycle");
    check.that(api.quasar_protocol_isEqual(p1, protocol("UP1")) == 1, "protocols: equal by name");
    u64 k = api.quasar_objc_allocateClassPair(0, c("UAdopter"), 0);
    api.quasar_objc_registerClassPair(k);
    check.that(api.quasar_class_addProtocol(k, p1) == 1 && api.quasar_class_addProtocol(k, p1) == 0, "protocols: adopted once");
    check.that(api.quasar_class_conformsToProtocol(k, p2) == 1, "protocols: conforms through inclusion");
    check.that(api.quasar_class_conformsToProtocol(k, p3) == 0, "protocols: does not conform");
}

// The side tables alone: no release is sent from here (memory's release
// function is not set), so the values are plain numbers.
void test_memory() {
    memory.init();
    u64 before = memory.live();
    u64 o = memory.instance(0x1000, 16);
    check.that(o != 0 && classes.rd(o) == 0x1000 && memory.live() == before + 1, "memory: instance");
    check.that(memory.retain_count(o) == 1 && memory.flags(o) == 0, "memory: new object has one retain");
    memory.retain(o);
    memory.retain(o);
    check.that(memory.retain_count(o) == 3, "memory: retained twice");
    check.that(!memory.release(o) && !memory.release(o) && memory.retain_count(o) == 1, "memory: released twice");
    check.that(memory.release(o), "memory: last release deallocates");
    check.that(memory.deallocating(o) && !memory.try_retain(o), "memory: no retain while deallocating");
    check.that(!memory.release(o), "memory: deallocates once");

    u64 w = memory.instance(0x1000, 8);
    u64 slot = classes.alloc(8);
    u64 slot2 = classes.alloc(8);
    check.that(memory.store_weak(slot, w) == w && memory.init_weak(slot2, w) == w, "weak: stored");
    check.that((memory.flags(w) & memory.WEAKLY) != 0, "weak: object marked");
    check.that(memory.load_weak_retained(slot, true) == w && memory.retain_count(w) == 2, "weak: load retains");
    check.that(!memory.release(w), "weak: release the loaded retain");
    check.that(memory.store_weak(slot, o) == 0 && classes.rd(slot) == 0, "weak: deallocating object stores nil");
    check.that(memory.store_weak(slot, w) == w, "weak: stored again");
    memory.clear(w);
    check.that(classes.rd(slot) == 0 && classes.rd(slot2) == 0, "weak: cleared with the object");
    check.that(memory.load_weak_retained(slot, true) == 0, "weak: loads nil after");

    u64 a = memory.instance(0x1000, 8);
    u64 k1 = 0x5000;
    u64 k2 = 0x5008;
    u64 pol = 0;
    check.that(memory.set_association(a, k1, 0x7000, memory.RETAIN_NONATOMIC, &mut pol) == 0, "associations: first set");
    check.that(memory.set_association(a, k2, 0x7100, memory.COPY, &mut pol) == 0, "associations: second key");
    check.that((memory.flags(a) & memory.ASSOCIATED) != 0, "associations: object marked");
    check.that(memory.get_association(a, k1, &mut pol) == 0x7000 && pol == memory.RETAIN_NONATOMIC, "associations: get");
    check.that(memory.set_association(a, k1, 0x7200, memory.ASSIGN, &mut pol) == 0x7000 && pol == memory.RETAIN_NONATOMIC,
               "associations: replaced, old value and policy returned");
    check.that(memory.set_association(a, k1, 0, memory.ASSIGN, &mut pol) == 0x7200, "associations: removed");
    check.that(memory.get_association(a, k1, &mut pol) == 0 && memory.get_association(a, k2, &mut pol) == 0x7100,
               "associations: other key kept");
    check.that(memory.get_association(a, 0x5010, &mut pol) == 0 && pol == 0, "associations: unknown key");
    memory.clear(a);
    check.that(memory.get_association(a, k2, &mut pol) == 0, "associations: removed with the object");

    u64 d = memory.pool_depth();
    u64 t1 = memory.pool_push();
    memory.autorelease(0x9000);
    u64 t2 = memory.pool_push();
    memory.autorelease(0x9008);
    memory.autorelease(0x9010);
    check.that(memory.pool_depth() == d + 5 && memory.has_pool(), "pools: pushed and filled");
    memory.pool_pop(t2);
    check.that(memory.pool_depth() == d + 2, "pools: inner popped");
    memory.pool_pop(t2);
    check.that(memory.pool_depth() == d + 2, "pools: popping a popped pool does nothing");
    memory.pool_pop(t1);
    check.that(memory.pool_depth() == d, "pools: outer popped");

    check.that(memory.sync_exit(a) == -1, "sync: exit without enter");
    check.that(memory.sync_enter(a) == 0 && memory.sync_enter(a) == 0, "sync: entered twice (recursive)");
    check.that(memory.sync_exit(a) == 0 && memory.sync_exit(a) == 0, "sync: exited twice");
    check.that(memory.sync_exit(a) == -1, "sync: one exit too many");
    check.that(memory.sync_enter(0) == 0 && memory.sync_exit(0) == 0, "sync: nil");

    memory.clear(o);
    memory.free_object(o);
    memory.free_object(w);
    memory.free_object(a);
    check.that(memory.live() == before, "memory: freed");
}

u32 flags_of(u64 a) { unsafe { return *ptr_from_addr::<u32>(usize(a)); } }
void set_flags(u64 a, u32 v) { unsafe { *ptr_from_addr::<u32>(usize(a)) = v; } }

// Block literals and __block variables built here, without copy or
// dispose helpers (those are guest code).
void test_blocks() {
    u64 desc = classes.alloc(16);
    classes.wr(desc + 8, 48);                  // size
    u64 lit = classes.alloc(48);
    classes.wr(lit, blocks.stack_class());
    classes.wr(lit + 16, 0x1234);              // invoke
    classes.wr(lit + 24, desc);
    classes.wr(lit + 32, 0xabcd);              // a captured scalar
    u64 h = blocks.quasar_Block_copy(lit);
    check.that(h != 0 && h != lit && classes.rd(h) == blocks.malloc_class(), "blocks: copied to the heap");
    check.that((flags_of(h + 8) & blocks.NEEDS_FREE) != 0 && (flags_of(h + 8) & blocks.REFCOUNT_MASK) == 2,
               "blocks: one reference");
    check.that(classes.rd(h + 16) == 0x1234 && classes.rd(h + 32) == 0xabcd, "blocks: contents copied");
    check.that(blocks.quasar_Block_copy(h) == h && (flags_of(h + 8) & blocks.REFCOUNT_MASK) == 4, "blocks: copy of a heap block counts");
    blocks.quasar_Block_release(h);
    check.that((flags_of(h + 8) & blocks.REFCOUNT_MASK) == 2 && blocks.quasar_Block_isDeallocating(h) == 0, "blocks: released once");
    check.that(blocks.quasar_Block_tryRetain(h) == 1, "blocks: tryRetain while alive");
    blocks.quasar_Block_release(h);
    blocks.quasar_Block_release(h);            // the last: freed
    check.that(blocks.quasar_Block_copy(0) == 0, "blocks: copy of NULL");
    blocks.quasar_Block_release(0);

    u64 glob = classes.alloc(48);
    classes.wr(glob, blocks.global_class());
    set_flags(glob + 8, blocks.IS_GLOBAL);
    classes.wr(glob + 24, desc);
    check.that(blocks.quasar_Block_copy(glob) == glob && flags_of(glob + 8) == blocks.IS_GLOBAL, "blocks: global block not copied");
    blocks.quasar_Block_release(glob);
    check.that(flags_of(glob + 8) == blocks.IS_GLOBAL, "blocks: global block not released");

    // A latched count stays.
    u64 desc2 = classes.alloc(16);
    classes.wr(desc2 + 8, 32);
    u64 lit2 = classes.alloc(32);
    classes.wr(lit2 + 24, desc2);
    u64 h2 = blocks.quasar_Block_copy(lit2);
    set_flags(h2 + 8, blocks.NEEDS_FREE | blocks.REFCOUNT_MASK);
    blocks.quasar_Block_release(h2);
    u64 again = blocks.quasar_Block_copy(h2);
    check.that((flags_of(h2 + 8) & blocks.REFCOUNT_MASK) == blocks.REFCOUNT_MASK, "blocks: latched count stays");

    // A __block int on the "stack": {isa, forwarding, flags, size, value}.
    u64 v = classes.alloc(32);
    classes.wr(v + 8, v);
    set_flags(v + 20, 28);
    set_flags(v + 24, 41);
    u64 slot = classes.alloc(8);
    blocks.quasar_Block_object_assign(slot, v, i32(blocks.FIELD_IS_BYREF));
    u64 c = classes.rd(slot);
    check.that(c != 0 && c != v && classes.rd(v + 8) == c && classes.rd(c + 8) == c, "byref: moved, forwarding set");
    check.that(flags_of(c + 24) == 41 && (flags_of(c + 16) & blocks.REFCOUNT_MASK) == 4, "byref: value copied, two references");
    u64 slot2 = classes.alloc(8);
    blocks.quasar_Block_object_assign(slot2, v, i32(blocks.FIELD_IS_BYREF));
    check.that(classes.rd(slot2) == c && (flags_of(c + 16) & blocks.REFCOUNT_MASK) == 6, "byref: second block shares it");
    blocks.quasar_Block_object_dispose(v, i32(blocks.FIELD_IS_BYREF));
    blocks.quasar_Block_object_dispose(c, i32(blocks.FIELD_IS_BYREF));
    check.that((flags_of(c + 16) & blocks.REFCOUNT_MASK) == 2, "byref: released twice");
    blocks.quasar_Block_object_dispose(c, i32(blocks.FIELD_IS_BYREF));   // freed

    u64 caller = classes.alloc(8);
    blocks.quasar_Block_object_assign(caller, 0x4440, i32(blocks.BYREF_CALLER | blocks.FIELD_IS_OBJECT));
    check.that(classes.rd(caller) == 0x4440, "byref caller: object copied as is");
}


// Bytes b at a fresh block.
u64 bytes_of(slice<const u8> b) {
    u64 p = classes.alloc(b.len + 8);
    for (usize i = 0; i < b.len; i++) base.store8(p + u64(i), b[i]);
    return p;
}

void test_unwind() {
    // LEB128 (the DWARF 5 examples) and pointer encodings.
    u8[3] u2 = {0xe5, 0x8e, 0x26};
    check.that(unwind.test_uleb(bytes_of(&u2)) == 624485, "uleb128: 624485");
    u8[1] s1 = {0x7f};
    u8[2] s2 = {0x80, 0x7f};
    check.that(unwind.test_sleb(bytes_of(&s1)) == 0xffffffffffffffff, "sleb128: -1");
    check.that(unwind.test_sleb(bytes_of(&s2)) == 0xffffffffffffff80, "sleb128: -128");
    u8[4] w = {0xf0, 0xff, 0xff, 0xff};
    u64 pw = bytes_of(&w);
    check.that(unwind.test_read_enc(pw, 0x1b, 0) == pw - 16, "pcrel sdata4: -16 from the field");
    check.that(unwind.test_read_enc(pw, 0x3b, 0x1000) == 0x1000 - 16, "datarel sdata4");
    check.that(unwind.test_read_enc(pw, 0x03, 0) == 0xfffffff0, "udata4");
    u8[4] z = {0, 0, 0, 0};
    check.that(unwind.test_read_enc(bytes_of(&z), 0x9b, 0) == 0, "a zero stays null (indirect pcrel)");

    u64 stack = classes.alloc(256);
    u64 regs = classes.alloc(17 * 8);
    // An RBP frame saving rbx and r12 at rbp-16 and rbp-8.
    u64 rbp = stack + 128;
    base.store64(rbp - 16, 0x1111);
    base.store64(rbp - 8, 0x2222);
    base.store64(rbp, 0x5678);
    base.store64(rbp + 8, 0x1234);
    base.store64(regs + 6 * 8, rbp);
    u64 enc = 0x01000000 | (2 << 16) | 1 | (2 << 3);
    check.that(unwind.test_step_compact(regs, enc, 0), "compact RBP frame: steps");
    check.that(base.load64(regs + 16 * 8) == 0x1234 && base.load64(regs + 7 * 8) == rbp + 16 &&
               base.load64(regs + 6 * 8) == 0x5678, "compact RBP frame: return address, rsp, rbp");
    check.that(base.load64(regs + 3 * 8) == 0x1111 && base.load64(regs + 12 * 8) == 0x2222, "compact RBP frame: rbx, r12");
    // A frameless function of 32 bytes saving rbx and rbp (permutation 4).
    u64 rsp = stack + 16;
    base.store64(rsp + 8, 0x3333);
    base.store64(rsp + 16, 0x4444);
    base.store64(rsp + 24, 0x9abc);
    base.store64(regs + 7 * 8, rsp);
    enc = 0x02000000 | (4 << 16) | (2 << 10) | 4;
    check.that(unwind.test_step_compact(regs, enc, 0), "compact frameless: steps");
    check.that(base.load64(regs + 3 * 8) == 0x3333 && base.load64(regs + 6 * 8) == 0x4444, "compact frameless: rbx, rbp");
    check.that(base.load64(regs + 16 * 8) == 0x9abc && base.load64(regs + 7 * 8) == rsp + 32, "compact frameless: return address, rsp");
    check.that(!unwind.test_step_compact(regs, 0, 0), "compact: encoding 0 does not step");

    // A CIE (zR, absolute pointers; CFA rsp+8, return address at CFA-8)
    // and an FDE: push rbp at +1, mov rsp,rbp at +4.
    u8[24] cie = {20, 0, 0, 0, 0, 0, 0, 0, 1, 'z', 'R', 0, 1, 0x78, 16, 1, 0, 0x0c, 7, 8, 0x90, 1, 0, 0};
    u64 pc = 0x400000;
    u64 mem = classes.alloc(128);
    for (usize i = 0; i < 24; i++) base.store8(mem + u64(i), cie[i]);
    u64 fde = mem + 24;
    base.store32(fde, 30);
    base.store32(fde + 4, u32(fde + 4 - mem));
    base.store64(fde + 8, pc);
    base.store64(fde + 16, 64);
    u8[8] ins = {0, 0x41, 0x0e, 16, 0x86, 2, 0x43, 0x0d};
    for (u64 i = 0; i < 8; i++) base.store8(fde + 24 + i, ins[usize(i)]);
    base.store8(fde + 32, 6);
    base.store8(fde + 33, 0);
    u64 f = stack + 160;
    base.store64(f, 0x5678);
    base.store64(f + 8, 0x1234);
    base.store64(regs + 6 * 8, f);
    check.that(unwind.test_step_dwarf(regs, fde, pc + 5), "DWARF: steps after the prologue");
    check.that(base.load64(regs + 16 * 8) == 0x1234 && base.load64(regs + 7 * 8) == f + 16 &&
               base.load64(regs + 6 * 8) == 0x5678, "DWARF: CFA rbp+16, return address and rbp from it");
    base.store64(regs + 7 * 8, f);
    base.store64(regs + 6 * 8, 0x7777);
    check.that(unwind.test_step_dwarf(regs, fde, pc + 2), "DWARF: steps inside the prologue");
    check.that(base.load64(regs + 16 * 8) == 0x1234 && base.load64(regs + 7 * 8) == f + 16 &&
               base.load64(regs + 6 * 8) == 0x5678, "DWARF: CFA rsp+16 after push rbp");

    // Quasar's own code has unwind tables (NovaC -funwind-tables).
    u64 here = base.fn_addr(unwind.test_host_start);
    check.that(unwind.test_host_start(here + 1) == here, "host .eh_frame describes Quasar's functions");
}

void test_returned() {
    memory.init();
    u64 t = memory.pool_push();
    memory.autorelease(0x8800);
    memory.mark_returned(0x8800);
    check.that(memory.take_returned(0x8800) && memory.pool_depth() == 1, "handover: taken from the pool");
    check.that(!memory.take_returned(0x8800), "handover: once");
    memory.autorelease(0x8810);
    memory.mark_returned(0x8810);
    memory.autorelease(0x8820);
    check.that(!memory.take_returned(0x8810) && memory.pool_depth() == 3, "handover: not when something was autoreleased after");
    memory.mark_returned(0x8830);
    check.that(!memory.take_returned(0x8820), "handover: not for another object");
    memory.pool_pop(t);
}

int main(void) {
    test_selectors();
    test_classes();
    test_protocols();
    test_memory();
    test_blocks();
    test_returned();
    test_unwind();
    return check.finish("test_objcrt");
}
