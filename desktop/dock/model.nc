// desktop.dock.model: what QuasarOS Dock shows and what a click on it does
// (docs/DESKTOP.md D7, DD-11). Pure functions over plain data, so the unit
// tests cover every rule; desktop.dock.system fills the lists (the
// launcher's applications, the pinned list, the compositor's windows).
//
// The dock shows the pinned applications, in the pinned list's order,
// then every other application that has a window, in the order its first
// window still open was announced. Windows are matched to applications
// by app ID (DD-11): a window belongs to an application whose
// StartupWMClass, or whose desktop file ID without ".desktop", is its app
// ID, ignoring ASCII case; for a macOS bundle without a desktop entry, the
// app ID QuasarOS gives its terminal (desktop.entries.entry.app_id). A
// window no application stands for gets its own item, shared by the other
// windows with its app ID; a window without an app ID gets one of its own.
@mode(controlled) module desktop.dock.model;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.entries.entry;
import desktop.files.model as files;
import desktop.launcher.model as launcher;
import desktop.wayland.toplevels;

public String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// ---- The pinned list ----------------------------------------------------------
//
// A text file: one application ID per line (a desktop file ID such as
// "foot.desktop", or "quasar:" and a bundle's path for a macOS
// application without an entry). Blank lines and lines starting with '#'
// are skipped, as are lines that are not IDs and repeated IDs.

constexpr usize ID_MAX = 4096;

// Whether id can be pinned: a desktop file ID (ends in ".desktop", no '/')
// or "quasar:" and an absolute path; no control characters; at most
// ID_MAX bytes.
public bool valid_pin(str id) {
    if (id.len == 0 || id.len > ID_MAX || entry.has_control(id)) return false;
    str q = launcher.bundle_prefix();
    if (id.len > q.len + 1 && id.sub(0, q.len) == q) return id[q.len] == '/';
    str d = ".desktop";
    if (id.len <= d.len || id.sub(id.len - d.len, id.len) != d) return false;
    for (usize i = 0; i < id.len; i++) if (id[i] == '/') return false;
    return true;
}

bool listed(const Vec<String<Heap>, Heap>& pins, str id) {
    for (usize i = 0; i < pins->len(); i++) if (pins->at(i)->as_str() == id) return true;
    return false;
}

// The IDs in a pinned list's text, in order, into out. Returns the number
// of lines skipped because they are not IDs (blank lines, comments and
// repeats are not counted).
public usize parse_pins(str text, Vec<String<Heap>, Heap>& out) {
    out->clear();
    usize bad = 0;
    usize start = 0;
    for (usize i = 0; i <= text.len; i++) {
        if (i < text.len && text[i] != '\n') continue;
        str line = text.sub(start, i);
        start = i + 1;
        usize a = 0;
        usize b = line.len;
        while (a < b && (line[a] == ' ' || line[a] == '\t')) a++;
        while (b > a && (line[b - 1] == ' ' || line[b - 1] == '\t' || line[b - 1] == '\r')) b--;
        str id = line.sub(a, b);
        if (id.len == 0 || id[0] == '#') continue;
        if (!valid_pin(id)) { bad++; continue; }
        if (!listed(out, id)) out->push(owned(id));
    }
    return bad;
}

// The text of a pinned list, as the dock writes it.
public String<Heap> pins_text(const Vec<String<Heap>, Heap>& pins) {
    String<Heap> t = owned("# QuasarOS Dock: the pinned applications, one desktop file ID per line.\n");
    for (usize i = 0; i < pins->len(); i++) {
        t.push_str(pins->at(i)->as_str());
        t.push('\n');
    }
    return t;
}

// Adds id at the end. Returns whether the list changed.
public bool pin(Vec<String<Heap>, Heap>& pins, str id) {
    if (!valid_pin(id) || listed(pins, id)) return false;
    pins->push(owned(id));
    return true;
}

// Removes id. Returns whether the list changed.
public bool unpin(Vec<String<Heap>, Heap>& pins, str id) {
    for (usize i = 0; i < pins->len(); i++) {
        if (pins->at(i)->as_str() == id) { pins->remove(i); return true; }
    }
    return false;
}

// ---- Matching windows to applications ----------------------------------------

u8 fold(u8 c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }

// Whether a and b are equal, ignoring ASCII case.
public bool same(str a, str b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) if (fold(a[i]) != fold(b[i])) return false;
    return true;
}

// The app ID the windows of a are expected to have: its StartupWMClass;
// for a bundle without one, QuasarOS's app ID for it; else its desktop
// file ID without ".desktop".
public String<Heap> window_class(const launcher.App& a) {
    if (a->wm_class.len() > 0) return owned(a->wm_class.as_str());
    if (launcher.macos(a)) return entry.app_id(a->identifier.as_str(), files.app_title(files.base(a->bundle.as_str())));
    return owned(stem(a->id.as_str()));
}

// A desktop file ID without ".desktop".
public str<'a> stem<'a>(str<'a> id) {
    str d = ".desktop";
    if (id.len > d.len && id.sub(id.len - d.len, id.len) == d) return id.sub(0, id.len - d.len);
    return id;
}

// Whether a window with app_id belongs to a.
public bool owns(const launcher.App& a, str app_id) {
    if (app_id.len == 0) return false;
    if (same(window_class(a).as_str(), app_id)) return true;
    return !launcher.macos(a) && same(stem(a->id.as_str()), app_id);
}

// The index in apps of the application a window with app_id belongs to,
// or apps' length. An application whose window class is app_id comes
// before one whose file ID is.
public usize owner(const Vec<launcher.App, Heap>& apps, str app_id) {
    if (app_id.len == 0) return apps->len();
    for (usize i = 0; i < apps->len(); i++) {
        if (same(window_class(apps->at(i)).as_str(), app_id)) return i;
    }
    for (usize i = 0; i < apps->len(); i++) if (owns(apps->at(i), app_id)) return i;
    return apps->len();
}

// ---- Items ----------------------------------------------------------------------

public struct Item {
    public String<Heap> id;         // the application's ID, or "" for windows no application stands for
    public String<Heap> name;       // what the dock's tooltip says
    public String<Heap> icon;       // the application's icon (g_icon_to_string), or "" for a generic one
    public String<Heap> class_;     // the app ID its windows have
    public bool pinned;
    public bool has_app;            // app is an index into the applications
    public usize app;
    public Vec<usize, Heap> windows;   // indices into the window list, in its order
    public bool active;             // one of its windows is the active window
    public bool minimized;          // it has windows, and every one is minimised
}

Item item_for(const launcher.App& a, usize index, bool pinned) {
    return Item{.id = owned(a->id.as_str()), .name = owned(a->name.as_str()), .icon = owned(a->icon.as_str()),
                .class_ = window_class(a), .pinned = pinned, .has_app = true, .app = index,
                .windows = Vec::<usize, Heap>.with(Heap.new()), .active = false, .minimized = false};
}

Item item_without_app(const toplevels.Window& w) {
    str name = w->title.len() > 0 ? w->title.as_str() : w->app_id.as_str();
    if (name.len == 0) name = "Window";
    return Item{.id = owned(""), .name = owned(name), .icon = owned(""), .class_ = owned(w->app_id.as_str()),
                .pinned = false, .has_app = false, .app = 0, .windows = Vec::<usize, Heap>.with(Heap.new()),
                .active = false, .minimized = false};
}

// The index of the item a window with app_id joins, or items' length.
usize item_of(const Vec<Item, Heap>& items, const Vec<launcher.App, Heap>& apps, str app_id) {
    if (app_id.len == 0) return items->len();
    for (usize k = 0; k < items->len(); k++) {
        const Item& it = items->at(k);
        if (it->has_app ? owns(apps->at(it->app), app_id) : same(it->class_.as_str(), app_id)) return k;
    }
    return items->len();
}

// The dock's items for the applications, the pinned list and the windows.
// A pinned ID no application has is left out (the application may come
// back; the list keeps it).
public void build(const Vec<launcher.App, Heap>& apps, const Vec<String<Heap>, Heap>& pins,
                  const toplevels.List& list, Vec<Item, Heap>& out) {
    out->clear();
    for (usize p = 0; p < pins->len(); p++) {
        str id = pins->at(p)->as_str();
        for (usize i = 0; i < apps->len(); i++) {
            if (apps->at(i)->id.as_str() == id) { out->push(item_for(apps->at(i), i, true)); break; }
        }
    }
    for (usize w = 0; w < list->windows.len(); w++) {
        const toplevels.Window& win = list->windows.at(w);
        if (!win->ready) continue;
        str app_id = win->app_id.as_str();
        usize k = item_of(out, apps, app_id);
        if (k == out->len()) {
            usize a = owner(apps, app_id);
            out->push(a < apps->len() ? item_for(apps->at(a), a, false) : item_without_app(win));
        }
        Item& it = out->at_mut(k);
        bool first = it->windows.len() == 0;
        it->windows.push(w);
        if ((win->state & toplevels.ACTIVATED) != 0) it->active = true;
        bool mini = (win->state & toplevels.MINIMIZED) != 0;
        it->minimized = first ? mini : it->minimized && mini;
    }
}

// The index of the item a target names: a number from 1 is a position,
// anything else an item's ID or app ID. items' length when none.
public usize find(const Vec<Item, Heap>& items, str target) {
    bool number = target.len > 0 && target.len <= 9;
    usize n = 0;
    for (usize i = 0; i < target.len && number; i++) {
        if (target[i] < '0' || target[i] > '9') { number = false; } else { n = n * 10 + usize(target[i] - u8('0')); }
    }
    if (number) return n >= 1 && n <= items->len() ? n - 1 : items->len();
    for (usize k = 0; k < items->len(); k++) {
        const Item& it = items->at(k);
        if (it->id.as_str() == target || (it->class_.len() > 0 && it->class_.as_str() == target)) return k;
    }
    return items->len();
}

// "pinned,running,active,minimized", or "-".
public String<Heap> flags(const Item& it) {
    String<Heap> s = owned("");
    if (it->pinned) s.push_str("pinned");
    if (it->windows.len() > 0) {
        if (s.len() > 0) s.push(',');
        s.push_str("running");
    }
    if (it->active) {
        if (s.len() > 0) s.push(',');
        s.push_str("active");
    }
    if (it->minimized) {
        if (s.len() > 0) s.push(',');
        s.push_str("minimized");
    }
    if (s.len() == 0) s.push('-');
    return s;
}

void push_number(String<Heap>& s, usize v) {
    u8[24] d = {};
    usize n = 0;
    if (v == 0) { d[0] = '0'; n = 1; }
    while (v > 0) { d[n] = u8('0') + u8(v % 10); v = v / 10; n++; }
    while (n > 0) { n--; s->push(d[n]); }
}

// One line for item number position: position, ID ("-" for none), app
// ID, flags, the window IDs ("3,5" or "-"), name (tab-separated).
public String<Heap> line(usize position, const Item& it, const toplevels.List& list) {
    String<Heap> s = owned("");
    push_number(&mut s, position);
    s.push('\t');
    s.push_str(it->id.len() > 0 ? it->id.as_str() : "-");
    s.push('\t');
    s.push_str(it->class_.as_str());
    s.push('\t');
    s.push_str(flags(it).as_str());
    s.push('\t');
    if (it->windows.len() == 0) s.push('-');
    for (usize i = 0; i < it->windows.len(); i++) {
        if (i > 0) s.push(',');
        push_number(&mut s, usize(list->windows.at(*it->windows.at(i))->id));
    }
    s.push('\t');
    s.push_str(toplevels.clean(it->name.as_str()).as_str());
    return s;
}

// ---- What a click does ----------------------------------------------------------

public constexpr u32 NOTHING = 0;
public constexpr u32 START = 1;      // start the application
public constexpr u32 ACTIVATE = 2;   // activate window (first show it again when restore)
public constexpr u32 MINIMIZE = 3;   // minimise window

public struct Action {
    public u32 kind;
    public usize window;   // an index into the window list, for ACTIVATE and MINIMIZE
    public bool restore;   // the window is minimised
}

Action act(u32 kind, usize window, bool restore) { return Action{.kind = kind, .window = window, .restore = restore}; }

Action activate_window(const toplevels.List& list, usize w) {
    return act(ACTIVATE, w, (list->windows.at(w)->state & toplevels.MINIMIZED) != 0);
}

// What a (left) click on it does:
//   - no window: start the application (nothing when there is none);
//   - one of its windows is active: with one window, minimise it; with
//     more, activate the next one in the list's order, after the last;
//   - otherwise: activate the window that was active most recently (the
//     first, when none has been), showing it again if it is minimised.
public Action click(const Item& it, const toplevels.List& list) {
    usize n = it->windows.len();
    if (n == 0) return act(it->has_app ? START : NOTHING, 0, false);
    if (it->active) {
        for (usize i = 0; i < n; i++) {
            usize w = *it->windows.at(i);
            if ((list->windows.at(w)->state & toplevels.ACTIVATED) == 0) continue;
            if (n == 1) return act(MINIMIZE, w, false);
            return activate_window(list, *it->windows.at((i + 1) % n));
        }
    }
    usize best = *it->windows.at(0);
    for (usize i = 1; i < n; i++) {
        usize w = *it->windows.at(i);
        if (list->windows.at(w)->active_at > list->windows.at(best)->active_at) best = w;
    }
    return activate_window(list, best);
}

// What a middle click does: start the application again (a new window),
// or nothing for windows no application stands for.
public Action middle_click(const Item& it) { return act(it->has_app ? START : NOTHING, 0, false); }

// The action's name, as the command line prints it.
public str<'static> action_name(u32 kind) {
    if (kind == START) return "start";
    if (kind == ACTIVATE) return "activate";
    if (kind == MINIMIZE) return "minimize";
    return "nothing";
}
