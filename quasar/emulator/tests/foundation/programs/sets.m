/* Foundation's sets (docs/FOUNDATION.md F1), built with -fobjc-arc and
 * -fobjc-exceptions: NSSet, NSMutableSet and NSCountedSet, toll-free
 * bridged with CFSet (and, in Quasar, CFBag); NSOrderedSet and
 * NSMutableOrderedSet; NSIndexSet and NSMutableIndexSet, and NSArray's
 * index-set methods. The errors each set raises are caught and printed
 * (negative tests). Output never depends on a set's element order, which
 * Apple does not document: elements are sorted before printing. Objects
 * of a guest class count themselves: the count must return to 0. */
#include <stdio.h>
#include <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>

static long live;

@interface Tag : NSObject
@property (nonatomic, copy) NSString *name;
+ (instancetype)named:(NSString *)name;
@end
@implementation Tag
+ (instancetype)named:(NSString *)name {
    Tag *t = [self new];
    t.name = name;
    live++;
    return t;
}
- (void)dealloc { live--; }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[Tag class]] && [self.name isEqualToString:((Tag *)other).name]; }
- (NSUInteger)hash { return self.name.hash; }
- (void)shout { printf("tag %s\n", self.name.UTF8String); }
- (NSComparisonResult)compare:(Tag *)other { return [self.name compare:other.name]; }
@end

static void put(NSString *s) { printf("%s\n", s.UTF8String); }
static NSString *sorted(id collection) {
    NSArray *a = [collection isKindOfClass:[NSArray class]] ? collection : [collection allObjects];
    return [[a sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}
static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

static void sets(void) {
    NSSet *s = [NSSet setWithObjects:@"b", @"a", @"c", @"a", nil];
    printf("count %lu contains a %d z %d member %s\n", (unsigned long)s.count, [s containsObject:@"a"],
           [s containsObject:@"z"], [[s member:@"c"] UTF8String]);
    put(sorted(s));
    NSSet *t = [NSSet setWithArray:@[ @"a", @"b" ]];
    printf("subset %d %d intersects %d equal %d %d\n", [t isSubsetOfSet:s], [s isSubsetOfSet:t], [t intersectsSet:s],
           [s isEqualToSet:[NSSet setWithSet:s]], [s isEqual:t]);
    put(sorted([t setByAddingObject:@"q"]));
    put(sorted([t setByAddingObjectsFromArray:@[ @"x", @"a" ]]));
    long sum = 0;
    for (NSString *x in s) sum += (long)[x characterAtIndex:0];
    printf("for-in sum %ld\n", sum);
    __block int seen = 0;
    [s enumerateObjectsUsingBlock:^(id obj, BOOL *stop) {
        seen++;
        if (seen == 2) *stop = YES;
    }];
    printf("block stopped after %d\n", seen);
    NSSet *big = [s objectsPassingTest:^BOOL(NSString *obj, BOOL *stop) { return [obj compare:@"a"] == NSOrderedDescending; }];
    put(sorted(big));
    printf("one %s\n", [[NSSet setWithObject:@"only"] description].UTF8String);
    printf("empty %lu any nil %d\n", (unsigned long)[NSSet set].count, [NSSet set].anyObject == nil);
    printf("classes %d %d\n", [s isKindOfClass:[NSSet class]], [s isKindOfClass:[NSArray class]]);

    NSMutableSet *m = [s mutableCopy];
    [m addObject:@"d"];
    [m removeObject:@"a"];
    [m removeObject:@"not there"];
    put(sorted(m));
    [m unionSet:[NSSet setWithObjects:@"e", @"b", nil]];
    [m minusSet:[NSSet setWithObject:@"c"]];
    put(sorted(m));
    [m intersectSet:[NSSet setWithObjects:@"b", @"e", @"zz", nil]];
    put(sorted(m));
    [m setSet:t];
    put(sorted(m));
    [m addObjectsFromArray:@[ @"y", @"y" ]];
    printf("after array %lu\n", (unsigned long)m.count);
    NSSet *frozen = [m copy];
    [m removeAllObjects];
    printf("frozen %lu emptied %lu\n", (unsigned long)frozen.count, (unsigned long)m.count);

    NSMutableSet *tags = [NSMutableSet setWithCapacity:4];
    [tags addObject:[Tag named:@"red"]];
    [tags addObject:[Tag named:@"red"]];
    [tags addObject:[Tag named:@"blue"]];
    printf("tags %lu contains red %d\n", (unsigned long)tags.count, [tags containsObject:[Tag named:@"red"]]);
    NSArray *ordered = [tags.allObjects sortedArrayUsingSelector:@selector(compare:)];
    for (Tag *x in ordered) [x shout];
    [tags makeObjectsPerformSelector:@selector(description)];
}

static void counted(void) {
    NSCountedSet *c = [[NSCountedSet alloc] initWithArray:@[ @"x", @"y", @"x", @"x" ]];
    printf("counted %lu x %lu y %lu z %lu\n", (unsigned long)c.count, (unsigned long)[c countForObject:@"x"],
           (unsigned long)[c countForObject:@"y"], (unsigned long)[c countForObject:@"z"]);
    [c addObject:@"y"];
    [c removeObject:@"x"];
    printf("then x %lu y %lu\n", (unsigned long)[c countForObject:@"x"], (unsigned long)[c countForObject:@"y"]);
    printf("is counted %d mutable set %d\n", [c isKindOfClass:[NSCountedSet class]], [c isKindOfClass:[NSMutableSet class]]);
}

static void bridging(void) {
    NSSet *s = [NSSet setWithObjects:@"p", @"q", nil];
    CFSetRef cs = (__bridge CFSetRef)s;
    printf("CFSetGetCount %ld contains %d\n", (long)CFSetGetCount(cs), CFSetContainsValue(cs, CFSTR("q")));
    CFMutableSetRef cm = CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks);
    CFSetAddValue(cm, CFSTR("from CF"));
    CFSetAddValue(cm, CFSTR("from CF"));
    NSMutableSet *nm = (__bridge_transfer NSMutableSet *)cm;
    [nm addObject:@"from ObjC"];
    printf("bridged %lu %s\n", (unsigned long)nm.count, sorted(nm).UTF8String);
    printf("type ids %d\n", CFGetTypeID((__bridge CFTypeRef)s) == CFSetGetTypeID());
    const void *vals[] = {CFSTR("k"), CFSTR("k"), CFSTR("j")};
    CFBagRef bag = CFBagCreate(NULL, vals, 3, &kCFTypeBagCallBacks);
    NSCountedSet *nb = (__bridge NSCountedSet *)bag;
    printf("bag %ld k %ld counted k %lu\n", (long)CFBagGetCount(bag), (long)CFBagGetCountOfValue(bag, CFSTR("k")),
           (unsigned long)[nb countForObject:@"k"]);
    CFRelease(bag);
}

static void ordered(void) {
    NSOrderedSet *o = [NSOrderedSet orderedSetWithArray:@[ @"c", @"a", @"c", @"b" ]];
    printf("ordered %lu: %s\n", (unsigned long)o.count, [o.array componentsJoinedByString:@" "].UTF8String);
    printf("first %s last %s [1] %s index b %lu z %d\n", [o.firstObject UTF8String], [o.lastObject UTF8String],
           [o[1] UTF8String], (unsigned long)[o indexOfObject:@"b"], [o indexOfObject:@"z"] == NSNotFound);
    for (NSString *x in o) printf("for-in %s\n", x.UTF8String);
    NSEnumerator *e = [o reverseObjectEnumerator];
    id x;
    while ((x = [e nextObject])) printf("reverse %s\n", [x UTF8String]);
    put(sorted(o.set));
    put(o.description);
    NSMutableOrderedSet *m = [o mutableCopy];
    [m addObject:@"a"];
    [m addObject:@"d"];
    [m insertObject:@"z" atIndex:0];
    [m insertObject:@"c" atIndex:0];
    [m removeObject:@"a"];
    put([m.array componentsJoinedByString:@" "]);
    [m replaceObjectAtIndex:1 withObject:@"y"];
    [m replaceObjectAtIndex:0 withObject:@"d"];
    m[4] = @"tail";
    [m exchangeObjectAtIndex:0 withObjectAtIndex:1];
    put([m.array componentsJoinedByString:@" "]);
    [m removeObjectAtIndex:0];
    [m addObjectsFromArray:@[ @"y", @"w" ]];
    put([m.array componentsJoinedByString:@" "]);
    __block NSUInteger last = 99;
    [m enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) { last = idx; }];
    printf("last index %lu equal %d %d\n", (unsigned long)last, [o isEqualToOrderedSet:[o copy]], [o isEqual:m]);
    [m removeAllObjects];
    printf("emptied %lu\n", (unsigned long)m.count);
    NSMutableOrderedSet *tags = [NSMutableOrderedSet orderedSetWithCapacity:2];
    [tags addObject:[Tag named:@"one"]];
    [tags addObject:[Tag named:@"one"]];
    printf("tags %lu\n", (unsigned long)tags.count);
}

static void describe(NSIndexSet *s) {
    NSMutableString *t = [NSMutableString string];
    [s enumerateRangesUsingBlock:^(NSRange r, BOOL *stop) {
        if (r.length == 1) [t appendFormat:@" %lu", (unsigned long)r.location];
        else [t appendFormat:@" %lu-%lu", (unsigned long)r.location, (unsigned long)(r.location + r.length - 1)];
    }];
    printf("[%lu:%s]\n", (unsigned long)s.count, t.UTF8String);
}

static void indexes(void) {
    NSMutableIndexSet *s = [NSMutableIndexSet indexSet];
    [s addIndex:5];
    [s addIndex:3];
    [s addIndexesInRange:NSMakeRange(10, 3)];
    describe(s);
    [s addIndex:4];
    [s addIndexesInRange:NSMakeRange(6, 4)];
    describe(s);
    [s addIndexesInRange:NSMakeRange(20, 2)];
    [s removeIndex:7];
    [s removeIndexesInRange:NSMakeRange(11, 10)];
    describe(s);
    printf("first %lu last %lu >5 %lu >=7 %lu <3 %d <=7 %lu\n", (unsigned long)s.firstIndex, (unsigned long)s.lastIndex,
           (unsigned long)[s indexGreaterThanIndex:5], (unsigned long)[s indexGreaterThanOrEqualToIndex:7],
           [s indexLessThanIndex:3] == NSNotFound, (unsigned long)[s indexLessThanOrEqualToIndex:7]);
    printf("contains 4 %d 7 %d range 3-6 %d 5-8 %d intersects 7 %d count in 0-9 %lu\n", [s containsIndex:4],
           [s containsIndex:7], [s containsIndexesInRange:NSMakeRange(3, 4)], [s containsIndexesInRange:NSMakeRange(5, 4)],
           [s intersectsIndexesInRange:NSMakeRange(7, 1)], (unsigned long)[s countOfIndexesInRange:NSMakeRange(0, 10)]);
    NSIndexSet *copy = [s copy];
    printf("copy equal %d mutable %d\n", [copy isEqualToIndexSet:s], [copy isKindOfClass:[NSMutableIndexSet class]]);
    [s shiftIndexesStartingAtIndex:8 by:2];
    describe(s);
    [s shiftIndexesStartingAtIndex:6 by:-2];
    describe(s);
    NSIndexSet *other = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 4)];
    [s addIndexes:other];
    describe(s);
    [s removeIndexes:[NSIndexSet indexSetWithIndex:2]];
    describe(s);
    printf("contains other %d\n", [s containsIndexes:other]);
    __block NSUInteger n = 0;
    [s enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
        n += idx;
        if (idx >= 3) *stop = YES;
    }];
    printf("sum to 3 %lu\n", (unsigned long)n);
    [s removeAllIndexes];
    describe(s);
    describe([[NSIndexSet alloc] initWithIndex:9]);
    describe([[NSIndexSet alloc] initWithIndexSet:copy]);
    describe([NSIndexSet indexSet]);

    NSArray *a = @[ @"a", @"b", @"c", @"d", @"e" ];
    NSMutableIndexSet *pick = [NSMutableIndexSet indexSetWithIndex:4];
    [pick addIndexesInRange:NSMakeRange(0, 2)];
    put([[a objectsAtIndexes:pick] componentsJoinedByString:@" "]);
    NSIndexSet *vowels = [a indexesOfObjectsPassingTest:^BOOL(NSString *obj, NSUInteger idx, BOOL *stop) {
        return [obj isEqualToString:@"a"] || [obj isEqualToString:@"e"];
    }];
    describe(vowels);
    NSMutableArray *m = [a mutableCopy];
    [m removeObjectsAtIndexes:pick];
    put([m componentsJoinedByString:@" "]);
}

static void errors(void) {
    NSMutableSet *m = [NSMutableSet set];
    NSSet *frozen = [NSSet setWithObject:@"x"];
    raises("set add nil", ^{ [m addObject:(id _Nonnull)nil]; });
    raises("set immutable", ^{ [(NSMutableSet *)frozen addObject:@"y"]; });
    raises("set mutated while enumerating", ^{
        NSMutableSet *e = [NSMutableSet setWithObjects:@"1", @"2", nil];
        for (NSString *x in e) [e addObject:[x stringByAppendingString:@"!"]];
    });
    raises("set from nil element", ^{
        id objs[2] = {@"a", nil};
        (void)[NSSet setWithObjects:objs count:2];
    });
    raises("set with a non-collection", ^{ (void)[NSSet setWithArray:(NSArray *)@"text"]; });
    NSMutableOrderedSet *o = [NSMutableOrderedSet orderedSetWithObject:@"a"];
    raises("ordered index", ^{ (void)[o objectAtIndex:1]; });
    raises("ordered insert beyond", ^{ [o insertObject:@"b" atIndex:2]; });
    raises("ordered add nil", ^{ [o addObject:(id _Nonnull)nil]; });
    raises("ordered immutable", ^{ [(NSMutableOrderedSet *)[NSOrderedSet orderedSet] addObject:@"b"]; });
    raises("index NSNotFound", ^{ (void)[NSIndexSet indexSetWithIndex:NSNotFound]; });
    raises("index range overflows", ^{ [[NSMutableIndexSet indexSet] addIndexesInRange:NSMakeRange(NSNotFound - 1, 2)]; });
    raises("index immutable", ^{ [(NSMutableIndexSet *)[NSIndexSet indexSet] addIndex:1]; });
    raises("objectsAtIndexes beyond", ^{ (void)[@[ @1 ] objectsAtIndexes:[NSIndexSet indexSetWithIndex:1]]; });
    raises("removeObjectsAtIndexes beyond", ^{
        [[NSMutableArray arrayWithObject:@1] removeObjectsAtIndexes:[NSIndexSet indexSetWithIndex:3]];
    });
    printf("after errors %lu %lu\n", (unsigned long)m.count, (unsigned long)o.count);
}

int main(void) {
    @autoreleasepool {
        sets();
        counted();
        bridging();
        ordered();
        indexes();
        errors();
    }
    printf("live %ld\n", live);
    return 0;
}
