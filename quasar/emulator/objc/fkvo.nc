// emulator.objc.fkvo: key-value observing (docs/FOUNDATION.md F6b), from
// Apple's "Key-Value Observing Programming Guide" and Foundation's
// documentation.
//
// addObserver:forKeyPath:options:context: records an observance on the
// observed object (the observer is not retained, as on macOS). Changes
// reach observers through willChangeValueForKey: and
// didChangeValueForKey:, sent by hand or automatically: when a key is
// observed and +automaticallyNotifiesObserversForKey: allows it, the
// object's class is switched to a subclass made at run time
// (NSKVONotifying_<Class>) whose set<Key>: wraps the original setter in
// will/did; its -class still answers the original class. Setters that
// take an object, an integer of up to 8 bytes (BOOL, char ... long long,
// pointers) or a float or double are wrapped; key-value coding's direct
// instance-variable writes notify too. The change dictionary has
// NSKeyValueChangeKindKey (NSKeyValueChangeSetting) and, as the options
// ask, the old and new values (NSNull for nil) and
// NSKeyValueChangeNotificationIsPriorKey for the prior notification;
// NSKeyValueObservingOptionInitial sends one at once. Dependent keys come
// from +keyPathsForValuesAffectingValueForKey: (by default
// +keyPathsForValuesAffecting<Key>): a change of any of those keys (their
// first component) notifies observers of the dependent key. A key path
// (a.b.c) is observed through a helper observing the rest of the path on
// the current value of the first key, moved when that value changes.
// Observing an object of a toll-free bridged CF type works only with
// manual notification. Removing an observer that is not registered
// raises NSRangeException; the default observeValueForKeyPath:... raises
// NSInternalInconsistencyException. An object freed with observers still
// registered drops them (macOS reports this as an error).
//
// Planned: the array and set mutation kinds (insertion, removal,
// replacement, NSKeyValueChangeIndexesKey) through the mutable proxies,
// structure-typed setters, observationInfo.
@mode(controlled) module emulator.objc.fkvo;
import emulator.core.log;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

extern "C" {
    c_int pthread_mutex_init(u8* m, const u8* attr);
    c_int pthread_mutex_lock(u8* m);
    c_int pthread_mutex_unlock(u8* m);
}

public constexpr u64 OPT_NEW = 1;
public constexpr u64 OPT_OLD = 2;
public constexpr u64 OPT_INITIAL = 4;
public constexpr u64 OPT_PRIOR = 8;
constexpr i64 CHANGE_SETTING = 1;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

static u64 LOCK = 0;
void lock() { unsafe { c_int r = pthread_mutex_lock(ptr_from_addr::<u8>(usize(LOCK))); } }
void unlock() { unsafe { c_int r = pthread_mutex_unlock(ptr_from_addr::<u8>(usize(LOCK))); } }

// Pointer-keyed tables (no callbacks): object -> observances; original
// class -> its NSKVONotifying_ class; that class -> the original;
// setter selector -> key.
static u64 OBSERVED = 0;
static u64 KVO_OF = 0;
static u64 ORIGINAL_OF = 0;
static u64 KEY_OF_SETTER = 0;
u64 table(u64 which) {
    unsafe {
        switch (which) {
            case 0: return OBSERVED;
            case 1: return KVO_OF;
            case 2: return ORIGINAL_OF;
            default: return KEY_OF_SETTER;
        }
    }
}
u64 get(u64 t, u64 k) { return dictionary.quasar_CFDictionaryGetValue(t, k); }
void put(u64 t, u64 k, u64 v) { dictionary.quasar_CFDictionarySetValue(t, k, v); }
void drop(u64 t, u64 k) { dictionary.quasar_CFDictionaryRemoveValue(t, k); }

// ---- the change keys ------------------------------------------------------------------------

static u64[5] KEYS = {};
public constexpr u32 COUNT = 5;
public str<'static> symbol_name(u32 i) {
    switch (i) {
        case 0: return "_NSKeyValueChangeKindKey";
        case 1: return "_NSKeyValueChangeNewKey";
        case 2: return "_NSKeyValueChangeOldKey";
        case 3: return "_NSKeyValueChangeIndexesKey";
        default: return "_NSKeyValueChangeNotificationIsPriorKey";
    }
}
public u64 address(u32 i) { unsafe { return u64(addr(&KEYS[usize(i)])); } }
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (n == symbol_name(i)) return some(address(i));
    }
    return none;
}
u64 change_key(usize i) { unsafe { return KEYS[i]; } }

// ---- observances ----------------------------------------------------------------------------
//
// An object's observances: a malloc'd block: +0 count, +8 capacity, +16
// the records. A record (72 bytes): +0 observer, +8 key path (a copy),
// +16 options, +24 context, +32 first key (a copy), +40 the rest of the
// path (a copy, or 0), +48 the helper observing the rest (or 0), +56 the
// object it observes (retained, or 0), +64 the observed object.

u64 list_of(u64 o) { return get(table(0), o); }
u64 count(u64 l) { return l == 0 ? 0 : rd(l, 0); }
u64 at(u64 l, u64 i) { return rd(l, 16 + i * 8); }

public bool observed(u64 o) {
    lock();
    bool r = count(list_of(o)) != 0;
    unlock();
    return r;
}

// The first key of path (+1) and the rest (+1, or 0).
void split(u64 p, u64& first, u64& rest) {
    i64 n = string.length(p);
    i64 dot = -1;
    for (i64 i = 0; i < n && dot < 0; i++) {
        if (string.at(p, i) == 0x2e) dot = i;
    }
    if (dot < 0) {
        *first = string.quasar_CFStringCreateCopy(0, p);
        *rest = 0;
        return;
    }
    *first = string.quasar_CFStringCreateWithSubstring(0, p, string.Range{.loc = 0, .len = dot});
    *rest = string.quasar_CFStringCreateWithSubstring(0, p, string.Range{.loc = dot + 1, .len = n - dot - 1});
}

// The class o reports (the original class of an observed object).
u64 original_class(u64 o) { return dispatch.send0(o, fbase.sel("class")); }

// Whether a change of key on o affects observed key d (d itself, or a
// key path +keyPathsForValuesAffectingValueForKey: gives for d whose
// first key is key).
bool affects(u64 o, u64 d, u64 key) {
    if (string.equal(d, key)) return true;
    u64 set = dispatch.send1(original_class(o), fbase.sel("keyPathsForValuesAffectingValueForKey:"), d);
    if (set == 0) return false;
    u64 all = dispatch.send0(set, fbase.sel("allObjects"));
    u64 n = dispatch.send0(all, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 p = dispatch.send1(all, fbase.sel("objectAtIndex:"), i);
        u64 f = 0;
        u64 r = 0;
        split(p, &mut f, &mut r);
        bool hit = string.equal(f, key);
        object.release(f);
        if (r != 0) object.release(r);
        if (hit) return true;
    }
    return false;
}

// The records of o affected by key, in the order added: a malloc'd list
// (count, then records).
u64 matching(u64 o, u64 key) {
    lock();
    u64 l = list_of(o);
    u64 n = count(l);
    u64 snap = base.mem_alloc(usize(8 + n * 8));
    for (u64 i = 0; i < n; i++) base.store64(snap + 8 + i * 8, at(l, i));
    unlock();
    u64 out = base.mem_alloc(usize(8 + n * 8));
    u64 k = 0;
    for (u64 i = 0; i < n; i++) {
        u64 r = base.load64(snap + 8 + i * 8);
        if (affects(o, rd(r, 32), key)) {
            base.store64(out + 8 + k * 8, r);
            k++;
        }
    }
    base.store64(out, k);
    base.mem_free(snap);
    return out;
}
// Whether record r is still registered on o.
bool live(u64 o, u64 r) {
    lock();
    u64 l = list_of(o);
    bool found = false;
    for (u64 i = 0; i < count(l) && !found; i++) found = at(l, i) == r;
    unlock();
    return found;
}

// ---- notifications --------------------------------------------------------------------------

public extern "C" u64 quasar_kvo_pick6(u64 a, u64 b, u64 c, u64 d, u64 e, u64 f) { return a; }
public extern "C" void quasar_kvo_pickd(u64 a, u64 b, f64 v) {}
public extern "C" void quasar_kvo_pickf(u64 a, u64 b, f32 v) {}

// observer observeValueForKeyPath:path ofObject:o change:change context:ctx.
void send_observe(u64 observer, u64 path, u64 o, u64 change, u64 ctx) {
    u64 sel = fbase.sel("observeValueForKeyPath:ofObject:change:context:");
    u64 imp = dispatch.imp_for(observer, sel);
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64) p = quasar_kvo_pick6;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = imp;
        u64 r = p(observer, sel, path, o, change, ctx);
    }
}
u64 or_null(u64 v) { return v == 0 ? number.null_obj() : v; }
u64 new_change() {
    u64 d = dispatch.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), fbase.sel("dictionary"));
    i64[1] k = {CHANGE_SETTING};
    u64 kind = 0;
    unsafe { kind = number.quasar_CFNumberCreate(0, number.LONGLONG, u64(addr(&k[0]))); }
    u64 x = dispatch.send2(d, fbase.sel("setObject:forKey:"), kind, change_key(0));
    object.release(kind);
    return d;
}
void set_entry(u64 d, usize key, u64 v) { u64 x = dispatch.send2(d, fbase.sel("setObject:forKey:"), or_null(v), change_key(key)); }
u64 value_of(u64 o, u64 path) { return dispatch.send1(o, fbase.sel("valueForKeyPath:"), path); }

// Pending changes, per thread: a stack of entries (malloc'd, 40 bytes):
// +0 object, +8 key (retained), +16 records list (from matching), +24
// old values (a malloc'd array parallel to the records, retained), +32
// the entry below.
@thread_local static u64 PENDING = 0;

public void will_change(u64 o, u64 key) {
    u64 recs = matching(o, key);
    u64 n = base.load64(recs);
    u64 olds = base.mem_zalloc(usize(8 + n * 8));
    for (u64 i = 0; i < n; i++) {
        u64 r = base.load64(recs + 8 + i * 8);
        u64 opts = rd(r, 16);
        u64 old = 0;
        if ((opts & OPT_OLD) != 0) {
            old = arc.quasar_objc_retain(value_of(o, rd(r, 8)));
            base.store64(olds + i * 8, old);
        }
        if ((opts & OPT_PRIOR) != 0) {
            u64 pool = arc.quasar_objc_autoreleasePoolPush();
            u64 c = new_change();
            if ((opts & OPT_OLD) != 0) set_entry(c, 2, old);
            u64 x = dispatch.send2(c, fbase.sel("setObject:forKey:"), number.true_obj(), change_key(4));
            send_observe(rd(r, 0), rd(r, 8), o, c, rd(r, 24));
            arc.quasar_objc_autoreleasePoolPop(pool);
        }
    }
    u64 e = base.mem_zalloc(40);
    wr(e, 0, o);
    wr(e, 8, string.quasar_CFStringCreateCopy(0, key));
    wr(e, 16, recs);
    wr(e, 24, olds);
    unsafe {
        wr(e, 32, PENDING);
        PENDING = e;
    }
}
// The pending entry for (o, key), taken off the stack, or 0.
u64 take_pending(u64 o, u64 key) {
    unsafe {
        u64 prev = 0;
        u64 e = PENDING;
        while (e != 0) {
            if (rd(e, 0) == o && string.equal(rd(e, 8), key)) {
                if (prev == 0) PENDING = rd(e, 32); else wr(prev, 32, rd(e, 32));
                return e;
            }
            prev = e;
            e = rd(e, 32);
        }
    }
    return 0;
}
public void did_change(u64 o, u64 key) {
    u64 e = take_pending(o, key);
    u64 recs = e != 0 ? rd(e, 16) : matching(o, key);
    u64 olds = e != 0 ? rd(e, 24) : 0;
    u64 n = base.load64(recs);
    for (u64 i = 0; i < n; i++) {
        u64 r = base.load64(recs + 8 + i * 8);
        u64 old = olds != 0 ? base.load64(olds + i * 8) : 0;
        if (live(o, r)) {
            if (rd(r, 40) != 0 && string.equal(rd(r, 32), key)) retarget(r);
            u64 opts = rd(r, 16);
            u64 pool = arc.quasar_objc_autoreleasePoolPush();
            u64 c = new_change();
            if ((opts & OPT_OLD) != 0) set_entry(c, 2, old);
            if ((opts & OPT_NEW) != 0) set_entry(c, 1, value_of(o, rd(r, 8)));
            send_observe(rd(r, 0), rd(r, 8), o, c, rd(r, 24));
            arc.quasar_objc_autoreleasePoolPop(pool);
        }
        if (old != 0) arc.quasar_objc_release(old);
    }
    base.mem_free(recs);
    if (olds != 0) base.mem_free(olds);
    if (e != 0) {
        object.release(rd(e, 8));
        base.mem_free(e);
    }
}
extern "C" void quasar_NSObject_willChangeValueForKey(u64 o, u64 cmd, u64 key) { will_change(o, key); }
extern "C" void quasar_NSObject_didChangeValueForKey(u64 o, u64 cmd, u64 key) { did_change(o, key); }

// ---- key paths: the helper ------------------------------------------------------------------
//
// A helper (an instance of __NSKVOKeyPathObserver): +8 the record. It
// observes the rest of the record's path on the value of its first key
// and passes each change on as a change of the whole path.

static u64 C_HELPER = 0;
extern "C" void quasar_kvo_helper_observe(u64 h, u64 cmd, u64 path, u64 obj, u64 change, u64 ctx) {
    u64 r = rd(h, 8);
    send_observe(rd(r, 0), rd(r, 8), rd(r, 64), change, rd(r, 24));
}
// Moves record r's helper to the current value of its first key.
void retarget(u64 r) {
    u64 old = rd(r, 56);
    if (old != 0) {
        remove(old, rd(r, 48), rd(r, 40), false, 0, false);
        arc.quasar_objc_release(old);
        wr(r, 56, 0);
    }
    u64 t = dispatch.send1(rd(r, 64), fbase.sel("valueForKey:"), rd(r, 32));
    if (t != 0) {
        wr(r, 56, arc.quasar_objc_retain(t));
        add(t, rd(r, 48), rd(r, 40), rd(r, 16) & (OPT_NEW | OPT_OLD | OPT_PRIOR), 0);
    }
}

// ---- automatic notification -----------------------------------------------------------------

// The original class's setter for a KVO class's object.
u64 super_imp(u64 o, u64 cmd) {
    u64 c = classes.isa(o);
    lock();
    while (c != 0 && get(table(2), c) == 0) c = classes.superclass(c);
    unlock();
    u64 sup = c == 0 ? classes.superclass(classes.isa(o)) : classes.superclass(c);
    return api.quasar_method_getImplementation(api.quasar_class_getInstanceMethod(sup, cmd));
}
u64 key_for(u64 cmd) {
    lock();
    u64 k = get(table(3), cmd);
    unlock();
    return k;
}
bool automatic(u64 o, u64 key) {
    return (dispatch.send1(original_class(o), fbase.sel("automaticallyNotifiesObserversForKey:"), key) & 0xff) != 0;
}
extern "C" void quasar_kvo_set_word(u64 o, u64 cmd, u64 v) {
    u64 key = key_for(cmd);
    bool notify = key != 0 && automatic(o, key);
    if (notify) will_change(o, key);
    u64 r = base.call3(super_imp(o, cmd), o, cmd, v);
    if (notify) did_change(o, key);
}
extern "C" void quasar_kvo_set_double(u64 o, u64 cmd, f64 v) {
    u64 key = key_for(cmd);
    bool notify = key != 0 && automatic(o, key);
    if (notify) will_change(o, key);
    @callconv(c) void fn(u64, u64, f64) p = quasar_kvo_pickd;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = super_imp(o, cmd);
        p(o, cmd, v);
    }
    if (notify) did_change(o, key);
}
extern "C" void quasar_kvo_set_float(u64 o, u64 cmd, f32 v) {
    u64 key = key_for(cmd);
    bool notify = key != 0 && automatic(o, key);
    if (notify) will_change(o, key);
    @callconv(c) void fn(u64, u64, f32) p = quasar_kvo_pickf;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = super_imp(o, cmd);
        p(o, cmd, v);
    }
    if (notify) did_change(o, key);
}
// -class of an NSKVONotifying_ object: the original class.
extern "C" u64 quasar_kvo_class(u64 o, u64 cmd) {
    u64 c = classes.isa(o);
    lock();
    while (c != 0 && get(table(2), c) == 0) c = classes.superclass(c);
    u64 orig = c == 0 ? classes.isa(o) : get(table(2), c);
    unlock();
    return orig;
}
extern "C" u8 quasar_kvo_isKVOA(u64 o, u64 cmd) { return 1; }
// -dealloc: the observances go, then the original dealloc.
extern "C" void quasar_kvo_dealloc(u64 o, u64 cmd) {
    lock();
    u64 l = list_of(o);
    if (l != 0) drop(table(0), o);
    unlock();
    if (l != 0) {
        if (count(l) != 0) log.warn("an instance of {} was deallocated while key value observers were still registered with it; they are removed", classes.name(quasar_kvo_class(o, 0)));
        for (u64 i = 0; i < count(l); i++) free_record(at(l, i));
        base.mem_free(l);
    }
    u64 r = base.call2(super_imp(o, cmd), o, cmd);
}

// The NSKVONotifying_ class for o (switching o to it), or 0 when o cannot
// be observed automatically (a CF object).
u64 kvo_class_for(u64 o) {
    if (base.type_of(o) != 0) return 0;
    u64 c = classes.isa(o);
    lock();
    bool already = get(table(2), c) != 0;
    u64 k = already ? c : get(table(1), c);
    unlock();
    if (already) return c;
    if (k == 0) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "NSKVONotifying_");
        buf.text(&mut b, classes.name(c));
        buf.byte(&mut b, 0);
        k = api.quasar_objc_allocateClassPair(c, b.p, 0);
        buf.release(&mut b);
        if (k == 0) return 0;
        u64 x = api.quasar_class_addMethod(k, fbase.sel("class"), base.fn_addr(quasar_kvo_class), types("#16@0:8"));
        x = api.quasar_class_addMethod(k, fbase.sel("dealloc"), base.fn_addr(quasar_kvo_dealloc), types("v16@0:8"));
        x = api.quasar_class_addMethod(k, fbase.sel("_isKVOA"), base.fn_addr(quasar_kvo_isKVOA), types("c16@0:8"));
        api.quasar_objc_registerClassPair(k);
        lock();
        put(table(1), c, k);
        put(table(2), k, c);
        unlock();
    }
    u64 r = api.quasar_object_setClass(o, k);
    return k;
}
u64 types(str t) { return classes.copy_cstr(t); }

// Wraps the setter of key in KVO class k (once).
void wrap(u64 k, u64 key) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "set");
    usize at0 = b.len;
    string.utf8(key, &mut b);
    if (b.len > at0) {
        u8 c = base.load8(b.p + u64(at0));
        if (c >= 'a' && c <= 'z') base.store8(b.p + u64(at0), c - 32);
    }
    buf.text(&mut b, ":");
    buf.byte(&mut b, 0);
    u64 sel = fbase.sel(classes.cstr(b.p));
    buf.release(&mut b);
    if (classes.own_method(k, sel) != 0) return;
    u64 m = api.quasar_class_getInstanceMethod(classes.superclass(k), sel);
    if (m == 0) return;
    u64 t = api.quasar_method_getTypeEncoding(m);
    // The argument's type: after the return type, self and _cmd.
    u8 arg = arg_type(t);
    u64 imp = 0;
    if (arg == '@' || arg == '#' || arg == ':' || arg == '*' || arg == '^' || arg == 'c' || arg == 'C' || arg == 's' || arg == 'S' || arg == 'i' || arg == 'I' || arg == 'l' || arg == 'L' || arg == 'q' || arg == 'Q' || arg == 'B') {
        imp = base.fn_addr(quasar_kvo_set_word);
    } else if (arg == 'd') {
        imp = base.fn_addr(quasar_kvo_set_double);
    } else if (arg == 'f') {
        imp = base.fn_addr(quasar_kvo_set_float);
    }
    if (imp == 0) return;
    lock();
    if (get(table(3), sel) == 0) put(table(3), sel, string.quasar_CFStringCreateCopy(0, key));
    unlock();
    u64 x = api.quasar_class_addMethod(k, sel, imp, t);
}
// The first character of the third argument type of method types t.
u8 arg_type(u64 t) {
    u64 i = 0;
    for (u64 n = 0; n < 3; n++) {
        i = skip_type(t, i);
        while (base.load8(t + i) >= '0' && base.load8(t + i) <= '9') i++;
    }
    while (true) {
        u8 c = base.load8(t + i);
        if (c == 'r' || c == 'n' || c == 'N' || c == 'o' || c == 'O' || c == 'R' || c == 'V') { i++; } else { return c; }
    }
    return 0;
}
// The index after the type starting at i.
u64 skip_type(u64 t, u64 i) {
    while (true) {
        u8 c = base.load8(t + i);
        if (c == 'r' || c == 'n' || c == 'N' || c == 'o' || c == 'O' || c == 'R' || c == 'V') { i++; } else { break; }
    }
    u8 c = base.load8(t + i);
    if (c == '^') return skip_type(t, i + 1);
    if (c == '@' && base.load8(t + i + 1) == '?') return i + 2;
    if (c == '{' || c == '(' || c == '[') {
        i64 depth = 0;
        while (true) {
            u8 d = base.load8(t + i);
            if (d == 0) return i;
            if (d == '{' || d == '(' || d == '[') depth++;
            if (d == '}' || d == ')' || d == ']') depth--;
            i++;
            if (depth == 0) return i;
        }
    }
    return c == 0 ? i : i + 1;
}

// Automatic notification of key (and the keys affecting it) on o.
void enable(u64 o, u64 key) {
    u64 k = kvo_class_for(o);
    if (k == 0) return;
    wrap(k, key);
    u64 set = dispatch.send1(original_class(o), fbase.sel("keyPathsForValuesAffectingValueForKey:"), key);
    if (set == 0) return;
    u64 all = dispatch.send0(set, fbase.sel("allObjects"));
    u64 n = dispatch.send0(all, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 f = 0;
        u64 r = 0;
        split(dispatch.send1(all, fbase.sel("objectAtIndex:"), i), &mut f, &mut r);
        wrap(k, f);
        object.release(f);
        if (r != 0) object.release(r);
    }
}

// ---- adding and removing --------------------------------------------------------------------

void add(u64 o, u64 observer, u64 path, u64 options, u64 ctx) {
    if (observer == 0 || path == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSObject addObserver:forKeyPath:options:context:]: nil observer or key path");
    u64 r = base.mem_zalloc(72);
    wr(r, 0, observer);
    wr(r, 8, string.quasar_CFStringCreateCopy(0, path));
    wr(r, 16, options);
    wr(r, 24, ctx);
    u64 f = 0;
    u64 rest = 0;
    split(path, &mut f, &mut rest);
    wr(r, 32, f);
    wr(r, 40, rest);
    wr(r, 64, o);
    enable(o, f);
    lock();
    u64 l = list_of(o);
    if (l == 0) {
        l = base.mem_zalloc(16 + 8 * 4);
        wr(l, 8, 4);
        put(table(0), o, l);
    }
    if (rd(l, 0) == rd(l, 8)) {
        u64 cap = rd(l, 8) * 2;
        l = base.mem_grow(l, usize(16 + cap * 8));
        wr(l, 8, cap);
        put(table(0), o, l);
    }
    wr(l, 16 + rd(l, 0) * 8, r);
    wr(l, 0, rd(l, 0) + 1);
    unlock();
    if (rest != 0) {
        u64 h = nsobject.create(C_HELPER_cls(), 0);
        wr(h, 8, r);
        wr(r, 48, h);
        retarget(r);
    }
    if ((options & OPT_INITIAL) != 0) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 c = new_change();
        if ((options & OPT_NEW) != 0) set_entry(c, 1, value_of(o, path));
        send_observe(observer, rd(r, 8), o, c, ctx);
        arc.quasar_objc_autoreleasePoolPop(pool);
    }
}
u64 C_HELPER_cls() { unsafe { return C_HELPER; } }
void free_record(u64 r) {
    if (rd(r, 48) != 0) {
        if (rd(r, 56) != 0) {
            remove(rd(r, 56), rd(r, 48), rd(r, 40), false, 0, false);
            arc.quasar_objc_release(rd(r, 56));
        }
        arc.quasar_objc_release(rd(r, 48));
    }
    object.release(rd(r, 8));
    object.release(rd(r, 32));
    if (rd(r, 40) != 0) object.release(rd(r, 40));
    base.mem_free(r);
}
// Removes the most recent observance of observer for path on o (with
// context ctx when by_context); raises NSRangeException when there is
// none and loud.
void remove(u64 o, u64 observer, u64 path, bool by_context, u64 ctx, bool loud) {
    lock();
    u64 l = list_of(o);
    u64 found = 0;
    u64 n = count(l);
    u64 i = n;
    while (i > 0 && found == 0) {
        i--;
        u64 r = at(l, i);
        if (rd(r, 0) == observer && string.equal(rd(r, 8), path) && (!by_context || rd(r, 24) == ctx)) {
            found = r;
            for (u64 k = i; k + 1 < n; k++) wr(l, 16 + k * 8, at(l, k + 1));
            wr(l, 0, n - 1);
        }
    }
    unlock();
    if (found == 0) {
        if (!loud) return;
        buf.Buf b = buf.make();
        buf.text(&mut b, "Cannot remove an observer <");
        buf.text(&mut b, fbase.class_name(observer));
        buf.text(&mut b, " 0x");
        buf.hex(&mut b, observer);
        buf.text(&mut b, "> for the key path \"");
        string.utf8(path, &mut b);
        buf.text(&mut b, "\" from <");
        buf.text(&mut b, classes.name(original_class(o)));
        buf.text(&mut b, " 0x");
        buf.hex(&mut b, o);
        buf.text(&mut b, "> because it is not registered as an observer.");
        u64 s = string.from_ascii(b.p, b.len);
        buf.release(&mut b);
        fbase.raise_cf(fbase.RANGE, s);
    }
    free_record(found);
}

extern "C" void quasar_NSObject_addObserver(u64 o, u64 cmd, u64 observer, u64 path, u64 options, u64 ctx) { add(o, observer, path, options, ctx); }
extern "C" void quasar_NSObject_removeObserver(u64 o, u64 cmd, u64 observer, u64 path) { remove(o, observer, path, false, 0, true); }
extern "C" void quasar_NSObject_removeObserverContext(u64 o, u64 cmd, u64 observer, u64 path, u64 ctx) { remove(o, observer, path, true, ctx, true); }

extern "C" void quasar_NSObject_observeValueForKeyPath(u64 o, u64 cmd, u64 path, u64 obj, u64 change, u64 ctx) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "<");
    buf.text(&mut b, fbase.class_name(o));
    buf.text(&mut b, ": 0x");
    buf.hex(&mut b, o);
    buf.text(&mut b, ">: An -observeValueForKeyPath:ofObject:change:context: message was received but not handled.\nKey path: ");
    string.utf8(path, &mut b);
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    fbase.raise_cf(fbase.INTERNAL_INCONSISTENCY, s);
}

// +automaticallyNotifiesObserversForKey: : +automaticallyNotifiesObserversOf<Key>
// when the class has it, else YES.
u64 class_method_for(u64 c, str prefix, u64 key) {
    buf.Buf b = buf.make();
    buf.text(&mut b, prefix);
    usize at0 = b.len;
    string.utf8(key, &mut b);
    if (b.len > at0) {
        u8 ch = base.load8(b.p + u64(at0));
        if (ch >= 'a' && ch <= 'z') base.store8(b.p + u64(at0), ch - 32);
    }
    buf.byte(&mut b, 0);
    u64 sel = fbase.sel(classes.cstr(b.p));
    buf.release(&mut b);
    if (api.quasar_class_getClassMethod(c, sel) == 0) return 0;
    return sel;
}
extern "C" u8 quasar_NSObject_automaticallyNotifies(u64 c, u64 cmd, u64 key) {
    u64 sel = class_method_for(c, "automaticallyNotifiesObserversOf", key);
    if (sel == 0) return 1;
    return u8(dispatch.send0(c, sel) & 0xff);
}
extern "C" u64 quasar_NSObject_keyPathsAffecting(u64 c, u64 cmd, u64 key) {
    u64 sel = class_method_for(c, "keyPathsForValuesAffecting", key);
    if (sel != 0) return dispatch.send0(c, sel);
    return dispatch.send0(fbase.cls(fbase.NSSET), fbase.sel("set"));
}

public void install() {
    unsafe {
        LOCK = base.mem_zalloc(64);
        c_int r = pthread_mutex_init(ptr_from_addr::<u8>(usize(LOCK)), null);
        OBSERVED = dictionary.quasar_CFDictionaryCreateMutable(0, 0, 0, 0);
        KVO_OF = dictionary.quasar_CFDictionaryCreateMutable(0, 0, 0, 0);
        ORIGINAL_OF = dictionary.quasar_CFDictionaryCreateMutable(0, 0, 0, 0);
        KEY_OF_SETTER = dictionary.quasar_CFDictionaryCreateMutable(0, 0, 0, 0);
        str[5] k = {"kind", "new", "old", "indexes", "notificationIsPrior"};
        for (usize i = 0; i < 5; i++) KEYS[i] = string.from_str(k[i]);
    }
    u64 root = nsobject.class_object();
    u64 h = fbase.define("__NSKVOKeyPathObserver", root, 0, 16);
    unsafe { C_HELPER = h; }
    fbase.im(h, "observeValueForKeyPath:ofObject:change:context:", "v48@0:8@16@24@32^v40", base.fn_addr(quasar_kvo_helper_observe));
    fbase.im(root, "addObserver:forKeyPath:options:context:", "v48@0:8@16@24Q32^v40", base.fn_addr(quasar_NSObject_addObserver));
    fbase.im(root, "removeObserver:forKeyPath:", "v32@0:8@16@24", base.fn_addr(quasar_NSObject_removeObserver));
    fbase.im(root, "removeObserver:forKeyPath:context:", "v40@0:8@16@24^v32", base.fn_addr(quasar_NSObject_removeObserverContext));
    fbase.im(root, "observeValueForKeyPath:ofObject:change:context:", "v48@0:8@16@24@32^v40", base.fn_addr(quasar_NSObject_observeValueForKeyPath));
    fbase.im(root, "willChangeValueForKey:", "v24@0:8@16", base.fn_addr(quasar_NSObject_willChangeValueForKey));
    fbase.im(root, "didChangeValueForKey:", "v24@0:8@16", base.fn_addr(quasar_NSObject_didChangeValueForKey));
    fbase.cm(root, "automaticallyNotifiesObserversForKey:", "c24@0:8@16", base.fn_addr(quasar_NSObject_automaticallyNotifies));
    fbase.cm(root, "keyPathsForValuesAffectingValueForKey:", "@24@0:8@16", base.fn_addr(quasar_NSObject_keyPathsAffecting));
}
