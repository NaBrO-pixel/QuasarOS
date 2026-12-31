// The AppKit additions the first real application needed
// (docs/REAL_APPLICATIONS.md R4c, RD-10): the older pasteboard type names,
// NSFontManager, NSProgressIndicator's usesThreadedAnimation, NSMenuItem's
// toolTip and NSTextStorage's font and foregroundColor. With the argument
// "statusbar", +[NSStatusBar systemStatusBar] is called: Quasar stops the
// program with status 5 (run.sh checks it).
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

int main(int argc, char **argv) {
    @autoreleasepool {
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
    }
    return 0;
}
