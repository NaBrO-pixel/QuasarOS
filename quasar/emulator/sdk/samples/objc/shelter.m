/* An Objective-C program with NSObject and automatic reference counting,
 * built with the Quasar SDK:
 *
 *     quasar-cc -fobjc-arc -O2 -o shelter shelter.m -lobjc
 *     quasar run ./shelter
 *
 * A shelter keeps its animals; each animal points back to the shelter
 * weakly, so the two do not keep each other alive. When the shelter goes,
 * the animals go with it, and every dealloc says so. There is no
 * Foundation (NSString, NSArray) in Quasar's runtime yet
 * (docs/OBJC_RUNTIME.md §7, milestone O5): names are C strings. */
#include <stdio.h>
#include <objc/NSObject.h>
#include <objc/runtime.h>

@class Shelter;

@interface Animal : NSObject
@property (nonatomic, readonly) const char *name;
@property (nonatomic, weak) Shelter *home;
- (instancetype)initWithName:(const char *)name;
- (const char *)sound;
@end

@interface Shelter : NSObject {
    Animal *_animals[4];
    int _count;
}
- (void)admit:(Animal *)animal;
- (void)roll;
@end

@implementation Animal
- (instancetype)initWithName:(const char *)name {
    if ((self = [super init])) _name = name;
    return self;
}
- (const char *)sound { return "..."; }
- (void)dealloc { printf("%s leaves\n", _name); }
@end

@interface Dog : Animal
@end
@implementation Dog
- (const char *)sound { return "woof"; }
@end

@interface Cat : Animal
@end
@implementation Cat
- (const char *)sound { return "meow"; }
@end

@implementation Shelter
- (void)admit:(Animal *)animal {
    if (_count == 4) return;
    _animals[_count++] = animal;
    animal.home = self;
}
- (void)roll {
    for (int i = 0; i < _count; i++) {
        Animal *a = _animals[i];
        printf("%s (%s) says %s, at home %s\n", a.name, class_getName([a class]), [a sound],
               a.home == self ? "yes" : "no");
    }
}
- (void)dealloc { printf("the shelter closes\n"); }
@end

int main(void) {
    __weak Animal *rex;
    @autoreleasepool {
        Shelter *shelter = [Shelter new];
        Dog *dog = [[Dog alloc] initWithName:"Rex"];
        rex = dog;
        [shelter admit:dog];
        [shelter admit:[[Cat alloc] initWithName:"Tom"]];
        [shelter admit:[[Animal alloc] initWithName:"Nemo"]];
        [shelter roll];
        printf("Rex is a dog: %d, an animal: %d, a cat: %d\n", [rex isKindOfClass:[Dog class]],
               [rex isKindOfClass:[Animal class]], [rex isKindOfClass:[Cat class]]);
    }
    printf("Rex is %s\n", rex ? "still here" : "gone");
    return 0;
}
