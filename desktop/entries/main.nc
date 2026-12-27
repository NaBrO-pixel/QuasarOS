// desktop.entries.main: quasar-app-entries (desktop/README.md, docs/DESKTOP.md
// milestone D1). Makes every installed .app bundle that Quasar can run
// appear in desktop launchers, as an XDG desktop entry.
//
//     quasar-app-entries [--quasar COMMAND] [--dir DIR] [--notify] [-q]
//
// The list of applications is `quasar list --tsv` (so it follows the user's
// configuration and search path). For each runnable bundle the tool writes
// DIR/quasar-<identifier>.desktop (default DIR: $XDG_DATA_HOME/applications,
// else $HOME/.local/share/applications), rewriting it only when its text
// changes, and removes the entries it wrote earlier for bundles that are
// gone. Files it did not write (no X-Quasar-Generated=true line) are never
// touched. With --notify, inside a graphical session, it announces the
// entries it added with a desktop notification (D-Bus, through busctl).
//
// Exit status: 0; 2 usage; 3 quasar could not list the applications; 4 a
// file or directory could not be read or written.
@mode(controlled) module desktop.entries.main;
import std.env;
import std.io;
import std.fs;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.entries.entry;
import desktop.common.sys;

constexpr i32 USAGE = 2;
constexpr i32 QUASAR = 3;
constexpr i32 IO = 4;

void usage() {
    io.println("usage: quasar-app-entries [--quasar COMMAND] [--dir DIR] [--notify] [-q]");
    io.println("");
    io.println("Writes a desktop entry for every installed .app bundle that Quasar can run");
    io.println("(see 'quasar list') and removes the entries of bundles that are gone.");
    io.println("");
    io.println("  --quasar COMMAND  the quasar program (default: quasar, found on PATH)");
    io.println("  --dir DIR         where the entries go (default: $XDG_DATA_HOME/applications,");
    io.println("                    else $HOME/.local/share/applications)");
    io.println("  --notify          announce added applications with a desktop notification,");
    io.println("                    when WAYLAND_DISPLAY or DISPLAY is set");
    io.println("  -q                print nothing but errors");
    io.println("  -h, --help        print this text");
}

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// command quoted for /bin/sh: in single quotes, each ' written '\''.
void push_shell_quoted(String<Heap>& out, str s) {
    out->push('\'');
    for (usize i = 0; i < s.len; i++) {
        if (s[i] == '\'') { out->push_str("'\\''"); } else { out->push(s[i]); }
    }
    out->push('\'');
}

String<Heap> join(str dir, str name) {
    String<Heap> p = owned(dir);
    if (dir.len == 0 || dir[dir.len - 1] != '/') p.push('/');
    p.push_str(name);
    return p;
}

bool starts_with(str s, str p) { return s.len >= p.len && s.sub(0, p.len) == p; }
bool ends_with(str s, str p) { return s.len >= p.len && s.sub(s.len - p.len, s.len) == p; }

i32 fail(i32 status, str what) {
    io.eprintln("quasar-app-entries: error: {}", what);
    return status;
}

// Whether a graphical session is running: outside one, a notification
// would start a notification daemon that has no screen.
bool graphical() {
    if (sys.env("WAYLAND_DISPLAY") is some(w)) { if (w.len > 0) return true; }
    if (sys.env("DISPLAY") is some(d)) { if (d.len > 0) return true; }
    return false;
}

// Sends the notice for count added applications (Desktop Notifications
// Specification, Notify) with busctl, which systemd provides. A failure
// is a warning: the entries are written. "--" ends busctl's options, so
// the expiry -1 is an argument, not an option. --auto-start=no: only a
// notification daemon that is already running gets the notice. D-Bus
// activation would start one without the session's configuration (for
// example while the session is still starting).
void announce(str[3] first, usize count) {
    String<Heap> cmd = owned("busctl --user --auto-start=no call -- org.freedesktop.Notifications /org/freedesktop/Notifications ");
    cmd.push_str("org.freedesktop.Notifications Notify 'susssasa{sv}i' Quasar 0 application-x-executable ");
    String<Heap> summary = entry.notice_summary(count);
    push_shell_quoted(&mut cmd, summary.as_str());
    cmd.push(' ');
    String<Heap> body = entry.notice_body(first, count);
    push_shell_quoted(&mut cmd, body.as_str());
    cmd.push_str(" 0 0 -1 2>&1");
    String<Heap> out = owned("");
    i32 st = sys.run(cmd.as_str(), &mut out);
    if (st < 0) {
        io.eprintln("quasar-app-entries: warning: cannot send the notification: {}", sys.describe(-st));
    } else if (st != 0) {
        io.eprintln("quasar-app-entries: warning: the notification was not sent (busctl status {}): {}", st, out.as_str());
    }
}

i32 run() {
    str<'static> quasar = "quasar";
    optional<str<'static>> dir_opt = none;
    bool quiet = false;
    bool notify = false;
    usize n = env.args_len();
    for (usize i = 1; i < n; i++) {
        str<'static> a = env.arg(i).unwrap();
        if (a == "-h" || a == "--help") { usage(); return 0; }
        if (a == "-q") { quiet = true; continue; }
        if (a == "--notify") { notify = true; continue; }
        if (a == "--quasar" || a == "--dir") {
            if (i + 1 >= n) { io.eprintln("quasar-app-entries: error: {} needs a value", a); return USAGE; }
            str<'static> v = env.arg(i + 1).unwrap();
            if (v.len == 0) { io.eprintln("quasar-app-entries: error: {} needs a value", a); return USAGE; }
            if (a == "--quasar") { quasar = v; } else { dir_opt = some(v); }
            i++;
            continue;
        }
        io.eprintln("quasar-app-entries: error: unknown argument '{}'; run 'quasar-app-entries --help'", a);
        return USAGE;
    }
    if (entry.has_control(quasar)) return fail(USAGE, "--quasar has a control character");

    // Where the entries go.
    String<Heap> dir = owned("");
    if (dir_opt is some(d)) {
        dir = owned(d);
    } else if (sys.env("XDG_DATA_HOME") is some(x)) {
        if (x[0] == '/') { dir = owned(x); dir.push_str("/applications"); }
    }
    if (dir.len() == 0) {
        if (sys.env("HOME") is some(h)) {
            if (h[0] == '/') { dir = owned(h); dir.push_str("/.local/share/applications"); }
        }
    }
    if (dir.len() == 0) return fail(USAGE, "no absolute XDG_DATA_HOME or HOME; give --dir");

    // The applications.
    String<Heap> cmd = owned("");
    push_shell_quoted(&mut cmd, quasar);
    cmd.push_str(" list --tsv");
    String<Heap> listing = owned("");
    i32 st = sys.run(cmd.as_str(), &mut listing);
    if (st < 0) {
        io.eprintln("quasar-app-entries: error: cannot run {}: {}", quasar, sys.describe(-st));
        return QUASAR;
    }
    if (st == 127) { io.eprintln("quasar-app-entries: error: cannot run {} (not found)", quasar); return QUASAR; }
    if (st != 0) { io.eprintln("quasar-app-entries: error: '{} list --tsv' failed with status {}", quasar, st); return QUASAR; }

    // The entries wanted: file name and text.
    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    Vec<String<Heap>, Heap> texts = Vec::<String<Heap>, Heap>.with(Heap.new());
    Vec<String<Heap>, Heap> labels = Vec::<String<Heap>, Heap>.with(Heap.new());
    str all = listing.as_str();
    usize pos = 0;
    while (pos < all.len) {
        usize end = pos;
        while (end < all.len && all[end] != '\n') end++;
        str line = all.sub(pos, end);
        pos = end + 1;
        if (line.len == 0) continue;
        entry.Row r = entry.empty_row();
        if (!entry.parse_row(line, &mut r)) return fail(QUASAR, "'quasar list --tsv' printed a line that is not six or seven tab-separated fields (the last a kind)");
        if (!entry.runnable(&r)) continue;
        String<Heap> id = entry.file_id(&r);
        bool dup = false;
        for (usize k = 0; k < names.len(); k++) {
            if (names.at(k)->as_str() == id.as_str()) dup = true;
        }
        if (dup) {
            io.eprintln("quasar-app-entries: warning: {} ({}) has the same desktop file ID as an earlier application; skipped", r.bundle.as_str(), id.as_str());
            continue;
        }
        texts.push(entry.render(&r, quasar));
        labels.push(owned(r.name.as_str()));
        names.push(id);
    }

    i32 md = sys.make_dirs(dir.as_str());
    if (md < 0) {
        io.eprintln("quasar-app-entries: error: cannot create {}: {}", dir.as_str(), sys.describe(-md));
        return IO;
    }
    usize added = 0;
    usize updated = 0;
    usize removed = 0;
    // The names of the applications added, for the notice (up to three).
    str[3] first = {"", "", ""};
    for (usize k = 0; k < names.len(); k++) {
        String<Heap> path = join(dir.as_str(), names.at(k)->as_str());
        str want = texts.at(k)->as_str();
        bool exists = false;
        result<String<Heap>, fs.Error> old = fs.read_to_string(path.as_str());
        auto ro = old.as_ref();
        if (ro is ok(t)) {
            if (t->as_str() == want) continue;
            exists = true;
        }
        if (ro is err(e)) {
            if (!e->is_not_found()) {
                io.eprintln("quasar-app-entries: error: cannot read {}: {}", path.as_str(), sys.describe(e->code));
                return IO;
            }
        }
        // Write a temporary file next to it, then rename: a launcher never
        // sees half an entry.
        String<Heap> tmp = join(dir.as_str(), ".");
        tmp.push_str(names.at(k)->as_str());
        tmp.push_str(".tmp");
        auto w = fs.write_file(tmp.as_str(), want);
        if (w is err(e)) {
            io.eprintln("quasar-app-entries: error: cannot write {}: {}", tmp.as_str(), sys.describe(e.code));
            return IO;
        }
        i32 mv = sys.move(tmp.as_str(), path.as_str());
        if (mv < 0) {
            io.eprintln("quasar-app-entries: error: cannot rename {}: {}", tmp.as_str(), sys.describe(-mv));
            return IO;
        }
        if (exists) {
            updated++;
        } else {
            if (added < 3) first[added] = labels.at(k)->as_str();
            added++;
        }
        if (!quiet) io.println("{} {}", exists ? "updated" : "added", names.at(k)->as_str());
    }

    // Entries this tool wrote for bundles that are gone.
    Vec<String<Heap>, Heap> present = Vec::<String<Heap>, Heap>.with(Heap.new());
    i32 ls = sys.names(dir.as_str(), &mut present);
    if (ls < 0) {
        io.eprintln("quasar-app-entries: error: cannot list {}: {}", dir.as_str(), sys.describe(-ls));
        return IO;
    }
    for (usize i = 0; i < present.len(); i++) {
        str f = present.at(i)->as_str();
        if (!starts_with(f, "quasar-") || !ends_with(f, ".desktop")) continue;
        bool wanted = false;
        for (usize k = 0; k < names.len(); k++) {
            if (names.at(k)->as_str() == f) wanted = true;
        }
        if (wanted) continue;
        String<Heap> path = join(dir.as_str(), f);
        result<String<Heap>, fs.Error> old = fs.read_to_string(path.as_str());
        auto ro = old.as_ref();
        if (ro is ok(t)) {
            if (!entry.generated(t->as_str())) continue;
            auto rm = fs.remove(path.as_str());
            if (rm is err(e)) {
                io.eprintln("quasar-app-entries: error: cannot remove {}: {}", path.as_str(), sys.describe(e.code));
                return IO;
            }
            removed++;
            if (!quiet) io.println("removed {}", f);
        }
    }
    if (notify && added > 0 && graphical()) announce(first, added);
    if (!quiet) {
        io.println("{} application{} in {} ({} added, {} updated, {} removed)", names.len(), names.len() == 1 ? "" : "s",
                   dir.as_str(), added, updated, removed);
    }
    return 0;
}

int main(void) {
    return run();
}
