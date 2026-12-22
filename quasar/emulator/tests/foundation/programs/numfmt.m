/* NSNumberFormatter and NSByteCountFormatter (docs/FOUNDATION.md F7b). */
#import <Foundation/Foundation.h>
#include <stdio.h>

static void show(NSNumberFormatter *f, NSNumber *n) {
    NSString *s = [f stringFromNumber:n];
    printf("  %-24s -> %s\n", n.description.UTF8String, s ? s.UTF8String : "(nil)");
}
static void back(NSNumberFormatter *f, NSString *s) {
    NSNumber *n = [f numberFromString:s];
    printf("  \"%s\" -> %s%s\n", s.UTF8String, n ? n.description.UTF8String : "nil",
           n ? (CFNumberIsFloatType((__bridge CFNumberRef)n) ? " (double)" : " (integer)") : "");
}
static void style(const char *name, NSNumberFormatterStyle st, NSArray *nums) {
    NSNumberFormatter *f = [[NSNumberFormatter alloc] init];
    f.numberStyle = st;
    printf("%s:\n", name);
    for (NSNumber *n in nums) show(f, n);
}

int main(void) {
    @autoreleasepool {
        NSArray *nums = @[@0, @1, @-1, @1234567, @-9876.54321, @0.5, @2.675, @1e-7, @123456789012345678LL, @(1.0/0.0), @(-1.0/0.0), @(0.0/0.0)];
        style("none", NSNumberFormatterNoStyle, nums);
        style("decimal", NSNumberFormatterDecimalStyle, nums);
        style("currency", NSNumberFormatterCurrencyStyle, nums);
        style("ISO currency", NSNumberFormatterCurrencyISOCodeStyle, @[@12.5, @-3]);
        style("percent", NSNumberFormatterPercentStyle, @[@0, @0.25, @1.5, @-0.123]);
        style("scientific", NSNumberFormatterScientificStyle, @[@0, @1, @12345, @0.00012, @-6.02214076e23, @9.9999999]);
        style("spell-out", NSNumberFormatterSpellOutStyle, @[@0, @7, @13, @42, @100, @101, @1999, @1000000, @-15, @2.5, @1234567890123LL]);
        style("ordinal", NSNumberFormatterOrdinalStyle, @[@1, @2, @3, @4, @11, @12, @13, @21, @22, @101, @111, @1000]);

        NSNumberFormatter *f = [[NSNumberFormatter alloc] init];
        f.numberStyle = NSNumberFormatterDecimalStyle;
        style("negative zero", NSNumberFormatterDecimalStyle, @[@(-0.0), @(0.0)]);
        printf("decimal defaults: min int %lu, max frac %lu, grouping %d size %lu, rounding %lu\n",
               (unsigned long)f.minimumIntegerDigits, (unsigned long)f.maximumFractionDigits, f.usesGroupingSeparator,
               (unsigned long)f.groupingSize, (unsigned long)f.roundingMode);
        printf("decimal format: %s / %s\n", f.positiveFormat.UTF8String, f.negativeFormat.UTF8String);

        printf("fraction digits 2..2:\n");
        f.minimumFractionDigits = 2;
        f.maximumFractionDigits = 2;
        for (NSNumber *n in @[@1, @1.005, @1.015, @1.025, @-0.001, @0.125, @0.135]) show(f, n);
        const char *modes[] = {"ceiling", "floor", "down", "up", "half-even", "half-down", "half-up"};
        printf("rounding modes, 0 fraction digits:\n");
        f.maximumFractionDigits = 0;
        f.minimumFractionDigits = 0;
        for (int m = 0; m < 7; m++) {
            f.roundingMode = (NSNumberFormatterRoundingMode)m;
            NSMutableString *line = [NSMutableString string];
            for (NSNumber *n in @[@2.5, @3.5, @-2.5, @2.4, @2.6, @-2.6, @2]) [line appendFormat:@" %@", [f stringFromNumber:n]];
            printf("  %-10s%s\n", modes[m], line.UTF8String);
        }
        f.roundingMode = NSNumberFormatterRoundHalfEven;

        printf("significant digits:\n");
        NSNumberFormatter *g = [[NSNumberFormatter alloc] init];
        g.usesSignificantDigits = YES;
        g.minimumSignificantDigits = 3;
        g.maximumSignificantDigits = 4;
        for (NSNumber *n in @[@1, @12345, @0.000123456, @9.9996, @1.5]) show(g, n);

        printf("patterns:\n");
        NSNumberFormatter *p = [[NSNumberFormatter alloc] init];
        NSArray *pats = @[@"#,##0.00", @"0000", @"#,##,##0", @"'#'#", @"#.##%", @"0.0\u2030", @"\u00a4#,##0.00;(\u00a4#,##0.00)", @"00.###E0", @"##0.##E+00", @"'it''s' 0"];
        for (NSString *pat in pats) {
            p.positiveFormat = pat;
            NSMutableString *line = [NSMutableString string];
            for (NSNumber *n in @[@1234567.891, @-0.5, @7]) [line appendFormat:@" [%@]", [p stringFromNumber:n]];
            printf("  %-28s%s\n", pat.UTF8String, line.UTF8String);
        }

        printf("symbols:\n");
        NSNumberFormatter *s = [[NSNumberFormatter alloc] init];
        s.numberStyle = NSNumberFormatterDecimalStyle;
        s.groupingSeparator = @".";
        s.decimalSeparator = @",";
        s.maximumFractionDigits = 3;
        show(s, @1234567.25);
        back(s, @"1.234.567,25");
        back(s, @"1234567,25");
        s.zeroSymbol = @"zip";
        s.nilSymbol = @"nothing";
        s.notANumberSymbol = @"not a number";
        show(s, @0);
        show(s, @(0.0/0.0));
        printf("  nil -> %s, for object value nil -> %s, for a string -> %s\n",
               [s stringFromNumber:nil] ? "text" : "nil", [s stringForObjectValue:nil] ? "text" : "nil",
               [s stringForObjectValue:@"x"] ? "text" : "nil");
        s.minusSign = @"\u2212";
        s.positivePrefix = @"+";
        show(s, @-5);
        show(s, @5);
        NSNumberFormatter *cur = [[NSNumberFormatter alloc] init];
        cur.numberStyle = NSNumberFormatterCurrencyStyle;
        for (NSString *code in @[@"EUR", @"GBP", @"JPY", @"CHF"]) {
            cur.currencyCode = code;
            printf("  %s: %s %s\n", code.UTF8String, cur.currencySymbol.UTF8String, [cur stringFromNumber:@1234.5].UTF8String);
        }
        NSNumberFormatter *mul = [[NSNumberFormatter alloc] init];
        mul.multiplier = @1000;
        mul.positiveSuffix = @" per mille";
        show(mul, @0.042);
        mul.multiplier = @2.5;
        show(mul, @4);
        NSNumberFormatter *pt = [[NSNumberFormatter alloc] init];
        pt.alwaysShowsDecimalSeparator = YES;
        pt.minimumIntegerDigits = 3;
        show(pt, @7);
        pt.maximumIntegerDigits = 2;
        show(pt, @12345);

        printf("parsing, decimal:\n");
        for (NSString *t in @[@"1,234", @"1234.5", @"-17", @"0.000", @"12abc", @"", @"1,2,3", @"9223372036854775807", @"9223372036854775808", @"-9223372036854775808", @"-9223372036854775809", @"99999999999999999999", @" 5", @"1e5", @".5", @"-.5"]) back(f, t);
        printf("parsing, lenient:\n");
        f.lenient = YES;
        for (NSString *t in @[@" 5 ", @"$5"]) back(f, t);
        f.lenient = NO;
        printf("parsing, integers only:\n");
        f.allowsFloats = NO;
        back(f, @"12");
        back(f, @"12.5");
        f.allowsFloats = YES;
        printf("parsing, bounds 0..100:\n");
        f.minimum = @0;
        f.maximum = @100;
        for (NSString *t in @[@"0", @"100", @"100.5", @"-1"]) back(f, t);
        f.minimum = nil;
        f.maximum = nil;
        printf("parsing, other styles:\n");
        NSNumberFormatter *pc = [[NSNumberFormatter alloc] init];
        pc.numberStyle = NSNumberFormatterPercentStyle;
        back(pc, @"45%");
        back(pc, @"45");
        NSNumberFormatter *cu = [[NSNumberFormatter alloc] init];
        cu.numberStyle = NSNumberFormatterCurrencyStyle;
        back(cu, @"$\u00a012.50");
        back(cu, [cu stringFromNumber:@-3.25]);
        back(cu, @"12.50");
        NSNumberFormatter *sc = [[NSNumberFormatter alloc] init];
        sc.numberStyle = NSNumberFormatterScientificStyle;
        back(sc, @"1.5E3");
        back(sc, @"2e-2");
        back(sc, @"2E");
        back(s, @"\u2212" "5");
        back(s, @"zip");
        NSString *err = nil;
        id val = nil;
        BOOL ok = [f getObjectValue:&val forString:@"x1" errorDescription:&err];
        printf("getObjectValue: %d %s %s\n", ok, val ? "value" : "nil", err ? "has an error" : "no error");
        ok = [f getObjectValue:&val forString:@"41" errorDescription:&err];
        printf("getObjectValue: %d %s\n", ok, [val description].UTF8String);

        printf("class method: %s, %s, %s\n",
               [NSNumberFormatter localizedStringFromNumber:@1234.5 numberStyle:NSNumberFormatterDecimalStyle].UTF8String,
               [NSNumberFormatter localizedStringFromNumber:@0.5 numberStyle:NSNumberFormatterPercentStyle].UTF8String,
               [NSNumberFormatter localizedStringFromNumber:@21 numberStyle:NSNumberFormatterSpellOutStyle].UTF8String);

        printf("refusals:\n");
        @try {
            p.positiveFormat = @"abc";
            printf("  format without digits: accepted\n");
        } @catch (NSException *e) {
            printf("  format without digits: %s\n", e.name.UTF8String);
        }
        @try {
            p.positiveFormat = @"0.0.0";
            printf("  two decimal points: accepted\n");
        } @catch (NSException *e) {
            printf("  two decimal points: %s\n", e.name.UTF8String);
        }
        @try {
            p.positiveFormat = @"0E";
            printf("  exponent without digits: accepted\n");
        } @catch (NSException *e) {
            printf("  exponent without digits: %s\n", e.name.UTF8String);
        }
        @try {
            p.numberStyle = 7;
            printf("  style 7: accepted\n");
        } @catch (NSException *e) {
            printf("  style 7: %s\n", e.name.UTF8String);
        }
        @try {
            p.roundingMode = 9;
            printf("  rounding mode 9: accepted\n");
        } @catch (NSException *e) {
            printf("  rounding mode 9: %s\n", e.name.UTF8String);
        }

        printf("byte counts:\n");
        long long counts[] = {0, 1, 2, 999, 1000, 1023, 1024, 1500, 999999, 1000000, 1500000, 123456789, 1000000000, 1234567890123LL, -2048, 9223372036854775807LL};
        const char *cs[] = {"file", "memory", "decimal", "binary"};
        for (int st = 0; st < 4; st++) {
            NSMutableString *line = [NSMutableString string];
            for (int i = 0; i < 16; i++) [line appendFormat:@" [%@]", [NSByteCountFormatter stringFromByteCount:counts[i] countStyle:st]];
            printf("  %-8s%s\n", cs[st], line.UTF8String);
        }
        NSByteCountFormatter *b = [[NSByteCountFormatter alloc] init];
        printf("  defaults: units %lu, style %ld, nonnumeric %d, unit %d, count %d, actual %d, adaptive %d, pads %d\n",
               (unsigned long)b.allowedUnits, (long)b.countStyle, b.allowsNonnumericFormatting, b.includesUnit,
               b.includesCount, b.includesActualByteCount, b.adaptive, b.zeroPadsFractionDigits);
        b.allowedUnits = NSByteCountFormatterUseKB;
        printf("  KB only: %s, %s, %s\n", [b stringFromByteCount:1500000].UTF8String, [b stringFromByteCount:12].UTF8String, [b stringFromByteCount:0].UTF8String);
        b.allowedUnits = NSByteCountFormatterUseMB | NSByteCountFormatterUseGB;
        printf("  MB and GB: %s, %s\n", [b stringFromByteCount:1500].UTF8String, [b stringFromByteCount:25000000000LL].UTF8String);
        b.allowedUnits = NSByteCountFormatterUseDefault;
        b.allowsNonnumericFormatting = NO;
        printf("  numeric zero: %s\n", [b stringFromByteCount:0].UTF8String);
        b.includesActualByteCount = YES;
        printf("  actual: %s; %s\n", [b stringFromByteCount:1500000].UTF8String, [b stringFromByteCount:999].UTF8String);
        b.includesActualByteCount = NO;
        b.zeroPadsFractionDigits = YES;
        printf("  padded: %s, %s\n", [b stringFromByteCount:2000000].UTF8String, [b stringFromByteCount:3000000000LL].UTF8String);
        b.zeroPadsFractionDigits = NO;
        b.adaptive = NO;
        printf("  not adaptive: %s, %s\n", [b stringFromByteCount:1500000].UTF8String, [b stringFromByteCount:2600000000LL].UTF8String);
        b.adaptive = YES;
        b.includesUnit = NO;
        printf("  no unit: %s\n", [b stringFromByteCount:1500000].UTF8String);
        b.includesUnit = YES;
        b.includesCount = NO;
        printf("  no count: %s\n", [b stringFromByteCount:1500000].UTF8String);
        b.includesCount = YES;
        printf("  object value: %s, %s\n", [b stringForObjectValue:@4096].UTF8String, [b stringForObjectValue:@"x"] ? "text" : "nil");
        @try {
            b.countStyle = 9;
            printf("  count style 9: accepted\n");
        } @catch (NSException *e) {
            printf("  count style 9: %s\n", e.name.UTF8String);
        }
    }
    return 0;
}
