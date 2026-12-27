/* AppKit A6b: text fields (the field editor), secure fields, sliders,
 * steppers and segmented controls (docs/FRAMEWORKS.md §7e). The first
 * part checks values against AppKit's documented behaviour; the second is
 * driven by fields.script: typing, selecting, copying and pasting,
 * Return and Tab, dragging a slider, clicking a stepper and segments. The
 * fields are emptied before the snapshots (light, then dark), so these
 * need no fonts. */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }

static void text_fields(void) {
    NSTextField *l = [NSTextField labelWithString:@"Name:"];
    printf("label: \"%s\", editable %d, selectable %d, bezeled %d, bordered %d, background %d, first responder %d\n",
           s(l.stringValue), l.editable, l.selectable, l.bezeled, l.bordered, l.drawsBackground, l.acceptsFirstResponder);
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    printf("field: cell %s, \"%s\", editable %d, selectable %d, bezeled %d, background %d, first responder %d, tag %ld\n",
           class_getName([f.cell class]), s(f.stringValue), f.editable, f.selectable, f.bezeled, f.drawsBackground,
           f.acceptsFirstResponder, (long)f.tag);
    f.stringValue = @"42.5";
    printf("field: \"42.5\": integer %ld, double %.1f\n", (long)f.integerValue, f.doubleValue);
    f.placeholderString = @"Search";
    printf("placeholder \"%s\" (the cell's %d)\n", s(f.placeholderString),
           [[f.cell placeholderString] isEqual:@"Search"]);
    f.editable = NO;
    printf("not editable: still selectable %d, first responder %d; ", f.selectable, f.acceptsFirstResponder);
    f.selectable = NO;
    printf("neither: first responder %d\n", f.acceptsFirstResponder);
    NSTextFieldCell *c = [[NSTextFieldCell alloc] initTextCell:@"x"];
    printf("cell: \"%s\", sends on end editing %d, bezel style %lu, bordered %d, tag %ld\n", s(c.stringValue),
           c.sendsActionOnEndEditing, (unsigned long)c.bezelStyle, c.bordered, (long)c.tag);
    NSSecureTextField *p = [NSSecureTextField textFieldWithString:@"pw"];
    printf("secure: cell %s, echos bullets %d, \"%s\", a text field %d\n", class_getName([p.cell class]),
           [p.cell echosBullets], s(p.stringValue), [p isKindOfClass:NSTextField.class]);
    printf("subclass cell class: %s\n", class_getName(NSSecureTextField.cellClass));
}

static void sliders(void) {
    NSSlider *sl = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)];
    printf("slider: min %.0f, max %.0f, value %.0f, continuous %d, vertical %d, ticks %ld, first responder %d\n",
           sl.minValue, sl.maxValue, sl.doubleValue, sl.continuous, sl.vertical, (long)sl.numberOfTickMarks,
           sl.acceptsFirstResponder);
    sl.doubleValue = 5;
    printf("set 5 -> %.1f; ", sl.doubleValue);
    sl.minValue = 2;
    sl.maxValue = 10;
    printf("min 2 max 10 -> %.1f; ", sl.doubleValue);
    sl.integerValue = 7;
    printf("integer 7 -> %.1f; ", sl.doubleValue);
    sl.objectValue = @"20";
    printf("object \"20\" -> %.1f\n", sl.doubleValue);
    sl.minValue = 0;
    sl.maxValue = 100;
    sl.numberOfTickMarks = 5;
    printf("ticks 5: values %.0f %.0f %.0f; closest to 37 %.0f, to 38 %.0f, to -9 %.0f\n",
           [sl tickMarkValueAtIndex:0], [sl tickMarkValueAtIndex:1], [sl tickMarkValueAtIndex:4],
           [sl closestTickMarkValueToValue:37], [sl closestTickMarkValueToValue:38],
           [sl closestTickMarkValueToValue:-9]);
    @try {
        [sl tickMarkValueAtIndex:5];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("tickMarkValueAtIndex: 5 raises %s\n", s(e.name));
    }
    sl.doubleValue = 63;
    sl.allowsTickMarkValuesOnly = YES;
    printf("tick values only: 63 -> %.0f\n", sl.doubleValue);
    NSSlider *v = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 20, 100)];
    printf("taller than wide: vertical %d; set horizontal %d\n", v.vertical, (v.vertical = NO, v.vertical));
    NSSlider *k = [NSSlider sliderWithValue:3 minValue:1 maxValue:4 target:nil action:NULL];
    printf("sliderWithValue: %.0f in %.0f..%.0f, frame %s\n", k.doubleValue, k.minValue, k.maxValue,
           NSStringFromRect(k.frame).UTF8String);

    NSStepper *st = [[NSStepper alloc] initWithFrame:NSMakeRect(0, 0, 19, 28)];
    printf("stepper: min %.0f, max %.0f, increment %.0f, wraps %d, autorepeat %d, value %.0f\n", st.minValue, st.maxValue,
           st.increment, st.valueWraps, st.autorepeat, st.doubleValue);
    st.doubleValue = 150;
    printf("set 150 -> %.0f; ", st.doubleValue);
    st.integerValue = -3;
    printf("-3 -> %.0f\n", st.doubleValue);
}

static void segments(void) {
    NSSegmentedControl *g = [NSSegmentedControl segmentedControlWithLabels:@[ @"One", @"Two", @"Three" ]
                                                              trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                    target:nil
                                                                    action:NULL];
    printf("segments: %ld, selected %ld, labels %s %s %s, width %.0f, enabled %d, tag %ld\n", (long)g.segmentCount,
           (long)g.selectedSegment, s([g labelForSegment:0]), s([g labelForSegment:1]), s([g labelForSegment:2]),
           [g widthForSegment:0], [g isEnabledForSegment:1], (long)[g tagForSegment:2]);
    g.selectedSegment = 1;
    [g setSelected:YES forSegment:2];
    printf("select one: 1 then 2 -> selected %ld; 1 selected %d\n", (long)g.selectedSegment, [g isSelectedForSegment:1]);
    [g setTag:7 forSegment:0];
    printf("selectSegmentWithTag: 7 %d -> %ld; 9 %d\n", [g selectSegmentWithTag:7], (long)g.selectedSegment,
           [g selectSegmentWithTag:9]);
    g.trackingMode = NSSegmentSwitchTrackingSelectAny;
    [g setSelected:YES forSegment:2];
    printf("select any: 0 %d, 2 %d, selected %ld\n", [g isSelectedForSegment:0], [g isSelectedForSegment:2],
           (long)g.selectedSegment);
    g.selectedSegment = -1;
    printf("-1: none selected %d %d\n", [g isSelectedForSegment:0], [g isSelectedForSegment:2]);
    g.segmentCount = 2;
    printf("count 2: labels %s %s\n", s([g labelForSegment:0]), s([g labelForSegment:1]));
    @try {
        [g labelForSegment:2];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("labelForSegment: 2 raises %s\n", s(e.name));
    }
    [g setWidth:50 forSegment:1];
    printf("width 50: %.0f\n", [g widthForSegment:1]);
}

/* ---- the scripted window ---- */

static NSWindow *WIN;
static NSImage *square(CGFloat r, CGFloat g, CGFloat b) {
    return [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[NSColor colorWithCalibratedRed:r green:g blue:b alpha:1] setFill];
        NSRectFill(NSInsetRect(rect, 3, 3));
        return YES;
    }];
}
@interface AppDelegate : NSObject <NSApplicationDelegate, NSTextFieldDelegate>
@property BOOL refuseEnd;
@end
@implementation AppDelegate
- (void)field:(NSTextField *)f {
    printf("action: field %ld \"%s\"\n", (long)f.tag, s(f.stringValue));
    if (f.tag == 2) {
        /* The secure field copies nothing: the pasteboard still holds field
         * 1's text. Then a text with a line feed and a return to paste. */
        NSPasteboard *pb = NSPasteboard.generalPasteboard;
        printf("pasteboard after the secure field's copy and cut: \"%s\"\n", s([pb stringForType:NSPasteboardTypeString]));
        [pb clearContents];
        [pb setString:@"a\nb\rc" forType:NSPasteboardTypeString];
    }
    /* The first Tab after field 1's Return is refused once. */
    static BOOL once;
    if (f.tag == 1 && !once) self.refuseEnd = once = YES;
}
- (void)value:(NSControl *)c {
    printf("action: control %ld value %.2f\n", (long)c.tag, c.doubleValue);
}
- (void)segment:(NSSegmentedControl *)g {
    printf("action: segments, selected %ld\n", (long)g.selectedSegment);
    if (g.selectedSegment == 2) {
        WIN.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [WIN.contentView setNeedsDisplay:YES];
    }
}
- (void)controlTextDidBeginEditing:(NSNotification *)n {
    printf("delegate: began editing %ld\n", (long)((NSView *)n.object).tag);
}
- (void)controlTextDidChange:(NSNotification *)n {
    printf("delegate: changed %ld \"%s\"\n", (long)((NSView *)n.object).tag, s(((NSTextField *)n.object).stringValue));
}
- (void)controlTextDidEndEditing:(NSNotification *)n {
    printf("delegate: ended editing %ld, movement 0x%lx\n", (long)((NSView *)n.object).tag,
           (long)[n.userInfo[NSTextMovementUserInfoKey] integerValue]);
}
- (BOOL)control:(NSControl *)c textShouldEndEditing:(id)editor {
    printf("delegate: should end %ld? %s\n", (long)c.tag, self.refuseEnd ? "no" : "yes");
    if (self.refuseEnd) {
        self.refuseEnd = NO;
        return NO;
    }
    return YES;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    WIN = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                        backing:NSBackingStoreBuffered defer:NO];
    WIN.releasedWhenClosed = NO;
    NSView *c = WIN.contentView;
    NSTextField *f1 = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 150, 200, 24)];
    f1.tag = 1;
    NSSecureTextField *f2 = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(20, 115, 200, 24)];
    f2.tag = 2;
    for (NSTextField *f in @[ f1, f2 ]) {
        f.target = self;
        f.action = @selector(field:);
        f.delegate = self;
        [c addSubview:f];
    }
    NSSlider *sl = [[NSSlider alloc] initWithFrame:NSMakeRect(20, 80, 200, 22)];
    sl.tag = 3;
    sl.maxValue = 100;
    sl.target = self;
    sl.action = @selector(value:);
    [c addSubview:sl];
    NSStepper *st = [[NSStepper alloc] initWithFrame:NSMakeRect(240, 76, 19, 28)];
    st.tag = 4;
    st.doubleValue = 5;
    st.maxValue = 6;
    st.target = self;
    st.action = @selector(value:);
    [c addSubview:st];
    NSStepper *off = [[NSStepper alloc] initWithFrame:NSMakeRect(270, 76, 19, 28)];
    off.tag = 6;
    off.enabled = NO;
    off.target = self;
    off.action = @selector(value:);
    [c addSubview:off];
    NSSegmentedControl *g = [NSSegmentedControl
        segmentedControlWithImages:@[ square(0.8, 0.1, 0.1), square(0.1, 0.6, 0.1), square(0.1, 0.2, 0.8) ]
                      trackingMode:NSSegmentSwitchTrackingSelectOne
                            target:self
                            action:@selector(segment:)];
    g.tag = 5;
    g.frameOrigin = NSMakePoint(20, 30);
    [c addSubview:g];
    [WIN makeKeyAndOrderFront:nil];
    printf("window: segments %s\n", NSStringFromRect(g.frame).UTF8String);
}
- (void)applicationWillTerminate:(NSNotification *)n {
    NSTextField *f1 = [WIN.contentView viewWithTag:1];
    printf("will terminate: field 1 \"%s\", first responder %ld\n", s(f1.stringValue),
           (long)([WIN.firstResponder isKindOfClass:NSView.class] ? ((NSView *)WIN.firstResponder).tag : -100));
    fflush(stdout);
}
@end

static AppDelegate *DELEGATE;

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        text_fields();
        sliders();
        segments();
        fflush(stdout);
        DELEGATE = [AppDelegate new];
        [NSApplication sharedApplication].delegate = DELEGATE;
    }
    return NSApplicationMain(argc, argv);
}
