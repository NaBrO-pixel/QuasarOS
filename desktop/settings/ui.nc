// desktop.settings.ui: the QuasarOS Settings window (docs/DESKTOP.md D4,
// DD-9), in GTK 4 through desktop.gtk.gtk.
//
// One window with a sidebar of pages. Each page is a box that is filled
// from desktop.settings.system when the window opens, and filled again
// after a change. GTK calls the handlers below on its main thread; they
// read the system again instead of keeping copies of its state.
@mode(controlled) module desktop.settings.ui;
import core.fmt;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.gtk.gtk;
import desktop.settings.model;
import desktop.settings.system;
import desktop.entries.entry;
import desktop.theme.theme;

public str<'static> app_id() { return "org.quasaros.Settings"; }

public bool is_page(str p) {
    return p == "appearance" || p == "display" || p == "network" || p == "sound" || p == "applications" ||
           p == "about";
}

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// ---- State (GTK's main thread only) -------------------------------------------

static c_void* WINDOW = null;
static c_void* STACK = null;
static c_void* APPEARANCE = null;
static c_void* DISPLAY = null;
static c_void* NETWORK = null;
static c_void* SOUND = null;
static c_void* APPLICATIONS = null;
static c_void* ABOUT = null;
static c_void* STATUS = null;          // the line under the pages
static bool NETWORK_PENDING = false;   // a network refresh is scheduled
static u32 UNFILLED = 0;               // pages still to read, bit i for page i
static u32 FIRST = 0;                  // the page to read before the others
static bool FILLING = false;           // a fill_next is scheduled

str<'static> page_name(u32 i) {
    str<'static>[6] n = {"appearance", "display", "network", "sound", "applications", "about"};
    return i < 6 ? n[i] : "about";
}
u32 page_index(str name) {
    for (u32 i = 0; i < 6; i++) if (page_name(i) == name) return i;
    return 5;
}

c_void* page_box(str name) {
    unsafe {
        if (name == "appearance") return APPEARANCE;
        if (name == "display") return DISPLAY;
        if (name == "network") return NETWORK;
        if (name == "sound") return SOUND;
        if (name == "applications") return APPLICATIONS;
        return ABOUT;
    }
}

// Shows text in the status line.
void status(str text) {
    unsafe { if (STATUS != null) gtk.set_text(STATUS, text); }
}

// ---- Building blocks -------------------------------------------------------------

void heading(c_void* box, str text) {
    c_void* l = gtk.label(text);
    gtk.css_class(l, "title-2");
    gtk.css_class(l, "qs-heading");
    gtk.append(box, l);
}

void subheading(c_void* box, str text) {
    c_void* l = gtk.label(text);
    gtk.css_class(l, "heading");
    gtk.css_class(l, "qs-subheading");
    gtk.append(box, l);
}

void note(c_void* box, str text) {
    c_void* l = gtk.label(text);
    gtk.css_class(l, "dim-label");
    gtk.append(box, l);
}

// "key   value" with value selectable.
void pair(c_void* box, str key, str value) {
    c_void* row = gtk.hbox(12);
    c_void* k = gtk.label(key);
    gtk.width(k, 140);
    gtk.css_class(k, "dim-label");
    c_void* v = gtk.label(value.len > 0 ? value : "Unknown");
    gtk.selectable(v);
    gtk.hexpand(v);
    gtk.append(row, k);
    gtk.append(row, v);
    gtk.append(box, row);
}

// A row of a label for control (with a mnemonic) and control.
c_void* control_row(c_void* box, str mnemonic, c_void* control) {
    c_void* row = gtk.hbox(12);
    c_void* l = gtk.mnemonic_label(mnemonic, control);
    gtk.width(l, 140);
    gtk.center_vertically(l);
    gtk.append(row, l);
    gtk.append(row, control);
    gtk.append(box, row);
    return row;
}

// ---- Appearance -----------------------------------------------------------------

// The style sheet of the active appearance:
// $XDG_STATE_HOME/quasaros/xdg/quasaros/settings.css (the link
// quasaros-theme maintains), or "" when it cannot be found.
String<Heap> style_path() {
    String<Heap> state = owned("");
    str xs = "";
    str home = "";
    if (sys.env("XDG_STATE_HOME") is some(x)) xs = x;
    if (sys.env("HOME") is some(h)) home = h;
    if (!theme.state_dir(xs, home, &mut state)) return owned("");
    String<Heap> p = theme.link_path(state.as_str());
    p.push_str("/quasaros/settings.css");
    String<Heap> text = owned("");
    if (!system.read_file(p.as_str(), &mut text)) return owned("");
    return p;
}

void restyle() {
    String<Heap> v = owned("");
    system.theme(&mut v);
    gtk.style(style_path().as_str(), v.as_str() != "light");
}

extern "C" void on_theme(c_void* button, c_void* data) {
    if (!gtk.toggle_active(button)) return;
    str v = gtk.tag(button, "variant");
    String<Heap> now = owned("");
    system.theme(&mut now);
    if (now.as_str() == v) return;
    i32 st = system.set_theme(v);
    if (st != 0) {
        String<Heap> m = owned("");
        fmt.write_to(&mut m, "The appearance could not be changed (quasaros-theme: status {}).", st);
        status(m.as_str());
        return;
    }
    restyle();
    status(v == "dark" ? "Appearance: Dark." : "Appearance: Light.");
}

void fill_appearance(c_void* box) {
    gtk.clear(box);
    heading(box, "Appearance");
    note(box, "The colours of the panel, the window borders, the launcher, notifications and this window.");
    String<Heap> v = owned("");
    i32 st = system.theme(&mut v);
    c_void* row = gtk.hbox(8);
    gtk.align_start(row);
    c_void* dark = gtk.toggle("_Dark");
    c_void* light = gtk.toggle("_Light");
    gtk.toggle_group(light, dark);
    gtk.set_tag(dark, "variant", "dark");
    gtk.set_tag(light, "variant", "light");
    gtk.set_toggle_active(v.as_str() == "light" ? light : dark, true);
    gtk.on_toggled(dark, on_theme);
    gtk.on_toggled(light, on_theme);
    gtk.append(row, dark);
    gtk.append(row, light);
    gtk.append(box, row);
    if (v.len() == 0) {
        String<Heap> m = owned("");
        fmt.write_to(&mut m, "quasaros-theme did not report the appearance (status {}).", st);
        note(box, m.as_str());
    }
}

// ---- Display --------------------------------------------------------------------

extern "C" void on_display_apply(c_void* button, c_void* data) {
    str name = gtk.tag(button, "output");
    c_void* modes = gtk.ptr(button, "modes");
    c_void* scales = gtk.ptr(button, "scales");
    Vec<model.Output, Heap> outs = Vec::<model.Output, Heap>.with(Heap.new());
    if (system.outputs(&mut outs) != 0) {
        status("wlr-randr did not answer; nothing was changed.");
        return;
    }
    for (usize i = 0; i < outs.len(); i++) {
        if (outs.at(i)->name.as_str() != name) continue;
        Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
        model.mode_names(outs.at(i), &mut names);
        usize mi = gtk.selected(modes);
        if (mi >= names.len()) {
            status("That mode is no longer offered.");
            return;
        }
        u32 w = 0;
        u32 h = 0;
        model.parse_mode_name(names.at(mi)->as_str(), &mut w, &mut h);
        str sc = model.scale_choice(gtk.selected(scales));
        String<Heap> m = owned("");
        String<Heap> msg = owned("");
        i32 a = system.apply_display(name, w, h, sc, &mut msg);
        if (a != 0) {
            fmt.write_to(&mut m, "{} could not be changed (wlr-randr: {}).", name, msg.as_str());
        } else if (system.save_display(name, w, h, sc) != 0) {
            fmt.write_to(&mut m, "{}: {}x{} at scale {}, but the choice could not be saved.", name, w, h, sc);
        } else {
            fmt.write_to(&mut m, "{}: {}x{} at scale {}, saved for the next login.", name, w, h, sc);
        }
        status(m.as_str());
        return;
    }
    status("That display is no longer connected.");
}

void fill_display(c_void* box) {
    gtk.clear(box);
    heading(box, "Displays");
    Vec<model.Output, Heap> outs = Vec::<model.Output, Heap>.with(Heap.new());
    i32 st = system.outputs(&mut outs);
    if (st != 0) {
        String<Heap> m = owned("");
        fmt.write_to(&mut m, "The displays could not be read (wlr-randr: status {}).", st);
        note(box, m.as_str());
        return;
    }
    if (outs.len() == 0) note(box, "No displays are connected.");
    Vec<String<Heap>, Heap> scales = Vec::<String<Heap>, Heap>.with(Heap.new());
    for (usize i = 0; i < model.scale_choices(); i++) scales.push(owned(model.scale_choice(i)));
    for (usize i = 0; i < outs.len(); i++) {
        const model.Output& o = outs.at(i);
        String<Heap> title = owned(o->name.as_str());
        if (o->description.len() > 0) fmt.write_to(&mut title, " — {}", o->description.as_str());
        subheading(box, title.as_str());
        Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
        usize cur = model.mode_names(o, &mut names);
        c_void* modes = gtk.drop_down(&names);
        gtk.select(modes, cur < names.len() ? cur : 0);
        control_row(box, "_Resolution", modes);
        c_void* sc = gtk.drop_down(&scales);
        gtk.select(sc, model.scale_index(o->scale.as_str()));
        control_row(box, "_Scale", sc);
        c_void* apply = gtk.button("_Apply", on_display_apply, null);
        gtk.set_tag(apply, "output", o->name.as_str());
        gtk.set_ptr(apply, "modes", modes);
        gtk.set_ptr(apply, "scales", sc);
        gtk.align_start(apply);
        gtk.append(box, apply);
    }
    note(box, "Applied choices are saved and applied again at the next login.");
}

// ---- Network --------------------------------------------------------------------

extern "C" c_int refresh_network(c_void* data) {
    unsafe {
        NETWORK_PENDING = false;
        if (NETWORK != null) fill_network(NETWORK);
    }
    return 0;
}

// Reads the network again in a few seconds (changes take a moment).
void refresh_network_later() {
    unsafe {
        if (NETWORK_PENDING) return;
        NETWORK_PENDING = true;
    }
    gtk.after_seconds(3, refresh_network);
}

extern "C" void on_networking(c_void* sw, c_void* pspec, c_void* data) {
    bool on = gtk.switch_active(sw);
    i32 st = system.set_networking(on);
    if (st != 0) {
        String<Heap> m = owned("");
        fmt.write_to(&mut m, "Networking could not be turned {} (nmcli: status {}).", on ? "on" : "off", st);
        status(m.as_str());
    } else {
        status(on ? "Networking turned on." : "Networking turned off.");
    }
    refresh_network_later();
}

extern "C" void on_connection(c_void* button, c_void* data) {
    bool up = gtk.tag(button, "up") == "1";
    String<Heap> m = owned("");
    if (system.connection(gtk.tag(button, "uuid"), up) != 0) {
        fmt.write_to(&mut m, "{} could not be started.", gtk.tag(button, "name"));
    } else {
        fmt.write_to(&mut m, "{} {}…", up ? "Connecting" : "Disconnecting", gtk.tag(button, "name"));
    }
    status(m.as_str());
    refresh_network_later();
}

extern "C" void on_advanced_network(c_void* button, c_void* data) {
    if (system.advanced_network() != 0) status("The network settings (nmtui) could not be opened.");
}

void fill_network(c_void* box) {
    gtk.clear(box);
    heading(box, "Network");
    system.Network n = system.empty_network();
    system.network(&mut n);
    if (!n.available) {
        note(box, "NetworkManager did not answer (nmcli). The network cannot be changed here.");
    } else {
        c_void* sw = gtk.switch_(n.enabled);
        gtk.on_notify(sw, "active", on_networking);
        control_row(box, "_Networking", sw);
        subheading(box, "Devices");
        if (n.devices.len() == 0) note(box, "No network devices.");
        for (usize i = 0; i < n.devices.len(); i++) {
            const model.Device& d = n.devices.at(i);
            String<Heap> v = owned("");
            fmt.write_to(&mut v, "{} · {}", model.kind_label(d->kind.as_str()), model.state_label(d->state.as_str()));
            if (n.addresses.at(i)->len() > 0) fmt.write_to(&mut v, " · {}", n.addresses.at(i)->as_str());
            pair(box, d->name.as_str(), v.as_str());
        }
        subheading(box, "Connections");
        if (n.connections.len() == 0) note(box, "No saved connections.");
        for (usize i = 0; i < n.connections.len(); i++) {
            const model.Connection& c = n.connections.at(i);
            c_void* row = gtk.hbox(12);
            c_void* l = gtk.label(c->name.as_str());
            gtk.width(l, 220);
            String<Heap> st = owned(model.kind_label(c->kind.as_str()));
            if (c->device.len() > 0) {
                fmt.write_to(&mut st, " · active on {}", c->device.as_str());
            } else {
                st.push_str(" · not active");
            }
            c_void* s = gtk.label(st.as_str());
            gtk.css_class(s, "dim-label");
            gtk.hexpand(s);
            bool active = c->device.len() > 0;
            c_void* b = gtk.button(active ? "Dis_connect" : "_Connect", on_connection, null);
            gtk.set_tag(b, "uuid", c->uuid.as_str());
            gtk.set_tag(b, "name", c->name.as_str());
            gtk.set_tag(b, "up", active ? "0" : "1");
            gtk.sensitive(b, n.enabled);
            gtk.append(row, l);
            gtk.append(row, s);
            gtk.append(row, b);
            gtk.append(box, row);
        }
        note(box, "Choosing a Wi-Fi network here is planned. Use Advanced to join one, or for addresses, VPNs and proxies.");
    }
    c_void* adv = gtk.button("_Advanced…", on_advanced_network, null);
    gtk.align_start(adv);
    gtk.append(box, adv);
}

// ---- Sound ----------------------------------------------------------------------

extern "C" c_int refresh_sound(c_void* data) {
    unsafe { if (SOUND != null) fill_sound(SOUND); }
    return 0;
}

extern "C" void on_output(c_void* dd, c_void* pspec, c_void* data) {
    system.Sound s = system.empty_sound();
    system.sound(&mut s);
    usize i = gtk.selected(dd);
    if (i >= s.sinks.len()) return;
    const model.Sink& k = s.sinks.at(i);
    String<Heap> m = owned("");
    if (k->is_default) return;
    if (system.set_default_sink(k->id) != 0) {
        fmt.write_to(&mut m, "{} could not be made the output.", k->name.as_str());
    } else {
        fmt.write_to(&mut m, "Sound now plays on {}.", k->name.as_str());
    }
    status(m.as_str());
    // The volume shown is the new output's; rebuild once GTK has finished
    // with this drop-down.
    gtk.idle(refresh_sound);
}

extern "C" void on_volume(c_void* scale, c_void* data) {
    if (system.set_volume(gtk.scale_value(scale)) != 0) status("The volume could not be changed (wpctl).");
}

extern "C" void on_mute(c_void* button, c_void* data) {
    bool on = gtk.toggle_active(button);
    if (system.set_mute(on) != 0) {
        status("The output could not be muted (wpctl).");
    } else {
        status(on ? "Sound muted." : "Sound on.");
    }
}

extern "C" void on_advanced_sound(c_void* button, c_void* data) {
    if (system.advanced_sound() != 0) status("The sound settings (pulsemixer) could not be opened.");
}

void fill_sound(c_void* box) {
    gtk.clear(box);
    heading(box, "Sound");
    system.Sound s = system.empty_sound();
    system.sound(&mut s);
    if (!s.available) {
        note(box, "PipeWire did not answer (wpctl). Sound cannot be changed here.");
    } else if (s.sinks.len() == 0) {
        note(box, "No sound outputs.");
    } else {
        Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
        usize def = 0;
        for (usize i = 0; i < s.sinks.len(); i++) {
            names.push(owned(s.sinks.at(i)->name.as_str()));
            if (s.sinks.at(i)->is_default) def = i;
        }
        c_void* dd = gtk.drop_down(&names);
        gtk.select(dd, def);
        gtk.on_notify(dd, "selected", on_output);
        control_row(box, "_Output", dd);
        c_void* vol = gtk.scale(100, s.volume > 100 ? 100 : s.volume);
        gtk.on_value_changed(vol, on_volume);
        control_row(box, "_Volume", vol);
        c_void* mute = gtk.toggle("_Mute");
        gtk.set_toggle_active(mute, s.muted);
        gtk.on_toggled(mute, on_mute);
        gtk.align_start(mute);
        gtk.append(box, mute);
        gtk.sensitive(vol, s.has_default);
        gtk.sensitive(mute, s.has_default);
        if (s.volume > 100) note(box, "The volume is above 100%; moving the slider sets it to at most 100%.");
    }
    c_void* adv = gtk.button("_Advanced…", on_advanced_sound, null);
    gtk.align_start(adv);
    gtk.append(box, adv);
}

// ---- Applications -----------------------------------------------------------------

extern "C" void on_open(c_void* button, c_void* data) {
    String<Heap> m = owned("");
    if (system.open_application(gtk.tag(button, "id"), gtk.tag(button, "name"), gtk.tag(button, "graphical") == "1") != 0) {
        fmt.write_to(&mut m, "{} could not be opened.", gtk.tag(button, "name"));
    } else {
        fmt.write_to(&mut m, "Opening {}…", gtk.tag(button, "name"));
    }
    status(m.as_str());
}

extern "C" void on_refresh_entries(c_void* button, c_void* data) {
    i32 st = system.refresh_entries();
    String<Heap> m = owned("");
    if (st != 0) {
        fmt.write_to(&mut m, "The launcher could not be updated (quasar-app-entries: status {}).", st);
    } else {
        m.push_str("The launcher lists the applications below.");
    }
    status(m.as_str());
    unsafe { if (APPLICATIONS != null) fill_applications(APPLICATIONS); }
}

void fill_applications(c_void* box) {
    gtk.clear(box);
    heading(box, "Applications");
    note(box, "macOS applications (.app bundles) that Quasar finds. Quasar runs only some programs; see its documentation.");
    Vec<entry.Row, Heap> rows = Vec::<entry.Row, Heap>.with(Heap.new());
    i32 st = system.applications(&mut rows);
    if (st != 0) {
        String<Heap> m = owned("");
        fmt.write_to(&mut m, "The applications could not be listed ('quasar list': status {}).", st);
        note(box, m.as_str());
    } else if (rows.len() == 0) {
        note(box, "No applications are installed.");
    }
    for (usize i = 0; i < rows.len(); i++) {
        const entry.Row& r = rows.at(i);
        c_void* row = gtk.hbox(12);
        c_void* l = gtk.label(r->name.as_str());
        gtk.width(l, 220);
        String<Heap> d = owned(r->id.as_str());
        if (r->version.len() > 0) fmt.write_to(&mut d, " · {}", r->version.as_str());
        if (entry.runnable(r)) {
            d.push_str(" · can run");
        } else {
            fmt.write_to(&mut d, " · cannot run ({})", r->status.as_str());
        }
        c_void* s = gtk.label(d.as_str());
        gtk.css_class(s, "dim-label");
        gtk.hexpand(s);
        gtk.append(row, l);
        gtk.append(row, s);
        if (entry.runnable(r)) {
            c_void* b = gtk.button("_Open", on_open, null);
            gtk.set_tag(b, "id", r->id.as_str());
            gtk.set_tag(b, "graphical", r->graphical ? "1" : "0");
            gtk.set_tag(b, "name", r->name.as_str());
            gtk.append(row, b);
        }
        gtk.append(box, row);
    }
    c_void* refresh = gtk.button("_Refresh launcher", on_refresh_entries, null);
    gtk.align_start(refresh);
    gtk.append(box, refresh);
}

// ---- About ----------------------------------------------------------------------

void fill_about(c_void* box) {
    gtk.clear(box);
    String<Heap> data = owned("");
    String<Heap> exe = owned("");
    if (sys.link_target("/proc/self/exe", &mut exe) == 0 && theme.data_from_exe(exe.as_str(), &mut data)) {
        data.push_str("/branding/quasaros-logo.svg");
        String<Heap> t = owned("");
        if (system.read_file(data.as_str(), &mut t)) {
            c_void* logo = gtk.picture(data.as_str());
            gtk.width(logo, 96);
            gtk.align_start(logo);
            gtk.append(box, logo);
        }
    }
    heading(box, "QuasarOS");
    system.About a = system.about();
    pair(box, "System", a.system.as_str());
    pair(box, "Desktop", a.desktop.as_str());
    pair(box, "Quasar", a.quasar.as_str());
    pair(box, "Kernel", a.kernel.as_str());
    pair(box, "Processor", a.processor.as_str());
    pair(box, "Memory", a.memory.as_str());
    note(box, "QuasarOS is Debian with a desktop of its own and Quasar, a compatibility layer for some macOS programs. It is not affiliated with Apple.");
}

// ---- Window ---------------------------------------------------------------------

c_void* add_page(c_void* stack, str name, str title) {
    c_void* box = gtk.vbox(12);
    gtk.margins(box, 24);
    gtk.stack_page(stack, gtk.scrolled(box), name, title);
    return box;
}

void build(c_void* app) {
    c_void* win = gtk.window(app, "QuasarOS Settings", 860, 600);
    c_void* outer = gtk.vbox(0);
    c_void* main = gtk.hbox(0);
    c_void* stack = gtk.stack();
    c_void* appearance = add_page(stack, "appearance", "Appearance");
    c_void* display = add_page(stack, "display", "Displays");
    c_void* network = add_page(stack, "network", "Network");
    c_void* sound = add_page(stack, "sound", "Sound");
    c_void* applications = add_page(stack, "applications", "Applications");
    c_void* about = add_page(stack, "about", "About");
    gtk.append(main, gtk.sidebar(stack));
    gtk.append(main, gtk.separator(gtk.VERTICAL));
    gtk.append(main, stack);
    gtk.hexpand(main);
    gtk.append(outer, main);
    c_void* st = gtk.label("");
    gtk.css_class(st, "qs-status");
    gtk.margins(st, 8);
    gtk.append(outer, gtk.separator(gtk.HORIZONTAL));
    gtk.append(outer, st);
    gtk.set_child(win, outer);
    unsafe {
        WINDOW = win;
        STACK = stack;
        APPEARANCE = appearance;
        DISPLAY = display;
        NETWORK = network;
        SOUND = sound;
        APPLICATIONS = applications;
        ABOUT = about;
        STATUS = st;
    }
    restyle();
    // The pages are read after the window is shown (fill_next): reading
    // them runs about ten programs, which takes seconds on a slow machine.
    for (u32 i = 0; i < 6; i++) note(page_box(page_name(i)), "Reading…");
    unsafe { UNFILLED = 0x3f; }
}

void fill(str p) {
    if (p == "appearance") fill_appearance(page_box(p));
    if (p == "display") fill_display(page_box(p));
    if (p == "network") fill_network(page_box(p));
    if (p == "sound") fill_sound(page_box(p));
    if (p == "applications") fill_applications(page_box(p));
    if (p == "about") fill_about(page_box(p));
}

// Reads one page that is still unread (the page asked for first), and
// stays scheduled while others remain, so that GTK draws in between.
extern "C" c_int fill_next(c_void* data) {
    u32 i = 0;
    unsafe {
        if (UNFILLED == 0) { FILLING = false; return 0; }
        i = FIRST;
        if ((UNFILLED & (u32(1) << i)) == 0) {
            i = 0;
            while ((UNFILLED & (u32(1) << i)) == 0) i++;
        }
        UNFILLED = UNFILLED & ~(u32(1) << i);
    }
    fill(page_name(i));
    unsafe {
        if (UNFILLED != 0) return 1;
        FILLING = false;
    }
    return 0;
}

// Marks page p to be read again (soon), before the other unread pages.
void refill(str p) {
    bool start = false;
    unsafe {
        FIRST = page_index(p);
        UNFILLED = UNFILLED | (u32(1) << FIRST);
        start = !FILLING;
        FILLING = true;
    }
    // A short delay lets the compositor show the window first.
    if (start) gtk.after_ms(200, fill_next);
}

// The "command-line" handler: runs in the first instance, for its own
// command line and for each later start's.
extern "C" c_int on_command_line(c_void* app, c_void* cmdline, c_void* data) {
    Vec<String<Heap>, Heap> args = Vec::<String<Heap>, Heap>.with(Heap.new());
    gtk.command_line_args(cmdline, &mut args);
    String<Heap> page = owned("");
    for (usize i = 1; i + 1 < args.len(); i++) {
        if (args.at(i)->as_str() == "--page" && is_page(args.at(i + 1)->as_str())) page = owned(args.at(i + 1)->as_str());
    }
    c_void* win = null;
    c_void* stack = null;
    unsafe {
        if (WINDOW == null) build(app);
        win = WINDOW;
        stack = STACK;
    }
    if (page.len() > 0) gtk.show_page(stack, page.as_str());
    gtk.present(win);
    // A page asked for by name is read again; the first time, every page
    // is read, that one first.
    refill(page.len() > 0 ? page.as_str() : "appearance");
    return 0;
}

// Opens the window (or shows the one already open). Returns the exit
// status.
public i32 run(const Vec<String<Heap>, Heap>& args) {
    c_void* app = gtk.application(app_id(), gtk.APPLICATION_HANDLES_COMMAND_LINE);
    gtk.connect_cmdline(app, on_command_line);
    i32 st = gtk.run_app(app, args);
    gtk.unref(app);
    return st;
}
