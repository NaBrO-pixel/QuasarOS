// Unit tests of Grand Central Dispatch (objc/gcd.nc, docs/FOUNDATION.md
// F5a) on the calling thread only: time arithmetic, the global queues and
// the values they refuse, labels, semaphores and groups with timeouts,
// once, queue-specific data and contexts, dispatch_sync on a free queue,
// serial dispatch_apply, timer sources before they run, and the libSystem
// names. Work on other threads is tested by tests/foundation (dispatch.m).
@mode(controlled) module test_dispatch;
import emulator.libraries.cf.base;
import emulator.loader.libsystem;
import emulator.objc.gcd;
import emulator.tests.support.check;

constexpr u64 FOREVER = 0xffffffffffffffff;
constexpr u64 TIMED_OUT = 49;

static u64 CALLS = 0;
static u64 LAST = 0;
extern "C" void quasar_test_count(u64 ctx) {
    unsafe {
        CALLS++;
        LAST = ctx;
    }
}
static u64[8] ORDER = {};
static u64 SEEN = 0;
extern "C" void quasar_test_apply(u64 ctx, u64 i) {
    unsafe {
        if (SEEN < 8) ORDER[usize(SEEN)] = i;
        SEEN++;
    }
}
static u64 INSIDE = 0;
extern "C" void quasar_test_inside(u64 key) { unsafe { INSIDE = gcd.quasar_dispatch_get_specific(key); } }
u64 calls() { unsafe { return CALLS; } }

bool cstr_is(u64 p, str want) {
    if (p == 0) return false;
    for (usize i = 0; i < want.len; i++) {
        if (base.load8(p + u64(i)) != want[i]) return false;
    }
    return base.load8(p + u64(want.len)) == 0;
}

void test_time() {
    u64 t = gcd.quasar_dispatch_time(0, 0);
    check.that(t > 0 && (t >> 63) == 0, "time: now is a positive Mach time");
    check.that(gcd.quasar_dispatch_time(t, 1000000000) == t + 1000000000, "time: plus one second");
    check.that(gcd.quasar_dispatch_time(t, -1000) == t - 1000, "time: minus");
    check.that(gcd.quasar_dispatch_time(5, -10) == 1, "time: never earlier than 1 (not NOW)");
    check.that(gcd.quasar_dispatch_time(FOREVER, -5) == FOREVER, "time: FOREVER stays");
    check.that(gcd.quasar_dispatch_time(t, 0x7fffffffffffffff) == FOREVER, "time: overflow is FOREVER");
    u64 w = gcd.quasar_dispatch_walltime(0, 0);
    check.that((w >> 63) != 0 && w != FOREVER, "walltime: negative, not FOREVER");
    check.that(gcd.quasar_dispatch_walltime(0, 1000000000) < w, "walltime: later counts down");
    i64[2] ts = {1, 500};
    u64 one = 0;
    unsafe { one = gcd.quasar_dispatch_walltime(u64(addr(&ts[0])), 0); }
    check.that(one == ~u64(1000000500) + 1, "walltime: from a timespec");
    check.that((gcd.quasar_dispatch_time(0xfffffffffffffffe, 0) >> 63) != 0, "time: DISPATCH_WALLTIME_NOW is a wall time");
    check.that(gcd.quasar_dispatch_time(one, 2000000000) == ~u64(3000000500) + 1, "time: a wall time plus a delta");
    check.that(gcd.quasar_dispatch_time(one, -2000000000) == ~u64(3) + 1, "time: a wall time before 1970 is long past");
    check.that(gcd.quasar_dispatch_time(one, 0x7fffffffffffffff) == FOREVER, "time: a wall time overflowing is FOREVER");
}

void test_queues() {
    u64 hi = gcd.quasar_dispatch_get_global_queue(2, 0);
    check.that(hi != 0 && gcd.quasar_dispatch_get_global_queue(0x19, 0) == hi && gcd.quasar_dispatch_get_global_queue(0x21, 0) == hi, "global: high, user-initiated, user-interactive");
    u64 def = gcd.quasar_dispatch_get_global_queue(0, 0);
    check.that(def != hi && gcd.quasar_dispatch_get_global_queue(0x15, 0) == def, "global: default");
    check.that(gcd.quasar_dispatch_get_global_queue(-32768, 0) == gcd.quasar_dispatch_get_global_queue(0x09, 0), "global: background");
    check.that(gcd.quasar_dispatch_get_global_queue(-2, 0) == gcd.quasar_dispatch_get_global_queue(0x11, 0), "global: low and utility");
    check.that(gcd.quasar_dispatch_get_global_queue(99, 0) == 0, "global: unknown identifier refused");
    check.that(gcd.quasar_dispatch_get_global_queue(0, 1) == 0, "global: unknown flags refused");
    check.that(gcd.quasar_dispatch_get_global_queue(0, 2) == def, "global: DISPATCH_QUEUE_OVERCOMMIT accepted");
    check.that(cstr_is(gcd.quasar_dispatch_queue_get_label(def), "com.apple.root.default-qos"), "label: default global");
    check.that(cstr_is(gcd.quasar_dispatch_queue_get_label(gcd.main_queue()), "com.apple.main-thread"), "label: main");
    u8[8] name = {113, 49, 0, 0, 0, 0, 0, 0};   // "q1"
    u64 q = 0;
    unsafe { q = gcd.quasar_dispatch_queue_create(u64(addr(&name[0])), 0); }
    name[0] = 120;
    check.that(cstr_is(gcd.quasar_dispatch_queue_get_label(q), "q1"), "label: copied");
    check.that(cstr_is(gcd.quasar_dispatch_queue_get_label(gcd.quasar_dispatch_queue_create(0, 0)), ""), "label: NULL is empty");
    check.that(gcd.quasar_dispatch_get_current_queue() == gcd.main_queue(), "current: the main queue on the main thread");

    gcd.quasar_dispatch_set_context(q, 77);
    check.that(gcd.quasar_dispatch_get_context(q) == 77, "context: kept");
    gcd.quasar_dispatch_set_context(def, 5);
    check.that(gcd.quasar_dispatch_get_context(def) == 0, "context: not set on a global queue");

    // dispatch_sync on a free serial queue runs here, inside the queue.
    u64 key = 0x1234;
    gcd.quasar_dispatch_queue_set_specific(q, key, 900, 0);
    check.that(gcd.quasar_dispatch_queue_get_specific(q, key) == 900, "specific: by queue");
    check.that(gcd.quasar_dispatch_get_specific(key) == 0, "specific: not on the main queue");
    gcd.quasar_dispatch_sync_f(q, key, base.fn_addr(quasar_test_inside));
    unsafe { check.that(INSIDE == 900, "sync: runs inside the queue"); }
    gcd.quasar_dispatch_queue_set_specific(q, key, 901, base.fn_addr(quasar_test_count));
    gcd.quasar_dispatch_queue_set_specific(q, key, 902, 0);
    unsafe { check.that(CALLS == 1 && LAST == 901, "specific: destructor of the replaced value"); }
    gcd.quasar_dispatch_queue_set_specific(q, key, 0, 0);
    check.that(gcd.quasar_dispatch_queue_get_specific(q, key) == 0, "specific: removed");
    check.that(gcd.quasar_dispatch_queue_get_specific(q, 0) == 0 && gcd.quasar_dispatch_get_specific(0) == 0, "specific: NULL key");

    // Serial apply: in order, on this thread.
    gcd.quasar_dispatch_apply_f(5, q, 0, base.fn_addr(quasar_test_apply));
    unsafe { check.that(SEEN == 5 && ORDER[0] == 0 && ORDER[4] == 4, "apply: serial queue in order"); }
    gcd.quasar_dispatch_apply_f(0, q, 0, base.fn_addr(quasar_test_apply));
    unsafe { check.that(SEEN == 5, "apply: zero iterations"); }
    gcd.quasar_dispatch_release(q);
}

void test_waits() {
    check.that(gcd.quasar_dispatch_semaphore_create(-1) == 0, "semaphore: negative refused");
    u64 s = gcd.quasar_dispatch_semaphore_create(1);
    check.that(gcd.quasar_dispatch_semaphore_wait(s, 0) == 0, "semaphore: taken");
    check.that(gcd.quasar_dispatch_semaphore_wait(s, 0) == TIMED_OUT, "semaphore: NOW times out");
    u64 t0 = gcd.uptime();
    check.that(gcd.quasar_dispatch_semaphore_wait(s, gcd.quasar_dispatch_time(0, 5000000)) == TIMED_OUT, "semaphore: timeout");
    check.that(gcd.uptime() - t0 >= 5000000, "semaphore: waited the timeout");
    check.that(gcd.quasar_dispatch_semaphore_signal(s) == 0, "semaphore: signal with no waiter");
    check.that(gcd.quasar_dispatch_semaphore_wait(s, FOREVER) == 0, "semaphore: the timed-out waits gave their count back");
    gcd.quasar_dispatch_release(s);

    u64 g = gcd.quasar_dispatch_group_create();
    check.that(gcd.quasar_dispatch_group_wait(g, 0) == 0, "group: empty");
    gcd.quasar_dispatch_group_enter(g);
    check.that(gcd.quasar_dispatch_group_wait(g, gcd.quasar_dispatch_time(0, 2000000)) == TIMED_OUT, "group: timeout");
    gcd.quasar_dispatch_group_leave(g);
    check.that(gcd.quasar_dispatch_group_wait(g, FOREVER) == 0, "group: left");
    gcd.quasar_dispatch_release(g);

    u64 pred = 0;
    u64 before = calls();
    unsafe {
        gcd.quasar_dispatch_once_f(u64(addr(&mut pred)), 31, base.fn_addr(quasar_test_count));
        gcd.quasar_dispatch_once_f(u64(addr(&mut pred)), 32, base.fn_addr(quasar_test_count));
    }
    check.that(calls() == before + 1 && pred == FOREVER, "once: one call, predicate ~0");
}

void test_sources() {
    u64 bogus = 0;
    unsafe { bogus = u64(addr(&SEEN)); }
    check.that(gcd.quasar_dispatch_source_create(bogus, 0, 0, 0) == 0, "source: other types refused");
    u64 timer = 0;
    if (gcd.lookup("__dispatch_source_type_timer") is some(a)) timer = a;
    u64 s = gcd.quasar_dispatch_source_create(timer, 0, 0, 0);
    check.that(s != 0 && gcd.quasar_dispatch_source_testcancel(s) == 0, "source: timer created");
    gcd.quasar_dispatch_source_set_timer(s, 0, 1000000, 0);
    gcd.quasar_dispatch_source_cancel(s);
    check.that(gcd.quasar_dispatch_source_testcancel(s) != 0 && gcd.quasar_dispatch_source_get_data(s) == 0, "source: cancelled before it ran");
    gcd.quasar_dispatch_release(s);
}

void test_names() {
    u32 wrong = 0;
    for (u32 i = 0; i < gcd.COUNT; i++) {
        str n = gcd.name(i);
        if (libsystem.resolve(n) is some(a)) {
            if (a != gcd.address(i)) wrong++;
        } else {
            wrong++;
        }
    }
    check.that(wrong == 0, "names: each resolves through libSystem");
    check.that(gcd.name(gcd.COUNT).len == 0, "names: nothing past the end");
    check.that(gcd.lookup("_dispatch_frobnicate").is_none() && gcd.lookup("dispatch_async").is_none(), "names: others refused");
    check.str_eq(libsystem.provider("_dispatch_async").unwrap(), "Quasar: dispatch (objc/gcd.nc)", "provider");
    if (gcd.lookup("__dispatch_main_q") is some(m)) check.that(m == gcd.main_queue(), "names: the main queue's address");
}

int main(void) {
    test_time();
    test_queues();
    test_waits();
    test_sources();
    test_names();
    return check.finish("test_dispatch");
}
