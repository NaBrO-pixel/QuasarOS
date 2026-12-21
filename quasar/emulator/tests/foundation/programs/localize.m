/* Localized strings (docs/FOUNDATION.md F4e), built with -fobjc-arc.
 * argv[1] is a flat bundle made by tests/foundation/run.sh (Loc.bundle:
 * development region en; en, fr and de .lproj directories; tables in
 * OpenStep text, UTF-16 and binary; a malformed table). The program's
 * own directory, its main bundle, has en.lproj/Localizable.strings. */
#import <Foundation/Foundation.h>
#include <stdio.h>

static const char *s(id v) { return v ? [[v description] UTF8String] : "(nil)"; }

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) return 2;
        NSBundle *b = [NSBundle bundleWithPath:@(argv[1])];
        printf("bundle %d dev %s localizations %s\n", b != nil, s(b.developmentLocalization),
               [b.localizations componentsJoinedByString:@","].UTF8String);
        printf("preferred %s\n", [b.preferredLocalizations componentsJoinedByString:@","].UTF8String);
        // The default table (Localizable), another table, missing keys and tables.
        printf("hello %s\n", s(NSLocalizedStringFromTableInBundle(@"hello", nil, b, @"a greeting")));
        printf("escapes [%s]\n", s([b localizedStringForKey:@"escapes" value:nil table:nil]));
        printf("only-en %s\n", s([b localizedStringForKey:@"only-en" value:nil table:nil]));
        printf("missing %s\n", s([b localizedStringForKey:@"missing" value:nil table:nil]));
        printf("missing with value %s\n", s(NSLocalizedStringWithDefaultValue(@"missing", nil, b, @"fallback", @"")));
        printf("missing with empty value %s\n", s([b localizedStringForKey:@"missing" value:@"" table:nil]));
        printf("other table %s\n", s(NSLocalizedStringFromTableInBundle(@"title", @"Other", b, @"")));
        printf("no table %s\n", s([b localizedStringForKey:@"title" value:@"v" table:@"Nothing"]));
        printf("utf16 table %s\n", s([b localizedStringForKey:@"wide" value:nil table:@"Wide"]));
        printf("utf16be table %s\n", s([b localizedStringForKey:@"big" value:nil table:@"WideBE"]));
        printf("bad utf16 table %s\n", s([b localizedStringForKey:@"k" value:@"refused" table:@"BadWide"]));
        printf("binary table %s\n", s([b localizedStringForKey:@"packed" value:nil table:@"Packed"]));
        printf("malformed table %s\n", s([b localizedStringForKey:@"x" value:nil table:@"Broken"]));
        printf("nil key %s\n", s([b localizedStringForKey:nil value:@"v" table:nil]));
        // Localized resources and the information dictionary.
        printf("resource %s\n", s([[b pathForResource:@"flag" ofType:@"txt"] lastPathComponent]));
        printf("resource text %s\n", s([NSString stringWithContentsOfFile:[b pathForResource:@"flag" ofType:@"txt"] encoding:NSUTF8StringEncoding error:nil]));
        printf("name %s info %s localized %s\n", s([b objectForInfoDictionaryKey:@"CFBundleName"]), s(b.infoDictionary[@"CFBundleName"]),
               s(b.localizedInfoDictionary[@"CFBundleName"]));
        // CF.
        CFBundleRef cb = CFBundleCreate(NULL, (__bridge CFURLRef)[NSURL fileURLWithPath:@(argv[1])]);
        CFStringRef cs = CFBundleCopyLocalizedString(cb, CFSTR("hello"), CFSTR("v"), NULL);
        printf("cf hello %s\n", s((__bridge id)cs));
        CFRelease(cs);
        cs = CFCopyLocalizedStringFromTableInBundle(CFSTR("title"), CFSTR("Other"), cb, "comment");
        printf("cf other %s\n", s((__bridge id)cs));
        CFRelease(cs);
        CFDictionaryRef local = CFBundleGetLocalInfoDictionary(cb);
        printf("cf local %s\n", local ? s(((__bridge NSDictionary *)local)[@"CFBundleName"]) : "(none)");
        CFRelease(cb);
        // Choosing among localizations.
        NSArray *offered = @[ @"de", @"fr", @"en" ];
        printf("from array %s\n", [[NSBundle preferredLocalizationsFromArray:offered] componentsJoinedByString:@","].UTF8String);
        printf("for preferences %s\n",
               [[NSBundle preferredLocalizationsFromArray:offered forPreferences:@[ @"it", @"de-AT" ]] componentsJoinedByString:@","].UTF8String);
        printf("from nothing %lu\n", (unsigned long)[[NSBundle preferredLocalizationsFromArray:@[]] count]);
        // The main bundle (the program's directory).
        printf("main %s %s\n", s(NSLocalizedString(@"main-key", @"")), s(NSLocalizedString(@"absent", @"")));
        CFStringRef mc = CFCopyLocalizedString(CFSTR("main-key"), "comment");
        printf("main cf %s\n", s((__bridge id)mc));
        CFRelease(mc);
    }
    return 0;
}
