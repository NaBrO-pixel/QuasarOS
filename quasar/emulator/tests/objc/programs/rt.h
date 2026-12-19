/* The Objective-C runtime functions the runtime tests use, declared for
 * Quasar's tests from the public documentation of <objc/runtime.h> and
 * <objc/message.h> (no Apple header is used), and a minimal root class
 * of the programs' own, whose objects are made with class_createInstance
 * (the O2 programs; arc.m and mrc.m use NSObject). Messages that clang would turn into runtime calls
 * (alloc, new, class) are avoided: the programs are also built with
 * -fno-objc-convert-messages-to-runtime-calls. */
#ifndef RT_H
#define RT_H
#include <stddef.h>
#include <stdint.h>

typedef struct objc_class *Class;
typedef struct objc_object { Class isa; } *id;
typedef struct objc_selector *SEL;
typedef id (*IMP)(id, SEL, ...);
typedef signed char BOOL;
#define YES ((BOOL)1)
#define NO ((BOOL)0)
#define nil ((id)0)
typedef struct objc_method *Method;
typedef struct objc_ivar *Ivar;
@class Protocol;

id objc_msgSend(id self, SEL op, ...);
Class objc_getClass(const char *name);
Class objc_getMetaClass(const char *name);
int objc_getClassList(Class *buffer, int count);
Class object_getClass(id obj);
const char *object_getClassName(id obj);
const char *class_getName(Class cls);
Class class_getSuperclass(Class cls);
BOOL class_isMetaClass(Class cls);
size_t class_getInstanceSize(Class cls);
id class_createInstance(Class cls, size_t extraBytes);
id object_dispose(id obj);
SEL sel_registerName(const char *name);
SEL sel_getUid(const char *name);
const char *sel_getName(SEL sel);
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
Protocol *objc_getProtocol(const char *name);
const char *protocol_getName(Protocol *p);
BOOL protocol_conformsToProtocol(Protocol *proto, Protocol *other);
BOOL class_conformsToProtocol(Class cls, Protocol *protocol);
BOOL class_addProtocol(Class cls, Protocol *protocol);
Class objc_allocateClassPair(Class superclass, const char *name, size_t extraBytes);
BOOL class_addIvar(Class cls, const char *name, size_t size, uint8_t alignment, const char *types);
void objc_registerClassPair(Class cls);
Ivar class_getInstanceVariable(Class cls, const char *name);
const char *ivar_getName(Ivar v);
ptrdiff_t ivar_getOffset(Ivar v);

__attribute__((objc_root_class))
@interface Root {
    Class isa;
}
+ (id)create;
+ (Class)klass;
- (id)init;
- (void)destroy;
@end

#ifndef RT_NO_ROOT
@implementation Root
+ (id)create { return class_createInstance(self, 0); }
+ (Class)klass { return self; }
- (id)init { return self; }
- (void)destroy { object_dispose(self); }
@end
#endif
#endif
