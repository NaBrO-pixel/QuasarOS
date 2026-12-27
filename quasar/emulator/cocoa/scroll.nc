// emulator.cocoa.scroll: NSClipView, NSScroller and NSScrollView, NSView's
// scrolling methods and its frame and bounds change notifications
// (docs/FRAMEWORKS.md §7f, docs/APPKIT.md A7), from AppKit's
// documentation.
//
// A clip view shows part of its document view (its only subview) by its
// bounds origin: scrollToPoint: sets the origin after constrainBoundsRect:
// keeps the clip view's bounds inside the document's frame (a document
// smaller than the clip view stays at the document's origin: the bottom
// of an unflipped document, the top of a flipped one, as on macOS). A
// clip view is flipped when its document view is. A new document view is
// shown from its frame's origin.
//
// A scroll view holds a clip view and up to two scrollers. tile lays them
// out inside the border: the vertical scroller on the right, the
// horizontal one along the bottom, the clip view in the rest; with
// autohidesScrollers a scroller is shown only when the document is larger
// than the clip view along its axis. reflectScrolledClipView: sets each
// scroller's knob proportion (visible / document) and value (0 at the
// top or left, 1 at the bottom or right). The scroll view follows its
// clip view: a change of the document's frame or of the clip view's
// bounds tiles and reflects again.
//
// Input: scroll wheel events scroll by lines (lineScroll points per line,
// 10 by default) or, for precise deltas, by points; a scroll view without
// a document view, or with nothing to scroll along the event's axis,
// passes the event on. Page Up, Page Down, Home and End scroll by a page
// (the visible size less pageScroll, 10 by default) or to the ends; the
// actions scrollPageUp:, scrollPageDown:, scrollLineUp:, scrollLineDown:,
// scrollToBeginningOfDocument: and scrollToEndOfDocument: do the same. A
// scroller's knob is dragged; a click in its slot pages towards the
// click. The scroller sends its action (hitPart says which part) to the
// scroll view.
//
// Scrollers are legacy style (always shown when the document does not fit,
// 15 points wide, not overlaid): Quasar's choice, so a scroll view's
// layout does not depend on a pointing device. No elastic scrolling,
// momentum, live-scroll notifications, rulers, magnification, floating
// subviews or scrolling animation (planned or left out).
//
// NSView: enclosingScrollView, scrollPoint:, scrollRectToVisible:, and
// NSViewFrameDidChangeNotification and NSViewBoundsDidChangeNotification,
// posted after a frame or bounds change while
// postsFrameChangedNotifications / postsBoundsChangedNotifications (YES by
// default).
@mode(controlled) module emulator.cocoa.scroll;
import emulator.cocoa.application;
import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.view;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fnotify;

// 0 NSClipView, 1 NSScroller, 2 NSScrollView.
constexpr u32 NCLASSES = 3;
static u64[3] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }

u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
f64 maxf(f64 a, f64 b) { return a > b ? a : b; }
f64 minf(f64 a, f64 b) { return a < b ? a : b; }
f64 clampf(f64 v, f64 lo, f64 hi) { return v < lo ? lo : (v > hi ? hi : v); }
bool is_a(u64 o, u32 k) { return o != 0 && cls(k) != 0 && fbase.kind_of(o, cls(k)); }
void swap_retained(u64 o, u64 off, u64 v) {
    u64 old = base.load64(o + off);
    if (old == v) return;
    if (v != 0) fbase.retain(v);
    base.store64(o + off, v);
    if (old != 0) fbase.release(old);
}

// ---- the notifications ------------------------------------------------------------------------

constexpr u32 NSTRINGS = 2;
str<'static> string_value_of(u32 i) {
    if (i == 0) return "NSViewFrameDidChangeNotification";
    return "NSViewBoundsDidChangeNotification";
}
static u64[2] STRINGS = {};
static u64[2] CELLS = {};
u64 str_at(u32 i) {
    unsafe {
        if (STRINGS[0] == 0) {
            for (u32 k = 0; k < NSTRINGS; k++) {
                u64 s = string.from_str(string_value_of(k));
                base.store32(s + 12, 0xffffffff);
                STRINGS[usize(k)] = s;
            }
        }
        return STRINGS[usize(i)];
    }
}
constexpr u64 NO_FRAME_NOTES = 2;
constexpr u64 NO_BOUNDS_NOTES = 4;
public extern "C" u8 quasar_NSView_postsFrameChanged(u64 v, u64 cmd) { return view.has_flag(v, NO_FRAME_NOTES) ? 0 : 1; }
public extern "C" void quasar_NSView_setPostsFrameChanged(u64 v, u64 cmd, u8 b) { view.set_flag(v, NO_FRAME_NOTES, b == 0); }
public extern "C" u8 quasar_NSView_postsBoundsChanged(u64 v, u64 cmd) { return view.has_flag(v, NO_BOUNDS_NOTES) ? 0 : 1; }
public extern "C" void quasar_NSView_setPostsBoundsChanged(u64 v, u64 cmd, u8 b) { view.set_flag(v, NO_BOUNDS_NOTES, b == 0); }

// The view module's change hook: the notification, then the clip view
// and scroll view that follow the change.
static u64 TILING = 0;
public extern "C" u64 quasar_scroll_changed(u64 v, u64 which) {
    if (which != view.CHANGE_FRAME && which != view.CHANGE_BOUNDS) return 0;
    if (which == view.CHANGE_FRAME) {
        if (!view.has_flag(v, NO_FRAME_NOTES)) fnotify.post_name(str_at(0), v, 0);
        u64 sv = view.superview(v);
        if (is_a(sv, 0) && doc_of(sv) == v) document_changed(sv);
        else if (is_a(v, 0)) follow(v);
    } else {
        if (!view.has_flag(v, NO_BOUNDS_NOTES)) fnotify.post_name(str_at(1), v, 0);
        if (is_a(v, 0)) reflect_enclosing(v);
    }
    // A document that lays out what is visible (a table's rows) is told.
    if (is_a(v, 0)) {
        u64 d = doc_of(v);
        if (d != 0 && msg.responds(d, sel("_quasarVisibleRectChanged"))) {
            u64 x = msg.send0(d, sel("_quasarVisibleRectChanged"));
        }
    }
    return 0;
}

// ---- NSClipView ------------------------------------------------------------------------------
//
// After NSView: +0 the document view (retained), +8 1 when it draws no
// background, +16 the background colour (retained; 0: the control
// background colour), +24 1 when it does not copy on scroll (kept).
constexpr u64 CV_DOC = 240;
constexpr u64 CV_NO_BG = 248;
constexpr u64 CV_BG = 256;
constexpr u64 CV_NO_COPIES = 264;
constexpr u32 CLIP_SIZE = 272;

u64 doc_of(u64 c) { return base.load64(c + CV_DOC); }
public extern "C" u64 quasar_NSClipView_initWithFrame(u64 c, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(c, cmd, r);
    return c;
}
public extern "C" void quasar_NSClipView_dealloc(u64 c, u64 cmd) {
    swap_retained(c, CV_DOC, 0);
    swap_retained(c, CV_BG, 0);
    view.quasar_NSView_dealloc(c, cmd);
}
public extern "C" u64 quasar_NSClipView_documentView(u64 c, u64 cmd) { return doc_of(c); }
public extern "C" void quasar_NSClipView_setDocumentView(u64 c, u64 cmd, u64 d) {
    u64 old = doc_of(c);
    if (old == d) return;
    if (old != 0) {
        base.store64(c + CV_DOC, 0);
        if (view.superview(old) == c) view.quasar_NSView_removeFromSuperview(old, 0);
        fbase.release(old);
    }
    if (d != 0) {
        fbase.retain(d);
        base.store64(c + CV_DOC, d);
        u64 x = msg.send1(c, sel("addSubview:"), d);
        geometry.Rect f = view.frame(d);
        msg.send_point(c, sel("setBoundsOrigin:"), f.origin);
    }
    view.quasar_NSView_setNeedsDisplay(c, 0, 1);
    document_changed(c);
}
// The document's frame, or the clip view's bounds without a document.
geometry.Rect doc_rect(u64 c) {
    u64 d = doc_of(c);
    if (d == 0) return view.bounds(c);
    return view.frame(d);
}
public extern "C" void quasar_NSClipView_documentRect(u64 out, u64 c, u64 cmd) {
    geometry.Rect r = doc_rect(c);
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}
// The visible part of the document, in its coordinates.
public geometry.Rect visible_of(u64 c) {
    u64 d = doc_of(c);
    geometry.Rect b = view.bounds(c);
    if (d == 0) return b;
    geometry.Rect f = view.frame(d);
    f64 x0 = maxf(b.origin.x, f.origin.x);
    f64 y0 = maxf(b.origin.y, f.origin.y);
    f64 x1 = minf(b.origin.x + b.size.width, f.origin.x + f.size.width);
    f64 y1 = minf(b.origin.y + b.size.height, f.origin.y + f.size.height);
    if (x1 < x0) x1 = x0;
    if (y1 < y0) y1 = y0;
    return view.map_rect(rect(x0, y0, x1 - x0, y1 - y0), view.between(c, d));
}
public extern "C" void quasar_NSClipView_documentVisibleRect(u64 out, u64 c, u64 cmd) {
    geometry.Rect r = visible_of(c);
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}
// The bounds kept inside the document (constrainBoundsRect:).
public geometry.Rect constrain(u64 c, geometry.Rect r) {
    geometry.Rect d = doc_rect(c);
    geometry.Rect o = r;
    o.origin.x = clampf(r.origin.x, d.origin.x, d.origin.x + maxf(0.0, d.size.width - r.size.width));
    o.origin.y = clampf(r.origin.y, d.origin.y, d.origin.y + maxf(0.0, d.size.height - r.size.height));
    return o;
}
public extern "C" void quasar_NSClipView_constrainBoundsRect(u64 out, u64 c, u64 cmd, geometry.Rect r) {
    geometry.Rect o = constrain(c, r);
    unsafe { base.copy(out, u64(addr(&o)), 32); }
}
// Scrolls to p (the bounds origin), constrained.
public void scroll_to(u64 c, geometry.Point p) {
    geometry.Rect b = view.bounds(c);
    geometry.Rect n = constrain(c, rect(p.x, p.y, b.size.width, b.size.height));
    if (n.origin.x == b.origin.x && n.origin.y == b.origin.y) return;
    msg.send_point(c, sel("setBoundsOrigin:"), n.origin);
}
public extern "C" void quasar_NSClipView_scrollToPoint(u64 c, u64 cmd, geometry.Point p) { scroll_to(c, p); }
public extern "C" u8 quasar_NSClipView_isFlipped(u64 c, u64 cmd) {
    u64 d = doc_of(c);
    return d != 0 && view.flipped(d) ? 1 : 0;
}
public extern "C" u8 quasar_NSClipView_drawsBackground(u64 c, u64 cmd) { return base.load64(c + CV_NO_BG) == 0 ? 1 : 0; }
public extern "C" void quasar_NSClipView_setDrawsBackground(u64 c, u64 cmd, u8 b) {
    base.store64(c + CV_NO_BG, b != 0 ? 0 : 1);
    view.quasar_NSView_setNeedsDisplay(c, 0, 1);
}
public extern "C" u64 quasar_NSClipView_backgroundColor(u64 c, u64 cmd) {
    u64 b = base.load64(c + CV_BG);
    return b != 0 ? b : nscolor.system_color(11);
}
public extern "C" void quasar_NSClipView_setBackgroundColor(u64 c, u64 cmd, u64 col) {
    swap_retained(c, CV_BG, col);
    view.quasar_NSView_setNeedsDisplay(c, 0, 1);
}
public extern "C" u8 quasar_NSClipView_copiesOnScroll(u64 c, u64 cmd) { return base.load64(c + CV_NO_COPIES) == 0 ? 1 : 0; }
public extern "C" void quasar_NSClipView_setCopiesOnScroll(u64 c, u64 cmd, u8 b) { base.store64(c + CV_NO_COPIES, b != 0 ? 0 : 1); }
public extern "C" void quasar_NSClipView_drawRect(u64 c, u64 cmd, geometry.Rect dirty) {
    if (base.load64(c + CV_NO_BG) != 0) return;
    u64 g = control.cg();
    if (g == 0) return;
    control.fill_color(g, quasar_NSClipView_backgroundColor(c, 0));
    bitmap.quasar_CGContextFillRect(g, dirty);
}
// The document's frame changed: the bounds are constrained again, and the
// scroll view tiles and reflects.
void document_changed(u64 c) {
    geometry.Rect b = view.bounds(c);
    geometry.Rect n = constrain(c, b);
    if (n.origin.x != b.origin.x || n.origin.y != b.origin.y) msg.send_point(c, sel("setBoundsOrigin:"), n.origin);
    u64 s = view.superview(c);
    if (is_a(s, 2) && sv_clip(s) == c) {
        tile(s);
        reflect(s);
    }
}
// The clip view was resized.
void follow(u64 c) {
    geometry.Rect b = view.bounds(c);
    geometry.Rect n = constrain(c, b);
    if (n.origin.x != b.origin.x || n.origin.y != b.origin.y) msg.send_point(c, sel("setBoundsOrigin:"), n.origin);
    reflect_enclosing(c);
}
void reflect_enclosing(u64 c) {
    u64 s = view.superview(c);
    if (is_a(s, 2) && sv_clip(s) == c) reflect(s);
}

// ---- NSScroller ------------------------------------------------------------------------------
//
// After NSControl: +0 the knob proportion, +8 the value (0 to 1), +16 the
// part hit last, +24 the scroller style, +32 the control size.
constexpr u64 SC_KNOB = 256;
constexpr u64 SC_VALUE = 264;
constexpr u64 SC_HIT = 272;
constexpr u64 SC_STYLE = 280;
constexpr u64 SC_SIZE = 288;
constexpr u32 SCROLLER_SIZE = 296;
public constexpr f64 SCROLLER_WIDTH = 15.0;
constexpr f64 MIN_KNOB = 20.0;
// NSScrollerPart.
constexpr u64 PART_NONE = 0;
constexpr u64 PART_DEC_PAGE = 1;
constexpr u64 PART_KNOB = 2;
constexpr u64 PART_INC_PAGE = 3;
constexpr u64 PART_SLOT = 6;

public extern "C" u64 quasar_NSScroller_initWithFrame(u64 s, u64 cmd, geometry.Rect r) {
    u64 x = control.quasar_NSControl_initWithFrame(s, cmd, r);
    setf(s, SC_KNOB, 1.0);
    return s;
}
public extern "C" f64 quasar_NSScroller_width(u64 c, u64 cmd, u64 size, i64 style) { return SCROLLER_WIDTH; }
public extern "C" i64 quasar_NSScroller_preferredStyle(u64 c, u64 cmd) { return 0; }
bool vertical(u64 s) {
    geometry.Rect b = view.bounds(s);
    return b.size.height >= b.size.width;
}
public extern "C" f64 quasar_NSScroller_knobProportion(u64 s, u64 cmd) { return getf(s, SC_KNOB); }
public extern "C" void quasar_NSScroller_setKnobProportion(u64 s, u64 cmd, f64 k) {
    setf(s, SC_KNOB, clampf(k, 0.0, 1.0));
    view.quasar_NSView_setNeedsDisplay(s, 0, 1);
}
public extern "C" f64 quasar_NSScroller_doubleValue(u64 s, u64 cmd) { return getf(s, SC_VALUE); }
public extern "C" void quasar_NSScroller_setDoubleValue(u64 s, u64 cmd, f64 v) {
    setf(s, SC_VALUE, clampf(v, 0.0, 1.0));
    view.quasar_NSView_setNeedsDisplay(s, 0, 1);
}
public extern "C" f32 quasar_NSScroller_floatValue(u64 s, u64 cmd) { return f32(getf(s, SC_VALUE)); }
public extern "C" u64 quasar_NSScroller_hitPart(u64 s, u64 cmd) { return base.load64(s + SC_HIT); }
public extern "C" i64 quasar_NSScroller_scrollerStyle(u64 s, u64 cmd) { return bitcast::<i64>(base.load64(s + SC_STYLE)); }
public extern "C" void quasar_NSScroller_setScrollerStyle(u64 s, u64 cmd, i64 st) { base.store64(s + SC_STYLE, bitcast::<u64>(st)); }
public extern "C" u64 quasar_NSScroller_controlSize(u64 s, u64 cmd) { return base.load64(s + SC_SIZE); }
public extern "C" void quasar_NSScroller_setControlSize(u64 s, u64 cmd, u64 z) { base.store64(s + SC_SIZE, z); }
// Whether the knob is shown (the document does not fit).
bool knob_shown(u64 s) { return getf(s, SC_KNOB) < 1.0 && control.enabled(s); }
public extern "C" u64 quasar_NSScroller_usableParts(u64 s, u64 cmd) { return knob_shown(s) ? 2 : 0; }   // NSAllScrollerParts : NSNoScrollerParts
geometry.Rect slot_rect(u64 s) { return control.inset(view.bounds(s), 2.0, 2.0); }
// The knob's rectangle for a value and proportion within a slot.
public geometry.Rect knob_in(geometry.Rect slot, bool vert, f64 value, f64 prop) {
    f64 len = vert ? slot.size.height : slot.size.width;
    f64 k = maxf(MIN_KNOB, len * prop);
    if (k > len) k = len;
    f64 room = len - k;
    if (vert) return rect(slot.origin.x, slot.origin.y + slot.size.height - k - value * room, slot.size.width, k);
    return rect(slot.origin.x + value * room, slot.origin.y, k, slot.size.height);
}
geometry.Rect knob_rect(u64 s) { return knob_in(slot_rect(s), vertical(s), getf(s, SC_VALUE), getf(s, SC_KNOB)); }
public extern "C" void quasar_NSScroller_rectForPart(u64 out, u64 s, u64 cmd, u64 part) {
    geometry.Rect r = rect(0.0, 0.0, 0.0, 0.0);
    if (part == PART_KNOB && knob_shown(s)) r = knob_rect(s);
    else if (part == PART_SLOT) r = slot_rect(s);
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}
bool contains(geometry.Rect r, geometry.Point p) {
    return p.x >= r.origin.x && p.x < r.origin.x + r.size.width && p.y >= r.origin.y && p.y < r.origin.y + r.size.height;
}
// The part at p (the scroller's coordinates).
u64 part_at(u64 s, geometry.Point p) {
    if (!knob_shown(s) || !contains(view.bounds(s), p)) return PART_NONE;
    geometry.Rect k = knob_rect(s);
    if (contains(k, p)) return PART_KNOB;
    if (vertical(s)) return p.y > k.origin.y + k.size.height ? PART_DEC_PAGE : PART_INC_PAGE;
    return p.x < k.origin.x ? PART_DEC_PAGE : PART_INC_PAGE;
}
public extern "C" u64 quasar_NSScroller_testPart(u64 s, u64 cmd, geometry.Point p) {
    return part_at(s, view.map_rect(rect(p.x, p.y, 0.0, 0.0), view.between(0, s)).origin);
}
// The value for the knob's leading edge at pos (along the slot).
f64 value_for(u64 s, f64 lead) {
    geometry.Rect slot = slot_rect(s);
    bool vert = vertical(s);
    f64 len = vert ? slot.size.height : slot.size.width;
    geometry.Rect k = knob_rect(s);
    f64 klen = vert ? k.size.height : k.size.width;
    f64 room = len - klen;
    if (room <= 0.0) return 0.0;
    if (vert) return clampf((slot.origin.y + slot.size.height - klen - lead) / room, 0.0, 1.0);
    return clampf((lead - slot.origin.x) / room, 0.0, 1.0);
}
geometry.Point local(u64 v, u64 e) { return view.quasar_NSView_convertPointFromView(v, 0, event.location(e), 0); }
public extern "C" void quasar_NSScroller_mouseDown(u64 s, u64 cmd, u64 e) {
    geometry.Point p = local(s, e);
    u64 part = part_at(s, p);
    base.store64(s + SC_HIT, part);
    if (part == PART_NONE) return;
    if (part != PART_KNOB) {
        control.fire(s);
        return;
    }
    geometry.Rect k = knob_rect(s);
    bool vert = vertical(s);
    f64 grab = vert ? p.y - k.origin.y : p.x - k.origin.x;
    u64 a = application.app();
    if (a == 0) return;
    u64 future = msg.send0(fbase.cls(fbase.NSDATE), sel("distantFuture"));
    u64 mask = (1 << event.LEFT_DRAGGED) | (1 << event.LEFT_UP);
    while (true) {
        u64 n = application.quasar_NSApplication_nextEvent(a, 0, mask, future, application.tracking_mode(), 1);
        if (n == 0) break;
        geometry.Point q = local(s, n);
        f64 lead = vert ? q.y - grab : q.x - grab;
        f64 v = value_for(s, lead);
        if (v != getf(s, SC_VALUE)) {
            quasar_NSScroller_setDoubleValue(s, 0, v);
            base.store64(s + SC_HIT, PART_KNOB);
            control.fire(s);
        }
        if (event.type_of(n) == event.LEFT_UP) break;
        view.display_if_needed(view.window_of(s));
    }
}
public extern "C" void quasar_NSScroller_drawRect(u64 s, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    control.fill(g, control.P_BACKGROUND);
    bitmap.quasar_CGContextFillRect(g, view.bounds(s));
    if (!knob_shown(s)) return;
    geometry.Rect k = control.inset(knob_rect(s), 1.0, 1.0);
    f64 r = minf(k.size.width, k.size.height) / 2.0;
    control.fill_rounded(g, k, r, control.P_SECONDARY);
}

// ---- NSScrollView ------------------------------------------------------------------------------
//
// After NSView: +0 the clip view, +8 the vertical and +16 the horizontal
// scroller (each retained, or 0), +24 flags (1 has a vertical scroller,
// 2 a horizontal one, 4 autohides them), +32 the border type, +40 the line
// scroll and +48 the page scroll (doubles), +56 the scroller style, +64
// the clip view of the document's header view (a table's; retained, or 0).
constexpr u64 SV_CLIP = 240;
constexpr u64 SV_V = 248;
constexpr u64 SV_H = 256;
constexpr u64 SV_FLAGS = 264;
constexpr u64 SV_BORDER = 272;
constexpr u64 SV_LINE = 280;
constexpr u64 SV_PAGE = 288;
constexpr u64 SV_STYLE = 296;
constexpr u64 SV_HEADER = 304;
constexpr u32 SCROLL_VIEW_SIZE = 312;
constexpr u64 HAS_V = 1;
constexpr u64 HAS_H = 2;
constexpr u64 AUTOHIDES = 4;

u64 sv_clip(u64 s) { return base.load64(s + SV_CLIP); }
bool sv_flag(u64 s, u64 f) { return (base.load64(s + SV_FLAGS) & f) != 0; }
void sv_set_flag(u64 s, u64 f, bool on) {
    u64 x = base.load64(s + SV_FLAGS);
    base.store64(s + SV_FLAGS, on ? (x | f) : (x & ~f));
}
public extern "C" u64 quasar_NSScrollView_initWithFrame(u64 s, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(s, cmd, r);
    setf(s, SV_LINE, 10.0);
    setf(s, SV_PAGE, 10.0);
    u64 c = msg.send0(cls(0), msg.get(msg.ALLOC));
    c = quasar_NSClipView_initWithFrame(c, 0, rect(0.0, 0.0, r.size.width, r.size.height));
    base.store64(s + SV_CLIP, c);   // the +1 reference is the scroll view's
    u64 y = msg.send1(s, sel("addSubview:"), c);
    tile(s);
    return s;
}
public extern "C" void quasar_NSScrollView_dealloc(u64 s, u64 cmd) {
    swap_retained(s, SV_CLIP, 0);
    swap_retained(s, SV_V, 0);
    swap_retained(s, SV_H, 0);
    swap_retained(s, SV_HEADER, 0);
    view.quasar_NSView_dealloc(s, cmd);
}
public extern "C" u64 quasar_NSScrollView_contentView(u64 s, u64 cmd) { return sv_clip(s); }
public extern "C" void quasar_NSScrollView_setContentView(u64 s, u64 cmd, u64 c) {
    u64 old = sv_clip(s);
    if (c == old || c == 0) return;
    u64 d = old != 0 ? doc_of(old) : 0;
    if (d != 0) fbase.retain(d);
    if (old != 0) {
        quasar_NSClipView_setDocumentView(old, 0, 0);
        view.quasar_NSView_removeFromSuperview(old, 0);
    }
    swap_retained(s, SV_CLIP, c);
    u64 y = msg.send1(s, sel("addSubview:"), c);
    if (d != 0 && doc_of(c) == 0) quasar_NSClipView_setDocumentView(c, 0, d);
    if (d != 0) fbase.release(d);
    tile(s);
    reflect(s);
}
public extern "C" u64 quasar_NSScrollView_documentView(u64 s, u64 cmd) {
    u64 c = sv_clip(s);
    return c == 0 ? 0 : doc_of(c);
}
public extern "C" void quasar_NSScrollView_setDocumentView(u64 s, u64 cmd, u64 d) {
    u64 c = sv_clip(s);
    if (c != 0) msg.send1(c, sel("setDocumentView:"), d);
}
// A new scroller of the scroll view's (target and action set).
u64 new_scroller(u64 s, bool vert) {
    geometry.Rect r = vert ? rect(0.0, 0.0, SCROLLER_WIDTH, 100.0) : rect(0.0, 0.0, 100.0, SCROLLER_WIDTH);
    u64 sc = msg.send0(cls(1), msg.get(msg.ALLOC));
    sc = quasar_NSScroller_initWithFrame(sc, 0, r);
    return sc;
}
void attach_scroller(u64 s, u64 off, u64 sc) {
    u64 old = base.load64(s + off);
    if (old == sc) return;
    if (old != 0) view.quasar_NSView_removeFromSuperview(old, 0);
    swap_retained(s, off, sc);
    if (sc != 0) {
        u64 x = msg.send1(sc, sel("setTarget:"), s);
        u64 y = msg.send1(sc, sel("setAction:"), sel("_quasarScrollerAction:"));
        u64 z = msg.send1(s, sel("addSubview:"), sc);
    }
}
public extern "C" u8 quasar_NSScrollView_hasVerticalScroller(u64 s, u64 cmd) { return sv_flag(s, HAS_V) ? 1 : 0; }
public extern "C" void quasar_NSScrollView_setHasVerticalScroller(u64 s, u64 cmd, u8 b) {
    sv_set_flag(s, HAS_V, b != 0);
    if (b != 0 && base.load64(s + SV_V) == 0) {
        u64 sc = new_scroller(s, true);
        attach_scroller(s, SV_V, sc);
        fbase.release(sc);
    }
    tile(s);
    reflect(s);
}
public extern "C" u8 quasar_NSScrollView_hasHorizontalScroller(u64 s, u64 cmd) { return sv_flag(s, HAS_H) ? 1 : 0; }
public extern "C" void quasar_NSScrollView_setHasHorizontalScroller(u64 s, u64 cmd, u8 b) {
    sv_set_flag(s, HAS_H, b != 0);
    if (b != 0 && base.load64(s + SV_H) == 0) {
        u64 sc = new_scroller(s, false);
        attach_scroller(s, SV_H, sc);
        fbase.release(sc);
    }
    tile(s);
    reflect(s);
}
public extern "C" u64 quasar_NSScrollView_verticalScroller(u64 s, u64 cmd) { return base.load64(s + SV_V); }
public extern "C" void quasar_NSScrollView_setVerticalScroller(u64 s, u64 cmd, u64 sc) {
    attach_scroller(s, SV_V, sc);
    tile(s);
    reflect(s);
}
public extern "C" u64 quasar_NSScrollView_horizontalScroller(u64 s, u64 cmd) { return base.load64(s + SV_H); }
public extern "C" void quasar_NSScrollView_setHorizontalScroller(u64 s, u64 cmd, u64 sc) {
    attach_scroller(s, SV_H, sc);
    tile(s);
    reflect(s);
}
public extern "C" u8 quasar_NSScrollView_autohidesScrollers(u64 s, u64 cmd) { return sv_flag(s, AUTOHIDES) ? 1 : 0; }
public extern "C" void quasar_NSScrollView_setAutohidesScrollers(u64 s, u64 cmd, u8 b) {
    sv_set_flag(s, AUTOHIDES, b != 0);
    tile(s);
    reflect(s);
}
public extern "C" u64 quasar_NSScrollView_borderType(u64 s, u64 cmd) { return base.load64(s + SV_BORDER); }
public extern "C" void quasar_NSScrollView_setBorderType(u64 s, u64 cmd, u64 t) {
    base.store64(s + SV_BORDER, t <= 3 ? t : 0);
    tile(s);
    view.quasar_NSView_setNeedsDisplay(s, 0, 1);
}
public extern "C" i64 quasar_NSScrollView_scrollerStyle(u64 s, u64 cmd) { return bitcast::<i64>(base.load64(s + SV_STYLE)); }
public extern "C" void quasar_NSScrollView_setScrollerStyle(u64 s, u64 cmd, i64 st) { base.store64(s + SV_STYLE, bitcast::<u64>(st)); }
public extern "C" f64 quasar_NSScrollView_lineScroll(u64 s, u64 cmd) { return getf(s, SV_LINE); }
public extern "C" void quasar_NSScrollView_setLineScroll(u64 s, u64 cmd, f64 d) { setf(s, SV_LINE, d); }
public extern "C" f64 quasar_NSScrollView_pageScroll(u64 s, u64 cmd) { return getf(s, SV_PAGE); }
public extern "C" void quasar_NSScrollView_setPageScroll(u64 s, u64 cmd, f64 d) { setf(s, SV_PAGE, d); }
public extern "C" u8 quasar_NSScrollView_drawsBackground(u64 s, u64 cmd) {
    u64 c = sv_clip(s);
    return c == 0 ? 0 : quasar_NSClipView_drawsBackground(c, 0);
}
public extern "C" void quasar_NSScrollView_setDrawsBackground(u64 s, u64 cmd, u8 b) {
    u64 c = sv_clip(s);
    if (c != 0) quasar_NSClipView_setDrawsBackground(c, 0, b);
}
public extern "C" u64 quasar_NSScrollView_backgroundColor(u64 s, u64 cmd) {
    u64 c = sv_clip(s);
    return c == 0 ? nscolor.system_color(11) : quasar_NSClipView_backgroundColor(c, 0);
}
public extern "C" void quasar_NSScrollView_setBackgroundColor(u64 s, u64 cmd, u64 col) {
    u64 c = sv_clip(s);
    if (c != 0) quasar_NSClipView_setBackgroundColor(c, 0, col);
}
f64 border_width(u64 t) { return t == 0 ? 0.0 : 1.0; }
// The content size for a frame size (the class methods and tile).
public geometry.Size content_for(geometry.Size f, bool h, bool v, u64 border) {
    f64 b = border_width(border);
    f64 w = f.width - 2.0 * b - (v ? SCROLLER_WIDTH : 0.0);
    f64 hh = f.height - 2.0 * b - (h ? SCROLLER_WIDTH : 0.0);
    return geometry.Size{maxf(0.0, w), maxf(0.0, hh)};
}
public extern "C" geometry.Size quasar_NSScrollView_contentSizeForFrameSize(u64 c, u64 cmd, geometry.Size f, u64 hc, u64 vc, u64 border, u64 size, i64 style) {
    return content_for(f, hc != 0, vc != 0, border);
}
public extern "C" geometry.Size quasar_NSScrollView_frameSizeForContentSize(u64 c, u64 cmd, geometry.Size z, u64 hc, u64 vc, u64 border, u64 size, i64 style) {
    f64 b = border_width(border);
    return geometry.Size{z.width + 2.0 * b + (vc != 0 ? SCROLLER_WIDTH : 0.0), z.height + 2.0 * b + (hc != 0 ? SCROLLER_WIDTH : 0.0)};
}
// Which scrollers show: with autohidesScrollers only those whose axis
// does not fit (a shown scroller can make the other axis not fit).
bool shows_v(u64 s, bool hshown, geometry.Size area, geometry.Rect d) {
    if (!sv_flag(s, HAS_V) || base.load64(s + SV_V) == 0) return false;
    if (!sv_flag(s, AUTOHIDES)) return true;
    return d.size.height > area.height - (hshown ? SCROLLER_WIDTH : 0.0);
}
bool shows_h(u64 s, bool vshown, geometry.Size area, geometry.Rect d) {
    if (!sv_flag(s, HAS_H) || base.load64(s + SV_H) == 0) return false;
    if (!sv_flag(s, AUTOHIDES)) return true;
    return d.size.width > area.width - (vshown ? SCROLLER_WIDTH : 0.0);
}
public void tile(u64 s) {
    u64 c = sv_clip(s);
    if (c == 0) return;
    unsafe {
        if (TILING != 0) return;
        TILING = 1;
    }
    geometry.Rect b = view.bounds(s);
    f64 bw = border_width(base.load64(s + SV_BORDER));
    geometry.Rect inner = control.inset(b, bw, bw);
    u64 d = doc_of(c);
    geometry.Rect dr = d != 0 ? view.frame(d) : rect(0.0, 0.0, 0.0, 0.0);
    bool sv = shows_v(s, false, inner.size, dr);
    bool sh = shows_h(s, sv, inner.size, dr);
    sv = shows_v(s, sh, inner.size, dr);
    f64 sw = SCROLLER_WIDTH;
    geometry.Rect cr = rect(inner.origin.x, inner.origin.y + (sh ? sw : 0.0), maxf(0.0, inner.size.width - (sv ? sw : 0.0)),
                            maxf(0.0, inner.size.height - (sh ? sw : 0.0)));
    // A document's header view (a table's) sits above the clip view in a
    // clip view of its own that follows the horizontal position.
    u64 hv = d != 0 && msg.responds(d, sel("headerView")) ? msg.send0(d, sel("headerView")) : 0;
    u64 hc = base.load64(s + SV_HEADER);
    if (hv != 0) {
        if (hc == 0) {
            hc = msg.send0(cls(0), msg.get(msg.ALLOC));
            hc = quasar_NSClipView_initWithFrame(hc, 0, rect(0.0, 0.0, 10.0, 10.0));
            base.store64(s + SV_HEADER, hc);
            u64 y = msg.send1(s, sel("addSubview:"), hc);
        }
        if (doc_of(hc) != hv) quasar_NSClipView_setDocumentView(hc, 0, hv);
        f64 hh = minf(view.frame(hv).size.height, cr.size.height);
        cr.size.height = cr.size.height - hh;
        msg.send_rect(hc, sel("setFrame:"), rect(cr.origin.x, cr.origin.y + cr.size.height, cr.size.width, hh));
    } else if (hc != 0) {
        quasar_NSClipView_setDocumentView(hc, 0, 0);
        view.quasar_NSView_removeFromSuperview(hc, 0);
        swap_retained(s, SV_HEADER, 0);
    }
    msg.send_rect(c, sel("setFrame:"), cr);
    u64 vs = base.load64(s + SV_V);
    if (vs != 0) {
        msg.send_rect(vs, sel("setFrame:"), rect(inner.origin.x + inner.size.width - sw, cr.origin.y, sw, cr.size.height));
        u64 x = msg.send1(vs, sel("setHidden:"), sv ? 0 : 1);
    }
    u64 hs = base.load64(s + SV_H);
    if (hs != 0) {
        msg.send_rect(hs, sel("setFrame:"), rect(inner.origin.x, inner.origin.y, cr.size.width, sw));
        u64 x = msg.send1(hs, sel("setHidden:"), sh ? 0 : 1);
    }
    unsafe { TILING = 0; }
    view.quasar_NSView_setNeedsDisplay(s, 0, 1);
}
public extern "C" void quasar_NSScrollView_tile(u64 s, u64 cmd) { tile(s); }
public extern "C" void quasar_NSScrollView_setFrameSize(u64 s, u64 cmd, geometry.Size z) {
    view.quasar_NSView_setFrameSize(s, cmd, z);
    tile(s);
    reflect(s);
}
// The scrollers' knobs and values for the clip view's position.
public void reflect(u64 s) {
    u64 c = sv_clip(s);
    if (c == 0) return;
    geometry.Rect d = doc_rect(c);
    geometry.Rect b = view.bounds(c);
    u64 hc = base.load64(s + SV_HEADER);
    if (hc != 0 && view.bounds(hc).origin.x != b.origin.x) msg.send_point(hc, sel("setBoundsOrigin:"), geometry.Point{b.origin.x, view.bounds(hc).origin.y});
    u64 vs = base.load64(s + SV_V);
    if (vs != 0) {
        f64 range = d.size.height - b.size.height;
        f64 frac = range > 0.0 ? clampf((b.origin.y - d.origin.y) / range, 0.0, 1.0) : 0.0;
        bool fl = quasar_NSClipView_isFlipped(c, 0) != 0;
        msg.send_double(vs, sel("setKnobProportion:"), d.size.height > 0.0 ? minf(1.0, b.size.height / d.size.height) : 1.0);
        msg.send_double(vs, sel("setDoubleValue:"), fl ? frac : (range > 0.0 ? 1.0 - frac : 0.0));
        u64 x = msg.send1(vs, sel("setEnabled:"), range > 0.0 ? 1 : 0);
    }
    u64 hs = base.load64(s + SV_H);
    if (hs != 0) {
        f64 range = d.size.width - b.size.width;
        f64 frac = range > 0.0 ? clampf((b.origin.x - d.origin.x) / range, 0.0, 1.0) : 0.0;
        msg.send_double(hs, sel("setKnobProportion:"), d.size.width > 0.0 ? minf(1.0, b.size.width / d.size.width) : 1.0);
        msg.send_double(hs, sel("setDoubleValue:"), frac);
        u64 x = msg.send1(hs, sel("setEnabled:"), range > 0.0 ? 1 : 0);
    }
}
public extern "C" void quasar_NSScrollView_reflectScrolledClipView(u64 s, u64 cmd, u64 c) { reflect(s); }
public extern "C" geometry.Size quasar_NSScrollView_contentSize(u64 s, u64 cmd) {
    u64 c = sv_clip(s);
    return c == 0 ? geometry.Size{0.0, 0.0} : view.bounds(c).size;
}
public extern "C" void quasar_NSScrollView_documentVisibleRect(u64 out, u64 s, u64 cmd) {
    u64 c = sv_clip(s);
    geometry.Rect r = c == 0 ? rect(0.0, 0.0, 0.0, 0.0) : visible_of(c);
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}
// Moves the clip view by dx, dy in "visual" terms: dy > 0 moves towards
// the document's top, dx > 0 towards its left; true when it moved.
bool scroll_by(u64 s, f64 dx, f64 dy) {
    u64 c = sv_clip(s);
    if (c == 0 || doc_of(c) == 0) return false;
    geometry.Rect b = view.bounds(c);
    bool fl = quasar_NSClipView_isFlipped(c, 0) != 0;
    geometry.Point p = geometry.Point{b.origin.x - dx, fl ? b.origin.y - dy : b.origin.y + dy};
    scroll_to(c, p);
    geometry.Rect n = view.bounds(c);
    return n.origin.x != b.origin.x || n.origin.y != b.origin.y;
}
// To the top (or bottom) of the document.
void scroll_end(u64 s, bool top) {
    u64 c = sv_clip(s);
    if (c == 0 || doc_of(c) == 0) return;
    geometry.Rect d = doc_rect(c);
    geometry.Rect b = view.bounds(c);
    bool fl = quasar_NSClipView_isFlipped(c, 0) != 0;
    bool low = fl ? top : !top;
    f64 y = low ? d.origin.y : d.origin.y + d.size.height - b.size.height;
    scroll_to(c, geometry.Point{b.origin.x, y});
}
f64 page(u64 s) {
    u64 c = sv_clip(s);
    if (c == 0) return 0.0;
    return maxf(getf(s, SV_LINE), view.bounds(c).size.height - getf(s, SV_PAGE));
}
public extern "C" void quasar_NSScrollView_scrollWheel(u64 s, u64 cmd, u64 e) {
    f64 dx = event.quasar_NSEvent_deltaX(e, 0);
    f64 dy = event.quasar_NSEvent_deltaY(e, 0);
    if (event.quasar_NSEvent_precise(e, 0) == 0) {
        dx = dx * getf(s, SV_LINE);
        dy = dy * getf(s, SV_LINE);
    }
    if (!scroll_by(s, dx, dy)) view.quasar_NSResponder_forward(s, cmd, e);
}
public extern "C" void quasar_NSScrollView_scrollPageUp(u64 s, u64 cmd, u64 sender) { bool b = scroll_by(s, 0.0, page(s)); }
public extern "C" void quasar_NSScrollView_scrollPageDown(u64 s, u64 cmd, u64 sender) { bool b = scroll_by(s, 0.0, 0.0 - page(s)); }
public extern "C" void quasar_NSScrollView_scrollLineUp(u64 s, u64 cmd, u64 sender) { bool b = scroll_by(s, 0.0, getf(s, SV_LINE)); }
public extern "C" void quasar_NSScrollView_scrollLineDown(u64 s, u64 cmd, u64 sender) { bool b = scroll_by(s, 0.0, 0.0 - getf(s, SV_LINE)); }
public extern "C" void quasar_NSScrollView_scrollToBeginning(u64 s, u64 cmd, u64 sender) { scroll_end(s, true); }
public extern "C" void quasar_NSScrollView_scrollToEnd(u64 s, u64 cmd, u64 sender) { scroll_end(s, false); }
public extern "C" void quasar_NSScrollView_keyDown(u64 s, u64 cmd, u64 e) {
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u16 ch = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    if (ch == 0xF72C) quasar_NSScrollView_scrollPageUp(s, 0, 0);
    else if (ch == 0xF72D) quasar_NSScrollView_scrollPageDown(s, 0, 0);
    else if (ch == 0xF729) scroll_end(s, true);
    else if (ch == 0xF72B) scroll_end(s, false);
    else view.quasar_NSResponder_forward(s, cmd, e);
}
// A scroller's action: the knob sets the position, the slot pages.
public extern "C" void quasar_NSScrollView_scrollerAction(u64 s, u64 cmd, u64 sc) {
    u64 c = sv_clip(s);
    if (c == 0 || sc == 0) return;
    u64 part = base.load64(sc + SC_HIT);
    bool vert = sc == base.load64(s + SV_V);
    if (part == PART_KNOB) {
        geometry.Rect d = doc_rect(c);
        geometry.Rect b = view.bounds(c);
        f64 v = getf(sc, SC_VALUE);
        if (vert) {
            bool fl = quasar_NSClipView_isFlipped(c, 0) != 0;
            f64 range = maxf(0.0, d.size.height - b.size.height);
            f64 frac = fl ? v : 1.0 - v;
            scroll_to(c, geometry.Point{b.origin.x, d.origin.y + frac * range});
        } else {
            scroll_to(c, geometry.Point{d.origin.x + v * maxf(0.0, d.size.width - b.size.width), b.origin.y});
        }
        return;
    }
    f64 amount = 0.0;
    if (vert) amount = page(s);
    else amount = maxf(getf(s, SV_LINE), view.bounds(c).size.width - getf(s, SV_PAGE));
    if (part == PART_INC_PAGE) amount = 0.0 - amount;
    bool b = vert ? scroll_by(s, 0.0, amount) : scroll_by(s, amount, 0.0);
}
public extern "C" void quasar_NSScrollView_drawRect(u64 s, u64 cmd, geometry.Rect dirty) {
    if (base.load64(s + SV_BORDER) == 0) return;
    u64 g = control.cg();
    if (g == 0) return;
    geometry.Rect b = view.bounds(s);
    control.stroke(g, control.P_BORDER);
    bitmap.quasar_CGContextSetLineWidth(g, 1.0);
    bitmap.quasar_CGContextStrokeRect(g, control.inset(b, 0.5, 0.5));
}

// ---- NSView's scrolling ------------------------------------------------------------------------

public extern "C" u64 quasar_NSView_enclosingScrollView(u64 v, u64 cmd) {
    u64 x = view.superview(v);
    u32 guard = 0;
    while (x != 0 && guard < 1000) {
        if (is_a(x, 2)) return x;
        x = view.superview(x);
        guard++;
    }
    return 0;
}
// The nearest clip view above v.
u64 enclosing_clip(u64 v) {
    u64 x = view.superview(v);
    u32 guard = 0;
    while (x != 0 && guard < 1000) {
        if (is_a(x, 0)) return x;
        x = view.superview(x);
        guard++;
    }
    return 0;
}
public extern "C" void quasar_NSView_scrollPoint(u64 v, u64 cmd, geometry.Point p) {
    u64 c = enclosing_clip(v);
    if (c == 0) return;
    geometry.Rect r = view.map_rect(rect(p.x, p.y, 0.0, 0.0), view.between(v, c));
    // The point is the visible rectangle's origin (its top left in a
    // flipped document, bottom left otherwise).
    scroll_to(c, r.origin);
}
// Scrolls the least distance that shows r (as much as fits); YES when it
// scrolled.
public extern "C" u8 quasar_NSView_scrollRectToVisible(u64 v, u64 cmd, geometry.Rect r) {
    u64 c = enclosing_clip(v);
    if (c == 0) return 0;
    geometry.Rect t = view.map_rect(r, view.between(v, c));
    geometry.Rect b = view.bounds(c);
    f64 x = b.origin.x;
    f64 y = b.origin.y;
    if (t.origin.x + t.size.width > x + b.size.width) x = t.origin.x + t.size.width - b.size.width;
    if (t.origin.x < x) x = t.origin.x;
    if (t.origin.y + t.size.height > y + b.size.height) y = t.origin.y + t.size.height - b.size.height;
    if (t.origin.y < y) y = t.origin.y;
    if (x == b.origin.x && y == b.origin.y) return 0;
    scroll_to(c, geometry.Point{x, y});
    geometry.Rect n = view.bounds(c);
    return n.origin.x != b.origin.x || n.origin.y != b.origin.y ? 1 : 0;
}

// ---- exports and installation -----------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES + NSTRINGS;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSClipView";
        case 1: return "_OBJC_CLASS_$_NSScroller";
        case 2: return "_OBJC_CLASS_$_NSScrollView";
        case 3: return "_OBJC_METACLASS_$_NSClipView";
        case 4: return "_OBJC_METACLASS_$_NSScroller";
        case 5: return "_OBJC_METACLASS_$_NSScrollView";
        case 6: return "_NSViewFrameDidChangeNotification";
        case 7: return "_NSViewBoundsDidChangeNotification";
        default: return "";
    }
}
public u64 address(u32 i) {
    if (i < NCLASSES) return cls(i);
    if (i < 2 * NCLASSES) {
        u64 c = cls(i - NCLASSES);
        return c == 0 ? 0 : classes.isa(c);
    }
    if (i < COUNT) {
        u32 k = i - 2 * NCLASSES;
        u64 s = str_at(k);
        unsafe {
            CELLS[usize(k)] = s;
            return u64(addr(&CELLS[usize(k)]));
        }
    }
    return 0;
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
void getset(u64 c, str get, str set, str gt, str st, u64 g, u64 s) {
    fbase.im(c, get, gt, g);
    fbase.im(c, set, st, s);
}
public void install() {
    u64 nv = view.view_class();
    u64 cv = fbase.define("NSClipView", nv, 0, CLIP_SIZE);
    u64 sc = fbase.define("NSScroller", control.cls(control.C_CONTROL), 0, SCROLLER_SIZE);
    u64 sv = fbase.define("NSScrollView", nv, 0, SCROLL_VIEW_SIZE);
    unsafe {
        CLS[0] = cv;
        CLS[1] = sc;
        CLS[2] = sv;
    }
    view.set_change_hook(base.fn_addr(quasar_scroll_changed));

    // NSView.
    getset(nv, "postsFrameChangedNotifications", "setPostsFrameChangedNotifications:", "c16@0:8", "v20@0:8c16",
           base.fn_addr(quasar_NSView_postsFrameChanged), base.fn_addr(quasar_NSView_setPostsFrameChanged));
    getset(nv, "postsBoundsChangedNotifications", "setPostsBoundsChangedNotifications:", "c16@0:8", "v20@0:8c16",
           base.fn_addr(quasar_NSView_postsBoundsChanged), base.fn_addr(quasar_NSView_setPostsBoundsChanged));
    fbase.im(nv, "enclosingScrollView", "@16@0:8", base.fn_addr(quasar_NSView_enclosingScrollView));
    fbase.im(nv, "scrollPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSView_scrollPoint));
    fbase.im(nv, "scrollRectToVisible:", "c48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_scrollRectToVisible));

    // NSClipView.
    fbase.im(cv, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSClipView_initWithFrame));
    fbase.im(cv, "dealloc", "v16@0:8", base.fn_addr(quasar_NSClipView_dealloc));
    getset(cv, "documentView", "setDocumentView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSClipView_documentView), base.fn_addr(quasar_NSClipView_setDocumentView));
    fbase.im(cv, "documentRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSClipView_documentRect));
    fbase.im(cv, "documentVisibleRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSClipView_documentVisibleRect));
    fbase.im(cv, "constrainBoundsRect:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSClipView_constrainBoundsRect));
    fbase.im(cv, "scrollToPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSClipView_scrollToPoint));
    fbase.im(cv, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSClipView_isFlipped));
    getset(cv, "drawsBackground", "setDrawsBackground:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSClipView_drawsBackground), base.fn_addr(quasar_NSClipView_setDrawsBackground));
    getset(cv, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSClipView_backgroundColor), base.fn_addr(quasar_NSClipView_setBackgroundColor));
    getset(cv, "copiesOnScroll", "setCopiesOnScroll:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSClipView_copiesOnScroll), base.fn_addr(quasar_NSClipView_setCopiesOnScroll));
    fbase.im(cv, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSClipView_drawRect));

    // NSScroller.
    fbase.cm(sc, "scrollerWidthForControlSize:scrollerStyle:", "d32@0:8Q16q24", base.fn_addr(quasar_NSScroller_width));
    fbase.cm(sc, "preferredScrollerStyle", "q16@0:8", base.fn_addr(quasar_NSScroller_preferredStyle));
    fbase.im(sc, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSScroller_initWithFrame));
    getset(sc, "knobProportion", "setKnobProportion:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSScroller_knobProportion), base.fn_addr(quasar_NSScroller_setKnobProportion));
    getset(sc, "doubleValue", "setDoubleValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSScroller_doubleValue), base.fn_addr(quasar_NSScroller_setDoubleValue));
    fbase.im(sc, "floatValue", "f16@0:8", base.fn_addr(quasar_NSScroller_floatValue));
    fbase.im(sc, "hitPart", "Q16@0:8", base.fn_addr(quasar_NSScroller_hitPart));
    getset(sc, "scrollerStyle", "setScrollerStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSScroller_scrollerStyle), base.fn_addr(quasar_NSScroller_setScrollerStyle));
    getset(sc, "controlSize", "setControlSize:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSScroller_controlSize), base.fn_addr(quasar_NSScroller_setControlSize));
    fbase.im(sc, "usableParts", "Q16@0:8", base.fn_addr(quasar_NSScroller_usableParts));
    fbase.im(sc, "rectForPart:", "{CGRect={CGPoint=dd}{CGSize=dd}}24@0:8Q16", base.fn_addr(quasar_NSScroller_rectForPart));
    fbase.im(sc, "testPart:", "Q32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSScroller_testPart));
    fbase.im(sc, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSScroller_mouseDown));
    fbase.im(sc, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSScroller_drawRect));

    // NSScrollView.
    fbase.cm(sv, "contentSizeForFrameSize:horizontalScrollerClass:verticalScrollerClass:borderType:controlSize:scrollerStyle:",
             "{CGSize=dd}72@0:8{CGSize=dd}16#32#40Q48Q56q64", base.fn_addr(quasar_NSScrollView_contentSizeForFrameSize));
    fbase.cm(sv, "frameSizeForContentSize:horizontalScrollerClass:verticalScrollerClass:borderType:controlSize:scrollerStyle:",
             "{CGSize=dd}72@0:8{CGSize=dd}16#32#40Q48Q56q64", base.fn_addr(quasar_NSScrollView_frameSizeForContentSize));
    fbase.im(sv, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSScrollView_initWithFrame));
    fbase.im(sv, "dealloc", "v16@0:8", base.fn_addr(quasar_NSScrollView_dealloc));
    getset(sv, "contentView", "setContentView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_contentView), base.fn_addr(quasar_NSScrollView_setContentView));
    getset(sv, "documentView", "setDocumentView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_documentView), base.fn_addr(quasar_NSScrollView_setDocumentView));
    getset(sv, "hasVerticalScroller", "setHasVerticalScroller:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSScrollView_hasVerticalScroller), base.fn_addr(quasar_NSScrollView_setHasVerticalScroller));
    getset(sv, "hasHorizontalScroller", "setHasHorizontalScroller:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSScrollView_hasHorizontalScroller), base.fn_addr(quasar_NSScrollView_setHasHorizontalScroller));
    getset(sv, "verticalScroller", "setVerticalScroller:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_verticalScroller), base.fn_addr(quasar_NSScrollView_setVerticalScroller));
    getset(sv, "horizontalScroller", "setHorizontalScroller:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_horizontalScroller), base.fn_addr(quasar_NSScrollView_setHorizontalScroller));
    getset(sv, "autohidesScrollers", "setAutohidesScrollers:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSScrollView_autohidesScrollers), base.fn_addr(quasar_NSScrollView_setAutohidesScrollers));
    getset(sv, "borderType", "setBorderType:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSScrollView_borderType), base.fn_addr(quasar_NSScrollView_setBorderType));
    getset(sv, "scrollerStyle", "setScrollerStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSScrollView_scrollerStyle), base.fn_addr(quasar_NSScrollView_setScrollerStyle));
    getset(sv, "lineScroll", "setLineScroll:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSScrollView_lineScroll), base.fn_addr(quasar_NSScrollView_setLineScroll));
    getset(sv, "verticalLineScroll", "setVerticalLineScroll:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSScrollView_lineScroll), base.fn_addr(quasar_NSScrollView_setLineScroll));
    getset(sv, "pageScroll", "setPageScroll:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSScrollView_pageScroll), base.fn_addr(quasar_NSScrollView_setPageScroll));
    getset(sv, "verticalPageScroll", "setVerticalPageScroll:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSScrollView_pageScroll), base.fn_addr(quasar_NSScrollView_setPageScroll));
    getset(sv, "drawsBackground", "setDrawsBackground:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSScrollView_drawsBackground), base.fn_addr(quasar_NSScrollView_setDrawsBackground));
    getset(sv, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_backgroundColor), base.fn_addr(quasar_NSScrollView_setBackgroundColor));
    fbase.im(sv, "contentSize", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSScrollView_contentSize));
    fbase.im(sv, "documentVisibleRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSScrollView_documentVisibleRect));
    fbase.im(sv, "tile", "v16@0:8", base.fn_addr(quasar_NSScrollView_tile));
    fbase.im(sv, "reflectScrolledClipView:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_reflectScrolledClipView));
    fbase.im(sv, "setFrameSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSScrollView_setFrameSize));
    fbase.im(sv, "scrollWheel:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollWheel));
    fbase.im(sv, "keyDown:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_keyDown));
    fbase.im(sv, "scrollPageUp:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollPageUp));
    fbase.im(sv, "scrollPageDown:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollPageDown));
    fbase.im(sv, "pageUp:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollPageUp));
    fbase.im(sv, "pageDown:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollPageDown));
    fbase.im(sv, "scrollLineUp:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollLineUp));
    fbase.im(sv, "scrollLineDown:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollLineDown));
    fbase.im(sv, "scrollToBeginningOfDocument:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollToBeginning));
    fbase.im(sv, "scrollToEndOfDocument:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollToEnd));
    fbase.im(sv, "_quasarScrollerAction:", "v24@0:8@16", base.fn_addr(quasar_NSScrollView_scrollerAction));
    fbase.im(sv, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSScrollView_drawRect));
}
