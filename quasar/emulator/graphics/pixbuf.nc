// emulator.graphics.pixbuf: JPEG reading and writing through gdk-pixbuf,
// loaded with dlopen on first use (docs/APPKIT.md AD-4, A2).
//
// libjpeg reports errors by longjmp out of its callback, which cannot
// unwind through NovaC frames; gdk-pixbuf wraps libjpeg and reports
// errors as GError values instead, so Quasar uses it for JPEG. PNG is
// cairo's (graphics/cairo.nc). Without libgdk_pixbuf-2.0.so.0 (or when
// QUASAR_PIXBUF_LIBRARY names a missing file, in the tests) JPEG images
// cannot be read or written; available() is false and why() says so.
//
// Calls go through cairo.call (six integers, eight doubles) except
// gdk_pixbuf_save_to_bufferv's seven arguments, through call8: eight
// integers, the last two on the stack, which the callee reads as its
// seventh argument and ignores beyond.
@mode(controlled) module emulator.graphics.pixbuf;
import emulator.core.log;
import emulator.graphics.cairo;
import emulator.libraries.cf.base;

extern "C" {
    c_void* dlopen(const c_char* name, c_int flags);
    c_void* dlsym(c_void* handle, const c_char* name);
    c_int pthread_once(c_int* once, @callconv(c) void fn() init);
    c_char* getenv(const c_char* name);
}

constexpr u32 NFN = 16;

str<'static> fn_name(u32 i) {
    switch (i) {
        case 0: return "gdk_pixbuf_loader_new_with_type";
        case 1: return "gdk_pixbuf_loader_write";
        case 2: return "gdk_pixbuf_loader_close";
        case 3: return "gdk_pixbuf_loader_get_pixbuf";
        case 4: return "gdk_pixbuf_get_width";
        case 5: return "gdk_pixbuf_get_height";
        case 6: return "gdk_pixbuf_get_rowstride";
        case 7: return "gdk_pixbuf_get_n_channels";
        case 8: return "gdk_pixbuf_get_has_alpha";
        case 9: return "gdk_pixbuf_get_pixels";
        case 10: return "gdk_pixbuf_get_bits_per_sample";
        case 11: return "gdk_pixbuf_new";
        case 12: return "gdk_pixbuf_save_to_bufferv";
        case 13: return "g_object_unref";
        case 14: return "g_error_free";
        case 15: return "g_free";
        default: return "";
    }
}

static u64[16] FNS = {};
static c_int ONCE = 0;
static bool READY = false;
static u32 WHY = 0;

const c_char* cname(str n, u8[64]& buf) {
    for (usize i = 0; i < n.len && i < 63; i++) (*buf)[i] = n[i];
    (*buf)[n.len < 63 ? n.len : 63] = 0;
    unsafe { return ptr_cast::<const c_char*>(&(*buf)[0]); }
}

extern "C" void quasar_pixbuf_load() {
    u8[64] buf = {};
    unsafe {
        const c_char* other = getenv(cname("QUASAR_PIXBUF_LIBRARY", &mut buf));
        c_void* h = other != null ? dlopen(other, 2) : dlopen(cname("libgdk_pixbuf-2.0.so.0", &mut buf), 2);
        if (h == null) {
            WHY = 1;
            return;
        }
        for (u32 i = 0; i < NFN; i++) {
            c_void* p = dlsym(h, cname(fn_name(i), &mut buf));
            if (p == null) {
                WHY = 2;
                return;
            }
            FNS[usize(i)] = u64(addr(p));
        }
        READY = true;
    }
}

public bool available() {
    unsafe {
        c_int ignored = pthread_once(&mut ONCE, quasar_pixbuf_load);
        return READY;
    }
}

public str<'static> why() {
    unsafe {
        if (WHY == 1) return "gdk-pixbuf (libgdk_pixbuf-2.0.so.0, or QUASAR_PIXBUF_LIBRARY) could not be loaded; install the libgdk-pixbuf-2.0-0 package (docs/APPKIT.md A2)";
        if (WHY == 2) return "libgdk_pixbuf-2.0.so.0 lacks a function Quasar uses";
    }
    return "";
}

u64 fnat(u32 i) { unsafe { return FNS[usize(i)]; } }

u64 c(u32 i, u64 a, u64 b, u64 d, u64 e, u64 f) {
    return cairo.call(fnat(i), a, b, d, e, f, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
}

extern "C" u64 quasar_pixbuf_pick8(u64 a, u64 b, u64 c, u64 d, u64 e, u64 f, u64 g, u64 h) { return a; }

u64 call8(u64 f, u64 a, u64 b, u64 cc, u64 d, u64 e, u64 g, u64 h, u64 k) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64, u64, u64) p = quasar_pixbuf_pick8;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a, b, cc, d, e, g, h, k); }
}

void drop_error(u64 err) {
    if (err != 0) u64 r = c(14, err, 0, 0, 0, 0);
}

// ---- reading ------------------------------------------------------------------------------------

// The JPEG in n bytes at p as a new cairo image surface (premultiplied
// ARGB, or RGB24 when the image has no alpha), or 0 when it cannot be
// read: not a JPEG, damaged, or gdk-pixbuf missing.
public u64 decode_jpeg(u64 p, u64 n) {
    if (!available() || !cairo.available()) return 0;
    u64[1] err = {0};
    u8[64] tb = {};
    u64 loader = 0;
    unsafe { loader = c(0, u64(addr(cname("jpeg", &mut tb))), u64(addr(&mut err[0])), 0, 0, 0); }
    if (loader == 0) {
        drop_error(err[0]);
        return 0;
    }
    bool ok = false;
    unsafe { ok = (c(1, loader, p, n, u64(addr(&mut err[0])), 0) & 0xffffffff) != 0; }
    u64[1] err2 = {0};
    bool closed = false;
    unsafe { closed = (c(2, loader, u64(addr(&mut err2[0])), 0, 0, 0) & 0xffffffff) != 0; }
    drop_error(err[0]);
    drop_error(err2[0]);
    u64 pb = ok && closed ? c(3, loader, 0, 0, 0, 0) : 0;
    u64 s = 0;
    if (pb != 0) s = from_pixbuf(pb);
    u64 r = c(13, loader, 0, 0, 0, 0);
    return s;
}

u64 from_pixbuf(u64 pb) {
    u64 w = c(4, pb, 0, 0, 0, 0) & 0xffffffff;
    u64 h = c(5, pb, 0, 0, 0, 0) & 0xffffffff;
    u64 stride = c(6, pb, 0, 0, 0, 0) & 0xffffffff;
    u64 nch = c(7, pb, 0, 0, 0, 0) & 0xffffffff;
    bool alpha = (c(8, pb, 0, 0, 0, 0) & 0xffffffff) != 0;
    u64 bits = c(10, pb, 0, 0, 0, 0) & 0xffffffff;
    u64 px = c(9, pb, 0, 0, 0, 0);
    if (w == 0 || h == 0 || bits != 8 || px == 0 || (nch != 3 && nch != 4)) return 0;
    u64 s = cairo.image_surface(alpha ? cairo.FORMAT_ARGB32 : cairo.FORMAT_RGB24, w, h);
    if (s == 0) return 0;
    cairo.flush(s);
    u64 dst = cairo.surface_data(s);
    u64 ds = cairo.surface_stride(s);
    for (u64 y = 0; y < h; y++) {
        for (u64 x = 0; x < w; x++) {
            u64 q = px + y * stride + x * nch;
            u32 r = u32(base.load8(q));
            u32 g = u32(base.load8(q + 1));
            u32 b = u32(base.load8(q + 2));
            u32 a = alpha ? u32(base.load8(q + 3)) : 255;
            if (a != 255) {
                // gdk-pixbuf's alpha is not premultiplied; cairo's is.
                r = (r * a + 127) / 255;
                g = (g * a + 127) / 255;
                b = (b * a + 127) / 255;
            }
            base.store32(dst + y * ds + x * 4, (a << 24) | (r << 16) | (g << 8) | b);
        }
    }
    cairo.mark_dirty(s);
    return s;
}

// ---- writing -------------------------------------------------------------------------------------

// Encodes cairo image surface s (ARGB32 or RGB24) as a JPEG of the given
// quality (0...1); the bytes are passed to sink(closure, bytes, n). JPEG
// has no alpha: partly transparent pixels are written as they are
// composited over black. false when it cannot be written.
public bool encode_jpeg(u64 s, f64 quality, u64 sink, u64 closure) {
    if (!available()) return false;
    u64 w = cairo.surface_width(s);
    u64 h = cairo.surface_height(s);
    u64 pb = c(11, 0, 0, 8, w, h);   // GDK_COLORSPACE_RGB, no alpha, 8 bits
    if (pb == 0) return false;
    u64 px = c(9, pb, 0, 0, 0, 0);
    u64 stride = c(6, pb, 0, 0, 0, 0) & 0xffffffff;
    cairo.flush(s);
    u64 src = cairo.surface_data(s);
    u64 ss = cairo.surface_stride(s);
    for (u64 y = 0; y < h; y++) {
        for (u64 x = 0; x < w; x++) {
            u32 v = base.load32(src + y * ss + x * 4);
            u64 q = px + y * stride + x * 3;
            base.store8(q, u8((v >> 16) & 0xff));
            base.store8(q + 1, u8((v >> 8) & 0xff));
            base.store8(q + 2, u8(v & 0xff));
        }
    }
    f64 qv = quality * 100.0 + 0.5;
    if (qv < 1.0) qv = 1.0;
    if (qv > 100.0) qv = 100.0;
    u64 qi = u64(qv);
    u8[8] qtext = {};
    u64 k = 0;
    if (qi >= 100) {
        qtext[0] = u8('1');
        qtext[1] = u8('0');
        qtext[2] = u8('0');
    } else if (qi >= 10) {
        qtext[0] = u8(48 + qi / 10);
        qtext[1] = u8(48 + qi % 10);
    } else {
        qtext[0] = u8(48 + qi);
    }
    u8[64] tb = {};
    u8[64] kb = {};
    u64[2] keys = {0, 0};
    u64[2] values = {0, 0};
    u64[1] out = {0};
    u64[1] size = {0};
    u64[1] err = {0};
    bool ok = false;
    unsafe {
        keys[0] = u64(addr(cname("quality", &mut kb)));
        values[0] = u64(addr(&qtext[0]));
        ok = (call8(fnat(12), pb, u64(addr(&mut out[0])), u64(addr(&mut size[0])), u64(addr(cname("jpeg", &mut tb))),
                    u64(addr(&keys[0])), u64(addr(&values[0])), u64(addr(&mut err[0])), 0) & 0xffffffff) != 0;
    }
    if (ok && out[0] != 0) {
        u64 r = base.call3(sink, closure, out[0], size[0]);
    }
    drop_error(err[0]);
    if (out[0] != 0) u64 r = c(15, out[0], 0, 0, 0, 0);
    u64 r2 = c(13, pb, 0, 0, 0, 0);
    return ok;
}
