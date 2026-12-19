/* clang turns [X alloc] into a call to objc_alloc (milestone O3), which
 * sends +alloc to a class that is not NSObject's: Thing's own +alloc. */
#include "rt.h"

@interface Thing : Root
+ (id)alloc;
@end
@implementation Thing
+ (id)alloc { return [self create]; }
@end

int main(void) { return [Thing alloc] != 0 ? 0 : 1; }
