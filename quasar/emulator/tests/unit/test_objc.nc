// Unit tests of emulator.macho.objc on images built byte by byte here: a
// root class with an absolute method list, its metaclass with a relative
// one (clang 18 does not emit those for x86_64), ivars, properties, a
// category and a protocol; then each malformation the reader must reject.
// Pointers are literal addresses (the image has no fixups); fixups and
// binds are covered by tests/objc/run.sh on linked programs.
@mode(controlled) module test_objc;
import emulator.core.error;
import emulator.core.text;
import emulator.macho.format;
import emulator.macho.objc;
import emulator.macho.parse;
import emulator.tests.support.check;

constexpr u64 BASE = 0x100000000;
constexpr usize SIZE = 0x2000;

void put32(slice<u8> b, usize off, u32 v) {
    for (usize i = 0; i < 4; i++) b[off + i] = u8((v >> u32(8 * i)) & 0xff);
}
void put64(slice<u8> b, usize off, u64 v) {
    put32(b, off, u32(v & 0xffffffff));
    put32(b, off + 4, u32(v >> 32));
}
void puts(slice<u8> b, usize off, str s) {
    for (usize i = 0; i < s.len; i++) b[off + i] = s[i];
    b[off + s.len] = 0;
}
// A pointer field holding the address of file offset off.
void ptr(slice<u8> b, usize off, usize target) { put64(b, off, BASE + u64(target)); }

// The relative offset from field to target (file offsets), as stored.
u32 rel(usize field, usize target) { return bitcast::<u32>(i32(target) - i32(field)); }

// File offsets of the parts of the image.
constexpr usize CLASSLIST = 0x400;
constexpr usize CATLIST = 0x408;
constexpr usize PROTOLIST = 0x410;
constexpr usize SELREFS = 0x418;   // two entries
constexpr usize IMAGEINFO = 0x428;
constexpr usize CLS = 0x500;
constexpr usize META = 0x540;
constexpr usize RO = 0x600;
constexpr usize META_RO = 0x660;
constexpr usize METHODS = 0x700;
constexpr usize REL_METHODS = 0x780;
constexpr usize IVARS = 0x800;
constexpr usize IVAR_OFFSET = 0x880;
constexpr usize PROPS = 0x8c0;
constexpr usize CAT = 0x900;
constexpr usize PROTO = 0x980;
constexpr usize PROTO_LIST = 0xa00;
constexpr usize CODE = 0xb00;
constexpr usize STR = 0xc00;

// Section i of the segment command at 32: name, address and size.
void section(slice<u8> b, u32 i, str name, usize at, u64 size) {
    usize s = 32 + 72 + usize(i) * 80;
    puts(b, s, name);
    puts(b, s + 16, "__DATA");
    put64(b, s + 32, BASE + u64(at));
    put64(b, s + 40, size);
    put32(b, s + 48, u32(at));
    put32(b, s + 52, 3);
}

// The image: one segment, __DATA, covering the whole file at BASE.
void build(slice<u8> b) {
    for (usize i = 0; i < b.len; i++) b[i] = 0;
    u32 nsect = 6;
    put32(b, 0, format.MH_MAGIC_64);
    put32(b, 4, format.CPU_TYPE_X86_64);
    put32(b, 8, 3);
    put32(b, 12, format.MH_EXECUTE);
    put32(b, 16, 1);
    put32(b, 20, 72 + nsect * 80);
    put32(b, 32, format.LC_SEGMENT_64);
    put32(b, 36, 72 + nsect * 80);
    puts(b, 40, "__DATA");
    put64(b, 56, BASE);
    put64(b, 64, u64(SIZE));
    put64(b, 72, 0);
    put64(b, 80, u64(SIZE));
    put32(b, 88, 3);
    put32(b, 92, 3);
    put32(b, 96, nsect);
    section(b, 0, "__objc_classlist", CLASSLIST, 8);
    section(b, 1, "__objc_catlist", CATLIST, 8);
    section(b, 2, "__objc_protolist", PROTOLIST, 8);
    section(b, 3, "__objc_selrefs", SELREFS, 16);
    section(b, 4, "__objc_imageinfo", IMAGEINFO, 8);
    section(b, 5, "__objc_nlclslist", CLASSLIST, 8);

    ptr(b, CLASSLIST, CLS);
    ptr(b, CATLIST, CAT);
    ptr(b, PROTOLIST, PROTO);
    ptr(b, SELREFS, STR + 0x70);        // "make"
    ptr(b, SELREFS + 8, STR + 0x80);    // "run:"
    put32(b, IMAGEINFO + 4, objc.INFO_HAS_CATEGORY_CLASS_PROPERTIES);

    // class Root (a root class) and its metaclass.
    ptr(b, CLS, META);
    ptr(b, CLS + 32, RO);
    ptr(b, META, META);
    ptr(b, META + 8, CLS);
    ptr(b, META + 32, META_RO);
    put32(b, RO, objc.RO_ROOT);
    put32(b, RO + 4, 8);
    put32(b, RO + 8, 16);
    ptr(b, RO + 24, STR);               // "Root"
    ptr(b, RO + 32, METHODS);
    ptr(b, RO + 40, PROTO_LIST);
    ptr(b, RO + 48, IVARS);
    ptr(b, RO + 64, PROPS);
    put32(b, META_RO, objc.RO_META | objc.RO_ROOT);
    put32(b, META_RO + 4, 40);
    put32(b, META_RO + 8, 40);
    ptr(b, META_RO + 24, STR);
    ptr(b, META_RO + 32, REL_METHODS);

    // Two absolute methods: -count, -setCount:.
    put32(b, METHODS, 24);
    put32(b, METHODS + 4, 2);
    ptr(b, METHODS + 8, STR + 0x10);
    ptr(b, METHODS + 16, STR + 0x30);
    ptr(b, METHODS + 24, CODE);
    ptr(b, METHODS + 32, STR + 0x20);
    ptr(b, METHODS + 40, STR + 0x40);
    ptr(b, METHODS + 48, CODE + 0x10);

    // One relative method: +make. Its name points at the first selector
    // reference; types and implementation are offsets from their fields.
    put32(b, REL_METHODS, 12 | objc.LIST_RELATIVE);
    put32(b, REL_METHODS + 4, 2);
    usize e = REL_METHODS + 8;
    put32(b, e, rel(e, SELREFS));
    put32(b, e + 4, rel(e + 4, STR + 0x50));
    put32(b, e + 8, rel(e + 8, CODE + 0x20));
    // +run:, with no implementation (offset 0). Both names lie before
    // the list (negative offsets), the types after it.
    e = REL_METHODS + 20;
    put32(b, e, rel(e, SELREFS + 8));
    put32(b, e + 4, rel(e + 4, STR + 0x60));

    // One ivar, _count at 8, and one property.
    put32(b, IVARS, 32);
    put32(b, IVARS + 4, 1);
    ptr(b, IVARS + 8, IVAR_OFFSET);
    ptr(b, IVARS + 16, STR + 0x90);
    ptr(b, IVARS + 24, STR + 0xa0);
    put32(b, IVARS + 32, 2);
    put32(b, IVARS + 36, 4);
    put32(b, IVAR_OFFSET, 8);
    put32(b, PROPS, 16);
    put32(b, PROPS + 4, 1);
    ptr(b, PROPS + 8, STR + 0x10);
    ptr(b, PROPS + 16, STR + 0xb0);

    // category Extra on Root, with the absolute list as its methods.
    ptr(b, CAT, STR + 0xc0);
    ptr(b, CAT + 8, CLS);
    ptr(b, CAT + 16, METHODS);
    ptr(b, CAT + 32, PROTO_LIST);

    // protocol Counting, its list holding it.
    ptr(b, PROTO + 8, STR + 0xd0);
    ptr(b, PROTO + 24, METHODS);
    put32(b, PROTO + 64, 96);
    put64(b, PROTO_LIST, 1);
    ptr(b, PROTO_LIST + 8, PROTO);

    puts(b, STR, "Root");
    puts(b, STR + 0x10, "count");
    puts(b, STR + 0x20, "setCount:");
    puts(b, STR + 0x30, "i16@0:8");
    puts(b, STR + 0x40, "v20@0:8i16");
    puts(b, STR + 0x50, "@16@0:8");
    puts(b, STR + 0x60, "v24@0:8@16");
    puts(b, STR + 0x70, "make");
    puts(b, STR + 0x80, "run:");
    puts(b, STR + 0x90, "_count");
    puts(b, STR + 0xa0, "i");
    puts(b, STR + 0xb0, "Ti,V_count");
    puts(b, STR + 0xc0, "Extra");
    puts(b, STR + 0xd0, "Counting");
}

bool contains(str s, str part) {
    if (part.len > s.len) return false;
    for (usize i = 0; i + part.len <= s.len; i++) {
        if (text.equals(s.sub(i, i + part.len), part)) return true;
    }
    return false;
}

parse.Image image_of(slice<const u8> f) { return parse.image(f, 0, u64(f.len)).unwrap(); }

str name_at(const objc.Reader& r, u64 a) {
    if (r->string(a, "test") is ok(s)) return s;
    return "<error>";
}

void test_reader() {
    u8[SIZE] buf = {};
    slice<u8> b = &mut buf;
    build(b);
    slice<const u8> f = &buf;
    parse.Image im = image_of(f);
    check.that(objc.has_metadata(f, &im), "has_metadata");
    auto rr = objc.Reader.open(f, &im);
    if (rr.as_ref() is err(e)) {
        check.str_eq(e->message(), "", "open the built image");
        return;
    }
    objc.Reader r = rr.unwrap();
    check.that(r.nfixups == 0, "no fixups");
    check.that(r.has_info && r.info_version == 0 && r.info_flags == objc.INFO_HAS_CATEGORY_CLASS_PROPERTIES, "image info");
    check.that(r.count(objc.CLASSLIST) == 1 && r.count(objc.SELREFS) == 2 && r.count(objc.NLCLSLIST) == 1, "list counts");
    check.that(r.count(objc.CLASSREFS) == 0 && r.count(objc.IMAGEINFO) == 0, "absent and non-list sections count 0");

    objc.Ptr p = r.entry(objc.CLASSLIST, 0).unwrap();
    check.that(p.kind == objc.PtrKind.Local && p.addr == BASE + u64(CLS), "class list entry");
    objc.Class c = r.class_at(p.addr).unwrap();
    check.that(c.isa.kind == objc.PtrKind.Local && c.isa.addr == BASE + u64(META), "isa");
    check.that(c.superclass.kind == objc.PtrKind.Null, "root class has no superclass");
    check.that(c.data == BASE + u64(RO) && c.data_bits == 0, "data");
    objc.Ro ro = r.ro_at(c.data).unwrap();
    check.str_eq(name_at(&r, ro.name), "Root", "class name");
    check.that(ro.flags == objc.RO_ROOT && ro.instance_start == 8 && ro.instance_size == 16, "class_ro_t fields");
    check.str_eq(r.class_name(&p).unwrap(), "Root", "class_name");

    objc.List l = r.method_list(ro.methods).unwrap();
    check.that(!objc.relative(&l) && l.count == 2 && l.entsize == 24, "absolute method list");
    objc.Method m = r.method(&l, 1).unwrap();
    check.str_eq(name_at(&r, m.name), "setCount:", "absolute method name");
    check.str_eq(name_at(&r, m.types), "v20@0:8i16", "absolute method types");
    check.that(m.imp.kind == objc.PtrKind.Local && m.imp.addr == BASE + u64(CODE + 0x10), "absolute method imp");
    check.that(r.method(&l, 2).is_err(), "method past the count");

    objc.Class mc = r.class_at(c.isa.addr).unwrap();
    objc.Ro mro = r.ro_at(mc.data).unwrap();
    check.that((mro.flags & objc.RO_META) != 0, "metaclass flag");
    objc.List rl = r.method_list(mro.methods).unwrap();
    check.that(objc.relative(&rl) && rl.count == 2 && rl.entsize == 12, "relative method list");
    objc.Method rm = r.method(&rl, 0).unwrap();
    check.str_eq(name_at(&r, rm.name), "make", "relative name through the selector reference");
    check.str_eq(name_at(&r, rm.types), "@16@0:8", "relative types");
    check.that(rm.imp.kind == objc.PtrKind.Local && rm.imp.addr == BASE + u64(CODE + 0x20), "relative imp");
    objc.Method rm2 = r.method(&rl, 1).unwrap();
    check.str_eq(name_at(&r, rm2.name), "run:", "relative name, backward offset");
    check.that(rm2.imp.kind == objc.PtrKind.Null, "relative method without implementation");

    objc.List il = r.ivar_list(ro.ivars).unwrap();
    objc.Ivar v = r.ivar(&il, 0).unwrap();
    check.str_eq(name_at(&r, v.name), "_count", "ivar name");
    check.str_eq(name_at(&r, v.type), "i", "ivar type");
    check.that(v.offset == 8 && v.size == 4 && v.alignment == 2, "ivar offset, size and alignment");
    objc.List pl = r.property_list(ro.properties).unwrap();
    objc.Property pp = r.property(&pl, 0).unwrap();
    check.str_eq(name_at(&r, pp.name), "count", "property name");
    check.str_eq(name_at(&r, pp.attributes), "Ti,V_count", "property attributes");

    check.that(r.protocol_count(ro.protocols).unwrap() == 1, "protocol list count");
    objc.Ptr pe = r.protocol_entry(ro.protocols, 0).unwrap();
    check.str_eq(r.protocol_name(&pe).unwrap(), "Counting", "protocol name");
    objc.Protocol pr = r.protocol_at(pe.addr).unwrap();
    check.that(pr.size == 96 && pr.instance_methods == BASE + u64(METHODS) && pr.class_properties == 0, "protocol fields");

    objc.Category cat = r.category_at(r.entry(objc.CATLIST, 0).unwrap().addr).unwrap();
    check.str_eq(name_at(&r, cat.name), "Extra", "category name");
    check.str_eq(r.class_name(&cat.cls).unwrap(), "Root", "category class");
    check.that(cat.instance_methods == BASE + u64(METHODS) && cat.class_methods == 0, "category lists");
}

// Opens a damaged copy and expects an error of kind k whose message
// contains part (from open or from reading the class and its lists).
void expect_error(slice<u8> b, error.Kind k, str part, str what) {
    slice<const u8> f = b;
    parse.Image im = image_of(f);
    auto rr = objc.Reader.open(f, &im);
    if (rr.as_ref() is err(e)) {
        check.that(e->kind == k && contains(e->message(), part), what);
        if (e->kind != k || !contains(e->message(), part)) check.str_eq(e->message(), part, what);
        return;
    }
    objc.Reader r = rr.unwrap();
    optional<error.Error> got = none;
    auto cr = r.class_at(r.entry(objc.CLASSLIST, 0).unwrap().addr);
    if (cr is ok(c)) {
        auto ro = r.ro_at(c.data);
        if (ro is ok(x)) {
            auto ml = r.method_list(x.methods);
            if (ml is ok(l)) {
                for (u32 i = 0; i < l.count; i++) {
                    if (r.method(&l, i) is err(e)) { got = some(e); break; }
                }
            }
            if (ml is err(e)) got = some(e);
            if (got.is_none()) {
                auto il = r.ivar_list(x.ivars);
                if (il is ok(l)) { if (r.ivar(&l, 0) is err(e)) got = some(e); }
                if (il is err(e)) got = some(e);
            }
        }
        if (ro is err(e)) got = some(e);
        if (got.is_none()) {
            auto mc = r.class_at(c.isa.addr);
            if (mc is ok(m)) {
                auto mro = r.ro_at(m.data);
                if (mro is ok(x)) {
                    auto ml = r.method_list(x.methods);
                    if (ml is ok(l)) {
                        for (u32 i = 0; i < l.count; i++) {
                            if (r.method(&l, i) is err(e)) { got = some(e); break; }
                        }
                    }
                    if (ml is err(e)) got = some(e);
                }
            }
        }
    }
    if (cr is err(e)) got = some(e);
    if (got.is_none()) {
        auto pe = r.entry(objc.PROTOLIST, 0);
        if (pe is ok(p)) { if (r.protocol_at(p.addr) is err(e)) got = some(e); }
    }
    if (got is some(e)) {
        bool good = e.kind == k && contains(e.message(), part);
        check.that(good, what);
        if (!good) check.str_eq(e.message(), part, what);
    } else {
        check.that(false, what);
    }
}

void test_malformed() {
    u8[SIZE] buf = {};
    slice<u8> b = &mut buf;

    build(b);
    put32(b, METHODS + 4, 1000);
    expect_error(b, error.Kind.Invalid, "runs past the end", "method count past the segment");

    build(b);
    put64(b, RO + 24, BASE + 0x100000);
    expect_error(b, error.Kind.Invalid, "lies outside the file's segments", "class name outside the image");

    build(b);
    for (usize i = SIZE - 16; i < SIZE; i++) b[i] = 'x';
    ptr(b, RO + 24, SIZE - 16);
    expect_error(b, error.Kind.Invalid, "not NUL-terminated", "unterminated class name");

    build(b);
    put32(b, METHODS, 16);
    expect_error(b, error.Kind.Invalid, "entry size 16 is less than 24", "absolute entries too small");

    build(b);
    put32(b, REL_METHODS, 8 | objc.LIST_RELATIVE);
    expect_error(b, error.Kind.Invalid, "entry size 8 is less than 12", "relative entries too small");

    build(b);
    put32(b, METHODS, 24 | 0x40000000);
    expect_error(b, error.Kind.Unsupported, "has flags 0x40000000", "method list flags of a loaded image");

    build(b);
    put32(b, REL_METHODS + 8, 0x40000000);
    expect_error(b, error.Kind.Invalid, "lies outside", "relative name offset out of the image");

    build(b);
    put32(b, RO + 4, 32);
    expect_error(b, error.Kind.Invalid, "instance start 32 is past instance size 16", "instance start past size");

    build(b);
    put64(b, CLS + 32, 0);
    expect_error(b, error.Kind.Invalid, "has no data", "class without data");

    build(b);
    put64(b, METHODS + 8, 0);
    expect_error(b, error.Kind.Invalid, "has no name", "method without a name");

    build(b);
    put32(b, IVARS + 32, 200);
    expect_error(b, error.Kind.Invalid, "alignment 2^200", "ivar alignment");

    build(b);
    put32(b, PROTO + 64, 40);
    expect_error(b, error.Kind.Invalid, "has size 40, less than 72", "protocol too small");

    build(b);
    section(b, 5, "__objc_classlist", CLASSLIST, 8);
    expect_error(b, error.Kind.Invalid, "__objc_classlist appears twice", "duplicate section");

    build(b);
    section(b, 0, "__objc_classlist", CLASSLIST, 12);
    expect_error(b, error.Kind.Invalid, "not a multiple of 8", "list size");

    build(b);
    section(b, 4, "__objc_imageinfo", IMAGEINFO, 4);
    expect_error(b, error.Kind.Invalid, "less than 8", "image info too small");

    build(b);
    section(b, 0, "__objc_classlist", SIZE - 8, 16);
    expect_error(b, error.Kind.Invalid, "runs past the end", "list section past the segment");

    build(b);
    puts(b, 40, "__OBJC");
    expect_error(b, error.Kind.Unsupported, "old Objective-C runtime", "the old runtime's segment");
}

int main(void) {
    test_reader();
    test_malformed();
    return check.finish("test_objc");
}
