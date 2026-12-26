/* AppKit A4b: NSResponder, NSView, NSWindow (offscreen), NSScreen and
 * NSCursor. Each line prints values a reader can check by hand against
 * AppKit's documented behaviour (docs/FRAMEWORKS.md §7c). */
#include <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }
static const char *r(NSRect x) { return NSStringFromRect(x).UTF8String; }
static const char *p(NSPoint x) { return NSStringFromPoint(x).UTF8String; }

static NSMutableArray *LOG;

/* A view that fills its bounds with a colour, records drawRect: calls,
 * and can be flipped. */
@interface Box : NSView
@property (strong) NSColor *fill;
@property BOOL flip;
@property NSInteger draws;
@property NSRect last;
@property NSInteger mytag;
@property BOOL takesFocus;
@property BOOL refusesToResign;
@end
@implementation Box
- (BOOL)isFlipped { return self.flip; }
- (NSInteger)tag { return self.mytag; }
- (BOOL)acceptsFirstResponder { return self.takesFocus; }
- (BOOL)resignFirstResponder { return !self.refusesToResign; }
- (void)drawRect:(NSRect)dirty {
    self.draws++;
    self.last = dirty;
    [self.fill setFill];
    NSRectFill(dirty);
    [LOG addObject:[NSString stringWithFormat:@"draw %@ flipped-context %d", self.identifier,
                                              [NSGraphicsContext currentContext].isFlipped]];
}
- (void)mouseDown:(NSEvent *)e {
    [LOG addObject:[NSString stringWithFormat:@"mouseDown at %@", self.identifier]];
}
- (void)viewDidMoveToWindow { [LOG addObject:[NSString stringWithFormat:@"%@ moved to window %d", self.identifier, self.window != nil]]; }
- (void)viewDidMoveToSuperview { [LOG addObject:[NSString stringWithFormat:@"%@ moved to superview %@", self.identifier, ((NSView *)self.superview).identifier]]; }
- (void)customAction:(id)sender { [LOG addObject:[NSString stringWithFormat:@"customAction at %@", self.identifier]]; }
@end

static Box *box(NSString *ident, NSRect f, NSColor *c) {
    Box *b = [[Box alloc] initWithFrame:f];
    b.identifier = ident;
    b.fill = c;
    return b;
}

static void dumplog(void) {
    for (NSString *x in LOG) printf("  %s\n", x.UTF8String);
    [LOG removeAllObjects];
}

/* The window backing's pixel at (x, y) in window coordinates (y up). */
static void px(NSWindow *w, int x, int y, unsigned char out[4]) {
    CGContextRef c = w.graphicsContext.CGContext;
    const unsigned char *d = CGBitmapContextGetData(c);
    size_t h = CGBitmapContextGetHeight(c), row = CGBitmapContextGetBytesPerRow(c);
    memcpy(out, d + (h - 1 - y) * row + x * 4, 4);
}
static const char *pxs(NSWindow *w, int x, int y) {
    static char buf[4][32];
    static int k;
    unsigned char q[4];
    px(w, x, y, q);
    k = (k + 1) % 4;
    snprintf(buf[k], 32, "%d,%d,%d,%d", q[0], q[1], q[2], q[3]);
    return buf[k];
}

static void hierarchy(void) {
    printf("-- hierarchy\n");
    Box *a = box(@"a", NSMakeRect(0, 0, 100, 100), nil);
    Box *b = box(@"b", NSMakeRect(10, 10, 50, 50), nil);
    Box *c = box(@"c", NSMakeRect(5, 5, 10, 10), nil);
    [a addSubview:b];
    [b addSubview:c];
    dumplog();
    printf("superviews %s %s, subviews %lu, next responder is superview %d\n", s(((NSView *)b.superview).identifier),
           s(((NSView *)c.superview).identifier), (unsigned long)a.subviews.count, b.nextResponder == a);
    printf("descendant %d %d, shared ancestor %s\n", [c isDescendantOf:a], [a isDescendantOf:c], s([c ancestorSharedWithView:a].identifier));
    @try {
        [c addSubview:a];
        printf("adding an ancestor: no exception\n");
    } @catch (NSException *e) {
        printf("adding an ancestor: %s\n", s(e.name));
    }
    Box *d = box(@"d", NSMakeRect(0, 0, 1, 1), nil);
    Box *e = box(@"e", NSMakeRect(0, 0, 1, 1), nil);
    [a addSubview:d];
    [a addSubview:e positioned:NSWindowBelow relativeTo:b];
    printf("order:");
    for (NSView *v in a.subviews) printf(" %s", s(v.identifier));
    printf("\n");
    [a addSubview:d positioned:NSWindowBelow relativeTo:nil];
    printf("d to the back:");
    for (NSView *v in a.subviews) printf(" %s", s(v.identifier));
    printf("\n");
    d.mytag = 7;
    c.mytag = 9;
    printf("viewWithTag 9 %s, 7 %s, 5 %s\n", s([a viewWithTag:9].identifier), s([a viewWithTag:7].identifier), s([a viewWithTag:5].identifier));
    [b removeFromSuperview];
    dumplog();
    printf("removed: superview %s, next responder nil %d, count %lu, c still under b %d\n", s(((NSView *)b.superview).identifier),
           b.nextResponder == nil, (unsigned long)a.subviews.count, c.superview == b);
    [a replaceSubview:d with:b];
    printf("replaced:");
    for (NSView *v in a.subviews) printf(" %s", s(v.identifier));
    printf(", d removed %d\n", d.superview == nil);
    dumplog();
    a.subviews = @[ e ];
    printf("setSubviews: %lu, b removed %d\n", (unsigned long)a.subviews.count, b.superview == nil);
    dumplog();
}

static void geometry(void) {
    printf("-- geometry\n");
    Box *root = box(@"root", NSMakeRect(0, 0, 200, 200), nil);
    Box *v = box(@"v", NSMakeRect(20, 30, 100, 50), nil);
    [root addSubview:v];
    printf("bounds %s, frame %s\n", r(v.bounds), r(v.frame));
    printf("(0,0) in root %s, (10,10) from root %s\n", p([v convertPoint:NSZeroPoint toView:root]), p([v convertPoint:NSMakePoint(30, 40) fromView:root]));
    v.flip = YES;
    printf("flipped: (0,0) in root %s, (0,10) in root %s\n", p([v convertPoint:NSZeroPoint toView:root]), p([v convertPoint:NSMakePoint(0, 10) toView:root]));
    printf("flipped rect (0,0,10,10) in root %s\n", r([v convertRect:NSMakeRect(0, 0, 10, 10) toView:root]));
    v.flip = NO;
    [v setBoundsOrigin:NSMakePoint(100, 100)];
    printf("bounds origin 100: (100,100) in root %s, frame unchanged %s\n", p([v convertPoint:NSMakePoint(100, 100) toView:root]), r(v.frame));
    [v setBoundsOrigin:NSZeroPoint];
    [v setBoundsSize:NSMakeSize(50, 25)];
    printf("bounds half size: (50,25) in root %s, size (10,10) to root %s\n", p([v convertPoint:NSMakePoint(50, 25) toView:root]),
           NSStringFromSize([v convertSize:NSMakeSize(10, 10) toView:root]).UTF8String);
    [v setBounds:NSMakeRect(0, 0, 100, 50)];
    [v scaleUnitSquareToSize:NSMakeSize(2, 2)];
    printf("scaleUnitSquare 2: bounds %s\n", r(v.bounds));
    [v setBounds:NSMakeRect(0, 0, 100, 50)];
    [v translateOriginToPoint:NSMakePoint(10, 5)];
    printf("translateOrigin (10,5): bounds %s, (0,0) in root %s\n", r(v.bounds), p([v convertPoint:NSZeroPoint toView:root]));
    [v setBounds:NSMakeRect(0, 0, 100, 50)];
    v.boundsRotation = 90;
    NSPoint q = [v convertPoint:NSMakePoint(10, 0) toView:root];
    printf("rotated 90: (10,0) in root (%.1f, %.1f), rotation %.0f\n", q.x, q.y, v.boundsRotation);
    v.boundsRotation = 0;
    [v setFrameSize:NSMakeSize(60, 40)];
    printf("frame size 60x40: bounds follow %s\n", r(v.bounds));
    printf("convert to nil without a window: %s\n", p([v convertPoint:NSZeroPoint toView:nil]));
    NSView *other = [[NSView alloc] initWithFrame:NSMakeRect(5, 5, 10, 10)];
    [root addSubview:other];
    printf("between siblings: (0,0) of v in other %s\n", p([v convertPoint:NSZeroPoint toView:other]));
    printf("plain init frame %s\n", r([[NSView alloc] init].frame));
    dumplog();
}

static void autoresizing(void) {
    printf("-- autoresizing\n");
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    NSView *fixed = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)];
    NSView *wide = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)];
    NSView *right = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)];
    NSView *both = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)];
    NSView *top = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)];
    wide.autoresizingMask = NSViewWidthSizable;
    right.autoresizingMask = NSViewMinXMargin;
    both.autoresizingMask = NSViewMinXMargin | NSViewWidthSizable | NSViewMaxXMargin;
    top.autoresizingMask = NSViewHeightSizable | NSViewMinYMargin;
    for (NSView *v in @[ fixed, wide, right, both, top ]) [root addSubview:v];
    [root setFrameSize:NSMakeSize(160, 120)];
    printf("fixed %s\nwidth %s\nleft margin %s\nall three %s\nheight+bottom %s\n", r(fixed.frame), r(wide.frame), r(right.frame), r(both.frame), r(top.frame));
    printf("mask %lu\n", (unsigned long)top.autoresizingMask);
    root.autoresizesSubviews = NO;
    [root setFrameSize:NSMakeSize(100, 100)];
    printf("autoresizesSubviews off: width %s\n", r(wide.frame));
}

@interface Delegate : NSObject <NSWindowDelegate>
@property BOOL refuse;
@end
@implementation Delegate
- (void)windowDidBecomeKey:(NSNotification *)n { [LOG addObject:[NSString stringWithFormat:@"delegate: became key %@", ((NSWindow *)n.object).title]]; }
- (void)windowDidResignKey:(NSNotification *)n { [LOG addObject:[NSString stringWithFormat:@"delegate: resigned key %@", ((NSWindow *)n.object).title]]; }
- (void)windowDidResize:(NSNotification *)n { [LOG addObject:@"delegate: did resize"]; }
- (void)windowDidMove:(NSNotification *)n { [LOG addObject:@"delegate: did move"]; }
- (BOOL)windowShouldClose:(NSWindow *)w { [LOG addObject:@"delegate: should close?"]; return !self.refuse; }
- (void)windowWillClose:(NSNotification *)n { [LOG addObject:[NSString stringWithFormat:@"delegate: will close %@", ((NSWindow *)n.object).title]]; }
@end

static void windows(void) {
    printf("-- windows\n");
    NSScreen *scr = NSScreen.mainScreen;
    printf("screen %s, visible %s, scale %.0f, screens %lu, same %d\n", r(scr.frame), r(scr.visibleFrame), scr.backingScaleFactor,
           (unsigned long)NSScreen.screens.count, NSScreen.screens[0] == scr);
    NSWindowStyleMask st = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100) styleMask:st backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    w.title = @"One";
    printf("frame %s, content view frame %s, content rect %s\n", r(w.frame), r(w.contentView.frame), r([w contentRectForFrameRect:w.frame]));
    printf("class frame for borderless %s, full size content %s\n",
           r([NSWindow frameRectForContentRect:NSMakeRect(0, 0, 10, 10) styleMask:NSWindowStyleMaskBorderless]),
           r([NSWindow frameRectForContentRect:NSMakeRect(0, 0, 10, 10) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView]));
    printf("visible %d, number %ld, content's window %d, next responder %d, first responder is window %d\n", w.visible, (long)w.windowNumber,
           w.contentView.window == w, w.contentView.nextResponder == w, w.firstResponder == w);
    printf("background is windowBackgroundColor %d, scale %.0f, screen %d\n", [w.backgroundColor isEqual:NSColor.windowBackgroundColor],
           w.backingScaleFactor, w.screen == scr);
    @try {
        w.title = nil;
    } @catch (NSException *e) {
        printf("nil title: %s, title still %s\n", s(e.name), s(w.title));
    }
    Delegate *dg = [Delegate new];
    w.delegate = dg;
    __block int notes = 0;
    id obs = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidBecomeKeyNotification object:w queue:nil usingBlock:^(NSNotification *n) {
        notes++;
    }];
    [w makeKeyAndOrderFront:nil];
    dumplog();
    printf("visible %d, key %d, main %d, number %ld, center notifications %d\n", w.visible, w.keyWindow, w.mainWindow, (long)w.windowNumber, notes);
    NSWindow *w2 = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 50, 50) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    w2.releasedWhenClosed = NO;
    w2.title = @"Two";
    [w2 makeKeyAndOrderFront:nil];
    dumplog();
    printf("two: key %d, one key %d, numbers differ %d\n", w2.keyWindow, w.keyWindow, w2.windowNumber != w.windowNumber);
    NSArray *nums = [NSWindow windowNumbersWithOptions:0];
    printf("window numbers front to back: two first %d, count %lu\n", [nums[0] integerValue] == w2.windowNumber, (unsigned long)nums.count);
    printf("window at (110,110): one %d; at (10,10): two %d; at (1000,800): %ld\n",
           [NSWindow windowNumberAtPoint:NSMakePoint(110, 110) belowWindowWithWindowNumber:0] == w.windowNumber,
           [NSWindow windowNumberAtPoint:NSMakePoint(10, 10) belowWindowWithWindowNumber:0] == w2.windowNumber,
           (long)[NSWindow windowNumberAtPoint:NSMakePoint(1000, 800) belowWindowWithWindowNumber:0]);
    [w2 orderOut:nil];
    dumplog();
    printf("two out: visible %d, number %ld, one key again %d\n", w2.visible, (long)w2.windowNumber, w.keyWindow);
    NSWindow *panel = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    [panel makeKeyAndOrderFront:nil];
    printf("borderless: can become key %d, key %d, visible %d, one still key %d\n", panel.canBecomeKeyWindow, panel.keyWindow, panel.visible, w.keyWindow);
    [panel orderOut:nil];
    [w setFrame:NSMakeRect(50, 60, 300, 228) display:YES];
    dumplog();
    printf("resized: frame %s, content %s, backing %zux%zu\n", r(w.frame), r(w.contentView.frame), CGBitmapContextGetWidth(w.graphicsContext.CGContext),
           CGBitmapContextGetHeight(w.graphicsContext.CGContext));
    [w setContentSize:NSMakeSize(100, 50)];
    dumplog();
    printf("content size 100x50: frame %s (top left kept)\n", r(w.frame));
    [w center];
    printf("centered: frame %s\n", r(w.frame));
    printf("to screen %s, from screen %s\n", r([w convertRectToScreen:NSMakeRect(1, 2, 3, 4)]), p([w convertPointFromScreen:w.frame.origin]));
    [w setFrameTopLeftPoint:NSMakePoint(0, 500)];
    printf("top left at (0,500): %s\n", r(w.frame));
    dumplog();
    [w zoom:nil];
    printf("zoomed %d: %s\n", w.zoomed, r(w.frame));
    [w zoom:nil];
    printf("unzoomed %d: %s\n", w.zoomed, r(w.frame));
    [LOG removeAllObjects];
    dg.refuse = YES;
    [w performClose:nil];
    dumplog();
    printf("refused: visible %d\n", w.visible);
    dg.refuse = NO;
    [w performClose:nil];
    dumplog();
    printf("closed: visible %d, key %d, key window none %d\n", w.visible, w.keyWindow, ![NSWindow windowNumbersWithOptions:0].count);
    [[NSNotificationCenter defaultCenter] removeObserver:obs];
    w.delegate = nil;
    printf("miniaturize: ");
    [w makeKeyAndOrderFront:nil];
    [w miniaturize:nil];
    printf("%d visible %d; ", w.miniaturized, w.visible);
    [w deminiaturize:nil];
    printf("back %d visible %d\n", w.miniaturized, w.visible);
    [w close];
    w.level = NSFloatingWindowLevel;
    printf("level %ld\n", (long)w.level);
}

static void drawing(void) {
    printf("-- drawing\n");
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 80) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    w.backgroundColor = [NSColor colorWithCalibratedRed:0 green:0 blue:1 alpha:1];
    Box *red = box(@"red", NSMakeRect(10, 10, 40, 30), [NSColor redColor]);
    Box *green = box(@"green", NSMakeRect(30, 20, 40, 30), [NSColor greenColor]);
    green.flip = YES;
    [w.contentView addSubview:red];
    [w.contentView addSubview:green];
    dumplog();
    [w display];
    dumplog();
    printf("background %s, red %s, overlap is green (front) %s, green %s, outside %s\n", pxs(w, 2, 2), pxs(w, 12, 12), pxs(w, 40, 30), pxs(w, 65, 45),
           pxs(w, 90, 70));
    printf("draws: red %ld rect %s, green %ld rect %s\n", (long)red.draws, r(red.last), (long)green.draws, r(green.last));
    [red setNeedsDisplayInRect:NSMakeRect(0, 0, 5, 5)];
    printf("needs display: window %d, red %d, green %d\n", w.viewsNeedDisplay, red.needsDisplay, green.needsDisplay);
    [w displayIfNeeded];
    dumplog();
    printf("partial: red %ld rect %s, green %ld (not in the region)\n", (long)red.draws, r(red.last), (long)green.draws);
    [w displayIfNeeded];
    printf("nothing dirty: red %ld\n", (long)red.draws);
    red.hidden = YES;
    [w displayIfNeeded];
    dumplog();
    printf("hidden: red area %s, red draws %ld\n", pxs(w, 12, 12), (long)red.draws);
    red.hidden = NO;
    red.alphaValue = 0.5;
    [w displayIfNeeded];
    dumplog();
    printf("half alpha: red area %s\n", pxs(w, 12, 12));
    red.alphaValue = 1;
    /* A subview outside its superview's bounds is clipped. */
    Box *child = box(@"child", NSMakeRect(-5, -5, 10, 10), [NSColor whiteColor]);
    [red addSubview:child];
    [w display];
    [LOG removeAllObjects];
    printf("clipped child: inside red %s, outside red %s\n", pxs(w, 12, 12), pxs(w, 7, 7));
    /* Caching a view's drawing in a bitmap. */
    NSBitmapImageRep *rep = [red bitmapImageRepForCachingDisplayInRect:red.bounds];
    [red cacheDisplayInRect:red.bounds toBitmapImageRep:rep];
    [LOG removeAllObjects];
    NSColor *c0 = [rep colorAtX:38 y:1];
    NSColor *c1 = [rep colorAtX:2 y:27];
    printf("cache %ldx%ld: top right red %.0f %.0f %.0f, bottom left white child %.0f %.0f %.0f\n", (long)rep.pixelsWide, (long)rep.pixelsHigh,
           c0.redComponent, c0.greenComponent, c0.blueComponent, c1.redComponent, c1.greenComponent, c1.blueComponent);
    /* lockFocus outside drawRect:. */
    [green lockFocus];
    [[NSColor blackColor] setFill];
    NSRectFill(NSMakeRect(0, 0, 4, 4));
    [green unlockFocus];
    printf("lockFocus on the flipped green view: top left of green %s, context after %s\n", pxs(w, 31, 48), [NSGraphicsContext currentContext] ? "a context" : "none");
    NSView *loose = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 5, 5)];
    printf("lockFocus with no window: ");
    fflush(stdout);
    [loose lockFocus];
    [loose unlockFocus];
    printf("no context %d\n", [NSGraphicsContext currentContext] == nil);
    printf("the window's context draws to the screen: ");
    [w setViewsNeedDisplay:YES];
    [w displayIfNeeded];
    [LOG removeAllObjects];
    printf("%d\n", [w.graphicsContext isDrawingToScreen]);
    /* Hit testing (the superview's coordinates). */
    NSView *cv = w.contentView;
    printf("hit (20,15) %s, (40,30) %s, (90,70) %s, (200,200) %s\n", s([cv hitTest:NSMakePoint(20, 15)].identifier),
           s([cv hitTest:NSMakePoint(40, 30)].identifier), [cv hitTest:NSMakePoint(90, 70)] == cv ? "content" : "?",
           [cv hitTest:NSMakePoint(200, 200)] ? "something" : "nil");
    printf("hit the clipped child outside red (7,7): %s; inside (12,12): %s\n", [cv hitTest:NSMakePoint(7, 7)] == cv ? "content" : "?",
           s([cv hitTest:NSMakePoint(12, 12)].identifier));
    printf("edges in an unflipped superview: (30,21) %s, top (30,50) %s, bottom (30,20) %s, right (70,30) %s\n",
           s([cv hitTest:NSMakePoint(30, 21)].identifier), s([cv hitTest:NSMakePoint(30, 50)].identifier),
           s([cv hitTest:NSMakePoint(30, 20)].identifier), [cv hitTest:NSMakePoint(70, 30)] == cv ? "content" : "?");
    /* In a flipped superview the edges swap: the top (minimum y) is in,
     * the bottom (maximum y) out. The box is flipped and not in a window;
     * its "superview" coordinates are unflipped, 100 high. */
    Box *fl = [[Box alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    fl.flip = YES;
    fl.identifier = @"flipped box";
    NSView *inner = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)];
    inner.identifier = @"inner";
    [fl addSubview:inner];
    printf("edges in a flipped superview: top y 10 %s, bottom y 30 %s\n", s([fl hitTest:NSMakePoint(15, 90)].identifier),
           s([fl hitTest:NSMakePoint(15, 70)].identifier));
    green.hidden = YES;
    printf("hidden green: (40,30) %s\n", s([cv hitTest:NSMakePoint(40, 30)].identifier));
    green.hidden = NO;
    printf("visibleRect of child %s\n", r(child.visibleRect));
    /* Resizing the window resizes the content view. */
    [w setFrame:NSMakeRect(0, 0, 50, 68) display:NO];
    printf("content view after resize %s, backing %zux%zu\n", r(cv.frame), CGBitmapContextGetWidth(w.graphicsContext.CGContext),
           CGBitmapContextGetHeight(w.graphicsContext.CGContext));
    [w close];
}

static void responders(void) {
    printf("-- responders\n");
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    Box *outer = box(@"outer", NSMakeRect(0, 0, 80, 80), nil);
    NSView *inner = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    [w.contentView addSubview:outer];
    [outer addSubview:inner];
    [LOG removeAllObjects];
    [inner mouseDown:nil];
    dumplog();
    printf("tryToPerform from inner: %d\n", [inner tryToPerform:@selector(customAction:) with:nil]);
    dumplog();
    printf("tryToPerform unknown: %d\n", [inner tryToPerform:@selector(nothingHere:) with:nil]);
    printf("make plain view first responder: %d, first is window %d\n", [w makeFirstResponder:inner], w.firstResponder == w);
    outer.takesFocus = YES;
    printf("make outer first responder: %d, first is outer %d\n", [w makeFirstResponder:outer], w.firstResponder == outer);
    outer.refusesToResign = YES;
    printf("outer refuses to resign: %d, still outer %d\n", [w makeFirstResponder:nil], w.firstResponder == outer);
    outer.refusesToResign = NO;
    outer.hidden = YES;
    printf("hiding outer: first is window %d\n", w.firstResponder == w);
    outer.hidden = NO;
    [w makeFirstResponder:outer];
    [outer removeFromSuperview];
    printf("removing outer: first is window %d\n", w.firstResponder == w);
    [LOG removeAllObjects];
    [w close];
}

static void cursors(void) {
    printf("-- cursors\n");
    printf("current is arrow %d, arrow same object %d, IBeam differs %d\n", NSCursor.currentCursor == NSCursor.arrowCursor,
           NSCursor.arrowCursor == NSCursor.arrowCursor, NSCursor.IBeamCursor != NSCursor.arrowCursor);
    [NSCursor.IBeamCursor push];
    printf("pushed IBeam: current %d\n", NSCursor.currentCursor == NSCursor.IBeamCursor);
    [NSCursor.pointingHandCursor set];
    printf("set hand: current %d\n", NSCursor.currentCursor == NSCursor.pointingHandCursor);
    [NSCursor pop];
    printf("popped: arrow %d\n", NSCursor.currentCursor == NSCursor.arrowCursor);
    [NSCursor pop];
    printf("pop on an empty stack: still arrow %d\n", NSCursor.currentCursor == NSCursor.arrowCursor);
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    NSCursor *mine = [[NSCursor alloc] initWithImage:img hotSpot:NSMakePoint(3, 4)];
    printf("image cursor: hot spot %s, image %d\n", p(mine.hotSpot), mine.image == img);
    [mine set];
    printf("set: current is mine %d\n", NSCursor.currentCursor == mine);
    [NSCursor.arrowCursor set];
}

int main(void) {
    @autoreleasepool {
        LOG = [NSMutableArray array];
        hierarchy();
        geometry();
        autoresizing();
        windows();
        drawing();
        responders();
        cursors();
    }
    return 0;
}
