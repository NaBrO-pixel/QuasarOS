// emulator.objc.fpath: NSString's path methods (docs/FOUNDATION.md F1d),
// following the examples in Apple's NSString documentation. Paths are
// handled as text with '/' separators; nothing here consults the file
// system except the home directories of ~ and ~user:
// - stringByStandardizingPath expands ~, reduces "//" and "/./", removes a
//   trailing '/', and in absolute paths removes "name/.." pairs lexically
//   (macOS resolves symbolic links first, and removes a leading /private
//   when the shorter path exists; Quasar does neither: Linux has no
//   /private, and symbolic links are F3's -stringByResolvingSymlinksInPath).
// - ~ is $HOME (or the password database's entry for the user), ~name the
//   password database's home of name; an unknown name is left as it is.
@mode(controlled) module emulator.objc.fpath;
import core.ffi;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.fbase;
import emulator.objc.fstring;

extern "C" {
    c_char* getenv(const c_char* name);
    c_void* getpwnam(const c_char* name);
    c_void* getpwuid(u32 uid);
    u32 getuid();
}

constexpr u32 SLASH = 0x2f;
constexpr u32 DOT = 0x2e;
constexpr u32 TILDE = 0x7e;


Vec<u32, Heap> pts(u64 s) {
    Vec<u32, Heap> v = string.points_vec();
    string.points(s, 0, string.length(s), &mut v);
    return v;
}

Vec<u32, Heap> empty() { return string.points_vec(); }

u64 make(const Vec<u32, Heap>& v) { return string.from_points(v->as_slice()); }
u64 out(const Vec<u32, Heap>& v) { return fbase.ar(make(v)); }

void copy_range(const Vec<u32, Heap>& v, usize a, usize b, Vec<u32, Heap>& to) {
    for (usize i = a; i < b; i++) to->push(*v->at(i));
}

// v without trailing slashes, except a path of slashes only, which is "/".
Vec<u32, Heap> strip_trailing(const Vec<u32, Heap>& v) {
    usize n = v->len();
    while (n > 1 && *v->at(n - 1) == SLASH) n--;
    Vec<u32, Heap> r = empty();
    copy_range(v, 0, n, &mut r);
    return r;
}

bool is_root(const Vec<u32, Heap>& v) { return v->len() == 1 && *v->at(0) == SLASH; }

// The index just after the last '/' of v, or 0.
usize after_last_slash(const Vec<u32, Heap>& v) {
    usize i = v->len();
    while (i > 0) {
        if (*v->at(i - 1) == SLASH) return i;
        i--;
    }
    return 0;
}

// The index of the dot that starts the extension of v (stripped), or none.
optional<usize> extension_dot(const Vec<u32, Heap>& v) {
    if (is_root(v)) return none;
    usize start = after_last_slash(v);
    usize i = v->len();
    while (i > start) {
        i--;
        if (*v->at(i) == DOT) {
            if (i == start) return none;           // ".tiff" is a name
            if (i + 1 == v->len()) return none;    // "scratch." has no extension
            return some(i);
        }
    }
    return none;
}

extern "C" u64 quasar_NSString_lastPathComponent(u64 s, u64 cmd) {
    Vec<u32, Heap> v = pts(s);
    Vec<u32, Heap> t = strip_trailing(&v);
    if (is_root(&t)) return out(&t);
    Vec<u32, Heap> r = empty();
    copy_range(&t, after_last_slash(&t), t.len(), &mut r);
    return out(&r);
}

extern "C" u64 quasar_NSString_pathExtension(u64 s, u64 cmd) {
    Vec<u32, Heap> v = pts(s);
    Vec<u32, Heap> t = strip_trailing(&v);
    Vec<u32, Heap> r = empty();
    if (extension_dot(&t) is some(d)) copy_range(&t, d + 1, t.len(), &mut r);
    return out(&r);
}

// The path without its last component, without trailing slashes.
Vec<u32, Heap> parent(const Vec<u32, Heap>& v) {
    Vec<u32, Heap> t = strip_trailing(v);
    Vec<u32, Heap> r = empty();
    if (is_root(&t)) {
        r.push(SLASH);
        return r;
    }
    usize k = after_last_slash(&t);
    if (k == 0) return r;
    usize end = k - 1;
    while (end > 0 && *t.at(end - 1) == SLASH) end--;
    if (end == 0) {
        r.push(SLASH);
        return r;
    }
    copy_range(&t, 0, end, &mut r);
    return r;
}

extern "C" u64 quasar_NSString_deletingLastPathComponent(u64 s, u64 cmd) {
    Vec<u32, Heap> v = pts(s);
    Vec<u32, Heap> r = parent(&v);
    return out(&r);
}

extern "C" u64 quasar_NSString_deletingPathExtension(u64 s, u64 cmd) {
    Vec<u32, Heap> v = pts(s);
    Vec<u32, Heap> t = strip_trailing(&v);
    if (extension_dot(&t) is some(d)) {
        Vec<u32, Heap> r = empty();
        copy_range(&t, 0, d, &mut r);
        return out(&r);
    }
    return out(&t);
}

// a joined with b by one '/', with runs of '/' reduced and a trailing '/'
// removed.
Vec<u32, Heap> join(const Vec<u32, Heap>& a, const Vec<u32, Heap>& b) {
    Vec<u32, Heap> j = empty();
    copy_range(a, 0, a->len(), &mut j);
    if (a->len() > 0 && b->len() > 0) j.push(SLASH);
    copy_range(b, 0, b->len(), &mut j);
    Vec<u32, Heap> r = empty();
    for (usize i = 0; i < j.len(); i++) {
        u32 c = *j.at(i);
        if (c == SLASH && r.len() > 0 && *r.at(r.len() - 1) == SLASH) continue;
        r.push(c);
    }
    return strip_trailing(&r);
}

extern "C" u64 quasar_NSString_appendingPathComponent(u64 s, u64 cmd, u64 c) {
    fstring.need_string(c, "-[__NSCFString stringByAppendingPathComponent:]");
    Vec<u32, Heap> a = pts(s);
    Vec<u32, Heap> b = pts(c);
    Vec<u32, Heap> r = join(&a, &b);
    return out(&r);
}

extern "C" u64 quasar_NSString_appendingPathExtension(u64 s, u64 cmd, u64 e) {
    fstring.need_string(e, "-[__NSCFString stringByAppendingPathExtension:]");
    Vec<u32, Heap> v = pts(s);
    Vec<u32, Heap> x = pts(e);
    // An extension cannot contain '/', and the empty path or "/" has no
    // name to extend: nil, as on macOS.
    for (usize i = 0; i < x.len(); i++) {
        if (*x.at(i) == SLASH) return 0;
    }
    Vec<u32, Heap> t = strip_trailing(&v);
    if (t.len() == 0 || is_root(&t)) return 0;
    t.push(DOT);
    copy_range(&x, 0, x.len(), &mut t);
    return out(&t);
}

extern "C" u64 quasar_NSString_pathComponents(u64 s, u64 cmd) {
    Vec<u32, Heap> v = pts(s);
    u64 a = array.make(object.array_callbacks(), false);
    usize n = v.len();
    usize i = 0;
    if (n > 0 && *v.at(0) == SLASH) {
        Vec<u32, Heap> root = empty();
        root.push(SLASH);
        u64 r = make(&root);
        array.append(a, r);
        object.release(r);
    }
    while (i < n) {
        while (i < n && *v.at(i) == SLASH) i++;
        usize start = i;
        while (i < n && *v.at(i) != SLASH) i++;
        if (i > start) {
            Vec<u32, Heap> part = empty();
            copy_range(&v, start, i, &mut part);
            u64 p = make(&part);
            array.append(a, p);
            object.release(p);
        }
    }
    // A trailing '/' after a name is its own last component.
    if (n > 1 && *v.at(n - 1) == SLASH) {
        bool only = true;
        for (usize k = 0; k < n; k++) {
            if (*v.at(k) != SLASH) { only = false; break; }
        }
        if (!only) {
            Vec<u32, Heap> root = empty();
            root.push(SLASH);
            u64 r = make(&root);
            array.append(a, r);
            object.release(r);
        }
    }
    return fbase.ar(a);
}

extern "C" u64 quasar_NSString_pathWithComponents(u64 c, u64 cmd, u64 parts) {
    if (parts == 0 || !array.is_array(parts)) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSString pathWithComponents:]: the components are not an array");
    Vec<u32, Heap> acc = empty();
    i64 n = array.count(parts);
    for (i64 i = 0; i < n; i++) {
        u64 p = array.value(parts, i);
        if (p == 0 || base.type_of(p) != base.TYPE_STRING) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSString pathWithComponents:]: a component is not a string");
        Vec<u32, Heap> b = pts(p);
        if (b.len() == 0) continue;
        if (acc.len() == 0) {
            copy_range(&b, 0, b.len(), &mut acc);
            continue;
        }
        Vec<u32, Heap> j = join(&acc, &b);
        acc = j;
    }
    return out(&acc);
}

extern "C" u8 quasar_NSString_isAbsolutePath(u64 s, u64 cmd) {
    if (string.length(s) == 0) return 0;
    u16 c = string.at(s, 0);
    return c == u16('/') || c == u16('~') ? 1 : 0;
}

// ---- home directories -----------------------------------------------------------------------

void push_cstr(const c_char* p, Vec<u32, Heap>& to) {
    if (p == null) return;
    str t = "";
    unsafe { t = ffi.to_str(p); }
    u64 s = string.from_str(t);
    string.points(s, 0, string.length(s), to);
    object.release(s);
}

// The home directory of the current user (true when known).
bool home(Vec<u32, Heap>& to) {
    c_char* h = null;
    unsafe { h = getenv(ptr_cast::<const c_char*>("HOME\0".as_ptr())); }
    if (h != null) {
        unsafe { if (*h != 0) { push_cstr(h, to); return true; } }
    }
    c_void* pw = null;
    unsafe { pw = getpwuid(getuid()); }
    if (pw == null) return false;
    unsafe { push_cstr(ptr_from_addr::<c_char>(usize(base.load64(u64(addr(pw)) + 32))), to); }
    return to->len() > 0;
}

// The home directory of user name (true when known).
bool home_of(const Vec<u32, Heap>& name, Vec<u32, Heap>& to) {
    u8[256] cname = {};
    if (name->len() >= 255) return false;
    for (usize i = 0; i < name->len(); i++) {
        u32 c = *name->at(i);
        if (c == 0 || c >= 0x80) return false;
        cname[i] = u8(c);
    }
    c_void* pw = null;
    unsafe { pw = getpwnam(ptr_cast::<const c_char*>(&cname[0])); }
    if (pw == null) return false;
    unsafe { push_cstr(ptr_from_addr::<c_char>(usize(base.load64(u64(addr(pw)) + 32))), to); }
    return to->len() > 0;
}

// v with a leading ~ or ~name expanded (unchanged when unknown).
Vec<u32, Heap> expand(const Vec<u32, Heap>& v) {
    Vec<u32, Heap> r = empty();
    if (v->len() == 0 || *v->at(0) != TILDE) {
        copy_range(v, 0, v->len(), &mut r);
        return r;
    }
    usize k = 1;
    while (k < v->len() && *v->at(k) != SLASH) k++;
    Vec<u32, Heap> h = empty();
    bool known = false;
    if (k == 1) {
        known = home(&mut h);
    } else {
        Vec<u32, Heap> name = empty();
        copy_range(v, 1, k, &mut name);
        known = home_of(&name, &mut h);
    }
    if (!known) {
        copy_range(v, 0, v->len(), &mut r);
        return r;
    }
    Vec<u32, Heap> rest = empty();
    copy_range(v, k, v->len(), &mut rest);
    return join(&h, &rest);
}

extern "C" u64 quasar_NSString_expandingTilde(u64 s, u64 cmd) {
    Vec<u32, Heap> v = pts(s);
    Vec<u32, Heap> r = expand(&v);
    return out(&r);
}

extern "C" u64 quasar_NSString_abbreviatingWithTilde(u64 s, u64 cmd) {
    Vec<u32, Heap> v = pts(s);
    Vec<u32, Heap> h = empty();
    if (!home(&mut h)) return out(&v);
    Vec<u32, Heap> hs = strip_trailing(&h);
    if (is_root(&hs)) return out(&v);
    usize n = hs.len();
    if (v.len() < n) return out(&v);
    for (usize i = 0; i < n; i++) {
        if (*v.at(i) != *hs.at(i)) return out(&v);
    }
    if (v.len() > n && *v.at(n) != SLASH) return out(&v);
    Vec<u32, Heap> r = empty();
    r.push(TILDE);
    copy_range(&v, n, v.len(), &mut r);
    Vec<u32, Heap> t = strip_trailing(&r);
    return out(&t);
}

extern "C" u64 quasar_NSString_standardizingPath(u64 s, u64 cmd) {
    Vec<u32, Heap> v0 = pts(s);
    Vec<u32, Heap> v = expand(&v0);
    if (v.len() == 0) return out(&v);
    bool absolute = *v.at(0) == SLASH;
    // Split into names, dropping empty ones and ".".
    Vec<Vec<u32, Heap>, Heap> names = Vec::<Vec<u32, Heap>, Heap>.with(Heap.new());
    usize i = 0;
    usize n = v.len();
    while (i < n) {
        while (i < n && *v.at(i) == SLASH) i++;
        usize start = i;
        while (i < n && *v.at(i) != SLASH) i++;
        if (i == start) continue;
        Vec<u32, Heap> part = empty();
        copy_range(&v, start, i, &mut part);
        if (part.len() == 1 && *part.at(0) == DOT) continue;
        bool dotdot = part.len() == 2 && *part.at(0) == DOT && *part.at(1) == DOT;
        if (dotdot && absolute) {
            if (names.len() > 0) { Vec<u32, Heap> dead = names.pop().unwrap(); }
            continue;
        }
        names.push(part);
    }
    Vec<u32, Heap> r = empty();
    if (absolute) r.push(SLASH);
    for (usize k = 0; k < names.len(); k++) {
        if (k > 0) r.push(SLASH);
        const Vec<u32, Heap>& p = names.at(k);
        copy_range(p, 0, p->len(), &mut r);
    }
    if (r.len() == 0 && !absolute) {
        // Only "." components: macOS gives back the empty string.
    }
    return out(&r);
}

extern "C" u64 quasar_NSString_fileSystemRepresentation(u64 s, u64 cmd) {
    u64 p = fstring.c_text(s, string.ENC_UTF8);
    if (p == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[__NSCFString fileSystemRepresentation]: the string cannot be converted to UTF-8");
    return p;
}

extern "C" u8 quasar_NSString_getFileSystemRepresentation(u64 s, u64 cmd, u64 buf, u64 max) {
    if (buf == 0) return 0;
    return string.quasar_CFStringGetCString(s, buf, base.int64(max), string.ENC_UTF8) ? 1 : 0;
}

public void install() {
    u64 ns = fbase.cls(fbase.NSSTRING);
    fbase.im(ns, "lastPathComponent", "@16@0:8", base.fn_addr(quasar_NSString_lastPathComponent));
    fbase.im(ns, "pathExtension", "@16@0:8", base.fn_addr(quasar_NSString_pathExtension));
    fbase.im(ns, "stringByDeletingLastPathComponent", "@16@0:8", base.fn_addr(quasar_NSString_deletingLastPathComponent));
    fbase.im(ns, "stringByDeletingPathExtension", "@16@0:8", base.fn_addr(quasar_NSString_deletingPathExtension));
    fbase.im(ns, "stringByAppendingPathComponent:", "@24@0:8@16", base.fn_addr(quasar_NSString_appendingPathComponent));
    fbase.im(ns, "stringByAppendingPathExtension:", "@24@0:8@16", base.fn_addr(quasar_NSString_appendingPathExtension));
    fbase.im(ns, "pathComponents", "@16@0:8", base.fn_addr(quasar_NSString_pathComponents));
    fbase.cm(ns, "pathWithComponents:", "@24@0:8@16", base.fn_addr(quasar_NSString_pathWithComponents));
    fbase.im(ns, "isAbsolutePath", "c16@0:8", base.fn_addr(quasar_NSString_isAbsolutePath));
    fbase.im(ns, "stringByExpandingTildeInPath", "@16@0:8", base.fn_addr(quasar_NSString_expandingTilde));
    fbase.im(ns, "stringByAbbreviatingWithTildeInPath", "@16@0:8", base.fn_addr(quasar_NSString_abbreviatingWithTilde));
    fbase.im(ns, "stringByStandardizingPath", "@16@0:8", base.fn_addr(quasar_NSString_standardizingPath));
    fbase.im(ns, "fileSystemRepresentation", "r*16@0:8", base.fn_addr(quasar_NSString_fileSystemRepresentation));
    fbase.im(ns, "getFileSystemRepresentation:maxLength:", "c32@0:8*16Q24", base.fn_addr(quasar_NSString_getFileSystemRepresentation));
}
