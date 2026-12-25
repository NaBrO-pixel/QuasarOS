// emulator.objc.gcd: Grand Central Dispatch for guest programs
// (docs/FOUNDATION.md F5, FD-5 (a), LANGUAGE_DECISIONS.md LD-006), after
// Apple's documentation of libdispatch. On macOS these functions are in
// libdispatch.dylib, re-exported by libSystem; programs bind them to
// libSystem.B.dylib, and Quasar's libSystem resolves them here.
//
// Dispatch objects are Objective-C objects (OS_dispatch_queue and the
// others, subclasses of NSObject), as on macOS, because code compiled with
// ARC retains and releases them with objc_retain and objc_release. The
// main queue is the data symbol _dispatch_main_q (dispatch_get_main_queue()
// is an inline function in Apple's headers that takes its address), and
// DISPATCH_QUEUE_CONCURRENT and DISPATCH_SOURCE_TYPE_TIMER are the
// addresses of _dispatch_queue_attr_concurrent and
// _dispatch_source_type_timer. The main queue, the global queues and the
// attribute are never freed.
//
// Work runs on a pool of guest threads (started like pthread_create's, so
// they have what guest code needs), created as work arrives while no
// thread is idle, up to 64; each work item runs inside its own autorelease
// pool. A serial queue runs one item at a time, in order; a concurrent
// queue runs any number, except that a barrier runs alone. dispatch_sync
// runs its work on the calling thread once the queue lets it (as
// libdispatch does). The main queue is drained by the main thread, in
// dispatch_main and in the main run loop (libraries/cf/runloop.nc), which
// is woken when the main queue gets work. dispatch_after and timer
// sources are kept by one timer thread. All the state is guarded by one
// lock.
//
// Errors that stop a program on macOS stop it here too, with a message:
// dispatch_sync onto a serial queue (or the main queue) that the calling
// thread is already running, unbalanced dispatch_group_leave, and
// dispatch_resume of an object that is not suspended.
//
// Quasar's choices: dispatch_set_target_queue records the target but
// work still runs on the object's own queue; queues made inactive are
// active at once (dispatch_activate does nothing); dispatch_apply on a
// serial queue runs every iteration on the calling thread, in order; QoS
// classes and priorities choose among four global queues that all run on
// the same pool. Read and write sources on file descriptors
// (DISPATCH_SOURCE_TYPE_READ, _WRITE; docs/APPKIT.md A1) are polled by one
// I/O thread; a ready descriptor queues the event handler, and is not
// polled again until the handler has run (so a handler that leaves data
// unread is called again). The data is the bytes available to read
// (FIONREAD; 0 at the end of the input), or for writing the free space of
// a pipe and 1 for other descriptors. A cancel handler runs only once the
// I/O thread no longer polls the descriptor, so it may close it. Planned:
// the other source types (they give NULL), dispatch I/O and dispatch
// data, work item objects (dispatch_block_create).
@mode(controlled) module emulator.objc.gcd;
import core.ffi;
import emulator.core.log;
import emulator.libraries.cf.base;
import emulator.libraries.cf.runloop;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.runtime.threads;

extern "C" {
    c_int pthread_mutex_init(u8* m, const u8* attr);
    c_int pthread_mutex_lock(u8* m);
    c_int pthread_mutex_unlock(u8* m);
    c_int pthread_condattr_init(u8* a);
    c_int pthread_condattr_setclock(u8* a, c_int clock);
    c_int pthread_cond_init(u8* c, const u8* attr);
    c_int pthread_cond_wait(u8* c, u8* m);
    c_int pthread_cond_timedwait(u8* c, u8* m, const i64* ts);
    c_int pthread_cond_broadcast(u8* c);
    c_int clock_gettime(c_int clock, i64* ts);
    i64 sysconf(c_int name);
    c_void* calloc(usize n, usize size);
    void free(c_void* p);
    c_int fflush(c_void* f);
    void abort();
    c_int eventfd(c_uint initval, c_int flags);
    c_int ppoll(u8* fds, c_ulong n, const i64* ts, const u8* sigmask);
    c_long read(c_int fd, u8* buf, c_ulong n);
    c_long write(c_int fd, const u8* buf, c_ulong n);
    c_int fcntl(c_int fd, c_int cmd);
    c_int ioctl(c_int fd, c_ulong request, u8* arg);
}

constexpr c_int CLOCK_REALTIME = 0;
constexpr c_int CLOCK_MONOTONIC = 1;
constexpr c_int CLOCK_MONOTONIC_RAW = 4;
public constexpr u64 TIME_NOW = 0;
public constexpr u64 TIME_FOREVER = 0xffffffffffffffff;
constexpr u64 WALLTIME_NOW = 0xfffffffffffffffe;
constexpr u64 TIMED_OUT = 49;   // KERN_OPERATION_TIMED_OUT
constexpr u64 MAX_THREADS = 64;

// ---- the lock --------------------------------------------------------------------------------

static u8[64] LOCK = {};
static u8[64] CHANGED = {};    // broadcast on every change of state
static u8[64] TIMER_WAKE = {};
static u64 READY = 0;          // 0 never set up, 1 being set up, 2 ready

void lock() { unsafe { u64 ignored = u64(pthread_mutex_lock(&mut LOCK[0])); } }
void unlock() { unsafe { u64 ignored = u64(pthread_mutex_unlock(&mut LOCK[0])); } }
void changed() { unsafe { u64 ignored = u64(pthread_cond_broadcast(&mut CHANGED[0])); } }
void wait_changed() { unsafe { u64 ignored = u64(pthread_cond_wait(&mut CHANGED[0], &mut LOCK[0])); } }

// Nanoseconds of the clock (Mach absolute time is CLOCK_MONOTONIC_RAW in
// nanoseconds; runtime/time.nc).
u64 now(c_int clock) {
    i64[2] ts = {};
    unsafe { u64 ignored = u64(clock_gettime(clock, &mut ts[0])); }
    return u64(ts[0]) * 1000000000 + u64(ts[1]);
}
public u64 uptime() { return now(CLOCK_MONOTONIC_RAW); }

// Waits on cond until woken or until the Mach-time deadline (FOREVER for
// none); false when the deadline passed.
bool wait_until(u8* cond, u64 deadline) {
    if (deadline == TIME_FOREVER) {
        unsafe { u64 ignored = u64(pthread_cond_wait(cond, &mut LOCK[0])); }
        return true;
    }
    u64 t = uptime();
    if (t >= deadline) return false;
    u64 at = now(CLOCK_MONOTONIC) + (deadline - t);
    i64[2] ts = {i64(at / 1000000000), i64(at % 1000000000)};
    c_int r = 0;
    unsafe { r = pthread_cond_timedwait(cond, &mut LOCK[0], &ts[0]); }
    return true;
}
bool wait_changed_until(u64 deadline) { unsafe { return wait_until(&mut CHANGED[0], deadline); } }

// A dispatch_time_t as a Mach-time deadline: FOREVER stays, NOW is now,
// a wall-clock time (negative, from dispatch_walltime) is converted.
u64 deadline_of(u64 t) {
    if (t == TIME_FOREVER) return t;
    if (t == TIME_NOW) return uptime();
    if (t == WALLTIME_NOW) return uptime();
    if ((t >> 63) != 0) {
        u64 wall = ~t + 1;   // -t: nanoseconds since 1970
        u64 w = now(CLOCK_REALTIME);
        u64 u = uptime();
        return wall > w ? u + (wall - w) : u;
    }
    return t;
}

void fatal(str what) {
    log.error("libdispatch: {}", what);
    unsafe {
        u64 ignored = u64(fflush(null));
        abort();
    }
}

// ---- objects --------------------------------------------------------------------------------
//
// Every dispatch object: isa, then +8 its kind, +16... its fields.
// Queue: +16 label (C string, malloc'd or static), +24 head item, +32 tail
// item, +40 items running, +48 a barrier is running, +56 suspend count,
// +64 context, +72 finalizer, +80 specific entries, +88 in the ready list,
// +96 next in the ready list, +104 serial, +112 target queue.
// Group: +16 count, +24 notify items. Semaphore: +16 value, +24 wakeups,
// +32 original value. Source: see below.

constexpr u64 K_QUEUE = 1;
constexpr u64 K_GROUP = 2;
constexpr u64 K_SEMAPHORE = 3;
constexpr u64 K_SOURCE = 4;
constexpr u64 K_ATTR = 5;
constexpr u32 OBJECT_SIZE = 216;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

static u64 C_OBJECT = 0;
static u64 C_QUEUE = 0;
static u64 C_FIXED = 0;      // the main and global queues, the attribute: never freed
static u64 C_GROUP = 0;
static u64 C_SEMAPHORE = 0;
static u64 C_SOURCE = 0;
u64 c_queue() { unsafe { return C_QUEUE; } }
u64 c_group() { unsafe { return C_GROUP; } }
u64 c_semaphore() { unsafe { return C_SEMAPHORE; } }
u64 c_source() { unsafe { return C_SOURCE; } }
bool fixed(u64 o) { unsafe { return classes.isa(o) == C_FIXED; } }

// The main queue (the data symbol _dispatch_main_q), the concurrent
// attribute and the timer source type (their addresses are what matters).
static u64[32] MAIN_Q = {};
static u64[4] ATTR_CONCURRENT = {};
static u64[2] TYPE_TIMER = {};
static u64[2] TYPE_READ = {};
static u64[2] TYPE_WRITE = {};
static u64[4] GLOBAL = {};
public u64 main_queue() { unsafe { return u64(addr(&MAIN_Q[0])); } }
u64 attr_concurrent() { unsafe { return u64(addr(&ATTR_CONCURRENT[0])); } }
u64 type_timer() { unsafe { return u64(addr(&TYPE_TIMER[0])); } }
u64 type_read() { unsafe { return u64(addr(&TYPE_READ[0])); } }
u64 type_write() { unsafe { return u64(addr(&TYPE_WRITE[0])); } }

extern "C" u64 quasar_gcd_fixed_retain(u64 o, u64 cmd) { return o; }
extern "C" void quasar_gcd_fixed_release(u64 o, u64 cmd) {}
extern "C" u64 quasar_gcd_fixed_retainCount(u64 o, u64 cmd) { return 0xffffffffffffffff; }
extern "C" void quasar_gcd_dealloc(u64 o, u64 cmd) {
    u64 k = rd(o, 8);
    if (k == K_QUEUE) {
        u64 fin = rd(o, 72);
        if (fin != 0) u64 r = base.call1(fin, rd(o, 64));
        u64 e = rd(o, 80);
        while (e != 0) {
            u64 next = rd(e, 0);
            if (rd(e, 24) != 0 && rd(e, 16) != 0) u64 r = base.call1(rd(e, 24), rd(e, 16));
            unsafe { free(ptr_from_addr::<c_void>(usize(e))); }
            e = next;
        }
        if (rd(o, 16) != 0) unsafe { free(ptr_from_addr::<c_void>(usize(rd(o, 16)))); }
        if (rd(o, 112) != 0) arc.quasar_objc_release(rd(o, 112));
    } else if (k == K_SOURCE) {
        source_dispose(o);
    }
    nsobject.dispose(o);
}
void define_classes() {
    nsobject.init();
    classes.LOCK.lock();
    u64 root = nsobject.class_object();
    u64 obj = fbase.define("OS_dispatch_object", root, 0, OBJECT_SIZE);
    fbase.im(obj, "dealloc", "v16@0:8", base.fn_addr(quasar_gcd_dealloc));
    u64 q = fbase.define("OS_dispatch_queue", obj, 0, OBJECT_SIZE);
    u64 fixed = fbase.define("OS_dispatch_queue_global", q, 0, OBJECT_SIZE);
    fbase.im(fixed, "retain", "@16@0:8", base.fn_addr(quasar_gcd_fixed_retain));
    fbase.im(fixed, "release", "v16@0:8", base.fn_addr(quasar_gcd_fixed_release));
    fbase.im(fixed, "retainCount", "Q16@0:8", base.fn_addr(quasar_gcd_fixed_retainCount));
    fbase.im(fixed, "autorelease", "@16@0:8", base.fn_addr(quasar_gcd_fixed_retain));
    u64 g = fbase.define("OS_dispatch_group", obj, 0, OBJECT_SIZE);
    u64 s = fbase.define("OS_dispatch_semaphore", obj, 0, OBJECT_SIZE);
    u64 src = fbase.define("OS_dispatch_source", obj, 0, OBJECT_SIZE);
    classes.LOCK.unlock();
    unsafe {
        C_OBJECT = obj;
        C_QUEUE = q;
        C_FIXED = fixed;
        C_GROUP = g;
        C_SEMAPHORE = s;
        C_SOURCE = src;
    }
}

u64 make(u64 cls, u64 kind) {
    u64 o = nsobject.create(cls, 0);
    if (o == 0) fatal("out of memory");
    wr(o, 8, kind);
    return o;
}

u64 label_copy(u64 p) {
    if (p == 0) return 0;
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    c_void* c = null;
    unsafe { c = calloc(n + 1, 1); }
    if (c == null) fatal("out of memory");
    u64 a = 0;
    unsafe { a = u64(addr(c)); }
    base.copy(a, p, n);
    return a;
}
u64 label_of_str(str<'static> s) {
    c_void* c = null;
    unsafe { c = calloc(s.len + 1, 1); }
    if (c == null) fatal("out of memory");
    u64 a = 0;
    unsafe { a = u64(addr(c)); }
    for (usize i = 0; i < s.len; i++) base.store8(a + u64(i), s[i]);
    return a;
}

void init_queue(u64 q, u64 label, bool serial) {
    wr(q, 8, K_QUEUE);
    wr(q, 16, label);
    wr(q, 104, serial ? 1 : 0);
}

// Sets everything up once (at the first dispatch call, or when the loader
// resolves _dispatch_main_q).
public void setup() {
    unsafe {
        if (atomic_load::<u64>(&mut READY, acquire) == 2) return;
        if (atomic_cas::<u64>(&mut READY, 0, 1, seq_cst, seq_cst) != 0) {
            while (atomic_load::<u64>(&mut READY, acquire) != 2) {}
            return;
        }
        u64 ignored = u64(pthread_mutex_init(&mut LOCK[0], null));
        u8[64] ca = {};
        ignored = u64(pthread_condattr_init(&mut ca[0]));
        ignored = u64(pthread_condattr_setclock(&mut ca[0], CLOCK_MONOTONIC));
        ignored = u64(pthread_cond_init(&mut CHANGED[0], &ca[0]));
        ignored = u64(pthread_cond_init(&mut TIMER_WAKE[0], &ca[0]));
    }
    define_classes();
    unsafe {
        u64 m = main_queue();
        wr(m, 0, C_FIXED);
        init_queue(m, label_of_str("com.apple.main-thread"), true);
        wr(attr_concurrent(), 0, C_FIXED);
        wr(attr_concurrent(), 8, K_ATTR);
        str<'static>[4] names = {"com.apple.root.background-qos", "com.apple.root.utility-qos", "com.apple.root.default-qos", "com.apple.root.user-initiated-qos"};
        for (usize i = 0; i < 4; i++) {
            u64 g = make(C_FIXED, K_QUEUE);
            init_queue(g, label_of_str(names[i]), false);
            GLOBAL[i] = g;
        }
        atomic_store::<u64>(&mut READY, 2, release);
    }
}

// ---- work items ------------------------------------------------------------------------------
//
// +0 next, +8 function, +16 context, +24 flags, +32 group, +40 state (sync:
// 1 when the queue lets the caller run), +48 queue (notify and timers).

constexpr u64 F_BLOCK = 1;     // the context is a copied block, released after
constexpr u64 F_BARRIER = 2;
constexpr u64 F_SYNC = 4;      // a dispatch_sync waiting for its turn

u64 item(u64 f, u64 ctx, u64 flags) {
    c_void* p = null;
    unsafe { p = calloc(1, 64); }
    if (p == null) fatal("out of memory");
    u64 a = 0;
    unsafe { a = u64(addr(p)); }
    wr(a, 8, f);
    wr(a, 16, ctx);
    wr(a, 24, flags);
    return a;
}
void item_free(u64 i) { unsafe { free(ptr_from_addr::<c_void>(usize(i))); } }

// A block's item: the block copied, invoked with itself.
u64 block_item(u64 b, u64 flags) {
    if (b == 0) fatal("a NULL block was submitted");
    u64 c = blocks.quasar_Block_copy(b);
    return item(base.load64(c + 16), c, flags | F_BLOCK);
}

// ---- queues and threads (the lock held) ------------------------------------------------------

static u64 READY_HEAD = 0;
static u64 READY_TAIL = 0;
static u64 THREADS = 0;
static u64 IDLE = 0;

bool is_main(u64 q) { return q == main_queue(); }

bool can_run(u64 q) {
    if (rd(q, 56) != 0) return false;
    u64 h = rd(q, 24);
    if (h == 0) return false;
    if (rd(q, 104) != 0) return rd(q, 40) == 0;
    if (rd(q, 48) != 0) return false;
    if ((rd(h, 24) & F_BARRIER) != 0) return rd(q, 40) == 0;
    return true;
}

void ready_add(u64 q) {
    if (rd(q, 88) != 0) return;
    wr(q, 88, 1);
    wr(q, 96, 0);
    unsafe {
        if (READY_TAIL == 0) {
            READY_HEAD = q;
        } else {
            wr(READY_TAIL, 96, q);
        }
        READY_TAIL = q;
    }
}
// Takes q (the head) off the ready list.
void ready_pop() {
    unsafe {
        u64 q = READY_HEAD;
        READY_HEAD = rd(q, 96);
        if (READY_HEAD == 0) READY_TAIL = 0;
        wr(q, 88, 0);
        wr(q, 96, 0);
    }
}


// Makes q's work visible to whoever runs it.
void kick(u64 q) {
    if (is_main(q)) {
        changed();
        runloop.wake_main();
        return;
    }
    if (!can_run(q)) return;
    ready_add(q);
    unsafe {
        if (IDLE == 0 && THREADS < MAX_THREADS) {
            THREADS++;
            u64 t = 0;
            c_int r = threads.quasar_pthread_create(&mut t, null, base.fn_addr(quasar_gcd_worker), 0);
            if (r != 0) {
                THREADS--;
                if (THREADS == 0) fatal("no thread could be started for dispatch work");
            } else {
                c_int d = threads.quasar_pthread_detach(t);
            }
        }
    }
    changed();
}

// Each item keeps its queue alive until it has run (as libdispatch does),
// so a queue released with work pending stays until the work is done.
void push(u64 q, u64 i) {
    if (!fixed(q)) u64 kept = arc.quasar_objc_retain(q);
    if (rd(q, 32) == 0) {
        wr(q, 24, i);
    } else {
        wr(rd(q, 32), 0, i);
    }
    wr(q, 32, i);
    wr(i, 0, 0);
}
u64 take(u64 q) {
    u64 i = rd(q, 24);
    wr(q, 24, rd(i, 0));
    if (rd(q, 24) == 0) wr(q, 32, 0);
    wr(q, 40, rd(q, 40) + 1);
    if ((rd(i, 24) & F_BARRIER) != 0) wr(q, 48, 1);
    return i;
}
void enqueue_locked(u64 q, u64 i) {
    push(q, i);
    kick(q);
}
void enqueue(u64 q, u64 i) {
    lock();
    enqueue_locked(q, i);
    unlock();
}

// The queues this thread is running, innermost last.
@thread_local static u64[16] CURRENT = {};
@thread_local static u64 DEPTH = 0;
u64 current() {
    unsafe {
        if (DEPTH > 0 && DEPTH <= 16) return CURRENT[usize(DEPTH - 1)];
    }
    return 0;
}
void enter(u64 q) {
    unsafe {
        if (DEPTH < 16) CURRENT[usize(DEPTH)] = q;
        DEPTH++;
    }
}
void leave() { unsafe { DEPTH--; } }
bool running_here(u64 q) {
    unsafe {
        for (u64 k = 0; k < DEPTH && k < 16; k++) {
            if (CURRENT[usize(k)] == q) return true;
        }
    }
    return false;
}

// Drops an item's reference to q (the lock not held: the last reference
// runs the finalizer, which is guest code).
void drop_queue(u64 q) { if (!fixed(q)) arc.quasar_objc_release(q); }

// Runs item i of queue q on this thread (the lock not held).
void run(u64 q, u64 i) {
    enter(q);
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    u64 r = base.call1(rd(i, 8), rd(i, 16));
    arc.quasar_objc_autoreleasePoolPop(pool);
    leave();
    if ((rd(i, 24) & F_BLOCK) != 0) blocks.quasar_Block_release(rd(i, 16));
}
// After item i of q ran (the lock held): q may run more, a group may be done.
void finish(u64 q, u64 i) {
    wr(q, 40, rd(q, 40) - 1);
    if ((rd(i, 24) & F_BARRIER) != 0) wr(q, 48, 0);
    u64 g = rd(i, 32);
    if (g != 0) group_leave_locked(g);
    kick(q);
    changed();
}

extern "C" u64 quasar_gcd_worker(u64 arg) {
    lock();
    while (true) {
        u64 q = 0;
        unsafe {
            while (READY_HEAD != 0 && !can_run(READY_HEAD)) ready_pop();
            q = READY_HEAD;
        }
        if (q == 0) {
            unsafe { IDLE++; }
            wait_changed();
            unsafe { IDLE--; }
            continue;
        }
        // Round robin: the queue goes to the back if it has more to run.
        ready_pop();
        u64 i = take(q);
        if (can_run(q)) ready_add(q);
        if ((rd(i, 24) & F_SYNC) != 0) {
            wr(i, 40, 1);
            changed();
            continue;
        }
        unlock();
        run(q, i);
        lock();
        u64 g = rd(i, 32);
        finish(q, i);
        item_free(i);
        unlock();
        if (g != 0) arc.quasar_objc_release(g);
        drop_queue(q);
        lock();
    }
    unlock();
    return 0;
}

// Runs the main queue's runnable items on the main thread, at most limit
// of them; how many ran.
public u64 drain_main(u64 limit) {
    setup();
    u64 m = main_queue();
    u64 n = 0;
    lock();
    while (n < limit && can_run(m)) {
        u64 i = take(m);
        if ((rd(i, 24) & F_SYNC) != 0) {
            // A dispatch_sync from another thread: run here, then let the
            // caller go on (it frees the item).
            unlock();
            run(m, i);
            lock();
            finish(m, i);
            wr(i, 40, 2);
            changed();
            n++;
            continue;
        }
        unlock();
        run(m, i);
        lock();
        u64 g = rd(i, 32);
        finish(m, i);
        item_free(i);
        unlock();
        if (g != 0) arc.quasar_objc_release(g);
        lock();
        n++;
    }
    unlock();
    return n;
}
// Whether the main queue has work it could run now.
public bool main_has_work() {
    setup();
    lock();
    bool r = can_run(main_queue());
    unlock();
    return r;
}

// ---- submitting work -------------------------------------------------------------------------

void need_queue(u64 q, str what) {
    if (q == 0 || rd(q, 8) != K_QUEUE) {
        log.error("libdispatch: {} with a NULL or non-queue object", what);
        fatal("bad queue");
    }
}

public extern "C" void quasar_dispatch_async_f(u64 q, u64 ctx, u64 f) {
    setup();
    need_queue(q, "dispatch_async");
    enqueue(q, item(f, ctx, 0));
}
public extern "C" void quasar_dispatch_async(u64 q, u64 b) {
    setup();
    need_queue(q, "dispatch_async");
    enqueue(q, block_item(b, 0));
}
public extern "C" void quasar_dispatch_barrier_async_f(u64 q, u64 ctx, u64 f) {
    setup();
    need_queue(q, "dispatch_barrier_async");
    enqueue(q, item(f, ctx, F_BARRIER));
}
public extern "C" void quasar_dispatch_barrier_async(u64 q, u64 b) {
    setup();
    need_queue(q, "dispatch_barrier_async");
    enqueue(q, block_item(b, F_BARRIER));
}

// dispatch_sync: waits for the queue's turn, runs f(ctx) on this thread.
void sync_run(u64 q, u64 ctx, u64 f, u64 flags) {
    setup();
    need_queue(q, "dispatch_sync");
    bool serial = rd(q, 104) != 0;
    bool own = running_here(q) || (is_main(q) && threads.quasar_pthread_main_np() != 0 && current() == 0);
    if ((serial || (flags & F_BARRIER) != 0) && own) {
        fatal("dispatch_sync called on queue already owned by current thread (macOS stops the program here too)");
    }
    bool barrier = (flags & F_BARRIER) != 0;
    lock();
    // The queue is free: the work runs at once on this thread (the main
    // queue's work always runs on the main thread, below).
    if (!is_main(q) && rd(q, 24) == 0 && rd(q, 56) == 0 && rd(q, 48) == 0 && (!(serial || barrier) || rd(q, 40) == 0)) {
        wr(q, 40, rd(q, 40) + 1);
        if (barrier) wr(q, 48, 1);
        unlock();
        enter(q);
        u64 r = base.call1(f, ctx);
        leave();
        lock();
        wr(q, 40, rd(q, 40) - 1);
        if (barrier) wr(q, 48, 0);
        kick(q);
        changed();
        unlock();
        return;
    }
    u64 i = item(f, ctx, flags | F_SYNC);
    push(q, i);
    kick(q);
    while (rd(i, 40) == 0) wait_changed();
    if (rd(i, 40) == 2) {
        // Run by the main thread (drain_main).
        unlock();
        item_free(i);
        drop_queue(q);
        return;
    }
    unlock();
    enter(q);
    u64 r = base.call1(f, ctx);
    leave();
    lock();
    finish(q, i);
    unlock();
    item_free(i);
    drop_queue(q);
}
public extern "C" void quasar_dispatch_sync_f(u64 q, u64 ctx, u64 f) { sync_run(q, ctx, f, 0); }
public extern "C" void quasar_dispatch_sync(u64 q, u64 b) {
    if (b == 0) fatal("a NULL block was submitted");
    sync_run(q, b, base.load64(b + 16), 0);
}
public extern "C" void quasar_dispatch_barrier_sync_f(u64 q, u64 ctx, u64 f) { sync_run(q, ctx, f, F_BARRIER); }
public extern "C" void quasar_dispatch_barrier_sync(u64 q, u64 b) {
    if (b == 0) fatal("a NULL block was submitted");
    sync_run(q, b, base.load64(b + 16), F_BARRIER);
}

// dispatch_main: the main thread drains the main queue for ever.
public extern "C" void quasar_dispatch_main() {
    setup();
    if (threads.quasar_pthread_main_np() == 0) fatal("dispatch_main called from a thread other than the main thread");
    while (true) {
        if (drain_main(64) == 0) {
            lock();
            while (!can_run(main_queue())) wait_changed();
            unlock();
        }
    }
}

// ---- queues ---------------------------------------------------------------------------------

public extern "C" u64 quasar_dispatch_queue_create(u64 label, u64 attr) {
    setup();
    u64 q = make(c_queue(), K_QUEUE);
    init_queue(q, label_copy(label), attr != attr_concurrent());
    return q;
}
// The attribute functions give back the attribute: QoS and inactivity are
// not kept (see the header).
public extern "C" u64 quasar_dispatch_queue_attr_make_with_qos_class(u64 attr, u32 qos, i32 prio) { return attr; }
public extern "C" u64 quasar_dispatch_queue_attr_make_initially_inactive(u64 attr) { return attr; }
public extern "C" u64 quasar_dispatch_queue_attr_make_with_autorelease_frequency(u64 attr, u64 freq) { return attr; }

// Priorities (2, 0, -2, INT16_MIN) and QoS classes (0x21, 0x19, 0x15,
// 0x11, 0x09); NULL for anything else, as macOS documents.
public extern "C" u64 quasar_dispatch_get_global_queue(i64 id, u64 flags) {
    setup();
    i64 k = -1;
    if (id == 0x21 || id == 0x19 || id == 2) k = 3;
    if (id == 0x15 || id == 0) k = 2;
    if (id == 0x11 || id == -2) k = 1;
    if (id == 0x09 || id == -32768) k = 0;
    if (k < 0 || (flags & ~u64(2)) != 0) return 0;
    unsafe { return GLOBAL[usize(k)]; }
}
public extern "C" u64 quasar_dispatch_get_current_queue() {
    setup();
    u64 c = current();
    if (c != 0) return c;
    if (threads.quasar_pthread_main_np() != 0) return main_queue();
    unsafe { return GLOBAL[2]; }
}
// The label (never NULL); NULL as the queue asks for the current queue's.
public extern "C" u64 quasar_dispatch_queue_get_label(u64 q) {
    setup();
    if (q == 0) q = quasar_dispatch_get_current_queue();
    u64 l = rd(q, 16);
    unsafe { return l != 0 ? l : u64(addr(&TYPE_TIMER[1])); }   // a zero word: ""
}
public extern "C" void quasar_dispatch_set_target_queue(u64 o, u64 q) {
    setup();
    if (o == 0 || rd(o, 8) != K_QUEUE || fixed(o)) return;
    if (q != 0) arc.quasar_objc_retain(q);
    u64 old = rd(o, 112);
    wr(o, 112, q);
    if (old != 0) arc.quasar_objc_release(old);
}
public extern "C" void quasar_dispatch_activate(u64 o) {}

public extern "C" void quasar_dispatch_set_context(u64 o, u64 ctx) { if (o != 0 && !fixed(o)) wr(o, 64, ctx); }
public extern "C" u64 quasar_dispatch_get_context(u64 o) { return o == 0 ? 0 : rd(o, 64); }
public extern "C" void quasar_dispatch_set_finalizer_f(u64 o, u64 f) { if (o != 0 && !fixed(o)) wr(o, 72, f); }
public extern "C" void quasar_dispatch_retain(u64 o) { u64 r = arc.quasar_objc_retain(o); }
public extern "C" void quasar_dispatch_release(u64 o) { arc.quasar_objc_release(o); }

public extern "C" void quasar_dispatch_suspend(u64 o) {
    setup();
    if (o == 0 || fixed(o)) return;
    lock();
    wr(o, 56, rd(o, 56) + 1);
    unlock();
}
public extern "C" void quasar_dispatch_resume(u64 o) {
    setup();
    if (o == 0 || fixed(o)) return;
    lock();
    if (rd(o, 56) == 0) {
        unlock();
        fatal("over-resume of an object (dispatch_resume without dispatch_suspend)");
    }
    wr(o, 56, rd(o, 56) - 1);
    if (rd(o, 56) == 0) {
        if (rd(o, 8) == K_QUEUE) kick(o);
        if (rd(o, 8) == K_SOURCE) source_activate_locked(o);
    }
    unlock();
}

// Queue-specific data: entries +0 next, +8 key, +16 context, +24 destructor.
public extern "C" void quasar_dispatch_queue_set_specific(u64 q, u64 key, u64 ctx, u64 dtor) {
    setup();
    if (q == 0 || key == 0 || rd(q, 8) != K_QUEUE) return;
    lock();
    u64 prev = 0;
    u64 e = rd(q, 80);
    while (e != 0 && rd(e, 8) != key) {
        prev = e;
        e = rd(e, 0);
    }
    u64 old_ctx = 0;
    u64 old_dtor = 0;
    if (e != 0) {
        old_ctx = rd(e, 16);
        old_dtor = rd(e, 24);
        if (ctx == 0) {
            if (prev == 0) wr(q, 80, rd(e, 0)); else wr(prev, 0, rd(e, 0));
            item_free(e);
        } else {
            wr(e, 16, ctx);
            wr(e, 24, dtor);
        }
    } else if (ctx != 0) {
        u64 n = item(0, 0, 0);
        wr(n, 8, key);
        wr(n, 16, ctx);
        wr(n, 24, dtor);
        wr(n, 0, rd(q, 80));
        wr(q, 80, n);
    }
    unlock();
    if (old_dtor != 0 && old_ctx != 0) u64 r = base.call1(old_dtor, old_ctx);
}
u64 specific_of(u64 q, u64 key) {
    lock();
    u64 e = rd(q, 80);
    while (e != 0 && rd(e, 8) != key) e = rd(e, 0);
    u64 r = e != 0 ? rd(e, 16) : 0;
    unlock();
    return r;
}
public extern "C" u64 quasar_dispatch_queue_get_specific(u64 q, u64 key) {
    setup();
    if (q == 0 || key == 0 || rd(q, 8) != K_QUEUE) return 0;
    return specific_of(q, key);
}
// The current queue's value for key (the main queue's on the main thread
// outside any queue).
public extern "C" u64 quasar_dispatch_get_specific(u64 key) {
    setup();
    if (key == 0) return 0;
    u64 q = current();
    if (q == 0 && threads.quasar_pthread_main_np() != 0) q = main_queue();
    if (q == 0) return 0;
    return specific_of(q, key);
}

// ---- time -----------------------------------------------------------------------------------

public extern "C" u64 quasar_dispatch_time(u64 when, i64 delta) {
    if (when == TIME_FOREVER) return TIME_FOREVER;
    if (when == WALLTIME_NOW) return quasar_dispatch_walltime(0, delta);
    u64 base_t = when;
    if (when == TIME_NOW) base_t = uptime();
    if ((when >> 63) != 0) {
        // A wall-clock time stays one: it counts down from zero.
        // -(nanoseconds since 1970): later is more negative.
        i64 w = bitcast::<i64>(when);
        if (delta > 0 && w < -9223372036854775807 + delta) return TIME_FOREVER;
        if (delta < 0 && w - delta >= -2) return bitcast::<u64>(i64(-3));   // before 1970: long past
        return bitcast::<u64>(w - delta);
    }
    if (delta < 0) {
        u64 d = u64(-(delta + 1)) + 1;
        return d >= base_t ? 1 : base_t - d;
    }
    u64 r = base_t + u64(delta);
    if (r < base_t || (r >> 63) != 0) return TIME_FOREVER;
    return r;
}
// when: a struct timespec, or NULL for now.
public extern "C" u64 quasar_dispatch_walltime(u64 when, i64 delta) {
    u64 ns = 0;
    if (when == 0) {
        ns = now(CLOCK_REALTIME);
    } else {
        ns = base.load64(when) * 1000000000 + base.load64(when + 8);
    }
    i64 t = i64(ns) + delta;
    if (t <= 2) t = 3;   // -1 is FOREVER, -2 is DISPATCH_WALLTIME_NOW
    return bitcast::<u64>(-t);
}

// ---- once, after, apply ---------------------------------------------------------------------

public extern "C" void quasar_dispatch_once_f(u64 pred, u64 ctx, u64 f) {
    setup();
    unsafe {
        u64* p = ptr_from_addr::<u64>(usize(pred));
        if (atomic_load::<u64>(p, acquire) == TIME_FOREVER) return;
        if (atomic_cas::<u64>(p, 0, 1, seq_cst, seq_cst) == 0) {
            u64 r = base.call1(f, ctx);
            atomic_store::<u64>(p, TIME_FOREVER, release);
            lock();
            changed();
            unlock();
            return;
        }
        lock();
        while (atomic_load::<u64>(p, acquire) != TIME_FOREVER) wait_changed();
        unlock();
    }
}
public extern "C" void quasar_dispatch_once(u64 pred, u64 b) {
    if (b == 0) fatal("a NULL block was submitted");
    quasar_dispatch_once_f(pred, b, base.load64(b + 16));
}

// Timers: +0 next, +8 deadline, +16 queue, +24 item (dispatch_after) or 0,
// +32 source (timer sources).
static u64 TIMERS = 0;
static u64 TIMER_THREAD = 0;


// Adds timer t (the lock held), in deadline order.
void timer_add(u64 t) {
    unsafe {
        u64 prev = 0;
        u64 e = TIMERS;
        while (e != 0 && rd(e, 8) <= rd(t, 8)) {
            prev = e;
            e = rd(e, 0);
        }
        wr(t, 0, e);
        if (prev == 0) TIMERS = t; else wr(prev, 0, t);
        if (TIMER_THREAD == 0) {
            TIMER_THREAD = 1;
            u64 th = 0;
            c_int r = threads.quasar_pthread_create(&mut th, null, base.fn_addr(quasar_gcd_timer_thread), 0);
            if (r != 0) fatal("the timer thread could not be started");
            c_int d = threads.quasar_pthread_detach(th);
        }
        u64 ignored = u64(pthread_cond_broadcast(&mut TIMER_WAKE[0]));
    }
}
void timer_remove_source(u64 s) {
    unsafe {
        u64 prev = 0;
        u64 e = TIMERS;
        while (e != 0) {
            u64 next = rd(e, 0);
            if (rd(e, 32) == s) {
                if (prev == 0) TIMERS = next; else wr(prev, 0, next);
                item_free(e);
            } else {
                prev = e;
            }
            e = next;
        }
    }
}

extern "C" u64 quasar_gcd_timer_thread(u64 arg) {
    lock();
    while (true) {
        u64 t = 0;
        unsafe { t = TIMERS; }
        if (t == 0) {
            unsafe { bool w = wait_until(&mut TIMER_WAKE[0], TIME_FOREVER); }
            continue;
        }
        if (rd(t, 8) > uptime()) {
            unsafe { bool w = wait_until(&mut TIMER_WAKE[0], rd(t, 8)); }
            continue;
        }
        unsafe { TIMERS = rd(t, 0); }
        if (rd(t, 32) != 0) {
            source_fire_locked(rd(t, 32), t);
        } else {
            enqueue_locked(rd(t, 16), rd(t, 24));
            arc.quasar_objc_release(rd(t, 16));
            item_free(t);
        }
    }
    unlock();
    return 0;
}

public extern "C" void quasar_dispatch_after_f(u64 when, u64 q, u64 ctx, u64 f) {
    setup();
    need_queue(q, "dispatch_after");
    u64 i = item(f, ctx, 0);
    if (when == TIME_FOREVER) {
        item_free(i);
        return;
    }
    u64 t = item(0, 0, 0);
    wr(t, 8, deadline_of(when));
    u64 r = arc.quasar_objc_retain(q);
    wr(t, 16, q);
    wr(t, 24, i);
    lock();
    timer_add(t);
    unlock();
}
public extern "C" void quasar_dispatch_after(u64 when, u64 q, u64 b) {
    setup();
    need_queue(q, "dispatch_after");
    if (when == TIME_FOREVER) return;
    u64 i = block_item(b, 0);
    u64 t = item(0, 0, 0);
    wr(t, 8, deadline_of(when));
    u64 r = arc.quasar_objc_retain(q);
    wr(t, 16, q);
    wr(t, 24, i);
    lock();
    timer_add(t);
    unlock();
}

// dispatch_apply: a shared state of +0 next index, +8 count, +16
// function, +24 context, +32 helpers finished.
extern "C" u64 quasar_gcd_apply_helper(u64 st) {
    unsafe {
        u64* next = ptr_from_addr::<u64>(usize(st));
        while (true) {
            u64 k = atomic_load::<u64>(next, seq_cst);
            if (k < rd(st, 8) && atomic_cas::<u64>(next, k, k + 1, seq_cst, seq_cst) != k) continue;
            if (k >= rd(st, 8)) break;
            u64 r = base.call2(rd(st, 16), rd(st, 24), k);
        }
    }
    return 0;
}
extern "C" u64 quasar_gcd_apply_item(u64 st) {
    u64 r = quasar_gcd_apply_helper(st);
    lock();
    wr(st, 32, rd(st, 32) + 1);
    changed();
    unlock();
    return 0;
}
public extern "C" void quasar_dispatch_apply_f(u64 n, u64 q, u64 ctx, u64 f) {
    setup();
    if (n == 0) return;
    if (q == 0) q = quasar_dispatch_get_global_queue(0, 0);
    need_queue(q, "dispatch_apply");
    if (rd(q, 104) != 0) {
        for (u64 k = 0; k < n; k++) u64 r = base.call2(f, ctx, k);
        return;
    }
    u64 st = item(0, 0, 0);
    wr(st, 0, 0);
    wr(st, 8, n);
    wr(st, 16, f);
    wr(st, 24, ctx);
    wr(st, 32, 0);
    i64 cpus = 0;
    unsafe { cpus = sysconf(84); }
    u64 helpers = cpus > 1 ? u64(cpus) - 1 : 1;
    if (helpers > n - 1) helpers = n - 1;
    lock();
    for (u64 h = 0; h < helpers; h++) enqueue_locked(q, item(base.fn_addr(quasar_gcd_apply_item), st, 0));
    unlock();
    enter(q);
    u64 r = quasar_gcd_apply_helper(st);
    leave();
    lock();
    while (rd(st, 32) < helpers) wait_changed();
    unlock();
    item_free(st);
}
public extern "C" void quasar_dispatch_apply(u64 n, u64 q, u64 b) {
    if (b == 0) fatal("a NULL block was submitted");
    quasar_dispatch_apply_f(n, q, b, base.load64(b + 16));
}

// ---- groups ---------------------------------------------------------------------------------

public extern "C" u64 quasar_dispatch_group_create() {
    setup();
    return make(c_group(), K_GROUP);
}
public extern "C" void quasar_dispatch_group_enter(u64 g) {
    setup();
    lock();
    wr(g, 16, rd(g, 16) + 1);
    unlock();
}
void group_leave_locked(u64 g) {
    if (rd(g, 16) == 0) {
        unlock();
        fatal("unbalanced call to dispatch_group_leave()");
    }
    wr(g, 16, rd(g, 16) - 1);
    if (rd(g, 16) == 0) {
        u64 i = rd(g, 24);
        wr(g, 24, 0);
        while (i != 0) {
            u64 next = rd(i, 0);
            u64 q = rd(i, 48);
            enqueue_locked(q, i);
            arc.quasar_objc_release(q);
            i = next;
        }
    }
    changed();
}
public extern "C" void quasar_dispatch_group_leave(u64 g) {
    setup();
    lock();
    group_leave_locked(g);
    unlock();
}
// 0 when the group emptied, KERN_OPERATION_TIMED_OUT otherwise.
public extern "C" u64 quasar_dispatch_group_wait(u64 g, u64 timeout) {
    setup();
    u64 deadline = deadline_of(timeout);
    lock();
    while (rd(g, 16) != 0) {
        if (!wait_changed_until(deadline)) {
            unlock();
            return TIMED_OUT;
        }
        if (deadline != TIME_FOREVER && uptime() >= deadline && rd(g, 16) != 0) {
            unlock();
            return TIMED_OUT;
        }
    }
    unlock();
    return 0;
}
void group_submit(u64 g, u64 q, u64 i) {
    u64 r = arc.quasar_objc_retain(g);
    wr(i, 32, g);
    lock();
    wr(g, 16, rd(g, 16) + 1);
    enqueue_locked(q, i);
    unlock();
}
public extern "C" void quasar_dispatch_group_async_f(u64 g, u64 q, u64 ctx, u64 f) {
    setup();
    need_queue(q, "dispatch_group_async");
    group_submit(g, q, item(f, ctx, 0));
}
public extern "C" void quasar_dispatch_group_async(u64 g, u64 q, u64 b) {
    setup();
    need_queue(q, "dispatch_group_async");
    group_submit(g, q, block_item(b, 0));
}
void group_notify(u64 g, u64 q, u64 i) {
    lock();
    if (rd(g, 16) == 0) {
        enqueue_locked(q, i);
    } else {
        u64 r = arc.quasar_objc_retain(q);
        wr(i, 48, q);
        wr(i, 0, rd(g, 24));
        wr(g, 24, i);
    }
    unlock();
}
public extern "C" void quasar_dispatch_group_notify_f(u64 g, u64 q, u64 ctx, u64 f) {
    setup();
    need_queue(q, "dispatch_group_notify");
    group_notify(g, q, item(f, ctx, 0));
}
public extern "C" void quasar_dispatch_group_notify(u64 g, u64 q, u64 b) {
    setup();
    need_queue(q, "dispatch_group_notify");
    group_notify(g, q, block_item(b, 0));
}

// ---- semaphores -----------------------------------------------------------------------------

// NULL for a negative value, as documented.
public extern "C" u64 quasar_dispatch_semaphore_create(i64 value) {
    setup();
    if (value < 0) return 0;
    u64 s = make(c_semaphore(), K_SEMAPHORE);
    wr(s, 16, bitcast::<u64>(value));
    wr(s, 32, bitcast::<u64>(value));
    return s;
}
public extern "C" u64 quasar_dispatch_semaphore_wait(u64 s, u64 timeout) {
    setup();
    u64 deadline = deadline_of(timeout);
    lock();
    i64 v = bitcast::<i64>(rd(s, 16)) - 1;
    wr(s, 16, bitcast::<u64>(v));
    if (v >= 0) {
        unlock();
        return 0;
    }
    while (rd(s, 24) == 0) {
        bool more = wait_changed_until(deadline);
        if (rd(s, 24) != 0) break;
        if (!more || (deadline != TIME_FOREVER && uptime() >= deadline)) {
            wr(s, 16, bitcast::<u64>(bitcast::<i64>(rd(s, 16)) + 1));
            unlock();
            return TIMED_OUT;
        }
    }
    wr(s, 24, rd(s, 24) - 1);
    unlock();
    return 0;
}
// Non-zero when a waiting thread was woken.
public extern "C" u64 quasar_dispatch_semaphore_signal(u64 s) {
    setup();
    lock();
    i64 v = bitcast::<i64>(rd(s, 16)) + 1;
    wr(s, 16, bitcast::<u64>(v));
    u64 woke = 0;
    if (v <= 0) {
        wr(s, 24, rd(s, 24) + 1);
        woke = 1;
        changed();
    }
    unlock();
    return woke;
}

// ---- timer sources --------------------------------------------------------------------------
//
// Source fields: the queue (retained), the event handler (function,
// context or copied block, flags), the cancel handler (the same), the
// suspend count and context at a queue's places, the timer's start (Mach
// time) and interval, the firings counted and those of the handler
// running, and the cancelled, queued, armed, cancel-done and held flags.

constexpr u64 S_QUEUE = 16;
constexpr u64 S_FN = 24;
constexpr u64 S_CTX = 32;
constexpr u64 S_FLAGS = 40;
constexpr u64 S_CANCEL_FN = 48;
constexpr u64 S_SUSPEND = 56;      // the same place as a queue's
constexpr u64 S_CONTEXT = 64;      // the same place as a queue's
constexpr u64 S_START = 80;
constexpr u64 S_INTERVAL = 88;
constexpr u64 S_DATA = 96;
constexpr u64 S_RUNNING_DATA = 104;
constexpr u64 S_CANCELLED = 112;
constexpr u64 S_QUEUED = 120;
constexpr u64 S_CANCEL_CTX = 128;
constexpr u64 S_CANCEL_FLAGS = 136;
constexpr u64 S_ARMED = 144;
constexpr u64 S_CANCEL_DONE = 152;
constexpr u64 S_HELD = 160;         // the reference an active source holds on itself until cancelled
constexpr u64 S_KIND = 168;         // 0 timer, 1 read, 2 write
constexpr u64 S_HANDLE = 176;       // the descriptor
constexpr u64 S_READY = 184;        // the descriptor was ready (the handler runs even with data 0)
constexpr u64 S_POLLED = 192;       // the I/O thread is polling the descriptor now
constexpr u64 S_IO = 200;           // in the I/O thread's list

public extern "C" u64 quasar_dispatch_source_create(u64 type, u64 handle, u64 mask, u64 q) {
    setup();
    u64 kind = 0;
    if (type == type_read()) {
        kind = 1;
    } else if (type == type_write()) {
        kind = 2;
    } else if (type != type_timer()) {
        return 0;
    }
    // A descriptor must fit in an int and be open; nothing is masked.
    if (kind != 0 && (handle > 0x7fffffff || mask != 0)) return 0;
    if (kind != 0) {
        c_int fl = 0;
        unsafe { fl = fcntl(c_int(handle), 1); }   // F_GETFD
        if (fl < 0) return 0;
    }
    if (q == 0) q = quasar_dispatch_get_global_queue(0, 0);
    need_queue(q, "dispatch_source_create");
    u64 s = make(c_source(), K_SOURCE);
    wr(s, S_KIND, kind);
    wr(s, S_HANDLE, handle);
    u64 r = arc.quasar_objc_retain(q);
    wr(s, S_QUEUE, q);
    wr(s, S_SUSPEND, 1);    // sources start suspended
    wr(s, S_START, TIME_FOREVER);
    wr(s, S_INTERVAL, TIME_FOREVER);
    return s;
}
void set_handler(u64 s, u64 fn_off, u64 ctx_off, u64 flags_off, u64 f, u64 ctx, u64 flags) {
    lock();
    u64 old_ctx = rd(s, ctx_off);
    u64 old_flags = rd(s, flags_off);
    wr(s, fn_off, f);
    wr(s, ctx_off, ctx);
    wr(s, flags_off, flags);
    unlock();
    if ((old_flags & F_BLOCK) != 0 && old_ctx != 0) blocks.quasar_Block_release(old_ctx);
}
public extern "C" void quasar_dispatch_source_set_event_handler(u64 s, u64 b) {
    setup();
    if (b == 0) {
        set_handler(s, S_FN, S_CTX, S_FLAGS, 0, 0, 0);
        return;
    }
    u64 c = blocks.quasar_Block_copy(b);
    set_handler(s, S_FN, S_CTX, S_FLAGS, base.load64(c + 16), c, F_BLOCK);
}
// The function form gets the source's context.
public extern "C" void quasar_dispatch_source_set_event_handler_f(u64 s, u64 f) {
    setup();
    set_handler(s, S_FN, S_CTX, S_FLAGS, f, 0, 0);
}
public extern "C" void quasar_dispatch_source_set_cancel_handler(u64 s, u64 b) {
    setup();
    if (b == 0) {
        set_handler(s, S_CANCEL_FN, S_CANCEL_CTX, S_CANCEL_FLAGS, 0, 0, 0);
        return;
    }
    u64 c = blocks.quasar_Block_copy(b);
    set_handler(s, S_CANCEL_FN, S_CANCEL_CTX, S_CANCEL_FLAGS, base.load64(c + 16), c, F_BLOCK);
}
public extern "C" void quasar_dispatch_source_set_cancel_handler_f(u64 s, u64 f) {
    setup();
    set_handler(s, S_CANCEL_FN, S_CANCEL_CTX, S_CANCEL_FLAGS, f, 0, 0);
}

// Arms s's timer (the lock held) when it is resumed, set and not cancelled.
void source_arm_locked(u64 s) {
    timer_remove_source(s);
    wr(s, S_ARMED, 0);
    if (rd(s, S_SUSPEND) != 0 || rd(s, S_CANCELLED) != 0 || rd(s, S_START) == TIME_FOREVER) return;
    u64 t = item(0, 0, 0);
    wr(t, 8, rd(s, S_START));
    wr(t, 32, s);
    wr(s, S_ARMED, 1);
    timer_add(t);
}
// A resumed source stays alive until it is cancelled, as on macOS (the
// timer thread refers to it).
void source_activate_locked(u64 s) {
    if (rd(s, S_CANCELLED) != 0) {
        cancel_locked(s);
        return;
    }
    if (rd(s, S_HELD) == 0) {
        u64 kept = arc.quasar_objc_retain(s);
        wr(s, S_HELD, 1);
    }
    source_arm_locked(s);
    if (rd(s, S_KIND) != 0) io_add_locked(s);
    if (rd(s, S_DATA) != 0) handler_queue_locked(s);
}

// start: a dispatch_time_t; interval in nanoseconds (FOREVER: once).
public extern "C" void quasar_dispatch_source_set_timer(u64 s, u64 start, u64 interval, u64 leeway) {
    setup();
    lock();
    if (rd(s, S_KIND) != 0) {
        unlock();
        return;
    }
    wr(s, S_START, deadline_of(start));
    wr(s, S_INTERVAL, interval == 0 ? 1 : interval);
    source_arm_locked(s);
    unlock();
}


// Queues the event handler once (the lock held).
void handler_queue_locked(u64 s) {
    if (rd(s, S_QUEUED) != 0 || rd(s, S_CANCELLED) != 0 || rd(s, S_SUSPEND) != 0) return;
    wr(s, S_QUEUED, 1);
    u64 r = arc.quasar_objc_retain(s);
    enqueue_locked(rd(s, S_QUEUE), item(base.fn_addr(quasar_gcd_source_event), s, 0));
}
// Timer t of source s fired (the lock held): counts it, re-arms a
// repeating timer, and queues the handler.
void source_fire_locked(u64 s, u64 t) {
    item_free(t);
    wr(s, S_ARMED, 0);
    if (rd(s, S_CANCELLED) != 0) return;
    wr(s, S_DATA, rd(s, S_DATA) + 1);
    if (rd(s, S_INTERVAL) != TIME_FOREVER) {
        u64 next = rd(s, S_START) + rd(s, S_INTERVAL);
        u64 now_t = uptime();
        // Missed intervals are counted, not delivered one by one.
        while (next <= now_t) {
            next = next + rd(s, S_INTERVAL);
            wr(s, S_DATA, rd(s, S_DATA) + 1);
        }
        wr(s, S_START, next);
        source_arm_locked(s);
    } else {
        wr(s, S_START, TIME_FOREVER);
    }
    handler_queue_locked(s);
}
extern "C" u64 quasar_gcd_source_event(u64 s) {
    lock();
    wr(s, S_QUEUED, 0);
    u64 data = rd(s, S_DATA);
    wr(s, S_DATA, 0);
    wr(s, S_RUNNING_DATA, data);
    bool go = rd(s, S_CANCELLED) == 0 && (data != 0 || rd(s, S_READY) != 0);
    wr(s, S_READY, 0);
    u64 f = rd(s, S_FN);
    u64 c = (rd(s, S_FLAGS) & F_BLOCK) != 0 ? rd(s, S_CTX) : rd(s, S_CONTEXT);
    if (go && f != 0 && (rd(s, S_FLAGS) & F_BLOCK) != 0) u64 kept = blocks.quasar_Block_copy(c);
    unlock();
    if (go && f != 0) {
        u64 r = base.call1(f, c);
        if ((rd(s, S_FLAGS) & F_BLOCK) != 0) blocks.quasar_Block_release(c);
    }
    // A descriptor source is polled again.
    if (rd(s, S_KIND) != 0) {
        lock();
        io_wake();
        unlock();
    }
    arc.quasar_objc_release(s);
    return 0;
}
void cancel_locked(u64 s) {
    timer_remove_source(s);
    if (rd(s, S_KIND) != 0) io_remove_locked(s);
    if (rd(s, S_CANCEL_DONE) != 0 || rd(s, S_SUSPEND) != 0) return;
    wr(s, S_CANCEL_DONE, 1);
    // The cancel item takes over the source's own reference (released
    // after the handler, outside the lock).
    bool held = rd(s, S_HELD) != 0;
    wr(s, S_HELD, 0);
    if (rd(s, S_CANCEL_FN) != 0 || held) {
        if (!held) u64 r = arc.quasar_objc_retain(s);
        enqueue_locked(rd(s, S_QUEUE), item(base.fn_addr(quasar_gcd_source_cancel), s, 0));
    }
}
extern "C" u64 quasar_gcd_source_cancel(u64 s) {
    // Not while the I/O thread may still be polling the descriptor.
    lock();
    while (rd(s, S_POLLED) != 0) bool more = wait_changed_until(TIME_FOREVER);
    unlock();
    u64 f = rd(s, S_CANCEL_FN);
    u64 c = (rd(s, S_CANCEL_FLAGS) & F_BLOCK) != 0 ? rd(s, S_CANCEL_CTX) : rd(s, S_CONTEXT);
    if (f != 0) u64 r = base.call1(f, c);
    arc.quasar_objc_release(s);
    return 0;
}
public extern "C" void quasar_dispatch_source_cancel(u64 s) {
    setup();
    lock();
    wr(s, S_CANCELLED, 1);
    cancel_locked(s);
    unlock();
}
public extern "C" u64 quasar_dispatch_source_testcancel(u64 s) { return s != 0 && rd(s, S_CANCELLED) != 0 ? 1 : 0; }
// The timer's fire count delivered to the running handler.
public extern "C" u64 quasar_dispatch_source_get_data(u64 s) { return s == 0 ? 0 : rd(s, S_RUNNING_DATA); }
public extern "C" u64 quasar_dispatch_source_get_handle(u64 s) { return s == 0 ? 0 : rd(s, S_HANDLE); }
public extern "C" u64 quasar_dispatch_source_get_mask(u64 s) { return 0; }

void source_dispose(u64 s) {
    if ((rd(s, S_FLAGS) & F_BLOCK) != 0 && rd(s, S_CTX) != 0) blocks.quasar_Block_release(rd(s, S_CTX));
    if ((rd(s, S_CANCEL_FLAGS) & F_BLOCK) != 0 && rd(s, S_CANCEL_CTX) != 0) blocks.quasar_Block_release(rd(s, S_CANCEL_CTX));
    if (rd(s, S_QUEUE) != 0) arc.quasar_objc_release(rd(s, S_QUEUE));
}

// ---- descriptor sources: the I/O thread ------------------------------------------------------
//
// IO_LIST holds the active read and write sources (each holds itself until
// cancelled, so the list needs no reference of its own); IO_WAKE is an
// eventfd that wakes the thread when the list or a source's state changes.

static u64 IO_LIST = 0;
static u64 IO_N = 0;
static u64 IO_CAP = 0;
static i64 IO_WAKE = -1;

// Wakes the I/O thread (the lock held).
void io_wake() {
    unsafe {
        if (IO_WAKE < 0) return;
        u64[1] one = {1};
        c_long ignored = write(c_int(IO_WAKE), ptr_from_addr::<u8>(usize(addr(&one[0]))), 8);
    }
}
void io_add_locked(u64 s) {
    if (rd(s, S_IO) != 0) {
        io_wake();
        return;
    }
    unsafe {
        if (IO_WAKE < 0) {
            IO_WAKE = i64(eventfd(0, 0x80800));   // EFD_CLOEXEC | EFD_NONBLOCK
            if (IO_WAKE < 0) fatal("the I/O thread's eventfd could not be made");
            u64 th = 0;
            c_int r = threads.quasar_pthread_create(&mut th, null, base.fn_addr(quasar_gcd_io_thread), 0);
            if (r != 0) fatal("the I/O thread could not be started");
            c_int d = threads.quasar_pthread_detach(th);
        }
        if (IO_N == IO_CAP) {
            IO_CAP = IO_CAP == 0 ? 8 : IO_CAP * 2;
            IO_LIST = IO_LIST == 0 ? base.mem_alloc(usize(IO_CAP * 8)) : base.mem_grow(IO_LIST, usize(IO_CAP * 8));
        }
        base.store64(IO_LIST + IO_N * 8, s);
        IO_N++;
    }
    wr(s, S_IO, 1);
    io_wake();
}
void io_remove_locked(u64 s) {
    if (rd(s, S_IO) == 0) return;
    wr(s, S_IO, 0);
    unsafe {
        for (u64 i = 0; i < IO_N; i++) {
            if (base.load64(IO_LIST + i * 8) == s) {
                base.store64(IO_LIST + i * 8, base.load64(IO_LIST + (IO_N - 1) * 8));
                IO_N--;
                break;
            }
        }
    }
    io_wake();
}
// What a ready descriptor reports (the lock not needed).
u64 io_data(u64 kind, c_int fd) {
    i32[1] n = {0};
    if (kind == 1) {
        unsafe {
            if (ioctl(fd, 0x541b, ptr_from_addr::<u8>(usize(addr(&mut n[0])))) < 0) return 0;   // FIONREAD
        }
        return n[0] < 0 ? 0 : u64(n[0]);
    }
    c_int size = 0;
    unsafe { size = fcntl(fd, 1032); }   // F_GETPIPE_SZ
    if (size <= 0) return 1;
    unsafe {
        if (ioctl(fd, 0x541b, ptr_from_addr::<u8>(usize(addr(&mut n[0])))) < 0) return 1;
    }
    i64 room = i64(size) - i64(n[0]);
    return room > 0 ? u64(room) : 1;
}
extern "C" u64 quasar_gcd_io_thread(u64 arg) {
    u64 cap = 8;
    u64 fds = base.mem_alloc(usize((cap + 1) * 8));
    u64 srcs = base.mem_alloc(usize(cap * 8));
    lock();
    while (true) {
        u64 n = 0;
        u64 all = 0;
        u64 count = 0;
        unsafe {
            all = IO_LIST;
            count = IO_N;
            base.store32(fds, u32(IO_WAKE));
        }
        base.store32(fds + 4, 1);   // POLLIN
        for (u64 i = 0; i < count; i++) {
            u64 s = base.load64(all + i * 8);
            if (rd(s, S_SUSPEND) != 0 || rd(s, S_QUEUED) != 0 || rd(s, S_CANCELLED) != 0) continue;
            if (n == cap) {
                cap = cap * 2;
                fds = base.mem_grow(fds, usize((cap + 1) * 8));
                srcs = base.mem_grow(srcs, usize(cap * 8));
            }
            base.store64(srcs + n * 8, s);
            wr(s, S_POLLED, 1);
            base.store32(fds + (n + 1) * 8, u32(rd(s, S_HANDLE)));
            base.store32(fds + (n + 1) * 8 + 4, rd(s, S_KIND) == 1 ? 1 : 4);   // POLLIN, POLLOUT
            n++;
        }
        unlock();
        c_int r = 0;
        unsafe { r = ppoll(ptr_from_addr::<u8>(usize(fds)), c_ulong(n + 1), null, null); }
        lock();
        if (r > 0 && (base.load32(fds + 4) >> 16) != 0) {
            u64[1] v = {0};
            unsafe { c_long ignored = read(c_int(IO_WAKE), ptr_from_addr::<u8>(usize(addr(&mut v[0]))), 8); }
        }
        for (u64 k = 0; k < n; k++) {
            u64 s = base.load64(srcs + k * 8);
            wr(s, S_POLLED, 0);
            u32 rev = base.load32(fds + (k + 1) * 8 + 4) >> 16;
            if (r <= 0 || rev == 0 || rd(s, S_IO) == 0 || rd(s, S_CANCELLED) != 0) continue;
            if ((rev & 0x20) != 0) {
                // POLLNVAL: closed behind the source's back; it stops being polled.
                log.warn("dispatch source: descriptor {} is not open; it is no longer watched", rd(s, S_HANDLE));
                io_remove_locked(s);
                continue;
            }
            wr(s, S_DATA, io_data(rd(s, S_KIND), c_int(rd(s, S_HANDLE))));
            wr(s, S_READY, 1);
            handler_queue_locked(s);
        }
        changed();
    }
    unlock();
    return 0;
}

// ---- exports --------------------------------------------------------------------------------

public constexpr u32 COUNT = 63;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_dispatch_async";
        case 1: return "_dispatch_async_f";
        case 2: return "_dispatch_sync";
        case 3: return "_dispatch_sync_f";
        case 4: return "_dispatch_barrier_async";
        case 5: return "_dispatch_barrier_async_f";
        case 6: return "_dispatch_barrier_sync";
        case 7: return "_dispatch_barrier_sync_f";
        case 8: return "_dispatch_after";
        case 9: return "_dispatch_after_f";
        case 10: return "_dispatch_apply";
        case 11: return "_dispatch_apply_f";
        case 12: return "_dispatch_once";
        case 13: return "_dispatch_once_f";
        case 14: return "_dispatch_main";
        case 15: return "_dispatch_queue_create";
        case 16: return "_dispatch_queue_attr_make_with_qos_class";
        case 17: return "_dispatch_queue_attr_make_initially_inactive";
        case 18: return "_dispatch_queue_attr_make_with_autorelease_frequency";
        case 19: return "_dispatch_get_global_queue";
        case 20: return "_dispatch_get_current_queue";
        case 21: return "_dispatch_queue_get_label";
        case 22: return "_dispatch_set_target_queue";
        case 23: return "_dispatch_activate";
        case 24: return "_dispatch_set_context";
        case 25: return "_dispatch_get_context";
        case 26: return "_dispatch_set_finalizer_f";
        case 27: return "_dispatch_retain";
        case 28: return "_dispatch_release";
        case 29: return "_dispatch_suspend";
        case 30: return "_dispatch_resume";
        case 31: return "_dispatch_queue_set_specific";
        case 32: return "_dispatch_queue_get_specific";
        case 33: return "_dispatch_get_specific";
        case 34: return "_dispatch_time";
        case 35: return "_dispatch_walltime";
        case 36: return "_dispatch_group_create";
        case 37: return "_dispatch_group_enter";
        case 38: return "_dispatch_group_leave";
        case 39: return "_dispatch_group_wait";
        case 40: return "_dispatch_group_async";
        case 41: return "_dispatch_group_async_f";
        case 42: return "_dispatch_group_notify";
        case 43: return "_dispatch_group_notify_f";
        case 44: return "_dispatch_semaphore_create";
        case 45: return "_dispatch_semaphore_wait";
        case 46: return "_dispatch_semaphore_signal";
        case 47: return "_dispatch_source_create";
        case 48: return "_dispatch_source_set_event_handler";
        case 49: return "_dispatch_source_set_event_handler_f";
        case 50: return "_dispatch_source_set_cancel_handler";
        case 51: return "_dispatch_source_set_cancel_handler_f";
        case 52: return "_dispatch_source_set_timer";
        case 53: return "_dispatch_source_cancel";
        case 54: return "_dispatch_source_testcancel";
        case 55: return "_dispatch_source_get_data";
        case 56: return "_dispatch_source_get_handle";
        case 57: return "_dispatch_source_get_mask";
        case 58: return "__dispatch_main_q";
        case 59: return "__dispatch_queue_attr_concurrent";
        case 60: return "__dispatch_source_type_timer";
        case 61: return "__dispatch_source_type_read";
        case 62: return "__dispatch_source_type_write";
        default: return "";
    }
}
public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_dispatch_async);
        case 1: return base.fn_addr(quasar_dispatch_async_f);
        case 2: return base.fn_addr(quasar_dispatch_sync);
        case 3: return base.fn_addr(quasar_dispatch_sync_f);
        case 4: return base.fn_addr(quasar_dispatch_barrier_async);
        case 5: return base.fn_addr(quasar_dispatch_barrier_async_f);
        case 6: return base.fn_addr(quasar_dispatch_barrier_sync);
        case 7: return base.fn_addr(quasar_dispatch_barrier_sync_f);
        case 8: return base.fn_addr(quasar_dispatch_after);
        case 9: return base.fn_addr(quasar_dispatch_after_f);
        case 10: return base.fn_addr(quasar_dispatch_apply);
        case 11: return base.fn_addr(quasar_dispatch_apply_f);
        case 12: return base.fn_addr(quasar_dispatch_once);
        case 13: return base.fn_addr(quasar_dispatch_once_f);
        case 14: return base.fn_addr(quasar_dispatch_main);
        case 15: return base.fn_addr(quasar_dispatch_queue_create);
        case 16: return base.fn_addr(quasar_dispatch_queue_attr_make_with_qos_class);
        case 17: return base.fn_addr(quasar_dispatch_queue_attr_make_initially_inactive);
        case 18: return base.fn_addr(quasar_dispatch_queue_attr_make_with_autorelease_frequency);
        case 19: return base.fn_addr(quasar_dispatch_get_global_queue);
        case 20: return base.fn_addr(quasar_dispatch_get_current_queue);
        case 21: return base.fn_addr(quasar_dispatch_queue_get_label);
        case 22: return base.fn_addr(quasar_dispatch_set_target_queue);
        case 23: return base.fn_addr(quasar_dispatch_activate);
        case 24: return base.fn_addr(quasar_dispatch_set_context);
        case 25: return base.fn_addr(quasar_dispatch_get_context);
        case 26: return base.fn_addr(quasar_dispatch_set_finalizer_f);
        case 27: return base.fn_addr(quasar_dispatch_retain);
        case 28: return base.fn_addr(quasar_dispatch_release);
        case 29: return base.fn_addr(quasar_dispatch_suspend);
        case 30: return base.fn_addr(quasar_dispatch_resume);
        case 31: return base.fn_addr(quasar_dispatch_queue_set_specific);
        case 32: return base.fn_addr(quasar_dispatch_queue_get_specific);
        case 33: return base.fn_addr(quasar_dispatch_get_specific);
        case 34: return base.fn_addr(quasar_dispatch_time);
        case 35: return base.fn_addr(quasar_dispatch_walltime);
        case 36: return base.fn_addr(quasar_dispatch_group_create);
        case 37: return base.fn_addr(quasar_dispatch_group_enter);
        case 38: return base.fn_addr(quasar_dispatch_group_leave);
        case 39: return base.fn_addr(quasar_dispatch_group_wait);
        case 40: return base.fn_addr(quasar_dispatch_group_async);
        case 41: return base.fn_addr(quasar_dispatch_group_async_f);
        case 42: return base.fn_addr(quasar_dispatch_group_notify);
        case 43: return base.fn_addr(quasar_dispatch_group_notify_f);
        case 44: return base.fn_addr(quasar_dispatch_semaphore_create);
        case 45: return base.fn_addr(quasar_dispatch_semaphore_wait);
        case 46: return base.fn_addr(quasar_dispatch_semaphore_signal);
        case 47: return base.fn_addr(quasar_dispatch_source_create);
        case 48: return base.fn_addr(quasar_dispatch_source_set_event_handler);
        case 49: return base.fn_addr(quasar_dispatch_source_set_event_handler_f);
        case 50: return base.fn_addr(quasar_dispatch_source_set_cancel_handler);
        case 51: return base.fn_addr(quasar_dispatch_source_set_cancel_handler_f);
        case 52: return base.fn_addr(quasar_dispatch_source_set_timer);
        case 53: return base.fn_addr(quasar_dispatch_source_cancel);
        case 54: return base.fn_addr(quasar_dispatch_source_testcancel);
        case 55: return base.fn_addr(quasar_dispatch_source_get_data);
        case 56: return base.fn_addr(quasar_dispatch_source_get_handle);
        case 57: return base.fn_addr(quasar_dispatch_source_get_mask);
        case 58: return main_queue();
        case 59: return attr_concurrent();
        case 60: return type_timer();
        case 61: return type_read();
        default: return type_write();
    }
}
// The address of the Darwin symbol n, if it is one of these. The data
// symbols are set up first, so that their class words are in place before
// guest code reads them.
public optional<u64> lookup(str n) {
    if (n.len < 10 || n[0] != 95 || n[1] != 95 && n[1] != 100) return none;
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) {
            if (i >= 58) setup();
            return some(address(i));
        }
    }
    return none;
}
