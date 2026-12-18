// desktop.wayland.main: quasaros-windows, the compositor's window list on
// the command line (docs/DESKTOP.md D7a, DD-11). It tests
// desktop.wayland, which QuasarOS Dock uses, against a real compositor;
// it is built and tested but not installed.
//
//     quasaros-windows --list
//     quasaros-windows --watch SECONDS
//     quasaros-windows --activate TARGET [--after SECONDS]
//     quasaros-windows --close TARGET [--after SECONDS] [--wait SECONDS]
//
// TARGET is a window's ID from --list (valid for this connection only, so
// mostly useful within --watch output) or an app ID, which must name one
// window. --list writes one line per window: ID, app ID, states, title
// (tab-separated). --watch writes "new" and "closed" lines as windows
// come and go. --activate waits until the compositor reports the window
// active. --close waits (5 seconds unless --wait says) until it is gone.
// --after waits SECONDS before sending the request without reading the
// compositor's events, so that a test can close the window in between.
//
// Exit status: 0; 1 no window matches, the window went away, or the
// compositor did not do what was asked in time; 2 usage; 3 no Wayland
// display, or the compositor does not offer
// wlr-foreign-toplevel-management; 4 several windows match; 5 the
// connection failed.
@mode(controlled) module desktop.wayland.main;
import std.env;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.wayland.client;
import desktop.wayland.toplevels;

extern "C" {
    c_int poll(c_void* fds, c_ulong n, c_int timeout);
    i64 time(c_void* t);
}

constexpr i32 FAILED = 1;
constexpr i32 USAGE = 2;
constexpr i32 UNAVAILABLE = 3;
constexpr i32 AMBIGUOUS = 4;
constexpr i32 BROKEN = 5;
constexpr u32 SECONDS_MAX = 3600;

void usage() {
    io.println("usage: quasaros-windows --list");
    io.println("       quasaros-windows --watch SECONDS");
    io.println("       quasaros-windows --activate TARGET [--after SECONDS]");
    io.println("       quasaros-windows --close TARGET [--after SECONDS] [--wait SECONDS]");
    io.println("");
    io.println("The compositor's windows, through wlr-foreign-toplevel-management.");
    io.println("TARGET is an app ID that names one window, or an ID from --list.");
    io.println("");
    io.println("  --list             one line per window: ID, app ID, states, title");
    io.println("  --watch SECONDS    write \"new\" and \"closed\" lines for SECONDS");
    io.println("  --activate TARGET  focus the window and wait until it is active");
    io.println("  --close TARGET     close the window and wait until it is gone");
    io.println("  --after SECONDS    wait before the request, without reading events");
    io.println("  --wait SECONDS     how long --close waits (default 5)");
    io.println("  -h, --help         print this text");
}

i32 bad_usage(str why) {
    io.eprintln("quasaros-windows: {}", why);
    io.eprintln("Try 'quasaros-windows --help'.");
    return USAGE;
}

// SECONDS: 0 to SECONDS_MAX, digits only.
bool seconds(str s, u32& out) {
    if (s.len == 0 || s.len > 4) return false;
    u32 n = 0;
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < '0' || s[i] > '9') return false;
        n = n * 10 + u32(s[i] - u8('0'));
    }
    if (n > SECONDS_MAX) return false;
    *out = n;
    return true;
}

void pause_ms(i32 ms) { unsafe { poll(null, 0, c_int(ms)); } }
i64 now() { unsafe { return time(null); } }

i32 open(client.Session& s) {
    i32 st = client.open(s, null);
    if (st == client.NO_DISPLAY) {
        io.eprintln("quasaros-windows: no Wayland display (WAYLAND_DISPLAY)");
        return UNAVAILABLE;
    }
    if (st == client.NO_PROTOCOL) {
        io.eprintln("quasaros-windows: the compositor does not offer zwlr_foreign_toplevel_manager_v1");
        return UNAVAILABLE;
    }
    if (st != 0) {
        String<Heap> e = client.error(s);
        io.eprintln("quasaros-windows: the connection failed: {}", e.len() > 0 ? e.as_str() : "libwayland-client is not usable");
        return BROKEN;
    }
    return 0;
}

i32 broken(client.Session& s) {
    String<Heap> e = client.error(s);
    io.eprintln("quasaros-windows: the connection failed: {}", e.as_str());
    return BROKEN;
}

i32 list() {
    client.Session s = client.session();
    i32 st = open(&mut s);
    if (st != 0) return st;
    for (usize i = 0; i < s.list.windows.len(); i++) {
        const toplevels.Window& w = s.list.windows.at(i);
        if (w->ready) io.println("{}", toplevels.line(w).as_str());
    }
    client.shut(&mut s);
    return 0;
}

i32 watch(u32 secs) {
    client.Session s = client.session();
    i32 st = open(&mut s);
    if (st != 0) return st;
    s.events.clear();   // the windows there were are not news
    i64 end = now() + i64(secs);
    while (now() < end && !s.finished) {
        if (client.pump(&mut s, 200) != 0) return broken(&mut s);
        for (usize i = 0; i < s.events.len(); i++) io.println("{}", s.events.at(i)->as_str());
        s.events.clear();
    }
    client.shut(&mut s);
    return 0;
}

// The handle of the one window target names, or 0 with the status in st.
usize target_of(client.Session& s, str target, i32& st) {
    Vec<usize, Heap> m = Vec::<usize, Heap>.with(Heap.new());
    toplevels.matching(&s->list, target, &mut m);
    if (m.len() == 0) {
        io.eprintln("quasaros-windows: no window matches {}", target);
        *st = FAILED;
        return 0;
    }
    if (m.len() > 1) {
        io.eprintln("quasaros-windows: {} windows have the app ID {}; use an ID from --list", m.len(), target);
        *st = AMBIGUOUS;
        return 0;
    }
    *st = 0;
    return s->list.windows.at(*m.at(0))->handle;
}

bool gone(const client.Session& s, usize h) { return toplevels.at(&s->list, h) >= s->list.windows.len(); }

i32 act(bool close, str target, u32 after, u32 wait) {
    client.Session s = client.session();
    i32 st = open(&mut s);
    if (st != 0) return st;
    usize h = target_of(&mut s, target, &mut st);
    if (h == 0) return st;
    // Not reading events here: a window closed meanwhile is learnt of only
    // after the request, as a dock may learn of it.
    if (after > 0) pause_ms(i32(after) * 1000);
    bool sent = close ? client.close(&mut s, h) : client.activate(&mut s, h);
    if (!sent) {
        io.eprintln("quasaros-windows: {}", close ? "the window is gone" : "the compositor offers no seat to activate with");
        return FAILED;
    }
    if (client.sync(&mut s) != 0) return broken(&mut s);
    i64 end = now() + i64(close ? wait : 2);
    while (true) {
        if (gone(&s, h)) {
            if (close) {
                io.println("closed {}", target);
                return 0;
            }
            io.eprintln("quasaros-windows: {} closed before it could be activated", target);
            return FAILED;
        }
        if (!close) {
            usize i = toplevels.at(&s.list, h);
            if ((s.list.windows.at(i)->state & toplevels.ACTIVATED) != 0) {
                io.println("activated {}", target);
                return 0;
            }
        }
        if (now() > end) break;
        if (client.pump(&mut s, 200) != 0) return broken(&mut s);
    }
    io.eprintln("quasaros-windows: {} is {}", target, close ? "still open" : "not active");
    return FAILED;
}

int main(void) {
    usize n = env.args_len();
    if (n < 2) return bad_usage("an option is needed");
    str<'static> opt = env.arg(1).unwrap();
    if (opt == "-h" || opt == "--help") {
        if (n > 2) return bad_usage("--help takes no arguments");
        usage();
        return 0;
    }
    if (opt == "--list") {
        if (n > 2) return bad_usage("--list takes no arguments");
        return list();
    }
    if (opt == "--watch") {
        u32 secs = 0;
        if (n != 3 || !seconds(env.arg(2).unwrap(), &mut secs)) return bad_usage("--watch needs SECONDS (0 to 3600)");
        return watch(secs);
    }
    if (opt == "--activate" || opt == "--close") {
        if (n < 3) return bad_usage("a TARGET is needed");
        str<'static> target = env.arg(2).unwrap();
        if (target.len == 0) return bad_usage("the TARGET is empty");
        u32 after = 0;
        u32 wait = 5;
        usize i = 3;
        while (i < n) {
            str<'static> o = env.arg(i).unwrap();
            if (i + 1 >= n) return bad_usage("an option needs SECONDS");
            u32 v = 0;
            if (!seconds(env.arg(i + 1).unwrap(), &mut v)) return bad_usage("SECONDS must be 0 to 3600");
            if (o == "--after") {
                after = v;
            } else if (o == "--wait" && opt == "--close") {
                wait = v;
            } else {
                String<Heap> m = toplevels.owned("unknown option: ");
                m.push_str(o);
                return bad_usage(m.as_str());
            }
            i += 2;
        }
        return act(opt == "--close", target, after, wait);
    }
    String<Heap> m = toplevels.owned("unknown option: ");
    m.push_str(opt);
    return bad_usage(m.as_str());
}
