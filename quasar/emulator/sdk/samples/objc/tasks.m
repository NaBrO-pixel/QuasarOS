/* A task planner with Objective-C exceptions, under ARC
 * (docs/OBJC_RUNTIME.md, milestone O6): a planner refuses bad tasks by
 * raising NSInvalidArgumentException or throwing its own NSException
 * subclass; the caller catches them with @try/@catch, cleans up with
 * @finally and keeps going. Foundation's own exceptions (an index out of
 * range) are caught the same way.
 *
 *   quasar-cc -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions \
 *       -o tasks tasks.m -framework Foundation -lobjc
 *   quasar run ./tasks
 *
 * -fobjc-arc-exceptions makes ARC release the objects of the frames an
 * exception leaves, as on macOS (without it they leak). */
#include <stdio.h>
#include <Foundation/Foundation.h>

/* Thrown when a task does not fit the week. */
@interface OverbookedException : NSException
@end
@implementation OverbookedException
@end

@interface Task : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic) NSInteger hours;
@end
@implementation Task
- (NSString *)description { return [NSString stringWithFormat:@"%@ (%ldh)", self.title, (long)self.hours]; }
@end

@interface Planner : NSObject
@property (nonatomic, readonly) NSMutableArray *tasks;
@property (nonatomic) NSInteger budget;
- (void)addTitle:(NSString *)title hours:(NSInteger)hours;
@end

@implementation Planner
- (instancetype)init {
    if ((self = [super init])) {
        _tasks = [NSMutableArray array];
        _budget = 40;
    }
    return self;
}
- (NSInteger)booked {
    __block NSInteger sum = 0;
    [self.tasks enumerateObjectsUsingBlock:^(Task *t, NSUInteger i, BOOL *stop) {
        (void)i;
        (void)stop;
        sum += t.hours;
    }];
    return sum;
}
- (void)addTitle:(NSString *)title hours:(NSInteger)hours {
    if (title.length == 0)
        [NSException raise:NSInvalidArgumentException format:@"a task needs a title"];
    if (hours <= 0)
        [NSException raise:NSInvalidArgumentException format:@"%@: %ld hours", title, (long)hours];
    if (self.booked + hours > self.budget)
        @throw [OverbookedException exceptionWithName:@"Overbooked"
                                               reason:[NSString stringWithFormat:@"%@ needs %ldh, %ldh left", title,
                                                                (long)hours, (long)(self.budget - self.booked)]
                                             userInfo:nil];
    Task *t = [Task new];
    t.title = title;
    t.hours = hours;
    [self.tasks addObject:t];
}
@end

int main(void) {
    @autoreleasepool {
        Planner *p = [Planner new];
        NSArray *wanted = @[ @[ @"Write the report", @12 ], @[ @"", @3 ], @[ @"Review", @-2 ],
                             @[ @"Plan the release", @20 ], @[ @"Rewrite everything", @30 ], @[ @"Tidy up", @8 ] ];
        int attempts = 0;
        for (NSArray *w in wanted) {
            @try {
                [p addTitle:w[0] hours:[w[1] integerValue]];
                printf("added    %s\n", [[p.tasks.lastObject description] UTF8String]);
            } @catch (OverbookedException *e) {
                printf("too much %s\n", e.reason.UTF8String);
            } @catch (NSException *e) {
                printf("refused  %s: %s\n", e.name.UTF8String, e.reason.UTF8String);
            } @finally {
                attempts++;
            }
        }
        printf("%d attempts, %lu tasks, %ld of %ld hours booked\n", attempts, (unsigned long)p.tasks.count,
               (long)p.booked, (long)p.budget);

        /* Foundation raises too: an index past the end. */
        @try {
            Task *t = p.tasks[10];
            printf("task 10: %s\n", t.title.UTF8String);
        } @catch (NSException *e) {
            printf("caught   %s\n", e.name.UTF8String);
        }

        /* @throw; inside @catch passes the exception on to the next handler. */
        @try {
            @try {
                [p addTitle:@"Holiday" hours:100];
            } @catch (OverbookedException *e) {
                printf("passing on: %s\n", e.reason.UTF8String);
                @throw;
            }
        } @catch (NSException *e) {
            printf("outer handler got %s\n", e.name.UTF8String);
        }
    }
    return 0;
}
