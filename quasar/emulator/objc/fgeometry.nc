// emulator.objc.fgeometry: Foundation's geometry functions (NSRect,
// NSPoint and NSSize; docs/FOUNDATION.md §6, docs/APPKIT.md A4), from
// Foundation's documentation. The accessors (NSMinX, NSWidth, ...) are
// inline in the header, as on macOS.
//
// Rules that differ from CoreGraphics': a rectangle with a width or height
// of 0 or less is empty; the intersection of rectangles that do not meet
// is NSZeroRect (not CGRectNull); the union ignores empty rectangles;
// NSPointInRect takes the minimum edges in and the maximum edges out
// (NSMouseInRect with flipped YES; unflipped it is the other way round
// vertically); NSIntegralRect of an empty rectangle is NSZeroRect.
// NSStringFromRect writes "{{x, y}, {w, h}}" (numbers as %g would);
// NSRectFromString reads the numbers in order, 0 for missing ones.
@mode(controlled) module emulator.objc.fgeometry;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.string;
import emulator.objc.fbase;

extern "C" { f64 floor(f64 x); f64 ceil(f64 x); f64 strtod(const c_char* s, c_char** end); }

f64 minx(geometry.Rect r) { return r.origin.x; }
f64 miny(geometry.Rect r) { return r.origin.y; }
f64 maxx(geometry.Rect r) { return r.origin.x + r.size.width; }
f64 maxy(geometry.Rect r) { return r.origin.y + r.size.height; }
geometry.Rect zero() { return geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}}; }
public bool empty(geometry.Rect r) { return r.size.width <= 0.0 || r.size.height <= 0.0; }

public extern "C" bool quasar_NSEqualRects(geometry.Rect a, geometry.Rect b) {
    return a.origin.x == b.origin.x && a.origin.y == b.origin.y && a.size.width == b.size.width && a.size.height == b.size.height;
}
public extern "C" bool quasar_NSEqualPoints(geometry.Point a, geometry.Point b) { return a.x == b.x && a.y == b.y; }
public extern "C" bool quasar_NSEqualSizes(geometry.Size a, geometry.Size b) { return a.width == b.width && a.height == b.height; }
public extern "C" bool quasar_NSIsEmptyRect(geometry.Rect r) { return empty(r); }
public extern "C" geometry.Rect quasar_NSInsetRect(geometry.Rect r, f64 dx, f64 dy) {
    return geometry.Rect{geometry.Point{r.origin.x + dx, r.origin.y + dy}, geometry.Size{r.size.width - 2.0 * dx, r.size.height - 2.0 * dy}};
}
public extern "C" geometry.Rect quasar_NSOffsetRect(geometry.Rect r, f64 dx, f64 dy) {
    return geometry.Rect{geometry.Point{r.origin.x + dx, r.origin.y + dy}, r.size};
}
public geometry.Rect intersection(geometry.Rect a, geometry.Rect b) {
    if (empty(a) || empty(b)) return zero();
    f64 x0 = minx(a) > minx(b) ? minx(a) : minx(b);
    f64 y0 = miny(a) > miny(b) ? miny(a) : miny(b);
    f64 x1 = maxx(a) < maxx(b) ? maxx(a) : maxx(b);
    f64 y1 = maxy(a) < maxy(b) ? maxy(a) : maxy(b);
    if (x1 <= x0 || y1 <= y0) return zero();
    return geometry.Rect{geometry.Point{x0, y0}, geometry.Size{x1 - x0, y1 - y0}};
}
public extern "C" geometry.Rect quasar_NSIntersectionRect(geometry.Rect a, geometry.Rect b) { return intersection(a, b); }
public geometry.Rect union_of(geometry.Rect a, geometry.Rect b) {
    if (empty(a)) return empty(b) ? zero() : b;
    if (empty(b)) return a;
    f64 x0 = minx(a) < minx(b) ? minx(a) : minx(b);
    f64 y0 = miny(a) < miny(b) ? miny(a) : miny(b);
    f64 x1 = maxx(a) > maxx(b) ? maxx(a) : maxx(b);
    f64 y1 = maxy(a) > maxy(b) ? maxy(a) : maxy(b);
    return geometry.Rect{geometry.Point{x0, y0}, geometry.Size{x1 - x0, y1 - y0}};
}
public extern "C" geometry.Rect quasar_NSUnionRect(geometry.Rect a, geometry.Rect b) { return union_of(a, b); }
public extern "C" geometry.Rect quasar_NSIntegralRect(geometry.Rect r) {
    if (empty(r)) return zero();
    unsafe {
        f64 x0 = floor(minx(r));
        f64 y0 = floor(miny(r));
        f64 x1 = ceil(maxx(r));
        f64 y1 = ceil(maxy(r));
        return geometry.Rect{geometry.Point{x0, y0}, geometry.Size{x1 - x0, y1 - y0}};
    }
}
public extern "C" bool quasar_NSMouseInRect(geometry.Point p, geometry.Rect r, bool flipped) {
    if (empty(r)) return false;
    if (p.x < minx(r) || p.x >= maxx(r)) return false;
    if (flipped) return p.y >= miny(r) && p.y < maxy(r);
    return p.y > miny(r) && p.y <= maxy(r);
}
public bool point_in(geometry.Point p, geometry.Rect r) { return quasar_NSMouseInRect(p, r, true); }
public extern "C" bool quasar_NSPointInRect(geometry.Point p, geometry.Rect r) { return point_in(p, r); }
public extern "C" bool quasar_NSContainsRect(geometry.Rect a, geometry.Rect b) {
    return !empty(b) && minx(a) <= minx(b) && miny(a) <= miny(b) && maxx(a) >= maxx(b) && maxy(a) >= maxy(b);
}
public extern "C" bool quasar_NSIntersectsRect(geometry.Rect a, geometry.Rect b) {
    if (empty(a) || empty(b)) return false;
    return !(maxx(a) <= minx(b) || maxx(b) <= minx(a) || maxy(a) <= miny(b) || maxy(b) <= miny(a));
}
// NSRectEdge: MinX 0, MinY 1, MaxX 2, MaxY 3.
public extern "C" void quasar_NSDivideRect(geometry.Rect r, u64 slice, u64 rem, f64 amount, u64 edge) {
    geometry.Rect s = r;
    geometry.Rect m = r;
    if (amount < 0.0) amount = 0.0;
    if (edge == 0 || edge == 2) {
        if (amount > r.size.width) amount = r.size.width;
        s.size.width = amount;
        m.size.width = r.size.width - amount;
        if (edge == 0) m.origin.x = r.origin.x + amount;
        else s.origin.x = maxx(r) - amount;
    } else {
        if (amount > r.size.height) amount = r.size.height;
        s.size.height = amount;
        m.size.height = r.size.height - amount;
        if (edge == 1) m.origin.y = r.origin.y + amount;
        else s.origin.y = maxy(r) - amount;
    }
    unsafe {
        if (slice != 0) base.copy(slice, u64(addr(&s)), 32);
        if (rem != 0) base.copy(rem, u64(addr(&m)), 32);
    }
}

// ---- strings -----------------------------------------------------------------------------------

void num(buf.Buf& b, f64 v) { number.double_text(v, b); }
u64 finish(buf.Buf& b) {
    u64 s = string.from_bytes(b->p, usize(b->len), string.ENC_UTF8);
    buf.release(b);
    return fbase.ar(s);
}
public extern "C" u64 quasar_NSStringFromPoint(geometry.Point p) {
    buf.Buf b = buf.make();
    buf.byte(&mut b, 123);
    num(&mut b, p.x);
    buf.text(&mut b, ", ");
    num(&mut b, p.y);
    buf.byte(&mut b, 125);
    return finish(&mut b);
}
public extern "C" u64 quasar_NSStringFromSize(geometry.Size s) {
    return quasar_NSStringFromPoint(geometry.Point{s.width, s.height});
}
public extern "C" u64 quasar_NSStringFromRect(geometry.Rect r) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "{{");
    num(&mut b, r.origin.x);
    buf.text(&mut b, ", ");
    num(&mut b, r.origin.y);
    buf.text(&mut b, "}, {");
    num(&mut b, r.size.width);
    buf.text(&mut b, ", ");
    num(&mut b, r.size.height);
    buf.text(&mut b, "}}");
    return finish(&mut b);
}
// Up to n numbers from s into out (the rest 0).
void numbers(u64 s, f64[4]& out, u32 n) {
    for (u32 k = 0; k < 4; k++) (*out)[usize(k)] = 0.0;
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) return;
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    buf.byte(&mut b, 0);
    u64 p = b.p;
    u64 end = b.p + u64(b.len) - 1;
    u32 k = 0;
    while (p < end && k < n) {
        u8 c = base.load8(p);
        bool start = (c >= 48 && c <= 57) || c == 45 || c == 43 || c == 46;
        if (!start) {
            p++;
            continue;
        }
        c_char* e = null;
        f64 v = 0.0;
        unsafe {
            v = strtod(ptr_from_addr::<c_char>(usize(p)), &mut e);
            u64 q = u64(addr(e));
            if (q == p) {
                p++;
                continue;
            }
            p = q;
        }
        (*out)[usize(k)] = v;
        k++;
    }
    buf.release(&mut b);
}
public extern "C" geometry.Point quasar_NSPointFromString(u64 s) {
    f64[4] v = {0.0, 0.0, 0.0, 0.0};
    numbers(s, &mut v, 2);
    return geometry.Point{v[0], v[1]};
}
public extern "C" geometry.Size quasar_NSSizeFromString(u64 s) {
    f64[4] v = {0.0, 0.0, 0.0, 0.0};
    numbers(s, &mut v, 2);
    return geometry.Size{v[0], v[1]};
}
public extern "C" geometry.Rect quasar_NSRectFromString(u64 s) {
    f64[4] v = {0.0, 0.0, 0.0, 0.0};
    numbers(s, &mut v, 4);
    return geometry.Rect{geometry.Point{v[0], v[1]}, geometry.Size{v[2], v[3]}};
}

// ---- exports ----------------------------------------------------------------------------

static f64[4] ZERO = {0.0, 0.0, 0.0, 0.0};

public constexpr u32 COUNT = 24;
public str<'static> symbol_name(u32 i) {
    switch (i) {
        case 0: return "_NSEqualRects";
        case 1: return "_NSEqualPoints";
        case 2: return "_NSEqualSizes";
        case 3: return "_NSIsEmptyRect";
        case 4: return "_NSInsetRect";
        case 5: return "_NSOffsetRect";
        case 6: return "_NSIntersectionRect";
        case 7: return "_NSUnionRect";
        case 8: return "_NSIntegralRect";
        case 9: return "_NSMouseInRect";
        case 10: return "_NSPointInRect";
        case 11: return "_NSContainsRect";
        case 12: return "_NSIntersectsRect";
        case 13: return "_NSDivideRect";
        case 14: return "_NSStringFromPoint";
        case 15: return "_NSStringFromSize";
        case 16: return "_NSStringFromRect";
        case 17: return "_NSPointFromString";
        case 18: return "_NSSizeFromString";
        case 19: return "_NSRectFromString";
        case 20: return "_NSZeroPoint";
        case 21: return "_NSZeroSize";
        case 22: return "_NSZeroRect";
        default: return "_NSZeroEdgeInsets";
    }
}
u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_NSEqualRects);
        case 1: return base.fn_addr(quasar_NSEqualPoints);
        case 2: return base.fn_addr(quasar_NSEqualSizes);
        case 3: return base.fn_addr(quasar_NSIsEmptyRect);
        case 4: return base.fn_addr(quasar_NSInsetRect);
        case 5: return base.fn_addr(quasar_NSOffsetRect);
        case 6: return base.fn_addr(quasar_NSIntersectionRect);
        case 7: return base.fn_addr(quasar_NSUnionRect);
        case 8: return base.fn_addr(quasar_NSIntegralRect);
        case 9: return base.fn_addr(quasar_NSMouseInRect);
        case 10: return base.fn_addr(quasar_NSPointInRect);
        case 11: return base.fn_addr(quasar_NSContainsRect);
        case 12: return base.fn_addr(quasar_NSIntersectsRect);
        case 13: return base.fn_addr(quasar_NSDivideRect);
        case 14: return base.fn_addr(quasar_NSStringFromPoint);
        case 15: return base.fn_addr(quasar_NSStringFromSize);
        case 16: return base.fn_addr(quasar_NSStringFromRect);
        case 17: return base.fn_addr(quasar_NSPointFromString);
        case 18: return base.fn_addr(quasar_NSSizeFromString);
        case 19: return base.fn_addr(quasar_NSRectFromString);
        default: unsafe { return u64(addr(&ZERO[0])); }
    }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_name(i), n)) return some(address(i));
    }
    return none;
}
public bool is_data(str n) { return base.same(n, "_NSZeroPoint") || base.same(n, "_NSZeroSize") || base.same(n, "_NSZeroRect") || base.same(n, "_NSZeroEdgeInsets"); }
