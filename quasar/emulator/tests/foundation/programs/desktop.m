// Foundation's desktop-service classes and background reading
// (docs/REAL_APPLICATIONS.md R4c, RD-10): -[NSFileHandle
// readInBackgroundAndNotify] and ...ForModes: on a pipe (data, a second
// call while pending, end of file, another mode, a read error, a closed
// handle), NSUserNotificationCenter (delivery, the delegate, removal, a
// wrong argument), NSAppleEventManager (handlers kept, replaced, removed,
// never called) and NSURLRequest (URL, copy, a wrong argument).
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>

static void say(NSString *s) { printf("%s\n", s.UTF8String); }

@interface Reader : NSObject
@property NSMutableArray *got;
@end
@implementation Reader
- (instancetype)init {
    if (self = [super init]) _got = [NSMutableArray array];
    return self;
}
- (void)read:(NSNotification *)n {
    NSData *d = n.userInfo[NSFileHandleNotificationDataItem];
    NSNumber *e = n.userInfo[@"NSFileHandleError"];
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    [_got addObject:[NSString stringWithFormat:@"%@ [%@]%@", [n.name isEqual:NSFileHandleReadCompletionNotification] ? @"read" : n.name, s,
                                                 e ? [NSString stringWithFormat:@" error %@", e] : @""]];
}
@end

static void spin(NSString *mode, double seconds) {
    [[NSRunLoop currentRunLoop] runMode:mode beforeDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void background(void) {
    say(@"-- background reads");
    say([NSString stringWithFormat:@"names: %@ %@", NSFileHandleReadCompletionNotification, NSFileHandleNotificationDataItem]);
    Reader *r = [Reader new];
    NSPipe *p = [NSPipe pipe];
    NSFileHandle *h = p.fileHandleForReading;
    [[NSNotificationCenter defaultCenter] addObserver:r selector:@selector(read:) name:NSFileHandleReadCompletionNotification object:h];
    [p.fileHandleForWriting writeData:[@"abc" dataUsingEncoding:NSUTF8StringEncoding]];
    [h readInBackgroundAndNotify];
    [h readInBackgroundAndNotify];   // pending: changes nothing
    say([NSString stringWithFormat:@"before the run loop: %lu", (unsigned long)r.got.count]);
    spin(NSDefaultRunLoopMode, 2);
    say([NSString stringWithFormat:@"after: %@", [r.got componentsJoinedByString:@"; "]]);
    // Nothing is read without another call.
    [p.fileHandleForWriting writeData:[@"def" dataUsingEncoding:NSUTF8StringEncoding]];
    spin(NSDefaultRunLoopMode, 0.2);
    say([NSString stringWithFormat:@"without a call: %lu", (unsigned long)r.got.count]);
    // Another mode: not read in the default mode, read in that mode.
    [h readInBackgroundAndNotifyForModes:@[ @"QuasarTestMode" ]];
    spin(NSDefaultRunLoopMode, 0.2);
    say([NSString stringWithFormat:@"default mode: %lu", (unsigned long)r.got.count]);
    spin(@"QuasarTestMode", 2);
    say([NSString stringWithFormat:@"test mode: %@", r.got.lastObject]);
    // End of file: empty data.
    [p.fileHandleForWriting closeFile];
    [h readInBackgroundAndNotify];
    spin(NSDefaultRunLoopMode, 2);
    say([NSString stringWithFormat:@"end of file: %@", r.got.lastObject]);
    [[NSNotificationCenter defaultCenter] removeObserver:r];

    // A read error: a descriptor open only for writing (EBADF, 9).
    int fd = open("/dev/null", O_WRONLY);
    NSFileHandle *w = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    [[NSNotificationCenter defaultCenter] addObserver:r selector:@selector(read:) name:NSFileHandleReadCompletionNotification object:w];
    [w readInBackgroundAndNotify];
    spin(NSDefaultRunLoopMode, 2);
    say([NSString stringWithFormat:@"read error: %@", r.got.lastObject]);
    [[NSNotificationCenter defaultCenter] removeObserver:r];

    // No modes: Quasar raises (Apple does not say).
    @try {
        [h readInBackgroundAndNotifyForModes:@[]];
        say(@"no modes: no exception");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"no modes: %@: %@", e.name, e.reason]);
    }
    @try {
        [h readInBackgroundAndNotifyForModes:nil];
        say(@"nil modes: no exception");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"nil modes: %@", e.name]);
    }

    // The handle is kept only while a read is pending: two calls, one
    // read, and it goes once the program lets go of it.
    __weak NSFileHandle *gone = nil;
    @autoreleasepool {
        NSPipe *q = [NSPipe pipe];
        NSFileHandle *qh = q.fileHandleForReading;
        gone = qh;
        [qh readInBackgroundAndNotify];
        [qh readInBackgroundAndNotify];
        [q.fileHandleForWriting writeData:[@"x" dataUsingEncoding:NSUTF8StringEncoding]];
        spin(NSDefaultRunLoopMode, 2);
    }
    say([NSString stringWithFormat:@"released after the read: %d", gone == nil]);

    // A closed handle raises.
    NSFileHandle *c = [NSPipe pipe].fileHandleForReading;
    [c closeFile];
    @try {
        [c readInBackgroundAndNotify];
        say(@"closed: no exception");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"closed: %@: %@", e.name, e.reason]);
    }
}

@interface Watcher : NSObject <NSUserNotificationCenterDelegate>
@property int seen;
@end
@implementation Watcher
- (void)userNotificationCenter:(NSUserNotificationCenter *)center didDeliverNotification:(NSUserNotification *)n {
    _seen++;
    say([NSString stringWithFormat:@"delegate: %@ presented %d", n.title, n.presented]);
}
@end

static void notifications(void) {
    say(@"-- user notifications");
    NSUserNotificationCenter *c = [NSUserNotificationCenter defaultUserNotificationCenter];
    say([NSString stringWithFormat:@"one center: %d", c == [NSUserNotificationCenter defaultUserNotificationCenter]]);
    say([NSString stringWithFormat:@"sound name: %@", NSUserNotificationDefaultSoundName]);
    NSUserNotification *n = [NSUserNotification new];
    NSMutableString *title = [NSMutableString stringWithString:@"Done"];
    n.title = title;
    [title appendString:@" (changed)"];   // copied when set
    n.subtitle = @"sub";
    n.informativeText = @"The script finished";
    n.soundName = NSUserNotificationDefaultSoundName;
    n.identifier = @"id-1";
    n.userInfo = @{@"k" : @1};
    say([NSString stringWithFormat:@"before: %@ %@ %@ %@ %@ presented %d date %@", n.title, n.subtitle, n.informativeText, n.identifier,
                                   n.userInfo[@"k"], n.presented, n.deliveryDate]);
    // Without a delegate.
    [c deliverNotification:n];
    say([NSString stringWithFormat:@"after: presented %d dated %d same %d delivered %lu", n.presented, n.deliveryDate != nil,
                                   [n.deliveryDate isEqual:n.actualDeliveryDate], (unsigned long)c.deliveredNotifications.count]);
    Watcher *w = [Watcher new];
    c.delegate = w;
    NSUserNotification *m = [NSUserNotification new];
    m.title = @"Second";
    [c deliverNotification:m];
    say([NSString stringWithFormat:@"delegate calls %d, delivered %lu", w.seen, (unsigned long)c.deliveredNotifications.count]);
    // A delegate without the method.
    c.delegate = (id)[NSObject new];
    [c deliverNotification:[NSUserNotification new]];
    say([NSString stringWithFormat:@"delivered %lu", (unsigned long)c.deliveredNotifications.count]);
    [c removeDeliveredNotification:n];
    say([NSString stringWithFormat:@"removed one: %lu, first %@", (unsigned long)c.deliveredNotifications.count,
                                   [c.deliveredNotifications.firstObject title]]);
    [c removeDeliveredNotification:n];   // not delivered: nothing
    [c removeAllDeliveredNotifications];
    say([NSString stringWithFormat:@"removed all: %lu", (unsigned long)c.deliveredNotifications.count]);
    c.delegate = nil;
    @try {
        [c deliverNotification:(id)@"not a notification"];
        say(@"wrong argument: no exception");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"wrong argument: %@: %@", e.name, e.reason]);
    }
    @try {
        [c deliverNotification:nil];
        say(@"nil: no exception");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"nil: %@", e.name]);
    }
}

@interface Handler : NSObject
@end
@implementation Handler
- (void)open:(id)event reply:(id)reply { say(@"handler called"); }
@end

static void appleEvents(void) {
    say(@"-- Apple events");
    NSAppleEventManager *m = [NSAppleEventManager sharedAppleEventManager];
    say([NSString stringWithFormat:@"one manager: %d", m == [NSAppleEventManager sharedAppleEventManager]]);
    Handler *h = [Handler new], *h2 = [Handler new];
    // 'GURL' 'GURL', as applications that open URLs register.
    [m setEventHandler:h andSelector:@selector(open:reply:) forEventClass:'GURL' andEventID:'GURL'];
    [m setEventHandler:h2 andSelector:@selector(open:reply:) forEventClass:'GURL' andEventID:'GURL'];   // replaces
    [m setEventHandler:h andSelector:@selector(open:reply:) forEventClass:'aevt' andEventID:'odoc'];
    say([NSString stringWithFormat:@"current event: %@", m.currentAppleEvent]);
    [m removeEventHandlerForEventClass:'GURL' andEventID:'GURL'];
    [m removeEventHandlerForEventClass:'GURL' andEventID:'GURL'];   // again: nothing
    [m removeEventHandlerForEventClass:'xxxx' andEventID:'yyyy'];   // never set: nothing
    spin(NSDefaultRunLoopMode, 0.1);
    say(@"no handler was called");
    // Quasar keeps at most 32: the 33rd distinct one raises.
    @try {
        for (unsigned i = 0; i < 40; i++) [m setEventHandler:h andSelector:@selector(open:reply:) forEventClass:'test' andEventID:i];
        say(@"40 handlers: no exception");
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"40 handlers: %@: %@", e.name, e.reason]);
    }
}

static void requests(void) {
    say(@"-- URL requests");
    NSURL *u = [NSURL URLWithString:@"https://example.com/a?b=1"];
    NSURLRequest *r = [NSURLRequest requestWithURL:u];
    NSURLRequest *r2 = [[NSURLRequest alloc] initWithURL:[NSURL fileURLWithPath:@"/tmp"]];
    say([NSString stringWithFormat:@"URL %@ same %d; file %@", r.URL, r.URL == u, r2.URL.path]);
    NSURLRequest *c = [r copy];
    say([NSString stringWithFormat:@"copy: %@", c.URL]);
    say([NSString stringWithFormat:@"nil URL: %@", [NSURLRequest requestWithURL:nil].URL]);
    @try {
        NSURLRequest *x = [NSURLRequest requestWithURL:(id)@"https://example.com"];
        say([NSString stringWithFormat:@"string URL: no exception %@", x]);
    } @catch (NSException *e) {
        say([NSString stringWithFormat:@"string URL: %@: %@", e.name, e.reason]);
    }
}

int main(void) {
    @autoreleasepool {
        background();
        notifications();
        appleEvents();
        requests();
    }
    return 0;
}
