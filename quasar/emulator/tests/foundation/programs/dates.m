/* NSDate and NSTimeZone, toll-free bridged with CFDate and CFTimeZone
 * (docs/FOUNDATION.md F2), built with -fobjc-arc and -fobjc-exceptions.
 * Time zones come from the host's tzdata; the expected offsets,
 * abbreviations, daylight-saving flags and transitions were computed with
 * Python's zoneinfo, a separate reader of the same files. The modes:
 *   dates            dates, zones, transitions, damaged data, errors
 *   dates system N   the system zone's name, checked against N (run.sh
 *                    sets TZ, or passes /etc/localtime's zone) */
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
static NSDate *unix_date(double t) { return [NSDate dateWithTimeIntervalSince1970:t]; }

static void dates(void) {
    NSDate *ref = [NSDate dateWithTimeIntervalSinceReferenceDate:0];
    printf("reference %s\n", ref.description.UTF8String);
    NSDate *epoch = unix_date(0);
    printf("epoch %s since reference %.0f\n", epoch.description.UTF8String, epoch.timeIntervalSinceReferenceDate);
    printf("before epoch %s\n", unix_date(-1).description.UTF8String);
    printf("leap day %s\n", unix_date(951782400).description.UTF8String);
    printf("2100-03-01 %s\n", unix_date(4107542400.0).description.UTF8String);
    printf("distant past %s %.0f\n", NSDate.distantPast.description.UTF8String, NSDate.distantPast.timeIntervalSinceReferenceDate);
    printf("distant future %s %.0f\n", NSDate.distantFuture.description.UTF8String, NSDate.distantFuture.timeIntervalSinceReferenceDate);
    NSDate *a = [[NSDate alloc] initWithTimeIntervalSinceReferenceDate:100.5];
    NSDate *b = [a dateByAddingTimeInterval:-0.25];
    printf("compare %ld %ld %ld\n", (long)[a compare:b], (long)[b compare:a], (long)[a compare:[a copy]]);
    printf("earlier %d later %d\n", [a earlierDate:b] == b, [a laterDate:b] == a);
    printf("equal %d %d hash %d\n", [a isEqual:[NSDate dateWithTimeIntervalSinceReferenceDate:100.5]], [a isEqualToDate:b],
           a.hash == [NSDate dateWithTimeIntervalSinceReferenceDate:100.5].hash);
    printf("interval %.2f since 1970 %.1f\n", [a timeIntervalSinceDate:b], a.timeIntervalSince1970);
    NSDate *c = [NSDate dateWithTimeInterval:60 sinceDate:ref];
    printf("since date %s\n", c.description.UTF8String);
    double before = [NSDate timeIntervalSinceReferenceDate];
    NSDate *now = [NSDate date];
    printf("now is recent %d\n", now.timeIntervalSinceReferenceDate >= before && now.timeIntervalSinceNow <= 0 && now.timeIntervalSinceNow > -5);
    CFDateRef cf = CFDateCreate(NULL, 3600);
    NSDate *bridged = (__bridge NSDate *)cf;
    printf("bridged %d %s %.0f\n", [bridged isKindOfClass:[NSDate class]], bridged.description.UTF8String,
           CFDateGetTimeIntervalSinceDate(cf, (__bridge CFDateRef)ref));
    printf("CF compare %ld\n", (long)CFDateCompare(cf, (__bridge CFDateRef)ref, NULL));
    CFRelease(cf);
}

static void zone_at(NSTimeZone *z, double t) {
    NSDate *d = unix_date(t);
    NSDate *next = [z nextDaylightSavingTimeTransitionAfterDate:d];
    printf("  %.0f: %ld %s dst %d %.0f next %s\n", t, (long)[z secondsFromGMTForDate:d], [z abbreviationForDate:d].UTF8String,
           [z isDaylightSavingTimeForDate:d], [z daylightSavingTimeOffsetForDate:d],
           next ? [NSString stringWithFormat:@"%.0f", next.timeIntervalSince1970].UTF8String : "none");
}

static void zones(void) {
    struct { const char *name; double times[6]; } cases[] = {
        {"Europe/Berlin", {1711846799, 1711846800, 1729990799, 1729990800, 0, 2524608000.0}},
        {"America/New_York", {1710054000, 1710054001, 1730613599, 1730613600, -1e9, 4102444800.0}},
        {"Australia/Lord_Howe", {1712415599, 1712415600, 1728142199, 1728142200, 1704067200, 1735689600}},
        {"Europe/Amsterdam", {-1500000000, -1000000000, -900000000, 0, 1700000000, -3000000000.0}},
        {"Asia/Kolkata", {-1000000000, 0, 1700000000, -2000000000.0, 1e9, 2e9}},
    };
    for (unsigned i = 0; i < sizeof cases / sizeof cases[0]; i++) {
        NSTimeZone *z = [NSTimeZone timeZoneWithName:[NSString stringWithUTF8String:cases[i].name]];
        if (z == nil) {
            printf("%s: missing\n", cases[i].name);
            continue;
        }
        printf("%s\n", z.name.UTF8String);
        for (int k = 0; k < 6; k++) zone_at(z, cases[i].times[k]);
    }
    NSTimeZone *gmt = [NSTimeZone timeZoneWithName:@"GMT"];
    printf("GMT %s %ld %s next %d\n", gmt.name.UTF8String, (long)gmt.secondsFromGMT, gmt.abbreviation.UTF8String,
           gmt.nextDaylightSavingTimeTransition == nil);
    NSTimeZone *utc = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    printf("UTC %s %ld %s\n", utc.name.UTF8String, (long)utc.secondsFromGMT, utc.abbreviation.UTF8String);
    for (NSInteger s = -12600; s <= 19800; s += 16200) {
        NSTimeZone *f = [NSTimeZone timeZoneForSecondsFromGMT:s];
        printf("fixed %ld: %s %s %ld\n", (long)s, f.name.UTF8String, f.abbreviation.UTF8String, (long)f.secondsFromGMT);
    }
    printf("fixed out of range nil %d\n", [NSTimeZone timeZoneForSecondsFromGMT:19 * 3600] == nil);
    printf("unknown nil %d\n", [NSTimeZone timeZoneWithName:@"Nowhere/Never"] == nil);
    printf("parent path nil %d\n", [NSTimeZone timeZoneWithName:@"../../../etc/passwd"] == nil);
    printf("absolute path nil %d\n", [NSTimeZone timeZoneWithName:@"/etc/localtime"] == nil);
    printf("abbreviation unknown nil %d\n", [NSTimeZone timeZoneWithAbbreviation:@"CEST"] == nil);
    NSArray *known = NSTimeZone.knownTimeZoneNames;
    BOOL sorted = YES;
    for (NSUInteger i = 1; i < known.count; i++) {
        if ([known[i - 1] compare:known[i]] != NSOrderedAscending) sorted = NO;
    }
    printf("known: many %d sorted %d Berlin %d Lord_Howe %d\n", known.count > 300, sorted, [known containsObject:@"Europe/Berlin"],
           [known containsObject:@"Australia/Lord_Howe"]);
    NSTimeZone *berlin = [NSTimeZone timeZoneWithName:@"Europe/Berlin"];
    NSTimeZone *again = [[NSTimeZone alloc] initWithName:@"Europe/Berlin"];
    printf("equal %d %d copy %d\n", [berlin isEqualToTimeZone:again], [berlin isEqual:gmt], [berlin copy] == berlin);
    NSString *desc = [berlin.description substringToIndex:@"Europe/Berlin (".length];
    printf("description starts %s\n", desc.UTF8String);

    // Bridging both ways.
    CFTimeZoneRef cz = CFTimeZoneCreateWithName(NULL, CFSTR("America/New_York"), 0);
    NSTimeZone *nz = (__bridge NSTimeZone *)cz;
    printf("CF zone class %d name %s offset %.0f\n", [nz isKindOfClass:[NSTimeZone class]], nz.name.UTF8String,
           CFTimeZoneGetSecondsFromGMT(cz, 0));
    CFStringRef ab = CFTimeZoneCopyAbbreviation(cz, 200000000);
    printf("CF abbreviation %s dst %d\n", [(__bridge NSString *)ab UTF8String], CFTimeZoneIsDaylightSavingTime(cz, 200000000));
    CFRelease(ab);
    printf("CF next %.0f\n", CFTimeZoneGetNextDaylightSavingTimeTransition(cz, 0));
    CFRelease(cz);
}

static NSData *mutated(NSData *d, NSUInteger at, unsigned char value) {
    NSMutableData *m = [d mutableCopy];
    ((unsigned char *)m.mutableBytes)[at] = value;
    return m;
}

static void damaged(void) {
    NSData *good = [NSTimeZone timeZoneWithName:@"Europe/Berlin"].data;
    printf("data %d round trip %d\n", good.length > 44,
           [[NSTimeZone timeZoneWithName:@"Copy/Berlin" data:good] secondsFromGMTForDate:unix_date(1720000000)] == 7200);
    printf("bad magic nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:mutated(good, 0, 'X')] == nil);
    printf("bad version nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:mutated(good, 4, '9')] == nil);
    printf("truncated nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:[good subdataWithRange:NSMakeRange(0, good.length / 2)]] == nil);
    printf("header only nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:[good subdataWithRange:NSMakeRange(0, 44)]] == nil);
    printf("huge count nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:mutated(good, 32, 0x7f)] == nil);
    printf("empty nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:[NSData data]] == nil);
    /* The version 2 block (RFC 8536: readers of version 2 and later use
     * it, and may skip version 1's): its first transition-type index
     * pointing past the types, and two equal transition times. */
    const unsigned char *p = good.bytes;
#define BE32(o) ((unsigned)p[(o)] << 24 | (unsigned)p[(o) + 1] << 16 | (unsigned)p[(o) + 2] << 8 | p[(o) + 3])
    NSUInteger v1 = 44 + BE32(32) * 5 + BE32(36) * 6 + BE32(40) + BE32(28) * 8 + BE32(24) + BE32(20);
    unsigned timecnt = BE32(v1 + 32);
    NSUInteger times = v1 + 44;
    printf("bad type index nil %d\n", timecnt > 0 && [NSTimeZone timeZoneWithName:@"X" data:mutated(good, times + timecnt * 8, 0xee)] == nil);
    NSMutableData *dup = [good mutableCopy];
    if (timecnt >= 2) memcpy((unsigned char *)dup.mutableBytes + times + 8, (const unsigned char *)good.bytes + times, 8);
    printf("unsorted times nil %d\n", timecnt >= 2 && [NSTimeZone timeZoneWithName:@"X" data:dup] == nil);
    printf("v1 block ignored %d\n", [NSTimeZone timeZoneWithName:@"X" data:mutated(good, 44 + BE32(32) * 4, 0xee)] != nil);
    printf("bad offset nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:mutated(good, times + timecnt * 9, 0x7f)] == nil);
    printf("bad footer nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:mutated(good, good.length - 3, '%')] == nil);
    /* A footer without its closing newline. */
    NSMutableData *nofoot = [good mutableCopy];
    [nofoot setLength:good.length - 1];
    printf("open footer nil %d\n", [NSTimeZone timeZoneWithName:@"X" data:nofoot] == nil);
}

static void errors(void) {
    raises("date nil", ^{ [[NSDate date] timeIntervalSinceDate:(NSDate *)nil]; });
    raises("compare nil", ^{ [[NSDate date] compare:(NSDate *)nil]; });
    raises("since date nil", ^{ (void)[NSDate dateWithTimeInterval:1 sinceDate:(NSDate *)nil]; });
    raises("zone name nil", ^{ (void)[NSTimeZone timeZoneWithName:(NSString *)nil]; });
    raises("zone for date nil", ^{ [[NSTimeZone timeZoneWithName:@"GMT"] secondsFromGMTForDate:(NSDate *)nil]; });
    raises("zone data not data", ^{ (void)[NSTimeZone timeZoneWithName:@"X" data:(NSData *)@"x"]; });
    raises("default not a zone", ^{ NSTimeZone.defaultTimeZone = (NSTimeZone *)@"x"; });
}

static void system_zone(const char *want) {
    NSTimeZone *s = NSTimeZone.systemTimeZone;
    printf("system %s matches %d offset at 1720000000 %ld\n", s.name.UTF8String, strcmp(s.name.UTF8String, want) == 0,
           (long)[s secondsFromGMTForDate:unix_date(1720000000)]);
    printf("default is system %d\n", [NSTimeZone.defaultTimeZone isEqual:s]);
    NSTimeZone.defaultTimeZone = [NSTimeZone timeZoneWithName:@"Asia/Tokyo"];
    printf("default now %s system still %d\n", NSTimeZone.defaultTimeZone.name.UTF8String, [NSTimeZone.systemTimeZone isEqual:s]);
    [NSTimeZone resetSystemTimeZone];
    printf("after reset %d\n", [NSTimeZone.systemTimeZone isEqual:s]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && strcmp(argv[1], "system") == 0) {
            system_zone(argv[2]);
            return 0;
        }
        dates();
        zones();
        damaged();
        errors();
    }
    return 0;
}
