// emulator.cocoa.nscolor: NSColor, NSColorSpace and NSAppearance
// (docs/FRAMEWORKS.md §7b, docs/APPKIT.md A4), from AppKit's
// documentation.
//
// A colour is RGB (sRGB, calibrated and device RGB are not told apart:
// Quasar does no colour management, A2) or gray, with alpha; or a system
// colour (labelColor, windowBackgroundColor, controlAccentColor, ...),
// which is resolved when it is used against the current drawing
// appearance: light (NSAppearanceNameAqua) or dark (DarkAqua). As on
// macOS, the component accessors of RGB colours (redComponent, ...) raise
// NSInvalidArgumentException for a gray or system colour, and
// whiteComponent for anything but gray; colorUsingColorSpace: converts.
//
// Quasar's choice: the system colours are QuasarOS's own palette
// (desktop/session/palette, DESKTOP.md DD-6), not macOS's values. The
// appearance is light unless QUASAR_APPEARANCE=dark; A5 will take it from
// the session's theme. colorNamed: finds nothing (no asset catalogs).
//
// The colours are drawn as CGColors: CGColor gives one for the current
// appearance, and attributed strings may use NSColors (line.nc's hook).
@mode(controlled) module emulator.cocoa.nscolor;
import emulator.cocoa.textkit;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.color;
import emulator.graphics.line;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.system.host;


static u64[3] CLS = {};   // NSColor, NSColorSpace, NSAppearance
public u64 color_class() { unsafe { return CLS[0]; } }
u64 space_class() { unsafe { return CLS[1]; } }
u64 appearance_class() { unsafe { return CLS[2]; } }

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
void out_f(u64 p, f64 v) { if (p != 0) base.store64(p, bitcast::<u64>(v)); }
f64 clamp01(f64 v) { return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v); }

// ---- NSAppearance ---------------------------------------------------------------------------
//
// +8 the name (a CFString, retained). Two instances, made at install.
static u64[4] NAMES = {};      // Aqua, DarkAqua, VibrantLight, VibrantDark (immortal)
static u64[2] APPEARANCES = {}; // light, dark
static u64 CURRENT_APPEARANCE = 0;

public bool name_is_dark(u64 n) {
    unsafe { return n != 0 && (object.equal(n, NAMES[1]) || object.equal(n, NAMES[3])); }
}
// The two appearances, made on first use (light unless
// QUASAR_APPEARANCE=dark is current at first).
void ready() {
    unsafe {
        if (APPEARANCES[0] != 0) return;
        for (usize i = 0; i < 2; i++) {
            u64 a = nsobject.create(appearance_class(), 0);
            base.store64(a + 8, NAMES[i]);
            APPEARANCES[i] = a;
        }
        bool dark = false;
        if (host.env("QUASAR_APPEARANCE") is some(v)) dark = base.same(v, "dark");
        CURRENT_APPEARANCE = APPEARANCES[dark ? 1 : 0];
    }
}
public bool is_dark() {
    ready();
    unsafe { return name_is_dark(base.load64(CURRENT_APPEARANCE + 8)); }
}
public u64 appearance(bool dark) { ready(); unsafe { return APPEARANCES[dark ? 1 : 0]; } }
public u64 current_appearance() { ready(); unsafe { return CURRENT_APPEARANCE; } }
public void set_current_appearance(u64 a) { ready(); unsafe { CURRENT_APPEARANCE = a == 0 ? APPEARANCES[0] : a; } }

public extern "C" u64 quasar_NSAppearance_appearanceNamed(u64 c, u64 cmd, u64 n) {
    unsafe {
        for (usize i = 0; i < 4; i++) {
            if (n != 0 && object.equal(n, NAMES[i])) return appearance(i % 2 == 1);
        }
    }
    return 0;
}
public extern "C" u64 quasar_NSAppearance_current(u64 c, u64 cmd) { return current_appearance(); }
public extern "C" void quasar_NSAppearance_setCurrent(u64 c, u64 cmd, u64 a) { set_current_appearance(a); }
public extern "C" u64 quasar_NSAppearance_name(u64 o, u64 cmd) { return base.load64(o + 8); }
// The first of names that this appearance matches (Aqua and VibrantLight
// match the light one, DarkAqua and VibrantDark the dark one), or nil.
public extern "C" u64 quasar_NSAppearance_bestMatch(u64 o, u64 cmd, u64 names) {
    bool dark = name_is_dark(base.load64(o + 8));
    u64 n = fbase.send0(names, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 x = fbase.send1(names, fbase.sel("objectAtIndex:"), i);
        if (base.type_of(x) != base.TYPE_STRING) continue;
        bool known = false;
        unsafe {
            for (usize k = 0; k < 4; k++) {
                if (object.equal(x, NAMES[k])) known = true;
            }
        }
        if (known && name_is_dark(x) == dark) return x;
    }
    return 0;
}
// Runs block with this appearance current, then restores the previous one.
public extern "C" void quasar_NSAppearance_performAsCurrent(u64 o, u64 cmd, u64 block) {
    u64 keep = current_appearance();
    set_current_appearance(o);
    if (block != 0) {
        u64 invoke = base.load64(block + 16);
        u64 r = base.call2(invoke, block, 0);
    }
    set_current_appearance(keep);
}

// ---- the system colours ---------------------------------------------------------------------

constexpr u32 NSYSTEM = 39;
// rgb in 0xRRGGBB for light and dark, alpha in percent.
u64 light_rgb(u32 i) { return palette(i, false); }
u64 dark_rgb(u32 i) { return palette(i, true); }
u64 palette(u32 i, bool d) {
    switch (i) {
        case 0: case 4: case 6: case 13: case 16: case 25: case 26: case 2: case 3: return d ? 0xe6e9f2 : 0x1a2133;   // TEXT
        case 1: case 5: case 14: case 34: return d ? 0x8b94aa : 0x5a6479;   // MUTED
        case 7: case 11: return d ? 0x161e30 : 0xf8f9fc;                    // SURFACE
        case 9: return d ? 0x0d1220 : 0xe9edf5;                             // BG
        case 10: return d ? 0x060912 : 0xc9d3e6;                            // BG_DEEP
        case 12: case 24: return d ? 0x1f2940 : 0xdfe5f0;                   // SURFACE_ALT
        case 18: case 19: return d ? 0x2b3754 : 0xb9c3d6;                   // BORDER
        case 8: case 15: case 20: case 21: case 23: case 29: return d ? 0xf2a93b : 0xa05e00;   // ACCENT
        case 17: return d ? 0x1a1205 : 0xffffff;                            // ACCENT_TEXT
        case 22: case 28: return d ? 0x5fc9e6 : 0x1d8db0;                   // JET
        case 27: return d ? 0xe5554d : 0xc4302a;                            // URGENT
        case 30: return d ? 0xf5c518 : 0xb08800;
        case 31: return d ? 0x5cc46a : 0x2e7d32;
        case 32: return d ? 0xb38cf0 : 0x7b4bb3;
        case 33: return d ? 0xf06292 : 0xc2185b;
        case 35: return d ? 0x4fd1c5 : 0x00796b;
        case 36: return d ? 0xb08968 : 0x795548;
        case 37: return 0x000000;                                           // shadowColor
        default: return 0xffffff;                                           // highlightColor
    }
}
f64 system_alpha(u32 i) {
    switch (i) {
        case 2: return 0.5;
        case 3: return 0.3;
        case 8: case 15: return 0.35;
        case 21: return 0.5;
        default: return 1.0;
    }
}
str<'static> system_name(u32 i) {
    switch (i) {
        case 0: return "labelColor";
        case 1: return "secondaryLabelColor";
        case 2: return "tertiaryLabelColor";
        case 3: return "quaternaryLabelColor";
        case 4: return "textColor";
        case 5: return "placeholderTextColor";
        case 6: return "selectedTextColor";
        case 7: return "textBackgroundColor";
        case 8: return "selectedTextBackgroundColor";
        case 9: return "windowBackgroundColor";
        case 10: return "underPageBackgroundColor";
        case 11: return "controlBackgroundColor";
        case 12: return "controlColor";
        case 13: return "controlTextColor";
        case 14: return "disabledControlTextColor";
        case 15: return "selectedControlColor";
        case 16: return "selectedControlTextColor";
        case 17: return "alternateSelectedControlTextColor";
        case 18: return "separatorColor";
        case 19: return "gridColor";
        case 20: return "controlAccentColor";
        case 21: return "keyboardFocusIndicatorColor";
        case 22: return "linkColor";
        case 23: return "selectedContentBackgroundColor";
        case 24: return "unemphasizedSelectedContentBackgroundColor";
        case 25: return "windowFrameTextColor";
        case 26: return "headerTextColor";
        case 27: return "systemRedColor";
        case 28: return "systemBlueColor";
        case 29: return "systemOrangeColor";
        case 30: return "systemYellowColor";
        case 31: return "systemGreenColor";
        case 32: return "systemPurpleColor";
        case 33: return "systemPinkColor";
        case 34: return "systemGrayColor";
        case 35: return "systemTealColor";
        case 36: return "systemBrownColor";
        case 37: return "shadowColor";
        default: return "highlightColor";
    }
}

// ---- NSColor ------------------------------------------------------------------------------
//
// +8 the model (0 gray, 1 RGB, 2 a system colour), +16 the system colour's
// index, +24..+48 red, green, blue, alpha (gray: the white level three
// times), +56 a CGColor made on first use (RGB and gray only; retained).
public constexpr u64 SIZE = 64;
constexpr u64 GRAY = 0;
constexpr u64 RGB = 1;
constexpr u64 SYSTEM = 2;

u64 model(u64 o) { return base.load64(o + 8); }
public bool is_color(u64 o) {
    u64 c = color_class();
    return o != 0 && c != 0 && fbase.kind_of(o, c);
}

u64 make(u64 cls, u64 m, f64 r, f64 g, f64 b, f64 a) {
    u64 o = nsobject.create(cls == 0 ? color_class() : cls, 0);
    base.store64(o + 8, m);
    setf(o, 24, clamp01(r));
    setf(o, 32, clamp01(g));
    setf(o, 40, clamp01(b));
    setf(o, 48, clamp01(a));
    return o;
}
u64 rgb(u64 c, f64 r, f64 g, f64 b, f64 a) { return fbase.ar(make(c, RGB, r, g, b, a)); }
u64 gray(u64 c, f64 w, f64 a) { return fbase.ar(make(c, GRAY, w, w, w, a)); }

// The colour's RGBA now (a system colour for the current appearance).
public void rgba(u64 o, f64[4]& out) {
    if (model(o) == SYSTEM) {
        u32 i = u32(base.load64(o + 16));
        u64 v = palette(i, is_dark());
        (*out)[0] = f64((v >> 16) & 0xff) / 255.0;
        (*out)[1] = f64((v >> 8) & 0xff) / 255.0;
        (*out)[2] = f64(v & 0xff) / 255.0;
        (*out)[3] = system_alpha(i) * getf(o, 48);
        return;
    }
    (*out)[0] = getf(o, 24);
    (*out)[1] = getf(o, 32);
    (*out)[2] = getf(o, 40);
    (*out)[3] = getf(o, 48);
}

// line.nc's hook: an NSColor as a text colour.
public extern "C" u8 quasar_nscolor_rgba(u64 v, u64 out) {
    if (!is_color(v)) return 0;
    f64[4] c = {0.0, 0.0, 0.0, 1.0};
    rgba(v, &mut c);
    for (u64 k = 0; k < 4; k++) base.store64(out + k * 8, bitcast::<u64>(c[usize(k)]));
    return 1;
}

// A CGColor for the colour now (+0: kept by the colour, or autoreleased
// for a system colour).
public u64 cg_color(u64 o) {
    if (model(o) != SYSTEM && base.load64(o + 56) != 0) return base.load64(o + 56);
    f64[4] c = {0.0, 0.0, 0.0, 1.0};
    rgba(o, &mut c);
    u64 cg = 0;
    if (model(o) == GRAY) cg = color.quasar_CGColorCreateGenericGray(c[0], c[3]);
    else cg = color.quasar_CGColorCreateSRGB(c[0], c[1], c[2], c[3]);
    if (model(o) == SYSTEM) return fbase.ar(cg);
    base.store64(o + 56, cg);
    return cg;
}

public extern "C" void quasar_NSColor_dealloc(u64 o, u64 cmd) {
    if (base.load64(o + 56) != 0) object.release(base.load64(o + 56));
    nsobject.dispose(o);
}

// Constructors.
public extern "C" u64 quasar_NSColor_rgba(u64 c, u64 cmd, f64 r, f64 g, f64 b, f64 a) { return rgb(c, r, g, b, a); }
public extern "C" u64 quasar_NSColor_white(u64 c, u64 cmd, f64 w, f64 a) { return gray(c, w, a); }
public extern "C" u64 quasar_NSColor_hsba(u64 c, u64 cmd, f64 h, f64 s, f64 v, f64 a) {
    f64[3] x = {0.0, 0.0, 0.0};
    hsb_to_rgb(h, s, v, &mut x);
    return rgb(c, x[0], x[1], x[2], a);
}
public extern "C" u64 quasar_NSColor_withCGColor(u64 c, u64 cmd, u64 cg) {
    if (!color.is_color(cg)) return 0;
    f64[4] x = {0.0, 0.0, 0.0, 1.0};
    color.color_rgba(cg, &mut x);
    u64 m = color.quasar_CGColorGetNumberOfComponents(cg) == 2 ? GRAY : RGB;
    return fbase.ar(make(c, m, x[0], x[1], x[2], x[3]));
}
// colorNamed: and colorNamed:bundle: (no asset catalogs: nil).
public extern "C" u64 quasar_NSColor_named(u64 c, u64 cmd, u64 n, u64 b) { return 0; }

// The named colours (immortal; made on first use).
static u64[16] FIXED = {};
u64 fixed(u32 i, u64 m, f64 r, f64 g, f64 b, f64 a) {
    unsafe {
        if (FIXED[usize(i)] == 0) {
            u64 o = make(0, m, r, g, b, a);
            FIXED[usize(i)] = o;
        }
        return FIXED[usize(i)];
    }
}
public extern "C" u64 quasar_NSColor_black(u64 c, u64 cmd) { return fixed(0, GRAY, 0.0, 0.0, 0.0, 1.0); }
public extern "C" u64 quasar_NSColor_whiteColor(u64 c, u64 cmd) { return fixed(1, GRAY, 1.0, 1.0, 1.0, 1.0); }
public extern "C" u64 quasar_NSColor_gray(u64 c, u64 cmd) { return fixed(2, GRAY, 0.5, 0.5, 0.5, 1.0); }
public extern "C" u64 quasar_NSColor_lightGray(u64 c, u64 cmd) { return fixed(3, GRAY, 2.0 / 3.0, 2.0 / 3.0, 2.0 / 3.0, 1.0); }
public extern "C" u64 quasar_NSColor_darkGray(u64 c, u64 cmd) { return fixed(4, GRAY, 1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0, 1.0); }
public extern "C" u64 quasar_NSColor_clear(u64 c, u64 cmd) { return fixed(5, GRAY, 0.0, 0.0, 0.0, 0.0); }
public extern "C" u64 quasar_NSColor_red(u64 c, u64 cmd) { return fixed(6, RGB, 1.0, 0.0, 0.0, 1.0); }
public extern "C" u64 quasar_NSColor_green(u64 c, u64 cmd) { return fixed(7, RGB, 0.0, 1.0, 0.0, 1.0); }
public extern "C" u64 quasar_NSColor_blue(u64 c, u64 cmd) { return fixed(8, RGB, 0.0, 0.0, 1.0, 1.0); }
public extern "C" u64 quasar_NSColor_cyan(u64 c, u64 cmd) { return fixed(9, RGB, 0.0, 1.0, 1.0, 1.0); }
public extern "C" u64 quasar_NSColor_yellow(u64 c, u64 cmd) { return fixed(10, RGB, 1.0, 1.0, 0.0, 1.0); }
public extern "C" u64 quasar_NSColor_magenta(u64 c, u64 cmd) { return fixed(11, RGB, 1.0, 0.0, 1.0, 1.0); }
public extern "C" u64 quasar_NSColor_orange(u64 c, u64 cmd) { return fixed(12, RGB, 1.0, 0.5, 0.0, 1.0); }
public extern "C" u64 quasar_NSColor_purple(u64 c, u64 cmd) { return fixed(13, RGB, 0.5, 0.0, 0.5, 1.0); }
public extern "C" u64 quasar_NSColor_brown(u64 c, u64 cmd) { return fixed(14, RGB, 0.6, 0.4, 0.2, 1.0); }

// The system colours: one immortal object each; the selector's index
// is found from the selector's name.
static u64[39] SYSTEM_COLORS = {};
public u64 system_color(u32 i) {
    unsafe {
        if (SYSTEM_COLORS[usize(i)] == 0) {
            u64 o = make(0, SYSTEM, 0.0, 0.0, 0.0, 1.0);
            base.store64(o + 16, u64(i));
            SYSTEM_COLORS[usize(i)] = o;
        }
        return SYSTEM_COLORS[usize(i)];
    }
}
static u64[39] SYSTEM_SELS = {};
public extern "C" u64 quasar_NSColor_system(u64 c, u64 cmd) {
    unsafe {
        for (u32 i = 0; i < NSYSTEM; i++) {
            if (SYSTEM_SELS[usize(i)] == cmd) return system_color(i);
        }
    }
    return 0;
}

// Components (RGB colours only, as on macOS).
void need(u64 o, u64 m, str what) {
    if (model(o) != m) {
        if (m == RGB) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSColor component]: not an RGB colour; use colorUsingColorSpace: first");
        else fbase.raise(fbase.INVALID_ARGUMENT, "-[NSColor whiteComponent]: not a gray colour; use colorUsingColorSpace: first");
    }
}
public extern "C" f64 quasar_NSColor_redComponent(u64 o, u64 cmd) { need(o, RGB, "redComponent"); return getf(o, 24); }
public extern "C" f64 quasar_NSColor_greenComponent(u64 o, u64 cmd) { need(o, RGB, "greenComponent"); return getf(o, 32); }
public extern "C" f64 quasar_NSColor_blueComponent(u64 o, u64 cmd) { need(o, RGB, "blueComponent"); return getf(o, 40); }
public extern "C" f64 quasar_NSColor_whiteComponent(u64 o, u64 cmd) { need(o, GRAY, "whiteComponent"); return getf(o, 24); }
public extern "C" f64 quasar_NSColor_alphaComponent(u64 o, u64 cmd) {
    f64[4] c = {0.0, 0.0, 0.0, 1.0};
    rgba(o, &mut c);
    return c[3];
}
public extern "C" void quasar_NSColor_getRGBA(u64 o, u64 cmd, u64 r, u64 g, u64 b, u64 a) {
    need(o, RGB, "getRed:green:blue:alpha:");
    out_f(r, getf(o, 24));
    out_f(g, getf(o, 32));
    out_f(b, getf(o, 40));
    out_f(a, getf(o, 48));
}
public extern "C" void quasar_NSColor_getWhite(u64 o, u64 cmd, u64 w, u64 a) {
    need(o, GRAY, "getWhite:alpha:");
    out_f(w, getf(o, 24));
    out_f(a, getf(o, 48));
}
void hsb(u64 o, f64[3]& out) {
    f64 r = getf(o, 24);
    f64 g = getf(o, 32);
    f64 b = getf(o, 40);
    f64 mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    f64 mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    f64 d = mx - mn;
    f64 h = 0.0;
    if (d > 0.0) {
        if (mx == r) h = (g - b) / d;
        else if (mx == g) h = 2.0 + (b - r) / d;
        else h = 4.0 + (r - g) / d;
        h = h / 6.0;
        if (h < 0.0) h = h + 1.0;
    }
    (*out)[0] = h;
    (*out)[1] = mx > 0.0 ? d / mx : 0.0;
    (*out)[2] = mx;
}
void hsb_to_rgb(f64 h, f64 s, f64 v, f64[3]& out) {
    h = clamp01(h);
    s = clamp01(s);
    v = clamp01(v);
    f64 x = h * 6.0;
    if (x >= 6.0) x = 0.0;
    i64 k = i64(x);
    f64 f = x - f64(k);
    f64 p = v * (1.0 - s);
    f64 q = v * (1.0 - s * f);
    f64 t = v * (1.0 - s * (1.0 - f));
    f64 r = v;
    f64 g = t;
    f64 b = p;
    if (k == 1) { r = q; g = v; b = p; }
    else if (k == 2) { r = p; g = v; b = t; }
    else if (k == 3) { r = p; g = q; b = v; }
    else if (k == 4) { r = t; g = p; b = v; }
    else if (k == 5) { r = v; g = p; b = q; }
    (*out)[0] = r;
    (*out)[1] = g;
    (*out)[2] = b;
}
public extern "C" f64 quasar_NSColor_hueComponent(u64 o, u64 cmd) { need(o, RGB, "hueComponent"); f64[3] x = {0.0, 0.0, 0.0}; hsb(o, &mut x); return x[0]; }
public extern "C" f64 quasar_NSColor_saturationComponent(u64 o, u64 cmd) { need(o, RGB, "saturationComponent"); f64[3] x = {0.0, 0.0, 0.0}; hsb(o, &mut x); return x[1]; }
public extern "C" f64 quasar_NSColor_brightnessComponent(u64 o, u64 cmd) { need(o, RGB, "brightnessComponent"); f64[3] x = {0.0, 0.0, 0.0}; hsb(o, &mut x); return x[2]; }
public extern "C" void quasar_NSColor_getHSBA(u64 o, u64 cmd, u64 h, u64 s, u64 b, u64 a) {
    need(o, RGB, "getHue:saturation:brightness:alpha:");
    f64[3] x = {0.0, 0.0, 0.0};
    hsb(o, &mut x);
    out_f(h, x[0]);
    out_f(s, x[1]);
    out_f(b, x[2]);
    out_f(a, getf(o, 48));
}

public extern "C" u64 quasar_NSColor_CGColor(u64 o, u64 cmd) { return cg_color(o); }
public extern "C" u64 quasar_NSColor_withAlpha(u64 o, u64 cmd, f64 a) {
    if (model(o) == SYSTEM) {
        u64 n = make(0, SYSTEM, 0.0, 0.0, 0.0, a);
        base.store64(n + 16, base.load64(o + 16));
        return fbase.ar(n);
    }
    return fbase.ar(make(0, model(o), getf(o, 24), getf(o, 32), getf(o, 40), a));
}
// fraction of other mixed into this colour, in RGB (nil if either is nil).
public extern "C" u64 quasar_NSColor_blended(u64 o, u64 cmd, f64 t, u64 other) {
    if (other == 0 || !is_color(other)) return 0;
    f64[4] a = {0.0, 0.0, 0.0, 1.0};
    f64[4] b = {0.0, 0.0, 0.0, 1.0};
    rgba(o, &mut a);
    rgba(other, &mut b);
    t = clamp01(t);
    return rgb(0, a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t);
}
public extern "C" u64 quasar_NSColor_highlight(u64 o, u64 cmd, f64 t) { return quasar_NSColor_blended(o, cmd, t, quasar_NSColor_whiteColor(0, 0)); }
public extern "C" u64 quasar_NSColor_shadow(u64 o, u64 cmd, f64 t) { return quasar_NSColor_blended(o, cmd, t, quasar_NSColor_black(0, 0)); }

// The colour in space (an NSColorSpace; nil for an unknown one): a system
// colour as it is now, gray as RGB, RGB as gray (the luminance).
u64 convert(u64 o, u64 to_model) {
    f64[4] c = {0.0, 0.0, 0.0, 1.0};
    rgba(o, &mut c);
    if (to_model == RGB) {
        if (model(o) == RGB) return o;
        return rgb(0, c[0], c[1], c[2], c[3]);
    }
    if (model(o) == GRAY) return o;
    return gray(0, 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2], c[3]);
}
public extern "C" u64 quasar_NSColor_usingSpace(u64 o, u64 cmd, u64 sp) {
    if (sp == 0 || !fbase.kind_of(sp, space_class())) return 0;
    return convert(o, base.load64(sp + 8));
}
// The four RGB and gray space names; others (named colours, patterns,
// CMYK) give nil.
static u64[4] SPACE_NAMES = {};   // NSCalibratedRGBColorSpace, NSDeviceRGBColorSpace, NSCalibratedWhiteColorSpace, NSDeviceWhiteColorSpace
public extern "C" u64 quasar_NSColor_usingSpaceName(u64 o, u64 cmd, u64 n) {
    unsafe {
        if (n == 0) return convert(o, RGB);
        if (object.equal(n, SPACE_NAMES[0]) || object.equal(n, SPACE_NAMES[1])) return convert(o, RGB);
        if (object.equal(n, SPACE_NAMES[2]) || object.equal(n, SPACE_NAMES[3])) return convert(o, GRAY);
    }
    return 0;
}
public extern "C" u64 quasar_NSColor_spaceName(u64 o, u64 cmd) {
    unsafe {
        if (model(o) == RGB) return SPACE_NAMES[0];
        if (model(o) == GRAY) return SPACE_NAMES[2];
    }
    return string.from_str("NSNamedColorSpace");
}
public extern "C" u64 quasar_NSColor_colorSpace(u64 o, u64 cmd) {
    if (model(o) == SYSTEM) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSColor colorSpace]: a system colour has no colour space; use colorUsingColorSpace: first");
    return space(model(o) == RGB ? 0 : 3);
}
public extern "C" i64 quasar_NSColor_numberOfComponents(u64 o, u64 cmd) {
    if (model(o) == SYSTEM) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSColor numberOfComponents]: a system colour has no components; use colorUsingColorSpace: first");
    return model(o) == RGB ? 4 : 2;
}
public extern "C" i64 quasar_NSColor_type(u64 o, u64 cmd) {
    // NSColorTypeComponentBased 0, Pattern 1, Catalog 2.
    return model(o) == SYSTEM ? 2 : 0;
}

// Drawing: the current context's fill and stroke colours.
public extern "C" void quasar_NSColor_set(u64 o, u64 cmd) {
    quasar_NSColor_setFill(o, cmd);
    quasar_NSColor_setStroke(o, cmd);
}
public extern "C" void quasar_NSColor_setFill(u64 o, u64 cmd) {
    u64 cg = graphics_cg();
    if (cg == 0) {
        log.warn("-[NSColor setFill]: there is no current graphics context");
        return;
    }
    bitmap.quasar_CGContextSetFillColorWithColor(cg, cg_color(o));
}
public extern "C" void quasar_NSColor_setStroke(u64 o, u64 cmd) {
    u64 cg = graphics_cg();
    if (cg == 0) {
        log.warn("-[NSColor setStroke]: there is no current graphics context");
        return;
    }
    bitmap.quasar_CGContextSetStrokeColorWithColor(cg, cg_color(o));
}
u64 graphics_cg() { return textkit.current_cg(); }

public extern "C" u8 quasar_NSColor_isEqual(u64 o, u64 cmd, u64 x) {
    if (x == o) return 1;
    if (x == 0 || !is_color(x) || model(x) != model(o)) return 0;
    if (model(o) == SYSTEM) return base.load64(o + 16) == base.load64(x + 16) && getf(o, 48) == getf(x, 48) ? 1 : 0;
    for (u64 k = 24; k <= 48; k = k + 8) {
        if (getf(o, k) != getf(x, k)) return 0;
    }
    return 1;
}
public extern "C" u64 quasar_NSColor_hash(u64 o, u64 cmd) {
    if (model(o) == SYSTEM) return 0x5a5a0000 + base.load64(o + 16);
    u64 h = model(o);
    for (u64 k = 24; k <= 48; k = k + 8) h = h * 31 + u64(getf(o, k) * 255.0);
    return h;
}
public extern "C" u64 quasar_NSColor_copy(u64 o, u64 cmd, u64 zone) { return fbase.retain(o); }
// "NSCalibratedRGBColorSpace 1 0 0 1", "NSCalibratedWhiteColorSpace 0.5 1",
// "Catalog color: System labelColor" (macOS's forms).
public extern "C" u64 quasar_NSColor_description(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    if (model(o) == SYSTEM) {
        buf.text(&mut b, "Catalog color: System ");
        buf.text(&mut b, system_name(u32(base.load64(o + 16))));
    } else {
        buf.text(&mut b, model(o) == RGB ? "NSCalibratedRGBColorSpace" : "NSCalibratedWhiteColorSpace");
        u64 last = model(o) == RGB ? 40 : 24;
        for (u64 k = 24; k <= last; k = k + 8) {
            buf.byte(&mut b, 32);
            number.double_text(getf(o, k), &mut b);
        }
        buf.byte(&mut b, 32);
        number.double_text(getf(o, 48), &mut b);
    }
    u64 s = string.from_bytes(b.p, usize(b.len), string.ENC_UTF8);
    buf.release(&mut b);
    return fbase.ar(s);
}

// ---- NSColorSpace -------------------------------------------------------------------------
//
// +8 the model (0 gray, 1 RGB), +16 the CGColorSpace (retained), +24 the
// name (a CFString, retained). Seven immortal instances.
static u64[7] SPACES = {};
str<'static> space_name(u32 i) {
    switch (i) {
        case 0: return "sRGB IEC61966-2.1";
        case 1: return "Generic RGB";
        case 2: return "Device RGB";
        case 3: return "Generic Gray";
        case 4: return "Generic Gray Gamma 2.2";
        case 5: return "Device Gray";
        default: return "Extended sRGB";
    }
}
public u64 space(u32 i) {
    unsafe {
        if (SPACES[usize(i)] == 0) {
            u64 o = nsobject.create(space_class(), 0);
            bool g = i >= 3 && i <= 5;
            base.store64(o + 8, g ? GRAY : RGB);
            base.store64(o + 16, g ? color.quasar_CGColorSpaceCreateDeviceGray() : color.quasar_CGColorSpaceCreateDeviceRGB());
            base.store64(o + 24, string.from_str(space_name(i)));
            SPACES[usize(i)] = o;
        }
        return SPACES[usize(i)];
    }
}
public extern "C" u64 quasar_NSColorSpace_sRGB(u64 c, u64 cmd) { return space(0); }
public extern "C" u64 quasar_NSColorSpace_genericRGB(u64 c, u64 cmd) { return space(1); }
public extern "C" u64 quasar_NSColorSpace_deviceRGB(u64 c, u64 cmd) { return space(2); }
public extern "C" u64 quasar_NSColorSpace_genericGray(u64 c, u64 cmd) { return space(3); }
public extern "C" u64 quasar_NSColorSpace_gamma22Gray(u64 c, u64 cmd) { return space(4); }
public extern "C" u64 quasar_NSColorSpace_deviceGray(u64 c, u64 cmd) { return space(5); }
public extern "C" u64 quasar_NSColorSpace_extendedSRGB(u64 c, u64 cmd) { return space(6); }
// NSColorSpaceModelGray 0, RGB 1.
public extern "C" i64 quasar_NSColorSpace_model(u64 o, u64 cmd) { return i64(base.load64(o + 8)); }
public extern "C" i64 quasar_NSColorSpace_components(u64 o, u64 cmd) { return base.load64(o + 8) == RGB ? 3 : 1; }
public extern "C" u64 quasar_NSColorSpace_CGColorSpace(u64 o, u64 cmd) { return base.load64(o + 16); }
public extern "C" u64 quasar_NSColorSpace_name(u64 o, u64 cmd) { return base.load64(o + 24); }

// ---- installing ----------------------------------------------------------------------------

void sys(u64 meta_cls, u32 i) {
    unsafe { SYSTEM_SELS[usize(i)] = classes.sel_intern_str(system_name(i)); }
    fbase.cm(meta_cls, system_name(i), "@16@0:8", base.fn_addr(quasar_NSColor_system));
}

public void init_strings() {
    unsafe {
        if (NAMES[0] != 0) return;
        NAMES[0] = string.from_str("NSAppearanceNameAqua");
        NAMES[1] = string.from_str("NSAppearanceNameDarkAqua");
        NAMES[2] = string.from_str("NSAppearanceNameVibrantLight");
        NAMES[3] = string.from_str("NSAppearanceNameVibrantDark");
        SPACE_NAMES[0] = string.from_str("NSCalibratedRGBColorSpace");
        SPACE_NAMES[1] = string.from_str("NSDeviceRGBColorSpace");
        SPACE_NAMES[2] = string.from_str("NSCalibratedWhiteColorSpace");
        SPACE_NAMES[3] = string.from_str("NSDeviceWhiteColorSpace");
        for (usize i = 0; i < 4; i++) {
            base.store32(NAMES[i] + 12, 0xffffffff);
            base.store32(SPACE_NAMES[i] + 12, 0xffffffff);
        }
    }
}

// Defines the classes (called where textkit.install is).
public void install() {
    init_strings();
    u64 root = nsobject.class_object();
    u64 c = fbase.define("NSColor", root, 0, u32(SIZE));
    u64 sp = fbase.define("NSColorSpace", root, 0, 32);
    u64 ap = fbase.define("NSAppearance", root, 0, 16);
    unsafe {
        CLS[0] = c;
        CLS[1] = sp;
        CLS[2] = ap;
    }
    line.set_color_hook(base.fn_addr(quasar_nscolor_rgba));

    fbase.cm(ap, "appearanceNamed:", "@24@0:8@16", base.fn_addr(quasar_NSAppearance_appearanceNamed));
    fbase.cm(ap, "currentAppearance", "@16@0:8", base.fn_addr(quasar_NSAppearance_current));
    fbase.cm(ap, "currentDrawingAppearance", "@16@0:8", base.fn_addr(quasar_NSAppearance_current));
    fbase.cm(ap, "setCurrentAppearance:", "v24@0:8@16", base.fn_addr(quasar_NSAppearance_setCurrent));
    fbase.im(ap, "name", "@16@0:8", base.fn_addr(quasar_NSAppearance_name));
    fbase.im(ap, "bestMatchFromAppearancesWithNames:", "@24@0:8@16", base.fn_addr(quasar_NSAppearance_bestMatch));
    fbase.im(ap, "performAsCurrentDrawingAppearance:", "v24@0:8@?16", base.fn_addr(quasar_NSAppearance_performAsCurrent));

    str rgba4 = "@48@0:8d16d24d32d40";
    fbase.cm(c, "colorWithRed:green:blue:alpha:", rgba4, base.fn_addr(quasar_NSColor_rgba));
    fbase.cm(c, "colorWithSRGBRed:green:blue:alpha:", rgba4, base.fn_addr(quasar_NSColor_rgba));
    fbase.cm(c, "colorWithCalibratedRed:green:blue:alpha:", rgba4, base.fn_addr(quasar_NSColor_rgba));
    fbase.cm(c, "colorWithDeviceRed:green:blue:alpha:", rgba4, base.fn_addr(quasar_NSColor_rgba));
    fbase.cm(c, "colorWithDisplayP3Red:green:blue:alpha:", rgba4, base.fn_addr(quasar_NSColor_rgba));
    fbase.cm(c, "colorWithHue:saturation:brightness:alpha:", rgba4, base.fn_addr(quasar_NSColor_hsba));
    fbase.cm(c, "colorWithCalibratedHue:saturation:brightness:alpha:", rgba4, base.fn_addr(quasar_NSColor_hsba));
    fbase.cm(c, "colorWithDeviceHue:saturation:brightness:alpha:", rgba4, base.fn_addr(quasar_NSColor_hsba));
    fbase.cm(c, "colorWithWhite:alpha:", "@32@0:8d16d24", base.fn_addr(quasar_NSColor_white));
    fbase.cm(c, "colorWithCalibratedWhite:alpha:", "@32@0:8d16d24", base.fn_addr(quasar_NSColor_white));
    fbase.cm(c, "colorWithDeviceWhite:alpha:", "@32@0:8d16d24", base.fn_addr(quasar_NSColor_white));
    fbase.cm(c, "colorWithGenericGamma22White:alpha:", "@32@0:8d16d24", base.fn_addr(quasar_NSColor_white));
    fbase.cm(c, "colorWithCGColor:", "@24@0:8^{CGColor=}16", base.fn_addr(quasar_NSColor_withCGColor));
    fbase.cm(c, "colorNamed:", "@24@0:8@16", base.fn_addr(quasar_NSColor_named));
    fbase.cm(c, "colorNamed:bundle:", "@32@0:8@16@24", base.fn_addr(quasar_NSColor_named));
    fbase.cm(c, "blackColor", "@16@0:8", base.fn_addr(quasar_NSColor_black));
    fbase.cm(c, "whiteColor", "@16@0:8", base.fn_addr(quasar_NSColor_whiteColor));
    fbase.cm(c, "grayColor", "@16@0:8", base.fn_addr(quasar_NSColor_gray));
    fbase.cm(c, "lightGrayColor", "@16@0:8", base.fn_addr(quasar_NSColor_lightGray));
    fbase.cm(c, "darkGrayColor", "@16@0:8", base.fn_addr(quasar_NSColor_darkGray));
    fbase.cm(c, "clearColor", "@16@0:8", base.fn_addr(quasar_NSColor_clear));
    fbase.cm(c, "redColor", "@16@0:8", base.fn_addr(quasar_NSColor_red));
    fbase.cm(c, "greenColor", "@16@0:8", base.fn_addr(quasar_NSColor_green));
    fbase.cm(c, "blueColor", "@16@0:8", base.fn_addr(quasar_NSColor_blue));
    fbase.cm(c, "cyanColor", "@16@0:8", base.fn_addr(quasar_NSColor_cyan));
    fbase.cm(c, "yellowColor", "@16@0:8", base.fn_addr(quasar_NSColor_yellow));
    fbase.cm(c, "magentaColor", "@16@0:8", base.fn_addr(quasar_NSColor_magenta));
    fbase.cm(c, "orangeColor", "@16@0:8", base.fn_addr(quasar_NSColor_orange));
    fbase.cm(c, "purpleColor", "@16@0:8", base.fn_addr(quasar_NSColor_purple));
    fbase.cm(c, "brownColor", "@16@0:8", base.fn_addr(quasar_NSColor_brown));
    for (u32 i = 0; i < NSYSTEM; i++) sys(c, i);
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSColor_dealloc));
    fbase.im(c, "redComponent", "d16@0:8", base.fn_addr(quasar_NSColor_redComponent));
    fbase.im(c, "greenComponent", "d16@0:8", base.fn_addr(quasar_NSColor_greenComponent));
    fbase.im(c, "blueComponent", "d16@0:8", base.fn_addr(quasar_NSColor_blueComponent));
    fbase.im(c, "whiteComponent", "d16@0:8", base.fn_addr(quasar_NSColor_whiteComponent));
    fbase.im(c, "alphaComponent", "d16@0:8", base.fn_addr(quasar_NSColor_alphaComponent));
    fbase.im(c, "hueComponent", "d16@0:8", base.fn_addr(quasar_NSColor_hueComponent));
    fbase.im(c, "saturationComponent", "d16@0:8", base.fn_addr(quasar_NSColor_saturationComponent));
    fbase.im(c, "brightnessComponent", "d16@0:8", base.fn_addr(quasar_NSColor_brightnessComponent));
    fbase.im(c, "getRed:green:blue:alpha:", "v48@0:8^d16^d24^d32^d40", base.fn_addr(quasar_NSColor_getRGBA));
    fbase.im(c, "getHue:saturation:brightness:alpha:", "v48@0:8^d16^d24^d32^d40", base.fn_addr(quasar_NSColor_getHSBA));
    fbase.im(c, "getWhite:alpha:", "v32@0:8^d16^d24", base.fn_addr(quasar_NSColor_getWhite));
    fbase.im(c, "CGColor", "^{CGColor=}16@0:8", base.fn_addr(quasar_NSColor_CGColor));
    fbase.im(c, "colorWithAlphaComponent:", "@24@0:8d16", base.fn_addr(quasar_NSColor_withAlpha));
    fbase.im(c, "blendedColorWithFraction:ofColor:", "@32@0:8d16@24", base.fn_addr(quasar_NSColor_blended));
    fbase.im(c, "highlightWithLevel:", "@24@0:8d16", base.fn_addr(quasar_NSColor_highlight));
    fbase.im(c, "shadowWithLevel:", "@24@0:8d16", base.fn_addr(quasar_NSColor_shadow));
    fbase.im(c, "colorUsingColorSpace:", "@24@0:8@16", base.fn_addr(quasar_NSColor_usingSpace));
    fbase.im(c, "colorUsingColorSpaceName:", "@24@0:8@16", base.fn_addr(quasar_NSColor_usingSpaceName));
    fbase.im(c, "colorSpaceName", "@16@0:8", base.fn_addr(quasar_NSColor_spaceName));
    fbase.im(c, "colorSpace", "@16@0:8", base.fn_addr(quasar_NSColor_colorSpace));
    fbase.im(c, "numberOfComponents", "q16@0:8", base.fn_addr(quasar_NSColor_numberOfComponents));
    fbase.im(c, "type", "q16@0:8", base.fn_addr(quasar_NSColor_type));
    fbase.im(c, "set", "v16@0:8", base.fn_addr(quasar_NSColor_set));
    fbase.im(c, "setFill", "v16@0:8", base.fn_addr(quasar_NSColor_setFill));
    fbase.im(c, "setStroke", "v16@0:8", base.fn_addr(quasar_NSColor_setStroke));
    fbase.im(c, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSColor_isEqual));
    fbase.im(c, "hash", "Q16@0:8", base.fn_addr(quasar_NSColor_hash));
    fbase.im(c, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSColor_copy));
    fbase.im(c, "description", "@16@0:8", base.fn_addr(quasar_NSColor_description));

    fbase.cm(sp, "sRGBColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_sRGB));
    fbase.cm(sp, "genericRGBColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_genericRGB));
    fbase.cm(sp, "deviceRGBColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_deviceRGB));
    fbase.cm(sp, "extendedSRGBColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_extendedSRGB));
    fbase.cm(sp, "displayP3ColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_sRGB));
    fbase.cm(sp, "genericGrayColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_genericGray));
    fbase.cm(sp, "genericGamma22GrayColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_gamma22Gray));
    fbase.cm(sp, "deviceGrayColorSpace", "@16@0:8", base.fn_addr(quasar_NSColorSpace_deviceGray));
    fbase.im(sp, "colorSpaceModel", "q16@0:8", base.fn_addr(quasar_NSColorSpace_model));
    fbase.im(sp, "numberOfColorComponents", "q16@0:8", base.fn_addr(quasar_NSColorSpace_components));
    fbase.im(sp, "CGColorSpace", "^{CGColorSpace=}16@0:8", base.fn_addr(quasar_NSColorSpace_CGColorSpace));
    fbase.im(sp, "localizedName", "@16@0:8", base.fn_addr(quasar_NSColorSpace_name));
}

// ---- exports ----------------------------------------------------------------------------

constexpr u32 NCLASSES = 3;
public constexpr u32 COUNT = 2 * NCLASSES + 8;
static u64[8] CELLS = {};

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSColor";
        case 1: return "_OBJC_CLASS_$_NSColorSpace";
        case 2: return "_OBJC_CLASS_$_NSAppearance";
        case 3: return "_OBJC_METACLASS_$_NSColor";
        case 4: return "_OBJC_METACLASS_$_NSColorSpace";
        case 5: return "_OBJC_METACLASS_$_NSAppearance";
        case 6: return "_NSAppearanceNameAqua";
        case 7: return "_NSAppearanceNameDarkAqua";
        case 8: return "_NSAppearanceNameVibrantLight";
        case 9: return "_NSAppearanceNameVibrantDark";
        case 10: return "_NSCalibratedRGBColorSpace";
        case 11: return "_NSDeviceRGBColorSpace";
        case 12: return "_NSCalibratedWhiteColorSpace";
        case 13: return "_NSDeviceWhiteColorSpace";
        default: return "";
    }
}

public u64 address(u32 i) {
    unsafe {
        if (i < NCLASSES) return CLS[usize(i)];
        if (i < 2 * NCLASSES) {
            u64 c = CLS[usize(i - NCLASSES)];
            return c == 0 ? 0 : classes.isa(c);
        }
        init_strings();
        u32 k = i - 2 * NCLASSES;
        CELLS[usize(k)] = k < 4 ? NAMES[usize(k)] : SPACE_NAMES[usize(k - 4)];
        return u64(addr(&CELLS[usize(k)]));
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
