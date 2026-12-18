// desktop.wayland.client: the compositor's window list through
// libwayland-client and wlr-foreign-toplevel-management (docs/DESKTOP.md
// D7, DD-11).
//
// open() connects (or uses a connection the caller has, such as GDK's),
// binds zwlr_foreign_toplevel_manager_v1 and wl_seat, and fills a
// Session's window list (desktop.wayland.toplevels) from the protocol's
// events, which libwayland calls the functions below for. Each listener
// is given the Session's address as its data, so the Session must stay
// where it is while the connection is used.
//
// Requests are sent with wl_proxy_marshal_array_flags (the arguments as an
// array of union wl_argument), so no variadic C call is needed. Every
// unsafe operation of this module is a libwayland call, reads the
// arguments libwayland passes, or writes the listener tables.
@mode(controlled) module desktop.wayland.client;
import core.ffi;
import core.fmt;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.wayland.proto;
import desktop.wayland.toplevels;

extern "C" {
    c_void* calloc(usize n, usize size);
    c_int poll(c_void* fds, c_ulong n, c_int timeout);
    c_char* strerror(c_int e);
    c_void* wl_display_connect(const c_char* name);
    void wl_display_disconnect(c_void* d);
    c_int wl_display_roundtrip(c_void* d);
    c_int wl_display_flush(c_void* d);
    c_int wl_display_get_fd(c_void* d);
    c_int wl_display_prepare_read(c_void* d);
    c_int wl_display_read_events(c_void* d);
    void wl_display_cancel_read(c_void* d);
    c_int wl_display_dispatch_pending(c_void* d);
    c_int wl_display_get_error(c_void* d);
    u32 wl_display_get_protocol_error(c_void* d, c_void** iface, u32* id);
    c_void* wl_proxy_marshal_array_flags(c_void* proxy, u32 opcode, c_void* iface, u32 version, u32 flags, c_void* args);
    c_int wl_proxy_add_listener(c_void* proxy, c_void* listener, c_void* data);
    u32 wl_proxy_get_version(c_void* proxy);
    void wl_proxy_destroy(c_void* proxy);
}

// open()'s results besides 0.
public constexpr i32 NO_DISPLAY = 1;    // no Wayland display to connect to
public constexpr i32 NO_PROTOCOL = 2;   // the compositor does not offer the protocol
public constexpr i32 FAILED = 3;        // the connection failed (error() says why)

constexpr u32 MARSHAL_DESTROY = 1;      // WL_MARSHAL_FLAG_DESTROY
constexpr u32 SEAT_VERSION = 1;         // only wl_seat's identity is used

public struct Session {
    public toplevels.List list;
    public Vec<toplevels.Global, Heap> globals;
    // What happened, in order, for a watcher: "new\t" + the window's line,
    // or "closed\t" + its ID and app ID. The caller clears it.
    public Vec<String<Heap>, Heap> events;
    public bool finished;      // the compositor stopped sending the list
    // Set when a window was listed, changed or closed; the caller clears it.
    public bool changed;
    c_void* display;
    c_void* registry;
    c_void* manager;
    c_void* seat;
    bool own;                  // open() connected, so shut() disconnects
}

public Session session() {
    return Session{.list = toplevels.empty(), .globals = Vec::<toplevels.Global, Heap>.with(Heap.new()),
                   .events = Vec::<String<Heap>, Heap>.with(Heap.new()), .finished = false, .changed = false, .display = null,
                   .registry = null, .manager = null, .seat = null, .own = false};
}

Session* sess(c_void* data) { unsafe { return ptr_cast::<Session*>(data); } }
usize at(c_void* p) { unsafe { return addr(p); } }
str<'static> text(const c_char* p) {
    if (p == null) return "";
    unsafe { return ffi.to_str(p); }
}

// ---- Listeners ---------------------------------------------------------------

extern "C" void on_global(c_void* data, c_void* reg, u32 name, const c_char* iname, u32 version) {
    unsafe {
        Session& s = &mut *sess(data);
        s->globals.push(toplevels.Global{.name = name, .interface_name = toplevels.owned(text(iname)), .version = version});
    }
}
extern "C" void on_global_remove(c_void* data, c_void* reg, u32 name) {
    unsafe {
        Session& s = &mut *sess(data);
        toplevels.remove_global(&mut s->globals, name);
    }
}

extern "C" void on_toplevel(c_void* data, c_void* mgr, c_void* h) {
    unsafe {
        Session& s = &mut *sess(data);
        toplevels.add(&mut s->list, at(h));
        wl_proxy_add_listener(h, HANDLE_LISTENER, data);
    }
}
extern "C" void on_finished(c_void* data, c_void* mgr) {
    unsafe {
        Session& s = &mut *sess(data);
        s->finished = true;
    }
}

extern "C" void on_title(c_void* data, c_void* h, const c_char* t) {
    unsafe {
        Session& s = &mut *sess(data);
        toplevels.set_title(&mut s->list, at(h), text(t));
    }
}
extern "C" void on_app_id(c_void* data, c_void* h, const c_char* t) {
    unsafe {
        Session& s = &mut *sess(data);
        toplevels.set_app_id(&mut s->list, at(h), text(t));
    }
}
extern "C" void on_output(c_void* data, c_void* h, c_void* output) {}
extern "C" void on_state(c_void* data, c_void* h, c_void* array) {
    unsafe {
        Session& s = &mut *sess(data);
        Vec<u32, Heap> v = Vec::<u32, Heap>.with(Heap.new());
        // struct wl_array { size_t size; size_t alloc; void* data; } of uint32_t
        usize size = *ptr_from_addr::<usize>(addr(array));
        usize d = *ptr_from_addr::<usize>(addr(array) + 16);
        for (usize i = 0; i + 4 <= size; i += 4) v.push(*ptr_from_addr::<u32>(d + i));
        toplevels.set_state(&mut s->list, at(h), toplevels.state_bits(&v));
    }
}
extern "C" void on_done(c_void* data, c_void* h) {
    unsafe {
        Session& s = &mut *sess(data);
        s->changed = true;
        if (toplevels.done(&mut s->list, at(h))) {
            usize i = toplevels.at(&s->list, at(h));
            String<Heap> e = toplevels.owned("new\t");
            e.push_str(toplevels.line(s->list.windows.at(i)).as_str());
            s->events.push(e);
        }
    }
}
extern "C" void on_closed(c_void* data, c_void* h) {
    unsafe {
        Session& s = &mut *sess(data);
        usize i = toplevels.at(&s->list, at(h));
        if (i < s->list.windows.len() && s->list.windows.at(i)->ready) {
            String<Heap> e = toplevels.owned("closed\t");
            e.push_str(toplevels.line(s->list.windows.at(i)).as_str());
            s->events.push(e);
        }
        toplevels.closed(&mut s->list, at(h));
        s->changed = true;
        // The handle is inert now; the protocol asks the client to destroy it.
        wl_proxy_marshal_array_flags(h, proto.DESTROY, null, wl_proxy_get_version(h), MARSHAL_DESTROY, ARGS);
    }
}
extern "C" void on_parent(c_void* data, c_void* h, c_void* parent) {}

// The listener tables (arrays of function pointers, in the protocol's
// event order) and an argument array, made once.
static c_void* REGISTRY_LISTENER = null;
static c_void* MANAGER_LISTENER = null;
static c_void* HANDLE_LISTENER = null;
static c_void* ARGS = null;   // union wl_argument[6]

void put(c_void* base, usize i, c_void* f) { unsafe { *ptr_from_addr::<usize>(addr(base) + 8 * i) = addr(f); } }
void put_n(c_void* base, usize i, usize v) { unsafe { *ptr_from_addr::<usize>(addr(base) + 8 * i) = v; } }

bool listeners() {
    unsafe {
        if (HANDLE_LISTENER != null) return true;
        c_void* r = calloc(2, 8);
        c_void* m = calloc(proto.MANAGER_EVENTS, 8);
        c_void* h = calloc(proto.HANDLE_EVENTS, 8);
        ARGS = calloc(6, 8);
        if (r == null || m == null || h == null || ARGS == null) return false;
        put(r, 0, ptr_cast::<c_void*>(on_global));
        put(r, 1, ptr_cast::<c_void*>(on_global_remove));
        put(m, 0, ptr_cast::<c_void*>(on_toplevel));
        put(m, 1, ptr_cast::<c_void*>(on_finished));
        put(h, 0, ptr_cast::<c_void*>(on_title));
        put(h, 1, ptr_cast::<c_void*>(on_app_id));
        put(h, 2, ptr_cast::<c_void*>(on_output));
        put(h, 3, ptr_cast::<c_void*>(on_output));
        put(h, 4, ptr_cast::<c_void*>(on_state));
        put(h, 5, ptr_cast::<c_void*>(on_done));
        put(h, 6, ptr_cast::<c_void*>(on_closed));
        put(h, 7, ptr_cast::<c_void*>(on_parent));
        REGISTRY_LISTENER = r;
        MANAGER_LISTENER = m;
        HANDLE_LISTENER = h;
    }
    return true;
}

// wl_registry.bind(name, interface, version, new_id): the new proxy.
c_void* bind(Session& s, u32 name, c_void* iface, const c_char* iname, u32 version) {
    unsafe {
        put_n(ARGS, 0, usize(name));
        put_n(ARGS, 1, addr(iname));
        put_n(ARGS, 2, usize(version));
        put_n(ARGS, 3, 0);
        return wl_proxy_marshal_array_flags(s->registry, 0, iface, version, 0, ARGS);
    }
}

// ---- Connection ------------------------------------------------------------------

// Connects to the compositor (display: a wl_display* the caller already
// has, or null to connect to $WAYLAND_DISPLAY), binds the window list and
// the seat, and reads the windows there are. 0, NO_DISPLAY, NO_PROTOCOL or
// FAILED.
public i32 open(Session& s, c_void* display) {
    if (!proto.build() || !listeners()) return FAILED;
    unsafe {
        s->display = display;
        if (display == null) {
            s->display = wl_display_connect(null);
            if (s->display == null) return NO_DISPLAY;
            s->own = true;
        }
        c_void* data = ptr_cast::<c_void*>(&mut *s);
        // wl_display.get_registry (opcode 1): new_id
        put_n(ARGS, 0, 0);
        s->registry = wl_proxy_marshal_array_flags(s->display, 1, proto.registry(), wl_proxy_get_version(s->display), 0, ARGS);
        if (s->registry == null) return FAILED;
        wl_proxy_add_listener(s->registry, REGISTRY_LISTENER, data);
        if (wl_display_roundtrip(s->display) < 0) return FAILED;
        usize g = toplevels.find_global(&s->globals, "zwlr_foreign_toplevel_manager_v1", 1);
        if (g >= s->globals.len()) return NO_PROTOCOL;
        u32 v = toplevels.bind_version(s->globals.at(g)->version, proto.VERSION);
        s->manager = bind(s, s->globals.at(g)->name, proto.manager(), c"zwlr_foreign_toplevel_manager_v1", v);
        if (s->manager == null) return FAILED;
        wl_proxy_add_listener(s->manager, MANAGER_LISTENER, data);
        usize k = toplevels.find_global(&s->globals, "wl_seat", 1);
        if (k < s->globals.len()) s->seat = bind(s, s->globals.at(k)->name, proto.seat(), c"wl_seat", SEAT_VERSION);
        // The first round trip brings the windows, the second their titles,
        // app IDs and states.
        if (wl_display_roundtrip(s->display) < 0 || wl_display_roundtrip(s->display) < 0) return FAILED;
    }
    return 0;
}

// Reads and handles the compositor's events for up to ms milliseconds
// (0: only those already there). 0, or -1 when the connection failed.
public i32 pump(Session& s, i32 ms) {
    unsafe {
        c_void* d = s->display;
        if (wl_display_dispatch_pending(d) < 0) return -1;
        while (wl_display_prepare_read(d) != 0) {
            if (wl_display_dispatch_pending(d) < 0) return -1;
        }
        wl_display_flush(d);
        // struct pollfd { int fd; short events; short revents; }
        u8[8] p = {};
        *ptr_from_addr::<c_int>(addr(&mut p[0])) = wl_display_get_fd(d);
        *ptr_from_addr::<i16>(addr(&mut p[0]) + 4) = 1;   // POLLIN
        c_int n = poll(ptr_cast::<c_void*>(&mut p[0]), 1, c_int(ms));
        if (n > 0) {
            if (wl_display_read_events(d) < 0) return -1;
        } else {
            wl_display_cancel_read(d);
        }
        if (wl_display_dispatch_pending(d) < 0) return -1;
    }
    return 0;
}

// Waits until the compositor has handled every request sent so far and
// its answers are read. 0, or -1.
public i32 sync(Session& s) {
    unsafe { return wl_display_roundtrip(s->display) < 0 ? -1 : 0; }
}

// Whether a request on the window with handle h can be sent: it is still
// listed (an inert handle is never used).
bool listed(const Session& s, usize h) { return toplevels.at(&s->list, h) < s->list.windows.len(); }

c_void* proxy(usize h) { unsafe { return ptr_from_addr::<c_void>(h); } }

// Asks the compositor to activate (focus) window h. False when there is
// no seat or the window is gone.
public bool activate(Session& s, usize h) {
    if (!listed(s, h)) return false;
    unsafe {
        if (s->seat == null) return false;
        c_void* p = proxy(h);
        put_n(ARGS, 0, addr(s->seat));
        wl_proxy_marshal_array_flags(p, proto.ACTIVATE, null, wl_proxy_get_version(p), 0, ARGS);
        wl_display_flush(s->display);
    }
    return true;
}

// Asks the compositor to minimise window h, or to show it again when
// minimise is false. False when the window is gone.
public bool minimize(Session& s, usize h, bool minimise) {
    if (!listed(s, h)) return false;
    unsafe {
        c_void* p = proxy(h);
        wl_proxy_marshal_array_flags(p, minimise ? proto.SET_MINIMIZED : proto.UNSET_MINIMIZED, null,
                                     wl_proxy_get_version(p), 0, ARGS);
        wl_display_flush(s->display);
    }
    return true;
}

// The file descriptor of the connection, for a main loop to watch.
public i32 fd(const Session& s) { unsafe { return i32(wl_display_get_fd(s->display)); } }

// Asks the compositor to close window h (the application may ask first).
// False when the window is gone.
public bool close(Session& s, usize h) {
    if (!listed(s, h)) return false;
    unsafe {
        c_void* p = proxy(h);
        wl_proxy_marshal_array_flags(p, proto.CLOSE, null, wl_proxy_get_version(p), 0, ARGS);
        wl_display_flush(s->display);
    }
    return true;
}

// Whether the connection has failed, and why, as a sentence.
public String<Heap> error(const Session& s) {
    String<Heap> m = toplevels.owned("");
    unsafe {
        if (s->display == null) return m;
        c_int e = wl_display_get_error(s->display);
        if (e == 0) return m;
        c_void* iface = null;
        u32 id = 0;
        u32 code = wl_display_get_protocol_error(s->display, &mut iface, &mut id);
        if (iface != null) {
            fmt.write_to(&mut m, "the compositor reported protocol error {} on {} {}", code,
                         text(*ptr_from_addr::<const c_char*>(addr(iface))), id);
        } else {
            m.push_str(ffi.to_str(strerror(e)));
        }
    }
    return m;
}

// Disconnects, if open() connected.
public void shut(Session& s) {
    unsafe {
        if (s->own && s->display != null) wl_display_disconnect(s->display);
        s->display = null;
    }
}
