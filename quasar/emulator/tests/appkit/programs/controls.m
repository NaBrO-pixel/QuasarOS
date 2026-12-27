/* AppKit A6a: cells, controls, buttons, NSBox, NSImageView,
 * NSProgressIndicator and the key view loop (docs/FRAMEWORKS.md §7e).
 * The first part checks values and states against AppKit's documented
 * behaviour; the second is driven by controls.script (clicks, Tab, the
 * space bar, Return and Escape as key equivalents). The window's controls
 * have no titles, so its snapshots (light, then dark) need no fonts. */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }
static long tagof(id r) { return [r isKindOfClass:NSView.class] ? (long)((NSView *)r).tag : -100; }

@interface Target : NSObject
@property int count;
@property (strong) id last;
@end
@implementation Target
- (void)hit:(id)sender {
    self.count++;
    self.last = sender;
}
@end

static void values(void) {
    NSCell *c = [NSCell new];
    printf("cell: tag %ld, type %lu, string \"%s\", enabled %d, state %ld, target %p, action %s\n", (long)c.tag,
           (unsigned long)c.type, s(c.stringValue), c.enabled, (long)c.state, (__bridge void *)c.target,
           c.action ? sel_getName(c.action) : "NULL");
    c.tag = 5;
    c.target = c;
    printf("cell: setTag: and setTarget: are ignored: tag %ld, target nil %d\n", (long)c.tag, c.target == nil);
    c.stringValue = @"12.75";
    printf("cell: \"12.75\": double %.2f, int %d, integer %ld, float %.2f\n", c.doubleValue, c.intValue,
           (long)c.integerValue, c.floatValue);
    c.integerValue = 42;
    printf("cell: setIntegerValue: 42 -> string \"%s\", object %s\n", s(c.stringValue),
           [c.objectValue isKindOfClass:NSNumber.class] ? "a number" : "not a number");
    c.doubleValue = 0.5;
    printf("cell: setDoubleValue: 0.5 -> \"%s\"\n", s(c.stringValue));
    c.objectValue = nil;
    printf("cell: objectValue nil -> string \"%s\", double %.1f\n", s(c.stringValue), c.doubleValue);
    NSCell *t = [[NSCell alloc] initTextCell:@"hello"];
    NSCell *copy = [t copy];
    t.stringValue = @"changed";
    printf("text cell: type %lu, \"%s\"; its copy keeps \"%s\"\n", (unsigned long)t.type, s(t.stringValue),
           s(copy.stringValue));

    /* States: anything but off and mixed is on; mixed only when allowed. */
    c.state = 7;
    printf("state: set 7 -> %ld; ", (long)c.state);
    c.state = NSControlStateValueMixed;
    printf("mixed not allowed -> %ld; ", (long)c.state);
    c.allowsMixedState = YES;
    c.state = NSControlStateValueMixed;
    printf("allowed -> %ld\n", (long)c.state);
    c.state = NSControlStateValueOn;
    printf("cycle with mixed:");
    for (int i = 0; i < 4; i++) {
        printf(" %ld(next %ld)", (long)c.state, (long)c.nextState);
        [c setNextState];
    }
    c.allowsMixedState = NO;
    printf("; without:");
    for (int i = 0; i < 3; i++) {
        printf(" %ld", (long)c.state);
        [c setNextState];
    }
    printf("\n");

    NSActionCell *a = [NSActionCell new];
    Target *tg = [Target new];
    a.tag = 9;
    a.target = tg;
    a.action = @selector(hit:);
    printf("action cell: tag %ld, target set %d, action %s\n", (long)a.tag, a.target == tg, sel_getName(a.action));

    NSButtonCell *bc = [NSButtonCell new];
    printf("button cell: title \"%s\", tag %ld, alignment %ld, bezel %lu, alt \"%s\", key \"%s\"\n", s(bc.title),
           (long)bc.tag, (long)bc.alignment, (unsigned long)bc.bezelStyle, s(bc.alternateTitle), s(bc.keyEquivalent));
    bc.title = @"Go";
    bc.state = NSControlStateValueOn;
    printf("button cell: title \"%s\", stringValue \"%s\" (its state), objectValue %s\n", s(bc.title),
           s(bc.stringValue), [bc.objectValue description].UTF8String);
}

static void controls(void) {
    printf("cell classes: NSControl %s, NSButton %s, NSImageView %s\n", class_getName(NSControl.cellClass),
           class_getName(NSButton.cellClass), class_getName(NSImageView.cellClass));
    NSControl *k = [[NSControl alloc] initWithFrame:NSMakeRect(0, 0, 50, 20)];
    printf("control: cell %s whose controlView is it %d; tag %ld, accepts first responder %d\n",
           class_getName([k.cell class]), [k.cell controlView] == k, (long)k.tag, k.acceptsFirstResponder);
    k.stringValue = @"3.5";
    k.tag = 11;
    printf("control: values from the cell: double %.1f, int %d, cell's tag %ld\n", k.doubleValue, k.intValue,
           (long)[k.cell tag]);
    k.enabled = NO;
    printf("control: disabled, cell enabled %d, accepts first responder %d\n", [k.cell isEnabled],
           k.acceptsFirstResponder);
    k.enabled = YES;
    k.refusesFirstResponder = YES;
    printf("control: refuses first responder, accepts %d\n", k.acceptsFirstResponder);
    NSCell *other = [[NSActionCell alloc] initTextCell:@"x"];
    NSCell *old = k.cell;
    k.cell = other;
    printf("control: setCell: new controlView %d, old controlView nil %d, string \"%s\"\n",
           other.controlView == k, old.controlView == nil, s(k.stringValue));

    /* sendAction:to: without an NSApp goes straight to the target. */
    Target *tg = [Target new];
    printf("sendAction: to a target %d, count %d, sender %d; NULL action %d; no such method %d\n",
           [k sendAction:@selector(hit:) to:tg], tg.count, tg.last == k, [k sendAction:NULL to:tg],
           [k sendAction:@selector(missing:) to:tg]);

    NSButton *b = [NSButton new];
    printf("button: title \"%s\", state %ld, bezel %lu, frame %s\n", s(b.title), (long)b.state,
           (unsigned long)b.bezelStyle, NSStringFromRect(b.frame).UTF8String);
    [b setButtonType:NSButtonTypeSwitch];
    b.target = tg;
    b.action = @selector(hit:);
    [b performClick:nil];
    printf("switch: click -> state %ld, actions %d; ", (long)b.state, tg.count);
    [b performClick:nil];
    printf("again -> %ld; ", (long)b.state);
    b.allowsMixedState = YES;
    b.state = NSControlStateValueOn;
    [b performClick:nil];
    printf("mixed allowed, on -> %ld; ", (long)b.state);
    [b performClick:nil];
    printf("-> %ld\n", (long)b.state);
    b.enabled = NO;
    int before = tg.count;
    [b performClick:nil];
    printf("disabled: click sends nothing %d, state %ld\n", tg.count == before, (long)b.state);

    NSButton *p = [NSButton buttonWithTitle:@"" target:tg action:@selector(hit:)];
    [p performClick:nil];
    printf("push: state stays %ld after a click\n", (long)p.state);
    [p setButtonType:NSButtonTypePushOnPushOff];
    [p performClick:nil];
    printf("push on push off: %ld, ", (long)p.state);
    [p performClick:nil];
    printf("%ld\n", (long)p.state);

    /* Radio buttons with one superview and action are one group. */
    NSView *group = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 50)];
    NSButton *r[4];
    for (int i = 0; i < 4; i++) {
        r[i] = [NSButton radioButtonWithTitle:@"" target:tg action:i < 3 ? @selector(hit:) : @selector(other:)];
        r[i].tag = i;
        [group addSubview:r[i]];
    }
    r[3].state = NSControlStateValueOn;
    [r[0] performClick:nil];
    [r[2] performClick:nil];
    printf("radios:");
    for (int i = 0; i < 4; i++) printf(" %ld", (long)r[i].state);
    printf(" (the fourth has another action)\n");
    [r[2] performClick:nil];
    printf("radio: clicking the selected one keeps it on %ld\n", (long)r[2].state);

    NSButton *cb = [NSButton checkboxWithTitle:@"" target:nil action:NULL];
    NSButton *rb = [NSButton radioButtonWithTitle:@"" target:nil action:NULL];
    printf("constructors: checkbox alignment %ld, radio alignment %ld, push key \"%s\"\n", (long)cb.alignment,
           (long)rb.alignment, s(p.keyEquivalent));
    p.keyEquivalent = @"\r";
    p.title = @"Default";
    printf("button: title \"%s\" (cell's %d), key equivalent return %d\n", s(p.title), [[p.cell title] isEqual:p.title],
           [p.keyEquivalent isEqual:@"\r"]);
}

static void others(void) {
    NSBox *b = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    printf("box: title \"%s\", position %lu, type %lu, width %.0f, radius %.0f, margins %s, transparent %d\n",
           s(b.title), (unsigned long)b.titlePosition, (unsigned long)b.boxType, b.borderWidth, b.cornerRadius,
           NSStringFromSize(b.contentViewMargins).UTF8String, b.transparent);
    printf("box: content view a subview %d, autoresizing %lu\n", b.contentView.superview == b,
           (unsigned long)b.contentView.autoresizingMask);
    b.titlePosition = NSNoTitle;
    printf("box without a title: border %s, content %s, title rect %s\n", NSStringFromRect(b.borderRect).UTF8String,
           NSStringFromRect(b.contentView.frame).UTF8String, NSStringFromRect(b.titleRect).UTF8String);
    b.contentViewMargins = NSMakeSize(10, 0);
    printf("margins 10x0: content %s\n", NSStringFromRect(b.contentView.frame).UTF8String);
    [b setFrameSize:NSMakeSize(300, 150)];
    printf("resized 300x150: content %s\n", NSStringFromRect(b.contentView.frame).UTF8String);
    NSView *mine = [[NSView alloc] initWithFrame:NSZeroRect];
    NSView *was = b.contentView;
    b.contentView = mine;
    printf("setContentView: old removed %d, new %s\n", was.superview == nil, NSStringFromRect(mine.frame).UTF8String);
    b.boxType = NSBoxCustom;
    b.borderWidth = 3;
    printf("custom, border 3: content %s\n", NSStringFromRect(mine.frame).UTF8String);

    NSProgressIndicator *g = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
    printf("progress: value %.0f, min %.0f, max %.0f, indeterminate %d, style %lu, shown when stopped %d\n",
           g.doubleValue, g.minValue, g.maxValue, g.indeterminate, (unsigned long)g.style, g.displayedWhenStopped);
    [g incrementBy:12.5];
    [g incrementBy:10];
    printf("progress: after incrementBy: 12.5 and 10, %.1f\n", g.doubleValue);
    g.style = NSProgressIndicatorStyleSpinning;
    [g sizeToFit];
    printf("spinning, sizeToFit: %s\n", NSStringFromSize(g.frame.size).UTF8String);

    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(8, 4)];
    NSImageView *iv = [NSImageView imageViewWithImage:img];
    printf("image view: image set %d, frame %s, scaling %lu, alignment %lu, editable %d, first responder %d\n",
           iv.image == img, NSStringFromRect(iv.frame).UTF8String, (unsigned long)iv.imageScaling,
           (unsigned long)iv.imageAlignment, iv.editable, iv.acceptsFirstResponder);
    iv.editable = YES;
    printf("editable image view accepts first responder %d\n", iv.acceptsFirstResponder);
}

/* The key view loop by position, set links, and what is skipped. */
static void keyviews(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    NSButton *b[5];
    NSRect f[5] = {{{100, 150}, {40, 20}}, {{10, 150}, {40, 20}}, {{10, 100}, {40, 20}}, {{10, 10}, {40, 20}},
                   {{100, 100}, {40, 20}}};
    for (int i = 0; i < 5; i++) {
        b[i] = [[NSButton alloc] initWithFrame:f[i]];
        b[i].tag = i;
        [w.contentView addSubview:b[i]];
    }
    printf("key views from the content view:");
    NSView *v = w.contentView;
    for (int i = 0; i < 6; i++) {
        v = v.nextValidKeyView;
        printf(" %ld", tagof(v));
    }
    printf("\nbackwards from 1:");
    v = b[1];
    for (int i = 0; i < 5; i++) {
        v = v.previousValidKeyView;
        printf(" %ld", tagof(v));
    }
    b[2].hidden = YES;
    b[4].enabled = NO;
    printf("\nhidden 2, disabled 4: can become key %d %d;", b[2].canBecomeKeyView, b[4].canBecomeKeyView);
    v = w.contentView;
    for (int i = 0; i < 4; i++) {
        v = v.nextValidKeyView;
        printf(" %ld", tagof(v));
    }
    b[2].hidden = NO;
    b[4].enabled = YES;
    b[3].nextKeyView = b[1];
    printf("\nlinks: 3 -> 1: next of 3 %ld, previous of 1 %ld, next valid of 3 %ld\n", tagof(b[3].nextKeyView),
           tagof(b[1].previousKeyView), tagof(b[3].nextValidKeyView));
    [w makeFirstResponder:b[0]];
    [w selectNextKeyView:nil];
    printf("selectNextKeyView: from 0 -> %ld; ", tagof(w.firstResponder));
    [w selectKeyViewFollowingView:b[3]];
    printf("following 3 -> %ld; ", tagof(w.firstResponder));
    [w selectKeyViewPrecedingView:b[0]];
    printf("preceding 0 -> %ld\n", tagof(w.firstResponder));
    b[1].focusRingType = NSFocusRingTypeNone;
    printf("focus ring types: %lu %lu\n", (unsigned long)b[0].focusRingType, (unsigned long)b[1].focusRingType);
    v = nil; /* the loop's last key view was 1 */
    @autoreleasepool {
        [b[1] removeFromSuperview];
        printf("removed 1: links kept %d; ", b[3].nextKeyView == b[1]);
        b[1] = nil;
    }
    printf("deallocated: next of 3 nil %d\n", b[3].nextKeyView == nil);
    [w close];
}

/* ---- the scripted window ---- */

static NSWindow *WIN;
@interface AppDelegate : NSObject <NSApplicationDelegate>
@end
@implementation AppDelegate
- (void)act:(NSButton *)b {
    printf("action: tag %ld, state %ld\n", (long)b.tag, (long)b.state);
}
- (void)radio:(NSButton *)b {
    NSArray *sv = b.superview.subviews;
    printf("radio: tag %ld; group", (long)b.tag);
    for (NSView *v in sv)
        if (v.tag == 2 || v.tag == 3) printf(" %ld=%ld", (long)v.tag, (long)((NSButton *)v).state);
    printf("\n");
}
- (void)dark:(NSButton *)b {
    printf("action: tag %ld, state %ld: dark appearance\n", (long)b.tag, (long)b.state);
    WIN.appearance = [NSAppearance appearanceNamed:b.state ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    [WIN.contentView setNeedsDisplay:YES];
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    WIN = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 160)
                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                        backing:NSBackingStoreBuffered defer:NO];
    WIN.releasedWhenClosed = NO;
    NSView *c = WIN.contentView;
    struct { NSRect f; NSButtonType t; long tag; SEL a; } spec[] = {
        {{{20, 120}, {20, 20}}, NSButtonTypeSwitch, 1, @selector(act:)},
        {{{20, 90}, {20, 20}}, NSButtonTypeRadio, 2, @selector(radio:)},
        {{{60, 90}, {20, 20}}, NSButtonTypeRadio, 3, @selector(radio:)},
        {{{20, 40}, {80, 30}}, NSButtonTypeMomentaryPushIn, 4, @selector(act:)},
        {{{200, 10}, {80, 30}}, NSButtonTypeMomentaryPushIn, 5, @selector(act:)},
        {{{110, 10}, {80, 30}}, NSButtonTypeMomentaryPushIn, 6, @selector(act:)},
        {{{110, 40}, {80, 30}}, NSButtonTypePushOnPushOff, 7, @selector(dark:)},
        {{{60, 120}, {20, 20}}, NSButtonTypeSwitch, 8, @selector(act:)},
    };
    for (unsigned i = 0; i < sizeof spec / sizeof spec[0]; i++) {
        NSButton *b = [[NSButton alloc] initWithFrame:spec[i].f];
        [b setButtonType:spec[i].t];
        b.title = @"";
        b.tag = spec[i].tag;
        b.target = self;
        b.action = spec[i].a;
        [c addSubview:b];
        if (b.tag == 5) b.keyEquivalent = @"\r";
        if (b.tag == 6) b.keyEquivalent = @"\e";
        if (b.tag == 8) b.enabled = NO;
        if (b.tag == 3) b.state = NSControlStateValueOn;
    }
    NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(150, 80, 130, 70)];
    box.titlePosition = NSNoTitle;
    [c addSubview:box];
    NSProgressIndicator *g = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 30, 110, 20)];
    g.indeterminate = NO;
    g.doubleValue = 40;
    [box.contentView addSubview:g];
    NSImage *img = [NSImage imageWithSize:NSMakeSize(20, 10) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [[NSColor colorWithCalibratedRed:0.8 green:0.1 blue:0.1 alpha:1] setFill];
        NSRectFill(r);
        return YES;
    }];
    NSImageView *iv = [NSImageView imageViewWithImage:img];
    iv.frame = NSMakeRect(0, 0, 40, 25);
    iv.imageScaling = NSImageScaleProportionallyUpOrDown;
    [box.contentView addSubview:iv];
    [WIN makeKeyAndOrderFront:nil];
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
        printf("key %s: first responder %ld\n", e.keyCode == 48 ? "tab" : e.keyCode == 49 ? "space" :
               e.keyCode == 36 ? "return" : e.keyCode == 53 ? "escape" : s(e.charactersIgnoringModifiers),
               tagof(WIN.firstResponder));
        return e;
    }];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a { return YES; }
- (void)applicationWillTerminate:(NSNotification *)n {
    printf("will terminate: first responder %ld\n", tagof(WIN.firstResponder));
    fflush(stdout);
}
@end

static AppDelegate *DELEGATE;

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        values();
        controls();
        others();
        keyviews();
        fflush(stdout);
        DELEGATE = [AppDelegate new];
        [NSApplication sharedApplication].delegate = DELEGATE;
    }
    return NSApplicationMain(argc, argv);
}
