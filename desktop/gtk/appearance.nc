// desktop.gtk.appearance: the active QuasarOS appearance applied to a GTK
// program (docs/DESKTOP.md DD-11): QuasarOS Launcher and Dock load the
// style sheet quasaros-theme keeps for the active variant, as Settings and
// Files do.
@mode(controlled) module desktop.gtk.appearance;
import alloc.string.{String};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.gtk.gtk;
import desktop.theme.theme;

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// The style sheet of the active appearance, shared with Settings and
// Files: $XDG_STATE_HOME/quasaros/xdg/quasaros/settings.css (the link
// quasaros-theme maintains), or "" when it cannot be found.
public String<Heap> style_path() {
    String<Heap> st = owned("");
    str xs = "";
    str home = "";
    if (sys.env("XDG_STATE_HOME") is some(x)) xs = x;
    if (sys.env("HOME") is some(h)) home = h;
    if (!theme.state_dir(xs, home, &mut st)) return owned("");
    String<Heap> p = theme.link_path(st.as_str());
    p.push_str("/quasaros/settings.css");
    if (!sys.exists(p.as_str())) return owned("");
    return p;
}

// Loads the active appearance's style sheet and GTK's dark or light style
// (dark unless quasaros-theme says "light").
public void restyle() {
    String<Heap> out = owned("");
    sys.run("quasaros-theme 2>/dev/null", &mut out);
    str v = out.as_str();
    usize n = v.len;
    while (n > 0 && (v[n - 1] == '\n' || v[n - 1] == ' ')) n--;
    gtk.style(style_path().as_str(), v.sub(0, n) != "light");
}
