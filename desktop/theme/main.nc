// desktop.theme.main: quasaros-theme, the switch between the QuasarOS dark
// and light appearance (docs/DESKTOP.md D2, DD-6).
//
//     quasaros-theme [--data DIR] [--no-reload] [-q] [dark|light|toggle|--ensure]
//
// Without an argument it prints the active variant. With one it points the
// user's link at that variant and, inside a running session, makes the
// session reread it: labwc --reconfigure, and a restart of the panel,
// notification, wallpaper and dock user units. --ensure creates the link
// with the default variant when it is missing or broken, and changes
// nothing else.
//
// Exit status: 0; 2 usage; 4 the link could not be read or written; 5 the
// variant is not installed; 6 the link exists but is not a symbolic link.
@mode(controlled) module desktop.theme.main;
import std.env;
import std.io;
import std.fs;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.theme.theme;
import desktop.common.sys;

constexpr i32 USAGE = 2;
constexpr i32 IO = 4;
constexpr i32 MISSING = 5;
constexpr i32 NOT_LINK = 6;

void usage() {
    io.println("usage: quasaros-theme [--data DIR] [--no-reload] [-q] [dark|light|toggle|--ensure]");
    io.println("");
    io.println("Prints the active QuasarOS appearance, or switches it to dark or light and");
    io.println("makes the running session use it.");
    io.println("");
    io.println("  dark, light       use that variant");
    io.println("  toggle            use the other variant");
    io.println("  --ensure          choose the default (dark) if no valid choice exists");
    io.println("  --data DIR        the installed data (default: <prefix>/share/quasaros)");
    io.println("  --no-reload       do not ask the running session to reread it");
    io.println("  -q                print nothing but errors");
    io.println("  -h, --help        print this text");
}

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

str env_or_empty(str name) {
    if (sys.env(name) is some(v)) return v;
    return "";
}

// Whether path is a directory that can be listed (a link to one counts).
bool dir_exists(str path) {
    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    return sys.names(path, &mut names) == 0;
}

// Runs command; a failure is a warning (the choice is already saved).
void reload(str command, bool quiet) {
    String<Heap> out = owned("");
    String<Heap> full = owned(command);
    full.push_str(" 2>&1");
    i32 st = sys.run(full.as_str(), &mut out);
    if (st != 0) {
        io.eprintln("quasaros-theme: warning: '{}' failed (status {}): {}", command, st, out.as_str());
    } else if (!quiet && out.len() > 0) {
        io.print("{}", out.as_str());
    }
}

i32 run() {
    optional<str<'static>> data_opt = none;
    optional<str<'static>> want = none;
    bool ensure = false;
    bool no_reload = false;
    bool quiet = false;
    usize n = env.args_len();
    for (usize i = 1; i < n; i++) {
        str<'static> a = env.arg(i).unwrap();
        if (a == "-h" || a == "--help") { usage(); return 0; }
        if (a == "-q") { quiet = true; continue; }
        if (a == "--no-reload") { no_reload = true; continue; }
        if (a == "--ensure") { ensure = true; continue; }
        if (a == "--data") {
            if (i + 1 >= n || env.arg(i + 1).unwrap().len == 0) {
                io.eprintln("quasaros-theme: error: --data needs a value");
                return USAGE;
            }
            data_opt = some(env.arg(i + 1).unwrap());
            i++;
            continue;
        }
        if (a.len > 0 && a[0] == '-') {
            io.eprintln("quasaros-theme: error: unknown option '{}'; run 'quasaros-theme --help'", a);
            return USAGE;
        }
        if (want.is_some()) {
            io.eprintln("quasaros-theme: error: more than one variant given");
            return USAGE;
        }
        if (!theme.is_variant(a) && a != "toggle") {
            io.eprintln("quasaros-theme: error: unknown variant '{}' (dark, light or toggle)", a);
            return USAGE;
        }
        want = some(a);
    }
    if (ensure && want.is_some()) {
        io.eprintln("quasaros-theme: error: --ensure takes no variant");
        return USAGE;
    }

    // Where the data and the link are.
    String<Heap> data = owned("");
    if (data_opt is some(d)) {
        data = owned(d);
    } else {
        String<Heap> exe = owned("");
        if (sys.link_target("/proc/self/exe", &mut exe) != 0 || !theme.data_from_exe(exe.as_str(), &mut data)) {
            io.eprintln("quasaros-theme: error: cannot find the installed data; give --data");
            return MISSING;
        }
    }
    String<Heap> state = owned("");
    if (!theme.state_dir(env_or_empty("XDG_STATE_HOME"), env_or_empty("HOME"), &mut state)) {
        io.eprintln("quasaros-theme: error: no absolute XDG_STATE_HOME or HOME");
        return USAGE;
    }
    String<Heap> link = theme.link_path(state.as_str());

    // The current choice.
    String<Heap> target = owned("");
    i32 lt = sys.link_target(link.as_str(), &mut target);
    str current = "";
    bool valid = false;
    if (lt == 0) {
        current = theme.variant_of(target.as_str(), data.as_str());
        valid = current.len > 0 && dir_exists(target.as_str());
    } else if (lt == -22) {
        io.eprintln("quasaros-theme: error: {} exists and is not a symbolic link; move it away first", link.as_str());
        return NOT_LINK;
    } else if (lt != -2) {
        io.eprintln("quasaros-theme: error: cannot read {}: {}", link.as_str(), sys.describe(-lt));
        return IO;
    }

    str chosen = "";
    if (want is some(w)) {
        chosen = w == "toggle" ? theme.other(valid ? current : theme.default_variant()) : w;
    } else if (ensure) {
        if (valid) {
            if (!quiet) io.println("{}", current);
            return 0;
        }
        chosen = theme.default_variant();
    } else {
        if (lt == -2) {
            io.println("{} (default; not chosen yet)", theme.default_variant());
        } else if (valid) {
            io.println("{}", current);
        } else {
            io.println("custom ({})", target.as_str());
        }
        return 0;
    }

    String<Heap> dir = theme.variant_dir(data.as_str(), chosen);
    if (!dir_exists(dir.as_str())) {
        io.eprintln("quasaros-theme: error: {} is not installed ({} is missing)", chosen, dir.as_str());
        return MISSING;
    }
    if (!(valid && current == chosen)) {
        // A new link next to the old one, renamed over it.
        String<Heap> parent = owned(state.as_str());
        parent.push_str("/quasaros");
        i32 md = sys.make_dirs(parent.as_str());
        if (md < 0) {
            io.eprintln("quasaros-theme: error: cannot create {}: {}", parent.as_str(), sys.describe(-md));
            return IO;
        }
        String<Heap> tmp = owned(link.as_str());
        tmp.push_str(".new");
        auto gone = fs.remove(tmp.as_str());
        i32 ml = sys.make_link(dir.as_str(), tmp.as_str());
        if (ml < 0) {
            io.eprintln("quasaros-theme: error: cannot create {}: {}", tmp.as_str(), sys.describe(-ml));
            return IO;
        }
        i32 mv = sys.move(tmp.as_str(), link.as_str());
        if (mv < 0) {
            io.eprintln("quasaros-theme: error: cannot replace {}: {}", link.as_str(), sys.describe(-mv));
            return IO;
        }
    }
    if (!quiet) io.println("{}", chosen);
    if (ensure || no_reload) return 0;

    // The running session, if any, rereads its configuration.
    if (sys.env("LABWC_PID").is_some()) reload("labwc --reconfigure", quiet);
    if (sys.env("XDG_RUNTIME_DIR").is_some()) {
        reload("systemctl --user try-restart quasaros-panel.service quasaros-notifications.service quasaros-wallpaper.service quasaros-dock.service", quiet);
    }
    return 0;
}

int main(void) {
    return run();
}
