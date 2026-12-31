/* Quasar SDK: the Objective-C runtime's functions (docs/OBJC_RUNTIME.md
 * §7). Written for Quasar from Apple's public documentation of the
 * Objective-C runtime; not an Apple header. Declares only what Quasar's
 * libobjc provides (link with -lobjc).
 *
 * Differences from macOS: class_copyMethodList and objc_copyClassList
 * list in the runtime's table order; class_getMethodImplementation of a
 * selector nothing implements gives _objc_msgForward, which stops the
 * program as an unknown selector does (forwardingTargetForSelector: works
 * from milestone O3; forwardInvocation: needs NSInvocation, milestone
 * O5). */
#ifndef QUASAR_OBJC_RUNTIME_H
#define QUASAR_OBJC_RUNTIME_H

#include <objc/objc.h>
#include <stdint.h>

QUASAR_BEGIN

typedef struct objc_method *Method;
typedef struct objc_ivar *Ivar;
#ifdef __OBJC__
@class Protocol;
#else
typedef struct objc_object Protocol;
#endif

/* Classes */
Class objc_getClass(const char *name);
Class objc_lookUpClass(const char *name);
Class objc_getRequiredClass(const char *name);
Class objc_getMetaClass(const char *name);
int objc_getClassList(Class *buffer, int count);
Class *objc_copyClassList(unsigned int *outCount);
const char *class_getName(Class cls);
Class class_getSuperclass(Class cls);
BOOL class_isMetaClass(Class cls);
size_t class_getInstanceSize(Class cls);

/* Objects */
id class_createInstance(Class cls, size_t extraBytes);
id object_dispose(id obj);
Class object_getClass(id obj);
Class object_setClass(id obj, Class cls);
id object_getIvar(id obj, Ivar ivar);
void object_setIvar(id obj, Ivar ivar, id value);

/* Methods */
Method class_getInstanceMethod(Class cls, SEL name);
Method class_getClassMethod(Class cls, SEL name);
IMP class_getMethodImplementation(Class cls, SEL name);
BOOL class_respondsToSelector(Class cls, SEL sel);
BOOL class_addMethod(Class cls, SEL name, IMP imp, const char *types);
IMP class_replaceMethod(Class cls, SEL name, IMP imp, const char *types);
Method *class_copyMethodList(Class cls, unsigned int *outCount);
SEL method_getName(Method m);
IMP method_getImplementation(Method m);
const char *method_getTypeEncoding(Method m);
IMP method_setImplementation(Method m, IMP imp);
void method_exchangeImplementations(Method m1, Method m2);

/* Protocols */
Protocol *objc_getProtocol(const char *name);
const char *protocol_getName(Protocol *proto);
BOOL protocol_conformsToProtocol(Protocol *proto, Protocol *other);
BOOL protocol_isEqual(Protocol *proto, Protocol *other);
BOOL class_conformsToProtocol(Class cls, Protocol *protocol);
BOOL class_addProtocol(Class cls, Protocol *protocol);

/* A method of a protocol: its selector and type encoding. */
struct objc_method_description {
    SEL name;
    char *types;
};
/* The description of aSel in proto's required or optional, instance or
 * class methods (and those of the protocols it incorporates); {NULL, NULL}
 * when it has none. */
struct objc_method_description protocol_getMethodDescription(Protocol *proto, SEL aSel, BOOL isRequiredMethod, BOOL isInstanceMethod);

/* Images and layouts */
/* The names of the classes the image at path image defines, NULL-terminated;
 * free() the array. NULL for an image Quasar did not load. */
const char **objc_copyClassNamesForImage(const char *image, unsigned int *outCount);
/* The ivar layout the compiler recorded for cls; NULL for a class made at
 * run time. */
const uint8_t *class_getIvarLayout(Class cls);
/* The extra bytes class_createInstance allocated after obj's ivars. */
void *object_getIndexedIvars(id obj);

/* Instance variables */
Ivar class_getInstanceVariable(Class cls, const char *name);
const char *ivar_getName(Ivar v);
const char *ivar_getTypeEncoding(Ivar v);
ptrdiff_t ivar_getOffset(Ivar v);

/* Classes made at run time */
Class objc_allocateClassPair(Class superclass, const char *name, size_t extraBytes);
BOOL class_addIvar(Class cls, const char *name, size_t size, uint8_t alignment, const char *types);
void objc_registerClassPair(Class cls);
void objc_disposeClassPair(Class cls);

/* Associated objects */
typedef enum {
    OBJC_ASSOCIATION_ASSIGN = 0,
    OBJC_ASSOCIATION_RETAIN_NONATOMIC = 1,
    OBJC_ASSOCIATION_COPY_NONATOMIC = 3,
    OBJC_ASSOCIATION_RETAIN = 01401,
    OBJC_ASSOCIATION_COPY = 01403
} objc_AssociationPolicy;
void objc_setAssociatedObject(id object, const void *key, id value, objc_AssociationPolicy policy);
id objc_getAssociatedObject(id object, const void *key);
void objc_removeAssociatedObjects(id object);

/* Weak references (what ARC's __weak compiles to) */
id objc_loadWeak(id *location);
id objc_storeWeak(id *location, id obj);

QUASAR_END

#endif
