// emulator.graphics.font: CoreText's fonts and font descriptors over
// Pango and fontconfig (docs/FRAMEWORKS.md §6b, docs/APPKIT.md A3, AD-6).
//
// Names. A program asks for a font by PostScript or family name. Apple's
// names are mapped to fontconfig's generic families (AD-6):
//   system UI names (".AppleSystemUIFont", ".SF NS ...", "SF Pro ...",
//   "System Font"), "Helvetica", "Helvetica Neue", "Arial", "Lucida
//   Grande", "Geneva", "Verdana", "Tahoma"            -> sans-serif
//   "Times", "Times New Roman", "Georgia", "Palatino", "Baskerville",
//   "New York"                                         -> serif
//   "Menlo", "Monaco", "Courier", "Courier New", "SF Mono", "Andale Mono"
//                                                      -> monospace
// A PostScript style suffix ("-Bold", "-Italic", "-Oblique",
// "-BoldItalic", "-BoldOblique", "-Regular", "-Medium", "-Light",
// "-Semibold", "-Heavy", "-Black") sets the weight and slant. Any other
// name is given to fontconfig as a family; when fontconfig has nothing by
// that name it picks its default (normally the sans-serif font), and the
// font reports the names of the font it got: Quasar's fonts always report
// the host font's own names (CTFontCopyPostScriptName and the others), not
// the name asked for.
//
// Sizes are in points, one point per device unit, as in a bitmap context
// at scale 1. A size of 0 (or less) means 12, as in CoreText. Metrics
// come from Pango (ascent, descent, line height) and HarfBuzz (units per
// em, cap and x height, underline position and thickness). They differ
// from macOS's fonts; Quasar keeps its own numbers consistent (AD-6).
//
// Bold and italic: fontconfig chooses the face; when a family has no
// bold or italic face, it is synthesized (emboldened or slanted), so
// CTFontCreateCopyWithSymbolicTraits never returns NULL for these two.
//
// Font matrices are stored and reported; text is drawn with the context's
// text matrix, and the font's matrix is not applied (planned).
@mode(controlled) module emulator.graphics.font;
import emulator.core.log;
import emulator.graphics.geometry;
import emulator.graphics.pango;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

public constexpr u64 TYPE_FONT = 48;
public constexpr u64 TYPE_DESCRIPTOR = 49;

// Symbolic traits.
public constexpr u32 TRAIT_ITALIC = 1;
public constexpr u32 TRAIT_BOLD = 2;
public constexpr u32 TRAIT_MONOSPACE = 1 << 10;
public constexpr u32 CLASS_SANS = 8 << 28;      // kCTFontClassSansSerif
public constexpr u32 CLASS_SERIF = 2 << 28;     // kCTFontClassModernSerifs

// ---- strings (data symbols and keys) -----------------------------------------------

constexpr u32 NSTRINGS = 9;
static u64[9] STRINGS = {};
str<'static> string_text(u32 i) {
    switch (i) {
        case 0: return "NSFontNameAttribute";
        case 1: return "NSFontFamilyAttribute";
        case 2: return "NSFontSizeAttribute";
        case 3: return "NSCTFontTraitsAttribute";
        case 4: return "NSCTFontSymbolicTrait";
        case 5: return "NSCTFontWeightTrait";
        case 6: return "NSFontFaceAttribute";
        case 7: return "NSCTFontSlantTrait";
        case 8: return "NSFontMatrixAttribute";
        default: return "";
    }
}
public u64 key(u32 i) { unsafe { return STRINGS[usize(i)]; } }
public constexpr u32 K_NAME = 0;
public constexpr u32 K_FAMILY = 1;
public constexpr u32 K_SIZE = 2;
public constexpr u32 K_TRAITS = 3;
public constexpr u32 K_SYMBOLIC = 4;
public constexpr u32 K_WEIGHT = 5;
public constexpr u32 K_STYLE_NAME = 6;
public constexpr u32 K_SLANT = 7;

// ---- the name table (AD-6) ------------------------------------------------------------

bool same_ci(str a, str b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) {
        u8 x = a[i];
        u8 y = b[i];
        if (x >= 'A' && x <= 'Z') x = x + 32;
        if (y >= 'A' && y <= 'Z') y = y + 32;
        if (x != y) return false;
    }
    return true;
}
bool starts_ci(str a, str p) { return a.len >= p.len && same_ci(a.sub(0, p.len), p); }

// The generic family for an Apple name ("" when it is not one).
public str<'static> generic_for(str n) {
    if (starts_ci(n, ".AppleSystemUIFont") || starts_ci(n, ".SF") || starts_ci(n, "SF Pro") || starts_ci(n, "SFPro") ||
        starts_ci(n, ".Helvetica") || starts_ci(n, ".LucidaGrande") || same_ci(n, "System Font") || same_ci(n, "Helvetica") ||
        same_ci(n, "Helvetica Neue") || same_ci(n, "HelveticaNeue") || same_ci(n, "Arial") || same_ci(n, "ArialMT") ||
        same_ci(n, "Lucida Grande") || same_ci(n, "LucidaGrande") || same_ci(n, "Geneva") || same_ci(n, "Verdana") ||
        same_ci(n, "Tahoma")) {
        if (starts_ci(n, "SF Mono") || starts_ci(n, "SFMono") || starts_ci(n, ".SFMono") || starts_ci(n, ".SF Mono")) return "monospace";
        return "sans-serif";
    }
    if (same_ci(n, "Times") || same_ci(n, "Times New Roman") || same_ci(n, "TimesNewRomanPSMT") || same_ci(n, "Times-Roman") ||
        same_ci(n, "Georgia") || same_ci(n, "Palatino") || same_ci(n, "Baskerville") || same_ci(n, "New York") ||
        starts_ci(n, ".NewYork")) {
        return "serif";
    }
    if (same_ci(n, "Menlo") || same_ci(n, "Monaco") || same_ci(n, "Courier") || same_ci(n, "Courier New") ||
        same_ci(n, "CourierNewPSMT") || starts_ci(n, "SF Mono") || starts_ci(n, "SFMono") || same_ci(n, "Andale Mono") ||
        same_ci(n, "AndaleMono")) {
        return "monospace";
    }
    return "";
}

// A requested name split into a family, a weight and a slant.
public struct Request {
    buf.Buf family;   // NUL-terminated
    u64 weight;
    u64 style;
}

// The weight and slant of a PostScript style suffix; false when s is not one.
bool suffix(str s, u64& weight, u64& style) {
    if (same_ci(s, "Regular") || same_ci(s, "Roman") || same_ci(s, "Book")) { *weight = 400; *style = 0; return true; }
    if (same_ci(s, "Bold")) { *weight = 700; *style = 0; return true; }
    if (same_ci(s, "Italic") || same_ci(s, "Oblique")) { *weight = 400; *style = 2; return true; }
    if (same_ci(s, "BoldItalic") || same_ci(s, "BoldOblique")) { *weight = 700; *style = 2; return true; }
    if (same_ci(s, "Medium")) { *weight = 500; *style = 0; return true; }
    if (same_ci(s, "Light")) { *weight = 300; *style = 0; return true; }
    if (same_ci(s, "Semibold") || same_ci(s, "SemiBold") || same_ci(s, "Demibold")) { *weight = 600; *style = 0; return true; }
    if (same_ci(s, "Heavy") || same_ci(s, "Black")) { *weight = 900; *style = 0; return true; }
    return false;
}

// Whether a font made for name n is a font of that name: n is one of
// Apple's names (AD-6), a generic family, or the host family the font
// came from (NSFont's fontWithName:size: is nil otherwise).
public bool names_font(u64 n, u64 f) {
    if (!is_font(f)) return false;
    buf.Buf b = buf.make();
    string.utf8(n, &mut b);
    Request r = request(buf.view(&b));
    buf.release(&mut b);
    str fam = buf.view(&r.family);
    fam = fam.sub(0, fam.len - 1);
    bool ok = same_ci(fam, "sans-serif") || same_ci(fam, "serif") || same_ci(fam, "monospace");
    if (!ok) {
        u64 have = quasar_CTFontCopyFamilyName(f);
        u64 ps = quasar_CTFontCopyPostScriptName(f);
        buf.Buf h = buf.make();
        string.utf8(have, &mut h);
        ok = same_ci(buf.view(&h), fam);
        buf.release(&mut h);
        string.utf8(ps, &mut h);
        ok = ok || same_ci(buf.view(&h), fam);
        buf.release(&mut h);
        object.release(have);
        object.release(ps);
    }
    buf.release(&mut r.family);
    return ok;
}

public Request request(str n) {
    u64 w = 400;
    u64 st = 0;
    str base_name = n;
    for (usize i = n.len; i > 1; i--) {
        if (n[i - 1] == '-') {
            if (suffix(n.sub(i, n.len), &mut w, &mut st)) base_name = n.sub(0, i - 1);
            break;
        }
    }
    // "Helvetica Bold" style names (a space) too.
    if (base_name.len == n.len) {
        for (usize i = n.len; i > 1; i--) {
            if (n[i - 1] == ' ') {
                if (suffix(n.sub(i, n.len), &mut w, &mut st)) base_name = n.sub(0, i - 1);
                break;
            }
        }
    }
    buf.Buf b = buf.make();
    str g = generic_for(base_name);
    buf.text(&mut b, g.len > 0 ? g : base_name);
    buf.byte(&mut b, 0);
    return Request{.family = b, .weight = w, .style = st};
}

// ---- fonts -------------------------------------------------------------------------------
//
// +16 the Pango font (a reference), +24 its Pango description (owned),
// +32 size, +40 the matrix (6 doubles), +88 weight, +96 style, +104
// ascent, +112 descent, +120 leading, +128 the generic family asked for
// (0 sans, 1 serif, 2 monospace, 3 other), +136 UI font type + 1 (0 none).
constexpr usize FONT_SIZE = 144;

public bool is_font(u64 f) { return base.type_of(f) == TYPE_FONT; }
public u64 pfont(u64 f) { return base.load64(f + 16); }
public u64 pdesc(u64 f) { return base.load64(f + 24); }
public f64 size(u64 f) { return bitcast::<f64>(base.load64(f + 32)); }
public f64 ascent(u64 f) { return bitcast::<f64>(base.load64(f + 104)); }
public f64 descent(u64 f) { return bitcast::<f64>(base.load64(f + 112)); }
public f64 leading(u64 f) { return bitcast::<f64>(base.load64(f + 120)); }
public u64 weight(u64 f) { return base.load64(f + 88); }
public u64 style(u64 f) { return base.load64(f + 96); }
public u64 generic(u64 f) { return base.load64(f + 128); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }

public bool ready(str what) {
    if (pango.available()) return true;
    log.warn("{}: {}", what, pango.why());
    return false;
}

u64 generic_code(str family) {
    if (same_ci(family, "sans-serif")) return 0;
    if (same_ci(family, "serif")) return 1;
    if (same_ci(family, "monospace")) return 2;
    return 3;
}

// A new font for a family (NUL-terminated buffer), weight, style, size.
// Pango must be loaded and locked.
u64 make(const buf.Buf& family, u64 w, u64 st, f64 sz, u64 matrix) {
    f64 s = sz > 0.0 ? sz : 12.0;
    u64 d = pango.description(family->p, s, w, st);
    u64 pf = pango.load_font(d);
    if (pf == 0) {
        pango.description_free(d);
        return 0;
    }
    u64 f = base.create(TYPE_FONT, FONT_SIZE, 0);
    base.store64(f + 16, pf);
    base.store64(f + 24, d);
    setf(f, 32, s);
    if (matrix != 0) {
        base.copy(f + 40, matrix, 48);
    } else {
        setf(f, 40, 1.0);
        setf(f, 64, 1.0);
    }
    base.store64(f + 88, w);
    base.store64(f + 96, st);
    f64[3] m = {0.0, 0.0, 0.0};
    pango.metrics(pf, &mut m);
    setf(f, 104, m[0]);
    setf(f, 112, m[1]);
    f64 lead = m[2] - m[0] - m[1];
    setf(f, 120, lead > 0.0 ? lead : 0.0);
    base.store64(f + 128, generic_code(buf.view(family).sub(0, family->len - 1)));
    return f;
}

// A font for a CFString name (pango loaded and locked).
u64 by_name(u64 name, f64 sz, u64 matrix) {
    buf.Buf nb = buf.make();
    if (name != 0 && string.is_string(name)) string.utf8(name, &mut nb);
    Request r = request(buf.view(&nb));
    buf.release(&mut nb);
    u64 f = make(&r.family, r.weight, r.style, sz, matrix);
    buf.release(&mut r.family);
    return f;
}

public extern "C" u64 quasar_CTFontGetTypeID() { return TYPE_FONT; }

public extern "C" u64 quasar_CTFontCreateWithName(u64 name, f64 sz, u64 matrix) {
    if (!ready("CTFontCreateWithName")) return 0;
    pango.lock();
    u64 f = by_name(name, sz, matrix);
    pango.unlock();
    return f;
}

public extern "C" u64 quasar_CTFontCreateWithNameAndOptions(u64 name, f64 sz, u64 matrix, u64 options) {
    return quasar_CTFontCreateWithName(name, sz, matrix);
}

// The default size of each CTFontUIFontType (AppKit's: system 13, small
// 11, mini 9, label 10, tool tips 11, user and application 12, fixed
// pitch 10).
public f64 ui_size(u64 t) {
    if (t == 4 || t == 5 || t == 17 || t == 19 || t == 20 || t == 22 || t == 24 || t == 25) return 11.0;
    if (t == 6 || t == 7) return 9.0;
    if (t == 10) return 10.0;
    if (t == 1) return 10.0;
    if (t == 0 || t == 8 || t == 9) return 12.0;
    return 13.0;
}
bool ui_bold(u64 t) { return t == 3 || t == 5 || t == 7 || t == 11 || t == 15 || t == 18 || t == 20; }

// A system font: sans-serif (monospace for kCTFontUIFontUserFixedPitch),
// bold for the emphasized types.
public u64 ui_font(u64 t, f64 sz) {
    if (!ready("CTFontCreateUIFontForLanguage")) return 0;
    if (t > 26) return 0;   // kCTFontUIFontNone and unknown types
    buf.Buf b = buf.make();
    buf.text(&mut b, t == 1 ? "monospace" : "sans-serif");
    buf.byte(&mut b, 0);
    pango.lock();
    u64 f = make(&b, ui_bold(t) ? 700 : 400, 0, sz > 0.0 ? sz : ui_size(t), 0);
    pango.unlock();
    buf.release(&mut b);
    if (f != 0) base.store64(f + 136, t + 1);
    return f;
}

public extern "C" u64 quasar_CTFontCreateUIFontForLanguage(u32 t, f64 sz, u64 language) { return ui_font(u64(t), sz); }

// A copy of f with another size (0: the same), family (0: the same),
// weight and style.
u64 variant(u64 f, f64 sz, u64 matrix, u64 family_name, u64 w, u64 st) {
    pango.lock();
    buf.Buf b = buf.make();
    if (family_name != 0) {
        string.utf8(family_name, &mut b);
        Request r = request(buf.view(&b));
        buf.release(&mut b);
        b = r.family;
    } else {
        u64 fam = pango.description_family(pdesc(f));
        while (base.load8(fam) != 0) {
            buf.byte(&mut b, base.load8(fam));
            fam++;
        }
        buf.byte(&mut b, 0);
    }
    u64 n = make(&b, w, st, sz > 0.0 ? sz : size(f), matrix != 0 ? matrix : f + 40);
    if (n != 0 && family_name == 0) base.store64(n + 128, generic(f));
    pango.unlock();
    buf.release(&mut b);
    return n;
}

public extern "C" u64 quasar_CTFontCreateCopyWithAttributes(u64 f, f64 sz, u64 matrix, u64 desc) {
    if (!is_font(f)) return 0;
    if (is_descriptor(desc)) return font_from_descriptor(desc, sz > 0.0 ? sz : size(f), matrix != 0 ? matrix : f + 40, f);
    return variant(f, sz, matrix, 0, weight(f), style(f));
}

// Sets or clears bold and italic. Fontconfig synthesizes missing faces,
// so this never fails for those two traits; other traits are ignored.
public extern "C" u64 quasar_CTFontCreateCopyWithSymbolicTraits(u64 f, f64 sz, u64 matrix, u32 value, u32 mask) {
    if (!is_font(f)) return 0;
    u64 w = weight(f);
    u64 st = style(f);
    if ((mask & TRAIT_BOLD) != 0) w = (value & TRAIT_BOLD) != 0 ? 700 : 400;
    if ((mask & TRAIT_ITALIC) != 0) st = (value & TRAIT_ITALIC) != 0 ? 2 : 0;
    return variant(f, sz, matrix, 0, w, st);
}

public extern "C" u64 quasar_CTFontCreateCopyWithFamily(u64 f, f64 sz, u64 matrix, u64 family) {
    if (!is_font(f) || family == 0 || !string.is_string(family)) return 0;
    return variant(f, sz, matrix, family, weight(f), style(f));
}

public extern "C" f64 quasar_CTFontGetSize(u64 f) { return is_font(f) ? size(f) : 0.0; }
public extern "C" geometry.Affine quasar_CTFontGetMatrix(u64 f) {
    geometry.Affine m = geometry.Affine{1.0, 0.0, 0.0, 1.0, 0.0, 0.0};
    if (is_font(f)) unsafe { base.copy(u64(addr(&mut m)), f + 40, 48); }
    return m;
}
public extern "C" f64 quasar_CTFontGetAscent(u64 f) { return is_font(f) ? ascent(f) : 0.0; }
public extern "C" f64 quasar_CTFontGetDescent(u64 f) { return is_font(f) ? descent(f) : 0.0; }
public extern "C" f64 quasar_CTFontGetLeading(u64 f) { return is_font(f) ? leading(f) : 0.0; }

public extern "C" u32 quasar_CTFontGetUnitsPerEm(u64 f) {
    if (!is_font(f)) return 0;
    pango.lock();
    u64 u = pango.upem(pfont(f));
    pango.unlock();
    return u32(u);
}

f64 ot(u64 f, u32 tag, f64 otherwise) {
    pango.lock();
    optional<f64> v = pango.ot_metric(pfont(f), tag);
    pango.unlock();
    if (v is some(x)) return x;
    return otherwise;
}
u32 tag(str t) { return (u32(t[0]) << 24) | (u32(t[1]) << 16) | (u32(t[2]) << 8) | u32(t[3]); }

// Cap and x height as HarfBuzz gives them (the font's OS/2 table, or
// HarfBuzz's own estimate when the table has none; failing that 70% and
// 50% of the ascent); underline position (negative: below the baseline) and
// thickness from its post table (when missing: a tenth and a twentieth of
// the size).
public extern "C" f64 quasar_CTFontGetCapHeight(u64 f) { return is_font(f) ? ot(f, tag("cpht"), ascent(f) * 0.7) : 0.0; }
public extern "C" f64 quasar_CTFontGetXHeight(u64 f) { return is_font(f) ? ot(f, tag("xhgt"), ascent(f) * 0.5) : 0.0; }
public extern "C" f64 quasar_CTFontGetUnderlinePosition(u64 f) { return is_font(f) ? ot(f, tag("undo"), -size(f) / 10.0) : 0.0; }
public extern "C" f64 quasar_CTFontGetUnderlineThickness(u64 f) { return is_font(f) ? ot(f, tag("unds"), size(f) / 20.0) : 0.0; }
public extern "C" f64 quasar_CTFontGetSlantAngle(u64 f) { return is_font(f) && style(f) != 0 ? -12.0 : 0.0; }

public u32 traits(u64 f) {
    u32 t = 0;
    if (weight(f) >= 600) t = t | TRAIT_BOLD;
    if (style(f) != 0) t = t | TRAIT_ITALIC;
    if (generic(f) == 2) t = t | TRAIT_MONOSPACE;
    if (generic(f) == 0) t = t | CLASS_SANS;
    if (generic(f) == 1) t = t | CLASS_SERIF;
    return t;
}
public extern "C" u32 quasar_CTFontGetSymbolicTraits(u64 f) { return is_font(f) ? traits(f) : 0; }

// A name of the face Pango chose (OpenType name id), as a new CFString.
u64 face_name(u64 f, u32 id) {
    u8[256] b = {};
    pango.lock();
    u64 n = 0;
    unsafe { n = pango.ot_name(pfont(f), id, u64(addr(&mut b[0])), 256); }
    if (n == 0 && (id == 1 || id == 4)) {
        u64 fam = pango.description_family(pango.describe(pfont(f)));
        while (n < 255 && base.load8(fam + n) != 0) {
            b[usize(n)] = base.load8(fam + n);
            n++;
        }
    }
    pango.unlock();
    if (n > 255) n = 255;
    unsafe { return string.from_bytes(u64(addr(&b[0])), usize(n), string.ENC_UTF8); }
}
public extern "C" u64 quasar_CTFontCopyPostScriptName(u64 f) { return is_font(f) ? face_name(f, 6) : 0; }
public extern "C" u64 quasar_CTFontCopyFamilyName(u64 f) { return is_font(f) ? face_name(f, 1) : 0; }
public extern "C" u64 quasar_CTFontCopyFullName(u64 f) { return is_font(f) ? face_name(f, 4) : 0; }
public extern "C" u64 quasar_CTFontCopyDisplayName(u64 f) { return is_font(f) ? face_name(f, 4) : 0; }

// Glyphs for UTF-16 units (surrogate pairs: the glyph in the first, 0 in
// the second); true when every character has one.
public extern "C" bool quasar_CTFontGetGlyphsForCharacters(u64 f, u64 chars, u64 glyphs, i64 n) {
    if (!is_font(f) || n <= 0) return false;
    bool all = true;
    pango.lock();
    i64 i = 0;
    while (i < n) {
        u32 c = u32(base.load16(chars + u64(i) * 2));
        i64 w = 1;
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < n) {
            u32 d = u32(base.load16(chars + u64(i + 1) * 2));
            if (d >= 0xdc00 && d < 0xe000) {
                c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
                w = 2;
            }
        }
        u32 g = 0;
        if (pango.glyph(pfont(f), c) is some(x)) g = x;
        if (g == 0) all = false;
        base.store16(glyphs + u64(i) * 2, u16(g));
        if (w == 2) base.store16(glyphs + u64(i + 1) * 2, 0);
        i = i + w;
    }
    pango.unlock();
    return all;
}

// The advance of each glyph (horizontal), and their sum.
public extern "C" f64 quasar_CTFontGetAdvancesForGlyphs(u64 f, u32 orientation, u64 glyphs, u64 advances, i64 n) {
    if (!is_font(f)) return 0.0;
    f64 total = 0.0;
    pango.lock();
    for (i64 i = 0; i < n; i++) {
        i32[8] e = {0, 0, 0, 0, 0, 0, 0, 0};
        pango.glyph_extents(pfont(f), u32(base.load16(glyphs + u64(i) * 2)), &mut e);
        f64 w = f64(e[6]) / f64(pango.SCALE);
        if (advances != 0) {
            setf(advances, u64(i) * 16, w);
            setf(advances, u64(i) * 16 + 8, 0.0);
        }
        total = total + w;
    }
    pango.unlock();
    return total;
}

// Each glyph's ink box (y up from the baseline), and their union.
public extern "C" geometry.Rect quasar_CTFontGetBoundingRectsForGlyphs(u64 f, u32 orientation, u64 glyphs, u64 rects, i64 n) {
    geometry.Rect all = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    if (!is_font(f)) return all;
    bool first = true;
    pango.lock();
    for (i64 i = 0; i < n; i++) {
        i32[8] e = {0, 0, 0, 0, 0, 0, 0, 0};
        pango.glyph_extents(pfont(f), u32(base.load16(glyphs + u64(i) * 2)), &mut e);
        f64 s = f64(pango.SCALE);
        geometry.Rect r = geometry.Rect{geometry.Point{f64(e[0]) / s, 0.0 - f64(e[1] + e[3]) / s}, geometry.Size{f64(e[2]) / s, f64(e[3]) / s}};
        if (rects != 0) {
            setf(rects, u64(i) * 32, r.origin.x);
            setf(rects, u64(i) * 32 + 8, r.origin.y);
            setf(rects, u64(i) * 32 + 16, r.size.width);
            setf(rects, u64(i) * 32 + 24, r.size.height);
        }
        if (r.size.width > 0.0 && r.size.height > 0.0) {
            all = first ? r : geometry.union_rect(all, r);
            first = false;
        }
    }
    pango.unlock();
    return all;
}

// The families fontconfig knows, sorted.
public extern "C" u64 quasar_CTFontManagerCopyAvailableFontFamilyNames() {
    if (!ready("CTFontManagerCopyAvailableFontFamilyNames")) return 0;
    u64 out = array.quasar_CFArrayCreateMutable(0, 0, object.array_callbacks());
    pango.lock();
    i32[1] n = {0};
    u64 fams = 0;
    unsafe { fams = pango.families(u64(addr(&mut n[0]))); }
    u64 count = u64(n[0] > 0 ? n[0] : 0);
    u64 names = base.mem_alloc(usize(count * 8 + 8));
    for (u64 i = 0; i < count; i++) {
        u64 nm = pango.family_name(base.load64(fams + i * 8));
        u64 len = 0;
        while (base.load8(nm + len) != 0) len++;
        u64 s = string.from_bytes(nm, usize(len), string.ENC_UTF8);
        // Insertion into the sorted names.
        u64 j = i;
        while (j > 0 && string.quasar_CFStringCompare(base.load64(names + (j - 1) * 8), s, 0) > 0) {
            base.store64(names + j * 8, base.load64(names + (j - 1) * 8));
            j--;
        }
        base.store64(names + j * 8, s);
    }
    pango.g_free(fams);
    pango.unlock();
    for (u64 i = 0; i < count; i++) {
        array.quasar_CFArrayAppendValue(out, base.load64(names + i * 8));
        object.release(base.load64(names + i * 8));
    }
    base.mem_free(names);
    return out;
}

public extern "C" void quasar_ct_font_finalize(u64 f) {
    pango.lock();
    pango.unref(pfont(f));
    pango.description_free(pdesc(f));
    pango.unlock();
}

// ---- descriptors -------------------------------------------------------------------------
//
// +16 a CFDictionary of attributes (owned).

constexpr usize DESC_SIZE = 24;
public bool is_descriptor(u64 d) { return base.type_of(d) == TYPE_DESCRIPTOR; }
u64 attrs(u64 d) { return base.load64(d + 16); }

u64 new_dict() { return dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks()); }

u64 make_descriptor(u64 dict) {
    u64 d = base.create(TYPE_DESCRIPTOR, DESC_SIZE, 0);
    base.store64(d + 16, dict);
    return d;
}

public extern "C" u64 quasar_CTFontDescriptorGetTypeID() { return TYPE_DESCRIPTOR; }

public extern "C" u64 quasar_CTFontDescriptorCreateWithAttributes(u64 a) {
    u64 dict = a != 0 && base.type_of(a) == base.TYPE_DICTIONARY ? dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, a) : new_dict();
    return make_descriptor(dict);
}

public extern "C" u64 quasar_CTFontDescriptorCreateWithNameAndSize(u64 name, f64 sz) {
    u64 dict = new_dict();
    if (name != 0) dictionary.quasar_CFDictionarySetValue(dict, key(K_NAME), name);
    if (sz > 0.0) {
        u64 n = number.make_double(sz);
        dictionary.quasar_CFDictionarySetValue(dict, key(K_SIZE), n);
        object.release(n);
    }
    return make_descriptor(dict);
}

public extern "C" u64 quasar_CTFontDescriptorCopyAttributes(u64 d) {
    if (!is_descriptor(d)) return 0;
    return dictionary.quasar_CFDictionaryCreateCopy(0, attrs(d));
}

public extern "C" u64 quasar_CTFontDescriptorCopyAttribute(u64 d, u64 k) {
    if (!is_descriptor(d)) return 0;
    u64 v = dictionary.quasar_CFDictionaryGetValue(attrs(d), k);
    if (v != 0) base.retain(v);
    return v;
}

public extern "C" u64 quasar_CTFontDescriptorCreateCopyWithAttributes(u64 d, u64 a) {
    if (!is_descriptor(d)) return 0;
    u64 dict = dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, attrs(d));
    if (a != 0 && base.type_of(a) == base.TYPE_DICTIONARY) {
        for (i64 i = 0; i < dictionary.count(a); i++) {
            dictionary.quasar_CFDictionarySetValue(dict, dictionary.key_at(a, i), dictionary.value_at(a, i));
        }
    }
    return make_descriptor(dict);
}

public extern "C" u64 quasar_CTFontDescriptorCreateCopyWithFamily(u64 d, u64 family) {
    if (!is_descriptor(d) || family == 0) return 0;
    u64 dict = dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, attrs(d));
    dictionary.quasar_CFDictionarySetValue(dict, key(K_FAMILY), family);
    dictionary.quasar_CFDictionaryRemoveValue(dict, key(K_NAME));
    return make_descriptor(dict);
}

u32 symbolic_of(u64 dict) {
    u64 t = dictionary.quasar_CFDictionaryGetValue(dict, key(K_TRAITS));
    if (t == 0 || base.type_of(t) != base.TYPE_DICTIONARY) return 0;
    u64 s = dictionary.quasar_CFDictionaryGetValue(t, key(K_SYMBOLIC));
    if (s == 0 || base.type_of(s) != base.TYPE_NUMBER) return 0;
    return u32(u64(number.int_value(s)) & 0xffffffff);
}

void set_symbolic(u64 dict, u32 v) {
    u64 t = new_dict();
    u64 old = dictionary.quasar_CFDictionaryGetValue(dict, key(K_TRAITS));
    if (old != 0 && base.type_of(old) == base.TYPE_DICTIONARY) {
        for (i64 i = 0; i < dictionary.count(old); i++) dictionary.quasar_CFDictionarySetValue(t, dictionary.key_at(old, i), dictionary.value_at(old, i));
    }
    u64 n = number.make_int(i64(v));
    dictionary.quasar_CFDictionarySetValue(t, key(K_SYMBOLIC), n);
    object.release(n);
    dictionary.quasar_CFDictionarySetValue(dict, key(K_TRAITS), t);
    object.release(t);
}

public extern "C" u64 quasar_CTFontDescriptorCreateCopyWithSymbolicTraits(u64 d, u32 value, u32 mask) {
    if (!is_descriptor(d)) return 0;
    u64 dict = dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, attrs(d));
    set_symbolic(dict, (symbolic_of(dict) & ~mask) | (value & mask));
    return make_descriptor(dict);
}

// A font from a descriptor: its family (or name), size, and bold and
// italic from its symbolic traits or weight trait (>= 0.3 is bold).
public u64 font_from_descriptor(u64 d, f64 sz, u64 matrix, u64 like) {
    if (!ready("CTFontCreateWithFontDescriptor")) return 0;
    u64 dict = attrs(d);
    u64 nm = dictionary.quasar_CFDictionaryGetValue(dict, key(K_FAMILY));
    if (nm == 0) nm = dictionary.quasar_CFDictionaryGetValue(dict, key(K_NAME));
    f64 s = sz;
    if (s <= 0.0) {
        u64 n = dictionary.quasar_CFDictionaryGetValue(dict, key(K_SIZE));
        if (n != 0 && base.type_of(n) == base.TYPE_NUMBER) s = number.as_double(n);
    }
    pango.lock();
    buf.Buf nb = buf.make();
    if (nm != 0 && string.is_string(nm)) {
        string.utf8(nm, &mut nb);
    } else if (like != 0) {
        u64 fam = pango.description_family(pdesc(like));
        while (base.load8(fam) != 0) {
            buf.byte(&mut nb, base.load8(fam));
            fam++;
        }
    }
    Request r = request(buf.view(&nb));
    buf.release(&mut nb);
    u32 sym = symbolic_of(dict);
    u64 w = r.weight;
    u64 st = r.style;
    if (like != 0 && nm == 0) {
        w = weight(like);
        st = style(like);
    }
    if ((sym & TRAIT_BOLD) != 0) w = 700;
    if ((sym & TRAIT_ITALIC) != 0) st = 2;
    u64 t = dictionary.quasar_CFDictionaryGetValue(dict, key(K_TRAITS));
    if (t != 0 && base.type_of(t) == base.TYPE_DICTIONARY) {
        u64 wt = dictionary.quasar_CFDictionaryGetValue(t, key(K_WEIGHT));
        if (wt != 0 && base.type_of(wt) == base.TYPE_NUMBER && number.as_double(wt) >= 0.3) w = 700;
    }
    u64 f = make(&r.family, w, st, s, matrix);
    buf.release(&mut r.family);
    pango.unlock();
    return f;
}

public extern "C" u64 quasar_CTFontCreateWithFontDescriptor(u64 d, f64 sz, u64 matrix) {
    if (!is_descriptor(d)) return 0;
    return font_from_descriptor(d, sz, matrix, 0);
}

// The font's descriptor: its PostScript name, family, size and traits.
public extern "C" u64 quasar_CTFontCopyFontDescriptor(u64 f) {
    if (!is_font(f)) return 0;
    u64 dict = new_dict();
    u64 ps = quasar_CTFontCopyPostScriptName(f);
    u64 fam = quasar_CTFontCopyFamilyName(f);
    dictionary.quasar_CFDictionarySetValue(dict, key(K_NAME), ps);
    dictionary.quasar_CFDictionarySetValue(dict, key(K_FAMILY), fam);
    object.release(ps);
    object.release(fam);
    u64 n = number.make_double(size(f));
    dictionary.quasar_CFDictionarySetValue(dict, key(K_SIZE), n);
    object.release(n);
    set_symbolic(dict, traits(f));
    return make_descriptor(dict);
}

public extern "C" u64 quasar_CTFontCopyAttribute(u64 f, u64 k) {
    u64 d = quasar_CTFontCopyFontDescriptor(f);
    if (d == 0) return 0;
    u64 v = quasar_CTFontDescriptorCopyAttribute(d, k);
    object.release(d);
    return v;
}

public extern "C" void quasar_ct_descriptor_finalize(u64 d) { object.release(attrs(d)); }

// ---- set-up and exports -----------------------------------------------------------------

u64 immortal(u64 s) {
    base.store32(s + 12, 0xffffffff);
    return s;
}

public void init() {
    base.register(TYPE_FONT, "CTFont", base.fn_addr(quasar_ct_font_finalize), 0, 0, 0);
    base.register(TYPE_DESCRIPTOR, "CTFontDescriptor", base.fn_addr(quasar_ct_descriptor_finalize), 0, 0, 0);
    unsafe {
        if (STRINGS[0] != 0) return;
        for (u32 i = 0; i < NSTRINGS; i++) STRINGS[usize(i)] = immortal(string.from_str(string_text(i)));
    }
}

public constexpr u32 NFUNCTIONS = 38;
public constexpr u32 COUNT = 45;   // and seven data symbols (the keys)

static u64[7] CELLS = {};
u64 cell(u32 i) {
    unsafe {
        CELLS[usize(i)] = STRINGS[usize(i)];
        return u64(addr(&CELLS[usize(i)]));
    }
}

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CTFontGetTypeID";
        case 1: return "_CTFontCreateWithName";
        case 2: return "_CTFontCreateWithNameAndOptions";
        case 3: return "_CTFontCreateUIFontForLanguage";
        case 4: return "_CTFontCreateCopyWithAttributes";
        case 5: return "_CTFontCreateCopyWithSymbolicTraits";
        case 6: return "_CTFontCreateCopyWithFamily";
        case 7: return "_CTFontGetSize";
        case 8: return "_CTFontGetMatrix";
        case 9: return "_CTFontGetAscent";
        case 10: return "_CTFontGetDescent";
        case 11: return "_CTFontGetLeading";
        case 12: return "_CTFontGetUnitsPerEm";
        case 13: return "_CTFontGetCapHeight";
        case 14: return "_CTFontGetXHeight";
        case 15: return "_CTFontGetUnderlinePosition";
        case 16: return "_CTFontGetUnderlineThickness";
        case 17: return "_CTFontGetSlantAngle";
        case 18: return "_CTFontGetSymbolicTraits";
        case 19: return "_CTFontCopyPostScriptName";
        case 20: return "_CTFontCopyFamilyName";
        case 21: return "_CTFontCopyFullName";
        case 22: return "_CTFontCopyDisplayName";
        case 23: return "_CTFontGetGlyphsForCharacters";
        case 24: return "_CTFontGetAdvancesForGlyphs";
        case 25: return "_CTFontGetBoundingRectsForGlyphs";
        case 26: return "_CTFontManagerCopyAvailableFontFamilyNames";
        case 27: return "_CTFontDescriptorGetTypeID";
        case 28: return "_CTFontDescriptorCreateWithAttributes";
        case 29: return "_CTFontDescriptorCreateWithNameAndSize";
        case 30: return "_CTFontDescriptorCopyAttributes";
        case 31: return "_CTFontDescriptorCopyAttribute";
        case 32: return "_CTFontDescriptorCreateCopyWithAttributes";
        case 33: return "_CTFontDescriptorCreateCopyWithFamily";
        case 34: return "_CTFontDescriptorCreateCopyWithSymbolicTraits";
        case 35: return "_CTFontCreateWithFontDescriptor";
        case 36: return "_CTFontCopyFontDescriptor";
        case 37: return "_CTFontCopyAttribute";
        case 38: return "_kCTFontNameAttribute";
        case 39: return "_kCTFontFamilyNameAttribute";
        case 40: return "_kCTFontSizeAttribute";
        case 41: return "_kCTFontTraitsAttribute";
        case 42: return "_kCTFontSymbolicTrait";
        case 43: return "_kCTFontWeightTrait";
        case 44: return "_kCTFontStyleNameAttribute";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CTFontGetTypeID);
        case 1: return base.fn_addr(quasar_CTFontCreateWithName);
        case 2: return base.fn_addr(quasar_CTFontCreateWithNameAndOptions);
        case 3: return base.fn_addr(quasar_CTFontCreateUIFontForLanguage);
        case 4: return base.fn_addr(quasar_CTFontCreateCopyWithAttributes);
        case 5: return base.fn_addr(quasar_CTFontCreateCopyWithSymbolicTraits);
        case 6: return base.fn_addr(quasar_CTFontCreateCopyWithFamily);
        case 7: return base.fn_addr(quasar_CTFontGetSize);
        case 8: return base.fn_addr(quasar_CTFontGetMatrix);
        case 9: return base.fn_addr(quasar_CTFontGetAscent);
        case 10: return base.fn_addr(quasar_CTFontGetDescent);
        case 11: return base.fn_addr(quasar_CTFontGetLeading);
        case 12: return base.fn_addr(quasar_CTFontGetUnitsPerEm);
        case 13: return base.fn_addr(quasar_CTFontGetCapHeight);
        case 14: return base.fn_addr(quasar_CTFontGetXHeight);
        case 15: return base.fn_addr(quasar_CTFontGetUnderlinePosition);
        case 16: return base.fn_addr(quasar_CTFontGetUnderlineThickness);
        case 17: return base.fn_addr(quasar_CTFontGetSlantAngle);
        case 18: return base.fn_addr(quasar_CTFontGetSymbolicTraits);
        case 19: return base.fn_addr(quasar_CTFontCopyPostScriptName);
        case 20: return base.fn_addr(quasar_CTFontCopyFamilyName);
        case 21: return base.fn_addr(quasar_CTFontCopyFullName);
        case 22: return base.fn_addr(quasar_CTFontCopyDisplayName);
        case 23: return base.fn_addr(quasar_CTFontGetGlyphsForCharacters);
        case 24: return base.fn_addr(quasar_CTFontGetAdvancesForGlyphs);
        case 25: return base.fn_addr(quasar_CTFontGetBoundingRectsForGlyphs);
        case 26: return base.fn_addr(quasar_CTFontManagerCopyAvailableFontFamilyNames);
        case 27: return base.fn_addr(quasar_CTFontDescriptorGetTypeID);
        case 28: return base.fn_addr(quasar_CTFontDescriptorCreateWithAttributes);
        case 29: return base.fn_addr(quasar_CTFontDescriptorCreateWithNameAndSize);
        case 30: return base.fn_addr(quasar_CTFontDescriptorCopyAttributes);
        case 31: return base.fn_addr(quasar_CTFontDescriptorCopyAttribute);
        case 32: return base.fn_addr(quasar_CTFontDescriptorCreateCopyWithAttributes);
        case 33: return base.fn_addr(quasar_CTFontDescriptorCreateCopyWithFamily);
        case 34: return base.fn_addr(quasar_CTFontDescriptorCreateCopyWithSymbolicTraits);
        case 35: return base.fn_addr(quasar_CTFontCreateWithFontDescriptor);
        case 36: return base.fn_addr(quasar_CTFontCopyFontDescriptor);
        case 37: return base.fn_addr(quasar_CTFontCopyAttribute);
        default: return i < COUNT ? cell(i - NFUNCTIONS) : 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

public bool is_data(str n) {
    for (u32 i = NFUNCTIONS; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}
