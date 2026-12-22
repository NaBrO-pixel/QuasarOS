/* NSDateFormatter (docs/FOUNDATION.md F7b). */
#import <Foundation/Foundation.h>
#include <stdio.h>

static NSDateFormatter *fmt(NSString *pattern, NSString *zone) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.timeZone = [NSTimeZone timeZoneWithName:zone];
    f.dateFormat = pattern;
    return f;
}
static void show(NSString *pattern, NSString *zone, NSDate *d) {
    printf("  %-34s %-20s %s\n", pattern.UTF8String, zone.UTF8String, [fmt(pattern, zone) stringFromDate:d].UTF8String);
}
static void back(NSDateFormatter *f, NSString *s) {
    NSDate *d = [f dateFromString:s];
    printf("  %-30s \"%s\" -> %s\n", f.dateFormat.UTF8String, s.UTF8String,
           d ? [NSString stringWithFormat:@"%.3f", d.timeIntervalSinceReferenceDate].UTF8String : "nil");
}

int main(void) {
    @autoreleasepool {
        /* 2024-02-29 13:05:09.123456 UTC, a Thursday. */
        NSDate *d = [NSDate dateWithTimeIntervalSinceReferenceDate:730904709.123456];
        /* 2008-12-29 03:04:05 UTC, a Monday in ISO week 1 of 2009. */
        NSDate *w = [NSDate dateWithTimeIntervalSinceReferenceDate:252212645];
        /* 44 BC, March 15 (Julian). */
        NSDate *bc = [NSDate dateWithTimeIntervalSinceReferenceDate:-64496304000.0];
        printf("fields:\n");
        NSArray *pats = @[@"G GGGG GGGGG", @"y yy yyy yyyy yyyyy", @"Y YY YYYY u", @"Q QQ QQQ QQQQ QQQQQ q",
                          @"M MM MMM MMMM MMMMM", @"L LL LLL LLLL", @"w ww W", @"d dd D DDD F",
                          @"E EE EEE EEEE EEEEE EEEEEE", @"e ee eee eeee c ccc", @"a aaaaa", @"h hh H HH K KK k kk",
                          @"m mm s ss", @"S SS SSS SSSSSS SSSSSSSSSS", @"A", @"V VV"];
        for (NSString *p in pats) show(p, @"GMT", d);
        /* Midnight and noon (2024-02-29 00:30 and 12:30 UTC). */
        show(@"h hh K k kk H a", @"GMT", [NSDate dateWithTimeIntervalSinceReferenceDate:730859400]);
        show(@"h hh K k kk H a", @"GMT", [NSDate dateWithTimeIntervalSinceReferenceDate:730902600]);
        printf("zones:\n");
        NSArray *zp = @[@"z zzzz", @"Z ZZZZ ZZZZZ", @"O OOOO", @"X XX XXX XXXX XXXXX", @"x xx xxx", @"v vvvv VV"];
        for (NSString *z in @[@"GMT", @"America/New_York", @"Asia/Kolkata", @"Australia/Adelaide"]) {
            for (NSString *p in zp) show(p, z, d);
        }
        show(@"z Z", @"America/New_York", [NSDate dateWithTimeIntervalSinceReferenceDate:741484800]);
        printf("week years and eras:\n");
        show(@"YYYY-'W'ww-e yyyy-MM-dd EEE", @"GMT", w);
        NSDateFormatter *iso = fmt(@"YYYY-'W'ww-e", @"GMT");
        NSCalendar *isoCal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        isoCal.firstWeekday = 2;
        isoCal.minimumDaysInFirstWeek = 4;
        iso.calendar = isoCal;
        printf("  ISO weeks: %s\n", [iso stringFromDate:w].UTF8String);
        show(@"G y-MM-dd u", @"GMT", bc);
        printf("literals:\n");
        show(@"'o''clock' h 'at' '' yyyy", @"GMT", d);
        show(@"yyyy.MM.dd 'T' HH:mm:ss", @"GMT", d);
        show(@"bBjJ", @"GMT", d);
        show(@"\u00e9t\u00e9 yyyy \U0001F600", @"GMT", d);

        printf("styles:\n");
        const char *names[] = {"none", "short", "medium", "long", "full"};
        NSDateFormatter *st = [[NSDateFormatter alloc] init];
        st.timeZone = [NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
        for (int ds = 0; ds < 5; ds++) {
            for (int ts = 0; ts < 5; ts += (ds == 0 || ds == 2 || ds == 4) ? 1 : 2) {
                st.dateStyle = ds;
                st.timeStyle = ts;
                printf("  %-6s %-6s %-32s %s\n", names[ds], names[ts], st.dateFormat.UTF8String, [st stringFromDate:d].UTF8String);
            }
        }
        st.dateStyle = NSDateFormatterShortStyle;
        st.timeStyle = NSDateFormatterNoStyle;
        st.dateFormat = @"yyyy";
        printf("  format after style: %s (styles %lu %lu)\n", [st stringFromDate:d].UTF8String, (unsigned long)st.dateStyle, (unsigned long)st.timeStyle);
        NSDateFormatter *empty = [[NSDateFormatter alloc] init];
        printf("  no format: \"%s\" \"%s\"\n", empty.dateFormat.UTF8String, [empty stringFromDate:d].UTF8String);
        printf("  class method: %s\n", [NSDateFormatter localizedStringFromDate:d dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle].UTF8String);
        st.AMSymbol = @"am";
        st.PMSymbol = @"pm";
        st.dateFormat = @"h:mm a";
        printf("  symbols: %s\n", [st stringFromDate:d].UTF8String);
        printf("  months %s, %s; weekdays %s, %s; eras %s; quarters %s\n",
               [st.monthSymbols componentsJoinedByString:@","].UTF8String, [st.veryShortMonthSymbols componentsJoinedByString:@""].UTF8String,
               [st.shortWeekdaySymbols componentsJoinedByString:@","].UTF8String, st.weekdaySymbols[0] ? [st.weekdaySymbols[0] UTF8String] : "",
               [st.longEraSymbols componentsJoinedByString:@","].UTF8String, [st.shortQuarterSymbols componentsJoinedByString:@","].UTF8String);
        printf("  defaults: lenient %d, behavior %lu, relative %d, zone default %d, calendar %s\n", empty.lenient,
               (unsigned long)empty.formatterBehavior, empty.doesRelativeDateFormatting,
               [empty.timeZone isEqual:[NSTimeZone defaultTimeZone]], empty.calendar.calendarIdentifier.UTF8String);

        printf("reading:\n");
        NSDateFormatter *r = fmt(@"yyyy-MM-dd HH:mm:ss", @"GMT");
        for (NSString *s in @[@"2024-02-29 13:05:09", @"2024-2-9 1:5:9", @"2023-02-29 00:00:00", @"2024-13-01 00:00:00", @"2024-01-01 24:00:00",
                              @"2024-01-01 00:00:00 ", @"2024-01-01", @"x2024-01-01 00:00:00", @"0001-01-01 00:00:00"]) back(r, s);
        back(fmt(@"yyyyMMddHHmmss", @"GMT"), @"20240229130509");
        back(fmt(@"yyyyMMdd", @"GMT"), @"2024022");
        back(fmt(@"yyMMdd", @"GMT"), @"490101");
        back(fmt(@"yyMMdd", @"GMT"), @"500101");
        back(fmt(@"dd/MM/yy", @"GMT"), @"31/12/99");
        back(fmt(@"MMM d, yyyy", @"GMT"), @"feb 29, 2024");
        back(fmt(@"MMMM d, yyyy", @"GMT"), @"February 29, 2024");
        back(fmt(@"MMMM d, yyyy", @"GMT"), @"Febr 29, 2024");
        back(fmt(@"EEE, d MMM yyyy HH:mm:ss Z", @"GMT"), @"Thu, 29 Feb 2024 13:05:09 +0000");
        back(fmt(@"EEE, d MMM yyyy HH:mm:ss Z", @"GMT"), @"Thu, 29 Feb 2024 08:05:09 -0500");
        back(fmt(@"yyyy-MM-dd'T'HH:mm:ssXXX", @"GMT"), @"2024-02-29T18:35:09+05:30");
        back(fmt(@"yyyy-MM-dd'T'HH:mm:ssXXX", @"GMT"), @"2024-02-29T13:05:09Z");
        back(fmt(@"yyyy-MM-dd'T'HH:mm:ss.SSSZZZZZ", @"GMT"), @"2024-02-29T13:05:09.123Z");
        back(fmt(@"yyyy-MM-dd HH:mm zzzz", @"GMT"), @"2024-02-29 05:05 GMT-08:00");
        back(fmt(@"yyyy-MM-dd HH:mm z", @"America/New_York"), @"2024-02-29 08:05 EST");
        back(fmt(@"yyyy-MM-dd HH:mm z", @"America/New_York"), @"2024-07-01 08:05 EDT");
        back(fmt(@"yyyy-MM-dd HH:mm", @"America/New_York"), @"2024-02-29 08:05");
        back(fmt(@"yyyy-MM-dd HH:mm", @"America/New_York"), @"2024-03-10 02:30");
        back(fmt(@"h:mm a", @"GMT"), @"1:05 PM");
        back(fmt(@"h:mm a", @"GMT"), @"12:05 am");
        back(fmt(@"h:mm a", @"GMT"), @"13:05 PM");
        back(fmt(@"HH:mm", @"GMT"), @"13:05");
        back(fmt(@"G yyyy-MM-dd", @"GMT"), @"BC 0044-03-15");
        back(fmt(@"yyyy-DDD", @"GMT"), @"2024-060");
        back(fmt(@"YYYY-'W'ww-e", @"GMT"), @"2009-W01-2");
        back(fmt(@"yyyy-MM-dd", @"GMT"), @"");
        NSDateFormatter *len = fmt(@"yyyy-MM-dd HH:mm", @"GMT");
        len.lenient = YES;
        back(len, @"2024-02-30 10:00");
        back(len, @"  2024-02-29   10:00  ");
        back(len, @"2024-01-01 25:00");
        NSDateFormatter *dflt = fmt(@"HH:mm", @"GMT");
        dflt.defaultDate = d;
        back(dflt, @"07:30");
        NSDateFormatter *two = fmt(@"yy", @"GMT");
        two.twoDigitStartDate = [NSDate dateWithTimeIntervalSinceReferenceDate:0];
        back(two, @"00");
        back(two, @"99");
        printf("  two-digit start: %.0f\n", [fmt(@"yy", @"GMT").twoDigitStartDate timeIntervalSinceReferenceDate]);
        NSString *err = nil;
        id val = nil;
        BOOL ok = [r getObjectValue:&val forString:@"nope" errorDescription:&err];
        printf("  getObjectValue: %d %s %s\n", ok, val ? "value" : "nil", err ? "has an error" : "no error");
        ok = [r getObjectValue:&val forString:@"2001-01-01 00:00:10" errorDescription:&err];
        printf("  getObjectValue: %d %.0f\n", ok, [val timeIntervalSinceReferenceDate]);
        printf("  round trip:");
        NSDateFormatter *rt = fmt(@"EEEE, MMMM d, yyyy 'at' h:mm:ss.SSS a zzz", @"America/Los_Angeles");
        for (NSNumber *t in @[@0, @730904709.5, @-1000000000.25, @1e9]) {
            NSString *s = [rt stringFromDate:[NSDate dateWithTimeIntervalSinceReferenceDate:t.doubleValue]];
            NSDate *b = [rt dateFromString:s];
            printf(" %s", b && b.timeIntervalSinceReferenceDate - t.doubleValue < 0.001 && t.doubleValue - b.timeIntervalSinceReferenceDate < 0.001 ? "same" : "different");
        }
        printf("\n");

        printf("refusals:\n");
        printf("  nil date: %s, object value string: %s, nil string: %s\n", [r stringFromDate:nil] ? "text" : "nil",
               [r stringForObjectValue:@"x"] ? "text" : "nil", [r dateFromString:nil] ? "date" : "nil");
        @try {
            st.dateStyle = 9;
            printf("  date style 9: accepted\n");
        } @catch (NSException *e) {
            printf("  date style 9: %s\n", e.name.UTF8String);
        }
        @try {
            [r stringFromDate:(NSDate *)@"x"];
            printf("  a string as a date: accepted\n");
        } @catch (NSException *e) {
            printf("  a string as a date: %s\n", e.name.UTF8String);
        }
        @try {
            r.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierISO8601];
            printf("  ISO 8601 calendar: accepted\n");
        } @catch (NSException *e) {
            printf("  ISO 8601 calendar: %s\n", e.name.UTF8String);
        }
    }
    return 0;
}
