/* Quasar SDK: NSMethodSignature (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSMETHODSIGNATURE_H
#define QUASAR_NSMETHODSIGNATURE_H

#include <Foundation/NSObjCRuntime.h>

@interface NSMethodSignature : NSObject
+ (NSMethodSignature *)signatureWithObjCTypes:(const char *)types;
@property (readonly) NSUInteger numberOfArguments;
- (const char *)getArgumentTypeAtIndex:(NSUInteger)idx;
@property (readonly) const char *methodReturnType;
@property (readonly) NSUInteger methodReturnLength;
@property (readonly) NSUInteger frameLength;
- (BOOL)isOneway;
@end

@interface NSObject (QuasarForwarding)
- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector;
+ (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector;
+ (NSMethodSignature *)instanceMethodSignatureForSelector:(SEL)aSelector;
@end

#endif
