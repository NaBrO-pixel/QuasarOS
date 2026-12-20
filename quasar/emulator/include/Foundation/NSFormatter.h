/* Quasar SDK: NSFormatter (docs/FOUNDATION.md F2b), the abstract
 * superclass of the formatters. Written for Quasar from Apple's public
 * documentation of Foundation; not an Apple header. */
#ifndef QUASAR_NSFORMATTER_H
#define QUASAR_NSFORMATTER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>

@interface NSFormatter : NSObject
/* nil in NSFormatter itself; subclasses override it. */
- (NSString *)stringForObjectValue:(id)obj;
@end

#endif
