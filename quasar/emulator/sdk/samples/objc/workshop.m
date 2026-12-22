/* A workshop's jobs with F5 and F6's Foundation classes, under ARC
 * (docs/FOUNDATION.md F5, F6): an NSOperationQueue with dependencies, a
 * dispatch group, an NSTimer in the run loop, NSNotificationCenter,
 * key-value coding with collection operators, key-value observing,
 * NSPredicate and NSUndoManager.
 *
 *   quasar-cc -fobjc-arc -o workshop workshop.m -framework Foundation -lobjc
 *   quasar run ./workshop */
#include <stdio.h>
#include <Foundation/Foundation.h>

@interface Job : NSObject
@property (copy) NSString *name;
@property NSInteger hours;
@property BOOL done;
@end
@implementation Job
@end

@interface Watcher : NSObject
@property NSInteger changes;
@end
@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    self.changes++;
    printf("  observed %s of %s: %s -> %s\n", keyPath.UTF8String, [[object name] UTF8String],
           [change[NSKeyValueChangeOldKey] description].UTF8String, [change[NSKeyValueChangeNewKey] description].UTF8String);
}
@end

static Job *job(NSString *name, NSInteger hours) {
    Job *j = [[Job alloc] init];
    j.name = name;
    j.hours = hours;
    return j;
}

int main(void) {
    @autoreleasepool {
        NSArray *jobs = @[job(@"sand", 2), job(@"glue", 1), job(@"paint", 3), job(@"varnish", 2), job(@"deliver", 1)];

        /* Key-value coding and predicates. */
        printf("hours: total %s, longest %s, average %s\n", [[jobs valueForKeyPath:@"@sum.hours"] description].UTF8String,
               [[jobs valueForKeyPath:@"@max.hours"] description].UTF8String, [[jobs valueForKeyPath:@"@avg.hours"] description].UTF8String);
        NSPredicate *p = [NSPredicate predicateWithFormat:@"hours >= %d AND name BEGINSWITH[c] %@", 2, @"S"];
        printf("long jobs starting with s: %s\n", [[[jobs filteredArrayUsingPredicate:p] valueForKey:@"name"] componentsJoinedByString:@","].UTF8String);

        /* Operations in order: sand -> glue -> paint -> varnish -> deliver. */
        NSOperationQueue *q = [[NSOperationQueue alloc] init];
        q.maxConcurrentOperationCount = 3;
        NSMutableArray *order = [NSMutableArray array];
        NSLock *lock = [[NSLock alloc] init];
        NSBlockOperation *prev = nil;
        NSMutableArray *ops = [NSMutableArray array];
        for (Job *j in jobs) {
            NSBlockOperation *op = [NSBlockOperation blockOperationWithBlock:^{
                [lock lock];
                [order addObject:j.name];
                [lock unlock];
            }];
            if (prev) [op addDependency:prev];
            prev = op;
            [ops addObject:op];
        }
        [q addOperations:[[ops reverseObjectEnumerator] allObjects] waitUntilFinished:YES];
        printf("operations ran: %s\n", [order componentsJoinedByString:@" -> "].UTF8String);

        /* A dispatch group adds the hours on the global queue. */
        __block NSInteger total = 0;
        dispatch_group_t g = dispatch_group_create();
        dispatch_queue_t serial = dispatch_queue_create("workshop.total", DISPATCH_QUEUE_SERIAL);
        for (Job *j in jobs) {
            dispatch_group_async(g, dispatch_get_global_queue(0, 0), ^{
                dispatch_sync(serial, ^{ total += j.hours; });
            });
        }
        dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
        printf("dispatch group total: %ld\n", (long)total);

        /* Observing jobs being done; a notification for each. */
        Watcher *w = [[Watcher alloc] init];
        for (Job *j in jobs) [j addObserver:w forKeyPath:@"done" options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context:NULL];
        __block int notices = 0;
        id token = [[NSNotificationCenter defaultCenter] addObserverForName:@"JobDone" object:nil queue:nil usingBlock:^(NSNotification *n) {
            if ([n.object isKindOfClass:[Job class]]) notices++;
        }];

        /* A timer finishes one job per tick; the run loop runs until all are done. */
        NSUndoManager *undo = [[NSUndoManager alloc] init];
        undo.groupsByEvent = NO;
        __block NSUInteger next = 0;
        NSTimer *t = [NSTimer scheduledTimerWithTimeInterval:0.01 repeats:YES block:^(NSTimer *timer) {
            Job *j = jobs[next++];
            [undo beginUndoGrouping];
            [[undo prepareWithInvocationTarget:j] setDone:NO];
            [undo endUndoGrouping];
            j.done = YES;
            [[NSNotificationCenter defaultCenter] postNotificationName:@"JobDone" object:j];
            if (next == jobs.count) [timer invalidate];
        }];
        while (t.valid) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];
        printf("done: %s, notifications %d, observed changes %ld\n",
               [[jobs valueForKeyPath:@"@sum.done"] description].UTF8String, notices, (long)w.changes);

        /* Undo the last two. */
        [undo undo];
        [undo undo];
        NSPredicate *open = [NSPredicate predicateWithFormat:@"done == NO"];
        printf("after two undos, open: %s; can redo %d\n",
               [[[jobs filteredArrayUsingPredicate:open] valueForKey:@"name"] componentsJoinedByString:@","].UTF8String, undo.canRedo);

        for (Job *j in jobs) [j removeObserver:w forKeyPath:@"done"];
        [[NSNotificationCenter defaultCenter] removeObserver:token];
    }
    return 0;
}
