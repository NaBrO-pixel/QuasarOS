// desktop.dock.main: quasaros-dock, the QuasarOS dock (docs/DESKTOP.md
// D7, DD-11).
//
//     quasaros-dock
//     quasaros-dock --items
//     quasaros-dock --click TARGET [--middle]
//     quasaros-dock --pins
//     quasaros-dock --pin ID
//     quasaros-dock --unpin ID
//
// Without an option it shows the dock at the bottom of the screen
// (desktop.dock.ui); started again while it runs, it does nothing.
//
// --items writes the dock's items: position, application ID ("-" when no
// application stands for the windows), app ID, flags (pinned, running,
// active, minimized), the IDs of its windows, name (tab-separated). --click does
// what a click on an item would (a middle click with --middle) and
// writes what it did: "start" and the application's ID, or "activate" or
// "minimize" and the window's line as quasaros-windows --list writes it
// (window IDs hold for one connection only); TARGET is a position, an application ID or an app
// ID. --pins writes the pinned list; --pin and --unpin change it (the
// running dock follows).
//
// Exit status: 0; 1 no such item or application, nothing to do, or a
// request failed; 2 usage; 3 no Wayland display, or the compositor does
// not offer wlr-foreign-toplevel-management; 5 the connection failed.
@mode(controlled) module desktop.dock.main;
import std.env;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.dock.model;
import desktop.dock.system;
import desktop.dock.ui;
import desktop.launcher.model as launcher;
import desktop.wayland.client;
import desktop.wayland.toplevels;

constexpr i32 FAILED = 1;
constexpr i32 USAGE = 2;
constexpr i32 UNAVAILABLE = 3;
constexpr i32 BROKEN = 5;

void usage() {
    io.println("usage: quasaros-dock");
    io.println("       quasaros-dock --items");
    io.println("       quasaros-dock --click TARGET [--middle]");
    io.println("       quasaros-dock --pins");
    io.println("       quasaros-dock --pin ID");
    io.println("       quasaros-dock --unpin ID");
    io.println("");
    io.println("QuasarOS Dock: the pinned applications and those with windows open.");
    io.println("Without an option it shows the dock at the bottom of the screen.");
    io.println("");
    io.println("  --items           one line per item: position, ID, app ID, flags,");
    io.println("                    window IDs, name");
    io.println("  --click TARGET    do what a click on the item does: start the application,");
    io.println("                    activate a window, or minimise the active one");
    io.println("  --middle          with --click: what a middle click does (start again)");
    io.println("  --pins            the pinned list, one ID per line");
    io.println("  --pin ID          pin the application with desktop file ID ID");
    io.println("  --unpin ID        remove it from the pinned list");
    io.println("  -h, --help        print this text");
    io.println("");
    io.println("TARGET is a position from --items, an application ID or an app ID.");
}

i32 bad_usage(str why) {
    io.eprintln("quasaros-dock: {}", why);
    io.eprintln("Try 'quasaros-dock --help'.");
    return USAGE;
}

Vec<String<Heap>, Heap> pins() {
    Vec<String<Heap>, Heap> p = Vec::<String<Heap>, Heap>.with(Heap.new());
    String<Heap> source = model.owned("");
    usize bad = system.load_pins(&mut p, &mut source);
    if (bad > 0) io.eprintln("quasaros-dock: warning: {} lines of {} are not application IDs; they are skipped", bad, source.as_str());
    return p;
}

Vec<launcher.App, Heap> apps() {
    Vec<launcher.App, Heap> a = Vec::<launcher.App, Heap>.with(Heap.new());
    String<Heap> warning = model.owned("");
    system.applications(&mut a, &mut warning);
    if (warning.len() > 0) io.eprintln("quasaros-dock: warning: {}", warning.as_str());
    return a;
}

i32 open(client.Session& s) {
    i32 st = client.open(s, null);
    if (st == client.NO_DISPLAY) {
        io.eprintln("quasaros-dock: no Wayland display (WAYLAND_DISPLAY)");
        return UNAVAILABLE;
    }
    if (st == client.NO_PROTOCOL) {
        io.eprintln("quasaros-dock: the compositor does not offer zwlr_foreign_toplevel_manager_v1");
        return UNAVAILABLE;
    }
    if (st != 0) {
        String<Heap> e = client.error(s);
        io.eprintln("quasaros-dock: the connection failed: {}", e.len() > 0 ? e.as_str() : "libwayland-client is not usable");
        return BROKEN;
    }
    return 0;
}

i32 items() {
    client.Session s = client.session();
    i32 st = open(&mut s);
    if (st != 0) return st;
    Vec<launcher.App, Heap> a = apps();
    Vec<String<Heap>, Heap> p = pins();
    Vec<model.Item, Heap> it = Vec::<model.Item, Heap>.with(Heap.new());
    model.build(&a, &p, &s.list, &mut it);
    for (usize i = 0; i < it.len(); i++) io.println("{}", model.line(i + 1, it.at(i), &s.list).as_str());
    client.shut(&mut s);
    return 0;
}

i32 click(str target, bool middle) {
    client.Session s = client.session();
    i32 st = open(&mut s);
    if (st != 0) return st;
    Vec<launcher.App, Heap> a = apps();
    Vec<String<Heap>, Heap> p = pins();
    Vec<model.Item, Heap> it = Vec::<model.Item, Heap>.with(Heap.new());
    model.build(&a, &p, &s.list, &mut it);
    usize k = model.find(&it, target);
    if (k >= it.len()) {
        io.eprintln("quasaros-dock: no item is {}", target);
        client.shut(&mut s);
        return FAILED;
    }
    const model.Item& item = it.at(k);
    model.Action act = middle ? model.middle_click(item) : model.click(item, &s.list);
    String<Heap> m = model.owned("");
    i32 r = system.perform(&mut s, &act, item, &a, &mut m);
    if (r == 0 && act.kind != model.START && client.sync(&mut s) != 0) {
        String<Heap> e = client.error(&s);
        io.eprintln("quasaros-dock: the connection failed: {}", e.as_str());
        client.shut(&mut s);
        return BROKEN;
    }
    client.shut(&mut s);
    if (r != 0) {
        io.eprintln("quasaros-dock: {}", m.as_str());
        return FAILED;
    }
    if (act.kind == model.START) {
        io.println("start {}", item->id.as_str());
    } else {
        io.println("{}\t{}", model.action_name(act.kind), toplevels.line(s.list.windows.at(act.window)).as_str());
    }
    return 0;
}

i32 show_pins() {
    Vec<String<Heap>, Heap> p = pins();
    for (usize i = 0; i < p.len(); i++) io.println("{}", p.at(i)->as_str());
    return 0;
}

i32 change_pin(str id, bool add) {
    if (!model.valid_pin(id)) {
        io.eprintln("quasaros-dock: not an application ID: {}", id);
        return FAILED;
    }
    Vec<String<Heap>, Heap> p = pins();
    if (add) {
        Vec<launcher.App, Heap> a = apps();
        bool found = false;
        for (usize i = 0; i < a.len(); i++) if (a.at(i)->id.as_str() == id) found = true;
        if (!found) {
            io.eprintln("quasaros-dock: no application has the ID {}", id);
            return FAILED;
        }
        if (!model.pin(&mut p, id)) {
            io.println("{} is already pinned", id);
            return 0;
        }
    } else if (!model.unpin(&mut p, id)) {
        io.eprintln("quasaros-dock: {} is not pinned", id);
        return FAILED;
    }
    i32 w = system.save_pins(&p);
    if (w != 0) {
        io.eprintln("quasaros-dock: the pinned list could not be written (error {})", -w);
        return FAILED;
    }
    io.println("{} {}", add ? "pinned" : "unpinned", id);
    return 0;
}

int main(void) {
    usize n = env.args_len();
    if (n < 2) {
        Vec<String<Heap>, Heap> args = Vec::<String<Heap>, Heap>.with(Heap.new());
        args.push(model.owned(env.arg(0).unwrap()));
        return ui.run(&args) == 0 ? 0 : FAILED;
    }
    str<'static> opt = env.arg(1).unwrap();
    if (opt == "-h" || opt == "--help") {
        if (n > 2) return bad_usage("--help takes no arguments");
        usage();
        return 0;
    }
    if (opt == "--items" || opt == "--pins") {
        if (n > 2) {
            String<Heap> m = model.owned(opt);
            m.push_str(" takes no arguments");
            return bad_usage(m.as_str());
        }
        return opt == "--items" ? items() : show_pins();
    }
    if (opt == "--click") {
        if (n < 3) return bad_usage("--click needs TARGET");
        if (n > 4) return bad_usage("too many arguments");
        bool middle = false;
        if (n == 4) {
            if (env.arg(3).unwrap() != "--middle") return bad_usage("--click TARGET takes only --middle");
            middle = true;
        }
        return click(env.arg(2).unwrap(), middle);
    }
    if (opt == "--pin" || opt == "--unpin") {
        if (n != 3) {
            String<Heap> m = model.owned(opt);
            m.push_str(" needs one ID");
            return bad_usage(m.as_str());
        }
        return change_pin(env.arg(2).unwrap(), opt == "--pin");
    }
    String<Heap> m = model.owned("unknown option: ");
    m.push_str(opt);
    return bad_usage(m.as_str());
}
