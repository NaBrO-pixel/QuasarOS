// emulator.graphics.line: CoreText's lines and glyph runs over Pango
// layouts (docs/FRAMEWORKS.md §6b, docs/APPKIT.md A3).
//
// A store (an internal CF object) holds an attributed string's text as
// UTF-8, the UTF-16 index of every byte, and a Pango layout with the
// string's attributes:
//   kCTFontAttributeName       the font (CTFont); Helvetica 12 (the host's
//                              sans-serif) when missing, as in CoreText
//   kCTForegroundColorAttributeName   a CGColor; black when missing
//   kCTForegroundColorFromContextAttributeName   true: the context's fill
//                              colour
//   kCTKernAttributeName       extra space between characters (points;
//                              Pango's letter spacing: none after the last)
//   kCTUnderlineStyleAttributeName   single (1), thick (2: drawn single)
//                              or double (9)
//   NSStrikethrough            (AppKit's key) a line through
// Other attributes are kept in the runs' dictionaries but not drawn.
// Bidirectional text is ordered by Pango (fribidi) and shaped by
// HarfBuzz, so right-to-left scripts and combining marks come out in
// the right order. Newlines in a CTLine take no space and draw nothing.
//
// A line (CTLine) is one line of a store's layout; a run (CTRun) a
// stretch of glyphs with one font and one attribute dictionary, its data
// copied when the line's runs are first asked for. A right-to-left run
// keeps its glyphs in logical order: string indices increase, positions
// decrease. Positions are from the line's origin (the left end of the
// baseline), y up.
//
// Lines are drawn at the context's text position along its text matrix
// (CGContextSetTextPosition, CGContextSetTextMatrix), with the context's
// CTM, clip, global alpha, blend mode and shadow; the text position is
// not moved.
@mode(controlled) module emulator.graphics.line;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.cairo;
import emulator.graphics.color;
import emulator.graphics.font;
import emulator.graphics.geometry;
import emulator.graphics.pango;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.unicode;
import emulator.objc.cfattr;

public constexpr u64 TYPE_LINE = 50;
public constexpr u64 TYPE_RUN = 51;
public constexpr u64 TYPE_STORE = 55;

// ---- keys --------------------------------------------------------------------------------

constexpr u32 NSTRINGS = 8;
static u64[8] STRINGS = {};
str<'static> string_text(u32 i) {
    switch (i) {
        case 0: return "NSFont";
        case 1: return "CTForegroundColor";
        case 2: return "CTForegroundColorFromContext";
        case 3: return "NSKern";
        case 4: return "NSUnderline";
        case 5: return "NSParagraphStyle";
        case 6: return "NSStrikethrough";
        case 7: return "NSColor";
        default: return "";
    }
}
public u64 key(u32 i) { unsafe { return STRINGS[usize(i)]; } }
public constexpr u32 K_FONT = 0;
public constexpr u32 K_COLOR = 1;
public constexpr u32 K_FROM_CONTEXT = 2;
public constexpr u32 K_KERN = 3;
public constexpr u32 K_UNDERLINE = 4;
public constexpr u32 K_PARAGRAPH = 5;
public constexpr u32 K_STRIKE = 6;
public constexpr u32 K_NSCOLOR = 7;

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
f64 pu(i64 v) { return f64(v) / f64(pango.SCALE); }

// A hook for colours that are not CGColors (AppKit's NSColor, A4): fills
// rgba and returns true when it knows the object.
static u64 OTHER_COLOR = 0;
public void set_color_hook(u64 f) { unsafe { OTHER_COLOR = f; } }

public bool rgba_of(u64 v, f64[4]& out) {
    if (color.is_color(v)) {
        color.color_rgba(v, out);
        return true;
    }
    u64 f = 0;
    unsafe { f = OTHER_COLOR; }
    if (f != 0 && v != 0) {
        unsafe { return (base.call2(f, v, u64(addr(&mut (*out)[0]))) & 0xff) != 0; }
    }
    return false;
}

// ---- stores ----------------------------------------------------------------------------------
//
// +16 the Pango layout, +24 UTF-8 bytes (owned), +32 their count, +40 the
// UTF-16 index of each byte's character start as u32 (bytes + 1 of them),
// +48 the UTF-16 length, +56 the attributed string (retained), +64 the
// largest font leading, +72 the default font (owned), +80 1 when some run
// takes the context's colour, +88 the byte offset of each UTF-16 unit
// (u32, units + 1), +96 the UTF-16 index in the original string of the
// store's first (a frame's paragraph is a substring).
constexpr usize STORE_SIZE = 104;

public u64 layout(u64 s) { return base.load64(s + 16); }
u64 text(u64 s) { return base.load64(s + 24); }
u64 nbytes(u64 s) { return base.load64(s + 32); }
public i64 units(u64 s) { return bitcast::<i64>(base.load64(s + 48)); }
public u64 attributed(u64 s) { return base.load64(s + 56); }
public f64 max_leading(u64 s) { return getf(s, 64); }
public i64 offset(u64 s) { return bitcast::<i64>(base.load64(s + 96)); }
public void set_offset(u64 s, i64 o) { base.store64(s + 96, bitcast::<u64>(o)); }
bool from_context(u64 s) { return base.load64(s + 80) != 0; }

// The UTF-16 index of byte b (b <= nbytes).
public i64 unit_of(u64 s, u64 b) {
    u64 n = nbytes(s);
    u64 k = b > n ? n : b;
    return i64(base.load32(base.load64(s + 40) + k * 4));
}
// The byte offset of UTF-16 index i (0 <= i <= units).
public u64 byte_of(u64 s, i64 i) {
    i64 n = units(s);
    i64 k = i < 0 ? 0 : (i > n ? n : i);
    return u64(base.load32(base.load64(s + 88) + u64(k) * 4));
}

// The scalar starting at UTF-16 index i (a lone surrogate as itself).
u32 scalar_at(u64 str_, i64 i) {
    u32 c = u32(string.at(str_, i));
    if (c >= 0xd800 && c < 0xdc00 && i + 1 < string.length(str_)) {
        u32 d = u32(string.at(str_, i + 1));
        if (d >= 0xdc00 && d < 0xe000) return 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
    }
    return c;
}

void put_scalar(buf.Buf& b, u32 c, u64 tomap, u64 unit) {
    u64 start = u64(b->len);
    buf.scalar(b, c);
    for (u64 k = start; k < u64(b->len); k++) base.store32(tomap + k * 4, u32(unit));
}

// Applies the attributes in dict to bytes [from, to).
void apply(u64 s, u64 list, u64 dict, u64 from, u64 to) {
    u64 f = dict != 0 ? dictionary.quasar_CFDictionaryGetValue(dict, key(K_FONT)) : 0;
    if (!font.is_font(f)) f = base.load64(s + 72);
    pango.insert(list, pango.attr_font(font.pdesc(f)), from, to);
    if (font.leading(f) > max_leading(s)) setf(s, 64, font.leading(f));
    if (dict == 0) return;
    f64[4] rgba = {0.0, 0.0, 0.0, 1.0};
    u64 col = dictionary.quasar_CFDictionaryGetValue(dict, key(K_COLOR));
    if (col == 0) col = dictionary.quasar_CFDictionaryGetValue(dict, key(K_NSCOLOR));
    u64 fc = dictionary.quasar_CFDictionaryGetValue(dict, key(K_FROM_CONTEXT));
    bool ctx_color = fc != 0 && (fc == number.true_obj() || (base.type_of(fc) == base.TYPE_NUMBER && number.as_double(fc) != 0.0));
    if (ctx_color) {
        base.store64(s + 80, 1);
    } else if (col != 0 && rgba_of(col, &mut rgba)) {
        pango.insert(list, pango.attr_color(rgba[0], rgba[1], rgba[2]), from, to);
        pango.insert(list, pango.attr_alpha(rgba[3]), from, to);
    }
    u64 kern = dictionary.quasar_CFDictionaryGetValue(dict, key(K_KERN));
    if (kern != 0 && base.type_of(kern) == base.TYPE_NUMBER) pango.insert(list, pango.attr_letter_spacing(number.as_double(kern)), from, to);
    u64 ul = dictionary.quasar_CFDictionaryGetValue(dict, key(K_UNDERLINE));
    if (ul != 0 && base.type_of(ul) == base.TYPE_NUMBER) {
        i64 v = number.int_value(ul) & 0xff;
        if (v != 0) pango.insert(list, pango.attr_underline(v == 9 ? 2 : 1), from, to);
    }
    u64 st = dictionary.quasar_CFDictionaryGetValue(dict, key(K_STRIKE));
    if (st != 0 && base.type_of(st) == base.TYPE_NUMBER && number.int_value(st) != 0) pango.insert(list, pango.attr_strikethrough(true), from, to);
}

// Colour-less runs drawn black when some run takes the context's colour.
void blacken(u64 s, u64 list) {
    i64 n = units(s);
    u64 astr = attributed(s);
    i64 loc = 0;
    while (loc < n) {
        string.Range r = string.Range{.loc = 0, .len = 0};
        u64 dict = 0;
        unsafe { dict = cfattr.quasar_CFAttributedStringGetAttributes(astr, loc, u64(addr(&mut r))); }
        u64 col = dict != 0 ? dictionary.quasar_CFDictionaryGetValue(dict, key(K_COLOR)) : 0;
        if (col == 0 && dict != 0) col = dictionary.quasar_CFDictionaryGetValue(dict, key(K_NSCOLOR));
        u64 fc = dict != 0 ? dictionary.quasar_CFDictionaryGetValue(dict, key(K_FROM_CONTEXT)) : 0;
        bool ctx_color = fc != 0 && (fc == number.true_obj() || (base.type_of(fc) == base.TYPE_NUMBER && number.as_double(fc) != 0.0));
        if (col == 0 && !ctx_color) pango.insert(list, pango.attr_color(0.0, 0.0, 0.0), byte_of(s, r.loc), byte_of(s, r.loc + r.len));
        loc = r.loc + r.len > loc ? r.loc + r.len : loc + 1;
    }
}

// A store for attributed string as: width in points (< 0: none), one
// paragraph (newlines take no space) or several.
public u64 make_store(u64 astr, f64 width, bool one_paragraph, u64 align, bool justify) {
    return make_store_with(astr, width, one_paragraph, align, justify, false, 0.0);
}

// With char wrapping (otherwise words, breaking a word only when it does
// not fit) and a first-line indent (negative: the other lines'; Pango's
// convention).
public u64 make_store_with(u64 astr, f64 width, bool one_paragraph, u64 align, bool justify, bool char_wrap, f64 indent) {
    u64 str_ = cfattr.quasar_CFAttributedStringGetString(astr);
    i64 n = string.length(str_);
    u64 s = base.create(TYPE_STORE, STORE_SIZE, 0);
    u64 copy = cfattr.quasar_CFAttributedStringCreateCopy(0, astr);
    base.store64(s + 56, copy);
    base.store64(s + 48, bitcast::<u64>(n));
    // UTF-8 with a map each way. A character takes at most 3 bytes per
    // UTF-16 unit.
    u64 tomap = base.mem_alloc(usize(u64(n) * 12 + 8));
    u64 frommap = base.mem_alloc(usize(u64(n) * 4 + 8));
    buf.Buf b = buf.make();
    i64 i = 0;
    while (i < n) {
        base.store32(frommap + u64(i) * 4, u32(b.len));
        u32 c = u32(string.at(str_, i));
        i64 w = 1;
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < n) {
            u32 d = u32(string.at(str_, i + 1));
            if (d >= 0xdc00 && d < 0xe000) {
                c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
                w = 2;
            }
        }
        if (c >= 0xd800 && c < 0xe000) c = 0xfffd;
        // Paragraph ends take no space (a frame's paragraph ends with
        // one); line separators break lines unless the store is one line.
        if (c == 10 || c == 13 || c == 0x2029 || (one_paragraph && c == 0x2028)) c = 0x200b;
        // A space before a combining mark is given to Pango as a no-break
        // space: Unicode draws a mark on a space as if on a no-break space,
        // and Pango 1.56 aborts (an assertion in process_line) wrapping
        // such a pair at widths of about 2 points or less.
        if (c == 32 && i + w < n && unicode.is_mark(scalar_at(str_, i + w))) c = 0xa0;
        put_scalar(&mut b, c, tomap, u64(i));
        if (w == 2) base.store32(frommap + u64(i + 1) * 4, base.load32(frommap + u64(i) * 4));
        i = i + w;
    }
    base.store32(frommap + u64(n) * 4, u32(b.len));
    base.store32(tomap + u64(b.len) * 4, u32(n));
    base.store64(s + 24, b.p);
    base.store64(s + 32, u64(b.len));
    base.store64(s + 40, tomap);
    base.store64(s + 88, frommap);
    u64 dfam = string.from_str("Helvetica");
    base.store64(s + 72, font.quasar_CTFontCreateWithName(dfam, 12.0, 0));
    object.release(dfam);
    pango.lock();
    u64 l = pango.layout();
    base.store64(s + 16, l);
    pango.set_text(l, b.p, u64(b.len));
    pango.set_single_paragraph(l, one_paragraph);
    if (width >= 0.0) {
        pango.set_width(l, i64(width * f64(pango.SCALE)));
        pango.set_wrap(l, char_wrap ? pango.WRAP_CHAR : pango.WRAP_WORD_CHAR);
        if (indent != 0.0) pango.set_indent(l, i64(indent * f64(pango.SCALE)));
    }
    pango.set_alignment(l, align);
    pango.set_justify(l, justify);
    u64 list = pango.attr_list();
    i64 loc = 0;
    while (loc < n) {
        string.Range r = string.Range{.loc = 0, .len = 0};
        u64 dict = 0;
        pango.unlock();
        unsafe { dict = cfattr.quasar_CFAttributedStringGetAttributes(copy, loc, u64(addr(&mut r))); }
        pango.lock();
        i64 end = r.loc + r.len > loc ? r.loc + r.len : loc + 1;
        apply(s, list, dict, byte_of(s, loc), byte_of(s, end));
        loc = end;
    }
    if (n == 0) apply(s, list, 0, 0, 0);
    if (from_context(s)) {
        pango.unlock();
        blacken(s, list);
        pango.lock();
    }
    pango.set_attributes(l, list);
    pango.attr_list_unref(list);
    pango.unlock();
    return s;
}

public extern "C" void quasar_ct_store_finalize(u64 s) {
    pango.lock();
    pango.unref(layout(s));
    pango.unlock();
    base.mem_free(text(s));
    base.mem_free(base.load64(s + 40));
    base.mem_free(base.load64(s + 88));
    object.release(attributed(s));
    object.release(base.load64(s + 72));
}

// ---- lines --------------------------------------------------------------------------------
//
// +16 the store (retained), +24 the line's index in the layout, +32 its
// glyph runs (a CFArray, made on first use), +40 its first UTF-16 index,
// +48 its UTF-16 length.
constexpr usize LINE_SIZE = 56;

public bool is_line(u64 l) { return base.type_of(l) == TYPE_LINE; }
public u64 store(u64 l) { return base.load64(l + 16); }
u64 index(u64 l) { return base.load64(l + 24); }
// The Pango line (the lock must be held).
u64 pline(u64 l) { return pango.line(layout(store(l)), index(l)); }

public u64 make_line(u64 s, u64 i) {
    u64 l = base.create(TYPE_LINE, LINE_SIZE, 0);
    base.retain(s);
    base.store64(l + 16, s);
    base.store64(l + 24, i);
    pango.lock();
    u64 pl = pango.line(layout(s), i);
    u64 start = pango.line_start(pl);
    u64 len = pango.line_length(pl);
    pango.unlock();
    i64 a = unit_of(s, start);
    i64 e = unit_of(s, start + len);
    // A wrapped line owns the break characters after it (Pango leaves
    // them out of the line's length).
    if (i + 1 < pango_count(s)) {
        pango.lock();
        u64 next = pango.line_start(pango.line(layout(s), i + 1));
        pango.unlock();
        e = unit_of(s, next);
    } else {
        e = units(s);
    }
    base.store64(l + 40, bitcast::<u64>(a));
    base.store64(l + 48, bitcast::<u64>(e - a));
    return l;
}

public bool text_ready(str what) { return font.ready(what); }

public bool rtl(u64 l) {
    pango.lock();
    bool r = pango.line_rtl(pline(l));
    pango.unlock();
    return r;
}

public u64 pango_count(u64 s) {
    pango.lock();
    u64 n = pango.line_count(layout(s));
    pango.unlock();
    return n;
}

// In the original string's indices.
public string.Range range(u64 l) {
    return string.Range{.loc = bitcast::<i64>(base.load64(l + 40)) + offset(store(l)), .len = bitcast::<i64>(base.load64(l + 48))};
}

public extern "C" u64 quasar_CTLineGetTypeID() { return TYPE_LINE; }

public extern "C" u64 quasar_CTLineCreateWithAttributedString(u64 astr) {
    if (!cfattr.is_attributed(astr)) return 0;
    if (!font.ready("CTLineCreateWithAttributedString")) return 0;
    u64 s = make_store(astr, -1.0, true, pango.ALIGN_LEFT, false);
    u64 l = make_line(s, 0);
    object.release(s);
    return l;
}

// Logical extents: ascent, descent and width (points).
public void bounds(u64 l, f64[3]& out) {
    i32[8] e = {0, 0, 0, 0, 0, 0, 0, 0};
    pango.lock();
    pango.line_extents(pline(l), &mut e);
    pango.unlock();
    (*out)[0] = 0.0 - pu(i64(e[5]));
    (*out)[1] = pu(i64(e[7]) + i64(e[5]));
    (*out)[2] = pu(i64(e[6]));
}

public extern "C" f64 quasar_CTLineGetTypographicBounds(u64 l, u64 asc, u64 desc, u64 lead) {
    if (!is_line(l)) return 0.0;
    f64[3] b = {0.0, 0.0, 0.0};
    bounds(l, &mut b);
    if (asc != 0) setf(asc, 0, b[0]);
    if (desc != 0) setf(desc, 0, b[1]);
    if (lead != 0) setf(lead, 0, max_leading(store(l)));
    return b[2];
}

// The ink's box, y up from the line's origin (the context is not used).
public extern "C" geometry.Rect quasar_CTLineGetImageBounds(u64 l, u64 c) {
    geometry.Rect r = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    if (!is_line(l)) return r;
    i32[8] e = {0, 0, 0, 0, 0, 0, 0, 0};
    pango.lock();
    pango.line_extents(pline(l), &mut e);
    pango.unlock();
    r.origin.x = pu(i64(e[0]));
    r.origin.y = 0.0 - pu(i64(e[1]) + i64(e[3]));
    r.size.width = pu(i64(e[2]));
    r.size.height = pu(i64(e[3]));
    return r;
}

bool is_space(u16 c) { return c == 32 || c == 9 || c == 10 || c == 13 || c == 0xa0 || c == 0x2028 || c == 0x2029 || c == 0x3000; }

public extern "C" f64 quasar_CTLineGetTrailingWhitespaceWidth(u64 l) {
    if (!is_line(l)) return 0.0;
    u64 s = store(l);
    u64 str_ = cfattr.quasar_CFAttributedStringGetString(attributed(s));
    string.Range r = range(l);
    r.loc = r.loc - offset(s);
    i64 end = r.loc + r.len;
    while (end > r.loc && is_space(string.at(str_, end - 1))) end--;
    f64[3] b = {0.0, 0.0, 0.0};
    bounds(l, &mut b);
    if (end == r.loc + r.len) return 0.0;
    if (end == r.loc) return b[2];
    pango.lock();
    i64 x = pango.index_to_x(pline(l), byte_of(s, end), false);
    pango.unlock();
    f64 w = b[2] - pu(x);
    return w > 0.0 ? w : 0.0;
}

public extern "C" string.Range quasar_CTLineGetStringRange(u64 l) {
    if (!is_line(l)) return string.Range{.loc = 0, .len = 0};
    return range(l);
}

// The string index nearest a position (x from the line's origin).
public extern "C" i64 quasar_CTLineGetStringIndexForPosition(u64 l, geometry.Point p) {
    if (!is_line(l)) return -1;
    u64 s = store(l);
    string.Range r = range(l);
    i32[2] out = {0, 0};
    pango.lock();
    u64 pl = pline(l);
    u64 inside = pango.x_to_index(pl, i64(p.x * f64(pango.SCALE)), &mut out);
    pango.unlock();
    u64 b = u64(out[0]);
    for (i32 t = 0; t < out[1]; t++) {
        u8 lead = base.load8(text(s) + b);
        b = b + (lead < 0x80 ? 1 : (lead < 0xe0 ? 2 : (lead < 0xf0 ? 3 : 4)));
    }
    i64 i = unit_of(s, b) + offset(s);
    if (i < r.loc) i = r.loc;
    if (i > r.loc + r.len) i = r.loc + r.len;
    return i;
}

public extern "C" f64 quasar_CTLineGetOffsetForStringIndex(u64 l, i64 i, u64 secondary) {
    if (!is_line(l)) return 0.0;
    u64 s = store(l);
    pango.lock();
    i64 x = pango.index_to_x(pline(l), byte_of(s, i - offset(s)), false);
    pango.unlock();
    if (secondary != 0) setf(secondary, 0, pu(x));
    return pu(x);
}

// How far to move a line to flush it (0 left ... 1 right) in width.
public extern "C" f64 quasar_CTLineGetPenOffsetForFlush(u64 l, f64 flush, f64 width) {
    if (!is_line(l)) return 0.0;
    f64[3] b = {0.0, 0.0, 0.0};
    bounds(l, &mut b);
    f64 w = b[2] - quasar_CTLineGetTrailingWhitespaceWidth(l);
    f64 f = flush < 0.0 ? 0.0 : (flush > 1.0 ? 1.0 : flush);
    f64 off = (width - w) * f;
    return off > 0.0 ? off : 0.0;
}

// Draws l with its origin at the context's text position (cr in text
// space, y down from the baseline: see bitmap.text_begin).
public void draw_line(u64 l, u64 c) {
    u64 cr = bitmap.text_begin(c, from_context(store(l)));
    if (cr == 0) return;
    cairo.push_group(cr);
    cairo.move_to(cr, 0.0, 0.0);
    pango.lock();
    pango.show_line(cr, pline(l));
    pango.unlock();
    cairo.pop_group_to_source(cr);
    cairo.identity_matrix(cr);
    cairo.paint_with_alpha(cr, bitmap.global_alpha(c));
    bitmap.text_end(c, cr);
}

public extern "C" void quasar_CTLineDraw(u64 l, u64 c) {
    if (!is_line(l)) return;
    if (!bitmap.is_bitmap_context(c)) {
        log.warn("CTLineDraw: the context is not a bitmap context; nothing drawn");
        return;
    }
    draw_line(l, c);
}

// ---- runs --------------------------------------------------------------------------------
//
// +16 glyph count, +24 glyphs (u16), +32 positions (CGPoint), +40
// advances (CGSize), +48 string indices (CFIndex), +56 attributes
// (retained), +64 status, +72 string range location, +80 length, +88
// ascent, +96 descent, +104 leading, +112 width. Arrays owned.
constexpr usize RUN_SIZE = 120;
public constexpr u64 STATUS_RTL = 1;
public constexpr u64 STATUS_NON_MONOTONIC = 2;

bool is_run(u64 r) { return base.type_of(r) == TYPE_RUN; }
u64 count(u64 r) { return base.load64(r + 16); }

u64 make_runs(u64 l) {
    u64 s = store(l);
    u64 out = array.quasar_CFArrayCreateMutable(0, 0, object.array_callbacks());
    pango.lock();
    u64 node = pango.line_runs(pline(l));
    i64 x = 0;
    while (node != 0) {
        u64 run = pango.list_data(node);
        node = pango.list_next(node);
        u64 n = pango.glyph_count(run);
        u64 off = pango.item_offset(run);
        bool rtl = (pango.item_level(run) & 1) != 0;
        u64 r = base.create(TYPE_RUN, RUN_SIZE, 0);
        u64 gl = base.mem_alloc(usize(n * 2 + 2));
        u64 pos = base.mem_alloc(usize(n * 16 + 16));
        u64 adv = base.mem_alloc(usize(n * 16 + 16));
        u64 idx = base.mem_alloc(usize(n * 8 + 8));
        i64 start_x = x;
        for (u64 i = 0; i < n; i++) {
            u64 k = rtl ? n - 1 - i : i;
            i64 gx = x + pango.glyph_x_offset(run, i);
            base.store16(gl + k * 2, u16(pango.glyph_id(run, i) & 0xffff));
            setf(pos, k * 16, pu(gx));
            setf(pos, k * 16 + 8, 0.0 - pu(pango.glyph_y_offset(run, i)));
            setf(adv, k * 16, pu(pango.glyph_width(run, i)));
            setf(adv, k * 16 + 8, 0.0);
            base.store64(idx + k * 8, bitcast::<u64>(unit_of(s, off + pango.glyph_cluster(run, i)) + offset(s)));
            x = x + pango.glyph_width(run, i);
        }
        f64[3] m = {0.0, 0.0, 0.0};
        pango.metrics(pango.item_font(run), &mut m);
        base.store64(r + 16, n);
        base.store64(r + 24, gl);
        base.store64(r + 32, pos);
        base.store64(r + 40, adv);
        base.store64(r + 48, idx);
        u64 status = rtl ? STATUS_RTL : 0;
        for (u64 i = 1; i < n; i++) {
            i64 a = bitcast::<i64>(base.load64(idx + (i - 1) * 8));
            i64 b = bitcast::<i64>(base.load64(idx + i * 8));
            if (b < a) status = status | STATUS_NON_MONOTONIC;
        }
        base.store64(r + 64, status);
        i64 loc = unit_of(s, off);
        i64 end = unit_of(s, off + pango.item_length(run));
        base.store64(r + 72, bitcast::<u64>(loc + offset(s)));
        base.store64(r + 80, bitcast::<u64>(end - loc));
        setf(r, 88, m[0]);
        setf(r, 96, m[1]);
        f64 lead = m[2] - m[0] - m[1];
        setf(r, 104, lead > 0.0 ? lead : 0.0);
        setf(r, 112, pu(x - start_x));
        pango.unlock();
        u64 dict = 0;
        if (loc < units(s)) dict = cfattr.quasar_CFAttributedStringGetAttributes(attributed(s), loc, 0);
        if (dict == 0) {
            dict = dictionary.quasar_CFDictionaryCreate(0, 0, 0, 0, object.key_callbacks(), object.value_callbacks());
        } else {
            base.retain(dict);
        }
        base.store64(r + 56, dict);
        array.append(out, r);
        object.release(r);
        pango.lock();
    }
    pango.unlock();
    return out;
}

u64 runs(u64 l) {
    if (base.load64(l + 32) == 0) base.store64(l + 32, make_runs(l));
    return base.load64(l + 32);
}

public extern "C" u64 quasar_CTLineGetGlyphRuns(u64 l) { return is_line(l) ? runs(l) : 0; }

public extern "C" i64 quasar_CTLineGetGlyphCount(u64 l) {
    if (!is_line(l)) return 0;
    u64 a = runs(l);
    i64 n = 0;
    for (i64 i = 0; i < array.count(a); i++) n = n + i64(count(array.value(a, i)));
    return n;
}

public extern "C" void quasar_ct_line_finalize(u64 l) {
    if (base.load64(l + 32) != 0) object.release(base.load64(l + 32));
    object.release(store(l));
}

public extern "C" u64 quasar_CTRunGetTypeID() { return TYPE_RUN; }
public extern "C" i64 quasar_CTRunGetGlyphCount(u64 r) { return is_run(r) ? i64(count(r)) : 0; }
public extern "C" u64 quasar_CTRunGetAttributes(u64 r) { return is_run(r) ? base.load64(r + 56) : 0; }
public extern "C" u32 quasar_CTRunGetStatus(u64 r) { return is_run(r) ? u32(base.load64(r + 64)) : 0; }
public extern "C" string.Range quasar_CTRunGetStringRange(u64 r) {
    if (!is_run(r)) return string.Range{.loc = 0, .len = 0};
    return string.Range{.loc = bitcast::<i64>(base.load64(r + 72)), .len = bitcast::<i64>(base.load64(r + 80))};
}
public extern "C" u64 quasar_CTRunGetGlyphsPtr(u64 r) { return is_run(r) ? base.load64(r + 24) : 0; }
public extern "C" u64 quasar_CTRunGetPositionsPtr(u64 r) { return is_run(r) ? base.load64(r + 32) : 0; }
public extern "C" u64 quasar_CTRunGetAdvancesPtr(u64 r) { return is_run(r) ? base.load64(r + 40) : 0; }
public extern "C" u64 quasar_CTRunGetStringIndicesPtr(u64 r) { return is_run(r) ? base.load64(r + 48) : 0; }

// Copies range (length 0: to the end) of an array of size-byte elements.
void copy_out(u64 r, string.Range rg, u64 at, u64 size, u64 out) {
    if (!is_run(r) || out == 0) return;
    i64 n = i64(count(r));
    i64 a = rg.loc < 0 ? 0 : rg.loc;
    i64 len = rg.len == 0 ? n - a : rg.len;
    if (a > n) return;
    if (a + len > n) len = n - a;
    if (len <= 0) return;
    base.copy(out, base.load64(r + at) + u64(a) * size, usize(u64(len) * size));
}
public extern "C" void quasar_CTRunGetGlyphs(u64 r, string.Range rg, u64 out) { copy_out(r, rg, 24, 2, out); }
public extern "C" void quasar_CTRunGetPositions(u64 r, string.Range rg, u64 out) { copy_out(r, rg, 32, 16, out); }
public extern "C" void quasar_CTRunGetAdvances(u64 r, string.Range rg, u64 out) { copy_out(r, rg, 40, 16, out); }
public extern "C" void quasar_CTRunGetStringIndices(u64 r, string.Range rg, u64 out) { copy_out(r, rg, 48, 8, out); }

public extern "C" f64 quasar_CTRunGetTypographicBounds(u64 r, string.Range rg, u64 asc, u64 desc, u64 lead) {
    if (!is_run(r)) return 0.0;
    if (asc != 0) setf(asc, 0, getf(r, 88));
    if (desc != 0) setf(desc, 0, getf(r, 96));
    if (lead != 0) setf(lead, 0, getf(r, 104));
    i64 n = i64(count(r));
    i64 a = rg.loc < 0 ? 0 : rg.loc;
    i64 len = rg.len == 0 ? n - a : rg.len;
    if (a == 0 && len >= n) return getf(r, 112);
    f64 w = 0.0;
    for (i64 i = a; i < a + len && i < n; i++) w = w + getf(base.load64(r + 40), u64(i) * 16);
    return w;
}

public extern "C" void quasar_ct_run_finalize(u64 r) {
    base.mem_free(base.load64(r + 24));
    base.mem_free(base.load64(r + 32));
    base.mem_free(base.load64(r + 40));
    base.mem_free(base.load64(r + 48));
    object.release(base.load64(r + 56));
}

// ---- set-up and exports -----------------------------------------------------------------

u64 immortal(u64 s) {
    base.store32(s + 12, 0xffffffff);
    return s;
}

public void init() {
    base.register(TYPE_LINE, "CTLine", base.fn_addr(quasar_ct_line_finalize), 0, 0, 0);
    base.register(TYPE_RUN, "CTRun", base.fn_addr(quasar_ct_run_finalize), 0, 0, 0);
    base.register(TYPE_STORE, "QuasarTextStore", base.fn_addr(quasar_ct_store_finalize), 0, 0, 0);
    unsafe {
        if (STRINGS[0] != 0) return;
        for (u32 i = 0; i < NSTRINGS; i++) STRINGS[usize(i)] = immortal(string.from_str(string_text(i)));
    }
}

public constexpr u32 NFUNCTIONS = 26;
public constexpr u32 COUNT = 32;   // and six data symbols (the attribute keys)

static u64[6] CELLS = {};
u64 cell(u32 i) {
    unsafe {
        CELLS[usize(i)] = STRINGS[usize(i)];
        return u64(addr(&CELLS[usize(i)]));
    }
}

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CTLineGetTypeID";
        case 1: return "_CTLineCreateWithAttributedString";
        case 2: return "_CTLineGetTypographicBounds";
        case 3: return "_CTLineGetImageBounds";
        case 4: return "_CTLineGetTrailingWhitespaceWidth";
        case 5: return "_CTLineGetStringRange";
        case 6: return "_CTLineGetStringIndexForPosition";
        case 7: return "_CTLineGetOffsetForStringIndex";
        case 8: return "_CTLineGetPenOffsetForFlush";
        case 9: return "_CTLineDraw";
        case 10: return "_CTLineGetGlyphRuns";
        case 11: return "_CTLineGetGlyphCount";
        case 12: return "_CTRunGetTypeID";
        case 13: return "_CTRunGetGlyphCount";
        case 14: return "_CTRunGetAttributes";
        case 15: return "_CTRunGetStatus";
        case 16: return "_CTRunGetStringRange";
        case 17: return "_CTRunGetGlyphsPtr";
        case 18: return "_CTRunGetPositionsPtr";
        case 19: return "_CTRunGetAdvancesPtr";
        case 20: return "_CTRunGetStringIndicesPtr";
        case 21: return "_CTRunGetGlyphs";
        case 22: return "_CTRunGetPositions";
        case 23: return "_CTRunGetAdvances";
        case 24: return "_CTRunGetStringIndices";
        case 25: return "_CTRunGetTypographicBounds";
        case 26: return "_kCTFontAttributeName";
        case 27: return "_kCTForegroundColorAttributeName";
        case 28: return "_kCTForegroundColorFromContextAttributeName";
        case 29: return "_kCTKernAttributeName";
        case 30: return "_kCTUnderlineStyleAttributeName";
        case 31: return "_kCTParagraphStyleAttributeName";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CTLineGetTypeID);
        case 1: return base.fn_addr(quasar_CTLineCreateWithAttributedString);
        case 2: return base.fn_addr(quasar_CTLineGetTypographicBounds);
        case 3: return base.fn_addr(quasar_CTLineGetImageBounds);
        case 4: return base.fn_addr(quasar_CTLineGetTrailingWhitespaceWidth);
        case 5: return base.fn_addr(quasar_CTLineGetStringRange);
        case 6: return base.fn_addr(quasar_CTLineGetStringIndexForPosition);
        case 7: return base.fn_addr(quasar_CTLineGetOffsetForStringIndex);
        case 8: return base.fn_addr(quasar_CTLineGetPenOffsetForFlush);
        case 9: return base.fn_addr(quasar_CTLineDraw);
        case 10: return base.fn_addr(quasar_CTLineGetGlyphRuns);
        case 11: return base.fn_addr(quasar_CTLineGetGlyphCount);
        case 12: return base.fn_addr(quasar_CTRunGetTypeID);
        case 13: return base.fn_addr(quasar_CTRunGetGlyphCount);
        case 14: return base.fn_addr(quasar_CTRunGetAttributes);
        case 15: return base.fn_addr(quasar_CTRunGetStatus);
        case 16: return base.fn_addr(quasar_CTRunGetStringRange);
        case 17: return base.fn_addr(quasar_CTRunGetGlyphsPtr);
        case 18: return base.fn_addr(quasar_CTRunGetPositionsPtr);
        case 19: return base.fn_addr(quasar_CTRunGetAdvancesPtr);
        case 20: return base.fn_addr(quasar_CTRunGetStringIndicesPtr);
        case 21: return base.fn_addr(quasar_CTRunGetGlyphs);
        case 22: return base.fn_addr(quasar_CTRunGetPositions);
        case 23: return base.fn_addr(quasar_CTRunGetAdvances);
        case 24: return base.fn_addr(quasar_CTRunGetStringIndices);
        case 25: return base.fn_addr(quasar_CTRunGetTypographicBounds);
        default: return i >= NFUNCTIONS && i < COUNT ? cell(i - NFUNCTIONS) : 0;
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
