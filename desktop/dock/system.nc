// desktop.dock.system: where QuasarOS Dock's lists come from and how it
// acts on them (docs/DESKTOP.md D7, DD-11):
//   - applications as QuasarOS Launcher lists them (desktop entries through
//     GIO, joined with `quasar list --tsv`; desktop.launcher.system);
//   - the pinned list: $XDG_CONFIG_HOME/quasaros/dock (default
//     ~/.config/quasaros/dock); while there is none, the first
//     quasaros/dock in $XDG_CONFIG_DIRS (default /etc/xdg), the system's
//     default; pinning or unpinning writes the user's file;
//   - windows from the compositor (desktop.wayland.client).
@mode(controlled) module desktop.dock.system;
import std.fs;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.dock.model;
import desktop.launcher.model as launcher;
import desktop.launcher.system as apps_system;
import desktop.wayland.client;

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// The user's pinned list's path, or false without HOME.
public bool pins_path(String<Heap>& out) {
    out->clear();
    if (sys.env("XDG_CONFIG_HOME") is some(c)) {
        if (c.len > 0 && c[0] == '/') {
            out->push_str(c);
            out->push_str("/quasaros/dock");
            return true;
        }
    }
    if (sys.env("HOME") is some(h)) {
        out->push_str(h);
        out->push_str("/.config/quasaros/dock");
        return true;
    }
    return false;
}

// The system's default pinned list: the first quasaros/dock that exists
// in $XDG_CONFIG_DIRS (relative entries skipped), or false.
public bool default_pins_path(String<Heap>& out) {
    str dirs = "/etc/xdg";
    if (sys.env("XDG_CONFIG_DIRS") is some(d)) {
        if (d.len > 0) dirs = d;
    }
    usize start = 0;
    for (usize i = 0; i <= dirs.len; i++) {
        if (i < dirs.len && dirs[i] != ':') continue;
        str dir = dirs.sub(start, i);
        start = i + 1;
        if (dir.len == 0 || dir[0] != '/') continue;
        out->clear();
        out->push_str(dir);
        out->push_str("/quasaros/dock");
        if (sys.exists(out->as_str())) return true;
    }
    out->clear();
    return false;
}

// Reads the pinned list into out: the user's, else the default. source
// gets the path read ("" when there was none). Returns the number of
// lines skipped as not IDs.
public usize load_pins(Vec<String<Heap>, Heap>& out, String<Heap>& source) {
    out->clear();
    source->clear();
    String<Heap> p = owned("");
    if (!pins_path(&mut p) || !sys.exists(p.as_str())) {
        if (!default_pins_path(&mut p)) return 0;
    }
    result<String<Heap>, fs.Error> r = fs.read_to_string(p.as_str());
    if (r is ok(t)) {
        source->push_str(p.as_str());
        return model.parse_pins(t.as_str(), out);
    }
    return 0;
}

// Writes pins as the user's pinned list: a temporary file renamed over the
// old one. 0, or -errno.
public i32 save_pins(const Vec<String<Heap>, Heap>& pins) {
    String<Heap> path = owned("");
    if (!pins_path(&mut path)) return -2;
    usize slash = 0;
    for (usize i = 0; i < path.len(); i++) if (path.as_str()[i] == '/') slash = i;
    i32 d = sys.make_dirs(path.as_str().sub(0, slash));
    if (d < 0) return d;
    String<Heap> tmp = owned(path.as_str());
    tmp.push_str(".tmp");
    String<Heap> t = model.pins_text(pins);
    auto w = fs.write_file(tmp.as_str(), t.as_str());
    if (w is err(e)) return -e.code;
    return sys.move(tmp.as_str(), path.as_str());
}

// The folder of the user's pinned list (made if missing), for watching;
// "" when it cannot be made.
public String<Heap> pins_folder() {
    String<Heap> path = owned("");
    if (!pins_path(&mut path)) return owned("");
    usize slash = 0;
    for (usize i = 0; i < path.len(); i++) if (path.as_str()[i] == '/') slash = i;
    String<Heap> dir = owned(path.as_str().sub(0, slash));
    if (sys.make_dirs(dir.as_str()) < 0) return owned("");
    return dir;
}

// The applications, as the launcher lists them. warning gets a sentence
// when Quasar's list could not be read.
public void applications(Vec<launcher.App, Heap>& out, String<Heap>& warning) {
    out->clear();
    apps_system.all(out, warning);
}

// Does what a click decided (desktop.dock.model.click). 0, or 1 with the
// reason in message. message says what was done otherwise.
public i32 perform(client.Session& s, const model.Action& a, const model.Item& it,
                   const Vec<launcher.App, Heap>& apps, String<Heap>& message) {
    message->clear();
    if (a->kind == model.START) {
        if (!it->has_app) {
            message->push_str("No application stands for these windows.");
            return 1;
        }
        return apps_system.launch(apps->at(it->app), message);
    }
    if (a->kind == model.NOTHING) {
        message->push_str(it->has_app ? "There is nothing to do." : "No application stands for these windows.");
        return 1;
    }
    if (a->window >= s->list.windows.len()) {
        message->push_str("The window is gone.");
        return 1;
    }
    usize h = s->list.windows.at(a->window)->handle;
    bool ok = true;
    if (a->kind == model.MINIMIZE) {
        ok = client.minimize(s, h, true);
    } else {
        if (a->restore) ok = client.minimize(s, h, false);
        ok = ok && client.activate(s, h);
    }
    if (!ok) {
        message->push_str("The window is gone, or the compositor offers no seat.");
        return 1;
    }
    return 0;
}

// Asks the compositor to close every window of it. Returns how many were
// asked.
public usize close_all(client.Session& s, const model.Item& it) {
    usize n = 0;
    for (usize i = 0; i < it->windows.len(); i++) {
        usize w = *it->windows.at(i);
        if (w < s->list.windows.len() && client.close(s, s->list.windows.at(w)->handle)) n++;
    }
    return n;
}
