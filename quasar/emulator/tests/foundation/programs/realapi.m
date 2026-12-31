// The Foundation API the first real application needed
// (docs/REAL_APPLICATIONS.md R3): a program's own subclass of
// NSMutableDictionary (the class-cluster subclassing Apple documents),
// -initWithFormat:arguments:, NSAssertionHandler and the assertion macros,
// NSAppleScript's error path, -[NSURL getResourceValue:forKey:error:] and
// kCFCoreFoundationVersionNumber. Negative cases (an unimplemented
// primitive, nil and wrong arguments, missing files, URLs that are not file
// URLs) are caught or checked and printed.
#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static void say(NSString *s) { printf("%s\n", s.UTF8String); }

// ---- a subclass of NSMutableDictionary over a dictionary it keeps ----

@interface Spec : NSMutableDictionary {
    NSMutableDictionary *store;
}
@property int extra;
@end

@implementation Spec
- (instancetype)init {
    if (self = [super init]) {
        store = [[NSMutableDictionary alloc] init];
        _extra = 7;
    }
    return self;
}
- (NSUInteger)count { return store.count; }
- (id)objectForKey:(id)key { return [store objectForKey:key]; }
- (NSEnumerator *)keyEnumerator { return [[store.allKeys sortedArrayUsingSelector:@selector(compare:)] objectEnumerator]; }
- (void)setObject:(id)obj forKey:(id)key { [store setObject:obj forKey:key]; }
- (void)removeObjectForKey:(id)key { [store removeObjectForKey:key]; }
@end

// A subclass that does not override the primitives.
@interface Bare : NSMutableDictionary
@end
@implementation Bare
@end

static NSString *sorted(NSDictionary *d) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *k in [d.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [parts addObject:[NSString stringWithFormat:@"%@=%@", k, d[k]]];
    }
    return [parts componentsJoinedByString:@","];
}

static void subclass(void) {
    Spec *s = [[Spec alloc] init];
    printf("subclass class %s extra %d count %lu\n", object_getClassName(s), s.extra, (unsigned long)s.count);
    s[@"b"] = @"2";
    s[@"a"] = @"1";
    [s setObject:@"3" forKey:@"c"];
    printf("subscript a=%s missing=%s count %lu\n", [s[@"a"] UTF8String], s[@"zz"] == nil ? "nil" : "?", (unsigned long)s.count);
    s[@"c"] = nil;
    printf("after nil subscript count %lu\n", (unsigned long)s.count);
    say([NSString stringWithFormat:@"allKeys %@", [[s.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "]]);
    NSMutableArray *seen = [NSMutableArray array];
    for (NSString *k in s) [seen addObject:k];
    say([NSString stringWithFormat:@"for-in %@", [seen componentsJoinedByString:@" "]]);
    __block int blocks = 0;
    [s enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) { blocks++; }];
    printf("block enumeration %d\n", blocks);
    [s addEntriesFromDictionary:@{@"d" : @"4", @"e" : @"5"}];
    say([NSString stringWithFormat:@"added %@", sorted(s)]);
    NSDictionary *c = [s copy];
    NSMutableDictionary *m = [s mutableCopy];
    m[@"f"] = @"6";
    printf("copy is a subclass instance: %s; copy %s; mutable copy count %lu, original %lu\n",
           [c isKindOfClass:[Spec class]] ? "yes" : "no", sorted(c).UTF8String, (unsigned long)m.count, (unsigned long)s.count);
    printf("isEqualToDictionary: %s %s\n", [s isEqualToDictionary:c] ? "YES" : "NO", [s isEqualToDictionary:m] ? "YES" : "NO");
    printf("valueForKey: %s\n", [[s valueForKey:@"d"] UTF8String]);
    [s setValue:@"9" forKey:@"d"];
    printf("setValue:forKey: %s\n", [s[@"d"] UTF8String]);
    printf("description has a=1: %s\n", [s.description containsString:@"a = 1"] ? "yes" : "no");
    NSString *path = [NSString stringWithFormat:@"%@/realapi-spec.plist", NSFileManager.defaultManager.currentDirectoryPath];
    BOOL wrote = [s writeToFile:path atomically:YES];
    NSDictionary *back = [NSDictionary dictionaryWithContentsOfFile:path];
    printf("writeToFile: %s; read back %s\n", wrote ? "YES" : "NO", sorted(back).UTF8String);
    [s removeAllObjects];
    printf("removeAllObjects count %lu\n", (unsigned long)s.count);

    Bare *b = [[Bare alloc] init];
    printf("bare class %s\n", object_getClassName(b));
    @try {
        (void)b.count;
        printf("bare count: no exception\n");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"bare count: %@: %@", e.name, e.reason]);
    }
    @try {
        b[@"k"] = @"v";
        printf("bare set: no exception\n");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"bare set: %@: %@", e.name, e.reason]);
    }
}

// ---- -initWithFormat:arguments: ----

static NSString *formatted(NSString *format, ...) {
    va_list ap;
    va_start(ap, format);
    NSString *r = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    return r;
}

// ---- assertions ----

@interface Checker : NSObject
- (void)check:(int)v;
+ (void)classCheck;
@end
@implementation Checker
- (void)check:(int)v {
    NSAssert(v > 0, @"value %d is not positive", v);
    printf("check %d passed\n", v);
}
+ (void)classCheck {
    NSAssert(NO, @"class-level %@", @"failure");
}
@end

static void cfunction(int v) {
    NSCAssert(v != 3, @"three (%d) is refused", v);
    printf("cfunction %d passed\n", v);
}

static void param(id x) {
    NSCParameterAssert(x != nil);
    printf("param passed\n");
}

static void assertions(void) {
    NSAssertionHandler *h = [NSAssertionHandler currentHandler];
    printf("same handler twice: %s; in thread dictionary: %s\n", h == [NSAssertionHandler currentHandler] ? "yes" : "no",
           NSThread.currentThread.threadDictionary[NSAssertionHandlerKey] == h ? "yes" : "no");
    __block NSAssertionHandler *other = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        other = [NSAssertionHandler currentHandler];
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    printf("another thread's handler differs: %s\n", other != nil && other != h ? "yes" : "no");

    Checker *c = [Checker new];
    [c check:5];
    @try {
        [c check:-2];
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"method: %@: %@", e.name, e.reason]);
    }
    @try {
        [Checker classCheck];
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"class method: %@: %@", e.name, e.reason]);
    }
    cfunction(1);
    @try {
        cfunction(3);
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"function: %@: %@", e.name, e.reason]);
    }
    param(@"x");
    @try {
        param(nil);
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"parameter: %@", e.reason]);
    }
    @try {
        [h handleFailureInFunction:@"direct" file:@"f.m" lineNumber:12 description:@"%@ and %d and %s", @"obj", 42, "cstr"];
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"direct: %@", e.reason]);
    }
}

// ---- NSAppleScript ----

static void applescript(void) {
    NSAppleScript *a = [[NSAppleScript alloc] initWithSource:@"tell application \"Finder\" to beep"];
    say([NSString stringWithFormat:@"source %@ compiled %s", a.source, a.compiled ? "YES" : "NO"]);
    NSDictionary *info = nil;
    BOOL ok = [a compileAndReturnError:&info];
    printf("compile %s number %ld has message %s has brief %s\n", ok ? "YES" : "NO", (long)[info[NSAppleScriptErrorNumber] integerValue],
           [info[NSAppleScriptErrorMessage] length] > 0 ? "yes" : "no", [info[NSAppleScriptErrorBriefMessage] length] > 0 ? "yes" : "no");
    info = nil;
    id r = [a executeAndReturnError:&info];
    printf("execute %s number %ld\n", r == nil ? "nil" : "?", (long)[info[NSAppleScriptErrorNumber] integerValue]);
    printf("execute without errorInfo %s\n", [a executeAndReturnError:NULL] == nil ? "nil" : "?");
    printf("initWithSource:nil %s\n", [[NSAppleScript alloc] initWithSource:nil] == nil ? "nil" : "?");
    printf("initWithSource: a number %s\n", [[NSAppleScript alloc] initWithSource:(NSString *)(id)@42] == nil ? "nil" : "?");
}

// ---- resource values ----

static NSString *value(NSURL *u, NSURLResourceKey k) {
    id v = @"unset";
    NSError *e = nil;
    BOOL ok = [u getResourceValue:&v forKey:k error:&e];
    if (!ok) return [NSString stringWithFormat:@"NO error %@ %ld", e.domain, (long)e.code];
    return [NSString stringWithFormat:@"YES %@", v == nil ? @"nil" : v];
}

static void resources(void) {
    NSString *dir = NSFileManager.defaultManager.currentDirectoryPath;
    NSString *file = [dir stringByAppendingPathComponent:@"realapi-data.bin"];
    NSMutableData *d = [NSMutableData dataWithLength:5000];
    [d writeToFile:file atomically:NO];
    NSURL *f = [NSURL fileURLWithPath:file];
    NSURL *sub = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"sub"]];
    say([NSString stringWithFormat:@"file regular %@ directory %@ size %@", value(f, NSURLIsRegularFileKey), value(f, NSURLIsDirectoryKey),
                                   value(f, NSURLFileSizeKey)]);
    id a = nil, t = nil;
    [f getResourceValue:&a forKey:NSURLFileAllocatedSizeKey error:NULL];
    [f getResourceValue:&t forKey:NSURLTotalFileAllocatedSizeKey error:NULL];
    printf("allocated: a multiple of 512 at least the size: %s; total equals it: %s\n",
           ([a longLongValue] % 512 == 0 && [a longLongValue] >= 5000) ? "yes" : "no", [a isEqual:t] ? "yes" : "no");
    say([NSString stringWithFormat:@"directory regular %@ directory %@ size %@", value(sub, NSURLIsRegularFileKey),
                                   value(sub, NSURLIsDirectoryKey), value(sub, NSURLFileSizeKey)]);
    say([NSString stringWithFormat:@"unknown key %@", value(f, @"NSURLNoSuchKey")]);
    say([NSString stringWithFormat:@"missing %@", value([NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"nope"]], NSURLFileSizeKey)]);
    say([NSString stringWithFormat:@"http %@", value([NSURL URLWithString:@"http://example.com/x"], NSURLFileSizeKey)]);
    printf("key names %s %s\n", NSURLIsRegularFileKey.UTF8String, NSURLTotalFileAllocatedSizeKey.UTF8String);
    unlink(file.fileSystemRepresentation);
}

int main(void) {
    @autoreleasepool {
        subclass();
        say(formatted(@"format %@ %d %.2f %s", @"obj", -3, 2.5, "c"));
        assertions();
        applescript();
        resources();
        printf("kCFCoreFoundationVersionNumber %.1f\n", kCFCoreFoundationVersionNumber);
    }
    return 0;
}
