/* The run loop waiting on file descriptors, CFFileDescriptor, and
 * dispatch read and write sources (docs/APPKIT.md A1), built with
 * -fobjc-arc. Prints in a fixed order: times are only compared with
 * generous limits, and work on other threads only records. */
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <Foundation/Foundation.h>

/* Darwin's value; the SDK's fcntl.h does not name fcntl's commands. */
#define F_GETFD 1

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

/* ---- CFFileDescriptor ---- */

static int calls;
static CFOptionFlags last_types;
static char got[64];
static void on_fd(CFFileDescriptorRef f, CFOptionFlags types, void *info) {
    calls++;
    last_types = types;
    record('C');
    if (info) (*(int *)info)++;
    if (types & kCFFileDescriptorReadCallBack) {
        size_t n = strlen(got);
        ssize_t r = read(CFFileDescriptorGetNativeDescriptor(f), got + n, 3);   /* only part of what is there */
        if (r > 0) got[n + r] = 0;
    }
}
static int retains, releases;
static const void *ctx_retain(const void *p) { retains++; return p; }
static void ctx_release(const void *p) { releases++; }
static void observe(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) {
    if (a == kCFRunLoopBeforeWaiting) record('W');
    if (a == kCFRunLoopAfterWaiting) record('A');
}
static int waits;
static void count_waits(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) { waits++; }
/* A source that signals itself each time it is performed keeps the run
 * loop from ever waiting. */
static CFRunLoopSourceRef busy;
static long busy_count;
static void busy_perform(void *info) {
    busy_count++;
    CFRunLoopSourceSignal(busy);
}

static void file_descriptors(void) {
    CFRunLoopRef rl = CFRunLoopGetCurrent();
    int before = 0;
    int p[2];
    pipe(p);
    int counter = 0;
    CFFileDescriptorContext ctx = {0, &counter, (void *(*)(void *))ctx_retain, (void (*)(void *))ctx_release, NULL};
    CFFileDescriptorRef f = CFFileDescriptorCreate(NULL, p[0], true, on_fd, &ctx);
    printf("type: %s, retained %d\n", CFGetTypeID(f) == CFFileDescriptorGetTypeID() && CFFileDescriptorGetTypeID() != CFRunLoopSourceGetTypeID() ? "own" : "shared", retains);
    CFFileDescriptorContext back = {0};
    CFFileDescriptorGetContext(f, &back);
    printf("descriptor %s, context info %s, valid %d\n", CFFileDescriptorGetNativeDescriptor(f) == p[0] ? "kept" : "lost", back.info == &counter ? "kept" : "lost", CFFileDescriptorIsValid(f));
    CFRunLoopSourceRef s = CFFileDescriptorCreateRunLoopSource(NULL, f, 0);
    CFRunLoopSourceRef s2 = CFFileDescriptorCreateRunLoopSource(NULL, f, 0);
    printf("sources: %s\n", s && s2 && s != s2 ? "two" : "?");
    CFRelease(s2);
    CFRunLoopAddSource(rl, s, kCFRunLoopDefaultMode);

    /* Not enabled: nothing is heard, even with data waiting. */
    write(p[1], "abcdefgh", 8);
    CFRunLoopRunResult r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
    printf("disabled: %s, calls %d\n", result(r), calls);

    /* Enabled: one callout; the type is then disabled, so data left
     * unread is not heard of again until it is enabled again. */
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    printf("enabled: %s, calls %d, types %lu, read \"%s\", info calls %d\n", result(r), calls, (unsigned long)last_types, got, counter);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    printf("after the callout: %s, calls %d\n", result(r), calls);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    printf("enabled again: %s, calls %d, read \"%s\"\n", result(r), calls, got);
    /* Drain the rest. */
    char rest[16];
    read(p[0], rest, sizeof rest);

    /* A sleeping run loop is woken by the descriptor, long before its
     * 10-second timer, and the observers see it wait and wake. */
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopBeforeWaiting | kCFRunLoopAfterWaiting, true, 0, observe, NULL);
    CFRunLoopAddObserver(rl, o, kCFRunLoopDefaultMode);
    int wfd = p[1];
    order_buf[0] = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{ write(wfd, "xyz", 3); });
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 10.0, true);
    CFAbsoluteTime took = CFAbsoluteTimeGetCurrent() - t0;
    printf("woken by the descriptor: %s, within 5 s %d, order %s\n", result(r), took < 5.0, strstr(order_buf, "WAC") ? "wait, wake, callout" : order_buf);
    CFRunLoopRemoveObserver(rl, o, kCFRunLoopDefaultMode);
    CFRelease(o);

    /* Enabled from another thread while the run loop already waits: the
     * run loop is woken to poll it. */
    CFFileDescriptorRef shared = f;
    order_buf[0] = 0;
    write(p[1], "e", 1);
    before = 0;
    int calls_before = calls;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{ CFFileDescriptorEnableCallBacks(shared, kCFFileDescriptorReadCallBack); });
    t0 = CFAbsoluteTimeGetCurrent();
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 10.0, true);
    took = CFAbsoluteTimeGetCurrent() - t0;
    printf("enabled from another thread: %s, within 5 s %d, new calls %d\n", result(r), took < 5.0, calls - calls_before);

    /* A run loop that never waits still sees the descriptor. */
    CFRunLoopSourceContext bc = {0};
    bc.perform = busy_perform;
    busy = CFRunLoopSourceCreate(NULL, 0, &bc);
    CFRunLoopAddSource(rl, busy, kCFRunLoopDefaultMode);
    CFRunLoopSourceSignal(busy);
    write(p[1], "b", 1);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    calls_before = calls;
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.2, false);
    printf("a busy run loop: %s, performed many times %d, new calls %d\n", result(r), busy_count > 100, calls - calls_before);
    CFRunLoopSourceInvalidate(busy);
    CFRelease(busy);

    /* Another mode does not poll the descriptor. */
    write(p[1], "q", 1);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    CFRunLoopTimerRef keep = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 100, 0, 0, 0, NULL, NULL);
    CFRunLoopAddTimer(rl, keep, OTHER);
    before = calls;
    CFRunLoopObserverRef ow = CFRunLoopObserverCreate(NULL, kCFRunLoopBeforeWaiting, true, 0, count_waits, NULL);
    CFRunLoopAddObserver(rl, ow, OTHER);
    waits = 0;
    r = CFRunLoopRunInMode(OTHER, 0.05, true);
    printf("in another mode: %s, new calls %d, waited once %d\n", result(r), calls - before, waits == 1);
    CFRunLoopRemoveObserver(rl, ow, OTHER);
    CFRelease(ow);
    /* The data is read elsewhere before the default mode runs again:
     * readiness seen while another mode ran must not be delivered late. */
    char q1 = 0;
    read(p[0], &q1, 1);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    printf("back in the default mode after the data was read: %s, new calls %d\n", result(r), calls - before);
    write(p[1], "q", 1);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    printf("new data in the default mode: %s, new calls %d\n", result(r), calls - before);
    CFRunLoopTimerInvalidate(keep);
    CFRelease(keep);

    /* Disabled again before the run loop looks: nothing. */
    write(p[1], "z", 1);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    CFFileDescriptorDisableCallBacks(f, kCFFileDescriptorReadCallBack);
    before = calls;
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    printf("enabled then disabled: %s, new calls %d\n", result(r), calls - before);

    /* Invalidation closes the descriptor (closeOnInvalidate) and takes the
     * source out of the run loop; a source in no run loop is invalid too. */
    CFRunLoopSourceRef idle = CFFileDescriptorCreateRunLoopSource(NULL, f, 0);
    CFFileDescriptorInvalidate(f);
    errno = 0;
    int fl = fcntl(p[0], F_GETFD);
    printf("invalidated: valid %d, source valid %d, in the run loop %d, descriptor closed %d (%s)\n", CFFileDescriptorIsValid(f), CFRunLoopSourceIsValid(s),
           CFRunLoopContainsSource(rl, s, kCFRunLoopDefaultMode), fl == -1, errno == EBADF ? "EBADF" : "?");
    printf("a source for it now: %s\n", CFFileDescriptorCreateRunLoopSource(NULL, f, 0) == NULL ? "NULL" : "made");
    CFRunLoopAddSource(rl, s, kCFRunLoopDefaultMode);
    printf("adding its old source: in the run loop %d\n", CFRunLoopContainsSource(rl, s, kCFRunLoopDefaultMode));
    CFRunLoopAddSource(rl, idle, kCFRunLoopDefaultMode);
    printf("a source made before and never added: valid %d, added %d\n", CFRunLoopSourceIsValid(idle), CFRunLoopContainsSource(rl, idle, kCFRunLoopDefaultMode));
    CFRelease(idle);
    CFRelease(s);
    CFRelease(f);
    printf("context released %d time(s)\n", releases);
    close(p[1]);

    /* Both types on one descriptor (/dev/null is readable and writable):
     * each callout reports only what fired since the last one. */
    int dn = open("/dev/null", O_RDWR);
    CFFileDescriptorRef both = CFFileDescriptorCreate(NULL, dn, true, on_fd, NULL);
    CFRunLoopSourceRef bs = CFFileDescriptorCreateRunLoopSource(NULL, both, 0);
    CFRunLoopAddSource(rl, bs, kCFRunLoopDefaultMode);
    CFFileDescriptorEnableCallBacks(both, kCFFileDescriptorWriteCallBack);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, true);
    unsigned long first_types = (unsigned long)last_types;
    CFFileDescriptorEnableCallBacks(both, kCFFileDescriptorReadCallBack);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, true);
    printf("both types: first %lu, then %lu\n", first_types, (unsigned long)last_types);
    CFFileDescriptorEnableCallBacks(both, kCFFileDescriptorReadCallBack | kCFFileDescriptorWriteCallBack);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, true);
    printf("both enabled: %lu\n", (unsigned long)last_types);
    CFFileDescriptorInvalidate(both);
    CFRelease(bs);
    CFRelease(both);

    /* Writing: a pipe with room is writable at once. */
    pipe(p);
    calls = 0;
    CFFileDescriptorRef w = CFFileDescriptorCreate(NULL, p[1], false, on_fd, NULL);
    CFRunLoopSourceRef ws = CFFileDescriptorCreateRunLoopSource(NULL, w, 5);
    CFRunLoopAddSource(rl, ws, kCFRunLoopDefaultMode);
    CFFileDescriptorEnableCallBacks(w, kCFFileDescriptorWriteCallBack);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, true);
    printf("writable: %s, calls %d, types %lu\n", result(r), calls, (unsigned long)last_types);
    /* The other end closed: reading the read end reports the end. */
    CFFileDescriptorInvalidate(w);
    printf("not closed on invalidation: %d\n", fcntl(p[1], F_GETFD) != -1);
    CFRelease(ws);
    CFRelease(w);
    close(p[1]);
    calls = 0;
    got[0] = 0;
    CFFileDescriptorRef e = CFFileDescriptorCreate(NULL, p[0], true, on_fd, NULL);
    CFRunLoopSourceRef es = CFFileDescriptorCreateRunLoopSource(NULL, e, 0);
    CFRunLoopAddSource(rl, es, kCFRunLoopDefaultMode);
    CFFileDescriptorEnableCallBacks(e, kCFFileDescriptorReadCallBack);
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, true);
    printf("end of input: %s, calls %d, read \"%s\"\n", result(r), calls, got);
    CFFileDescriptorInvalidate(e);
    CFRelease(es);
    CFRelease(e);

    /* Negative: a descriptor closed behind the object's back stops being
     * polled (a warning) instead of waking the run loop again and again. */
    pipe(p);
    CFFileDescriptorRef g = CFFileDescriptorCreate(NULL, p[0], false, on_fd, NULL);
    CFRunLoopSourceRef gs = CFFileDescriptorCreateRunLoopSource(NULL, g, 0);
    CFRunLoopAddSource(rl, gs, kCFRunLoopDefaultMode);
    CFFileDescriptorEnableCallBacks(g, kCFFileDescriptorReadCallBack);
    close(p[0]);
    close(p[1]);
    CFRunLoopObserverRef wo = CFRunLoopObserverCreate(NULL, kCFRunLoopBeforeWaiting, true, 0, count_waits, NULL);
    CFRunLoopAddObserver(rl, wo, kCFRunLoopDefaultMode);
    calls = 0;
    waits = 0;
    r = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.3, false);
    printf("closed behind its back: %s, calls %d, few waits %d\n", result(r), calls, waits < 20);
    CFRunLoopRemoveObserver(rl, wo, kCFRunLoopDefaultMode);
    CFRelease(wo);
    CFFileDescriptorInvalidate(g);
    CFRelease(gs);
    CFRelease(g);
    printf("a negative descriptor: %s\n", CFFileDescriptorCreate(NULL, -1, false, on_fd, NULL) == NULL ? "NULL" : "made");
}

/* ---- dispatch sources ---- */

static void dispatch_sources(void) {
    dispatch_queue_t q = dispatch_queue_create("descriptors", DISPATCH_QUEUE_SERIAL);
    int p[2];
    pipe(p);
    /* Reading until the end: the data is what can be read, then 0. */
    __block long total = 0;
    __block int events = 0;
    __block int zero_events = 0;
    static char text[64];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_source_t rs = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (unsigned long)p[0], 0, q);
    printf("read source: %s, handle %s\n", rs ? "made" : "NULL", dispatch_source_get_handle(rs) == (unsigned long)p[0] ? "kept" : "lost");
    int rfd = p[0];
    dispatch_source_set_event_handler(rs, ^{
        unsigned long n = dispatch_source_get_data(rs);
        events++;
        if (n == 0) zero_events++;
        char buf[64];
        ssize_t got_n = read(rfd, buf, sizeof buf - 1);
        if (got_n > 0) {
            buf[got_n] = 0;
            if (strlen(text) + (size_t)got_n < sizeof text) strcat(text, buf);
            total += got_n;
        } else {
            dispatch_source_cancel(rs);
        }
    });
    dispatch_source_set_cancel_handler(rs, ^{
        close(rfd);
        dispatch_semaphore_signal(done);
    });
    dispatch_resume(rs);
    int wfd = p[1];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        write(wfd, "hello ", 6);
        usleep(50000);
        write(wfd, "world", 5);
        usleep(50000);
        close(wfd);
    });
    long w = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    printf("read to the end: waited %s, \"%s\", %ld bytes, events at least 2 %d, the last with no data %d, cancelled %ld\n", w == 0 ? "ok" : "timed out", text, total,
           events >= 2, zero_events == 1, dispatch_source_testcancel(rs));

    /* The data is the number of bytes waiting. */
    pipe(p);
    write(p[1], "0123456789", 10);
    __block unsigned long first_data = 0;
    __block int calls_unread = 0;
    dispatch_semaphore_t seen = dispatch_semaphore_create(0);
    int rfd2 = p[0];
    dispatch_source_t ls = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (unsigned long)rfd2, 0, q);
    dispatch_source_set_event_handler(ls, ^{
        if (calls_unread == 0) first_data = dispatch_source_get_data(ls);
        /* Leaves the data unread: the handler is called again. */
        if (++calls_unread == 3) {
            dispatch_source_cancel(ls);
            dispatch_semaphore_signal(seen);
        }
    });
    dispatch_resume(ls);
    w = dispatch_semaphore_wait(seen, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    printf("data unread: waited %s, first data %lu, called again until cancelled %d\n", w == 0 ? "ok" : "timed out", first_data, calls_unread);

    /* Suspended: not called; resumed: called. */
    __block int suspended_calls = 0;
    dispatch_semaphore_t resumed = dispatch_semaphore_create(0);
    dispatch_source_t ss = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (unsigned long)rfd2, 0, q);
    dispatch_source_set_event_handler(ss, ^{
        suspended_calls++;
        char b[16];
        read(rfd2, b, sizeof b);
        dispatch_source_cancel(ss);
        dispatch_semaphore_signal(resumed);
    });
    usleep(100000);
    printf("not resumed: calls %d\n", suspended_calls);
    dispatch_resume(ss);
    w = dispatch_semaphore_wait(resumed, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    printf("resumed: waited %s, calls %d\n", w == 0 ? "ok" : "timed out", suspended_calls);
    close(p[0]);
    close(p[1]);

    /* Writing: the data is the room in the pipe. */
    pipe(p);
    __block unsigned long room = 0;
    dispatch_semaphore_t wrote = dispatch_semaphore_create(0);
    int wfd2 = p[1];
    dispatch_source_t ws = dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE, (unsigned long)wfd2, 0, q);
    dispatch_source_set_event_handler(ws, ^{
        room = dispatch_source_get_data(ws);
        write(wfd2, "x", 1);
        dispatch_source_cancel(ws);
        dispatch_semaphore_signal(wrote);
    });
    dispatch_resume(ws);
    w = dispatch_semaphore_wait(wrote, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    char one = 0;
    read(p[0], &one, 1);
    printf("write source: waited %s, room in the pipe %s, wrote '%c'\n", w == 0 ? "ok" : "timed out", room >= 4096 ? "at least 4096" : "too little", one);
    close(p[0]);
    close(p[1]);

    /* Refused: a closed descriptor, a mask, a handle that is no int. */
    printf("closed descriptor: %s\n", dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (unsigned long)p[0], 0, q) == NULL ? "NULL" : "made");
    pipe(p);
    printf("with a mask: %s\n", dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (unsigned long)p[0], 1, q) == NULL ? "NULL" : "made");
    printf("a handle past int: %s\n", dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE, 1UL << 40, 0, q) == NULL ? "NULL" : "made");
    close(p[0]);
    close(p[1]);
    /* An unknown type still gives NULL. */
    static const int fake = 0;
    printf("unknown type: %s\n", dispatch_source_create((dispatch_source_type_t)(void *)&fake, 0, 0, q) == NULL ? "NULL" : "made");
}

int main(void) {
    @autoreleasepool {
        OTHER = CFSTR("other");
        file_descriptors();
        dispatch_sources();
    }
    return 0;
}
