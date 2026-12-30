/* AppKit A13c: NSSliderCell, NSStepperCell and NSSegmentedCell
 * (docs/FRAMEWORKS.md §7e). The first part checks that the controls'
 * cells are of these classes and hold their state (the control's
 * accessors are the cell's), the values clamped, the exceptions the cells
 * raise, a copied segmented cell with its own segments and +cellClass of a
 * program's control subclass. The second, driven by cells.script, uses a
 * program's subclass of each cell, whose overrides the controls reach:
 * a slider cell claiming 5 tick marks, values on them only, and logging
 * setObjectValue: (a click and an arrow key move to tick marks); a
 * stepper cell whose increment is 5; a segmented cell that disables its
 * middle segment and logs setSelected:forSegment:. Drawing is the
 * controls' (cell drawing is not provided), so there are no snapshots
 * (controls.m's snapshots cover how the controls draw). */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static const char *s(id x) { return x ? [x description].UTF8String : "(nil)"; }
static const char *cn(id x) { return x ? class_getName([x class]) : "(nil)"; }
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s (%s)\n", what, e.name.UTF8String, e.reason.UTF8String);
    }
}

/* Claims 5 tick marks with values on them only, and logs the values set. */
@interface QSliderCell : NSSliderCell
@end
@implementation QSliderCell
- (NSInteger)numberOfTickMarks { return 5; }
- (BOOL)allowsTickMarkValuesOnly { return YES; }
- (void)setObjectValue:(id)v {
    printf("QSliderCell setObjectValue: %s\n", s(v));
    [super setObjectValue:v];
}
@end
@interface QSlider : NSSlider
@end
@implementation QSlider
+ (Class)cellClass { return QSliderCell.class; }
@end
/* Steps by 5 whatever its increment is set to. */
@interface QStepperCell : NSStepperCell
@end
@implementation QStepperCell
- (double)increment { return 5; }
@end
/* Its middle segment is disabled; selections are logged. */
@interface QSegCell : NSSegmentedCell
@end
@implementation QSegCell
- (BOOL)isEnabledForSegment:(NSInteger)i { return i != 1 && [super isEnabledForSegment:i]; }
- (void)setSelected:(BOOL)on forSegment:(NSInteger)i {
    printf("QSegCell setSelected:%d forSegment:%ld\n", on, (long)i);
    [super setSelected:on forSegment:i];
}
@end

static void model(void) {
    NSSlider *sl = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
    NSStepper *st = [[NSStepper alloc] initWithFrame:NSMakeRect(0, 0, 19, 28)];
    NSSegmentedControl *sg = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 100, 24)];
    printf("cells: %s %s %s; action cells %d\n", cn(sl.cell), cn(st.cell), cn(sg.cell),
           [sl.cell isKindOfClass:NSActionCell.class] && [st.cell isKindOfClass:NSActionCell.class] &&
               [sg.cell isKindOfClass:NSActionCell.class]);
    NSSliderCell *sc = sl.cell;
    printf("slider defaults: %g..%g value %g, continuous %d\n", sc.minValue, sc.maxValue, sc.doubleValue, sc.isContinuous);
    sl.maxValue = 10;
    sl.doubleValue = 20;
    printf("the slider's maxValue is the cell's: %g; 20 clamped: %g\n", sc.maxValue, sc.doubleValue);
    sl.integerValue = 3;
    sl.minValue = 4;
    printf("integerValue 3, then minValue 4: %g (%s)\n", sl.doubleValue, s(sl.objectValue));
    sl.stringValue = @"7.5";
    printf("stringValue \"7.5\": %g\n", sl.doubleValue);
    sc.numberOfTickMarks = 3;
    printf("3 tick marks: %g %g %g; closest to 6: %g\n", [sl tickMarkValueAtIndex:0], [sl tickMarkValueAtIndex:1],
           [sl tickMarkValueAtIndex:2], [sl closestTickMarkValueToValue:6]);
    raises("tickMarkValueAtIndex: 3", ^{ [sl tickMarkValueAtIndex:3]; });
    sc.vertical = YES;
    printf("vertical set on the cell: %d\n", sl.isVertical);

    NSStepperCell *pc = st.cell;
    printf("stepper defaults: %g..%g by %g, autorepeat %d\n", pc.minValue, pc.maxValue, pc.increment, pc.autorepeat);
    st.doubleValue = 500;
    st.valueWraps = YES;
    printf("500 clamped: %g; the stepper's valueWraps is the cell's: %d\n", pc.doubleValue, pc.valueWraps);

    sg.segmentCount = 3;
    [sg setLabel:@"x" forSegment:0];
    [sg setTag:7 forSegment:2];
    NSSegmentedCell *gc = sg.cell;
    printf("segments: the cell's %ld, label 0 \"%s\", tag 2 %ld\n", (long)gc.segmentCount, s([gc labelForSegment:0]),
           (long)[gc tagForSegment:2]);
    raises("labelForSegment: 3", ^{ [sg labelForSegment:3]; });
    NSSegmentedCell *copy = [gc copy];
    [copy setLabel:@"y" forSegment:0];
    copy.segmentCount = 1;
    printf("a copy has its own segments: copy %ld \"%s\", original %ld \"%s\"\n", (long)copy.segmentCount,
           s([copy labelForSegment:0]), (long)gc.segmentCount, s([gc labelForSegment:0]));
    [sg selectSegmentWithTag:7];
    printf("selectSegmentWithTag: 7: %ld\n", (long)gc.selectedSegment);

    QSlider *q = [[QSlider alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
    printf("+cellClass of a slider subclass: %s\n", cn(q.cell));
}

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@property (strong) QSlider *slider;
@property (strong) NSStepper *stepper;
@property (strong) NSSegmentedControl *segments;
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    self.slider = [[QSlider alloc] initWithFrame:NSMakeRect(20, 150, 200, 20)];
    self.slider.maxValue = 100;
    self.slider.tag = 1;
    self.stepper = [[NSStepper alloc] initWithFrame:NSMakeRect(20, 100, 19, 28)];
    self.stepper.cell = [QStepperCell new];
    self.stepper.tag = 2;
    self.segments = [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(20, 60, 152, 24)];
    self.segments.cell = [QSegCell new];
    self.segments.segmentCount = 3;
    for (NSInteger i = 0; i < 3; i++) {
        [self.segments setLabel:@[ @"a", @"b", @"c" ][i] forSegment:i];
        [self.segments setWidth:50 forSegment:i];
    }
    self.segments.tag = 3;
    for (NSControl *c in @[ self.slider, self.stepper, self.segments ]) {
        c.target = self;
        c.action = @selector(acted:);
        [self.window.contentView addSubview:c];
    }
    NSButton *probe = [NSButton buttonWithTitle:@"" target:self action:@selector(probe:)];
    probe.frame = NSMakeRect(240, 10, 40, 20);
    [self.window.contentView addSubview:probe];
    [self.window makeKeyAndOrderFront:nil];
    /* A click does not make a slider first responder; the arrow keys go
     * to the first responder. */
    [self.window makeFirstResponder:self.slider];
}
- (void)acted:(NSControl *)c {
    if (c == self.segments) printf("action 3: selected segment %ld\n", (long)self.segments.selectedSegment);
    else printf("action %ld: %g\n", (long)c.tag, c.doubleValue);
}
- (void)probe:(id)sender {
    printf("probe: slider %g, stepper %g, selected segment %ld (1 enabled %d)\n", self.slider.doubleValue, self.stepper.doubleValue,
           (long)self.segments.selectedSegment, [self.segments isEnabledForSegment:1]);
}
@end

static App *APP;
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        model();
        fflush(stdout);
        APP = [App new];
        [NSApplication sharedApplication].delegate = APP;
    }
    return NSApplicationMain(argc, argv);
}
