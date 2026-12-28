// emulator.objc.fdefaults: NSUserDefaults (docs/FOUNDATION.md F4c) over
// CFPreferences (emulator.libraries.cf.prefs), after Apple's
// documentation.
//
// The search list: the argument domain (NSArgumentDomain: "-key value"
// pairs from the program's arguments, the value read as a property list
// in any format and otherwise taken as a string), the application's
// domains with their suites and the global domain as CFPreferences
// searches them, then the registration domain (NSRegistrationDomain).
// Persistent domains are FD-4's Preferences files (see prefs.nc).
//
// Quasar's choices: setting or removing a value writes the domain at once
// (macOS writes soon after through cfprefsd; another process sees the
// change at its next read either way), so -synchronize only re-reads;
// +resetStandardUserDefaults only synchronizes (it has no effect on
// current macOS); volatile domains belong to each NSUserDefaults object;
// -initWithSuiteName: with NSGlobalDomain or the main bundle's identifier
// gives nil. NSUserDefaultsDidChangeNotification (object: the defaults
// object) is posted after a value is set or removed through it and after
// its persistent or volatile domains are set or removed (A11b; Quasar's
// reading of "a change is made to defaults" in this process; registering
// defaults does not post it). Planned: -setURL:forKey: and -URLForKey:
// (they store URLs as keyed archives).
@mode(controlled) module emulator.objc.fdefaults;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.plist;
import emulator.libraries.cf.prefs;
import emulator.libraries.cf.string;
import emulator.runtime.sysinfo;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

// isa, +8 the application name given to CFPreferences (+1), +16 the
// volatile domains (+1, a mutable dictionary of name to dictionary).
constexpr u32 SIZE = 24;

u64 app_of(u64 o) { return classes.rd(o + 8); }
u64 volatile_of(u64 o) { return classes.rd(o + 16); }

static u64 LOCK = 0;
void lock() { unsafe { while (atomic_cas::<u64>(&mut LOCK, 0, 1, seq_cst, seq_cst) != 0) {} } }
void unlock() { unsafe { atomic_store::<u64>(&mut LOCK, 0, seq_cst); } }

// ---- the string constants -------------------------------------------------------------------

constexpr u32 GLOBAL = 0;
constexpr u32 ARGUMENT = 1;
constexpr u32 REGISTRATION = 2;
constexpr u32 DID_CHANGE = 3;
static u64[4] CELLS = {};
str<'static> cell_text(u32 i) {
    switch (i) {
        case 0: return "NSGlobalDomain";
        case 1: return "NSArgumentDomain";
        case 2: return "NSRegistrationDomain";
        default: return "NSUserDefaultsDidChangeNotification";
    }
}
u64 cell(u32 i) {
    unsafe {
        if (CELLS[usize(i)] == 0) {
            u64 s = string.from_str(cell_text(i));
            base.store32(s + 12, 0xffffffff);
            CELLS[usize(i)] = s;
        }
        return u64(addr(&CELLS[usize(i)]));
    }
}
u64 name(u32 i) { return base.load64(cell(i)); }

u64 new_dict() { return dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks()); }

// ---- the argument domain --------------------------------------------------------------------

static u64 ARGS = 0;
usize c_len(u64 p) {
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    return n;
}
// The value of an argument: a property list when the text reads as one,
// else the text as a string (+1, or 0 for text that is not UTF-8).
u64 argument_value(u64 p, usize n) {
    if (n > 0) {
        i64 f = 0;
        str<'static> why = "";
        usize at = 0;
        u64 v = 0;
        unsafe { v = plist.from_bytes(slice_from_raw(ptr_from_addr::<u8>(usize(p)), n), plist.IMMUTABLE, &mut f, &mut why, &mut at); }
        if (v != 0) return v;
    }
    return string.from_bytes(p, n, string.ENC_UTF8);
}
// "-key value" pairs of the program's arguments (argv[1...]); a later
// pair replaces an earlier one.
u64 arguments() {
    lock();
    unsafe {
        if (ARGS != 0) {
            unlock();
            return ARGS;
        }
    }
    u64 d = new_dict();
    u64 v = sysinfo.argv();
    i32 n = sysinfo.argc();
    i32 i = 1;
    while (v != 0 && i < n) {
        u64 a = base.load64(v + u64(i) * 8);
        if (a == 0) break;
        usize len = c_len(a);
        if (len > 1 && base.load8(a) == u8('-') && i + 1 < n) {
            u64 b = base.load64(v + u64(i + 1) * 8);
            if (b == 0) break;
            u64 key = string.from_bytes(a + 1, len - 1, string.ENC_UTF8);
            u64 val = argument_value(b, c_len(b));
            if (key != 0 && val != 0) dictionary.quasar_CFDictionarySetValue(d, key, val);
            if (key != 0) object.release(key);
            if (val != 0) object.release(val);
            i = i + 2;
        } else {
            i = i + 1;
        }
    }
    u64 r = dictionary.quasar_CFDictionaryCreateCopy(0, d);
    object.release(d);
    unsafe { ARGS = r; }
    unlock();
    return r;
}

// ---- objects --------------------------------------------------------------------------------

// Fills o (allocated) for app (CFPreferences' name for the domain).
u64 fill(u64 o, u64 app) {
    object.retain(app);
    classes.wr(o + 8, app);
    u64 vol = new_dict();
    dictionary.quasar_CFDictionarySetValue(vol, name(ARGUMENT), arguments());
    u64 reg = new_dict();
    dictionary.quasar_CFDictionarySetValue(vol, name(REGISTRATION), reg);
    object.release(reg);
    classes.wr(o + 16, vol);
    return o;
}
// The name CFPreferences uses for domain n.
u64 cf_name(u64 n) {
    if (object.equal(n, name(GLOBAL))) return prefs.constant(prefs.ANY_APPLICATION);
    return n;
}
u64 volatile_domain(u64 o, u32 i) { return dictionary.quasar_CFDictionaryGetValue(volatile_of(o), name(i)); }

static u64 STANDARD = 0;
extern "C" u64 quasar_NSUserDefaults_standardUserDefaults(u64 c, u64 cmd) {
    lock();
    unsafe {
        if (STANDARD != 0) {
            unlock();
            return STANDARD;
        }
    }
    unlock();
    u64 o = fill(nsobject.create(fbase.cls(fbase.NSUSERDEFAULTS), 0), prefs.constant(prefs.CURRENT_APPLICATION));
    lock();
    unsafe {
        if (STANDARD == 0) {
            STANDARD = o;
            o = 0;
        }
    }
    unlock();
    if (o != 0) fbase.release(o);
    unsafe { return STANDARD; }
}
extern "C" void quasar_NSUserDefaults_resetStandardUserDefaults(u64 c, u64 cmd) {
    bool ok = prefs.quasar_CFPreferencesAppSynchronize(prefs.constant(prefs.CURRENT_APPLICATION));
}
extern "C" u64 quasar_NSUserDefaults_init(u64 o, u64 cmd) { return fill(o, prefs.constant(prefs.CURRENT_APPLICATION)); }
extern "C" u64 quasar_NSUserDefaults_initWithSuiteName(u64 o, u64 cmd, u64 n) {
    if (n == 0) return fill(o, prefs.constant(prefs.CURRENT_APPLICATION));
    bool refused = !string.is_string(n) || string.length(n) == 0 || object.equal(n, name(GLOBAL));
    u64 mb = bundle.main_bundle();
    if (!refused && mb != 0) {
        u64 id = bundle.info_string(mb, "CFBundleIdentifier");
        refused = id != 0 && object.equal(id, n);
    }
    if (refused) {
        fbase.release(o);
        return 0;
    }
    u64 s = string.quasar_CFStringCreateCopy(0, n);
    u64 r = fill(o, s);
    object.release(s);
    return r;
}
extern "C" void quasar_NSUserDefaults_dealloc(u64 o, u64 cmd) {
    if (app_of(o) != 0) object.release(app_of(o));
    if (volatile_of(o) != 0) object.release(volatile_of(o));
    nsobject.dispose(o);
}

// ---- reading --------------------------------------------------------------------------------

// The value (+1) of key along the search list, or 0.
u64 value_of(u64 o, u64 key) {
    if (key == 0) return 0;
    u64 args = volatile_domain(o, ARGUMENT);
    u64 v = args != 0 ? dictionary.quasar_CFDictionaryGetValue(args, key) : 0;
    if (v != 0) {
        object.retain(v);
        return v;
    }
    v = prefs.app_value(key, app_of(o));
    if (v != 0) return v;
    u64 reg = volatile_domain(o, REGISTRATION);
    v = reg != 0 ? dictionary.quasar_CFDictionaryGetValue(reg, key) : 0;
    if (v != 0) object.retain(v);
    return v;
}
u64 ar(u64 v) { return v == 0 ? 0 : fbase.ar(v); }
// v (+1) when it has type t, else 0 (v released).
u64 typed(u64 v, u64 t) {
    if (v != 0 && base.type_of(v) != t) {
        object.release(v);
        return 0;
    }
    return v;
}
bool is_num(u64 v) { return v == number.true_obj() || v == number.false_obj() || base.type_of(v) == base.TYPE_NUMBER; }

extern "C" u64 quasar_NSUserDefaults_objectForKey(u64 o, u64 cmd, u64 key) { return ar(value_of(o, key)); }
extern "C" u64 quasar_NSUserDefaults_stringForKey(u64 o, u64 cmd, u64 key) {
    u64 v = value_of(o, key);
    if (v == 0) return 0;
    if (string.is_string(v)) return fbase.ar(v);
    u64 r = 0;
    if (is_num(v)) r = fbase.send0(v, fbase.sel("stringValue"));
    object.release(v);
    return r;
}
extern "C" u64 quasar_NSUserDefaults_arrayForKey(u64 o, u64 cmd, u64 key) { return ar(typed(value_of(o, key), base.TYPE_ARRAY)); }
extern "C" u64 quasar_NSUserDefaults_dictionaryForKey(u64 o, u64 cmd, u64 key) { return ar(typed(value_of(o, key), base.TYPE_DICTIONARY)); }
extern "C" u64 quasar_NSUserDefaults_dataForKey(u64 o, u64 cmd, u64 key) { return ar(typed(value_of(o, key), base.TYPE_DATA)); }
extern "C" u64 quasar_NSUserDefaults_stringArrayForKey(u64 o, u64 cmd, u64 key) {
    u64 v = typed(value_of(o, key), base.TYPE_ARRAY);
    if (v == 0) return 0;
    for (i64 i = 0; i < array.count(v); i++) {
        if (!string.is_string(array.value(v, i))) {
            object.release(v);
            return 0;
        }
    }
    return fbase.ar(v);
}
// A number or string as an integer (as -integerValue gives it), else 0.
i64 integer_of(u64 v) {
    if (v == 0) return 0;
    i64 r = 0;
    if (is_num(v) || string.is_string(v)) r = bitcast::<i64>(fbase.send0(v, fbase.sel("integerValue")));
    return r;
}
f64 double_of(u64 v) {
    if (v == 0) return 0.0;
    if (v == number.true_obj()) return 1.0;
    if (v == number.false_obj()) return 0.0;
    if (base.type_of(v) == base.TYPE_NUMBER) return number.as_double(v);
    if (string.is_string(v)) return string.quasar_CFStringGetDoubleValue(v);
    return 0.0;
}
extern "C" i64 quasar_NSUserDefaults_integerForKey(u64 o, u64 cmd, u64 key) {
    u64 v = value_of(o, key);
    i64 r = integer_of(v);
    if (v != 0) object.release(v);
    return r;
}
extern "C" f64 quasar_NSUserDefaults_doubleForKey(u64 o, u64 cmd, u64 key) {
    u64 v = value_of(o, key);
    f64 r = double_of(v);
    if (v != 0) object.release(v);
    return r;
}
extern "C" f32 quasar_NSUserDefaults_floatForKey(u64 o, u64 cmd, u64 key) {
    u64 v = value_of(o, key);
    f64 r = double_of(v);
    if (v != 0) object.release(v);
    return f32(r);
}
// A number's -boolValue, a string's -boolValue ("YES", "true", 1-9...),
// else NO.
extern "C" u8 quasar_NSUserDefaults_boolForKey(u64 o, u64 cmd, u64 key) {
    u64 v = value_of(o, key);
    if (v == 0) return 0;
    u8 r = 0;
    if (is_num(v) || string.is_string(v)) r = u8(fbase.send0(v, fbase.sel("boolValue")) & 0xff) != 0 ? 1 : 0;
    object.release(v);
    return r;
}

// ---- writing --------------------------------------------------------------------------------

void refuse(u64 v, u64 key) {
    u64 m = string.empty_mutable();
    string.append_str(m, "Attempt to insert non-property list object ");
    u64 d = object.describe(v);
    if (d != 0) {
        string.append(m, d);
        object.release(d);
    }
    string.append_str(m, " for key ");
    if (key != 0 && string.is_string(key)) string.append(m, key);
    fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
}
// Sets (v != 0) or removes key in the application's domain and writes it.
void put(u64 o, u64 key, u64 v) {
    if (key == 0 || !string.is_string(key)) return;
    if (v != 0 && !plist.valid(v, plist.FORMAT_BINARY)) refuse(v, key);
    u64 app = app_of(o);
    prefs.quasar_CFPreferencesSetAppValue(key, v, app);
    bool ok = prefs.quasar_CFPreferencesAppSynchronize(app);
    changed(o);
}
// NSUserDefaultsDidChangeNotification for o.
void changed(u64 o) { fnotify.post_name(name(DID_CHANGE), o, 0); }
extern "C" void quasar_NSUserDefaults_setObject(u64 o, u64 cmd, u64 v, u64 key) { put(o, key, v); }
extern "C" void quasar_NSUserDefaults_removeObjectForKey(u64 o, u64 cmd, u64 key) { put(o, key, 0); }
extern "C" void quasar_NSUserDefaults_setInteger(u64 o, u64 cmd, i64 v, u64 key) {
    u64 n = number.make_int(v);
    put(o, key, n);
    object.release(n);
}
extern "C" void quasar_NSUserDefaults_setDouble(u64 o, u64 cmd, f64 v, u64 key) {
    u64 n = number.make_double(v);
    put(o, key, n);
    object.release(n);
}
extern "C" void quasar_NSUserDefaults_setFloat(u64 o, u64 cmd, f32 v, u64 key) {
    u64 n = number.quasar_CFNumberCreate(0, number.FLOAT32, u64(addr(&v)));
    put(o, key, n);
    object.release(n);
}
extern "C" void quasar_NSUserDefaults_setBool(u64 o, u64 cmd, u8 v, u64 key) {
    put(o, key, v != 0 ? number.true_obj() : number.false_obj());
}

// Adds d's keys and values to the registration domain.
extern "C" void quasar_NSUserDefaults_registerDefaults(u64 o, u64 cmd, u64 d) {
    if (d == 0 || base.type_of(d) != base.TYPE_DICTIONARY) return;
    u64 reg = volatile_domain(o, REGISTRATION);
    if (reg == 0) {
        reg = new_dict();
        dictionary.quasar_CFDictionarySetValue(volatile_of(o), name(REGISTRATION), reg);
        object.release(reg);
    }
    for (i64 i = 0; i < dictionary.count(d); i++) {
        dictionary.quasar_CFDictionarySetValue(reg, dictionary.key_at(d, i), dictionary.value_at(d, i));
    }
}
extern "C" void quasar_NSUserDefaults_addSuiteNamed(u64 o, u64 cmd, u64 n) {
    if (n != 0 && string.is_string(n)) prefs.quasar_CFPreferencesAddSuitePreferencesToApp(app_of(o), cf_name(n));
}
extern "C" void quasar_NSUserDefaults_removeSuiteNamed(u64 o, u64 cmd, u64 n) {
    if (n != 0 && string.is_string(n)) prefs.quasar_CFPreferencesRemoveSuitePreferencesFromApp(app_of(o), cf_name(n));
}
void merge(u64 into, u64 d) {
    if (d == 0) return;
    for (i64 i = 0; i < dictionary.count(d); i++) dictionary.quasar_CFDictionarySetValue(into, dictionary.key_at(d, i), dictionary.value_at(d, i));
}
extern "C" u64 quasar_NSUserDefaults_dictionaryRepresentation(u64 o, u64 cmd) {
    u64 d = new_dict();
    merge(d, volatile_domain(o, REGISTRATION));
    prefs.merge_app_into(app_of(o), d);
    merge(d, volatile_domain(o, ARGUMENT));
    u64 r = dictionary.quasar_CFDictionaryCreateCopy(0, d);
    object.release(d);
    return fbase.ar(r);
}
extern "C" u8 quasar_NSUserDefaults_synchronize(u64 o, u64 cmd) {
    return prefs.quasar_CFPreferencesAppSynchronize(app_of(o)) ? 1 : 0;
}
extern "C" u8 quasar_NSUserDefaults_objectIsForcedForKey(u64 o, u64 cmd, u64 key) { return 0; }
extern "C" u8 quasar_NSUserDefaults_objectIsForcedForKeyInDomain(u64 o, u64 cmd, u64 key, u64 n) { return 0; }

// ---- domains --------------------------------------------------------------------------------

void need_name(u64 n, str what) {
    if (n == 0 || !string.is_string(n)) {
        u64 m = string.empty_mutable();
        string.append_str(m, "*** -[NSUserDefaults ");
        string.append_str(m, what);
        string.append_str(m, "]: domain name is nil");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
}
extern "C" u64 quasar_NSUserDefaults_volatileDomainNames(u64 o, u64 cmd) {
    u64 vol = volatile_of(o);
    u64 a = array.make(object.array_callbacks(), false);
    for (i64 i = 0; i < dictionary.count(vol); i++) array.append(a, dictionary.key_at(vol, i));
    return fbase.ar(a);
}
extern "C" u64 quasar_NSUserDefaults_volatileDomainForName(u64 o, u64 cmd, u64 n) {
    need_name(n, "volatileDomainForName:");
    u64 d = dictionary.quasar_CFDictionaryGetValue(volatile_of(o), n);
    return d == 0 ? 0 : fbase.ar(dictionary.quasar_CFDictionaryCreateCopy(0, d));
}
extern "C" void quasar_NSUserDefaults_setVolatileDomain(u64 o, u64 cmd, u64 d, u64 n) {
    need_name(n, "setVolatileDomain:forName:");
    if (dictionary.quasar_CFDictionaryGetValue(volatile_of(o), n) != 0) {
        u64 m = string.empty_mutable();
        string.append_str(m, "*** -[NSUserDefaults setVolatileDomain:forName:]: a volatile domain named ");
        string.append(m, n);
        string.append_str(m, " already exists");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
    if (d == 0 || base.type_of(d) != base.TYPE_DICTIONARY) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSUserDefaults setVolatileDomain:forName:]: the domain is not a dictionary");
    u64 c = dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, d);
    u64 k = string.quasar_CFStringCreateCopy(0, n);
    dictionary.quasar_CFDictionarySetValue(volatile_of(o), k, c);
    object.release(k);
    object.release(c);
    changed(o);
}
extern "C" void quasar_NSUserDefaults_removeVolatileDomainForName(u64 o, u64 cmd, u64 n) {
    need_name(n, "removeVolatileDomainForName:");
    dictionary.quasar_CFDictionaryRemoveValue(volatile_of(o), n);
    changed(o);
}
u64 current_user() { return prefs.constant(prefs.CURRENT_USER); }
u64 any_host() { return prefs.constant(prefs.ANY_HOST); }
// The persistent domain n (an autoreleased copy), or nil when it is empty.
extern "C" u64 quasar_NSUserDefaults_persistentDomainForName(u64 o, u64 cmd, u64 n) {
    need_name(n, "persistentDomainForName:");
    u64 d = prefs.domain_copy(cf_name(n), current_user(), any_host());
    if (dictionary.count(d) == 0) {
        object.release(d);
        return 0;
    }
    return fbase.ar(d);
}
extern "C" void quasar_NSUserDefaults_setPersistentDomain(u64 o, u64 cmd, u64 d, u64 n) {
    need_name(n, "setPersistentDomain:forName:");
    if (d == 0 || base.type_of(d) != base.TYPE_DICTIONARY) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSUserDefaults setPersistentDomain:forName:]: the domain is not a dictionary");
    for (i64 i = 0; i < dictionary.count(d); i++) {
        u64 v = dictionary.value_at(d, i);
        if (!plist.valid(v, plist.FORMAT_BINARY)) refuse(v, dictionary.key_at(d, i));
    }
    bool ok = prefs.replace_domain(cf_name(n), current_user(), any_host(), d);
    changed(o);
}
extern "C" void quasar_NSUserDefaults_removePersistentDomainForName(u64 o, u64 cmd, u64 n) {
    need_name(n, "removePersistentDomainForName:");
    bool ok = prefs.replace_domain(cf_name(n), current_user(), any_host(), 0);
    changed(o);
}

// ---- exports and installation ---------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> symbol_name(u32 i) {
    switch (i) {
        case 0: return "_NSGlobalDomain";
        case 1: return "_NSArgumentDomain";
        case 2: return "_NSRegistrationDomain";
        default: return "_NSUserDefaultsDidChangeNotification";
    }
}
public u64 address(u32 i) { return cell(i); }
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_name(i), n)) return some(address(i));
    }
    return none;
}

// AppleLanguages from the argument domain ("-AppleLanguages '(fr)'"), else
// along the search list (+1), or NULL: CFBundle's language source (F4e;
// Foundation is installed at start for every program).
extern "C" u64 quasar_fdefaults_languages(u64 ignored) {
    u64 k = string.from_str("AppleLanguages");
    u64 v = dictionary.quasar_CFDictionaryGetValue(arguments(), k);
    if (bundle.is_language_list(v)) {
        object.retain(v);
    } else {
        v = prefs.app_value(k, prefs.constant(prefs.CURRENT_APPLICATION));
    }
    object.release(k);
    return v;
}

public void install() {
    bundle.set_languages(base.fn_addr(quasar_fdefaults_languages));
    for (u32 i = 0; i < COUNT; i++) u64 ignored = cell(i);
    u64 root = nsobject.class_object();
    u64 k = fbase.define("NSUserDefaults", root, 0, SIZE);
    fbase.set_cls(fbase.NSUSERDEFAULTS, k);
    fbase.cm(k, "standardUserDefaults", "@16@0:8", base.fn_addr(quasar_NSUserDefaults_standardUserDefaults));
    fbase.cm(k, "resetStandardUserDefaults", "v16@0:8", base.fn_addr(quasar_NSUserDefaults_resetStandardUserDefaults));
    fbase.im(k, "init", "@16@0:8", base.fn_addr(quasar_NSUserDefaults_init));
    fbase.im(k, "initWithSuiteName:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_initWithSuiteName));
    fbase.im(k, "dealloc", "v16@0:8", base.fn_addr(quasar_NSUserDefaults_dealloc));
    fbase.im(k, "objectForKey:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_objectForKey));
    fbase.im(k, "stringForKey:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_stringForKey));
    fbase.im(k, "arrayForKey:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_arrayForKey));
    fbase.im(k, "dictionaryForKey:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_dictionaryForKey));
    fbase.im(k, "dataForKey:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_dataForKey));
    fbase.im(k, "stringArrayForKey:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_stringArrayForKey));
    fbase.im(k, "integerForKey:", "q24@0:8@16", base.fn_addr(quasar_NSUserDefaults_integerForKey));
    fbase.im(k, "floatForKey:", "f24@0:8@16", base.fn_addr(quasar_NSUserDefaults_floatForKey));
    fbase.im(k, "doubleForKey:", "d24@0:8@16", base.fn_addr(quasar_NSUserDefaults_doubleForKey));
    fbase.im(k, "boolForKey:", "c24@0:8@16", base.fn_addr(quasar_NSUserDefaults_boolForKey));
    fbase.im(k, "setObject:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_NSUserDefaults_setObject));
    fbase.im(k, "removeObjectForKey:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaults_removeObjectForKey));
    fbase.im(k, "setInteger:forKey:", "v32@0:8q16@24", base.fn_addr(quasar_NSUserDefaults_setInteger));
    fbase.im(k, "setFloat:forKey:", "v28@0:8f16@20", base.fn_addr(quasar_NSUserDefaults_setFloat));
    fbase.im(k, "setDouble:forKey:", "v32@0:8d16@24", base.fn_addr(quasar_NSUserDefaults_setDouble));
    fbase.im(k, "setBool:forKey:", "v28@0:8c16@20", base.fn_addr(quasar_NSUserDefaults_setBool));
    fbase.im(k, "registerDefaults:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaults_registerDefaults));
    fbase.im(k, "addSuiteNamed:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaults_addSuiteNamed));
    fbase.im(k, "removeSuiteNamed:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaults_removeSuiteNamed));
    fbase.im(k, "dictionaryRepresentation", "@16@0:8", base.fn_addr(quasar_NSUserDefaults_dictionaryRepresentation));
    fbase.im(k, "synchronize", "c16@0:8", base.fn_addr(quasar_NSUserDefaults_synchronize));
    fbase.im(k, "objectIsForcedForKey:", "c24@0:8@16", base.fn_addr(quasar_NSUserDefaults_objectIsForcedForKey));
    fbase.im(k, "objectIsForcedForKey:inDomain:", "c32@0:8@16@24", base.fn_addr(quasar_NSUserDefaults_objectIsForcedForKeyInDomain));
    fbase.im(k, "volatileDomainNames", "@16@0:8", base.fn_addr(quasar_NSUserDefaults_volatileDomainNames));
    fbase.im(k, "volatileDomainForName:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_volatileDomainForName));
    fbase.im(k, "setVolatileDomain:forName:", "v32@0:8@16@24", base.fn_addr(quasar_NSUserDefaults_setVolatileDomain));
    fbase.im(k, "removeVolatileDomainForName:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaults_removeVolatileDomainForName));
    fbase.im(k, "persistentDomainForName:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaults_persistentDomainForName));
    fbase.im(k, "setPersistentDomain:forName:", "v32@0:8@16@24", base.fn_addr(quasar_NSUserDefaults_setPersistentDomain));
    fbase.im(k, "removePersistentDomainForName:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaults_removePersistentDomainForName));
}
