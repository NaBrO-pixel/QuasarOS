// emulator.cocoa.drag: drag and drop between the views of an application
// (docs/FRAMEWORKS.md §7i, docs/APPKIT.md A8), from AppKit's
// documentation: NSDraggingItem, NSDraggingSession, the
// NSDraggingSource and NSDraggingDestination protocols, and NSView's
// registerForDraggedTypes: and beginDraggingSessionWithItems:event:
// source:.
//
// Beginning a session writes the items' pasteboard writers (strings and
// URLs: NSPasteboard's writeObjects:) to the drag pasteboard
// (NSPasteboardNameDrag) and sends the source
// draggingSession:willBeginAtPoint:. Until the mouse button goes up the
// session takes the left mouse's drags and its up (they no longer reach
// the views); Escape cancels it. At each drag the source is sent
// draggingSession:movedToPoint: and the destination is found: the
// frontmost view under the pointer (in any of the application's
// windows with the offscreen backend, whose window frames are known; in
// the window the drag is in with GTK) that registered a type the
// pasteboard has, or one of its superviews that did. A new destination
// is sent draggingEntered:, the same one draggingUpdated: (without it,
// the operation draggingEntered: answered stays), the one left
// draggingExited:. The operation is the destination's answer limited to
// the source's draggingSession:sourceOperationMaskForDraggingContext:
// (NSDraggingContextWithinApplication), the first of Copy, Link,
// Generic, Private, Move, Delete when several remain. At the up, a
// destination with an operation is sent prepareForDragOperation: (YES
// when not implemented), then performDragOperation: (NO when not
// implemented), then concludeDragOperation:; the operation is None if
// one of them said NO. The destination is sent draggingEnded:, and the
// source draggingSession:endedAtPoint:operation:. The destinations get
// an object conforming to NSDraggingInfo: draggingPasteboard,
// draggingLocation (in the destination's window), draggingSource,
// draggingSourceOperationMask, draggingDestinationWindow,
// draggingSequenceNumber, numberOfValidItemsForDrop.
//
// Not done: drags between applications and between the windows of one
// application on the desktop (GTK's drag and drop: planned), the
// dragging image (not drawn), NSWindow as a destination,
// enumerateDraggingItems..., draggingFormation, springs-loading, file
// promises, the deprecated dragImage:at:offset:... and
// NSDraggingDestination's wantsPeriodicDraggingUpdates, and drops into
// text fields and text views by default.
@mode(controlled) module emulator.cocoa.drag;
import emulator.cocoa.application;
import emulator.cocoa.event;
import emulator.cocoa.gtkwin;
import emulator.cocoa.msg;
import emulator.cocoa.pasteboard;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

static u64[3] CLS = {};   // NSDraggingItem, NSDraggingSession, _QuasarDraggingInfo
u64 sel(str s) { return fbase.sel(s); }

public constexpr u64 OP_NONE = 0;
public constexpr u64 OP_COPY = 1;
public constexpr u64 OP_LINK = 2;
public constexpr u64 OP_GENERIC = 4;
public constexpr u64 OP_PRIVATE = 8;
public constexpr u64 OP_MOVE = 16;
public constexpr u64 OP_DELETE = 32;
public constexpr u64 CONTEXT_OUTSIDE = 0;
public constexpr u64 CONTEXT_WITHIN = 1;

void swap(u64 o, u64 off, u64 v) {
    u64 old = base.load64(o + off);
    base.store64(o + off, v != 0 ? fbase.retain(v) : 0);
    if (old != 0) fbase.release(old);
}
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
u64 count(u64 a) { return a != 0 ? msg.send0(a, msg.get(msg.COUNT)) : 0; }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }

// Sends with points: [o s:a point:p], [o s:a point:p op:n].
void send_id_point(u64 o, u64 s, u64 a, geometry.Point p) {
    @callconv(c) void fn(u64, u64, u64, geometry.Point) f = quasar_drag_stub_id_point;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(o, s);
        f(o, s, a, p);
    }
}
void send_id_point_u64(u64 o, u64 s, u64 a, geometry.Point p, u64 n) {
    @callconv(c) void fn(u64, u64, u64, geometry.Point, u64) f = quasar_drag_stub_id_point_u64;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(o, s);
        f(o, s, a, p, n);
    }
}
public extern "C" void quasar_drag_stub_id_point(u64 o, u64 s, u64 a, geometry.Point p) {}
public extern "C" void quasar_drag_stub_id_point_u64(u64 o, u64 s, u64 a, geometry.Point p, u64 n) {}

// ---- NSDraggingItem -------------------------------------------------------------------------

constexpr u64 I_ITEM = 8;      // the pasteboard writer (retained)
constexpr u64 I_FRAME = 16;    // draggingFrame (4 doubles)
constexpr u64 I_CONTENTS = 48; // the image (retained; not drawn)
constexpr u32 I_SIZE = 56;

public extern "C" u64 quasar_NSDraggingItem_init(u64 d, u64 cmd, u64 writer) {
    if (writer == 0) {
        fbase.release(d);
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDraggingItem initWithPasteboardWriter:]: nil pasteboard writer");
        return 0;
    }
    swap(d, I_ITEM, writer);
    return d;
}
public extern "C" void quasar_NSDraggingItem_dealloc(u64 d, u64 cmd) {
    swap(d, I_ITEM, 0);
    swap(d, I_CONTENTS, 0);
    nsobject.dispose(d);
}
public extern "C" u64 quasar_NSDraggingItem_item(u64 d, u64 cmd) { return base.load64(d + I_ITEM); }
public extern "C" void quasar_NSDraggingItem_frame(u64 out, u64 d, u64 cmd) {
    for (u64 k = 0; k < 4; k++) base.store64(out + 8 * k, base.load64(d + I_FRAME + 8 * k));
}
void put_frame(u64 d, geometry.Rect r) {
    setf(d, I_FRAME, r.origin.x);
    setf(d, I_FRAME + 8, r.origin.y);
    setf(d, I_FRAME + 16, r.size.width);
    setf(d, I_FRAME + 24, r.size.height);
}
public extern "C" void quasar_NSDraggingItem_setFrame(u64 d, u64 cmd, geometry.Rect r) { put_frame(d, r); }
public extern "C" void quasar_NSDraggingItem_setFrameContents(u64 d, u64 cmd, geometry.Rect r, u64 contents) {
    put_frame(d, r);
    swap(d, I_CONTENTS, contents);
}

// ---- NSDraggingSession and the dragging info ---------------------------------------------------

constexpr u64 S_PASTEBOARD = 8;
constexpr u64 S_SEQUENCE = 16;
constexpr u64 S_LOCATION = 24;   // screen (2 doubles)
constexpr u64 S_SOURCE = 40;     // retained while the session runs
constexpr u64 S_ITEMS = 48;      // NSArray (retained)
constexpr u64 S_WINDOW = 56;     // the source's window (retained)
constexpr u64 S_TARGET = 64;     // the destination view (retained), or 0
constexpr u64 S_OP = 72;         // the destination's operation, limited to the source's mask
constexpr u64 S_TARGET_WINDOW = 80;
constexpr u64 S_INFO = 88;       // the _QuasarDraggingInfo (retained)
constexpr u64 S_VALID = 96;      // numberOfValidItemsForDrop
constexpr u64 S_TARGET_POINT = 104;   // in the destination's window (2 doubles)
constexpr u32 S_SIZE = 120;
constexpr u64 INFO_SESSION = 8;  // the session (not retained)
constexpr u32 INFO_SIZE = 16;

static u64 SESSION = 0;     // the session running (retained), or 0
static u64 SEQUENCE = 0;

public extern "C" u64 quasar_NSDraggingSession_pasteboard(u64 s, u64 cmd) { return base.load64(s + S_PASTEBOARD); }
public extern "C" i64 quasar_NSDraggingSession_sequence(u64 s, u64 cmd) { return bitcast::<i64>(base.load64(s + S_SEQUENCE)); }
public extern "C" geometry.Point quasar_NSDraggingSession_location(u64 s, u64 cmd) { return geometry.Point{getf(s, S_LOCATION), getf(s, S_LOCATION + 8)}; }
public extern "C" void quasar_NSDraggingSession_dealloc(u64 s, u64 cmd) {
    u64[6] offs = {S_PASTEBOARD, S_SOURCE, S_ITEMS, S_WINDOW, S_TARGET, S_INFO};
    for (usize i = 0; i < 6; i++) swap(s, offs[i], 0);
    nsobject.dispose(s);
}
u64 session_of(u64 info) { return base.load64(info + INFO_SESSION); }
public extern "C" u64 quasar_DraggingInfo_pasteboard(u64 i, u64 cmd) { return base.load64(session_of(i) + S_PASTEBOARD); }
public extern "C" geometry.Point quasar_DraggingInfo_location(u64 i, u64 cmd) {
    u64 s = session_of(i);
    return geometry.Point{getf(s, S_TARGET_POINT), getf(s, S_TARGET_POINT + 8)};
}
public extern "C" u64 quasar_DraggingInfo_source(u64 i, u64 cmd) { return base.load64(session_of(i) + S_SOURCE); }
public extern "C" u64 quasar_DraggingInfo_mask(u64 i, u64 cmd) { return source_mask(session_of(i)); }
public extern "C" u64 quasar_DraggingInfo_window(u64 i, u64 cmd) { return base.load64(session_of(i) + S_TARGET_WINDOW); }
public extern "C" i64 quasar_DraggingInfo_sequence(u64 i, u64 cmd) { return bitcast::<i64>(base.load64(session_of(i) + S_SEQUENCE)); }
public extern "C" i64 quasar_DraggingInfo_valid(u64 i, u64 cmd) { return bitcast::<i64>(base.load64(session_of(i) + S_VALID)); }
public extern "C" void quasar_DraggingInfo_setValid(u64 i, u64 cmd, i64 n) { base.store64(session_of(i) + S_VALID, bitcast::<u64>(n)); }

u64 source_mask(u64 s) {
    u64 src = base.load64(s + S_SOURCE);
    u64 q = sel("draggingSession:sourceOperationMaskForDraggingContext:");
    if (src == 0 || !msg.responds(src, q)) return OP_NONE;
    return msg.send2(src, q, s, CONTEXT_WITHIN);
}
// The operation: the answer limited to the mask, the first that remains.
u64 limit(u64 answer, u64 mask) {
    u64 both = answer & mask;
    u64[6] order = {OP_COPY, OP_LINK, OP_GENERIC, OP_PRIVATE, OP_MOVE, OP_DELETE};
    for (usize i = 0; i < 6; i++) {
        if ((both & order[i]) != 0) return order[i];
    }
    return OP_NONE;
}

// ---- NSView ---------------------------------------------------------------------------------

static u8 TYPES_KEY = 0;
u64 types_key() { unsafe { return u64(addr(&TYPES_KEY)); } }
public extern "C" void quasar_NSView_registerForDraggedTypes(u64 v, u64 cmd, u64 types) {
    u64 now = arc.quasar_objc_getAssociatedObject(v, types_key());
    u64 all = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    if (now != 0) u64 x = msg.send1(all, sel("addObjectsFromArray:"), now);
    for (u64 i = 0; i < count(types); i++) {
        if (!msg.send1_bool(all, sel("containsObject:"), at(types, i))) u64 y = msg.send1(all, msg.get(msg.ADD_OBJECT), at(types, i));
    }
    arc.quasar_objc_setAssociatedObject(v, types_key(), all, 1);   // retained
}
public extern "C" void quasar_NSView_unregisterDraggedTypes(u64 v, u64 cmd) { arc.quasar_objc_setAssociatedObject(v, types_key(), 0, 1); }
public extern "C" u64 quasar_NSView_registeredDraggedTypes(u64 v, u64 cmd) {
    u64 t = arc.quasar_objc_getAssociatedObject(v, types_key());
    return t != 0 ? msg.send1(fbase.cls(fbase.NSARRAY), msg.get(msg.ARRAY_WITH_ARRAY), t) : msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
}

public extern "C" u64 quasar_NSView_beginDraggingSession(u64 v, u64 cmd, u64 items, u64 e, u64 source) {
    if (source == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSView beginDraggingSessionWithItems:event:source:]: nil source");
    if (count(items) == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSView beginDraggingSessionWithItems:event:source:]: no dragging items");
    u64 w = msg.send0(v, sel("window"));
    if (w == 0 || e == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSView beginDraggingSessionWithItems:event:source:]: the view has no window, or no event");
    unsafe {
        if (SESSION != 0) fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSView beginDraggingSessionWithItems:event:source:]: a dragging session is running");
    }
    u64 pb = msg.send1(pasteboard.pasteboard_class(), sel("pasteboardWithName:"), pasteboard.type_string(9));
    i64 c = bitcast::<i64>(msg.send0(pb, sel("clearContents")));
    u64 writers = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    for (u64 i = 0; i < count(items); i++) u64 x = msg.send1(writers, msg.get(msg.ADD_OBJECT), msg.send0(at(items, i), sel("item")));
    u64 y = msg.send1(pb, sel("writeObjects:"), writers);
    u64 s = nsobject.create(class_at(1), 0);
    swap(s, S_PASTEBOARD, pb);
    unsafe {
        SEQUENCE = SEQUENCE + 1;
        base.store64(s + S_SEQUENCE, SEQUENCE);
    }
    swap(s, S_SOURCE, source);
    swap(s, S_ITEMS, msg.send1(fbase.cls(fbase.NSARRAY), msg.get(msg.ARRAY_WITH_ARRAY), items));
    swap(s, S_WINDOW, w);
    base.store64(s + S_VALID, count(items));
    u64 info = nsobject.create(class_at(2), 0);
    base.store64(info + INFO_SESSION, s);
    base.store64(s + S_INFO, info);
    geometry.Point p = window.quasar_NSWindow_convertPointToScreen(w, 0, event.location(e));
    setf(s, S_LOCATION, p.x);
    setf(s, S_LOCATION + 8, p.y);
    unsafe { SESSION = s; }   // the reference made by create
    u64 q = sel("draggingSession:willBeginAtPoint:");
    if (msg.responds(source, q)) send_id_point(source, q, s, p);
    return s;
}
u64 class_at(usize i) { unsafe { return CLS[i]; } }

// ---- the session's events (cocoa/application.nc) ------------------------------------------------

// The frontmost view under the screen point p that takes the
// pasteboard's types, and its window.
u64 types_meet(u64 v, u64 have) {
    u64 t = arc.quasar_objc_getAssociatedObject(v, types_key());
    for (u64 i = 0; i < count(t); i++) {
        if (msg.send1_bool(have, sel("containsObject:"), at(t, i))) return 1;
    }
    return 0;
}
u64 destination_in(u64 w, geometry.Point p, u64 have) {
    if (w == 0 || base.load64(w + view.W_VISIBLE) == 0) return 0;
    geometry.Point local = window.quasar_NSWindow_convertPointFromScreen(w, 0, p);
    geometry.Rect c = window.content_rect(w);
    if (local.x < 0.0 || local.y < 0.0 || local.x >= c.size.width || local.y >= c.size.height) return 0;
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv == 0) return 0;
    u64 v = msg.send_point_id(cv, msg.get(msg.HIT_TEST), local);
    while (v != 0) {
        if (types_meet(v, have) != 0) return v;
        v = view.superview(v);
    }
    return 0;
}
void find_destination(u64 s, u64 ew, geometry.Point p, u64& target, u64& tw) {
    *target = 0;
    *tw = 0;
    u64 have = msg.send0(base.load64(s + S_PASTEBOARD), sel("types"));
    if (gtkwin.connected()) {
        *target = destination_in(ew, p, have);
        if (*target != 0) *tw = ew;
        return;
    }
    for (u64 i = 0; window.window_at(i) != 0; i++) {
        u64 w = window.window_at(i);
        geometry.Rect f = window.frame(w);
        if (base.load64(w + view.W_VISIBLE) == 0) continue;
        if (p.x < f.origin.x || p.y < f.origin.y || p.x >= f.origin.x + f.size.width || p.y >= f.origin.y + f.size.height) continue;
        *target = destination_in(w, p, have);
        if (*target != 0) *tw = w;
        return;   // the frontmost window under the point
    }
}
void moved(u64 s, u64 ew, geometry.Point p) {
    setf(s, S_LOCATION, p.x);
    setf(s, S_LOCATION + 8, p.y);
    u64 src = base.load64(s + S_SOURCE);
    u64 q = sel("draggingSession:movedToPoint:");
    if (msg.responds(src, q)) send_id_point(src, q, s, p);
    u64 target = 0;
    u64 tw = 0;
    find_destination(s, ew, p, &mut target, &mut tw);
    u64 info = base.load64(s + S_INFO);
    u64 old = base.load64(s + S_TARGET);
    if (tw != 0) {
        geometry.Point local = window.quasar_NSWindow_convertPointFromScreen(tw, 0, p);
        setf(s, S_TARGET_POINT, local.x);
        setf(s, S_TARGET_POINT + 8, local.y);
    }
    if (target != old) {
        if (old != 0) {
            fbase.retain(old);
            if (msg.responds(old, sel("draggingExited:"))) u64 x = msg.send1(old, sel("draggingExited:"), info);
            fbase.release(old);
        }
        swap(s, S_TARGET, target);
        base.store64(s + S_TARGET_WINDOW, tw);
        base.store64(s + S_OP, OP_NONE);
        if (target != 0 && msg.responds(target, sel("draggingEntered:"))) {
            base.store64(s + S_OP, limit(msg.send1(target, sel("draggingEntered:"), info), source_mask(s)));
        }
        return;
    }
    if (target != 0 && msg.responds(target, sel("draggingUpdated:"))) {
        base.store64(s + S_OP, limit(msg.send1(target, sel("draggingUpdated:"), info), source_mask(s)));
    }
}
void finish(u64 s, geometry.Point p, bool drop) {
    u64 info = base.load64(s + S_INFO);
    u64 target = base.load64(s + S_TARGET);
    u64 op = base.load64(s + S_OP);
    if (target != 0) fbase.retain(target);
    if (target != 0 && drop && op != OP_NONE) {
        bool ok = true;
        if (msg.responds(target, sel("prepareForDragOperation:"))) ok = msg.send1_bool(target, sel("prepareForDragOperation:"), info);
        if (ok) ok = msg.responds(target, sel("performDragOperation:")) && msg.send1_bool(target, sel("performDragOperation:"), info);
        if (ok && msg.responds(target, sel("concludeDragOperation:"))) u64 x = msg.send1(target, sel("concludeDragOperation:"), info);
        if (!ok) op = OP_NONE;
    } else {
        op = OP_NONE;
        if (target != 0 && msg.responds(target, sel("draggingExited:"))) u64 x = msg.send1(target, sel("draggingExited:"), info);
    }
    if (target != 0 && msg.responds(target, sel("draggingEnded:"))) u64 x = msg.send1(target, sel("draggingEnded:"), info);
    if (target != 0) fbase.release(target);
    unsafe { SESSION = 0; }
    // The mouse down's view no longer waits for its up.
    u64 w = base.load64(s + S_WINDOW);
    u64 mv = base.load64(w + view.W_MOUSE_VIEW);
    if (mv != 0) {
        base.store64(w + view.W_MOUSE_VIEW, 0);
        fbase.release(mv);
    }
    u64 src = base.load64(s + S_SOURCE);
    u64 q = sel("draggingSession:endedAtPoint:operation:");
    if (msg.responds(src, q)) send_id_point_u64(src, q, s, p, op);
    swap(s, S_TARGET, 0);
    base.store64(s + S_TARGET_WINDOW, 0);
    fbase.release(s);
}
// The application's event hook: 1 when the session took the event.
public extern "C" u64 quasar_drag_event(u64 e, u64 w) {
    u64 s = 0;
    unsafe { s = SESSION; }
    if (s == 0) return 0;
    u64 t = event.type_of(e);
    if (t == event.KEY_DOWN && base.load64(e + event.E_KEYCODE) == 53) {   // Escape
        finish(s, geometry.Point{getf(s, S_LOCATION), getf(s, S_LOCATION + 8)}, false);
        return 1;
    }
    if (t != event.LEFT_DRAGGED && t != event.LEFT_UP) return 0;
    u64 ew = w != 0 ? w : base.load64(s + S_WINDOW);
    geometry.Point p = window.quasar_NSWindow_convertPointToScreen(ew, 0, event.location(e));
    fbase.retain(s);
    moved(s, ew, p);
    if (t == event.LEFT_UP) finish(s, p, true);
    fbase.release(s);
    return 1;
}

// ---- exported symbols -----------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSDraggingItem";
        case 1: return "_OBJC_METACLASS_$_NSDraggingItem";
        case 2: return "_OBJC_CLASS_$_NSDraggingSession";
        case 3: return "_OBJC_METACLASS_$_NSDraggingSession";
        default: return "";
    }
}
public u64 address(u32 i) {
    if (i >= COUNT) return 0;
    u64 c = class_at(usize(i / 2));
    if (c == 0) return 0;
    return i % 2 == 0 ? c : classes.isa(c);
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

public void install() {
    u64 o = nsobject.class_object();
    u64 it = fbase.define("NSDraggingItem", o, 0, I_SIZE);
    u64 se = fbase.define("NSDraggingSession", o, 0, S_SIZE);
    u64 inf = fbase.define("_QuasarDraggingInfo", o, 0, INFO_SIZE);
    unsafe {
        CLS[0] = it;
        CLS[1] = se;
        CLS[2] = inf;
    }
    fbase.im(it, "initWithPasteboardWriter:", "@24@0:8@16", base.fn_addr(quasar_NSDraggingItem_init));
    fbase.im(it, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDraggingItem_dealloc));
    fbase.im(it, "item", "@16@0:8", base.fn_addr(quasar_NSDraggingItem_item));
    fbase.im(it, "draggingFrame", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSDraggingItem_frame));
    fbase.im(it, "setDraggingFrame:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSDraggingItem_setFrame));
    fbase.im(it, "setDraggingFrame:contents:", "v56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSDraggingItem_setFrameContents));
    fbase.im(se, "draggingPasteboard", "@16@0:8", base.fn_addr(quasar_NSDraggingSession_pasteboard));
    fbase.im(se, "draggingSequenceNumber", "q16@0:8", base.fn_addr(quasar_NSDraggingSession_sequence));
    fbase.im(se, "draggingLocation", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSDraggingSession_location));
    fbase.im(se, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDraggingSession_dealloc));
    fbase.im(inf, "draggingPasteboard", "@16@0:8", base.fn_addr(quasar_DraggingInfo_pasteboard));
    fbase.im(inf, "draggingLocation", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_DraggingInfo_location));
    fbase.im(inf, "draggingSource", "@16@0:8", base.fn_addr(quasar_DraggingInfo_source));
    fbase.im(inf, "draggingSourceOperationMask", "Q16@0:8", base.fn_addr(quasar_DraggingInfo_mask));
    fbase.im(inf, "draggingDestinationWindow", "@16@0:8", base.fn_addr(quasar_DraggingInfo_window));
    fbase.im(inf, "draggingSequenceNumber", "q16@0:8", base.fn_addr(quasar_DraggingInfo_sequence));
    fbase.im(inf, "numberOfValidItemsForDrop", "q16@0:8", base.fn_addr(quasar_DraggingInfo_valid));
    fbase.im(inf, "setNumberOfValidItemsForDrop:", "v24@0:8q16", base.fn_addr(quasar_DraggingInfo_setValid));
    u64 v = classes.find_class("NSView");
    fbase.im(v, "registerForDraggedTypes:", "v24@0:8@16", base.fn_addr(quasar_NSView_registerForDraggedTypes));
    fbase.im(v, "unregisterDraggedTypes", "v16@0:8", base.fn_addr(quasar_NSView_unregisterDraggedTypes));
    fbase.im(v, "registeredDraggedTypes", "@16@0:8", base.fn_addr(quasar_NSView_registeredDraggedTypes));
    fbase.im(v, "beginDraggingSessionWithItems:event:source:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSView_beginDraggingSession));
    application.set_drag_hook(base.fn_addr(quasar_drag_event));
}
