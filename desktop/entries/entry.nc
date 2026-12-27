// desktop.entries.entry: from one line of `quasar list --tsv` to an XDG
// desktop entry (Desktop Entry Specification 1.5, freedesktop.org). Pure
// functions, so the unit tests cover every rule.
@mode(controlled) module desktop.entries.entry;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};

// The line that marks an entry this tool wrote.
public str<'static> marker() { return "X-Quasar-Generated=true"; }

// One application, as `quasar list --tsv` prints it: name, identifier,
// version, status (or "shadowed"), bundle path, executable path.
public struct Row {
    public String<Heap> name;
    public String<Heap> id;
    public String<Heap> version;
    public String<Heap> status;
    public String<Heap> bundle;
    public String<Heap> exe;
    public bool graphical;          // the seventh field is "graphical" (DD-12)
}

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

public Row empty_row() {
    return Row{.name = owned(""), .id = owned(""), .version = owned(""), .status = owned(""),
               .bundle = owned(""), .exe = owned(""), .graphical = false};
}

// Parses line into out: false unless it has six tab-separated fields (as
// Quasar printed them before DD-12) or seven, the seventh "graphical" or
// "command-line", with a name and a bundle path.
public bool parse_row(str line, Row& out) {
    usize[8] starts = {};
    usize fields = 1;
    for (usize i = 0; i < line.len; i++) {
        if (line[i] == '\t') {
            if (fields == 7) return false;
            starts[fields] = i + 1;
            fields++;
        }
    }
    if (fields != 6 && fields != 7) return false;
    starts[fields] = line.len + 1;
    str[7] f = {"", "", "", "", "", "", "command-line"};
    for (usize k = 0; k < fields; k++) f[k] = line.sub(starts[k], starts[k + 1] - 1);
    if (f[0].len == 0 || f[4].len == 0) return false;
    if (f[6] != "graphical" && f[6] != "command-line") return false;
    out->graphical = f[6] == "graphical";
    out->name = owned(f[0]);
    out->id = owned(f[1]);
    out->version = owned(f[2]);
    out->status = owned(f[3]);
    out->bundle = owned(f[4]);
    out->exe = owned(f[5]);
    return true;
}

// Whether the launcher should offer the application: Quasar can load its
// executable, and no earlier bundle hides it.
public bool runnable(const Row& r) { return r->status.as_str() == "x86_64"; }

// Whether s has a control character (no desktop entry can hold one).
public bool has_control(str s) {
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < 0x20 || s[i] == 0x7f) return true;
    }
    return false;
}

bool id_byte(u8 c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '-' || c == '_';
}

// The desktop file ID: "quasar-" and the bundle identifier, or "quasar-app-"
// and the name when there is none, with every byte outside [A-Za-z0-9._-]
// replaced by '_', then ".desktop".
public String<Heap> file_id(const Row& r) {
    String<Heap> s = owned("quasar-");
    str base = r->id.as_str();
    if (base.len == 0) {
        s.push_str("app-");
        base = r->name.as_str();
    }
    for (usize i = 0; i < base.len; i++) s.push(id_byte(base[i]) ? base[i] : '_');
    s.push_str(".desktop");
    return s;
}

// The Wayland app ID a macOS application's window gets when QuasarOS's own
// programs start it (docs/DESKTOP.md DD-11): "quasar." and the bundle
// identifier, or "quasar.app-" and the name when there is none, with every
// byte outside [A-Za-z0-9._-] replaced by '_'. The entry's StartupWMClass
// names it, so that a dock can match the window to the entry.
public String<Heap> app_id(str identifier, str name) {
    String<Heap> s = owned("quasar.");
    str base = identifier;
    if (base.len == 0) {
        s.push_str("app-");
        base = name;
    }
    for (usize i = 0; i < base.len; i++) s.push(id_byte(base[i]) ? base[i] : '_');
    return s;
}

// How QuasarOS's own programs run a macOS command-line application (a
// graphical one runs on its own, DD-12): in foot, titled
// with its name, under its app ID, kept open when it ends. The arguments
// for quasar follow.
public void terminal(str identifier, str name, Vec<String<Heap>, Heap>& out) {
    out->push(owned("foot"));
    out->push(owned("--title"));
    out->push(owned(name));
    out->push(owned("--app-id"));
    out->push(app_id(identifier, name));
    out->push(owned("--hold"));
}

// A value of type string or localestring: backslash, and a leading space,
// escaped (spec §4; control characters are refused before this).
void push_value(String<Heap>& out, str v) {
    for (usize i = 0; i < v.len; i++) {
        if (v[i] == '\\') { out->push_str("\\\\"); continue; }
        if (i == 0 && v[i] == ' ') { out->push_str("\\s"); continue; }
        out->push(v[i]);
    }
}

// One quoted argument of Exec (spec §7): inside double quotes, `"`, '`',
// '$' and '\' get a backslash; '%' is written "%%". Then the value's own
// escaping doubles every backslash.
public void push_exec_arg(String<Heap>& out, str a) {
    out->push('"');
    for (usize i = 0; i < a.len; i++) {
        u8 c = a[i];
        if (c == '"' || c == '`' || c == '$') { out->push_str("\\\\"); out->push(c); continue; }
        if (c == '\\') { out->push_str("\\\\\\\\"); continue; }
        if (c == '%') { out->push_str("%%"); continue; }
        out->push(c);
    }
    out->push('"');
}

// The entry for r; quasar is the command that runs Quasar.
public String<Heap> render(const Row& r, str quasar) {
    String<Heap> s = owned("[Desktop Entry]\nType=Application\nVersion=1.5\nName=");
    push_value(&mut s, r->name.as_str());
    s.push_str(r->graphical ? "\nComment=macOS application, run by Quasar\nExec=" : "\nComment=macOS command-line application, run by Quasar\nExec=");
    push_exec_arg(&mut s, quasar);
    s.push_str(" open ");
    push_exec_arg(&mut s, r->id.len() > 0 ? r->id.as_str() : r->name.as_str());
    s.push_str("\nTryExec=");
    push_value(&mut s, quasar);
    s.push_str(r->graphical ? "\nTerminal=false" : "\nTerminal=true");
    s.push_str("\nIcon=application-x-executable\nStartupWMClass=");
    String<Heap> a = app_id(r->id.as_str(), r->name.as_str());
    push_value(&mut s, a.as_str());
    s.push_str("\nCategories=Utility;X-Quasar;\nX-Quasar-Bundle=");
    push_value(&mut s, r->bundle.as_str());
    if (r->version.len() > 0) {
        s.push_str("\nX-Quasar-Version=");
        push_value(&mut s, r->version.as_str());
    }
    s.push_str("\n");
    s.push_str(marker());
    s.push_str("\n");
    return s;
}

// Whether text (an existing file) is an entry this tool wrote.
public bool generated(str text) {
    str m = marker();
    usize n = m.len;
    for (usize i = 0; i + n <= text.len; i++) {
        if ((i == 0 || text[i - 1] == '\n') && text.sub(i, i + n) == m
            && (i + n == text.len || text[i + n] == '\n')) return true;
    }
    return false;
}

// ---- The notice for new applications (quasar-app-entries --notify) ----

// s for the body of a notification: notification servers may read the body
// as markup (Desktop Notifications Specification, "Markup"), so '&', '<'
// and '>' are written as entities.
public void push_markup_text(String<Heap>& out, str s) {
    for (usize i = 0; i < s.len; i++) {
        if (s[i] == '&') { out->push_str("&amp;"); continue; }
        if (s[i] == '<') { out->push_str("&lt;"); continue; }
        if (s[i] == '>') { out->push_str("&gt;"); continue; }
        out->push(s[i]);
    }
}

void push_count(String<Heap>& out, usize n) {
    u8[20] d = {};
    usize k = 0;
    if (n == 0) { out->push('0'); return; }
    while (n > 0) { d[k] = u8(n % 10) + '0'; n = n / 10; k++; }
    while (k > 0) { k--; out->push(d[k]); }
}

// The summary line for count (at least 1) new applications.
public String<Heap> notice_summary(usize count) {
    if (count == 1) return owned("New application");
    String<Heap> s = owned("");
    push_count(&mut s, count);
    s.push_str(" new applications");
    return s;
}

// The body: the first names (escaped; first holds min(count, 3) of them),
// the number of the others, and where to find them. count is at least 1.
public String<Heap> notice_body(str[3] first, usize count) {
    String<Heap> s = owned("");
    usize shown = count < 3 ? count : 3;
    for (usize i = 0; i < shown; i++) {
        if (i > 0) s.push_str(i + 1 == shown && count <= 3 ? " and " : ", ");
        push_markup_text(&mut s, first[i]);
    }
    if (count > 3) {
        s.push_str(" and ");
        push_count(&mut s, count - 3);
        s.push_str(count - 3 == 1 ? " other" : " others");
    }
    s.push_str(count == 1 ? " is" : " are");
    s.push_str(" in the application launcher, run by Quasar.");
    return s;
}
