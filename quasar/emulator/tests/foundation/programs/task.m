/* NSTask and NSPipe (docs/FOUNDATION.md F7d, FD-10). */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static NSString *text(NSData *d) { return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]; }
static NSString *oneLine(NSString *s) { return [s stringByReplacingOccurrencesOfString:@"\n" withString:@"|"]; }
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s: %s\n", what, e.name.UTF8String, e.reason.UTF8String);
    }
}
/* Runs path with args, its output through a pipe. */
static NSTask *run(NSString *path, NSArray *args, NSString **out) {
    NSTask *t = [[NSTask alloc] init];
    t.launchPath = path;
    t.arguments = args;
    NSPipe *p = [NSPipe pipe];
    t.standardOutput = p;
    [t launch];
    NSData *d = [p.fileHandleForReading readDataToEndOfFile];
    [t waitUntilExit];
    if (out) *out = text(d);
    return t;
}

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "child") == 0) {
        printf("child of Quasar: %s\n", argc > 2 ? argv[2] : "-");
        return 7;
    }
    @autoreleasepool {
        NSString *out = nil;
        NSTask *t = run(@"/bin/echo", @[@"hello", @"two words", @"é"], &out);
        printf("echo: [%s] status %d reason %ld running %d\n", oneLine(out).UTF8String, t.terminationStatus, (long)t.terminationReason, t.running);
        t = run(@"/bin/sh", @[@"-c", @"exit 3"], &out);
        printf("exit 3: status %d reason %ld\n", t.terminationStatus, (long)t.terminationReason);
        t = run(@"/bin/sh", @[@"-c", @"exit 255"], &out);
        printf("exit 255: status %d\n", t.terminationStatus);

        /* The environment: the task's only, or this process's. */
        NSTask *e = [[NSTask alloc] init];
        e.launchPath = @"/usr/bin/env";
        e.environment = @{@"FOO": @"bar", @"N": @"1"};
        NSPipe *ep = [NSPipe pipe];
        e.standardOutput = ep;
        [e launch];
        NSArray *lines = [[text([ep.fileHandleForReading readDataToEndOfFile]) componentsSeparatedByString:@"\n"] sortedArrayUsingSelector:@selector(compare:)];
        [e waitUntilExit];
        printf("environment: %s\n", [lines componentsJoinedByString:@","].UTF8String);
        run(@"/usr/bin/env", @[], &out);
        NSUInteger envLines = [[out componentsSeparatedByString:@"\n"] count] - 1;
        NSUInteger mine = [[[NSProcessInfo processInfo] environment] count];
        printf("inherited environment: not empty %d, as many variables as this process %d\n", envLines > 0, envLines == mine);

        /* Input, output and error. */
        NSTask *c = [[NSTask alloc] init];
        c.launchPath = @"/bin/cat";
        NSPipe *in = [NSPipe pipe], *cout = [NSPipe pipe];
        c.standardInput = in;
        c.standardOutput = cout;
        [c launch];
        raises("the child's end of the input pipe, here", ^{ (void)[in.fileHandleForReading readDataOfLength:1]; });
        raises("the child's end of the output pipe, here", ^{ [cout.fileHandleForWriting writeData:[NSData data]]; });
        [in.fileHandleForWriting writeData:[@"through cat\nsecond line" dataUsingEncoding:NSUTF8StringEncoding]];
        [in.fileHandleForWriting closeFile];
        printf("cat: [%s]\n", oneLine(text([cout.fileHandleForReading readDataToEndOfFile])).UTF8String);
        [c waitUntilExit];
        NSTask *s = [[NSTask alloc] init];
        s.launchPath = @"/bin/sh";
        s.arguments = @[@"-c", @"echo out; echo err 1>&2; echo out2"];
        NSPipe *so = [NSPipe pipe], *se = [NSPipe pipe];
        s.standardOutput = so;
        s.standardError = se;
        [s launch];
        NSString *o1 = text([so.fileHandleForReading readDataToEndOfFile]);
        NSString *e1 = text([se.fileHandleForReading readDataToEndOfFile]);
        [s waitUntilExit];
        printf("separate: out [%s] err [%s]\n", oneLine(o1).UTF8String, oneLine(e1).UTF8String);
        NSTask *both = [[NSTask alloc] init];
        both.launchPath = @"/bin/sh";
        both.arguments = @[@"-c", @"echo a; echo b 1>&2"];
        NSPipe *bp = [NSPipe pipe];
        both.standardOutput = bp;
        both.standardError = bp;
        [both launch];
        NSArray *bl = [[text([bp.fileHandleForReading readDataToEndOfFile]) componentsSeparatedByString:@"\n"] sortedArrayUsingSelector:@selector(compare:)];
        [both waitUntilExit];
        printf("one pipe for both: %s\n", [bl componentsJoinedByString:@","].UTF8String);
        NSTask *nul = [[NSTask alloc] init];
        nul.launchPath = @"/bin/echo";
        nul.arguments = @[@"to the null device"];
        nul.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        [nul launch];
        [nul waitUntilExit];
        printf("null device: status %d\n", nul.terminationStatus);
        t = run(@"/bin/sh", @[@"-c", @"head -c 300000 /dev/zero"], &out);
        printf("large output: %lu bytes\n", (unsigned long)out.length);

        /* The working directory. */
        NSTask *w = [[NSTask alloc] init];
        w.launchPath = @"/bin/pwd";
        w.currentDirectoryPath = @"/tmp";
        NSPipe *wp = [NSPipe pipe];
        w.standardOutput = wp;
        [w launch];
        printf("working directory: %s", text([wp.fileHandleForReading readDataToEndOfFile]).UTF8String);
        [w waitUntilExit];
        printf("  as a URL: %s\n", w.currentDirectoryURL.path.UTF8String);

        /* Signals. */
        NSTask *sl = [[NSTask alloc] init];
        sl.launchPath = @"/bin/sleep";
        sl.arguments = @[@"30"];
        [sl launch];
        printf("sleep: running %d, pid positive %d\n", sl.running, sl.processIdentifier > 0);
        raises("status while running", ^{ (void)sl.terminationStatus; });
        printf("  suspend %d, resume %d\n", [sl suspend], [sl resume]);
        [sl terminate];
        [sl waitUntilExit];
        printf("  terminated: status %d reason %ld running %d\n", sl.terminationStatus, (long)sl.terminationReason, sl.running);
        printf("  signals after the end: suspend %d\n", [sl suspend]);
        NSTask *si = [[NSTask alloc] init];
        si.launchPath = @"/bin/sleep";
        si.arguments = @[@"30"];
        [si launch];
        [si interrupt];
        [si waitUntilExit];
        printf("  interrupted: status %d reason %ld\n", si.terminationStatus, (long)si.terminationReason);
        t = run(@"/bin/sh", @[@"-c", @"kill -KILL $$"], &out);
        printf("  killed itself: status %d reason %ld\n", t.terminationStatus, (long)t.terminationReason);

        /* The termination handler and notification. */
        __block int handled = -1;
        __block int notified = 0;
        id obs = [[NSNotificationCenter defaultCenter] addObserverForName:NSTaskDidTerminateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            notified++;
        }];
        NSTask *h = [[NSTask alloc] init];
        h.launchPath = @"/bin/sh";
        h.arguments = @[@"-c", @"exit 5"];
        h.terminationHandler = ^(NSTask *task) { handled = task.terminationStatus; };
        [h launch];
        [h waitUntilExit];
        for (int i = 0; i < 100 && (handled < 0 || notified == 0); i++)
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        printf("handler saw %d, notifications %d, name %s\n", handled, notified > 0, NSTaskDidTerminateNotification.UTF8String);
        [[NSNotificationCenter defaultCenter] removeObserver:obs];

        /* Class methods. */
        NSTask *lt = [NSTask launchedTaskWithLaunchPath:@"/bin/true" arguments:@[]];
        [lt waitUntilExit];
        printf("launchedTaskWithLaunchPath: status %d\n", lt.terminationStatus);
        __block int uh = -1;
        NSError *err = nil;
        NSTask *ut = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/bin/false"] arguments:@[] error:&err terminationHandler:^(NSTask *x) { uh = x.terminationStatus; }];
        [ut waitUntilExit];
        for (int i = 0; i < 100 && uh < 0; i++) [NSThread sleepForTimeInterval:0.01];
        printf("launchedTaskWithExecutableURL: status %d, handler %d, URL %s\n", ut.terminationStatus, uh, ut.executableURL.path.UTF8String);
        err = nil;
        NSTask *bad = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/no/such/program"] arguments:@[] error:&err terminationHandler:nil];
        printf("  missing: task %s, error %s %ld\n", bad ? "made" : "nil", err.domain.UTF8String, (long)err.code);

        /* A Mach-O program runs through Quasar. */
        NSString *me = [NSString stringWithUTF8String:argv[0]];
        if (![me isAbsolutePath]) me = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:me];
        t = run(me, @[@"child", @"an argument"], &out);
        printf("Mach-O: [%s] status %d\n", oneLine(out).UTF8String, t.terminationStatus);

        printf("refusals:\n");
        NSTask *m = [[NSTask alloc] init];
        m.launchPath = @"/no/such/program";
        raises("  missing program", ^{ [m launch]; });
        NSError *le = nil;
        BOOL ok = [m launchAndReturnError:&le];
        printf("  missing program, error return: %d %s %ld path %s\n", ok, le.domain.UTF8String, (long)le.code, [le.userInfo[@"NSFilePath"] UTF8String]);
        NSTask *nx = [[NSTask alloc] init];
        nx.launchPath = @"/etc/passwd";
        le = nil;
        ok = [nx launchAndReturnError:&le];
        printf("  not executable: %d %s %ld\n", ok, le.domain.UTF8String, (long)le.code);
        NSTask *dir = [[NSTask alloc] init];
        dir.launchPath = @"/tmp";
        le = nil;
        ok = [dir launchAndReturnError:&le];
        printf("  a directory: %d %s %ld\n", ok, le.domain.UTF8String, (long)le.code);
        NSTask *nop = [[NSTask alloc] init];
        raises("  no launch path", ^{ [nop launch]; });
        NSTask *cw = [[NSTask alloc] init];
        cw.launchPath = @"/bin/true";
        cw.currentDirectoryPath = @"/no/such/directory";
        raises("  missing working directory", ^{ [cw launch]; });
        raises("  launched twice", ^{ [lt launch]; });
        raises("  terminate before launch", ^{ [nop terminate]; });
        raises("  wait before launch", ^{ [nop waitUntilExit]; });
        NSTask *na = [[NSTask alloc] init];
        na.launchPath = @"/bin/echo";
        na.arguments = (NSArray *)@[@1];
        raises("  a number as an argument", ^{ [na launch]; });
        raises("  a string as standard output", ^{ na.standardOutput = @"x"; });
        raises("  changing a launched task", ^{ lt.arguments = @[@"x"]; });
        printf("  defaults: arguments %lu, environment %s, path %s, qos %ld\n", (unsigned long)nop.arguments.count,
               nop.environment ? "set" : "nil", nop.launchPath ? "set" : "nil", (long)nop.qualityOfService);
    }
    return 0;
}
