/* NSPredicate from format strings (docs/FOUNDATION.md F6c): parsing the
 * documented forms, evaluation of each operator and option, modifiers,
 * arguments, substitution variables, the predicate classes and
 * NSExpression, filtering arrays and sets, and the refusals. Written for
 * Quasar's tests. */
#import <Foundation/Foundation.h>
#include <stdio.h>

@interface Item : NSObject
@property (copy) NSString *name;
@property int price;
@property double weight;
@property (strong) NSArray *tags;
@property (strong) Item *maker;
@end
@implementation Item
+ (instancetype)name:(NSString *)n price:(int)p tags:(NSArray *)t {
    Item *i = [Item new];
    i.name = n;
    i.price = p;
    i.weight = p / 4.0;
    i.tags = t;
    return i;
}
- (NSString *)description { return self.name; }
@end

static int check(NSString *fmt, id obj) {
    return [[NSPredicate predicateWithFormat:fmt] evaluateWithObject:obj];
}
static void expect_raise(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}
static const char *names(id coll) {
    NSMutableArray *n = [NSMutableArray array];
    for (Item *i in coll) [n addObject:i.name];
    if ([coll isKindOfClass:[NSSet class]]) [n sortUsingSelector:@selector(compare:)];
    return [n componentsJoinedByString:@","].UTF8String;
}

int main(void) {
    @autoreleasepool {
        Item *maker = [Item name:@"Acme" price:0 tags:@[]];
        Item *a = [Item name:@"Apple" price:30 tags:@[@"fruit", @"red"]];
        Item *b = [Item name:@"banana" price:12 tags:@[@"fruit", @"yellow"]];
        Item *c = [Item name:@"Café" price:55 tags:@[@"drink"]];
        Item *d = [Item name:@"Durian" price:80 tags:@[]];
        a.maker = maker;
        NSArray *items = @[a, b, c, d];
        NSPredicate *p0;

        /* Comparisons. */
        printf("== %d %d, = %d, != %d, <> %d\n", check(@"price == 30", a), check(@"price == 31", a), check(@"price = 30", a), check(@"price != 30", a), check(@"price <> 31", a));
        printf("< %d, <= %d %d, =< %d, > %d, >= %d, => %d\n", check(@"price < 31", a), check(@"price <= 30", a), check(@"price <= 29", a), check(@"price =< 30", a), check(@"price > 29", a), check(@"price >= 31", a), check(@"price => 30", a));
        printf("double: %d %d\n", check(@"weight == 7.5", a), check(@"weight > 7.49", a));
        printf("strings: %d %d %d\n", check(@"name == 'Apple'", a), check(@"name == \"apple\"", a), check(@"name < 'B'", a));
        printf("[c]: %d %d\n", check(@"name ==[c] 'APPLE'", a), check(@"name <[c] 'BANANA'", a));
        printf("[d]: %d %d, [cd]: %d\n", check(@"name ==[d] 'Cafe'", c), check(@"name == 'Cafe'", c), check(@"name ==[cd] 'CAFE'", c));
        printf("BEGINSWITH %d %d %d, ENDSWITH %d %d %d\n", check(@"name BEGINSWITH 'Ap'", a), check(@"name BEGINSWITH 'ap'", a), check(@"name BEGINSWITH[c] 'ap'", a), check(@"name ENDSWITH 'le'", a), check(@"name ENDSWITH[cd] 'FE'", c), check(@"name ENDSWITH 'pp'", a));
        printf("CONTAINS %d %d, on a collection %d %d\n", check(@"name CONTAINS 'pl'", a), check(@"name CONTAINS[c] 'PL'", a), check(@"tags CONTAINS 'red'", a), check(@"tags CONTAINS 'blue'", a));
        printf("LIKE %d %d %d %d %d, a prefix only %d\n", check(@"name LIKE 'A*e'", a), check(@"name LIKE 'A?ple'", a), check(@"name LIKE 'A?le'", a), check(@"name LIKE[c] '*APP*'", a), check(@"name LIKE '\\\\*'", [Item name:@"*" price:0 tags:nil]), check(@"name LIKE 'App'", a));
        p0 = [NSPredicate predicateWithFormat:@"price BETWEEN %@", @[@10, @40]];
        printf("BETWEEN an argument: %d %d\n", [p0 evaluateWithObject:a], [p0 evaluateWithObject:d]);
        printf("MATCHES %d %d %d %d, [c] %d, [d] %d, not partial %d\n", check(@"name MATCHES 'A.*'", a), check(@"name MATCHES 'a.*'", a), check(@"name MATCHES '[A-Z][a-z]+'", a), check(@"name MATCHES 'pp'", a), check(@"name MATCHES[c] 'apple'", a), check(@"name MATCHES[d] 'Cafe'", c), check(@"name MATCHES 'App'", a));
        printf("IN %d %d, in a string %d, BETWEEN %d %d %d\n", check(@"price IN {10, 30, 50}", a), check(@"price IN {10, 50}", a), check(@"'pp' IN name", a), check(@"price BETWEEN {30, 40}", a), check(@"price BETWEEN {31, 40}", a), check(@"price BETWEEN {0, 30}", a));
        printf("key paths: %d %d %d\n", check(@"maker.name == 'Acme'", a), check(@"maker.name == 'Acme'", b), check(@"tags.@count == 2", a));
        printf("SELF: %d %d, nil: %d %d %d\n", check(@"SELF == 'x'", @"x"), check(@"SELF BEGINSWITH 'x'", @"yx"), check(@"maker == nil", b), check(@"maker == NULL", a), check(@"maker.name < 'B'", b));
        printf("ordering with nil: %d %d %d %d\n", check(@"price < nil", a), check(@"nil < price", a), check(@"price >= nil", a), check(@"nil <= nil", a));
        printf("booleans: %d %d %d %d\n", check(@"TRUEPREDICATE", nil), check(@"FALSEPREDICATE", nil), check(@"SELF == YES", @YES), check(@"SELF == FALSE", @NO));
        printf("numbers: %d %d %d %d\n", check(@"SELF == 0x1F", @31), check(@"SELF == -2", @(-2)), check(@"SELF == 1e3", @1000), check(@"SELF == 2.5", @2.5));
        printf("arithmetic: %d %d %d %d\n", check(@"price + 10 == 40", a), check(@"price * 2 - 1 == 59", a), check(@"price / 4 == 7.5", a), check(@"(price + 2) * 2 == 64", a));

        /* Compound predicates. */
        printf("AND %d %d, && %d, OR %d %d, || %d\n", check(@"price > 10 AND price < 40", a), check(@"price > 10 AND price < 20", a), check(@"price > 10 && name == 'Apple'", a), check(@"price < 10 OR name == 'Apple'", a), check(@"price < 10 OR name == 'x'", a), check(@"price < 10 || price > 20", a));
        printf("NOT %d, ! %d, precedence %d %d, parentheses %d\n", check(@"NOT price == 30", a), check(@"!(price == 31)", a), check(@"price == 1 OR price == 30 AND name == 'Apple'", a), check(@"price == 30 OR price == 1 AND name == 'x'", a), check(@"(price == 1 OR price == 30) AND name == 'x'", a));
        printf("keywords in any case: %d\n", check(@"name beginswith[c] 'a' and not (price between {0, 10})", a));

        /* Modifiers. */
        printf("ANY %d %d, SOME %d, ALL %d %d, NONE %d %d\n", check(@"ANY tags == 'red'", a), check(@"ANY tags == 'blue'", a), check(@"SOME tags BEGINSWITH 'fr'", b), check(@"ALL tags LIKE '*r*'", b), check(@"ALL tags LIKE '*r*'", a), check(@"NONE tags == 'red'", b), check(@"NONE tags == 'red'", a));
        printf("on an empty collection: ANY %d, ALL %d\n", check(@"ANY tags == 'x'", d), check(@"ALL tags == 'x'", d));

        /* Arguments. */
        NSPredicate *p = [NSPredicate predicateWithFormat:@"%K == %@ AND price > %d AND weight < %f", @"name", @"Apple", 20, 10.0];
        printf("arguments: %d %d; %s\n", [p evaluateWithObject:a], [p evaluateWithObject:b], p.predicateFormat.UTF8String);
        p = [NSPredicate predicateWithFormat:@"price > %ld AND price < %lld AND SELF != %@", 10L, 100LL, nil];
        printf("long arguments, nil argument: %d\n", [p evaluateWithObject:a]);
        p = [NSPredicate predicateWithFormat:@"SELF == %d OR SELF == %u", -5, 4000000000u];
        printf("negative and unsigned: %s\n", p.predicateFormat.UTF8String);
        p = [NSPredicate predicateWithFormat:@"%K IN %@" argumentArray:@[@"name", @[@"Apple", @"Durian"]]];
        printf("argument array: %s\n", names([items filteredArrayUsingPredicate:p]));

        /* Variables. */
        NSPredicate *t = [NSPredicate predicateWithFormat:@"price > $low AND price < $high"];
        NSDictionary *v = @{@"low": @20, @"high": @60};
        printf("bindings: %d %d\n", [t evaluateWithObject:a substitutionVariables:v], [t evaluateWithObject:d substitutionVariables:v]);
        NSPredicate *s = [t predicateWithSubstitutionVariables:v];
        printf("substituted: %s; template kept: %s\n", s.predicateFormat.UTF8String, t.predicateFormat.UTF8String);
        printf("partly substituted: %s\n", [t predicateWithSubstitutionVariables:@{@"low": @1}].predicateFormat.UTF8String);
        printf("filtered by it: %s\n", names([items filteredArrayUsingPredicate:s]));

        /* Formats written back. */
        const char *forms[] = {
            "name BEGINSWITH[cd] 'a' AND (price < 10 OR price > 50)",
            "NOT name == nil",
            "ANY tags IN {'a', \"b\"}",
            "ALL tags.length > 1",
            "SELF == $x",
            "price BETWEEN {1, 2}",
            "weight < 2.5 OR TRUEPREDICATE",
            "a == 1 AND b == 2 AND (c == 3 OR NOT d == 4)",
            "name == 'a\"b\\\\c'",
        };
        for (unsigned i = 0; i < sizeof forms / sizeof forms[0]; i++) {
            NSPredicate *f = [NSPredicate predicateWithFormat:@(forms[i])];
            NSPredicate *again = [NSPredicate predicateWithFormat:f.predicateFormat];
            printf("format: %s -> %s (%s)\n", forms[i], f.predicateFormat.UTF8String, [again isEqual:f] ? "reparses equal" : "reparses different");
        }

        /* The classes. */
        NSPredicate *cmp = [NSPredicate predicateWithFormat:@"ANY tags CONTAINS[cd] 'x'"];
        NSComparisonPredicate *cp = (NSComparisonPredicate *)cmp;
        printf("comparison: %d, op %lu, modifier %lu, options %lu, left %s, right %s\n", [cmp isKindOfClass:[NSComparisonPredicate class]], (unsigned long)cp.predicateOperatorType, (unsigned long)cp.comparisonPredicateModifier, (unsigned long)cp.options, cp.leftExpression.keyPath.UTF8String, [cp.rightExpression.constantValue UTF8String]);
        NSCompoundPredicate *cmpd = (NSCompoundPredicate *)[NSPredicate predicateWithFormat:@"a == 1 OR b == 2"];
        printf("compound: %d, type %lu, %lu subpredicates\n", [cmpd isKindOfClass:[NSCompoundPredicate class]], (unsigned long)cmpd.compoundPredicateType, (unsigned long)cmpd.subpredicates.count);
        NSPredicate *built = [NSComparisonPredicate predicateWithLeftExpression:[NSExpression expressionForKeyPath:@"name"] rightExpression:[NSExpression expressionForConstantValue:@"ban"] modifier:NSDirectPredicateModifier type:NSBeginsWithPredicateOperatorType options:NSCaseInsensitivePredicateOption];
        NSPredicate *both = [NSCompoundPredicate andPredicateWithSubpredicates:@[built, [NSPredicate predicateWithFormat:@"price < 20"]]];
        printf("built: %s -> %s\n", both.predicateFormat.UTF8String, names([items filteredArrayUsingPredicate:both]));
        NSPredicate *notb = [NSCompoundPredicate notPredicateWithSubpredicate:built];
        NSPredicate *orp = [NSCompoundPredicate orPredicateWithSubpredicates:@[notb, [NSPredicate predicateWithValue:NO]]];
        printf("not/or: %s -> %s\n", orp.predicateFormat.UTF8String, names([items filteredArrayUsingPredicate:orp]));
        NSCompoundPredicate *ini = [[NSCompoundPredicate alloc] initWithType:NSAndPredicateType subpredicates:@[]];
        printf("empty AND %d, empty OR %d\n", [ini evaluateWithObject:a], [[NSCompoundPredicate orPredicateWithSubpredicates:@[]] evaluateWithObject:a]);
        NSExpression *e = [NSExpression expressionForKeyPath:@"maker.name"];
        printf("expression: type %lu, value %s, self %s, variable %lu %s\n", (unsigned long)e.expressionType, [[e expressionValueWithObject:a context:nil] UTF8String], [[[NSExpression expressionForEvaluatedObject] expressionValueWithObject:@"me" context:nil] UTF8String], (unsigned long)[NSExpression expressionForVariable:@"v"].expressionType, [NSExpression expressionForVariable:@"v"].description.UTF8String);
        NSPredicate *blk = [NSPredicate predicateWithBlock:^BOOL(Item *o, NSDictionary *bind) { return o.price % 2 == 0 && bind == nil; }];
        printf("block: %s\n", names([items filteredArrayUsingPredicate:blk]));
        printf("value: %d %d %s %s\n", [[NSPredicate predicateWithValue:YES] evaluateWithObject:nil], [[NSPredicate predicateWithValue:NO] evaluateWithObject:nil], [NSPredicate predicateWithValue:YES].predicateFormat.UTF8String, [[NSPredicate predicateWithValue:NO] description].UTF8String);
        printf("copy is the object: %d\n", [both copy] == both);

        /* Filtering. */
        NSPredicate *cheap = [NSPredicate predicateWithFormat:@"price < 50"];
        printf("array: %s\n", names([items filteredArrayUsingPredicate:cheap]));
        NSMutableArray *ma = [items mutableCopy];
        [ma filterUsingPredicate:cheap];
        printf("mutable array: %s\n", names(ma));
        NSSet *set = [NSSet setWithArray:items];
        printf("set: %s\n", names([set filteredSetUsingPredicate:[NSPredicate predicateWithFormat:@"name CONTAINS[c] 'a'"]]));
        NSMutableSet *ms = [set mutableCopy];
        [ms filterUsingPredicate:[NSPredicate predicateWithFormat:@"price >= 30"]];
        printf("mutable set: %s\n", names(ms));
        NSOrderedSet *os = [NSOrderedSet orderedSetWithArray:items];
        printf("ordered set: %s\n", names([[os filteredOrderedSetUsingPredicate:cheap] array]));
        printf("strings: %s\n", [[@[@"alpha", @"beta", @"gamma"] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF LIKE '*a*a'"]] componentsJoinedByString:@","].UTF8String);

        /* Refusals. */
        const char *bad[] = {
            "", "price ==", "== 3", "price = = 3", "price 3", "(price == 3", "price == 3)", "price == 'open",
            "AND price == 3", "price == 3 AND", "price == 3 OR OR x == 1", "price LIKE[x] 'a'", "price == %@", "%K == 1",
            "price == $", "price == AND", "SELF IN OR", "price IN {1, 2", "price BETWEEN 3", "name MATCHES", "price == 0x", "price # 3",
        };
        for (unsigned i = 0; i < sizeof bad / sizeof bad[0]; i++) {
            NSString *f = @(bad[i]);
            @try {
                NSPredicate *x = [NSPredicate predicateWithFormat:f argumentArray:@[]];
                printf("malformed \"%s\": accepted as %s\n", bad[i], x.predicateFormat.UTF8String);
            } @catch (NSException *ex) {
                printf("malformed \"%s\": %s%s\n", bad[i], ex.name.UTF8String, [ex.reason hasPrefix:@"Unable to parse the format string"] ? "" : " (other reason)");
            }
        }
        expect_raise("a variable without a binding", ^{ [t evaluateWithObject:a]; });
        expect_raise("a missing binding", ^{ [t evaluateWithObject:a substitutionVariables:@{@"low": @1}]; });
        expect_raise("BEGINSWITH on a number", ^{ check(@"price BEGINSWITH '3'", a); });
        expect_raise("ANY on a string", ^{ check(@"ANY name == 'x'", a); });
        expect_raise("IN a number", ^{ check(@"name IN price", a); });
        expect_raise("MATCHES with a bad pattern", ^{ check(@"name MATCHES '('", a); });
        expect_raise("an undefined key", ^{ check(@"nosuchkey == 1", a); });
        expect_raise("a nil predicate", ^{ [items filteredArrayUsingPredicate:(NSPredicate *)nil]; });
        expect_raise("a format that is not a string", ^{ [NSPredicate predicateWithFormat:(NSString *)(id)@3]; });
        expect_raise("NOT with two subpredicates", ^{ (void)[[NSCompoundPredicate alloc] initWithType:NSNotPredicateType subpredicates:@[built, built]]; });
        expect_raise("the constant of a key path", ^{ (void)[NSExpression expressionForKeyPath:@"k"].constantValue; });
        printf("after refusals: %d\n", check(@"name == 'Apple'", a));
    }
    return 0;
}
