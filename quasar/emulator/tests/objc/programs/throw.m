/* @throw with nothing to catch it: the program ends as an uncaught
 * exception does on macOS (docs/OBJC_RUNTIME.md OD-7). */
#include <stdio.h>
#include "rt.h"

@interface Oops : Root
@end
@implementation Oops
@end

int main(void) {
    fprintf(stderr, "before\n");
    @throw [[Oops create] init];
}
