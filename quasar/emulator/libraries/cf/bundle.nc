// emulator.libraries.cf.bundle: CFBundle (docs/FOUNDATION.md F3c), after
// Apple's documentation of bundles and of CFBundle's functions.
//
// A bundle is a directory:
// - an application-style bundle has Contents/Info.plist; its resources
//   are in Contents/Resources and its program in Contents/MacOS;
// - a flat bundle has Info.plist at the top, with resources and program
//   beside it;
// - any other directory is a bundle with an empty information dictionary
//   whose resources are the directory itself (the main bundle of a
//   program that is not in a bundle is its directory, as on macOS).
// Info.plist is read with emulator.support.plist (any of the three
// formats; a malformed one gives an empty dictionary and a warning). Resources are looked up in
// the resources directory (and a subdirectory), then in the chosen
// localization's .lproj, Base.lproj and the development region's .lproj;
// string tables (.strings) are read from there (F4e). Loading a bundle's code is not supported:
// only the main program's bundle has code.
@mode(controlled) module emulator.libraries.cf.bundle;
import core.ffi;
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.locale;
import emulator.libraries.cf.object;
import emulator.libraries.cf.plist;
import emulator.libraries.cf.string;
import emulator.libraries.cf.url;
import emulator.runtime.sysinfo;

extern "C" {
    c_int stat(const c_char* path, u8* st);
    c_int open(const c_char* path, c_int flags, ...);
    i64 read(c_int fd, c_void* buf, usize n);
    c_int close(c_int fd);
    c_void* opendir(const c_char* path);
    u8* readdir(c_void* dir);
    c_int closedir(c_void* dir);
    c_char* getcwd(c_char* buf, usize size);
}

public constexpr u64 TYPE = 32;
// +16 the bundle's directory URL, +24 the information dictionary, +32 the
// layout (L_APP, L_FLAT, L_PLAIN), +40 the chosen localization (0 until
// first used).
constexpr usize SIZE = 48;
public constexpr u64 L_APP = 0;
public constexpr u64 L_FLAT = 1;
public constexpr u64 L_PLAIN = 2;

public bool is_bundle(u64 b) { return b != 0 && base.type_of(b) == TYPE; }
public u64 url_of(u64 b) { return base.load64(b + 16); }
public u64 info_of(u64 b) { return base.load64(b + 24); }
public u64 layout_of(u64 b) { return base.load64(b + 32); }

void check(u64 b, str what) {
    if (!is_bundle(b)) base.fatal_in(what, "not a CFBundle");
}

// ---- files --------------------------------------------------------------------------------------

const c_char* zpath(buf.Buf& b) {
    buf.byte(b, 0);
    b->len = b->len - 1;
    unsafe { return ptr_from_addr::<c_char>(usize(b->p)); }
}
// 1 regular file, 2 directory, 0 missing or other.
u32 kind(buf.Buf& b) {
    u8[144] st = {};
    c_int r = 0;
    unsafe { r = stat(zpath(b), &mut st[0]); }
    if (r != 0) return 0;
    u32 mode = u32(st[24]) | (u32(st[25]) << 8);
    if ((mode & 0xf000) == 0x8000) return 1;
    if ((mode & 0xf000) == 0x4000) return 2;
    return 0;
}
// The whole file at b's path appended to out; false when unreadable.
bool read_all(buf.Buf& b, buf.Buf& out) {
    c_int fd = 0;
    unsafe { fd = open(zpath(b), 0x80000); }
    if (fd < 0) return false;
    u8[16384] chunk = {};
    bool ok = true;
    while (true) {
        i64 n = 0;
        unsafe { n = read(fd, ptr_cast::<c_void*>(&mut chunk[0]), 16384); }
        if (n < 0) {
            ok = false;
            break;
        }
        if (n == 0) break;
        buf.bytes(out, u64(usize(addr(&chunk[0]))), usize(n));
        if (out->len > 16777216) {
            ok = false;   // an Info.plist is never this big
            break;
        }
    }
    unsafe { close(fd); }
    return ok;
}

// The directory path of bundle b (no trailing '/') in out.
void dir_into(u64 b, buf.Buf& out) {
    out->len = 0;
    url.file_path_into(url_of(b), out);
}

// The information dictionary (+1) of the bundle at dir (its path bytes),
// and its layout. Always a dictionary.
u64 read_info(str<'static> dir, u64& layout) {
    buf.Buf p = buf.make();
    buf.text(&mut p, dir);
    buf.text(&mut p, "/Contents/Info.plist");
    *layout = L_APP;
    if (kind(&mut p) != 1) {
        p.len = 0;
        buf.text(&mut p, dir);
        buf.text(&mut p, "/Info.plist");
        *layout = L_FLAT;
        if (kind(&mut p) != 1) *layout = L_PLAIN;
    }
    u64 info = 0;
    if (*layout != L_PLAIN) {
        buf.Buf body = buf.make();
        if (read_all(&mut p, &mut body)) {
            str<'static> why = "";
            usize at = 0;
            u64 v = 0;
            i64 format = 0;
            unsafe { v = plist.from_bytes(slice_from_raw(ptr_from_addr::<u8>(usize(body.p)), body.len), plist.IMMUTABLE, &mut format, &mut why, &mut at); }
            if (v != 0 && base.type_of(v) == base.TYPE_DICTIONARY) {
                info = v;
            } else {
                if (v != 0) {
                    object.release(v);
                    why = "the top level is not a dictionary";
                }
                log.warn("{}: ignored ({} at byte {})", buf.view(&p), why, at);
            }
        }
        buf.release(&mut body);
    }
    buf.release(&mut p);
    if (info == 0) info = dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), false);
    return info;
}

// ---- bundles ------------------------------------------------------------------------------------

// Every bundle made, so that one directory gives one bundle (and
// CFBundleGetBundleWithIdentifier can find it); kept for the process's
// life, as CF keeps bundles.
static u64[256] MADE = {};
static usize MADE_LEN = 0;
static u64 MAIN = 0;
static bool MAIN_DONE = false;
static u64 LOCK = 0;

void lock() { unsafe { while (atomic_cas::<u64>(&mut LOCK, 0, 1, seq_cst, seq_cst) != 0) {} } }
void unlock() { unsafe { atomic_store::<u64>(&mut LOCK, 0, seq_cst); } }

// The bundle (+0, kept) for directory path bytes dir (absolute, no
// trailing '/'), or 0 when dir is not a directory.
u64 bundle_at(str<'static> dir) {
    buf.Buf p = buf.make();
    buf.text(&mut p, dir);
    bool is_dir = kind(&mut p) == 2;
    buf.release(&mut p);
    if (!is_dir) return 0;
    u64 u = url.file_url(dir, 1);
    if (u == 0) return 0;
    lock();
    unsafe {
        for (usize i = 0; i < MADE_LEN; i++) {
            if (object.equal(url_of(MADE[i]), u)) {
                u64 found = MADE[i];
                unlock();
                object.release(u);
                return found;
            }
        }
    }
    unlock();
    u64 layout = 0;
    u64 info = read_info(dir, &mut layout);
    u64 b = base.create(TYPE, SIZE, 0);
    if (b == 0) base.fatal("CFBundle: out of memory");
    base.store64(b + 16, u);
    base.store64(b + 24, info);
    base.store64(b + 32, layout);
    lock();
    unsafe {
        if (MADE_LEN < 256) {
            MADE[MADE_LEN] = b;
            MADE_LEN++;
        }
    }
    unlock();
    return b;
}

// The absolute form of path bytes p (relative ones against the current
// directory), without a trailing '/', in out.
void absolute_into(str<'static> p, buf.Buf& out) {
    out->len = 0;
    if (p.len == 0 || p[0] != u8('/')) {
        u8[4096] cwd = {};
        c_char* r = null;
        unsafe { r = getcwd(ptr_cast::<c_char*>(&mut cwd[0]), 4096); }
        if (r != null) {
            unsafe { buf.text(out, ffi.to_str(r)); }
        }
        buf.byte(out, u8('/'));
    }
    buf.text(out, p);
    while (out->len > 1 && base.load8(out->p + u64(out->len - 1)) == u8('/')) out->len = out->len - 1;
}

// The directory of the main bundle for the program at exe (absolute):
// X.app for X.app/Contents/MacOS/prog when X.app/Contents/Info.plist
// exists, else the program's directory.
public void main_dir_into(str<'static> exe, buf.Buf& out) {
    usize slash = exe.len;
    while (slash > 0 && exe[slash - 1] != u8('/')) slash--;
    usize dir = slash > 1 ? slash - 1 : slash;
    out->len = 0;
    buf.text(out, exe.sub(0, dir));
    if (out->len == 0) buf.byte(out, u8('/'));
    str<'static> d = buf.view(out);
    str suffix = "/Contents/MacOS";
    if (d.len > suffix.len && base.same(d.sub(d.len - suffix.len, d.len), suffix)) {
        buf.Buf p = buf.make();
        buf.text(&mut p, d.sub(0, d.len - suffix.len));
        buf.text(&mut p, "/Contents/Info.plist");
        bool app = kind(&mut p) == 1;
        buf.release(&mut p);
        if (app) out->len = out->len - suffix.len;
    }
}

// Set at start (the current directory may change later).
static u8[4096] EXE = {};
static usize EXE_LEN = 0;
public void init() {
    base.register(TYPE, "CFBundle", base.fn_addr(quasar_cf_bundle_finalize), 0, 0, base.fn_addr(quasar_cf_bundle_describe_op));
    capture();
}
void capture() {
    str<'static> e = sysinfo.exe_path();
    if (e.len == 0) return;
    buf.Buf a = buf.make();
    absolute_into(e, &mut a);
    unsafe {
        if (a.len < 4096) {
            for (usize i = 0; i < a.len; i++) EXE[i] = base.load8(a.p + u64(i));
            EXE_LEN = a.len;
        }
    }
    buf.release(&mut a);
}

public u64 main_bundle() {
    lock();
    unsafe {
        if (MAIN_DONE) {
            unlock();
            return MAIN;
        }
    }
    unlock();
    u64 m = 0;
    unsafe {
        if (EXE_LEN == 0) capture();
        if (EXE_LEN > 0) {
            str<'static> e = &EXE;
            buf.Buf d = buf.make();
            main_dir_into(e.sub(0, EXE_LEN), &mut d);
            m = bundle_at(buf.view(&d));
            buf.release(&mut d);
        }
    }
    lock();
    unsafe {
        if (!MAIN_DONE) {
            MAIN = m;
            MAIN_DONE = true;
        }
        m = MAIN;
    }
    unlock();
    return m;
}

// The string value of key in b's information dictionary, or 0.
public u64 info_string(u64 b, str key) {
    u64 k = string.from_str(key);
    u64 v = dictionary.quasar_CFDictionaryGetValue(info_of(b), k);
    object.release(k);
    if (v == 0 || !string.is_string(v)) return 0;
    return v;
}

// The resources directory path of b in out.
public void resources_into(u64 b, buf.Buf& out) {
    dir_into(b, out);
    if (layout_of(b) == L_APP) buf.text(out, "/Contents/Resources");
}

// The executable's path of b in out; false when b names none (or it is
// not there), except for the main bundle of a bare program.
public bool executable_into(u64 b, buf.Buf& out) {
    u64 name = info_string(b, "CFBundleExecutable");
    if (name == 0) {
        if (b == main_bundle() && layout_of(b) == L_PLAIN) {
            out->len = 0;
            unsafe {
                str<'static> e = &EXE;
                buf.text(out, e.sub(0, EXE_LEN));
            }
            return true;
        }
        return false;
    }
    buf.Buf n = buf.make();
    string.utf8(name, &mut n);
    str<'static> nv = buf.view(&n);
    bool plain = nv.len > 0 && !base.same(nv, ".") && !base.same(nv, "..");
    for (usize i = 0; i < nv.len; i++) {
        if (nv[i] == u8('/')) plain = false;
    }
    dir_into(b, out);
    if (layout_of(b) == L_APP) buf.text(out, "/Contents/MacOS");
    buf.byte(out, u8('/'));
    buf.text(out, nv);
    buf.release(&mut n);
    return plain && kind(out) == 1;
}

// The development region's .lproj name, "en" when the bundle names none.
void dev_region_into(u64 b, buf.Buf& out) {
    out->len = 0;
    u64 r = info_string(b, "CFBundleDevelopmentRegion");
    if (r != 0) {
        string.utf8(r, out);
    } else {
        buf.text(out, "en");
    }
}

// Path bytes of name.ext (ext may be empty; name may hold the extension)
// in subdir of b's resources, then in the chosen localization's .lproj,
// Base.lproj and the development region's .lproj; false when none exists.
public bool resource_into(u64 b, str<'static> name, str<'static> ext, str<'static> subdir, buf.Buf& out) {
    buf.Buf region = buf.make();
    dev_region_into(b, &mut region);
    buf.Buf mine = buf.make();
    string.utf8(chosen(b), &mut mine);
    bool found = false;
    for (u32 place = 0; place < 4 && !found; place++) {
        resources_into(b, out);
        if (place == 1) {
            buf.byte(out, u8('/'));
            buf.text(out, buf.view(&mine));
            buf.text(out, ".lproj");
        }
        if (place == 2) buf.text(out, "/Base.lproj");
        if (place == 3) {
            buf.byte(out, u8('/'));
            buf.text(out, buf.view(&region));
            buf.text(out, ".lproj");
        }
        if (subdir.len > 0) {
            buf.byte(out, u8('/'));
            buf.text(out, subdir);
        }
        buf.byte(out, u8('/'));
        buf.text(out, name);
        if (ext.len > 0) {
            if (ext[0] != u8('.')) buf.byte(out, u8('.'));
            buf.text(out, ext);
        }
        found = kind(out) != 0;
    }
    buf.release(&mut mine);
    buf.release(&mut region);
    return found;
}

// The names in directory path bytes dir, sorted, without "." and "..",
// that end in "." + ext (any name when ext is empty): a mutable CFArray of
// CFStrings (+1).
public u64 names_in(str<'static> dir, str<'static> ext) {
    u64 a = array.make(object.array_callbacks(), true);
    buf.Buf p = buf.make();
    buf.text(&mut p, dir);
    c_void* d = null;
    unsafe { d = opendir(zpath(&mut p)); }
    buf.release(&mut p);
    if (d == null) return a;
    while (true) {
        u8* e = null;
        unsafe { e = readdir(d); }
        if (e == null) break;
        str<'static> n = "";
        unsafe { n = ffi.to_str(ptr_from_addr::<c_char>(addr(e) + 19)); }
        if (base.same(n, ".") || base.same(n, "..")) continue;
        if (ext.len > 0) {
            usize skip = ext[0] == u8('.') ? 1 : 0;
            usize el = ext.len - skip;
            if (n.len <= el + 1 || n[n.len - el - 1] != u8('.') || !base.same(n.sub(n.len - el, n.len), ext.sub(skip, ext.len))) continue;
        }
        u64 s = string.from_bytes(u64(usize(addr(n.as_ptr()))), n.len, string.ENC_UTF8);
        if (s == 0) continue;
        i64 at = array.count(a);
        while (at > 0 && string.quasar_CFStringCompare(array.value(a, at - 1), s, 0) > 0) at--;
        array.insert(a, at, s);
        object.release(s);
    }
    unsafe { closedir(d); }
    return a;
}

// A file URL (+1) for path bytes in b.
u64 url_for(buf.Buf& b, i32 dir) { return url.file_url(buf.view(b), dir); }

// The bytes of CFString s (or "" for 0) in b; its view.
str<'static> text_of(u64 s, buf.Buf& b) {
    b->len = 0;
    if (s != 0 && string.is_string(s)) string.utf8(s, b);
    return buf.view(b);
}

// ---- the C interface ----------------------------------------------------------------------------

public extern "C" u64 quasar_CFBundleGetTypeID() { return TYPE; }
public extern "C" u64 quasar_CFBundleGetMainBundle() { return main_bundle(); }
// The bundle for a directory URL (+1), or NULL when it is not a directory.
public extern "C" u64 quasar_CFBundleCreate(u64 alloc, u64 u) {
    if (u == 0 || !url.is_url(u)) return 0;
    buf.Buf p = buf.make();
    u64 b = 0;
    if (url.file_path_into(u, &mut p)) {
        buf.Buf a = buf.make();
        absolute_into(buf.view(&p), &mut a);
        b = bundle_at(buf.view(&a));
        buf.release(&mut a);
    }
    buf.release(&mut p);
    if (b != 0) object.retain(b);
    return b;
}
public extern "C" u64 quasar_CFBundleGetBundleWithIdentifier(u64 ident) {
    if (ident == 0 || !string.is_string(ident)) return 0;
    main_bundle();
    lock();
    u64 r = 0;
    unsafe {
        for (usize i = 0; i < MADE_LEN && r == 0; i++) {
            u64 id = info_string(MADE[i], "CFBundleIdentifier");
            if (id != 0 && object.equal(id, ident)) r = MADE[i];
        }
    }
    unlock();
    return r;
}
public extern "C" u64 quasar_CFBundleCopyBundleURL(u64 b) {
    check(b, "CFBundleCopyBundleURL");
    object.retain(url_of(b));
    return url_of(b);
}
public extern "C" u64 quasar_CFBundleGetIdentifier(u64 b) {
    check(b, "CFBundleGetIdentifier");
    return info_string(b, "CFBundleIdentifier");
}
public extern "C" u64 quasar_CFBundleGetInfoDictionary(u64 b) {
    check(b, "CFBundleGetInfoDictionary");
    return info_of(b);
}
// The InfoPlist.strings table of the chosen localization, or NULL.
public extern "C" u64 quasar_CFBundleGetLocalInfoDictionary(u64 b) {
    check(b, "CFBundleGetLocalInfoDictionary");
    return table_of(b, "InfoPlist");
}
public extern "C" u64 quasar_CFBundleGetValueForInfoDictionaryKey(u64 b, u64 key) {
    check(b, "CFBundleGetValueForInfoDictionaryKey");
    if (key == 0) return 0;
    // A localized value (InfoPlist.strings) first.
    u64 local = table_of(b, "InfoPlist");
    u64 v = local != 0 ? dictionary.quasar_CFDictionaryGetValue(local, key) : 0;
    return v != 0 ? v : dictionary.quasar_CFDictionaryGetValue(info_of(b), key);
}
public extern "C" u64 quasar_CFBundleGetDevelopmentRegion(u64 b) {
    check(b, "CFBundleGetDevelopmentRegion");
    return info_string(b, "CFBundleDevelopmentRegion");
}
public extern "C" u64 quasar_CFBundleCopyResourcesDirectoryURL(u64 b) {
    check(b, "CFBundleCopyResourcesDirectoryURL");
    buf.Buf p = buf.make();
    resources_into(b, &mut p);
    u64 u = url_for(&mut p, 1);
    buf.release(&mut p);
    return u;
}
public extern "C" u64 quasar_CFBundleCopyExecutableURL(u64 b) {
    check(b, "CFBundleCopyExecutableURL");
    buf.Buf p = buf.make();
    u64 u = executable_into(b, &mut p) ? url_for(&mut p, 0) : 0;
    buf.release(&mut p);
    return u;
}
public extern "C" u64 quasar_CFBundleCopyResourceURL(u64 b, u64 name, u64 ext, u64 subdir) {
    check(b, "CFBundleCopyResourceURL");
    if (name == 0) return 0;
    buf.Buf nb = buf.make();
    buf.Buf eb = buf.make();
    buf.Buf sb = buf.make();
    buf.Buf p = buf.make();
    u64 u = 0;
    if (resource_into(b, text_of(name, &mut nb), text_of(ext, &mut eb), text_of(subdir, &mut sb), &mut p)) u = url_for(&mut p, -1);
    buf.release(&mut p);
    buf.release(&mut sb);
    buf.release(&mut eb);
    buf.release(&mut nb);
    return u;
}
// URLs of the resources with extension ext (any for NULL) in subdir.
public extern "C" u64 quasar_CFBundleCopyResourceURLsOfType(u64 b, u64 ext, u64 subdir) {
    check(b, "CFBundleCopyResourceURLsOfType");
    buf.Buf d = buf.make();
    buf.Buf eb = buf.make();
    buf.Buf sb = buf.make();
    resources_into(b, &mut d);
    str<'static> sub = text_of(subdir, &mut sb);
    if (sub.len > 0) {
        buf.byte(&mut d, u8('/'));
        buf.text(&mut d, sub);
    }
    u64 names = names_in(buf.view(&d), text_of(ext, &mut eb));
    u64 r = array.make(object.array_callbacks(), false);
    usize base_len = d.len;
    for (i64 i = 0; i < array.count(names); i++) {
        d.len = base_len;
        buf.byte(&mut d, u8('/'));
        string.utf8(array.value(names, i), &mut d);
        u64 u = url_for(&mut d, -1);
        if (u != 0) {
            array.append(r, u);
            object.release(u);
        }
    }
    object.release(names);
    buf.release(&mut sb);
    buf.release(&mut eb);
    buf.release(&mut d);
    return r;
}
// The localizations: the names of the resources' .lproj directories
// (without ".lproj"; "Base" left out), sorted.
public extern "C" u64 quasar_CFBundleCopyBundleLocalizations(u64 b) {
    check(b, "CFBundleCopyBundleLocalizations");
    buf.Buf d = buf.make();
    resources_into(b, &mut d);
    u64 names = names_in(buf.view(&d), "lproj");
    buf.release(&mut d);
    u64 r = array.make(object.array_callbacks(), false);
    for (i64 i = 0; i < array.count(names); i++) {
        u64 n = array.value(names, i);
        i64 len = string.length(n) - 6;
        u64 l = string.quasar_CFStringCreateWithSubstring(0, n, string.Range{.loc = 0, .len = len});
        if (!base.same(text_of(l, &mut d), "Base")) array.append(r, l);
        object.release(l);
    }
    buf.release(&mut d);
    object.release(names);
    return r;
}
// The information dictionary (+1) of the bundle at a directory URL, or
// NULL when it is not a directory.
public extern "C" u64 quasar_CFBundleCopyInfoDictionaryInDirectory(u64 u) {
    u64 b = quasar_CFBundleCreate(0, u);
    if (b == 0) return 0;
    u64 info = info_of(b);
    object.retain(info);
    object.release(b);
    return info;
}

public extern "C" void quasar_cf_bundle_finalize(u64 b) {
    object.release(url_of(b));
    object.release(info_of(b));
    if (base.load64(b + 40) != 0) object.release(base.load64(b + 40));
}
public extern "C" u64 quasar_cf_bundle_describe_op(u64 b) {
    u64 m = string.empty_mutable();
    string.append_str(m, "CFBundle <");
    buf.Buf p = buf.make();
    dir_into(b, &mut p);
    string.append_str(m, buf.view(&p));
    buf.release(&mut p);
    string.append_str(m, ">");
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return r;
}

// ---- localization (F4e) -------------------------------------------------------------------------
//
// The user's languages: the source Foundation installs (the AppleLanguages
// preference, from the argument domain or the application's search list)
// when it gives a list, else
// CFLocaleCopyPreferredLanguages (LANGUAGE, LC_ALL, LC_MESSAGES, LANG).
// A bundle's localization is chosen once, at its first use, as macOS
// fixes it for the process: the first of the user's languages that the
// bundle has (exactly, or a shorter form of it, "fr-CA" giving "fr", or
// one with the same language, "en" giving "en-GB"), else the development
// region when the bundle has it, else the first localization, else the
// development region (or "en") when it has none. Names compare without
// case, with "_" as "-", and the old names English, French, German,
// Japanese, Spanish, Italian and Dutch as their codes.

static u64 LANGUAGES = 0;
// f: a C function taking one ignored argument and returning a CFArray of
// strings (+1) or NULL.
public void set_languages(u64 f) { unsafe { LANGUAGES = f; } }

// v is a non-empty CFArray of CFStrings.
public bool is_language_list(u64 v) {
    if (v == 0 || base.type_of(v) != base.TYPE_ARRAY || array.count(v) == 0) return false;
    for (i64 i = 0; i < array.count(v); i++) {
        if (!string.is_string(array.value(v, i))) return false;
    }
    return true;
}

// The user's languages (+1), never empty.
public u64 languages() {
    u64 f = 0;
    unsafe { f = LANGUAGES; }
    if (f != 0) {
        u64 v = base.call1(f, 0);
        if (is_language_list(v)) return v;
        if (v != 0) object.release(v);
    }
    return locale.quasar_CFLocaleCopyPreferredLanguages();
}

u8 lower_ascii(u8 c) { return c >= u8('A') && c <= u8('Z') ? c + 32 : c; }

// The comparable form of localization name s in out: lowercase ASCII, "_"
// as "-", old names as codes.
void norm_into(u64 s, buf.Buf& out) {
    out->len = 0;
    buf.Buf t = buf.make();
    string.utf8(s, &mut t);
    str<'static> v = buf.view(&t);
    str<'static>[7] old = {"English", "French", "German", "Japanese", "Spanish", "Italian", "Dutch"};
    str<'static>[7] code = {"en", "fr", "de", "ja", "es", "it", "nl"};
    bool done = false;
    for (usize k = 0; k < 7 && !done; k++) {
        if (base.same(v, old[k])) {
            buf.text(out, code[k]);
            done = true;
        }
    }
    if (!done) {
        unsafe {
            for (usize i = 0; i < v.len; i++) {
                u8 c = v.as_ptr()[i];
                buf.byte(out, c == u8('_') ? u8('-') : lower_ascii(c));
            }
        }
    }
    buf.release(&mut t);
}

// The length of the language part of normalized name v (up to the first "-").
usize language_len(str<'static> v) {
    usize n = 0;
    unsafe { while (n < v.len && v.as_ptr()[n] != u8('-')) n++; }
    return n;
}

// The index in locs (CFStrings) that matches wanted, or -1: exactly, then
// wanted shortened at each "-" from the end, then any with its language.
i64 match_in(u64 locs, u64 wanted) {
    buf.Buf w = buf.make();
    buf.Buf l = buf.make();
    norm_into(wanted, &mut w);
    i64 found = -1;
    usize len = w.len;
    // Exact, then shorter forms.
    while (found < 0 && len > 0) {
        str<'static> want = buf.view(&w).sub(0, len);
        for (i64 i = 0; i < array.count(locs) && found < 0; i++) {
            norm_into(array.value(locs, i), &mut l);
            if (base.same(buf.view(&l), want)) found = i;
        }
        usize k = len;
        unsafe { while (k > 0 && buf.view(&w).as_ptr()[k - 1] != u8('-')) k--; }
        len = k > 0 ? k - 1 : 0;
    }
    if (found < 0 && w.len > 0) {
        str<'static> all = buf.view(&w);
        str<'static> lang = all.sub(0, language_len(all));
        for (i64 i = 0; i < array.count(locs) && found < 0; i++) {
            norm_into(array.value(locs, i), &mut l);
            str<'static> lv = buf.view(&l);
            if (base.same(lv.sub(0, language_len(lv)), lang)) found = i;
        }
    }
    buf.release(&mut l);
    buf.release(&mut w);
    return found;
}

// The element (+0) of locs to use for the languages prefs, with dev (or
// 0) as the fallback; 0 when locs is empty.
u64 pick(u64 locs, u64 prefs, u64 dev) {
    if (locs == 0 || array.count(locs) == 0) return 0;
    for (i64 p = 0; prefs != 0 && p < array.count(prefs); p++) {
        u64 want = array.value(prefs, p);
        if (!string.is_string(want)) continue;
        i64 i = match_in(locs, want);
        if (i >= 0) return array.value(locs, i);
    }
    if (dev != 0) {
        buf.Buf d = buf.make();
        buf.Buf l = buf.make();
        norm_into(dev, &mut d);
        i64 found = -1;
        for (i64 i = 0; i < array.count(locs) && found < 0; i++) {
            norm_into(array.value(locs, i), &mut l);
            if (base.same(buf.view(&l), buf.view(&d))) found = i;
        }
        buf.release(&mut l);
        buf.release(&mut d);
        if (found >= 0) return array.value(locs, found);
    }
    return array.value(locs, 0);
}

// The localization (+0) chosen for b (see above).
public u64 chosen(u64 b) {
    u64 have = 0;
    unsafe { have = atomic_load::<u64>(ptr_from_addr::<u64>(usize(b + 40)), seq_cst); }
    if (have != 0) return have;
    u64 locs = quasar_CFBundleCopyBundleLocalizations(b);
    u64 prefs = languages();
    u64 dev = info_string(b, "CFBundleDevelopmentRegion");
    u64 c = pick(locs, prefs, dev);
    if (c == 0) c = dev;
    u64 r = c != 0 ? string.quasar_CFStringCreateCopy(0, c) : string.from_str("en");
    object.release(prefs);
    object.release(locs);
    u64 old = 0;
    unsafe { old = atomic_cas::<u64>(ptr_from_addr::<u64>(usize(b + 40)), 0, r, seq_cst, seq_cst); }
    if (old != 0) {
        object.release(r);
        return old;
    }
    return r;
}

// String tables already read: path (CFString) to dictionary, an empty one
// for a file that is missing or does not read. Kept for the process's
// life, as the bundles are.
static u64 TABLES = 0;

// The table (+0) in the file at path bytes p.
u64 table_at(buf.Buf& p) {
    u64 k = string.from_str(buf.view(p));
    lock();
    u64 t = 0;
    unsafe {
        if (TABLES == 0) TABLES = dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), true);
        t = dictionary.quasar_CFDictionaryGetValue(TABLES, k);
    }
    unlock();
    if (t != 0) {
        object.release(k);
        return t;
    }
    u64 v = 0;
    buf.Buf body = buf.make();
    bool readable = read_all(p, &mut body);
    // String tables are often UTF-16 with a byte order mark (Xcode wrote
    // them so); the property list reader takes UTF-8 text.
    if (readable && body.len >= 2) {
        u8 b0 = base.load8(body.p);
        u8 b1 = base.load8(body.p + 1);
        if ((b0 == 0xff && b1 == 0xfe) || (b0 == 0xfe && b1 == 0xff)) {
            u64 text = string.from_bytes(body.p + 2, body.len - 2, b0 == 0xff ? string.ENC_UTF16LE : string.ENC_UTF16BE);
            body.len = 0;
            if (text == 0) {
                log.warn("{}: ignored (UTF-16 text that does not decode)", buf.view(p));
                readable = false;
            } else {
                string.utf8(text, &mut body);
                object.release(text);
            }
        }
    }
    if (readable) {
        str<'static> why = "";
        usize at = 0;
        i64 format = 0;
        unsafe { v = plist.from_bytes(slice_from_raw(ptr_from_addr::<u8>(usize(body.p)), body.len), plist.IMMUTABLE, &mut format, &mut why, &mut at); }
        if (v == 0 || base.type_of(v) != base.TYPE_DICTIONARY) {
            if (v != 0) {
                object.release(v);
                v = 0;
                why = "the top level is not a dictionary";
            }
            log.warn("{}: ignored ({} at byte {})", buf.view(p), why, at);
        }
    }
    buf.release(&mut body);
    if (v == 0) v = dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), false);
    lock();
    unsafe {
        t = dictionary.quasar_CFDictionaryGetValue(TABLES, k);
        if (t == 0) {
            dictionary.quasar_CFDictionarySetValue(TABLES, k, v);
            t = v;
        }
    }
    unlock();
    object.release(v);
    object.release(k);
    return t;
}

// The table (+0) named name ("Localizable" for an empty name) of b as the
// resources are searched, or 0 when there is none.
public u64 table_of(u64 b, str<'static> name) {
    buf.Buf p = buf.make();
    u64 t = 0;
    if (resource_into(b, name.len > 0 ? name : "Localizable", "strings", "", &mut p)) t = table_at(&mut p);
    buf.release(&mut p);
    return t;
}

// Foundation's text for key in table of b: the table's string, else value
// when it is not empty, else key (+1).
public extern "C" u64 quasar_CFBundleCopyLocalizedString(u64 b, u64 key, u64 value, u64 table) {
    check(b, "CFBundleCopyLocalizedString");
    if (key == 0 || !string.is_string(key)) {
        if (value != 0) object.retain(value);
        return value != 0 ? value : string.from_str("");
    }
    buf.Buf tb = buf.make();
    u64 t = table_of(b, table != 0 && string.is_string(table) ? text_of(table, &mut tb) : "");
    buf.release(&mut tb);
    u64 v = t != 0 ? dictionary.quasar_CFDictionaryGetValue(t, key) : 0;
    if (v == 0 || !string.is_string(v)) v = value != 0 && string.is_string(value) && string.length(value) > 0 ? value : key;
    object.retain(v);
    return v;
}
// The one localization of locs to use for the user's languages, in an
// array (+1); empty when locs is.
public extern "C" u64 quasar_CFBundleCopyPreferredLocalizationsFromArray(u64 locs) {
    return quasar_CFBundleCopyLocalizationsForPreferences(locs, 0);
}
// The same for the languages prefs (the user's for NULL).
public extern "C" u64 quasar_CFBundleCopyLocalizationsForPreferences(u64 locs, u64 prefs) {
    u64 r = array.make(object.array_callbacks(), true);
    if (locs == 0 || base.type_of(locs) != base.TYPE_ARRAY) return r;
    u64 own = prefs != 0 && base.type_of(prefs) == base.TYPE_ARRAY ? 0 : languages();
    u64 m = main_bundle();
    u64 c = pick(locs, own != 0 ? own : prefs, m != 0 ? info_string(m, "CFBundleDevelopmentRegion") : 0);
    if (c != 0 && string.is_string(c)) array.append(r, c);
    if (own != 0) object.release(own);
    return r;
}

// ---- exports ------------------------------------------------------------------------------------

public constexpr u32 COUNT = 19;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFBundleGetTypeID";
        case 1: return "_CFBundleGetMainBundle";
        case 2: return "_CFBundleCreate";
        case 3: return "_CFBundleGetBundleWithIdentifier";
        case 4: return "_CFBundleCopyBundleURL";
        case 5: return "_CFBundleGetIdentifier";
        case 6: return "_CFBundleGetInfoDictionary";
        case 7: return "_CFBundleGetLocalInfoDictionary";
        case 8: return "_CFBundleGetValueForInfoDictionaryKey";
        case 9: return "_CFBundleGetDevelopmentRegion";
        case 10: return "_CFBundleCopyResourcesDirectoryURL";
        case 11: return "_CFBundleCopyExecutableURL";
        case 12: return "_CFBundleCopyResourceURL";
        case 13: return "_CFBundleCopyResourceURLsOfType";
        case 14: return "_CFBundleCopyBundleLocalizations";
        case 15: return "_CFBundleCopyInfoDictionaryInDirectory";
        case 16: return "_CFBundleCopyLocalizedString";
        case 17: return "_CFBundleCopyPreferredLocalizationsFromArray";
        default: return "_CFBundleCopyLocalizationsForPreferences";
    }
}
public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFBundleGetTypeID);
        case 1: return base.fn_addr(quasar_CFBundleGetMainBundle);
        case 2: return base.fn_addr(quasar_CFBundleCreate);
        case 3: return base.fn_addr(quasar_CFBundleGetBundleWithIdentifier);
        case 4: return base.fn_addr(quasar_CFBundleCopyBundleURL);
        case 5: return base.fn_addr(quasar_CFBundleGetIdentifier);
        case 6: return base.fn_addr(quasar_CFBundleGetInfoDictionary);
        case 7: return base.fn_addr(quasar_CFBundleGetLocalInfoDictionary);
        case 8: return base.fn_addr(quasar_CFBundleGetValueForInfoDictionaryKey);
        case 9: return base.fn_addr(quasar_CFBundleGetDevelopmentRegion);
        case 10: return base.fn_addr(quasar_CFBundleCopyResourcesDirectoryURL);
        case 11: return base.fn_addr(quasar_CFBundleCopyExecutableURL);
        case 12: return base.fn_addr(quasar_CFBundleCopyResourceURL);
        case 13: return base.fn_addr(quasar_CFBundleCopyResourceURLsOfType);
        case 14: return base.fn_addr(quasar_CFBundleCopyBundleLocalizations);
        case 15: return base.fn_addr(quasar_CFBundleCopyInfoDictionaryInDirectory);
        case 16: return base.fn_addr(quasar_CFBundleCopyLocalizedString);
        case 17: return base.fn_addr(quasar_CFBundleCopyPreferredLocalizationsFromArray);
        default: return base.fn_addr(quasar_CFBundleCopyLocalizationsForPreferences);
    }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
