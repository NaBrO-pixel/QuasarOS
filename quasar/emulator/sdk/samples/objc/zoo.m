/* An Objective-C program for `quasar run`, built with the Quasar SDK:
 *
 *     quasar-cc -O2 -o zoo zoo.m -lobjc
 *     quasar run ./zoo
 *
 * Quasar's Objective-C runtime has no NSObject yet (docs/OBJC_RUNTIME.md
 * §7, milestone O3), so the program has its own root class and makes its
 * objects with class_createInstance. It also avoids method names clang
 * turns into calls to runtime functions that come with NSObject (alloc,
 * new, class, retain, release). */
#include <stdio.h>
#include <objc/message.h>
#include <objc/runtime.h>

__attribute__((objc_root_class))
@interface Object {
    Class isa;
}
+ (id)make;
- (void)destroy;
@end

@implementation Object
+ (id)make { return class_createInstance(self, 0); }
- (void)destroy { object_dispose(self); }
@end

@protocol Noisy
- (const char *)sound;
@end

@interface Animal : Object <Noisy> {
    int legs;
}
- (id)initWithLegs:(int)n;
- (const char *)name;
- (void)describe;
@end

@implementation Animal
- (id)initWithLegs:(int)n {
    legs = n;
    return self;
}
- (const char *)name { return "animal"; }
- (const char *)sound { return "..."; }
- (void)describe { printf("the %s has %d legs and says %s\n", [self name], legs, [self sound]); }
@end

@interface Dog : Animal
@end
@implementation Dog
- (const char *)name { return "dog"; }
- (const char *)sound { return "woof"; }
@end

@interface Bird : Animal
@end
@implementation Bird
- (const char *)name { return "bird"; }
@end

/* A category: methods added to a class from elsewhere. */
@interface Bird (Song)
- (const char *)sound;
@end
@implementation Bird (Song)
- (const char *)sound { return "tweet"; }
@end

/* A method added at run time, as a C function. */
static void wag(id self, SEL cmd) {
    (void)cmd;
    printf("the %s wags its tail\n", object_getClassName(self));
}

int main(void) {
    Animal *zoo[3] = {[[Animal make] initWithLegs:6], [[Dog make] initWithLegs:4], [[Bird make] initWithLegs:2]};
    for (int i = 0; i < 3; i++) [zoo[i] describe];

    SEL s = sel_registerName("wag");
    class_addMethod(objc_getClass("Dog"), s, (IMP)wag, "v@:");
    for (int i = 0; i < 3; i++) {
        if (class_respondsToSelector(object_getClass(zoo[i]), s)) ((void (*)(id, SEL))objc_msgSend)(zoo[i], s);
    }
    printf("Dog adopts Noisy through Animal: %s\n",
           class_conformsToProtocol(class_getSuperclass(objc_getClass("Dog")), @protocol(Noisy)) ? "yes" : "no");
    for (int i = 0; i < 3; i++) [zoo[i] destroy];
    return 0;
}
