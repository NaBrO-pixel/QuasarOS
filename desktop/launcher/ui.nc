// desktop.launcher.ui: the QuasarOS Launcher window (docs/DESKTOP.md D6,
// DD-11), in GTK 4 through desktop.gtk.gtk.
//
// A search field over a list of applications, best match first
// (desktop.launcher.model.rank). On a Wayland compositor that offers
// wlr-layer-shell (labwc does) the window is an overlay in the middle of
// the screen (desktop.gtk.layer); elsewhere it is an ordinary window.
//
// Keys: typing searches; Up, Down, Page Up and Page Down move the
// selection; Enter (or a click) starts the selected application; Escape
// closes. The window also closes when it stops being the active window,
// and after it has started an application. Starting the launcher while
// its window is open closes the window (a key binding toggles it).
//
// An application Quasar cannot run is listed, dimmed, with the reason;
// choosing it shows the reason in the status line and starts nothing.
@mode(controlled) module desktop.launcher.ui;
import core.fmt;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.gtk.gtk;
import desktop.gtk.layer;
import desktop.launcher.model;
import desktop.launcher.system;
import desktop.theme.theme;

public str<'static> app_id() { return "org.quasaros.Launcher"; }

// The rows the list shows at most; a search narrows the rest down.
constexpr usize ROWS_MAX = 60;
// How far Page Up and Page Down move.
constexpr i32 PAGE = 8;

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// What the window shows. It lives in run()'s frame, for as long as GTK
// runs; the handlers reach it through STATE.
struct State {
    Vec<model.App, Heap> apps;
    Vec<usize, Heap> order;   // indices into apps, in the list's order
}

// ---- State (GTK's main thread only) -------------------------------------------

static c_void* STATE = null;
static c_void* APP = null;
static c_void* WINDOW = null;
static c_void* SEARCH = null;
static c_void* LIST = null;
static c_void* STATUS = null;
static bool WAS_ACTIVE = false;   // the window has been the active window
static bool CLOSING = false;

State* state() { unsafe { return ptr_cast::<State*>(STATE); } }

void status(str text) {
    unsafe { if (STATUS != null) gtk.set_text(STATUS, text); }
}

// Closes the window, which ends the program.
void close() {
    unsafe {
        if (CLOSING) return;
        CLOSING = true;
        if (WINDOW != null) gtk.destroy(WINDOW);
        WINDOW = null;
        if (APP != null) gtk.quit(APP);
    }
}

// ---- Appearance ---------------------------------------------------------------

// The style sheet of the active appearance, shared with Settings and
// Files: $XDG_STATE_HOME/quasaros/xdg/quasaros/settings.css (the link
// quasaros-theme maintains), or "" when it cannot be found.
String<Heap> style_path() {
    String<Heap> st = owned("");
    str xs = "";
    str home = "";
    if (sys.env("XDG_STATE_HOME") is some(x)) xs = x;
    if (sys.env("HOME") is some(h)) home = h;
    if (!theme.state_dir(xs, home, &mut st)) return owned("");
    String<Heap> p = theme.link_path(st.as_str());
    p.push_str("/quasaros/settings.css");
    if (!sys.exists(p.as_str())) return owned("");
    return p;
}

void restyle() {
    String<Heap> out = owned("");
    sys.run("quasaros-theme 2>/dev/null", &mut out);
    str v = out.as_str();
    usize n = v.len;
    while (n > 0 && (v[n - 1] == '\n' || v[n - 1] == ' ')) n--;
    gtk.style(style_path().as_str(), v.sub(0, n) != "light");
}

// ---- The list -------------------------------------------------------------------

c_void* row_for(const model.App& a) {
    bool runs = model.runnable(a);
    c_void* row = gtk.hbox(12);
    gtk.margins(row, 6);
    c_void* icon = gtk.icon(model.icon_name(a), 32);
    gtk.append(row, icon);
    c_void* text = gtk.vbox(2);
    gtk.hexpand(text);
    gtk.center_vertically(text);
    c_void* name = gtk.short_label(a->name.as_str(), false);
    gtk.css_class(name, "qs-launcher-name");
    gtk.append(text, name);
    String<Heap> d = model.detail(a);
    if (d.len() > 0) {
        c_void* l = gtk.short_label(d.as_str(), false);
        gtk.css_class(l, "dim-label");
        gtk.css_class(l, "caption");
        gtk.tooltip(l, d.as_str());
        gtk.append(text, l);
    }
    gtk.append(row, text);
    if (model.macos(a)) {
        c_void* tag = gtk.label("macOS");
        gtk.css_class(tag, "dim-label");
        gtk.css_class(tag, "qs-launcher-tag");
        gtk.center_vertically(tag);
        gtk.append(row, tag);
    }
    if (!runs) {
        gtk.css_class(icon, "dim-label");
        gtk.css_class(name, "dim-label");
    }
    return row;
}

void select(usize i) {
    unsafe {
        c_void* r = gtk.list_row(LIST, i);
        if (r == null) return;
        gtk.list_select(LIST, r);
        gtk.scroll_to(LIST, r);
    }
}

// Fills the list for the search field's text.
void fill(State& s) {
    c_void* lb = null;
    str q = "";
    unsafe {
        lb = LIST;
        q = gtk.entry_text(SEARCH);
    }
    model.rank(&s->apps, q, &mut s->order);
    gtk.list_clear(lb);
    usize n = s->order.len() < ROWS_MAX ? s->order.len() : ROWS_MAX;
    for (usize i = 0; i < n; i++) gtk.list_append(lb, row_for(s->apps.at(*s->order.at(i))));
    if (n > 0) select(0);
    String<Heap> m = owned("");
    if (s->apps.len() == 0) {
        m.push_str("No applications are installed.");
    } else if (n == 0) {
        fmt.write_to(&mut m, "No application matches “{}”.", q);
    } else if (s->order.len() > n) {
        fmt.write_to(&mut m, "{} more; type to narrow the list.", s->order.len() - n);
    }
    status(m.as_str());
}

// Starts the application in row i, counts the start and closes; or says
// why it cannot be started.
void start_row(State& s, usize i) {
    if (i >= s->order.len()) return;
    const model.App& a = s->apps.at(*s->order.at(i));
    String<Heap> m = owned("");
    if (system.launch(a, &mut m) != 0) {
        status(m.as_str());
        return;
    }
    // A start that cannot be counted is still a start.
    system.count_use(a->id.as_str());
    close();
}

// ---- Handlers -------------------------------------------------------------------

// The handlers reach the state through STATE, which run() sets before GTK
// calls any of them.
void refill() { unsafe { fill(&mut *state()); } }
void start(usize i) { unsafe { start_row(&mut *state(), i); } }
void move(i32 delta) { unsafe { move_in(&mut *state(), delta); } }

extern "C" void on_changed(c_void* entry, c_void* data) { refill(); }

extern "C" void on_enter(c_void* entry, c_void* data) {
    i32 i = 0;
    unsafe { i = gtk.selected_index(LIST); }
    start(i < 0 ? 0 : usize(i));
}

extern "C" void on_row(c_void* lb, c_void* row, c_void* data) {
    i32 i = gtk.row_index(row);
    if (i >= 0) start(usize(i));
}

extern "C" void on_active(c_void* win, c_void* pspec, c_void* data) {
    unsafe {
        if (gtk.is_active(win)) {
            WAS_ACTIVE = true;
        } else if (WAS_ACTIVE) {
            close();
        }
    }
}

void move_in(State& s, i32 delta) {
    usize n = s->order.len() < ROWS_MAX ? s->order.len() : ROWS_MAX;
    i32 cur = 0;
    unsafe { cur = gtk.selected_index(LIST); }
    select(model.move_selection(cur < 0 ? 0 : usize(cur), n, delta));
}

extern "C" c_int key_down(c_void* w, c_void* args, c_void* data) { move(1); return 1; }
extern "C" c_int key_up(c_void* w, c_void* args, c_void* data) { move(-1); return 1; }
extern "C" c_int key_page_down(c_void* w, c_void* args, c_void* data) { move(PAGE); return 1; }
extern "C" c_int key_page_up(c_void* w, c_void* args, c_void* data) { move(-PAGE); return 1; }
extern "C" c_int key_escape(c_void* w, c_void* args, c_void* data) { close(); return 1; }

// ---- Window ---------------------------------------------------------------------

void build(c_void* app) {
    String<Heap> warning = owned("");
    unsafe { system.all(&mut state()->apps, &mut warning); }

    c_void* win = gtk.window(app, "Launcher", 560, 440);
    // The layer-shell protocol is used when the compositor offers it;
    // gtk_layer_is_supported needs GTK's display, which is open here.
    if (layer.supported()) layer.overlay(win, c"quasaros-launcher");
    gtk.fixed_size(win);
    gtk.css_class(win, "qs-launcher");

    c_void* outer = gtk.vbox(8);
    gtk.margins(outer, 12);
    c_void* search = gtk.entry();
    gtk.placeholder(search, "Search applications");
    gtk.append(outer, search);
    c_void* lb = gtk.single_list_box();
    gtk.css_class(lb, "qs-launcher");
    c_void* scroll = gtk.scrolled(lb);
    gtk.vexpand(scroll);
    gtk.append(outer, scroll);
    c_void* st = gtk.short_label("", false);
    gtk.css_class(st, "qs-status");
    gtk.css_class(st, "dim-label");
    gtk.append(outer, st);
    gtk.set_child(win, outer);

    gtk.connect_2(search, c"changed", on_changed, null);
    gtk.connect_2(search, c"activate", on_enter, null);
    gtk.connect_3(lb, c"row-activated", on_row, null);
    gtk.on_notify(win, "is-active", on_active);
    gtk.key(win, "Down", key_down);
    gtk.key(win, "Up", key_up);
    gtk.key(win, "Page_Down", key_page_down);
    gtk.key(win, "Page_Up", key_page_up);
    gtk.key(win, "Escape", key_escape);

    unsafe {
        APP = app;
        WINDOW = win;
        SEARCH = search;
        LIST = lb;
        STATUS = st;
    }
    restyle();
    refill();
    if (warning.len() > 0) {
        warning.push('.');
        status(warning.as_str());
    }
    gtk.focus(search);
}

// The "command-line" handler: runs in the first instance, for its own
// start and for each later one. A later start closes the window.
extern "C" c_int on_command_line(c_void* app, c_void* cmdline, c_void* data) {
    bool open = false;
    unsafe { open = WINDOW != null; }
    if (open) {
        close();
        return 0;
    }
    build(app);
    unsafe { gtk.present(WINDOW); }
    return 0;
}

// Opens the window, or closes the one already open. Returns the exit
// status.
public i32 run(const Vec<String<Heap>, Heap>& args) {
    State s = State{.apps = Vec::<model.App, Heap>.with(Heap.new()), .order = Vec::<usize, Heap>.with(Heap.new())};
    unsafe { STATE = ptr_cast::<c_void*>(&mut s); }
    c_void* app = gtk.application(app_id(), gtk.APPLICATION_HANDLES_COMMAND_LINE);
    gtk.connect_cmdline(app, on_command_line);
    i32 st = gtk.run_app(app, args);
    gtk.unref(app);
    unsafe { STATE = null; }
    return st;
}
