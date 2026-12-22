/* NSRegularExpression and NSTextCheckingResult (docs/FOUNDATION.md F7a):
 * the syntax ICU documents, options, matching options, enumeration,
 * templates, NSString's regular expression search, pathological patterns
 * against a time limit, and the refusals. Written for Quasar's tests. */
#import <Foundation/Foundation.h>
#include <stdio.h>

static NSString *show(NSString *pattern, NSRegularExpressionOptions o, NSString *text) {
    NSError *err = nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:o error:&err];
    if (!re) return [NSString stringWithFormat:@"error %ld", (long)err.code];
    NSMutableString *out = [NSMutableString string];
    for (NSTextCheckingResult *m in [re matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        [out appendFormat:@"{%lu,%lu}", (unsigned long)m.range.location, (unsigned long)m.range.length];
        for (NSUInteger i = 1; i < m.numberOfRanges; i++) {
            NSRange r = [m rangeAtIndex:i];
            if (r.location == NSNotFound) [out appendString:@"[-]"];
            else [out appendFormat:@"[%@]", [text substringWithRange:r]];
        }
    }
    return out.length ? out : @"none";
}
static void t(const char *pattern, NSRegularExpressionOptions o, NSString *text) {
    printf("%-28s %s\n", pattern, show(@(pattern), o, text).UTF8String);
}
static double now(void) { return [NSDate timeIntervalSinceReferenceDate]; }
static void expect_raise(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

int main(void) {
    @autoreleasepool {
        /* Literals, classes, quantifiers. */
        t("abc", 0, @"xabcabc");
        t("a.c", 0, @"abc a\nc aXc");
        t("[a-c]+", 0, @"xxabcbaxx");
        t("[^a-c ]+", 0, @"ab xyz cd");
        t("\\d+", 0, @"a12b345c٣");
        t("\\D+", 0, @"12ab34");
        t("\\w+", 0, @"héllo wörld_1 !?");
        t("\\s+", 0, @"a \t\nb\u00a0c");
        t("\\S+", 0, @"  ab  c ");
        t("a*", 0, @"aab");
        t("x*", 0, @"abc");
        t("a+?", 0, @"aaa");
        t("a{2}", 0, @"aaaaa");
        t("a{2,}", 0, @"a aa aaaa");
        t("a{1,2}", 0, @"aaa");
        t("a{1,2}?", 0, @"aaa");
        t("a{,2}", 0, @"a{,2}");
        t("colou?r", 0, @"color colour colouur");
        t("[[:alpha:]]+", 0, @"ab1cd");
        t("[[:^digit:]]+", 0, @"ab1cd");
        t("[\\p{Lu}\\d]+", 0, @"aBC1d");
        t("\\p{L}+", 0, @"Ωmega 42");
        t("\\P{L}+", 0, @"ab12cd");
        t("\\p{Greek}", 0, @"x");
        t("[\\x41-\\x43]+", 0, @"ABCD");
        t("\\x{1F600}", 0, @"a😀b");
        t("\\u00e9", 0, @"café");
        t("\\t\\n", 0, @"a\t\nb");
        t("\\Q.*\\E+", 0, @"a.*.**b");
        t("\\Q(a\\E|b", 0, @"(a b");
        t("\\.\\*", 0, @"a.*b");
        t("\\0101", 0, @"A");
        t("\\cA", 0, @"\x01");
        t("[a\\-z]+", 0, @"a-z-b");
        t("[]a]+", 0, @"]a]b");

        /* Groups, alternation, back-references. */
        t("(a)(b)?(c)", 0, @"ac abc");
        t("(?:ab)+", 0, @"ababab");
        t("cat|dog|bird", 0, @"dog cat bird cow");
        t("(a|ab)(c|bcd)(d*)", 0, @"abcd");
        t("(\\w)\\1", 0, @"hello aabb");
        t("(?<year>\\d{4})-(?<month>\\d\\d)", 0, @"on 2024-05 and 1999-12");
        t("(?<x>a)\\k<x>", 0, @"aa ab");
        t("(a)|(b)", 0, @"ba");
        t("((a)|b)+", 0, @"ab");

        /* Anchors and boundaries. */
        t("^a", 0, @"aa\na");
        t("^a", NSRegularExpressionAnchorsMatchLines, @"aa\na");
        t("a$", 0, @"a\na");
        t("a$", NSRegularExpressionAnchorsMatchLines, @"a\na\r\n");
        t("a$", 0, @"ba\n");
        t("\\Aa", NSRegularExpressionAnchorsMatchLines, @"a\na");
        t("a\\z", 0, @"a\n");
        t("a\\Z", 0, @"a\n");
        t("\\bis\\b", 0, @"this is his island is");
        t("\\Bis\\B", 0, @"this island crisis");
        t("^$", NSRegularExpressionAnchorsMatchLines, @"a\n\nb");

        /* Look-ahead, atomic groups, possessive quantifiers. */
        t("\\w+(?=!)", 0, @"hi! there no");
        t("\\b\\w+\\b(?!,)", 0, @"a, b c,");
        t("(?>a+)b", 0, @"aaab");
        t("(?>a+)ab", 0, @"aaab");
        t("a++b", 0, @"aaab");
        t("a++ab", 0, @"aaab");
        t("\"[^\"]*+\"", 0, @"x \"quoted\" y");

        /* Options and inline flags. */
        t("hello", NSRegularExpressionCaseInsensitive, @"HeLLo hello");
        t("(?i)straße", 0, @"STRASSE Straße STRAßE");
        t("é+", NSRegularExpressionCaseInsensitive, @"ÉéÉ");
        t("[a-z]+", NSRegularExpressionCaseInsensitive, @"ABC");
        t("a(?i)b(?-i)c", 0, @"aBc aBC");
        t("a(?i:b)c", 0, @"aBc aBC");
        t("a.b", NSRegularExpressionDotMatchesLineSeparators, @"a\nb");
        t("(?s)a.b", 0, @"a\nb");
        t("a b # comment", NSRegularExpressionAllowCommentsAndWhitespace, @"ab a b");
        t("a.b(", NSRegularExpressionIgnoreMetacharacters, @"xa.b(y");
        t("a.b", NSRegularExpressionUseUnixLineSeparators, @"a\rb a\nb");
        t("(?m)^b", 0, @"a\nb");
        t("(?#note)ab", 0, @"ab");

        /* Surrogate pairs. */
        t(".", 0, @"😀a");
        t("[😀-😂]+", 0, @"x😀😁😂y");
        t("^.$", 0, @"😀");
        t("x*", 0, @"😀");

        /* Refused patterns. */
        const char *bad[] = {"(", "a)", "[a", "a{2,1}", "*a", "a**", "a+*", "a{2}{3}", "(?<=a)b", "(?<!a)b", "\\k<nope>", "\\9", "\\p{Bogus}", "\\N{LATIN SMALL LETTER A}", "a\\", "[z-a]", "(?<n>a)(?<n>b)", "[a&&b]", "(?z)", "\\uZZZZ"};
        for (unsigned i = 0; i < sizeof bad / sizeof bad[0]; i++) {
            NSError *err = nil;
            NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@(bad[i]) options:0 error:&err];
            printf("refused %-24s %s %ld %s\n", bad[i], re ? "compiled!" : "nil", (long)err.code, [err.domain isEqual:NSCocoaErrorDomain] && [err.userInfo[@"NSInvalidValue"] isEqual:@(bad[i])] ? "ok" : "wrong error");
        }
        NSRegularExpression *noerr = [[NSRegularExpression alloc] initWithPattern:@"(" options:0 error:NULL];
        printf("no error pointer: %s\n", noerr ? "compiled" : "nil");

        /* The object. */
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?<word>\\w+)@(\\w+)" options:NSRegularExpressionCaseInsensitive error:NULL];
        printf("pattern %s, options %lu, groups %lu, equal copy %d\n", re.pattern.UTF8String, (unsigned long)re.options, (unsigned long)re.numberOfCaptureGroups, [[re copy] isEqual:re] && [re isEqual:[NSRegularExpression regularExpressionWithPattern:re.pattern options:re.options error:NULL]]);
        NSString *text = @"mail ann@example or bob@test now";
        NSTextCheckingResult *first = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
        NSRange w = [first rangeWithName:@"word"];
        NSRange none = [first rangeWithName:@"nope"];
        printf("first: {%lu,%lu}, ranges %lu, word %s, unknown name %s, type %llu, expression %d\n", (unsigned long)first.range.location, (unsigned long)first.range.length, (unsigned long)first.numberOfRanges, [text substringWithRange:w].UTF8String, none.location == NSNotFound ? "not found" : "found", (unsigned long long)first.resultType, first.regularExpression == re);
        NSTextCheckingResult *moved = [first resultByAdjustingRangesWithOffset:10];
        printf("adjusted: {%lu,%lu} {%lu,%lu}\n", (unsigned long)moved.range.location, (unsigned long)moved.range.length, (unsigned long)[moved rangeAtIndex:2].location, (unsigned long)[moved rangeAtIndex:2].length);
        printf("count %lu, in a range %lu, first range {%lu,%lu}, none {%s}\n", (unsigned long)[re numberOfMatchesInString:text options:0 range:NSMakeRange(0, text.length)], (unsigned long)[re numberOfMatchesInString:text options:0 range:NSMakeRange(10, 20)], (unsigned long)[re rangeOfFirstMatchInString:text options:0 range:NSMakeRange(10, 20)].location, (unsigned long)[re rangeOfFirstMatchInString:text options:0 range:NSMakeRange(10, 20)].length, [re rangeOfFirstMatchInString:@"none" options:0 range:NSMakeRange(0, 4)].location == NSNotFound ? "NSNotFound" : "?");
        printf("no match: %s\n", [re firstMatchInString:@"nothing" options:0 range:NSMakeRange(0, 7)] ? "a result" : "nil");
        NSRange rr[2] = {{1, 2}, {NSNotFound, 0}};
        NSTextCheckingResult *made = [NSTextCheckingResult regularExpressionCheckingResultWithRanges:rr count:2 regularExpression:re];
        printf("made: {%lu,%lu} %lu ranges, second %s\n", (unsigned long)made.range.location, (unsigned long)made.range.length, (unsigned long)made.numberOfRanges, [made rangeAtIndex:1].location == NSNotFound ? "NSNotFound" : "?");

        /* Enumeration and matching options. */
        NSRegularExpression *digits = [NSRegularExpression regularExpressionWithPattern:@"\\d+" options:0 error:NULL];
        NSString *nums = @"1 22 333 4444";
        __block NSMutableString *seen = [NSMutableString string];
        [digits enumerateMatchesInString:nums options:NSMatchingReportCompletion range:NSMakeRange(0, nums.length) usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
            if (m) [seen appendFormat:@"%@,", [nums substringWithRange:m.range]];
            else [seen appendFormat:@"done(%lu)", (unsigned long)f];
        }];
        printf("enumerate: %s\n", seen.UTF8String);
        [seen setString:@""];
        [digits enumerateMatchesInString:nums options:NSMatchingReportCompletion range:NSMakeRange(0, nums.length) usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
            if (m) [seen appendFormat:@"%@,", [nums substringWithRange:m.range]];
            else [seen appendString:@"done"];
            if (m.range.length == 2) *stop = YES;
        }];
        printf("stopped: %s\n", seen.UTF8String);
        NSRegularExpression *ab = [NSRegularExpression regularExpressionWithPattern:@"ab" options:0 error:NULL];
        printf("anchored: %lu %lu\n", (unsigned long)[ab numberOfMatchesInString:@"ababxab" options:NSMatchingAnchored range:NSMakeRange(0, 7)], (unsigned long)[ab numberOfMatchesInString:@"xabab" options:NSMatchingAnchored range:NSMakeRange(0, 5)]);
        NSRegularExpression *caret = [NSRegularExpression regularExpressionWithPattern:@"^b" options:0 error:NULL];
        printf("anchoring bounds: %lu, without %lu\n", (unsigned long)[caret numberOfMatchesInString:@"ab" options:0 range:NSMakeRange(1, 1)], (unsigned long)[caret numberOfMatchesInString:@"ab" options:NSMatchingWithoutAnchoringBounds range:NSMakeRange(1, 1)]);
        NSRegularExpression *edge = [NSRegularExpression regularExpressionWithPattern:@"\\bb" options:0 error:NULL];
        printf("opaque bounds: %lu, transparent %lu\n", (unsigned long)[edge numberOfMatchesInString:@"ab" options:0 range:NSMakeRange(1, 1)], (unsigned long)[edge numberOfMatchesInString:@"ab" options:NSMatchingWithTransparentBounds range:NSMakeRange(1, 1)]);
        NSRegularExpression *ahead = [NSRegularExpression regularExpressionWithPattern:@"a(?=b)" options:0 error:NULL];
        printf("look-ahead at the range end: %lu, transparent %lu\n", (unsigned long)[ahead numberOfMatchesInString:@"ab" options:0 range:NSMakeRange(0, 1)], (unsigned long)[ahead numberOfMatchesInString:@"ab" options:NSMatchingWithTransparentBounds range:NSMakeRange(0, 1)]);

        /* Templates. */
        NSRegularExpression *swap = [NSRegularExpression regularExpressionWithPattern:@"(\\w+) (\\w+)" options:0 error:NULL];
        printf("replace: %s\n", [swap stringByReplacingMatchesInString:@"hello world, big cat!" options:0 range:NSMakeRange(0, 21) withTemplate:@"$2 $1"].UTF8String);
        printf("escapes: %s\n", [swap stringByReplacingMatchesInString:@"a b" options:0 range:NSMakeRange(0, 3) withTemplate:@"\\$1=$1 \\\\ $0 $3 $12 $"].UTF8String);
        NSRegularExpression *named = [NSRegularExpression regularExpressionWithPattern:@"(?<k>\\w+)=(?<v>\\w+)" options:0 error:NULL];
        printf("named: %s\n", [named stringByReplacingMatchesInString:@"a=1;b=2" options:0 range:NSMakeRange(0, 7) withTemplate:@"${v}:${k}"].UTF8String);
        NSMutableString *ms = [@"one two three" mutableCopy];
        NSUInteger n = [[NSRegularExpression regularExpressionWithPattern:@"[aeiou]" options:0 error:NULL] replaceMatchesInString:ms options:0 range:NSMakeRange(0, ms.length) withTemplate:@"_"];
        printf("mutable: %lu %s\n", (unsigned long)n, ms.UTF8String);
        NSTextCheckingResult *r1 = [swap firstMatchInString:@"xx hello world" options:0 range:NSMakeRange(0, 14)];
        printf("for a result: %s\n", [swap replacementStringForResult:r1 inString:@"xx hello world" offset:0 template:@"<$2|$1>"].UTF8String);
        printf("escaped pattern: %s, template: %s\n", [NSRegularExpression escapedPatternForString:@"a.b*c(d)[e]$f^g\\h|i+j?k{l}/m-n"].UTF8String, [NSRegularExpression escapedTemplateForString:@"$1 \\ x"].UTF8String);
        NSString *lit = @"1+1=2?";
        NSRegularExpression *esc = [NSRegularExpression regularExpressionWithPattern:[NSRegularExpression escapedPatternForString:lit] options:0 error:NULL];
        printf("escaped pattern matches itself: %lu\n", (unsigned long)[esc numberOfMatchesInString:@"is 1+1=2? yes" options:0 range:NSMakeRange(0, 13)]);

        /* NSString with NSRegularExpressionSearch. */
        NSString *s = @"Order #123 shipped on 2024-05-06";
        NSRange found = [s rangeOfString:@"\\d{4}-\\d\\d-\\d\\d" options:NSRegularExpressionSearch];
        printf("rangeOfString: {%lu,%lu}\n", (unsigned long)found.location, (unsigned long)found.length);
        found = [s rangeOfString:@"ORDER" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
        printf("case-insensitive: {%lu,%lu}\n", (unsigned long)found.location, (unsigned long)found.length);
        found = [s rangeOfString:@"#\\d+" options:NSRegularExpressionSearch | NSAnchoredSearch];
        printf("anchored: %s\n", found.location == NSNotFound ? "NSNotFound" : "found");
        found = [s rangeOfString:@"\\d+" options:NSRegularExpressionSearch range:NSMakeRange(12, 20)];
        printf("in a range: {%lu,%lu}\n", (unsigned long)found.location, (unsigned long)found.length);
        found = [s rangeOfString:@"#1" options:0];
        printf("without the option, literal: {%lu,%lu}\n", (unsigned long)found.location, (unsigned long)found.length);
        printf("replacing: %s\n", [s stringByReplacingOccurrencesOfString:@"(\\d+)-(\\d+)-(\\d+)" withString:@"$3/$2/$1" options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)].UTF8String);
        NSMutableString *ms2 = [@"a1b22c333" mutableCopy];
        n = [ms2 replaceOccurrencesOfString:@"\\d+" withString:@"#" options:NSRegularExpressionSearch range:NSMakeRange(0, ms2.length)];
        printf("mutable replacing: %lu %s\n", (unsigned long)n, ms2.UTF8String);
        expect_raise("a bad pattern in rangeOfString", ^{ [s rangeOfString:@"(" options:NSRegularExpressionSearch]; });

        /* Pathological patterns, against a time limit. */
        NSMutableString *as = [NSMutableString string];
        for (int i = 0; i < 2000; i++) [as appendString:@"a"];
        const char *slow[] = {"(a*)*b", "(a|a)*b", "(a+)+$", "(a|aa)+c", "(.*a){12}x", "((a*)*)*c"};
        for (unsigned i = 0; i < sizeof slow / sizeof slow[0]; i++) {
            NSRegularExpression *p = [NSRegularExpression regularExpressionWithPattern:@(slow[i]) options:0 error:NULL];
            NSString *subject = [as stringByAppendingString:@"!"];
            double t0 = now();
            NSUInteger k = [p numberOfMatchesInString:subject options:0 range:NSMakeRange(0, subject.length)];
            double dt = now() - t0;
            printf("pathological %-12s %lu matches, %s\n", slow[i], (unsigned long)k, dt < 10.0 ? "within the limit" : "too slow");
            /* The same pattern where it matches at the far end. */
            NSString *ending = [as stringByAppendingString:@"bcx"];
            t0 = now();
            NSTextCheckingResult *fm = [p firstMatchInString:ending options:0 range:NSMakeRange(0, ending.length)];
            dt = now() - t0;
            printf("  matching at the end: %s, %s\n", fm ? [NSString stringWithFormat:@"{%lu,%lu}", (unsigned long)fm.range.location, (unsigned long)fm.range.length].UTF8String : "none", dt < 10.0 ? "within the limit" : "too slow");
        }
        NSRegularExpression *br = [NSRegularExpression regularExpressionWithPattern:@"(a*)*\\1b" options:0 error:NULL];
        NSString *short40 = [[as substringToIndex:40] stringByAppendingString:@"!"];
        __block NSMatchingFlags last = 0;
        __block int calls = 0;
        double t1 = now();
        [br enumerateMatchesInString:short40 options:NSMatchingReportCompletion range:NSMakeRange(0, short40.length) usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
            calls++;
            last = f;
        }];
        printf("back-references over budget: %d call, flags %lu, %s\n", calls, (unsigned long)last, now() - t1 < 30.0 ? "within the limit" : "too slow");
        NSRegularExpression *fine = [NSRegularExpression regularExpressionWithPattern:@"(\\w+) \\1" options:0 error:NULL];
        printf("back-references in budget: %lu\n", (unsigned long)[fine numberOfMatchesInString:@"the the cat cat dog" options:0 range:NSMakeRange(0, 19)]);

        /* Refusals. */
        expect_raise("a range past the end", ^{ [digits numberOfMatchesInString:@"12" options:0 range:NSMakeRange(1, 5)]; });
        expect_raise("a nil string", ^{ [digits numberOfMatchesInString:(NSString *)nil options:0 range:NSMakeRange(0, 0)]; });
        expect_raise("rangeAtIndex: past the groups", ^{ [first rangeAtIndex:3]; });
        expect_raise("a nil template", ^{ [swap stringByReplacingMatchesInString:@"a b" options:0 range:NSMakeRange(0, 3) withTemplate:(NSString *)nil]; });
        expect_raise("a nil pattern", ^{ (void)[NSRegularExpression regularExpressionWithPattern:(NSString *)nil options:0 error:NULL]; });
        expect_raise("a nil block", ^{ [digits enumerateMatchesInString:@"1" options:0 range:NSMakeRange(0, 1) usingBlock:(id)nil]; });
    }
    return 0;
}
