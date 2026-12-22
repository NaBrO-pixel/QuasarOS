/* A small journal kept in files with F2-F4's Foundation classes, under ARC
 * (docs/FOUNDATION.md F2-F4): NSCalendar and NSDateComponents make the
 * entries' dates, NSDateFormatter and NSISO8601DateFormatter write them,
 * NSURL and NSFileManager make a directory, NSJSONSerialization,
 * NSPropertyListSerialization and NSKeyedArchiver store the journal three
 * ways, and NSError reports a file that is not there.
 *
 *   quasar-cc -fobjc-arc -o journal journal.m -framework Foundation -lobjc
 *   quasar run ./journal */
#include <stdio.h>
#include <Foundation/Foundation.h>

@interface Entry : NSObject <NSSecureCoding>
@property (copy) NSString *title;
@property (copy) NSDate *date;
@end
@implementation Entry
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.title forKey:@"title"];
    [coder encodeObject:self.date forKey:@"date"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _title = [coder decodeObjectOfClass:[NSString class] forKey:@"title"];
        _date = [coder decodeObjectOfClass:[NSDate class] forKey:@"date"];
    }
    return self;
}
@end

int main(void) {
    @autoreleasepool {
        NSTimeZone *utc = [NSTimeZone timeZoneWithName:@"UTC"];
        NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        cal.timeZone = utc;
        NSDateComponents *dc = [[NSDateComponents alloc] init];
        dc.year = 2024;
        dc.month = 2;
        dc.day = 27;
        dc.hour = 9;
        NSDate *first = [cal dateFromComponents:dc];

        /* Three entries, two days apart. */
        NSMutableArray *entries = [NSMutableArray array];
        NSArray *titles = @[@"Started the journal", @"Leap day", @"Second of March"];
        for (NSUInteger i = 0; i < titles.count; i++) {
            Entry *e = [[Entry alloc] init];
            e.title = titles[i];
            e.date = [cal dateByAddingUnit:NSCalendarUnitDay value:(NSInteger)i * 2 toDate:first options:0];
            [entries addObject:e];
        }
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.timeZone = utc;
        df.dateFormat = @"EEEE d MMMM y, HH:mm";
        NSISO8601DateFormatter *iso = [[NSISO8601DateFormatter alloc] init];
        for (Entry *e in entries) {
            NSDateComponents *c = [cal components:NSCalendarUnitWeekday | NSCalendarUnitDay fromDate:e.date];
            printf("%-20s %s (%s, weekday %ld)\n", e.title.UTF8String, [df stringFromDate:e.date].UTF8String,
                   [iso stringFromDate:e.date].UTF8String, (long)c.weekday);
        }
        NSDateComponents *span = [cal components:NSCalendarUnitDay fromDate:((Entry *)entries.firstObject).date toDate:((Entry *)entries.lastObject).date options:0];
        printf("days covered: %ld\n", (long)span.day);

        /* A directory for the files. */
        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *dir = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                      [NSString stringWithFormat:@"journal-%d", [[NSProcessInfo processInfo] processIdentifier]]];
        NSError *error = nil;
        if (![fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:&error]) {
            printf("cannot make the directory: %s\n", error.localizedDescription.UTF8String);
            return 1;
        }

        /* JSON. */
        NSMutableArray *plain = [NSMutableArray array];
        for (Entry *e in entries) [plain addObject:@{@"title": e.title, @"date": [iso stringFromDate:e.date]}];
        NSData *json = [NSJSONSerialization dataWithJSONObject:plain options:NSJSONWritingSortedKeys error:&error];
        NSURL *jsonURL = [dir URLByAppendingPathComponent:@"journal.json"];
        [json writeToURL:jsonURL options:NSDataWritingAtomic error:&error];
        NSArray *readJSON = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:jsonURL] options:0 error:&error];
        printf("JSON: %lu bytes, %lu entries, first %s\n", (unsigned long)json.length, (unsigned long)readJSON.count,
               [readJSON[0][@"title"] UTF8String]);

        /* A property list (binary), with real dates. */
        NSMutableArray *plist = [NSMutableArray array];
        for (Entry *e in entries) [plist addObject:@{@"title": e.title, @"date": e.date}];
        NSData *bin = [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
        NSURL *plistURL = [dir URLByAppendingPathComponent:@"journal.plist"];
        [bin writeToURL:plistURL options:0 error:&error];
        NSPropertyListFormat fmt = 0;
        NSArray *readPlist = [NSPropertyListSerialization propertyListWithData:[NSData dataWithContentsOfURL:plistURL] options:0 format:&fmt error:&error];
        printf("property list: binary %d, %lu entries, dates equal %d\n", fmt == NSPropertyListBinaryFormat_v1_0,
               (unsigned long)readPlist.count, [readPlist[1][@"date"] isEqual:((Entry *)entries[1]).date]);

        /* A keyed archive of the objects themselves. */
        NSData *arch = [NSKeyedArchiver archivedDataWithRootObject:entries requiringSecureCoding:YES error:&error];
        NSArray *back = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:[NSArray class], [Entry class], nil]
                                                            fromData:arch error:&error];
        printf("keyed archive: %lu entries, last \"%s\"\n", (unsigned long)back.count, [[back.lastObject title] UTF8String]);

        /* What is in the directory, then a file that is not there. */
        NSArray *names = [[fm contentsOfDirectoryAtPath:dir.path error:&error] sortedArrayUsingSelector:@selector(compare:)];
        printf("files: %s\n", [names componentsJoinedByString:@", "].UTF8String);
        NSData *missing = [NSData dataWithContentsOfURL:[dir URLByAppendingPathComponent:@"missing.txt"] options:0 error:&error];
        printf("missing file: %s, %s %ld\n", missing ? "read" : "not read", error.domain.UTF8String, (long)error.code);
        [fm removeItemAtURL:dir error:NULL];
        printf("cleaned up: %d\n", ![fm fileExistsAtPath:dir.path]);
    }
    return 0;
}
