// emulator.objc.faffine: NSAffineTransform (docs/FOUNDATION.md §6,
// docs/APPKIT.md A4), from Foundation's documentation.
//
// The matrix is NSAffineTransformStruct {m11, m12, m21, m22, tX, tY},
// CGAffineTransform's {a, b, c, d, tx, ty}: a point (x, y) goes to
// (m11 x + m21 y + tX, m12 x + m22 y + tY). translate, rotate and scale
// apply before the existing transform (as CGAffineTransformTranslate and
// the others do); appendTransform: applies the other transform after
// this one, prependTransform: before. invert leaves a singular matrix as
// it is (CGAffineTransformInvert's rule; Foundation does not document
// one). The drawing methods (set, concat) and transformBezierPath: are
// AppKit's additions; set and concat act on the current
// NSGraphicsContext through a hook AppKit installs.
@mode(controlled) module emulator.objc.faffine;
import emulator.core.log;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

extern "C" { f64 sin(f64 x); f64 cos(f64 x); }

static u64 CLS = 0;
public u64 cls() { unsafe { return CLS; } }

// +8 the six doubles.
public constexpr u32 SIZE = 56;

public geometry.Affine get(u64 o) {
    geometry.Affine t = geometry.identity();
    unsafe { base.copy(u64(addr(&mut t)), o + 8, 48); }
    return t;
}
public void put(u64 o, geometry.Affine t) {
    unsafe { base.copy(o + 8, u64(addr(&t)), 48); }
}
public bool is_transform(u64 o) { return o != 0 && fbase.kind_of(o, cls()); }

public extern "C" u64 quasar_NSAffineTransform_transform(u64 c, u64 cmd) {
    u64 o = nsobject.create(c, 0);
    put(o, geometry.identity());
    return fbase.ar(o);
}
public extern "C" u64 quasar_NSAffineTransform_init(u64 o, u64 cmd) {
    put(o, geometry.identity());
    return o;
}
public extern "C" u64 quasar_NSAffineTransform_initWithTransform(u64 o, u64 cmd, u64 other) {
    put(o, is_transform(other) ? get(other) : geometry.identity());
    return o;
}
public extern "C" u64 quasar_NSAffineTransform_copy(u64 o, u64 cmd, u64 zone) {
    u64 n = nsobject.create(cls(), 0);
    put(n, get(o));
    return n;
}

public extern "C" void quasar_NSAffineTransform_translate(u64 o, u64 cmd, f64 x, f64 y) {
    put(o, geometry.quasar_CGAffineTransformTranslate(get(o), x, y));
}
public extern "C" void quasar_NSAffineTransform_rotateDegrees(u64 o, u64 cmd, f64 d) {
    put(o, geometry.quasar_CGAffineTransformRotate(get(o), d * 3.141592653589793 / 180.0));
}
public extern "C" void quasar_NSAffineTransform_rotateRadians(u64 o, u64 cmd, f64 r) {
    put(o, geometry.quasar_CGAffineTransformRotate(get(o), r));
}
public extern "C" void quasar_NSAffineTransform_scale(u64 o, u64 cmd, f64 s) {
    put(o, geometry.quasar_CGAffineTransformScale(get(o), s, s));
}
public extern "C" void quasar_NSAffineTransform_scaleXY(u64 o, u64 cmd, f64 x, f64 y) {
    put(o, geometry.quasar_CGAffineTransformScale(get(o), x, y));
}
public extern "C" void quasar_NSAffineTransform_invert(u64 o, u64 cmd) {
    if (geometry.invert(get(o)) is some(t)) put(o, t);
}
public extern "C" void quasar_NSAffineTransform_append(u64 o, u64 cmd, u64 other) {
    if (!is_transform(other)) return;
    put(o, geometry.concat(get(o), get(other)));
}
public extern "C" void quasar_NSAffineTransform_prepend(u64 o, u64 cmd, u64 other) {
    if (!is_transform(other)) return;
    put(o, geometry.concat(get(other), get(o)));
}
public extern "C" geometry.Point quasar_NSAffineTransform_transformPoint(u64 o, u64 cmd, geometry.Point p) {
    return geometry.apply(p, get(o));
}
// A size is a vector: no translation.
public extern "C" geometry.Size quasar_NSAffineTransform_transformSize(u64 o, u64 cmd, geometry.Size s) {
    geometry.Affine t = get(o);
    return geometry.Size{t.a * s.width + t.c * s.height, t.b * s.width + t.d * s.height};
}
public extern "C" void quasar_NSAffineTransform_transformStruct(u64 out, u64 o, u64 cmd) {
    unsafe { base.copy(out, o + 8, 48); }
}
public extern "C" void quasar_NSAffineTransform_setTransformStruct(u64 o, u64 cmd, geometry.Affine t) { put(o, t); }
public extern "C" u8 quasar_NSAffineTransform_isEqual(u64 o, u64 cmd, u64 x) {
    if (x == o) return 1;
    if (!is_transform(x)) return 0;
    return geometry.quasar_CGAffineTransformEqualToTransform(get(o), get(x)) ? 1 : 0;
}
public extern "C" u64 quasar_NSAffineTransform_hash(u64 o, u64 cmd) {
    geometry.Affine t = get(o);
    return u64(i64(t.a * 1000.0)) ^ (u64(i64(t.tx * 1000.0)) << 8) ^ (u64(i64(t.ty * 1000.0)) << 16);
}
public extern "C" u64 quasar_NSAffineTransform_description(u64 o, u64 cmd) {
    geometry.Affine t = get(o);
    buf.Buf b = buf.make();
    buf.text(&mut b, "{m11:");
    number.double_text(t.a, &mut b);
    buf.text(&mut b, ", m12:");
    number.double_text(t.b, &mut b);
    buf.text(&mut b, ", m21:");
    number.double_text(t.c, &mut b);
    buf.text(&mut b, ", m22:");
    number.double_text(t.d, &mut b);
    buf.text(&mut b, ", tX:");
    number.double_text(t.tx, &mut b);
    buf.text(&mut b, ", tY:");
    number.double_text(t.ty, &mut b);
    buf.text(&mut b, "}");
    u64 s = string.from_bytes(b.p, usize(b.len), string.ENC_UTF8);
    buf.release(&mut b);
    return fbase.ar(s);
}

// The drawing hook: f(transform, set) where set is 1 for -set, 0 for
// -concat (AppKit installs it).
static u64 DRAW = 0;
public void set_draw_hook(u64 f) { unsafe { DRAW = f; } }
void draw(u64 o, u64 set, str what) {
    u64 f = 0;
    unsafe { f = DRAW; }
    if (f == 0) {
        log.warn("-[NSAffineTransform {}]: AppKit is not loaded; nothing done", what);
        return;
    }
    u64 r = base.call2(f, o, set);
}
public extern "C" void quasar_NSAffineTransform_set(u64 o, u64 cmd) { draw(o, 1, "set"); }
public extern "C" void quasar_NSAffineTransform_concat(u64 o, u64 cmd) { draw(o, 0, "concat"); }

// Defines the class (the caller holds classes.LOCK).
public void install() {
    u64 c = fbase.define("NSAffineTransform", nsobject.class_object(), 0, SIZE);
    unsafe { CLS = c; }
    fbase.cm(c, "transform", "@16@0:8", base.fn_addr(quasar_NSAffineTransform_transform));
    fbase.im(c, "init", "@16@0:8", base.fn_addr(quasar_NSAffineTransform_init));
    fbase.im(c, "initWithTransform:", "@24@0:8@16", base.fn_addr(quasar_NSAffineTransform_initWithTransform));
    fbase.im(c, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSAffineTransform_copy));
    fbase.im(c, "translateXBy:yBy:", "v32@0:8d16d24", base.fn_addr(quasar_NSAffineTransform_translate));
    fbase.im(c, "rotateByDegrees:", "v24@0:8d16", base.fn_addr(quasar_NSAffineTransform_rotateDegrees));
    fbase.im(c, "rotateByRadians:", "v24@0:8d16", base.fn_addr(quasar_NSAffineTransform_rotateRadians));
    fbase.im(c, "scaleBy:", "v24@0:8d16", base.fn_addr(quasar_NSAffineTransform_scale));
    fbase.im(c, "scaleXBy:yBy:", "v32@0:8d16d24", base.fn_addr(quasar_NSAffineTransform_scaleXY));
    fbase.im(c, "invert", "v16@0:8", base.fn_addr(quasar_NSAffineTransform_invert));
    fbase.im(c, "appendTransform:", "v24@0:8@16", base.fn_addr(quasar_NSAffineTransform_append));
    fbase.im(c, "prependTransform:", "v24@0:8@16", base.fn_addr(quasar_NSAffineTransform_prepend));
    fbase.im(c, "transformPoint:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSAffineTransform_transformPoint));
    fbase.im(c, "transformSize:", "{CGSize=dd}32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSAffineTransform_transformSize));
    fbase.im(c, "transformStruct", "{NSAffineTransformStruct=dddddd}16@0:8", base.fn_addr(quasar_NSAffineTransform_transformStruct));
    fbase.im(c, "setTransformStruct:", "v64@0:8{NSAffineTransformStruct=dddddd}16", base.fn_addr(quasar_NSAffineTransform_setTransformStruct));
    fbase.im(c, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSAffineTransform_isEqual));
    fbase.im(c, "hash", "Q16@0:8", base.fn_addr(quasar_NSAffineTransform_hash));
    fbase.im(c, "description", "@16@0:8", base.fn_addr(quasar_NSAffineTransform_description));
    fbase.im(c, "set", "v16@0:8", base.fn_addr(quasar_NSAffineTransform_set));
    fbase.im(c, "concat", "v16@0:8", base.fn_addr(quasar_NSAffineTransform_concat));
}

// ---- exports ----------------------------------------------------------------------------

public constexpr u32 COUNT = 2;
public str<'static> symbol_name(u32 i) { return i == 0 ? "_OBJC_CLASS_$_NSAffineTransform" : "_OBJC_METACLASS_$_NSAffineTransform"; }
public optional<u64> lookup(str n) {
    u64 c = cls();
    if (c == 0) return none;
    if (base.same(n, "_OBJC_CLASS_$_NSAffineTransform")) return some(c);
    if (base.same(n, "_OBJC_METACLASS_$_NSAffineTransform")) return some(classes.isa(c));
    return none;
}
