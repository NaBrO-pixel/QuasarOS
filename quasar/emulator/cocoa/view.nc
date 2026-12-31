// emulator.cocoa.view: NSResponder and NSView (docs/FRAMEWORKS.md §7c,
// docs/APPKIT.md A4), from AppKit's documentation.
//
// NSResponder passes the event messages it gets (mouseDown:, keyDown:,
// scrollWheel:, ...) to its next responder; at the end of the chain a key
// down beeps (noResponderFor:), the rest are dropped.
//
// A view has a frame (in its superview's coordinates) and bounds (its
// own); its coordinates go to its superview's through the bounds origin,
// the bounds rotation (about the bounds origin, counterclockwise), the
// scale from the bounds size to the frame size, a vertical flip when the
// view and its superview differ in isFlipped, and the frame origin.
// Converting between views goes through the window's coordinates (the
// content area, y up, the origin at its bottom left). A rectangle
// converts to the bounding box of its corners.
//
// Drawing: setNeedsDisplayInRect: adds the rectangle (in the window's
// coordinates) to the window's dirty region; the window redraws that
// region (displayIfNeeded, at the end of each run loop pass, or display):
// it fills it with the window's background colour, then draws each view
// that meets it, back to front, calling drawRect: with the part of the
// view to draw, clipped to it and to its ancestors (views clip to their
// bounds), with a current NSGraphicsContext whose isFlipped is the
// view's. Hidden views and their subviews are not drawn and not hit.
// hitTest: takes a point in the superview's coordinates and returns the
// frontmost descendant containing it (minimum edges in, maximum edges
// out).
//
// Autoresizing: a frame size change resizes the subviews by their masks
// (autoresizesSubviews, the default); along each axis the change is
// shared evenly by the flexible parts (the margins and the size).
//
// Quasar's choices: bounds rotation keeps the bounds rectangle as set
// (macOS reports the rotated bounding box); views always clip to their
// bounds (clipsToBounds is kept but not read); layers (wantsLayer) are
// recorded and draw as other views do. The window's layout is here (W_*)
// so that drawing needs no hook into the window module.
@mode(controlled) module emulator.cocoa.view;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.nsimage;
import emulator.cocoa.textkit;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fgeometry;
import emulator.objc.nsobject;

extern "C" { f64 sin(f64 x); f64 cos(f64 x); void quasar_NSBeep(); }

static u64[2] CLS = {};   // NSResponder, NSView
public u64 responder_class() { unsafe { return CLS[0]; } }
public u64 view_class() { unsafe { return CLS[1]; } }

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
public geometry.Rect get_rect(u64 o, u64 off) { return geometry.Rect{geometry.Point{getf(o, off), getf(o, off + 8)}, geometry.Size{getf(o, off + 16), getf(o, off + 24)}}; }
public void put_rect(u64 o, u64 off, geometry.Rect r) {
    setf(o, off, r.origin.x);
    setf(o, off + 8, r.origin.y);
    setf(o, off + 16, r.size.width);
    setf(o, off + 24, r.size.height);
}
geometry.Rect zero() { return geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}}; }
u64 sel(u32 i) { return msg.get(i); }
public void beep() { unsafe { quasar_NSBeep(); } }

// ---- the window's layout (cocoa/window.nc uses these) ----------------------------------------

public constexpr u64 W_FRAME = 16;          // 4 doubles
public constexpr u64 W_STYLE = 48;
public constexpr u64 W_CONTENT = 56;
public constexpr u64 W_TITLE = 64;
public constexpr u64 W_DELEGATE = 72;
public constexpr u64 W_FIRST = 80;
public constexpr u64 W_BACKING = 88;        // the content's bitmap context
public constexpr u64 W_VISIBLE = 96;
public constexpr u64 W_KEY = 104;
public constexpr u64 W_MAIN = 112;
public constexpr u64 W_KEEP_WHEN_CLOSED = 120;
public constexpr u64 W_NUMBER = 128;
public constexpr u64 W_LEVEL = 136;
public constexpr u64 W_BACKGROUND = 144;    // an NSColor, or 0: windowBackgroundColor
public constexpr u64 W_NOT_OPAQUE = 152;
public constexpr u64 W_ALPHA = 160;         // 1 - alphaValue
public constexpr u64 W_MIN = 168;           // 2 doubles
public constexpr u64 W_MAX = 184;           // 2 doubles (0: none)
public constexpr u64 W_NO_SHADOW = 200;
public constexpr u64 W_MOVED_EVENTS = 208;
public constexpr u64 W_IGNORES_MOUSE = 216;
public constexpr u64 W_MINIATURIZED = 224;
public constexpr u64 W_ZOOMED = 232;
public constexpr u64 W_UNZOOMED = 240;      // 4 doubles
public constexpr u64 W_INITIAL = 272;
public constexpr u64 W_ENTERED = 280;       // tracking areas the mouse is in (cocoa/event.nc)
public constexpr u64 W_NEEDS = 288;
public constexpr u64 W_DIRTY = 296;         // 4 doubles, window coordinates
public constexpr u64 W_APPEARANCE = 328;
public constexpr u64 W_IDENTIFIER = 336;
public constexpr u64 W_COLLECTION = 344;
public constexpr u64 W_CLOSED = 352;
public constexpr u64 W_CURSOR_RECTS = 360;
public constexpr u64 W_MOUSE = 368;         // 2 doubles: the last mouse location
public constexpr u64 W_MOUSE_VIEW = 384;    // the view a mouse down went to (gets the drags and the up)
public constexpr u64 W_NO_AUTODISPLAY = 392;
public constexpr u64 W_REPRESENTED = 400;
public constexpr u64 W_HOST = 408;          // the window system's record of the window (cocoa/gtkwin.nc), or 0
public constexpr u64 W_SAVED_FRAME = 416;   // 4 doubles: the frame before full screen
public constexpr u64 W_UNDO = 448;          // the window's NSUndoManager (cocoa/textview.nc), retained, or 0
// Sheets and modality (cocoa/modal.nc): the parent of a sheet (not
// retained), the attached sheet (retained), the sheets waiting for it
// (NSMutableArray of [sheet, handler or NSNull]), the sheet's completion
// handler (copied), 1 while the window runs an application-modal loop.
public constexpr u64 W_SHEET_PARENT = 456;
public constexpr u64 W_SHEET = 464;
public constexpr u64 W_SHEET_QUEUE = 472;
public constexpr u64 W_SHEET_HANDLER = 480;
public constexpr u64 W_MODAL = 488;
public constexpr u64 W_AUTOSAVE = 496;      // the frame autosave name (copied), or 0
public constexpr u64 W_EDITED = 504;     // documentEdited (A8c)
// 1 when the window does not prevent termination while modal (R4d:
// preventsApplicationTerminationWhenModal NO; the default, 0, is YES).
public constexpr u64 W_ALLOWS_TERMINATION = 512;
public constexpr u32 WINDOW_SIZE = 520;

// The window system (APPKIT.md A5): cocoa/gtkwin.nc installs host(op,
// window, arg) when NSApplication connects to a display; without it
// windows are offscreen (AD-10). The window code tells it:
public constexpr u64 H_SHOW = 1;          // ordered in (arg: 1 to activate it)
public constexpr u64 H_HIDE = 2;          // ordered out, closed or miniaturized
public constexpr u64 H_TITLE = 3;         // the title changed
public constexpr u64 H_SIZE = 4;          // the frame's size changed
public constexpr u64 H_DRAWN = 5;         // the backing store was drawn on
public constexpr u64 H_GONE = 6;          // the window is being deallocated
public constexpr u64 H_FULL_SCREEN = 7;   // arg 1: entered, 0: left
public constexpr u64 H_LIMITS = 8;        // the minimum or maximum size changed
public constexpr u64 H_CURSOR = 9;        // arg: the NSCursor to show (application-wide)
public constexpr u64 H_MODAL = 10;        // arg 1: the window became modal (a sheet, or a modal loop's), 0: no longer
static u64 HOST = 0;
public void set_host(u64 f) { unsafe { HOST = f; } }
public bool hosted() { unsafe { return HOST != 0; } }
public u64 host(u64 op, u64 w, u64 arg) {
    u64 f = 0;
    unsafe { f = HOST; }
    if (f == 0) return 0;
    return base.call3(f, op, w, arg);
}

public u64 window_backing(u64 w) { return w == 0 ? 0 : base.load64(w + W_BACKING); }
// The menu bar (cocoa/menu.nc, APPKIT.md AD-8 (a)): its height above a
// window's content (0: none), what is drawn over the window after its
// views (the bar and open menus), and the mouse-down it takes.
// Frame and bounds changes (cocoa/scroll.nc: the notifications, clip
// views following their document views): called with the view and
// CHANGE_FRAME or CHANGE_BOUNDS after the change.
public constexpr u64 CHANGE_FRAME = 0;
public constexpr u64 CHANGE_BOUNDS = 1;
public constexpr u64 CHANGE_HIDDEN = 2;     // after setHidden: changed it (cocoa/container.nc: stack views)
// Up to eight hooks (cocoa/scroll.nc, cocoa/layout.nc, ...), called in the
// order they were set.
static u64[8] CHANGE = {};
public void set_change_hook(u64 f) {
    unsafe {
        for (usize i = 0; i < 8; i++) {
            if (CHANGE[i] == 0 || CHANGE[i] == f) {
                CHANGE[i] = f;
                return;
            }
        }
    }
}
void changed(u64 v, u64 which) {
    if (base.load64(v + V_READY) == 0) return;
    for (usize i = 0; i < 8; i++) {
        u64 f = 0;
        unsafe { f = CHANGE[i]; }
        if (f == 0) return;
        u64 x = base.call2(f, v, which);
    }
}
// The view tree (cocoa/layout.nc, cocoa/controller.nc, ...): up to eight hooks,
// called in the order they were set with a view and TREE_ADDED after it is
// added to a superview, TREE_REMOVING before it is removed and
// TREE_REMOVED after.
public constexpr u64 TREE_ADDED = 0;
public constexpr u64 TREE_REMOVING = 1;
public constexpr u64 TREE_REMOVED = 2;
static u64[8] TREE = {};
public void set_tree_hook(u64 f) {
    unsafe {
        for (usize i = 0; i < 8; i++) {
            if (TREE[i] == 0 || TREE[i] == f) {
                TREE[i] = f;
                return;
            }
        }
    }
}
void tree_changed(u64 v, u64 which) {
    for (usize i = 0; i < 8; i++) {
        u64 f = 0;
        unsafe { f = TREE[i]; }
        if (f == 0) return;
        u64 x = base.call2(f, v, which);
    }
}
// Layout before display (cocoa/layout.nc): called with the window first
// thing in display_if_needed.
static u64 LAYOUT = 0;
public void set_layout_hook(u64 f) { unsafe { LAYOUT = f; } }
static u64 BAR_HEIGHT = 0;
static u64 OVERLAY = 0;
static u64 BAR_MOUSE = 0;
static u64 MENU_KEY = 0;
public void set_menu_hooks(u64 height, u64 overlay, u64 mouse, u64 key) {
    unsafe {
        BAR_HEIGHT = height;
        OVERLAY = overlay;
        BAR_MOUSE = mouse;
        MENU_KEY = key;
    }
}
// Whether the main menu took key event e as a key equivalent.
public bool menu_key(u64 e) {
    u64 f = 0;
    unsafe { f = MENU_KEY; }
    return f != 0 && base.call1(f, e) != 0;
}
public f64 bar_height(u64 w) {
    u64 f = 0;
    unsafe { f = BAR_HEIGHT; }
    if (f == 0 || w == 0) return 0.0;
    return f64(base.call1(f, w));
}
// Whether the menu bar took a mouse-down at p (window coordinates).
public bool bar_mouse(u64 w, u64 e) {
    u64 f = 0;
    unsafe { f = BAR_MOUSE; }
    return f != 0 && base.call2(f, w, e) != 0;
}
// The window's drawn area: the content and, above it, the menu bar.
public geometry.Size area_size(u64 w) {
    geometry.Size c = content_size(w);
    return geometry.Size{c.width, c.height + bar_height(w)};
}
public geometry.Size content_size(u64 w) {
    u64 cv = base.load64(w + W_CONTENT);
    if (cv != 0) return get_rect(cv, V_FRAME).size;
    return geometry.Size{0.0, 0.0};
}

// ---- NSResponder -------------------------------------------------------------------------
//
// +8 the next responder (not retained).
public constexpr u64 R_NEXT = 8;
public u64 next_responder(u64 o) { return base.load64(o + R_NEXT); }

public extern "C" u64 quasar_NSResponder_nextResponder(u64 o, u64 cmd) { return next_responder(o); }
public extern "C" void quasar_NSResponder_setNextResponder(u64 o, u64 cmd, u64 n) { base.store64(o + R_NEXT, n); }
public extern "C" u8 quasar_NSResponder_no(u64 o, u64 cmd) { return 0; }
public extern "C" u8 quasar_NSResponder_yes(u64 o, u64 cmd) { return 1; }
// The event messages: on to the next responder.
public extern "C" void quasar_NSResponder_forward(u64 o, u64 cmd, u64 event) {
    u64 n = next_responder(o);
    if (n != 0) {
        u64 r = msg.send1(n, cmd, event);
        return;
    }
    if (cmd == sel(msg.KEY_DOWN)) {
        u64 x = msg.send1(o, sel(msg.NO_RESPONDER_FOR), cmd);
    }
}
public extern "C" void quasar_NSResponder_noResponderFor(u64 o, u64 cmd, u64 s) {
    if (s == sel(msg.KEY_DOWN)) beep();
}
// The first responder along the chain that answers s performs it with obj.
public extern "C" u8 quasar_NSResponder_tryToPerform(u64 o, u64 cmd, u64 s, u64 obj) {
    u64 r = o;
    u32 guard = 0;
    while (r != 0 && guard < 1000) {
        if (msg.responds(r, s)) {
            u64 x = msg.send1(r, s, obj);
            return 1;
        }
        r = next_responder(r);
        guard++;
    }
    return 0;
}
public extern "C" void quasar_NSResponder_doCommandBySelector(u64 o, u64 cmd, u64 s) {
    if (quasar_NSResponder_tryToPerform(o, cmd, s, 0) == 0) beep();
}

// ---- NSView ------------------------------------------------------------------------------
//
// After NSResponder's +8: +16 frame (4 doubles), +48 bounds (4 doubles),
// +80 the superview (not retained), +88 the subviews (an NSMutableArray,
// or 0), +96 the window (not retained), +104 1 when it needs display,
// +112 1 when hidden, +120 bounds rotation (degrees), +128 the
// autoresizing mask, +136 1 when it does not autoresize its subviews,
// +144 the tracking areas (an NSMutableArray, or 0), +152 wantsLayer,
// +160 1 - alphaValue, +168 the identifier, +176 the tool tip, +184 the
// appearance (each retained), +192 flags (1 when it does not clip, 2 when
// it does not post frame changes, 4 when it does not post bounds changes),
// +200 1 after initWithFrame:, +208 the cursor rectangles (cocoa/event.nc),
// +216 the next key view and +224 the previous one (set explicitly; not
// retained), +232 the focus ring type.
public constexpr u64 V_FRAME = 16;
public constexpr u64 V_BOUNDS = 48;
public constexpr u64 V_SUPER = 80;
public constexpr u64 V_SUBVIEWS = 88;
public constexpr u64 V_WINDOW = 96;
public constexpr u64 V_NEEDS = 104;
public constexpr u64 V_HIDDEN = 112;
public constexpr u64 V_ROTATION = 120;
public constexpr u64 V_MASK = 128;
public constexpr u64 V_NO_AUTORESIZE = 136;
public constexpr u64 V_TRACKING = 144;
public constexpr u64 V_LAYER = 152;
public constexpr u64 V_ALPHA = 160;
public constexpr u64 V_IDENTIFIER = 168;
public constexpr u64 V_TOOLTIP = 176;
public constexpr u64 V_APPEARANCE = 184;
public constexpr u64 V_NO_CLIP = 192;
public constexpr u64 V_READY = 200;
public constexpr u64 V_CURSOR_RECTS = 208;
public constexpr u64 V_NEXT_KEY = 216;
public constexpr u64 V_PREV_KEY = 224;
public constexpr u64 V_FOCUS_RING = 232;
public constexpr u32 VIEW_SIZE = 240;

public bool is_view(u64 o) { return o != 0 && view_class() != 0 && fbase.kind_of(o, view_class()); }
public u64 superview(u64 v) { return base.load64(v + V_SUPER); }
public u64 window_of(u64 v) { return base.load64(v + V_WINDOW); }
public geometry.Rect frame(u64 v) { return get_rect(v, V_FRAME); }
public geometry.Rect bounds(u64 v) { return get_rect(v, V_BOUNDS); }
public bool hidden(u64 v) { return base.load64(v + V_HIDDEN) != 0; }
public bool flipped(u64 v) { return msg.send0_bool(v, sel(msg.IS_FLIPPED)); }
public u64 subview_count(u64 v) {
    u64 a = base.load64(v + V_SUBVIEWS);
    return a == 0 ? 0 : msg.send0(a, sel(msg.COUNT));
}
public u64 subview(u64 v, u64 i) { return msg.send1(base.load64(v + V_SUBVIEWS), sel(msg.OBJECT_AT_INDEX), i); }

void ensure_ready(u64 v) {
    if (base.load64(v + V_READY) != 0) return;
    base.store64(v + V_READY, 1);
}

public extern "C" u64 quasar_NSView_init(u64 v, u64 cmd) {
    geometry.Rect z = zero();
    @callconv(c) u64 fn(u64, u64, geometry.Rect) f = quasar_view_stub_init;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(v, sel(msg.INIT_WITH_FRAME));
        return f(v, sel(msg.INIT_WITH_FRAME), z);
    }
}
extern "C" u64 quasar_view_stub_init(u64 v, u64 s, geometry.Rect r) { return v; }
public extern "C" u64 quasar_NSView_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    put_rect(v, V_FRAME, r);
    put_rect(v, V_BOUNDS, geometry.Rect{geometry.Point{0.0, 0.0}, r.size});
    base.store64(v + V_READY, 1);
    return v;
}
public extern "C" void quasar_NSView_dealloc(u64 v, u64 cmd) {
    u64 subs = base.load64(v + V_SUBVIEWS);
    if (subs != 0) {
        u64 n = msg.send0(subs, sel(msg.COUNT));
        for (u64 i = 0; i < n; i++) {
            u64 s = msg.send1(subs, sel(msg.OBJECT_AT_INDEX), i);
            base.store64(s + V_SUPER, 0);
            base.store64(s + R_NEXT, 0);
        }
        fbase.release(subs);
    }
    for (u64 off = V_TRACKING; off <= V_APPEARANCE; off = off + 8) {
        if (off == V_LAYER || off == V_ALPHA) continue;
        if (base.load64(v + off) != 0) fbase.release(base.load64(v + off));
    }
    if (base.load64(v + V_CURSOR_RECTS) != 0) fbase.release(base.load64(v + V_CURSOR_RECTS));
    // Out of the key view loop: the views linked to it forget it.
    u64 nk = base.load64(v + V_NEXT_KEY);
    if (nk != 0 && base.load64(nk + V_PREV_KEY) == v) base.store64(nk + V_PREV_KEY, 0);
    u64 pk = base.load64(v + V_PREV_KEY);
    if (pk != 0 && base.load64(pk + V_NEXT_KEY) == v) base.store64(pk + V_NEXT_KEY, 0);
    nsobject.dispose(v);
}

// ---- geometry ---------------------------------------------------------------------------------

// The view's coordinates to its superview's (or to the window's, for a
// view with no superview).
public geometry.Affine to_super(u64 v) {
    geometry.Rect f = frame(v);
    geometry.Rect b = bounds(v);
    geometry.Affine t = geometry.Affine{1.0, 0.0, 0.0, 1.0, 0.0 - b.origin.x, 0.0 - b.origin.y};
    f64 deg = getf(v, V_ROTATION);
    if (deg != 0.0) t = geometry.concat(t, geometry.rotation(deg * 3.141592653589793 / 180.0));
    f64 sx = b.size.width != 0.0 ? f.size.width / b.size.width : 1.0;
    f64 sy = b.size.height != 0.0 ? f.size.height / b.size.height : 1.0;
    t = geometry.concat(t, geometry.Affine{sx, 0.0, 0.0, sy, 0.0, 0.0});
    u64 s = superview(v);
    bool sup_flipped = s != 0 && flipped(s);
    if (flipped(v) != sup_flipped) t = geometry.concat(t, geometry.Affine{1.0, 0.0, 0.0, -1.0, 0.0, f.size.height});
    return geometry.concat(t, geometry.Affine{1.0, 0.0, 0.0, 1.0, f.origin.x, f.origin.y});
}
// The view's coordinates to its window's.
public geometry.Affine to_window(u64 v) {
    geometry.Affine t = geometry.identity();
    u64 x = v;
    u32 guard = 0;
    while (x != 0 && guard < 10000) {
        t = geometry.concat(t, to_super(x));
        x = superview(x);
        guard++;
    }
    return t;
}
geometry.Affine from_window(u64 v) {
    if (geometry.invert(to_window(v)) is some(t)) return t;
    return geometry.identity();
}
public geometry.Rect map_rect(geometry.Rect r, geometry.Affine t) { return geometry.apply_rect(r, t); }
// From view a's coordinates (0: the window's) to view b's (0: the window's).
public geometry.Affine between(u64 a, u64 b) {
    geometry.Affine t = a == 0 ? geometry.identity() : to_window(a);
    if (b != 0) t = geometry.concat(t, from_window(b));
    return t;
}
// A view's rectangle in the window's coordinates.
public geometry.Rect rect_in_window(u64 v, geometry.Rect r) { return map_rect(r, to_window(v)); }

public extern "C" geometry.Point quasar_NSView_convertPointFromView(u64 v, u64 cmd, geometry.Point p, u64 other) {
    return geometry.apply(p, between(other, v));
}
public extern "C" geometry.Point quasar_NSView_convertPointToView(u64 v, u64 cmd, geometry.Point p, u64 other) {
    return geometry.apply(p, between(v, other));
}
public extern "C" void quasar_NSView_convertRectFromView(u64 out, u64 v, u64 cmd, geometry.Rect r, u64 other) {
    geometry.Rect x = map_rect(r, between(other, v));
    unsafe { base.copy(out, u64(addr(&x)), 32); }
}
public extern "C" void quasar_NSView_convertRectToView(u64 out, u64 v, u64 cmd, geometry.Rect r, u64 other) {
    geometry.Rect x = map_rect(r, between(v, other));
    unsafe { base.copy(out, u64(addr(&x)), 32); }
}
// Sizes are vectors: no translation; the result is not negative.
geometry.Size map_size(geometry.Size s, geometry.Affine t) {
    f64 w = t.a * s.width + t.c * s.height;
    f64 h = t.b * s.width + t.d * s.height;
    return geometry.Size{w < 0.0 ? 0.0 - w : w, h < 0.0 ? 0.0 - h : h};
}
public extern "C" geometry.Size quasar_NSView_convertSizeFromView(u64 v, u64 cmd, geometry.Size s, u64 other) { return map_size(s, between(other, v)); }
public extern "C" geometry.Size quasar_NSView_convertSizeToView(u64 v, u64 cmd, geometry.Size s, u64 other) { return map_size(s, between(v, other)); }
// Backing coordinates: the scale factor is 1 (offscreen).
public extern "C" void quasar_NSView_identityRect(u64 out, u64 v, u64 cmd, geometry.Rect r) { unsafe { base.copy(out, u64(addr(&r)), 32); } }
public extern "C" geometry.Point quasar_NSView_identityPoint(u64 v, u64 cmd, geometry.Point p) { return p; }

public extern "C" void quasar_NSView_frame(u64 out, u64 v, u64 cmd) { unsafe { base.copy(out, v + V_FRAME, 32); } }
public extern "C" void quasar_NSView_bounds(u64 out, u64 v, u64 cmd) { unsafe { base.copy(out, v + V_BOUNDS, 32); } }
// setFrame: goes through setFrameOrigin: and setFrameSize:, which a
// subclass may override.
public extern "C" void quasar_NSView_setFrame(u64 v, u64 cmd, geometry.Rect r) {
    geometry.Rect f = frame(v);
    if (r.origin.x != f.origin.x || r.origin.y != f.origin.y) msg.send_point(v, sel(msg.SET_FRAME_ORIGIN), r.origin);
    if (r.size.width != f.size.width || r.size.height != f.size.height) msg.send_size(v, sel(msg.SET_FRAME_SIZE), r.size);
}
public extern "C" void quasar_NSView_setFrameOrigin(u64 v, u64 cmd, geometry.Point p) {
    mark_superview_area(v);
    setf(v, V_FRAME, p.x);
    setf(v, V_FRAME + 8, p.y);
    mark_superview_area(v);
    changed(v, CHANGE_FRAME);
}
// The new size; the bounds follow when they were not scaled (the bounds
// size equal to the old frame size), and the subviews autoresize.
public extern "C" void quasar_NSView_setFrameSize(u64 v, u64 cmd, geometry.Size s) {
    geometry.Rect f = frame(v);
    geometry.Rect b = bounds(v);
    mark_superview_area(v);
    if (b.size.width == f.size.width && b.size.height == f.size.height) {
        setf(v, V_BOUNDS + 16, s.width);
        setf(v, V_BOUNDS + 24, s.height);
    }
    setf(v, V_FRAME + 16, s.width);
    setf(v, V_FRAME + 24, s.height);
    mark_superview_area(v);
    if (base.load64(v + V_NO_AUTORESIZE) == 0 && subview_count(v) > 0) msg.send_size(v, sel(msg.RESIZE_SUBVIEWS), f.size);
    changed(v, CHANGE_FRAME);
}
public extern "C" void quasar_NSView_setBounds(u64 v, u64 cmd, geometry.Rect r) {
    put_rect(v, V_BOUNDS, r);
    quasar_NSView_setNeedsDisplay(v, cmd, 1);
    changed(v, CHANGE_BOUNDS);
}
public extern "C" void quasar_NSView_setBoundsOrigin(u64 v, u64 cmd, geometry.Point p) {
    setf(v, V_BOUNDS, p.x);
    setf(v, V_BOUNDS + 8, p.y);
    quasar_NSView_setNeedsDisplay(v, cmd, 1);
    changed(v, CHANGE_BOUNDS);
}
public extern "C" void quasar_NSView_setBoundsSize(u64 v, u64 cmd, geometry.Size s) {
    setf(v, V_BOUNDS + 16, s.width);
    setf(v, V_BOUNDS + 24, s.height);
    quasar_NSView_setNeedsDisplay(v, cmd, 1);
    changed(v, CHANGE_BOUNDS);
}
// Moves the bounds origin so that (0, 0) is where p was.
public extern "C" void quasar_NSView_translateOriginToPoint(u64 v, u64 cmd, geometry.Point p) {
    setf(v, V_BOUNDS, getf(v, V_BOUNDS) - p.x);
    setf(v, V_BOUNDS + 8, getf(v, V_BOUNDS + 8) - p.y);
    changed(v, CHANGE_BOUNDS);
}
// Scales the bounds: a unit becomes s units of the old size.
public extern "C" void quasar_NSView_scaleUnitSquareToSize(u64 v, u64 cmd, geometry.Size s) {
    if (s.width <= 0.0 || s.height <= 0.0) return;
    setf(v, V_BOUNDS + 16, getf(v, V_BOUNDS + 16) / s.width);
    setf(v, V_BOUNDS + 24, getf(v, V_BOUNDS + 24) / s.height);
    setf(v, V_BOUNDS, getf(v, V_BOUNDS) / s.width);
    setf(v, V_BOUNDS + 8, getf(v, V_BOUNDS + 8) / s.height);
}
public extern "C" f64 quasar_NSView_boundsRotation(u64 v, u64 cmd) { return getf(v, V_ROTATION); }
public extern "C" void quasar_NSView_setBoundsRotation(u64 v, u64 cmd, f64 d) {
    setf(v, V_ROTATION, d);
    quasar_NSView_setNeedsDisplay(v, cmd, 1);
}
public extern "C" void quasar_NSView_rotateByAngle(u64 v, u64 cmd, f64 d) { quasar_NSView_setBoundsRotation(v, cmd, getf(v, V_ROTATION) + d); }
public extern "C" f64 quasar_NSView_frameRotation(u64 v, u64 cmd) { return 0.0; }

// Autoresizing masks.
public constexpr u64 MIN_X = 1;
public constexpr u64 WIDTH = 2;
public constexpr u64 MAX_X = 4;
public constexpr u64 MIN_Y = 8;
public constexpr u64 HEIGHT = 16;
public constexpr u64 MAX_Y = 32;
public extern "C" void quasar_NSView_resizeSubviews(u64 v, u64 cmd, geometry.Size old) {
    u64 n = subview_count(v);
    for (u64 i = 0; i < n; i++) msg.send_size(subview(v, i), sel(msg.RESIZE_WITH_OLD), old);
}
// The part of delta (along one axis) for the low margin (which 0) or the
// size (which 1): shared evenly by the flexible parts.
f64 share(u64 mask, u64 lo, u64 mid, u64 hi, f64 delta, u32 which) {
    f64 k = 0.0;
    if ((mask & lo) != 0) k = k + 1.0;
    if ((mask & mid) != 0) k = k + 1.0;
    if ((mask & hi) != 0) k = k + 1.0;
    if (k == 0.0) return 0.0;
    u64 part = which == 0 ? lo : mid;
    return (mask & part) != 0 ? delta / k : 0.0;
}
public extern "C" void quasar_NSView_resizeWithOldSuperviewSize(u64 v, u64 cmd, geometry.Size old) {
    u64 s = superview(v);
    if (s == 0) return;
    u64 mask = base.load64(v + V_MASK);
    if (mask == 0) return;
    geometry.Size now = bounds(s).size;
    geometry.Rect f = frame(v);
    f64 dx = now.width - old.width;
    f64 dy = now.height - old.height;
    f64 w = f.size.width + share(mask, MIN_X, WIDTH, MAX_X, dx, 1);
    f64 h = f.size.height + share(mask, MIN_Y, HEIGHT, MAX_Y, dy, 1);
    geometry.Rect r = geometry.Rect{geometry.Point{f.origin.x + share(mask, MIN_X, WIDTH, MAX_X, dx, 0), f.origin.y + share(mask, MIN_Y, HEIGHT, MAX_Y, dy, 0)}, geometry.Size{w < 0.0 ? 0.0 : w, h < 0.0 ? 0.0 : h}};
    quasar_NSView_setFrame(v, cmd, r);
}
public extern "C" u64 quasar_NSView_autoresizingMask(u64 v, u64 cmd) { return base.load64(v + V_MASK); }
public extern "C" void quasar_NSView_setAutoresizingMask(u64 v, u64 cmd, u64 m) { base.store64(v + V_MASK, m & 63); }
public extern "C" u8 quasar_NSView_autoresizesSubviews(u64 v, u64 cmd) { return base.load64(v + V_NO_AUTORESIZE) == 0 ? 1 : 0; }
public extern "C" void quasar_NSView_setAutoresizesSubviews(u64 v, u64 cmd, u8 b) { base.store64(v + V_NO_AUTORESIZE, b != 0 ? 0 : 1); }

// ---- the hierarchy -------------------------------------------------------------------------

public extern "C" u64 quasar_NSView_superview(u64 v, u64 cmd) { return superview(v); }
public extern "C" u64 quasar_NSView_window(u64 v, u64 cmd) { return window_of(v); }
public extern "C" u64 quasar_NSView_subviews(u64 v, u64 cmd) {
    u64 a = base.load64(v + V_SUBVIEWS);
    if (a == 0) return msg.send0(fbase.cls(fbase.NSARRAY), sel(msg.ARRAY));
    return msg.send1(fbase.cls(fbase.NSARRAY), sel(msg.ARRAY_WITH_ARRAY), a);
}
// Sets the window of v and its descendants, with the messages around it.
public void set_window(u64 v, u64 w) {
    if (window_of(v) == w) return;
    u64 x = msg.send1(v, sel(msg.VIEW_WILL_MOVE_TO_WINDOW), w);
    u64 old = window_of(v);
    if (old != 0 && base.load64(old + W_FIRST) == v) base.store64(old + W_FIRST, old);
    base.store64(v + V_WINDOW, w);
    u64 n = subview_count(v);
    for (u64 i = 0; i < n; i++) set_window(subview(v, i), w);
    x = msg.send0(v, sel(msg.VIEW_DID_MOVE_TO_WINDOW));
    if (w != 0) x = msg.send0(v, sel(msg.UPDATE_TRACKING_AREAS));
}
// Inserts sub at index i (-1: at the end, the front).
void insert(u64 v, u64 sub, i64 i) {
    if (sub == 0 || sub == v) return;
    if (quasar_NSView_isDescendantOf(v, 0, sub) != 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSView addSubview:]: the view is an ancestor of the receiver");
        return;
    }
    fbase.retain(sub);
    if (superview(sub) != 0) quasar_NSView_removeFromSuperview(sub, 0);
    u64 x = msg.send1(sub, sel(msg.VIEW_WILL_MOVE_TO_SUPERVIEW), v);
    if (base.load64(v + V_SUBVIEWS) == 0) base.store64(v + V_SUBVIEWS, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel(msg.ALLOC)), sel(msg.INIT)));
    u64 a = base.load64(v + V_SUBVIEWS);
    u64 n = msg.send0(a, sel(msg.COUNT));
    if (i < 0 || u64(i) > n) x = msg.send1(a, sel(msg.ADD_OBJECT), sub);
    else x = msg.send2(a, sel(msg.INSERT_OBJECT_AT_INDEX), sub, u64(i));
    base.store64(sub + V_SUPER, v);
    base.store64(sub + R_NEXT, v);
    set_window(sub, window_of(v));
    x = msg.send0(sub, sel(msg.VIEW_DID_MOVE_TO_SUPERVIEW));
    x = msg.send1(v, sel(msg.DID_ADD_SUBVIEW), sub);
    mark_superview_area(sub);
    tree_changed(sub, TREE_ADDED);
    fbase.release(sub);
}
public extern "C" void quasar_NSView_addSubview(u64 v, u64 cmd, u64 sub) { insert(v, sub, -1); }
// NSWindowAbove 1, NSWindowBelow -1; relativeTo nil: the front or back.
public extern "C" void quasar_NSView_addSubviewPositioned(u64 v, u64 cmd, u64 sub, i64 place, u64 other) {
    i64 at = -1;
    u64 a = base.load64(v + V_SUBVIEWS);
    if (other != 0 && a != 0 && superview(other) == v) {
        i64 k = i64(msg.send1(a, sel(msg.INDEX_OF_OBJECT), other));
        at = place < 0 ? k : k + 1;
    } else if (place < 0) {
        at = 0;
    }
    if (superview(sub) == v) {
        // Moving within the same list: take it out first.
        u64 x = 0;
        fbase.retain(sub);
        quasar_NSView_removeFromSuperview(sub, cmd);
        if (other != 0 && superview(other) == v) {
            i64 k = i64(msg.send1(base.load64(v + V_SUBVIEWS), sel(msg.INDEX_OF_OBJECT), other));
            at = place < 0 ? k : k + 1;
        }
        insert(v, sub, at);
        fbase.release(sub);
        return;
    }
    insert(v, sub, at);
}
public extern "C" void quasar_NSView_removeFromSuperview(u64 v, u64 cmd) {
    u64 s = superview(v);
    if (s == 0) return;
    tree_changed(v, TREE_REMOVING);
    mark_superview_area(v);
    u64 x = msg.send1(s, sel(msg.WILL_REMOVE_SUBVIEW), v);
    x = msg.send1(v, sel(msg.VIEW_WILL_MOVE_TO_SUPERVIEW), 0);
    fbase.retain(v);
    set_window(v, 0);
    base.store64(v + V_SUPER, 0);
    base.store64(v + R_NEXT, 0);
    x = msg.send1(base.load64(s + V_SUBVIEWS), sel(msg.REMOVE_OBJECT), v);
    x = msg.send0(v, sel(msg.VIEW_DID_MOVE_TO_SUPERVIEW));
    tree_changed(v, TREE_REMOVED);
    fbase.release(v);
}
public extern "C" void quasar_NSView_replaceSubview(u64 v, u64 cmd, u64 old, u64 by) {
    u64 a = base.load64(v + V_SUBVIEWS);
    if (a == 0 || superview(old) != v || by == 0) return;
    i64 k = i64(msg.send1(a, sel(msg.INDEX_OF_OBJECT), old));
    quasar_NSView_removeFromSuperview(old, cmd);
    insert(v, by, k);
}
public extern "C" void quasar_NSView_setSubviews(u64 v, u64 cmd, u64 list) {
    fbase.retain(list);
    while (subview_count(v) > 0) quasar_NSView_removeFromSuperview(subview(v, subview_count(v) - 1), cmd);
    u64 n = msg.send0(list, sel(msg.COUNT));
    for (u64 i = 0; i < n; i++) insert(v, msg.send1(list, sel(msg.OBJECT_AT_INDEX), i), -1);
    fbase.release(list);
}
public extern "C" u8 quasar_NSView_isDescendantOf(u64 v, u64 cmd, u64 a) {
    u64 x = v;
    u32 guard = 0;
    while (x != 0 && guard < 10000) {
        if (x == a) return 1;
        x = superview(x);
        guard++;
    }
    return 0;
}
public extern "C" u64 quasar_NSView_ancestorShared(u64 v, u64 cmd, u64 other) {
    u64 x = v;
    while (x != 0) {
        if (quasar_NSView_isDescendantOf(other, cmd, x) != 0) return x;
        x = superview(x);
    }
    return 0;
}
public extern "C" i64 quasar_NSView_tag(u64 v, u64 cmd) { return -1; }
// The first view (this one, then a depth-first search) whose tag is t.
public extern "C" u64 quasar_NSView_viewWithTag(u64 v, u64 cmd, i64 t) {
    if (bitcast::<i64>(msg.send0(v, sel(msg.TAG))) == t) return v;
    u64 n = subview_count(v);
    for (u64 i = 0; i < n; i++) {
        u64 r = quasar_NSView_viewWithTag(subview(v, i), cmd, t);
        if (r != 0) return r;
    }
    return 0;
}
// The hooks a subclass overrides: nothing here.
public extern "C" void quasar_NSView_nothing1(u64 v, u64 cmd, u64 a) {}
public extern "C" void quasar_NSView_nothing0(u64 v, u64 cmd) {}

// ---- visibility -----------------------------------------------------------------------------

public extern "C" u8 quasar_NSView_isHidden(u64 v, u64 cmd) { return hidden(v) ? 1 : 0; }
public extern "C" void quasar_NSView_setHidden(u64 v, u64 cmd, u8 h) {
    if (hidden(v) == (h != 0)) return;
    base.store64(v + V_HIDDEN, h != 0 ? 1 : 0);
    mark_superview_area(v);
    changed(v, CHANGE_HIDDEN);
    if (h != 0) {
        u64 w = window_of(v);
        if (w != 0) {
            u64 fr = base.load64(w + W_FIRST);
            if (fr != 0 && is_view(fr) && quasar_NSView_isDescendantOf(fr, cmd, v) != 0) base.store64(w + W_FIRST, w);
        }
    }
}
public extern "C" u8 quasar_NSView_isHiddenOrHasHiddenAncestor(u64 v, u64 cmd) {
    u64 x = v;
    while (x != 0) {
        if (hidden(x)) return 1;
        x = superview(x);
    }
    return 0;
}
public extern "C" f64 quasar_NSView_alphaValue(u64 v, u64 cmd) { return 1.0 - getf(v, V_ALPHA); }
public extern "C" void quasar_NSView_setAlphaValue(u64 v, u64 cmd, f64 a) {
    setf(v, V_ALPHA, 1.0 - (a < 0.0 ? 0.0 : (a > 1.0 ? 1.0 : a)));
    quasar_NSView_setNeedsDisplay(v, cmd, 1);
}
// The part of the bounds not clipped away by the ancestors (and the
// window's content area).
public geometry.Rect visible(u64 v) {
    geometry.Rect r = rect_in_window(v, bounds(v));
    u64 x = superview(v);
    while (x != 0) {
        r = fgeometry.intersection(r, rect_in_window(x, bounds(x)));
        x = superview(x);
    }
    u64 w = window_of(v);
    if (w != 0) {
        geometry.Size cs = content_size(w);
        r = fgeometry.intersection(r, geometry.Rect{geometry.Point{0.0, 0.0}, cs});
    }
    if (fgeometry.empty(r)) return zero();
    return fgeometry.intersection(map_rect(r, from_window(v)), bounds(v));
}
public extern "C" void quasar_NSView_visibleRect(u64 out, u64 v, u64 cmd) {
    geometry.Rect r = visible(v);
    unsafe { base.copy(out, u64(addr(&r)), 32); }
}

// ---- display ----------------------------------------------------------------------------------

// Adds r (window coordinates) to w's dirty region.
public void dirty(u64 w, geometry.Rect r) {
    if (w == 0 || fgeometry.empty(r)) return;
    geometry.Rect d = get_rect(w, W_DIRTY);
    put_rect(w, W_DIRTY, fgeometry.union_of(d, r));
    base.store64(w + W_NEEDS, 1);
}
// The area a view covers in its window, marked dirty (before and after a
// change to its frame or visibility).
void mark_superview_area(u64 v) {
    u64 w = window_of(v);
    if (w == 0) return;
    dirty(w, rect_in_window(v, bounds(v)));
}
public extern "C" u8 quasar_NSView_needsDisplay(u64 v, u64 cmd) { return u8(base.load64(v + V_NEEDS)); }
public extern "C" void quasar_NSView_setNeedsDisplay(u64 v, u64 cmd, u8 b) {
    if (b == 0) {
        base.store64(v + V_NEEDS, 0);
        return;
    }
    quasar_NSView_setNeedsDisplayInRect(v, cmd, bounds(v));
}
public extern "C" void quasar_NSView_setNeedsDisplayInRect(u64 v, u64 cmd, geometry.Rect r) {
    base.store64(v + V_NEEDS, 1);
    u64 w = window_of(v);
    if (w != 0) dirty(w, rect_in_window(v, fgeometry.intersection(r, bounds(v))));
}

// Draws v and its subviews within region and clip (window coordinates)
// into cg (window coordinates).
void draw_tree(u64 v, u64 cg, geometry.Rect region, geometry.Rect clip, u32 depth) {
    if (hidden(v) || depth > 200) return;
    geometry.Rect vis = fgeometry.intersection(rect_in_window(v, bounds(v)), clip);
    geometry.Rect area = fgeometry.intersection(vis, region);
    base.store64(v + V_NEEDS, 0);
    if (fgeometry.empty(area)) return;
    geometry.Affine m = to_window(v);
    geometry.Rect local = fgeometry.intersection(map_rect(area, from_window(v)), bounds(v));
    // A view with alphaValue below 1 is drawn, with its subviews, into a
    // transparency layer composited at that alpha (as a group).
    f64 alpha = 1.0 - getf(v, V_ALPHA);
    if (alpha < 1.0) {
        bitmap.quasar_CGContextSaveGState(cg);
        bitmap.quasar_CGContextClipToRect(cg, area);
        bitmap.quasar_CGContextSetAlpha(cg, alpha);
        bitmap.quasar_CGContextBeginTransparencyLayer(cg, 0);
    }
    bitmap.quasar_CGContextSaveGState(cg);
    bitmap.quasar_CGContextClipToRect(cg, area);
    bitmap.quasar_CGContextConcatCTM(cg, m);
    u64 keep = textkit.current();
    if (keep != 0) fbase.retain(keep);
    u64 gc = textkit.quasar_NSGraphicsContext_withCGContext(textkit.context_class(), 0, cg, flipped(v) ? 1 : 0);
    textkit.set_drawing_to_screen(gc, true);
    textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, gc);
    // The view's effective appearance is the current one while it draws,
    // so system colours resolve for it.
    u64 keep_appearance = nscolor.current_appearance();
    nscolor.set_current_appearance(quasar_NSView_effectiveAppearance(v, 0));
    msg.send_rect(v, sel(msg.DRAW_RECT), local);
    nscolor.set_current_appearance(keep_appearance);
    textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, keep);
    if (keep != 0) fbase.release(keep);
    bitmap.quasar_CGContextRestoreGState(cg);
    u64 n = subview_count(v);
    for (u64 i = 0; i < n; i++) draw_tree(subview(v, i), cg, region, vis, depth + 1);
    if (alpha < 1.0) {
        bitmap.quasar_CGContextEndTransparencyLayer(cg);
        bitmap.quasar_CGContextRestoreGState(cg);
    }
}
// Redraws region (window coordinates) of w: the background, then the views.
public void redraw(u64 w, geometry.Rect region) {
    u64 cg = window_backing(w);
    if (cg == 0) return;
    geometry.Size cs = area_size(w);
    geometry.Rect all = geometry.Rect{geometry.Point{0.0, 0.0}, cs};
    geometry.Rect r = fgeometry.intersection(region, all);
    if (fgeometry.empty(r)) return;
    bitmap.quasar_CGContextSaveGState(cg);
    bitmap.quasar_CGContextClipToRect(cg, r);
    bitmap.quasar_CGContextSetBlendMode(cg, 17);
    // The background resolves in the window's appearance (its content
    // view's effective one), not the application's.
    u64 cv = base.load64(w + W_CONTENT);
    u64 keep_appearance = nscolor.current_appearance();
    if (cv != 0) nscolor.set_current_appearance(quasar_NSView_effectiveAppearance(cv, 0));
    u64 bg = base.load64(w + W_BACKGROUND);
    u64 color = bg != 0 ? bg : nscolor.system_color(9);
    bitmap.quasar_CGContextSetFillColorWithColor(cg, nscolor.cg_color(color));
    bitmap.quasar_CGContextFillRect(cg, r);
    nscolor.set_current_appearance(keep_appearance);
    bitmap.quasar_CGContextRestoreGState(cg);
    if (cv != 0) draw_tree(cv, cg, r, all, 0);
    u64 ov = 0;
    unsafe { ov = OVERLAY; }
    if (ov != 0) {
        // In window coordinates, with the content's appearance.
        bitmap.quasar_CGContextSaveGState(cg);
        bitmap.quasar_CGContextClipToRect(cg, r);
        u64 keep = textkit.current();
        if (keep != 0) fbase.retain(keep);
        u64 gc = textkit.quasar_NSGraphicsContext_withCGContext(textkit.context_class(), 0, cg, 0);
        textkit.set_drawing_to_screen(gc, true);
        textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, gc);
        u64 keep_appearance = nscolor.current_appearance();
        if (cv != 0) nscolor.set_current_appearance(quasar_NSView_effectiveAppearance(cv, 0));
        u64 y = base.call2(ov, w, cg);
        nscolor.set_current_appearance(keep_appearance);
        textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, keep);
        if (keep != 0) fbase.release(keep);
        bitmap.quasar_CGContextRestoreGState(cg);
    }
    u64 x = host(H_DRAWN, w, 0);
}
// Redraws what is dirty in w, and clears its dirty region.
public void display_if_needed(u64 w) {
    if (w == 0) return;
    u64 lf = 0;
    unsafe { lf = LAYOUT; }
    if (lf != 0) {
        u64 y = base.call1(lf, w);
    }
    if (base.load64(w + W_NEEDS) == 0) return;
    geometry.Rect d = get_rect(w, W_DIRTY);
    put_rect(w, W_DIRTY, zero());
    base.store64(w + W_NEEDS, 0);
    redraw(w, d);
}
public extern "C" void quasar_NSView_display(u64 v, u64 cmd) {
    u64 w = window_of(v);
    if (w != 0) redraw(w, rect_in_window(v, visible(v)));
}
public extern "C" void quasar_NSView_displayRect(u64 v, u64 cmd, geometry.Rect r) {
    u64 w = window_of(v);
    if (w != 0) redraw(w, rect_in_window(v, fgeometry.intersection(r, bounds(v))));
}
public extern "C" void quasar_NSView_displayIfNeeded(u64 v, u64 cmd) { display_if_needed(window_of(v)); }
public extern "C" void quasar_NSView_drawRect(u64 v, u64 cmd, geometry.Rect r) {}
// lockFocus: the view's coordinates in its window's backing (to draw
// outside drawRect:, as old programs do); unlockFocus restores the
// previous context. A view not in a window cannot be focused.
static u64[64] FOCUS = {};
static u64 NFOCUS = 0;
public extern "C" void quasar_NSView_lockFocus(u64 v, u64 cmd) {
    u64 cg = window_backing(window_of(v));
    if (cg == 0) {
        log.warn("-[NSView lockFocus]: the view is not in a window; nothing will be drawn");
        return;
    }
    unsafe {
        if (NFOCUS == 64) return;
        u64 keep = textkit.current();
        if (keep != 0) fbase.retain(keep);
        FOCUS[usize(NFOCUS)] = keep;
        NFOCUS++;
    }
    bitmap.quasar_CGContextSaveGState(cg);
    bitmap.quasar_CGContextClipToRect(cg, rect_in_window(v, visible(v)));
    bitmap.quasar_CGContextConcatCTM(cg, to_window(v));
    u64 gc = textkit.quasar_NSGraphicsContext_withCGContext(textkit.context_class(), 0, cg, flipped(v) ? 1 : 0);
    textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, gc);
}
public extern "C" void quasar_NSView_unlockFocus(u64 v, u64 cmd) {
    u64 cg = window_backing(window_of(v));
    unsafe {
        if (cg == 0 || NFOCUS == 0) return;
        NFOCUS--;
        u64 keep = FOCUS[usize(NFOCUS)];
        textkit.quasar_NSGraphicsContext_setCurrentContext(0, 0, keep);
        if (keep != 0) fbase.release(keep);
    }
    bitmap.quasar_CGContextRestoreGState(cg);
    u64 x = host(H_DRAWN, window_of(v), 0);
}
// A rep for caching r (the view's coordinates) at one pixel a point.
public extern "C" u64 quasar_NSView_bitmapImageRepForCaching(u64 v, u64 cmd, geometry.Rect r) {
    geometry.Rect w = rect_in_window(v, r);
    u64 pw = u64(w.size.width + 0.999999);
    u64 ph = u64(w.size.height + 0.999999);
    return nsimage.make_rep(pw, ph);
}
// Draws the view and its subviews in r (the view's coordinates) into rep,
// as they are in the window (without the window's background).
public extern "C" void quasar_NSView_cacheDisplayInRect(u64 v, u64 cmd, geometry.Rect r, u64 rep) {
    if (!nsimage.is_rep(rep)) return;
    u64 cg = nsimage.rep_context(rep);
    geometry.Rect area = rect_in_window(v, fgeometry.intersection(r, bounds(v)));
    bitmap.quasar_CGContextSaveGState(cg);
    bitmap.quasar_CGContextConcatCTM(cg, geometry.Affine{1.0, 0.0, 0.0, 1.0, 0.0 - area.origin.x, 0.0 - area.origin.y});
    draw_tree(v, cg, area, area, 0);
    bitmap.quasar_CGContextRestoreGState(cg);
}
public extern "C" u8 quasar_NSView_isOpaque(u64 v, u64 cmd) { return 0; }

// ---- hit testing -----------------------------------------------------------------------------

// The point must be in the frame as the superview's mouse:inRect: sees
// it (its isFlipped decides which horizontal edge is in; a view with no
// superview is in its window, which is not flipped).
public extern "C" u64 quasar_NSView_hitTest(u64 v, u64 cmd, geometry.Point p) {
    if (hidden(v)) return 0;
    u64 sup = superview(v);
    if (!fgeometry.quasar_NSMouseInRect(p, frame(v), sup != 0 && flipped(sup))) return 0;
    geometry.Point local = p;
    if (geometry.invert(to_super(v)) is some(t)) local = geometry.apply(p, t);
    u64 n = subview_count(v);
    u64 i = n;
    while (i > 0) {
        i--;
        u64 hit = msg.send_point_id(subview(v, i), sel(msg.HIT_TEST), local);
        if (hit != 0) return hit;
    }
    return v;
}
public extern "C" u8 quasar_NSView_mouseInRect(u64 v, u64 cmd, geometry.Point p, geometry.Rect r) {
    return fgeometry.quasar_NSMouseInRect(p, r, flipped(v)) ? 1 : 0;
}

// ---- small properties ------------------------------------------------------------------------

u64 swap_ivar(u64 v, u64 off, u64 val, bool copy) {
    u64 n = val;
    if (val != 0) n = copy ? msg.send0(val, sel(msg.COPY)) : fbase.retain(val);
    if (base.load64(v + off) != 0) fbase.release(base.load64(v + off));
    base.store64(v + off, n);
    return n;
}
public extern "C" u64 quasar_NSView_identifier(u64 v, u64 cmd) { return base.load64(v + V_IDENTIFIER); }
public extern "C" void quasar_NSView_setIdentifier(u64 v, u64 cmd, u64 s) { u64 x = swap_ivar(v, V_IDENTIFIER, s, true); }
public extern "C" u64 quasar_NSView_toolTip(u64 v, u64 cmd) { return base.load64(v + V_TOOLTIP); }
public extern "C" void quasar_NSView_setToolTip(u64 v, u64 cmd, u64 s) { u64 x = swap_ivar(v, V_TOOLTIP, s, true); }
public extern "C" u64 quasar_NSView_appearance(u64 v, u64 cmd) { return base.load64(v + V_APPEARANCE); }
public extern "C" void quasar_NSView_setAppearance(u64 v, u64 cmd, u64 a) {
    u64 x = swap_ivar(v, V_APPEARANCE, a, false);
    quasar_NSView_setNeedsDisplay(v, cmd, 1);
}
// The view's appearance, an ancestor's, the window's, or the current one.
public extern "C" u64 quasar_NSView_effectiveAppearance(u64 v, u64 cmd) {
    u64 x = v;
    while (x != 0) {
        if (base.load64(x + V_APPEARANCE) != 0) return base.load64(x + V_APPEARANCE);
        x = superview(x);
    }
    u64 w = window_of(v);
    if (w != 0 && base.load64(w + W_APPEARANCE) != 0) return base.load64(w + W_APPEARANCE);
    return nscolor.current_appearance();
}
public extern "C" u8 quasar_NSView_wantsLayer(u64 v, u64 cmd) { return u8(base.load64(v + V_LAYER)); }
public extern "C" void quasar_NSView_setWantsLayer(u64 v, u64 cmd, u8 b) { base.store64(v + V_LAYER, b != 0 ? 1 : 0); }
public extern "C" u64 quasar_NSView_layer(u64 v, u64 cmd) { return 0; }
public extern "C" u8 quasar_NSView_clipsToBounds(u64 v, u64 cmd) { return (base.load64(v + V_NO_CLIP) & 1) == 0 ? 1 : 0; }
public extern "C" void quasar_NSView_setClipsToBounds(u64 v, u64 cmd, u8 b) { set_flag(v, 1, b == 0); }
public void set_flag(u64 v, u64 bit, bool on) {
    u64 f = base.load64(v + V_NO_CLIP);
    base.store64(v + V_NO_CLIP, on ? (f | bit) : (f & ~bit));
}
public bool has_flag(u64 v, u64 bit) { return (base.load64(v + V_NO_CLIP) & bit) != 0; }
public extern "C" u64 quasar_NSView_nil(u64 v, u64 cmd) { return 0; }
public extern "C" f64 quasar_NSView_one(u64 v, u64 cmd) { return 1.0; }

// ---- exported symbols ---------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSResponder";
        case 1: return "_OBJC_CLASS_$_NSView";
        case 2: return "_OBJC_METACLASS_$_NSResponder";
        case 3: return "_OBJC_METACLASS_$_NSView";
        default: return "";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i < 2) return CLS[usize(i)];
        if (i < 4) return classes.isa(CLS[usize(i - 2)]);
    }
    return 0;
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(n, name(i))) return some(address(i));
    }
    return none;
}
public bool is_data(str n) { return base.same(n, name(0)) || base.same(n, name(1)) || base.same(n, name(2)) || base.same(n, name(3)); }

// ---- the key view loop (APPKIT.md A6) -----------------------------------------------------------
//
// Tab and Shift-Tab move the first responder along the window's key view
// loop. A view's nextKeyView is what was set (setNextKeyView: also sets
// the other view's previousKeyView); nextValidKeyView follows those links
// to the first view that canBecomeKeyView (accepts first responder, is not
// hidden and is in a window). Where nothing was set, the loop is the
// window's views that can become key views ordered by position: top to
// bottom, then left to right (their frames' top left corners in the
// window), as recalculateKeyViewLoop does on macOS.

public extern "C" u64 quasar_NSView_nextKeyView(u64 v, u64 cmd) { return base.load64(v + V_NEXT_KEY); }
public extern "C" u64 quasar_NSView_previousKeyView(u64 v, u64 cmd) { return base.load64(v + V_PREV_KEY); }
public extern "C" void quasar_NSView_setNextKeyView(u64 v, u64 cmd, u64 n) {
    u64 old = base.load64(v + V_NEXT_KEY);
    if (old != 0 && base.load64(old + V_PREV_KEY) == v) base.store64(old + V_PREV_KEY, 0);
    base.store64(v + V_NEXT_KEY, n);
    if (n != 0 && is_view(n)) base.store64(n + V_PREV_KEY, v);
}
public extern "C" u8 quasar_NSView_canBecomeKeyView(u64 v, u64 cmd) {
    if (window_of(v) == 0 || quasar_NSView_isHiddenOrHasHiddenAncestor(v, 0) != 0) return 0;
    return msg.send0_bool(v, fbase.sel("acceptsFirstResponder")) ? 1 : 0;
}
public extern "C" u64 quasar_NSView_focusRingType(u64 v, u64 cmd) { return base.load64(v + V_FOCUS_RING); }
public extern "C" void quasar_NSView_setFocusRingType(u64 v, u64 cmd, u64 t) { base.store64(v + V_FOCUS_RING, t); }
bool key_view_ok(u64 v) { return v != 0 && is_view(v) && msg.send0_bool(v, fbase.sel("canBecomeKeyView")); }
// The window's views in key view order (computed); n set to their number.
// The caller frees the list.
static u64 KEY_LIST = 0;
static u64 KEY_COUNT = 0;
void collect_key_views(u64 v, u32 depth) {
    if (depth > 200 || hidden(v)) return;
    if (key_view_ok(v)) {
        unsafe {
            if (KEY_COUNT % 64 == 0) {
                u64 bigger = base.mem_alloc(usize((KEY_COUNT + 64) * 8));
                if (KEY_LIST != 0) {
                    base.copy(bigger, KEY_LIST, usize(KEY_COUNT * 8));
                    base.mem_free(KEY_LIST);
                }
                KEY_LIST = bigger;
            }
            base.store64(KEY_LIST + KEY_COUNT * 8, v);
            KEY_COUNT++;
        }
    }
    u64 n = subview_count(v);
    for (u64 i = 0; i < n; i++) collect_key_views(subview(v, i), depth + 1);
}
// Whether a comes before b: higher top edge first, then the left edge.
bool key_before(u64 a, u64 b) {
    geometry.Rect ra = rect_in_window(a, bounds(a));
    geometry.Rect rb = rect_in_window(b, bounds(b));
    f64 ta = ra.origin.y + ra.size.height;
    f64 tb = rb.origin.y + rb.size.height;
    if (ta > tb + 0.5) return true;
    if (tb > ta + 0.5) return false;
    return ra.origin.x < rb.origin.x;
}
// The computed loop's view after (step 1) or before (step -1) v, or the
// first (last) when v is not in it; 0 when there is none.
u64 computed_neighbour(u64 v, i64 step) {
    u64 w = window_of(v);
    if (w == 0) return 0;
    u64 cv = base.load64(w + W_CONTENT);
    if (cv == 0) return 0;
    unsafe {
        KEY_LIST = 0;
        KEY_COUNT = 0;
    }
    collect_key_views(cv, 0);
    u64 list = 0;
    u64 n = 0;
    unsafe {
        list = KEY_LIST;
        n = KEY_COUNT;
        KEY_LIST = 0;
        KEY_COUNT = 0;
    }
    if (n == 0) return 0;
    // Insertion sort (stable: the hierarchy's order breaks ties).
    for (u64 i = 1; i < n; i++) {
        u64 x = base.load64(list + i * 8);
        u64 j = i;
        while (j > 0 && key_before(x, base.load64(list + (j - 1) * 8))) {
            base.store64(list + j * 8, base.load64(list + (j - 1) * 8));
            j--;
        }
        base.store64(list + j * 8, x);
    }
    u64 found = n;
    for (u64 i = 0; i < n; i++) {
        if (base.load64(list + i * 8) == v) found = i;
    }
    u64 r = 0;
    if (found == n) r = base.load64(list + (step > 0 ? 0 : n - 1) * 8);
    else if (n > 1 || found != 0) {
        u64 k = step > 0 ? (found + 1) % n : (found + n - 1) % n;
        r = base.load64(list + k * 8);
        if (r == v) r = 0;
    }
    base.mem_free(list);
    return r;
}
// Whether any view in v's window has an explicit key view link.
bool has_links(u64 v) { return base.load64(v + V_NEXT_KEY) != 0 || base.load64(v + V_PREV_KEY) != 0; }
public u64 valid_key_view(u64 v, bool forward) {
    u64 off = forward ? V_NEXT_KEY : V_PREV_KEY;
    if (has_links(v)) {
        u64 x = base.load64(v + off);
        u32 guard = 0;
        while (x != 0 && x != v && guard < 10000) {
            if (key_view_ok(x)) return x;
            x = base.load64(x + off);
            guard++;
        }
        if (x == v || base.load64(v + off) != 0) return 0;
    }
    return computed_neighbour(v, forward ? 1 : -1);
}
public extern "C" u64 quasar_NSView_nextValidKeyView(u64 v, u64 cmd) { return valid_key_view(v, true); }
public extern "C" u64 quasar_NSView_previousValidKeyView(u64 v, u64 cmd) { return valid_key_view(v, false); }
// The first view of w's computed loop (forward) or its last.
public u64 first_key_view(u64 w, bool forward) {
    u64 cv = base.load64(w + W_CONTENT);
    if (cv == 0) return 0;
    if (key_view_ok(cv)) return cv;
    return computed_neighbour(cv, forward ? 1 : -1);
}

// Whether a click makes a view first responder (cocoa/control.nc: not
// for buttons and other controls that are not edited, as on macOS
// without full keyboard access; they still join the key view loop).
static u64 CLICK_FOCUS = 0;
public void set_click_focus(u64 f) { unsafe { CLICK_FOCUS = f; } }
public bool focuses_on_click(u64 v) {
    u64 f = 0;
    unsafe { f = CLICK_FOCUS; }
    if (f == 0) return true;
    return base.call1(f, v) != 0;
}

// ---- installing ----------------------------------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    u64 r = fbase.define("NSResponder", root, 0, 16);
    u64 v = fbase.define("NSView", r, 0, VIEW_SIZE);
    unsafe {
        CLS[0] = r;
        CLS[1] = v;
    }
    fbase.im(r, "nextResponder", "@16@0:8", base.fn_addr(quasar_NSResponder_nextResponder));
    fbase.im(r, "setNextResponder:", "v24@0:8@16", base.fn_addr(quasar_NSResponder_setNextResponder));
    fbase.im(r, "acceptsFirstResponder", "c16@0:8", base.fn_addr(quasar_NSResponder_no));
    fbase.im(r, "becomeFirstResponder", "c16@0:8", base.fn_addr(quasar_NSResponder_yes));
    fbase.im(r, "resignFirstResponder", "c16@0:8", base.fn_addr(quasar_NSResponder_yes));
    for (u32 i = 0; i < msg.NEVENTS; i++) {
        fbase.im(r, msg.event_name(i), "v24@0:8@16", base.fn_addr(quasar_NSResponder_forward));
    }
    fbase.im(r, "noResponderFor:", "v24@0:8:16", base.fn_addr(quasar_NSResponder_noResponderFor));
    fbase.im(r, "tryToPerform:with:", "c32@0:8:16@24", base.fn_addr(quasar_NSResponder_tryToPerform));
    fbase.im(r, "doCommandBySelector:", "v24@0:8:16", base.fn_addr(quasar_NSResponder_doCommandBySelector));

    fbase.im(v, "init", "@16@0:8", base.fn_addr(quasar_NSView_init));
    fbase.im(v, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_initWithFrame));
    fbase.im(v, "dealloc", "v16@0:8", base.fn_addr(quasar_NSView_dealloc));
    fbase.im(v, "frame", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSView_frame));
    fbase.im(v, "bounds", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSView_bounds));
    fbase.im(v, "setFrame:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_setFrame));
    fbase.im(v, "setFrameOrigin:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSView_setFrameOrigin));
    fbase.im(v, "setFrameSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSView_setFrameSize));
    fbase.im(v, "setBounds:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_setBounds));
    fbase.im(v, "setBoundsOrigin:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSView_setBoundsOrigin));
    fbase.im(v, "setBoundsSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSView_setBoundsSize));
    fbase.im(v, "translateOriginToPoint:", "v32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSView_translateOriginToPoint));
    fbase.im(v, "scaleUnitSquareToSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSView_scaleUnitSquareToSize));
    fbase.im(v, "boundsRotation", "d16@0:8", base.fn_addr(quasar_NSView_boundsRotation));
    fbase.im(v, "setBoundsRotation:", "v24@0:8d16", base.fn_addr(quasar_NSView_setBoundsRotation));
    fbase.im(v, "rotateByAngle:", "v24@0:8d16", base.fn_addr(quasar_NSView_rotateByAngle));
    fbase.im(v, "frameRotation", "d16@0:8", base.fn_addr(quasar_NSView_frameRotation));
    fbase.im(v, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSResponder_no));
    fbase.im(v, "convertPoint:fromView:", "{CGPoint=dd}40@0:8{CGPoint=dd}16@32", base.fn_addr(quasar_NSView_convertPointFromView));
    fbase.im(v, "convertPoint:toView:", "{CGPoint=dd}40@0:8{CGPoint=dd}16@32", base.fn_addr(quasar_NSView_convertPointToView));
    fbase.im(v, "convertRect:fromView:", "{CGRect={CGPoint=dd}{CGSize=dd}}56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSView_convertRectFromView));
    fbase.im(v, "convertRect:toView:", "{CGRect={CGPoint=dd}{CGSize=dd}}56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSView_convertRectToView));
    fbase.im(v, "convertSize:fromView:", "{CGSize=dd}40@0:8{CGSize=dd}16@32", base.fn_addr(quasar_NSView_convertSizeFromView));
    fbase.im(v, "convertSize:toView:", "{CGSize=dd}40@0:8{CGSize=dd}16@32", base.fn_addr(quasar_NSView_convertSizeToView));
    fbase.im(v, "convertRectToBacking:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_identityRect));
    fbase.im(v, "convertRectFromBacking:", "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_identityRect));
    fbase.im(v, "backingAlignedRect:options:", "{CGRect={CGPoint=dd}{CGSize=dd}}56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48", base.fn_addr(quasar_NSView_identityRect));
    fbase.im(v, "convertPointToBacking:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSView_identityPoint));
    fbase.im(v, "convertPointFromBacking:", "{CGPoint=dd}32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSView_identityPoint));
    fbase.im(v, "resizeSubviewsWithOldSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSView_resizeSubviews));
    fbase.im(v, "resizeWithOldSuperviewSize:", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSView_resizeWithOldSuperviewSize));
    fbase.im(v, "autoresizingMask", "Q16@0:8", base.fn_addr(quasar_NSView_autoresizingMask));
    fbase.im(v, "setAutoresizingMask:", "v24@0:8Q16", base.fn_addr(quasar_NSView_setAutoresizingMask));
    fbase.im(v, "autoresizesSubviews", "c16@0:8", base.fn_addr(quasar_NSView_autoresizesSubviews));
    fbase.im(v, "setAutoresizesSubviews:", "v20@0:8c16", base.fn_addr(quasar_NSView_setAutoresizesSubviews));
    fbase.im(v, "superview", "@16@0:8", base.fn_addr(quasar_NSView_superview));
    fbase.im(v, "window", "@16@0:8", base.fn_addr(quasar_NSView_window));
    fbase.im(v, "subviews", "@16@0:8", base.fn_addr(quasar_NSView_subviews));
    fbase.im(v, "setSubviews:", "v24@0:8@16", base.fn_addr(quasar_NSView_setSubviews));
    fbase.im(v, "addSubview:", "v24@0:8@16", base.fn_addr(quasar_NSView_addSubview));
    fbase.im(v, "addSubview:positioned:relativeTo:", "v40@0:8@16q24@32", base.fn_addr(quasar_NSView_addSubviewPositioned));
    fbase.im(v, "removeFromSuperview", "v16@0:8", base.fn_addr(quasar_NSView_removeFromSuperview));
    fbase.im(v, "replaceSubview:with:", "v32@0:8@16@24", base.fn_addr(quasar_NSView_replaceSubview));
    fbase.im(v, "isDescendantOf:", "c24@0:8@16", base.fn_addr(quasar_NSView_isDescendantOf));
    fbase.im(v, "ancestorSharedWithView:", "@24@0:8@16", base.fn_addr(quasar_NSView_ancestorShared));
    fbase.im(v, "tag", "q16@0:8", base.fn_addr(quasar_NSView_tag));
    fbase.im(v, "viewWithTag:", "@24@0:8q16", base.fn_addr(quasar_NSView_viewWithTag));
    fbase.im(v, "viewWillMoveToSuperview:", "v24@0:8@16", base.fn_addr(quasar_NSView_nothing1));
    fbase.im(v, "viewWillMoveToWindow:", "v24@0:8@16", base.fn_addr(quasar_NSView_nothing1));
    fbase.im(v, "didAddSubview:", "v24@0:8@16", base.fn_addr(quasar_NSView_nothing1));
    fbase.im(v, "willRemoveSubview:", "v24@0:8@16", base.fn_addr(quasar_NSView_nothing1));
    fbase.im(v, "viewDidMoveToSuperview", "v16@0:8", base.fn_addr(quasar_NSView_nothing0));
    fbase.im(v, "viewDidMoveToWindow", "v16@0:8", base.fn_addr(quasar_NSView_nothing0));
    fbase.im(v, "updateTrackingAreas", "v16@0:8", base.fn_addr(quasar_NSView_nothing0));
    fbase.im(v, "isHidden", "c16@0:8", base.fn_addr(quasar_NSView_isHidden));
    fbase.im(v, "setHidden:", "v20@0:8c16", base.fn_addr(quasar_NSView_setHidden));
    fbase.im(v, "isHiddenOrHasHiddenAncestor", "c16@0:8", base.fn_addr(quasar_NSView_isHiddenOrHasHiddenAncestor));
    fbase.im(v, "alphaValue", "d16@0:8", base.fn_addr(quasar_NSView_alphaValue));
    fbase.im(v, "setAlphaValue:", "v24@0:8d16", base.fn_addr(quasar_NSView_setAlphaValue));
    fbase.im(v, "visibleRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSView_visibleRect));
    fbase.im(v, "needsDisplay", "c16@0:8", base.fn_addr(quasar_NSView_needsDisplay));
    fbase.im(v, "setNeedsDisplay:", "v20@0:8c16", base.fn_addr(quasar_NSView_setNeedsDisplay));
    fbase.im(v, "setNeedsDisplayInRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_setNeedsDisplayInRect));
    fbase.im(v, "display", "v16@0:8", base.fn_addr(quasar_NSView_display));
    fbase.im(v, "displayRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_displayRect));
    fbase.im(v, "displayIfNeeded", "v16@0:8", base.fn_addr(quasar_NSView_displayIfNeeded));
    fbase.im(v, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_drawRect));
    fbase.im(v, "lockFocus", "v16@0:8", base.fn_addr(quasar_NSView_lockFocus));
    fbase.im(v, "unlockFocus", "v16@0:8", base.fn_addr(quasar_NSView_unlockFocus));
    fbase.im(v, "bitmapImageRepForCachingDisplayInRect:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSView_bitmapImageRepForCaching));
    fbase.im(v, "cacheDisplayInRect:toBitmapImageRep:", "v56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSView_cacheDisplayInRect));
    fbase.im(v, "isOpaque", "c16@0:8", base.fn_addr(quasar_NSView_isOpaque));
    fbase.im(v, "hitTest:", "@32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSView_hitTest));
    fbase.im(v, "mouse:inRect:", "c64@0:8{CGPoint=dd}16{CGRect={CGPoint=dd}{CGSize=dd}}32", base.fn_addr(quasar_NSView_mouseInRect));
    fbase.im(v, "acceptsFirstMouse:", "c24@0:8@16", base.fn_addr(quasar_NSResponder_no));
    fbase.im(v, "mouseDownCanMoveWindow", "c16@0:8", base.fn_addr(quasar_NSResponder_yes));
    fbase.im(v, "needsPanelToBecomeKey", "c16@0:8", base.fn_addr(quasar_NSResponder_no));
    fbase.im(v, "inLiveResize", "c16@0:8", base.fn_addr(quasar_NSResponder_no));
    fbase.im(v, "identifier", "@16@0:8", base.fn_addr(quasar_NSView_identifier));
    fbase.im(v, "setIdentifier:", "v24@0:8@16", base.fn_addr(quasar_NSView_setIdentifier));
    fbase.im(v, "toolTip", "@16@0:8", base.fn_addr(quasar_NSView_toolTip));
    fbase.im(v, "setToolTip:", "v24@0:8@16", base.fn_addr(quasar_NSView_setToolTip));
    fbase.im(v, "appearance", "@16@0:8", base.fn_addr(quasar_NSView_appearance));
    fbase.im(v, "setAppearance:", "v24@0:8@16", base.fn_addr(quasar_NSView_setAppearance));
    fbase.im(v, "effectiveAppearance", "@16@0:8", base.fn_addr(quasar_NSView_effectiveAppearance));
    fbase.im(v, "wantsLayer", "c16@0:8", base.fn_addr(quasar_NSView_wantsLayer));
    fbase.im(v, "setWantsLayer:", "v20@0:8c16", base.fn_addr(quasar_NSView_setWantsLayer));
    fbase.im(v, "layer", "@16@0:8", base.fn_addr(quasar_NSView_layer));
    fbase.im(v, "clipsToBounds", "c16@0:8", base.fn_addr(quasar_NSView_clipsToBounds));
    fbase.im(v, "setClipsToBounds:", "v20@0:8c16", base.fn_addr(quasar_NSView_setClipsToBounds));
    fbase.im(v, "nextKeyView", "@16@0:8", base.fn_addr(quasar_NSView_nextKeyView));
    fbase.im(v, "setNextKeyView:", "v24@0:8@16", base.fn_addr(quasar_NSView_setNextKeyView));
    fbase.im(v, "previousKeyView", "@16@0:8", base.fn_addr(quasar_NSView_previousKeyView));
    fbase.im(v, "nextValidKeyView", "@16@0:8", base.fn_addr(quasar_NSView_nextValidKeyView));
    fbase.im(v, "previousValidKeyView", "@16@0:8", base.fn_addr(quasar_NSView_previousValidKeyView));
    fbase.im(v, "canBecomeKeyView", "c16@0:8", base.fn_addr(quasar_NSView_canBecomeKeyView));
    fbase.im(v, "focusRingType", "Q16@0:8", base.fn_addr(quasar_NSView_focusRingType));
    fbase.im(v, "setFocusRingType:", "v24@0:8Q16", base.fn_addr(quasar_NSView_setFocusRingType));
}
