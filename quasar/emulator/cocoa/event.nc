// emulator.cocoa.event: NSEvent, NSTrackingArea, cursor rectangles and
// NSWindow's event dispatch (docs/FRAMEWORKS.md §7c, docs/APPKIT.md A4),
// from AppKit's documentation.
//
// -[NSWindow sendEvent:]:
// - a left, right or other mouse down goes to the view hitTest: finds
//   (the content view's, with the point in window coordinates); a left
//   mouse down first makes the window key (and main) when it is not and
//   can be, and then is passed on only if the view acceptsFirstMouse:; a
//   view that acceptsFirstResponder becomes first responder;
// - the drags and the up of a button go to the view that got its down
//   (the mouse is "captured"), or are dropped when there was none;
// - mouse moved goes to the first responder when the window
//   acceptsMouseMovedEvents; scroll wheel to the view under the mouse;
// - key down, key up and flags changed go to the first responder; a key
//   down with Command is first offered to performKeyEquivalent: down
//   the view hierarchy (the menu's turn comes in A5).
// Mouse moves and drags update the tracking areas: an area whose
// rectangle (the owner view's visibleRect with NSTrackingInVisibleRect)
// the mouse enters or leaves sends mouseEntered:/mouseExited: (and
// cursorUpdate: on entering, with NSTrackingCursorUpdate) to its owner;
// with NSTrackingMouseMoved, moves inside it send mouseMoved:. During a
// drag only areas with NSTrackingEnabledDuringMouseDrag are updated. An
// area is active according to its NSTrackingActive... option (always;
// in the key window; the application is always active offscreen; when
// its view is first responder). A view's cursor rectangles set the
// cursor while the mouse is in them (the arrow elsewhere).
//
// isARepeat, characters, charactersIgnoringModifiers and keyCode raise
// NSInternalInconsistencyException for events that are not key events,
// as AppKit documents.
@mode(controlled) module emulator.cocoa.event;
import emulator.cocoa.msg;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fgeometry;
import emulator.objc.gcd;
import emulator.objc.nsobject;

static u64[2] CLS = {};   // NSEvent, NSTrackingArea
public u64 event_class() { unsafe { return CLS[0]; } }
public u64 area_class() { unsafe { return CLS[1]; } }

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }

// ---- NSEvent --------------------------------------------------------------------------------

public constexpr u64 LEFT_DOWN = 1;
public constexpr u64 LEFT_UP = 2;
public constexpr u64 RIGHT_DOWN = 3;
public constexpr u64 RIGHT_UP = 4;
public constexpr u64 MOVED = 5;
public constexpr u64 LEFT_DRAGGED = 6;
public constexpr u64 RIGHT_DRAGGED = 7;
public constexpr u64 ENTERED = 8;
public constexpr u64 EXITED = 9;
public constexpr u64 KEY_DOWN = 10;
public constexpr u64 KEY_UP = 11;
public constexpr u64 FLAGS_CHANGED = 12;
public constexpr u64 APPKIT_DEFINED = 13;
public constexpr u64 SYSTEM_DEFINED = 14;
public constexpr u64 APPLICATION_DEFINED = 15;
public constexpr u64 PERIODIC = 16;
public constexpr u64 CURSOR_UPDATE = 17;
public constexpr u64 SCROLL = 22;
public constexpr u64 OTHER_DOWN = 25;
public constexpr u64 OTHER_UP = 26;
public constexpr u64 OTHER_DRAGGED = 27;

public constexpr u64 SHIFT = 131072;
public constexpr u64 CONTROL = 262144;
public constexpr u64 OPTION = 524288;
public constexpr u64 COMMAND = 1048576;
public constexpr u64 NUMERIC_PAD = 2097152;
public constexpr u64 FUNCTION = 8388608;

// The layout: +8 type, +16 modifier flags, +24 timestamp, +32 window
// (retained), +40 window number, +48 location (2 doubles), +64
// characters, +72 characters ignoring modifiers (each retained), +80 key
// code, +88 repeat, +96 click count, +104 button, +112 deltas (3
// doubles), +136 subtype, +144 data1, +152 data2, +160 tracking area
// (retained), +168 user data, +176 event number, +184 pressure.
public constexpr u64 E_PRECISE = 192;   // 1: scrolling deltas in points (a touchpad), not lines
public constexpr u32 EVENT_SIZE = 200;
public constexpr u64 E_TYPE = 8;
public constexpr u64 E_FLAGS = 16;
public constexpr u64 E_TIME = 24;
public constexpr u64 E_WINDOW = 32;
public constexpr u64 E_NUMBER = 40;
public constexpr u64 E_LOC = 48;
public constexpr u64 E_CHARS = 64;
public constexpr u64 E_PLAIN = 72;
public constexpr u64 E_KEYCODE = 80;
public constexpr u64 E_REPEAT = 88;
public constexpr u64 E_CLICKS = 96;
public constexpr u64 E_BUTTON = 104;
public constexpr u64 E_DELTA = 112;
public constexpr u64 E_SUBTYPE = 136;
public constexpr u64 E_DATA1 = 144;
public constexpr u64 E_DATA2 = 152;
public constexpr u64 E_AREA = 160;
public constexpr u64 E_USER = 168;
public constexpr u64 E_EVENT_NUMBER = 176;
public constexpr u64 E_PRESSURE = 184;

public bool is_event(u64 o) { return o != 0 && event_class() != 0 && fbase.kind_of(o, event_class()); }
public u64 type_of(u64 e) { return base.load64(e + E_TYPE); }
public geometry.Point location(u64 e) { return geometry.Point{getf(e, E_LOC), getf(e, E_LOC + 8)}; }
public f64 now() { return f64(gcd.uptime()) / 1000000000.0; }

// The modifier flags the last events left down (the class method's).
static u64 FLAGS = 0;
public void set_current_flags(u64 f) { unsafe { FLAGS = f; } }
static i64 SERIAL = 0;

// A new event (autoreleased).
public u64 make(u64 t, geometry.Point loc, u64 flags, f64 time, u64 w) {
    u64 e = nsobject.create(event_class(), 0);
    base.store64(e + E_TYPE, t);
    base.store64(e + E_FLAGS, flags);
    setf(e, E_TIME, time);
    if (w != 0) base.store64(e + E_WINDOW, fbase.retain(w));
    base.store64(e + E_NUMBER, w == 0 ? 0 : base.load64(w + view.W_NUMBER));
    setf(e, E_LOC, loc.x);
    setf(e, E_LOC + 8, loc.y);
    unsafe {
        SERIAL++;
        base.store64(e + E_EVENT_NUMBER, u64(SERIAL));
    }
    return fbase.ar(e);
}
u64 window_for(i64 number) { return number <= 0 ? 0 : window.with_number(number); }

public extern "C" u64 quasar_NSEvent_mouseEvent(u64 c, u64 cmd, u64 t, geometry.Point loc, u64 flags, f64 time, i64 wn, u64 ctx, i64 en, i64 clicks, f32 pressure) {
    if (!is_mouse_type(t)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "+[NSEvent mouseEventWithType:...]: the type is not a mouse event type");
        return 0;
    }
    u64 e = make(t, loc, flags, time, window_for(wn));
    if (wn > 0) base.store64(e + E_NUMBER, bitcast::<u64>(wn));
    base.store64(e + E_CLICKS, bitcast::<u64>(clicks));
    base.store64(e + E_EVENT_NUMBER, bitcast::<u64>(en));
    setf(e, E_PRESSURE, f64(pressure));
    base.store64(e + E_BUTTON, t == RIGHT_DOWN || t == RIGHT_UP || t == RIGHT_DRAGGED ? 1 : (t >= OTHER_DOWN ? 2 : 0));
    return e;
}
bool is_mouse_type(u64 t) { return (t >= 1 && t <= 7) || (t >= 25 && t <= 27); }
public extern "C" u64 quasar_NSEvent_keyEvent(u64 c, u64 cmd, u64 t, geometry.Point loc, u64 flags, f64 time, i64 wn, u64 ctx, u64 chars, u64 plain, u8 rep, u16 code) {
    if (t != KEY_DOWN && t != KEY_UP && t != FLAGS_CHANGED) {
        fbase.raise(fbase.INVALID_ARGUMENT, "+[NSEvent keyEventWithType:...]: the type is not a key event type");
        return 0;
    }
    u64 e = make(t, loc, flags, time, window_for(wn));
    if (wn > 0) base.store64(e + E_NUMBER, bitcast::<u64>(wn));
    if (chars != 0) base.store64(e + E_CHARS, msg.send0(chars, msg.get(msg.COPY)));
    if (plain != 0) base.store64(e + E_PLAIN, msg.send0(plain, msg.get(msg.COPY)));
    base.store64(e + E_REPEAT, rep != 0 ? 1 : 0);
    base.store64(e + E_KEYCODE, u64(code));
    return e;
}
public extern "C" u64 quasar_NSEvent_otherEvent(u64 c, u64 cmd, u64 t, geometry.Point loc, u64 flags, f64 time, i64 wn, u64 ctx, i16 sub, i64 d1, i64 d2) {
    if (t != APPKIT_DEFINED && t != SYSTEM_DEFINED && t != APPLICATION_DEFINED && t != PERIODIC) {
        fbase.raise(fbase.INVALID_ARGUMENT, "+[NSEvent otherEventWithType:...]: the type is not an AppKit-, system- or application-defined or periodic type");
        return 0;
    }
    u64 e = make(t, loc, flags, time, window_for(wn));
    if (wn > 0) base.store64(e + E_NUMBER, bitcast::<u64>(wn));
    base.store64(e + E_SUBTYPE, bitcast::<u64>(i64(sub)));
    base.store64(e + E_DATA1, bitcast::<u64>(d1));
    base.store64(e + E_DATA2, bitcast::<u64>(d2));
    return e;
}
public extern "C" u64 quasar_NSEvent_enterExitEvent(u64 c, u64 cmd, u64 t, geometry.Point loc, u64 flags, f64 time, i64 wn, u64 ctx, i64 en, i64 tn, u64 user) {
    if (t != ENTERED && t != EXITED && t != CURSOR_UPDATE) {
        fbase.raise(fbase.INVALID_ARGUMENT, "+[NSEvent enterExitEventWithType:...]: the type is not entered, exited or cursor update");
        return 0;
    }
    u64 e = make(t, loc, flags, time, window_for(wn));
    if (wn > 0) base.store64(e + E_NUMBER, bitcast::<u64>(wn));
    base.store64(e + E_USER, user);
    return e;
}
public extern "C" void quasar_NSEvent_dealloc(u64 e, u64 cmd) {
    u64[4] offs = {E_WINDOW, E_CHARS, E_PLAIN, E_AREA};
    for (usize i = 0; i < 4; i++) {
        if (base.load64(e + offs[i]) != 0) fbase.release(base.load64(e + offs[i]));
    }
    nsobject.dispose(e);
}
public extern "C" u64 quasar_NSEvent_type(u64 e, u64 cmd) { return type_of(e); }
public extern "C" u64 quasar_NSEvent_modifierFlags(u64 e, u64 cmd) { return base.load64(e + E_FLAGS); }
public extern "C" f64 quasar_NSEvent_timestamp(u64 e, u64 cmd) { return getf(e, E_TIME); }
public extern "C" u64 quasar_NSEvent_window(u64 e, u64 cmd) { return base.load64(e + E_WINDOW); }
public extern "C" i64 quasar_NSEvent_windowNumber(u64 e, u64 cmd) { return i64(base.load64(e + E_NUMBER)); }
public extern "C" geometry.Point quasar_NSEvent_locationInWindow(u64 e, u64 cmd) { return location(e); }
bool is_key(u64 e) { u64 t = type_of(e); return t == KEY_DOWN || t == KEY_UP; }
void need_key(u64 e, str what) {
    if (!is_key(e)) fbase.raise(fbase.INTERNAL_INCONSISTENCY, what);
}
public extern "C" u64 quasar_NSEvent_characters(u64 e, u64 cmd) {
    need_key(e, "-[NSEvent characters]: not a key event");
    return base.load64(e + E_CHARS);
}
public extern "C" u64 quasar_NSEvent_charactersIgnoringModifiers(u64 e, u64 cmd) {
    need_key(e, "-[NSEvent charactersIgnoringModifiers]: not a key event");
    return base.load64(e + E_PLAIN);
}
public extern "C" u16 quasar_NSEvent_keyCode(u64 e, u64 cmd) {
    if (type_of(e) != FLAGS_CHANGED) need_key(e, "-[NSEvent keyCode]: not a key event");
    return u16(base.load64(e + E_KEYCODE));
}
public extern "C" u8 quasar_NSEvent_isARepeat(u64 e, u64 cmd) {
    need_key(e, "-[NSEvent isARepeat]: not a key event");
    return u8(base.load64(e + E_REPEAT));
}
public extern "C" i64 quasar_NSEvent_clickCount(u64 e, u64 cmd) { return bitcast::<i64>(base.load64(e + E_CLICKS)); }
public extern "C" i64 quasar_NSEvent_buttonNumber(u64 e, u64 cmd) { return i64(base.load64(e + E_BUTTON)); }
public extern "C" f64 quasar_NSEvent_deltaX(u64 e, u64 cmd) { return getf(e, E_DELTA); }
public extern "C" u8 quasar_NSEvent_precise(u64 e, u64 cmd) { return base.load64(e + E_PRECISE) != 0 ? 1 : 0; }
public extern "C" f64 quasar_NSEvent_deltaY(u64 e, u64 cmd) { return getf(e, E_DELTA + 8); }
public extern "C" f64 quasar_NSEvent_deltaZ(u64 e, u64 cmd) { return getf(e, E_DELTA + 16); }
public extern "C" u8 quasar_NSEvent_no(u64 e, u64 cmd) { return 0; }
public extern "C" i16 quasar_NSEvent_subtype(u64 e, u64 cmd) { return i16(bitcast::<i64>(base.load64(e + E_SUBTYPE))); }
public extern "C" i64 quasar_NSEvent_data1(u64 e, u64 cmd) { return bitcast::<i64>(base.load64(e + E_DATA1)); }
public extern "C" i64 quasar_NSEvent_data2(u64 e, u64 cmd) { return bitcast::<i64>(base.load64(e + E_DATA2)); }
public extern "C" u64 quasar_NSEvent_trackingArea(u64 e, u64 cmd) { return base.load64(e + E_AREA); }
public extern "C" u64 quasar_NSEvent_userData(u64 e, u64 cmd) { return base.load64(e + E_USER); }
public extern "C" i64 quasar_NSEvent_eventNumber(u64 e, u64 cmd) { return bitcast::<i64>(base.load64(e + E_EVENT_NUMBER)); }
public extern "C" f32 quasar_NSEvent_pressure(u64 e, u64 cmd) { return f32(getf(e, E_PRESSURE)); }
public extern "C" u64 quasar_NSEvent_nil(u64 e, u64 cmd) { return 0; }
public extern "C" u64 quasar_NSEvent_classModifierFlags(u64 c, u64 cmd) { unsafe { return FLAGS; } }
static f64 MOUSE_X = 0.0;
static f64 MOUSE_Y = 0.0;
static u64 BUTTONS = 0;
public void set_mouse(geometry.Point screen, u64 buttons) {
    unsafe {
        MOUSE_X = screen.x;
        MOUSE_Y = screen.y;
        BUTTONS = buttons;
    }
}
public extern "C" geometry.Point quasar_NSEvent_mouseLocation(u64 c, u64 cmd) { unsafe { return geometry.Point{MOUSE_X, MOUSE_Y}; } }
public extern "C" u64 quasar_NSEvent_pressedMouseButtons(u64 c, u64 cmd) { unsafe { return BUTTONS; } }
public extern "C" f64 quasar_NSEvent_doubleClickInterval(u64 c, u64 cmd) { return 0.5; }
public extern "C" f64 quasar_NSEvent_keyRepeatDelay(u64 c, u64 cmd) { return 0.5; }
public extern "C" f64 quasar_NSEvent_keyRepeatInterval(u64 c, u64 cmd) { return 0.083; }
public extern "C" u64 quasar_NSEvent_description(u64 e, u64 cmd) {
    return description_of(e, location(e));
}
extern "C" { c_int snprintf(u8* buf, usize n, const c_char* fmt, ...); }
u64 description_of(u64 e, geometry.Point p) {
    u8[160] b = {};
    unsafe {
        c_int n = snprintf(&mut b[0], 160, c"NSEvent: type=%lu loc=(%g,%g) flags=0x%lx win=%lu", type_of(e), p.x, p.y, base.load64(e + E_FLAGS), base.load64(e + E_NUMBER));
        return fbase.ar(string.from_bytes(u64(addr(&b[0])), usize(n), string.ENC_UTF8));
    }
}

// ---- local monitors ----------------------------------------------------------------------
//
// Each monitor is an object holding the mask and the handler block; the
// application runs them on the events it dequeues (cocoa/application.nc).
static u64[64] MONITORS = {};   // retained monitor objects (NSArray of [mask, block])
static u64 NMONITORS = 0;
public u64 monitor_count() { unsafe { return NMONITORS; } }
public u64 monitor_at(u64 i) { unsafe { return MONITORS[usize(i)]; } }
public extern "C" u64 quasar_NSEvent_addLocalMonitor(u64 c, u64 cmd, u64 mask, u64 block) {
    if (block == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSEvent addLocalMonitorForEventsMatchingMask:handler:]: nil handler");
    unsafe {
        if (NMONITORS == 64) return 0;
        u64 m = msg.send1(fbase.cls(fbase.NSNUMBER), fbase.sel("numberWithUnsignedLongLong:"), mask);
        u64 b = msg.send0(block, msg.get(msg.COPY));
        u64[2] items = {m, b};
        u64 pair = msg.send2(fbase.cls(fbase.NSARRAY), fbase.sel("arrayWithObjects:count:"), u64(addr(&items[0])), 2);
        fbase.release(b);
        fbase.retain(pair);
        MONITORS[usize(NMONITORS)] = pair;
        NMONITORS++;
        return pair;
    }
}
public extern "C" void quasar_NSEvent_removeMonitor(u64 c, u64 cmd, u64 m) {
    unsafe {
        for (u64 i = 0; i < NMONITORS; i++) {
            if (MONITORS[usize(i)] == m) {
                for (u64 k = i; k + 1 < NMONITORS; k++) MONITORS[usize(k)] = MONITORS[usize(k + 1)];
                NMONITORS--;
                fbase.release(m);
                return;
            }
        }
    }
}
// Global monitors see other applications' events: there are none
// offscreen; nil is returned, as for an application without access.
public extern "C" u64 quasar_NSEvent_addGlobalMonitor(u64 c, u64 cmd, u64 mask, u64 block) { return 0; }

// ---- NSTrackingArea ---------------------------------------------------------------------------
//
// +8 rect (4 doubles), +40 options, +48 owner (zeroing weak), +56 user
// info (retained), +64 1 while the mouse is inside, +72 the view it was
// added to.
public constexpr u64 T_RECT = 8;
public constexpr u64 T_OPTIONS = 40;
public constexpr u64 T_OWNER = 48;
public constexpr u64 T_INFO = 56;
public constexpr u64 T_INSIDE = 64;
public constexpr u64 T_VIEW = 72;
public constexpr u64 ENTERED_EXITED = 1;
public constexpr u64 MOUSE_MOVED = 2;
public constexpr u64 CURSOR = 4;
public constexpr u64 WHEN_FIRST_RESPONDER = 16;
public constexpr u64 IN_KEY_WINDOW = 32;
public constexpr u64 IN_ACTIVE_APP = 64;
public constexpr u64 ALWAYS = 128;
public constexpr u64 ASSUME_INSIDE = 256;
public constexpr u64 IN_VISIBLE_RECT = 512;
public constexpr u64 DURING_DRAG = 1024;

public extern "C" u64 quasar_NSTrackingArea_init(u64 a, u64 cmd, geometry.Rect r, u64 opts, u64 owner, u64 info) {
    if ((opts & (WHEN_FIRST_RESPONDER | IN_KEY_WINDOW | IN_ACTIVE_APP | ALWAYS)) == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTrackingArea initWithRect:options:owner:userInfo:]: the options name none of the NSTrackingActive... kinds");
        return 0;
    }
    view.put_rect(a, T_RECT, r);
    base.store64(a + T_OPTIONS, opts);
    u64 x = arc.quasar_objc_storeWeak(a + T_OWNER, owner);
    if (info != 0) base.store64(a + T_INFO, fbase.retain(info));
    base.store64(a + T_INSIDE, (opts & ASSUME_INSIDE) != 0 ? 1 : 0);
    return a;
}
public extern "C" void quasar_NSTrackingArea_dealloc(u64 a, u64 cmd) {
    arc.quasar_objc_destroyWeak(a + T_OWNER);
    if (base.load64(a + T_INFO) != 0) fbase.release(base.load64(a + T_INFO));
    nsobject.dispose(a);
}
public extern "C" void quasar_NSTrackingArea_rect(u64 out, u64 a, u64 cmd) { unsafe { base.copy(out, a + T_RECT, 32); } }
public extern "C" u64 quasar_NSTrackingArea_options(u64 a, u64 cmd) { return base.load64(a + T_OPTIONS); }
public extern "C" u64 quasar_NSTrackingArea_owner(u64 a, u64 cmd) { return base.load64(a + T_OWNER); }
public extern "C" u64 quasar_NSTrackingArea_userInfo(u64 a, u64 cmd) { return base.load64(a + T_INFO); }

u64 view_list(u64 v, u64 off) {
    if (base.load64(v + off) == 0) base.store64(v + off, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    return base.load64(v + off);
}
public extern "C" void quasar_NSView_addTrackingArea(u64 v, u64 cmd, u64 a) {
    if (a == 0) return;
    base.store64(a + T_VIEW, v);
    u64 x = msg.send1(view_list(v, view.V_TRACKING), msg.get(msg.ADD_OBJECT), a);
}
public extern "C" void quasar_NSView_removeTrackingArea(u64 v, u64 cmd, u64 a) {
    u64 l = base.load64(v + view.V_TRACKING);
    if (l == 0 || a == 0) return;
    base.store64(a + T_VIEW, 0);
    u64 x = msg.send1(l, msg.get(msg.REMOVE_OBJECT), a);
}
public extern "C" u64 quasar_NSView_trackingAreas(u64 v, u64 cmd) {
    u64 l = base.load64(v + view.V_TRACKING);
    if (l == 0) return msg.send0(fbase.cls(fbase.NSARRAY), msg.get(msg.ARRAY));
    return msg.send1(fbase.cls(fbase.NSARRAY), msg.get(msg.ARRAY_WITH_ARRAY), l);
}
// Cursor rectangles: pairs [NSValue rect, cursor] in the view.
public extern "C" void quasar_NSView_addCursorRect(u64 v, u64 cmd, geometry.Rect r, u64 cursor) {
    if (cursor == 0) return;
    u64 val = msg_value_rect(r);
    u64[2] items = {val, cursor};
    u64 pair = msg.send2(fbase.cls(fbase.NSARRAY), fbase.sel("arrayWithObjects:count:"), u64(addr(&items[0])), 2);
    u64 x = msg.send1(view_list(v, view.V_CURSOR_RECTS), msg.get(msg.ADD_OBJECT), pair);
}
extern "C" u64 quasar_event_stub_value(u64 c, u64 s, geometry.Rect r) { return 0; }
u64 msg_value_rect(geometry.Rect r) {
    u64 c = fbase.cls(fbase.NSVALUE);
    u64 s = fbase.sel("valueWithRect:");
    @callconv(c) u64 fn(u64, u64, geometry.Rect) f = quasar_event_stub_value;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(c, s);
        return f(c, s, r);
    }
}
extern "C" void quasar_event_stub_rect_value(u64 out, u64 o, u64 s) {}
geometry.Rect rect_of_value(u64 v) {
    geometry.Rect r = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    u64 s = fbase.sel("rectValue");
    @callconv(c) void fn(u64, u64, u64) f = quasar_event_stub_rect_value;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(v, s);
        f(u64(addr(&mut r)), v, s);
    }
    return r;
}
public extern "C" void quasar_NSView_discardCursorRects(u64 v, u64 cmd) {
    u64 l = base.load64(v + view.V_CURSOR_RECTS);
    if (l != 0) {
        u64 x = msg.send0(l, fbase.sel("removeAllObjects"));
    }
}
public extern "C" void quasar_NSView_removeCursorRect(u64 v, u64 cmd, geometry.Rect r, u64 cursor) {
    u64 l = base.load64(v + view.V_CURSOR_RECTS);
    if (l == 0) return;
    u64 n = msg.send0(l, msg.get(msg.COUNT));
    u64 i = n;
    while (i > 0) {
        i--;
        u64 pair = msg.send1(l, msg.get(msg.OBJECT_AT_INDEX), i);
        geometry.Rect x = rect_of_value(msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 0));
        if (msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 1) == cursor && fgeometry.quasar_NSEqualRects(x, r)) {
            u64 y = msg.send1(l, fbase.sel("removeObjectAtIndex:"), i);
        }
    }
}
// Re-asks every view of w for its cursor rectangles.
public void reset_cursor_rects(u64 v) {
    if (v == 0) return;
    quasar_NSView_discardCursorRects(v, 0);
    u64 x = msg.send0(v, fbase.sel("resetCursorRects"));
    u64 n = view.subview_count(v);
    for (u64 i = 0; i < n; i++) reset_cursor_rects(view.subview(v, i));
}
public extern "C" void quasar_NSWindow_invalidateCursorRectsForView(u64 w, u64 cmd, u64 v) {
    if (v != 0) {
        quasar_NSView_discardCursorRects(v, 0);
        u64 x = msg.send0(v, fbase.sel("resetCursorRects"));
    }
}
public extern "C" void quasar_NSWindow_resetCursorRects(u64 w, u64 cmd) { reset_cursor_rects(base.load64(w + view.W_CONTENT)); }

// The cursor for p (window coordinates): the frontmost cursor rectangle
// holding it, among the visible views.
u64 cursor_at(u64 v, geometry.Point p) {
    if (view.hidden(v)) return 0;
    u64 n = view.subview_count(v);
    u64 i = n;
    while (i > 0) {
        i--;
        u64 c = cursor_at(view.subview(v, i), p);
        if (c != 0) return c;
    }
    u64 l = base.load64(v + view.V_CURSOR_RECTS);
    if (l == 0) return 0;
    geometry.Rect vis = view.rect_in_window(v, view.visible(v));
    u64 k = msg.send0(l, msg.get(msg.COUNT));
    for (u64 j = 0; j < k; j++) {
        u64 pair = msg.send1(l, msg.get(msg.OBJECT_AT_INDEX), j);
        geometry.Rect r = view.rect_in_window(v, rect_of_value(msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 0)));
        r = fgeometry.intersection(r, vis);
        if (fgeometry.quasar_NSMouseInRect(p, r, false)) return msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 1);
    }
    return 0;
}
void update_cursor(u64 w, geometry.Point p) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv == 0) return;
    u64 c = cursor_at(cv, p);
    u64 cur = c != 0 ? c : window.system_cursor(0);
    if (cur != window.current_cursor()) window.quasar_NSCursor_set(cur, 0);
}

// ---- tracking --------------------------------------------------------------------------------

bool area_active(u64 a, u64 w) {
    u64 o = base.load64(a + T_OPTIONS);
    if ((o & ALWAYS) != 0 || (o & IN_ACTIVE_APP) != 0) return true;
    if ((o & IN_KEY_WINDOW) != 0) return window.key_window() == w;
    if ((o & WHEN_FIRST_RESPONDER) != 0) return base.load64(w + view.W_FIRST) == base.load64(a + T_VIEW);
    return false;
}
// Sends owner a tracking event of type t (entered, exited, moved, cursor update).
void track_send(u64 a, u64 w, u64 t, geometry.Point p, u64 flags, str sel) {
    u64 e = make(t, p, flags, now(), w);
    base.store64(e + E_AREA, fbase.retain(a));
    base.store64(e + E_USER, base.load64(a + T_INFO));
    u64 owner = base.load64(a + T_OWNER);
    if (owner != 0) {
        u64 x = msg.send1(owner, fbase.sel(sel), e);
    }
}
void track_view(u64 v, u64 w, geometry.Point p, u64 flags, bool dragging) {
    if (view.hidden(v)) return;
    u64 l = base.load64(v + view.V_TRACKING);
    if (l != 0) {
        fbase.retain(l);
        u64 copy = msg.send1(fbase.cls(fbase.NSARRAY), msg.get(msg.ARRAY_WITH_ARRAY), l);
        u64 n = msg.send0(copy, msg.get(msg.COUNT));
        for (u64 i = 0; i < n; i++) {
            u64 a = msg.send1(copy, msg.get(msg.OBJECT_AT_INDEX), i);
            u64 o = base.load64(a + T_OPTIONS);
            if (dragging && (o & DURING_DRAG) == 0) continue;
            if (!area_active(a, w)) continue;
            geometry.Rect r = view.get_rect(a, T_RECT);
            if ((o & IN_VISIBLE_RECT) != 0) r = view.visible(v);
            geometry.Rect wr = fgeometry.intersection(view.rect_in_window(v, r), view.rect_in_window(v, view.visible(v)));
            bool inside = fgeometry.quasar_NSMouseInRect(p, wr, false);
            bool was = base.load64(a + T_INSIDE) != 0;
            if (inside != was) {
                base.store64(a + T_INSIDE, inside ? 1 : 0);
                if ((o & ENTERED_EXITED) != 0) track_send(a, w, inside ? ENTERED : EXITED, p, flags, inside ? "mouseEntered:" : "mouseExited:");
                if (inside && (o & CURSOR) != 0) track_send(a, w, CURSOR_UPDATE, p, flags, "cursorUpdate:");
            } else if (inside && (o & MOUSE_MOVED) != 0) {
                track_send(a, w, MOVED, p, flags, "mouseMoved:");
            }
        }
        fbase.release(l);
    }
    u64 k = view.subview_count(v);
    for (u64 i = 0; i < k; i++) track_view(view.subview(v, i), w, p, flags, dragging);
}
public void track(u64 w, geometry.Point p, u64 flags, bool dragging) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv != 0) track_view(cv, w, p, flags, dragging);
    update_cursor(w, p);
}

// ---- -[NSWindow sendEvent:] -------------------------------------------------------------------

u64 hit(u64 w, geometry.Point p) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv == 0) return 0;
    return msg.send_point_id(cv, msg.get(msg.HIT_TEST), p);
}
// performKeyEquivalent: down the hierarchy: the view's subviews first
// (front to back), then the view; YES stops.
public extern "C" u8 quasar_NSView_performKeyEquivalent(u64 v, u64 cmd, u64 e) {
    u64 n = view.subview_count(v);
    u64 i = n;
    while (i > 0) {
        i--;
        u64 s = view.subview(v, i);
        if (!view.hidden(s) && msg.send1_bool(s, cmd, e)) return 1;
    }
    return 0;
}
public extern "C" u8 quasar_NSWindow_performKeyEquivalent(u64 w, u64 cmd, u64 e) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv == 0) return 0;
    return msg.send1_bool(cv, cmd, e) ? 1 : 0;
}
void mouse_down(u64 w, u64 e, str sel) {
    if (view.bar_mouse(w, e)) return;
    geometry.Point p = location(e);
    u64 v = hit(w, p);
    bool was_key = window.key_window() == w;
    if (type_of(e) == LEFT_DOWN && !was_key) {
        // A panel that becomes key only if needed takes the click without
        // becoming key, unless the view needs it (a text field).
        u64 only = fbase.sel("becomesKeyOnlyIfNeeded");
        if (msg.responds(w, only) && msg.send0_bool(w, only) && (v == 0 || !msg.send0_bool(v, fbase.sel("needsPanelToBecomeKey")))) {
            window.quasar_NSWindow_orderFront(w, 0, 0);
        } else {
            window.quasar_NSWindow_makeKeyAndOrderFront(w, 0, 0);
            if (v != 0 && !msg.send1_bool(v, fbase.sel("acceptsFirstMouse:"), e)) return;
        }
    }
    if (v == 0) return;
    if (view.focuses_on_click(v) && msg.send0_bool(v, fbase.sel("acceptsFirstResponder"))) window.quasar_NSWindow_makeFirstResponder(w, 0, v);
    u64 old = base.load64(w + view.W_MOUSE_VIEW);
    base.store64(w + view.W_MOUSE_VIEW, fbase.retain(v));
    if (old != 0) fbase.release(old);
    u64 x = msg.send1(v, fbase.sel(sel), e);
}
void mouse_captured(u64 w, u64 e, str sel, bool release) {
    u64 v = base.load64(w + view.W_MOUSE_VIEW);
    if (v == 0) return;
    fbase.retain(v);
    if (release) {
        base.store64(w + view.W_MOUSE_VIEW, 0);
        fbase.release(v);
    }
    u64 x = msg.send1(v, fbase.sel(sel), e);
    fbase.release(v);
}
public extern "C" void quasar_NSWindow_sendEvent(u64 w, u64 cmd, u64 e) {
    if (e == 0) return;
    u64 t = type_of(e);
    geometry.Point p = location(e);
    if (base.load64(w + view.W_IGNORES_MOUSE) != 0 && (is_mouse_type(t) || t == SCROLL || t == MOVED)) return;
    if (is_mouse_type(t) || t == MOVED || t == SCROLL) {
        setf(w, view.W_MOUSE, p.x);
        setf(w, view.W_MOUSE + 8, p.y);
    }
    fbase.retain(w);
    u64 flags = base.load64(e + E_FLAGS);
    if (t == LEFT_DOWN) {
        mouse_down(w, e, "mouseDown:");
    } else if (t == RIGHT_DOWN) {
        mouse_down(w, e, "rightMouseDown:");
    } else if (t == OTHER_DOWN) {
        mouse_down(w, e, "otherMouseDown:");
    } else if (t == LEFT_DRAGGED) {
        track(w, p, flags, true);
        mouse_captured(w, e, "mouseDragged:", false);
    } else if (t == RIGHT_DRAGGED) {
        mouse_captured(w, e, "rightMouseDragged:", false);
    } else if (t == OTHER_DRAGGED) {
        mouse_captured(w, e, "otherMouseDragged:", false);
    } else if (t == LEFT_UP) {
        mouse_captured(w, e, "mouseUp:", true);
        track(w, p, flags, false);
    } else if (t == RIGHT_UP) {
        mouse_captured(w, e, "rightMouseUp:", true);
    } else if (t == OTHER_UP) {
        mouse_captured(w, e, "otherMouseUp:", true);
    } else if (t == MOVED) {
        track(w, p, flags, false);
        if (base.load64(w + view.W_MOVED_EVENTS) != 0) {
            u64 x = msg.send1(base.load64(w + view.W_FIRST), fbase.sel("mouseMoved:"), e);
        }
    } else if (t == SCROLL) {
        u64 v = hit(w, p);
        if (v != 0) {
            u64 x = msg.send1(v, fbase.sel("scrollWheel:"), e);
        }
    } else if (t == KEY_DOWN) {
        bool handled = false;
        if ((flags & COMMAND) != 0) handled = msg.send1_bool(w, fbase.sel("performKeyEquivalent:"), e);
        // Then the main menu (AppKit asks the key window first).
        if (!handled && (flags & (COMMAND | CONTROL)) != 0) handled = view.menu_key(e);
        if (!handled) {
            u64 x = msg.send1(base.load64(w + view.W_FIRST), fbase.sel("keyDown:"), e);
        }
    } else if (t == KEY_UP) {
        u64 x = msg.send1(base.load64(w + view.W_FIRST), fbase.sel("keyUp:"), e);
    } else if (t == FLAGS_CHANGED) {
        u64 x = msg.send1(base.load64(w + view.W_FIRST), fbase.sel("flagsChanged:"), e);
    }
    fbase.release(w);
}
// -[NSWindow keyDown:]: the end of the chain for keys. Tab and Shift-Tab
// (or backtab) move along the key view loop; other keys are offered to
// performKeyEquivalent: (a default button's Return, a cancel button's
// Escape: APPKIT.md A6); what nothing takes beeps.
public extern "C" void quasar_NSWindow_keyDown(u64 w, u64 cmd, u64 e) {
    u64 chars = base.load64(e + E_CHARS);
    u32 c = 0;
    if (chars != 0 && string.quasar_CFStringGetLength(chars) == 1) c = u32(string.quasar_CFStringGetCharacterAtIndex(chars, 0));
    u64 flags = base.load64(e + E_FLAGS);
    if (c == 9 && (flags & (COMMAND | CONTROL | OPTION)) == 0) {
        u64 x = msg.send1(w, fbase.sel((flags & SHIFT) != 0 ? "selectPreviousKeyView:" : "selectNextKeyView:"), 0);
        return;
    }
    if (c == 0x19) {
        u64 x = msg.send1(w, fbase.sel("selectPreviousKeyView:"), 0);
        return;
    }
    if ((flags & COMMAND) == 0 && msg.send1_bool(w, fbase.sel("performKeyEquivalent:"), e)) return;
    // Keys without Command or Control (function keys, Escape) may be the
    // main menu's key equivalents too.
    if ((flags & (COMMAND | CONTROL)) == 0 && view.menu_key(e)) return;
    u64 x = msg.send1(w, fbase.sel("noResponderFor:"), msg.get(msg.KEY_DOWN));
}

// ---- exported symbols ---------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSEvent";
        case 1: return "_OBJC_CLASS_$_NSTrackingArea";
        case 2: return "_OBJC_METACLASS_$_NSEvent";
        case 3: return "_OBJC_METACLASS_$_NSTrackingArea";
        default: return "";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i < 2) return CLS[usize(i)];
        if (i < 4) return CLS[usize(i - 2)] == 0 ? 0 : classes.isa(CLS[usize(i - 2)]);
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

// ---- installing ----------------------------------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    u64 e = fbase.define("NSEvent", root, 0, EVENT_SIZE);
    u64 t = fbase.define("NSTrackingArea", root, 0, 80);
    unsafe {
        CLS[0] = e;
        CLS[1] = t;
    }
    fbase.cm(e, "mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:", "@80@0:8Q16{CGPoint=dd}24Q40d48q56@64q72q80f88", base.fn_addr(quasar_NSEvent_mouseEvent));
    fbase.cm(e, "keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:", "@92@0:8Q16{CGPoint=dd}24Q40d48q56@64@72@80c88S92", base.fn_addr(quasar_NSEvent_keyEvent));
    fbase.cm(e, "otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:", "@88@0:8Q16{CGPoint=dd}24Q40d48q56@64s72q76q84", base.fn_addr(quasar_NSEvent_otherEvent));
    fbase.cm(e, "enterExitEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:trackingNumber:userData:", "@88@0:8Q16{CGPoint=dd}24Q40d48q56@64q72q80^v88", base.fn_addr(quasar_NSEvent_enterExitEvent));
    fbase.im(e, "dealloc", "v16@0:8", base.fn_addr(quasar_NSEvent_dealloc));
    fbase.im(e, "type", "Q16@0:8", base.fn_addr(quasar_NSEvent_type));
    fbase.im(e, "modifierFlags", "Q16@0:8", base.fn_addr(quasar_NSEvent_modifierFlags));
    fbase.im(e, "timestamp", "d16@0:8", base.fn_addr(quasar_NSEvent_timestamp));
    fbase.im(e, "window", "@16@0:8", base.fn_addr(quasar_NSEvent_window));
    fbase.im(e, "windowNumber", "q16@0:8", base.fn_addr(quasar_NSEvent_windowNumber));
    fbase.im(e, "locationInWindow", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSEvent_locationInWindow));
    fbase.im(e, "characters", "@16@0:8", base.fn_addr(quasar_NSEvent_characters));
    fbase.im(e, "charactersIgnoringModifiers", "@16@0:8", base.fn_addr(quasar_NSEvent_charactersIgnoringModifiers));
    fbase.im(e, "keyCode", "S16@0:8", base.fn_addr(quasar_NSEvent_keyCode));
    fbase.im(e, "isARepeat", "c16@0:8", base.fn_addr(quasar_NSEvent_isARepeat));
    fbase.im(e, "clickCount", "q16@0:8", base.fn_addr(quasar_NSEvent_clickCount));
    fbase.im(e, "buttonNumber", "q16@0:8", base.fn_addr(quasar_NSEvent_buttonNumber));
    fbase.im(e, "deltaX", "d16@0:8", base.fn_addr(quasar_NSEvent_deltaX));
    fbase.im(e, "deltaY", "d16@0:8", base.fn_addr(quasar_NSEvent_deltaY));
    fbase.im(e, "deltaZ", "d16@0:8", base.fn_addr(quasar_NSEvent_deltaZ));
    fbase.im(e, "scrollingDeltaX", "d16@0:8", base.fn_addr(quasar_NSEvent_deltaX));
    fbase.im(e, "scrollingDeltaY", "d16@0:8", base.fn_addr(quasar_NSEvent_deltaY));
    fbase.im(e, "hasPreciseScrollingDeltas", "c16@0:8", base.fn_addr(quasar_NSEvent_precise));
    fbase.im(e, "isDirectionInvertedFromDevice", "c16@0:8", base.fn_addr(quasar_NSEvent_no));
    fbase.im(e, "subtype", "s16@0:8", base.fn_addr(quasar_NSEvent_subtype));
    fbase.im(e, "data1", "q16@0:8", base.fn_addr(quasar_NSEvent_data1));
    fbase.im(e, "data2", "q16@0:8", base.fn_addr(quasar_NSEvent_data2));
    fbase.im(e, "trackingArea", "@16@0:8", base.fn_addr(quasar_NSEvent_trackingArea));
    fbase.im(e, "userData", "^v16@0:8", base.fn_addr(quasar_NSEvent_userData));
    fbase.im(e, "eventNumber", "q16@0:8", base.fn_addr(quasar_NSEvent_eventNumber));
    fbase.im(e, "pressure", "f16@0:8", base.fn_addr(quasar_NSEvent_pressure));
    fbase.im(e, "CGEvent", "^{__CGEvent=}16@0:8", base.fn_addr(quasar_NSEvent_nil));
    fbase.im(e, "description", "@16@0:8", base.fn_addr(quasar_NSEvent_description));
    fbase.cm(e, "modifierFlags", "Q16@0:8", base.fn_addr(quasar_NSEvent_classModifierFlags));
    fbase.cm(e, "mouseLocation", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSEvent_mouseLocation));
    fbase.cm(e, "pressedMouseButtons", "Q16@0:8", base.fn_addr(quasar_NSEvent_pressedMouseButtons));
    fbase.cm(e, "doubleClickInterval", "d16@0:8", base.fn_addr(quasar_NSEvent_doubleClickInterval));
    fbase.cm(e, "keyRepeatDelay", "d16@0:8", base.fn_addr(quasar_NSEvent_keyRepeatDelay));
    fbase.cm(e, "keyRepeatInterval", "d16@0:8", base.fn_addr(quasar_NSEvent_keyRepeatInterval));
    fbase.cm(e, "addLocalMonitorForEventsMatchingMask:handler:", "@32@0:8Q16@?24", base.fn_addr(quasar_NSEvent_addLocalMonitor));
    fbase.cm(e, "addGlobalMonitorForEventsMatchingMask:handler:", "@32@0:8Q16@?24", base.fn_addr(quasar_NSEvent_addGlobalMonitor));
    fbase.cm(e, "removeMonitor:", "v24@0:8@16", base.fn_addr(quasar_NSEvent_removeMonitor));

    fbase.im(t, "initWithRect:options:owner:userInfo:", "@64@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48@56@64", base.fn_addr(quasar_NSTrackingArea_init));
    fbase.im(t, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTrackingArea_dealloc));
    fbase.im(t, "rect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSTrackingArea_rect));
    fbase.im(t, "options", "Q16@0:8", base.fn_addr(quasar_NSTrackingArea_options));
    fbase.im(t, "owner", "@16@0:8", base.fn_addr(quasar_NSTrackingArea_owner));
    fbase.im(t, "userInfo", "@16@0:8", base.fn_addr(quasar_NSTrackingArea_userInfo));

    u64 v = view.view_class();
    fbase.im(v, "addTrackingArea:", "v24@0:8@16", base.fn_addr(quasar_NSView_addTrackingArea));
    fbase.im(v, "removeTrackingArea:", "v24@0:8@16", base.fn_addr(quasar_NSView_removeTrackingArea));
    fbase.im(v, "trackingAreas", "@16@0:8", base.fn_addr(quasar_NSView_trackingAreas));
    fbase.im(v, "addCursorRect:cursor:", "v56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSView_addCursorRect));
    fbase.im(v, "removeCursorRect:cursor:", "v56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSView_removeCursorRect));
    fbase.im(v, "discardCursorRects", "v16@0:8", base.fn_addr(quasar_NSView_discardCursorRects));
    fbase.im(v, "resetCursorRects", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    fbase.im(v, "performKeyEquivalent:", "c24@0:8@16", base.fn_addr(quasar_NSView_performKeyEquivalent));
    u64 w = window.window_class();
    fbase.im(w, "sendEvent:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_sendEvent));
    fbase.im(w, "performKeyEquivalent:", "c24@0:8@16", base.fn_addr(quasar_NSWindow_performKeyEquivalent));
    fbase.im(w, "keyDown:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_keyDown));
    fbase.im(w, "invalidateCursorRectsForView:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_invalidateCursorRectsForView));
    fbase.im(w, "resetCursorRects", "v16@0:8", base.fn_addr(quasar_NSWindow_resetCursorRects));
}
