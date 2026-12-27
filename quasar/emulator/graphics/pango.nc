// emulator.graphics.pango: Pango (with HarfBuzz and fontconfig under it),
// loaded with dlopen on first use (docs/APPKIT.md A3, AD-4, AD-6).
//
// libpangocairo-1.0.so.0 is opened the first time text is measured or
// drawn; QUASAR_PANGO_LIBRARY names another file (the tests use a missing
// one). The HarfBuzz, GObject and cairo functions used are looked up
// through the same handle (dlsym searches the library's dependencies).
// Without Pango, available() is false and why() says so; CoreText's
// functions then return NULL or zero with that warning.
//
// One font map and one context serve the whole process, created on the
// first use with metric hinting off and unrounded glyph positions, so
// widths are the sum of the glyphs' fractional advances and do not depend
// on where text is drawn. Pango's objects are not safe to share between
// threads, so every use holds one lock (lock()/unlock()).
//
// Calls use cairo.call: at most six integer and eight double arguments,
// in their separate System V registers.
@mode(controlled) module emulator.graphics.pango;
import emulator.graphics.cairo;
import emulator.libraries.cf.base;

extern "C" {
    c_void* dlopen(const c_char* name, c_int flags);
    c_void* dlsym(c_void* handle, const c_char* name);
    c_int pthread_once(c_int* once, @callconv(c) void fn() init);
    c_char* getenv(const c_char* name);
    c_int pthread_mutex_lock(u64* m);
    c_int pthread_mutex_unlock(u64* m);
}

public constexpr u64 SCALE = 1024;   // Pango units per device unit

constexpr u32 NFN = 65;
str<'static> fn_name(u32 i) {
    switch (i) {
        case 0: return "pango_version";
        case 1: return "pango_cairo_font_map_new";
        case 2: return "pango_font_map_create_context";
        case 3: return "pango_cairo_context_set_font_options";
        case 4: return "pango_context_set_round_glyph_positions";
        case 5: return "pango_font_description_new";
        case 6: return "pango_font_description_free";
        case 7: return "pango_font_description_set_family";
        case 8: return "pango_font_description_set_absolute_size";
        case 9: return "pango_font_description_set_weight";
        case 10: return "pango_font_description_set_style";
        case 11: return "pango_font_description_get_family";
        case 12: return "pango_context_load_font";
        case 13: return "pango_font_describe";
        case 14: return "pango_font_get_metrics";
        case 15: return "pango_font_metrics_get_ascent";
        case 16: return "pango_font_metrics_get_descent";
        case 17: return "pango_font_metrics_get_height";
        case 18: return "pango_font_metrics_unref";
        case 19: return "g_object_unref";
        case 20: return "pango_font_get_hb_font";
        case 21: return "hb_font_get_face";
        case 22: return "hb_face_get_upem";
        case 23: return "hb_ot_metrics_get_position";
        case 24: return "hb_ot_name_get_utf8";
        case 25: return "hb_font_get_nominal_glyph";
        case 26: return "pango_font_get_glyph_extents";
        case 27: return "pango_layout_new";
        case 28: return "pango_layout_set_text";
        case 29: return "pango_layout_set_attributes";
        case 30: return "pango_layout_set_width";
        case 31: return "pango_layout_set_wrap";
        case 32: return "pango_layout_get_line_count";
        case 33: return "pango_layout_get_line_readonly";
        case 34: return "pango_layout_line_get_extents";
        case 35: return "pango_layout_line_x_to_index";
        case 36: return "pango_layout_line_index_to_x";
        case 37: return "pango_cairo_show_layout_line";
        case 38: return "pango_attr_list_new";
        case 39: return "pango_attr_list_insert";
        case 40: return "pango_attr_list_unref";
        case 41: return "pango_attr_font_desc_new";
        case 42: return "pango_attr_foreground_new";
        case 43: return "pango_attr_foreground_alpha_new";
        case 44: return "pango_attr_underline_new";
        case 45: return "pango_attr_letter_spacing_new";
        case 46: return "pango_layout_set_alignment";
        case 47: return "pango_layout_set_justify";
        case 48: return "pango_layout_get_iter";
        case 49: return "pango_layout_iter_get_baseline";
        case 50: return "pango_layout_iter_next_line";
        case 51: return "pango_layout_iter_free";
        case 52: return "pango_layout_set_single_paragraph_mode";
        case 53: return "cairo_font_options_create";
        case 54: return "cairo_font_options_set_hint_metrics";
        case 55: return "cairo_font_options_set_hint_style";
        case 56: return "cairo_font_options_destroy";
        case 57: return "pango_attr_strikethrough_new";
        case 58: return "pango_font_description_get_weight";
        case 59: return "pango_font_description_get_style";
        case 60: return "pango_font_map_list_families";
        case 61: return "pango_font_family_get_name";
        case 62: return "g_free";
        case 63: return "g_object_ref";
        case 64: return "pango_layout_set_indent";
        default: return "";
    }
}

static u64[65] FNS = {};
static c_int ONCE = 0;
static bool READY = false;
static u32 WHY = 0;   // 1 not found, 2 a function missing, 3 too old, 4 no cairo
static u64 MAP = 0;
static u64 CONTEXT = 0;
static u64 VERSION = 0;
static u64[8] LOCK = {};   // a pthread_mutex_t (40 bytes, zero is the initializer)

const c_char* cname(str n, u8[64]& buf) {
    for (usize i = 0; i < n.len && i < 63; i++) (*buf)[i] = n[i];
    (*buf)[n.len < 63 ? n.len : 63] = 0;
    unsafe { return ptr_cast::<const c_char*>(&(*buf)[0]); }
}

extern "C" void quasar_pango_load() {
    if (!cairo.available()) {
        unsafe { WHY = 4; }
        return;
    }
    u8[64] buf = {};
    unsafe {
        const c_char* other = getenv(cname("QUASAR_PANGO_LIBRARY", &mut buf));
        c_void* h = other != null ? dlopen(other, 2) : dlopen(cname("libpangocairo-1.0.so.0", &mut buf), 2);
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
        VERSION = cairo.call(FNS[0], 0, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0) & 0xffffffff;
        if (VERSION < 14400) {   // pango_font_get_hb_font and unrounded positions
            WHY = 3;
            return;
        }
        READY = true;
        MAP = c0(1, 0);
        CONTEXT = c1(2, MAP, 0);
        u64 opts = c0(53, 0);
        u64 r = c1(54, opts, 1);   // CAIRO_HINT_METRICS_OFF
        r = c1(55, opts, 1);       // CAIRO_HINT_STYLE_NONE
        r = c1(3, CONTEXT, opts);
        r = c0(56, opts);
        r = c1(4, CONTEXT, 0);
    }
}

public bool available() {
    unsafe {
        c_int ignored = pthread_once(&mut ONCE, quasar_pango_load);
        return READY;
    }
}

public str<'static> why() {
    unsafe {
        if (WHY == 1) return "Pango (libpangocairo-1.0.so.0, or QUASAR_PANGO_LIBRARY) could not be loaded; install the libpangocairo-1.0-0 package (docs/APPKIT.md A3)";
        if (WHY == 2) return "libpangocairo-1.0.so.0 lacks a function Quasar uses (Pango 1.44 or later is needed)";
        if (WHY == 3) return "Pango 1.44 or later is needed";
        if (WHY == 4) return cairo.why();
    }
    return "";
}

// pango_version(): major * 10000 + minor * 100 + micro.
public u64 version() { unsafe { return VERSION; } }

public void lock() { unsafe { c_int r = pthread_mutex_lock(&mut LOCK[0]); } }
public void unlock() { unsafe { c_int r = pthread_mutex_unlock(&mut LOCK[0]); } }

u64 fnat(u32 i) {
    unsafe {
        if (!READY) base.fatal("Pango is used before it was loaded");
        return FNS[usize(i)];
    }
}

u64 c0(u32 i, u64 a) { return cairo.call(fnat(i), a, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c1(u32 i, u64 a, u64 b) { return cairo.call(fnat(i), a, b, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c2(u32 i, u64 a, u64 b, u64 c) { return cairo.call(fnat(i), a, b, c, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c3(u32 i, u64 a, u64 b, u64 c, u64 d) { return cairo.call(fnat(i), a, b, c, d, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c4(u32 i, u64 a, u64 b, u64 c, u64 d, u64 e) { return cairo.call(fnat(i), a, b, c, d, e, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
i64 sx(u64 v) { return i64(bitcast::<i32>(u32(v & 0xffffffff))); }

public u64 context() { unsafe { return CONTEXT; } }
public u64 font_map() { unsafe { return MAP; } }

// ---- font descriptions and fonts ---------------------------------------------------

public constexpr u64 STYLE_NORMAL = 0;
public constexpr u64 STYLE_ITALIC = 2;
public constexpr u64 WEIGHT_NORMAL = 400;
public constexpr u64 WEIGHT_BOLD = 700;

// A new description (family is a NUL-terminated UTF-8 address).
public u64 description(u64 family, f64 size, u64 weight, u64 style) {
    u64 d = c0(5, 0);
    u64 r = c1(7, d, family);
    r = cairo.call(fnat(8), d, 0, 0, 0, 0, 0, size * f64(SCALE), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
    r = c1(9, d, weight);
    r = c1(10, d, style);
    return d;
}
public void description_free(u64 d) { u64 r = c0(6, d); }
public u64 description_family(u64 d) { return c0(11, d); }
public u64 description_weight(u64 d) { return c0(58, d) & 0xffffffff; }
public u64 description_style(u64 d) { return c0(59, d) & 0xffffffff; }

// The font fontconfig picks for d (a new reference), or 0.
public u64 load_font(u64 d) { return c1(12, context(), d); }
public u64 describe(u64 font) { return c0(13, font); }
public void unref(u64 o) { if (o != 0) { u64 r = c0(19, o); } }
public void ref(u64 o) { if (o != 0) { u64 r = c0(63, o); } }

// Ascent, descent and line height in device units.
public void metrics(u64 font, f64[3]& out) {
    u64 m = c1(14, font, 0);
    (*out)[0] = f64(sx(c0(15, m))) / f64(SCALE);
    (*out)[1] = f64(sx(c0(16, m))) / f64(SCALE);
    (*out)[2] = f64(sx(c0(17, m))) / f64(SCALE);
    u64 r = c0(18, m);
}

public u64 hb_font(u64 font) { return c0(20, font); }
public u64 upem(u64 font) { return c0(22, c0(21, hb_font(font))) & 0xffffffff; }

// An OpenType metric (tag as HarfBuzz's 4 bytes) in device units, or
// none when the font lacks it. HarfBuzz's scale for Pango's fonts is the
// size in Pango units.
public optional<f64> ot_metric(u64 font, u32 tag) {
    i32[1] v = {0};
    bool ok = false;
    unsafe { ok = (c2(23, hb_font(font), u64(tag), u64(addr(&mut v[0]))) & 0xff) != 0; }
    if (!ok) return none;
    return some(f64(v[0]) / f64(SCALE));
}

// The OpenType name id (1 family, 4 full, 6 PostScript) into out; its
// length (0 when missing).
public u64 ot_name(u64 font, u32 id, u64 out, u64 cap) {
    u32[1] len = {u32(cap)};
    u64 face = c0(21, hb_font(font));
    unsafe { u64 r = c4(24, face, u64(id), 0, u64(addr(&mut len[0])), out); }
    return u64(len[0]);
}

// The glyph for a character, or none.
public optional<u32> glyph(u64 font, u32 ch) {
    u32[1] g = {0};
    bool ok = false;
    unsafe { ok = (c2(25, hb_font(font), u64(ch), u64(addr(&mut g[0]))) & 0xff) != 0; }
    if (!ok) return none;
    return some(g[0]);
}

// A glyph's ink and logical rectangles (x, y, width, height; Pango units,
// y down from the baseline).
public void glyph_extents(u64 font, u32 g, i32[8]& out) {
    unsafe { u64 r = c3(26, font, u64(g), u64(addr(&mut (*out)[0])), u64(addr(&mut (*out)[4]))); }
}

// The font families on the host (family objects, g_free'd array).
public u64 families(u64 out_count) {
    u64[1] arr = {0};
    unsafe { u64 r = c2(60, font_map(), u64(addr(&mut arr[0])), out_count); }
    return arr[0];
}
public u64 family_name(u64 fam) { return c0(61, fam); }
public void g_free(u64 p) { if (p != 0) { u64 r = c0(62, p); } }

// ---- layouts -------------------------------------------------------------------------

public constexpr u64 WRAP_WORD = 0;
public constexpr u64 WRAP_CHAR = 1;
public constexpr u64 WRAP_WORD_CHAR = 2;
public constexpr u64 ALIGN_LEFT = 0;
public constexpr u64 ALIGN_CENTER = 1;
public constexpr u64 ALIGN_RIGHT = 2;

public u64 layout() { return c0(27, context()); }
public void set_text(u64 l, u64 text, u64 n) { u64 r = c2(28, l, text, n); }
public void set_attributes(u64 l, u64 list) { u64 r = c1(29, l, list); }
public void set_width(u64 l, i64 w) { u64 r = c1(30, l, bitcast::<u64>(w)); }
public void set_wrap(u64 l, u64 mode) { u64 r = c1(31, l, mode); }
public void set_alignment(u64 l, u64 a) { u64 r = c1(46, l, a); }
public void set_justify(u64 l, bool j) { u64 r = c1(47, l, j ? 1 : 0); }
public void set_indent(u64 l, i64 v) { u64 r = c1(64, l, bitcast::<u64>(v)); }
// The line's resolved direction is right to left.
public bool line_rtl(u64 line) { return ((base.load32(line + 24) >> 1) & 7) == 1; }
public void set_single_paragraph(u64 l, bool s) { u64 r = c1(52, l, s ? 1 : 0); }
public u64 line_count(u64 l) { return c0(32, l) & 0xffffffff; }
public u64 line(u64 l, u64 i) { return c1(33, l, i); }

// A line's ink and logical rectangles (Pango units, y down from the
// baseline).
public void line_extents(u64 line, i32[8]& out) {
    unsafe { u64 r = c2(34, line, u64(addr(&mut (*out)[0])), u64(addr(&mut (*out)[4]))); }
}
// The byte index nearest x (Pango units) and whether it is trailing.
public u64 x_to_index(u64 line, i64 x, i32[2]& out) {
    unsafe { return c3(35, line, bitcast::<u64>(x), u64(addr(&mut (*out)[0])), u64(addr(&mut (*out)[1]))); }
}
public i64 index_to_x(u64 line, u64 index, bool trailing) {
    i32[1] x = {0};
    unsafe { u64 r = c3(36, line, index, trailing ? 1 : 0, u64(addr(&mut x[0]))); }
    return i64(x[0]);
}
public void show_line(u64 cr, u64 line) { u64 r = c1(37, cr, line); }

// Each line's baseline from the layout's top (Pango units) into out.
public void baselines(u64 l, i64[256]& out, u64 n) {
    u64 it = c0(48, l);
    for (u64 i = 0; i < n && i < 256; i++) {
        (*out)[usize(i)] = sx(c0(49, it));
        if ((c0(50, it) & 0xff) == 0) break;
    }
    u64 r = c0(51, it);
}

public u64 line_start(u64 line) { return base.load32(line + 8); }
public u64 line_length(u64 line) { return base.load32(line + 12); }
public u64 line_runs(u64 line) { return base.load64(line + 16); }
public u64 layout_unref(u64 l) { unref(l); return 0; }

// ---- attributes ------------------------------------------------------------------------

public u64 attr_list() { return c0(38, 0); }
public void attr_list_unref(u64 list) { u64 r = c0(40, list); }
// Inserts attr over the bytes [start, end).
public void insert(u64 list, u64 attr, u64 start, u64 end) {
    base.store32(attr + 8, u32(start));
    base.store32(attr + 12, u32(end));
    u64 r = c1(39, list, attr);
}
public u64 attr_font(u64 desc) { return c0(41, desc); }
public u64 attr_color(f64 r, f64 g, f64 b) { return c2(42, u16bits(r), u16bits(g), u16bits(b)); }
// Pango takes a foreground alpha of 0 as unset (drawn opaque): a
// transparent colour gets the smallest alpha, which draws nothing in 8-bit
// channels.
public u64 attr_alpha(f64 a) {
    u64 bits = u16bits(a);
    return c0(43, bits == 0 ? 1 : bits);
}
public u64 attr_underline(u64 style) { return c0(44, style); }
public u64 attr_strikethrough(bool on) { return c0(57, on ? 1 : 0); }
public u64 attr_letter_spacing(f64 units) { return c0(45, bitcast::<u64>(i64(units * f64(SCALE)))); }
u64 u16bits(f64 v) {
    f64 x = v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
    return u64(x * 65535.0 + 0.5);
}

// ---- runs ------------------------------------------------------------------------------
//
// A layout line's runs are a GSList (data +0, next +8) of PangoGlyphItem:
// +0 the PangoItem, +8 the PangoGlyphString. PangoItem: +0 offset, +4
// length, +8 num_chars, +16 PangoAnalysis (shape engine, lang engine,
// font +32 from the item, level +40 from the item). PangoGlyphString: +0
// num_glyphs, +8 glyphs (20 bytes each: glyph, width, x offset, y offset,
// attributes), +16 log_clusters (byte offset of each glyph's cluster
// from the item's start).

public u64 list_data(u64 node) { return base.load64(node); }
public u64 list_next(u64 node) { return base.load64(node + 8); }
public u64 item_offset(u64 run) { return base.load32(base.load64(run)); }
public u64 item_length(u64 run) { return base.load32(base.load64(run) + 4); }
public u64 item_font(u64 run) { return base.load64(base.load64(run) + 32); }
public u64 item_level(u64 run) { return base.load8(base.load64(run) + 40); }
public u64 glyph_count(u64 run) { return base.load32(base.load64(run + 8)); }
public u32 glyph_id(u64 run, u64 i) { return base.load32(base.load64(base.load64(run + 8) + 8) + i * 20); }
public i64 glyph_width(u64 run, u64 i) { return sx(base.load32(base.load64(base.load64(run + 8) + 8) + i * 20 + 4)); }
public i64 glyph_x_offset(u64 run, u64 i) { return sx(base.load32(base.load64(base.load64(run + 8) + 8) + i * 20 + 8)); }
public i64 glyph_y_offset(u64 run, u64 i) { return sx(base.load32(base.load64(base.load64(run + 8) + 8) + i * 20 + 12)); }
public u64 glyph_cluster(u64 run, u64 i) { return base.load32(base.load64(base.load64(run + 8) + 16) + i * 4); }
