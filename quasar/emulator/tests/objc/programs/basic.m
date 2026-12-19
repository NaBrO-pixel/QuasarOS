/* Inheritance, overriding, super, class methods, categories (one adding a
 * method, one replacing a method of the class), protocols and nil
 * receivers. */
#include <stdio.h>
#include "rt.h"

@protocol Named
- (const char *)name;
@end
@protocol Greeter <Named>
- (void)greet;
@end

typedef struct { int a, b; } Pair;

@interface Animal : Root <Named> {
    int legs;
}
- (int)legs;
- (const char *)name;
- (const char *)sound;
- (double)weight;
- (Pair)pair;
- (void)describe;
+ (const char *)kind;
@end

@implementation Animal
- (id)init {
    self = [super init];
    legs = 4;
    return self;
}
- (int)legs { return legs; }
- (const char *)name { return "animal"; }
- (const char *)sound { return "..."; }
- (double)weight { return 2.5; }
- (Pair)pair { Pair p = {1, 2}; return p; }
- (void)describe { printf("%s says %s on %d legs\n", [self name], [self sound], [self legs]); }
+ (const char *)kind { return "Animal"; }
@end

@interface Dog : Animal <Greeter>
@end
@implementation Dog
- (const char *)name { return "dog"; }
- (const char *)sound { return "woof"; }
- (void)greet { printf("hello from %s (super: %s)\n", [self name], [super name]); }
+ (const char *)kind { return "Dog"; }
@end

@interface Bird : Animal
@end
@implementation Bird
- (id)init {
    self = [super init];
    legs = 2;
    return self;
}
- (const char *)name { return "bird"; }
@end

@interface Bird (Song)
- (const char *)sound;
+ (const char *)kind;
@end
@implementation Bird (Song)
- (const char *)sound { return "tweet"; }
+ (const char *)kind { return "Bird (from a category)"; }
@end

/* A category replacing a method of its class. */
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"
@interface Animal (Rename)
@end
@implementation Animal (Rename)
- (const char *)name { return "creature"; }
@end

int main(void) {
    Animal *a = [[Animal create] init];
    Dog *d = [[Dog create] init];
    Bird *b = [[Bird create] init];
    [a describe];
    [d describe];
    [b describe];
    [d greet];
    printf("kinds: %s, %s, %s\n", [Animal kind], [Dog kind], [Bird kind]);
    printf("weight %g, pair %d %d\n", [d weight], [d pair].a, [d pair].b);
    printf("Dog adopts Greeter %d, Animal adopts Greeter %d, Animal adopts Named %d\n",
           class_conformsToProtocol([Dog klass], @protocol(Greeter)),
           class_conformsToProtocol([Animal klass], @protocol(Greeter)),
           class_conformsToProtocol([Animal klass], @protocol(Named)));
    printf("Greeter includes Named %d, Named includes Greeter %d\n",
           protocol_conformsToProtocol(@protocol(Greeter), @protocol(Named)),
           protocol_conformsToProtocol(@protocol(Named), @protocol(Greeter)));
    printf("protocol %s found by name: %d\n", protocol_getName(@protocol(Greeter)),
           objc_getProtocol("Greeter") != 0);
    printf("classes: %s < %s < %s; %s's class is %s\n", class_getName([Dog klass]),
           class_getName(class_getSuperclass([Dog klass])),
           class_getName(class_getSuperclass(class_getSuperclass([Dog klass]))),
           object_getClassName((id)b), class_getName(object_getClass((id)b)));
    Dog *none = 0;
    Pair p = [none pair];
    printf("nil: %d %g %d %d %d\n", [none legs], [none weight], p.a, p.b, [none name] == 0);
    [a destroy];
    [d destroy];
    [b destroy];
    return 0;
}
