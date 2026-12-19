/* A class in a dylib. Version 2 (BIG) has two more ivars; a subclass
 * compiled against version 1 must still work with version 2 (its ivars
 * slide). */
#include "rt.h"

@interface Base : Root {
    long a;
#ifdef BIG
    long b;
    long c;
#endif
}
- (void)fill;
- (long)check;
@end
