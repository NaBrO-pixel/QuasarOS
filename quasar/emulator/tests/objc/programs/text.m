/* NSString's text methods, path methods and NSScanner (docs/FOUNDATION.md
 * F1d), built with -fobjc-arc and -fobjc-exceptions. Case mapping and
 * normalization of non-Latin text are checked against the Unicode Character
 * Database 15.1.0 (the expected values were checked with Python's
 * unicodedata, which has the same version); path methods
 * against the examples in Apple's NSString documentation; scanners on
 * numbers and malformed input. Errors are caught and printed by name.
 * Lines that show where Quasar documents a difference from macOS: the
 * case-insensitive comparison of "straße" with "STRASSE" (simple folding,
 * so not equal) and lossy ASCII ('?' for each character that cannot be
 * held). */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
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
static void put(const char *label, NSString *s) { printf("%s [%s]\n", label, s == nil ? "(nil)" : s.UTF8String); }
static void hex(const char *label, NSString *s) {
    printf("%s", label);
    for (NSUInteger i = 0; i < s.length; i++) printf(" %04X", [s characterAtIndex:i]);
    printf("\n");
}
static void range(const char *label, NSRange r) {
    if (r.location == NSNotFound) printf("%s not found\n", label);
    else printf("%s {%lu, %lu}\n", label, (unsigned long)r.location, (unsigned long)r.length);
}
static void list(const char *label, NSArray *a) {
    printf("%s %lu:", label, (unsigned long)a.count);
    for (NSString *s in a) printf(" [%s]", s.UTF8String);
    printf("\n");
}

static void cases(void) {
    put("upper", @"stra\u00dfe \u0131 i \u0149".uppercaseString);
    put("lower", @"\u0391\u039f\u03a3 \u039f\u0394\u039f\u03a3 \u03a3".lowercaseString);
    put("lower I-dot", @"\u0130".lowercaseString);
    hex("lower I-dot units", @"\u0130".lowercaseString);
    put("upper ligature", @"\ufb03".uppercaseString);
    put("capitalized", @"hello wORLD\tnew\nline \u01c6ungla".capitalizedString);
    put("capitalized greek", @"\u03b1\u03a3\u03a3\u03a3 \u03b2".capitalizedString);
    put("localized", [@"Ab" uppercaseStringWithLocale:nil]);
    put("deseret upper", @"\U00010428".uppercaseString);
    printf("deseret length %lu\n", (unsigned long)@"\U00010428".uppercaseString.length);
    printf("ci compare %ld %ld %ld\n", (long)[@"\u03a3\u0391" caseInsensitiveCompare:@"\u03c3\u03b1"],
           (long)[@"stra\u00dfe" caseInsensitiveCompare:@"STRASSE"], (long)[@"\u00c9" compare:@"\u00e9" options:NSCaseInsensitiveSearch]);
    range("ci search", [@"\u039a\u0391\u039b\u0397" rangeOfString:@"\u03bb\u03b7" options:NSCaseInsensitiveSearch]);
}

static void normalization(void) {
    NSString *composed = @"\u00e9\u00c5\u1e69";
    hex("nfd", composed.decomposedStringWithCanonicalMapping);
    hex("nfc", composed.decomposedStringWithCanonicalMapping.precomposedStringWithCanonicalMapping);
    printf("round trip %d\n", [composed.decomposedStringWithCanonicalMapping.precomposedStringWithCanonicalMapping isEqualToString:composed]);
    hex("nfkd", @"\ufb01\u2460\u00bd".decomposedStringWithCompatibilityMapping);
    hex("nfkc", @"\ufb01\u2460\u00bd".precomposedStringWithCompatibilityMapping);
    hex("hangul nfd", @"\uac01".decomposedStringWithCanonicalMapping);
    hex("hangul nfc", @"\u1100\u1161\u11a8".precomposedStringWithCanonicalMapping);
    hex("ordering", @"a\u0301\u0323".decomposedStringWithCanonicalMapping);
    put("fold case", [@"Stra\u00dfe" stringByFoldingWithOptions:NSCaseInsensitiveSearch locale:nil]);
    put("fold diacritics", [@"r\u00e9sum\u00e9 \u00c5" stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil]);
    put("fold width", [@"\uff21\uff42\uff43" stringByFoldingWithOptions:NSWidthInsensitiveSearch locale:nil]);
    CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, CFSTR("e\u0301"));
    CFStringNormalize(m, kCFStringNormalizationFormC);
    hex("CF normalize", (__bridge NSString *)m);
    CFStringCapitalize(m, NULL);
    hex("CF capitalize", (__bridge NSString *)m);
    CFRelease(m);
}

static void charsets(void) {
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    put("trim", [@" \t\n hello world \u3000\n" stringByTrimmingCharactersInSet:ws]);
    put("trim all", [@"   " stringByTrimmingCharactersInSet:ws]);
    put("trim digits", [@"123abc456" stringByTrimmingCharactersInSet:[NSCharacterSet decimalDigitCharacterSet]]);
    NSCharacterSet *emoji = [NSCharacterSet characterSetWithRange:NSMakeRange(0x1F600, 0x50)];
    hex("trim pair", [@"\U0001F600x\U0001F601" stringByTrimmingCharactersInSet:emoji]);
    range("char", [@"abc123" rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]]);
    range("char back", [@"abc123" rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet] options:NSBackwardsSearch]);
    range("char anchored", [@"abc123" rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet] options:NSAnchoredSearch]);
    range("char in range", [@"a1b2c3" rangeOfCharacterFromSet:[NSCharacterSet letterCharacterSet] options:0 range:NSMakeRange(3, 3)]);
    range("char pair", [@"ab\U0001F600" rangeOfCharacterFromSet:emoji]);
    range("char pair back", [@"\U0001F600ab" rangeOfCharacterFromSet:emoji options:NSBackwardsSearch]);
    range("char none", [@"abc" rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]]);
    list("split", [@"a, b;;c" componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",; "]]);
    list("split none", [@"abc" componentsSeparatedByCharactersInSet:ws]);
    list("split empty", [@"" componentsSeparatedByCharactersInSet:ws]);
    CFRange found;
    Boolean ok = CFStringFindCharacterFromSet(CFSTR("xyz7"), CFCharacterSetGetPredefined(kCFCharacterSetDecimalDigit),
                                              CFRangeMake(0, 4), 0, &found);
    printf("CF find %d {%ld, %ld}\n", ok, (long)found.location, (long)found.length);
    CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, CFSTR("  \n padded \t "));
    CFStringTrimWhitespace(m);
    put("CF trim whitespace", (__bridge NSString *)m);
    CFStringReplaceAll(m, CFSTR("xxabcxxx"));
    CFStringTrim(m, CFSTR("xx"));
    put("CF trim", (__bridge NSString *)m);
    CFRelease(m);
}

static void replacing(void) {
    NSString *s = @"one two one two one";
    range("in range", [s rangeOfString:@"one" options:0 range:NSMakeRange(1, 18)]);
    range("in range back", [s rangeOfString:@"ONE" options:NSBackwardsSearch | NSCaseInsensitiveSearch range:NSMakeRange(0, 18)]);
    put("replace range", [s stringByReplacingOccurrencesOfString:@"one" withString:@"1" options:0 range:NSMakeRange(4, 15)]);
    put("replace ci", [s stringByReplacingOccurrencesOfString:@"TWO" withString:@"2" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)]);
    put("replace anchored", [s stringByReplacingOccurrencesOfString:@"one" withString:@"1" options:NSAnchoredSearch range:NSMakeRange(0, s.length)]);
    put("replace anchored back", [s stringByReplacingOccurrencesOfString:@"one" withString:@"1" options:NSAnchoredSearch | NSBackwardsSearch range:NSMakeRange(0, s.length)]);
    put("replace grow", [@"aaa" stringByReplacingOccurrencesOfString:@"a" withString:@"aa" options:0 range:NSMakeRange(0, 3)]);
    put("replace chars", [@"hello" stringByReplacingCharactersInRange:NSMakeRange(1, 3) withString:@"ipp"]);
    NSMutableString *m = [s mutableCopy];
    NSUInteger n = [m replaceOccurrencesOfString:@"two" withString:@"2" options:0 range:NSMakeRange(0, m.length)];
    printf("replaced %lu: %s\n", (unsigned long)n, m.UTF8String);
    put("prefix", [@"Hello world" commonPrefixWithString:@"Help" options:0]);
    put("prefix ci", [@"Hello" commonPrefixWithString:@"HELP" options:NSCaseInsensitiveSearch]);
    put("prefix none", [@"abc" commonPrefixWithString:@"xyz" options:0]);
    hex("prefix pair", [@"a\U0001F600" commonPrefixWithString:@"a\U0001F601" options:0]);
    put("pad", [@"abc" stringByPaddingToLength:9 withString:@"123" startingAtIndex:1]);
    put("pad cut", [@"abcdef" stringByPaddingToLength:2 withString:@"." startingAtIndex:0]);
    printf("localized %ld %ld\n", (long)[@"a" localizedCompare:@"b"], (long)[@"ABC" localizedCaseInsensitiveCompare:@"abc"]);
}

static void encodings(void) {
    NSData *d = [@"h\u00e9\U0001F600" dataUsingEncoding:NSUTF8StringEncoding];
    printf("utf8 %lu:", (unsigned long)d.length);
    for (NSUInteger i = 0; i < d.length; i++) printf(" %02x", ((const unsigned char *)d.bytes)[i]);
    printf("\n");
    NSString *back = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    printf("utf8 back %d\n", [back isEqualToString:@"h\u00e9\U0001F600"]);
    NSData *u = [@"A" dataUsingEncoding:NSUnicodeStringEncoding];
    printf("unicode %lu: %02x %02x %02x %02x\n", (unsigned long)u.length, ((const unsigned char *)u.bytes)[0],
           ((const unsigned char *)u.bytes)[1], ((const unsigned char *)u.bytes)[2], ((const unsigned char *)u.bytes)[3]);
    NSData *be = [@"A" dataUsingEncoding:NSUTF16BigEndianStringEncoding];
    printf("utf16be %lu: %02x %02x\n", (unsigned long)be.length, ((const unsigned char *)be.bytes)[0], ((const unsigned char *)be.bytes)[1]);
    printf("ascii nil %d\n", [@"caf\u00e9" dataUsingEncoding:NSASCIIStringEncoding] == nil);
    NSData *lossy = [@"caf\u00e9\U0001F600" dataUsingEncoding:NSASCIIStringEncoding allowLossyConversion:YES];
    printf("lossy %.*s\n", (int)lossy.length, (const char *)lossy.bytes);
    printf("convertible %d %d %d\n", [@"abc" canBeConvertedToEncoding:NSASCIIStringEncoding],
           [@"\u00e9" canBeConvertedToEncoding:NSASCIIStringEncoding], [@"\u00e9" canBeConvertedToEncoding:NSISOLatin1StringEncoding]);
    const unsigned char bad[] = {0x61, 0xc3, 0x28};
    NSData *invalid = [NSData dataWithBytes:bad length:3];
    printf("invalid utf8 nil %d\n", [[NSString alloc] initWithData:invalid encoding:NSUTF8StringEncoding] == nil);
    const unsigned char overlong[] = {0xc0, 0xaf};
    printf("overlong nil %d\n", [[NSString alloc] initWithData:[NSData dataWithBytes:overlong length:2] encoding:NSUTF8StringEncoding] == nil);
    const unsigned char surrogate[] = {0xed, 0xa0, 0x80};
    printf("surrogate nil %d\n", [[NSString alloc] initWithData:[NSData dataWithBytes:surrogate length:3] encoding:NSUTF8StringEncoding] == nil);
    put("latin1", [[NSString alloc] initWithData:[NSData dataWithBytes:"caf\xe9" length:4] encoding:NSISOLatin1StringEncoding]);
    NSMutableString *ms = [[NSMutableString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    [ms appendString:@"!"];
    printf("mutable from data %lu\n", (unsigned long)ms.length);
    printf("max utf8 %lu\n", (unsigned long)[@"abc" maximumLengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}

static void paths(void) {
    NSArray *last = @[ @"/tmp/scratch.tiff", @"/tmp/scratch", @"/tmp/", @"scratch///", @"/", @"" ];
    for (NSString *p in last) printf("lastPathComponent %s -> %s\n", p.UTF8String, p.lastPathComponent.UTF8String);
    NSArray *ext = @[ @"/tmp/scratch.tiff", @".scratch.tiff", @"/tmp/scratch", @"/tmp/", @"/tmp/scratch..tiff", @"scratch." ];
    for (NSString *p in ext) printf("pathExtension %s -> %s\n", p.UTF8String, p.pathExtension.UTF8String);
    NSArray *del = @[ @"/tmp/scratch.tiff", @"/tmp/lock/", @"/tmp/", @"/tmp", @"/", @"scratch.tiff", @"a//b" ];
    for (NSString *p in del) printf("stringByDeletingLastPathComponent %s -> %s\n", p.UTF8String, p.stringByDeletingLastPathComponent.UTF8String);
    NSArray *dext = @[ @"/tmp/scratch.tiff", @"/tmp/", @"scratch.bundle/", @"scratch..tiff", @".tiff", @"/" ];
    for (NSString *p in dext) printf("stringByDeletingPathExtension %s -> %s\n", p.UTF8String, p.stringByDeletingPathExtension.UTF8String);
    NSArray *app = @[ @"/tmp", @"/tmp/", @"/", @"" ];
    for (NSString *p in app) printf("stringByAppendingPathComponent %s -> %s\n", p.UTF8String, [p stringByAppendingPathComponent:@"scratch.tiff"].UTF8String);
    put("append slashes", [@"/tmp//" stringByAppendingPathComponent:@"/a//b/"]);
    NSArray *aext = @[ @"/tmp/scratch.old", @"/tmp/scratch.", @"/tmp/", @"scratch" ];
    for (NSString *p in aext) printf("stringByAppendingPathExtension %s -> %s\n", p.UTF8String, [p stringByAppendingPathExtension:@"tiff"].UTF8String);
    put("extension to empty", [@"" stringByAppendingPathExtension:@"tiff"]);
    put("extension with slash", [@"a" stringByAppendingPathExtension:@"b/c"]);
    list("components", @"tmp/scratch".pathComponents);
    list("components absolute", @"/tmp/scratch".pathComponents);
    list("components trailing", @"/tmp/scratch/".pathComponents);
    list("components root", @"/".pathComponents);
    put("with components", [NSString pathWithComponents:@[ @"/", @"tmp", @"scratch.tiff" ]]);
    put("with components relative", [NSString pathWithComponents:@[ @"a", @"b" ]]);
    printf("absolute %d %d %d\n", @"/tmp".isAbsolutePath, @"~/x".isAbsolutePath, @"tmp".isAbsolutePath);
    put("standardize", @"/usr//local/./lib/../bin/".stringByStandardizingPath);
    put("standardize root", @"/../..".stringByStandardizingPath);
    put("standardize relative", @"a/./b/../c".stringByStandardizingPath);
    const char *home = getenv("HOME");
    NSString *h = [NSString stringWithUTF8String:home];
    printf("tilde %d\n", [@"~/Documents".stringByExpandingTildeInPath isEqualToString:[h stringByAppendingPathComponent:@"Documents"]]);
    printf("tilde alone %d\n", [@"~".stringByExpandingTildeInPath isEqualToString:h]);
    put("tilde root user", @"~root/x".stringByExpandingTildeInPath);
    put("tilde unknown", @"~no-such-user-q/x".stringByExpandingTildeInPath);
    put("abbreviate", [h stringByAppendingPathComponent:@"Library"].stringByAbbreviatingWithTildeInPath);
    put("abbreviate other", @"/usr/lib".stringByAbbreviatingWithTildeInPath);
    printf("fs %s\n", @"/tmp/caf\u00e9".fileSystemRepresentation);
    char small[4];
    printf("fs small %d\n", [@"/tmp/long" getFileSystemRepresentation:small maxLength:sizeof small]);
}

static void scanners(void) {
    NSScanner *s = [NSScanner scannerWithString:@"  42 -17 3.5e2 0x1F ff 99999999999 abc"];
    int i = 0;
    long long ll = 0;
    double d = 0;
    unsigned u = 0;
    printf("int %d %d loc %lu\n", [s scanInt:&i], i, (unsigned long)s.scanLocation);
    printf("int %d %d\n", [s scanInt:&i], i);
    printf("double %d %g\n", [s scanDouble:&d], d);
    printf("hex %d %u\n", [s scanHexInt:&u], u);
    printf("hex bare %d %u\n", [s scanHexInt:&u], u);
    printf("int overflow %d %d\n", [s scanInt:&i], i);
    NSUInteger before = s.scanLocation;
    printf("int fails %d loc same %d\n", [s scanInt:&i], s.scanLocation == before);
    printf("at end %d\n", s.isAtEnd);
    NSString *word = nil;
    printf("letters %d %s at end %d\n", [s scanCharactersFromSet:[NSCharacterSet letterCharacterSet] intoString:&word], word.UTF8String, s.isAtEnd);
    printf("after end %d\n", [s scanInt:&i]);

    NSScanner *kv = [NSScanner scannerWithString:@"Name = Quasar; Version = 1;"];
    NSString *key = nil, *value = nil;
    while (!kv.isAtEnd) {
        if (![kv scanUpToString:@"=" intoString:&key]) break;
        [kv scanString:@"=" intoString:NULL];
        if (![kv scanUpToString:@";" intoString:&value]) break;
        [kv scanString:@";" intoString:NULL];
        printf("pair [%s] [%s]\n", key.UTF8String, value.UTF8String);
    }

    NSScanner *c = [NSScanner scannerWithString:@"BEGIN body end"];
    printf("case-insensitive %d\n", [c scanString:@"begin" intoString:NULL]);
    c.caseSensitive = YES;
    printf("case-sensitive %d\n", [c scanString:@"BODY" intoString:NULL]);
    NSString *upto = nil;
    printf("up to set %d [%s]\n", [c scanUpToCharactersFromSet:[NSCharacterSet whitespaceCharacterSet] intoString:&upto], upto.UTF8String);

    NSScanner *n = [NSScanner scannerWithString:@"-9223372036854775809 18446744073709551616 +7 .5 5. - e3"];
    printf("ll %d %lld\n", [n scanLongLong:&ll], ll);
    unsigned long long ull = 0;
    printf("ull %d %llu\n", [n scanUnsignedLongLong:&ull], ull);
    NSInteger ni = 0;
    printf("integer %d %ld\n", [n scanInteger:&ni], (long)ni);
    float f = 0;
    printf("float %d %g\n", [n scanFloat:&f], f);
    printf("double %d %g\n", [n scanDouble:&d], d);
    printf("sign alone %d\n", [n scanDouble:&d]);
    printf("loc %lu\n", (unsigned long)n.scanLocation);

    NSScanner *noskip = [NSScanner scannerWithString:@" 5"];
    noskip.charactersToBeSkipped = nil;
    printf("no skipping %d\n", [noskip scanInt:&i]);
    noskip.scanLocation = 1;
    printf("after setScanLocation %d %d\n", [noskip scanInt:&i], i);
    NSScanner *hx = [NSScanner scannerWithString:@"0x 0xFFFFFFFFF 0XaBc"];
    printf("hex 0x alone %d %u loc %lu\n", [hx scanHexInt:&u], u, (unsigned long)hx.scanLocation);
    [hx scanString:@"x" intoString:NULL];
    printf("hex overflow %d %u\n", [hx scanHexInt:&u], u);
    unsigned long long hll = 0;
    printf("hex ll %d %llx\n", [hx scanHexLongLong:&hll], hll);
    NSScanner *ex = [NSScanner scannerWithString:@"2ex =abc"];
    printf("exponent without digits %d %g loc %lu\n", [ex scanDouble:&d], d, (unsigned long)ex.scanLocation);
    ex.scanLocation = 4;
    printf("up to at target %d loc %lu\n", [ex scanUpToString:@"=" intoString:NULL], (unsigned long)ex.scanLocation);
    NSScanner *empty = [NSScanner scannerWithString:@""];
    printf("empty at end %d scan %d\n", empty.isAtEnd, [empty scanUpToString:@"x" intoString:NULL]);
}

static void errors(void) {
    raises("trim nil", ^{ [@"a" stringByTrimmingCharactersInSet:(NSCharacterSet *)nil]; });
    raises("char range", ^{ [@"abc" rangeOfCharacterFromSet:[NSCharacterSet letterCharacterSet] options:0 range:NSMakeRange(2, 5)]; });
    raises("search range", ^{ [@"abc" rangeOfString:@"a" options:0 range:NSMakeRange(4, 0)]; });
    raises("replace nil", ^{ [@"abc" stringByReplacingOccurrencesOfString:(NSString *)nil withString:@"x" options:0 range:NSMakeRange(0, 3)]; });
    raises("replace range", ^{ [@"abc" stringByReplacingCharactersInRange:NSMakeRange(2, 2) withString:@"x"]; });
    raises("mutate immutable", ^{
        NSMutableString *m = (NSMutableString *)@"constant";
        [m replaceOccurrencesOfString:@"c" withString:@"k" options:0 range:NSMakeRange(0, 1)];
    });
    raises("pad index", ^{ [@"a" stringByPaddingToLength:5 withString:@"xy" startingAtIndex:2]; });
    raises("pad empty", ^{ [@"a" stringByPaddingToLength:5 withString:@"" startingAtIndex:0]; });
    raises("data nil", ^{ (void)[[NSString alloc] initWithData:(NSData *)nil encoding:NSUTF8StringEncoding]; });
    raises("append nil component", ^{ [@"/tmp" stringByAppendingPathComponent:(NSString *)nil]; });
    raises("components not array", ^{ [NSString pathWithComponents:(NSArray *)@"x"]; });
    raises("scanner nil", ^{ (void)[NSScanner scannerWithString:(NSString *)nil]; });
    raises("scan location", ^{ [NSScanner scannerWithString:@"ab"].scanLocation = 3; });
    raises("scan set nil", ^{ [[NSScanner scannerWithString:@"ab"] scanCharactersFromSet:(NSCharacterSet *)nil intoString:NULL]; });
    raises("scan string nil", ^{ [[NSScanner scannerWithString:@"ab"] scanString:(NSString *)nil intoString:NULL]; });
}

int main(void) {
    @autoreleasepool {
        cases();
        normalization();
        charsets();
        replacing();
        encodings();
        paths();
        scanners();
        errors();
    }
    return 0;
}
