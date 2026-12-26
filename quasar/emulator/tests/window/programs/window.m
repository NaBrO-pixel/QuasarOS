/* A window on the desktop (docs/APPKIT.md A5): drawn by Quasar, placed and
 * decorated by the compositor, resized, minimized, made full screen and
 * closed from both sides. Keys: s sets the content size, t the title, m
 * minimizes (and a timer restores), f and g enter and leave full screen,
 * c changes the drawing (green to red, no resize), q quits. The first close request is refused. */
#import <AppKit/AppKit.h>
#include <stdio.h>

static BOOL CHANGED;
@interface Canvas : NSView
@end
@implementation Canvas
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)r {
    [[NSColor colorWithRed:0.95 green:0.95 blue:0.9 alpha:1] setFill];
    NSRectFill(self.bounds);
    [[NSColor colorWithRed:0.2 green:0.3 blue:0.9 alpha:1] setFill];
    NSRectFill(NSMakeRect(10, 10, 100, 60));
    if (CHANGED) [[NSColor colorWithRed:0.8 green:0.1 blue:0.1 alpha:1] setFill];
    else [[NSColor colorWithRed:0.1 green:0.7 blue:0.2 alpha:1] setFill];
    NSRectFill(NSMakeRect(self.bounds.size.width - 60, self.bounds.size.height - 60, 50, 50));
    [[NSColor blackColor] setStroke];
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(130, 40, 80, 80)];
    p.lineWidth = 3;
    [p stroke];
}
- (void)keyDown:(NSEvent *)e {
    NSString *c = e.charactersIgnoringModifiers;
    NSWindow *w = self.window;
    if ([c isEqualToString:@"c"]) {
        CHANGED = !CHANGED;
        [self setNeedsDisplay:YES];
        printf("changed\n");
    } else if ([c isEqualToString:@"s"]) {
        [w setContentSize:NSMakeSize(400, 250)];
    } else if ([c isEqualToString:@"t"]) {
        w.title = @"Renamed window";
        printf("title: %s\n", w.title.UTF8String);
    } else if ([c isEqualToString:@"m"]) {
        [w miniaturize:nil];
        printf("miniaturized %d, visible %d\n", w.miniaturized, w.visible);
        [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:NO block:^(NSTimer *t) {
            [w deminiaturize:nil];
            printf("deminiaturized: miniaturized %d, visible %d\n", w.miniaturized, w.visible);
            fflush(stdout);
        }];
    } else if ([c isEqualToString:@"f"] || [c isEqualToString:@"g"]) {
        [w toggleFullScreen:nil];
    } else if ([c isEqualToString:@"q"]) {
        [NSApp terminate:nil];
    }
    fflush(stdout);
}
@end

@interface Delegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property int closeRequests;
@end
@implementation Delegate
- (void)windowDidResize:(NSNotification *)n {
    NSWindow *w = n.object;
    printf("resized: content %.0fx%.0f, top %.0f\n", w.contentView.frame.size.width, w.contentView.frame.size.height,
           NSMaxY(w.frame));
    fflush(stdout);
}
- (void)windowDidEnterFullScreen:(NSNotification *)n { printf("entered full screen: %d\n", ((NSWindow *)n.object).styleMask & NSWindowStyleMaskFullScreen ? 1 : 0); fflush(stdout); }
- (void)windowDidExitFullScreen:(NSNotification *)n {
    NSWindow *w = n.object;
    printf("left full screen: content %.0fx%.0f\n", w.contentView.frame.size.width, w.contentView.frame.size.height);
    fflush(stdout);
}
- (void)windowDidMiniaturize:(NSNotification *)n { printf("notified: miniaturize\n"); fflush(stdout); }
- (void)windowDidDeminiaturize:(NSNotification *)n { printf("notified: deminiaturize\n"); fflush(stdout); }
- (void)windowDidBecomeKey:(NSNotification *)n { printf("key window\n"); fflush(stdout); }
- (BOOL)windowShouldClose:(NSWindow *)w {
    self.closeRequests++;
    printf("close request %d: %s\n", self.closeRequests, self.closeRequests == 1 ? "refused" : "allowed");
    fflush(stdout);
    return self.closeRequests > 1;
}
- (void)windowWillClose:(NSNotification *)n { printf("will close\n"); fflush(stdout); }
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a { return YES; }
- (void)applicationWillTerminate:(NSNotification *)n { printf("terminating\n"); fflush(stdout); }
@end

static Delegate *DELEGATE;
int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        DELEGATE = [Delegate new];
        app.delegate = DELEGATE;
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 320, 200)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                            NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        w.title = @"Quasar window test";
        w.delegate = DELEGATE;
        w.contentMinSize = NSMakeSize(200, 120);
        Canvas *c = [[Canvas alloc] initWithFrame:NSMakeRect(0, 0, 320, 200)];
        c.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        w.contentView = c;
        [w makeFirstResponder:c];
        [w makeKeyAndOrderFront:nil];
        NSScreen *s = NSScreen.mainScreen;
        printf("screen %.0fx%.0f, appearance %s\n", s.frame.size.width, s.frame.size.height,
               [NSAppearance.currentDrawingAppearance.name UTF8String]);
        fflush(stdout);
        [app run];
    }
    return 0;
}
