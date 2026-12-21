// emulator.objc.foperation: NSOperation, NSBlockOperation and
// NSOperationQueue (docs/FOUNDATION.md F5d), from Apple's documentation,
// over the dispatch queues of objc/gcd.nc.
//
// One lock (a glibc mutex) and one condition variable guard every
// operation's state and every queue; they are never held while an
// operation, a completion block or a release runs. A queue runs an
// operation that is ready (its dependencies finished, or itself
// cancelled), highest queue priority first and then in the order added,
// when fewer than its maximum are running and it is not suspended: it
// sends the operation start on a global dispatch queue (the main queue:
// the main dispatch queue, so on the main thread from its run loop).
// When an operation finishes every queue looks again, as dependents may
// be ready. A queue with operations is kept alive until they finish.
//
// Operations whose work is their main (or an overridden start that
// returns when done) are supported. Asynchronous operations (isAsynchronous
// YES, finishing later through key-value observing) need KVO (F6) and
// are planned; so are addBarrierBlock: and progress.
@mode(controlled) module emulator.objc.foperation;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.gcd;
import emulator.objc.nsobject;
import emulator.runtime.threads;

extern "C" {
    c_int pthread_mutex_init(u8* m, const u8* attr);
    c_int pthread_mutex_lock(u8* m);
    c_int pthread_mutex_unlock(u8* m);
    c_int pthread_cond_init(u8* c, const u8* attr);
    c_int pthread_cond_wait(u8* c, u8* m);
    c_int pthread_cond_broadcast(u8* c);
}

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

static u64 LOCK = 0;
static u64 COND = 0;
void lock() { unsafe { c_int r = pthread_mutex_lock(ptr_from_addr::<u8>(usize(LOCK))); } }
void unlock() { unsafe { c_int r = pthread_mutex_unlock(ptr_from_addr::<u8>(usize(LOCK))); } }
void wait() { unsafe { c_int r = pthread_cond_wait(ptr_from_addr::<u8>(usize(COND)), ptr_from_addr::<u8>(usize(LOCK))); } }
void changed() { unsafe { c_int r = pthread_cond_broadcast(ptr_from_addr::<u8>(usize(COND))); } }

// ---- NSOperation ----------------------------------------------------------------------------
//
// +8 state (0 new, 1 queued to run, 2 executing, 3 finished), +16
// cancelled, +24 dependencies (a CFMutableArray, retained elements), +32
// completion block (copied), +40 queue priority, +48 name (a copy), +56
// quality of service, +64 the queue holding it (not retained, or 0), +72
// execution blocks (NSBlockOperation: a malloc'd list: count, then the
// copied blocks), +80 a native function and +88 its argument (the
// notification center's queue form).

public constexpr u32 OP_SIZE = 96;
constexpr u64 ST_NEW = 0;
constexpr u64 ST_QUEUED = 1;
constexpr u64 ST_EXECUTING = 2;
constexpr u64 ST_FINISHED = 3;
constexpr i64 QOS_DEFAULT = -1;

static u64 C_OP = 0;
static u64 C_BLOCK_OP = 0;
static u64 C_QUEUE = 0;
@thread_local static u64 CURRENT_QUEUE = 0;

u64 op_class() { unsafe { return C_OP; } }
u64 block_op_class() { unsafe { return C_BLOCK_OP; } }

extern "C" u64 quasar_NSOperation_init(u64 o, u64 cmd) {
    wr(o, 56, bitcast::<u64>(QOS_DEFAULT));
    wr(o, 24, array.make(object.array_callbacks(), true));
    return o;
}
extern "C" void quasar_NSOperation_dealloc(u64 o, u64 cmd) {
    if (rd(o, 24) != 0) object.release(rd(o, 24));
    if (rd(o, 32) != 0) blocks.quasar_Block_release(rd(o, 32));
    if (rd(o, 48) != 0) object.release(rd(o, 48));
    u64 l = rd(o, 72);
    if (l != 0) {
        for (u64 i = 0; i < base.load64(l); i++) blocks.quasar_Block_release(base.load64(l + 8 + i * 8));
        base.mem_free(l);
    }
    nsobject.dispose(o);
}
// The dependencies array, made on first use (a subclass's init may not
// call NSOperation's).
u64 deps(u64 o) {
    if (rd(o, 24) == 0) wr(o, 24, array.make(object.array_callbacks(), true));
    return rd(o, 24);
}
// Whether o's dependencies have finished (the lock held).
bool deps_done(u64 o) {
    u64 d = deps(o);
    for (i64 i = 0; i < array.count(d); i++) {
        if (rd(array.value(d, i), 8) != ST_FINISHED) return false;
    }
    return true;
}
bool ready_locked(u64 o) { return rd(o, 16) != 0 || deps_done(o); }

extern "C" u8 quasar_NSOperation_isReady(u64 o, u64 cmd) {
    lock();
    bool r = ready_locked(o);
    unlock();
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSOperation_isExecuting(u64 o, u64 cmd) {
    lock();
    bool r = rd(o, 8) == ST_EXECUTING;
    unlock();
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSOperation_isFinished(u64 o, u64 cmd) {
    lock();
    bool r = rd(o, 8) == ST_FINISHED;
    unlock();
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSOperation_isCancelled(u64 o, u64 cmd) {
    lock();
    bool r = rd(o, 16) != 0;
    unlock();
    return r ? 1 : 0;
}
extern "C" u8 quasar_NSOperation_no(u64 o, u64 cmd) { return 0; }
// Cancelling makes an operation ready: a queue then starts it, and start
// finishes it without running main.
extern "C" void quasar_NSOperation_cancel(u64 o, u64 cmd) {
    lock();
    bool was = rd(o, 16) != 0;
    wr(o, 16, 1);
    unlock();
    if (!was) pump_all();
}

// The work: NSOperation's main does nothing; NSBlockOperation's runs its
// blocks in the order added (on this thread).
extern "C" void quasar_NSOperation_main(u64 o, u64 cmd) {
    if (rd(o, 80) != 0) u64 r = base.call1(rd(o, 80), rd(o, 88));
}
extern "C" void quasar_NSBlockOperation_main(u64 o, u64 cmd) {
    u64 l = rd(o, 72);
    if (l == 0) return;
    for (u64 i = 0; i < base.load64(l); i++) {
        u64 b = base.load64(l + 8 + i * 8);
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 r = base.call1(base.load64(b + 16), b);
        arc.quasar_objc_autoreleasePoolPop(pool);
    }
}

// start: refused when o is not ready, already executing or finished;
// a cancelled operation finishes without running main.
extern "C" void quasar_NSOperation_start(u64 o, u64 cmd) {
    lock();
    u64 st = rd(o, 8);
    bool cancelled = rd(o, 16) != 0;
    bool ready = ready_locked(o);
    bool ok = (st == ST_NEW || st == ST_QUEUED) && ready;
    if (ok) wr(o, 8, cancelled ? ST_FINISHED : ST_EXECUTING);
    unlock();
    if (!ok) {
        if (st == ST_EXECUTING || st == ST_FINISHED) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperation start]: receiver is already executing or finished");
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperation start]: receiver is not yet ready to execute");
    }
    if (!cancelled) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 r = dispatch.send0(o, fbase.sel("main"));
        arc.quasar_objc_autoreleasePoolPop(pool);
        lock();
        wr(o, 8, ST_FINISHED);
        unlock();
    }
    finished(o);
}
// After o finished: its completion block (once), waiters woken, queues
// looked at again.
void finished(u64 o) {
    lock();
    u64 b = rd(o, 32);
    wr(o, 32, 0);
    changed();
    unlock();
    if (b != 0) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 r = base.call1(base.load64(b + 16), b);
        arc.quasar_objc_autoreleasePoolPop(pool);
        blocks.quasar_Block_release(b);
    }
    pump_all();
}

extern "C" void quasar_NSOperation_waitUntilFinished(u64 o, u64 cmd) {
    lock();
    while (rd(o, 8) != ST_FINISHED) wait();
    unlock();
}
extern "C" void quasar_NSOperation_addDependency(u64 o, u64 cmd, u64 d) {
    if (d == 0 || !fbase.kind_of(d, op_class())) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperation addDependency:]: not an operation");
    if (d == o) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperation addDependency:]: an operation cannot depend on itself");
    lock();
    bool late = rd(o, 8) >= ST_EXECUTING;
    u64 a = deps(o);
    bool have = false;
    for (i64 i = 0; i < array.count(a); i++) have = have || array.value(a, i) == d;
    if (!late && !have) array.append(a, d);
    unlock();
    if (late) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperation addDependency:]: the receiver is executing or finished");
}
extern "C" void quasar_NSOperation_removeDependency(u64 o, u64 cmd, u64 d) {
    lock();
    u64 a = deps(o);
    u64 gone = 0;
    for (i64 i = 0; i < array.count(a); i++) {
        if (array.value(a, i) == d) {
            gone = arc.quasar_objc_retain(d);
            array.quasar_CFArrayRemoveValueAtIndex(a, i);
            break;
        }
    }
    unlock();
    if (gone != 0) arc.quasar_objc_release(gone);
    pump_all();
}
extern "C" u64 quasar_NSOperation_dependencies(u64 o, u64 cmd) {
    lock();
    u64 c = array.quasar_CFArrayCreateCopy(0, deps(o));
    unlock();
    return fbase.ar(c);
}
extern "C" u64 quasar_NSOperation_completionBlock(u64 o, u64 cmd) { return rd(o, 32); }
extern "C" void quasar_NSOperation_setCompletionBlock(u64 o, u64 cmd, u64 b) {
    u64 n = b == 0 ? 0 : blocks.quasar_Block_copy(b);
    lock();
    u64 old = rd(o, 32);
    wr(o, 32, n);
    unlock();
    if (old != 0) blocks.quasar_Block_release(old);
}
// The five documented priorities; other values go to the nearest.
extern "C" i64 quasar_NSOperation_queuePriority(u64 o, u64 cmd) { return bitcast::<i64>(rd(o, 40)); }
extern "C" void quasar_NSOperation_setQueuePriority(u64 o, u64 cmd, i64 p) {
    i64 v = p <= -6 ? -8 : p <= -2 ? -4 : p < 2 ? 0 : p < 6 ? 4 : 8;
    lock();
    wr(o, 40, bitcast::<u64>(v));
    unlock();
}
extern "C" u64 quasar_NSOperation_name(u64 o, u64 cmd) { return rd(o, 48); }
extern "C" void quasar_NSOperation_setName(u64 o, u64 cmd, u64 n) {
    u64 old = rd(o, 48);
    wr(o, 48, n == 0 ? 0 : string.quasar_CFStringCreateCopy(0, n));
    if (old != 0) object.release(old);
}
extern "C" i64 quasar_NSOperation_qualityOfService(u64 o, u64 cmd) { return bitcast::<i64>(rd(o, 56)); }
extern "C" void quasar_NSOperation_setQualityOfService(u64 o, u64 cmd, i64 q) { wr(o, 56, bitcast::<u64>(q)); }

// ---- NSBlockOperation -----------------------------------------------------------------------

void add_block(u64 o, u64 b) {
    u64 l = rd(o, 72);
    u64 n = l == 0 ? 0 : base.load64(l);
    l = l == 0 ? base.mem_alloc(usize(16)) : base.mem_grow(l, usize(16 + n * 8));
    base.store64(l + 8 + n * 8, blocks.quasar_Block_copy(b));
    base.store64(l, n + 1);
    wr(o, 72, l);
}
extern "C" u64 quasar_NSBlockOperation_withBlock(u64 c, u64 cmd, u64 b) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSBlockOperation blockOperationWithBlock:]: nil block");
    u64 o = quasar_NSOperation_init(nsobject.create(c, 0), 0);
    add_block(o, b);
    return fbase.ar(o);
}
extern "C" void quasar_NSBlockOperation_addExecutionBlock(u64 o, u64 cmd, u64 b) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSBlockOperation addExecutionBlock:]: nil block");
    lock();
    bool late = rd(o, 8) >= ST_EXECUTING;
    if (!late) add_block(o, b);
    unlock();
    if (late) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSBlockOperation addExecutionBlock:]: blocks cannot be added after the operation has started executing or finished");
}
extern "C" u64 quasar_NSBlockOperation_executionBlocks(u64 o, u64 cmd) {
    u64 a = array.make(object.array_callbacks(), false);
    lock();
    u64 l = rd(o, 72);
    if (l != 0) {
        for (u64 i = 0; i < base.load64(l); i++) array.append(a, base.load64(l + 8 + i * 8));
    }
    unlock();
    return fbase.ar(a);
}

// ---- NSOperationQueue -----------------------------------------------------------------------
//
// +8 operations (a CFMutableArray, in the order added), +16 maximum
// running (-1: the default), +24 suspended, +32 running, +40 name, +48 1
// for the main queue, +56 quality of service, +64 next queue (the list of
// live queues), +72 1 while the queue holds a reference to itself.

constexpr u32 QUEUE_SIZE = 80;
public constexpr i64 DEFAULT_MAX = -1;
// The default maximum: as many as the dispatch pool runs.
constexpr u64 DEFAULT_LIMIT = 64;

static u64 QUEUES = 0;
static u64 MAIN = 0;

u64 queue_class() { unsafe { return C_QUEUE; } }

void queue_setup(u64 q) {
    wr(q, 8, array.make(object.array_callbacks(), true));
    wr(q, 16, bitcast::<u64>(DEFAULT_MAX));
    wr(q, 56, bitcast::<u64>(QOS_DEFAULT));
    lock();
    unsafe {
        wr(q, 64, QUEUES);
        QUEUES = q;
    }
    unlock();
}
extern "C" u64 quasar_NSOperationQueue_init(u64 q, u64 cmd) {
    queue_setup(q);
    return q;
}
extern "C" void quasar_NSOperationQueue_dealloc(u64 q, u64 cmd) {
    lock();
    unsafe {
        u64 prev = 0;
        u64 n = QUEUES;
        while (n != 0 && n != q) {
            prev = n;
            n = rd(n, 64);
        }
        if (n == q) {
            if (prev == 0) QUEUES = rd(q, 64); else wr(prev, 64, rd(q, 64));
        }
    }
    unlock();
    if (rd(q, 8) != 0) object.release(rd(q, 8));
    if (rd(q, 40) != 0) object.release(rd(q, 40));
    nsobject.dispose(q);
}
public u64 main_queue() {
    unsafe {
        if (atomic_load::<u64>(&mut MAIN, acquire) != 0) return MAIN;
    }
    u64 q = nsobject.create(queue_class(), 0);
    queue_setup(q);
    wr(q, 16, 1);
    wr(q, 48, 1);
    wr(q, 40, string.from_str("NSOperationQueue Main Queue"));
    unsafe {
        if (atomic_cas::<u64>(&mut MAIN, 0, q, seq_cst, seq_cst) != 0) {
            // Another thread made it first; this one stays in the list, unused.
            return MAIN;
        }
        return q;
    }
}
extern "C" u64 quasar_NSOperationQueue_mainQueue(u64 c, u64 cmd) { return main_queue(); }
extern "C" u64 quasar_NSOperationQueue_currentQueue(u64 c, u64 cmd) {
    u64 q = 0;
    unsafe { q = CURRENT_QUEUE; }
    if (q == 0 && threads.quasar_pthread_main_np() != 0) return main_queue();
    return q;
}
// The main queue is kept.
extern "C" u64 quasar_NSOperationQueue_retain(u64 q, u64 cmd) {
    if (rd(q, 48) != 0) return q;
    return nsobject.retain(q);
}
extern "C" void quasar_NSOperationQueue_release(u64 q, u64 cmd) {
    if (rd(q, 48) != 0) return;
    nsobject.release(q);
}

// Starts what q can run now (the lock held): returns the operations to
// send, each retained, in a malloc'd list (count, then pairs of queue
// and operation), or appends to list.
u64 pick_locked(u64 q, u64 list) {
    if (rd(q, 24) != 0) return list;
    i64 max = bitcast::<i64>(rd(q, 16));
    u64 limit = max < 0 ? DEFAULT_LIMIT : u64(max);
    u64 ops = rd(q, 8);
    while (rd(q, 32) < limit) {
        u64 best = 0;
        for (i64 i = 0; i < array.count(ops); i++) {
            u64 o = array.value(ops, i);
            if (rd(o, 8) != ST_NEW || !ready_locked(o)) continue;
            if (best == 0 || bitcast::<i64>(rd(o, 40)) > bitcast::<i64>(rd(best, 40))) best = o;
        }
        if (best == 0) break;
        wr(best, 8, ST_QUEUED);
        wr(q, 32, rd(q, 32) + 1);
        u64 n = list == 0 ? 0 : base.load64(list);
        list = list == 0 ? base.mem_alloc(usize(24)) : base.mem_grow(list, usize(24 + n * 16));
        base.store64(list + 8 + n * 16, nsobject.retain(q));
        base.store64(list + 16 + n * 16, arc.quasar_objc_retain(best));
        base.store64(list, n + 1);
    }
    return list;
}
// Sends what was picked to the dispatch queues (the lock not held).
void send(u64 list) {
    if (list == 0) return;
    for (u64 i = 0; i < base.load64(list); i++) {
        u64 job = base.mem_alloc(usize(16));
        base.store64(job, base.load64(list + 8 + i * 16));
        base.store64(job + 8, base.load64(list + 16 + i * 16));
        u64 q = base.load64(job);
        u64 dq = rd(q, 48) != 0 ? gcd.main_queue() : gcd.quasar_dispatch_get_global_queue(0, 0);
        gcd.quasar_dispatch_async_f(dq, job, base.fn_addr(quasar_fnd_operation_run));
    }
    base.mem_free(list);
}
void pump(u64 q) {
    lock();
    u64 list = pick_locked(q, 0);
    unlock();
    send(list);
}
public void pump_all() {
    lock();
    u64 list = 0;
    u64 n = 0;
    unsafe { n = QUEUES; }
    while (n != 0) {
        list = pick_locked(n, list);
        n = rd(n, 64);
    }
    unlock();
    send(list);
}

// On a dispatch worker (or the main thread): runs operation o of q.
extern "C" void quasar_fnd_operation_run(u64 job) {
    u64 q = base.load64(job);
    u64 o = base.load64(job + 8);
    base.mem_free(job);
    u64 before = 0;
    unsafe {
        before = CURRENT_QUEUE;
        CURRENT_QUEUE = q;
    }
    u64 pool = arc.quasar_objc_autoreleasePoolPush();
    u64 r = dispatch.send0(o, fbase.sel("start"));
    arc.quasar_objc_autoreleasePoolPop(pool);
    unsafe { CURRENT_QUEUE = before; }
    // Off the queue: it may let go of itself.
    lock();
    u64 ops = rd(q, 8);
    for (i64 i = 0; i < array.count(ops); i++) {
        if (array.value(ops, i) == o) {
            array.quasar_CFArrayRemoveValueAtIndex(ops, i);
            break;
        }
    }
    wr(o, 64, 0);
    wr(q, 32, rd(q, 32) - 1);
    bool drop_self = array.count(ops) == 0 && rd(q, 72) != 0;
    if (drop_self) wr(q, 72, 0);
    changed();
    unlock();
    arc.quasar_objc_release(o);
    pump_all();
    if (drop_self) nsobject.release(q);
    nsobject.release(q);
}

void enqueue(u64 q, u64 o, str what) {
    if (o == 0 || !fbase.kind_of(o, op_class())) fbase.raise(fbase.INVALID_ARGUMENT, what);
    lock();
    bool bad = rd(o, 64) != 0 || rd(o, 8) != ST_NEW;
    bool hold = false;
    if (!bad) {
        wr(o, 64, q);
        array.append(rd(q, 8), o);
        if (rd(q, 72) == 0 && rd(q, 48) == 0) {
            wr(q, 72, 1);
            hold = true;
        }
    }
    unlock();
    if (bad) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperationQueue addOperation:]: operation is already enqueued on a queue, executing or finished");
    if (hold) u64 r = nsobject.retain(q);
}
extern "C" void quasar_NSOperationQueue_addOperation(u64 q, u64 cmd, u64 o) {
    enqueue(q, o, "*** -[NSOperationQueue addOperation:]: not an operation");
    pump(q);
}
extern "C" void quasar_NSOperationQueue_addOperationWithBlock(u64 q, u64 cmd, u64 b) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperationQueue addOperationWithBlock:]: nil block");
    u64 o = quasar_NSOperation_init(nsobject.create(block_op_class(), 0), 0);
    add_block(o, b);
    enqueue(q, o, "");
    arc.quasar_objc_release(o);
    pump(q);
}
extern "C" void quasar_NSOperationQueue_addOperations(u64 q, u64 cmd, u64 ops, u8 wait) {
    if (ops == 0 || base.type_of(ops) != base.TYPE_ARRAY) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperationQueue addOperations:waitUntilFinished:]: not an array");
    for (i64 i = 0; i < array.count(ops); i++) enqueue(q, array.value(ops, i), "*** -[NSOperationQueue addOperations:waitUntilFinished:]: not an operation");
    pump(q);
    if (wait == 0) return;
    for (i64 i = 0; i < array.count(ops); i++) quasar_NSOperation_waitUntilFinished(array.value(ops, i), 0);
}
extern "C" u64 quasar_NSOperationQueue_operations(u64 q, u64 cmd) {
    lock();
    u64 c = array.quasar_CFArrayCreateCopy(0, rd(q, 8));
    unlock();
    return fbase.ar(c);
}
extern "C" i64 quasar_NSOperationQueue_operationCount(u64 q, u64 cmd) {
    lock();
    i64 n = array.count(rd(q, 8));
    unlock();
    return n;
}
extern "C" void quasar_NSOperationQueue_cancelAllOperations(u64 q, u64 cmd) {
    lock();
    u64 ops = rd(q, 8);
    for (i64 i = 0; i < array.count(ops); i++) wr(array.value(ops, i), 16, 1);
    unlock();
    pump_all();
}
extern "C" void quasar_NSOperationQueue_waitUntilAllOperationsAreFinished(u64 q, u64 cmd) {
    lock();
    while (array.count(rd(q, 8)) != 0) wait();
    unlock();
}
extern "C" i64 quasar_NSOperationQueue_maxConcurrentOperationCount(u64 q, u64 cmd) { return bitcast::<i64>(rd(q, 16)); }
extern "C" void quasar_NSOperationQueue_setMaxConcurrentOperationCount(u64 q, u64 cmd, i64 n) {
    if (n < -1) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSOperationQueue setMaxConcurrentOperationCount:]: count is negative");
    if (rd(q, 48) != 0) return;
    lock();
    wr(q, 16, bitcast::<u64>(n));
    unlock();
    pump(q);
}
extern "C" u8 quasar_NSOperationQueue_isSuspended(u64 q, u64 cmd) {
    lock();
    bool s = rd(q, 24) != 0;
    unlock();
    return s ? 1 : 0;
}
extern "C" void quasar_NSOperationQueue_setSuspended(u64 q, u64 cmd, u8 s) {
    lock();
    wr(q, 24, s != 0 ? 1 : 0);
    unlock();
    if (s == 0) pump(q);
}
extern "C" u64 quasar_NSOperationQueue_name(u64 q, u64 cmd) { return rd(q, 40); }
extern "C" void quasar_NSOperationQueue_setName(u64 q, u64 cmd, u64 n) {
    if (rd(q, 48) != 0) return;
    u64 old = rd(q, 40);
    wr(q, 40, n == 0 ? 0 : string.quasar_CFStringCreateCopy(0, n));
    if (old != 0) object.release(old);
}
extern "C" i64 quasar_NSOperationQueue_qualityOfService(u64 q, u64 cmd) { return bitcast::<i64>(rd(q, 56)); }
extern "C" void quasar_NSOperationQueue_setQualityOfService(u64 q, u64 cmd, i64 v) { wr(q, 56, bitcast::<u64>(v)); }

// The notification center's queue form: func(arg) as an operation on q,
// waited for; run at once when q is the current queue (or the main queue
// on the main thread), where waiting would never end.
extern "C" u64 quasar_fnd_queue_run(u64 q, u64 func, u64 arg) {
    u64 here = 0;
    unsafe { here = CURRENT_QUEUE; }
    if (q == here || (rd(q, 48) != 0 && threads.quasar_pthread_main_np() != 0)) {
        u64 r = base.call1(func, arg);
        return 0;
    }
    u64 o = quasar_NSOperation_init(nsobject.create(op_class(), 0), 0);
    wr(o, 80, func);
    wr(o, 88, arg);
    enqueue(q, o, "");
    pump(q);
    quasar_NSOperation_waitUntilFinished(o, 0);
    arc.quasar_objc_release(o);
    return 0;
}

public void install() {
    unsafe {
        LOCK = base.mem_zalloc(64);
        COND = base.mem_zalloc(64);
        c_int r = pthread_mutex_init(ptr_from_addr::<u8>(usize(LOCK)), null);
        r = pthread_cond_init(ptr_from_addr::<u8>(usize(COND)), null);
    }
    u64 root = nsobject.class_object();
    u64 o = fbase.define("NSOperation", root, 0, OP_SIZE);
    u64 b = fbase.define("NSBlockOperation", o, 0, OP_SIZE);
    u64 q = fbase.define("NSOperationQueue", root, 0, QUEUE_SIZE);
    unsafe {
        C_OP = o;
        C_BLOCK_OP = b;
        C_QUEUE = q;
    }
    fbase.set_cls(fbase.NSOPERATION, o);
    fbase.set_cls(fbase.NSBLOCKOPERATION, b);
    fbase.set_cls(fbase.NSOPERATIONQUEUE, q);
    fbase.im(o, "init", "@16@0:8", base.fn_addr(quasar_NSOperation_init));
    fbase.im(o, "dealloc", "v16@0:8", base.fn_addr(quasar_NSOperation_dealloc));
    fbase.im(o, "start", "v16@0:8", base.fn_addr(quasar_NSOperation_start));
    fbase.im(o, "main", "v16@0:8", base.fn_addr(quasar_NSOperation_main));
    fbase.im(o, "cancel", "v16@0:8", base.fn_addr(quasar_NSOperation_cancel));
    fbase.im(o, "isCancelled", "c16@0:8", base.fn_addr(quasar_NSOperation_isCancelled));
    fbase.im(o, "isExecuting", "c16@0:8", base.fn_addr(quasar_NSOperation_isExecuting));
    fbase.im(o, "isFinished", "c16@0:8", base.fn_addr(quasar_NSOperation_isFinished));
    fbase.im(o, "isReady", "c16@0:8", base.fn_addr(quasar_NSOperation_isReady));
    fbase.im(o, "isConcurrent", "c16@0:8", base.fn_addr(quasar_NSOperation_no));
    fbase.im(o, "isAsynchronous", "c16@0:8", base.fn_addr(quasar_NSOperation_no));
    fbase.im(o, "waitUntilFinished", "v16@0:8", base.fn_addr(quasar_NSOperation_waitUntilFinished));
    fbase.im(o, "addDependency:", "v24@0:8@16", base.fn_addr(quasar_NSOperation_addDependency));
    fbase.im(o, "removeDependency:", "v24@0:8@16", base.fn_addr(quasar_NSOperation_removeDependency));
    fbase.im(o, "dependencies", "@16@0:8", base.fn_addr(quasar_NSOperation_dependencies));
    fbase.im(o, "completionBlock", "@?16@0:8", base.fn_addr(quasar_NSOperation_completionBlock));
    fbase.im(o, "setCompletionBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSOperation_setCompletionBlock));
    fbase.im(o, "queuePriority", "q16@0:8", base.fn_addr(quasar_NSOperation_queuePriority));
    fbase.im(o, "setQueuePriority:", "v24@0:8q16", base.fn_addr(quasar_NSOperation_setQueuePriority));
    fbase.im(o, "name", "@16@0:8", base.fn_addr(quasar_NSOperation_name));
    fbase.im(o, "setName:", "v24@0:8@16", base.fn_addr(quasar_NSOperation_setName));
    fbase.im(o, "qualityOfService", "q16@0:8", base.fn_addr(quasar_NSOperation_qualityOfService));
    fbase.im(o, "setQualityOfService:", "v24@0:8q16", base.fn_addr(quasar_NSOperation_setQualityOfService));
    fbase.cm(b, "blockOperationWithBlock:", "@24@0:8@?16", base.fn_addr(quasar_NSBlockOperation_withBlock));
    fbase.im(b, "main", "v16@0:8", base.fn_addr(quasar_NSBlockOperation_main));
    fbase.im(b, "addExecutionBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSBlockOperation_addExecutionBlock));
    fbase.im(b, "executionBlocks", "@16@0:8", base.fn_addr(quasar_NSBlockOperation_executionBlocks));
    fbase.cm(q, "mainQueue", "@16@0:8", base.fn_addr(quasar_NSOperationQueue_mainQueue));
    fbase.cm(q, "currentQueue", "@16@0:8", base.fn_addr(quasar_NSOperationQueue_currentQueue));
    fbase.im(q, "init", "@16@0:8", base.fn_addr(quasar_NSOperationQueue_init));
    fbase.im(q, "dealloc", "v16@0:8", base.fn_addr(quasar_NSOperationQueue_dealloc));
    fbase.im(q, "retain", "@16@0:8", base.fn_addr(quasar_NSOperationQueue_retain));
    fbase.im(q, "release", "v16@0:8", base.fn_addr(quasar_NSOperationQueue_release));
    fbase.im(q, "addOperation:", "v24@0:8@16", base.fn_addr(quasar_NSOperationQueue_addOperation));
    fbase.im(q, "addOperationWithBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSOperationQueue_addOperationWithBlock));
    fbase.im(q, "addOperations:waitUntilFinished:", "v28@0:8@16c24", base.fn_addr(quasar_NSOperationQueue_addOperations));
    fbase.im(q, "operations", "@16@0:8", base.fn_addr(quasar_NSOperationQueue_operations));
    fbase.im(q, "operationCount", "q16@0:8", base.fn_addr(quasar_NSOperationQueue_operationCount));
    fbase.im(q, "cancelAllOperations", "v16@0:8", base.fn_addr(quasar_NSOperationQueue_cancelAllOperations));
    fbase.im(q, "waitUntilAllOperationsAreFinished", "v16@0:8", base.fn_addr(quasar_NSOperationQueue_waitUntilAllOperationsAreFinished));
    fbase.im(q, "maxConcurrentOperationCount", "q16@0:8", base.fn_addr(quasar_NSOperationQueue_maxConcurrentOperationCount));
    fbase.im(q, "setMaxConcurrentOperationCount:", "v24@0:8q16", base.fn_addr(quasar_NSOperationQueue_setMaxConcurrentOperationCount));
    fbase.im(q, "isSuspended", "c16@0:8", base.fn_addr(quasar_NSOperationQueue_isSuspended));
    fbase.im(q, "setSuspended:", "v20@0:8c16", base.fn_addr(quasar_NSOperationQueue_setSuspended));
    fbase.im(q, "name", "@16@0:8", base.fn_addr(quasar_NSOperationQueue_name));
    fbase.im(q, "setName:", "v24@0:8@16", base.fn_addr(quasar_NSOperationQueue_setName));
    fbase.im(q, "qualityOfService", "q16@0:8", base.fn_addr(quasar_NSOperationQueue_qualityOfService));
    fbase.im(q, "setQualityOfService:", "v24@0:8q16", base.fn_addr(quasar_NSOperationQueue_setQualityOfService));
    fnotify.set_queue_run(base.fn_addr(quasar_fnd_queue_run));
}
