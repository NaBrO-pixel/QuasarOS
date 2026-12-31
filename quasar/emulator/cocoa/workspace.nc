// emulator.cocoa.workspace: NSWorkspace (docs/FRAMEWORKS.md §7i,
// docs/APPKIT.md A8), from AppKit's documentation, over GIO.
//
// AD-4: libgio-2.0.so.0 is opened with dlopen the first time NSWorkspace
// needs it (QUASAR_GIO_LIBRARY names another file); without it the
// methods answer NO or nil and Quasar warns once.
//
// openURL: opens the URL with the host's handler for it
// (g_app_info_launch_default_for_uri: the default application for a file's
// content type, or for the URL's scheme, from the desktop's MIME
// associations), answering whether one was launched. openFile: is
// openURL: with the path's file URL. URLForApplicationToOpenURL: is the
// file URL of the default handler's desktop entry (a .desktop file: Linux
// applications are not bundles), or nil when there is none or a file URL's
// file cannot be read.
//
// fullPathForApplication: looks for <name>.app (name may already end in
// .app) in Quasar's applications search path (the directories `quasar
// list` scans, in order: docs/CONFIGURATION.md), answering the first
// directory found, or nil, as Apple documents for an application that
// cannot be found.
//
// noteFileSystemChanged: and noteFileSystemChanged, and the function
// NSUpdateDynamicServices (docs/REAL_APPLICATIONS.md R3), do nothing:
// Apple documents them as telling the system (the Finder; the Services
// menu) about a change, and Quasar has neither a Finder nor a Services
// menu to tell. A program sees no difference in what it can observe.
//
// Not done: icons for files (iconForFile:), the file viewer
// (activateFileViewerSelectingURLs:, selectFile:inFileViewerRootedAtPath:),
// opening with a given application or configuration, the running
// applications, the workspace's notification centre.
@mode(controlled) module emulator.cocoa.workspace;
import emulator.cocoa.msg;
import emulator.core.log;
import emulator.graphics.cairo;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.ffile;
import emulator.objc.nsobject;

extern "C" {
    c_void* dlopen(const c_char* name, c_int flags);
    c_void* dlsym(c_void* handle, const c_char* name);
    c_char* getenv(const c_char* name);
}

static u64 CLS = 0;
static u64 SHARED = 0;
u64 sel(str s) { return fbase.sel(s); }

constexpr u32 NFN = 9;
str<'static> fn_name(u32 i) {
    switch (i) {
        case 0: return "g_app_info_launch_default_for_uri";
        case 1: return "g_file_new_for_uri";
        case 2: return "g_file_query_info";
        case 3: return "g_file_info_get_content_type";
        case 4: return "g_app_info_get_default_for_type";
        case 5: return "g_app_info_get_default_for_uri_scheme";
        case 6: return "g_desktop_app_info_get_filename";
        case 7: return "g_object_unref";
        case 8: return "g_error_free";
        default: return "";
    }
}
static u64[9] FNS = {};   // NFN
static u32 STATE = 0;     // 0 not tried, 1 loaded, 2 missing

u64 cname(str s, buf.Buf& b) {
    buf.text(b, s);
    buf.byte(b, 0);
    return (*b).p;
}
bool load() {
    unsafe {
        if (STATE != 0) return STATE == 1;
        STATE = 2;
        buf.Buf b = buf.make();
        const c_char* other = getenv(ptr_from_addr::<c_char>(usize(cname("QUASAR_GIO_LIBRARY", &mut b))));
        buf.release(&mut b);
        b = buf.make();
        c_void* h = other != null ? dlopen(other, 2) : dlopen(ptr_from_addr::<c_char>(usize(cname("libgio-2.0.so.0", &mut b))), 2);
        buf.release(&mut b);
        if (h == null) {
            log.warn("NSWorkspace: GIO (libgio-2.0.so.0, or QUASAR_GIO_LIBRARY) could not be loaded; nothing is opened");
            return false;
        }
        for (u32 i = 0; i < NFN; i++) {
            buf.Buf n = buf.make();
            c_void* p = dlsym(h, ptr_from_addr::<c_char>(usize(cname(fn_name(i), &mut n))));
            buf.release(&mut n);
            if (p == null) {
                log.warn("NSWorkspace: GIO has no {}; nothing is opened", fn_name(i));
                return false;
            }
            FNS[usize(i)] = u64(addr(p));
        }
        STATE = 1;
        return true;
    }
}
u64 g(u32 i, u64 a, u64 b, u64 c, u64 d, u64 e) {
    u64 f = 0;
    unsafe { f = FNS[usize(i)]; }
    return cairo.call(f, a, b, c, d, e, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
}
// A NUL-terminated UTF-8 copy of s in b.
u64 cstr(u64 s, buf.Buf& b) {
    string.utf8(s, b);
    buf.byte(b, 0);
    return (*b).p;
}
u64 cf_of(u64 p) {
    if (p == 0) return 0;
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    return string.from_bytes(p, n, string.ENC_UTF8);
}
// The URL's absolute string (0 when u is not a URL).
u64 url_string(u64 u) {
    if (u == 0 || !msg.responds(u, sel("absoluteString"))) return 0;
    return msg.send0(u, sel("absoluteString"));
}

public extern "C" u64 quasar_NSWorkspace_shared(u64 c, u64 cmd) {
    unsafe {
        if (SHARED == 0) SHARED = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
        return SHARED;
    }
}
public extern "C" u8 quasar_NSWorkspace_openURL(u64 ws, u64 cmd, u64 url) {
    u64 s = url_string(url);
    if (s == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSWorkspace openURL:]: the URL is nil or not a URL");
        return 0;
    }
    if (!load()) return 0;
    buf.Buf b = buf.make();
    u64 err = 0;
    u64 ok = g(0, cstr(s, &mut b), 0, u64(addr(&err)), 0, 0);
    buf.release(&mut b);
    if (err != 0) u64 x = g(8, err, 0, 0, 0, 0);
    return (ok & 0xffffffff) != 0 ? 1 : 0;
}
public extern "C" u8 quasar_NSWorkspace_openFile(u64 ws, u64 cmd, u64 path) {
    if (path == 0 || !string.is_string(path)) return 0;
    u64 u = msg.send1(fbase.cls(fbase.NSURL), sel("fileURLWithPath:"), path);
    return quasar_NSWorkspace_openURL(ws, cmd, u);
}
public extern "C" u64 quasar_NSWorkspace_appForURL(u64 ws, u64 cmd, u64 url) {
    u64 s = url_string(url);
    if (s == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSWorkspace URLForApplicationToOpenURL:]: the URL is nil or not a URL");
        return 0;
    }
    if (!load()) return 0;
    u64 app = 0;
    if (msg.send0_bool(url, sel("isFileURL"))) {
        buf.Buf b = buf.make();
        u64 file = g(1, cstr(s, &mut b), 0, 0, 0, 0);
        buf.release(&mut b);
        buf.Buf a = buf.make();
        u64 err = 0;
        u64 info = g(2, file, cname("standard::content-type", &mut a), 0, 0, u64(addr(&err)));
        buf.release(&mut a);
        if (err != 0) u64 x = g(8, err, 0, 0, 0, 0);
        u64 y = g(7, file, 0, 0, 0, 0);
        if (info == 0) return 0;
        u64 type = g(3, info, 0, 0, 0, 0);
        if (type != 0) app = g(4, type, 0, 0, 0, 0);
        y = g(7, info, 0, 0, 0, 0);
    } else {
        u64 scheme = msg.send0(url, sel("scheme"));
        if (scheme == 0) return 0;
        buf.Buf b = buf.make();
        app = g(5, cstr(scheme, &mut b), 0, 0, 0, 0);
        buf.release(&mut b);
    }
    if (app == 0) return 0;
    u64 path = cf_of(g(6, app, 0, 0, 0, 0));
    u64 x = g(7, app, 0, 0, 0, 0);
    if (path == 0) return 0;
    u64 u = msg.send1(fbase.cls(fbase.NSURL), sel("fileURLWithPath:"), path);
    fbase.release(path);
    return u;
}

// The applications search path, set by the command line before the
// program starts.
static u8[4096] APPS = {};
static usize APPS_LEN = 0;
public void set_applications(str p) {
    if (p.len >= 4096) return;
    unsafe {
        for (usize i = 0; i < p.len; i++) APPS[i] = p[i];
        APPS_LEN = p.len;
    }
}
str<'static> applications() { unsafe { str<'static> s = &APPS; return s.sub(0, APPS_LEN); } }

extern "C" u64 quasar_NSWorkspace_fullPathForApplication(u64 w, u64 cmd, u64 name) {
    if (name == 0 || !string.is_string(name) || string.length(name) == 0) return 0;
    buf.Buf n = buf.make();
    string.utf8(name, &mut n);
    bool has_suffix = n.len >= 4 && base.load8(u64(n.p) + u64(n.len) - 4) == '.' && base.load8(u64(n.p) + u64(n.len) - 3) == 'a' &&
                      base.load8(u64(n.p) + u64(n.len) - 2) == 'p' && base.load8(u64(n.p) + u64(n.len) - 1) == 'p';
    for (usize i = 0; i < n.len; i++) {
        if (base.load8(u64(n.p) + u64(i)) == '/') {
            buf.release(&mut n);
            return 0;   // a name, not a path
        }
    }
    str all = applications();
    usize pos = 0;
    u64 found = 0;
    while (pos < all.len && found == 0) {
        usize end = pos;
        while (end < all.len && all[end] != ':') end++;
        if (end > pos) {
            buf.Buf p = buf.make();
            for (usize i = pos; i < end; i++) buf.byte(&mut p, all[i]);
            buf.byte(&mut p, '/');
            for (usize i = 0; i < n.len; i++) buf.byte(&mut p, base.load8(u64(n.p) + u64(i)));
            if (!has_suffix) buf.text(&mut p, ".app");
            usize len = p.len;
            buf.byte(&mut p, 0);
            ffile.Stat st = ffile.Stat{.b = {}};
            if (ffile.host_stat(u64(p.p), true, &mut st) && (ffile.st_mode(&st) & 0xf000) == 0x4000) {
                found = string.from_bytes(u64(p.p), len, string.ENC_UTF8);
            }
            buf.release(&mut p);
        }
        pos = end + 1;
    }
    buf.release(&mut n);
    if (found == 0) return 0;
    return fbase.ar(found);
}

extern "C" void quasar_NSWorkspace_noteFileSystemChanged(u64 w, u64 cmd, u64 path) {}
extern "C" void quasar_NSWorkspace_noteFileSystemChangedAll(u64 w, u64 cmd) {}
public extern "C" void quasar_NSUpdateDynamicServices() {}

// ---- exported symbols -----------------------------------------------------------------------

public constexpr u32 COUNT = 3;
public str<'static> name(u32 i) {
    if (i == 0) return "_OBJC_CLASS_$_NSWorkspace";
    if (i == 1) return "_OBJC_METACLASS_$_NSWorkspace";
    if (i == 2) return "_NSUpdateDynamicServices";
    return "";
}
public u64 address(u32 i) {
    unsafe {
        if (i == 0) return CLS;
        if (i == 1) return CLS == 0 ? 0 : classes.isa(CLS);
    }
    if (i == 2) return base.fn_addr(quasar_NSUpdateDynamicServices);
    return 0;
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) {
            u64 a = address(i);
            if (a == 0) return none;
            return some(a);
        }
    }
    return none;
}
public bool is_data(str n) {
    for (u32 i = 0; i < 2; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}

public void install() {
    u64 c = fbase.define("NSWorkspace", nsobject.class_object(), 0, 8);
    unsafe { CLS = c; }
    fbase.cm(c, "sharedWorkspace", "@16@0:8", base.fn_addr(quasar_NSWorkspace_shared));
    fbase.im(c, "openURL:", "c24@0:8@16", base.fn_addr(quasar_NSWorkspace_openURL));
    fbase.im(c, "openFile:", "c24@0:8@16", base.fn_addr(quasar_NSWorkspace_openFile));
    fbase.im(c, "URLForApplicationToOpenURL:", "@24@0:8@16", base.fn_addr(quasar_NSWorkspace_appForURL));
    fbase.im(c, "fullPathForApplication:", "@24@0:8@16", base.fn_addr(quasar_NSWorkspace_fullPathForApplication));
    fbase.im(c, "noteFileSystemChanged:", "v24@0:8@16", base.fn_addr(quasar_NSWorkspace_noteFileSystemChanged));
    fbase.im(c, "noteFileSystemChanged", "v16@0:8", base.fn_addr(quasar_NSWorkspace_noteFileSystemChangedAll));
}
