// emulator.graphics.image: CGDataProvider and CGImage (docs/FRAMEWORKS.md
// §6, docs/APPKIT.md A2).
//
// A data provider holds bytes: the caller's (with a release callback), a
// CFData's (retained), or a file's (read when the provider is made).
//
// An image keeps the format it was described with (size, bits, bytes per
// row, colour space, bitmap info) and its data provider, as CGImage's
// getters report them, and a cairo image surface (premultiplied ARGB, or
// RGB24 when opaque) converted from them when it is made, which is what
// drawing uses. Images made by Quasar (CGBitmapContextCreateImage, ImageIO)
// get a provider holding a copy of their pixels in the reported format.
//
// CGImageCreate accepts 8 bits per component: RGB in 32 bits (alpha
// premultiplied, not premultiplied or skipped, first or last, default,
// big- or little-endian order) or 24 bits (no alpha); gray in 8 bits (no
// alpha) or 16 bits (alpha last, premultiplied or not). Other formats,
// too little data, and CMYK spaces give NULL with a warning. A decode
// array is ignored with a warning.
@mode(controlled) module emulator.graphics.image;
import emulator.core.log;
import emulator.graphics.cairo;
import emulator.graphics.color;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.url;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    c_long read(c_int fd, u8* buf, c_ulong n);
    c_int close(c_int fd);
    c_int* __errno_location();
    f64 floor(f64 x);
    f64 ceil(f64 x);
}

public constexpr u64 TYPE_PROVIDER = 45;
public constexpr u64 TYPE_IMAGE = 46;

constexpr u32 ALPHA_NONE = 0;
constexpr u32 ALPHA_PREMULTIPLIED_LAST = 1;
constexpr u32 ALPHA_PREMULTIPLIED_FIRST = 2;
constexpr u32 ALPHA_LAST = 3;
constexpr u32 ALPHA_FIRST = 4;
constexpr u32 ALPHA_NONE_SKIP_LAST = 5;
constexpr u32 ALPHA_NONE_SKIP_FIRST = 6;
constexpr u32 ALPHA_MASK = 0x1f;
constexpr u32 ORDER_MASK = 0x7000;
constexpr u32 ORDER_32_LITTLE = 0x2000;
constexpr u32 ORDER_32_BIG = 0x4000;

// The format of the images Quasar makes itself: cairo's.
public constexpr u32 INFO_ARGB = 0x2002;   // premultiplied first, 32-bit little-endian
public constexpr u32 INFO_XRGB = 0x2006;   // skipped first, 32-bit little-endian

// ---- data providers ------------------------------------------------------------------------------

// +16 bytes, +24 size, +32 1 when Quasar owns the bytes, +40 release
// callback, +48 its info, +56 a CFData (retained) or 0.
constexpr usize PROVIDER_SIZE = 64;

public bool is_provider(u64 p) { return base.type_of(p) == TYPE_PROVIDER; }
public u64 provider_bytes(u64 p) { return base.load64(p + 16); }
public u64 provider_size(u64 p) { return base.load64(p + 24); }

u64 make_provider(u64 bytes, u64 size, bool owned) {
    u64 p = base.create(TYPE_PROVIDER, PROVIDER_SIZE, 0);
    base.store64(p + 16, bytes);
    base.store64(p + 24, size);
    base.store64(p + 32, owned ? 1 : 0);
    return p;
}

// A provider holding a copy of n bytes at src.
public u64 provider_copy(u64 src, u64 n) {
    u64 b = base.mem_alloc(usize(n == 0 ? 1 : n));
    if (n > 0) base.copy(b, src, usize(n));
    return make_provider(b, n, true);
}

public extern "C" u64 quasar_CGDataProviderGetTypeID() { return TYPE_PROVIDER; }

public extern "C" u64 quasar_CGDataProviderCreateWithData(u64 info, u64 bytes, u64 size, u64 release) {
    if (bytes == 0 && size != 0) return 0;
    u64 p = make_provider(bytes, size, false);
    base.store64(p + 40, release);
    base.store64(p + 48, info);
    return p;
}

public extern "C" u64 quasar_CGDataProviderCreateWithCFData(u64 d) {
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) return 0;
    base.retain(d);
    u64 p = make_provider(cfdata.bytes(d), u64(cfdata.length(d)), false);
    base.store64(p + 56, d);
    return p;
}

// The whole file at NUL-terminated path into new memory; 0 when it cannot
// be read (errno set).
public u64 read_path(u64 path, u64& size) {
    c_int fd = -1;
    unsafe { fd = open(ptr_from_addr::<c_char>(usize(path)), 0x80000); }   // O_RDONLY | O_CLOEXEC
    if (fd < 0) return 0;
    u64 cap = 65536;
    u64 n = 0;
    u64 b = base.mem_alloc(usize(cap));
    while (true) {
        if (n == cap) {
            cap = cap * 2;
            b = base.mem_grow(b, usize(cap));
        }
        c_long r = 0;
        unsafe { r = read(fd, ptr_from_addr::<u8>(usize(b + n)), c_ulong(cap - n)); }
        if (r < 0) {
            i32 e = 0;
            unsafe { e = i32(*__errno_location()); }
            if (e == 4) continue;
            unsafe { c_int ignored = close(fd); }
            base.mem_free(b);
            return 0;
        }
        if (r == 0) break;
        n = n + u64(r);
    }
    unsafe { c_int ignored = close(fd); }
    *size = n;
    return b;
}

// The file system path of file URL u, NUL-terminated, in b; false when u
// is not a file URL.
public bool url_path(u64 u, buf.Buf& b) {
    if (!url.is_url(u)) return false;
    if (!url.file_path_into(u, b)) return false;
    buf.byte(b, 0);
    return true;
}

u64 provider_from_path(u64 path) {
    u64[1] size = {0};
    u64 bytes = 0;
    unsafe { bytes = read_path(path, &mut size[0]); }
    if (bytes == 0) return 0;
    return make_provider(bytes, size[0], true);
}

public extern "C" u64 quasar_CGDataProviderCreateWithURL(u64 u) {
    buf.Buf b = buf.make();
    u64 p = 0;
    if (url_path(u, &mut b)) p = provider_from_path(b.p);
    buf.release(&mut b);
    return p;
}

public extern "C" u64 quasar_CGDataProviderCreateWithFilename(u64 path) {
    if (path == 0) return 0;
    return provider_from_path(path);
}

public extern "C" u64 quasar_CGDataProviderCopyData(u64 p) {
    if (!is_provider(p)) return 0;
    return cfdata.quasar_CFDataCreate(0, provider_bytes(p), i64(provider_size(p)));
}

public extern "C" u64 quasar_CGDataProviderRetain(u64 p) {
    if (p != 0) base.retain(p);
    return p;
}

public extern "C" void quasar_CGDataProviderRelease(u64 p) {
    if (p != 0) object.release(p);
}

public extern "C" void quasar_cg_provider_finalize(u64 p) {
    u64 release = base.load64(p + 40);
    if (release != 0) u64 r = base.call3(release, base.load64(p + 48), provider_bytes(p), provider_size(p));
    if (base.load64(p + 32) != 0) base.mem_free(provider_bytes(p));
    if (base.load64(p + 56) != 0) object.release(base.load64(p + 56));
}

// ---- images ------------------------------------------------------------------------------------------

// +16 width, +24 height, +32 bits per component, +40 bits per pixel, +48
// bytes per row, +56 colour space (retained), +64 bitmap info, +72 data
// provider (retained), +80 the cairo surface (owned), +88 interpolate,
// +96 rendering intent.
constexpr usize IMAGE_SIZE = 104;

public bool is_image(u64 i) { return base.type_of(i) == TYPE_IMAGE; }
public u64 width(u64 i) { return base.load64(i + 16); }
public u64 height(u64 i) { return base.load64(i + 24); }
public u64 surface(u64 i) { return base.load64(i + 80); }
public bool interpolates(u64 i) { return base.load64(i + 88) != 0; }
public bool opaque(u64 i) { return cairo.surface_format(surface(i)) == cairo.FORMAT_RGB24; }

public u64 make(u64 w, u64 h, u64 bpc, u64 bpp, u64 row, u64 space, u32 info, u64 provider, u64 surf) {
    u64 i = base.create(TYPE_IMAGE, IMAGE_SIZE, 0);
    base.store64(i + 16, w);
    base.store64(i + 24, h);
    base.store64(i + 32, bpc);
    base.store64(i + 40, bpp);
    base.store64(i + 48, row);
    base.retain(space);
    base.store64(i + 56, space);
    base.store64(i + 64, u64(info));
    base.retain(provider);
    base.store64(i + 72, provider);
    base.store64(i + 80, surf);
    base.store64(i + 88, 1);
    return i;
}

// An image of a cairo surface (ARGB32 or RGB24, taken over), in cairo's
// own format: device RGB, 32 bits, its provider a copy of the pixels.
public u64 from_surface(u64 surf) {
    cairo.flush(surf);
    u64 w = cairo.surface_width(surf);
    u64 h = cairo.surface_height(surf);
    u64 stride = cairo.surface_stride(surf);
    bool opaque = cairo.surface_format(surf) == cairo.FORMAT_RGB24;
    u64 prov = provider_copy(cairo.surface_data(surf), stride * h);
    u64 space = color.make_space(color.MODEL_RGB, 0);
    u64 i = make(w, h, 8, 32, stride, space, opaque ? INFO_XRGB : INFO_ARGB, prov, surf);
    object.release(space);
    object.release(prov);
    return i;
}

// Any cairo image surface as a new ARGB32 or RGB24 one (cairo may read
// 16-bit PNG files into floating-point formats); s is destroyed.
public u64 normalize(u64 s) {
    u64 f = cairo.surface_format(s);
    if (f == cairo.FORMAT_ARGB32 || f == cairo.FORMAT_RGB24) return s;
    u64 n = cairo.image_surface(cairo.FORMAT_ARGB32, cairo.surface_width(s), cairo.surface_height(s));
    if (n != 0) {
        u64 cr = cairo.create(n);
        cairo.set_operator(cr, cairo.OPERATOR_SOURCE);
        cairo.set_source_surface(cr, s, 0.0, 0.0);
        cairo.paint(cr);
        cairo.destroy(cr);
        cairo.flush(n);
    }
    cairo.surface_destroy(s);
    return n;
}

void refuse(str why) {
    log.warn("CGImageCreate: unsupported image: {} (docs/FRAMEWORKS.md §6)", why);
}

u32 premul(u32 v, u32 a) { return (v * a + 127) / 255; }

public extern "C" u64 quasar_CGImageCreate(u64 w, u64 h, u64 bpc, u64 bpp, u64 row, u64 space, u32 info, u64 provider, u64 decode,
                                    u64 interpolate, i32 intent) {
    if (w == 0 || h == 0 || w > 32767 || h > 32767) {
        refuse("width or height is 0 or more than 32767");
        return 0;
    }
    if (!color.is_space(space) || !is_provider(provider)) {
        refuse("no colour space or data provider");
        return 0;
    }
    if (!cairo.available()) {
        log.warn("CGImageCreate: {}", cairo.why());
        return 0;
    }
    u64 model = color.space_model(space);
    u32 alpha = info & ALPHA_MASK;
    u32 order = info & ORDER_MASK;
    if (bpc != 8) {
        refuse("only 8 bits per component are supported");
        return 0;
    }
    // Byte offsets of r, g, b (or gray) and alpha (0xff: none) in a pixel.
    u64 r = 0;
    u64 g = 0;
    u64 b = 0;
    u64 a = 0xff;
    bool premultiplied = true;
    u64 bytes = bpp / 8;
    if (model == color.MODEL_GRAY) {
        if (bpp == 8 && alpha == ALPHA_NONE && order == 0) {
            a = 0xff;
        } else if (bpp == 16 && (alpha == ALPHA_PREMULTIPLIED_LAST || alpha == ALPHA_LAST) && order == 0) {
            a = 1;
            premultiplied = alpha == ALPHA_PREMULTIPLIED_LAST;
        } else {
            refuse("gray images need 8 bits without alpha or 16 with alpha last");
            return 0;
        }
    } else if (model == color.MODEL_RGB) {
        if (bpp == 24 && alpha == ALPHA_NONE && order == 0) {
            r = 0; g = 1; b = 2;
        } else if (bpp == 32 && alpha >= 1 && alpha <= 6) {
            if (alpha == ALPHA_PREMULTIPLIED_LAST || alpha == ALPHA_LAST || alpha == ALPHA_NONE_SKIP_LAST) {
                r = 0; g = 1; b = 2; a = 3;
            } else {
                a = 0; r = 1; g = 2; b = 3;
            }
            if (order == ORDER_32_LITTLE) {
                r = 3 - r; g = 3 - g; b = 3 - b; a = 3 - a;
            } else if (order != 0 && order != ORDER_32_BIG) {
                refuse("only 32-bit big- or little-endian byte orders are supported");
                return 0;
            }
            if (alpha == ALPHA_NONE_SKIP_LAST || alpha == ALPHA_NONE_SKIP_FIRST) a = 0xff;
            premultiplied = alpha == ALPHA_PREMULTIPLIED_LAST || alpha == ALPHA_PREMULTIPLIED_FIRST;
        } else {
            refuse("RGB images need 32 bits per pixel (with alpha or skipped alpha) or 24 without alpha");
            return 0;
        }
    } else {
        refuse("CMYK images are not supported");
        return 0;
    }
    if (row < w * bytes) {
        refuse("bytesPerRow is smaller than the width");
        return 0;
    }
    if (provider_size(provider) < row * (h - 1) + w * bytes) {
        refuse("the data provider holds too few bytes");
        return 0;
    }
    if (decode != 0) log.warn("CGImageCreate: a decode array is ignored (docs/FRAMEWORKS.md §6)");
    u64 surf = cairo.image_surface(a == 0xff ? cairo.FORMAT_RGB24 : cairo.FORMAT_ARGB32, w, h);
    if (surf == 0) {
        refuse("cairo cannot make an image this large");
        return 0;
    }
    cairo.flush(surf);
    u64 dst = cairo.surface_data(surf);
    u64 ds = cairo.surface_stride(surf);
    u64 src = provider_bytes(provider);
    bool gray = model == color.MODEL_GRAY;
    for (u64 y = 0; y < h; y++) {
        for (u64 x = 0; x < w; x++) {
            u64 p = src + y * row + x * bytes;
            u32 rv = u32(base.load8(p + r));
            u32 gv = gray ? rv : u32(base.load8(p + g));
            u32 bv = gray ? rv : u32(base.load8(p + b));
            u32 av = a == 0xff ? 255 : u32(base.load8(p + a));
            if (!premultiplied && av != 255) {
                rv = premul(rv, av);
                gv = premul(gv, av);
                bv = premul(bv, av);
            }
            base.store32(dst + y * ds + x * 4, (av << 24) | (rv << 16) | (gv << 8) | bv);
        }
    }
    cairo.mark_dirty(surf);
    u64 img = make(w, h, bpc, bpp, row, space, info, provider, surf);
    base.store64(img + 88, base.boolean(interpolate) ? 1 : 0);
    base.store64(img + 96, u64(base.int32(u64(intent))));
    return img;
}

public extern "C" u64 quasar_CGImageCreateCopy(u64 i) {
    if (!is_image(i)) return 0;
    base.retain(i);   // images are immutable
    return i;
}

public extern "C" u64 quasar_CGImageCreateWithImageInRect(u64 i, geometry.Rect rect) {
    if (!is_image(i) || geometry.is_null(rect)) return 0;
    geometry.Rect r = geometry.standardize(rect);
    f64 x0 = 0.0;
    f64 y0 = 0.0;
    f64 x1 = 0.0;
    f64 y1 = 0.0;
    unsafe {
        x0 = floor(r.origin.x);
        y0 = floor(r.origin.y);
        x1 = ceil(r.origin.x + r.size.width);
        y1 = ceil(r.origin.y + r.size.height);
    }
    if (x0 < 0.0) x0 = 0.0;
    if (y0 < 0.0) y0 = 0.0;
    if (x1 > f64(width(i))) x1 = f64(width(i));
    if (y1 > f64(height(i))) y1 = f64(height(i));
    if (x1 <= x0 || y1 <= y0) return 0;
    u64 w = u64(x1 - x0);
    u64 h = u64(y1 - y0);
    u64 src = surface(i);
    u64 f = cairo.surface_format(src);
    u64 n = cairo.image_surface(f, w, h);
    if (n == 0) return 0;
    cairo.flush(src);
    cairo.flush(n);
    // The rectangle is in the image's own coordinates: rows from the top.
    u64 ss = cairo.surface_stride(src);
    u64 ns = cairo.surface_stride(n);
    for (u64 y = 0; y < h; y++) {
        base.copy(cairo.surface_data(n) + y * ns, cairo.surface_data(src) + (y + u64(y0)) * ss + u64(x0) * 4, usize(w * 4));
    }
    cairo.mark_dirty(n);
    return from_surface(n);
}

public extern "C" u64 quasar_CGImageGetTypeID() { return TYPE_IMAGE; }
public extern "C" u64 quasar_CGImageGetWidth(u64 i) { return is_image(i) ? width(i) : 0; }
public extern "C" u64 quasar_CGImageGetHeight(u64 i) { return is_image(i) ? height(i) : 0; }
public extern "C" u64 quasar_CGImageGetBitsPerComponent(u64 i) { return is_image(i) ? base.load64(i + 32) : 0; }
public extern "C" u64 quasar_CGImageGetBitsPerPixel(u64 i) { return is_image(i) ? base.load64(i + 40) : 0; }
public extern "C" u64 quasar_CGImageGetBytesPerRow(u64 i) { return is_image(i) ? base.load64(i + 48) : 0; }
public extern "C" u64 quasar_CGImageGetColorSpace(u64 i) { return is_image(i) ? base.load64(i + 56) : 0; }
public extern "C" u32 quasar_CGImageGetBitmapInfo(u64 i) { return is_image(i) ? u32(base.load64(i + 64)) : 0; }
public extern "C" u32 quasar_CGImageGetAlphaInfo(u64 i) { return is_image(i) ? u32(base.load64(i + 64)) & ALPHA_MASK : 0; }
public extern "C" u64 quasar_CGImageGetDataProvider(u64 i) { return is_image(i) ? base.load64(i + 72) : 0; }
public extern "C" u64 quasar_CGImageGetShouldInterpolate(u64 i) { return is_image(i) && interpolates(i) ? 1 : 0; }
public extern "C" i32 quasar_CGImageGetRenderingIntent(u64 i) { return is_image(i) ? base.int32(base.load64(i + 96)) : 0; }
public extern "C" u64 quasar_CGImageIsMask(u64 i) { return 0; }

public extern "C" u64 quasar_CGImageRetain(u64 i) {
    if (i != 0) base.retain(i);
    return i;
}

public extern "C" void quasar_CGImageRelease(u64 i) {
    if (i != 0) object.release(i);
}

public extern "C" void quasar_cg_image_finalize(u64 i) {
    object.release(base.load64(i + 56));
    object.release(base.load64(i + 72));
    if (surface(i) != 0) cairo.surface_destroy(surface(i));
}

public void init() {
    base.register(TYPE_PROVIDER, "CGDataProvider", base.fn_addr(quasar_cg_provider_finalize), 0, 0, 0);
    base.register(TYPE_IMAGE, "CGImage", base.fn_addr(quasar_cg_image_finalize), 0, 0, 0);
}

public constexpr u32 COUNT = 26;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CGDataProviderGetTypeID";
        case 1: return "_CGDataProviderCreateWithData";
        case 2: return "_CGDataProviderCreateWithCFData";
        case 3: return "_CGDataProviderCreateWithURL";
        case 4: return "_CGDataProviderCreateWithFilename";
        case 5: return "_CGDataProviderCopyData";
        case 6: return "_CGDataProviderRetain";
        case 7: return "_CGDataProviderRelease";
        case 8: return "_CGImageCreate";
        case 9: return "_CGImageCreateCopy";
        case 10: return "_CGImageCreateWithImageInRect";
        case 11: return "_CGImageGetTypeID";
        case 12: return "_CGImageGetWidth";
        case 13: return "_CGImageGetHeight";
        case 14: return "_CGImageGetBitsPerComponent";
        case 15: return "_CGImageGetBitsPerPixel";
        case 16: return "_CGImageGetBytesPerRow";
        case 17: return "_CGImageGetColorSpace";
        case 18: return "_CGImageGetBitmapInfo";
        case 19: return "_CGImageGetAlphaInfo";
        case 20: return "_CGImageGetDataProvider";
        case 21: return "_CGImageGetShouldInterpolate";
        case 22: return "_CGImageGetRenderingIntent";
        case 23: return "_CGImageIsMask";
        case 24: return "_CGImageRetain";
        case 25: return "_CGImageRelease";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CGDataProviderGetTypeID);
        case 1: return base.fn_addr(quasar_CGDataProviderCreateWithData);
        case 2: return base.fn_addr(quasar_CGDataProviderCreateWithCFData);
        case 3: return base.fn_addr(quasar_CGDataProviderCreateWithURL);
        case 4: return base.fn_addr(quasar_CGDataProviderCreateWithFilename);
        case 5: return base.fn_addr(quasar_CGDataProviderCopyData);
        case 6: return base.fn_addr(quasar_CGDataProviderRetain);
        case 7: return base.fn_addr(quasar_CGDataProviderRelease);
        case 8: return base.fn_addr(quasar_CGImageCreate);
        case 9: return base.fn_addr(quasar_CGImageCreateCopy);
        case 10: return base.fn_addr(quasar_CGImageCreateWithImageInRect);
        case 11: return base.fn_addr(quasar_CGImageGetTypeID);
        case 12: return base.fn_addr(quasar_CGImageGetWidth);
        case 13: return base.fn_addr(quasar_CGImageGetHeight);
        case 14: return base.fn_addr(quasar_CGImageGetBitsPerComponent);
        case 15: return base.fn_addr(quasar_CGImageGetBitsPerPixel);
        case 16: return base.fn_addr(quasar_CGImageGetBytesPerRow);
        case 17: return base.fn_addr(quasar_CGImageGetColorSpace);
        case 18: return base.fn_addr(quasar_CGImageGetBitmapInfo);
        case 19: return base.fn_addr(quasar_CGImageGetAlphaInfo);
        case 20: return base.fn_addr(quasar_CGImageGetDataProvider);
        case 21: return base.fn_addr(quasar_CGImageGetShouldInterpolate);
        case 22: return base.fn_addr(quasar_CGImageGetRenderingIntent);
        case 23: return base.fn_addr(quasar_CGImageIsMask);
        case 24: return base.fn_addr(quasar_CGImageRetain);
        case 25: return base.fn_addr(quasar_CGImageRelease);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
