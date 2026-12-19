/* NSObject with manual retain and release (milestone O3), built without
 * ARC: retainCount, retain, release, autorelease into explicit pools,
 * new, copy, performSelector:, methodForSelector: and a class that
 * overrides retain and release (the ARC entry points must send them). */
#include <stdio.h>
#include <objc/NSObject.h>
#include <objc/runtime.h>

void *objc_autoreleasePoolPush(void);
void objc_autoreleasePoolPop(void *pool);
id objc_retain(id o);
void objc_release(id o);

static int deallocs;

@interface Thing : NSObject
@end
@implementation Thing
- (void)dealloc {
    deallocs++;
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (id)echo:(id)x { return x; }
- (long)answer { return 42; }
@end

static int retains, releases;
@interface Custom : Thing
@end
@implementation Custom
- (instancetype)retain { retains++; return [super retain]; }
- (oneway void)release { releases++; [super release]; }
@end

int main(void) {
    Thing *t = [[Thing alloc] init];
    printf("alloc: retainCount %lu\n", (unsigned long)[t retainCount]);
    [t retain];
    [t retain];
    printf("retain twice: %lu\n", (unsigned long)[t retainCount]);
    [t release];
    [t release];
    printf("release twice: %lu, deallocs %d\n", (unsigned long)[t retainCount], deallocs);

    void *outer = objc_autoreleasePoolPush();
    [[t retain] autorelease];
    void *inner = objc_autoreleasePoolPush();
    [[t retain] autorelease];
    [[t retain] autorelease];
    printf("pools: %lu\n", (unsigned long)[t retainCount]);
    objc_autoreleasePoolPop(inner);
    printf("inner popped: %lu\n", (unsigned long)[t retainCount]);
    objc_autoreleasePoolPop(outer);
    printf("outer popped: %lu\n", (unsigned long)[t retainCount]);

    id c = [t copy];
    printf("copy: same %d, retainCount %lu\n", c == t, (unsigned long)[t retainCount]);
    [c release];
    printf("perform: %d, method %ld\n", [t performSelector:@selector(echo:) withObject:t] == t,
           ((long (*)(id, SEL))[t methodForSelector:@selector(answer)])(t, @selector(answer)));
    printf("class retainCount large %d\n", [Thing retainCount] > 1000000);
    [t release];
    printf("released: deallocs %d\n", deallocs);

    Custom *u = [Custom new];
    objc_retain(u);
    objc_release(u);
    objc_release(u);
    printf("custom: retains %d, releases %d, deallocs %d\n", retains, releases, deallocs);
    return 0;
}
