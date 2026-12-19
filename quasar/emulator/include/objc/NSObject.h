/* Quasar SDK: the root class NSObject and the NSObject protocol
 * (docs/OBJC_RUNTIME.md §7, milestone O3). Written for Quasar from Apple's
 * public documentation of NSObject; not an Apple header. Declares only
 * what Quasar's libobjc provides (link with -lobjc).
 *
 * -description and -debugDescription come from Foundation (milestone O5),
 * as on macOS: a program that calls them links Foundation. */
#ifndef QUASAR_OBJC_NSOBJECT_H
#define QUASAR_OBJC_NSOBJECT_H

#include <objc/objc.h>

#ifdef __OBJC__

typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef struct _NSZone NSZone;
@class Protocol, NSString;

#if __has_feature(objc_arc)
#define QUASAR_ARC_UNAVAILABLE __attribute__((unavailable("not available in automatic reference counting mode")))
#else
#define QUASAR_ARC_UNAVAILABLE
#endif

@protocol NSObject
- (BOOL)isEqual:(id)object;
@property (readonly) NSUInteger hash;
@property (readonly) Class superclass;
- (Class)class;
- (instancetype)self;
- (id)performSelector:(SEL)aSelector;
- (id)performSelector:(SEL)aSelector withObject:(id)object;
- (id)performSelector:(SEL)aSelector withObject:(id)object1 withObject:(id)object2;
- (BOOL)isProxy;
- (BOOL)isKindOfClass:(Class)aClass;
- (BOOL)isMemberOfClass:(Class)aClass;
- (BOOL)conformsToProtocol:(Protocol *)aProtocol;
- (BOOL)respondsToSelector:(SEL)aSelector;
- (instancetype)retain QUASAR_ARC_UNAVAILABLE;
- (oneway void)release QUASAR_ARC_UNAVAILABLE;
- (instancetype)autorelease QUASAR_ARC_UNAVAILABLE;
- (NSUInteger)retainCount QUASAR_ARC_UNAVAILABLE;
- (NSZone *)zone QUASAR_ARC_UNAVAILABLE;
@property (readonly, copy) NSString *description;
@optional
@property (readonly, copy) NSString *debugDescription;
@end

__attribute__((objc_root_class))
@interface NSObject <NSObject> {
    Class isa;
}
+ (void)load;
+ (void)initialize;
- (instancetype)init;
+ (instancetype)new;
+ (instancetype)allocWithZone:(NSZone *)zone;
+ (instancetype)alloc;
- (void)dealloc;
- (id)copy;
- (id)mutableCopy;
+ (BOOL)instancesRespondToSelector:(SEL)aSelector;
+ (BOOL)conformsToProtocol:(Protocol *)protocol;
- (IMP)methodForSelector:(SEL)aSelector;
+ (IMP)instanceMethodForSelector:(SEL)aSelector;
- (void)doesNotRecognizeSelector:(SEL)aSelector;
- (id)forwardingTargetForSelector:(SEL)aSelector;
+ (BOOL)isSubclassOfClass:(Class)aClass;
+ (Class)superclass;
+ (Class)class;
+ (NSString *)description;
@end

#endif /* __OBJC__ */
#endif
