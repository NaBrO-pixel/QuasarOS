/* AppKit A6c: NSMenu, NSMenuItem, validation, key equivalents, the menu
 * bar (APPKIT.md AD-8 (a)), context menus and NSPopUpButton
 * (docs/FRAMEWORKS.md §7e). The first part checks the menu model against
 * AppKit's documented behaviour; the second is driven by menus.script.
 * The snapshots (light, then dark) show menus of image items with no
 * titles, so they need no fonts. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }

@interface Validator : NSObject
@end
@implementation Validator
- (void)go:(id)sender {
    printf("go: from \"%s\"\n", s([sender title]));
}
- (void)blocked:(id)sender {
    printf("blocked: should not be sent\n");
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    return item.action != @selector(blocked:);
}
@end

static void model(void) {
    NSMenuItem *i = [NSMenuItem new];
    printf("item: \"%s\", key \"%s\", mask 0x%lx, enabled %d, state %ld, tag %ld, separator %d, menu nil %d\n", s(i.title),
           s(i.keyEquivalent), (unsigned long)i.keyEquivalentModifierMask, i.enabled, (long)i.state, (long)i.tag,
           i.separatorItem, i.menu == nil);
    NSMenuItem *sep = [NSMenuItem separatorItem];
    printf("separator: %d, enabled %d\n", sep.separatorItem, sep.enabled);
    i.state = 5;
    printf("state 5 -> %ld\n", (long)i.state);

    NSMenu *m = [[NSMenu alloc] initWithTitle:@"File"];
    Validator *v = [Validator new];
    NSMenuItem *a = [m addItemWithTitle:@"Go" action:@selector(go:) keyEquivalent:@"g"];
    a.target = v;
    a.tag = 1;
    NSMenuItem *b = [m addItemWithTitle:@"Blocked" action:@selector(blocked:) keyEquivalent:@"b"];
    b.target = v;
    b.tag = 2;
    [m addItem:[NSMenuItem separatorItem]];
    NSMenuItem *none = [m addItemWithTitle:@"No action" action:NULL keyEquivalent:@""];
    NSMenuItem *nobody = [m addItemWithTitle:@"Nobody" action:@selector(nobodyAnswers:) keyEquivalent:@""];
    NSMenu *sub = [[NSMenu alloc] initWithTitle:@"Sub"];
    NSMenuItem *parent = [m addItemWithTitle:@"More" action:NULL keyEquivalent:@""];
    [m setSubmenu:sub forItem:parent];
    NSMenuItem *deep = [sub addItemWithTitle:@"Deep" action:@selector(go:) keyEquivalent:@"D"];
    deep.target = v;
    printf("menu: \"%s\", %ld items, Go at %ld, tag 2 \"%s\", item's menu %d, title \"More\" at %ld, submenu's supermenu %d, parent \"%s\"\n",
           s(m.title), (long)m.numberOfItems, (long)[m indexOfItem:a], s([m itemWithTag:2].title), a.menu == m,
           (long)[m indexOfItemWithTitle:@"More"], sub.supermenu == m, s(deep.parentItem.title));
    [m update];
    printf("validation: go %d, blocked %d, separator %d, no action %d, nobody answers %d, submenu %d\n", a.enabled,
           b.enabled, [m itemAtIndex:2].enabled, none.enabled, nobody.enabled, parent.enabled);
    m.autoenablesItems = NO;
    b.enabled = YES;
    [m update];
    printf("not autoenabling: blocked keeps %d\n", b.enabled);
    m.autoenablesItems = YES;

    @try {
        [sub addItem:a];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("an item in two menus: %s\n", s(e.name));
    }
    @try {
        [m insertItem:[NSMenuItem new] atIndex:99];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("insertItem:atIndex: 99: %s\n", s(e.name));
    }
    @try {
        [m itemAtIndex:-1];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("itemAtIndex: -1: %s\n", s(e.name));
    }

    /* Key equivalents: Command-G sends go:; Command-B is disabled; Command-Shift-D
     * (a capital) reaches the submenu; Command-D (no Shift) does not. */
    NSEvent *(^key)(NSString *, NSEventModifierFlags) = ^(NSString *c, NSEventModifierFlags f) {
        return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:f timestamp:0
                             windowNumber:0 context:nil characters:c charactersIgnoringModifiers:c isARepeat:NO keyCode:0];
    };
    printf("Cmd-G %d\n", [m performKeyEquivalent:key(@"g", NSEventModifierFlagCommand)]);
    printf("Cmd-B %d; ", [m performKeyEquivalent:key(@"b", NSEventModifierFlagCommand)]);
    printf("G alone %d; ", [m performKeyEquivalent:key(@"g", 0)]);
    printf("Cmd-Opt-G %d\n", [m performKeyEquivalent:key(@"g", NSEventModifierFlagCommand | NSEventModifierFlagOption)]);
    printf("Cmd-Shift-D %d\n", [m performKeyEquivalent:key(@"D", NSEventModifierFlagCommand | NSEventModifierFlagShift)]);
    printf("Cmd-D %d\n", [m performKeyEquivalent:key(@"d", NSEventModifierFlagCommand)]);
    deep.hidden = YES;
    printf("hidden: Cmd-Shift-D %d\n", [m performKeyEquivalent:key(@"D", NSEventModifierFlagCommand | NSEventModifierFlagShift)]);
    [m performActionForItemAtIndex:0];

    [m removeItem:a];
    printf("removed: %ld items, its menu nil %d, Go at %ld\n", (long)m.numberOfItems, a.menu == nil,
           (long)[m indexOfItemWithTitle:@"Go"]);
    [m removeAllItems];
    printf("all removed: %ld, submenu's supermenu nil %d\n", (long)m.numberOfItems, sub.supermenu == nil);

    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 24) pullsDown:NO];
    printf("pop-up: pulls down %d, items %ld, selected %ld, title \"%s\"\n", p.pullsDown, (long)p.numberOfItems,
           (long)p.indexOfSelectedItem, s(p.title));
    [p addItemsWithTitles:@[ @"Red", @"Green", @"Blue" ]];
    printf("3 items: selected %ld \"%s\", states %ld %ld\n", (long)p.indexOfSelectedItem, s(p.titleOfSelectedItem),
           (long)[p itemAtIndex:0].state, (long)[p itemAtIndex:1].state);
    [p selectItemWithTitle:@"Blue"];
    printf("Blue: %ld, states %ld %ld, title \"%s\"\n", (long)p.indexOfSelectedItem, (long)[p itemAtIndex:0].state,
           (long)[p itemAtIndex:2].state, s(p.title));
    [p addItemWithTitle:@"Red"];
    printf("Red again moves it last: %s %s %s, selected \"%s\"\n", s([p itemTitleAtIndex:0]), s([p itemTitleAtIndex:1]),
           s([p itemTitleAtIndex:2]), s(p.titleOfSelectedItem));
    [p itemAtIndex:0].tag = 9;
    printf("tag 9 %d -> \"%s\", tag 4 %d, selectedTag %ld\n", [p selectItemWithTag:9], s(p.titleOfSelectedItem),
           [p selectItemWithTag:4], (long)p.selectedTag);
    [p removeItemAtIndex:0];
    printf("selected removed: %ld \"%s\"\n", (long)p.indexOfSelectedItem, s(p.titleOfSelectedItem));
    p.pullsDown = YES;
    printf("pull-down: title \"%s\"\n", s(p.title));
    [p removeAllItems];
    printf("none: %ld, selected item nil %d, tag %ld\n", (long)p.numberOfItems, p.selectedItem == nil, (long)p.selectedTag);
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
static NSMenuItem *pic(NSImage *img, SEL action, NSInteger tag) {
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:@"" action:action keyEquivalent:@""];
    i.image = img;
    i.tag = tag;
    return i;
}

/* The first responder for the menus' nil-target actions. */
@interface Canvas : NSView
@end
@implementation Canvas
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)r {
    [[NSColor colorWithCalibratedWhite:0.5 alpha:1] setFill];
    NSRectFill(NSInsetRect(self.bounds, 10, 10));
}
- (void)copy:(id)sender {
    printf("canvas: copy: from %s\n", [sender isKindOfClass:NSMenuItem.class] ? "a menu item" : "something else");
}
- (void)keyDown:(NSEvent *)e {
    unichar c = e.charactersIgnoringModifiers.length ? [e.charactersIgnoringModifiers characterAtIndex:0] : 0;
    if (c >= 0xF700) printf("canvas: a function key, passed on\n");
    else printf("canvas: key down \"%s\" (no menu took it), passed on\n", s(e.charactersIgnoringModifiers));
    [super keyDown:e];
}
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@end
@implementation AppDelegate
- (void)newDocument:(id)sender {
    printf("action: newDocument: from \"%s\"\n", s([sender title]));
}
- (void)reload:(id)sender {
    printf("action: reload: from \"%s\" (F5, no modifier)\n", s([sender title]));
}
- (void)openDocument:(id)sender {
    printf("action: openDocument: (should be disabled)\n");
}
- (void)about:(id)sender {
    printf("action: about: (hidden: should not be sent)\n");
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    return item.action != @selector(openDocument:);
}
- (void)picked:(NSMenuItem *)item {
    printf("action: picked tag %ld\n", (long)item.tag);
}
- (void)dark:(NSMenuItem *)item {
    printf("action: dark appearance\n");
    WIN.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
}
- (void)popped:(NSPopUpButton *)p {
    printf("action: pop-up selected %ld\n", (long)p.indexOfSelectedItem);
}
- (void)menuWillOpen:(NSMenu *)m {
    printf("delegate: %s will open\n", s(m.title));
}
- (void)menuDidClose:(NSMenu *)m {
    printf("delegate: %s did close\n", s(m.title));
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    WIN = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                        backing:NSBackingStoreBuffered defer:NO];
    WIN.releasedWhenClosed = NO;
    printf("window before the main menu: frame %s\n", NSStringFromRect(WIN.frame).UTF8String);

    NSMenu *main = [[NSMenu alloc] initWithTitle:@"Main"];
    NSMenuItem *app = [main addItemWithTitle:@"" action:NULL keyEquivalent:@""];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"App"];
    [appMenu addItemWithTitle:@"About" action:@selector(about:) keyEquivalent:@"b"];
    app.submenu = appMenu;
    app.hidden = YES;
    NSMenuItem *file = [main addItemWithTitle:@"" action:NULL keyEquivalent:@""];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    fileMenu.delegate = self;
    [fileMenu addItemWithTitle:@"New" action:@selector(newDocument:) keyEquivalent:@"n"];
    [fileMenu addItemWithTitle:@"Open" action:@selector(openDocument:) keyEquivalent:@"o"];
    [fileMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [fileMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSMenuItem *reload = [fileMenu addItemWithTitle:@"Reload" action:@selector(reload:)
                                       keyEquivalent:[NSString stringWithFormat:@"%C", (unichar)NSF5FunctionKey]];
    reload.keyEquivalentModifierMask = 0;
    file.submenu = fileMenu;
    NSMenuItem *viewItem = [main addItemWithTitle:@"" action:NULL keyEquivalent:@""];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"View"];
    viewMenu.delegate = self;
    NSMenuItem *red = pic(square(0.8, 0.1, 0.1), @selector(picked:), 1);
    red.state = NSControlStateValueOn;
    [viewMenu addItem:red];
    [viewMenu addItem:pic(square(0.1, 0.6, 0.1), @selector(picked:), 2)];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *more = pic(square(0.1, 0.2, 0.8), NULL, 3);
    NSMenu *moreMenu = [[NSMenu alloc] initWithTitle:@"More"];
    moreMenu.delegate = self;
    [moreMenu addItem:pic(square(0.9, 0.6, 0.1), @selector(picked:), 31)];
    NSMenuItem *off = pic(square(0.5, 0.5, 0.5), @selector(picked:), 32);
    off.state = NSControlStateValueMixed;
    [moreMenu addItem:off];
    more.submenu = moreMenu;
    [viewMenu addItem:more];
    [viewMenu addItem:pic(square(0.1, 0.1, 0.1), @selector(openDocument:), 4)];
    viewItem.submenu = viewMenu;
    NSApp.mainMenu = main;
    printf("main menu set, window ordered out: frame %s, content %s\n", NSStringFromRect(WIN.frame).UTF8String,
           NSStringFromSize(WIN.contentView.frame.size).UTF8String);

    Canvas *canvas = [[Canvas alloc] initWithFrame:NSMakeRect(20, 20, 100, 100)];
    NSMenu *context = [[NSMenu alloc] initWithTitle:@"Context"];
    context.delegate = self;
    [context addItem:pic(square(0.8, 0.1, 0.8), @selector(dark:), 5)];
    [context addItem:pic(square(0.1, 0.8, 0.8), @selector(picked:), 6)];
    canvas.menu = context;
    [WIN.contentView addSubview:canvas];

    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(150, 160, 120, 26) pullsDown:NO];
    for (int k = 0; k < 3; k++) [p.menu addItem:pic(square(0.2 * k, 0.3, 0.6), NULL, 10 + k)];
    [p selectItemAtIndex:0];
    p.target = self;
    p.action = @selector(popped:);
    [WIN.contentView addSubview:p];
    /* A window without a title bar shows no menu bar: its frame stays. */
    static NSWindow *plain;
    plain = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 120, 80) styleMask:NSWindowStyleMaskBorderless
                                          backing:NSBackingStoreBuffered defer:NO];
    plain.releasedWhenClosed = NO;
    [plain orderBack:nil];
    printf("borderless window ordered in: frame %s\n", NSStringFromRect(plain.frame).UTF8String);
    [plain orderOut:nil];
    [WIN makeKeyAndOrderFront:nil];
    [WIN makeFirstResponder:canvas];
    printf("ordered in: frame %s, content %s\n", NSStringFromRect(WIN.frame).UTF8String,
           NSStringFromSize(WIN.contentView.frame.size).UTF8String);
}
@end

static AppDelegate *DELEGATE;

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        model();
        fflush(stdout);
        DELEGATE = [AppDelegate new];
        [NSApplication sharedApplication].delegate = DELEGATE;
    }
    return NSApplicationMain(argc, argv);
}
