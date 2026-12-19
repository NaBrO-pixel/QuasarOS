/* Quasar SDK: NSNull (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSNULL_H
#define QUASAR_NSNULL_H

#include <Foundation/NSObjCRuntime.h>

@interface NSNull : NSObject
+ (NSNull *)null;
@end

#endif
