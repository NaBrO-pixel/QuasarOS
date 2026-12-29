// emulator.cocoa.textkit: AppKit's text classes (docs/FRAMEWORKS.md §7a,
// docs/APPKIT.md A3).
//
// NSFont, NSFontDescriptor and NSMutableParagraphStyle are the classes of
// CoreText's CTFont, CTFontDescriptor and CTParagraphStyle objects (toll-
// free bridged; every paragraph style is an NSMutableParagraphStyle,
// whose setters raise on an immutable one). NSGraphicsContext wraps a
// bitmap context (the only kind Quasar has): flipped or not, its
// compositing operation, antialiasing and image interpolation, whether it
// draws to a screen (a window's, A4); there is one current context per
// process (the class methods save and restore it), not one per thread.
//
// String drawing (NSString and NSAttributedString) sets the text as a
// CoreText frame does (graphics/frame.nc) and draws it into the current
// context's CGContext: at a point without wrapping (unflipped: the point
// is the bottom left of the text; flipped: the top left), or in a
// rectangle wrapped at its width and clipped to it. Missing attributes
// are Helvetica 12 (AD-6) and black. Without a current context drawing
// logs a warning and does nothing.
@mode(controlled) module emulator.cocoa.textkit;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.font;
import emulator.graphics.frame;
import emulator.graphics.geometry;
import emulator.graphics.line;
import emulator.graphics.paragraph;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.cfattr;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

static u64[6] CLS = {};   // NSFont, NSFontDescriptor, NSParagraphStyle, NSMutableParagraphStyle, NSGraphicsContext
constexpr u32 C_FONT = 0;
constexpr u32 C_DESCRIPTOR = 1;
constexpr u32 C_PARAGRAPH = 2;
constexpr u32 C_MUTABLE_PARAGRAPH = 3;
constexpr u32 C_CONTEXT = 4;
u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }
public u64 context_class() { return cls(C_CONTEXT); }
public u64 font_class() { return cls(C_FONT); }

u64 ar(u64 o) { return o == 0 ? 0 : fbase.ar(o); }
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }

// ---- NSFont ------------------------------------------------------------------------------

public extern "C" u64 quasar_NSFont_systemFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(2, sz)); }
public extern "C" u64 quasar_NSFont_boldSystemFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(3, sz)); }
// Weights above NSFontWeightMedium (0.23) are bold.
public extern "C" u64 quasar_NSFont_systemFontOfSizeWeight(u64 c, u64 cmd, f64 sz, f64 w) { return ar(font.ui_font(w > 0.23 ? 3 : 2, sz)); }
public extern "C" u64 quasar_NSFont_monospacedSystemFontOfSizeWeight(u64 c, u64 cmd, f64 sz, f64 w) {
    u64 f = font.ui_font(1, sz > 0.0 ? sz : 13.0);
    if (w > 0.23 && f != 0) {
        u64 b = font.quasar_CTFontCreateCopyWithSymbolicTraits(f, 0.0, 0, font.TRAIT_BOLD, font.TRAIT_BOLD);
        object.release(f);
        f = b;
    }
    return ar(f);
}
public extern "C" u64 quasar_NSFont_userFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(0, sz)); }
public extern "C" u64 quasar_NSFont_userFixedPitchFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(1, sz)); }
public extern "C" u64 quasar_NSFont_labelFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(10, sz)); }
public extern "C" u64 quasar_NSFont_messageFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(23, sz)); }
public extern "C" u64 quasar_NSFont_menuFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(12, sz)); }
public extern "C" u64 quasar_NSFont_toolTipsFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(25, sz)); }
public extern "C" u64 quasar_NSFont_titleBarFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(15, sz)); }
public extern "C" u64 quasar_NSFont_controlContentFontOfSize(u64 c, u64 cmd, f64 sz) { return ar(font.ui_font(26, sz)); }
public extern "C" f64 quasar_NSFont_systemFontSize(u64 c, u64 cmd) { return 13.0; }
public extern "C" f64 quasar_NSFont_smallSystemFontSize(u64 c, u64 cmd) { return 11.0; }
public extern "C" f64 quasar_NSFont_labelFontSize(u64 c, u64 cmd) { return 10.0; }

// nil when the name is neither one of Apple's (AD-6) nor a host font.
public extern "C" u64 quasar_NSFont_fontWithNameSize(u64 c, u64 cmd, u64 name, f64 sz) {
    if (name == 0 || base.type_of(name) != base.TYPE_STRING) return 0;
    u64 f = font.quasar_CTFontCreateWithName(name, sz, 0);
    if (f == 0) return 0;
    if (!font.names_font(name, f)) {
        object.release(f);
        return 0;
    }
    return ar(f);
}
public extern "C" u64 quasar_NSFont_fontWithDescriptorSize(u64 c, u64 cmd, u64 d, f64 sz) {
    if (base.type_of(d) != font.TYPE_DESCRIPTOR) return 0;
    return ar(font.quasar_CTFontCreateWithFontDescriptor(d, sz, 0));
}

public extern "C" f64 quasar_NSFont_pointSize(u64 f, u64 cmd) { return font.quasar_CTFontGetSize(f); }
public extern "C" u64 quasar_NSFont_fontName(u64 f, u64 cmd) { return ar(font.quasar_CTFontCopyPostScriptName(f)); }
public extern "C" u64 quasar_NSFont_familyName(u64 f, u64 cmd) { return ar(font.quasar_CTFontCopyFamilyName(f)); }
public extern "C" u64 quasar_NSFont_displayName(u64 f, u64 cmd) { return ar(font.quasar_CTFontCopyDisplayName(f)); }
public extern "C" f64 quasar_NSFont_ascender(u64 f, u64 cmd) { return font.quasar_CTFontGetAscent(f); }
public extern "C" f64 quasar_NSFont_descender(u64 f, u64 cmd) { return 0.0 - font.quasar_CTFontGetDescent(f); }
public extern "C" f64 quasar_NSFont_leading(u64 f, u64 cmd) { return font.quasar_CTFontGetLeading(f); }
public extern "C" f64 quasar_NSFont_capHeight(u64 f, u64 cmd) { return font.quasar_CTFontGetCapHeight(f); }
public extern "C" f64 quasar_NSFont_xHeight(u64 f, u64 cmd) { return font.quasar_CTFontGetXHeight(f); }
public extern "C" f64 quasar_NSFont_underlinePosition(u64 f, u64 cmd) { return font.quasar_CTFontGetUnderlinePosition(f); }
public extern "C" f64 quasar_NSFont_underlineThickness(u64 f, u64 cmd) { return font.quasar_CTFontGetUnderlineThickness(f); }
public extern "C" f64 quasar_NSFont_italicAngle(u64 f, u64 cmd) { return font.quasar_CTFontGetSlantAngle(f); }
public extern "C" u8 quasar_NSFont_isFixedPitch(u64 f, u64 cmd) { return (font.quasar_CTFontGetSymbolicTraits(f) & font.TRAIT_MONOSPACE) != 0 ? 1 : 0; }
public extern "C" u64 quasar_NSFont_fontDescriptor(u64 f, u64 cmd) { return ar(font.quasar_CTFontCopyFontDescriptor(f)); }
// Fonts and descriptors are immutable: a copy is the same object.
public extern "C" u64 quasar_NSText_copy(u64 o, u64 cmd, u64 zone) { return fbase.retain(o); }

// ---- NSFontDescriptor ---------------------------------------------------------------------

public extern "C" u64 quasar_NSFontDescriptor_withNameSize(u64 c, u64 cmd, u64 name, f64 sz) {
    return ar(font.quasar_CTFontDescriptorCreateWithNameAndSize(name, sz));
}
public extern "C" u64 quasar_NSFontDescriptor_withAttributes(u64 c, u64 cmd, u64 a) {
    return ar(font.quasar_CTFontDescriptorCreateWithAttributes(a));
}
public extern "C" u64 quasar_NSFontDescriptor_fontAttributes(u64 d, u64 cmd) { return ar(font.quasar_CTFontDescriptorCopyAttributes(d)); }
public extern "C" u64 quasar_NSFontDescriptor_objectForKey(u64 d, u64 cmd, u64 k) { return ar(font.quasar_CTFontDescriptorCopyAttribute(d, k)); }
public extern "C" u64 quasar_NSFontDescriptor_postscriptName(u64 d, u64 cmd) {
    return ar(font.quasar_CTFontDescriptorCopyAttribute(d, font.key(font.K_NAME)));
}
public extern "C" f64 quasar_NSFontDescriptor_pointSize(u64 d, u64 cmd) {
    u64 v = font.quasar_CTFontDescriptorCopyAttribute(d, font.key(font.K_SIZE));
    if (v == 0) return 0.0;
    f64 r = base.type_of(v) == base.TYPE_NUMBER ? number.as_double(v) : 0.0;
    object.release(v);
    return r;
}
public extern "C" u32 quasar_NSFontDescriptor_symbolicTraits(u64 d, u64 cmd) {
    u64 t = font.quasar_CTFontDescriptorCopyAttribute(d, font.key(font.K_TRAITS));
    if (t == 0) return 0;
    u32 r = 0;
    if (base.type_of(t) == base.TYPE_DICTIONARY) {
        u64 s = dictionary.quasar_CFDictionaryGetValue(t, font.key(font.K_SYMBOLIC));
        if (s != 0 && base.type_of(s) == base.TYPE_NUMBER) r = u32(u64(number.int_value(s)) & 0xffffffff);
    }
    object.release(t);
    return r;
}
// The traits replace the descriptor's (NSFontDescriptor's rule).
public extern "C" u64 quasar_NSFontDescriptor_withSymbolicTraits(u64 d, u64 cmd, u32 t) {
    return ar(font.quasar_CTFontDescriptorCreateCopyWithSymbolicTraits(d, t, 0xffffffff));
}
public extern "C" u64 quasar_NSFontDescriptor_withFamily(u64 d, u64 cmd, u64 fam) {
    return ar(font.quasar_CTFontDescriptorCreateCopyWithFamily(d, fam));
}
public extern "C" u64 quasar_NSFontDescriptor_addingAttributes(u64 d, u64 cmd, u64 a) {
    return ar(font.quasar_CTFontDescriptorCreateCopyWithAttributes(d, a));
}

// ---- NSParagraphStyle ---------------------------------------------------------------------

static u64 DEFAULT_STYLE = 0;
public extern "C" u64 quasar_NSParagraphStyle_defaultParagraphStyle(u64 c, u64 cmd) {
    unsafe {
        if (DEFAULT_STYLE == 0) {
            u64 p = paragraph.make(false);
            base.store32(p + 12, 0xffffffff);
            DEFAULT_STYLE = p;
        }
        return DEFAULT_STYLE;
    }
}
// Instances are CTParagraphStyles: mutable when made by
// NSMutableParagraphStyle.
public extern "C" u64 quasar_NSParagraphStyle_alloc(u64 c, u64 cmd) { return paragraph.make(c == cls(C_MUTABLE_PARAGRAPH)); }
public extern "C" u64 quasar_NSParagraphStyle_allocWithZone(u64 c, u64 cmd, u64 z) { return paragraph.make(c == cls(C_MUTABLE_PARAGRAPH)); }
public extern "C" u64 quasar_NSParagraphStyle_init(u64 p, u64 cmd) { return p; }
public extern "C" u64 quasar_NSParagraphStyle_copy(u64 p, u64 cmd, u64 z) { return paragraph.copy(p, false); }
public extern "C" u64 quasar_NSParagraphStyle_mutableCopy(u64 p, u64 cmd, u64 z) { return paragraph.copy(p, true); }

public extern "C" i64 quasar_NSParagraphStyle_alignment(u64 p, u64 cmd) { return i64(paragraph.alignment(p)); }
public extern "C" u64 quasar_NSParagraphStyle_lineBreakMode(u64 p, u64 cmd) { return paragraph.break_mode(p); }
public extern "C" i64 quasar_NSParagraphStyle_baseWritingDirection(u64 p, u64 cmd) {
    u64 v = paragraph.raw(p, paragraph.BASE_WRITING_DIRECTION) & 0xff;
    return v >= 0x80 ? i64(v) - 256 : i64(v);
}

void mutate(u64 p, str what) {
    if (!paragraph.is_mutable(p)) fbase.raise(fbase.INVALID_ARGUMENT, what);
}
public extern "C" void quasar_NSParagraphStyle_setAlignment(u64 p, u64 cmd, i64 v) {
    mutate(p, "-[NSParagraphStyle setAlignment:]: the paragraph style is immutable");
    paragraph.set_raw(p, paragraph.ALIGNMENT, u64(v) & 0xff);
}
public extern "C" void quasar_NSParagraphStyle_setLineBreakMode(u64 p, u64 cmd, u64 v) {
    mutate(p, "-[NSParagraphStyle setLineBreakMode:]: the paragraph style is immutable");
    paragraph.set_raw(p, paragraph.LINE_BREAK_MODE, v & 0xff);
}
public extern "C" void quasar_NSParagraphStyle_setBaseWritingDirection(u64 p, u64 cmd, i64 v) {
    mutate(p, "-[NSParagraphStyle setBaseWritingDirection:]: the paragraph style is immutable");
    paragraph.set_raw(p, paragraph.BASE_WRITING_DIRECTION, u64(v) & 0xff);
}

// The CGFloat properties: getter, setter and specifier.
constexpr u32 NFLOATS = 11;
str<'static> float_getter(u32 i) {
    switch (i) {
        case 0: return "lineSpacing";
        case 1: return "paragraphSpacing";
        case 2: return "paragraphSpacingBefore";
        case 3: return "firstLineHeadIndent";
        case 4: return "headIndent";
        case 5: return "tailIndent";
        case 6: return "minimumLineHeight";
        case 7: return "maximumLineHeight";
        case 8: return "lineHeightMultiple";
        case 9: return "defaultTabInterval";
        default: return "hyphenationFactor";
    }
}
str<'static> float_setter(u32 i) {
    switch (i) {
        case 0: return "setLineSpacing:";
        case 1: return "setParagraphSpacing:";
        case 2: return "setParagraphSpacingBefore:";
        case 3: return "setFirstLineHeadIndent:";
        case 4: return "setHeadIndent:";
        case 5: return "setTailIndent:";
        case 6: return "setMinimumLineHeight:";
        case 7: return "setMaximumLineHeight:";
        case 8: return "setLineHeightMultiple:";
        case 9: return "setDefaultTabInterval:";
        default: return "setHyphenationFactor:";
    }
}
// The specifier of property i (hyphenation has none: kept nowhere, 0).
u32 float_spec(u32 i) {
    switch (i) {
        case 0: return paragraph.LINE_SPACING_ADJUSTMENT;
        case 1: return paragraph.PARAGRAPH_SPACING;
        case 2: return paragraph.PARAGRAPH_SPACING_BEFORE;
        case 3: return paragraph.FIRST_LINE_HEAD_INDENT;
        case 4: return paragraph.HEAD_INDENT;
        case 5: return paragraph.TAIL_INDENT;
        case 6: return paragraph.MINIMUM_LINE_HEIGHT;
        case 7: return paragraph.MAXIMUM_LINE_HEIGHT;
        case 8: return paragraph.LINE_HEIGHT_MULTIPLE;
        case 9: return paragraph.DEFAULT_TAB_INTERVAL;
        default: return 99;
    }
}
u32 float_index(u64 cmd, bool setter) {
    for (u32 i = 0; i < NFLOATS; i++) {
        if (classes.sel_intern_str(setter ? float_setter(i) : float_getter(i)) == cmd) return i;
    }
    return NFLOATS;
}
public extern "C" f64 quasar_NSParagraphStyle_floatGetter(u64 p, u64 cmd) {
    u32 k = float_spec(float_index(cmd, false));
    return k < 18 ? paragraph.value(p, k) : 0.0;
}
public extern "C" void quasar_NSParagraphStyle_floatSetter(u64 p, u64 cmd, f64 v) {
    mutate(p, "-[NSParagraphStyle set...:]: the paragraph style is immutable");
    u32 k = float_spec(float_index(cmd, true));
    if (k < 18) paragraph.set_value(p, k, v);
}
public extern "C" u64 quasar_NSParagraphStyle_tabStops(u64 p, u64 cmd) {
    u64 t = paragraph.raw(p, paragraph.TAB_STOPS);
    return t != 0 ? t : ar(array.quasar_CFArrayCreate(0, 0, 0, object.array_callbacks()));
}

// ---- NSGraphicsContext -------------------------------------------------------------------
//
// +8 the CGContext (retained), +16 1 when flipped.
static u64 CURRENT = 0;
static u64[32] SAVED = {};
static u64 NSAVED = 0;

public u64 current() { unsafe { return CURRENT; } }
public u64 current_cg() { u64 c = current(); return c == 0 ? 0 : base.load64(c + 8); }
public bool current_flipped() { u64 c = current(); return c != 0 && base.load64(c + 16) != 0; }

public extern "C" u64 quasar_NSGraphicsContext_withCGContext(u64 c, u64 cmd, u64 cg, u8 flipped) {
    if (!bitmap.is_bitmap_context(cg)) {
        log.warn("+[NSGraphicsContext graphicsContextWithCGContext:flipped:]: not a bitmap context (the only contexts Quasar has)");
        return 0;
    }
    u64 o = nsobject.create(c, 0);
    base.retain(cg);
    base.store64(o + 8, cg);
    base.store64(o + 16, flipped != 0 ? 1 : 0);
    return ar(o);
}
public extern "C" void quasar_NSGraphicsContext_dealloc(u64 o, u64 cmd) {
    if (base.load64(o + 8) != 0) object.release(base.load64(o + 8));
    nsobject.dispose(o);
}
public extern "C" u64 quasar_NSGraphicsContext_currentContext(u64 c, u64 cmd) { return current(); }
public extern "C" void quasar_NSGraphicsContext_setCurrentContext(u64 c, u64 cmd, u64 o) {
    unsafe {
        if (o != 0) fbase.retain(o);
        if (CURRENT != 0) arc.quasar_objc_release(CURRENT);
        CURRENT = o;
    }
}
public extern "C" u64 quasar_NSGraphicsContext_CGContext(u64 o, u64 cmd) { return base.load64(o + 8); }
// NSCompositingOperation to CGBlendMode (Highlight is SourceOver, as
// AppKit documents; PlusDarker is refused by CoreGraphics, FRAMEWORKS.md §6).
public i32 blend_mode(u64 op) {
    switch (op) {
        case 0: return 16;
        case 1: return 17;
        case 2: return 0;
        case 3: return 18;
        case 4: return 19;
        case 5: return 20;
        case 6: return 21;
        case 7: return 22;
        case 8: return 23;
        case 9: return 24;
        case 10: return 25;
        case 11: return 26;
        case 12: return 0;
        case 13: return 27;
        default: return op >= 14 && op <= 28 ? i32(op - 13) : 0;
    }
}
// +24 the compositing operation, +32 1 when antialiasing is off, +40 the
// image interpolation, +48 1 when drawing to a screen (a window's).
public extern "C" u64 quasar_NSGraphicsContext_compositingOperation(u64 o, u64 cmd) {
    u64 v = base.load64(o + 24);
    return v == 0 ? 2 : v - 1;
}
public extern "C" void quasar_NSGraphicsContext_setCompositingOperation(u64 o, u64 cmd, u64 op) {
    base.store64(o + 24, op + 1);
    bitmap.quasar_CGContextSetBlendMode(base.load64(o + 8), blend_mode(op));
}
public extern "C" u8 quasar_NSGraphicsContext_shouldAntialias(u64 o, u64 cmd) { return base.load64(o + 32) == 0 ? 1 : 0; }
public extern "C" void quasar_NSGraphicsContext_setShouldAntialias(u64 o, u64 cmd, u8 v) {
    base.store64(o + 32, v != 0 ? 0 : 1);
    bitmap.quasar_CGContextSetShouldAntialias(base.load64(o + 8), v != 0 ? 1 : 0);
}
// NSImageInterpolation: Default 0, None 1, Low 2, Medium 4, High 3 (the
// CGInterpolationQuality values).
public extern "C" u64 quasar_NSGraphicsContext_imageInterpolation(u64 o, u64 cmd) { return base.load64(o + 40); }
public extern "C" void quasar_NSGraphicsContext_setImageInterpolation(u64 o, u64 cmd, u64 v) {
    base.store64(o + 40, v);
    bitmap.quasar_CGContextSetInterpolationQuality(base.load64(o + 8), i32(v));
}
public extern "C" void quasar_NSGraphicsContext_flushGraphics(u64 o, u64 cmd) {}
public extern "C" u8 quasar_NSGraphicsContext_isDrawingToScreen(u64 o, u64 cmd) { return u8(base.load64(o + 48)); }
public void set_drawing_to_screen(u64 o, bool v) { base.store64(o + 48, v ? 1 : 0); }
public extern "C" u8 quasar_NSGraphicsContext_currentDrawingToScreen(u64 c, u64 cmd) {
    u64 o = current();
    return o == 0 ? 0 : u8(base.load64(o + 48));
}
public extern "C" u8 quasar_NSGraphicsContext_isFlipped(u64 o, u64 cmd) { return base.load64(o + 16) != 0 ? 1 : 0; }
public extern "C" void quasar_NSGraphicsContext_saveInstance(u64 o, u64 cmd) { bitmap.quasar_CGContextSaveGState(base.load64(o + 8)); }
public extern "C" void quasar_NSGraphicsContext_restoreInstance(u64 o, u64 cmd) { bitmap.quasar_CGContextRestoreGState(base.load64(o + 8)); }
// The class methods save the current context (and its graphics state)
// and restore both.
public extern "C" void quasar_NSGraphicsContext_saveGraphicsState(u64 c, u64 cmd) {
    unsafe {
        if (NSAVED == 32) {
            log.warn("+[NSGraphicsContext saveGraphicsState]: more than 32 saved; not saved");
            return;
        }
        u64 o = CURRENT;
        if (o != 0) {
            fbase.retain(o);
            bitmap.quasar_CGContextSaveGState(base.load64(o + 8));
        }
        SAVED[usize(NSAVED)] = o;
        NSAVED++;
    }
}
public extern "C" void quasar_NSGraphicsContext_restoreGraphicsState(u64 c, u64 cmd) {
    unsafe {
        if (NSAVED == 0) {
            log.warn("+[NSGraphicsContext restoreGraphicsState]: nothing saved");
            return;
        }
        NSAVED--;
        u64 o = SAVED[usize(NSAVED)];
        quasar_NSGraphicsContext_setCurrentContext(c, cmd, o);
        if (o != 0) {
            bitmap.quasar_CGContextRestoreGState(base.load64(o + 8));
            arc.quasar_objc_release(o);
        }
    }
}

// ---- string drawing ------------------------------------------------------------------------

public constexpr u64 USES_LINE_FRAGMENT_ORIGIN = 1;

// An attributed string for s with attrs (+1).
u64 attributed(u64 s, u64 attrs) { return cfattr.quasar_CFAttributedStringCreate(0, s, attrs); }

// Draws astr at p (width < 0) or in rect (x, y, width, height).
void draw(u64 astr, f64 x, f64 y, f64 width, f64 height, str what) {
    u64 cg = current_cg();
    if (cg == 0) {
        log.warn("{}: there is no current graphics context; nothing drawn", what);
        return;
    }
    if (!line.text_ready(what)) return;
    bool flipped = current_flipped();
    frame.Set s = frame.set_lines(astr, 0, 0, width, -1.0);
    bool clip = width >= 0.0;
    if (clip) {
        bitmap.quasar_CGContextSaveGState(cg);
        bitmap.quasar_CGContextClipToRect(cg, geometry.Rect{geometry.Point{x, y}, geometry.Size{width, height}});
    }
    geometry.Affine keep_m = bitmap.quasar_CGContextGetTextMatrix(cg);
    geometry.Point keep_p = bitmap.quasar_CGContextGetTextPosition(cg);
    bitmap.quasar_CGContextSetTextMatrix(cg, geometry.Affine{1.0, 0.0, 0.0, flipped ? -1.0 : 1.0, 0.0, 0.0});
    f64 top = flipped ? y : (clip ? y + height : y + s.height);
    for (i64 i = 0; i < s.count; i++) {
        f64 ox = getf(s.origins, u64(i) * 16);
        f64 down = getf(s.origins, u64(i) * 16 + 8);
        if (clip && down - 100.0 > height) break;
        bitmap.quasar_CGContextSetTextPosition(cg, x + ox, flipped ? top + down : top - down);
        line.draw_line(array.value(s.lines, i), cg);
    }
    bitmap.quasar_CGContextSetTextMatrix(cg, keep_m);
    bitmap.quasar_CGContextSetTextPosition(cg, keep_p.x, keep_p.y);
    if (clip) bitmap.quasar_CGContextRestoreGState(cg);
    object.release(s.lines);
    base.mem_free(s.origins);
    base.mem_free(s.tops);
}

// One line of astr as drawAtPoint: lays it out (A12b): the distance from
// the top of its block down to its first and to its last baseline, and
// the block's height, in out[0..3]. False (out unchanged) without text.
public bool line_block(u64 astr, f64[3]& out) {
    if (!line.text_ready("baselines")) return false;
    frame.Set s = frame.set_lines(astr, 0, 0, -1.0, -1.0);
    bool ok = s.count > 0;
    if (ok) {
        (*out)[0] = getf(s.origins, 8);
        (*out)[1] = getf(s.origins, u64(s.count - 1) * 16 + 8);
        (*out)[2] = s.height;
    }
    object.release(s.lines);
    base.mem_free(s.origins);
    base.mem_free(s.tops);
    return ok;
}
geometry.Size measure(u64 astr) {
    if (!line.text_ready("sizeWithAttributes:")) return geometry.Size{0.0, 0.0};
    frame.Set s = frame.set_lines(astr, 0, 0, -1.0, -1.0);
    object.release(s.lines);
    base.mem_free(s.origins);
    base.mem_free(s.tops);
    return geometry.Size{s.width, s.height};
}

// With NSStringDrawingUsesLineFragmentOrigin: the lines wrapped at the
// width (0: unlimited), within the height (0: unlimited), from (0, 0);
// without: the text as one line, its origin the baseline's (y = -descent).
void bounding(u64 out, u64 astr, geometry.Size sz, u64 options) {
    geometry.Rect r = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    if (line.text_ready("boundingRectWithSize:options:")) {
        if ((options & USES_LINE_FRAGMENT_ORIGIN) != 0) {
            frame.Set s = frame.set_lines(astr, 0, 0, sz.width > 0.0 ? sz.width : -1.0, sz.height > 0.0 ? sz.height : -1.0);
            r.size = geometry.Size{s.width, s.height};
            object.release(s.lines);
            base.mem_free(s.origins);
    base.mem_free(s.tops);
        } else {
            u64 l = line.quasar_CTLineCreateWithAttributedString(astr);
            f64[3] b = {0.0, 0.0, 0.0};
            line.bounds(l, &mut b);
            object.release(l);
            r.origin.y = 0.0 - b[1];
            r.size = geometry.Size{b[2], b[0] + b[1]};
        }
    }
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}

public extern "C" void quasar_NSString_drawAtPoint(u64 s, u64 cmd, geometry.Point p, u64 attrs) {
    u64 a = attributed(s, attrs);
    draw(a, p.x, p.y, -1.0, -1.0, "-[NSString drawAtPoint:withAttributes:]");
    object.release(a);
}
public extern "C" void quasar_NSString_drawInRect(u64 s, u64 cmd, geometry.Rect r, u64 attrs) {
    u64 a = attributed(s, attrs);
    draw(a, r.origin.x, r.origin.y, r.size.width, r.size.height, "-[NSString drawInRect:withAttributes:]");
    object.release(a);
}
public extern "C" geometry.Size quasar_NSString_sizeWithAttributes(u64 s, u64 cmd, u64 attrs) {
    u64 a = attributed(s, attrs);
    geometry.Size z = measure(a);
    object.release(a);
    return z;
}
public extern "C" void quasar_NSString_boundingRect(u64 out, u64 s, u64 cmd, geometry.Size sz, u64 options, u64 attrs) {
    u64 a = attributed(s, attrs);
    bounding(out, a, sz, options);
    object.release(a);
}
public extern "C" void quasar_NSString_boundingRectContext(u64 out, u64 s, u64 cmd, geometry.Size sz, u64 options, u64 attrs, u64 ctx) {
    quasar_NSString_boundingRect(out, s, cmd, sz, options, attrs);
}
public extern "C" void quasar_NSAttributedString_drawAtPoint(u64 a, u64 cmd, geometry.Point p) {
    draw(a, p.x, p.y, -1.0, -1.0, "-[NSAttributedString drawAtPoint:]");
}
public extern "C" void quasar_NSAttributedString_drawInRect(u64 a, u64 cmd, geometry.Rect r) {
    draw(a, r.origin.x, r.origin.y, r.size.width, r.size.height, "-[NSAttributedString drawInRect:]");
}
public extern "C" geometry.Size quasar_NSAttributedString_size(u64 a, u64 cmd) { return measure(a); }
public extern "C" void quasar_NSAttributedString_boundingRect(u64 out, u64 a, u64 cmd, geometry.Size sz, u64 options) { bounding(out, a, sz, options); }
public extern "C" void quasar_NSAttributedString_boundingRectContext(u64 out, u64 a, u64 cmd, geometry.Size sz, u64 options, u64 ctx) {
    bounding(out, a, sz, options);
}

// ---- installing --------------------------------------------------------------------------

void floats(u64 c) {
    for (u32 i = 0; i < NFLOATS; i++) {
        fbase.im(c, float_getter(i), "d16@0:8", base.fn_addr(quasar_NSParagraphStyle_floatGetter));
        fbase.im(c, float_setter(i), "v24@0:8d16", base.fn_addr(quasar_NSParagraphStyle_floatSetter));
    }
}

// Defines the classes (the caller holds classes.LOCK).
public void install() {
    init_strings();
    u64 root = nsobject.class_object();
    u64 f = fbase.define("NSFont", root, base.class_word(font.TYPE_FONT), 8);
    fbase.bridged(f);
    u64 d = fbase.define("NSFontDescriptor", root, base.class_word(font.TYPE_DESCRIPTOR), 8);
    fbase.bridged(d);
    u64 ps = fbase.define("NSParagraphStyle", root, 0, 8);
    u64 mps = fbase.define("NSMutableParagraphStyle", ps, base.class_word(paragraph.TYPE), 8);
    fbase.bridged(mps);
    u64 gc = fbase.define("NSGraphicsContext", root, 0, 56);
    unsafe {
        CLS[0] = f;
        CLS[1] = d;
        CLS[2] = ps;
        CLS[3] = mps;
        CLS[4] = gc;
    }
    fbase.cm(f, "systemFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_systemFontOfSize));
    fbase.cm(f, "boldSystemFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_boldSystemFontOfSize));
    fbase.cm(f, "systemFontOfSize:weight:", "@32@0:8d16d24", base.fn_addr(quasar_NSFont_systemFontOfSizeWeight));
    fbase.cm(f, "monospacedSystemFontOfSize:weight:", "@32@0:8d16d24", base.fn_addr(quasar_NSFont_monospacedSystemFontOfSizeWeight));
    fbase.cm(f, "monospacedDigitSystemFontOfSize:weight:", "@32@0:8d16d24", base.fn_addr(quasar_NSFont_systemFontOfSizeWeight));
    fbase.cm(f, "userFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_userFontOfSize));
    fbase.cm(f, "userFixedPitchFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_userFixedPitchFontOfSize));
    fbase.cm(f, "labelFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_labelFontOfSize));
    fbase.cm(f, "messageFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_messageFontOfSize));
    fbase.cm(f, "menuFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_menuFontOfSize));
    fbase.cm(f, "toolTipsFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_toolTipsFontOfSize));
    fbase.cm(f, "titleBarFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_titleBarFontOfSize));
    fbase.cm(f, "controlContentFontOfSize:", "@24@0:8d16", base.fn_addr(quasar_NSFont_controlContentFontOfSize));
    fbase.cm(f, "systemFontSize", "d16@0:8", base.fn_addr(quasar_NSFont_systemFontSize));
    fbase.cm(f, "smallSystemFontSize", "d16@0:8", base.fn_addr(quasar_NSFont_smallSystemFontSize));
    fbase.cm(f, "labelFontSize", "d16@0:8", base.fn_addr(quasar_NSFont_labelFontSize));
    fbase.cm(f, "fontWithName:size:", "@32@0:8@16d24", base.fn_addr(quasar_NSFont_fontWithNameSize));
    fbase.cm(f, "fontWithDescriptor:size:", "@32@0:8@16d24", base.fn_addr(quasar_NSFont_fontWithDescriptorSize));
    fbase.im(f, "pointSize", "d16@0:8", base.fn_addr(quasar_NSFont_pointSize));
    fbase.im(f, "fontName", "@16@0:8", base.fn_addr(quasar_NSFont_fontName));
    fbase.im(f, "familyName", "@16@0:8", base.fn_addr(quasar_NSFont_familyName));
    fbase.im(f, "displayName", "@16@0:8", base.fn_addr(quasar_NSFont_displayName));
    fbase.im(f, "ascender", "d16@0:8", base.fn_addr(quasar_NSFont_ascender));
    fbase.im(f, "descender", "d16@0:8", base.fn_addr(quasar_NSFont_descender));
    fbase.im(f, "leading", "d16@0:8", base.fn_addr(quasar_NSFont_leading));
    fbase.im(f, "capHeight", "d16@0:8", base.fn_addr(quasar_NSFont_capHeight));
    fbase.im(f, "xHeight", "d16@0:8", base.fn_addr(quasar_NSFont_xHeight));
    fbase.im(f, "underlinePosition", "d16@0:8", base.fn_addr(quasar_NSFont_underlinePosition));
    fbase.im(f, "underlineThickness", "d16@0:8", base.fn_addr(quasar_NSFont_underlineThickness));
    fbase.im(f, "italicAngle", "d16@0:8", base.fn_addr(quasar_NSFont_italicAngle));
    fbase.im(f, "isFixedPitch", "c16@0:8", base.fn_addr(quasar_NSFont_isFixedPitch));
    fbase.im(f, "fontDescriptor", "@16@0:8", base.fn_addr(quasar_NSFont_fontDescriptor));
    fbase.im(f, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSText_copy));

    fbase.cm(d, "fontDescriptorWithName:size:", "@32@0:8@16d24", base.fn_addr(quasar_NSFontDescriptor_withNameSize));
    fbase.cm(d, "fontDescriptorWithFontAttributes:", "@24@0:8@16", base.fn_addr(quasar_NSFontDescriptor_withAttributes));
    fbase.im(d, "fontAttributes", "@16@0:8", base.fn_addr(quasar_NSFontDescriptor_fontAttributes));
    fbase.im(d, "objectForKey:", "@24@0:8@16", base.fn_addr(quasar_NSFontDescriptor_objectForKey));
    fbase.im(d, "postscriptName", "@16@0:8", base.fn_addr(quasar_NSFontDescriptor_postscriptName));
    fbase.im(d, "pointSize", "d16@0:8", base.fn_addr(quasar_NSFontDescriptor_pointSize));
    fbase.im(d, "symbolicTraits", "I16@0:8", base.fn_addr(quasar_NSFontDescriptor_symbolicTraits));
    fbase.im(d, "fontDescriptorWithSymbolicTraits:", "@20@0:8I16", base.fn_addr(quasar_NSFontDescriptor_withSymbolicTraits));
    fbase.im(d, "fontDescriptorWithFamily:", "@24@0:8@16", base.fn_addr(quasar_NSFontDescriptor_withFamily));
    fbase.im(d, "fontDescriptorByAddingAttributes:", "@24@0:8@16", base.fn_addr(quasar_NSFontDescriptor_addingAttributes));
    fbase.im(d, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSText_copy));

    fbase.cm(ps, "defaultParagraphStyle", "@16@0:8", base.fn_addr(quasar_NSParagraphStyle_defaultParagraphStyle));
    fbase.cm(ps, "alloc", "@16@0:8", base.fn_addr(quasar_NSParagraphStyle_alloc));
    fbase.cm(ps, "allocWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSParagraphStyle_allocWithZone));
    fbase.im(mps, "init", "@16@0:8", base.fn_addr(quasar_NSParagraphStyle_init));
    fbase.im(mps, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSParagraphStyle_copy));
    fbase.im(mps, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSParagraphStyle_mutableCopy));
    fbase.im(mps, "alignment", "q16@0:8", base.fn_addr(quasar_NSParagraphStyle_alignment));
    fbase.im(mps, "lineBreakMode", "Q16@0:8", base.fn_addr(quasar_NSParagraphStyle_lineBreakMode));
    fbase.im(mps, "baseWritingDirection", "q16@0:8", base.fn_addr(quasar_NSParagraphStyle_baseWritingDirection));
    fbase.im(mps, "tabStops", "@16@0:8", base.fn_addr(quasar_NSParagraphStyle_tabStops));
    fbase.im(mps, "setAlignment:", "v24@0:8q16", base.fn_addr(quasar_NSParagraphStyle_setAlignment));
    fbase.im(mps, "setLineBreakMode:", "v24@0:8Q16", base.fn_addr(quasar_NSParagraphStyle_setLineBreakMode));
    fbase.im(mps, "setBaseWritingDirection:", "v24@0:8q16", base.fn_addr(quasar_NSParagraphStyle_setBaseWritingDirection));
    floats(mps);

    fbase.cm(gc, "graphicsContextWithCGContext:flipped:", "@28@0:8^{CGContext=}16c24", base.fn_addr(quasar_NSGraphicsContext_withCGContext));
    fbase.cm(gc, "currentContext", "@16@0:8", base.fn_addr(quasar_NSGraphicsContext_currentContext));
    fbase.cm(gc, "setCurrentContext:", "v24@0:8@16", base.fn_addr(quasar_NSGraphicsContext_setCurrentContext));
    fbase.cm(gc, "saveGraphicsState", "v16@0:8", base.fn_addr(quasar_NSGraphicsContext_saveGraphicsState));
    fbase.cm(gc, "restoreGraphicsState", "v16@0:8", base.fn_addr(quasar_NSGraphicsContext_restoreGraphicsState));
    fbase.im(gc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSGraphicsContext_dealloc));
    fbase.im(gc, "CGContext", "^{CGContext=}16@0:8", base.fn_addr(quasar_NSGraphicsContext_CGContext));
    fbase.im(gc, "graphicsPort", "^v16@0:8", base.fn_addr(quasar_NSGraphicsContext_CGContext));
    fbase.im(gc, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSGraphicsContext_isFlipped));
    fbase.im(gc, "compositingOperation", "Q16@0:8", base.fn_addr(quasar_NSGraphicsContext_compositingOperation));
    fbase.im(gc, "setCompositingOperation:", "v24@0:8Q16", base.fn_addr(quasar_NSGraphicsContext_setCompositingOperation));
    fbase.im(gc, "shouldAntialias", "c16@0:8", base.fn_addr(quasar_NSGraphicsContext_shouldAntialias));
    fbase.im(gc, "setShouldAntialias:", "v20@0:8c16", base.fn_addr(quasar_NSGraphicsContext_setShouldAntialias));
    fbase.im(gc, "imageInterpolation", "Q16@0:8", base.fn_addr(quasar_NSGraphicsContext_imageInterpolation));
    fbase.im(gc, "setImageInterpolation:", "v24@0:8Q16", base.fn_addr(quasar_NSGraphicsContext_setImageInterpolation));
    fbase.im(gc, "flushGraphics", "v16@0:8", base.fn_addr(quasar_NSGraphicsContext_flushGraphics));
    fbase.im(gc, "isDrawingToScreen", "c16@0:8", base.fn_addr(quasar_NSGraphicsContext_isDrawingToScreen));
    fbase.cm(gc, "currentContextDrawingToScreen", "c16@0:8", base.fn_addr(quasar_NSGraphicsContext_currentDrawingToScreen));
    fbase.im(gc, "saveGraphicsState", "v16@0:8", base.fn_addr(quasar_NSGraphicsContext_saveInstance));
    fbase.im(gc, "restoreGraphicsState", "v16@0:8", base.fn_addr(quasar_NSGraphicsContext_restoreInstance));

    u64 ns = fbase.cls(fbase.NSSTRING);
    fbase.im(ns, "drawAtPoint:withAttributes:", "v40@0:8{CGPoint=dd}16@32", base.fn_addr(quasar_NSString_drawAtPoint));
    fbase.im(ns, "drawInRect:withAttributes:", "v56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSString_drawInRect));
    fbase.im(ns, "sizeWithAttributes:", "{CGSize=dd}24@0:8@16", base.fn_addr(quasar_NSString_sizeWithAttributes));
    fbase.im(ns, "boundingRectWithSize:options:attributes:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGSize=dd}16Q32@40",
             base.fn_addr(quasar_NSString_boundingRect));
    fbase.im(ns, "boundingRectWithSize:options:attributes:context:", "{CGRect={CGPoint=dd}{CGSize=dd}}56@0:8{CGSize=dd}16Q32@40@48",
             base.fn_addr(quasar_NSString_boundingRectContext));
    u64 ats = fbase.cls(fbase.NSATTRIBUTEDSTRING);
    fbase.im(ats, "drawAtPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSAttributedString_drawAtPoint));
    fbase.im(ats, "drawInRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSAttributedString_drawInRect));
    fbase.im(ats, "size", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSAttributedString_size));
    fbase.im(ats, "boundingRectWithSize:options:", "{CGRect={CGPoint=dd}{CGSize=dd}}40@0:8{CGSize=dd}16Q32",
             base.fn_addr(quasar_NSAttributedString_boundingRect));
    fbase.im(ats, "boundingRectWithSize:options:context:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGSize=dd}16Q32@40",
             base.fn_addr(quasar_NSAttributedString_boundingRectContext));
}

// The types these classes take over from the generic __NSCFType.
public bool owns_type(u64 t) { return t == font.TYPE_FONT || t == font.TYPE_DESCRIPTOR || t == paragraph.TYPE; }

// ---- exports ----------------------------------------------------------------------------

// The attribute keys AppKit adds to CoreText's, as immortal strings.
static u64[3] EXTRA = {};
void init_strings() {
    unsafe {
        if (EXTRA[0] != 0) return;
        EXTRA[0] = string.from_str("NSBackgroundColor");
        EXTRA[1] = string.from_str("NSBaselineOffset");
        EXTRA[2] = string.from_str("NSLigature");
        for (usize i = 0; i < 3; i++) base.store32(EXTRA[i] + 12, 0xffffffff);
    }
}

constexpr u32 NCLASSES = 5;
// Classes, metaclasses, then data: the attribute keys, the font
// descriptor keys, the font weights.
public constexpr u32 COUNT = 2 * NCLASSES + 9 + 7 + 9;
static u64[25] CELLS = {};

str<'static> class_name(u32 i) {
    switch (i) {
        case 0: return "NSFont";
        case 1: return "NSFontDescriptor";
        case 2: return "NSParagraphStyle";
        case 3: return "NSMutableParagraphStyle";
        default: return "NSGraphicsContext";
    }
}

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSFont";
        case 1: return "_OBJC_CLASS_$_NSFontDescriptor";
        case 2: return "_OBJC_CLASS_$_NSParagraphStyle";
        case 3: return "_OBJC_CLASS_$_NSMutableParagraphStyle";
        case 4: return "_OBJC_CLASS_$_NSGraphicsContext";
        case 5: return "_OBJC_METACLASS_$_NSFont";
        case 6: return "_OBJC_METACLASS_$_NSFontDescriptor";
        case 7: return "_OBJC_METACLASS_$_NSParagraphStyle";
        case 8: return "_OBJC_METACLASS_$_NSMutableParagraphStyle";
        case 9: return "_OBJC_METACLASS_$_NSGraphicsContext";
        case 10: return "_NSFontAttributeName";
        case 11: return "_NSForegroundColorAttributeName";
        case 12: return "_NSParagraphStyleAttributeName";
        case 13: return "_NSKernAttributeName";
        case 14: return "_NSUnderlineStyleAttributeName";
        case 15: return "_NSStrikethroughStyleAttributeName";
        case 16: return "_NSBackgroundColorAttributeName";
        case 17: return "_NSBaselineOffsetAttributeName";
        case 18: return "_NSLigatureAttributeName";
        case 19: return "_NSFontNameAttribute";
        case 20: return "_NSFontFamilyAttribute";
        case 21: return "_NSFontSizeAttribute";
        case 22: return "_NSFontTraitsAttribute";
        case 23: return "_NSFontSymbolicTrait";
        case 24: return "_NSFontWeightTrait";
        case 25: return "_NSFontFaceAttribute";
        case 26: return "_NSFontWeightUltraLight";
        case 27: return "_NSFontWeightThin";
        case 28: return "_NSFontWeightLight";
        case 29: return "_NSFontWeightRegular";
        case 30: return "_NSFontWeightMedium";
        case 31: return "_NSFontWeightSemibold";
        case 32: return "_NSFontWeightBold";
        case 33: return "_NSFontWeightHeavy";
        case 34: return "_NSFontWeightBlack";
        default: return "";
    }
}

u64 data(u32 k) {
    u64 v = 0;
    switch (k) {
        case 0: v = line.key(line.K_FONT); break;
        case 1: v = line.key(line.K_NSCOLOR); break;
        case 2: v = line.key(line.K_PARAGRAPH); break;
        case 3: v = line.key(line.K_KERN); break;
        case 4: v = line.key(line.K_UNDERLINE); break;
        case 5: v = line.key(line.K_STRIKE); break;
        case 6: v = 0; unsafe { v = EXTRA[0]; } break;
        case 7: v = 0; unsafe { v = EXTRA[1]; } break;
        case 8: v = 0; unsafe { v = EXTRA[2]; } break;
        case 9: v = font.key(font.K_NAME); break;
        case 10: v = font.key(font.K_FAMILY); break;
        case 11: v = font.key(font.K_SIZE); break;
        case 12: v = font.key(font.K_TRAITS); break;
        case 13: v = font.key(font.K_SYMBOLIC); break;
        case 14: v = font.key(font.K_WEIGHT); break;
        case 15: v = font.key(font.K_STYLE_NAME); break;
        case 16: v = bitcast::<u64>(-0.8); break;
        case 17: v = bitcast::<u64>(-0.6); break;
        case 18: v = bitcast::<u64>(-0.4); break;
        case 19: v = bitcast::<u64>(0.0); break;
        case 20: v = bitcast::<u64>(0.23); break;
        case 21: v = bitcast::<u64>(0.3); break;
        case 22: v = bitcast::<u64>(0.4); break;
        case 23: v = bitcast::<u64>(0.56); break;
        default: v = bitcast::<u64>(0.62); break;
    }
    unsafe {
        CELLS[usize(k)] = v;
        return u64(addr(&CELLS[usize(k)]));
    }
}

public u64 address(u32 i) {
    if (i < NCLASSES) return cls(i);
    if (i < 2 * NCLASSES) {
        u64 c = cls(i - NCLASSES);
        return c == 0 ? 0 : classes.isa(c);
    }
    return data(i - 2 * NCLASSES);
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
