// desktop.files.ui: the QuasarOS Files window (docs/DESKTOP.md D5, DD-10),
// in GTK 4 through desktop.gtk.gtk.
//
// One window: places on the left, the folder's entries in a list, the
// actions under it, a status line at the bottom. The list is read again
// from disk when the folder changes (a GFileMonitor) and after each action;
// Files keeps no copy of the folder beyond what the list shows.
//
// The window's state is GTK's: the current folder, the history and the
// clipboard are strings attached to the window (gtk.set_tag), the rows
// carry their entry's name and kind. GTK calls the handlers below on its
// main thread.
@mode(controlled) module desktop.files.ui;
import core.fmt;
import std.fs;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.gtk.gtk;
import desktop.files.model;
import desktop.files.system;
import desktop.theme.theme;

public str<'static> app_id() { return "org.quasaros.Files"; }

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// ---- State (GTK's main thread only) -------------------------------------------

static c_void* WINDOW = null;
static c_void* LIST = null;          // the folder's entries
static c_void* LOCATION = null;      // the path field
static c_void* STATUS = null;        // the line at the bottom
static c_void* NAME_BAR = null;      // rename / new folder
static c_void* NAME_LABEL = null;
static c_void* NAME_ENTRY = null;
static c_void* HIDDEN = null;        // the "Hidden files" toggle
static c_void* MONITOR = null;       // watches the current folder
static bool SHOW_HIDDEN = false;
static u8 NAMING = 0;                // 0 none, 1 renaming, 2 new folder
static bool REFRESH_PENDING = false;
static bool BUSY = false;            // a paste is running
static usize STEP = 0;               // the paste step running
static bool STEP_MOVE = false;

c_void* window() { unsafe { return WINDOW; } }
c_void* list() { unsafe { return LIST; } }

// A copy of the window's string under key.
String<Heap> state(str key) { return owned(gtk.tag(window(), key)); }
void set_state(str key, str value) { gtk.set_tag(window(), key, value); }

str<'static> home() {
    if (sys.env("HOME") is some(h)) return h;
    return "/";
}

void status(str text) {
    c_void* s = null;
    unsafe { s = STATUS; }
    gtk.set_text(s, text);
}

// The lines of text, as owned strings.
void lines(str text, Vec<String<Heap>, Heap>& out) {
    out->clear();
    usize p = 0;
    while (p < text.len) {
        usize e = p;
        while (e < text.len && text[e] != '\n') e++;
        if (e > p) out->push(owned(text.sub(p, e)));
        p = e + 1;
    }
}

// The number of characters (UTF-8) in s: GTK's text positions count them.
usize chars(str s) {
    usize n = 0;
    for (usize i = 0; i < s.len; i++) {
        if ((s[i] & 0xc0) != 0x80) n++;
    }
    return n;
}

// ---- Appearance ---------------------------------------------------------------

// The style sheet of the active appearance, which Files shares with
// Settings: $XDG_STATE_HOME/quasaros/xdg/quasaros/settings.css (the link
// quasaros-theme maintains), or "" when it cannot be found.
String<Heap> style_path() {
    String<Heap> st = owned("");
    str xs = "";
    if (sys.env("XDG_STATE_HOME") is some(x)) xs = x;
    if (!theme.state_dir(xs, home(), &mut st)) return owned("");
    String<Heap> p = theme.link_path(st.as_str());
    p.push_str("/quasaros/settings.css");
    if (!sys.exists(p.as_str())) return owned("");
    return p;
}

void restyle() {
    String<Heap> out = owned("");
    sys.run("quasaros-theme 2>/dev/null", &mut out);
    gtk.style(style_path().as_str(), model.trim_end(out.as_str()) != "light");
}

// The icon for an entry kind: <prefix>/share/quasaros/files/KIND.svg next
// to the installed program, or "" when it is not installed.
String<Heap> icon(u8 kind) {
    String<Heap> exe = owned("");
    String<Heap> data = owned("");
    if (sys.link_target("/proc/self/exe", &mut exe) != 0 || !theme.data_from_exe(exe.as_str(), &mut data)) return owned("");
    data.push_str("/files/");
    if (kind == model.FOLDER) {
        data.push_str("folder.svg");
    } else if (kind == model.APPLICATION) {
        data.push_str("application.svg");
    } else {
        data.push_str("file.svg");
    }
    return data;
}

// ---- The list -------------------------------------------------------------------

String<Heap> cwd() { return state("cwd"); }

c_void* row_for(const model.Entry& e) {
    c_void* row = gtk.hbox(12);
    gtk.margins(row, 4);
    String<Heap> ip = icon(e->kind);
    if (ip.len() > 0) gtk.append(row, gtk.image(ip.as_str(), 20));
    c_void* name = gtk.short_label(e->name.as_str(), true);
    gtk.hexpand(name);
    gtk.append(row, name);
    String<Heap> d = system.describe(e);
    c_void* kind = gtk.short_label(d.as_str(), false);
    gtk.css_class(kind, "dim-label");
    gtk.width(kind, 200);
    gtk.append(row, kind);
    String<Heap> size = owned("");
    if (e->kind == model.FILE) size = model.human_size(e->size);
    c_void* sz = gtk.short_label(size.as_str(), false);
    gtk.width(sz, 90);
    gtk.append(row, sz);
    String<Heap> when = sys.local_time(e->mtime, "%Y-%m-%d %H:%M");
    c_void* m = gtk.short_label(when.as_str(), false);
    gtk.css_class(m, "dim-label");
    gtk.width(m, 140);
    gtk.append(row, m);
    gtk.set_tag(row, "name", e->name.as_str());
    gtk.set_tag(row, "kind", model.kind_word(e->kind));
    return row;
}

u8 kind_of(str word) {
    if (word == "folder") return model.FOLDER;
    if (word == "application") return model.APPLICATION;
    if (word == "file") return model.FILE;
    if (word == "broken-link") return model.BROKEN;
    return model.OTHER;
}

// The names of the selected entries.
void selected_names(Vec<String<Heap>, Heap>& out) {
    out->clear();
    Vec<c_void*, Heap> rows = Vec::<c_void*, Heap>.with(Heap.new());
    gtk.selected_rows(list(), &mut rows);
    for (usize i = 0; i < rows.len(); i++) out->push(owned(gtk.tag(*rows.at(i), "name")));
}

// Reads the current folder into the list again. The entries named in the
// window's "select" state (one per line) are selected afterwards; with
// keep, those selected now are.
void refill(bool keep) {
    if (keep) {
        Vec<String<Heap>, Heap> sel = Vec::<String<Heap>, Heap>.with(Heap.new());
        selected_names(&mut sel);
        String<Heap> t = owned("");
        for (usize i = 0; i < sel.len(); i++) { t.push_str(sel.at(i)->as_str()); t.push('\n'); }
        set_state("select", t.as_str());
    }
    String<Heap> dir = cwd();
    Vec<model.Entry, Heap> es = Vec::<model.Entry, Heap>.with(Heap.new());
    i32 r = system.read_dir(dir.as_str(), SHOW_HIDDEN_now(), &mut es);
    gtk.list_clear(list());
    if (r != 0) {
        String<Heap> m = owned("");
        fmt.write_to(&mut m, "{} cannot be read: {}", dir.as_str(), sys.describe(-r));
        status(m.as_str());
        return;
    }
    Vec<String<Heap>, Heap> want = Vec::<String<Heap>, Heap>.with(Heap.new());
    String<Heap> sel = state("select");
    lines(sel.as_str(), &mut want);
    for (usize i = 0; i < es.len(); i++) {
        gtk.list_append(list(), row_for(es.at(i)));
        for (usize k = 0; k < want.len(); k++) {
            if (want.at(k)->as_str() == es.at(i)->name.as_str()) gtk.list_select(list(), gtk.list_row(list(), i));
        }
    }
    set_state("select", "");
    unsafe { STATUS_COUNT = es.len(); }
}

static usize STATUS_COUNT = 0;
bool SHOW_HIDDEN_now() { unsafe { return SHOW_HIDDEN; } }

void count_status() {
    usize n = 0;
    unsafe { n = STATUS_COUNT; }
    String<Heap> m = owned("");
    if (n == 0) {
        m.push_str("This folder is empty.");
    } else if (n == 1) {
        m.push_str("1 item");
    } else {
        fmt.write_to(&mut m, "{} items", n);
    }
    status(m.as_str());
}

extern "C" c_int refresh_later(c_void* data) {
    unsafe { REFRESH_PENDING = false; }
    refill(true);
    return 0;
}

// Something in the folder changed: read it again a moment later, once for
// a burst of changes (a copy writes many files).
extern "C" void on_folder_changed(c_void* monitor, c_void* file, c_void* other, c_int event, c_void* data) {
    unsafe {
        if (REFRESH_PENDING) return;
        REFRESH_PENDING = true;
    }
    gtk.after_ms(300, refresh_later);
}

// Shows folder path (absolute and normal). With remember, the folder shown
// before goes on the history that Back returns to.
void go(str path, bool remember) {
    sys.Info info = sys.Info{.mode = 0, .size = 0, .mtime = 0};
    i32 r = sys.file_info(path, true, &mut info);
    if (r != 0 || !sys.is_dir(info.mode)) {
        String<Heap> m = owned("");
        fmt.write_to(&mut m, "{} cannot be opened: {}", path, r != 0 ? sys.describe(-r) : "not a folder");
        status(m.as_str());
        return;
    }
    String<Heap> old = cwd();
    if (remember && old.len() > 0 && old.as_str() != path) {
        String<Heap> back = state("back");
        back.push_str(old.as_str());
        back.push('\n');
        set_state("back", back.as_str());
    }
    set_state("cwd", path);
    unsafe {
        gtk.set_entry_text(LOCATION, path);
        gtk.unwatch(MONITOR);
        MONITOR = gtk.watch_folder(path, on_folder_changed);
    }
    String<Heap> title = owned("");
    if (path == home()) {
        title.push_str("Home");
    } else if (path == "/") {
        title.push_str("Computer");
    } else {
        title.push_str(model.base(path));
    }
    title.push_str(" – Files");
    gtk.set_title(window(), title.as_str());
    hide_name_bar();
    refill(false);
    count_status();
    focus_list();
}

// Puts the keyboard in the list: on the first selected row, else the first
// row (a list box takes focus through its rows).
void focus_list() {
    Vec<c_void*, Heap> rows = Vec::<c_void*, Heap>.with(Heap.new());
    gtk.selected_rows(list(), &mut rows);
    if (rows.len() > 0) {
        gtk.focus(gtk.parent(*rows.at(0)));
        return;
    }
    c_void* r = gtk.list_row(list(), 0);
    if (r != null) gtk.focus(r);
}

// Opens an entry of the current folder, as a double click does.
void open_entry(str name, u8 kind) {
    String<Heap> p = model.join(cwd().as_str(), name);
    String<Heap> m = owned("");
    if (kind == model.FOLDER) {
        go(p.as_str(), true);
        return;
    }
    if (kind == model.APPLICATION) {
        system.run_bundle(p.as_str(), &mut m);
    } else if (kind == model.FILE) {
        system.open_file(p.as_str(), &mut m);
    } else if (kind == model.BROKEN) {
        fmt.write_to(&mut m, "{} is a link to something that does not exist.", name);
    } else {
        fmt.write_to(&mut m, "{} is a special file; Files does not open it.", name);
    }
    status(m.as_str());
}

extern "C" void on_row_activated(c_void* lb, c_void* row, c_void* data) {
    c_void* child = gtk.row_child(row);
    String<Heap> name = owned(gtk.tag(child, "name"));
    open_entry(name.as_str(), kind_of(gtk.tag(child, "kind")));
}

// ---- Navigation ---------------------------------------------------------------------

void back() {
    Vec<String<Heap>, Heap> h = Vec::<String<Heap>, Heap>.with(Heap.new());
    String<Heap> b = state("back");
    lines(b.as_str(), &mut h);
    if (h.len() == 0) { status("There is no folder to go back to."); return; }
    String<Heap> to = owned(h.at(h.len() - 1)->as_str());
    String<Heap> rest = owned("");
    for (usize i = 0; i + 1 < h.len(); i++) { rest.push_str(h.at(i)->as_str()); rest.push('\n'); }
    set_state("back", rest.as_str());
    go(to.as_str(), false);
}

void up() {
    String<Heap> c = cwd();
    if (c.as_str() == "/") return;
    String<Heap> from = owned(model.base(c.as_str()));
    String<Heap> to = owned(model.parent(c.as_str()));
    go(to.as_str(), true);
    // the folder just left is selected
    set_state("select", from.as_str());
    refill(false);
    focus_list();
}

extern "C" void on_back(c_void* b, c_void* d) { back(); }
extern "C" void on_up(c_void* b, c_void* d) { up(); }
extern "C" void on_home(c_void* b, c_void* d) { go(home(), true); }

extern "C" void on_location(c_void* e, c_void* d) {
    String<Heap> c = cwd();
    String<Heap> p = model.resolve(gtk.entry_text(e), home(), c.as_str());
    go(p.as_str(), true);
}

extern "C" void on_place(c_void* b, c_void* d) {
    String<Heap> p = owned(gtk.tag(b, "path"));
    // The applications folder is made when it is first used.
    if (gtk.tag(b, "make") == "yes") sys.make_dirs(p.as_str());
    go(p.as_str(), true);
}

// ---- Rename and new folder ------------------------------------------------------------

void hide_name_bar() {
    unsafe {
        NAMING = 0;
        if (NAME_BAR != null) gtk.visible(NAME_BAR, false);
    }
}

void show_name_bar(u8 mode, str label, str text, usize select_chars) {
    unsafe {
        NAMING = mode;
        gtk.set_text(NAME_LABEL, label);
        gtk.set_entry_text(NAME_ENTRY, text);
        gtk.visible(NAME_BAR, true);
        gtk.focus(NAME_ENTRY);
        gtk.entry_select(NAME_ENTRY, 0, select_chars);
    }
}

void start_rename() {
    Vec<String<Heap>, Heap> sel = Vec::<String<Heap>, Heap>.with(Heap.new());
    selected_names(&mut sel);
    if (sel.len() != 1) { status("Select one item to rename."); return; }
    str n = sel.at(0)->as_str();
    String<Heap> p = model.join(cwd().as_str(), n);
    set_state("rename", p.as_str());
    // The name without its extension is selected, as other file managers do.
    sys.Info info = sys.Info{.mode = 0, .size = 0, .mtime = 0};
    bool dir = sys.file_info(p.as_str(), true, &mut info) == 0 && sys.is_dir(info.mode) && !model.bundle_name(n);
    usize stem = dir ? n.len : model.extension_start(n);
    show_name_bar(1, "Re_name to:", n, chars(n.sub(0, stem)));
}

void start_new_folder() {
    String<Heap> c = cwd();
    Vec<String<Heap>, Heap> taken = Vec::<String<Heap>, Heap>.with(Heap.new());
    sys.names(c.as_str(), &mut taken);
    String<Heap> n = model.free_name("New folder", false, &taken);
    show_name_bar(2, "New _folder:", n.as_str(), chars(n.as_str()));
}

extern "C" void on_name_done(c_void* w, c_void* d) {
    u8 mode = 0;
    c_void* e = null;
    unsafe { mode = NAMING; e = NAME_ENTRY; }
    String<Heap> name = owned(gtk.entry_text(e));
    String<Heap> why = owned("");
    if (mode == 1) {
        String<Heap> p = state("rename");
        why = system.rename(p.as_str(), name.as_str());
    } else if (mode == 2) {
        String<Heap> c = cwd();
        why = system.new_folder(c.as_str(), name.as_str());
    } else {
        return;
    }
    if (why.len() > 0) { status(why.as_str()); return; }
    hide_name_bar();
    set_state("select", name.as_str());
    refill(false);
    String<Heap> m = owned("");
    fmt.write_to(&mut m, "{} {}.", mode == 1 ? "Renamed to" : "Made the folder", name.as_str());
    status(m.as_str());
    focus_list();
}

extern "C" void on_name_cancel(c_void* w, c_void* d) {
    hide_name_bar();
    focus_list();
}

extern "C" void on_rename(c_void* b, c_void* d) { start_rename(); }
extern "C" void on_new_folder(c_void* b, c_void* d) { start_new_folder(); }

// ---- Clipboard, trash, terminal -------------------------------------------------------

void to_clipboard(bool cut) {
    Vec<String<Heap>, Heap> sel = Vec::<String<Heap>, Heap>.with(Heap.new());
    selected_names(&mut sel);
    if (sel.len() == 0) { status("Select the items first."); return; }
    String<Heap> c = cwd();
    String<Heap> t = owned("");
    for (usize i = 0; i < sel.len(); i++) {
        String<Heap> p = model.join(c.as_str(), sel.at(i)->as_str());
        t.push_str(p.as_str());
        t.push('\n');
    }
    set_state("clip", t.as_str());
    set_state("clip-mode", cut ? "move" : "copy");
    String<Heap> m = owned("");
    if (sel.len() == 1) {
        fmt.write_to(&mut m, "{} {}; paste it with Ctrl+V.", sel.at(0)->as_str(), cut ? "cut" : "copied");
    } else {
        fmt.write_to(&mut m, "{} items {}; paste them with Ctrl+V.", sel.len(), cut ? "cut" : "copied");
    }
    status(m.as_str());
}

void step_status() {
    String<Heap> s = state("steps");
    Vec<String<Heap>, Heap> st = Vec::<String<Heap>, Heap>.with(Heap.new());
    lines(s.as_str(), &mut st);
    usize i = 0;
    bool mv = false;
    unsafe { i = STEP; mv = STEP_MOVE; }
    String<Heap> m = owned("");
    fmt.write_to(&mut m, "{} {} of {}…", mv ? "Moving" : "Copying", i + 1, st.len());
    status(m.as_str());
}

// Starts paste step STEP, or ends the paste when none is left.
void next_step() {
    String<Heap> s = state("steps");
    Vec<String<Heap>, Heap> st = Vec::<String<Heap>, Heap>.with(Heap.new());
    lines(s.as_str(), &mut st);
    usize i = 0;
    bool mv = false;
    unsafe { i = STEP; mv = STEP_MOVE; }
    if (i >= st.len()) {
        unsafe { BUSY = false; }
        String<Heap> errors = state("errors");
        if (mv) set_state("clip", "");
        String<Heap> pasted = state("pasted");
        set_state("select", pasted.as_str());
        refill(false);
        focus_list();
        if (errors.len() > 0) {
            status(model.trim_end(errors.as_str()));
        } else {
            String<Heap> m = owned("");
            if (st.len() == 1) {
                m.push_str(mv ? "Moved 1 item." : "Copied 1 item.");
            } else {
                fmt.write_to(&mut m, "{} {} items.", mv ? "Moved" : "Copied", st.len());
            }
            status(m.as_str());
        }
        return;
    }
    str line = st.at(i)->as_str();
    usize tab = 0;
    while (tab < line.len && line[tab] != '\t') tab++;
    Vec<String<Heap>, Heap> cmd = system.step_command(mv, line.sub(0, tab), line.sub(tab + 1, line.len));
    String<Heap> err = owned("");
    step_status();
    if (!system.run_async(&cmd, on_step_done, null, &mut err)) {
        String<Heap> e = state("errors");
        fmt.write_to(&mut e, "{} could not be started: {}\n", cmd.at(0)->as_str(), err.as_str());
        set_state("errors", e.as_str());
        unsafe { STEP++; }
        next_step();
    }
}

extern "C" void on_step_done(c_void* source, c_void* result, c_void* data) {
    String<Heap> err = owned("");
    i32 rc = system.finish(source, result, &mut err);
    if (rc != 0) {
        String<Heap> e = state("errors");
        if (err.len() > 0) {
            e.push_str(model.trim_end(err.as_str()));
        } else {
            fmt.write_to(&mut e, "A copy or move failed (status {}).", rc);
        }
        e.push('\n');
        set_state("errors", e.as_str());
    }
    unsafe { STEP++; }
    next_step();
}

void paste() {
    unsafe {
        if (BUSY) { gtk.set_text(STATUS, "A paste is still running."); return; }
    }
    String<Heap> clip = state("clip");
    Vec<String<Heap>, Heap> sources = Vec::<String<Heap>, Heap>.with(Heap.new());
    lines(clip.as_str(), &mut sources);
    if (sources.len() == 0) { status("Nothing to paste: copy (Ctrl+C) or cut (Ctrl+X) items first."); return; }
    bool mv = state("clip-mode").as_str() == "move";
    Vec<bool, Heap> dirs = Vec::<bool, Heap>.with(Heap.new());
    for (usize i = 0; i < sources.len(); i++) {
        sys.Info li = sys.Info{.mode = 0, .size = 0, .mtime = 0};
        sys.Info fi = sys.Info{.mode = 0, .size = 0, .mtime = 0};
        str s = sources.at(i)->as_str();
        dirs.push(sys.file_info(s, false, &mut li) == 0 && !sys.is_link(li.mode) &&
                  sys.file_info(s, true, &mut fi) == 0 && sys.is_dir(fi.mode));
    }
    String<Heap> c = cwd();
    Vec<String<Heap>, Heap> taken = Vec::<String<Heap>, Heap>.with(Heap.new());
    sys.names(c.as_str(), &mut taken);
    Vec<model.Step, Heap> steps = Vec::<model.Step, Heap>.with(Heap.new());
    str bad = model.plan_paste(&sources, &dirs, c.as_str(), mv, &taken, &mut steps);
    if (bad.len > 0) { status(bad); return; }
    if (steps.len() == 0) { status("The items are already in this folder."); return; }
    String<Heap> t = owned("");
    String<Heap> sel = owned("");
    for (usize i = 0; i < steps.len(); i++) {
        t.push_str(steps.at(i)->from.as_str());
        t.push('\t');
        t.push_str(steps.at(i)->to.as_str());
        t.push('\n');
        sel.push_str(model.base(steps.at(i)->to.as_str()));
        sel.push('\n');
    }
    set_state("steps", t.as_str());
    set_state("errors", "");
    gtk.list_unselect_all(list());
    // the pasted items are selected when the list is read again
    set_state("pasted", sel.as_str());
    unsafe {
        BUSY = true;
        STEP = 0;
        STEP_MOVE = mv;
    }
    next_step();
}

void trash() {
    Vec<String<Heap>, Heap> sel = Vec::<String<Heap>, Heap>.with(Heap.new());
    selected_names(&mut sel);
    if (sel.len() == 0) { status("Select the items to move to the trash."); return; }
    String<Heap> c = cwd();
    usize done = 0;
    String<Heap> errors = owned("");
    for (usize i = 0; i < sel.len(); i++) {
        String<Heap> p = model.join(c.as_str(), sel.at(i)->as_str());
        String<Heap> why = system.trash(p.as_str());
        if (why.len() > 0) {
            fmt.write_to(&mut errors, "{}: {} ", sel.at(i)->as_str(), why.as_str());
        } else {
            done++;
        }
    }
    refill(false);
    if (errors.len() > 0) { status(model.trim_end(errors.as_str())); return; }
    String<Heap> m = owned("");
    if (done == 1) {
        m.push_str("Moved 1 item to the trash.");
    } else {
        fmt.write_to(&mut m, "Moved {} items to the trash.", done);
    }
    status(m.as_str());
}

extern "C" void on_open(c_void* b, c_void* d) {
    Vec<c_void*, Heap> rows = Vec::<c_void*, Heap>.with(Heap.new());
    gtk.selected_rows(list(), &mut rows);
    if (rows.len() != 1) { status("Select one item to open."); return; }
    String<Heap> name = owned(gtk.tag(*rows.at(0), "name"));
    open_entry(name.as_str(), kind_of(gtk.tag(*rows.at(0), "kind")));
}
extern "C" void on_copy(c_void* b, c_void* d) { to_clipboard(false); }
extern "C" void on_cut(c_void* b, c_void* d) { to_clipboard(true); }
extern "C" void on_paste(c_void* b, c_void* d) { paste(); }
extern "C" void on_trash(c_void* b, c_void* d) { trash(); }
extern "C" void on_terminal(c_void* b, c_void* d) {
    String<Heap> c = cwd();
    String<Heap> why = system.terminal_here(c.as_str());
    if (why.len() > 0) {
        String<Heap> m = owned("The terminal could not be started: ");
        m.push_str(why.as_str());
        status(m.as_str());
    }
}

extern "C" void on_hidden(c_void* b, c_void* d) {
    bool on = gtk.toggle_active(b);
    unsafe { SHOW_HIDDEN = on; }
    refill(true);
    count_status();
}

// ---- Keys ---------------------------------------------------------------------------------

extern "C" c_int key_copy(c_void* w, c_void* a, c_void* d) { to_clipboard(false); return 1; }
extern "C" c_int key_cut(c_void* w, c_void* a, c_void* d) { to_clipboard(true); return 1; }
extern "C" c_int key_paste(c_void* w, c_void* a, c_void* d) { paste(); return 1; }
extern "C" c_int key_trash(c_void* w, c_void* a, c_void* d) { trash(); return 1; }
extern "C" c_int key_rename(c_void* w, c_void* a, c_void* d) { start_rename(); return 1; }
extern "C" c_int key_back(c_void* w, c_void* a, c_void* d) { back(); return 1; }
extern "C" c_int key_up(c_void* w, c_void* a, c_void* d) { up(); return 1; }
extern "C" c_int key_home(c_void* w, c_void* a, c_void* d) { go(home(), true); return 1; }
extern "C" c_int key_refresh(c_void* w, c_void* a, c_void* d) { refill(true); count_status(); return 1; }
extern "C" c_int key_escape(c_void* w, c_void* a, c_void* d) {
    u8 n = 0;
    unsafe { n = NAMING; }
    if (n == 0) return 0;
    hide_name_bar();
    focus_list();
    return 1;
}
extern "C" c_int key_location(c_void* w, c_void* a, c_void* d) {
    unsafe {
        gtk.focus(LOCATION);
        gtk.entry_select(LOCATION, 0, chars(gtk.entry_text(LOCATION)));
    }
    return 1;
}
extern "C" c_int key_hidden(c_void* w, c_void* a, c_void* d) {
    unsafe { gtk.set_toggle_active(HIDDEN, !gtk.toggle_active(HIDDEN)); }
    return 1;
}

// ---- The window ---------------------------------------------------------------------------

c_void* place(c_void* box, str title, str path, bool make) {
    c_void* b = gtk.button(title, on_place, null);
    gtk.css_class(b, "flat");
    gtk.css_class(b, "qs-place");
    gtk.button_text_left(b);
    gtk.set_tag(b, "path", path);
    gtk.set_tag(b, "make", make ? "yes" : "no");
    gtk.tooltip(b, path);
    gtk.append(box, b);
    return b;
}

// Home, Documents, Downloads (where they exist), Applications (the user's
// Quasar applications folder: what is put there appears in the launcher)
// and Computer.
c_void* places() {
    c_void* box = gtk.vbox(2);
    gtk.margins(box, 8);
    gtk.width(box, 170);
    c_void* h = gtk.label("Places");
    gtk.css_class(h, "qs-subheading");
    gtk.append(box, h);
    str hm = home();
    place(box, "Home", hm, false);
    String<Heap> dirs = owned("");
    String<Heap> conf = owned(hm);
    conf.push_str("/.config/user-dirs.dirs");
    if (sys.env("XDG_CONFIG_HOME") is some(x)) {
        conf = owned(x);
        conf.push_str("/user-dirs.dirs");
    }
    result<String<Heap>, fs.Error> rd = fs.read_to_string(conf.as_str());
    if (rd is ok(t)) dirs = owned(t.as_str());
    str[2] keys = {"XDG_DOCUMENTS_DIR", "XDG_DOWNLOAD_DIR"};
    str[2] titles = {"Documents", "Downloads"};
    str[2] plain = {"Documents", "Downloads"};
    for (usize i = 0; i < 2; i++) {
        String<Heap> d = model.user_dir(dirs.as_str(), keys[i], hm);
        if (d.len() == 0) d = model.join(hm, plain[i]);
        if (sys.exists(d.as_str())) place(box, titles[i], d.as_str(), false);
    }
    String<Heap> apps = model.join(hm, ".local/share/quasar/Applications");
    place(box, "Applications", apps.as_str(), true);
    place(box, "Computer", "/", false);
    return box;
}

c_void* header_label(str text, c_int w) {
    c_void* l = gtk.short_label(text, false);
    gtk.css_class(l, "qs-column");
    if (w > 0) gtk.width(l, w);
    return l;
}

void build(c_void* app) {
    c_void* win = gtk.window(app, "Files", 960, 620);
    unsafe { WINDOW = win; }
    c_void* outer = gtk.vbox(0);

    // tool bar
    c_void* bar = gtk.hbox(6);
    gtk.margins(bar, 8);
    gtk.append(bar, gtk.button("_Back", on_back, null));
    gtk.append(bar, gtk.button("_Up", on_up, null));
    gtk.append(bar, gtk.button("Ho_me", on_home, null));
    c_void* loc = gtk.entry();
    gtk.hexpand(loc);
    gtk.connect_2(loc, c"activate", on_location, null);
    gtk.append(bar, gtk.mnemonic_label("_Location", loc));
    gtk.append(bar, loc);
    gtk.append(bar, gtk.button("New _folder", on_new_folder, null));
    gtk.append(bar, gtk.button("Term_inal", on_terminal, null));
    gtk.append(outer, bar);
    gtk.append(outer, gtk.separator(gtk.HORIZONTAL));

    c_void* main = gtk.hbox(0);
    gtk.append(main, places());
    gtk.append(main, gtk.separator(gtk.VERTICAL));
    c_void* right = gtk.vbox(0);
    gtk.hexpand(right);

    c_void* head = gtk.hbox(12);
    gtk.margins(head, 4);
    gtk.css_class(head, "qs-columns");
    c_void* hn = header_label("Name", 0);
    gtk.hexpand(hn);
    gtk.append(head, hn);
    gtk.append(head, header_label("Kind", 200));
    gtk.append(head, header_label("Size", 90));
    gtk.append(head, header_label("Modified", 140));
    gtk.append(right, head);

    c_void* lb = gtk.list_box();
    gtk.css_class(lb, "qs-files");
    gtk.connect_3(lb, c"row-activated", on_row_activated, null);
    c_void* sw = gtk.scrolled(lb);
    gtk.hexpand(sw);
    gtk.vexpand(sw);
    gtk.append(right, sw);

    // rename / new folder bar, hidden until used
    c_void* nb = gtk.hbox(6);
    gtk.margins(nb, 8);
    c_void* ne = gtk.entry();
    gtk.hexpand(ne);
    gtk.connect_2(ne, c"activate", on_name_done, null);
    c_void* nl = gtk.mnemonic_label("Re_name to:", ne);
    gtk.append(nb, nl);
    gtk.append(nb, ne);
    gtk.append(nb, gtk.button("_Done", on_name_done, null));
    gtk.append(nb, gtk.button("Cance_l", on_name_cancel, null));
    gtk.visible(nb, false);
    gtk.append(right, nb);

    // actions
    c_void* acts = gtk.hbox(6);
    gtk.margins(acts, 8);
    gtk.append(acts, gtk.button("_Open", on_open, null));
    gtk.append(acts, gtk.button("_Copy", on_copy, null));
    gtk.append(acts, gtk.button("Cu_t", on_cut, null));
    gtk.append(acts, gtk.button("_Paste", on_paste, null));
    gtk.append(acts, gtk.button("_Rename", on_rename, null));
    gtk.append(acts, gtk.button("Move to Tr_ash", on_trash, null));
    c_void* hid = gtk.toggle("_Hidden files");
    gtk.on_toggled(hid, on_hidden);
    gtk.append(acts, hid);
    gtk.append(right, gtk.separator(gtk.HORIZONTAL));
    gtk.append(right, acts);

    gtk.append(main, right);
    gtk.append(outer, main);
    c_void* st = gtk.label("");
    gtk.css_class(st, "qs-status");
    gtk.margins(st, 8);
    gtk.append(outer, gtk.separator(gtk.HORIZONTAL));
    gtk.append(outer, st);
    gtk.set_child(win, outer);

    gtk.shortcut(win, "<Control>c", key_copy);
    gtk.shortcut(win, "<Control>x", key_cut);
    gtk.shortcut(win, "<Control>v", key_paste);
    gtk.shortcut(win, "Delete", key_trash);
    gtk.shortcut(win, "F2", key_rename);
    gtk.shortcut(win, "<Alt>Left", key_back);
    gtk.shortcut(win, "<Alt>Up", key_up);
    gtk.shortcut(win, "BackSpace", key_up);
    gtk.shortcut(win, "<Alt>Home", key_home);
    gtk.shortcut(win, "F5", key_refresh);
    gtk.shortcut(win, "<Control>r", key_refresh);
    gtk.shortcut(win, "<Control>l", key_location);
    gtk.shortcut(win, "<Control>h", key_hidden);
    gtk.shortcut(win, "Escape", key_escape);

    unsafe {
        LIST = lb;
        LOCATION = loc;
        STATUS = st;
        NAME_BAR = nb;
        NAME_LABEL = nl;
        NAME_ENTRY = ne;
        HIDDEN = hid;
    }
    restyle();
}

extern "C" c_int on_command_line(c_void* app, c_void* cmdline, c_void* data) {
    Vec<String<Heap>, Heap> args = Vec::<String<Heap>, Heap>.with(Heap.new());
    gtk.command_line_args(cmdline, &mut args);
    c_void* win = null;
    bool first = false;
    unsafe {
        if (WINDOW == null) { build(app); first = true; }
        win = WINDOW;
    }
    // each start takes the session's appearance as it is now
    if (!first) restyle();
    gtk.present(win);
    // main passes the folder as an absolute path; without one the running
    // window stays where it is, and a new one opens at home.
    if (args.len() > 1) {
        go(args.at(1)->as_str(), !first);
    } else if (first) {
        go(home(), false);
    }
    return 0;
}

public i32 run(const Vec<String<Heap>, Heap>& args) {
    c_void* app = gtk.application(app_id(), gtk.APPLICATION_HANDLES_COMMAND_LINE);
    gtk.connect_cmdline(app, on_command_line);
    i32 st = gtk.run_app(app, args);
    gtk.unref(app);
    return st;
}
