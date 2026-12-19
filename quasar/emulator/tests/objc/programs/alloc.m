/* clang turns [X alloc] into a call to objc_alloc, which comes with
 * NSObject (milestone O3): until then the program is refused at load. */
#include "rt.h"

@interface Thing : Root
+ (id)alloc;
@end
@implementation Thing
+ (id)alloc { return [self create]; }
@end

int main(void) { return [Thing alloc] != 0 ? 0 : 1; }
