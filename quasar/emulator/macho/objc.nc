// emulator.macho.objc: a validating reader of the Objective-C metadata in
// a linked x86_64 Mach-O image (docs/OBJC_RUNTIME.md §1, §7, milestone O1).
//
// The layouts are those clang emits for the modern (non-fragile) runtime
// on 64-bit targets, as `llvm-objdump --objc-meta-data` shows them: the
// lists in __objc_classlist, __objc_catlist, __objc_protolist and the
// reference sections; class_t, class_ro_t, method, ivar, property and
// protocol lists; category_t and protocol_t. Method lists are read in both
// forms: absolute (24-byte entries of pointers) and relative (12-byte
// entries of signed 32-bit offsets, the name pointing at a selector
// reference).
//
// The reader works on the file, not on mapped memory. A pointer field is
// read through the image's fixups: a rebase gives the address it will
// hold, a bind the imported symbol it will hold (a superclass in another
// image, say), and a field without a fixup its literal value (0, or an
// address in an image without fixups). Every address is checked to lie
// in a segment's file bytes, every string to end inside them, and every
// list to fit. Nothing is written and nothing is followed recursively, so
// damaged metadata gives an error of kind Invalid naming what is wrong,
// never a crash or a loop.
@mode(controlled) module emulator.macho.objc;
import alloc.map.{Map};
import std.heap.{Heap};
import emulator.core.error;
import emulator.core.text;
import emulator.macho.bytes;
import emulator.macho.fixups;
import emulator.macho.format;
import emulator.macho.parse;

// ---- constants ----------------------------------------------------------------------

// __objc_imageinfo flags.
public constexpr u32 INFO_IS_REPLACEMENT = 0x1;
public constexpr u32 INFO_SUPPORTS_GC = 0x2;
public constexpr u32 INFO_REQUIRES_GC = 0x4;
public constexpr u32 INFO_OPTIMIZED_BY_DYLD = 0x8;
public constexpr u32 INFO_IS_SIMULATED = 0x20;
public constexpr u32 INFO_HAS_CATEGORY_CLASS_PROPERTIES = 0x40;

// The Swift ABI version in bits 8-15 of the image info flags (0: none).
public u32 swift_version(u32 flags) { return (flags >> 8) & 0xff; }

// class_ro_t flags.
public constexpr u32 RO_META = 0x1;
public constexpr u32 RO_ROOT = 0x2;
public constexpr u32 RO_HAS_CXX_STRUCTORS = 0x4;
public constexpr u32 RO_HIDDEN = 0x10;
public constexpr u32 RO_EXCEPTION = 0x20;
public constexpr u32 RO_IS_ARC = 0x80;
public constexpr u32 RO_HAS_CXX_DTOR_ONLY = 0x100;
public constexpr u32 RO_HAS_WEAK_WITHOUT_ARC = 0x200;

// The low bits of class_t's data pointer: Swift marks its classes there.
public constexpr u64 DATA_SWIFT_LEGACY = 0x1;
public constexpr u64 DATA_SWIFT_STABLE = 0x2;
public constexpr u64 DATA_BITS = 0x7;

// A method list's first word: the entry size, with flags in the bits
// outside 0x0000fffc; 0x80000000 marks relative entries.
public constexpr u32 LIST_RELATIVE = 0x80000000;
public constexpr u32 LIST_FLAGS = 0xffff0003;

public constexpr u32 CLASS_SIZE = 40;
public constexpr u32 RO_SIZE = 72;
public constexpr u32 ABSOLUTE_METHOD_SIZE = 24;
public constexpr u32 RELATIVE_METHOD_SIZE = 12;
public constexpr u32 IVAR_SIZE = 32;
public constexpr u32 PROPERTY_SIZE = 16;
public constexpr u32 PROTOCOL_MIN_SIZE = 72;
public constexpr u32 CATEGORY_SIZE = 48;   // 56 with class properties

// The sections the reader looks for, in any segment.
public constexpr u32 CLASSLIST = 0;
public constexpr u32 CATLIST = 1;
public constexpr u32 PROTOLIST = 2;
public constexpr u32 SELREFS = 3;
public constexpr u32 CLASSREFS = 4;
public constexpr u32 SUPERREFS = 5;
public constexpr u32 NLCLSLIST = 6;
public constexpr u32 NLCATLIST = 7;
public constexpr u32 PROTOREFS = 8;
public constexpr u32 IMAGEINFO = 9;
public constexpr u32 NSECTIONS = 10;

public str<'static> section_name(u32 k) {
    switch (k) {
        case 0: return "__objc_classlist";
        case 1: return "__objc_catlist";
        case 2: return "__objc_protolist";
        case 3: return "__objc_selrefs";
        case 4: return "__objc_classrefs";
        case 5: return "__objc_superrefs";
        case 6: return "__objc_nlclslist";
        case 7: return "__objc_nlcatlist";
        case 8: return "__objc_protorefs";
        case 9: return "__objc_imageinfo";
        default: return "";
    }
}

// ---- values -------------------------------------------------------------------------

public struct Sect {
    public bool present;
    public u64 addr;
    public u64 size;
}

public enum PtrKind { Null, Local, Import }

// A pointer field as it will be once the image is loaded.
public struct Ptr {
    public PtrKind kind;
    public u64 addr;      // Local: the unslid address
    public u64 name;      // Import: file offset of the symbol's name
    public i64 ordinal;   // Import: library ordinal
    public i64 addend;    // Import
    public bool weak;     // Import
}

Ptr null_ptr() { return Ptr{PtrKind.Null, 0, 0, 0, 0, false}; }
Ptr local_ptr(u64 a) { return Ptr{PtrKind.Local, a, 0, 0, 0, false}; }

public struct Class {
    public u64 addr;
    public Ptr isa;
    public Ptr superclass;
    public Ptr cache;
    public Ptr vtable;
    public u64 data;        // class_ro_t's address (the low bits removed)
    public u64 data_bits;   // the low bits of the data pointer
}

public struct Ro {
    public u64 addr;
    public u32 flags;
    public u32 instance_start;
    public u32 instance_size;
    public u64 ivar_layout;
    public u64 name;             // address of the name string
    public u64 methods;          // method list, or 0
    public u64 protocols;        // protocol list, or 0
    public u64 ivars;            // ivar list, or 0
    public u64 weak_ivar_layout;
    public u64 properties;       // property list, or 0
}

public struct List {
    public u64 addr;
    public u32 entsize;
    public u32 flags;
    public u32 count;
    public u64 first;       // address of the first entry
}

public bool relative(const List& l) { return (l->flags & LIST_RELATIVE) != 0; }

public struct Method {
    public u64 name;     // address of the selector's name
    public u64 types;    // address of the type encoding
    public Ptr imp;
}

public struct Ivar {
    public u64 offset_addr;   // address of the offset variable, or 0
    public u32 offset;        // its value in the file
    public u64 name;
    public u64 type;
    public u32 alignment;     // log2 (the raw value ~0 means 3, pointer alignment)
    public u32 size;
}

public struct Property {
    public u64 name;
    public u64 attributes;
}

public struct Category {
    public u64 addr;
    public u64 name;
    public Ptr cls;
    public u64 instance_methods;
    public u64 class_methods;
    public u64 protocols;
    public u64 instance_properties;
    public u64 class_properties;   // 0 when the image info has no class properties flag
}

public struct Protocol {
    public u64 addr;
    public Ptr isa;
    public u64 name;
    public u64 protocols;
    public u64 instance_methods;
    public u64 class_methods;
    public u64 optional_instance_methods;
    public u64 optional_class_methods;
    public u64 instance_properties;
    public u32 size;
    public u32 flags;
    public u64 extended_types;   // 0 when absent or outside size
    public u64 class_properties;
}

// ---- the reader ---------------------------------------------------------------------

public struct Reader {
    u64 data;   // the file (kept alive by the caller)
    u64 len;
    public parse.Image im;
    public fixups.Segs segs;
    Map<u64, fixups.Fixup, Heap> fix;
    public u32 nfixups;
    public Sect[10] sects;
    public bool has_info;
    public u32 info_version;
    public u32 info_flags;
}

result<void, error.Error> record(u64 ctx, const fixups.Fixup& x) {
    unsafe {
        Map<u64, fixups.Fixup, Heap>& m = &mut *ptr_from_addr::<Map<u64, fixups.Fixup, Heap>>(usize(ctx));
        m->insert(x->vmaddr, *x);
    }
    return ok();
}

// Whether the image has any Objective-C section (or an __OBJC segment of
// the old runtime, which the reader does not read).
public bool has_metadata(slice<const u8> f, const parse.Image& im) {
    u64 off = im->cmds;
    for (u32 i = 0; i < im->ncmds; i++) {
        parse.Command c = parse.command(f, im, off, i);
        off = off + u64(c.size);
        if (c.cmd != format.LC_SEGMENT_64 && c.cmd != format.LC_SEGMENT) continue;
        if (parse.segment(f, im, &c) is ok(g)) {
            if (text.starts_with(bytes.name16(f, usize(g.name)), "__OBJC")) return true;
            for (u32 k = 0; k < g.nsects; k++) {
                parse.Section s = parse.section(f, im, &g, k);
                if (text.starts_with(bytes.name16(f, usize(s.name)), "__objc_")) return true;
            }
        }
    }
    return false;
}

impl Reader {
    // The reader of image im in file f. f must outlive the reader.
    public result<Self, error.Error> open(slice<const u8> f, const parse.Image& im) {
        if (!im->is64 || im->big || im->cputype != format.CPU_TYPE_X86_64) {
            return err(error.make(error.Kind.Unsupported, "Objective-C metadata is read for x86_64 images only"));
        }
        Self r = Self{.data = 0, .len = u64(f.len), .im = *im, .segs = try fixups.segments(f, im),
                      .fix = Map::<u64, fixups.Fixup, Heap>.with(Heap.new()), .nfixups = 0,
                      .sects = {}, .has_info = false, .info_version = 0, .info_flags = 0};
        if (f.len > 0) r.data = u64(addr(&f[0]));
        u64 off = im->cmds;
        for (u32 i = 0; i < im->ncmds; i++) {
            parse.Command c = parse.command(f, im, off, i);
            off = off + u64(c.size);
            if (c.cmd != format.LC_SEGMENT_64) continue;
            parse.Segment g = try parse.segment(f, im, &c);
            str seg = bytes.name16(f, usize(g.name));
            if (text.starts_with(seg, "__OBJC")) {
                return err(error.make(error.Kind.Unsupported, "segment {} holds metadata of the old Objective-C runtime (32-bit), which is not read", seg));
            }
            for (u32 k = 0; k < g.nsects; k++) {
                parse.Section s = parse.section(f, im, &g, k);
                str name = bytes.name16(f, usize(s.name));
                for (u32 j = 0; j < NSECTIONS; j++) {
                    if (!text.equals(name, section_name(j))) continue;
                    if (r.sects[j].present) return err(error.invalid("{} appears twice", name));
                    if (j != IMAGEINFO && s.size % 8 != 0) return err(error.invalid("{},{} is {} bytes, not a multiple of 8", seg, name, s.size));
                    r.sects[j] = Sect{true, s.addr, s.size};
                    if (s.size > 0) {
                        if (r.file_at(s.addr, s.size, name) is err(e)) return err(e);
                    }
                }
            }
        }
        fixups.Visitor v = fixups.Visitor{u64(addr(&mut r.fix)), record};
        r.nfixups = try fixups.each(f, im, &r.segs, &v);
        if (r.sects[IMAGEINFO].present) {
            Sect s = r.sects[IMAGEINFO];
            if (s.size < 8) return err(error.invalid("__objc_imageinfo is {} bytes, less than 8", s.size));
            u64 at = try r.file_at(s.addr, 8, "__objc_imageinfo");
            r.has_info = true;
            r.info_version = bytes.u32_at(f, usize(at), false);
            r.info_flags = bytes.u32_at(f, usize(at) + 4, false);
        }
        return ok(r);
    }

    public slice<const u8> file(const Self& self) {
        unsafe {
            const u8* d = ptr_from_addr::<u8>(usize(self->data));
            return slice_from_raw(d, usize(self->len));
        }
    }

    // The file offset of n bytes at address a, which must lie inside one
    // segment's file bytes.
    public result<u64, error.Error> file_at(const Self& self, u64 a, u64 n, str what) {
        for (u32 i = 0; i < self->segs.count; i++) {
            const fixups.Seg& g = &self->segs.items[i];
            if (g->filesize == 0 || a < g->vmaddr) continue;
            u64 rel = a - g->vmaddr;
            if (rel >= g->filesize) continue;
            if (n > g->filesize - rel) {
                return err(error.invalid("{} at 0x{:x} ({} bytes) runs past the end of its segment's file bytes", what, a, n));
            }
            return ok(g->fileoff + rel);
        }
        return err(error.invalid("{} at 0x{:x} lies outside the file's segments", what, a));
    }

    public u32 u32_at(const Self& self, u64 file_off) { return bytes.u32_at(self->file(), usize(file_off), false); }

    // The NUL-terminated string at address a, inside its segment's file bytes.
    public result<str, error.Error> string(const Self& self, u64 a, str what) {
        u64 at = try self->file_at(a, 1, what);
        u64 room = 0;
        for (u32 i = 0; i < self->segs.count; i++) {
            const fixups.Seg& g = &self->segs.items[i];
            if (at >= g->fileoff && at - g->fileoff < g->filesize) room = g->filesize - (at - g->fileoff);
        }
        if (bytes.cstr(self->file(), usize(at), usize(room)) is some(s)) return ok(s);
        return err(error.invalid("{} at 0x{:x} is not NUL-terminated inside its segment", what, a));
    }

    // Like file_at and string, for checks whose value is not needed.
    public result<void, error.Error> need(const Self& self, u64 a, u64 n, str what) {
        u64 at = try self->file_at(a, n, what);
        return ok();
    }
    public result<void, error.Error> need_string(const Self& self, u64 a, str what) {
        str s = try self->string(a, what);
        return ok();
    }

    // The name of an imported symbol (Import pointers).
    public str import_name(const Self& self, const Ptr& p) {
        if (bytes.cstr(self->file(), usize(p->name), 4096) is some(s)) {
            if (bytes.printable(s)) return s;
            return "<unprintable name>";
        }
        return "<invalid name>";
    }

    // The 8-byte pointer field at address a.
    public result<Ptr, error.Error> pointer(const Self& self, u64 a, str what) {
        u64 at = try self->file_at(a, 8, what);
        if (self->fix.get(&a) is some(x)) {
            if (x->kind == fixups.Kind.Rebase) return ok(local_ptr(x->target));
            return ok(Ptr{PtrKind.Import, 0, x->name, x->ordinal, x->addend, x->weak});
        }
        u64 raw = bytes.u64_at(self->file(), usize(at), false);
        if (raw == 0) return ok(null_ptr());
        return ok(local_ptr(raw));
    }

    // The pointer field at a, which must be null or point into this image
    // (0 for null).
    public result<u64, error.Error> local(const Self& self, u64 a, str what) {
        Ptr p = try self->pointer(a, what);
        if (p.kind == PtrKind.Import) {
            return err(error.invalid("{} at 0x{:x} is bound to the imported symbol {}", what, a, self->import_name(&p)));
        }
        return ok(p.addr);
    }

    // The number of 8-byte entries of list section k, and entry i.
    public u64 count(const Self& self, u32 k) {
        if (k >= NSECTIONS || k == IMAGEINFO || !self->sects[k].present) return 0;
        return self->sects[k].size / 8;
    }
    public result<Ptr, error.Error> entry(const Self& self, u32 k, u64 i) {
        return self->pointer(self->sects[k].addr + 8 * i, section_name(k));
    }

    // ---- classes ----

    public result<Class, error.Error> class_at(const Self& self, u64 a) {
        try self->need(a, u64(CLASS_SIZE), "class");
        Class c = Class{.addr = a, .isa = try self->pointer(a, "class isa"), .superclass = try self->pointer(a + 8, "superclass"),
                        .cache = try self->pointer(a + 16, "class cache"), .vtable = try self->pointer(a + 24, "class vtable"),
                        .data = 0, .data_bits = 0};
        u64 d = try self->local(a + 32, "class data");
        if (d == 0) return err(error.invalid("class at 0x{:x} has no data (class_ro_t) pointer", a));
        c.data = d & ~DATA_BITS;
        c.data_bits = d & DATA_BITS;
        return ok(c);
    }

    public result<Ro, error.Error> ro_at(const Self& self, u64 a) {
        u64 at = try self->file_at(a, u64(RO_SIZE), "class_ro_t");
        Ro r = Ro{.addr = a, .flags = self->u32_at(at), .instance_start = self->u32_at(at + 4), .instance_size = self->u32_at(at + 8),
                  .ivar_layout = try self->local(a + 16, "ivar layout"), .name = try self->local(a + 24, "class name"),
                  .methods = try self->local(a + 32, "method list"), .protocols = try self->local(a + 40, "protocol list"),
                  .ivars = try self->local(a + 48, "ivar list"), .weak_ivar_layout = try self->local(a + 56, "weak ivar layout"),
                  .properties = try self->local(a + 64, "property list")};
        if (r.name == 0) return err(error.invalid("class_ro_t at 0x{:x} has no name", a));
        try self->need_string(r.name, "class name");
        if (r.instance_start > r.instance_size) {
            return err(error.invalid("class_ro_t at 0x{:x}: instance start {} is past instance size {}", a, r.instance_start, r.instance_size));
        }
        return ok(r);
    }

    // The name a class pointer stands for: a local class's name, or an
    // imported class symbol without its _OBJC_CLASS_$_ (or metaclass)
    // prefix.
    public result<str, error.Error> class_name(const Self& self, const Ptr& p) {
        if (p->kind == PtrKind.Null) return ok("");
        if (p->kind == PtrKind.Import) {
            str n = self->import_name(p);
            if (text.starts_with(n, "_OBJC_CLASS_$_")) return ok(n.sub(14, n.len));
            if (text.starts_with(n, "_OBJC_METACLASS_$_")) return ok(n.sub(18, n.len));
            return ok(n);
        }
        Class c = try self->class_at(p->addr);
        Ro r = try self->ro_at(c.data);
        return self->string(r.name, "class name");
    }

    // ---- lists ----

    result<List, error.Error> list(const Self& self, u64 a, u32 min, bool methods, str what) {
        u64 at = try self->file_at(a, 8, what);
        u32 raw = self->u32_at(at);
        List l = List{a, raw & ~LIST_FLAGS, raw & LIST_FLAGS, self->u32_at(at + 4), a + 8};
        if (!methods) {
            l.entsize = raw;
            l.flags = 0;
        }
        if (methods && (l.flags & ~LIST_RELATIVE) != 0) {
            return err(error.make(error.Kind.Unsupported, "{} at 0x{:x} has flags 0x{:x}, which only a loaded image's lists carry", what, a, l.flags));
        }
        u32 need = min;
        if (methods && relative(&l)) need = RELATIVE_METHOD_SIZE;
        if (l.entsize < need) return err(error.invalid("{} at 0x{:x}: entry size {} is less than {}", what, a, l.entsize, need));
        if (l.count > 0) try self->need(l.first, u64(l.count) * u64(l.entsize), what);
        return ok(l);
    }

    public result<List, error.Error> method_list(const Self& self, u64 a) { return self->list(a, ABSOLUTE_METHOD_SIZE, true, "method list"); }
    public result<List, error.Error> ivar_list(const Self& self, u64 a) { return self->list(a, IVAR_SIZE, false, "ivar list"); }
    public result<List, error.Error> property_list(const Self& self, u64 a) { return self->list(a, PROPERTY_SIZE, false, "property list"); }

    public result<Method, error.Error> method(const Self& self, const List& l, u32 i) {
        if (i >= l->count) return err(error.make(error.Kind.Internal, "method {} of {}", i, l->count));
        u64 a = l->first + u64(i) * u64(l->entsize);
        Method m = Method{0, 0, null_ptr()};
        if (relative(l)) {
            u64 at = try self->file_at(a, 12, "relative method");
            i32 n = bitcast::<i32>(self->u32_at(at));
            i32 t = bitcast::<i32>(self->u32_at(at + 4));
            i32 x = bitcast::<i32>(self->u32_at(at + 8));
            // The name is a selector reference; that holds the name.
            m.name = try self->local(offset(a, n), "selector reference of a relative method");
            m.types = offset(a + 4, t);
            if (x != 0) m.imp = local_ptr(offset(a + 8, x));
        } else {
            m.name = try self->local(a, "method name");
            m.types = try self->local(a + 8, "method types");
            m.imp = try self->pointer(a + 16, "method implementation");
        }
        if (m.name == 0) return err(error.invalid("method {} of the list at 0x{:x} has no name", i, l->addr));
        try self->need_string(m.name, "method name");
        if (m.types != 0) try self->need_string(m.types, "method types");
        if (m.imp.kind == PtrKind.Local) try self->need(m.imp.addr, 1, "method implementation");
        return ok(m);
    }

    public result<Ivar, error.Error> ivar(const Self& self, const List& l, u32 i) {
        if (i >= l->count) return err(error.make(error.Kind.Internal, "ivar {} of {}", i, l->count));
        u64 a = l->first + u64(i) * u64(l->entsize);
        u64 at = try self->file_at(a, u64(IVAR_SIZE), "ivar");
        Ivar v = Ivar{.offset_addr = try self->local(a, "ivar offset"), .offset = 0, .name = try self->local(a + 8, "ivar name"),
                      .type = try self->local(a + 16, "ivar type"), .alignment = self->u32_at(at + 24), .size = self->u32_at(at + 28)};
        if (v.alignment == ~u32(0)) v.alignment = 3;
        if (v.alignment > 63) return err(error.invalid("ivar {} of the list at 0x{:x}: alignment 2^{}", i, l->addr, v.alignment));
        if (v.offset_addr != 0) {
            u64 o = try self->file_at(v.offset_addr, 4, "ivar offset variable");
            v.offset = self->u32_at(o);
        }
        if (v.name != 0) try self->need_string(v.name, "ivar name");
        if (v.type != 0) try self->need_string(v.type, "ivar type");
        return ok(v);
    }

    public result<Property, error.Error> property(const Self& self, const List& l, u32 i) {
        if (i >= l->count) return err(error.make(error.Kind.Internal, "property {} of {}", i, l->count));
        u64 a = l->first + u64(i) * u64(l->entsize);
        Property p = Property{try self->local(a, "property name"), try self->local(a + 8, "property attributes")};
        if (p.name == 0) return err(error.invalid("property {} of the list at 0x{:x} has no name", i, l->addr));
        try self->need_string(p.name, "property name");
        if (p.attributes != 0) try self->need_string(p.attributes, "property attributes");
        return ok(p);
    }

    // A protocol list: an 8-byte count, then that many pointers.
    public result<u64, error.Error> protocol_count(const Self& self, u64 a) {
        u64 at = try self->file_at(a, 8, "protocol list");
        u64 n = bytes.u64_at(self->file(), usize(at), false);
        if (n > 0) {
            if (n > (~u64(0) / 8)) return err(error.invalid("protocol list at 0x{:x} has {} entries", a, n));
            try self->need(a + 8, n * 8, "protocol list");
        }
        return ok(n);
    }
    public result<Ptr, error.Error> protocol_entry(const Self& self, u64 a, u64 i) {
        return self->pointer(a + 8 + 8 * i, "protocol list entry");
    }

    // ---- categories and protocols ----

    public result<Category, error.Error> category_at(const Self& self, u64 a) {
        bool cp = (self->info_flags & INFO_HAS_CATEGORY_CLASS_PROPERTIES) != 0;
        try self->need(a, u64(cp ? CATEGORY_SIZE + 8 : CATEGORY_SIZE), "category");
        Category c = Category{.addr = a, .name = try self->local(a, "category name"), .cls = try self->pointer(a + 8, "category class"),
                              .instance_methods = try self->local(a + 16, "category instance methods"),
                              .class_methods = try self->local(a + 24, "category class methods"),
                              .protocols = try self->local(a + 32, "category protocols"),
                              .instance_properties = try self->local(a + 40, "category instance properties"),
                              .class_properties = 0};
        if (cp) c.class_properties = try self->local(a + 48, "category class properties");
        if (c.name == 0) return err(error.invalid("category at 0x{:x} has no name", a));
        try self->need_string(c.name, "category name");
        return ok(c);
    }

    public result<Protocol, error.Error> protocol_at(const Self& self, u64 a) {
        u64 at = try self->file_at(a, u64(PROTOCOL_MIN_SIZE), "protocol");
        Protocol p = Protocol{.addr = a, .isa = try self->pointer(a, "protocol isa"), .name = try self->local(a + 8, "protocol name"),
                              .protocols = try self->local(a + 16, "protocol's protocols"),
                              .instance_methods = try self->local(a + 24, "protocol instance methods"),
                              .class_methods = try self->local(a + 32, "protocol class methods"),
                              .optional_instance_methods = try self->local(a + 40, "protocol optional instance methods"),
                              .optional_class_methods = try self->local(a + 48, "protocol optional class methods"),
                              .instance_properties = try self->local(a + 56, "protocol properties"),
                              .size = self->u32_at(at + 64), .flags = self->u32_at(at + 68),
                              .extended_types = 0, .class_properties = 0};
        if (p.size < PROTOCOL_MIN_SIZE) return err(error.invalid("protocol at 0x{:x} has size {}, less than {}", a, p.size, PROTOCOL_MIN_SIZE));
        if (p.size >= 80) {
            try self->need(a, 80, "protocol");
            p.extended_types = try self->local(a + 72, "protocol extended method types");
        }
        if (p.size >= 96) {
            try self->need(a, 96, "protocol");
            p.class_properties = try self->local(a + 88, "protocol class properties");
        }
        if (p.name == 0) return err(error.invalid("protocol at 0x{:x} has no name", a));
        try self->need_string(p.name, "protocol name");
        return ok(p);
    }

    // The name a protocol pointer stands for.
    public result<str, error.Error> protocol_name(const Self& self, const Ptr& p) {
        if (p->kind == PtrKind.Null) return ok("");
        if (p->kind == PtrKind.Import) return ok(self->import_name(p));
        Protocol x = try self->protocol_at(p->addr);
        return self->string(x.name, "protocol name");
    }
}

// a + d, wrapping (relative method list offsets are signed).
@overflow(wrap) u64 offset(u64 a, i32 d) { return a + bitcast::<u64>(i64(d)); }
