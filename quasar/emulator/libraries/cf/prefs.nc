// emulator.libraries.cf.prefs: CFPreferences (docs/FOUNDATION.md F4c),
// after Apple's documentation ("Preferences Programming Topics for Core
// Foundation"), and the store NSUserDefaults uses.
//
// A domain is (application, user, host). The current user's domains are
// files in FD-4's Preferences directory, as on macOS:
//   <Preferences>/<application>.plist                     any host
//   <Preferences>/ByHost/<application>.<host id>.plist    the current host
// with kCFPreferencesAnyApplication stored as ".GlobalPreferences". The
// host id is /etc/machine-id written as a UUID; without it, current-host
// domains are kept in memory only. An application name that is an
// absolute path names the file itself (path + ".plist"), as CF allows; a
// name containing another '/' (or "." or "..") is kept in memory only.
// Domains of any user or of another user or host are kept in memory only
// (writing them would need /Library/Preferences or another account), and
// synchronizing one with changes gives false.
//
// Files are binary property lists. Values are read again when the file
// changes (its inode, size or modification time), so another process's
// writes are seen without synchronizing. Changes are kept until the
// domain is synchronized (or the process exits normally); synchronizing
// re-reads the file, applies only the keys this process changed, and
// writes the result through a temporary file renamed into place, under an
// flock(2) of the Preferences directory, so two processes writing
// different keys do not lose each other's. A domain whose last key is
// removed loses its file. A file that does not read as a dictionary is
// ignored with a warning, and replaced at the next write.
//
// Quasar's choices: values that are not property lists are ignored by the
// setters (CF logs them); no value is ever forced (managed preferences do
// not exist); the files are not fsync'ed (the rename keeps them whole).
@mode(controlled) module emulator.libraries.cf.prefs;
import core.ffi;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.plist;
import emulator.libraries.cf.string;
import emulator.libraries.foundation;
import emulator.runtime.sysinfo;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    i64 read(c_int fd, c_void* buf, usize n);
    i64 write(c_int fd, const c_void* buf, usize n);
    c_int close(c_int fd);
    c_int stat(const c_char* path, u8* st);
    c_int mkdir(const c_char* path, u32 mode);
    c_int rename(const c_char* from, const c_char* to);
    c_int unlink(const c_char* path);
    c_int flock(c_int fd, c_int op);
    c_int getpid();
    c_int atexit(@callconv(c) void fn() f);
}

constexpr c_int O_WRONLY = 1;
constexpr c_int O_CREAT = 0x40;
constexpr c_int O_TRUNC = 0x200;
constexpr c_int O_DIRECTORY = 0x10000;
constexpr c_int O_CLOEXEC = 0x80000;
constexpr c_int LOCK_EX = 2;
constexpr c_int LOCK_UN = 8;
constexpr usize MAX_FILE = 67108864;

// ---- the string constants -------------------------------------------------------------------

public constexpr u32 ANY_APPLICATION = 0;
public constexpr u32 CURRENT_APPLICATION = 1;
public constexpr u32 ANY_HOST = 2;
public constexpr u32 CURRENT_HOST = 3;
public constexpr u32 ANY_USER = 4;
public constexpr u32 CURRENT_USER = 5;
constexpr u32 NCONSTANTS = 6;
static u64[6] CONSTANTS = {};

str<'static> constant_text(u32 i) {
    switch (i) {
        case 0: return "kCFPreferencesAnyApplication";
        case 1: return "kCFPreferencesCurrentApplication";
        case 2: return "kCFPreferencesAnyHost";
        case 3: return "kCFPreferencesCurrentHost";
        case 4: return "kCFPreferencesAnyUser";
        default: return "kCFPreferencesCurrentUser";
    }
}
public u64 constant(u32 i) { unsafe { return CONSTANTS[usize(i)]; } }
public str<'static> constant_name(u32 i) { return constant_text(i); }
u64 cell(u32 i) { unsafe { return u64(addr(&CONSTANTS[usize(i)])); } }

// ---- the lock -------------------------------------------------------------------------------

static u64 LOCK = 0;
void lock() { unsafe { while (atomic_cas::<u64>(&mut LOCK, 0, 1, seq_cst, seq_cst) != 0) {} } }
void unlock() { unsafe { atomic_store::<u64>(&mut LOCK, 0, seq_cst); } }

// ---- domains --------------------------------------------------------------------------------

// Domain i: its application name (a CFString, resolved: never the
// current-application constant), whether it is the current user's and the
// current host's, the values as last read with this process's changes
// applied (a mutable CFDictionary), the changes not yet written (key to
// value, or kCFNull for a removed key) and the file's stamp when read.
constexpr usize MAX_DOMAINS = 128;
static u64[128] D_APP = {};
static bool[128] D_USER = {};
static bool[128] D_HOST = {};
static u64[128] D_VALUES = {};
static u64[128] D_PENDING = {};
static u64[640] D_STAMP = {};
static bool[128] D_READ = {};
static usize NDOMAINS = 0;
static bool EXIT_HOOK = false;

// Suites: application SUITE_APP[k] also searches SUITE_NAME[k].
static u64[64] SUITE_APP = {};
static u64[64] SUITE_NAME = {};
static usize NSUITES = 0;

u64 new_dict() { return dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks()); }
u64 keep(u64 s) {
    base.store32(s + 12, 0xffffffff);   // immortal
    return s;
}

bool same_text(u64 s, str t) {
    if (s == 0 || !string.is_string(s)) return false;
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    bool r = base.same(buf.view(&b), t);
    buf.release(&mut b);
    return r;
}

// The current application's name (+0): the main bundle's identifier, else
// the executable's name, as CF does.
static u64 CURRENT_APP = 0;
u64 current_app() {
    unsafe {
        if (CURRENT_APP != 0) return CURRENT_APP;
    }
    u64 r = 0;
    u64 mb = bundle.main_bundle();
    if (mb != 0) {
        u64 id = bundle.info_string(mb, "CFBundleIdentifier");
        if (id != 0) r = keep(string.quasar_CFStringCreateCopy(0, id));
    }
    if (r == 0) {
        str<'static> e = sysinfo.exe_path();
        usize s = e.len;
        while (s > 0 && e[s - 1] != u8('/')) s--;
        r = keep(string.from_str(e.len > s ? e.sub(s, e.len) : "Unknown"));
    }
    unsafe { CURRENT_APP = r; }
    return r;
}
static u64 GLOBAL_APP = 0;
u64 global_app() {
    unsafe {
        if (GLOBAL_APP == 0) GLOBAL_APP = keep(string.from_str(".GlobalPreferences"));
        return GLOBAL_APP;
    }
}
// The stored application name (+0) for app as callers name it.
public u64 resolve_app(u64 app) {
    if (app == 0 || object.equal(app, constant(CURRENT_APPLICATION))) return current_app();
    if (object.equal(app, constant(ANY_APPLICATION))) return global_app();
    return app;
}
public bool is_current_user(u64 user) {
    if (user == 0 || object.equal(user, constant(CURRENT_USER))) return true;
    if (object.equal(user, constant(ANY_USER))) return false;
    u64 me = foundation.quasar_NSUserName();
    return me != 0 && object.equal(user, me);
}
bool is_current_host(u64 host) { return host != 0 && object.equal(host, constant(CURRENT_HOST)); }
// Another user or host than the current or "any" one: kept in memory as
// its own domain (marked by an app name prefixed with the user or host).
bool other_user(u64 user) {
    return user != 0 && !object.equal(user, constant(ANY_USER)) && !is_current_user(user);
}
bool other_host(u64 host) {
    return host != 0 && !object.equal(host, constant(ANY_HOST)) && !object.equal(host, constant(CURRENT_HOST));
}

// The domain number for (app as stored, user, host), made when missing.
usize domain(u64 app, bool user, bool host) {
    unsafe {
        for (usize i = 0; i < NDOMAINS; i++) {
            if (D_USER[i] == user && D_HOST[i] == host && object.equal(D_APP[i], app)) return i;
        }
        if (NDOMAINS == MAX_DOMAINS) base.fatal_in("CFPreferences", "more than 128 preference domains");
        usize i = NDOMAINS;
        object.retain(app);
        D_APP[i] = app;
        D_USER[i] = user;
        D_HOST[i] = host;
        D_VALUES[i] = new_dict();
        D_PENDING[i] = new_dict();
        D_READ[i] = false;
        NDOMAINS++;
        return i;
    }
}
// The domain for the caller's (app, user, host); other users and hosts get
// a domain of their own, in memory.
usize domain_of(u64 app, u64 user, u64 host) {
    u64 a = resolve_app(app);
    if (other_user(user) || other_host(host)) {
        u64 m = string.empty_mutable();
        string.append_str(m, "\x01");
        if (user != 0) string.append(m, user);
        string.append_str(m, "\x01");
        if (host != 0) string.append(m, host);
        string.append_str(m, "\x01");
        string.append(m, a);
        usize i = domain(m, false, false);
        object.release(m);
        return i;
    }
    return domain(a, is_current_user(user), is_current_host(host));
}

// ---- files ----------------------------------------------------------------------------------

const c_char* zpath(buf.Buf& b) {
    buf.byte(b, 0);
    b->len = b->len - 1;
    unsafe { return ptr_from_addr::<c_char>(usize(b->p)); }
}

// The Preferences directory (FD-4) into out.
void prefs_dir(buf.Buf& out) {
    str<'static> lib = foundation.library();
    if (lib.len > 0) {
        buf.text(out, lib);
    } else {
        buf.text(out, foundation.home_text());
        buf.text(out, "/Library");
    }
    buf.text(out, "/Preferences");
}

// The host id: /etc/machine-id as an upper-case UUID, or "" without one.
static u8[36] HOST_ID = {};
static usize HOST_LEN = 0;
static bool HOST_DONE = false;
str<'static> host_id() {
    unsafe {
        if (!HOST_DONE) {
            HOST_DONE = true;
            buf.Buf p = buf.make();
            buf.text(&mut p, "/etc/machine-id");
            buf.Buf t = buf.make();
            if (read_whole(&mut p, &mut t) && t.len >= 32) {
                str<'static> v = buf.view(&t);
                bool ok = true;
                usize k = 0;
                for (usize i = 0; i < 32 && ok; i++) {
                    u8 c = v[i];
                    if (c >= u8('a') && c <= u8('f')) c = c - 32;
                    ok = (c >= u8('0') && c <= u8('9')) || (c >= u8('A') && c <= u8('F'));
                    if (i == 8 || i == 12 || i == 16 || i == 20) {
                        HOST_ID[k] = u8('-');
                        k++;
                    }
                    HOST_ID[k] = c;
                    k++;
                }
                if (ok) HOST_LEN = 36;
            }
            buf.release(&mut p);
            buf.release(&mut t);
        }
        str<'static> s = &HOST_ID;
        return s.sub(0, HOST_LEN);
    }
}

// Domain i's file into out, or false when it is kept in memory only.
bool domain_path(usize i, buf.Buf& out) {
    u64 app = 0;
    bool user = false;
    bool host = false;
    unsafe {
        app = D_APP[i];
        user = D_USER[i];
        host = D_HOST[i];
    }
    if (!user) return false;
    buf.Buf n = buf.make();
    string.utf8(app, &mut n);
    str<'static> name = buf.view(&n);
    bool ok = name.len > 0;
    if (ok && name[0] == u8('/')) {
        // An absolute path: the file itself (any host only).
        ok = !host;
        if (ok) {
            buf.text(out, name);
            buf.text(out, ".plist");
        }
    } else if (ok) {
        for (usize k = 0; k < name.len && ok; k++) {
            if (name[k] == u8('/') || name[k] == 0) ok = false;
        }
        if (base.same(name, ".") || base.same(name, "..")) ok = false;
        if (ok && host && host_id().len == 0) ok = false;
        if (ok) {
            prefs_dir(out);
            if (host) {
                buf.text(out, "/ByHost/");
                buf.text(out, name);
                buf.text(out, ".");
                buf.text(out, host_id());
            } else {
                buf.text(out, "/");
                buf.text(out, name);
            }
            buf.text(out, ".plist");
        }
    }
    buf.release(&mut n);
    return ok;
}

// The whole file at p's path into out; false when it cannot be read.
bool read_whole(buf.Buf& p, buf.Buf& out) {
    c_int fd = 0;
    unsafe { fd = open(zpath(p), O_CLOEXEC); }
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
        if (out->len > MAX_FILE) {
            ok = false;
            break;
        }
    }
    unsafe { close(fd); }
    return ok;
}

// The stamp of p's file (inode, device, size, modification seconds and
// nanoseconds) into s[0..5]; all zero when it does not exist.
void stamp_of(buf.Buf& p, u64* s) {
    u8[144] st = {};
    c_int r = 0;
    unsafe { r = stat(zpath(p), &mut st[0]); }
    for (usize k = 0; k < 5; k++) {
        u64 v = 0;
        if (r == 0) {
            usize at = k == 0 ? 8 : (k == 1 ? 0 : (k == 2 ? 48 : (k == 3 ? 88 : 96)));
            for (usize b = 0; b < 8; b++) v = v | (u64(st[at + b]) << (8 * u64(b)));
        }
        unsafe { *ptr_from_addr::<u64>(addr(s) + k * 8) = v; }
    }
}
bool stamp_same(usize i, const u64* s) {
    unsafe {
        for (usize k = 0; k < 5; k++) {
            if (D_STAMP[i * 5 + k] != *ptr_from_addr::<u64>(addr(s) + k * 8)) return false;
        }
    }
    return true;
}
void stamp_set(usize i, const u64* s) {
    unsafe {
        for (usize k = 0; k < 5; k++) D_STAMP[i * 5 + k] = *ptr_from_addr::<u64>(addr(s) + k * 8);
    }
}

// The dictionary (+1, mutable) in p's file: empty when there is no file;
// a file that does not read as a dictionary gives an empty one and a
// warning.
u64 read_domain(buf.Buf& p) {
    buf.Buf t = buf.make();
    u64 d = 0;
    if (read_whole(p, &mut t)) {
        i64 f = 0;
        str<'static> why = "";
        usize at = 0;
        u64 v = 0;
        unsafe { v = plist.from_bytes(slice_from_raw(ptr_from_addr::<u8>(usize(t.p)), t.len), plist.IMMUTABLE, &mut f, &mut why, &mut at); }
        if (v != 0 && base.type_of(v) == base.TYPE_DICTIONARY) {
            d = dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, v);
        } else {
            if (v != 0) {
                why = "the top level is not a dictionary";
                at = 0;
            }
            log.warn("{}: preferences ignored ({} at byte {})", buf.view(p), why, at);
        }
        if (v != 0) object.release(v);
    }
    buf.release(&mut t);
    return d != 0 ? d : new_dict();
}

// Applies domain i's changes to d.
void apply_pending(usize i, u64 d) {
    u64 pend = 0;
    unsafe { pend = D_PENDING[i]; }
    for (i64 k = 0; k < dictionary.count(pend); k++) {
        u64 key = dictionary.key_at(pend, k);
        u64 v = dictionary.value_at(pend, k);
        if (v == number.null_obj()) {
            dictionary.quasar_CFDictionaryRemoveValue(d, key);
        } else {
            dictionary.quasar_CFDictionarySetValue(d, key, v);
        }
    }
}

// Reads domain i's file again when it changed since it was last read.
void refresh(usize i) {
    buf.Buf p = buf.make();
    if (!domain_path(i, &mut p)) {
        buf.release(&mut p);
        return;
    }
    u64[5] s = {};
    stamp_of(&mut p, &mut s[0]);
    bool read_before = false;
    unsafe { read_before = D_READ[i]; }
    if (!read_before || !stamp_same(i, &s[0])) {
        u64 d = read_domain(&mut p);
        apply_pending(i, d);
        unsafe {
            object.release(D_VALUES[i]);
            D_VALUES[i] = d;
            D_READ[i] = true;
        }
        stamp_set(i, &s[0]);
    }
    buf.release(&mut p);
}

// mkdir -p of the directory holding p's file.
void make_parents(str<'static> path) {
    buf.Buf d = buf.make();
    for (usize k = 1; k < path.len; k++) {
        if (path[k] != u8('/')) continue;
        d.len = 0;
        buf.text(&mut d, path.sub(0, k));
        unsafe { c_int r = mkdir(zpath(&mut d), 0o755); }
    }
    buf.release(&mut d);
}

// Writes bytes to p's file through a temporary file renamed into place.
bool write_atomically(buf.Buf& p, slice<const u8> bytes) {
    buf.Buf t = buf.make();
    buf.text(&mut t, buf.view(p));
    buf.text(&mut t, ".quasar-");
    unsafe { buf.unsigned(&mut t, u64(getpid())); }
    c_int fd = 0;
    unsafe { fd = open(zpath(&mut t), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o600); }
    bool ok = fd >= 0;
    if (ok) {
        usize done = 0;
        while (done < bytes.len && ok) {
            i64 n = 0;
            unsafe { n = write(fd, ptr_from_addr::<c_void>(usize(addr(bytes.as_ptr())) + done), bytes.len - done); }
            if (n <= 0) {
                ok = false;
            } else {
                done = done + usize(n);
            }
        }
        unsafe { close(fd); }
        if (ok) {
            unsafe { ok = rename(zpath(&mut t), zpath(p)) == 0; }
        }
        if (!ok) {
            unsafe { c_int r = unlink(zpath(&mut t)); }
        }
    }
    buf.release(&mut t);
    return ok;
}

// Writes domain i's changes: under the directory lock, the file is read
// again, the changes applied, and the result written (or the file
// removed when empty). False when the domain cannot be written.
bool sync(usize i) {
    u64 pend = 0;
    unsafe { pend = D_PENDING[i]; }
    buf.Buf p = buf.make();
    bool has_file = domain_path(i, &mut p);
    if (!has_file) {
        buf.release(&mut p);
        return dictionary.count(pend) == 0;
    }
    if (dictionary.count(pend) == 0) {
        buf.release(&mut p);
        refresh(i);
        return true;
    }
    make_parents(buf.view(&p));
    buf.Buf dir = buf.make();
    unsafe {
        if (D_APP[i] != 0 && same_first(D_APP[i], u8('/'))) {
            str<'static> v = buf.view(&p);
            usize s = v.len;
            while (s > 0 && v[s - 1] != u8('/')) s--;
            buf.text(&mut dir, v.sub(0, s > 1 ? s - 1 : 1));
        } else {
            prefs_dir(&mut dir);
        }
    }
    c_int lfd = 0;
    unsafe { lfd = open(zpath(&mut dir), O_DIRECTORY | O_CLOEXEC); }
    if (lfd >= 0) {
        unsafe { c_int r = flock(lfd, LOCK_EX); }
    }
    u64 d = read_domain(&mut p);
    apply_pending(i, d);
    bool ok = true;
    if (dictionary.count(d) == 0) {
        unsafe { c_int r = unlink(zpath(&mut p)); }
    } else {
        Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
        ok = plist.write(d, plist.FORMAT_BINARY, &mut out) && write_atomically(&mut p, out.as_slice());
    }
    if (ok) {
        u64[5] s = {};
        stamp_of(&mut p, &mut s[0]);
        stamp_set(i, &s[0]);
        unsafe {
            object.release(D_VALUES[i]);
            D_VALUES[i] = d;
            D_READ[i] = true;
        }
        dictionary.remove_all(pend);
    } else {
        object.release(d);
    }
    if (lfd >= 0) {
        unsafe {
            c_int r = flock(lfd, LOCK_UN);
            close(lfd);
        }
    }
    buf.release(&mut dir);
    buf.release(&mut p);
    return ok;
}
bool same_first(u64 s, u8 c) { return string.length(s) > 0 && string.at(s, 0) == u16(c); }

// At exit: every domain with changes is written.
extern "C" void quasar_prefs_at_exit() {
    lock();
    unsafe {
        for (usize i = 0; i < NDOMAINS; i++) {
            if (dictionary.count(D_PENDING[i]) > 0) bool ignored = sync(i);
        }
    }
    unlock();
}

// Sets (v != 0) or removes key in domain i; v must be a property list.
void set_in(usize i, u64 key, u64 v) {
    if (key == 0 || !string.is_string(key)) return;
    u64 copy = 0;
    if (v != 0) {
        // 0 when v is not a property list.
        copy = plist.quasar_CFPropertyListCreateDeepCopy(0, v, plist.IMMUTABLE);
        if (copy == 0) return;
    }
    u64 k = string.quasar_CFStringCreateCopy(0, key);
    unsafe {
        if (copy != 0) {
            dictionary.quasar_CFDictionarySetValue(D_VALUES[i], k, copy);
            dictionary.quasar_CFDictionarySetValue(D_PENDING[i], k, copy);
            object.release(copy);
        } else {
            dictionary.quasar_CFDictionaryRemoveValue(D_VALUES[i], k);
            dictionary.quasar_CFDictionarySetValue(D_PENDING[i], k, number.null_obj());
        }
        if (!EXIT_HOOK) {
            EXIT_HOOK = true;
            c_int r = atexit(quasar_prefs_at_exit);
        }
    }
    object.release(k);
}

// The value (+0) of key in domain i, read again if its file changed.
u64 get_in(usize i, u64 key) {
    refresh(i);
    unsafe { return dictionary.quasar_CFDictionaryGetValue(D_VALUES[i], key); }
}

// The domains searched for app (as stored), in order: for the current
// user and then any user, the application, its suites and then any
// application, each for the current host and then any host.
usize search_list(u64 app, usize* out) {
    usize n = 0;
    for (u32 u = 0; u < 2; u++) {
        bool user = u == 0;
        usize first = n;
        unsafe { *ptr_from_addr::<usize>(addr(out) + n * 8) = domain(app, user, true); }
        n++;
        unsafe { *ptr_from_addr::<usize>(addr(out) + n * 8) = domain(app, user, false); }
        n++;
        unsafe {
            for (usize k = 0; k < NSUITES && n + 4 < 64; k++) {
                if (!object.equal(SUITE_APP[k], app)) continue;
                *ptr_from_addr::<usize>(addr(out) + n * 8) = domain(SUITE_NAME[k], user, true);
                n++;
                *ptr_from_addr::<usize>(addr(out) + n * 8) = domain(SUITE_NAME[k], user, false);
                n++;
            }
        }
        if (!object.equal(app, global_app())) {
            unsafe { *ptr_from_addr::<usize>(addr(out) + n * 8) = domain(global_app(), user, true); }
            n++;
            unsafe { *ptr_from_addr::<usize>(addr(out) + n * 8) = domain(global_app(), user, false); }
            n++;
        }
    }
    return n;
}

// The value (+1) of key for app as found along its search list, or 0.
public u64 app_value(u64 key, u64 app) {
    if (key == 0) return 0;
    lock();
    usize[64] list = {};
    usize n = search_list(resolve_app(app), &mut list[0]);
    u64 r = 0;
    for (usize k = 0; k < n && r == 0; k++) {
        r = get_in(list[k], key);
    }
    if (r != 0) object.retain(r);
    unlock();
    return r;
}

// Every key and value visible to app (lowest precedence first, so later
// domains replace earlier ones) added to d.
public void merge_app_into(u64 app, u64 d) {
    lock();
    usize[64] list = {};
    usize n = search_list(resolve_app(app), &mut list[0]);
    for (usize k = n; k > 0; k--) {
        usize i = list[k - 1];
        refresh(i);
        unsafe {
            u64 v = D_VALUES[i];
            for (i64 j = 0; j < dictionary.count(v); j++) {
                dictionary.quasar_CFDictionarySetValue(d, dictionary.key_at(v, j), dictionary.value_at(v, j));
            }
        }
    }
    unlock();
}

// A copy (+1, immutable) of domain (app, user, host)'s values.
public u64 domain_copy(u64 app, u64 user, u64 host) {
    lock();
    usize i = domain_of(app, user, host);
    refresh(i);
    u64 r = 0;
    unsafe { r = dictionary.quasar_CFDictionaryCreateCopy(0, D_VALUES[i]); }
    unlock();
    return r;
}

// Replaces domain (app, user, host)'s values with those of d (0: none) and
// writes it; false when it cannot be written.
public bool replace_domain(u64 app, u64 user, u64 host, u64 d) {
    lock();
    usize i = domain_of(app, user, host);
    refresh(i);
    u64 old = 0;
    unsafe { old = dictionary.quasar_CFDictionaryCreateCopy(0, D_VALUES[i]); }
    for (i64 j = 0; j < dictionary.count(old); j++) {
        u64 k = dictionary.key_at(old, j);
        if (d == 0 || dictionary.quasar_CFDictionaryGetValue(d, k) == 0) set_in(i, k, 0);
    }
    object.release(old);
    if (d != 0) {
        for (i64 j = 0; j < dictionary.count(d); j++) set_in(i, dictionary.key_at(d, j), dictionary.value_at(d, j));
    }
    bool ok = sync(i);
    unlock();
    return ok;
}

// ---- the exported functions -----------------------------------------------------------------

public extern "C" u64 quasar_CFPreferencesCopyAppValue(u64 key, u64 app) { return app_value(key, app); }

// A boolean from v: a CFBoolean or number (non-zero), or a string "YES",
// "true", "NO", "false" (any case) or an integer.
bool truth_of(u64 v, bool& valid) {
    *valid = false;
    if (v == number.true_obj()) {
        *valid = true;
        return true;
    }
    if (v == number.false_obj()) {
        *valid = true;
        return false;
    }
    if (base.type_of(v) == base.TYPE_NUMBER) {
        *valid = true;
        return number.as_double(v) != 0.0;
    }
    if (string.is_string(v)) {
        buf.Buf b = buf.make();
        string.utf8(v, &mut b);
        str<'static> t = buf.view(&b);
        bool r = false;
        if (folded(t, "yes") || folded(t, "true")) {
            *valid = true;
            r = true;
        } else if (folded(t, "no") || folded(t, "false")) {
            *valid = true;
        } else {
            i64 n = 0;
            if (integer_of(t, &mut n)) {
                *valid = true;
                r = n != 0;
            }
        }
        buf.release(&mut b);
        return r;
    }
    return false;
}
bool folded(str t, str lower) {
    if (t.len != lower.len) return false;
    for (usize i = 0; i < t.len; i++) {
        u8 c = t[i];
        if (c >= u8('A') && c <= u8('Z')) c = c + 32;
        if (c != lower[i]) return false;
    }
    return true;
}
// A decimal integer (optional sign) making up all of t.
bool integer_of(str t, i64& out) {
    usize i = 0;
    bool neg = false;
    if (i < t.len && (t[i] == u8('-') || t[i] == u8('+'))) {
        neg = t[i] == u8('-');
        i++;
    }
    if (i == t.len) return false;
    u64 m = 0;
    for (; i < t.len; i++) {
        if (t[i] < u8('0') || t[i] > u8('9')) return false;
        u64 d = u64(t[i] - u8('0'));
        if (m > (0x8000000000000000 - d) / 10) return false;
        m = m * 10 + d;
    }
    if (!neg && m > 0x7fffffffffffffff) return false;
    *out = neg && m != 0 ? bitcast::<i64>(~m + 1) : i64(m);
    return true;
}

public bool truth(u64 v, bool& valid) { return truth_of(v, valid); }
// An integer from v: a number (truncated), a CFBoolean (0 or 1) or a
// string holding a decimal integer.
public i64 integer(u64 v, bool& valid) {
    *valid = false;
    if (v == number.true_obj() || v == number.false_obj()) {
        *valid = true;
        return v == number.true_obj() ? 1 : 0;
    }
    if (base.type_of(v) == base.TYPE_NUMBER) {
        *valid = true;
        if (!number.is_float(v)) return number.int_value(v);
        f64 f = number.float_value(v);
        if (f != f) return 0;
        if (f >= 9223372036854775807.0) return 0x7fffffffffffffff;
        if (f <= -9223372036854775808.0) return bitcast::<i64>(0x8000000000000000);
        return i64(f);
    }
    if (string.is_string(v)) {
        buf.Buf b = buf.make();
        string.utf8(v, &mut b);
        i64 n = 0;
        *valid = integer_of(buf.view(&b), &mut n);
        buf.release(&mut b);
        return *valid ? n : 0;
    }
    return 0;
}

public extern "C" bool quasar_CFPreferencesGetAppBooleanValue(u64 key, u64 app, u64 valid_out) {
    u64 v = app_value(key, app);
    bool valid = false;
    bool r = v != 0 && truth_of(v, &mut valid);
    if (v != 0) object.release(v);
    if (valid_out != 0) base.store8(valid_out, valid ? 1 : 0);
    return r && valid;
}
public extern "C" i64 quasar_CFPreferencesGetAppIntegerValue(u64 key, u64 app, u64 valid_out) {
    u64 v = app_value(key, app);
    bool valid = false;
    i64 r = v != 0 ? integer(v, &mut valid) : 0;
    if (v != 0) object.release(v);
    if (valid_out != 0) base.store8(valid_out, valid ? 1 : 0);
    return valid ? r : 0;
}
public extern "C" void quasar_CFPreferencesSetAppValue(u64 key, u64 v, u64 app) {
    lock();
    set_in(domain(resolve_app(app), true, false), key, v);
    unlock();
}
public extern "C" void quasar_CFPreferencesAddSuitePreferencesToApp(u64 app, u64 suite) {
    if (suite == 0) return;
    lock();
    u64 a = resolve_app(app);
    u64 s = resolve_app(suite);
    bool have = false;
    unsafe {
        for (usize k = 0; k < NSUITES; k++) {
            if (object.equal(SUITE_APP[k], a) && object.equal(SUITE_NAME[k], s)) have = true;
        }
        if (!have && !object.equal(a, s) && NSUITES < 64) {
            object.retain(a);
            object.retain(s);
            SUITE_APP[NSUITES] = a;
            SUITE_NAME[NSUITES] = s;
            NSUITES++;
        }
    }
    unlock();
}
public extern "C" void quasar_CFPreferencesRemoveSuitePreferencesFromApp(u64 app, u64 suite) {
    if (suite == 0) return;
    lock();
    u64 a = resolve_app(app);
    u64 s = resolve_app(suite);
    unsafe {
        for (usize k = 0; k < NSUITES; k++) {
            if (!object.equal(SUITE_APP[k], a) || !object.equal(SUITE_NAME[k], s)) continue;
            object.release(SUITE_APP[k]);
            object.release(SUITE_NAME[k]);
            for (usize j = k; j + 1 < NSUITES; j++) {
                SUITE_APP[j] = SUITE_APP[j + 1];
                SUITE_NAME[j] = SUITE_NAME[j + 1];
            }
            NSUITES--;
            break;
        }
    }
    unlock();
}
// Writes the application's own domains (current user, any and current
// host) and reads every domain it searches again.
public extern "C" bool quasar_CFPreferencesAppSynchronize(u64 app) {
    lock();
    u64 a = resolve_app(app);
    bool ok = sync(domain(a, true, false));
    ok = sync(domain(a, true, true)) && ok;
    usize[64] list = {};
    usize n = search_list(a, &mut list[0]);
    for (usize k = 0; k < n; k++) refresh(list[k]);
    unlock();
    return ok;
}
public extern "C" u64 quasar_CFPreferencesCopyValue(u64 key, u64 app, u64 user, u64 host) {
    if (key == 0) return 0;
    lock();
    u64 r = get_in(domain_of(app, user, host), key);
    if (r != 0) object.retain(r);
    unlock();
    return r;
}
public extern "C" u64 quasar_CFPreferencesCopyMultiple(u64 keys, u64 app, u64 user, u64 host) {
    lock();
    usize i = domain_of(app, user, host);
    refresh(i);
    u64 r = new_dict();
    unsafe {
        u64 v = D_VALUES[i];
        if (keys == 0) {
            for (i64 j = 0; j < dictionary.count(v); j++) dictionary.add(r, dictionary.key_at(v, j), dictionary.value_at(v, j));
        } else {
            for (i64 j = 0; j < array.count(keys); j++) {
                u64 k = array.value(keys, j);
                u64 x = dictionary.quasar_CFDictionaryGetValue(v, k);
                if (x != 0) dictionary.quasar_CFDictionarySetValue(r, k, x);
            }
        }
    }
    unlock();
    u64 c = dictionary.quasar_CFDictionaryCreateCopy(0, r);
    object.release(r);
    return c;
}
public extern "C" void quasar_CFPreferencesSetValue(u64 key, u64 v, u64 app, u64 user, u64 host) {
    lock();
    set_in(domain_of(app, user, host), key, v);
    unlock();
}
public extern "C" void quasar_CFPreferencesSetMultiple(u64 set, u64 remove, u64 app, u64 user, u64 host) {
    lock();
    usize i = domain_of(app, user, host);
    if (set != 0) {
        for (i64 j = 0; j < dictionary.count(set); j++) set_in(i, dictionary.key_at(set, j), dictionary.value_at(set, j));
    }
    if (remove != 0) {
        for (i64 j = 0; j < array.count(remove); j++) set_in(i, array.value(remove, j), 0);
    }
    unlock();
}
public extern "C" bool quasar_CFPreferencesSynchronize(u64 app, u64 user, u64 host) {
    lock();
    bool ok = sync(domain_of(app, user, host));
    unlock();
    return ok;
}
// The keys of one domain (+1), or NULL when it has none.
public extern "C" u64 quasar_CFPreferencesCopyKeyList(u64 app, u64 user, u64 host) {
    lock();
    usize i = domain_of(app, user, host);
    refresh(i);
    u64 r = 0;
    unsafe {
        u64 v = D_VALUES[i];
        if (dictionary.count(v) > 0) {
            r = array.make(object.array_callbacks(), false);
            for (i64 j = 0; j < dictionary.count(v); j++) array.append(r, dictionary.key_at(v, j));
        }
    }
    unlock();
    return r;
}
public extern "C" bool quasar_CFPreferencesAppValueIsForced(u64 key, u64 app) { return false; }

public void init() {
    unsafe {
        for (u32 i = 0; i < NCONSTANTS; i++) {
            if (CONSTANTS[usize(i)] == 0) CONSTANTS[usize(i)] = keep(string.from_str(constant_text(i)));
        }
    }
}

constexpr u32 NFUNCTIONS = 14;
public constexpr u32 COUNT = 20;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFPreferencesCopyAppValue";
        case 1: return "_CFPreferencesGetAppBooleanValue";
        case 2: return "_CFPreferencesGetAppIntegerValue";
        case 3: return "_CFPreferencesSetAppValue";
        case 4: return "_CFPreferencesAddSuitePreferencesToApp";
        case 5: return "_CFPreferencesRemoveSuitePreferencesFromApp";
        case 6: return "_CFPreferencesAppSynchronize";
        case 7: return "_CFPreferencesCopyValue";
        case 8: return "_CFPreferencesCopyMultiple";
        case 9: return "_CFPreferencesSetValue";
        case 10: return "_CFPreferencesSetMultiple";
        case 11: return "_CFPreferencesSynchronize";
        case 12: return "_CFPreferencesCopyKeyList";
        case 13: return "_CFPreferencesAppValueIsForced";
        case 14: return "_kCFPreferencesAnyApplication";
        case 15: return "_kCFPreferencesCurrentApplication";
        case 16: return "_kCFPreferencesAnyHost";
        case 17: return "_kCFPreferencesCurrentHost";
        case 18: return "_kCFPreferencesAnyUser";
        default: return "_kCFPreferencesCurrentUser";
    }
}
public u64 address(u32 i) {
    if (i >= NFUNCTIONS) return cell(i - NFUNCTIONS);
    switch (i) {
        case 0: return base.fn_addr(quasar_CFPreferencesCopyAppValue);
        case 1: return base.fn_addr(quasar_CFPreferencesGetAppBooleanValue);
        case 2: return base.fn_addr(quasar_CFPreferencesGetAppIntegerValue);
        case 3: return base.fn_addr(quasar_CFPreferencesSetAppValue);
        case 4: return base.fn_addr(quasar_CFPreferencesAddSuitePreferencesToApp);
        case 5: return base.fn_addr(quasar_CFPreferencesRemoveSuitePreferencesFromApp);
        case 6: return base.fn_addr(quasar_CFPreferencesAppSynchronize);
        case 7: return base.fn_addr(quasar_CFPreferencesCopyValue);
        case 8: return base.fn_addr(quasar_CFPreferencesCopyMultiple);
        case 9: return base.fn_addr(quasar_CFPreferencesSetValue);
        case 10: return base.fn_addr(quasar_CFPreferencesSetMultiple);
        case 11: return base.fn_addr(quasar_CFPreferencesSynchronize);
        case 12: return base.fn_addr(quasar_CFPreferencesCopyKeyList);
        default: return base.fn_addr(quasar_CFPreferencesAppValueIsForced);
    }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
