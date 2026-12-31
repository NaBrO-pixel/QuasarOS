// emulator.objc.api: the Objective-C runtime's C functions
// (docs/OBJC_RUNTIME.md §2.3 and §7, O2), as <objc/runtime.h> declares
// them, except what needs NSObject (O3).
//
// Guest code calls these through libobjc.A.dylib's symbols
// (emulator.objc.exports). Objects are guest pointers whose first word is
// the class; BOOL is a signed char (0 or 1). Every table access holds
// classes.LOCK; no guest code is called while it is held.
//
// Differences from macOS, by design for now:
// - class_copyMethodList and objc_copyClassList give the methods and
//   classes in the tables' order, not the compiled one (the documentation
//   gives no order);
// - class_getMethodImplementation of a selector nothing implements gives
//   _objc_msgForward, which forwards through Foundation's NSInvocation
//   (milestone O5) and otherwise stops the program as an unknown selector
//   does (OD-9).
@mode(controlled) module emulator.objc.api;
import emulator.core.text;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.images;
import emulator.objc.nsobject;
import std.io;

extern "C" {
    c_void* calloc(usize n, usize size);
    c_void* malloc(usize size);
    void free(c_void* p);
    void exit(c_int status);
}

void lock() { classes.LOCK.lock(); }
void unlock() { classes.LOCK.unlock(); }

u8 boolean(bool b) { return b ? 1 : 0; }

// C strings the API hands out.
static u8[4] NIL_NAME = {'n', 'i', 'l', 0};
static u8[2] UNKNOWN_NAME = {'?', 0};
static u8[16] NULL_SELECTOR = {'<', 'n', 'u', 'l', 'l', ' ', 's', 'e', 'l', 'e', 'c', 't', 'o', 'r', '>', 0};
u64 nil_name() { unsafe { return u64(addr(&NIL_NAME)); } }

// ---- selectors ----------------------------------------------------------------------

public extern "C" u64 quasar_sel_registerName(u64 name) {
    if (name == 0) return 0;
    lock();
    u64 s = classes.sel_intern_str(classes.cstr(name));
    unlock();
    return s;
}

public extern "C" u64 quasar_sel_getName(u64 sel) {
    if (sel == 0) return u64(addr(&NULL_SELECTOR));
    return sel;
}

public extern "C" u8 quasar_sel_isEqual(u64 a, u64 b) { return boolean(a == b); }

// ---- classes ------------------------------------------------------------------------

public extern "C" u64 quasar_objc_getClass(u64 name) {
    if (name == 0) return 0;
    lock();
    u64 c = classes.find_class(classes.cstr(name));
    unlock();
    return c;
}

public extern "C" u64 quasar_objc_getRequiredClass(u64 name) {
    u64 c = quasar_objc_getClass(name);
    if (c == 0) dispatch.fatal("objc_getRequiredClass: there is no class named", name);
    return c;
}

public extern "C" u64 quasar_objc_getMetaClass(u64 name) {
    u64 c = quasar_objc_getClass(name);
    return c == 0 ? 0 : classes.isa(c);
}

public extern "C" u64 quasar_object_getClass(u64 o) { return o == 0 ? 0 : classes.isa(o); }

public extern "C" u64 quasar_object_setClass(u64 o, u64 c) {
    if (o == 0) return 0;
    u64 old = classes.isa(o);
    classes.wr(o, c);
    return old;
}

public extern "C" u64 quasar_class_getName(u64 c) {
    if (c == 0) return nil_name();
    if (classes.state(c) is some(s)) return s->name;
    unsafe { return u64(addr(&UNKNOWN_NAME)); }
}

public extern "C" u64 quasar_object_getClassName(u64 o) { return quasar_class_getName(o == 0 ? 0 : classes.isa(o)); }

public extern "C" u64 quasar_class_getSuperclass(u64 c) {
    if (c == 0 || !classes.is_class(c)) return 0;
    return classes.superclass(c);
}

public extern "C" u8 quasar_class_isMetaClass(u64 c) { return boolean(c != 0 && classes.is_meta(c)); }

public extern "C" u64 quasar_class_getInstanceSize(u64 c) {
    if (classes.state(c) is some(s)) return u64(s->instance_size);
    return 0;
}

public extern "C" u64 quasar_class_createInstance(u64 c, u64 extra) { return nsobject.create(c, extra); }

public extern "C" u64 quasar_object_dispose(u64 o) {
    nsobject.dispose(o);
    return 0;
}

// The registered classes; returns their number, filling at most n of buf.
public extern "C" i32 quasar_objc_getClassList(u64 buf, i32 n) {
    lock();
    Fill f = Fill{.buf = buf, .max = n < 0 ? 0 : u64(n), .count = 0};
    classes.each_class(u64(addr(&mut f)), fill);
    unlock();
    return i32(f.count);
}

public extern "C" u64 quasar_objc_copyClassList(u64 out_count) {
    lock();
    usize n = classes.class_count();
    u64 buf = 0;
    unsafe { buf = u64(addr(malloc((n + 1) * 8))); }
    Fill f = Fill{.buf = buf, .max = u64(n), .count = 0};
    if (buf != 0) {
        classes.each_class(u64(addr(&mut f)), fill);
        classes.wr(buf + 8 * f.count, 0);
    }
    unlock();
    if (out_count != 0) unsafe { *ptr_from_addr::<u32>(usize(out_count)) = u32(f.count); }
    return buf;
}

struct Fill {
    u64 buf;
    u64 max;
    u64 count;
}

void fill(u64 ctx, u64 v) {
    unsafe {
        Fill& f = &mut *ptr_from_addr::<Fill>(usize(ctx));
        if (f->buf != 0 && f->count < f->max) classes.wr(f->buf + 8 * f->count, v);
        f->count++;
    }
}

// ---- methods ------------------------------------------------------------------------

public extern "C" u64 quasar_class_getInstanceMethod(u64 c, u64 sel) {
    if (c == 0 || sel == 0 || !classes.is_class(c)) return 0;
    lock();
    u64 m = classes.find_method(c, sel);
    unlock();
    return m;
}

public extern "C" u64 quasar_class_getClassMethod(u64 c, u64 sel) {
    if (c == 0 || !classes.is_class(c)) return 0;
    return quasar_class_getInstanceMethod(classes.is_meta(c) ? c : classes.isa(c), sel);
}

public extern "C" u64 quasar_class_getMethodImplementation(u64 c, u64 sel) {
    u64 m = quasar_class_getInstanceMethod(c, sel);
    if (m == 0) return dispatch.msgForward();
    return classes.rd(m + 16);
}

public extern "C" u8 quasar_class_respondsToSelector(u64 c, u64 sel) { return boolean(quasar_class_getInstanceMethod(c, sel) != 0); }

public extern "C" u8 quasar_class_addMethod(u64 c, u64 sel, u64 imp, u64 types) {
    if (c == 0 || sel == 0 || !classes.is_class(c)) return 0;
    lock();
    bool added = false;
    if (classes.own_method(c, sel) == 0) {
        classes.put_method(classes.state(c).unwrap(), sel, types, imp, false);
        added = true;
    }
    unlock();
    return boolean(added);
}

// Returns the implementation replaced, or 0 if the method was added.
public extern "C" u64 quasar_class_replaceMethod(u64 c, u64 sel, u64 imp, u64 types) {
    if (c == 0 || sel == 0 || !classes.is_class(c)) return 0;
    lock();
    u64 m = classes.own_method(c, sel);
    u64 old = m == 0 ? 0 : classes.rd(m + 16);
    classes.put_method(classes.state(c).unwrap(), sel, types, imp, true);
    unlock();
    return old;
}

public extern "C" u64 quasar_method_getName(u64 m) { return m == 0 ? 0 : classes.rd(m); }
public extern "C" u64 quasar_method_getImplementation(u64 m) { return m == 0 ? 0 : classes.rd(m + 16); }
public extern "C" u64 quasar_method_getTypeEncoding(u64 m) { return m == 0 ? 0 : classes.rd(m + 8); }

public extern "C" u64 quasar_method_setImplementation(u64 m, u64 imp) {
    if (m == 0) return 0;
    lock();
    u64 old = classes.rd(m + 16);
    classes.wr(m + 16, imp);
    classes.flush();
    unlock();
    return old;
}

public extern "C" void quasar_method_exchangeImplementations(u64 a, u64 b) {
    if (a == 0 || b == 0) return;
    lock();
    u64 x = classes.rd(a + 16);
    classes.wr(a + 16, classes.rd(b + 16));
    classes.wr(b + 16, x);
    classes.flush();
    unlock();
}

// The methods of class c itself, as a malloc'd array ending in 0.
public extern "C" u64 quasar_class_copyMethodList(u64 c, u64 out_count) {
    u64 buf = 0;
    u64 n = 0;
    if (c != 0 && classes.is_class(c)) {
        lock();
        usize k = classes.method_count(c);
        if (k > 0) {
            unsafe { buf = u64(addr(malloc((k + 1) * 8))); }
            Fill f = Fill{.buf = buf, .max = u64(k), .count = 0};
            if (buf != 0) {
                classes.each_method(c, u64(addr(&mut f)), fill);
                classes.wr(buf + 8 * f.count, 0);
                n = f.count;
            }
        }
        unlock();
    }
    if (out_count != 0) unsafe { *ptr_from_addr::<u32>(usize(out_count)) = u32(n); }
    return buf;
}

// ---- protocols ----------------------------------------------------------------------

public extern "C" u64 quasar_objc_getProtocol(u64 name) {
    if (name == 0) return 0;
    lock();
    u64 p = classes.find_protocol(classes.cstr(name));
    unlock();
    return p;
}

public extern "C" u64 quasar_protocol_getName(u64 p) { return p == 0 ? 0 : classes.rd(p + 8); }

public extern "C" u8 quasar_protocol_conformsToProtocol(u64 p, u64 q) {
    if (p == 0 || q == 0) return 0;
    return boolean(classes.protocol_includes(p, q, 0));
}

public extern "C" u8 quasar_protocol_isEqual(u64 p, u64 q) {
    if (p == q) return 1;
    if (p == 0 || q == 0) return 0;
    return boolean(text.equals(classes.cstr(classes.rd(p + 8)), classes.cstr(classes.rd(q + 8))));
}

// Whether class c itself adopts q (macOS checks no superclass here).
public extern "C" u8 quasar_class_conformsToProtocol(u64 c, u64 q) {
    if (c == 0 || q == 0 || !classes.is_class(c)) return 0;
    lock();
    bool yes = classes.conforms_own(c, q);
    unlock();
    return boolean(yes);
}

public extern "C" u8 quasar_class_addProtocol(u64 c, u64 p) {
    if (c == 0 || p == 0 || !classes.is_class(c)) return 0;
    lock();
    bool added = false;
    if (!classes.conforms_own(c, p)) {
        classes.add_protocol(classes.state(c).unwrap(), p);
        added = true;
    }
    unlock();
    return boolean(added);
}

// ---- ivars --------------------------------------------------------------------------

bool ivar_named(u64 name, u64 v) { return text.equals(classes.cstr(classes.rd(v + 8)), classes.cstr(name)); }

public extern "C" u64 quasar_class_getInstanceVariable(u64 c, u64 name) {
    if (c == 0 || name == 0) return 0;
    lock();
    u64 k = c;
    u64 found = 0;
    u32 depth = 0;
    while (k != 0 && classes.is_class(k) && depth < 4096 && found == 0) {
        found = classes.find_ivar(k, name, ivar_named);
        k = classes.superclass(k);
        depth++;
    }
    unlock();
    return found;
}

public extern "C" u64 quasar_ivar_getName(u64 v) { return v == 0 ? 0 : classes.rd(v + 8); }
public extern "C" u64 quasar_ivar_getTypeEncoding(u64 v) { return v == 0 ? 0 : classes.rd(v + 16); }

public extern "C" i64 quasar_ivar_getOffset(u64 v) {
    if (v == 0) return 0;
    u64 off = classes.rd(v);
    if (off == 0) return 0;
    return i64(bitcast::<i32>(classes.rd32(off)));
}

// ---- classes made at run time --------------------------------------------------------

// class_t, its metaclass and room for extra bytes after each; nil if the
// name is taken.
public extern "C" u64 quasar_objc_allocateClassPair(u64 sup, u64 name, u64 extra) {
    if (name == 0) return 0;
    if (sup != 0 && !classes.is_class(sup)) return 0;
    lock();
    str n = classes.cstr(name);
    if (classes.find_class(n) != 0) {
        unlock();
        return 0;
    }
    u64 own = classes.copy_cstr(n);
    u64 cls = classes.alloc(usize(40 + extra));
    u64 meta = classes.alloc(usize(40 + extra));
    if (sup != 0) {
        classes.wr(meta, classes.isa(classes.isa(sup)));
        classes.wr(meta + 8, classes.isa(sup));
    } else {
        classes.wr(meta, meta);
        classes.wr(meta + 8, cls);
    }
    classes.wr(cls, meta);
    classes.wr(cls + 8, sup);
    u32 root = sup == 0 ? classes.ROOT : 0;
    classes.State& m = classes.attach(meta, own, classes.META | classes.CONSTRUCTING | root);
    m->instance_size = 40;
    m->instance_start = 40;
    classes.State& s = classes.attach(cls, own, classes.CONSTRUCTING | root);
    u32 size = 8;
    if (sup != 0) {
        if (classes.state(sup) is some(ss)) size = ss->instance_size;
    }
    s->instance_size = size;
    s->instance_start = size;
    unlock();
    return cls;
}

public extern "C" u8 quasar_class_addIvar(u64 c, u64 name, u64 size, u8 alignment, u64 types) {
    if (c == 0 || name == 0 || !classes.is_class(c) || alignment > 15) return 0;
    lock();
    classes.State& s = classes.state(c).unwrap();
    bool ok_ = (s->flags & classes.CONSTRUCTING) != 0 && (s->flags & classes.META) == 0 &&
               classes.find_ivar(c, name, ivar_named) == 0 && size < 0x10000000;
    if (ok_) {
        u64 a = u64(1) << u64(alignment);
        u64 off = (u64(s->instance_size) + a - 1) & ~(a - 1);
        u64 v = classes.alloc(40);           // ivar_t, then the offset variable
        classes.wr(v, v + 32);
        unsafe { *ptr_from_addr::<u32>(usize(v + 32)) = u32(off); }
        classes.wr(v + 8, classes.copy_cstr(classes.cstr(name)));
        classes.wr(v + 16, types == 0 ? 0 : classes.copy_cstr(classes.cstr(types)));
        unsafe {
            *ptr_from_addr::<u32>(usize(v + 24)) = u32(alignment);
            *ptr_from_addr::<u32>(usize(v + 28)) = u32(size);
        }
        classes.add_ivar(s, v);
        s->instance_size = u32(off + size);
    }
    unlock();
    return boolean(ok_);
}

public extern "C" void quasar_objc_registerClassPair(u64 c) {
    if (c == 0 || !classes.is_class(c)) return;
    lock();
    classes.State& s = classes.state(c).unwrap();
    if ((s->flags & classes.CONSTRUCTING) == 0) {
        unlock();
        return;
    }
    s->flags = (s->flags & ~classes.CONSTRUCTING) | classes.REALIZED;
    classes.State& m = classes.state(classes.isa(c)).unwrap();
    m->flags = (m->flags & ~classes.CONSTRUCTING) | classes.REALIZED;
    classes.register_name(c, classes.cstr(s->name));
    unlock();
}

// A class that has not been registered (only those can be disposed of).
public extern "C" void quasar_objc_disposeClassPair(u64 c) {
    if (c == 0 || !classes.is_class(c)) return;
    lock();
    classes.State& s = classes.state(c).unwrap();
    bool constructing = (s->flags & classes.CONSTRUCTING) != 0;
    if (constructing) {
        // Detached, not freed: a stale pointer then fails is_class.
        classes.wr(classes.isa(c) + 24, 0);
        classes.wr(c + 24, 0);
    }
    unlock();
}

// ---- functions the material needs (docs/REAL_APPLICATIONS.md R2) ---------------------

// class_getIvarLayout: "a description of the Ivar layout" of cls. Quasar
// gives the layout the compiler recorded (class_ro_t's ivarLayout), and
// NULL for a class made at run time, for which none was recorded.
public extern "C" u64 quasar_class_getIvarLayout(u64 c) {
    if (c == 0) return 0;
    lock();
    u64 ro = 0;
    if (classes.state(c) is some(s)) ro = s->ro;
    unlock();
    return ro == 0 ? 0 : classes.rd(ro + 16);
}

// object_getIndexedIvars: the extra bytes class_createInstance allocated
// after obj's ivars, at the first pointer-aligned address after them.
public extern "C" u64 quasar_object_getIndexedIvars(u64 o) {
    if (o == 0) return 0;
    u64 c = classes.rd(o);
    u64 size = 8;
    lock();
    if (classes.state(c) is some(s)) size = u64(s->instance_size);
    unlock();
    return o + ((size + 7) & ~u64(7));
}

struct NameFill {
    u64 header;
    u64 buf;      // 0 while counting
    u64 count;
}

void fill_names(u64 ctx, u64 c) {
    unsafe {
        NameFill& f = &mut *ptr_from_addr::<NameFill>(usize(ctx));
        if (classes.state(c) is some(s)) {
            if (s->image != f->header) return;
            if (f->buf != 0) classes.wr(f->buf + 8 * f->count, s->name);
            f->count++;
        }
    }
}

// objc_copyClassNamesForImage: the names of the classes the image at path
// image defines, in a malloc'd array the caller frees (NULL-terminated, as
// objc_copyClassList's is). An image Quasar did not load gives NULL and 0.
public extern "C" u64 quasar_objc_copyClassNamesForImage(u64 image, u64 out_count) {
    u64 n = 0;
    u64 buf = 0;
    lock();
    u64 header = image == 0 ? 0 : images.header_of(classes.cstr(image));
    if (header != 0) {
        NameFill f = NameFill{.header = header, .buf = 0, .count = 0};
        classes.each_class(u64(addr(&mut f)), fill_names);
        unsafe { buf = u64(addr(malloc(usize(f.count + 1) * 8))); }
        if (buf != 0) {
            f.buf = buf;
            f.count = 0;
            classes.each_class(u64(addr(&mut f)), fill_names);
            classes.wr(buf + 8 * f.count, 0);
            n = f.count;
        }
    }
    unlock();
    if (out_count != 0) unsafe { *ptr_from_addr::<u32>(usize(out_count)) = u32(n); }
    return buf;
}

public struct MethodDescription {
    public u64 name;
    public u64 types;
}

@overflow(wrap) u64 rel(u64 field, u32 raw) { return field + bitcast::<u64>(i64(bitcast::<i32>(raw))); }

// The description of sel in method list list (absolute or relative
// entries), or {0, 0}.
MethodDescription find_description(u64 list, u64 sel) {
    MethodDescription none_found = MethodDescription{.name = 0, .types = 0};
    if (list == 0) return none_found;
    u32 head = classes.rd32(list);
    u32 n = classes.rd32(list + 4);
    bool relative = (head & 0x80000000) != 0;
    u64 size = u64(head & 0xfffc);
    if (size == 0) size = relative ? 12 : 24;
    for (u32 i = 0; i < n && i < 65536; i++) {
        u64 e = list + 8 + u64(i) * size;
        if (relative) {
            u64 name = classes.rd(rel(e, classes.rd32(e)));
            if (classes.sel_intern(name) == sel) return MethodDescription{.name = sel, .types = rel(e + 4, classes.rd32(e + 4))};
        } else if (classes.sel_intern(classes.rd(e)) == sel) {
            return MethodDescription{.name = sel, .types = classes.rd(e + 8)};
        }
    }
    return none_found;
}

MethodDescription describe(u64 p, u64 sel, bool required, bool instance, u32 depth) {
    MethodDescription d = MethodDescription{.name = 0, .types = 0};
    if (p == 0 || depth > 64) return d;
    u64 at = required ? (instance ? 24 : 32) : (instance ? 40 : 48);
    d = find_description(classes.rd(p + at), sel);
    if (d.name != 0) return d;
    u64 list = classes.rd(p + 16);
    if (list == 0) return d;
    u64 n = classes.rd(list);
    for (u64 i = 0; i < n && i < 4096; i++) {
        d = describe(classes.rd(list + 8 + 8 * i), sel, required, instance, depth + 1);
        if (d.name != 0) return d;
    }
    return d;
}

// protocol_getMethodDescription: sel's description in protocol p, from
// the list that required and instance select; {NULL, NULL} when p does not
// have it. Quasar's choice where the documentation is silent: the
// protocols p incorporates are searched too, depth first, as they are part
// of p.
public extern "C" MethodDescription quasar_protocol_getMethodDescription(u64 p, u64 sel, u8 required, u8 instance) {
    if (p == 0 || sel == 0) return MethodDescription{.name = 0, .types = 0};
    lock();
    MethodDescription d = describe(p, sel, (required & 0xff) != 0, (instance & 0xff) != 0, 0);
    unlock();
    return d;
}

// objc_initializeClassPair: Apple documents no behaviour for it, so Quasar
// refuses it by name when it is called (docs/REAL_APPLICATIONS.md R2);
// binaries that only import it still load.
public extern "C" u64 quasar_objc_initializeClassPair(u64 a, u64 b, u64 c, u64 d) {
    io.eprintln("quasar: objc_initializeClassPair was called; Apple documents no behaviour for it, so Quasar does not provide it (docs/REAL_APPLICATIONS.md)");
    unsafe { exit(5); }
    return 0;
}
