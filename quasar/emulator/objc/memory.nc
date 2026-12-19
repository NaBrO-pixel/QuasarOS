// emulator.objc.memory: an object's memory management (docs/OBJC_RUNTIME.md
// §7, milestone O3, OD-4): retain counts in side tables, weak references,
// associated objects, autorelease pools, @synchronized locks, and the
// destruction of an object.
//
// - Retain counts. An object's isa is a plain class pointer, so its extra
//   retains live in a side table keyed by its address, in 64 stripes with
//   a lock each (each lock on its own cache line). An entry is {extra
//   retains << 4 | flags}: WEAKLY (a weak reference points to it),
//   ASSOCIATED (it has associated objects), DEALLOCATING (its count
//   reached zero; dealloc was sent). An object that was never retained
//   has no entry; once made, an entry stays until the object is freed.
// - Weak references: referent -> the weak variables (slots) pointing to
//   it, under one lock. Destroying the referent sets every slot to nil.
//   A weak load of a deallocating object gives nil.
// - Associated objects: object -> {key, value, policy} triples, under one
//   lock; released when the object is destroyed.
// - Autorelease pools: per thread, a stack of objects with 0 as a pool's
//   boundary. Pushing returns the boundary's position + 1; popping
//   releases everything above it, newest first, including what those
//   releases autorelease. Objects autoreleased with no pool pushed stay
//   until the thread ends (a guest thread's are released then; the main
//   thread's never are, as on macOS).
// - @synchronized: a recursive lock per object, made on first use and
//   kept.
//
// Guest code (dealloc, copy, custom retain) is never called while one of
// these locks is held.
@mode(controlled) module emulator.objc.memory;
import alloc.map.{Map};
import std.heap.{Heap};
import std.sync.{raw_mutex};
import emulator.libraries.cf.base;
import emulator.objc.classes;

extern "C" {
    c_void* calloc(usize n, usize size);
    void free(c_void* p);
    i32 gettid();
}

public constexpr u64 WEAKLY = 1;
public constexpr u64 ASSOCIATED = 2;
public constexpr u64 DEALLOCATING = 4;
constexpr u64 ONE = 16;
constexpr usize STRIPES = 64;

// One lock per 64-byte cache line (a raw_mutex is 4 bytes): threads
// retaining objects of different stripes do not share a line.
constexpr usize PAD = 16;
static const raw_mutex[1024] RR_LOCK = {};
static u64[64] RR_MAP = {};
static const raw_mutex WEAK_LOCK = {};
static u64 WEAK_MAP = 0;
static const raw_mutex ASSOC_LOCK = {};
static u64 ASSOC_MAP = 0;
static const raw_mutex SYNC_LOCK = {};
static u64 SYNC_MAP = 0;
static const raw_mutex[256] PROPERTY_LOCK = {};
static bool READY = false;
static u64 LIVE = 0;

// A Map in host memory, made once.
u64 new_map() {
    u8* p = Heap.new().alloc(sizeof(Map<u64, u64, Heap>), alignof(Map<u64, u64, Heap>));
    if (addr(p) == 0) panic("objc: out of memory");
    unsafe { ptr_write::<Map<u64, u64, Heap>>(ptr_cast::<Map<u64, u64, Heap>*>(p), Map::<u64, u64, Heap>.with(Heap.new())); }
    return u64(addr(p));
}

Map<u64, u64, Heap>&'static map(u64 a) { unsafe { return &mut *ptr_from_addr::<Map<u64, u64, Heap>>(usize(a)); } }

// A growable list of u64 in host memory: {len, cap, items...}, moved when
// it grows (the owner stores the new address).
u64 list_new(u64 cap) {
    u64 l = classes.alloc(usize(16 + 8 * cap));
    classes.wr(l + 8, cap);
    return l;
}
u64 list_len(u64 l) { return classes.rd(l); }
u64 list_at(u64 l, u64 i) { return classes.rd(l + 16 + 8 * i); }
void list_set(u64 l, u64 i, u64 v) { classes.wr(l + 16 + 8 * i, v); }
// Appends v; returns the list's (perhaps new) address.
u64 list_push(u64 l, u64 v) {
    u64 n = list_len(l);
    u64 cap = classes.rd(l + 8);
    u64 r = l;
    if (n == cap) {
        r = list_new(cap * 2);
        for (u64 i = 0; i < n; i++) list_set(r, i, list_at(l, i));
        classes.wr(r, n);
        unsafe { free(ptr_from_addr::<c_void>(usize(l))); }
    }
    list_set(r, n, v);
    classes.wr(r, n + 1);
    return r;
}
void list_free(u64 l) { unsafe { free(ptr_from_addr::<c_void>(usize(l))); } }

// Sets up the tables (at load time, before guest code runs).
public void init() {
    unsafe {
        if (READY) return;
        READY = true;
        for (usize i = 0; i < STRIPES; i++) RR_MAP[i] = new_map();
        WEAK_MAP = new_map();
        ASSOC_MAP = new_map();
        SYNC_MAP = new_map();
    }
}

// ---- retain counts ---------------------------------------------------------------------

usize stripe(u64 o) { return usize((o >> 4) ^ (o >> 12)) & (STRIPES - 1); }
const raw_mutex&'static rr_lock(usize i) { unsafe { return &RR_LOCK[i * PAD]; } }
Map<u64, u64, Heap>&'static rr_map(usize i) { unsafe { return map(RR_MAP[i]); } }

u64 entry(Map<u64, u64, Heap>& m, u64 o) {
    if (m->get(&o) is some(v)) return *v;
    return 0;
}
// An entry stays (even at 0) until the object is freed: a retain and
// release pair then costs no insertion and removal.
void put(Map<u64, u64, Heap>& m, u64 o, u64 v) { m->insert(o, v); }

public void retain(u64 o) {
    usize i = stripe(o);
    rr_lock(i)->lock();
    Map<u64, u64, Heap>& m = rr_map(i);
    u64 e = entry(m, o);
    put(m, o, e + ONE);
    rr_lock(i)->unlock();
}

// Retains o unless it is deallocating; whether it did.
public bool try_retain(u64 o) {
    usize i = stripe(o);
    rr_lock(i)->lock();
    Map<u64, u64, Heap>& m = rr_map(i);
    u64 e = entry(m, o);
    bool ok_ = (e & DEALLOCATING) == 0;
    if (ok_) put(m, o, e + ONE);
    rr_lock(i)->unlock();
    return ok_;
}

// Drops one retain; true when the object must now be deallocated (it is
// marked deallocating, once).
public bool release(u64 o) {
    usize i = stripe(o);
    rr_lock(i)->lock();
    Map<u64, u64, Heap>& m = rr_map(i);
    u64 e = entry(m, o);
    bool dealloc = false;
    if (e >= ONE) {
        put(m, o, e - ONE);
    } else if ((e & DEALLOCATING) == 0) {
        put(m, o, e | DEALLOCATING);
        dealloc = true;
    }
    rr_lock(i)->unlock();
    return dealloc;
}

public u64 retain_count(u64 o) {
    usize i = stripe(o);
    rr_lock(i)->lock();
    u64 e = entry(rr_map(i), o);
    rr_lock(i)->unlock();
    return 1 + (e >> 4);
}

public u64 flags(u64 o) {
    usize i = stripe(o);
    rr_lock(i)->lock();
    u64 e = entry(rr_map(i), o);
    rr_lock(i)->unlock();
    return e & (ONE - 1);
}

void set_flag(u64 o, u64 f) {
    usize i = stripe(o);
    rr_lock(i)->lock();
    Map<u64, u64, Heap>& m = rr_map(i);
    u64 e = entry(m, o);
    put(m, o, e | f);
    rr_lock(i)->unlock();
}

void forget(u64 o) {
    usize i = stripe(o);
    rr_lock(i)->lock();
    auto gone = rr_map(i)->remove(&o);
    rr_lock(i)->unlock();
}

public bool deallocating(u64 o) { return (flags(o) & DEALLOCATING) != 0; }

// ---- making and destroying objects --------------------------------------------------------

// A zeroed instance of class c with extra bytes, its isa set; 0 when out of
// memory. .cxx_construct methods are the caller's (objects.construct).
public u64 instance(u64 c, u64 size) {
    u64 n = size < 8 ? 8 : size;
    u64 o = 0;
    unsafe {
        o = u64(addr(calloc(1, usize(n))));
        if (o != 0) atomic_fetch_add::<u64>(&mut LIVE, 1, relaxed);
    }
    if (o != 0) classes.wr(o, c);
    return o;
}

// Objects made by instance() and not yet freed.
public u64 live() { unsafe { return atomic_load::<u64>(&LIVE, relaxed); } }

// What object_dispose and objc_destructInstance do after the C++
// destructors (the caller's): associated objects released, weak
// references cleared, the side-table entry removed.
public void clear(u64 o) {
    u64 f = flags(o);
    if ((f & ASSOCIATED) != 0) remove_associations(o);
    if ((f & WEAKLY) != 0) clear_weak(o);
    forget(o);
}

public void free_object(u64 o) {
    unsafe {
        free(ptr_from_addr::<c_void>(usize(o)));
        atomic_fetch_sub::<u64>(&mut LIVE, 1, relaxed);
    }
}

// ---- weak references --------------------------------------------------------------------

Map<u64, u64, Heap>&'static weak_map() { unsafe { return map(WEAK_MAP); } }

void weak_remove(u64 referent, u64 slot) {
    Map<u64, u64, Heap>& m = weak_map();
    if (m->get(&referent) is some(lp)) {
        u64 l = *lp;
        u64 n = list_len(l);
        for (u64 i = 0; i < n; i++) {
            if (list_at(l, i) == slot) {
                list_set(l, i, list_at(l, n - 1));
                classes.wr(l, n - 1);
                break;
            }
        }
    }
}

void weak_add(u64 referent, u64 slot) {
    Map<u64, u64, Heap>& m = weak_map();
    u64 l = 0;
    if (m->get(&referent) is some(lp)) {
        l = *lp;
    } else {
        l = list_new(4);
    }
    m->insert(referent, list_push(l, slot));
}

// *slot = o as a weak reference (o 0, or deallocating, stores nil); the
// value stored.
public u64 store_weak(u64 slot, u64 o) {
    WEAK_LOCK.lock();
    u64 old = classes.rd(slot);
    if (old != 0) weak_remove(old, slot);
    u64 v = o;
    if (v != 0 && deallocating(v)) v = 0;
    if (v != 0) {
        weak_add(v, slot);
        set_flag(v, WEAKLY);
    }
    classes.wr(slot, v);
    WEAK_LOCK.unlock();
    return v;
}

// Starts a weak variable at slot (whatever it held is not a weak
// reference yet).
public u64 init_weak(u64 slot, u64 o) {
    classes.wr(slot, 0);
    if (o == 0) return 0;
    return store_weak(slot, o);
}

// The object a weak variable refers to, retained, or nil. try is the
// retain to use (NSObject's, or 0 for "send retain after the lock").
public u64 load_weak_retained(u64 slot, bool plain_retain) {
    WEAK_LOCK.lock();
    u64 o = classes.rd(slot);
    bool alive = o != 0 && !deallocating(o);
    if (alive && plain_retain) alive = try_retain(o);
    WEAK_LOCK.unlock();
    return alive ? o : 0;
}

void clear_weak(u64 o) {
    WEAK_LOCK.lock();
    Map<u64, u64, Heap>& m = weak_map();
    if (m->remove(&o) is some(l)) {
        u64 n = list_len(l);
        for (u64 i = 0; i < n; i++) {
            u64 slot = list_at(l, i);
            if (classes.rd(slot) == o) classes.wr(slot, 0);
        }
        list_free(l);
    }
    WEAK_LOCK.unlock();
}

// ---- associated objects --------------------------------------------------------------------

public constexpr u64 ASSIGN = 0;
public constexpr u64 RETAIN_NONATOMIC = 1;
public constexpr u64 COPY_NONATOMIC = 3;
public constexpr u64 RETAIN = 0x301;
public constexpr u64 COPY = 0x303;

Map<u64, u64, Heap>&'static assoc_map() { unsafe { return map(ASSOC_MAP); } }

// Sets key's association of o to v (already retained or copied by the
// caller, by policy); returns the old value and its policy, for the caller
// to release (after the lock).
public u64 set_association(u64 o, u64 key, u64 v, u64 policy, u64* old_policy) {
    ASSOC_LOCK.lock();
    Map<u64, u64, Heap>& m = assoc_map();
    u64 l = 0;
    if (m->get(&o) is some(lp)) l = *lp;
    u64 old = 0;
    unsafe { *old_policy = 0; }
    bool done = false;
    if (l != 0) {
        u64 n = list_len(l);
        for (u64 i = 0; i < n; i = i + 3) {
            if (list_at(l, i) == key) {
                old = list_at(l, i + 1);
                unsafe { *old_policy = list_at(l, i + 2); }
                if (v == 0) {
                    // Remove the triple: the last one moves here.
                    list_set(l, i, list_at(l, n - 3));
                    list_set(l, i + 1, list_at(l, n - 2));
                    list_set(l, i + 2, list_at(l, n - 1));
                    classes.wr(l, n - 3);
                } else {
                    list_set(l, i + 1, v);
                    list_set(l, i + 2, policy);
                }
                done = true;
                break;
            }
        }
    }
    if (!done && v != 0) {
        if (l == 0) l = list_new(6);
        l = list_push(l, key);
        l = list_push(l, v);
        l = list_push(l, policy);
        m->insert(o, l);
    }
    ASSOC_LOCK.unlock();
    if (v != 0) set_flag(o, ASSOCIATED);
    return old;
}

// key's associated object of o and its policy (0, 0 when none).
public u64 get_association(u64 o, u64 key, u64* policy) {
    ASSOC_LOCK.lock();
    u64 v = 0;
    unsafe { *policy = 0; }
    if (assoc_map()->get(&o) is some(lp)) {
        u64 l = *lp;
        u64 n = list_len(l);
        for (u64 i = 0; i < n; i = i + 3) {
            if (list_at(l, i) == key) {
                v = list_at(l, i + 1);
                unsafe { *policy = list_at(l, i + 2); }
                break;
            }
        }
    }
    ASSOC_LOCK.unlock();
    return v;
}

// Removes every association of o and releases the values that hold a
// retain (sending release).
public void remove_associations(u64 o) {
    ASSOC_LOCK.lock();
    u64 l = 0;
    if (assoc_map()->remove(&o) is some(lp)) l = lp;
    ASSOC_LOCK.unlock();
    if (l == 0) return;
    u64 n = list_len(l);
    for (u64 i = 0; i < n; i = i + 3) {
        if ((list_at(l, i + 2) & 3) != 0) release_value(list_at(l, i + 1));
    }
    list_free(l);
}

// ---- sending release from here -------------------------------------------------------------

// objc.arc's objc_release, set at start-up (this module cannot import the
// dispatcher's users without a cycle).
static u64 RELEASE_FN = 0;
public void set_release(u64 f) { unsafe { RELEASE_FN = f; } }
public void release_value(u64 v) {
    u64 f = 0;
    unsafe { f = RELEASE_FN; }
    if (v != 0 && f != 0) libc_call1(f, v);
}
void libc_call1(u64 f, u64 a) { u64 r = base.call1(f, a); }

// ---- autorelease pools ---------------------------------------------------------------------

@thread_local static u64 POOL = 0;

public void autorelease(u64 o) {
    u64 l = 0;
    unsafe { l = POOL; }
    if (l == 0) l = list_new(64);
    l = list_push(l, o);
    unsafe { POOL = l; }
}

// The object objc_autoreleaseReturnValue last autoreleased on this
// thread (0: none, or already taken).
@thread_local static u64 RETURNED = 0;

public void mark_returned(u64 o) { unsafe { RETURNED = o; } }

// Whether o was the object just returned with objc_autoreleaseReturnValue
// and is still the newest entry of this thread's pool: if so the entry is
// removed (its reference now belongs to the caller).
public bool take_returned(u64 o) {
    u64 r = 0;
    u64 l = 0;
    unsafe {
        r = RETURNED;
        RETURNED = 0;
        l = POOL;
    }
    if (o == 0 || r != o || l == 0) return false;
    u64 n = list_len(l);
    if (n == 0 || list_at(l, n - 1) != o) return false;
    classes.wr(l, n - 1);
    return true;
}

public u64 pool_push() {
    u64 l = 0;
    unsafe { l = POOL; }
    if (l == 0) l = list_new(64);
    u64 token = list_len(l) + 1;
    l = list_push(l, 0);
    unsafe { POOL = l; }
    return token;
}

// Releases what was autoreleased since the push that gave token, newest
// first (and what those releases autorelease).
public void pool_pop(u64 token) {
    if (token == 0) return;
    u64 mark = token - 1;
    while (true) {
        u64 l = 0;
        unsafe { l = POOL; }
        if (l == 0 || list_len(l) <= mark) return;
        u64 n = list_len(l);
        u64 o = list_at(l, n - 1);
        classes.wr(l, n - 1);
        if (o != 0) release_value(o);
    }
}

// Whether this thread has autoreleased objects or pools.
public bool has_pool() {
    u64 l = 0;
    unsafe { l = POOL; }
    return l != 0 && list_len(l) > 0;
}

// Releases everything in this thread's pools (a guest thread ending).
public void drain_thread() {
    pool_pop(1);
    u64 l = 0;
    unsafe {
        l = POOL;
        POOL = 0;
    }
    if (l != 0) list_free(l);
}

// The number of objects and boundaries in this thread's pools.
public u64 pool_depth() {
    u64 l = 0;
    unsafe { l = POOL; }
    return l == 0 ? 0 : list_len(l);
}

// ---- @synchronized -------------------------------------------------------------------------

// A lock record: [0] the mutex, [8] the owning thread, [16] the depth.
u64 sync_record(u64 o) {
    SYNC_LOCK.lock();
    Map<u64, u64, Heap>& m = map(sync_map());
    u64 r = 0;
    if (m->get(&o) is some(v)) {
        r = *v;
    } else {
        r = classes.alloc(32);
        m->insert(o, r);
    }
    SYNC_LOCK.unlock();
    return r;
}
u64 sync_map() { unsafe { return SYNC_MAP; } }

u64 me() {
    unsafe { return u64(u32(gettid())); }
}

const raw_mutex&'static mutex_at(u64 a) { unsafe { return &*ptr_from_addr::<raw_mutex>(usize(a)); } }

public i32 sync_enter(u64 o) {
    if (o == 0) return 0;
    u64 r = sync_record(o);
    u64 t = me();
    unsafe {
        if (atomic_load::<u64>(ptr_from_addr::<u64>(usize(r + 8)), acquire) == t) {
            classes.wr(r + 16, classes.rd(r + 16) + 1);
            return 0;
        }
    }
    mutex_at(r)->lock();
    unsafe { atomic_store::<u64>(ptr_from_addr::<u64>(usize(r + 8)), t, release); }
    classes.wr(r + 16, 1);
    return 0;
}

// OBJC_SYNC_NOT_OWNING_THREAD_ERROR (-1) when this thread does not hold it.
public i32 sync_exit(u64 o) {
    if (o == 0) return 0;
    SYNC_LOCK.lock();
    u64 r = 0;
    if (map(sync_map())->get(&o) is some(v)) r = *v;
    SYNC_LOCK.unlock();
    if (r == 0) return -1;
    unsafe {
        if (atomic_load::<u64>(ptr_from_addr::<u64>(usize(r + 8)), acquire) != me()) return -1;
    }
    u64 d = classes.rd(r + 16) - 1;
    classes.wr(r + 16, d);
    if (d == 0) {
        unsafe { atomic_store::<u64>(ptr_from_addr::<u64>(usize(r + 8)), 0, release); }
        mutex_at(r)->unlock();
    }
    return 0;
}

// ---- atomic properties ----------------------------------------------------------------------

public u64 property_stripe(u64 slot) { return (slot >> 4) & 15; }
public const raw_mutex&'static stripe_lock(u64 stripe) {
    unsafe { return &PROPERTY_LOCK[usize(stripe & 15) * PAD]; }
}
public const raw_mutex&'static property_lock(u64 slot) { return stripe_lock(property_stripe(slot)); }
