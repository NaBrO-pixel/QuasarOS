/* NSPropertyListSerialization and the property-list file methods of
 * NSDictionary and NSArray (docs/FOUNDATION.md F4a), built with -fobjc-arc
 * and -fobjc-exceptions. Writes in "pltree" under the current directory
 * (removed first). */
#include <stdio.h>
#include <string.h>
#include <Foundation/Foundation.h>

static const char *s(id v) { return v ? [[v description] UTF8String] : "(nil)"; }
static void err(const char *what, id result, NSError *e) {
    if (!e) {
        printf("%s: %s no error\n", what, result ? "result" : "nil");
        return;
    }
    printf("%s: %s %s %ld debug %d\n", what, result ? "result" : "nil", e.domain.UTF8String, (long)e.code,
           e.userInfo[@"NSDebugDescription"] != nil);
}
static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

static NSDictionary *sample(void) {
    unsigned char bytes[3] = {0, 1, 255};
    return @{
        @"name" : @"Quasar <&> \u00e9",
        @"count" : @42,
        @"negative" : @-7,
        @"ratio" : @0.25,
        @"yes" : @YES,
        @"no" : @NO,
        @"when" : [NSDate dateWithTimeIntervalSinceReferenceDate:730902645],
        @"bytes" : [NSData dataWithBytes:bytes length:3],
        @"list" : @[ @"a", @[], @{} ],
        @"Upper" : @"sorted first"
    };
}

static void writing(void) {
    NSDictionary *d = sample();
    NSError *e = nil;
    NSData *xml = [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListXMLFormat_v1_0 options:0 error:&e];
    err("xml", xml, e);
    fwrite(xml.bytes, 1, xml.length, stdout);
    e = nil;
    NSData *bin = [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListBinaryFormat_v1_0 options:0 error:&e];
    err("binary", bin, e);
    printf("binary starts %.8s\n", (const char *)bin.bytes);
    NSPropertyListFormat f = 0;
    e = nil;
    id back = [NSPropertyListSerialization propertyListWithData:bin options:NSPropertyListImmutable format:&f error:&e];
    err("read binary", back, e);
    printf("format %lu equal %d\n", (unsigned long)f, [back isEqual:d]);
    back = [NSPropertyListSerialization propertyListWithData:xml options:0 format:&f error:NULL];
    printf("format %lu equal %d\n", (unsigned long)f, [back isEqual:d]);
    printf("valid xml %d binary %d openstep %d\n", [NSPropertyListSerialization propertyList:d isValidForFormat:NSPropertyListXMLFormat_v1_0],
           [NSPropertyListSerialization propertyList:d isValidForFormat:NSPropertyListBinaryFormat_v1_0],
           [NSPropertyListSerialization propertyList:d isValidForFormat:NSPropertyListOpenStepFormat]);
    printf("valid strings openstep %d\n", [NSPropertyListSerialization propertyList:@{@"k" : @[ @"v" ]} isValidForFormat:NSPropertyListOpenStepFormat]);
    e = nil;
    NSData *none = [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListOpenStepFormat options:0 error:&e];
    err("write openstep", none, e);
    e = nil;
    none = [NSPropertyListSerialization dataWithPropertyList:@{@"u" : [NSURL URLWithString:@"http://h/"]}
                                                       format:NSPropertyListXMLFormat_v1_0 options:0 error:&e];
    err("write a URL", none, e);
    e = nil;
    none = [NSPropertyListSerialization dataWithPropertyList:@{@1 : @"number key"} format:NSPropertyListBinaryFormat_v1_0 options:0 error:&e];
    err("write a number key", none, e);
    NSString *why = nil;
    none = [NSPropertyListSerialization dataFromPropertyList:@[ [NSNull null] ] format:NSPropertyListXMLFormat_v1_0 errorDescription:&why];
    printf("old write: %s string %d\n", none ? "result" : "nil", why != nil);
    NSData *old = [NSPropertyListSerialization dataFromPropertyList:@[ @1 ] format:NSPropertyListBinaryFormat_v1_0 errorDescription:NULL];
    printf("old write binary: %lu bytes\n", (unsigned long)old.length);
}

static void reading(void) {
    NSData *os = [@"{ name = \"old style\"; list = (1, two, <0a0b>); }" dataUsingEncoding:NSUTF8StringEncoding];
    NSPropertyListFormat f = 0;
    NSError *e = nil;
    NSDictionary *d = [NSPropertyListSerialization propertyListWithData:os options:0 format:&f error:&e];
    err("openstep", d, e);
    printf("format %lu name %s list %s\n", (unsigned long)f, s(d[@"name"]), s([d[@"list"] componentsJoinedByString:@","]));
    NSData *strings = [@"/* comment */\n\"Hello\" = \"Bonjour\";\n" dataUsingEncoding:NSUTF8StringEncoding];
    d = [NSPropertyListSerialization propertyListWithData:strings options:0 format:&f error:NULL];
    printf("strings %s format %lu\n", s(d[@"Hello"]), (unsigned long)f);
    e = nil;
    id bad = [NSPropertyListSerialization propertyListWithData:[@"<plist><dict>" dataUsingEncoding:NSUTF8StringEncoding]
                                                       options:0 format:NULL error:&e];
    err("malformed", bad, e);
    e = nil;
    bad = [NSPropertyListSerialization propertyListWithData:[NSData dataWithBytes:"bplist00" length:8] options:0 format:NULL error:&e];
    err("short binary", bad, e);
    NSString *why = nil;
    bad = [NSPropertyListSerialization propertyListFromData:[@"(" dataUsingEncoding:NSUTF8StringEncoding]
                                           mutabilityOption:0 format:NULL errorDescription:&why];
    printf("old read: %s string %d\n", bad ? "result" : "nil", why != nil);
    raises("nil data", ^{
        [NSPropertyListSerialization propertyListWithData:(NSData *)nil options:0 format:NULL error:NULL];
    });

    // Mutability options.
    NSData *xml = [@"<plist><dict><key>s</key><string>x</string><key>a</key><array/></dict></plist>" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary *m = [NSPropertyListSerialization propertyListWithData:xml options:NSPropertyListMutableContainers format:NULL error:NULL];
    m[@"new"] = @1;
    [m[@"a"] addObject:@"item"];
    printf("mutable containers: %lu keys, array %s\n", (unsigned long)m.count, s([m[@"a"] firstObject]));
    NSMutableDictionary *ml = [NSPropertyListSerialization propertyListWithData:xml options:NSPropertyListMutableContainersAndLeaves
                                                                         format:NULL error:NULL];
    [ml[@"s"] appendString:@"yz"];
    printf("mutable leaves: %s\n", s(ml[@"s"]));
}

static void files(void) {
    [[NSFileManager defaultManager] removeItemAtPath:@"pltree" error:NULL];
    [[NSFileManager defaultManager] createDirectoryAtPath:@"pltree" withIntermediateDirectories:YES attributes:nil error:NULL];
    NSDictionary *d = sample();
    printf("dict write %d\n", [d writeToFile:@"pltree/d.plist" atomically:YES]);
    NSDictionary *r = [NSDictionary dictionaryWithContentsOfFile:@"pltree/d.plist"];
    printf("dict read equal %d\n", [r isEqual:d]);
    NSMutableDictionary *mr = [NSMutableDictionary dictionaryWithContentsOfFile:@"pltree/d.plist"];
    mr[@"added"] = @YES;
    printf("mutable dict read %lu\n", (unsigned long)mr.count);
    NSDictionary *ir = [[NSDictionary alloc] initWithContentsOfFile:@"pltree/d.plist"];
    printf("init read equal %d\n", [ir isEqual:d]);
    printf("dict as array %s\n", s([NSArray arrayWithContentsOfFile:@"pltree/d.plist"]));
    printf("missing %s\n", s([NSDictionary dictionaryWithContentsOfFile:@"pltree/none.plist"]));
    NSArray *a = @[ @1, @"two", @[ @3 ] ];
    NSURL *u = [NSURL fileURLWithPath:@"pltree/a.plist"];
    NSError *e = nil;
    BOOL ok = [a writeToURL:u error:&e];
    printf("array write url %d %s\n", ok, e ? "error" : "no error");
    e = nil;
    ok = [a writeToURL:u error:&e];
    printf("array write again %d %s\n", ok, e ? "error" : "no error");
    e = nil;
    NSArray *ra = [NSArray arrayWithContentsOfURL:u error:&e];
    printf("array read url equal %d %s\n", [ra isEqual:a], e ? "error" : "no error");
    NSMutableArray *ma = [[NSMutableArray alloc] initWithContentsOfFile:@"pltree/a.plist"];
    [ma addObject:@4];
    printf("mutable array %lu\n", (unsigned long)ma.count);
    e = nil;
    NSArray *wrong = [NSArray arrayWithContentsOfURL:[NSURL fileURLWithPath:@"pltree/d.plist"] error:&e];
    err("array from a dictionary", wrong, e);
    printf("invalid write %d\n", [@[ [NSNull null] ] writeToFile:@"pltree/n.plist" atomically:NO]);
    printf("invalid left nothing %d\n", [[NSFileManager defaultManager] fileExistsAtPath:@"pltree/n.plist"]);
    e = nil;
    ok = [@{@"u" : u} writeToURL:[NSURL fileURLWithPath:@"pltree/u.plist"] error:&e];
    printf("invalid write url %d code %ld\n", ok, (long)e.code);
    NSData *bin = [NSPropertyListSerialization dataWithPropertyList:a format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    [bin writeToFile:@"pltree/b.plist" atomically:NO];
    printf("binary file read equal %d\n", [[NSArray arrayWithContentsOfFile:@"pltree/b.plist"] isEqual:a]);
    [[NSFileManager defaultManager] removeItemAtPath:@"pltree" error:NULL];
}

int main(void) {
    @autoreleasepool {
        writing();
        reading();
        files();
    }
    return 0;
}
