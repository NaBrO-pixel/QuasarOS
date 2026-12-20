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
