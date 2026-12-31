// emulator.objc.fthread: NSThread, the locks (NSLock, NSRecursiveLock,
// NSCondition, NSConditionLock) and NSObject's performSelector family
// over threads and run loops (docs/FOUNDATION.md F5c), from Apple's
// documentation.
//
// An NSThread runs on a thread made with quasar_pthread_create (so guest
// code runs on it as on any pthread). The current thread's object is
// kept in thread-local storage: the one started, the main thread's
// (made at first use), or, on a thread NSThread did not start (a
// dispatch worker, a pthread), one made at first use that is kept while
// the process runs. The locks are glibc mutexes and condition variables.
@mode(controlled) module emulator.objc.fthread;
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.date;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;
import emulator.runtime.threads;

extern "C" {
    c_int pthread_mutexattr_init(u8* a);
    c_int pthread_mutexattr_settype(u8* a, c_int kind);
    c_int pthread_mutexattr_destroy(u8* a);
    c_int pthread_mutex_init(u8* m, const u8* attr);
    c_int pthread_mutex_destroy(u8* m);
    c_int pthread_mutex_lock(u8* m);
    c_int pthread_mutex_trylock(u8* m);
    c_int pthread_mutex_timedlock(u8* m, const u64* at);
    c_int pthread_mutex_unlock(u8* m);
    c_int pthread_cond_init(u8* c, const u8* attr);
    c_int pthread_cond_destroy(u8* c);
    c_int pthread_cond_wait(u8* c, u8* m);
    c_int pthread_cond_timedwait(u8* c, u8* m, const u64* at);
    c_int pthread_cond_signal(u8* c);
    c_int pthread_cond_broadcast(u8* c);
    c_int pthread_attr_init(u8* a);
    c_int pthread_attr_setstacksize(u8* a, usize size);
    c_int pthread_attr_destroy(u8* a);
    c_int clock_gettime(c_int clock, u64* ts);
    c_int nanosleep(const u64* want, u64* left);
}

constexpr c_int MUTEX_RECURSIVE = 1;
constexpr c_int MUTEX_ERRORCHECK = 2;
constexpr c_int E_PERM = 1;
constexpr c_int E_BUSY = 16;
constexpr c_int E_DEADLK = 35;
constexpr c_int E_TIMEDOUT = 110;
constexpr c_int CLOCK_REALTIME = 0;
// Seconds from 1970 to 2001 (CFAbsoluteTime's reference date).
constexpr f64 UNIX_2001 = 978307200.0;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
f64 rdf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void wrf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
u8* p8(u64 a) { unsafe { return ptr_from_addr::<u8>(usize(a)); } }

// ---- glibc primitives -----------------------------------------------------------------------

// A new mutex (64 bytes, malloc'd) of kind (0: normal).
u64 new_mutex(c_int kind) {
    u64 m = base.mem_zalloc(64);
    u64[8] attr = {};
    unsafe {
        u8* a = ptr_from_addr::<u8>(addr(&attr[0]));
        c_int r = pthread_mutexattr_init(a);
        r = pthread_mutexattr_settype(a, kind);
        r = pthread_mutex_init(p8(m), a);
        r = pthread_mutexattr_destroy(a);
    }
    return m;
}
u64 new_cond() {
    u64 c = base.mem_zalloc(64);
    unsafe { c_int r = pthread_cond_init(p8(c), null); }
    return c;
}
void free_mutex(u64 m) {
    if (m == 0) return;
    unsafe { c_int r = pthread_mutex_destroy(p8(m)); }
    base.mem_free(m);
}
void free_cond(u64 c) {
    if (c == 0) return;
    unsafe { c_int r = pthread_cond_destroy(p8(c)); }
    base.mem_free(c);
}
c_int mlock(u64 m) { unsafe { return pthread_mutex_lock(p8(m)); } }
c_int mtry(u64 m) { unsafe { return pthread_mutex_trylock(p8(m)); } }
c_int munlock(u64 m) { unsafe { return pthread_mutex_unlock(p8(m)); } }
void cwait(u64 c, u64 m) { unsafe { c_int r = pthread_cond_wait(p8(c), p8(m)); } }
void csignal(u64 c) { unsafe { c_int r = pthread_cond_signal(p8(c)); } }
void cbroadcast(u64 c) { unsafe { c_int r = pthread_cond_broadcast(p8(c)); } }

// CFAbsoluteTime t as a CLOCK_REALTIME timespec at address ts.
void abs_time(f64 t, u64 ts) {
    f64 u = t + UNIX_2001;
    if (u < 0.0) u = 0.0;
    if (u > 1.0e15) u = 1.0e15;
    f64 whole = f64(i64(u));
    base.store64(ts, u64(i64(whole)));
    i64 ns = i64((u - whole) * 1.0e9);
    if (ns < 0) ns = 0;
    if (ns > 999999999) ns = 999999999;
    base.store64(ts + 8, u64(ns));
}
// The date d (an NSDate) as a CFAbsoluteTime; nil is now.
f64 when(u64 d) { return d == 0 ? object.quasar_CFAbsoluteTimeGetCurrent() : date.time(d); }
// Waits on c with m locked until t; false when t passed.
bool cwait_until(u64 c, u64 m, f64 t) {
    u64[2] ts = {};
    c_int r = 0;
    unsafe {
        abs_time(t, u64(addr(&ts[0]))); r = pthread_cond_timedwait(p8(c), p8(m), ptr_from_addr::<u64>(addr(&ts[0]))); }
    return r != E_TIMEDOUT;
}
// Locks m by t; false when t passed first.
bool mlock_until(u64 m, f64 t) {
    u64[2] ts = {};
    c_int r = 0;
    unsafe {
        abs_time(t, u64(addr(&ts[0]))); r = pthread_mutex_timedlock(p8(m), ptr_from_addr::<u64>(addr(&ts[0]))); }
    return r == 0;
}
public void sleep_seconds(f64 s) {
    if (!(s > 0.0)) return;
    if (s > 1.0e9) s = 1.0e9;
    u64[2] want = {u64(i64(s)), u64(i64((s - f64(i64(s))) * 1.0e9))};
    u64[2] left = {};
    unsafe {
        while (nanosleep(ptr_from_addr::<u64>(addr(&want[0])), ptr_from_addr::<u64>(addr(&left[0]))) != 0) {
            want[0] = left[0];
            want[1] = left[1];
        }
    }
}

// ---- NSThread -------------------------------------------------------------------------------
//
// An NSThread: +8 target (retained), +16 selector, +24 argument
// (retained), +32 block (copied), +40 name (a copy), +48 state (0 new, 1
// executing, 2 finished), +56 cancelled, +64 thread dictionary, +72 stack
// size, +80 its CFRunLoop (once running), +88 priority (f64), +96
// quality of service, +104 1 for the main thread's object, +112 1 when
// NSThread started the thread. The state and run loop are read under
// STATE_LOCK.

constexpr u32 THREAD_SIZE = 120;
constexpr u64 S_NEW = 0;
constexpr u64 S_EXECUTING = 1;
constexpr u64 S_FINISHED = 2;
constexpr i64 QOS_DEFAULT = -1;

static u64 C_THREAD = 0;
static u64 MAIN = 0;
static u64 MULTI = 0;
static u64 STATE_LOCK = 0;
@thread_local static u64 CURRENT = 0;

u64 thread_class() { unsafe { return C_THREAD; } }
u64 state_lock() { unsafe { return STATE_LOCK; } }
void slock() { c_int r = mlock(state_lock()); }
void sunlock() { c_int r = munlock(state_lock()); }

u64 new_thread_object(u64 c) {
    u64 t = nsobject.create(c, 0);
    wrf(t, 88, 0.5);
    wr(t, 96, bitcast::<u64>(QOS_DEFAULT));
    return t;
}
// This thread's NSThread (not retained; it lives while the thread does).
public u64 current() {
    u64 t = 0;
    unsafe { t = CURRENT; }
    if (t != 0) return t;
    if (threads.quasar_pthread_main_np() != 0) {
        t = main_thread();
    } else {
        // A thread NSThread did not start: its object is kept.
        t = new_thread_object(thread_class());
        wr(t, 48, S_EXECUTING);
        wr(t, 80, runloop.quasar_CFRunLoopGetCurrent());
    }
    unsafe { CURRENT = t; }
    return t;
}
public u64 main_thread() {
    unsafe {
        if (atomic_load::<u64>(&mut MAIN, acquire) != 0) return MAIN;
    }
    slock();
    u64 m = 0;
    unsafe { m = MAIN; }
    if (m == 0) {
        m = new_thread_object(thread_class());
        wr(m, 48, S_EXECUTING);
        wr(m, 80, runloop.quasar_CFRunLoopGetMain());
        wr(m, 104, 1);
        unsafe { atomic_store::<u64>(&mut MAIN, m, release); }
    }
    sunlock();
    return m;
}
bool is_main(u64 t) { return t == main_thread(); }

extern "C" u64 quasar_NSThread_currentThread(u64 c, u64 cmd) { return current(); }
extern "C" u64 quasar_NSThread_mainThread(u64 c, u64 cmd) { return main_thread(); }
extern "C" u8 quasar_NSThread_classIsMainThread(u64 c, u64 cmd) { return threads.quasar_pthread_main_np() != 0 ? 1 : 0; }
extern "C" u8 quasar_NSThread_isMainThread(u64 t, u64 cmd) { return is_main(t) ? 1 : 0; }
extern "C" u8 quasar_NSThread_isMultiThreaded(u64 c, u64 cmd) {
    unsafe { return atomic_load::<u64>(&mut MULTI, seq_cst) != 0 ? 1 : 0; }
}

extern "C" u64 quasar_NSThread_init(u64 t, u64 cmd) {
    wrf(t, 88, 0.5);
    wr(t, 96, bitcast::<u64>(QOS_DEFAULT));
    return t;
}
extern "C" u64 quasar_NSThread_initWithTarget(u64 t, u64 cmd, u64 target, u64 sel, u64 arg) {
    if (target == 0 || sel == 0) {
        fbase.release(t);
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSThread initWithTarget:selector:object:]: nil target or selector");
    }
    t = quasar_NSThread_init(t, cmd);
    wr(t, 8, arc.quasar_objc_retain(target));
    wr(t, 16, sel);
    if (arg != 0) wr(t, 24, arc.quasar_objc_retain(arg));
    return t;
}
extern "C" u64 quasar_NSThread_initWithBlock(u64 t, u64 cmd, u64 b) {
    if (b == 0) {
        fbase.release(t);
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSThread initWithBlock:]: nil block");
    }
    t = quasar_NSThread_init(t, cmd);
    wr(t, 32, blocks.quasar_Block_copy(b));
    return t;
}
extern "C" void quasar_NSThread_dealloc(u64 t, u64 cmd) {
    if (rd(t, 8) != 0) arc.quasar_objc_release(rd(t, 8));
    if (rd(t, 24) != 0) arc.quasar_objc_release(rd(t, 24));
    if (rd(t, 32) != 0) blocks.quasar_Block_release(rd(t, 32));
    if (rd(t, 40) != 0) object.release(rd(t, 40));
    if (rd(t, 64) != 0) object.release(rd(t, 64));
    nsobject.dispose(t);
}
// The main thread's object is kept.
extern "C" u64 quasar_NSThread_retain(u64 t, u64 cmd) {
    if (rd(t, 104) != 0) return t;
    return nsobject.retain(t);
}
extern "C" void quasar_NSThread_release(u64 t, u64 cmd) {
    if (rd(t, 104) != 0) return;
    nsobject.release(t);
}

// The thread's body: the target's selector or the block.
extern "C" void quasar_NSThread_main(u64 t, u64 cmd) {
    if (rd(t, 32) != 0) {
        u64 b = rd(t, 32);
        u64 r = base.call1(base.load64(b + 16), b);
    } else if (rd(t, 8) != 0) {
        u64 r = dispatch.send1(rd(t, 8), rd(t, 16), rd(t, 24));
    }
}

// Runs on the new thread: t is retained for it.
extern "C" u64 quasar_fnd_thread_start(u64 t) {
    unsafe { CURRENT = t; }
    slock();
    wr(t, 112, 1);
    wr(t, 80, runloop.quasar_CFRunLoopGetCurrent());
    wr(t, 48, S_EXECUTING);
    sunlock();
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    u64 r = dispatch.send0(t, fbase.sel("main"));
    arc.quasar_objc_autoreleasePoolPop(pool);
    finish(t);
    return 0;
}
// The thread ends: NSThreadWillExitNotification, then finished.
void finish(u64 t) {
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    fnotify.post_name(will_exit_name(), t, 0);
    arc.quasar_objc_autoreleasePoolPop(pool);
    slock();
    wr(t, 48, S_FINISHED);
    wr(t, 80, 0);
    sunlock();
    unsafe { CURRENT = 0; }
    arc.quasar_objc_release(t);
}

void start(u64 t, str what) {
    slock();
    bool fresh = rd(t, 48) == S_NEW && rd(t, 104) == 0;
    if (fresh) wr(t, 48, S_EXECUTING);
    sunlock();
    if (!fresh) fbase.raise(fbase.INVALID_ARGUMENT, what);
    // The first thread started: NSWillBecomeMultiThreadedNotification.
    bool first = false;
    unsafe { first = atomic_cas::<u64>(&mut MULTI, 0, 1, seq_cst, seq_cst) == 0; }
    if (first) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        fnotify.post_name(multi_name(), 0, 0);
        arc.quasar_objc_autoreleasePoolPop(pool);
    }
    u64[8] attr = {};
    u64 th = 0;
    c_int r = 0;
    arc.quasar_objc_retain(t);
    unsafe {
        u8* a = ptr_from_addr::<u8>(addr(&attr[0]));
        c_int x = pthread_attr_init(a);
        if (rd(t, 72) != 0) x = pthread_attr_setstacksize(a, usize(rd(t, 72)));
        r = threads.quasar_pthread_create(&mut th, ptr_from_addr::<c_void>(addr(&attr[0])), base.fn_addr(quasar_fnd_thread_start), t);
        x = pthread_attr_destroy(a);
    }
    if (r != 0) {
        slock();
        wr(t, 48, S_NEW);
        sunlock();
        arc.quasar_objc_release(t);
        fbase.raise(fbase.GENERIC, "*** -[NSThread start]: the thread could not be created");
    }
    c_int d = threads.quasar_pthread_detach(th);
}
extern "C" void quasar_NSThread_start(u64 t, u64 cmd) { start(t, "*** -[NSThread start]: attempt to start the thread again"); }
extern "C" void quasar_NSThread_detachSelector(u64 c, u64 cmd, u64 sel, u64 target, u64 arg) {
    if (target == 0 || sel == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSThread detachNewThreadSelector:toTarget:withObject:]: nil target or selector");
    u64 t = quasar_NSThread_initWithTarget(new_thread_object(thread_class()), 0, target, sel, arg);
    start(t, "");
    arc.quasar_objc_release(t);
}
extern "C" void quasar_NSThread_detachBlock(u64 c, u64 cmd, u64 b) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSThread detachNewThreadWithBlock:]: nil block");
    u64 t = quasar_NSThread_initWithBlock(new_thread_object(thread_class()), 0, b);
    start(t, "");
    arc.quasar_objc_release(t);
}
// Ends the current thread (not the main thread's process): the thread
// is finished as if its main had returned.
extern "C" void quasar_NSThread_exit(u64 c, u64 cmd) {
    u64 t = current();
    if (is_main(t)) {
        threads.quasar_pthread_exit(0);
        return;
    }
    // A thread NSThread started: finished, its reference dropped.
    slock();
    bool ours = rd(t, 112) != 0 && rd(t, 48) == S_EXECUTING;
    sunlock();
    if (ours) finish(t);
    threads.quasar_pthread_exit(0);
}

extern "C" void quasar_NSThread_sleepForTimeInterval(u64 c, u64 cmd, f64 s) { sleep_seconds(s); }
extern "C" void quasar_NSThread_sleepUntilDate(u64 c, u64 cmd, u64 d) {
    if (d == 0) return;
    sleep_seconds(date.time(d) - object.quasar_CFAbsoluteTimeGetCurrent());
}
extern "C" u8 quasar_NSThread_isExecuting(u64 t, u64 cmd) {
    slock();
    bool r = rd(t, 48) == S_EXECUTING;
    sunlock();
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSThread_isFinished(u64 t, u64 cmd) {
    slock();
    bool r = rd(t, 48) == S_FINISHED;
    sunlock();
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSThread_isCancelled(u64 t, u64 cmd) {
    unsafe { return atomic_load::<u64>(ptr_from_addr::<u64>(usize(t + 56)), seq_cst) != 0 ? 1 : 0; }
}
extern "C" void quasar_NSThread_cancel(u64 t, u64 cmd) {
    unsafe { atomic_store::<u64>(ptr_from_addr::<u64>(usize(t + 56)), 1, seq_cst); }
}
extern "C" u64 quasar_NSThread_name(u64 t, u64 cmd) {
    slock();
    u64 n = rd(t, 40);
    if (n != 0) object.retain(n);
    sunlock();
    return n == 0 ? 0 : fbase.ar(n);
}
extern "C" void quasar_NSThread_setName(u64 t, u64 cmd, u64 n) {
    u64 copy = n == 0 ? 0 : string.quasar_CFStringCreateCopy(0, n);
    slock();
    u64 old = rd(t, 40);
    wr(t, 40, copy);
    sunlock();
    if (old != 0) object.release(old);
}
public extern "C" u64 quasar_NSThread_threadDictionary(u64 t, u64 cmd) {
    slock();
    if (rd(t, 64) == 0) wr(t, 64, dictionary.make_of(base.TYPE_DICTIONARY, object.key_callbacks(), object.value_callbacks(), true));
    u64 d = rd(t, 64);
    sunlock();
    return d;
}
extern "C" u64 quasar_NSThread_stackSize(u64 t, u64 cmd) {
    u64 s = rd(t, 72);
    return s != 0 ? s : threads.DEFAULT_STACK;
}
// Rounded up to pages, at least 16 KB, as for pthread_attr_setstacksize.
extern "C" void quasar_NSThread_setStackSize(u64 t, u64 cmd, u64 s) {
    if (s == 0) return;
    if (s < 16384) s = 16384;
    if (s > 4294967296) s = 4294967296;
    wr(t, 72, (s + 4095) & ~(u64(4095)));
}
extern "C" f64 quasar_NSThread_threadPriority(u64 t, u64 cmd) { return rdf(t, 88); }
extern "C" void quasar_NSThread_setThreadPriority(u64 t, u64 cmd, f64 p) {
    if (p < 0.0) p = 0.0;
    if (p > 1.0) p = 1.0;
    wrf(t, 88, p);
}
extern "C" f64 quasar_NSThread_classThreadPriority(u64 c, u64 cmd) { return rdf(current(), 88); }
extern "C" u8 quasar_NSThread_classSetThreadPriority(u64 c, u64 cmd, f64 p) {
    quasar_NSThread_setThreadPriority(current(), 0, p);
    return 1;
}
extern "C" i64 quasar_NSThread_qualityOfService(u64 t, u64 cmd) { return bitcast::<i64>(rd(t, 96)); }
extern "C" void quasar_NSThread_setQualityOfService(u64 t, u64 cmd, i64 q) { wr(t, 96, bitcast::<u64>(q)); }
// The run loop of thread t (0 when it is not running).
public u64 loop_of(u64 t) {
    slock();
    u64 rl = rd(t, 80);
    sunlock();
    return rl;
}

// The notification names.
static u64 N_MULTI = 0;
static u64 N_EXIT = 0;
u64 multi_name() { unsafe { return N_MULTI; } }
u64 will_exit_name() { unsafe { return N_EXIT; } }

// ---- locks ----------------------------------------------------------------------------------
//
// NSLock and NSRecursiveLock: +8 the mutex, +16 the name. NSCondition:
// +8 the mutex, +16 the name, +24 the condition variable.
// NSConditionLock: +8, +16, +24 as NSCondition, +32 the condition, +40
// locked (its mutex is held only while the state changes).

constexpr u32 LOCK_SIZE = 24;
constexpr u32 COND_SIZE = 32;
constexpr u32 CLOCK_SIZE = 48;

void lock_warn(u64 o, str what) {
    log.warn("*** -[{} {}]: {} (<{}: 0x{:x}>); break on _NSLockError() to debug", fbase.class_name(o), what, what == "unlock" ? "unlocked when not locked" : "deadlock", fbase.class_name(o), o);
}
extern "C" u64 quasar_NSLock_init(u64 o, u64 cmd) {
    wr(o, 8, new_mutex(MUTEX_ERRORCHECK));
    return o;
}
extern "C" u64 quasar_NSRecursiveLock_init(u64 o, u64 cmd) {
    wr(o, 8, new_mutex(MUTEX_RECURSIVE));
    return o;
}
extern "C" u64 quasar_NSCondition_init(u64 o, u64 cmd) {
    wr(o, 8, new_mutex(MUTEX_ERRORCHECK));
    wr(o, 24, new_cond());
    return o;
}
extern "C" void quasar_NSLock_dealloc(u64 o, u64 cmd) {
    free_mutex(rd(o, 8));
    if (rd(o, 16) != 0) object.release(rd(o, 16));
    nsobject.dispose(o);
}
extern "C" void quasar_NSCondition_dealloc(u64 o, u64 cmd) {
    free_cond(rd(o, 24));
    quasar_NSLock_dealloc(o, cmd);
}
// An errorcheck mutex reports a relock by its owner: Apple's NSLock
// logs it and then waits for ever (a deadlock), as this does.
extern "C" void quasar_NSLock_lock(u64 o, u64 cmd) {
    if (mlock(rd(o, 8)) == E_DEADLK) {
        lock_warn(o, "lock");
        while (true) sleep_seconds(3600.0);
    }
}
extern "C" void quasar_NSLock_unlock(u64 o, u64 cmd) {
    if (munlock(rd(o, 8)) == E_PERM) lock_warn(o, "unlock");
}
extern "C" u8 quasar_NSLock_tryLock(u64 o, u64 cmd) { return mtry(rd(o, 8)) == 0 ? 1 : 0; }
extern "C" u8 quasar_NSLock_lockBeforeDate(u64 o, u64 cmd, u64 d) { return mlock_until(rd(o, 8), when(d)) ? 1 : 0; }
extern "C" u64 quasar_NSLock_name(u64 o, u64 cmd) { return rd(o, 16); }
extern "C" void quasar_NSLock_setName(u64 o, u64 cmd, u64 n) {
    u64 old = rd(o, 16);
    wr(o, 16, n == 0 ? 0 : string.quasar_CFStringCreateCopy(0, n));
    if (old != 0) object.release(old);
}
extern "C" void quasar_NSCondition_wait(u64 o, u64 cmd) { cwait(rd(o, 24), rd(o, 8)); }
extern "C" u8 quasar_NSCondition_waitUntilDate(u64 o, u64 cmd, u64 d) { return cwait_until(rd(o, 24), rd(o, 8), when(d)) ? 1 : 0; }
extern "C" void quasar_NSCondition_signal(u64 o, u64 cmd) { csignal(rd(o, 24)); }
extern "C" void quasar_NSCondition_broadcast(u64 o, u64 cmd) { cbroadcast(rd(o, 24)); }

// NSConditionLock: a lock that can be taken when its condition is a
// value; the state is guarded by an inner mutex and condition variable.
extern "C" u64 quasar_NSConditionLock_initWithCondition(u64 o, u64 cmd, i64 c) {
    wr(o, 8, new_mutex(0));
    wr(o, 24, new_cond());
    wr(o, 32, bitcast::<u64>(c));
    return o;
}
extern "C" u64 quasar_NSConditionLock_init(u64 o, u64 cmd) { return quasar_NSConditionLock_initWithCondition(o, cmd, 0); }
extern "C" i64 quasar_NSConditionLock_condition(u64 o, u64 cmd) {
    c_int r = mlock(rd(o, 8));
    i64 c = bitcast::<i64>(rd(o, 32));
    r = munlock(rd(o, 8));
    return c;
}
// Takes the lock when (any or the condition c) before t; whether it did.
bool cl_take(u64 o, bool any, i64 c, f64 t, bool forever) {
    c_int r = mlock(rd(o, 8));
    bool ok = true;
    while (rd(o, 40) != 0 || (!any && bitcast::<i64>(rd(o, 32)) != c)) {
        if (forever) {
            cwait(rd(o, 24), rd(o, 8));
        } else if (!cwait_until(rd(o, 24), rd(o, 8), t)) {
            ok = rd(o, 40) == 0 && (any || bitcast::<i64>(rd(o, 32)) == c);
            break;
        }
    }
    if (ok) wr(o, 40, 1);
    r = munlock(rd(o, 8));
    return ok;
}
void cl_give(u64 o, bool set, i64 c) {
    c_int r = mlock(rd(o, 8));
    bool held = rd(o, 40) != 0;
    if (held) {
        wr(o, 40, 0);
        if (set) wr(o, 32, bitcast::<u64>(c));
        cbroadcast(rd(o, 24));
    }
    r = munlock(rd(o, 8));
    if (!held) lock_warn(o, "unlock");
}
extern "C" void quasar_NSConditionLock_lock(u64 o, u64 cmd) { bool r = cl_take(o, true, 0, 0.0, true); }
extern "C" void quasar_NSConditionLock_lockWhenCondition(u64 o, u64 cmd, i64 c) { bool r = cl_take(o, false, c, 0.0, true); }
extern "C" u8 quasar_NSConditionLock_tryLock(u64 o, u64 cmd) { return cl_take(o, true, 0, 0.0, false) ? 1 : 0; }
extern "C" u8 quasar_NSConditionLock_tryLockWhenCondition(u64 o, u64 cmd, i64 c) { return cl_take(o, false, c, 0.0, false) ? 1 : 0; }
extern "C" u8 quasar_NSConditionLock_lockBeforeDate(u64 o, u64 cmd, u64 d) { return cl_take(o, true, 0, when(d), false) ? 1 : 0; }
extern "C" u8 quasar_NSConditionLock_lockWhenConditionBeforeDate(u64 o, u64 cmd, i64 c, u64 d) { return cl_take(o, false, c, when(d), false) ? 1 : 0; }
extern "C" void quasar_NSConditionLock_unlock(u64 o, u64 cmd) { cl_give(o, false, 0); }
extern "C" void quasar_NSConditionLock_unlockWithCondition(u64 o, u64 cmd, i64 c) { cl_give(o, true, c); }

// ---- performSelector ------------------------------------------------------------------------
//
// A perform request (64 bytes, malloc'd): +0 target (retained), +8
// selector, +16 argument (retained), +24 timer (afterDelay), +32 done
// flag, +40 waiter (a mutex and condition, or 0), +48 the run loop it
// runs in, +56 next (the pending list of afterDelay requests).

static u64 PENDING = 0;
static u64 PENDING_LOCK = 0;
u64 plock_m() { unsafe { return PENDING_LOCK; } }

u64 request(u64 target, u64 sel, u64 arg) {
    u64 q = base.mem_zalloc(64);
    wr(q, 0, arc.quasar_objc_retain(target));
    wr(q, 8, sel);
    if (arg != 0) wr(q, 16, arc.quasar_objc_retain(arg));
    return q;
}
void drop_request(u64 q) {
    arc.quasar_objc_release(rd(q, 0));
    if (rd(q, 16) != 0) arc.quasar_objc_release(rd(q, 16));
    base.mem_free(q);
}
void perform(u64 q) {
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    u64 r = dispatch.send1(rd(q, 0), rd(q, 8), rd(q, 16));
    arc.quasar_objc_autoreleasePoolPop(pool);
}

// Modes from an NSArray (or the default mode when nil or empty): a
// retained CFArray of mode strings.
u64 modes_of(u64 modes, str what) {
    if (modes == 0) {
        u64 a = array.make(object.array_callbacks(), true);
        array.append(a, runloop.default_mode());
        return a;
    }
    if (base.type_of(modes) != base.TYPE_ARRAY) fbase.raise(fbase.INVALID_ARGUMENT, what);
    u64 a = array.make(object.array_callbacks(), true);
    for (i64 i = 0; i < array.count(modes); i++) {
        u64 m = array.value(modes, i);
        if (m != 0 && string.is_string(m)) array.append(a, m);
    }
    return a;
}

// afterDelay: a one-shot timer in the current run loop's modes.
extern "C" void quasar_fnd_perform_timer(u64 t, u64 q) {
    // Off the pending list, then performed.
    c_int r = mlock(plock_m());
    bool found = unlink_pending(q);
    r = munlock(plock_m());
    if (!found) return;
    perform(q);
    drop_request(q);
}
bool unlink_pending(u64 q) {
    u64 prev = 0;
    u64 n = 0;
    unsafe { n = PENDING; }
    while (n != 0) {
        if (n == q) {
            if (prev == 0) { unsafe { PENDING = rd(n, 56); } } else { wr(prev, 56, rd(n, 56)); }
            return true;
        }
        prev = n;
        n = rd(n, 56);
    }
    return false;
}
void after_delay(u64 o, u64 sel, u64 arg, f64 delay, u64 modes) {
    if (sel == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSObject performSelector:withObject:afterDelay:]: nil selector");
    u64 list = modes_of(modes, "*** -[NSObject performSelector:withObject:afterDelay:inModes:]: modes is not an array");
    u64 q = request(o, sel, arg);
    u64 rl = runloop.quasar_CFRunLoopGetCurrent();
    wr(q, 48, rl);
    if (!(delay > 0.0)) delay = 0.0;
    u64[5] ctx = {0, q, 0, 0, 0};
    u64 t = 0;
    unsafe { t = runloop.quasar_CFRunLoopTimerCreate(0, object.quasar_CFAbsoluteTimeGetCurrent() + delay, 0.0, 0, 0, base.fn_addr(quasar_fnd_perform_timer), u64(addr(&ctx[0]))); }
    wr(q, 24, t);
    c_int r = mlock(plock_m());
    unsafe {
        wr(q, 56, PENDING);
        PENDING = q;
    }
    r = munlock(plock_m());
    for (i64 i = 0; i < array.count(list); i++) runloop.quasar_CFRunLoopAddTimer(rl, t, array.value(list, i));
    object.release(t);
    object.release(list);
}
extern "C" void quasar_NSObject_performAfterDelay(u64 o, u64 cmd, u64 sel, u64 arg, f64 delay) { after_delay(o, sel, arg, delay, 0); }
extern "C" void quasar_NSObject_performAfterDelayModes(u64 o, u64 cmd, u64 sel, u64 arg, f64 delay, u64 modes) { after_delay(o, sel, arg, delay, modes); }
// Cancels the afterDelay requests of the current run loop for target
// (all, or with sel and an equal argument).
void cancel(u64 target, bool all, u64 sel, u64 arg) {
    u64 rl = runloop.quasar_CFRunLoopGetCurrent();
    u64 gone = 0;
    c_int r = mlock(plock_m());
    u64 n = 0;
    unsafe { n = PENDING; }
    while (n != 0) {
        u64 next = rd(n, 56);
        bool match = rd(n, 0) == target && rd(n, 48) == rl;
        if (match && !all) {
            match = rd(n, 8) == sel && same(rd(n, 16), arg);
        }
        if (match) {
            bool found = unlink_pending(n);
            wr(n, 56, gone);
            gone = n;
        }
        n = next;
    }
    r = munlock(plock_m());
    while (gone != 0) {
        u64 next = rd(gone, 56);
        runloop.quasar_CFRunLoopTimerInvalidate(rd(gone, 24));
        drop_request(gone);
        gone = next;
    }
}
// Arguments compared as cancelPreviousPerformRequests does: isEqual:.
bool same(u64 a, u64 b) {
    if (a == b) return true;
    if (a == 0 || b == 0) return false;
    return (dispatch.send1(a, fbase.sel("isEqual:"), b) & 0xff) != 0;
}
extern "C" void quasar_NSObject_cancelPreviousTarget(u64 c, u64 cmd, u64 target) { cancel(target, true, 0, 0); }
extern "C" void quasar_NSObject_cancelPreviousTargetSelector(u64 c, u64 cmd, u64 target, u64 sel, u64 arg) { cancel(target, false, sel, arg); }

// On a thread's run loop: queued as a function in its modes; waitUntilDone
// waits on the request's waiter.
extern "C" void quasar_fnd_perform_queued(u64 q) {
    perform(q);
    u64 w = rd(q, 40);
    if (w == 0) {
        drop_request(q);
        return;
    }
    c_int r = mlock(rd(w, 0));
    wr(q, 32, 1);
    cbroadcast(rd(w, 8));
    r = munlock(rd(w, 0));
}
void on_thread(u64 o, u64 sel, u64 thread, u64 arg, bool wait, u64 modes, str what) {
    if (sel == 0) fbase.raise(fbase.INVALID_ARGUMENT, what);
    if (thread == 0) fbase.raise(fbase.INVALID_ARGUMENT, what);
    u64 here = current();
    if (wait && thread == here) {
        u64 q = request(o, sel, arg);
        perform(q);
        drop_request(q);
        return;
    }
    u64 rl = thread == main_thread() ? runloop.quasar_CFRunLoopGetMain() : loop_of(thread);
    if (rl == 0) {
        log.warn("{}: the thread is not running; not performed", what);
        return;
    }
    u64 list = modes_of(modes, what);
    u64 q = request(o, sel, arg);
    u64 w = 0;
    if (wait) {
        w = base.mem_zalloc(16);
        wr(w, 0, new_mutex(0));
        wr(w, 8, new_cond());
        wr(q, 40, w);
    }
    runloop.perform_fn(rl, list, base.fn_addr(quasar_fnd_perform_queued), q);
    object.release(list);
    if (!wait) return;
    c_int r = mlock(rd(w, 0));
    while (rd(q, 32) == 0) cwait(rd(w, 8), rd(w, 0));
    r = munlock(rd(w, 0));
    free_cond(rd(w, 8));
    free_mutex(rd(w, 0));
    base.mem_free(w);
    drop_request(q);
}
extern "C" void quasar_NSObject_performOnMain(u64 o, u64 cmd, u64 sel, u64 arg, u8 wait) {
    on_thread(o, sel, main_thread(), arg, wait != 0, common_list(), "*** -[NSObject performSelectorOnMainThread:withObject:waitUntilDone:]");
}
extern "C" void quasar_NSObject_performOnMainModes(u64 o, u64 cmd, u64 sel, u64 arg, u8 wait, u64 modes) {
    on_thread(o, sel, main_thread(), arg, wait != 0, modes, "*** -[NSObject performSelectorOnMainThread:withObject:waitUntilDone:modes:]");
}
extern "C" void quasar_NSObject_performOnThread(u64 o, u64 cmd, u64 sel, u64 t, u64 arg, u8 wait) {
    on_thread(o, sel, t, arg, wait != 0, common_list(), "*** -[NSObject performSelector:onThread:withObject:waitUntilDone:]");
}
extern "C" void quasar_NSObject_performOnThreadModes(u64 o, u64 cmd, u64 sel, u64 t, u64 arg, u8 wait, u64 modes) {
    on_thread(o, sel, t, arg, wait != 0, modes, "*** -[NSObject performSelector:onThread:withObject:waitUntilDone:modes:]");
}
extern "C" void quasar_NSObject_performInBackground(u64 o, u64 cmd, u64 sel, u64 arg) {
    if (sel == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSObject performSelectorInBackground:withObject:]: nil selector");
    quasar_NSThread_detachSelector(0, 0, sel, o, arg);
}
// The common modes, as a one-element array (kept).
static u64 COMMON_LIST = 0;
u64 common_list() {
    unsafe {
        if (atomic_load::<u64>(&mut COMMON_LIST, acquire) != 0) return COMMON_LIST;
    }
    u64 a = array.make(object.array_callbacks(), false);
    array.append(a, runloop.common_modes());
    unsafe {
        if (atomic_cas::<u64>(&mut COMMON_LIST, 0, a, seq_cst, seq_cst) != 0) object.release(a);
        return COMMON_LIST;
    }
}

// ---- exported names -------------------------------------------------------------------------

public constexpr u32 COUNT = 2;
public str<'static> symbol_name(u32 i) {
    return i == 0 ? "_NSWillBecomeMultiThreadedNotification" : "_NSThreadWillExitNotification";
}
public u64 address(u32 i) {
    unsafe { return i == 0 ? u64(addr(&N_MULTI)) : u64(addr(&N_EXIT)); }
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (n == symbol_name(i)) return some(address(i));
    }
    return none;
}

public void install() {
    unsafe {
        STATE_LOCK = new_mutex(0);
        PENDING_LOCK = new_mutex(0);
        N_MULTI = string.from_str("NSWillBecomeMultiThreadedNotification");
        N_EXIT = string.from_str("NSThreadWillExitNotification");
    }
    u64 root = nsobject.class_object();
    u64 t = fbase.define("NSThread", root, 0, THREAD_SIZE);
    unsafe { C_THREAD = t; }
    fbase.set_cls(fbase.NSTHREAD, t);
    fbase.cm(t, "currentThread", "@16@0:8", base.fn_addr(quasar_NSThread_currentThread));
    fbase.cm(t, "mainThread", "@16@0:8", base.fn_addr(quasar_NSThread_mainThread));
    fbase.cm(t, "isMainThread", "c16@0:8", base.fn_addr(quasar_NSThread_classIsMainThread));
    fbase.cm(t, "isMultiThreaded", "c16@0:8", base.fn_addr(quasar_NSThread_isMultiThreaded));
    fbase.cm(t, "detachNewThreadSelector:toTarget:withObject:", "v40@0:8:16@24@32", base.fn_addr(quasar_NSThread_detachSelector));
    fbase.cm(t, "detachNewThreadWithBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSThread_detachBlock));
    fbase.cm(t, "exit", "v16@0:8", base.fn_addr(quasar_NSThread_exit));
    fbase.cm(t, "sleepForTimeInterval:", "v24@0:8d16", base.fn_addr(quasar_NSThread_sleepForTimeInterval));
    fbase.cm(t, "sleepUntilDate:", "v24@0:8@16", base.fn_addr(quasar_NSThread_sleepUntilDate));
    fbase.cm(t, "threadPriority", "d16@0:8", base.fn_addr(quasar_NSThread_classThreadPriority));
    fbase.cm(t, "setThreadPriority:", "c24@0:8d16", base.fn_addr(quasar_NSThread_classSetThreadPriority));
    fbase.im(t, "init", "@16@0:8", base.fn_addr(quasar_NSThread_init));
    fbase.im(t, "initWithTarget:selector:object:", "@40@0:8@16:24@32", base.fn_addr(quasar_NSThread_initWithTarget));
    fbase.im(t, "initWithBlock:", "@24@0:8@?16", base.fn_addr(quasar_NSThread_initWithBlock));
    fbase.im(t, "dealloc", "v16@0:8", base.fn_addr(quasar_NSThread_dealloc));
    fbase.im(t, "retain", "@16@0:8", base.fn_addr(quasar_NSThread_retain));
    fbase.im(t, "release", "v16@0:8", base.fn_addr(quasar_NSThread_release));
    fbase.im(t, "main", "v16@0:8", base.fn_addr(quasar_NSThread_main));
    fbase.im(t, "start", "v16@0:8", base.fn_addr(quasar_NSThread_start));
    fbase.im(t, "isMainThread", "c16@0:8", base.fn_addr(quasar_NSThread_isMainThread));
    fbase.im(t, "isExecuting", "c16@0:8", base.fn_addr(quasar_NSThread_isExecuting));
    fbase.im(t, "isFinished", "c16@0:8", base.fn_addr(quasar_NSThread_isFinished));
    fbase.im(t, "isCancelled", "c16@0:8", base.fn_addr(quasar_NSThread_isCancelled));
    fbase.im(t, "cancel", "v16@0:8", base.fn_addr(quasar_NSThread_cancel));
    fbase.im(t, "name", "@16@0:8", base.fn_addr(quasar_NSThread_name));
    fbase.im(t, "setName:", "v24@0:8@16", base.fn_addr(quasar_NSThread_setName));
    fbase.im(t, "threadDictionary", "@16@0:8", base.fn_addr(quasar_NSThread_threadDictionary));
    fbase.im(t, "stackSize", "Q16@0:8", base.fn_addr(quasar_NSThread_stackSize));
    fbase.im(t, "setStackSize:", "v24@0:8Q16", base.fn_addr(quasar_NSThread_setStackSize));
    fbase.im(t, "threadPriority", "d16@0:8", base.fn_addr(quasar_NSThread_threadPriority));
    fbase.im(t, "setThreadPriority:", "v24@0:8d16", base.fn_addr(quasar_NSThread_setThreadPriority));
    fbase.im(t, "qualityOfService", "q16@0:8", base.fn_addr(quasar_NSThread_qualityOfService));
    fbase.im(t, "setQualityOfService:", "v24@0:8q16", base.fn_addr(quasar_NSThread_setQualityOfService));

    u64 l = fbase.define("NSLock", root, 0, LOCK_SIZE);
    u64 rl = fbase.define("NSRecursiveLock", root, 0, LOCK_SIZE);
    u64 cd = fbase.define("NSCondition", root, 0, COND_SIZE);
    u64 cl = fbase.define("NSConditionLock", root, 0, CLOCK_SIZE);
    fbase.set_cls(fbase.NSLOCK, l);
    fbase.set_cls(fbase.NSRECURSIVELOCK, rl);
    fbase.set_cls(fbase.NSCONDITION, cd);
    fbase.set_cls(fbase.NSCONDITIONLOCK, cl);
    fbase.im(l, "init", "@16@0:8", base.fn_addr(quasar_NSLock_init));
    fbase.im(rl, "init", "@16@0:8", base.fn_addr(quasar_NSRecursiveLock_init));
    fbase.im(cd, "init", "@16@0:8", base.fn_addr(quasar_NSCondition_init));
    fbase.im(cl, "init", "@16@0:8", base.fn_addr(quasar_NSConditionLock_init));
    fbase.im(cl, "initWithCondition:", "@24@0:8q16", base.fn_addr(quasar_NSConditionLock_initWithCondition));
    u64[4] all = {l, rl, cd, cl};
    for (usize i = 0; i < 4; i++) {
        u64 c = all[i];
        fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(c == cd || c == cl ? quasar_NSCondition_dealloc : quasar_NSLock_dealloc));
        fbase.im(c, "name", "@16@0:8", base.fn_addr(quasar_NSLock_name));
        fbase.im(c, "setName:", "v24@0:8@16", base.fn_addr(quasar_NSLock_setName));
    }
    for (usize i = 0; i < 3; i++) {
        u64 c = all[i];
        fbase.im(c, "lock", "v16@0:8", base.fn_addr(quasar_NSLock_lock));
        fbase.im(c, "unlock", "v16@0:8", base.fn_addr(quasar_NSLock_unlock));
    }
    fbase.im(l, "tryLock", "c16@0:8", base.fn_addr(quasar_NSLock_tryLock));
    fbase.im(rl, "tryLock", "c16@0:8", base.fn_addr(quasar_NSLock_tryLock));
    fbase.im(l, "lockBeforeDate:", "c24@0:8@16", base.fn_addr(quasar_NSLock_lockBeforeDate));
    fbase.im(rl, "lockBeforeDate:", "c24@0:8@16", base.fn_addr(quasar_NSLock_lockBeforeDate));
    fbase.im(cd, "wait", "v16@0:8", base.fn_addr(quasar_NSCondition_wait));
    fbase.im(cd, "waitUntilDate:", "c24@0:8@16", base.fn_addr(quasar_NSCondition_waitUntilDate));
    fbase.im(cd, "signal", "v16@0:8", base.fn_addr(quasar_NSCondition_signal));
    fbase.im(cd, "broadcast", "v16@0:8", base.fn_addr(quasar_NSCondition_broadcast));
    fbase.im(cl, "condition", "q16@0:8", base.fn_addr(quasar_NSConditionLock_condition));
    fbase.im(cl, "lock", "v16@0:8", base.fn_addr(quasar_NSConditionLock_lock));
    fbase.im(cl, "unlock", "v16@0:8", base.fn_addr(quasar_NSConditionLock_unlock));
    fbase.im(cl, "tryLock", "c16@0:8", base.fn_addr(quasar_NSConditionLock_tryLock));
    fbase.im(cl, "lockBeforeDate:", "c24@0:8@16", base.fn_addr(quasar_NSConditionLock_lockBeforeDate));
    fbase.im(cl, "lockWhenCondition:", "v24@0:8q16", base.fn_addr(quasar_NSConditionLock_lockWhenCondition));
    fbase.im(cl, "lockWhenCondition:beforeDate:", "c32@0:8q16@24", base.fn_addr(quasar_NSConditionLock_lockWhenConditionBeforeDate));
    fbase.im(cl, "tryLockWhenCondition:", "c24@0:8q16", base.fn_addr(quasar_NSConditionLock_tryLockWhenCondition));
    fbase.im(cl, "unlockWithCondition:", "v24@0:8q16", base.fn_addr(quasar_NSConditionLock_unlockWithCondition));

    fbase.im(root, "performSelector:withObject:afterDelay:", "v40@0:8:16@24d32", base.fn_addr(quasar_NSObject_performAfterDelay));
    fbase.im(root, "performSelector:withObject:afterDelay:inModes:", "v48@0:8:16@24d32@40", base.fn_addr(quasar_NSObject_performAfterDelayModes));
    fbase.cm(root, "cancelPreviousPerformRequestsWithTarget:", "v24@0:8@16", base.fn_addr(quasar_NSObject_cancelPreviousTarget));
    fbase.cm(root, "cancelPreviousPerformRequestsWithTarget:selector:object:", "v40@0:8@16:24@32", base.fn_addr(quasar_NSObject_cancelPreviousTargetSelector));
    fbase.im(root, "performSelectorOnMainThread:withObject:waitUntilDone:", "v36@0:8:16@24c32", base.fn_addr(quasar_NSObject_performOnMain));
    fbase.im(root, "performSelectorOnMainThread:withObject:waitUntilDone:modes:", "v44@0:8:16@24c32@36", base.fn_addr(quasar_NSObject_performOnMainModes));
    fbase.im(root, "performSelector:onThread:withObject:waitUntilDone:", "v44@0:8:16@24@32c40", base.fn_addr(quasar_NSObject_performOnThread));
    fbase.im(root, "performSelector:onThread:withObject:waitUntilDone:modes:", "v52@0:8:16@24@32c40@44", base.fn_addr(quasar_NSObject_performOnThreadModes));
    fbase.im(root, "performSelectorInBackground:withObject:", "v32@0:8:16@24", base.fn_addr(quasar_NSObject_performInBackground));
}
