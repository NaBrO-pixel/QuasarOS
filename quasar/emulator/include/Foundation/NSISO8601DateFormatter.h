/* Quasar SDK: NSISO8601DateFormatter (docs/FOUNDATION.md F2b). Written for
 * Quasar from Apple's public documentation of Foundation; not an Apple
 * header. Reading is strict: the form the options describe, with "Z",
 * "+hh:mm" or "+hhmm" as the time zone. */
#ifndef QUASAR_NSISO8601DATEFORMATTER_H
#define QUASAR_NSISO8601DATEFORMATTER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSFormatter.h>
#include <Foundation/NSDate.h>
#include <Foundation/NSTimeZone.h>

typedef NSUInteger NSISO8601DateFormatOptions;
enum {
    NSISO8601DateFormatWithYear = 1UL,
    NSISO8601DateFormatWithMonth = 2UL,
    NSISO8601DateFormatWithWeekOfYear = 4UL,
    NSISO8601DateFormatWithDay = 16UL,
    NSISO8601DateFormatWithTime = 32UL,
    NSISO8601DateFormatWithTimeZone = 64UL,
    NSISO8601DateFormatWithSpaceBetweenDateAndTime = 128UL,
    NSISO8601DateFormatWithDashSeparatorInDate = 256UL,
    NSISO8601DateFormatWithColonSeparatorInTime = 512UL,
    NSISO8601DateFormatWithColonSeparatorInTimeZone = 1024UL,
    NSISO8601DateFormatWithFractionalSeconds = 2048UL,
    NSISO8601DateFormatWithFullDate = 275UL,
    NSISO8601DateFormatWithFullTime = 1632UL,
    NSISO8601DateFormatWithInternetDateTime = 1907UL
};

@interface NSISO8601DateFormatter : NSFormatter
@property (copy) NSTimeZone *timeZone;
@property NSISO8601DateFormatOptions formatOptions;
- (instancetype)init;
- (NSString *)stringFromDate:(NSDate *)date;
- (NSDate *)dateFromString:(NSString *)string;
+ (NSString *)stringFromDate:(NSDate *)date timeZone:(NSTimeZone *)timeZone formatOptions:(NSISO8601DateFormatOptions)formatOptions;
@end

#endif
