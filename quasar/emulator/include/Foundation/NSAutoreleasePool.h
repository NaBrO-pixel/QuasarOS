/* Quasar SDK: NSAutoreleasePool (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSAUTORELEASEPOOL_H
#define QUASAR_NSAUTORELEASEPOOL_H

#include <Foundation/NSObjCRuntime.h>

/* For manual reference counting; ARC code uses @autoreleasepool. */
@interface NSAutoreleasePool : NSObject
+ (void)addObject:(id)anObject;
- (void)addObject:(id)anObject;
- (void)drain;
@end

#endif
