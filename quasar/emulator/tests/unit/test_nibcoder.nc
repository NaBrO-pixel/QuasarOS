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
import emulator.cocoa.container;
import emulator.cocoa.layout;
import emulator.cocoa.menu;
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibload;
import emulator.cocoa.nscolor;
import emulator.cocoa.nsimage;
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
import emulator.tests.support.nibframe.{Frame, frame_new, string_class, nsstring, head};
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
    u32 c_udc = class(&mut f.w, "NSUserDefaultsController");
    u32 kshared = key(&mut f.w, "NSSharedInstance");
    u32 kapplies = key(&mut f.w, "NSAppliesImmediately");
    u32 kdeclared = key(&mut f.w, "NSDeclaredKeys");
    u32 c_ac = class(&mut f.w, "NSArrayController");
    u32 c_oc = class(&mut f.w, "NSObjectController");
    u32 c_mp = class(&mut f.w, "_NSManagedProxy");
    u32 keditable = key(&mut f.w, "NSEditable");
    u32 kavoids = key(&mut f.w, "NSAvoidsEmptySelection");
    u32 kclears = key(&mut f.w, "NSClearsFilterPredicateOnInsertion");
    u32 kocn = key(&mut f.w, "NSObjectClassName");
    u32 kproxy = key(&mut f.w, "_NSManagedProxy");
    u32 kbogus = key(&mut f.w, "NSBogus");
    u32 kprepares = key(&mut f.w, "NSAutomaticallyPreparesContent");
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
    } else if (v == 26 || v == 27) {
        nw.object(&mut f.w, c_udc, 1);
        v_bool(&mut f.w, kshared, v == 26);
    } else if (v == 28) {
        nw.object(&mut f.w, c_udc, 1);
        v_bool(&mut f.w, kapplies, true);
    } else if (v == 29) {
        nw.object(&mut f.w, c_udc, 1);
        v_int(&mut f.w, kdeclared, 3);
    } else if (v == 30) {
        // An array controller as Interface Builder writes one (Sparkle's
        // and VLC's keys): flags only when YES, the class name, an empty
        // managed proxy.
        nw.object(&mut f.w, c_ac, 4);
        v_bool(&mut f.w, kavoids, true);
        v_bool(&mut f.w, kclears, true);
        v_ref(&mut f.w, kocn, 8);
        v_ref(&mut f.w, kproxy, 9);
    } else if (v == 31) {
        nw.object(&mut f.w, c_ac, 2);
        v_bool(&mut f.w, keditable, true);
        v_bool(&mut f.w, kbogus, true);
    } else if (v == 32) {
        nw.object(&mut f.w, c_oc, 1);
        v_bool(&mut f.w, kavoids, true);
    } else if (v == 33) {
        nw.object(&mut f.w, c_ac, 1);
        v_int(&mut f.w, kdeclared, 3);
    } else if (v == 34) {
        nw.object(&mut f.w, c_ac, 1);
        v_ref(&mut f.w, kproxy, 9);
    } else if (v == 35) {
        nw.object(&mut f.w, c_oc, 1);
        v_int(&mut f.w, kocn, 3);
    } else if (v == 36) {
        nw.object(&mut f.w, c_oc, 2);
        v_bool(&mut f.w, kprepares, true);
        v_ref(&mut f.w, kocn, 8);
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
    if (v == 30) nw.object(&mut f.w, c_mp, 0);         // #9 an empty managed proxy
    if (v == 34) {
        nw.object(&mut f.w, c_mp, 1);                  // #9 a managed proxy with a key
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
    refused(29, "class NSUserDefaultsController: NSDeclaredKeys is not an array of strings", "a user defaults controller's declared keys not an array");
    refused(31, "class NSArrayController: key NSBogus is not read", "an array controller's key nothing reads");
    refused(32, "class NSObjectController: key NSAvoidsEmptySelection is not read", "an array controller's key on an object controller");
    refused(33, "class NSArrayController: NSDeclaredKeys is not an array of strings", "an array controller's declared keys not an array");
    refused(34, "class _NSManagedProxy: key v is not read", "a managed proxy with a key");
    refused(35, "class NSObjectController: NSObjectClassName is not a string", "an object class name that is not a string");
    {
        u64 r = 0;
        u64 why = 0;
        u64 o = try_single(26, &mut r, &mut why);
        u64 shared = dispatch.send0(cls_named("NSUserDefaultsController"), sel("sharedUserDefaultsController"));
        check.that(r != 0 && o != 0 && o == shared, "the shared user defaults controller (NSSharedInstance) is +sharedUserDefaultsController");
        if (r != 0) fbase.release(r);
        if (why != 0) object.release(why);
    }
    for (u32 v = 27; v <= 28; v++) {
        u64 r = 0;
        u64 why = 0;
        u64 o = try_single(v, &mut r, &mut why);
        u64 shared = dispatch.send0(cls_named("NSUserDefaultsController"), sel("sharedUserDefaultsController"));
        bool applies = o != 0 && (dispatch.send0(o, sel("appliesImmediately")) & 0xff) != 0;
        check.that(r != 0 && o != 0 && o != shared && isk(o, "NSUserDefaultsController") && applies == (v == 28),
                   "a user defaults controller that is not shared: a new one (NSAppliesImmediately read, absent NO)");
        if (r != 0) fbase.release(r);
        if (why != 0) object.release(why);
    }
    {
        u64 r = 0;
        u64 why = 0;
        u64 o = try_single(30, &mut r, &mut why);
        bool flags = o != 0 && (m0(o, "avoidsEmptySelection") & 0xff) != 0 && (m0(o, "clearsFilterPredicateOnInsertion") & 0xff) != 0 &&
                     (m0(o, "isEditable") & 0xff) == 0 && (m0(o, "preservesSelection") & 0xff) == 0 &&
                     (m0(o, "selectsInsertedObjects") & 0xff) == 0;
        check.that(r != 0 && isk(o, "NSArrayController") && flags, "an array controller from a nib: its flags, absent ones NO");
        check.that(o != 0 && m0(o, "objectClass") == cls_named("QPlain"), "an array controller's NSObjectClassName: its objectClass");
        if (r != 0) fbase.release(r);
        if (why != 0) object.release(why);
    }
    {
        // NSAutomaticallyPreparesContent: awakeFromNib makes the content,
        // an instance of NSObjectClassName's class.
        u64 r = 0;
        u64 why = 0;
        u64 o = try_single(36, &mut r, &mut why);
        bool before = o != 0 && m0(o, "content") == 0 && (m0(o, "automaticallyPreparesContent") & 0xff) != 0;
        u64 x = o != 0 ? m0(o, "awakeFromNib") : 0;
        check.that(r != 0 && before && isk(m0(o, "content"), "QPlain"), "an object controller that prepares its content: made when it wakes");
        if (r != 0) fbase.release(r);
        if (why != 0) object.release(why);
    }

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

// ---- cells and controls (A9c2b) ----------------------------------------------------------------

static u64 QBUTTON = 0;
static u64 QBUTTON_INITS = 0;
extern "C" u64 t_qbutton_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    unsafe { QBUTTON_INITS++; }
    return view.quasar_NSView_initWithFrame(v, cmd, r);
}
void define_qbutton() {
    classes.LOCK.lock();
    u64 b = fbase.define("QButton", classes.find_class("NSButton"), 0, 2048);
    fbase.im(b, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(t_qbutton_initWithFrame));
    classes.LOCK.unlock();
    unsafe { QBUTTON = b; }
}

// The keys of the control variants.
struct CK {
    u32 frame;
    u32 cell;
    u32 cf1;
    u32 cf2;
    u32 contents;
    u32 support;
    u32 aux;
    u32 bf1;
    u32 bf2;
    u32 bezel;
    u32 alt;
    u32 keyeq;
    u32 tag;
    u32 action;
    u32 altimg;
    u32 normimg;
    u32 cview;
    u32 pdelay;
    u32 pint;
    u32 cont;
    u32 enabled;
    u32 csize;
    u32 vflags;
    u32 weird;
    u32 imgname;
    u32 fname;
    u32 fsize;
}
CK ctl_keys(Frame& f) {
    CK k = CK{0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    k.frame = key(&mut f->w, "NSFrame");
    k.cell = key(&mut f->w, "NSCell");
    k.cf1 = key(&mut f->w, "NSCellFlags");
    k.cf2 = key(&mut f->w, "NSCellFlags2");
    k.contents = key(&mut f->w, "NSContents");
    k.support = key(&mut f->w, "NSSupport");
    k.aux = key(&mut f->w, "NSAuxButtonType");
    k.bf1 = key(&mut f->w, "NSButtonFlags");
    k.bf2 = key(&mut f->w, "NSButtonFlags2");
    k.bezel = key(&mut f->w, "NSBezelStyle");
    k.alt = key(&mut f->w, "NSAlternateContents");
    k.keyeq = key(&mut f->w, "NSKeyEquivalent");
    k.tag = key(&mut f->w, "NSTag");
    k.action = key(&mut f->w, "NSAction");
    k.altimg = key(&mut f->w, "NSAlternateImage");
    k.normimg = key(&mut f->w, "NSNormalImage");
    k.cview = key(&mut f->w, "NSControlView");
    k.pdelay = key(&mut f->w, "NSPeriodicDelay");
    k.pint = key(&mut f->w, "NSPeriodicInterval");
    k.cont = key(&mut f->w, "NSControlContinuous");
    k.enabled = key(&mut f->w, "NSEnabled");
    k.csize = key(&mut f->w, "NSControlSize");
    k.vflags = key(&mut f->w, "NSvFlags");
    k.weird = key(&mut f->w, "NSWeird");
    k.imgname = key(&mut f->w, "NSImageName");
    k.fname = key(&mut f->w, "NSName");
    k.fsize = key(&mut f->w, "NSSize");
    return k;
}
// The usual start (#0-#6) with #8 the owner's class name, the variant's
// #7 written by the caller after this.
void ctl_head(Frame& f) {
    head(f, 0);
    nw.object(&mut f->w, f->c_custom, 1);                // #2
    v_ref(&mut f->w, f->k_name, 8);
    nw.object(&mut f->w, f->c_arr, 2);                   // #3 [#7]
    v_bool(&mut f->w, f->k_inl, true);
    v_ref(&mut f->w, f->k_elem, 7);
    nw.object(&mut f->w, f->c_arr, 2);                   // #4 [#2]
    v_bool(&mut f->w, f->k_inl, true);
    v_ref(&mut f->w, f->k_elem, 2);
    nw.object(&mut f->w, f->c_marr, 1);                  // #5 []
    v_bool(&mut f->w, f->k_inl, true);
    nw.object(&mut f->w, f->c_mset, 1);                  // #6
    v_bool(&mut f->w, f->k_inl, true);
}
void arr(Frame& f, bool mutable, u32 a, u32 b, u32 cc, u32 d, u32 e, u32 g, u32 n) {
    nw.object(&mut f->w, mutable ? f->c_marr : f->c_arr, n + 1);
    v_bool(&mut f->w, f->k_inl, true);
    u32[6] els = {a, b, cc, d, e, g};
    for (usize i = 0; i < usize(n); i++) v_ref(&mut f->w, f->k_elem, els[i]);
}
str<'static> tiff_rgb() { return "II\x2a\x00\x08\x00\x00\x00\x08\x00\x00\x01\x03\x00\x01\x00\x00\x00\x02\x00\x00\x00\x01\x01\x03\x00\x01\x00\x00\x00\x01\x00\x00\x00\x02\x01\x03\x00\x03\x00\x00\x00\x6e\x00\x00\x00\x03\x01\x03\x00\x01\x00\x00\x00\x01\x00\x00\x00\x06\x01\x03\x00\x01\x00\x00\x00\x02\x00\x00\x00\x11\x01\x04\x00\x01\x00\x00\x00\x74\x00\x00\x00\x15\x01\x03\x00\x01\x00\x00\x00\x03\x00\x00\x00\x17\x01\x04\x00\x01\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00\x08\x00\x08\x00\x08\x00\xff\x00\x00\x00\x80\xff"; }
str<'static> tiff_lzw() { return "II\x2a\x00\x08\x00\x00\x00\x08\x00\x00\x01\x03\x00\x01\x00\x00\x00\x02\x00\x00\x00\x01\x01\x03\x00\x01\x00\x00\x00\x01\x00\x00\x00\x02\x01\x03\x00\x03\x00\x00\x00\x6e\x00\x00\x00\x03\x01\x03\x00\x01\x00\x00\x00\x05\x00\x00\x00\x06\x01\x03\x00\x01\x00\x00\x00\x02\x00\x00\x00\x11\x01\x04\x00\x01\x00\x00\x00\x74\x00\x00\x00\x15\x01\x03\x00\x01\x00\x00\x00\x03\x00\x00\x00\x17\x01\x04\x00\x01\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00\x08\x00\x08\x00\x08\x00\xff\x00\x00\x00\x80\xff"; }

Vec<u8, Heap> controls(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    CK k = ctl_keys(&mut f);
    u32 c_button = class(&mut f.w, "NSButton");
    u32 c_bcell = class(&mut f.w, "NSButtonCell");
    u32 c_font = class(&mut f.w, "NSFont");
    u32 c_isrc = class(&mut f.w, "NSButtonImageSource");
    u32 c_swap = class(&mut f.w, "NSClassSwapper");
    u32 c_slider = class(&mut f.w, "NSSlider");
    u32 c_scell = class(&mut f.w, "NSSliderCell");
    u32 c_nf = class(&mut f.w, "NSNumberFormatter");
    u32 c_dict = class(&mut f.w, "NSDictionary");
    u32 c_pi = class(&mut f.w, "NSProgressIndicator");
    u32 c_ps = class(&mut f.w, "NSParagraphStyle");
    u32 c_img = class(&mut f.w, "NSImage");
    u32 c_rep = class(&mut f.w, "NSBitmapImageRep");
    u32 korig = key(&mut f.w, "NSOriginalClassName");
    u32 kmin = key(&mut f.w, "NSMinValue");
    u32 kattrs = key(&mut f.w, "NS.attributes");
    u32 kpi = key(&mut f.w, "NSpiFlags");
    u32 ktabs = key(&mut f.w, "NSTabStops");
    u32 ksize = key(&mut f.w, "NSSize");
    u32 kreps = key(&mut f.w, "NSReps");
    u32 ktiff = key(&mut f.w, "NSTIFFRepresentation");
    ctl_head(&mut f);
    if (v == 300) {
        nw.object(&mut f.w, c_button, 7);                // #7
        v_ref(&mut f.w, k.frame, 9);
        v_ref(&mut f.w, k.cell, 10);
        v_bool(&mut f.w, k.cont, true);
        v_int(&mut f.w, k.tag, 7);
        v_bool(&mut f.w, k.enabled, true);
        v_int(&mut f.w, k.csize, 0);
        v_int(&mut f.w, k.vflags, 268);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nsstring(&mut f, cs, kb, "{{1, 2}, {80, 30}}");  // #9
        nw.object(&mut f.w, c_bcell, 15);                // #10
        v_int(&mut f.w, k.cf1, -1543503872);             // 0xa4000000: on, text, disabled
        v_int(&mut f.w, k.cf2, 0x8020000);               // centre (2), small
        v_ref(&mut f.w, k.contents, 11);
        v_ref(&mut f.w, k.support, 12);
        v_int(&mut f.w, k.aux, 3);
        v_int(&mut f.w, k.bf1, 0xb84000);                // left (7), bordered, inset
        v_int(&mut f.w, k.bf2, 2);
        v_ref(&mut f.w, k.alt, 13);
        v_ref(&mut f.w, k.keyeq, 14);
        v_int(&mut f.w, k.tag, 5);
        v_ref(&mut f.w, k.action, 15);
        v_ref(&mut f.w, k.altimg, 16);
        v_ref(&mut f.w, k.cview, 7);
        v_int(&mut f.w, k.pdelay, 400);
        v_int(&mut f.w, k.pint, 75);
        nsstring(&mut f, cs, kb, "Go");                  // #11
        nw.object(&mut f.w, c_font, 2);                  // #12
        v_ref(&mut f.w, k.fname, 17);
        v_double(&mut f.w, k.fsize, 11.0);
        nsstring(&mut f, cs, kb, "Alt");                 // #13
        nsstring(&mut f, cs, kb, "\r");                  // #14
        nsstring(&mut f, cs, kb, "doIt:");               // #15
        nw.object(&mut f.w, c_isrc, 1);                  // #16
        v_ref(&mut f.w, k.imgname, 18);
        nsstring(&mut f, cs, kb, ".AppleSystemUIFont");  // #17
        nsstring(&mut f, cs, kb, "NSSwitch");            // #18
    } else if (v == 301) {
        nw.object(&mut f.w, c_swap, 4);                  // #7
        v_ref(&mut f.w, f.k_name, 9);
        v_ref(&mut f.w, korig, 10);
        v_ref(&mut f.w, k.frame, 11);
        v_ref(&mut f.w, k.cell, 12);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nsstring(&mut f, cs, kb, "QButton");             // #9
        nsstring(&mut f, cs, kb, "NSButton");            // #10
        nsstring(&mut f, cs, kb, "{{3, 4}, {50, 20}}");  // #11
        nw.object(&mut f.w, c_bcell, 1);                 // #12
        v_ref(&mut f.w, k.contents, 13);
        nsstring(&mut f, cs, kb, "Q");                   // #13
    } else if (v >= 310 && v <= 313) {
        nw.object(&mut f.w, c_bcell, v == 313 ? 2 : 1);  // #7
        if (v == 310) v_int(&mut f.w, k.cf1, 2);
        if (v == 311) v_int(&mut f.w, k.bf1, 3 << 19);
        if (v == 312) v_int(&mut f.w, k.aux, 9);
        if (v == 313) {
            v_int(&mut f.w, k.bf2, 1);
            v_int(&mut f.w, k.bezel, 2);
        }
        nsstring(&mut f, cs, kb, "QPlain");              // #8
    } else if (v >= 350 && v <= 352) {
        // (R4c) NSButtonFlags bit 17 with a font for NSAlternateImage
        // (350, as Platypus's ScriptExec), the bit without the font (351),
        // the font without the bit (352).
        nw.object(&mut f.w, c_bcell, v == 351 ? 1 : 2);  // #7
        v_int(&mut f.w, k.bf1, v == 352 ? 0 : (1 << 17));
        if (v != 351) v_ref(&mut f.w, k.altimg, 9);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        if (v != 351) {
            nw.object(&mut f.w, c_font, 2);              // #9
            v_ref(&mut f.w, k.fname, 10);
            v_double(&mut f.w, k.fsize, 13.0);
            nsstring(&mut f, cs, kb, ".AppleSystemUIFont");  // #10
        }
    } else if (v == 324) {
        arr(&mut f, false, 9, 12, 0, 0, 0, 0, 2);        // #7
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nw.object(&mut f.w, c_slider, 2);                // #9
        v_ref(&mut f.w, k.frame, 10);
        v_ref(&mut f.w, k.cell, 11);
        nsstring(&mut f, cs, kb, "{{0, 0}, {100, 20}}"); // #10
        nw.object(&mut f.w, c_scell, 1);                 // #11
        v_double(&mut f.w, kmin, 1.0);
        nw.object(&mut f.w, c_slider, 2);                // #12
        v_ref(&mut f.w, k.frame, 10);
        v_ref(&mut f.w, k.cell, 11);
    } else if (v >= 314 && v <= 316 || v == 322) {
        if (v == 314) arr(&mut f, false, 9, 11, 0, 0, 0, 0, 2);
        else arr(&mut f, false, 9, 0, 0, 0, 0, 0, 1);  // #7
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nw.object(&mut f.w, c_slider, 2);                // #9
        v_ref(&mut f.w, k.frame, 10);
        v_ref(&mut f.w, k.cell, 11);
        nsstring(&mut f, cs, kb, "{{0, 0}, {100, 20}}"); // #10
        if (v == 315) {
            nw.object(&mut f.w, c_swap, 2);              // #11
            v_ref(&mut f.w, f.k_name, 12);
            v_ref(&mut f.w, korig, 13);
            nsstring(&mut f, cs, kb, "QSliderCell");     // #12
            nsstring(&mut f, cs, kb, "NSSliderCell");    // #13
        } else if (v == 316) {
            nw.object(&mut f.w, c_bcell, 0);             // #11
        } else {
            nw.object(&mut f.w, c_scell, v == 322 ? 2 : 1);  // #11
            v_double(&mut f.w, kmin, 1.0);
            if (v == 322) v_int(&mut f.w, k.weird, 1);
        }
    } else if (v == 317 || v == 340 || v == 341 || v == 342) {
        // (A13a) 317 an attribute not read; 340 formatterBehavior 1000
        // (the 10.0 behaviour); 341 another value; 342 none.
        nw.object(&mut f.w, c_nf, 1);                    // #7
        v_ref(&mut f.w, kattrs, 9);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nw.object(&mut f.w, c_dict, v == 342 ? 3 : 5);   // #9 {fooBar: 1, formatterBehavior: ...}
        v_bool(&mut f.w, f.k_inl, true);
        v_ref(&mut f.w, f.k_elem, 10);
        v_int(&mut f.w, f.k_elem, v == 317 ? 1 : 0);
        if (v != 342) {
            v_ref(&mut f.w, f.k_elem, 11);
            v_int(&mut f.w, f.k_elem, v == 340 ? 1000 : (v == 341 ? 7 : 1040));
        }
        nsstring(&mut f, cs, kb, v == 317 ? "fooBar" : "minimumIntegerDigits");  // #10
        nsstring(&mut f, cs, kb, "formatterBehavior");   // #11
    } else if (v == 304 || v == 318) {
        nw.object(&mut f.w, c_img, 2);                   // #7
        v_ref(&mut f.w, ksize, 9);
        v_ref(&mut f.w, kreps, 10);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nsstring(&mut f, cs, kb, "{2, 1}");              // #9
        arr(&mut f, true, 11, 0, 0, 0, 0, 0, 1);     // #10
        nw.object(&mut f.w, f.c_arr, 3);                 // #11 [0, #12]
        v_bool(&mut f.w, f.k_inl, true);
        v_int(&mut f.w, f.k_elem, 0);
        v_ref(&mut f.w, f.k_elem, 12);
        nw.object(&mut f.w, c_rep, 1);                   // #12
        v_data(&mut f.w, ktiff, v == 304 ? tiff_rgb() : tiff_lzw());
    } else if (v == 319) {
        nw.object(&mut f.w, c_pi, 1);                    // #7
        v_int(&mut f.w, kpi, 0x10000);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
    } else if (v == 320) {
        nw.object(&mut f.w, c_bcell, 1);                 // #7
        v_ref(&mut f.w, k.normimg, 9);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nw.object(&mut f.w, c_isrc, 1);                  // #9
        v_ref(&mut f.w, k.imgname, 10);
        nsstring(&mut f, cs, kb, "NSFoo");               // #10
    } else if (v == 321) {
        nw.object(&mut f.w, c_ps, 1);                    // #7
        v_ref(&mut f.w, ktabs, 9);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        arr(&mut f, false, 0, 0, 0, 0, 0, 0, 0);       // #9 []
    } else if (v == 323) {
        nw.object(&mut f.w, c_button, 2);                // #7
        v_ref(&mut f.w, k.frame, 9);
        v_int(&mut f.w, k.weird, 1);
        nsstring(&mut f, cs, kb, "QPlain");              // #8
        nsstring(&mut f, cs, kb, "{{0, 0}, {10, 10}}");  // #9
    }
    return finish(&f.w);
}

// The text field, formatter and Foundation values (#7 an array of six).
// (A13b) v 1: the cell's NSContents the decimal number #17; 2: a colour
// (refused); 3: the cell's NSFormatter a colour (refused).
Vec<u8, Heap> fields_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    CK k = ctl_keys(&mut f);
    u32 c_tf = class(&mut f.w, "NSTextField");
    u32 c_tfc = class(&mut f.w, "NSTextFieldCell");
    u32 c_color = class(&mut f.w, "NSColor");
    u32 c_nf = class(&mut f.w, "NSNumberFormatter");
    u32 c_dict = class(&mut f.w, "NSDictionary");
    u32 c_hnd = class(&mut f.w, "NSDecimalNumberHandler");
    u32 c_dec = class(&mut f.w, "NSDecimalNumberPlaceholder");
    u32 c_as = class(&mut f.w, "NSAttributedString");
    u32 c_loc = class(&mut f.w, "NSLocale");
    u32 c_ps = class(&mut f.w, "NSParagraphStyle");
    u32 kinsets = key(&mut f.w, "NSTextFieldAlignmentRectInsetsVersion");
    u32 kwt = key(&mut f.w, "NSAllowsWritingTools");
    u32 ktc = key(&mut f.w, "NSTextColor");
    u32 kph = key(&mut f.w, "NSPlaceholderString");
    u32 kdb = key(&mut f.w, "NSDrawsBackground");
    u32 kfm = key(&mut f.w, "NSFormatter");
    u32 kspace = key(&mut f.w, "NSColorSpace");
    u32 kwhite = key(&mut f.w, "NSWhite");
    u32 kattrs = key(&mut f.w, "NS.attributes");
    u32 kround = key(&mut f.w, "NS.rounding");
    u32 kaf = key(&mut f.w, "NS.allowsfloats");
    u32 kmax = key(&mut f.w, "NS.max");
    u32 krm = key(&mut f.w, "NS.roundingmode");
    u32 kro = key(&mut f.w, "NS.raise.overflow");
    u32 kman = key(&mut f.w, "NS.mantissa");
    u32 kbo = key(&mut f.w, "NS.mantissa.bo");
    u32 kexp = key(&mut f.w, "NS.exponent");
    u32 klen = key(&mut f.w, "NS.length");
    u32 kneg = key(&mut f.w, "NS.negative");
    u32 kcomp = key(&mut f.w, "NS.compact");
    u32 kstr = key(&mut f.w, "NSString");
    u32 katt = key(&mut f.w, "NSAttributes");
    u32 kid = key(&mut f.w, "NS.identifier");
    u32 kal = key(&mut f.w, "NSAlignment");
    u32 klb = key(&mut f.w, "NSLineBreakMode");
    u32 ktabs = key(&mut f.w, "NSTabStops");
    ctl_head(&mut f);
    arr(&mut f, false, 9, 14, 17, 22, 23, 24, 6);      // #7
    nsstring(&mut f, cs, kb, "QPlain");                  // #8
    nw.object(&mut f.w, c_tf, 4);                        // #9
    v_ref(&mut f.w, k.frame, 10);
    v_ref(&mut f.w, k.cell, 11);
    v_int(&mut f.w, kinsets, 2);
    v_bool(&mut f.w, kwt, true);
    nsstring(&mut f, cs, kb, "{{0, 0}, {100, 22}}");     // #10
    nw.object(&mut f.w, c_tfc, 8);                       // #11
    v_int(&mut f.w, k.cf1, 0x14700000);                  // editable, selectable, bezeled, scrollable, text
    v_int(&mut f.w, k.cf2, 0x4400000);                   // right (1), sends on end editing
    v_ref(&mut f.w, k.contents, v == 1 ? 17 : (v == 2 ? 13 : 12));
    v_ref(&mut f.w, ktc, 13);
    v_ref(&mut f.w, kph, 28);
    v_bool(&mut f.w, kdb, true);
    v_ref(&mut f.w, kfm, v == 3 ? 13 : 14);
    v_ref(&mut f.w, k.cview, 9);
    nsstring(&mut f, cs, kb, "hello");                   // #12
    nw.object(&mut f.w, c_color, 2);                     // #13
    v_int(&mut f.w, kspace, 3);
    v_data(&mut f.w, kwhite, "0.5\x00");
    nw.object(&mut f.w, c_nf, 4);                        // #14
    v_ref(&mut f.w, kattrs, 15);
    v_ref(&mut f.w, kround, 16);
    v_bool(&mut f.w, kaf, false);
    v_ref(&mut f.w, kmax, 17);
    nw.object(&mut f.w, c_dict, 9);                      // #15
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 18);
    v_int(&mut f.w, f.k_elem, 10);
    v_ref(&mut f.w, f.k_elem, 19);
    v_bool(&mut f.w, f.k_elem, false);
    v_ref(&mut f.w, f.k_elem, 20);
    v_int(&mut f.w, f.k_elem, 1040);                     // the 10.4 behaviour
    v_ref(&mut f.w, f.k_elem, 21);
    v_ref(&mut f.w, f.k_elem, 23);
    nw.object(&mut f.w, c_hnd, 2);                       // #16
    v_int(&mut f.w, krm, 3);
    v_bool(&mut f.w, kro, true);
    nw.object(&mut f.w, c_dec, 6);                       // #17 -1.25
    v_data(&mut f.w, kman, "\x7d\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00");
    v_int(&mut f.w, kbo, 1);
    v_int(&mut f.w, kexp, -2);
    v_int(&mut f.w, klen, 1);
    v_bool(&mut f.w, kneg, true);
    v_bool(&mut f.w, kcomp, true);
    nsstring(&mut f, cs, kb, "maximum");                 // #18
    nsstring(&mut f, cs, kb, "allowsFloats");            // #19
    nsstring(&mut f, cs, kb, "formatterBehavior");       // #20
    nsstring(&mut f, cs, kb, "locale");                  // #21
    nw.object(&mut f.w, c_as, 2);                        // #22
    v_ref(&mut f.w, kstr, 25);
    v_ref(&mut f.w, katt, 26);
    nw.object(&mut f.w, c_loc, 1);                       // #23
    v_ref(&mut f.w, kid, 29);
    nw.object(&mut f.w, c_ps, 3);                        // #24
    v_int(&mut f.w, kal, 2);
    v_int(&mut f.w, klb, 4);
    v_nil(&mut f.w, ktabs);
    nsstring(&mut f, cs, kb, "NaN");                     // #25
    nw.object(&mut f.w, c_dict, 3);                      // #26
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 27);
    v_ref(&mut f.w, f.k_elem, 24);
    nsstring(&mut f, cs, kb, "NSParagraphStyle");        // #27
    nsstring(&mut f, cs, kb, "type");                    // #28
    nsstring(&mut f, cs, kb, "en_US");                   // #29
    return finish(&f.w);
}

// The controls that read their cells, a box and a progress indicator (#7
// an array of six).
Vec<u8, Heap> owners_nib() {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    CK k = ctl_keys(&mut f);
    u32 c_slider = class(&mut f.w, "NSSlider");
    u32 c_scell = class(&mut f.w, "NSSliderCell");
    u32 c_stepper = class(&mut f.w, "NSStepper");
    u32 c_stcell = class(&mut f.w, "NSStepperCell");
    u32 c_seg = class(&mut f.w, "NSSegmentedControl");
    u32 c_segcell = class(&mut f.w, "NSSegmentedCell");
    u32 c_item = class(&mut f.w, "NSSegmentItem");
    u32 c_iv = class(&mut f.w, "NSImageView");
    u32 c_icell = class(&mut f.w, "NSImageCell");
    u32 c_box = class(&mut f.w, "NSBox");
    u32 c_view = class(&mut f.w, "NSView");
    u32 c_tfc = class(&mut f.w, "NSTextFieldCell");
    u32 c_pi = class(&mut f.w, "NSProgressIndicator");
    u32 c_font = class(&mut f.w, "NSFont");
    u32 kmin = key(&mut f.w, "NSMinValue");
    u32 kmax = key(&mut f.w, "NSMaxValue");
    u32 kval = key(&mut f.w, "NSValue");
    u32 kticks = key(&mut f.w, "NSNumberOfTickMarks");
    u32 kvert = key(&mut f.w, "NSVertical");
    u32 ktpos = key(&mut f.w, "NSTickMarkPosition");
    u32 ksmax = key(&mut f.w, "NSStepperMaxValue");
    u32 kinc = key(&mut f.w, "NSIncrement");
    u32 kwraps = key(&mut f.w, "NSValueWraps");
    u32 krep = key(&mut f.w, "NSAutorepeat");
    u32 kstyle = key(&mut f.w, "NSSegmentStyle");
    u32 ktrack = key(&mut f.w, "NSTrackingMode");
    u32 kimgs = key(&mut f.w, "NSSegmentImages");
    u32 ksel = key(&mut f.w, "NSSelectedSegment");
    u32 klabel = key(&mut f.w, "NSSegmentItemLabel");
    u32 kitag = key(&mut f.w, "NSSegmentItemTag");
    u32 kwidth = key(&mut f.w, "NSSegmentItemWidth");
    u32 kiscale = key(&mut f.w, "NSSegmentItemImageScaling");
    u32 kedit = key(&mut f.w, "NSEditable");
    u32 ksym = key(&mut f.w, "IBNSShadowedSymbolConfiguration");
    u32 kalign = key(&mut f.w, "NSAlign");
    u32 kscale = key(&mut f.w, "NSScale");
    u32 kfstyle = key(&mut f.w, "NSStyle");
    u32 kanim = key(&mut f.w, "NSAnimates");
    u32 ksubs = key(&mut f.w, "NSSubviews");
    u32 kcv = key(&mut f.w, "NSContentView");
    u32 ktcell = key(&mut f.w, "NSTitleCell");
    u32 kbtype = key(&mut f.w, "NSBoxType");
    u32 ktitlepos = key(&mut f.w, "NSTitlePosition");
    u32 koff = key(&mut f.w, "NSOffsets");
    u32 kborder = key(&mut f.w, "NSBorderType");
    u32 ktransp = key(&mut f.w, "NSTransparent");
    u32 ksuper = key(&mut f.w, "NSSuperview");
    u32 kpi = key(&mut f.w, "NSpiFlags");
    u32 kpval = key(&mut f.w, "NSProgressIndicatorDoubleValue");
    ctl_head(&mut f);
    arr(&mut f, false, 9, 12, 15, 23, 26, 31, 6);      // #7
    nsstring(&mut f, cs, kb, "QPlain");                  // #8
    nw.object(&mut f.w, c_slider, 3);                    // #9
    v_ref(&mut f.w, k.frame, 10);
    v_ref(&mut f.w, k.cell, 11);
    v_bool(&mut f.w, k.cont, true);
    nsstring(&mut f, cs, kb, "{{0, 0}, {200, 20}}");     // #10
    nw.object(&mut f.w, c_scell, 9);                     // #11
    v_int(&mut f.w, k.cf1, 0x40100);
    v_int(&mut f.w, k.cf2, 0);
    v_double(&mut f.w, kmin, 0.0);
    v_double(&mut f.w, kmax, 20.0);
    v_double(&mut f.w, kval, 5.0);
    v_int(&mut f.w, kticks, 9);
    v_bool(&mut f.w, kvert, false);
    v_ref(&mut f.w, k.cview, 9);
    v_int(&mut f.w, ktpos, 1);
    nw.object(&mut f.w, c_stepper, 3);                   // #12
    v_ref(&mut f.w, k.frame, 13);
    v_ref(&mut f.w, k.cell, 14);
    v_int(&mut f.w, ksmax, 0);
    nsstring(&mut f, cs, kb, "{{0, 0}, {19, 28}}");      // #13
    nw.object(&mut f.w, c_stcell, 8);                    // #14
    v_int(&mut f.w, k.cf1, 0xc0020);
    v_double(&mut f.w, kmin, 1.0);
    v_double(&mut f.w, kmax, 10.0);
    v_double(&mut f.w, kinc, 0.5);
    v_double(&mut f.w, kval, 4.0);
    v_bool(&mut f.w, kwraps, true);
    v_bool(&mut f.w, krep, true);
    v_ref(&mut f.w, k.cview, 12);
    nw.object(&mut f.w, c_seg, 2);                       // #15
    v_ref(&mut f.w, k.frame, 16);
    v_ref(&mut f.w, k.cell, 17);
    nsstring(&mut f, cs, kb, "{{0, 0}, {120, 24}}");     // #16
    nw.object(&mut f.w, c_segcell, 6);                   // #17
    v_int(&mut f.w, k.cf1, 0x4800000);
    v_int(&mut f.w, kstyle, 1);
    v_int(&mut f.w, ktrack, 0);
    v_ref(&mut f.w, kimgs, 18);
    v_int(&mut f.w, ksel, 1);
    v_ref(&mut f.w, k.cview, 15);
    arr(&mut f, true, 19, 20, 0, 0, 0, 0, 2);        // #18
    nw.object(&mut f.w, c_item, 3);                      // #19
    v_ref(&mut f.w, klabel, 21);
    v_int(&mut f.w, kitag, 3);
    v_double(&mut f.w, kwidth, 50.0);
    nw.object(&mut f.w, c_item, 3);                      // #20
    v_ref(&mut f.w, klabel, 22);
    v_int(&mut f.w, kitag, 4);
    v_int(&mut f.w, kiscale, 0);
    nsstring(&mut f, cs, kb, "One");                     // #21
    nsstring(&mut f, cs, kb, "Two");                     // #22
    nw.object(&mut f.w, c_iv, 4);                        // #23
    v_ref(&mut f.w, k.frame, 24);
    v_ref(&mut f.w, k.cell, 25);
    v_bool(&mut f.w, kedit, true);
    v_nil(&mut f.w, ksym);                               // Interface Builder's, skipped
    nsstring(&mut f, cs, kb, "{{0, 0}, {32, 32}}");      // #24
    nw.object(&mut f.w, c_icell, 7);                     // #25
    v_int(&mut f.w, k.cf1, 0);
    v_int(&mut f.w, k.cf2, 0x2000000);
    v_int(&mut f.w, kalign, 2);
    v_int(&mut f.w, kscale, 3);
    v_int(&mut f.w, kfstyle, 0);
    v_bool(&mut f.w, kanim, false);
    v_ref(&mut f.w, k.cview, 23);
    nw.object(&mut f.w, c_box, 9);                       // #26
    v_ref(&mut f.w, k.frame, 27);
    v_ref(&mut f.w, ksubs, 28);
    v_ref(&mut f.w, kcv, 29);
    v_ref(&mut f.w, ktcell, 30);
    v_int(&mut f.w, kbtype, 0);
    v_int(&mut f.w, ktitlepos, 2);
    v_ref(&mut f.w, koff, 33);
    v_int(&mut f.w, kborder, 3);
    v_bool(&mut f.w, ktransp, false);
    nsstring(&mut f, cs, kb, "{{0, 0}, {200, 100}}");    // #27
    arr(&mut f, true, 29, 0, 0, 0, 0, 0, 1);         // #28
    nw.object(&mut f.w, c_view, 2);                      // #29
    v_ref(&mut f.w, k.frame, 34);
    v_ref(&mut f.w, ksuper, 26);
    nw.object(&mut f.w, c_tfc, 2);                       // #30
    v_ref(&mut f.w, k.contents, 35);
    v_ref(&mut f.w, k.support, 36);
    nw.object(&mut f.w, c_pi, 5);                        // #31
    v_ref(&mut f.w, k.frame, 32);
    v_int(&mut f.w, kpi, 0x7106);
    v_double(&mut f.w, kmin, 0.0);
    v_double(&mut f.w, kmax, 50.0);
    v_double(&mut f.w, kpval, 10.0);
    nsstring(&mut f, cs, kb, "{{0, 0}, {16, 16}}");      // #32
    nsstring(&mut f, cs, kb, "{5, 5}");                  // #33
    nsstring(&mut f, cs, kb, "{{5, 5}, {190, 70}}");     // #34
    nsstring(&mut f, cs, kb, "Box");                     // #35
    nw.object(&mut f.w, c_font, 2);                      // #36
    v_ref(&mut f.w, k.fname, 37);
    v_double(&mut f.w, k.fsize, 11.0);
    nsstring(&mut f, cs, kb, ".AppleSystemUIFont");      // #37
    return finish(&f.w);
}

u64 first_of(const Vec<u8, Heap>& b, u64& r, u64& why) {
    *r = decode_bytes(b, 0, why);
    if (*r == 0) return 0;
    u64 objs = nibcoder.data_objects(*r);
    return objs != 0 && array.count(objs) > 0 ? array.value(objs, 0) : 0;
}
void refused_ctl(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = controls(v);
    u64 o = first_of(&b, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
bool str_is(u64 s, str t) {
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return false;
    u64 x = string.from_str(t);
    bool e = string.equal(s, x);
    object.release(x);
    return e;
}
u64 m1(u64 o, str s, u64 a) { return dispatch.send1(o, sel(s), a); }
u64 m2(u64 o, str s, u64 a, u64 b) { return dispatch.send2(o, sel(s), a, b); }
bool b0(u64 o, str s) { return (m0(o, s) & 0xff) != 0; }
extern "C" geometry.Size stub_size0(u64 o, u64 s) { return geometry.Size{0.0, 0.0}; }
geometry.Size size0(u64 o, str s) {
    @callconv(c) geometry.Size fn(u64, u64) f = stub_size0;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl);
    }
}

// The A9c3 nib: #2 the owner, #3 the records' objects [#7, #25 the
// pop-up's cell], #4 their parents, #7 [a panel template, a main menu, a
// pop-up, a tab view] and their entries; v 400 is whole, 401-415 change
// one thing each (window_tests). The strings follow the objects.
Vec<u8, Heap> windows_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSButton = class(&mut f.w, "NSButton");
    u32 c_NSButtonCell = class(&mut f.w, "NSButtonCell");
    u32 c_NSButtonImageSource = class(&mut f.w, "NSButtonImageSource");
    u32 c_NSClassSwapper = class(&mut f.w, "NSClassSwapper");
    u32 c_NSMenu = class(&mut f.w, "NSMenu");
    u32 c_NSMenuItem = class(&mut f.w, "NSMenuItem");
    u32 c_NSPopUpButton = class(&mut f.w, "NSPopUpButton");
    u32 c_NSPopUpButtonCell = class(&mut f.w, "NSPopUpButtonCell");
    u32 c_NSTabView = class(&mut f.w, "NSTabView");
    u32 c_NSTabViewItem = class(&mut f.w, "NSTabViewItem");
    u32 c_NSView = class(&mut f.w, "NSView");
    u32 c_NSWindowTemplate = class(&mut f.w, "NSWindowTemplate");
    u32 k_NSAction = key(&mut f.w, "NSAction");
    u32 k_NSAllowTruncatedLabels = key(&mut f.w, "NSAllowTruncatedLabels");
    u32 k_NSAllowsKeyEquivalentLocalization = key(&mut f.w, "NSAllowsKeyEquivalentLocalization");
    u32 k_NSAlternateContents = key(&mut f.w, "NSAlternateContents");
    u32 k_NSAlternateImage = key(&mut f.w, "NSAlternateImage");
    u32 k_NSAltersState = key(&mut f.w, "NSAltersState");
    u32 k_NSArrowPosition = key(&mut f.w, "NSArrowPosition");
    u32 k_NSAuxButtonType = key(&mut f.w, "NSAuxButtonType");
    u32 k_NSButtonFlags = key(&mut f.w, "NSButtonFlags");
    u32 k_NSButtonFlags2 = key(&mut f.w, "NSButtonFlags2");
    u32 k_NSCell = key(&mut f.w, "NSCell");
    u32 k_NSCellFlags = key(&mut f.w, "NSCellFlags");
    u32 k_NSCellFlags2 = key(&mut f.w, "NSCellFlags2");
    u32 k_NSContents = key(&mut f.w, "NSContents");
    u32 k_NSControlSize = key(&mut f.w, "NSControlSize");
    u32 k_NSControlView = key(&mut f.w, "NSControlView");
    u32 k_NSDrawsBackground = key(&mut f.w, "NSDrawsBackground");
    u32 k_NSEnabled = key(&mut f.w, "NSEnabled");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSFrameSize = key(&mut f.w, "NSFrameSize");
    u32 k_NSIdentifier = key(&mut f.w, "NSIdentifier");
    u32 k_NSImageName = key(&mut f.w, "NSImageName");
    u32 k_NSIsDisabled = key(&mut f.w, "NSIsDisabled");
    u32 k_NSIsSeparator = key(&mut f.w, "NSIsSeparator");
    u32 k_NSKeyEquiv = key(&mut f.w, "NSKeyEquiv");
    u32 k_NSKeyEquivModMask = key(&mut f.w, "NSKeyEquivModMask");
    u32 k_NSKeyEquivalent = key(&mut f.w, "NSKeyEquivalent");
    u32 k_NSLabel = key(&mut f.w, "NSLabel");
    u32 k_NSMenu = key(&mut f.w, "NSMenu");
    u32 k_NSMenuItem = key(&mut f.w, "NSMenuItem");
    u32 k_NSMenuItemRespectAlignment = key(&mut f.w, "NSMenuItemRespectAlignment");
    u32 k_NSMenuItems = key(&mut f.w, "NSMenuItems");
    u32 k_NSMinSize = key(&mut f.w, "NSMinSize");
    u32 k_NSMnemonicLoc = key(&mut f.w, "NSMnemonicLoc");
    u32 k_NSName = key(&mut f.w, "NSName");
    u32 k_NSNoAutoenable = key(&mut f.w, "NSNoAutoenable");
    u32 k_NSOriginalClassName = key(&mut f.w, "NSOriginalClassName");
    u32 k_NSPeriodicDelay = key(&mut f.w, "NSPeriodicDelay");
    u32 k_NSPeriodicInterval = key(&mut f.w, "NSPeriodicInterval");
    u32 k_NSPreferredEdge = key(&mut f.w, "NSPreferredEdge");
    u32 k_NSScreenRect = key(&mut f.w, "NSScreenRect");
    u32 k_NSSelectedIndex = key(&mut f.w, "NSSelectedIndex");
    u32 k_NSSelectedTabViewItem = key(&mut f.w, "NSSelectedTabViewItem");
    u32 k_NSState = key(&mut f.w, "NSState");
    u32 k_NSSubmenu = key(&mut f.w, "NSSubmenu");
    u32 k_NSSubviews = key(&mut f.w, "NSSubviews");
    u32 k_NSSuperview = key(&mut f.w, "NSSuperview");
    u32 k_NSTabView = key(&mut f.w, "NSTabView");
    u32 k_NSTabViewItems = key(&mut f.w, "NSTabViewItems");
    u32 k_NSTag = key(&mut f.w, "NSTag");
    u32 k_NSTarget = key(&mut f.w, "NSTarget");
    u32 k_NSTitle = key(&mut f.w, "NSTitle");
    u32 k_NSTvFlags = key(&mut f.w, "NSTvFlags");
    u32 k_NSUsesItemFromMenu = key(&mut f.w, "NSUsesItemFromMenu");
    u32 k_NSView = key(&mut f.w, "NSView");
    u32 k_NSViewClass = key(&mut f.w, "NSViewClass");
    u32 k_NSWTFlags = key(&mut f.w, "NSWTFlags");
    u32 k_NSWindowBacking = key(&mut f.w, "NSWindowBacking");
    u32 k_NSWindowClass = key(&mut f.w, "NSWindowClass");
    u32 k_NSWindowCollectionBehavior = key(&mut f.w, "NSWindowCollectionBehavior");
    u32 k_NSWindowIsRestorable = key(&mut f.w, "NSWindowIsRestorable");
    u32 k_NSWindowRect = key(&mut f.w, "NSWindowRect");
    u32 k_NSWindowStrange = key(&mut f.w, "NSWindowStrange");
    u32 k_NSWindowStyleMask = key(&mut f.w, "NSWindowStyleMask");
    u32 k_NSWindowSubtitle = key(&mut f.w, "NSWindowSubtitle");
    u32 k_NSWindowTitle = key(&mut f.w, "NSWindowTitle");
    u32 k_NSWindowView = key(&mut f.w, "NSWindowView");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 38);
    nw.object(&mut f.w, f.c_arr, 3);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 25);
    nw.object(&mut f.w, f.c_arr, 3);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_marr, 1);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_mset, 1);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_arr, 5);  // #7 top
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 8);
    v_ref(&mut f.w, f.k_elem, 16);
    v_ref(&mut f.w, f.k_elem, 24);
    v_ref(&mut f.w, f.k_elem, 30);
    nw.object(&mut f.w, c_NSWindowTemplate, 11 + (v != 402 ? 1 : 0) + (v == 402 ? 1 : 0) + (v == 407 ? 1 : 0) + (v == 408 ? 1 : 0));  // #8 win
    if (v != 402) v_ref(&mut f.w, k_NSWindowClass, v == 401 ? 39 : 40);
    if (v == 402) v_ref(&mut f.w, k_NSWindowClass, 38);
    v_ref(&mut f.w, k_NSWindowRect, 41);
    v_int(&mut f.w, k_NSWindowStyleMask, v == 403 ? 0x10f : 15);
    v_int(&mut f.w, k_NSWindowBacking, v == 404 ? 1 : 2);
    v_int(&mut f.w, k_NSWTFlags, v == 405 ? 0x60781001 : 0x60781000);
    v_ref(&mut f.w, k_NSWindowTitle, 42);
    v_ref(&mut f.w, k_NSWindowView, 9);
    v_ref(&mut f.w, k_NSMinSize, 43);
    v_ref(&mut f.w, k_NSWindowSubtitle, v == 406 ? 44 : 45);
    v_ref(&mut f.w, k_NSScreenRect, 46);
    v_bool(&mut f.w, k_NSWindowIsRestorable, true);
    v_int(&mut f.w, k_NSWindowCollectionBehavior, 256);
    if (v == 407) v_int(&mut f.w, k_NSWindowStrange, 1);
    if (v == 408) v_ref(&mut f.w, k_NSViewClass, 15);
    nw.object(&mut f.w, c_NSView, 2);  // #9 cview
    v_ref(&mut f.w, k_NSFrameSize, 47);
    v_ref(&mut f.w, k_NSSubviews, 10);
    nw.object(&mut f.w, f.c_marr, 3);  // #10 csubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 11);
    v_ref(&mut f.w, f.k_elem, 13);
    nw.object(&mut f.w, c_NSButton, 3);  // #11 chk1
    v_ref(&mut f.w, k_NSFrame, 48);
    v_ref(&mut f.w, k_NSCell, 12);
    v_ref(&mut f.w, k_NSSuperview, 9);
    nw.object(&mut f.w, c_NSButtonCell, 3 + (v != 409 ? 1 : 0) + (v == 409 ? 1 : 0));  // #12 ck1cell
    v_int(&mut f.w, k_NSAuxButtonType, 3);
    v_ref(&mut f.w, k_NSContents, 49);
    if (v != 409) v_ref(&mut f.w, k_NSAlternateImage, 15);
    if (v == 409) v_ref(&mut f.w, k_NSAlternateImage, 50);
    v_ref(&mut f.w, k_NSControlView, 11);
    nw.object(&mut f.w, c_NSButton, 3);  // #13 chk2
    v_ref(&mut f.w, k_NSFrame, 51);
    v_ref(&mut f.w, k_NSCell, 14);
    v_ref(&mut f.w, k_NSSuperview, 9);
    nw.object(&mut f.w, c_NSButtonCell, 4);  // #14 ck2cell
    v_int(&mut f.w, k_NSAuxButtonType, 3);
    v_ref(&mut f.w, k_NSContents, 52);
    v_ref(&mut f.w, k_NSAlternateImage, 15);
    v_ref(&mut f.w, k_NSControlView, 13);
    nw.object(&mut f.w, c_NSButtonImageSource, 1);  // #15 isrc
    v_ref(&mut f.w, k_NSImageName, 50);
    nw.object(&mut f.w, c_NSMenu, 4);  // #16 menu
    v_ref(&mut f.w, k_NSTitle, 53);
    v_ref(&mut f.w, k_NSMenuItems, 17);
    v_ref(&mut f.w, k_NSName, 54);
    v_bool(&mut f.w, k_NSNoAutoenable, true);
    nw.object(&mut f.w, f.c_marr, 4);  // #17 items
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 18);
    v_ref(&mut f.w, f.k_elem, 19);
    v_ref(&mut f.w, f.k_elem, 20);
    nw.object(&mut f.w, c_NSMenuItem, 9);  // #18 i_open
    v_ref(&mut f.w, k_NSTitle, 55);
    v_ref(&mut f.w, k_NSKeyEquiv, 56);
    v_int(&mut f.w, k_NSKeyEquivModMask, v == 410 ? 0x1000000 : 0x120000);
    v_ref(&mut f.w, k_NSAction, 57);
    v_int(&mut f.w, k_NSTag, 5);
    v_int(&mut f.w, k_NSState, 1);
    v_ref(&mut f.w, k_NSMenu, 16);
    v_int(&mut f.w, k_NSMnemonicLoc, v == 411 ? 0 : 0x7fffffff);
    v_bool(&mut f.w, k_NSAllowsKeyEquivalentLocalization, true);
    nw.object(&mut f.w, c_NSMenuItem, 4);  // #19 i_sep
    v_ref(&mut f.w, k_NSTitle, 45);
    v_bool(&mut f.w, k_NSIsSeparator, true);
    v_bool(&mut f.w, k_NSIsDisabled, true);
    v_ref(&mut f.w, k_NSMenu, 16);
    nw.object(&mut f.w, c_NSMenuItem, 6);  // #20 i_more
    v_ref(&mut f.w, k_NSTitle, 58);
    v_ref(&mut f.w, k_NSSubmenu, 21);
    v_ref(&mut f.w, k_NSAction, 59);
    v_ref(&mut f.w, k_NSTarget, 21);
    v_ref(&mut f.w, k_NSMenu, 16);
    v_ref(&mut f.w, k_NSKeyEquiv, 45);
    nw.object(&mut f.w, c_NSMenu, 2);  // #21 sub
    v_ref(&mut f.w, k_NSTitle, 58);
    v_ref(&mut f.w, k_NSMenuItems, 22);
    nw.object(&mut f.w, f.c_marr, 2);  // #22 subitems
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 23);
    nw.object(&mut f.w, c_NSMenuItem, 3);  // #23 i_x
    v_ref(&mut f.w, k_NSTitle, 60);
    v_ref(&mut f.w, k_NSMenu, 21);
    v_bool(&mut f.w, k_NSIsDisabled, true);
    nw.object(&mut f.w, c_NSPopUpButton, 4);  // #24 popup
    v_ref(&mut f.w, k_NSFrame, 61);
    v_ref(&mut f.w, k_NSCell, 25);
    v_bool(&mut f.w, k_NSEnabled, true);
    v_int(&mut f.w, k_NSControlSize, 0);
    nw.object(&mut f.w, v == 413 ? c_NSClassSwapper : c_NSPopUpButtonCell, 19 + (v == 413 ? 1 : 0) + (v == 413 ? 1 : 0));  // #25 pcell
    if (v == 413) v_ref(&mut f.w, f.k_name, 62);
    if (v == 413) v_ref(&mut f.w, k_NSOriginalClassName, 63);
    v_int(&mut f.w, k_NSCellFlags, 0x04400040);
    v_int(&mut f.w, k_NSCellFlags2, 0x20800);
    v_int(&mut f.w, k_NSButtonFlags, 0x6804000);
    v_int(&mut f.w, k_NSButtonFlags2, 1);
    v_ref(&mut f.w, k_NSContents, 45);
    v_ref(&mut f.w, k_NSControlView, 24);
    v_ref(&mut f.w, k_NSMenu, 26);
    v_ref(&mut f.w, k_NSMenuItem, 29);
    v_int(&mut f.w, k_NSSelectedIndex, v == 412 ? 0 : 1);
    v_int(&mut f.w, k_NSArrowPosition, 1);
    v_int(&mut f.w, k_NSPreferredEdge, 3);
    v_int(&mut f.w, k_NSAuxButtonType, 0);
    v_bool(&mut f.w, k_NSAltersState, true);
    v_bool(&mut f.w, k_NSUsesItemFromMenu, true);
    v_int(&mut f.w, k_NSPeriodicDelay, 400);
    v_int(&mut f.w, k_NSPeriodicInterval, 75);
    v_ref(&mut f.w, k_NSKeyEquivalent, 45);
    v_ref(&mut f.w, k_NSAlternateContents, 45);
    v_bool(&mut f.w, k_NSMenuItemRespectAlignment, true);
    nw.object(&mut f.w, c_NSMenu, 2);  // #26 pmenu
    v_ref(&mut f.w, k_NSTitle, 64);
    v_ref(&mut f.w, k_NSMenuItems, 27);
    nw.object(&mut f.w, f.c_marr, 3);  // #27 pitems
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 28);
    v_ref(&mut f.w, f.k_elem, 29);
    nw.object(&mut f.w, c_NSMenuItem, 6);  // #28 p_a
    v_ref(&mut f.w, k_NSTitle, 65);
    v_ref(&mut f.w, k_NSAction, 66);
    v_ref(&mut f.w, k_NSTarget, 25);
    v_ref(&mut f.w, k_NSMenu, 26);
    v_ref(&mut f.w, k_NSKeyEquiv, 45);
    v_int(&mut f.w, k_NSTag, 1);
    nw.object(&mut f.w, c_NSMenuItem, 7);  // #29 p_b
    v_ref(&mut f.w, k_NSTitle, 67);
    v_ref(&mut f.w, k_NSAction, 66);
    v_ref(&mut f.w, k_NSTarget, 25);
    v_ref(&mut f.w, k_NSMenu, 26);
    v_ref(&mut f.w, k_NSKeyEquiv, 45);
    v_int(&mut f.w, k_NSTag, 2);
    v_int(&mut f.w, k_NSState, 1);
    nw.object(&mut f.w, c_NSTabView, 7);  // #30 tabs
    v_ref(&mut f.w, k_NSFrame, 68);
    v_ref(&mut f.w, k_NSSubviews, 31);
    v_int(&mut f.w, k_NSTvFlags, v == 414 ? 1 : 0);
    v_ref(&mut f.w, k_NSTabViewItems, 32);
    v_ref(&mut f.w, k_NSSelectedTabViewItem, v == 415 ? 37 : 34);
    v_bool(&mut f.w, k_NSDrawsBackground, true);
    v_bool(&mut f.w, k_NSAllowTruncatedLabels, true);
    nw.object(&mut f.w, f.c_marr, 2);  // #31 tsubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 36);
    nw.object(&mut f.w, f.c_marr, 3);  // #32 titems
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 33);
    v_ref(&mut f.w, f.k_elem, 34);
    nw.object(&mut f.w, c_NSTabViewItem, 4);  // #33 t1
    v_ref(&mut f.w, k_NSIdentifier, 69);
    v_ref(&mut f.w, k_NSLabel, 49);
    v_ref(&mut f.w, k_NSView, 35);
    v_ref(&mut f.w, k_NSTabView, 30);
    nw.object(&mut f.w, c_NSTabViewItem, 4);  // #34 t2
    v_ref(&mut f.w, k_NSIdentifier, 70);
    v_ref(&mut f.w, k_NSLabel, 52);
    v_ref(&mut f.w, k_NSView, 36);
    v_ref(&mut f.w, k_NSTabView, 30);
    nw.object(&mut f.w, c_NSView, 1);  // #35 tv1
    v_ref(&mut f.w, k_NSFrameSize, 71);
    nw.object(&mut f.w, c_NSView, 2);  // #36 tv2
    v_ref(&mut f.w, k_NSFrameSize, 71);
    v_ref(&mut f.w, k_NSSuperview, 30);
    nw.object(&mut f.w, c_NSTabViewItem, 2);  // #37 t_out
    v_ref(&mut f.w, k_NSIdentifier, 72);
    v_ref(&mut f.w, k_NSLabel, 73);
    nsstring(&mut f, cs, kb, "QPlain");  // #38
    nsstring(&mut f, cs, kb, "QNoWindow");  // #39
    nsstring(&mut f, cs, kb, "NSPanel");  // #40
    nsstring(&mut f, cs, kb, "{{100, 200}, {300, 150}}");  // #41
    nsstring(&mut f, cs, kb, "Prefs");  // #42
    nsstring(&mut f, cs, kb, "{200, 100}");  // #43
    nsstring(&mut f, cs, kb, "Sub");  // #44
    nsstring(&mut f, cs, kb, "");  // #45
    nsstring(&mut f, cs, kb, "{{0, 0}, {1280, 800}}");  // #46
    nsstring(&mut f, cs, kb, "{300, 150}");  // #47
    nsstring(&mut f, cs, kb, "{{5, 5}, {80, 18}}");  // #48
    nsstring(&mut f, cs, kb, "One");  // #49
    nsstring(&mut f, cs, kb, "NSSwitch");  // #50
    nsstring(&mut f, cs, kb, "{{5, 30}, {80, 18}}");  // #51
    nsstring(&mut f, cs, kb, "Two");  // #52
    nsstring(&mut f, cs, kb, "Main");  // #53
    nsstring(&mut f, cs, kb, "_NSMainMenu");  // #54
    nsstring(&mut f, cs, kb, "Open");  // #55
    nsstring(&mut f, cs, kb, "o");  // #56
    nsstring(&mut f, cs, kb, "openIt:");  // #57
    nsstring(&mut f, cs, kb, "More");  // #58
    nsstring(&mut f, cs, kb, "submenuAction:");  // #59
    nsstring(&mut f, cs, kb, "X");  // #60
    nsstring(&mut f, cs, kb, "{{10, 10}, {120, 26}}");  // #61
    nsstring(&mut f, cs, kb, "QHudCell");  // #62
    nsstring(&mut f, cs, kb, "NSPopUpButtonCell");  // #63
    nsstring(&mut f, cs, kb, "OtherViews");  // #64
    nsstring(&mut f, cs, kb, "A");  // #65
    nsstring(&mut f, cs, kb, "_popUpItemAction:");  // #66
    nsstring(&mut f, cs, kb, "B");  // #67
    nsstring(&mut f, cs, kb, "{{0, 0}, {300, 200}}");  // #68
    nsstring(&mut f, cs, kb, "one");  // #69
    nsstring(&mut f, cs, kb, "two");  // #70
    nsstring(&mut f, cs, kb, "{280, 170}");  // #71
    nsstring(&mut f, cs, kb, "out");  // #72
    nsstring(&mut f, cs, kb, "Out");  // #73
    return finish(&f.w);
}

// ---- windows, menus, pop-ups, tab views (A9c3) ------------------------------------------------

void refused_win(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = windows_nib(v);
    u64 o = first_of(&b, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
void window_tests() {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = windows_nib(400);
    u64 top = first_of(&b, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    check.that(r != 0 && top != 0 && array.count(top) == 4, "a window, a menu, a pop-up and a tab view decode");
    check.that(r != 0 && array.count(nibcoder.data_objects(r)) == 1 && array.count(nibcoder.data_parents(r)) == 1,
               "the records' entry for the pop-up's cell (its owner reads it) is dropped");
    if (r != 0 && top != 0 && array.count(top) == 4) {
        u64 w = array.value(top, 0);
        check.that(classes.isa(w) == classes.find_class("NSPanel") && str_is(m0(w, "title"), "Prefs") && m0(w, "styleMask") == 15,
                   "the window: NSPanel, title, style");
        u64 cv = m0(w, "contentView");
        check.that(cv != 0 && classes.isa(cv) == view.view_class() && view.subview_count(cv) == 2, "the window's content view and its two check boxes");
        check.that(!b0(w, "isReleasedWhenClosed") && !b0(w, "hasShadow") && m0(w, "collectionBehavior") == 256,
                   "NSWTFlags: not released when closed, no shadow; collection behaviour");
        check.that(size0(w, "minSize").width == 200.0 && size0(w, "minSize").height == 100.0, "the minimum size");
        if (cv != 0 && view.subview_count(cv) == 2) {
            u64 c1 = view.subview(cv, 0);
            u64 c2 = view.subview(cv, 1);
            check.that(str_is(m0(c1, "title"), "One") && str_is(m0(c2, "title"), "Two"), "two check boxes share one NSButtonImageSource");
        }
        u64 m = array.value(top, 1);
        check.that(str_is(m0(m, "title"), "Main") && m0(m, "numberOfItems") == 3 && !b0(m, "autoenablesItems") &&
                   str_is(menu.nib_name(m), "_NSMainMenu"), "the menu: title, items, no autoenabling, its nib name");
        u64 i0 = m1(m, "itemAtIndex:", 0);
        check.that(str_is(m0(i0, "title"), "Open") && str_is(m0(i0, "keyEquivalent"), "o") && m0(i0, "keyEquivalentModifierMask") == 0x120000,
                   "an item: title, key equivalent, modifiers");
        check.that(m0(i0, "action") == sel("openIt:") && m0(i0, "tag") == 5 && m0(i0, "state") == 1 && m0(i0, "menu") == m,
                   "an item: action, tag, state, its menu");
        check.that(b0(m1(m, "itemAtIndex:", 1), "isSeparatorItem"), "a separator item");
        u64 i2 = m1(m, "itemAtIndex:", 2);
        u64 sub = m0(i2, "submenu");
        check.that(sub != 0 && str_is(m0(sub, "title"), "More") && m0(sub, "numberOfItems") == 1 && m0(sub, "supermenu") == m,
                   "a submenu");
        check.that(m0(i2, "action") == 0 && m0(i2, "target") == 0, "the submenu's item: submenuAction: to its submenu not applied");
        check.that(sub != 0 && !b0(m1(sub, "itemAtIndex:", 0), "isEnabled"), "a disabled item");
        u64 p = array.value(top, 2);
        check.that(classes.isa(p) == classes.find_class("NSPopUpButton") && m0(p, "numberOfItems") == 2 && m0(p, "indexOfSelectedItem") == 1 &&
                   str_is(m0(p, "titleOfSelectedItem"), "B"), "a pop-up: its menu and selected item");
        check.that(m0(p, "controlSize") == 1 && !b0(p, "pullsDown"), "a pop-up: its cell's size");
        u64 pa = m1(p, "itemAtIndex:", 0);
        check.that(m0(pa, "action") == 0 && m0(pa, "target") == 0 && m0(pa, "tag") == 1, "a pop-up's item: _popUpItemAction: to the cell not applied");
        u64 t = array.value(top, 3);
        check.that(m0(t, "numberOfTabViewItems") == 2 && str_is(m0(m0(t, "selectedTabViewItem"), "label"), "Two") && m0(t, "tabViewType") == 0,
                   "a tab view: its items and the selected one");
        u64 t1 = m1(t, "tabViewItemAtIndex:", 0);
        u64 t2 = m1(t, "tabViewItemAtIndex:", 1);
        check.that(view.subview_count(t) == 1 && view.subview(t, 0) == m0(t2, "view") && view.superview(m0(t1, "view")) == 0,
                   "the selected item's view, once, the only subview");
        check.that(str_is(m0(t1, "identifier"), "one") && m0(t1, "tabView") == t && b0(t, "drawsBackground"), "a tab view item: identifier, tab view");
    }
    if (r != 0) fbase.release(r);
    refused_win(401, "class NSWindowTemplate: class QNoWindow (NSWindowClass) is not available", "a window class not available");
    refused_win(402, "class NSWindowTemplate: class QPlain (NSWindowClass) is not a window class", "a window class that is not a window's");
    refused_win(403, "class NSWindowTemplate: NSWindowStyleMask has bits Quasar does not read", "style bits not read");
    refused_win(404, "class NSWindowTemplate: NSWindowBacking is not buffered (2)", "a backing not read");
    refused_win(405, "class NSWindowTemplate: NSWTFlags has bits Quasar does not read", "window flag bits not read");
    refused_win(406, "class NSWindowTemplate: NSWindowSubtitle is not empty (Quasar's windows have no subtitle)", "a subtitle");
    refused_win(407, "class NSWindowTemplate: key NSWindowStrange is not read", "a window key nothing reads");
    refused_win(408, "class NSWindowTemplate: NSViewClass (the window's toolbar) is not read", "a toolbar");
    refused_win(409, "class NSButtonCell: NSAlternateImage is not a reference to an entry", "a string where a button image belongs");
    refused_win(410, "class NSMenuItem: NSKeyEquivModMask has bits Quasar does not read", "modifier bits not read");
    refused_win(411, "class NSMenuItem: NSMnemonicLoc gives a mnemonic, which Quasar does not read", "a mnemonic");
    refused_win(412, "class NSPopUpButtonCell: NSSelectedIndex and NSMenuItem give different items", "a pop-up's selection that disagrees");
    refused_win(413, "class QHudCell (a subclass of NSPopUpButtonCell) is not available", "a program's pop-up cell subclass");
    refused_win(414, "class NSTabView: NSTvFlags has a value Quasar does not read", "a tab view type not read");
    refused_win(415, "class NSTabView: NSSelectedTabViewItem is not one of the tab view's items", "a selected tab that is not the tab view's");
}

// The A9c4a nib: #3 the records' objects [#7, a header cell, a gesture
// recognizer: both read by their owners], #7 [a hidden scroll view with a
// table of two columns, a scroll view with a text view] and their entries;
// v 500 is whole, 502-520 change one thing each (table_tests).
Vec<u8, Heap> tables_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSClassSwapper = class(&mut f.w, "NSClassSwapper");
    u32 c_NSClipView = class(&mut f.w, "NSClipView");
    u32 c_NSCursor = class(&mut f.w, "NSCursor");
    u32 c_NSDictionary = class(&mut f.w, "NSDictionary");
    u32 c_NSImageCell = class(&mut f.w, "NSImageCell");
    u32 c_NSLayoutManager = class(&mut f.w, "NSLayoutManager");
    u32 c_NSMutableString = class(&mut f.w, "NSMutableString");
    u32 c_NSNib = class(&mut f.w, "NSNib");
    u32 c_NSPanGestureRecognizer = class(&mut f.w, "NSPanGestureRecognizer");
    u32 c_NSScrollView = class(&mut f.w, "NSScrollView");
    u32 c_NSScroller = class(&mut f.w, "NSScroller");
    u32 c_NSTableColumn = class(&mut f.w, "NSTableColumn");
    u32 c_NSTableHeaderCell = class(&mut f.w, "NSTableHeaderCell");
    u32 c_NSTableHeaderView = class(&mut f.w, "NSTableHeaderView");
    u32 c_NSTableView = class(&mut f.w, "NSTableView");
    u32 c_NSTextContainer = class(&mut f.w, "NSTextContainer");
    u32 c_NSTextFieldCell = class(&mut f.w, "NSTextFieldCell");
    u32 c_NSTextStorage = class(&mut f.w, "NSTextStorage");
    u32 c_NSTextView = class(&mut f.w, "NSTextView");
    u32 c_NSTextViewSharedData = class(&mut f.w, "NSTextViewSharedData");
    u32 c__NSCornerView = class(&mut f.w, "_NSCornerView");
    u32 k_NS_bytes = key(&mut f.w, "NS.bytes");
    u32 k_NSAction = key(&mut f.w, "NSAction");
    u32 k_NSAlign = key(&mut f.w, "NSAlign");
    u32 k_NSAllowsTypeSelect = key(&mut f.w, "NSAllowsTypeSelect");
    u32 k_NSAnimates = key(&mut f.w, "NSAnimates");
    u32 k_NSAttributes = key(&mut f.w, "NSAttributes");
    u32 k_NSAutomaticallyAdjustsContentInsets = key(&mut f.w, "NSAutomaticallyAdjustsContentInsets");
    u32 k_NSBounds = key(&mut f.w, "NSBounds");
    u32 k_NSCellFlags = key(&mut f.w, "NSCellFlags");
    u32 k_NSCellFlags2 = key(&mut f.w, "NSCellFlags2");
    u32 k_NSColumnAutoresizingStyle = key(&mut f.w, "NSColumnAutoresizingStyle");
    u32 k_NSContentView = key(&mut f.w, "NSContentView");
    u32 k_NSContents = key(&mut f.w, "NSContents");
    u32 k_NSControlAction = key(&mut f.w, "NSControlAction");
    u32 k_NSControlBorderShape = key(&mut f.w, "NSControlBorderShape");
    u32 k_NSControlSize = key(&mut f.w, "NSControlSize");
    u32 k_NSControlTarget = key(&mut f.w, "NSControlTarget");
    u32 k_NSCornerView = key(&mut f.w, "NSCornerView");
    u32 k_NSCurValue = key(&mut f.w, "NSCurValue");
    u32 k_NSCursor = key(&mut f.w, "NSCursor");
    u32 k_NSCursorType = key(&mut f.w, "NSCursorType");
    u32 k_NSDataCell = key(&mut f.w, "NSDataCell");
    u32 k_NSDataSource = key(&mut f.w, "NSDataSource");
    u32 k_NSDefaultParagraphStyle = key(&mut f.w, "NSDefaultParagraphStyle");
    u32 k_NSDelegate = key(&mut f.w, "NSDelegate");
    u32 k_NSDocView = key(&mut f.w, "NSDocView");
    u32 k_NSDraggingSourceMaskForLocal = key(&mut f.w, "NSDraggingSourceMaskForLocal");
    u32 k_NSEnabled = key(&mut f.w, "NSEnabled");
    u32 k_NSFlags = key(&mut f.w, "NSFlags");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSFrameSize = key(&mut f.w, "NSFrameSize");
    u32 k_NSGestureRecognizer_action = key(&mut f.w, "NSGestureRecognizer.action");
    u32 k_NSGestureRecognizer_allowedTouchTypes = key(&mut f.w, "NSGestureRecognizer.allowedTouchTypes");
    u32 k_NSGestureRecognizer_delegate = key(&mut f.w, "NSGestureRecognizer.delegate");
    u32 k_NSGestureRecognizer_target = key(&mut f.w, "NSGestureRecognizer.target");
    u32 k_NSGestureRecognizers = key(&mut f.w, "NSGestureRecognizers");
    u32 k_NSGridStyleMask = key(&mut f.w, "NSGridStyleMask");
    u32 k_NSHScroller = key(&mut f.w, "NSHScroller");
    u32 k_NSHeaderCell = key(&mut f.w, "NSHeaderCell");
    u32 k_NSHeaderClipView = key(&mut f.w, "NSHeaderClipView");
    u32 k_NSHeaderView = key(&mut f.w, "NSHeaderView");
    u32 k_NSHotSpot = key(&mut f.w, "NSHotSpot");
    u32 k_NSIdentifier = key(&mut f.w, "NSIdentifier");
    u32 k_NSIntercellSpacingHeight = key(&mut f.w, "NSIntercellSpacingHeight");
    u32 k_NSIntercellSpacingWidth = key(&mut f.w, "NSIntercellSpacingWidth");
    u32 k_NSIsEditable = key(&mut f.w, "NSIsEditable");
    u32 k_NSIsResizeable = key(&mut f.w, "NSIsResizeable");
    u32 k_NSLMFlags = key(&mut f.w, "NSLMFlags");
    u32 k_NSLayoutManager = key(&mut f.w, "NSLayoutManager");
    u32 k_NSLinkAttributes = key(&mut f.w, "NSLinkAttributes");
    u32 k_NSMagnification = key(&mut f.w, "NSMagnification");
    u32 k_NSMaxMagnification = key(&mut f.w, "NSMaxMagnification");
    u32 k_NSMaxSize = key(&mut f.w, "NSMaxSize");
    u32 k_NSMaxWidth = key(&mut f.w, "NSMaxWidth");
    u32 k_NSMinMagnification = key(&mut f.w, "NSMinMagnification");
    u32 k_NSMinWidth = key(&mut f.w, "NSMinWidth");
    u32 k_NSMinize = key(&mut f.w, "NSMinize");
    u32 k_NSMoreFlags = key(&mut f.w, "NSMoreFlags");
    u32 k_NSNibFileData = key(&mut f.w, "NSNibFileData");
    u32 k_NSNibFileIsKeyed = key(&mut f.w, "NSNibFileIsKeyed");
    u32 k_NSOriginalClassName = key(&mut f.w, "NSOriginalClassName");
    u32 k_NSPanGestureRecognizer_buttonMask = key(&mut f.w, "NSPanGestureRecognizer.buttonMask");
    u32 k_NSPanGestureRecognizer_numberOfTouchesRequired = key(&mut f.w, "NSPanGestureRecognizer.numberOfTouchesRequired");
    u32 k_NSPreferredTextFinderStyle = key(&mut f.w, "NSPreferredTextFinderStyle");
    u32 k_NSResizingMask = key(&mut f.w, "NSResizingMask");
    u32 k_NSRowHeight = key(&mut f.w, "NSRowHeight");
    u32 k_NSScale = key(&mut f.w, "NSScale");
    u32 k_NSScrollAmts = key(&mut f.w, "NSScrollAmts");
    u32 k_NSSharedData = key(&mut f.w, "NSSharedData");
    u32 k_NSString = key(&mut f.w, "NSString");
    u32 k_NSStyle = key(&mut f.w, "NSStyle");
    u32 k_NSSubviews = key(&mut f.w, "NSSubviews");
    u32 k_NSSuperview = key(&mut f.w, "NSSuperview");
    u32 k_NSTCFlags = key(&mut f.w, "NSTCFlags");
    u32 k_NSTVFlags = key(&mut f.w, "NSTVFlags");
    u32 k_NSTableColumns = key(&mut f.w, "NSTableColumns");
    u32 k_NSTableView = key(&mut f.w, "NSTableView");
    u32 k_NSTableViewArchivedReusableViewsKey = key(&mut f.w, "NSTableViewArchivedReusableViewsKey");
    u32 k_NSTableViewGroupRowStyle = key(&mut f.w, "NSTableViewGroupRowStyle");
    u32 k_NSTableViewStyle = key(&mut f.w, "NSTableViewStyle");
    u32 k_NSTarget = key(&mut f.w, "NSTarget");
    u32 k_NSTextCheckingTypes = key(&mut f.w, "NSTextCheckingTypes");
    u32 k_NSTextContainer = key(&mut f.w, "NSTextContainer");
    u32 k_NSTextContainers = key(&mut f.w, "NSTextContainers");
    u32 k_NSTextLayoutManager = key(&mut f.w, "NSTextLayoutManager");
    u32 k_NSTextStorage = key(&mut f.w, "NSTextStorage");
    u32 k_NSTextView = key(&mut f.w, "NSTextView");
    u32 k_NSTvFlags = key(&mut f.w, "NSTvFlags");
    u32 k_NSVScroller = key(&mut f.w, "NSVScroller");
    u32 k_NSWidth = key(&mut f.w, "NSWidth");
    u32 k_NScvFlags = key(&mut f.w, "NScvFlags");
    u32 k_NSsFlags = key(&mut f.w, "NSsFlags");
    u32 k_NSvFlags = key(&mut f.w, "NSvFlags");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 45);
    nw.object(&mut f.w, f.c_arr, 4);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 25);
    v_ref(&mut f.w, f.k_elem, 11);
    nw.object(&mut f.w, f.c_arr, 4);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_marr, 1);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_mset, 1);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_arr, 3);  // #7 top
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 8);
    v_ref(&mut f.w, f.k_elem, 30);
    nw.object(&mut f.w, c_NSScrollView, 14);  // #8 sv
    v_ref(&mut f.w, k_NSFrame, 46);
    v_int(&mut f.w, k_NSvFlags, -2147483630);
    v_int(&mut f.w, k_NSsFlags, v == 502 ? 0x40a12 : 0x20a32);
    v_ref(&mut f.w, k_NSContentView, 12);
    v_ref(&mut f.w, k_NSHScroller, 15);
    v_ref(&mut f.w, k_NSVScroller, 16);
    v_ref(&mut f.w, k_NSHeaderClipView, 17);
    v_ref(&mut f.w, k_NSCornerView, 18);
    v_ref(&mut f.w, k_NSSubviews, 9);
    v_data(&mut f.w, k_NSScrollAmts, v == 503 ? "\x41\x20\x00\x00\x41\x20\x00\x00\x41\x98\x00\x00\x41\xa0\x00\x00" : "\x41\x20\x00\x00\x41\x20\x00\x00\x41\x98\x00\x00\x41\x98\x00\x00");
    v_double(&mut f.w, k_NSMagnification, v == 504 ? 2.0 : 1.0);
    v_double(&mut f.w, k_NSMaxMagnification, 4.0);
    v_double(&mut f.w, k_NSMinMagnification, 0.25);
    v_ref(&mut f.w, k_NSGestureRecognizers, 10);
    nw.object(&mut f.w, f.c_marr, 6);  // #9 svsubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 12);
    v_ref(&mut f.w, f.k_elem, 15);
    v_ref(&mut f.w, f.k_elem, 16);
    v_ref(&mut f.w, f.k_elem, 17);
    v_ref(&mut f.w, f.k_elem, 18);
    nw.object(&mut f.w, f.c_arr, 2);  // #10 gests
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 11);
    nw.object(&mut f.w, c_NSPanGestureRecognizer, 6);  // #11 gest
    v_ref(&mut f.w, k_NSGestureRecognizer_action, v == 505 ? 47 : 48);
    v_ref(&mut f.w, k_NSGestureRecognizer_target, 8);
    v_ref(&mut f.w, k_NSGestureRecognizer_delegate, 8);
    v_int(&mut f.w, k_NSGestureRecognizer_allowedTouchTypes, 1);
    v_int(&mut f.w, k_NSPanGestureRecognizer_buttonMask, 0);
    v_int(&mut f.w, k_NSPanGestureRecognizer_numberOfTouchesRequired, 1);
    nw.object(&mut f.w, c_NSClipView, 8);  // #12 clip
    v_ref(&mut f.w, k_NSFrame, 49);
    v_int(&mut f.w, k_NScvFlags, v == 506 ? 0xc : 4);
    v_ref(&mut f.w, k_NSDocView, 19);
    v_ref(&mut f.w, k_NSSubviews, 13);
    v_ref(&mut f.w, k_NSBounds, 50);
    v_ref(&mut f.w, k_NSCursor, 14);
    v_bool(&mut f.w, k_NSAutomaticallyAdjustsContentInsets, true);
    v_ref(&mut f.w, k_NSSuperview, 8);
    nw.object(&mut f.w, f.c_marr, 2);  // #13 clipsubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 19);
    nw.object(&mut f.w, c_NSCursor, 2);  // #14 cursor0
    v_int(&mut f.w, k_NSCursorType, 0);
    v_ref(&mut f.w, k_NSHotSpot, 51);
    nw.object(&mut f.w, c_NSScroller, 7);  // #15 hs
    v_ref(&mut f.w, k_NSFrame, 52);
    v_int(&mut f.w, k_NSsFlags, 1);
    v_ref(&mut f.w, k_NSAction, 53);
    v_ref(&mut f.w, k_NSTarget, 8);
    v_ref(&mut f.w, k_NSControlAction, 53);
    v_ref(&mut f.w, k_NSControlTarget, 8);
    v_ref(&mut f.w, k_NSSuperview, 8);
    nw.object(&mut f.w, c_NSScroller, 6);  // #16 vs
    v_ref(&mut f.w, k_NSFrame, 54);
    v_int(&mut f.w, k_NSsFlags, v == 507 ? 0x301 : 0x100);
    v_double(&mut f.w, k_NSCurValue, 0.5);
    v_ref(&mut f.w, k_NSAction, 53);
    v_ref(&mut f.w, k_NSTarget, 8);
    v_ref(&mut f.w, k_NSSuperview, 8);
    nw.object(&mut f.w, c_NSClipView, 2);  // #17 hclip
    v_ref(&mut f.w, k_NSFrame, 55);
    v_ref(&mut f.w, k_NSDocView, 23);
    nw.object(&mut f.w, c__NSCornerView, 1);  // #18 corner
    v_ref(&mut f.w, k_NSFrameSize, 56);
    nw.object(&mut f.w, c_NSTableView, 16 + (v != 516 ? 1 : 0) + (v == 517 || v == 518 || v == 519 || v == 520 ? 1 : 0));  // #19 table
    v_ref(&mut f.w, k_NSFrame, 57);
    v_int(&mut f.w, k_NSTvFlags, v == 508 ? -759169023 : -759169024);
    v_ref(&mut f.w, k_NSTableColumns, 22);
    if (v != 516) v_ref(&mut f.w, k_NSHeaderView, 23);
    v_double(&mut f.w, k_NSRowHeight, 20.0);
    v_double(&mut f.w, k_NSIntercellSpacingWidth, 3.0);
    v_double(&mut f.w, k_NSIntercellSpacingHeight, 2.0);
    v_int(&mut f.w, k_NSGridStyleMask, 1);
    v_ref(&mut f.w, k_NSDataSource, v == 509 ? 58 : 59);
    v_int(&mut f.w, k_NSColumnAutoresizingStyle, 4);
    v_bool(&mut f.w, k_NSAllowsTypeSelect, true);
    v_ref(&mut f.w, k_NSCornerView, 18);
    v_int(&mut f.w, k_NSDraggingSourceMaskForLocal, -1);
    v_int(&mut f.w, k_NSTableViewGroupRowStyle, 1);
    v_bool(&mut f.w, k_NSEnabled, true);
    v_int(&mut f.w, k_NSControlSize, 0);
    v_ref(&mut f.w, k_NSSuperview, 12);
    if (v == 517 || v == 518) v_ref(&mut f.w, k_NSTableViewArchivedReusableViewsKey, 20);
    // (A12b) 519: the inset style; 520: not a style.
    if (v == 519 || v == 520) v_int(&mut f.w, k_NSTableViewStyle, v == 519 ? 2 : 7);
    nw.object(&mut f.w, c_NSDictionary, 3);  // #20 reuse
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 60);
    v_ref(&mut f.w, f.k_elem, 21);
    nw.object(&mut f.w, c_NSNib, v == 518 ? 2 : 1);  // #21 cellnib
    v_data(&mut f.w, k_NSNibFileData, "x");
    if (v == 518) v_bool(&mut f.w, k_NSNibFileIsKeyed, true);
    nw.object(&mut f.w, f.c_marr, 3);  // #22 cols
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 24);
    v_ref(&mut f.w, f.k_elem, 27);
    nw.object(&mut f.w, c_NSTableHeaderView, 2);  // #23 hview
    v_ref(&mut f.w, k_NSFrameSize, 61);
    v_ref(&mut f.w, k_NSTableView, 19);
    nw.object(&mut f.w, c_NSTableColumn, 10);  // #24 col1
    v_ref(&mut f.w, k_NSIdentifier, 60);
    v_double(&mut f.w, k_NSWidth, 120.0);
    v_double(&mut f.w, k_NSMinWidth, 40.0);
    v_double(&mut f.w, k_NSMaxWidth, 1000.0);
    v_int(&mut f.w, k_NSResizingMask, 3);
    v_bool(&mut f.w, k_NSIsEditable, true);
    v_bool(&mut f.w, k_NSIsResizeable, true);
    v_ref(&mut f.w, k_NSHeaderCell, 25);
    v_ref(&mut f.w, k_NSDataCell, 26);
    v_ref(&mut f.w, k_NSTableView, 19);
    nw.object(&mut f.w, v == 510 ? c_NSClassSwapper : c_NSTableHeaderCell, 4 + (v == 510 ? 1 : 0) + (v == 510 ? 1 : 0));  // #25 hcell1
    if (v == 510) v_ref(&mut f.w, f.k_name, 62);
    if (v == 510) v_ref(&mut f.w, k_NSOriginalClassName, 63);
    v_ref(&mut f.w, k_NSContents, 64);
    v_int(&mut f.w, k_NSCellFlags, 75497536);
    v_int(&mut f.w, k_NSCellFlags2, 2048);
    v_int(&mut f.w, k_NSControlBorderShape, 2);
    nw.object(&mut f.w, c_NSTextFieldCell, 3);  // #26 dcell1
    v_ref(&mut f.w, k_NSContents, 65);
    v_int(&mut f.w, k_NSCellFlags, 67108928);
    v_int(&mut f.w, k_NSCellFlags2, 2048);
    nw.object(&mut f.w, c_NSTableColumn, 5);  // #27 col2
    v_ref(&mut f.w, k_NSIdentifier, 66);
    v_double(&mut f.w, k_NSWidth, 20.0);
    v_ref(&mut f.w, k_NSHeaderCell, 28);
    v_ref(&mut f.w, k_NSDataCell, 29);
    v_ref(&mut f.w, k_NSTableView, 19);
    nw.object(&mut f.w, c_NSTableHeaderCell, 3);  // #28 hcell2
    v_ref(&mut f.w, k_NSContents, 65);
    v_int(&mut f.w, k_NSCellFlags, 67108928);
    v_int(&mut f.w, k_NSCellFlags2, 2048);
    nw.object(&mut f.w, c_NSImageCell, 6);  // #29 dcell2
    v_int(&mut f.w, k_NSCellFlags, 0);
    v_int(&mut f.w, k_NSCellFlags2, 0);
    v_int(&mut f.w, k_NSAlign, 0);
    v_int(&mut f.w, k_NSScale, 0);
    v_int(&mut f.w, k_NSStyle, 0);
    v_bool(&mut f.w, k_NSAnimates, true);
    nw.object(&mut f.w, c_NSScrollView, 5);  // #30 sv2
    v_ref(&mut f.w, k_NSFrame, 67);
    v_int(&mut f.w, k_NSsFlags, 0x20810);
    v_ref(&mut f.w, k_NSContentView, 32);
    v_ref(&mut f.w, k_NSVScroller, 34);
    v_ref(&mut f.w, k_NSSubviews, 31);
    nw.object(&mut f.w, f.c_marr, 3);  // #31 sv2subs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 32);
    v_ref(&mut f.w, f.k_elem, 34);
    nw.object(&mut f.w, c_NSClipView, 4);  // #32 clip2
    v_ref(&mut f.w, k_NSFrame, 68);
    v_int(&mut f.w, k_NScvFlags, 2);
    v_ref(&mut f.w, k_NSDocView, 35);
    v_ref(&mut f.w, k_NSSubviews, 33);
    nw.object(&mut f.w, f.c_marr, 2);  // #33 clip2subs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 35);
    nw.object(&mut f.w, c_NSScroller, 2);  // #34 vs2
    v_ref(&mut f.w, k_NSFrame, 69);
    v_int(&mut f.w, k_NSsFlags, 0);
    nw.object(&mut f.w, c_NSTextView, 8);  // #35 tv
    v_ref(&mut f.w, k_NSFrame, 68);
    v_int(&mut f.w, k_NSTVFlags, v == 511 ? 0x1c6 : 0xc6);
    v_ref(&mut f.w, k_NSSharedData, 36);
    v_ref(&mut f.w, k_NSTextContainer, 39);
    v_ref(&mut f.w, k_NSMaxSize, 70);
    v_ref(&mut f.w, k_NSMinize, 71);
    v_nil(&mut f.w, k_NSDelegate);
    v_ref(&mut f.w, k_NSSuperview, 32);
    nw.object(&mut f.w, c_NSTextViewSharedData, 5 + (v != 513 ? 1 : 0) + (v == 513 ? 1 : 0));  // #36 sd
    // (R4c) 530: bits 14 and 18, as Platypus's ScriptExec's text views.
    v_int(&mut f.w, k_NSFlags, v == 512 ? 0x8000a01 : (v == 530 ? 0x44a01 : 0xa01));
    v_ref(&mut f.w, k_NSLinkAttributes, 37);
    if (v != 513) v_nil(&mut f.w, k_NSDefaultParagraphStyle);
    if (v == 513) v_ref(&mut f.w, k_NSDefaultParagraphStyle, 72);
    v_int(&mut f.w, k_NSMoreFlags, 1);
    v_int(&mut f.w, k_NSPreferredTextFinderStyle, 0);
    v_int(&mut f.w, k_NSTextCheckingTypes, 0);
    nw.object(&mut f.w, c_NSDictionary, 5);  // #37 ldict
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 73);
    v_ref(&mut f.w, f.k_elem, 38);
    v_ref(&mut f.w, f.k_elem, 74);
    v_int(&mut f.w, f.k_elem, 1);
    nw.object(&mut f.w, c_NSCursor, 2);  // #38 cursor13
    v_int(&mut f.w, k_NSCursorType, v == 515 ? 7 : 13);
    v_ref(&mut f.w, k_NSHotSpot, 75);
    nw.object(&mut f.w, c_NSTextContainer, 6);  // #39 tc
    v_int(&mut f.w, k_NSTCFlags, v == 514 ? 0 : 1);
    v_double(&mut f.w, k_NSWidth, 285.0);
    v_double(&mut f.w, k_NSMinWidth, 15.0);
    v_ref(&mut f.w, k_NSTextView, 35);
    v_ref(&mut f.w, k_NSLayoutManager, 40);
    v_nil(&mut f.w, k_NSTextLayoutManager);
    nw.object(&mut f.w, c_NSLayoutManager, 4);  // #40 lm
    v_int(&mut f.w, k_NSLMFlags, 102);
    v_ref(&mut f.w, k_NSTextContainers, 41);
    v_ref(&mut f.w, k_NSTextStorage, 42);
    v_nil(&mut f.w, k_NSDelegate);
    nw.object(&mut f.w, f.c_marr, 2);  // #41 lmconts
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 39);
    nw.object(&mut f.w, c_NSTextStorage, 3);  // #42 ts
    v_ref(&mut f.w, k_NSString, 44);
    v_ref(&mut f.w, k_NSAttributes, 43);
    v_nil(&mut f.w, k_NSDelegate);
    nw.object(&mut f.w, c_NSDictionary, 3);  // #43 adict
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 74);
    v_int(&mut f.w, f.k_elem, 1);
    nw.object(&mut f.w, c_NSMutableString, 1);  // #44 mstr
    v_data(&mut f.w, k_NS_bytes, "Hello, nib");
    nsstring(&mut f, cs, kb, "QPlain");  // #45
    nsstring(&mut f, cs, kb, "{{0, 0}, {300, 200}}");  // #46
    nsstring(&mut f, cs, kb, "_zoom:");  // #47
    nsstring(&mut f, cs, kb, "_panWithGestureRecognizer:");  // #48
    nsstring(&mut f, cs, kb, "{{1, 1}, {283, 183}}");  // #49
    nsstring(&mut f, cs, kb, "{{0, -17}, {283, 183}}");  // #50
    nsstring(&mut f, cs, kb, "{1, -1}");  // #51
    nsstring(&mut f, cs, kb, "{{1, 184}, {283, 15}}");  // #52
    nsstring(&mut f, cs, kb, "_doScroller:");  // #53
    nsstring(&mut f, cs, kb, "{{284, 1}, {15, 183}}");  // #54
    nsstring(&mut f, cs, kb, "{{1, 0}, {283, 17}}");  // #55
    nsstring(&mut f, cs, kb, "{15, 17}");  // #56
    nsstring(&mut f, cs, kb, "{{0, 0}, {283, 183}}");  // #57
    nsstring(&mut f, cs, kb, "junk");  // #58
    nsstring(&mut f, cs, kb, "$null");  // #59
    nsstring(&mut f, cs, kb, "name");  // #60
    nsstring(&mut f, cs, kb, "{283, 17}");  // #61
    nsstring(&mut f, cs, kb, "QHeaderCell");  // #62
    nsstring(&mut f, cs, kb, "NSTableHeaderCell");  // #63
    nsstring(&mut f, cs, kb, "Name");  // #64
    nsstring(&mut f, cs, kb, "");  // #65
    nsstring(&mut f, cs, kb, "icon");  // #66
    nsstring(&mut f, cs, kb, "{{0, 210}, {300, 100}}");  // #67
    nsstring(&mut f, cs, kb, "{{0, 0}, {285, 100}}");  // #68
    nsstring(&mut f, cs, kb, "{{285, 0}, {15, 100}}");  // #69
    nsstring(&mut f, cs, kb, "{463, 10000000}");  // #70
    nsstring(&mut f, cs, kb, "{285, 100}");  // #71
    nsstring(&mut f, cs, kb, "x");  // #72
    nsstring(&mut f, cs, kb, "NSCursor");  // #73
    nsstring(&mut f, cs, kb, "NSUnderline");  // #74
    nsstring(&mut f, cs, kb, "{8, -8}");  // #75
    return finish(&f.w);
}

// ---- scroll views, tables, text views (A9c4a) ---------------------------------------------

void refused_tbl(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = tables_nib(v);
    u64 o = first_of(&b, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
extern "C" u64 stub_m3(u64 o, u64 s, u64 a, u64 b, u64 c) { return 0; }
u64 m3(u64 o, str s, u64 a, u64 b, u64 c) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64) f = stub_m3;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        return f(o, sl, a, b, c);
    }
}
void table_tests() {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = tables_nib(500);
    u64 top = first_of(&b, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    check.that(r != 0 && top != 0 && array.count(top) == 2, "two scroll views decode, with a table and a text view");
    check.that(r != 0 && array.count(nibcoder.data_objects(r)) == 1, "the records' entries for a header cell and a gesture recognizer are dropped");
    if (r != 0 && top != 0 && array.count(top) == 2) {
        u64 sv = array.value(top, 0);
        check.that(classes.isa(sv) == classes.find_class("NSScrollView") && b0(sv, "isHidden"), "a scroll view, hidden (NSvFlags stored negative)");
        check.that(m0(sv, "borderType") == 2 && b0(sv, "hasVerticalScroller") && b0(sv, "hasHorizontalScroller") && b0(sv, "autohidesScrollers"),
                   "NSsFlags: bezel border, both scrollers, autohiding");
        check.that(d0(sv, "lineScroll") == 19.0 && d0(sv, "pageScroll") == 10.0, "NSScrollAmts: line and page scroll");
        u64 vs = m0(sv, "verticalScroller");
        check.that(vs != 0 && classes.isa(vs) == classes.find_class("NSScroller") && m0(vs, "controlSize") == 1 && m0(vs, "target") == sv,
                   "the nib's vertical scroller: small, its target the scroll view");
        u64 clip = m0(sv, "contentView");
        check.that(clip != 0 && b0(clip, "drawsBackground") && b0(clip, "copiesOnScroll"), "the clip view: NScvFlags");
        u64 t = m0(sv, "documentView");
        check.that(t != 0 && classes.isa(t) == classes.find_class("NSTableView") && m0(t, "numberOfColumns") == 2, "the table and its two columns");
        if (t != 0 && m0(t, "numberOfColumns") == 2) {
            u64 c0 = m1(m0(t, "tableColumns"), "objectAtIndex:", 0);
            u64 c1 = m1(m0(t, "tableColumns"), "objectAtIndex:", 1);
            check.that(str_is(m0(c0, "identifier"), "name") && str_is(m0(c0, "title"), "Name") && d0(c0, "width") == 120.0 &&
                       d0(c0, "minWidth") == 40.0 && b0(c0, "isEditable") && m0(c0, "resizingMask") == 3,
                       "a column: identifier, header cell's title, widths, editable, resizing");
            check.that(str_is(m0(c1, "identifier"), "icon") && d0(c1, "width") == 20.0 && m0(c1, "tableView") == t,
                       "a column with an image data cell (read, not applied)");
        }
        check.that(t != 0 && b0(t, "usesAlternatingRowBackgroundColors") && !b0(t, "allowsMultipleSelection") && b0(t, "allowsEmptySelection") &&
                   !b0(t, "allowsColumnSelection"), "NSTvFlags (stored negative): alternating rows, single selection, empty selection");
        check.that(t != 0 && d0(t, "rowHeight") == 20.0 && m0(t, "gridStyleMask") == 1 && size0(t, "intercellSpacing").width == 3.0 &&
                   size0(t, "intercellSpacing").height == 2.0, "row height, grid, intercell spacing");
        check.that(t != 0 && m0(t, "headerView") != 0 && classes.isa(m0(t, "headerView")) == classes.find_class("NSTableHeaderView") &&
                   m0(t, "dataSource") == 0, "the header view; the \"$null\" data source is none");
        u64 sv2 = array.value(top, 1);
        u64 tv = m0(sv2, "documentView");
        check.that(m0(sv2, "borderType") == 0 && !b0(sv2, "hasHorizontalScroller") && !b0(m0(sv2, "contentView"), "drawsBackground") &&
                   !b0(m0(sv2, "contentView"), "copiesOnScroll"), "the second scroll view: no border, one scroller; its clip view");
        check.that(tv != 0 && classes.isa(tv) == classes.find_class("NSTextView") && str_is(m0(tv, "string"), "Hello, nib"),
                   "a text view with its text storage's text");
        check.that(tv != 0 && !b0(tv, "isEditable") && b0(tv, "isSelectable") && !b0(tv, "drawsBackground"),
                   "the shared data's NSFlags: selectable, not editable, no background");
        check.that(tv != 0 && size0(tv, "maxSize").width == 463.0 && size0(tv, "minSize").height == 100.0, "the text view's sizes");
        u64 ts = tv != 0 ? m0(tv, "textStorage") : 0;
        check.that(ts != 0 && m3(ts, "attribute:atIndex:effectiveRange:", cf("NSUnderline"), 0, 0) != 0,
                   "NSAttributes on the whole text");
    }
    if (r != 0) fbase.release(r);
    b = tables_nib(516);
    top = first_of(&b, &mut r, &mut why);
    u64 t2 = r != 0 && top != 0 ? m0(array.value(top, 0), "documentView") : 0;
    check.that(t2 != 0 && m0(t2, "headerView") == 0, "a table archived without a header view has none");
    check.that(t2 != 0 && m0(t2, "style") == 0 && m0(t2, "effectiveStyle") == 1, "a table without NSTableViewStyle: automatic, full width in effect");
    if (r != 0) fbase.release(r);
    b = tables_nib(519);
    top = first_of(&b, &mut r, &mut why);
    u64 t3 = r != 0 && top != 0 ? m0(array.value(top, 0), "documentView") : 0;
    check.that(t3 != 0 && m0(t3, "style") == 2 && m0(t3, "effectiveStyle") == 2, "NSTableViewStyle: the inset style");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    b = tables_nib(530);
    top = first_of(&b, &mut r, &mut why);
    check.that(r != 0 && top != 0, "(R4c) NSTextViewSharedData NSFlags bits 14 and 18: read, not applied");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    r = 0;
    why = 0;
    refused_tbl(502, "class NSScrollView: NSsFlags has bits Quasar does not read", "scroll view flag bits not read");
    refused_tbl(503, "class NSScrollView: NSScrollAmts gives different amounts for the two directions", "scroll amounts that differ");
    refused_tbl(504, "class NSScrollView: NSMagnification is not 1 (Quasar's scroll views do not magnify)", "a magnification");
    refused_tbl(505, "class NSPanGestureRecognizer: a gesture recognizer with an action Quasar does not read", "a gesture recognizer's action");
    refused_tbl(506, "class NSClipView: NScvFlags has bits Quasar does not read", "clip view flag bits not read");
    refused_tbl(507, "class NSScroller: NSsFlags has bits Quasar does not read", "scroller flag bits not read");
    refused_tbl(508, "class NSTableView: NSTvFlags has bits Quasar does not read", "table flag bits not read");
    refused_tbl(509, "class NSTableView: NSDataSource holds an object, which Quasar does not read", "a data source in the archive");
    refused_tbl(510, "class QHeaderCell (a subclass of NSTableHeaderCell) is not available", "a program's header cell");
    refused_tbl(511, "class NSTextView: NSTVFlags has bits Quasar does not read", "text view flag bits not read");
    refused_tbl(512, "class NSTextViewSharedData: NSFlags has bits Quasar does not read", "shared data flag bits not read");
    refused_tbl(513, "class NSTextViewSharedData: NSDefaultParagraphStyle holds an object, which Quasar does not read", "a default paragraph style");
    refused_tbl(514, "class NSTextContainer: a text container that does not track its text view's width", "a fixed-width text container");
    refused_tbl(515, "class NSCursor: NSCursorType gives a cursor Quasar does not read", "a cursor type not read");
    refused_tbl(520, "class NSTableView: NSTableViewStyle is not an NSTableViewStyle (0 to 4)", "a table style out of range");
    refused_tbl(517, "class NSNib: a nib that is not a keyed archive (NSNibFileIsKeyed)", "an archived cell nib that is not keyed");
    // 518: the table's archived cell nib, registered for its identifier.
    u64 r8 = 0;
    u64 why8 = 0;
    Vec<u8, Heap> b8 = tables_nib(518);
    u64 top8 = first_of(&b8, &mut r8, &mut why8);
    u64 t8 = 0;
    if (r8 != 0 && top8 != 0 && array.count(top8) == 2) t8 = m0(m0(array.value(top8, 0), "contentView"), "documentView");
    u64 nibs8 = t8 != 0 ? m0(t8, "registeredNibsByIdentifier") : 0;
    u64 one8 = nibs8 != 0 && m0(nibs8, "count") == 1 ? m0(m0(nibs8, "allKeys"), "lastObject") : 0;
    check.that(one8 != 0 && str_is(one8, "name") && classes.isa(m1(nibs8, "objectForKey:", one8)) == classes.find_class("NSNib"),
               "a table's archived cell nibs: registered for their identifiers (NSTableViewArchivedReusableViewsKey)");
    if (r8 != 0) fbase.release(r8);
    if (why8 != 0) object.release(why8);
}

// The A9c4b nib: #3 the records' objects [#7, a stack view container read
// by its stack view], #7 [a custom view (NSView) with a view, a split view
// and a stack view, and four constraints, two of them on the standard
// space]; v 600 is whole, 601-618 change one thing each (stack_tests).
Vec<u8, Heap> stack_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSCustomView = class(&mut f.w, "NSCustomView");
    u32 c_NSLayoutConstraint = class(&mut f.w, "NSLayoutConstraint");
    u32 c_NSMutableDictionary = class(&mut f.w, "NSMutableDictionary");
    u32 c_NSSplitView = class(&mut f.w, "NSSplitView");
    u32 c_NSStackView = class(&mut f.w, "NSStackView");
    u32 c_NSStackViewContainer = class(&mut f.w, "NSStackViewContainer");
    u32 c_NSView = class(&mut f.w, "NSView");
    u32 k_NSArrangedSubviews = key(&mut f.w, "NSArrangedSubviews");
    u32 k_NSAutosaveName = key(&mut f.w, "NSAutosaveName");
    u32 k_NSConstant = key(&mut f.w, "NSConstant");
    u32 k_NSConstantV2 = key(&mut f.w, "NSConstantV2");
    u32 k_NSDividerStyle = key(&mut f.w, "NSDividerStyle");
    u32 k_NSDoNotTranslateAutoresizingMask = key(&mut f.w, "NSDoNotTranslateAutoresizingMask");
    u32 k_NSDoesNotArrangeAllSubviews = key(&mut f.w, "NSDoesNotArrangeAllSubviews");
    u32 k_NSFirstAttribute = key(&mut f.w, "NSFirstAttribute");
    u32 k_NSFirstAttributeV2 = key(&mut f.w, "NSFirstAttributeV2");
    u32 k_NSFirstItem = key(&mut f.w, "NSFirstItem");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSFrameSize = key(&mut f.w, "NSFrameSize");
    u32 k_NSHoldingPriorities = key(&mut f.w, "NSHoldingPriorities");
    u32 k_NSIsVertical = key(&mut f.w, "NSIsVertical");
    u32 k_NSLayoutIdentifier = key(&mut f.w, "NSLayoutIdentifier");
    u32 k_NSMultiplier = key(&mut f.w, "NSMultiplier");
    u32 k_NSPriority = key(&mut f.w, "NSPriority");
    u32 k_NSRelation = key(&mut f.w, "NSRelation");
    u32 k_NSSecondAttribute = key(&mut f.w, "NSSecondAttribute");
    u32 k_NSSecondAttributeV2 = key(&mut f.w, "NSSecondAttributeV2");
    u32 k_NSSecondItem = key(&mut f.w, "NSSecondItem");
    u32 k_NSShouldBeArchived = key(&mut f.w, "NSShouldBeArchived");
    u32 k_NSStackViewAlignment = key(&mut f.w, "NSStackViewAlignment");
    u32 k_NSStackViewBeginningContainer = key(&mut f.w, "NSStackViewBeginningContainer");
    u32 k_NSStackViewContainerNonDroppedViews = key(&mut f.w, "NSStackViewContainerNonDroppedViews");
    u32 k_NSStackViewContainerStackView = key(&mut f.w, "NSStackViewContainerStackView");
    u32 k_NSStackViewContainerViewToCustomAfterSpaceMap = key(&mut f.w, "NSStackViewContainerViewToCustomAfterSpaceMap");
    u32 k_NSStackViewContainerVisibilityPriorities = key(&mut f.w, "NSStackViewContainerVisibilityPriorities");
    u32 k_NSStackViewDetachesHiddenViews = key(&mut f.w, "NSStackViewDetachesHiddenViews");
    u32 k_NSStackViewEdgeInsets_bottom = key(&mut f.w, "NSStackViewEdgeInsets.bottom");
    u32 k_NSStackViewEdgeInsets_left = key(&mut f.w, "NSStackViewEdgeInsets.left");
    u32 k_NSStackViewEdgeInsets_right = key(&mut f.w, "NSStackViewEdgeInsets.right");
    u32 k_NSStackViewEdgeInsets_top = key(&mut f.w, "NSStackViewEdgeInsets.top");
    u32 k_NSStackViewEndContainer = key(&mut f.w, "NSStackViewEndContainer");
    u32 k_NSStackViewHasFlatViewHierarchy = key(&mut f.w, "NSStackViewHasFlatViewHierarchy");
    u32 k_NSStackViewHorizontalClippingResistance = key(&mut f.w, "NSStackViewHorizontalClippingResistance");
    u32 k_NSStackViewHorizontalHugging = key(&mut f.w, "NSStackViewHorizontalHugging");
    u32 k_NSStackViewOrientation = key(&mut f.w, "NSStackViewOrientation");
    u32 k_NSStackViewSecondaryAlignment = key(&mut f.w, "NSStackViewSecondaryAlignment");
    u32 k_NSStackViewSpacing = key(&mut f.w, "NSStackViewSpacing");
    u32 k_NSStackViewVerticalClippingResistance = key(&mut f.w, "NSStackViewVerticalClippingResistance");
    u32 k_NSStackViewVerticalHugging = key(&mut f.w, "NSStackViewVerticalHugging");
    u32 k_NSStackViewdistribution = key(&mut f.w, "NSStackViewdistribution");
    u32 k_NSSubviews = key(&mut f.w, "NSSubviews");
    u32 k_NSSuperview = key(&mut f.w, "NSSuperview");
    u32 k_NSSymbolicConstant = key(&mut f.w, "NSSymbolicConstant");
    u32 k_NSViewConstraints = key(&mut f.w, "NSViewConstraints");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 33);
    nw.object(&mut f.w, f.c_arr, 3);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 29);
    nw.object(&mut f.w, f.c_arr, 3);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_marr, 1);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_mset, 1);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_arr, 2);  // #7 top
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 8);
    nw.object(&mut f.w, c_NSCustomView, 4);  // #8 root
    v_ref(&mut f.w, f.k_name, 34);
    v_ref(&mut f.w, k_NSFrame, 35);
    v_ref(&mut f.w, k_NSSubviews, 9);
    v_ref(&mut f.w, k_NSViewConstraints, 10);
    nw.object(&mut f.w, f.c_marr, 4);  // #9 rsubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 16);
    v_ref(&mut f.w, f.k_elem, 17);
    v_ref(&mut f.w, f.k_elem, 25);
    nw.object(&mut f.w, f.c_marr, 5);  // #10 rcons
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 11);
    v_ref(&mut f.w, f.k_elem, 12);
    v_ref(&mut f.w, f.k_elem, 13);
    v_ref(&mut f.w, f.k_elem, 14);
    nw.object(&mut f.w, c_NSLayoutConstraint, 8);  // #11 c1
    v_ref(&mut f.w, k_NSFirstItem, 16);
    v_int(&mut f.w, k_NSFirstAttribute, v == 601 ? 13 : 5);
    v_int(&mut f.w, k_NSFirstAttributeV2, v == 601 ? 13 : 5);
    v_ref(&mut f.w, k_NSSecondItem, 8);
    v_int(&mut f.w, k_NSSecondAttribute, 5);
    v_int(&mut f.w, k_NSSecondAttributeV2, 5);
    v_ref(&mut f.w, k_NSSymbolicConstant, v == 603 ? 36 : 37);
    v_bool(&mut f.w, k_NSShouldBeArchived, true);
    nw.object(&mut f.w, c_NSLayoutConstraint, 8);  // #12 c2
    v_ref(&mut f.w, k_NSFirstItem, v == 615 ? 15 : 16);
    v_int(&mut f.w, k_NSFirstAttribute, 7);
    v_int(&mut f.w, k_NSFirstAttributeV2, 7);
    v_double(&mut f.w, k_NSConstant, 100.0);
    v_double(&mut f.w, k_NSConstantV2, v == 602 ? 99.0 : 100.0);
    v_int(&mut f.w, k_NSPriority, v == 614 ? 0 : 750);
    v_ref(&mut f.w, k_NSLayoutIdentifier, 38);
    v_bool(&mut f.w, k_NSShouldBeArchived, true);
    // 617: c3 by baselines with the standard space (refused); 618: by
    // baselines with no constant.
    nw.object(&mut f.w, c_NSLayoutConstraint, v == 618 ? 7 : 8);  // #13 c3
    v_ref(&mut f.w, k_NSFirstItem, 25);
    v_int(&mut f.w, k_NSFirstAttribute, v >= 617 ? 12 : 3);
    v_int(&mut f.w, k_NSFirstAttributeV2, v >= 617 ? 12 : 3);
    v_ref(&mut f.w, k_NSSecondItem, 16);
    v_int(&mut f.w, k_NSSecondAttribute, v >= 617 ? 11 : 4);
    v_int(&mut f.w, k_NSSecondAttributeV2, v >= 617 ? 11 : 4);
    if (v != 618) v_ref(&mut f.w, k_NSSymbolicConstant, 37);
    v_bool(&mut f.w, k_NSShouldBeArchived, true);
    nw.object(&mut f.w, c_NSLayoutConstraint, 9);  // #14 c4
    v_ref(&mut f.w, k_NSFirstItem, 17);
    v_int(&mut f.w, k_NSFirstAttribute, 7);
    v_int(&mut f.w, k_NSFirstAttributeV2, 7);
    v_ref(&mut f.w, k_NSSecondItem, 8);
    v_int(&mut f.w, k_NSSecondAttribute, 7);
    v_int(&mut f.w, k_NSSecondAttributeV2, 7);
    v_double(&mut f.w, k_NSMultiplier, 0.5);
    v_int(&mut f.w, k_NSRelation, v == 604 ? 2 : 1);
    v_bool(&mut f.w, k_NSShouldBeArchived, true);
    nw.object(&mut f.w, f.c_custom, 1);  // #15 junk
    v_ref(&mut f.w, f.k_name, 33);
    nw.object(&mut f.w, c_NSView, 3);  // #16 lbl
    v_ref(&mut f.w, k_NSFrame, 39);
    v_ref(&mut f.w, k_NSSuperview, 8);
    v_bool(&mut f.w, k_NSDoNotTranslateAutoresizingMask, true);
    nw.object(&mut f.w, c_NSSplitView, 8 + (v != 616 ? 1 : 0) + (v == 605 ? 1 : 0));  // #17 split
    v_ref(&mut f.w, k_NSFrame, 40);
    v_ref(&mut f.w, k_NSSuperview, 8);
    v_ref(&mut f.w, k_NSSubviews, 18);
    v_bool(&mut f.w, k_NSIsVertical, true);
    if (v != 616) v_int(&mut f.w, k_NSDividerStyle, v == 606 ? 4 : 2);
    v_ref(&mut f.w, k_NSArrangedSubviews, v == 607 ? 19 : 18);
    v_bool(&mut f.w, k_NSDoesNotArrangeAllSubviews, true);
    v_ref(&mut f.w, k_NSHoldingPriorities, 22);
    v_ref(&mut f.w, k_NSAutosaveName, 41);
    if (v == 605) v_ref(&mut f.w, k_NSViewConstraints, 20);
    nw.object(&mut f.w, f.c_marr, 3);  // #18 ssubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 23);
    v_ref(&mut f.w, f.k_elem, 24);
    nw.object(&mut f.w, f.c_marr, 2);  // #19 sarr1
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 23);
    nw.object(&mut f.w, f.c_marr, 2);  // #20 scons
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 21);
    nw.object(&mut f.w, c_NSLayoutConstraint, 6);  // #21 c5
    v_ref(&mut f.w, k_NSFirstItem, 16);
    v_int(&mut f.w, k_NSFirstAttribute, 7);
    v_int(&mut f.w, k_NSFirstAttributeV2, 7);
    v_double(&mut f.w, k_NSConstant, 50.0);
    v_double(&mut f.w, k_NSConstantV2, 50.0);
    v_bool(&mut f.w, k_NSShouldBeArchived, true);
    nw.object(&mut f.w, c_NSMutableDictionary, 1);  // #22 hold
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, c_NSView, 2);  // #23 pa
    v_ref(&mut f.w, k_NSFrame, 42);
    v_ref(&mut f.w, k_NSSuperview, 17);
    nw.object(&mut f.w, c_NSView, 2);  // #24 pb
    v_ref(&mut f.w, k_NSFrame, 43);
    v_ref(&mut f.w, k_NSSuperview, 17);
    nw.object(&mut f.w, c_NSStackView, 21 + (v == 613 ? 1 : 0));  // #25 stack
    v_ref(&mut f.w, k_NSFrame, 44);
    v_ref(&mut f.w, k_NSSuperview, 8);
    v_ref(&mut f.w, k_NSSubviews, 28);
    v_bool(&mut f.w, k_NSDoNotTranslateAutoresizingMask, true);
    v_int(&mut f.w, k_NSStackViewOrientation, 1);
    v_int(&mut f.w, k_NSStackViewAlignment, 5);
    v_int(&mut f.w, k_NSStackViewSecondaryAlignment, 1);
    v_int(&mut f.w, k_NSStackViewdistribution, v == 611 ? 7 : 2);
    v_double(&mut f.w, k_NSStackViewSpacing, 6.0);
    v_double(&mut f.w, k_NSStackViewEdgeInsets_top, 1.0);
    v_double(&mut f.w, k_NSStackViewEdgeInsets_left, 2.0);
    v_double(&mut f.w, k_NSStackViewEdgeInsets_bottom, 3.0);
    v_double(&mut f.w, k_NSStackViewEdgeInsets_right, 4.0);
    v_bool(&mut f.w, k_NSStackViewDetachesHiddenViews, true);
    v_bool(&mut f.w, k_NSStackViewHasFlatViewHierarchy, v != 609);
    v_double(&mut f.w, k_NSStackViewHorizontalHugging, 249.0);
    v_double(&mut f.w, k_NSStackViewVerticalHugging, 251.0);
    v_double(&mut f.w, k_NSStackViewHorizontalClippingResistance, v == 608 ? 500.0 : 1000.0);
    v_double(&mut f.w, k_NSStackViewVerticalClippingResistance, 1000.0);
    v_ref(&mut f.w, k_NSStackViewBeginningContainer, 29);
    v_ref(&mut f.w, k_NSViewConstraints, 26);
    if (v == 613) v_ref(&mut f.w, k_NSStackViewEndContainer, 30);
    nw.object(&mut f.w, f.c_marr, 2);  // #26 stcons
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 27);
    nw.object(&mut f.w, c_NSLayoutConstraint, 6);  // #27 c6
    v_ref(&mut f.w, k_NSFirstItem, 31);
    v_int(&mut f.w, k_NSFirstAttribute, 7);
    v_int(&mut f.w, k_NSFirstAttributeV2, 7);
    v_double(&mut f.w, k_NSConstant, 40.0);
    v_double(&mut f.w, k_NSConstantV2, 40.0);
    v_bool(&mut f.w, k_NSShouldBeArchived, true);
    nw.object(&mut f.w, f.c_marr, 3);  // #28 stsubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 31);
    v_ref(&mut f.w, f.k_elem, 32);
    nw.object(&mut f.w, c_NSStackViewContainer, 5 + (v == 610 ? 1 : 0));  // #29 cont
    v_ref(&mut f.w, k_NSFrameSize, 45);
    v_ref(&mut f.w, k_NSStackViewContainerNonDroppedViews, 28);
    v_ref(&mut f.w, k_NSStackViewContainerStackView, v == 612 ? 15 : 25);
    if (v == 610) v_ref(&mut f.w, k_NSStackViewContainerViewToCustomAfterSpaceMap, 22);
    v_nil(&mut f.w, k_NSStackViewContainerVisibilityPriorities);
    v_bool(&mut f.w, k_NSDoNotTranslateAutoresizingMask, true);
    nw.object(&mut f.w, c_NSStackViewContainer, 1);  // #30 cont2
    v_ref(&mut f.w, k_NSStackViewContainerNonDroppedViews, 28);
    nw.object(&mut f.w, c_NSView, 2);  // #31 s1
    v_ref(&mut f.w, k_NSFrame, 46);
    v_ref(&mut f.w, k_NSSuperview, 25);
    nw.object(&mut f.w, c_NSView, 2);  // #32 s2
    v_ref(&mut f.w, k_NSFrame, 47);
    v_ref(&mut f.w, k_NSSuperview, 25);
    nsstring(&mut f, cs, kb, "QPlain");  // #33
    nsstring(&mut f, cs, kb, "NSView");  // #34
    nsstring(&mut f, cs, kb, "{{0, 0}, {400, 300}}");  // #35
    nsstring(&mut f, cs, kb, "NSWide");  // #36
    nsstring(&mut f, cs, kb, "NSSpace");  // #37
    nsstring(&mut f, cs, kb, "labelWidth");  // #38
    nsstring(&mut f, cs, kb, "{{20, 260}, {100, 20}}");  // #39
    nsstring(&mut f, cs, kb, "{{20, 20}, {200, 200}}");  // #40
    nsstring(&mut f, cs, kb, "splitter");  // #41
    nsstring(&mut f, cs, kb, "{{0, 0}, {99, 200}}");  // #42
    nsstring(&mut f, cs, kb, "{{100, 0}, {100, 200}}");  // #43
    nsstring(&mut f, cs, kb, "{{240, 20}, {140, 200}}");  // #44
    nsstring(&mut f, cs, kb, "{140, 200}");  // #45
    nsstring(&mut f, cs, kb, "{{0, 0}, {40, 20}}");  // #46
    nsstring(&mut f, cs, kb, "{{0, 30}, {60, 20}}");  // #47
    return finish(&f.w);
}

// ---- constraints, split views, stack views (A9c4b) ---------------------------------------

void refused_stk(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = stack_nib(v);
    u64 o = first_of(&b, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
// The constraint of root's with first item a and first attribute aa.
u64 constraint_of(u64 root, u64 a, i64 aa) {
    u64 cs = m0(root, "constraints");
    for (i64 i = 0; cs != 0 && i < array.count(cs); i++) {
        u64 k = array.value(cs, i);
        if (layout.quasar_NSLayoutConstraint_firstItem(k, 0) == a && layout.quasar_NSLayoutConstraint_firstAttribute(k, 0) == aa) return k;
    }
    return 0;
}
void stack_tests() {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = stack_nib(600);
    u64 top = first_of(&b, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    check.that(r != 0 && top != 0 && array.count(top) == 1, "a custom view with constraints, a split view and a stack view decodes");
    check.that(r != 0 && array.count(nibcoder.data_objects(r)) == 1, "the records' entry for the stack view container is dropped");
    if (r != 0 && top != 0 && array.count(top) == 1) {
        u64 root = array.value(top, 0);
        u64 subs = m0(root, "subviews");
        u64 lbl = array.value(subs, 0);
        u64 split = array.value(subs, 1);
        u64 stack = array.value(subs, 2);
        check.that(array.count(m0(root, "constraints")) == 4, "the custom view's four constraints are installed on it (one names the view itself)");
        u64 c1 = constraint_of(root, lbl, layout.LEADING);
        check.that(c1 != 0 && layout.quasar_NSLayoutConstraint_secondItem(c1, 0) == root && layout.quasar_NSLayoutConstraint_constant(c1, 0) == 20.0 &&
                   layout.quasar_NSLayoutConstraint_isActive(c1, 0) != 0 && layout.quasar_NSLayoutConstraint_multiplier(c1, 0) == 1.0,
                   "the standard space to the superview's edge: 20; the multiplier 1 when absent");
        u64 c2 = constraint_of(root, lbl, layout.WIDTH);
        check.that(c2 != 0 && layout.quasar_NSLayoutConstraint_secondItem(c2, 0) == 0 && layout.quasar_NSLayoutConstraint_constant(c2, 0) == 100.0 &&
                   layout.quasar_NSLayoutConstraint_priority(c2, 0) == 750.0 && layout.quasar_NSLayoutConstraint_relation(c2, 0) == layout.EQUAL &&
                   str_is(layout.quasar_NSLayoutConstraint_identifier(c2, 0), "labelWidth"), "a width constant at priority 750 with an identifier");
        u64 c3 = constraint_of(root, stack, layout.TOP);
        check.that(c3 != 0 && layout.quasar_NSLayoutConstraint_secondAttribute(c3, 0) == layout.BOTTOM && layout.quasar_NSLayoutConstraint_constant(c3, 0) == 8.0,
                   "the standard space between siblings: 8");
        u64 c4 = constraint_of(root, split, layout.WIDTH);
        check.that(c4 != 0 && layout.quasar_NSLayoutConstraint_multiplier(c4, 0) == 0.5 && layout.quasar_NSLayoutConstraint_relation(c4, 0) == layout.GREATER &&
                   layout.quasar_NSLayoutConstraint_priority(c4, 0) == 1000.0, "a multiplier and a relation; the priority required when absent");
        check.that(container.quasar_NSSplitView_isVertical(split, 0) != 0 && container.quasar_NSSplitView_dividerStyle(split, 0) == 2 &&
                   array.count(m0(split, "subviews")) == 2, "the split view: vertical, thin dividers, both subviews arranged");
        geometry.Rect pb = view.frame(array.value(m0(split, "subviews"), 1));
        check.that(pb.origin.x == 100.0 && pb.size.width == 100.0 && pb.size.height == 200.0,
                   "the split view's subviews keep their archived frames (not divided again)");
        u64 arr = container.quasar_NSStackView_arrangedSubviews(stack, 0);
        check.that(arr != 0 && array.count(arr) == 2 && array.count(m0(stack, "subviews")) == 2, "the stack view's two arranged views, its subviews once");
        check.that(container.quasar_NSStackView_orientation(stack, 0) == 1 && container.quasar_NSStackView_alignment(stack, 0) == layout.LEADING &&
                   container.quasar_NSStackView_distribution(stack, 0) == 2 && container.quasar_NSStackView_spacing(stack, 0) == 6.0,
                   "the stack view: vertical, leading, fill equally, spacing");
        u64 sc = m0(stack, "constraints");
        check.that(sc != 0 && array.count(sc) == 1 && layout.quasar_NSLayoutConstraint_firstItem(array.value(sc, 0), 0) == array.value(arr, 0),
                   "the stack view's own constraint on an arranged view, installed after the views are arranged");
        geometry.Rect ins = container.quasar_NSStackView_edgeInsets(stack, 0);
        check.that(ins.origin.x == 1.0 && ins.origin.y == 2.0 && ins.size.width == 3.0 && ins.size.height == 4.0 &&
                   container.quasar_NSStackView_huggingPriority(stack, 0, 0) == 249.0 && container.quasar_NSStackView_huggingPriority(stack, 0, 1) == 251.0,
                   "the stack view's insets and hugging priorities");
    }
    if (r != 0) fbase.release(r);
    b = stack_nib(616);
    top = first_of(&b, &mut r, &mut why);
    u64 sp = r != 0 && top != 0 ? array.value(m0(array.value(top, 0), "subviews"), 1) : 0;
    check.that(sp != 0 && container.quasar_NSSplitView_dividerStyle(sp, 0) == 1, "a split view without NSDividerStyle has thick dividers");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    refused_stk(601, "class NSLayoutConstraint: a constraint attribute Quasar does not provide (it provides left, right, top, bottom, leading, trailing, width, height, centerX, centerY, lastBaseline, firstBaseline)", "a margin constraint (leftMargin)");
    refused_stk(617, "class NSLayoutConstraint: NSSymbolicConstant on a baseline (Quasar's standard spaces are between edges)", "the standard space between baselines");
    b = stack_nib(618);
    top = first_of(&b, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    u64 bc = r != 0 && top != 0 ? constraint_of(array.value(top, 0), array.value(m0(array.value(top, 0), "subviews"), 2), layout.FIRST_BASELINE) : 0;
    check.that(bc != 0 && layout.quasar_NSLayoutConstraint_secondAttribute(bc, 0) == layout.LAST_BASELINE && layout.quasar_NSLayoutConstraint_constant(bc, 0) == 0.0 &&
               layout.quasar_NSLayoutConstraint_secondItem(bc, 0) == array.value(m0(array.value(top, 0), "subviews"), 0),
               "a constraint between baselines (firstBaseline to lastBaseline, no constant) decodes");
    if (r != 0) fbase.release(r);
    refused_stk(602, "class NSLayoutConstraint: the constraint's archived attributes or constants disagree", "constants archived twice that disagree");
    refused_stk(603, "class NSLayoutConstraint: NSSymbolicConstant is not the standard space between two items", "a symbolic constant not read");
    refused_stk(604, "class NSLayoutConstraint: NSRelation is not a relation", "a relation");
    refused_stk(605, "class NSSplitView: a constraint whose items are not in the view's subtree", "a constraint outside the view's subtree");
    refused_stk(606, "class NSSplitView: NSDividerStyle is not a divider style", "a divider style");
    refused_stk(607, "class NSSplitView: a split view that does not arrange all its subviews", "a split view arranging some subviews");
    refused_stk(608, "class NSStackView: a stack view clipping resistance that is not required", "a clipping resistance");
    refused_stk(609, "class NSStackView: a stack view whose views are not its subviews", "a stack view without a flat hierarchy");
    refused_stk(610, "class NSStackViewContainer: custom spacing or visibility priorities in a stack view, which Quasar does not read", "custom spacing");
    refused_stk(611, "class NSStackView: NSStackViewdistribution is not a distribution", "a distribution");
    refused_stk(612, "class NSStackViewContainer: a stack view container of another stack view", "a container of another stack view");
    refused_stk(613, "class NSStackView: a stack view with views in the centre or trailing gravity areas, which Quasar does not provide", "a trailing gravity area");
    refused_stk(614, "class NSLayoutConstraint: NSPriority is not a priority", "a priority of 0");
    refused_stk(615, "class NSLayoutConstraint: a constraint item that is not a view", "a constraint item that is not a view");
}

void control_tests() {
    define_qbutton();
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b1 = controls(300);
    u64 btn = first_of(&b1, &mut r, &mut why);
    check.that(r != 0 && btn != 0 && classes.isa(btn) == classes.find_class("NSButton"), "a button decodes");
    if (btn != 0) {
        u64 cell = m0(btn, "cell");
        check.that(cell != 0 && classes.isa(cell) == classes.find_class("NSButtonCell") && m0(cell, "controlView") == btn,
                   "its cell, with the button as control view");
        check.that(frame_is(btn, 1.0, 2.0, 80.0, 30.0), "the button's frame");
        check.that(str_is(m0(btn, "title"), "Go") && str_is(m0(btn, "alternateTitle"), "Alt") && str_is(m0(btn, "keyEquivalent"), "\r"),
                   "title, alternate title, key equivalent");
        check.that(m0(btn, "state") == 1 && !b0(btn, "isEnabled"), "NSCellFlags: state on, disabled");
        check.that(m0(btn, "controlSize") == 1 && m0(btn, "alignment") == 2, "NSCellFlags2: small, centred");
        check.that(m0(btn, "imagePosition") == 2 && b0(btn, "isBordered"), "NSButtonFlags: image left, bordered");
        check.that(m0(btn, "tag") == 7 && m0(btn, "action") == sel("doIt:") && b0(btn, "isContinuous"), "tag, action, continuous");
        check.that(d0(m0(btn, "font"), "pointSize") == 11.0, "the cell's font");
    }
    if (r != 0) fbase.release(r);

    Vec<u8, Heap> b2 = controls(301);
    u64 qb = first_of(&b2, &mut r, &mut why);
    check.that(qb != 0 && classes.isa(qb) == QBUTTON_class() && str_is(m0(qb, "title"), "Q") && frame_is(qb, 3.0, 4.0, 50.0, 20.0),
               "a program's button subclass decodes with its cell");
    unsafe { check.that(QBUTTON_INITS == 0, "its -initWithFrame: override is not run"); }
    if (r != 0) fbase.release(r);

    Vec<u8, Heap> b3 = fields_nib(0);
    u64 list = first_of(&b3, &mut r, &mut why);
    check.that(r != 0 && list != 0 && array.count(list) == 6, "a text field, a formatter and values decode");
    if (r != 0 && list != 0) {
        u64 tf = array.value(list, 0);
        check.that(str_is(m0(tf, "stringValue"), "hello") && b0(tf, "isEditable") && b0(tf, "isSelectable") && b0(tf, "isBezeled"),
                   "a text field: value, editable, selectable, bezeled");
        check.that(m0(tf, "alignment") == 1 && str_is(m0(tf, "placeholderString"), "type") && b0(tf, "drawsBackground"),
                   "a text field: right aligned, placeholder, background");
        check.that(b0(m0(tf, "cell"), "sendsActionOnEndEditing") && d0(m0(tf, "textColor"), "whiteComponent") == 0.5,
                   "a text field: sends on end editing, text colour");
        u64 fm = array.value(list, 1);
        check.that(m0(m0(fm, "maximum"), "integerValue") == 10 && !b0(fm, "allowsFloats") &&
                   str_is(m0(m0(fm, "locale"), "localeIdentifier"), "en_US"),
                   "a number formatter from NS.attributes");
        check.that(d0(array.value(list, 2), "doubleValue") == -1.25, "an NSDecimalNumberPlaceholder as its value");
        u64 ats = array.value(list, 3);
        u64 ps = array.value(list, 5);
        check.that(str_is(m0(ats, "string"), "NaN") && m0(ps, "alignment") == 2 && m0(ps, "lineBreakMode") == 4,
                   "an attributed string; a paragraph style");
        check.that(str_is(m0(array.value(list, 4), "localeIdentifier"), "en_US"), "a locale");
        check.that(m0(m0(tf, "cell"), "formatter") == fm && m0(tf, "formatter") == fm, "(A13b) the cell's NSFormatter is its formatter");
    }
    if (r != 0) fbase.release(r);

    Vec<u8, Heap> b4 = owners_nib();
    u64 own = first_of(&b4, &mut r, &mut why);
    check.that(r != 0 && own != 0 && array.count(own) == 6, "controls that read their cells, a box, a progress indicator");
    if (r != 0 && own != 0) {
        u64 sl = array.value(own, 0);
        check.that(d0(sl, "doubleValue") == 5.0 && d0(sl, "maxValue") == 20.0 && m0(sl, "numberOfTickMarks") == 9 && !b0(sl, "isVertical"),
                   "a slider from its NSSliderCell");
        u64 st = array.value(own, 1);
        check.that(d0(st, "doubleValue") == 4.0 && d0(st, "maxValue") == 10.0 && d0(st, "increment") == 0.5 && b0(st, "valueWraps"),
                   "a stepper from its NSStepperCell");
        u64 sg = array.value(own, 2);
        check.that(m0(sg, "segmentCount") == 2 && str_is(m1(sg, "labelForSegment:", 1), "Two") && m1(sg, "tagForSegment:", 0) == 3 &&
                   m0(sg, "selectedSegment") == 1 && m0(sg, "segmentStyle") == 1,
                   "a segmented control from its NSSegmentedCell and NSSegmentItems");
        u64 iv = array.value(own, 3);
        check.that(m0(iv, "imageAlignment") == 2 && m0(iv, "imageScaling") == 3 && b0(iv, "isEditable") && b0(iv, "refusesFirstResponder"),
                   "an image view from its NSImageCell");
        u64 bx = array.value(own, 4);
        geometry.Size mg = size0(bx, "contentViewMargins");
        u64 bsubs = m0(bx, "subviews");
        check.that(str_is(m0(bx, "title"), "Box") && m0(bx, "titlePosition") == 2 && m0(bx, "contentView") != 0 &&
                   mg.width == 5.0 && mg.height == 5.0 && bsubs != 0 && array.count(bsubs) == 1,
                   "a box: title, position, content view (once), margins");
        u64 pi = array.value(own, 5);
        check.that(b0(pi, "isIndeterminate") && m0(pi, "style") == 1 && !b0(pi, "isDisplayedWhenStopped") && m0(pi, "controlSize") == 1 &&
                   d0(pi, "maxValue") == 50.0 && d0(pi, "doubleValue") == 10.0,
                   "a progress indicator from NSpiFlags and its values");
    }
    if (r != 0) fbase.release(r);

    Vec<u8, Heap> b5 = controls(304);
    u64 img = first_of(&b5, &mut r, &mut why);
    check.that(r != 0 && img != 0 && nsimage.is_image(img), "an image with a TIFF rep decodes");
    if (img != 0) {
        u64 reps = m0(img, "representations");
        u64 rep = reps != 0 && array.count(reps) == 1 ? array.value(reps, 0) : 0;
        u64[4] px = {0, 0, 0, 0};
        u64[4] px2 = {0, 0, 0, 0};
        if (rep != 0) {
            unsafe {
                nsimage.quasar_NSBitmapImageRep_getPixel(rep, 0, u64(usize(addr(&mut px[0]))), 0, 0);
                nsimage.quasar_NSBitmapImageRep_getPixel(rep, 0, u64(usize(addr(&mut px2[0]))), 1, 0);
            }
        }
        check.that(rep != 0 && nsimage.rep_width(rep) == 2 && nsimage.rep_height(rep) == 1 &&
                   px[0] == 255 && px[1] == 0 && px[2] == 0 && px[3] == 255 && px2[1] == 128 && px2[2] == 255,
                   "the TIFF's pixels");
    }
    if (r != 0) fbase.release(r);

    // (A13b) A number as a text field cell's NSContents is its value,
    // shown through the formatter; a colour there, or as NSFormatter, fails.
    Vec<u8, Heap> fb1 = fields_nib(1);
    u64 l4 = first_of(&fb1, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    u64 tf4 = l4 != 0 ? array.value(l4, 0) : 0;
    u64 n4 = tf4 != 0 ? m0(tf4, "objectValue") : 0;
    u64 shown4 = n4 != 0 ? m1(m0(tf4, "formatter"), "stringForObjectValue:", n4) : 0;
    check.that(n4 != 0 && base.type_of(n4) == base.TYPE_NUMBER && d0(tf4, "doubleValue") == -1.25 && shown4 != 0 &&
                   (m1(m0(tf4, "stringValue"), "isEqualToString:", shown4) & 0xff) != 0,
               "(A13b) a number as a text field cell's NSContents, shown through its formatter");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    r = 0;
    why = 0;
    Vec<u8, Heap> fb2 = fields_nib(2);
    u64 l5 = first_of(&fb2, &mut r, &mut why);
    check.that(r == 0 && why_is(why, "class NSTextFieldCell: NSContents that is neither a string, an image nor a text field cell's number"),
               "(A13b) a colour as NSContents is refused");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    r = 0;
    why = 0;
    Vec<u8, Heap> fb3 = fields_nib(3);
    u64 l6 = first_of(&fb3, &mut r, &mut why);
    check.that(r == 0 && why_is(why, "class NSTextFieldCell: NSFormatter that is not a formatter"), "(A13b) an NSFormatter that is not a formatter");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);

    refused_ctl(310, "class NSButtonCell: NSCellFlags has bits Quasar does not read", "cell flag bits not read");
    refused_ctl(311, "class NSButtonCell: NSButtonFlags has an image position Quasar does not read", "an image position not read");
    refused_ctl(312, "class NSButtonCell: NSAuxButtonType is not a button type", "a button type not read");
    refused_ctl(313, "class NSButtonCell: NSBezelStyle and NSButtonFlags2 give different bezel styles", "bezel styles that disagree");
    Vec<u8, Heap> b17 = controls(350);
    u64 c17 = first_of(&b17, &mut r, &mut why);
    check.that(r != 0 && c17 != 0 && classes.isa(c17) == classes.find_class("NSButtonCell") && m0(c17, "image") == 0,
               "(R4c) NSButtonFlags bit 17 with a font for NSAlternateImage: decoded, the font not applied");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    r = 0;
    why = 0;
    refused_ctl(351, "class NSButtonCell: NSButtonFlags bit 17 without a font for NSAlternateImage", "(R4c) bit 17 without the font");
    refused_ctl(352, "class NSButtonCell: a button image that is not an image", "(R4c) a font for NSAlternateImage without bit 17");
    // (A13c) A slider cell is an object: referenced twice (the top-level
    // array and the slider's NSCell), or shared by two sliders, it is the
    // same object (Apple's documentation does not describe sharing; the
    // control view is the last control that took it).
    Vec<u8, Heap> sc1 = controls(314);
    u64 l14 = first_of(&sc1, &mut r, &mut why);
    check.that(r != 0 && l14 != 0 && array.count(l14) == 2 && m0(array.value(l14, 0), "cell") == array.value(l14, 1) &&
                   d0(array.value(l14, 1), "minValue") == 1.0 && d0(array.value(l14, 0), "minValue") == 1.0,
               "(A13c) a slider cell referenced twice is one object, the slider's cell");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    r = 0;
    why = 0;
    Vec<u8, Heap> sc2 = controls(324);
    u64 l24 = first_of(&sc2, &mut r, &mut why);
    check.that(r != 0 && l24 != 0 && array.count(l24) == 2 && m0(array.value(l24, 0), "cell") == m0(array.value(l24, 1), "cell") &&
                   m0(m0(array.value(l24, 0), "cell"), "controlView") == array.value(l24, 1),
               "(A13c) two sliders sharing one cell: the same object, its control view the last");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    r = 0;
    why = 0;
    refused_ctl(315, "class QSliderCell (a subclass of NSSliderCell) is not available", "a subclass of a cell Quasar does not have");
    refused_ctl(316, "class NSSlider: an NSSlider whose cell is not an NSSliderCell", "a slider's cell of another class");
    refused_ctl(317, "class NSNumberFormatter: attribute fooBar is not read", "a formatter attribute not read");
    refused_ctl(340, "class NSNumberFormatter: a formatter of the 10.0 behaviour (formatterBehavior 1000)", "a formatter of the 10.0 behaviour");
    refused_ctl(341, "class NSNumberFormatter: a formatterBehavior other than 1000 (10.0) or 1040 (10.4)", "an unknown formatter behaviour");
    refused_ctl(342, "class NSNumberFormatter: a formatter without formatterBehavior", "a formatter without its behaviour");
    refused_ctl(318, "class NSBitmapImageRep: compressed or planar TIFF data, which Quasar does not read", "compressed TIFF");
    refused_ctl(319, "class NSProgressIndicator: NSpiFlags has bits Quasar does not read", "progress flag bits not read");
    refused_ctl(320, "class NSButtonImageSource: an image name Quasar does not read (NSImageName)", "an image source not read");
    refused_ctl(321, "class NSParagraphStyle: tab stops (NSTabStops), which Quasar does not read", "tab stops");
    refused_ctl(322, "class NSSliderCell: key NSWeird is not read", "an owned cell's key nothing reads");
    refused_ctl(323, "class NSButton: key NSWeird is not read", "a control key nothing reads");
}
u64 QBUTTON_class() { unsafe { return QBUTTON; } }

extern "C" c_int setenv(const i8* n, const i8* v, c_int o);

// The A9d nibs:
Vec<u8, Heap> load_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSButton = class(&mut f.w, "NSButton");
    u32 c_NSButtonCell = class(&mut f.w, "NSButtonCell");
    u32 c_NSDictionary = class(&mut f.w, "NSDictionary");
    u32 c_NSIBHelpConnector = class(&mut f.w, "NSIBHelpConnector");
    u32 c_NSIBUserDefinedRuntimeAttributesConnector = class(&mut f.w, "NSIBUserDefinedRuntimeAttributesConnector");
    u32 c_NSMenu = class(&mut f.w, "NSMenu");
    u32 c_NSMenuItem = class(&mut f.w, "NSMenuItem");
    u32 c_NSNibBindingConnector = class(&mut f.w, "NSNibBindingConnector");
    u32 c_NSNibConnector = class(&mut f.w, "NSNibConnector");
    u32 c_NSNibControlConnector = class(&mut f.w, "NSNibControlConnector");
    u32 c_NSNibOutletConnector = class(&mut f.w, "NSNibOutletConnector");
    u32 c_NSView = class(&mut f.w, "NSView");
    u32 c_NSWindowTemplate = class(&mut f.w, "NSWindowTemplate");
    u32 k_NSBinding = key(&mut f.w, "NSBinding");
    u32 k_NSCell = key(&mut f.w, "NSCell");
    u32 k_NSContents = key(&mut f.w, "NSContents");
    u32 k_NSControlView = key(&mut f.w, "NSControlView");
    u32 k_NSDestination = key(&mut f.w, "NSDestination");
    u32 k_NSFile = key(&mut f.w, "NSFile");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSFrameSize = key(&mut f.w, "NSFrameSize");
    u32 k_NSKeyEquiv = key(&mut f.w, "NSKeyEquiv");
    u32 k_NSKeyPath = key(&mut f.w, "NSKeyPath");
    u32 k_NSKeyPaths = key(&mut f.w, "NSKeyPaths");
    u32 k_NSLabel = key(&mut f.w, "NSLabel");
    u32 k_NSMarker = key(&mut f.w, "NSMarker");
    u32 k_NSMenu = key(&mut f.w, "NSMenu");
    u32 k_NSMenuItems = key(&mut f.w, "NSMenuItems");
    u32 k_NSName = key(&mut f.w, "NSName");
    u32 k_NSNibBindingConnectorVersion = key(&mut f.w, "NSNibBindingConnectorVersion");
    u32 k_NSObject = key(&mut f.w, "NSObject");
    u32 k_NSOptions = key(&mut f.w, "NSOptions");
    u32 k_NSPreviousConnector = key(&mut f.w, "NSPreviousConnector");
    u32 k_NSScreenRect = key(&mut f.w, "NSScreenRect");
    u32 k_NSSource = key(&mut f.w, "NSSource");
    u32 k_NSSubviews = key(&mut f.w, "NSSubviews");
    u32 k_NSSuperview = key(&mut f.w, "NSSuperview");
    u32 k_NSTitle = key(&mut f.w, "NSTitle");
    u32 k_NSValues = key(&mut f.w, "NSValues");
    u32 k_NSWTFlags = key(&mut f.w, "NSWTFlags");
    u32 k_NSWindowBacking = key(&mut f.w, "NSWindowBacking");
    u32 k_NSWindowClass = key(&mut f.w, "NSWindowClass");
    u32 k_NSWindowRect = key(&mut f.w, "NSWindowRect");
    u32 k_NSWindowStyleMask = key(&mut f.w, "NSWindowStyleMask");
    u32 k_NSWindowTitle = key(&mut f.w, "NSWindowTitle");
    u32 k_NSWindowView = key(&mut f.w, "NSWindowView");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 37);
    nw.object(&mut f.w, f.c_arr, 9);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 8);
    v_ref(&mut f.w, f.k_elem, 10);
    v_ref(&mut f.w, f.k_elem, 12);
    v_ref(&mut f.w, f.k_elem, 14);
    v_ref(&mut f.w, f.k_elem, 15);
    v_ref(&mut f.w, f.k_elem, 16);
    v_ref(&mut f.w, f.k_elem, 17);
    nw.object(&mut f.w, f.c_arr, 9);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 8);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 12);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 15);
    v_ref(&mut f.w, f.k_elem, 2);
    nw.object(&mut f.w, f.c_marr, v == 701 ? 11 : (v == 702 || v == 705 || v == 706 || v == 707 || v == 708 ? 10 : 9));  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 18);
    v_ref(&mut f.w, f.k_elem, 19);
    v_ref(&mut f.w, f.k_elem, 20);
    v_ref(&mut f.w, f.k_elem, 21);
    v_ref(&mut f.w, f.k_elem, 22);
    v_ref(&mut f.w, f.k_elem, 23);
    v_ref(&mut f.w, f.k_elem, 26);
    v_ref(&mut f.w, f.k_elem, 27);
    if (v == 701) v_ref(&mut f.w, f.k_elem, 28);
    if (v == 701) v_ref(&mut f.w, f.k_elem, 30);
    if (v == 702 || v == 708) v_ref(&mut f.w, f.k_elem, 36);
    if (v == 705) v_ref(&mut f.w, f.k_elem, 31);
    if (v == 706) v_ref(&mut f.w, f.k_elem, 33);
    if (v == 707) v_ref(&mut f.w, f.k_elem, 34);
    nw.object(&mut f.w, f.c_mset, v == 704 ? 1 : 2);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    if (v != 704) v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, c_NSWindowTemplate, 8);  // #7 win
    v_ref(&mut f.w, k_NSWindowClass, 38);
    v_ref(&mut f.w, k_NSWindowRect, 39);
    v_int(&mut f.w, k_NSWindowStyleMask, 15);
    v_int(&mut f.w, k_NSWindowBacking, 2);
    v_int(&mut f.w, k_NSWTFlags, 0x60781000);
    v_ref(&mut f.w, k_NSWindowTitle, 40);
    v_ref(&mut f.w, k_NSWindowView, 8);
    v_ref(&mut f.w, k_NSScreenRect, 41);
    nw.object(&mut f.w, c_NSView, 2);  // #8 cview
    v_ref(&mut f.w, k_NSFrameSize, 42);
    v_ref(&mut f.w, k_NSSubviews, 9);
    nw.object(&mut f.w, f.c_marr, 2);  // #9 csubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 10);
    nw.object(&mut f.w, c_NSButton, 3);  // #10 btn
    v_ref(&mut f.w, k_NSFrame, 43);
    v_ref(&mut f.w, k_NSCell, 11);
    v_ref(&mut f.w, k_NSSuperview, 8);
    nw.object(&mut f.w, c_NSButtonCell, 2);  // #11 bcell
    v_ref(&mut f.w, k_NSContents, 44);
    v_ref(&mut f.w, k_NSControlView, 10);
    nw.object(&mut f.w, c_NSMenu, 3);  // #12 menu
    v_ref(&mut f.w, k_NSTitle, 45);
    v_ref(&mut f.w, k_NSMenuItems, 13);
    v_ref(&mut f.w, k_NSName, 46);
    nw.object(&mut f.w, f.c_marr, 2);  // #13 items
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 14);
    nw.object(&mut f.w, c_NSMenuItem, 3);  // #14 i_open
    v_ref(&mut f.w, k_NSTitle, 47);
    v_ref(&mut f.w, k_NSKeyEquiv, 48);
    v_ref(&mut f.w, k_NSMenu, 12);
    nw.object(&mut f.w, f.c_custom, 1);  // #15 qa
    v_ref(&mut f.w, f.k_name, 49);
    nw.object(&mut f.w, f.c_custom, 1);  // #16 qb
    v_ref(&mut f.w, f.k_name, 49);
    nw.object(&mut f.w, f.c_custom, 1);  // #17 fr
    v_ref(&mut f.w, f.k_name, v == 703 ? 50 : 49);
    nw.object(&mut f.w, c_NSNibOutletConnector, 3);  // #18 c_win
    v_ref(&mut f.w, k_NSSource, 2);
    v_ref(&mut f.w, k_NSDestination, 7);
    v_ref(&mut f.w, k_NSLabel, 51);
    nw.object(&mut f.w, c_NSNibOutletConnector, 3);  // #19 c_label
    v_ref(&mut f.w, k_NSSource, 2);
    v_ref(&mut f.w, k_NSDestination, 10);
    v_ref(&mut f.w, k_NSLabel, 52);
    nw.object(&mut f.w, c_NSNibOutletConnector, 3);  // #20 c_missing
    v_ref(&mut f.w, k_NSSource, 2);
    v_ref(&mut f.w, k_NSDestination, 10);
    v_ref(&mut f.w, k_NSLabel, 53);
    nw.object(&mut f.w, c_NSNibControlConnector, 3);  // #21 c_act
    v_ref(&mut f.w, k_NSSource, 10);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 54);
    nw.object(&mut f.w, c_NSNibControlConnector, 3);  // #22 c_first
    v_ref(&mut f.w, k_NSSource, 14);
    v_nil(&mut f.w, k_NSDestination);
    v_ref(&mut f.w, k_NSLabel, 55);
    nw.object(&mut f.w, c_NSIBUserDefinedRuntimeAttributesConnector, 3);  // #23 c_attr
    v_ref(&mut f.w, k_NSObject, 15);
    v_ref(&mut f.w, k_NSKeyPaths, 24);
    v_ref(&mut f.w, k_NSValues, 25);
    nw.object(&mut f.w, f.c_arr, 2);  // #24 apaths
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 56);
    nw.object(&mut f.w, f.c_arr, 2);  // #25 avals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 57);
    nw.object(&mut f.w, c_NSNibConnector, 3);  // #26 c_plain
    v_ref(&mut f.w, k_NSSource, 8);
    v_ref(&mut f.w, k_NSDestination, 10);
    v_ref(&mut f.w, k_NSLabel, 58);
    nw.object(&mut f.w, c_NSNibOutletConnector, 3);  // #27 c_delegate
    v_ref(&mut f.w, k_NSSource, 7);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 59);
    nw.object(&mut f.w, c_NSNibBindingConnector, 8);  // #28 c_bind
    v_ref(&mut f.w, k_NSSource, 10);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 60);
    v_ref(&mut f.w, k_NSBinding, 61);
    v_ref(&mut f.w, k_NSKeyPath, 62);
    v_ref(&mut f.w, k_NSOptions, 29);
    v_ref(&mut f.w, k_NSPreviousConnector, 30);
    v_int(&mut f.w, k_NSNibBindingConnectorVersion, 2);
    nw.object(&mut f.w, c_NSDictionary, 3);  // #29 bopts
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 63);
    v_ref(&mut f.w, f.k_elem, 64);
    nw.object(&mut f.w, c_NSNibBindingConnector, 6);  // #30 c_bind2
    v_ref(&mut f.w, k_NSSource, 10);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 65);
    v_ref(&mut f.w, k_NSBinding, 66);
    v_ref(&mut f.w, k_NSKeyPath, 67);
    v_int(&mut f.w, k_NSNibBindingConnectorVersion, 2);
    nw.object(&mut f.w, c_NSNibBindingConnector, 7);  // #31 c_fancy
    v_ref(&mut f.w, k_NSSource, 10);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 68);
    v_ref(&mut f.w, k_NSBinding, 69);
    v_ref(&mut f.w, k_NSKeyPath, 62);
    v_ref(&mut f.w, k_NSOptions, 32);
    v_int(&mut f.w, k_NSNibBindingConnectorVersion, 2);
    nw.object(&mut f.w, c_NSDictionary, 3);  // #32 fopts
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 70);
    v_ref(&mut f.w, f.k_elem, 71);
    nw.object(&mut f.w, c_NSNibBindingConnector, 6);  // #33 c_bad
    v_ref(&mut f.w, k_NSSource, 10);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 72);
    v_ref(&mut f.w, k_NSBinding, 73);
    v_ref(&mut f.w, k_NSKeyPath, 62);
    v_int(&mut f.w, k_NSNibBindingConnectorVersion, 2);
    nw.object(&mut f.w, c_NSNibBindingConnector, 7);  // #34 c_nope
    v_ref(&mut f.w, k_NSSource, 10);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 68);
    v_ref(&mut f.w, k_NSBinding, 69);
    v_ref(&mut f.w, k_NSKeyPath, 62);
    v_ref(&mut f.w, k_NSOptions, 35);
    v_int(&mut f.w, k_NSNibBindingConnectorVersion, 2);
    nw.object(&mut f.w, c_NSDictionary, 3);  // #35 nopts
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 63);
    v_ref(&mut f.w, f.k_elem, 74);
    nw.object(&mut f.w, c_NSIBHelpConnector, 3);  // #36 c_help
    v_ref(&mut f.w, k_NSDestination, 10);
    v_ref(&mut f.w, k_NSFile, v == 708 ? 75 : 74);   // 708: a tool tip; 702: a help anchor ("Nope")
    v_ref(&mut f.w, k_NSMarker, 44);
    nsstring(&mut f, cs, kb, "QOwner");  // #37
    nsstring(&mut f, cs, kb, "NSWindow");  // #38
    nsstring(&mut f, cs, kb, "{{100, 200}, {300, 150}}");  // #39
    nsstring(&mut f, cs, kb, "Loaded");  // #40
    nsstring(&mut f, cs, kb, "{{0, 0}, {1280, 800}}");  // #41
    nsstring(&mut f, cs, kb, "{300, 150}");  // #42
    nsstring(&mut f, cs, kb, "{{5, 5}, {80, 18}}");  // #43
    nsstring(&mut f, cs, kb, "Go");  // #44
    nsstring(&mut f, cs, kb, "Main");  // #45
    nsstring(&mut f, cs, kb, "_NSMainMenu");  // #46
    nsstring(&mut f, cs, kb, "Open");  // #47
    nsstring(&mut f, cs, kb, "o");  // #48
    nsstring(&mut f, cs, kb, "QAwake");  // #49
    nsstring(&mut f, cs, kb, "QNope");  // #50
    nsstring(&mut f, cs, kb, "window");  // #51
    nsstring(&mut f, cs, kb, "label");  // #52
    nsstring(&mut f, cs, kb, "missing");  // #53
    nsstring(&mut f, cs, kb, "doIt:");  // #54
    nsstring(&mut f, cs, kb, "openIt:");  // #55
    nsstring(&mut f, cs, kb, "name");  // #56
    nsstring(&mut f, cs, kb, "Ann");  // #57
    nsstring(&mut f, cs, kb, "Encoding NSStackView requires being decoded before other connections");  // #58
    nsstring(&mut f, cs, kb, "delegate");  // #59
    nsstring(&mut f, cs, kb, "enabled: self.ok");  // #60
    nsstring(&mut f, cs, kb, "enabled");  // #61
    nsstring(&mut f, cs, kb, "self.ok");  // #62
    nsstring(&mut f, cs, kb, "NSValueTransformerName");  // #63
    nsstring(&mut f, cs, kb, "NSNegateBoolean");  // #64
    nsstring(&mut f, cs, kb, "enabled2: self.other");  // #65
    nsstring(&mut f, cs, kb, "enabled2");  // #66
    nsstring(&mut f, cs, kb, "self.other");  // #67
    nsstring(&mut f, cs, kb, "hidden: self.ok");  // #68
    nsstring(&mut f, cs, kb, "hidden");  // #69
    nsstring(&mut f, cs, kb, "NSFancy");  // #70
    nsstring(&mut f, cs, kb, "x");  // #71
    nsstring(&mut f, cs, kb, "predicate: self.ok");  // #72
    nsstring(&mut f, cs, kb, "predicate");  // #73
    nsstring(&mut f, cs, kb, "Nope");  // #74
    nsstring(&mut f, cs, kb, "NSToolTipHelpKey");  // #75
    return finish(&f.w);
}

Vec<u8, Heap> cell_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSNibOutletConnector = class(&mut f.w, "NSNibOutletConnector");
    u32 c_NSView = class(&mut f.w, "NSView");
    u32 k_NSDestination = key(&mut f.w, "NSDestination");
    u32 k_NSFrameSize = key(&mut f.w, "NSFrameSize");
    u32 k_NSLabel = key(&mut f.w, "NSLabel");
    u32 k_NSSource = key(&mut f.w, "NSSource");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 9);
    nw.object(&mut f.w, f.c_arr, 2);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_arr, 2);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    nw.object(&mut f.w, f.c_marr, 2);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 8);
    nw.object(&mut f.w, f.c_mset, 1);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, c_NSView, 1);  // #7 cell
    v_ref(&mut f.w, k_NSFrameSize, 10);
    nw.object(&mut f.w, c_NSNibOutletConnector, 3);  // #8 c_view
    v_ref(&mut f.w, k_NSSource, 2);
    v_ref(&mut f.w, k_NSDestination, 7);
    v_ref(&mut f.w, k_NSLabel, 11);
    nsstring(&mut f, cs, kb, "QOwner");  // #9
    nsstring(&mut f, cs, kb, "{100, 20}");  // #10
    nsstring(&mut f, cs, kb, "view");  // #11
    return finish(&f.w);
}

// The A12c nib: #7 a search field and its cell with the two button cells
// (#9 search, #10 cancel); v 800 is whole; 801 flags other than the
// studied nibs'; 802 the search button's action another; 803 the cancel
// button a text field cell; 810 with a predicate binding connector to the
// owner (self.ok, LogMessageWindow's NSPredicateFormat).
Vec<u8, Heap> search_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSButtonCell = class(&mut f.w, "NSButtonCell");
    u32 c_NSDictionary = class(&mut f.w, "NSDictionary");
    u32 c_NSNibBindingConnector = class(&mut f.w, "NSNibBindingConnector");
    u32 c_NSSearchField = class(&mut f.w, "NSSearchField");
    u32 c_NSSearchFieldCell = class(&mut f.w, "NSSearchFieldCell");
    u32 c_NSTextFieldCell = class(&mut f.w, "NSTextFieldCell");
    u32 k_NSAction = key(&mut f.w, "NSAction");
    u32 k_NSAutomaticTextCompletionStored = key(&mut f.w, "NSAutomaticTextCompletionStored");
    u32 k_NSBinding = key(&mut f.w, "NSBinding");
    u32 k_NSCancelButtonCell = key(&mut f.w, "NSCancelButtonCell");
    u32 k_NSCell = key(&mut f.w, "NSCell");
    u32 k_NSCellFlags = key(&mut f.w, "NSCellFlags");
    u32 k_NSCellFlags2 = key(&mut f.w, "NSCellFlags2");
    u32 k_NSContents = key(&mut f.w, "NSContents");
    u32 k_NSControlView = key(&mut f.w, "NSControlView");
    u32 k_NSDestination = key(&mut f.w, "NSDestination");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSKeyPath = key(&mut f.w, "NSKeyPath");
    u32 k_NSLabel = key(&mut f.w, "NSLabel");
    u32 k_NSMaximumRecents = key(&mut f.w, "NSMaximumRecents");
    u32 k_NSNibBindingConnectorVersion = key(&mut f.w, "NSNibBindingConnectorVersion");
    u32 k_NSOptions = key(&mut f.w, "NSOptions");
    u32 k_NSSearchButtonCell = key(&mut f.w, "NSSearchButtonCell");
    u32 k_NSSearchFieldFlags = key(&mut f.w, "NSSearchFieldFlags");
    u32 k_NSSource = key(&mut f.w, "NSSource");
    u32 k_NSTarget = key(&mut f.w, "NSTarget");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 16);
    nw.object(&mut f.w, f.c_arr, 2);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_arr, 2);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    nw.object(&mut f.w, f.c_marr, v == 810 ? 2 : 1);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    if (v == 810) v_ref(&mut f.w, f.k_elem, 18);
    nw.object(&mut f.w, f.c_mset, 1);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, c_NSSearchField, 2);  // #7 field
    v_ref(&mut f.w, k_NSFrame, 12);
    v_ref(&mut f.w, k_NSCell, 8);
    // The cell flags all 5 studied search fields have (Cyberduck's
    // Transfer).
    nw.object(&mut f.w, c_NSSearchFieldCell, 9);  // #8 cell
    v_int(&mut f.w, k_NSCellFlags, 342884417);
    v_int(&mut f.w, k_NSCellFlags2, 268436480);
    v_ref(&mut f.w, k_NSContents, 13);
    v_ref(&mut f.w, k_NSControlView, 7);
    v_ref(&mut f.w, k_NSSearchButtonCell, 9);
    v_ref(&mut f.w, k_NSCancelButtonCell, v == 803 ? 11 : 10);
    v_int(&mut f.w, k_NSMaximumRecents, 25);
    v_data(&mut f.w, k_NSSearchFieldFlags, v == 801 ? "\x07\x00\x00\x00" : "\x06\x00\x00\x00");
    v_bool(&mut f.w, k_NSAutomaticTextCompletionStored, true);
    nw.object(&mut f.w, c_NSButtonCell, 3);  // #9 search
    v_ref(&mut f.w, k_NSAction, v == 802 ? 17 : 14);
    v_ref(&mut f.w, k_NSTarget, 8);
    v_ref(&mut f.w, k_NSControlView, 7);
    nw.object(&mut f.w, c_NSButtonCell, 3);  // #10 cancel
    v_ref(&mut f.w, k_NSAction, 15);
    v_ref(&mut f.w, k_NSTarget, 8);
    v_ref(&mut f.w, k_NSControlView, 7);
    nw.object(&mut f.w, c_NSTextFieldCell, 1);  // #11 notabutton
    v_ref(&mut f.w, k_NSContents, 13);
    nsstring(&mut f, cs, kb, "{{1, 2}, {150, 22}}");  // #12
    nsstring(&mut f, cs, kb, "");  // #13
    nsstring(&mut f, cs, kb, "_searchFieldSearch:");  // #14
    nsstring(&mut f, cs, kb, "_searchFieldCancel:");  // #15
    nsstring(&mut f, cs, kb, "QOwner");  // #16
    nsstring(&mut f, cs, kb, "doIt:");  // #17
    nw.object(&mut f.w, c_NSNibBindingConnector, 7);  // #18 c_pred
    v_ref(&mut f.w, k_NSSource, 7);
    v_ref(&mut f.w, k_NSDestination, 2);
    v_ref(&mut f.w, k_NSLabel, 20);
    v_ref(&mut f.w, k_NSBinding, 21);
    v_ref(&mut f.w, k_NSKeyPath, 22);
    v_ref(&mut f.w, k_NSOptions, 19);
    v_int(&mut f.w, k_NSNibBindingConnectorVersion, 2);
    nw.object(&mut f.w, c_NSDictionary, 3);  // #19 popts
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 23);
    v_ref(&mut f.w, f.k_elem, 24);
    nsstring(&mut f, cs, kb, "predicate: self.ok");  // #20
    nsstring(&mut f, cs, kb, "predicate");  // #21
    nsstring(&mut f, cs, kb, "self.ok");  // #22
    nsstring(&mut f, cs, kb, "NSPredicateFormat");  // #23
    nsstring(&mut f, cs, kb, "message contains $value || component == $value");  // #24 (VLC LogMessageWindow's)
    return finish(&f.w);
}
void refused_search(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = search_nib(v);
    u64 o = first_of(&b, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
void search_tests() {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = search_nib(800);
    u64 sf = first_of(&b, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    u64 c = sf != 0 ? m0(sf, "cell") : 0;
    check.that(sf != 0 && isk(sf, "NSSearchField") && c != 0 && isk(c, "NSSearchFieldCell") && m0(c, "maximumRecents") == 25,
               "a search field and its cell decode (NSMaximumRecents 25)");
    u64 sb = c != 0 ? m0(c, "searchButtonCell") : 0;
    u64 cb = c != 0 ? m0(c, "cancelButtonCell") : 0;
    check.that(sb != 0 && cb != 0 && m0(sb, "target") == c && m0(cb, "target") == c && m0(sb, "action") == sel("_searchFieldSearch:") &&
                   m0(cb, "action") == sel("_searchFieldCancel:"), "its button cells, aimed at the cell");
    check.that(c != 0 && (m0(c, "isEditable") & 0xff) != 0 && (m0(c, "sendsWholeSearchString") & 0xff) == 0, "editable, an incremental search");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    refused_search(801, "class NSSearchFieldCell: NSSearchFieldFlags other than the studied nibs' 06 00 00 00", "search field flags not read");
    refused_search(802, "class NSSearchFieldCell: a search field button with a target or action Quasar does not read", "a search button with another action");
    refused_search(803, "class NSSearchFieldCell: a search field button that is not an NSButtonCell", "a cancel button that is not a button cell");
}

// The A12d matrix nib: #7 a radio NSMatrix of 2 rows × 1 column, its
// cells #9 and #10 (radio button cells, the second on, as VLC's), #11 the
// prototype. v 900 whole (NSMatrixFlags 0x44800000: autosizing); 901
// flags with another bit; 902 one cell for 2 × 1; 903 NSCellClass
// NSString; 904 a string as the prototype; 905 a string among the cells.
Vec<u8, Heap> matrix_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSActionCell = class(&mut f.w, "NSActionCell");
    u32 c_NSButtonCell = class(&mut f.w, "NSButtonCell");
    u32 c_NSMatrix = class(&mut f.w, "NSMatrix");
    u32 k_NSAuxButtonType = key(&mut f.w, "NSAuxButtonType");
    u32 k_NSButtonFlags = key(&mut f.w, "NSButtonFlags");
    u32 k_NSButtonFlags2 = key(&mut f.w, "NSButtonFlags2");
    u32 k_NSCell = key(&mut f.w, "NSCell");
    u32 k_NSCellClass = key(&mut f.w, "NSCellClass");
    u32 k_NSCellFlags = key(&mut f.w, "NSCellFlags");
    u32 k_NSCellFlags2 = key(&mut f.w, "NSCellFlags2");
    u32 k_NSCellIsDiscardable = key(&mut f.w, "NSCellIsDiscardable");
    u32 k_NSCellSize = key(&mut f.w, "NSCellSize");
    u32 k_NSCells = key(&mut f.w, "NSCells");
    u32 k_NSContents = key(&mut f.w, "NSContents");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSIntercellSpacing = key(&mut f.w, "NSIntercellSpacing");
    u32 k_NSMatrixFlags = key(&mut f.w, "NSMatrixFlags");
    u32 k_NSNumCols = key(&mut f.w, "NSNumCols");
    u32 k_NSNumRows = key(&mut f.w, "NSNumRows");
    u32 k_NSProtoCell = key(&mut f.w, "NSProtoCell");
    u32 k_NSSelectedCol = key(&mut f.w, "NSSelectedCol");
    u32 k_NSSelectedRow = key(&mut f.w, "NSSelectedRow");
    u32 k_NSTag = key(&mut f.w, "NSTag");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 13);
    nw.object(&mut f.w, f.c_arr, 2);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_arr, 2);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    nw.object(&mut f.w, f.c_marr, 1);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_mset, 1);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, c_NSMatrix, 13);  // #7 matrix
    v_ref(&mut f.w, k_NSFrame, 14);
    v_ref(&mut f.w, k_NSCell, 8);
    v_ref(&mut f.w, k_NSCellClass, v == 903 ? 20 : 15);
    v_bool(&mut f.w, k_NSCellIsDiscardable, true);
    v_ref(&mut f.w, k_NSCellSize, 16);
    v_ref(&mut f.w, k_NSCells, 12);
    v_ref(&mut f.w, k_NSIntercellSpacing, 17);
    v_int(&mut f.w, k_NSMatrixFlags, v == 901 ? 1149239297 : 1149239296);
    v_int(&mut f.w, k_NSNumCols, 1);
    v_int(&mut f.w, k_NSNumRows, 2);
    v_ref(&mut f.w, k_NSProtoCell, v == 904 ? 18 : 11);
    v_int(&mut f.w, k_NSSelectedCol, -1);
    v_int(&mut f.w, k_NSSelectedRow, -1);
    nw.object(&mut f.w, c_NSActionCell, 2);  // #8 the matrix's own cell
    v_int(&mut f.w, k_NSCellFlags, 32);
    v_int(&mut f.w, k_NSCellFlags2, 8192);
    for (u32 i = 0; i < 3; i++) {
        nw.object(&mut f.w, c_NSButtonCell, 7);  // #9, #10 the cells, #11 the prototype
        v_ref(&mut f.w, k_NSContents, i == 2 ? 19 : 18);
        v_int(&mut f.w, k_NSAuxButtonType, 4);
        v_int(&mut f.w, k_NSButtonFlags, 1211650304);
        v_int(&mut f.w, k_NSButtonFlags2, 0);
        v_int(&mut f.w, k_NSCellFlags, i == 1 ? -2080374784 : 67108864);
        v_int(&mut f.w, k_NSCellFlags2, 0);
        v_int(&mut f.w, k_NSTag, i64(i));
    }
    nw.object(&mut f.w, f.c_marr, v == 902 ? 2 : 3);  // #12 the cells
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, v == 905 ? 18 : 9);
    if (v != 902) v_ref(&mut f.w, f.k_elem, 10);
    nsstring(&mut f, cs, kb, "QOwner");  // #13
    nsstring(&mut f, cs, kb, "{{20, 30}, {120, 48}}");  // #14
    nsstring(&mut f, cs, kb, "NSActionCell");  // #15
    nsstring(&mut f, cs, kb, "{112, 18}");  // #16
    nsstring(&mut f, cs, kb, "{4, 12}");  // #17
    nsstring(&mut f, cs, kb, "Unicast");  // #18
    nsstring(&mut f, cs, kb, "Radio");  // #19
    nsstring(&mut f, cs, kb, "NSString");  // #20
    return finish(&f.w);
}
void refused_matrix(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = matrix_nib(v);
    u64 o = first_of(&b, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
// (A12d) A token field after Cyberduck's Host.nib: 950 as studied (with
// two represented objects, style 3, a completion delay); 951
// NSTokenFieldVersion 3; 952 a text field cell (as Bookmark.nib's class
// swapper has); 953 NSTokenStyle 5; 954 NS.representedObjects a string.
Vec<u8, Heap> token_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSTokenField = class(&mut f.w, "NSTokenField");
    u32 c_NSTokenFieldCell = class(&mut f.w, "NSTokenFieldCell");
    u32 c_NSTextFieldCell = class(&mut f.w, "NSTextFieldCell");
    u32 k_NSCell = key(&mut f.w, "NSCell");
    u32 k_NSCellFlags = key(&mut f.w, "NSCellFlags");
    u32 k_NSCellFlags2 = key(&mut f.w, "NSCellFlags2");
    u32 k_NSCompletionDelay = key(&mut f.w, "NSCompletionDelay");
    u32 k_NSContents = key(&mut f.w, "NSContents");
    u32 k_NSControlView = key(&mut f.w, "NSControlView");
    u32 k_NSDragTypes = key(&mut f.w, "NSDragTypes");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSTokenFieldVersion = key(&mut f.w, "NSTokenFieldVersion");
    u32 k_NSTokenStyle = key(&mut f.w, "NSTokenStyle");
    u32 k_objs = key(&mut f.w, "NS.representedObjects");
    u32 k_compl = key(&mut f.w, "NSAutomaticTextCompletionDisabled");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 16);
    nw.object(&mut f.w, f.c_arr, 2);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    nw.object(&mut f.w, f.c_arr, 2);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    nw.object(&mut f.w, f.c_marr, 1);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, f.c_mset, 1);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    nw.object(&mut f.w, c_NSTokenField, 4);  // #7 field
    v_ref(&mut f.w, k_NSFrame, 12);
    v_ref(&mut f.w, k_NSCell, 8);
    v_int(&mut f.w, k_NSTokenFieldVersion, v == 951 ? 3 : 2);
    v_ref(&mut f.w, k_NSDragTypes, 11);
    // Host.nib's cell flags.
    if (v == 952) {
        nw.object(&mut f.w, c_NSTextFieldCell, 4);  // #8 cell
    } else {
        nw.object(&mut f.w, c_NSTokenFieldCell, 8);  // #8 cell
    }
    v_int(&mut f.w, k_NSCellFlags, 67108928);
    v_int(&mut f.w, k_NSCellFlags2, 1073744448);
    v_ref(&mut f.w, k_NSContents, 13);
    v_ref(&mut f.w, k_NSControlView, 7);
    if (v != 952) {
        v_int(&mut f.w, k_NSTokenStyle, v == 953 ? 5 : 3);
        v_double(&mut f.w, k_NSCompletionDelay, 0.25);
        v_ref(&mut f.w, k_objs, v == 954 ? 13 : 9);
        v_bool(&mut f.w, k_compl, true);
    }
    nw.object(&mut f.w, f.c_arr, 3);  // #9 represented objects
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 10);
    v_ref(&mut f.w, f.k_elem, 14);
    nsstring(&mut f, cs, kb, "alpha");  // #10
    nw.object(&mut f.w, f.c_mset, 2);  // #11 drag types
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 15);
    nsstring(&mut f, cs, kb, "{{1, 2}, {150, 22}}");  // #12
    nsstring(&mut f, cs, kb, "");  // #13
    nsstring(&mut f, cs, kb, "beta");  // #14
    nsstring(&mut f, cs, kb, "NSStringPboardType");  // #15
    nsstring(&mut f, cs, kb, "QOwner");  // #16
    return finish(&f.w);
}
void refused_token(u32 v, str want, str what) {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = token_nib(v);
    u64 o = first_of(&b, &mut r, &mut why);
    check.that(r == 0 && why_is(why, want), what);
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
}
void token_tests() {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = token_nib(950);
    u64 t = first_of(&b, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    u64 c = t != 0 ? m0(t, "cell") : 0;
    check.that(t != 0 && isk(t, "NSTokenField") && c != 0 && isk(c, "NSTokenFieldCell") && m0(t, "tokenStyle") == 3 &&
                   send_double(t, "completionDelay", 0) == 0.25,
               "a token field and its cell decode (NSTokenStyle 3, NSCompletionDelay)");
    u64 objs = t != 0 ? m0(t, "objectValue") : 0;
    check.that(objs != 0 && m0(objs, "count") == 2 && str_is(m1(objs, "objectAtIndex:", 1), "beta") &&
                   str_is(m0(t, "stringValue"), "alpha, beta"),
               "NS.representedObjects are its tokens");
    u64 types = t != 0 ? m0(t, "registeredDraggedTypes") : 0;
    // Host.xib's token field cell is not editable (Host.nib's flags).
    check.that(c != 0 && (m0(c, "isEditable") & 0xff) == 0 && types != 0 && m0(types, "count") == 1,
               "not editable (as Host.xib), with its drag types");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    refused_token(951, "class NSTokenField: NSTokenFieldVersion other than the studied nib's 2", "another token field version");
    refused_token(952, "class NSTokenField: an NSTokenField whose cell is not an NSTokenFieldCell", "a token field with a text field cell");
    refused_token(953, "class NSTokenFieldCell: NSTokenStyle that is not an NSTokenStyle (0 to 4)", "a token style out of range");
    refused_token(954, "class NSTokenFieldCell: NS.representedObjects that is not an array", "represented objects that are not an array");
}

void matrix_tests() {
    u64 r = 0;
    u64 why = 0;
    Vec<u8, Heap> b = matrix_nib(900);
    u64 m = first_of(&b, &mut r, &mut why);
    if (r == 0 && why != 0) why_is(why, "");
    check.that(m != 0 && isk(m, "NSMatrix") && m0(m, "mode") == 0 && (m0(m, "allowsEmptySelection") & 0xff) == 0 &&
                   (m0(m, "autosizesCells") & 0xff) != 0 && m0(m, "numberOfRows") == 2 && m0(m, "numberOfColumns") == 1,
               "a radio matrix decodes (2 × 1, no empty selection, autosizing)");
    u64 c0 = m != 0 ? m2(m, "cellAtRow:column:", 0, 0) : 0;
    u64 c1 = m != 0 ? m2(m, "cellAtRow:column:", 1, 0) : 0;
    check.that(c0 != 0 && c1 != 0 && isk(c1, "NSButtonCell") && m0(c1, "tag") == 1 && m0(c1, "controlView") == m,
               "its cells, in order, their control view the matrix");
    check.that(m != 0 && m0(m, "selectedRow") == 1 && m0(m, "selectedCell") == c1 && m0(c0, "state") == 0,
               "without an archived selection, the cell that is on is selected");
    check.that(m != 0 && m0(m, "cellClass") == classes.find_class("NSActionCell") && isk(m0(m, "prototype"), "NSButtonCell") &&
                   m0(m0(m, "prototype"), "tag") == 2,
               "NSCellClass and NSProtoCell");
    if (r != 0) fbase.release(r);
    if (why != 0) object.release(why);
    refused_matrix(901, "class NSMatrix: NSMatrixFlags other than the studied nibs' radio matrices (44000000, 44800000)", "matrix flags not read");
    refused_matrix(902, "class NSMatrix: NSCells that are not NSNumRows × NSNumCols cells", "a matrix with too few cells");
    refused_matrix(903, "class NSMatrix: NSCellClass that is not a cell class Quasar has", "a cell class that is not a cell");
    refused_matrix(904, "class NSMatrix: NSProtoCell that is not a cell", "a prototype that is not a cell");
    refused_matrix(905, "class NSMatrix: NSCells with an entry that is not a cell", "a matrix entry that is not a cell");
}

// ---- loading (A9d) ----------------------------------------------------------------------------

// QOwner (File's Owner): an object variable _label (an outlet made
// directly), setWindow: (records the window), awakeFromNib (counts);
// QAwake: _name (set by a runtime attribute), awakeFromNib (records the
// order).
static u64 OWNER_CLS = 0;
static u64 AWAKE_CLS = 0;
static u64 SET_WINDOW = 0;
static u64 OWNER_AWAKE = 0;
static u64 ORDER = 0;
extern "C" void t_owner_setWindow(u64 o, u64 cmd, u64 w) { unsafe { SET_WINDOW = w; } }
extern "C" void t_owner_awake(u64 o, u64 cmd) {
    unsafe { OWNER_AWAKE = OWNER_AWAKE + 1; }
    array.append(order(), o);
}
extern "C" void t_awake_awake(u64 o, u64 cmd) { array.append(order(), o); }
// The owner's ok and other (A11a bindings): NSNumbers; GETS logs the
// getters' calls (1 ok, 2 other) in order.
static u64 OK_V = 0;
static u64 OTHER_V = 0;
static u64[16] GETS = {};
static usize NGETS = 0;
void got(u64 which) {
    unsafe {
        if (NGETS < 16) GETS[NGETS] = which;
        NGETS = NGETS + 1;
    }
}
extern "C" u64 t_owner_ok(u64 o, u64 cmd) {
    got(1);
    unsafe { return OK_V; }
}
extern "C" void t_owner_setOk(u64 o, u64 cmd, u64 v) { unsafe { OK_V = v; } }
extern "C" u64 t_owner_other(u64 o, u64 cmd) {
    got(2);
    unsafe { return OTHER_V; }
}
extern "C" void t_owner_setOther(u64 o, u64 cmd, u64 v) { unsafe { OTHER_V = v; } }
u64 order() {
    unsafe {
        if (ORDER == 0) ORDER = array.make(object.array_callbacks(), true);
        return ORDER;
    }
}
void reset_load() {
    unsafe {
        SET_WINDOW = 0;
        OWNER_AWAKE = 0;
        if (ORDER != 0) object.release(ORDER);
        ORDER = 0;
    }
}
u64 run_class(str name, str ivar) {
    u64 k = api.quasar_objc_allocateClassPair(nsobject.class_object(), classes.copy_cstr(name), 0);
    u8 ok = api.quasar_class_addIvar(k, classes.copy_cstr(ivar), 8, 3, classes.copy_cstr("@"));
    api.quasar_objc_registerClassPair(k);
    return k;
}
void define_load_classes() {
    u64 o = run_class("QOwner", "_label");
    u64 a = run_class("QAwake", "_name");
    fbase.im(o, "setWindow:", "v24@0:8@16", base.fn_addr(t_owner_setWindow));
    fbase.im(o, "awakeFromNib", "v16@0:8", base.fn_addr(t_owner_awake));
    fbase.im(o, "ok", "@16@0:8", base.fn_addr(t_owner_ok));
    fbase.im(o, "setOk:", "v24@0:8@16", base.fn_addr(t_owner_setOk));
    fbase.im(o, "other", "@16@0:8", base.fn_addr(t_owner_other));
    fbase.im(o, "setOther:", "v24@0:8@16", base.fn_addr(t_owner_setOther));
    fbase.im(a, "awakeFromNib", "v16@0:8", base.fn_addr(t_awake_awake));
    unsafe {
        OWNER_CLS = o;
        AWAKE_CLS = a;
    }
}
u64 ivar_value(u64 o, str name) {
    u64 v = api.quasar_class_getInstanceVariable(classes.isa(o), classes.copy_cstr(name));
    if (v == 0) return 0;
    return classes.rd(o + u64(api.quasar_ivar_getOffset(v)));
}
u64 new_owner() { unsafe { return m0(m0(OWNER_CLS, "alloc"), "init"); } }
u64 nsdata_of(const Vec<u8, Heap>& v) {
    return dispatch.send2(cls_named("NSData"), sel("dataWithBytes:length:"), u64(usize(addr(v->as_slice().as_ptr()))), u64(v->len()));
}
u64 nib_from(const Vec<u8, Heap>& v) {
    return m0(dispatch.send2(m0(cls_named("NSNib"), "alloc"), sel("initWithNibData:bundle:"), nsdata_of(v), 0), "autorelease");
}
// Instantiates nib for owner; the top-level objects at *top.
bool inst(u64 nib, u64 owner, u64 top_at) {
    return (dispatch.send2(nib, sel("instantiateWithOwner:topLevelObjects:"), owner, top_at) & 0xff) != 0;
}
bool failure_is(str want) { return why_is(nibload.last_failure(), want); }
u64 count_kind(u64 a, str cls) {
    u64 n = 0;
    for (u64 i = 0; i < m0(a, "count"); i++) {
        if (isk(m1(a, "objectAtIndex:", i), cls)) n++;
    }
    return n;
}
bool same_sel(u64 a, str s) { return a == sel(s); }
bool isk(u64 o, str c) { return o != 0 && (dispatch.send1(o, sel("isKindOfClass:"), cls_named(c)) & 0xff) != 0; }

// 701: bindings from a nib (A11a): the button's enabled (through
// NSNegateBoolean) and enabled2, bound to File's Owner; enabled names
// enabled2 as its previous connector, so enabled2 is bound first.
void binding_load_tests() {
    reset_load();
    unsafe {
        OK_V = number.false_obj();
        OTHER_V = number.true_obj();
        NGETS = 0;
    }
    Vec<u8, Heap> b = load_nib(701);
    u64 owner = new_owner();
    u64 top = 0;
    check.that(inst(nib_from(&b), owner, u64(usize(addr(&top)))), "a nib with bindings loads");
    u64 win = 0;
    for (u64 i = 0; top != 0 && i < m0(top, "count"); i++) {
        u64 o = m1(top, "objectAtIndex:", i);
        if (isk(o, "NSWindow")) win = o;
    }
    u64 cv = win != 0 ? m0(win, "contentView") : 0;
    u64 btn = cv != 0 && m0(m0(cv, "subviews"), "count") == 1 ? m1(m0(cv, "subviews"), "objectAtIndex:", 0) : 0;
    u64 first = 0;
    unsafe { first = NGETS > 0 ? GETS[0] : 0; }
    check.that(first == 2, "NSPreviousConnector: the previous binding (enabled2: other) is made first");
    // Each binding made once: enabled2 reads other; enabled then reads ok
    // and the ANDed other. A binding made again would read them again.
    u64 reads = 0;
    unsafe { reads = u64(NGETS); }
    check.that(reads == 3, "each binding made once (the owner read 3 times while loading)");
    check.that(btn != 0 && (m0(btn, "isEnabled") & 0xff) != 0, "enabled: NOT ok (NO) AND other (YES)");
    u64 info = btn != 0 ? m1(btn, "infoForBinding:", cfs("enabled")) : 0;
    check.that(info != 0 && m1(info, "objectForKey:", cfs("NSObservedObject")) == owner &&
                   str_is(m1(info, "objectForKey:", cfs("NSObservedKeyPath")), "self.ok") &&
                   str_is(m1(m1(info, "objectForKey:", cfs("NSOptions")), "objectForKey:", cfs("NSValueTransformerName")), "NSNegateBoolean"),
               "the binding's info: File's Owner, the key path and the options from the nib");
    u64 x = dispatch.send2(owner, sel("setValue:forKey:"), number.true_obj(), cfs("ok"));
    check.that(btn != 0 && (m0(btn, "isEnabled") & 0xff) == 0, "the owner's ok set to YES: the button is disabled");
    x = dispatch.send2(owner, sel("setValue:forKey:"), number.false_obj(), cfs("ok"));
    x = dispatch.send2(owner, sel("setValue:forKey:"), number.false_obj(), cfs("other"));
    check.that(btn != 0 && (m0(btn, "isEnabled") & 0xff) == 0, "other set to NO: disabled (enabled2 ANDed)");
    x = dispatch.send2(owner, sel("setValue:forKey:"), number.true_obj(), cfs("other"));
    check.that(btn != 0 && (m0(btn, "isEnabled") & 0xff) != 0, "other set to YES: enabled again");
    if (win != 0) x = m0(win, "orderOut:");
}

// (A12c) A loaded search field's predicate binding sets the owner's ok.
void search_load_test() {
    Vec<u8, Heap> b = search_nib(810);
    u64 owner = new_owner();
    u64 top = 0;
    check.that(inst(nib_from(&b), owner, u64(usize(addr(&top)))), "a nib with a search field's predicate binding loads");
    u64 sf = top != 0 && m0(top, "count") == 1 ? m1(top, "objectAtIndex:", 0) : 0;
    u64 x = sf != 0 ? m1(sf, "setStringValue:", cfs("abc")) : 0;
    x = sf != 0 ? m1(m0(sf, "cell"), "_searchFieldSearch:", 0) : 0;
    u64 p = 0;
    unsafe { p = OK_V; }
    check.that(p != 0 && isk(p, "NSPredicate") && why_is(m0(p, "predicateFormat"), "message CONTAINS \"abc\" OR component == \"abc\""),
               "searching sets the owner's ok to the format's predicate with each $value replaced");
    x = sf != 0 ? m1(sf, "setStringValue:", cfs("")) : 0;
    x = sf != 0 ? m1(m0(sf, "cell"), "_searchFieldSearch:", 0) : 0;
    unsafe { p = OK_V; }
    check.that(sf != 0 && p == 0, "an empty search sets it to nil");
}
void load_tests() {
    define_load_classes();
    // 700: everything connected.
    reset_load();
    Vec<u8, Heap> b = load_nib(700);
    u64 owner = new_owner();
    u64 top = 0;
    check.that(inst(nib_from(&b), owner, u64(usize(addr(&top)))), "a nib loads (NSNib instantiateWithOwner:topLevelObjects:)");
    u64 win = 0;
    u64 sw = 0;
    unsafe { sw = SET_WINDOW; }
    check.that(top != 0 && m0(top, "count") == 4 && count_kind(top, "NSWindow") == 1 && count_kind(top, "NSMenu") == 1 &&
                   count_kind(top, "QAwake") == 2,
               "the top-level objects: the window, the menu, the two custom objects (not their children)");
    for (u64 i = 0; top != 0 && i < m0(top, "count"); i++) {
        u64 o = m1(top, "objectAtIndex:", i);
        if (isk(o, "NSWindow")) win = o;
    }
    check.that(win != 0 && sw == win, "an outlet through the owner's setter (setWindow:)");
    u64 cv = win != 0 ? m0(win, "contentView") : 0;
    u64 btn = cv != 0 && m0(m0(cv, "subviews"), "count") == 1 ? m1(m0(cv, "subviews"), "objectAtIndex:", 0) : 0;
    check.that(btn != 0 && ivar_value(owner, "_label") == btn, "an outlet through the owner's instance variable (_label)");
    // Set as setValue:forKey: sets it: retained (the button's superview
    // holds it too), the old object released.
    u64 rc_before = btn != 0 ? m0(btn, "retainCount") : 0;
    u64 rc_super = 0;
    if (btn != 0 && cv != 0) {
        u64 keep = fbase.retain(btn);
        u64 x = m0(btn, "removeFromSuperview");
        rc_super = m0(btn, "retainCount");
        u64 y = m1(cv, "addSubview:", btn);
        fbase.release(keep);
    }
    check.that(btn != 0 && rc_before >= 2 && rc_super == rc_before, "the instance variable outlet holds a retain of its own (A11c)");
    check.that(btn != 0 && m0(btn, "target") == owner && same_sel(m0(btn, "action"), "doIt:"), "an action: the button's target and action");
    check.that(win != 0 && m0(win, "delegate") == owner, "an outlet of another object (the window's delegate)");
    u64 mnu = 0;
    for (u64 i = 0; top != 0 && i < m0(top, "count"); i++) {
        u64 o = m1(top, "objectAtIndex:", i);
        if (isk(o, "NSMenu")) mnu = o;
    }
    u64 item = mnu != 0 ? m1(mnu, "itemAtIndex:", 0) : 0;
    check.that(item != 0 && m0(item, "target") == 0 && same_sel(m0(item, "action"), "openIt:"), "an action to First Responder: no target");
    u64 qa = 0;
    u64 qb = 0;
    u64 fr = 0;
    u64 ord = order();
    check.that(array.count(ord) == 4, "awakeFromNib: once to each custom object and to File's Owner");
    if (array.count(ord) == 4) {
        qa = array.value(ord, 0);
        qb = array.value(ord, 1);
        fr = array.value(ord, 2);
        check.that(array.value(ord, 3) == owner && qa != qb && qb != fr, "awakeFromNib: the nib's order of its objects, then File's Owner");
        check.that(str_is(ivar_value(qa, "_name"), "Ann") && ivar_value(qb, "_name") == 0, "a user-defined runtime attribute (setValue:forKeyPath:)");
    }
    check.that(win != 0 && (m0(win, "isVisible") & 0xff) != 0 && m0(cls_named("NSApplication"), "sharedApplication") != 0 &&
                   m0(m0(cls_named("NSApplication"), "sharedApplication"), "keyWindow") == win,
               "a window visible at launch: ordered front and key");
    check.that(m0(m0(cls_named("NSApplication"), "sharedApplication"), "mainMenu") != mnu, "the main menu: not set for an owner that is not the application");
    if (win != 0) u64 x = m0(win, "orderOut:");
    // 704: no visible windows; the application as File's Owner.
    reset_load();
    Vec<u8, Heap> b4 = load_nib(704);
    u64 app = m0(cls_named("NSApplication"), "sharedApplication");
    top = 0;
    check.that(inst(nib_from(&b4), app, u64(usize(addr(&top)))), "a nib loads for the application");
    u64 win4 = 0;
    for (u64 i = 0; top != 0 && i < m0(top, "count"); i++) {
        u64 o = m1(top, "objectAtIndex:", i);
        if (isk(o, "NSWindow")) win4 = o;
        if (isk(o, "NSMenu")) mnu = o;
    }
    check.that(win4 != 0 && (m0(win4, "isVisible") & 0xff) == 0, "a window not visible at launch stays hidden");
    check.that(m0(app, "mainMenu") == mnu, "the menu named _NSMainMenu becomes the application's main menu");
    binding_load_tests();
    search_load_test();
    // Refusals: nothing connected, nothing awakened.
    u64[6] vs = {702, 703, 705, 706, 707, 701};
    str<'static>[6] whys = {"a help connector (NSIBHelpConnector): help anchors are not available",
                            "class QNope (a custom object) is not available",
                            "the binding option NSFancy (of the binding \"hidden\") is not available",
                            "the binding \"predicate\" of NSButton is not available",
                            "the value transformer Nope (of the binding \"hidden\") is not available",
                            "the binding \"enabled\" to \"self.ok\" has no source or destination (a binding to File's Owner needs an owner)"};
    for (usize i = 0; i < 6; i++) {
        reset_load();
        Vec<u8, Heap> br = load_nib(u32(vs[i]));
        u64 o2 = new_owner();
        top = 1;
        bool ok = inst(nib_from(&br), vs[i] == 701 ? 0 : o2, u64(usize(addr(&top))));
        u64 sw2 = 0;
        unsafe { sw2 = SET_WINDOW; }
        check.that(!ok && top == 0 && failure_is(whys[i]) && sw2 == 0 && array.count(order()) == 0,
                   "a refused nib: NO, no objects, nothing connected or awakened");
        fbase.release(o2);
    }
    // (R4c) A help connector whose file is NSToolTipHelpKey is the
    // destination's tool tip (its marker); 702's, with another file, is
    // refused above.
    reset_load();
    Vec<u8, Heap> btt = load_nib(708);
    u64 o4 = new_owner();
    top = 0;
    check.that(inst(nib_from(&btt), o4, u64(usize(addr(&top)))), "(R4c) a nib with a tool-tip help connector loads");
    u64 tipped = 0;
    for (u64 i = 0; top != 0 && i < m0(top, "count"); i++) {
        u64 o = m1(top, "objectAtIndex:", i);
        if (isk(o, "NSWindow")) {
            u64 subs = m0(m0(o, "contentView"), "subviews");
            if (m0(subs, "count") == 1) tipped = m1(subs, "objectAtIndex:", 0);
            u64 x = m0(o, "orderOut:");
        }
    }
    check.that(tipped != 0 && isk(tipped, "NSButton") && str_is(m0(tipped, "toolTip"), "Go"), "(R4c) the help connector's marker is the button's tool tip");
    fbase.release(o4);
    // Without topLevelObjects: still loads (the objects kept).
    reset_load();
    Vec<u8, Heap> b5 = load_nib(704);
    u64 o3 = new_owner();
    check.that((dispatch.send2(nib_from(&b5), sel("instantiateWithOwner:topLevelObjects:"), o3, 0) & 0xff) != 0, "loading without topLevelObjects");
    unsafe { sw = SET_WINDOW; }
    check.that(sw != 0 && (m0(sw, "isVisible") & 0xff) == 0 && m0(m0(sw, "contentView"), "window") == sw, "its window kept, outlets made");
    // Nib data that is not a nib.
    Vec<u8, Heap> junk = Vec::<u8, Heap>.with(Heap.new());
    for (u32 i = 0; i < 40; i++) junk.push(u8(i));
    top = 1;
    check.that(!inst(nib_from(&junk), o3, u64(usize(addr(&top)))) && top == 0, "bytes that are not a nib: NO");
    check.that(dispatch.send2(m0(cls_named("NSNib"), "alloc"), sel("initWithNibData:bundle:"), 0, 0) == 0, "initWithNibData: nil data gives nil");
    // An owner without the outlet's setter or variable: logged, the rest made.
    reset_load();
    Vec<u8, Heap> b6 = load_nib(700);
    u64 plain = m0(m0(cls_named("NSObject"), "alloc"), "init");
    top = 0;
    check.that(inst(nib_from(&b6), plain, u64(usize(addr(&top)))) && array.count(order()) == 3, "an owner without the outlets: loads, its outlets not made");
    for (u64 i = 0; top != 0 && i < m0(top, "count"); i++) {
        u64 o = m1(top, "objectAtIndex:", i);
        if (isk(o, "NSWindow")) u64 x = m0(o, "orderOut:");
    }
    bundle_tests();
    table_nib_tests();
}

// ---- bundles: names, .lproj, nib directories ---------------------------------------------------

u64 cfs(str s) { return fbase.ar(string.from_str(s)); }
void write_bytes(u64 path, const Vec<u8, Heap>& v) {
    u64 x = dispatch.send2(nsdata_of(v), sel("writeToFile:atomically:"), path, 0);
}
u64 path_in(u64 dir, str name) { return m1(dir, "stringByAppendingPathComponent:", cfs(name)); }
extern "C" u64 t_stub4(u64 o, u64 s, u64 a, u64 b, u64 c, u64 d) { return 0; }
// [o s:a b:b c:c d:d] (integer and pointer arguments).
u64 send4(u64 o, u64 s, u64 a, u64 b, u64 c, u64 d) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64) f = t_stub4;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, a, b, c, d);
    }
}
void mkdirs(u64 p) {
    u64 fm = m0(cls_named("NSFileManager"), "defaultManager");
    u64 x = send4(fm, sel("createDirectoryAtPath:withIntermediateDirectories:attributes:error:"), p, 1, 0, 0);
}
void bundle_tests() {
    u64 fm = m0(cls_named("NSFileManager"), "defaultManager");
    u64 root = path_in(m0(cls_named("NSProcessInfo"), "processInfo") != 0 ? cfs("/tmp") : cfs("/tmp"), "quasar-nibload-test.bundle");
    u64 rm = dispatch.send2(fm, sel("removeItemAtPath:error:"), root, 0);
    u64 res = path_in(path_in(root, "Contents"), "Resources");
    u64 lp = path_in(res, "en.lproj");
    mkdirs(lp);
    u64 plist = cfs("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\"><dict><key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleIdentifier</key><string>org.quasar.nibtest</string></dict></plist>\n");
    u64 x = msg.send3(plist, sel("writeToFile:atomically:encoding:error:"), path_in(path_in(root, "Contents"), "Info.plist"), 0, 4);
    Vec<u8, Heap> nib = load_nib(704);
    write_bytes(path_in(lp, "Load.nib"), &nib);
    // A nib directory: keyedobjects-101300.nib is taken (110600 Quasar's
    // version), keyedobjects-120000.nib (junk) is not.
    u64 nd = path_in(res, "Dir.nib");
    mkdirs(nd);
    Vec<u8, Heap> cell = cell_nib(0);
    write_bytes(path_in(nd, "keyedobjects-101300.nib"), &cell);
    Vec<u8, Heap> junk = Vec::<u8, Heap>.with(Heap.new());
    for (u32 i = 0; i < 40; i++) junk.push(u8(i));
    write_bytes(path_in(nd, "keyedobjects-120000.nib"), &junk);
    write_bytes(path_in(nd, "keyedobjects-100000.nib"), &junk);
    // keyedobjects.nib before the numbered files.
    u64 np = path_in(res, "Plain.nib");
    mkdirs(np);
    write_bytes(path_in(np, "keyedobjects.nib"), &cell);
    write_bytes(path_in(np, "keyedobjects-101300.nib"), &junk);
    u64 nd2 = path_in(res, "Late.nib");
    mkdirs(nd2);
    write_bytes(path_in(nd2, "keyedobjects-120000.nib"), &cell);
    u64 b = m1(cls_named("NSBundle"), "bundleWithPath:", root);
    check.that(b != 0, "the test bundle");
    reset_load();
    u64 owner = new_owner();
    u64 top = 0;
    bool ok = (msg.send3(b, sel("loadNibNamed:owner:topLevelObjects:"), cfs("Load"), owner, u64(usize(addr(&top)))) & 0xff) != 0;
    u64 sw = 0;
    unsafe { sw = SET_WINDOW; }
    check.that(ok && top != 0 && m0(top, "count") == 4 && sw != 0, "loadNibNamed:owner:topLevelObjects: from the bundle's en.lproj");
    top = 0;
    ok = (msg.send3(b, sel("loadNibNamed:owner:topLevelObjects:"), cfs("Load.nib"), owner, u64(usize(addr(&top)))) & 0xff) != 0;
    check.that(ok && top != 0, "a name with .nib");
    top = 1;
    ok = (msg.send3(b, sel("loadNibNamed:owner:topLevelObjects:"), cfs("Nope"), owner, u64(usize(addr(&top)))) & 0xff) != 0;
    check.that(!ok && top == 0 && failure_is("the nib Nope is not in the bundle's resources"), "a nib that is not there: NO");
    u64 dn = dispatch.send2(m0(cls_named("NSNib"), "alloc"), sel("initWithNibNamed:bundle:"), cfs("Dir"), b);
    top = 0;
    check.that(dn != 0 && inst(dn, owner, u64(usize(addr(&top)))) && top != 0 && m0(top, "count") == 1, "a nib directory: the newest keyedobjects file for Quasar's macOS version");
    if (dn != 0) fbase.release(dn);
    u64 pn = dispatch.send2(m0(cls_named("NSNib"), "alloc"), sel("initWithNibNamed:bundle:"), cfs("Plain"), b);
    top = 0;
    check.that(pn != 0 && inst(pn, owner, u64(usize(addr(&top)))) && top != 0 && m0(top, "count") == 1, "a nib directory: keyedobjects.nib first");
    if (pn != 0) fbase.release(pn);
    u64 ln = dispatch.send2(m0(cls_named("NSNib"), "alloc"), sel("initWithNibNamed:bundle:"), cfs("Late"), b);
    check.that(ln == 0 && why_contains(nibload.last_failure(), "has no keyedobjects file for this macOS version"), "a nib directory only for later versions: nil");
    check.that(dispatch.send2(m0(cls_named("NSNib"), "alloc"), sel("initWithNibNamed:bundle:"), cfs("Nope"), b) == 0, "initWithNibNamed: a nib that is not there gives nil");
    // A view controller's nib: File's Owner's view outlet.
    u64 vc = dispatch.send2(m0(cls_named("NSViewController"), "alloc"), sel("initWithNibName:bundle:"), cfs("Dir"), b);
    u64 v = m0(vc, "view");
    check.that(v != 0 && isk(v, "NSView") && view.frame(v).size.width == 100.0,
               "NSViewController loads its nib (the view outlet)");
    fbase.release(vc);
    // A document's window nib: a window controller with the document as owner.
    u64 rm2 = dispatch.send2(fm, sel("removeItemAtPath:error:"), root, 0);
}
bool why_contains(u64 why, str want) {
    if (why == 0) return false;
    buf.Buf b = buf.make();
    string.utf8(why, &mut b);
    str got = buf.view(&b);
    bool r = false;
    for (usize i = 0; !r && i + want.len <= got.len; i++) {
        bool m = true;
        for (usize j = 0; m && j < want.len; j++) m = got[i + j] == want[j];
        r = m;
    }
    if (!r) io.println("      got '{}', want it to contain '{}'", got, want);
    buf.release(&mut b);
    return r;
}

// ---- a table's cell view nibs -------------------------------------------------------------------

void table_nib_tests() {
    u64 t = m0(m0(cls_named("NSTableView"), "alloc"), "init");
    Vec<u8, Heap> cell = cell_nib(0);
    u64 nib = nib_from(&cell);
    u64 x = dispatch.send2(t, sel("registerNib:forIdentifier:"), nib, cfs("c"));
    check.that(m0(m0(t, "registeredNibsByIdentifier"), "count") == 1 && m1(m0(t, "registeredNibsByIdentifier"), "objectForKey:", cfs("c")) == nib,
               "registerNib:forIdentifier: and registeredNibsByIdentifier");
    u64 v = dispatch.send2(t, sel("makeViewWithIdentifier:owner:"), cfs("c"), 0);
    check.that(v != 0 && str_is(m0(v, "identifier"), "c") && view.frame(v).size.width == 100.0, "makeViewWithIdentifier:owner: from the registered nib, with the identifier");
    u64 v2 = dispatch.send2(t, sel("makeViewWithIdentifier:owner:"), cfs("c"), 0);
    check.that(v2 != 0 && v2 != v, "each call instantiates the nib again");
    check.that(dispatch.send2(t, sel("makeViewWithIdentifier:owner:"), cfs("other"), 0) == 0, "an identifier with no nib: nil");
    x = dispatch.send2(t, sel("registerNib:forIdentifier:"), 0, cfs("c"));
    check.that(m0(m0(t, "registeredNibsByIdentifier"), "count") == 0 && dispatch.send2(t, sel("makeViewWithIdentifier:owner:"), cfs("c"), 0) == 0,
               "registerNib:nil removes it");
    // A nib with no top-level view.
    Vec<u8, Heap> b = load_nib(704);
    x = dispatch.send2(t, sel("registerNib:forIdentifier:"), nib_from(&b), cfs("w"));
    reset_load();
    u64 w = dispatch.send2(t, sel("makeViewWithIdentifier:owner:"), cfs("w"), new_owner());
    check.that(w == 0, "a cell nib without a top-level view: nil");
    fbase.release(t);
}

int main(void) {
    // The Application placeholder makes the shared application: offscreen
    // (docs/APPKIT.md AD-10).
    unsafe { setenv(c"QUASAR_APPKIT_BACKEND", c"offscreen", 1); }
    frameworks.init();
    define_classes();
    sample_tests();
    refusal_tests();
    appkit_tests();
    control_tests();
    window_tests();
    table_tests();
    stack_tests();
    search_tests();
    matrix_tests();
    token_tests();
    load_tests();
    return check.finish("test_nibcoder");
}
