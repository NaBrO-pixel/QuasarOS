// emulator.graphics.bitmap: CoreGraphics colour spaces and bitmap
// contexts, drawn in software (docs/FRAMEWORKS.md §6).
//
// Supported bitmaps (others make CGBitmapContextCreate return NULL with a
// message, as CoreGraphics does for an unsupported combination):
// - DeviceRGB, 8 bits per component, 32 bits per pixel, with
//   kCGImageAlphaPremultipliedLast/First or NoneSkipLast/First, in
//   big-endian (default) or 32-bit little-endian byte order;
// - DeviceGray, 8 bits per component, no alpha.
// NULL data makes the context allocate (zeroed) memory, freed with it;
// bytesPerRow 0 is computed.
//
// Drawing: CGContextFillRect, FillRects, FillEllipseInRect and ClearRect,
// with a fill colour (RGB or gray with alpha), a global alpha, the
// current transformation (translate, scale, rotate, concat) and a saved
// graphics state stack. The origin is the bottom-left corner, as in every
// CoreGraphics context: memory row 0 is the top of the image.
//
// Differences: no antialiasing (a pixel is covered when its centre is
// inside the shape: edges on pixel boundaries match CoreGraphics, others
// may differ by a pixel); colours are not colour-managed (an RGB colour in
// a gray context uses the 0.299/0.587/0.114 luma weights); blending is
// source-over with values rounded to the nearest 8-bit step, so partly
// transparent results may differ from CoreGraphics by one step.
@mode(controlled) module emulator.graphics.bitmap;
import emulator.core.log;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;

extern "C" {
    f64 floor(f64 x);
    f64 ceil(f64 x);
}

// ---- colour spaces ---------------------------------------------------------------------

constexpr usize SPACE_SIZE = 24;
public constexpr u64 MODEL_GRAY = 0;
public constexpr u64 MODEL_RGB = 1;

u64 space_model(u64 s) { return base.load64(s + 16); }

u64 make_space(u64 model) {
    u64 s = base.create(base.TYPE_COLORSPACE, SPACE_SIZE, 0);
    base.store64(s + 16, model);
    return s;
}

bool is_space(u64 s) { return base.type_of(s) == base.TYPE_COLORSPACE; }

extern "C" u64 quasar_CGColorSpaceCreateDeviceRGB() { return make_space(MODEL_RGB); }
extern "C" u64 quasar_CGColorSpaceCreateDeviceGray() { return make_space(MODEL_GRAY); }
extern "C" u64 quasar_CGColorSpaceGetTypeID() { return base.TYPE_COLORSPACE; }

extern "C" u64 quasar_CGColorSpaceRetain(u64 s) {
    if (s != 0) base.retain(s);
    return s;
}

extern "C" void quasar_CGColorSpaceRelease(u64 s) {
    if (s != 0) object.release(s);
}

extern "C" i64 quasar_CGColorSpaceGetModel(u64 s) {
    if (!is_space(s)) return -1;   // kCGColorSpaceModelUnknown
    return i64(space_model(s));
}

extern "C" u64 quasar_CGColorSpaceGetNumberOfComponents(u64 s) {
    if (!is_space(s)) return 0;
    return space_model(s) == MODEL_RGB ? 3 : 1;
}

// ---- contexts ------------------------------------------------------------------------------

// Offsets in a context object.
constexpr u64 DATA = 16;
constexpr u64 OWNS = 24;
constexpr u64 WIDTH = 32;
constexpr u64 HEIGHT = 40;
constexpr u64 BPC = 48;
constexpr u64 ROW = 56;
constexpr u64 SPACE = 64;
constexpr u64 INFO = 72;
constexpr u64 R_AT = 80;     // byte offsets of the channels in a pixel
constexpr u64 G_AT = 88;
constexpr u64 B_AT = 96;
constexpr u64 A_AT = 104;    // 0xff: no alpha channel
constexpr u64 PIXEL = 112;   // bytes per pixel
constexpr u64 GRAY = 120;
constexpr u64 FILL = 128;    // r, g, b, a (doubles)
constexpr u64 CTM = 160;     // a, b, c, d, tx, ty
constexpr u64 ALPHA = 208;
constexpr u64 STACK = 216;
constexpr u64 DEPTH = 224;
constexpr usize CONTEXT_SIZE = 232;
constexpr u64 STATE = 88;    // CTM, fill and alpha: 11 doubles

constexpr u32 ALPHA_NONE = 0;
constexpr u32 ALPHA_PREMULTIPLIED_LAST = 1;
constexpr u32 ALPHA_PREMULTIPLIED_FIRST = 2;
constexpr u32 ALPHA_NONE_SKIP_LAST = 5;
constexpr u32 ALPHA_NONE_SKIP_FIRST = 6;
constexpr u32 ALPHA_MASK = 0x1f;
constexpr u32 ORDER_MASK = 0x7000;
constexpr u32 ORDER_32_LITTLE = 0x2000;
constexpr u32 ORDER_32_BIG = 0x4000;

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
u64 get(u64 c, u64 off) { return base.load64(c + off); }

bool is_context(u64 c) { return base.type_of(c) == base.TYPE_CONTEXT; }

void refuse(str why) {
    log.warn("CGBitmapContextCreate: unsupported parameter combination: {} (docs/FRAMEWORKS.md §6)", why);
}

extern "C" u64 quasar_CGBitmapContextCreate(u64 data, u64 width, u64 height, u64 bpc, u64 row, u64 space, u32 info) {
    if (width == 0 || height == 0 || width > 0x100000 || height > 0x100000) {
        refuse("width or height is 0 or too large");
        return 0;
    }
    if (!is_space(space)) {
        refuse("no supported colour space");
        return 0;
    }
    if (bpc != 8) {
        refuse("only 8 bits per component are supported");
        return 0;
    }
    u32 alpha = info & ALPHA_MASK;
    u32 order = info & ORDER_MASK;
    bool gray = space_model(space) == MODEL_GRAY;
    u64 r = 0;
    u64 g = 0;
    u64 b = 0;
    u64 a = 0xff;
    u64 bpp = 4;
    if (gray) {
        if (alpha != ALPHA_NONE || order != 0) {
            refuse("a gray bitmap must have no alpha and the default byte order");
            return 0;
        }
        bpp = 1;
    } else {
        // Channel order in a big-endian 32-bit pixel.
        if (alpha == ALPHA_PREMULTIPLIED_LAST || alpha == ALPHA_NONE_SKIP_LAST) {
            r = 0; g = 1; b = 2; a = 3;
        } else if (alpha == ALPHA_PREMULTIPLIED_FIRST || alpha == ALPHA_NONE_SKIP_FIRST) {
            a = 0; r = 1; g = 2; b = 3;
        } else {
            refuse("RGB needs premultiplied or skipped alpha, first or last");
            return 0;
        }
        if (order == ORDER_32_LITTLE) {
            r = 3 - r; g = 3 - g; b = 3 - b; a = 3 - a;
        } else if (order != 0 && order != ORDER_32_BIG) {
            refuse("only 32-bit big- or little-endian byte orders are supported for RGB");
            return 0;
        }
        if (alpha == ALPHA_NONE_SKIP_LAST || alpha == ALPHA_NONE_SKIP_FIRST) a = 0xff;
    }
    if (row == 0) row = width * bpp;
    if (row < width * bpp) {
        refuse("bytesPerRow is smaller than width * bytes per pixel");
        return 0;
    }
    u64 c = base.create(base.TYPE_CONTEXT, CONTEXT_SIZE, 0);
    if (data == 0) {
        data = base.mem_zalloc(usize(row * height));
        base.store64(c + OWNS, 1);
    }
    base.store64(c + DATA, data);
    base.store64(c + WIDTH, width);
    base.store64(c + HEIGHT, height);
    base.store64(c + BPC, bpc);
    base.store64(c + ROW, row);
    base.retain(space);
    base.store64(c + SPACE, space);
    base.store64(c + INFO, u64(info));
    base.store64(c + R_AT, r);
    base.store64(c + G_AT, g);
    base.store64(c + B_AT, b);
    base.store64(c + A_AT, a);
    base.store64(c + PIXEL, bpp);
    base.store64(c + GRAY, gray ? 1 : 0);
    setf(c, FILL + 24, 1.0);   // opaque black
    setf(c, CTM, 1.0);
    setf(c, CTM + 24, 1.0);
    setf(c, ALPHA, 1.0);
    return c;
}

u64 ctx(u64 c, str what) {
    if (!is_context(c)) base.fatal_in(what, "the argument is not a bitmap context");
    return c;
}

extern "C" u64 quasar_CGBitmapContextGetData(u64 c) { return is_context(c) ? get(c, DATA) : 0; }
extern "C" u64 quasar_CGBitmapContextGetWidth(u64 c) { return is_context(c) ? get(c, WIDTH) : 0; }
extern "C" u64 quasar_CGBitmapContextGetHeight(u64 c) { return is_context(c) ? get(c, HEIGHT) : 0; }
extern "C" u64 quasar_CGBitmapContextGetBytesPerRow(u64 c) { return is_context(c) ? get(c, ROW) : 0; }
extern "C" u64 quasar_CGBitmapContextGetBitsPerComponent(u64 c) { return is_context(c) ? get(c, BPC) : 0; }
extern "C" u64 quasar_CGBitmapContextGetBitsPerPixel(u64 c) { return is_context(c) ? get(c, PIXEL) * 8 : 0; }
extern "C" u32 quasar_CGBitmapContextGetBitmapInfo(u64 c) { return is_context(c) ? u32(get(c, INFO)) : 0; }
extern "C" u32 quasar_CGBitmapContextGetAlphaInfo(u64 c) { return is_context(c) ? u32(get(c, INFO)) & ALPHA_MASK : 0; }
extern "C" u64 quasar_CGBitmapContextGetColorSpace(u64 c) { return is_context(c) ? get(c, SPACE) : 0; }
extern "C" u64 quasar_CGContextGetTypeID() { return base.TYPE_CONTEXT; }

extern "C" u64 quasar_CGContextRetain(u64 c) {
    if (c != 0) base.retain(c);
    return c;
}

extern "C" void quasar_CGContextRelease(u64 c) {
    if (c != 0) object.release(c);
}

f64 clamp01(f64 v) { return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : (v != v ? 0.0 : v)); }

extern "C" void quasar_CGContextSetRGBFillColor(u64 c, f64 r, f64 g, f64 b, f64 a) {
    ctx(c, "CGContextSetRGBFillColor");
    setf(c, FILL, clamp01(r));
    setf(c, FILL + 8, clamp01(g));
    setf(c, FILL + 16, clamp01(b));
    setf(c, FILL + 24, clamp01(a));
}

extern "C" void quasar_CGContextSetGrayFillColor(u64 c, f64 gray, f64 a) {
    ctx(c, "CGContextSetGrayFillColor");
    f64 v = clamp01(gray);
    setf(c, FILL, v);
    setf(c, FILL + 8, v);
    setf(c, FILL + 16, v);
    setf(c, FILL + 24, clamp01(a));
}

extern "C" void quasar_CGContextSetAlpha(u64 c, f64 a) {
    ctx(c, "CGContextSetAlpha");
    setf(c, ALPHA, clamp01(a));
}

// Antialiasing is never used; these record nothing.
extern "C" void quasar_CGContextSetShouldAntialias(u64 c, u64 on) { ctx(c, "CGContextSetShouldAntialias"); }
extern "C" void quasar_CGContextSetAllowsAntialiasing(u64 c, u64 on) { ctx(c, "CGContextSetAllowsAntialiasing"); }

// ---- transformation and state -------------------------------------------------------------

public geometry.Affine ctm(u64 c) {
    return geometry.Affine{getf(c, CTM), getf(c, CTM + 8), getf(c, CTM + 16), getf(c, CTM + 24), getf(c, CTM + 32), getf(c, CTM + 40)};
}

void set_ctm(u64 c, geometry.Affine t) {
    setf(c, CTM, t.a);
    setf(c, CTM + 8, t.b);
    setf(c, CTM + 16, t.c);
    setf(c, CTM + 24, t.d);
    setf(c, CTM + 32, t.tx);
    setf(c, CTM + 40, t.ty);
}

extern "C" geometry.Affine quasar_CGContextGetCTM(u64 c) {
    ctx(c, "CGContextGetCTM");
    return ctm(c);
}

extern "C" void quasar_CGContextConcatCTM(u64 c, geometry.Affine t) {
    ctx(c, "CGContextConcatCTM");
    set_ctm(c, geometry.concat(t, ctm(c)));
}

extern "C" void quasar_CGContextTranslateCTM(u64 c, f64 tx, f64 ty) {
    ctx(c, "CGContextTranslateCTM");
    set_ctm(c, geometry.concat(geometry.Affine{1.0, 0.0, 0.0, 1.0, tx, ty}, ctm(c)));
}

extern "C" void quasar_CGContextScaleCTM(u64 c, f64 sx, f64 sy) {
    ctx(c, "CGContextScaleCTM");
    set_ctm(c, geometry.concat(geometry.Affine{sx, 0.0, 0.0, sy, 0.0, 0.0}, ctm(c)));
}

extern "C" void quasar_CGContextRotateCTM(u64 c, f64 angle) {
    ctx(c, "CGContextRotateCTM");
    set_ctm(c, geometry.concat(geometry.rotation(angle), ctm(c)));
}

extern "C" void quasar_CGContextSaveGState(u64 c) {
    ctx(c, "CGContextSaveGState");
    u64 depth = get(c, DEPTH);
    base.store64(c + STACK, base.mem_grow(get(c, STACK), usize((depth + 1) * STATE)));
    u64 at = get(c, STACK) + depth * STATE;
    for (u64 i = 0; i < 6; i++) base.store64(at + i * 8, base.load64(c + CTM + i * 8));
    for (u64 i = 0; i < 4; i++) base.store64(at + 48 + i * 8, base.load64(c + FILL + i * 8));
    base.store64(at + 80, base.load64(c + ALPHA));
    base.store64(c + DEPTH, depth + 1);
}

extern "C" void quasar_CGContextRestoreGState(u64 c) {
    ctx(c, "CGContextRestoreGState");
    u64 depth = get(c, DEPTH);
    if (depth == 0) return;   // CoreGraphics ignores an unbalanced restore too
    u64 at = get(c, STACK) + (depth - 1) * STATE;
    for (u64 i = 0; i < 6; i++) base.store64(c + CTM + i * 8, base.load64(at + i * 8));
    for (u64 i = 0; i < 4; i++) base.store64(c + FILL + i * 8, base.load64(at + 48 + i * 8));
    base.store64(c + ALPHA, base.load64(at + 80));
    base.store64(c + DEPTH, depth - 1);
}

// ---- drawing --------------------------------------------------------------------------------

u8 to_byte(f64 v) {
    f64 x = v * 255.0 + 0.5;
    if (x <= 0.0) return 0;
    if (x >= 255.0) return 255;
    return u8(u64(x));
}

f64 from_byte(u8 b) { return f64(b) / 255.0; }

// Blends the fill colour into pixel (col, row), or clears it.
void paint(u64 c, u64 col, u64 row, bool clear) {
    u64 p = get(c, DATA) + row * get(c, ROW) + col * get(c, PIXEL);
    u64 bpp = get(c, PIXEL);
    if (clear) {
        for (u64 i = 0; i < bpp; i++) base.store8(p + i, 0);
        return;
    }
    f64 sa = getf(c, FILL + 24) * getf(c, ALPHA);
    f64 r = getf(c, FILL) * sa;
    f64 g = getf(c, FILL + 8) * sa;
    f64 b = getf(c, FILL + 16) * sa;
    if (get(c, GRAY) != 0) {
        // A gray colour is used as it is; an RGB one through the luma weights.
        f64 y = (r == g && g == b) ? r : 0.299 * r + 0.587 * g + 0.114 * b;
        base.store8(p, to_byte(y + from_byte(base.load8(p)) * (1.0 - sa)));
        return;
    }
    u64 ra = p + get(c, R_AT);
    u64 ga = p + get(c, G_AT);
    u64 ba = p + get(c, B_AT);
    base.store8(ra, to_byte(r + from_byte(base.load8(ra)) * (1.0 - sa)));
    base.store8(ga, to_byte(g + from_byte(base.load8(ga)) * (1.0 - sa)));
    base.store8(ba, to_byte(b + from_byte(base.load8(ba)) * (1.0 - sa)));
    u64 at = get(c, A_AT);
    if (at != 0xff) {
        base.store8(p + at, to_byte(sa + from_byte(base.load8(p + at)) * (1.0 - sa)));
    }
}

// Paints every pixel whose centre, taken back to user space by the
// inverse CTM, is inside rect r (ellipse: inside the ellipse inscribed in
// it); the half-open rule of CGRectContainsPoint decides the edges.
void fill(u64 c, geometry.Rect rect, bool ellipse, bool clear) {
    if (geometry.is_null(rect)) return;
    geometry.Rect r = geometry.standardize(rect);
    if (r.size.width == 0.0 || r.size.height == 0.0) return;
    geometry.Affine t = ctm(c);
    geometry.Affine inv = geometry.identity();
    if (geometry.invert(t) is some(i)) { inv = i; } else { return; }
    geometry.Rect dev = geometry.apply_rect(r, t);
    f64 w = f64(get(c, WIDTH));
    f64 h = f64(get(c, HEIGHT));
    f64 x1 = 0.0;
    f64 x2 = 0.0;
    f64 y1 = 0.0;
    f64 y2 = 0.0;
    unsafe {
        x1 = floor(geometry.min_x(dev));
        x2 = ceil(geometry.max_x(dev));
        y1 = floor(geometry.min_y(dev));
        y2 = ceil(geometry.max_y(dev));
    }
    if (x1 < 0.0) x1 = 0.0;
    if (y1 < 0.0) y1 = 0.0;
    if (x2 > w) x2 = w;
    if (y2 > h) y2 = h;
    if (x2 <= x1 || y2 <= y1) return;
    f64 cx = r.origin.x + r.size.width / 2.0;
    f64 cy = r.origin.y + r.size.height / 2.0;
    f64 rx = r.size.width / 2.0;
    f64 ry = r.size.height / 2.0;
    u64 height = get(c, HEIGHT);
    for (u64 dy = u64(y1); dy < u64(y2); dy++) {
        for (u64 dx = u64(x1); dx < u64(x2); dx++) {
            geometry.Point u = geometry.apply(geometry.Point{f64(dx) + 0.5, f64(dy) + 0.5}, inv);
            bool inside = false;
            if (ellipse) {
                f64 ex = (u.x - cx) / rx;
                f64 ey = (u.y - cy) / ry;
                inside = ex * ex + ey * ey < 1.0;
            } else {
                inside = u.x >= r.origin.x && u.x < r.origin.x + r.size.width && u.y >= r.origin.y && u.y < r.origin.y + r.size.height;
            }
            if (inside) paint(c, dx, height - 1 - dy, clear);
        }
    }
}

extern "C" void quasar_CGContextFillRect(u64 c, geometry.Rect r) { fill(ctx(c, "CGContextFillRect"), r, false, false); }
extern "C" void quasar_CGContextClearRect(u64 c, geometry.Rect r) { fill(ctx(c, "CGContextClearRect"), r, false, true); }
extern "C" void quasar_CGContextFillEllipseInRect(u64 c, geometry.Rect r) { fill(ctx(c, "CGContextFillEllipseInRect"), r, true, false); }

extern "C" void quasar_CGContextFillRects(u64 c, u64 rects, u64 n) {
    ctx(c, "CGContextFillRects");
    for (u64 i = 0; i < n; i++) {
        u64 p = rects + i * 32;
        geometry.Rect r = geometry.Rect{
            geometry.Point{bitcast::<f64>(base.load64(p)), bitcast::<f64>(base.load64(p + 8))},
            geometry.Size{bitcast::<f64>(base.load64(p + 16)), bitcast::<f64>(base.load64(p + 24))}
        };
        fill(c, r, false, false);
    }
}

// ---- registered operations ------------------------------------------------------------------

extern "C" void quasar_cg_context_finalize(u64 c) {
    if (get(c, OWNS) != 0) base.mem_free(get(c, DATA));
    base.mem_free(get(c, STACK));
    object.release(get(c, SPACE));
}

public void init() {
    base.register(base.TYPE_COLORSPACE, "CGColorSpace", 0, 0, 0, 0);
    base.register(base.TYPE_CONTEXT, "CGContext", base.fn_addr(quasar_cg_context_finalize), 0, 0, 0);
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 36;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CGColorSpaceCreateDeviceRGB";
        case 1: return "_CGColorSpaceCreateDeviceGray";
        case 2: return "_CGColorSpaceGetTypeID";
        case 3: return "_CGColorSpaceRetain";
        case 4: return "_CGColorSpaceRelease";
        case 5: return "_CGColorSpaceGetModel";
        case 6: return "_CGColorSpaceGetNumberOfComponents";
        case 7: return "_CGBitmapContextCreate";
        case 8: return "_CGBitmapContextGetData";
        case 9: return "_CGBitmapContextGetWidth";
        case 10: return "_CGBitmapContextGetHeight";
        case 11: return "_CGBitmapContextGetBytesPerRow";
        case 12: return "_CGBitmapContextGetBitsPerComponent";
        case 13: return "_CGBitmapContextGetBitsPerPixel";
        case 14: return "_CGBitmapContextGetBitmapInfo";
        case 15: return "_CGBitmapContextGetAlphaInfo";
        case 16: return "_CGBitmapContextGetColorSpace";
        case 17: return "_CGContextGetTypeID";
        case 18: return "_CGContextRetain";
        case 19: return "_CGContextRelease";
        case 20: return "_CGContextSetRGBFillColor";
        case 21: return "_CGContextSetGrayFillColor";
        case 22: return "_CGContextSetAlpha";
        case 23: return "_CGContextSetShouldAntialias";
        case 24: return "_CGContextSetAllowsAntialiasing";
        case 25: return "_CGContextGetCTM";
        case 26: return "_CGContextConcatCTM";
        case 27: return "_CGContextTranslateCTM";
        case 28: return "_CGContextScaleCTM";
        case 29: return "_CGContextRotateCTM";
        case 30: return "_CGContextSaveGState";
        case 31: return "_CGContextRestoreGState";
        case 32: return "_CGContextFillRect";
        case 33: return "_CGContextFillRects";
        case 34: return "_CGContextClearRect";
        case 35: return "_CGContextFillEllipseInRect";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CGColorSpaceCreateDeviceRGB);
        case 1: return base.fn_addr(quasar_CGColorSpaceCreateDeviceGray);
        case 2: return base.fn_addr(quasar_CGColorSpaceGetTypeID);
        case 3: return base.fn_addr(quasar_CGColorSpaceRetain);
        case 4: return base.fn_addr(quasar_CGColorSpaceRelease);
        case 5: return base.fn_addr(quasar_CGColorSpaceGetModel);
        case 6: return base.fn_addr(quasar_CGColorSpaceGetNumberOfComponents);
        case 7: return base.fn_addr(quasar_CGBitmapContextCreate);
        case 8: return base.fn_addr(quasar_CGBitmapContextGetData);
        case 9: return base.fn_addr(quasar_CGBitmapContextGetWidth);
        case 10: return base.fn_addr(quasar_CGBitmapContextGetHeight);
        case 11: return base.fn_addr(quasar_CGBitmapContextGetBytesPerRow);
        case 12: return base.fn_addr(quasar_CGBitmapContextGetBitsPerComponent);
        case 13: return base.fn_addr(quasar_CGBitmapContextGetBitsPerPixel);
        case 14: return base.fn_addr(quasar_CGBitmapContextGetBitmapInfo);
        case 15: return base.fn_addr(quasar_CGBitmapContextGetAlphaInfo);
        case 16: return base.fn_addr(quasar_CGBitmapContextGetColorSpace);
        case 17: return base.fn_addr(quasar_CGContextGetTypeID);
        case 18: return base.fn_addr(quasar_CGContextRetain);
        case 19: return base.fn_addr(quasar_CGContextRelease);
        case 20: return base.fn_addr(quasar_CGContextSetRGBFillColor);
        case 21: return base.fn_addr(quasar_CGContextSetGrayFillColor);
        case 22: return base.fn_addr(quasar_CGContextSetAlpha);
        case 23: return base.fn_addr(quasar_CGContextSetShouldAntialias);
        case 24: return base.fn_addr(quasar_CGContextSetAllowsAntialiasing);
        case 25: return base.fn_addr(quasar_CGContextGetCTM);
        case 26: return base.fn_addr(quasar_CGContextConcatCTM);
        case 27: return base.fn_addr(quasar_CGContextTranslateCTM);
        case 28: return base.fn_addr(quasar_CGContextScaleCTM);
        case 29: return base.fn_addr(quasar_CGContextRotateCTM);
        case 30: return base.fn_addr(quasar_CGContextSaveGState);
        case 31: return base.fn_addr(quasar_CGContextRestoreGState);
        case 32: return base.fn_addr(quasar_CGContextFillRect);
        case 33: return base.fn_addr(quasar_CGContextFillRects);
        case 34: return base.fn_addr(quasar_CGContextClearRect);
        case 35: return base.fn_addr(quasar_CGContextFillEllipseInRect);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
