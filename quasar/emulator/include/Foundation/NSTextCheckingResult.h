/* Quasar SDK: NSTextCheckingResult (docs/FOUNDATION.md F7a). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Declares only what Quasar implements: regular expression
 * results (data detectors and spell checking are not planned). */
#ifndef QUASAR_NSTEXTCHECKINGRESULT_H
#define QUASAR_NSTEXTCHECKINGRESULT_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>

@class NSRegularExpression;

typedef unsigned long long NSTextCheckingType;
enum {
    NSTextCheckingTypeRegularExpression = 1ULL << 10
};

@interface NSTextCheckingResult : NSObject
@property (readonly) NSTextCheckingType resultType;
@property (readonly) NSRange range;
@property (readonly) NSUInteger numberOfRanges;
- (NSRange)rangeAtIndex:(NSUInteger)idx;
- (NSRange)rangeWithName:(NSString *)name;
@property (readonly, copy) NSRegularExpression *regularExpression;
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset;
+ (NSTextCheckingResult *)regularExpressionCheckingResultWithRanges:(NSRangePointer)ranges count:(NSUInteger)count regularExpression:(NSRegularExpression *)regularExpression;
@end

#endif
