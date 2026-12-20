/* Quasar SDK: NSLocale (docs/FOUNDATION.md F2c, FD-6). Written for Quasar
 * from Apple's public documentation of Foundation; not an Apple header.
 * Toll-free bridged with CFLocale. A locale keeps any identifier, but its
 * data is en_US_POSIX's; localized names (displayNameForKey:value:) are not
 * available. */
#ifndef QUASAR_NSLOCALE_H
#define QUASAR_NSLOCALE_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>

@class NSArray;
@class NSDictionary;
@class NSCalendar;

typedef NSString *NSLocaleKey;
extern NSLocaleKey const NSLocaleIdentifier;
extern NSLocaleKey const NSLocaleLanguageCode;
extern NSLocaleKey const NSLocaleCountryCode;
extern NSLocaleKey const NSLocaleScriptCode;
extern NSLocaleKey const NSLocaleVariantCode;
extern NSLocaleKey const NSLocaleCalendarIdentifier;
extern NSLocaleKey const NSLocaleCalendar;
extern NSLocaleKey const NSLocaleDecimalSeparator;
extern NSLocaleKey const NSLocaleGroupingSeparator;
extern NSLocaleKey const NSLocaleUsesMetricSystem;
extern NSLocaleKey const NSLocaleMeasurementSystem;
extern NSLocaleKey const NSLocaleQuotationBeginDelimiterKey;
extern NSLocaleKey const NSLocaleQuotationEndDelimiterKey;
extern NSLocaleKey const NSLocaleAlternateQuotationBeginDelimiterKey;
extern NSLocaleKey const NSLocaleAlternateQuotationEndDelimiterKey;

typedef NSUInteger NSLocaleLanguageDirection;
enum {
    NSLocaleLanguageDirectionUnknown = 0,
    NSLocaleLanguageDirectionLeftToRight = 1,
    NSLocaleLanguageDirectionRightToLeft = 2,
    NSLocaleLanguageDirectionTopToBottom = 3,
    NSLocaleLanguageDirectionBottomToTop = 4
};

@interface NSLocale : NSObject
@property (class, readonly, copy) NSLocale *currentLocale;
@property (class, readonly, strong) NSLocale *autoupdatingCurrentLocale;
@property (class, readonly, copy) NSLocale *systemLocale;
+ (instancetype)localeWithLocaleIdentifier:(NSString *)ident;
- (instancetype)initWithLocaleIdentifier:(NSString *)string;
@property (class, readonly, copy) NSArray *availableLocaleIdentifiers;
@property (class, readonly, copy) NSArray *preferredLanguages;
+ (NSString *)canonicalLocaleIdentifierFromString:(NSString *)string;
+ (NSString *)canonicalLanguageIdentifierFromString:(NSString *)string;
+ (NSDictionary *)componentsFromLocaleIdentifier:(NSString *)string;
+ (NSString *)localeIdentifierFromComponents:(NSDictionary *)dict;
+ (NSLocaleLanguageDirection)characterDirectionForLanguage:(NSString *)isoLangCode;
- (id)objectForKey:(NSLocaleKey)key;
@property (readonly, copy) NSString *localeIdentifier;
@property (readonly, copy) NSString *languageCode;
@property (readonly, copy) NSString *countryCode;
@property (readonly, copy) NSString *regionCode;
@property (readonly, copy) NSString *scriptCode;
@property (readonly, copy) NSString *variantCode;
@property (readonly, copy) NSString *calendarIdentifier;
@property (readonly, copy) NSCalendar *calendar;
@property (readonly, copy) NSString *decimalSeparator;
@property (readonly, copy) NSString *groupingSeparator;
@property (readonly) BOOL usesMetricSystem;
@property (readonly, copy) NSString *quotationBeginDelimiter;
@property (readonly, copy) NSString *quotationEndDelimiter;
@property (readonly, copy) NSString *alternateQuotationBeginDelimiter;
@property (readonly, copy) NSString *alternateQuotationEndDelimiter;
@end

#endif
