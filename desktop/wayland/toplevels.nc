// desktop.wayland.toplevels: the compositor's windows as the
// wlr-foreign-toplevel-management protocol reports them (docs/DESKTOP.md
// D7, DD-11). Pure functions over plain data, so the unit tests cover
// every rule; desktop.wayland.client feeds them from the protocol's events.
//
// The protocol announces each window with a handle, then sends its title,
// app ID and state; they take effect together on "done". A window is
// listed once its first "done" has come, and is removed on "closed".
@mode(controlled) module desktop.wayland.toplevels;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};

public String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// The protocol's states (zwlr_foreign_toplevel_handle_v1.state), as bits.
public constexpr u32 MAXIMIZED = 1;
public constexpr u32 MINIMIZED = 2;
public constexpr u32 ACTIVATED = 4;
public constexpr u32 FULLSCREEN = 8;

public struct Window {
    public u32 id;              // 1, 2, ... in the order the compositor announced them
    public usize handle;        // the protocol object, as an address (0 in tests is never used)
    public String<Heap> title;
    public String<Heap> app_id;
    public u32 state;           // MAXIMIZED | MINIMIZED | ACTIVATED | FULLSCREEN
    public bool ready;          // its first "done" has come
    public u64 active_at;       // when it last became the active window (List.clock), 0 never
    String<Heap> next_title;    // what the next "done" applies
    String<Heap> next_app_id;
    u32 next_state;
}

public struct List {
    public Vec<Window, Heap> windows;
    u32 last_id;
    u64 clock;                  // counts activations, for Window.active_at
}

public List empty() { return List{.windows = Vec::<Window, Heap>.with(Heap.new()), .last_id = 0, .clock = 0}; }

// The index of the window with handle h, or the list's length.
public usize at(const List& l, usize h) {
    for (usize i = 0; i < l->windows.len(); i++) if (l->windows.at(i)->handle == h) return i;
    return l->windows.len();
}

// A new window with handle h. A handle already listed is kept as it is
// (the compositor never repeats one; a repeat would be our mistake).
public void add(List& l, usize h) {
    if (at(l, h) < l->windows.len()) return;
    l->last_id = l->last_id + 1;
    l->windows.push(Window{.id = l->last_id, .handle = h, .title = owned(""), .app_id = owned(""), .state = 0,
                           .ready = false, .active_at = 0, .next_title = owned(""), .next_app_id = owned(""), .next_state = 0});
}

// Text from the compositor, made safe for one line of tab-separated
// output: control characters (tabs and newlines among them) become spaces.
public String<Heap> clean(str s) {
    String<Heap> o = owned("");
    for (usize i = 0; i < s.len; i++) {
        u8 c = s[i];
        o.push(c < 0x20 || c == 0x7f ? u8(' ') : c);
    }
    return o;
}

public void set_title(List& l, usize h, str t) {
    usize i = at(l, h);
    if (i < l->windows.len()) l->windows.at_mut(i)->next_title = clean(t);
}

public void set_app_id(List& l, usize h, str t) {
    usize i = at(l, h);
    if (i < l->windows.len()) l->windows.at_mut(i)->next_app_id = clean(t);
}

// The state bits for the protocol's state values; unknown values (from a
// later version of the protocol) are left out.
public u32 state_bits(const Vec<u32, Heap>& values) {
    u32 b = 0;
    for (usize i = 0; i < values->len(); i++) {
        u32 v = *values->at(i);
        if (v == 0) b = b | MAXIMIZED;
        if (v == 1) b = b | MINIMIZED;
        if (v == 2) b = b | ACTIVATED;
        if (v == 3) b = b | FULLSCREEN;
    }
    return b;
}

public void set_state(List& l, usize h, u32 bits) {
    usize i = at(l, h);
    if (i < l->windows.len()) l->windows.at_mut(i)->next_state = bits;
}

// Applies what came since the last "done". Returns whether the window was
// not listed before (its first "done"). A window that becomes activated
// gets the next active_at, so the most recently active window of an
// application can be found.
public bool done(List& l, usize h) {
    usize i = at(l, h);
    if (i >= l->windows.len()) return false;
    Window& w = l->windows.at_mut(i);
    w->title = owned(w->next_title.as_str());
    w->app_id = owned(w->next_app_id.as_str());
    if ((w->next_state & ACTIVATED) != 0 && (w->state & ACTIVATED) == 0) {
        l->clock = l->clock + 1;
        w->active_at = l->clock;
    }
    w->state = w->next_state;
    bool first = !w->ready;
    w->ready = true;
    return first;
}

// Removes the window with handle h. Returns whether it was there.
public bool closed(List& l, usize h) {
    usize i = at(l, h);
    if (i >= l->windows.len()) return false;
    l->windows.remove(i);
    return true;
}

// The windows a target names: a number is a window's ID, anything else an
// app ID. Only listed (ready) windows count. Their indices go into out.
public void matching(const List& l, str target, Vec<usize, Heap>& out) {
    out->clear();
    bool number = target.len > 0 && target.len <= 9;
    u32 n = 0;
    for (usize i = 0; i < target.len && number; i++) {
        if (target[i] < '0' || target[i] > '9') { number = false; } else { n = n * 10 + u32(target[i] - u8('0')); }
    }
    for (usize i = 0; i < l->windows.len(); i++) {
        const Window& w = l->windows.at(i);
        if (!w->ready) continue;
        if (number ? w->id == n : w->app_id.as_str() == target) out->push(i);
    }
}

// "maximized,activated", or "-" for none.
public String<Heap> state_names(u32 bits) {
    String<Heap> s = owned("");
    str<'static>[4] names = {"maximized", "minimized", "activated", "fullscreen"};
    for (u32 k = 0; k < 4; k++) {
        if ((bits & (u32(1) << k)) == 0) continue;
        if (s.len() > 0) s.push(',');
        s.push_str(names[k]);
    }
    if (s.len() == 0) s.push('-');
    return s;
}

// One line: ID, app ID, state names, title (tab-separated).
public String<Heap> line(const Window& w) {
    String<Heap> s = owned("");
    u8[12] d = {};
    usize n = 0;
    u32 v = w->id;
    if (v == 0) { d[0] = '0'; n = 1; }
    while (v > 0) { d[n] = u8('0') + u8(v % 10); v = v / 10; n++; }
    while (n > 0) { n--; s.push(d[n]); }
    s.push('\t');
    s.push_str(w->app_id.as_str());
    s.push('\t');
    s.push_str(state_names(w->state).as_str());
    s.push('\t');
    s.push_str(w->title.as_str());
    return s;
}

// ---- Globals -----------------------------------------------------------------

// A global the compositor offers (wl_registry.global).
public struct Global {
    public u32 name;
    public String<Heap> interface_name;
    public u32 version;
}

// The index of the global named iname offered at version min or later, or
// the list's length. The first one counts.
public usize find_global(const Vec<Global, Heap>& globals, str iname, u32 min) {
    for (usize i = 0; i < globals->len(); i++) {
        const Global& g = globals->at(i);
        if (g->interface_name.as_str() == iname && g->version >= min) return i;
    }
    return globals->len();
}

// The version to bind: the lower of what is offered and what we know.
public u32 bind_version(u32 offered, u32 known) { return offered < known ? offered : known; }

public void remove_global(Vec<Global, Heap>& globals, u32 name) {
    for (usize i = 0; i < globals->len(); i++) {
        if (globals->at(i)->name == name) { globals->remove(i); return; }
    }
}
