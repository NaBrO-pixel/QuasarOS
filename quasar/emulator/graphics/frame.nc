// emulator.graphics.frame: CTFramesetter and CTFrame (docs/FRAMEWORKS.md
// §6b): an attributed string set into lines in a rectangle.
//
// Each paragraph (ended by a newline, a carriage return, CR LF or U+2029)
// is laid out by its own Pango layout with the paragraph style at its
// first character: wrapped at words (a word longer than the line is
// broken between characters) or at characters, or not wrapped for the
// clipping and truncating modes (text past the width is drawn, as
// CoreText's frames do; Quasar does not truncate). Lines are stacked from
// the top: a line's height is its ascent + descent + leading, times the
// line height multiple, within the minimum and maximum line height; then
// the line spacing; paragraphs add their spacing before and after. A line
// that does not fit wholly in the height is left out, and the lines after
// it: the visible range ends before it. Alignment is applied per line
// (natural: right for a right-to-left line); justified lines are spread
// by Pango, except a paragraph's last.
//
// A frame's path is used for its bounding box: a non-rectangular path
// sets text in its bounding box.
@mode(controlled) module emulator.graphics.frame;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.graphics.line;
import emulator.graphics.paragraph;
import emulator.graphics.path;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.cfattr;

public constexpr u64 TYPE_FRAMESETTER = 52;
public constexpr u64 TYPE_FRAME = 53;

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
f64 maxf(f64 a, f64 b) { return a > b ? a : b; }

// ---- setting lines ----------------------------------------------------------------------

// The lines set from range [loc, loc + len) of an attributed string in a
// width (< 0: unlimited, no wrapping) and height (< 0: unlimited): the
// lines (a CFArray), each line's origin as x from the left edge and the
// baseline's distance down from the top (CGPoints, mem_alloc'd), where
// the visible text ends, and the size the lines take (the widest line
// without its trailing white space; the top to the last line's bottom);
// tops: each line's top and height (two doubles; the layout manager's
// line fragments, cocoa/textstore.nc). Free origins and tops.
public struct Set {
    public u64 lines;
    public u64 origins;
    public u64 tops;
    public i64 count;
    public i64 end;
    public f64 width;
    public f64 height;
}

i64 paragraph_end(u64 str_, i64 pos, i64 end) {
    i64 k = pos;
    while (k < end) {
        u16 c = string.at(str_, k);
        if (c == 10 || c == 0x2029) return k + 1;
        if (c == 13) return k + 1 < end && string.at(str_, k + 1) == 10 ? k + 2 : k + 1;
        k++;
    }
    return end;
}

public Set set_lines(u64 astr, i64 loc, i64 len, f64 width, f64 height) {
    Set out = Set{.lines = array.quasar_CFArrayCreateMutable(0, 0, object.array_callbacks()), .origins = 0, .tops = 0, .count = 0, .end = loc, .width = 0.0, .height = 0.0};
    u64 str_ = cfattr.quasar_CFAttributedStringGetString(astr);
    i64 total = string.length(str_);
    i64 a = loc < 0 ? 0 : (loc > total ? total : loc);
    i64 end = len <= 0 || a + len > total ? total : a + len;
    out.end = a;
    u64 cap = 16;
    out.origins = base.mem_alloc(usize(cap * 16));
    out.tops = base.mem_alloc(usize(cap * 16));
    f64 used = 0.0;
    bool first = true;
    bool full = false;
    u64 key = line.key(line.K_PARAGRAPH);
    i64 pos = a;
    while (pos < end && !full) {
        i64 pend = paragraph_end(str_, pos, end);
        u64 style = cfattr.quasar_CFAttributedStringGetAttribute(astr, pos, key, 0);
        if (!paragraph.is_style(style)) style = 0;
        u64 align = paragraph.alignment(style);
        u64 mode = paragraph.break_mode(style);
        f64 fh = paragraph.value(style, paragraph.FIRST_LINE_HEAD_INDENT);
        f64 hi = paragraph.value(style, paragraph.HEAD_INDENT);
        f64 ti = paragraph.value(style, paragraph.TAIL_INDENT);
        f64 mult = paragraph.value(style, paragraph.LINE_HEIGHT_MULTIPLE);
        f64 minh = paragraph.value(style, paragraph.MINIMUM_LINE_HEIGHT);
        f64 maxh = paragraph.value(style, paragraph.MAXIMUM_LINE_HEIGHT);
        f64 spacing = paragraph.value(style, paragraph.LINE_SPACING_ADJUSTMENT) + paragraph.value(style, paragraph.LINE_SPACING);
        f64 before = paragraph.value(style, paragraph.PARAGRAPH_SPACING_BEFORE);
        f64 after = paragraph.value(style, paragraph.PARAGRAPH_SPACING);
        // The edges: the start of the lines and the trailing edge (a
        // positive tail indent is from the leading edge).
        f64 left = fh < hi ? fh : hi;
        f64 tail = width < 0.0 ? -1.0 : (ti > 0.0 ? ti : width + ti);
        f64 wrap = mode >= paragraph.BREAK_CLIP || width < 0.0 ? -1.0 : maxf(tail - left, 1.0);
        u64 sub = cfattr.quasar_CFAttributedStringCreateWithSubstring(0, astr, string.Range{.loc = pos, .len = pend - pos});
        u64 s = line.make_store_with(sub, wrap, false, 0, align == paragraph.ALIGN_JUSTIFIED && wrap > 0.0, mode == paragraph.BREAK_CHAR, fh - hi);
        object.release(sub);
        line.set_offset(s, pos);
        u64 n = line.pango_count(s);
        for (u64 i = 0; i < n; i++) {
            u64 l = line.make_line(s, i);
            f64[3] b = {0.0, 0.0, 0.0};
            line.bounds(l, &mut b);
            f64 lead = line.max_leading(s);
            f64 h = b[0] + b[1] + lead;
            if (mult > 0.0) h = h * mult;
            if (minh > 0.0 && h < minh) h = minh;
            if (maxh > 0.0 && h > maxh) h = maxh;
            f64 top = used + (i == 0 && !first ? before : 0.0);
            f64 baseline = top + h - b[1] - lead;
            if (height >= 0.0 && baseline + b[1] > height + 0.001) {
                object.release(l);
                full = true;
                break;
            }
            f64 start = left + (i == 0 ? maxf(fh - hi, 0.0) : maxf(hi - fh, 0.0));
            f64 lw = b[2] - line.quasar_CTLineGetTrailingWhitespaceWidth(l);
            f64 x = start;
            if (width >= 0.0) {
                f64 room = (tail < 0.0 ? width : tail) - start;
                bool rtl = line.rtl(l);
                if (align == paragraph.ALIGN_RIGHT || (rtl && (align == paragraph.ALIGN_NATURAL || align == paragraph.ALIGN_JUSTIFIED) && !(align == paragraph.ALIGN_JUSTIFIED && i + 1 < n))) {
                    x = start + room - lw;
                } else if (align == paragraph.ALIGN_CENTER) {
                    x = start + (room - lw) / 2.0;
                }
            }
            if (u64(out.count) == cap) {
                u64 bigger = base.mem_alloc(usize(cap * 32));
                base.copy(bigger, out.origins, usize(cap * 16));
                base.mem_free(out.origins);
                out.origins = bigger;
                u64 bigger_tops = base.mem_alloc(usize(cap * 32));
                base.copy(bigger_tops, out.tops, usize(cap * 16));
                base.mem_free(out.tops);
                out.tops = bigger_tops;
                cap = cap * 2;
            }
            setf(out.origins, u64(out.count) * 16, x);
            setf(out.origins, u64(out.count) * 16 + 8, baseline);
            setf(out.tops, u64(out.count) * 16, top);
            setf(out.tops, u64(out.count) * 16 + 8, h);
            out.count++;
            array.append(out.lines, l);
            object.release(l);
            out.width = maxf(out.width, x + lw);
            out.height = baseline + b[1];
            string.Range r = line.range(l);
            out.end = r.loc + r.len;
            used = top + h + spacing;
            if (i + 1 == n) used = used + after;
            first = false;
        }
        object.release(s);
        pos = pend;
    }
    return out;
}

// ---- framesetters --------------------------------------------------------------------------

bool is_framesetter(u64 f) { return base.type_of(f) == TYPE_FRAMESETTER; }
bool is_frame(u64 f) { return base.type_of(f) == TYPE_FRAME; }

public extern "C" u64 quasar_CTFramesetterGetTypeID() { return TYPE_FRAMESETTER; }

public extern "C" u64 quasar_CTFramesetterCreateWithAttributedString(u64 astr) {
    if (!cfattr.is_attributed(astr)) return 0;
    if (!line.text_ready("CTFramesetterCreateWithAttributedString")) return 0;
    u64 f = base.create(TYPE_FRAMESETTER, 24, 0);
    base.store64(f + 16, cfattr.quasar_CFAttributedStringCreateCopy(0, astr));
    return f;
}

public extern "C" void quasar_ct_framesetter_finalize(u64 f) { object.release(base.load64(f + 16)); }

f64 limit(f64 v) { return v >= 1.0e7 || v != v ? -1.0 : (v < 0.0 ? 0.0 : v); }

public extern "C" geometry.Size quasar_CTFramesetterSuggestFrameSizeWithConstraints(u64 f, string.Range r, u64 attrs, geometry.Size c, u64 fit) {
    geometry.Size z = geometry.Size{0.0, 0.0};
    if (!is_framesetter(f)) return z;
    Set s = set_lines(base.load64(f + 16), r.loc, r.len, limit(c.width), limit(c.height));
    if (fit != 0) {
        i64 a = r.loc < 0 ? 0 : r.loc;
        base.store64(fit, bitcast::<u64>(a));
        base.store64(fit + 8, bitcast::<u64>(s.end - a > 0 ? s.end - a : 0));
    }
    object.release(s.lines);
    base.mem_free(s.origins);
    base.mem_free(s.tops);
    return geometry.Size{s.width, s.height};
}

// ---- frames -------------------------------------------------------------------------------
//
// +16 the lines (CFArray), +24 their origins (CGPoint, from the bounding
// box's origin, y up), +32 the path (retained), +40 the bounding box (x,
// y, width, height), +72 the range's location, +80 its length, +88 the
// visible length, +96 the frame attributes (retained, or 0), +104 the
// line count.
constexpr usize FRAME_SIZE = 112;

public extern "C" u64 quasar_CTFrameGetTypeID() { return TYPE_FRAME; }

public extern "C" u64 quasar_CTFramesetterCreateFrame(u64 f, string.Range r, u64 p, u64 attrs) {
    if (!is_framesetter(f)) return 0;
    if (!path.is_path(p)) {
        log.warn("CTFramesetterCreateFrame: the path is not a CGPath; no frame");
        return 0;
    }
    geometry.Rect box = path.quasar_CGPathGetBoundingBox(p);
    u64 astr = base.load64(f + 16);
    Set s = set_lines(astr, r.loc, r.len, box.size.width, box.size.height);
    u64 fr = base.create(TYPE_FRAME, FRAME_SIZE, 0);
    base.store64(fr + 16, s.lines);
    for (i64 i = 0; i < s.count; i++) {
        u64 o = s.origins + u64(i) * 16;
        setf(o, 8, box.size.height - getf(o, 8));
    }
    base.store64(fr + 24, s.origins);
    base.mem_free(s.tops);
    base.retain(p);
    base.store64(fr + 32, p);
    setf(fr, 40, box.origin.x);
    setf(fr, 48, box.origin.y);
    setf(fr, 56, box.size.width);
    setf(fr, 64, box.size.height);
    i64 total = string.length(cfattr.quasar_CFAttributedStringGetString(astr));
    i64 a = r.loc < 0 ? 0 : (r.loc > total ? total : r.loc);
    i64 e = r.len <= 0 || a + r.len > total ? total : a + r.len;
    base.store64(fr + 72, bitcast::<u64>(a));
    base.store64(fr + 80, bitcast::<u64>(e - a));
    base.store64(fr + 88, bitcast::<u64>(s.end - a));
    if (attrs != 0) base.retain(attrs);
    base.store64(fr + 96, attrs);
    base.store64(fr + 104, bitcast::<u64>(s.count));
    return fr;
}

public extern "C" void quasar_ct_frame_finalize(u64 f) {
    object.release(base.load64(f + 16));
    base.mem_free(base.load64(f + 24));
    object.release(base.load64(f + 32));
    if (base.load64(f + 96) != 0) object.release(base.load64(f + 96));
}

public extern "C" string.Range quasar_CTFrameGetStringRange(u64 f) {
    if (!is_frame(f)) return string.Range{.loc = 0, .len = 0};
    return string.Range{.loc = bitcast::<i64>(base.load64(f + 72)), .len = bitcast::<i64>(base.load64(f + 80))};
}
public extern "C" string.Range quasar_CTFrameGetVisibleStringRange(u64 f) {
    if (!is_frame(f)) return string.Range{.loc = 0, .len = 0};
    return string.Range{.loc = bitcast::<i64>(base.load64(f + 72)), .len = bitcast::<i64>(base.load64(f + 88))};
}
public extern "C" u64 quasar_CTFrameGetPath(u64 f) { return is_frame(f) ? base.load64(f + 32) : 0; }
public extern "C" u64 quasar_CTFrameGetLines(u64 f) { return is_frame(f) ? base.load64(f + 16) : 0; }
public extern "C" u64 quasar_CTFrameGetFrameAttributes(u64 f) { return is_frame(f) ? base.load64(f + 96) : 0; }

// Origins of range (length 0: to the end) of the lines.
public extern "C" void quasar_CTFrameGetLineOrigins(u64 f, string.Range r, u64 out) {
    if (!is_frame(f) || out == 0) return;
    i64 n = bitcast::<i64>(base.load64(f + 104));
    i64 a = r.loc < 0 ? 0 : r.loc;
    if (a >= n) return;
    i64 len = r.len == 0 || a + r.len > n ? n - a : r.len;
    if (len <= 0) return;
    base.copy(out, base.load64(f + 24) + u64(a) * 16, usize(u64(len) * 16));
}

// Each line at the frame's origin plus its own; the text position is
// restored afterwards.
public extern "C" void quasar_CTFrameDraw(u64 f, u64 c) {
    if (!is_frame(f)) return;
    if (!bitmap.is_bitmap_context(c)) {
        log.warn("CTFrameDraw: the context is not a bitmap context; nothing drawn");
        return;
    }
    geometry.Point keep = bitmap.quasar_CGContextGetTextPosition(c);
    u64 lines = base.load64(f + 16);
    for (i64 i = 0; i < array.count(lines); i++) {
        u64 o = base.load64(f + 24) + u64(i) * 16;
        bitmap.quasar_CGContextSetTextPosition(c, getf(f, 40) + getf(o, 0), getf(f, 48) + getf(o, 8));
        line.draw_line(array.value(lines, i), c);
    }
    bitmap.quasar_CGContextSetTextPosition(c, keep.x, keep.y);
}

// ---- set-up and exports -----------------------------------------------------------------

public void init() {
    base.register(TYPE_FRAMESETTER, "CTFramesetter", base.fn_addr(quasar_ct_framesetter_finalize), 0, 0, 0);
    base.register(TYPE_FRAME, "CTFrame", base.fn_addr(quasar_ct_frame_finalize), 0, 0, 0);
}

public constexpr u32 COUNT = 12;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CTFramesetterGetTypeID";
        case 1: return "_CTFramesetterCreateWithAttributedString";
        case 2: return "_CTFramesetterSuggestFrameSizeWithConstraints";
        case 3: return "_CTFramesetterCreateFrame";
        case 4: return "_CTFrameGetTypeID";
        case 5: return "_CTFrameGetStringRange";
        case 6: return "_CTFrameGetVisibleStringRange";
        case 7: return "_CTFrameGetPath";
        case 8: return "_CTFrameGetLines";
        case 9: return "_CTFrameGetLineOrigins";
        case 10: return "_CTFrameGetFrameAttributes";
        case 11: return "_CTFrameDraw";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CTFramesetterGetTypeID);
        case 1: return base.fn_addr(quasar_CTFramesetterCreateWithAttributedString);
        case 2: return base.fn_addr(quasar_CTFramesetterSuggestFrameSizeWithConstraints);
        case 3: return base.fn_addr(quasar_CTFramesetterCreateFrame);
        case 4: return base.fn_addr(quasar_CTFrameGetTypeID);
        case 5: return base.fn_addr(quasar_CTFrameGetStringRange);
        case 6: return base.fn_addr(quasar_CTFrameGetVisibleStringRange);
        case 7: return base.fn_addr(quasar_CTFrameGetPath);
        case 8: return base.fn_addr(quasar_CTFrameGetLines);
        case 9: return base.fn_addr(quasar_CTFrameGetLineOrigins);
        case 10: return base.fn_addr(quasar_CTFrameGetFrameAttributes);
        case 11: return base.fn_addr(quasar_CTFrameDraw);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
