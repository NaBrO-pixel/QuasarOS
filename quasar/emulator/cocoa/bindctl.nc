// emulator.cocoa.bindctl: the controllers of Cocoa bindings (docs/APPKIT.md
// A11b, AD-14), from Apple's documentation of NSController and
// NSUserDefaultsController.
//
// NSController keeps the editors registered with objectDidBeginEditing:
// (until objectDidEndEditing:); isEditing is whether there are any;
// commitEditing asks each editor that answers commitEditing and is YES
// when all agree; discardEditing tells each that answers it.
//
// NSUserDefaultsController: +sharedUserDefaultsController (the standard
// user defaults, no initial values), initWithDefaults:initialValues:
// (nil defaults: the standard ones; init is that with nil and nil),
// defaults, initialValues, appliesImmediately (YES by default),
// hasUnappliedChanges, values, save:, revert:, revertToInitialValues:.
// values is a proxy, key-value coding and observing compliant: a key's
// value is its unapplied change when it has one, else the defaults'
// objectForKey:, else its initial value (Quasar's reading: the initial
// values are the controller's fallbacks, not written to the defaults).
// Setting a key through the proxy writes the defaults when the
// controller applies immediately (nil removes the key), else keeps it as
// an unapplied change until save: (revert: drops the changes). Observers
// of the proxy's keys are told of its own changes and of the defaults'
// (NSUserDefaultsDidChangeNotification: each key the proxy has answered
// whose value differs from the one it answered). revertToInitialValues:
// drops the changes and removes the initial values' keys from the
// defaults, so that the initial values show. hasUnappliedChanges is
// key-value observable.
//
// In nibs, the controller Interface Builder places is the shared one
// (NSSharedInstance, all 8 in the material): -initWithCoder: answers
// +sharedUserDefaultsController. Another (Sparkle's permission prompts
// have one, which nothing binds to) is a new controller for the standard
// user defaults (see initWithCoder:).
@mode(controlled) module emulator.cocoa.bindctl;
import emulator.cocoa.msg;
import emulator.cocoa.nibviews as nv;
import emulator.libraries.cf.base;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
void swap(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v);
    if (old != 0) fbase.release(old);
}
u64 new_mdict() { return msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), sel("alloc")), sel("init")); }
bool is_null(u64 v) { return v == 0 || v == number.null_obj(); }
u64 or_null(u64 v) { return v == 0 ? number.null_obj() : v; }
bool same(u64 a, u64 b) {
    if (is_null(a) || is_null(b)) return is_null(a) && is_null(b);
    return a == b || msg.send1_bool(a, sel("isEqual:"), b);
}
void will(u64 o, u64 key) { u64 x = msg.send1(o, sel("willChangeValueForKey:"), key); }
void did(u64 o, u64 key) { u64 x = msg.send1(o, sel("didChangeValueForKey:"), key); }

// ---- classes -------------------------------------------------------------------------------------

static u64[3] CLS = {};   // NSController, NSUserDefaultsController, _QuasarDefaultsValues
u64 cls(usize i) { unsafe { return CLS[i]; } }

// NSController: isa, +8 the editors (NSMutableArray, or 0).
constexpr u32 C_SIZE = 16;
// NSUserDefaultsController: +16 the defaults (retained), +24 the initial
// values (a copy, or 0), +32 applies immediately, +40 the unapplied
// changes (key -> value, NSNull for a removal), +48 the values proxy.
constexpr u32 U_SIZE = 56;
// _QuasarDefaultsValues: +8 the controller (not retained), +16 the values
// it answered (key -> value or NSNull), +24 1 while it writes the
// defaults itself.
constexpr u32 V_SIZE = 32;

// ---- NSController -----------------------------------------------------------------------------

u64 editors(u64 c, bool make) {
    if (rd(c, 8) == 0 && make) wr(c, 8, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("alloc")), sel("init")));
    return rd(c, 8);
}
u64 count(u64 a) { return a == 0 ? 0 : msg.send0(a, sel("count")); }
// For subclasses (arrayctl.nc): the class, and its dealloc.
public u64 controller_class() { return cls(0); }
public void controller_dealloc(u64 c) { quasar_NSController_dealloc(c, 0); }
extern "C" void quasar_NSController_dealloc(u64 c, u64 cmd) {
    if (rd(c, 8) != 0) fbase.release(rd(c, 8));
    nsobject.dispose(c);
}
extern "C" void quasar_NSController_objectDidBeginEditing(u64 c, u64 cmd, u64 e) {
    if (e != 0 && !msg.send1_bool(editors(c, true), sel("containsObject:"), e)) u64 x = msg.send1(editors(c, true), sel("addObject:"), e);
}
extern "C" void quasar_NSController_objectDidEndEditing(u64 c, u64 cmd, u64 e) {
    if (editors(c, false) != 0) u64 x = msg.send1(editors(c, false), sel("removeObject:"), e);
}
extern "C" u8 quasar_NSController_isEditing(u64 c, u64 cmd) { return count(editors(c, false)) > 0 ? 1 : 0; }
extern "C" u8 quasar_NSController_commitEditing(u64 c, u64 cmd) {
    u64 a = editors(c, false);
    if (a == 0) return 1;
    u64 copy = msg.send0(msg.send0(a, sel("copy")), sel("autorelease"));
    bool all = true;
    for (u64 i = 0; i < count(copy); i++) {
        u64 e = msg.send1(copy, sel("objectAtIndex:"), i);
        if (msg.responds(e, sel("commitEditing")) && !msg.send0_bool(e, sel("commitEditing"))) all = false;
    }
    return all ? 1 : 0;
}
extern "C" void quasar_NSController_discardEditing(u64 c, u64 cmd) {
    u64 a = editors(c, false);
    if (a == 0) return;
    u64 copy = msg.send0(msg.send0(a, sel("copy")), sel("autorelease"));
    for (u64 i = 0; i < count(copy); i++) {
        u64 e = msg.send1(copy, sel("objectAtIndex:"), i);
        if (msg.responds(e, sel("discardEditing"))) u64 x = msg.send0(e, sel("discardEditing"));
    }
}

// ---- NSUserDefaultsController -------------------------------------------------------------------

static u64 SHARED = 0;
static u64 KEY_UNAPPLIED = 0;
u64 unapplied_key() {
    unsafe {
        if (KEY_UNAPPLIED == 0) {
            KEY_UNAPPLIED = string.from_str("hasUnappliedChanges");
            base.store32(KEY_UNAPPLIED + 12, 0xffffffff);
        }
        return KEY_UNAPPLIED;
    }
}
u64 defaults_of(u64 u) { return rd(u, 16); }
u64 changes(u64 u) { return rd(u, 40); }
bool has_changes(u64 u) { return count(changes(u)) > 0; }
// The controller's value for key (+0): the change, the defaults', the initial value.
u64 value_for(u64 u, u64 key) {
    u64 ch = msg.send1(changes(u), sel("objectForKey:"), key);
    if (ch != 0) return is_null(ch) ? 0 : ch;
    return stored_value(u, key);
}
u64 stored_value(u64 u, u64 key) {
    u64 v = msg.send1(defaults_of(u), sel("objectForKey:"), key);
    if (v != 0) return v;
    u64 iv = rd(u, 24);
    return iv == 0 ? 0 : msg.send1(iv, sel("objectForKey:"), key);
}
// Writes key's value (0: removes it) to the defaults, the proxy not
// answering the notification this posts.
void write(u64 u, u64 key, u64 v) {
    u64 p = rd(u, 48);
    if (p != 0) wr(p, 24, 1);
    if (is_null(v)) u64 x = msg.send1(defaults_of(u), sel("removeObjectForKey:"), key);
    else u64 x = msg.send2(defaults_of(u), sel("setObject:forKey:"), v, key);
    if (p != 0) wr(p, 24, 0);
}

u64 make_proxy(u64 u) {
    u64 p = nsobject.create(cls(2), 0);
    wr(p, 8, u);
    wr(p, 16, new_mdict());
    u64 nc = msg.send0(fbase.cls(fbase.NSNOTIFICATIONCENTER), sel("defaultCenter"));
    u64 name = string.from_str("NSUserDefaultsDidChangeNotification");
    u64 x = msg_add(nc, p, name, defaults_of(u));
    object.release(name);
    return p;
}
extern "C" u64 quasar_bindctl_stub_4(u64 o, u64 s, u64 a, u64 b, u64 c, u64 d) { return o; }
u64 msg_add(u64 nc, u64 p, u64 name, u64 obj) {
    u64 s = sel("addObserver:selector:name:object:");
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64) f = quasar_bindctl_stub_4;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(nc, s);
        return f(nc, s, p, sel("_quasarDefaultsChanged:"), name, obj);
    }
}

public extern "C" u64 quasar_NSUserDefaultsController_initWithDefaults(u64 u, u64 cmd, u64 d, u64 iv) {
    u64 dd = d != 0 ? d : msg.send0(fbase.cls(fbase.NSUSERDEFAULTS), sel("standardUserDefaults"));
    wr(u, 16, fbase.retain(dd));
    wr(u, 24, iv != 0 ? msg.send0(iv, sel("copy")) : 0);
    wr(u, 32, 1);
    wr(u, 40, new_mdict());
    wr(u, 48, make_proxy(u));
    return u;
}
extern "C" u64 quasar_NSUserDefaultsController_init(u64 u, u64 cmd) { return quasar_NSUserDefaultsController_initWithDefaults(u, 0, 0, 0); }
extern "C" void quasar_NSUserDefaultsController_dealloc(u64 u, u64 cmd) {
    u64 p = rd(u, 48);
    if (p != 0) {
        u64 nc = msg.send0(fbase.cls(fbase.NSNOTIFICATIONCENTER), sel("defaultCenter"));
        u64 x = msg.send1(nc, sel("removeObserver:"), p);
        wr(p, 8, 0);
        fbase.release(p);
    }
    for (u64 off = 16; off <= 40; off = off + 8) {
        if (off != 32 && rd(u, off) != 0) fbase.release(rd(u, off));
    }
    quasar_NSController_dealloc(u, 0);
}
extern "C" u64 quasar_NSUserDefaultsController_shared(u64 c, u64 cmd) {
    unsafe {
        if (SHARED == 0) SHARED = quasar_NSUserDefaultsController_initWithDefaults(nsobject.create(cls(1), 0), 0, 0, 0);
        return SHARED;
    }
}
extern "C" u64 quasar_NSUserDefaultsController_defaults(u64 u, u64 cmd) { return defaults_of(u); }
extern "C" u64 quasar_NSUserDefaultsController_initialValues(u64 u, u64 cmd) { return rd(u, 24); }
extern "C" void quasar_NSUserDefaultsController_setInitialValues(u64 u, u64 cmd, u64 iv) {
    swap(u, 24, iv != 0 ? msg.send0(iv, sel("copy")) : 0);
}
extern "C" u8 quasar_NSUserDefaultsController_appliesImmediately(u64 u, u64 cmd) { return rd(u, 32) != 0 ? 1 : 0; }
extern "C" void quasar_NSUserDefaultsController_setAppliesImmediately(u64 u, u64 cmd, u8 b) { wr(u, 32, b != 0 ? 1 : 0); }
extern "C" u8 quasar_NSUserDefaultsController_hasUnappliedChanges(u64 u, u64 cmd) { return has_changes(u) ? 1 : 0; }
extern "C" u64 quasar_NSUserDefaultsController_values(u64 u, u64 cmd) { return rd(u, 48); }

extern "C" void quasar_NSUserDefaultsController_save(u64 u, u64 cmd, u64 sender) {
    if (!has_changes(u)) return;
    u64 ch = msg.send0(changes(u), sel("copy"));
    u64 keys = msg.send0(ch, sel("allKeys"));
    will(u, unapplied_key());
    u64 x = msg.send0(changes(u), sel("removeAllObjects"));
    for (u64 i = 0; i < count(keys); i++) {
        u64 k = msg.send1(keys, sel("objectAtIndex:"), i);
        write(u, k, msg.send1(ch, sel("objectForKey:"), k));
    }
    did(u, unapplied_key());
    fbase.release(ch);
}
// Drops the unapplied changes; the proxy's observers hear of each key.
void drop_changes(u64 u) {
    if (!has_changes(u)) return;
    u64 p = rd(u, 48);
    u64 keys = msg.send0(msg.send0(changes(u), sel("allKeys")), sel("copy"));
    will(u, unapplied_key());
    for (u64 i = 0; i < count(keys); i++) will(p, msg.send1(keys, sel("objectAtIndex:"), i));
    u64 x = msg.send0(changes(u), sel("removeAllObjects"));
    for (u64 i = 0; i < count(keys); i++) did(p, msg.send1(keys, sel("objectAtIndex:"), i));
    did(u, unapplied_key());
    fbase.release(keys);
}
extern "C" void quasar_NSUserDefaultsController_revert(u64 u, u64 cmd, u64 sender) { drop_changes(u); }
extern "C" void quasar_NSUserDefaultsController_revertToInitialValues(u64 u, u64 cmd, u64 sender) {
    drop_changes(u);
    u64 iv = rd(u, 24);
    if (iv == 0) return;
    u64 p = rd(u, 48);
    u64 keys = msg.send0(iv, sel("allKeys"));
    for (u64 i = 0; i < count(keys); i++) {
        u64 k = msg.send1(keys, sel("objectAtIndex:"), i);
        will(p, k);
        write(u, k, 0);
        did(p, k);
    }
}

// -initWithCoder: the shared controller (NSSharedInstance), else a new
// one for the standard user defaults that applies immediately when
// NSAppliesImmediately says so (Interface Builder writes it only when
// YES). NSDeclaredKeys, Interface Builder's list of keys, is read and not
// applied.
public extern "C" u64 quasar_NSUserDefaultsController_initWithCoder(u64 u, u64 cmd, u64 c) {
    u64 keys = nv.obj(c, "NSDeclaredKeys");
    if (keys != 0) {
        bool ok = msg.responds(keys, sel("objectAtIndex:"));
        for (u64 i = 0; ok && i < count(keys); i++) ok = nv.is_string(msg.send1(keys, sel("objectAtIndex:"), i));
        if (!ok) {
            nv.fail_entry(c, "NSDeclaredKeys is not an array of strings");
            return u;
        }
    }
    if (nv.boolean(c, "NSSharedInstance")) {
        nv.skip(c, "NSAppliesImmediately");
        nsobject.dispose(u);
        return fbase.retain(quasar_NSUserDefaultsController_shared(cls(1), 0));
    }
    bool applies = nv.boolean(c, "NSAppliesImmediately");
    u64 r = quasar_NSUserDefaultsController_initWithDefaults(u, 0, 0, 0);
    wr(r, 32, applies ? 1 : 0);
    return r;
}

// ---- the values proxy ----------------------------------------------------------------------------

u64 proxy_controller(u64 p) { return rd(p, 8); }
extern "C" u64 quasar_QuasarDefaultsValues_valueForKey(u64 p, u64 cmd, u64 key) {
    u64 u = proxy_controller(p);
    if (u == 0 || key == 0) return 0;
    u64 v = value_for(u, key);
    u64 x = msg.send2(rd(p, 16), sel("setObject:forKey:"), or_null(v), key);
    return v;
}
extern "C" void quasar_QuasarDefaultsValues_setValueForKey(u64 p, u64 cmd, u64 v, u64 key) {
    u64 u = proxy_controller(p);
    if (u == 0 || key == 0) return;
    will(p, key);
    if (rd(u, 32) != 0) {
        write(u, key, v);
    } else {
        bool had = has_changes(u);
        if (!had) will(u, unapplied_key());
        u64 x = msg.send2(changes(u), sel("setObject:forKey:"), or_null(v), key);
        if (!had) did(u, unapplied_key());
    }
    did(p, key);
}
// The defaults changed: tell the observers of each key answered whose
// value is now different (keys with unapplied changes keep them).
extern "C" void quasar_QuasarDefaultsValues_changed(u64 p, u64 cmd, u64 note) {
    u64 u = proxy_controller(p);
    if (u == 0 || rd(p, 24) != 0) return;
    u64 seen = rd(p, 16);
    u64 keys = msg.send0(msg.send0(seen, sel("allKeys")), sel("copy"));
    for (u64 i = 0; i < count(keys); i++) {
        u64 k = msg.send1(keys, sel("objectAtIndex:"), i);
        if (msg.send1(changes(u), sel("objectForKey:"), k) != 0) continue;
        if (same(stored_value(u, k), msg.send1(seen, sel("objectForKey:"), k))) continue;
        will(p, k);
        u64 x = msg.send2(seen, sel("setObject:forKey:"), or_null(stored_value(u, k)), k);
        did(p, k);
    }
    fbase.release(keys);
}
extern "C" u8 quasar_QuasarDefaultsValues_automaticallyNotifies(u64 c, u64 cmd, u64 key) { return 0; }
extern "C" void quasar_QuasarDefaultsValues_dealloc(u64 p, u64 cmd) {
    if (rd(p, 16) != 0) fbase.release(rd(p, 16));
    nsobject.dispose(p);
}

// ---- exported symbols ---------------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSController";
        case 1: return "_OBJC_METACLASS_$_NSController";
        case 2: return "_OBJC_CLASS_$_NSUserDefaultsController";
        default: return "_OBJC_METACLASS_$_NSUserDefaultsController";
    }
}
public u64 address(u32 i) {
    if (i >= COUNT) return 0;
    u64 c = cls(usize(i / 2));
    if (c == 0) return 0;
    return i % 2 == 0 ? c : classes.isa(c);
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
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 c = fbase.define("NSController", root, 0, C_SIZE);
    u64 u = fbase.define("NSUserDefaultsController", c, 0, U_SIZE);
    u64 p = fbase.define("_QuasarDefaultsValues", root, 0, V_SIZE);
    unsafe {
        CLS[0] = c;
        CLS[1] = u;
        CLS[2] = p;
    }
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSController_dealloc));
    fbase.im(c, "objectDidBeginEditing:", "v24@0:8@16", base.fn_addr(quasar_NSController_objectDidBeginEditing));
    fbase.im(c, "objectDidEndEditing:", "v24@0:8@16", base.fn_addr(quasar_NSController_objectDidEndEditing));
    fbase.im(c, "isEditing", "c16@0:8", base.fn_addr(quasar_NSController_isEditing));
    fbase.im(c, "commitEditing", "c16@0:8", base.fn_addr(quasar_NSController_commitEditing));
    fbase.im(c, "discardEditing", "v16@0:8", base.fn_addr(quasar_NSController_discardEditing));
    fbase.cm(u, "sharedUserDefaultsController", "@16@0:8", base.fn_addr(quasar_NSUserDefaultsController_shared));
    fbase.im(u, "init", "@16@0:8", base.fn_addr(quasar_NSUserDefaultsController_init));
    fbase.im(u, "initWithDefaults:initialValues:", "@32@0:8@16@24", base.fn_addr(quasar_NSUserDefaultsController_initWithDefaults));
    fbase.im(u, "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSUserDefaultsController_initWithCoder));
    fbase.im(u, "dealloc", "v16@0:8", base.fn_addr(quasar_NSUserDefaultsController_dealloc));
    fbase.im(u, "defaults", "@16@0:8", base.fn_addr(quasar_NSUserDefaultsController_defaults));
    fbase.im(u, "initialValues", "@16@0:8", base.fn_addr(quasar_NSUserDefaultsController_initialValues));
    fbase.im(u, "setInitialValues:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaultsController_setInitialValues));
    fbase.im(u, "appliesImmediately", "c16@0:8", base.fn_addr(quasar_NSUserDefaultsController_appliesImmediately));
    fbase.im(u, "setAppliesImmediately:", "v20@0:8c16", base.fn_addr(quasar_NSUserDefaultsController_setAppliesImmediately));
    fbase.im(u, "hasUnappliedChanges", "c16@0:8", base.fn_addr(quasar_NSUserDefaultsController_hasUnappliedChanges));
    fbase.im(u, "values", "@16@0:8", base.fn_addr(quasar_NSUserDefaultsController_values));
    fbase.im(u, "save:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaultsController_save));
    fbase.im(u, "revert:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaultsController_revert));
    fbase.im(u, "revertToInitialValues:", "v24@0:8@16", base.fn_addr(quasar_NSUserDefaultsController_revertToInitialValues));
    fbase.im(p, "valueForKey:", "@24@0:8@16", base.fn_addr(quasar_QuasarDefaultsValues_valueForKey));
    fbase.im(p, "setValue:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_QuasarDefaultsValues_setValueForKey));
    fbase.im(p, "_quasarDefaultsChanged:", "v24@0:8@16", base.fn_addr(quasar_QuasarDefaultsValues_changed));
    fbase.im(p, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarDefaultsValues_dealloc));
    fbase.cm(p, "automaticallyNotifiesObserversForKey:", "c24@0:8@16", base.fn_addr(quasar_QuasarDefaultsValues_automaticallyNotifies));
}
