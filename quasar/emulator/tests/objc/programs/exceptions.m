/* Objective-C exceptions (milestone O6), built with -fobjc-arc and
 * -fobjc-exceptions: @throw and @catch across frames, the first matching
 * @catch by class (a subclass caught before its superclass), @catch (id),
 * @finally on the normal and the exceptional path, @throw; to rethrow,
 * nested @try, exceptions raised by Foundation (an index out of range,
 * +raise:format:, an unknown selector) and thrown by a block that
 * Foundation calls or by a method reached through forwarding, a @synchronized lock released by an exception, ARC
 * objects released while unwinding (built with -fobjc-arc-exceptions,
 * without which ARC code leaks when an exception passes, on macOS too),
 * and exceptions on four threads at once. Every object counts itself:
 * the count must return to 0. */
#include <stdio.h>
#include <Foundation/Foundation.h>
#include <objc/runtime.h>

/* The SDK has no <pthread.h> yet; libSystem has the functions. */
typedef void *pthread_t;
int pthread_create(pthread_t *thread, const void *attr, void *(*start)(void *), void *arg);
int pthread_join(pthread_t thread, void **value);

static long live;

@interface Tracked : NSObject
@end
@implementation Tracked
- (instancetype)init {
    if ((self = [super init])) __atomic_add_fetch(&live, 1, __ATOMIC_RELAXED);
    return self;
}
- (void)dealloc { __atomic_sub_fetch(&live, 1, __ATOMIC_RELAXED); }
@end

@interface Oops : NSException
@end
@implementation Oops
@end

@interface Plain : NSObject
@property (nonatomic) int code;
@end
@implementation Plain
@end

@interface Thrower : NSObject
- (int)failWith:(int)code;
@end
@implementation Thrower
- (int)failWith:(int)code {
    @throw [NSException exceptionWithName:@"Forwarded" reason:[NSString stringWithFormat:@"code %d", code] userInfo:nil];
}
@end

@interface Relay : NSObject
@property (nonatomic, strong) Thrower *target;
@end
@implementation Relay
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: [self.target methodSignatureForSelector:sel];
}
- (void)forwardInvocation:(NSInvocation *)inv { [inv invokeWithTarget:self.target]; }
@end

static int deep(int n) {
    Tracked *t = [Tracked new];   /* released by ARC's cleanup while unwinding */
    if (n == 0) {
        [NSException raise:NSRangeException format:@"deep %d", 3];
        return 0;
    }
    return deep(n - 1) + (t != nil);
}

static void basics(void) {
    @try {
        deep(4);
        printf("not reached\n");
    } @catch (Oops *o) {
        printf("wrong: Oops\n");
    } @catch (NSException *e) {
        printf("caught %s: %s (live %ld)\n", e.name.UTF8String, e.reason.UTF8String, live);
    } @finally {
        printf("finally 1\n");
    }
    @try {
        printf("no exception\n");
    } @finally {
        printf("finally 2\n");
    }
    @try {
        @throw [Oops exceptionWithName:@"Oops" reason:@"subclass" userInfo:nil];
    } @catch (Oops *o) {
        printf("caught Oops first: %s\n", o.reason.UTF8String);
    } @catch (NSException *e) {
        printf("wrong: NSException\n");
    }
    @try {
        @throw [Oops exceptionWithName:@"Oops" reason:@"as its superclass" userInfo:nil];
    } @catch (NSException *e) {
        printf("subclass caught by NSException: %s %s\n", class_getName([e class]), e.reason.UTF8String);
    }
    @try {
        Plain *p = [Plain new];
        p.code = 7;
        @throw p;
    } @catch (NSException *e) {
        printf("wrong: a Plain is no NSException\n");
    } @catch (id x) {
        printf("caught id: %s code %d\n", class_getName([x class]), [(Plain *)x code]);
    }
}

static void rethrow(void) {
    @try {
        @try {
            @throw [NSException exceptionWithName:@"Inner" reason:@"first" userInfo:nil];
        } @catch (NSException *e) {
            printf("inner caught %s, rethrowing\n", e.name.UTF8String);
            @throw;
        } @finally {
            printf("inner finally\n");
        }
    } @catch (NSException *e) {
        printf("outer caught %s: %s\n", e.name.UTF8String, e.reason.UTF8String);
    }
    @try {
        @try {
            @throw [Oops exceptionWithName:@"A" reason:@"a" userInfo:nil];
        } @catch (Oops *o) {
            @throw [NSException exceptionWithName:@"B" reason:@"replaced" userInfo:nil];
        }
    } @catch (NSException *e) {
        printf("replaced: %s\n", e.name.UTF8String);
    }
}

static void foundation(void) {
    NSArray *a = @[ @1, @2 ];
    @try {
        id x = a[5];
        printf("not reached %p\n", (__bridge void *)x);
    } @catch (NSException *e) {
        printf("index: %s\n", e.name.UTF8String);
    }
    @try {
        [(id)a appendString:@"x"];
    } @catch (NSException *e) {
        printf("unknown selector: %s\n", e.name.UTF8String);
    }
    @try {
        [a enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
            Tracked *t = [Tracked new];
            if (idx == 1) @throw [Oops exceptionWithName:@"InBlock" reason:@"from a block" userInfo:@{@"t" : t}];
        }];
    } @catch (Oops *o) {
        printf("through Foundation: %s (%s)\n", o.name.UTF8String, o.reason.UTF8String);
    }
    Relay *r = [Relay new];
    r.target = [Thrower new];
    @try {
        printf("not reached %d\n", [(Thrower *)r failWith:5]);
    } @catch (NSException *e) {
        printf("through forwarding: %s %s\n", e.name.UTF8String, e.reason.UTF8String);
    }
    NSMutableArray *m = [NSMutableArray arrayWithObjects:@1, @2, nil];
    @try {
        for (id x in m) [m addObject:x];
    } @catch (NSException *e) {
        printf("mutation: %s\n", e.name.UTF8String);
    }
}

static NSObject *shared_lock;
static void *take_lock(void *arg) {
    @synchronized(shared_lock) { *(int *)arg = 1; }
    return NULL;
}

static void synchronized(void) {
    shared_lock = [NSObject new];
    @try {
        @synchronized(shared_lock) {
            @throw [NSException exceptionWithName:@"InLock" reason:@"r" userInfo:nil];
        }
    } @catch (NSException *e) {
        printf("left the lock: %s\n", e.name.UTF8String);
    }
    int ok = 0;
    pthread_t th;
    pthread_create(&th, NULL, take_lock, &ok);
    pthread_join(th, NULL);
    printf("lock taken by another thread: %d\n", ok);
    shared_lock = nil;
}

static void *worker(void *arg) {
    long n = (long)arg;
    long caught = 0;
    for (int i = 0; i < 200; i++) {
        @autoreleasepool {
            @try {
                deep(i % 5);
            } @catch (NSException *e) {
                caught++;
            }
        }
    }
    return (void *)(caught * 10 + n);
}

static void threads(void) {
    pthread_t t[4];
    for (long i = 0; i < 4; i++) pthread_create(&t[i], NULL, worker, (void *)i);
    long total = 0;
    for (int i = 0; i < 4; i++) {
        void *r;
        pthread_join(t[i], &r);
        total += (long)r;
    }
    printf("threads: %ld\n", total);
}

int main(void) {
    @autoreleasepool {
        basics();
        rethrow();
        foundation();
        synchronized();
        threads();
    }
    printf("live %ld\n", live);
    return 0;
}
