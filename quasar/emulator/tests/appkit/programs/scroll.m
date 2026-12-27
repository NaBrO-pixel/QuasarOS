/* AppKit A7a: NSScrollView, NSClipView, NSScroller, NSView's scrolling
 * methods and change notifications (docs/FRAMEWORKS.md §7f). The first
 * part checks layout and positions directly; the second is driven by
 * scroll.script (wheel, knob drag, slot click, keys, resize). The
 * snapshots (light, then dark) have no text. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *R(NSRect r) {
    static char buf[4][96];
    static int k;
    k = (k + 1) % 4;
    snprintf(buf[k], sizeof buf[k], "(%.0f %.0f %.0f %.0f)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}

/* A document of coloured bands: 40-point rows, flipped or not. */
@interface Bands : NSView
@property BOOL flip;
@end
@implementation Bands
- (BOOL)isFlipped { return self.flip; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    for (int i = 0; i * 40 < b.size.height; i++) {
        CGFloat t = (i % 5) / 5.0;
        [[NSColor colorWithCalibratedRed:0.2 + 0.6 * t green:0.3 blue:0.9 - 0.6 * t alpha:1] setFill];
        NSRectFill(NSMakeRect(0, i * 40, b.size.width, 40));
        [[NSColor colorWithCalibratedWhite:i % 2 ? 0.9 : 0.1 alpha:1] setFill];
        NSRectFill(NSMakeRect(10 + (i % 7) * 50, i * 40 + 10, 20, 20));
    }
}
- (void)keyDown:(NSEvent *)e {
    if ([e.charactersIgnoringModifiers isEqualToString:@"d"]) {
        self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        return;
    }
    [super keyDown:e];
}
@end

static int FRAME_NOTES, BOUNDS_NOTES;

static void model(void) {
    NSScrollView *s = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
    printf("new: clip %s, has scrollers %d %d, vertical %s, border %lu, line %.0f, page %.0f, draws background %d\n",
           R(s.contentView.frame), s.hasVerticalScroller, s.hasHorizontalScroller,
           s.verticalScroller ? "made" : "nil", (unsigned long)s.borderType, s.lineScroll, s.pageScroll, s.drawsBackground);
    s.hasVerticalScroller = YES;
    s.hasHorizontalScroller = YES;
    s.borderType = NSLineBorder;
    printf("scrollers and a border: clip %s, vertical %s, horizontal %s, content size %.0f x %.0f\n", R(s.contentView.frame),
           R(s.verticalScroller.frame), R(s.horizontalScroller.frame), s.contentSize.width, s.contentSize.height);
    NSSize cs = [NSScrollView contentSizeForFrameSize:NSMakeSize(200, 150) horizontalScrollerClass:[NSScroller class]
                                verticalScrollerClass:[NSScroller class] borderType:NSLineBorder
                                          controlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
    NSSize fs = [NSScrollView frameSizeForContentSize:cs horizontalScrollerClass:nil verticalScrollerClass:[NSScroller class]
                                           borderType:NSNoBorder controlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
    printf("class sizes: content %.0f x %.0f, frame for it (vertical only, no border) %.0f x %.0f, scroller width %.0f\n",
           cs.width, cs.height, fs.width, fs.height,
           [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy]);

    Bands *flipped = [[Bands alloc] initWithFrame:NSMakeRect(0, 0, 400, 1000)];
    flipped.flip = YES;
    s.documentView = flipped;
    printf("flipped document: visible %s, clip flipped %d, knobs %.3f %.3f, values %.2f %.2f\n", R(s.documentVisibleRect),
           s.contentView.isFlipped, s.verticalScroller.knobProportion, s.horizontalScroller.knobProportion,
           s.verticalScroller.doubleValue, s.horizontalScroller.doubleValue);
    BOOL moved = [flipped scrollRectToVisible:NSMakeRect(300, 500, 50, 50)];
    printf("scrollRectToVisible: %d, visible %s, vertical value %.3f\n", moved, R(s.documentVisibleRect), s.verticalScroller.doubleValue);
    moved = [flipped scrollRectToVisible:NSMakeRect(310, 510, 10, 10)];
    printf("already visible: %d\n", moved);
    [flipped scrollPoint:NSMakePoint(-50, 5000)];
    printf("scrollPoint past the end: visible %s, values %.2f %.2f\n", R(s.documentVisibleRect), s.verticalScroller.doubleValue,
           s.horizontalScroller.doubleValue);
    NSRect c = [s.contentView constrainBoundsRect:NSMakeRect(-10, 2000, 100, 100)];
    printf("constrainBoundsRect: %s\n", R(c));
    printf("enclosingScrollView %d, of the scroll view nil %d\n", flipped.enclosingScrollView == s, s.enclosingScrollView == nil);

    Bands *plain = [[Bands alloc] initWithFrame:NSMakeRect(0, 0, 100, 1000)];
    s.documentView = plain;
    printf("unflipped document: visible %s (its bottom), vertical value %.2f, old document's superview nil %d\n",
           R(s.documentVisibleRect), s.verticalScroller.doubleValue, flipped.superview == nil);
    [s.contentView scrollToPoint:NSMakePoint(0, 1000 - s.contentSize.height)];
    printf("to its top: vertical value %.2f\n", s.verticalScroller.doubleValue);

    s.autohidesScrollers = YES;
    printf("autohides, narrow document: horizontal hidden %d, vertical hidden %d, clip %s\n", s.horizontalScroller.hidden,
           s.verticalScroller.hidden, R(s.contentView.frame));
    plain.frameSize = NSMakeSize(100, 50);
    printf("document shrunk: vertical hidden %d, clip %s, visible %s\n", s.verticalScroller.hidden, R(s.contentView.frame),
           R(s.documentVisibleRect));

    [[NSNotificationCenter defaultCenter] addObserverForName:NSViewFrameDidChangeNotification object:plain queue:nil
                                                  usingBlock:^(NSNotification *n) { FRAME_NOTES++; }];
    [[NSNotificationCenter defaultCenter] addObserverForName:NSViewBoundsDidChangeNotification object:s.contentView queue:nil
                                                  usingBlock:^(NSNotification *n) { BOUNDS_NOTES++; }];
    plain.frameSize = NSMakeSize(100, 300);
    plain.postsFrameChangedNotifications = NO;
    plain.frameSize = NSMakeSize(100, 400);
    printf("notifications: frame %d (one while posting), bounds %d, posts %d %d\n", FRAME_NOTES, BOUNDS_NOTES,
           plain.postsFrameChangedNotifications, s.contentView.postsBoundsChangedNotifications);
    s.documentView = nil;
    printf("no document: visible %s, document nil %d\n", R(s.documentVisibleRect), s.documentView == nil);
}

/* ---- the scripted window ---- */

@interface Watcher : NSObject <NSApplicationDelegate>
@property (strong) NSScrollView *scroll;
@property (strong) NSWindow *window;
@end
@implementation Watcher
- (void)moved:(NSNotification *)n {
    printf("visible %s\n", R(self.scroll.documentVisibleRect));
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 220)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered defer:NO];
    NSScrollView *s = [[NSScrollView alloc] initWithFrame:NSMakeRect(20, 20, 220, 170)];
    s.hasVerticalScroller = YES;
    s.hasHorizontalScroller = YES;
    s.borderType = NSLineBorder;
    s.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    Bands *b = [[Bands alloc] initWithFrame:NSMakeRect(0, 0, 400, 1000)];
    b.flip = YES;
    s.documentView = b;
    self.scroll = s;
    [self.window.contentView addSubview:s];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(moved:)
                                                 name:NSViewBoundsDidChangeNotification object:s.contentView];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:b];
    printf("window: clip %s, vertical scroller %s, knob %s\n", R(s.contentView.frame), R(s.verticalScroller.frame),
           R([s.verticalScroller rectForPart:NSScrollerKnob]));
}
- (void)windowDidResize:(NSNotification *)n {
    printf("resized: clip %s, visible %s\n", R(self.scroll.contentView.frame), R(self.scroll.documentVisibleRect));
}
@end

static Watcher *W;

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        model();
        fflush(stdout);
        W = [Watcher new];
        [NSApplication sharedApplication].delegate = W;
        [[NSNotificationCenter defaultCenter] addObserver:W selector:@selector(windowDidResize:)
                                                     name:NSWindowDidResizeNotification object:nil];
    }
    return NSApplicationMain(argc, argv);
}
