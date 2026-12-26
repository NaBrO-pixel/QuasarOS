/* Input on the desktop (docs/APPKIT.md A5): what GTK's pointer, scroll and
 * key events become. The view is flipped (y down from the top left).
 * Command+Q quits. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }
static void hexs(NSString *x, char *out) {
    out[0] = 0;
    for (NSUInteger i = 0; i < x.length; i++) sprintf(out + strlen(out), "%s%04X", i ? " " : "", [x characterAtIndex:i]);
}
@interface Pad : NSView
@end
@implementation Pad
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)r {
    [[NSColor colorWithRed:0.9 green:0.5 blue:0.1 alpha:1] setFill];
    NSRectFill(NSMakeRect(20, 20, 80, 40));
}
- (void)report:(NSEvent *)e name:(const char *)n {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    printf("%s at (%.0f, %.0f) clicks %ld button %ld mods 0x%lx\n", n, p.x, p.y, (long)e.clickCount, (long)e.buttonNumber,
           (unsigned long)(e.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) >> 16);
    fflush(stdout);
}
- (void)mouseDown:(NSEvent *)e { [self report:e name:"left down"]; }
- (void)mouseUp:(NSEvent *)e { [self report:e name:"left up"]; }
- (void)mouseDragged:(NSEvent *)e { [self report:e name:"left dragged"]; }
- (void)rightMouseDown:(NSEvent *)e { [self report:e name:"right down"]; }
- (void)rightMouseUp:(NSEvent *)e { [self report:e name:"right up"]; }
- (void)otherMouseDown:(NSEvent *)e { [self report:e name:"other down"]; }
- (void)otherMouseUp:(NSEvent *)e { [self report:e name:"other up"]; }
- (void)scrollWheel:(NSEvent *)e {
    printf("scroll dx %.1f dy %.1f precise %d\n", e.scrollingDeltaX, e.scrollingDeltaY, e.hasPreciseScrollingDeltas);
    fflush(stdout);
}
- (void)keyDown:(NSEvent *)e {
    char a[64], b[64];
    hexs(e.characters, a);
    hexs(e.charactersIgnoringModifiers, b);
    printf("key down [%s] ignoring [%s] code %u mods 0x%lx repeat %d\n", a, b, e.keyCode,
           (unsigned long)(e.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) >> 16, e.isARepeat);
    fflush(stdout);
    if ([e.charactersIgnoringModifiers isEqualToString:@"q"] && (e.modifierFlags & NSEventModifierFlagCommand)) [NSApp terminate:nil];
}
- (void)keyUp:(NSEvent *)e { printf("key up code %u\n", e.keyCode); fflush(stdout); }
- (void)flagsChanged:(NSEvent *)e {
    printf("flags changed code %u mods 0x%lx\n", e.keyCode, (unsigned long)(e.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) >> 16);
    fflush(stdout);
}
@end

@interface D : NSObject <NSApplicationDelegate>
@end
@implementation D
- (void)applicationWillTerminate:(NSNotification *)n { printf("terminating\n"); fflush(stdout); }
@end
static D *DEL;
int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        DEL = [D new];
        app.delegate = DEL;
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                    backing:NSBackingStoreBuffered defer:NO];
        w.title = @"Quasar input test";
        Pad *p = [[Pad alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
        w.contentView = p;
        [w makeFirstResponder:p];
        [w makeKeyAndOrderFront:nil];
        [[NSCursor IBeamCursor] set];
        printf("cursor is the I-beam %d\n", NSCursor.currentCursor == NSCursor.IBeamCursor);
        printf("ready\n");
        fflush(stdout);
        [app run];
    }
    return 0;
}
