// NSUserDefaults and CFPreferences (docs/FOUNDATION.md F4c), run by
// tests/foundation/run.sh in several modes against one Preferences
// directory (XDG_DATA_HOME is set by the script):
//   write   - the first run: every type, the typed getters, the search
//             list (arguments, application, suites, global, registration),
//             volatile and persistent domains, refused values, the file
//   read    - a second process: what the first one wrote survives, and a
//             change left unsynchronized at exit was written then
//   race K  - sets 40 keys "K0".."K39" (two run at once)
//   count   - how many race keys the domain holds
//   corrupt - the domain's file is not a property list (the script wrote
//             garbage): it is ignored, and the next write replaces it
//   cf      - the CFPreferences functions
// Arguments of the form "-key value" go to the argument domain.
#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <string.h>

static const char *text(id o) {
    if (o == nil) return "nil";
    return [[o description] UTF8String];
}

static NSString *prefsFile(NSString *domain) {
    NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)[0];
    return [[[lib stringByAppendingPathComponent:@"Preferences"] stringByAppendingPathComponent:domain]
        stringByAppendingPathExtension:@"plist"];
}

static NSDictionary *everyType(void) {
    return @{
        @"string" : @"caf\u00e9",
        @"int" : @42,
        @"negative" : @(-7),
        @"double" : @2.5,
        @"bool" : @YES,
        @"date" : [NSDate dateWithTimeIntervalSinceReferenceDate:123456789.5],
        @"data" : [NSData dataWithBytes:"\x00\x01\xff" length:3],
        @"array" : @[ @"a", @1, @[ @"nested" ] ],
        @"dict" : @{@"k" : @"v", @"n" : @{@"deep" : @YES}},
    };
}

static void writeMode(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    printf("same object %d\n", d == [NSUserDefaults standardUserDefaults]);
    NSString *domain = [[NSProcessInfo processInfo] processName];

    // The registration domain: the lowest precedence, never written.
    [d registerDefaults:@{@"reg" : @"registered", @"shadowed" : @"registration", @"regnum" : @5}];
    [d registerDefaults:@{@"reg2" : @"second"}];
    printf("registered %s %s %ld\n", text([d objectForKey:@"reg"]), text([d objectForKey:@"reg2"]), (long)[d integerForKey:@"regnum"]);

    // Every type, written and read back.
    NSDictionary *all = everyType();
    for (NSString *k in [[all allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        [d setObject:all[k] forKey:k];
        printf("set %s equal %d\n", [k UTF8String], [[d objectForKey:k] isEqual:all[k]]);
    }
    [d setObject:@"persistent" forKey:@"shadowed"];
    printf("shadowed %s\n", text([d objectForKey:@"shadowed"]));
    // Written at once (no -synchronize): the file already has it.
    NSDictionary *early = [NSDictionary dictionaryWithContentsOfFile:prefsFile(domain)];
    printf("written at once %s\n", text(early[@"shadowed"]));

    // The typed getters, with values of other types.
    printf("stringForKey int %s\n", text([d stringForKey:@"int"]));
    printf("stringForKey bool %s\n", text([d stringForKey:@"bool"]));
    printf("stringForKey array %s\n", text([d stringForKey:@"array"]));
    printf("arrayForKey string %s\n", text([d arrayForKey:@"string"]));
    printf("arrayForKey array %lu\n", (unsigned long)[[d arrayForKey:@"array"] count]);
    printf("dictionaryForKey %lu %s\n", (unsigned long)[[d dictionaryForKey:@"dict"] count], text([d dictionaryForKey:@"int"]));
    printf("dataForKey %lu %s\n", (unsigned long)[[d dataForKey:@"data"] length], text([d dataForKey:@"string"]));
    printf("stringArrayForKey mixed %s\n", text([d stringArrayForKey:@"array"]));
    [d setObject:@[ @"x", @"y" ] forKey:@"strings"];
    printf("stringArrayForKey %s\n", [[[d stringArrayForKey:@"strings"] componentsJoinedByString:@","] UTF8String]);
    printf("integerForKey %ld %ld %ld %ld\n", (long)[d integerForKey:@"int"], (long)[d integerForKey:@"double"],
           (long)[d integerForKey:@"missing"], (long)[d integerForKey:@"array"]);
    printf("doubleForKey %g %g %g\n", [d doubleForKey:@"double"], [d doubleForKey:@"int"], [d doubleForKey:@"missing"]);
    printf("floatForKey %g\n", (double)[d floatForKey:@"double"]);
    printf("boolForKey %d %d %d %d\n", [d boolForKey:@"bool"], [d boolForKey:@"int"], [d boolForKey:@"missing"], [d boolForKey:@"array"]);
    [d setObject:@"YES" forKey:@"yes"];
    [d setObject:@"no" forKey:@"no"];
    [d setObject:@"17" forKey:@"seventeen"];
    [d setObject:@"2.25" forKey:@"quarter"];
    printf("strings as values %d %d %ld %g\n", [d boolForKey:@"yes"], [d boolForKey:@"no"], (long)[d integerForKey:@"seventeen"],
           [d doubleForKey:@"quarter"]);

    // The scalar setters.
    [d setInteger:-12 forKey:@"setInteger"];
    [d setDouble:0.125 forKey:@"setDouble"];
    [d setFloat:1.5f forKey:@"setFloat"];
    [d setBool:YES forKey:@"setBool"];
    printf("setters %s %s %s %s\n", text([d objectForKey:@"setInteger"]), text([d objectForKey:@"setDouble"]),
           text([d objectForKey:@"setFloat"]), text([d objectForKey:@"setBool"]));

    // A stored value is a copy: changing the original afterwards does not
    // change it, and it comes back immutable.
    NSMutableArray *m = [NSMutableArray arrayWithObject:@"one"];
    [d setObject:m forKey:@"copied"];
    [m addObject:@"two"];
    id back = [d objectForKey:@"copied"];
    printf("copied %lu", (unsigned long)[back count]);
    @try {
        [back addObject:@"three"];
        printf(" mutable\n");
    } @catch (NSException *x) {
        printf(" immutable\n");
    }

    // Removing, and setting nil.
    [d setObject:@"gone" forKey:@"removeMe"];
    [d removeObjectForKey:@"removeMe"];
    [d setObject:@"gone" forKey:@"nilMe"];
    [d setObject:nil forKey:@"nilMe"];
    printf("removed %s %s\n", text([d objectForKey:@"removeMe"]), text([d objectForKey:@"nilMe"]));
    [d removeObjectForKey:@"reg"];
    printf("removing a registered key %s\n", text([d objectForKey:@"reg"]));

    // Values that are not property lists are refused.
    NSArray *refused = @[ [[NSObject alloc] init], @[ [NSNull null] ], @{@"k" : [NSURL URLWithString:@"http://example.com/"]}, @{@1 : @"number key"} ];
    for (id v in refused) {
        @try {
            [d setObject:v forKey:@"bad"];
            printf("refused: no exception\n");
        } @catch (NSException *x) {
            printf("refused %s %d\n", [[x name] UTF8String], [[x reason] hasPrefix:@"Attempt to insert non-property list object"]);
        }
    }
    printf("bad %s\n", text([d objectForKey:@"bad"]));
    @try {
        [d setPersistentDomain:@{@"ok" : @1, @"bad" : [[NSObject alloc] init]} forName:@"org.quasar.test.refused"];
        printf("refused domain: no exception\n");
    } @catch (NSException *x) {
        printf("refused domain %s %s\n", [[x name] UTF8String], text([d persistentDomainForName:@"org.quasar.test.refused"]));
    }

    // The argument domain comes first.
    [d setObject:@"persistent" forKey:@"argString"];
    printf("arguments %s %s %s %s %s\n", text([d objectForKey:@"argString"]), text([d objectForKey:@"argNumber"]),
           [[[d arrayForKey:@"argArray"] componentsJoinedByString:@"+"] UTF8String],
           text([[d dictionaryForKey:@"argDict"] objectForKey:@"k"]), text([d objectForKey:@"argBad"]));
    printf("argument integer %ld bool %d\n", (long)[d integerForKey:@"argNumber"], [d boolForKey:@"argBool"]);
    NSDictionary *args = [d volatileDomainForName:NSArgumentDomain];
    printf("argument domain %lu\n", (unsigned long)[args count]);

    // Suites: another domain searched after the application's.
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"org.quasar.test.suite"];
    [suite setObject:@"from suite" forKey:@"suiteKey"];
    [suite setObject:@"suite" forKey:@"shadowed"];
    printf("suite before %s\n", text([d objectForKey:@"suiteKey"]));
    [d addSuiteNamed:@"org.quasar.test.suite"];
    printf("suite added %s %s\n", text([d objectForKey:@"suiteKey"]), text([d objectForKey:@"shadowed"]));
    [d removeSuiteNamed:@"org.quasar.test.suite"];
    printf("suite removed %s\n", text([d objectForKey:@"suiteKey"]));
    printf("suite sees %s %s\n", text([suite objectForKey:@"suiteKey"]), text([suite objectForKey:@"int"]));
    printf("suite named global %s\n", text([[NSUserDefaults alloc] initWithSuiteName:NSGlobalDomain]));

    // The global domain, below the application's.
    [d setPersistentDomain:@{@"globalKey" : @"global", @"shadowed" : @"global"} forName:NSGlobalDomain];
    printf("global %s %s %s\n", text([d objectForKey:@"globalKey"]), text([suite objectForKey:@"globalKey"]),
           text([d objectForKey:@"shadowed"]));

    // Volatile domains.
    [d setVolatileDomain:@{@"v" : @1} forName:@"Mine"];
    NSArray *names = [[d volatileDomainNames] sortedArrayUsingSelector:@selector(compare:)];
    printf("volatile %s %s %s\n", [[names componentsJoinedByString:@","] UTF8String],
           text([[d volatileDomainForName:@"Mine"] objectForKey:@"v"]), text([d objectForKey:@"v"]));
    @try {
        [d setVolatileDomain:@{} forName:@"Mine"];
        printf("volatile twice: no exception\n");
    } @catch (NSException *x) {
        printf("volatile twice %s\n", [[x name] UTF8String]);
    }
    [d removeVolatileDomainForName:@"Mine"];
    printf("volatile removed %s\n", text([d volatileDomainForName:@"Mine"]));

    // Persistent domains.
    NSDictionary *mine = [d persistentDomainForName:domain];
    printf("persistent %d %s %s\n", mine != nil, text(mine[@"string"]), text(mine[@"reg2"]));
    [d setPersistentDomain:@{@"a" : @1, @"b" : @2} forName:@"org.quasar.test.other"];
    [d setPersistentDomain:@{@"b" : @3} forName:@"org.quasar.test.other"];
    printf("other %s\n", text([d persistentDomainForName:@"org.quasar.test.other"]));
    [d removePersistentDomainForName:@"org.quasar.test.other"];
    printf("other removed %s %d\n", text([d persistentDomainForName:@"org.quasar.test.other"]),
           [[NSFileManager defaultManager] fileExistsAtPath:prefsFile(@"org.quasar.test.other")]);

    // dictionaryRepresentation: every domain of the search list.
    NSDictionary *rep = [d dictionaryRepresentation];
    printf("representation %s %s %s %s\n", text(rep[@"reg2"]), text(rep[@"int"]), text(rep[@"globalKey"]), text(rep[@"argString"]));
    printf("forced %d %d\n", [d objectIsForcedForKey:@"int"], [d objectIsForcedForKey:@"int" inDomain:domain]);
    printf("synchronize %d\n", [d synchronize]);

    // The file: a binary property list holding the domain.
    NSData *file = [NSData dataWithContentsOfFile:prefsFile(domain)];
    NSPropertyListFormat format = 0;
    NSDictionary *onDisk = [NSPropertyListSerialization propertyListWithData:file options:0 format:&format error:nil];
    printf("file format %lu string %s reg2 %s\n", (unsigned long)format, text(onDisk[@"string"]), text(onDisk[@"reg2"]));
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:prefsFile(domain) error:nil];
    printf("file permissions %lo\n", (unsigned long)[attrs[NSFilePosixPermissions] unsignedLongValue]);

    // Left unsynchronized: written when the process exits.
    CFPreferencesSetAppValue(CFSTR("atExit"), CFSTR("written at exit"), kCFPreferencesCurrentApplication);
}

static void readMode(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSDictionary *all = everyType();
    int same = 0;
    for (NSString *k in all) same += [[d objectForKey:k] isEqual:all[k]];
    printf("after restart %d of %lu\n", same, (unsigned long)[all count]);
    printf("restart %s %s %s %s\n", text([d objectForKey:@"atExit"]), text([d objectForKey:@"reg2"]), text([d objectForKey:@"globalKey"]),
           text([d objectForKey:@"setInteger"]));
    [d removeObjectForKey:@"atExit"];
    printf("removed %s\n", text([d objectForKey:@"atExit"]));
}

static void raceMode(const char *prefix) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    for (int i = 0; i < 40; i++) [d setInteger:i forKey:[NSString stringWithFormat:@"%s%d", prefix, i]];
    printf("race %s done\n", prefix);
}

static void countMode(void) {
    NSDictionary *mine = [[NSUserDefaults standardUserDefaults] persistentDomainForName:[[NSProcessInfo processInfo] processName]];
    int n = 0, right = 0;
    for (NSString *k in mine) {
        if ([k hasPrefix:@"A"] || [k hasPrefix:@"B"]) {
            n++;
            right += [mine[k] integerValue] == [[k substringFromIndex:1] integerValue];
        }
    }
    printf("race keys %d right %d\n", n, right);
}

static void corruptMode(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    printf("corrupt %s\n", text([d objectForKey:@"int"]));
    [d setObject:@"fresh" forKey:@"after"];
    NSData *file = [NSData dataWithContentsOfFile:prefsFile([[NSProcessInfo processInfo] processName])];
    NSDictionary *onDisk = [NSPropertyListSerialization propertyListWithData:file options:0 format:NULL error:nil];
    printf("replaced %s\n", text(onDisk));
}

static void cfMode(void) {
    CFStringRef app = CFSTR("org.quasar.test.cf");
    CFPreferencesSetAppValue(CFSTR("n"), (__bridge CFNumberRef)@12, app);
    CFPreferencesSetAppValue(CFSTR("s"), CFSTR("-3"), app);
    CFPreferencesSetAppValue(CFSTR("t"), CFSTR("true"), app);
    CFPreferencesSetAppValue(CFSTR("x"), CFSTR("maybe"), app);
    Boolean valid = 9;
    long n = CFPreferencesGetAppIntegerValue(CFSTR("n"), app, &valid);
    printf("integer n %ld %d\n", n, valid);
    n = CFPreferencesGetAppIntegerValue(CFSTR("s"), app, &valid);
    printf("integer s %ld %d\n", n, valid);
    n = CFPreferencesGetAppIntegerValue(CFSTR("x"), app, &valid);
    printf("integer x %ld %d\n", n, valid);
    n = CFPreferencesGetAppIntegerValue(CFSTR("missing"), app, &valid);
    printf("integer missing %ld %d\n", n, valid);
    int b = CFPreferencesGetAppBooleanValue(CFSTR("t"), app, &valid);
    printf("boolean t %d %d\n", b, valid);
    b = CFPreferencesGetAppBooleanValue(CFSTR("x"), app, &valid);
    printf("boolean x %d %d\n", b, valid);
    b = CFPreferencesGetAppBooleanValue(CFSTR("n"), app, NULL);
    printf("boolean n %d\n", b);
    printf("not written yet %d\n", [[NSFileManager defaultManager] fileExistsAtPath:prefsFile(@"org.quasar.test.cf")]);
    printf("synchronize %d\n", CFPreferencesAppSynchronize(app));
    printf("written %d\n", [[NSFileManager defaultManager] fileExistsAtPath:prefsFile(@"org.quasar.test.cf")]);
    CFArrayRef keys = CFPreferencesCopyKeyList(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSArray *sorted = [(__bridge NSArray *)keys sortedArrayUsingSelector:@selector(compare:)];
    printf("keys %s\n", [[sorted componentsJoinedByString:@","] UTF8String]);
    CFRelease(keys);
    printf("no keys %d\n", CFPreferencesCopyKeyList(CFSTR("org.quasar.test.empty"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost) == NULL);
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)@{@"m1" : @1, @"m2" : @2}, (__bridge CFArrayRef)@[ @"x", @"t" ], app,
                             kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFDictionaryRef some = CFPreferencesCopyMultiple((__bridge CFArrayRef)@[ @"m1", @"x", @"n" ], app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    printf("multiple %ld %s\n", (long)CFDictionaryGetCount(some), text([(__bridge NSDictionary *)some objectForKey:@"m1"]));
    CFRelease(some);
    printf("synchronize %d\n", CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    CFPropertyListRef v = CFPreferencesCopyValue(CFSTR("m2"), app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    printf("copy value %s\n", text((__bridge id)v));
    CFRelease(v);
    // Another writer changes the file (here: this process, behind CF's
    // back): the change is read without synchronizing, and a later write
    // keeps it.
    NSMutableDictionary *outside = [NSMutableDictionary dictionaryWithContentsOfFile:prefsFile(@"org.quasar.test.cf")];
    outside[@"ext"] = @"external";
    [outside writeToFile:prefsFile(@"org.quasar.test.cf") atomically:YES];
    CFPropertyListRef ev = CFPreferencesCopyAppValue(CFSTR("ext"), app);
    printf("outside change %s\n", text((__bridge id)ev));
    if (ev) CFRelease(ev);
    outside[@"ext2"] = @"second";
    [outside writeToFile:prefsFile(@"org.quasar.test.cf") atomically:YES];
    CFPreferencesSetAppValue(CFSTR("mine"), CFSTR("after"), app);
    CFPreferencesAppSynchronize(app);
    NSDictionary *merged = [NSDictionary dictionaryWithContentsOfFile:prefsFile(@"org.quasar.test.cf")];
    printf("merged %s %s %s\n", text(merged[@"ext"]), text(merged[@"ext2"]), text(merged[@"mine"]));
    // The current host: a ByHost file.
    CFPreferencesSetValue(CFSTR("h"), CFSTR("host"), app, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost);
    printf("host synchronize %d\n", CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost));
    NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)[0];
    NSArray *byHost = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[lib stringByAppendingPathComponent:@"Preferences/ByHost"] error:nil];
    printf("by host %lu %d\n", (unsigned long)[byHost count], [byHost count] == 1 && [byHost[0] hasPrefix:@"org.quasar.test.cf."]);
    CFPropertyListRef hv = CFPreferencesCopyAppValue(CFSTR("h"), app);
    printf("host value found %s\n", text((__bridge id)hv));
    if (hv) CFRelease(hv);
    // Any user: kept in memory; synchronizing changes fails.
    CFPreferencesSetValue(CFSTR("u"), CFSTR("any"), app, kCFPreferencesAnyUser, kCFPreferencesAnyHost);
    CFPropertyListRef uv = CFPreferencesCopyAppValue(CFSTR("u"), app);
    printf("any user %s %d\n", text((__bridge id)uv), CFPreferencesSynchronize(app, kCFPreferencesAnyUser, kCFPreferencesAnyHost));
    if (uv) CFRelease(uv);
    // Not property lists, and NULL keys: ignored.
    CFPreferencesSetAppValue(CFSTR("bad"), (__bridge CFTypeRef)[[NSObject alloc] init], app);
    CFPreferencesSetAppValue(NULL, CFSTR("v"), app);
    printf("bad %d\n", CFPreferencesCopyAppValue(CFSTR("bad"), app) == NULL);
    printf("forced %d\n", CFPreferencesAppValueIsForced(CFSTR("n"), app));
    // Absolute paths name the file.
    NSString *abs = [NSTemporaryDirectory() stringByAppendingPathComponent:@"quasar-defaults-abs"];
    [[NSFileManager defaultManager] removeItemAtPath:[abs stringByAppendingPathExtension:@"plist"] error:nil];
    CFPreferencesSetAppValue(CFSTR("p"), CFSTR("path"), (__bridge CFStringRef)abs);
    printf("absolute %d %d\n", CFPreferencesAppSynchronize((__bridge CFStringRef)abs),
           [[NSFileManager defaultManager] fileExistsAtPath:[abs stringByAppendingPathExtension:@"plist"]]);
    [[NSFileManager defaultManager] removeItemAtPath:[abs stringByAppendingPathExtension:@"plist"] error:nil];
    // A name that would leave the directory is kept in memory.
    CFPreferencesSetAppValue(CFSTR("e"), CFSTR("escape"), CFSTR("../escape"));
    printf("escape %d %d\n", CFPreferencesAppSynchronize(CFSTR("../escape")),
           [[NSFileManager defaultManager] fileExistsAtPath:[lib stringByAppendingPathComponent:@"escape.plist"]]);
}

// NSUserDefaultsDidChangeNotification (A11b): posted, with the defaults
// as its object, for a value set or removed and for a persistent or
// volatile domain set or removed; not for registered defaults, and not
// for another defaults object's changes when observing this one.
static int NOTES = 0;
static void notifyMode(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSUserDefaults *other = [[NSUserDefaults alloc] initWithSuiteName:@"quasar.notify.other"];
    __block id seen = nil;
    id token = [[NSNotificationCenter defaultCenter] addObserverForName:NSUserDefaultsDidChangeNotification
                                                                 object:d
                                                                  queue:nil
                                                             usingBlock:^(NSNotification *n) {
                                                               NOTES++;
                                                               seen = n.object;
                                                             }];
    printf("the name: %s\n", [NSUserDefaultsDidChangeNotification UTF8String]);
    [d registerDefaults:@{@"n.reg" : @1}];
    printf("registerDefaults: %d\n", NOTES);
    [d setObject:@"v" forKey:@"n.key"];
    printf("setObject:forKey: %d, object is the defaults %d\n", NOTES, seen == d);
    [d setInteger:3 forKey:@"n.int"];
    printf("setInteger:forKey: %d\n", NOTES);
    [d removeObjectForKey:@"n.key"];
    [d removeObjectForKey:@"n.int"];
    printf("removeObjectForKey: %d\n", NOTES);
    [d setVolatileDomain:@{@"x" : @1} forName:@"quasar.notify.volatile"];
    [d removeVolatileDomainForName:@"quasar.notify.volatile"];
    printf("volatile domain set and removed: %d\n", NOTES);
    [d setPersistentDomain:@{@"y" : @2} forName:@"quasar.notify.persistent"];
    [d removePersistentDomainForName:@"quasar.notify.persistent"];
    printf("persistent domain set and removed: %d\n", NOTES);
    [other setObject:@"o" forKey:@"n.other"];
    printf("another defaults object: %d\n", NOTES);
    [other removeObjectForKey:@"n.other"];
    [[NSNotificationCenter defaultCenter] removeObserver:token];
    [d setObject:@"after" forKey:@"n.after"];
    [d removeObjectForKey:@"n.after"];
    printf("after removing the observer: %d\n", NOTES);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *mode = argc > 1 ? argv[1] : "";
        if (strcmp(mode, "write") == 0) writeMode();
        else if (strcmp(mode, "read") == 0) readMode();
        else if (strcmp(mode, "race") == 0 && argc > 2) raceMode(argv[2]);
        else if (strcmp(mode, "count") == 0) countMode();
        else if (strcmp(mode, "corrupt") == 0) corruptMode();
        else if (strcmp(mode, "cf") == 0) cfMode();
        else if (strcmp(mode, "notify") == 0) notifyMode();
        else {
            printf("unknown mode\n");
            return 2;
        }
    }
    return 0;
}
