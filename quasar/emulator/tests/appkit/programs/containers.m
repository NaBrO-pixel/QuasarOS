/* AppKit A7c: NSStackView, NSSplitView, NSTabView and NSTabViewItem,
 * NSViewController and NSWindowController (docs/FRAMEWORKS.md §7g). The
 * scripted part drags a split view's divider (then collapses a pane),
 * clicks a tab and a stacked box; the snapshots (light, then dark) have no
 * text. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *F(NSView *v) {
    static char buf[8][64];
    static int k;
    k = (k + 1) % 8;
    NSRect r = v.frame;
    snprintf(buf[k], sizeof buf[k], "(%g %g %g %g)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}
static const char *R(NSRect r) {
    static char buf[4][64];
    static int k;
    k = (k + 1) % 4;
    snprintf(buf[k], sizeof buf[k], "(%g %g %g %g)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}
static const char *S(NSString *s) { return s ? s.UTF8String : "nil"; }
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

@interface Box : NSView
@property int hue;
@property (copy) void (^clicked)(void);
@end
@implementation Box
- (void)drawRect:(NSRect)r {
    NSArray *colors = @[ NSColor.controlAccentColor, NSColor.systemRedColor, NSColor.systemBlueColor, NSColor.systemGreenColor ];
    [colors[self.hue % 4] setFill];
    NSRectFill(self.bounds);
}
- (void)mouseDown:(NSEvent *)e {
    if (self.clicked) self.clicked();
}
@end
static Box *box(int hue, NSRect r) {
    Box *b = [[Box alloc] initWithFrame:r];
    b.hue = hue;
    return b;
}

/* A view with an intrinsic size. */
@interface Sized : NSView
@property NSSize size;
@end
@implementation Sized
- (NSSize)intrinsicContentSize { return self.size; }
@end
static Sized *sized(CGFloat w, CGFloat h) {
    Sized *s = [[Sized alloc] initWithFrame:NSZeroRect];
    s.size = NSMakeSize(w, h);
    return s;
}

static void stacks(void) {
    Sized *a = sized(40, 20), *b = sized(60, 40), *c = sized(30, 30);
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    NSStackView *st = [NSStackView stackViewWithViews:@[ a, b, c ]];
    st.frame = NSMakeRect(0, 0, 300, 100);
    [root addSubview:st];
    printf("stack defaults: orientation %ld, alignment centerY %d, spacing %g, distribution %ld, detaches %d, hugging %g, arranged %lu, subviews %lu, "
           "translates %d, custom spacing default %d\n",
           (long)st.orientation, st.alignment == NSLayoutAttributeCenterY, st.spacing, (long)st.distribution, st.detachesHiddenViews,
           [st huggingPriorityForOrientation:NSLayoutConstraintOrientationHorizontal], (unsigned long)st.arrangedSubviews.count,
           (unsigned long)st.subviews.count, a.translatesAutoresizingMaskIntoConstraints, [st customSpacingAfterView:a] == NSStackViewSpacingUseDefault);
    st.edgeInsets = NSEdgeInsetsMake(5, 10, 5, 10);
    NSEdgeInsets in = st.edgeInsets;
    printf("insets: %g %g %g %g\n", in.top, in.left, in.bottom, in.right);
    [root layoutSubtreeIfNeeded];
    printf("gravity: %s %s %s\n", F(a), F(b), F(c));
    [c setContentHuggingPriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    const char *names[] = { "fill", "fill equally", "fill proportionally", "equal spacing", "equal centering" };
    for (int d = 0; d <= 4; d++) {
        st.distribution = d;
        [root layoutSubtreeIfNeeded];
        printf("%s: %s %s %s\n", names[d], F(a), F(b), F(c));
    }
    st.distribution = NSStackViewDistributionGravityAreas;
    st.alignment = NSLayoutAttributeTop;
    [root layoutSubtreeIfNeeded];
    printf("top: %s %s %s\n", F(a), F(b), F(c));
    st.alignment = NSLayoutAttributeBottom;
    [root layoutSubtreeIfNeeded];
    printf("bottom: %s %s %s\n", F(a), F(b), F(c));
    st.alignment = NSLayoutAttributeCenterY;
    [st setCustomSpacing:20 afterView:a];
    [root layoutSubtreeIfNeeded];
    printf("custom spacing %g: %s %s\n", [st customSpacingAfterView:a], F(b), F(c));
    [st setCustomSpacing:NSStackViewSpacingUseDefault afterView:a];
    b.hidden = YES;
    [root layoutSubtreeIfNeeded];
    printf("hidden middle: %s, the hidden one keeps %s\n", F(c), F(b));
    st.detachesHiddenViews = NO;
    [root layoutSubtreeIfNeeded];
    printf("not detached: %s\n", F(c));
    st.detachesHiddenViews = YES;
    b.hidden = NO;
    [root layoutSubtreeIfNeeded];
    printf("shown again: %s\n", F(c));
    [st removeArrangedSubview:a];
    [root layoutSubtreeIfNeeded];
    printf("removed from the arranged: arranged %lu, subviews %lu, still a subview %d, %s\n", (unsigned long)st.arrangedSubviews.count,
           (unsigned long)st.subviews.count, a.superview == st, F(b));
    [b removeFromSuperview];
    printf("removed from the superview: arranged %lu, first %d\n", (unsigned long)st.arrangedSubviews.count, st.arrangedSubviews.firstObject == c);
    [st insertArrangedSubview:b atIndex:0];
    [st insertArrangedSubview:a atIndex:1];
    [root layoutSubtreeIfNeeded];
    printf("inserted: order %d %d %d, %s %s %s\n", st.arrangedSubviews[0] == b, st.arrangedSubviews[1] == a, st.arrangedSubviews[2] == c, F(b), F(a), F(c));
    raises("insert beyond", ^{ [st insertArrangedSubview:sized(1, 1) atIndex:9]; });
    raises("unknown distribution", ^{ st.distribution = 9; });
    raises("nil view", ^{ [st addArrangedSubview:(NSView *)nil]; });

    /* A column, aligned to the leading edge. */
    NSView *root2 = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 300)];
    Sized *p = sized(50, 20), *q = sized(80, 30);
    NSStackView *col = [NSStackView stackViewWithViews:@[ p, q ]];
    col.orientation = NSUserInterfaceLayoutOrientationVertical;
    printf("column: alignment centerX %d\n", col.alignment == NSLayoutAttributeCenterX);
    col.frame = NSMakeRect(0, 0, 200, 300);
    col.spacing = 4;
    [root2 addSubview:col];
    [root2 layoutSubtreeIfNeeded];
    printf("column centred: %s %s\n", F(p), F(q));
    col.alignment = NSLayoutAttributeLeading;
    [root2 layoutSubtreeIfNeeded];
    printf("column leading: %s %s\n", F(p), F(q));
    col.alignment = NSLayoutAttributeCenterX;
    col.edgeInsets = NSEdgeInsetsMake(0, 10, 0, 50);
    [root2 layoutSubtreeIfNeeded];
    printf("column centred between insets 10 and 50: %s %s\n", F(p), F(q));

    /* A stack sized by its views. */
    NSStackView *fit = [NSStackView stackViewWithViews:@[ sized(40, 20), sized(60, 40) ]];
    fit.translatesAutoresizingMaskIntoConstraints = NO;
    NSSize fs = fit.fittingSize;
    printf("fitting: %g x %g\n", fs.width, fs.height);
}

@interface SplitWatch : NSObject <NSSplitViewDelegate>
@property int will, did;
@property BOOL onlyLast;
@end
@implementation SplitWatch
- (void)splitViewWillResizeSubviews:(NSNotification *)n { self.will++; }
- (void)splitViewDidResizeSubviews:(NSNotification *)n { self.did++; }
- (BOOL)splitView:(NSSplitView *)s shouldAdjustSizeOfSubview:(NSView *)v { return v == s.subviews.lastObject; }
@end

static void splits(void) {
    NSSplitView *sp = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    printf("split defaults: vertical %d, style %ld, thickness %g, flipped %d\n", sp.isVertical, (long)sp.dividerStyle, sp.dividerThickness, sp.isFlipped);
    sp.vertical = YES;
    NSView *a = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 100)];
    NSView *b = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    NSView *c = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 150, 100)];
    for (NSView *v in @[ a, b, c ]) [sp addSubview:v];
    __block int notes = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:NSSplitViewDidResizeSubviewsNotification object:sp queue:nil
                                                           usingBlock:^(NSNotification *n) { notes++; }];
    [sp adjustSubviews];
    printf("adjusted: %s %s %s, notifications %d\n", F(a), F(b), F(c), notes);
    printf("divider 0 range: %g to %g; divider 1: %g to %g\n", [sp minPossiblePositionOfDividerAtIndex:0], [sp maxPossiblePositionOfDividerAtIndex:0],
           [sp minPossiblePositionOfDividerAtIndex:1], [sp maxPossiblePositionOfDividerAtIndex:1]);
    [sp setPosition:100 ofDividerAtIndex:0];
    printf("divider 0 at 100: %s %s %s\n", F(a), F(b), F(c));
    [sp setPosition:-50 ofDividerAtIndex:0];
    printf("divider 0 at -50: %s %s, collapsed %d, notifications %d\n", F(a), F(b), [sp isSubviewCollapsed:a], notes);
    [sp setPosition:60 ofDividerAtIndex:0];
    SplitWatch *watch = [SplitWatch new];
    sp.delegate = watch;
    [sp setFrameSize:NSMakeSize(400, 100)];
    printf("grown with only the last adjustable: %s %s %s, delegate %d %d\n", F(a), F(b), F(c), watch.will, watch.did);
    sp.delegate = nil;
    [sp setFrameSize:NSMakeSize(200, 100)];
    printf("shrunk in proportion: %s %s %s\n", F(a), F(b), F(c));
    sp.dividerStyle = NSSplitViewDividerStyleThin;
    printf("thin: thickness %g, %s %s %s\n", sp.dividerThickness, F(a), F(b), F(c));
    sp.vertical = NO;
    printf("horizontal: %s %s %s\n", F(a), F(b), F(c));
    [c removeFromSuperview];
    [sp layout];
    printf("one removed: %s %s\n", F(a), F(b));
    raises("divider beyond", ^{ [sp minPossiblePositionOfDividerAtIndex:1]; });
    raises("unknown style", ^{ sp.dividerStyle = 0; });
    [NSNotificationCenter.defaultCenter removeObserver:token];
}

@interface TabWatch : NSObject <NSTabViewDelegate>
@property BOOL refuse;
@end
@implementation TabWatch
- (BOOL)tabView:(NSTabView *)t shouldSelectTabViewItem:(NSTabViewItem *)item {
    printf("  should select %s: %s\n", S(item.label), self.refuse ? "no" : "yes");
    return !self.refuse;
}
- (void)tabView:(NSTabView *)t willSelectTabViewItem:(NSTabViewItem *)item { printf("  will select %s\n", S(item.label)); }
- (void)tabView:(NSTabView *)t didSelectTabViewItem:(NSTabViewItem *)item { printf("  did select %s\n", S(item.label)); }
- (void)tabViewDidChangeNumberOfTabViewItems:(NSTabView *)t { printf("  now %ld items\n", (long)t.numberOfTabViewItems); }
@end

static void tabs(void) {
    NSTabView *tv = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
    printf("tab defaults: type %lu, items %ld, selected %d, background %d, content %s\n", (unsigned long)tv.tabViewType, (long)tv.numberOfTabViewItems,
           tv.selectedTabViewItem != nil, tv.drawsBackground, R(tv.contentRect));
    TabWatch *watch = [TabWatch new];
    tv.delegate = watch;
    NSTabViewItem *one = [[NSTabViewItem alloc] initWithIdentifier:@"one"];
    one.label = @"One";
    one.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    NSTabViewItem *two = [[NSTabViewItem alloc] initWithIdentifier:@"two"];
    two.label = @"Two";
    two.view = [[NSView alloc] initWithFrame:NSZeroRect];
    printf("adding:\n");
    [tv addTabViewItem:one];
    [tv addTabViewItem:two];
    printf("first selected %d, its view in %d at %s, states %lu %lu, tab view %d\n", tv.selectedTabViewItem == one, one.view.superview == tv, F(one.view),
           (unsigned long)one.tabState, (unsigned long)two.tabState, one.tabView == tv);
    printf("selecting the second:\n");
    [tv selectTabViewItemAtIndex:1];
    printf("selected %s, first view out %d, second in %d at %s\n", S(tv.selectedTabViewItem.label), one.view.superview == nil, two.view.superview == tv,
           F(two.view));
    watch.refuse = YES;
    printf("refused:\n");
    [tv selectTabViewItemWithIdentifier:@"one"];
    printf("still %s\n", S(tv.selectedTabViewItem.label));
    watch.refuse = NO;
    printf("previous, next, first, last:\n");
    [tv selectPreviousTabViewItem:nil];
    [tv selectNextTabViewItem:nil];
    [tv selectFirstTabViewItem:nil];
    [tv selectLastTabViewItem:nil];
    printf("index of two %ld, of nope %d, item 0 %d\n", (long)[tv indexOfTabViewItemWithIdentifier:@"two"],
           [tv indexOfTabViewItemWithIdentifier:@"nope"] == NSNotFound, [tv tabViewItemAtIndex:0] == one);
    NSRect tab0 = NSMakeRect(0, 0, 0, 0);
    for (CGFloat x = 0; x < 200; x++) {
        if ([tv tabViewItemAtPoint:NSMakePoint(x, 140)] == one) {
            tab0.origin.x = x;
            break;
        }
    }
    printf("first tab starts at x %g; nothing below the tabs %d\n", tab0.origin.x, [tv tabViewItemAtPoint:NSMakePoint(100, 60)] == nil);
    NSTabViewItem *three = [[NSTabViewItem alloc] initWithIdentifier:@"three"];
    three.label = @"Three";
    printf("inserting at 1:\n");
    [tv insertTabViewItem:three atIndex:1];
    printf("removing the selected:\n");
    [tv removeTabViewItem:two];
    printf("selected %s, removed one's tab view nil %d, its view out %d\n", S(tv.selectedTabViewItem.label), two.tabView == nil, two.view.superview == nil);
    [tv setFrameSize:NSMakeSize(300, 200)];
    tv.tabViewType = NSNoTabsBezelBorder;
    printf("no tabs: content %s, minimum %g x %g\n", R(tv.contentRect), tv.minimumSize.width, tv.minimumSize.height);
    tv.tabViewType = NSNoTabsNoBorder;
    printf("no border: content %s\n", R(tv.contentRect));
    raises("insert beyond", ^{ [tv insertTabViewItem:[[NSTabViewItem alloc] initWithIdentifier:@"x"] atIndex:9]; });
    raises("item beyond", ^{ [tv tabViewItemAtIndex:7]; });
    raises("unknown identifier", ^{ [tv selectTabViewItemWithIdentifier:@"nope"]; });
    raises("tabs on the left", ^{ tv.tabViewType = 1; });
}

/* A view controller that makes its view. */
@interface Pane : NSViewController
@property int hue;
@property(strong) NSViewController *addOnAppear;
@end
@implementation Pane
- (void)loadView {
    printf("  %s: loadView\n", S(self.title));
    self.view = box(self.hue, NSMakeRect(0, 0, 120, 80));
}
- (void)viewDidLoad { printf("  %s: viewDidLoad\n", S(self.title)); }
- (void)viewWillAppear {
    printf("  %s: viewWillAppear\n", S(self.title));
    if (self.addOnAppear) {
        [self.view addSubview:self.addOnAppear.view];
        self.addOnAppear = nil;
    }
}
- (void)viewDidAppear { printf("  %s: viewDidAppear\n", S(self.title)); }
- (void)viewWillDisappear { printf("  %s: viewWillDisappear\n", S(self.title)); }
- (void)viewDidDisappear { printf("  %s: viewDidDisappear\n", S(self.title)); }
@end
static Pane *pane(NSString *title, int hue) {
    Pane *p = [[Pane alloc] initWithNibName:nil bundle:nil];
    p.title = title;
    p.hue = hue;
    return p;
}

static void controllers(void) {
    Pane *p = pane(@"main", 0);
    printf("loaded %d\n", p.isViewLoaded);
    printf("view:\n");
    NSView *v = p.view;
    printf("loaded %d, the view's next responder is the controller %d, second use loads nothing:\n", p.isViewLoaded, v.nextResponder == p);
    (void)p.view;
    raises("plain view controller", ^{ (void)[NSViewController new].view; });
    NSViewController *nib = [[NSViewController alloc] initWithNibName:@"Main" bundle:nil];
    printf("nib name %s\n", S(nib.nibName));
    raises("nib", ^{ (void)nib.view; });

    Pane *c1 = pane(@"c1", 1), *c2 = pane(@"c2", 2), *c3 = pane(@"c3", 3);
    [p addChildViewController:c1];
    [p addChildViewController:c2];
    [p insertChildViewController:c3 atIndex:0];
    printf("children: %lu, order %d %d %d, parent %d\n", (unsigned long)p.childViewControllers.count, p.childViewControllers[0] == c3,
           p.childViewControllers[1] == c1, p.childViewControllers[2] == c2, c1.parentViewController == p);
    [c3 removeFromParentViewController];
    [p removeChildViewControllerAtIndex:1];
    Pane *other = pane(@"other", 0);
    [other addChildViewController:c1];
    printf("after removals and a move: %lu, c1's parent other %d, c3's nil %d\n", (unsigned long)p.childViewControllers.count,
           c1.parentViewController == other, c3.parentViewController == nil);
    raises("child beyond", ^{ [p insertChildViewController:c3 atIndex:5]; });
    raises("own child", ^{ [p addChildViewController:p]; });
    p.representedObject = @"thing";
    p.preferredContentSize = NSMakeSize(10, 20);
    printf("represented %s, preferred %g x %g\n", S(p.representedObject), p.preferredContentSize.width, p.preferredContentSize.height);

    NSWindow *w = [NSWindow windowWithContentViewController:p];
    w.releasedWhenClosed = NO;
    printf("window: title %s, content is the view %d, content size %g x %g, controller %d, style %lu, chain view->controller %d, controller->window %d\n",
           S(w.title), w.contentView == v, w.contentView.frame.size.width, w.contentView.frame.size.height, w.contentViewController == p,
           (unsigned long)w.styleMask, v.nextResponder == p, p.nextResponder == w);
    NSWindowController *wc = [[NSWindowController alloc] initWithWindow:w];
    printf("window controller: window's %d, next responder %d, loaded %d, owner %d, nib %s, content view controller %d\n", w.windowController == wc,
           w.nextResponder == wc, wc.isWindowLoaded, wc.owner == wc, S(wc.windowNibName), wc.contentViewController == p);
    printf("show:\n");
    [wc showWindow:nil];
    printf("visible %d\n", w.isVisible);
    printf("shown again while visible (nothing more):\n");
    [wc showWindow:nil];
    Pane *inner = pane(@"inner", 2);
    printf("a child's view added:\n");
    [v addSubview:inner.view];
    printf("chain: inner view -> inner %d -> main's view %d\n", inner.view.nextResponder == inner, inner.nextResponder == v);
    printf("removed:\n");
    [inner.view removeFromSuperview];
    printf("chain after: %d %d\n", inner.view.nextResponder == inner, inner.nextResponder == nil);
    p.title = @"renamed";
    printf("window title follows: %s\n", S(w.title));
    printf("close:\n");
    [wc close];
    printf("visible %d\n", w.isVisible);
    printf("shown again after closing, main adding a child's view in viewWillAppear (the child appears once):\n");
    Pane *late = pane(@"late", 3);
    ((Pane *)wc.contentViewController).addOnAppear = late;
    [wc showWindow:nil];
    [wc close];

    NSWindowController *nibc = [[NSWindowController alloc] initWithWindowNibName:@"Document"];
    printf("nib controller: nib %s, owner %d, loaded %d\n", S(nibc.windowNibName), nibc.owner == nibc, nibc.isWindowLoaded);
    raises("window nib", ^{ (void)nibc.window; });
    wc.document = @"doc";
    printf("document %s, title for %s\n", S(wc.document), S([wc windowTitleForDocumentDisplayName:@"Untitled"]));
    raises("not a view controller", ^{ w.contentViewController = (NSViewController *)@"x"; });
}

@interface App : NSObject <NSApplicationDelegate, NSSplitViewDelegate, NSTabViewDelegate>
@property (strong) NSWindow *window;
@property (strong) NSSplitView *split;
@property (strong) NSTabView *tabs;
@end
@implementation App
- (BOOL)splitView:(NSSplitView *)s canCollapseSubview:(NSView *)v { return v == s.subviews.firstObject; }
- (CGFloat)splitView:(NSSplitView *)s constrainMinCoordinate:(CGFloat)p ofSubviewAt:(NSInteger)i { return p + 40; }
- (CGFloat)splitView:(NSSplitView *)s constrainMaxCoordinate:(CGFloat)p ofSubviewAt:(NSInteger)i { return p - 60; }
- (void)tabView:(NSTabView *)t didSelectTabViewItem:(NSTabViewItem *)item {
    printf("tab %ld selected; split %s %s\n", (long)[t indexOfTabViewItem:item], F(self.split.subviews[0]), F(self.split.subviews[1]));
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 320, 220) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    NSView *cv = self.window.contentView;
    self.split = [[NSSplitView alloc] initWithFrame:NSMakeRect(10, 60, 300, 150)];
    self.split.vertical = YES;
    self.split.delegate = self;
    [self.split addSubview:box(0, NSMakeRect(0, 0, 100, 150))];
    self.tabs = [[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 191, 150)];
    for (int i = 0; i < 2; i++) {
        NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:@(i)];
        item.view = box(1 + i, NSZeroRect);
        [self.tabs addTabViewItem:item];
    }
    self.tabs.delegate = self;
    [self.split addSubview:self.tabs];
    [cv addSubview:self.split];
    NSStackView *st = [NSStackView stackViewWithViews:@[ box(3, NSZeroRect), box(0, NSZeroRect), box(1, NSZeroRect) ]];
    st.frame = NSMakeRect(10, 10, 300, 40);
    st.distribution = NSStackViewDistributionFillEqually;
    st.alignment = NSLayoutAttributeHeight;
    st.spacing = 6;
    for (NSView *b in st.arrangedSubviews) [b.heightAnchor constraintEqualToAnchor:st.heightAnchor].active = YES;
    __weak App *me = self;
    ((Box *)st.arrangedSubviews[0]).clicked = ^{
        App *a = me;
        printf("box clicked; split %s %s, first collapsed %d; stack %s\n", F(a.split.subviews[0]), F(a.split.subviews[1]),
               [a.split isSubviewCollapsed:a.split.subviews[0]], F(st.arrangedSubviews[1]));
        a.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [a.window.contentView setNeedsDisplay:YES];
    };
    [cv addSubview:st];
    [self.window makeKeyAndOrderFront:nil];
}
@end

static App *APP;
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        stacks();
        splits();
        tabs();
        controllers();
        fflush(stdout);
        APP = [App new];
        [NSApplication sharedApplication].delegate = APP;
    }
    return NSApplicationMain(argc, argv);
}
