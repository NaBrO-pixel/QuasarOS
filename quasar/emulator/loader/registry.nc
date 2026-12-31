// emulator.loader.registry: the installed applications (docs/INTEGRATION.md
// I3, in the QuasarOS tree). As on macOS, an application is installed by
// copying its .app bundle into an Applications directory; the registry is
// nothing more than those directories, scanned in order. Nothing is cached,
// so there is no database to go stale.
//
// For each bundle the registry reads Contents/Info.plist (CFBundleExecutable,
// CFBundleIdentifier, CFBundleShortVersionString) and looks at the first
// bytes of the executable. "x86_64" in the status only means the executable
// is a 64-bit x86 Mach-O program, the one kind `quasar run` loads; whether
// Quasar provides everything it imports is `quasar deps`' job, which loads
// the program and so is not done here. A runnable executable is
// "graphical" when it loads AppKit (or Cocoa, which re-exports it): the
// desktop starts those without a terminal (DESKTOP.md DD-12).
@mode(controlled) module emulator.loader.registry;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import std.fs;
import emulator.core.error;
import emulator.core.log;
import emulator.core.text;
import emulator.macho.bytes;
import emulator.macho.format;
import emulator.macho.parse;
import emulator.loader.bundle;
import emulator.system.dirs;
import emulator.system.mapfile;
import emulator.support.plist as pl;

public struct App {
    public String<Heap> name;     // the bundle's file name without ".app"
    public String<Heap> path;     // the bundle directory
    public String<Heap> id;       // CFBundleIdentifier, or empty
    public String<Heap> version;  // CFBundleShortVersionString, or empty
    public String<Heap> exe;      // the executable's path, or empty
    public str<'static> status;   // "x86_64", or what is wrong
    public bool runnable;         // status is "x86_64"
    public bool graphical;        // runnable, and loads AppKit or Cocoa
    public bool shadowed;         // an earlier bundle has the same name or identifier
}

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

// The x86_64 image inside b: b itself for a thin file, the x86_64 slice of
// a universal one; none for a universal file without one (or a damaged one).
optional<slice<const u8>> x86_64_image(slice<const u8> b) {
    if (b.len < 4) return some(b);
    if (bytes.u32_at(b, 0, true) != format.FAT_MAGIC && bytes.u32_at(b, 0, true) != format.FAT_MAGIC_64) return some(b);
    auto u = parse.universal(b);
    if (u is err(e)) return none;
    parse.Universal fat = u.unwrap();
    for (u32 i = 0; i < fat.count; i++) {
        auto a = parse.arch(b, &fat, i);
        if (a is err(e)) return none;
        parse.Arch x = a.unwrap();
        if (x.cputype == format.CPU_TYPE_X86_64 && x.offset + x.size <= u64(b.len)) {
            return some(b.sub(usize(x.offset), usize(x.offset + x.size)));
        }
    }
    return none;
}

// The status of the program at path, from its first bytes.
str<'static> exe_status(str path) {
    auto k = mapfile.kind_of(path);
    if (k is err(e)) return "executable cannot be read";
    if (k.unwrap() == mapfile.Kind.Missing) return "executable missing";
    if (k.unwrap() != mapfile.Kind.Regular) return "executable is not a regular file";
    mapfile.MappedFile m = mapfile.MappedFile.empty();
    if (mapfile.map(path, &mut m) is err(e)) return "executable cannot be read";
    slice<const u8> whole = m.bytes();
    if (whole.len < 4) return "not a Mach-O executable";
    slice<const u8> b = whole;
    if (x86_64_image(whole) is some(x)) { b = x; } else { return "universal binary without x86_64 code (not supported)"; }
    if (b.len < 4) return "not a Mach-O executable";
    u32 magic = bytes.u32_at(b, 0, false);
    if (magic == format.MH_MAGIC) return "32-bit Mach-O (not supported)";
    if (magic != format.MH_MAGIC_64) return "not a Mach-O executable";
    if (b.len < 16) return "truncated Mach-O header";
    u32 cpu = bytes.u32_at(b, 4, false);
    if (cpu == 0x0100000c) return "arm64 (not supported)";
    if (cpu != 0x01000007) return "not x86_64 (not supported)";
    if (bytes.u32_at(b, 12, false) != 2) return "not a Mach-O executable (MH_EXECUTE)";
    return "x86_64";
}

// Whether name, a dylib's install name, is AppKit's or Cocoa's
// ("/System/Library/Frameworks/AppKit.framework/...").
bool ui_framework(slice<const u8> b, usize at, usize end) {
    str[2] want = {"/AppKit.framework/", "/Cocoa.framework/"};
    for (usize w = 0; w < 2; w++) {
        str t = want[w];
        for (usize i = at; i + t.len <= end; i++) {
            if (b[i] == 0) break;
            bool same = true;
            for (usize j = 0; j < t.len; j++) {
                if (b[i + j] != t[j]) { same = false; break; }
            }
            if (same) return true;
        }
    }
    return false;
}

// Whether the x86_64 executable at path loads AppKit or Cocoa
// (LC_LOAD_DYLIB or LC_LOAD_WEAK_DYLIB). Load commands that run past the
// file or their own size end the walk (false, not an error: `quasar run`
// reports damaged files).
bool loads_appkit(str path) {
    mapfile.MappedFile m = mapfile.MappedFile.empty();
    if (mapfile.map(path, &mut m) is err(e)) return false;
    slice<const u8> b = m.bytes();
    if (x86_64_image(m.bytes()) is some(x)) { b = x; } else { return false; }
    if (b.len < 32) return false;
    usize ncmds = usize(bytes.u32_at(b, 16, false));
    usize at = 32;
    for (usize c = 0; c < ncmds; c++) {
        if (at + 8 > b.len) return false;
        u32 cmd = bytes.u32_at(b, at, false);
        usize size = usize(bytes.u32_at(b, at + 4, false));
        if (size < 8 || at + size > b.len) return false;
        if ((cmd == format.LC_LOAD_DYLIB || cmd == format.LC_LOAD_WEAK_DYLIB) && size >= 24) {
            usize name = usize(bytes.u32_at(b, at + 8, false));
            if (name >= 24 && name < size && ui_framework(b, at + name, at + size)) return true;
        }
        at += size;
    }
    return false;
}

// An optional key of dictionary d.root: its string value, trimmed, or
// empty when absent or not a string.
String<Heap> optional_key(const pl.Doc& d, str key) {
    if (pl.lookup(d, d->root, key) is some(n)) {
        if (pl.kind(d, n) == pl.T_STRING) return owned(text.trim(pl.bytes(d, n)));
    }
    return owned("");
}

// Describes the bundle at path (named name.app) into app.
void describe(App& app) {
    text.Fixed plist_path = text.Fixed.empty();
    if (!(plist_path.push(app->path.as_str()) && plist_path.push("/Contents/Info.plist"))) {
        app->status = "path too long";
        return;
    }
    auto k = mapfile.kind_of(plist_path.as_str());
    if (k is err(e)) { app->status = "Info.plist cannot be read"; return; }
    if (k.unwrap() != mapfile.Kind.Regular) { app->status = "no Contents/Info.plist"; return; }
    result<String<Heap>, fs.Error> whole = fs.read_to_string(plist_path.as_str());
    auto r = whole.as_ref();
    if (r is err(e)) { app->status = "Info.plist cannot be read"; return; }
    if (r is ok(s)) {
        u32 which = 0;
        pl.Doc d = pl.read(s->as_str(), &mut which);
        if (!d.ok || pl.kind(&d, d.root) != pl.T_DICT) { app->status = "Info.plist is not a property list"; return; }
        app->id = optional_key(&d, "CFBundleIdentifier");
        app->version = optional_key(&d, "CFBundleShortVersionString");
    }
    text.Fixed exe = text.Fixed.empty();
    auto b = bundle.executable(app->path.as_str(), &mut exe);
    if (b is err(e)) { app->status = "Info.plist has no usable CFBundleExecutable"; return; }
    app->exe = owned(exe.as_str());
    app->status = exe_status(exe.as_str());
    app->runnable = text.equals(app->status, "x86_64");
    app->graphical = app->runnable && loads_appkit(exe.as_str());
}

// Whether s has a byte below 0x20 or 0x7f (tabs and newlines would break
// `quasar list --tsv`, and no launcher can show them).
public bool has_control(str s) {
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < 0x20 || s[i] == 0x7f) return true;
    }
    return false;
}

bool ends_with(str s, str suffix) {
    return s.len >= suffix.len && text.equals(s.sub(s.len - suffix.len, s.len), suffix);
}

// Scans one directory, appending its bundles to out in name order.
result<void, error.Error> scan_dir(str dir, Vec<App, Heap>& out) {
    auto k = try mapfile.kind_of(dir);
    if (k == mapfile.Kind.Missing) {
        log.debug("applications directory {} does not exist", dir);
        return ok();
    }
    if (k != mapfile.Kind.Directory) {
        log.warn("{} is not a directory; skipped", dir);
        return ok();
    }
    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    try dirs.names(dir, &mut names);
    for (usize i = 0; i < names.len(); i++) {
        str n = names.at(i)->as_str();
        if (!ends_with(n, ".app") || n.len == 4 || n[0] == '.') continue;
        if (has_control(n)) {
            log.warn("{}: a bundle name with control characters is skipped", dir);
            continue;
        }
        String<Heap> path = owned(dir);
        if (!ends_with(dir, "/")) path.push_str("/");
        path.push_str(n);
        auto pk = try mapfile.kind_of(path.as_str());
        if (pk != mapfile.Kind.Directory) {
            log.debug("{} is not a directory; skipped", path.as_str());
            continue;
        }
        App app = App{
            .name = owned(n.sub(0, n.len - 4)), .path = path,
            .id = owned(""), .version = owned(""), .exe = owned(""),
            .status = "", .runnable = false, .graphical = false, .shadowed = false,
        };
        describe(&mut app);
        for (usize j = 0; j < out->len(); j++) {
            const App& e = out->at(j);
            if (text.equals(e->name.as_str(), app.name.as_str())) app.shadowed = true;
            if (app.id.len() > 0 && text.equals(e->id.as_str(), app.id.as_str())) app.shadowed = true;
        }
        out->push(app);
    }
    return ok();
}

// Scans the directories in search (absolute paths separated by ':'), in
// order, into out. Missing directories are skipped.
public result<void, error.Error> scan(str search, Vec<App, Heap>& out) {
    out->clear();
    usize pos = 0;
    while (pos <= search.len) {
        str rest = search.sub(pos, search.len);
        usize end = rest.len;
        if (text.find(rest, ':') is some(c)) end = c;
        str d = rest.sub(0, end);
        if (d.len > 0) try scan_dir(d, out);
        pos = pos + end + 1;
    }
    return ok();
}

// The first application (in search order) whose name or identifier is
// want; none when there is none.
public optional<usize> find(const Vec<App, Heap>& apps, str want) {
    for (usize i = 0; i < apps->len(); i++) {
        const App& a = apps->at(i);
        if (text.equals(a->name.as_str(), want)) return some(i);
        if (a->id.len() > 0 && text.equals(a->id.as_str(), want)) return some(i);
    }
    return none;
}

// The default search path into out: <prefix>/Applications (when prefix is
// set), then /usr/local/lib/quasar/Applications (where an administrator
// installs by hand: Debian Policy 9.1.2), then <install>/lib/quasar/Applications,
// where <install> is the directory above the one holding the quasar program
// (exe), so /usr/bin/quasar also searches /usr/lib/quasar/Applications (for
// packaged applications). A directory is not repeated.
public str<'static> local_dir() { return "/usr/local/lib/quasar/Applications"; }

public bool default_search(str prefix, str exe, text.Fixed& out) {
    out->clear();
    bool ok_ = true;
    if (prefix.len > 0) ok_ = out->push(prefix) && out->push("/Applications");
    if (!out->is_empty()) ok_ = ok_ && out->push(":");
    ok_ = ok_ && out->push(local_dir());
    usize slash = 0;
    usize seen = 0;
    for (usize i = exe.len; i > 0; i--) {
        if (exe[i - 1] == '/') {
            seen++;
            if (seen == 2) { slash = i - 1; break; }
        }
    }
    if (seen == 2 && exe[0] == '/') {
        str base = exe.sub(0, slash);
        if (!text.equals(base, "/usr/local")) {
            ok_ = ok_ && out->push(":") && out->push(base) && out->push("/lib/quasar/Applications");
        }
    }
    return ok_;
}
