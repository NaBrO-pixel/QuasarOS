/* +load: superclasses before subclasses, classes before categories, all
 * before the C constructors of the image. +initialize: on the first
 * message, superclasses first, once, inherited by a subclass without its
 * own; never for a class that gets no message. B's implementation comes
 * first, so the class list has B before A. */
#include <stdio.h>
#include "rt.h"

@interface A : Root
+ (void)hello;
@end
@interface B : A
@end
@interface C : A
@end
@interface D : Root
@end

@implementation B
+ (void)load { printf("+load B\n"); }
+ (void)initialize { printf("+initialize B\n"); }
@end
@implementation A
+ (void)load { printf("+load A\n"); }
+ (void)initialize { printf("+initialize A (self %s)\n", class_getName(self)); }
+ (void)hello { printf("hello %s\n", class_getName(self)); }
@end
@implementation C
@end
@implementation D
+ (void)initialize { printf("+initialize D\n"); }
@end
@implementation A (Late)
+ (void)load { printf("+load A (Late)\n"); }
@end

__attribute__((constructor)) static void constructor(void) { printf("constructor\n"); }

int main(void) {
    printf("main\n");
    [B hello];
    [B hello];
    [C hello];
    [A hello];
    return 0;
}
