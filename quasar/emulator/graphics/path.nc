// emulator.graphics.path: CGPath and CGMutablePath (docs/FRAMEWORKS.md §6,
// docs/APPKIT.md A2).
//
// A path is a list of elements, as CGPathApply reports them: move to a
// point, a line, a quadratic curve (control point, end), a cubic curve
// (two control points, end), and close. Shapes are stored as those
// elements: a rectangle as a move, three lines and a close; an ellipse as
// a move, four cubic curves and a close, counterclockwise from its
// right-hand end (y up); arcs as cubic curves of at most a quarter turn
// each. Every point added with a transform is stored transformed.
//
// A line or curve with no current point is refused with a warning, as
// CoreGraphics does ("no current point"). Arcs: CGPathAddArc's sweep is
// reduced to at most one full turn; a sweep that is a whole number of
// turns in the wrong direction is empty.
//
// The bitmap context keeps its current path as one of these, in the
// context's base space (the CTM applied when the points were added).
@mode(controlled) module emulator.graphics.path;
import emulator.core.log;
import emulator.graphics.cairo;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;

extern "C" {
    f64 sin(f64 x);
    f64 cos(f64 x);
    f64 tan(f64 x);
    f64 atan2(f64 y, f64 x);
    f64 fmod(f64 x, f64 y);
    f64 ceil(f64 x);
    f64 sqrt(f64 x);
    f64 fabs(f64 x);
}

public constexpr u64 TYPE = 42;

public constexpr u64 MOVE = 0;
public constexpr u64 LINE = 1;
public constexpr u64 QUAD = 2;
public constexpr u64 CURVE = 3;
public constexpr u64 CLOSE = 4;

// +16 elements, +24 count, +32 capacity, +40 current point (x, y), +56
// whether there is one, +64 the start of the current subpath (x, y).
constexpr usize PATH_SIZE = 80;
constexpr u64 ELEMS = 16;
constexpr u64 COUNT_AT = 24;
constexpr u64 CAP = 32;
constexpr u64 CUR = 40;
constexpr u64 HAS_CUR = 56;
constexpr u64 START = 64;
// An element: kind, then three points (six doubles).
constexpr u64 ELEM = 56;

constexpr f64 PI = 3.141592653589793;
constexpr f64 TWO_PI = 6.283185307179586;
constexpr f64 KAPPA = 0.5522847498307936;   // 4/3 (sqrt 2 - 1): a quarter circle as a cubic

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }

public bool is_path(u64 p) { return base.type_of(p) == TYPE; }

public u64 make() {
    return base.create(TYPE, PATH_SIZE, base.MUTABLE);
}

public u64 count(u64 p) { return base.load64(p + COUNT_AT); }
public u64 kind(u64 p, u64 i) { return base.load64(base.load64(p + ELEMS) + i * ELEM); }
public geometry.Point point(u64 p, u64 i, u64 k) {
    u64 e = base.load64(p + ELEMS) + i * ELEM + 8 + k * 16;
    return geometry.Point{getf(e, 0), getf(e, 8)};
}
public bool has_current(u64 p) { return base.load64(p + HAS_CUR) != 0; }
public geometry.Point current(u64 p) { return geometry.Point{getf(p, CUR), getf(p, CUR + 8)}; }

// Appends an element of kind k with points a, b, c (already transformed).
void push(u64 p, u64 k, geometry.Point a, geometry.Point b, geometry.Point c) {
    u64 n = count(p);
    if (n == base.load64(p + CAP)) {
        u64 cap = n == 0 ? 8 : n * 2;
        base.store64(p + ELEMS, base.mem_grow(base.load64(p + ELEMS), usize(cap * ELEM)));
        base.store64(p + CAP, cap);
    }
    u64 e = base.load64(p + ELEMS) + n * ELEM;
    base.store64(e, k);
    setf(e, 8, a.x);
    setf(e, 16, a.y);
    setf(e, 24, b.x);
    setf(e, 32, b.y);
    setf(e, 40, c.x);
    setf(e, 48, c.y);
    base.store64(p + COUNT_AT, n + 1);
}

void set_current(u64 p, geometry.Point q) {
    setf(p, CUR, q.x);
    setf(p, CUR + 8, q.y);
    base.store64(p + HAS_CUR, 1);
}

geometry.Point zero() { return geometry.Point{0.0, 0.0}; }

// ---- building (points in the caller's space, t applied) ------------------------------------

public void move_to(u64 p, geometry.Affine t, f64 x, f64 y) {
    geometry.Point q = geometry.apply(geometry.Point{x, y}, t);
    // A move right after a move replaces it, as in CoreGraphics.
    u64 n = count(p);
    if (n > 0 && kind(p, n - 1) == MOVE) base.store64(p + COUNT_AT, n - 1);
    push(p, MOVE, q, zero(), zero());
    set_current(p, q);
    setf(p, START, q.x);
    setf(p, START + 8, q.y);
}

bool need_current(u64 p, str what) {
    if (has_current(p)) return true;
    log.warn("{}: no current point.", what);
    return false;
}

public void line_to(u64 p, geometry.Affine t, f64 x, f64 y, str what) {
    if (!need_current(p, what)) return;
    geometry.Point q = geometry.apply(geometry.Point{x, y}, t);
    push(p, LINE, q, zero(), zero());
    set_current(p, q);
}

public void quad_to(u64 p, geometry.Affine t, f64 cx, f64 cy, f64 x, f64 y, str what) {
    if (!need_current(p, what)) return;
    geometry.Point q = geometry.apply(geometry.Point{x, y}, t);
    push(p, QUAD, geometry.apply(geometry.Point{cx, cy}, t), q, zero());
    set_current(p, q);
}

public void curve_to(u64 p, geometry.Affine t, f64 c1x, f64 c1y, f64 c2x, f64 c2y, f64 x, f64 y, str what) {
    if (!need_current(p, what)) return;
    geometry.Point q = geometry.apply(geometry.Point{x, y}, t);
    push(p, CURVE, geometry.apply(geometry.Point{c1x, c1y}, t), geometry.apply(geometry.Point{c2x, c2y}, t), q);
    set_current(p, q);
}

public void close(u64 p) {
    if (!has_current(p)) return;
    u64 n = count(p);
    if (n > 0 && kind(p, n - 1) == CLOSE) return;
    push(p, CLOSE, zero(), zero(), zero());
    set_current(p, geometry.Point{getf(p, START), getf(p, START + 8)});
}

public void add_rect(u64 p, geometry.Affine t, geometry.Rect r0) {
    if (geometry.is_null(r0)) return;
    geometry.Rect r = geometry.standardize(r0);
    f64 x0 = r.origin.x;
    f64 y0 = r.origin.y;
    f64 x1 = x0 + r.size.width;
    f64 y1 = y0 + r.size.height;
    move_to(p, t, x0, y0);
    line_to(p, t, x1, y0, "");
    line_to(p, t, x1, y1, "");
    line_to(p, t, x0, y1, "");
    close(p);
}

public void add_ellipse(u64 p, geometry.Affine t, geometry.Rect r0) {
    if (geometry.is_null(r0)) return;
    geometry.Rect r = geometry.standardize(r0);
    f64 rx = r.size.width / 2.0;
    f64 ry = r.size.height / 2.0;
    f64 cx = r.origin.x + rx;
    f64 cy = r.origin.y + ry;
    f64 kx = rx * KAPPA;
    f64 ky = ry * KAPPA;
    move_to(p, t, cx + rx, cy);
    curve_to(p, t, cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry, "");
    curve_to(p, t, cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy, "");
    curve_to(p, t, cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry, "");
    curve_to(p, t, cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy, "");
    close(p);
}

// An arc of radius r about (cx, cy) from angle a0 through sweep d (radians,
// positive counterclockwise with y up), as cubic curves of at most a
// quarter turn; a line (or move, with no current point) to its start.
public void add_sweep(u64 p, geometry.Affine t, f64 cx, f64 cy, f64 r, f64 a0, f64 d) {
    f64 sx = 0.0;
    f64 sy = 0.0;
    unsafe {
        sx = cx + r * cos(a0);
        sy = cy + r * sin(a0);
    }
    if (!has_current(p)) {
        move_to(p, t, sx, sy);
    } else {
        // No line when the arc starts at the current point (as after the
        // tangent line of CGPathAddArcToPoint).
        geometry.Point q = geometry.apply(geometry.Point{sx, sy}, t);
        geometry.Point c0 = current(p);
        f64 dx = 0.0;
        f64 dy = 0.0;
        unsafe {
            dx = fabs(q.x - c0.x);
            dy = fabs(q.y - c0.y);
        }
        if (dx > 1e-9 || dy > 1e-9) line_to(p, t, sx, sy, "");
    }
    f64 ad = 0.0;
    f64 segs = 0.0;
    unsafe {
        ad = fabs(d);
        segs = ceil(ad / (PI / 2.0) - 1e-9);
    }
    if (ad == 0.0 || segs < 1.0) return;
    if (segs > 4096.0) segs = 4096.0;
    u64 n = u64(segs);
    f64 step = d / f64(n);
    f64 k = 0.0;
    unsafe { k = 4.0 / 3.0 * tan(step / 4.0); }
    f64 a = a0;
    for (u64 i = 0; i < n; i++) {
        f64 b = i + 1 == n ? a0 + d : a + step;
        f64 ca = 0.0;
        f64 sa = 0.0;
        f64 cb = 0.0;
        f64 sb = 0.0;
        unsafe {
            ca = cos(a);
            sa = sin(a);
            cb = cos(b);
            sb = sin(b);
        }
        curve_to(p, t, cx + r * (ca - k * sa), cy + r * (sa + k * ca), cx + r * (cb + k * sb), cy + r * (sb - k * cb),
                 cx + r * cb, cy + r * sb, "");
        a = b;
    }
}

// CGPathAddArc's sweep: from start to end, counterclockwise unless
// clockwise is set, at most one turn.
public f64 arc_sweep(f64 start, f64 end, bool clockwise) {
    f64 d = end - start;
    unsafe {
        if (!clockwise) {
            if (d < 0.0) {
                f64 m = fmod(-d, TWO_PI);
                d = m == 0.0 ? 0.0 : TWO_PI - m;
            }
            if (d > TWO_PI) d = TWO_PI;
        } else {
            if (d > 0.0) {
                f64 m = fmod(d, TWO_PI);
                d = m == 0.0 ? 0.0 : -(TWO_PI - m);
            }
            if (d < -TWO_PI) d = -TWO_PI;
        }
    }
    return d;
}

// The tangent arc of CGPathAddArcToPoint, computed in the caller's space
// (the current point taken back through t).
public void add_arc_to_point(u64 p, geometry.Affine t, f64 x1, f64 y1, f64 x2, f64 y2, f64 r, str what) {
    if (!need_current(p, what)) return;
    geometry.Point c0 = current(p);
    geometry.Point u0 = c0;
    if (geometry.invert(t) is some(inv)) { u0 = geometry.apply(c0, inv); } else { return; }
    f64 ax = u0.x - x1;
    f64 ay = u0.y - y1;
    f64 bx = x2 - x1;
    f64 by = y2 - y1;
    f64 la = 0.0;
    f64 lb = 0.0;
    unsafe {
        la = sqrt(ax * ax + ay * ay);
        lb = sqrt(bx * bx + by * by);
    }
    f64 cross = ax * by - ay * bx;
    if (r <= 0.0 || la == 0.0 || lb == 0.0 || cross == 0.0) {
        line_to(p, t, x1, y1, what);
        return;
    }
    ax = ax / la;
    ay = ay / la;
    bx = bx / lb;
    by = by / lb;
    f64 cosang = ax * bx + ay * by;
    if (cosang > 1.0) cosang = 1.0;
    if (cosang < -1.0) cosang = -1.0;
    // Half the angle between the two lines at (x1, y1).
    f64 half = 0.0;
    f64 dist = 0.0;
    f64 cdist = 0.0;
    unsafe {
        half = atan2(sqrt(1.0 - cosang * cosang), cosang) / 2.0;
        dist = r / tan(half);
        cdist = r / sin(half);
    }
    f64 t1x = x1 + ax * dist;
    f64 t1y = y1 + ay * dist;
    f64 t2x = x1 + bx * dist;
    f64 t2y = y1 + by * dist;
    f64 mx = ax + bx;
    f64 my = ay + by;
    f64 lm = 0.0;
    unsafe { lm = sqrt(mx * mx + my * my); }
    f64 cx = x1 + mx / lm * cdist;
    f64 cy = y1 + my / lm * cdist;
    f64 a0 = 0.0;
    f64 a1 = 0.0;
    unsafe {
        a0 = atan2(t1y - cy, t1x - cx);
        a1 = atan2(t2y - cy, t2x - cx);
    }
    f64 d = a1 - a0;
    while (d > PI) d = d - TWO_PI;
    while (d < -PI) d = d + TWO_PI;
    line_to(p, t, t1x, t1y, what);
    add_sweep(p, t, cx, cy, r, a0, d);
}

// A rounded rectangle; corners of cw x ch (ellipse quarters). false when
// the corners do not fit (CoreGraphics stops the program; Quasar warns).
public bool add_rounded_rect(u64 p, geometry.Affine t, geometry.Rect r0, f64 cw, f64 ch) {
    if (geometry.is_null(r0)) return true;
    geometry.Rect r = geometry.standardize(r0);
    if (cw < 0.0 || ch < 0.0 || 2.0 * cw > r.size.width || 2.0 * ch > r.size.height) return false;
    if (cw == 0.0 || ch == 0.0) {
        add_rect(p, t, r);
        return true;
    }
    f64 x0 = r.origin.x;
    f64 y0 = r.origin.y;
    f64 x1 = x0 + r.size.width;
    f64 y1 = y0 + r.size.height;
    f64 kx = cw * KAPPA;
    f64 ky = ch * KAPPA;
    move_to(p, t, x0 + cw, y0);
    line_to(p, t, x1 - cw, y0, "");
    curve_to(p, t, x1 - cw + kx, y0, x1, y0 + ch - ky, x1, y0 + ch, "");
    line_to(p, t, x1, y1 - ch, "");
    curve_to(p, t, x1, y1 - ch + ky, x1 - cw + kx, y1, x1 - cw, y1, "");
    line_to(p, t, x0 + cw, y1, "");
    curve_to(p, t, x0 + cw - kx, y1, x0, y1 - ch + ky, x0, y1 - ch, "");
    line_to(p, t, x0, y0 + ch, "");
    curve_to(p, t, x0, y0 + ch - ky, x0 + cw - kx, y0, x0 + cw, y0, "");
    close(p);
    return true;
}

// Appends other's elements, through t.
public void add_path(u64 p, geometry.Affine t, u64 other) {
    u64 n = count(other);
    for (u64 i = 0; i < n; i++) {
        u64 k = kind(other, i);
        geometry.Point a = point(other, i, 0);
        geometry.Point b = point(other, i, 1);
        geometry.Point c = point(other, i, 2);
        if (k == MOVE) {
            move_to(p, t, a.x, a.y);
        } else if (k == LINE) {
            line_to(p, t, a.x, a.y, "");
        } else if (k == QUAD) {
            quad_to(p, t, a.x, a.y, b.x, b.y, "");
        } else if (k == CURVE) {
            curve_to(p, t, a.x, a.y, b.x, b.y, c.x, c.y, "");
        } else {
            close(p);
        }
    }
}

public u64 copy(u64 p, geometry.Affine t) {
    u64 q = make();
    add_path(q, t, p);
    // A path's current point survives a copy even after a close.
    if (has_current(p)) {
        set_current(q, geometry.apply(current(p), t));
    }
    return q;
}

public void clear(u64 p) {
    base.store64(p + COUNT_AT, 0);
    base.store64(p + HAS_CUR, 0);
}

// ---- reading -----------------------------------------------------------------------------------

public bool is_empty(u64 p) { return count(p) == 0; }

geometry.Rect grow(geometry.Rect r, geometry.Point q) {
    return geometry.union_rect(r, geometry.Rect{q, geometry.Size{0.0, 0.0}});
}

// Every point, control points included (CGPathGetBoundingBox).
public geometry.Rect bounds_with_controls(u64 p) {
    geometry.Rect r = geometry.null_rect();
    u64 n = count(p);
    for (u64 i = 0; i < n; i++) {
        u64 k = kind(p, i);
        u64 m = k == MOVE || k == LINE ? 1 : (k == QUAD ? 2 : (k == CURVE ? 3 : 0));
        for (u64 j = 0; j < m; j++) r = include(r, point(p, i, j));
    }
    return r;
}

geometry.Rect include(geometry.Rect r, geometry.Point q) {
    if (geometry.is_null(r)) return geometry.Rect{q, geometry.Size{0.0, 0.0}};
    f64 x0 = r.origin.x;
    f64 y0 = r.origin.y;
    f64 x1 = x0 + r.size.width;
    f64 y1 = y0 + r.size.height;
    if (q.x < x0) x0 = q.x;
    if (q.y < y0) y0 = q.y;
    if (q.x > x1) x1 = q.x;
    if (q.y > y1) y1 = q.y;
    return geometry.Rect{geometry.Point{x0, y0}, geometry.Size{x1 - x0, y1 - y0}};
}

f64 cubic_at(f64 a, f64 b, f64 c, f64 d, f64 t) {
    f64 u = 1.0 - t;
    return u * u * u * a + 3.0 * u * u * t * b + 3.0 * u * t * t * c + t * t * t * d;
}

// The values of t in (0, 1) where one coordinate of a cubic is extreme.
geometry.Rect cubic_extrema(geometry.Rect r0, geometry.Point p0, geometry.Point p1, geometry.Point p2, geometry.Point p3) {
    geometry.Rect r = r0;
    for (u32 axis = 0; axis < 2; axis++) {
        f64 a = axis == 0 ? p0.x : p0.y;
        f64 b = axis == 0 ? p1.x : p1.y;
        f64 c = axis == 0 ? p2.x : p2.y;
        f64 d = axis == 0 ? p3.x : p3.y;
        // derivative / 3 = A t^2 + B t + C
        f64 qa = d - 3.0 * c + 3.0 * b - a;
        f64 qb = 2.0 * (c - 2.0 * b + a);
        f64 qc = b - a;
        f64[2] roots = {-1.0, -1.0};
        if (qa == 0.0) {
            if (qb != 0.0) roots[0] = -qc / qb;
        } else {
            f64 disc = qb * qb - 4.0 * qa * qc;
            if (disc >= 0.0) {
                f64 s = 0.0;
                unsafe { s = sqrt(disc); }
                roots[0] = (-qb + s) / (2.0 * qa);
                roots[1] = (-qb - s) / (2.0 * qa);
            }
        }
        for (usize i = 0; i < 2; i++) {
            f64 t = roots[i];
            if (t > 0.0 && t < 1.0) {
                r = include(r, geometry.Point{cubic_at(p0.x, p1.x, p2.x, p3.x, t), cubic_at(p0.y, p1.y, p2.y, p3.y, t)});
            }
        }
    }
    return r;
}

// A quadratic curve's control points as a cubic's.
public geometry.Point lift(geometry.Point from, geometry.Point ctl) {
    return geometry.Point{from.x + 2.0 / 3.0 * (ctl.x - from.x), from.y + 2.0 / 3.0 * (ctl.y - from.y)};
}

// The area the path covers, curves exactly (CGPathGetPathBoundingBox).
public geometry.Rect tight_bounds(u64 p) {
    geometry.Rect r = geometry.null_rect();
    u64 n = count(p);
    geometry.Point cur = zero();
    for (u64 i = 0; i < n; i++) {
        u64 k = kind(p, i);
        if (k == MOVE || k == LINE) {
            cur = point(p, i, 0);
            r = include(r, cur);
        } else if (k == QUAD) {
            geometry.Point c = point(p, i, 0);
            geometry.Point e = point(p, i, 1);
            r = include(r, e);
            r = cubic_extrema(r, cur, lift(cur, c), lift(e, c), e);
            cur = e;
        } else if (k == CURVE) {
            geometry.Point e = point(p, i, 2);
            r = include(r, e);
            r = cubic_extrema(r, cur, point(p, i, 0), point(p, i, 1), e);
            cur = e;
        }
    }
    return r;
}

// Whether q is inside p (every subpath closed) by the winding or even-odd
// rule; curves are followed as 64 line segments each.
public bool contains(u64 p, geometry.Affine t, geometry.Point q, bool even_odd) {
    i64 winding = 0;
    u64 crossings = 0;
    u64 n = count(p);
    geometry.Point start = zero();
    geometry.Point cur = zero();
    bool open = false;
    for (u64 i = 0; i <= n; i++) {
        u64 k = i < n ? kind(p, i) : MOVE;
        if (k == MOVE || k == CLOSE) {
            if (open) {
                // The closing edge.
                winding = winding + edge(cur, start, q, &mut crossings);
            }
            open = false;
            if (k == MOVE && i < n) {
                start = geometry.apply(point(p, i, 0), t);
                cur = start;
                open = true;
            }
            if (k == CLOSE) cur = start;
            continue;
        }
        if (k == LINE) {
            geometry.Point e = geometry.apply(point(p, i, 0), t);
            winding = winding + edge(cur, e, q, &mut crossings);
            cur = e;
            open = true;
            continue;
        }
        geometry.Point c1 = zero();
        geometry.Point c2 = zero();
        geometry.Point e = zero();
        if (k == QUAD) {
            geometry.Point c = geometry.apply(point(p, i, 0), t);
            e = geometry.apply(point(p, i, 1), t);
            c1 = lift(cur, c);
            c2 = lift(e, c);
        } else {
            c1 = geometry.apply(point(p, i, 0), t);
            c2 = geometry.apply(point(p, i, 1), t);
            e = geometry.apply(point(p, i, 2), t);
        }
        geometry.Point prev = cur;
        for (u64 s = 1; s <= 64; s++) {
            f64 u = f64(s) / 64.0;
            geometry.Point nx = geometry.Point{cubic_at(cur.x, c1.x, c2.x, e.x, u), cubic_at(cur.y, c1.y, c2.y, e.y, u)};
            winding = winding + edge(prev, nx, q, &mut crossings);
            prev = nx;
        }
        cur = e;
        open = true;
    }
    if (even_odd) return crossings % 2 == 1;
    return winding != 0;
}

// The winding contribution of edge a-b for a ray from q to the right, and
// counts a crossing.
i64 edge(geometry.Point a, geometry.Point b, geometry.Point q, u64& crossings) {
    if (a.y <= q.y && b.y > q.y) {
        f64 side = (b.x - a.x) * (q.y - a.y) - (q.x - a.x) * (b.y - a.y);
        if (side > 0.0) {
            *crossings = *crossings + 1;
            return 1;
        }
    } else if (a.y > q.y && b.y <= q.y) {
        f64 side = (b.x - a.x) * (q.y - a.y) - (q.x - a.x) * (b.y - a.y);
        if (side < 0.0) {
            *crossings = *crossings + 1;
            return -1;
        }
    }
    return 0;
}

// Whether p is one axis-aligned rectangle (a move and three or four lines,
// closed or ending where it started); its rectangle in r.
public bool as_rect(u64 p, geometry.Rect& out) {
    u64 n = count(p);
    if (n < 4 || n > 6 || kind(p, 0) != MOVE) return false;
    geometry.Point[5] pts = {zero(), zero(), zero(), zero(), zero()};
    u64 m = 0;
    for (u64 i = 0; i < n; i++) {
        u64 k = kind(p, i);
        if (i == 0) {
            pts[0] = point(p, 0, 0);
            m = 1;
            continue;
        }
        if (k == LINE) {
            if (m >= 5) return false;
            pts[usize(m)] = point(p, i, 0);
            m++;
        } else if (k == CLOSE) {
            if (i != n - 1) return false;
        } else {
            return false;
        }
    }
    if (m == 5) {
        if (pts[4].x != pts[0].x || pts[4].y != pts[0].y) return false;
    } else if (m != 4 || kind(p, n - 1) != CLOSE) {
        return false;
    }
    for (usize i = 0; i < 4; i++) {
        geometry.Point a = pts[i];
        geometry.Point b = pts[(i + 1) % 4];
        if (a.x != b.x && a.y != b.y) return false;
    }
    // Sides must alternate between horizontal and vertical.
    bool h0 = pts[0].y == pts[1].y;
    bool h1 = pts[1].y == pts[2].y;
    if (h0 == h1) return false;
    f64 x0 = pts[0].x;
    f64 y0 = pts[0].y;
    f64 x1 = pts[2].x;
    f64 y1 = pts[2].y;
    *out = geometry.standardize(geometry.Rect{geometry.Point{x0, y0}, geometry.Size{x1 - x0, y1 - y0}});
    return true;
}

// Adds p to cairo context cr's path (cr's matrix applies).
public void emit(u64 p, u64 cr) {
    u64 n = count(p);
    geometry.Point cur = zero();
    for (u64 i = 0; i < n; i++) {
        u64 k = kind(p, i);
        if (k == MOVE) {
            cur = point(p, i, 0);
            cairo.move_to(cr, cur.x, cur.y);
        } else if (k == LINE) {
            cur = point(p, i, 0);
            cairo.line_to(cr, cur.x, cur.y);
        } else if (k == QUAD) {
            geometry.Point c = point(p, i, 0);
            geometry.Point e = point(p, i, 1);
            geometry.Point c1 = lift(cur, c);
            geometry.Point c2 = lift(e, c);
            cairo.curve_to(cr, c1.x, c1.y, c2.x, c2.y, e.x, e.y);
            cur = e;
        } else if (k == CURVE) {
            geometry.Point c1 = point(p, i, 0);
            geometry.Point c2 = point(p, i, 1);
            geometry.Point e = point(p, i, 2);
            cairo.curve_to(cr, c1.x, c1.y, c2.x, c2.y, e.x, e.y);
            cur = e;
        } else {
            cairo.close_path(cr);
        }
    }
}

public bool equal(u64 a, u64 b) {
    u64 n = count(a);
    if (n != count(b)) return false;
    for (u64 i = 0; i < n; i++) {
        if (kind(a, i) != kind(b, i)) return false;
        for (u64 j = 0; j < 3; j++) {
            geometry.Point x = point(a, i, j);
            geometry.Point y = point(b, i, j);
            if (x.x != y.x || x.y != y.y) return false;
        }
    }
    return true;
}

// ---- C functions --------------------------------------------------------------------------------

geometry.Affine tf(u64 m) {
    if (m == 0) return geometry.identity();
    return geometry.Affine{getf(m, 0), getf(m, 8), getf(m, 16), getf(m, 24), getf(m, 32), getf(m, 40)};
}

// A path that may be changed: mutable, else a warning (CoreGraphics's
// own behaviour with an immutable path is undefined).
bool mutable_path(u64 p, str what) {
    if (!is_path(p)) {
        log.warn("{}: the path is not a CGMutablePath", what);
        return false;
    }
    if ((base.flags(p) & base.MUTABLE) == 0) {
        log.warn("{}: the path is not mutable", what);
        return false;
    }
    return true;
}

u64 frozen(u64 p) {
    base.set_flags(p, base.flags(p) & ~base.MUTABLE);
    return p;
}

public extern "C" u64 quasar_CGPathCreateMutable() { return make(); }
public extern "C" u64 quasar_CGPathGetTypeID() { return TYPE; }

public extern "C" u64 quasar_CGPathCreateCopy(u64 p) { return is_path(p) ? frozen(copy(p, geometry.identity())) : 0; }
public extern "C" u64 quasar_CGPathCreateMutableCopy(u64 p) { return is_path(p) ? copy(p, geometry.identity()) : 0; }
public extern "C" u64 quasar_CGPathCreateCopyByTransformingPath(u64 p, u64 m) { return is_path(p) ? frozen(copy(p, tf(m))) : 0; }
public extern "C" u64 quasar_CGPathCreateMutableCopyByTransformingPath(u64 p, u64 m) { return is_path(p) ? copy(p, tf(m)) : 0; }

public extern "C" u64 quasar_CGPathCreateWithRect(geometry.Rect r, u64 m) {
    u64 p = make();
    add_rect(p, tf(m), r);
    return frozen(p);
}

public extern "C" u64 quasar_CGPathCreateWithEllipseInRect(geometry.Rect r, u64 m) {
    u64 p = make();
    add_ellipse(p, tf(m), r);
    return frozen(p);
}

public extern "C" u64 quasar_CGPathCreateWithRoundedRect(geometry.Rect r, f64 cw, f64 ch, u64 m) {
    u64 p = make();
    if (!add_rounded_rect(p, tf(m), r, cw, ch)) {
        log.warn("CGPathCreateWithRoundedRect: the corners do not fit in the rectangle");
        object.release(p);
        return 0;
    }
    return frozen(p);
}

public extern "C" u64 quasar_CGPathRetain(u64 p) {
    if (p != 0) base.retain(p);
    return p;
}

public extern "C" void quasar_CGPathRelease(u64 p) {
    if (p != 0) object.release(p);
}

public extern "C" u64 quasar_CGPathEqualToPath(u64 a, u64 b) {
    if (a == b) return 1;
    if (!is_path(a) || !is_path(b)) return 0;
    return equal(a, b) ? 1 : 0;
}

public extern "C" void quasar_CGPathMoveToPoint(u64 p, u64 m, f64 x, f64 y) {
    if (mutable_path(p, "CGPathMoveToPoint")) move_to(p, tf(m), x, y);
}

public extern "C" void quasar_CGPathAddLineToPoint(u64 p, u64 m, f64 x, f64 y) {
    if (mutable_path(p, "CGPathAddLineToPoint")) line_to(p, tf(m), x, y, "CGPathAddLineToPoint");
}

public extern "C" void quasar_CGPathAddQuadCurveToPoint(u64 p, u64 m, f64 cx, f64 cy, f64 x, f64 y) {
    if (mutable_path(p, "CGPathAddQuadCurveToPoint")) quad_to(p, tf(m), cx, cy, x, y, "CGPathAddQuadCurveToPoint");
}

public extern "C" void quasar_CGPathAddCurveToPoint(u64 p, u64 m, f64 c1x, f64 c1y, f64 c2x, f64 c2y, f64 x, f64 y) {
    if (mutable_path(p, "CGPathAddCurveToPoint")) curve_to(p, tf(m), c1x, c1y, c2x, c2y, x, y, "CGPathAddCurveToPoint");
}

public extern "C" void quasar_CGPathCloseSubpath(u64 p) {
    if (mutable_path(p, "CGPathCloseSubpath")) close(p);
}

public extern "C" void quasar_CGPathAddRect(u64 p, u64 m, geometry.Rect r) {
    if (mutable_path(p, "CGPathAddRect")) add_rect(p, tf(m), r);
}

public geometry.Rect rect_at(u64 rects, u64 i) {
    u64 q = rects + i * 32;
    return geometry.Rect{geometry.Point{getf(q, 0), getf(q, 8)}, geometry.Size{getf(q, 16), getf(q, 24)}};
}

public extern "C" void quasar_CGPathAddRects(u64 p, u64 m, u64 rects, u64 n) {
    if (!mutable_path(p, "CGPathAddRects")) return;
    for (u64 i = 0; i < n; i++) add_rect(p, tf(m), rect_at(rects, i));
}

public extern "C" void quasar_CGPathAddLines(u64 p, u64 m, u64 pts, u64 n) {
    if (!mutable_path(p, "CGPathAddLines")) return;
    for (u64 i = 0; i < n; i++) {
        f64 x = getf(pts + i * 16, 0);
        f64 y = getf(pts + i * 16, 8);
        if (i == 0) {
            move_to(p, tf(m), x, y);
        } else {
            line_to(p, tf(m), x, y, "");
        }
    }
}

public extern "C" void quasar_CGPathAddEllipseInRect(u64 p, u64 m, geometry.Rect r) {
    if (mutable_path(p, "CGPathAddEllipseInRect")) add_ellipse(p, tf(m), r);
}

public extern "C" void quasar_CGPathAddArc(u64 p, u64 m, f64 x, f64 y, f64 r, f64 start, f64 end, u64 clockwise) {
    if (!mutable_path(p, "CGPathAddArc")) return;
    add_sweep(p, tf(m), x, y, r, start, arc_sweep(start, end, base.boolean(clockwise)));
}

public extern "C" void quasar_CGPathAddRelativeArc(u64 p, u64 m, f64 x, f64 y, f64 r, f64 start, f64 delta) {
    if (!mutable_path(p, "CGPathAddRelativeArc")) return;
    add_sweep(p, tf(m), x, y, r, start, delta);
}

public extern "C" void quasar_CGPathAddArcToPoint(u64 p, u64 m, f64 x1, f64 y1, f64 x2, f64 y2, f64 r) {
    if (mutable_path(p, "CGPathAddArcToPoint")) add_arc_to_point(p, tf(m), x1, y1, x2, y2, r, "CGPathAddArcToPoint");
}

public extern "C" void quasar_CGPathAddRoundedRect(u64 p, u64 m, geometry.Rect r, f64 cw, f64 ch) {
    if (!mutable_path(p, "CGPathAddRoundedRect")) return;
    if (!add_rounded_rect(p, tf(m), r, cw, ch)) log.warn("CGPathAddRoundedRect: the corners do not fit in the rectangle");
}

public extern "C" void quasar_CGPathAddPath(u64 p, u64 m, u64 other) {
    if (!mutable_path(p, "CGPathAddPath") || !is_path(other)) return;
    add_path(p, tf(m), other);
}

public extern "C" u64 quasar_CGPathIsEmpty(u64 p) { return !is_path(p) || is_empty(p) ? 1 : 0; }

public extern "C" u64 quasar_CGPathIsRect(u64 p, u64 out) {
    if (!is_path(p)) return 0;
    geometry.Rect r = geometry.null_rect();
    if (!as_rect(p, &mut r)) return 0;
    if (out != 0) {
        setf(out, 0, r.origin.x);
        setf(out, 8, r.origin.y);
        setf(out, 16, r.size.width);
        setf(out, 24, r.size.height);
    }
    return 1;
}

public extern "C" geometry.Point quasar_CGPathGetCurrentPoint(u64 p) {
    if (!is_path(p) || !has_current(p)) return zero();
    return current(p);
}

public extern "C" geometry.Rect quasar_CGPathGetBoundingBox(u64 p) {
    if (!is_path(p)) return geometry.null_rect();
    return bounds_with_controls(p);
}

public extern "C" geometry.Rect quasar_CGPathGetPathBoundingBox(u64 p) {
    if (!is_path(p)) return geometry.null_rect();
    return tight_bounds(p);
}

public extern "C" u64 quasar_CGPathContainsPoint(u64 p, u64 m, geometry.Point q, u64 eo) {
    if (!is_path(p)) return 0;
    return contains(p, tf(m), q, base.boolean(eo)) ? 1 : 0;
}

// CGPathApply: function(info, &element) for each element; element is
// {int32 type; CGPoint *points}.
public extern "C" void quasar_CGPathApply(u64 p, u64 info, u64 function) {
    if (!is_path(p) || function == 0) return;
    u64[2] elem = {0, 0};
    f64[6] pts = {0.0, 0.0, 0.0, 0.0, 0.0, 0.0};
    u64 n = count(p);
    for (u64 i = 0; i < n && i < count(p); i++) {
        u64 k = kind(p, i);
        for (u64 j = 0; j < 3; j++) {
            geometry.Point q = point(p, i, j);
            pts[usize(j * 2)] = q.x;
            pts[usize(j * 2 + 1)] = q.y;
        }
        elem[0] = k;
        unsafe {
            elem[1] = u64(addr(&pts[0]));
            u64 r = base.call2(function, info, u64(addr(&elem[0])));
        }
    }
}

public extern "C" void quasar_cg_path_finalize(u64 p) {
    base.mem_free(base.load64(p + ELEMS));
}

public void init() {
    base.register(TYPE, "CGPath", base.fn_addr(quasar_cg_path_finalize), 0, 0, 0);
}

public constexpr u32 COUNT = 33;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CGPathCreateMutable";
        case 1: return "_CGPathGetTypeID";
        case 2: return "_CGPathCreateCopy";
        case 3: return "_CGPathCreateMutableCopy";
        case 4: return "_CGPathCreateCopyByTransformingPath";
        case 5: return "_CGPathCreateMutableCopyByTransformingPath";
        case 6: return "_CGPathCreateWithRect";
        case 7: return "_CGPathCreateWithEllipseInRect";
        case 8: return "_CGPathCreateWithRoundedRect";
        case 9: return "_CGPathRetain";
        case 10: return "_CGPathRelease";
        case 11: return "_CGPathEqualToPath";
        case 12: return "_CGPathMoveToPoint";
        case 13: return "_CGPathAddLineToPoint";
        case 14: return "_CGPathAddQuadCurveToPoint";
        case 15: return "_CGPathAddCurveToPoint";
        case 16: return "_CGPathCloseSubpath";
        case 17: return "_CGPathAddRect";
        case 18: return "_CGPathAddRects";
        case 19: return "_CGPathAddLines";
        case 20: return "_CGPathAddEllipseInRect";
        case 21: return "_CGPathAddArc";
        case 22: return "_CGPathAddRelativeArc";
        case 23: return "_CGPathAddArcToPoint";
        case 24: return "_CGPathAddRoundedRect";
        case 25: return "_CGPathAddPath";
        case 26: return "_CGPathIsEmpty";
        case 27: return "_CGPathIsRect";
        case 28: return "_CGPathGetCurrentPoint";
        case 29: return "_CGPathGetBoundingBox";
        case 30: return "_CGPathGetPathBoundingBox";
        case 31: return "_CGPathContainsPoint";
        case 32: return "_CGPathApply";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CGPathCreateMutable);
        case 1: return base.fn_addr(quasar_CGPathGetTypeID);
        case 2: return base.fn_addr(quasar_CGPathCreateCopy);
        case 3: return base.fn_addr(quasar_CGPathCreateMutableCopy);
        case 4: return base.fn_addr(quasar_CGPathCreateCopyByTransformingPath);
        case 5: return base.fn_addr(quasar_CGPathCreateMutableCopyByTransformingPath);
        case 6: return base.fn_addr(quasar_CGPathCreateWithRect);
        case 7: return base.fn_addr(quasar_CGPathCreateWithEllipseInRect);
        case 8: return base.fn_addr(quasar_CGPathCreateWithRoundedRect);
        case 9: return base.fn_addr(quasar_CGPathRetain);
        case 10: return base.fn_addr(quasar_CGPathRelease);
        case 11: return base.fn_addr(quasar_CGPathEqualToPath);
        case 12: return base.fn_addr(quasar_CGPathMoveToPoint);
        case 13: return base.fn_addr(quasar_CGPathAddLineToPoint);
        case 14: return base.fn_addr(quasar_CGPathAddQuadCurveToPoint);
        case 15: return base.fn_addr(quasar_CGPathAddCurveToPoint);
        case 16: return base.fn_addr(quasar_CGPathCloseSubpath);
        case 17: return base.fn_addr(quasar_CGPathAddRect);
        case 18: return base.fn_addr(quasar_CGPathAddRects);
        case 19: return base.fn_addr(quasar_CGPathAddLines);
        case 20: return base.fn_addr(quasar_CGPathAddEllipseInRect);
        case 21: return base.fn_addr(quasar_CGPathAddArc);
        case 22: return base.fn_addr(quasar_CGPathAddRelativeArc);
        case 23: return base.fn_addr(quasar_CGPathAddArcToPoint);
        case 24: return base.fn_addr(quasar_CGPathAddRoundedRect);
        case 25: return base.fn_addr(quasar_CGPathAddPath);
        case 26: return base.fn_addr(quasar_CGPathIsEmpty);
        case 27: return base.fn_addr(quasar_CGPathIsRect);
        case 28: return base.fn_addr(quasar_CGPathGetCurrentPoint);
        case 29: return base.fn_addr(quasar_CGPathGetBoundingBox);
        case 30: return base.fn_addr(quasar_CGPathGetPathBoundingBox);
        case 31: return base.fn_addr(quasar_CGPathContainsPoint);
        case 32: return base.fn_addr(quasar_CGPathApply);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
