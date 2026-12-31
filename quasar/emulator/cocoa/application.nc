// emulator.cocoa.application: NSApplication, NSApp and NSApplicationMain,
// the event queue, and the offscreen backend's test script (AD-10)
// (docs/FRAMEWORKS.md §7c, docs/APPKIT.md A4), from AppKit's
// documentation.
//
// The event queue is an array of events and a run loop source in the
// common modes (to which NSEventTrackingRunLoopMode and
// NSModalPanelRunLoopMode are added): postEvent:atStart: queues an
// event and signals the source, from any thread.
// nextEventMatchingMask:untilDate:inMode:dequeue: (main thread only, as
// AppKit documents; elsewhere NSInternalInconsistencyException) returns
// the first queued event the mask accepts, after the local monitors
// (which may replace or swallow it); otherwise it redraws the windows
// that need it and runs the main run loop in the mode until an event
// comes or the date passes (nil and past dates do not wait).
//
// run: finishLaunching the first time (NSApplicationWillFinishLaunching,
// NSApplicationDidFinishLaunching, NSApplicationWillBecomeActive,
// NSApplicationDidBecomeActive, in that order: Quasar's order), then
// events are taken and sent (sendEvent:) until stop:, which AppKit
// checks after an event is handled (a program that stops from a timer
// posts an application-defined event, as on macOS). After each event,
// when the last window has been closed the delegate is asked
// applicationShouldTerminateAfterLastWindowClosed:.
//
// terminate: asks the delegate's applicationShouldTerminate: (Now, Cancel,
// or Later until replyToApplicationShouldTerminate:), posts
// NSApplicationWillTerminateNotification and exits with status 0.
//
// sendAction:to:from: with no target looks for the first that answers
// the action along: the key window's first responder and its chain, the
// key window's delegate, its window controller and the controller's
// document (A8c), the same for the main window when it differs, NSApp,
// NSApp's delegate, the shared NSDocumentController when there is one.
//
// The test script (QUASAR_APPKIT_SCRIPT, read only when set): one command
// a line, for the key window (or the frontmost one), with points in its
// content area's coordinates (window coordinates: the origin at the
// bottom left, y up):
//   click X Y [MODS], doubleclick X Y, tripleclick X Y, rightclick X Y, down X Y,
//   drag X Y, up X Y, move X Y, scroll DX DY [X Y], key SPEC (MODS+KEY,
//   e.g. cmd+s, shift+tab, return, left, f5), type TEXT, resize W H (as
//   a user does: the delegate's windowWillResize:toSize:, the minimum
//   and maximum sizes, the top left kept), snapshot NAME (the window's
//   backing as NAME.png in QUASAR_SNAPSHOT_DIR, or the current
//   directory), wait SECONDS (the run loop runs in the current mode),
//   quit (terminate:), choose PATH... and cancel (the answer to the file
//   panel that is waiting: cocoa/filepanel.nc); # starts a comment.
// A line is taken only when no queued event matches what the program is
// waiting for, after the timers and sources due have run, so the script
// is deterministic. An invalid line stops the application with status 2
// and the line's number. At the end of the script the application is
// sent terminate:; if it does not terminate, Quasar exits with status 0
// and a warning (there is no user to quit it).
@mode(controlled) module emulator.cocoa.application;
import std.sync.{raw_mutex};
import emulator.cocoa.event;
import emulator.cocoa.gtkwin;
import emulator.cocoa.msg;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.graphics.imageio;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;
import emulator.runtime.threads;
import emulator.system.host;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    c_long read(c_int fd, u8* buf, c_ulong n);
    c_long write(c_int fd, const u8* buf, c_ulong n);
    c_int close(c_int fd);
    void exit(c_int status);
    c_int fflush(u64 f);
}

static u64 CLS = 0;
static u64 NSAPP = 0;
static u64 NSAPP_CELL = 0;
public u64 app_class() { unsafe { return CLS; } }
public u64 app() { unsafe { return NSAPP; } }

f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }

// The layout after NSResponder's +8: +16 delegate (zeroing weak), +24
// running, +32 stop requested, +40 the current event (retained), +48 the
// activation policy, +56 active, +64 launched, +72 main menu, +80 icon
// (each retained), +88 hidden, +96 a terminate reply pending.
constexpr u64 A_DELEGATE = 16;
constexpr u64 A_RUNNING = 24;
constexpr u64 A_STOP = 32;
constexpr u64 A_CURRENT = 40;
constexpr u64 A_POLICY = 48;
constexpr u64 A_ACTIVE = 56;
constexpr u64 A_LAUNCHED = 64;
constexpr u64 A_MENU = 72;
constexpr u64 A_ICON = 80;
constexpr u64 A_HIDDEN = 88;
constexpr u64 A_PENDING = 96;
constexpr u32 APP_SIZE = 104;

// ---- modes and notifications ----------------------------------------------------------------

static u64[2] MODES = {};       // NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode
static u64[2] MODE_CELLS = {};
public constexpr u32 NNOTES = 8;
str<'static> note_name(u32 i) {
    switch (i) {
        case 0: return "NSApplicationWillFinishLaunchingNotification";
        case 1: return "NSApplicationDidFinishLaunchingNotification";
        case 2: return "NSApplicationWillBecomeActiveNotification";
        case 3: return "NSApplicationDidBecomeActiveNotification";
        case 4: return "NSApplicationWillResignActiveNotification";
        case 5: return "NSApplicationDidResignActiveNotification";
        case 6: return "NSApplicationWillTerminateNotification";
        case 7: return "NSApplicationDidHideNotification";
        default: return "";
    }
}
str<'static> delegate_method(u32 i) {
    switch (i) {
        case 0: return "applicationWillFinishLaunching:";
        case 1: return "applicationDidFinishLaunching:";
        case 2: return "applicationWillBecomeActive:";
        case 3: return "applicationDidBecomeActive:";
        case 4: return "applicationWillResignActive:";
        case 5: return "applicationDidResignActive:";
        case 6: return "applicationWillTerminate:";
        case 7: return "applicationDidHide:";
        default: return "";
    }
}
static u64[8] NOTES = {};
static u64[8] NOTE_CELLS = {};
u64 immortal(str s) {
    u64 o = string.from_str(s);
    base.store32(o + 12, 0xffffffff);
    return o;
}
void init_strings() {
    unsafe {
        if (MODES[0] != 0) return;
        MODES[0] = immortal("NSEventTrackingRunLoopMode");
        MODES[1] = immortal("NSModalPanelRunLoopMode");
        for (u32 i = 0; i < NNOTES; i++) NOTES[usize(i)] = immortal(note_name(i));
    }
}
public u64 tracking_mode() { init_strings(); unsafe { return MODES[0]; } }
public u64 modal_mode() { init_strings(); unsafe { return MODES[1]; } }
void notify(u64 a, u32 i) {
    init_strings();
    u64 name = 0;
    unsafe { name = NOTES[usize(i)]; }
    u64 d = base.load64(a + A_DELEGATE);
    u64 s = fbase.sel(delegate_method(i));
    if (d != 0 && msg.responds(d, s)) {
        u64 note = fnotify.make_note(name, a, 0);
        u64 x = msg.send1(d, s, note);
        fbase.release(note);
    }
    fnotify.post_name(name, a, 0);
}

// ---- the event queue ------------------------------------------------------------------------

static const raw_mutex Q_LOCK = {};
static u64 QUEUE = 0;     // NSMutableArray
static u64 SOURCE = 0;    // the run loop source
extern "C" void quasar_app_queue_perform(u64 info) {}
void setup_queue() {
    unsafe {
        if (QUEUE != 0) return;
        init_strings();
        QUEUE = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
        u64[10] ctx = {0, 0, 0, 0, 0, 0, 0, 0, 0, base.fn_addr(quasar_app_queue_perform)};
        SOURCE = runloop.quasar_CFRunLoopSourceCreate(0, 0, u64(addr(&ctx[0])));
        u64 rl = runloop.quasar_CFRunLoopGetMain();
        runloop.quasar_CFRunLoopAddCommonMode(rl, MODES[0]);
        runloop.quasar_CFRunLoopAddCommonMode(rl, MODES[1]);
        runloop.quasar_CFRunLoopAddSource(rl, SOURCE, runloop.common_modes());
    }
}
public void post(u64 e, bool front) {
    setup_queue();
    unsafe {
        Q_LOCK.lock();
        if (front) {
            u64 x = msg.send2(QUEUE, msg.get(msg.INSERT_OBJECT_AT_INDEX), e, 0);
        } else {
            u64 x = msg.send1(QUEUE, msg.get(msg.ADD_OBJECT), e);
        }
        Q_LOCK.unlock();
        runloop.quasar_CFRunLoopSourceSignal(SOURCE);
        runloop.quasar_CFRunLoopWakeUp(runloop.quasar_CFRunLoopGetMain());
    }
}
bool matches(u64 e, u64 mask) {
    u64 t = event.type_of(e);
    return t < 64 && ((mask >> t) & 1) != 0;
}
// The first queued event mask accepts (+1), taken out when dequeue.
u64 take(u64 mask, bool dequeue) {
    u64 found = 0;
    unsafe {
        Q_LOCK.lock();
        u64 n = msg.send0(QUEUE, msg.get(msg.COUNT));
        for (u64 i = 0; i < n && found == 0; i++) {
            u64 e = msg.send1(QUEUE, msg.get(msg.OBJECT_AT_INDEX), i);
            if (matches(e, mask)) {
                found = fbase.retain(e);
                if (dequeue) {
                    u64 x = msg.send1(QUEUE, fbase.sel("removeObjectAtIndex:"), i);
                }
            }
        }
        Q_LOCK.unlock();
    }
    return found;
}
// The local monitors: each that matches may replace the event (or nil).
u64 monitored(u64 e) {
    u64 cur = e;
    u64 n = event.monitor_count();
    for (u64 i = 0; i < n && cur != 0; i++) {
        u64 pair = event.monitor_at(i);
        u64 mask = msg.send0(msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 0), fbase.sel("unsignedLongLongValue"));
        if (!matches(cur, mask)) continue;
        u64 b = msg.send1(pair, msg.get(msg.OBJECT_AT_INDEX), 1);
        cur = base.call2(base.load64(b + 16), b, cur);
    }
    return cur;
}

void set_current(u64 a, u64 e) {
    u64 old = base.load64(a + A_CURRENT);
    base.store64(a + A_CURRENT, e == 0 ? 0 : fbase.retain(e));
    if (old != 0) fbase.release(old);
}

// Redraws the windows that need it.
public void update_windows() {
    u64 n = window.window_count();
    for (u64 i = 0; i < n; i++) {
        u64 w = window.window_at(i);
        if (base.load64(w + view.W_NO_AUTODISPLAY) == 0) view.display_if_needed(w);
    }
}

public extern "C" u64 quasar_NSApplication_nextEvent(u64 a, u64 cmd, u64 mask, u64 until, u64 mode, u8 dequeue) {
    if (threads.quasar_pthread_main_np() == 0) {
        fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSApplication nextEventMatchingMask:untilDate:inMode:dequeue:] may only be called on the main thread");
        return 0;
    }
    setup_queue();
    u64 m = mode != 0 ? mode : runloop.default_mode();
    f64 wait = 0.0;
    if (until != 0) wait = msg.send_ret_double(until, fbase.sel("timeIntervalSinceNow"));
    f64 deadline = event.now() + (wait > 0.0 ? wait : 0.0);
    u64 rl = runloop.quasar_CFRunLoopGetMain();
    bool ran = false;
    while (true) {
        u64 e = take(mask, dequeue != 0);
        if (e != 0) {
            u64 r = dequeue != 0 ? monitored(e) : e;
            if (r != 0) {
                fbase.retain(r);
                fbase.release(e);
                set_current(a, r);
                return fbase.ar(r);
            }
            fbase.release(e);
            continue;
        }
        f64 left = deadline - event.now();
        if (left <= 0.0 && ran) return 0;
        // The script stands for a user: it is read only by a caller that
        // waits for an event.
        if (left > 0.0 && script_active()) {
            i32 x = runloop.run_in(rl, m, 0.0, true);
            u64 again = take(mask, false);
            if (again != 0) {
                fbase.release(again);
                continue;
            }
            script_step(a, m);
            continue;
        }
        update_windows();
        i32 r = runloop.run_in(rl, m, left > 0.0 ? left : 0.0, true);
        ran = true;
    }
    return 0;
}
// For a modal session (runModalSession:): the first queued event, without
// waiting. The run loop runs once in mode first (sources and timers that
// are due); with the script, when nothing is queued its next line is
// taken, as a user acting while the program polls.
public u64 next_without_waiting(u64 a, u64 mode) {
    setup_queue();
    u64 rl = runloop.quasar_CFRunLoopGetMain();
    update_windows();
    i32 r = runloop.run_in(rl, mode, 0.0, true);
    u64 e = take(0xffffffffffffffff, true);
    if (e == 0 && script_active()) {
        script_step(a, mode);
        e = take(0xffffffffffffffff, true);
    }
    if (e == 0) return 0;
    u64 m = monitored(e);
    if (m != 0) {
        fbase.retain(m);
        set_current(a, m);
    }
    fbase.release(e);
    return m == 0 ? 0 : fbase.ar(m);
}
public extern "C" void quasar_NSApplication_postEvent(u64 a, u64 cmd, u64 e, u8 front) {
    if (e == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSApplication postEvent:atStart:]: nil event");
    post(e, front != 0);
}
public extern "C" void quasar_NSApplication_discardEvents(u64 a, u64 cmd, u64 mask, u64 before) {
    setup_queue();
    f64 limit = before != 0 ? getf(before, event.E_TIME) : 1.0e300;
    unsafe {
        Q_LOCK.lock();
        u64 n = msg.send0(QUEUE, msg.get(msg.COUNT));
        u64 i = n;
        while (i > 0) {
            i--;
            u64 e = msg.send1(QUEUE, msg.get(msg.OBJECT_AT_INDEX), i);
            if (matches(e, mask) && getf(e, event.E_TIME) < limit) {
                u64 x = msg.send1(QUEUE, fbase.sel("removeObjectAtIndex:"), i);
            }
        }
        Q_LOCK.unlock();
    }
}
public extern "C" u64 quasar_NSApplication_currentEvent(u64 a, u64 cmd) { return base.load64(a + A_CURRENT); }

// -[NSWindow nextEventMatchingMask:] and the long form: the application's,
// in NSEventTrackingRunLoopMode by default.
public extern "C" u64 quasar_NSWindow_nextEvent(u64 w, u64 cmd, u64 mask) {
    u64 a = shared();
    u64 future = msg.send0(fbase.cls(fbase.NSDATE), fbase.sel("distantFuture"));
    return quasar_NSApplication_nextEvent(a, cmd, mask, future, tracking_mode(), 1);
}
public extern "C" u64 quasar_NSWindow_nextEventLong(u64 w, u64 cmd, u64 mask, u64 until, u64 mode, u8 dequeue) {
    return quasar_NSApplication_nextEvent(shared(), cmd, mask, until, mode, dequeue);
}

// ---- sending -----------------------------------------------------------------------------

// The modal filter (cocoa/modal.nc): called with the event and its
// window, it answers 0 to drop the event (a modal window or a sheet
// stands in the way).
static u64 FILTER = 0;
public void set_filter(u64 f) { unsafe { FILTER = f; } }
// The dragging session (cocoa/drag.nc): called with the event and its
// window, it answers 1 when the session took the event.
static u64 DRAG = 0;
public void set_drag_hook(u64 f) { unsafe { DRAG = f; } }
public extern "C" void quasar_NSApplication_sendEvent(u64 a, u64 cmd, u64 e) {
    if (e == 0) return;
    u64 t = event.type_of(e);
    u64 w = base.load64(e + event.E_WINDOW);
    if (w == 0 && (t == event.KEY_DOWN || t == event.KEY_UP || t == event.FLAGS_CHANGED)) w = window.key_window();
    u64 f = 0;
    unsafe { f = DRAG; }
    if (f != 0 && base.call2(f, e, w) != 0) return;
    unsafe { f = FILTER; }
    if (f != 0 && base.call2(f, e, w) == 0) return;
    if (t == event.FLAGS_CHANGED) event.set_current_flags(base.load64(e + event.E_FLAGS));
    if (w != 0) {
        u64 x = msg.send1(w, fbase.sel("sendEvent:"), e);
    }
}
// Documents (cocoa/document.nc): the shared NSDocumentController (not
// retained), and launched(a) after applicationDidFinishLaunching: (an
// untitled document for a document-based application).
static u64 DOCUMENTS = 0;
static u64 LAUNCHED = 0;
public void set_documents(u64 dc) { unsafe { DOCUMENTS = dc; } }
public void set_launched_hook(u64 f) { unsafe { LAUNCHED = f; } }
// The first object along the action chain that answers action.
u64 chain_target(u64 a, u64 action) {
    u64 k = window.key_window();
    u64 m = window.main_window();
    u64[2] ws = {k, m};
    for (usize i = 0; i < 2; i++) {
        u64 w = ws[i];
        if (w == 0 || (i == 1 && m == k)) continue;
        u64 r = base.load64(w + view.W_FIRST);
        u32 guard = 0;
        while (r != 0 && guard < 10000) {
            if (msg.responds(r, action)) return r;
            if (r == w) break;
            r = view.next_responder(r);
            guard++;
        }
        if (msg.responds(w, action)) return w;
        u64 d = base.load64(w + view.W_DELEGATE);
        if (d != 0 && msg.responds(d, action)) return d;
        u64 wc = msg.send0(w, fbase.sel("windowController"));
        if (wc != 0) {
            if (wc != d && msg.responds(wc, action)) return wc;
            u64 doc = msg.send0(wc, fbase.sel("document"));
            if (doc != 0 && msg.responds(doc, action)) return doc;
        }
    }
    if (msg.responds(a, action)) return a;
    u64 d = base.load64(a + A_DELEGATE);
    if (d != 0 && msg.responds(d, action)) return d;
    u64 dc = 0;
    unsafe { dc = DOCUMENTS; }
    if (dc != 0 && msg.responds(dc, action)) return dc;
    return 0;
}
public extern "C" u64 quasar_NSApplication_targetForAction(u64 a, u64 cmd, u64 action) { return action == 0 ? 0 : chain_target(a, action); }
public extern "C" u64 quasar_NSApplication_targetForActionToFrom(u64 a, u64 cmd, u64 action, u64 to, u64 from) {
    if (action == 0) return 0;
    if (to != 0) return msg.responds(to, action) ? to : 0;
    return chain_target(a, action);
}
public extern "C" u8 quasar_NSApplication_sendAction(u64 a, u64 cmd, u64 action, u64 to, u64 from) {
    u64 t = quasar_NSApplication_targetForActionToFrom(a, cmd, action, to, from);
    if (t == 0) return 0;
    u64 x = msg.send1(t, action, from);
    return 1;
}
public extern "C" u8 quasar_NSApplication_tryToPerform(u64 a, u64 cmd, u64 action, u64 obj) {
    if (msg.responds(a, action)) {
        u64 x = msg.send1(a, action, obj);
        return 1;
    }
    u64 d = base.load64(a + A_DELEGATE);
    if (d != 0 && msg.responds(d, action)) {
        u64 x = msg.send1(d, action, obj);
        return 1;
    }
    return 0;
}

// ---- launching, running, stopping ------------------------------------------------------------

public u64 shared() {
    unsafe {
        if (NSAPP == 0) {
            u64 a = nsobject.create(CLS, 0);
            NSAPP = msg.send0(a, msg.get(msg.INIT));
        }
        return NSAPP;
    }
}
public extern "C" u64 quasar_NSApplication_sharedApplication(u64 c, u64 cmd) {
    unsafe {
        if (NSAPP == 0) {
            u64 a = msg.send0(c, msg.get(msg.ALLOC));
            NSAPP = msg.send0(a, msg.get(msg.INIT));
        }
        return NSAPP;
    }
}
public extern "C" u64 quasar_NSApplication_init(u64 a, u64 cmd) {
    unsafe {
        if (NSAPP == 0) NSAPP = a;
    }
    setup_queue();
    gtkwin.connect(base.fn_addr(quasar_app_post), base.fn_addr(quasar_app_after_change));
    return a;
}
// For the window system's input (cocoa/gtkwin.nc).
public extern "C" void quasar_app_post(u64 e, u64 front) { post(e, front != 0); }
// After the window system closed a window (as after an event).
public extern "C" void quasar_app_after_change() {
    u64 a = 0;
    unsafe { a = NSAPP; }
    if (a != 0 && base.load64(a + A_RUNNING) != 0) check_last_window(a);
}
public extern "C" u64 quasar_NSApplication_delegate(u64 a, u64 cmd) { return base.load64(a + A_DELEGATE); }
// The delegate is a zeroing weak reference (the SDK's weak property).
public extern "C" void quasar_NSApplication_setDelegate(u64 a, u64 cmd, u64 d) { u64 x = arc.quasar_objc_storeWeak(a + A_DELEGATE, d); }
public extern "C" void quasar_NSApplication_finishLaunching(u64 a, u64 cmd) {
    if (base.load64(a + A_LAUNCHED) != 0) return;
    base.store64(a + A_LAUNCHED, 1);
    notify(a, 0);
    notify(a, 1);
    u64 f = 0;
    unsafe { f = LAUNCHED; }
    if (f != 0) u64 x = base.call1(f, a);
    activate(a);
}
void activate(u64 a) {
    if (base.load64(a + A_ACTIVE) != 0) return;
    notify(a, 2);
    base.store64(a + A_ACTIVE, 1);
    notify(a, 3);
}
public extern "C" void quasar_NSApplication_activate(u64 a, u64 cmd, u8 ignoring) { activate(a); }
public extern "C" void quasar_NSApplication_activateNow(u64 a, u64 cmd) { activate(a); }
public extern "C" void quasar_NSApplication_deactivate(u64 a, u64 cmd) {
    if (base.load64(a + A_ACTIVE) == 0) return;
    notify(a, 4);
    base.store64(a + A_ACTIVE, 0);
    notify(a, 5);
}
public extern "C" u8 quasar_NSApplication_isActive(u64 a, u64 cmd) { return u8(base.load64(a + A_ACTIVE)); }
public extern "C" u8 quasar_NSApplication_isRunning(u64 a, u64 cmd) { return u8(base.load64(a + A_RUNNING)); }

static u64 LAST_WINDOWS = 0;
// After an event: the last window closed asks the delegate.
void check_last_window(u64 a) {
    u64 n = window.window_count() + window.miniaturized_count();
    unsafe {
        u64 before = LAST_WINDOWS;
        LAST_WINDOWS = n;
        if (before == 0 || n != 0) return;
    }
    u64 d = base.load64(a + A_DELEGATE);
    u64 s = fbase.sel("applicationShouldTerminateAfterLastWindowClosed:");
    if (d != 0 && msg.responds(d, s) && msg.send1_bool(d, s, a)) quasar_NSApplication_terminate(a, 0, 0);
}
public extern "C" void quasar_NSApplication_run(u64 a, u64 cmd) {
    base.store64(a + A_RUNNING, 1);
    base.store64(a + A_STOP, 0);
    u64 x = msg.send0(a, fbase.sel("finishLaunching"));
    unsafe { LAST_WINDOWS = window.window_count(); }
    u64 any = 0xffffffffffffffff;
    u64 future = msg.send0(fbase.cls(fbase.NSDATE), fbase.sel("distantFuture"));
    fbase.retain(future);
    u64 sel_next = fbase.sel("nextEventMatchingMask:untilDate:inMode:dequeue:");
    u64 sel_send = fbase.sel("sendEvent:");
    while (base.load64(a + A_STOP) == 0) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 e = next_via_message(a, sel_next, any, future, runloop.default_mode());
        if (e != 0) {
            u64 y = msg.send1(a, sel_send, e);
        }
        update_windows();
        check_last_window(a);
        arc.quasar_objc_autoreleasePoolPop(pool);
    }
    fbase.release(future);
    base.store64(a + A_RUNNING, 0);
    base.store64(a + A_STOP, 0);
}
extern "C" u64 quasar_app_stub_next(u64 a, u64 s, u64 mask, u64 until, u64 mode, u8 dq) { return 0; }
// [a nextEventMatchingMask:... dequeue:YES] by message (a subclass may override it).
u64 next_via_message(u64 a, u64 s, u64 mask, u64 until, u64 mode) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u8) f = quasar_app_stub_next;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(a, s);
        return f(a, s, mask, until, mode, 1);
    }
}
public extern "C" void quasar_NSApplication_stop(u64 a, u64 cmd, u64 sender) {
    if (base.load64(a + A_RUNNING) != 0) base.store64(a + A_STOP, 1);
}
public constexpr u64 TERMINATE_CANCEL = 0;
public constexpr u64 TERMINATE_NOW = 1;
public constexpr u64 TERMINATE_LATER = 2;
void really_terminate(u64 a) {
    notify(a, 6);
    unsafe {
        fflush(0);
        exit(0);
    }
}
public extern "C" void quasar_NSApplication_terminate(u64 a, u64 cmd, u64 sender) {
    if (window.termination_preventer() != 0) {
        log.warn("terminate: refused: a modal window or sheet is open that prevents termination (preventsApplicationTerminationWhenModal)");
        return;
    }
    u64 d = base.load64(a + A_DELEGATE);
    u64 s = fbase.sel("applicationShouldTerminate:");
    u64 reply = TERMINATE_NOW;
    if (d != 0 && msg.responds(d, s)) reply = msg.send1(d, s, a);
    if (reply == TERMINATE_CANCEL) return;
    if (reply == TERMINATE_LATER) {
        base.store64(a + A_PENDING, 1);
        return;
    }
    really_terminate(a);
}
public extern "C" void quasar_NSApplication_replyToTerminate(u64 a, u64 cmd, u8 yes) {
    if (base.load64(a + A_PENDING) == 0) return;
    base.store64(a + A_PENDING, 0);
    if (yes != 0) really_terminate(a);
}

// ---- windows and small properties --------------------------------------------------------------

public extern "C" u64 quasar_NSApplication_keyWindow(u64 a, u64 cmd) { return window.key_window(); }
public extern "C" u64 quasar_NSApplication_mainWindow(u64 a, u64 cmd) { return window.main_window(); }
public extern "C" u64 quasar_NSApplication_windows(u64 a, u64 cmd) { return window.ordered(); }
public extern "C" u64 quasar_NSApplication_windowWithNumber(u64 a, u64 cmd, i64 n) { return window.with_number(n); }
public extern "C" void quasar_NSApplication_updateWindows(u64 a, u64 cmd) { update_windows(); }
public extern "C" void quasar_NSApplication_nothing1(u64 a, u64 cmd, u64 x) {}
public extern "C" i64 quasar_NSApplication_activationPolicy(u64 a, u64 cmd) { return i64(base.load64(a + A_POLICY)); }
public extern "C" u8 quasar_NSApplication_setActivationPolicy(u64 a, u64 cmd, i64 p) {
    if (p < 0 || p > 2) return 0;
    base.store64(a + A_POLICY, u64(p));
    return 1;
}
u64 swap(u64 a, u64 off, u64 v) {
    if (v != 0) fbase.retain(v);
    if (base.load64(a + off) != 0) fbase.release(base.load64(a + off));
    base.store64(a + off, v);
    return v;
}
public extern "C" u64 quasar_NSApplication_mainMenu(u64 a, u64 cmd) { return base.load64(a + A_MENU); }
// A new main menu: windows gain (or lose) the menu bar (AD-8 (a)).
public extern "C" void quasar_NSApplication_setMainMenu(u64 a, u64 cmd, u64 m) {
    u64 old = base.load64(a + A_MENU);
    u64 x = swap(a, A_MENU, m);
    if ((old == 0) != (m == 0)) window.decor_changed();
    for (u64 i = 0; i < window.window_count(); i++) {
        u64 w = window.window_at(i);
        geometry.Size z = view.area_size(w);
        view.dirty(w, geometry.Rect{geometry.Point{0.0, 0.0}, z});
    }
}
public extern "C" u64 quasar_NSApplication_icon(u64 a, u64 cmd) { return base.load64(a + A_ICON); }
public extern "C" void quasar_NSApplication_setIcon(u64 a, u64 cmd, u64 i) { u64 x = swap(a, A_ICON, i); }
public extern "C" u8 quasar_NSApplication_isHidden(u64 a, u64 cmd) { return u8(base.load64(a + A_HIDDEN)); }
public extern "C" void quasar_NSApplication_hide(u64 a, u64 cmd, u64 sender) {
    if (base.load64(a + A_HIDDEN) != 0) return;
    base.store64(a + A_HIDDEN, 1);
    notify(a, 7);
}
public extern "C" void quasar_NSApplication_unhide(u64 a, u64 cmd, u64 sender) { base.store64(a + A_HIDDEN, 0); }
public extern "C" i64 quasar_NSApplication_requestAttention(u64 a, u64 cmd, u64 kind) { return 0; }
public extern "C" u64 quasar_NSApplication_appearance(u64 a, u64 cmd) { return 0; }

// ---- NSApplicationMain ----------------------------------------------------------------------

void fail(i32 status, str what, u64 detail) {
    if (detail != 0) {
        buf_line(what, detail);
    } else {
        log.error("{}", what);
    }
    unsafe {
        fflush(0);
        exit(status);
    }
}
void buf_line(str what, u64 detail) {
    buf.Buf b = buf.make();
    string.utf8(detail, &mut b);
    log.error("{}: {}", what, buf.view(&b));
}
public extern "C" i32 quasar_NSApplicationMain(i32 argc, u64 argv) {
    u64 mb = bundle.quasar_CFBundleGetMainBundle();
    u64 cls = 0;
    if (mb != 0) {
        u64 nib = bundle.quasar_CFBundleGetValueForInfoDictionaryKey(mb, string.from_str("NSMainNibFile"));
        u64 sb = bundle.quasar_CFBundleGetValueForInfoDictionaryKey(mb, string.from_str("NSMainStoryboardFile"));
        if (sb != 0) fail(5, "NSApplicationMain: Info.plist names NSMainStoryboardFile, and storyboards are not available (docs/APPKIT.md A9d)", sb);
        u64 pc = bundle.quasar_CFBundleGetValueForInfoDictionaryKey(mb, string.from_str("NSPrincipalClass"));
        if (pc != 0 && base.type_of(pc) == base.TYPE_STRING) {
            u8[256] b = {};
            if (string.quasar_CFStringGetCString(pc, u64(addr(&b[0])), 256, string.ENC_UTF8)) cls = api.quasar_objc_getClass(u64(addr(&b[0])));
            if (cls == 0) fail(5, "NSApplicationMain: the NSPrincipalClass of Info.plist is not a class", pc);
        }
    }
    if (cls == 0) cls = app_class();
    u64 a = msg.send0(cls, fbase.sel("sharedApplication"));
    // The main nib, with the application as File's Owner (A9d); a nib
    // that is missing or does not load ends the program (status 5), the
    // loader's reason logged before.
    if (mb != 0) {
        u64 nib = bundle.quasar_CFBundleGetValueForInfoDictionaryKey(mb, string.from_str("NSMainNibFile"));
        if (nib != 0) {
            if (base.type_of(nib) != base.TYPE_STRING) fail(5, "NSApplicationMain: the NSMainNibFile of Info.plist is not a string", 0);
            u64 nb = msg.send0(fbase.cls(fbase.NSBUNDLE), fbase.sel("mainBundle"));
            u64 top = 0;
            if ((msg.send3(nb, fbase.sel("loadNibNamed:owner:topLevelObjects:"), nib, a, u64(usize(addr(&top)))) & 0xff) == 0) {
                fail(5, "NSApplicationMain: the main nib (NSMainNibFile) cannot be loaded", nib);
            }
            if (top != 0) fbase.retain(top);   // the main nib's objects live as long as the program
        }
    }
    u64 x = msg.send0(a, fbase.sel("run"));
    return 0;
}

// ---- the test script (AD-10) ----------------------------------------------------------------

static u64 SCRIPT = 0;       // the text (malloc'd copy), 0: none
static u64 SCRIPT_LEN = 0;
static u64 SCRIPT_POS = 0;
static u64 SCRIPT_LINE = 0;
static bool SCRIPT_READ = false;
static bool SCRIPT_DONE = false;

extern "C" { u64 malloc(usize n); }
void load_script() {
    unsafe {
        if (SCRIPT_READ) return;
        SCRIPT_READ = true;
        if (host.env("QUASAR_APPKIT_SCRIPT") is some(path)) {
            u8[4096] p = {};
            if (path.len >= 4095) {
                log.error("QUASAR_APPKIT_SCRIPT: the path is too long");
                exit(2);
            }
            for (usize i = 0; i < path.len; i++) p[i] = path[i];
            c_int fd = open(cp(u64(addr(&p[0]))), 0);
            if (fd < 0) {
                log.error("QUASAR_APPKIT_SCRIPT: cannot open {}", path);
                fflush(0);
                exit(2);
            }
            u64 cap = 65536;
            u64 b = malloc(usize(cap));
            u64 n = 0;
            while (true) {
                c_long r = read(fd, ptr_from_addr::<u8>(usize(b + n)), c_ulong(cap - n));
                if (r <= 0) break;
                n = n + u64(r);
                if (n == cap) {
                    log.error("QUASAR_APPKIT_SCRIPT: the script is longer than 64 KiB");
                    fflush(0);
                    exit(2);
                }
            }
            c_int c = close(fd);
            SCRIPT = b;
            SCRIPT_LEN = n;
        }
    }
}
public bool script_active() {
    load_script();
    unsafe { return SCRIPT != 0 && !SCRIPT_DONE; }
}
const c_char* cp(u64 a) { unsafe { return ptr_from_addr::<c_char>(usize(a)); } }

// The words of a line (at most 8), as byte ranges.
struct Words {
    u64[8] at;
    u64[8] len;
    u64 n;
    u64 rest;     // where the second word starts (for type)
}
u8 sbyte(u64 i) { unsafe { return base.load8(SCRIPT + i); } }
void split(u64 start, u64 end, Words& w) {
    (*w).n = 0;
    (*w).rest = end;
    u64 i = start;
    while (i < end && (*w).n < 8) {
        while (i < end && (sbyte(i) == 32 || sbyte(i) == 9)) i++;
        if (i >= end) break;
        u64 s = i;
        while (i < end && sbyte(i) != 32 && sbyte(i) != 9) i++;
        if ((*w).n == 1) (*w).rest = s;
        (*w).at[usize((*w).n)] = s;
        (*w).len[usize((*w).n)] = i - s;
        (*w).n = (*w).n + 1;
    }
}
bool word_is(Words& w, u64 k, str s) {
    if (k >= (*w).n || (*w).len[usize(k)] != u64(s.len)) return false;
    for (usize i = 0; i < s.len; i++) {
        if (sbyte((*w).at[usize(k)] + u64(i)) != s[i]) return false;
    }
    return true;
}
// A number (optional sign, digits, optional fraction).
optional<f64> word_num(Words& w, u64 k) {
    if (k >= (*w).n) return none;
    u64 s = (*w).at[usize(k)];
    u64 e = s + (*w).len[usize(k)];
    bool neg = false;
    if (s < e && sbyte(s) == 45) {
        neg = true;
        s++;
    }
    if (s >= e) return none;
    f64 v = 0.0;
    f64 scale = 0.0;
    bool digits = false;
    for (u64 i = s; i < e; i++) {
        u8 c = sbyte(i);
        if (c == 46 && scale == 0.0) {
            scale = 1.0;
        } else if (c >= 48 && c <= 57) {
            digits = true;
            if (scale == 0.0) {
                v = v * 10.0 + f64(c - 48);
            } else {
                scale = scale / 10.0;
                v = v + f64(c - 48) * scale;
            }
        } else {
            return none;
        }
    }
    if (!digits) return none;
    return some(neg ? 0.0 - v : v);
}
void script_error(str what) {
    unsafe {
        log.error("QUASAR_APPKIT_SCRIPT line {}: {}", SCRIPT_LINE, what);
        fflush(0);
        exit(2);
    }
}
u64 target_window() {
    u64 w = window.key_window();
    if (w == 0 && window.window_count() > 0) w = window.window_at(0);
    if (w == 0) script_error("there is no window to send it to");
    return w;
}
geometry.Point point_arg(Words& w, u64 k) {
    if (word_num(w, k) is some(x)) {
        if (word_num(w, k + 1) is some(y)) return geometry.Point{x, y};
    }
    script_error("expected X Y");
    return geometry.Point{0.0, 0.0};
}
// Modifier names joined with + (cmd, shift, ctrl, alt, fn).
u64 mods_of(u64 s, u64 e) {
    u64 flags = 0;
    u64 i = s;
    while (i < e) {
        u64 j = i;
        while (j < e && sbyte(j) != 43) j++;
        if (!mod_word(i, j, &mut flags)) script_error("unknown modifier");
        i = j + 1;
    }
    return flags;
}
bool same_range(u64 s, u64 e, str t) {
    if (e - s != u64(t.len)) return false;
    for (usize i = 0; i < t.len; i++) {
        if (sbyte(s + u64(i)) != t[i]) return false;
    }
    return true;
}
bool mod_word(u64 s, u64 e, u64& flags) {
    if (same_range(s, e, "cmd") || same_range(s, e, "command")) *flags = *flags | event.COMMAND;
    else if (same_range(s, e, "shift")) *flags = *flags | event.SHIFT;
    else if (same_range(s, e, "ctrl") || same_range(s, e, "control")) *flags = *flags | event.CONTROL;
    else if (same_range(s, e, "alt") || same_range(s, e, "opt") || same_range(s, e, "option")) *flags = *flags | event.OPTION;
    else if (same_range(s, e, "fn")) *flags = *flags | event.FUNCTION;
    else return false;
    return true;
}
void mouse(u64 w, u64 t, geometry.Point p, u64 flags, i64 clicks, u64 buttons) {
    u64 e = event.make(t, p, flags, event.now(), w);
    base.store64(e + event.E_CLICKS, u64(clicks));
    base.store64(e + event.E_BUTTON, t == event.RIGHT_DOWN || t == event.RIGHT_UP ? 1 : 0);
    geometry.Rect f = window.frame(w);
    event.set_mouse(geometry.Point{p.x + f.origin.x, p.y + f.origin.y}, buttons);
    post(e, false);
}

// macOS virtual key codes (Carbon's kVK_ values) for the ASCII keys.
u16 code_of(u8 c) {
    u8 l = c >= 65 && c <= 90 ? c + 32 : c;
    switch (l) {
        case 97: return 0;
        case 115: return 1;
        case 100: return 2;
        case 102: return 3;
        case 104: return 4;
        case 103: return 5;
        case 122: return 6;
        case 120: return 7;
        case 99: return 8;
        case 118: return 9;
        case 98: return 11;
        case 113: return 12;
        case 119: return 13;
        case 101: return 14;
        case 114: return 15;
        case 121: return 16;
        case 116: return 17;
        case 49: return 18;
        case 50: return 19;
        case 51: return 20;
        case 52: return 21;
        case 54: return 22;
        case 53: return 23;
        case 61: return 24;
        case 57: return 25;
        case 55: return 26;
        case 45: return 27;
        case 56: return 28;
        case 48: return 29;
        case 93: return 30;
        case 111: return 31;
        case 117: return 32;
        case 91: return 33;
        case 105: return 34;
        case 112: return 35;
        case 108: return 37;
        case 106: return 38;
        case 39: return 39;
        case 107: return 40;
        case 59: return 41;
        case 92: return 42;
        case 44: return 43;
        case 47: return 44;
        case 110: return 45;
        case 109: return 46;
        case 46: return 47;
        case 32: return 49;
        case 96: return 50;
        default: return 0xffff;
    }
}
// The unshifted ASCII key of a shifted US-keyboard symbol, or 0.
u8 unshifted(u8 c) {
    switch (c) {
        case 33: return 49;    // !, 1
        case 64: return 50;    // @, 2
        case 35: return 51;    // #, 3
        case 36: return 52;    // $, 4
        case 37: return 53;    // %, 5
        case 94: return 54;    // ^, 6
        case 38: return 55;    // &, 7
        case 42: return 56;    // *, 8
        case 40: return 57;    // (, 9
        case 41: return 48;    // ), 0
        case 95: return 45;    // _, -
        case 43: return 61;    // +, =
        case 123: return 91;    // {, [
        case 125: return 93;    // }, ]
        case 124: return 92;    // |, backslash
        case 58: return 59;    // :, ;
        case 34: return 39;    // double quote, quote
        case 60: return 44;    // <, ,
        case 62: return 46;    // >, .
        case 63: return 47;    // ?, /
        case 126: return 96;    // ~, backquote
        default: return 0;
    }
}
// The key code and modifier flags that type an ASCII character on a US
// keyboard (Shift for capitals and shifted symbols); 0xFFFF and none for
// a character with no key of its own.
u16 ascii_key(u8 c, u64& flags) {
    if (c >= 65 && c <= 90) {
        *flags = *flags | event.SHIFT;
        return code_of(c);
    }
    u8 plain = unshifted(c);
    if (plain != 0) {
        *flags = *flags | event.SHIFT;
        return code_of(plain);
    }
    return code_of(c);
}
// Posts a key down and up with the characters (one UTF-32 scalar).
void key(u64 w, u32 ch, u32 plain, u16 code, u64 flags) {
    u64 cs = string_of_scalar(ch);
    u64 ps = string_of_scalar(plain);
    for (u32 k = 0; k < 2; k++) {
        u64 e = event.make(k == 0 ? event.KEY_DOWN : event.KEY_UP, geometry.Point{getf(w, view.W_MOUSE), getf(w, view.W_MOUSE + 8)}, flags, event.now(), w);
        base.store64(e + event.E_CHARS, fbase.retain(cs));
        base.store64(e + event.E_PLAIN, fbase.retain(ps));
        base.store64(e + event.E_KEYCODE, u64(code));
        post(e, false);
    }
    fbase.release(cs);
    fbase.release(ps);
}
u64 string_of_scalar(u32 c) {
    u8[4] b = {};
    usize n = 0;
    if (c < 128) {
        b[0] = u8(c);
        n = 1;
    } else if (c < 2048) {
        b[0] = u8(192 | (c >> 6));
        b[1] = u8(128 | (c & 63));
        n = 2;
    } else if (c < 65536) {
        b[0] = u8(224 | (c >> 12));
        b[1] = u8(128 | ((c >> 6) & 63));
        b[2] = u8(128 | (c & 63));
        n = 3;
    } else {
        b[0] = u8(240 | (c >> 18));
        b[1] = u8(128 | ((c >> 12) & 63));
        b[2] = u8(128 | ((c >> 6) & 63));
        b[3] = u8(128 | (c & 63));
        n = 4;
    }
    return string.from_bytes(u64(addr(&b[0])), n, string.ENC_UTF8);
}
// A named key: its character (AppKit's function-key characters for the
// arrows and F keys) and key code; 0 when unknown.
u32 named_key(u64 s, u64 e, u16& code) {
    if (same_range(s, e, "return")) { *code = 36; return 13; }
    if (same_range(s, e, "enter")) { *code = 76; return 3; }
    if (same_range(s, e, "tab")) { *code = 48; return 9; }
    if (same_range(s, e, "space")) { *code = 49; return 32; }
    if (same_range(s, e, "escape") || same_range(s, e, "esc")) { *code = 53; return 27; }
    if (same_range(s, e, "delete") || same_range(s, e, "backspace")) { *code = 51; return 127; }
    if (same_range(s, e, "forwarddelete")) { *code = 117; return 0xF728; }
    if (same_range(s, e, "left")) { *code = 123; return 0xF702; }
    if (same_range(s, e, "right")) { *code = 124; return 0xF703; }
    if (same_range(s, e, "down")) { *code = 125; return 0xF701; }
    if (same_range(s, e, "up")) { *code = 126; return 0xF700; }
    if (same_range(s, e, "home")) { *code = 115; return 0xF729; }
    if (same_range(s, e, "end")) { *code = 119; return 0xF72B; }
    if (same_range(s, e, "pageup")) { *code = 116; return 0xF72C; }
    if (same_range(s, e, "pagedown")) { *code = 121; return 0xF72D; }
    if (e - s >= 2 && e - s <= 3 && sbyte(s) == 102) {
        u32 n = 0;
        for (u64 i = s + 1; i < e; i++) {
            u8 c = sbyte(i);
            if (c < 48 || c > 57) return 0;
            n = n * 10 + u32(c - 48);
        }
        if (n >= 1 && n <= 12) {
            u16[12] codes = {122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111};
            *code = codes[usize(n - 1)];
            return 0xF704 + n - 1;
        }
    }
    return 0;
}
void do_key(u64 w, Words& wd) {
    if ((*wd).n != 2) script_error("expected key SPEC");
    u64 s = (*wd).at[1];
    u64 e = s + (*wd).len[1];
    // The key is after the last + (a lone + is the plus key).
    u64 k = e;
    while (k > s && sbyte(k - 1) != 43) k--;
    if (k == e) k = e - 1;
    u64 flags = k > s ? mods_of(s, k - 1) : 0;
    u16 code = 0xffff;
    u32 ch = named_key(k, e, &mut code);
    if (ch == 0) {
        if (e - k != 1) script_error("unknown key");
        u8 c = sbyte(k);
        if (c < 32 || c > 126) script_error("unknown key");
        ch = u32(c);
        code = ascii_key(c, &mut flags);
    }
    if (ch >= 0xF700) flags = flags | event.FUNCTION;
    if (ch >= 0xF700 && ch <= 0xF703) flags = flags | event.NUMERIC_PAD;
    // charactersIgnoringModifiers keeps Shift (AppKit's definition);
    // characters also apply Control (a control character).
    u32 plain = ch;
    if ((flags & event.SHIFT) != 0 && ch >= 97 && ch <= 122) plain = ch - 32;
    u32 shown = plain;
    if ((flags & event.CONTROL) != 0 && plain >= 97 && plain <= 122) shown = plain - 96;
    if ((flags & event.CONTROL) != 0 && plain >= 65 && plain <= 90) shown = plain - 64;
    key(w, shown, plain, code, flags);
}
// type TEXT: one key per character (UTF-8 decoded).
void do_type(u64 w, Words& wd, u64 end) {
    if ((*wd).n < 2) script_error("expected type TEXT");
    u64 i = (*wd).rest;
    while (i < end) {
        u8 c = sbyte(i);
        u32 ch = 0;
        u64 n = 1;
        if (c < 128) {
            ch = u32(c);
        } else if ((c & 224) == 192 && i + 1 < end) {
            ch = (u32(c & 31) << 6) | u32(sbyte(i + 1) & 63);
            n = 2;
        } else if ((c & 240) == 224 && i + 2 < end) {
            ch = (u32(c & 15) << 12) | (u32(sbyte(i + 1) & 63) << 6) | u32(sbyte(i + 2) & 63);
            n = 3;
        } else if ((c & 248) == 240 && i + 3 < end) {
            ch = (u32(c & 7) << 18) | (u32(sbyte(i + 1) & 63) << 12) | (u32(sbyte(i + 2) & 63) << 6) | u32(sbyte(i + 3) & 63);
            n = 4;
        } else {
            script_error("the text is not UTF-8");
        }
        u64 flags = 0;
        u16 code = 0xffff;
        if (ch < 128) code = ascii_key(u8(ch), &mut flags);
        key(w, ch, ch, code, flags);
        i = i + n;
    }
}
// resize W H: the content size a user drags the corner to.
void do_resize(u64 w, Words& wd) {
    geometry.Point s = point_arg(wd, 1);
    if (s.x < 0.0 || s.y < 0.0) script_error("negative size");
    geometry.Rect f = window.frame(w);
    geometry.Rect target = window.frame_for(w, geometry.Rect{f.origin, geometry.Size{s.x, s.y}});
    geometry.Size z = target.size;
    geometry.Size mn = geometry.Size{getf(w, view.W_MIN), getf(w, view.W_MIN + 8)};
    geometry.Size mx = window.quasar_NSWindow_maxSize(w, 0);
    if (z.width < mn.width) z.width = mn.width;
    if (z.height < mn.height) z.height = mn.height;
    if (z.width > mx.width) z.width = mx.width;
    if (z.height > mx.height) z.height = mx.height;
    u64 d = base.load64(w + view.W_DELEGATE);
    u64 sel = fbase.sel("windowWillResize:toSize:");
    if (d != 0 && msg.responds(d, sel)) z = msg.send_id_size_size(d, sel, w, z);
    window.set_frame(w, geometry.Rect{geometry.Point{f.origin.x, f.origin.y + f.size.height - z.height}, z}, true);
}
void do_snapshot(u64 w, Words& wd) {
    if ((*wd).n != 2) script_error("expected snapshot NAME");
    u64 s = (*wd).at[1];
    u64 n = (*wd).len[1];
    for (u64 i = s; i < s + n; i++) {
        u8 c = sbyte(i);
        bool ok = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 95 || c == 46;
        if (!ok || n > 100) script_error("a snapshot name is letters, digits, '-', '_' and '.' (at most 100)");
    }
    update_windows();
    view.display_if_needed(w);
    u64 cg = base.load64(w + view.W_BACKING);
    if (cg == 0) script_error("the window has no content to snapshot");
    u64 img = bitmap.quasar_CGBitmapContextCreateImage(cg);
    u64 png = imageio.encode(imageio.KIND_PNG, img, 1.0);
    object.release(img);
    if (png == 0) script_error("the snapshot could not be encoded as PNG");
    u8[4200] path = {};
    usize k = 0;
    if (host.env("QUASAR_SNAPSHOT_DIR") is some(dir)) {
        if (dir.len > 4000) script_error("QUASAR_SNAPSHOT_DIR is too long");
        for (usize i = 0; i < dir.len; i++) path[i] = dir[i];
        k = dir.len;
        path[k] = 47;
        k++;
    }
    for (u64 i = 0; i < n; i++) {
        path[k] = sbyte(s + i);
        k++;
    }
    str ext = ".png";
    for (usize i = 0; i < 4; i++) {
        path[k] = ext[i];
        k++;
    }
    path[k] = 0;
    unsafe {
        c_int fd = open(cp(u64(addr(&path[0]))), 577, 420);   // O_WRONLY|O_CREAT|O_TRUNC, 0644
        if (fd < 0) script_error("the snapshot file cannot be written");
        u64 len = u64(cfdata.quasar_CFDataGetLength(png));
        c_long r = write(fd, ptr_from_addr::<u8>(usize(cfdata.quasar_CFDataGetBytePtr(png))), c_ulong(len));
        c_int c = close(fd);
        if (r != c_long(len)) script_error("the snapshot file could not be written completely");
    }
    object.release(png);
}
// Runs the next line of the script (posting its events, or doing it).
void script_step(u64 a, u64 mode) {
    unsafe {
        if (SCRIPT_POS >= SCRIPT_LEN) {
            SCRIPT_DONE = true;
            u64 x = msg.send1(a, fbase.sel("terminate:"), 0);
            log.warn("QUASAR_APPKIT_SCRIPT ended and the application did not terminate; Quasar stops it");
            fflush(0);
            exit(0);
        }
        u64 start = SCRIPT_POS;
        u64 end = start;
        while (end < SCRIPT_LEN && sbyte(end) != 10) end++;
        SCRIPT_POS = end + 1;
        SCRIPT_LINE++;
        u64 stop = end;
        if (stop > start && sbyte(stop - 1) == 13) stop--;
        Words wd = Words{{0, 0, 0, 0, 0, 0, 0, 0}, {0, 0, 0, 0, 0, 0, 0, 0}, 0, 0};
        split(start, stop, &mut wd);
        if (wd.n == 0 || sbyte(wd.at[0]) == 35) return;
        run_command(a, mode, &mut wd, stop);
    }
}
// The file panels' answer (cocoa/filepanel.nc): called with 1 and the
// paths (an NSArray of strings) for choose, 0 and nil for cancel; it
// returns 0, or why the answer is refused (a message for the error).
static u64 PANEL_HOOK = 0;
public void set_panel_hook(u64 f) { unsafe { PANEL_HOOK = f; } }
void panel_answer(Words& wd, bool choose) {
    u64 f = 0;
    unsafe { f = PANEL_HOOK; }
    if (f == 0) script_error("no file panel is waiting");
    u64 paths = 0;
    if (choose) {
        if ((*wd).n < 2) script_error("expected choose PATH...");
        paths = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), fbase.sel("array"));
        for (u64 k = 1; k < (*wd).n; k++) {
            u64 s = string.from_bytes(SCRIPT_ADDR() + (*wd).at[usize(k)], usize((*wd).len[usize(k)]), string.ENC_UTF8);
            u64 x = msg.send1(paths, msg.get(msg.ADD_OBJECT), s);
            fbase.release(s);
        }
    } else if ((*wd).n != 1) {
        script_error("expected cancel");
    }
    u64 why = base.call2(f, choose ? 1 : 0, paths);
    if (why != 0) {
        buf.Buf b = buf.make();
        string.utf8(why, &mut b);
        script_error(buf.view(&b));
    }
}
u64 SCRIPT_ADDR() { unsafe { return SCRIPT; } }
// The windows on screen (the window list holds only those ordered in),
// front to back, on standard error: "quasar:
// window: TITLE (W x H)" with the content size (a test checks what an
// application shows without reading its pixels).
void list_windows() {
    for (u64 i = 0; i < window.window_count(); i++) {
        u64 w = window.window_at(i);
        geometry.Size c = view.content_size(w);
        buf.Buf b = buf.make();
        buf.text(&mut b, "quasar: window: ");
        u64 t = base.load64(w + view.W_TITLE);
        if (t != 0) string.utf8(t, &mut b);
        buf.text(&mut b, " (");
        buf.signed(&mut b, i64(c.width + 0.5));
        buf.text(&mut b, " x ");
        buf.signed(&mut b, i64(c.height + 0.5));
        buf.text(&mut b, ")\n");
        unsafe {
            fflush(0);
            c_long r = write(2, ptr_from_addr::<u8>(usize(b.p)), c_ulong(b.len));
        }
        buf.release(&mut b);
    }
}
void run_command(u64 a, u64 mode, Words& wd, u64 stop) {
    if (word_is(wd, 0, "choose") || word_is(wd, 0, "cancel")) {
        bool choose = word_is(wd, 0, "choose");
        panel_answer(wd, choose);
        return;
    }
    if (word_is(wd, 0, "quit")) {
        u64 x = msg.send1(a, fbase.sel("terminate:"), 0);
        return;
    }
    if (word_is(wd, 0, "wait")) {
        if (word_num(wd, 1) is some(s)) {
            if (s < 0.0 || s > 60.0) script_error("wait takes 0 to 60 seconds");
            f64 until = event.now() + s;
            while (event.now() < until) {
                update_windows();
                i32 r = runloop.run_in(runloop.quasar_CFRunLoopGetMain(), mode, until - event.now(), false);
                if (r == runloop.FINISHED || r == runloop.STOPPED) break;
            }
            return;
        }
        script_error("expected wait SECONDS");
    }
    if (word_is(wd, 0, "windows")) {
        if ((*wd).n != 1) script_error("expected windows");
        list_windows();
        return;
    }
    u64 w = target_window();
    if (word_is(wd, 0, "click") || word_is(wd, 0, "doubleclick") || word_is(wd, 0, "tripleclick")) {
        geometry.Point p = point_arg(wd, 1);
        u64 flags = (*wd).n > 3 ? mods_of((*wd).at[3], (*wd).at[3] + (*wd).len[3]) : 0;
        i64 times = word_is(wd, 0, "click") ? 1 : (word_is(wd, 0, "doubleclick") ? 2 : 3);
        for (i64 k = 1; k <= times; k++) {
            mouse(w, event.LEFT_DOWN, p, flags, k, 1);
            mouse(w, event.LEFT_UP, p, flags, k, 0);
        }
    } else if (word_is(wd, 0, "rightclick")) {
        geometry.Point p = point_arg(wd, 1);
        mouse(w, event.RIGHT_DOWN, p, 0, 1, 2);
        mouse(w, event.RIGHT_UP, p, 0, 1, 0);
    } else if (word_is(wd, 0, "down")) {
        mouse(w, event.LEFT_DOWN, point_arg(wd, 1), 0, 1, 1);
    } else if (word_is(wd, 0, "drag")) {
        mouse(w, event.LEFT_DRAGGED, point_arg(wd, 1), 0, 1, 1);
    } else if (word_is(wd, 0, "up")) {
        mouse(w, event.LEFT_UP, point_arg(wd, 1), 0, 1, 0);
    } else if (word_is(wd, 0, "move")) {
        mouse(w, event.MOVED, point_arg(wd, 1), 0, 0, 0);
    } else if (word_is(wd, 0, "scroll")) {
        geometry.Point d = point_arg(wd, 1);
        geometry.Point p = geometry.Point{getf(w, view.W_MOUSE), getf(w, view.W_MOUSE + 8)};
        if ((*wd).n > 3) p = point_arg(wd, 3);
        u64 e = event.make(event.SCROLL, p, 0, event.now(), w);
        base.store64(e + event.E_DELTA, bitcast::<u64>(d.x));
        base.store64(e + event.E_DELTA + 8, bitcast::<u64>(d.y));
        post(e, false);
    } else if (word_is(wd, 0, "key")) {
        do_key(w, wd);
    } else if (word_is(wd, 0, "type")) {
        do_type(w, wd, stop);
    } else if (word_is(wd, 0, "resize")) {
        do_resize(w, wd);
    } else if (word_is(wd, 0, "snapshot")) {
        do_snapshot(w, wd);
    } else {
        script_error("unknown command");
    }
}

// ---- exported symbols ---------------------------------------------------------------------

public constexpr u32 COUNT = 4 + 2 + NNOTES;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSApplication";
        case 1: return "_OBJC_METACLASS_$_NSApplication";
        case 2: return "_NSApp";
        case 3: return "_NSApplicationMain";
        case 4: return "_NSEventTrackingRunLoopMode";
        case 5: return "_NSModalPanelRunLoopMode";
        default: {
            if (i < COUNT) {
                if (i == 6) return "_NSApplicationWillFinishLaunchingNotification";
                if (i == 7) return "_NSApplicationDidFinishLaunchingNotification";
                if (i == 8) return "_NSApplicationWillBecomeActiveNotification";
                if (i == 9) return "_NSApplicationDidBecomeActiveNotification";
                if (i == 10) return "_NSApplicationWillResignActiveNotification";
                if (i == 11) return "_NSApplicationDidResignActiveNotification";
                if (i == 12) return "_NSApplicationWillTerminateNotification";
                if (i == 13) return "_NSApplicationDidHideNotification";
            }
            return "";
        }
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i == 0) return CLS;
        if (i == 1) return CLS == 0 ? 0 : classes.isa(CLS);
        if (i == 2) return u64(addr(&NSAPP));
        if (i == 3) return base.fn_addr(quasar_NSApplicationMain);
        init_strings();
        if (i == 4 || i == 5) {
            MODE_CELLS[usize(i - 4)] = MODES[usize(i - 4)];
            return u64(addr(&MODE_CELLS[usize(i - 4)]));
        }
        if (i < COUNT) {
            NOTE_CELLS[usize(i - 6)] = NOTES[usize(i - 6)];
            return u64(addr(&NOTE_CELLS[usize(i - 6)]));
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
    if (base.same(n, "_NSApplicationMain")) return false;
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}

// ---- installing ----------------------------------------------------------------------------

public void install() {
    u64 a = fbase.define("NSApplication", view.responder_class(), 0, APP_SIZE);
    unsafe { CLS = a; }
    fbase.cm(a, "sharedApplication", "@16@0:8", base.fn_addr(quasar_NSApplication_sharedApplication));
    fbase.im(a, "init", "@16@0:8", base.fn_addr(quasar_NSApplication_init));
    fbase.im(a, "delegate", "@16@0:8", base.fn_addr(quasar_NSApplication_delegate));
    fbase.im(a, "setDelegate:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_setDelegate));
    fbase.im(a, "finishLaunching", "v16@0:8", base.fn_addr(quasar_NSApplication_finishLaunching));
    fbase.im(a, "run", "v16@0:8", base.fn_addr(quasar_NSApplication_run));
    fbase.im(a, "stop:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_stop));
    fbase.im(a, "terminate:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_terminate));
    fbase.im(a, "replyToApplicationShouldTerminate:", "v20@0:8c16", base.fn_addr(quasar_NSApplication_replyToTerminate));
    fbase.im(a, "isRunning", "c16@0:8", base.fn_addr(quasar_NSApplication_isRunning));
    fbase.im(a, "isActive", "c16@0:8", base.fn_addr(quasar_NSApplication_isActive));
    fbase.im(a, "activateIgnoringOtherApps:", "v20@0:8c16", base.fn_addr(quasar_NSApplication_activate));
    fbase.im(a, "activate", "v16@0:8", base.fn_addr(quasar_NSApplication_activateNow));
    fbase.im(a, "deactivate", "v16@0:8", base.fn_addr(quasar_NSApplication_deactivate));
    fbase.im(a, "sendEvent:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_sendEvent));
    fbase.im(a, "postEvent:atStart:", "v28@0:8@16c24", base.fn_addr(quasar_NSApplication_postEvent));
    fbase.im(a, "nextEventMatchingMask:untilDate:inMode:dequeue:", "@44@0:8Q16@24@32c40", base.fn_addr(quasar_NSApplication_nextEvent));
    fbase.im(a, "discardEventsMatchingMask:beforeEvent:", "v32@0:8Q16@24", base.fn_addr(quasar_NSApplication_discardEvents));
    fbase.im(a, "currentEvent", "@16@0:8", base.fn_addr(quasar_NSApplication_currentEvent));
    fbase.im(a, "sendAction:to:from:", "c40@0:8:16@24@32", base.fn_addr(quasar_NSApplication_sendAction));
    fbase.im(a, "targetForAction:", "@24@0:8:16", base.fn_addr(quasar_NSApplication_targetForAction));
    fbase.im(a, "targetForAction:to:from:", "@40@0:8:16@24@32", base.fn_addr(quasar_NSApplication_targetForActionToFrom));
    fbase.im(a, "tryToPerform:with:", "c32@0:8:16@24", base.fn_addr(quasar_NSApplication_tryToPerform));
    fbase.im(a, "keyWindow", "@16@0:8", base.fn_addr(quasar_NSApplication_keyWindow));
    fbase.im(a, "mainWindow", "@16@0:8", base.fn_addr(quasar_NSApplication_mainWindow));
    fbase.im(a, "windows", "@16@0:8", base.fn_addr(quasar_NSApplication_windows));
    fbase.im(a, "orderedWindows", "@16@0:8", base.fn_addr(quasar_NSApplication_windows));
    fbase.im(a, "windowWithWindowNumber:", "@24@0:8q16", base.fn_addr(quasar_NSApplication_windowWithNumber));
    fbase.im(a, "updateWindows", "v16@0:8", base.fn_addr(quasar_NSApplication_updateWindows));
    fbase.im(a, "setWindowsNeedUpdate:", "v20@0:8c16", base.fn_addr(quasar_NSApplication_nothing1));
    fbase.im(a, "activationPolicy", "q16@0:8", base.fn_addr(quasar_NSApplication_activationPolicy));
    fbase.im(a, "setActivationPolicy:", "c24@0:8q16", base.fn_addr(quasar_NSApplication_setActivationPolicy));
    fbase.im(a, "mainMenu", "@16@0:8", base.fn_addr(quasar_NSApplication_mainMenu));
    fbase.im(a, "setMainMenu:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_setMainMenu));
    fbase.im(a, "applicationIconImage", "@16@0:8", base.fn_addr(quasar_NSApplication_icon));
    fbase.im(a, "setApplicationIconImage:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_setIcon));
    fbase.im(a, "isHidden", "c16@0:8", base.fn_addr(quasar_NSApplication_isHidden));
    fbase.im(a, "hide:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_hide));
    fbase.im(a, "unhide:", "v24@0:8@16", base.fn_addr(quasar_NSApplication_unhide));
    fbase.im(a, "requestUserAttention:", "q24@0:8Q16", base.fn_addr(quasar_NSApplication_requestAttention));
    u64 w = window.window_class();
    fbase.im(w, "nextEventMatchingMask:", "@24@0:8Q16", base.fn_addr(quasar_NSWindow_nextEvent));
    fbase.im(w, "nextEventMatchingMask:untilDate:inMode:dequeue:", "@44@0:8Q16@24@32c40", base.fn_addr(quasar_NSWindow_nextEventLong));
}
