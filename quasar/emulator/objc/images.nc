// emulator.objc.images: registering a loaded image's Objective-C metadata
// with the runtime (docs/OBJC_RUNTIME.md §7, O2), as dyld's notification
// does for libobjc on macOS.
//
// The loader calls register() for each image with metadata after its
// fixups are applied and before its protections are set, dependencies
// first. The metadata is first read in full from the file with the O1
// reader (emulator.macho.objc), so malformed metadata stops the load with
// status 7 before the runtime trusts any of it. Then, from the image's
// memory:
// - every selector reference is rewritten to the unique selector;
// - protocols are registered by name;
// - every class (and metaclass) is realized: superclasses first, method
//   tables from the base method lists, protocols, instance sizes, ivar
//   offsets slid when a superclass from another image is larger than the
//   compiler assumed;
// - categories are attached (their methods override the class's);
// - the +load methods are queued: classes in __objc_nlclslist order, each
//   after its superclass's, then categories in __objc_nlcatlist order.
// The loader runs an image's queued +load methods before its
// initializers (loads()).
@mode(controlled) module emulator.objc.images;
import emulator.core.error;
import emulator.core.log;
import emulator.core.text;
import emulator.macho.objc;
import emulator.macho.parse;
import emulator.objc.arc;
import emulator.objc.classes;

public constexpr u32 LOAD_SCHEDULED = 0x40;
constexpr usize MAX_LOADS = 4096;

// The queued +load calls: image header, implementation, receiver.
static u64[MAX_LOADS] LOAD_HEADER = {};
static u64[MAX_LOADS] LOAD_IMP = {};
static u64[MAX_LOADS] LOAD_CLS = {};
static usize NLOADS = 0;
usize nloads() { unsafe { return NLOADS; } }

// ---- validation with the O1 reader ---------------------------------------------------

result<void, error.Error> check_methods(const objc.Reader& r, u64 a) {
    if (a == 0) return ok();
    objc.List l = try r->method_list(a);
    for (u32 i = 0; i < l.count; i++) {
        objc.Method m = try r->method(&l, i);
    }
    return ok();
}

result<void, error.Error> check_ivars(const objc.Reader& r, u64 a) {
    if (a == 0) return ok();
    objc.List l = try r->ivar_list(a);
    for (u32 i = 0; i < l.count; i++) {
        objc.Ivar v = try r->ivar(&l, i);
    }
    return ok();
}

result<void, error.Error> check_properties(const objc.Reader& r, u64 a) {
    if (a == 0) return ok();
    objc.List l = try r->property_list(a);
    for (u32 i = 0; i < l.count; i++) {
        objc.Property p = try r->property(&l, i);
    }
    return ok();
}

result<void, error.Error> check_protocol_list(const objc.Reader& r, u64 a) {
    if (a == 0) return ok();
    u64 n = try r->protocol_count(a);
    for (u64 i = 0; i < n; i++) {
        objc.Ptr p = try r->protocol_entry(a, i);
        str s = try r->protocol_name(&p);
    }
    return ok();
}

result<void, error.Error> check_class(const objc.Reader& r, u64 a, bool meta) {
    objc.Class c = try r->class_at(a);
    objc.Ro ro = try r->ro_at(c.data);
    bool is_meta = (ro.flags & objc.RO_META) != 0;
    if (is_meta != meta) {
        return err(error.invalid("class at 0x{:x}: its data is {}marked as a metaclass's", a, meta ? "not " : ""));
    }
    if ((c.data_bits & (objc.DATA_SWIFT_LEGACY | objc.DATA_SWIFT_STABLE)) != 0) {
        return err(error.make(error.Kind.Unsupported, "class at 0x{:x} is a Swift class, which is not supported", a));
    }
    try check_methods(r, ro.methods);
    try check_ivars(r, ro.ivars);
    try check_properties(r, ro.properties);
    try check_protocol_list(r, ro.protocols);
    if (!meta) {
        if (c.isa.kind != objc.PtrKind.Local) return err(error.invalid("class at 0x{:x}: its isa is not this image's metaclass", a));
        try check_class(r, c.isa.addr, true);
    }
    return ok();
}

// Reads every structure the runtime will use; the first problem.
public result<void, error.Error> validate(const objc.Reader& r) {
    for (u64 i = 0; i < r->count(objc.CLASSLIST); i++) {
        objc.Ptr p = try r->entry(objc.CLASSLIST, i);
        if (p.kind != objc.PtrKind.Local) return err(error.invalid("class list entry {} is not a class of this image", i));
        try check_class(r, p.addr, false);
    }
    for (u64 i = 0; i < r->count(objc.CATLIST); i++) {
        objc.Ptr p = try r->entry(objc.CATLIST, i);
        if (p.kind != objc.PtrKind.Local) return err(error.invalid("category list entry {} is not a category of this image", i));
        objc.Category c = try r->category_at(p.addr);
        try check_methods(r, c.instance_methods);
        try check_methods(r, c.class_methods);
        try check_protocol_list(r, c.protocols);
        try check_properties(r, c.instance_properties);
        try check_properties(r, c.class_properties);
    }
    for (u64 i = 0; i < r->count(objc.PROTOLIST); i++) {
        objc.Ptr p = try r->entry(objc.PROTOLIST, i);
        if (p.kind != objc.PtrKind.Local) return err(error.invalid("protocol list entry {} is not a protocol of this image", i));
        objc.Protocol x = try r->protocol_at(p.addr);
        try check_protocol_list(r, x.protocols);
        try check_methods(r, x.instance_methods);
        try check_methods(r, x.class_methods);
        try check_methods(r, x.optional_instance_methods);
        try check_methods(r, x.optional_class_methods);
    }
    for (u64 i = 0; i < r->count(objc.SELREFS); i++) {
        objc.Ptr p = try r->entry(objc.SELREFS, i);
        if (p.kind != objc.PtrKind.Local) return err(error.invalid("selector reference {} does not hold a selector name", i));
        str s = try r->string(p.addr, "selector");
    }
    for (u64 i = 0; i < r->count(objc.NLCLSLIST); i++) {
        objc.Ptr p = try r->entry(objc.NLCLSLIST, i);
        if (p.kind != objc.PtrKind.Local) return err(error.invalid("__objc_nlclslist entry {} is not a class of this image", i));
        try check_class(r, p.addr, false);
    }
    for (u64 i = 0; i < r->count(objc.NLCATLIST); i++) {
        objc.Ptr p = try r->entry(objc.NLCATLIST, i);
        if (p.kind != objc.PtrKind.Local) return err(error.invalid("__objc_nlcatlist entry {} is not a category of this image", i));
    }
    return ok();
}

// ---- realization (in memory, LOCK held) ----------------------------------------------

// Whether a (slid) is a class this image lists: in __objc_classlist, or
// only in __objc_nlclslist (a class with +load that the class list leaves
// out, as the material's start-up shim's __ARCLite__ is; it is a class of
// the image all the same and is realized with the others).
bool listed(const objc.Reader& r, u64 slide_by, u64 a) {
    for (u64 i = 0; i < r->count(objc.CLASSLIST); i++) {
        if (classes.rd(r->sects[objc.CLASSLIST].addr + 8 * i + slide_by) == a) return true;
    }
    for (u64 i = 0; i < r->count(objc.NLCLSLIST); i++) {
        if (classes.rd(r->sects[objc.NLCLSLIST].addr + 8 * i + slide_by) == a) return true;
    }
    return false;
}

// Class c, its superclasses and its metaclass, realized. depth bounds the
// recursion (a circular hierarchy would otherwise not end). A superclass
// must be a registered class (from an image registered before) or one this
// image lists; a metaclass's superclass is realized before it.
result<void, error.Error> realize(const objc.Reader& r, u64 slide_by, u64 c, u32 depth, str path) {
    if (depth > 64) return err(error.invalid("{}: class hierarchy deeper than 64 levels, or circular", path));
    if (classes.is_class(c)) return ok();
    u64 ro = classes.rd(c + 32) & ~objc.DATA_BITS;
    u32 rof = classes.rd32(ro);
    u32 flags = 0;
    if ((rof & objc.RO_META) != 0) flags = flags | classes.META;
    if ((rof & objc.RO_ROOT) != 0) flags = flags | classes.ROOT;
    u64 name = classes.rd(ro + 24);
    classes.State& s0 = classes.attach(c, name, flags);
    s0->ro = ro;
    s0->instance_start = classes.rd32(ro + 4);
    s0->instance_size = classes.rd32(ro + 8);
    s0->ivars = classes.rd(ro + 48);
    u64 sup = classes.superclass(c);
    if (sup != 0) {
        if (!classes.is_class(sup)) {
            if ((flags & classes.META) != 0 || !listed(r, slide_by, sup)) {
                return err(error.make(error.Kind.Unsupported, "{}: the superclass of {} is not an Objective-C class Quasar knows", path, classes.cstr(name)));
            }
            try realize(r, slide_by, sup, depth + 1, path);
        }
    }
    classes.State& s = classes.state(c).unwrap();
    if ((flags & classes.META) == 0 && sup != 0) slide(s, sup);
    classes.add_list(s, classes.rd(ro + 32));
    classes.add_protocols(s, classes.rd(ro + 40));
    if ((flags & classes.META) == 0) {
        if (!classes.register_name(c, classes.cstr(name))) {
            log.debug("{}: class {} is also defined by another image; the first one is used", path, classes.cstr(name));
        }
        u64 meta = classes.isa(c);
        if (meta != c) try realize(r, slide_by, meta, depth + 1, path);
    }
    s->flags = s->flags | classes.REALIZED;
    return ok();
}

// Non-fragile ivars: when the superclass's instances are larger than this
// class's ivars assume (its instance start), every ivar moves up by the
// difference, rounded up to 8 bytes; the ivar offset variables are
// rewritten and the sizes kept in the class's state.
void slide(classes.State& s, u64 sup) {
    if (classes.state(sup) is some(ss)) {
        u32 need = ss->instance_size;
        if (need <= s->instance_start) return;
        u32 delta = ((need - s->instance_start) + 7) & ~u32(7);
        if (s->ivars != 0) {
            u32 size = classes.rd32(s->ivars);
            u32 count = classes.rd32(s->ivars + 4);
            for (u32 i = 0; i < count; i++) {
                u64 v = s->ivars + 8 + u64(i) * u64(size);
                u64 off = classes.rd(v);
                if (off != 0) {
                    unsafe { *ptr_from_addr::<u32>(usize(off)) = classes.rd32(off) + delta; }
                }
            }
        }
        s->instance_start = s->instance_start + delta;
        s->instance_size = s->instance_size + delta;
        log.debug("objc: ivars of {} slid by {} bytes", classes.cstr(s->name), delta);
    }
}

// The implementation of the method named sel in the method list at list
// (absolute or relative), or 0; only that list, not the class's table.
u64 list_find(u64 list, u64 sel) {
    if (list == 0) return 0;
    u32 head = classes.rd32(list);
    u32 count = classes.rd32(list + 4);
    bool rel = (head & objc.LIST_RELATIVE) != 0;
    u64 size = u64(head & ~objc.LIST_FLAGS);
    for (u32 i = 0; i < count; i++) {
        u64 e = list + 8 + u64(i) * size;
        if (rel) {
            u64 name = classes.rd(rel_addr(e, classes.rd32(e)));
            u32 x = classes.rd32(e + 8);
            if (classes.sel_intern(name) == sel && x != 0) return rel_addr(e + 8, x);
        } else {
            if (classes.sel_intern(classes.rd(e)) == sel) return classes.rd(e + 16);
        }
    }
    return 0;
}

@overflow(wrap) u64 rel_addr(u64 field, u32 raw) { return field + bitcast::<u64>(i64(bitcast::<i32>(raw))); }

result<void, error.Error> queue(u64 header, u64 imp, u64 cls, str path) {
    if (nloads() == MAX_LOADS) return err(error.make(error.Kind.Unsupported, "{}: more than {} +load methods", path, MAX_LOADS));
    unsafe {
        LOAD_HEADER[NLOADS] = header;
        LOAD_IMP[NLOADS] = imp;
        LOAD_CLS[NLOADS] = cls;
        NLOADS++;
    }
    return ok();
}

// Queues class c's own +load (its superclass's first, if that has one).
result<void, error.Error> schedule(u64 header, u64 c, u32 depth, str path) {
    if (c == 0 || depth > 64) return ok();
    classes.State& s = classes.state(c).unwrap();
    if ((s->flags & LOAD_SCHEDULED) != 0) return ok();
    s->flags = s->flags | LOAD_SCHEDULED;
    u64 sup = classes.superclass(c);
    if (sup != 0 && classes.is_class(sup)) try schedule(header, sup, depth + 1, path);
    // The metaclass's own base methods (not a category's).
    if (classes.state(classes.isa(c)) is some(m)) {
        u64 imp = list_find(classes.rd(m->ro + 32), classes.tables()->sel_load);
        if (m->ro != 0 && imp != 0) try queue(header, imp, c, path);
    }
    return ok();
}

result<void, error.Error> register_locked(slice<const u8> f, const objc.Reader& r, u64 slide_by, u64 header, str path) {
    // Selector references, uniqued in place.
    for (u64 i = 0; i < r->count(objc.SELREFS); i++) {
        u64 slot = r->sects[objc.SELREFS].addr + 8 * i + slide_by;
        classes.wr(slot, classes.sel_intern(classes.rd(slot)));
    }
    for (u64 i = 0; i < r->count(objc.PROTOLIST); i++) {
        classes.register_protocol(classes.rd(r->sects[objc.PROTOLIST].addr + 8 * i + slide_by));
    }
    for (u64 i = 0; i < r->count(objc.CLASSLIST); i++) {
        u64 c = classes.rd(r->sects[objc.CLASSLIST].addr + 8 * i + slide_by);
        try realize(r, slide_by, c, 0, path);
        if (classes.state(c) is some(s)) s->image = header;
    }
    for (u64 i = 0; i < r->count(objc.NLCLSLIST); i++) {
        u64 c = classes.rd(r->sects[objc.NLCLSLIST].addr + 8 * i + slide_by);
        if (classes.is_class(c)) continue;
        try realize(r, slide_by, c, 0, path);
        if (classes.state(c) is some(s)) s->image = header;
    }
    note_image(header, path);
    for (u64 i = 0; i < r->count(objc.CATLIST); i++) {
        u64 cat = classes.rd(r->sects[objc.CATLIST].addr + 8 * i + slide_by);
        u64 cls = classes.rd(cat + 8);
        if (cls == 0) continue;   // a weakly linked class that is not there
        if (!classes.is_class(cls)) {
            return err(error.make(error.Kind.Unsupported, "{}: category {} extends a class that is not an Objective-C class Quasar knows", path, classes.cstr(classes.rd(cat))));
        }
        classes.State& s = classes.state(cls).unwrap();
        classes.add_list(s, classes.rd(cat + 16));
        classes.add_protocols(s, classes.rd(cat + 32));
        classes.State& m = classes.state(classes.isa(cls)).unwrap();
        classes.add_list(m, classes.rd(cat + 24));
    }
    for (u64 i = 0; i < r->count(objc.NLCLSLIST); i++) {
        try schedule(header, classes.rd(r->sects[objc.NLCLSLIST].addr + 8 * i + slide_by), 0, path);
    }
    for (u64 i = 0; i < r->count(objc.NLCATLIST); i++) {
        u64 cat = classes.rd(r->sects[objc.NLCATLIST].addr + 8 * i + slide_by);
        u64 cls = classes.rd(cat + 8);
        u64 imp = list_find(classes.rd(cat + 24), classes.tables()->sel_load);
        if (cls != 0 && imp != 0) try queue(header, imp, cls, path);
    }
    return ok();
}

// The images with Objective-C metadata, by Mach header, with their paths
// (objc_copyClassNamesForImage). Only appended to, under classes.LOCK.
constexpr u32 MAX_IMAGES = 64;
static u64[64] IMAGE_HEADER = {};
static u64[64] IMAGE_PATH = {};
static u32 NIMAGES = 0;

void note_image(u64 header, str path) {
    unsafe {
        for (u32 i = 0; i < NIMAGES; i++) {
            if (IMAGE_HEADER[i] == header) return;
        }
        if (NIMAGES == MAX_IMAGES) return;
        IMAGE_HEADER[NIMAGES] = header;
        IMAGE_PATH[NIMAGES] = classes.copy_cstr(path);
        NIMAGES++;
    }
}

// The Mach header of the registered image whose path is path, or 0.
public u64 header_of(str path) {
    unsafe {
        for (u32 i = 0; i < NIMAGES; i++) {
            if (text.equals(classes.cstr(IMAGE_PATH[i]), path)) return IMAGE_HEADER[i];
        }
    }
    return 0;
}

// Registers the Objective-C metadata of the image im of file f, loaded at
// slide with its Mach header at header. An image without metadata is left
// alone.
public result<void, error.Error> register(slice<const u8> f, const parse.Image& im, u64 slide_by, u64 header, str path) {
    if (!objc.has_metadata(f, im)) return ok();
    arc.init();
    auto opened = objc.Reader.open(f, im);
    if (opened.as_ref() is err(e)) return err(prefixed(*e, path));
    objc.Reader r = opened.unwrap();
    if (validate(&r) is err(e)) return err(prefixed(e, path));
    if ((r.info_flags & (objc.INFO_REQUIRES_GC | objc.INFO_SUPPORTS_GC)) != 0) {
        return err(error.make(error.Kind.Unsupported, "{} was built for Objective-C garbage collection, which is not supported", path));
    }
    if (objc.swift_version(r.info_flags) != 0) {
        return err(error.make(error.Kind.Unsupported, "{} contains Swift code, which is not supported", path));
    }
    classes.LOCK.lock();
    auto done = register_locked(f, &r, slide_by, header, path);
    classes.LOCK.unlock();
    if (done.is_ok()) {
        log.debug("{}: Objective-C: {} classes, {} categories, {} protocols, {} selector references",
                  path, r.count(objc.CLASSLIST), r.count(objc.CATLIST), r.count(objc.PROTOLIST), r.count(objc.SELREFS));
    }
    return done;
}

error.Error prefixed(error.Error e, str path) {
    if (e.kind == error.Kind.Invalid) return error.invalid("{}: Objective-C metadata: {}", path, e.message());
    return error.make(e.kind, "{}: Objective-C metadata: {}", path, e.message());
}

// The +load calls queued for the image with Mach header header, in order:
// visit(ctx, imp, cls) for each.
public result<u32, error.Error> loads(u64 header, u64 ctx, result<void, error.Error> fn(u64, u64, u64) visit) {
    u32 n = 0;
    for (usize i = 0; i < nloads(); i++) {
        unsafe {
            if (LOAD_HEADER[i] != header) continue;
            try visit(ctx, LOAD_IMP[i], LOAD_CLS[i]);
        }
        n++;
    }
    return ok(n);
}

// The +load selector (for the call), registered.
public u64 sel_load() {
    classes.LOCK.lock();
    u64 s = classes.tables()->sel_load;
    classes.LOCK.unlock();
    return s;
}
