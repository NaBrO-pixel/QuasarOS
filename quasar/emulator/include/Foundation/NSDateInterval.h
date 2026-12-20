/* Quasar SDK: NSDateInterval (docs/FOUNDATION.md F2b). Written for Quasar
 * from Apple's public documentation of Foundation; not an Apple header. */
#ifndef QUASAR_NSDATEINTERVAL_H
#define QUASAR_NSDATEINTERVAL_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSDate.h>

@interface NSDateInterval : NSObject
@property (readonly, copy) NSDate *startDate;
@property (readonly, copy) NSDate *endDate;
@property (readonly) NSTimeInterval duration;
- (instancetype)init;
/* A negative duration (or an end before the start) raises
 * NSInvalidArgumentException. */
- (instancetype)initWithStartDate:(NSDate *)startDate duration:(NSTimeInterval)duration;
- (instancetype)initWithStartDate:(NSDate *)startDate endDate:(NSDate *)endDate;
- (NSComparisonResult)compare:(NSDateInterval *)dateInterval;
- (BOOL)isEqualToDateInterval:(NSDateInterval *)dateInterval;
- (BOOL)intersectsDateInterval:(NSDateInterval *)dateInterval;
- (NSDateInterval *)intersectionWithDateInterval:(NSDateInterval *)dateInterval;
- (BOOL)containsDate:(NSDate *)date;
@end

#endif
