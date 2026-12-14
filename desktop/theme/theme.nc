// desktop.theme.theme: the rules of quasaros-theme (docs/DESKTOP.md DD-6),
// as pure functions so that the unit tests cover them.
//
// A user's appearance is one symbolic link,
//     <state>/quasaros/xdg -> <data>/xdg/<variant>
// where <state> is $XDG_STATE_HOME (when absolute) or $HOME/.local/state,
// <data> is the installed share/quasaros directory and <variant> is "dark"
// or "light". The session puts the link first in XDG_CONFIG_DIRS.
@mode(controlled) module desktop.theme.theme;
import alloc.string.{String};
import std.heap.{Heap};

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// The default variant when a user has chosen none.
public str<'static> default_variant() { return "dark"; }

// Whether v names a variant.
public bool is_variant(str v) { return v == "dark" || v == "light"; }

// The other variant (for "toggle").
public str<'static> other(str v) { return v == "dark" ? "light" : "dark"; }

// The state directory from XDG_STATE_HOME and HOME (either may be empty):
// false when neither gives an absolute path.
public bool state_dir(str xdg_state, str home, String<Heap>& out) {
    out->clear();
    if (xdg_state.len > 0 && xdg_state[0] == '/') {
        out->push_str(xdg_state);
        return true;
    }
    if (home.len > 0 && home[0] == '/') {
        out->push_str(home);
        if (home[home.len - 1] != '/') out->push('/');
        out->push_str(".local/state");
        return true;
    }
    return false;
}

// The link's path in state directory state.
public String<Heap> link_path(str state) {
    String<Heap> p = owned(state);
    if (state.len > 0 && state[state.len - 1] != '/') p.push('/');
    p.push_str("quasaros/xdg");
    return p;
}

// The directory of variant v in data directory data.
public String<Heap> variant_dir(str data, str v) {
    String<Heap> p = owned(data);
    if (data.len > 0 && data[data.len - 1] != '/') p.push('/');
    p.push_str("xdg/");
    p.push_str(v);
    return p;
}

// The variant a link target names in data directory data, or "" when it
// points anywhere else.
public str<'static> variant_of(str target, str data) {
    String<Heap> d = variant_dir(data, "dark");
    if (target == d.as_str()) return "dark";
    String<Heap> l = variant_dir(data, "light");
    if (target == l.as_str()) return "light";
    return "";
}

// The data directory of an installation whose program is exe
// (<prefix>/bin/quasaros-theme gives <prefix>/share/quasaros): false when
// exe has fewer than two directory levels.
public bool data_from_exe(str exe, String<Heap>& out) {
    usize n = exe.len;
    usize cuts = 0;
    while (n > 0 && cuts < 2) {
        n--;
        if (exe[n] == '/') cuts++;
    }
    if (cuts < 2) return false;
    out->clear();
    out->push_str(exe.sub(0, n));
    out->push_str("/share/quasaros");
    return true;
}
