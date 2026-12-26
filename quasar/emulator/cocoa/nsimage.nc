// emulator.cocoa.nsimage: NSImage, NSImageRep and NSBitmapImageRep
// (docs/FRAMEWORKS.md §7b, docs/APPKIT.md A4), from AppKit's
// documentation.
//
// A bitmap representation is an RGBA bitmap context (8 bits a component,
// premultiplied alpha last), whatever it was made from: a CGImage, PNG or
// JPEG data (ImageIO, A2), or nothing (initWithBitmapDataPlanes: with
// NULL planes, cleared). Its pixels are read and written with
// colorAtX:y: and setColor:atX:y: (y = 0 is the top row) and through
// bitmapData; representationUsingType:properties: writes PNG or JPEG.
// graphicsContextWithBitmapImageRep: draws into it (unflipped).
//
// An image has a size in points and at most one bitmap representation
// (scale 1: a point is a pixel). lockFocus makes one of the image's size
// when there is none and draws into it until unlockFocus; an image made
// with imageWithSize:flipped:drawingHandler: runs its handler when it is
// first drawn or asked for its CGImage. imageNamed: looks in the main
// bundle's resources (name, or name.png, name.jpg, name.jpeg) and keeps
// what it found; setName: registers an image under a name.
//
// Drawing: drawInRect: and drawAtPoint:... with respectFlipped (and
// drawInRect:, which respects it) draw the image upright in a flipped
// context; drawInRect:fromRect:operation:fraction: does not, as on macOS.
// fromRect NSZeroRect is the whole image. The fraction is the alpha.
//
// Not done: TIFF (TIFFRepresentation is nil), PDF and EPS
// representations, several representations per image, template
// tinting, image resizing hints (capInsets, resizingMode).
@mode(controlled) module emulator.cocoa.nsimage;
import emulator.cocoa.nscolor;
import emulator.cocoa.textkit;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.color;
import emulator.graphics.geometry;
import emulator.graphics.image;
import emulator.graphics.imageio;
import emulator.libraries.cf.base;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

static u64[3] CLS = {};   // NSImage, NSImageRep, NSBitmapImageRep
public u64 image_class() { unsafe { return CLS[0]; } }
public u64 rep_class() { unsafe { return CLS[2]; } }

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
u64 sel(str s) { return fbase.sel(s); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }

// ---- NSBitmapImageRep ---------------------------------------------------------------------
//
// +8 the bitmap context (retained), +16 width and +24 height in pixels,
// +32 and +40 the size in points.
public constexpr u32 REP_SIZE = 48;
public u64 rep_context(u64 r) { return base.load64(r + 8); }
public u64 rep_width(u64 r) { return base.load64(r + 16); }
public u64 rep_height(u64 r) { return base.load64(r + 24); }
public bool is_rep(u64 r) { return r != 0 && rep_class() != 0 && fbase.kind_of(r, rep_class()); }

// A cleared RGBA context of w × h pixels (+1), or 0 (cairo missing, or a
// size of 0 or beyond 16384).
public u64 new_context(u64 w, u64 h) {
    if (w == 0 || h == 0 || w > 16384 || h > 16384) return 0;
    u64 space = color.quasar_CGColorSpaceCreateDeviceRGB();
    u64 c = bitmap.quasar_CGBitmapContextCreate(0, w, h, 8, w * 4, space, 1);
    color.quasar_CGColorSpaceRelease(space);
    return c;
}
// Fills r with a context of w × h (+1 kept), its size in points the same.
bool rep_setup(u64 r, u64 w, u64 h) {
    u64 c = new_context(w, h);
    if (c == 0) return false;
    base.store64(r + 8, c);
    base.store64(r + 16, w);
    base.store64(r + 24, h);
    setf(r, 32, f64(w));
    setf(r, 40, f64(h));
    return true;
}
// Copies img's pixels into r.
bool rep_from_image(u64 r, u64 img) {
    if (!image.is_image(img)) return false;
    u64 w = image.quasar_CGImageGetWidth(img);
    u64 h = image.quasar_CGImageGetHeight(img);
    if (!rep_setup(r, w, h)) return false;
    u64 c = rep_context(r);
    bitmap.quasar_CGContextSetBlendMode(c, 17);
    bitmap.quasar_CGContextDrawImage(c, rect(0.0, 0.0, f64(w), f64(h)), img);
    bitmap.quasar_CGContextSetBlendMode(c, 0);
    return true;
}
// The first image in PNG or JPEG data (+1), or 0.
u64 decode(u64 d) {
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) return 0;
    u64 src = imageio.quasar_CGImageSourceCreateWithData(d, 0);
    if (src == 0) return 0;
    u64 img = imageio.quasar_CGImageSourceCreateImageAtIndex(src, 0, 0);
    object.release(src);
    return img;
}
u64 new_rep() { return nsobject.create(rep_class(), 0); }
// A cleared rep of w × h pixels (autoreleased), or 0.
public u64 make_rep(u64 w, u64 h) {
    u64 r = new_rep();
    if (!rep_setup(r, w, h)) {
        nsobject.dispose(r);
        return 0;
    }
    return fbase.ar(r);
}

public extern "C" u64 quasar_NSBitmapImageRep_initWithCGImage(u64 r, u64 cmd, u64 img) {
    if (!rep_from_image(r, img)) {
        fbase.release(r);
        return 0;
    }
    return r;
}
public extern "C" u64 quasar_NSBitmapImageRep_initWithData(u64 r, u64 cmd, u64 d) {
    u64 img = decode(d);
    if (img == 0) {
        fbase.release(r);
        return 0;
    }
    bool ok = rep_from_image(r, img);
    object.release(img);
    if (!ok) {
        fbase.release(r);
        return 0;
    }
    return r;
}
public extern "C" u64 quasar_NSBitmapImageRep_imageRepWithData(u64 c, u64 cmd, u64 d) {
    u64 r = quasar_NSBitmapImageRep_initWithData(nsobject.create(c, 0), cmd, d);
    return r == 0 ? 0 : fbase.ar(r);
}
// Only the layout Quasar keeps is accepted: NULL planes (Quasar's own
// buffer), 8 bits a sample, 3 or 4 samples, not planar, an RGB colour
// space name; the row bytes and bits per pixel may be 0 or what that
// layout has. Anything else gives nil with a warning.
public extern "C" u64 quasar_NSBitmapImageRep_initWithPlanes(u64 r, u64 cmd, u64 planes, i64 w, i64 h, i64 bps, i64 spp, u8 alpha, u8 planar, u64 space, i64 row, i64 bpp) {
    bool ok = (planes == 0 || base.load64(planes) == 0) && w > 0 && h > 0 && bps == 8 && (spp == 3 || spp == 4) && planar == 0 &&
              (row == 0 || row == w * 4) && (bpp == 0 || bpp == 32);
    if (!ok) {
        log.warn("-[NSBitmapImageRep initWithBitmapDataPlanes:...]: Quasar keeps 8-bit RGBA bitmaps it allocates itself; this layout is not provided");
        fbase.release(r);
        return 0;
    }
    if (!rep_setup(r, u64(w), u64(h))) {
        fbase.release(r);
        return 0;
    }
    return r;
}
public extern "C" void quasar_NSBitmapImageRep_dealloc(u64 r, u64 cmd) {
    if (rep_context(r) != 0) object.release(rep_context(r));
    nsobject.dispose(r);
}
public extern "C" i64 quasar_NSBitmapImageRep_pixelsWide(u64 r, u64 cmd) { return i64(rep_width(r)); }
public extern "C" i64 quasar_NSBitmapImageRep_pixelsHigh(u64 r, u64 cmd) { return i64(rep_height(r)); }
public extern "C" geometry.Size quasar_NSBitmapImageRep_size(u64 r, u64 cmd) { return geometry.Size{getf(r, 32), getf(r, 40)}; }
public extern "C" void quasar_NSBitmapImageRep_setSize(u64 r, u64 cmd, geometry.Size s) { setf(r, 32, s.width); setf(r, 40, s.height); }
public extern "C" i64 quasar_NSBitmapImageRep_bitsPerPixel(u64 r, u64 cmd) { return 32; }
public extern "C" i64 quasar_NSBitmapImageRep_bitsPerSample(u64 r, u64 cmd) { return 8; }
public extern "C" i64 quasar_NSBitmapImageRep_samplesPerPixel(u64 r, u64 cmd) { return 4; }
public extern "C" u8 quasar_NSBitmapImageRep_hasAlpha(u64 r, u64 cmd) { return 1; }
public extern "C" u8 quasar_NSBitmapImageRep_isPlanar(u64 r, u64 cmd) { return 0; }
public extern "C" i64 quasar_NSBitmapImageRep_bytesPerRow(u64 r, u64 cmd) { return i64(bitmap.quasar_CGBitmapContextGetBytesPerRow(rep_context(r))); }
// NSBitmapFormat: 0 (alpha last, premultiplied, integer samples).
public extern "C" u64 quasar_NSBitmapImageRep_bitmapFormat(u64 r, u64 cmd) { return 0; }
public extern "C" u64 quasar_NSBitmapImageRep_bitmapData(u64 r, u64 cmd) { return bitmap.quasar_CGBitmapContextGetData(rep_context(r)); }
public extern "C" u64 quasar_NSBitmapImageRep_CGImage(u64 r, u64 cmd) { return fbase.ar(bitmap.quasar_CGBitmapContextCreateImage(rep_context(r))); }

u64 pixel(u64 r, i64 x, i64 y) {
    if (x < 0 || y < 0 || u64(x) >= rep_width(r) || u64(y) >= rep_height(r)) return 0;
    return bitmap.quasar_CGBitmapContextGetData(rep_context(r)) + u64(y) * u64(quasar_NSBitmapImageRep_bytesPerRow(r, 0)) + u64(x) * 4;
}
// The colour at (x, y) without premultiplication; nil outside the image.
public extern "C" u64 quasar_NSBitmapImageRep_colorAt(u64 r, u64 cmd, i64 x, i64 y) {
    u64 p = pixel(r, x, y);
    if (p == 0) return 0;
    f64 a = f64(base.load8(p + 3)) / 255.0;
    f64[3] c = {0.0, 0.0, 0.0};
    for (u64 k = 0; k < 3; k++) {
        f64 v = f64(base.load8(p + k)) / 255.0;
        c[usize(k)] = a > 0.0 ? v / a : 0.0;
    }
    return nscolor.quasar_NSColor_rgba(nscolor.color_class(), 0, c[0], c[1], c[2], a);
}
public extern "C" void quasar_NSBitmapImageRep_setColorAt(u64 r, u64 cmd, u64 col, i64 x, i64 y) {
    u64 p = pixel(r, x, y);
    if (p == 0 || !nscolor.is_color(col)) return;
    f64[4] c = {0.0, 0.0, 0.0, 1.0};
    nscolor.rgba(col, &mut c);
    for (u64 k = 0; k < 3; k++) base.store8(p + k, u8(c[usize(k)] * c[3] * 255.0 + 0.5));
    base.store8(p + 3, u8(c[3] * 255.0 + 0.5));
}
// getPixel:atX:y: and setPixel:atX:y: take NSUInteger samples (RGBA,
// premultiplied, 0–255).
public extern "C" void quasar_NSBitmapImageRep_getPixel(u64 r, u64 cmd, u64 out, i64 x, i64 y) {
    u64 p = pixel(r, x, y);
    if (p == 0 || out == 0) return;
    for (u64 k = 0; k < 4; k++) base.store64(out + k * 8, u64(base.load8(p + k)));
}
public extern "C" void quasar_NSBitmapImageRep_setPixel(u64 r, u64 cmd, u64 v, i64 x, i64 y) {
    u64 p = pixel(r, x, y);
    if (p == 0 || v == 0) return;
    for (u64 k = 0; k < 4; k++) {
        u64 s = base.load64(v + k * 8);
        base.store8(p + k, u8(s > 255 ? 255 : s));
    }
}
// NSBitmapImageFileType: TIFF 0, BMP 1, GIF 2, JPEG 3, PNG 4, JPEG 2000 5.
// JPEG and PNG only; the properties are not read except
// NSImageCompressionFactor for JPEG (passed to ImageIO as its quality).
public extern "C" u64 quasar_NSBitmapImageRep_representation(u64 r, u64 cmd, u64 type, u64 props) {
    if (type != 3 && type != 4) {
        log.warn("-[NSBitmapImageRep representationUsingType:properties:]: only PNG and JPEG are written (type {})", type);
        return 0;
    }
    u64 img = bitmap.quasar_CGBitmapContextCreateImage(rep_context(r));
    if (img == 0) return 0;
    f64 quality = 0.9;
    if (type == 3 && props != 0 && base.type_of(props) == base.TYPE_DICTIONARY) {
        u64 k = string.from_str("NSImageCompressionFactor");
        u64 q = dictionary.quasar_CFDictionaryGetValue(props, k);
        object.release(k);
        if (q != 0 && base.type_of(q) == base.TYPE_NUMBER) quality = number.as_double(q);
    }
    u64 d = imageio.encode(type == 4 ? imageio.KIND_PNG : imageio.KIND_JPEG, img, quality);
    object.release(img);
    if (d == 0) return 0;
    return fbase.ar(d);
}
public extern "C" u64 quasar_NSBitmapImageRep_TIFF(u64 r, u64 cmd) { return 0; }
public extern "C" u8 quasar_NSBitmapImageRep_drawInRect(u64 r, u64 cmd, geometry.Rect dst) {
    u64 cg = textkit.current_cg();
    if (cg == 0) return 0;
    u64 img = bitmap.quasar_CGBitmapContextCreateImage(rep_context(r));
    bitmap.quasar_CGContextDrawImage(cg, dst, img);
    object.release(img);
    return 1;
}
public extern "C" u8 quasar_NSBitmapImageRep_draw(u64 r, u64 cmd) {
    return quasar_NSBitmapImageRep_drawInRect(r, cmd, rect(0.0, 0.0, getf(r, 32), getf(r, 40)));
}

// +[NSGraphicsContext graphicsContextWithBitmapImageRep:].
public extern "C" u64 quasar_NSGraphicsContext_withBitmapImageRep(u64 c, u64 cmd, u64 r) {
    if (!is_rep(r)) return 0;
    return textkit.quasar_NSGraphicsContext_withCGContext(c, cmd, rep_context(r), 0);
}

// ---- NSImage ------------------------------------------------------------------------------
//
// +8 width, +16 height (points), +24 the representation (retained, or 0),
// +32 the name (retained, or 0), +40 the context saved by lockFocus (+1),
// +48 1 while focused, +56 the drawing handler (a copied block, or 0),
// +64 1 when the handler draws flipped, +72 template flag.
public constexpr u32 IMAGE_SIZE = 80;
u64 rep_of(u64 i) { return base.load64(i + 24); }
public bool is_image(u64 o) { return o != 0 && image_class() != 0 && fbase.kind_of(o, image_class()); }

void set_rep(u64 i, u64 r) {
    if (r != 0) fbase.retain(r);
    if (rep_of(i) != 0) fbase.release(rep_of(i));
    base.store64(i + 24, r);
}
// An image initialized from a CGImage (+1 consumed or not: img is borrowed).
u64 init_with_cg(u64 i, u64 img) {
    u64 r = quasar_NSBitmapImageRep_initWithCGImage(new_rep(), 0, img);
    if (r == 0) {
        fbase.release(i);
        return 0;
    }
    set_rep(i, r);
    fbase.release(r);
    setf(i, 8, f64(rep_width(r)));
    setf(i, 16, f64(rep_height(r)));
    return i;
}

public extern "C" u64 quasar_NSImage_initWithSize(u64 i, u64 cmd, geometry.Size s) {
    setf(i, 8, s.width);
    setf(i, 16, s.height);
    return i;
}
public extern "C" u64 quasar_NSImage_initWithData(u64 i, u64 cmd, u64 d) {
    u64 img = decode(d);
    if (img == 0) {
        fbase.release(i);
        return 0;
    }
    u64 r = init_with_cg(i, img);
    object.release(img);
    return r;
}
public extern "C" u64 quasar_NSImage_initWithContentsOfFile(u64 i, u64 cmd, u64 p) {
    u64 d = 0;
    if (p != 0) d = fbase.send1(fbase.cls(fbase.NSDATA), sel("dataWithContentsOfFile:"), p);
    return quasar_NSImage_initWithData(i, cmd, d);
}
public extern "C" u64 quasar_NSImage_initWithContentsOfURL(u64 i, u64 cmd, u64 u) {
    u64 d = 0;
    if (u != 0) d = fbase.send1(fbase.cls(fbase.NSDATA), sel("dataWithContentsOfURL:"), u);
    return quasar_NSImage_initWithData(i, cmd, d);
}
// A zero size takes the CGImage's pixels as points.
public extern "C" u64 quasar_NSImage_initWithCGImage(u64 i, u64 cmd, u64 img, geometry.Size s) {
    u64 r = init_with_cg(i, img);
    if (r != 0 && s.width > 0.0 && s.height > 0.0) {
        setf(r, 8, s.width);
        setf(r, 16, s.height);
    }
    return r;
}
public extern "C" u64 quasar_NSImage_imageWithSize(u64 c, u64 cmd, geometry.Size s, u8 flipped, u64 block) {
    u64 i = nsobject.create(c, 0);
    setf(i, 8, s.width);
    setf(i, 16, s.height);
    if (block != 0) base.store64(i + 56, fbase.send0(block, sel("copy")));
    base.store64(i + 64, flipped != 0 ? 1 : 0);
    return fbase.ar(i);
}
public extern "C" void quasar_NSImage_dealloc(u64 i, u64 cmd) {
    if (rep_of(i) != 0) fbase.release(rep_of(i));
    if (base.load64(i + 32) != 0) fbase.release(base.load64(i + 32));
    if (base.load64(i + 56) != 0) fbase.release(base.load64(i + 56));
    if (base.load64(i + 40) != 0) fbase.release(base.load64(i + 40));
    nsobject.dispose(i);
}
public extern "C" geometry.Size quasar_NSImage_size(u64 i, u64 cmd) { return geometry.Size{getf(i, 8), getf(i, 16)}; }
public extern "C" void quasar_NSImage_setSize(u64 i, u64 cmd, geometry.Size s) { setf(i, 8, s.width); setf(i, 16, s.height); }
public extern "C" u8 quasar_NSImage_isValid(u64 i, u64 cmd) { return rep_of(i) != 0 || base.load64(i + 56) != 0 || (getf(i, 8) > 0.0 && getf(i, 16) > 0.0) ? 1 : 0; }
public extern "C" u8 quasar_NSImage_isTemplate(u64 i, u64 cmd) { return u8(base.load64(i + 72)); }
public extern "C" void quasar_NSImage_setTemplate(u64 i, u64 cmd, u8 v) { base.store64(i + 72, v != 0 ? 1 : 0); }
public extern "C" u64 quasar_NSImage_representations(u64 i, u64 cmd) {
    ensure(i);
    u64 a = fbase.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    if (rep_of(i) != 0) {
        u64 x = fbase.send1(a, sel("addObject:"), rep_of(i));
    }
    return a;
}
// One representation: a later one replaces it.
public extern "C" void quasar_NSImage_addRepresentation(u64 i, u64 cmd, u64 r) {
    if (!is_rep(r)) return;
    set_rep(i, r);
    if (getf(i, 8) <= 0.0 || getf(i, 16) <= 0.0) {
        setf(i, 8, getf(r, 32));
        setf(i, 16, getf(r, 40));
    }
}
public extern "C" void quasar_NSImage_removeRepresentation(u64 i, u64 cmd, u64 r) {
    if (r != 0 && r == rep_of(i)) set_rep(i, 0);
}
public extern "C" u64 quasar_NSImage_TIFF(u64 i, u64 cmd) { return 0; }

// The representation, made by running the drawing handler when there is
// one and no representation yet.
void ensure(u64 i) {
    if (rep_of(i) != 0) return;
    u64 h = base.load64(i + 56);
    if (h == 0) return;
    u64 w = u64(getf(i, 8) + 0.5);
    u64 ht = u64(getf(i, 16) + 0.5);
    u64 r = new_rep();
    if (!rep_setup(r, w, ht)) {
        fbase.release(r);
        return;
    }
    bool flipped = base.load64(i + 64) != 0;
    u64 cg = rep_context(r);
    if (flipped) {
        bitmap.quasar_CGContextTranslateCTM(cg, 0.0, f64(ht));
        bitmap.quasar_CGContextScaleCTM(cg, 1.0, -1.0);
    }
    u64 gc = textkit.quasar_NSGraphicsContext_withCGContext(textkit.context_class(), 0, cg, flipped ? 1 : 0);
    textkit.quasar_NSGraphicsContext_saveGraphicsState(0, 0);
    textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, gc);
    @callconv(c) u8 fn(u64, geometry.Rect) call = quasar_nsimage_handler_stub;
    unsafe { *ptr_from_addr::<u64>(addr(&mut call)) = base.load64(h + 16); }
    u8 ok = 0;
    unsafe { ok = call(h, rect(0.0, 0.0, getf(i, 8), getf(i, 16))); }
    textkit.quasar_NSGraphicsContext_restoreGraphicsState(0, 0);
    set_rep(i, r);
    fbase.release(r);
}
extern "C" u8 quasar_nsimage_handler_stub(u64 b, geometry.Rect r) { return 0; }

public extern "C" void quasar_NSImage_lockFocusFlipped(u64 i, u64 cmd, u8 flipped) {
    if (base.load64(i + 48) != 0) {
        log.warn("-[NSImage lockFocus]: already focused");
        return;
    }
    ensure(i);
    if (rep_of(i) == 0) {
        u64 r = new_rep();
        if (!rep_setup(r, u64(getf(i, 8) + 0.5), u64(getf(i, 16) + 0.5))) {
            fbase.release(r);
            log.warn("-[NSImage lockFocus]: the image has no size; nothing will be drawn");
            return;
        }
        set_rep(i, r);
        fbase.release(r);
    }
    u64 cg = rep_context(rep_of(i));
    bitmap.quasar_CGContextSaveGState(cg);
    if (flipped != 0) {
        bitmap.quasar_CGContextTranslateCTM(cg, 0.0, f64(rep_height(rep_of(i))));
        bitmap.quasar_CGContextScaleCTM(cg, 1.0, -1.0);
    }
    u64 cur = textkit.current();
    base.store64(i + 40, cur == 0 ? 0 : fbase.retain(cur));
    u64 gc = textkit.quasar_NSGraphicsContext_withCGContext(textkit.context_class(), 0, cg, flipped);
    textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, gc);
    base.store64(i + 48, 1);
}
public extern "C" void quasar_NSImage_lockFocus(u64 i, u64 cmd) { quasar_NSImage_lockFocusFlipped(i, cmd, 0); }
public extern "C" void quasar_NSImage_unlockFocus(u64 i, u64 cmd) {
    if (base.load64(i + 48) == 0) {
        log.warn("-[NSImage unlockFocus]: not focused");
        return;
    }
    bitmap.quasar_CGContextRestoreGState(rep_context(rep_of(i)));
    u64 saved = base.load64(i + 40);
    textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, saved);
    if (saved != 0) fbase.release(saved);
    base.store64(i + 40, 0);
    base.store64(i + 48, 0);
}

// The image's CGImage (+0, autoreleased), or NULL when it has nothing.
u64 cg_image(u64 i) {
    ensure(i);
    if (rep_of(i) == 0) return 0;
    return bitmap.quasar_CGBitmapContextCreateImage(rep_context(rep_of(i)));
}
public extern "C" u64 quasar_NSImage_CGImageForProposedRect(u64 i, u64 cmd, u64 proposed, u64 ctx, u64 hints) {
    u64 img = cg_image(i);
    return img == 0 ? 0 : fbase.ar(img);
}

// Draws the image's part from (points, y up; zero: all of it) into dst
// with blend mode op and alpha fraction; upright when respect is set and
// the context is flipped.
void draw_image(u64 i, geometry.Rect dst, geometry.Rect from, u64 op, f64 fraction, bool respect, str what) {
    u64 cg = textkit.current_cg();
    if (cg == 0) {
        log.warn("-[NSImage {}]: there is no current graphics context; nothing drawn", what);
        return;
    }
    u64 img = cg_image(i);
    if (img == 0) return;
    f64 iw = getf(i, 8);
    f64 ih = getf(i, 16);
    u64 part = img;
    if (from.size.width > 0.0 && from.size.height > 0.0 && iw > 0.0 && ih > 0.0) {
        // Points to pixels, y down.
        f64 sx = f64(image.quasar_CGImageGetWidth(img)) / iw;
        f64 sy = f64(image.quasar_CGImageGetHeight(img)) / ih;
        geometry.Rect px = rect(from.origin.x * sx, (ih - from.origin.y - from.size.height) * sy, from.size.width * sx, from.size.height * sy);
        part = image.quasar_CGImageCreateWithImageInRect(img, px);
        if (part == 0) {
            object.release(img);
            return;
        }
    }
    bitmap.quasar_CGContextSaveGState(cg);
    bitmap.quasar_CGContextSetBlendMode(cg, textkit.blend_mode(op));
    bitmap.quasar_CGContextSetAlpha(cg, fraction);
    if (respect && textkit.current_flipped()) {
        bitmap.quasar_CGContextTranslateCTM(cg, dst.origin.x, dst.origin.y + dst.size.height);
        bitmap.quasar_CGContextScaleCTM(cg, 1.0, -1.0);
        bitmap.quasar_CGContextDrawImage(cg, rect(0.0, 0.0, dst.size.width, dst.size.height), part);
    } else {
        bitmap.quasar_CGContextDrawImage(cg, dst, part);
    }
    bitmap.quasar_CGContextRestoreGState(cg);
    if (part != img) object.release(part);
    object.release(img);
}
geometry.Rect zero_rect() { return rect(0.0, 0.0, 0.0, 0.0); }
public extern "C" void quasar_NSImage_drawInRect(u64 i, u64 cmd, geometry.Rect dst) {
    draw_image(i, dst, zero_rect(), 2, 1.0, true, "drawInRect:");
}
public extern "C" void quasar_NSImage_drawInRectFrom(u64 i, u64 cmd, geometry.Rect dst, geometry.Rect from, u64 op, f64 f) {
    draw_image(i, dst, from, op, f, false, "drawInRect:fromRect:operation:fraction:");
}
public extern "C" void quasar_NSImage_drawInRectFull(u64 i, u64 cmd, geometry.Rect dst, geometry.Rect from, u64 op, f64 f, u8 respect, u64 hints) {
    draw_image(i, dst, from, op, f, respect != 0, "drawInRect:fromRect:operation:fraction:respectFlipped:hints:");
}
// At a point: the size of fromRect (or of the image).
public extern "C" void quasar_NSImage_drawAtPoint(u64 i, u64 cmd, geometry.Point p, geometry.Rect from, u64 op, f64 f) {
    f64 w = from.size.width > 0.0 ? from.size.width : getf(i, 8);
    f64 h = from.size.height > 0.0 ? from.size.height : getf(i, 16);
    draw_image(i, rect(p.x, p.y, w, h), from, op, f, false, "drawAtPoint:fromRect:operation:fraction:");
}

// imageNamed: and the names images are registered under.
static u64 NAMED = 0;
u64 named() {
    unsafe {
        if (NAMED == 0) NAMED = fbase.send0(fbase.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), sel("alloc")), sel("init"));
        return NAMED;
    }
}
public extern "C" u64 quasar_NSImage_imageNamed(u64 c, u64 cmd, u64 n) {
    if (n == 0) return 0;
    u64 hit = fbase.send1(named(), sel("objectForKey:"), n);
    if (hit != 0) return hit;
    u64 b = fbase.send0(fbase.cls(fbase.NSBUNDLE), sel("mainBundle"));
    u64 p = dispatch.send2(b, sel("pathForResource:ofType:"), n, 0);
    for (u32 k = 0; k < 3 && p == 0; k++) {
        u64 e = string.from_str(k == 0 ? "png" : (k == 1 ? "jpg" : "jpeg"));
        p = dispatch.send2(b, sel("pathForResource:ofType:"), n, e);
        object.release(e);
    }
    if (p == 0) return 0;
    u64 i = quasar_NSImage_initWithContentsOfFile(nsobject.create(c, 0), cmd, p);
    if (i == 0) return 0;
    quasar_NSImage_setName(i, cmd, n);
    fbase.release(i);
    return fbase.send1(named(), sel("objectForKey:"), n);
}
public extern "C" u64 quasar_NSImage_name(u64 i, u64 cmd) { return base.load64(i + 32); }
// Registers the image under n (replacing another image of that name);
// nil unregisters it. NO when n is taken by another image.
public extern "C" u8 quasar_NSImage_setName(u64 i, u64 cmd, u64 n) {
    u64 old = base.load64(i + 32);
    if (old != 0) {
        u64 x = fbase.send1(named(), sel("removeObjectForKey:"), old);
        fbase.release(old);
        base.store64(i + 32, 0);
    }
    if (n == 0) return 1;
    u64 copy = fbase.send0(n, sel("copy"));
    base.store64(i + 32, copy);
    u64 y = dispatch.send2(named(), sel("setObject:forKey:"), i, copy);
    return 1;
}

// ---- installing ----------------------------------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    u64 img = fbase.define("NSImage", root, 0, IMAGE_SIZE);
    u64 base_rep = fbase.define("NSImageRep", root, 0, 8);
    u64 bir = fbase.define("NSBitmapImageRep", base_rep, 0, REP_SIZE);
    unsafe {
        CLS[0] = img;
        CLS[1] = base_rep;
        CLS[2] = bir;
    }
    fbase.im(bir, "initWithCGImage:", "@24@0:8^{CGImage=}16", base.fn_addr(quasar_NSBitmapImageRep_initWithCGImage));
    fbase.im(bir, "initWithData:", "@24@0:8@16", base.fn_addr(quasar_NSBitmapImageRep_initWithData));
    fbase.cm(bir, "imageRepWithData:", "@24@0:8@16", base.fn_addr(quasar_NSBitmapImageRep_imageRepWithData));
    fbase.im(bir, "initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:",
             "@84@0:8^*16q24q32q40q48c56c60@64q72q80", base.fn_addr(quasar_NSBitmapImageRep_initWithPlanes));
    fbase.im(bir, "dealloc", "v16@0:8", base.fn_addr(quasar_NSBitmapImageRep_dealloc));
    fbase.im(bir, "pixelsWide", "q16@0:8", base.fn_addr(quasar_NSBitmapImageRep_pixelsWide));
    fbase.im(bir, "pixelsHigh", "q16@0:8", base.fn_addr(quasar_NSBitmapImageRep_pixelsHigh));
    fbase.im(bir, "size", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSBitmapImageRep_size));
    fbase.im(bir, "setSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSBitmapImageRep_setSize));
    fbase.im(bir, "bitsPerPixel", "q16@0:8", base.fn_addr(quasar_NSBitmapImageRep_bitsPerPixel));
    fbase.im(bir, "bitsPerSample", "q16@0:8", base.fn_addr(quasar_NSBitmapImageRep_bitsPerSample));
    fbase.im(bir, "samplesPerPixel", "q16@0:8", base.fn_addr(quasar_NSBitmapImageRep_samplesPerPixel));
    fbase.im(bir, "hasAlpha", "c16@0:8", base.fn_addr(quasar_NSBitmapImageRep_hasAlpha));
    fbase.im(bir, "isPlanar", "c16@0:8", base.fn_addr(quasar_NSBitmapImageRep_isPlanar));
    fbase.im(bir, "bytesPerRow", "q16@0:8", base.fn_addr(quasar_NSBitmapImageRep_bytesPerRow));
    fbase.im(bir, "bitmapFormat", "Q16@0:8", base.fn_addr(quasar_NSBitmapImageRep_bitmapFormat));
    fbase.im(bir, "bitmapData", "*16@0:8", base.fn_addr(quasar_NSBitmapImageRep_bitmapData));
    fbase.im(bir, "CGImage", "^{CGImage=}16@0:8", base.fn_addr(quasar_NSBitmapImageRep_CGImage));
    fbase.im(bir, "colorAtX:y:", "@32@0:8q16q24", base.fn_addr(quasar_NSBitmapImageRep_colorAt));
    fbase.im(bir, "setColor:atX:y:", "v40@0:8@16q24q32", base.fn_addr(quasar_NSBitmapImageRep_setColorAt));
    fbase.im(bir, "getPixel:atX:y:", "v40@0:8^Q16q24q32", base.fn_addr(quasar_NSBitmapImageRep_getPixel));
    fbase.im(bir, "setPixel:atX:y:", "v40@0:8^Q16q24q32", base.fn_addr(quasar_NSBitmapImageRep_setPixel));
    fbase.im(bir, "representationUsingType:properties:", "@32@0:8Q16@24", base.fn_addr(quasar_NSBitmapImageRep_representation));
    fbase.im(bir, "TIFFRepresentation", "@16@0:8", base.fn_addr(quasar_NSBitmapImageRep_TIFF));
    fbase.im(bir, "draw", "c16@0:8", base.fn_addr(quasar_NSBitmapImageRep_draw));
    fbase.im(bir, "drawInRect:", "c48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBitmapImageRep_drawInRect));
    fbase.cm(textkit.context_class(), "graphicsContextWithBitmapImageRep:", "@24@0:8@16", base.fn_addr(quasar_NSGraphicsContext_withBitmapImageRep));

    fbase.cm(img, "imageNamed:", "@24@0:8@16", base.fn_addr(quasar_NSImage_imageNamed));
    fbase.cm(img, "imageWithSize:flipped:drawingHandler:", "@40@0:8{CGSize=dd}16c32@?36", base.fn_addr(quasar_NSImage_imageWithSize));
    fbase.im(img, "initWithSize:", "@32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSImage_initWithSize));
    fbase.im(img, "initWithData:", "@24@0:8@16", base.fn_addr(quasar_NSImage_initWithData));
    fbase.im(img, "initWithContentsOfFile:", "@24@0:8@16", base.fn_addr(quasar_NSImage_initWithContentsOfFile));
    fbase.im(img, "initWithContentsOfURL:", "@24@0:8@16", base.fn_addr(quasar_NSImage_initWithContentsOfURL));
    fbase.im(img, "initWithCGImage:size:", "@40@0:8^{CGImage=}16{CGSize=dd}24", base.fn_addr(quasar_NSImage_initWithCGImage));
    fbase.im(img, "dealloc", "v16@0:8", base.fn_addr(quasar_NSImage_dealloc));
    fbase.im(img, "size", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSImage_size));
    fbase.im(img, "setSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSImage_setSize));
    fbase.im(img, "isValid", "c16@0:8", base.fn_addr(quasar_NSImage_isValid));
    fbase.im(img, "isTemplate", "c16@0:8", base.fn_addr(quasar_NSImage_isTemplate));
    fbase.im(img, "setTemplate:", "v20@0:8c16", base.fn_addr(quasar_NSImage_setTemplate));
    fbase.im(img, "representations", "@16@0:8", base.fn_addr(quasar_NSImage_representations));
    fbase.im(img, "addRepresentation:", "v24@0:8@16", base.fn_addr(quasar_NSImage_addRepresentation));
    fbase.im(img, "removeRepresentation:", "v24@0:8@16", base.fn_addr(quasar_NSImage_removeRepresentation));
    fbase.im(img, "TIFFRepresentation", "@16@0:8", base.fn_addr(quasar_NSImage_TIFF));
    fbase.im(img, "lockFocus", "v16@0:8", base.fn_addr(quasar_NSImage_lockFocus));
    fbase.im(img, "lockFocusFlipped:", "v20@0:8c16", base.fn_addr(quasar_NSImage_lockFocusFlipped));
    fbase.im(img, "unlockFocus", "v16@0:8", base.fn_addr(quasar_NSImage_unlockFocus));
    fbase.im(img, "CGImageForProposedRect:context:hints:", "^{CGImage=}40@0:8^{CGRect={CGPoint=dd}{CGSize=dd}}16@24@32", base.fn_addr(quasar_NSImage_CGImageForProposedRect));
    fbase.im(img, "drawInRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSImage_drawInRect));
    fbase.im(img, "drawInRect:fromRect:operation:fraction:", "v96@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16{CGRect={CGPoint=dd}{CGSize=dd}}48Q80d88", base.fn_addr(quasar_NSImage_drawInRectFrom));
    fbase.im(img, "drawInRect:fromRect:operation:fraction:respectFlipped:hints:", "v108@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16{CGRect={CGPoint=dd}{CGSize=dd}}48Q80d88c96@100", base.fn_addr(quasar_NSImage_drawInRectFull));
    fbase.im(img, "drawAtPoint:fromRect:operation:fraction:", "v80@0:8{CGPoint=dd}16{CGRect={CGPoint=dd}{CGSize=dd}}32Q64d72", base.fn_addr(quasar_NSImage_drawAtPoint));
    fbase.im(img, "name", "@16@0:8", base.fn_addr(quasar_NSImage_name));
    fbase.im(img, "setName:", "c24@0:8@16", base.fn_addr(quasar_NSImage_setName));
}

// ---- exports ----------------------------------------------------------------------------

public constexpr u32 COUNT = 7;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSImage";
        case 1: return "_OBJC_CLASS_$_NSImageRep";
        case 2: return "_OBJC_CLASS_$_NSBitmapImageRep";
        case 3: return "_OBJC_METACLASS_$_NSImage";
        case 4: return "_OBJC_METACLASS_$_NSImageRep";
        case 5: return "_OBJC_METACLASS_$_NSBitmapImageRep";
        case 6: return "_NSImageCompressionFactor";
        default: return "";
    }
}
// The property key, an immortal string (made on first use).
static u64 FACTOR = 0;
static u64 FACTOR_CELL = 0;
public u64 address(u32 i) {
    unsafe {
        if (i == 6) {
            if (FACTOR == 0) {
                FACTOR = string.from_str("NSImageCompressionFactor");
                base.store32(FACTOR + 12, 0xffffffff);
            }
            FACTOR_CELL = FACTOR;
            return u64(addr(&FACTOR_CELL));
        }
        if (i < 3) return CLS[usize(i)];
        u64 c = CLS[usize(i - 3)];
        return c == 0 ? 0 : classes.isa(c);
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
public bool is_data(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}
