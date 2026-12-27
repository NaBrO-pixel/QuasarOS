// emulator.cocoa.gtkwin: the window system (docs/APPKIT.md A5; AD-3,
// AD-4, AD-5, AD-7; docs/FRAMEWORKS.md §7d), over GTK 4.
//
// AD-4: libgtk-4.so.1 is opened with dlopen when NSApplication is
// initialized (QUASAR_GTK_LIBRARY names another file); command-line
// programs never load it. The backend is chosen then:
// - QUASAR_APPKIT_SCRIPT set, or QUASAR_APPKIT_BACKEND=offscreen: the
//   offscreen windows of AD-10, as before;
// - otherwise GTK. Without GTK 4, or without a display (gtk_init_check
//   fails: WAYLAND_DISPLAY and DISPLAY unset or unreachable), Quasar says
//   which and exits with status 5, before the program's code runs on.
//
// AD-3: each NSWindow that is ordered in gets a GtkWindow holding one
// GtkDrawingArea, which paints the window's backing store (Quasar draws
// the views, AD-10's code); the title bar is GTK's. The GtkWindow is
// made the first time the window is shown and destroyed with the
// NSWindow. Its title is the window's; the application ID (Wayland's
// app_id) is the one QuasarOS gives a macOS application's windows
// (DESKTOP.md DD-11, DD-12): "quasar." and the main bundle's identifier,
// or "quasar.app-" and the program's file name, with every byte outside
// [A-Za-z0-9._-] replaced by '_'.
//
// AD-5: the main run loop polls GLib's main context with its own
// descriptors (runloop.set_host_poll), so GTK runs whenever the main
// thread waits in a run loop. GTK's callbacks run inside GLib's dispatch;
// they never run the program's code there (a mouseDown: that tracked the
// mouse with nextEventMatchingMask: would wait for events GLib cannot
// deliver while its source is being dispatched). They queue what
// happened: input as NSEvents in NSApp's queue, and the window changes
// (a size from the compositor, the close button, activation) as actions
// that a run loop source in the common modes performs afterwards.
//
// AD-7: Wayland does not let a client place its windows or learn their
// positions. A window's frame keeps the origin the program set (so its
// arithmetic stays consistent); the compositor places the window. Sizes
// are honoured both ways: a size the program sets is GTK's default size,
// and a size the compositor gives (the user resizing) becomes the
// window's frame, its top left kept. NSScreen's frame is the first
// monitor's size (one screen); its visible frame is the same less the
// menu bar Quasar reserves in its own coordinates (AD-8's bar is drawn
// in the window). Window levels are kept and order Quasar's list; the
// compositor stacks the windows itself.
//
// Quasar's choices: the minimum size is the drawing area's size request;
// GTK 4 has no maximum size, so a maximum is not enforced on the
// compositor's sizes (the program's are clamped as before). The
// delegate's windowWillResize:toSize: is not asked about the
// compositor's sizes. Closing with the title bar's button is
// performClose: (windowShouldClose:), so a program can refuse. A sheet's
// GtkWindow is transient for its parent's and modal; a window running a
// modal loop is modal and transient for the main window (cocoa/modal.nc).
@mode(controlled) module emulator.cocoa.gtkwin;
import emulator.cocoa.event;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.core.log;
import emulator.graphics.bitmap;
import emulator.graphics.cairo;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.fbase;
import emulator.runtime.sysinfo;
import emulator.system.host;

extern "C" {
    c_void* dlopen(const c_char* name, c_int flags);
    c_void* dlsym(c_void* handle, const c_char* name);
    c_char* getenv(const c_char* name);
    c_int fflush(c_void* f);
    void exit(c_int status);
}

constexpr u32 NFN = 79;
str<'static> fn_name(u32 i) {
    switch (i) {
        case 0: return "gtk_get_major_version";
        case 1: return "gtk_get_minor_version";
        case 2: return "gtk_init_check";
        case 3: return "gtk_window_new";
        case 4: return "gtk_window_set_title";
        case 5: return "gtk_window_set_default_size";
        case 6: return "gtk_drawing_area_new";
        case 7: return "gtk_drawing_area_set_draw_func";
        case 8: return "gtk_window_set_child";
        case 9: return "gtk_window_present";
        case 10: return "gtk_window_destroy";
        case 11: return "gtk_widget_queue_draw";
        case 12: return "g_signal_connect_data";
        case 13: return "g_main_context_default";
        case 14: return "g_main_context_acquire";
        case 15: return "g_main_context_prepare";
        case 16: return "g_main_context_query";
        case 17: return "g_main_context_check";
        case 18: return "g_main_context_dispatch";
        case 19: return "gtk_window_minimize";
        case 20: return "gtk_window_fullscreen";
        case 21: return "gtk_window_unfullscreen";
        case 22: return "gdk_display_get_default";
        case 23: return "gdk_display_get_monitors";
        case 24: return "g_list_model_get_n_items";
        case 25: return "g_list_model_get_item";
        case 26: return "gdk_monitor_get_geometry";
        case 27: return "gdk_monitor_get_scale_factor";
        case 28: return "g_object_unref";
        case 29: return "g_set_prgname";
        case 30: return "gtk_widget_set_visible";
        case 31: return "gtk_window_set_resizable";
        case 32: return "gtk_window_set_decorated";
        case 33: return "gtk_widget_set_size_request";
        case 34: return "gtk_window_is_active";
        case 35: return "gtk_get_micro_version";
        case 36: return "gtk_widget_get_width";
        case 37: return "gtk_widget_get_height";
        case 38: return "gtk_event_controller_motion_new";
        case 39: return "gtk_gesture_click_new";
        case 40: return "gtk_gesture_single_set_button";
        case 41: return "gtk_gesture_single_get_current_button";
        case 42: return "gtk_event_controller_scroll_new";
        case 43: return "gtk_event_controller_scroll_get_unit";
        case 44: return "gtk_event_controller_key_new";
        case 45: return "gtk_widget_add_controller";
        case 46: return "gtk_event_controller_get_current_event_state";
        case 47: return "gtk_event_controller_get_current_event";
        case 48: return "gtk_im_multicontext_new";
        case 49: return "gtk_im_context_set_client_widget";
        case 50: return "gtk_im_context_filter_keypress";
        case 51: return "gtk_im_context_focus_in";
        case 52: return "gtk_im_context_focus_out";
        case 53: return "gdk_keyval_to_unicode";
        case 54: return "gtk_widget_set_focusable";
        case 55: return "gtk_widget_grab_focus";
        case 56: return "gtk_widget_set_cursor_from_name";
        case 57: return "gtk_im_context_reset";
        case 58: return "gdk_display_get_clipboard";
        case 59: return "gdk_clipboard_set_content";
        case 60: return "gdk_content_provider_new_for_bytes";
        case 61: return "gdk_content_provider_new_union";
        case 62: return "g_bytes_new";
        case 63: return "g_bytes_get_data";
        case 64: return "g_bytes_unref";
        case 65: return "gdk_clipboard_get_formats";
        case 66: return "gdk_content_formats_contain_mime_type";
        case 67: return "gdk_clipboard_is_local";
        case 68: return "gdk_clipboard_read_async";
        case 69: return "gdk_clipboard_read_finish";
        case 70: return "g_input_stream_close";
        case 71: return "g_input_stream_read_bytes_async";
        case 72: return "g_input_stream_read_bytes_finish";
        case 73: return "g_main_context_iteration";
        case 74: return "g_error_free";
        case 75: return "g_bytes_get_size";
        case 76: return "gdk_content_provider_new_for_bytes";
        case 77: return "gtk_window_set_transient_for";
        case 78: return "gtk_window_set_modal";
        default: return "";
    }
}
static u64[79] FNS = {};   // NFN
static bool LOADED = false;
static u64 HANDLE = 0;    // the library (for the optional functions)
static u64 VERSION = 0;   // major * 10000 + minor * 100 + micro
static u64 CONTEXT = 0;   // GLib's default main context
static i32 PRIORITY = 0;  // from the last prepare
static u64 SOURCE = 0;    // the run loop source that performs ACTIONS
static u64 POST = 0;      // void post(u64 event, u64 front): NSApp's queue (cocoa/application.nc)
static u64 AFTER = 0;     // void after(): NSApp's checks after a change (the last window closed)
static bool CONNECTED = false;
static bool DECIDED = false;

const c_char* cname(str n, u8[96]& b) {
    usize k = n.len < 95 ? n.len : 95;
    for (usize i = 0; i < k; i++) (*b)[i] = n[i];
    (*b)[k] = 0;
    unsafe { return ptr_cast::<const c_char*>(&(*b)[0]); }
}
u64 fnat(u32 i) {
    unsafe {
        if (!LOADED) base.fatal("GTK is used before it was loaded");
        return FNS[usize(i)];
    }
}
u64 c0(u32 i, u64 a) { return cairo.call(fnat(i), a, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c1(u32 i, u64 a, u64 b) { return cairo.call(fnat(i), a, b, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c2(u32 i, u64 a, u64 b, u64 c) { return cairo.call(fnat(i), a, b, c, 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c3(u32 i, u64 a, u64 b, u64 c, u64 d) { return cairo.call(fnat(i), a, b, c, d, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c4(u32 i, u64 a, u64 b, u64 c, u64 d, u64 e) { return cairo.call(fnat(i), a, b, c, d, e, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
u64 c5(u32 i, u64 a, u64 b, u64 c, u64 d, u64 e, u64 f) { return cairo.call(fnat(i), a, b, c, d, e, f, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
i64 sx(u64 v) { return i64(bitcast::<i32>(u32(v & 0xffffffff))); }

// Why GTK is missing: 1 not found, 2 a function missing, 3 older than 4.0.
u32 load() {
    u8[96] b = {};
    unsafe {
        const c_char* other = getenv(cname("QUASAR_GTK_LIBRARY", &mut b));
        c_void* h = other != null ? dlopen(other, 2) : dlopen(cname("libgtk-4.so.1", &mut b), 2);
        if (h == null) return 1;
        HANDLE = u64(addr(h));
        for (u32 i = 0; i < NFN; i++) {
            c_void* p = dlsym(h, cname(fn_name(i), &mut b));
            if (p == null) return 2;
            FNS[usize(i)] = u64(addr(p));
        }
        LOADED = true;
        VERSION = (c0(0, 0) & 0xffffffff) * 10000 + (c0(1, 0) & 0xffffffff) * 100 + (c0(35, 0) & 0xffffffff);
        if (VERSION < 40800) return 3;   // gtk_event_controller_scroll_get_unit
    }
    return 0;
}

// GTK's version (major * 10000 + minor * 100 + micro), 0 before connect.
public u64 version() { unsafe { return VERSION; } }
public bool connected() { unsafe { return CONNECTED; } }

void refuse(str why) {
    log.error("AppKit: {}; set QUASAR_APPKIT_BACKEND=offscreen to run without a display (docs/APPKIT.md A5)", why);
    unsafe {
        c_int r = fflush(null);
        exit(5);
    }
}

bool id_byte(u8 c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '-' || c == '_';
}

// The application ID (the file comment): "quasar." and the main bundle's
// identifier, or "quasar.app-" and the program's file name.
void set_app_id() {
    buf.Buf raw = buf.make();
    u64 mb = bundle.quasar_CFBundleGetMainBundle();
    u64 id = mb != 0 ? bundle.quasar_CFBundleGetIdentifier(mb) : 0;
    buf.Buf b = buf.make();
    buf.text(&mut b, "quasar.");
    if (id != 0) {
        string.utf8(id, &mut raw);
    }
    if (raw.len == 0) {
        buf.text(&mut b, "app-");
        u64 n = sysinfo.progname();
        for (u64 i = 0; n != 0 && i < 255; i++) {
            u8 c = u8(base.load32(n + i) & 0xff);
            if (c == 0) break;
            buf.byte(&mut raw, c);
        }
    }
    for (usize i = 0; i < raw.len; i++) {
        u8 c = u8(base.load32(raw.p + u64(i)) & 0xff);
        buf.byte(&mut b, id_byte(c) ? c : '_');
    }
    buf.byte(&mut b, 0);
    u64 r = c0(29, b.p);
    buf.release(&mut b);
    buf.release(&mut raw);
}

// Called by -[NSApplication init] with NSApp's post function. Chooses the
// backend; with GTK, connects or exits with status 5.
public void connect(u64 post, u64 after) {
    unsafe {
        if (DECIDED) return;
        DECIDED = true;
        POST = post;
        AFTER = after;
    }
    if (host.env("QUASAR_APPKIT_SCRIPT") is some(s)) return;
    if (host.env("QUASAR_APPKIT_BACKEND") is some(v)) {
        if (v == "offscreen") return;
        if (v != "gtk") log.warn("QUASAR_APPKIT_BACKEND={} is not gtk or offscreen; using gtk", v);
    }
    u32 why = load();
    if (why == 1) refuse("GTK 4 (libgtk-4.so.1, or QUASAR_GTK_LIBRARY) could not be loaded; install the libgtk-4-1 package");
    if (why == 2) refuse("libgtk-4.so.1 lacks a function Quasar uses (GTK 4.8 or later is needed)");
    if (why == 3) refuse("GTK 4.8 or later is needed");
    set_app_id();
    if ((c0(2, 0) & 0xffffffff) == 0) refuse("no display: GTK could not connect (WAYLAND_DISPLAY and DISPLAY unset or unreachable)");
    unsafe {
        CONTEXT = c0(13, 0);
        u64 r = c0(14, CONTEXT);
        u64[10] ctx = {0, 0, 0, 0, 0, 0, 0, 0, 0, base.fn_addr(quasar_gtk_actions)};
        SOURCE = runloop.quasar_CFRunLoopSourceCreate(0, 0, u64(addr(&ctx[0])));
        runloop.quasar_CFRunLoopAddSource(runloop.quasar_CFRunLoopGetMain(), SOURCE, runloop.common_modes());
        CONNECTED = true;
    }
    read_screen();
    read_appearance();
    u64 d = c0(22, 0);
    if (d != 0) {
        unsafe { CLIPBOARD = c0(58, d); }
        connect_signal(clipboard(), "changed", base.fn_addr(quasar_gtk_clip_changed), 0);
    }
    runloop.set_host_poll(base.fn_addr(quasar_gtk_poll));
    view.set_host(base.fn_addr(quasar_gtk_host));
}

// NSScreen from the first monitor (AD-7).
void read_screen() {
    u64 d = c0(22, 0);
    if (d == 0) return;
    u64 list = c0(23, d);
    if (list == 0 || (c0(24, list) & 0xffffffff) == 0) return;
    u64 m = c1(25, list, 0);
    if (m == 0) return;
    i32[4] g = {0, 0, 0, 0};
    unsafe { u64 r = c1(26, m, u64(addr(&mut g[0]))); }
    u64 r = c0(28, m);
    if (g[2] > 0 && g[3] > 0) window.set_screen_size(f64(g[2]), f64(g[3]));
}

// ---- AD-5: GLib's main context in the main run loop ---------------------------------------

public extern "C" u64 quasar_gtk_poll(u64 phase, u64 fds, u64 cap) {
    u64 ctx = 0;
    unsafe { ctx = CONTEXT; }
    if (phase == 0) {
        i32 prio = 0;
        i32 timeout = -1;
        bool ready = false;
        unsafe {
            ready = (c1(15, ctx, u64(addr(&mut prio))) & 0xffffffff) != 0;
            PRIORITY = prio;
        }
        u64 n = 0;
        unsafe { n = c4(16, ctx, bitcast::<u64>(i64(prio)) & 0xffffffff, u64(addr(&mut timeout)), fds, cap) & 0xffffffff; }
        if (n > cap) n = cap;
        if (ready) timeout = 0;
        u64 want = timeout < 0 ? 0 : u64(timeout) + 1;
        return n | (want << 32);
    }
    i32 prio = 0;
    unsafe { prio = PRIORITY; }
    if ((c3(17, ctx, bitcast::<u64>(i64(prio)) & 0xffffffff, fds, cap) & 0xffffffff) != 0) {
        u64 r = c0(18, ctx);
    }
    return cap;
}

// ---- actions: what GTK reported, performed outside GLib's dispatch ------------------------

constexpr u64 A_SIZE = 1;     // a, b: the drawing area's new size
constexpr u64 A_CLOSE = 2;    // the close button
constexpr u64 A_ACTIVE = 3;   // a: 1 active, 0 not
static u64[1024] ACTIONS = {};   // 256 × {kind, window (retained), a, b}
static u64 NACTIONS = 0;

void queue(u64 kind, u64 w, u64 a, u64 b) {
    unsafe {
        // A newer size replaces an older one still waiting.
        if (kind == A_SIZE) {
            for (u64 i = 0; i < NACTIONS; i++) {
                if (ACTIONS[usize(i * 4)] == A_SIZE && ACTIONS[usize(i * 4 + 1)] == w) {
                    ACTIONS[usize(i * 4 + 2)] = a;
                    ACTIONS[usize(i * 4 + 3)] = b;
                    return;
                }
            }
        }
        if (NACTIONS == 256) {
            log.warn("AppKit: more than 256 window changes are waiting; one is dropped");
            return;
        }
        u64 k = NACTIONS * 4;
        ACTIONS[usize(k)] = kind;
        ACTIONS[usize(k + 1)] = fbase.retain(w);
        ACTIONS[usize(k + 2)] = a;
        ACTIONS[usize(k + 3)] = b;
        NACTIONS++;
        runloop.quasar_CFRunLoopSourceSignal(SOURCE);
    }
}

static bool FROM_HOST = false;   // the window change came from GTK: not sent back

public extern "C" void quasar_gtk_actions(u64 info) {
    while (true) {
        u64 kind = 0;
        u64 w = 0;
        u64 a = 0;
        u64 b = 0;
        unsafe {
            if (NACTIONS == 0) return;
            kind = ACTIONS[0];
            w = ACTIONS[1];
            a = ACTIONS[2];
            b = ACTIONS[3];
            for (u64 i = 4; i < NACTIONS * 4; i++) ACTIONS[usize(i - 4)] = ACTIONS[usize(i)];
            NACTIONS--;
        }
        if (kind == A_SIZE) apply_size(w, f64(a), f64(b));
        if (kind == A_CLOSE) {
            u64 x = msg.send1(w, fbase.sel("performClose:"), 0);
            unsafe { x = base.call1(AFTER, 0); }
        }
        if (kind == A_ACTIVE && a != 0 && base.load64(w + view.W_VISIBLE) != 0) {
            u64 x = msg.send0(w, fbase.sel("makeKeyWindow"));
            x = msg.send0(w, fbase.sel("makeMainWindow"));
        }
        fbase.release(w);
    }
}

// The compositor's size for w's content: the frame follows, its top left
// kept.
void apply_size(u64 w, f64 cw, f64 ch) {
    geometry.Size cs = view.area_size(w);
    if (cs.width == cw && cs.height == ch) return;
    geometry.Rect f = window.frame(w);
    geometry.Rect nf = window.frame_for(w, geometry.Rect{f.origin, geometry.Size{cw, ch - view.bar_height(w)}});
    nf.origin.y = f.origin.y + f.size.height - nf.size.height;
    unsafe { FROM_HOST = true; }
    window.set_frame(w, nf, true);
    unsafe { FROM_HOST = false; }
}

// ---- GTK's callbacks (inside GLib's dispatch: they only queue) ----------------------------

public extern "C" void quasar_gtk_draw(u64 area, u64 cr, i32 width, i32 height, u64 w) {
    u64 cg = view.window_backing(w);
    if (cg == 0) return;
    u64 s = bitmap.surface(cg);
    if (s == 0) return;
    cairo.set_source_surface(cr, s, 0.0, 0.0);
    cairo.paint(cr);
}
public extern "C" void quasar_gtk_resize(u64 area, i32 width, i32 height, u64 w) {
    if (width > 0 && height > 0) queue(A_SIZE, w, u64(width), u64(height));
}
public extern "C" i32 quasar_gtk_close_request(u64 gw, u64 w) {
    queue(A_CLOSE, w, 0, 0);
    return 1;   // the window stays until -[NSWindow close]
}
public extern "C" void quasar_gtk_active(u64 gw, u64 pspec, u64 w) {
    u64 active = c0(34, gw) & 0xffffffff;
    u64 rec = base.load64(w + view.W_HOST);
    if (rec != 0 && base.load64(rec + 16) != 0) {
        u64 r = c0(active != 0 ? 51 : 52, base.load64(rec + 16));
    }
    queue(A_ACTIVE, w, active, 0);
}

// ---- the window code's notices (view.host) ------------------------------------------------

// The record at W_HOST: {GtkWindow, GtkDrawingArea}.
u64 gtk_window(u64 w) {
    u64 r = base.load64(w + view.W_HOST);
    return r == 0 ? 0 : base.load64(r);
}
u64 area_of(u64 w) {
    u64 r = base.load64(w + view.W_HOST);
    return r == 0 ? 0 : base.load64(r + 8);
}
u64 cstr(u64 o, buf.Buf& b) {
    if (o != 0) string.utf8(o, b);
    buf.byte(b, 0);
    return (*b).p;
}
void set_title(u64 w) {
    buf.Buf b = buf.make();
    u64 r = c1(4, gtk_window(w), cstr(base.load64(w + view.W_TITLE), &mut b));
    buf.release(&mut b);
}
void set_limits(u64 w) {
    geometry.Rect m = window.content_for(w, geometry.Rect{geometry.Point{0.0, 0.0}, window.quasar_NSWindow_minSize(w, 0)});
    if (m.size.height >= 1.0) m.size.height = m.size.height + view.bar_height(w);
    i64 mw = m.size.width >= 1.0 ? i64(m.size.width) : -1;
    i64 mh = m.size.height >= 1.0 ? i64(m.size.height) : -1;
    u64 r = c2(33, area_of(w), bitcast::<u64>(mw) & 0xffffffff, bitcast::<u64>(mh) & 0xffffffff);
}
public void connect_signal(u64 obj, str name, u64 handler, u64 data) {
    u8[96] nb = {};
    u64 r = 0;
    unsafe {
        const c_char* n = cname(name, &mut nb);
        r = c5(12, obj, u64(addr(&nb[0])), handler, data, 0, 0);
    }
}
void make(u64 w) {
    u64 st = base.load64(w + view.W_STYLE);
    u64 gw = c0(3, 0);
    u64 area = c0(6, 0);
    u64 rec = base.mem_zalloc(24);
    base.store64(rec, gw);
    base.store64(rec + 8, area);
    base.store64(w + view.W_HOST, rec);
    u64 r = c3(7, area, base.fn_addr(quasar_gtk_draw), w, 0);
    geometry.Size cs = view.area_size(w);
    r = c2(5, gw, u64(cs.width < 1.0 ? 1.0 : cs.width), u64(cs.height < 1.0 ? 1.0 : cs.height));
    r = c1(31, gw, (st & window.RESIZABLE) != 0 ? 1 : 0);
    r = c1(32, gw, (st & window.TITLED) != 0 ? 1 : 0);
    r = c1(8, gw, area);
    set_title(w);
    set_limits(w);
    connect_signal(gw, "close-request", base.fn_addr(quasar_gtk_close_request), w);
    connect_signal(gw, "notify::is-active", base.fn_addr(quasar_gtk_active), w);
    connect_signal(area, "resize", base.fn_addr(quasar_gtk_resize), w);
    if ((st & window.FULL_SCREEN) != 0) r = c0(20, gw);
    add_input(w, gw, area, rec);
    apply_cursor(w);
}

// A sheet is transient for its parent and modal; a window running a
// modal loop is modal (transient for the main window when there is one).
void set_modal(u64 w) {
    u64 gw = gtk_window(w);
    u64 parent = base.load64(w + view.W_SHEET_PARENT);
    bool modal = parent != 0 || base.load64(w + view.W_MODAL) != 0;
    if (parent == 0 && modal) parent = window.main_window();
    if (parent == w) parent = 0;
    u64 pg = parent != 0 && base.load64(parent + view.W_HOST) != 0 ? gtk_window(parent) : 0;
    u64 r = c1(77, gw, modal ? pg : 0);
    r = c1(78, gw, modal ? 1 : 0);
}
public extern "C" u64 quasar_gtk_host(u64 op, u64 w, u64 arg) {
    if (op == view.H_CURSOR) {
        for (u64 i = 0; i < window.window_count(); i++) apply_cursor(window.window_at(i));
        return 0;
    }
    if (w == 0) return 0;
    if (op == view.H_SHOW) {
        if (base.load64(w + view.W_HOST) == 0) make(w);
        set_modal(w);
        u64 r = c0(9, gtk_window(w));
        return 0;
    }
    if (base.load64(w + view.W_HOST) == 0) return 0;
    u64 gw = gtk_window(w);
    if (op == view.H_HIDE) {
        u64 r = base.load64(w + view.W_MINIATURIZED) != 0 ? c0(19, gw) : c1(30, gw, 0);
    } else if (op == view.H_TITLE) {
        set_title(w);
    } else if (op == view.H_SIZE) {
        bool from_host = false;
        unsafe { from_host = FROM_HOST; }
        if (!from_host) {
            geometry.Size cs = view.area_size(w);
            u64 r = c2(5, gw, u64(cs.width < 1.0 ? 1.0 : cs.width), u64(cs.height < 1.0 ? 1.0 : cs.height));
        }
    } else if (op == view.H_DRAWN) {
        u64 r = c0(11, area_of(w));
    } else if (op == view.H_FULL_SCREEN) {
        u64 r = c0(arg != 0 ? 20 : 21, gw);
    } else if (op == view.H_LIMITS) {
        set_limits(w);
    } else if (op == view.H_MODAL) {
        set_modal(w);
    } else if (op == view.H_GONE) {
        u64 rec = base.load64(w + view.W_HOST);
        base.store64(w + view.W_HOST, 0);
        u64 r = c0(10, gw);
        if (base.load64(rec + 16) != 0) r = c0(28, base.load64(rec + 16));
        base.mem_free(rec);
    }
    return 0;
}

// ---- the file dialog (A8: cocoa/filepanel.nc) ------------------------------------------------
//
// GtkFileDialog (GTK 4.10): looked up when first used, so an older GTK
// still runs windows; without it file_dialog answers false. The dialog is
// modal and transient for the parent window when there is one. Its
// result comes in GLib's dispatch: the paths chosen (an NSMutableArray of
// strings, empty when cancelled) go to done(paths), which must only
// record them (the program's code does not run there).

constexpr u32 NFD = 22;
str<'static> fd_name(u32 i) {
    switch (i) {
        case 0: return "gtk_file_dialog_new";
        case 1: return "gtk_file_dialog_set_title";
        case 2: return "gtk_file_dialog_set_accept_label";
        case 3: return "gtk_file_dialog_set_modal";
        case 4: return "gtk_file_dialog_set_initial_folder";
        case 5: return "gtk_file_dialog_set_initial_name";
        case 6: return "gtk_file_dialog_set_default_filter";
        case 7: return "gtk_file_dialog_open";
        case 8: return "gtk_file_dialog_open_finish";
        case 9: return "gtk_file_dialog_open_multiple";
        case 10: return "gtk_file_dialog_open_multiple_finish";
        case 11: return "gtk_file_dialog_select_folder";
        case 12: return "gtk_file_dialog_select_folder_finish";
        case 13: return "gtk_file_dialog_select_multiple_folders";
        case 14: return "gtk_file_dialog_select_multiple_folders_finish";
        case 15: return "gtk_file_dialog_save";
        case 16: return "gtk_file_dialog_save_finish";
        case 17: return "gtk_file_filter_new";
        case 18: return "gtk_file_filter_add_suffix";
        case 19: return "g_file_new_for_path";
        case 20: return "g_file_get_path";
        case 21: return "g_free";
        default: return "";
    }
}
static u64[22] FD = {};   // NFD
static u32 FD_STATE = 0;  // 0 not tried, 1 found, 2 missing
static u64 FD_DONE = 0;   // void done(u64 paths)
bool fd_load() {
    unsafe {
        if (FD_STATE != 0) return FD_STATE == 1;
        FD_STATE = 2;
        if (HANDLE == 0) return false;
        for (u32 i = 0; i < NFD; i++) {
            u8[96] b = {};
            c_void* p = dlsym(ptr_from_addr::<c_void>(usize(HANDLE)), cname(fd_name(i), &mut b));
            if (p == null) {
                log.warn("NSSavePanel: GTK {}.{} has no {} (GTK 4.10 or later is needed for file dialogs)", VERSION / 10000, (VERSION / 100) % 100, fd_name(i));
                return false;
            }
            FD[usize(i)] = u64(addr(p));
        }
        FD_STATE = 1;
        return true;
    }
}
u64 fd(u32 i, u64 a, u64 b, u64 c, u64 d, u64 e) {
    u64 f = 0;
    unsafe { f = FD[usize(i)]; }
    return cairo.call(f, a, b, c, d, e, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
}
// A NUL-terminated UTF-8 copy of the string s in b (0 when s is 0).
u64 utf8z(u64 s, buf.Buf& b) {
    if (s == 0) return 0;
    string.utf8(s, b);
    buf.byte(b, 0);
    return (*b).p;
}
u64 path_of(u64 file) {
    u64 p = fd(20, file, 0, 0, 0, 0);
    if (p == 0) return 0;
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    u64 s = string.from_bytes(p, n, string.ENC_UTF8);
    u64 x = fd(21, p, 0, 0, 0, 0);
    return s;
}
// kind: 0 a file, 1 files, 2 a folder, 3 folders, 4 save.
public extern "C" void quasar_gtk_file_done(u64 source, u64 result, u64 kind) {
    u64 paths = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 err = 0;
    u32[5] finish = {8, 10, 12, 14, 16};
    u64 r = fd(finish[usize(kind)], source, result, u64(addr(&err)), 0, 0);
    if (err != 0) u64 x = c0(74, err);
    if (r != 0) {
        if (kind == 1 || kind == 3) {
            u64 n = c0(24, r) & 0xffffffff;
            for (u64 i = 0; i < n; i++) {
                u64 f = c1(25, r, i);
                u64 s = path_of(f);
                if (s != 0) {
                    u64 x = msg.send1(paths, msg.get(msg.ADD_OBJECT), s);
                    fbase.release(s);
                }
                u64 y = c0(28, f);
            }
        } else {
            u64 s = path_of(r);
            if (s != 0) {
                u64 x = msg.send1(paths, msg.get(msg.ADD_OBJECT), s);
                fbase.release(s);
            }
        }
        u64 z = c0(28, r);
    }
    u64 z2 = c0(28, source);
    u64 done = 0;
    unsafe { done = FD_DONE; }
    if (done != 0) u64 x = base.call1(done, paths);
    fbase.release(paths);
}
public bool file_dialog(u64 kind, u64 title, u64 accept, u64 folder, u64 name, u64 suffixes, u64 parent, u64 done) {
    if (!connected() || !fd_load()) return false;
    unsafe { FD_DONE = done; }
    u64 d = fd(0, 0, 0, 0, 0, 0);
    buf.Buf b = buf.make();
    if (title != 0) u64 x = fd(1, d, utf8z(title, &mut b), 0, 0, 0);
    buf.release(&mut b);
    b = buf.make();
    if (accept != 0) u64 x = fd(2, d, utf8z(accept, &mut b), 0, 0, 0);
    buf.release(&mut b);
    u64 y = fd(3, d, 1, 0, 0, 0);
    if (folder != 0) {
        b = buf.make();
        u64 f = fd(19, utf8z(folder, &mut b), 0, 0, 0, 0);
        buf.release(&mut b);
        y = fd(4, d, f, 0, 0, 0);
        y = c0(28, f);
    }
    if (name != 0 && kind == 4) {
        b = buf.make();
        y = fd(5, d, utf8z(name, &mut b), 0, 0, 0);
        buf.release(&mut b);
    }
    u64 n = suffixes != 0 ? msg.send0(suffixes, msg.get(msg.COUNT)) : 0;
    if (n > 0) {
        u64 filter = fd(17, 0, 0, 0, 0, 0);
        for (u64 i = 0; i < n; i++) {
            b = buf.make();
            y = fd(18, filter, utf8z(msg.send1(suffixes, msg.get(msg.OBJECT_AT_INDEX), i), &mut b), 0, 0, 0);
            buf.release(&mut b);
        }
        y = fd(6, d, filter, 0, 0, 0);
        y = c0(28, filter);
    }
    u64 pg = parent != 0 && base.load64(parent + view.W_HOST) != 0 ? gtk_window(parent) : 0;
    u32[5] start = {7, 9, 11, 13, 15};
    y = fd(start[usize(kind)], d, pg, 0, base.fn_addr(quasar_gtk_file_done), kind);
    return true;
}

// ---- input (A5b) ---------------------------------------------------------------------------
//
// GTK's event controllers on the drawing area (pointer, scroll) and the
// window (keys) become NSEvents in NSApp's queue, in window coordinates
// (GTK's y runs down from the content's top). Mouse buttons: GTK's 1 is
// the left (NSEventTypeLeftMouse...), 3 the right, others are "other"
// with buttonNumber 2 for GTK's 2 (the middle) and GTK's number less one
// above it. clickCount is GTK's press count. Moves with a button down are
// drags. Leaving the window moves the mouse outside it, so tracking
// areas see it leave.
//
// Scrolling: GTK's wheel steps become deltaY/deltaX in lines (up and
// left positive, as AppKit's), hasPreciseScrollingDeltas NO; a touchpad's
// surface deltas are points, hasPreciseScrollingDeltas YES.
//
// Keys (AD-9, pending owner decision AO-1; Quasar follows the
// recommendation): by default Ctrl reports Command and Alt reports
// Option, and Control cannot be typed; QUASAR_COMMAND_KEY=super makes
// Super report Command and Ctrl report Control. keyCode is the macOS
// virtual key code of the key's position (evdev's code mapped to
// Carbon's kVK_ values; 0xFFFF for keys without one). characters come
// from the input method when it takes the key (dead keys and compose:
// GTK's IM context, AO-5), otherwise from the key's symbol: the
// function keys and arrows as NSUpArrowFunctionKey and the others
// (with NSEventModifierFlagFunction, and NumericPad for arrows), Return
// 0x0D, Backspace 0x7F, forward Delete NSDeleteFunctionKey, Tab 0x09,
// Escape 0x1B. charactersIgnoringModifiers keeps Shift. A key that is
// pressed again before it is released is a repeat. Modifier keys post
// NSEventTypeFlagsChanged.

constexpr u64 GDK_SHIFT = 1;
constexpr u64 GDK_LOCK = 2;
constexpr u64 GDK_CONTROL = 4;
constexpr u64 GDK_ALT = 8;
constexpr u64 GDK_SUPER = 67108864;
constexpr u64 CAPS = 65536;

static u64 BUTTONS = 0;          // NSEvent.pressedMouseButtons
static f64 LAST_X = 0.0;         // the last pointer position (GTK's coordinates)
static f64 LAST_Y = 0.0;
static u64 LAST_WINDOW = 0;      // the window the pointer is in (not retained)
static u64[4] KEYS_DOWN = {};    // a bit per evdev key code
static u8[256] COMMIT = {};      // the input method's last commit (UTF-8)
static usize NCOMMIT = 0;
static i32 COMMAND_MODE = -1;    // 0: Ctrl is Command (default), 1: Super is Command

public bool super_is_command() {
    unsafe {
        if (COMMAND_MODE < 0) {
            COMMAND_MODE = 0;
            if (host.env("QUASAR_COMMAND_KEY") is some(v)) {
                if (v == "super") COMMAND_MODE = 1;
                else if (v != "ctrl") log.warn("QUASAR_COMMAND_KEY={} is not ctrl or super; using ctrl", v);
            }
        }
        return COMMAND_MODE == 1;
    }
}
// AppKit's modifier flags for GDK's state.
public u64 flags_of(u64 st) {
    u64 f = 0;
    if ((st & GDK_SHIFT) != 0) f = f | event.SHIFT;
    if ((st & GDK_LOCK) != 0) f = f | CAPS;
    if ((st & GDK_ALT) != 0) f = f | event.OPTION;
    if (super_is_command()) {
        if ((st & GDK_CONTROL) != 0) f = f | event.CONTROL;
        if ((st & GDK_SUPER) != 0) f = f | event.COMMAND;
    } else {
        if ((st & GDK_CONTROL) != 0) f = f | event.COMMAND;
    }
    return f;
}

geometry.Point to_window(u64 w, f64 x, f64 y) { return geometry.Point{x, view.area_size(w).height - y}; }

void post(u64 e) {
    unsafe { u64 r = base.call2(POST, e, 0); }
}
u64 pool_push() { return arc.quasar_objc_autoreleasePoolPush(); }
void pool_pop(u64 t) { arc.quasar_objc_autoreleasePoolPop(t); }

void mouse(u64 w, u64 t, f64 x, f64 y, u64 st, i64 clicks, u64 button) {
    geometry.Point p = to_window(w, x, y);
    u64 e = event.make(t, p, flags_of(st), event.now(), w);
    base.store64(e + event.E_CLICKS, bitcast::<u64>(clicks));
    base.store64(e + event.E_BUTTON, button);
    window.setf(w, view.W_MOUSE, p.x);
    window.setf(w, view.W_MOUSE + 8, p.y);
    geometry.Rect f = window.frame(w);
    u64 b = 0;
    unsafe { b = BUTTONS; }
    event.set_mouse(geometry.Point{p.x + f.origin.x, p.y + f.origin.y}, b);
    post(e);
}

public extern "C" void quasar_gtk_motion(u64 ctrl, f64 x, f64 y, u64 w) {
    u64 t = pool_push();
    u64 b = 0;
    unsafe {
        LAST_X = x;
        LAST_Y = y;
        LAST_WINDOW = w;
        b = BUTTONS;
    }
    u64 kind = event.MOVED;
    if ((b & 1) != 0) kind = event.LEFT_DRAGGED;
    else if ((b & 2) != 0) kind = event.RIGHT_DRAGGED;
    else if (b != 0) kind = event.OTHER_DRAGGED;
    mouse(w, kind, x, y, c0(46, ctrl) & 0xffffffff, 0, 0);
    pool_pop(t);
}
public extern "C" void quasar_gtk_leave(u64 ctrl, u64 w) {
    u64 t = pool_push();
    unsafe { LAST_WINDOW = 0; }
    geometry.Size cs = view.area_size(w);
    mouse(w, event.MOVED, 0.0 - 1.0e6, 0.0 - 1.0e6, c0(46, ctrl) & 0xffffffff, 0, 0);
    pool_pop(t);
}
// GTK's button: NSEvent's buttonNumber and the pressedMouseButtons bit.
u64 button_number(u64 gb) {
    if (gb == 1) return 0;
    if (gb == 3) return 1;
    if (gb == 2) return 2;
    return gb == 0 ? 0 : gb - 1;
}
void click(u64 g, i32 n, f64 x, f64 y, u64 w, bool down) {
    u64 t = pool_push();
    u64 gb = c0(41, g) & 0xffffffff;
    u64 bn = button_number(gb);
    unsafe {
        if (down) BUTTONS = BUTTONS | (u64(1) << bn);
        else BUTTONS = BUTTONS & ~(u64(1) << bn);
    }
    u64 kind = 0;
    if (bn == 0) kind = down ? event.LEFT_DOWN : event.LEFT_UP;
    else if (bn == 1) kind = down ? event.RIGHT_DOWN : event.RIGHT_UP;
    else kind = down ? event.OTHER_DOWN : event.OTHER_UP;
    if (down && base.load64(w + view.W_HOST) != 0) {
        u64 r = c0(55, area_of(w));
    }
    mouse(w, kind, x, y, c0(46, g) & 0xffffffff, i64(n), bn);
    pool_pop(t);
}
public extern "C" void quasar_gtk_pressed(u64 g, i32 n, f64 x, f64 y, u64 w) { click(g, n, x, y, w, true); }
public extern "C" void quasar_gtk_released(u64 g, i32 n, f64 x, f64 y, u64 w) { click(g, n, x, y, w, false); }

public extern "C" i32 quasar_gtk_scroll(u64 ctrl, f64 dx, f64 dy, u64 w) {
    u64 t = pool_push();
    f64 x = 0.0;
    f64 y = 0.0;
    unsafe {
        x = LAST_X;
        y = LAST_Y;
    }
    geometry.Point p = to_window(w, x, y);
    u64 e = event.make(event.SCROLL, p, flags_of(c0(46, ctrl) & 0xffffffff), event.now(), w);
    bool precise = (c0(43, ctrl) & 0xffffffff) == 1;   // GDK_SCROLL_UNIT_SURFACE
    window.setf(e, event.E_DELTA, 0.0 - dx);
    window.setf(e, event.E_DELTA + 8, 0.0 - dy);
    base.store64(e + event.E_PRECISE, precise ? 1 : 0);
    post(e);
    pool_pop(t);
    return 1;
}

// evdev key codes (XKB's less 8) to macOS virtual key codes.
public u64 mac_code(u64 k) {
    switch (k) {
        case 1: return 0x35;   // Escape
        case 2: return 0x12;   // 1
        case 3: return 0x13;
        case 4: return 0x14;
        case 5: return 0x15;
        case 6: return 0x17;   // 5
        case 7: return 0x16;   // 6
        case 8: return 0x1A;   // 7
        case 9: return 0x1C;   // 8
        case 10: return 0x19;  // 9
        case 11: return 0x1D;  // 0
        case 12: return 0x1B;  // -
        case 13: return 0x18;  // =
        case 14: return 0x33;  // Backspace (Delete)
        case 15: return 0x30;  // Tab
        case 16: return 0x0C;  // Q
        case 17: return 0x0D;  // W
        case 18: return 0x0E;  // E
        case 19: return 0x0F;  // R
        case 20: return 0x11;  // T
        case 21: return 0x10;  // Y
        case 22: return 0x20;  // U
        case 23: return 0x22;  // I
        case 24: return 0x1F;  // O
        case 25: return 0x23;  // P
        case 26: return 0x21;  // [
        case 27: return 0x1E;  // ]
        case 28: return 0x24;  // Return
        case 29: return 0x3B;  // left Ctrl (Control)
        case 30: return 0x00;  // A
        case 31: return 0x01;  // S
        case 32: return 0x02;  // D
        case 33: return 0x03;  // F
        case 34: return 0x05;  // G
        case 35: return 0x04;  // H
        case 36: return 0x26;  // J
        case 37: return 0x28;  // K
        case 38: return 0x25;  // L
        case 39: return 0x29;  // ;
        case 40: return 0x27;  // '
        case 41: return 0x32;  // `
        case 42: return 0x38;  // left Shift
        case 43: return 0x2A;  // backslash
        case 44: return 0x06;  // Z
        case 45: return 0x07;  // X
        case 46: return 0x08;  // C
        case 47: return 0x09;  // V
        case 48: return 0x0B;  // B
        case 49: return 0x2D;  // N
        case 50: return 0x2E;  // M
        case 51: return 0x2B;  // ,
        case 52: return 0x2F;  // .
        case 53: return 0x2C;  // /
        case 54: return 0x3C;  // right Shift
        case 55: return 0x43;  // keypad *
        case 56: return 0x3A;  // left Alt (Option)
        case 57: return 0x31;  // Space
        case 58: return 0x39;  // Caps Lock
        case 59: return 0x7A;  // F1
        case 60: return 0x78;  // F2
        case 61: return 0x63;  // F3
        case 62: return 0x76;  // F4
        case 63: return 0x60;  // F5
        case 64: return 0x61;  // F6
        case 65: return 0x62;  // F7
        case 66: return 0x64;  // F8
        case 67: return 0x65;  // F9
        case 68: return 0x6D;  // F10
        case 71: return 0x59;  // keypad 7
        case 72: return 0x5B;  // keypad 8
        case 73: return 0x5C;  // keypad 9
        case 74: return 0x4E;  // keypad -
        case 75: return 0x56;  // keypad 4
        case 76: return 0x57;  // keypad 5
        case 77: return 0x58;  // keypad 6
        case 78: return 0x45;  // keypad +
        case 79: return 0x53;  // keypad 1
        case 80: return 0x54;  // keypad 2
        case 81: return 0x55;  // keypad 3
        case 82: return 0x52;  // keypad 0
        case 83: return 0x41;  // keypad .
        case 86: return 0x0A;  // the ISO key left of Z (kVK_ISO_Section)
        case 87: return 0x67;  // F11
        case 88: return 0x6F;  // F12
        case 96: return 0x4C;  // keypad Enter
        case 97: return 0x3E;  // right Ctrl
        case 98: return 0x4B;  // keypad /
        case 100: return 0x3D; // right Alt
        case 102: return 0x73; // Home
        case 103: return 0x7E; // Up
        case 104: return 0x74; // Page Up
        case 105: return 0x7B; // Left
        case 106: return 0x7C; // Right
        case 107: return 0x77; // End
        case 108: return 0x7D; // Down
        case 109: return 0x79; // Page Down
        case 110: return 0x72; // Insert (Help)
        case 111: return 0x75; // Delete (forward delete)
        case 117: return 0x51; // keypad =
        case 125: return 0x37; // left Super (Command)
        case 126: return 0x36; // right Super
        default: return 0xffff;
    }
}
// The character AppKit gives a key's symbol (keyval), or 0 for none; the
// rest come from GDK (none when GTK is not loaded).
public u32 key_char(u64 keyval) {
    if (keyval >= 0xffbe && keyval <= 0xffc9) return u32(0xF704 + (keyval - 0xffbe));   // F1..F12
    switch (keyval) {
        case 0xff52: return 0xF700;   // Up
        case 0xff54: return 0xF701;   // Down
        case 0xff51: return 0xF702;   // Left
        case 0xff53: return 0xF703;   // Right
        case 0xff63: return 0xF727;   // Insert
        case 0xffff: return 0xF728;   // Delete (forward)
        case 0xff50: return 0xF729;   // Home
        case 0xff57: return 0xF72B;   // End
        case 0xff55: return 0xF72C;   // Page Up
        case 0xff56: return 0xF72D;   // Page Down
        case 0xff08: return 0x7F;     // BackSpace
        case 0xff0d: return 0x0D;     // Return
        case 0xff8d: return 0x03;     // keypad Enter
        case 0xff09: return 0x09;     // Tab
        case 0xfe20: return 0x19;     // ISO_Left_Tab (Shift+Tab)
        case 0xff1b: return 0x1B;     // Escape
        default: break;
    }
    unsafe { if (!LOADED) return 0; }
    return u32(c0(53, keyval) & 0xffffffff);
}
// The modifier a key changes (as GDK's state bit), or 0.
u64 modifier_bit(u64 keyval) {
    if (keyval == 0xffe1 || keyval == 0xffe2) return GDK_SHIFT;
    if (keyval == 0xffe3 || keyval == 0xffe4) return GDK_CONTROL;
    if (keyval == 0xffe9 || keyval == 0xffea || keyval == 0xfe03) return GDK_ALT;
    if (keyval == 0xffeb || keyval == 0xffec) return GDK_SUPER;
    if (keyval == 0xffe5) return GDK_LOCK;
    return 0;
}
u64 utf8_string(u64 p, usize n) { return string.from_bytes(p, n, string.ENC_UTF8); }
u64 scalar_string(u32 c) {
    u8[4] b = {};
    usize n = 0;
    if (c == 0) {
        n = 0;
    } else if (c < 128) {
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
    unsafe { return utf8_string(u64(addr(&b[0])), n); }
}
void post_key(u64 w, u64 t, u64 chars, u64 plain, u64 code, u64 flags, bool repeat) {
    u64 e = event.make(t, geometry.Point{window.getf(w, view.W_MOUSE), window.getf(w, view.W_MOUSE + 8)}, flags, event.now(), w);
    if (t != event.FLAGS_CHANGED) {
        base.store64(e + event.E_CHARS, chars);
        base.store64(e + event.E_PLAIN, plain);
    } else {
        fbase.release(chars);
        fbase.release(plain);
    }
    base.store64(e + event.E_KEYCODE, code);
    base.store64(e + event.E_REPEAT, repeat ? 1 : 0);
    event.set_current_flags(flags);
    post(e);
}
bool key_is_down(u64 k) { unsafe { return k < 256 && ((KEYS_DOWN[usize(k / 64)] >> (k % 64)) & 1) != 0; } }
void set_key_down(u64 k, bool d) {
    if (k >= 256) return;
    unsafe {
        if (d) KEYS_DOWN[usize(k / 64)] = KEYS_DOWN[usize(k / 64)] | (u64(1) << (k % 64));
        else KEYS_DOWN[usize(k / 64)] = KEYS_DOWN[usize(k / 64)] & ~(u64(1) << (k % 64));
    }
}
void key(u64 ctrl, u64 keyval, u64 keycode, u64 st, u64 w, bool down) {
    u64 evdev = keycode >= 8 ? keycode - 8 : 0;
    u64 code = mac_code(evdev);
    if (modifier_bit(keyval) != 0) {
        // Reported by "modifiers" (quasar_gtk_modifiers).
        set_key_down(evdev, down);
        return;
    }
    bool repeat = down && key_is_down(evdev);
    set_key_down(evdev, down);
    u64 flags = flags_of(st);
    u32 ch = key_char(keyval);
    if (ch >= 0xF700 && ch <= 0xF8FF) flags = flags | event.FUNCTION;
    if (ch >= 0xF700 && ch <= 0xF703) flags = flags | event.NUMERIC_PAD;
    if (evdev >= 71 && evdev <= 83 || evdev == 55 || evdev == 96 || evdev == 98 || evdev == 117) flags = flags | event.NUMERIC_PAD;
    u64 plain = scalar_string(ch);
    u64 chars = 0;
    // The input method's text, when it took this key.
    usize n = 0;
    unsafe { n = NCOMMIT; }
    if (down && n > 0) {
        unsafe {
            chars = utf8_string(u64(addr(&COMMIT[0])), n);
            NCOMMIT = 0;
        }
    } else if ((flags & event.CONTROL) != 0 && ch >= 97 && ch <= 122) {
        chars = scalar_string(ch - 96);
    } else if ((flags & event.CONTROL) != 0 && ch >= 65 && ch <= 90) {
        chars = scalar_string(ch - 64);
    } else {
        chars = fbase.retain(plain);
    }
    post_key(w, down ? event.KEY_DOWN : event.KEY_UP, chars, plain, code, flags, repeat);
}
public extern "C" i32 quasar_gtk_key_pressed(u64 ctrl, u32 keyval, u32 keycode, u32 st, u64 w) {
    u64 t = pool_push();
    unsafe { NCOMMIT = 0; }
    u64 im = 0;
    u64 rec = base.load64(w + view.W_HOST);
    if (rec != 0) im = base.load64(rec + 16);
    // Keys with Command (or Control) go to the program, not the input method.
    u64 f = flags_of(u64(st));
    bool filtered = false;
    if (im != 0 && (f & (event.COMMAND | event.CONTROL)) == 0 && modifier_bit(u64(keyval)) == 0) {
        filtered = (c1(50, im, c0(47, ctrl)) & 0xffffffff) != 0;
    }
    usize n = 0;
    unsafe { n = NCOMMIT; }
    if (filtered && n == 0) {
        // A dead key or a compose sequence under way: a key down with
        // no characters, as AppKit reports a dead key.
        u64 evdev = u64(keycode) >= 8 ? u64(keycode) - 8 : 0;
        bool repeat = key_is_down(evdev);
        set_key_down(evdev, true);
        post_key(w, event.KEY_DOWN, scalar_string(0), scalar_string(key_char(u64(keyval))), mac_code(evdev), f, repeat);
    } else {
        key(ctrl, u64(keyval), u64(keycode), u64(st), w, true);
    }
    pool_pop(t);
    return 1;
}
public extern "C" void quasar_gtk_key_released(u64 ctrl, u32 keyval, u32 keycode, u32 st, u64 w) {
    u64 t = pool_push();
    unsafe { NCOMMIT = 0; }
    key(ctrl, u64(keyval), u64(keycode), u64(st), w, false);
    pool_pop(t);
}
// GTK reports modifier keys through "modifiers" (the new state): a
// change in AppKit's flags is NSEventTypeFlagsChanged, with the key code
// of the modifier that changed (the left one).
static u64 LAST_FLAGS = 0;
public extern "C" i32 quasar_gtk_modifiers(u64 ctrl, u32 st, u64 w) {
    u64 f = flags_of(u64(st));
    u64 old = 0;
    unsafe {
        old = LAST_FLAGS;
        LAST_FLAGS = f;
    }
    if (f == old) return 0;
    u64 t = pool_push();
    u64 d = f ^ old;
    u64 code = 0xffff;
    if ((d & event.SHIFT) != 0) code = 0x38;
    else if ((d & event.CONTROL) != 0) code = 0x3B;
    else if ((d & event.OPTION) != 0) code = 0x3A;
    else if ((d & event.COMMAND) != 0) code = super_is_command() ? 0x37 : 0x3B;
    else if ((d & CAPS) != 0) code = 0x39;
    post_key(w, event.FLAGS_CHANGED, 0, 0, code, f, false);
    pool_pop(t);
    return 0;
}
public extern "C" void quasar_gtk_commit(u64 im, u64 text, u64 w) {
    unsafe {
        usize n = NCOMMIT;
        u64 i = 0;
        while (n < 255) {
            u8 c = u8(base.load32(text + i) & 0xff);
            if (c == 0) break;
            COMMIT[n] = c;
            n++;
            i++;
        }
        NCOMMIT = n;
    }
}

void add_input(u64 w, u64 gw, u64 area, u64 rec) {
    u64 r = c1(54, area, 1);
    u64 motion = c0(38, 0);
    connect_signal(motion, "motion", base.fn_addr(quasar_gtk_motion), w);
    connect_signal(motion, "leave", base.fn_addr(quasar_gtk_leave), w);
    r = c1(45, area, motion);
    u64 clicks = c0(39, 0);
    r = c1(40, clicks, 0);   // every button
    connect_signal(clicks, "pressed", base.fn_addr(quasar_gtk_pressed), w);
    connect_signal(clicks, "released", base.fn_addr(quasar_gtk_released), w);
    r = c1(45, area, clicks);
    u64 scroll = c0(42, 3);  // GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES
    connect_signal(scroll, "scroll", base.fn_addr(quasar_gtk_scroll), w);
    r = c1(45, area, scroll);
    u64 keys = c0(44, 0);
    connect_signal(keys, "key-pressed", base.fn_addr(quasar_gtk_key_pressed), w);
    connect_signal(keys, "key-released", base.fn_addr(quasar_gtk_key_released), w);
    connect_signal(keys, "modifiers", base.fn_addr(quasar_gtk_modifiers), w);
    r = c1(45, gw, keys);
    u64 im = c0(48, 0);
    r = c1(49, im, area);
    connect_signal(im, "commit", base.fn_addr(quasar_gtk_commit), w);
    base.store64(rec + 16, im);
}

// The cursor (application-wide, as on macOS): GTK's cursor names for
// AppKit's system cursors; an image cursor shows the arrow (Quasar's
// choice for now); a hidden cursor is GTK's "none".
str<'static> css_cursor(u64 kind) {
    switch (kind) {
        case 1: return "text";
        case 2: return "pointer";
        case 3: return "crosshair";
        case 4: return "grabbing";
        case 5: return "grab";
        case 6: return "w-resize";
        case 7: return "e-resize";
        case 8: return "ew-resize";
        case 9: return "n-resize";
        case 10: return "s-resize";
        case 11: return "ns-resize";
        case 12: return "not-allowed";
        default: return "default";
    }
}
void apply_cursor(u64 w) {
    if (w == 0 || base.load64(w + view.W_HOST) == 0) return;
    str n = window.cursor_hidden() ? "none" : css_cursor(window.cursor_kind(window.current_cursor()));
    u8[96] b = {};
    unsafe {
        const c_char* p = cname(n, &mut b);
        u64 r = c1(56, area_of(w), u64(addr(&b[0])));
    }
}

// ---- the appearance (DESKTOP.md DD-6) -------------------------------------------------------
//
// With QUASAR_APPEARANCE unset, the session's choice: the link
// $XDG_STATE_HOME/quasaros/xdg (or ~/.local/state/quasaros/xdg) names
// .../xdg/dark or .../xdg/light. Without the link (not a QuasarOS
// session) the appearance stays light. It is read when NSApplication
// connects; a change while the program runs is not followed.

extern "C" { i64 readlink(const c_char* path, u8* out, usize n); }
void read_appearance() {
    if (host.env("QUASAR_APPEARANCE") is some(v)) return;
    buf.Buf b = buf.make();
    if (host.env("XDG_STATE_HOME") is some(st)) {
        if (st.len > 0 && st[0] == 47) buf.text(&mut b, st);
    }
    if (b.len == 0) {
        if (host.env("HOME") is some(h)) {
            buf.text(&mut b, h);
            buf.text(&mut b, "/.local/state");
        }
    }
    if (b.len == 0) return;
    buf.text(&mut b, "/quasaros/xdg");
    buf.byte(&mut b, 0);
    u8[512] out = {};
    i64 n = 0;
    unsafe { n = readlink(ptr_from_addr::<c_char>(usize(b.p)), &mut out[0], 511); }
    buf.release(&mut b);
    if (n <= 0) return;
    usize s = 0;
    for (usize i = 0; i < usize(n); i++) if (out[i] == 47 && i + 1 < usize(n)) s = i + 1;
    usize len = usize(n) - s;
    while (len > 0 && out[s + len - 1] == 47) len--;
    bool dark = len == 4 && out[s] == 100 && out[s + 1] == 97 && out[s + 2] == 114 && out[s + 3] == 107;
    bool light = len == 5 && out[s] == 108 && out[s + 1] == 105 && out[s + 2] == 103 && out[s + 3] == 104 && out[s + 4] == 116;
    if (dark || light) nscolor.set_current_appearance(nscolor.appearance(dark));
}

// ---- the clipboard (cocoa/pasteboard.nc's general pasteboard) ------------------------------

static u64 CLIPBOARD = 0;
static u64 FOREIGN = 0;      // the other programs' changes
static u64[16] PROVIDERS = {};
static u64 NPROVIDERS = 0;
u64 clipboard() { unsafe { return CLIPBOARD; } }

public extern "C" void quasar_gtk_clip_changed(u64 cb, u64 data) {
    if ((c0(67, cb) & 0xffffffff) == 0) {
        unsafe { FOREIGN++; }
    }
}
public u64 clip_foreign_changes() { unsafe { return FOREIGN; } }
public bool clip_local() {
    u64 cb = clipboard();
    return cb == 0 || (c0(67, cb) & 0xffffffff) != 0;
}
// Offering the pasteboard's data: clip_begin, clip_add for each MIME
// type, clip_end.
public void clip_begin() { unsafe { NPROVIDERS = 0; } }
public void clip_add(str mime, u64 p, u64 n) {
    unsafe { if (NPROVIDERS == 16) return; }
    u64 bytes = c1(62, p, n);
    u8[96] b = {};
    u64 prov = 0;
    unsafe {
        const c_char* m = cname(mime, &mut b);
        prov = c1(60, u64(addr(&b[0])), bytes);
    }
    u64 r = c0(64, bytes);
    unsafe {
        PROVIDERS[usize(NPROVIDERS)] = prov;
        NPROVIDERS++;
    }
}
public void clip_end() {
    u64 cb = clipboard();
    if (cb == 0) return;
    u64 n = 0;
    unsafe { n = NPROVIDERS; }
    u64 r = 0;
    if (n == 0) {
        r = c1(59, cb, 0);
        return;
    }
    unsafe {
        u64 u = c1(61, u64(addr(&PROVIDERS[0])), n);   // takes the providers
        r = c1(59, cb, u);
        r = c0(28, u);
        NPROVIDERS = 0;
    }
}
public bool clip_has(str mime) {
    u64 cb = clipboard();
    if (cb == 0) return false;
    u64 f = c0(65, cb);
    if (f == 0) return false;
    u8[96] b = {};
    unsafe {
        const c_char* m = cname(mime, &mut b);
        return (c1(66, f, u64(addr(&b[0]))) & 0xffffffff) != 0;
    }
}

static u64 RSTATE = 0;     // 0 reading, 1 done, 2 failed
static u64 RSTREAM = 0;
static buf.Buf RBUF = buf.Buf{.p = 0, .len = 0, .cap = 0};

void read_chunk() {
    unsafe { u64 r = c5(71, RSTREAM, 65536, 0, 0, base.fn_addr(quasar_gtk_clip_chunk), 0); }
}
public extern "C" void quasar_gtk_clip_opened(u64 cb, u64 res, u64 data) {
    u64 err = 0;
    u64 st = 0;
    unsafe { st = c3(69, cb, res, 0, u64(addr(&mut err))); }
    if (err != 0) {
        u64 r = c0(74, err);
    }
    unsafe {
        if (st == 0) {
            RSTATE = 2;
            return;
        }
        RSTREAM = st;
    }
    read_chunk();
}
public extern "C" void quasar_gtk_clip_chunk(u64 stream, u64 res, u64 data) {
    u64 err = 0;
    u64 bytes = 0;
    unsafe { bytes = c2(72, stream, res, u64(addr(&mut err))); }
    if (err != 0) {
        u64 r = c0(74, err);
    }
    if (bytes == 0) {
        unsafe { RSTATE = 2; }
        return;
    }
    u64 n = 0;
    u64 p = 0;
    unsafe { p = c1(63, bytes, u64(addr(&mut n))); }
    if (n == 0) {
        u64 r = c0(64, bytes);
        unsafe { RSTATE = 1; }
        return;
    }
    unsafe { buf.bytes(&mut RBUF, p, usize(n)); }
    u64 r = c0(64, bytes);
    unsafe {
        if (RBUF.len > 64 * 1024 * 1024) {
            RSTATE = 2;
            return;
        }
    }
    read_chunk();
}
extern "C" { c_int usleep(u32 us); }
// The other program's data in mime, as CFData (autoreleased), or 0. The
// program waits (GLib runs) at most two seconds.
public u64 clip_read(str mime) {
    u64 cb = clipboard();
    if (cb == 0 || !clip_has(mime)) return 0;
    u8[96] b = {};
    u64[2] mimes = {0, 0};
    unsafe {
        RSTATE = 0;
        RSTREAM = 0;
        buf.release(&mut RBUF);
        RBUF = buf.make();
        const c_char* m = cname(mime, &mut b);
        mimes[0] = u64(addr(&b[0]));
        u64 r = c5(68, cb, u64(addr(&mimes[0])), 0, 0, base.fn_addr(quasar_gtk_clip_opened), 0);
    }
    u64 ctx = 0;
    unsafe { ctx = CONTEXT; }
    for (u32 i = 0; i < 2000; i++) {
        u64 st = 0;
        unsafe { st = RSTATE; }
        if (st != 0) break;
        u64 r = c1(73, ctx, 0);
        if (r == 0) {
            unsafe { c_int z = usleep(1000); }
        }
    }
    u64 d = 0;
    unsafe {
        if (RSTREAM != 0) {
            u64 r = c2(70, RSTREAM, 0, 0);
            r = c0(28, RSTREAM);
            RSTREAM = 0;
        }
        if (RSTATE == 1) d = fbase.ar(cfdata.quasar_CFDataCreate(0, RBUF.p, i64(RBUF.len)));
        else if (RSTATE == 0) log.warn("NSPasteboard: the program that owns the clipboard did not answer within two seconds");
        buf.release(&mut RBUF);
        RBUF = buf.make();
    }
    return d;
}
