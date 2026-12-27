/* AppKit A8a: NSPanel, modal loops and sessions, sheets and NSAlert
 * (docs/FRAMEWORKS.md §7i). The first part checks the classes without
 * running a loop (with the negative cases); the scripted part runs
 * alerts modally and answers them with keys and a click, polls a modal
 * session, stops and aborts modal loops from timers, shows sheets (one
 * waiting for the other) and an alert as a sheet, and checks that input
 * for a window behind a modal window or a sheet is dropped. The
 * snapshots (light, then dark) are of an alert without text: an icon,
 * an accessory view and two untitled buttons. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *R(NSRect r) {
    static char buf[4][80];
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
static NSButton *B(NSAlert *a, NSUInteger i) { return (NSButton *)a.buttons[i]; }
static const char *K(NSButton *b) {
    static char buf[4][40];
    static int k;
    k = (k + 1) % 4;
    NSString *e = b.keyEquivalent;
    unichar c = e.length ? [e characterAtIndex:0] : 0;
    snprintf(buf[k], sizeof buf[k], "%s%s", (b.keyEquivalentModifierMask & NSEventModifierFlagCommand) ? "cmd+" : "",
             c == '\r' ? "return" : (c == 27 ? "escape" : (c ? (char[]){(char)c, 0} : "none")));
    return buf[k];
}

@interface Probe : NSView
@property (copy) void (^clicked)(void);
@property (strong) NSColor *color;
@property int downs, ups;
@end
static int KEYS;   // key equivalents taken by any probe
@implementation Probe
- (void)drawRect:(NSRect)r {
    [self.color setFill];
    NSRectFill(self.bounds);
}
- (void)mouseDown:(NSEvent *)e {
    self.downs++;
    if (self.clicked) self.clicked();
}
- (void)mouseUp:(NSEvent *)e { self.ups++; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if (![e.charactersIgnoringModifiers isEqualToString:@"k"]) return NO;
    KEYS++;
    return YES;
}
@end
static Probe *probe(NSRect f, NSColor *c, void (^clicked)(void)) {
    Probe *p = [[Probe alloc] initWithFrame:f];
    p.color = c;
    p.clicked = clicked;
    return p;
}
static NSPanel *panel(NSString *title, NSRect r) {
    NSPanel *p = [[NSPanel alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    p.title = title;
    return p;
}

/* ---- without a loop ---------------------------------------------------------------------------- */

static void classes(void) {
    NSPanel *p = panel(@"p", NSMakeRect(0, 0, 100, 100));
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    printf("panel: can become key %d, main %d (a window: %d); floating %d level %ld, worksWhenModal %d (window %d), becomesKeyOnlyIfNeeded %d\n",
           p.canBecomeKeyWindow, p.canBecomeMainWindow, w.canBecomeMainWindow, p.floatingPanel, (long)p.level, p.worksWhenModal, w.worksWhenModal,
           p.becomesKeyOnlyIfNeeded);
    p.floatingPanel = YES;
    printf("floating: level %ld; not floating again: %ld\n", (long)p.level, (long)(p.floatingPanel = NO, p.level));
    printf("no modal window %d; stopModal and abortModal with no loop do nothing\n", NSApp.modalWindow == nil);
    [NSApp stopModal];
    [NSApp abortModal];
    raises("runModalForWindow: nil", ^{ [NSApp runModalForWindow:nil]; });
    raises("beginModalSessionForWindow: nil", ^{ [NSApp beginModalSessionForWindow:nil]; });
    raises("runModalSession: with no session", ^{ [NSApp runModalSession:(NSModalSession)p]; });
    raises("endModalSession: with no session", ^{ [NSApp endModalSession:(NSModalSession)p]; });
    raises("beginSheet: nil", ^{ [w beginSheet:nil completionHandler:nil]; });
    raises("beginSheet: the window itself", ^{ [w beginSheet:w completionHandler:nil]; });
    printf("no sheet: attached %d, sheets %lu, parent %d, isSheet %d; endSheet: of a window that is not one does nothing\n", w.attachedSheet == nil,
           (unsigned long)w.sheets.count, w.sheetParent == nil, w.isSheet);
    [w endSheet:p];

    NSAlert *a = [NSAlert new];
    printf("alert: message \"%s\" informative \"%s\" style %lu icon %d buttons %lu suppression shown %d accessory %d\n", S(a.messageText),
           S(a.informativeText), (unsigned long)a.alertStyle, a.icon == nil, (unsigned long)a.buttons.count, a.showsSuppressionButton,
           a.accessoryView == nil);
    NSButton *ok = [a addButtonWithTitle:@"OK"];
    NSButton *cancel = [a addButtonWithTitle:@"Cancel"];
    NSButton *dont = [a addButtonWithTitle:@"Don't Save"];
    NSButton *more = [a addButtonWithTitle:@"More"];
    printf("buttons: %s %ld %s, %s %ld %s, %s %ld %s, %s %ld %s; buttons %lu\n", S(ok.title), (long)ok.tag, K(ok), S(cancel.title), (long)cancel.tag,
           K(cancel), S(dont.title), (long)dont.tag, K(dont), S(more.title), (long)more.tag, K(more), (unsigned long)a.buttons.count);
    printf("suppression button: \"%s\", a check box %d, the same each time %d\n", S(a.suppressionButton.title),
           [a.suppressionButton.cell isKindOfClass:NSButtonCell.class], a.suppressionButton == a.suppressionButton);
    printf("the alert's window is a panel %d, titled %d, the same each time %d\n", [a.window isKindOfClass:NSPanel.class],
           (a.window.styleMask & NSWindowStyleMaskTitled) != 0, a.window == a.window);
    NSError *err = [NSError errorWithDomain:@"Test" code:3 userInfo:@{
        NSLocalizedDescriptionKey : @"The file could not be saved.",
        NSLocalizedRecoverySuggestionErrorKey : @"Try another name."
    }];
    NSAlert *e = [NSAlert alertWithError:err];
    [e layout];
    printf("alertWithError: \"%s\" \"%s\", buttons %lu: %s (%ld)\n", S(e.messageText), S(e.informativeText), (unsigned long)e.buttons.count,
           S(B(e, 0).title), (long)B(e, 0).tag);
    NSAlert *empty = [NSAlert new];
    [empty layout];
    printf("an alert laid out with no buttons gets OK: %lu \"%s\" %s\n", (unsigned long)empty.buttons.count, S(B(empty, 0).title),
           K(B(empty, 0)));
    raises("beginSheetModalForWindow: nil", ^{ [empty beginSheetModalForWindow:nil completionHandler:nil]; });
}

/* ---- the scripted application ------------------------------------------------------------------ */

@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property (strong) NSWindow *window;
@property (strong) Probe *target;
@property (strong) NSWindow *s1, *s2;
@property int alerts;
@end
@implementation App
- (void)windowWillBeginSheet:(NSNotification *)n { printf("  delegate: windowWillBeginSheet\n"); }
- (void)windowDidEndSheet:(NSNotification *)n { printf("  delegate: windowDidEndSheet\n"); }

- (NSAlert *)alert {
    NSAlert *a = [NSAlert new];
    a.messageText = @"Do you want to save the changes you made to the document?";
    a.informativeText = @"Your changes will be lost if you don't save them.";
    [a addButtonWithTitle:@"Save"];
    [a addButtonWithTitle:@"Cancel"];
    [a addButtonWithTitle:@"Don't Save"];
    return a;
}
// The alert without text the snapshots show.
- (NSAlert *)plainAlert {
    NSAlert *a = [NSAlert new];
    a.icon = [NSImage imageWithSize:NSMakeSize(48, 48) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [NSColor.systemOrangeColor setFill];
        NSRectFill(NSMakeRect(4, 4, 40, 40));
        return YES;
    }];
    a.accessoryView = probe(NSMakeRect(0, 0, 200, 40), NSColor.systemTealColor, nil);
    [a addButtonWithTitle:@""];
    [a addButtonWithTitle:@""];
    return a;
}
- (void)runAlert {
    self.alerts++;
    if (self.alerts == 5 || self.alerts == 6) {
        NSAlert *a = [self plainAlert];
        if (self.alerts == 6) a.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [a layout];
        printf("plain alert: content %s, accessory %s, buttons %s %s\n", R([a.window contentRectForFrameRect:a.window.frame]),
               R(a.accessoryView.frame), R(B(a, 0).frame), R(B(a, 1).frame));
        printf("plain alert %d: %ld\n", self.alerts, (long)[a runModal]);
        return;
    }
    NSAlert *a = [self alert];
    if (self.alerts == 4) a.showsSuppressionButton = YES;
    [a layout];
    NSRect c = [a.window contentRectForFrameRect:a.window.frame];
    printf("alert %d: content width %g, buttons right to left x %g %g %g (y %g), first button rightmost %d", self.alerts, c.size.width,
           B(a, 0).frame.origin.x, B(a, 1).frame.origin.x, B(a, 2).frame.origin.x, B(a, 0).frame.origin.y, NSMaxX(B(a, 0).frame) == c.size.width - 20);
    if (a.showsSuppressionButton) printf(", suppression button at y %g in the window %d", a.suppressionButton.frame.origin.y, a.suppressionButton.window == a.window);
    printf("\n");
    NSModalResponse r = [a runModal];
    printf("alert %d: response %ld; ordered out %d, key window the main window %d, modal window nil %d", self.alerts, (long)r, !a.window.isVisible,
           NSApp.keyWindow == self.window, NSApp.modalWindow == nil);
    if (a.showsSuppressionButton) printf(", suppression state %ld", (long)a.suppressionButton.state);
    printf("\n");
}
- (void)runSession {
    NSPanel *p = panel(@"session", NSMakeRect(300, 300, 200, 100));
    [p.contentView addSubview:probe(NSMakeRect(0, 0, 200, 100), NSColor.systemPinkColor, ^{
                       printf("  session panel clicked: stopModalWithCode:7\n");
                       [NSApp stopModalWithCode:7];
                   })];
    NSModalSession s = [NSApp beginModalSessionForWindow:p];
    printf("session: key window the panel %d, modal window the panel %d\n", NSApp.keyWindow == p, NSApp.modalWindow == p);
    int continues = 0;
    NSModalResponse r;
    while ((r = [NSApp runModalSession:s]) == NSModalResponseContinue) continues++;
    printf("session: continued %d times, then %ld; again: %ld\n", continues, (long)r, (long)[NSApp runModalSession:s]);
    [NSApp endModalSession:s];
    raises("endModalSession: twice", ^{ [NSApp endModalSession:s]; });
    [p orderOut:nil];
}
- (void)runTimers {
    NSPanel *p = panel(@"timers", NSMakeRect(300, 300, 200, 100));
    __block int fired = 0;
    NSTimer *t = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *x) {
        fired++;
        [NSApp stopModal];
    }];
    [[NSRunLoop currentRunLoop] addTimer:t forMode:NSModalPanelRunLoopMode];
    NSModalResponse r = [NSApp runModalForWindow:p];
    printf("stopModal from a timer: %ld after the next event (the script's move), fired %d\n", (long)r, fired);
    t = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *x) {
        fired++;
        [NSApp abortModal];
    }];
    [[NSRunLoop currentRunLoop] addTimer:t forMode:NSModalPanelRunLoopMode];
    r = [NSApp runModalForWindow:p];
    printf("abortModal from a timer: %ld at once, fired %d\n", (long)r, fired);
    t = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *x) { printf("  a default-mode timer fired (after the modal loop)\n"); }];
    [[NSRunLoop currentRunLoop] addTimer:t forMode:NSDefaultRunLoopMode];
    NSTimer *m = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *x) {
        printf("  in the modal loop (the default-mode timer has not fired)\n");
        [NSApp abortModal];
    }];
    [[NSRunLoop currentRunLoop] addTimer:m forMode:NSModalPanelRunLoopMode];
    r = [NSApp runModalForWindow:p];
    printf("third loop: %ld\n", (long)r);
    [p orderOut:nil];
}
- (NSEvent *)downAt:(NSPoint)pt in:(NSWindow *)w type:(NSEventType)type {
    return [NSEvent mouseEventWithType:type location:pt modifierFlags:0 timestamp:0 windowNumber:w.windowNumber context:nil eventNumber:0
                            clickCount:1 pressure:1];
}
- (void)filters {
    Probe *t = self.target;
    NSPanel *p = panel(@"modal", NSMakeRect(300, 300, 100, 100));
    Probe *pp = probe(NSMakeRect(0, 0, 100, 100), NSColor.systemGrayColor, nil);
    [p.contentView addSubview:pp];
    NSPanel *tool = panel(@"tool", NSMakeRect(500, 300, 100, 100));
    Probe *tp = probe(NSMakeRect(0, 0, 100, 100), NSColor.systemGrayColor, nil);
    [tool.contentView addSubview:tp];
    [tool orderFront:nil];
    NSModalSession s = [NSApp beginModalSessionForWindow:p];
    NSPoint at = NSMakePoint(250, 15);
    [NSApp sendEvent:[self downAt:at in:self.window type:NSEventTypeLeftMouseDown]];
    [NSApp sendEvent:[self downAt:at in:self.window type:NSEventTypeLeftMouseUp]];
    [NSApp sendEvent:[self downAt:NSMakePoint(50, 50) in:p type:NSEventTypeLeftMouseDown]];
    [NSApp sendEvent:[self downAt:NSMakePoint(50, 50) in:tool type:NSEventTypeLeftMouseDown]];
    printf("during a modal session: the main window's probe downs %d (dropped) ups %d (passed), the modal panel's %d, a panel's %d\n", t.downs, t.ups,
           pp.downs, tp.downs);
    tool.worksWhenModal = YES;
    [NSApp sendEvent:[self downAt:NSMakePoint(50, 50) in:tool type:NSEventTypeLeftMouseDown]];
    printf("a panel that worksWhenModal: %d\n", tp.downs);
    NSModalSession s2 = [NSApp beginModalSessionForWindow:tool];
    printf("nested: modal window the second %d\n", NSApp.modalWindow == tool);
    raises("endModalSession: of the outer session first", ^{ [NSApp endModalSession:s]; });
    raises("runModalSession: of the outer session", ^{ [NSApp runModalSession:s]; });
    [NSApp endModalSession:s2];
    [NSApp endModalSession:s];
    [NSApp sendEvent:[self downAt:at in:self.window type:NSEventTypeLeftMouseDown]];
    printf("after the sessions: the main window's probe downs %d; modal window nil %d\n", t.downs, NSApp.modalWindow == nil);
    [p orderOut:nil];
    [tool orderOut:nil];
    t.downs = 0;
    t.ups = 0;
    [self.window makeKeyAndOrderFront:nil];
}
- (NSWindow *)sheetWithCode:(NSModalResponse)code color:(NSColor *)c {
    NSWindow *s = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    __weak NSWindow *ws = s;
    __weak App *me = self;
    [s.contentView addSubview:probe(NSMakeRect(0, 0, 200, 100), c, ^{
                       printf("  sheet clicked: ending with %ld\n", (long)code);
                       if (code == NSModalResponseStop)
                           [me.window endSheet:ws];
                       else
                           [me.window endSheet:ws returnCode:code];
                   })];
    return s;
}
- (void)runSheets {
    NSWindow *s1 = self.s1 = [self sheetWithCode:5 color:NSColor.systemPurpleColor];
    NSWindow *s2 = self.s2 = [self sheetWithCode:NSModalResponseStop color:NSColor.systemBrownColor];
    __weak App *me = self;
    [self.window beginSheet:s1 completionHandler:^(NSModalResponse r) {
        printf("  first sheet's handler: %ld; no sheet attached yet %d (the second is shown after the handler)\n", (long)r, me.window.attachedSheet == nil);
    }];
    [self.window beginSheet:s2 completionHandler:^(NSModalResponse r) {
        printf("  second sheet's handler: %ld; attached now none %d\n", (long)r, me.window.attachedSheet == nil);
    }];
    printf("sheets: attached the first %d, sheets %lu, its parent the window %d, isSheet %d, the second waiting (isSheet %d)\n",
           self.window.attachedSheet == s1, (unsigned long)self.window.sheets.count, s1.sheetParent == self.window, s1.isSheet, s2.isSheet);
    printf("  the sheet's frame %s (centred at the top of the content (100 100 320 240)); key the sheet %d, main the window %d\n", R(s1.frame),
           NSApp.keyWindow == s1, NSApp.mainWindow == self.window);
    [NSApp sendEvent:[self downAt:NSMakePoint(250, 15) in:self.window type:NSEventTypeLeftMouseDown]];
    printf("  a click on the window under its sheet: probe downs %d (dropped)\n", self.target.downs);
    NSEvent *k = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0
                              windowNumber:self.window.windowNumber context:nil characters:@"k" charactersIgnoringModifiers:@"k" isARepeat:NO keyCode:40];
    [NSApp sendEvent:k];
    printf("  a key equivalent for the window under its sheet: taken %d (keys pass)\n", KEYS);
    raises("  beginSheet: of a sheet already shown", ^{ [me.window beginSheet:s1 completionHandler:nil]; });
}
- (void)afterSheets {
    printf("after the sheets: attached none %d, key the window %d, the sheets ordered out %d\n", self.window.attachedSheet == nil,
           NSApp.keyWindow == self.window, !self.s1.isVisible && !self.s2.isVisible);
}
- (void)alertSheet {
    NSAlert *a = [self alert];
    __weak App *me = self;
    [a beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        printf("  alert sheet's handler: %ld; attached none %d\n", (long)r, me.window.attachedSheet == nil);
    }];
    printf("alert as a sheet: attached the alert's window %d, key it %d\n", self.window.attachedSheet == a.window, NSApp.keyWindow == a.window);
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 320, 240) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.delegate = self;
    NSView *cv = self.window.contentView;
    __weak App *me = self;
    [cv addSubview:probe(NSMakeRect(10, 190, 80, 40), NSColor.systemBlueColor, ^{ [me runAlert]; })];
    [cv addSubview:probe(NSMakeRect(100, 190, 80, 40), NSColor.systemGreenColor, ^{ [me runSession]; })];
    [cv addSubview:probe(NSMakeRect(190, 190, 80, 40), NSColor.systemYellowColor, ^{ [me runTimers]; })];
    [cv addSubview:probe(NSMakeRect(10, 140, 80, 40), NSColor.systemPurpleColor, ^{ [me runSheets]; })];
    [cv addSubview:probe(NSMakeRect(100, 140, 80, 40), NSColor.systemBrownColor, ^{ [me afterSheets]; })];
    [cv addSubview:probe(NSMakeRect(190, 140, 80, 40), NSColor.systemOrangeColor, ^{ [me alertSheet]; })];
    self.target = probe(NSMakeRect(230, 10, 80, 25), NSColor.systemRedColor, ^{ printf("  the main window's probe clicked\n"); });
    [cv addSubview:self.target];
    [self.window makeKeyAndOrderFront:nil];
    [self filters];
}
@end

static App *APP;
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        classes();
        fflush(stdout);
        APP = [App new];
        NSApp.delegate = APP;
    }
    return NSApplicationMain(argc, argv);
}
