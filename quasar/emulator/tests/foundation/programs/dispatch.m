/* Grand Central Dispatch (docs/FOUNDATION.md F5a), built with -fobjc-arc.
 * dispatch: the checks, printed in a fixed order (work on other threads
 * only counts or records; the main thread prints). dispatch stress N:
 * the ordering, group, barrier and semaphore checks N times. dispatch
 * sync-self, sync-main, leave, resume: misuse that stops the program
 * with a message, as on macOS. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <Foundation/Foundation.h>
#include <dispatch/dispatch.h>

int pthread_main_np(void);

static long add(long *p, long v) { return __sync_add_and_fetch(p, v); }
static unsigned long long now(void) { return dispatch_time(DISPATCH_TIME_NOW, 0); }

/* 1000 blocks on a serial queue run in order, one at a time. */
static int ordering(void) {
    dispatch_queue_t q = dispatch_queue_create("org.quasar.test.serial", DISPATCH_QUEUE_SERIAL);
    __block int next = 0;
    __block int wrong = 0;
    __block long active = 0;
    __block long most = 0;
    for (int i = 0; i < 1000; i++) {
        dispatch_async(q, ^{
            long a = add(&active, 1);
            if (a > most) most = a;
            if (next != i) wrong++;
            next++;
            add(&active, -1);
        });
    }
    __block int seen = 0;
    dispatch_sync(q, ^{ seen = next; });
    return seen == 1000 && wrong == 0 && most == 1;
}

/* 200 blocks on a concurrent queue in a group. */
static int group(void) {
    dispatch_queue_t q = dispatch_queue_create("org.quasar.test.concurrent", DISPATCH_QUEUE_CONCURRENT);
    dispatch_group_t g = dispatch_group_create();
    __block long n = 0;
    for (int i = 0; i < 200; i++) dispatch_group_async(g, q, ^{
        usleep(50);
        add(&n, 1);
    });
    /* A notify registered while the group is busy runs once it empties. */
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block long at_notify = -1;
    dispatch_group_notify(g, q, ^{
        at_notify = n;
        dispatch_semaphore_signal(done);
    });
    long r = dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    long w = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
    return r == 0 && n == 200 && w == 0 && at_notify == 200;
}

/* A barrier on a concurrent queue runs alone, after what came before it
 * and before what comes after. */
static int barrier(void) {
    dispatch_queue_t q = dispatch_queue_create("org.quasar.test.rw", DISPATCH_QUEUE_CONCURRENT);
    __block long active = 0;
    __block long before = 0;
    __block int bad = 0;
    __block long seen_before = -1;
    for (int i = 0; i < 50; i++) {
        dispatch_async(q, ^{
            add(&active, 1);
            usleep(200);
            add(&before, 1);
            add(&active, -1);
        });
    }
    dispatch_barrier_async(q, ^{
        if (active != 0) bad++;
        seen_before = before;
    });
    __block long after_saw = -1;
    dispatch_async(q, ^{ after_saw = seen_before; });
    dispatch_barrier_sync(q, ^{ if (active != 0) bad++; });
    /* A barrier on a free queue still keeps later work out until it ends. */
    __block long later = 0;
    dispatch_barrier_sync(q, ^{
        dispatch_async(q, ^{ later = 1; });
        usleep(5000);
        if (later != 0) bad++;
    });
    dispatch_barrier_sync(q, ^{});
    return bad == 0 && seen_before == 50 && after_saw == 50 && later == 1;
}

static int semaphores(void) {
    dispatch_semaphore_t s = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        usleep(2000);
        dispatch_semaphore_signal(s);
    });
    long a = dispatch_semaphore_wait(s, DISPATCH_TIME_FOREVER);
    unsigned long long t0 = now();
    long b = dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC));
    unsigned long long waited = now() - t0;
    dispatch_semaphore_t two = dispatch_semaphore_create(2);
    long c = dispatch_semaphore_wait(two, DISPATCH_TIME_NOW) | dispatch_semaphore_wait(two, DISPATCH_TIME_NOW);
    long d = dispatch_semaphore_wait(two, DISPATCH_TIME_NOW);
    long e = dispatch_semaphore_signal(two);
    return a == 0 && b != 0 && waited >= 20 * NSEC_PER_MSEC && c == 0 && d != 0 && e == 0;
}

static void checks(void) {
    printf("serial order: %s\n", ordering() ? "ok" : "WRONG");
    printf("group of 200: %s\n", group() ? "ok" : "WRONG");
    printf("barrier: %s\n", barrier() ? "ok" : "WRONG");
    printf("semaphores: %s\n", semaphores() ? "ok" : "WRONG");
}

static long once_runs = 0;
static void once_fn(void *ctx) { add((long *)ctx, 1); }

static void specific_dtor(void *ctx) { add((long *)ctx, 100); }
static long finalized = 0;
static void finalizer(void *ctx) { add(&finalized, (long)(size_t)ctx); }
static void apply_fn(void *ctx, size_t i) { add((long *)ctx, (long)i); }
static void tick_fn(void *ctx) { add((long *)ctx, 1); }

static void misuse(const char *what) {
    if (strcmp(what, "sync-self") == 0) {
        dispatch_queue_t q = dispatch_queue_create("org.quasar.test.self", NULL);
        dispatch_sync(q, ^{
            fprintf(stderr, "inside\n");
            dispatch_sync(q, ^{ printf("never\n"); });
        });
    } else if (strcmp(what, "sync-main") == 0) {
        dispatch_sync(dispatch_get_main_queue(), ^{ printf("never\n"); });
    } else if (strcmp(what, "leave") == 0) {
        dispatch_group_t g = dispatch_group_create();
        dispatch_group_enter(g);
        dispatch_group_leave(g);
        dispatch_group_leave(g);
    } else if (strcmp(what, "resume") == 0) {
        dispatch_queue_t q = dispatch_queue_create("org.quasar.test.resume", NULL);
        dispatch_resume(q);
    }
    printf("not stopped\n");
}

int main(int argc, char **argv) {
    if (argc > 2 && strcmp(argv[1], "stress") == 0) {
        int n = atoi(argv[2]);
        int bad = 0;
        for (int i = 0; i < n; i++) {
            @autoreleasepool {
                if (!ordering() || !group() || !barrier() || !semaphores()) bad++;
            }
        }
        printf("stress %d: %d wrong\n", n, bad);
        return bad != 0;
    }
    if (argc > 1) {
        misuse(argv[1]);
        return 0;
    }

    /* Objects, labels and the global queues. */
    dispatch_queue_t q = dispatch_queue_create("org.quasar.test.q", NULL);
    printf("queue class: %s, NSObject: %d\n", object_getClassName(q), [q isKindOfClass:[NSObject class]]);
    printf("label: %s\n", dispatch_queue_get_label(q));
    printf("NULL label: \"%s\"\n", dispatch_queue_get_label(dispatch_queue_create(NULL, NULL)));
    printf("main label: %s\n", dispatch_queue_get_label(dispatch_get_main_queue()));
    printf("global default: %s\n", dispatch_queue_get_label(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0)));
    printf("global user-initiated is high: %d\n",
           dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0) == dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0));
    printf("global 99 is nil: %d, flags 1 is nil: %d\n", dispatch_get_global_queue(99, 0) == nil, dispatch_get_global_queue(0, 1) == nil);
    printf("main queue on the main thread: %d\n", dispatch_get_current_queue() == dispatch_get_main_queue());
    printf("group and semaphore classes: %s %s\n", object_getClassName(dispatch_group_create()),
           object_getClassName(dispatch_semaphore_create(1)));
    printf("negative semaphore is nil: %d\n", dispatch_semaphore_create(-1) == nil);
    printf("non-timer source is nil: %d\n", dispatch_source_create((dispatch_source_type_t)(void *)&once_runs, 0, 0, q) == nil);

    /* Time. */
    unsigned long long t = dispatch_time(DISPATCH_TIME_NOW, 0);
    printf("time: now > 0: %d, +1s: %d, forever stays: %d, -: %d\n", t > 0,
           dispatch_time(t, NSEC_PER_SEC) - t == NSEC_PER_SEC, dispatch_time(DISPATCH_TIME_FOREVER, 5) == DISPATCH_TIME_FOREVER,
           dispatch_time(t, -1000) == t - 1000);
    dispatch_time_t w = dispatch_walltime(NULL, 0);
    printf("walltime: negative: %d, later is smaller: %d\n", (long long)w < 0, dispatch_walltime(NULL, NSEC_PER_SEC) < w);

    checks();

    /* dispatch_sync onto a concurrent queue from that queue, and onto
     * another serial queue from a serial queue. */
    dispatch_queue_t c = dispatch_queue_create("org.quasar.test.c", DISPATCH_QUEUE_CONCURRENT);
    __block int nested = 0;
    dispatch_sync(c, ^{ dispatch_sync(c, ^{ nested++; }); });
    dispatch_queue_t q2 = dispatch_queue_create("org.quasar.test.q2", NULL);
    dispatch_sync(q, ^{
        dispatch_sync(q2, ^{ nested++; });
        if (dispatch_get_current_queue() == q) nested++;
    });
    printf("nested sync: %d\n", nested);

    /* Once, from 8 threads at the same time. */
    static dispatch_once_t pred;
    dispatch_group_t g = dispatch_group_create();
    __block long block_once = 0;
    static dispatch_once_t pred2;
    for (int i = 0; i < 8; i++) {
        dispatch_group_async(g, dispatch_get_global_queue(0, 0), ^{
            dispatch_once_f(&pred, &once_runs, once_fn);
            dispatch_once(&pred2, ^{
                usleep(5000);
                add(&block_once, 1);
            });
        });
    }
    dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
    printf("once: %ld %ld, predicate %ld\n", once_runs, block_once, pred);

    /* Group wait with a timeout; enter and leave. */
    dispatch_group_t g2 = dispatch_group_create();
    dispatch_group_enter(g2);
    long timed = dispatch_group_wait(g2, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC));
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ dispatch_group_leave(g2); });
    long done = dispatch_group_wait(g2, DISPATCH_TIME_FOREVER);
    printf("group wait: timed out %d, then %ld\n", timed != 0, done);

    /* Apply: concurrent (any order), serial (in order). */
    long sum = 0;
    dispatch_apply_f(1000, dispatch_get_global_queue(0, 0), &sum, apply_fn);
    __block long order_bad = 0;
    __block long next = 0;
    dispatch_apply(100, q, ^(size_t i) {
        if ((long)i != next) order_bad++;
        next++;
    });
    __block long bsum = 0;
    dispatch_apply(64, DISPATCH_APPLY_AUTO, ^(size_t i) { add(&bsum, (long)i); });
    printf("apply: %ld, serial in order: %d, blocks: %ld\n", sum, order_bad == 0 && next == 100, bsum);

    /* After: not before the time. */
    dispatch_semaphore_t s = dispatch_semaphore_create(0);
    unsigned long long t0 = now();
    __block unsigned long long ran_at = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), q, ^{
        ran_at = now();
        dispatch_semaphore_signal(s);
    });
    long late = 0;
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_MSEC), q, &late, tick_fn);
    dispatch_after(DISPATCH_TIME_FOREVER, q, ^{ printf("never\n"); });
    dispatch_semaphore_wait(s, DISPATCH_TIME_FOREVER);
    dispatch_sync(q, ^{});
    printf("after: waited %d, function form %ld\n", ran_at - t0 >= 30 * NSEC_PER_MSEC, late);

    /* Specific data, context and finalizer. */
    static char key;
    long dtor = 0;
    dispatch_queue_set_specific(q, &key, &dtor, specific_dtor);
    __block void *inside = NULL;
    dispatch_sync(q, ^{ inside = dispatch_get_specific(&key); });
    printf("specific: inside %d, outside NULL %d, by queue %d\n", inside == &dtor, dispatch_get_specific(&key) == NULL,
           dispatch_queue_get_specific(q, &key) == &dtor);
    dispatch_queue_set_specific(q, &key, NULL, NULL);
    printf("specific removed: destructor %ld, now NULL %d\n", dtor, dispatch_queue_get_specific(q, &key) == NULL);
    @autoreleasepool {
        dispatch_queue_t f = dispatch_queue_create("org.quasar.test.final", NULL);
        dispatch_set_context(f, (void *)7);
        dispatch_set_finalizer_f(f, finalizer);
        printf("context: %ld\n", (long)dispatch_get_context(f));
        dispatch_async(f, ^{ usleep(1000); });
        f = nil;
    }
    for (int i = 0; i < 500 && finalized == 0; i++) usleep(1000);
    printf("finalizer: %ld\n", finalized);

    /* Suspend and resume. */
    dispatch_queue_t sq = dispatch_queue_create("org.quasar.test.suspend", NULL);
    dispatch_suspend(sq);
    __block long sran = 0;
    dispatch_async(sq, ^{ add(&sran, 1); });
    usleep(20000);
    long while_suspended = sran;
    dispatch_resume(sq);
    dispatch_sync(sq, ^{});
    printf("suspend: %ld then %ld\n", while_suspended, sran);

    /* A repeating timer: 5 firings, then cancelled; the cancel handler runs. */
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
    __block long fired = 0;
    __block unsigned long data = 0;
    dispatch_semaphore_t cancelled = dispatch_semaphore_create(0);
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), 5 * NSEC_PER_MSEC, 0);
    dispatch_source_set_event_handler(timer, ^{
        data += dispatch_source_get_data(timer);
        if (++fired == 5) dispatch_source_cancel(timer);
    });
    dispatch_source_set_cancel_handler(timer, ^{ dispatch_semaphore_signal(cancelled); });
    usleep(20000);
    long before_resume = fired;
    dispatch_resume(timer);
    dispatch_semaphore_wait(cancelled, DISPATCH_TIME_FOREVER);
    printf("timer: %ld before resume, fired %ld, data >= 5: %d, testcancel %ld\n", before_resume, fired, data >= 5,
           dispatch_source_testcancel(timer));
    dispatch_source_t one = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, NULL);
    long one_count = 0;
    dispatch_set_context(one, &one_count);
    dispatch_source_set_event_handler_f(one, tick_fn);
    dispatch_source_set_timer(one, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_MSEC), DISPATCH_TIME_FOREVER, 0);
    dispatch_resume(one);
    usleep(30000);
    printf("one-shot timer: %ld\n", one_count);
    dispatch_source_cancel(one);
    /* A resumed source the program no longer refers to keeps firing (the
     * system keeps it until it is cancelled). */
    static long orphan = 0;
    @autoreleasepool {
        dispatch_source_t o = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, NULL);
        dispatch_source_set_event_handler(o, ^{ add(&orphan, 1); });
        dispatch_source_set_timer(o, DISPATCH_TIME_NOW, 2 * NSEC_PER_MSEC, 0);
        dispatch_resume(o);
        o = nil;
    }
    usleep(30000);
    long o1 = orphan;
    usleep(30000);
    printf("released timer still fires: %d\n", o1 > 0 && orphan > o1);

    /* The main queue: work sent from other threads runs on the main thread,
     * in order, once dispatch_main runs it; a group notify on the main queue
     * ends the program. */
    dispatch_group_t last = dispatch_group_create();
    __block int main_order = 0;
    __block int on_main = 1;
    for (int i = 0; i < 20; i++) {
        dispatch_group_async(last, dispatch_get_global_queue(0, 0), ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!pthread_main_np()) on_main = 0;
                main_order++;
            });
        });
    }
    dispatch_group_wait(last, DISPATCH_TIME_FOREVER);
    /* dispatch_sync to the main queue from another thread runs on the
     * main thread, once dispatch_main runs. */
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        __block int sync_main = -1;
        dispatch_sync(dispatch_get_main_queue(), ^{ sync_main = pthread_main_np(); });
        dispatch_group_notify(last, dispatch_get_main_queue(), ^{
            printf("main queue: %d blocks, on the main thread: %d, sync on the main thread: %d\n", main_order, on_main, sync_main);
            exit(0);
        });
    });
    dispatch_main();
}
