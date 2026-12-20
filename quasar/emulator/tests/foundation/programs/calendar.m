/* NSCalendar, NSDateComponents, NSDateInterval and NSISO8601DateFormatter
 * (docs/FOUNDATION.md F2b), built with -fobjc-arc and -fobjc-exceptions.
 * Times are printed as Unix seconds and plain numbers; the expected values
 * were computed independently with Python's datetime and zoneinfo over the
 * host's tzdata (the dates' rules are the ones in calendar.nc's comment). */
#include <stdio.h>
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
static NSDate *unix_date(double t) { return [NSDate dateWithTimeIntervalSince1970:t]; }
static long long unix_of(NSDate *d) { return d ? (long long)d.timeIntervalSince1970 : -1; }
static NSCalendar *gregorian(NSString *zone) {
    NSCalendar *c = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    c.timeZone = [NSTimeZone timeZoneWithName:zone];
    return c;
}

static const NSCalendarUnit ALL = NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
                                  NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitWeekday |
                                  NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter | NSCalendarUnitWeekOfMonth |
                                  NSCalendarUnitWeekOfYear | NSCalendarUnitYearForWeekOfYear | NSCalendarUnitNanosecond |
                                  NSCalendarUnitDayOfYear;

static void fields(const char *label, NSCalendar *c, double t) {
    NSDateComponents *x = [c components:ALL fromDate:unix_date(t)];
    printf("%s: era %ld %04ld-%02ld-%02ld %02ld:%02ld:%02ld ns %ld wd %ld ord %ld q %ld wom %ld woy %ld yfw %ld doy %ld\n", label,
           (long)x.era, (long)x.year, (long)x.month, (long)x.day, (long)x.hour, (long)x.minute, (long)x.second,
           (long)x.nanosecond, (long)x.weekday, (long)x.weekdayOrdinal, (long)x.quarter, (long)x.weekOfMonth,
           (long)x.weekOfYear, (long)x.yearForWeekOfYear, (long)x.dayOfYear);
}

static NSDate *ymd(NSCalendar *c, long y, long m, long d, long h, long mi, long s) {
    NSDateComponents *x = [NSDateComponents new];
    x.year = y;
    x.month = m;
    x.day = d;
    x.hour = h;
    x.minute = mi;
    x.second = s;
    return [c dateFromComponents:x];
}

static void decomposing(void) {
    NSCalendar *ny = gregorian(@"America/New_York");
    fields("ny before", ny, 1710053999);
    fields("ny after", ny, 1710054000);
    NSCalendar *berlin = gregorian(@"Europe/Berlin");
    fields("berlin", berlin, 1711846800.25);
    fields("berlin 2021-01-01", berlin, 1609459200);
    fields("berlin 2024-12-30", berlin, 1735513200);
    NSCalendar *iso = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
    iso.timeZone = [NSTimeZone timeZoneWithName:@"Europe/Berlin"];
    printf("iso first %lu min %lu\n", (unsigned long)iso.firstWeekday, (unsigned long)iso.minimumDaysInFirstWeek);
    fields("iso 2021-01-01", iso, 1609459200);
    fields("iso 2024-12-30", iso, 1735513200);
    NSCalendar *utc = gregorian(@"UTC");
    fields("utc julian", utc, -12219379200.0);
    fields("utc 1 BC", utc, -62135769600.0 - 86400);
    printf("component hour %ld\n", (long)[berlin component:NSCalendarUnitHour fromDate:unix_date(1711846800)]);
    NSDateComponents *z = [berlin componentsInTimeZone:[NSTimeZone timeZoneWithName:@"Asia/Kolkata"] fromDate:unix_date(1711846800)];
    printf("in zone %02ld:%02ld %s %s\n", (long)z.hour, (long)z.minute, z.timeZone.name.UTF8String, z.calendar.calendarIdentifier.UTF8String);
    NSDateComponents *some = [berlin components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:unix_date(0)];
    printf("unset day %d hour %d\n", some.day == NSDateComponentUndefined, some.hour == NSDateComponentUndefined);
}

static void composing(void) {
    NSCalendar *berlin = gregorian(@"Europe/Berlin");
    printf("compose %lld\n", unix_of(ymd(berlin, 2024, 7, 1, 12, 0, 0)));
    printf("skipped 02:30 %lld\n", unix_of(ymd(berlin, 2024, 3, 31, 2, 30, 0)));
    printf("repeated 02:30 %lld\n", unix_of(ymd(berlin, 2024, 10, 27, 2, 30, 0)));
    printf("lenient month 14 day 0 %lld\n", unix_of(ymd(berlin, 2023, 14, 0, 0, 0, 0)));
    printf("lenient hour 25 %lld\n", unix_of(ymd(berlin, 2024, 1, 1, 25, 0, 0)));
    NSDateComponents *x = [NSDateComponents new];
    x.year = 2024;
    x.month = 11;
    x.weekday = 3;
    x.weekdayOrdinal = 2;
    printf("second tuesday %lld\n", unix_of([berlin dateFromComponents:x]));
    x.month = 2;
    x.weekday = 6;
    x.weekdayOrdinal = -1;
    printf("last friday %lld\n", unix_of([berlin dateFromComponents:x]));
    NSCalendar *iso = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
    iso.timeZone = [NSTimeZone timeZoneWithName:@"UTC"];
    NSDateComponents *w = [NSDateComponents new];
    w.yearForWeekOfYear = 2020;
    w.weekOfYear = 53;
    w.weekday = 6;
    printf("iso 2020-W53 friday %lld\n", unix_of([iso dateFromComponents:w]));
    NSDateComponents *e = [NSDateComponents new];
    e.era = 0;
    e.year = 1;
    e.month = 12;
    e.day = 31;
    printf("1 BC dec 31 %lld\n", unix_of([gregorian(@"UTC") dateFromComponents:e]));
    printf("era date %lld\n", unix_of([berlin dateWithEra:1 year:2024 month:2 day:29 hour:23 minute:59 second:59 nanosecond:0]));
    printf("setting hour %lld\n", unix_of([berlin dateBySettingHour:2 minute:30 second:0 ofDate:unix_date(1711846800) options:0]));
    printf("setting hour 24 nil %d\n", [berlin dateBySettingHour:24 minute:0 second:0 ofDate:unix_date(0) options:0] == nil);
    printf("start of day %lld\n", unix_of([berlin startOfDayForDate:unix_date(1711846800)]));
    printf("start of skipped midnight %lld\n", unix_of([gregorian(@"America/Sao_Paulo") startOfDayForDate:unix_date(1541340000)]));
    NSDateComponents *v = [NSDateComponents new];
    v.calendar = berlin;
    v.year = 2024;
    v.month = 2;
    v.day = 29;
    printf("valid %d date %lld", v.validDate, unix_of(v.date));
    v.day = 30;
    printf(" invalid %d\n", v.validDate);
    printf("huge nil %d\n", ymd(berlin, 2000000000000, 1, 1, 0, 0, 0) == nil);
}

static NSDate *plus(NSCalendar *c, NSCalendarUnit u, NSInteger n, double t) {
    return [c dateByAddingUnit:u value:n toDate:unix_date(t) options:0];
}

static void adding(void) {
    NSCalendar *utc = gregorian(@"UTC");
    printf("jan 31 2024 + 1 month %lld\n", unix_of(plus(utc, NSCalendarUnitMonth, 1, 1706659200)));
    printf("jan 31 2023 + 1 month %lld\n", unix_of(plus(utc, NSCalendarUnitMonth, 1, 1675123200)));
    printf("mar 31 2024 - 1 month %lld\n", unix_of(plus(utc, NSCalendarUnitMonth, -1, 1711843200)));
    printf("feb 29 2024 + 1 year %lld\n", unix_of(plus(utc, NSCalendarUnitYear, 1, 1709164800)));
    printf("feb 29 2024 + 4 years %lld\n", unix_of(plus(utc, NSCalendarUnitYear, 4, 1709164800)));
    printf("dec 15 2024 + 1 quarter %lld\n", unix_of(plus(utc, NSCalendarUnitQuarter, 1, 1734220800)));
    NSCalendar *berlin = gregorian(@"Europe/Berlin");
    printf("berlin +1 day %lld\n", unix_of(plus(berlin, NSCalendarUnitDay, 1, 1711796400)));
    printf("berlin +24 hours %lld\n", unix_of(plus(berlin, NSCalendarUnitHour, 24, 1711796400)));
    printf("berlin +1 week %lld\n", unix_of(plus(berlin, NSCalendarUnitWeekOfYear, 1, 1711796400)));
    printf("repeated +1 hour %lld\n", unix_of(plus(berlin, NSCalendarUnitHour, 1, 1729989000)));
    NSDateComponents *x = [NSDateComponents new];
    x.month = 1;
    x.day = 1;
    x.hour = 1;
    x.nanosecond = 500000000;
    NSDate *r = [berlin dateByAddingComponents:x toDate:unix_date(1706659200) options:0];
    printf("components added %.1f\n", r.timeIntervalSince1970);
    NSDate *jul = [berlin dateByAddingUnit:NSCalendarUnitDay value:1 toDate:[berlin dateWithEra:1 year:1582 month:10 day:4 hour:12 minute:0 second:0 nanosecond:0] options:0];
    NSDateComponents *j = [berlin components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:jul];
    printf("1582-10-04 + 1 day %ld-%ld-%ld\n", (long)j.year, (long)j.month, (long)j.day);
}

static void differences(void) {
    NSCalendar *utc = gregorian(@"UTC");
    NSCalendarUnit ymdh = NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute |
                          NSCalendarUnitSecond;
    NSDateComponents *a = [utc components:ymdh fromDate:unix_date(1706659200) toDate:unix_date(1709251200) options:0];
    printf("jan 31 to mar 1: %ldy %ldm %ldd %ldh\n", (long)a.year, (long)a.month, (long)a.day, (long)a.hour);
    NSDateComponents *b = [utc components:ymdh fromDate:unix_date(951782400) toDate:unix_date(1709078400 + 3723) options:0];
    printf("2000-02-29 to 2024-02-28T01:02:03: %ldy %ldm %ldd %ldh %ldmin %lds\n", (long)b.year, (long)b.month, (long)b.day,
           (long)b.hour, (long)b.minute, (long)b.second);
    NSDateComponents *c = [utc components:ymdh fromDate:unix_date(1709078400) toDate:unix_date(951782400) options:0];
    printf("backwards: %ldy %ldm %ldd\n", (long)c.year, (long)c.month, (long)c.day);
    NSCalendar *berlin = gregorian(@"Europe/Berlin");
    NSDateComponents *d = [berlin components:NSCalendarUnitDay | NSCalendarUnitHour fromDate:unix_date(1711839600) toDate:unix_date(1711922400) options:0];
    printf("dst day: %ldd %ldh\n", (long)d.day, (long)d.hour);
    NSDateComponents *h = [berlin components:NSCalendarUnitHour fromDate:unix_date(1711839600) toDate:unix_date(1711922400) options:0];
    printf("dst hours: %ld\n", (long)h.hour);
    NSDateComponents *w = [berlin components:NSCalendarUnitWeekOfYear | NSCalendarUnitDay fromDate:unix_date(1704067200) toDate:unix_date(1706659200) options:0];
    printf("weeks: %ldw %ldd\n", (long)w.weekOfYear, (long)w.day);
    NSDateComponents *n = [utc components:NSCalendarUnitSecond | NSCalendarUnitNanosecond fromDate:unix_date(0) toDate:unix_date(1.25) options:0];
    printf("nanoseconds: %lds %ldns\n", (long)n.second, (long)n.nanosecond);
}

static void ranges(void) {
    NSCalendar *utc = gregorian(@"UTC");
    NSRange r = [utc rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:unix_date(1709164800)];
    printf("days in feb 2024 %lu %lu", (unsigned long)r.location, (unsigned long)r.length);
    r = [utc rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:unix_date(-2206310400.0)];
    printf(" feb 1900 %lu %lu", (unsigned long)r.location, (unsigned long)r.length);
    r = [utc rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:unix_date(1709164800)];
    printf(" year %lu", (unsigned long)r.length);
    r = [utc rangeOfUnit:NSCalendarUnitWeekOfMonth inUnit:NSCalendarUnitMonth forDate:unix_date(1709164800)];
    printf(" weeks of month %lu %lu", (unsigned long)r.location, (unsigned long)r.length);
    r = [utc rangeOfUnit:NSCalendarUnitWeekOfYear inUnit:NSCalendarUnitYear forDate:unix_date(1709164800)];
    printf(" weeks of year %lu %lu", (unsigned long)r.location, (unsigned long)r.length);
    r = [utc rangeOfUnit:NSCalendarUnitYear inUnit:NSCalendarUnitDay forDate:unix_date(0)];
    printf(" unsupported %d\n", r.location == (NSUInteger)NSNotFound);
    printf("ordinality day/year %lu weekday/week %lu week/year %lu hour/day %lu\n",
           (unsigned long)[utc ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:unix_date(1735603200)],
           (unsigned long)[utc ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitWeekOfYear forDate:unix_date(1735603200)],
           (unsigned long)[utc ordinalityOfUnit:NSCalendarUnitWeekOfYear inUnit:NSCalendarUnitYear forDate:unix_date(1735603200)],
           (unsigned long)[utc ordinalityOfUnit:NSCalendarUnitHour inUnit:NSCalendarUnitDay forDate:unix_date(1735603200)]);
    NSCalendar *berlin = gregorian(@"Europe/Berlin");
    NSDate *start = nil;
    NSTimeInterval len = 0;
    BOOL ok = [berlin rangeOfUnit:NSCalendarUnitDay startDate:&start interval:&len forDate:unix_date(1711846800)];
    printf("day unit %d %lld %.0f", ok, unix_of(start), len);
    ok = [berlin rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&start interval:&len forDate:unix_date(1711846800)];
    printf(" week %lld %.0f", unix_of(start), len);
    ok = [berlin rangeOfUnit:NSCalendarUnitMonth startDate:&start interval:&len forDate:unix_date(1711846800)];
    printf(" month %lld %.0f", unix_of(start), len);
    ok = [berlin rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&start interval:&len forDate:unix_date(1712138400)];
    printf(" week of a wednesday %lld\n", unix_of(start));
    printf("same day %d %d", [berlin isDate:unix_date(1711839600) inSameDayAsDate:unix_date(1711922399)],
           [berlin isDate:unix_date(1711839600) inSameDayAsDate:unix_date(1711922400)]);
    printf(" %d", [berlin isDate:unix_date(1711796400) inSameDayAsDate:unix_date(1711879200)]);
    printf(" weekend %d %d today %d\n", [berlin isDateInWeekend:unix_date(1711846800)], [berlin isDateInWeekend:unix_date(1711929600)],
           [berlin isDateInToday:[NSDate date]]);
    printf("compare month %ld day %ld equal year %d\n",
           (long)[berlin compareDate:unix_date(1711839600) toDate:unix_date(1711929600) toUnitGranularity:NSCalendarUnitMonth],
           (long)[berlin compareDate:unix_date(1711839600) toDate:unix_date(1711929600) toUnitGranularity:NSCalendarUnitDay],
           [berlin isDate:unix_date(1704067200) equalToDate:unix_date(1735603200) toUnitGranularity:NSCalendarUnitYear]);
    NSCalendar *iso = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
    iso.timeZone = [NSTimeZone timeZoneWithName:@"UTC"];
    printf("iso weekday/week %lu\n", (unsigned long)[iso ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitWeekOfYear forDate:unix_date(1735603200)]);
    printf("symbols %s %s %s %s %s\n", [berlin.weekdaySymbols[0] UTF8String], [berlin.shortMonthSymbols[11] UTF8String],
           [berlin.eraSymbols[0] UTF8String], berlin.AMSymbol.UTF8String, [berlin.veryShortWeekdaySymbols[6] UTF8String]);
}

static void bridging(void) {
    CFCalendarRef cf = CFCalendarCreateWithIdentifier(NULL, kCFGregorianCalendar);
    NSCalendar *ns = (__bridge NSCalendar *)cf;
    printf("CF calendar %d %s first %ld min %ld\n", [ns isKindOfClass:[NSCalendar class]], ns.calendarIdentifier.UTF8String,
           (long)CFCalendarGetFirstWeekday(cf), (long)CFCalendarGetMinimumDaysInFirstWeek(cf));
    CFTimeZoneRef z = CFTimeZoneCreateWithName(NULL, CFSTR("Europe/Berlin"), 0);
    CFCalendarSetTimeZone(cf, z);
    CFCalendarSetFirstWeekday(cf, 2);
    CFCalendarSetFirstWeekday(cf, 9);
    CFCalendarSetMinimumDaysInFirstWeek(cf, 0);
    CFRange r = CFCalendarGetRangeOfUnit(cf, kCFCalendarUnitDay, kCFCalendarUnitMonth, 1709164800 - 978307200.0);
    CFRange u = CFCalendarGetRangeOfUnit(cf, kCFCalendarUnitYear, kCFCalendarUnitDay, 0);
    printf("CF zone %s first %ld min %ld range %ld %ld unsupported %ld ordinal %ld\n", ns.timeZone.name.UTF8String,
           (long)CFCalendarGetFirstWeekday(cf), (long)CFCalendarGetMinimumDaysInFirstWeek(cf), (long)r.location, (long)r.length,
           (long)u.location, (long)CFCalendarGetOrdinalityOfUnit(cf, kCFCalendarUnitDay, kCFCalendarUnitYear, 1709164800 - 978307200.0));
    printf("CF unknown %d iso %d\n", CFCalendarCreateWithIdentifier(NULL, CFSTR("hebrew")) == NULL,
           CFEqual(CFCalendarGetIdentifier((__bridge CFCalendarRef)[NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601]), kCFISO8601Calendar));
    NSCalendar *copy = [ns copy];
    printf("copy equal %d current %s\n", [copy isEqual:ns], NSCalendar.currentCalendar.calendarIdentifier.UTF8String);
    CFRelease(z);
    CFRelease(cf);
}

static void intervals(void) {
    NSDateInterval *a = [[NSDateInterval alloc] initWithStartDate:unix_date(1000) duration:500];
    NSDateInterval *b = [[NSDateInterval alloc] initWithStartDate:unix_date(1200) endDate:unix_date(2000)];
    NSDateInterval *c = [[NSDateInterval alloc] initWithStartDate:unix_date(1500) duration:0];
    NSDateInterval *d = [[NSDateInterval alloc] initWithStartDate:unix_date(1501) duration:10];
    printf("interval end %lld duration %.0f\n", unix_of(a.endDate), b.duration);
    NSDateInterval *i = [a intersectionWithDateInterval:b];
    printf("intersection %lld %.0f touching %d %.0f apart %d nil %d\n", unix_of(i.startDate), i.duration, [a intersectsDateInterval:c],
           [a intersectionWithDateInterval:c].duration, [a intersectsDateInterval:d], [a intersectionWithDateInterval:d] == nil);
    printf("contains %d %d %d\n", [a containsDate:unix_date(1000)], [a containsDate:unix_date(1500)], [a containsDate:unix_date(1500.5)]);
    NSDateInterval *a2 = [[NSDateInterval alloc] initWithStartDate:unix_date(1000) duration:500];
    printf("compare %ld %ld %ld equal %d hash %d\n", (long)[a compare:b], (long)[b compare:a], (long)[a compare:a2], [a isEqual:a2],
           a.hash == a2.hash);
}

static void iso8601(void) {
    NSISO8601DateFormatter *f = [NSISO8601DateFormatter new];
    printf("iso options %lu zone %s\n", (unsigned long)f.formatOptions, f.timeZone.name.UTF8String);
    printf("iso %s\n", [f stringFromDate:unix_date(1711846800)].UTF8String);
    f.timeZone = [NSTimeZone timeZoneWithName:@"America/New_York"];
    printf("iso ny %s\n", [f stringFromDate:unix_date(1711846800)].UTF8String);
    f.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
    printf("iso fraction %s\n", [f stringFromDate:unix_date(1711846800.125)].UTF8String);
    f.timeZone = nil;
    printf("iso nil zone %s\n", f.timeZone.name.UTF8String);
    f.formatOptions = NSISO8601DateFormatWithYear | NSISO8601DateFormatWithWeekOfYear | NSISO8601DateFormatWithDay | NSISO8601DateFormatWithDashSeparatorInDate;
    printf("iso week %s %s\n", [f stringFromDate:unix_date(1609459200)].UTF8String, [f stringFromDate:unix_date(1735516800)].UTF8String);
    f.formatOptions = NSISO8601DateFormatWithYear | NSISO8601DateFormatWithDay;
    printf("iso ordinal %s\n", [f stringFromDate:unix_date(1735603200)].UTF8String);
    f.formatOptions = NSISO8601DateFormatWithFullDate | NSISO8601DateFormatWithFullTime | NSISO8601DateFormatWithSpaceBetweenDateAndTime;
    f.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Kolkata"];
    printf("iso space %s\n", [f stringFromDate:unix_date(0)].UTF8String);
    f.formatOptions = NSISO8601DateFormatWithTime | NSISO8601DateFormatWithTimeZone;
    printf("iso basic time %s\n", [f stringFromDate:unix_date(0)].UTF8String);
    printf("iso class %s\n", [NSISO8601DateFormatter stringFromDate:unix_date(-1) timeZone:[NSTimeZone timeZoneForSecondsFromGMT:-12600]
                                                      formatOptions:NSISO8601DateFormatWithInternetDateTime].UTF8String);

    NSISO8601DateFormatter *p = [NSISO8601DateFormatter new];
    const char *good[] = {"2024-03-31T01:00:00Z", "2024-03-31T03:00:00+02:00", "2024-03-30T21:00:00-0400", "1969-12-31T23:59:59Z"};
    for (int k = 0; k < 4; k++) printf("parse %s %lld\n", good[k], unix_of([p dateFromString:@(good[k])]));
    const char *bad[] = {"2024-02-30T00:00:00Z", "2024-13-01T00:00:00Z", "2024-03-31T24:00:00Z", "2024-03-31 01:00:00Z",
                         "2024-03-31T01:00:00Zjunk", "2024-03-31T01:00:00", "2024-3-31T01:00:00Z", "", "2024-03-31T01:00:00+19:00"};
    int nils = 0;
    for (int k = 0; k < 9; k++) nils += [p dateFromString:@(bad[k])] == nil;
    printf("parse refused %d of 9\n", nils);
    p.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
    printf("parse fraction %.3f no fraction nil %d empty fraction nil %d\n", [p dateFromString:@"2024-03-31T01:00:00.125Z"].timeIntervalSince1970,
           [p dateFromString:@"2024-03-31T01:00:00Z"] == nil, [p dateFromString:@"2024-03-31T01:00:00.Z"] == nil);
    p.formatOptions = NSISO8601DateFormatWithYear | NSISO8601DateFormatWithWeekOfYear | NSISO8601DateFormatWithDay | NSISO8601DateFormatWithDashSeparatorInDate;
    printf("parse week %lld\n", unix_of([p dateFromString:@"2020-W53-5"]));
    NSISO8601DateFormatter *q = [NSISO8601DateFormatter new];
    BOOL round = YES;
    for (double t = -3000000000.0; t < 4000000000.0; t += 123456789.0) {
        NSDate *d = unix_date(t);
        if (![[q dateFromString:[q stringFromDate:d]] isEqualToDate:d]) round = NO;
    }
    printf("round trips %d object value %s %d\n", round, [q stringForObjectValue:unix_date(0)].UTF8String, [q stringForObjectValue:@"x"] == nil);
}

static void errors(void) {
    NSCalendar *c = gregorian(@"UTC");
    printf("unknown identifier nil %d\n", [NSCalendar calendarWithIdentifier:@"hebrew"] == nil);
    raises("components nil date", ^{ (void)[c components:NSCalendarUnitYear fromDate:(NSDate *)nil]; });
    raises("from components nil", ^{ (void)[c dateFromComponents:(NSDateComponents *)nil]; });
    raises("adding to nil", ^{ (void)[c dateByAddingUnit:NSCalendarUnitDay value:1 toDate:(NSDate *)nil options:0]; });
    raises("time zone not a zone", ^{ c.timeZone = (NSTimeZone *)@"Europe/Berlin"; });
    raises("negative duration", ^{ (void)[[NSDateInterval alloc] initWithStartDate:unix_date(0) duration:-1]; });
    raises("end before start", ^{ (void)[[NSDateInterval alloc] initWithStartDate:unix_date(10) endDate:unix_date(0)]; });
    raises("interval nil", ^{ (void)[[[NSDateInterval alloc] init] intersectsDateInterval:(NSDateInterval *)nil]; });
    raises("format nil", ^{ (void)[[NSISO8601DateFormatter new] stringFromDate:(NSDate *)nil]; });
    raises("parse nil", ^{ (void)[[NSISO8601DateFormatter new] dateFromString:(NSString *)nil]; });
}

int main(void) {
    @autoreleasepool {
        decomposing();
        composing();
        adding();
        differences();
        ranges();
        bridging();
        intervals();
        iso8601();
        errors();
    }
    return 0;
}
