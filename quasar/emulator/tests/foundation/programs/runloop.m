/* CFRunLoop, NSRunLoop and NSTimer (docs/FOUNDATION.md F5b), built with
 * -fobjc-arc and -fobjc-exceptions. Prints in a fixed order; work on
 * other threads only records. */
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <Foundation/Foundation.h>

int pthread_main_np(void);
static long add(long *p, long v) { return __sync_add_and_fetch(p, v); }
static CFStringRef CUSTOM;
static CFStringRef OTHER;
static char order_buf[64];
static void record(char c) {
    size_t n = strlen(order_buf);
    if (n + 1 < sizeof order_buf) {
        order_buf[n] = c;
        order_buf[n + 1] = 0;
    }
}
static const char *result(CFRunLoopRunResult r) {
    switch (r) {
        case kCFRunLoopRunFinished: return "finished";
        case kCFRunLoopRunStopped: return "stopped";
        case kCFRunLoopRunTimedOut: return "timed out";
        case kCFRunLoopRunHandledSource: return "handled source";
        default: return "?";
    }
}
static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

static void tick(CFRunLoopTimerRef t, void *info) { record(*(char *)info); }

@interface Target : NSObject
@property long fired;
@property (strong) id seenInfo;
@end
static long targets_freed = 0;
@implementation Target
- (void)ping:(NSTimer *)t {
    self.fired++;
    self.seenInfo = t.userInfo;
    if (self.fired == 3) [t invalidate];
}
- (void)dealloc { targets_freed++; }
@end

/* A version-0 source's callbacks: info counts schedule, cancel, perform. */
static long counts[3];
static void src_schedule(void *info, CFRunLoopRef rl, CFStringRef mode) { add(&((long *)info)[0], 1); }
static void src_cancel(void *info, CFRunLoopRef rl, CFStringRef mode) { add(&((long *)info)[1], 1); }
static void src_perform(void *info) { add(&((long *)info)[2], 1); }

static char activities[256];
static void observe(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) {
    char c = a == kCFRunLoopEntry ? 'E' : a == kCFRunLoopBeforeTimers ? 'T' : a == kCFRunLoopBeforeSources ? 'S'
           : a == kCFRunLoopBeforeWaiting ? 'W' : a == kCFRunLoopAfterWaiting ? 'A' : a == kCFRunLoopExit ? 'X' : '?';
    size_t n = strlen(activities);
    if (n + 1 < sizeof activities) {
        activities[n] = c;
        activities[n + 1] = 0;
    }
}
static long once_observed = 0;
static void observe_once(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) { once_observed++; }

int main(void) {
    CUSTOM = CFSTR("org.quasar.custom");
    OTHER = CFSTR("org.quasar.other");
    CFRunLoopRef main_rl = CFRunLoopGetMain();
    printf("current is main: %d, NSRunLoop: %d %d\n", CFRunLoopGetCurrent() == main_rl,
           [NSRunLoop currentRunLoop] == [NSRunLoop mainRunLoop], [NSRunLoop currentRunLoop].getCFRunLoop == main_rl);
    printf("type ids differ: %d\n", CFRunLoopGetTypeID() != CFRunLoopTimerGetTypeID());

    /* An empty mode finishes at once; the main run loop's default mode is
     * never empty (the main queue), so it times out. */
    printf("empty mode: %s\n", result(CFRunLoopRunInMode(CUSTOM, 1.0, false)));
    printf("default mode on main: %s\n", result(CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false)));
    printf("runMode on an empty mode: %d\n", [[NSRunLoop currentRunLoop] runMode:(__bridge NSString *)CUSTOM beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]]);
    printf("no current mode outside a run: %d\n", CFRunLoopCopyCurrentMode(main_rl) == NULL);

    /* Three one-shot timers fire in date order; then the mode is empty. */
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    static char a = 'a', b = 'b', c = 'c';
    CFRunLoopTimerContext ca = {0, &a, NULL, NULL, NULL}, cb = {0, &b, NULL, NULL, NULL}, cc = {0, &c, NULL, NULL, NULL};
    CFRunLoopTimerRef ta = CFRunLoopTimerCreate(NULL, now + 0.03, 0, 0, 0, tick, &ca);
    CFRunLoopTimerRef tb = CFRunLoopTimerCreate(NULL, now + 0.01, 0, 0, 0, tick, &cb);
    CFRunLoopTimerRef tc = CFRunLoopTimerCreate(NULL, now + 0.02, 0, 0, 0, tick, &cc);
    CFRunLoopAddTimer(main_rl, ta, CUSTOM);
    CFRunLoopAddTimer(main_rl, tb, CUSTOM);
    CFRunLoopAddTimer(main_rl, tc, CUSTOM);
    printf("next fire is b: %d, contains: %d, other mode: %d\n", CFRunLoopGetNextTimerFireDate(main_rl, CUSTOM) == now + 0.01,
           CFRunLoopContainsTimer(main_rl, ta, CUSTOM), CFRunLoopContainsTimer(main_rl, ta, OTHER));
    CFRunLoopRunResult r = CFRunLoopRunInMode(CUSTOM, 5.0, false);
    printf("one-shot timers: %s, then %s; valid after: %d; repeats: %d\n", order_buf, result(r), CFRunLoopTimerIsValid(ta),
           CFRunLoopTimerDoesRepeat(ta));
    CFRelease(ta);
    CFRelease(tb);
    CFRelease(tc);

    /* Modes: a timer in another mode does not fire; in the common modes it
     * fires in the default mode, and in a mode once it is a common mode. */
    order_buf[0] = 0;
    CFRunLoopTimerRef tother = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 0, 0, 0, tick, &ca);
    CFRunLoopAddTimer(main_rl, tother, OTHER);
    CFRunLoopTimerRef tcommon = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 0, 0, 0, tick, &cb);
    CFRunLoopAddTimer(main_rl, tcommon, kCFRunLoopCommonModes);
    CFRunLoopTimerRef tcustom = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 0, 0, 0, tick, &cc);
    CFRunLoopAddTimer(main_rl, tcustom, CUSTOM);
    r = CFRunLoopRunInMode(CUSTOM, 0.05, false);
    printf("custom mode: fired \"%s\" (%s)\n", order_buf, result(r));
    order_buf[0] = 0;
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
    printf("default mode: fired \"%s\"\n", order_buf);
    CFRunLoopTimerSetNextFireDate(tcommon, CFAbsoluteTimeGetCurrent());
    printf("common timer valid after firing: %d\n", CFRunLoopTimerIsValid(tcommon));
    CFRunLoopTimerRef tcommon2 = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 0, 0, 0, tick, &cb);
    CFRunLoopAddTimer(main_rl, tcommon2, kCFRunLoopCommonModes);
    order_buf[0] = 0;
    CFRunLoopAddCommonMode(main_rl, CUSTOM);
    CFRunLoopRunInMode(CUSTOM, 0.02, false);
    printf("custom as a common mode: fired \"%s\"\n", order_buf);
    CFArrayRef modes = CFRunLoopCopyAllModes(main_rl);
    printf("modes include other: %d\n", CFArrayContainsValue(modes, CFRangeMake(0, CFArrayGetCount(modes)), OTHER));
    CFRelease(modes);
    CFRunLoopTimerInvalidate(tother);
    CFRelease(tother);
    CFRelease(tcommon);
    CFRelease(tcommon2);
    CFRelease(tcustom);
    printf("other mode now empty: %s\n", result(CFRunLoopRunInMode(OTHER, 0.01, false)));

    /* A repeating timer, with a handler block; it sees the current mode. */
    __block long reps = 0;
    __block int saw_mode = 0;
    CFRunLoopTimerRef rep = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent(), 0.005, 0, 0, ^(CFRunLoopTimerRef t) {
        CFStringRef m = CFRunLoopCopyCurrentMode(CFRunLoopGetCurrent());
        if (m && CFEqual(m, OTHER)) saw_mode = 1;
        if (m) CFRelease(m);
        if (++reps == 5) CFRunLoopTimerInvalidate(t);
    });
    CFRunLoopAddTimer(main_rl, rep, OTHER);
    r = CFRunLoopRunInMode(OTHER, 5.0, false);
    printf("repeating: %ld fires, %s, interval %.3f, saw its mode %d\n", reps, result(r), CFRunLoopTimerGetInterval(rep), saw_mode);
    CFRelease(rep);

    /* A timer that falls behind fires once, not once per missed interval. */
    __block long late = 0;
    CFRunLoopTimerRef behind = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent(), 0.01, 0, 0, ^(CFRunLoopTimerRef t) {
        late++;
    });
    CFRunLoopAddTimer(main_rl, behind, OTHER);
    usleep(55000);
    CFRunLoopRunInMode(OTHER, 0.0, false);
    printf("behind by 5 intervals: fired %ld, next is later than now: %d\n", late,
           CFRunLoopTimerGetNextFireDate(behind) > CFAbsoluteTimeGetCurrent());
    CFRunLoopTimerInvalidate(behind);
    CFRelease(behind);

    /* A timer belongs to one run loop. */
    __block int added_elsewhere = -1;
    CFRunLoopTimerRef mine = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 100, 0, 0, 0, tick, &ca);
    CFRunLoopAddTimer(main_rl, mine, OTHER);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        CFRunLoopRef worker = CFRunLoopGetCurrent();
        CFRunLoopAddTimer(worker, mine, OTHER);
        added_elsewhere = CFRunLoopContainsTimer(worker, mine, OTHER) + 2 * (worker != main_rl);
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    printf("timer in a second run loop: contained %d, other loop %d\n", added_elsewhere & 1, added_elsewhere >> 1);
    CFRunLoopTimerInvalidate(mine);
    CFRelease(mine);

    /* Version-0 sources: scheduled when added, performed when signalled,
     * cancelled when removed. */
    CFRunLoopSourceContext sc = {0, counts, NULL, NULL, NULL, NULL, NULL, src_schedule, src_cancel, src_perform};
    CFRunLoopSourceRef src = CFRunLoopSourceCreate(NULL, 0, &sc);
    CFRunLoopAddSource(main_rl, src, CUSTOM);
    printf("source: scheduled %ld, contained %d\n", counts[0], CFRunLoopContainsSource(main_rl, src, CUSTOM));
    r = CFRunLoopRunInMode(CUSTOM, 0.02, true);
    printf("not signalled: %s, performed %ld\n", result(r), counts[2]);
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        usleep(5000);
        CFRunLoopSourceSignal(src);
        CFRunLoopWakeUp(main_rl);
    });
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    r = CFRunLoopRunInMode(CUSTOM, 5.0, true);
    printf("signalled from another thread: %s, performed %ld, woken promptly %d\n", result(r), counts[2], CFAbsoluteTimeGetCurrent() - t0 < 2.0);
    CFRunLoopRemoveSource(main_rl, src, CUSTOM);
    printf("removed: cancelled %ld, contained %d\n", counts[1], CFRunLoopContainsSource(main_rl, src, CUSTOM));
    CFRunLoopAddSource(main_rl, src, CUSTOM);
    CFRunLoopSourceInvalidate(src);
    printf("invalidated: valid %d, cancelled %ld, signal ignored: ", CFRunLoopSourceIsValid(src), counts[1]);
    CFRunLoopSourceSignal(src);
    printf("%s\n", result(CFRunLoopRunInMode(CUSTOM, 0.01, true)));
    CFRelease(src);
    CFRunLoopSourceContext port = {1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL};
    printf("version-1 source is NULL: %d\n", CFRunLoopSourceCreate(NULL, 0, &port) == NULL);

    /* Observers: one pass that waits for a timer. */
    CFRunLoopObserverRef obs = CFRunLoopObserverCreate(NULL, kCFRunLoopAllActivities, true, 0, observe, NULL);
    CFRunLoopObserverRef once = CFRunLoopObserverCreate(NULL, kCFRunLoopEntry | kCFRunLoopExit, false, 0, observe_once, NULL);
    CFRunLoopAddObserver(main_rl, obs, OTHER);
    CFRunLoopAddObserver(main_rl, once, OTHER);
    CFRunLoopTimerRef wake = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 0.02, 0, 0, 0, tick, &ca);
    CFRunLoopAddTimer(main_rl, wake, OTHER);
    r = CFRunLoopRunInMode(OTHER, 5.0, false);
    size_t n = strlen(activities);
    printf("observer: starts %.3s, waits %d, ends %c, %s; one-shot called %ld, valid %d\n", activities,
           strstr(activities, "WA") != NULL, n ? activities[n - 1] : '-', result(r), once_observed, CFRunLoopObserverIsValid(once));
    CFRunLoopRemoveObserver(main_rl, obs, OTHER);
    printf("observer removed: contained %d, activities %lu\n", CFRunLoopContainsObserver(main_rl, obs, OTHER),
           (unsigned long)CFRunLoopObserverGetActivities(obs));
    CFRelease(obs);
    CFRelease(once);
    CFRelease(wake);

    /* Stop: from another thread while running; before a run. */
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{ CFRunLoopStop(main_rl); });
    t0 = CFAbsoluteTimeGetCurrent();
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 10.0, false);
    printf("stopped from another thread: %s, promptly %d\n", result(r), CFAbsoluteTimeGetCurrent() - t0 < 5.0);
    __block int queued_ran = 0;
    dispatch_async(dispatch_get_main_queue(), ^{ queued_ran = 1; });
    CFRunLoopStop(main_rl);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 10.0, false);
    printf("stopped before running: %s, nothing run %d\n", result(r), queued_ran == 0);

    /* The main queue runs in the main run loop, in order. The blocks are
     * queued from another thread through a serial queue, so the order in
     * which they reach the main queue is fixed (queuing them from the
     * global queue after staggered sleeps made the order depend on when
     * its workers started). */
    __block int main_order = 0, main_bad = 0, main_thread = 1;
    dispatch_queue_t feeder = dispatch_queue_create("feeder", DISPATCH_QUEUE_SERIAL);
    for (int i = 0; i < 10; i++) {
        dispatch_async(feeder, ^{
            usleep(500);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (main_order != i) main_bad++;
                if (!pthread_main_np()) main_thread = 0;
                main_order++;
            });
        });
    }
    while (main_order < 10) [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:5]];
    printf("main queue in the run loop: %d blocks, out of order %d, on the main thread %d\n", main_order, main_bad, main_thread);
    __block int one = 0;
    dispatch_async(dispatch_get_main_queue(), ^{ one = 1; });
    BOOL ran = [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:5]];
    printf("runMode returns after a main-queue block: %d %d\n", ran, one);

    /* Blocks performed by the run loop. */
    __block int performed = 0;
    CFRunLoopPerformBlock(main_rl, CUSTOM, ^{ performed += 1; });
    CFRunLoopPerformBlock(main_rl, OTHER, ^{ performed += 10; });
    r = CFRunLoopRunInMode(CUSTOM, 0.01, true);
    printf("perform block: %d (%s); the other mode's waits\n", performed, result(r));
    [[NSRunLoop mainRunLoop] performInModes:@[ (__bridge NSString *)OTHER ] block:^{ performed += 100; }];
    CFRunLoopRunInMode(OTHER, 0.01, true);
    printf("both ran: %d\n", performed);
    [[NSRunLoop mainRunLoop] performBlock:^{ performed += 1000; }];
    [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
    printf("performBlock in the default mode: %d\n", performed);

    /* NSTimer: target and selector, with user info. */
    @autoreleasepool {
        Target *t = [Target new];
        NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.005 target:t selector:@selector(ping:) userInfo:@"info" repeats:YES];
        printf("NSTimer is a CFRunLoopTimer: %d, valid %d, interval %.3f, user info %s\n",
               CFGetTypeID((__bridge CFTypeRef)timer) == CFRunLoopTimerGetTypeID(), timer.valid, timer.timeInterval,
               [timer.userInfo UTF8String]);
        t = nil;
        while (timer.valid) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        printf("target freed after invalidation: %ld\n", targets_freed);
    }
    @autoreleasepool {
        __block int fires = 0;
        NSTimer *bt = [NSTimer timerWithTimeInterval:0.002 repeats:NO block:^(NSTimer *timer) { fires++; }];
        printf("block timer: interval %.3f (one-shot)\n", bt.timeInterval);
        [[NSRunLoop currentRunLoop] addTimer:bt forMode:NSRunLoopCommonModes];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        printf("block timer fired %d, valid %d\n", fires, bt.valid);
        NSTimer *ft = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:100] interval:0 repeats:NO block:^(NSTimer *timer) { fires += 10; }];
        [ft fire];
        printf("fire: %d, one-shot invalidated %d\n", fires, !ft.valid);
        NSTimer *later = [NSTimer timerWithTimeInterval:100 repeats:YES block:^(NSTimer *timer) { fires += 100; }];
        [[NSRunLoop currentRunLoop] addTimer:later forMode:NSDefaultRunLoopMode];
        [later fire];
        printf("fire a repeating timer: %d, still valid %d\n", fires, later.valid);
        later.fireDate = [NSDate dateWithTimeIntervalSinceNow:0.002];
        later.tolerance = 0.5;
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
        printf("after setFireDate: %d, tolerance %.1f, limit date set %d\n", fires, later.tolerance,
               [[NSRunLoop currentRunLoop] limitDateForMode:NSDefaultRunLoopMode] != nil);
        [later invalidate];
        NSTimer *zero = [NSTimer timerWithTimeInterval:0 repeats:YES block:^(NSTimer *timer) {}];
        printf("repeating with interval 0: %.4f\n", zero.timeInterval);
        [zero invalidate];
    }
    raises("addTimer:nil", ^{ [[NSRunLoop currentRunLoop] addTimer:(NSTimer *)nil forMode:NSDefaultRunLoopMode]; });
    raises("nil target", ^{ [NSTimer scheduledTimerWithTimeInterval:1 target:(id)nil selector:@selector(ping:) userInfo:nil repeats:NO]; });
    raises("nil block", ^{ [NSTimer timerWithTimeInterval:1 repeats:NO block:(void (^)(NSTimer *))nil]; });

    /* A run loop on another thread. */
    __block int worker_fires = 0;
    __block int worker_result = 0;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSRunLoop *rl = [NSRunLoop currentRunLoop];
        [NSTimer scheduledTimerWithTimeInterval:0.002 repeats:NO block:^(NSTimer *timer) { worker_fires++; }];
        worker_result = [rl runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        worker_result = worker_result * 10 + [rl runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        worker_result += 100 * (rl != [NSRunLoop mainRunLoop]);
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    printf("worker run loop: its own %d, fired %d, runMode %d then %d\n", worker_result / 100, worker_fires, worker_result / 10 % 10, worker_result % 10);
    return 0;
}
