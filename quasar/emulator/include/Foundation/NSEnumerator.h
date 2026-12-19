/* Quasar SDK: fast enumeration and NSEnumerator (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSENUMERATOR_H
#define QUASAR_NSENUMERATOR_H

#include <Foundation/NSObjCRuntime.h>

@class NSArray;

typedef struct {
    unsigned long state;
    id __unsafe_unretained *itemsPtr;
    unsigned long *mutationsPtr;
    unsigned long extra[5];
} NSFastEnumerationState;

@protocol NSFastEnumeration
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained[])buffer
                                    count:(NSUInteger)len;
@end

@interface NSEnumerator : NSObject <NSFastEnumeration>
- (id)nextObject;
@property (readonly, copy) NSArray *allObjects;
@end

#endif
