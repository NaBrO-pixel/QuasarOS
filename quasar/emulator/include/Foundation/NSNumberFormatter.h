/* Quasar SDK: NSNumberFormatter (docs/FOUNDATION.md F7b). Written for
 * Quasar from Apple's public documentation of Foundation and the number
 * patterns of Unicode TR35; not an Apple header. Every locale formats as
 * en_US_POSIX does. */
#ifndef QUASAR_NSNUMBERFORMATTER_H
#define QUASAR_NSNUMBERFORMATTER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSFormatter.h>
#include <Foundation/NSValue.h>
#include <Foundation/NSLocale.h>

typedef NSUInteger NSNumberFormatterStyle;
enum {
    NSNumberFormatterNoStyle = 0,
    NSNumberFormatterDecimalStyle = 1,
    NSNumberFormatterCurrencyStyle = 2,
    NSNumberFormatterPercentStyle = 3,
    NSNumberFormatterScientificStyle = 4,
    NSNumberFormatterSpellOutStyle = 5,
    NSNumberFormatterOrdinalStyle = 6,
    NSNumberFormatterCurrencyISOCodeStyle = 8,
    NSNumberFormatterCurrencyPluralStyle = 9,
    NSNumberFormatterCurrencyAccountingStyle = 10
};

typedef NSUInteger NSNumberFormatterRoundingMode;
enum {
    NSNumberFormatterRoundCeiling = 0,
    NSNumberFormatterRoundFloor = 1,
    NSNumberFormatterRoundDown = 2,
    NSNumberFormatterRoundUp = 3,
    NSNumberFormatterRoundHalfEven = 4,
    NSNumberFormatterRoundHalfDown = 5,
    NSNumberFormatterRoundHalfUp = 6
};

@class NSCoder;

@interface NSNumberFormatter : NSFormatter
/* Decoding from a nib (APPKIT.md A9c2b, NIBS.md §10); encoding is
 * not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
+ (NSString *)localizedStringFromNumber:(NSNumber *)num numberStyle:(NSNumberFormatterStyle)nstyle;
- (NSString *)stringFromNumber:(NSNumber *)number;
- (NSNumber *)numberFromString:(NSString *)string;
- (BOOL)getObjectValue:(id *)obj forString:(NSString *)string errorDescription:(NSString **)error;
@property NSNumberFormatterStyle numberStyle;
@property (copy) NSString *positiveFormat;
@property (copy) NSString *negativeFormat;
@property (copy) NSString *format;
@property NSUInteger minimumIntegerDigits;
@property NSUInteger maximumIntegerDigits;
@property NSUInteger minimumFractionDigits;
@property NSUInteger maximumFractionDigits;
@property BOOL usesGroupingSeparator;
@property NSUInteger groupingSize;
@property NSUInteger secondaryGroupingSize;
@property NSNumberFormatterRoundingMode roundingMode;
@property BOOL usesSignificantDigits;
@property NSUInteger minimumSignificantDigits;
@property NSUInteger maximumSignificantDigits;
@property BOOL alwaysShowsDecimalSeparator;
@property (getter=isLenient) BOOL lenient;
@property BOOL allowsFloats;
@property (copy) NSNumber *multiplier;
@property (copy) NSNumber *minimum;
@property (copy) NSNumber *maximum;
@property (copy) NSLocale *locale;
@property (copy) NSString *positivePrefix;
@property (copy) NSString *positiveSuffix;
@property (copy) NSString *negativePrefix;
@property (copy) NSString *negativeSuffix;
@property (copy) NSString *decimalSeparator;
@property (copy) NSString *groupingSeparator;
@property (copy) NSString *currencySymbol;
@property (copy) NSString *currencyCode;
@property (copy) NSString *percentSymbol;
@property (copy) NSString *nilSymbol;
@property (copy) NSString *zeroSymbol;
@property (copy) NSString *notANumberSymbol;
@property (copy) NSString *positiveInfinitySymbol;
@property (copy) NSString *negativeInfinitySymbol;
@property (copy) NSString *minusSign;
@property (copy) NSString *plusSign;
@property (copy) NSString *exponentSymbol;
@end

#endif
