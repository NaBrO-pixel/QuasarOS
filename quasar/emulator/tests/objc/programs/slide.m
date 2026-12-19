/* A subclass of a class from a dylib, run with the dylib it was compiled
 * against and with a newer one whose instances are larger. */
#include <stdio.h>
#define RT_NO_ROOT
#include "base.h"

@interface Sub : Base {
    long mine;
}
- (void)setMine:(long)v;
- (long)mine;
@end
@implementation Sub
- (void)setMine:(long)v { mine = v; }
- (long)mine { return mine; }
@end

int main(void) {
    Sub *s = [[Sub create] init];
    [s setMine:7];
    [s fill];
    printf("base %ld, mine %ld, size %zu\n", [s check], [s mine], class_getInstanceSize([Sub klass]));
    [s destroy];
    return 0;
}
