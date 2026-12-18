// desktop.launcher.main: quasaros-launcher, the QuasarOS application
// launcher (docs/DESKTOP.md D6, DD-11).
//
//     quasaros-launcher
//     quasaros-launcher --list
//     quasaros-launcher --search WORD...
//     quasaros-launcher --launch ID
//
// --list writes every application the launcher offers, in the order of an
// empty search; --search writes those matching all WORDs, best first.
// Each line: ID, name, "native" or "macos", "runs" or why it cannot,
// times started from the launcher (tab-separated). --launch starts the
// application with that ID and counts the start.
//
// Without an option it opens the launcher window (desktop.launcher.ui);
// started again while the window is open, it closes the window.
//
// Exit status: 0; 1 the window could not be opened, the application could
// not be started, or no application has that ID; 2 usage.
@mode(controlled) module desktop.launcher.main;
import std.env;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.launcher.model;
import desktop.launcher.system;
import desktop.launcher.ui;

constexpr i32 FAILED = 1;
constexpr i32 USAGE = 2;

void usage() {
    io.println("usage: quasaros-launcher");
    io.println("       quasaros-launcher --list");
    io.println("       quasaros-launcher --search WORD...");
    io.println("       quasaros-launcher --launch ID");
    io.println("");
    io.println("The applications QuasarOS Launcher offers: desktop entries, and the macOS");
    io.println("applications Quasar finds, with whether Quasar can run them.");
    io.println("");
    io.println("Without an option it opens the launcher window, or closes it when it is open.");
    io.println("");
    io.println("  --list            every application, in the launcher's order");
    io.println("  --search WORD...  the applications matching every WORD, best first");
    io.println("  --launch ID       start the application with ID and count the start");
    io.println("  -h, --help        print this text");
    io.println("");
    io.println("Each line: ID, name, native or macos, runs or the reason it cannot, starts.");
}

i32 bad_usage(str why) {
    io.eprintln("quasaros-launcher: {}", why);
    io.eprintln("Try 'quasaros-launcher --help'.");
    return USAGE;
}

Vec<model.App, Heap> load() {
    Vec<model.App, Heap> apps = Vec::<model.App, Heap>.with(Heap.new());
    String<Heap> warning = model.owned("");
    system.all(&mut apps, &mut warning);
    if (warning.len() > 0) io.eprintln("quasaros-launcher: warning: {}", warning.as_str());
    return apps;
}

i32 show(str query) {
    Vec<model.App, Heap> apps = load();
    Vec<usize, Heap> order = Vec::<usize, Heap>.with(Heap.new());
    model.rank(&apps, query, &mut order);
    for (usize i = 0; i < order.len(); i++) {
        const model.App& a = apps.at(*order.at(i));
        String<Heap> why = model.reason(a);
        io.println("{}\t{}\t{}\t{}\t{}", a->id.as_str(), a->name.as_str(), model.macos(a) ? "macos" : "native",
                   model.runnable(a) ? "runs" : why.as_str(), a->uses);
    }
    return 0;
}

i32 launch(str id) {
    Vec<model.App, Heap> apps = load();
    for (usize i = 0; i < apps.len(); i++) {
        const model.App& a = apps.at(i);
        if (a->id.as_str() != id) continue;
        String<Heap> m = model.owned("");
        if (system.launch(a, &mut m) != 0) {
            io.eprintln("quasaros-launcher: {}", m.as_str());
            return FAILED;
        }
        i32 c = system.count_use(id);
        if (c != 0) io.eprintln("quasaros-launcher: warning: the start was not counted (error {})", -c);
        io.println("{}", m.as_str());
        return 0;
    }
    io.eprintln("quasaros-launcher: no application has the ID {}", id);
    return FAILED;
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
    if (opt == "--list") {
        if (n > 2) return bad_usage("--list takes no arguments");
        return show("");
    }
    if (opt == "--search") {
        if (n < 3) return bad_usage("--search needs WORD...");
        String<Heap> q = model.owned("");
        for (usize i = 2; i < n; i++) {
            if (i > 2) q.push(' ');
            q.push_str(env.arg(i).unwrap());
        }
        return show(q.as_str());
    }
    if (opt == "--launch") {
        if (n != 3) return bad_usage("--launch needs one ID");
        return launch(env.arg(2).unwrap());
    }
    String<Heap> m = model.owned("unknown option: ");
    m.push_str(opt);
    return bad_usage(m.as_str());
}
