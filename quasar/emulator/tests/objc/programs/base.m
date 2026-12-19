#include "base.h"

@implementation Base
- (void)fill {
    a = 1;
#ifdef BIG
    b = 2;
    c = 3;
#endif
}
- (long)check {
#ifdef BIG
    return a + 10 * b + 100 * c;
#else
    return a;
#endif
}
@end
