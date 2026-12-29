// emulator.cocoa.container: NSStackView, NSSplitView, NSTabView and
// NSTabViewItem (docs/FRAMEWORKS.md §7g, docs/APPKIT.md A7), from AppKit's
// documentation.
//
// A stack view arranges its arranged subviews in a row (horizontal) or a
// column (vertical, top to bottom) with Auto Layout (cocoa/layout.nc): it
// makes the arranged views' constraints itself, installed on the stack
// view, and remakes them before a layout when its arranged views, their
// visibility or its settings changed. An arranged subview is a subview
// with translatesAutoresizingMaskIntoConstraints NO. Along the stack's
// axis the views follow each other spacing apart (or the custom spacing
// set after a view) inside the edge insets; the distribution says how the
// length is shared:
//   GravityAreas (-1, the default): the views keep their sizes and are
//     packed at the leading (left or top) edge; the stack hugs them at its
//     hugging priority (Quasar's default 249, below the views' default
//     content hugging, so that with room to spare the space is left at
//     the end rather than given to a view). Quasar has one gravity area
//     (views cannot be put in the centre or trailing areas).
//   Fill (0): the views fill the stack; the one with the lowest content
//     hugging priority grows (its compression resistance: shrinks).
//   FillEqually (1): they fill it with equal sizes.
//   FillProportionally (2): they fill it with sizes in proportion to their
//     intrinsic sizes (views without one: as Fill).
//   EqualSpacing (3): the views keep their sizes; the gaps between them
//     are equal (at least spacing).
//   EqualCentering (4): their centres are equally far apart (gaps at
//     least spacing).
// Across the axis each view stays inside the insets and is aligned by the
// alignment: top, bottom, centerY (NSLayoutAttributeCenterY, the
// default), firstBaseline or lastBaseline (A12b: each view's baseline on
// the first's) in a row; leading, trailing, left, right or centerX (the
// default) in a column; any other value aligns nothing. Setting the
// orientation turns a centre alignment into the other axis's centre. The
// stack is as wide (or high) across as its widest view plus the insets, at
// its hugging priority for that axis. Hidden arranged views take no place
// while detachesHiddenViews (YES by default) and keep their frames.
// removeArrangedSubview: leaves the view a subview (with no constraints
// from the stack); removing an arranged view from its superview takes it
// out of the arranged views too.
//
// A split view (flipped, as AppKit's) shows its subviews side by side
// (vertical, dividers upright) or one above another, with dividers
// (dividerThickness: 9 points for the thick and pane splitter styles, 1
// for the thin one) between them. adjustSubviews fits them to the split
// view keeping their sizes in proportion (subviews added or removed are
// fitted so before the split view is next laid out or drawn); a resize
// goes to the delegate's
// splitView:resizeSubviewsWithOldSize:, or shares the change among the
// subviews the delegate's splitView:shouldAdjustSizeOfSubview: allows (in
// proportion), or adjustSubviews. setPosition:ofDividerAtIndex: moves a
// divider (between the two subviews' outer edges; it does not ask the
// delegate). Dragging a divider asks the delegate's
// splitView:constrainMinCoordinate:ofSubviewAt:,
// splitView:constrainMaxCoordinate:ofSubviewAt: and
// splitView:constrainSplitPosition:ofSubviewAt:; dragged more than half way
// past a limit towards a subview the delegate's
// splitView:canCollapseSubview: allows, the subview collapses (it is
// hidden, size 0; isSubviewCollapsed:); moving its divider back expands
// it. NSSplitViewWillResizeSubviewsNotification and
// NSSplitViewDidResizeSubviewsNotification are posted around each change
// (no user info) and sent to the delegate. The dividers have the resize
// cursors. A subview's divider is drawn by drawDividerInRect:.
//
// A tab view shows the view of its selected tab view item in its content
// rectangle. Its tabs (top tabs bezel type) are a row of buttons centred on
// its top edge; the no-tabs types show only the border (bezel, line, or
// none). Selecting asks the delegate's tabView:shouldSelectTabViewItem:,
// then sends tabView:willSelectTabViewItem:, swaps the views and sends
// tabView:didSelectTabViewItem:. Adding the first item selects it without
// the delegate; removing the selected item selects the item that takes its
// place (or the new last one). tabViewDidChangeNumberOfTabViewItems: is
// sent after items are added or removed. A click on a tab selects it.
//
// The look is the QuasarOS look (AD-6). Not done: NSStackView gravity
// areas other than the leading one, its delegate, visibility priorities
// and clipping resistance; NSSplitView's holding priorities,
// arrangesAllSubviews NO, autosaving and divider double-clicks;
// NSSplitViewController and NSTabViewController; tabs on the left, right
// or bottom; tab keyboard navigation; tab images and truncation.
@mode(controlled) module emulator.cocoa.container;
import emulator.cocoa.application;
import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.layout;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

// 0 NSStackView, 1 NSSplitView, 2 NSTabView, 3 NSTabViewItem.
constexpr u32 NCLASSES = 4;
static u64[4] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }

u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
i64 geti(u64 o, u64 off) { return bitcast::<i64>(base.load64(o + off)); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
f64 maxf(f64 a, f64 b) { return a > b ? a : b; }
f64 minf(f64 a, f64 b) { return a < b ? a : b; }
bool yes(u64 r) { return (r & 0xff) != 0; }
bool is_a(u64 o, u32 k) { return o != 0 && cls(k) != 0 && fbase.kind_of(o, cls(k)); }
u64 new_of(u32 c) { return msg.send0(msg.send0(fbase.cls(c), msg.get(msg.ALLOC)), msg.get(msg.INIT)); }
u64 count_of(u64 a) { return a == 0 ? 0 : msg.send0(a, msg.get(msg.COUNT)); }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }
constexpr u64 NOT_FOUND = 0x7fffffffffffffff;
u64 index_in(u64 a, u64 o) {
    for (u64 i = 0; i < count_of(a); i++) {
        if (at(a, i) == o) return i;
    }
    return NOT_FOUND;
}
void swap_retained(u64 o, u64 off, u64 v) {
    u64 old = base.load64(o + off);
    if (old == v) return;
    if (v != 0) fbase.retain(v);
    base.store64(o + off, v);
    if (old != 0) fbase.release(old);
}
geometry.Point local(u64 v, u64 e) { return view.quasar_NSView_convertPointFromView(v, 0, event.location(e), 0); }
bool inside(geometry.Rect r, geometry.Point p) {
    return p.x >= r.origin.x && p.x < r.origin.x + r.size.width && p.y >= r.origin.y && p.y < r.origin.y + r.size.height;
}

// Messages with a double among their arguments or result.
extern "C" f64 quasar_container_stub_odi(u64 o, u64 s, u64 a, f64 d, u64 i) { return 0.0; }
extern "C" void quasar_container_stub_os(u64 o, u64 s, u64 a, geometry.Size z) {}
f64 send_odi(u64 o, u64 s, u64 a, f64 d, u64 i) {
    if (o == 0) return d;
    @callconv(c) f64 fn(u64, u64, u64, f64, u64) f = quasar_container_stub_odi;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, a, d, i);
    }
}
void send_os(u64 o, u64 s, u64 a, geometry.Size z) {
    if (o == 0) return;
    @callconv(c) void fn(u64, u64, u64, geometry.Size) f = quasar_container_stub_os;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        f(o, s, a, z);
    }
}

// ---- the notifications ---------------------------------------------------------------------------

constexpr u32 NSTRINGS = 2;
str<'static> string_value_of(u32 i) {
    if (i == 0) return "NSSplitViewWillResizeSubviewsNotification";
    return "NSSplitViewDidResizeSubviewsNotification";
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

// ---- NSStackView ---------------------------------------------------------------------------------
//
// After NSView: +0 the arranged views (an NSMutableArray), +8 the
// orientation (0 horizontal, 1 vertical), +16 the alignment, +24 the
// spacing, +32 the distribution, +40 the edge insets (top, left, bottom,
// right), +72 1 when hidden views are not detached, +80 the constraints
// the stack made (an NSMutableArray), +88 1 when they are to be remade,
// +96 / +104 the hugging priorities (horizontal, vertical).
constexpr u64 ST_ARRANGED = 240;
constexpr u64 ST_ORIENT = 248;
constexpr u64 ST_ALIGN = 256;
constexpr u64 ST_SPACING = 264;
constexpr u64 ST_DIST = 272;
constexpr u64 ST_INSETS = 280;
constexpr u64 ST_KEEP_HIDDEN = 312;
constexpr u64 ST_MADE = 320;
constexpr u64 ST_DIRTY = 328;
constexpr u64 ST_HUG = 336;
constexpr u32 STACK_SIZE = 352;

public constexpr i64 GRAVITY = -1;
public constexpr i64 FILL = 0;
public constexpr i64 FILL_EQUALLY = 1;
public constexpr i64 FILL_PROPORTIONALLY = 2;
public constexpr i64 EQUAL_SPACING = 3;
public constexpr i64 EQUAL_CENTERING = 4;
constexpr f64 USE_DEFAULT = 3.4028234663852886e38;   // NSStackViewSpacingUseDefault (FLT_MAX)

public extern "C" u64 quasar_NSStackView_initWithFrame(u64 s, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(s, cmd, r);
    base.store64(s + ST_ARRANGED, new_of(fbase.NSMUTABLEARRAY));
    base.store64(s + ST_MADE, new_of(fbase.NSMUTABLEARRAY));
    base.store64(s + ST_ALIGN, bitcast::<u64>(layout.CENTER_Y));
    setf(s, ST_SPACING, 8.0);
    base.store64(s + ST_DIST, bitcast::<u64>(GRAVITY));
    setf(s, ST_HUG, 249.0);
    setf(s, ST_HUG + 8, 249.0);
    base.store64(s + ST_DIRTY, 1);
    return s;
}
public extern "C" void quasar_NSStackView_dealloc(u64 s, u64 cmd) {
    u64 made = base.load64(s + ST_MADE);
    if (made != 0) {
        for (u64 i = 0; i < count_of(made); i++) layout.remove_constraint(at(made, i));
        fbase.release(made);
    }
    if (base.load64(s + ST_ARRANGED) != 0) fbase.release(base.load64(s + ST_ARRANGED));
    view.quasar_NSView_dealloc(s, cmd);
}
// The stack's constraints are to be remade before the next layout.
void stack_dirty(u64 s) {
    base.store64(s + ST_DIRTY, 1);
    layout.mark(s);
}
public extern "C" u64 quasar_NSStackView_stackViewWithViews(u64 c, u64 cmd, u64 list) {
    u64 s = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    for (u64 i = 0; i < count_of(list); i++) quasar_NSStackView_addArrangedSubview(s, 0, at(list, i));
    return fbase.ar(s);
}
public extern "C" u64 quasar_NSStackView_arrangedSubviews(u64 s, u64 cmd) {
    return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), base.load64(s + ST_ARRANGED));
}
public extern "C" void quasar_NSStackView_insertArrangedSubview(u64 s, u64 cmd, u64 v, i64 i) {
    u64 a = base.load64(s + ST_ARRANGED);
    if (v == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSStackView insertArrangedSubview:atIndex:]: the view is nil");
    if (i < 0 || u64(i) > count_of(a)) fbase.raise(fbase.RANGE, "-[NSStackView insertArrangedSubview:atIndex:]: index beyond the arranged subviews");
    fbase.retain(v);
    u64 k = index_in(a, v);
    u64 at_i = u64(i);
    if (k != NOT_FOUND) {
        u64 x = msg.send1(a, sel("removeObjectAtIndex:"), k);
        if (k < at_i) at_i = at_i - 1;
    }
    if (view.superview(v) != s) msg.send1(s, sel("addSubview:"), v);
    msg.send1(v, sel("setTranslatesAutoresizingMaskIntoConstraints:"), 0);
    u64 y = msg.send2(a, msg.get(msg.INSERT_OBJECT_AT_INDEX), v, at_i);
    fbase.release(v);
    stack_dirty(s);
}
public extern "C" void quasar_NSStackView_addArrangedSubview(u64 s, u64 cmd, u64 v) {
    if (v == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSStackView addArrangedSubview:]: the view is nil");
    u64 a = base.load64(s + ST_ARRANGED);
    u64 n = count_of(a);
    if (index_in(a, v) != NOT_FOUND) n = n - 1;
    quasar_NSStackView_insertArrangedSubview(s, 0, v, i64(n));
}
void forget(u64 s, u64 v) {
    u64 a = base.load64(s + ST_ARRANGED);
    u64 k = index_in(a, v);
    if (k == NOT_FOUND) return;
    // Its constraints from the stack go with it.
    u64 made = base.load64(s + ST_MADE);
    for (u64 i = 0; i < count_of(made); i++) layout.remove_constraint(at(made, i));
    u64 x = msg.send0(made, sel("removeAllObjects"));
    x = msg.send1(a, sel("removeObjectAtIndex:"), k);
    stack_dirty(s);
}
public extern "C" void quasar_NSStackView_removeArrangedSubview(u64 s, u64 cmd, u64 v) { forget(s, v); }
public extern "C" i64 quasar_NSStackView_orientation(u64 s, u64 cmd) { return geti(s, ST_ORIENT); }
public extern "C" void quasar_NSStackView_setOrientation(u64 s, u64 cmd, i64 o) {
    i64 v = o != 0 ? 1 : 0;
    if (v == geti(s, ST_ORIENT)) return;
    base.store64(s + ST_ORIENT, u64(v));
    i64 al = geti(s, ST_ALIGN);
    if (v == 1 && al == layout.CENTER_Y) base.store64(s + ST_ALIGN, bitcast::<u64>(layout.CENTER_X));
    if (v == 0 && al == layout.CENTER_X) base.store64(s + ST_ALIGN, bitcast::<u64>(layout.CENTER_Y));
    stack_dirty(s);
}
public extern "C" i64 quasar_NSStackView_alignment(u64 s, u64 cmd) { return geti(s, ST_ALIGN); }
public extern "C" void quasar_NSStackView_setAlignment(u64 s, u64 cmd, i64 a) {
    base.store64(s + ST_ALIGN, bitcast::<u64>(a));
    stack_dirty(s);
}
public extern "C" f64 quasar_NSStackView_spacing(u64 s, u64 cmd) { return getf(s, ST_SPACING); }
public extern "C" void quasar_NSStackView_setSpacing(u64 s, u64 cmd, f64 d) {
    setf(s, ST_SPACING, d);
    stack_dirty(s);
}
public extern "C" i64 quasar_NSStackView_distribution(u64 s, u64 cmd) { return geti(s, ST_DIST); }
public extern "C" void quasar_NSStackView_setDistribution(u64 s, u64 cmd, i64 d) {
    if (d < GRAVITY || d > EQUAL_CENTERING) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSStackView setDistribution:]: unknown distribution");
    base.store64(s + ST_DIST, bitcast::<u64>(d));
    stack_dirty(s);
}
// NSEdgeInsets {top, left, bottom, right}: four doubles, laid out as a rect.
public extern "C" geometry.Rect quasar_NSStackView_edgeInsets(u64 s, u64 cmd) {
    return rect(getf(s, ST_INSETS), getf(s, ST_INSETS + 8), getf(s, ST_INSETS + 16), getf(s, ST_INSETS + 24));
}
public extern "C" void quasar_NSStackView_setEdgeInsets(u64 s, u64 cmd, geometry.Rect e) {
    setf(s, ST_INSETS, e.origin.x);
    setf(s, ST_INSETS + 8, e.origin.y);
    setf(s, ST_INSETS + 16, e.size.width);
    setf(s, ST_INSETS + 24, e.size.height);
    stack_dirty(s);
}
public extern "C" u8 quasar_NSStackView_detachesHiddenViews(u64 s, u64 cmd) { return base.load64(s + ST_KEEP_HIDDEN) == 0 ? 1 : 0; }
public extern "C" void quasar_NSStackView_setDetachesHiddenViews(u64 s, u64 cmd, u8 b) {
    base.store64(s + ST_KEEP_HIDDEN, b == 0 ? 1 : 0);
    stack_dirty(s);
}
public extern "C" f32 quasar_NSStackView_huggingPriority(u64 s, u64 cmd, i64 o) { return f32(getf(s, ST_HUG + (o != 0 ? 8 : 0))); }
public extern "C" void quasar_NSStackView_setHuggingPriority(u64 s, u64 cmd, f32 p, i64 o) {
    setf(s, ST_HUG + (o != 0 ? 8 : 0), f64(p));
    stack_dirty(s);
}
// Custom spacing: an NSNumber associated with the view (per stack view).
static u8 SPACING_KEY = 0;
u64 spacing_key() { unsafe { return u64(addr(&SPACING_KEY)); } }
public extern "C" void quasar_NSStackView_setCustomSpacing(u64 s, u64 cmd, f64 d, u64 v) {
    if (v == 0 || index_in(base.load64(s + ST_ARRANGED), v) == NOT_FOUND) return;
    u64 n = 0;
    if (d != USE_DEFAULT) n = msg.send1(fbase.cls(fbase.NSNUMBER), sel("numberWithDouble:"), 0);
    if (n != 0) {
        // numberWithDouble: takes its double in a register of its own.
        @callconv(c) u64 fn(u64, u64, f64) f = quasar_container_stub_num;
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(fbase.cls(fbase.NSNUMBER), sel("numberWithDouble:"));
            n = f(fbase.cls(fbase.NSNUMBER), sel("numberWithDouble:"), d);
        }
    }
    arc.quasar_objc_setAssociatedObject(v, spacing_key(), n, 1);
    stack_dirty(s);
}
extern "C" u64 quasar_container_stub_num(u64 c, u64 s, f64 d) { return 0; }
f64 custom_after(u64 v) {
    u64 n = arc.quasar_objc_getAssociatedObject(v, spacing_key());
    if (n == 0) return USE_DEFAULT;
    return msg.send_ret_double(n, sel("doubleValue"));
}
public extern "C" f64 quasar_NSStackView_customSpacingAfterView(u64 s, u64 cmd, u64 v) { return custom_after(v); }

// The arranged views that take a place.
u64 placed(u64 s) {
    u64 a = base.load64(s + ST_ARRANGED);
    u64 out = fbase.ar(new_of(fbase.NSMUTABLEARRAY));
    bool keep = base.load64(s + ST_KEEP_HIDDEN) != 0;
    for (u64 i = 0; i < count_of(a); i++) {
        u64 v = at(a, i);
        if (view.superview(v) != s) continue;
        if (!keep && view.hidden(v)) continue;
        u64 x = msg.send1(out, msg.get(msg.ADD_OBJECT), v);
    }
    return out;
}
void add_made(u64 s, u64 c) {
    layout.install_constraint(s, c);
    u64 x = msg.send1(base.load64(s + ST_MADE), msg.get(msg.ADD_OBJECT), c);
}
// first.a REL second.b + k at p.
void made(u64 s, u64 a, i64 aa, i64 rel, u64 b, i64 ba, f64 k, f64 p) { add_made(s, layout.make(a, aa, rel, b, ba, 1.0, k, p)); }
// Remakes the stack's constraints.
void rebuild(u64 s) {
    base.store64(s + ST_DIRTY, 0);
    u64 old = base.load64(s + ST_MADE);
    for (u64 i = 0; i < count_of(old); i++) layout.remove_constraint(at(old, i));
    u64 x = msg.send0(old, sel("removeAllObjects"));
    u64 views = placed(s);
    u64 n = count_of(views);
    bool vert = geti(s, ST_ORIENT) != 0;
    i64 lead = vert ? layout.TOP : layout.LEFT;
    i64 trail = vert ? layout.BOTTOM : layout.RIGHT;
    i64 size = vert ? layout.HEIGHT : layout.WIDTH;
    i64 centre = vert ? layout.CENTER_Y : layout.CENTER_X;
    i64 xlead = vert ? layout.LEFT : layout.TOP;
    i64 xtrail = vert ? layout.RIGHT : layout.BOTTOM;
    i64 xcentre = vert ? layout.CENTER_X : layout.CENTER_Y;
    i64 xsize = vert ? layout.WIDTH : layout.HEIGHT;
    f64 in_lead = vert ? getf(s, ST_INSETS) : getf(s, ST_INSETS + 8);
    f64 in_trail = vert ? getf(s, ST_INSETS + 16) : getf(s, ST_INSETS + 24);
    f64 in_xlead = vert ? getf(s, ST_INSETS + 8) : getf(s, ST_INSETS);
    f64 in_xtrail = vert ? getf(s, ST_INSETS + 24) : getf(s, ST_INSETS + 16);
    f64 hug = getf(s, ST_HUG + (vert ? 8 : 0));
    f64 xhug = getf(s, ST_HUG + (vert ? 0 : 8));
    i64 dist = geti(s, ST_DIST);
    if (n == 0) {
        // An empty stack is as small as its insets allow.
        add_made(s, layout.make(s, size, layout.EQUAL, 0, 0, 1.0, in_lead + in_trail, hug));
        add_made(s, layout.make(s, xsize, layout.EQUAL, 0, 0, 1.0, in_xlead + in_xtrail, xhug));
        return;
    }
    f64 req = 1000.0;
    // Along the axis.
    made(s, at(views, 0), lead, layout.EQUAL, s, lead, in_lead, req);
    for (u64 i = 0; i + 1 < n; i++) {
        u64 a = at(views, i);
        u64 b = at(views, i + 1);
        f64 gap = custom_after(a);
        if (gap == USE_DEFAULT) gap = getf(s, ST_SPACING);
        if (dist == EQUAL_SPACING || dist == EQUAL_CENTERING) made(s, b, lead, layout.GREATER, a, trail, gap, req);
        else made(s, b, lead, layout.EQUAL, a, trail, gap, req);
    }
    u64 last = at(views, n - 1);
    if (dist == GRAVITY) {
        made(s, last, trail, layout.LESS, s, trail, 0.0 - in_trail, req);
        made(s, last, trail, layout.EQUAL, s, trail, 0.0 - in_trail, hug);
    } else {
        made(s, last, trail, layout.EQUAL, s, trail, 0.0 - in_trail, req);
    }
    if (dist == FILL_EQUALLY) {
        for (u64 i = 1; i < n; i++) made(s, at(views, i), size, layout.EQUAL, at(views, 0), size, 0.0, req);
    } else if (dist == FILL_PROPORTIONALLY) {
        // Sizes in proportion to the intrinsic sizes (of the views with one).
        u64 base_view = 0;
        f64 base_size = 0.0;
        for (u64 i = 0; i < n; i++) {
            u64 v = at(views, i);
            geometry.Size z = msg.send_ret_size(v, sel("intrinsicContentSize"));
            f64 m = vert ? z.height : z.width;
            if (m <= 0.0) continue;
            if (base_view == 0) {
                base_view = v;
                base_size = m;
            } else {
                add_made(s, layout.make(v, size, layout.EQUAL, base_view, size, m / base_size, 0.0, req));
            }
        }
    } else if (dist == EQUAL_SPACING) {
        for (u64 i = 0; i + 2 < n; i++) {
            // (b.lead - a.trail) - (c.lead - b.trail) = 0
            u64 a = at(views, i);
            u64 b = at(views, i + 1);
            u64 c = at(views, i + 2);
            u64 k = layout.make(b, lead, layout.EQUAL, a, trail, 1.0, 0.0, req);
            layout.add_term(k, c, lead, -1.0);
            layout.add_term(k, b, trail, 1.0);
            add_made(s, k);
        }
    } else if (dist == EQUAL_CENTERING) {
        for (u64 i = 0; i + 2 < n; i++) {
            // 2 b.centre - a.centre - c.centre = 0
            u64 a = at(views, i);
            u64 b = at(views, i + 1);
            u64 c = at(views, i + 2);
            u64 k = layout.make(b, centre, layout.EQUAL, a, centre, 1.0, 0.0, req);
            layout.add_term(k, b, centre, 1.0);
            layout.add_term(k, c, centre, -1.0);
            add_made(s, k);
        }
    }
    // Across the axis.
    i64 al = geti(s, ST_ALIGN);
    if (vert && al == layout.LEADING) al = layout.LEFT;
    if (vert && al == layout.TRAILING) al = layout.RIGHT;
    for (u64 i = 0; i < n; i++) {
        u64 v = at(views, i);
        made(s, v, xlead, layout.GREATER, s, xlead, in_xlead, req);
        made(s, v, xtrail, layout.LESS, s, xtrail, 0.0 - in_xtrail, req);
        if (al == xlead) made(s, v, xlead, layout.EQUAL, s, xlead, in_xlead, req);
        else if (al == xtrail) made(s, v, xtrail, layout.EQUAL, s, xtrail, 0.0 - in_xtrail, req);
        else if (al == xcentre) made(s, v, xcentre, layout.EQUAL, s, xcentre, (in_xlead - in_xtrail) / 2.0, req);
        // (A12b) In a row, firstBaseline or lastBaseline: each view's
        // baseline on the first view's.
        else if (!vert && (al == layout.FIRST_BASELINE || al == layout.LAST_BASELINE) && i > 0) made(s, v, al, layout.EQUAL, at(views, 0), al, 0.0, req);
        // The stack hugs its widest view.
        made(s, s, xsize, layout.EQUAL, v, xsize, in_xlead + in_xtrail, xhug);
    }
}
// The layout module's hook before updateConstraints.
public extern "C" u64 quasar_container_prepare(u64 v) {
    if (is_a(v, 0) && base.load64(v + ST_DIRTY) != 0) rebuild(v);
    return 0;
}

// The view module's hooks: arranged views hidden or shown, removed from
// their stack view.
public extern "C" u64 quasar_container_changed(u64 v, u64 which) {
    if (which != view.CHANGE_HIDDEN) return 0;
    u64 s = view.superview(v);
    if (is_a(s, 0) && index_in(base.load64(s + ST_ARRANGED), v) != NOT_FOUND) stack_dirty(s);
    return 0;
}
// Stack views in a subtree added to a view lay out with their new root.
void mark_stacks(u64 v, u32 depth) {
    if (depth > 200) return;
    if (is_a(v, 0)) stack_dirty(v);
    for (u64 i = 0; i < view.subview_count(v); i++) mark_stacks(view.subview(v, i), depth + 1);
}
public extern "C" u64 quasar_container_tree(u64 v, u64 which) {
    if (which == view.TREE_ADDED) {
        mark_stacks(v, 0);
        return 0;
    }
    if (which == view.TREE_REMOVING) {
        u64 s = view.superview(v);
        if (is_a(s, 0)) forget(s, v);
        // A split view fits the subviews that are left.
        if (is_a(s, 1)) pending(s);
        return 0;
    }
    return 0;
}

// ---- NSSplitView ---------------------------------------------------------------------------------
//
// After NSView: +0 1 when vertical, +8 the divider style (1 thick, 2 thin,
// 3 pane splitter), +16 the delegate (not retained), +24 1 when subviews
// were added or removed since the last adjustment.
constexpr u64 SP_VERTICAL = 240;
constexpr u64 SP_STYLE = 248;
constexpr u64 SP_DELEGATE = 256;
constexpr u64 SP_PENDING = 264;
constexpr u32 SPLIT_SIZE = 272;

public extern "C" u64 quasar_NSSplitView_initWithFrame(u64 s, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(s, cmd, r);
    base.store64(s + SP_STYLE, 1);
    return s;
}
public extern "C" u8 quasar_NSSplitView_isFlipped(u64 s, u64 cmd) { return 1; }
// A split view's direction and divider style as a nib archives them: set
// without adjusting the subviews, which keep their archived frames until
// the split view is resized or laid out (APPKIT.md A9c5).
public void nib_set(u64 s, bool vertical, i64 style) {
    base.store64(s + SP_VERTICAL, vertical ? 1 : 0);
    base.store64(s + SP_STYLE, u64(style));
    reset_cursors(s);
}
public extern "C" u8 quasar_NSSplitView_isVertical(u64 s, u64 cmd) { return base.load64(s + SP_VERTICAL) != 0 ? 1 : 0; }
public extern "C" void quasar_NSSplitView_setVertical(u64 s, u64 cmd, u8 b) {
    base.store64(s + SP_VERTICAL, b != 0 ? 1 : 0);
    adjust(s);
    reset_cursors(s);
}
public extern "C" i64 quasar_NSSplitView_dividerStyle(u64 s, u64 cmd) { return geti(s, SP_STYLE); }
public extern "C" void quasar_NSSplitView_setDividerStyle(u64 s, u64 cmd, i64 st) {
    if (st < 1 || st > 3) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSSplitView setDividerStyle:]: unknown divider style");
    base.store64(s + SP_STYLE, u64(st));
    adjust(s);
    reset_cursors(s);
}
public extern "C" f64 quasar_NSSplitView_dividerThickness(u64 s, u64 cmd) { return geti(s, SP_STYLE) == 2 ? 1.0 : 9.0; }
f64 thickness(u64 s) { return msg.send_ret_double(s, sel("dividerThickness")); }
public extern "C" u64 quasar_NSSplitView_dividerColor(u64 s, u64 cmd) { return nscolor.system_color(control.P_BORDER); }
public extern "C" u64 quasar_NSSplitView_delegate(u64 s, u64 cmd) { return base.load64(s + SP_DELEGATE); }
public extern "C" void quasar_NSSplitView_setDelegate(u64 s, u64 cmd, u64 d) { base.store64(s + SP_DELEGATE, d); }
bool vertical(u64 s) { return base.load64(s + SP_VERTICAL) != 0; }
// Along the axis: a subview's start and length (bounds coordinates).
f64 start_of(u64 s, u64 v) {
    geometry.Rect f = view.frame(v);
    return vertical(s) ? f.origin.x : f.origin.y;
}
f64 length_of(u64 s, u64 v) {
    if (view.hidden(v)) return 0.0;
    geometry.Rect f = view.frame(v);
    return vertical(s) ? f.size.width : f.size.height;
}
f64 total(u64 s) {
    geometry.Rect b = view.bounds(s);
    return vertical(s) ? b.size.width : b.size.height;
}
// Lays the subviews out with the given lengths (an array of n doubles).
void place(u64 s, u64 lens) {
    geometry.Rect b = view.bounds(s);
    f64 pos = vertical(s) ? b.origin.x : b.origin.y;
    f64 th = thickness(s);
    u64 n = view.subview_count(s);
    for (u64 i = 0; i < n; i++) {
        u64 v = view.subview(s, i);
        f64 len = getf(lens, i * 8);
        if (len < 0.0) len = 0.0;
        geometry.Rect f = vertical(s) ? rect(pos, b.origin.y, len, b.size.height) : rect(b.origin.x, pos, b.size.width, len);
        geometry.Rect old = view.frame(v);
        if (old.origin.x != f.origin.x || old.origin.y != f.origin.y || old.size.width != f.size.width || old.size.height != f.size.height) {
            msg.send_rect(v, sel("setFrame:"), f);
        }
        pos = pos + len + th;
    }
    view.quasar_NSView_setNeedsDisplay(s, 0, 1);
}
void notify(u64 s, u32 which) {
    u64 d = base.load64(s + SP_DELEGATE);
    u64 name = str_at(which);
    str<'static> m = which == 0 ? "splitViewWillResizeSubviews:" : "splitViewDidResizeSubviews:";
    if (d != 0 && msg.responds(d, sel(m))) {
        u64 note = fnotify.make_note(name, s, 0);
        u64 x = msg.send1(d, sel(m), note);
        fbase.release(note);
    }
    fnotify.post_name(name, s, 0);
}
// adjustSubviews: the lengths in proportion, filling the split view.
void adjust(u64 s) {
    u64 n = view.subview_count(s);
    if (n == 0) return;
    u64 lens = base.mem_zalloc(usize(n * 8));
    f64 avail = total(s) - thickness(s) * f64(n - 1);
    if (avail < 0.0) avail = 0.0;
    f64 sum = 0.0;
    u64 shown = 0;
    for (u64 i = 0; i < n; i++) {
        u64 v = view.subview(s, i);
        sum = sum + length_of(s, v);
        if (!view.hidden(v)) shown++;
    }
    f64 used = 0.0;
    u64 lastshown = n;
    for (u64 i = 0; i < n; i++) {
        u64 v = view.subview(s, i);
        if (view.hidden(v)) continue;
        f64 len = sum > 0.0 ? (length_of(s, v) / sum * avail) : (avail / f64(shown));
        len = f64(i64(len + 0.5));   // whole points
        setf(lens, i * 8, len);
        used = used + len;
        lastshown = i;
    }
    // The last shown subview takes what rounding left.
    if (lastshown < n) setf(lens, lastshown * 8, getf(lens, lastshown * 8) + avail - used);
    place(s, lens);
    base.mem_free(lens);
}
public extern "C" void quasar_NSSplitView_adjustSubviews(u64 s, u64 cmd) {
    base.store64(s + SP_PENDING, 0);
    notify(s, 0);
    adjust(s);
    notify(s, 1);
}
public extern "C" void quasar_NSSplitView_resizeSubviews(u64 s, u64 cmd, geometry.Size old) {
    u64 d = base.load64(s + SP_DELEGATE);
    if (d != 0 && msg.responds(d, sel("splitView:resizeSubviewsWithOldSize:"))) {
        notify(s, 0);
        send_os(d, sel("splitView:resizeSubviewsWithOldSize:"), s, old);
        notify(s, 1);
        return;
    }
    if (d == 0 || !msg.responds(d, sel("splitView:shouldAdjustSizeOfSubview:"))) {
        quasar_NSSplitView_adjustSubviews(s, 0);
        return;
    }
    // The change goes to the subviews the delegate allows, in proportion.
    notify(s, 0);
    u64 n = view.subview_count(s);
    u64 lens = base.mem_zalloc(usize(n * 8 + 8));
    f64 now = 0.0;
    f64 adjustable = 0.0;
    u64 nadj = 0;
    for (u64 i = 0; i < n; i++) {
        u64 v = view.subview(s, i);
        f64 len = length_of(s, v);
        setf(lens, i * 8, len);
        now = now + len;
        if (!view.hidden(v) && yes(msg.send2(d, sel("splitView:shouldAdjustSizeOfSubview:"), s, v))) {
            adjustable = adjustable + len;
            nadj++;
        }
    }
    f64 delta = total(s) - thickness(s) * f64(n - 1) - now;
    for (u64 i = 0; i < n; i++) {
        u64 v = view.subview(s, i);
        if (view.hidden(v) || !yes(msg.send2(d, sel("splitView:shouldAdjustSizeOfSubview:"), s, v))) continue;
        f64 len = getf(lens, i * 8);
        f64 share = adjustable > 0.0 ? delta * len / adjustable : delta / f64(nadj);
        setf(lens, i * 8, f64(i64(len + share + 0.5)));
    }
    if (nadj == 0 && n > 0) setf(lens, (n - 1) * 8, getf(lens, (n - 1) * 8) + delta);
    place(s, lens);
    base.mem_free(lens);
    notify(s, 1);
}
// Subviews added or removed are fitted before the split view is laid out
// or drawn (or by adjustSubviews).
void pending(u64 s) {
    base.store64(s + SP_PENDING, 1);
    view.quasar_NSView_setNeedsDisplay(s, 0, 1);
    reset_cursors(s);
}
void settle(u64 s) {
    if (base.load64(s + SP_PENDING) == 0) return;
    base.store64(s + SP_PENDING, 0);
    adjust(s);
    reset_cursors(s);
}
public extern "C" void quasar_NSSplitView_didAddSubview(u64 s, u64 cmd, u64 v) { pending(s); }
public extern "C" void quasar_NSSplitView_layout(u64 s, u64 cmd) { settle(s); }
// The position of divider i: the end of subview i.
f64 position_of(u64 s, u64 i) {
    u64 v = view.subview(s, i);
    return start_of(s, v) + length_of(s, v);
}
public extern "C" f64 quasar_NSSplitView_minPossiblePosition(u64 s, u64 cmd, i64 i) {
    if (i < 0 || u64(i) + 1 >= view.subview_count(s)) fbase.raise(fbase.RANGE, "-[NSSplitView minPossiblePositionOfDividerAtIndex:]: no such divider");
    return start_of(s, view.subview(s, u64(i)));
}
public extern "C" f64 quasar_NSSplitView_maxPossiblePosition(u64 s, u64 cmd, i64 i) {
    if (i < 0 || u64(i) + 1 >= view.subview_count(s)) fbase.raise(fbase.RANGE, "-[NSSplitView maxPossiblePositionOfDividerAtIndex:]: no such divider");
    u64 b = view.subview(s, u64(i) + 1);
    return start_of(s, b) + length_of(s, b) - thickness(s);
}
// Moves divider i to pos (clamped to the possible range); a subview whose
// length becomes zero is collapsed when collapse is set, a collapsed one
// that gets a length is expanded.
void move_divider(u64 s, u64 i, f64 pos, bool collapse_a, bool collapse_b) {
    u64 n = view.subview_count(s);
    if (i + 1 >= n) return;
    u64 a = view.subview(s, i);
    u64 b = view.subview(s, i + 1);
    f64 lo = start_of(s, a);
    f64 hi = start_of(s, b) + length_of(s, b) - thickness(s);
    f64 p = maxf(lo, minf(hi, pos));
    u64 lens = base.mem_zalloc(usize(n * 8));
    for (u64 k = 0; k < n; k++) setf(lens, k * 8, length_of(s, view.subview(s, k)));
    setf(lens, i * 8, p - lo);
    setf(lens, (i + 1) * 8, hi - p);
    notify(s, 0);
    if (collapse_a && !view.hidden(a)) msg.send1(a, sel("setHidden:"), 1);
    else if (!collapse_a && view.hidden(a) && p > lo) msg.send1(a, sel("setHidden:"), 0);
    if (collapse_b && !view.hidden(b)) msg.send1(b, sel("setHidden:"), 1);
    else if (!collapse_b && view.hidden(b) && p < hi) msg.send1(b, sel("setHidden:"), 0);
    if (collapse_a) setf(lens, i * 8, 0.0);
    if (collapse_b) setf(lens, (i + 1) * 8, 0.0);
    place(s, lens);
    base.mem_free(lens);
    notify(s, 1);
    reset_cursors(s);
}
public extern "C" void quasar_NSSplitView_setPosition(u64 s, u64 cmd, f64 pos, i64 i) {
    if (i < 0 || u64(i) + 1 >= view.subview_count(s)) return;
    move_divider(s, u64(i), pos, false, false);
}
public extern "C" u8 quasar_NSSplitView_isSubviewCollapsed(u64 s, u64 cmd, u64 v) {
    return v != 0 && view.superview(v) == s && view.hidden(v) ? 1 : 0;
}
// Divider i's rectangle.
geometry.Rect divider_rect(u64 s, u64 i) {
    geometry.Rect b = view.bounds(s);
    f64 p = position_of(s, i);
    f64 th = thickness(s);
    return vertical(s) ? rect(p, b.origin.y, th, b.size.height) : rect(b.origin.x, p, b.size.width, th);
}
// The divider at p (thin dividers take two points either side), or n.
u64 divider_at(u64 s, geometry.Point p) {
    u64 n = view.subview_count(s);
    for (u64 i = 0; i + 1 < n; i++) {
        geometry.Rect r = divider_rect(s, i);
        if (thickness(s) < 5.0) {
            if (vertical(s)) r = rect(r.origin.x - 2.0, r.origin.y, r.size.width + 4.0, r.size.height);
            else r = rect(r.origin.x, r.origin.y - 2.0, r.size.width, r.size.height + 4.0);
        }
        if (inside(r, p)) return i;
    }
    return n;
}
void reset_cursors(u64 s) {
    u64 w = view.window_of(s);
    if (w != 0) u64 x = msg.send1(w, sel("invalidateCursorRectsForView:"), s);
}
public extern "C" void quasar_NSSplitView_resetCursorRects(u64 s, u64 cmd) {
    u64 cursor = window.system_cursor(vertical(s) ? 8 : 11);
    u64 n = view.subview_count(s);
    for (u64 i = 0; i + 1 < n; i++) event.quasar_NSView_addCursorRect(s, 0, divider_rect(s, i), cursor);
}
public extern "C" void quasar_NSSplitView_mouseDown(u64 s, u64 cmd, u64 e) {
    geometry.Point p = local(s, e);
    u64 n = view.subview_count(s);
    u64 i = divider_at(s, p);
    if (i >= n) return;
    f64 grab = (vertical(s) ? p.x : p.y) - position_of(s, i);
    u64 d = base.load64(s + SP_DELEGATE);
    u64 a = application.app();
    if (a == 0) return;
    u64 future = msg.send0(fbase.cls(fbase.NSDATE), sel("distantFuture"));
    u64 mask = (1 << event.LEFT_DRAGGED) | (1 << event.LEFT_UP);
    while (true) {
        u64 ev = application.quasar_NSApplication_nextEvent(a, 0, mask, future, application.tracking_mode(), 1);
        if (ev == 0) break;
        geometry.Point q = local(s, ev);
        drag_to(s, d, i, (vertical(s) ? q.x : q.y) - grab);
        if (event.type_of(ev) == event.LEFT_UP) break;
        view.display_if_needed(view.window_of(s));
    }
}
// The delegate's limits for divider i, then the move (or a collapse).
void drag_to(u64 s, u64 d, u64 i, f64 proposed) {
    f64 lo = quasar_NSSplitView_minPossiblePosition(s, 0, i64(i));
    f64 hi = quasar_NSSplitView_maxPossiblePosition(s, 0, i64(i));
    // A collapsed subview's own edge is where it starts.
    f64 cmin = lo;
    f64 cmax = hi;
    if (d != 0 && msg.responds(d, sel("splitView:constrainMinCoordinate:ofSubviewAt:"))) {
        cmin = send_odi(d, sel("splitView:constrainMinCoordinate:ofSubviewAt:"), s, lo, i);
    }
    if (d != 0 && msg.responds(d, sel("splitView:constrainMaxCoordinate:ofSubviewAt:"))) {
        cmax = send_odi(d, sel("splitView:constrainMaxCoordinate:ofSubviewAt:"), s, hi, i);
    }
    f64 p = proposed;
    if (d != 0 && msg.responds(d, sel("splitView:constrainSplitPosition:ofSubviewAt:"))) {
        p = send_odi(d, sel("splitView:constrainSplitPosition:ofSubviewAt:"), s, p, i);
    }
    u64 va = view.subview(s, i);
    u64 vb = view.subview(s, i + 1);
    bool can_a = d != 0 && msg.responds(d, sel("splitView:canCollapseSubview:")) && yes(msg.send2(d, sel("splitView:canCollapseSubview:"), s, va));
    bool can_b = d != 0 && msg.responds(d, sel("splitView:canCollapseSubview:")) && yes(msg.send2(d, sel("splitView:canCollapseSubview:"), s, vb));
    if (p < cmin) {
        if (can_a && p < (lo + cmin) / 2.0) {
            move_divider(s, i, lo, true, false);
            return;
        }
        p = cmin;
    }
    if (p > cmax) {
        if (can_b && p > (hi + cmax) / 2.0) {
            move_divider(s, i, hi, false, true);
            return;
        }
        p = cmax;
    }
    move_divider(s, i, p, false, false);
}
public extern "C" void quasar_NSSplitView_drawDividerInRect(u64 s, u64 cmd, geometry.Rect r) {
    u64 g = control.cg();
    if (g == 0) return;
    if (geti(s, SP_STYLE) == 2) {
        control.fill_color(g, msg.send0(s, sel("dividerColor")));
        bitmap.quasar_CGContextFillRect(g, r);
        return;
    }
    // Thick and pane splitter: the window's background between two lines,
    // with a grip in the middle for the thick style.
    control.fill(g, control.P_BACKGROUND);
    bitmap.quasar_CGContextFillRect(g, r);
    control.fill_color(g, msg.send0(s, sel("dividerColor")));
    if (vertical(s)) {
        bitmap.quasar_CGContextFillRect(g, rect(r.origin.x, r.origin.y, 1.0, r.size.height));
        bitmap.quasar_CGContextFillRect(g, rect(r.origin.x + r.size.width - 1.0, r.origin.y, 1.0, r.size.height));
    } else {
        bitmap.quasar_CGContextFillRect(g, rect(r.origin.x, r.origin.y, r.size.width, 1.0));
        bitmap.quasar_CGContextFillRect(g, rect(r.origin.x, r.origin.y + r.size.height - 1.0, r.size.width, 1.0));
    }
    if (geti(s, SP_STYLE) == 1) {
        f64 cx = r.origin.x + r.size.width / 2.0;
        f64 cy = r.origin.y + r.size.height / 2.0;
        control.fill_rounded(g, rect(cx - 2.0, cy - 2.0, 4.0, 4.0), 2.0, control.P_SECONDARY);
    }
}
public extern "C" void quasar_NSSplitView_drawRect(u64 s, u64 cmd, geometry.Rect dirty) {
    settle(s);
    u64 n = view.subview_count(s);
    for (u64 i = 0; i + 1 < n; i++) msg.send_rect(s, sel("drawDividerInRect:"), divider_rect(s, i));
}

// ---- NSTabViewItem -------------------------------------------------------------------------------
//
// +8 the identifier, +16 the label, +24 the view, +32 the view controller
// (each retained), +40 the tab view (not retained).
constexpr u64 TI_ID = 8;
constexpr u64 TI_LABEL = 16;
constexpr u64 TI_VIEW = 24;
constexpr u64 TI_VC = 32;
constexpr u64 TI_TAB = 40;
constexpr u32 ITEM_SIZE = 48;

public extern "C" u64 quasar_NSTabViewItem_initWithIdentifier(u64 t, u64 cmd, u64 ident) {
    swap_retained(t, TI_ID, ident);
    u64 e = string.from_str("");
    base.store64(t + TI_LABEL, e);
    return t;
}
public extern "C" u64 quasar_NSTabViewItem_init(u64 t, u64 cmd) { return quasar_NSTabViewItem_initWithIdentifier(t, cmd, 0); }
public extern "C" u64 quasar_NSTabViewItem_withViewController(u64 c, u64 cmd, u64 vc) {
    u64 t = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    quasar_NSTabViewItem_setViewController(t, 0, vc);
    u64 title = vc != 0 ? msg.send0(vc, sel("title")) : 0;
    if (title != 0) quasar_NSTabViewItem_setLabel(t, 0, title);
    return fbase.ar(t);
}
public extern "C" void quasar_NSTabViewItem_dealloc(u64 t, u64 cmd) {
    swap_retained(t, TI_ID, 0);
    swap_retained(t, TI_LABEL, 0);
    swap_retained(t, TI_VIEW, 0);
    swap_retained(t, TI_VC, 0);
    nsobject.dispose(t);
}
public extern "C" u64 quasar_NSTabViewItem_identifier(u64 t, u64 cmd) { return base.load64(t + TI_ID); }
public extern "C" void quasar_NSTabViewItem_setIdentifier(u64 t, u64 cmd, u64 i) { swap_retained(t, TI_ID, i); }
public extern "C" u64 quasar_NSTabViewItem_label(u64 t, u64 cmd) { return base.load64(t + TI_LABEL); }
public extern "C" void quasar_NSTabViewItem_setLabel(u64 t, u64 cmd, u64 l) {
    u64 n = l != 0 ? string.quasar_CFStringCreateCopy(0, l) : string.from_str("");
    swap_retained(t, TI_LABEL, n);
    object.release(n);
    u64 tv = base.load64(t + TI_TAB);
    if (tv != 0) view.quasar_NSView_setNeedsDisplay(tv, 0, 1);
}
// The view: the view controller's when there is one.
u64 item_view(u64 t) {
    u64 vc = base.load64(t + TI_VC);
    if (vc != 0) return msg.send0(vc, sel("view"));
    return base.load64(t + TI_VIEW);
}
public extern "C" u64 quasar_NSTabViewItem_view(u64 t, u64 cmd) { return item_view(t); }
public extern "C" void quasar_NSTabViewItem_setView(u64 t, u64 cmd, u64 v) {
    u64 tv = base.load64(t + TI_TAB);
    bool shown = tv != 0 && base.load64(tv + TB_SELECTED) == t;
    u64 old = item_view(t);
    if (shown && old != 0 && view.superview(old) == tv) msg.send0(old, sel("removeFromSuperview"));
    swap_retained(t, TI_VIEW, v);
    if (shown) show_item(tv, t);
}
public extern "C" u64 quasar_NSTabViewItem_viewController(u64 t, u64 cmd) { return base.load64(t + TI_VC); }
public extern "C" void quasar_NSTabViewItem_setViewController(u64 t, u64 cmd, u64 vc) {
    u64 tv = base.load64(t + TI_TAB);
    bool shown = tv != 0 && base.load64(tv + TB_SELECTED) == t;
    u64 old = item_view(t);
    if (shown && old != 0 && view.superview(old) == tv) msg.send0(old, sel("removeFromSuperview"));
    swap_retained(t, TI_VC, vc);
    if (shown) show_item(tv, t);
}
public extern "C" u64 quasar_NSTabViewItem_tabView(u64 t, u64 cmd) { return base.load64(t + TI_TAB); }
// NSSelectedTab 0, NSBackgroundTab 1.
public extern "C" u64 quasar_NSTabViewItem_tabState(u64 t, u64 cmd) {
    u64 tv = base.load64(t + TI_TAB);
    return tv != 0 && base.load64(tv + TB_SELECTED) == t ? 0 : 1;
}

// ---- NSTabView -----------------------------------------------------------------------------------
//
// After NSView: +0 the items (an NSMutableArray), +8 the selected item,
// +16 the type, +24 the delegate (not retained), +32 the font (retained;
// 0: the system font), +40 1 when it draws no background.
constexpr u64 TB_ITEMS = 240;
constexpr u64 TB_SELECTED = 248;
constexpr u64 TB_TYPE = 256;
constexpr u64 TB_DELEGATE = 264;
constexpr u64 TB_FONT = 272;
constexpr u64 TB_NO_BG = 280;
constexpr u32 TAB_SIZE = 288;
constexpr f64 TAB_HEIGHT = 24.0;
constexpr f64 PAD = 6.0;

public extern "C" u64 quasar_NSTabView_initWithFrame(u64 t, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(t, cmd, r);
    base.store64(t + TB_ITEMS, new_of(fbase.NSMUTABLEARRAY));
    return t;
}
public extern "C" void quasar_NSTabView_dealloc(u64 t, u64 cmd) {
    u64 a = base.load64(t + TB_ITEMS);
    for (u64 i = 0; i < count_of(a); i++) base.store64(at(a, i) + TI_TAB, 0);
    if (a != 0) fbase.release(a);
    swap_retained(t, TB_FONT, 0);
    view.quasar_NSView_dealloc(t, cmd);
}
u64 items(u64 t) { return base.load64(t + TB_ITEMS); }
u64 tab_font(u64 t) {
    u64 f = base.load64(t + TB_FONT);
    return f != 0 ? f : textkit.quasar_NSFont_systemFontOfSize(0, 0, 13.0);
}
bool has_tabs(u64 t) { return base.load64(t + TB_TYPE) == 0; }
public extern "C" geometry.Rect quasar_NSTabView_contentRect(u64 t, u64 cmd) {
    geometry.Rect b = view.bounds(t);
    u64 ty = base.load64(t + TB_TYPE);
    if (ty == 6) return b;
    if (ty == 5) return control.inset(b, 1.0, 1.0);
    if (ty == 4) return control.inset(b, PAD, PAD);
    // Top tabs: the box starts half way down the tabs.
    f64 top = TAB_HEIGHT / 2.0 + TAB_HEIGHT / 2.0 + PAD;
    return rect(b.origin.x + PAD, b.origin.y + PAD, maxf(0.0, b.size.width - 2.0 * PAD), maxf(0.0, b.size.height - top - PAD));
}
// The box (the border's rectangle).
geometry.Rect box_rect(u64 t) {
    geometry.Rect b = view.bounds(t);
    if (!has_tabs(t)) return b;
    return rect(b.origin.x, b.origin.y, b.size.width, maxf(0.0, b.size.height - TAB_HEIGHT / 2.0));
}
f64 tab_width(u64 t, u64 item) {
    geometry.Size z = control.text_size(base.load64(item + TI_LABEL), tab_font(t));
    return f64(i64(z.width + 0.999)) + 24.0;
}
// Tab i's rectangle (top tabs), centred along the top.
geometry.Rect tab_rect(u64 t, u64 i) {
    geometry.Rect b = view.bounds(t);
    u64 a = items(t);
    f64 sum = 0.0;
    f64 before = 0.0;
    for (u64 k = 0; k < count_of(a); k++) {
        f64 w = tab_width(t, at(a, k));
        if (k < i) before = before + w;
        sum = sum + w;
    }
    f64 x0 = b.origin.x + f64(i64((b.size.width - sum) / 2.0));
    return rect(x0 + before, b.origin.y + b.size.height - TAB_HEIGHT, tab_width(t, at(a, i)), TAB_HEIGHT);
}
public extern "C" u64 quasar_NSTabView_tabViewItemAtPoint(u64 t, u64 cmd, geometry.Point p) {
    if (!has_tabs(t)) return 0;
    u64 a = items(t);
    for (u64 i = 0; i < count_of(a); i++) {
        if (inside(tab_rect(t, i), p)) return at(a, i);
    }
    return 0;
}
public extern "C" geometry.Size quasar_NSTabView_minimumSize(u64 t, u64 cmd) {
    f64 w = 0.0;
    u64 a = items(t);
    if (has_tabs(t)) {
        for (u64 i = 0; i < count_of(a); i++) w = w + tab_width(t, at(a, i));
        return geometry.Size{w + 2.0 * PAD, TAB_HEIGHT + 2.0 * PAD};
    }
    return geometry.Size{2.0 * PAD, 2.0 * PAD};
}
// Shows item's view in the content rectangle.
void show_item(u64 t, u64 item) {
    u64 v = item_view(item);
    if (v == 0) return;
    msg.send_rect(v, sel("setFrame:"), quasar_NSTabView_contentRect(t, 0));
    if (view.superview(v) != t) msg.send1(t, sel("addSubview:"), v);
}
void hide_item(u64 t, u64 item) {
    u64 v = item_view(item);
    if (v != 0 && view.superview(v) == t) msg.send0(v, sel("removeFromSuperview"));
}
void tell(u64 t, str m, u64 item) {
    u64 d = base.load64(t + TB_DELEGATE);
    if (d != 0 && msg.responds(d, sel(m))) u64 x = msg.send2(d, sel(m), t, item);
}
void count_changed(u64 t) {
    u64 d = base.load64(t + TB_DELEGATE);
    if (d != 0 && msg.responds(d, sel("tabViewDidChangeNumberOfTabViewItems:"))) u64 x = msg.send1(d, sel("tabViewDidChangeNumberOfTabViewItems:"), t);
}
// Selects item (asking the delegate when ask is set).
void select(u64 t, u64 item, bool ask) {
    u64 cur = base.load64(t + TB_SELECTED);
    if (item == cur) return;
    u64 d = base.load64(t + TB_DELEGATE);
    if (ask && d != 0 && msg.responds(d, sel("tabView:shouldSelectTabViewItem:"))) {
        if (!yes(msg.send2(d, sel("tabView:shouldSelectTabViewItem:"), t, item))) return;
    }
    if (ask) tell(t, "tabView:willSelectTabViewItem:", item);
    if (cur != 0) hide_item(t, cur);
    base.store64(t + TB_SELECTED, item);
    if (item != 0) show_item(t, item);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
    if (ask) tell(t, "tabView:didSelectTabViewItem:", item);
}
public extern "C" void quasar_NSTabView_insertTabViewItem(u64 t, u64 cmd, u64 item, i64 i) {
    u64 a = items(t);
    if (item == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTabView insertTabViewItem:atIndex:]: the item is nil");
    if (i < 0 || u64(i) > count_of(a)) fbase.raise(fbase.RANGE, "-[NSTabView insertTabViewItem:atIndex:]: index beyond the items");
    u64 owner = base.load64(item + TI_TAB);
    if (owner != 0 && owner != t) quasar_NSTabView_removeTabViewItem(owner, 0, item);
    if (index_in(a, item) != NOT_FOUND) return;
    u64 x = msg.send2(a, msg.get(msg.INSERT_OBJECT_AT_INDEX), item, u64(i));
    base.store64(item + TI_TAB, t);
    if (base.load64(t + TB_SELECTED) == 0) select(t, item, false);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
    count_changed(t);
}
public extern "C" void quasar_NSTabView_addTabViewItem(u64 t, u64 cmd, u64 item) {
    quasar_NSTabView_insertTabViewItem(t, 0, item, i64(count_of(items(t))));
}
public extern "C" void quasar_NSTabView_removeTabViewItem(u64 t, u64 cmd, u64 item) {
    u64 a = items(t);
    u64 k = index_in(a, item);
    if (k == NOT_FOUND) return;
    fbase.retain(item);
    if (base.load64(t + TB_SELECTED) == item) {
        hide_item(t, item);
        base.store64(t + TB_SELECTED, 0);
    }
    u64 x = msg.send1(a, sel("removeObjectAtIndex:"), k);
    base.store64(item + TI_TAB, 0);
    if (base.load64(t + TB_SELECTED) == 0 && count_of(a) > 0) {
        u64 next = k < count_of(a) ? k : count_of(a) - 1;
        select(t, at(a, next), false);
    }
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
    fbase.release(item);
    count_changed(t);
}
public extern "C" u64 quasar_NSTabView_tabViewItems(u64 t, u64 cmd) { return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), items(t)); }
public extern "C" i64 quasar_NSTabView_numberOfTabViewItems(u64 t, u64 cmd) { return i64(count_of(items(t))); }
public extern "C" i64 quasar_NSTabView_indexOfTabViewItem(u64 t, u64 cmd, u64 item) { return i64(index_in(items(t), item)); }
public extern "C" i64 quasar_NSTabView_indexOfTabViewItemWithIdentifier(u64 t, u64 cmd, u64 ident) {
    u64 a = items(t);
    for (u64 i = 0; i < count_of(a); i++) {
        u64 id2 = base.load64(at(a, i) + TI_ID);
        if (id2 == ident || (id2 != 0 && ident != 0 && msg.send1_bool(id2, sel("isEqual:"), ident))) return i64(i);
    }
    return i64(NOT_FOUND);
}
public extern "C" u64 quasar_NSTabView_tabViewItemAtIndex(u64 t, u64 cmd, i64 i) {
    if (i < 0 || u64(i) >= count_of(items(t))) fbase.raise(fbase.RANGE, "-[NSTabView tabViewItemAtIndex:]: index beyond the items");
    return at(items(t), u64(i));
}
public extern "C" u64 quasar_NSTabView_selectedTabViewItem(u64 t, u64 cmd) { return base.load64(t + TB_SELECTED); }
public extern "C" void quasar_NSTabView_selectTabViewItem(u64 t, u64 cmd, u64 item) {
    if (item != 0 && index_in(items(t), item) == NOT_FOUND) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTabView selectTabViewItem:]: the item is not in the tab view");
    select(t, item, true);
}
public extern "C" void quasar_NSTabView_selectTabViewItemAtIndex(u64 t, u64 cmd, i64 i) { select(t, quasar_NSTabView_tabViewItemAtIndex(t, 0, i), true); }
public extern "C" void quasar_NSTabView_selectTabViewItemWithIdentifier(u64 t, u64 cmd, u64 ident) {
    i64 i = quasar_NSTabView_indexOfTabViewItemWithIdentifier(t, 0, ident);
    if (u64(i) == NOT_FOUND) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTabView selectTabViewItemWithIdentifier:]: no item has the identifier");
    select(t, at(items(t), u64(i)), true);
}
i64 selected_index(u64 t) { return i64(index_in(items(t), base.load64(t + TB_SELECTED))); }
public extern "C" void quasar_NSTabView_selectFirst(u64 t, u64 cmd, u64 sender) {
    if (count_of(items(t)) > 0) select(t, at(items(t), 0), true);
}
public extern "C" void quasar_NSTabView_selectLast(u64 t, u64 cmd, u64 sender) {
    u64 n = count_of(items(t));
    if (n > 0) select(t, at(items(t), n - 1), true);
}
public extern "C" void quasar_NSTabView_selectNext(u64 t, u64 cmd, u64 sender) {
    i64 i = selected_index(t);
    if (u64(i) != NOT_FOUND && u64(i) + 1 < count_of(items(t))) select(t, at(items(t), u64(i) + 1), true);
}
public extern "C" void quasar_NSTabView_selectPrevious(u64 t, u64 cmd, u64 sender) {
    i64 i = selected_index(t);
    if (u64(i) != NOT_FOUND && i > 0) select(t, at(items(t), u64(i) - 1), true);
}
public extern "C" u64 quasar_NSTabView_tabViewType(u64 t, u64 cmd) { return base.load64(t + TB_TYPE); }
public extern "C" void quasar_NSTabView_setTabViewType(u64 t, u64 cmd, u64 ty) {
    if (ty != 0 && (ty < 4 || ty > 6)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTabView setTabViewType:]: tabs on the left, bottom or right are not provided");
    base.store64(t + TB_TYPE, ty);
    u64 cur = base.load64(t + TB_SELECTED);
    if (cur != 0) show_item(t, cur);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
}
public extern "C" u64 quasar_NSTabView_delegate(u64 t, u64 cmd) { return base.load64(t + TB_DELEGATE); }
public extern "C" void quasar_NSTabView_setDelegate(u64 t, u64 cmd, u64 d) { base.store64(t + TB_DELEGATE, d); }
public extern "C" u64 quasar_NSTabView_font(u64 t, u64 cmd) { return tab_font(t); }
public extern "C" void quasar_NSTabView_setFont(u64 t, u64 cmd, u64 f) {
    swap_retained(t, TB_FONT, f);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
}
public extern "C" u8 quasar_NSTabView_drawsBackground(u64 t, u64 cmd) { return base.load64(t + TB_NO_BG) == 0 ? 1 : 0; }
public extern "C" void quasar_NSTabView_setDrawsBackground(u64 t, u64 cmd, u8 b) {
    base.store64(t + TB_NO_BG, b == 0 ? 1 : 0);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
}
public extern "C" void quasar_NSTabView_resizeSubviews(u64 t, u64 cmd, geometry.Size old) {
    view.quasar_NSView_resizeSubviews(t, cmd, old);
    u64 cur = base.load64(t + TB_SELECTED);
    if (cur != 0) show_item(t, cur);
}
public extern "C" void quasar_NSTabView_mouseDown(u64 t, u64 cmd, u64 e) {
    u64 item = quasar_NSTabView_tabViewItemAtPoint(t, 0, local(t, e));
    if (item != 0) select(t, item, true);
}
public extern "C" void quasar_NSTabView_drawRect(u64 t, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    u64 ty = base.load64(t + TB_TYPE);
    geometry.Rect box = box_rect(t);
    if (ty == 0 || ty == 4) {
        if (base.load64(t + TB_NO_BG) == 0) control.fill_rounded(g, control.inset(box, 0.5, 0.5), 5.0, control.P_TRACK);
        control.stroke_rounded(g, box, 5.0, control.P_BORDER, 1.0);
    } else if (ty == 5) {
        control.stroke_rounded(g, box, 0.0, control.P_BORDER, 1.0);
    }
    if (!has_tabs(t)) return;
    u64 a = items(t);
    u64 cur = base.load64(t + TB_SELECTED);
    for (u64 i = 0; i < count_of(a); i++) {
        u64 item = at(a, i);
        geometry.Rect r = control.inset(tab_rect(t, i), 0.0, 2.0);
        bool on = item == cur;
        control.fill_rounded(g, r, 5.0, on ? control.P_ACCENT : control.P_CONTROL);
        control.stroke_rounded(g, r, 5.0, control.P_BORDER, 1.0);
        u64 colour = nscolor.system_color(on ? control.P_ON_ACCENT : control.P_TEXT);
        control.draw_text(base.load64(item + TI_LABEL), tab_font(t), colour, r, 2);
    }
}

// ---- exports and installation --------------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES + NSTRINGS;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSStackView";
        case 1: return "_OBJC_CLASS_$_NSSplitView";
        case 2: return "_OBJC_CLASS_$_NSTabView";
        case 3: return "_OBJC_CLASS_$_NSTabViewItem";
        case 4: return "_OBJC_METACLASS_$_NSStackView";
        case 5: return "_OBJC_METACLASS_$_NSSplitView";
        case 6: return "_OBJC_METACLASS_$_NSTabView";
        case 7: return "_OBJC_METACLASS_$_NSTabViewItem";
        case 8: return "_NSSplitViewWillResizeSubviewsNotification";
        case 9: return "_NSSplitViewDidResizeSubviewsNotification";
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
str<'static> rect_arg() { return "{CGRect={CGPoint=dd}{CGSize=dd}}16"; }
public void install() {
    u64 root = nsobject.class_object();
    u64 nv = view.view_class();
    u64 st = fbase.define("NSStackView", nv, 0, STACK_SIZE);
    u64 sp = fbase.define("NSSplitView", nv, 0, SPLIT_SIZE);
    u64 tb = fbase.define("NSTabView", nv, 0, TAB_SIZE);
    u64 ti = fbase.define("NSTabViewItem", root, 0, ITEM_SIZE);
    unsafe {
        CLS[0] = st;
        CLS[1] = sp;
        CLS[2] = tb;
        CLS[3] = ti;
    }
    str<'static> init_frame = "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16";
    fbase.im(st, "initWithFrame:", init_frame, base.fn_addr(quasar_NSStackView_initWithFrame));
    fbase.im(st, "dealloc", "v16@0:8", base.fn_addr(quasar_NSStackView_dealloc));
    fbase.cm(st, "stackViewWithViews:", "@24@0:8@16", base.fn_addr(quasar_NSStackView_stackViewWithViews));
    fbase.im(st, "arrangedSubviews", "@16@0:8", base.fn_addr(quasar_NSStackView_arrangedSubviews));
    fbase.im(st, "addArrangedSubview:", "v24@0:8@16", base.fn_addr(quasar_NSStackView_addArrangedSubview));
    fbase.im(st, "insertArrangedSubview:atIndex:", "v32@0:8@16q24", base.fn_addr(quasar_NSStackView_insertArrangedSubview));
    fbase.im(st, "removeArrangedSubview:", "v24@0:8@16", base.fn_addr(quasar_NSStackView_removeArrangedSubview));
    getset(st, "orientation", "setOrientation:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSStackView_orientation), base.fn_addr(quasar_NSStackView_setOrientation));
    getset(st, "alignment", "setAlignment:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSStackView_alignment), base.fn_addr(quasar_NSStackView_setAlignment));
    getset(st, "spacing", "setSpacing:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStackView_spacing), base.fn_addr(quasar_NSStackView_setSpacing));
    getset(st, "distribution", "setDistribution:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSStackView_distribution), base.fn_addr(quasar_NSStackView_setDistribution));
    getset(st, "edgeInsets", "setEdgeInsets:", "{NSEdgeInsets=dddd}16@0:8", "v48@0:8{NSEdgeInsets=dddd}16",
           base.fn_addr(quasar_NSStackView_edgeInsets), base.fn_addr(quasar_NSStackView_setEdgeInsets));
    getset(st, "detachesHiddenViews", "setDetachesHiddenViews:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSStackView_detachesHiddenViews),
           base.fn_addr(quasar_NSStackView_setDetachesHiddenViews));
    fbase.im(st, "huggingPriorityForOrientation:", "f24@0:8q16", base.fn_addr(quasar_NSStackView_huggingPriority));
    fbase.im(st, "setHuggingPriority:forOrientation:", "v28@0:8f16q20", base.fn_addr(quasar_NSStackView_setHuggingPriority));
    fbase.im(st, "setCustomSpacing:afterView:", "v32@0:8d16@24", base.fn_addr(quasar_NSStackView_setCustomSpacing));
    fbase.im(st, "customSpacingAfterView:", "d24@0:8@16", base.fn_addr(quasar_NSStackView_customSpacingAfterView));

    fbase.im(sp, "initWithFrame:", init_frame, base.fn_addr(quasar_NSSplitView_initWithFrame));
    fbase.im(sp, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSSplitView_isFlipped));
    getset(sp, "isVertical", "setVertical:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSplitView_isVertical), base.fn_addr(quasar_NSSplitView_setVertical));
    getset(sp, "dividerStyle", "setDividerStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSplitView_dividerStyle), base.fn_addr(quasar_NSSplitView_setDividerStyle));
    fbase.im(sp, "dividerThickness", "d16@0:8", base.fn_addr(quasar_NSSplitView_dividerThickness));
    fbase.im(sp, "dividerColor", "@16@0:8", base.fn_addr(quasar_NSSplitView_dividerColor));
    getset(sp, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSplitView_delegate), base.fn_addr(quasar_NSSplitView_setDelegate));
    fbase.im(sp, "adjustSubviews", "v16@0:8", base.fn_addr(quasar_NSSplitView_adjustSubviews));
    fbase.im(sp, "resizeSubviewsWithOldSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSSplitView_resizeSubviews));
    fbase.im(sp, "didAddSubview:", "v24@0:8@16", base.fn_addr(quasar_NSSplitView_didAddSubview));
    fbase.im(sp, "layout", "v16@0:8", base.fn_addr(quasar_NSSplitView_layout));
    fbase.im(sp, "minPossiblePositionOfDividerAtIndex:", "d24@0:8q16", base.fn_addr(quasar_NSSplitView_minPossiblePosition));
    fbase.im(sp, "maxPossiblePositionOfDividerAtIndex:", "d24@0:8q16", base.fn_addr(quasar_NSSplitView_maxPossiblePosition));
    fbase.im(sp, "setPosition:ofDividerAtIndex:", "v32@0:8d16q24", base.fn_addr(quasar_NSSplitView_setPosition));
    fbase.im(sp, "isSubviewCollapsed:", "c24@0:8@16", base.fn_addr(quasar_NSSplitView_isSubviewCollapsed));
    fbase.im(sp, "resetCursorRects", "v16@0:8", base.fn_addr(quasar_NSSplitView_resetCursorRects));
    fbase.im(sp, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSSplitView_mouseDown));
    fbase.im(sp, "drawDividerInRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSSplitView_drawDividerInRect));
    fbase.im(sp, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSSplitView_drawRect));

    fbase.im(ti, "initWithIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSTabViewItem_initWithIdentifier));
    fbase.im(ti, "init", "@16@0:8", base.fn_addr(quasar_NSTabViewItem_init));
    fbase.cm(ti, "tabViewItemWithViewController:", "@24@0:8@16", base.fn_addr(quasar_NSTabViewItem_withViewController));
    fbase.im(ti, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTabViewItem_dealloc));
    getset(ti, "identifier", "setIdentifier:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTabViewItem_identifier), base.fn_addr(quasar_NSTabViewItem_setIdentifier));
    getset(ti, "label", "setLabel:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTabViewItem_label), base.fn_addr(quasar_NSTabViewItem_setLabel));
    getset(ti, "view", "setView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTabViewItem_view), base.fn_addr(quasar_NSTabViewItem_setView));
    getset(ti, "viewController", "setViewController:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTabViewItem_viewController),
           base.fn_addr(quasar_NSTabViewItem_setViewController));
    fbase.im(ti, "tabView", "@16@0:8", base.fn_addr(quasar_NSTabViewItem_tabView));
    fbase.im(ti, "tabState", "Q16@0:8", base.fn_addr(quasar_NSTabViewItem_tabState));

    fbase.im(tb, "initWithFrame:", init_frame, base.fn_addr(quasar_NSTabView_initWithFrame));
    fbase.im(tb, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTabView_dealloc));
    fbase.im(tb, "contentRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSTabView_contentRect));
    fbase.im(tb, "minimumSize", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSTabView_minimumSize));
    fbase.im(tb, "tabViewItemAtPoint:", "@32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSTabView_tabViewItemAtPoint));
    fbase.im(tb, "addTabViewItem:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_addTabViewItem));
    fbase.im(tb, "insertTabViewItem:atIndex:", "v32@0:8@16q24", base.fn_addr(quasar_NSTabView_insertTabViewItem));
    fbase.im(tb, "removeTabViewItem:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_removeTabViewItem));
    fbase.im(tb, "tabViewItems", "@16@0:8", base.fn_addr(quasar_NSTabView_tabViewItems));
    fbase.im(tb, "numberOfTabViewItems", "q16@0:8", base.fn_addr(quasar_NSTabView_numberOfTabViewItems));
    fbase.im(tb, "indexOfTabViewItem:", "q24@0:8@16", base.fn_addr(quasar_NSTabView_indexOfTabViewItem));
    fbase.im(tb, "indexOfTabViewItemWithIdentifier:", "q24@0:8@16", base.fn_addr(quasar_NSTabView_indexOfTabViewItemWithIdentifier));
    fbase.im(tb, "tabViewItemAtIndex:", "@24@0:8q16", base.fn_addr(quasar_NSTabView_tabViewItemAtIndex));
    fbase.im(tb, "selectedTabViewItem", "@16@0:8", base.fn_addr(quasar_NSTabView_selectedTabViewItem));
    fbase.im(tb, "selectTabViewItem:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_selectTabViewItem));
    fbase.im(tb, "selectTabViewItemAtIndex:", "v24@0:8q16", base.fn_addr(quasar_NSTabView_selectTabViewItemAtIndex));
    fbase.im(tb, "selectTabViewItemWithIdentifier:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_selectTabViewItemWithIdentifier));
    fbase.im(tb, "selectFirstTabViewItem:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_selectFirst));
    fbase.im(tb, "selectLastTabViewItem:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_selectLast));
    fbase.im(tb, "selectNextTabViewItem:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_selectNext));
    fbase.im(tb, "selectPreviousTabViewItem:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_selectPrevious));
    getset(tb, "tabViewType", "setTabViewType:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSTabView_tabViewType), base.fn_addr(quasar_NSTabView_setTabViewType));
    getset(tb, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTabView_delegate), base.fn_addr(quasar_NSTabView_setDelegate));
    getset(tb, "font", "setFont:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTabView_font), base.fn_addr(quasar_NSTabView_setFont));
    getset(tb, "drawsBackground", "setDrawsBackground:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTabView_drawsBackground),
           base.fn_addr(quasar_NSTabView_setDrawsBackground));
    fbase.im(tb, "resizeSubviewsWithOldSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSTabView_resizeSubviews));
    fbase.im(tb, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSTabView_mouseDown));
    fbase.im(tb, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTabView_drawRect));

    layout.set_prepare_hook(base.fn_addr(quasar_container_prepare));
    view.set_change_hook(base.fn_addr(quasar_container_changed));
    view.set_tree_hook(base.fn_addr(quasar_container_tree));
}
