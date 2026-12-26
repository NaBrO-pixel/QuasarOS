// emulator.graphics.bitmap: CoreGraphics bitmap contexts and drawing
// (docs/FRAMEWORKS.md §6, docs/APPKIT.md A2).
//
// Supported bitmaps (others make CGBitmapContextCreate return NULL with a
// message, as CoreGraphics does for an unsupported combination):
// - RGB, 8 bits per component, 32 bits per pixel, with
//   kCGImageAlphaPremultipliedLast/First or NoneSkipLast/First, in
//   big-endian (default) or 32-bit little-endian byte order;
// - gray, 8 bits per component, no alpha.
// NULL data makes the context allocate (zeroed) memory, freed with it;
// bytesPerRow 0 is computed.
//
// Rasterizing is cairo's (graphics/cairo.nc, AD-2), loaded when the first
// context is made; without cairo CGBitmapContextCreate returns NULL and
// says why. A bitmap in cairo's own layout (premultiplied or skipped alpha
// first, 32-bit little-endian: what macOS calls kCGBitmapByteOrder32Host
// on x86-64) is drawn in place; any other through a cairo image of the
// context's own, copied in and out around each drawing call, so a program
// may change the bitmap's bytes between calls in either case.
//
// The graphics state (saved and restored as a whole): the CTM, fill and
// stroke colours and their colour spaces' models, the global alpha,
// antialiasing (on by default), line width, cap, join, miter limit, dash,
// flatness, and the clip: a chain of paths shared between saved states,
// each intersected with those before it. The current path is not part of
// the state; it is kept in the base space (the CTM applied as points are
// added, as in CoreGraphics) and drawing or clipping with it empties it.
//
// The origin is the bottom-left corner, as in every CoreGraphics context:
// memory row 0 is the top of the image.
//
// Differences: with antialiasing off a pixel is covered when its centre
// is inside the shape; antialiased edges are cairo's coverage, not
// CoreGraphics's; colours are not colour-managed (an RGB colour in a gray
// context uses the 0.299/0.587/0.114 luma weights); partly transparent
// colours are reduced to 8 bits before blending (pixman), so results may
// differ from CoreGraphics by one step; a line width of 0 draws lines one
// device pixel wide; a radial gradient extended on one side only is
// clipped to the end circle (before) or outside the start circle (after),
// exact when one circle contains the other.
@mode(controlled) module emulator.graphics.bitmap;
import emulator.core.log;
import emulator.graphics.cairo;
import emulator.graphics.color;
import emulator.graphics.geometry;
import emulator.graphics.image;
import emulator.graphics.path;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;

extern "C" {
    f64 sqrt(f64 x);
    f64 fabs(f64 x);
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
constexpr u64 SURF = 128;    // the cairo image surface drawn on
constexpr u64 SHADOWED = 136;   // 1: the surface is the context's own copy
constexpr u64 PATH = 144;    // the current path (a CGPath, base space)
constexpr u64 STACK = 152;   // saved states
constexpr u64 DEPTH = 160;
constexpr u64 GS = 168;      // the graphics state

// Offsets in the graphics state.
constexpr u64 G_CTM = 0;     // a, b, c, d, tx, ty
constexpr u64 G_FILL = 48;   // r, g, b, a
constexpr u64 G_STROKE = 80;
constexpr u64 G_ALPHA = 112;
constexpr u64 G_AA = 120;
constexpr u64 G_WIDTH = 128;
constexpr u64 G_CAP = 136;
constexpr u64 G_JOIN = 144;
constexpr u64 G_MITER = 152;
constexpr u64 G_FLAT = 160;  // 0: cairo's default tolerance
constexpr u64 G_DASH = 168;  // 0, or memory: count, phase, lengths (owned)
constexpr u64 G_CLIP = 176;  // 0, or a clip node (counted)
constexpr u64 G_FILL_MODEL = 184;
constexpr u64 G_STROKE_MODEL = 192;
constexpr u64 G_BLEND = 200;
constexpr u64 G_SHADOW = 208;   // dx, dy, blur, r, g, b, a, on (A2d)
constexpr u64 G_INTERP = 272;
constexpr u64 GS_SIZE = 280;
// After the graphics state: effects in progress.
constexpr u64 TMP = 448;     // while a shadowed operation draws: its own surface
constexpr u64 MAIN_CR = 456; // ... and the cairo context on the context's surface
constexpr u64 LAYERS = 464;  // transparency layers: memory of LAYER_SIZE records
constexpr u64 NLAYERS = 472;
constexpr u64 LAYER_SIZE = 16;   // the surface and SHADOWED from before the layer
constexpr u64 TEXT_MATRIX = 480;   // a, b, c, d, tx, ty: tx, ty are the text position
constexpr u64 TEXT_MODE = 528;
constexpr usize CONTEXT_SIZE = 536;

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
f64 gsf(u64 c, u64 off) { return getf(c, GS + off); }
void set_gsf(u64 c, u64 off, f64 v) { setf(c, GS + off, v); }
u64 gsw(u64 c, u64 off) { return base.load64(c + GS + off); }
void set_gsw(u64 c, u64 off, u64 v) { base.store64(c + GS + off, v); }

public bool is_context(u64 c) { return base.type_of(c) == base.TYPE_CONTEXT; }
// The cairo surface a bitmap context draws on (its pixels as cairo's
// ARGB32), for the window system to paint (cocoa/gtkwin.nc), or 0.
public u64 surface(u64 c) { return is_context(c) ? base.load64(c + SURF) : 0; }

void refuse(str why) {
    log.warn("CGBitmapContextCreate: unsupported parameter combination: {} (docs/FRAMEWORKS.md §6)", why);
}

void initial_state(u64 c, u64 model) {
    set_gsf(c, G_CTM, 1.0);
    set_gsf(c, G_CTM + 24, 1.0);
    set_gsf(c, G_FILL + 24, 1.0);     // opaque black
    set_gsf(c, G_STROKE + 24, 1.0);
    set_gsf(c, G_ALPHA, 1.0);
    set_gsw(c, G_AA, 1);
    set_gsf(c, G_WIDTH, 1.0);
    set_gsf(c, G_MITER, 10.0);
    set_gsw(c, G_FILL_MODEL, model);
    set_gsw(c, G_STROKE_MODEL, model);
    set_gsw(c, G_INTERP, 0);           // kCGInterpolationDefault
}

public extern "C" u64 quasar_CGBitmapContextCreate(u64 data, u64 width, u64 height, u64 bpc, u64 row, u64 space, u32 info) {
    if (width == 0 || height == 0 || width > 0x100000 || height > 0x100000) {
        refuse("width or height is 0 or too large");
        return 0;
    }
    if (!color.is_space(space) || color.space_model(space) == color.MODEL_CMYK) {
        refuse("no supported colour space");
        return 0;
    }
    if (bpc != 8) {
        refuse("only 8 bits per component are supported");
        return 0;
    }
    u32 alpha = info & ALPHA_MASK;
    u32 order = info & ORDER_MASK;
    bool gray = color.space_model(space) == color.MODEL_GRAY;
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
    if (!cairo.available()) {
        log.warn("CGBitmapContextCreate: {}", cairo.why());
        return 0;
    }
    u64 c = base.create(base.TYPE_CONTEXT, CONTEXT_SIZE, 0);
    if (data == 0) {
        data = base.mem_zalloc(usize(row * height));
        base.store64(c + OWNS, 1);
    }
    // cairo's own layouts are drawn in place; others through a copy.
    u64 surf = 0;
    if (!gray && order == ORDER_32_LITTLE && row % 4 == 0) {
        if (alpha == ALPHA_PREMULTIPLIED_FIRST) surf = cairo.surface_for_data(data, cairo.FORMAT_ARGB32, width, height, row);
        if (alpha == ALPHA_NONE_SKIP_FIRST) surf = cairo.surface_for_data(data, cairo.FORMAT_RGB24, width, height, row);
    }
    if (surf == 0) {
        surf = cairo.image_surface(cairo.FORMAT_ARGB32, width, height);
        base.store64(c + SHADOWED, 1);
    }
    if (surf == 0) {
        // Too large for cairo (or out of memory): nothing to draw on.
        if (get(c, OWNS) != 0) base.mem_free(data);
        base.store64(c + OWNS, 0);
        base.free_object(c);
        refuse("cairo cannot make an image this large");
        return 0;
    }
    base.store64(c + SURF, surf);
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
    base.store64(c + PATH, path.make());
    initial_state(c, gray ? color.MODEL_GRAY : color.MODEL_RGB);
    setf(c, TEXT_MATRIX, 1.0);
    setf(c, TEXT_MATRIX + 24, 1.0);
    return c;
}


u64 ctx(u64 c, str what) {
    if (!is_context(c)) base.fatal_in(what, "the argument is not a bitmap context");
    return c;
}

public extern "C" u64 quasar_CGBitmapContextGetData(u64 c) { return is_context(c) ? get(c, DATA) : 0; }
public extern "C" u64 quasar_CGBitmapContextGetWidth(u64 c) { return is_context(c) ? get(c, WIDTH) : 0; }
public extern "C" u64 quasar_CGBitmapContextGetHeight(u64 c) { return is_context(c) ? get(c, HEIGHT) : 0; }
public extern "C" u64 quasar_CGBitmapContextGetBytesPerRow(u64 c) { return is_context(c) ? get(c, ROW) : 0; }
public extern "C" u64 quasar_CGBitmapContextGetBitsPerComponent(u64 c) { return is_context(c) ? get(c, BPC) : 0; }
public extern "C" u64 quasar_CGBitmapContextGetBitsPerPixel(u64 c) { return is_context(c) ? get(c, PIXEL) * 8 : 0; }
public extern "C" u32 quasar_CGBitmapContextGetBitmapInfo(u64 c) { return is_context(c) ? u32(get(c, INFO)) : 0; }
public extern "C" u32 quasar_CGBitmapContextGetAlphaInfo(u64 c) { return is_context(c) ? u32(get(c, INFO)) & ALPHA_MASK : 0; }
public extern "C" u64 quasar_CGBitmapContextGetColorSpace(u64 c) { return is_context(c) ? get(c, SPACE) : 0; }
public extern "C" u64 quasar_CGContextGetTypeID() { return base.TYPE_CONTEXT; }

public extern "C" u64 quasar_CGContextRetain(u64 c) {
    if (c != 0) base.retain(c);
    return c;
}

public extern "C" void quasar_CGContextRelease(u64 c) {
    if (c != 0) object.release(c);
}

// ---- colours --------------------------------------------------------------------------------

// Sets the colour at off (G_FILL or G_STROKE) from components in a model.
void set_color(u64 c, u64 off, u64 model, u64 comps) {
    f64[4] rgba = {0.0, 0.0, 0.0, 0.0};
    color.to_rgba(model, comps, &mut rgba);
    for (u64 i = 0; i < 4; i++) set_gsf(c, off + i * 8, rgba[usize(i)]);
    set_gsw(c, off == G_FILL ? G_FILL_MODEL : G_STROKE_MODEL, model);
}

void set5(u64 c, u64 off, u64 model, f64 a, f64 b, f64 d, f64 e, f64 f) {
    f64[5] comps = {a, b, d, e, f};
    unsafe { set_color(c, off, model, u64(addr(&comps[0]))); }
}

public extern "C" void quasar_CGContextSetRGBFillColor(u64 c, f64 r, f64 g, f64 b, f64 a) {
    set5(ctx(c, "CGContextSetRGBFillColor"), G_FILL, color.MODEL_RGB, r, g, b, a, 0.0);
}
public extern "C" void quasar_CGContextSetGrayFillColor(u64 c, f64 gray, f64 a) {
    set5(ctx(c, "CGContextSetGrayFillColor"), G_FILL, color.MODEL_GRAY, gray, a, 0.0, 0.0, 0.0);
}
public extern "C" void quasar_CGContextSetRGBStrokeColor(u64 c, f64 r, f64 g, f64 b, f64 a) {
    set5(ctx(c, "CGContextSetRGBStrokeColor"), G_STROKE, color.MODEL_RGB, r, g, b, a, 0.0);
}
public extern "C" void quasar_CGContextSetGrayStrokeColor(u64 c, f64 gray, f64 a) {
    set5(ctx(c, "CGContextSetGrayStrokeColor"), G_STROKE, color.MODEL_GRAY, gray, a, 0.0, 0.0, 0.0);
}
public extern "C" void quasar_CGContextSetCMYKFillColor(u64 c, f64 cy, f64 m, f64 y, f64 k, f64 a) {
    set5(ctx(c, "CGContextSetCMYKFillColor"), G_FILL, color.MODEL_CMYK, cy, m, y, k, a);
}
public extern "C" void quasar_CGContextSetCMYKStrokeColor(u64 c, f64 cy, f64 m, f64 y, f64 k, f64 a) {
    set5(ctx(c, "CGContextSetCMYKStrokeColor"), G_STROKE, color.MODEL_CMYK, cy, m, y, k, a);
}

void with_color(u64 c, u64 off, u64 col) {
    if (!color.is_color(col)) return;   // NULL is ignored, as in CoreGraphics
    set_color(c, off, color.space_model(color.color_space(col)), col + 32);
}
public extern "C" void quasar_CGContextSetFillColorWithColor(u64 c, u64 col) { with_color(ctx(c, "CGContextSetFillColorWithColor"), G_FILL, col); }
public extern "C" void quasar_CGContextSetStrokeColorWithColor(u64 c, u64 col) { with_color(ctx(c, "CGContextSetStrokeColorWithColor"), G_STROKE, col); }

// A colour space makes the colour black (opaque) in that space.
void with_space(u64 c, u64 off, u64 space) {
    if (!color.is_space(space)) return;
    u64 m = color.space_model(space);
    if (m == color.MODEL_CMYK) {
        set5(c, off, m, 0.0, 0.0, 0.0, 1.0, 1.0);
    } else if (m == color.MODEL_RGB) {
        set5(c, off, m, 0.0, 0.0, 0.0, 1.0, 0.0);
    } else {
        set5(c, off, m, 0.0, 1.0, 0.0, 0.0, 0.0);
    }
}
public extern "C" void quasar_CGContextSetFillColorSpace(u64 c, u64 s) { with_space(ctx(c, "CGContextSetFillColorSpace"), G_FILL, s); }
public extern "C" void quasar_CGContextSetStrokeColorSpace(u64 c, u64 s) { with_space(ctx(c, "CGContextSetStrokeColorSpace"), G_STROKE, s); }

// Components in the current fill (stroke) colour space, alpha last.
public extern "C" void quasar_CGContextSetFillColor(u64 c, u64 comps) {
    ctx(c, "CGContextSetFillColor");
    if (comps != 0) set_color(c, G_FILL, gsw(c, G_FILL_MODEL), comps);
}
public extern "C" void quasar_CGContextSetStrokeColor(u64 c, u64 comps) {
    ctx(c, "CGContextSetStrokeColor");
    if (comps != 0) set_color(c, G_STROKE, gsw(c, G_STROKE_MODEL), comps);
}

public extern "C" void quasar_CGContextSetAlpha(u64 c, f64 a) {
    ctx(c, "CGContextSetAlpha");
    set_gsf(c, G_ALPHA, color.clamp01(a));
}

// Antialiasing is part of the graphics state. Allowing it is not recorded
// (it is always allowed).
public extern "C" void quasar_CGContextSetShouldAntialias(u64 c, u64 on) {
    ctx(c, "CGContextSetShouldAntialias");
    set_gsw(c, G_AA, base.boolean(on) ? 1 : 0);
}
public extern "C" void quasar_CGContextSetAllowsAntialiasing(u64 c, u64 on) { ctx(c, "CGContextSetAllowsAntialiasing"); }

// ---- lines ----------------------------------------------------------------------------------

public extern "C" void quasar_CGContextSetLineWidth(u64 c, f64 w) {
    ctx(c, "CGContextSetLineWidth");
    if (w >= 0.0) set_gsf(c, G_WIDTH, w);
}

// kCGLineCapButt, Round, Square and kCGLineJoinMiter, Round, Bevel have
// cairo's numbers.
public extern "C" void quasar_CGContextSetLineCap(u64 c, i32 cap) {
    ctx(c, "CGContextSetLineCap");
    if (cap >= 0 && cap <= 2) set_gsw(c, G_CAP, u64(cap));
}

public extern "C" void quasar_CGContextSetLineJoin(u64 c, i32 join) {
    ctx(c, "CGContextSetLineJoin");
    if (join >= 0 && join <= 2) set_gsw(c, G_JOIN, u64(join));
}

public extern "C" void quasar_CGContextSetMiterLimit(u64 c, f64 m) {
    ctx(c, "CGContextSetMiterLimit");
    set_gsf(c, G_MITER, m);
}

public extern "C" void quasar_CGContextSetFlatness(u64 c, f64 f) {
    ctx(c, "CGContextSetFlatness");
    if (f > 0.0) set_gsf(c, G_FLAT, f);
}

// Lengths: count doubles; none (or NULL) for solid lines. Negative
// lengths, or all zero, are refused with a warning.
public extern "C" void quasar_CGContextSetLineDash(u64 c, f64 phase, u64 lengths, u64 n) {
    ctx(c, "CGContextSetLineDash");
    u64 old = gsw(c, G_DASH);
    if (lengths == 0 || n == 0) {
        base.mem_free(old);
        set_gsw(c, G_DASH, 0);
        return;
    }
    f64 total = 0.0;
    for (u64 i = 0; i < n; i++) {
        f64 v = getf(lengths, i * 8);
        if (v < 0.0 || v != v) {
            log.warn("CGContextSetLineDash: a negative length");
            return;
        }
        total = total + v;
    }
    if (total == 0.0) {
        log.warn("CGContextSetLineDash: all lengths are zero");
        return;
    }
    u64 d = base.mem_alloc(usize(16 + n * 8));
    base.store64(d, n);
    setf(d, 8, phase);
    base.copy(d + 16, lengths, usize(n * 8));
    base.mem_free(old);
    set_gsw(c, G_DASH, d);
}

u64 dup_dash(u64 d) {
    if (d == 0) return 0;
    usize size = usize(16 + base.load64(d) * 8);
    u64 n = base.mem_alloc(size);
    base.copy(n, d, size);
    return n;
}

// ---- clipping -----------------------------------------------------------------------------------

// A clip node: +0 references, +8 the node before it (counted), +16 a
// path in base space (retained), +24 1 for the even-odd rule.
u64 clip_node(u64 parent, u64 p, bool eo) {
    u64 n = base.mem_alloc(32);
    base.store64(n, 1);
    if (parent != 0) base.store64(parent, base.load64(parent) + 1);
    base.store64(n + 8, parent);
    base.store64(n + 16, p);
    base.store64(n + 24, eo ? 1 : 0);
    return n;
}

void clip_retain(u64 n) {
    if (n != 0) base.store64(n, base.load64(n) + 1);
}

void clip_release(u64 node) {
    u64 n = node;
    while (n != 0) {
        u64 refs = base.load64(n) - 1;
        base.store64(n, refs);
        if (refs != 0) return;
        u64 parent = base.load64(n + 8);
        object.release(base.load64(n + 16));
        base.mem_free(n);
        n = parent;
    }
}

void clip_apply(u64 n, u64 cr) {
    if (n == 0) return;
    clip_apply(base.load64(n + 8), cr);
    cairo.new_path(cr);
    path.emit(base.load64(n + 16), cr);
    cairo.set_fill_rule(cr, base.load64(n + 24) != 0 ? cairo.FILL_RULE_EVEN_ODD : cairo.FILL_RULE_WINDING);
    cairo.clip(cr);
}

// Intersects the clip with p (base space; the context keeps it).
void clip_with(u64 c, u64 p, bool eo) {
    set_gsw(c, G_CLIP, clip_node(gsw(c, G_CLIP), p, eo));
}

// ---- transformation and state -------------------------------------------------------------

public geometry.Affine ctm(u64 c) {
    return geometry.Affine{gsf(c, G_CTM), gsf(c, G_CTM + 8), gsf(c, G_CTM + 16), gsf(c, G_CTM + 24), gsf(c, G_CTM + 32), gsf(c, G_CTM + 40)};
}

void set_ctm(u64 c, geometry.Affine t) {
    set_gsf(c, G_CTM, t.a);
    set_gsf(c, G_CTM + 8, t.b);
    set_gsf(c, G_CTM + 16, t.c);
    set_gsf(c, G_CTM + 24, t.d);
    set_gsf(c, G_CTM + 32, t.tx);
    set_gsf(c, G_CTM + 40, t.ty);
}

public extern "C" geometry.Affine quasar_CGContextGetCTM(u64 c) {
    ctx(c, "CGContextGetCTM");
    return ctm(c);
}

public extern "C" void quasar_CGContextConcatCTM(u64 c, geometry.Affine t) {
    ctx(c, "CGContextConcatCTM");
    set_ctm(c, geometry.concat(t, ctm(c)));
}

public extern "C" void quasar_CGContextTranslateCTM(u64 c, f64 tx, f64 ty) {
    ctx(c, "CGContextTranslateCTM");
    set_ctm(c, geometry.concat(geometry.Affine{1.0, 0.0, 0.0, 1.0, tx, ty}, ctm(c)));
}

public extern "C" void quasar_CGContextScaleCTM(u64 c, f64 sx, f64 sy) {
    ctx(c, "CGContextScaleCTM");
    set_ctm(c, geometry.concat(geometry.Affine{sx, 0.0, 0.0, sy, 0.0, 0.0}, ctm(c)));
}

public extern "C" void quasar_CGContextRotateCTM(u64 c, f64 angle) {
    ctx(c, "CGContextRotateCTM");
    set_ctm(c, geometry.concat(geometry.rotation(angle), ctm(c)));
}

public extern "C" void quasar_CGContextSaveGState(u64 c) {
    ctx(c, "CGContextSaveGState");
    u64 depth = get(c, DEPTH);
    base.store64(c + STACK, base.mem_grow(get(c, STACK), usize((depth + 1) * GS_SIZE)));
    u64 at = get(c, STACK) + depth * GS_SIZE;
    base.copy(at, c + GS, usize(GS_SIZE));
    // The saved state owns a copy of the dash and a reference to the clip.
    base.store64(at + G_DASH, dup_dash(gsw(c, G_DASH)));
    clip_retain(gsw(c, G_CLIP));
    base.store64(c + DEPTH, depth + 1);
}

public extern "C" void quasar_CGContextRestoreGState(u64 c) {
    ctx(c, "CGContextRestoreGState");
    u64 depth = get(c, DEPTH);
    if (depth == 0) return;   // CoreGraphics ignores an unbalanced restore too
    u64 at = get(c, STACK) + (depth - 1) * GS_SIZE;
    base.mem_free(gsw(c, G_DASH));
    clip_release(gsw(c, G_CLIP));
    base.copy(c + GS, at, usize(GS_SIZE));
    base.store64(c + DEPTH, depth - 1);
}

// ---- drawing --------------------------------------------------------------------------------

u8 to_byte(f64 v) {
    f64 x = v * 255.0 + 0.5;
    if (x <= 0.0) return 0;
    if (x >= 255.0) return 255;
    return u8(u64(x));
}

// Copies the bitmap into the context's own cairo image (premultiplied
// ARGB in a native-endian 32-bit word).
void load_copy(u64 c) {
    u64 s = get(c, SURF);
    cairo.flush(s);
    u64 dst = cairo.surface_data(s);
    u64 stride = cairo.surface_stride(s);
    u64 src = get(c, DATA);
    u64 row = get(c, ROW);
    u64 w = get(c, WIDTH);
    u64 h = get(c, HEIGHT);
    bool gray = get(c, GRAY) != 0;
    u64 bpp = get(c, PIXEL);
    u64 ra = get(c, R_AT);
    u64 ga = get(c, G_AT);
    u64 ba = get(c, B_AT);
    u64 aa = get(c, A_AT);
    for (u64 y = 0; y < h; y++) {
        for (u64 x = 0; x < w; x++) {
            u64 p = src + y * row + x * bpp;
            u32 v = 0;
            if (gray) {
                u32 g = u32(base.load8(p));
                v = 0xff000000 | (g << 16) | (g << 8) | g;
            } else {
                u32 a = aa == 0xff ? 0xff : u32(base.load8(p + aa));
                v = (a << 24) | (u32(base.load8(p + ra)) << 16) | (u32(base.load8(p + ga)) << 8) | u32(base.load8(p + ba));
            }
            base.store32(dst + y * stride + x * 4, v);
        }
    }
    cairo.mark_dirty(s);
}

// Copies the context's own cairo image back into the bitmap.
void store_copy(u64 c) {
    u64 s = get(c, SURF);
    u64 src = cairo.surface_data(s);
    u64 stride = cairo.surface_stride(s);
    u64 dst = get(c, DATA);
    u64 row = get(c, ROW);
    u64 w = get(c, WIDTH);
    u64 h = get(c, HEIGHT);
    bool gray = get(c, GRAY) != 0;
    u64 bpp = get(c, PIXEL);
    u64 ra = get(c, R_AT);
    u64 ga = get(c, G_AT);
    u64 ba = get(c, B_AT);
    u64 aa = get(c, A_AT);
    for (u64 y = 0; y < h; y++) {
        for (u64 x = 0; x < w; x++) {
            u32 v = base.load32(src + y * stride + x * 4);
            u32 r = (v >> 16) & 0xff;
            u32 g = (v >> 8) & 0xff;
            u32 b = v & 0xff;
            u64 p = dst + y * row + x * bpp;
            if (gray) {
                // A gray image stays gray; an RGB colour drawn into it is
                // reduced with the luma weights.
                u8 y8 = (r == g && g == b) ? u8(r) : to_byte((0.299 * f64(r) + 0.587 * f64(g) + 0.114 * f64(b)) / 255.0);
                base.store8(p, y8);
            } else {
                base.store8(p + ra, u8(r));
                base.store8(p + ga, u8(g));
                base.store8(p + ba, u8(b));
                if (aa != 0xff) base.store8(p + aa, u8(v >> 24));
            }
        }
    }
}

geometry.Affine flip(u64 c) { return geometry.Affine{1.0, 0.0, 0.0, -1.0, 0.0, f64(get(c, HEIGHT))}; }

void set_affine(u64 cr, geometry.Affine m) {
    unsafe { cairo.set_matrix(cr, u64(addr(&m))); }
}

// A cairo context on c's bitmap in c's base space (the flip to cairo's
// top-left origin), with c's antialiasing, flatness and clip. finish()
// ends it. With copy false the bitmap is not copied in (nothing will be
// drawn: hit tests and the clip's bounds).
u64 open(u64 c, bool copy) {
    u64 s = get(c, SURF);
    if (copy) {
        if (get(c, SHADOWED) != 0) {
            load_copy(c);
        } else {
            cairo.mark_dirty(s);
        }
    }
    u64 cr = cairo.create(s);
    set_affine(cr, flip(c));
    cairo.set_antialias(cr, gsw(c, G_AA) != 0 ? cairo.ANTIALIAS_DEFAULT : cairo.ANTIALIAS_NONE);
    if (gsf(c, G_FLAT) > 0.0) cairo.set_tolerance(cr, gsf(c, G_FLAT));
    clip_apply(gsw(c, G_CLIP), cr);
    cairo.new_path(cr);
    return cr;
}

// CGBlendMode, in CoreGraphics' order, as cairo operators (NO_OPERATOR:
// none; cairo's CLEAR is 0).
constexpr u64 NO_OPERATOR = 0xffff;
u64 blend_operator(u64 mode) {
    switch (mode) {
        case 0: return cairo.OPERATOR_OVER;
        case 1: return 14;   // multiply
        case 2: return 15;   // screen
        case 3: return 16;   // overlay
        case 4: return 17;   // darken
        case 5: return 18;   // lighten
        case 6: return 19;   // colour dodge
        case 7: return 20;   // colour burn
        case 8: return 22;   // soft light
        case 9: return 21;   // hard light
        case 10: return 23;  // difference
        case 11: return 24;  // exclusion
        case 12: return 25;  // hue
        case 13: return 26;  // saturation
        case 14: return 27;  // colour
        case 15: return 28;  // luminosity
        case 16: return cairo.OPERATOR_CLEAR;
        case 17: return cairo.OPERATOR_SOURCE;
        case 18: return 3;   // source in
        case 19: return 4;   // source out
        case 20: return 5;   // source atop
        case 21: return 7;   // destination over
        case 22: return 8;   // destination in
        case 23: return 9;   // destination out
        case 24: return 10;  // destination atop
        case 25: return 11;  // XOR
        case 27: return 12;  // plus lighter: cairo's ADD
        default: return NO_OPERATOR;   // 26, plus darker, has no cairo operator
    }
}

bool shadowed(u64 c) { return gsw(c, G_SHADOW + 56) != 0; }

// A cairo context for drawing an operation with c's blend mode and
// shadow; finish() ends it. Without a shadow the operation draws on the
// context's surface with the blend mode's operator. With one, it draws
// on a transparent surface of the context's size (with the same clip),
// which finish() composites with its shadow.
u64 prepare(u64 c) {
    u64 cr = open(c, true);
    if (!shadowed(c)) {
        cairo.set_operator(cr, blend_operator(gsw(c, G_BLEND)));
        return cr;
    }
    u64 t = cairo.image_surface(cairo.FORMAT_ARGB32, get(c, WIDTH), get(c, HEIGHT));
    if (t == 0) {
        cairo.set_operator(cr, blend_operator(gsw(c, G_BLEND)));
        return cr;
    }
    u64 tc = cairo.create(t);
    set_affine(tc, flip(c));
    cairo.set_antialias(tc, gsw(c, G_AA) != 0 ? cairo.ANTIALIAS_DEFAULT : cairo.ANTIALIAS_NONE);
    if (gsf(c, G_FLAT) > 0.0) cairo.set_tolerance(tc, gsf(c, G_FLAT));
    clip_apply(gsw(c, G_CLIP), tc);
    cairo.new_path(tc);
    base.store64(c + TMP, t);
    base.store64(c + MAIN_CR, cr);
    return tc;
}

// Box sizes for three box blurs that approximate a Gaussian of sigma.
u64 box_radius(f64 sigma, u64 pass) {
    f64 ideal = 1.0;
    unsafe { ideal = sqrt(12.0 * sigma * sigma / 3.0 + 1.0); }
    u64 wl = u64(ideal);
    if (wl % 2 == 0) wl = wl - 1;
    if (wl < 1) wl = 1;
    f64 fl = f64(wl);
    f64 m_ideal = (12.0 * sigma * sigma - 3.0 * fl * fl - 12.0 * fl - 9.0) / (-4.0 * fl - 4.0);
    u64 m = m_ideal <= 0.0 ? 0 : u64(m_ideal + 0.5);
    u64 size = pass < m ? wl : wl + 2;
    return (size - 1) / 2;
}

// One box blur of radius r along rows (step 1, n per line, lines apart by
// stride) from src to dst; outside the image counts as 0.
void box_pass(u64 src, u64 dst, u64 lines, u64 n, u64 step, u64 stride, u64 r) {
    u64 width = 2 * r + 1;
    for (u64 l = 0; l < lines; l++) {
        u64 a = src + l * stride;
        u64 b = dst + l * stride;
        u64 sum = 0;
        for (u64 i = 0; i < r && i < n; i++) sum = sum + u64(base.load8(a + i * step));
        for (u64 i = 0; i < n; i++) {
            if (i + r < n) sum = sum + u64(base.load8(a + (i + r) * step));
            base.store8(b + i * step, u8((sum + width / 2) / width));
            if (i >= r) sum = sum - u64(base.load8(a + (i - r) * step));
        }
    }
}

// The shadow of the drawing on surface t: the shadow colour with t's
// alpha, blurred; a new surface, or 0.
u64 shadow_surface(u64 c, u64 t) {
    u64 w = get(c, WIDTH);
    u64 h = get(c, HEIGHT);
    u64 sd = cairo.surface_data(t);
    u64 ss = cairo.surface_stride(t);
    u64 a = base.mem_alloc(usize(w * h));
    u64 b = base.mem_alloc(usize(w * h));
    for (u64 y = 0; y < h; y++) {
        for (u64 x = 0; x < w; x++) base.store8(a + y * w + x, u8(base.load32(sd + y * ss + x * 4) >> 24));
    }
    f64 sigma = gsf(c, G_SHADOW + 16) / 2.0;
    if (sigma > 0.0) {
        for (u64 pass = 0; pass < 3; pass++) {
            u64 r = box_radius(sigma, pass);
            box_pass(a, b, h, w, 1, w, r);
            box_pass(b, a, w, h, w, 1, r);
        }
    }
    u64 sh = cairo.image_surface(cairo.FORMAT_ARGB32, w, h);
    if (sh != 0) {
        cairo.flush(sh);
        u64 dd = cairo.surface_data(sh);
        u64 ds = cairo.surface_stride(sh);
        f64 cr = gsf(c, G_SHADOW + 24);
        f64 cg = gsf(c, G_SHADOW + 32);
        f64 cb = gsf(c, G_SHADOW + 40);
        f64 ca = gsf(c, G_SHADOW + 48);
        for (u64 y = 0; y < h; y++) {
            for (u64 x = 0; x < w; x++) {
                f64 al = ca * f64(base.load8(a + y * w + x)) / 255.0;
                u32 v = (u32(to_byte(al)) << 24) | (u32(to_byte(cr * al)) << 16) | (u32(to_byte(cg * al)) << 8) | u32(to_byte(cb * al));
                base.store32(dd + y * ds + x * 4, v);
            }
        }
        cairo.mark_dirty(sh);
    }
    base.mem_free(a);
    base.mem_free(b);
    return sh;
}

// Switches cr to c's user space (the CTM, then the flip); false when the
// CTM is not invertible.
bool user_space(u64 c, u64 cr) {
    geometry.Affine t = ctm(c);
    if (geometry.invert(t) is none) return false;
    set_affine(cr, geometry.concat(t, flip(c)));
    return true;
}

void finish(u64 c, u64 cr, bool drew) {
    u64 t = get(c, TMP);
    if (t != 0) {
        // A shadowed operation: its shadow, then the drawing, with the
        // blend mode, on the context's surface within the clip.
        u64 main = get(c, MAIN_CR);
        base.store64(c + TMP, 0);
        base.store64(c + MAIN_CR, 0);
        u64 tst = cairo.status(cr);
        cairo.destroy(cr);
        if (tst != 0) log.warn("CGContext: cairo reported error {} while drawing", tst);
        if (drew) {
            cairo.flush(t);
            cairo.identity_matrix(main);
            cairo.set_operator(main, blend_operator(gsw(c, G_BLEND)));
            u64 sh = shadow_surface(c, t);
            if (sh != 0) {
                // Shadow offsets are in base space, whose y axis points up.
                cairo.set_source_surface(main, sh, gsf(c, G_SHADOW), -gsf(c, G_SHADOW + 8));
                cairo.paint(main);
                cairo.surface_destroy(sh);
            }
            cairo.set_source_surface(main, t, 0.0, 0.0);
            cairo.paint(main);
        }
        cairo.surface_destroy(t);
        cr = main;
    }
    u64 st = cairo.status(cr);
    cairo.destroy(cr);
    if (drew) {
        u64 s = get(c, SURF);
        cairo.flush(s);
        if (get(c, SHADOWED) != 0) store_copy(c);
    }
    if (st != 0) log.warn("CGContext: cairo reported error {} while drawing", st);
}

void source(u64 c, u64 cr, u64 off) {
    cairo.set_source_rgba(cr, gsf(c, off), gsf(c, off + 8), gsf(c, off + 16), gsf(c, off + 24) * gsf(c, G_ALPHA));
}

// The stroke's settings on cr, whose path is already made in base space:
// false when nothing can be stroked (the CTM is not invertible).
bool stroke_setup(u64 c, u64 cr) {
    f64 w = gsf(c, G_WIDTH);
    if (w == 0.0) {
        cairo.set_line_width(cr, 1.0);   // one device pixel
    } else {
        if (!user_space(c, cr)) return false;
        cairo.set_line_width(cr, w);
    }
    cairo.set_line_cap(cr, gsw(c, G_CAP));
    cairo.set_line_join(cr, gsw(c, G_JOIN));
    cairo.set_miter_limit(cr, gsf(c, G_MITER));
    u64 d = gsw(c, G_DASH);
    if (d != 0) cairo.set_dash(cr, d + 16, base.load64(d), getf(d, 8));
    return true;
}

void fill_path(u64 c, u64 p, bool eo) {
    if (path.is_empty(p)) return;
    u64 cr = prepare(c);
    path.emit(p, cr);
    cairo.set_fill_rule(cr, eo ? cairo.FILL_RULE_EVEN_ODD : cairo.FILL_RULE_WINDING);
    source(c, cr, G_FILL);
    cairo.fill(cr);
    finish(c, cr, true);
}

void stroke_path(u64 c, u64 p) {
    if (path.is_empty(p)) return;
    u64 cr = prepare(c);
    path.emit(p, cr);
    if (stroke_setup(c, cr)) {
        source(c, cr, G_STROKE);
        cairo.stroke(cr);
    }
    finish(c, cr, true);
}

void clear_path(u64 c, u64 p) {
    if (path.is_empty(p)) return;
    u64 cr = open(c, true);   // clearing has no blend mode or shadow
    path.emit(p, cr);
    cairo.set_operator(cr, cairo.OPERATOR_CLEAR);
    cairo.fill(cr);
    finish(c, cr, true);
}

// A new path holding r (ellipse: the ellipse in it) through the CTM.
u64 shape(u64 c, geometry.Rect r, bool ellipse) {
    u64 p = path.make();
    if (ellipse) {
        path.add_ellipse(p, ctm(c), r);
    } else {
        path.add_rect(p, ctm(c), r);
    }
    return p;
}

public extern "C" void quasar_CGContextFillRect(u64 c, geometry.Rect r) {
    u64 p = shape(ctx(c, "CGContextFillRect"), r, false);
    fill_path(c, p, false);
    object.release(p);
}

public extern "C" void quasar_CGContextClearRect(u64 c, geometry.Rect r) {
    u64 p = shape(ctx(c, "CGContextClearRect"), r, false);
    clear_path(c, p);
    object.release(p);
}

public extern "C" void quasar_CGContextFillEllipseInRect(u64 c, geometry.Rect r) {
    u64 p = shape(ctx(c, "CGContextFillEllipseInRect"), r, true);
    fill_path(c, p, false);
    object.release(p);
}

public extern "C" void quasar_CGContextFillRects(u64 c, u64 rects, u64 n) {
    ctx(c, "CGContextFillRects");
    u64 p = path.make();
    for (u64 i = 0; i < n; i++) path.add_rect(p, ctm(c), path.rect_at(rects, i));
    fill_path(c, p, false);
    object.release(p);
}

public extern "C" void quasar_CGContextStrokeRect(u64 c, geometry.Rect r) {
    u64 p = shape(ctx(c, "CGContextStrokeRect"), r, false);
    stroke_path(c, p);
    object.release(p);
}

public extern "C" void quasar_CGContextStrokeRectWithWidth(u64 c, geometry.Rect r, f64 w) {
    u64 p = shape(ctx(c, "CGContextStrokeRectWithWidth"), r, false);
    f64 old = gsf(c, G_WIDTH);
    if (w >= 0.0) set_gsf(c, G_WIDTH, w);
    stroke_path(c, p);
    set_gsf(c, G_WIDTH, old);
    object.release(p);
}

public extern "C" void quasar_CGContextStrokeEllipseInRect(u64 c, geometry.Rect r) {
    u64 p = shape(ctx(c, "CGContextStrokeEllipseInRect"), r, true);
    stroke_path(c, p);
    object.release(p);
}

// Points in pairs: a line for each pair.
public extern "C" void quasar_CGContextStrokeLineSegments(u64 c, u64 pts, u64 n) {
    ctx(c, "CGContextStrokeLineSegments");
    u64 p = path.make();
    for (u64 i = 0; i + 1 < n; i = i + 2) {
        path.move_to(p, ctm(c), getf(pts, i * 16), getf(pts, i * 16 + 8));
        path.line_to(p, ctm(c), getf(pts, i * 16 + 16), getf(pts, i * 16 + 24), "");
    }
    stroke_path(c, p);
    object.release(p);
}

// ---- the current path -----------------------------------------------------------------------

u64 cur(u64 c) { return get(c, PATH); }

public extern "C" void quasar_CGContextBeginPath(u64 c) { path.clear(cur(ctx(c, "CGContextBeginPath"))); }
public extern "C" void quasar_CGContextMoveToPoint(u64 c, f64 x, f64 y) { path.move_to(cur(ctx(c, "CGContextMoveToPoint")), ctm(c), x, y); }
public extern "C" void quasar_CGContextAddLineToPoint(u64 c, f64 x, f64 y) {
    path.line_to(cur(ctx(c, "CGContextAddLineToPoint")), ctm(c), x, y, "CGContextAddLineToPoint");
}
public extern "C" void quasar_CGContextAddCurveToPoint(u64 c, f64 c1x, f64 c1y, f64 c2x, f64 c2y, f64 x, f64 y) {
    path.curve_to(cur(ctx(c, "CGContextAddCurveToPoint")), ctm(c), c1x, c1y, c2x, c2y, x, y, "CGContextAddCurveToPoint");
}
public extern "C" void quasar_CGContextAddQuadCurveToPoint(u64 c, f64 cx, f64 cy, f64 x, f64 y) {
    path.quad_to(cur(ctx(c, "CGContextAddQuadCurveToPoint")), ctm(c), cx, cy, x, y, "CGContextAddQuadCurveToPoint");
}
public extern "C" void quasar_CGContextClosePath(u64 c) { path.close(cur(ctx(c, "CGContextClosePath"))); }
public extern "C" void quasar_CGContextAddRect(u64 c, geometry.Rect r) { path.add_rect(cur(ctx(c, "CGContextAddRect")), ctm(c), r); }
public extern "C" void quasar_CGContextAddRects(u64 c, u64 rects, u64 n) {
    ctx(c, "CGContextAddRects");
    for (u64 i = 0; i < n; i++) path.add_rect(cur(c), ctm(c), path.rect_at(rects, i));
}
public extern "C" void quasar_CGContextAddLines(u64 c, u64 pts, u64 n) {
    ctx(c, "CGContextAddLines");
    for (u64 i = 0; i < n; i++) {
        if (i == 0) {
            path.move_to(cur(c), ctm(c), getf(pts, 0), getf(pts, 8));
        } else {
            path.line_to(cur(c), ctm(c), getf(pts, i * 16), getf(pts, i * 16 + 8), "");
        }
    }
}
public extern "C" void quasar_CGContextAddEllipseInRect(u64 c, geometry.Rect r) { path.add_ellipse(cur(ctx(c, "CGContextAddEllipseInRect")), ctm(c), r); }
public extern "C" void quasar_CGContextAddArc(u64 c, f64 x, f64 y, f64 r, f64 start, f64 end, i32 clockwise) {
    ctx(c, "CGContextAddArc");
    path.add_sweep(cur(c), ctm(c), x, y, r, start, path.arc_sweep(start, end, clockwise != 0));
}
public extern "C" void quasar_CGContextAddArcToPoint(u64 c, f64 x1, f64 y1, f64 x2, f64 y2, f64 r) {
    path.add_arc_to_point(cur(ctx(c, "CGContextAddArcToPoint")), ctm(c), x1, y1, x2, y2, r, "CGContextAddArcToPoint");
}
public extern "C" void quasar_CGContextAddPath(u64 c, u64 p) {
    ctx(c, "CGContextAddPath");
    if (path.is_path(p)) path.add_path(cur(c), ctm(c), p);
}

// The current path in user space (+1, immutable), or NULL when it is empty.
public extern "C" u64 quasar_CGContextCopyPath(u64 c) {
    ctx(c, "CGContextCopyPath");
    if (path.is_empty(cur(c))) return 0;
    geometry.Affine inv = geometry.identity();
    if (geometry.invert(ctm(c)) is some(i)) inv = i;
    u64 p = path.copy(cur(c), inv);
    base.set_flags(p, base.flags(p) & ~base.MUTABLE);
    return p;
}

public extern "C" u64 quasar_CGContextIsPathEmpty(u64 c) { return path.is_empty(cur(ctx(c, "CGContextIsPathEmpty"))) ? 1 : 0; }

public extern "C" geometry.Point quasar_CGContextGetPathCurrentPoint(u64 c) {
    ctx(c, "CGContextGetPathCurrentPoint");
    if (!path.has_current(cur(c))) return geometry.Point{0.0, 0.0};
    geometry.Point q = path.current(cur(c));
    if (geometry.invert(ctm(c)) is some(inv)) return geometry.apply(q, inv);
    return q;
}

public extern "C" geometry.Rect quasar_CGContextGetPathBoundingBox(u64 c) {
    ctx(c, "CGContextGetPathBoundingBox");
    if (path.is_empty(cur(c))) return geometry.null_rect();
    geometry.Affine inv = geometry.identity();
    if (geometry.invert(ctm(c)) is some(i)) inv = i;
    u64 p = path.copy(cur(c), inv);
    geometry.Rect r = path.tight_bounds(p);
    object.release(p);
    return r;
}

// kCGPathFill, EOFill, Stroke, FillStroke, EOFillStroke.
public extern "C" u64 quasar_CGContextPathContainsPoint(u64 c, geometry.Point q, i32 mode) {
    ctx(c, "CGContextPathContainsPoint");
    u64 p = cur(c);
    if (path.is_empty(p) || mode < 0 || mode > 4) return 0;
    geometry.Point b = geometry.apply(q, ctm(c));
    if (mode != 2 && path.contains(p, geometry.identity(), b, mode == 1 || mode == 4)) return 1;
    if (mode < 2) return 0;
    u64 cr = open(c, false);
    path.emit(p, cr);
    bool hit = false;
    if (stroke_setup(c, cr)) {
        if (gsf(c, G_WIDTH) == 0.0) {
            hit = cairo.in_stroke(cr, b.x, b.y);
        } else {
            hit = cairo.in_stroke(cr, q.x, q.y);
        }
    }
    finish(c, cr, false);
    return hit ? 1 : 0;
}

void draw_current(u64 c, i32 mode) {
    u64 p = cur(c);
    if (mode == 0 || mode == 3) fill_path(c, p, false);
    if (mode == 1 || mode == 4) fill_path(c, p, true);
    if (mode >= 2 && mode <= 4) stroke_path(c, p);
    path.clear(p);
}

public extern "C" void quasar_CGContextDrawPath(u64 c, i32 mode) { draw_current(ctx(c, "CGContextDrawPath"), mode); }
public extern "C" void quasar_CGContextFillPath(u64 c) { draw_current(ctx(c, "CGContextFillPath"), 0); }
public extern "C" void quasar_CGContextEOFillPath(u64 c) { draw_current(ctx(c, "CGContextEOFillPath"), 1); }
public extern "C" void quasar_CGContextStrokePath(u64 c) { draw_current(ctx(c, "CGContextStrokePath"), 2); }

// ---- clipping functions ---------------------------------------------------------------------------

// The current path becomes part of the clip and the context starts a new one.
void clip_current(u64 c, bool eo) {
    u64 p = cur(c);
    base.store64(c + PATH, path.make());
    clip_with(c, p, eo);
}

public extern "C" void quasar_CGContextClip(u64 c) { clip_current(ctx(c, "CGContextClip"), false); }
public extern "C" void quasar_CGContextEOClip(u64 c) { clip_current(ctx(c, "CGContextEOClip"), true); }

public extern "C" void quasar_CGContextClipToRect(u64 c, geometry.Rect r) {
    ctx(c, "CGContextClipToRect");
    clip_with(c, shape(c, r, false), false);
}

public extern "C" void quasar_CGContextClipToRects(u64 c, u64 rects, u64 n) {
    ctx(c, "CGContextClipToRects");
    u64 p = path.make();
    for (u64 i = 0; i < n; i++) path.add_rect(p, ctm(c), path.rect_at(rects, i));
    clip_with(c, p, false);
}

public extern "C" geometry.Rect quasar_CGContextGetClipBoundingBox(u64 c) {
    ctx(c, "CGContextGetClipBoundingBox");
    u64 cr = open(c, false);
    geometry.Rect r = geometry.null_rect();
    if (user_space(c, cr)) {
        f64[4] e = {0.0, 0.0, 0.0, 0.0};
        unsafe { cairo.clip_extents(cr, u64(addr(&e[0]))); }
        // cairo's user space is upside down relative to the bitmap's rows,
        // so take the extents' corners in either order.
        geometry.Rect raw = geometry.Rect{geometry.Point{e[0], e[1]}, geometry.Size{e[2] - e[0], e[3] - e[1]}};
        r = geometry.standardize(raw);
        if (r.size.width == 0.0 || r.size.height == 0.0) r = geometry.null_rect();
    }
    finish(c, cr, false);
    return r;
}

// ---- gradients ------------------------------------------------------------------------------------

constexpr u32 BEFORE_START = 1;   // kCGGradientDrawsBeforeStartLocation
constexpr u32 AFTER_END = 2;      // kCGGradientDrawsAfterEndLocation

// A length in user space beyond everything visible.
f64 reach(u64 c, geometry.Point p0, geometry.Point p1) {
    geometry.Rect dev = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{f64(get(c, WIDTH)), f64(get(c, HEIGHT))}};
    geometry.Rect u = dev;
    if (geometry.invert(ctm(c)) is some(inv)) u = geometry.apply_rect(dev, inv);
    f64 l = 0.0;
    unsafe { l = fabs(u.origin.x) + fabs(u.origin.y) + u.size.width + u.size.height + fabs(p0.x) + fabs(p0.y) + fabs(p1.x) + fabs(p1.y); }
    return 2.0 * l + 1.0;
}

void draw_gradient(u64 c, u64 g, bool radial, geometry.Point p0, f64 r0, geometry.Point p1, f64 r1, u32 options) {
    if (!color.is_gradient(g)) return;
    if (!radial && p0.x == p1.x && p0.y == p1.y) return;
    if (radial && (r0 < 0.0 || r1 < 0.0)) return;
    u64 cr = prepare(c);
    if (!user_space(c, cr)) {
        finish(c, cr, false);
        return;
    }
    u64 pat = radial ? cairo.radial(p0.x, p0.y, r0, p1.x, p1.y, r1) : cairo.linear(p0.x, p0.y, p1.x, p1.y);
    for (u64 i = 0; i < color.stops(g); i++) {
        cairo.add_stop(pat, color.stop_location(g, i), color.stop_channel(g, i, 0), color.stop_channel(g, i, 1),
                       color.stop_channel(g, i, 2), color.stop_channel(g, i, 3));
    }
    bool before = (options & BEFORE_START) != 0;
    bool after = (options & AFTER_END) != 0;
    cairo.set_extend(pat, before || after ? cairo.EXTEND_PAD : cairo.EXTEND_NONE);
    if (before != after) {
        // Extended on one side only: clip the other side off.
        f64 l = reach(c, p0, p1);
        cairo.new_path(cr);
        if (!radial) {
            f64 dx = p1.x - p0.x;
            f64 dy = p1.y - p0.y;
            f64 len = 0.0;
            unsafe { len = sqrt(dx * dx + dy * dy); }
            f64 ux = dx / len;
            f64 uy = dy / len;
            geometry.Point o = before ? p1 : p0;
            f64 s = before ? -1.0 : 1.0;   // toward the side that is drawn
            cairo.move_to(cr, o.x - uy * l, o.y + ux * l);
            cairo.line_to(cr, o.x + uy * l, o.y - ux * l);
            cairo.line_to(cr, o.x + uy * l + s * ux * l, o.y - ux * l + s * uy * l);
            cairo.line_to(cr, o.x - uy * l + s * ux * l, o.y + ux * l + s * uy * l);
            cairo.close_path(cr);
            cairo.clip(cr);
        } else if (before) {
            cairo.arc(cr, p1.x, p1.y, r1, 0.0, 6.283185307179586);
            cairo.clip(cr);
        } else {
            cairo.rectangle(cr, p0.x - l, p0.y - l, 2.0 * l, 2.0 * l);
            cairo.new_sub_path(cr);
            cairo.arc(cr, p0.x, p0.y, r0, 0.0, 6.283185307179586);
            cairo.set_fill_rule(cr, cairo.FILL_RULE_EVEN_ODD);
            cairo.clip(cr);
        }
    }
    cairo.set_source(cr, pat);
    cairo.paint_with_alpha(cr, gsf(c, G_ALPHA));
    cairo.pattern_destroy(pat);
    finish(c, cr, true);
}

public extern "C" void quasar_CGContextDrawLinearGradient(u64 c, u64 g, geometry.Point start, geometry.Point end, u32 options) {
    draw_gradient(ctx(c, "CGContextDrawLinearGradient"), g, false, start, 0.0, end, 0.0, options);
}

public extern "C" void quasar_CGContextDrawRadialGradient(u64 c, u64 g, geometry.Point start, f64 r0, geometry.Point end, f64 r1, u32 options) {
    draw_gradient(ctx(c, "CGContextDrawRadialGradient"), g, true, start, r0, end, r1, options);
}

// ---- images ---------------------------------------------------------------------------------------

// A copy of the bitmap as an image in the context's own format (its
// provider holds a copy of the bytes); later drawing does not change it.
public extern "C" u64 quasar_CGBitmapContextCreateImage(u64 c) {
    if (!is_context(c)) return 0;
    u64 w = get(c, WIDTH);
    u64 h = get(c, HEIGHT);
    // Under a transparency layer: the bitmap, without the layer.
    u64 s = bottom_surface(c);
    if (bottom_shadowed(c) != 0) {
        u64 top = get(c, SURF);
        base.store64(c + SURF, s);
        load_copy(c);
        base.store64(c + SURF, top);
    } else {
        cairo.flush(s);
    }
    bool opaque = get(c, A_AT) == 0xff;
    u64 n = cairo.image_surface(opaque ? cairo.FORMAT_RGB24 : cairo.FORMAT_ARGB32, w, h);
    if (n == 0) return 0;
    cairo.flush(n);
    u64 ss = cairo.surface_stride(s);
    u64 ns = cairo.surface_stride(n);
    for (u64 y = 0; y < h; y++) base.copy(cairo.surface_data(n) + y * ns, cairo.surface_data(s) + y * ss, usize(w * 4));
    cairo.mark_dirty(n);
    u64 prov = image.provider_copy(get(c, DATA), get(c, ROW) * h);
    u64 img = image.make(w, h, get(c, BPC), get(c, PIXEL) * 8, get(c, ROW), get(c, SPACE), u32(get(c, INFO)), prov, n);
    object.release(prov);
    return img;
}

// kCGInterpolationDefault 0, None 1, Low 2, High 3, Medium 4.
public extern "C" void quasar_CGContextSetInterpolationQuality(u64 c, i32 q) {
    ctx(c, "CGContextSetInterpolationQuality");
    if (q >= 0 && q <= 4) set_gsw(c, G_INTERP, u64(q));
}

public extern "C" i32 quasar_CGContextGetInterpolationQuality(u64 c) {
    ctx(c, "CGContextGetInterpolationQuality");
    return i32(gsw(c, G_INTERP));
}

// The image fills rect, upright (its first row at the top of rect), within
// the clip, with the global alpha.
public extern "C" void quasar_CGContextDrawImage(u64 c, geometry.Rect rect, u64 img) {
    ctx(c, "CGContextDrawImage");
    if (!image.is_image(img) || geometry.is_null(rect)) return;
    geometry.Rect r = geometry.standardize(rect);
    if (r.size.width == 0.0 || r.size.height == 0.0) return;
    u64 cr = prepare(c);
    if (!user_space(c, cr)) {
        finish(c, cr, false);
        return;
    }
    f64 w = f64(image.width(img));
    f64 h = f64(image.height(img));
    cairo.translate(cr, r.origin.x, r.origin.y + r.size.height);
    cairo.scale(cr, r.size.width / w, -r.size.height / h);
    cairo.set_source_surface(cr, image.surface(img), 0.0, 0.0);
    u64 q = gsw(c, G_INTERP);
    u64 f = cairo.FILTER_GOOD;
    if (q == 1 || !image.interpolates(img)) f = cairo.FILTER_NEAREST;
    if (q == 2) f = cairo.FILTER_BILINEAR;
    if (q == 3) f = cairo.FILTER_BEST;
    cairo.set_filter(cairo.get_source(cr), f);
    cairo.rectangle(cr, 0.0, 0.0, w, h);
    cairo.clip(cr);
    cairo.paint_with_alpha(cr, gsf(c, G_ALPHA));
    finish(c, cr, true);
}

// ---- blend modes, shadows, transparency layers ----------------------------------------------

public extern "C" void quasar_CGContextSetBlendMode(u64 c, i32 mode) {
    ctx(c, "CGContextSetBlendMode");
    if (mode < 0 || mode > 27) {
        log.warn("CGContextSetBlendMode: {} is not a blend mode; ignored", mode);
        return;
    }
    if (blend_operator(u64(mode)) == NO_OPERATOR) {
        log.warn("CGContextSetBlendMode: kCGBlendModePlusDarker is not provided (docs/FRAMEWORKS.md §6); ignored");
        return;
    }
    set_gsw(c, G_BLEND, u64(mode));
}

void set_shadow(u64 c, geometry.Size offset, f64 blur, f64 r, f64 g, f64 b, f64 a) {
    set_gsf(c, G_SHADOW, offset.width);
    set_gsf(c, G_SHADOW + 8, offset.height);
    set_gsf(c, G_SHADOW + 16, blur > 0.0 ? blur : 0.0);
    set_gsf(c, G_SHADOW + 24, r);
    set_gsf(c, G_SHADOW + 32, g);
    set_gsf(c, G_SHADOW + 40, b);
    set_gsf(c, G_SHADOW + 48, a);
    set_gsw(c, G_SHADOW + 56, a > 0.0 ? 1 : 0);
}

// Black at a third opaque, as in CoreGraphics.
public extern "C" void quasar_CGContextSetShadow(u64 c, geometry.Size offset, f64 blur) {
    set_shadow(ctx(c, "CGContextSetShadow"), offset, blur, 0.0, 0.0, 0.0, 1.0 / 3.0);
}

// A NULL colour turns the shadow off.
public extern "C" void quasar_CGContextSetShadowWithColor(u64 c, geometry.Size offset, f64 blur, u64 col) {
    ctx(c, "CGContextSetShadowWithColor");
    if (!color.is_color(col)) {
        set_shadow(c, offset, blur, 0.0, 0.0, 0.0, 0.0);
        return;
    }
    f64[4] rgba = {0.0, 0.0, 0.0, 0.0};
    color.color_rgba(col, &mut rgba);
    f64[4] k = {0.0, 0.0, 0.0, 0.0};
    for (usize i = 0; i < 4; i++) k[i] = rgba[i] < 0.0 ? 0.0 : (rgba[i] > 1.0 ? 1.0 : rgba[i]);
    set_shadow(c, offset, blur, k[0], k[1], k[2], k[3]);
}

// The surface and SHADOWED of the bitmap itself (under any layers).
u64 bottom_surface(u64 c) { return get(c, NLAYERS) == 0 ? get(c, SURF) : base.load64(get(c, LAYERS)); }
u64 bottom_shadowed(u64 c) { return get(c, NLAYERS) == 0 ? get(c, SHADOWED) : base.load64(get(c, LAYERS) + 8); }

// Saves the state and draws on a new transparent surface, with full
// alpha, no shadow and the normal blend mode; EndTransparencyLayer
// composites it with the state of the moment Begin was called.
void begin_layer(u64 c) {
    u64 l = cairo.image_surface(cairo.FORMAT_ARGB32, get(c, WIDTH), get(c, HEIGHT));
    quasar_CGContextSaveGState(c);
    if (l == 0) {
        log.warn("CGContextBeginTransparencyLayer: cairo cannot make the layer; drawing goes to the context");
        return;
    }
    u64 n = get(c, NLAYERS);
    base.store64(c + LAYERS, base.mem_grow(get(c, LAYERS), usize((n + 1) * LAYER_SIZE)));
    u64 rec = get(c, LAYERS) + n * LAYER_SIZE;
    base.store64(rec, get(c, SURF));
    base.store64(rec + 8, get(c, SHADOWED));
    base.store64(c + NLAYERS, n + 1);
    base.store64(c + SURF, l);
    base.store64(c + SHADOWED, 0);
    set_gsf(c, G_ALPHA, 1.0);
    set_gsw(c, G_BLEND, 0);
    set_gsw(c, G_SHADOW + 56, 0);
}

public extern "C" void quasar_CGContextBeginTransparencyLayer(u64 c, u64 aux) {
    begin_layer(ctx(c, "CGContextBeginTransparencyLayer"));
}

// The layer is clipped to rect.
public extern "C" void quasar_CGContextBeginTransparencyLayerWithRect(u64 c, geometry.Rect rect, u64 aux) {
    begin_layer(ctx(c, "CGContextBeginTransparencyLayerWithRect"));
    quasar_CGContextClipToRect(c, rect);
}

public extern "C" void quasar_CGContextEndTransparencyLayer(u64 c) {
    ctx(c, "CGContextEndTransparencyLayer");
    u64 n = get(c, NLAYERS);
    if (n == 0) {
        log.warn("CGContextEndTransparencyLayer: no transparency layer is open; ignored");
        return;
    }
    u64 l = get(c, SURF);
    u64 rec = get(c, LAYERS) + (n - 1) * LAYER_SIZE;
    base.store64(c + SURF, base.load64(rec));
    base.store64(c + SHADOWED, base.load64(rec + 8));
    base.store64(c + NLAYERS, n - 1);
    quasar_CGContextRestoreGState(c);
    cairo.flush(l);
    u64 cr = prepare(c);
    cairo.identity_matrix(cr);
    cairo.set_source_surface(cr, l, 0.0, 0.0);
    cairo.paint_with_alpha(cr, gsf(c, G_ALPHA));
    finish(c, cr, true);
    cairo.surface_destroy(l);
}

// ---- text --------------------------------------------------------------------------------
//
// The text matrix and position are not part of the graphics state, as in
// CoreGraphics; the text position is the matrix's translation. Text is
// drawn by CoreText (graphics/line.nc) through text_begin and text_end.

geometry.Affine text_matrix(u64 c) {
    geometry.Affine m = geometry.Affine{1.0, 0.0, 0.0, 1.0, 0.0, 0.0};
    unsafe { base.copy(u64(addr(&mut m)), c + TEXT_MATRIX, 48); }
    return m;
}

public extern "C" void quasar_CGContextSetTextMatrix(u64 c, geometry.Affine m) {
    ctx(c, "CGContextSetTextMatrix");
    unsafe { base.copy(c + TEXT_MATRIX, u64(addr(&m)), 48); }
}
public extern "C" geometry.Affine quasar_CGContextGetTextMatrix(u64 c) { return text_matrix(ctx(c, "CGContextGetTextMatrix")); }
public extern "C" void quasar_CGContextSetTextPosition(u64 c, f64 x, f64 y) {
    ctx(c, "CGContextSetTextPosition");
    setf(c, TEXT_MATRIX + 32, x);
    setf(c, TEXT_MATRIX + 40, y);
}
public extern "C" geometry.Point quasar_CGContextGetTextPosition(u64 c) {
    ctx(c, "CGContextGetTextPosition");
    return geometry.Point{getf(c, TEXT_MATRIX + 32), getf(c, TEXT_MATRIX + 40)};
}
// kCGTextFill (0) only; the other modes are refused with a warning.
public extern "C" void quasar_CGContextSetTextDrawingMode(u64 c, i32 mode) {
    ctx(c, "CGContextSetTextDrawingMode");
    if (mode != 0) {
        log.warn("CGContextSetTextDrawingMode: only kCGTextFill is provided (docs/FRAMEWORKS.md §6b); mode {} ignored", mode);
        return;
    }
    base.store64(c + TEXT_MODE, 0);
}

// A cairo context in text space: y down from the text position along the
// text matrix, then the CTM, with the blend mode, shadow and clip, and
// the fill colour (from_context) or black as the source, without the
// global alpha (the caller applies it once). text_end ends it.
public u64 text_begin(u64 c, bool from_context) {
    u64 cr = prepare(c);
    geometry.Affine down = geometry.Affine{1.0, 0.0, 0.0, -1.0, 0.0, 0.0};
    geometry.Affine m = geometry.concat(geometry.concat(geometry.concat(down, text_matrix(c)), ctm(c)), flip(c));
    if (geometry.invert(m) is none) {
        finish(c, cr, false);
        return 0;
    }
    set_affine(cr, m);
    // The text is drawn into a group painted with the global alpha
    // (line.nc), so the colours here are without it.
    if (from_context) {
        cairo.set_source_rgba(cr, gsf(c, G_FILL), gsf(c, G_FILL + 8), gsf(c, G_FILL + 16), gsf(c, G_FILL + 24));
    } else {
        cairo.set_source_rgba(cr, 0.0, 0.0, 0.0, 1.0);
    }
    cairo.move_to(cr, 0.0, 0.0);
    return cr;
}
public void text_end(u64 c, u64 cr) { finish(c, cr, true); }
public f64 global_alpha(u64 c) { return gsf(c, G_ALPHA); }
public bool is_bitmap_context(u64 c) { return is_context(c); }

// ---- registered operations ------------------------------------------------------------------

public extern "C" void quasar_cg_context_finalize(u64 c) {
    // Saved states not restored still own their dash and clip.
    u64 depth = get(c, DEPTH);
    for (u64 i = 0; i < depth; i++) {
        u64 at = get(c, STACK) + i * GS_SIZE;
        base.mem_free(base.load64(at + G_DASH));
        clip_release(base.load64(at + G_CLIP));
    }
    base.mem_free(gsw(c, G_DASH));
    clip_release(gsw(c, G_CLIP));
    object.release(get(c, PATH));
    // Layers never ended: the surface drawn on and each earlier layer's.
    for (u64 i = get(c, NLAYERS); i > 0; i--) {
        cairo.surface_destroy(get(c, SURF));
        u64 rec = get(c, LAYERS) + (i - 1) * LAYER_SIZE;
        base.store64(c + SURF, base.load64(rec));
        base.store64(c + SHADOWED, base.load64(rec + 8));
    }
    base.mem_free(get(c, LAYERS));
    if (get(c, SURF) != 0) cairo.surface_destroy(get(c, SURF));
    if (get(c, OWNS) != 0) base.mem_free(get(c, DATA));
    base.mem_free(get(c, STACK));
    object.release(get(c, SPACE));
}

public void init() {
    base.register(base.TYPE_CONTEXT, "CGContext", base.fn_addr(quasar_cg_context_finalize), 0, 0, 0);
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 93;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CGBitmapContextCreate";
        case 1: return "_CGBitmapContextGetData";
        case 2: return "_CGBitmapContextGetWidth";
        case 3: return "_CGBitmapContextGetHeight";
        case 4: return "_CGBitmapContextGetBytesPerRow";
        case 5: return "_CGBitmapContextGetBitsPerComponent";
        case 6: return "_CGBitmapContextGetBitsPerPixel";
        case 7: return "_CGBitmapContextGetBitmapInfo";
        case 8: return "_CGBitmapContextGetAlphaInfo";
        case 9: return "_CGBitmapContextGetColorSpace";
        case 10: return "_CGContextGetTypeID";
        case 11: return "_CGContextRetain";
        case 12: return "_CGContextRelease";
        case 13: return "_CGContextSetRGBFillColor";
        case 14: return "_CGContextSetGrayFillColor";
        case 15: return "_CGContextSetAlpha";
        case 16: return "_CGContextSetShouldAntialias";
        case 17: return "_CGContextSetAllowsAntialiasing";
        case 18: return "_CGContextGetCTM";
        case 19: return "_CGContextConcatCTM";
        case 20: return "_CGContextTranslateCTM";
        case 21: return "_CGContextScaleCTM";
        case 22: return "_CGContextRotateCTM";
        case 23: return "_CGContextSaveGState";
        case 24: return "_CGContextRestoreGState";
        case 25: return "_CGContextFillRect";
        case 26: return "_CGContextFillRects";
        case 27: return "_CGContextClearRect";
        case 28: return "_CGContextFillEllipseInRect";
        case 29: return "_CGContextSetRGBStrokeColor";
        case 30: return "_CGContextSetGrayStrokeColor";
        case 31: return "_CGContextSetCMYKFillColor";
        case 32: return "_CGContextSetCMYKStrokeColor";
        case 33: return "_CGContextSetFillColorWithColor";
        case 34: return "_CGContextSetStrokeColorWithColor";
        case 35: return "_CGContextSetFillColorSpace";
        case 36: return "_CGContextSetStrokeColorSpace";
        case 37: return "_CGContextSetFillColor";
        case 38: return "_CGContextSetStrokeColor";
        case 39: return "_CGContextSetLineWidth";
        case 40: return "_CGContextSetLineCap";
        case 41: return "_CGContextSetLineJoin";
        case 42: return "_CGContextSetMiterLimit";
        case 43: return "_CGContextSetLineDash";
        case 44: return "_CGContextSetFlatness";
        case 45: return "_CGContextBeginPath";
        case 46: return "_CGContextMoveToPoint";
        case 47: return "_CGContextAddLineToPoint";
        case 48: return "_CGContextAddCurveToPoint";
        case 49: return "_CGContextAddQuadCurveToPoint";
        case 50: return "_CGContextClosePath";
        case 51: return "_CGContextAddRect";
        case 52: return "_CGContextAddRects";
        case 53: return "_CGContextAddLines";
        case 54: return "_CGContextAddEllipseInRect";
        case 55: return "_CGContextAddArc";
        case 56: return "_CGContextAddArcToPoint";
        case 57: return "_CGContextAddPath";
        case 58: return "_CGContextCopyPath";
        case 59: return "_CGContextIsPathEmpty";
        case 60: return "_CGContextGetPathCurrentPoint";
        case 61: return "_CGContextGetPathBoundingBox";
        case 62: return "_CGContextPathContainsPoint";
        case 63: return "_CGContextDrawPath";
        case 64: return "_CGContextFillPath";
        case 65: return "_CGContextEOFillPath";
        case 66: return "_CGContextStrokePath";
        case 67: return "_CGContextStrokeRect";
        case 68: return "_CGContextStrokeRectWithWidth";
        case 69: return "_CGContextStrokeEllipseInRect";
        case 70: return "_CGContextStrokeLineSegments";
        case 71: return "_CGContextClip";
        case 72: return "_CGContextEOClip";
        case 73: return "_CGContextClipToRect";
        case 74: return "_CGContextClipToRects";
        case 75: return "_CGContextGetClipBoundingBox";
        case 76: return "_CGContextDrawLinearGradient";
        case 77: return "_CGContextDrawRadialGradient";
        case 78: return "_CGBitmapContextCreateImage";
        case 79: return "_CGContextSetInterpolationQuality";
        case 80: return "_CGContextGetInterpolationQuality";
        case 81: return "_CGContextDrawImage";
        case 82: return "_CGContextSetBlendMode";
        case 83: return "_CGContextSetShadow";
        case 84: return "_CGContextSetShadowWithColor";
        case 85: return "_CGContextBeginTransparencyLayer";
        case 86: return "_CGContextBeginTransparencyLayerWithRect";
        case 87: return "_CGContextEndTransparencyLayer";
        case 88: return "_CGContextSetTextMatrix";
        case 89: return "_CGContextGetTextMatrix";
        case 90: return "_CGContextSetTextPosition";
        case 91: return "_CGContextGetTextPosition";
        case 92: return "_CGContextSetTextDrawingMode";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CGBitmapContextCreate);
        case 1: return base.fn_addr(quasar_CGBitmapContextGetData);
        case 2: return base.fn_addr(quasar_CGBitmapContextGetWidth);
        case 3: return base.fn_addr(quasar_CGBitmapContextGetHeight);
        case 4: return base.fn_addr(quasar_CGBitmapContextGetBytesPerRow);
        case 5: return base.fn_addr(quasar_CGBitmapContextGetBitsPerComponent);
        case 6: return base.fn_addr(quasar_CGBitmapContextGetBitsPerPixel);
        case 7: return base.fn_addr(quasar_CGBitmapContextGetBitmapInfo);
        case 8: return base.fn_addr(quasar_CGBitmapContextGetAlphaInfo);
        case 9: return base.fn_addr(quasar_CGBitmapContextGetColorSpace);
        case 10: return base.fn_addr(quasar_CGContextGetTypeID);
        case 11: return base.fn_addr(quasar_CGContextRetain);
        case 12: return base.fn_addr(quasar_CGContextRelease);
        case 13: return base.fn_addr(quasar_CGContextSetRGBFillColor);
        case 14: return base.fn_addr(quasar_CGContextSetGrayFillColor);
        case 15: return base.fn_addr(quasar_CGContextSetAlpha);
        case 16: return base.fn_addr(quasar_CGContextSetShouldAntialias);
        case 17: return base.fn_addr(quasar_CGContextSetAllowsAntialiasing);
        case 18: return base.fn_addr(quasar_CGContextGetCTM);
        case 19: return base.fn_addr(quasar_CGContextConcatCTM);
        case 20: return base.fn_addr(quasar_CGContextTranslateCTM);
        case 21: return base.fn_addr(quasar_CGContextScaleCTM);
        case 22: return base.fn_addr(quasar_CGContextRotateCTM);
        case 23: return base.fn_addr(quasar_CGContextSaveGState);
        case 24: return base.fn_addr(quasar_CGContextRestoreGState);
        case 25: return base.fn_addr(quasar_CGContextFillRect);
        case 26: return base.fn_addr(quasar_CGContextFillRects);
        case 27: return base.fn_addr(quasar_CGContextClearRect);
        case 28: return base.fn_addr(quasar_CGContextFillEllipseInRect);
        case 29: return base.fn_addr(quasar_CGContextSetRGBStrokeColor);
        case 30: return base.fn_addr(quasar_CGContextSetGrayStrokeColor);
        case 31: return base.fn_addr(quasar_CGContextSetCMYKFillColor);
        case 32: return base.fn_addr(quasar_CGContextSetCMYKStrokeColor);
        case 33: return base.fn_addr(quasar_CGContextSetFillColorWithColor);
        case 34: return base.fn_addr(quasar_CGContextSetStrokeColorWithColor);
        case 35: return base.fn_addr(quasar_CGContextSetFillColorSpace);
        case 36: return base.fn_addr(quasar_CGContextSetStrokeColorSpace);
        case 37: return base.fn_addr(quasar_CGContextSetFillColor);
        case 38: return base.fn_addr(quasar_CGContextSetStrokeColor);
        case 39: return base.fn_addr(quasar_CGContextSetLineWidth);
        case 40: return base.fn_addr(quasar_CGContextSetLineCap);
        case 41: return base.fn_addr(quasar_CGContextSetLineJoin);
        case 42: return base.fn_addr(quasar_CGContextSetMiterLimit);
        case 43: return base.fn_addr(quasar_CGContextSetLineDash);
        case 44: return base.fn_addr(quasar_CGContextSetFlatness);
        case 45: return base.fn_addr(quasar_CGContextBeginPath);
        case 46: return base.fn_addr(quasar_CGContextMoveToPoint);
        case 47: return base.fn_addr(quasar_CGContextAddLineToPoint);
        case 48: return base.fn_addr(quasar_CGContextAddCurveToPoint);
        case 49: return base.fn_addr(quasar_CGContextAddQuadCurveToPoint);
        case 50: return base.fn_addr(quasar_CGContextClosePath);
        case 51: return base.fn_addr(quasar_CGContextAddRect);
        case 52: return base.fn_addr(quasar_CGContextAddRects);
        case 53: return base.fn_addr(quasar_CGContextAddLines);
        case 54: return base.fn_addr(quasar_CGContextAddEllipseInRect);
        case 55: return base.fn_addr(quasar_CGContextAddArc);
        case 56: return base.fn_addr(quasar_CGContextAddArcToPoint);
        case 57: return base.fn_addr(quasar_CGContextAddPath);
        case 58: return base.fn_addr(quasar_CGContextCopyPath);
        case 59: return base.fn_addr(quasar_CGContextIsPathEmpty);
        case 60: return base.fn_addr(quasar_CGContextGetPathCurrentPoint);
        case 61: return base.fn_addr(quasar_CGContextGetPathBoundingBox);
        case 62: return base.fn_addr(quasar_CGContextPathContainsPoint);
        case 63: return base.fn_addr(quasar_CGContextDrawPath);
        case 64: return base.fn_addr(quasar_CGContextFillPath);
        case 65: return base.fn_addr(quasar_CGContextEOFillPath);
        case 66: return base.fn_addr(quasar_CGContextStrokePath);
        case 67: return base.fn_addr(quasar_CGContextStrokeRect);
        case 68: return base.fn_addr(quasar_CGContextStrokeRectWithWidth);
        case 69: return base.fn_addr(quasar_CGContextStrokeEllipseInRect);
        case 70: return base.fn_addr(quasar_CGContextStrokeLineSegments);
        case 71: return base.fn_addr(quasar_CGContextClip);
        case 72: return base.fn_addr(quasar_CGContextEOClip);
        case 73: return base.fn_addr(quasar_CGContextClipToRect);
        case 74: return base.fn_addr(quasar_CGContextClipToRects);
        case 75: return base.fn_addr(quasar_CGContextGetClipBoundingBox);
        case 76: return base.fn_addr(quasar_CGContextDrawLinearGradient);
        case 77: return base.fn_addr(quasar_CGContextDrawRadialGradient);
        case 78: return base.fn_addr(quasar_CGBitmapContextCreateImage);
        case 79: return base.fn_addr(quasar_CGContextSetInterpolationQuality);
        case 80: return base.fn_addr(quasar_CGContextGetInterpolationQuality);
        case 81: return base.fn_addr(quasar_CGContextDrawImage);
        case 82: return base.fn_addr(quasar_CGContextSetBlendMode);
        case 83: return base.fn_addr(quasar_CGContextSetShadow);
        case 84: return base.fn_addr(quasar_CGContextSetShadowWithColor);
        case 85: return base.fn_addr(quasar_CGContextBeginTransparencyLayer);
        case 86: return base.fn_addr(quasar_CGContextBeginTransparencyLayerWithRect);
        case 87: return base.fn_addr(quasar_CGContextEndTransparencyLayer);
        case 88: return base.fn_addr(quasar_CGContextSetTextMatrix);
        case 89: return base.fn_addr(quasar_CGContextGetTextMatrix);
        case 90: return base.fn_addr(quasar_CGContextSetTextPosition);
        case 91: return base.fn_addr(quasar_CGContextGetTextPosition);
        case 92: return base.fn_addr(quasar_CGContextSetTextDrawingMode);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
