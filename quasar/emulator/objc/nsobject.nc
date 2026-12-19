// emulator.objc.nsobject: the root class NSObject and the NSObject protocol
// (docs/OBJC_RUNTIME.md §7, milestone O3), as libobjc exports them
// (_OBJC_CLASS_$_NSObject, _OBJC_METACLASS_$_NSObject).
//
// The class and its metaclass are class_t objects in Quasar's own memory,
// made with the runtime's tables the first time libobjc's symbols are
// looked up (at load time, before guest code runs). Their methods are
// NovaC functions with the C calling convention of an IMP (self, _cmd,
// arguments). They follow Apple's documentation of NSObject:
//
//   class:    alloc, allocWithZone:, new, class, superclass, self,
//             initialize, load, instancesRespondToSelector:,
//             isSubclassOfClass:, conformsToProtocol:,
//             instanceMethodForSelector:, retain, release, autorelease,
//             retainCount (a class is never freed)
//   instance: init, dealloc, retain, release, autorelease, retainCount,
//             class, superclass, self, isProxy, zone, isKindOfClass:,
//             isMemberOfClass:, respondsToSelector:, conformsToProtocol:,
//             isEqual:, hash, performSelector: (with 0, 1 and 2 objects),
//             copy, mutableCopy, methodForSelector:,
//             forwardingTargetForSelector:, doesNotRecognizeSelector:,
//             allowsWeakReference, retainWeakReference
//
// description and debugDescription need NSString (milestone O5).
@mode(controlled) module emulator.objc.nsobject;
import emulator.libraries.cf.base;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.memory;

static u64[5] CLASS = {};
static u64[5] META = {};
static u64[12] PROTOCOL = {};
static u8[9] NAME = {'N', 'S', 'O', 'b', 'j', 'e', 'c', 't', 0};
// Protocol, the class of protocol objects (a subclass of NSObject whose
// instances live as long as their image: retain and release do nothing).
static u64[5] PCLASS = {};
static u64[5] PMETA = {};
static u8[9] PNAME = {'P', 'r', 'o', 't', 'o', 'c', 'o', 'l', 0};
static bool READY = false;

public u64 class_object() { unsafe { return u64(addr(&CLASS)); } }
public u64 metaclass() { unsafe { return u64(addr(&META)); } }
public u64 protocol() { unsafe { return u64(addr(&PROTOCOL)); } }
public u64 protocol_class() { unsafe { return u64(addr(&PCLASS)); } }

// Selectors used below, interned at set-up.
public struct Sels {
    public u64 alloc;
    public u64 alloc_with_zone;
    public u64 init;
    public u64 dealloc;
    public u64 retain;
    public u64 release;
    public u64 autorelease;
    public u64 copy;
    public u64 copy_with_zone;
    public u64 mutable_copy;
    public u64 mutable_copy_with_zone;
    public u64 cxx_destruct;
    public u64 cxx_construct;
    public u64 is_kind;
    public u64 responds;
    public u64 class_;
    public u64 retain_weak;
    public u64 allows_weak;
}
static Sels SEL = Sels{.alloc = 0, .alloc_with_zone = 0, .init = 0, .dealloc = 0, .retain = 0, .release = 0,
                       .autorelease = 0, .copy = 0, .copy_with_zone = 0, .mutable_copy = 0,
                       .mutable_copy_with_zone = 0, .cxx_destruct = 0, .cxx_construct = 0, .is_kind = 0,
                       .responds = 0, .class_ = 0, .retain_weak = 0, .allows_weak = 0};
public Sels sels() { unsafe { return SEL; } }

// NSObject's own retain, release and autorelease, for the ARC entry
// points' fast path (a class that does not override them).
public u64 retain_imp() { return base.fn_addr(quasar_NSObject_retain); }
public u64 release_imp() { return base.fn_addr(quasar_NSObject_release); }
public u64 autorelease_imp() { return base.fn_addr(quasar_NSObject_autorelease); }
public u64 alloc_with_zone_imp() { return base.fn_addr(quasar_NSObject_allocWithZone); }

public void method(classes.State& s, str name, str types, u64 imp) {
    classes.put_method(s, classes.sel_intern_str(name), classes.copy_cstr(types), imp, false);
}

// Makes NSObject (once; at load time, single-threaded).
public void init() {
    unsafe {
        if (READY) return;
        READY = true;
    }
    memory.init();
    u64 c = class_object();
    u64 m = metaclass();
    u64 name = 0;
    unsafe { name = u64(addr(&NAME)); }
    classes.LOCK.lock();
    unsafe {
        SEL.alloc = classes.sel_intern_str("alloc");
        SEL.alloc_with_zone = classes.sel_intern_str("allocWithZone:");
        SEL.init = classes.sel_intern_str("init");
        SEL.dealloc = classes.sel_intern_str("dealloc");
        SEL.retain = classes.sel_intern_str("retain");
        SEL.release = classes.sel_intern_str("release");
        SEL.autorelease = classes.sel_intern_str("autorelease");
        SEL.copy = classes.sel_intern_str("copy");
        SEL.copy_with_zone = classes.sel_intern_str("copyWithZone:");
        SEL.mutable_copy = classes.sel_intern_str("mutableCopy");
        SEL.mutable_copy_with_zone = classes.sel_intern_str("mutableCopyWithZone:");
        SEL.cxx_destruct = classes.sel_intern_str(".cxx_destruct");
        SEL.cxx_construct = classes.sel_intern_str(".cxx_construct");
        SEL.is_kind = classes.sel_intern_str("isKindOfClass:");
        SEL.responds = classes.sel_intern_str("respondsToSelector:");
        SEL.class_ = classes.sel_intern_str("class");
        SEL.retain_weak = classes.sel_intern_str("retainWeakReference");
        SEL.allows_weak = classes.sel_intern_str("allowsWeakReference");
    }
    // The root class and metaclass, as the compiler lays out a root class.
    classes.wr(c, m);
    classes.wr(c + 8, 0);
    classes.wr(m, m);
    classes.wr(m + 8, c);
    classes.State& ms = classes.attach(m, name, classes.META | classes.ROOT | classes.REALIZED);
    ms->instance_size = 40;
    ms->instance_start = 40;
    classes.State& cs = classes.attach(c, name, classes.ROOT | classes.REALIZED);
    cs->instance_size = 8;
    cs->instance_start = 8;
    classes.register_name(c, "NSObject");

    // Protocol: isa and superclass as the compiler lays out a subclass of
    // the root class.
    u64 pc = protocol_class();
    u64 pm = 0;
    u64 pname = 0;
    unsafe {
        pm = u64(addr(&PMETA));
        pname = u64(addr(&PNAME));
    }
    classes.wr(pc, pm);
    classes.wr(pc + 8, c);
    classes.wr(pm, m);
    classes.wr(pm + 8, m);
    classes.State& pms = classes.attach(pm, pname, classes.META | classes.REALIZED);
    pms->instance_size = 40;
    pms->instance_start = 40;
    classes.State& pcs = classes.attach(pc, pname, classes.REALIZED);
    pcs->instance_size = 96;
    pcs->instance_start = 8;
    classes.register_name(pc, "Protocol");
    classes.set_protocol_class(pc);
    method(pcs, "retain", "@16@0:8", base.fn_addr(quasar_NSObject_self));
    method(pcs, "release", "v16@0:8", base.fn_addr(quasar_NSObject_nothing));
    method(pcs, "autorelease", "@16@0:8", base.fn_addr(quasar_NSObject_self));
    method(pcs, "retainCount", "Q16@0:8", base.fn_addr(quasar_NSObject_class_retainCount));

    // The NSObject protocol: name only (its methods are NSObject's).
    u64 p = protocol();
    classes.wr(p + 8, name);
    unsafe { *ptr_from_addr::<u32>(usize(p + 64)) = 96; }
    classes.register_protocol(p);
    classes.add_protocol(cs, p);

    method(ms, "alloc", "@16@0:8", base.fn_addr(quasar_NSObject_alloc));
    method(ms, "allocWithZone:", "@24@0:8^v16", alloc_with_zone_imp());
    method(ms, "new", "@16@0:8", base.fn_addr(quasar_NSObject_new));
    method(ms, "class", "#16@0:8", base.fn_addr(quasar_NSObject_self));
    method(ms, "self", "@16@0:8", base.fn_addr(quasar_NSObject_self));
    method(ms, "superclass", "#16@0:8", base.fn_addr(quasar_NSObject_class_superclass));
    method(ms, "initialize", "v16@0:8", base.fn_addr(quasar_NSObject_nothing));
    method(ms, "load", "v16@0:8", base.fn_addr(quasar_NSObject_nothing));
    method(ms, "instancesRespondToSelector:", "c24@0:8:16", base.fn_addr(quasar_NSObject_instancesRespondToSelector));
    method(ms, "isSubclassOfClass:", "c24@0:8#16", base.fn_addr(quasar_NSObject_isSubclassOfClass));
    method(ms, "conformsToProtocol:", "c24@0:8@16", base.fn_addr(quasar_NSObject_class_conformsToProtocol));
    method(ms, "instanceMethodForSelector:", "^?24@0:8:16", base.fn_addr(quasar_NSObject_instanceMethodForSelector));
    method(ms, "retain", "@16@0:8", base.fn_addr(quasar_NSObject_self));
    method(ms, "release", "v16@0:8", base.fn_addr(quasar_NSObject_nothing));
    method(ms, "autorelease", "@16@0:8", base.fn_addr(quasar_NSObject_self));
    method(ms, "retainCount", "Q16@0:8", base.fn_addr(quasar_NSObject_class_retainCount));

    method(cs, "init", "@16@0:8", base.fn_addr(quasar_NSObject_self));
    method(cs, "dealloc", "v16@0:8", base.fn_addr(quasar_NSObject_dealloc));
    method(cs, "retain", "@16@0:8", retain_imp());
    method(cs, "release", "v16@0:8", release_imp());
    method(cs, "autorelease", "@16@0:8", autorelease_imp());
    method(cs, "retainCount", "Q16@0:8", base.fn_addr(quasar_NSObject_retainCount));
    method(cs, "class", "#16@0:8", base.fn_addr(quasar_NSObject_class));
    method(cs, "superclass", "#16@0:8", base.fn_addr(quasar_NSObject_superclass));
    method(cs, "self", "@16@0:8", base.fn_addr(quasar_NSObject_self));
    method(cs, "isProxy", "c16@0:8", base.fn_addr(quasar_NSObject_no));
    method(cs, "zone", "^v16@0:8", base.fn_addr(quasar_NSObject_zero));
    method(cs, "isKindOfClass:", "c24@0:8#16", base.fn_addr(quasar_NSObject_isKindOfClass));
    method(cs, "isMemberOfClass:", "c24@0:8#16", base.fn_addr(quasar_NSObject_isMemberOfClass));
    method(cs, "respondsToSelector:", "c24@0:8:16", base.fn_addr(quasar_NSObject_respondsToSelector));
    method(cs, "conformsToProtocol:", "c24@0:8@16", base.fn_addr(quasar_NSObject_conformsToProtocol));
    method(cs, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSObject_isEqual));
    method(cs, "hash", "Q16@0:8", base.fn_addr(quasar_NSObject_hash));
    method(cs, "performSelector:", "@24@0:8:16", base.fn_addr(quasar_NSObject_performSelector));
    method(cs, "performSelector:withObject:", "@32@0:8:16@24", base.fn_addr(quasar_NSObject_performSelector1));
    method(cs, "performSelector:withObject:withObject:", "@40@0:8:16@24@32", base.fn_addr(quasar_NSObject_performSelector2));
    method(cs, "copy", "@16@0:8", base.fn_addr(quasar_NSObject_copy));
    method(cs, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSObject_mutableCopy));
    method(cs, "methodForSelector:", "^?24@0:8:16", base.fn_addr(quasar_NSObject_methodForSelector));
    method(cs, "forwardingTargetForSelector:", "@24@0:8:16", base.fn_addr(quasar_NSObject_zero));
    method(cs, "doesNotRecognizeSelector:", "v24@0:8:16", base.fn_addr(quasar_NSObject_doesNotRecognizeSelector));
    method(cs, "allowsWeakReference", "c16@0:8", base.fn_addr(quasar_NSObject_yes));
    method(cs, "retainWeakReference", "c16@0:8", base.fn_addr(quasar_NSObject_retainWeakReference));
    classes.LOCK.unlock();
}

// ---- making and destroying instances -------------------------------------------------------

// The ivars of class c and its superclasses with .cxx_construct (root
// first) or .cxx_destruct (leaf first): their implementations, into out;
// how many.
u32 structors(u64 c, u64 sel, bool root_first, u64[64]& out) {
    u64[64] chain = {};
    u32 n = 0;
    classes.LOCK.lock();
    u64 k = c;
    while (k != 0 && n < 64 && classes.is_class(k)) {
        u64 m = classes.own_method(k, sel);
        if (m != 0) {
            chain[n] = classes.rd(m + 16);
            n++;
        }
        k = classes.superclass(k);
    }
    classes.LOCK.unlock();
    for (u32 i = 0; i < n; i++) (*out)[i] = root_first ? chain[n - 1 - i] : chain[i];
    return n;
}

// class_createInstance: a zeroed instance with its C++ constructors run.
public u64 create(u64 c, u64 extra) {
    init();
    if (c == 0 || !classes.is_class(c)) return 0;
    u64 size = 8;
    if (classes.state(c) is some(s)) size = u64(s->instance_size);
    u64 o = memory.instance(c, size + extra);
    if (o == 0) return 0;
    u64[64] ctors = {};
    u32 n = structors(c, sels().cxx_construct, true, &mut ctors);
    for (u32 i = 0; i < n; i++) {
        u64 r = base.call2(ctors[i], o, sels().cxx_construct);
    }
    return o;
}

// objc_destructInstance: the C++ destructors (ARC's ivar releases), the
// associated objects, the weak references; the memory stays.
public void destruct(u64 o) {
    if (o == 0) return;
    init();
    u64[64] dtors = {};
    u32 n = structors(classes.isa(o), sels().cxx_destruct, false, &mut dtors);
    for (u32 i = 0; i < n; i++) {
        u64 r = base.call2(dtors[i], o, sels().cxx_destruct);
    }
    memory.clear(o);
}

// object_dispose.
public void dispose(u64 o) {
    if (o == 0) return;
    destruct(o);
    memory.free_object(o);
}

// ---- reference counting (also the ARC entry points' fast path) -------------------------------

public u64 retain(u64 o) {
    memory.retain(o);
    return o;
}

public void release(u64 o) {
    if (memory.release(o)) u64 r = dispatch.send0(o, sels().dealloc);
}

public u64 autorelease(u64 o) {
    memory.autorelease(o);
    return o;
}

// ---- class methods ---------------------------------------------------------------------

// +alloc goes through +allocWithZone: when a class overrides it.
extern "C" u64 quasar_NSObject_alloc(u64 cls, u64 cmd) {
    u64 a = dispatch.imp_for(cls, sels().alloc_with_zone);
    if (a != alloc_with_zone_imp()) return base.call3(a, cls, sels().alloc_with_zone, 0);
    return create(cls, 0);
}
extern "C" u64 quasar_NSObject_allocWithZone(u64 cls, u64 cmd, u64 zone) { return create(cls, 0); }
extern "C" u64 quasar_NSObject_new(u64 cls, u64 cmd) { return dispatch.send0(dispatch.send0(cls, sels().alloc), sels().init); }
extern "C" u64 quasar_NSObject_self(u64 o, u64 cmd) { return o; }
extern "C" void quasar_NSObject_nothing(u64 o, u64 cmd) {}
extern "C" u64 quasar_NSObject_class_superclass(u64 cls, u64 cmd) { return classes.superclass(cls); }
extern "C" u8 quasar_NSObject_instancesRespondToSelector(u64 cls, u64 cmd, u64 sel) {
    if (sel == 0) return 0;
    classes.LOCK.lock();
    u64 m = classes.find_method(cls, sel);
    classes.LOCK.unlock();
    return m != 0 ? 1 : 0;
}
extern "C" u8 quasar_NSObject_isSubclassOfClass(u64 cls, u64 cmd, u64 other) {
    u64 k = cls;
    for (u32 d = 0; k != 0 && d < 4096; d++) {
        if (k == other) return 1;
        k = classes.superclass(k);
    }
    return 0;
}
extern "C" u8 quasar_NSObject_class_conformsToProtocol(u64 cls, u64 cmd, u64 p) {
    if (p == 0) return 0;
    classes.LOCK.lock();
    bool yes = classes.conforms(cls, p);
    classes.LOCK.unlock();
    return yes ? 1 : 0;
}
extern "C" u64 quasar_NSObject_instanceMethodForSelector(u64 cls, u64 cmd, u64 sel) {
    classes.LOCK.lock();
    u64 m = classes.find_method(cls, sel);
    classes.LOCK.unlock();
    return m != 0 ? classes.rd(m + 16) : dispatch.msgForward();
}
extern "C" u64 quasar_NSObject_class_retainCount(u64 cls, u64 cmd) { return 0xffffffffffffffff; }

// ---- instance methods ---------------------------------------------------------------------

extern "C" void quasar_NSObject_dealloc(u64 o, u64 cmd) { dispose(o); }
extern "C" u64 quasar_NSObject_retain(u64 o, u64 cmd) { return retain(o); }
extern "C" void quasar_NSObject_release(u64 o, u64 cmd) { release(o); }
extern "C" u64 quasar_NSObject_autorelease(u64 o, u64 cmd) { return autorelease(o); }
extern "C" u64 quasar_NSObject_retainCount(u64 o, u64 cmd) { return memory.retain_count(o); }
extern "C" u64 quasar_NSObject_class(u64 o, u64 cmd) { return classes.isa(o); }
extern "C" u64 quasar_NSObject_superclass(u64 o, u64 cmd) { return classes.superclass(classes.isa(o)); }
extern "C" u8 quasar_NSObject_no(u64 o, u64 cmd) { return 0; }
extern "C" u8 quasar_NSObject_yes(u64 o, u64 cmd) { return 1; }
extern "C" u64 quasar_NSObject_zero(u64 o, u64 cmd) { return 0; }
extern "C" u8 quasar_NSObject_isKindOfClass(u64 o, u64 cmd, u64 c) {
    return quasar_NSObject_isSubclassOfClass(classes.isa(o), cmd, c);
}
extern "C" u8 quasar_NSObject_isMemberOfClass(u64 o, u64 cmd, u64 c) { return classes.isa(o) == c ? 1 : 0; }
extern "C" u8 quasar_NSObject_respondsToSelector(u64 o, u64 cmd, u64 sel) {
    if (sel == 0) return 0;
    return dispatch.responds(o, sel) != 0 ? 1 : 0;
}
extern "C" u8 quasar_NSObject_conformsToProtocol(u64 o, u64 cmd, u64 p) {
    return quasar_NSObject_class_conformsToProtocol(classes.isa(o), cmd, p);
}
extern "C" u8 quasar_NSObject_isEqual(u64 o, u64 cmd, u64 other) { return o == other ? 1 : 0; }
extern "C" u64 quasar_NSObject_hash(u64 o, u64 cmd) { return o; }
extern "C" u64 quasar_NSObject_performSelector(u64 o, u64 cmd, u64 sel) { return dispatch.send0(o, sel); }
extern "C" u64 quasar_NSObject_performSelector1(u64 o, u64 cmd, u64 sel, u64 a) { return dispatch.send1(o, sel, a); }
extern "C" u64 quasar_NSObject_performSelector2(u64 o, u64 cmd, u64 sel, u64 a, u64 b) { return dispatch.send2(o, sel, a, b); }
extern "C" u64 quasar_NSObject_copy(u64 o, u64 cmd) { return dispatch.send1(o, sels().copy_with_zone, 0); }
extern "C" u64 quasar_NSObject_mutableCopy(u64 o, u64 cmd) { return dispatch.send1(o, sels().mutable_copy_with_zone, 0); }
extern "C" u64 quasar_NSObject_methodForSelector(u64 o, u64 cmd, u64 sel) {
    return quasar_NSObject_instanceMethodForSelector(classes.isa(o), cmd, sel);
}
extern "C" void quasar_NSObject_doesNotRecognizeSelector(u64 o, u64 cmd, u64 sel) { dispatch.unrecognized(o, sel); }
extern "C" u8 quasar_NSObject_retainWeakReference(u64 o, u64 cmd) { return memory.try_retain(o) ? 1 : 0; }
