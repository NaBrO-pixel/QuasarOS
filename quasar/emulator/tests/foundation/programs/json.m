/* NSJSONSerialization (docs/FOUNDATION.md F4b), built with -fobjc-arc and
 * -fobjc-exceptions. */
#include <stdio.h>
#include <string.h>
#include <Foundation/Foundation.h>

static const char *s(id v) { return v ? [[v description] UTF8String] : "(nil)"; }
static void show(const char *what, NSData *d) {
    if (!d) {
        printf("%s: (nil)\n", what);
        return;
    }
    printf("%s: %.*s\n", what, (int)d.length, (const char *)d.bytes);
}
static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s: %s\n", what, e.name.UTF8String, e.reason.UTF8String);
    }
}
static id parse(NSString *text, NSJSONReadingOptions opt, NSError **e) {
    return [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:opt error:e];
}

static void writing(void) {
    NSDictionary *d = @{
        @"name" : @"Quasar \"q\" / \\ \u00e9\n",
        @"count" : @42,
        @"ratio" : @0.1,
        @"big" : @1e21,
        @"yes" : @YES,
        @"none" : [NSNull null],
        @"list" : @[ @1, @[], @{} ],
        @"Upper" : @-3
    };
    show("sorted", [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingSortedKeys error:NULL]);
    show("pretty", [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingSortedKeys | NSJSONWritingPrettyPrinted error:NULL]);
    show("slashes", [NSJSONSerialization dataWithJSONObject:@[ @"a/b" ] options:NSJSONWritingWithoutEscapingSlashes error:NULL]);
    show("control", [NSJSONSerialization dataWithJSONObject:@[ @"\x01\x1f\x7f" ] options:0 error:NULL]);
    show("fragment", [NSJSONSerialization dataWithJSONObject:@"just text" options:NSJSONWritingFragmentsAllowed error:NULL]);
    printf("valid dict %d fragment %d url %d nan %d number key %d\n", [NSJSONSerialization isValidJSONObject:d],
           [NSJSONSerialization isValidJSONObject:@"x"], [NSJSONSerialization isValidJSONObject:@[ [NSURL URLWithString:@"http://h/"] ]],
           [NSJSONSerialization isValidJSONObject:@[ @(0.0 / 0.0) ]], [NSJSONSerialization isValidJSONObject:@{@1 : @2}]);
    raises("write a fragment", ^{
        [NSJSONSerialization dataWithJSONObject:@"x" options:0 error:NULL];
    });
    raises("write NaN", ^{
        [NSJSONSerialization dataWithJSONObject:@[ @(0.0 / 0.0) ] options:0 error:NULL];
    });
    raises("write infinity", ^{
        [NSJSONSerialization dataWithJSONObject:@[ @(1.0 / 0.0) ] options:0 error:NULL];
    });
    raises("write a number key", ^{
        [NSJSONSerialization dataWithJSONObject:@{@1 : @2} options:0 error:NULL];
    });
    raises("write a date", ^{
        [NSJSONSerialization dataWithJSONObject:@[ [NSDate dateWithTimeIntervalSinceReferenceDate:0] ] options:0 error:NULL];
    });
}

static void reading(void) {
    NSError *e = nil;
    NSDictionary *d = parse(@"{\"a\": [1, 2.5, -3e2, true, false, null], \"b\": \"caf\\u00e9 \\ud83d\\ude00\", \"c\": {}}", 0, &e);
    printf("read: %s count %lu\n", e ? "error" : "ok", (unsigned long)d.count);
    NSArray *a = d[@"a"];
    printf("a: %lld %g %g %s %s %s\n", [a[0] longLongValue], [a[1] doubleValue], [a[2] doubleValue], s(a[3]), s(a[4]), a[5] == [NSNull null] ? "NSNull" : "?");
    printf("b: %s\n", [d[@"b"] UTF8String]);
    printf("round trip equal %d\n", [parse([[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:d options:0 error:NULL]
                                                                 encoding:NSUTF8StringEncoding], 0, NULL) isEqual:d]);
    e = nil;
    id bad = parse(@"{\n  \"a\": 1,\n  \"b\" 2\n}", 0, &e);
    printf("malformed: %s %s %ld %s\n", bad ? "result" : "nil", e.domain.UTF8String, (long)e.code, [e.userInfo[@"NSDebugDescription"] UTF8String]);
    e = nil;
    bad = parse(@"42", 0, &e);
    printf("fragment: %s %ld\n", bad ? "result" : "nil", (long)e.code);
    printf("fragment allowed: %s\n", s(parse(@"42", NSJSONReadingFragmentsAllowed, NULL)));
    NSData *utf16 = [@"[\"\u00e9\"]" dataUsingEncoding:NSUTF16LittleEndianStringEncoding];
    printf("utf-16: %s\n", s([[NSJSONSerialization JSONObjectWithData:utf16 options:0 error:NULL] firstObject]));
    NSMutableDictionary *m = parse(@"{\"list\": [], \"s\": \"x\"}", NSJSONReadingMutableContainers, NULL);
    m[@"new"] = @1;
    [m[@"list"] addObject:@2];
    printf("mutable containers: %lu %s\n", (unsigned long)m.count, s([m[@"list"] firstObject]));
    NSMutableArray *ml = parse(@"[\"x\"]", NSJSONReadingMutableContainers | NSJSONReadingMutableLeaves, NULL);
    [ml[0] appendString:@"yz"];
    printf("mutable leaves: %s\n", s(ml[0]));
    NSDictionary *twice = parse(@"{\"a\": 1, \"b\": 3, \"a\": 2}", 0, NULL);
    printf("repeated key: a %s count %lu\n", s(twice[@"a"]), (unsigned long)twice.count);
    raises("nil data", ^{
        [NSJSONSerialization JSONObjectWithData:(NSData *)nil options:0 error:NULL];
    });
}

int main(void) {
    @autoreleasepool {
        writing();
        reading();
    }
    return 0;
}
