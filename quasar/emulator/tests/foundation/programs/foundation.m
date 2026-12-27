/* Foundation's classes under ARC (milestone O5), built with -fobjc-arc:
 * strings, numbers, arrays, dictionaries and data made through their
 * classes and literals (@"..." @42 @[] @{}), subscripting, for-in,
 * block enumeration and sorting, -description and %@, NSNull, copies
 * that are mutable or not, and toll-free bridging both ways: CF functions
 * on objects made by classes and messages to objects made by CF. Objects
 * of a guest class count themselves: the count must return to 0. */
#include <stdio.h>
#include <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>

static long live;

@interface Pet : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) int legs;
+ (instancetype)named:(NSString *)name legs:(int)legs;
@end
@implementation Pet
+ (instancetype)named:(NSString *)name legs:(int)legs {
    Pet *p = [self new];
    p.name = name;
    p.legs = legs;
    live++;
    return p;
}
- (void)dealloc { live--; }
- (NSString *)description { return [NSString stringWithFormat:@"<Pet %@, %d legs>", self.name, self.legs]; }
- (NSComparisonResult)compareLegs:(Pet *)other {
    if (self.legs != other.legs) return self.legs < other.legs ? NSOrderedAscending : NSOrderedDescending;
    return [self.name compare:other.name];
}
@end

static void put(NSString *s) { printf("%s\n", s.UTF8String); }

static void strings(void) {
    NSString *s = @"Hello";
    NSString *w = [s stringByAppendingString:@", world"];
    put(w);
    printf("length %lu, char 7 '%c'\n", (unsigned long)w.length, (char)[w characterAtIndex:7]);
    NSMutableString *m = [NSMutableString stringWithString:@"abc"];
    [m appendFormat:@"-%d-%@", 42, @"x"];
    [m insertString:@">" atIndex:0];
    put(m);
    put([NSString stringWithFormat:@"%@ %5.2f %s %ld", m, 3.14159, "cstr", (long)-7]);
    printf("upper %s lower %s\n", w.uppercaseString.UTF8String, w.lowercaseString.UTF8String);
    printf("prefix %d suffix %d contains %d\n", [w hasPrefix:@"Hell"], [w hasSuffix:@"world"], [w containsString:@"lo, w"]);
    NSRange r = [w rangeOfString:@"world"];
    printf("range %lu %lu, missing %d\n", (unsigned long)r.location, (unsigned long)r.length,
           [w rangeOfString:@"zzz"].location == NSNotFound);
    put([w substringWithRange:NSMakeRange(7, 5)]);
    NSArray *parts = [@"a,b,,c" componentsSeparatedByString:@","];
    printf("parts %lu: %s\n", (unsigned long)parts.count, [parts componentsJoinedByString:@"|"].UTF8String);
    put([@"one two two" stringByReplacingOccurrencesOfString:@"two" withString:@"2"]);
    printf("compare %ld %ld %ld\n", (long)[@"a" compare:@"b"], (long)[@"b" compare:@"a"], (long)[@"A" caseInsensitiveCompare:@"a"]);
    printf("int %d double %.1f\n", @"  42".intValue, @"2.5".doubleValue);
    NSString *u = [NSString stringWithUTF8String:"caf\xc3\xa9"];
    printf("utf8 length %lu equal %d\n", (unsigned long)u.length, [u isEqualToString:@"caf\u00e9"]);
    NSString *c = [m copy];
    NSMutableString *mc = [w mutableCopy];
    [mc setString:@"changed"];
    printf("copy %s, mutable copy %s, original %s\n", c.UTF8String, mc.UTF8String, w.UTF8String);
    printf("classes %d %d\n", [s isKindOfClass:[NSString class]], [m isKindOfClass:[NSMutableString class]]);
}

static void numbers(void) {
    NSNumber *i = @42, *d = @2.5, *b = @YES, *l = @(-7L), *c = @'z';
    put([NSString stringWithFormat:@"%@ %@ %@ %@ %@", i, d, b.description, l, c]);
    printf("values %d %.2f %d %lld %s\n", i.intValue, d.doubleValue, b.boolValue, l.longLongValue, i.objCType);
    printf("equal %d %d compare %ld\n", [i isEqual:@42], [i isEqual:@43], (long)[i compare:d]);
    printf("bool is number %d, kCFBooleanTrue %d\n", [b isKindOfClass:[NSNumber class]], (__bridge CFBooleanRef)b == kCFBooleanTrue);
    printf("null %d %s\n", [NSNull null] == (__bridge id)kCFNull, [NSNull null].description.UTF8String);
    put(i.stringValue);
}

static void arrays(void) {
    NSArray *a = @[ @"pear", @"apple", @"fig" ];
    printf("count %lu first %s last %s [1] %s\n", (unsigned long)a.count, [a.firstObject UTF8String],
           [a.lastObject UTF8String], [a[1] UTF8String]);
    for (NSString *s in a) printf("for-in %s\n", s.UTF8String);
    put([[a sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "]);
    NSArray *byLength = [a sortedArrayUsingComparator:^NSComparisonResult(NSString *x, NSString *y) {
        return x.length < y.length ? NSOrderedAscending : x.length > y.length ? NSOrderedDescending : NSOrderedSame;
    }];
    put([byLength componentsJoinedByString:@" "]);
    __block NSUInteger seen = 0;
    [a enumerateObjectsUsingBlock:^(NSString *s, NSUInteger idx, BOOL *stop) {
        printf("block %lu %s\n", (unsigned long)idx, s.UTF8String);
        seen++;
        if (idx == 1) *stop = YES;
    }];
    printf("stopped after %lu\n", (unsigned long)seen);
    NSMutableArray *m = [NSMutableArray array];
    for (int k = 0; k < 40; k++) [m addObject:@(k)];
    long sum = 0;
    for (NSNumber *n in m) sum += n.longValue;
    printf("40 numbers sum %ld\n", sum);
    [m removeObjectAtIndex:0];
    [m removeLastObject];
    m[0] = @"zero";
    [m insertObject:@"head" atIndex:0];
    printf("mutable %lu %s %s contains %d index %lu\n", (unsigned long)m.count, [m[0] UTF8String], [m[1] UTF8String],
           [m containsObject:@5], (unsigned long)[m indexOfObject:@5]);
    {
        /* Identity, not equality: two equal strings are different objects. */
        NSMutableString *s1 = [NSMutableString stringWithString:@"same"], *s2 = [NSMutableString stringWithString:@"same"];
        NSMutableArray *ids = [NSMutableArray arrayWithObjects:s1, s2, s1, nil];
        printf("identical: indexOfObject %lu, indexOfObjectIdenticalTo s2 %lu, absent %d\n", (unsigned long)[ids indexOfObject:s2],
               (unsigned long)[ids indexOfObjectIdenticalTo:s2], [ids indexOfObjectIdenticalTo:@"other"] == NSNotFound);
        [ids removeObjectIdenticalTo:s1];
        printf("removeObjectIdenticalTo s1: %lu left, the one left is s2 %d\n", (unsigned long)ids.count, ids[0] == s2);
    }
    NSEnumerator *e = [a reverseObjectEnumerator];
    id x;
    while ((x = [e nextObject])) printf("reverse %s\n", [x UTF8String]);
    NSArray *frozen = [m copy];
    printf("copy equal %d\n", [frozen isEqualToArray:m]);
    put([@[ @1, @"two", @[ @3 ] ] description]);
}

static void dictionaries(void) {
    NSDictionary *d = @{ @"one" : @1, @"two" : @2, @"three" : @3 };
    printf("count %lu two %d missing %d\n", (unsigned long)d.count, [d[@"two"] intValue], d[@"four"] == nil);
    long sum = 0;
    for (NSString *k in d) sum += [d[k] longValue] * (long)k.length;
    printf("for-in weighted sum %ld\n", sum);
    put([[d.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]);
    NSMutableDictionary *m = [d mutableCopy];
    m[@"four"] = @4;
    [m removeObjectForKey:@"one"];
    __block long total = 0;
    [m enumerateKeysAndObjectsUsingBlock:^(id key, NSNumber *v, BOOL *stop) { total += v.longValue; }];
    printf("mutable %lu total %ld\n", (unsigned long)m.count, total);
    put([@{ @"k" : @"v" } description]);
}

static void data(void) {
    NSMutableData *m = [NSMutableData dataWithBytes:"abc" length:3];
    [m appendBytes:"def" length:4];
    printf("data %lu %s\n", (unsigned long)m.length, (const char *)m.bytes);
    NSData *sub = [m subdataWithRange:NSMakeRange(1, 2)];
    printf("sub %.2s equal %d\n", (const char *)sub.bytes, [sub isEqualToData:[NSData dataWithBytes:"bc" length:2]]);
}

static void bridging(void) {
    NSArray *a = @[ @"x", @"y" ];
    CFArrayRef ca = (__bridge CFArrayRef)a;
    printf("CFArrayGetCount %ld\n", (long)CFArrayGetCount(ca));
    CFMutableArrayRef cm = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(cm, CFSTR("from CF"));
    NSMutableArray *nm = (__bridge_transfer NSMutableArray *)cm;
    [nm addObject:@"from ObjC"];
    put([nm componentsJoinedByString:@" + "]);
    CFStringRef cs = CFStringCreateWithCString(NULL, "bridged", kCFStringEncodingUTF8);
    NSString *ns = (__bridge_transfer NSString *)cs;
    printf("%s length %lu class ok %d\n", ns.UTF8String, (unsigned long)ns.length, [ns isKindOfClass:[NSString class]]);
    NSString *made = [NSString stringWithFormat:@"%d apples", 3];
    printf("CFStringGetLength %ld\n", (long)CFStringGetLength((__bridge CFStringRef)made));
    Pet *p = [Pet named:@"Rex" legs:4];
    CFArrayRef pets = (__bridge_retained CFArrayRef) @[ p ];
    CFStringRef desc = CFCopyDescription(CFArrayGetValueAtIndex(pets, 0));
    printf("CFCopyDescription %s\n", ((__bridge NSString *)desc).UTF8String);
    CFRelease(desc);
    CFRelease(pets);
    NSDictionary *cfd = (__bridge_transfer NSDictionary *)CFDictionaryCreate(
        NULL, (const void *[]){CFSTR("k")}, (const void *[]){CFSTR("v")}, 1, &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks);
    printf("CF dictionary through ObjC: %s\n", [cfd[@"k"] UTF8String]);
}

static void pets(void) {
    NSArray *zoo = @[ [Pet named:@"Spider" legs:8], [Pet named:@"Ant" legs:6], [Pet named:@"Bee" legs:6] ];
    for (Pet *p in [zoo sortedArrayUsingSelector:@selector(compareLegs:)]) put(p.description);
    put([NSString stringWithFormat:@"%@", zoo[0]]);
    NSMutableDictionary *byName = [NSMutableDictionary dictionary];
    for (Pet *p in zoo) byName[p.name] = p;
    printf("by name %d\n", [byName[@"Bee"] legs]);
}

int main(void) {
    @autoreleasepool {
        strings();
        numbers();
        arrays();
        dictionaries();
        data();
        bridging();
        pets();
    }
    printf("live pets: %ld\n", live);
    return 0;
}
