// Unit tests of emulator.cocoa.nibcoder (docs/APPKIT.md A9c1, AD-13):
// nibs written byte by byte (tests/support/nibwrite.nc) decoded through
// test classes whose -initWithCoder: reads their keys; the nib's own
// entries (the root, File's Owner, the Application placeholder, custom
// objects, class swappers, connectors); every refusal: classes that are
// not there, keys not read, wrong types, collections holding themselves,
// unreadable files.
@mode(controlled) module test_nibcoder;
import std.heap.{Heap};
import std.io;
import alloc.vec.{Vec};
import emulator.cocoa.nibcoder;
import emulator.cocoa.nscolor;
import emulator.cocoa.view;
import emulator.graphics.geometry;
import emulator.libraries.frameworks;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.set;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.tests.support.check;
import emulator.tests.support.nibwrite as nw;
import emulator.tests.support.nibwrite.{W, w_new, key, class, v_int, v_bool, v_double, v_float, v_data, v_nil, v_ref, finish};

// ---- the test classes --------------------------------------------------------------------------

// QThing: +8 title, +16 child, +24 count, +32 ratio (f64 bits), +40 flag,
// +48 frame (32 bytes), +80 has "missing", +88 the coder's class, +96 the
// float, +104 data length, +112 int64.
static u64 THING = 0;
static u64 SUB = 0;
static u64 PLAIN = 0;
static u64 ODD = 0;
static u64 INITS = 0;
u64 thing() { unsafe { return THING; } }
u64 sub() { unsafe { return SUB; } }
u64 plain() { unsafe { return PLAIN; } }
u64 cls_named(str n) {
    buf.Buf b = buf.make();
    buf.text(&mut b, n);
    buf.byte(&mut b, 0);
    u64 c = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    return c;
}

u64 cf(str s) { return string.from_str(s); }
u64 sel(str s) { return fbase.sel(s); }

extern "C" f64 stub_ret_double(u64 o, u64 s, u64 a) { return 0.0; }
extern "C" f32 stub_ret_float(u64 o, u64 s, u64 a) { return f32(0.0); }
extern "C" geometry.Rect stub_ret_rect(u64 o, u64 s, u64 a) { return geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}}; }
f64 send_double(u64 o, str s, u64 a) {
    @callconv(c) f64 fn(u64, u64, u64) f = stub_ret_double;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl, a);
    }
}
f32 send_float(u64 o, str s, u64 a) {
    @callconv(c) f32 fn(u64, u64, u64) f = stub_ret_float;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl, a);
    }
}
geometry.Rect send_rect(u64 o, str s, u64 a) {
    @callconv(c) geometry.Rect fn(u64, u64, u64) f = stub_ret_rect;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl, a);
    }
}
// [o s:key] with key a CF string made from k.
u64 with_key(u64 o, str s, str k) {
    u64 kk = cf(k);
    u64 r = dispatch.send1(o, sel(s), kk);
    object.release(kk);
    return r;
}

extern "C" u64 t_thing_init(u64 t, u64 cmd, u64 c) {
    unsafe { INITS++; }
    u64 title = with_key(c, "decodeObjectForKey:", "title");
    if (title != 0) fbase.retain(title);
    classes.wr(t + 8, title);
    u64 child = with_key(c, "decodeObjectForKey:", "child");
    // The child may be the object itself (a cycle): not retained.
    if (child != 0 && child != t) fbase.retain(child);
    classes.wr(t + 16, child);
    u64 lo = with_key(c, "decodeIntForKey:", "count") & 0xffffffff;
    classes.wr(t + 24, lo >= 0x80000000 ? lo | 0xffffffff00000000 : lo);
    u64 rk = cf("ratio");
    classes.wr(t + 32, bitcast::<u64>(send_double(c, "decodeDoubleForKey:", rk)));
    object.release(rk);
    classes.wr(t + 40, with_key(c, "decodeBoolForKey:", "flag") & 0xff);
    u64 fk = cf("frame");
    geometry.Rect r = send_rect(c, "decodeRectForKey:", fk);
    object.release(fk);
    classes.wr(t + 48, bitcast::<u64>(r.origin.x));
    classes.wr(t + 56, bitcast::<u64>(r.origin.y));
    classes.wr(t + 64, bitcast::<u64>(r.size.width));
    classes.wr(t + 72, bitcast::<u64>(r.size.height));
    classes.wr(t + 80, with_key(c, "containsValueForKey:", "missing") & 0xff);
    classes.wr(t + 88, classes.isa(c));
    u64 qk = cf("float");
    classes.wr(t + 96, bitcast::<u64>(f64(send_float(c, "decodeFloatForKey:", qk))));
    object.release(qk);
    u64 len = 0;
    u64 bk = cf("bytes");
    u64 p = dispatch.send2(c, sel("decodeBytesForKey:returnedLength:"), bk, u64(usize(addr(&mut len))));
    object.release(bk);
    classes.wr(t + 104, p != 0 ? len : 0xffff);
    classes.wr(t + 112, with_key(c, "decodeInt64ForKey:", "big"));
    return t;
}
extern "C" void t_thing_dealloc(u64 t, u64 cmd) {
    if (classes.rd(t + 8) != 0) fbase.release(classes.rd(t + 8));
    u64 child = classes.rd(t + 16);
    if (child != 0 && child != t) fbase.release(child);
    nsobject.dispose(t);
}
// QOdd's -initWithCoder: asks for keys with the wrong types, chosen by
// its "mode" key: 1 a boolean that is a string, 2 an int that does not
// fit, 3 an object of an unexpected class, 4 bytes that are a number,
// 5 nil from -initWithCoder:.
extern "C" u64 t_odd_init(u64 t, u64 cmd, u64 c) {
    i64 mode = i64(with_key(c, "decodeIntegerForKey:", "mode"));
    if (mode == 1) u64 x = with_key(c, "decodeBoolForKey:", "v");
    if (mode == 2) u64 x = with_key(c, "decodeIntForKey:", "v");
    if (mode == 3) {
        u64 kk = cf("v");
        u64 x = dispatch.send2(c, sel("decodeObjectOfClass:forKey:"), fbase.cls(fbase.NSNUMBER), kk);
        object.release(kk);
    }
    if (mode == 4) {
        u64 kk = cf("v");
        u64 x = dispatch.send2(c, sel("decodeBytesForKey:returnedLength:"), kk, 0);
        object.release(kk);
    }
    if (mode == 5) {
        nsobject.dispose(t);
        return 0;
    }
    return t;
}
extern "C" u64 t_plain_init(u64 t, u64 cmd) {
    classes.wr(t + 8, 77);
    return t;
}

void define_classes() {
    classes.LOCK.lock();
    u64 root = nsobject.class_object();
    u64 th = fbase.define("QThing", root, 0, 128);
    u64 sb = fbase.define("QSub", th, 0, 128);
    u64 pl = fbase.define("QPlain", root, 0, 16);
    u64 od = fbase.define("QOdd", root, 0, 16);
    fbase.define("QOther", root, 0, 16);
    fbase.im(th, "initWithCoder:", "@24@0:8@16", base.fn_addr(t_thing_init));
    fbase.im(th, "dealloc", "v16@0:8", base.fn_addr(t_thing_dealloc));
    fbase.im(pl, "init", "@16@0:8", base.fn_addr(t_plain_init));
    fbase.im(od, "initWithCoder:", "@24@0:8@16", base.fn_addr(t_odd_init));
    classes.LOCK.unlock();
    unsafe {
        THING = th;
        SUB = sb;
        PLAIN = pl;
        ODD = od;
    }
}

// ---- nibs ------------------------------------------------------------------------------------

// The nib's frame: #0 NSObject { IB.objectdata #1, IB.systemFontUpdateVersion },
// #1 NSIBObjectData { NSRoot #2, NSObjectsKeys #3, NSObjectsValues #4,
// NSConnections #5, NSVisibleWindows #6, NSOidsKeys #3, NSOidsValues #4 },
// #2 the owner (NSCustomObject QOwner), #3 [#7], #4 [#2], #5 the
// connections, #6 an empty set, #7 the object under test; the rest
// follows. damage: 0 none; 1 NSIBObjectData without NSRoot; 2 a root
// without IB.objectdata; 3 an extra NSIBObjectData key.
struct Frame {
    W w;
    u32 c_obj;
    u32 c_data;
    u32 c_custom;
    u32 c_arr;
    u32 c_marr;
    u32 c_mset;
    u32 k_objdata;
    u32 k_font;
    u32 k_root;
    u32 k_keys;
    u32 k_vals;
    u32 k_conns;
    u32 k_vis;
    u32 k_oidk;
    u32 k_oidv;
    u32 k_name;
    u32 k_elem;
    u32 k_inl;
}
Frame frame_new() {
    W w = w_new();
    Frame f = Frame{w, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    f.c_obj = class(&mut f.w, "NSObject");
    f.c_data = class(&mut f.w, "NSIBObjectData");
    f.c_custom = class(&mut f.w, "NSCustomObject");
    f.c_arr = class(&mut f.w, "NSArray");
    f.c_marr = class(&mut f.w, "NSMutableArray");
    f.c_mset = class(&mut f.w, "NSMutableSet");
    f.k_objdata = key(&mut f.w, "IB.objectdata");
    f.k_font = key(&mut f.w, "IB.systemFontUpdateVersion");
    f.k_root = key(&mut f.w, "NSRoot");
    f.k_keys = key(&mut f.w, "NSObjectsKeys");
    f.k_vals = key(&mut f.w, "NSObjectsValues");
    f.k_conns = key(&mut f.w, "NSConnections");
    f.k_vis = key(&mut f.w, "NSVisibleWindows");
    f.k_oidk = key(&mut f.w, "NSOidsKeys");
    f.k_oidv = key(&mut f.w, "NSOidsValues");
    f.k_name = key(&mut f.w, "NSClassName");
    f.k_elem = key(&mut f.w, "UINibEncoderEmptyKey");
    f.k_inl = key(&mut f.w, "NSInlinedValue");
    return f;
}
u32 string_class(Frame& f) { return class(&mut f->w, "NSString"); }
// An NSString object (#next) with text s, in the next object slot.
void nsstring(Frame& f, u32 cs, u32 kb, str s) {
    nw.object(&mut f->w, cs, 1);
    v_data(&mut f->w, kb, s);
}
// The frame's objects #0–#6; conns: the elements of #5 (object numbers).
void head(Frame& f, u32 damage) {
    nw.object(&mut f->w, f->c_obj, damage == 2 ? 1 : 2);
    if (damage != 2) v_ref(&mut f->w, f->k_objdata, 1);
    v_int(&mut f->w, f->k_font, 1);
    nw.object(&mut f->w, f->c_data, damage == 1 ? 6 : (damage == 3 ? 8 : 7));
    if (damage != 1) v_ref(&mut f->w, f->k_root, 2);
    v_ref(&mut f->w, f->k_keys, 3);
    v_ref(&mut f->w, f->k_vals, 4);
    v_ref(&mut f->w, f->k_conns, 5);
    v_ref(&mut f->w, f->k_vis, 6);
    v_ref(&mut f->w, f->k_oidk, 3);
    v_ref(&mut f->w, f->k_oidv, 4);
    if (damage == 3) {
        u32 stray = key(&mut f->w, "NSStrayKey");
        v_int(&mut f->w, stray, 1);
    }
}

// QThing's keys.
struct TK { u32 title; u32 child; u32 count; u32 ratio; u32 flag; u32 frame; u32 extra; u32 flt; u32 bytes; u32 big; }
TK thing_keys(Frame& f) {
    return TK{key(&mut f->w, "title"), key(&mut f->w, "child"), key(&mut f->w, "count"), key(&mut f->w, "ratio"),
              key(&mut f->w, "flag"), key(&mut f->w, "frame"), key(&mut f->w, "extra"), key(&mut f->w, "float"),
              key(&mut f->w, "bytes"), key(&mut f->w, "big")};
}

u64 decode_bytes(const Vec<u8, Heap>& v, u64 owner, u64& why) {
    unsafe { return nibcoder.decode(u64(usize(addr(v->as_slice().as_ptr()))), u64(v->len()), owner, why); }
}
bool why_is(u64 why, str want) {
    if (why == 0) return false;
    buf.Buf b = buf.make();
    string.utf8(why, &mut b);
    str got = buf.view(&b);
    bool r = got.len == want.len;
    for (usize i = 0; r && i < want.len; i++) r = got[i] == want[i];
    if (!r) io.println("      got '{}', want '{}'", got, want);
    buf.release(&mut b);
    return r;
}
u64 string_of(str s) { return string.from_str(s); }
bool text_is(u64 o, str t) {
    if (o == 0 || base.type_of(o) != base.TYPE_STRING) return false;
    u64 x = string.from_str(t);
    bool r = string.equal(o, x);
    object.release(x);
    return r;
}

// The main sample: the owner, a QThing #7 with every kind of key, its
// title #8 (an NSString), its child #9 (a QThing whose child is itself),
// an NSMutableArray #10 [#7, #9] (the connections hold an outlet #11
// and an action #12 and the Application placeholder is #13), a
// dictionary #14 { "a": 1 } in the child's title.
Vec<u8, Heap> sample() {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_thing = class(&mut f.w, "QThing");
    u32 c_out = class(&mut f.w, "NSNibOutletConnector");
    u32 c_act = class(&mut f.w, "NSNibControlConnector");
    u32 c_dict = class(&mut f.w, "NSDictionary");
    TK t = thing_keys(&mut f);
    u32 ksrc = key(&mut f.w, "NSSource");
    u32 kdst = key(&mut f.w, "NSDestination");
    u32 klab = key(&mut f.w, "NSLabel");
    u32 ksel = key(&mut f.w, "NSChildControllerCreationSelectorName");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);                // #2 File's Owner
    v_ref(&mut f.w, f.k_name, 15);
    nw.object(&mut f.w, f.c_arr, 3);                   // #3 [#7, #13]
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 13);
    nw.object(&mut f.w, f.c_arr, 3);                   // #4 [#2, #2]
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 2);
    nw.object(&mut f.w, f.c_marr, 3);                  // #5 the connections
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 11);
    v_ref(&mut f.w, f.k_elem, 12);
    nw.object(&mut f.w, f.c_mset, 1);                  // #6 no visible windows
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, c_thing, 9);                   // #7
    v_ref(&mut f.w, t.title, 8);
    v_ref(&mut f.w, t.child, 9);
    v_int(&mut f.w, t.count, -40000);
    v_double(&mut f.w, t.ratio, 2.5);
    v_bool(&mut f.w, t.flag, true);
    v_ref(&mut f.w, t.frame, 16);
    v_float(&mut f.w, t.flt, f32(0.75));
    v_data(&mut f.w, t.bytes, "abc");
    v_int(&mut f.w, t.big, 5000000000);
    nsstring(&mut f, cs, kb, "Hello");             // #8
    nw.object(&mut f.w, c_thing, 3);                   // #9
    v_ref(&mut f.w, t.title, 14);
    v_ref(&mut f.w, t.child, 9);
    v_int(&mut f.w, t.count, 3);
    nw.object(&mut f.w, f.c_marr, 3);                  // #10 (not referenced)
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 9);
    nw.object(&mut f.w, c_out, 4);                     // #11 owner.thing = #7
    v_ref(&mut f.w, ksrc, 2);
    v_ref(&mut f.w, kdst, 7);
    v_ref(&mut f.w, klab, 17);
    v_nil(&mut f.w, ksel);
    nw.object(&mut f.w, c_act, 2);                     // #12 #9 -> first responder go:
    v_ref(&mut f.w, ksrc, 9);
    v_ref(&mut f.w, klab, 18);
    nw.object(&mut f.w, f.c_custom, 1);                // #13 the Application
    v_ref(&mut f.w, f.k_name, 19);
    nw.object(&mut f.w, c_dict, 3);                    // #14 { "a": 1 }
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 20);
    v_int(&mut f.w, f.k_elem, 1);
    nsstring(&mut f, cs, kb, "QOwner");            // #15
    nsstring(&mut f, cs, kb, "{{1, 2}, {30, 40}}"); // #16
    nsstring(&mut f, cs, kb, "thing");             // #17
    nsstring(&mut f, cs, kb, "go:");               // #18
    nsstring(&mut f, cs, kb, "NSApplication");     // #19
    nsstring(&mut f, cs, kb, "a");                 // #20
    return finish(&f.w);
}

void sample_tests() {
    // The shared application exists before nibs are loaded, as in a
    // program.
    u64 shared = fbase.send0(cls_named("NSApplication"), sel("sharedApplication"));
    Vec<u8, Heap> v = sample();
    u64 owner = nsobject.create(plain(), 0);
    u64 why = 0;
    unsafe { INITS = 0; }
    u64 r = decode_bytes(&v, owner, &mut why);
    check.that(r != 0 && why == 0, "the sample decodes");
    if (r == 0) {
        if (why != 0) bool x = why_is(why, "");
        return;
    }
    check.that(nibcoder.data_root(r) == owner, "the root is the owner given");
    u64 objs = nibcoder.data_objects(r);
    check.that(objs != 0 && array.count(objs) == 2, "two objects");
    u64 t = array.value(objs, 0);
    check.that(classes.isa(t) == thing(), "the object is a QThing");
    u64 app = array.value(objs, 1);
    check.that(app != 0 && app == shared, "the Application placeholder is the shared application");
    check.that(text_is(classes.rd(t + 8), "Hello"), "an NSString object's text");
    check.that(base.int64(classes.rd(t + 24)) == -40000, "decodeIntForKey:");
    check.that(bitcast::<f64>(classes.rd(t + 32)) == 2.5, "decodeDoubleForKey:");
    check.that(classes.rd(t + 40) == 1, "decodeBoolForKey:");
    check.that(bitcast::<f64>(classes.rd(t + 48)) == 1.0 && bitcast::<f64>(classes.rd(t + 56)) == 2.0 &&
               bitcast::<f64>(classes.rd(t + 64)) == 30.0 && bitcast::<f64>(classes.rd(t + 72)) == 40.0, "decodeRectForKey:");
    check.that(classes.rd(t + 80) == 0, "containsValueForKey: of a key that is not there");
    check.that(classes.superclass(classes.rd(t + 88)) == fbase.cls(fbase.NSCODER), "the coder is an NSCoder");
    check.that(bitcast::<f64>(classes.rd(t + 96)) == 0.75, "decodeFloatForKey: of a 32-bit float");
    check.that(classes.rd(t + 104) == 3, "decodeBytesForKey:returnedLength:");
    check.that(base.int64(classes.rd(t + 112)) == 5000000000, "decodeInt64ForKey:");
    u64 child = classes.rd(t + 16);
    check.that(child != 0 && classes.isa(child) == thing() && classes.rd(child + 16) == child, "a child referring to itself");
    u64 ct = classes.rd(child + 8);
    check.that(ct != 0 && base.type_of(ct) == base.TYPE_DICTIONARY && dictionary_value_is_one(ct), "a dictionary: key, value");
    check.that(classes.rd(child + 40) == 0 && base.int64(classes.rd(child + 24)) == 3, "absent keys read as 0");
    unsafe { check.that(INITS == 2, "each object made once"); }
    u64 cs = nibcoder.data_connections(r);
    check.that(cs != 0 && array.count(cs) == 2, "two connections");
    u64 out = array.value(cs, 0);
    u64 act = array.value(cs, 1);
    check.that(nibcoder.connection_kind(out) == nibcoder.OUTLET && nibcoder.connection_source(out) == owner &&
               nibcoder.connection_destination(out) == t && text_is(nibcoder.connection_label(out), "thing"), "an outlet");
    check.that(nibcoder.connection_kind(act) == nibcoder.ACTION && nibcoder.connection_source(act) == child &&
               nibcoder.connection_destination(act) == 0 && text_is(nibcoder.connection_label(act), "go:"),
               "an action to the first responder");
    u64 parents = nibcoder.data_parents(r);
    check.that(array.value(parents, 0) == owner && array.value(parents, 1) == owner, "the objects' parents");
    u64 vis = nibcoder.data_visible_windows(r);
    check.that(vis != 0 && base.type_of(vis) == base.TYPE_SET && set.count(vis) == 0, "no visible windows");
    fbase.release(r);
    fbase.release(owner);
}
bool dictionary_value_is_one(u64 d) {
    u64 k = string.from_str("a");
    u64 v = dictionary.quasar_CFDictionaryGetValue(d, k);
    object.release(k);
    return v != 0 && base.type_of(v) == base.TYPE_NUMBER && number.int_value(v) == 1;
}

// ---- refusals ---------------------------------------------------------------------------------

// One object under test at #7 (variant v), the frame's #0–#6 around it
// (no connections unless the variant has them); what follows #7 is the
// variant's.
Vec<u8, Heap> single(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_thing = class(&mut f.w, "QThing");
    u32 c_swap = class(&mut f.w, "NSClassSwapper");
    u32 c_odd = class(&mut f.w, "QOdd");
    u32 c_nope = class(&mut f.w, "QNope");
    u32 c_plain = class(&mut f.w, "QPlain");
    u32 c_mstr = class(&mut f.w, "NSMutableString");
    TK t = thing_keys(&mut f);
    u32 korig = key(&mut f.w, "NSOriginalClassName");
    u32 kmode = key(&mut f.w, "mode");
    u32 kv = key(&mut f.w, "v");
    u32 kstr = key(&mut f.w, "NS.string");
    head(&mut f, v == 3 ? 1 : (v == 4 ? 2 : (v == 5 ? 3 : 0)));
    nw.object(&mut f.w, f.c_custom, 1);                // #2
    v_ref(&mut f.w, f.k_name, 8);
    nw.object(&mut f.w, f.c_arr, 2);                   // #3 [#7]
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_arr, 2);                   // #4 [#2]
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    if (v == 23) {
        nw.object(&mut f.w, f.c_marr, 2);              // #5 [#7]: not a connector
        v_bool(&mut f.w, f.k_inl, true);
        v_ref(&mut f.w, f.k_elem, 7);
    } else {
        nw.object(&mut f.w, f.c_marr, 1);              // #5 []
        v_bool(&mut f.w, f.k_inl, true);
    }
    nw.object(&mut f.w, f.c_mset, 1);                  // #6
    v_bool(&mut f.w, f.k_inl, true);
    // #7 and #9..; #8 is the owner's class name.
    if (v == 1) {
        nw.object(&mut f.w, c_nope, 1);
        v_int(&mut f.w, t.count, 1);
    } else if (v == 2) {
        nw.object(&mut f.w, c_thing, 2);
        v_int(&mut f.w, t.count, 1);
        v_int(&mut f.w, t.extra, 1);
    } else if (v == 3 || v == 4 || v == 5) {
        nw.object(&mut f.w, c_thing, 1);
        v_int(&mut f.w, t.count, 1);
    } else if (v >= 6 && v <= 9) {
        nw.object(&mut f.w, c_swap, 3);
        v_ref(&mut f.w, f.k_name, 9);
        v_ref(&mut f.w, korig, 10);
        v_int(&mut f.w, t.count, 6);
    } else if (v == 10 || v == 11) {
        nw.object(&mut f.w, f.c_custom, 1);
        v_ref(&mut f.w, f.k_name, 9);
    } else if (v >= 12 && v <= 16) {
        nw.object(&mut f.w, c_odd, v == 16 ? 1 : 2);
        v_int(&mut f.w, kmode, i64(v) - 11);
        if (v == 12) v_ref(&mut f.w, kv, 9);
        if (v == 13) v_int(&mut f.w, kv, 1099511627776);
        if (v == 14) v_ref(&mut f.w, kv, 9);
        if (v == 15) v_int(&mut f.w, kv, 5);
    } else if (v == 17) {
        nw.object(&mut f.w, c_thing, 1);
        v_ref(&mut f.w, t.title, 9);
    } else if (v == 18) {
        nw.object(&mut f.w, c_plain, 0);
    } else if (v == 21) {
        nw.object(&mut f.w, c_thing, 1);
        v_ref(&mut f.w, t.title, 9);
    } else if (v == 22) {
        nw.object(&mut f.w, c_thing, 1);
        v_ref(&mut f.w, t.child, 0);
    } else if (v == 23) {
        nw.object(&mut f.w, c_thing, 0);
    } else if (v == 24 || v == 25) {
        nw.object(&mut f.w, c_thing, 1);
        v_ref(&mut f.w, t.title, 9);
    }
    nsstring(&mut f, cs, kb, "QPlain");            // #8
    if (v == 6) nsstring(&mut f, cs, kb, "QSub");
    if (v == 7) nsstring(&mut f, cs, kb, "QNope");
    if (v == 8) nsstring(&mut f, cs, kb, "QOther");
    if (v == 9) nsstring(&mut f, cs, kb, "QSub");
    if (v >= 6 && v <= 8) nsstring(&mut f, cs, kb, "QThing");
    if (v == 9) nsstring(&mut f, cs, kb, "QNope");
    if (v == 10) nsstring(&mut f, cs, kb, "QPlain");
    if (v == 11) nsstring(&mut f, cs, kb, "QNope");
    if (v == 12 || v == 14) nsstring(&mut f, cs, kb, "text");
    if (v == 17) {
        nw.object(&mut f.w, f.c_marr, 2);              // #9 [#9]
        v_bool(&mut f.w, f.k_inl, true);
        v_ref(&mut f.w, f.k_elem, 9);
    }
    if (v == 21) {
        nw.object(&mut f.w, f.c_marr, 2);              // #9 [nil]
        v_bool(&mut f.w, f.k_inl, true);
        v_nil(&mut f.w, f.k_elem);
    }
    if (v == 24) {
        nw.object(&mut f.w, c_mstr, 1);                // #9 "mutable"
        v_data(&mut f.w, kb, "mutable");
    }
    if (v == 25) {
        nw.object(&mut f.w, c_mstr, 1);                // #9 without NS.string
        v_int(&mut f.w, kv, 1);
    }
    return finish(&f.w);
}

// Decodes variant v: the first object (+0, or 0) and the failure (+1 or 0).
u64 try_single(u32 v, u64& r, u64& why) {
    Vec<u8, Heap> b = single(v);
    *r = decode_bytes(&b, 0, why);
    if (*r == 0) return 0;
    u64 objs = nibcoder.data_objects(*r);
    return objs != 0 && array.count(objs) > 0 ? array.value(objs, 0) : 0;
}
void refused(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    u64 o = try_single(v, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
void refusal_tests() {
    refused(1, "class QNope is not available", "a class that is not there");
    refused(2, "class QThing: key extra is not read", "a key nothing reads");
    refused(3, "NSIBObjectData without its root", "no NSRoot");
    refused(4, "the nib's root has no NSIBObjectData (IB.objectdata)", "no IB.objectdata");
    refused(5, "class NSIBObjectData: key NSStrayKey is not read", "a key of the nib's own entry");
    refused(7, "class QNope (a subclass of QThing) is not available", "a class swapper's class not there");
    refused(8, "class QOther is not a subclass of QThing", "a class swapper's class of another kind");
    refused(9, "class QNope is not available", "a class swapper's original class not there");
    refused(11, "class QNope (a custom object) is not available", "a custom object's class not there");
    refused(12, "the value for key v is not a boolean", "a boolean that is a string");
    refused(13, "the value for key v does not fit the integer type", "an int that does not fit");
    refused(14, "the value for key v is of an unexpected class (__NSCFString)", "an object of another class");
    refused(15, "the value for key v is not bytes", "bytes that are a number");
    refused(16, "class QOdd: -initWithCoder: returned nil", "-initWithCoder: returning nil");
    refused(17, "a collection that contains itself", "a collection holding itself");
    refused(18, "class QPlain does not decode itself", "a class without -initWithCoder:");
    refused(21, "a collection holding nil", "a collection holding nil");
    refused(22, "a reference to the nib's root", "a reference to the root");
    refused(23, "NSConnections that are not all connectors", "connections that are not connectors");
    // (NIBArchive's reader refuses it; the coder's own check is for keyed
    // archives.)
    refused(25, "the nib cannot be read: a string object that is not one NS.bytes (at byte 50)", "a mutable string without its text");

    u64 r = 0;
    u64 why = 0;
    u64 o = try_single(6, &mut r, &mut why);
    check.that(r != 0 && o != 0 && classes.isa(o) == sub() && base.int64(classes.rd(o + 24)) == 6,
               "a class swapper: the subclass, decoded with the original's keys");
    if (r != 0) fbase.release(r);
    o = try_single(10, &mut r, &mut why);
    check.that(r != 0 && o != 0 && classes.isa(o) == plain() && classes.rd(o + 8) == 77, "a custom object made with -init");
    if (r != 0) fbase.release(r);
    o = try_single(24, &mut r, &mut why);
    u64 ms = o != 0 ? classes.rd(o + 8) : 0;
    check.that(r != 0 && text_is(ms, "mutable") && (base.flags(ms) & base.MUTABLE) != 0, "an NSMutableString object");
    if (r != 0) fbase.release(r);

    // Not a nib, and a nib cut short.
    Vec<u8, Heap> junk = Vec::<u8, Heap>.with(Heap.new());
    for (u32 i = 0; i < 64; i++) junk.push(0);
    u64 jr = decode_bytes(&junk, 0, &mut why);
    check.that(jr == 0 && why_is(why, "the nib cannot be read: expected a string (at byte 0)"),
               "bytes that are not a nib");
    if (why != 0) object.release(why);
    Vec<u8, Heap> full = sample();
    Vec<u8, Heap> cut = Vec::<u8, Heap>.with(Heap.new());
    for (usize i = 0; i + 1 < full.len(); i++) cut.push(*full.at(i));
    u64 cr = decode_bytes(&cut, 0, &mut why);
    check.that(cr == 0 && why != 0, "a nib cut short");
    if (why != 0) object.release(why);
}

// ---- AppKit's classes (A9c2) ------------------------------------------------------------------

static u64 CUSTOM = 0;
static u64 CUSTOM_INITS = 0;
static f64[4] CUSTOM_FRAME = {0.0, 0.0, 0.0, 0.0};
u64 custom() { unsafe { return CUSTOM; } }
extern "C" u64 t_custom_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    unsafe {
        CUSTOM_INITS++;
        CUSTOM_FRAME[0] = r.origin.x;
        CUSTOM_FRAME[1] = r.origin.y;
        CUSTOM_FRAME[2] = r.size.width;
        CUSTOM_FRAME[3] = r.size.height;
    }
    return view.quasar_NSView_initWithFrame(v, cmd, r);
}
void define_view_classes() {
    classes.LOCK.lock();
    u64 cv = fbase.define("QCustomView", view.view_class(), 0, 512);
    fbase.im(cv, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(t_custom_initWithFrame));
    classes.LOCK.unlock();
    unsafe { CUSTOM = cv; }
}

extern "C" geometry.Rect stub_rect0(u64 o, u64 s) { return geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}}; }
extern "C" f64 stub_d0(u64 o, u64 s) { return 0.0; }
extern "C" f32 stub_f_q(u64 o, u64 s, i64 a) { return f32(0.0); }
geometry.Rect frame_of(u64 o) {
    @callconv(c) geometry.Rect fn(u64, u64) f = stub_rect0;
    u64 sl = sel("frame");
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl);
    }
}
f64 d0(u64 o, str s) {
    @callconv(c) f64 fn(u64, u64) f = stub_d0;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl);
    }
}
f32 hugging(u64 o, i64 orientation) {
    @callconv(c) f32 fn(u64, u64, i64) f = stub_f_q;
    u64 sl = sel("contentHuggingPriorityForOrientation:");
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl, orientation);
    }
}
bool frame_is(u64 o, f64 x, f64 y, f64 w, f64 h) {
    geometry.Rect r = frame_of(o);
    return r.origin.x == x && r.origin.y == y && r.size.width == w && r.size.height == h;
}
u64 m0(u64 o, str s) { return dispatch.send0(o, sel(s)); }
bool rgba_is(u64 c, f64 r, f64 g, f64 b, f64 a) {
    return c != 0 && d0(c, "redComponent") == r && d0(c, "greenComponent") == g && d0(c, "blueComponent") == b && d0(c, "alphaComponent") == a;
}

// The AppKit variants: #7 the object under test, #8 the owner's class
// name, the variant's objects from #9.
Vec<u8, Heap> appkit(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_view = class(&mut f.w, "NSView");
    u32 c_cview = class(&mut f.w, "NSCustomView");
    u32 c_color = class(&mut f.w, "NSColor");
    u32 c_font = class(&mut f.w, "NSFont");
    u32 c_res = class(&mut f.w, "NSCustomResource");
    u32 c_thing = class(&mut f.w, "QThing");
    TK t = thing_keys(&mut f);
    u32 kframe = key(&mut f.w, "NSFrame");
    u32 kfsize = key(&mut f.w, "NSFrameSize");
    u32 kflags = key(&mut f.w, "NSvFlags");
    u32 ksubs = key(&mut f.w, "NSSubviews");
    u32 ksuper = key(&mut f.w, "NSSuperview");
    u32 knext = key(&mut f.w, "NSNextKeyView");
    u32 knt = key(&mut f.w, "NSDoNotTranslateAutoresizingMask");
    u32 khug = key(&mut f.w, "NSHuggingPriority");
    u32 klayer = key(&mut f.w, "NSViewIsLayerTreeHost");
    u32 kclip = key(&mut f.w, "IBNSClipsToBounds");
    u32 ktouch = key(&mut f.w, "NSNibTouchBar");
    u32 kgl = key(&mut f.w, "NSViewWantsBestResolutionOpenGLSurface");
    u32 kresp = key(&mut f.w, "NSNextResponder");
    u32 kmargins = key(&mut f.w, "IBNSLayoutMarginsGuide");
    u32 kspace = key(&mut f.w, "NSColorSpace");
    u32 kcat = key(&mut f.w, "NSCatalogName");
    u32 kcname = key(&mut f.w, "NSColorName");
    u32 kcolor = key(&mut f.w, "NSColor");
    u32 krgb = key(&mut f.w, "NSRGB");
    u32 kwhite = key(&mut f.w, "NSWhite");
    u32 kcomp = key(&mut f.w, "NSComponents");
    u32 kexp = key(&mut f.w, "NSLinearExposure");
    u32 kfname = key(&mut f.w, "NSName");
    u32 kfsz = key(&mut f.w, "NSSize");
    u32 kff = key(&mut f.w, "NSfFlags");
    u32 krname = key(&mut f.w, "NSResourceName");
    u32 kdsize = key(&mut f.w, "IBDesignSize");
    u32 kweird = key(&mut f.w, "NSWeird");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);                // #2
    v_ref(&mut f.w, f.k_name, 8);
    nw.object(&mut f.w, f.c_arr, 2);                   // #3 [#7]
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_arr, 2);                   // #4 [#2]
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    nw.object(&mut f.w, f.c_marr, 1);                  // #5 []
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_mset, 1);                  // #6
    v_bool(&mut f.w, f.k_inl, true);
    if (v == 100) {
        nw.object(&mut f.w, c_view, 12);               // #7
        v_ref(&mut f.w, kframe, 11);
        v_int(&mut f.w, kflags, 2147483922);
        v_ref(&mut f.w, ksubs, 12);
        v_ref(&mut f.w, knext, 9);
        v_bool(&mut f.w, knt, true);
        v_ref(&mut f.w, khug, 13);
        v_bool(&mut f.w, klayer, true);
        v_int(&mut f.w, kclip, 0);
        v_nil(&mut f.w, ktouch);
        v_bool(&mut f.w, kgl, true);
        v_nil(&mut f.w, kresp);
        v_nil(&mut f.w, kmargins);
    } else if (v == 101) {
        nw.object(&mut f.w, c_view, 1);
        v_int(&mut f.w, kflags, 1024);
    } else if (v == 102) {
        nw.object(&mut f.w, c_view, 1);
        v_ref(&mut f.w, ksubs, 9);
    } else if (v == 103 || v == 104) {
        nw.object(&mut f.w, c_cview, 1);
        v_ref(&mut f.w, f.k_name, v == 103 ? 9 : 8);
    } else if (v == 105) {
        nw.object(&mut f.w, c_view, 1);
        v_int(&mut f.w, kweird, 1);
    } else if (v == 110 || v == 120) {
        nw.object(&mut f.w, f.c_arr, v == 110 ? 6 : 3);
        v_bool(&mut f.w, f.k_inl, true);
        for (u32 i = 9; i < (v == 110 ? 14 : 11); i++) v_ref(&mut f.w, f.k_elem, i);
    } else if (v == 111) {
        nw.object(&mut f.w, c_color, 1);
        v_int(&mut f.w, kspace, 2);
    } else if (v == 112) {
        nw.object(&mut f.w, c_color, 2);
        v_int(&mut f.w, kspace, 1);
        v_data(&mut f.w, krgb, "a b");
    } else if (v == 113) {
        nw.object(&mut f.w, c_color, 3);
        v_int(&mut f.w, kspace, 6);
        v_ref(&mut f.w, kcat, 9);
        v_ref(&mut f.w, kcname, 10);
    } else if (v == 130 || v == 131) {
        nw.object(&mut f.w, c_thing, 1);
        v_ref(&mut f.w, t.title, 9);
    }
    nsstring(&mut f, cs, kb, "QPlain");               // #8
    if (v == 100) {
        nw.object(&mut f.w, c_view, 4);                // #9
        v_ref(&mut f.w, kfsize, 14);
        v_ref(&mut f.w, ksuper, 7);
        v_int(&mut f.w, kflags, 4364);
        v_ref(&mut f.w, kresp, 7);
        nw.object(&mut f.w, c_cview, 4);               // #10
        v_ref(&mut f.w, f.k_name, 15);
        v_ref(&mut f.w, kframe, 16);
        v_ref(&mut f.w, ksuper, 7);
        v_int(&mut f.w, kflags, 256);
        nsstring(&mut f, cs, kb, "{{5, 6}, {100, 50}}"); // #11
        nw.object(&mut f.w, f.c_marr, 3);              // #12
        v_bool(&mut f.w, f.k_inl, true);
        v_ref(&mut f.w, f.k_elem, 9);
        v_ref(&mut f.w, f.k_elem, 10);
        nsstring(&mut f, cs, kb, "{300, 700}");        // #13
        nsstring(&mut f, cs, kb, "{10, 20}");          // #14
        nsstring(&mut f, cs, kb, "QCustomView");       // #15
        nsstring(&mut f, cs, kb, "{{1, 2}, {3, 4}}");  // #16
    }
    if (v == 102) {
        nw.object(&mut f.w, f.c_marr, 2);              // #9 [#10]
        v_bool(&mut f.w, f.k_inl, true);
        v_ref(&mut f.w, f.k_elem, 10);
        nsstring(&mut f, cs, kb, "not a view");
    }
    if (v == 103) nsstring(&mut f, cs, kb, "QNope");
    if (v == 110) {
        nw.object(&mut f.w, c_color, 4);               // #9 controlColor
        v_int(&mut f.w, kspace, 6);
        v_ref(&mut f.w, kcat, 14);
        v_ref(&mut f.w, kcname, 15);
        v_ref(&mut f.w, kcolor, 11);
        nw.object(&mut f.w, c_color, 4);               // #10 no such colour: #12
        v_int(&mut f.w, kspace, 6);
        v_ref(&mut f.w, kcat, 14);
        v_ref(&mut f.w, kcname, 16);
        v_ref(&mut f.w, kcolor, 12);
        nw.object(&mut f.w, c_color, 3);               // #11
        v_int(&mut f.w, kspace, 1);
        v_data(&mut f.w, krgb, "1 0 0 0.5\x00");
        v_data(&mut f.w, kcomp, "1 0 0 0.5");
        nw.object(&mut f.w, c_color, 2);               // #12
        v_int(&mut f.w, kspace, 1);
        v_data(&mut f.w, krgb, "0.5 0.25 1\x00");
        nw.object(&mut f.w, c_color, 3);               // #13
        v_int(&mut f.w, kspace, 3);
        v_data(&mut f.w, kwhite, "0.25\x00");
        v_data(&mut f.w, kexp, "1");
        nsstring(&mut f, cs, kb, "System");            // #14
        nsstring(&mut f, cs, kb, "controlColor");      // #15
        nsstring(&mut f, cs, kb, "noSuchQColor");      // #16
    }
    if (v == 113) {
        nsstring(&mut f, cs, kb, "System");
        nsstring(&mut f, cs, kb, "noSuchQColor");
    }
    if (v == 120) {
        nw.object(&mut f.w, c_font, 3);                // #9
        v_ref(&mut f.w, kfname, 11);
        v_double(&mut f.w, kfsz, 13.0);
        v_int(&mut f.w, kff, 1044);
        nw.object(&mut f.w, c_font, 2);                // #10
        v_ref(&mut f.w, kfname, 12);
        v_double(&mut f.w, kfsz, 9.0);
        nsstring(&mut f, cs, kb, ".AppleSystemUIFont");
        nsstring(&mut f, cs, kb, "NoSuchFontQ");
    }
    if (v == 130 || v == 131) {
        nw.object(&mut f.w, c_res, 3);                 // #9
        v_ref(&mut f.w, f.k_name, 10);
        v_ref(&mut f.w, krname, 11);
        v_nil(&mut f.w, kdsize);
        nsstring(&mut f, cs, kb, v == 130 ? "NSImage" : "NSColor");
        nsstring(&mut f, cs, kb, "NoSuchImageQ");
    }
    return finish(&f.w);
}
u64 try_appkit(u32 v, u64& r, u64& why) {
    Vec<u8, Heap> b = appkit(v);
    *r = decode_bytes(&b, 0, why);
    if (*r == 0) return 0;
    u64 objs = nibcoder.data_objects(*r);
    return objs != 0 && array.count(objs) > 0 ? array.value(objs, 0) : 0;
}
void refused_appkit(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    u64 o = try_appkit(v, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}

void appkit_tests() {
    define_view_classes();
    u64 r = 0;
    u64 why = 0;
    u64 v = try_appkit(100, &mut r, &mut why);
    check.that(r != 0 && v != 0 && classes.isa(v) == view.view_class(), "a view decodes");
    if (v != 0) {
        check.that(frame_is(v, 5.0, 6.0, 100.0, 50.0), "NSFrame");
        check.that((m0(v, "isHidden") & 0xff) == 1 && m0(v, "autoresizingMask") == 18 && (m0(v, "autoresizesSubviews") & 0xff) == 1,
                   "NSvFlags: hidden, the mask, autoresizesSubviews");
        u64 subs = m0(v, "subviews");
        check.that(subs != 0 && array.count(subs) == 2, "two subviews");
        if (subs != 0 && array.count(subs) == 2) {
            u64 a = array.value(subs, 0);
            u64 b = array.value(subs, 1);
            check.that(frame_is(a, 0.0, 0.0, 10.0, 20.0), "NSFrameSize: at the origin");
            check.that(m0(a, "superview") == v && m0(b, "superview") == v, "the subviews' superview");
            check.that(m0(a, "focusRingType") == 1 && m0(a, "autoresizingMask") == 12 && (m0(a, "isHidden") & 0xff) == 0,
                       "NSvFlags: the focus ring type");
            check.that(classes.isa(b) == custom() && frame_is(b, 1.0, 2.0, 3.0, 4.0), "a custom view of its class and frame");
            unsafe {
                check.that(CUSTOM_INITS == 1 && CUSTOM_FRAME[2] == 3.0 && CUSTOM_FRAME[3] == 4.0,
                           "a custom view is sent -initWithFrame: with its frame");
            }
            check.that(m0(v, "nextKeyView") == a, "NSNextKeyView");
        }
        check.that((m0(v, "translatesAutoresizingMaskIntoConstraints") & 0xff) == 0, "NSDoNotTranslateAutoresizingMask");
        check.that(hugging(v, 0) == f32(300.0) && hugging(v, 1) == f32(700.0), "NSHuggingPriority");
        check.that((m0(v, "wantsLayer") & 0xff) == 1 && (m0(v, "clipsToBounds") & 0xff) == 0, "wantsLayer, clipsToBounds");
    }
    if (r != 0) fbase.release(r);
    refused_appkit(101, "class NSView: NSvFlags has bits Quasar does not read", "NSvFlags with bits Quasar does not read");
    refused_appkit(102, "class NSView: NSSubviews holds an object that is not a view", "a subview that is not a view");
    refused_appkit(103, "class QNope (a custom view) is not available", "a custom view's class not there");
    refused_appkit(104, "class QPlain (a custom view) is not a view", "a custom view's class not a view");
    refused_appkit(105, "class NSView: key NSWeird is not read", "a view key nothing reads");

    u64 cl = try_appkit(110, &mut r, &mut why);
    check.that(r != 0 && cl != 0 && array.count(cl) == 5, "colours decode");
    if (r != 0 && cl != 0) {
        u64 control = dispatch.send0(nscolor.color_class(), sel("controlColor"));
        check.that(array.value(cl, 0) == control, "a catalog colour: the system colour of its name");
        check.that(array.value(cl, 1) == array.value(cl, 3) && rgba_is(array.value(cl, 3), 0.5, 0.25, 1.0, 1.0),
                   "a catalog colour Quasar does not have: the fallback; RGB without alpha");
        check.that(rgba_is(array.value(cl, 2), 1.0, 0.0, 0.0, 0.5), "RGB with alpha");
        u64 w = array.value(cl, 4);
        check.that(d0(w, "whiteComponent") == 0.25 && d0(w, "alphaComponent") == 1.0, "white");
    }
    if (r != 0) fbase.release(r);
    refused_appkit(111, "class NSColor: a colour in a colour space Quasar does not read (NSColorSpace)", "a colour space not read");
    refused_appkit(112, "class NSColor: NSRGB is not three or four numbers", "NSRGB that is not numbers");
    refused_appkit(113, "class NSColor: a catalog colour Quasar does not have, without a fallback colour", "no fallback colour");

    u64 fl = try_appkit(120, &mut r, &mut why);
    check.that(r != 0 && fl != 0 && array.count(fl) == 2, "fonts decode");
    if (r != 0 && fl != 0) {
        check.that(d0(array.value(fl, 0), "pointSize") == 13.0, "a font at its size");
        check.that(d0(array.value(fl, 1), "pointSize") == 9.0, "a font Quasar cannot find: the system font at that size");
    }
    if (r != 0) fbase.release(r);

    u64 th = try_appkit(130, &mut r, &mut why);
    check.that(r != 0 && th != 0 && classes.rd(th + 8) == 0, "an image the application does not have: nil");
    if (r != 0) fbase.release(r);
    refused_appkit(131, "a resource that is not an image (NSCustomResource NSClassName)", "a resource that is not an image");
}

extern "C" c_int setenv(const i8* n, const i8* v, c_int o);

int main(void) {
    // The Application placeholder makes the shared application: offscreen
    // (docs/APPKIT.md AD-10).
    unsafe { setenv(c"QUASAR_APPKIT_BACKEND", c"offscreen", 1); }
    frameworks.init();
    define_classes();
    sample_tests();
    refusal_tests();
    appkit_tests();
    return check.finish("test_nibcoder");
}
