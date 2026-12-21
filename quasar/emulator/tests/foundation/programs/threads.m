/* Notifications, threads, locks and performSelector (docs/FOUNDATION.md
 * F5c). Written for Quasar's tests. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>


static char log_buf[256];
static void note_(const char *s) {
    if (strlen(log_buf) + strlen(s) + 1 < sizeof log_buf) strcat(log_buf, s);
}
static void expect_raise(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

@interface Watcher : NSObject
@property (copy) NSString *tag;
@property int count;
@property (strong) NSNotification *last;
@property (weak) Watcher *victim;
@property (strong) NSNotificationCenter *center;
@end
@implementation Watcher
- (void)seen:(NSNotification *)n {
    self.count++;
    self.last = n;
    note_(self.tag.UTF8String);
}
- (void)removeVictim:(NSNotification *)n {
    note_(self.tag.UTF8String);
    if (self.victim) [self.center removeObserver:self.victim];
}
- (void)addLate:(NSNotification *)n {
    note_(self.tag.UTF8String);
    [self.center addObserver:self.victim selector:@selector(seen:) name:n.name object:nil];
}
@end

@interface MyNote : NSNotification
@end
@implementation MyNote {
    NSString *_n;
}
- (instancetype)initNamed:(NSString *)n {
    _n = [n copy];
    return self;
}
- (NSString *)name { return _n; }
- (id)object { return nil; }
- (NSDictionary *)userInfo { return @{@"k": @"v"}; }
@end

static int deallocs;
@interface Dying : NSObject
@end
@implementation Dying
- (void)seen:(NSNotification *)n { note_("D"); }
- (void)dealloc { deallocs++; }
@end

static void notifications(void) {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    printf("default center is kept: %d\n", nc == [NSNotificationCenter defaultCenter]);
    NSObject *sender = [NSObject new], *other = [NSObject new];
    NSNotification *n = [NSNotification notificationWithName:@"A" object:sender userInfo:@{@"x": @1}];
    printf("notification: %s, object %d, info %s\n", n.name.UTF8String, n.object == sender, [n.userInfo[@"x"] description].UTF8String);

    Watcher *a = [Watcher new], *b = [Watcher new], *all = [Watcher new];
    a.tag = @"a"; b.tag = @"b"; all.tag = @"*";
    [nc addObserver:a selector:@selector(seen:) name:@"A" object:nil];
    [nc addObserver:b selector:@selector(seen:) name:@"A" object:sender];
    [nc addObserver:all selector:@selector(seen:) name:nil object:sender];
    log_buf[0] = 0;
    [nc postNotificationName:@"A" object:sender userInfo:@{@"y": @2}];
    [nc postNotificationName:@"A" object:other];
    [nc postNotificationName:@"B" object:sender];
    [nc postNotificationName:@"B" object:other];
    printf("delivered in order: %s; a %d b %d any %d\n", log_buf, a.count, b.count, all.count);
    printf("b saw the user info: %s, object %d\n", [b.last.userInfo[@"y"] description].UTF8String, b.last.object == sender);

    [nc removeObserver:a name:@"B" object:nil];
    log_buf[0] = 0;
    [nc postNotificationName:@"A" object:sender];
    printf("removing another name leaves it: %s\n", log_buf);
    [nc removeObserver:b name:@"A" object:other];
    [nc removeObserver:b name:@"A" object:sender];
    [nc removeObserver:all];
    log_buf[0] = 0;
    [nc postNotificationName:@"A" object:sender];
    printf("after removals: %s\n", log_buf);
    [nc removeObserver:a];

    /* The block form, with a token. */
    __block int blocks = 0;
    id token = [nc addObserverForName:@"C" object:nil queue:nil usingBlock:^(NSNotification *note) {
        blocks++;
        note_(note.name.UTF8String);
    }];
    log_buf[0] = 0;
    [nc postNotification:[NSNotification notificationWithName:@"C" object:nil]];
    [nc removeObserver:token];
    [nc postNotificationName:@"C" object:nil];
    printf("block observer: %d (%s), token %d\n", blocks, log_buf, token != nil);

    /* An observer freed without being removed is skipped. */
    @autoreleasepool {
        Dying *d = [Dying new];
        [nc addObserver:d selector:@selector(seen:) name:@"D" object:nil];
        d = nil;
    }
    log_buf[0] = 0;
    [nc postNotificationName:@"D" object:nil];
    printf("freed observer: deallocs %d, called \"%s\"\n", deallocs, log_buf);

    /* Removed during delivery: not called; added during delivery: not called. */
    Watcher *first = [Watcher new], *second = [Watcher new], *late = [Watcher new];
    first.tag = @"1"; second.tag = @"2"; late.tag = @"L";
    first.center = nc; first.victim = second;
    [nc addObserver:first selector:@selector(removeVictim:) name:@"E" object:nil];
    [nc addObserver:second selector:@selector(seen:) name:@"E" object:nil];
    log_buf[0] = 0;
    [nc postNotificationName:@"E" object:nil];
    printf("removed while delivering: %s\n", log_buf);
    [nc removeObserver:first];
    first.victim = late;
    [nc addObserver:first selector:@selector(addLate:) name:@"F" object:nil];
    log_buf[0] = 0;
    [nc postNotificationName:@"F" object:nil];
    printf("added while delivering: %s;", log_buf);
    log_buf[0] = 0;
    [nc postNotificationName:@"F" object:nil];
    printf(" next post: %s\n", log_buf);
    [nc removeObserver:first];
    [nc removeObserver:late];

    /* A subclass of NSNotification is delivered as itself. */
    Watcher *sub = [Watcher new];
    sub.tag = @"s";
    [nc addObserver:sub selector:@selector(seen:) name:@"G" object:nil];
    [nc postNotification:[[MyNote alloc] initNamed:@"G"]];
    printf("subclass: %d, is MyNote %d, info %s\n", sub.count, [sub.last isKindOfClass:[MyNote class]], [sub.last.userInfo[@"k"] UTF8String]);
    [nc removeObserver:sub];

    /* Centers are separate. */
    NSNotificationCenter *mine = [NSNotificationCenter new];
    Watcher *w = [Watcher new];
    w.tag = @"m";
    [mine addObserver:w selector:@selector(seen:) name:@"H" object:nil];
    [nc postNotificationName:@"H" object:nil];
    [mine postNotificationName:@"H" object:nil];
    printf("own center: %d\n", w.count);
    [mine removeObserver:w];

    expect_raise("post a nil name", ^{ [nc postNotificationName:(NSString *)nil object:nil]; });
    expect_raise("observe with no selector", ^{ [nc addObserver:w selector:(SEL)0 name:@"H" object:nil]; });
    expect_raise("post nil", ^{ [nc postNotification:(NSNotification *)nil]; });
}

/* ---- threads ---- */

@interface Worker : NSObject
@property (strong) NSCondition *cond;
@property int done;
@property (strong) NSThread *seen;
@property (copy) NSString *seenName;
@property int onMain;
@property (strong) id arg;
@end
@implementation Worker
- (void)run:(id)arg {
    [self.cond lock];
    self.seen = [NSThread currentThread];
    self.seenName = [NSThread currentThread].name;
    self.onMain = [NSThread isMainThread];
    self.arg = arg;
    [NSThread currentThread].threadDictionary[@"k"] = @"worker";
    self.done = 1;
    [self.cond signal];
    [self.cond unlock];
}
- (void)waitDone {
    [self.cond lock];
    while (!self.done) [self.cond wait];
    [self.cond unlock];
}
@end

@interface Sub : NSThread
@property int ran;
@end
@implementation Sub
- (void)main { self.ran = 1; }
@end

static int multi_posts, exit_posts;
static NSObject *exit_lock;
static char order[8];
static void wait_finished(NSThread *t) {
    for (int i = 0; i < 500 && !t.isFinished; i++) [NSThread sleepForTimeInterval:0.002];
}

static void threads(void) {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    exit_lock = [NSObject new];
    printf("main: %d %d %d\n", [NSThread isMainThread], [NSThread currentThread] == [NSThread mainThread], [NSThread mainThread].isMainThread);
    printf("multithreaded before: %d\n", [NSThread isMultiThreaded]);
    id t1 = [nc addObserverForName:NSWillBecomeMultiThreadedNotification object:nil queue:nil usingBlock:^(NSNotification *n) { multi_posts++; }];
    __block NSThread *exited = nil;
    id t2 = [nc addObserverForName:NSThreadWillExitNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        @synchronized (exit_lock) { exit_posts++; exited = n.object; }
    }];

    Worker *w = [Worker new];
    w.cond = [NSCondition new];
    NSObject *arg = [NSObject new];
    NSThread *t = [[NSThread alloc] initWithTarget:w selector:@selector(run:) object:arg];
    t.name = @"worker one";
    printf("before start: executing %d finished %d, stack %lu\n", t.isExecuting, t.isFinished, (unsigned long)t.stackSize);
    [t start];
    [w waitDone];
    wait_finished(t);
    printf("ran: on its thread %d, named \"%s\", main %d, argument %d\n", w.seen == t, w.seenName.UTF8String, w.onMain, w.arg == arg);
    printf("after: finished %d, executing %d, multithreaded %d (posted %d)\n", t.isFinished, t.isExecuting, [NSThread isMultiThreaded], multi_posts);
    @synchronized (exit_lock) { printf("exit notification: %d, for it %d\n", exit_posts, exited == t); }
    printf("its dictionary: %s; main's: %lu\n", [t.threadDictionary[@"k"] UTF8String], (unsigned long)[NSThread mainThread].threadDictionary.count);
    expect_raise("start again", ^{ [t start]; });

    Sub *s = [Sub new];
    [s start];
    wait_finished(s);
    printf("subclass main: %d\n", s.ran);

    __block int detached = 0;
    NSCondition *c = [NSCondition new];
    [NSThread detachNewThreadWithBlock:^{
        [c lock];
        detached = [NSThread isMainThread] ? -1 : 1;
        [c signal];
        [c unlock];
    }];
    [c lock];
    while (!detached) [c wait];
    [c unlock];
    printf("detached block: %d\n", detached);

    __block int after_exit = 0;
    NSThread *ex = [[NSThread alloc] initWithBlock:^{
        [NSThread exit];
        after_exit = 1;
    }];
    [ex start];
    wait_finished(ex);
    printf("exit: finished %d, code after it ran %d\n", ex.isFinished, after_exit);

    NSThread *big = [[NSThread alloc] initWithBlock:^{}];
    big.stackSize = 1000000;
    printf("stack size rounded: %lu\n", (unsigned long)big.stackSize);
    [big cancel];
    printf("cancelled: %d\n", big.isCancelled);
    [big start];
    wait_finished(big);

    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    [NSThread sleepForTimeInterval:0.02];
    [NSThread sleepUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    printf("slept at least 30 ms: %d\n", CFAbsoluteTimeGetCurrent() - t0 >= 0.029);
    printf("became multithreaded once, after five threads: %d\n", multi_posts);
    [nc removeObserver:t1];
    [nc removeObserver:t2];
}

/* ---- locks ---- */

static void locks(void) {
    NSLock *l = [NSLock new];
    l.name = @"the lock";
    printf("lock: try %d, try again %d, name %s\n", [l tryLock], [l tryLock], l.name.UTF8String);
    __block int got = -1;
    NSThread *t = [[NSThread alloc] initWithBlock:^{ got = [l lockBeforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]]; }];
    [t start];
    wait_finished(t);
    printf("held elsewhere: lockBeforeDate %d\n", got);
    [l unlock];
    [l unlock]; /* warns */

    NSRecursiveLock *r = [NSRecursiveLock new];
    [r lock];
    [r lock];
    printf("recursive: try %d\n", [r tryLock]);
    [r unlock]; [r unlock]; [r unlock];
    t = [[NSThread alloc] initWithBlock:^{ got = [r tryLock]; if (got) [r unlock]; }];
    [t start];
    wait_finished(t);
    printf("recursive released: %d\n", got);

    /* Four threads add under the lock. */
    __block long total = 0;
    __block int finished = 0;
    NSCondition *c = [NSCondition new];
    for (int i = 0; i < 4; i++) {
        [NSThread detachNewThreadWithBlock:^{
            for (int k = 0; k < 20000; k++) {
                [l lock];
                total++;
                [l unlock];
            }
            [c lock];
            finished++;
            [c broadcast];
            [c unlock];
        }];
    }
    [c lock];
    while (finished < 4) [c wait];
    [c unlock];
    printf("counted under NSLock: %ld\n", total);

    /* NSCondition: producer and consumer; a wait that times out. */
    NSMutableArray *items = [NSMutableArray array];
    __block int consumed = 0;
    [NSThread detachNewThreadWithBlock:^{
        for (int i = 0; i < 100; i++) {
            [c lock];
            while (items.count == 0) [c wait];
            [items removeObjectAtIndex:0];
            consumed++;
            [c broadcast];
            [c unlock];
        }
    }];
    for (int i = 0; i < 100; i++) {
        [c lock];
        [items addObject:@(i)];
        [c signal];
        [c unlock];
    }
    [c lock];
    while (consumed < 100) [c wait];
    BOOL woke = [c waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    [c unlock];
    printf("condition: consumed %d, timed wait %d\n", consumed, woke);

    /* NSConditionLock: steps in order across threads. */
    NSConditionLock *cl = [[NSConditionLock alloc] initWithCondition:0];
    __block int pos = 0;
    for (int step = 3; step >= 1; step--) {
        [NSThread detachNewThreadWithBlock:^{
            [cl lockWhenCondition:step];
            order[pos++] = (char)('0' + step);
            [cl unlockWithCondition:step + 1];
        }];
    }
    printf("condition lock: try 1 %d, try any %d", [cl tryLockWhenCondition:1], [cl tryLock]);
    [cl unlockWithCondition:1];
    [cl lockWhenCondition:4];
    printf(", order %s, condition %ld", order, (long)cl.condition);
    [cl unlock];
    printf(", timed %d\n", [cl lockWhenCondition:9 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]]);
    [cl unlock]; /* warns: not locked */
}

/* ---- performSelector ---- */

@interface Performer : NSObject
@property (strong) NSMutableString *trace;
@property int onMain;
@property int done;
@property (strong) NSThread *where;
@end
@implementation Performer
- (instancetype)init {
    self = [super init];
    _trace = [NSMutableString string];
    return self;
}
- (void)mark:(NSString *)s {
    @synchronized (self) {
        [self.trace appendString:s ?: @"-"];
        self.onMain = [NSThread isMainThread];
        self.where = [NSThread currentThread];
    }
}
- (void)stop:(id)unused { self.done = 1; }
@end

static void performing(void) {
    Performer *p = [Performer new];
    [p performSelector:@selector(mark:) withObject:@"a" afterDelay:0.01];
    [p performSelector:@selector(mark:) withObject:@"b" afterDelay:0.01];
    [p performSelector:@selector(mark:) withObject:[@"c" mutableCopy] afterDelay:0.01];
    [NSObject cancelPreviousPerformRequestsWithTarget:p selector:@selector(mark:) object:@"c"];
    printf("not yet: \"%s\"\n", p.trace.UTF8String);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    printf("after a delay: \"%s\"\n", p.trace.UTF8String);
    Performer *other = [Performer new];
    [p performSelector:@selector(mark:) withObject:@"x" afterDelay:0.0];
    [other performSelector:@selector(mark:) withObject:@"o" afterDelay:0.0];
    [NSObject cancelPreviousPerformRequestsWithTarget:p];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    printf("all cancelled: \"%s\"; another target's kept: \"%s\"\n", p.trace.UTF8String, other.trace.UTF8String);

    [p.trace setString:@""];
    [p performSelectorOnMainThread:@selector(mark:) withObject:@"m" waitUntilDone:YES];
    printf("on the main thread from it, waiting: \"%s\"\n", p.trace.UTF8String);

    /* From another thread to the main thread: not waiting, then waiting. */
    [p.trace setString:@""];
    __block int returned = 0;
    __block NSString *seen_at_return = nil;
    [NSThread detachNewThreadWithBlock:^{
        [p performSelectorOnMainThread:@selector(mark:) withObject:@"1" waitUntilDone:NO];
        [p performSelectorOnMainThread:@selector(mark:) withObject:@"2" waitUntilDone:YES];
        @synchronized (p) { seen_at_return = [p.trace copy]; }
        returned = 1;
    }];
    while (!returned) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    printf("to the main thread: \"%s\", on main %d, seen when the wait returned \"%s\"\n", p.trace.UTF8String, p.onMain, seen_at_return.UTF8String);

    /* To a thread running its run loop. */
    [p.trace setString:@""];
    __block NSThread *worker = nil;
    NSCondition *ready = [NSCondition new];
    worker = [[NSThread alloc] initWithBlock:^{
        NSTimer *keep = [NSTimer scheduledTimerWithTimeInterval:1000 repeats:NO block:^(NSTimer *x) {}];
        [ready lock];
        [ready signal];
        [ready unlock];
        while (!p.done) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        [keep invalidate];
    }];
    [ready lock];
    [worker start];
    [ready wait];
    [ready unlock];
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    [p performSelector:@selector(mark:) onThread:worker withObject:@"w" waitUntilDone:YES];
    printf("on a worker thread: \"%s\", there %d, woken promptly %d\n", p.trace.UTF8String, p.where == worker, CFAbsoluteTimeGetCurrent() - t0 < 0.5);
    [p performSelector:@selector(stop:) onThread:worker withObject:nil waitUntilDone:NO];
    wait_finished(worker);
    printf("worker stopped: %d\n", worker.isFinished);

    [p.trace setString:@""];
    [p performSelectorInBackground:@selector(mark:) withObject:@"g"];
    for (int i = 0; i < 500; i++) {
        @synchronized (p) { if (p.trace.length) break; }
        [NSThread sleepForTimeInterval:0.002];
    }
    printf("in the background: \"%s\", on main %d\n", p.trace.UTF8String, p.onMain);
    expect_raise("perform on a nil thread", ^{ [p performSelector:@selector(mark:) onThread:(NSThread *)nil withObject:nil waitUntilDone:NO]; });
}

int main(void) {
    @autoreleasepool {
        notifications();
        threads();
        locks();
        performing();
    }
    return 0;
}
