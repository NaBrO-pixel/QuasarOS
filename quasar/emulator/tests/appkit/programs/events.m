/* AppKit A4c: NSApplication, NSEvent and the responder chain, driven by
 * the offscreen backend's script (events.script, QUASAR_APPKIT_SCRIPT).
 * Each line prints what a reader can check against AppKit's documented
 * behaviour (docs/FRAMEWORKS.md §7c). The window is snapshotted
 * (events-window.png) and compared with the expected image. */
#include <AppKit/AppKit.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <string.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }
static const char *mode(void) { return s(NSRunLoop.currentRunLoop.currentMode); }
static unsigned long mods(NSEvent *e) {
    return (unsigned long)(e.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) >> 16;
}

/* Draws a grey field and, in black, the path the mouse was dragged
 * along; its mouseDown: tracks the drag in its own loop, as programs do. */
static NSWindow *SECOND; /* the second window (AppDelegate) */
@interface Canvas : NSView
@property (strong) NSBezierPath *path;
@end
@implementation Canvas
- (void)drawRect:(NSRect)r {
    [[NSColor colorWithCalibratedWhite:0.8 alpha:1] setFill];
    NSRectFill(self.bounds);
    if (self.path) {
        [[NSColor blackColor] setStroke];
        self.path.lineWidth = 2;
        [self.path stroke];
    }
}
- (void)mouseDown:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    printf("canvas: down at (%.0f, %.0f) clicks %ld mods 0x%lx\n", p.x, p.y, (long)e.clickCount, mods(e));
    if (e.clickCount != 1 || mods(e)) return;
    if (p.x > 25) return; /* only the drag test starts on the left */
    /* Timers in the default mode wait during tracking; those in the
     * common modes fire. */
    NSTimer *d = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *t) {
        printf("default-mode timer fired in %s\n", mode());
    }];
    NSTimer *c = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *t) {
        printf("common-modes timer fired in %s\n", mode());
    }];
    [NSRunLoop.currentRunLoop addTimer:d forMode:NSDefaultRunLoopMode];
    [NSRunLoop.currentRunLoop addTimer:c forMode:NSRunLoopCommonModes];
    self.path = [NSBezierPath bezierPath];
    [self.path moveToPoint:p];
    while (1) {
        NSEvent *n = [self.window nextEventMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp];
        NSPoint q = [self convertPoint:n.locationInWindow fromView:nil];
        printf("canvas: tracking %s at (%.0f, %.0f)\n", n.type == NSEventTypeLeftMouseUp ? "up" : "drag", q.x, q.y);
        [self.path lineToPoint:q];
        if (n.type == NSEventTypeLeftMouseUp) break;
    }
    [self setNeedsDisplay:YES];
}
- (void)mouseUp:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    printf("canvas: up at (%.0f, %.0f)\n", p.x, p.y);
}
- (void)rightMouseDown:(NSEvent *)e { printf("canvas: right mouse down, button %ld\n", (long)e.buttonNumber); }
- (void)scrollWheel:(NSEvent *)e { printf("canvas: scroll %.0f %.0f\n", e.deltaX, e.deltaY); }
@end

/* Takes the keyboard: prints the key events it gets. Flipped, blue. */
@interface Keys : NSView
@end
@implementation Keys
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder {
    printf("keys: become first responder\n");
    return YES;
}
- (void)drawRect:(NSRect)r {
    [[NSColor colorWithCalibratedRed:0.2 green:0.3 blue:0.9 alpha:1] setFill];
    NSRectFill(self.bounds);
    [[NSColor whiteColor] setFill];
    NSRectFill(NSMakeRect(5, 5, 10, 10)); /* top left: the view is flipped */
}
- (void)mouseDown:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    printf("keys: down at (%.0f, %.0f) flipped\n", p.x, p.y);
}
- (void)keyDown:(NSEvent *)e {
    if (SECOND.visible && [e.characters isEqualToString:@"a"]) {
        [SECOND close];
        printf("keys: closed the second window\n");
    }
    NSMutableString *u = [NSMutableString string];
    for (NSUInteger i = 0; i < e.characters.length; i++) [u appendFormat:@"%s%04X", i ? " " : "", [e.characters characterAtIndex:i]];
    NSMutableString *v = [NSMutableString string];
    for (NSUInteger i = 0; i < e.charactersIgnoringModifiers.length; i++)
        [v appendFormat:@"%s%04X", i ? " " : "", [e.charactersIgnoringModifiers characterAtIndex:i]];
    printf("keys: key down U+%s ignoring U+%s code %u mods 0x%lx repeat %d\n", u.UTF8String, v.UTF8String, e.keyCode, mods(e), e.isARepeat);
}
- (void)keyUp:(NSEvent *)e {}
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if ([e.charactersIgnoringModifiers isEqualToString:@"k"]) {
        printf("keys: performKeyEquivalent cmd+k handled\n");
        return YES;
    }
    return NO;
}
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.IBeamCursor]; }
- (void)customAction:(id)sender { printf("keys: customAction from %s\n", s([sender description])); }
@end

/* Reports entering and leaving its tracking area. Green. */
@interface Tracker : NSView
@end
@implementation Tracker
- (void)drawRect:(NSRect)r {
    [[NSColor colorWithCalibratedRed:0.1 green:0.7 blue:0.2 alpha:1] setFill];
    NSRectFill(self.bounds);
}
- (void)updateTrackingAreas {
    for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                       options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                                         owner:self
                                                      userInfo:@{@"name" : @"tracker"}]];
}
- (void)mouseEntered:(NSEvent *)e { printf("tracker: entered, user info %s\n", s(e.trackingArea.userInfo[@"name"])); }
- (void)mouseExited:(NSEvent *)e { printf("tracker: exited\n"); }
- (void)mouseMoved:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    printf("tracker: moved to (%.0f, %.0f)\n", p.x, p.y);
}
@end

/* A view in a second window: it gets a click that activates its window
 * only if it accepts the first mouse. */
@interface FirstMouse : NSView
@property BOOL accepts;
@property const char *name;
@end
@implementation FirstMouse
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return self.accepts; }
- (void)mouseDown:(NSEvent *)e { printf("first mouse: %s got the mouse down\n", self.name); }
@end
static void click_second(CGFloat x) {
    [SECOND sendEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(x, 50) modifierFlags:0 timestamp:0
                                     windowNumber:SECOND.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
    printf("first mouse: clicked x %.0f, second window key %d\n", x, SECOND.keyWindow);
}

@interface AppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property (strong) NSWindow *window;
@property int quits;
@property int keysSeen;
@property (strong) id monitor;
@end
@implementation AppDelegate
- (void)applicationWillFinishLaunching:(NSNotification *)n { printf("delegate: will finish launching, running %d\n", NSApp.running); }
- (void)applicationDidBecomeActive:(NSNotification *)n { printf("delegate: did become active %d\n", NSApp.active); }
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    printf("delegate: did finish launching\n");
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    w.releasedWhenClosed = NO;
    w.delegate = self;
    w.backgroundColor = [NSColor whiteColor];
    Canvas *c = [[Canvas alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    Keys *k = [[Keys alloc] initWithFrame:NSMakeRect(100, 50, 100, 50)];
    Tracker *t = [[Tracker alloc] initWithFrame:NSMakeRect(140, 0, 60, 50)];
    k.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    t.autoresizingMask = NSViewMinXMargin;
    [w.contentView addSubview:c];
    [w.contentView addSubview:k];
    [w.contentView addSubview:t];
    self.window = w;
    [w makeKeyAndOrderFront:nil];
    [w resetCursorRects];
    w.minSize = NSMakeSize(150, 80);
    w.maxSize = NSMakeSize(1000, 260);
    printf("window: key %d, first responder is the window %d, windows %lu\n", w.keyWindow, w.firstResponder == w, (unsigned long)NSApp.windows.count);
    /* A second window, ordered in but not key. */
    SECOND = [[NSWindow alloc] initWithContentRect:NSMakeRect(400, 100, 100, 100) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                           backing:NSBackingStoreBuffered defer:NO];
    SECOND.releasedWhenClosed = NO;
    FirstMouse *no = [[FirstMouse alloc] initWithFrame:NSMakeRect(0, 0, 50, 100)];
    FirstMouse *yes = [[FirstMouse alloc] initWithFrame:NSMakeRect(50, 0, 50, 100)];
    no.name = "refusing view";
    yes.name = "accepting view";
    yes.accepts = YES;
    [SECOND.contentView addSubview:no];
    [SECOND.contentView addSubview:yes];
    [SECOND orderFront:nil];
    click_second(20);
    click_second(20);
    [w makeKeyAndOrderFront:nil];
    click_second(70);
    [w makeKeyAndOrderFront:nil];
    printf("window: key again %d, windows %lu\n", w.keyWindow, (unsigned long)NSApp.windows.count);
    /* A local monitor sees the key downs and swallows x. */
    __weak AppDelegate *me = self;
    self.monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
        me.keysSeen++;
        if ([e.characters isEqualToString:@"x"]) {
            printf("monitor: swallowed x\n");
            return nil;
        }
        return e;
    }];
    /* nextEventMatchingMask: off the main thread raises. */
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [NSThread detachNewThreadWithBlock:^{
        @try {
            [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES];
            printf("thread: no exception\n");
        } @catch (NSException *x) {
            printf("thread: %s\n", s(x.name));
        }
        dispatch_semaphore_signal(done);
    }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    /* Actions go along the responder chain. */
    printf("first responder is the window %d, target for customAction: %s\n", NSApp.keyWindow.firstResponder == w,
           [NSApp targetForAction:@selector(customAction:)] ? "found" : "none");
    printf("sendAction to nil: %d\n", [NSApp sendAction:@selector(customAction:) to:nil from:nil]);
    printf("sendAction delegateAction: %d\n", [NSApp sendAction:@selector(delegateAction:) to:nil from:self]);
    /* The current event, a posted event, and an event with no wait. */
    NSEvent *mine = [NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
                                        context:nil subtype:7 data1:42 data2:-1];
    [NSApp postEvent:mine atStart:NO];
    NSEvent *back = [NSApp nextEventMatchingMask:NSEventMaskApplicationDefined untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES];
    printf("posted event back: same %d subtype %d data1 %ld data2 %ld, current %d\n", back == mine, back.subtype, (long)back.data1,
           (long)back.data2, NSApp.currentEvent == mine);
    printf("nothing queued: %s\n", [NSApp nextEventMatchingMask:NSEventMaskApplicationDefined untilDate:nil inMode:NSDefaultRunLoopMode
                                                         dequeue:YES]
                                       ? "an event"
                                       : "nil");
    @try {
        (void)mine.characters;
    } @catch (NSException *x) {
        printf("characters of a non-key event: %s\n", s(x.name));
    }
    /* run is stopped by a timer, which posts an event: stop: is checked
     * after an event, as AppKit documents. */
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *t) {
        printf("timer: stop, running %d\n", NSApp.running);
        [NSApp stop:nil];
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0
                                          windowNumber:0 context:nil subtype:0 data1:0 data2:0]
                 atStart:NO];
    }];
}
- (void)delegateAction:(id)sender { printf("delegate: delegateAction reached the application delegate\n"); }
- (NSSize)windowWillResize:(NSWindow *)w toSize:(NSSize)size {
    printf("window: will resize to %.0fx%.0f, clamped to width 300\n", size.width, size.height);
    return NSMakeSize(MIN(size.width, 300), size.height);
}
- (void)windowDidResize:(NSNotification *)n {
    NSWindow *w = n.object;
    NSView *k = w.contentView.subviews[1];
    printf("window: did resize, frame %s, content %s, keys view at %s\n", NSStringFromRect(w.frame).UTF8String,
           NSStringFromSize(w.contentView.frame.size).UTF8String, NSStringFromRect(k.frame).UTF8String);
}
/* Not asked while a window is left (the second one closes at the first key). */
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a {
    printf("delegate: asked about the last window\n");
    return NO;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)a {
    self.quits++;
    printf("delegate: should terminate (%d)? %s\n", self.quits, self.quits == 1 ? "cancel" : "now");
    return self.quits == 1 ? NSTerminateCancel : NSTerminateNow;
}
- (void)applicationWillTerminate:(NSNotification *)n {
    printf("delegate: will terminate; key downs the monitor saw %d; cursor is IBeam %d\n", self.keysSeen,
           NSCursor.currentCursor == NSCursor.IBeamCursor);
    fflush(stdout);
}
@end

/* The application's delegate property is weak: the program keeps it. */
static AppDelegate *DELEGATE;

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        AppDelegate *d = DELEGATE = [AppDelegate new];
        NSApplication *app = [NSApplication sharedApplication];
        printf("NSApp is the shared application %d, running %d\n", NSApp == app, app.running);
        app.delegate = d;
        [app run];
        printf("run returned, running %d\n", app.running);
        fflush(stdout);
    }
    /* Then the script drives the application to its end. */
    return NSApplicationMain(argc, argv);
}
