/* Weak references the runtime refuses, as macOS does: to an object in its
 * dealloc (argument d), and to an object whose class overrides retain and
 * release and answers NO to allowsWeakReference (argument a; a class that
 * keeps NSObject's retain is not asked). Built without ARC, calling the
 * functions __weak compiles to. */
#include <stdio.h>
#include <objc/NSObject.h>
#include <objc/runtime.h>

id objc_initWeak(id *location, id obj);

@interface Dying : NSObject
@end
@implementation Dying
- (void)dealloc {
    id w = nil;
    objc_storeWeak(&w, self);
    printf("not reached\n");
    [super dealloc];
}
@end

@interface Private : NSObject
@end
@implementation Private
- (instancetype)retain { return [super retain]; }
- (oneway void)release { [super release]; }
- (BOOL)allowsWeakReference { return NO; }
@end

@interface Open : NSObject
@end
@implementation Open
- (BOOL)allowsWeakReference { return NO; }
@end

int main(int argc, char **argv) {
    (void)argc;
    id w = nil;
    if (argv[1][0] == 'd') {
        printf("dealloc\n");
        [[Dying new] release];
    } else {
        Open *o = [Open new];
        printf("plain class: %d\n", objc_initWeak(&w, o) == o);
        objc_storeWeak(&w, nil);
        [o release];
        Private *p = [Private new];
        objc_initWeak(&w, p);
        printf("not reached\n");
    }
    return 0;
}
