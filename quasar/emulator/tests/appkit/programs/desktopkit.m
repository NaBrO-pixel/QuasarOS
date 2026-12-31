// The AppKit additions the first real application needed
// (docs/REAL_APPLICATIONS.md R4c, RD-10): the older pasteboard type names,
// NSFontManager, NSProgressIndicator's usesThreadedAnimation, NSMenuItem's
// toolTip and NSTextStorage's font and foregroundColor. With the argument
// "statusbar", +[NSStatusBar systemStatusBar] is called: Quasar stops the
// program with status 5 (run.sh checks it). With "modal yes" or "modal no"
// (R4d), a panel runs modal with preventsApplicationTerminationWhenModal
// set so, and the script's quit is refused (yes) or ends the application
// (no).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static void say(NSString *s) { printf("%s\n", s.UTF8String); }

static void pasteboard(void) {
    say(@"-- pasteboard names");
    say([NSString stringWithFormat:@"string: %@ same %d", NSStringPboardType, [NSStringPboardType isEqual:NSPasteboardTypeString]]);
    say([NSString stringWithFormat:@"url: %@; filenames: %@", NSURLPboardType, NSFilenamesPboardType]);
    NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
    [pb clearContents];
    [pb setString:@"old name" forType:NSStringPboardType];
    say([NSString stringWithFormat:@"read as the new name: %@", [pb stringForType:NSPasteboardTypeString]]);
    [pb clearContents];
    [pb setString:@"new name" forType:NSPasteboardTypeString];
    say([NSString stringWithFormat:@"read as the old name: %@", [pb stringForType:NSStringPboardType]]);
    say([NSString stringWithFormat:@"filenames: %@", [pb stringForType:NSFilenamesPboardType]]);
}

static void fonts(void) {
    say(@"-- font manager");
    NSFontManager *m = [NSFontManager sharedFontManager];
    NSFontManager *n = [[NSFontManager alloc] init];
    say([NSString stringWithFormat:@"shared: %d, init gives it: %d", m == [NSFontManager sharedFontManager], n == m]);
    NSFont *f = [NSFont fontWithName:@"Monaco" size:13];
    NSFont *g = [m convertFont:f toSize:20];
    say([NSString stringWithFormat:@"converted: %.0f -> %.0f, same family %d", f.pointSize, g.pointSize, [f.familyName isEqual:g.familyName]]);
    NSFont *s = [m convertFont:[NSFont systemFontOfSize:11] toSize:9];
    say([NSString stringWithFormat:@"system font: %.0f", s.pointSize]);
    say([NSString stringWithFormat:@"nil: %@", [m convertFont:nil toSize:12]]);
}

static void progress(void) {
    say(@"-- progress indicator");
    NSProgressIndicator *p = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
    say([NSString stringWithFormat:@"threaded: %d", p.usesThreadedAnimation]);
    p.usesThreadedAnimation = YES;
    say([NSString stringWithFormat:@"threaded: %d", p.usesThreadedAnimation]);
    [p startAnimation:nil];
    [p stopAnimation:nil];
    p.usesThreadedAnimation = NO;
    say([NSString stringWithFormat:@"threaded: %d", p.usesThreadedAnimation]);
}

static void menuItem(void) {
    say(@"-- menu item tool tip");
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:@"Run" action:NULL keyEquivalent:@""];
    say([NSString stringWithFormat:@"tool tip: %@", i.toolTip]);
    NSMutableString *t = [NSMutableString stringWithString:@"Run the script"];
    i.toolTip = t;
    [t appendString:@" (changed)"];   // copied when set
    say([NSString stringWithFormat:@"tool tip: %@", i.toolTip]);
    i.toolTip = nil;
    say([NSString stringWithFormat:@"tool tip: %@", i.toolTip]);
}

// (R4d) Saved frames leave out Quasar's in-window menu bar: with a main
// menu, a frame saved and restored keeps the window's size.
static void autosave(void) {
    say(@"-- frame autosave with a menu bar");
    NSMenu *bar = [[NSMenu alloc] initWithTitle:@""];
    [bar addItem:[[NSMenuItem alloc] initWithTitle:@"App" action:NULL keyEquivalent:@""]];
    [NSApplication sharedApplication].mainMenu = bar;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    NSString *saved = w.stringWithSavedFrame;
    NSArray *n = [saved componentsSeparatedByString:@" "];
    say([NSString stringWithFormat:@"saved size %@ x %@; frame height %.0f", n[2], n[3], w.frame.size.height]);
    [w setFrameFromString:saved];
    say([NSString stringWithFormat:@"restored: content %.0f x %.0f", w.contentLayoutRect.size.width, w.contentLayoutRect.size.height]);
    [w setFrameFromString:@"100 100 300 228 0 0 1440 876"];
    say([NSString stringWithFormat:@"from a string: content %.0f x %.0f", w.contentLayoutRect.size.width, w.contentLayoutRect.size.height]);
    [NSApplication sharedApplication].mainMenu = nil;
    say([NSString stringWithFormat:@"prevents termination when modal: %d", w.preventsApplicationTerminationWhenModal]);
    w.preventsApplicationTerminationWhenModal = NO;
    say([NSString stringWithFormat:@"prevents termination when modal: %d", w.preventsApplicationTerminationWhenModal]);
}

static void storage(void) {
    say(@"-- text storage");
    NSTextStorage *t = [[NSTextStorage alloc] init];
    NSFont *mono = [NSFont fontWithName:@"Monaco" size:13];
    t.font = mono;   // empty: nothing to set
    say([NSString stringWithFormat:@"empty: font %@ colour %@", t.font, t.foregroundColor]);
    [t appendAttributedString:[[NSAttributedString alloc] initWithString:@"hello "]];
    [t appendAttributedString:[[NSAttributedString alloc] initWithString:@"world" attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:20]}]];
    t.font = mono;
    t.foregroundColor = [NSColor redColor];
    NSRange r;
    NSFont *at = [t attribute:NSFontAttributeName atIndex:8 effectiveRange:&r];
    say([NSString stringWithFormat:@"font %.0f over %lu..%lu; same %d", at.pointSize, (unsigned long)r.location, (unsigned long)NSMaxRange(r), t.font == mono]);
    say([NSString stringWithFormat:@"colour is red: %d", [t.foregroundColor isEqual:[NSColor redColor]]]);
    say([NSString stringWithFormat:@"edited mask after the last set: %lu", (unsigned long)t.editedMask]);
    // Text added afterwards takes its own attributes.
    [t appendAttributedString:[[NSAttributedString alloc] initWithString:@"!"]];
    say([NSString stringWithFormat:@"added text: font %@", [t attribute:NSFontAttributeName atIndex:11 effectiveRange:NULL]]);
    t.foregroundColor = nil;
    say([NSString stringWithFormat:@"colour removed: %@ %@", t.foregroundColor, [t attribute:NSForegroundColorAttributeName atIndex:3 effectiveRange:NULL]]);
}

@interface Ending : NSObject <NSApplicationDelegate>
@end
@implementation Ending
- (void)applicationWillTerminate:(NSNotification *)n {
    say(@"will terminate");
    fflush(stdout);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && strcmp(argv[1], "modal") == 0) {
            NSApplication *app = [NSApplication sharedApplication];
            Ending *e = [Ending new];
            app.delegate = e;
            NSPanel *p = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered defer:NO];
            p.title = @"Modal";
            p.preventsApplicationTerminationWhenModal = strcmp(argv[2], "yes") == 0;
            say([NSString stringWithFormat:@"running modal, prevents %d", p.preventsApplicationTerminationWhenModal]);
            fflush(stdout);
            [app runModalForWindow:p];
            say(@"modal ended");
            return 0;
        }
        if (argc > 1 && strcmp(argv[1], "statusbar") == 0) {
            say(@"asking for the status bar");
            fflush(stdout);
            NSStatusBar *b = [NSStatusBar systemStatusBar];
            say([NSString stringWithFormat:@"status bar: %@", b]);
            return 0;
        }
        pasteboard();
        fonts();
        progress();
        menuItem();
        storage();
        autosave();
    }
    return 0;
}
