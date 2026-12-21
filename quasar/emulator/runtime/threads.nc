// emulator.runtime.threads: Darwin pthreads over glibc's (docs/RUNTIME.md §7).
//
// Threads: pthread_create starts a glibc thread on a host trampoline,
// which gives the thread what a guest thread needs (an alternate signal
// stack, its own TSD block at %gs, a guest stack with a guard page) and
// calls the guest's start routine there with guest.call. A crash in the
// thread is reported like one in main and ends the process. pthread_exit
// leaves the guest call (guest.leave). pthread_t values are glibc's.
//
// Synchronisation objects keep Darwin's sizes and static initialisers.
// Each starts with Darwin's signature word; the glibc object lives in the
// opaque bytes after it (mutex: 40 of 56 bytes; rwlock: 56 of 192), or,
// for a condition variable (glibc's is 48 bytes, Darwin's opaque part 40),
// in a malloc'd block whose address is stored there. An object made with
// a static initialiser is set up on first use: one thread claims it by
// compare-and-swap on the signature, the others wait until it is ready.
//
// Thread-specific data keys are glibc's; their destructors run when a
// guest thread ends, on the guest's stack, before the thread's TSD block
// is released (glibc would run them later, without it). Then the
// Objective-C objects left in the thread's autorelease pools are
// released, also on the guest's stack.
@mode(controlled) module emulator.runtime.threads;
import emulator.core.error;
import emulator.core.log;
import emulator.core.text;
import emulator.cpu.guest;
import emulator.memory.regions;
import emulator.memory.space;
import emulator.runtime.convert;
import emulator.runtime.darwin;
import emulator.runtime.libc;
import emulator.libraries.cf.base;
import emulator.objc.arc;
import emulator.objc.memory;

extern "C" {
    c_int pthread_create(u64* t, const c_void* attr, @callconv(c) u64 fn(u64) start, u64 arg);
    c_int pthread_join(u64 t, u64* ret);
    c_int pthread_detach(u64 t);
    u64 pthread_self();
    void pthread_exit(u64 value);
    c_int pthread_attr_getstacksize(const c_void* attr, usize* size);
    c_int pthread_attr_setdetachstate(c_void* attr, c_int state);
    c_int pthread_attr_getdetachstate(const c_void* attr, c_int* state);
    c_int pthread_setname_np(u64 t, const c_char* name);
    c_int pthread_mutex_init(u8* m, const u8* attr);
    c_int pthread_mutex_destroy(u8* m);
    c_int pthread_mutex_lock(u8* m);
    c_int pthread_mutex_trylock(u8* m);
    c_int pthread_mutex_unlock(u8* m);
    c_int pthread_mutexattr_init(u8* a);
    c_int pthread_mutexattr_settype(u8* a, c_int t);
    c_int pthread_mutexattr_destroy(u8* a);
    c_int pthread_cond_init(u8* c, const u8* attr);
    c_int pthread_cond_destroy(u8* c);
    c_int pthread_cond_wait(u8* c, u8* m);
    c_int pthread_cond_timedwait(u8* c, u8* m, const c_void* ts);
    c_int pthread_cond_signal(u8* c);
    c_int pthread_cond_broadcast(u8* c);
    c_int pthread_rwlock_init(u8* l, const u8* attr);
    c_int pthread_rwlock_destroy(u8* l);
    c_int pthread_rwlock_rdlock(u8* l);
    c_int pthread_rwlock_wrlock(u8* l);
    c_int pthread_rwlock_tryrdlock(u8* l);
    c_int pthread_rwlock_trywrlock(u8* l);
    c_int pthread_rwlock_unlock(u8* l);
    c_int pthread_key_create(u32* key, c_void* dtor);
    c_int pthread_key_delete(u32 key);
    u64 pthread_getspecific(u32 key);
    c_int pthread_setspecific(u32 key, u64 value);
    c_int sched_yield();
    c_long syscall(c_long nr, ...);
    c_int getpid();
    c_void* malloc(usize n);
    c_void* calloc(usize n, usize size);
    void free(c_void* p);
    c_int fflush(c_void* f);
    void _exit(c_int status);
}

// Quasar's signatures for objects it has set up, and for one being set up.
public constexpr u64 MUTEX_READY = 0x51534D58;   // "QSMX"
public constexpr u64 COND_READY = 0x51534356;    // "QSCV"
public constexpr u64 RWLOCK_READY = 0x5153524C;  // "QSRL"
public constexpr u64 MUTEXATTR_SIG = 0x5153414D; // "QSAM"
public constexpr u64 BUSY = 0x51534259;          // "QSBY"
public constexpr u64 RWLOCK_SIG_INIT = 0x2DA8B3B4;

public constexpr u64 DEFAULT_STACK = 512 * 1024;   // Darwin's secondary-thread default
constexpr u64 TSD_SIZE = 2 * 4096;
constexpr u32 MAX_KEYS = 1024;                       // glibc's PTHREAD_KEYS_MAX

// ---- crash reporting (set by loader.launch, which knows the images) ------------------

void plain_report(guest.Fault f) {
    log.error("a thread of the program crashed: {} at rip 0x{:x} (data address 0x{:x})", guest.signal_name(f.signal), f.rip, f.addr);
}
static void fn(guest.Fault) REPORT = plain_report;
public void set_crash_reporter(void fn(guest.Fault) r) { unsafe { REPORT = r; } }

void crash(guest.Fault f) {
    unsafe {
        REPORT(f);
        fflush(null);
        _exit(c_int(128 + f.signal));
    }
}

// ---- thread-specific data --------------------------------------------------------------

static u64[1024] DTOR = {};

// Runs the destructors of this thread's non-NULL key values (up to four
// rounds, as POSIX allows), on the guest stack.
void run_destructors(u64 stack_top) {
    for (u32 round = 0; round < 4; round++) {
        bool any = false;
        for (u32 k = 0; k < MAX_KEYS; k++) {
            u64 d = 0;
            unsafe { d = DTOR[usize(k)]; }
            if (d == 0) continue;
            u64 v = 0;
            unsafe { v = pthread_getspecific(k); }
            if (v == 0) continue;
            any = true;
            unsafe { pthread_setspecific(k, 0); }
            u64[6] a = {v, 0, 0, 0, 0, 0};
            auto r = guest.call(d, &a, stack_top);
            if (r is err(f)) crash(f);
        }
        if (!any) return;
    }
}

extern "C" c_int quasar_pthread_key_create(u64* key, u64 dtor) {
    if (key == null) return c_int(darwin.EINVAL);
    u32 k = 0;
    c_int r = 0;
    unsafe { r = pthread_key_create(&mut k, null); }
    if (r != 0) return c_int(darwin.errno_to_darwin(i32(r)));
    if (k >= MAX_KEYS) {
        unsafe { pthread_key_delete(k); }
        return c_int(darwin.EAGAIN);
    }
    unsafe {
        DTOR[usize(k)] = dtor;
        *key = u64(k);
    }
    return 0;
}

extern "C" c_int quasar_pthread_key_delete(u64 key) {
    if (key >= u64(MAX_KEYS)) return c_int(darwin.EINVAL);
    c_int r = 0;
    unsafe { r = pthread_key_delete(u32(key)); }
    if (r != 0) return c_int(darwin.errno_to_darwin(i32(r)));
    unsafe { DTOR[usize(key)] = 0; }
    return 0;
}

// ---- threads ---------------------------------------------------------------------------

// The start record a new thread's trampoline receives (malloc'd).
struct Start {
    u64 routine;
    u64 arg;
    u64 stack_size;
}

@thread_local static bool GUEST_THREAD = false;

// What a guest thread needs before guest code runs on it; frees nothing on
// failure (the caller reports and ends the thread).
result<u64, error.Error> thread_main(Start s) {
    try guest.prepare_thread();
    space.Request tr = space.Request{0, TSD_SIZE, regions.PROT_READ | regions.PROT_WRITE, regions.Kind.Anonymous, "thread data", space.Place.Anywhere};
    u64 tsd = try space.map(&tr);
    convert.set(libc.bytes_at(tsd, 8), 0, 8, tsd);   // slot 0: the TSD block's own address
    try guest.set_gs_base(tsd);
    auto stk_r = space.stack(s.stack_size, "thread stack");
    if (stk_r is err(e)) {
        auto gone = space.unmap(tsd, TSD_SIZE);
        return err(e);
    }
    space.Stack stk = stk_r.unwrap();
    unsafe { GUEST_THREAD = true; }
    u64[6] a = {s.arg, 0, 0, 0, 0, 0};
    auto r = guest.call(s.routine, &a, stk.top);
    if (r is err(f)) crash(f);
    u64 value = r.unwrap();
    run_destructors(stk.top);
    // Objective-C objects autoreleased on this thread and not popped.
    if (memory.has_pool()) {
        u64[6] noargs = {0, 0, 0, 0, 0, 0};
        auto drained = guest.call(base.fn_addr(arc.quasar_objc_thread_exit), &noargs, stk.top);
        if (drained is err(f)) crash(f);
    }
    unsafe { GUEST_THREAD = false; }
    auto g1 = guest.set_gs_base(0);
    auto g2 = space.unmap(stk.guard, stk.top - stk.guard);
    auto g3 = space.unmap(tsd, TSD_SIZE);
    return ok(value);
}

extern "C" u64 quasar_thread_trampoline(u64 rec) {
    Start s = Start{.routine = 0, .arg = 0, .stack_size = 0};
    unsafe {
        Start* p = ptr_from_addr::<Start>(usize(rec));
        s = *p;
        free(ptr_from_addr::<c_void>(usize(rec)));
    }
    auto r = thread_main(s);
    if (r is err(e)) {
        log.error("a guest thread could not start: {}", e);
        unsafe {
            fflush(null);
            _exit(c_int(e.exit_status()));
        }
    }
    return r.unwrap();
}

public extern "C" c_int quasar_pthread_create(u64* t, const c_void* attr, u64 routine, u64 arg) {
    if (t == null || routine == 0) return c_int(darwin.EINVAL);
    usize size = 0;
    if (attr != null) {
        unsafe { pthread_attr_getstacksize(attr, &mut size); }
    }
    c_void* rec = null;
    unsafe { rec = malloc(sizeof(Start)); }
    if (rec == null) return c_int(darwin.EAGAIN);
    unsafe {
        *ptr_from_addr::<Start>(addr(rec)) = Start{.routine = routine, .arg = arg, .stack_size = size != 0 ? u64(size) : DEFAULT_STACK};
    }
    c_int r = 0;
    unsafe { r = pthread_create(t, attr, quasar_thread_trampoline, u64(addr(rec))); }
    if (r != 0) {
        unsafe { free(rec); }
        return c_int(darwin.errno_to_darwin(i32(r)));
    }
    return 0;
}

public extern "C" void quasar_pthread_exit(u64 value) {
    bool mine = false;
    unsafe { mine = GUEST_THREAD; }
    if (mine) guest.leave(value);
    // The main thread: glibc ends it and the process lives on until the
    // other threads end (Darwin's behaviour); the value is not kept.
    unsafe { pthread_exit(0); }
}

extern "C" c_int quasar_pthread_join(u64 t, u64* ret) {
    unsafe { return c_int(darwin.errno_to_darwin(i32(pthread_join(t, ret)))); }
}

public extern "C" c_int quasar_pthread_detach(u64 t) {
    unsafe { return c_int(darwin.errno_to_darwin(i32(pthread_detach(t)))); }
}

// Darwin JOINABLE 1, DETACHED 2; glibc 0, 1.
extern "C" c_int quasar_pthread_attr_setdetachstate(c_void* attr, c_int state) {
    if (state != darwin.PTHREAD_CREATE_JOINABLE && state != darwin.PTHREAD_CREATE_DETACHED) return c_int(darwin.EINVAL);
    unsafe { return c_int(darwin.errno_to_darwin(i32(pthread_attr_setdetachstate(attr, state - 1)))); }
}

extern "C" c_int quasar_pthread_attr_getdetachstate(const c_void* attr, c_int* state) {
    c_int l = 0;
    c_int r = 0;
    unsafe { r = pthread_attr_getdetachstate(attr, &mut l); }
    if (r != 0) return c_int(darwin.errno_to_darwin(i32(r)));
    unsafe { *state = l + 1; }
    return 0;
}

// Darwin names only the calling thread.
extern "C" c_int quasar_pthread_setname_np(const c_char* name) {
    unsafe { return c_int(darwin.errno_to_darwin(i32(pthread_setname_np(pthread_self(), name)))); }
}

// The calling thread's Linux thread id stands for Darwin's thread id.
extern "C" c_int quasar_pthread_threadid_np(u64 t, u64* id) {
    if (id == null) return c_int(darwin.EINVAL);
    unsafe {
        if (t != 0 && t != pthread_self()) return c_int(darwin.ESRCH);
        *id = u64(syscall(186));   // gettid
    }
    return 0;
}

public extern "C" c_int quasar_pthread_main_np() {
    unsafe { return syscall(186) == c_long(getpid()) ? 1 : 0; }
}

// ---- static initialisation ---------------------------------------------------------------

// Waits until the object at p is set up; init(p, sig) sets it up from the
// static signature sig (returning 0 or a Darwin errno). Returns 0, or
// EINVAL for an object that was never initialised.
i32 ready(u64 p, u64 done, i32 fn(u64, u64) init) {
    if (p == 0) return darwin.EINVAL;
    unsafe {
        u64* sp = ptr_from_addr::<u64>(usize(p));
        while (true) {
            u64 sig = atomic_load::<u64>(sp, acquire);
            if (sig == done) return 0;
            if (sig == BUSY) {
                sched_yield();
                continue;
            }
            if (!is_static(sig, done)) return darwin.EINVAL;
            if (atomic_cas::<u64>(sp, sig, BUSY, seq_cst, relaxed) == sig) {
                i32 e = init(p, sig);
                atomic_store::<u64>(sp, e == 0 ? done : sig, release);
                return e;
            }
        }
    }
    return darwin.EINVAL;
}

bool is_static(u64 sig, u64 done) {
    if (done == MUTEX_READY) {
        return sig == darwin.MUTEX_SIG_INIT || sig == darwin.MUTEX_SIG_ERRORCHECK_INIT
            || sig == darwin.MUTEX_SIG_RECURSIVE_INIT || sig == darwin.MUTEX_SIG_FIRSTFIT_INIT;
    }
    if (done == COND_READY) return sig == darwin.COND_SIG_INIT;
    if (done == RWLOCK_READY) return sig == RWLOCK_SIG_INIT;
    return false;
}

u8* inner(u64 p) { unsafe { return ptr_from_addr::<u8>(usize(p + 8)); } }

i32 rc(c_int r) { return r == 0 ? 0 : darwin.errno_to_darwin(i32(r)); }

// ---- mutexes ---------------------------------------------------------------------------

// The glibc mutex type for a Darwin static signature or mutexattr type.
i32 mutex_init_typed(u64 p, i32 darwin_type) {
    i32 lt = 0;
    if (darwin.mutex_type_to_linux(darwin_type) is some(v)) { lt = v; } else { return darwin.EINVAL; }
    u8[8] a = {};
    unsafe {
        pthread_mutexattr_init(&mut a[0]);
        pthread_mutexattr_settype(&mut a[0], c_int(lt));
        c_int r = pthread_mutex_init(inner(p), &a[0]);
        pthread_mutexattr_destroy(&mut a[0]);
        return rc(r);
    }
}

i32 mutex_static(u64 p, u64 sig) {
    if (sig == darwin.MUTEX_SIG_ERRORCHECK_INIT) return mutex_init_typed(p, darwin.PTHREAD_MUTEX_ERRORCHECK);
    if (sig == darwin.MUTEX_SIG_RECURSIVE_INIT) return mutex_init_typed(p, darwin.PTHREAD_MUTEX_RECURSIVE);
    return mutex_init_typed(p, darwin.PTHREAD_MUTEX_NORMAL);
}

// Darwin pthread_mutexattr_t (16 bytes): Quasar's signature, then the type.
extern "C" c_int quasar_pthread_mutexattr_init(u64 a) {
    if (a == 0) return c_int(darwin.EINVAL);
    slice<u8> b = libc.bytes_at(a, 16);
    convert.set(b, 0, 8, MUTEXATTR_SIG);
    convert.set(b, 8, 8, 0);
    return 0;
}
extern "C" c_int quasar_pthread_mutexattr_destroy(u64 a) {
    if (a == 0) return c_int(darwin.EINVAL);
    convert.set(libc.bytes_at(a, 8), 0, 8, 0);
    return 0;
}
extern "C" c_int quasar_pthread_mutexattr_settype(u64 a, c_int t) {
    if (a == 0 || convert.get(libc.bytes_at(a, 8), 0, 8) != MUTEXATTR_SIG) return c_int(darwin.EINVAL);
    if (darwin.mutex_type_to_linux(i32(t)) is none) return c_int(darwin.EINVAL);
    convert.set(libc.bytes_at(a, 16), 8, 4, u64(t));
    return 0;
}
extern "C" c_int quasar_pthread_mutexattr_gettype(u64 a, c_int* t) {
    if (a == 0 || t == null || convert.get(libc.bytes_at(a, 8), 0, 8) != MUTEXATTR_SIG) return c_int(darwin.EINVAL);
    unsafe { *t = c_int(convert.get(libc.bytes_at(a, 16), 8, 4)); }
    return 0;
}

extern "C" c_int quasar_pthread_mutex_init(u64 m, u64 attr) {
    if (m == 0) return c_int(darwin.EINVAL);
    i32 t = darwin.PTHREAD_MUTEX_NORMAL;
    if (attr != 0) {
        slice<u8> a = libc.bytes_at(attr, 16);
        if (convert.get(a, 0, 8) != MUTEXATTR_SIG) return c_int(darwin.EINVAL);
        t = i32(convert.get(a, 8, 4));
    }
    i32 e = mutex_init_typed(m, t);
    if (e == 0) convert.set(libc.bytes_at(m, 8), 0, 8, MUTEX_READY);
    return c_int(e);
}

extern "C" c_int quasar_pthread_mutex_destroy(u64 m) {
    i32 e = ready(m, MUTEX_READY, mutex_static);
    if (e != 0) return c_int(e);
    unsafe { e = rc(pthread_mutex_destroy(inner(m))); }
    if (e == 0) convert.set(libc.bytes_at(m, 8), 0, 8, 0);
    return c_int(e);
}

extern "C" c_int quasar_pthread_mutex_lock(u64 m) {
    i32 e = ready(m, MUTEX_READY, mutex_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_mutex_lock(inner(m)))); }
}

extern "C" c_int quasar_pthread_mutex_trylock(u64 m) {
    i32 e = ready(m, MUTEX_READY, mutex_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_mutex_trylock(inner(m)))); }
}

extern "C" c_int quasar_pthread_mutex_unlock(u64 m) {
    i32 e = ready(m, MUTEX_READY, mutex_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_mutex_unlock(inner(m)))); }
}

// ---- condition variables ---------------------------------------------------------------

i32 cond_static(u64 p, u64 sig) {
    c_void* c = null;
    unsafe { c = calloc(1, 48); }
    if (c == null) return darwin.ENOMEM;
    c_int r = 0;
    unsafe { r = pthread_cond_init(ptr_from_addr::<u8>(addr(c)), null); }
    if (r != 0) {
        unsafe { free(c); }
        return rc(r);
    }
    convert.set(libc.bytes_at(p, 16), 8, 8, u64(addr(c)));
    return 0;
}

u8* host_cond(u64 p) {
    unsafe { return ptr_from_addr::<u8>(usize(convert.get(libc.bytes_at(p, 16), 8, 8))); }
}

// Condition attributes are not provided: attr must be NULL.
extern "C" c_int quasar_pthread_cond_init(u64 c, u64 attr) {
    if (c == 0 || attr != 0) return c_int(darwin.EINVAL);
    i32 e = cond_static(c, darwin.COND_SIG_INIT);
    if (e == 0) convert.set(libc.bytes_at(c, 8), 0, 8, COND_READY);
    return c_int(e);
}

extern "C" c_int quasar_pthread_cond_destroy(u64 c) {
    i32 e = ready(c, COND_READY, cond_static);
    if (e != 0) return c_int(e);
    u8* h = host_cond(c);
    unsafe {
        e = rc(pthread_cond_destroy(h));
        if (e == 0) {
            free(ptr_from_addr::<c_void>(addr(h)));
            convert.set(libc.bytes_at(c, 16), 0, 8, 0);   // signature
            convert.set(libc.bytes_at(c, 16), 8, 8, 0);   // host condition
        }
    }
    return c_int(e);
}

extern "C" c_int quasar_pthread_cond_wait(u64 c, u64 m) {
    i32 e = ready(c, COND_READY, cond_static);
    if (e == 0) e = ready(m, MUTEX_READY, mutex_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_cond_wait(host_cond(c), inner(m)))); }
}

// struct timespec is the same; both clocks are CLOCK_REALTIME.
extern "C" c_int quasar_pthread_cond_timedwait(u64 c, u64 m, const c_void* ts) {
    i32 e = ready(c, COND_READY, cond_static);
    if (e == 0) e = ready(m, MUTEX_READY, mutex_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_cond_timedwait(host_cond(c), inner(m), ts))); }
}

extern "C" c_int quasar_pthread_cond_signal(u64 c) {
    i32 e = ready(c, COND_READY, cond_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_cond_signal(host_cond(c)))); }
}

extern "C" c_int quasar_pthread_cond_broadcast(u64 c) {
    i32 e = ready(c, COND_READY, cond_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_cond_broadcast(host_cond(c)))); }
}

// ---- read-write locks --------------------------------------------------------------------

i32 rwlock_static(u64 p, u64 sig) {
    unsafe { return rc(pthread_rwlock_init(inner(p), null)); }
}

// Read-write lock attributes are not provided: attr must be NULL.
extern "C" c_int quasar_pthread_rwlock_init(u64 l, u64 attr) {
    if (l == 0 || attr != 0) return c_int(darwin.EINVAL);
    i32 e = rwlock_static(l, RWLOCK_SIG_INIT);
    if (e == 0) convert.set(libc.bytes_at(l, 8), 0, 8, RWLOCK_READY);
    return c_int(e);
}

extern "C" c_int quasar_pthread_rwlock_destroy(u64 l) {
    i32 e = ready(l, RWLOCK_READY, rwlock_static);
    if (e != 0) return c_int(e);
    unsafe { e = rc(pthread_rwlock_destroy(inner(l))); }
    if (e == 0) convert.set(libc.bytes_at(l, 8), 0, 8, 0);
    return c_int(e);
}

extern "C" c_int quasar_pthread_rwlock_rdlock(u64 l) {
    i32 e = ready(l, RWLOCK_READY, rwlock_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_rwlock_rdlock(inner(l)))); }
}
extern "C" c_int quasar_pthread_rwlock_wrlock(u64 l) {
    i32 e = ready(l, RWLOCK_READY, rwlock_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_rwlock_wrlock(inner(l)))); }
}
extern "C" c_int quasar_pthread_rwlock_tryrdlock(u64 l) {
    i32 e = ready(l, RWLOCK_READY, rwlock_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_rwlock_tryrdlock(inner(l)))); }
}
extern "C" c_int quasar_pthread_rwlock_trywrlock(u64 l) {
    i32 e = ready(l, RWLOCK_READY, rwlock_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_rwlock_trywrlock(inner(l)))); }
}
extern "C" c_int quasar_pthread_rwlock_unlock(u64 l) {
    i32 e = ready(l, RWLOCK_READY, rwlock_static);
    if (e != 0) return c_int(e);
    unsafe { return c_int(rc(pthread_rwlock_unlock(inner(l)))); }
}

// ---- pthread_once ------------------------------------------------------------------------

// Darwin pthread_once_t (16 bytes): signature, then Quasar's state word
// (0: not run, 1: running, 2: done).
extern "C" c_int quasar_pthread_once(u64 once, u64 routine) {
    if (once == 0 || routine == 0) return c_int(darwin.EINVAL);
    unsafe {
        if (*ptr_from_addr::<u64>(usize(once)) != darwin.ONCE_SIG_INIT) return c_int(darwin.EINVAL);
        u64* state = ptr_from_addr::<u64>(usize(once + 8));
        while (true) {
            u64 s = atomic_load::<u64>(state, acquire);
            if (s == 2) return 0;
            if (s == 0 && atomic_cas::<u64>(state, 0, 1, seq_cst, relaxed) == 0) {
                libc.call0(routine);
                atomic_store::<u64>(state, 2, release);
                return 0;
            }
            sched_yield();
        }
    }
    return 0;
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "_pthread_create")) return some(libc.fn_addr(quasar_pthread_create));
    if (text.equals(n, "_pthread_exit")) return some(libc.fn_addr(quasar_pthread_exit));
    if (text.equals(n, "_pthread_join")) return some(libc.fn_addr(quasar_pthread_join));
    if (text.equals(n, "_pthread_detach")) return some(libc.fn_addr(quasar_pthread_detach));
    if (text.equals(n, "_pthread_attr_setdetachstate")) return some(libc.fn_addr(quasar_pthread_attr_setdetachstate));
    if (text.equals(n, "_pthread_attr_getdetachstate")) return some(libc.fn_addr(quasar_pthread_attr_getdetachstate));
    if (text.equals(n, "_pthread_setname_np")) return some(libc.fn_addr(quasar_pthread_setname_np));
    if (text.equals(n, "_pthread_threadid_np")) return some(libc.fn_addr(quasar_pthread_threadid_np));
    if (text.equals(n, "_pthread_main_np")) return some(libc.fn_addr(quasar_pthread_main_np));
    if (text.equals(n, "_pthread_key_create")) return some(libc.fn_addr(quasar_pthread_key_create));
    if (text.equals(n, "_pthread_key_delete")) return some(libc.fn_addr(quasar_pthread_key_delete));
    if (text.equals(n, "_pthread_mutexattr_init")) return some(libc.fn_addr(quasar_pthread_mutexattr_init));
    if (text.equals(n, "_pthread_mutexattr_destroy")) return some(libc.fn_addr(quasar_pthread_mutexattr_destroy));
    if (text.equals(n, "_pthread_mutexattr_settype")) return some(libc.fn_addr(quasar_pthread_mutexattr_settype));
    if (text.equals(n, "_pthread_mutexattr_gettype")) return some(libc.fn_addr(quasar_pthread_mutexattr_gettype));
    if (text.equals(n, "_pthread_mutex_init")) return some(libc.fn_addr(quasar_pthread_mutex_init));
    if (text.equals(n, "_pthread_mutex_destroy")) return some(libc.fn_addr(quasar_pthread_mutex_destroy));
    if (text.equals(n, "_pthread_mutex_lock")) return some(libc.fn_addr(quasar_pthread_mutex_lock));
    if (text.equals(n, "_pthread_mutex_trylock")) return some(libc.fn_addr(quasar_pthread_mutex_trylock));
    if (text.equals(n, "_pthread_mutex_unlock")) return some(libc.fn_addr(quasar_pthread_mutex_unlock));
    if (text.equals(n, "_pthread_cond_init")) return some(libc.fn_addr(quasar_pthread_cond_init));
    if (text.equals(n, "_pthread_cond_destroy")) return some(libc.fn_addr(quasar_pthread_cond_destroy));
    if (text.equals(n, "_pthread_cond_wait")) return some(libc.fn_addr(quasar_pthread_cond_wait));
    if (text.equals(n, "_pthread_cond_timedwait")) return some(libc.fn_addr(quasar_pthread_cond_timedwait));
    if (text.equals(n, "_pthread_cond_signal")) return some(libc.fn_addr(quasar_pthread_cond_signal));
    if (text.equals(n, "_pthread_cond_broadcast")) return some(libc.fn_addr(quasar_pthread_cond_broadcast));
    if (text.equals(n, "_pthread_rwlock_init")) return some(libc.fn_addr(quasar_pthread_rwlock_init));
    if (text.equals(n, "_pthread_rwlock_destroy")) return some(libc.fn_addr(quasar_pthread_rwlock_destroy));
    if (text.equals(n, "_pthread_rwlock_rdlock")) return some(libc.fn_addr(quasar_pthread_rwlock_rdlock));
    if (text.equals(n, "_pthread_rwlock_wrlock")) return some(libc.fn_addr(quasar_pthread_rwlock_wrlock));
    if (text.equals(n, "_pthread_rwlock_tryrdlock")) return some(libc.fn_addr(quasar_pthread_rwlock_tryrdlock));
    if (text.equals(n, "_pthread_rwlock_trywrlock")) return some(libc.fn_addr(quasar_pthread_rwlock_trywrlock));
    if (text.equals(n, "_pthread_rwlock_unlock")) return some(libc.fn_addr(quasar_pthread_rwlock_unlock));
    if (text.equals(n, "_pthread_once")) return some(libc.fn_addr(quasar_pthread_once));
    return none;
}
