// emulator.graphics.paragraph: CTParagraphStyle (docs/FRAMEWORKS.md §6b),
// which AppKit's NSParagraphStyle and NSMutableParagraphStyle are
// (cocoa/textkit.nc).
//
// Frames (graphics/frame.nc) apply the alignment, line break mode, line
// height multiple, minimum and maximum line height, line spacing, the
// spacing before and after paragraphs and the three indents. Tab stops,
// writing direction and line bounds options are kept but not used: tabs
// advance as Pango's default (eight spaces), and the direction comes from
// the text.
@mode(controlled) module emulator.graphics.paragraph;
import emulator.core.log;
import emulator.libraries.cf.base;

public constexpr u64 TYPE = 54;

// Specifiers (CTParagraphStyleSpecifier).
public constexpr u32 ALIGNMENT = 0;
public constexpr u32 FIRST_LINE_HEAD_INDENT = 1;
public constexpr u32 HEAD_INDENT = 2;
public constexpr u32 TAIL_INDENT = 3;
public constexpr u32 TAB_STOPS = 4;
public constexpr u32 DEFAULT_TAB_INTERVAL = 5;
public constexpr u32 LINE_BREAK_MODE = 6;
public constexpr u32 LINE_HEIGHT_MULTIPLE = 7;
public constexpr u32 MAXIMUM_LINE_HEIGHT = 8;
public constexpr u32 MINIMUM_LINE_HEIGHT = 9;
public constexpr u32 LINE_SPACING = 10;          // deprecated: the line spacing
public constexpr u32 PARAGRAPH_SPACING = 11;
public constexpr u32 PARAGRAPH_SPACING_BEFORE = 12;
public constexpr u32 BASE_WRITING_DIRECTION = 13;
public constexpr u32 MAXIMUM_LINE_SPACING = 14;
public constexpr u32 MINIMUM_LINE_SPACING = 15;
public constexpr u32 LINE_SPACING_ADJUSTMENT = 16;
public constexpr u32 LINE_BOUNDS_OPTIONS = 17;
constexpr u32 NSPEC = 18;

// Alignments (CTTextAlignment) and break modes (CTLineBreakMode).
public constexpr u64 ALIGN_LEFT = 0;
public constexpr u64 ALIGN_RIGHT = 1;
public constexpr u64 ALIGN_CENTER = 2;
public constexpr u64 ALIGN_JUSTIFIED = 3;
public constexpr u64 ALIGN_NATURAL = 4;
public constexpr u64 BREAK_WORD = 0;
public constexpr u64 BREAK_CHAR = 1;
public constexpr u64 BREAK_CLIP = 2;

// The value of specifier k is 8 bytes at 16 + 8k (the size given by
// value_size); +16 + 8 * NSPEC: 1 when mutable (NSMutableParagraphStyle);
// +24 + 8 * NSPEC: the tab stops (a CFArray, retained, or 0).
constexpr u64 MUTABLE = 16 + 8 * 18;
constexpr u64 TABS = 24 + 8 * 18;
constexpr usize SIZE = 32 + 8 * 18;

public bool is_style(u64 p) { return base.type_of(p) == TYPE; }

// The size in bytes of specifier k's value: CGFloat (8), CTTextAlignment
// (1), CTLineBreakMode (1), CTWritingDirection (1), CTLineBoundsOptions
// (8), CFArrayRef (8).
public u64 value_size(u32 k) {
    if (k == ALIGNMENT || k == LINE_BREAK_MODE || k == BASE_WRITING_DIRECTION) return 1;
    return 8;
}

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }

public u64 make(bool mutable) {
    u64 p = base.create(TYPE, SIZE, 0);
    base.store64(p + 16 + 8 * u64(ALIGNMENT), ALIGN_NATURAL);
    base.store64(p + 16 + 8 * u64(BASE_WRITING_DIRECTION), 0xff);   // natural (-1)
    base.store64(p + MUTABLE, mutable ? 1 : 0);
    return p;
}

public bool is_mutable(u64 p) { return base.load64(p + MUTABLE) != 0; }

// The raw value of specifier k (an integer for the 1-byte ones, the bits
// of a CGFloat otherwise).
public u64 raw(u64 p, u32 k) {
    if (k == TAB_STOPS) return base.load64(p + TABS);
    return base.load64(p + 16 + 8 * u64(k));
}
public f64 value(u64 p, u32 k) { return p == 0 ? 0.0 : getf(p, 16 + 8 * u64(k)); }
public u64 alignment(u64 p) { return p == 0 ? ALIGN_NATURAL : base.load64(p + 16 + 8 * u64(ALIGNMENT)); }
public u64 break_mode(u64 p) { return p == 0 ? BREAK_WORD : base.load64(p + 16 + 8 * u64(LINE_BREAK_MODE)); }

public void set_raw(u64 p, u32 k, u64 v) {
    if (k == TAB_STOPS) {
        if (v != 0) base.retain(v);
        if (base.load64(p + TABS) != 0) base.release(base.load64(p + TABS));
        base.store64(p + TABS, v);
        return;
    }
    if (k < NSPEC) base.store64(p + 16 + 8 * u64(k), v);
}
public void set_value(u64 p, u32 k, f64 v) { set_raw(p, k, bitcast::<u64>(v)); }

public u64 copy(u64 p, bool mutable) {
    u64 q = make(mutable);
    if (p == 0) return q;
    for (u32 k = 0; k < NSPEC; k++) set_raw(q, k, raw(p, k));
    return q;
}

// The settings: {CTParagraphStyleSpecifier spec; size_t valueSize; const
// void *value} each, 24 bytes.
public extern "C" u64 quasar_CTParagraphStyleCreate(u64 settings, u64 count) {
    u64 p = make(false);
    for (u64 i = 0; i < count && settings != 0; i++) {
        u64 e = settings + i * 24;
        u32 k = base.load32(e);
        u64 size = base.load64(e + 8);
        u64 v = base.load64(e + 16);
        if (k >= NSPEC || v == 0) {
            log.warn("CTParagraphStyleCreate: specifier {} ignored (unknown or without a value)", k);
            continue;
        }
        if (size != value_size(k)) {
            log.warn("CTParagraphStyleCreate: specifier {} has a value of {} bytes, not {}; ignored", k, size, value_size(k));
            continue;
        }
        set_raw(p, k, size == 1 ? u64(base.load8(v)) : base.load64(v));
    }
    return p;
}

public extern "C" u64 quasar_CTParagraphStyleCreateCopy(u64 p) { return copy(is_style(p) ? p : 0, false); }
public extern "C" u64 quasar_CTParagraphStyleGetTypeID() { return TYPE; }

public extern "C" u8 quasar_CTParagraphStyleGetValueForSpecifier(u64 p, u32 k, u64 size, u64 out) {
    if (!is_style(p) || k >= NSPEC || out == 0 || size != value_size(k)) return 0;
    u64 v = raw(p, k);
    if (size == 1) {
        base.store8(out, u8(v & 0xff));
    } else {
        base.store64(out, v);
    }
    return 1;
}

public extern "C" void quasar_ct_paragraph_finalize(u64 p) {
    if (base.load64(p + TABS) != 0) base.release(base.load64(p + TABS));
}

public void init() {
    base.register(TYPE, "CTParagraphStyle", base.fn_addr(quasar_ct_paragraph_finalize), 0, 0, 0);
}

public constexpr u32 COUNT = 4;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CTParagraphStyleCreate";
        case 1: return "_CTParagraphStyleCreateCopy";
        case 2: return "_CTParagraphStyleGetTypeID";
        case 3: return "_CTParagraphStyleGetValueForSpecifier";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CTParagraphStyleCreate);
        case 1: return base.fn_addr(quasar_CTParagraphStyleCreateCopy);
        case 2: return base.fn_addr(quasar_CTParagraphStyleGetTypeID);
        case 3: return base.fn_addr(quasar_CTParagraphStyleGetValueForSpecifier);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
