// emulator.objc.classes: the Objective-C runtime's tables (docs/OBJC_RUNTIME.md
// §7, milestone O2): selectors, classes and their method tables, and
// method lookup.
//
// Classes are the compiler's class_t objects in guest memory (or ones the
// runtime makes). Their runtime state lives in a host block that the
// class's two cache words point to (OD-3): word 16 holds the block's
// address and word 24 the MAGIC tag; the compiler leaves them as
// `__objc_empty_cache` and 0 and only the runtime reads them. class_ro_t
// and the method lists stay as compiled.
//
// The block: word 0 is the class's method cache (below), read by the
// message senders' assembly without a lock; the State follows at offset
// BLOCK_STATE.
//
// A method cache (OD-5) is a table {mask, count, buckets[mask + 1]} of
// 16-byte buckets {selector, implementation}; a selector's home bucket is
// (selector >> 3) & mask, and a probe goes forward to the first empty
// bucket. The last bucket is always kept empty, so a probe never wraps.
// A table is only ever added to: the implementation is written before the
// selector, so a reader that sees a selector sees its implementation.
// A full table is replaced by a copy twice its size, published with one
// release store; a flush publishes the shared empty table. Replaced
// tables are kept until the process ends, since a reader may still be in
// one.
//
// A selector is the address of its name; sel_intern makes one address per
// name (the first seen), and the image registration rewrites every
// selector reference to it.
//
// Every table is guarded by one lock (LOCK). Guest code is never called
// while it is held: the callers (dispatch, api, images) take it around
// table work only.
@mode(controlled) module emulator.objc.classes;
import alloc.map.{Map};
import alloc.vec.{Vec};
import std.heap.{Heap};
import std.sync.{raw_mutex};
import emulator.core.text;
import emulator.macho.objc;

extern "C" {
    usize strlen(const u8* s);
}

// ---- memory -------------------------------------------------------------------------

public u64 rd(u64 a) { unsafe { return *ptr_from_addr::<u64>(usize(a)); } }
public u32 rd32(u64 a) { unsafe { return *ptr_from_addr::<u32>(usize(a)); } }
public void wr(u64 a, u64 v) { unsafe { *ptr_from_addr::<u64>(usize(a)) = v; } }

// The NUL-terminated string at a (guest or host memory, kept for the
// process's life).
public str<'static> cstr(u64 a) {
    if (a == 0) return "";
    unsafe {
        const u8* p = ptr_from_addr::<u8>(usize(a));
        return slice_from_raw(p, strlen(p));
    }
}

// Host memory that lives until the process ends.
public u64 alloc(usize n) {
    u8* p = Heap.new().alloc(n == 0 ? 8 : n, 16);
    if (addr(p) == 0) panic("objc: out of memory");
    unsafe {
        for (usize i = 0; i < n; i++) *(p + i) = 0;
    }
    return u64(addr(p));
}

// A copy of s with a NUL, in host memory.
public u64 copy_cstr(str s) {
    u64 a = alloc(s.len + 1);
    unsafe {
        u8* p = ptr_from_addr::<u8>(usize(a));
        for (usize i = 0; i < s.len; i++) *(p + i) = s[i];
    }
    return a;
}

// ---- state --------------------------------------------------------------------------

public constexpr u64 MAGIC = 0x434a424f72617351;   // "QsarOBJC"

public constexpr u32 META = 0x1;
public constexpr u32 ROOT = 0x2;
public constexpr u32 INITIALIZED = 0x4;
public constexpr u32 INITIALIZING = 0x8;
public constexpr u32 CONSTRUCTING = 0x10;   // allocated, not registered yet
public constexpr u32 REALIZED = 0x20;

// A method as the API hands it out (Method): the layout of method_t.
public constexpr usize METHOD_SIZE = 24;

public struct State {
    public u64 cls;
    public u64 name;             // C string
    public u32 flags;
    public u32 instance_start;
    public u32 instance_size;
    public u64 ro;               // class_ro_t, 0 for a class made at run time
    public u64 ivars;            // the ivar list (class_ro_t's), or 0
    public u64 init_thread;      // the thread running +initialize
    public u64 image;            // the Mach header of the image that defines the class, 0 for one made at run time
    Map<u64, u64, Heap> methods; // selector -> method record (own and categories')
    Vec<u64, Heap> protocols;    // protocol_t addresses
    Vec<u64, Heap> ivars_added;  // ivar_t records class_addIvar made
}

public struct Tables {
    Map<str<'static>, u64, Heap> selectors;
    Map<str<'static>, u64, Heap> classes;     // name -> class (not metaclasses)
    Map<str<'static>, u64, Heap> protocols;   // name -> protocol_t
    Vec<u64, Heap> states;                    // every State, for cache flushes
    public u64 sel_load;
    public u64 sel_initialize;
    public u64 sel_resolve_instance;
    public u64 sel_resolve_class;
}

public static const raw_mutex LOCK = {};
static Tables* TABLES = null;

// The tables, made on first use. Callers hold LOCK.
public Tables&'static tables() {
    unsafe {
        if (TABLES == null) {
            u8* p = Heap.new().alloc(sizeof(Tables), alignof(Tables));
            if (addr(p) == 0) panic("objc: out of memory");
            Tables* t = ptr_cast::<Tables*>(p);
            ptr_write::<Tables>(t, Tables{.selectors = Map::<str<'static>, u64, Heap>.with(Heap.new()),
                                          .classes = Map::<str<'static>, u64, Heap>.with(Heap.new()),
                                          .protocols = Map::<str<'static>, u64, Heap>.with(Heap.new()),
                                          .states = Vec::<u64, Heap>.with(Heap.new()),
                                          .sel_load = 0, .sel_initialize = 0, .sel_resolve_instance = 0, .sel_resolve_class = 0});
            TABLES = t;
            t->sel_load = sel_intern_str("load");
            t->sel_initialize = sel_intern_str("initialize");
            t->sel_resolve_instance = sel_intern_str("resolveInstanceMethod:");
            t->sel_resolve_class = sel_intern_str("resolveClassMethod:");
        }
        return &mut *TABLES;
    }
}

// ---- selectors ----------------------------------------------------------------------

// The selector for the name at a (LOCK held).
public u64 sel_intern(u64 a) {
    str<'static> n = cstr(a);
    Tables& t = tables();
    if (t->selectors.get(&n) is some(s)) return *s;
    t->selectors.insert(n, a);
    return a;
}

// The selector for name s, copying it if it is new (LOCK held). tables()
// calls this for its built-in names once TABLES is set.
public u64 sel_intern_str(str s) {
    Tables& t = tables();
    str k = s;
    if (t->selectors.get(&k) is some(v)) return *v;
    u64 a = copy_cstr(s);
    t->selectors.insert(cstr(a), a);
    return a;
}

// The selector already registered for name s, or 0.
public u64 sel_find(str s) {
    str k = s;
    if (tables()->selectors.get(&k) is some(v)) return *v;
    return 0;
}

// ---- classes ------------------------------------------------------------------------

public bool is_class(u64 c) { return c != 0 && rd(c + 24) == MAGIC && rd(c + 16) != 0; }

public optional<State&'static> state(u64 c) {
    if (!is_class(c)) return none;
    unsafe { return some(&mut *ptr_from_addr::<State>(usize(rd(c + 16) + BLOCK_STATE))); }
}

public u64 superclass(u64 c) { return rd(c + 8); }
public u64 isa(u64 o) { return rd(o); }
public bool is_meta(u64 c) {
    if (state(c) is some(s)) return (s->flags & META) != 0;
    return false;
}
public str<'static> name(u64 c) {
    if (state(c) is some(s)) return cstr(s->name);
    return "";
}

// A State for class c, attached to its cache words (LOCK held).
public State&'static attach(u64 c, u64 name_addr, u32 flags) {
    u8* p = Heap.new().alloc(usize(BLOCK_STATE) + sizeof(State), 16);
    if (addr(p) == 0) panic("objc: out of memory");
    u64 block = u64(addr(p));
    wr(block, empty_cache());
    unsafe {
        State* s = ptr_from_addr::<State>(usize(block + BLOCK_STATE));
        ptr_write::<State>(s, State{.cls = c, .name = name_addr, .flags = flags, .instance_start = 0, .instance_size = 0,
                                    .ro = 0, .ivars = 0, .init_thread = 0, .image = 0,
                                    .methods = Map::<u64, u64, Heap>.with(Heap.new()),
                                    .protocols = Vec::<u64, Heap>.with(Heap.new()),
                                    .ivars_added = Vec::<u64, Heap>.with(Heap.new())});
        tables()->states.push(block);
        wr(c + 16, block);
        wr(c + 24, MAGIC);
        return &mut *s;
    }
}

// Registers a (non-meta) class by name; false if the name is taken.
public bool register_name(u64 c, str<'static> n) {
    Tables& t = tables();
    str k = n;
    if (t->classes.contains(&k)) return false;
    t->classes.insert(n, c);
    return true;
}

public u64 find_class(str n) {
    str k = n;
    if (tables()->classes.get(&k) is some(c)) return *c;
    return 0;
}

// ---- methods ------------------------------------------------------------------------

// A method record {sel, types, imp} in host memory.
public u64 method_record(u64 sel, u64 types, u64 imp) {
    u64 m = alloc(METHOD_SIZE);
    wr(m, sel);
    wr(m + 8, types);
    wr(m + 16, imp);
    return m;
}

// Adds (or with replace, replaces) a method of class c; returns the
// record now in the table. Replacing keeps the method's type encoding, as
// class_replaceMethod does on macOS. Flushes every cache (LOCK held).
public u64 put_method(State& s, u64 sel, u64 types, u64 imp, bool replace) {
    if (s->methods.get(&sel) is some(m)) {
        u64 rec = *m;
        if (replace) {
            wr(rec + 16, imp);
            flush();
        }
        return rec;
    }
    u64 rec = method_record(sel, types, imp);
    s->methods.insert(sel, rec);
    flush();
    return rec;
}

// Adds every method of the method list at list (absolute or relative),
// overriding methods of the same selector (LOCK held).
public void add_list(State& s, u64 list) {
    if (list == 0) return;
    u32 head = rd32(list);
    u32 count = rd32(list + 4);
    bool rel = (head & objc.LIST_RELATIVE) != 0;
    u64 size = u64(head & ~objc.LIST_FLAGS);
    for (u32 i = 0; i < count; i++) {
        u64 e = list + 8 + u64(i) * size;
        u64 sel = 0;
        u64 types = 0;
        u64 imp = 0;
        if (rel) {
            sel = rd(offset(e, rd32(e)));
            types = offset(e + 4, rd32(e + 4));
            u32 x = rd32(e + 8);
            if (x != 0) imp = offset(e + 8, x);
        } else {
            sel = rd(e);
            types = rd(e + 8);
            imp = rd(e + 16);
        }
        sel = sel_intern(sel);
        if (s->methods.get(&sel) is some(m)) {
            wr(*m + 16, imp);
            wr(*m + 8, types);
        } else {
            s->methods.insert(sel, method_record(sel, types, imp));
        }
    }
    flush();
}

// The address at field + the signed 32-bit offset raw.
@overflow(wrap) u64 offset(u64 field, u32 raw) { return field + bitcast::<u64>(i64(bitcast::<i32>(raw))); }

// The method record for sel in class c or its superclasses, or 0.
public u64 find_method(u64 c, u64 sel) {
    u64 k = c;
    u32 depth = 0;
    while (k != 0 && depth < 4096) {
        if (state(k) is some(s)) {
            if (s->methods.get(&sel) is some(m)) return *m;
        } else {
            return 0;
        }
        k = superclass(k);
        depth++;
    }
    return 0;
}

// The method record for sel in class c itself (not its superclasses), or 0.
public u64 own_method(u64 c, u64 sel) {
    if (state(c) is some(s)) {
        if (s->methods.get(&sel) is some(m)) return *m;
    }
    return 0;
}

// The implementation of sel for instances of class c, or 0; with fill,
// it goes into c's cache (LOCK held). The dispatch fills a cache only
// once the receiver's class is initialized, so the assembly's cache hits
// never skip +initialize.
public u64 lookup(u64 c, u64 sel, bool fill) {
    if (!is_class(c)) return 0;
    u64 block = rd(c + 16);
    u64 hit = cache_find(rd(block), sel);
    if (hit != 0) return hit;
    u64 m = find_method(c, sel);
    if (m == 0) return 0;
    u64 imp = rd(m + 16);
    if (fill && imp != 0) cache_fill(block, sel, imp);
    return imp;
}

// Empties every class's cache (after any method table change).
public void flush() {
    Tables& t = tables();
    for (usize i = 0; i < t->states.len(); i++) publish(*t->states.at(i), empty_cache());
}

// ---- method caches ------------------------------------------------------------------

public constexpr u64 BLOCK_STATE = 16;
constexpr u64 FIRST_BUCKETS = 8;

// The shared empty cache: mask 1, two empty buckets.
static u64[6] EMPTY = {1, 0, 0, 0, 0, 0};
public u64 empty_cache() { unsafe { return u64(addr(&EMPTY)); } }

void publish(u64 block, u64 table) {
    unsafe { atomic_store::<u64>(ptr_from_addr::<u64>(usize(block)), table, release); }
}

// The implementation cached for sel in table t, or 0.
public u64 cache_find(u64 t, u64 sel) {
    u64 mask = rd(t);
    u64 i = (sel >> 3) & mask;
    while (i <= mask) {
        u64 b = t + 16 + 16 * i;
        u64 k = rd(b);
        if (k == sel) return rd(b + 8);
        if (k == 0) return 0;
        i++;
    }
    return 0;
}

// Adds sel to table t unless that would fill its last bucket; false then.
bool cache_put(u64 t, u64 sel, u64 imp) {
    u64 mask = rd(t);
    u64 i = (sel >> 3) & mask;
    while (i < mask) {
        u64 b = t + 16 + 16 * i;
        u64 k = rd(b);
        if (k == sel) return true;
        if (k == 0) {
            unsafe {
                atomic_store::<u64>(ptr_from_addr::<u64>(usize(b + 8)), imp, release);
                atomic_store::<u64>(ptr_from_addr::<u64>(usize(b)), sel, release);
            }
            wr(t + 8, rd(t + 8) + 1);
            return true;
        }
        i++;
    }
    return false;
}

// A table of n buckets (a power of 2) holding t's entries, or 0 if they
// do not fit.
u64 cache_copy(u64 t, u64 n) {
    u64 nt = alloc(usize(16 + 16 * n));
    wr(nt, n - 1);
    u64 mask = rd(t);
    for (u64 i = 0; i <= mask; i++) {
        u64 b = t + 16 + 16 * i;
        if (rd(b) != 0 && !cache_put(nt, rd(b), rd(b + 8))) return 0;
    }
    return nt;
}

// Adds sel to the cache of the class whose block is block (LOCK held).
public void cache_fill(u64 block, u64 sel, u64 imp) {
    u64 t = rd(block);
    if (t != empty_cache() && (rd(t + 8) + 1) * 4 <= (rd(t) + 1) * 3 && cache_put(t, sel, imp)) return;
    u64 n = t == empty_cache() ? FIRST_BUCKETS : (rd(t) + 1) * 2;
    while (true) {
        u64 nt = cache_copy(t, n);
        if (nt != 0 && cache_put(nt, sel, imp)) {
            publish(block, nt);
            return;
        }
        n = n * 2;
    }
}

// The number of selectors in class c's cache (for the tests).
public u64 cache_count(u64 c) {
    if (!is_class(c)) return 0;
    return rd(rd(rd(c + 16)) + 8);
}

// ---- protocols ----------------------------------------------------------------------

// The class of protocol objects (NSObject's Protocol, set up with it): a
// protocol registered while it is known gets it as its isa, as on macOS,
// so that ARC can retain and release protocols like other objects.
static u64 PROTOCOL_CLASS = 0;
public void set_protocol_class(u64 c) { unsafe { PROTOCOL_CLASS = c; } }

public void register_protocol(u64 p) {
    unsafe {
        if (PROTOCOL_CLASS != 0 && rd(p) == 0) wr(p, PROTOCOL_CLASS);
    }
    str<'static> n = cstr(rd(p + 8));
    str k = n;
    Tables& t = tables();
    if (!t->protocols.contains(&k)) t->protocols.insert(n, p);
}

public u64 find_protocol(str n) {
    str k = n;
    if (tables()->protocols.get(&k) is some(p)) return *p;
    return 0;
}

// Whether protocol p is q or includes it (its protocol list, depth-limited).
public bool protocol_includes(u64 p, u64 q, u32 depth) {
    if (p == 0 || depth > 64) return false;
    if (p == q || text.equals(cstr(rd(p + 8)), cstr(rd(q + 8)))) return true;
    u64 list = rd(p + 16);
    if (list == 0) return false;
    u64 n = rd(list);
    for (u64 i = 0; i < n && i < 4096; i++) {
        if (protocol_includes(rd(list + 8 + 8 * i), q, depth + 1)) return true;
    }
    return false;
}

public void add_protocols(State& s, u64 list) {
    if (list == 0) return;
    u64 n = rd(list);
    for (u64 i = 0; i < n; i++) {
        u64 p = rd(list + 8 + 8 * i);
        if (p != 0) s->protocols.push(p);
    }
}

// Whether class c (or a superclass) conforms to protocol q.
public bool conforms(u64 c, u64 q) {
    u64 k = c;
    u32 depth = 0;
    while (k != 0 && depth < 4096) {
        if (state(k) is some(s)) {
            for (usize i = 0; i < s->protocols.len(); i++) {
                if (protocol_includes(*s->protocols.at(i), q, 0)) return true;
            }
        }
        k = superclass(k);
        depth++;
    }
    return false;
}

// Whether class c itself (not a superclass) lists protocol q, or one that
// includes it.
public bool conforms_own(u64 c, u64 q) {
    if (state(c) is some(s)) {
        for (usize i = 0; i < s->protocols.len(); i++) {
            if (protocol_includes(*s->protocols.at(i), q, 0)) return true;
        }
    }
    return false;
}

public void add_protocol(State& s, u64 p) { s->protocols.push(p); }

// ---- iteration (LOCK held; visit must not take it) ---------------------------------

// visit(ctx, record) for each method of class c itself.
public void each_method(u64 c, u64 ctx, void fn(u64, u64) visit) {
    if (state(c) is some(s)) {
        for (usize i = 0; i < s->methods.slots(); i++) {
            if (s->methods.value_at(i) is some(v)) visit(ctx, *v);
        }
    }
}

public usize method_count(u64 c) {
    if (state(c) is some(s)) return s->methods.len();
    return 0;
}

// visit(ctx, class) for each registered class.
public void each_class(u64 ctx, void fn(u64, u64) visit) {
    Tables& t = tables();
    for (usize i = 0; i < t->classes.slots(); i++) {
        if (t->classes.value_at(i) is some(v)) visit(ctx, *v);
    }
}

public usize class_count() { return tables()->classes.len(); }

// ---- ivars --------------------------------------------------------------------------

// visit(ctx, ivar_t) for each ivar of class c itself: the compiled ones,
// then those class_addIvar added. Stops when visit returns true; that
// ivar, or 0.
public u64 find_ivar(u64 c, u64 ctx, bool fn(u64, u64) visit) {
    if (state(c) is some(s)) {
        if (s->ivars != 0) {
            u32 size = rd32(s->ivars);
            u32 count = rd32(s->ivars + 4);
            for (u32 i = 0; i < count; i++) {
                u64 v = s->ivars + 8 + u64(i) * u64(size);
                if (visit(ctx, v)) return v;
            }
        }
        for (usize i = 0; i < s->ivars_added.len(); i++) {
            u64 v = *s->ivars_added.at(i);
            if (visit(ctx, v)) return v;
        }
    }
    return 0;
}

public void add_ivar(State& s, u64 v) { s->ivars_added.push(v); }
