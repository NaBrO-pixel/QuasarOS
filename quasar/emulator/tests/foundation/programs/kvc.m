/* Key-value coding (docs/FOUNDATION.md F6a): the documented search order
 * method by method, ivars, scalars and structures, key paths, collections
 * and their operators, undefined keys. Written for Quasar's tests. */
#import <Foundation/Foundation.h>
#include <stdio.h>

static void expect_raise(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}
static const char *d(id o) { return o ? [o description].UTF8String : "(nil)"; }

/* Each class answers "x" a different way, to show which one is used. */
@interface ByGet : NSObject @end
@implementation ByGet
- (NSString *)getX { return @"getX"; }
- (NSString *)x { return @"x"; }
@end
@interface ByPlain : NSObject @end
@implementation ByPlain
- (NSString *)x { return @"x"; }
- (NSString *)isX { return @"isX"; }
@end
@interface ByIs : NSObject @end
@implementation ByIs
- (NSString *)isX { return @"isX"; }
- (NSString *)_x { return @"_x"; }
@end
@interface ByUnderscore : NSObject @end
@implementation ByUnderscore
- (NSString *)_x { return @"_x"; }
@end
@interface ByIvars : NSObject {
@public
    NSString *_x;
    NSString *_isX;
    NSString *x;
    NSString *isX;
    NSString *_isY;
    NSString *y;
}
@end
@implementation ByIvars @end
@interface Closed : NSObject {
@public
    NSString *_x;
}
@end
@implementation Closed
+ (BOOL)accessInstanceVariablesDirectly { return NO; }
@end
@interface Indexed : NSObject @end
@implementation Indexed
- (NSUInteger)countOfItems { return 3; }
- (id)objectInItemsAtIndex:(NSUInteger)i { return @(i * 10); }
@end

typedef struct { double a; double b; } Pair;
@interface Person : NSObject {
    int _age;
    double _height;
    BOOL _member;
    NSRange _range;
}
@property (copy) NSString *name;
@property (strong) Person *friend;
@property (nonatomic) long score;
@property float ratio;
@property Pair pair;
@property (strong) NSArray *tags;
@property int setterCalls;
@end
@implementation Person
- (void)setScore:(long)s { _score = s; self.setterCalls++; }
- (id)valueForUndefinedKey:(NSString *)key {
    if ([key isEqual:@"magic"]) return @"undefined handled";
    return [super valueForUndefinedKey:key];
}
@end
@interface NilSafe : NSObject
@property int n;
@end
@implementation NilSafe
- (void)setNilValueForKey:(NSString *)key { self.n = -1; }
@end

static Person *person(NSString *name, long score, double height) {
    Person *p = [Person new];
    p.name = name;
    p.score = score;
    [p setValue:@(height) forKey:@"height"];
    return p;
}

int main(void) {
    @autoreleasepool {
        /* The getter search order. */
        printf("get<Key> first: %s\n", d([[ByGet new] valueForKey:@"x"]));
        printf("<key> next: %s\n", d([[ByPlain new] valueForKey:@"x"]));
        printf("is<Key> next: %s\n", d([[ByIs new] valueForKey:@"x"]));
        printf("_<key> last: %s\n", d([[ByUnderscore new] valueForKey:@"x"]));
        printf("countOf/objectIn: %s\n", d([[[Indexed new] valueForKey:@"items"] componentsJoinedByString:@","]));

        /* Instance variables: _<key>, _is<Key>, <key>, is<Key>. */
        ByIvars *iv = [ByIvars new];
        iv->_x = @"_x"; iv->_isX = @"_isX"; iv->x = @"x"; iv->isX = @"isX";
        iv->_isY = @"_isY"; iv->y = @"y";
        printf("ivars: %s, then %s\n", d([iv valueForKey:@"x"]), d([iv valueForKey:@"y"]));
        [iv setValue:@"set" forKey:@"x"];
        printf("ivar set: _x %s, x %s\n", d(iv->_x), d(iv->x));
        @autoreleasepool {
            [iv setValue:[NSMutableString stringWithFormat:@"%d-made", 42] forKey:@"y"];
        }
        printf("ivar keeps what it was given: %s\n", d(iv->_isY));
        Closed *closed = [Closed new];
        closed->_x = @"hidden";
        expect_raise("ivars closed", ^{ [closed valueForKey:@"x"]; });

        /* Scalars and structures, boxed and unboxed. */
        Person *p = person(@"Ann", 7, 1.62);
        [p setValue:@41 forKey:@"age"];
        [p setValue:@YES forKey:@"member"];
        [p setValue:[NSValue valueWithRange:NSMakeRange(3, 4)] forKey:@"range"];
        [p setValue:@0.25 forKey:@"ratio"];
        Pair pr = {1.5, 2.5};
        p.pair = pr;
        printf("name %s, age %s, height %s, member %s, score %s, ratio %s\n", d([p valueForKey:@"name"]), d([p valueForKey:@"age"]),
               d([p valueForKey:@"height"]), d([p valueForKey:@"member"]), d([p valueForKey:@"score"]), d([p valueForKey:@"ratio"]));
        NSRange r = [[p valueForKey:@"range"] rangeValue];
        printf("range %lu,%lu; age is a number %d\n", (unsigned long)r.location, (unsigned long)r.length, [[p valueForKey:@"age"] isKindOfClass:[NSNumber class]]);
        Pair back;
        [[p valueForKey:@"pair"] getValue:&back];
        printf("structure: %.1f %.1f\n", back.a, back.b);
        [p setValue:@"12" forKey:@"score"];
        printf("setter used: score %ld, calls %d\n", p.score, p.setterCalls);
        expect_raise("nil for a scalar", ^{ [p setValue:nil forKey:@"age"]; });
        NilSafe *ns = [NilSafe new];
        [ns setValue:nil forKey:@"n"];
        printf("setNilValueForKey: overridden: %d\n", ns.n);
        [p setValue:nil forKey:@"name"];
        printf("nil for an object: %s\n", d(p.name));

        /* Undefined keys. */
        expect_raise("undefined key", ^{ [p valueForKey:@"nothing"]; });
        expect_raise("set an undefined key", ^{ [p setValue:@1 forKey:@"nothing"]; });
        printf("valueForUndefinedKey: overridden: %s\n", d([p valueForKey:@"magic"]));
        @try {
            [p valueForKey:@"nothing"];
        } @catch (NSException *e) {
            printf("reason names the key: %d\n", [e.reason hasSuffix:@"not key value coding-compliant for the key nothing."]);
        }

        /* Key paths. */
        p.name = @"Ann";
        Person *q = person(@"Bob", 3, 1.80);
        p.friend = q;
        q.friend = person(@"Cy", 5, 1.70);
        printf("key path: %s, %s\n", d([p valueForKeyPath:@"friend.name"]), d([p valueForKeyPath:@"friend.friend.score"]));
        [p setValue:@"Bobby" forKeyPath:@"friend.name"];
        printf("set by key path: %s; through nil: %s\n", d(q.name), d([q valueForKeyPath:@"friend.friend.name"]));

        /* Dictionaries. */
        NSMutableDictionary *dict = [@{@"a": @1, @"count": @"key"} mutableCopy];
        printf("dictionary: %s, %s, @count %s\n", d([dict valueForKey:@"a"]), d([dict valueForKey:@"count"]), d([dict valueForKey:@"@count"]));
        [dict setValue:@2 forKey:@"b"];
        [dict setValue:nil forKey:@"a"];
        printf("dictionary set and removed: %s %s\n", d(dict[@"b"]), d(dict[@"a"]));
        printf("dictionary key path: %s\n", d([@{@"p": p} valueForKeyPath:@"p.friend.name"]));
        NSDictionary *vals = [p dictionaryWithValuesForKeys:@[@"name", @"score", @"tags"]];
        printf("dictionaryWithValuesForKeys: %s %s, nil as NSNull %d\n", d(vals[@"name"]), d(vals[@"score"]), vals[@"tags"] == [NSNull null]);
        [q setValuesForKeysWithDictionary:@{@"name": @"Bo", @"score": @9, @"tags": [NSNull null]}];
        printf("setValuesForKeysWithDictionary: %s %ld %s\n", d(q.name), q.score, d(q.tags));

        /* Collections and their operators. */
        NSArray *people = @[person(@"Dee", 4, 1.5), person(@"Eve", 10, 1.7), person(@"Fay", 4, 1.6)];
        printf("array of names: %s\n", d([[people valueForKey:@"name"] componentsJoinedByString:@","]));
        NSArray *withNil = [@[people[0], [Person new]] valueForKey:@"name"];
        printf("nil values as NSNull: %lu, last is NSNull %d\n", (unsigned long)withNil.count, withNil.lastObject == [NSNull null]);
        printf("@count %s, @sum %s, @avg %s, @max %s, @min %s\n", d([people valueForKeyPath:@"@count"]), d([people valueForKeyPath:@"@sum.score"]),
               d([people valueForKeyPath:@"@avg.score"]), d([people valueForKeyPath:@"@max.name"]), d([people valueForKeyPath:@"@min.score"]));
        printf("@distinctUnionOfObjects: %s; @unionOfObjects: %lu\n", d([[people valueForKeyPath:@"@distinctUnionOfObjects.score"] componentsJoinedByString:@","]),
               (unsigned long)[[people valueForKeyPath:@"@unionOfObjects.score"] count]);
        NSArray *nested = @[people, @[person(@"Gil", 4, 1.9)]];
        printf("@unionOfArrays: %lu, @distinctUnionOfArrays: %s\n", (unsigned long)[[nested valueForKeyPath:@"@unionOfArrays.name"] count],
               d([[nested valueForKeyPath:@"@distinctUnionOfArrays.score"] componentsJoinedByString:@","]));
        NSSet *s = [NSSet setWithArray:people];
        NSSet *scores = [s valueForKey:@"score"];
        printf("set of values: a set %d, %lu distinct; @sum on a set %s\n", [scores isKindOfClass:[NSSet class]], (unsigned long)scores.count, d([s valueForKeyPath:@"@sum.score"]));
        printf("key path through an array: %s\n", d([[people valueForKeyPath:@"name.length"] componentsJoinedByString:@","]));
        [people setValue:@1 forKey:@"score"];
        printf("set on each: %s\n", d([people valueForKeyPath:@"@sum.score"]));
        printf("@avg of none: %s\n", d([@[] valueForKeyPath:@"@avg.score"]));
        expect_raise("unknown operator", ^{ [people valueForKeyPath:@"@median.score"]; });
        expect_raise("operator without a key", ^{ [people valueForKeyPath:@"@sum"]; });

        /* Sort descriptors take key paths. */
        NSArray *byFriend = [@[p, q] sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"name.length" ascending:NO]]];
        printf("sorted by a key path: %s\n", d([[byFriend valueForKey:@"name"] componentsJoinedByString:@","]));

        expect_raise("nil key", ^{ [p valueForKey:(NSString *)nil]; });
    }
    return 0;
}
