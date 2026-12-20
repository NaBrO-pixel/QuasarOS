/* Quasar SDK: NSDate (docs/FOUNDATION.md F2). Written for Quasar from
 * Apple's public documentation of Foundation; not an Apple header.
 * Declares only what Quasar implements. NSDate is toll-free bridged with
 * CFDate. */
#ifndef QUASAR_NSDATE_H
#define QUASAR_NSDATE_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>

typedef double NSTimeInterval;
#define NSTimeIntervalSince1970 978307200.0

@interface NSDate : NSObject
+ (instancetype)date;
@property (class, readonly, copy) NSDate *now;
+ (instancetype)dateWithTimeIntervalSinceNow:(NSTimeInterval)secs;
+ (instancetype)dateWithTimeIntervalSince1970:(NSTimeInterval)secs;
+ (instancetype)dateWithTimeIntervalSinceReferenceDate:(NSTimeInterval)ti;
+ (instancetype)dateWithTimeInterval:(NSTimeInterval)secsToBeAdded sinceDate:(NSDate *)date;
@property (class, readonly, copy) NSDate *distantPast;
@property (class, readonly, copy) NSDate *distantFuture;
@property (class, readonly) NSTimeInterval timeIntervalSinceReferenceDate;
- (instancetype)init;
- (instancetype)initWithTimeIntervalSinceReferenceDate:(NSTimeInterval)ti;
- (instancetype)initWithTimeIntervalSince1970:(NSTimeInterval)secs;
- (instancetype)initWithTimeIntervalSinceNow:(NSTimeInterval)secs;
- (instancetype)initWithTimeInterval:(NSTimeInterval)secsToBeAdded sinceDate:(NSDate *)date;
@property (readonly) NSTimeInterval timeIntervalSinceReferenceDate;
@property (readonly) NSTimeInterval timeIntervalSince1970;
@property (readonly) NSTimeInterval timeIntervalSinceNow;
- (NSTimeInterval)timeIntervalSinceDate:(NSDate *)anotherDate;
- (instancetype)dateByAddingTimeInterval:(NSTimeInterval)ti;
- (NSComparisonResult)compare:(NSDate *)other;
- (BOOL)isEqualToDate:(NSDate *)otherDate;
- (NSDate *)earlierDate:(NSDate *)anotherDate;
- (NSDate *)laterDate:(NSDate *)anotherDate;
/* "YYYY-MM-DD HH:MM:SS +0000", in UTC; the locale is not used. */
- (NSString *)descriptionWithLocale:(id)locale;
- (id)copyWithZone:(NSZone *)zone;
@end

#endif
