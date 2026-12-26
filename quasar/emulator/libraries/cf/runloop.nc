// emulator.libraries.cf.runloop: CFRunLoop, CFRunLoopTimer, CFRunLoopSource
// (version 0) and CFRunLoopObserver (docs/FOUNDATION.md F5b), written from
// Apple's documentation of CFRunLoop.
//
// Each thread has one run loop, made when first asked for; the main
// thread's is also CFRunLoopGetMain's. A run loop runs in one mode at a
// time; sources, timers and observers are added to modes, or to
// kCFRunLoopCommonModes, which stands for every mode in the run loop's
// set of common modes (kCFRunLoopDefaultMode at first). One pass of
// CFRunLoopRunInMode: observers (before timers, before sources), the
// blocks of CFRunLoopPerformBlock, the signalled version-0 sources in
// order, the main dispatch queue (the main run loop in a common mode,
// docs/FOUNDATION.md F5a), the timers that are due; then the run loop
// returns (a source was handled and the caller asked to return then, it
// was stopped, the time ran out, or the mode has no sources and no
// timers) or sleeps (observers before and after waiting) until the next
// timer, the time limit, CFRunLoopWakeUp or CFRunLoopStop. The main run
// loop in a common mode is never empty (as on macOS: the main queue is
// one of its sources).
//
// A timer that comes due several times while the run loop is busy fires
// once, and its next date is the first one after now. A one-shot timer is
// invalidated after it fires. Invalidating releases the context's info
// (with the context's release callback).
//
// Waiting is poll(2) on an eventfd per run loop (CFRunLoopWakeUp and the
// other wake-ups write it) and on the descriptors of the CFFileDescriptors
// whose sources are in the running mode with callbacks enabled
// (docs/APPKIT.md A1); there are no Mach ports. A ready descriptor
// disables its callback types, as Apple documents, and signals its
// source. Descriptors are also polled without waiting at the start of
// each pass, so a busy run loop still sees them.
// Quasar's choices: timer tolerance is kept but not used; version-1
// (Mach port) sources are refused (NULL, with a warning); a thread's run
// loop is not freed when the thread ends. All state is guarded by one
// lock, and no callout runs while it is held.
@mode(controlled) module emulator.libraries.cf.runloop;
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

extern "C" {
    c_int pthread_mutex_init(u8* m, const u8* attr);
    c_int pthread_mutex_lock(u8* m);
    c_int pthread_mutex_unlock(u8* m);
    c_int eventfd(c_uint initval, c_int flags);
    c_int ppoll(u8* fds, c_ulong n, const i64* ts, const u8* sigmask);
    c_long read(c_int fd, u8* buf, c_ulong n);
    c_long write(c_int fd, const u8* buf, c_ulong n);
    c_int close(c_int fd);
    c_long syscall(c_long n);
    c_int getpid();
}

public constexpr u64 TYPE = 33;
public constexpr u64 TYPE_TIMER = 34;
public constexpr u64 TYPE_SOURCE = 35;
public constexpr u64 TYPE_OBSERVER = 36;
public constexpr u64 TYPE_FILE_DESCRIPTOR = 37;

public constexpr i32 FINISHED = 1;
public constexpr i32 STOPPED = 2;
public constexpr i32 TIMED_OUT = 3;
public constexpr i32 HANDLED_SOURCE = 4;

public constexpr u64 ENTRY = 1;
public constexpr u64 BEFORE_TIMERS = 2;
public constexpr u64 BEFORE_SOURCES = 4;
public constexpr u64 BEFORE_WAITING = 32;
public constexpr u64 AFTER_WAITING = 64;
public constexpr u64 EXIT = 128;

// Longer than this is "for ever" (CF's own limit is about 1e10 seconds).
constexpr f64 FOREVER = 1.0e10;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
f64 rdf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void wrf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }

// ---- hooks set by the Objective-C side (objc/frunloop.nc) -------------------------------

static u64 BLOCK_COPY = 0;
static u64 BLOCK_RELEASE = 0;
static u64 DRAIN_MAIN = 0;      // u64 drain(u64 limit): main-queue blocks run
// The window system's main loop (APPKIT.md AD-5, cocoa/gtkwin.nc): the
// main run loop's polls also poll its descriptors. host(0, fds, cap)
// writes at most cap pollfds at fds and returns their number, with the
// timeout it wants in milliseconds plus one in the high 32 bits (0: none);
// host(1, fds, n), after the poll, dispatches what is ready. Both are
// called with the run loop lock released.
static u64 HOST_POLL = 0;
public constexpr u64 HOST_FDS = 64;
public void set_host_poll(u64 f) { unsafe { HOST_POLL = f; } }
public void set_hooks(u64 copy, u64 release, u64 drain) {
    unsafe {
        BLOCK_COPY = copy;
        BLOCK_RELEASE = release;
        DRAIN_MAIN = drain;
    }
}
u64 block_copy(u64 b) {
    u64 f = 0;
    unsafe { f = BLOCK_COPY; }
    if (f == 0) base.fatal("CFRunLoop: blocks are not available");
    return base.call1(f, b);
}
void block_release(u64 b) {
    u64 f = 0;
    unsafe { f = BLOCK_RELEASE; }
    if (f != 0 && b != 0) u64 r = base.call1(f, b);
}
u64 invoke_of(u64 b) { return base.load64(b + 16); }

// ---- the lock, and what is done after it is released ----------------------------------------
//
// Objects are released, and guest callbacks (context release, source
// cancel) are called, only after the lock is released: they are queued
// here while it is held. An action (40 bytes): kind, a, b, c, d.

static u8[64] LOCK = {};
static u64 READY = 0;
static u64 AFTER = 0;
static u64 AFTER_N = 0;
static u64 AFTER_CAP = 0;
constexpr u64 A_RELEASE = 1;     // object.release(a)
constexpr u64 A_CALL1 = 2;       // a(b)
constexpr u64 A_CANCEL = 3;      // a(b, c, d): a source's cancel(info, run loop, mode); then release d

void ready() {
    unsafe {
        if (atomic_load::<u64>(&mut READY, acquire) == 2) return;
        if (atomic_cas::<u64>(&mut READY, 0, 1, seq_cst, seq_cst) != 0) {
            while (atomic_load::<u64>(&mut READY, acquire) != 2) {}
            return;
        }
        u64 ignored = u64(pthread_mutex_init(&mut LOCK[0], null));
        atomic_store::<u64>(&mut READY, 2, release);
    }
}
void lock() {
    ready();
    unsafe { u64 ignored = u64(pthread_mutex_lock(&mut LOCK[0])); }
}
// Releases the lock, then does what was queued.
void unlock() {
    u64 list = 0;
    u64 n = 0;
    unsafe {
        list = AFTER;
        n = AFTER_N;
        AFTER = 0;
        AFTER_N = 0;
        AFTER_CAP = 0;
        u64 ignored = u64(pthread_mutex_unlock(&mut LOCK[0]));
    }
    for (u64 i = 0; i < n; i++) {
        u64 e = list + i * 40;
        u64 k = rd(e, 0);
        if (k == A_RELEASE) {
            object.release(rd(e, 8));
        } else if (k == A_CALL1) {
            u64 r = base.call1(rd(e, 8), rd(e, 16));
        } else {
            u64 r = base.call3(rd(e, 8), rd(e, 16), rd(e, 24), rd(e, 32));
            object.release(rd(e, 32));
        }
    }
    if (list != 0) base.mem_free(list);
}
void later(u64 k, u64 a, u64 b, u64 c, u64 d) {
    unsafe {
        if (AFTER_N == AFTER_CAP) {
            AFTER_CAP = AFTER_CAP == 0 ? 8 : AFTER_CAP * 2;
            AFTER = AFTER == 0 ? base.mem_alloc(usize(AFTER_CAP * 40)) : base.mem_grow(AFTER, usize(AFTER_CAP * 40));
        }
        u64 e = AFTER + AFTER_N * 40;
        wr(e, 0, k);
        wr(e, 8, a);
        wr(e, 16, b);
        wr(e, 24, c);
        wr(e, 32, d);
        AFTER_N++;
    }
}
void release_later(u64 o) { if (o != 0) later(A_RELEASE, o, 0, 0, 0); }

// ---- run loops ------------------------------------------------------------------------------
//
// +16 the eventfd that wakes it (the rest of 64 bytes unused), +80 stopped, +88 waiting, +96
// woken, +104 the current mode (retained) or 0, +112 entries, +120 their
// count, +128 capacity, +136 the common modes (a CFMutableArray), +144
// blocks to perform (head), +152 their tail, +160 the main run loop, +168
// the NSRunLoop for it (objc/frunloop.nc; released with it), +176 the
// number of nested runs.
//
// An entry (32 bytes): the mode (retained; the kCFRunLoopCommonModes
// string for the common modes), the kind (1 source, 2 timer, 3
// observer), the item (retained).

constexpr u64 SIZE = 184;
constexpr u64 K_SOURCE = 1;
constexpr u64 K_TIMER = 2;
constexpr u64 K_OBSERVER = 3;

static u64 DEFAULT_MODE = 0;
static u64 COMMON_MODES = 0;
static u64 MAIN = 0;
@thread_local static u64 CURRENT = 0;
// Every run loop (so an invalidated item leaves all of them).
static u64 ALL = 0;
static u64 ALL_N = 0;
static u64 ALL_CAP = 0;

u64 immortal(u64 s) {
    base.store32(s + 12, 0xffffffff);
    return s;
}
public u64 default_mode() { unsafe { return DEFAULT_MODE; } }
public u64 common_modes() { unsafe { return COMMON_MODES; } }

public bool is_runloop(u64 o) { return o != 0 && base.type_of(o) == TYPE; }

u64 make_loop(bool main) {
    u64 rl = base.create(TYPE, usize(SIZE), 0);
    if (rl == 0) base.fatal("CFRunLoop: out of memory");
    c_int efd = -1;
    unsafe { efd = eventfd(0, 0x80800); }   // EFD_CLOEXEC | EFD_NONBLOCK
    if (efd < 0) base.fatal("CFRunLoop: eventfd failed");
    wr(rl, 16, u64(efd));
    u64 cm = array.make(object.array_callbacks(), true);
    array.append(cm, default_mode());
    wr(rl, 136, cm);
    wr(rl, 160, main ? 1 : 0);
    unsafe {
        if (ALL_N == ALL_CAP) {
            ALL_CAP = ALL_CAP == 0 ? 8 : ALL_CAP * 2;
            ALL = ALL == 0 ? base.mem_alloc(usize(ALL_CAP * 8)) : base.mem_grow(ALL, usize(ALL_CAP * 8));
        }
        base.store64(ALL + ALL_N * 8, rl);
        ALL_N++;
    }
    return rl;
}

bool on_main_thread() {
    unsafe { return syscall(186) == c_long(getpid()); }
}

public extern "C" u64 quasar_CFRunLoopGetTypeID() { return TYPE; }
public extern "C" u64 quasar_CFRunLoopGetMain() {
    lock();
    u64 m = 0;
    unsafe {
        if (MAIN == 0) MAIN = make_loop(true);
        m = MAIN;
    }
    unlock();
    return m;
}
public extern "C" u64 quasar_CFRunLoopGetCurrent() {
    unsafe {
        if (CURRENT != 0) return CURRENT;
    }
    u64 rl = 0;
    if (on_main_thread()) {
        rl = quasar_CFRunLoopGetMain();
    } else {
        lock();
        rl = make_loop(false);
        unlock();
    }
    unsafe { CURRENT = rl; }
    return rl;
}
// The main run loop, if one was made (for the main queue's wakeups).
public void wake_main() {
    lock();
    u64 m = 0;
    unsafe { m = MAIN; }
    if (m != 0) wake_locked(m);
    unlock();
}
void wake_locked(u64 rl) {
    wr(rl, 96, 1);
    u64[1] one = {1};
    unsafe { c_long ignored = write(c_int(rd(rl, 16)), ptr_from_addr::<u8>(usize(addr(&one[0]))), 8); }
}
// Empties rl's eventfd (the lock held).
void drain_wake(u64 rl) {
    u64[1] v = {0};
    unsafe { c_long ignored = read(c_int(rd(rl, 16)), ptr_from_addr::<u8>(usize(addr(&mut v[0]))), 8); }
}
public u64 wrapper(u64 rl) { return rd(rl, 168); }
public void set_wrapper(u64 rl, u64 w) { wr(rl, 168, w); }

// Whether entry mode m covers mode (the lock held).
bool covers(u64 rl, u64 m, u64 mode) {
    if (m == mode || string.equal(m, mode)) return true;
    if (!string.equal(m, common_modes())) return false;
    u64 cm = rd(rl, 136);
    for (i64 i = 0; i < array.count(cm); i++) {
        if (string.equal(array.value(cm, i), mode)) return true;
    }
    return false;
}
bool is_common(u64 rl, u64 mode) {
    u64 cm = rd(rl, 136);
    for (i64 i = 0; i < array.count(cm); i++) {
        if (string.equal(array.value(cm, i), mode)) return true;
    }
    return false;
}
u64 entry(u64 rl, u64 i) { return rd(rl, 112) + i * 32; }
u64 entries(u64 rl) { return rd(rl, 120); }

// The entry of item in exactly mode m, or ~0.
u64 find(u64 rl, u64 kind, u64 item, u64 m) {
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) == kind && rd(e, 16) == item && (rd(e, 0) == m || string.equal(rd(e, 0), m))) return i;
    }
    return 0xffffffffffffffff;
}
// Adds item to mode m (the lock held); false when it was there already.
bool add_entry(u64 rl, u64 kind, u64 item, u64 m) {
    if (find(rl, kind, item, m) != 0xffffffffffffffff) return false;
    u64 n = entries(rl);
    u64 cap = rd(rl, 128);
    if (n == cap) {
        cap = cap == 0 ? 8 : cap * 2;
        wr(rl, 112, rd(rl, 112) == 0 ? base.mem_alloc(usize(cap * 32)) : base.mem_grow(rd(rl, 112), usize(cap * 32)));
        wr(rl, 128, cap);
    }
    u64 e = entry(rl, n);
    u64 copy = string.quasar_CFStringCreateCopy(0, m);
    wr(e, 0, copy);
    wr(e, 8, kind);
    object.retain(item);
    wr(e, 16, item);
    wr(rl, 120, n + 1);
    return true;
}
// Removes entry i (the lock held); its item and mode are released later.
// A source's cancel callback is queued too.
void remove_entry(u64 rl, u64 i) {
    u64 e = entry(rl, i);
    u64 m = rd(e, 0);
    u64 kind = rd(e, 8);
    u64 item = rd(e, 16);
    u64 n = entries(rl);
    for (u64 k = i; k + 1 < n; k++) base.copy(entry(rl, k), entry(rl, k + 1), 32);
    wr(rl, 120, n - 1);
    if (kind == K_SOURCE && rd(item, S_CANCEL) != 0) {
        later(A_CANCEL, rd(item, S_CANCEL), rd(item, S_INFO), rl, m);
    } else {
        release_later(m);
    }
    release_later(item);
}
// Removes item from every mode of every run loop (the lock held).
void remove_everywhere(u64 kind, u64 item) {
    u64 all = 0;
    u64 n = 0;
    unsafe {
        all = ALL;
        n = ALL_N;
    }
    for (u64 r = 0; r < n; r++) {
        u64 rl = base.load64(all + r * 8);
        u64 i = 0;
        while (i < entries(rl)) {
            u64 e = entry(rl, i);
            if (rd(e, 8) == kind && rd(e, 16) == item) {
                remove_entry(rl, i);
            } else {
                i++;
            }
        }
    }
}

void need_loop(u64 rl, str what) { if (!is_runloop(rl)) base.fatal_in(what, "not a CFRunLoop"); }
void need_mode(u64 m, str what) { if (m == 0 || !string.is_string(m)) base.fatal_in(what, "the mode is not a string"); }

public extern "C" u64 quasar_CFRunLoopCopyCurrentMode(u64 rl) {
    need_loop(rl, "CFRunLoopCopyCurrentMode");
    lock();
    u64 m = rd(rl, 104);
    if (m != 0) object.retain(m);
    unlock();
    return m;
}
public extern "C" u64 quasar_CFRunLoopCopyAllModes(u64 rl) {
    need_loop(rl, "CFRunLoopCopyAllModes");
    u64 r = array.make(object.array_callbacks(), true);
    lock();
    u64 cm = rd(rl, 136);
    for (i64 i = 0; i < array.count(cm); i++) array.append(r, array.value(cm, i));
    for (u64 i = 0; i < entries(rl); i++) {
        u64 m = rd(entry(rl, i), 0);
        if (string.equal(m, common_modes())) continue;
        bool seen = false;
        for (i64 k = 0; k < array.count(r); k++) seen = seen || string.equal(array.value(r, k), m);
        if (!seen) array.append(r, m);
    }
    unlock();
    return r;
}
public extern "C" void quasar_CFRunLoopAddCommonMode(u64 rl, u64 mode) {
    need_loop(rl, "CFRunLoopAddCommonMode");
    need_mode(mode, "CFRunLoopAddCommonMode");
    lock();
    if (!is_common(rl, mode)) array.append(rd(rl, 136), mode);
    unlock();
}

// ---- timers ----------------------------------------------------------------------------------
//
// +16 next fire date, +24 interval (0 or less: once), +32 tolerance, +40
// order, +48 callout, +56..+88 the context's info, retain, release and
// copyDescription, +88 valid, +96 the run loop it was added to, +104 the
// callout's info is a copied block, +112 the Foundation side's data
// (objc/frunloop.nc), +120 a counter of fire-date changes.

constexpr u64 TIMER_SIZE = 128;
constexpr u64 T_FIRE = 16;
constexpr u64 T_INTERVAL = 24;
constexpr u64 T_TOLERANCE = 32;
constexpr u64 T_ORDER = 40;
constexpr u64 T_CALLOUT = 48;
constexpr u64 T_INFO = 56;
constexpr u64 T_RETAIN = 64;
constexpr u64 T_RELEASE = 72;
constexpr u64 T_DESCRIBE = 80;
constexpr u64 T_VALID = 88;
constexpr u64 T_LOOP = 96;
constexpr u64 T_BLOCK = 104;
public constexpr u64 T_EXTRA = 112;
constexpr u64 T_CHANGES = 120;

public bool is_timer(u64 o) { return o != 0 && base.type_of(o) == TYPE_TIMER; }
void need_timer(u64 t, str what) { if (!is_timer(t)) base.fatal_in(what, "not a CFRunLoopTimer"); }

// The context's 5 words (version, info, retain, release, copyDescription)
// at ctx, kept from +at; info is retained with the retain callback.
void take_context(u64 o, u64 at, u64 ctx) {
    if (ctx == 0) return;
    u64 info = rd(ctx, 8);
    u64 retain = rd(ctx, 16);
    if (retain != 0 && info != 0) info = base.call1(retain, info);
    wr(o, at, info);
    wr(o, at + 8, retain);
    wr(o, at + 16, rd(ctx, 24));
    wr(o, at + 24, rd(ctx, 32));
}
void give_context(u64 o, u64 at, u64 ctx) {
    if (ctx == 0) return;
    wr(ctx, 0, 0);
    wr(ctx, 8, rd(o, at));
    wr(ctx, 16, rd(o, at + 8));
    wr(ctx, 24, rd(o, at + 16));
    wr(ctx, 32, rd(o, at + 24));
}

public u64 make_timer(f64 fire, f64 interval, i64 order, u64 callout, u64 ctx) {
    u64 t = base.create(TYPE_TIMER, usize(TIMER_SIZE), 0);
    if (t == 0) base.fatal("CFRunLoopTimer: out of memory");
    wrf(t, T_FIRE, fire);
    wrf(t, T_INTERVAL, interval > 0.0 ? interval : 0.0);
    wr(t, T_ORDER, bitcast::<u64>(order));
    wr(t, T_CALLOUT, callout);
    wr(t, T_VALID, 1);
    take_context(t, T_INFO, ctx);
    return t;
}
public extern "C" u64 quasar_CFRunLoopTimerGetTypeID() { return TYPE_TIMER; }
public extern "C" u64 quasar_CFRunLoopTimerCreate(u64 alloc, f64 fire, f64 interval, u64 flags, i64 order, u64 callout, u64 ctx) {
    return make_timer(fire, interval, order, callout, ctx);
}
extern "C" void quasar_cf_timer_block(u64 t, u64 b) { u64 r = base.call2(invoke_of(b), b, t); }
public extern "C" u64 quasar_CFRunLoopTimerCreateWithHandler(u64 alloc, f64 fire, f64 interval, u64 flags, i64 order, u64 b) {
    if (b == 0) base.fatal_in("CFRunLoopTimerCreateWithHandler", "NULL block");
    u64 t = make_timer(fire, interval, order, base.fn_addr(quasar_cf_timer_block), 0);
    wr(t, T_INFO, block_copy(b));
    wr(t, T_BLOCK, 1);
    return t;
}
public extern "C" f64 quasar_CFRunLoopTimerGetNextFireDate(u64 t) {
    need_timer(t, "CFRunLoopTimerGetNextFireDate");
    return rdf(t, T_FIRE);
}
public extern "C" void quasar_CFRunLoopTimerSetNextFireDate(u64 t, f64 when) {
    need_timer(t, "CFRunLoopTimerSetNextFireDate");
    lock();
    if (rd(t, T_VALID) != 0) {
        wrf(t, T_FIRE, when);
        wr(t, T_CHANGES, rd(t, T_CHANGES) + 1);
        if (rd(t, T_LOOP) != 0) wake_locked(rd(t, T_LOOP));
    }
    unlock();
}
public extern "C" f64 quasar_CFRunLoopTimerGetInterval(u64 t) {
    need_timer(t, "CFRunLoopTimerGetInterval");
    return rdf(t, T_INTERVAL);
}
public extern "C" u8 quasar_CFRunLoopTimerDoesRepeat(u64 t) {
    need_timer(t, "CFRunLoopTimerDoesRepeat");
    return rdf(t, T_INTERVAL) > 0.0 ? 1 : 0;
}
public extern "C" i64 quasar_CFRunLoopTimerGetOrder(u64 t) {
    need_timer(t, "CFRunLoopTimerGetOrder");
    return bitcast::<i64>(rd(t, T_ORDER));
}
public extern "C" u8 quasar_CFRunLoopTimerIsValid(u64 t) {
    need_timer(t, "CFRunLoopTimerIsValid");
    return rd(t, T_VALID) != 0 ? 1 : 0;
}
public extern "C" f64 quasar_CFRunLoopTimerGetTolerance(u64 t) {
    need_timer(t, "CFRunLoopTimerGetTolerance");
    return rdf(t, T_TOLERANCE);
}
public extern "C" void quasar_CFRunLoopTimerSetTolerance(u64 t, f64 v) {
    need_timer(t, "CFRunLoopTimerSetTolerance");
    wrf(t, T_TOLERANCE, v > 0.0 ? v : 0.0);
}
public extern "C" void quasar_CFRunLoopTimerGetContext(u64 t, u64 ctx) {
    need_timer(t, "CFRunLoopTimerGetContext");
    if (rd(t, T_BLOCK) == 0) give_context(t, T_INFO, ctx);
}
// Invalidates t (the lock held): out of every run loop, its info released.
void invalidate_timer_locked(u64 t) {
    if (rd(t, T_VALID) == 0) return;
    wr(t, T_VALID, 0);
    remove_everywhere(K_TIMER, t);
    wr(t, T_LOOP, 0);
    u64 info = rd(t, T_INFO);
    wr(t, T_INFO, 0);
    if (rd(t, T_BLOCK) != 0) {
        unsafe { if (BLOCK_RELEASE != 0 && info != 0) later(A_CALL1, BLOCK_RELEASE, info, 0, 0); }
    } else if (rd(t, T_RELEASE) != 0 && info != 0) {
        later(A_CALL1, rd(t, T_RELEASE), info, 0, 0);
    }
}
public extern "C" void quasar_CFRunLoopTimerInvalidate(u64 t) {
    need_timer(t, "CFRunLoopTimerInvalidate");
    lock();
    invalidate_timer_locked(t);
    unlock();
}
extern "C" void quasar_cf_timer_finalize_op(u64 t) {
    if (rd(t, T_VALID) == 0) return;
    u64 info = rd(t, T_INFO);
    if (rd(t, T_BLOCK) != 0) {
        block_release(info);
    } else if (rd(t, T_RELEASE) != 0 && info != 0) {
        u64 r = base.call1(rd(t, T_RELEASE), info);
    }
}

public extern "C" void quasar_CFRunLoopAddTimer(u64 rl, u64 t, u64 mode) {
    need_loop(rl, "CFRunLoopAddTimer");
    need_timer(t, "CFRunLoopAddTimer");
    need_mode(mode, "CFRunLoopAddTimer");
    lock();
    if (rd(t, T_VALID) != 0) {
        u64 other = rd(t, T_LOOP);
        if (other != 0 && other != rl) {
            log.warn("CFRunLoopAddTimer: a timer can be in one run loop only; not added");
        } else {
            wr(t, T_LOOP, rl);
            if (add_entry(rl, K_TIMER, t, mode)) wake_locked(rl);
        }
    }
    unlock();
}
public extern "C" void quasar_CFRunLoopRemoveTimer(u64 rl, u64 t, u64 mode) {
    need_loop(rl, "CFRunLoopRemoveTimer");
    lock();
    u64 i = find(rl, K_TIMER, t, mode);
    if (i != 0xffffffffffffffff) remove_entry(rl, i);
    bool any = false;
    for (u64 k = 0; k < entries(rl); k++) any = any || (rd(entry(rl, k), 8) == K_TIMER && rd(entry(rl, k), 16) == t);
    if (!any && is_timer(t)) wr(t, T_LOOP, 0);
    unlock();
}
public extern "C" u8 quasar_CFRunLoopContainsTimer(u64 rl, u64 t, u64 mode) {
    need_loop(rl, "CFRunLoopContainsTimer");
    lock();
    bool r = false;
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) == K_TIMER && rd(e, 16) == t && covers(rl, rd(e, 0), mode)) r = true;
    }
    unlock();
    return r ? 1 : 0;
}
// The earliest fire date of the valid timers in mode (FOREVER past now when
// there are none; the lock held).
f64 next_timer_locked(u64 rl, u64 mode) {
    f64 best = 0.0;
    bool any = false;
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) != K_TIMER || !covers(rl, rd(e, 0), mode)) continue;
        u64 t = rd(e, 16);
        if (rd(t, T_VALID) == 0) continue;
        f64 f = rdf(t, T_FIRE);
        if (!any || f < best) best = f;
        any = true;
    }
    return any ? best : object.quasar_CFAbsoluteTimeGetCurrent() + FOREVER;
}
public extern "C" f64 quasar_CFRunLoopGetNextTimerFireDate(u64 rl, u64 mode) {
    need_loop(rl, "CFRunLoopGetNextTimerFireDate");
    lock();
    bool any = false;
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) == K_TIMER && covers(rl, rd(e, 0), mode) && rd(rd(e, 16), T_VALID) != 0) any = true;
    }
    f64 r = any ? next_timer_locked(rl, mode) : 0.0;
    unlock();
    return r;
}

// ---- sources (version 0) ---------------------------------------------------------------------
//
// +16 order, +24 signalled, +32 valid, +40 the context's version, info,
// retain, release, copyDescription, equal, hash, schedule, cancel,
// perform (10 words, to +120), +120 the CFFileDescriptor it was made for
// (CFFileDescriptorCreateRunLoopSource; retained through the context's
// info) or 0.

constexpr u64 SOURCE_SIZE = 128;
constexpr u64 S_ORDER = 16;
constexpr u64 S_SIGNALLED = 24;
constexpr u64 S_VALID = 32;
constexpr u64 S_INFO = 48;
constexpr u64 S_RELEASE = 64;
constexpr u64 S_SCHEDULE = 96;
constexpr u64 S_CANCEL = 104;
constexpr u64 S_PERFORM = 112;
constexpr u64 S_FDESC = 120;

public bool is_source(u64 o) { return o != 0 && base.type_of(o) == TYPE_SOURCE; }
void need_source(u64 s, str what) { if (!is_source(s)) base.fatal_in(what, "not a CFRunLoopSource"); }

public extern "C" u64 quasar_CFRunLoopSourceGetTypeID() { return TYPE_SOURCE; }
public extern "C" u64 quasar_CFRunLoopSourceCreate(u64 alloc, i64 order, u64 ctx) {
    if (ctx == 0) base.fatal_in("CFRunLoopSourceCreate", "NULL context");
    if (rd(ctx, 0) != 0) {
        log.warn("CFRunLoopSourceCreate: version {} (Mach port) sources are not supported; returning NULL", rd(ctx, 0));
        return 0;
    }
    u64 s = base.create(TYPE_SOURCE, usize(SOURCE_SIZE), 0);
    if (s == 0) base.fatal("CFRunLoopSource: out of memory");
    wr(s, S_ORDER, bitcast::<u64>(order));
    wr(s, S_VALID, 1);
    base.copy(s + 40, ctx, 80);
    u64 retain = rd(ctx, 16);
    if (retain != 0 && rd(ctx, 8) != 0) wr(s, S_INFO, base.call1(retain, rd(ctx, 8)));
    return s;
}
public extern "C" i64 quasar_CFRunLoopSourceGetOrder(u64 s) {
    need_source(s, "CFRunLoopSourceGetOrder");
    return bitcast::<i64>(rd(s, S_ORDER));
}
public extern "C" u8 quasar_CFRunLoopSourceIsValid(u64 s) {
    need_source(s, "CFRunLoopSourceIsValid");
    lock();
    // A descriptor's source is valid only while its descriptor is (one
    // that was in no run loop when the descriptor was invalidated was not
    // reached then).
    bool v = rd(s, S_VALID) != 0 && (rd(s, S_FDESC) == 0 || rd(rd(s, S_FDESC), F_VALID) != 0);
    unlock();
    return v ? 1 : 0;
}
public extern "C" void quasar_CFRunLoopSourceGetContext(u64 s, u64 ctx) {
    need_source(s, "CFRunLoopSourceGetContext");
    if (ctx != 0) base.copy(ctx, s + 40, 80);
}
// Marks s ready to perform; the run loop must be woken to see it at once
// (CFRunLoopWakeUp), as on macOS.
public extern "C" void quasar_CFRunLoopSourceSignal(u64 s) {
    need_source(s, "CFRunLoopSourceSignal");
    lock();
    if (rd(s, S_VALID) != 0) wr(s, S_SIGNALLED, 1);
    unlock();
}
public extern "C" void quasar_CFRunLoopSourceInvalidate(u64 s) {
    need_source(s, "CFRunLoopSourceInvalidate");
    lock();
    if (rd(s, S_VALID) != 0) {
        wr(s, S_VALID, 0);
        wr(s, S_SIGNALLED, 0);
        remove_everywhere(K_SOURCE, s);
    }
    unlock();
}
extern "C" void quasar_cf_source_finalize_op(u64 s) {
    if (rd(s, S_RELEASE) != 0 && rd(s, S_INFO) != 0) u64 r = base.call1(rd(s, S_RELEASE), rd(s, S_INFO));
}
public extern "C" void quasar_CFRunLoopAddSource(u64 rl, u64 s, u64 mode) {
    need_loop(rl, "CFRunLoopAddSource");
    need_source(s, "CFRunLoopAddSource");
    need_mode(mode, "CFRunLoopAddSource");
    lock();
    bool added = rd(s, S_VALID) != 0 && (rd(s, S_FDESC) == 0 || rd(rd(s, S_FDESC), F_VALID) != 0) && add_entry(rl, K_SOURCE, s, mode);
    if (added) wake_locked(rl);
    unlock();
    if (added && rd(s, S_SCHEDULE) != 0) u64 r = base.call3(rd(s, S_SCHEDULE), rd(s, S_INFO), rl, mode);
}
public extern "C" void quasar_CFRunLoopRemoveSource(u64 rl, u64 s, u64 mode) {
    need_loop(rl, "CFRunLoopRemoveSource");
    lock();
    u64 i = find(rl, K_SOURCE, s, mode);
    if (i != 0xffffffffffffffff) remove_entry(rl, i);
    unlock();
}
public extern "C" u8 quasar_CFRunLoopContainsSource(u64 rl, u64 s, u64 mode) {
    need_loop(rl, "CFRunLoopContainsSource");
    lock();
    bool r = false;
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) == K_SOURCE && rd(e, 16) == s && covers(rl, rd(e, 0), mode)) r = true;
    }
    unlock();
    return r ? 1 : 0;
}

// ---- observers -------------------------------------------------------------------------------
//
// +16 activities, +24 repeats, +32 order, +40 callout, +48..+80 the
// context's info, retain, release, copyDescription, +80 valid, +88 the
// info is a copied block.

constexpr u64 OBSERVER_SIZE = 96;
constexpr u64 O_ACTIVITIES = 16;
constexpr u64 O_REPEATS = 24;
constexpr u64 O_ORDER = 32;
constexpr u64 O_CALLOUT = 40;
constexpr u64 O_INFO = 48;
constexpr u64 O_RELEASE = 64;
constexpr u64 O_VALID = 80;
constexpr u64 O_BLOCK = 88;

public bool is_observer(u64 o) { return o != 0 && base.type_of(o) == TYPE_OBSERVER; }
void need_observer(u64 o, str what) { if (!is_observer(o)) base.fatal_in(what, "not a CFRunLoopObserver"); }

u64 make_observer(u64 activities, bool repeats, i64 order, u64 callout, u64 ctx) {
    u64 o = base.create(TYPE_OBSERVER, usize(OBSERVER_SIZE), 0);
    if (o == 0) base.fatal("CFRunLoopObserver: out of memory");
    wr(o, O_ACTIVITIES, activities);
    wr(o, O_REPEATS, repeats ? 1 : 0);
    wr(o, O_ORDER, bitcast::<u64>(order));
    wr(o, O_CALLOUT, callout);
    wr(o, O_VALID, 1);
    take_context(o, O_INFO, ctx);
    return o;
}
public extern "C" u64 quasar_CFRunLoopObserverGetTypeID() { return TYPE_OBSERVER; }
public extern "C" u64 quasar_CFRunLoopObserverCreate(u64 alloc, u64 activities, u8 repeats, i64 order, u64 callout, u64 ctx) {
    return make_observer(activities, repeats != 0, order, callout, ctx);
}
extern "C" void quasar_cf_observer_block(u64 o, u64 activity, u64 b) { u64 r = base.call3(invoke_of(b), b, o, activity); }
public extern "C" u64 quasar_CFRunLoopObserverCreateWithHandler(u64 alloc, u64 activities, u8 repeats, i64 order, u64 b) {
    if (b == 0) base.fatal_in("CFRunLoopObserverCreateWithHandler", "NULL block");
    u64 o = make_observer(activities, repeats != 0, order, base.fn_addr(quasar_cf_observer_block), 0);
    wr(o, O_INFO, block_copy(b));
    wr(o, O_BLOCK, 1);
    return o;
}
public extern "C" u64 quasar_CFRunLoopObserverGetActivities(u64 o) {
    need_observer(o, "CFRunLoopObserverGetActivities");
    return rd(o, O_ACTIVITIES);
}
public extern "C" u8 quasar_CFRunLoopObserverDoesRepeat(u64 o) {
    need_observer(o, "CFRunLoopObserverDoesRepeat");
    return u8(rd(o, O_REPEATS));
}
public extern "C" i64 quasar_CFRunLoopObserverGetOrder(u64 o) {
    need_observer(o, "CFRunLoopObserverGetOrder");
    return bitcast::<i64>(rd(o, O_ORDER));
}
public extern "C" u8 quasar_CFRunLoopObserverIsValid(u64 o) {
    need_observer(o, "CFRunLoopObserverIsValid");
    return rd(o, O_VALID) != 0 ? 1 : 0;
}
public extern "C" void quasar_CFRunLoopObserverGetContext(u64 o, u64 ctx) {
    need_observer(o, "CFRunLoopObserverGetContext");
    if (rd(o, O_BLOCK) == 0) give_context(o, O_INFO, ctx);
}
void invalidate_observer_locked(u64 o) {
    if (rd(o, O_VALID) == 0) return;
    wr(o, O_VALID, 0);
    remove_everywhere(K_OBSERVER, o);
    u64 info = rd(o, O_INFO);
    wr(o, O_INFO, 0);
    if (rd(o, O_BLOCK) != 0) {
        unsafe { if (BLOCK_RELEASE != 0 && info != 0) later(A_CALL1, BLOCK_RELEASE, info, 0, 0); }
    } else if (rd(o, O_RELEASE) != 0 && info != 0) {
        later(A_CALL1, rd(o, O_RELEASE), info, 0, 0);
    }
}
public extern "C" void quasar_CFRunLoopObserverInvalidate(u64 o) {
    need_observer(o, "CFRunLoopObserverInvalidate");
    lock();
    invalidate_observer_locked(o);
    unlock();
}
extern "C" void quasar_cf_observer_finalize_op(u64 o) {
    if (rd(o, O_VALID) == 0) return;
    u64 info = rd(o, O_INFO);
    if (rd(o, O_BLOCK) != 0) {
        block_release(info);
    } else if (rd(o, O_RELEASE) != 0 && info != 0) {
        u64 r = base.call1(rd(o, O_RELEASE), info);
    }
}
public extern "C" void quasar_CFRunLoopAddObserver(u64 rl, u64 o, u64 mode) {
    need_loop(rl, "CFRunLoopAddObserver");
    need_observer(o, "CFRunLoopAddObserver");
    need_mode(mode, "CFRunLoopAddObserver");
    lock();
    if (rd(o, O_VALID) != 0) bool added = add_entry(rl, K_OBSERVER, o, mode);
    unlock();
}
public extern "C" void quasar_CFRunLoopRemoveObserver(u64 rl, u64 o, u64 mode) {
    need_loop(rl, "CFRunLoopRemoveObserver");
    lock();
    u64 i = find(rl, K_OBSERVER, o, mode);
    if (i != 0xffffffffffffffff) remove_entry(rl, i);
    unlock();
}
public extern "C" u8 quasar_CFRunLoopContainsObserver(u64 rl, u64 o, u64 mode) {
    need_loop(rl, "CFRunLoopContainsObserver");
    lock();
    bool r = false;
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) == K_OBSERVER && rd(e, 16) == o && covers(rl, rd(e, 0), mode)) r = true;
    }
    unlock();
    return r ? 1 : 0;
}

// ---- file descriptors (docs/APPKIT.md A1) ---------------------------------------------------
//
// A CFFileDescriptor: +16 the descriptor, +24 close on invalidation, +32
// valid, +40 the callout, +48 the context (version, info, retain,
// release, copyDescription: 5 words, to +88), +88 the callback types
// enabled (1 read, 2 write), +96 those fired and not yet called back.
// Each CFFileDescriptorCreateRunLoopSource makes a new version-0 source
// whose info is the object (retained by the source); the object does not
// point to its sources, and finds them through the run loops' entries
// when it is invalidated or its callbacks are enabled.

constexpr u64 FD_SIZE = 104;
constexpr u64 F_FD = 16;
constexpr u64 F_CLOSE = 24;
constexpr u64 F_VALID = 32;
constexpr u64 F_CALLOUT = 40;
constexpr u64 F_INFO = 56;
constexpr u64 F_RELEASE = 72;
constexpr u64 F_ENABLED = 88;
constexpr u64 F_FIRED = 96;

public bool is_file_descriptor(u64 o) { return o != 0 && base.type_of(o) == TYPE_FILE_DESCRIPTOR; }
void need_fd(u64 f, str what) { if (!is_file_descriptor(f)) base.fatal_in(what, "not a CFFileDescriptor"); }

public extern "C" u64 quasar_CFFileDescriptorGetTypeID() { return TYPE_FILE_DESCRIPTOR; }
public extern "C" u64 quasar_CFFileDescriptorCreate(u64 alloc, i32 fd, u8 close_on_invalidate, u64 callout, u64 ctx) {
    if (fd < 0) {
        log.warn("CFFileDescriptorCreate: {} is not a descriptor; returning NULL", fd);
        return 0;
    }
    u64 f = base.create(TYPE_FILE_DESCRIPTOR, usize(FD_SIZE), 0);
    if (f == 0) base.fatal("CFFileDescriptor: out of memory");
    wr(f, F_FD, u64(fd));
    wr(f, F_CLOSE, close_on_invalidate != 0 ? 1 : 0);
    wr(f, F_VALID, 1);
    wr(f, F_CALLOUT, callout);
    if (ctx != 0) {
        base.copy(f + 48, ctx, 40);
        u64 retain = rd(ctx, 16);
        if (retain != 0 && rd(ctx, 8) != 0) wr(f, F_INFO, base.call1(retain, rd(ctx, 8)));
    }
    return f;
}
public extern "C" i32 quasar_CFFileDescriptorGetNativeDescriptor(u64 f) {
    need_fd(f, "CFFileDescriptorGetNativeDescriptor");
    return i32(bitcast::<i64>(rd(f, F_FD)));
}
public extern "C" void quasar_CFFileDescriptorGetContext(u64 f, u64 ctx) {
    need_fd(f, "CFFileDescriptorGetContext");
    if (ctx != 0) base.copy(ctx, f + 48, 40);
}
// Wakes every run loop that has a source of f (the lock held), so that a
// waiting one polls f's new callback types.
void wake_for_fd(u64 f) {
    u64 all = 0;
    u64 n = 0;
    unsafe {
        all = ALL;
        n = ALL_N;
    }
    for (u64 j = 0; j < n; j++) {
        u64 rl = base.load64(all + j * 8);
        bool has = false;
        for (u64 i = 0; i < entries(rl); i++) {
            u64 e = entry(rl, i);
            if (rd(e, 8) == K_SOURCE && rd(rd(e, 16), S_FDESC) == f) has = true;
        }
        if (has) wake_locked(rl);
    }
}
public extern "C" void quasar_CFFileDescriptorEnableCallBacks(u64 f, u64 types) {
    need_fd(f, "CFFileDescriptorEnableCallBacks");
    lock();
    if (rd(f, F_VALID) != 0 && (types & 3) != 0) {
        wr(f, F_ENABLED, rd(f, F_ENABLED) | (types & 3));
        wake_for_fd(f);
    }
    unlock();
}
public extern "C" void quasar_CFFileDescriptorDisableCallBacks(u64 f, u64 types) {
    need_fd(f, "CFFileDescriptorDisableCallBacks");
    lock();
    wr(f, F_ENABLED, rd(f, F_ENABLED) & ~(types & 3));
    unlock();
}
public extern "C" u8 quasar_CFFileDescriptorIsValid(u64 f) {
    need_fd(f, "CFFileDescriptorIsValid");
    lock();
    bool v = rd(f, F_VALID) != 0;
    unlock();
    return v ? 1 : 0;
}
// Invalidates f (the lock held): its sources leave every run loop, and the
// descriptor is closed if f was made to close it. Whether it was valid.
bool invalidate_fd_locked(u64 f) {
    if (rd(f, F_VALID) == 0) return false;
    wr(f, F_VALID, 0);
    wr(f, F_ENABLED, 0);
    wr(f, F_FIRED, 0);
    u64 all = 0;
    u64 n = 0;
    unsafe {
        all = ALL;
        n = ALL_N;
    }
    for (u64 j = 0; j < n; j++) {
        u64 rl = base.load64(all + j * 8);
        u64 i = 0;
        while (i < entries(rl)) {
            u64 e = entry(rl, i);
            u64 src = rd(e, 16);
            if (rd(e, 8) == K_SOURCE && rd(src, S_FDESC) == f) {
                wr(src, S_VALID, 0);
                wr(src, S_SIGNALLED, 0);
                remove_entry(rl, i);
            } else {
                i++;
            }
        }
    }
    if (rd(f, F_CLOSE) != 0) {
        unsafe { c_int ignored = close(c_int(rd(f, F_FD))); }
    }
    return true;
}
public extern "C" void quasar_CFFileDescriptorInvalidate(u64 f) {
    need_fd(f, "CFFileDescriptorInvalidate");
    lock();
    bool ignored = invalidate_fd_locked(f);
    unlock();
}
extern "C" void quasar_cf_fd_finalize_op(u64 f) {
    lock();
    bool ignored = invalidate_fd_locked(f);
    unlock();
    if (rd(f, F_RELEASE) != 0 && rd(f, F_INFO) != 0) u64 r = base.call1(rd(f, F_RELEASE), rd(f, F_INFO));
}
extern "C" u64 quasar_cf_fd_retain_op(u64 f) {
    object.retain(f);
    return f;
}
extern "C" void quasar_cf_fd_release_op(u64 f) { object.release(f); }
// A source's perform: f's callout with the types that fired.
extern "C" void quasar_cf_fd_perform_op(u64 f) {
    lock();
    u64 fired = rd(f, F_FIRED);
    wr(f, F_FIRED, 0);
    bool go = rd(f, F_VALID) != 0 && fired != 0;
    u64 callout = rd(f, F_CALLOUT);
    u64 info = rd(f, F_INFO);
    unlock();
    if (go && callout != 0) u64 r = base.call3(callout, f, fired, info);
}
public extern "C" u64 quasar_CFFileDescriptorCreateRunLoopSource(u64 alloc, u64 f, i64 order) {
    need_fd(f, "CFFileDescriptorCreateRunLoopSource");
    lock();
    bool valid = rd(f, F_VALID) != 0;
    unlock();
    if (!valid) return 0;
    u64[10] ctx = {};
    ctx[1] = f;
    ctx[2] = base.fn_addr(quasar_cf_fd_retain_op);
    ctx[3] = base.fn_addr(quasar_cf_fd_release_op);
    ctx[9] = base.fn_addr(quasar_cf_fd_perform_op);
    u64 s = quasar_CFRunLoopSourceCreate(alloc, order, u64(addr(&ctx[0])));
    wr(s, S_FDESC, f);
    return s;
}

// ---- blocks ----------------------------------------------------------------------------------
//
// A queued block: +0 next, +8 mode (retained, or a CFArray of modes), +16
// the copied block, or 0 for a function: +24 the function, +32 its
// argument (perform_fn).

public extern "C" void quasar_CFRunLoopPerformBlock(u64 rl, u64 mode, u64 b) {
    need_loop(rl, "CFRunLoopPerformBlock");
    if (b == 0 || mode == 0) return;
    u64 n = base.mem_zalloc(40);
    object.retain(mode);
    wr(n, 8, mode);
    wr(n, 16, block_copy(b));
    lock();
    if (rd(rl, 152) == 0) wr(rl, 144, n); else wr(rd(rl, 152), 0, n);
    wr(rl, 152, n);
    unlock();
}
// Queues func(arg) to run in rl in modes (a mode or a CFArray of modes),
// as a performed block is, and wakes rl (NSObject's performSelector:
// onThread: and onMainThread:).
public void perform_fn(u64 rl, u64 modes, u64 func, u64 arg) {
    u64 n = base.mem_zalloc(40);
    object.retain(modes);
    wr(n, 8, modes);
    wr(n, 24, func);
    wr(n, 32, arg);
    lock();
    if (rd(rl, 152) == 0) wr(rl, 144, n); else wr(rd(rl, 152), 0, n);
    wr(rl, 152, n);
    wake_locked(rl);
    unlock();
}
// Whether queued block n's modes cover mode.
bool block_in(u64 rl, u64 n, u64 mode) {
    u64 m = rd(n, 8);
    if (string.is_string(m)) return covers(rl, m, mode);
    if (base.type_of(m) == base.TYPE_ARRAY) {
        for (i64 i = 0; i < array.count(m); i++) {
            u64 x = array.value(m, i);
            if (string.is_string(x) && covers(rl, x, mode)) return true;
        }
    }
    return false;
}
bool blocks_waiting(u64 rl, u64 mode) {
    u64 n = rd(rl, 144);
    while (n != 0) {
        if (block_in(rl, n, mode)) return true;
        n = rd(n, 0);
    }
    return false;
}
// Runs the blocks queued for mode, in order; whether any ran.
bool do_blocks(u64 rl, u64 mode) {
    lock();
    // Take the blocks for mode off the list, keep the others.
    u64 take = 0;
    u64 take_tail = 0;
    u64 prev = 0;
    u64 n = rd(rl, 144);
    while (n != 0) {
        u64 next = rd(n, 0);
        if (block_in(rl, n, mode)) {
            if (prev == 0) wr(rl, 144, next); else wr(prev, 0, next);
            if (rd(rl, 152) == n) wr(rl, 152, prev);
            wr(n, 0, 0);
            if (take_tail == 0) take = n; else wr(take_tail, 0, n);
            take_tail = n;
        } else {
            prev = n;
        }
        n = next;
    }
    unlock();
    bool any = take != 0;
    while (take != 0) {
        u64 next = rd(take, 0);
        u64 b = rd(take, 16);
        if (b != 0) {
            u64 r = base.call1(invoke_of(b), b);
            block_release(b);
        } else {
            u64 r = base.call1(rd(take, 24), rd(take, 32));
        }
        object.release(rd(take, 8));
        base.mem_free(take);
        take = next;
    }
    return any;
}

// ---- running ---------------------------------------------------------------------------------

// The items of kind in mode with valid set at valid_off (and, for
// sources, signalled; for observers, the activity), retained, in order
// (the lock held). A list: count, then the items.
u64 collect(u64 rl, u64 kind, u64 mode, u64 activity) {
    u64 n = 0;
    u64 cap = 8;
    u64 list = base.mem_alloc(usize(cap * 8 + 8));
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) != kind || !covers(rl, rd(e, 0), mode)) continue;
        u64 it = rd(e, 16);
        if (kind == K_SOURCE && (rd(it, S_VALID) == 0 || rd(it, S_SIGNALLED) == 0)) continue;
        if (kind == K_OBSERVER && (rd(it, O_VALID) == 0 || (rd(it, O_ACTIVITIES) & activity) == 0)) continue;
        if (kind == K_TIMER && (rd(it, T_VALID) == 0 || rdf(it, T_FIRE) > bitcast::<f64>(activity))) continue;
        bool dup = false;
        for (u64 k = 0; k < n; k++) dup = dup || base.load64(list + 8 + k * 8) == it;
        if (dup) continue;
        if (n == cap) {
            cap = cap * 2;
            list = base.mem_grow(list, usize(cap * 8 + 8));
        }
        object.retain(it);
        // Insertion in order (timers: fire date, then order).
        u64 at = n;
        while (at > 0 && before(kind, it, base.load64(list + 8 + (at - 1) * 8))) {
            base.store64(list + 8 + at * 8, base.load64(list + 8 + (at - 1) * 8));
            at--;
        }
        base.store64(list + 8 + at * 8, it);
        n++;
    }
    base.store64(list, n);
    return list;
}
bool before(u64 kind, u64 a, u64 b) {
    if (kind == K_TIMER) {
        f64 fa = rdf(a, T_FIRE);
        f64 fb = rdf(b, T_FIRE);
        if (fa != fb) return fa < fb;
        return bitcast::<i64>(rd(a, T_ORDER)) < bitcast::<i64>(rd(b, T_ORDER));
    }
    u64 off = kind == K_SOURCE ? S_ORDER : O_ORDER;
    return bitcast::<i64>(rd(a, off)) < bitcast::<i64>(rd(b, off));
}
void drop_list(u64 list) {
    u64 n = base.load64(list);
    for (u64 k = 0; k < n; k++) object.release(base.load64(list + 8 + k * 8));
    base.mem_free(list);
}

void notify(u64 rl, u64 mode, u64 activity) {
    lock();
    u64 list = collect(rl, K_OBSERVER, mode, activity);
    unlock();
    u64 n = base.load64(list);
    for (u64 k = 0; k < n; k++) {
        u64 o = base.load64(list + 8 + k * 8);
        lock();
        bool go = rd(o, O_VALID) != 0;
        u64 callout = rd(o, O_CALLOUT);
        u64 info = rd(o, O_INFO);
        unlock();
        if (!go) continue;
        u64 r = base.call3(callout, o, activity, info);
        if (rd(o, O_REPEATS) == 0) {
            lock();
            invalidate_observer_locked(o);
            unlock();
        }
    }
    drop_list(list);
}

// Performs the signalled sources of mode; whether any was.
bool do_sources(u64 rl, u64 mode) {
    lock();
    u64 list = collect(rl, K_SOURCE, mode, 0);
    unlock();
    u64 n = base.load64(list);
    u64 done = 0;
    for (u64 k = 0; k < n; k++) {
        u64 s = base.load64(list + 8 + k * 8);
        lock();
        bool go = rd(s, S_VALID) != 0 && rd(s, S_SIGNALLED) != 0;
        wr(s, S_SIGNALLED, 0);
        unlock();
        if (!go) continue;
        if (rd(s, S_PERFORM) != 0) u64 r = base.call1(rd(s, S_PERFORM), rd(s, S_INFO));
        done++;
    }
    drop_list(list);
    return done > 0;
}

// Fires the timers of mode that are due.
void fire_timers(u64 rl, u64 mode) {
    f64 now = object.quasar_CFAbsoluteTimeGetCurrent();
    lock();
    u64 list = collect(rl, K_TIMER, mode, bitcast::<u64>(now));
    unlock();
    u64 n = base.load64(list);
    for (u64 k = 0; k < n; k++) {
        u64 t = base.load64(list + 8 + k * 8);
        lock();
        bool go = rd(t, T_VALID) != 0 && rdf(t, T_FIRE) <= now;
        u64 changes = rd(t, T_CHANGES);
        f64 fired = rdf(t, T_FIRE);
        u64 callout = rd(t, T_CALLOUT);
        u64 info = rd(t, T_INFO);
        unlock();
        if (!go) continue;
        u64 r = base.call2(callout, t, info);
        lock();
        // Unless the callout invalidated it or set its date: a repeating
        // timer's next date is the first after now; a one-shot timer ends.
        if (rd(t, T_VALID) != 0 && rd(t, T_CHANGES) == changes) {
            f64 iv = rdf(t, T_INTERVAL);
            if (iv > 0.0) {
                f64 at = object.quasar_CFAbsoluteTimeGetCurrent();
                f64 next = fired + iv;
                if (next <= at) {
                    f64 missed = (at - fired) / iv;
                    if (missed > 1.0e15) missed = 1.0e15;
                    next = fired + iv * (f64(i64(missed)) + 1.0);
                    if (next <= at) next = at + iv;
                }
                wrf(t, T_FIRE, next);
            } else {
                invalidate_timer_locked(t);
            }
        }
        unlock();
    }
    drop_list(list);
}

// Whether mode has nothing that can wake it (the lock held).
bool empty_locked(u64 rl, u64 mode) {
    unsafe { if (rd(rl, 160) != 0 && DRAIN_MAIN != 0 && is_common(rl, mode)) return false; }
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        u64 k = rd(e, 8);
        if (k == K_OBSERVER || !covers(rl, rd(e, 0), mode)) continue;
        u64 it = rd(e, 16);
        if (k == K_TIMER && rd(it, T_VALID) != 0) return false;
        if (k == K_SOURCE && rd(it, S_VALID) != 0) return false;
    }
    return !blocks_waiting(rl, mode);
}
// Whether mode has no sources, timers or blocks in rl (the main run loop
// in a common mode never is).
public bool is_empty(u64 rl, u64 mode) {
    lock();
    bool r = empty_locked(rl, mode);
    unlock();
    return r;
}
bool pending_locked(u64 rl, u64 mode) {
    if (rd(rl, 96) != 0 || blocks_waiting(rl, mode)) return true;
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) == K_SOURCE && covers(rl, rd(e, 0), mode) && rd(rd(e, 16), S_SIGNALLED) != 0) return true;
    }
    return false;
}

// Polls the descriptors of mode's file-descriptor sources, and rl's
// eventfd when wait is set, for at most secs (0: without waiting); the
// lock is held on entry and on return, and released while polling. A
// ready descriptor's callback types that were enabled are disabled and
// recorded as fired, and its source is signalled.
void poll_locked(u64 rl, u64 mode, f64 secs, bool wait) {
    // The sources, retained, and a pollfd (8 bytes) for each; the
    // eventfd's pollfd first when waiting.
    u64 cap = 8;
    u64 n = 0;
    u64 srcs = base.mem_alloc(usize(cap * 8));
    u64 fds = base.mem_alloc(usize((cap + 1) * 8));
    u64 first = 0;
    if (wait) {
        base.store32(fds, u32(rd(rl, 16)));
        base.store32(fds + 4, 1);   // POLLIN
        first = 1;
    }
    for (u64 i = 0; i < entries(rl); i++) {
        u64 e = entry(rl, i);
        if (rd(e, 8) != K_SOURCE || !covers(rl, rd(e, 0), mode)) continue;
        u64 src = rd(e, 16);
        u64 f = rd(src, S_FDESC);
        if (f == 0 || rd(src, S_VALID) == 0 || rd(f, F_VALID) == 0 || rd(f, F_ENABLED) == 0) continue;
        bool dup = false;
        for (u64 k = 0; k < n; k++) dup = dup || base.load64(srcs + k * 8) == src;
        if (dup) continue;
        if (n == cap) {
            cap = cap * 2;
            srcs = base.mem_grow(srcs, usize(cap * 8));
            fds = base.mem_grow(fds, usize((cap + 1) * 8));
        }
        object.retain(src);
        base.store64(srcs + n * 8, src);
        u64 en = rd(f, F_ENABLED);
        u64 p = fds + (first + n) * 8;
        base.store32(p, u32(rd(f, F_FD)));
        base.store32(p + 4, u32(((en & 1) != 0 ? 1 : 0) | ((en & 2) != 0 ? 4 : 0)));   // POLLIN, POLLOUT
        n++;
    }
    u64 total = first + n;
    u64 host = 0;
    unsafe { if (HOST_POLL != 0 && rl == MAIN) host = HOST_POLL; }
    if (host == 0 && (total == 0 || (n == 0 && !wait))) {
        base.mem_free(srcs);
        base.mem_free(fds);
        return;
    }
    if (wait) drain_wake(rl);
    if (secs < 0.0) secs = 0.0;
    if (secs > 1.0e9) secs = 1.0e9;
    if (host != 0) fds = base.mem_grow(fds, usize((total + HOST_FDS + 1) * 8));
    c_int r = 0;
    unsafe {
        u64 ignored = u64(pthread_mutex_unlock(&mut LOCK[0]));
        u64 hn = 0;
        if (host != 0) {
            u64 q = base.call3(host, 0, fds + total * 8, HOST_FDS);
            hn = q & 0xffffffff;
            if (hn > HOST_FDS) hn = HOST_FDS;
            u64 want = q >> 32;
            if (want != 0) {
                f64 hs = f64(want - 1) / 1000.0;
                if (hs < secs) secs = hs;
            }
        }
        i64 whole = i64(secs);
        i64[2] ts = {whole, i64((secs - f64(whole)) * 1.0e9)};
        r = ppoll(ptr_from_addr::<u8>(usize(fds)), c_ulong(total + hn), &ts[0], null);
        if (host != 0) hn = base.call3(host, 1, fds + total * 8, hn);
        ignored = u64(pthread_mutex_lock(&mut LOCK[0]));
    }
    for (u64 k = 0; k < n; k++) {
        u64 src = base.load64(srcs + k * 8);
        u64 rev = u64(base.load32(fds + (first + k) * 8 + 4)) >> 16;
        u64 f = rd(src, S_FDESC);
        if (r > 0 && rev != 0 && rd(src, S_VALID) != 0 && rd(f, F_VALID) != 0) {
            u64 ready = 0;
            if ((rev & 0x20) != 0) {
                // POLLNVAL: the descriptor was closed behind the object's
                // back; its callbacks are disabled so the run loop does not spin.
                log.warn("CFFileDescriptor: descriptor {} is not open; its callbacks are disabled", rd(f, F_FD));
                wr(f, F_ENABLED, 0);
            } else {
                if ((rev & u64(25)) != 0) ready = ready | 1;   // POLLIN, POLLERR, POLLHUP
                if ((rev & u64(28)) != 0) ready = ready | 2;   // POLLOUT, POLLERR, POLLHUP
            }
            ready = ready & rd(f, F_ENABLED);
            if (ready != 0) {
                wr(f, F_FIRED, rd(f, F_FIRED) | ready);
                wr(f, F_ENABLED, rd(f, F_ENABLED) & ~ready);
                wr(src, S_SIGNALLED, 1);
            }
        }
        release_later(src);
    }
    base.mem_free(srcs);
    base.mem_free(fds);
}

i32 run(u64 rl, u64 mode, f64 seconds, bool stop_after) {
    lock();
    if (rd(rl, 80) != 0) {
        wr(rl, 80, 0);
        unlock();
        return STOPPED;
    }
    if (empty_locked(rl, mode)) {
        unlock();
        return FINISHED;
    }
    u64 previous = rd(rl, 104);
    object.retain(mode);
    wr(rl, 104, mode);
    wr(rl, 176, rd(rl, 176) + 1);
    unlock();
    f64 start = object.quasar_CFAbsoluteTimeGetCurrent();
    bool forever = seconds >= FOREVER;
    f64 deadline = start + (seconds > 0.0 ? seconds : 0.0);
    notify(rl, mode, ENTRY);
    i32 result = 0;
    while (result == 0) {
        notify(rl, mode, BEFORE_TIMERS);
        notify(rl, mode, BEFORE_SOURCES);
        lock();
        poll_locked(rl, mode, 0.0, false);
        unlock();
        bool handled = do_blocks(rl, mode);
        if (do_sources(rl, mode)) handled = true;
        bool main_q = false;
        lock();
        unsafe { main_q = rd(rl, 160) != 0 && DRAIN_MAIN != 0 && is_common(rl, mode); }
        unlock();
        if (main_q) {
            u64 f = 0;
            unsafe { f = DRAIN_MAIN; }
            if (base.call1(f, 64) > 0) handled = true;
        }
        fire_timers(rl, mode);
        if (do_blocks(rl, mode)) handled = true;
        f64 now = object.quasar_CFAbsoluteTimeGetCurrent();
        lock();
        if (handled && stop_after) {
            result = HANDLED_SOURCE;
        } else if (rd(rl, 80) != 0) {
            wr(rl, 80, 0);
            result = STOPPED;
        } else if (!forever && now >= deadline) {
            result = TIMED_OUT;
        } else if (empty_locked(rl, mode)) {
            result = FINISHED;
        }
        if (result != 0 || pending_locked(rl, mode) || handled) {
            wr(rl, 96, 0);
            unlock();
            continue;
        }
        unlock();
        notify(rl, mode, BEFORE_WAITING);
        lock();
        if (!pending_locked(rl, mode) && rd(rl, 80) == 0) {
            f64 until = next_timer_locked(rl, mode);
            if (!forever && deadline < until) until = deadline;
            wr(rl, 88, 1);
            poll_locked(rl, mode, until - object.quasar_CFAbsoluteTimeGetCurrent(), true);
            wr(rl, 88, 0);
        }
        wr(rl, 96, 0);
        unlock();
        notify(rl, mode, AFTER_WAITING);
    }
    notify(rl, mode, EXIT);
    lock();
    wr(rl, 104, previous);
    wr(rl, 176, rd(rl, 176) - 1);
    release_later(mode);
    unlock();
    return result;
}

public extern "C" i32 quasar_CFRunLoopRunInMode(u64 mode, f64 seconds, u8 stop_after) {
    need_mode(mode, "CFRunLoopRunInMode");
    return run(quasar_CFRunLoopGetCurrent(), mode, seconds, stop_after != 0);
}
// Runs the current run loop in the default mode until it is stopped or
// has nothing left.
public extern "C" void quasar_CFRunLoopRun() {
    u64 rl = quasar_CFRunLoopGetCurrent();
    while (true) {
        i32 r = run(rl, default_mode(), FOREVER, false);
        if (r == STOPPED || r == FINISHED) return;
    }
}
public i32 run_in(u64 rl, u64 mode, f64 seconds, bool stop_after) { return run(rl, mode, seconds, stop_after); }
public extern "C" void quasar_CFRunLoopStop(u64 rl) {
    need_loop(rl, "CFRunLoopStop");
    lock();
    wr(rl, 80, 1);
    wake_locked(rl);
    unlock();
}
public extern "C" void quasar_CFRunLoopWakeUp(u64 rl) {
    need_loop(rl, "CFRunLoopWakeUp");
    lock();
    wake_locked(rl);
    unlock();
}
public extern "C" u8 quasar_CFRunLoopIsWaiting(u64 rl) {
    need_loop(rl, "CFRunLoopIsWaiting");
    lock();
    bool w = rd(rl, 88) != 0;
    unlock();
    return w ? 1 : 0;
}

public void init() {
    base.register(TYPE, "CFRunLoop", 0, 0, 0, 0);
    base.register(TYPE_TIMER, "CFRunLoopTimer", base.fn_addr(quasar_cf_timer_finalize_op), 0, 0, 0);
    base.register(TYPE_SOURCE, "CFRunLoopSource", base.fn_addr(quasar_cf_source_finalize_op), 0, 0, 0);
    base.register(TYPE_OBSERVER, "CFRunLoopObserver", base.fn_addr(quasar_cf_observer_finalize_op), 0, 0, 0);
    base.register(TYPE_FILE_DESCRIPTOR, "CFFileDescriptor", base.fn_addr(quasar_cf_fd_finalize_op), 0, 0, 0);
    unsafe {
        if (DEFAULT_MODE == 0) {
            DEFAULT_MODE = immortal(string.from_str("kCFRunLoopDefaultMode"));
            COMMON_MODES = immortal(string.from_str("kCFRunLoopCommonModes"));
        }
    }
}

// ---- exports ---------------------------------------------------------------------------------

public constexpr u32 NFUNCTIONS = 60;
public constexpr u32 COUNT = 62;
static u64[2] CELLS = {};
u64 cell(u32 i) {
    unsafe {
        CELLS[0] = DEFAULT_MODE;
        CELLS[1] = COMMON_MODES;
        return u64(addr(&CELLS[usize(i)]));
    }
}
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFRunLoopGetTypeID";
        case 1: return "_CFRunLoopGetCurrent";
        case 2: return "_CFRunLoopGetMain";
        case 3: return "_CFRunLoopCopyCurrentMode";
        case 4: return "_CFRunLoopCopyAllModes";
        case 5: return "_CFRunLoopAddCommonMode";
        case 6: return "_CFRunLoopGetNextTimerFireDate";
        case 7: return "_CFRunLoopRun";
        case 8: return "_CFRunLoopRunInMode";
        case 9: return "_CFRunLoopIsWaiting";
        case 10: return "_CFRunLoopWakeUp";
        case 11: return "_CFRunLoopStop";
        case 12: return "_CFRunLoopPerformBlock";
        case 13: return "_CFRunLoopContainsSource";
        case 14: return "_CFRunLoopAddSource";
        case 15: return "_CFRunLoopRemoveSource";
        case 16: return "_CFRunLoopContainsObserver";
        case 17: return "_CFRunLoopAddObserver";
        case 18: return "_CFRunLoopRemoveObserver";
        case 19: return "_CFRunLoopContainsTimer";
        case 20: return "_CFRunLoopAddTimer";
        case 21: return "_CFRunLoopRemoveTimer";
        case 22: return "_CFRunLoopSourceGetTypeID";
        case 23: return "_CFRunLoopSourceCreate";
        case 24: return "_CFRunLoopSourceGetOrder";
        case 25: return "_CFRunLoopSourceInvalidate";
        case 26: return "_CFRunLoopSourceIsValid";
        case 27: return "_CFRunLoopSourceGetContext";
        case 28: return "_CFRunLoopSourceSignal";
        case 29: return "_CFRunLoopObserverGetTypeID";
        case 30: return "_CFRunLoopObserverCreate";
        case 31: return "_CFRunLoopObserverCreateWithHandler";
        case 32: return "_CFRunLoopObserverGetActivities";
        case 33: return "_CFRunLoopObserverDoesRepeat";
        case 34: return "_CFRunLoopObserverGetOrder";
        case 35: return "_CFRunLoopObserverInvalidate";
        case 36: return "_CFRunLoopObserverIsValid";
        case 37: return "_CFRunLoopObserverGetContext";
        case 38: return "_CFRunLoopTimerGetTypeID";
        case 39: return "_CFRunLoopTimerCreate";
        case 40: return "_CFRunLoopTimerCreateWithHandler";
        case 41: return "_CFRunLoopTimerGetNextFireDate";
        case 42: return "_CFRunLoopTimerSetNextFireDate";
        case 43: return "_CFRunLoopTimerGetInterval";
        case 44: return "_CFRunLoopTimerDoesRepeat";
        case 45: return "_CFRunLoopTimerGetOrder";
        case 46: return "_CFRunLoopTimerInvalidate";
        case 47: return "_CFRunLoopTimerIsValid";
        case 48: return "_CFRunLoopTimerGetContext";
        case 49: return "_CFRunLoopTimerGetTolerance";
        case 50: return "_CFRunLoopTimerSetTolerance";
        case 51: return "_CFFileDescriptorGetTypeID";
        case 52: return "_CFFileDescriptorCreate";
        case 53: return "_CFFileDescriptorGetNativeDescriptor";
        case 54: return "_CFFileDescriptorGetContext";
        case 55: return "_CFFileDescriptorEnableCallBacks";
        case 56: return "_CFFileDescriptorDisableCallBacks";
        case 57: return "_CFFileDescriptorInvalidate";
        case 58: return "_CFFileDescriptorIsValid";
        case 59: return "_CFFileDescriptorCreateRunLoopSource";
        case 60: return "_kCFRunLoopDefaultMode";
        case 61: return "_kCFRunLoopCommonModes";
        default: return "";
    }
}
public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFRunLoopGetTypeID);
        case 1: return base.fn_addr(quasar_CFRunLoopGetCurrent);
        case 2: return base.fn_addr(quasar_CFRunLoopGetMain);
        case 3: return base.fn_addr(quasar_CFRunLoopCopyCurrentMode);
        case 4: return base.fn_addr(quasar_CFRunLoopCopyAllModes);
        case 5: return base.fn_addr(quasar_CFRunLoopAddCommonMode);
        case 6: return base.fn_addr(quasar_CFRunLoopGetNextTimerFireDate);
        case 7: return base.fn_addr(quasar_CFRunLoopRun);
        case 8: return base.fn_addr(quasar_CFRunLoopRunInMode);
        case 9: return base.fn_addr(quasar_CFRunLoopIsWaiting);
        case 10: return base.fn_addr(quasar_CFRunLoopWakeUp);
        case 11: return base.fn_addr(quasar_CFRunLoopStop);
        case 12: return base.fn_addr(quasar_CFRunLoopPerformBlock);
        case 13: return base.fn_addr(quasar_CFRunLoopContainsSource);
        case 14: return base.fn_addr(quasar_CFRunLoopAddSource);
        case 15: return base.fn_addr(quasar_CFRunLoopRemoveSource);
        case 16: return base.fn_addr(quasar_CFRunLoopContainsObserver);
        case 17: return base.fn_addr(quasar_CFRunLoopAddObserver);
        case 18: return base.fn_addr(quasar_CFRunLoopRemoveObserver);
        case 19: return base.fn_addr(quasar_CFRunLoopContainsTimer);
        case 20: return base.fn_addr(quasar_CFRunLoopAddTimer);
        case 21: return base.fn_addr(quasar_CFRunLoopRemoveTimer);
        case 22: return base.fn_addr(quasar_CFRunLoopSourceGetTypeID);
        case 23: return base.fn_addr(quasar_CFRunLoopSourceCreate);
        case 24: return base.fn_addr(quasar_CFRunLoopSourceGetOrder);
        case 25: return base.fn_addr(quasar_CFRunLoopSourceInvalidate);
        case 26: return base.fn_addr(quasar_CFRunLoopSourceIsValid);
        case 27: return base.fn_addr(quasar_CFRunLoopSourceGetContext);
        case 28: return base.fn_addr(quasar_CFRunLoopSourceSignal);
        case 29: return base.fn_addr(quasar_CFRunLoopObserverGetTypeID);
        case 30: return base.fn_addr(quasar_CFRunLoopObserverCreate);
        case 31: return base.fn_addr(quasar_CFRunLoopObserverCreateWithHandler);
        case 32: return base.fn_addr(quasar_CFRunLoopObserverGetActivities);
        case 33: return base.fn_addr(quasar_CFRunLoopObserverDoesRepeat);
        case 34: return base.fn_addr(quasar_CFRunLoopObserverGetOrder);
        case 35: return base.fn_addr(quasar_CFRunLoopObserverInvalidate);
        case 36: return base.fn_addr(quasar_CFRunLoopObserverIsValid);
        case 37: return base.fn_addr(quasar_CFRunLoopObserverGetContext);
        case 38: return base.fn_addr(quasar_CFRunLoopTimerGetTypeID);
        case 39: return base.fn_addr(quasar_CFRunLoopTimerCreate);
        case 40: return base.fn_addr(quasar_CFRunLoopTimerCreateWithHandler);
        case 41: return base.fn_addr(quasar_CFRunLoopTimerGetNextFireDate);
        case 42: return base.fn_addr(quasar_CFRunLoopTimerSetNextFireDate);
        case 43: return base.fn_addr(quasar_CFRunLoopTimerGetInterval);
        case 44: return base.fn_addr(quasar_CFRunLoopTimerDoesRepeat);
        case 45: return base.fn_addr(quasar_CFRunLoopTimerGetOrder);
        case 46: return base.fn_addr(quasar_CFRunLoopTimerInvalidate);
        case 47: return base.fn_addr(quasar_CFRunLoopTimerIsValid);
        case 48: return base.fn_addr(quasar_CFRunLoopTimerGetContext);
        case 49: return base.fn_addr(quasar_CFRunLoopTimerGetTolerance);
        case 50: return base.fn_addr(quasar_CFRunLoopTimerSetTolerance);
        case 51: return base.fn_addr(quasar_CFFileDescriptorGetTypeID);
        case 52: return base.fn_addr(quasar_CFFileDescriptorCreate);
        case 53: return base.fn_addr(quasar_CFFileDescriptorGetNativeDescriptor);
        case 54: return base.fn_addr(quasar_CFFileDescriptorGetContext);
        case 55: return base.fn_addr(quasar_CFFileDescriptorEnableCallBacks);
        case 56: return base.fn_addr(quasar_CFFileDescriptorDisableCallBacks);
        case 57: return base.fn_addr(quasar_CFFileDescriptorInvalidate);
        case 58: return base.fn_addr(quasar_CFFileDescriptorIsValid);
        case 59: return base.fn_addr(quasar_CFFileDescriptorCreateRunLoopSource);
        default: return cell(i - NFUNCTIONS);
    }
}
public optional<u64> lookup(str n) {
    if (n.len < 10 || n[1] != 67 && n[1] != 107) return none;   // _CF..., _kCF...
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
