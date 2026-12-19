// Unit tests of the Objective-C runtime's tables and C functions
// (emulator.objc.classes, emulator.objc.api, emulator.objc.dispatch) in
// host memory: classes made with objc_allocateClassPair, protocols built
// here, implementations that are plain numbers (never called). Messages
// to guest code are covered by tests/objc/runtime.sh.
@mode(controlled) module test_objcrt;
import emulator.core.text;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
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

int main(void) {
    test_selectors();
    test_classes();
    test_protocols();
    return check.finish("test_objcrt");
}
