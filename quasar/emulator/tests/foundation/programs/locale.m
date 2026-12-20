/* NSLocale, toll-free bridged with CFLocale (docs/FOUNDATION.md F2c, FD-6),
 * built with -fobjc-arc and -fobjc-exceptions. The modes:
 *   locale           identifiers, parts, en_US_POSIX's data, errors
 *   locale current   the current locale and preferred languages (run.sh
 *                    sets LC_ALL, LC_MESSAGES, LANG and LANGUAGE) */
#include <stdio.h>
#include <string.h>
#include <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>

static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}
static const char *s(NSString *v) { return v ? v.UTF8String : "(nil)"; }

static void parts(NSString *ident) {
    NSLocale *l = [NSLocale localeWithLocaleIdentifier:ident];
    printf("%s -> %s lang %s script %s region %s variant %s metric %d\n", ident.UTF8String, s(l.localeIdentifier), s(l.languageCode),
           s(l.scriptCode), s(l.countryCode), s(l.variantCode), l.usesMetricSystem);
}

static void identifiers(void) {
    parts(@"de-de");
    parts(@"zh-hant-tw");
    parts(@"en_US_POSIX");
    parts(@"en_LR");
    parts(@"fr");
    parts(@"es_419");
    parts(@"sr_Latn_RS@calendar=gregorian");
    parts(@"not a locale!");
    printf("canonical %s %s %s %s\n", [NSLocale canonicalLocaleIdentifierFromString:@"EN-us"].UTF8String,
           [NSLocale canonicalLocaleIdentifierFromString:@"sr-latn-rs@CALENDAR=gregorian"].UTF8String,
           [NSLocale canonicalLanguageIdentifierFromString:@"en_US"].UTF8String,
           [NSLocale canonicalLocaleIdentifierFromString:@"1x"].UTF8String);
    NSDictionary *c = [NSLocale componentsFromLocaleIdentifier:@"zh_Hant_TW@collation=stroke"];
    printf("components %lu %s %s %s %s\n", (unsigned long)c.count, s(c[NSLocaleLanguageCode]), s(c[NSLocaleScriptCode]),
           s(c[NSLocaleCountryCode]), s(c[@"collation"]));
    NSDictionary *v = @{NSLocaleLanguageCode : @"en", NSLocaleVariantCode : @"POSIX"};
    printf("from components %s %s nil %d\n", [NSLocale localeIdentifierFromComponents:c].UTF8String,
           [NSLocale localeIdentifierFromComponents:v].UTF8String,
           [NSLocale localeIdentifierFromComponents:@{NSLocaleCountryCode : @"US"}] == nil);
    NSDictionary *k2 = [NSLocale componentsFromLocaleIdentifier:@"en_US@numbers=latn;calendar=gregorian"];
    printf("keywords %lu %s\n", (unsigned long)k2.count, [NSLocale localeIdentifierFromComponents:k2].UTF8String);
    printf("direction %lu %lu %lu\n", (unsigned long)[NSLocale characterDirectionForLanguage:@"ar"],
           (unsigned long)[NSLocale characterDirectionForLanguage:@"en"], (unsigned long)[NSLocale characterDirectionForLanguage:@"he-IL"]);
}

static void data(void) {
    NSLocale *l = [NSLocale localeWithLocaleIdentifier:@"de_DE"];
    printf("data %s %s %s%s %s%s %s %d\n", l.decimalSeparator.UTF8String, l.groupingSeparator.UTF8String,
           l.quotationBeginDelimiter.UTF8String, l.quotationEndDelimiter.UTF8String, l.alternateQuotationBeginDelimiter.UTF8String,
           l.alternateQuotationEndDelimiter.UTF8String, l.calendarIdentifier.UTF8String, [l.calendar isKindOfClass:[NSCalendar class]]);
    printf("keys %s %s %s unknown %d\n", s([l objectForKey:NSLocaleIdentifier]), s([l objectForKey:NSLocaleCountryCode]),
           s([l objectForKey:NSLocaleMeasurementSystem]), [l objectForKey:@"no such key"] == nil);
    printf("metric key %d %d\n", [[l objectForKey:NSLocaleUsesMetricSystem] boolValue],
           [[[NSLocale localeWithLocaleIdentifier:@"en_US"] objectForKey:NSLocaleUsesMetricSystem] boolValue]);
    printf("system '%s' available %lu %s\n", NSLocale.systemLocale.localeIdentifier.UTF8String,
           (unsigned long)NSLocale.availableLocaleIdentifiers.count, [NSLocale.availableLocaleIdentifiers[0] UTF8String]);
    NSLocale *a = [NSLocale localeWithLocaleIdentifier:@"de-de"];
    printf("equal %d %d hash %d copy %d\n", [a isEqual:l], [a isEqual:[NSLocale localeWithLocaleIdentifier:@"de_AT"]], a.hash == l.hash,
           [[a copy] isEqual:a]);

    CFLocaleRef cf = CFLocaleCreate(NULL, CFSTR("ja_JP"));
    NSLocale *ns = (__bridge NSLocale *)cf;
    printf("CF %d %s %s %s bad %d direction %ld\n", [ns isKindOfClass:[NSLocale class]], s(ns.localeIdentifier),
           s((__bridge NSString *)CFLocaleGetValue(cf, kCFLocaleCountryCode)), s(ns.languageCode),
           CFLocaleCreate(NULL, CFSTR("??")) == NULL, (long)CFLocaleGetLanguageCharacterDirection(CFSTR("he")));
    CFStringRef canon = CFLocaleCreateCanonicalLocaleIdentifierFromString(NULL, CFSTR("pt-br"));
    printf("CF canonical %s same key %d\n", [(__bridge NSString *)canon UTF8String], kCFLocaleLanguageCode == (__bridge CFStringRef)NSLocaleLanguageCode);
    CFRelease(canon);
    CFRelease(cf);
}

static void errors(void) {
    raises("nil identifier", ^{ (void)[NSLocale localeWithLocaleIdentifier:(NSString *)nil]; });
    raises("components nil", ^{ (void)[NSLocale componentsFromLocaleIdentifier:(NSString *)nil]; });
    raises("from components not a dictionary", ^{ (void)[NSLocale localeIdentifierFromComponents:(NSDictionary *)@"x"]; });
    raises("canonical nil", ^{ (void)[NSLocale canonicalLocaleIdentifierFromString:(NSString *)nil]; });
}

static void current(void) {
    NSLocale *l = NSLocale.currentLocale;
    printf("current %s lang %s region %s preferred", l.localeIdentifier.UTF8String, s(l.languageCode), s(l.countryCode));
    for (NSString *p in NSLocale.preferredLanguages) printf(" %s", p.UTF8String);
    printf("\n");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "current") == 0) {
            current();
            return 0;
        }
        identifiers();
        data();
        errors();
    }
    return 0;
}
