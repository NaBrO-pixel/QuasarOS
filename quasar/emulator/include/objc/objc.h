/* Quasar SDK: the basic Objective-C types (docs/OBJC_RUNTIME.md §7).
 * Written for Quasar from Apple's public documentation of the Objective-C
 * runtime; not an Apple header. Declares only what Quasar's libobjc
 * provides (link with -lobjc). The root class NSObject is declared in
 * <objc/NSObject.h>. */
#ifndef QUASAR_OBJC_OBJC_H
#define QUASAR_OBJC_OBJC_H

#include <quasar/_types.h>

QUASAR_BEGIN

typedef struct objc_class *Class;
typedef struct objc_object {
    Class isa;
} *id;
typedef struct objc_selector *SEL;
typedef id (*IMP)(id, SEL, ...);

/* BOOL is a signed char on x86_64 macOS. */
typedef signed char BOOL;
#define YES ((BOOL)1)
#define NO ((BOOL)0)

/* A null pointer of no particular type, as on macOS, so nil also passes
 * where a pointer to an object pointer is wanted (NSError **). */
#ifndef nil
#define nil ((void *)0)
#endif
#ifndef Nil
#define Nil ((void *)0)
#endif

SEL sel_registerName(const char *name);
SEL sel_getUid(const char *name);
const char *sel_getName(SEL sel);
BOOL sel_isEqual(SEL a, SEL b);
const char *object_getClassName(id obj);

QUASAR_END

#endif
