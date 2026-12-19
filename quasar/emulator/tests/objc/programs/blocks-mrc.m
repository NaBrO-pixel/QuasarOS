/* Blocks with manual reference counting (milestone O4), built without
 * ARC: Block_copy and Block_release, -copy, -retain and -release sent to
 * blocks, retainCount of a heap block, copy and dispose helpers that
 * retain and release a captured object, a __block variable moved to the
 * heap and freed with the last block, and the global block. */
#include <stdio.h>
#include <Block.h>
#include <objc/NSObject.h>
#include <objc/runtime.h>

static int deallocs;
@interface Thing : NSObject
@end
@implementation Thing
- (void)dealloc {
    deallocs++;
    [super dealloc];
}
@end

typedef int (^IntBlock)(void);

static IntBlock make(Thing *t, int k) {
    __block int count = k;
    IntBlock b = ^{ (void)t; return ++count; };
    return Block_copy(b);
}

int main(void) {
    Thing *t = [Thing new];
    IntBlock b = make(t, 40);
    printf("captured: thing retainCount %lu, calls %d %d\n", (unsigned long)[t retainCount], b(), b());
    IntBlock again = Block_copy(b);
    printf("Block_copy of a heap block: same %d, retainCount %lu\n", again == b, (unsigned long)[b retainCount]);
    [b retain];
    printf("retain: %lu\n", (unsigned long)[b retainCount]);
    [b release];
    Block_release(again);
    printf("released twice: %lu\n", (unsigned long)[b retainCount]);
    IntBlock c = [b copy];
    printf("-copy: same %d\n", c == b);
    [c release];
    [t release];
    printf("thing kept by the block: deallocs %d, call %d\n", deallocs, b());
    Block_release(b);
    printf("last release: deallocs %d\n", deallocs);

    int x = 5;
    IntBlock s = ^{ return x; };
    printf("stack block class %s, retain is itself %d\n", class_getName(object_getClass(s)), [s retain] == s);
    IntBlock h = Block_copy(s);
    printf("copied: class %s, value %d, different %d\n", class_getName(object_getClass(h)), h(), h != s);
    Block_release(h);
    IntBlock g = ^{ return 1; };
    printf("global: class %s, copy is itself %d\n", class_getName(object_getClass(g)), Block_copy(g) == g);
    Block_release(g);
    Block_release((void *)0);
    printf("Block_copy(NULL) %d\n", Block_copy((IntBlock)0) == 0);
    return 0;
}
