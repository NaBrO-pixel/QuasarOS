// emulator.cocoa.msg: messages from AppKit's code to objects, with the
// argument and result types dispatch.send0/1/2 do not cover (structures
// and doubles), so that methods a program overrides (drawRect:, hitTest:,
// setFrameSize:, ...) are reached (docs/APPKIT.md AD-12). Each call looks
// the implementation up as objc_msgSend would and calls it with the C ABI.
@mode(controlled) module emulator.cocoa.msg;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.objc.dispatch;
import emulator.objc.fbase;

public u64 sel(str s) { return fbase.sel(s); }
// The implementation of s for o, as objc_msgSend finds it.
public u64 imp(u64 o, u64 s) { return dispatch.imp_for(o, s); }
public u64 send0(u64 o, u64 s) { return dispatch.send0(o, s); }
public u64 send1(u64 o, u64 s, u64 a) { return dispatch.send1(o, s, a); }
public u64 send2(u64 o, u64 s, u64 a, u64 b) { return dispatch.send2(o, s, a, b); }
// A BOOL result (the low byte).
public bool send0_bool(u64 o, u64 s) { return o != 0 && (dispatch.send0(o, s) & 0xff) != 0; }
public bool send1_bool(u64 o, u64 s, u64 a) { return o != 0 && (dispatch.send1(o, s, a) & 0xff) != 0; }
// Whether o answers s (no forwarding).
// Whether o answers s, asked as AppKit asks delegates: by sending
// respondsToSelector: (so an override is honoured), or from its methods
// when it has no respondsToSelector:.
static u64 RESPONDS = 0;
public bool responds(u64 o, u64 s) {
    if (o == 0) return false;
    u64 rs = 0;
    unsafe {
        if (RESPONDS == 0) RESPONDS = fbase.sel("respondsToSelector:");
        rs = RESPONDS;
    }
    if (dispatch.responds(o, rs) == 0) return dispatch.responds(o, s) != 0;
    return (dispatch.send1(o, rs, s) & 0xff) != 0;
}

extern "C" void quasar_msg_stub_rect(u64 o, u64 s, geometry.Rect r) {}
extern "C" void quasar_msg_stub_size(u64 o, u64 s, geometry.Size z) {}
extern "C" void quasar_msg_stub_point(u64 o, u64 s, geometry.Point p) {}
extern "C" u64 quasar_msg_stub_point_id(u64 o, u64 s, geometry.Point p) { return 0; }
extern "C" u64 quasar_msg_stub_rect_id(u64 o, u64 s, geometry.Rect r, u64 a) { return 0; }
extern "C" geometry.Size quasar_msg_stub_id_size_size(u64 o, u64 s, u64 a, geometry.Size z) { return z; }
extern "C" u8 quasar_msg_stub_point_bool(u64 o, u64 s, geometry.Point p) { return 0; }
extern "C" void quasar_msg_stub_double(u64 o, u64 s, f64 d) {}
extern "C" f64 quasar_msg_stub_ret_double(u64 o, u64 s) { return 0.0; }
extern "C" geometry.Size quasar_msg_stub_ret_size(u64 o, u64 s) { return geometry.Size{0.0, 0.0}; }
extern "C" void quasar_msg_stub_rect_ret(u64 out, u64 o, u64 s) {}
extern "C" u64 quasar_msg_stub_3(u64 o, u64 s, u64 a, u64 b, u64 c) { return 0; }
extern "C" f64 quasar_msg_stub_2_ret_double(u64 o, u64 s, u64 a, u64 b) { return 0.0; }

// [o s:rect] (void).
public void send_rect(u64 o, u64 s, geometry.Rect r) {
    if (o == 0) return;
    @callconv(c) void fn(u64, u64, geometry.Rect) f = quasar_msg_stub_rect;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        f(o, s, r);
    }
}
// [o s:size] (void).
public void send_size(u64 o, u64 s, geometry.Size z) {
    if (o == 0) return;
    @callconv(c) void fn(u64, u64, geometry.Size) f = quasar_msg_stub_size;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        f(o, s, z);
    }
}
// [o s:point] (void).
public void send_point(u64 o, u64 s, geometry.Point p) {
    if (o == 0) return;
    @callconv(c) void fn(u64, u64, geometry.Point) f = quasar_msg_stub_point;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        f(o, s, p);
    }
}
// [o s:point] returning an object.
public u64 send_point_id(u64 o, u64 s, geometry.Point p) {
    if (o == 0) return 0;
    @callconv(c) u64 fn(u64, u64, geometry.Point) f = quasar_msg_stub_point_id;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, p);
    }
}
// [o s:point] returning a BOOL.
public bool send_point_bool(u64 o, u64 s, geometry.Point p) {
    if (o == 0) return false;
    @callconv(c) u8 fn(u64, u64, geometry.Point) f = quasar_msg_stub_point_bool;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, p) != 0;
    }
}
// [o s:a size:z] returning a size (windowWillResize:toSize:).
public geometry.Size send_id_size_size(u64 o, u64 s, u64 a, geometry.Size z) {
    if (o == 0) return z;
    @callconv(c) geometry.Size fn(u64, u64, u64, geometry.Size) f = quasar_msg_stub_id_size_size;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, a, z);
    }
}
// [o s:d] (void, a double).
public void send_double(u64 o, u64 s, f64 d) {
    if (o == 0) return;
    @callconv(c) void fn(u64, u64, f64) f = quasar_msg_stub_double;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        f(o, s, d);
    }
}
// [o s:a b:b c:c] (integer and pointer arguments).
public u64 send3(u64 o, u64 s, u64 a, u64 b, u64 c) {
    if (o == 0) return 0;
    @callconv(c) u64 fn(u64, u64, u64, u64, u64) f = quasar_msg_stub_3;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, a, b, c);
    }
}
// [o s:a b:b] returning a double.
public f64 send2_ret_double(u64 o, u64 s, u64 a, u64 b) {
    if (o == 0) return 0.0;
    @callconv(c) f64 fn(u64, u64, u64, u64) f = quasar_msg_stub_2_ret_double;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, a, b);
    }
}
// [o s] returning a double.
public f64 send_ret_double(u64 o, u64 s) {
    if (o == 0) return 0.0;
    @callconv(c) f64 fn(u64, u64) f = quasar_msg_stub_ret_double;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s);
    }
}
// [o s] returning a size (two doubles, in registers).
public geometry.Size send_ret_size(u64 o, u64 s) {
    if (o == 0) return geometry.Size{0.0, 0.0};
    @callconv(c) geometry.Size fn(u64, u64) f = quasar_msg_stub_ret_size;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s);
    }
}
// [o s] returning a rectangle (a structure returned in memory: the
// implementation takes the result's address first, as objc_msgSend_stret).
public geometry.Rect send_ret_rect(u64 o, u64 s) {
    geometry.Rect r = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{0.0, 0.0}};
    if (o == 0) return r;
    @callconv(c) void fn(u64, u64, u64) f = quasar_msg_stub_rect_ret;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        f(u64(addr(&mut r)), o, s);
    }
    return r;
}

// ---- selectors AppKit sends -----------------------------------------------------------------
//
// Interned on first use (not while the classes are being installed, when
// the selector table's lock is held).

public constexpr u32 KEY_DOWN = 0;
public constexpr u32 NO_RESPONDER_FOR = 1;
public constexpr u32 IS_FLIPPED = 2;
public constexpr u32 COUNT = 3;
public constexpr u32 OBJECT_AT_INDEX = 4;
public constexpr u32 INIT_WITH_FRAME = 5;
public constexpr u32 SET_FRAME_ORIGIN = 6;
public constexpr u32 SET_FRAME_SIZE = 7;
public constexpr u32 RESIZE_SUBVIEWS = 8;
public constexpr u32 RESIZE_WITH_OLD = 9;
public constexpr u32 ARRAY = 10;
public constexpr u32 ARRAY_WITH_ARRAY = 11;
public constexpr u32 VIEW_WILL_MOVE_TO_WINDOW = 12;
public constexpr u32 VIEW_DID_MOVE_TO_WINDOW = 13;
public constexpr u32 UPDATE_TRACKING_AREAS = 14;
public constexpr u32 VIEW_WILL_MOVE_TO_SUPERVIEW = 15;
public constexpr u32 ALLOC = 16;
public constexpr u32 INIT = 17;
public constexpr u32 ADD_OBJECT = 18;
public constexpr u32 INSERT_OBJECT_AT_INDEX = 19;
public constexpr u32 VIEW_DID_MOVE_TO_SUPERVIEW = 20;
public constexpr u32 DID_ADD_SUBVIEW = 21;
public constexpr u32 INDEX_OF_OBJECT = 22;
public constexpr u32 WILL_REMOVE_SUBVIEW = 23;
public constexpr u32 REMOVE_OBJECT = 24;
public constexpr u32 TAG = 25;
public constexpr u32 DRAW_RECT = 26;
public constexpr u32 HIT_TEST = 27;
public constexpr u32 COPY = 28;
public constexpr u32 SET_FRAME = 29;
constexpr u32 NSELS = 30;
str<'static> sel_name(u32 i) {
    switch (i) {
        case 0: return "keyDown:";
        case 1: return "noResponderFor:";
        case 2: return "isFlipped";
        case 3: return "count";
        case 4: return "objectAtIndex:";
        case 5: return "initWithFrame:";
        case 6: return "setFrameOrigin:";
        case 7: return "setFrameSize:";
        case 8: return "resizeSubviewsWithOldSize:";
        case 9: return "resizeWithOldSuperviewSize:";
        case 10: return "array";
        case 11: return "arrayWithArray:";
        case 12: return "viewWillMoveToWindow:";
        case 13: return "viewDidMoveToWindow";
        case 14: return "updateTrackingAreas";
        case 15: return "viewWillMoveToSuperview:";
        case 16: return "alloc";
        case 17: return "init";
        case 18: return "addObject:";
        case 19: return "insertObject:atIndex:";
        case 20: return "viewDidMoveToSuperview";
        case 21: return "didAddSubview:";
        case 22: return "indexOfObject:";
        case 23: return "willRemoveSubview:";
        case 24: return "removeObject:";
        case 25: return "tag";
        case 26: return "drawRect:";
        case 27: return "hitTest:";
        case 28: return "copy";
        case 29: return "setFrame:";
        default: return "";
    }
}
static u64[30] SELS = {};
public u64 get(u32 i) {
    unsafe {
        if (SELS[usize(i)] == 0) SELS[usize(i)] = fbase.sel(sel_name(i));
        return SELS[usize(i)];
    }
}
// The event messages NSResponder passes on.
public constexpr u32 NEVENTS = 24;
public str<'static> event_name(u32 i) {
    switch (i) {
        case 0: return "mouseDown:";
        case 1: return "mouseUp:";
        case 2: return "mouseDragged:";
        case 3: return "mouseMoved:";
        case 4: return "mouseEntered:";
        case 5: return "mouseExited:";
        case 6: return "rightMouseDown:";
        case 7: return "rightMouseUp:";
        case 8: return "rightMouseDragged:";
        case 9: return "otherMouseDown:";
        case 10: return "otherMouseUp:";
        case 11: return "otherMouseDragged:";
        case 12: return "keyDown:";
        case 13: return "keyUp:";
        case 14: return "flagsChanged:";
        case 15: return "scrollWheel:";
        case 16: return "cursorUpdate:";
        case 17: return "magnifyWithEvent:";
        case 18: return "rotateWithEvent:";
        case 19: return "swipeWithEvent:";
        case 20: return "smartMagnifyWithEvent:";
        case 21: return "pressureChangeWithEvent:";
        case 22: return "tabletPoint:";
        case 23: return "tabletProximity:";
        default: return "";
    }
}
