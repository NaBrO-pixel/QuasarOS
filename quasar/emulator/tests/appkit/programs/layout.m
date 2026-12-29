/* AppKit A7c: Auto Layout - NSLayoutConstraint, the anchors, intrinsic
 * content sizes, priorities, unsatisfiable constraints, fittingSize,
 * updateConstraints (docs/FRAMEWORKS.md §7g). The scripted part resizes
 * the window; the snapshots (light, then dark) have no text. A12b:
 * baseline constraints and offsets, a row stack view aligned by first
 * baseline, NSTableView's style. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *F(NSView *v) {
    static char buf[4][64];
    static int k;
    k = (k + 1) % 4;
    NSRect r = v.frame;
    snprintf(buf[k], sizeof buf[k], "(%g %g %g %g)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}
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
@property BOOL report;
@end
@implementation Box
- (void)drawRect:(NSRect)r {
    NSArray *colors = @[ NSColor.controlAccentColor, NSColor.systemRedColor, NSColor.systemBlueColor, NSColor.separatorColor ];
    [colors[self.hue % 4] setFill];
    NSRectFill(self.bounds);
}
- (void)layout {
    [super layout];
    if (self.report) printf("layout: %s\n", F(self));
}
- (void)mouseDown:(NSEvent *)e {
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [self.window.contentView setNeedsDisplay:YES];
}
@end
static Box *box(int hue) {
    Box *b = [[Box alloc] initWithFrame:NSZeroRect];
    b.hue = hue;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

/* A view that adds its constraint in updateConstraints. */
@interface Late : Box
@property int updates;
@property BOOL added;
@end
@implementation Late
- (void)updateConstraints {
    self.updates++;
    if (!self.added) [self addConstraint:[self.widthAnchor constraintEqualToConstant:33]];
    self.added = YES;
    [super updateConstraints];
}
@end

static void model(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    NSView *cv = w.contentView;
    printf("defaults: translates %d, intrinsic (%g %g), hugging %g, resistance %g, requires %d\n",
           cv.translatesAutoresizingMaskIntoConstraints, cv.intrinsicContentSize.width, cv.intrinsicContentSize.height,
           [cv contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationHorizontal],
           [cv contentCompressionResistancePriorityForOrientation:NSLayoutConstraintOrientationVertical], NSView.requiresConstraintBasedLayout);

    /* Two boxes side by side, equal widths, b half as tall plus 10. */
    Box *a = box(0), *b = box(1);
    [cv addSubview:a];
    [cv addSubview:b];
    NSLayoutConstraint *gap = [b.leadingAnchor constraintEqualToAnchor:a.trailingAnchor constant:10];
    [NSLayoutConstraint activateConstraints:@[
        [a.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:20],
        [a.topAnchor constraintEqualToAnchor:cv.topAnchor constant:20], gap,
        [b.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-20],
        [a.widthAnchor constraintEqualToAnchor:b.widthAnchor], [a.heightAnchor constraintEqualToConstant:100],
        [b.heightAnchor constraintEqualToAnchor:a.heightAnchor multiplier:0.5 constant:10], [b.topAnchor constraintEqualToAnchor:a.topAnchor]
    ]];
    printf("before layout: a %s, needsLayout %d, held by the content view %lu, active %d\n", F(a), cv.needsLayout,
           (unsigned long)cv.constraints.count, gap.active);
    [w layoutIfNeeded];
    printf("side by side: a %s, b %s, needsLayout %d\n", F(a), F(b), cv.needsLayout);
    gap.constant = 30;
    [cv layoutSubtreeIfNeeded];
    printf("gap 30: a %s, b %s\n", F(a), F(b));

    /* Centred; priorities. */
    Box *c = box(2);
    [cv addSubview:c];
    [NSLayoutConstraint activateConstraints:@[
        [c.centerXAnchor constraintEqualToAnchor:cv.centerXAnchor], [c.centerYAnchor constraintEqualToAnchor:cv.centerYAnchor],
        [c.heightAnchor constraintEqualToConstant:40]
    ]];
    NSLayoutConstraint *want = [c.widthAnchor constraintEqualToConstant:300];
    want.priority = NSLayoutPriorityDefaultLow;
    NSLayoutConstraint *cap = [c.widthAnchor constraintLessThanOrEqualToConstant:200];
    cap.priority = NSLayoutPriorityDefaultHigh;
    NSLayoutConstraint *floor_ = [c.widthAnchor constraintGreaterThanOrEqualToConstant:250];
    [NSLayoutConstraint activateConstraints:@[ want, cap ]];
    [w layoutIfNeeded];
    printf("centred, wanting 300 @250 but at most 200 @750: %s\n", F(c));
    floor_.active = YES;
    [w layoutIfNeeded];
    printf("and at least 250 (required): %s\n", F(c));
    raises("priority of an active required constraint to 250", ^{ floor_.priority = 250; });
    floor_.active = NO;
    floor_.priority = 250;
    floor_.active = YES;
    [w layoutIfNeeded];
    printf("at least 250 @250 loses to at most 200 @750: %s, priority %g\n", F(c), floor_.priority);

    /* Intrinsic sizes and hugging: two labels in a row. */
    NSTextField *l1 = [NSTextField labelWithString:@"first"], *l2 = [NSTextField labelWithString:@"second label"];
    for (NSTextField *l in @[ l1, l2 ]) {
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [cv addSubview:l];
    }
    [l1 setContentHuggingPriority:NSLayoutPriorityDefaultHigh forOrientation:NSLayoutConstraintOrientationHorizontal];
    [NSLayoutConstraint activateConstraints:@[
        [l1.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:20], [l2.leadingAnchor constraintEqualToAnchor:l1.trailingAnchor constant:8],
        [l2.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-20], [l1.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-10],
        [l2.bottomAnchor constraintEqualToAnchor:l1.bottomAnchor]
    ]];
    [w layoutIfNeeded];
    NSSize i1 = l1.intrinsicContentSize;
    printf("labels: the hugging one keeps its width %d and height %d, the other reaches the margin %g; editable field width %g\n",
           l1.frame.size.width == i1.width, l1.frame.size.height == i1.height, NSMaxX(l2.frame),
           [NSTextField textFieldWithString:@"x"].intrinsicContentSize.width);
    CGFloat before = l1.frame.size.width;
    l1.stringValue = @"first, longer";
    [w layoutIfNeeded];
    printf("a longer label grows: %d\n", l1.frame.size.width > before);

    /* A view keeping its frame (translates) takes part fixed. */
    NSView *fixed = [[NSView alloc] initWithFrame:NSMakeRect(10, 10, 50, 50)];
    [cv addSubview:fixed];
    Box *g = box(3);
    [cv addSubview:g];
    [NSLayoutConstraint activateConstraints:@[
        [g.leadingAnchor constraintEqualToAnchor:fixed.trailingAnchor constant:5], [g.bottomAnchor constraintEqualToAnchor:fixed.bottomAnchor],
        [g.widthAnchor constraintEqualToConstant:20], [g.heightAnchor constraintEqualToAnchor:fixed.heightAnchor]
    ]];
    [w layoutIfNeeded];
    printf("beside a fixed view: %s (fixed %s)\n", F(g), F(fixed));
    fixed.frameOrigin = NSMakePoint(30, 20);
    [w layoutIfNeeded];
    printf("the fixed view moved: %s\n", F(g));

    /* Unsatisfiable: the later required constraint is broken (logged). */
    Box *u = box(0);
    [cv addSubview:u];
    [NSLayoutConstraint activateConstraints:@[
        [u.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor], [u.topAnchor constraintEqualToAnchor:cv.topAnchor],
        [u.heightAnchor constraintEqualToConstant:5], [u.widthAnchor constraintEqualToConstant:100]
    ]];
    NSLayoutConstraint *clash = [u.widthAnchor constraintEqualToConstant:120];
    clash.identifier = @"clash";
    clash.active = YES;
    [w layoutIfNeeded];
    printf("unsatisfiable: width %g (the later constraint broken), still active %d\n", u.frame.size.width, clash.active);
    clash.active = NO;

    /* Removing a view deactivates the constraints joining it to the rest. */
    NSUInteger held = cv.constraints.count;
    NSLayoutConstraint *joined = nil;
    for (NSLayoutConstraint *k in cv.constraints)
        if (k.firstItem == g && k.secondItem == fixed) joined = k;
    [g removeFromSuperview];
    printf("removed: g's constraint with the fixed view active %d, others kept %d, held %lu -> %lu, g's own width constraint kept %lu\n",
           joined.active, gap.active, (unsigned long)held, (unsigned long)cv.constraints.count, (unsigned long)g.constraints.count);

    /* fittingSize and updateConstraints. */
    NSView *holder = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 500)];
    Late *late = [[Late alloc] initWithFrame:NSZeroRect];
    late.translatesAutoresizingMaskIntoConstraints = NO;
    [holder addSubview:late];
    [NSLayoutConstraint activateConstraints:@[
        [late.leadingAnchor constraintEqualToAnchor:holder.leadingAnchor constant:10],
        [late.trailingAnchor constraintLessThanOrEqualToAnchor:holder.trailingAnchor constant:-10],
        [late.topAnchor constraintEqualToAnchor:holder.topAnchor constant:10], [late.bottomAnchor constraintLessThanOrEqualToAnchor:holder.bottomAnchor constant:-10],
        [late.heightAnchor constraintEqualToConstant:50]
    ]];
    late.needsUpdateConstraints = YES;
    NSSize fit = holder.fittingSize;
    printf("fittingSize %g x %g (updateConstraints %d, needs %d)\n", fit.width, fit.height, late.updates, late.needsUpdateConstraints);
    [holder layoutSubtreeIfNeeded];
    printf("outside a window: %s in %s\n", F(late), F(holder));

    /* The documented exceptions. */
    raises("a location constrained to a constant", ^{
        (void)[NSLayoutConstraint constraintWithItem:a attribute:NSLayoutAttributeLeft relatedBy:NSLayoutRelationEqual toItem:nil
                                           attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:5];
    });
    raises("x paired with y", ^{
        (void)[NSLayoutConstraint constraintWithItem:a attribute:NSLayoutAttributeLeft relatedBy:NSLayoutRelationEqual toItem:b
                                           attribute:NSLayoutAttributeTop multiplier:1 constant:0];
    });
    raises("anchors of different kinds", ^{ (void)[a.leadingAnchor constraintEqualToAnchor:(id)a.topAnchor]; });
    raises("a nil first item", ^{
        (void)[NSLayoutConstraint constraintWithItem:(id _Nonnull)nil attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual
                                              toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:5];
    });
    NSView *stray = [[NSView alloc] initWithFrame:NSZeroRect];
    raises("no common ancestor", ^{ [a.widthAnchor constraintEqualToAnchor:stray.widthAnchor].active = YES; });
    raises("addConstraint: outside the receiver's subtree", ^{ [stray addConstraint:[a.widthAnchor constraintEqualToConstant:1]]; });
    NSLayoutConstraint *wc = [NSLayoutConstraint constraintWithItem:a attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationGreaterThanOrEqual
                                                             toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:3 constant:7];
    printf("a constant constraint: first %d attr %ld rel %ld second %p attr %ld multiplier %g constant %g active %d\n", wc.firstItem == a,
           (long)wc.firstAttribute, (long)wc.relation, wc.secondItem, (long)wc.secondAttribute, wc.multiplier, wc.constant, wc.active);
    clash.identifier = @"named";
    printf("description mentions: %d %d\n", [clash.description containsString:@"'named'"], [clash.description containsString:@".width == 120"]);
    [w close];
}

/* A12b: baselines. A view's first baseline is firstBaselineOffsetFromTop
 * below its top, its last lastBaselineOffsetFromBottom above its bottom
 * (unflipped: y grows up here). */
@interface Offset : NSView
@end
@implementation Offset
- (CGFloat)firstBaselineOffsetFromTop { return 7; }
- (CGFloat)lastBaselineOffsetFromBottom { return 4; }
@end
static double first_y(NSView *v) { return NSMaxY(v.frame) - v.firstBaselineOffsetFromTop; }
static double last_y(NSView *v) { return NSMinY(v.frame) + v.lastBaselineOffsetFromBottom; }
static int near(double a, double b) { return a - b < 0.01 && b - a < 0.01; }
/* Frames are rounded to whole points by their edges: baselines solved
 * equal are within half a point. */
static int line(double a, double b) { return a - b <= 0.5 && b - a <= 0.5; }
static NSTextField *label(NSString *s, CGFloat size) {
    NSTextField *t = [NSTextField labelWithString:s];
    t.font = [NSFont systemFontOfSize:size];
    t.translatesAutoresizingMaskIntoConstraints = NO;
    return t;
}
static void baselines(void) {
    NSView *h = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 400)];
    NSTextField *small = label(@"Small", 11), *big = label(@"Big", 30);
    NSButton *button = [NSButton buttonWithTitle:@"Button" target:nil action:NULL];
    button.font = [NSFont systemFontOfSize:18];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    Box *plain = box(1);
    Offset *off = [[Offset alloc] initWithFrame:NSZeroRect];
    off.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *v in @[ small, big, button, plain, off ]) [h addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [big.leadingAnchor constraintEqualToAnchor:h.leadingAnchor constant:10], [big.topAnchor constraintEqualToAnchor:h.topAnchor constant:20],
        [small.leadingAnchor constraintEqualToAnchor:big.trailingAnchor constant:8],
        [small.firstBaselineAnchor constraintEqualToAnchor:big.firstBaselineAnchor],
        [button.leadingAnchor constraintEqualToAnchor:small.trailingAnchor constant:8],
        [NSLayoutConstraint constraintWithItem:button attribute:NSLayoutAttributeBaseline relatedBy:NSLayoutRelationEqual toItem:big
                                     attribute:NSLayoutAttributeLastBaseline multiplier:1 constant:0],
        [plain.leadingAnchor constraintEqualToAnchor:h.leadingAnchor constant:10], [plain.widthAnchor constraintEqualToConstant:20],
        [plain.heightAnchor constraintEqualToConstant:20], [plain.firstBaselineAnchor constraintEqualToAnchor:big.lastBaselineAnchor constant:30],
        [off.leadingAnchor constraintEqualToAnchor:plain.trailingAnchor constant:8], [off.widthAnchor constraintEqualToConstant:20],
        [off.heightAnchor constraintEqualToConstant:20], [off.lastBaselineAnchor constraintEqualToAnchor:plain.lastBaselineAnchor]
    ]];
    [h layoutSubtreeIfNeeded];
    printf("baselines: big's top at 20 %d, heights differ %d, first baselines equal %d (tops differ %d)\n", near(NSMaxY(big.frame), 380),
           !near(big.frame.size.height, small.frame.size.height), line(first_y(small), first_y(big)), !near(NSMaxY(small.frame), NSMaxY(big.frame)));
    printf("a text field's baseline is inside it %d %d, the first is its last %d, baselineOffsetFromBottom %d\n",
           big.firstBaselineOffsetFromTop > 0 && big.firstBaselineOffsetFromTop < big.frame.size.height,
           button.lastBaselineOffsetFromBottom > 0 && button.lastBaselineOffsetFromBottom < button.frame.size.height,
           near(first_y(big), last_y(big)), near(big.baselineOffsetFromBottom, big.lastBaselineOffsetFromBottom));
    printf("a button's (NSLayoutAttributeBaseline %ld) on big's last baseline %d\n", (long)NSLayoutAttributeBaseline, line(last_y(button), last_y(big)));
    printf("a plain view: offsets %g %g, its top 30 below big's baseline %d\n", plain.firstBaselineOffsetFromTop,
           plain.lastBaselineOffsetFromBottom, line(NSMaxY(plain.frame), last_y(big) - 30));
    printf("overridden offsets: bottom 4 below the plain view's %d\n", near(NSMinY(off.frame) + 4, NSMinY(plain.frame)));
    /* The offset follows the height: a field 20 taller has its baseline 10 lower. */
    CGFloat before = big.firstBaselineOffsetFromTop;
    NSLayoutConstraint *tall = [big.heightAnchor constraintEqualToConstant:big.frame.size.height + 20];
    tall.active = YES;
    [h layoutSubtreeIfNeeded];
    printf("20 taller: offset +%g, baselines still equal %d\n", big.firstBaselineOffsetFromTop - before, line(first_y(small), first_y(big)));
    NSLayoutConstraint *fc = [small.firstBaselineAnchor constraintEqualToAnchor:big.firstBaselineAnchor];
    printf("description mentions firstBaseline %d, attributes %ld %ld\n", [fc.description containsString:@"firstBaseline"],
           (long)fc.firstAttribute, (long)NSLayoutAttributeFirstBaseline);

    /* A row stack view aligned by first baseline. */
    NSTextField *s1 = label(@"One", 12), *s2 = label(@"Two", 26), *s3 = label(@"Three", 16);
    NSStackView *row = [NSStackView stackViewWithViews:@[ s1, s2, s3 ]];
    row.alignment = NSLayoutAttributeFirstBaseline;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [h addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:h.leadingAnchor], [row.bottomAnchor constraintEqualToAnchor:h.bottomAnchor]
    ]];
    [h layoutSubtreeIfNeeded];
    printf("a row by first baseline: equal %d %d, tops differ %d\n", line(first_y(s1), first_y(s2)), line(first_y(s3), first_y(s2)),
           !near(NSMaxY(s1.frame), NSMaxY(s2.frame)));

    raises("a baseline paired with a width", ^{
        (void)[NSLayoutConstraint constraintWithItem:small attribute:NSLayoutAttributeFirstBaseline relatedBy:NSLayoutRelationEqual
                                              toItem:big attribute:NSLayoutAttributeWidth multiplier:1 constant:0];
    });
    raises("a baseline paired with leading", ^{ (void)[small.firstBaselineAnchor constraintEqualToAnchor:(id)big.leadingAnchor]; });
    raises("a baseline constrained to a constant", ^{
        (void)[NSLayoutConstraint constraintWithItem:small attribute:NSLayoutAttributeLastBaseline relatedBy:NSLayoutRelationEqual
                                              toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:5];
    });
    raises("attribute 13 (leftMargin)", ^{
        (void)[NSLayoutConstraint constraintWithItem:small attribute:(NSLayoutAttribute)13 relatedBy:NSLayoutRelationEqual
                                              toItem:big attribute:NSLayoutAttributeLeft multiplier:1 constant:0];
    });

    /* NSTableView's style. */
    NSTableView *tv = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    printf("table style %ld effective %ld", (long)tv.style, (long)tv.effectiveStyle);
    tv.style = NSTableViewStyleInset;
    printf(", inset %ld effective %ld\n", (long)tv.style, (long)tv.effectiveStyle);
    raises("table style 9", ^{ tv.style = (NSTableViewStyle)9; });
    printf("style kept after the refusal %ld\n", (long)tv.style);
}

@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property (strong) NSWindow *window;
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered defer:NO];
    NSView *cv = self.window.contentView;
    Box *left = box(0), *right = box(2), *bar = box(3);
    right.report = YES;
    for (NSView *v in @[ left, right, bar ]) [cv addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [left.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:10], [left.topAnchor constraintEqualToAnchor:cv.topAnchor constant:10],
        [left.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-10], [left.widthAnchor constraintEqualToConstant:80],
        [right.leadingAnchor constraintEqualToAnchor:left.trailingAnchor constant:10],
        [right.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-10], [right.topAnchor constraintEqualToAnchor:left.topAnchor],
        [right.bottomAnchor constraintEqualToAnchor:left.bottomAnchor], [bar.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:10],
        [bar.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-10], [bar.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-10],
        [bar.heightAnchor constraintEqualToConstant:30]
    ]];
    [self.window makeKeyAndOrderFront:nil];
}
@end

static App *APP;
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        model();
        baselines();
        fflush(stdout);
        APP = [App new];
        [NSApplication sharedApplication].delegate = APP;
    }
    return NSApplicationMain(argc, argv);
}
