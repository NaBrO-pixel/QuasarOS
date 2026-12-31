// What real binaries need from libobjc and the framework install names
// (docs/REAL_APPLICATIONS.md R2): protocol_getMethodDescription,
// objc_copyClassNamesForImage, class_getIvarLayout and
// object_getIndexedIvars; objc_initializeClassPair refused by name
// ("r2 init"); NSArray found through CoreFoundation's or Cocoa's install
// name, whichever the program was linked against (runtime.sh). ARC.
#import <Foundation/Foundation.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@protocol Base
- (void)baseMethod:(int)x;
@end

@protocol Shape <Base>
- (double)area;
@optional
+ (id)unit;
- (void)scale:(double)f;
@end

@interface Widget : NSObject <Shape> {
@public
    id strongObj;
    long a;
}
@end
@implementation Widget
- (void)baseMethod:(int)x { a = x; }
- (double)area { return 2.0; }
@end

// 8 (isa) + 4: the extra bytes start at the next pointer-aligned offset.
@interface Small : NSObject {
@public
    int z;
}
@end
@implementation Small
@end

Class objc_initializeClassPair(Class superclass, const char *name, Class cls, Class meta);

static void show(const char *what, struct objc_method_description d) {
    printf("%s: %s %s\n", what, d.name ? sel_getName(d.name) : "NULL", d.types ? d.types : "NULL");
}

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "init") == 0) {
        objc_initializeClassPair(Nil, "Later", Nil, Nil);
        puts("not reached");
        return 1;
    }
    NSArray *arr = [NSArray arrayWithObjects:@"a", @"b", @"c", nil];
    printf("NSArray: count %lu, the runtime's class %d\n", (unsigned long)[arr count], [NSArray class] == objc_getClass("NSArray"));

    Protocol *p = @protocol(Shape);
    show("required instance area", protocol_getMethodDescription(p, @selector(area), YES, YES));
    show("optional instance scale:", protocol_getMethodDescription(p, @selector(scale:), NO, YES));
    show("optional class unit", protocol_getMethodDescription(p, @selector(unit), NO, NO));
    show("scale: as required", protocol_getMethodDescription(p, @selector(scale:), YES, YES));
    show("unit as an instance method", protocol_getMethodDescription(p, @selector(unit), NO, YES));
    show("incorporated baseMethod:", protocol_getMethodDescription(p, @selector(baseMethod:), YES, YES));
    show("unknown", protocol_getMethodDescription(p, @selector(description), YES, YES));
    show("no protocol", protocol_getMethodDescription(NULL, @selector(area), YES, YES));

    unsigned int n = 99;
    const char **names = objc_copyClassNamesForImage(argv[0], &n);
    int widget = 0;
    for (unsigned int i = 0; names && i < n; i++) {
        if (strcmp(names[i], "Widget") == 0) widget++;
    }
    printf("classes of this image: %u, Widget %d, terminated %d\n", n, widget, names != NULL && names[n] == NULL);
    free(names);
    n = 99;
    names = objc_copyClassNamesForImage("/no/such/image", &n);
    printf("unknown image: %s, count %u\n", names ? "names" : "NULL", n);

    printf("ivar layout: Widget %s, NSObject %s\n", class_getIvarLayout([Widget class]) ? "recorded" : "NULL",
           class_getIvarLayout([NSObject class]) ? "recorded" : "NULL");
    Class made = objc_allocateClassPair([NSObject class], "MadeLater", 0);
    class_addIvar(made, "x", 8, 3, "q");
    objc_registerClassPair(made);
    printf("ivar layout of a class made at run time: %s\n", class_getIvarLayout(made) ? "recorded" : "NULL");

    Widget *w = class_createInstance([Widget class], 16);
    char *extra = object_getIndexedIvars(w);
    size_t size = class_getInstanceSize([Widget class]);
    printf("indexed ivars: offset %td, size %zu, aligned %d\n", extra - (char *)(__bridge void *)w, size,
           (size_t)(extra - (char *)(__bridge void *)w) == ((size + 7) & ~(size_t)7));
    memset(extra, 0x5a, 16);
    [w baseMethod:7];
    printf("after writing them: a %ld, area %.1f\n", w->a, [w area]);
    Small *sm = class_createInstance([Small class], 8);
    char *sx = object_getIndexedIvars(sm);
    printf("indexed ivars of a %zu-byte instance: offset %td\n", class_getInstanceSize([Small class]), sx - (char *)(__bridge void *)sm);
    printf("nil: %p\n", object_getIndexedIvars(nil));
    return 0;
}
