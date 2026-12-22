/* Quasar SDK: NSDateFormatter (docs/FOUNDATION.md F7b). Written for Quasar
 * from Apple's public documentation of Foundation and the date patterns of
 * Unicode TR35; not an Apple header. English names for every locale; the
 * Gregorian calendar only. */
#ifndef QUASAR_NSDATEFORMATTER_H
#define QUASAR_NSDATEFORMATTER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSFormatter.h>
#include <Foundation/NSDate.h>
#include <Foundation/NSTimeZone.h>
#include <Foundation/NSLocale.h>
#include <Foundation/NSCalendar.h>
#include <Foundation/NSArray.h>

typedef NSUInteger NSDateFormatterStyle;
enum {
    NSDateFormatterNoStyle = 0,
    NSDateFormatterShortStyle = 1,
    NSDateFormatterMediumStyle = 2,
    NSDateFormatterLongStyle = 3,
    NSDateFormatterFullStyle = 4
};

typedef NSUInteger NSDateFormatterBehavior;
enum {
    NSDateFormatterBehaviorDefault = 0,
    NSDateFormatterBehavior10_4 = 1040
};

@interface NSDateFormatter : NSFormatter
+ (NSString *)localizedStringFromDate:(NSDate *)date dateStyle:(NSDateFormatterStyle)dstyle timeStyle:(NSDateFormatterStyle)tstyle;
- (NSString *)stringFromDate:(NSDate *)date;
- (NSDate *)dateFromString:(NSString *)string;
- (BOOL)getObjectValue:(id *)obj forString:(NSString *)string errorDescription:(NSString **)error;
@property (copy) NSString *dateFormat;
@property NSDateFormatterStyle dateStyle;
@property NSDateFormatterStyle timeStyle;
@property (copy) NSTimeZone *timeZone;
@property (copy) NSLocale *locale;
@property (copy) NSCalendar *calendar;
@property (getter=isLenient) BOOL lenient;
@property (copy) NSDate *defaultDate;
@property (copy) NSDate *twoDigitStartDate;
@property (copy) NSString *AMSymbol;
@property (copy) NSString *PMSymbol;
@property BOOL doesRelativeDateFormatting;
@property NSDateFormatterBehavior formatterBehavior;
@property (readonly, copy) NSArray *monthSymbols;
@property (readonly, copy) NSArray *shortMonthSymbols;
@property (readonly, copy) NSArray *veryShortMonthSymbols;
@property (readonly, copy) NSArray *weekdaySymbols;
@property (readonly, copy) NSArray *shortWeekdaySymbols;
@property (readonly, copy) NSArray *veryShortWeekdaySymbols;
@property (readonly, copy) NSArray *eraSymbols;
@property (readonly, copy) NSArray *longEraSymbols;
@property (readonly, copy) NSArray *quarterSymbols;
@property (readonly, copy) NSArray *shortQuarterSymbols;
@end

#endif
