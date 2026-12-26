// emulator.graphics.cairo: cairo, loaded with dlopen on first use
// (docs/APPKIT.md AD-2, AD-4).
//
// CoreGraphics's objects, state and paths are Quasar's; cairo only
// rasterizes. `quasar` is not linked against cairo: libcairo.so.2 is
// opened the first time a bitmap context is made, so programs that never
// draw do not need it. When it is missing or older than 1.16, available()
// is false and why() says so; CGBitmapContextCreate then returns NULL with
// that message. QUASAR_CAIRO_LIBRARY names another file to load instead
// (a cairo of one's own; the tests use a missing file).
//
// Calls. Every cairo function used here takes at most six integer or
// pointer arguments and at most eight double arguments. In the System V
// x86-64 convention these travel in separate registers (rdi..r9 and
// xmm0..xmm7), and a callee ignores registers it does not read, so one
// function-pointer type, call(f, six integers, eight doubles), calls any
// of them; integer results come back in rax. The wrappers below give each
// function its own signature.
@mode(controlled) module emulator.graphics.cairo;
import emulator.core.log;
import emulator.libraries.cf.base;

extern "C" {
    c_void* dlopen(const c_char* name, c_int flags);
    c_void* dlsym(c_void* handle, const c_char* name);
    c_int pthread_once(c_int* once, @callconv(c) void fn() init);
    c_char* getenv(const c_char* name);
}

// The functions used, by index.
constexpr u32 NFN = 64;

str<'static> fn_name(u32 i) {
    switch (i) {
        case 0: return "cairo_version";
        case 1: return "cairo_image_surface_create";
        case 2: return "cairo_image_surface_create_for_data";
        case 3: return "cairo_image_surface_get_data";
        case 4: return "cairo_image_surface_get_stride";
        case 5: return "cairo_surface_flush";
        case 6: return "cairo_surface_mark_dirty";
        case 7: return "cairo_surface_destroy";
        case 8: return "cairo_surface_status";
        case 9: return "cairo_create";
        case 10: return "cairo_destroy";
        case 11: return "cairo_status";
        case 12: return "cairo_save";
        case 13: return "cairo_restore";
        case 14: return "cairo_set_source_rgba";
        case 15: return "cairo_set_antialias";
        case 16: return "cairo_set_operator";
        case 17: return "cairo_set_matrix";
        case 18: return "cairo_identity_matrix";
        case 19: return "cairo_new_path";
        case 20: return "cairo_move_to";
        case 21: return "cairo_line_to";
        case 22: return "cairo_curve_to";
        case 23: return "cairo_close_path";
        case 24: return "cairo_rectangle";
        case 25: return "cairo_arc";
        case 26: return "cairo_fill";
        case 27: return "cairo_stroke";
        case 28: return "cairo_clip";
        case 29: return "cairo_set_fill_rule";
        case 30: return "cairo_set_line_width";
        case 31: return "cairo_set_line_cap";
        case 32: return "cairo_set_line_join";
        case 33: return "cairo_set_miter_limit";
        case 34: return "cairo_set_dash";
        case 35: return "cairo_paint";
        case 36: return "cairo_paint_with_alpha";
        case 37: return "cairo_set_source";
        case 38: return "cairo_push_group";
        case 39: return "cairo_pop_group_to_source";
        case 40: return "cairo_new_sub_path";
        case 41: return "cairo_translate";
        case 42: return "cairo_scale";
        case 43: return "cairo_set_tolerance";
        case 44: return "cairo_mask";
        case 45: return "cairo_pattern_destroy";
        case 46: return "cairo_set_source_surface";
        case 47: return "cairo_pattern_create_linear";
        case 48: return "cairo_pattern_create_radial";
        case 49: return "cairo_pattern_add_color_stop_rgba";
        case 50: return "cairo_pattern_set_extend";
        case 51: return "cairo_in_fill";
        case 52: return "cairo_in_stroke";
        case 53: return "cairo_clip_extents";
        case 54: return "cairo_pattern_status";
        case 55: return "cairo_get_matrix";
        case 56: return "cairo_image_surface_create_from_png_stream";
        case 57: return "cairo_surface_write_to_png_stream";
        case 58: return "cairo_image_surface_get_width";
        case 59: return "cairo_image_surface_get_height";
        case 60: return "cairo_image_surface_get_format";
        case 61: return "cairo_pattern_set_filter";
        case 62: return "cairo_get_source";
        case 63: return "cairo_rectangle_list_destroy";
        default: return "";
    }
}

static u64[64] FNS = {};
static c_int ONCE = 0;
static bool READY = false;
static u64 VERSION = 0;
static u32 WHY = 0;   // 1 not found, 2 a function missing, 3 too old

// NUL-terminates n into buf.
const c_char* cname(str n, u8[64]& buf) {
    for (usize i = 0; i < n.len && i < 63; i++) (*buf)[i] = n[i];
    (*buf)[n.len < 63 ? n.len : 63] = 0;
    unsafe { return ptr_cast::<const c_char*>(&(*buf)[0]); }
}

extern "C" void quasar_cairo_load() {
    u8[64] buf = {};
    unsafe {
        const c_char* other = getenv(cname("QUASAR_CAIRO_LIBRARY", &mut buf));
        c_void* h = other != null ? dlopen(other, 2) : dlopen(cname("libcairo.so.2", &mut buf), 2);   // RTLD_NOW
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
        VERSION = call(FNS[0], 0, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0) & 0xffffffff;
        if (VERSION < 11600) {
            WHY = 3;
            return;
        }
        READY = true;
    }
}

// Whether cairo is loaded (loading it the first time).
public bool available() {
    unsafe {
        c_int ignored = pthread_once(&mut ONCE, quasar_cairo_load);
        return READY;
    }
}

// Why cairo is not available.
public str<'static> why() {
    unsafe {
        if (WHY == 1) return "cairo (libcairo.so.2, or QUASAR_CAIRO_LIBRARY) could not be loaded; install the libcairo2 package (docs/APPKIT.md AD-4)";
        if (WHY == 2) return "libcairo.so.2 lacks a function Quasar uses (cairo 1.16 or later is needed)";
        if (WHY == 3) return "cairo 1.16 or later is needed";
    }
    return "";
}

// cairo_version(): major * 10000 + minor * 100 + micro.
public u64 version() { unsafe { return VERSION; } }

extern "C" u64 quasar_cairo_pick(u64 a, u64 b, u64 c, u64 d, u64 e, u64 f, f64 x0, f64 x1, f64 x2, f64 x3, f64 x4, f64 x5, f64 x6, f64 x7) { return a; }

public u64 call(u64 f, u64 a, u64 b, u64 c, u64 d, u64 e, u64 g, f64 x0, f64 x1, f64 x2, f64 x3, f64 x4, f64 x5, f64 x6, f64 x7) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64, f64, f64, f64, f64, f64, f64, f64, f64) p = quasar_cairo_pick;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a, b, c, d, e, g, x0, x1, x2, x3, x4, x5, x6, x7); }
}

u64 fnat(u32 i) {
    unsafe {
        if (!READY) base.fatal("cairo is used before it was loaded");
        return FNS[usize(i)];
    }
}

u64 c0(u32 i, u64 a) { return call(fnat(i), a, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c1(u32 i, u64 a, u64 b) { return call(fnat(i), a, b, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
void d1(u32 i, u64 a, f64 x) { u64 r = call(fnat(i), a, 0, 0, 0, 0, 0, x, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
void d2(u32 i, u64 a, f64 x, f64 y) { u64 r = call(fnat(i), a, 0, 0, 0, 0, 0, x, y, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
void d4(u32 i, u64 a, f64 x, f64 y, f64 z, f64 w) { u64 r = call(fnat(i), a, 0, 0, 0, 0, 0, x, y, z, w, 0.0, 0.0, 0.0, 0.0); }

// ---- surfaces --------------------------------------------------------------------------

public constexpr u64 FORMAT_ARGB32 = 0;
public constexpr u64 FORMAT_RGB24 = 1;

// An image surface of its own (zeroed), or 0.
public u64 image_surface(u64 format, u64 w, u64 h) {
    u64 s = call(fnat(1), format, w, h, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
    if (status_of_surface(s) != 0) {
        surface_destroy(s);
        return 0;
    }
    return s;
}

// An image surface over data (stride bytes per row), or 0.
public u64 surface_for_data(u64 data, u64 format, u64 w, u64 h, u64 stride) {
    u64 s = call(fnat(2), data, format, w, h, stride, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
    if (status_of_surface(s) != 0) {
        surface_destroy(s);
        return 0;
    }
    return s;
}

public u64 surface_data(u64 s) { return c0(3, s); }
public u64 surface_stride(u64 s) { return c0(4, s) & 0xffffffff; }
public void flush(u64 s) { u64 r = c0(5, s); }
public void mark_dirty(u64 s) { u64 r = c0(6, s); }
public void surface_destroy(u64 s) { u64 r = c0(7, s); }
public u64 status_of_surface(u64 s) { return c0(8, s) & 0xffffffff; }

// ---- drawing ----------------------------------------------------------------------------

public u64 create(u64 surface) { return c0(9, surface); }
public void destroy(u64 cr) { u64 r = c0(10, cr); }
public u64 status(u64 cr) { return c0(11, cr) & 0xffffffff; }
public void save(u64 cr) { u64 r = c0(12, cr); }
public void restore(u64 cr) { u64 r = c0(13, cr); }
public void set_source_rgba(u64 cr, f64 r, f64 g, f64 b, f64 a) { d4(14, cr, r, g, b, a); }

public constexpr u64 ANTIALIAS_DEFAULT = 0;
public constexpr u64 ANTIALIAS_NONE = 1;
public void set_antialias(u64 cr, u64 a) { u64 r = c1(15, cr, a); }

public constexpr u64 OPERATOR_CLEAR = 0;
public constexpr u64 OPERATOR_SOURCE = 1;
public constexpr u64 OPERATOR_OVER = 2;
public void set_operator(u64 cr, u64 op) { u64 r = c1(16, cr, op); }

// m: six doubles, xx yx xy yy x0 y0 (CGAffineTransform's a b c d tx ty).
public void set_matrix(u64 cr, u64 m) { u64 r = c1(17, cr, m); }
public void identity_matrix(u64 cr) { u64 r = c0(18, cr); }
public void new_path(u64 cr) { u64 r = c0(19, cr); }
public void move_to(u64 cr, f64 x, f64 y) { d2(20, cr, x, y); }
public void line_to(u64 cr, f64 x, f64 y) { d2(21, cr, x, y); }
public void curve_to(u64 cr, f64 x1, f64 y1, f64 x2, f64 y2, f64 x3, f64 y3) {
    u64 r = call(fnat(22), cr, 0, 0, 0, 0, 0, x1, y1, x2, y2, x3, y3, 0.0, 0.0);
}
public void close_path(u64 cr) { u64 r = c0(23, cr); }
public void rectangle(u64 cr, f64 x, f64 y, f64 w, f64 h) { d4(24, cr, x, y, w, h); }
public void arc(u64 cr, f64 x, f64 y, f64 radius, f64 a1, f64 a2) {
    u64 r = call(fnat(25), cr, 0, 0, 0, 0, 0, x, y, radius, a1, a2, 0.0, 0.0, 0.0);
}
public void fill(u64 cr) { u64 r = c0(26, cr); }
public void stroke(u64 cr) { u64 r = c0(27, cr); }
public void clip(u64 cr) { u64 r = c0(28, cr); }

public constexpr u64 FILL_RULE_WINDING = 0;
public constexpr u64 FILL_RULE_EVEN_ODD = 1;
public void set_fill_rule(u64 cr, u64 rule) { u64 r = c1(29, cr, rule); }
public void set_line_width(u64 cr, f64 w) { d1(30, cr, w); }
public void set_line_cap(u64 cr, u64 cap) { u64 r = c1(31, cr, cap); }
public void set_line_join(u64 cr, u64 join) { u64 r = c1(32, cr, join); }
public void set_miter_limit(u64 cr, f64 m) { d1(33, cr, m); }
public void set_dash(u64 cr, u64 dashes, u64 n, f64 offset) {
    u64 r = call(fnat(34), cr, dashes, n, 0, 0, 0, offset, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
}
public void paint(u64 cr) { u64 r = c0(35, cr); }
public void paint_with_alpha(u64 cr, f64 a) { d1(36, cr, a); }
public void set_source(u64 cr, u64 pattern) { u64 r = c1(37, cr, pattern); }
public void push_group(u64 cr) { u64 r = c0(38, cr); }
public void pop_group_to_source(u64 cr) { u64 r = c0(39, cr); }
public void new_sub_path(u64 cr) { u64 r = c0(40, cr); }
public void translate(u64 cr, f64 x, f64 y) { d2(41, cr, x, y); }
public void scale(u64 cr, f64 x, f64 y) { d2(42, cr, x, y); }
public void set_tolerance(u64 cr, f64 t) { d1(43, cr, t); }
public void mask(u64 cr, u64 pattern) { u64 r = c1(44, cr, pattern); }
public void pattern_destroy(u64 p) { u64 r = c0(45, p); }
public void set_source_surface(u64 cr, u64 s, f64 x, f64 y) {
    u64 r = call(fnat(46), cr, s, 0, 0, 0, 0, x, y, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
}

public constexpr u64 EXTEND_NONE = 0;
public constexpr u64 EXTEND_PAD = 3;

public u64 linear(f64 x0, f64 y0, f64 x1, f64 y1) {
    return call(fnat(47), 0, 0, 0, 0, 0, 0, x0, y0, x1, y1, 0.0, 0.0, 0.0, 0.0);
}
public u64 radial(f64 x0, f64 y0, f64 r0, f64 x1, f64 y1, f64 r1) {
    return call(fnat(48), 0, 0, 0, 0, 0, 0, x0, y0, r0, x1, y1, r1, 0.0, 0.0);
}
public void add_stop(u64 pat, f64 offset, f64 r, f64 g, f64 b, f64 a) {
    u64 x = call(fnat(49), pat, 0, 0, 0, 0, 0, offset, r, g, b, a, 0.0, 0.0, 0.0);
}
public void set_extend(u64 pat, u64 e) { u64 r = c1(50, pat, e); }
public bool in_fill(u64 cr, f64 x, f64 y) { return (call(fnat(51), cr, 0, 0, 0, 0, 0, x, y, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0) & 0xffffffff) != 0; }
public bool in_stroke(u64 cr, f64 x, f64 y) { return (call(fnat(52), cr, 0, 0, 0, 0, 0, x, y, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0) & 0xffffffff) != 0; }
// out: four doubles, x1 y1 x2 y2 in user space.
public void clip_extents(u64 cr, u64 out) { u64 r = call(fnat(53), cr, out, out + 8, out + 16, out + 24, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
public u64 pattern_status(u64 p) { return c0(54, p) & 0xffffffff; }

// ---- images ------------------------------------------------------------------------------------

// read(closure, data, length) returns 0, or 10 (CAIRO_STATUS_READ_ERROR).
// The surface, or 0 when the PNG is damaged or not a PNG.
public u64 png_read(u64 read, u64 closure) {
    u64 s = c1(56, read, closure);
    if (status_of_surface(s) != 0) {
        surface_destroy(s);
        return 0;
    }
    return s;
}

// write(closure, data, length) returns 0, or 11 (CAIRO_STATUS_WRITE_ERROR).
public u64 png_write(u64 surface, u64 write, u64 closure) {
    return call(fnat(57), surface, write, closure, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0) & 0xffffffff;
}

public u64 surface_width(u64 s) { return c0(58, s) & 0xffffffff; }
public u64 surface_height(u64 s) { return c0(59, s) & 0xffffffff; }
public u64 surface_format(u64 s) { return c0(60, s) & 0xffffffff; }

public constexpr u64 FILTER_GOOD = 1;
public constexpr u64 FILTER_BEST = 2;
public constexpr u64 FILTER_NEAREST = 3;
public constexpr u64 FILTER_BILINEAR = 4;
public void set_filter(u64 pattern, u64 f) { u64 r = c1(61, pattern, f); }
public u64 get_source(u64 cr) { return c0(62, cr); }
