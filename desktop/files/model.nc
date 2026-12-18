// desktop.files.model: what QuasarOS Files shows and the names and paths it
// works out (docs/DESKTOP.md D5, DD-10), as pure functions, so that the unit
// tests cover every rule. Nothing here reads a directory or runs a command.
@mode(controlled) module desktop.files.model;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};

public String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

public bool starts_with(str s, str p) { return s.len >= p.len && s.sub(0, p.len) == p; }
public bool ends_with(str s, str p) { return s.len >= p.len && s.sub(s.len - p.len, s.len) == p; }

// s without trailing white space (a command's last newline).
public str<'a> trim_end<'a>(str<'a> s) {
    usize b = s.len;
    while (b > 0 && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\n' || s[b - 1] == '\r')) b--;
    return s.sub(0, b);
}

// ---- Entries ----------------------------------------------------------------

// What an entry is. An application is a folder that is a macOS bundle
// (is_bundle); a broken link is a symbolic link whose target is missing;
// other is a device, a socket or a pipe.
public constexpr u8 FOLDER = 0;
public constexpr u8 APPLICATION = 1;
public constexpr u8 FILE = 2;
public constexpr u8 BROKEN = 3;
public constexpr u8 OTHER = 4;

public struct Entry {
    public String<Heap> name;
    public u8 kind;
    public u64 size;     // bytes; files only
    public i64 mtime;    // seconds since 1970
    public bool link;    // a symbolic link (to kind, or broken)
}

public Entry entry(str name, u8 kind, u64 size, i64 mtime, bool link) {
    return Entry{.name = owned(name), .kind = kind, .size = size, .mtime = mtime, .link = link};
}

// Hidden, as on Unix: the name starts with '.'.
public bool hidden(str name) { return name.len > 0 && name[0] == '.'; }

// Whether a folder with this name may be a bundle: NAME.app, with something
// before ".app", not hidden (Quasar's rule, quasar/emulator/docs/
// APPLICATIONS.md §1). It is one when it also has Contents/Info.plist.
public bool bundle_name(str name) {
    return name.len > 4 && ends_with(name, ".app") && !hidden(name);
}

// The name of a bundle without ".app".
public str<'a> app_title<'a>(str<'a> name) {
    if (bundle_name(name)) return name.sub(0, name.len - 4);
    return name;
}

u8 fold(u8 c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }

// The order of names: ignoring ASCII case, then bytewise. -1, 0 or 1.
public i32 compare_names(str a, str b) {
    usize n = a.len < b.len ? a.len : b.len;
    for (usize i = 0; i < n; i++) {
        u8 x = fold(a[i]);
        u8 y = fold(b[i]);
        if (x != y) return x < y ? -1 : 1;
    }
    if (a.len != b.len) return a.len < b.len ? -1 : 1;
    for (usize i = 0; i < n; i++) {
        if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    return 0;
}

// Folders come first, then everything else (applications among the files,
// as Finder shows them), each group by name.
public bool before(const Entry& a, const Entry& b) {
    bool fa = a->kind == FOLDER;
    bool fb = b->kind == FOLDER;
    if (fa != fb) return fa;
    return compare_names(a->name.as_str(), b->name.as_str()) < 0;
}

// Sorts entries by before (a stable merge sort of their positions).
public void sort(Vec<Entry, Heap>& entries) {
    usize n = entries->len();
    if (n < 2) return;
    Vec<usize, Heap> idx = Vec::<usize, Heap>.with(Heap.new());
    Vec<usize, Heap> tmp = Vec::<usize, Heap>.with(Heap.new());
    for (usize i = 0; i < n; i++) { idx.push(i); tmp.push(i); }
    usize width = 1;
    while (width < n) {
        usize lo = 0;
        while (lo < n) {
            usize mid = lo + width < n ? lo + width : n;
            usize hi = lo + 2 * width < n ? lo + 2 * width : n;
            usize i = lo;
            usize j = mid;
            usize k = lo;
            while (i < mid || j < hi) {
                bool left = j >= hi || (i < mid && !before(entries->at(*idx.at(j)), entries->at(*idx.at(i))));
                if (left) { *tmp.at_mut(k) = *idx.at(i); i++; } else { *tmp.at_mut(k) = *idx.at(j); j++; }
                k++;
            }
            lo = hi;
        }
        for (usize m = 0; m < n; m++) *idx.at_mut(m) = *tmp.at(m);
        width = width * 2;
    }
    Vec<Entry, Heap> out = Vec::<Entry, Heap>.with(Heap.new());
    for (usize m = 0; m < n; m++) {
        const Entry& e = entries->at(*idx.at(m));
        out.push(entry(e->name.as_str(), e->kind, e->size, e->mtime, e->link));
    }
    entries->clear();
    for (usize m = 0; m < n; m++) {
        const Entry& e = out.at(m);
        entries->push(entry(e->name.as_str(), e->kind, e->size, e->mtime, e->link));
    }
}

// ---- Text shown -------------------------------------------------------------

void push_u64(String<Heap>& s, u64 v) {
    u8[24] d = {};
    usize n = 0;
    if (v == 0) { s->push('0'); return; }
    while (v > 0) { d[n] = u8('0') + u8(v % 10); v = v / 10; n++; }
    while (n > 0) { n--; s->push(d[n]); }
}

// A size as people read it, in SI units as GNOME and macOS show sizes:
// "0 bytes", "1 byte", "999 bytes", "1.0 kB", "1.5 MB", "12.3 GB".
public String<Heap> human_size(u64 bytes) {
    String<Heap> s = owned("");
    if (bytes < 1000) {
        push_u64(&mut s, bytes);
        s.push_str(bytes == 1 ? " byte" : " bytes");
        return s;
    }
    str[5] units = {"kB", "MB", "GB", "TB", "PB"};
    u64 unit = 1000;
    usize u = 0;
    while (u < 4 && bytes / unit >= 1000) { unit = unit * 1000; u++; }
    // tenths of the unit, rounded to the nearest; 999.95 kB is "1.0 MB"
    u64 t = (bytes + unit / 20) / (unit / 10);
    if (t >= 10000 && u < 4) {
        unit = unit * 1000;
        u++;
        t = (bytes + unit / 20) / (unit / 10);
    }
    push_u64(&mut s, t / 10);
    s.push('.');
    push_u64(&mut s, t % 10);
    s.push(' ');
    s.push_str(units[u]);
    return s;
}

// The word for an entry's kind, as `--list` prints it.
public str<'static> kind_word(u8 kind) {
    if (kind == FOLDER) return "folder";
    if (kind == APPLICATION) return "application";
    if (kind == FILE) return "file";
    if (kind == BROKEN) return "broken-link";
    return "other";
}

// ---- Names ------------------------------------------------------------------

// Why name cannot be a file's name, or "" when it can.
public str<'static> check_name(str name) {
    if (name.len == 0) return "A name cannot be empty.";
    if (name == "." || name == "..") return "\".\" and \"..\" cannot be used as names.";
    if (name.len > 255) return "The name is longer than 255 bytes.";
    for (usize i = 0; i < name.len; i++) {
        if (name[i] == '/') return "A name cannot contain \"/\".";
        if (name[i] == 0) return "A name cannot contain a NUL byte.";
    }
    return "";
}

// Where the extension starts: at the last '.', when it is not the first
// byte and not the last. name.len when there is none.
public usize extension_start(str name) {
    usize i = name.len;
    while (i > 1) {
        i--;
        if (name[i] == '.') return i + 1 < name.len ? i : name.len;
    }
    return name.len;
}

// The name of the n-th copy (n >= 1) of name: "a (copy).txt",
// "a (copy 2).txt". With split false (folders) the extension is not set
// apart: "a.b (copy)".
public String<Heap> copy_name(str name, u32 n, bool split) {
    usize e = split ? extension_start(name) : name.len;
    String<Heap> s = owned(name.sub(0, e));
    s.push_str(" (copy");
    if (n > 1) { s.push(' '); push_u64(&mut s, u64(n)); }
    s.push(')');
    s.push_str(name.sub(e, name.len));
    return s;
}

bool contains(const Vec<String<Heap>, Heap>& names, str n) {
    for (usize i = 0; i < names->len(); i++) {
        if (names->at(i)->as_str() == n) return true;
    }
    return false;
}

// name, or its first copy name that is not among taken.
public String<Heap> free_name(str name, bool split, const Vec<String<Heap>, Heap>& taken) {
    if (!contains(taken, name)) return owned(name);
    u32 n = 1;
    while (true) {
        String<Heap> c = copy_name(name, n, split);
        if (!contains(taken, c.as_str())) return c;
        n++;
    }
    return owned(name);
}

// ---- Paths ------------------------------------------------------------------

// dir/name, with one '/' between them.
public String<Heap> join(str dir, str name) {
    String<Heap> s = owned(dir);
    if (dir.len == 0 || dir[dir.len - 1] != '/') s.push('/');
    s.push_str(name);
    return s;
}

// The folder that holds path ("/" for "/" and for "/a"). path is absolute
// and normal (no trailing '/', no "." or "..").
public str<'a> parent<'a>(str<'a> path) {
    usize i = path.len;
    while (i > 0) {
        i--;
        if (path[i] == '/') return i == 0 ? path.sub(0, 1) : path.sub(0, i);
    }
    return path;
}

// The last part of path ("/" for "/").
public str<'a> base<'a>(str<'a> path) {
    if (path == "/") return path;
    usize i = path.len;
    while (i > 0) {
        i--;
        if (path[i] == '/') return path.sub(i + 1, path.len);
    }
    return path;
}

// Whether path is dir or lies inside it. Both are normal absolute paths.
public bool inside(str path, str dir) {
    if (path == dir) return true;
    if (dir == "/") return path.len > 0 && path[0] == '/';
    return path.len > dir.len && starts_with(path, dir) && path[dir.len] == '/';
}

// The absolute, normal form of what was typed in the location field:
// "~" and "~/..." are under home, other relative paths under cwd; "." parts
// and repeated '/' go, ".." removes the part before it (not above "/").
public String<Heap> resolve(str typed, str home, str cwd) {
    String<Heap> full = owned("");
    if (typed == "~" || starts_with(typed, "~/")) {
        full.push_str(home);
        full.push('/');
        full.push_str(typed.sub(1, typed.len));
    } else if (typed.len > 0 && typed[0] == '/') {
        full.push_str(typed);
    } else {
        full.push_str(cwd);
        full.push('/');
        full.push_str(typed);
    }
    // Rebuild part by part; ends[k] is where part k ends in out.
    String<Heap> out = owned("");
    Vec<usize, Heap> ends = Vec::<usize, Heap>.with(Heap.new());
    str f = full.as_str();
    usize p = 0;
    while (p < f.len) {
        while (p < f.len && f[p] == '/') p++;
        usize e = p;
        while (e < f.len && f[e] != '/') e++;
        str part = f.sub(p, e);
        p = e;
        if (part.len == 0 || part == ".") continue;
        if (part == "..") {
            if (ends.len() > 0) {
                ends.pop();
                usize keep = ends.len() > 0 ? *ends.at(ends.len() - 1) : 0;
                String<Heap> cut = owned(out.as_str().sub(0, keep));
                out = cut;
            }
            continue;
        }
        out.push('/');
        out.push_str(part);
        ends.push(out.len());
    }
    if (out.len() == 0) out.push('/');
    return out;
}

// path for a title or a status line: "~" for home, "~/x" under it.
public String<Heap> pretty(str path, str home) {
    if (home.len > 1 && path == home) return owned("~");
    if (home.len > 1 && inside(path, home)) {
        String<Heap> s = owned("~");
        s.push_str(path.sub(home.len, path.len));
        return s;
    }
    return owned(path);
}

// The folder that the key (such as "XDG_DOWNLOAD_DIR") names in the text of
// ~/.config/user-dirs.dirs: lines KEY="$HOME/Downloads" or KEY="/abs".
// "" when the key is missing, malformed, or names home itself (which
// xdg-user-dirs uses for "disabled").
public String<Heap> user_dir(str text, str key, str home) {
    usize p = 0;
    while (p < text.len) {
        usize e = p;
        while (e < text.len && text[e] != '\n') e++;
        str line = text.sub(p, e);
        p = e + 1;
        if (!starts_with(line, key) || line.len < key.len + 3) continue;
        str rest = line.sub(key.len, line.len);
        if (rest[0] != '=' || rest[1] != '"' || rest[rest.len - 1] != '"') continue;
        str v = rest.sub(2, rest.len - 1);
        String<Heap> d = owned("");
        if (starts_with(v, "$HOME/")) {
            d.push_str(home);
            d.push_str(v.sub(5, v.len));
        } else if (v.len > 0 && v[0] == '/') {
            d.push_str(v);
        } else {
            continue;
        }
        String<Heap> r = resolve(d.as_str(), home, "/");
        if (r.as_str() == home) return owned("");
        return r;
    }
    return owned("");
}

// ---- Copy and move ----------------------------------------------------------

// One step of a paste: from is copied or moved to to.
public struct Step {
    public String<Heap> from;
    public String<Heap> to;
}

// The steps that paste sources (absolute paths) into the folder dest,
// whose names are taken. dirs[i] says whether sources[i] is a folder (or a
// bundle): their copies keep the whole name. A name that is taken gets a
// copy name; so does a copy into the same folder. Moving into the same
// folder does nothing. Returns "" or why nothing can be pasted: a folder
// into itself or into a folder inside it.
public str<'static> plan_paste(const Vec<String<Heap>, Heap>& sources, const Vec<bool, Heap>& dirs, str dest,
                               bool move, const Vec<String<Heap>, Heap>& taken, Vec<Step, Heap>& out) {
    out->clear();
    for (usize i = 0; i < sources->len(); i++) {
        str s = sources->at(i)->as_str();
        if (inside(dest, s)) {
            return move ? "A folder cannot be moved into itself." : "A folder cannot be copied into itself.";
        }
    }
    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    for (usize i = 0; i < taken->len(); i++) names.push(owned(taken->at(i)->as_str()));
    for (usize i = 0; i < sources->len(); i++) {
        str s = sources->at(i)->as_str();
        if (move && parent(s) == dest) continue;
        bool dir = i < dirs->len() ? *dirs->at(i) : false;
        String<Heap> n = free_name(base(s), !dir || bundle_name(base(s)), &names);
        names.push(owned(n.as_str()));
        out->push(Step{.from = owned(s), .to = join(dest, n.as_str())});
    }
    return "";
}
