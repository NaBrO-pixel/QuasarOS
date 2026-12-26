// emulator.cocoa.bezier: NSBezierPath and AppKit's rectangle functions
// (NSRectFill and the others), docs/FRAMEWORKS.md §7b, docs/APPKIT.md A4,
// from AppKit's documentation.
//
// A path is a CGMutablePath (graphics/path.nc) with its own line width,
// cap, join, miter limit, flatness, dash and winding rule, which stroke
// and fill use (within a saved graphics state) whatever the context's are.
// Elements as NSBezierPath reports them: move 0, line 1, cubic curve 2,
// close 3, quadratic curve 4 (macOS 14's). As on macOS, a line or curve
// with no current point raises NSGenericException; the bounds of an empty
// path are NSZeroRect.
//
// NSRectFill, NSFrameRect and their variants draw with the current fill
// colour and NSCompositingOperationCopy, as AppKit documents;
// NSRectFillUsingOperation takes the operation. Without a current context
// they warn and do nothing.
@mode(controlled) module emulator.cocoa.bezier;
import emulator.cocoa.textkit;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.graphics.path;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.objc.classes;
import emulator.objc.faffine;
import emulator.objc.fbase;
import emulator.objc.nsobject;

static u64 CLS = 0;
public u64 cls() { unsafe { return CLS; } }
static f64 DEFAULT_WIDTH = 1.0;

// +8 the CGMutablePath (owned), +16 line width, +24 cap, +32 join, +40
// miter limit, +48 flatness, +56 winding rule (0 nonzero, 1 even-odd),
// +64 dash count, +72 dash lengths (doubles, owned), +80 dash phase.
public constexpr u32 SIZE = 88;

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
u64 cgpath(u64 o) { return base.load64(o + 8); }
geometry.Affine id() { return geometry.identity(); }
public bool is_path(u64 o) { return o != 0 && cls() != 0 && fbase.kind_of(o, cls()); }

void setup(u64 o) {
    base.store64(o + 8, path.quasar_CGPathCreateMutable());
    unsafe { setf(o, 16, DEFAULT_WIDTH); }
    setf(o, 40, 10.0);
    setf(o, 48, 0.6);
}
u64 fresh(u64 c) {
    u64 o = nsobject.create(c == 0 ? cls() : c, 0);
    setup(o);
    return o;
}

public extern "C" u64 quasar_NSBezierPath_init(u64 o, u64 cmd) {
    if (cgpath(o) == 0) setup(o);
    return o;
}
public extern "C" void quasar_NSBezierPath_dealloc(u64 o, u64 cmd) {
    if (cgpath(o) != 0) object.release(cgpath(o));
    if (base.load64(o + 72) != 0) base.mem_free(base.load64(o + 72));
    nsobject.dispose(o);
}
public extern "C" u64 quasar_NSBezierPath_copy(u64 o, u64 cmd, u64 zone) {
    u64 n = nsobject.create(classes.isa(o), 0);
    base.copy(n + 8, o + 8, usize(SIZE) - 8);
    base.store64(n + 8, path.quasar_CGPathCreateMutableCopy(cgpath(o)));
    u64 k = base.load64(o + 64);
    if (k != 0) {
        u64 d = base.mem_alloc(usize(k * 8));
        base.copy(d, base.load64(o + 72), usize(k * 8));
        base.store64(n + 72, d);
    }
    return n;
}

// ---- constructors -------------------------------------------------------------------------

public extern "C" u64 quasar_NSBezierPath_bezierPath(u64 c, u64 cmd) { return fbase.ar(fresh(c)); }
public extern "C" u64 quasar_NSBezierPath_withRect(u64 c, u64 cmd, geometry.Rect r) {
    u64 o = fresh(c);
    path.add_rect(cgpath(o), id(), r);
    return fbase.ar(o);
}
public extern "C" u64 quasar_NSBezierPath_withOval(u64 c, u64 cmd, geometry.Rect r) {
    u64 o = fresh(c);
    path.add_ellipse(cgpath(o), id(), r);
    return fbase.ar(o);
}
// The radii are clamped to half the rectangle's sides (AppKit's rule).
void rounded(u64 o, geometry.Rect r0, f64 rx, f64 ry) {
    geometry.Rect r = geometry.standardize(r0);
    if (rx > r.size.width / 2.0) rx = r.size.width / 2.0;
    if (ry > r.size.height / 2.0) ry = r.size.height / 2.0;
    if (rx < 0.0) rx = 0.0;
    if (ry < 0.0) ry = 0.0;
    bool ok = path.add_rounded_rect(cgpath(o), id(), r, rx, ry);
}
public extern "C" u64 quasar_NSBezierPath_withRounded(u64 c, u64 cmd, geometry.Rect r, f64 rx, f64 ry) {
    u64 o = fresh(c);
    rounded(o, r, rx, ry);
    return fbase.ar(o);
}
public extern "C" u64 quasar_NSBezierPath_withCGPath(u64 c, u64 cmd, u64 p) {
    u64 o = fresh(c);
    if (path.is_path(p)) path.add_path(cgpath(o), id(), p);
    return fbase.ar(o);
}

// ---- building -----------------------------------------------------------------------------

void need_current(u64 o, str what) {
    if (!path.has_current(cgpath(o))) {
        fbase.raise(fbase.GENERIC, "-[NSBezierPath lineToPoint:/curveToPoint:]: no current point for the path");
    }
}
public extern "C" void quasar_NSBezierPath_moveTo(u64 o, u64 cmd, geometry.Point p) { path.move_to(cgpath(o), id(), p.x, p.y); }
public extern "C" void quasar_NSBezierPath_lineTo(u64 o, u64 cmd, geometry.Point p) {
    need_current(o, "lineToPoint:");
    path.line_to(cgpath(o), id(), p.x, p.y, "");
}
public extern "C" void quasar_NSBezierPath_curveTo(u64 o, u64 cmd, geometry.Point p, geometry.Point c1, geometry.Point c2) {
    need_current(o, "curveToPoint:controlPoint1:controlPoint2:");
    path.curve_to(cgpath(o), id(), c1.x, c1.y, c2.x, c2.y, p.x, p.y, "");
}
public extern "C" void quasar_NSBezierPath_quadTo(u64 o, u64 cmd, geometry.Point p, geometry.Point c) {
    need_current(o, "curveToPoint:controlPoint:");
    path.quad_to(cgpath(o), id(), c.x, c.y, p.x, p.y, "");
}
public extern "C" void quasar_NSBezierPath_close(u64 o, u64 cmd) { path.close(cgpath(o)); }
geometry.Point cur(u64 o) { return path.current(cgpath(o)); }
public extern "C" void quasar_NSBezierPath_relMoveTo(u64 o, u64 cmd, geometry.Point p) {
    need_current(o, "relativeMoveToPoint:");
    geometry.Point q = cur(o);
    path.move_to(cgpath(o), id(), q.x + p.x, q.y + p.y);
}
public extern "C" void quasar_NSBezierPath_relLineTo(u64 o, u64 cmd, geometry.Point p) {
    need_current(o, "relativeLineToPoint:");
    geometry.Point q = cur(o);
    path.line_to(cgpath(o), id(), q.x + p.x, q.y + p.y, "");
}
public extern "C" void quasar_NSBezierPath_relCurveTo(u64 o, u64 cmd, geometry.Point p, geometry.Point c1, geometry.Point c2) {
    need_current(o, "relativeCurveToPoint:controlPoint1:controlPoint2:");
    geometry.Point q = cur(o);
    path.curve_to(cgpath(o), id(), q.x + c1.x, q.y + c1.y, q.x + c2.x, q.y + c2.y, q.x + p.x, q.y + p.y, "");
}
public extern "C" void quasar_NSBezierPath_appendPath(u64 o, u64 cmd, u64 other) {
    if (is_path(other)) path.add_path(cgpath(o), id(), cgpath(other));
}
public extern "C" void quasar_NSBezierPath_appendRect(u64 o, u64 cmd, geometry.Rect r) { path.add_rect(cgpath(o), id(), r); }
public extern "C" void quasar_NSBezierPath_appendOval(u64 o, u64 cmd, geometry.Rect r) { path.add_ellipse(cgpath(o), id(), r); }
public extern "C" void quasar_NSBezierPath_appendRounded(u64 o, u64 cmd, geometry.Rect r, f64 rx, f64 ry) { rounded(o, r, rx, ry); }
// Angles in degrees, counterclockwise (y up) unless clockwise.
public extern "C" void quasar_NSBezierPath_appendArcClockwise(u64 o, u64 cmd, geometry.Point c, f64 r, f64 a0, f64 a1, u8 cw) {
    f64 s = a0 * 3.141592653589793 / 180.0;
    f64 e = a1 * 3.141592653589793 / 180.0;
    path.add_sweep(cgpath(o), id(), c.x, c.y, r, s, path.arc_sweep(s, e, cw != 0));
}
public extern "C" void quasar_NSBezierPath_appendArc(u64 o, u64 cmd, geometry.Point c, f64 r, f64 a0, f64 a1) {
    quasar_NSBezierPath_appendArcClockwise(o, cmd, c, r, a0, a1, 0);
}
public extern "C" void quasar_NSBezierPath_appendArcFromPoint(u64 o, u64 cmd, geometry.Point p1, geometry.Point p2, f64 r) {
    need_current(o, "appendBezierPathWithArcFromPoint:toPoint:radius:");
    path.add_arc_to_point(cgpath(o), id(), p1.x, p1.y, p2.x, p2.y, r, "");
}
// count points from pts: a move to the first (a line when there is a
// current point), lines to the rest.
public extern "C" void quasar_NSBezierPath_appendPoints(u64 o, u64 cmd, u64 pts, i64 n) {
    for (i64 i = 0; i < n; i++) {
        f64 x = bitcast::<f64>(base.load64(pts + u64(i) * 16));
        f64 y = bitcast::<f64>(base.load64(pts + u64(i) * 16 + 8));
        if (i == 0 && !path.has_current(cgpath(o))) path.move_to(cgpath(o), id(), x, y);
        else path.line_to(cgpath(o), id(), x, y, "");
    }
}
public extern "C" void quasar_NSBezierPath_removeAll(u64 o, u64 cmd) { path.clear(cgpath(o)); }
public extern "C" void quasar_NSBezierPath_transform(u64 o, u64 cmd, u64 t) {
    if (!faffine.is_transform(t)) return;
    u64 n = path.copy(cgpath(o), faffine.get(t));
    object.release(cgpath(o));
    base.store64(o + 8, n);
}

// ---- reading --------------------------------------------------------------------------------

geometry.Rect zero_if_null(geometry.Rect r) {
    if (geometry.is_null(r)) return geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    return r;
}
public extern "C" void quasar_NSBezierPath_bounds(u64 out, u64 o, u64 cmd) {
    geometry.Rect r = zero_if_null(path.quasar_CGPathGetPathBoundingBox(cgpath(o)));
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}
public extern "C" void quasar_NSBezierPath_controlPointBounds(u64 out, u64 o, u64 cmd) {
    geometry.Rect r = zero_if_null(path.quasar_CGPathGetBoundingBox(cgpath(o)));
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}
public extern "C" geometry.Point quasar_NSBezierPath_currentPoint(u64 o, u64 cmd) {
    need_current(o, "currentPoint");
    return cur(o);
}
public extern "C" u8 quasar_NSBezierPath_isEmpty(u64 o, u64 cmd) { return path.is_empty(cgpath(o)) ? 1 : 0; }
public extern "C" i64 quasar_NSBezierPath_elementCount(u64 o, u64 cmd) { return i64(path.count(cgpath(o))); }
// NSBezierPathElement for path.nc's kinds.
u64 element_kind(u64 k) {
    if (k == path.MOVE) return 0;
    if (k == path.LINE) return 1;
    if (k == path.CURVE) return 2;
    if (k == path.CLOSE) return 3;
    return 4;
}
u64 points_of(u64 k) {
    if (k == path.CURVE) return 3;
    if (k == path.QUAD) return 2;
    if (k == path.CLOSE) return 0;
    return 1;
}
public extern "C" u64 quasar_NSBezierPath_elementAtIndexPoints(u64 o, u64 cmd, i64 i, u64 pts) {
    u64 p = cgpath(o);
    if (i < 0 || u64(i) >= path.count(p)) {
        fbase.raise(fbase.RANGE, "-[NSBezierPath elementAtIndex:associatedPoints:]: index out of range");
        return 0;
    }
    u64 k = path.kind(p, u64(i));
    if (pts != 0) {
        for (u64 j = 0; j < points_of(k); j++) {
            geometry.Point q = path.point(p, u64(i), j);
            base.store64(pts + j * 16, bitcast::<u64>(q.x));
            base.store64(pts + j * 16 + 8, bitcast::<u64>(q.y));
        }
    }
    return element_kind(k);
}
public extern "C" u64 quasar_NSBezierPath_elementAtIndex(u64 o, u64 cmd, i64 i) {
    return quasar_NSBezierPath_elementAtIndexPoints(o, cmd, i, 0);
}
public extern "C" u8 quasar_NSBezierPath_containsPoint(u64 o, u64 cmd, geometry.Point q) {
    return path.quasar_CGPathContainsPoint(cgpath(o), 0, q, base.load64(o + 56)) != 0 ? 1 : 0;
}
// A copy of the path (+0, autoreleased as a CF object).
public extern "C" u64 quasar_NSBezierPath_CGPath(u64 o, u64 cmd) { return fbase.ar(path.quasar_CGPathCreateCopy(cgpath(o))); }

// ---- attributes -------------------------------------------------------------------------------

public extern "C" f64 quasar_NSBezierPath_lineWidth(u64 o, u64 cmd) { return getf(o, 16); }
public extern "C" void quasar_NSBezierPath_setLineWidth(u64 o, u64 cmd, f64 w) { setf(o, 16, w); }
public extern "C" u64 quasar_NSBezierPath_lineCap(u64 o, u64 cmd) { return base.load64(o + 24); }
public extern "C" void quasar_NSBezierPath_setLineCap(u64 o, u64 cmd, u64 v) { base.store64(o + 24, v > 2 ? 0 : v); }
public extern "C" u64 quasar_NSBezierPath_lineJoin(u64 o, u64 cmd) { return base.load64(o + 32); }
public extern "C" void quasar_NSBezierPath_setLineJoin(u64 o, u64 cmd, u64 v) { base.store64(o + 32, v > 2 ? 0 : v); }
public extern "C" f64 quasar_NSBezierPath_miterLimit(u64 o, u64 cmd) { return getf(o, 40); }
public extern "C" void quasar_NSBezierPath_setMiterLimit(u64 o, u64 cmd, f64 v) { setf(o, 40, v); }
public extern "C" f64 quasar_NSBezierPath_flatness(u64 o, u64 cmd) { return getf(o, 48); }
public extern "C" void quasar_NSBezierPath_setFlatness(u64 o, u64 cmd, f64 v) { setf(o, 48, v); }
public extern "C" u64 quasar_NSBezierPath_windingRule(u64 o, u64 cmd) { return base.load64(o + 56); }
public extern "C" void quasar_NSBezierPath_setWindingRule(u64 o, u64 cmd, u64 v) { base.store64(o + 56, v == 1 ? 1 : 0); }
public extern "C" void quasar_NSBezierPath_setLineDash(u64 o, u64 cmd, u64 pattern, i64 n, f64 phase) {
    if (base.load64(o + 72) != 0) base.mem_free(base.load64(o + 72));
    base.store64(o + 72, 0);
    base.store64(o + 64, 0);
    if (pattern != 0 && n > 0) {
        u64 d = base.mem_alloc(usize(n * 8));
        base.copy(d, pattern, usize(n) * 8);
        base.store64(o + 72, d);
        base.store64(o + 64, u64(n));
    }
    setf(o, 80, phase);
}
// getLineDash:count:phase: copies the pattern when pattern is not NULL
// (the caller's array must be large enough), as AppKit does.
public extern "C" void quasar_NSBezierPath_getLineDash(u64 o, u64 cmd, u64 pattern, u64 count, u64 phase) {
    u64 n = base.load64(o + 64);
    if (pattern != 0 && n != 0) base.copy(pattern, base.load64(o + 72), usize(n * 8));
    if (count != 0) base.store64(count, n);
    if (phase != 0) base.store64(phase, base.load64(o + 80));
}
public extern "C" f64 quasar_NSBezierPath_defaultLineWidth(u64 c, u64 cmd) { unsafe { return DEFAULT_WIDTH; } }
public extern "C" void quasar_NSBezierPath_setDefaultLineWidth(u64 c, u64 cmd, f64 w) { unsafe { DEFAULT_WIDTH = w; } }

// ---- drawing ----------------------------------------------------------------------------------

u64 context(str what) {
    u64 cg = textkit.current_cg();
    if (cg == 0) log.warn("{}: there is no current graphics context; nothing drawn", what);
    return cg;
}
void line_state(u64 o, u64 cg) {
    bitmap.quasar_CGContextSetLineWidth(cg, getf(o, 16));
    bitmap.quasar_CGContextSetLineCap(cg, i32(base.load64(o + 24)));
    bitmap.quasar_CGContextSetLineJoin(cg, i32(base.load64(o + 32)));
    bitmap.quasar_CGContextSetMiterLimit(cg, getf(o, 40));
    bitmap.quasar_CGContextSetLineDash(cg, getf(o, 80), base.load64(o + 72), base.load64(o + 64));
}
public extern "C" void quasar_NSBezierPath_stroke(u64 o, u64 cmd) {
    u64 cg = context("-[NSBezierPath stroke]");
    if (cg == 0) return;
    bitmap.quasar_CGContextSaveGState(cg);
    line_state(o, cg);
    bitmap.quasar_CGContextBeginPath(cg);
    bitmap.quasar_CGContextAddPath(cg, cgpath(o));
    bitmap.quasar_CGContextStrokePath(cg);
    bitmap.quasar_CGContextRestoreGState(cg);
}
public extern "C" void quasar_NSBezierPath_fill(u64 o, u64 cmd) {
    u64 cg = context("-[NSBezierPath fill]");
    if (cg == 0) return;
    bitmap.quasar_CGContextBeginPath(cg);
    bitmap.quasar_CGContextAddPath(cg, cgpath(o));
    if (base.load64(o + 56) == 1) bitmap.quasar_CGContextEOFillPath(cg);
    else bitmap.quasar_CGContextFillPath(cg);
}
public extern "C" void quasar_NSBezierPath_addClip(u64 o, u64 cmd) {
    u64 cg = context("-[NSBezierPath addClip]");
    if (cg == 0) return;
    bitmap.quasar_CGContextBeginPath(cg);
    bitmap.quasar_CGContextAddPath(cg, cgpath(o));
    if (base.load64(o + 56) == 1) bitmap.quasar_CGContextEOClip(cg);
    else bitmap.quasar_CGContextClip(cg);
}
public extern "C" void quasar_NSBezierPath_fillRect(u64 c, u64 cmd, geometry.Rect r) {
    u64 cg = context("+[NSBezierPath fillRect:]");
    if (cg != 0) bitmap.quasar_CGContextFillRect(cg, r);
}
public extern "C" void quasar_NSBezierPath_strokeRect(u64 c, u64 cmd, geometry.Rect r) {
    u64 cg = context("+[NSBezierPath strokeRect:]");
    if (cg == 0) return;
    bitmap.quasar_CGContextSaveGState(cg);
    unsafe { bitmap.quasar_CGContextSetLineWidth(cg, DEFAULT_WIDTH); }
    bitmap.quasar_CGContextStrokeRect(cg, r);
    bitmap.quasar_CGContextRestoreGState(cg);
}
public extern "C" void quasar_NSBezierPath_clipRect(u64 c, u64 cmd, geometry.Rect r) {
    u64 cg = context("+[NSBezierPath clipRect:]");
    if (cg != 0) bitmap.quasar_CGContextClipToRect(cg, r);
}
public extern "C" void quasar_NSBezierPath_strokeLine(u64 c, u64 cmd, geometry.Point a, geometry.Point b) {
    u64 cg = context("+[NSBezierPath strokeLineFromPoint:toPoint:]");
    if (cg == 0) return;
    bitmap.quasar_CGContextSaveGState(cg);
    unsafe { bitmap.quasar_CGContextSetLineWidth(cg, DEFAULT_WIDTH); }
    bitmap.quasar_CGContextBeginPath(cg);
    bitmap.quasar_CGContextMoveToPoint(cg, a.x, a.y);
    bitmap.quasar_CGContextAddLineToPoint(cg, b.x, b.y);
    bitmap.quasar_CGContextStrokePath(cg);
    bitmap.quasar_CGContextRestoreGState(cg);
}
// -[NSAffineTransform transformBezierPath:] (AppKit's addition).
public extern "C" u64 quasar_NSAffineTransform_transformBezierPath(u64 t, u64 cmd, u64 o) {
    if (!is_path(o)) return 0;
    u64 n = quasar_NSBezierPath_copy(o, cmd, 0);
    quasar_NSBezierPath_transform(n, cmd, t);
    return fbase.ar(n);
}

// faffine's drawing hook: -set replaces the CTM, -concat multiplies it.
public extern "C" u64 quasar_bezier_affine_draw(u64 t, u64 set) {
    u64 cg = context(set != 0 ? "-[NSAffineTransform set]" : "-[NSAffineTransform concat]");
    if (cg == 0) return 0;
    if (set != 0) {
        if (geometry.invert(bitmap.quasar_CGContextGetCTM(cg)) is some(inv)) bitmap.quasar_CGContextConcatCTM(cg, inv);
    }
    bitmap.quasar_CGContextConcatCTM(cg, faffine.get(t));
    return 0;
}

// ---- NSRectFill and the others ------------------------------------------------------------------

void fill_op(geometry.Rect r, u64 op, str what) {
    u64 cg = context(what);
    if (cg == 0) return;
    bitmap.quasar_CGContextSaveGState(cg);
    bitmap.quasar_CGContextSetBlendMode(cg, textkit.blend_mode(op));
    bitmap.quasar_CGContextFillRect(cg, r);
    bitmap.quasar_CGContextRestoreGState(cg);
}
public extern "C" void quasar_NSRectFill(geometry.Rect r) { fill_op(r, 1, "NSRectFill"); }
public extern "C" void quasar_NSRectFillUsingOperation(geometry.Rect r, u64 op) { fill_op(r, op, "NSRectFillUsingOperation"); }
public extern "C" void quasar_NSRectFillList(u64 rects, i64 n) {
    for (i64 i = 0; i < n; i++) {
        geometry.Rect r = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
        unsafe { base.copy(u64(addr(&mut r)), rects + u64(i) * 32, 32); }
        fill_op(r, 1, "NSRectFillList");
    }
}
// A frame inside the rectangle, w wide.
public extern "C" void quasar_NSFrameRectWithWidth(geometry.Rect r0, f64 w) {
    geometry.Rect r = geometry.standardize(r0);
    f64 x = r.origin.x;
    f64 y = r.origin.y;
    f64 rw = r.size.width;
    f64 rh = r.size.height;
    if (rw <= 0.0 || rh <= 0.0) return;
    if (2.0 * w >= rw || 2.0 * w >= rh) {
        fill_op(r, 1, "NSFrameRectWithWidth");
        return;
    }
    fill_op(geometry.Rect{geometry.Point{x, y}, geometry.Size{rw, w}}, 1, "NSFrameRectWithWidth");
    fill_op(geometry.Rect{geometry.Point{x, y + rh - w}, geometry.Size{rw, w}}, 1, "NSFrameRectWithWidth");
    fill_op(geometry.Rect{geometry.Point{x, y + w}, geometry.Size{w, rh - 2.0 * w}}, 1, "NSFrameRectWithWidth");
    fill_op(geometry.Rect{geometry.Point{x + rw - w, y + w}, geometry.Size{w, rh - 2.0 * w}}, 1, "NSFrameRectWithWidth");
}
public extern "C" void quasar_NSFrameRect(geometry.Rect r) { quasar_NSFrameRectWithWidth(r, 1.0); }
public extern "C" void quasar_NSRectClip(geometry.Rect r) {
    u64 cg = context("NSRectClip");
    if (cg != 0) bitmap.quasar_CGContextClipToRect(cg, r);
}
// White, with the copy operation.
public extern "C" void quasar_NSEraseRect(geometry.Rect r) {
    u64 cg = context("NSEraseRect");
    if (cg == 0) return;
    bitmap.quasar_CGContextSaveGState(cg);
    bitmap.quasar_CGContextSetGrayFillColor(cg, 1.0, 1.0);
    bitmap.quasar_CGContextSetBlendMode(cg, 17);
    bitmap.quasar_CGContextFillRect(cg, r);
    bitmap.quasar_CGContextRestoreGState(cg);
}

// ---- installing ----------------------------------------------------------------------------

public void install() {
    u64 c = fbase.define("NSBezierPath", nsobject.class_object(), 0, SIZE);
    unsafe { CLS = c; }
    faffine.set_draw_hook(base.fn_addr(quasar_bezier_affine_draw));
    fbase.cm(c, "bezierPath", "@16@0:8", base.fn_addr(quasar_NSBezierPath_bezierPath));
    fbase.cm(c, "bezierPathWithRect:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBezierPath_withRect));
    fbase.cm(c, "bezierPathWithOvalInRect:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBezierPath_withOval));
    fbase.cm(c, "bezierPathWithRoundedRect:xRadius:yRadius:", "@64@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16d48d56", base.fn_addr(quasar_NSBezierPath_withRounded));
    fbase.cm(c, "bezierPathWithCGPath:", "@24@0:8^{CGPath=}16", base.fn_addr(quasar_NSBezierPath_withCGPath));
    fbase.cm(c, "fillRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBezierPath_fillRect));
    fbase.cm(c, "strokeRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBezierPath_strokeRect));
    fbase.cm(c, "clipRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBezierPath_clipRect));
    fbase.cm(c, "strokeLineFromPoint:toPoint:", "v48@0:8{CGPoint=dd}16{CGPoint=dd}32", base.fn_addr(quasar_NSBezierPath_strokeLine));
    fbase.cm(c, "defaultLineWidth", "d16@0:8", base.fn_addr(quasar_NSBezierPath_defaultLineWidth));
    fbase.cm(c, "setDefaultLineWidth:", "v24@0:8d16", base.fn_addr(quasar_NSBezierPath_setDefaultLineWidth));
    fbase.im(c, "init", "@16@0:8", base.fn_addr(quasar_NSBezierPath_init));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSBezierPath_dealloc));
    fbase.im(c, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSBezierPath_copy));
    fbase.im(c, "moveToPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSBezierPath_moveTo));
    fbase.im(c, "lineToPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSBezierPath_lineTo));
    fbase.im(c, "curveToPoint:controlPoint1:controlPoint2:", "v64@0:8{CGPoint=dd}16{CGPoint=dd}32{CGPoint=dd}48", base.fn_addr(quasar_NSBezierPath_curveTo));
    fbase.im(c, "curveToPoint:controlPoint:", "v48@0:8{CGPoint=dd}16{CGPoint=dd}32", base.fn_addr(quasar_NSBezierPath_quadTo));
    fbase.im(c, "closePath", "v16@0:8", base.fn_addr(quasar_NSBezierPath_close));
    fbase.im(c, "relativeMoveToPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSBezierPath_relMoveTo));
    fbase.im(c, "relativeLineToPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSBezierPath_relLineTo));
    fbase.im(c, "relativeCurveToPoint:controlPoint1:controlPoint2:", "v64@0:8{CGPoint=dd}16{CGPoint=dd}32{CGPoint=dd}48", base.fn_addr(quasar_NSBezierPath_relCurveTo));
    fbase.im(c, "appendBezierPath:", "v24@0:8@16", base.fn_addr(quasar_NSBezierPath_appendPath));
    fbase.im(c, "appendBezierPathWithRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBezierPath_appendRect));
    fbase.im(c, "appendBezierPathWithOvalInRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBezierPath_appendOval));
    fbase.im(c, "appendBezierPathWithRoundedRect:xRadius:yRadius:", "v64@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16d48d56", base.fn_addr(quasar_NSBezierPath_appendRounded));
    fbase.im(c, "appendBezierPathWithArcWithCenter:radius:startAngle:endAngle:clockwise:", "v60@0:8{CGPoint=dd}16d32d40d48c56", base.fn_addr(quasar_NSBezierPath_appendArcClockwise));
    fbase.im(c, "appendBezierPathWithArcWithCenter:radius:startAngle:endAngle:", "v56@0:8{CGPoint=dd}16d32d40d48", base.fn_addr(quasar_NSBezierPath_appendArc));
    fbase.im(c, "appendBezierPathWithArcFromPoint:toPoint:radius:", "v56@0:8{CGPoint=dd}16{CGPoint=dd}32d48", base.fn_addr(quasar_NSBezierPath_appendArcFromPoint));
    fbase.im(c, "appendBezierPathWithPoints:count:", "v32@0:8^{CGPoint=dd}16q24", base.fn_addr(quasar_NSBezierPath_appendPoints));
    fbase.im(c, "removeAllPoints", "v16@0:8", base.fn_addr(quasar_NSBezierPath_removeAll));
    fbase.im(c, "transformUsingAffineTransform:", "v24@0:8@16", base.fn_addr(quasar_NSBezierPath_transform));
    fbase.im(c, "bounds", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSBezierPath_bounds));
    fbase.im(c, "controlPointBounds", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSBezierPath_controlPointBounds));
    fbase.im(c, "currentPoint", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSBezierPath_currentPoint));
    fbase.im(c, "isEmpty", "c16@0:8", base.fn_addr(quasar_NSBezierPath_isEmpty));
    fbase.im(c, "elementCount", "q16@0:8", base.fn_addr(quasar_NSBezierPath_elementCount));
    fbase.im(c, "elementAtIndex:associatedPoints:", "Q32@0:8q16^{CGPoint=dd}24", base.fn_addr(quasar_NSBezierPath_elementAtIndexPoints));
    fbase.im(c, "elementAtIndex:", "Q24@0:8q16", base.fn_addr(quasar_NSBezierPath_elementAtIndex));
    fbase.im(c, "containsPoint:", "c32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSBezierPath_containsPoint));
    fbase.im(c, "CGPath", "^{CGPath=}16@0:8", base.fn_addr(quasar_NSBezierPath_CGPath));
    fbase.im(c, "lineWidth", "d16@0:8", base.fn_addr(quasar_NSBezierPath_lineWidth));
    fbase.im(c, "setLineWidth:", "v24@0:8d16", base.fn_addr(quasar_NSBezierPath_setLineWidth));
    fbase.im(c, "lineCapStyle", "Q16@0:8", base.fn_addr(quasar_NSBezierPath_lineCap));
    fbase.im(c, "setLineCapStyle:", "v24@0:8Q16", base.fn_addr(quasar_NSBezierPath_setLineCap));
    fbase.im(c, "lineJoinStyle", "Q16@0:8", base.fn_addr(quasar_NSBezierPath_lineJoin));
    fbase.im(c, "setLineJoinStyle:", "v24@0:8Q16", base.fn_addr(quasar_NSBezierPath_setLineJoin));
    fbase.im(c, "miterLimit", "d16@0:8", base.fn_addr(quasar_NSBezierPath_miterLimit));
    fbase.im(c, "setMiterLimit:", "v24@0:8d16", base.fn_addr(quasar_NSBezierPath_setMiterLimit));
    fbase.im(c, "flatness", "d16@0:8", base.fn_addr(quasar_NSBezierPath_flatness));
    fbase.im(c, "setFlatness:", "v24@0:8d16", base.fn_addr(quasar_NSBezierPath_setFlatness));
    fbase.im(c, "windingRule", "Q16@0:8", base.fn_addr(quasar_NSBezierPath_windingRule));
    fbase.im(c, "setWindingRule:", "v24@0:8Q16", base.fn_addr(quasar_NSBezierPath_setWindingRule));
    fbase.im(c, "setLineDash:count:phase:", "v40@0:8^d16q24d32", base.fn_addr(quasar_NSBezierPath_setLineDash));
    fbase.im(c, "getLineDash:count:phase:", "v40@0:8^d16^q24^d32", base.fn_addr(quasar_NSBezierPath_getLineDash));
    fbase.im(c, "stroke", "v16@0:8", base.fn_addr(quasar_NSBezierPath_stroke));
    fbase.im(c, "fill", "v16@0:8", base.fn_addr(quasar_NSBezierPath_fill));
    fbase.im(c, "addClip", "v16@0:8", base.fn_addr(quasar_NSBezierPath_addClip));
    fbase.im(faffine.cls(), "transformBezierPath:", "@24@0:8@16", base.fn_addr(quasar_NSAffineTransform_transformBezierPath));
}

// ---- exports ----------------------------------------------------------------------------

public constexpr u32 COUNT = 9;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSBezierPath";
        case 1: return "_OBJC_METACLASS_$_NSBezierPath";
        case 2: return "_NSRectFill";
        case 3: return "_NSRectFillUsingOperation";
        case 4: return "_NSRectFillList";
        case 5: return "_NSFrameRect";
        case 6: return "_NSFrameRectWithWidth";
        case 7: return "_NSRectClip";
        case 8: return "_NSEraseRect";
        default: return "";
    }
}
public u64 address(u32 i) {
    switch (i) {
        case 0: return cls();
        case 1: return cls() == 0 ? 0 : classes.isa(cls());
        case 2: return base.fn_addr(quasar_NSRectFill);
        case 3: return base.fn_addr(quasar_NSRectFillUsingOperation);
        case 4: return base.fn_addr(quasar_NSRectFillList);
        case 5: return base.fn_addr(quasar_NSFrameRect);
        case 6: return base.fn_addr(quasar_NSFrameRectWithWidth);
        case 7: return base.fn_addr(quasar_NSRectClip);
        case 8: return base.fn_addr(quasar_NSEraseRect);
        default: return 0;
    }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) {
            u64 a = address(i);
            if (a == 0) return none;
            return some(a);
        }
    }
    return none;
}
public bool is_data(str n) { return base.same(n, "_OBJC_CLASS_$_NSBezierPath") || base.same(n, "_OBJC_METACLASS_$_NSBezierPath"); }
