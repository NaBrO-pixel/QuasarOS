/* The leak check of docs/FOUNDATION.md §4: F1's classes used N times
 * (the first argument), each round in its own autorelease pool. Run with
 * QUASAR_LEAK_CHECK=1, quasar reports the objects still alive at exit;
 * tests/foundation/run.sh checks that 1 round and 300 rounds leave the
 * same number, so no round leaks. Built with ARC. */
#include <stdio.h>
#include <stdlib.h>
#include <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>

static void round_once(int i) {
    NSMutableSet *s = [NSMutableSet setWithObjects:@"a", @"b", @(i), nil];
    [s unionSet:[NSSet setWithArray:@[ @"c", @"a" ]]];
    NSCountedSet *bag = [[NSCountedSet alloc] initWithArray:@[ @1, @1, @2 ]];
    [bag removeObject:@1];
    NSMutableOrderedSet *os = [NSMutableOrderedSet orderedSetWithArray:@[ @"x", @"y", @"x" ]];
    [os insertObject:@"z" atIndex:0];
    NSMutableIndexSet *is = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(2, 5)];
    [is shiftIndexesStartingAtIndex:3 by:-1];
    NSMutableCharacterSet *cs = [NSMutableCharacterSet letterCharacterSet];
    [cs addCharactersInString:@"-_"];
    NSError *e = [NSError errorWithDomain:NSCocoaErrorDomain code:i userInfo:@{NSLocalizedDescriptionKey : @"x"}];
    NSString *d = e.localizedDescription;
    NSUUID *u = [NSUUID UUID];
    NSUUID *u2 = [[NSUUID alloc] initWithUUIDString:u.UUIDString];
    NSValue *v = [NSValue valueWithRange:NSMakeRange(1, 2)];
    NSArray *sorted = [@[ @"bb", @"a", @"ccc" ] sortedArrayUsingDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:nil ascending:NO] ]];
    NSString *t = [@"  Stra\u00dfe \u03a3\u039f\u03a3  " stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSString *l = t.lowercaseString.capitalizedString.decomposedStringWithCanonicalMapping.precomposedStringWithCanonicalMapping;
    NSArray *parts = [@"a,b;c" componentsSeparatedByCharactersInSet:[NSCharacterSet punctuationCharacterSet]];
    NSString *p = [[@"~/x/../y.tiff" stringByStandardizingPath] stringByDeletingPathExtension];
    NSArray *comps = p.pathComponents;
    NSData *data = [l dataUsingEncoding:NSUTF8StringEncoding];
    NSString *back = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSMutableString *m = [back mutableCopy];
    [m replaceOccurrencesOfString:@"s" withString:@"S" options:NSCaseInsensitiveSearch range:NSMakeRange(0, m.length)];
    NSScanner *sc = [NSScanner scannerWithString:@"12 0x1F 3.5 word"];
    int n = 0;
    unsigned h = 0;
    double f = 0;
    NSString *w = nil;
    [sc scanInt:&n];
    [sc scanHexInt:&h];
    [sc scanDouble:&f];
    [sc scanCharactersFromSet:[NSCharacterSet letterCharacterSet] intoString:&w];
    CFMutableStringRef cf = CFStringCreateMutableCopy(NULL, 0, (__bridge CFStringRef)m);
    CFStringFold(cf, kCFCompareCaseInsensitive | kCFCompareDiacriticInsensitive, NULL);
    CFRelease(cf);
    if (i == 0) {
        printf("%lu %lu %lu %lu %lu %s %d %lu %s %lu %lu %s %s %d %u %g %s\n", (unsigned long)s.count,
               (unsigned long)[bag countForObject:@1], (unsigned long)os.count, (unsigned long)is.count,
               (unsigned long)[cs characterIsMember:'-'], d.UTF8String, [u isEqual:u2], (unsigned long)v.rangeValue.length,
               [sorted[0] UTF8String], (unsigned long)parts.count, (unsigned long)comps.count, l.UTF8String, m.UTF8String,
               n, h, f, w.UTF8String);
    }
    // F2: dates, zones, calendars, components, intervals, ISO 8601.
    NSTimeZone *tz = [NSTimeZone timeZoneWithName:@"Europe/Berlin"];
    NSDate *when = [NSDate dateWithTimeIntervalSince1970:1711846800 + i];
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = tz;
    NSDateComponents *parts2 = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitCalendar |
                                               NSCalendarUnitTimeZone fromDate:when];
    NSDate *later = [cal dateByAddingUnit:NSCalendarUnitMonth value:1 toDate:when options:0];
    NSDateComponents *diff = [cal components:NSCalendarUnitDay fromDate:when toDate:later options:0];
    NSDateInterval *span = [[NSDateInterval alloc] initWithStartDate:when endDate:later];
    NSDateInterval *cut = [span intersectionWithDateInterval:[[NSDateInterval alloc] initWithStartDate:when duration:60]];
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    iso.timeZone = tz;
    NSString *text = [iso stringFromDate:when];
    NSDate *parsed = [iso dateFromString:text];
    NSDate *start = nil;
    NSTimeInterval len = 0;
    [cal rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&start interval:&len forDate:when];
    if (i == 0) {
        printf("%ld %ld %s %ld %.0f %s %d %.0f %lu\n", (long)parts2.year, (long)parts2.day, parts2.timeZone.name.UTF8String,
               (long)diff.day, cut.duration, text.UTF8String, [parsed isEqualToDate:when], len,
               (unsigned long)[cal.monthSymbols count]);
    }
    // F2c, F2d: locales and the process.
    NSLocale *loc = [NSLocale localeWithLocaleIdentifier:@"zh-hant-tw@collation=stroke"];
    NSDictionary *lc = [NSLocale componentsFromLocaleIdentifier:loc.localeIdentifier];
    NSString *joined = [NSLocale localeIdentifierFromComponents:lc];
    NSLocale *cur = NSLocale.currentLocale;
    NSArray *pref = NSLocale.preferredLanguages;
    CFLocaleRef cfl = CFLocaleCreate(NULL, CFSTR("de_DE"));
    NSString *country = [(__bridge NSLocale *)cfl objectForKey:NSLocaleCountryCode];
    NSProcessInfo *pi = NSProcessInfo.processInfo;
    NSString *g = pi.globallyUniqueString;
    NSDictionary *env = pi.environment;
    NSArray *args = pi.arguments;
    NSString *ver = pi.operatingSystemVersionString;
    NSString *pname = pi.processName;
    if (i == 0) {
        printf("%s %s %lu %s %d %d %s %d %d %lu %d\n", pname.UTF8String, joined.UTF8String, (unsigned long)lc.count, loc.scriptCode.UTF8String, cur != nil,
               pref.count > 0, country.UTF8String, g.length > 36, env.count > 0, (unsigned long)args.count, [ver hasPrefix:@"Version "]);
    }
    CFRelease(cfl);
    // F3a: URLs.
    NSURL *base = [NSURL URLWithString:@"http://h/a/b?q"];
    NSURL *rel = [NSURL URLWithString:@"../c%20d#f" relativeToURL:base];
    NSURL *file = [[NSURL fileURLWithPath:@"/tmp/x y"] URLByAppendingPathComponent:@"z" isDirectory:NO];
    NSURLComponents *uc = [NSURLComponents componentsWithURL:rel resolvingAgainstBaseURL:YES];
    uc.queryItems = @[ [NSURLQueryItem queryItemWithName:@"k" value:@"v w"] ];
    NSString *enc = [@"a b" stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    if (i == 0) {
        printf("%s %s %s %s %s %lu\n", rel.absoluteString.UTF8String, rel.path.UTF8String, file.fileSystemRepresentation, uc.string.UTF8String,
               enc.stringByRemovingPercentEncoding.UTF8String, (unsigned long)rel.pathComponents.count);
    }
    // F3b: files (in "leakdir" under the current directory).
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:@"leakdir/sub dir" withIntermediateDirectories:YES attributes:nil error:nil];
    [@"text ü" writeToFile:@"leakdir/sub dir/t.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSString *ftext = [NSString stringWithContentsOfFile:@"leakdir/sub dir/t.txt" encoding:NSUTF8StringEncoding error:nil];
    NSData *bytes = [NSData dataWithContentsOfFile:@"leakdir/sub dir/t.txt"];
    NSDictionary *attrs = [fm attributesOfItemAtPath:@"leakdir/sub dir/t.txt" error:nil];
    NSError *ferr = nil;
    [NSData dataWithContentsOfFile:@"leakdir/none" options:0 error:&ferr];
    [fm copyItemAtPath:@"leakdir/sub dir" toPath:@"leakdir/copy" error:nil];
    NSArray *sub = [fm subpathsOfDirectoryAtPath:@"leakdir" error:nil];
    NSDirectoryEnumerator *walk = [fm enumeratorAtPath:@"leakdir"];
    NSUInteger walked = walk.allObjects.count;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:@"leakdir/copy/t.txt"];
    NSData *head = [fh readDataOfLength:4];
    [fh closeFile];
    [fm removeItemAtPath:@"leakdir" error:nil];
    if (i == 0) {
        printf("%s %lu %s %ld %lu %lu %lu\n", ftext.UTF8String, (unsigned long)bytes.length, [attrs[NSFileType] UTF8String], (long)ferr.code,
               (unsigned long)sub.count, (unsigned long)walked, (unsigned long)head.length);
    }
    // Exceptions: Foundation's, the program's own (made, allocated,
    // +raise:format:, a string), a rethrow; each is released once caught.
    int caught = 0;
    for (int k = 0; k < 5; k++) {
        @try {
            @try {
                if (k == 0) @throw [NSException exceptionWithName:@"Mine" reason:@"made" userInfo:@{@"k" : @1}];
                if (k == 1) @throw [[NSException alloc] initWithName:@"Alloc" reason:@"init" userInfo:nil];
                if (k == 2) [NSException raise:@"Fmt" format:@"n=%d", k];
                if (k == 3) @throw @"a string";
                [@[] objectAtIndex:9];
            } @catch (NSException *x) {
                if (k == 0) @throw;
                caught++;
            }
        } @catch (id outer) {
            caught++;
        }
    }
    if (i == 0) printf("exceptions %d\n", caught);
    // F4a: property lists in every format, errors, mutable reading.
    NSDictionary *pl = @{@"k" : @[ @1, @"two", [NSData dataWithBytes:"x" length:1] ], @"d" : [NSDate dateWithTimeIntervalSinceReferenceDate:0]};
    NSData *pxml = [NSPropertyListSerialization dataWithPropertyList:pl format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
    NSData *pbin = [NSPropertyListSerialization dataWithPropertyList:pl format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    id px = [NSPropertyListSerialization propertyListWithData:pxml options:NSPropertyListMutableContainersAndLeaves format:NULL error:nil];
    id pb = [NSPropertyListSerialization propertyListWithData:pbin options:0 format:NULL error:nil];
    id po = [NSPropertyListSerialization propertyListWithData:[@"{a = (b, <00>);}" dataUsingEncoding:NSUTF8StringEncoding]
                                                      options:0 format:NULL error:nil];
    NSError *perr = nil;
    [NSPropertyListSerialization propertyListWithData:[@"<plist>" dataUsingEncoding:NSUTF8StringEncoding] options:0 format:NULL error:&perr];
    NSError *werr = nil;
    [NSPropertyListSerialization dataWithPropertyList:@[ [NSNull null] ] format:NSPropertyListXMLFormat_v1_0 options:0 error:&werr];
    if (i == 0) {
        printf("plist %lu %lu %d %d %lu %ld %ld\n", (unsigned long)pxml.length, (unsigned long)pbin.length, [px isEqual:pl], [pb isEqual:pl],
               (unsigned long)[po count], (long)perr.code, (long)werr.code);
    }
    // F4b: JSON in, out (pretty and sorted), errors, exceptions.
    NSDictionary *jo = @{@"a" : @[ @1, @2.5, @"s/t", [NSNull null], @YES ], @"b" : @{@"c" : @"\u00e9"}};
    NSData *jd = [NSJSONSerialization dataWithJSONObject:jo options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
    id jb = [NSJSONSerialization JSONObjectWithData:jd options:NSJSONReadingMutableContainers | NSJSONReadingMutableLeaves error:nil];
    NSError *jerr = nil;
    [NSJSONSerialization JSONObjectWithData:[@"[1,]" dataUsingEncoding:NSUTF8StringEncoding] options:0 error:&jerr];
    BOOL jraised = NO;
    @try {
        [NSJSONSerialization dataWithJSONObject:@[ [NSDate date] ] options:0 error:nil];
    } @catch (NSException *x) {
        jraised = YES;
    }
    if (i == 0) printf("json %lu %d %ld %d\n", (unsigned long)jd.length, [jb isEqual:jo], (long)jerr.code, jraised);
    // F4c: defaults written, read, refused and removed.
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud registerDefaults:@{@"leakReg" : @[ @1 ]}];
    [ud setObject:@{@"k" : @[ @"v", @2.5 ]} forKey:@"leakKey"];
    [ud setInteger:i forKey:@"leakRound"];
    BOOL udraised = NO;
    @try {
        [ud setObject:[NSDate class] forKey:@"leakBad"];
    } @catch (NSException *x) {
        udraised = YES;
    }
    NSUInteger udn = [[ud dictionaryRepresentation] count];
    NSUserDefaults *us = [[NSUserDefaults alloc] initWithSuiteName:@"org.quasar.leaks"];
    [us setBool:YES forKey:@"b"];
    [us removeObjectForKey:@"b"];
    CFPropertyListRef cv = CFPreferencesCopyAppValue(CFSTR("leakKey"), kCFPreferencesCurrentApplication);
    if (i == 0) printf("defaults %d %ld %d %d %d\n", [[ud objectForKey:@"leakKey"] count] == 1, (long)[ud integerForKey:@"leakRound"], udraised, udn > 2,
                       cv != NULL);
    if (cv) CFRelease(cv);
    [ud removeObjectForKey:@"leakKey"];
    // F4d: archives written and read, a refusal, a failure.
    NSData *ad = [NSKeyedArchiver archivedDataWithRootObject:@{@"a" : @[ @1, @"s", [NSDate date], [NSUUID UUID] ]} requiringSecureCoding:YES error:nil];
    NSError *aerr = nil;
    id ao = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:[NSDictionary class], [NSArray class], [NSString class], [NSNumber class],
                                                                               [NSDate class], [NSUUID class], nil]
                                                fromData:ad error:&aerr];
    NSError *aerr2 = nil;
    id ano = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSArray class] fromData:ad error:&aerr2];
    NSError *aerr3 = nil;
    [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:[ad subdataWithRange:NSMakeRange(0, 10)] error:&aerr3];
    if (i == 0) printf("archive %d %d %ld %ld\n", [ao count] == 1, ano == nil, (long)aerr2.code, (long)aerr3.code);
}

int main(int argc, char **argv) {
    int rounds = argc > 1 ? atoi(argv[1]) : 1;
    for (int i = 0; i < rounds; i++) {
        @autoreleasepool {
            round_once(i);
        }
    }
    printf("rounds %d\n", rounds);
    return 0;
}
