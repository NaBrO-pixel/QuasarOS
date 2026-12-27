// desktop.settings.system: how QuasarOS Settings reads and changes the
// system (docs/DESKTOP.md DD-9). It runs Debian's own tools and reads
// their state files; desktop.settings.model parses what they print.
//
// Reading is synchronous: each command returns at once. Changes that can
// take a while (a network connection going up) are started in the
// background, and the window reads the state again afterwards.
@mode(controlled) module desktop.settings.system;
import core.fmt;
import std.fs;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.settings.model;
import desktop.entries.entry;

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// Runs command with its standard error discarded, replacing out with its
// standard output. Returns its exit status (127 when the program is not
// installed, as sh reports it), or -errno.
public i32 capture(str command, String<Heap>& out) {
    out->clear();
    String<Heap> c = owned(command);
    c.push_str(" 2>/dev/null");
    return sys.run(c.as_str(), out);
}

// Runs command for its effect; its output is discarded.
public i32 call(str command) {
    String<Heap> out = owned("");
    String<Heap> c = owned(command);
    c.push_str(" >/dev/null 2>&1");
    return sys.run(c.as_str(), &mut out);
}

// Starts command in the background, detached from Settings: it keeps
// running when the window closes.
public i32 spawn(str command) {
    String<Heap> out = owned("");
    String<Heap> c = owned("setsid -f ");
    c.push_str(command);
    c.push_str(" >/dev/null 2>&1 </dev/null");
    return sys.run(c.as_str(), &mut out);
}

// The contents of path, or false.
public bool read_file(str path, String<Heap>& out) {
    out->clear();
    result<String<Heap>, fs.Error> r = fs.read_to_string(path);
    if (r is ok(t)) {
        out->push_str(t.as_str());
        return true;
    }
    return false;
}

// ---- Appearance --------------------------------------------------------------

// The active appearance as quasaros-theme prints it ("dark" or "light"),
// or "".
public i32 theme(String<Heap>& out) {
    String<Heap> t = owned("");
    i32 st = capture("quasaros-theme", &mut t);
    out->clear();
    str v = model.trim(t.as_str());
    if (st == 0 && (v == "dark" || v == "light")) out->push_str(v);
    return st;
}

public i32 set_theme(str variant) {
    String<Heap> c = owned("quasaros-theme -q ");
    model.push_shell_quoted(&mut c, variant);
    return call(c.as_str());
}

// ---- Network -----------------------------------------------------------------

public struct Network {
    public bool available;   // nmcli answered
    public bool enabled;
    public Vec<model.Device, Heap> devices;
    public Vec<model.Connection, Heap> connections;
    public Vec<String<Heap>, Heap> addresses; // one per device, "" when none
}

public Network empty_network() {
    return Network{.available = false, .enabled = false,
                   .devices = Vec::<model.Device, Heap>.with(Heap.new()),
                   .connections = Vec::<model.Connection, Heap>.with(Heap.new()),
                   .addresses = Vec::<String<Heap>, Heap>.with(Heap.new())};
}

public void network(Network& n) {
    String<Heap> t = owned("");
    n->available = capture("nmcli -t networking", &mut t) == 0;
    n->devices.clear();
    n->connections.clear();
    n->addresses.clear();
    if (!n->available) return;
    n->enabled = model.networking_enabled(t.as_str());
    if (capture("nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device", &mut t) == 0) model.parse_devices(t.as_str(), &mut n->devices);
    if (capture("nmcli -t -f NAME,UUID,TYPE,DEVICE connection show", &mut t) == 0) model.parse_connections(t.as_str(), &mut n->connections);
    for (usize i = 0; i < n->devices.len(); i++) {
        String<Heap> c = owned("nmcli -t -f IP4.ADDRESS device show ");
        model.push_shell_quoted(&mut c, n->devices.at(i)->name.as_str());
        String<Heap> a = owned("");
        if (capture(c.as_str(), &mut t) == 0) a.push_str(model.first_ip4(t.as_str()));
        n->addresses.push(a);
    }
}

public i32 set_networking(bool on) { return call(on ? "nmcli networking on" : "nmcli networking off"); }

// Starts bringing connection uuid up or down; the window reads the state
// again later.
public i32 connection(str uuid, bool up) {
    String<Heap> c = owned(up ? "nmcli connection up uuid " : "nmcli connection down uuid ");
    model.push_shell_quoted(&mut c, uuid);
    return spawn(c.as_str());
}

// The network settings for everything Settings does not offer (nmtui).
public i32 advanced_network() {
    return spawn("foot --title Network --app-id quasaros-network -o locked-title=yes nmtui");
}

// ---- Sound -------------------------------------------------------------------

public struct Sound {
    public bool available;   // wpctl answered
    public Vec<model.Sink, Heap> sinks;
    public u32 volume;       // of the default output, in percent
    public bool muted;
    public bool has_default;
}

public Sound empty_sound() {
    return Sound{.available = false, .sinks = Vec::<model.Sink, Heap>.with(Heap.new()), .volume = 0, .muted = false,
                 .has_default = false};
}

public void sound(Sound& s) {
    String<Heap> t = owned("");
    s->sinks.clear();
    s->available = capture("wpctl status", &mut t) == 0;
    if (!s->available) return;
    model.parse_sinks(t.as_str(), &mut s->sinks);
    s->has_default = capture("wpctl get-volume @DEFAULT_AUDIO_SINK@", &mut t) == 0 &&
                     model.parse_get_volume(t.as_str(), &mut s->volume, &mut s->muted);
}

public i32 set_volume(u32 percent) {
    String<Heap> c = owned("wpctl set-volume @DEFAULT_AUDIO_SINK@ ");
    c.push_str(model.volume_arg(percent).as_str());
    return call(c.as_str());
}

public i32 set_mute(bool on) { return call(on ? "wpctl set-mute @DEFAULT_AUDIO_SINK@ 1" : "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0"); }

public i32 set_default_sink(u32 id) {
    String<Heap> c = owned("");
    fmt.write_to(&mut c, "wpctl set-default {}", id);
    return call(c.as_str());
}

public i32 advanced_sound() {
    return spawn("foot --title Sound --app-id quasaros-sound -o locked-title=yes pulsemixer");
}

// ---- Display -----------------------------------------------------------------

public i32 outputs(Vec<model.Output, Heap>& out) {
    String<Heap> t = owned("");
    out->clear();
    i32 st = capture("wlr-randr", &mut t);
    if (st == 0) model.parse_outputs(t.as_str(), out);
    return st;
}

// ~/.config/quasaros/displays ($XDG_CONFIG_HOME when it is absolute);
// false when neither it nor HOME gives an absolute path.
public bool displays_path(String<Heap>& out) {
    out->clear();
    if (sys.env("XDG_CONFIG_HOME") is some(x)) {
        if (x[0] == '/') {
            out->push_str(x);
            out->push_str("/quasaros/displays");
            return true;
        }
    }
    if (sys.env("HOME") is some(h)) {
        if (h[0] == '/') {
            out->push_str(h);
            out->push_str("/.config/quasaros/displays");
            return true;
        }
    }
    return false;
}

// The saved choices; a missing file gives none. bad counts invalid lines.
public void choices(Vec<model.DisplayChoice, Heap>& out, usize& bad) {
    String<Heap> path = owned("");
    String<Heap> text = owned("");
    out->clear();
    *bad = 0;
    if (!displays_path(&mut path)) return;
    if (!read_file(path.as_str(), &mut text)) return;
    model.parse_choices(text.as_str(), out, bad);
}

// Applies a mode and scale to output now; message gets wlr-randr's
// error message when it fails. The compositor cancels a change when the
// outputs changed after wlr-randr read them (another change just made, or
// the session still starting); wlr-randr then asks to try again, which
// this does, up to three times, a second apart.
public i32 apply_display(str output, u32 w, u32 h, str scale, String<Heap>& message) {
    String<Heap> c = model.apply_command(output, w, h, scale);
    c.push_str(" 2>&1");
    i32 st = 0;
    for (u32 attempt = 0; attempt < 3; attempt++) {
        if (attempt > 0) call("sleep 1");
        message->clear();
        st = sys.run(c.as_str(), message);
        if (st == 0 || !model.randr_cancelled(message->as_str())) break;
    }
    String<Heap> t = owned(model.trim(message->as_str()));
    message->clear();
    message->push_str(t.as_str());
    return st;
}

// Saves output's choice (replacing an earlier one), writing a temporary
// file and renaming it over the old one. 0, or -errno.
public i32 save_display(str output, u32 w, u32 h, str scale) {
    Vec<model.DisplayChoice, Heap> list = Vec::<model.DisplayChoice, Heap>.with(Heap.new());
    usize bad = 0;
    choices(&mut list, &mut bad);
    model.set_choice(&mut list, output, w, h, scale);
    String<Heap> path = owned("");
    if (!displays_path(&mut path)) return -2;
    usize slash = 0;
    for (usize i = 0; i < path.len(); i++) if (path.as_str()[i] == '/') slash = i;
    i32 d = sys.make_dirs(path.as_str().sub(0, slash));
    if (d < 0) return d;
    String<Heap> tmp = owned(path.as_str());
    tmp.push_str(".tmp");
    String<Heap> text = model.format_choices(&list);
    auto w2 = fs.write_file(tmp.as_str(), text.as_str());
    if (w2 is err(e)) return -e.code;
    return sys.move(tmp.as_str(), path.as_str());
}

// ---- Applications --------------------------------------------------------------

// The applications `quasar list --tsv` reports.
public i32 applications(Vec<entry.Row, Heap>& out) {
    String<Heap> t = owned("");
    out->clear();
    i32 st = capture("quasar list --tsv", &mut t);
    if (st != 0) return st;
    str all = t.as_str();
    usize p = 0;
    while (p < all.len) {
        usize e = model.line_end(all, p);
        str line = all.sub(p, e);
        p = e + 1;
        if (line.len == 0) continue;
        entry.Row r = entry.empty_row();
        if (entry.parse_row(line, &mut r)) out->push(r);
    }
    return 0;
}

// Opens the application with identifier id (or, when it has none, name)
// the way its launcher entry does (DD-4): a command-line one in foot under
// its app ID (DD-11), a graphical one on its own (DD-12).
public i32 open_application(str id, str name, bool graphical) {
    Vec<String<Heap>, Heap> argv = Vec::<String<Heap>, Heap>.with(Heap.new());
    if (!graphical) entry.terminal(id, name, &mut argv);
    argv.push(owned("quasar"));
    argv.push(owned("open"));
    argv.push(owned(id.len > 0 ? id : name));
    String<Heap> c = owned("");
    for (usize i = 0; i < argv.len(); i++) {
        if (i > 0) c.push(' ');
        model.push_shell_quoted(&mut c, argv.at(i)->as_str());
    }
    return spawn(c.as_str());
}

// Refreshes the launcher entries now (quasar-app-entries).
public i32 refresh_entries() { return call("quasar-app-entries -q"); }

// ---- About -------------------------------------------------------------------

public struct About {
    public String<Heap> system;    // PRETTY_NAME
    public String<Heap> desktop;   // the quasaros-session package's version (it holds Settings)
    public String<Heap> quasar;    // first line of `quasar version`
    public String<Heap> kernel;    // uname -sr
    public String<Heap> processor; // "model name, N processors"
    public String<Heap> memory;
}

public About about() {
    About a = About{.system = owned(""), .desktop = owned(""), .quasar = owned(""), .kernel = owned(""),
                    .processor = owned(""), .memory = owned("")};
    String<Heap> t = owned("");
    if (read_file("/etc/os-release", &mut t) || read_file("/usr/lib/os-release", &mut t)) {
        a.system.push_str(model.os_release_value(t.as_str(), "PRETTY_NAME"));
    }
    if (capture("dpkg-query -W -f '${Version}' quasaros-session", &mut t) == 0) a.desktop.push_str(model.trim(t.as_str()));
    if (capture("quasar version", &mut t) == 0) {
        str all = t.as_str();
        a.quasar.push_str(model.trim(all.sub(0, model.line_end(all, 0))));
    }
    if (capture("uname -sr", &mut t) == 0) a.kernel.push_str(model.trim(t.as_str()));
    if (read_file("/proc/cpuinfo", &mut t)) {
        a.processor.push_str(model.cpu_model(t.as_str()));
        u32 n = model.cpu_count(t.as_str());
        if (n > 0) fmt.write_to(&mut a.processor, ", {} processor{}", n, n == 1 ? "" : "s");
    }
    if (read_file("/proc/meminfo", &mut t)) {
        u64 kib = model.mem_total_kib(t.as_str());
        if (kib > 0) a.memory.push_str(model.memory_label(kib).as_str());
    }
    return a;
}
