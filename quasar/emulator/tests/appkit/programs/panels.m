/* AppKit A8b: frame autosave, NSWorkspace and the file panels
 * (docs/FRAMEWORKS.md §7i). The first part saves and restores window
 * frames through the user defaults and opens a file and a URL with the
 * host's handlers (tests/appkit/run.sh installs a test handler: a desktop
 * entry for text/plain and qtest: URLs whose program appends its
 * argument to $QUASAR_TEST_HANDLER_OUT).
 * The scripted part shows save and open panels the script answers
 * ("choose PATH..." and "cancel"), run modally and begun with a handler.
 * With QUASAR_TEST_MODE=open the program shows an open panel at once and
 * quits (the negative runs: an answer the panel refuses stops the
 * script; with no script the panel is cancelled). */
#include <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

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
static NSString *DIR;
/* A URL's path relative to DIR. */
static const char *P(NSURL *u) {
    if (!u) return "nil";
    NSString *p = u.path;
    if ([p hasPrefix:DIR]) p = [p substringFromIndex:DIR.length];
    return p.length ? p.UTF8String : "(the directory)";
}
static NSWindow *window(NSRect r, NSWindowStyleMask m) {
    return [[NSWindow alloc] initWithContentRect:r styleMask:m backing:NSBackingStoreBuffered defer:NO];
}

/* ---- frame autosave --------------------------------------------------------------------------- */

static void autosave(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    for (NSString *n in @[ @"QuasarTestMain", @"QuasarTestFixed", @"QuasarTestController" ]) [NSWindow removeFrameUsingName:n];
    NSWindow *a = window(NSMakeRect(100, 100, 300, 200), NSWindowStyleMaskTitled | NSWindowStyleMaskResizable);
    printf("autosave name at first \"%s\"; saved frame string: %s\n", S(a.frameAutosaveName), S(a.stringWithSavedFrame));
    printf("set the name: %d; saved now %s\n", [a setFrameAutosaveName:@"QuasarTestMain"], S([d stringForKey:@"NSWindow Frame QuasarTestMain"]));
    [a setFrameOrigin:NSMakePoint(150, 120)];
    printf("moved: saved %s\n", S([d stringForKey:@"NSWindow Frame QuasarTestMain"]));
    [a setContentSize:NSMakeSize(320, 210)];
    printf("resized: saved %s\n", S([d stringForKey:@"NSWindow Frame QuasarTestMain"]));
    NSWindow *b = window(NSMakeRect(0, 0, 100, 100), NSWindowStyleMaskTitled | NSWindowStyleMaskResizable);
    printf("another window takes the same name: %d (name \"%s\")\n", [b setFrameAutosaveName:@"QuasarTestMain"], S(b.frameAutosaveName));
    printf("the first gives it up: %d; the second takes it: %d and its frame becomes the saved one: %s\n", [a setFrameAutosaveName:@""],
           [b setFrameAutosaveName:@"QuasarTestMain"], R(b.frame));
    [a setFrameOrigin:NSMakePoint(10, 10)];
    printf("the first moves (no name): saved still %s\n", S([d stringForKey:@"NSWindow Frame QuasarTestMain"]));
    printf("setFrameUsingName: on the first: %d, frame %s; an unknown name: %d\n", [a setFrameUsingName:@"QuasarTestMain"], R(a.frame),
           [a setFrameUsingName:@"QuasarTestNothing"]);
    NSRect before = a.frame;
    [a setFrameFromString:@"garbage"];
    [a setFrameFromString:@"1 2 3"];
    printf("setFrameFromString: with garbage and 3 numbers changes nothing: %d\n", NSEqualRects(before, a.frame));
    [a setFrameFromString:@"  5  6 200 150 0 0 1440 876 "];
    printf("with spaces around: %s\n", R(a.frame));
    NSWindow *fixed = window(NSMakeRect(0, 0, 100, 80), NSWindowStyleMaskTitled);
    [fixed setFrameFromString:@"40 50 300 300 0 0 1440 876"];
    printf("a window that is not resizable keeps its size (its top left placed): %s\n", R(fixed.frame));
    [fixed saveFrameUsingName:@"QuasarTestFixed"];
    [fixed setFrameOrigin:NSMakePoint(0, 0)];
    printf("forced: %d %s\n", [fixed setFrameUsingName:@"QuasarTestFixed" force:YES], R(fixed.frame));
    [d setObject:@"20 30 400 300 0 0 1440 876" forKey:@"NSWindow Frame QuasarTestFixed"];
    printf("forced with another size: %d %s\n", [fixed setFrameUsingName:@"QuasarTestFixed" force:YES], R(fixed.frame));
    [NSWindow removeFrameUsingName:@"QuasarTestFixed"];
    printf("removed: %d; setFrameUsingName: then %d\n", [d stringForKey:@"NSWindow Frame QuasarTestFixed"] == nil, [fixed setFrameUsingName:@"QuasarTestFixed"]);
    NSWindowController *wc = [[NSWindowController alloc] initWithWindow:nil];
    wc.windowFrameAutosaveName = @"QuasarTestController";
    [d setObject:@"60 70 250 180 0 0 1440 876" forKey:@"NSWindow Frame QuasarTestController"];
    NSWindow *c = window(NSMakeRect(0, 0, 100, 100), NSWindowStyleMaskTitled | NSWindowStyleMaskResizable);
    wc.window = c;
    printf("a window controller's name given to its window: \"%s\", frame %s\n", S(c.frameAutosaveName), R(c.frame));
    for (NSString *n in @[ @"QuasarTestMain", @"QuasarTestController" ]) [NSWindow removeFrameUsingName:n];
}

/* ---- NSWorkspace ------------------------------------------------------------------------------ */

static NSString *waitForHandler(NSString *out, NSUInteger lines) {
    for (int i = 0; i < 100; i++) {
        NSString *s = [NSString stringWithContentsOfFile:out encoding:NSUTF8StringEncoding error:NULL];
        if (s && [s componentsSeparatedByString:@"\n"].count > lines) return s;
        usleep(50000);
    }
    return nil;
}
static void workspace(void) {
    NSWorkspace *ws = NSWorkspace.sharedWorkspace;
    printf("shared workspace the same each time %d\n", ws == NSWorkspace.sharedWorkspace);
    raises("openURL: nil", ^{ [ws openURL:nil]; });
    raises("URLForApplicationToOpenURL: nil", ^{ [ws URLForApplicationToOpenURL:nil]; });
    const char *out = getenv("QUASAR_TEST_HANDLER_OUT");
    if (!out) {
        printf("(no test handler)\n");
        return;
    }
    NSString *file = [DIR stringByAppendingPathComponent:@"doc.txt"];
    [@"text\n" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSURL *fu = [NSURL fileURLWithPath:file];
    printf("the handler for the file: %s; for qtest: URLs: %s\n", S([ws URLForApplicationToOpenURL:fu].lastPathComponent),
           S([ws URLForApplicationToOpenURL:[NSURL URLWithString:@"qtest://hello"]].lastPathComponent));
    printf("a scheme nothing handles: %d; a file that does not exist: %d\n",
           [ws URLForApplicationToOpenURL:[NSURL URLWithString:@"quasar-nothing-handles-this://x"]] == nil,
           [ws URLForApplicationToOpenURL:[NSURL fileURLWithPath:@"/nonexistent/file.qtest"]] == nil);
    NSString *o = @(out);
    printf("openURL: of the file: %d\n", [ws openURL:fu]);
    NSString *got = waitForHandler(o, 1);
    printf("  the handler got: %s\n", got ? ([got containsString:@"doc.txt"] ? "the file" : got.UTF8String) : "nothing");
    printf("openURL: qtest://hello: %d\n", [ws openURL:[NSURL URLWithString:@"qtest://hello"]]);
    got = waitForHandler(o, 2);
    printf("  the handler got: %s\n", got ? ([got containsString:@"qtest://hello"] ? "qtest://hello" : got.UTF8String) : "nothing");
    printf("openFile: %d\n", [ws openFile:file]);
    got = waitForHandler(o, 3);
    printf("  the handler got it: %d\n", got != nil);
    printf("openURL: of a scheme nothing handles: %d\n", [ws openURL:[NSURL URLWithString:@"quasar-nothing-handles-this://x"]]);
}

/* ---- the panels -------------------------------------------------------------------------------- */

@interface Probe : NSView
@property (copy) void (^clicked)(void);
@end
@implementation Probe
- (void)drawRect:(NSRect)r {
    [NSColor.systemBlueColor setFill];
    NSRectFill(self.bounds);
}
- (void)mouseDown:(NSEvent *)e {
    if (self.clicked) self.clicked();
}
@end

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@property int step;
@end
@implementation App
- (void)next {
    self.step++;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = [NSURL fileURLWithPath:DIR];
    if (self.step == 1) {
        NSSavePanel *p = [NSSavePanel savePanel];
        printf("save panel: prompt \"%s\", message \"%s\", name \"%s\", directory the home %d, can create directories %d, hidden files %d, URL nil %d\n",
               S(p.prompt), S(p.message), S(p.nameFieldStringValue), [p.directoryURL.path isEqual:NSHomeDirectory()], p.canCreateDirectories,
               p.showsHiddenFiles, p.URL == nil);
        p.directoryURL = dir;
        p.allowedFileTypes = @[ @"txt", @"text" ];
        p.nameFieldStringValue = @"Untitled";
        NSModalResponse r = [p runModal];
        printf("save 1: %ld, URL %s, name \"%s\", directory %s\n", (long)r, P(p.URL), S(p.nameFieldStringValue), P(p.directoryURL));
    } else if (self.step == 2) {
        NSSavePanel *p = [NSSavePanel savePanel];
        p.directoryURL = dir;
        p.allowedFileTypes = @[ @"txt", @"text" ];
        NSModalResponse r = [p runModal];
        printf("save 2: %ld, URL %s (a name with an allowed extension keeps it)\n", (long)r, P(p.URL));
        p = [NSSavePanel savePanel];
        printf("save 3 (cancelled): %ld, URL nil %d\n", (long)[p runModal], p.URL == nil);
    } else if (self.step == 3) {
        NSOpenPanel *p = [NSOpenPanel openPanel];
        printf("open panel: prompt \"%s\", files %d, directories %d, multiple %d, can create directories %d, URLs %lu\n", S(p.prompt), p.canChooseFiles,
               p.canChooseDirectories, p.allowsMultipleSelection, p.canCreateDirectories, (unsigned long)p.URLs.count);
        p.directoryURL = dir;
        p.allowsMultipleSelection = YES;
        NSModalResponse r = [p runModal];
        printf("open 1: %ld, URLs %lu: %s %s; URL %s\n", (long)r, (unsigned long)p.URLs.count, P(p.URLs[0]), P(p.URLs[1]), P(p.URL));
    } else if (self.step == 4) {
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.directoryURL = dir;
        p.canChooseFiles = NO;
        p.canChooseDirectories = YES;
        NSModalResponse r = [p runModal];
        printf("open 2 (a directory): %ld, URL %s, directory %s\n", (long)r, P(p.URL), P(p.directoryURL));
    } else if (self.step == 5) {
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.directoryURL = dir;
        __weak App *me = self;
        [p beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
            printf("open 3's handler: %ld, URL %s; attached sheet nil %d\n", (long)r, P(p.URL), me.window.attachedSheet == nil);
        }];
        printf("open 3 begun as a sheet: returned at once; attached sheet nil %d\n", self.window.attachedSheet == nil);
        raises("another panel while one waits", ^{ [[NSSavePanel savePanel] runModal]; });
    } else if (self.step == 6) {
        NSSavePanel *p = [NSSavePanel savePanel];
        [p beginWithCompletionHandler:^(NSModalResponse r) { printf("save 4's handler: %ld\n", (long)r); }];
        raises("beginWithCompletionHandler: nil", ^{ [[NSSavePanel savePanel] beginWithCompletionHandler:nil]; });
        raises("beginSheetModalForWindow: nil", ^{ [[NSSavePanel savePanel] beginSheetModalForWindow:nil completionHandler:^(NSModalResponse r) {}]; });
    } else {
        printf("files: %s\n", S([[fm contentsOfDirectoryAtPath:DIR error:NULL] componentsJoinedByString:@" "]));
    }
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    if (getenv("QUASAR_TEST_MODE")) {
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.directoryURL = [NSURL fileURLWithPath:DIR];
        printf("open: %ld\n", (long)[p runModal]);
        fflush(stdout);
        [NSApp terminate:nil];
        return;
    }
    self.window = window(NSMakeRect(100, 100, 200, 100), NSWindowStyleMaskTitled);
    Probe *p = [[Probe alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    __weak App *me = self;
    p.clicked = ^{ [me next]; };
    [self.window.contentView addSubview:p];
    [self.window makeKeyAndOrderFront:nil];
}
@end

static App *APP;
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        DIR = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"quasar-panels-%d", getpid()]];
        [fm createDirectoryAtPath:[DIR stringByAppendingPathComponent:@"sub"] withIntermediateDirectories:YES attributes:nil error:NULL];
        for (NSString *f in @[ @"a.txt", @"b.txt" ]) [@"x" writeToFile:[DIR stringByAppendingPathComponent:f] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        if (!getenv("QUASAR_TEST_MODE")) {
            autosave();
            workspace();
        }
        fflush(stdout);
        APP = [App new];
        [NSApplication sharedApplication].delegate = APP;
        int r = NSApplicationMain(argc, argv);
        return r;
    }
}
