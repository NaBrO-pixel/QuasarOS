// NSKeyedArchiver and NSKeyedUnarchiver (docs/FOUNDATION.md F4d): every
// class Quasar archives, a program's own classes with a cycle and shared
// objects, secure coding refusing unexpected classes, scalars, the
// archive's layout, malformed archives, and (with "fuzz N") N damaged
// copies of an archive decoded without a crash.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *text(id o) { return o == nil ? "nil" : [[o description] UTF8String]; }

@interface Node : NSObject <NSSecureCoding>
@property (copy) NSString *name;
@property (weak) Node *parent;
@property (strong) NSMutableArray *children;
@property NSInteger weight;
@end
@implementation Node
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithName:(NSString *)name {
    if ((self = [super init])) {
        _name = [name copy];
        _children = [NSMutableArray array];
    }
    return self;
}
- (void)add:(Node *)child {
    child.parent = self;
    [_children addObject:child];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_name forKey:@"name"];
    [coder encodeObject:_parent forKey:@"parent"];
    [coder encodeObject:_children forKey:@"children"];
    [coder encodeInteger:_weight forKey:@"weight"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _name = [coder decodeObjectOfClass:[NSString class] forKey:@"name"];
        _parent = [coder decodeObjectOfClass:[Node class] forKey:@"parent"];
        _children = [coder decodeObjectOfClasses:[NSSet setWithObjects:[NSMutableArray class], [Node class], nil] forKey:@"children"];
        _weight = [coder decodeIntegerForKey:@"weight"];
    }
    return self;
}
@end

// An archive of n arrays each holding the next (the archiver itself stops
// at 512 levels, so it is built as a property list).
static NSData *nested(int n) {
    NSMutableArray *objects = [NSMutableArray arrayWithObject:@"$null"];
    NSDictionary *cls = @{@"CF$UID" : @(n + 2)};
    for (int i = 1; i <= n; i++) [objects addObject:@{@"NS.objects" : @[ @{@"CF$UID" : @(i + 1)} ], @"$class" : cls}];
    [objects addObject:@{@"NS.objects" : @[], @"$class" : cls}];
    [objects addObject:@{@"$classname" : @"NSArray", @"$classes" : @[ @"NSArray", @"NSObject" ]}];
    return [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000, @"$objects" : objects,
                                                               @"$top" : @{@"root" : @{@"CF$UID" : @1}}}
                                                      format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
}

// Archives itself but does not support secure coding.
@interface Loose : NSObject <NSCoding>
@property int value;
@end
@implementation Loose
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeInt:_value forKey:@"value"]; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) _value = [coder decodeIntForKey:@"value"];
    return self;
}
@end

// Every scalar.
@interface Scalars : NSObject <NSSecureCoding>
@end
@implementation Scalars
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeBool:YES forKey:@"bool"];
    [coder encodeInt:-5 forKey:@"int"];
    [coder encodeInt32:2147483647 forKey:@"int32"];
    [coder encodeInt64:-9223372036854775807LL - 1 forKey:@"int64"];
    [coder encodeInteger:1234567890123 forKey:@"integer"];
    [coder encodeFloat:1.5f forKey:@"float"];
    [coder encodeDouble:0.1 forKey:@"double"];
    [coder encodeBytes:(const unsigned char *)"\x01\x00\xff" length:3 forKey:@"bytes"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        NSUInteger n = 99;
        const unsigned char *b = [coder decodeBytesForKey:@"bytes" returnedLength:&n];
        printf("scalars %d %d %d %lld %ld %g %.17g bytes %lu %d %d %d\n", [coder decodeBoolForKey:@"bool"], [coder decodeIntForKey:@"int"],
               [coder decodeInt32ForKey:@"int32"], [coder decodeInt64ForKey:@"int64"], (long)[coder decodeIntegerForKey:@"integer"],
               (double)[coder decodeFloatForKey:@"float"], [coder decodeDoubleForKey:@"double"], (unsigned long)n, b[0], b[1], b[2]);
        printf("missing %d %d %g nil %d contains %d %d\n", [coder decodeBoolForKey:@"none"], [coder decodeIntForKey:@"none"],
               [coder decodeDoubleForKey:@"none"], [coder decodeObjectForKey:@"none"] == nil, [coder containsValueForKey:@"int"],
               [coder containsValueForKey:@"none"]);
        // A 64-bit value read as 32 bits fails the decoding.
        int x = [coder decodeInt32ForKey:@"int64"];
        printf("int64 as int32 %d\n", x);
    }
    return self;
}
@end

// Geometry through any coder (NSGeometryCoding, APPKIT.md AD-13).
@interface Shape : NSObject <NSSecureCoding>
@end
@implementation Shape
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodePoint:NSMakePoint(1.5, -2) forKey:@"point"];
    [coder encodeSize:NSMakeSize(30, 0.25) forKey:@"size"];
    [coder encodeRect:NSMakeRect(-1, 2, 300, 400.5) forKey:@"rect"];
    [coder encodeObject:@"not {numbers}" forKey:@"text"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        NSPoint p = [coder decodePointForKey:@"point"];
        NSSize z = [coder decodeSizeForKey:@"size"];
        NSRect r = [coder decodeRectForKey:@"rect"];
        NSRect m = [coder decodeRectForKey:@"none"];
        NSRect t = [coder decodeRectForKey:@"text"];
        printf("geometry %g %g size %g %g rect %g %g %g %g missing %g %g text %g %g\n", p.x, p.y, z.width, z.height,
               r.origin.x, r.origin.y, r.size.width, r.size.height, m.size.width, m.origin.x, t.origin.x, t.size.height);
        printf("stored %s\n", [[coder decodeObjectForKey:@"rect"] UTF8String]);
    }
    return self;
}
@end

static NSData *archive(id root) {
    NSError *e = nil;
    NSData *d = [NSKeyedArchiver archivedDataWithRootObject:root requiringSecureCoding:YES error:&e];
    if (d == nil) printf("archive failed %ld %s\n", (long)e.code, text(e.userInfo[@"NSDebugDescription"]));
    return d;
}

static void roundTrips(void) {
    NSMutableString *ms = [NSMutableString stringWithString:@"mutable"];
    NSMutableData *md = [NSMutableData dataWithBytes:"ab" length:2];
    NSArray *all = @[
        @"caf\u00e9", ms, @42, @(-1.25), @YES, [NSData dataWithBytes:"\x00\x01" length:2], md,
        [NSDate dateWithTimeIntervalSinceReferenceDate:1000.5], @[ @1, @"two" ], [NSMutableArray arrayWithObject:@3],
        @{@"k" : @"v", @"n" : @[ @1 ]}, [NSMutableDictionary dictionaryWithObject:@1 forKey:@"m"],
        [NSSet setWithObjects:@1, @2, nil], [NSMutableSet setWithObject:@"s"], [NSNull null],
        [[NSUUID alloc] initWithUUIDString:@"E621E1F8-C36C-495A-93FC-0C247A3E6E5F"],
        [NSURL URLWithString:@"sub/page.html?q=1" relativeToURL:[NSURL URLWithString:@"http://example.com/dir/"]],
        [NSURL fileURLWithPath:@"/tmp/a b"]
    ];
    NSSet *classes = [NSSet setWithObjects:[NSArray class], [NSString class], [NSNumber class], [NSData class], [NSDate class],
                                           [NSDictionary class], [NSSet class], [NSNull class], [NSUUID class], [NSURL class], nil];
    NSError *e = nil;
    NSArray *back = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:archive(all) error:&e];
    printf("round trip %d count %lu error %s\n", [back isEqual:all], (unsigned long)[back count], text(e));
    for (NSUInteger i = 0; i < [all count]; i++) {
        id a = all[i], b = back[i];
        BOOL mutableA = [a isKindOfClass:[NSMutableString class]] || [a isKindOfClass:[NSMutableData class]];
        printf("  %lu equal %d", (unsigned long)i, [a isEqual:b]);
        if ([a isKindOfClass:[NSString class]] || [a isKindOfClass:[NSData class]]) printf(" mutable %d", mutableA);
        printf("\n");
    }
    // Mutability survives: the decoded mutable objects can be changed.
    [back[1] appendString:@"!"];
    [back[6] appendBytes:"c" length:1];
    [back[9] addObject:@4];
    [back[11] setObject:@2 forKey:@"n"];
    [back[13] addObject:@"t"];
    printf("mutated %s %lu %lu %lu %lu\n", [back[1] UTF8String], (unsigned long)[back[6] length], (unsigned long)[back[9] count],
           (unsigned long)[back[11] count], (unsigned long)[back[13] count]);
    printf("url %s base %s\n", text([back[16] absoluteString]), text([[back[16] baseURL] absoluteString]));
    // An immutable array decoded stays immutable.
    @try {
        [back[8] addObject:@5];
        printf("immutable: no exception\n");
    } @catch (NSException *x) {
        printf("immutable %s\n", [[x name] UTF8String]);
    }
}

static void geometry(void) {
    NSError *e = nil;
    NSData *d = archive([Shape new]);
    id back = [NSKeyedUnarchiver unarchivedObjectOfClass:[Shape class] fromData:d error:&e];
    printf("geometry back %d error %s\n", back != nil, text(e));
}

static void graphs(void) {
    Node *root = [[Node alloc] initWithName:@"root"];
    Node *a = [[Node alloc] initWithName:@"a"];
    Node *b = [[Node alloc] initWithName:@"b"];
    [root add:a];
    [root add:b];
    a.weight = 7;
    [a.children addObject:b];      // b twice: shared, not copied
    NSError *e = nil;
    NSData *d = archive(root);
    Node *r = [NSKeyedUnarchiver unarchivedObjectOfClass:[Node class] fromData:d error:&e];
    Node *ra = r.children[0], *rb = r.children[1];
    printf("graph %s %s %s weight %ld error %s\n", text(r.name), text(ra.name), text(rb.name), (long)ra.weight, text(e));
    printf("cycle %d %d shared %d\n", ra.parent == r, rb.parent == r, ra.children[0] == rb);
    // The archive's layout.
    NSPropertyListFormat f = 0;
    NSDictionary *p = [NSPropertyListSerialization propertyListWithData:d options:0 format:&f error:nil];
    NSArray *objs = p[@"$objects"];
    printf("layout format %lu %s %s top %s first %s\n", (unsigned long)f, text(p[@"$archiver"]), text(p[@"$version"]),
           text([[p[@"$top"] allKeys] firstObject]), text(objs[0]));
    int classes = 0;
    for (id o in objs) {
        if ([o isKindOfClass:[NSDictionary class]] && o[@"$classname"]) {
            classes++;
            if ([o[@"$classname"] isEqual:@"Node"]) printf("class Node %s\n", [[o[@"$classes"] componentsJoinedByString:@","] UTF8String]);
        }
    }
    printf("class entries %d\n", classes);
    // XML on request.
    NSKeyedArchiver *x = [[NSKeyedArchiver alloc] initRequiringSecureCoding:YES];
    x.outputFormat = NSPropertyListXMLFormat_v1_0;
    [x encodeObject:@[ @"xml" ] forKey:NSKeyedArchiveRootObjectKey];
    NSData *xd = [x encodedData];
    printf("xml %d %s\n", (int)strncmp([xd bytes], "<?xml", 5) == 0,
           text([NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSString class], nil] fromData:xd error:nil]));
    // Scalars.
    NSData *sd = archive([[Scalars alloc] init]);
    NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingFromData:sd error:nil];
    u.decodingFailurePolicy = NSDecodingFailurePolicySetErrorAndReturn;
    [u decodeObjectOfClass:[Scalars class] forKey:NSKeyedArchiveRootObjectKey];
    printf("scalar error %ld\n", (long)u.error.code);
}

static void refusals(void) {
    NSError *e = nil;
    // Secure decoding refuses a class that was not asked for.
    id r = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSArray class] fromData:archive(@{@"k" : @"v"}) error:&e];
    printf("unexpected class %s %s %ld %s\n", text(r), [e.domain UTF8String], (long)e.code, text(e.userInfo[@"NSDebugDescription"]));
    // ... and an element of a class that was not asked for.
    e = nil;
    r = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSArray class] fromData:archive(@[ @"s" ]) error:&e];
    printf("unexpected element %s %ld\n", text(r), (long)e.code);
    // A class without secure coding: not archived securely, and not
    // decoded securely.
    Loose *l = [[Loose alloc] init];
    l.value = 9;
    e = nil;
    NSData *d = [NSKeyedArchiver archivedDataWithRootObject:l requiringSecureCoding:YES error:&e];
    printf("insecure archive %s %ld\n", text(d), (long)e.code);
    d = [NSKeyedArchiver archivedDataWithRootObject:l requiringSecureCoding:NO error:nil];
    e = nil;
    r = [NSKeyedUnarchiver unarchivedObjectOfClass:[Loose class] fromData:d error:&e];
    printf("insecure decode %s %ld\n", text(r), (long)e.code);
    Loose *l2 = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:d error:&e];
    printf("not secure %d\n", l2.value);
    Loose *l3 = [NSKeyedUnarchiver unarchiveObjectWithData:[NSKeyedArchiver archivedDataWithRootObject:l]];
    printf("deprecated %d\n", l3.value);
    // An object that cannot be archived.
    @try {
        [NSKeyedArchiver archivedDataWithRootObject:[[NSObject alloc] init]];
        printf("unarchivable: no exception\n");
    } @catch (NSException *x) {
        printf("unarchivable %s\n", [[x name] UTF8String]);
    }
    // Malformed archives.
    NSArray *bad = @[
        [@"not an archive" dataUsingEncoding:NSUTF8StringEncoding],
        [NSPropertyListSerialization dataWithPropertyList:@{@"a" : @1} format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000, @"$objects" : @[ @"$null" ], @"$top" : @{}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000, @"$objects" : @[ @"$null" ],
                                                            @"$top" : @{@"root" : @{@"CF$UID" : @5}}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000,
                                                            @"$objects" : @[ @"$null", @{@"$class" : @{@"CF$UID" : @2}}, @{@"$classname" : @"NoSuchClass", @"$classes" : @[]} ],
                                                            @"$top" : @{@"root" : @{@"CF$UID" : @1}}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000,
                                                            @"$objects" : @[ @"$null", @{@"NS.objects" : @[ @{@"CF$UID" : @1} ], @"$class" : @{@"CF$UID" : @2}},
                                                                             @{@"$classname" : @"NSArray", @"$classes" : @[ @"NSArray", @"NSObject" ]} ],
                                                            @"$top" : @{@"root" : @{@"CF$UID" : @1}}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        [archive(@[ @1 ]) subdataWithRange:NSMakeRange(0, 20)],
        // A reference to the index just past the end.
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000, @"$objects" : @[ @"$null" ],
                                                            @"$top" : @{@"root" : @{@"CF$UID" : @1}}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        // A class that exists but does not decode itself.
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000,
                                                            @"$objects" : @[ @"$null", @{@"$class" : @{@"CF$UID" : @2}}, @{@"$classname" : @"NSObject", @"$classes" : @[ @"NSObject" ]} ],
                                                            @"$top" : @{@"root" : @{@"CF$UID" : @1}}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        nested(600),
        // A version other than 100000.
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @99999, @"$objects" : @[ @"$null", @"s" ],
                                                            @"$top" : @{@"root" : @{@"CF$UID" : @1}}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
        // One string as a Node's name and then as its parent: the second
        // use is checked against Node too.
        [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$version" : @100000,
                                                            @"$objects" : @[ @"$null",
                                                                             @{@"$class" : @{@"CF$UID" : @3}, @"name" : @{@"CF$UID" : @2}, @"parent" : @{@"CF$UID" : @2},
                                                                               @"children" : @{@"CF$UID" : @0}, @"weight" : @0},
                                                                             @"shared", @{@"$classname" : @"Node", @"$classes" : @[ @"Node", @"NSObject" ]} ],
                                                            @"$top" : @{@"root" : @{@"CF$UID" : @1}}}
                                                   format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil],
    ];
    e = nil;
    printf("nested 500 %d %s\n", [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:nested(500) error:&e] != nil, text(e));
    for (NSData *b in bad) {
        e = nil;
        r = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:b error:&e];
        printf("malformed %s %ld %s\n", text(r), (long)e.code, text(e.userInfo[@"NSDebugDescription"]));
    }
    @try {
        [NSKeyedUnarchiver unarchiveObjectWithData:bad[0]];
        printf("deprecated malformed: no exception\n");
    } @catch (NSException *x) {
        printf("deprecated malformed %s\n", [[x name] UTF8String]);
    }
    NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingFromData:bad[1] error:&e];
    printf("init malformed %s %ld\n", text(u), (long)e.code);
    // The raising policy.
    u = [[NSKeyedUnarchiver alloc] initForReadingFromData:archive(@{@"k" : @"v"}) error:nil];
    u.decodingFailurePolicy = NSDecodingFailurePolicyRaiseException;
    @try {
        [u decodeObjectOfClass:[NSArray class] forKey:NSKeyedArchiveRootObjectKey];
        printf("policy: no exception\n");
    } @catch (NSException *x) {
        printf("policy %s %s\n", [[x name] UTF8String], [x.name isEqual:NSInvalidUnarchiveOperationException] ? "constant" : "other");
    }
    // A file.
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"quasar-archive-test"];
    printf("file %d %s\n", [NSKeyedArchiver archiveRootObject:@[ @"on disk" ] toFile:path], text([NSKeyedUnarchiver unarchiveObjectWithFile:path]));
    [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
}

// Damaged copies of an archive: each decodes or fails, never crashes.
static void fuzz(int n) {
    Node *root = [[Node alloc] initWithName:@"root"];
    [root add:[[Node alloc] initWithName:@"leaf"]];
    NSData *base = archive(@[ root, @{@"k" : @[ @1, @2.5, [NSDate dateWithTimeIntervalSinceReferenceDate:0] ]}, [NSUUID UUID], [NSURL URLWithString:@"http://h/p"] ]);
    NSSet *classes = [NSSet setWithObjects:[NSArray class], [NSDictionary class], [NSString class], [NSNumber class], [NSDate class], [NSUUID class],
                                           [NSURL class], [Node class], [NSMutableArray class], nil];
    unsigned long long seed = 88172645463325252ULL;
    int decoded = 0, refused = 0;
    for (int i = 0; i < n; i++) {
        @autoreleasepool {
            NSMutableData *m = [base mutableCopy];
            unsigned char *p = [m mutableBytes];
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            int changes = 1 + (int)(seed % 4);
            for (int k = 0; k < changes; k++) {
                seed ^= seed << 13;
                seed ^= seed >> 7;
                seed ^= seed << 17;
                p[seed % [m length]] = (unsigned char)(seed >> 32);
            }
            NSError *e = nil;
            id r = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:m error:&e];
            id t = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:m error:&e];
            if (r || t) decoded++; else refused++;
        }
    }
    printf("fuzz %d done\n", decoded + refused);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && strcmp(argv[1], "fuzz") == 0) {
            fuzz(atoi(argv[2]));
            return 0;
        }
        roundTrips();
        graphs();
        geometry();
        refusals();
    }
    return 0;
}
