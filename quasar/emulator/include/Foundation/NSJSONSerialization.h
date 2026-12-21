/* Quasar SDK: NSJSONSerialization (docs/FOUNDATION.md F4b). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Declares only what Quasar implements: the stream methods are
 * planned, and JSON5 and an assumed top-level dictionary are read as
 * strict JSON. */
#ifndef QUASAR_NSJSONSERIALIZATION_H
#define QUASAR_NSJSONSERIALIZATION_H

#include <Foundation/NSObjCRuntime.h>

@class NSData, NSError;

typedef NSUInteger NSJSONReadingOptions;
enum {
    NSJSONReadingMutableContainers = 1UL << 0,
    NSJSONReadingMutableLeaves = 1UL << 1,
    NSJSONReadingFragmentsAllowed = 1UL << 2,
    NSJSONReadingJSON5Allowed = 1UL << 3,
    NSJSONReadingTopLevelDictionaryAssumed = 1UL << 4,
    NSJSONReadingAllowFragments = NSJSONReadingFragmentsAllowed
};
typedef NSUInteger NSJSONWritingOptions;
enum {
    NSJSONWritingPrettyPrinted = 1UL << 0,
    NSJSONWritingSortedKeys = 1UL << 1,
    NSJSONWritingFragmentsAllowed = 1UL << 2,
    NSJSONWritingWithoutEscapingSlashes = 1UL << 3
};

@interface NSJSONSerialization : NSObject
+ (BOOL)isValidJSONObject:(id)obj;
+ (NSData *)dataWithJSONObject:(id)obj options:(NSJSONWritingOptions)opt error:(NSError **)error;
+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error;
@end

#endif
