/* The C runtime API: selectors, class queries, adding, replacing and
 * exchanging methods, method resolution, classes made at run time with
 * ivars, and the class list. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "rt.h"

static long plus_one(id self, SEL cmd, long x) { (void)self; (void)cmd; return x + 1; }
static long times_two(id self, SEL cmd, long x) { (void)self; (void)cmd; return x * 2; }

@interface Thing : Root
- (long)f:(long)x;
- (long)g:(long)x;
@end
@implementation Thing
- (long)f:(long)x { return x + 100; }
- (long)g:(long)x { return x + 200; }
@end

static int resolved;

@interface Lazy : Root
@end
@implementation Lazy
+ (BOOL)resolveInstanceMethod:(SEL)sel {
    if (sel == sel_registerName("dynamic:")) {
        resolved++;
        return class_addMethod(self, sel, (IMP)plus_one, "q@:q");
    }
    return NO;
}
+ (BOOL)resolveClassMethod:(SEL)sel {
    if (sel == sel_registerName("classDynamic:")) {
        resolved++;
        return class_addMethod(object_getClass((id)self), sel, (IMP)times_two, "q@:q");
    }
    return NO;
}
@end

typedef long (*LongFn)(id, SEL, long);
typedef long (*Getter)(id, SEL);

static long point_sum(id self, SEL cmd) {
    (void)cmd;
    Class c = object_getClass(self);
    char *base = (char *)self;
    long x = *(long *)(base + ivar_getOffset(class_getInstanceVariable(c, "x")));
    int y = *(int *)(base + ivar_getOffset(class_getInstanceVariable(c, "y")));
    return x + y;
}

int main(void) {
    SEL f = @selector(f:);
    SEL g = @selector(g:);
    printf("selectors: registered %d, uid %d, name %s\n", sel_registerName("f:") == f, sel_getUid("g:") == g, sel_getName(f));
    Class T = objc_getClass("Thing");
    printf("class %s; missing %d; meta %d %d; metaclass by name %d; superclass %s; size %zu\n", class_getName(T),
           objc_getClass("Nope") == 0, class_isMetaClass(T), class_isMetaClass(object_getClass((id)T)),
           objc_getMetaClass("Thing") == object_getClass((id)T), class_getName(class_getSuperclass(T)),
           class_getInstanceSize(T));
    Thing *t = [[Thing create] init];
    printf("f %ld\n", [t f:1]);
    printf("add existing f: %d\n", class_addMethod(T, f, (IMP)times_two, "q@:q"));
    SEL h = sel_registerName("h:");
    printf("add h: %d, responds %d %d\n", class_addMethod(T, h, (IMP)times_two, "q@:q"),
           class_respondsToSelector(T, h), class_respondsToSelector(T, sel_registerName("nope")));
    printf("h %ld\n", ((LongFn)objc_msgSend)((id)t, h, 5));
    IMP old = class_replaceMethod(T, f, (IMP)plus_one, "q@:q");
    printf("replaced f (old one returned %d): f %ld\n", old != 0, [t f:1]);
    printf("restored f: %ld\n", ((LongFn)class_replaceMethod(T, f, old, "q@:q")) == (LongFn)plus_one ? [t f:1] : -1L);
    Method mf = class_getInstanceMethod(T, f);
    Method mg = class_getInstanceMethod(T, g);
    IMP f0 = method_getImplementation(mf);
    method_exchangeImplementations(mf, mg);
    printf("exchanged: f %ld, g %ld\n", [t f:1], [t g:1]);
    IMP prev = method_setImplementation(mg, (IMP)times_two);
    printf("set g: %ld, previous was the original f %d\n", [t g:3], prev == f0);
    printf("method f: name %d, types %s, implementation %d\n", method_getName(mf) == f, method_getTypeEncoding(mf),
           class_getMethodImplementation(T, f) == method_getImplementation(mf));
    printf("class method create found %d, instance method create found %d\n",
           class_getClassMethod(T, @selector(create)) != 0, class_getInstanceMethod(T, @selector(create)) != 0);
    unsigned int n = 0;
    Method *list = class_copyMethodList(T, &n);
    int seen = 0;
    for (unsigned int i = 0; i < n; i++) {
        const char *s = sel_getName(method_getName(list[i]));
        if (!strcmp(s, "f:") || !strcmp(s, "g:") || !strcmp(s, "h:")) seen++;
    }
    printf("method list: %u methods, f: g: h: among them %d, ends with 0 %d\n", n, seen, list[n] == 0);
    free(list);

    Lazy *z = [[Lazy create] init];
    long r1 = ((LongFn)objc_msgSend)((id)z, sel_registerName("dynamic:"), 41);
    long r2 = ((LongFn)objc_msgSend)((id)z, sel_registerName("dynamic:"), 1);
    long r3 = ((LongFn)objc_msgSend)((id)[Lazy klass], sel_registerName("classDynamic:"), 21);
    printf("resolved: %ld %ld %ld after %d resolutions\n", r1, r2, r3, resolved);

    Class P = objc_allocateClassPair(T, "Point3", 0);
    printf("pair: made %d, name taken %d\n", P != 0, objc_allocateClassPair(T, "Thing", 0) == 0);
    printf("ivars: x %d, y %d, x again %d\n", class_addIvar(P, "x", 8, 3, "q"), class_addIvar(P, "y", 4, 2, "i"),
           class_addIvar(P, "x", 8, 3, "q"));
    class_addMethod(P, sel_registerName("sum"), (IMP)point_sum, "q@:");
    printf("before registering: found by name %d\n", objc_getClass("Point3") != 0);
    objc_registerClassPair(P);
    printf("after: found %d, ivar after registering %d, size %zu, offsets %td %td, ivar %s\n",
           objc_getClass("Point3") == P, class_addIvar(P, "z", 4, 2, "i"), class_getInstanceSize(P),
           ivar_getOffset(class_getInstanceVariable(P, "x")), ivar_getOffset(class_getInstanceVariable(P, "y")),
           ivar_getName(class_getInstanceVariable(P, "y")));
    id pt = class_createInstance(P, 0);
    *(long *)((char *)pt + ivar_getOffset(class_getInstanceVariable(P, "x"))) = 30;
    *(int *)((char *)pt + ivar_getOffset(class_getInstanceVariable(P, "y"))) = 12;
    printf("point: sum %ld, inherited f %ld, class %s, super %s\n", ((Getter)objc_msgSend)(pt, sel_registerName("sum")),
           ((LongFn)objc_msgSend)(pt, f, 1), object_getClassName(pt), class_getName(class_getSuperclass(object_getClass(pt))));
    object_dispose(pt);

    int count = objc_getClassList(NULL, 0);
    Class *all = malloc(sizeof(Class) * count);
    int again = objc_getClassList(all, count);
    int found = 0;
    for (int i = 0; i < again; i++) {
        if (all[i] == T || all[i] == P) found++;
    }
    printf("class list: %d classes (at least 4: %d), Thing and Point3 in it %d\n", count, count >= 4, found);
    free(all);
    [t destroy];
    [z destroy];
    return 0;
}
