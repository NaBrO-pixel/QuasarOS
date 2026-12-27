// desktop.files.system: how QuasarOS Files reads folders and acts on files
// (docs/DESKTOP.md DD-10). Folders are read with readdir(3) and stat(2)
// (desktop.common.sys); the rest goes through GLib's GIO, which Files links
// for GTK anyway:
//   - the type of a file, its description and its default application come
//     from shared-mime-info and the desktop entries' MimeType lines
//     (g_content_type_*, g_app_info_*), as in every freedesktop.org desktop;
//   - "Move to Trash" is g_file_trash (the freedesktop.org trash
//     specification: ~/.local/share/Trash);
//   - copies and moves run cp and mv from coreutils (GSubprocess), so that
//     folders, links and permissions are handled as the shell does;
//   - a macOS application is started in a foot terminal with
//     `quasar run BUNDLE`, under the app ID of its identifier as
//     `quasar list` reports it (docs/DESKTOP.md DD-11).
// Every unsafe call of this module is a GIO call or reads a GError.
@mode(controlled) module desktop.files.system;
import core.ffi;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.files.model;
import desktop.entries.entry;

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

public constexpr c_int SUBPROCESS_STDOUT_SILENCE = 8;
public constexpr c_int SUBPROCESS_STDERR_PIPE = 16;

extern "C" {
    c_void* g_strdup(const c_char* s);
    void g_free(c_void* p);
    void g_object_unref(c_void* obj);
    void g_error_free(c_void* err);
    c_void* g_find_program_in_path(const c_char* program);
    c_void* g_file_new_for_path(const c_char* path);
    c_int g_file_trash(c_void* file, c_void* cancellable, c_void** error);
    c_void* g_content_type_guess(const c_char* filename, const u8* data, usize size, c_int* uncertain);
    c_void* g_content_type_get_description(const c_char* type);
    c_void* g_app_info_get_default_for_type(const c_char* type, c_int must_support_uris);
    const c_char* g_app_info_get_name(c_void* info);
    c_void* g_filename_to_uri(const c_char* filename, const c_char* hostname, c_void** error);
    c_int g_app_info_launch_default_for_uri(const c_char* uri, c_void* context, c_void** error);
    c_void* g_subprocess_launcher_new(c_int flags);
    void g_subprocess_launcher_set_cwd(c_void* launcher, const c_char* cwd);
    c_void* g_subprocess_launcher_spawnv(c_void* launcher, const c_char** argv, c_void** error);
    c_int g_subprocess_communicate_utf8(c_void* sp, const c_char* input, c_void* cancellable,
                                        c_void** out, c_void** err, c_void** error);
    void g_subprocess_communicate_utf8_async(c_void* sp, const c_char* input, c_void* cancellable,
                                             @callconv(c) void fn(c_void*, c_void*, c_void*) done, c_void* data);
    c_int g_subprocess_communicate_utf8_finish(c_void* sp, c_void* result, c_void** out, c_void** err, c_void** error);
    c_int g_subprocess_get_if_exited(c_void* sp);
    c_int g_subprocess_get_exit_status(c_void* sp);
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

// Appends a GLib-allocated string to out and frees it.
void take(c_void* p, String<Heap>& out) {
    if (p == null) return;
    unsafe {
        out->push_str(ffi.to_str(ptr_cast::<const c_char*>(p)));
        g_free(p);
    }
}

// Appends the message of a GError to out and frees it.
void take_error(c_void* err, String<Heap>& out) {
    if (err == null) return;
    unsafe {
        // struct GError { GQuark domain; gint code; gchar* message; }
        c_char** m = ptr_from_addr::<c_char*>(addr(err) + 8);
        out->push_str(ffi.to_str(*m));
        g_error_free(err);
    }
}

// Whether program is in PATH.
public bool installed(str program) {
    u8[TEXT_MAX] b = {};
    unsafe {
        c_void* p = g_find_program_in_path(cstr(program, &mut b));
        if (p == null) return false;
        g_free(p);
        return true;
    }
}

// ---- Reading a folder -------------------------------------------------------

// The entries of folder dir, sorted (model.sort); hidden ones only when
// all. A link is described by what it points to. 0, or -errno when dir
// cannot be read.
public i32 read_dir(str dir, bool all, Vec<model.Entry, Heap>& out) {
    out->clear();
    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    i32 r = sys.names(dir, &mut names);
    if (r != 0) return r;
    for (usize i = 0; i < names.len(); i++) {
        str name = names.at(i)->as_str();
        if (!all && model.hidden(name)) continue;
        String<Heap> p = model.join(dir, name);
        sys.Info info = sys.Info{.mode = 0, .size = 0, .mtime = 0};
        if (sys.file_info(p.as_str(), false, &mut info) != 0) continue;  // gone meanwhile
        bool link = sys.is_link(info.mode);
        if (link && sys.file_info(p.as_str(), true, &mut info) != 0) {
            out->push(model.entry(name, model.BROKEN, 0, info.mtime, true));
            continue;
        }
        u8 kind = model.OTHER;
        u64 size = 0;
        if (sys.is_dir(info.mode)) {
            kind = model.FOLDER;
            if (model.bundle_name(name)) {
                String<Heap> plist = model.join(p.as_str(), "Contents/Info.plist");
                if (sys.exists(plist.as_str())) kind = model.APPLICATION;
            }
        } else if (sys.is_file(info.mode)) {
            kind = model.FILE;
            size = info.size;
        }
        out->push(model.entry(name, kind, size, info.mtime, link));
    }
    model.sort(out);
    return 0;
}

// The content type of a file, guessed from its name alone (reading every
// file of a large folder would be slow): "text/plain".
public String<Heap> content_type(str name) {
    String<Heap> t = owned("");
    u8[TEXT_MAX] b = {};
    unsafe { take(g_content_type_guess(cstr(name, &mut b), null, 0, null), &mut t); }
    return t;
}

// What a file of this name is, as shared-mime-info describes its type:
// "plain text document".
public String<Heap> file_description(str name) {
    String<Heap> t = content_type(name);
    String<Heap> d = owned("");
    u8[TEXT_MAX] b = {};
    unsafe { take(g_content_type_get_description(cstr(t.as_str(), &mut b)), &mut d); }
    return d;
}

// The Kind column of an entry.
// A link says so: "Folder (link)".
public String<Heap> describe(const model.Entry& e) {
    String<Heap> d = owned("");
    if (e->kind == model.FOLDER) {
        d.push_str("Folder");
    } else if (e->kind == model.APPLICATION) {
        d.push_str("macOS application");
    } else if (e->kind == model.BROKEN) {
        return owned("Broken link");
    } else if (e->kind == model.OTHER) {
        d.push_str("Special file");
    } else {
        d = file_description(e->name.as_str());
    }
    if (e->link) d.push_str(" (link)");
    return d;
}

// ---- Opening ------------------------------------------------------------------

// Opens the file at path with the default application for its type.
// message tells what happened. 0, or 1 when there is no such application
// or it could not be started.
public i32 open_file(str path, String<Heap>& message) {
    message->clear();
    String<Heap> t = content_type(model.base(path));
    u8[TEXT_MAX] b = {};
    c_void* app = null;
    unsafe { app = g_app_info_get_default_for_type(cstr(t.as_str(), &mut b), 0); }
    if (app == null) {
        String<Heap> d = file_description(model.base(path));
        message->push_str("No application is set to open files of type \"");
        message->push_str(d.as_str());
        message->push_str("\".");
        return 1;
    }
    String<Heap> name = owned("");
    unsafe {
        name.push_str(ffi.to_str(g_app_info_get_name(app)));
        g_object_unref(app);
    }
    c_void* err = null;
    String<Heap> uri = owned("");
    unsafe { take(g_filename_to_uri(cstr(path, &mut b), null, &mut err), &mut uri); }
    if (err != null) {
        take_error(err, message);
        return 1;
    }
    c_int ok = 0;
    unsafe { ok = g_app_info_launch_default_for_uri(cstr(uri.as_str(), &mut b), null, &mut err); }
    if (ok == 0) {
        message->push_str(name.as_str());
        message->push_str(" could not be started: ");
        take_error(err, message);
        return 1;
    }
    message->push_str("Opened ");
    message->push_str(model.base(path));
    message->push_str(" with ");
    message->push_str(name.as_str());
    message->push('.');
    return 0;
}

// Starts argv (argv[0] looked up in PATH) in cwd, detached: Files does not
// wait for it. "" or why it could not be started.
public String<Heap> start(const Vec<String<Heap>, Heap>& argv, str cwd) {
    String<Heap> why = owned("");
    c_void* sp = spawn(argv, cwd, 0, &mut why);
    if (sp != null) unsafe { g_object_unref(sp); }
    return why;
}

// A GSubprocess running argv in cwd with flags, or null (why says why).
c_void* spawn(const Vec<String<Heap>, Heap>& argv, str cwd, c_int flags, String<Heap>& why) {
    c_void*[64] ptrs = {};
    usize count = argv->len() < 63 ? argv->len() : 63;
    for (usize i = 0; i < count; i++) {
        u8[TEXT_MAX] b = {};
        unsafe { ptrs[i] = g_strdup(cstr(argv->at(i)->as_str(), &mut b)); }
    }
    ptrs[count] = null;
    c_void* err = null;
    c_void* sp = null;
    u8[TEXT_MAX] c = {};
    unsafe {
        c_void* l = g_subprocess_launcher_new(flags);
        if (cwd.len > 0) g_subprocess_launcher_set_cwd(l, cstr(cwd, &mut c));
        sp = g_subprocess_launcher_spawnv(l, ptr_cast::<const c_char**>(&mut ptrs[0]), &mut err);
        g_object_unref(l);
        for (usize i = 0; i < count; i++) g_free(ptrs[i]);
    }
    if (sp == null) take_error(err, why);
    return sp;
}

// The command that runs the bundle at path: a graphical application
// (DD-12) on its own (AppKit gives its windows the app ID of its
// identifier); a command-line one in a terminal that stays open after the
// program ends, so that its output can be read, under the app ID of the
// bundle's identifier (desktop.entries.entry.terminal).
public Vec<String<Heap>, Heap> bundle_command(str path, str identifier, bool graphical) {
    Vec<String<Heap>, Heap> a = Vec::<String<Heap>, Heap>.with(Heap.new());
    if (!graphical) entry.terminal(identifier, model.app_title(model.base(path)), &mut a);
    a.push(owned("quasar"));
    a.push(owned("run"));
    a.push(owned(path));
    return a;
}

// The row `quasar list --tsv` gives the bundle at path into out: false
// when Quasar does not list it (a bundle outside its applications
// folders).
public bool row_of(str path, entry.Row& out) {
    String<Heap> t = owned("");
    if (sys.run("quasar list --tsv 2>/dev/null", &mut t) != 0) return false;
    str all = t.as_str();
    usize start = 0;
    for (usize i = 0; i <= all.len; i++) {
        if (i < all.len && all[i] != '\n') continue;
        entry.Row r = entry.empty_row();
        if (entry.parse_row(all.sub(start, i), &mut r) && r.bundle.as_str() == path) {
            *out = r;
            return true;
        }
        start = i + 1;
    }
    return false;
}

// The identifier `quasar list --tsv` gives the bundle at path, or "" when
// Quasar does not list it or it has none.
public String<Heap> identifier_of(str path) {
    entry.Row r = entry.empty_row();
    if (!row_of(path, &mut r)) return owned("");
    return owned(r.id.as_str());
}

// Starts the macOS application at path with Quasar. 0, or 1 (message
// says why).
public i32 run_bundle(str path, String<Heap>& message) {
    message->clear();
    if (!installed("quasar")) {
        message->push_str("Quasar is not installed (package quasar-emulator).");
        return 1;
    }
    entry.Row r = entry.empty_row();
    bool listed = row_of(path, &mut r);
    return run_bundle_as(path, listed ? r.id.as_str() : "", listed && r.graphical, message);
}

// run_bundle, when the bundle's identifier and kind are known already.
public i32 run_bundle_as(str path, str identifier, bool graphical, String<Heap>& message) {
    message->clear();
    if (!installed("quasar")) {
        message->push_str("Quasar is not installed (package quasar-emulator).");
        return 1;
    }
    if (!graphical && !installed("foot")) {
        message->push_str("The terminal, foot, is not installed.");
        return 1;
    }
    Vec<String<Heap>, Heap> a = bundle_command(path, identifier, graphical);
    String<Heap> why = start(&a, model.parent(path));
    if (why.len() > 0) {
        message->push_str("Quasar could not be started: ");
        message->push_str(why.as_str());
        return 1;
    }
    message->push_str("Started ");
    message->push_str(model.app_title(model.base(path)));
    message->push_str(" with Quasar.");
    return 0;
}

// Opens a terminal in folder dir.
public String<Heap> terminal_here(str dir) {
    Vec<String<Heap>, Heap> a = Vec::<String<Heap>, Heap>.with(Heap.new());
    a.push(owned("foot"));
    return start(&a, dir);
}

// ---- Changing files ---------------------------------------------------------------

// The command of a paste step: cp -a or mv, onto exactly to (-T: never
// into a folder of that name), and never over something that appeared
// there meanwhile (-n).
public Vec<String<Heap>, Heap> step_command(bool move, str from, str to) {
    Vec<String<Heap>, Heap> a = Vec::<String<Heap>, Heap>.with(Heap.new());
    if (move) {
        a.push(owned("mv"));
    } else {
        a.push(owned("cp"));
        a.push(owned("-a"));
    }
    a.push(owned("-n"));
    a.push(owned("-T"));
    a.push(owned("--"));
    a.push(owned(from));
    a.push(owned(to));
    return a;
}

// Runs argv and waits. Its standard error goes to err. The exit status,
// or -1 when it could not be started (err says why).
public i32 run_wait(const Vec<String<Heap>, Heap>& argv, String<Heap>& err) {
    err->clear();
    c_void* sp = spawn(argv, "", SUBPROCESS_STDOUT_SILENCE | SUBPROCESS_STDERR_PIPE, err);
    if (sp == null) return -1;
    c_void* e = null;
    c_void* gerr = null;
    i32 st = -1;
    unsafe {
        c_int ok = g_subprocess_communicate_utf8(sp, null, null, null, &mut e, &mut gerr);
        take(e, err);
        if (ok == 0) {
            take_error(gerr, err);
        } else if (g_subprocess_get_if_exited(sp) != 0) {
            st = i32(g_subprocess_get_exit_status(sp));
        }
        g_object_unref(sp);
    }
    return st;
}

// The type of the function called when a command started with run_async
// ends (GAsyncReadyCallback: source object, result, data).
public typedef @callconv(c) void fn(c_void*, c_void*, c_void*) Done;

// Starts argv; done runs in GLib's main loop when it ends, and calls
// finish. false when it could not be started (err says why).
public bool run_async(const Vec<String<Heap>, Heap>& argv, Done done, c_void* data, String<Heap>& err) {
    err->clear();
    c_void* sp = spawn(argv, "", SUBPROCESS_STDOUT_SILENCE | SUBPROCESS_STDERR_PIPE, err);
    if (sp == null) return false;
    unsafe { g_subprocess_communicate_utf8_async(sp, null, null, done, data); }
    return true;
}

// In done: the command's exit status (-1 when it was killed), its standard
// error in err. Releases the subprocess.
public i32 finish(c_void* source, c_void* result, String<Heap>& err) {
    err->clear();
    c_void* e = null;
    c_void* gerr = null;
    i32 st = -1;
    unsafe {
        c_int ok = g_subprocess_communicate_utf8_finish(source, result, null, &mut e, &mut gerr);
        take(e, err);
        if (ok == 0) {
            take_error(gerr, err);
        } else if (g_subprocess_get_if_exited(source) != 0) {
            st = i32(g_subprocess_get_exit_status(source));
        }
        g_object_unref(source);
    }
    return st;
}

// Moves path to the trash. "" or why it could not.
public String<Heap> trash(str path) {
    String<Heap> why = owned("");
    u8[TEXT_MAX] b = {};
    c_void* err = null;
    unsafe {
        c_void* f = g_file_new_for_path(cstr(path, &mut b));
        c_int ok = g_file_trash(f, null, &mut err);
        g_object_unref(f);
        if (ok == 0) take_error(err, &mut why);
    }
    return why;
}

String<Heap> errno_text(i32 r) { return owned(sys.describe(-r)); }

// Makes folder name in dir. "" or why not.
public String<Heap> new_folder(str dir, str name) {
    str bad = model.check_name(name);
    if (bad.len > 0) return owned(bad);
    String<Heap> p = model.join(dir, name);
    i32 r = sys.make_dir(p.as_str());
    if (r == -17) {
        String<Heap> m = owned("There is already an item named \"");
        m.push_str(name);
        m.push_str("\".");
        return m;
    }
    if (r != 0) return errno_text(r);
    return owned("");
}

// Renames path to name, in the same folder, never over another item.
// "" or why not.
public String<Heap> rename(str path, str name) {
    str bad = model.check_name(name);
    if (bad.len > 0) return owned(bad);
    if (name == model.base(path)) return owned("");
    String<Heap> to = model.join(model.parent(path), name);
    if (sys.exists(to.as_str())) {
        String<Heap> m = owned("There is already an item named \"");
        m.push_str(name);
        m.push_str("\".");
        return m;
    }
    i32 r = sys.move(path, to.as_str());
    if (r != 0) return errno_text(r);
    return owned("");
}
