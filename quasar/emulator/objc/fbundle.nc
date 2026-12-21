// emulator.objc.fbundle: NSBundle (docs/FOUNDATION.md F3c) over CFBundle,
// after Apple's documentation. NSBundle is not toll-free bridged with
// CFBundle; each NSBundle holds one, and one directory gives one NSBundle.
// Loading code (-load, principalClass) is not supported: -load gives YES
// only for the main bundle, whose code is the program.
@mode(controlled) module emulator.objc.fbundle;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.url;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

// isa, +8 the CFBundle (+0: CF keeps it). The table below holds one
// reference to each NSBundle, so they live as long as the process.
constexpr u32 SIZE = 16;
static u64[256] OBJECTS = {};
static u64[256] OF = {};
static usize COUNT_MADE = 0;
static u64 LOCK = 0;

void lock() { unsafe { while (atomic_cas::<u64>(&mut LOCK, 0, 1, seq_cst, seq_cst) != 0) {} } }
void unlock() { unsafe { atomic_store::<u64>(&mut LOCK, 0, seq_cst); } }

u64 cf(u64 o) { return classes.rd(o + 8); }

// The NSBundle (+0, kept for the process's life) of CFBundle b.
u64 wrap(u64 b) {
    if (b == 0) return 0;
    lock();
    unsafe {
        for (usize i = 0; i < COUNT_MADE; i++) {
            if (OF[i] == b) {
                u64 o = OBJECTS[i];
                unlock();
                return o;
            }
        }
    }
    u64 o = nsobject.create(fbase.cls(fbase.NSBUNDLE), 0);
    classes.wr(o + 8, b);
    unsafe {
        if (COUNT_MADE < 256) {
            OBJECTS[COUNT_MADE] = o;
            OF[COUNT_MADE] = b;
            COUNT_MADE++;
        }
    }
    unlock();
    return o;
}

u64 from_url(u64 u) {
    if (u == 0) return 0;
    u64 b = bundle.quasar_CFBundleCreate(0, u);
    if (b == 0) return 0;
    u64 o = wrap(b);
    object.release(b);
    return o;
}
u64 from_path(u64 p) {
    if (p == 0 || !string.is_string(p)) return 0;
    buf.Buf b = buf.make();
    string.utf8(p, &mut b);
    u64 u = url.file_url(buf.view(&b), 1);
    buf.release(&mut b);
    u64 o = from_url(u);
    if (u != 0) object.release(u);
    return o;
}

extern "C" u64 quasar_NSBundle_mainBundle(u64 c, u64 cmd) { return wrap(bundle.main_bundle()); }
extern "C" u64 quasar_NSBundle_bundleWithPath(u64 c, u64 cmd, u64 p) { return from_path(p); }
extern "C" u64 quasar_NSBundle_bundleWithURL(u64 c, u64 cmd, u64 u) { return from_url(u); }
// -initWithPath: gives the shared bundle for the directory (retained).
extern "C" u64 quasar_NSBundle_initWithPath(u64 o, u64 cmd, u64 p) {
    fbase.drop(o);
    u64 r = from_path(p);
    return r == 0 ? 0 : fbase.retain(r);
}
extern "C" u64 quasar_NSBundle_initWithURL(u64 o, u64 cmd, u64 u) {
    fbase.drop(o);
    u64 r = from_url(u);
    return r == 0 ? 0 : fbase.retain(r);
}
extern "C" u64 quasar_NSBundle_bundleWithIdentifier(u64 c, u64 cmd, u64 ident) {
    return wrap(bundle.quasar_CFBundleGetBundleWithIdentifier(ident));
}
extern "C" u64 quasar_NSBundle_allBundles(u64 c, u64 cmd) {
    u64 a = array.make(object.array_callbacks(), false);
    u64 m = quasar_NSBundle_mainBundle(c, cmd);
    if (m != 0) array.append(a, m);
    return fbase.ar(a);
}

u64 path_string(buf.Buf& b) {
    u64 s = string.from_bytes(b->p, b->len, string.ENC_UTF8);
    return s == 0 ? 0 : fbase.ar(s);
}
extern "C" u64 quasar_NSBundle_bundleURL(u64 o, u64 cmd) { return bundle.url_of(cf(o)); }
extern "C" u64 quasar_NSBundle_bundlePath(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    url.file_path_into(bundle.url_of(cf(o)), &mut b);
    u64 r = path_string(&mut b);
    buf.release(&mut b);
    return r;
}
extern "C" u64 quasar_NSBundle_resourcePath(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    bundle.resources_into(cf(o), &mut b);
    u64 r = path_string(&mut b);
    buf.release(&mut b);
    return r;
}
extern "C" u64 quasar_NSBundle_resourceURL(u64 o, u64 cmd) { return fbase.ar(bundle.quasar_CFBundleCopyResourcesDirectoryURL(cf(o))); }
extern "C" u64 quasar_NSBundle_executablePath(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    u64 r = bundle.executable_into(cf(o), &mut b) ? path_string(&mut b) : 0;
    buf.release(&mut b);
    return r;
}
extern "C" u64 quasar_NSBundle_executableURL(u64 o, u64 cmd) {
    u64 u = bundle.quasar_CFBundleCopyExecutableURL(cf(o));
    return u == 0 ? 0 : fbase.ar(u);
}
extern "C" u64 quasar_NSBundle_bundleIdentifier(u64 o, u64 cmd) { return bundle.quasar_CFBundleGetIdentifier(cf(o)); }
extern "C" u64 quasar_NSBundle_infoDictionary(u64 o, u64 cmd) { return bundle.info_of(cf(o)); }
extern "C" u64 quasar_NSBundle_objectForInfoDictionaryKey(u64 o, u64 cmd, u64 k) {
    return bundle.quasar_CFBundleGetValueForInfoDictionaryKey(cf(o), k);
}
extern "C" u64 quasar_NSBundle_developmentLocalization(u64 o, u64 cmd) { return bundle.quasar_CFBundleGetDevelopmentRegion(cf(o)); }
extern "C" u64 quasar_NSBundle_localizations(u64 o, u64 cmd) { return fbase.ar(bundle.quasar_CFBundleCopyBundleLocalizations(cf(o))); }
// The localization chosen for the bundle (CFBundle, F4e), alone.
extern "C" u64 quasar_NSBundle_preferredLocalizations(u64 o, u64 cmd) {
    u64 a = array.make(object.array_callbacks(), false);
    array.append(a, bundle.chosen(cf(o)));
    return fbase.ar(a);
}
extern "C" u64 quasar_NSBundle_preferredFromArray(u64 c, u64 cmd, u64 locs) {
    return fbase.ar(bundle.quasar_CFBundleCopyLocalizationsForPreferences(locs, 0));
}
extern "C" u64 quasar_NSBundle_preferredFromArrayFor(u64 c, u64 cmd, u64 locs, u64 prefs) {
    return fbase.ar(bundle.quasar_CFBundleCopyLocalizationsForPreferences(locs, prefs));
}
extern "C" u64 quasar_NSBundle_localizedString(u64 o, u64 cmd, u64 key, u64 value, u64 table) {
    return fbase.ar(bundle.quasar_CFBundleCopyLocalizedString(cf(o), key, value, table));
}
// The information dictionary with the values of InfoPlist.strings in
// place of its own (Quasar's reading of "localized").
extern "C" u64 quasar_NSBundle_localizedInfoDictionary(u64 o, u64 cmd) {
    u64 d = dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, bundle.info_of(cf(o)));
    u64 local = bundle.quasar_CFBundleGetLocalInfoDictionary(cf(o));
    for (i64 i = 0; local != 0 && i < dictionary.count(local); i++) {
        dictionary.quasar_CFDictionarySetValue(d, dictionary.key_at(local, i), dictionary.value_at(local, i));
    }
    u64 r = dictionary.quasar_CFDictionaryCreateCopy(0, d);
    object.release(d);
    return fbase.ar(r);
}
extern "C" u8 quasar_NSBundle_load(u64 o, u64 cmd) { return cf(o) == bundle.main_bundle() ? 1 : 0; }
extern "C" u8 quasar_NSBundle_isLoaded(u64 o, u64 cmd) { return cf(o) == bundle.main_bundle() ? 1 : 0; }

u64 resource_path(u64 o, u64 name, u64 ext, u64 dir, bool as_url) {
    if (name == 0 || !string.is_string(name)) return 0;
    u64 u = bundle.quasar_CFBundleCopyResourceURL(cf(o), name, ext, dir);
    if (u == 0) return 0;
    if (as_url) return fbase.ar(u);
    buf.Buf b = buf.make();
    url.file_path_into(u, &mut b);
    object.release(u);
    u64 r = path_string(&mut b);
    buf.release(&mut b);
    return r;
}
extern "C" u64 quasar_NSBundle_pathForResource(u64 o, u64 cmd, u64 name, u64 ext) { return resource_path(o, name, ext, 0, false); }
extern "C" u64 quasar_NSBundle_pathForResourceInDirectory(u64 o, u64 cmd, u64 name, u64 ext, u64 dir) {
    return resource_path(o, name, ext, dir, false);
}
extern "C" u64 quasar_NSBundle_URLForResource(u64 o, u64 cmd, u64 name, u64 ext) { return resource_path(o, name, ext, 0, true); }
extern "C" u64 quasar_NSBundle_URLForResourceSubdirectory(u64 o, u64 cmd, u64 name, u64 ext, u64 dir) {
    return resource_path(o, name, ext, dir, true);
}
extern "C" u64 quasar_NSBundle_URLsForResources(u64 o, u64 cmd, u64 ext, u64 dir) {
    return fbase.ar(bundle.quasar_CFBundleCopyResourceURLsOfType(cf(o), ext, dir));
}
extern "C" u64 quasar_NSBundle_pathsForResources(u64 o, u64 cmd, u64 ext, u64 dir) {
    u64 urls = bundle.quasar_CFBundleCopyResourceURLsOfType(cf(o), ext, dir);
    u64 a = array.make(object.array_callbacks(), false);
    for (i64 i = 0; i < array.count(urls); i++) {
        buf.Buf b = buf.make();
        url.file_path_into(array.value(urls, i), &mut b);
        u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        if (s != 0) {
            array.append(a, s);
            object.release(s);
        }
    }
    object.release(urls);
    return fbase.ar(a);
}
extern "C" u64 quasar_NSBundle_description(u64 o, u64 cmd) {
    u64 m = string.empty_mutable();
    string.append_str(m, "NSBundle <");
    buf.Buf b = buf.make();
    url.file_path_into(bundle.url_of(cf(o)), &mut b);
    u64 p = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    if (p != 0) {
        string.append(m, p);
        object.release(p);
    }
    string.append_str(m, cf(o) == bundle.main_bundle() ? "> (loaded)" : "> (not yet loaded)");
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return fbase.ar(r);
}

public void install() {
    u64 root = nsobject.class_object();
    u64 nb = fbase.define("NSBundle", root, 0, SIZE);
    fbase.set_cls(fbase.NSBUNDLE, nb);
    fbase.cm(nb, "mainBundle", "@16@0:8", base.fn_addr(quasar_NSBundle_mainBundle));
    fbase.cm(nb, "bundleWithPath:", "@24@0:8@16", base.fn_addr(quasar_NSBundle_bundleWithPath));
    fbase.cm(nb, "bundleWithURL:", "@24@0:8@16", base.fn_addr(quasar_NSBundle_bundleWithURL));
    fbase.cm(nb, "bundleWithIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSBundle_bundleWithIdentifier));
    fbase.cm(nb, "allBundles", "@16@0:8", base.fn_addr(quasar_NSBundle_allBundles));
    fbase.im(nb, "initWithPath:", "@24@0:8@16", base.fn_addr(quasar_NSBundle_initWithPath));
    fbase.im(nb, "initWithURL:", "@24@0:8@16", base.fn_addr(quasar_NSBundle_initWithURL));
    fbase.im(nb, "bundleURL", "@16@0:8", base.fn_addr(quasar_NSBundle_bundleURL));
    fbase.im(nb, "bundlePath", "@16@0:8", base.fn_addr(quasar_NSBundle_bundlePath));
    fbase.im(nb, "resourcePath", "@16@0:8", base.fn_addr(quasar_NSBundle_resourcePath));
    fbase.im(nb, "resourceURL", "@16@0:8", base.fn_addr(quasar_NSBundle_resourceURL));
    fbase.im(nb, "executablePath", "@16@0:8", base.fn_addr(quasar_NSBundle_executablePath));
    fbase.im(nb, "executableURL", "@16@0:8", base.fn_addr(quasar_NSBundle_executableURL));
    fbase.im(nb, "bundleIdentifier", "@16@0:8", base.fn_addr(quasar_NSBundle_bundleIdentifier));
    fbase.im(nb, "infoDictionary", "@16@0:8", base.fn_addr(quasar_NSBundle_infoDictionary));
    fbase.im(nb, "localizedInfoDictionary", "@16@0:8", base.fn_addr(quasar_NSBundle_localizedInfoDictionary));
    fbase.im(nb, "localizedStringForKey:value:table:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSBundle_localizedString));
    fbase.cm(nb, "preferredLocalizationsFromArray:", "@24@0:8@16", base.fn_addr(quasar_NSBundle_preferredFromArray));
    fbase.cm(nb, "preferredLocalizationsFromArray:forPreferences:", "@32@0:8@16@24", base.fn_addr(quasar_NSBundle_preferredFromArrayFor));
    fbase.im(nb, "objectForInfoDictionaryKey:", "@24@0:8@16", base.fn_addr(quasar_NSBundle_objectForInfoDictionaryKey));
    fbase.im(nb, "developmentLocalization", "@16@0:8", base.fn_addr(quasar_NSBundle_developmentLocalization));
    fbase.im(nb, "localizations", "@16@0:8", base.fn_addr(quasar_NSBundle_localizations));
    fbase.im(nb, "preferredLocalizations", "@16@0:8", base.fn_addr(quasar_NSBundle_preferredLocalizations));
    fbase.im(nb, "load", "c16@0:8", base.fn_addr(quasar_NSBundle_load));
    fbase.im(nb, "isLoaded", "c16@0:8", base.fn_addr(quasar_NSBundle_isLoaded));
    fbase.im(nb, "pathForResource:ofType:", "@32@0:8@16@24", base.fn_addr(quasar_NSBundle_pathForResource));
    fbase.im(nb, "pathForResource:ofType:inDirectory:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSBundle_pathForResourceInDirectory));
    fbase.im(nb, "URLForResource:withExtension:", "@32@0:8@16@24", base.fn_addr(quasar_NSBundle_URLForResource));
    fbase.im(nb, "URLForResource:withExtension:subdirectory:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSBundle_URLForResourceSubdirectory));
    fbase.im(nb, "URLsForResourcesWithExtension:subdirectory:", "@32@0:8@16@24", base.fn_addr(quasar_NSBundle_URLsForResources));
    fbase.im(nb, "pathsForResourcesOfType:inDirectory:", "@32@0:8@16@24", base.fn_addr(quasar_NSBundle_pathsForResources));
    fbase.im(nb, "description", "@16@0:8", base.fn_addr(quasar_NSBundle_description));
}
