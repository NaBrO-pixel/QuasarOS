// emulator.cocoa.nibcoder: decoding a nib's objects (docs/APPKIT.md A9c,
// AD-13; docs/NIBS.md).
//
// A nib's bytes are read into support/nib.nc's graph (either container),
// which this module copies into memory the coder owns. The coder,
// `_QuasarNibDecoder`, is an NSCoder (allowsKeyedCoding YES) that answers
// the keyed decoding messages from the graph: each object is made once
// (+alloc, kept before -initWithCoder: so references back to it get it),
// strings, numbers and data are values, and collections are made from
// their elements.
//
// The nib's own entries (NIBS.md §4):
// - NSIBObjectData becomes a `_QuasarNibData` record: the root (File's
//   Owner), the connections, the objects and their parents
//   (NSObjectsKeys, NSObjectsValues; a nil owner is NSNull there) and the
//   visible windows; A9d uses it.
// - NSCustomObject: the root is the owner given to the decoder; the class
//   name NSApplication is the Application placeholder (the shared
//   application); any other class is made with +alloc and -init, as
//   Apple's Resource Programming Guide describes custom objects.
// - NSClassSwapper: an object of the class NSClassName, decoded with
//   -initWithCoder: from the keys of its original class
//   (NSOriginalClassName), which must be a superclass of it.
// - The connectors (outlets, actions, plain connectors, bindings,
//   user-defined runtime attributes, help) become `_QuasarNibConnection`
//   records; nothing is connected here (A9d).
//
// The key check (AD-11, AD-13): when an object's -initWithCoder: returns,
// every key of its entry must have been asked for (decode...ForKey: or
// containsValueForKey:) or be one Quasar reads and does not apply for its
// class or a superclass (accepted(), listed in NIBS.md); any other key,
// and any class Quasar does not have, is logged and fails the decoding:
// nothing is returned, never part of an interface.
//
// Quasar's choices: a failure is reported once, with the class and key,
// and later decoding messages answer nil or 0; a decode...ForKey: of the
// wrong type fails the decoding; a nib's real numbers that were 32-bit
// floats are NSNumbers holding the double they convert to.
@mode(controlled) module emulator.cocoa.nibcoder;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.set;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.support.nib;

constexpr u32 MAX_DEPTH = 512;

// ---- the graph, copied into memory the coder owns ------------------------------------------

// Words: +0 objects, +8 fields, +16 items, +24 names, +32 pool length,
// +40 root, +48 container, +56 objs, +64 fields, +72 items, +80 names,
// +88 pool (the arrays of support/nib.nc's Graph).
constexpr u64 G_SIZE = 96;

u64 copy_words(const Vec<u64, Heap>& v) {
    u64 p = base.mem_zalloc(usize(v->len() * 8 + 8));
    for (usize i = 0; i < v->len(); i++) base.store64(p + u64(i) * 8, *v->at(i));
    return p;
}
u64 freeze(const nib.Graph& g) {
    u64 b = base.mem_zalloc(usize(G_SIZE));
    base.store64(b, nib.object_count(g));
    base.store64(b + 8, u64(g->fields.len() / 4));
    base.store64(b + 16, nib.item_count(g));
    base.store64(b + 24, u64(g->names.len() / 2));
    base.store64(b + 32, u64(g->pool.len()));
    base.store64(b + 40, g->root);
    base.store64(b + 48, u64(g->container));
    base.store64(b + 56, copy_words(&g->objs));
    base.store64(b + 64, copy_words(&g->fields));
    base.store64(b + 72, copy_words(&g->items));
    base.store64(b + 80, copy_words(&g->names));
    u64 pool = base.mem_zalloc(usize(g->pool.len() + 8));
    for (usize i = 0; i < g->pool.len(); i++) base.store8(pool + u64(i), *g->pool.at(i));
    base.store64(b + 88, pool);
    return b;
}
void thaw(u64 b) {
    if (b == 0) return;
    for (u64 k = 56; k <= 88; k = k + 8) base.mem_free(base.load64(b + k));
    base.mem_free(b);
}
u64 g_objects(u64 b) { return base.load64(b); }
u64 g_fields(u64 b) { return base.load64(b + 8); }
u64 g_items(u64 b) { return base.load64(b + 16); }
u64 g_root(u64 b) { return base.load64(b + 40); }
u64 obj_word(u64 b, u64 o, u64 k) { return base.load64(base.load64(b + 56) + (3 * o + k) * 8); }
u64 field_word(u64 b, u64 f, u64 k) { return base.load64(base.load64(b + 64) + (4 * f + k) * 8); }
u64 item_word(u64 b, u64 i, u64 k) { return base.load64(base.load64(b + 72) + (3 * i + k) * 8); }
// Name n's bytes: address and length.
u64 name_at(u64 b, u64 n) { return base.load64(b + 88) + base.load64(base.load64(b + 80) + 2 * n * 8); }
u64 name_len(u64 b, u64 n) { return base.load64(base.load64(b + 80) + (2 * n + 1) * 8); }
u64 class_n(u64 b, u64 o) { return obj_word(b, o, 0); }
u64 first_field(u64 b, u64 o) { return obj_word(b, o, 1); }
u64 nfields(u64 b, u64 o) { return obj_word(b, o, 2); }

bool name_is(u64 b, u64 n, str t) {
    if (name_len(b, n) != u64(t.len)) return false;
    u64 p = name_at(b, n);
    for (usize i = 0; i < t.len; i++) {
        if (base.load8(p + u64(i)) != t[i]) return false;
    }
    return true;
}
bool class_is(u64 b, u64 o, str t) { return name_is(b, class_n(b, o), t); }
// A CF string of name n (+1).
u64 name_string(u64 b, u64 n) { return string.from_bytes(name_at(b, n), usize(name_len(b, n)), string.ENC_UTF8); }
// The field of object o whose key is key (bytes p, n), or ~0.
u64 field_named(u64 b, u64 o, u64 p, u64 n) {
    u64 f0 = first_field(b, o);
    for (u64 i = 0; i < nfields(b, o); i++) {
        u64 kn = field_word(b, f0 + i, 0);
        if (name_len(b, kn) != n) continue;
        u64 q = name_at(b, kn);
        bool same = true;
        for (u64 j = 0; j < n && same; j++) same = base.load8(q + j) == base.load8(p + j);
        if (same) return f0 + i;
    }
    return 0xffffffffffffffff;
}
u64 field_str(u64 b, u64 o, str key) {
    unsafe { return field_named(b, o, u64(usize(addr(key.as_ptr()))), u64(key.len)); }
}

// ---- the coder ------------------------------------------------------------------------------

// isa; +8 the graph; +16 the objects made (u64 each, retained); +24 their
// states (u8 each: 0 not made, 1 a collection being made, 2 made, 3
// being initialized, 4 read by its owner); +32 the fields asked for (u8 each); +40 the object
// being decoded + 1 (0: none); +48 flags; +56 the failure (CF string,
// +1); +64 the owner (retained); +72 the depth; +80 the root entry (File's
// Owner) + 1.
constexpr u32 D_SIZE = 88;
constexpr u64 D_FAILED = 1;
constexpr u64 D_RECORD = 2;
static u64 DECODER = 0;
static u64 DATA_CLASS = 0;
static u64 CONNECTION_CLASS = 0;
u64 decoder_class() { unsafe { return DECODER; } }
u64 data_class() { unsafe { return DATA_CLASS; } }
u64 connection_class() { unsafe { return CONNECTION_CLASS; } }

u64 rd(u64 o, u64 off) { return classes.rd(o + off); }
void wr(u64 o, u64 off, u64 v) { classes.wr(o + off, v); }
u64 graph(u64 d) { return rd(d, 8); }
u64 slot(u64 d, u64 o) { return base.load64(rd(d, 16) + o * 8); }
void set_slot(u64 d, u64 o, u64 v) { base.store64(rd(d, 16) + o * 8, v); }
u8 state(u64 d, u64 o) { return base.load8(rd(d, 24) + o); }
void set_state(u64 d, u64 o, u8 s) { base.store8(rd(d, 24) + o, s); }
void ask(u64 d, u64 f) { base.store8(rd(d, 32) + f, 1); }
bool asked(u64 d, u64 f) { return base.load8(rd(d, 32) + f) != 0; }
bool failed(u64 d) { return (rd(d, 48) & D_FAILED) != 0; }

u64 sel(str n) { return fbase.sel(n); }
u64 text(str a) { return string.from_str(a); }
bool is_text(u64 s, str t) {
    u64 x = string.from_str(t);
    bool r = string.equal(s, x);
    object.release(x);
    return r;
}
// "a" + b + "c" + d + "e" (b and d CF strings, may be 0; +1).
u64 text5(str a, u64 b, str c, u64 d2, str e) {
    u64 m = string.empty_mutable();
    string.append_str(m, a);
    if (b != 0) string.append(m, b);
    string.append_str(m, c);
    if (d2 != 0) string.append(m, d2);
    string.append_str(m, e);
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return r;
}
// Fails the decoding with why (+1, consumed): logged once, kept.
void fail(u64 d, u64 why) {
    if (failed(d)) {
        object.release(why);
        return;
    }
    wr(d, 48, rd(d, 48) | D_FAILED);
    wr(d, 56, why);
    buf.Buf t = buf.make();
    string.utf8(why, &mut t);
    log.error("nib: {}", buf.view(&t));
    buf.release(&mut t);
}
void fail_str(u64 d, str why) { fail(d, text(why)); }
// The class name of object o (+1).
u64 cname(u64 d, u64 o) { return name_string(graph(d), class_n(graph(d), o)); }

u64 class_named_bytes(u64 p, u64 n) {
    buf.Buf b = buf.make();
    buf.bytes(&mut b, p, usize(n));
    buf.byte(&mut b, 0);
    u64 c = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    return c;
}
u64 class_named(u64 s) {
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    buf.byte(&mut b, 0);
    u64 c = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    return c;
}
bool is_kind(u64 c, u64 of) {
    u64 k = c;
    u32 guard = 0;
    while (k != 0 && guard < 1000) {
        if (k == of) return true;
        k = classes.superclass(k);
        guard++;
    }
    return false;
}
bool has_instance_method(u64 c, u64 sl) {
    classes.LOCK.lock();
    u64 m = classes.find_method(c, sl);
    classes.LOCK.unlock();
    return m != 0;
}
u64 class_name_of(u64 c) {
    u64 p = api.quasar_class_getName(c);
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    return string.from_bytes(p, n, string.ENC_UTF8);
}

// ---- values ---------------------------------------------------------------------------------

// The object (+0, kept by the coder) for a value of kind k (a, b), or 0.
u64 value(u64 d, u64 k, u64 a, u64 b) {
    u64 g = graph(d);
    if (k == nib.V_NIL) return 0;
    if (k == nib.V_REF) return decode_index(d, a);
    u64 v = 0;
    if (k == nib.V_BOOL) {
        v = a != 0 ? number.true_obj() : number.false_obj();
        object.retain(v);
    } else if (k == nib.V_INT) {
        v = number.make_int(base.int64(a));
    } else if (k == nib.V_REAL) {
        v = number.make_double(bitcast::<f64>(a));
    } else if (k == nib.V_DATA) {
        v = cfdata.quasar_CFDataCreate(0, base.load64(g + 88) + a, base.int64(b));
    } else if (k == nib.V_STRING) {
        v = string.from_bytes(base.load64(g + 88) + a, usize(b), string.ENC_UTF8);
    } else {
        fail_str(d, "a list where an object or a value belongs");
        return 0;
    }
    return fbase.ar(v);
}

// The elements (+1 CF array) of list field f, none of them nil; 0 on a
// failure.
// The classes of the entries their owner reads (registered by the
// modules that read them: NSPopUpButtonCell, NSImageCell, ...).
static u64[16] OWNED_NAMES = {};
static u64[16] OWNED_LENS = {};
static u32 NOWNED = 0;
static u64 OWNED_MARK = 0;
public void owned_class_name(str<'static> name) {
    unsafe {
        if (NOWNED >= 16) return;
        OWNED_NAMES[usize(NOWNED)] = u64(usize(addr(name.as_ptr())));
        OWNED_LENS[usize(NOWNED)] = u64(name.len);
        NOWNED++;
    }
}
bool owned_class(u64 g, u64 o) {
    u64 n = class_n(g, o);
    unsafe {
        for (u32 i = 0; i < NOWNED; i++) {
            if (name_len(g, n) != OWNED_LENS[usize(i)]) continue;
            bool same = true;
            for (u64 j = 0; j < OWNED_LENS[usize(i)] && same; j++) same = base.load8(name_at(g, n) + j) == base.load8(OWNED_NAMES[usize(i)] + j);
            if (same) return true;
        }
    }
    return false;
}
// The placeholder (kept for the process) for such an entry in the records.
u64 owned_mark() {
    unsafe {
        if (OWNED_MARK == 0) OWNED_MARK = string.from_str("(an entry its owner reads)");
        return OWNED_MARK;
    }
}

u64 elements(u64 d, u64 f) {
    u64 g = graph(d);
    if (field_word(g, f, 1) != nib.V_LIST) {
        fail_str(d, "a collection whose elements are not a list");
        return 0;
    }
    // The nib's own records are this collection's elements, not those of
    // collections inside it.
    bool rec = (rd(d, 48) & D_RECORD) != 0;
    wr(d, 48, rd(d, 48) & ~D_RECORD);
    u64 r = record_elements(d, f, rec);
    if (rec) wr(d, 48, rd(d, 48) | D_RECORD);
    return r;
}
u64 record_elements(u64 d, u64 f, bool rec) {
    u64 g = graph(d);
    u64 first = field_word(g, f, 2);
    u64 n = field_word(g, f, 3);
    u64 r = array.make(object.array_callbacks(), true);
    for (u64 i = 0; i < n; i++) {
        bool is_ref = item_word(g, first + i, 0) == nib.V_REF;
        // An entry its owner reads, listed in the nib's own records: not
        // decoded here (its owner reads it); object_data drops its pair.
        if (rec && is_ref && item_word(g, first + i, 1) < g_objects(g) && owned_class(g, item_word(g, first + i, 1))) {
            array.append(r, owned_mark());
            continue;
        }
        u64 v = value(d, item_word(g, first + i, 0), item_word(g, first + i, 1), item_word(g, first + i, 2));
        if (failed(d)) {
            object.release(r);
            return 0;
        }
        // File's Owner when the nib is loaded for no owner: NSNull in the
        // nib's own records (NSObjectsKeys, NSObjectsValues), which A9d reads.
        if (v == 0 && rec && is_ref && item_word(g, first + i, 1) + 1 == rd(d, 80)) v = number.null_obj();
        if (v == 0) {
            fail_str(d, "a collection holding nil");
            object.release(r);
            return 0;
        }
        array.append(r, v);
    }
    return r;
}

bool named(u64 g, u64 o, str t) { return class_is(g, o, t); }

// A collection object o (+1), or 0 when o is not one.
u64 collection(u64 d, u64 o, bool& is_one) {
    u64 g = graph(d);
    bool arr = named(g, o, "NSArray") || named(g, o, "NSMutableArray");
    bool st = named(g, o, "NSSet") || named(g, o, "NSMutableSet");
    bool dict = named(g, o, "NSDictionary") || named(g, o, "NSMutableDictionary");
    *is_one = arr || st || dict;
    if (!*is_one) return 0;
    bool m = named(g, o, "NSMutableArray") || named(g, o, "NSMutableSet") || named(g, o, "NSMutableDictionary");
    u64 fo = field_str(g, o, "NS.objects");
    u64 fk = field_str(g, o, "NS.keys");
    if (fo == 0xffffffffffffffff || (dict != (fk != 0xffffffffffffffff)) || nfields(g, o) != (dict ? 2 : 1)) {
        fail_str(d, "a collection whose fields are not its elements");
        return 0;
    }
    ask(d, fo);
    if (dict) ask(d, fk);
    u64 items = elements(d, fo);
    if (items == 0) return 0;
    if (arr) {
        if (m) return items;
        u64 r = array.quasar_CFArrayCreateCopy(0, items);
        object.release(items);
        return r;
    }
    if (st) {
        u64 r = set.create(base.TYPE_SET, 0, 0, object.key_callbacks(), true);
        for (i64 i = 0; i < array.count(items); i++) set.add(r, array.value(items, i));
        object.release(items);
        if (m) return r;
        u64 f = set.copy(r, false);
        object.release(r);
        return f;
    }
    u64 ks = elements(d, fk);
    if (ks == 0) {
        object.release(items);
        return 0;
    }
    if (array.count(ks) != array.count(items)) {
        object.release(items);
        object.release(ks);
        fail_str(d, "a dictionary whose keys and objects do not pair up");
        return 0;
    }
    u64 r = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    for (i64 i = 0; i < array.count(ks); i++) dictionary.quasar_CFDictionarySetValue(r, array.value(ks, i), array.value(items, i));
    object.release(items);
    object.release(ks);
    if (m) return r;
    u64 f = dictionary.quasar_CFDictionaryCreateCopy(0, r);
    object.release(r);
    return f;
}

// ---- keys Quasar reads and does not apply ------------------------------------------------------

// "Class Key", for the classes whose decoding is in this module; the AppKit
// classes' entries are added by their parts of A9c (NIBS.md lists them).
str<'static> accepted_entry(u32 i) {
    switch (i) {
        // Interface Builder's record of a custom class's module.
        case 0: return "NSCustomObject IBClassReference";
        case 1: return "NSClassSwapper IBClassReference";
        // Accessibility (left out, §2) and the object ids (Interface
        // Builder's numbering of the objects; the order of loading comes
        // from the objects themselves).
        case 2: return "NSIBObjectData NSAccessibilityConnectors";
        case 3: return "NSIBObjectData NSAccessibilityOidsKeys";
        case 4: return "NSIBObjectData NSAccessibilityOidsValues";
        case 5: return "NSIBObjectData NSOidsKeys";
        case 6: return "NSIBObjectData NSOidsValues";
        // Storyboard segues' selector (nil in every studied nib).
        case 7: return "NSNibOutletConnector NSChildControllerCreationSelectorName";
        // The version of the binding connector's encoding.
        case 8: return "NSNibBindingConnector NSNibBindingConnectorVersion";
        // The font update version of the system (the root).
        case 9: return "NSObject IB.systemFontUpdateVersion";
        default: return "";
    }
}
constexpr u32 ACCEPTED = 10;

// Extra entries registered by the AppKit modules (A9c2–A9c4): a table of
// static strings.
static u64[512] EXTRA = {};
static u32 NEXTRA = 0;
static u64[512] EXTRA_LEN = {};
public void accept(str<'static> entry) {
    unsafe {
        if (NEXTRA >= 512) return;
        EXTRA[usize(NEXTRA)] = u64(usize(addr(entry.as_ptr())));
        EXTRA_LEN[usize(NEXTRA)] = u64(entry.len);
        NEXTRA++;
    }
}

// Whether entry "C K" names class name cn (CF string) and key bytes (p, n).
bool entry_matches(u64 ep, u64 en, u64 cb, u64 cn, u64 p, u64 n) {
    if (en != cn + 1 + n) return false;
    for (u64 i = 0; i < cn; i++) {
        if (base.load8(ep + i) != base.load8(cb + i)) return false;
    }
    if (base.load8(ep + cn) != 32) return false;
    for (u64 i = 0; i < n; i++) {
        if (base.load8(ep + cn + 1 + i) != base.load8(p + i)) return false;
    }
    return true;
}
bool accepted_for(u64 cb, u64 cn, u64 p, u64 n) {
    for (u32 i = 0; i < ACCEPTED; i++) {
        str e = accepted_entry(i);
        unsafe {
            if (entry_matches(u64(usize(addr(e.as_ptr()))), u64(e.len), cb, cn, p, n)) return true;
        }
    }
    unsafe {
        for (u32 i = 0; i < NEXTRA; i++) {
            if (entry_matches(EXTRA[usize(i)], EXTRA_LEN[usize(i)], cb, cn, p, n)) return true;
        }
    }
    return false;
}
// Whether key (bytes p, n) is accepted for the class named by graph name
// en (the entry's own class) or for class c and its superclasses.
bool accepted(u64 d, u64 en, u64 c, u64 p, u64 n) {
    u64 g = graph(d);
    if (accepted_for(name_at(g, en), name_len(g, en), p, n)) return true;
    u64 k = c;
    u32 guard = 0;
    while (k != 0 && guard < 64) {
        u64 cp = api.quasar_class_getName(k);
        u64 cl = 0;
        while (base.load8(cp + cl) != 0) cl++;
        if (accepted_for(cp, cl, p, n)) return true;
        k = classes.superclass(k);
        guard++;
    }
    return false;
}
// After object o (of class c, 0 for the nib's own entries) is decoded:
// every key asked for or accepted.
void check_keys(u64 d, u64 o, u64 c) {
    if (failed(d)) return;
    u64 g = graph(d);
    u64 f0 = first_field(g, o);
    for (u64 i = 0; i < nfields(g, o); i++) {
        u64 f = f0 + i;
        if (asked(d, f)) continue;
        u64 kn = field_word(g, f, 0);
        if (accepted(d, class_n(g, o), c, name_at(g, kn), name_len(g, kn))) continue;
        u64 cn = cname(d, o);
        u64 kt = name_string(g, kn);
        fail(d, text5("class ", cn, ": key ", kt, " is not read"));
        object.release(cn);
        object.release(kt);
        return;
    }
}

// ---- entries decoded by AppKit's modules -------------------------------------------------------

// A nib entry that is not a class (NSCustomView, NSCustomResource) is
// decoded by the function its module registers: u64 f(u64 coder) gives
// the object (+1, or 0 with or without a failure), reading the entry's
// keys through the coder.
static u64[16] HOOK_NAMES = {};
static u64[16] HOOK_LENS = {};
static u64[16] HOOKS = {};
static u32 NHOOKS = 0;
public void hook(str<'static> entry, u64 f) {
    unsafe {
        if (NHOOKS >= 16) return;
        HOOK_NAMES[usize(NHOOKS)] = u64(usize(addr(entry.as_ptr())));
        HOOK_LENS[usize(NHOOKS)] = u64(entry.len);
        HOOKS[usize(NHOOKS)] = f;
        NHOOKS++;
    }
}
u64 hook_for(u64 g, u64 o) {
    u64 n = class_n(g, o);
    unsafe {
        for (u32 i = 0; i < NHOOKS; i++) {
            if (name_len(g, n) != HOOK_LENS[usize(i)]) continue;
            bool same = true;
            for (u64 j = 0; j < HOOK_LENS[usize(i)] && same; j++) same = base.load8(name_at(g, n) + j) == base.load8(HOOK_NAMES[usize(i)] + j);
            if (same) return HOOKS[usize(i)];
        }
    }
    return 0;
}
extern "C" u64 quasar_nib_hook_stub(u64 c) { return 0; }
u64 run_hook(u64 d, u64 o, u64 f) {
    @callconv(c) u64 fn(u64) call = quasar_nib_hook_stub;
    u64 saved = rd(d, 40);
    wr(d, 40, o + 1);
    u64 r = 0;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut call)) = f;
        r = call(d);
    }
    wr(d, 40, saved);
    check_keys(d, o, r != 0 ? classes.isa(r) : 0);
    return r;
}

// A hook's object for the entry it decodes, made before the hook reads the
// rest of the entry, so that the entry's own objects can refer back to it
// (a custom view's constraints name the view), as references to an
// object whose -initWithCoder: is running do.
public void hook_object(u64 c, u64 v) {
    if (!is_nib_coder(c) || rd(c, 40) == 0 || v == 0) return;
    u64 o = rd(c, 40) - 1;
    set_slot(c, o, v);
    set_state(c, o, 3);
}

// Whether c is the nib coder.
public bool is_nib_coder(u64 c) { return c != 0 && classes.isa(c) == decoder_class(); }
// Fails the decoding with why when c is the nib coder (an AppKit class
// that finds a value it cannot read); other coders are not changed.
public void coder_fail(u64 c, str why) {
    if (is_nib_coder(c)) fail_str(c, why);
}
public void coder_fail_text(u64 c, u64 why) {
    if (is_nib_coder(c)) {
        object.retain(why);
        fail(c, why);
    }
}
// ---- entries their owner reads (AD-13) --------------------------------------------------------
//
// Some entries are read by the object that holds them, as part of it: the
// cells of controls that keep their state themselves in Quasar (NSImageView,
// NSPopUpButton), segmented cells' segments (A13c), a button's
// NSButtonImageSource, a number formatter's rounding handler. Such an
// entry becomes no object (state 4); a second reference to it fails.

// The entry (+ 1) that key of the entry being decoded refers to; 0 when
// the key is absent or nil. A value that is not a reference fails.
public u64 owned_entry(u64 c, str key) {
    if (!is_nib_coder(c) || failed(c)) return 0;
    u64 cur = rd(c, 40);
    if (cur == 0) return 0;
    u64 g = graph(c);
    u64 f = field_str(g, cur - 1, key);
    if (f == 0xffffffffffffffff) return 0;
    ask(c, f);
    u64 k = field_word(g, f, 1);
    if (k == nib.V_NIL) return 0;
    if (k != nib.V_REF || field_word(g, f, 2) >= g_objects(g)) {
        u64 cn = cname(c, cur - 1);
        u64 kt = string.from_str(key);
        fail(c, text5("class ", cn, ": ", kt, " is not a reference to an entry"));
        object.release(cn);
        object.release(kt);
        return 0;
    }
    return field_word(g, f, 2) + 1;
}
// Takes entry e (+ 1) for its owner: it must not have been made or taken.
bool take(u64 c, u64 e) {
    u8 st = state(c, e - 1);
    if (st != 0) {
        u64 cn = cname(c, e - 1);
        fail(c, text5("class ", cn, ": an entry its owner reads is referenced more than once", 0, ""));
        object.release(cn);
        return false;
    }
    set_state(c, e - 1, 4);
    return true;
}
// The number of elements of array entry e (+ 1), which the owner takes;
// 0 on a failure (see failed through coder_failed).
public u64 owned_count(u64 c, u64 e) {
    if (!is_nib_coder(c) || failed(c) || e == 0) return 0;
    u64 g = graph(c);
    u64 o = e - 1;
    if (!named(g, o, "NSArray") && !named(g, o, "NSMutableArray")) {
        u64 cn = cname(c, o);
        fail(c, text5("class ", cn, " where an array of entries belongs", 0, ""));
        object.release(cn);
        return 0;
    }
    u64 fo = field_str(g, o, "NS.objects");
    if (fo == 0xffffffffffffffff || nfields(g, o) != 1 || field_word(g, fo, 1) != nib.V_LIST) {
        fail_str(c, "a collection whose fields are not its elements");
        return 0;
    }
    if (!take(c, e)) return 0;
    ask(c, fo);
    return field_word(g, fo, 3);
}
// Element i of array entry e (+ 1): the entry it refers to (+ 1), or 0
// with a failure.
public u64 owned_element(u64 c, u64 e, u64 i) {
    if (!is_nib_coder(c) || failed(c) || e == 0) return 0;
    u64 g = graph(c);
    u64 fo = field_str(g, e - 1, "NS.objects");
    if (fo == 0xffffffffffffffff || i >= field_word(g, fo, 3)) return 0;
    u64 it = field_word(g, fo, 2) + i;
    if (item_word(g, it, 0) != nib.V_REF || item_word(g, it, 1) >= g_objects(g)) {
        fail_str(c, "an array of entries holding a value");
        return 0;
    }
    return item_word(g, it, 1) + 1;
}
extern "C" void quasar_nib_owned_stub(u64 c, u64 arg) {}
// Reads entry e (+ 1), of class cls, as part of the object being decoded:
// f(coder, arg) asks for its keys; then its keys are checked. A class
// swapper (a program's subclass of cls) fails: cls is not a class Quasar
// has. False on a failure.
public bool owned_read(u64 c, u64 e, str cls, u64 f, u64 arg) {
    if (!is_nib_coder(c) || failed(c) || e == 0) return false;
    u64 g = graph(c);
    u64 o = e - 1;
    if (named(g, o, "NSClassSwapper")) {
        u64 n = own_string(c, o, "NSClassName");
        u64 orig = own_string(c, o, "NSOriginalClassName");
        if (failed(c)) return false;
        fail(c, text5("class ", n, " (a subclass of ", orig, ") is not available"));
        return false;
    }
    if (!named(g, o, cls)) {
        u64 cn = cname(c, o);
        u64 want = string.from_str(cls);
        fail(c, text5("class ", cn, " where ", want, " belongs"));
        object.release(cn);
        object.release(want);
        return false;
    }
    if (!take(c, e)) return false;
    u64 saved = rd(c, 40);
    wr(c, 40, e);
    @callconv(c) void fn(u64, u64) call = quasar_nib_owned_stub;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut call)) = f;
        call(c, arg);
    }
    wr(c, 40, saved);
    check_keys(c, o, 0);
    return !failed(c);
}
// Whether entry e (+ 1) is of class cls.
public bool owned_is(u64 c, u64 e, str cls) {
    if (!is_nib_coder(c) || e == 0) return false;
    return named(graph(c), e - 1, cls);
}
// The class named s (a string), or 0.
public u64 class_for_name(u64 s) { return class_named(s); }
// Whether the decoding has failed (c the nib coder).
public bool coder_failed(u64 c) { return is_nib_coder(c) && failed(c); }
// The class name of the entry being decoded (+1), for messages.
public u64 entry_class_name(u64 c) {
    if (!is_nib_coder(c) || rd(c, 40) == 0) return 0;
    return cname(c, rd(c, 40) - 1);
}

// ---- objects --------------------------------------------------------------------------------

// The field of the object being decoded for key (a CF string), asked for;
// ~0 when it has none.
u64 current_field(u64 d, u64 key) {
    u64 cur = rd(d, 40);
    if (cur == 0 || key == 0 || failed(d)) return 0xffffffffffffffff;
    buf.Buf b = buf.make();
    string.utf8(key, &mut b);
    u64 f = field_named(graph(d), cur - 1, b.p, u64(b.len));
    buf.release(&mut b);
    if (f != 0xffffffffffffffff) ask(d, f);
    return f;
}
// The value of field f as an object (+0).
u64 field_value(u64 d, u64 f) {
    u64 g = graph(d);
    return value(d, field_word(g, f, 1), field_word(g, f, 2), field_word(g, f, 3));
}
// Field key of object o as an object (+0), asked for; 0 when absent.
u64 own(u64 d, u64 o, str key) {
    u64 f = field_str(graph(d), o, key);
    if (f == 0xffffffffffffffff) return 0;
    ask(d, f);
    return field_value(d, f);
}
// A string field of object o (+0), or 0 (a failure when it is there and not
// a string).
u64 own_string(u64 d, u64 o, str key) {
    u64 v = own(d, o, key);
    if (v != 0 && base.type_of(v) != base.TYPE_STRING) {
        u64 cn = cname(d, o);
        fail(d, text5("class ", cn, ": ", 0, "a class name that is not a string"));
        object.release(cn);
        return 0;
    }
    return v;
}

// Sends -initWithCoder: to a new object of class c for entry o; the
// result (+1) or 0.
u64 init_with_coder(u64 d, u64 o, u64 c) {
    if (dispatch.responds(c, sel("alloc")) == 0 || !has_instance_method(c, sel("initWithCoder:"))) {
        u64 cn = class_name_of(c);
        fail(d, text5("class ", cn, " does not decode itself", 0, ""));
        object.release(cn);
        return 0;
    }
    u64 a = fbase.send0(c, sel("alloc"));
    set_slot(d, o, a);
    set_state(d, o, 3);
    u64 saved = rd(d, 40);
    wr(d, 40, o + 1);
    u64 r = fbase.send1(a, sel("initWithCoder:"), d);
    wr(d, 40, saved);
    if (r == 0 && !failed(d)) {
        u64 cn = class_name_of(c);
        fail(d, text5("class ", cn, ": -initWithCoder: returned nil", 0, ""));
        object.release(cn);
    }
    return r;
}

// The object (+1) for entry o, or 0.
u64 decode_entry(u64 d, u64 o) {
    u64 g = graph(d);
    bool coll = false;
    u64 r = collection(d, o, &mut coll);
    if (coll) return r;
    if (named(g, o, "NSMutableString")) {
        u64 v = own(d, o, "NS.string");
        if (v == 0 || base.type_of(v) != base.TYPE_STRING || nfields(g, o) != 1) {
            fail_str(d, "an NSMutableString without NS.string");
            return 0;
        }
        u64 m = string.empty_mutable();
        string.append(m, v);
        return m;
    }
    if (named(g, o, "NSNull")) {
        object.retain(number.null_obj());
        return number.null_obj();
    }
    if (named(g, o, "NSIBObjectData")) return object_data(d, o);
    if (named(g, o, "NSNibOutletConnector")) return connection(d, o, 1);
    if (named(g, o, "NSNibControlConnector")) return connection(d, o, 2);
    if (named(g, o, "NSNibConnector")) return connection(d, o, 3);
    if (named(g, o, "NSNibBindingConnector")) return connection(d, o, 4);
    if (named(g, o, "NSIBUserDefinedRuntimeAttributesConnector")) return connection(d, o, 5);
    if (named(g, o, "NSIBHelpConnector")) return connection(d, o, 6);
    if (named(g, o, "NSCustomObject")) {
        u64 n = own_string(d, o, "NSClassName");
        if (failed(d)) return 0;
        if (n == 0) {
            fail_str(d, "a custom object without NSClassName");
            return 0;
        }
        check_keys(d, o, 0);
        if (failed(d)) return 0;
        // The root is File's Owner, the object the nib is loaded for.
        if (rd(d, 80) == o + 1) {
            u64 w = rd(d, 64);
            if (w != 0) fbase.retain(w);
            return w;
        }
        u64 c = class_named(n);
        if (is_text(n, "NSApplication")) {
            u64 app = fbase.send0(c, sel("sharedApplication"));
            if (app != 0) fbase.retain(app);
            return app;
        }
        if (c == 0) {
            fail(d, text5("class ", n, " (a custom object) is not available", 0, ""));
            return 0;
        }
        u64 a = fbase.send0(c, sel("alloc"));
        u64 v = fbase.send0(a, sel("init"));
        if (v == 0) fail(d, text5("class ", n, ": -init returned nil", 0, ""));
        return v;
    }
    if (named(g, o, "NSClassSwapper")) {
        u64 n = own_string(d, o, "NSClassName");
        u64 orig = own_string(d, o, "NSOriginalClassName");
        if (failed(d)) return 0;
        if (n == 0 || orig == 0) {
            fail_str(d, "a class swapper without NSClassName and NSOriginalClassName");
            return 0;
        }
        u64 c = class_named(n);
        u64 oc = class_named(orig);
        if (oc == 0) {
            fail(d, text5("class ", orig, " is not available", 0, ""));
            return 0;
        }
        if (c == 0) {
            fail(d, text5("class ", n, " (a subclass of ", orig, ") is not available"));
            return 0;
        }
        if (!is_kind(c, oc)) {
            fail(d, text5("class ", n, " is not a subclass of ", orig, ""));
            return 0;
        }
        u64 v = init_with_coder(d, o, c);
        check_keys(d, o, oc);
        return v;
    }
    u64 hk = hook_for(g, o);
    if (hk != 0) return run_hook(d, o, hk);
    if (named(g, o, "NSObject") && o == g_root(g)) {
        fail_str(d, "a reference to the nib's root");
        return 0;
    }
    u64 cn = cname(d, o);
    u64 c = class_named(cn);
    if (c == 0) {
        fail(d, text5("class ", cn, " is not available", 0, ""));
        object.release(cn);
        return 0;
    }
    object.release(cn);
    u64 v = init_with_coder(d, o, c);
    check_keys(d, o, c);
    return v;
}

// The object (+0, kept by the coder) for entry o, or 0.
public u64 decode_index(u64 d, u64 o) {
    if (failed(d)) return 0;
    u64 g = graph(d);
    if (o >= g_objects(g)) {
        fail_str(d, "a reference to an object that does not exist");
        return 0;
    }
    u8 st = state(d, o);
    if (st == 2 || st == 3) return slot(d, o);
    if (st == 1) {
        fail_str(d, "a collection that contains itself");
        return 0;
    }
    if (st == 4) {
        u64 cn = cname(d, o);
        fail(d, text5("class ", cn, ": an entry its owner reads is referenced more than once", 0, ""));
        object.release(cn);
        return 0;
    }
    u64 depth = rd(d, 72);
    if (depth >= u64(MAX_DEPTH)) {
        fail_str(d, "objects nested deeper than 512 levels");
        return 0;
    }
    wr(d, 72, depth + 1);
    set_state(d, o, 1);
    u64 r = decode_entry(d, o);
    wr(d, 72, depth);
    set_slot(d, o, r);
    set_state(d, o, 2);
    return failed(d) ? 0 : r;
}

// ---- the nib's records ------------------------------------------------------------------------

// _QuasarNibConnection: isa; +8 kind (1 outlet, 2 action, 3 connector, 4
// binding, 5 runtime attributes, 6 help); +16 source; +24 destination
// (the object, for runtime attributes); +32 label (for runtime attributes:
// the key paths); +40 binding (the values); +48 key path (help: file);
// +56 options (help: marker); +64 previous connector. Objects retained.
constexpr u32 C_SIZE = 72;
public constexpr u64 OUTLET = 1;
public constexpr u64 ACTION = 2;
public constexpr u64 CONNECTOR = 3;
public constexpr u64 BINDING = 4;
public constexpr u64 RUNTIME_ATTRIBUTES = 5;
public constexpr u64 HELP = 6;

void keep(u64 r, u64 off, u64 v) {
    if (v != 0) fbase.retain(v);
    wr(r, off, v);
}
u64 connection(u64 d, u64 o, u64 kind) {
    u64 r = nsobject.create(connection_class(), 0);
    wr(r, 8, kind);
    if (kind == RUNTIME_ATTRIBUTES) {
        keep(r, 24, own(d, o, "NSObject"));
        keep(r, 32, own(d, o, "NSKeyPaths"));
        keep(r, 40, own(d, o, "NSValues"));
    } else if (kind == HELP) {
        keep(r, 24, own(d, o, "NSDestination"));
        keep(r, 48, own(d, o, "NSFile"));
        keep(r, 56, own(d, o, "NSMarker"));
    } else {
        keep(r, 16, own(d, o, "NSSource"));
        keep(r, 24, own(d, o, "NSDestination"));
        keep(r, 32, own(d, o, "NSLabel"));
        if (kind == BINDING) {
            keep(r, 40, own(d, o, "NSBinding"));
            keep(r, 48, own(d, o, "NSKeyPath"));
            keep(r, 56, own(d, o, "NSOptions"));
            keep(r, 64, own(d, o, "NSPreviousConnector"));
        }
    }
    check_keys(d, o, 0);
    if (failed(d)) {
        fbase.release(r);
        return 0;
    }
    return r;
}
extern "C" void quasar_QuasarNibConnection_dealloc(u64 r, u64 cmd) {
    for (u64 off = 16; off < u64(C_SIZE); off = off + 8) {
        if (rd(r, off) != 0) fbase.release(rd(r, off));
    }
    nsobject.dispose(r);
}
public u64 connection_kind(u64 r) { return rd(r, 8); }
public u64 connection_source(u64 r) { return rd(r, 16); }
public u64 connection_destination(u64 r) { return rd(r, 24); }
public u64 connection_label(u64 r) { return rd(r, 32); }
public u64 connection_binding(u64 r) { return rd(r, 40); }
public u64 connection_key_path(u64 r) { return rd(r, 48); }
public u64 connection_options(u64 r) { return rd(r, 56); }
public u64 connection_previous(u64 r) { return rd(r, 64); }
// A help connector's file (NSFile) and marker (NSMarker).
public u64 connection_help_file(u64 r) { return rd(r, 48); }
public u64 connection_help_marker(u64 r) { return rd(r, 56); }
public bool is_connection(u64 r) { return r != 0 && fbase.kind_of(r, connection_class()); }

// _QuasarNibData: isa; +8 root (File's Owner); +16 connections; +24 the
// objects; +32 their parents; +40 the visible windows. Retained.
constexpr u32 R_SIZE = 48;
// Removes the pairs of the objects and parents records that name an entry
// its owner reads.
void drop_owned_pairs(u64 r) {
    u64 ks = rd(r, 24);
    u64 vs = rd(r, 32);
    bool any = false;
    for (i64 i = 0; i < array.count(ks); i++) any = any || array.value(ks, i) == owned_mark() || array.value(vs, i) == owned_mark();
    if (!any) return;
    u64 nk = array.make(object.array_callbacks(), true);
    u64 nv = array.make(object.array_callbacks(), true);
    for (i64 i = 0; i < array.count(ks); i++) {
        if (array.value(ks, i) == owned_mark() || array.value(vs, i) == owned_mark()) continue;
        array.append(nk, array.value(ks, i));
        array.append(nv, array.value(vs, i));
    }
    fbase.release(ks);
    fbase.release(vs);
    wr(r, 24, nk);
    wr(r, 32, nv);
}
u64 object_data(u64 d, u64 o) {
    u64 r = nsobject.create(data_class(), 0);
    u64 rf = field_str(graph(d), o, "NSRoot");
    if (rf == 0xffffffffffffffff || field_word(graph(d), rf, 1) != nib.V_REF) {
        fail_str(d, "NSIBObjectData without its root");
        fbase.release(r);
        return 0;
    }
    // The root's entry, so that decoding it gives the owner.
    wr(d, 80, field_word(graph(d), rf, 2) + 1);
    keep(r, 8, own(d, o, "NSRoot"));
    wr(d, 48, rd(d, 48) | D_RECORD);
    keep(r, 24, own(d, o, "NSObjectsKeys"));
    keep(r, 32, own(d, o, "NSObjectsValues"));
    wr(d, 48, rd(d, 48) & ~D_RECORD);
    keep(r, 16, own(d, o, "NSConnections"));
    keep(r, 40, own(d, o, "NSVisibleWindows"));
    check_keys(d, o, 0);
    u64 ks = rd(r, 24);
    u64 vs = rd(r, 32);
    if (!failed(d) && (ks == 0 || vs == 0 || base.type_of(ks) != base.TYPE_ARRAY || base.type_of(vs) != base.TYPE_ARRAY ||
                       array.count(ks) != array.count(vs))) {
        fail_str(d, "NSIBObjectData whose objects and parents do not pair up");
    }
    if (!failed(d)) drop_owned_pairs(r);
    u64 cs = rd(r, 16);
    if (!failed(d) && cs != 0) {
        bool ok = base.type_of(cs) == base.TYPE_ARRAY;
        for (i64 i = 0; ok && i < array.count(cs); i++) ok = is_connection(array.value(cs, i));
        if (!ok) fail_str(d, "NSConnections that are not all connectors");
    }
    if (failed(d)) {
        fbase.release(r);
        return 0;
    }
    return r;
}
extern "C" void quasar_QuasarNibData_dealloc(u64 r, u64 cmd) {
    for (u64 off = 8; off < u64(R_SIZE); off = off + 8) {
        if (rd(r, off) != 0) fbase.release(rd(r, off));
    }
    nsobject.dispose(r);
}
public u64 data_root(u64 r) { return rd(r, 8); }
public u64 data_connections(u64 r) { return rd(r, 16); }
public u64 data_objects(u64 r) { return rd(r, 24); }
public u64 data_parents(u64 r) { return rd(r, 32); }
public u64 data_visible_windows(u64 r) { return rd(r, 40); }

// ---- the coder's messages -------------------------------------------------------------------

extern "C" u8 quasar_QuasarNibDecoder_yes(u64 d, u64 cmd) { return 1; }
extern "C" u8 quasar_QuasarNibDecoder_no(u64 d, u64 cmd) { return 0; }
extern "C" u8 quasar_QuasarNibDecoder_containsValueForKey(u64 d, u64 cmd, u64 key) {
    return current_field(d, key) != 0xffffffffffffffff ? 1 : 0;
}
extern "C" u64 quasar_QuasarNibDecoder_decodeObject(u64 d, u64 cmd, u64 key) {
    u64 f = current_field(d, key);
    if (f == 0xffffffffffffffff) return 0;
    return field_value(d, f);
}
// Whether o is of class c or one of the classes in list cs (an array or
// a set of classes); a failure otherwise.
bool of_classes(u64 d, u64 o, u64 key, u64 cs, u64 c) {
    if (o == 0 || failed(d)) return true;
    u64 k = o == number.null_obj() ? 0 : classes.isa(o);
    if (c != 0 && is_kind(k, c)) return true;
    if (cs != 0) {
        u64 list = cs;
        bool made = false;
        if (base.type_of(cs) == base.TYPE_SET) {
            list = fbase.send0(cs, sel("allObjects"));
        }
        if (list != 0 && base.type_of(list) == base.TYPE_ARRAY) {
            for (i64 i = 0; i < array.count(list); i++) {
                if (is_kind(k, array.value(list, i))) return true;
            }
        }
    }
    u64 cn = class_name_of(k);
    fail(d, text5("the value for key ", key, " is of an unexpected class (", cn, ")"));
    object.release(cn);
    return false;
}
extern "C" u64 quasar_QuasarNibDecoder_decodeObjectOfClass(u64 d, u64 cmd, u64 c, u64 key) {
    u64 v = quasar_QuasarNibDecoder_decodeObject(d, cmd, key);
    return of_classes(d, v, key, 0, c) ? v : 0;
}
extern "C" u64 quasar_QuasarNibDecoder_decodeObjectOfClasses(u64 d, u64 cmd, u64 cs, u64 key) {
    u64 v = quasar_QuasarNibDecoder_decodeObject(d, cmd, key);
    return of_classes(d, v, key, cs, 0) ? v : 0;
}
// A scalar field: its kind and bits, or kind 0 when it is absent.
u64 scalar_kind(u64 d, u64 key, str what, u64& bits) {
    u64 f = current_field(d, key);
    if (f == 0xffffffffffffffff) return 0;
    u64 g = graph(d);
    u64 k = field_word(g, f, 1);
    *bits = field_word(g, f, 2);
    if (k != nib.V_BOOL && k != nib.V_INT && k != nib.V_REAL) {
        fail(d, text5("the value for key ", key, " is not ", 0, what));
        return 0;
    }
    return k;
}
extern "C" u8 quasar_QuasarNibDecoder_decodeBool(u64 d, u64 cmd, u64 key) {
    u64 bits = 0;
    u64 k = scalar_kind(d, key, "a boolean", &mut bits);
    if (k == nib.V_REAL) return bitcast::<f64>(bits) != 0.0 ? 1 : 0;
    return k != 0 && bits != 0 ? 1 : 0;
}
i64 int_of(u64 d, u64 key, i64 lo, i64 hi) {
    u64 bits = 0;
    u64 k = scalar_kind(d, key, "a number", &mut bits);
    if (k == 0) return 0;
    if (k == nib.V_BOOL) return i64(bits);
    if (k == nib.V_REAL) {
        f64 f = bitcast::<f64>(bits);
        if (f != f || f < f64(lo) || f > f64(hi)) {
            fail(d, text5("the value for key ", key, " does not fit the integer type", 0, ""));
            return 0;
        }
        return i64(f);
    }
    i64 x = base.int64(bits);
    if (x < lo || x > hi) {
        fail(d, text5("the value for key ", key, " does not fit the integer type", 0, ""));
        return 0;
    }
    return x;
}
constexpr i64 I64_MIN = -9223372036854775807 - 1;
extern "C" i32 quasar_QuasarNibDecoder_decodeInt(u64 d, u64 cmd, u64 key) { return i32(int_of(d, key, -2147483648, 2147483647)); }
extern "C" i64 quasar_QuasarNibDecoder_decodeInt64(u64 d, u64 cmd, u64 key) { return int_of(d, key, I64_MIN, 9223372036854775807); }
f64 real_of(u64 d, u64 key) {
    u64 bits = 0;
    u64 k = scalar_kind(d, key, "a number", &mut bits);
    if (k == nib.V_REAL) return bitcast::<f64>(bits);
    if (k == nib.V_INT) return f64(base.int64(bits));
    if (k == nib.V_BOOL) return f64(bits);
    return 0.0;
}
extern "C" f64 quasar_QuasarNibDecoder_decodeDouble(u64 d, u64 cmd, u64 key) { return real_of(d, key); }
extern "C" f32 quasar_QuasarNibDecoder_decodeFloat(u64 d, u64 cmd, u64 key) { return f32(real_of(d, key)); }
extern "C" u64 quasar_QuasarNibDecoder_decodeBytes(u64 d, u64 cmd, u64 key, u64 len) {
    if (len != 0) base.store64(len, 0);
    u64 f = current_field(d, key);
    if (f == 0xffffffffffffffff) return 0;
    u64 g = graph(d);
    if (field_word(g, f, 1) != nib.V_DATA) {
        fail(d, text5("the value for key ", key, " is not bytes", 0, ""));
        return 0;
    }
    if (len != 0) base.store64(len, field_word(g, f, 3));
    return base.load64(g + 88) + field_word(g, f, 2);
}
extern "C" void quasar_QuasarNibDecoder_dealloc(u64 d, u64 cmd) {
    u64 g = graph(d);
    if (g != 0) {
        for (u64 o = 0; o < g_objects(g); o++) {
            u64 v = slot(d, o);
            if (v != 0 && state(d, o) == 2) fbase.release(v);
        }
        base.mem_free(rd(d, 16));
        base.mem_free(rd(d, 24));
        base.mem_free(rd(d, 32));
        thaw(g);
    }
    if (rd(d, 56) != 0) object.release(rd(d, 56));
    if (rd(d, 64) != 0) fbase.release(rd(d, 64));
    nsobject.dispose(d);
}

// ---- decoding a nib -------------------------------------------------------------------------

// Reads the nib in bytes (p, n) and decodes its objects for owner (File's
// Owner; may be 0). Returns the _QuasarNibData record (+1), or 0 with the
// failure (+1 CF string) at *why.
public u64 decode(u64 p, u64 n, u64 owner, u64& why) {
    *why = 0;
    nib.Graph g = nib.empty_graph();
    unsafe { g = nib.read(slice_from_raw(ptr_from_addr::<u8>(usize(p)), usize(n))); }
    if (!g.ok) {
        u64 m = string.empty_mutable();
        string.append_str(m, "the nib cannot be read: ");
        string.append_str(m, g.error);
        string.append_str(m, " (at byte ");
        buf.Buf t = buf.make();
        buf.unsigned(&mut t, u64(g.error_at));
        string.append_str(m, buf.view(&t));
        buf.release(&mut t);
        string.append_str(m, ")");
        log.error("nib: the nib cannot be read: {} (at byte {})", g.error, g.error_at);
        *why = m;
        return 0;
    }
    u64 b = freeze(&g);
    u64 d = nsobject.create(decoder_class(), 0);
    u64 no = g_objects(b);
    wr(d, 8, b);
    wr(d, 16, base.mem_zalloc(usize(no * 8 + 8)));
    wr(d, 24, base.mem_zalloc(usize(no + 8)));
    wr(d, 32, base.mem_zalloc(usize(g_fields(b) + 8)));
    if (owner != 0) fbase.retain(owner);
    wr(d, 64, owner);
    // The root: IB.objectdata, an NSIBObjectData.
    u64 root = g_root(b);
    u64 rf = field_str(b, root, "IB.objectdata");
    u64 r = 0;
    if (!class_is(b, root, "NSObject") || rf == 0xffffffffffffffff || field_word(b, rf, 1) != nib.V_REF ||
        !class_is(b, field_word(b, rf, 2), "NSIBObjectData")) {
        fail_str(d, "the nib's root has no NSIBObjectData (IB.objectdata)");
    } else {
        ask(d, rf);
        check_keys(d, root, 0);
        r = decode_index(d, field_word(b, rf, 2));
        if (r != 0) fbase.retain(r);
    }
    if (failed(d)) {
        if (r != 0) fbase.release(r);
        r = 0;
        object.retain(rd(d, 56));
        *why = rd(d, 56);
    }
    fbase.release(d);
    return r;
}

public void install() {
    u64 coder = fbase.cls(fbase.NSCODER);

    u64 d = fbase.define("_QuasarNibDecoder", coder, 0, D_SIZE);
    unsafe { DECODER = d; }
    fbase.im(d, "allowsKeyedCoding", "c16@0:8", base.fn_addr(quasar_QuasarNibDecoder_yes));
    fbase.im(d, "requiresSecureCoding", "c16@0:8", base.fn_addr(quasar_QuasarNibDecoder_no));
    fbase.im(d, "containsValueForKey:", "c24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_containsValueForKey));
    fbase.im(d, "decodeObjectForKey:", "@24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeObject));
    fbase.im(d, "decodeObjectOfClass:forKey:", "@32@0:8#16@24", base.fn_addr(quasar_QuasarNibDecoder_decodeObjectOfClass));
    fbase.im(d, "decodeObjectOfClasses:forKey:", "@32@0:8@16@24", base.fn_addr(quasar_QuasarNibDecoder_decodeObjectOfClasses));
    fbase.im(d, "decodeBoolForKey:", "c24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeBool));
    fbase.im(d, "decodeIntForKey:", "i24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeInt));
    fbase.im(d, "decodeInt32ForKey:", "i24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeInt));
    fbase.im(d, "decodeInt64ForKey:", "q24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeInt64));
    fbase.im(d, "decodeIntegerForKey:", "q24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeInt64));
    fbase.im(d, "decodeDoubleForKey:", "d24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeDouble));
    fbase.im(d, "decodeFloatForKey:", "f24@0:8@16", base.fn_addr(quasar_QuasarNibDecoder_decodeFloat));
    fbase.im(d, "decodeBytesForKey:returnedLength:", "r*32@0:8@16^Q24", base.fn_addr(quasar_QuasarNibDecoder_decodeBytes));
    fbase.im(d, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarNibDecoder_dealloc));

    u64 root = nsobject.class_object();
    u64 r = fbase.define("_QuasarNibData", root, 0, R_SIZE);
    u64 c = fbase.define("_QuasarNibConnection", root, 0, C_SIZE);
    unsafe {
        DATA_CLASS = r;
        CONNECTION_CLASS = c;
    }
    fbase.im(r, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarNibData_dealloc));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarNibConnection_dealloc));
}
