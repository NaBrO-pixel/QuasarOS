// emulator.libraries.coreservices: the subset of CoreServices that real
// binaries import (docs/FRAMEWORKS.md, docs/REAL_APPLICATIONS.md R3).
//
// Launch Services:
// - LSRegisterURL(url, update): the URL must be a file URL naming an
//   application bundle (Contents/Info.plist with a CFBundleExecutable that
//   is there). Quasar keeps no system-wide database: the applications a
//   process registers are its database, for LSCopyApplicationURLsForURL
//   in the same process. The installed applications are the directories
//   `quasar list` scans (APPLICATIONS.md), which registering does not
//   change. Success is noErr (0). Apple names the failure codes
//   (kLSNotAnApplicationErr, kLSNoExecutableErr) without documenting their
//   values, so Quasar's choice is -1 for every failure.
// - LSCopyApplicationURLsForURL(url, roles): the registered applications
//   that can open url, in registration order, or NULL when none can. For a
//   file URL an application qualifies when one of its CFBundleDocumentTypes
//   lists the URL's extension (compared without case) or "*" in
//   CFBundleTypeExtensions; for other URLs when one of its
//   CFBundleURLTypes lists the scheme in CFBundleURLSchemes. Types given
//   only as LSItemContentTypes are not matched (Quasar has no type
//   database), and the role mask is not applied: Apple does not document
//   the LSRolesMask values.
//
// Uniform type identifiers: kUTTypeItem, kUTTypeFolder, kUTTypePlainText,
// kUTTypeApplicationBundle and kUTTypeAppleICNS, whose values are the
// identifiers Apple's "System-Declared Uniform Type Identifiers" lists.
@mode(controlled) module emulator.libraries.coreservices;
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.url;

public str<'static> install_name() { return "/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices"; }

constexpr u32 NCONSTANTS = 5;
static u64[5] CONSTANTS = {};

str<'static> constant_text(u32 i) {
    switch (i) {
        case 0: return "public.item";
        case 1: return "public.folder";
        case 2: return "public.plain-text";
        case 3: return "com.apple.application-bundle";
        default: return "com.apple.icns";
    }
}

public void init() {
    unsafe {
        for (u32 i = 0; i < NCONSTANTS; i++) {
            if (CONSTANTS[usize(i)] != 0) continue;
            u64 s = string.from_str(constant_text(i));
            base.store32(s + 12, 0xffffffff);   // immortal
            CONSTANTS[usize(i)] = s;
        }
    }
}

u64 cell(u32 i) { init(); unsafe { return u64(addr(&CONSTANTS[usize(i)])); } }

// ---- the registered applications ---------------------------------------------------------

constexpr usize MAX_APPS = 64;
static u64[64] APPS = {};      // CFBundle objects, retained
static usize NAPPS = 0;

static u64 LOCK = 0;
void lock() { unsafe { while (atomic_cas::<u64>(&mut LOCK, 0, 1, seq_cst, seq_cst) != 0) {} } }
void unlock() { unsafe { atomic_store::<u64>(&mut LOCK, 0, seq_cst); } }

// The application bundle that file URL u names (+0), or 0 with why set.
u64 app_bundle(u64 u, i32& why) {
    if (u == 0 || !url.is_url(u)) { *why = 1; return 0; }
    buf.Buf p = buf.make();
    bool file = url.file_path_into(u, &mut p);
    buf.release(&mut p);
    if (!file) { *why = 1; return 0; }
    u64 b = bundle.quasar_CFBundleCreate(0, u);
    if (b == 0 || bundle.layout_of(b) != bundle.L_APP) {
        if (b != 0) object.release(b);
        *why = 2;
        return 0;
    }
    buf.Buf e = buf.make();
    bool has = bundle.executable_into(b, &mut e);
    buf.release(&mut e);
    object.release(b);
    if (!has) { *why = 3; return 0; }
    return b;
}

public extern "C" i32 quasar_LSRegisterURL(u64 u, u8 update) {
    i32 why = 0;
    u64 b = app_bundle(u, &mut why);
    if (b == 0) {
        if (why == 1) log.warn("LSRegisterURL: not a file URL; returning -1");
        if (why == 2) log.warn("LSRegisterURL: not an application bundle; returning -1");
        if (why == 3) log.warn("LSRegisterURL: the application's executable is missing; returning -1");
        return -1;
    }
    lock();
    bool known = false;
    unsafe {
        for (usize i = 0; i < NAPPS; i++) {
            if (APPS[i] == b) known = true;
        }
        if (!known && NAPPS < MAX_APPS) {
            object.retain(b);
            APPS[NAPPS] = b;
            NAPPS++;
        }
    }
    unlock();
    return 0;
}

// Whether array a (of strings) holds s, compared without case.
bool lists(u64 a, u64 s) {
    if (a == 0 || base.type_of(a) != base.TYPE_ARRAY) return false;
    i64 n = array.quasar_CFArrayGetCount(a);
    for (i64 i = 0; i < n; i++) {
        u64 v = array.quasar_CFArrayGetValueAtIndex(a, i);
        if (v != 0 && string.is_string(v) && string.compare_range(v, 0, string.length(v), s, string.COMPARE_CASE_INSENSITIVE) == 0) return true;
    }
    return false;
}

// The value of key in dictionary d, or 0.
u64 value(u64 d, str key) {
    if (d == 0 || base.type_of(d) != base.TYPE_DICTIONARY) return 0;
    u64 k = string.from_str(key);
    u64 v = dictionary.quasar_CFDictionaryGetValue(d, k);
    object.release(k);
    return v;
}

// Whether some entry of the array info[list] lists want under key.
bool claims(u64 info, str list, str key, u64 want) {
    u64 types = value(info, list);
    if (types == 0 || base.type_of(types) != base.TYPE_ARRAY) return false;
    u64 star = string.from_str("*");
    bool found = false;
    i64 n = array.quasar_CFArrayGetCount(types);
    for (i64 i = 0; i < n && !found; i++) {
        u64 entry = value(array.quasar_CFArrayGetValueAtIndex(types, i), key);
        if (lists(entry, want)) found = true;
        if (!found && base.same(key, "CFBundleTypeExtensions") && lists(entry, star)) found = true;
    }
    object.release(star);
    return found;
}

public extern "C" u64 quasar_LSCopyApplicationURLsForURL(u64 u, u32 roles) {
    if (u == 0 || !url.is_url(u)) return 0;
    buf.Buf p = buf.make();
    bool file = url.file_path_into(u, &mut p);
    buf.release(&mut p);
    u64 want = file ? url.quasar_CFURLCopyPathExtension(u) : url.quasar_CFURLCopyScheme(u);
    if (want == 0) return 0;
    u64 out = array.quasar_CFArrayCreateMutable(0, 0, object.array_callbacks());
    lock();
    unsafe {
        for (usize i = 0; i < NAPPS; i++) {
            u64 info = bundle.info_of(APPS[i]);
            bool ok = file ? claims(info, "CFBundleDocumentTypes", "CFBundleTypeExtensions", want)
                           : claims(info, "CFBundleURLTypes", "CFBundleURLSchemes", want);
            if (ok) array.quasar_CFArrayAppendValue(out, bundle.url_of(APPS[i]));
        }
    }
    unlock();
    object.release(want);
    if (array.quasar_CFArrayGetCount(out) == 0) {
        object.release(out);
        return 0;
    }
    return out;
}

// ---- exports ---------------------------------------------------------------------------------

constexpr u32 NFUNCTIONS = 2;
public constexpr u32 COUNT = 7;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_LSRegisterURL";
        case 1: return "_LSCopyApplicationURLsForURL";
        case 2: return "_kUTTypeItem";
        case 3: return "_kUTTypeFolder";
        case 4: return "_kUTTypePlainText";
        case 5: return "_kUTTypeApplicationBundle";
        case 6: return "_kUTTypeAppleICNS";
        default: return "";
    }
}

public u64 address(u32 i) {
    if (i >= NFUNCTIONS && i < COUNT) return cell(i - NFUNCTIONS);
    if (i == 0) return base.fn_addr(quasar_LSRegisterURL);
    if (i == 1) return base.fn_addr(quasar_LSCopyApplicationURLsForURL);
    return 0;
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

public bool is_data(str n) {
    for (u32 i = NFUNCTIONS; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}
