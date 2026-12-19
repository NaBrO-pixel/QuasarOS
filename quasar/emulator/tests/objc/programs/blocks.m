/* Blocks under ARC (milestone O4), built with -fobjc-arc: blocks that
 * capture scalars, strong and weak objects and __block variables, copied,
 * stored and called after the frame that made them has returned; a
 * __block variable shared by two blocks and its frame; blocks that
 * capture blocks; a global block; blocks as objects (class, retain and
 * release through ARC, a block in a copy property, a weak reference to a
 * block). Every captured object counts itself: the count must return to
 * 0. */
#include <stdio.h>
#include <objc/NSObject.h>
#include <objc/runtime.h>

static long live;

@interface Box : NSObject
@property (nonatomic) int value;
+ (instancetype)with:(int)v;
@end
@implementation Box
+ (instancetype)with:(int)v {
    Box *b = [self new];
    b.value = v;
    live++;
    return b;
}
- (void)dealloc { live--; }
@end

typedef int (^IntBlock)(void);
typedef int (^Adder)(int);

static IntBlock make_counter(int start) {
    __block int n = start;
    return ^{ return ++n; };
}

static Adder make_adder(int k) { return ^(int x) { return x + k; }; }

static IntBlock capture_box(void) {
    Box *b = [Box with:7];
    return ^{ return b.value * 6; };
}

static void two_blocks_one_variable(void) {
    __block int shared = 1;
    void (^twice)(void) = ^{ shared *= 2; };
    int (^get)(void) = ^{ return shared; };
    twice();
    twice();
    shared += 1;
    printf("shared: %d %d\n", get(), shared);
}

static int (^global_block)(int) = ^(int x) { return x * x; };

@interface Holder : NSObject
@property (nonatomic, copy) IntBlock block;
@end
@implementation Holder
@end

int main(void) {
    @autoreleasepool {
        IntBlock c1 = make_counter(10);
        IntBlock c2 = make_counter(100);
        printf("counters: %d %d %d %d\n", c1(), c1(), c2(), c1());
        Adder add5 = make_adder(5);
        printf("adder: %d\n", add5(37));
        IntBlock answer = capture_box();
        printf("captured object: %d, live %ld\n", answer(), live);
        answer = nil;
        printf("after release: live %ld\n", live);

        two_blocks_one_variable();

        __block Box *slot = [Box with:1];
        void (^replace)(int) = ^(int v) { slot = [Box with:v]; };
        replace(2);
        replace(3);
        printf("__block object: %d, live %ld\n", slot.value, live);
        replace = nil;
        slot = nil;
        printf("__block object released: live %ld\n", live);

        Box *target = [Box with:9];
        __weak Box *weakTarget = target;
        IntBlock weakly = ^{ return weakTarget ? weakTarget.value : -1; };
        printf("weak capture: %d", weakly());
        target = nil;
        printf(", after release %d\n", weakly());

        Adder twice = ^(int x) { return add5(add5(x)); };
        printf("block capturing a block: %d\n", twice(0));

        printf("global block: %d, class %s\n", global_block(12), class_getName(object_getClass(global_block)));
        printf("heap block class %s, kind of NSObject %d\n", class_getName(object_getClass(c1)),
               [c1 isKindOfClass:[NSObject class]]);
        int k = 3;
        IntBlock onStack = ^{ return k; };
        printf("literal class %s\n", class_getName(object_getClass(onStack)));

        Holder *h = [Holder new];
        h.block = ^{ return k + 1; };
        printf("copy property: %d, class %s\n", h.block(), class_getName(object_getClass(h.block)));

        id asObject = c2;
        id copied = [asObject copy];
        printf("copy of a heap block is itself: %d\n", copied == asObject);

        __weak IntBlock weakBlock;
        @autoreleasepool {
            IntBlock strong = make_counter(0);
            weakBlock = strong;
            printf("weak block while held: %d\n", weakBlock != nil);
        }
        printf("weak block after: %s\n", weakBlock ? "kept" : "nil");

        @autoreleasepool {
            __block Box *held = [Box with:4];
            IntBlock reader = ^{ return held.value; };
            printf("__block object read: %d, live %ld\n", reader(), live);
        }
        printf("__block object freed with its blocks: live %ld\n", live);
    }
    printf("live at exit: %ld\n", live);
    return live == 0 ? 0 : 1;
}
