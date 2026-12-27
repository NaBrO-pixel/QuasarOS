// desktop.launcher.system: where QuasarOS Launcher's applications come
// from, and how it starts one (docs/DESKTOP.md DD-11):
//   - desktop entries through GIO (g_app_info_get_all), keeping those
//     g_app_info_should_show accepts (NoDisplay, Hidden, OnlyShowIn and
//     NotShowIn against XDG_CURRENT_DESKTOP, TryExec), as other launchers
//     do;
//   - macOS bundles from `quasar list --tsv` (desktop.launcher.model.join);
//   - usage counts from $XDG_STATE_HOME/quasaros/launcher-uses (default
//     ~/.local/state/quasaros/launcher-uses).
// A native application is started with g_app_info_launch. A macOS
// application, with or without an entry, runs with `quasar run BUNDLE`, a
// command-line one in foot under its own app ID, as Files starts bundles
// (desktop.files.system.bundle_command): through its entry it would get
// whatever app ID the terminal GIO picks gives it. A graphical one (DD-12)
// runs on its own; AppKit gives its windows the same app ID.
// Every unsafe call of this module is a GIO call or reads GIO's data.
@mode(controlled) module desktop.launcher.system;
import core.ffi;
import std.fs;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.entries.entry;
import desktop.launcher.model;
import desktop.files.system as files;

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

extern "C" {
    void g_free(c_void* p);
    void g_object_unref(c_void* obj);
    void g_list_free(c_void* list);
    void g_error_free(c_void* err);
    c_void* g_app_info_get_all();
    c_int g_app_info_should_show(c_void* info);
    const c_char* g_app_info_get_id(c_void* info);
    const c_char* g_app_info_get_name(c_void* info);
    const c_char* g_desktop_app_info_get_generic_name(c_void* info);
    const c_char** g_desktop_app_info_get_keywords(c_void* info);
    c_void* g_desktop_app_info_get_string(c_void* info, const c_char* key);
    c_void* g_desktop_app_info_new(const c_char* desktop_id);
    c_void* g_app_info_get_icon(c_void* info);
    const c_char* g_desktop_app_info_get_startup_wm_class(c_void* info);
    c_void* g_icon_to_string(c_void* icon);
    c_int g_app_info_launch(c_void* info, c_void* files, c_void* context, c_void** error);
}

constexpr usize TEXT_MAX = 4096;

const c_char* cstr(str s, u8[TEXT_MAX]& buf) {
    usize n = s.len < TEXT_MAX - 1 ? s.len : TEXT_MAX - 1;
    for (usize i = 0; i < n; i++) {
        if (s[i] == 0) { n = i; break; }
        (*buf)[i] = s[i];
    }
    (*buf)[n] = 0;
    return ptr_cast::<const c_char*>(&(*buf)[0]);
}

str<'static> text(const c_char* p) {
    if (p == null) return "";
    unsafe { return ffi.to_str(p); }
}

// The desktop entries GIO lists and would show, appended to out.
public void entries(Vec<model.App, Heap>& out) {
    u8[TEXT_MAX] k = {};
    unsafe {
        c_void* first = g_app_info_get_all();
        c_void* l = first;
        // struct GList { gpointer data; GList* next; GList* prev; }
        while (l != null) {
            c_void* info = *ptr_from_addr::<c_void*>(addr(l));
            l = *ptr_from_addr::<c_void*>(addr(l) + 8);
            if (g_app_info_should_show(info) != 0) {
                String<Heap> kw = owned("");
                const c_char** words = g_desktop_app_info_get_keywords(info);
                if (words != null) {
                    usize i = 0;
                    while (true) {
                        const c_char* w = *ptr_from_addr::<const c_char*>(addr(words) + 8 * i);
                        if (w == null) break;
                        kw.push_str(ffi.to_str(w));
                        kw.push(';');
                        i++;
                    }
                }
                String<Heap> bundle = owned("");
                c_void* b = g_desktop_app_info_get_string(info, cstr("X-Quasar-Bundle", &mut k));
                if (b != null) {
                    bundle.push_str(ffi.to_str(ptr_cast::<const c_char*>(b)));
                    g_free(b);
                }
                model.App a = model.app(text(g_app_info_get_id(info)), text(g_app_info_get_name(info)),
                                        text(g_desktop_app_info_get_generic_name(info)), kw.as_str(), bundle.as_str());
                a.wm_class.push_str(text(g_desktop_app_info_get_startup_wm_class(info)));
                c_void* icon = g_app_info_get_icon(info);  // owned by info
                if (icon != null) {
                    c_void* t = g_icon_to_string(icon);
                    if (t != null) {
                        a.icon.push_str(ffi.to_str(ptr_cast::<const c_char*>(t)));
                        g_free(t);
                    }
                }
                out->push(a);
            }
            g_object_unref(info);
        }
        g_list_free(first);
    }
}

// The bundles Quasar lists. 0; 127 when quasar is not installed; another
// exit status of `quasar list --tsv`. bad counts lines that were not rows.
public i32 bundles(Vec<entry.Row, Heap>& out, usize& bad) {
    *bad = 0;
    if (!files.installed("quasar")) return 127;
    String<Heap> t = owned("");
    i32 st = sys.run("quasar list --tsv 2>/dev/null", &mut t);
    if (st != 0) return st;
    *bad = model.parse_rows(t.as_str(), out);
    return 0;
}

// The usage file's path, or false without HOME.
public bool uses_path(String<Heap>& out) {
    out->clear();
    if (sys.env("XDG_STATE_HOME") is some(s)) {
        if (s[0] == '/') {
            out->push_str(s);
            out->push_str("/quasaros/launcher-uses");
            return true;
        }
    }
    if (sys.env("HOME") is some(h)) {
        out->push_str(h);
        out->push_str("/.local/state/quasaros/launcher-uses");
        return true;
    }
    return false;
}

// The usage counts (none when the file is missing or unreadable).
public void uses(Vec<model.Use, Heap>& out) {
    String<Heap> path = owned("");
    if (!uses_path(&mut path)) return;
    result<String<Heap>, fs.Error> r = fs.read_to_string(path.as_str());
    if (r is ok(t)) model.parse_uses(t.as_str(), out);
}

// Counts a start of id: writes a temporary file and renames it over the
// old one. 0, or -errno.
public i32 count_use(str id) {
    Vec<model.Use, Heap> list = Vec::<model.Use, Heap>.with(Heap.new());
    uses(&mut list);
    model.bump(&mut list, id);
    String<Heap> path = owned("");
    if (!uses_path(&mut path)) return -2;
    usize slash = 0;
    for (usize i = 0; i < path.len(); i++) if (path.as_str()[i] == '/') slash = i;
    i32 d = sys.make_dirs(path.as_str().sub(0, slash));
    if (d < 0) return d;
    String<Heap> tmp = owned(path.as_str());
    tmp.push_str(".tmp");
    String<Heap> t = model.format_uses(&list);
    auto w = fs.write_file(tmp.as_str(), t.as_str());
    if (w is err(e)) return -e.code;
    return sys.move(tmp.as_str(), path.as_str());
}

// Everything the launcher offers: entries, bundles joined, usage counts.
// warning gets a sentence when Quasar's list could not be read.
public void all(Vec<model.App, Heap>& out, String<Heap>& warning) {
    entries(out);
    Vec<entry.Row, Heap> rows = Vec::<entry.Row, Heap>.with(Heap.new());
    usize bad = 0;
    i32 st = bundles(&mut rows, &mut bad);
    if (st != 0 && st != 127) {
        warning->push_str("'quasar list --tsv' failed; macOS applications are not shown");
    } else if (bad > 0) {
        warning->push_str("'quasar list --tsv' printed lines that are not six or seven tab-separated fields; they are skipped");
    }
    model.join(out, &rows);
    Vec<model.Use, Heap> u = Vec::<model.Use, Heap>.with(Heap.new());
    uses(&mut u);
    model.apply_uses(out, &u);
}

// Starts a. 0, or 1 with the reason in message.
public i32 launch(const model.App& a, String<Heap>& message) {
    if (!model.runnable(a)) {
        String<Heap> r = model.reason(a);
        message->push_str(r.as_str());
        return 1;
    }
    str id = a->id.as_str();
    if (model.macos(a)) return files.run_bundle_as(a->bundle.as_str(), a->identifier.as_str(), a->graphical, message);
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* info = g_desktop_app_info_new(cstr(id, &mut b));
        if (info == null) {
            message->push_str("No desktop entry has the ID ");
            message->push_str(id);
            message->push('.');
            return 1;
        }
        c_void* err = null;
        c_int ok = g_app_info_launch(info, null, null, &mut err);
        g_object_unref(info);
        if (ok == 0) {
            message->push_str("Could not start ");
            message->push_str(a->name.as_str());
            message->push_str(": ");
            if (err != null) {
                // struct GError { GQuark domain; gint code; gchar* message; }
                message->push_str(ffi.to_str(*ptr_from_addr::<c_char*>(addr(err) + 8)));
                g_error_free(err);
            }
            return 1;
        }
    }
    message->push_str("Started ");
    message->push_str(a->name.as_str());
    message->push('.');
    return 0;
}
