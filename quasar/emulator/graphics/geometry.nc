// emulator.graphics.geometry: CoreGraphics geometry (docs/FRAMEWORKS.md §6).
//
// CGFloat is a double on x86_64. CGPoint and CGSize (two doubles) travel
// in two vector registers; CGRect and CGAffineTransform are passed and
// returned in memory: the System V rules, which macOS shares on x86_64
// and NovaC's C ABI lowering follows.
//
// Rules, from Apple's documentation of each function:
// - functions that read a rectangle use its standardized form (no
//   negative width or height);
// - CGRectNull has an infinite origin; CGRectIsNull tests for it;
//   CGRectIntersection returns it when the rectangles share no interior
//   (touching edges included), and CGRectUnion ignores it;
// - CGRectContainsPoint includes the minimum edges, not the maximum ones;
// - CGAffineTransformInvert returns its argument when it is not
//   invertible.
@mode(controlled) module emulator.graphics.geometry;
import emulator.libraries.cf.base;

extern "C" {
    f64 sin(f64 x);
    f64 cos(f64 x);
    f64 floor(f64 x);
    f64 ceil(f64 x);
    f64 fabs(f64 x);
}

public struct Point {
    public f64 x;
    public f64 y;
}

public struct Size {
    public f64 width;
    public f64 height;
}

public struct Rect {
    public Point origin;
    public Size size;
}

public struct Affine {
    public f64 a;
    public f64 b;
    public f64 c;
    public f64 d;
    public f64 tx;
    public f64 ty;
}

constexpr f64 INF = 1.0 / 0.0;
constexpr f64 DBL_MAX = 1.7976931348623157e308;

public Rect null_rect() { return Rect{Point{INF, INF}, Size{0.0, 0.0}}; }
public Rect infinite_rect() { return Rect{Point{-DBL_MAX / 2.0, -DBL_MAX / 2.0}, Size{DBL_MAX, DBL_MAX}}; }
public Affine identity() { return Affine{1.0, 0.0, 0.0, 1.0, 0.0, 0.0}; }

public bool is_null(Rect r) { return r.origin.x == INF || r.origin.y == INF; }

public Rect standardize(Rect r) {
    if (is_null(r)) return r;
    Rect s = r;
    if (s.size.width < 0.0) {
        s.origin.x = s.origin.x + s.size.width;
        s.size.width = -s.size.width;
    }
    if (s.size.height < 0.0) {
        s.origin.y = s.origin.y + s.size.height;
        s.size.height = -s.size.height;
    }
    return s;
}

public f64 min_x(Rect r) { Rect s = standardize(r); return s.origin.x; }
public f64 min_y(Rect r) { Rect s = standardize(r); return s.origin.y; }
public f64 max_x(Rect r) { Rect s = standardize(r); return s.origin.x + s.size.width; }
public f64 max_y(Rect r) { Rect s = standardize(r); return s.origin.y + s.size.height; }

public Rect intersection(Rect a, Rect b) {
    if (is_null(a) || is_null(b)) return null_rect();
    f64 x1 = min_x(a) > min_x(b) ? min_x(a) : min_x(b);
    f64 y1 = min_y(a) > min_y(b) ? min_y(a) : min_y(b);
    f64 x2 = max_x(a) < max_x(b) ? max_x(a) : max_x(b);
    f64 y2 = max_y(a) < max_y(b) ? max_y(a) : max_y(b);
    if (x2 <= x1 || y2 <= y1) return null_rect();
    return Rect{Point{x1, y1}, Size{x2 - x1, y2 - y1}};
}

public Rect union_rect(Rect a, Rect b) {
    if (is_null(a)) return standardize(b);
    if (is_null(b)) return standardize(a);
    f64 x1 = min_x(a) < min_x(b) ? min_x(a) : min_x(b);
    f64 y1 = min_y(a) < min_y(b) ? min_y(a) : min_y(b);
    f64 x2 = max_x(a) > max_x(b) ? max_x(a) : max_x(b);
    f64 y2 = max_y(a) > max_y(b) ? max_y(a) : max_y(b);
    return Rect{Point{x1, y1}, Size{x2 - x1, y2 - y1}};
}

public Affine concat(Affine t1, Affine t2) {
    return Affine{
        t1.a * t2.a + t1.b * t2.c,
        t1.a * t2.b + t1.b * t2.d,
        t1.c * t2.a + t1.d * t2.c,
        t1.c * t2.b + t1.d * t2.d,
        t1.tx * t2.a + t1.ty * t2.c + t2.tx,
        t1.tx * t2.b + t1.ty * t2.d + t2.ty
    };
}

public Point apply(Point p, Affine t) {
    return Point{t.a * p.x + t.c * p.y + t.tx, t.b * p.x + t.d * p.y + t.ty};
}

public Affine rotation(f64 angle) {
    f64 s = 0.0;
    f64 c = 0.0;
    unsafe {
        s = sin(angle);
        c = cos(angle);
    }
    return Affine{c, s, -s, c, 0.0, 0.0};
}

// The inverse of t, or none when it is singular.
public optional<Affine> invert(Affine t) {
    f64 det = t.a * t.d - t.b * t.c;
    if (det == 0.0 || det != det) return none;
    f64 a = t.d / det;
    f64 b = -t.b / det;
    f64 c = -t.c / det;
    f64 d = t.a / det;
    return some(Affine{a, b, c, d, -(t.tx * a + t.ty * c), -(t.tx * b + t.ty * d)});
}

public Rect apply_rect(Rect r, Affine t) {
    if (is_null(r)) return r;
    Point p1 = apply(Point{min_x(r), min_y(r)}, t);
    Point p2 = apply(Point{max_x(r), min_y(r)}, t);
    Point p3 = apply(Point{min_x(r), max_y(r)}, t);
    Point p4 = apply(Point{max_x(r), max_y(r)}, t);
    f64 x1 = min4(p1.x, p2.x, p3.x, p4.x);
    f64 y1 = min4(p1.y, p2.y, p3.y, p4.y);
    f64 x2 = max4(p1.x, p2.x, p3.x, p4.x);
    f64 y2 = max4(p1.y, p2.y, p3.y, p4.y);
    return Rect{Point{x1, y1}, Size{x2 - x1, y2 - y1}};
}

f64 min4(f64 a, f64 b, f64 c, f64 d) {
    f64 m = a < b ? a : b;
    m = m < c ? m : c;
    return m < d ? m : d;
}

f64 max4(f64 a, f64 b, f64 c, f64 d) {
    f64 m = a > b ? a : b;
    m = m > c ? m : c;
    return m > d ? m : d;
}

// ---- the C interface ------------------------------------------------------------------

public extern "C" f64 quasar_CGRectGetMinX(Rect r) { return min_x(r); }
public extern "C" f64 quasar_CGRectGetMinY(Rect r) { return min_y(r); }
public extern "C" f64 quasar_CGRectGetMaxX(Rect r) { return max_x(r); }
public extern "C" f64 quasar_CGRectGetMaxY(Rect r) { return max_y(r); }
public extern "C" f64 quasar_CGRectGetMidX(Rect r) { Rect s = standardize(r); return s.origin.x + s.size.width / 2.0; }
public extern "C" f64 quasar_CGRectGetMidY(Rect r) { Rect s = standardize(r); return s.origin.y + s.size.height / 2.0; }
public extern "C" f64 quasar_CGRectGetWidth(Rect r) { Rect s = standardize(r); return s.size.width; }
public extern "C" f64 quasar_CGRectGetHeight(Rect r) { Rect s = standardize(r); return s.size.height; }
public extern "C" bool quasar_CGRectIsNull(Rect r) { return is_null(r); }

public extern "C" bool quasar_CGRectIsEmpty(Rect r) {
    return is_null(r) || r.size.width == 0.0 || r.size.height == 0.0;
}

public extern "C" bool quasar_CGRectIsInfinite(Rect r) {
    Rect i = infinite_rect();
    return r.origin.x == i.origin.x && r.origin.y == i.origin.y && r.size.width == i.size.width && r.size.height == i.size.height;
}

public extern "C" Rect quasar_CGRectStandardize(Rect r) { return standardize(r); }

public extern "C" bool quasar_CGRectEqualToRect(Rect a, Rect b) {
    if (is_null(a) || is_null(b)) return is_null(a) && is_null(b);
    Rect x = standardize(a);
    Rect y = standardize(b);
    return x.origin.x == y.origin.x && x.origin.y == y.origin.y && x.size.width == y.size.width && x.size.height == y.size.height;
}

public extern "C" bool quasar_CGRectContainsPoint(Rect r, Point p) {
    if (is_null(r)) return false;
    return p.x >= min_x(r) && p.x < max_x(r) && p.y >= min_y(r) && p.y < max_y(r);
}

public extern "C" bool quasar_CGRectContainsRect(Rect a, Rect b) {
    if (is_null(a) || is_null(b)) return false;
    return min_x(b) >= min_x(a) && max_x(b) <= max_x(a) && min_y(b) >= min_y(a) && max_y(b) <= max_y(a);
}

public extern "C" bool quasar_CGRectIntersectsRect(Rect a, Rect b) { return !is_null(intersection(a, b)); }
public extern "C" Rect quasar_CGRectIntersection(Rect a, Rect b) { return intersection(a, b); }
public extern "C" Rect quasar_CGRectUnion(Rect a, Rect b) { return union_rect(a, b); }

public extern "C" Rect quasar_CGRectOffset(Rect r, f64 dx, f64 dy) {
    if (is_null(r)) return r;
    Rect s = standardize(r);
    return Rect{Point{s.origin.x + dx, s.origin.y + dy}, s.size};
}

public extern "C" Rect quasar_CGRectInset(Rect r, f64 dx, f64 dy) {
    if (is_null(r)) return r;
    Rect s = standardize(r);
    f64 w = s.size.width - 2.0 * dx;
    f64 h = s.size.height - 2.0 * dy;
    if (w < 0.0 || h < 0.0) return null_rect();
    return Rect{Point{s.origin.x + dx, s.origin.y + dy}, Size{w, h}};
}

public extern "C" Rect quasar_CGRectIntegral(Rect r) {
    if (is_null(r)) return r;
    f64 x1 = 0.0;
    f64 y1 = 0.0;
    f64 x2 = 0.0;
    f64 y2 = 0.0;
    unsafe {
        x1 = floor(min_x(r));
        y1 = floor(min_y(r));
        x2 = ceil(max_x(r));
        y2 = ceil(max_y(r));
    }
    return Rect{Point{x1, y1}, Size{x2 - x1, y2 - y1}};
}

// edge: CGRectMinXEdge 0, MinYEdge 1, MaxXEdge 2, MaxYEdge 3.
public extern "C" void quasar_CGRectDivide(Rect r, Rect* slice_out, Rect* rest_out, f64 amount, u32 edge) {
    Rect s = standardize(r);
    Rect a = s;
    Rect b = s;
    if (is_null(r)) {
        a = null_rect();
        b = null_rect();
    } else {
        bool horizontal = edge == 0 || edge == 2;
        f64 extent = horizontal ? s.size.width : s.size.height;
        f64 cut = amount < 0.0 ? 0.0 : (amount > extent ? extent : amount);
        if (horizontal) {
            a.size.width = cut;
            b.size.width = extent - cut;
            if (edge == 0) { b.origin.x = s.origin.x + cut; } else { a.origin.x = s.origin.x + extent - cut; }
        } else {
            a.size.height = cut;
            b.size.height = extent - cut;
            if (edge == 1) { b.origin.y = s.origin.y + cut; } else { a.origin.y = s.origin.y + extent - cut; }
        }
    }
    unsafe {
        if (slice_out != null) *slice_out = a;
        if (rest_out != null) *rest_out = b;
    }
}

public extern "C" bool quasar_CGPointEqualToPoint(Point a, Point b) { return a.x == b.x && a.y == b.y; }
public extern "C" bool quasar_CGSizeEqualToSize(Size a, Size b) { return a.width == b.width && a.height == b.height; }

public extern "C" Affine quasar_CGAffineTransformMake(f64 a, f64 b, f64 c, f64 d, f64 tx, f64 ty) { return Affine{a, b, c, d, tx, ty}; }
public extern "C" Affine quasar_CGAffineTransformMakeTranslation(f64 tx, f64 ty) { return Affine{1.0, 0.0, 0.0, 1.0, tx, ty}; }
public extern "C" Affine quasar_CGAffineTransformMakeScale(f64 sx, f64 sy) { return Affine{sx, 0.0, 0.0, sy, 0.0, 0.0}; }
public extern "C" Affine quasar_CGAffineTransformMakeRotation(f64 angle) { return rotation(angle); }

public extern "C" bool quasar_CGAffineTransformIsIdentity(Affine t) {
    return t.a == 1.0 && t.b == 0.0 && t.c == 0.0 && t.d == 1.0 && t.tx == 0.0 && t.ty == 0.0;
}

public extern "C" bool quasar_CGAffineTransformEqualToTransform(Affine x, Affine y) {
    return x.a == y.a && x.b == y.b && x.c == y.c && x.d == y.d && x.tx == y.tx && x.ty == y.ty;
}

public extern "C" Affine quasar_CGAffineTransformTranslate(Affine t, f64 tx, f64 ty) {
    return concat(Affine{1.0, 0.0, 0.0, 1.0, tx, ty}, t);
}

public extern "C" Affine quasar_CGAffineTransformScale(Affine t, f64 sx, f64 sy) {
    return concat(Affine{sx, 0.0, 0.0, sy, 0.0, 0.0}, t);
}

public extern "C" Affine quasar_CGAffineTransformRotate(Affine t, f64 angle) { return concat(rotation(angle), t); }
public extern "C" Affine quasar_CGAffineTransformConcat(Affine t1, Affine t2) { return concat(t1, t2); }

public extern "C" Affine quasar_CGAffineTransformInvert(Affine t) {
    if (invert(t) is some(i)) return i;
    return t;
}

public extern "C" Point quasar_CGPointApplyAffineTransform(Point p, Affine t) { return apply(p, t); }

public extern "C" Size quasar_CGSizeApplyAffineTransform(Size s, Affine t) {
    return Size{t.a * s.width + t.c * s.height, t.b * s.width + t.d * s.height};
}

public extern "C" Rect quasar_CGRectApplyAffineTransform(Rect r, Affine t) { return apply_rect(r, t); }

// ---- constants ----------------------------------------------------------------------------

static f64[4] RECT_ZERO = {};
static f64[2] POINT_ZERO = {};
static f64[2] SIZE_ZERO = {};
static f64[4] RECT_NULL = {};
static f64[4] RECT_INFINITE = {};
static f64[6] IDENTITY = {};

public void init() {
    unsafe {
        RECT_NULL[0] = INF;
        RECT_NULL[1] = INF;
        RECT_INFINITE[0] = -DBL_MAX / 2.0;
        RECT_INFINITE[1] = -DBL_MAX / 2.0;
        RECT_INFINITE[2] = DBL_MAX;
        RECT_INFINITE[3] = DBL_MAX;
        IDENTITY[0] = 1.0;
        IDENTITY[3] = 1.0;
    }
}

u64 constant(u32 which) {
    unsafe {
        if (which == 0) return u64(addr(&RECT_ZERO[0]));
        if (which == 1) return u64(addr(&POINT_ZERO[0]));
        if (which == 2) return u64(addr(&SIZE_ZERO[0]));
        if (which == 3) return u64(addr(&RECT_NULL[0]));
        if (which == 4) return u64(addr(&RECT_INFINITE[0]));
        return u64(addr(&IDENTITY[0]));
    }
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 44;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CGRectGetMinX";
        case 1: return "_CGRectGetMinY";
        case 2: return "_CGRectGetMaxX";
        case 3: return "_CGRectGetMaxY";
        case 4: return "_CGRectGetMidX";
        case 5: return "_CGRectGetMidY";
        case 6: return "_CGRectGetWidth";
        case 7: return "_CGRectGetHeight";
        case 8: return "_CGRectIsNull";
        case 9: return "_CGRectIsEmpty";
        case 10: return "_CGRectIsInfinite";
        case 11: return "_CGRectStandardize";
        case 12: return "_CGRectEqualToRect";
        case 13: return "_CGRectContainsPoint";
        case 14: return "_CGRectContainsRect";
        case 15: return "_CGRectIntersectsRect";
        case 16: return "_CGRectIntersection";
        case 17: return "_CGRectUnion";
        case 18: return "_CGRectOffset";
        case 19: return "_CGRectInset";
        case 20: return "_CGRectIntegral";
        case 21: return "_CGRectDivide";
        case 22: return "_CGPointEqualToPoint";
        case 23: return "_CGSizeEqualToSize";
        case 24: return "_CGAffineTransformMake";
        case 25: return "_CGAffineTransformMakeTranslation";
        case 26: return "_CGAffineTransformMakeScale";
        case 27: return "_CGAffineTransformMakeRotation";
        case 28: return "_CGAffineTransformIsIdentity";
        case 29: return "_CGAffineTransformEqualToTransform";
        case 30: return "_CGAffineTransformTranslate";
        case 31: return "_CGAffineTransformScale";
        case 32: return "_CGAffineTransformRotate";
        case 33: return "_CGAffineTransformConcat";
        case 34: return "_CGAffineTransformInvert";
        case 35: return "_CGPointApplyAffineTransform";
        case 36: return "_CGSizeApplyAffineTransform";
        case 37: return "_CGRectApplyAffineTransform";
        case 38: return "_CGRectZero";
        case 39: return "_CGPointZero";
        case 40: return "_CGSizeZero";
        case 41: return "_CGRectNull";
        case 42: return "_CGRectInfinite";
        case 43: return "_CGAffineTransformIdentity";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CGRectGetMinX);
        case 1: return base.fn_addr(quasar_CGRectGetMinY);
        case 2: return base.fn_addr(quasar_CGRectGetMaxX);
        case 3: return base.fn_addr(quasar_CGRectGetMaxY);
        case 4: return base.fn_addr(quasar_CGRectGetMidX);
        case 5: return base.fn_addr(quasar_CGRectGetMidY);
        case 6: return base.fn_addr(quasar_CGRectGetWidth);
        case 7: return base.fn_addr(quasar_CGRectGetHeight);
        case 8: return base.fn_addr(quasar_CGRectIsNull);
        case 9: return base.fn_addr(quasar_CGRectIsEmpty);
        case 10: return base.fn_addr(quasar_CGRectIsInfinite);
        case 11: return base.fn_addr(quasar_CGRectStandardize);
        case 12: return base.fn_addr(quasar_CGRectEqualToRect);
        case 13: return base.fn_addr(quasar_CGRectContainsPoint);
        case 14: return base.fn_addr(quasar_CGRectContainsRect);
        case 15: return base.fn_addr(quasar_CGRectIntersectsRect);
        case 16: return base.fn_addr(quasar_CGRectIntersection);
        case 17: return base.fn_addr(quasar_CGRectUnion);
        case 18: return base.fn_addr(quasar_CGRectOffset);
        case 19: return base.fn_addr(quasar_CGRectInset);
        case 20: return base.fn_addr(quasar_CGRectIntegral);
        case 21: return base.fn_addr(quasar_CGRectDivide);
        case 22: return base.fn_addr(quasar_CGPointEqualToPoint);
        case 23: return base.fn_addr(quasar_CGSizeEqualToSize);
        case 24: return base.fn_addr(quasar_CGAffineTransformMake);
        case 25: return base.fn_addr(quasar_CGAffineTransformMakeTranslation);
        case 26: return base.fn_addr(quasar_CGAffineTransformMakeScale);
        case 27: return base.fn_addr(quasar_CGAffineTransformMakeRotation);
        case 28: return base.fn_addr(quasar_CGAffineTransformIsIdentity);
        case 29: return base.fn_addr(quasar_CGAffineTransformEqualToTransform);
        case 30: return base.fn_addr(quasar_CGAffineTransformTranslate);
        case 31: return base.fn_addr(quasar_CGAffineTransformScale);
        case 32: return base.fn_addr(quasar_CGAffineTransformRotate);
        case 33: return base.fn_addr(quasar_CGAffineTransformConcat);
        case 34: return base.fn_addr(quasar_CGAffineTransformInvert);
        case 35: return base.fn_addr(quasar_CGPointApplyAffineTransform);
        case 36: return base.fn_addr(quasar_CGSizeApplyAffineTransform);
        case 37: return base.fn_addr(quasar_CGRectApplyAffineTransform);
        case 38: return constant(0);
        case 39: return constant(1);
        case 40: return constant(2);
        case 41: return constant(3);
        case 42: return constant(4);
        case 43: return constant(5);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
