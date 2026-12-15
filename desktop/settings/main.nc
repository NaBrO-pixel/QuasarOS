// desktop.settings.main: quasaros-settings, the QuasarOS settings
// application (docs/DESKTOP.md D4, DD-9).
//
//     quasaros-settings [--page PAGE]
//     quasaros-settings --print PAGE
//     quasaros-settings --apply-displays
//     quasaros-settings --set-display OUTPUT WIDTHxHEIGHT SCALE
//
// Without --print, --apply-displays or --set-display it opens the window
// (GTK 4), on PAGE when it is given. A second start while the window is
// open shows the running window instead, on PAGE when it is given.
// --print writes what PAGE shows as text and opens no window.
// --apply-displays applies the saved display choices (the login unit runs
// it). --set-display applies one choice now and saves it, as the Display
// page's Apply button does.
//
// Pages: appearance, display, network, sound, applications, about.
//
// Exit status: 0; 1 the window could not be opened, or (--apply-displays)
// a saved choice could not be applied; 2 usage; 3 the page's source (nmcli,
// wpctl, wlr-randr, quasar) did not answer; 4 the display choices could
// not be saved.
@mode(controlled) module desktop.settings.main;
import std.env;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.settings.model;
import desktop.settings.system;
import desktop.settings.ui;
import desktop.entries.entry;

constexpr i32 FAILED = 1;
constexpr i32 USAGE = 2;
constexpr i32 SOURCE = 3;
constexpr i32 IO = 4;

void usage() {
    io.println("usage: quasaros-settings [--page PAGE]");
    io.println("       quasaros-settings --print PAGE");
    io.println("       quasaros-settings --apply-displays");
    io.println("       quasaros-settings --set-display OUTPUT WIDTHxHEIGHT SCALE");
    io.println("");
    io.println("The QuasarOS settings: appearance, displays, network, sound, applications");
    io.println("and information about the system.");
    io.println("");
    io.println("  --page PAGE       open the window on PAGE");
    io.println("  --print PAGE      write what PAGE shows as text; open no window");
    io.println("  --apply-displays  apply the saved display choices");
    io.println("  --set-display OUTPUT WIDTHxHEIGHT SCALE");
    io.println("                    apply a display mode and scale now and save them");
    io.println("  -h, --help        print this text");
    io.println("");
    io.println("Pages: appearance, display, network, sound, applications, about.");
}

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

str<'static> yes_no(bool b) { return b ? "yes" : "no"; }

i32 print_appearance() {
    String<Heap> t = owned("");
    i32 st = system.theme(&mut t);
    if (t.len() == 0) {
        io.eprintln("quasaros-settings: error: quasaros-theme did not report the appearance (status {})", st);
        return SOURCE;
    }
    io.println("appearance: {}", t.as_str());
    return 0;
}

i32 print_display() {
    Vec<model.Output, Heap> outs = Vec::<model.Output, Heap>.with(Heap.new());
    i32 st = system.outputs(&mut outs);
    if (st != 0) {
        io.eprintln("quasaros-settings: error: wlr-randr failed (status {}); display settings need a Wayland session", st);
        return SOURCE;
    }
    Vec<model.DisplayChoice, Heap> saved = Vec::<model.DisplayChoice, Heap>.with(Heap.new());
    usize bad = 0;
    system.choices(&mut saved, &mut bad);
    for (usize i = 0; i < outs.len(); i++) {
        const model.Output& o = outs.at(i);
        io.println("output: {}", o->name.as_str());
        if (o->description.len() > 0) io.println("  description: {}", o->description.as_str());
        io.println("  enabled: {}", yes_no(o->enabled));
        Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
        usize cur = model.mode_names(o, &mut names);
        for (usize m = 0; m < names.len(); m++) {
            io.println("  mode: {}{}", names.at(m)->as_str(), m == cur ? " (current)" : "");
        }
        io.println("  scale: {}", model.scale_choice(model.scale_index(o->scale.as_str())));
        for (usize c = 0; c < saved.len(); c++) {
            const model.DisplayChoice& d = saved.at(c);
            if (d->output.as_str() == o->name.as_str()) {
                io.println("  saved: {} {}", model.mode_name(d->width, d->height).as_str(), d->scale.as_str());
            }
        }
    }
    if (bad > 0) io.eprintln("quasaros-settings: warning: {} invalid line(s) in the saved display choices", bad);
    return 0;
}

i32 print_network() {
    system.Network n = system.empty_network();
    system.network(&mut n);
    if (!n.available) {
        io.eprintln("quasaros-settings: error: nmcli did not answer; is NetworkManager running?");
        return SOURCE;
    }
    io.println("networking: {}", n.enabled ? "enabled" : "disabled");
    for (usize i = 0; i < n.devices.len(); i++) {
        const model.Device& d = n.devices.at(i);
        io.println("device: {}", d->name.as_str());
        io.println("  type: {}", model.kind_label(d->kind.as_str()));
        io.println("  state: {}", model.state_label(d->state.as_str()));
        if (d->connection.len() > 0) io.println("  connection: {}", d->connection.as_str());
        if (n.addresses.at(i)->len() > 0) io.println("  address: {}", n.addresses.at(i)->as_str());
    }
    for (usize i = 0; i < n.connections.len(); i++) {
        const model.Connection& c = n.connections.at(i);
        io.println("connection: {}", c->name.as_str());
        io.println("  type: {}", model.kind_label(c->kind.as_str()));
        if (c->device.len() > 0) {
            io.println("  active on: {}", c->device.as_str());
        } else {
            io.println("  active on: none");
        }
    }
    return 0;
}

i32 print_sound() {
    system.Sound s = system.empty_sound();
    system.sound(&mut s);
    if (!s.available) {
        io.eprintln("quasaros-settings: error: wpctl did not answer; is PipeWire running?");
        return SOURCE;
    }
    for (usize i = 0; i < s.sinks.len(); i++) {
        const model.Sink& k = s.sinks.at(i);
        io.println("output: {}{}", k->name.as_str(), k->is_default ? " (default)" : "");
    }
    if (s.has_default) {
        io.println("volume: {}%", s.volume);
        io.println("muted: {}", yes_no(s.muted));
    } else {
        io.println("volume: none (no default output)");
    }
    return 0;
}

i32 print_applications() {
    Vec<entry.Row, Heap> rows = Vec::<entry.Row, Heap>.with(Heap.new());
    i32 st = system.applications(&mut rows);
    if (st != 0) {
        io.eprintln("quasaros-settings: error: 'quasar list --tsv' failed (status {})", st);
        return SOURCE;
    }
    for (usize i = 0; i < rows.len(); i++) {
        const entry.Row& r = rows.at(i);
        io.println("application: {}", r->name.as_str());
        io.println("  identifier: {}", r->id.as_str());
        if (r->version.len() > 0) io.println("  version: {}", r->version.as_str());
        io.println("  status: {}", r->status.as_str());
    }
    if (rows.len() == 0) io.println("applications: none");
    return 0;
}

void about_line(str key, str value) { io.println("{}: {}", key, value.len > 0 ? value : "unknown"); }

i32 print_about() {
    system.About a = system.about();
    about_line("system", a.system.as_str());
    about_line("desktop", a.desktop.as_str());
    about_line("quasar", a.quasar.as_str());
    about_line("kernel", a.kernel.as_str());
    about_line("processor", a.processor.as_str());
    about_line("memory", a.memory.as_str());
    return 0;
}

i32 print_page(str page) {
    if (page == "appearance") return print_appearance();
    if (page == "display") return print_display();
    if (page == "network") return print_network();
    if (page == "sound") return print_sound();
    if (page == "applications") return print_applications();
    return print_about();
}

// Applies every saved choice whose output and mode exist.
i32 apply_displays() {
    Vec<model.DisplayChoice, Heap> saved = Vec::<model.DisplayChoice, Heap>.with(Heap.new());
    usize bad = 0;
    system.choices(&mut saved, &mut bad);
    if (bad > 0) io.eprintln("quasaros-settings: warning: {} invalid line(s) in the saved display choices", bad);
    if (saved.len() == 0) return 0;
    Vec<model.Output, Heap> outs = Vec::<model.Output, Heap>.with(Heap.new());
    i32 st = system.outputs(&mut outs);
    if (st != 0) {
        io.eprintln("quasaros-settings: error: wlr-randr failed (status {})", st);
        return SOURCE;
    }
    i32 result = 0;
    for (usize i = 0; i < saved.len(); i++) {
        const model.DisplayChoice& c = saved.at(i);
        bool found = false;
        for (usize j = 0; j < outs.len(); j++) {
            const model.Output& o = outs.at(j);
            if (o->name.as_str() != c->output.as_str()) continue;
            found = true;
            if (!model.has_mode(o, c->width, c->height)) {
                io.eprintln("quasaros-settings: warning: {} has no mode {}; skipped", c->output.as_str(),
                            model.mode_name(c->width, c->height).as_str());
                result = FAILED;
            } else {
                String<Heap> msg = owned("");
                i32 a = system.apply_display(c->output.as_str(), c->width, c->height, c->scale.as_str(), &mut msg);
                if (a != 0) {
                    io.eprintln("quasaros-settings: error: wlr-randr could not apply {} to {} (status {}): {}",
                                model.mode_name(c->width, c->height).as_str(), c->output.as_str(), a, msg.as_str());
                    result = FAILED;
                }
            }
        }
        // A display that is not connected now keeps its choice for later.
        if (!found) io.eprintln("quasaros-settings: note: {} is not connected; its choice is kept", c->output.as_str());
    }
    return result;
}

i32 set_display(str output, str mode, str scale) {
    String<Heap> line = owned(output);
    line.push(' ');
    line.push_str(mode);
    line.push(' ');
    line.push_str(scale);
    model.DisplayChoice c = model.DisplayChoice{.output = owned(""), .width = 0, .height = 0, .scale = owned("")};
    if (!model.parse_choice(line.as_str(), &mut c)) {
        io.eprintln("quasaros-settings: error: not a valid choice: '{}' (scales: 1, 1.25, 1.5, 1.75, 2)", line.as_str());
        return USAGE;
    }
    Vec<model.Output, Heap> outs = Vec::<model.Output, Heap>.with(Heap.new());
    i32 st = system.outputs(&mut outs);
    if (st != 0) {
        io.eprintln("quasaros-settings: error: wlr-randr failed (status {})", st);
        return SOURCE;
    }
    bool ok = false;
    for (usize j = 0; j < outs.len(); j++) {
        if (outs.at(j)->name.as_str() == c.output.as_str()) ok = model.has_mode(outs.at(j), c.width, c.height);
    }
    if (!ok) {
        io.eprintln("quasaros-settings: error: no output {} with mode {}", c.output.as_str(),
                    model.mode_name(c.width, c.height).as_str());
        return FAILED;
    }
    String<Heap> msg = owned("");
    i32 a = system.apply_display(c.output.as_str(), c.width, c.height, c.scale.as_str(), &mut msg);
    if (a != 0) {
        io.eprintln("quasaros-settings: error: wlr-randr could not apply the choice (status {}): {}", a, msg.as_str());
        return FAILED;
    }
    i32 sv = system.save_display(c.output.as_str(), c.width, c.height, c.scale.as_str());
    if (sv != 0) {
        io.eprintln("quasaros-settings: error: the choice was applied but could not be saved (error {})", -sv);
        return IO;
    }
    return 0;
}

i32 run() {
    usize n = env.args_len();
    optional<str<'static>> page = none;
    optional<str<'static>> print = none;
    bool apply = false;
    bool set = false;
    Vec<String<Heap>, Heap> set_args = Vec::<String<Heap>, Heap>.with(Heap.new());
    for (usize i = 1; i < n; i++) {
        str<'static> a = env.arg(i).unwrap();
        if (a == "-h" || a == "--help") { usage(); return 0; }
        if (a == "--apply-displays") { apply = true; continue; }
        if (a == "--page" || a == "--print") {
            if (i + 1 >= n) {
                io.eprintln("quasaros-settings: error: {} needs a page", a);
                return USAGE;
            }
            str<'static> v = env.arg(i + 1).unwrap();
            i++;
            if (!ui.is_page(v)) {
                io.eprintln("quasaros-settings: error: unknown page '{}' (appearance, display, network, sound, applications, about)", v);
                return USAGE;
            }
            if (a == "--page") { page = some(v); } else { print = some(v); }
            continue;
        }
        if (a == "--set-display") {
            if (i + 3 >= n) {
                io.eprintln("quasaros-settings: error: --set-display needs OUTPUT WIDTHxHEIGHT SCALE");
                return USAGE;
            }
            for (usize k = 1; k <= 3; k++) set_args.push(owned(env.arg(i + k).unwrap()));
            i += 3;
            set = true;
            continue;
        }
        io.eprintln("quasaros-settings: error: unknown argument '{}'; run 'quasaros-settings --help'", a);
        return USAGE;
    }
    u32 modes = (page.is_some() ? 1 : 0) + (print.is_some() ? 1 : 0) + (apply ? 1 : 0) + (set ? 1 : 0);
    if (modes > 1) {
        io.eprintln("quasaros-settings: error: --page, --print, --apply-displays and --set-display exclude each other");
        return USAGE;
    }
    if (print is some(p)) return print_page(p);
    if (apply) return apply_displays();
    if (set) return set_display(set_args.at(0)->as_str(), set_args.at(1)->as_str(), set_args.at(2)->as_str());

    Vec<String<Heap>, Heap> args = Vec::<String<Heap>, Heap>.with(Heap.new());
    args.push(owned("quasaros-settings"));
    if (page is some(p)) {
        args.push(owned("--page"));
        args.push(owned(p));
    }
    return ui.run(&args);
}

int main(void) {
    return run();
}
