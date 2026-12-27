// emulator.cocoa.modal: NSPanel, application-modal loops and sessions
// (NSApplication's runModalForWindow:, beginModalSessionForWindow:), and
// document-modal sheets (NSWindow's beginSheet:completionHandler:)
// (docs/FRAMEWORKS.md §7i, docs/APPKIT.md A8), from AppKit's
// documentation.
//
// runModalForWindow: makes the window key and orders it in, then takes
// events in NSModalPanelRunLoopMode and sends them (sendEvent:) until the
// loop is stopped; it returns the stop's response and leaves the window
// where it is (ordering it out is the caller's: NSAlert does). stopModal
// (NSModalResponseStop) and stopModalWithCode: take effect when the event
// being handled is done, as AppKit documents (from a timer they wait for
// the next event); abortModal (NSModalResponseAbort) also wakes the loop,
// so a timer or another thread can end it at once. Loops nest; stop and
// abort end the innermost. A modal session (beginModalSessionForWindow:,
// runModalSession: repeatedly, endModalSession:) works the same way one
// batch of events at a time: runModalSession: sends the events that are
// queued (without waiting) and answers NSModalResponseContinue until the
// session is stopped. Sessions end innermost first: ending another raises
// NSInvalidArgumentException (Quasar's choice). With the AD-10 script, a
// runModalSession: that finds no event takes the script's next line, as a
// user acting while the program polls.
//
// While a modal loop or session runs, a mouse down, key down or scroll
// for another window is dropped with a beep, unless that window is a
// panel that worksWhenModal, or a sheet of the modal window; other events
// (mouse ups and moves, key ups, application-defined) pass. The window
// system's backend (cocoa/gtkwin.nc) makes such a window modal for the
// compositor too.
//
// Sheets: beginSheet:completionHandler: attaches the sheet to the window:
// the sheet is placed centred at the top of the window's content, made
// key and ordered in; the window stays main and drops mouse downs and
// scrolls (with a beep) until the sheet ends. A window has one sheet at a
// time: a second waits and is shown when the first ends. endSheet:
// (NSModalResponseStop) and endSheet:returnCode: order the sheet out,
// give key back to the window, post NSWindowDidEndSheetNotification and
// then call the completion handler with the code. The delegate's
// windowWillBeginSheet: and windowDidEndSheet: are sent, and the
// notifications posted, as for the other window notifications.
//
// NSPanel: a window that cannot become main; floatingPanel puts it at
// NSFloatingWindowLevel (NO: NSNormalWindowLevel); becomesKeyOnlyIfNeeded
// and worksWhenModal are kept (the first is honoured by a click: a panel
// that becomes key only if needed is made key by a click only on a view
// that needsPanelToBecomeKey: text fields and text views).
//
// Not done: critical sheets, sheets of sheets, a window's
// window:willPositionSheet:usingRect:, the legacy
// beginSheet:modalForWindow:modalDelegate:didEndSelector:contextInfo:,
// hidesOnDeactivate, NSModalSession's use from other threads.
@mode(controlled) module emulator.cocoa.modal;
import emulator.cocoa.application;
import emulator.cocoa.event;
import emulator.cocoa.msg;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

extern "C" { void quasar_NSBeep(); }
void beep() { unsafe { quasar_NSBeep(); } }

static u64 PANEL = 0;
public u64 panel_class() { unsafe { return PANEL; } }

u64 sel(str s) { return fbase.sel(s); }

// NSModalResponse values.
public constexpr i64 RESPONSE_OK = 1;
public constexpr i64 RESPONSE_CANCEL = 0;
public constexpr i64 RESPONSE_STOP = -1000;
public constexpr i64 RESPONSE_ABORT = -1001;
public constexpr i64 RESPONSE_CONTINUE = -1002;

// ---- NSPanel --------------------------------------------------------------------------------

// After the window's fields: +0 floating, +8 becomesKeyOnlyIfNeeded,
// +16 worksWhenModal.
constexpr u64 P_FLOATING = view.WINDOW_SIZE;
constexpr u64 P_ONLY_IF_NEEDED = view.WINDOW_SIZE + 8;
constexpr u64 P_WORKS_WHEN_MODAL = view.WINDOW_SIZE + 16;
public constexpr u32 PANEL_SIZE = view.WINDOW_SIZE + 24;

public bool is_panel(u64 w) { return w != 0 && panel_class() != 0 && fbase.kind_of(w, panel_class()); }
public extern "C" u8 quasar_NSPanel_no(u64 p, u64 cmd) { return 0; }
public extern "C" u8 quasar_modal_yes(u64 o, u64 cmd) { return 1; }
public extern "C" u8 quasar_NSPanel_isFloating(u64 p, u64 cmd) { return u8(base.load64(p + P_FLOATING)); }
public extern "C" void quasar_NSPanel_setFloating(u64 p, u64 cmd, u8 b) {
    base.store64(p + P_FLOATING, b != 0 ? 1 : 0);
    u64 x = msg.send1(p, sel("setLevel:"), b != 0 ? 3 : 0);
}
public extern "C" u8 quasar_NSPanel_becomesKeyOnlyIfNeeded(u64 p, u64 cmd) { return u8(base.load64(p + P_ONLY_IF_NEEDED)); }
public extern "C" void quasar_NSPanel_setBecomesKeyOnlyIfNeeded(u64 p, u64 cmd, u8 b) { base.store64(p + P_ONLY_IF_NEEDED, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSPanel_worksWhenModal(u64 p, u64 cmd) { return u8(base.load64(p + P_WORKS_WHEN_MODAL)); }
public extern "C" void quasar_NSPanel_setWorksWhenModal(u64 p, u64 cmd, u8 b) { base.store64(p + P_WORKS_WHEN_MODAL, b != 0 ? 1 : 0); }
// NSWindow's worksWhenModal: NO.
public extern "C" u8 quasar_NSWindow_worksWhenModal(u64 w, u64 cmd) { return 0; }

// ---- the modal stack ------------------------------------------------------------------------

constexpr u64 MAXMODAL = 32;
static u64[32] MWIN = {};       // the windows, innermost last (retained)
static u64[32] MSTOP = {};      // 1: stopped
static i64[32] MCODE = {};      // the stop's response
static u64[32] MSESSION = {};   // the session's record (0: a loop)
static u64 NMODAL = 0;

public u64 modal_window() { unsafe { return NMODAL == 0 ? 0 : MWIN[usize(NMODAL - 1)]; } }

void push(u64 w, u64 session) {
    unsafe {
        if (NMODAL == MAXMODAL) {
            fbase.raise(fbase.INTERNAL_INCONSISTENCY, "NSApplication: more than 32 nested modal loops");
            return;
        }
        MWIN[usize(NMODAL)] = fbase.retain(w);
        MSTOP[usize(NMODAL)] = 0;
        MCODE[usize(NMODAL)] = 0;
        MSESSION[usize(NMODAL)] = session;
        NMODAL++;
    }
    base.store64(w + view.W_MODAL, base.load64(w + view.W_MODAL) + 1);
    u64 x = msg.send1(w, sel("makeKeyAndOrderFront:"), 0);
    x = view.host(view.H_MODAL, w, 1);
}
i64 pop() {
    u64 w = 0;
    i64 code = 0;
    unsafe {
        NMODAL--;
        w = MWIN[usize(NMODAL)];
        code = MCODE[usize(NMODAL)];
        MWIN[usize(NMODAL)] = 0;
    }
    u64 depth = base.load64(w + view.W_MODAL);
    base.store64(w + view.W_MODAL, depth > 0 ? depth - 1 : 0);
    if (depth <= 1) {
        u64 x = view.host(view.H_MODAL, w, 0);
    }
    fbase.release(w);
    return code;
}
bool stopped() { unsafe { return NMODAL > 0 && MSTOP[usize(NMODAL - 1)] != 0; } }
void stop_with(i64 code) {
    unsafe {
        if (NMODAL == 0) return;
        if (MSTOP[usize(NMODAL - 1)] != 0) return;
        MSTOP[usize(NMODAL - 1)] = 1;
        MCODE[usize(NMODAL - 1)] = code;
    }
}

// The application-defined event that wakes a modal loop (abortModal):
// subtype -32001, data1 the modal depth; the loop swallows it.
constexpr i64 WAKE_SUBTYPE = -32001;
bool is_wake(u64 e) {
    return event.type_of(e) == event.APPLICATION_DEFINED && bitcast::<i64>(base.load64(e + event.E_SUBTYPE)) == WAKE_SUBTYPE;
}
public void wake() {
    u64 e = event.make(event.APPLICATION_DEFINED, geometry.Point{0.0, 0.0}, 0, event.now(), 0);
    base.store64(e + event.E_SUBTYPE, bitcast::<u64>(WAKE_SUBTYPE));
    application.post(e, true);
}

// ---- which events pass ----------------------------------------------------------------------

bool is_input(u64 t) {
    return t == event.LEFT_DOWN || t == event.RIGHT_DOWN || t == event.OTHER_DOWN || t == event.KEY_DOWN || t == event.SCROLL;
}
// w is the modal window or one of its sheets (at any depth).
bool within(u64 w, u64 m) {
    u64 cur = w;
    for (u32 i = 0; i < 64 && cur != 0; i++) {
        if (cur == m) return true;
        cur = base.load64(cur + view.W_SHEET_PARENT);
    }
    return false;
}
// The application's filter: 0 drops the event.
public extern "C" u64 quasar_modal_filter(u64 e, u64 w) {
    u64 t = event.type_of(e);
    if (is_wake(e)) return 0;
    if (!is_input(t) || w == 0) return 1;
    u64 m = modal_window();
    if (m != 0 && !within(w, m) && !msg.send0_bool(w, sel("worksWhenModal"))) {
        if (t != event.SCROLL) beep();
        return 0;
    }
    // A window with a sheet takes no input (the title bar's controls
    // excepted, which Quasar's windows do not draw).
    if (base.load64(w + view.W_SHEET) != 0 && t != event.KEY_DOWN) {
        if (t != event.SCROLL) beep();
        return 0;
    }
    return 1;
}

// ---- NSApplication's modal methods ------------------------------------------------------------

public extern "C" i64 quasar_NSApplication_runModalForWindow(u64 a, u64 cmd, u64 w) {
    if (w == 0 || !window.is_window(w)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSApplication runModalForWindow:]: the window is nil or not a window");
        return RESPONSE_ABORT;
    }
    fbase.retain(w);
    push(w, 0);
    u64 any = 0xffffffffffffffff;
    u64 future = fbase.retain(msg.send0(fbase.cls(fbase.NSDATE), sel("distantFuture")));
    u64 s_next = sel("nextEventMatchingMask:untilDate:inMode:dequeue:");
    u64 s_send = sel("sendEvent:");
    u64 mode = application.modal_mode();
    while (!stopped()) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 e = next_event(a, s_next, any, future, mode);
        if (e != 0 && !is_wake(e)) {
            u64 x = msg.send1(a, s_send, e);
        }
        application.update_windows();
        arc.quasar_objc_autoreleasePoolPop(pool);
    }
    fbase.release(future);
    i64 code = pop();
    fbase.release(w);
    return code;
}
extern "C" u64 quasar_modal_stub_next(u64 a, u64 s, u64 mask, u64 until, u64 mode, u8 dq) { return 0; }
// [a nextEventMatchingMask:until:inMode:dequeue:YES] by message (a subclass may override it).
u64 next_event(u64 a, u64 s, u64 mask, u64 until, u64 mode) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u8) f = quasar_modal_stub_next;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(a, s);
        return f(a, s, mask, until, mode, 1);
    }
}
public extern "C" void quasar_NSApplication_stopModal(u64 a, u64 cmd) { stop_with(RESPONSE_STOP); }
public extern "C" void quasar_NSApplication_stopModalWithCode(u64 a, u64 cmd, i64 code) { stop_with(code); }
public extern "C" void quasar_NSApplication_abortModal(u64 a, u64 cmd) {
    unsafe { if (NMODAL == 0) return; }
    stop_with(RESPONSE_ABORT);
    wake();
}
public extern "C" u64 quasar_NSApplication_modalWindow(u64 a, u64 cmd) { return modal_window(); }

// A session's record: +0 a marker, +8 its depth (1-based).
constexpr u64 SESSION_MARK = 0x51534d4f44414c31;   // "QSMODAL1"
public extern "C" u64 quasar_NSApplication_beginModalSession(u64 a, u64 cmd, u64 w) {
    if (w == 0 || !window.is_window(w)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSApplication beginModalSessionForWindow:]: the window is nil or not a window");
        return 0;
    }
    u64 r = base.mem_alloc(16);
    base.store64(r, SESSION_MARK);
    unsafe { base.store64(r + 8, NMODAL + 1); }
    push(w, r);
    return r;
}
bool session_ok(u64 s, str what) {
    bool ok = false;
    unsafe { ok = s != 0 && NMODAL > 0 && MSESSION[usize(NMODAL - 1)] == s; }
    if (!ok) {
        if (base.same(what, "run")) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSApplication runModalSession:]: not the innermost modal session");
        else fbase.raise(fbase.INVALID_ARGUMENT, "-[NSApplication endModalSession:]: not the innermost modal session");
    }
    return ok;
}
public extern "C" i64 quasar_NSApplication_runModalSession(u64 a, u64 cmd, u64 s) {
    if (!session_ok(s, "run")) return RESPONSE_ABORT;
    u64 s_send = sel("sendEvent:");
    u64 mode = application.modal_mode();
    // The events queued now (and those they post: at most 64 a call).
    for (u32 i = 0; i < 64 && !stopped(); i++) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 e = application.next_without_waiting(a, mode);
        bool empty_queue = e == 0;
        if (e != 0 && !is_wake(e)) {
            u64 x = msg.send1(a, s_send, e);
        }
        application.update_windows();
        arc.quasar_objc_autoreleasePoolPop(pool);
        if (empty_queue) break;
    }
    if (!stopped()) return RESPONSE_CONTINUE;
    unsafe { return MCODE[usize(NMODAL - 1)]; }
}
public extern "C" void quasar_NSApplication_endModalSession(u64 a, u64 cmd, u64 s) {
    if (!session_ok(s, "end")) return;
    i64 code = pop();
    base.store64(s, 0);
    base.mem_free(s);
}

// ---- sheets ---------------------------------------------------------------------------------

static u64[2] NOTES = {};
static u64[2] NOTE_CELLS = {};
str<'static> note_name(u32 i) { return i == 0 ? "NSWindowWillBeginSheetNotification" : "NSWindowDidEndSheetNotification"; }
void init_strings() {
    unsafe {
        if (NOTES[0] != 0) return;
        for (u32 i = 0; i < 2; i++) {
            u64 s = string.from_str(note_name(i));
            base.store32(s + 12, 0xffffffff);
            NOTES[usize(i)] = s;
        }
    }
}
void notify(u64 w, u32 i) {
    init_strings();
    u64 name = 0;
    unsafe { name = NOTES[usize(i)]; }
    u64 d = base.load64(w + view.W_DELEGATE);
    u64 s = sel(i == 0 ? "windowWillBeginSheet:" : "windowDidEndSheet:");
    if (d != 0 && msg.responds(d, s)) {
        u64 note = fnotify.make_note(name, w, 0);
        u64 x = msg.send1(d, s, note);
        fbase.release(note);
    }
    fnotify.post_name(name, w, 0);
}

// Shows s as w's sheet (handler copied, or 0).
void attach(u64 w, u64 s, u64 handler) {
    notify(w, 0);
    base.store64(s + view.W_SHEET_PARENT, w);
    base.store64(w + view.W_SHEET, fbase.retain(s));
    base.store64(s + view.W_SHEET_HANDLER, handler);
    geometry.Rect c = window.content_rect(w);
    geometry.Rect f = window.frame(s);
    geometry.Rect at = geometry.Rect{geometry.Point{c.origin.x + (c.size.width - f.size.width) / 2.0, c.origin.y + c.size.height - f.size.height}, f.size};
    window.set_frame(s, at, false);
    // Key, not main: the window stays main.
    u64 x = msg.send1(s, sel("orderFront:"), 0);
    x = msg.send0(s, sel("makeKeyWindow"));
    x = view.host(view.H_MODAL, s, 1);
}
public extern "C" void quasar_NSWindow_beginSheet(u64 w, u64 cmd, u64 s, u64 handler) {
    if (s == 0 || !window.is_window(s)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSWindow beginSheet:completionHandler:]: the sheet is nil or not a window");
        return;
    }
    if (s == w || base.load64(s + view.W_SHEET_PARENT) != 0 || base.load64(w + view.W_SHEET_PARENT) != 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSWindow beginSheet:completionHandler:]: the sheet is the window, is already a sheet, or the window is a sheet");
        return;
    }
    u64 h = handler != 0 ? blocks.quasar_Block_copy(handler) : 0;
    if (base.load64(w + view.W_SHEET) != 0) {
        u64 q = base.load64(w + view.W_SHEET_QUEUE);
        if (q == 0) {
            q = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
            base.store64(w + view.W_SHEET_QUEUE, q);
        }
        u64 pair = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
        u64 x = msg.send1(pair, msg.get(msg.ADD_OBJECT), s);
        x = msg.send1(pair, msg.get(msg.ADD_OBJECT), h != 0 ? h : msg.send0(fbase.cls(fbase.NSNULL), sel("null")));
        if (h != 0) blocks.quasar_Block_release(h);
        x = msg.send1(q, msg.get(msg.ADD_OBJECT), pair);
        fbase.release(pair);
        return;
    }
    attach(w, s, h);
}
public extern "C" void quasar_NSWindow_endSheetReturnCode(u64 w, u64 cmd, u64 s, i64 code) {
    if (s == 0 || base.load64(w + view.W_SHEET) != s) {
        // A waiting sheet that ends before it is shown: taken out, its
        // handler called (Quasar's choice).
        u64 q = base.load64(w + view.W_SHEET_QUEUE);
        if (s == 0 || q == 0) return;
        u64 n = msg.send0(q, msg.get(msg.COUNT));
        for (u64 i = 0; i < n; i++) {
            u64 pair = msg.send1(q, msg.get(msg.OBJECT_AT_INDEX), i);
            if (msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 0) != s) continue;
            u64 h = fbase.retain(msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 1));
            u64 x = msg.send1(q, sel("removeObjectAtIndex:"), i);
            if (h != msg.send0(fbase.cls(fbase.NSNULL), sel("null"))) u64 y = base.call2(base.load64(h + 16), h, bitcast::<u64>(code));
            fbase.release(h);
            return;
        }
        return;
    }
    fbase.retain(s);
    fbase.retain(w);
    u64 h = base.load64(s + view.W_SHEET_HANDLER);
    base.store64(s + view.W_SHEET_HANDLER, 0);
    base.store64(s + view.W_SHEET_PARENT, 0);
    base.store64(w + view.W_SHEET, 0);
    u64 x = view.host(view.H_MODAL, s, 0);
    x = msg.send1(s, sel("orderOut:"), 0);
    fbase.release(s);   // the window's reference
    if (base.load64(w + view.W_VISIBLE) != 0) {
        x = msg.send0(w, sel("makeKeyWindow"));
    }
    notify(w, 1);
    if (h != 0) {
        u64 y = base.call2(base.load64(h + 16), h, bitcast::<u64>(code));
        blocks.quasar_Block_release(h);
    }
    // The next waiting sheet.
    u64 q = base.load64(w + view.W_SHEET_QUEUE);
    if (q != 0 && base.load64(w + view.W_SHEET) == 0 && msg.send0(q, msg.get(msg.COUNT)) > 0) {
        u64 pair = fbase.retain(msg.send1(q, msg.get(msg.OBJECT_AT_INDEX), 0));
        x = msg.send1(q, sel("removeObjectAtIndex:"), 0);
        u64 next = msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 0);
        u64 nh = msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 1);
        bool is_null = nh == msg.send0(fbase.cls(fbase.NSNULL), sel("null"));
        attach(w, next, is_null ? 0 : blocks.quasar_Block_copy(nh));
        fbase.release(pair);
    }
    fbase.release(w);
    fbase.release(s);
}
public extern "C" void quasar_NSWindow_endSheet(u64 w, u64 cmd, u64 s) { quasar_NSWindow_endSheetReturnCode(w, cmd, s, RESPONSE_STOP); }
public extern "C" u64 quasar_NSWindow_attachedSheet(u64 w, u64 cmd) { return base.load64(w + view.W_SHEET); }
public extern "C" u64 quasar_NSWindow_sheets(u64 w, u64 cmd) {
    u64 a = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    u64 s = base.load64(w + view.W_SHEET);
    if (s != 0) {
        u64 x = msg.send1(a, msg.get(msg.ADD_OBJECT), s);
    }
    return a;
}
public extern "C" u64 quasar_NSWindow_sheetParent(u64 w, u64 cmd) { return base.load64(w + view.W_SHEET_PARENT); }
public extern "C" u8 quasar_NSWindow_isSheet(u64 w, u64 cmd) { return base.load64(w + view.W_SHEET_PARENT) != 0 ? 1 : 0; }

// ---- exported symbols -----------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSPanel";
        case 1: return "_OBJC_METACLASS_$_NSPanel";
        case 2: return "_NSWindowWillBeginSheetNotification";
        case 3: return "_NSWindowDidEndSheetNotification";
        default: return "";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i == 0) return PANEL;
        if (i == 1) return PANEL == 0 ? 0 : classes.isa(PANEL);
        if (i < COUNT) {
            init_strings();
            NOTE_CELLS[usize(i - 2)] = NOTES[usize(i - 2)];
            return u64(addr(&NOTE_CELLS[usize(i - 2)]));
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

// ---- installing -----------------------------------------------------------------------------

void getset(u64 c, str get, str set, str gt, str st, u64 g, u64 s) {
    fbase.im(c, get, gt, g);
    fbase.im(c, set, st, s);
}
public void install() {
    u64 w = window.window_class();
    u64 p = fbase.define("NSPanel", w, 0, PANEL_SIZE);
    unsafe { PANEL = p; }
    fbase.im(p, "canBecomeMainWindow", "c16@0:8", base.fn_addr(quasar_NSPanel_no));
    getset(p, "isFloatingPanel", "setFloatingPanel:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSPanel_isFloating), base.fn_addr(quasar_NSPanel_setFloating));
    getset(p, "becomesKeyOnlyIfNeeded", "setBecomesKeyOnlyIfNeeded:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSPanel_becomesKeyOnlyIfNeeded),
           base.fn_addr(quasar_NSPanel_setBecomesKeyOnlyIfNeeded));
    getset(p, "worksWhenModal", "setWorksWhenModal:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSPanel_worksWhenModal), base.fn_addr(quasar_NSPanel_setWorksWhenModal));
    fbase.im(w, "worksWhenModal", "c16@0:8", base.fn_addr(quasar_NSWindow_worksWhenModal));
    fbase.im(w, "beginSheet:completionHandler:", "v32@0:8@16@?24", base.fn_addr(quasar_NSWindow_beginSheet));
    fbase.im(w, "endSheet:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_endSheet));
    fbase.im(w, "endSheet:returnCode:", "v32@0:8@16q24", base.fn_addr(quasar_NSWindow_endSheetReturnCode));
    fbase.im(w, "attachedSheet", "@16@0:8", base.fn_addr(quasar_NSWindow_attachedSheet));
    fbase.im(w, "sheets", "@16@0:8", base.fn_addr(quasar_NSWindow_sheets));
    fbase.im(w, "sheetParent", "@16@0:8", base.fn_addr(quasar_NSWindow_sheetParent));
    fbase.im(w, "isSheet", "c16@0:8", base.fn_addr(quasar_NSWindow_isSheet));
    u64 a = application.app_class();
    fbase.im(a, "runModalForWindow:", "q24@0:8@16", base.fn_addr(quasar_NSApplication_runModalForWindow));
    fbase.im(a, "stopModal", "v16@0:8", base.fn_addr(quasar_NSApplication_stopModal));
    fbase.im(a, "stopModalWithCode:", "v24@0:8q16", base.fn_addr(quasar_NSApplication_stopModalWithCode));
    fbase.im(a, "abortModal", "v16@0:8", base.fn_addr(quasar_NSApplication_abortModal));
    fbase.im(a, "modalWindow", "@16@0:8", base.fn_addr(quasar_NSApplication_modalWindow));
    fbase.im(a, "beginModalSessionForWindow:", "^v24@0:8@16", base.fn_addr(quasar_NSApplication_beginModalSession));
    fbase.im(a, "runModalSession:", "q24@0:8^v16", base.fn_addr(quasar_NSApplication_runModalSession));
    fbase.im(a, "endModalSession:", "v24@0:8^v16", base.fn_addr(quasar_NSApplication_endModalSession));
    application.set_filter(base.fn_addr(quasar_modal_filter));
    // Text fields and text views need their panel key (Quasar: always).
    u64[2] text = {classes.find_class("NSTextField"), classes.find_class("NSText")};
    for (usize i = 0; i < 2; i++) {
        if (text[i] != 0) fbase.im(text[i], "needsPanelToBecomeKey", "c16@0:8", base.fn_addr(quasar_modal_yes));
    }
}
