// emulator.graphics.color: CGColorSpace, CGColor and CGGradient
// (docs/FRAMEWORKS.md §6, docs/APPKIT.md A2).
//
// Colour spaces have a model (gray, RGB, CMYK) and, when made by name, the
// name. Quasar does no colour management: every RGB space (device, sRGB,
// generic, Display P3, linear) is drawn as device RGB, every gray space
// as device gray, and CMYK is converted naively (r = (1 - c)(1 - k)).
// Components are kept as given; drawing clamps them to 0...1.
//
// A gradient keeps its stops as locations and RGBA colours (converted
// from its space when it is made).
@mode(controlled) module emulator.graphics.color;
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

public constexpr u64 TYPE_COLOR = 43;
public constexpr u64 TYPE_GRADIENT = 44;

public constexpr u64 MODEL_GRAY = 0;
public constexpr u64 MODEL_RGB = 1;
public constexpr u64 MODEL_CMYK = 2;

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }

public f64 clamp01(f64 v) { return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : (v != v ? 0.0 : v)); }

// ---- colour spaces ---------------------------------------------------------------------------

// +16 model, +24 name (a CFString, retained) or 0.
constexpr usize SPACE_SIZE = 32;

public u64 space_model(u64 s) { return base.load64(s + 16); }
public bool is_space(u64 s) { return base.type_of(s) == base.TYPE_COLORSPACE; }
public u64 components_of_model(u64 m) { return m == MODEL_RGB ? 3 : (m == MODEL_CMYK ? 4 : 1); }

public u64 make_space(u64 model, u64 name) {
    u64 s = base.create(base.TYPE_COLORSPACE, SPACE_SIZE, 0);
    base.store64(s + 16, model);
    if (name != 0) base.retain(name);
    base.store64(s + 24, name);
    return s;
}

// The names CGColorSpaceCreateWithName knows, with their models.
constexpr u32 NNAMES = 10;
static u64[10] NAMES = {};

str<'static> space_name(u32 i) {
    switch (i) {
        case 0: return "kCGColorSpaceSRGB";
        case 1: return "kCGColorSpaceGenericRGB";
        case 2: return "kCGColorSpaceGenericRGBLinear";
        case 3: return "kCGColorSpaceLinearSRGB";
        case 4: return "kCGColorSpaceExtendedSRGB";
        case 5: return "kCGColorSpaceDisplayP3";
        case 6: return "kCGColorSpaceGenericGray";
        case 7: return "kCGColorSpaceGenericGrayGamma2_2";
        case 8: return "kCGColorSpaceLinearGray";
        case 9: return "kCGColorSpaceGenericCMYK";
        default: return "";
    }
}

u64 name_model(u32 i) { return i < 6 ? MODEL_RGB : (i < 9 ? MODEL_GRAY : MODEL_CMYK); }

u64 named(u32 i) { unsafe { return NAMES[usize(i)]; } }

public extern "C" u64 quasar_CGColorSpaceCreateDeviceRGB() { return make_space(MODEL_RGB, 0); }
public extern "C" u64 quasar_CGColorSpaceCreateDeviceGray() { return make_space(MODEL_GRAY, 0); }
public extern "C" u64 quasar_CGColorSpaceCreateDeviceCMYK() { return make_space(MODEL_CMYK, 0); }
public extern "C" u64 quasar_CGColorSpaceGetTypeID() { return base.TYPE_COLORSPACE; }

public extern "C" u64 quasar_CGColorSpaceCreateWithName(u64 name) {
    if (name == 0 || !string.is_string(name)) return 0;
    for (u32 i = 0; i < NNAMES; i++) {
        if (string.equal(name, named(i))) return make_space(name_model(i), named(i));
    }
    return 0;
}

public extern "C" u64 quasar_CGColorSpaceGetName(u64 s) { return is_space(s) ? base.load64(s + 24) : 0; }

public extern "C" u64 quasar_CGColorSpaceCopyName(u64 s) {
    if (!is_space(s) || base.load64(s + 24) == 0) return 0;
    base.retain(base.load64(s + 24));
    return base.load64(s + 24);
}

public extern "C" u64 quasar_CGColorSpaceRetain(u64 s) {
    if (s != 0) base.retain(s);
    return s;
}

public extern "C" void quasar_CGColorSpaceRelease(u64 s) {
    if (s != 0) object.release(s);
}

public extern "C" i64 quasar_CGColorSpaceGetModel(u64 s) {
    if (!is_space(s)) return -1;   // kCGColorSpaceModelUnknown
    return i64(space_model(s));
}

public extern "C" u64 quasar_CGColorSpaceGetNumberOfComponents(u64 s) {
    if (!is_space(s)) return 0;
    return components_of_model(space_model(s));
}

public extern "C" void quasar_cg_space_finalize(u64 s) {
    if (base.load64(s + 24) != 0) object.release(base.load64(s + 24));
}

// ---- colours ----------------------------------------------------------------------------------

// +16 space (retained), +24 number of components (alpha included), +32
// the components (at most five doubles).
constexpr usize COLOR_SIZE = 72;

public bool is_color(u64 c) { return base.type_of(c) == TYPE_COLOR; }
public u64 color_space(u64 c) { return base.load64(c + 16); }
public u64 ncomponents(u64 c) { return base.load64(c + 24); }
public f64 component(u64 c, u64 i) { return getf(c, 32 + i * 8); }

public u64 make_color(u64 space, u64 comps) {
    u64 n = components_of_model(space_model(space)) + 1;
    u64 c = base.create(TYPE_COLOR, COLOR_SIZE, 0);
    base.retain(space);
    base.store64(c + 16, space);
    base.store64(c + 24, n);
    for (u64 i = 0; i < n; i++) setf(c, 32 + i * 8, getf(comps, i * 8));
    return c;
}

// RGBA (clamped) from components in a model; comps holds n + 1 doubles.
public void to_rgba(u64 model, u64 comps, f64[4]& out) {
    if (model == MODEL_GRAY) {
        f64 g = clamp01(getf(comps, 0));
        (*out)[0] = g;
        (*out)[1] = g;
        (*out)[2] = g;
        (*out)[3] = clamp01(getf(comps, 8));
    } else if (model == MODEL_RGB) {
        (*out)[0] = clamp01(getf(comps, 0));
        (*out)[1] = clamp01(getf(comps, 8));
        (*out)[2] = clamp01(getf(comps, 16));
        (*out)[3] = clamp01(getf(comps, 24));
    } else {
        f64 k = clamp01(getf(comps, 24));
        (*out)[0] = (1.0 - clamp01(getf(comps, 0))) * (1.0 - k);
        (*out)[1] = (1.0 - clamp01(getf(comps, 8))) * (1.0 - k);
        (*out)[2] = (1.0 - clamp01(getf(comps, 16))) * (1.0 - k);
        (*out)[3] = clamp01(getf(comps, 32));
    }
}

public void color_rgba(u64 c, f64[4]& out) { to_rgba(space_model(color_space(c)), c + 32, out); }

u64 generic(u64 model, f64 a, f64 b, f64 c, f64 d, f64 e, u32 name) {
    f64[5] comps = {a, b, c, d, e};
    u64 s = make_space(model, named(name));
    u64 col = 0;
    unsafe { col = make_color(s, u64(addr(&comps[0]))); }
    object.release(s);
    return col;
}

public extern "C" u64 quasar_CGColorCreate(u64 space, u64 comps) {
    if (!is_space(space) || comps == 0) return 0;
    return make_color(space, comps);
}

public extern "C" u64 quasar_CGColorCreateGenericRGB(f64 r, f64 g, f64 b, f64 a) { return generic(MODEL_RGB, r, g, b, a, 0.0, 1); }
public extern "C" u64 quasar_CGColorCreateSRGB(f64 r, f64 g, f64 b, f64 a) { return generic(MODEL_RGB, r, g, b, a, 0.0, 0); }
public extern "C" u64 quasar_CGColorCreateGenericGray(f64 g, f64 a) { return generic(MODEL_GRAY, g, a, 0.0, 0.0, 0.0, 6); }
public extern "C" u64 quasar_CGColorCreateGenericGrayGamma2_2(f64 g, f64 a) { return generic(MODEL_GRAY, g, a, 0.0, 0.0, 0.0, 7); }
public extern "C" u64 quasar_CGColorCreateGenericCMYK(f64 c, f64 m, f64 y, f64 k, f64 a) { return generic(MODEL_CMYK, c, m, y, k, a, 9); }

public extern "C" u64 quasar_CGColorCreateCopy(u64 c) {
    if (!is_color(c)) return 0;
    return make_color(color_space(c), c + 32);
}

public extern "C" u64 quasar_CGColorCreateCopyWithAlpha(u64 c, f64 a) {
    if (!is_color(c)) return 0;
    u64 n = make_color(color_space(c), c + 32);
    setf(n, 32 + (ncomponents(n) - 1) * 8, a);
    return n;
}

public extern "C" u64 quasar_CGColorGetTypeID() { return TYPE_COLOR; }

public extern "C" u64 quasar_CGColorRetain(u64 c) {
    if (c != 0) base.retain(c);
    return c;
}

public extern "C" void quasar_CGColorRelease(u64 c) {
    if (c != 0) object.release(c);
}

public bool colors_equal(u64 a, u64 b) {
    if (a == b) return true;
    if (!is_color(a) || !is_color(b)) return false;
    if (space_model(color_space(a)) != space_model(color_space(b)) || ncomponents(a) != ncomponents(b)) return false;
    for (u64 i = 0; i < ncomponents(a); i++) {
        if (component(a, i) != component(b, i)) return false;
    }
    return true;
}

public extern "C" u64 quasar_CGColorEqualToColor(u64 a, u64 b) { return colors_equal(a, b) ? 1 : 0; }
public extern "C" u64 quasar_CGColorGetNumberOfComponents(u64 c) { return is_color(c) ? ncomponents(c) : 0; }
public extern "C" u64 quasar_CGColorGetComponents(u64 c) { return is_color(c) ? c + 32 : 0; }
public extern "C" f64 quasar_CGColorGetAlpha(u64 c) { return is_color(c) ? component(c, ncomponents(c) - 1) : 0.0; }
public extern "C" u64 quasar_CGColorGetColorSpace(u64 c) { return is_color(c) ? color_space(c) : 0; }

// kCGColorWhite, kCGColorBlack and kCGColorClear: gray colours that live
// as long as the process.
static u64[3] CONSTANT_NAMES = {};
static u64[3] CONSTANTS = {};

public extern "C" u64 quasar_CGColorGetConstantColor(u64 name) {
    if (name == 0 || !string.is_string(name)) return 0;
    unsafe {
        for (usize i = 0; i < 3; i++) {
            if (string.equal(name, CONSTANT_NAMES[i])) return CONSTANTS[i];
        }
    }
    return 0;
}

public extern "C" u64 quasar_cg_color_equal_op(u64 a, u64 b) { return colors_equal(a, b) ? 1 : 0; }

public extern "C" void quasar_cg_color_finalize(u64 c) {
    object.release(color_space(c));
}

// ---- gradients --------------------------------------------------------------------------------

// +16 space (retained), +24 number of stops, +32 the stops: location,
// then r, g, b, a (five doubles each).
public bool is_gradient(u64 g) { return base.type_of(g) == TYPE_GRADIENT; }
public u64 stops(u64 g) { return base.load64(g + 24); }
public f64 stop_location(u64 g, u64 i) { return getf(base.load64(g + 32), i * 40); }
public f64 stop_channel(u64 g, u64 i, u64 k) { return getf(base.load64(g + 32), i * 40 + 8 + k * 8); }

u64 make_gradient(u64 space, u64 n) {
    u64 g = base.create(TYPE_GRADIENT, 40, 0);
    base.retain(space);
    base.store64(g + 16, space);
    base.store64(g + 24, n);
    base.store64(g + 32, base.mem_zalloc(usize(n * 40)));
    return g;
}

void set_stop(u64 g, u64 i, f64 loc, f64[4]& rgba) {
    u64 at = base.load64(g + 32) + i * 40;
    setf(at, 0, loc);
    for (u64 k = 0; k < 4; k++) setf(at, 8 + k * 8, (*rgba)[usize(k)]);
}

f64 default_location(u64 i, u64 n) { return n < 2 ? 0.0 : f64(i) / f64(n - 1); }

public extern "C" u64 quasar_CGGradientCreateWithColorComponents(u64 space, u64 comps, u64 locations, u64 n) {
    if (!is_space(space) || comps == 0 || n == 0) return 0;
    u64 per = components_of_model(space_model(space)) + 1;
    u64 g = make_gradient(space, n);
    f64[4] rgba = {0.0, 0.0, 0.0, 0.0};
    for (u64 i = 0; i < n; i++) {
        to_rgba(space_model(space), comps + i * per * 8, &mut rgba);
        set_stop(g, i, locations != 0 ? getf(locations, i * 8) : default_location(i, n), &mut rgba);
    }
    return g;
}

public extern "C" u64 quasar_CGGradientCreateWithColors(u64 space, u64 colors, u64 locations) {
    if (colors == 0 || !array.is_array(colors)) return 0;
    u64 n = u64(array.count(colors));
    if (n == 0) return 0;
    u64 sp = space;
    if (sp == 0) {
        sp = make_space(MODEL_RGB, 0);
    } else {
        if (!is_space(sp)) return 0;
        base.retain(sp);
    }
    u64 g = make_gradient(sp, n);
    object.release(sp);
    f64[4] rgba = {0.0, 0.0, 0.0, 0.0};
    for (u64 i = 0; i < n; i++) {
        u64 c = array.value(colors, i64(i));
        if (!is_color(c)) {
            log.warn("CGGradientCreateWithColors: element {} is not a CGColor", i);
            object.release(g);
            return 0;
        }
        color_rgba(c, &mut rgba);
        set_stop(g, i, locations != 0 ? getf(locations, i * 8) : default_location(i, n), &mut rgba);
    }
    return g;
}

public extern "C" u64 quasar_CGGradientGetTypeID() { return TYPE_GRADIENT; }

public extern "C" u64 quasar_CGGradientRetain(u64 g) {
    if (g != 0) base.retain(g);
    return g;
}

public extern "C" void quasar_CGGradientRelease(u64 g) {
    if (g != 0) object.release(g);
}

public extern "C" void quasar_cg_gradient_finalize(u64 g) {
    object.release(base.load64(g + 16));
    base.mem_free(base.load64(g + 32));
}

// ---- set-up and exports ---------------------------------------------------------------------

u64 immortal(u64 s) {
    base.store32(s + 12, 0xffffffff);
    return s;
}

public void init() {
    base.register(base.TYPE_COLORSPACE, "CGColorSpace", base.fn_addr(quasar_cg_space_finalize), 0, 0, 0);
    base.register(TYPE_COLOR, "CGColor", base.fn_addr(quasar_cg_color_finalize), base.fn_addr(quasar_cg_color_equal_op), 0, 0);
    base.register(TYPE_GRADIENT, "CGGradient", base.fn_addr(quasar_cg_gradient_finalize), 0, 0, 0);
    unsafe {
        if (NAMES[0] != 0) return;
        for (u32 i = 0; i < NNAMES; i++) NAMES[usize(i)] = immortal(string.from_str(space_name(i)));
        CONSTANT_NAMES[0] = immortal(string.from_str("kCGColorWhite"));
        CONSTANT_NAMES[1] = immortal(string.from_str("kCGColorBlack"));
        CONSTANT_NAMES[2] = immortal(string.from_str("kCGColorClear"));
        CONSTANTS[0] = immortal(generic(MODEL_GRAY, 1.0, 1.0, 0.0, 0.0, 0.0, 6));
        CONSTANTS[1] = immortal(generic(MODEL_GRAY, 0.0, 1.0, 0.0, 0.0, 0.0, 6));
        CONSTANTS[2] = immortal(generic(MODEL_GRAY, 0.0, 0.0, 0.0, 0.0, 0.0, 6));
    }
}

public constexpr u32 NFUNCTIONS = 33;
public constexpr u32 COUNT = 46;   // and 13 data symbols: the space names and the constant colour names

static u64[13] CELLS = {};
u64 cell(u32 i) {
    unsafe {
        if (i < NNAMES) {
            CELLS[usize(i)] = NAMES[usize(i)];
        } else {
            CELLS[usize(i)] = CONSTANT_NAMES[usize(i - NNAMES)];
        }
        return u64(addr(&CELLS[usize(i)]));
    }
}

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CGColorSpaceCreateDeviceRGB";
        case 1: return "_CGColorSpaceCreateDeviceGray";
        case 2: return "_CGColorSpaceGetTypeID";
        case 3: return "_CGColorSpaceRetain";
        case 4: return "_CGColorSpaceRelease";
        case 5: return "_CGColorSpaceGetModel";
        case 6: return "_CGColorSpaceGetNumberOfComponents";
        case 7: return "_CGColorSpaceCreateDeviceCMYK";
        case 8: return "_CGColorSpaceCreateWithName";
        case 9: return "_CGColorSpaceGetName";
        case 10: return "_CGColorSpaceCopyName";
        case 11: return "_CGColorCreate";
        case 12: return "_CGColorCreateGenericRGB";
        case 13: return "_CGColorCreateSRGB";
        case 14: return "_CGColorCreateGenericGray";
        case 15: return "_CGColorCreateGenericGrayGamma2_2";
        case 16: return "_CGColorCreateGenericCMYK";
        case 17: return "_CGColorCreateCopy";
        case 18: return "_CGColorCreateCopyWithAlpha";
        case 19: return "_CGColorGetTypeID";
        case 20: return "_CGColorRetain";
        case 21: return "_CGColorRelease";
        case 22: return "_CGColorEqualToColor";
        case 23: return "_CGColorGetNumberOfComponents";
        case 24: return "_CGColorGetComponents";
        case 25: return "_CGColorGetAlpha";
        case 26: return "_CGColorGetColorSpace";
        case 27: return "_CGColorGetConstantColor";
        case 28: return "_CGGradientCreateWithColorComponents";
        case 29: return "_CGGradientCreateWithColors";
        case 30: return "_CGGradientRetain";
        case 31: return "_CGGradientRelease";
        case 32: return "_CGGradientGetTypeID";
        case 33: return "_kCGColorSpaceSRGB";
        case 34: return "_kCGColorSpaceGenericRGB";
        case 35: return "_kCGColorSpaceGenericRGBLinear";
        case 36: return "_kCGColorSpaceLinearSRGB";
        case 37: return "_kCGColorSpaceExtendedSRGB";
        case 38: return "_kCGColorSpaceDisplayP3";
        case 39: return "_kCGColorSpaceGenericGray";
        case 40: return "_kCGColorSpaceGenericGrayGamma2_2";
        case 41: return "_kCGColorSpaceLinearGray";
        case 42: return "_kCGColorSpaceGenericCMYK";
        case 43: return "_kCGColorWhite";
        case 44: return "_kCGColorBlack";
        case 45: return "_kCGColorClear";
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
        case 7: return base.fn_addr(quasar_CGColorSpaceCreateDeviceCMYK);
        case 8: return base.fn_addr(quasar_CGColorSpaceCreateWithName);
        case 9: return base.fn_addr(quasar_CGColorSpaceGetName);
        case 10: return base.fn_addr(quasar_CGColorSpaceCopyName);
        case 11: return base.fn_addr(quasar_CGColorCreate);
        case 12: return base.fn_addr(quasar_CGColorCreateGenericRGB);
        case 13: return base.fn_addr(quasar_CGColorCreateSRGB);
        case 14: return base.fn_addr(quasar_CGColorCreateGenericGray);
        case 15: return base.fn_addr(quasar_CGColorCreateGenericGrayGamma2_2);
        case 16: return base.fn_addr(quasar_CGColorCreateGenericCMYK);
        case 17: return base.fn_addr(quasar_CGColorCreateCopy);
        case 18: return base.fn_addr(quasar_CGColorCreateCopyWithAlpha);
        case 19: return base.fn_addr(quasar_CGColorGetTypeID);
        case 20: return base.fn_addr(quasar_CGColorRetain);
        case 21: return base.fn_addr(quasar_CGColorRelease);
        case 22: return base.fn_addr(quasar_CGColorEqualToColor);
        case 23: return base.fn_addr(quasar_CGColorGetNumberOfComponents);
        case 24: return base.fn_addr(quasar_CGColorGetComponents);
        case 25: return base.fn_addr(quasar_CGColorGetAlpha);
        case 26: return base.fn_addr(quasar_CGColorGetColorSpace);
        case 27: return base.fn_addr(quasar_CGColorGetConstantColor);
        case 28: return base.fn_addr(quasar_CGGradientCreateWithColorComponents);
        case 29: return base.fn_addr(quasar_CGGradientCreateWithColors);
        case 30: return base.fn_addr(quasar_CGGradientRetain);
        case 31: return base.fn_addr(quasar_CGGradientRelease);
        case 32: return base.fn_addr(quasar_CGGradientGetTypeID);
        default: return i < COUNT ? cell(i - NFUNCTIONS) : 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

// Whether n is one of this module's data symbols.
public bool is_data(str n) {
    for (u32 i = NFUNCTIONS; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}
