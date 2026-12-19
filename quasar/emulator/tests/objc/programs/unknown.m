/* An unknown selector, sent to an instance (argument i) or to a class. */
#include <stdio.h>
#include "rt.h"

@interface Thing : Root
@end
@implementation Thing
@end
@interface Thing (Missing)
- (void)frobnicate;
+ (void)frobnicate;
@end

int main(int argc, char **argv) {
    fprintf(stderr, "before\n");
    if (argc > 1 && argv[1][0] == 'i') [[[Thing create] init] frobnicate];
    else [Thing frobnicate];
    fprintf(stderr, "after\n");
    return 0;
}
