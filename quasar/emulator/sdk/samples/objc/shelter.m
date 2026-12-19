/* An Objective-C program with NSObject and automatic reference counting,
 * built with the Quasar SDK:
 *
 *     quasar-cc -fobjc-arc -O2 -o shelter shelter.m -lobjc
 *     quasar run ./shelter
 *
 * A shelter keeps its animals; each animal points back to the shelter
 * weakly, so the two do not keep each other alive. When the shelter goes,
 * the animals go with it, and every dealloc says so. A block counts the
 * legs through a __block variable. It uses libobjc alone, so names are C
 * strings; library.m is the sample with Foundation's classes
 * (docs/OBJC_RUNTIME.md §7, milestone O5). */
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
- (void)each:(void (^)(Animal *animal))visit;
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
- (void)each:(void (^)(Animal *animal))visit {
    for (int i = 0; i < _count; i++) visit(_animals[i]);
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
        __block int legs = 0;
        [shelter each:^(Animal *a) {
            if ([a isKindOfClass:[Dog class]] || [a isKindOfClass:[Cat class]]) legs += 4;
        }];
        printf("legs: %d\n", legs);
    }
    printf("Rex is %s\n", rex ? "still here" : "gone");
    return 0;
}
