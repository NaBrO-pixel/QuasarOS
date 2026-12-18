// desktop.dock.ui: the QuasarOS Dock window (docs/DESKTOP.md D7, DD-11),
// in GTK 4 through desktop.gtk.gtk.
//
// A bar at the bottom of the screen (wlr-layer-shell, desktop.gtk.layer,
// when the compositor offers it) with a button for each item of
// desktop.dock.model.build: the pinned applications, a separator, then
// the other applications with windows. A dot under a button marks an
// application with windows; the active application's button is lit.
//
// A click does desktop.dock.model.click (start, activate, minimise); a
// middle click starts the application again; a right click opens a menu:
// Open or New Window, Keep in Dock or Remove from Dock, Close Window(s).
//
// The windows come from the compositor on a connection of the dock's own
// (desktop.wayland.client), read whenever its file descriptor is
// readable. Without one (no wlr-foreign-toplevel-management) the dock
// shows the pinned applications only. The dock follows changes to the
// pinned list's file and to the installed applications.
@mode(controlled) module desktop.dock.ui;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.gtk.gtk;
import desktop.gtk.layer;
import desktop.gtk.appearance;
import desktop.dock.model;
import desktop.dock.system;
import desktop.launcher.model as launcher;
import desktop.wayland.client;
import desktop.wayland.toplevels;

public str<'static> app_id() { return "org.quasaros.Dock"; }

constexpr c_int ICON_SIZE = 40;
constexpr c_int MARGIN = 6;   // between the dock and the screen's bottom edge

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// What the dock shows. It lives in run()'s frame, for as long as GTK runs;
// the handlers reach it through STATE. The Session must not move once
// open: the Wayland listeners hold its address.
struct State {
    Vec<launcher.App, Heap> apps;
    Vec<String<Heap>, Heap> pins;
    Vec<model.Item, Heap> items;
    client.Session session;
    bool connected;
}

// ---- State (GTK's main thread only) -------------------------------------------

static c_void* STATE = null;
static c_void* WINDOW = null;
static c_void* BAR = null;
static c_void* POPOVER = null;      // the open menu's popover, or null
static c_void* PINS_MONITOR = null;
static bool REFRESH_QUEUED = false;

State* state() { unsafe { return ptr_cast::<State*>(STATE); } }

void warn(str what, str detail) { io.eprintln("quasaros-dock: {}{}", what, detail); }

void load_pins(State& s) {
    String<Heap> source = owned("");
    usize bad = system.load_pins(&mut s->pins, &mut source);
    if (bad > 0) warn("some lines of the pinned list are not application IDs: ", source.as_str());
}

void load_apps(State& s) {
    String<Heap> warning = owned("");
    system.applications(&mut s->apps, &mut warning);
    if (warning.len() > 0) warn("", warning.as_str());
}

// ---- The bar ----------------------------------------------------------------------

String<Heap> number(usize v) {
    String<Heap> s = owned("");
    u8[24] d = {};
    usize n = 0;
    if (v == 0) { d[0] = '0'; n = 1; }
    while (v > 0) { d[n] = u8('0') + u8(v % 10); v = v / 10; n++; }
    while (n > 0) { n--; s.push(d[n]); }
    return s;
}

// The item index a button (or a menu entry) was made for, from its tag;
// the items' length when it has none.
usize index_of(c_void* w, const State& s) {
    str t = gtk.tag(w, "item");
    if (t.len == 0) return s->items.len();
    usize v = 0;
    for (usize i = 0; i < t.len; i++) v = v * 10 + usize(t[i] - u8('0'));
    return v < s->items.len() ? v : s->items.len();
}

c_void* button_for(usize i, const model.Item& it) {
    c_void* inner = gtk.vbox(2);
    gtk.append(inner, gtk.icon(it->icon.len() > 0 ? it->icon.as_str() : "application-x-executable", ICON_SIZE));
    c_void* dot = gtk.hbox(0);
    gtk.css_class(dot, "qs-dock-dot");
    gtk.center_horizontally(dot);
    if (it->windows.len() > 0) gtk.css_class(dot, "qs-dock-running");
    gtk.append(inner, dot);
    c_void* b = gtk.plain_button(inner);
    gtk.css_class(b, "qs-dock-item");
    if (it->active) gtk.css_class(b, "qs-dock-active");
    String<Heap> tip = owned(it->name.as_str());
    if (it->windows.len() > 1) {
        tip.push_str(" (");
        tip.push_str(number(it->windows.len()).as_str());
        tip.push_str(" windows)");
    }
    gtk.tooltip(b, tip.as_str());
    gtk.set_tag(b, "item", number(i).as_str());
    gtk.connect_2(b, c"clicked", dock_click, null);
    gtk.on_press(b, 2, dock_middle);
    gtk.on_press(b, 3, dock_right);
    return b;
}

void close_menu() {
    unsafe {
        if (POPOVER != null) gtk.remove_popover(POPOVER);
        POPOVER = null;
    }
}

// Builds the items again and the bar's buttons for them.
void refresh(State& s) {
    model.build(&s->apps, &s->pins, &s->session.list, &mut s->items);
    close_menu();
    c_void* bar = null;
    unsafe { bar = BAR; }
    gtk.clear(bar);
    for (usize i = 0; i < s->items.len(); i++) {
        const model.Item& it = s->items.at(i);
        if (i > 0 && !it->pinned && s->items.at(i - 1)->pinned) {
            c_void* sep = gtk.separator(gtk.VERTICAL);
            gtk.css_class(sep, "qs-dock");
            gtk.append(bar, sep);
        }
        gtk.append(bar, button_for(i, it));
    }
    if (s->items.len() == 0) {
        c_void* l = gtk.label("No pinned applications");
        gtk.css_class(l, "dim-label");
        gtk.margins(l, 8);
        gtk.append(bar, l);
    }
}

// Refreshes from the main loop, once however often it is asked for: a
// menu entry's handler must not remove the menu it runs in.
extern "C" c_int dock_idle_refresh(c_void* data) {
    unsafe {
        REFRESH_QUEUED = false;
        refresh(&mut *state());
    }
    return 0;
}
void queue_refresh() {
    unsafe {
        if (REFRESH_QUEUED) return;
        REFRESH_QUEUED = true;
    }
    gtk.idle(dock_idle_refresh);
}

// ---- Actions ----------------------------------------------------------------------

void act(State& s, usize i, bool middle) {
    if (i >= s->items.len()) return;
    const model.Item& it = s->items.at(i);
    model.Action a = middle ? model.middle_click(it) : model.click(it, &s->session.list);
    if (a.kind == model.NOTHING) return;
    if (a.kind != model.START && !s->connected) return;
    String<Heap> m = owned("");
    if (system.perform(&mut s->session, &a, it, &s->apps, &mut m) != 0) warn("", m.as_str());
}

void toggle_pin(State& s, usize i) {
    if (i >= s->items.len()) return;
    const model.Item& it = s->items.at(i);
    if (!it->has_app) return;
    if (it->pinned) { model.unpin(&mut s->pins, it->id.as_str()); } else { model.pin(&mut s->pins, it->id.as_str()); }
    i32 w = system.save_pins(&s->pins);
    if (w != 0) warn("the pinned list could not be written: ", it->id.as_str());
    queue_refresh();
}

void close_windows(State& s, usize i) {
    if (i >= s->items.len() || !s->connected) return;
    system.close_all(&mut s->session, s->items.at(i));
}

// ---- Handlers -----------------------------------------------------------------------

extern "C" void dock_click(c_void* b, c_void* data) {
    unsafe {
        State& s = &mut *state();
        usize i = index_of(b, s);
        act(s, i, false);
    }
}

extern "C" void dock_middle(c_void* g, c_int presses, f64 x, f64 y, c_void* data) {
    unsafe {
        State& s = &mut *state();
        usize i = index_of(gtk.gesture_widget(g), s);
        act(s, i, true);
    }
}

c_void* menu_entry(str text, usize i, gtk.Handler2 h) {
    c_void* b = gtk.button(text, h, null);
    gtk.css_class(b, "flat");
    gtk.button_text_left(b);
    gtk.set_tag(b, "item", number(i).as_str());
    return b;
}

extern "C" void dock_right(c_void* g, c_int presses, f64 x, f64 y, c_void* data) {
    unsafe {
        State& s = &mut *state();
        c_void* b = gtk.gesture_widget(g);
        usize i = index_of(b, s);
        if (i >= s->items.len()) return;
        const model.Item& it = s->items.at(i);
        c_void* box = gtk.vbox(0);
        if (it->has_app) {
            gtk.append(box, menu_entry(it->windows.len() > 0 ? "New Window" : "Open", i, dock_menu_open));
            gtk.append(box, menu_entry(it->pinned ? "Remove from Dock" : "Keep in Dock", i, dock_menu_pin));
        }
        if (it->windows.len() > 0 && s->connected) {
            gtk.append(box, menu_entry(it->windows.len() == 1 ? "Close Window" : "Close Windows", i, dock_menu_close));
        }
        close_menu();
        POPOVER = gtk.popover(b, box);
        gtk.popup(POPOVER);
    }
}

void menu_done() {
    unsafe { if (POPOVER != null) gtk.popdown(POPOVER); }
}

extern "C" void dock_menu_open(c_void* b, c_void* data) {
    menu_done();
    unsafe {
        State& s = &mut *state();
        usize i = index_of(b, s);
        act(s, i, true);
    }
}

extern "C" void dock_menu_pin(c_void* b, c_void* data) {
    menu_done();
    unsafe {
        State& s = &mut *state();
        usize i = index_of(b, s);
        toggle_pin(s, i);
    }
}

extern "C" void dock_menu_close(c_void* b, c_void* data) {
    menu_done();
    unsafe {
        State& s = &mut *state();
        usize i = index_of(b, s);
        close_windows(s, i);
    }
}

// The compositor's connection is readable (or closed).
extern "C" c_int dock_wayland(c_int fd, c_int condition, c_void* data) {
    unsafe {
        State& s = &mut *state();
        if (client.pump(&mut s->session, 0) < 0) {
            String<Heap> e = client.error(&s->session);
            warn("the connection to the compositor failed: ", e.as_str());
            s->connected = false;
            s->session.list = toplevels.empty();
            queue_refresh();
            return 0;
        }
        if (s->session.changed) {
            s->session.changed = false;
            s->session.events.clear();
            queue_refresh();
        }
    }
    return 1;
}

extern "C" void dock_pins_changed(c_void* monitor, c_void* file, c_void* other, c_int event, c_void* data) {
    unsafe {
        State& s = &mut *state();
        load_pins(s);
        queue_refresh();
    }
}

extern "C" void dock_apps_changed(c_void* monitor, c_void* data) {
    unsafe {
        State& s = &mut *state();
        load_apps(s);
        queue_refresh();
    }
}

// ---- Window ---------------------------------------------------------------------

void build(c_void* app) {
    unsafe {
        State& s = &mut *state();
        load_apps(s);
        load_pins(s);
        i32 st = client.open(&mut s->session, null);
        s->connected = st == 0;
        if (st == client.NO_DISPLAY) warn("no Wayland display: ", "only pinned applications are shown");
        if (st == client.NO_PROTOCOL) warn("the compositor does not offer zwlr_foreign_toplevel_manager_v1: ",
                                           "only pinned applications are shown");
        if (st == client.FAILED) warn("the connection to the compositor failed: ", client.error(&s->session).as_str());
        if (s->connected) {
            s->session.changed = false;
            s->session.events.clear();
            gtk.watch_fd(client.fd(&s->session), dock_wayland);
        }
        String<Heap> folder = system.pins_folder();
        if (folder.len() > 0) PINS_MONITOR = gtk.watch_folder(folder.as_str(), dock_pins_changed);
        gtk.on_apps_changed(dock_apps_changed);
    }

    c_void* win = gtk.window(app, "Dock", -1, -1);
    if (layer.supported()) layer.bottom_bar(win, c"quasaros-dock", MARGIN);
    gtk.fixed_size(win);
    gtk.css_class(win, "qs-dock");
    c_void* bar = gtk.hbox(4);
    gtk.css_class(bar, "qs-dock");
    gtk.set_child(win, bar);
    unsafe {
        WINDOW = win;
        BAR = bar;
    }
    appearance.restyle();
    unsafe { refresh(&mut *state()); }
}

// The "command-line" handler: runs in the first instance, for its own
// start and for each later one, which changes nothing.
extern "C" c_int dock_command_line(c_void* app, c_void* cmdline, c_void* data) {
    bool open = false;
    unsafe { open = WINDOW != null; }
    if (open) return 0;
    build(app);
    unsafe { gtk.present(WINDOW); }
    return 0;
}

// Shows the dock until the session ends. Returns the exit status.
public i32 run(const Vec<String<Heap>, Heap>& args) {
    State s = State{.apps = Vec::<launcher.App, Heap>.with(Heap.new()),
                    .pins = Vec::<String<Heap>, Heap>.with(Heap.new()),
                    .items = Vec::<model.Item, Heap>.with(Heap.new()), .session = client.session(),
                    .connected = false};
    unsafe { STATE = ptr_cast::<c_void*>(&mut s); }
    c_void* app = gtk.application(app_id(), gtk.APPLICATION_HANDLES_COMMAND_LINE);
    gtk.connect_cmdline(app, dock_command_line);
    i32 st = gtk.run_app(app, args);
    gtk.unref(app);
    unsafe {
        if (PINS_MONITOR != null) gtk.unwatch(PINS_MONITOR);
        PINS_MONITOR = null;
        STATE = null;
    }
    client.shut(&mut s.session);
    return st;
}
