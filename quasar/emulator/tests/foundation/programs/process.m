/* NSProcessInfo (docs/FOUNDATION.md F2d, FD-9), built with -fobjc-arc.
 * tests/foundation/run.sh runs it with known arguments and environment and
 * compares what it reports with what the host reports (the host's values
 * are passed in the environment: HOST_NAME, HOST_CPUS, HOST_MEMORY,
 * HOST_UPTIME, WANT_VERSION). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <Foundation/Foundation.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        NSProcessInfo *p = NSProcessInfo.processInfo;
        printf("shared %d\n", p == [NSProcessInfo processInfo]);
        NSArray *args = p.arguments;
        printf("arguments %lu", (unsigned long)args.count);
        for (NSUInteger i = 1; i < args.count; i++) printf(" [%s]", [args[i] UTF8String]);
        printf("\nargv[0] matches %d name %s\n", strcmp([args[0] UTF8String], argv[0]) == 0, p.processName.UTF8String);
        NSDictionary *env = p.environment;
        printf("environment %s %s missing %d\n", [env[@"QUASAR_TEST_A"] UTF8String], [env[@"QUASAR_TEST_EQ"] UTF8String],
               env[@"QUASAR_TEST_UNSET"] == nil);
        setenv("QUASAR_TEST_LATER", "set by the program", 1);
        printf("live %s\n", [p.environment[@"QUASAR_TEST_LATER"] UTF8String]);
        printf("pid %d\n", p.processIdentifier == getpid());
        NSString *u1 = p.globallyUniqueString, *u2 = p.globallyUniqueString;
        printf("unique %d length ok %d\n", ![u1 isEqualToString:u2], u1.length > 36);
        printf("host %d\n", [p.hostName isEqualToString:@(getenv("HOST_NAME"))]);
        printf("cpus %d %d memory %d\n", p.processorCount == (NSUInteger)atol(getenv("HOST_CPUS")),
               p.activeProcessorCount == p.processorCount, p.physicalMemory == strtoull(getenv("HOST_MEMORY"), NULL, 10));
        double up = atof(getenv("HOST_UPTIME"));
        printf("uptime %d\n", p.systemUptime >= up && p.systemUptime < up + 60);
        NSOperatingSystemVersion v = p.operatingSystemVersion;
        char want[32];
        snprintf(want, sizeof want, "%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion);
        printf("version %s matches %d string %s\n", want, strcmp(want, getenv("WANT_VERSION")) == 0, p.operatingSystemVersionString.UTF8String);
        NSOperatingSystemVersion same = v, older = {10, 15, 7}, newer = {v.majorVersion, v.minorVersion + 1, 0},
                                 patch = {v.majorVersion, v.minorVersion, v.patchVersion + 1};
        printf("at least same %d older %d newer %d patch %d\n", [p isOperatingSystemAtLeastVersion:same],
               [p isOperatingSystemAtLeastVersion:older], [p isOperatingSystemAtLeastVersion:newer],
               [p isOperatingSystemAtLeastVersion:patch]);
        printf("system %lu %s thermal %ld low power %d catalyst %d\n", (unsigned long)p.operatingSystem, p.operatingSystemName.UTF8String,
               (long)p.thermalState, p.lowPowerModeEnabled, p.macCatalystApp);
        p.processName = @"renamed";
        printf("renamed %s\n", p.processName.UTF8String);
        @try {
            p.processName = (NSString *)nil;
            printf("nil name: no exception\n");
        } @catch (NSException *e) {
            printf("nil name: %s\n", e.name.UTF8String);
        }
    }
    return 0;
}
