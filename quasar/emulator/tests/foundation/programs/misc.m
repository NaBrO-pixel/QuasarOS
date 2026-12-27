/* NSError, NSValue's structures, NSUUID and NSSortDescriptor
 * (docs/FOUNDATION.md F1), built with -fobjc-arc and -fobjc-exceptions:
 * errors made in Objective-C and in CF and read the other way, values
 * holding NSRange, NSPoint, NSSize, NSRect (returned through
 * objc_msgSend_stret), pointers and C structures, UUIDs parsed, written
 * and compared, and sorting by descriptors (stable, several keys,
 * comparators, descending, reversed, with keys on a class that answers
 * valueForKey: itself). Errors are caught and printed by name. */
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
static void put(NSString *s) { printf("%s\n", s.UTF8String); }

static void errors(void) {
    NSError *e = [NSError errorWithDomain:@"QuasarTest" code:42 userInfo:nil];
    printf("domain %s code %ld info %lu\n", e.domain.UTF8String, (long)e.code, (unsigned long)e.userInfo.count);
    put(e.localizedDescription);
    NSError *f = [[NSError alloc] initWithDomain:NSPOSIXErrorDomain code:2 userInfo:@{
        NSLocalizedDescriptionKey : @"No such file",
        NSLocalizedRecoverySuggestionErrorKey : @"Check the name.",
        NSFilePathErrorKey : @"/tmp/missing"
    }];
    printf("%s | %s | %s | reason nil %d\n", f.localizedDescription.UTF8String, f.localizedRecoverySuggestion.UTF8String,
           [f.userInfo[NSFilePathErrorKey] UTF8String], f.localizedFailureReason == nil);
    NSError *g = [NSError errorWithDomain:NSCocoaErrorDomain code:-1
                                 userInfo:@{NSLocalizedFailureReasonErrorKey : @"The disk is full.", NSUnderlyingErrorKey : f}];
    put(g.localizedDescription);
    printf("underlying %d\n", g.userInfo[NSUnderlyingErrorKey] == f);
    printf("constants %s %s %s\n", NSPOSIXErrorDomain.UTF8String, NSLocalizedDescriptionKey.UTF8String,
           NSUnderlyingErrorKey.UTF8String);
    printf("bridged keys %d %d\n", [(__bridge NSString *)kCFErrorLocalizedDescriptionKey isEqual:NSLocalizedDescriptionKey],
           (__bridge NSString *)kCFErrorDomainCocoa == NSCocoaErrorDomain);
    CFErrorRef cf = (__bridge CFErrorRef)f;
    printf("CF code %ld domain %s\n", (long)CFErrorGetCode(cf), [(__bridge NSString *)CFErrorGetDomain(cf) UTF8String]);
    CFErrorRef made = CFErrorCreate(NULL, kCFErrorDomainOSStatus, -43, NULL);
    NSError *n = (__bridge_transfer NSError *)made;
    printf("from CF: %s %ld kind %d\n", n.domain.UTF8String, (long)n.code, [n isKindOfClass:[NSError class]]);
    put(n.localizedDescription);
    printf("equal %d %d copy same %d\n", [e isEqual:[NSError errorWithDomain:@"QuasarTest" code:42 userInfo:nil]],
           [e isEqual:f], [e copy] == e);
    put(e.description);
}

typedef struct {
    int a;
    double b;
    char c;
} Mixed;

static void values(void) {
    NSValue *r = [NSValue valueWithRange:NSMakeRange(3, 4)];
    NSRange back = r.rangeValue;
    printf("range %lu %lu type %s\n", (unsigned long)back.location, (unsigned long)back.length, r.objCType);
    put(r.description);
    NSValue *p = [NSValue valueWithPoint:NSMakePoint(1.5, -2)];
    NSPoint pp = p.pointValue;
    printf("point %g %g\n", pp.x, pp.y);
    put(p.description);
    NSValue *s = [NSValue valueWithSize:NSMakeSize(640, 480)];
    printf("size %g %g\n", s.sizeValue.width, s.sizeValue.height);
    put(s.description);
    NSValue *rect = [NSValue valueWithRect:NSMakeRect(10, 20, 300.25, 400)];
    NSRect rr = rect.rectValue;
    printf("rect %g %g %g %g type %s\n", rr.origin.x, rr.origin.y, rr.size.width, rr.size.height, rect.objCType);
    put(rect.description);
    int target = 7;
    NSValue *ptr = [NSValue valueWithPointer:&target];
    printf("pointer %d\n", *(int *)ptr.pointerValue);
    NSObject *o = [NSObject new];
    NSValue *nr = [NSValue valueWithNonretainedObject:o];
    printf("nonretained %d\n", nr.nonretainedObjectValue == o);
    Mixed m = {1, 2.5, 'z'};
    NSValue *mv = [NSValue valueWithBytes:&m objCType:@encode(Mixed)];
    Mixed out;
    memset(&out, 0, sizeof out);
    [mv getValue:&out size:sizeof out];
    printf("struct %d %g %c type %s\n", out.a, out.b, out.c, mv.objCType);
    int ints[2] = {1, 2};
    put([NSValue valueWithBytes:ints objCType:"[2i]"].description);
    printf("equal %d %d %d %d\n", [r isEqualToValue:[NSValue valueWithRange:NSMakeRange(3, 4)]],
           [r isEqual:[NSValue valueWithRange:NSMakeRange(3, 5)]], [r isEqual:s],
           [[NSValue valueWithPoint:NSMakePoint(1, 2)] isEqual:[NSValue valueWithSize:NSMakeSize(1, 2)]]);
    NSMutableSet *set = [NSMutableSet set];
    [set addObject:[NSValue valueWithRange:NSMakeRange(1, 1)]];
    [set addObject:[NSValue valueWithRange:NSMakeRange(1, 1)]];
    printf("in a set %lu\n", (unsigned long)set.count);
}

static void uuids(void) {
    NSUUID *u = [[NSUUID alloc] initWithUUIDString:@"e621e1f8-c36c-495a-93fc-0c247a3e6e5f"];
    put(u.UUIDString);
    uuid_t b;
    [u getUUIDBytes:b];
    printf("bytes %02x %02x %02x\n", b[0], b[1], b[15]);
    NSUUID *same = [[NSUUID alloc] initWithUUIDBytes:b];
    printf("equal %d hash %d compare %ld\n", [u isEqual:same], u.hash == same.hash, (long)[u compare:same]);
    NSUUID *r1 = [NSUUID UUID], *r2 = [NSUUID new];
    printf("random differ %d length %lu version %c\n", ![r1 isEqual:r2], (unsigned long)r1.UUIDString.length,
           [r1.UUIDString characterAtIndex:14]);
    printf("bad %d %d %d\n", [[NSUUID alloc] initWithUUIDString:@"not a uuid"] == nil,
           [[NSUUID alloc] initWithUUIDString:@"E621E1F8C36C495A93FC0C247A3E6E5F"] == nil,
           [[NSUUID alloc] initWithUUIDString:(NSString *_Nonnull)nil] == nil);
    NSUUID *low = [[NSUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-000000000001"];
    printf("order %ld %ld\n", (long)[low compare:u], (long)[u compare:low]);
    CFUUIDRef cf = CFUUIDCreateFromString(NULL, (__bridge CFStringRef)u.UUIDString);
    CFStringRef cs = CFUUIDCreateString(NULL, cf);
    printf("CF round trip %d\n", [(__bridge NSString *)cs isEqualToString:u.UUIDString]);
    CFRelease(cs);
    CFRelease(cf);
}

@interface Person : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) int age;
+ (instancetype)name:(NSString *)n age:(int)a;
@end
@implementation Person
+ (instancetype)name:(NSString *)n age:(int)a {
    Person *p = [self new];
    p.name = n;
    p.age = a;
    return p;
}
/* Key-value coding is milestone F6; this class answers for itself. */
- (id)valueForKey:(NSString *)key {
    if ([key isEqualToString:@"name"]) return self.name;
    if ([key isEqualToString:@"age"]) return @(self.age);
    return nil;
}
@end

static NSString *names(NSArray *people) {
    NSMutableArray *n = [NSMutableArray array];
    for (Person *p in people) [n addObject:[NSString stringWithFormat:@"%@%d", p.name, p.age]];
    return [n componentsJoinedByString:@" "];
}

static void sorting(void) {
    NSArray *words = @[ @"pear", @"Fig", @"apple", @"fig", @"banana" ];
    NSSortDescriptor *plain = [NSSortDescriptor sortDescriptorWithKey:nil ascending:YES];
    put([[words sortedArrayUsingDescriptors:@[ plain ]] componentsJoinedByString:@" "]);
    NSSortDescriptor *ci = [NSSortDescriptor sortDescriptorWithKey:nil ascending:YES selector:@selector(caseInsensitiveCompare:)];
    put([[words sortedArrayUsingDescriptors:@[ ci ]] componentsJoinedByString:@" "]);
    NSSortDescriptor *len = [NSSortDescriptor sortDescriptorWithKey:nil ascending:NO comparator:^NSComparisonResult(NSString *a, NSString *b) {
        return a.length < b.length ? NSOrderedAscending : a.length > b.length ? NSOrderedDescending : NSOrderedSame;
    }];
    put([[words sortedArrayUsingDescriptors:@[ len ]] componentsJoinedByString:@" "]);
    put([[words sortedArrayUsingDescriptors:@[ len, plain ]] componentsJoinedByString:@" "]);
    put([[words sortedArrayUsingDescriptors:@[ len.reversedSortDescriptor ]] componentsJoinedByString:@" "]);
    printf("properties key nil %d ascending %d %d selector %s comparator %d\n", plain.key == nil, plain.ascending,
           len.ascending, sel_getName(ci.selector), len.comparator != nil);
    printf("compare %ld %ld\n", (long)[plain compareObject:@"a" toObject:@"b"], (long)[len compareObject:@"a" toObject:@"bb"]);
    put([[words sortedArrayUsingDescriptors:@[]] componentsJoinedByString:@" "]);

    NSArray *people = @[ [Person name:@"Ann" age:30], [Person name:@"Bob" age:25], [Person name:@"Cid" age:30],
                         [Person name:@"Al" age:25], [Person name:@"Bea" age:30] ];
    NSSortDescriptor *byAge = [[NSSortDescriptor alloc] initWithKey:@"age" ascending:YES];
    put(names([people sortedArrayUsingDescriptors:@[ byAge ]]));
    NSSortDescriptor *byName = [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:NO];
    put(names([people sortedArrayUsingDescriptors:@[ byAge, byName ]]));
    NSMutableArray *m = [people mutableCopy];
    [m sortUsingDescriptors:@[ byName ]];
    put(names(m));
    printf("key %s\n", byAge.key.UTF8String);
    NSSortDescriptor *again = [NSSortDescriptor sortDescriptorWithKey:@"age" ascending:YES];
    printf("descriptor equality: same %d, other direction %d, other key %d, other selector %d, equal hashes %d, arrays %d\n",
           [byAge isEqual:again], [byAge isEqual:byAge.reversedSortDescriptor], [byAge isEqual:byName],
           [byAge isEqual:[NSSortDescriptor sortDescriptorWithKey:@"age" ascending:YES selector:@selector(caseInsensitiveCompare:)]],
           byAge.hash == again.hash, [@[ byAge ] isEqualToArray:@[ again ]]);
}

static void failures(void) {
    raises("error nil domain", ^{ (void)[NSError errorWithDomain:(NSString *_Nonnull)nil code:1 userInfo:nil]; });
    raises("error user info not a dictionary", ^{ (void)[NSError errorWithDomain:@"D" code:1 userInfo:(NSDictionary *)@[]]; });
    raises("value of an unknown type", ^{
        int x = 1;
        (void)[NSValue valueWithBytes:&x objCType:"{broken"];
    });
    raises("value getValue:size: too small", ^{
        int x = 0;
        [[NSValue valueWithRange:NSMakeRange(1, 2)] getValue:&x size:sizeof x];
    });
    raises("sort with a non-descriptor", ^{ (void)[@[ @1, @2 ] sortedArrayUsingDescriptors:@[ @"x" ]]; });
    raises("sort an immutable array", ^{ [(NSMutableArray *)@[ @2, @1 ] sortUsingDescriptors:@[]]; });
    raises("sort by an undefined key", ^{
        (void)[@[ [NSObject new], [NSObject new] ] sortedArrayUsingDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:@"x" ascending:YES] ]];
    });
    raises("comparator nil", ^{ (void)[NSSortDescriptor sortDescriptorWithKey:nil ascending:YES comparator:(NSComparator _Nonnull)nil]; });
    raises("uuid compare with a string", ^{ (void)[[NSUUID UUID] compare:(NSUUID *)@"x"]; });
}

int main(void) {
    @autoreleasepool {
        errors();
        values();
        uuids();
        sorting();
        failures();
    }
    printf("done\n");
    return 0;
}
