/* NSBundle and CFBundle (docs/FOUNDATION.md F3c), built with -fobjc-arc
 * and -fobjc-exceptions. run.sh runs it:
 * - "app": as BundleTest.app through `quasar open` (Info.plist values of
 *   every type, resources in the bundle, its subdirectories and .lproj
 *   directories, other bundles next to it under "others");
 * - "bare": as a program outside any bundle (its directory is the main
 *   bundle, with an empty information dictionary). */
#include <stdio.h>
#include <string.h>
#include <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>

static const char *s(id v) { return v ? [[v description] UTF8String] : "(nil)"; }
static const char *tail(NSString *p, NSUInteger parts) {
    if (!p) return "(nil)";
    NSArray *c = p.pathComponents;
    NSUInteger n = c.count < parts ? c.count : parts;
    NSMutableArray *last = [NSMutableArray array];
    for (NSUInteger i = c.count - n; i < c.count; i++) [last addObject:c[i]];
    return [[last componentsJoinedByString:@"/"] UTF8String];
}

static void app(void) {
    NSBundle *b = NSBundle.mainBundle;
    printf("same %d path %s\n", b == [NSBundle mainBundle], tail(b.bundlePath, 1));
    printf("id %s exe %s\n", s(b.bundleIdentifier), tail(b.executablePath, 3));
    printf("resources %s url %d\n", tail(b.resourcePath, 3), [b.resourceURL.path isEqualToString:b.resourcePath]);
    NSDictionary *info = b.infoDictionary;
    printf("name %s version %s\n", s(info[@"CFBundleName"]), s([b objectForInfoDictionaryKey:@"CFBundleShortVersionString"]));
    printf("escaped %s cdata %s\n", s(info[@"Escaped"]), s(info[@"Cdata"]));
    printf("integer %ld negative %ld hex %ld real %.3f\n", (long)[info[@"Count"] integerValue], (long)[info[@"Negative"] integerValue],
           (long)[info[@"Hex"] integerValue], [info[@"Ratio"] doubleValue]);
    printf("true %d false %d bool class %d\n", [info[@"Yes"] boolValue], [info[@"No"] boolValue], info[@"Yes"] == (id)kCFBooleanTrue);
    printf("date %.0f data %lu %s\n", [info[@"When"] timeIntervalSince1970], (unsigned long)[info[@"Blob"] length],
           [[NSString alloc] initWithData:info[@"Blob"] encoding:NSUTF8StringEncoding].UTF8String);
    printf("array %s nested %s empty %lu %lu\n", [info[@"List"] componentsJoinedByString:@","].UTF8String,
           s(info[@"Nested"][@"Inner"][0]), (unsigned long)[info[@"EmptyArray"] count], (unsigned long)[info[@"EmptyDict"] count]);
    printf("empty string '%s' missing %s\n", [info[@"EmptyString"] UTF8String], s([b objectForInfoDictionaryKey:@"Nope"]));
    printf("dev %s localizations %s preferred %s\n", s(b.developmentLocalization),
           [b.localizations componentsJoinedByString:@","].UTF8String, [b.preferredLocalizations componentsJoinedByString:@","].UTF8String);

    printf("resource %s\n", tail([b pathForResource:@"greeting" ofType:@"txt"], 2));
    printf("whole name %s\n", tail([b pathForResource:@"greeting.txt" ofType:nil], 2));
    printf("subdir %s\n", tail([b pathForResource:@"deep" ofType:@"txt" inDirectory:@"sub dir"], 3));
    printf("base %s\n", tail([b pathForResource:@"Main" ofType:@"strings"], 2));
    printf("region %s\n", tail([b pathForResource:@"only-en" ofType:@"txt"], 2));
    printf("missing %s %s\n", s([b pathForResource:@"none" ofType:@"txt"]), s([b pathForResource:nil ofType:@"txt"]));
    NSURL *u = [b URLForResource:@"greeting" withExtension:@"txt"];
    printf("url file %d text %s\n", u.isFileURL, [[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil] UTF8String]);
    NSArray *txt = [b pathsForResourcesOfType:@"txt" inDirectory:nil];
    printf("txt %lu:", (unsigned long)txt.count);
    for (NSString *p in txt) printf(" %s", p.lastPathComponent.UTF8String);
    printf("\nurls in subdir %lu\n", (unsigned long)[b URLsForResourcesWithExtension:@"txt" subdirectory:@"sub dir"].count);
    printf("loaded %d %d by id %d all %lu\n", b.isLoaded, [b load], [NSBundle bundleWithIdentifier:@"org.quasar.bundletest"] == b,
           (unsigned long)NSBundle.allBundles.count);

    NSString *others = [b.bundlePath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"others"];
    NSBundle *flat = [NSBundle bundleWithPath:[others stringByAppendingPathComponent:@"Flat.bundle"]];
    printf("flat %s resources %s res %s\n", s(flat.bundleIdentifier), tail(flat.resourcePath, 1),
           tail([flat pathForResource:@"inside" ofType:@"txt"], 2));
    printf("flat again %d url %d loaded %d\n", flat == [NSBundle bundleWithPath:[others stringByAppendingPathComponent:@"Flat.bundle/"]],
           flat == [NSBundle bundleWithURL:[NSURL fileURLWithPath:[others stringByAppendingPathComponent:@"Flat.bundle"]]], flat.isLoaded);
    printf("by id %d exe %s\n", [NSBundle bundleWithIdentifier:@"org.quasar.flat"] == flat, s(flat.executablePath));
    NSBundle *arr = [NSBundle bundleWithPath:[others stringByAppendingPathComponent:@"Array.bundle"]];
    printf("array plist dictionary %d count %lu\n", [arr.infoDictionary isKindOfClass:[NSDictionary class]], (unsigned long)arr.infoDictionary.count);
    NSBundle *broken = [NSBundle bundleWithPath:[others stringByAppendingPathComponent:@"Broken.app"]];
    printf("broken %d info %lu exe %s\n", broken != nil, (unsigned long)broken.infoDictionary.count, s(broken.executablePath));
    NSBundle *plain = [NSBundle bundleWithPath:others];
    printf("plain info %lu id %s resources %s\n", (unsigned long)plain.infoDictionary.count, s(plain.bundleIdentifier), tail(plain.resourcePath, 1));
    printf("missing %s file %s id %s\n", s([NSBundle bundleWithPath:[others stringByAppendingPathComponent:@"none"]]),
           s([NSBundle bundleWithPath:[b pathForResource:@"greeting" ofType:@"txt"]]), s([NSBundle bundleWithIdentifier:@"no.such.id"]));
    printf("init %d\n", [[NSBundle alloc] initWithPath:others] == plain);

    CFBundleRef cb = CFBundleGetMainBundle();
    CFStringRef ident = CFBundleGetIdentifier(cb);
    CFTypeRef name = CFBundleGetValueForInfoDictionaryKey(cb, CFSTR("CFBundleName"));
    CFURLRef res = CFBundleCopyResourceURL(cb, CFSTR("greeting"), CFSTR("txt"), NULL);
    CFURLRef exe = CFBundleCopyExecutableURL(cb);
    CFArrayRef locs = CFBundleCopyBundleLocalizations(cb);
    printf("cf type %d id %s name %s res %d exe %d locs %ld\n", CFGetTypeID(cb) == CFBundleGetTypeID(),
           [(__bridge NSString *)ident UTF8String], [(__bridge NSString *)name UTF8String], res != NULL, exe != NULL, (long)CFArrayGetCount(locs));
    CFRelease(res);
    CFRelease(exe);
    CFRelease(locs);
    CFURLRef flat_url = (__bridge CFURLRef)[NSURL fileURLWithPath:[others stringByAppendingPathComponent:@"Flat.bundle"]];
    CFDictionaryRef finfo = CFBundleCopyInfoDictionaryInDirectory(flat_url);
    printf("cf info in directory %s\n", s(((__bridge NSDictionary *)finfo)[@"CFBundleIdentifier"]));
    CFRelease(finfo);
    CFBundleRef created = CFBundleCreate(NULL, flat_url);
    printf("cf create %d\n", created != NULL && CFEqual(CFBundleGetIdentifier(created), CFSTR("org.quasar.flat")));
    CFRelease(created);
}

static void bare(void) {
    NSBundle *b = NSBundle.mainBundle;
    printf("bare info %lu id %s\n", (unsigned long)b.infoDictionary.count, s(b.bundleIdentifier));
    printf("bare path %d exe %s\n", [b.bundlePath isEqualToString:b.executablePath.stringByDeletingLastPathComponent], tail(b.executablePath, 1));
    printf("bare resources %d resource %s\n", [b.resourcePath isEqualToString:b.bundlePath], tail([b pathForResource:@"neighbour" ofType:@"txt"], 1));
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "app") == 0) app(); else bare();
    }
    return 0;
}
