/* A small library catalogue with Foundation's classes, under ARC
 * (docs/OBJC_RUNTIME.md, milestone O5): books in an NSMutableArray,
 * counts per author in an NSMutableDictionary, sorting with a block,
 * literals, for-in and -description.
 *
 *   quasar-cc -fobjc-arc -o library library.m -framework Foundation -lobjc
 *   quasar run ./library */
#include <stdio.h>
#include <Foundation/Foundation.h>

@interface Book : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *author;
@property (nonatomic) NSInteger year;
+ (instancetype)title:(NSString *)t author:(NSString *)a year:(NSInteger)y;
@end

@implementation Book
+ (instancetype)title:(NSString *)t author:(NSString *)a year:(NSInteger)y {
    Book *b = [self new];
    b.title = t;
    b.author = a;
    b.year = y;
    return b;
}
- (NSString *)description { return [NSString stringWithFormat:@"%@ (%@, %ld)", self.title, self.author, (long)self.year]; }
@end

int main(void) {
    @autoreleasepool {
        NSMutableArray *shelf = [NSMutableArray array];
        [shelf addObject:[Book title:@"Persuasion" author:@"Austen" year:1817]];
        [shelf addObject:[Book title:@"Middlemarch" author:@"Eliot" year:1871]];
        [shelf addObject:[Book title:@"Emma" author:@"Austen" year:1815]];
        [shelf addObject:[Book title:@"Silas Marner" author:@"Eliot" year:1861]];
        [shelf addObject:[Book title:@"Cranford" author:@"Gaskell" year:1853]];

        [shelf sortUsingComparator:^NSComparisonResult(Book *a, Book *b) {
            return a.year < b.year ? NSOrderedAscending : a.year > b.year ? NSOrderedDescending : NSOrderedSame;
        }];
        printf("By year:\n");
        for (Book *b in shelf) printf("  %s\n", b.description.UTF8String);

        NSMutableDictionary *count = [NSMutableDictionary dictionary];
        for (Book *b in shelf) count[b.author] = @([count[b.author] integerValue] + 1);
        printf("Books per author:\n");
        for (NSString *a in [count.allKeys sortedArrayUsingSelector:@selector(compare:)])
            printf("  %s: %ld\n", a.UTF8String, (long)[count[a] integerValue]);

        NSMutableArray *titles = [NSMutableArray array];
        for (Book *b in shelf)
            if ([b.title hasPrefix:@"M"] || [b.title containsString:@"ford"]) [titles addObject:b.title.uppercaseString];
        printf("Selected: %s\n", [titles componentsJoinedByString:@", "].UTF8String);
    }
    return 0;
}
