/* NSOperation, NSBlockOperation and NSOperationQueue (docs/FOUNDATION.md
 * F5d). Written for Quasar's tests. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static void expect_raise(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

static NSMutableString *trace;
static void mark(NSString *s) {
    @synchronized (trace) { [trace appendString:s]; }
}
static NSString *traced(void) {
    @synchronized (trace) { return [trace copy]; }
}
static void reset(void) {
    @synchronized (trace) { [trace setString:@""]; }
}

@interface Counter : NSOperation
@property int ran;
@end
@implementation Counter
- (void)main { self.ran++; mark(@"C"); }
@end

int main(void) {
    @autoreleasepool {
        trace = [NSMutableString string];

        /* An operation started by hand. */
        Counter *c = [Counter new];
        printf("new: ready %d executing %d finished %d cancelled %d async %d\n", c.isReady, c.isExecuting, c.isFinished, c.isCancelled, c.isAsynchronous);
        __block int completed = 0;
        c.completionBlock = ^{ completed++; };
        [c start];
        printf("started: ran %d, finished %d, completion %d\n", c.ran, c.isFinished, completed);
        expect_raise("start again", ^{ [c start]; });

        NSBlockOperation *b = [NSBlockOperation blockOperationWithBlock:^{ mark(@"1"); }];
        [b addExecutionBlock:^{ mark(@"2"); }];
        printf("execution blocks: %lu\n", (unsigned long)b.executionBlocks.count);
        NSBlockOperation *dep = [NSBlockOperation blockOperationWithBlock:^{ mark(@"d"); }];
        [b addDependency:dep];
        printf("with a dependency: ready %d, dependencies %lu\n", b.isReady, (unsigned long)b.dependencies.count);
        expect_raise("start before ready", ^{ [b start]; });
        expect_raise("depend on itself", ^{ [b addDependency:b]; });
        [dep start];
        printf("dependency done: ready %d\n", b.isReady);
        [b start];
        printf("blocks in order: %s\n", traced().UTF8String);
        expect_raise("add a block when finished", ^{ [b addExecutionBlock:^{}]; });

        /* Cancelled before starting: finishes, main never runs. */
        Counter *k = [Counter new];
        [k cancel];
        [k start];
        printf("cancelled: ran %d, finished %d\n", k.ran, k.isFinished);
        Counter *blocked = [Counter new];
        [blocked addDependency:[Counter new]];
        printf("waiting on a dependency: ready %d;", blocked.isReady);
        [blocked cancel];
        printf(" cancelled: ready %d;", blocked.isReady);
        [blocked start];
        printf(" started: ran %d, finished %d\n", blocked.ran, blocked.isFinished);

        /* A queued operation waiting on one started by hand runs when it finishes. */
        NSOperationQueue *hq = [NSOperationQueue new];
        Counter *hand = [Counter new], *after = [Counter new];
        [after addDependency:hand];
        [hq addOperation:after];
        [NSThread sleepForTimeInterval:0.01];
        printf("queued behind a hand-started operation: ran %d;", after.ran);
        [hand start];
        for (int i = 0; i < 1000 && !after.isFinished; i++) [NSThread sleepForTimeInterval:0.002];
        printf(" after it finished: ran %d\n", after.ran);

        /* A queue: dependencies decide the order. */
        reset();
        NSOperationQueue *q = [NSOperationQueue new];
        q.name = @"work";
        NSBlockOperation *o1 = [NSBlockOperation blockOperationWithBlock:^{ mark(@"a"); }];
        NSBlockOperation *o2 = [NSBlockOperation blockOperationWithBlock:^{ mark(@"b"); }];
        NSBlockOperation *o3 = [NSBlockOperation blockOperationWithBlock:^{ mark(@"c"); }];
        [o3 addDependency:o2];
        [o2 addDependency:o1];
        [q addOperations:@[o3, o2, o1] waitUntilFinished:YES];
        [q waitUntilAllOperationsAreFinished];
        printf("dependencies: %s, name %s, count %lu\n", traced().UTF8String, q.name.UTF8String, (unsigned long)q.operationCount);
        expect_raise("enqueue a finished operation", ^{ [q addOperation:o1]; });

        /* One at a time, by priority while suspended. */
        reset();
        NSOperationQueue *serial = [NSOperationQueue new];
        serial.maxConcurrentOperationCount = 1;
        serial.suspended = YES;
        NSString *names[4] = {@"l", @"n", @"h", @"v"};
        NSOperationQueuePriority prios[4] = {NSOperationQueuePriorityLow, NSOperationQueuePriorityNormal, NSOperationQueuePriorityHigh, NSOperationQueuePriorityVeryHigh};
        for (int i = 0; i < 4; i++) {
            NSString *n = names[i];
            NSBlockOperation *o = [NSBlockOperation blockOperationWithBlock:^{ mark(n); }];
            o.queuePriority = prios[i];
            [serial addOperation:o];
        }
        [serial addOperationWithBlock:^{ mark(@"N"); }];
        printf("suspended: %d, queued %lu, ran \"%s\"\n", serial.isSuspended, (unsigned long)serial.operationCount, traced().UTF8String);
        serial.suspended = NO;
        [serial waitUntilAllOperationsAreFinished];
        printf("by priority, then in order: %s\n", traced().UTF8String);

        /* Concurrency limit: never more than 2 at once. */
        NSOperationQueue *two = [NSOperationQueue new];
        two.maxConcurrentOperationCount = 2;
        __block int now = 0, peak = 0, done = 0;
        NSObject *lk = [NSObject new];
        for (int i = 0; i < 12; i++) {
            [two addOperationWithBlock:^{
                @synchronized (lk) { now++; if (now > peak) peak = now; }
                [NSThread sleepForTimeInterval:0.003];
                @synchronized (lk) { now--; done++; }
            }];
        }
        [two waitUntilAllOperationsAreFinished];
        printf("limit 2: done %d, at most %d at once\n", done, peak);

        /* Default limit: many at once; on other threads; currentQueue. */
        NSOperationQueue *wide = [NSOperationQueue new];
        __block int onMain = 0, rightQueue = 0;
        __block int count = 0;
        for (int i = 0; i < 100; i++) {
            [wide addOperationWithBlock:^{
                @synchronized (lk) {
                    count++;
                    if ([NSThread isMainThread]) onMain++;
                    if ([NSOperationQueue currentQueue] == wide) rightQueue++;
                }
            }];
        }
        [wide waitUntilAllOperationsAreFinished];
        printf("100 operations: ran %d, on main %d, currentQueue right %d, default max %ld\n", count, onMain, rightQueue, (long)wide.maxConcurrentOperationCount);

        /* Cancel all: queued operations finish without running. */
        reset();
        NSOperationQueue *held = [NSOperationQueue new];
        held.suspended = YES;
        Counter *x = [Counter new], *y = [Counter new];
        [held addOperation:x];
        [held addOperation:y];
        [held cancelAllOperations];
        held.suspended = NO;
        [held waitUntilAllOperationsAreFinished];
        printf("cancelled in a queue: ran %d %d, finished %d %d, cancelled %d\n", x.ran, y.ran, x.isFinished, y.isFinished, y.isCancelled);

        /* A dependency on another queue's operation; waitUntilFinished. */
        NSBlockOperation *first = [NSBlockOperation blockOperationWithBlock:^{ [NSThread sleepForTimeInterval:0.01]; mark(@"F"); }];
        NSBlockOperation *second = [NSBlockOperation blockOperationWithBlock:^{ mark(@"S"); }];
        [second addDependency:first];
        reset();
        [two addOperation:second];
        [wide addOperation:first];
        [second waitUntilFinished];
        printf("across queues: %s\n", traced().UTF8String);

        /* The main queue runs on the main thread from the run loop. */
        NSOperationQueue *main_q = [NSOperationQueue mainQueue];
        __block int mainRan = 0, mainThread = 0;
        [main_q addOperationWithBlock:^{ mainRan = 1; mainThread = [NSThread isMainThread]; }];
        printf("main queue: kept %d, max %ld, ran before the run loop %d\n", main_q == [NSOperationQueue mainQueue], (long)main_q.maxConcurrentOperationCount, mainRan);
        while (!mainRan) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        printf("main queue: ran %d on the main thread %d; currentQueue on main %d\n", mainRan, mainThread, [NSOperationQueue currentQueue] == main_q);

        /* Notifications delivered through a queue (F5c's queue form). */
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        __block int viaQueue = 0, queueThread = 0;
        id token = [nc addObserverForName:@"Q" object:nil queue:wide usingBlock:^(NSNotification *n) {
            viaQueue++;
            queueThread = [NSOperationQueue currentQueue] == wide;
        }];
        [nc postNotificationName:@"Q" object:nil];
        printf("notification via a queue: %d, on it %d (the post waited)\n", viaQueue, queueThread);
        [nc removeObserver:token];
        __block int mainNote = 0;
        token = [nc addObserverForName:@"M" object:nil queue:main_q usingBlock:^(NSNotification *n) { mainNote = [NSThread isMainThread]; }];
        [nc postNotificationName:@"M" object:nil];
        printf("main-queue observer posted from main: %d\n", mainNote);
        [nc removeObserver:token];

        /* A queue released with work left still runs it. */
        __block int orphan = 0;
        NSCondition *cond = [NSCondition new];
        @autoreleasepool {
            NSOperationQueue *tmp = [NSOperationQueue new];
            [tmp addOperationWithBlock:^{
                [NSThread sleepForTimeInterval:0.01];
                [cond lock];
                orphan = 1;
                [cond signal];
                [cond unlock];
            }];
            tmp = nil;
        }
        [cond lock];
        while (!orphan) [cond wait];
        [cond unlock];
        printf("released queue finished its work: %d\n", orphan);

        expect_raise("add nil", ^{ [q addOperation:(NSOperation *)nil]; });
        expect_raise("negative limit", ^{ q.maxConcurrentOperationCount = -5; });
        expect_raise("nil block", ^{ [NSBlockOperation blockOperationWithBlock:(void (^)(void))nil]; });
        /* Work still queued at exit: the program ends cleanly. */
        NSOperationQueue *late = [NSOperationQueue new];
        for (int i = 0; i < 20; i++) [late addOperationWithBlock:^{ [NSThread sleepForTimeInterval:0.05]; }];
        printf("exiting with work queued\n");
    }
    return 0;
}
