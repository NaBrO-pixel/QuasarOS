/* NSObject under ARC (milestone O3), built with -fobjc-arc: retain cycles
 * broken by weak references, weak references cleared at dealloc, the
 * order of dealloc, nested and per-thread autorelease pools, @synchronized
 * from 4 threads, associated objects, atomic, nonatomic and copy
 * properties, forwardingTargetForSelector:, respondsToSelector: and
 * isKindOfClass:. Every object counts itself in `live`: each section
 * prints it, and it must come back to 0 (nothing leaks, nothing is freed
 * twice). */
#include <stdio.h>
#include <objc/NSObject.h>
#include <objc/runtime.h>
#include <objc/objc-sync.h>

typedef void *pthread_t;
int pthread_create(pthread_t *thread, const void *attr, void *(*start)(void *), void *arg);
int pthread_join(pthread_t thread, void **value);

static volatile long live;
static char order[64];
static int olen;
static void note(char c) {
    order[olen++] = c;
    order[olen] = 0;
}
static const char *take(void) {
    static char copy[64];
    for (int i = 0; i <= olen; i++) copy[i] = order[i];
    olen = 0;
    order[0] = 0;
    return copy;
}

@interface Counted : NSObject
@property (nonatomic) char tag;
- (instancetype)initWithTag:(char)tag;
@end
@implementation Counted
- (instancetype)initWithTag:(char)tag {
    if ((self = [super init])) {
        __atomic_fetch_add(&live, 1, __ATOMIC_RELAXED);
        _tag = tag;
    }
    return self;
}
- (instancetype)init { return [self initWithTag:0]; }
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [[[self class] alloc] initWithTag:(char)(_tag + 1)];
}
- (void)dealloc {
    if (_tag) note(_tag);
    __atomic_fetch_sub(&live, 1, __ATOMIC_RELAXED);
}
@end

static Counted *make(char tag) { return [[Counted alloc] initWithTag:tag]; }

/* ---- weak references and cycles ---- */

@interface Node : Counted
@property (nonatomic, strong) Node *next;
@property (nonatomic, weak) Node *owner;
@end
@implementation Node
@end

static void cycles(void) {
    __weak Node *weakChild;
    @autoreleasepool {
        Node *parent = [[Node alloc] initWithTag:'P'];
        Node *child = [[Node alloc] initWithTag:'C'];
        parent.next = child;
        child.owner = parent;
        weakChild = child;
        printf("cycle: owner set %d, live %ld\n", child.owner == parent, live);
    }
    printf("cycle: after scope live %ld, weak child %s, dealloc order %s\n", live, weakChild ? "kept" : "nil", take());

    Counted *o = make('W');
    __weak Counted *w1 = o;
    __weak Counted *w2 = o;
    printf("weak: before %d %d\n", w1 == o, w2 == o);
    o = nil;
    printf("weak: after %s %s, order %s\n", w1 ? "kept" : "nil", w2 ? "kept" : "nil", take());
}

/* ---- dealloc order ---- */

@interface Outer : Counted
@property (nonatomic, strong) Counted *inner;
@end
@implementation Outer
- (void)dealloc { note('d'); }   /* then Counted's dealloc, then the ivars */
@end

static void dealloc_order(void) {
    @autoreleasepool {
        Outer *o = [[Outer alloc] initWithTag:'O'];
        o.inner = make('I');
    }
    printf("dealloc order: %s, live %ld\n", take(), live);
}

/* ---- autorelease pools ---- */

static void pools(void) {
    @autoreleasepool {
        __autoreleasing Counted *outer = make('1');
        @autoreleasepool {
            __autoreleasing Counted *inner = make('2');
            (void)inner;
            printf("pools: inside inner live %ld\n", live);
        }
        printf("pools: after inner live %ld, order %s\n", live, take());
        (void)outer;
    }
    printf("pools: after outer live %ld, order %s\n", live, take());
}

static void *in_pool(void *arg) {
    (void)arg;
    @autoreleasepool {
        for (int i = 0; i < 100; i++) {
            __autoreleasing Counted *x = make(0);
            (void)x;
        }
    }
    return 0;
}
/* No pool at all: the thread's objects are released when it ends. */
static void *no_pool(void *arg) {
    (void)arg;
    for (int i = 0; i < 100; i++) {
        __autoreleasing Counted *x = make(0);
        (void)x;
    }
    return 0;
}

static void thread_pools(void) {
    pthread_t t[4];
    pthread_create(&t[0], 0, in_pool, 0);
    pthread_create(&t[1], 0, no_pool, 0);
    pthread_create(&t[2], 0, in_pool, 0);
    pthread_create(&t[3], 0, no_pool, 0);
    for (int i = 0; i < 4; i++) pthread_join(t[i], 0);
    printf("thread pools: live %ld\n", live);
}

/* ---- @synchronized ---- */

static id lock;
static volatile long counter;

static void *count(void *arg) {
    (void)arg;
    for (int i = 0; i < 20000; i++) {
        @synchronized(lock) {
            @synchronized(lock) {   /* the lock is recursive */
                long v = counter;
                counter = v + 1;
            }
        }
    }
    return 0;
}

static void synchronized(void) {
    lock = make(0);
    pthread_t t[4];
    for (int i = 0; i < 4; i++) pthread_create(&t[i], 0, count, 0);
    for (int i = 0; i < 4; i++) pthread_join(t[i], 0);
    printf("synchronized: %ld (want 80000)\n", counter);
    printf("sync exit without enter: %d\n", objc_sync_exit(lock));
    printf("sync nil: %d %d\n", objc_sync_enter(nil), objc_sync_exit(nil));
    lock = nil;
}

/* ---- associated objects ---- */

static char key_strong, key_copy, key_assign;

static void associations(void) {
    @autoreleasepool {
        Counted *owner = make('X');
        Counted *assigned = make('a');
        objc_setAssociatedObject(owner, &key_strong, make('s'), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(owner, &key_copy, make('c'), OBJC_ASSOCIATION_COPY);
        objc_setAssociatedObject(owner, &key_assign, assigned, OBJC_ASSOCIATION_ASSIGN);
        printf("associated: strong %c, copy %c, assign %c, order %s\n",
               [objc_getAssociatedObject(owner, &key_strong) tag],
               [objc_getAssociatedObject(owner, &key_copy) tag],
               [objc_getAssociatedObject(owner, &key_assign) tag], take());
        objc_setAssociatedObject(owner, &key_strong, make('t'), OBJC_ASSOCIATION_RETAIN);
        printf("associated: replaced, order %s\n", take());
        printf("associated: unknown key %s\n", objc_getAssociatedObject(owner, &key_assign + 1) ? "set" : "nil");
    }
    printf("associated: after owner live %ld, order %s\n", live, take());
}

/* ---- properties ---- */

typedef struct { long a, b, c; } Triple;

@interface Holder : Counted
@property (strong) Counted *atomicStrong;
@property (nonatomic, strong) Counted *plainStrong;
@property (copy) Counted *atomicCopy;
@property (nonatomic, copy) Counted *plainCopy;
@property Triple triple;
@end
@implementation Holder
@end

static void *hammer(void *arg) {
    Holder *h = (__bridge Holder *)arg;
    for (int i = 0; i < 2000; i++) {
        h.atomicStrong = make(0);
        Counted *c = h.atomicStrong;
        if (c == nil) printf("properties: atomic read nil\n");
        h.triple = (Triple){i, i, i};
        Triple t = h.triple;
        if (t.a != t.b || t.b != t.c) printf("properties: torn struct\n");
    }
    return 0;
}

static void properties(void) {
    @autoreleasepool {
        Holder *h = [[Holder alloc] initWithTag:'H'];
        Counted *v = make('m');
        h.plainStrong = v;
        h.atomicCopy = v;
        h.plainCopy = v;
        printf("properties: strong same %d, copies %c %c (new objects %d %d)\n", h.plainStrong == v,
               h.atomicCopy.tag, h.plainCopy.tag, h.atomicCopy != v, h.plainCopy != v);
        pthread_t t[4];
        for (int i = 0; i < 4; i++) pthread_create(&t[i], 0, hammer, (__bridge void *)h);
        for (int i = 0; i < 4; i++) pthread_join(t[i], 0);
        v = nil;
        take();
    }
    printf("properties: after holder live %ld, order %s\n", live, take());
}

/* ---- forwarding and introspection ---- */

@interface Target : Counted
- (int)ping:(int)x;
@end
@implementation Target
- (int)ping:(int)x { return x + 1; }
@end

@interface Proxy : Counted
@property (nonatomic, strong) Target *target;
@end
@implementation Proxy
- (id)forwardingTargetForSelector:(SEL)sel {
    return sel == @selector(ping:) ? self.target : [super forwardingTargetForSelector:sel];
}
@end

static void forwarding(void) {
    @autoreleasepool {
        Proxy *p = [Proxy new];
        p.target = [Target new];
        printf("forwarding: ping %d\n", [(id)p ping:41]);
        printf("responds: proxy %d, target %d, proxy init %d\n", [p respondsToSelector:@selector(ping:)],
               [p.target respondsToSelector:@selector(ping:)], [p respondsToSelector:@selector(init)]);
        printf("kind: proxy is Counted %d, Target %d, NSObject %d; member of Proxy %d, Counted %d\n",
               [p isKindOfClass:[Counted class]], [p isKindOfClass:[Target class]],
               [p isKindOfClass:[NSObject class]], [p isMemberOfClass:[Proxy class]],
               [p isMemberOfClass:[Counted class]]);
        printf("class: %s, superclass %s, subclass %d %d\n", class_getName([p class]),
               class_getName([p superclass]), [Proxy isSubclassOfClass:[NSObject class]],
               [NSObject isSubclassOfClass:[Proxy class]]);
        printf("equal: self %d, other %d, conforms NSObject %d\n", [p isEqual:p], [p isEqual:p.target],
               [p conformsToProtocol:objc_getProtocol("NSObject")]);
    }
    printf("forwarding: live %ld\n", live);
}

int main(void) {
    cycles();
    dealloc_order();
    pools();
    thread_pools();
    synchronized();
    associations();
    properties();
    forwarding();
    printf("live at exit: %ld\n", live);
    return live == 0 ? 0 : 1;
}
