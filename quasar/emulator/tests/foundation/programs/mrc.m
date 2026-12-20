/* Ownership of F1's classes under manual retain and release
 * (docs/FOUNDATION.md §4): what a collection, an error, a value, a sort
 * descriptor and a scanner retain, and when they let go. Tracker objects
 * print when they are deallocated, so the order of the lines is the
 * order in which the owners released them. Built without ARC. */
#include <stdio.h>
#include <Foundation/Foundation.h>

@interface Tracker : NSObject {
    const char *_name;
}
- (instancetype)initWithName:(const char *)name;
@end
@implementation Tracker
- (instancetype)initWithName:(const char *)name {
    if ((self = [super init])) _name = name;
    return self;
}
- (void)dealloc {
    printf("dealloc %s\n", _name);
    [super dealloc];
}
- (NSUInteger)hash { return 7; }
- (BOOL)isEqual:(id)o { return o == self; }
- (NSString *)description { return [NSString stringWithUTF8String:_name]; }
@end

static Tracker *make(const char *name) { return [[Tracker alloc] initWithName:name]; }

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    Tracker *a = make("a");
    NSMutableSet *set = [[NSMutableSet alloc] init];
    [set addObject:a];
    [set addObject:a];
    [a release];
    printf("the set owns a\n");
    [set removeObject:a];
    printf("set count %lu\n", (unsigned long)set.count);

    Tracker *b = make("b");
    NSCountedSet *bag = [[NSCountedSet alloc] init];
    [bag addObject:b];
    [bag addObject:b];
    [b release];
    [bag removeObject:b];
    printf("bag count of b %lu\n", (unsigned long)[bag countForObject:b]);
    [bag removeObject:b];
    printf("bag emptied\n");

    Tracker *c = make("c");
    NSMutableOrderedSet *os = [[NSMutableOrderedSet alloc] init];
    [os addObject:c];
    [c release];
    NSOrderedSet *copy = [os copy];
    [os release];
    printf("released the mutable ordered set; its copy owns c\n");
    [copy release];

    Tracker *d = make("d");
    NSMutableDictionary *info = [[NSMutableDictionary alloc] init];
    [info setObject:d forKey:@"tracker"];
    [d release];
    NSError *e = [[NSError alloc] initWithDomain:@"Q" code:1 userInfo:info];
    [info release];
    printf("the error owns its user info\n");
    [e release];

    Tracker *f = make("f");
    NSValue *v = [NSValue valueWithNonretainedObject:f];
    printf("value gives it back: %d\n", [v nonretainedObjectValue] == f);
    [f release];
    printf("a nonretained value does not keep f\n");

    Tracker *k = make("k");
    NSSortDescriptor *sd = [[NSSortDescriptor alloc] initWithKey:nil ascending:YES comparator:^NSComparisonResult(id x, id y) {
        return [k hash] == 7 ? NSOrderedSame : NSOrderedAscending;
    }];
    [k release];
    printf("the descriptor's comparator owns k\n");
    [sd release];

    NSMutableString *text = [[NSMutableString alloc] initWithString:@"  scanned 12  "];
    NSScanner *scanner = [[NSScanner alloc] initWithString:text];
    [text setString:@"changed"];
    NSString *word = nil;
    [scanner scanCharactersFromSet:[NSCharacterSet letterCharacterSet] intoString:&word];
    printf("scanner kept its own copy: %s\n", word.UTF8String);
    [scanner release];
    [text release];

    Tracker *g = make("g");
    NSIndexSet *is = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 1)];
    NSArray *arr = [[NSArray alloc] initWithObjects:g, nil];
    [g release];
    NSArray *picked = [arr objectsAtIndexes:is];
    [arr release];
    printf("array released; the autoreleased pick still owns g\n");
    (void)picked;

    Tracker *h = make("h");
    NSMutableCharacterSet *cs = [[NSMutableCharacterSet alloc] init];
    [cs addCharactersInString:@"xyz"];
    NSCharacterSet *frozen = [cs copy];
    [cs release];
    printf("copied set has x: %d\n", [frozen characterIsMember:'x']);
    [frozen release];
    [h release];

    printf("draining\n");
    [pool drain];
    printf("drained\n");
    [set release];
    [bag release];
    return 0;
}
