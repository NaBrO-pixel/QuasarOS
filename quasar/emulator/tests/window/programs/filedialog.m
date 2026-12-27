/* GTK's file dialog for NSOpenPanel and NSSavePanel on the desktop
 * (docs/APPKIT.md A8): an open panel titled "Quasar open" runs modally;
 * the test types a path into it through the compositor. Then a save
 * panel titled "Quasar save" is begun as a sheet of the window; the test
 * types a name. The program prints the responses and terminates.
 * argv[1] is the directory the dialogs start in. */
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSString *DIR;
@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 360, 240) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"Quasar file dialog test";
    [self.window makeKeyAndOrderFront:nil];
    [self performSelector:@selector(open) withObject:nil afterDelay:0];
}
- (void)open {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.title = @"Quasar open";
    p.directoryURL = [NSURL fileURLWithPath:DIR];
    printf("open shown\n");
    fflush(stdout);
    NSModalResponse r = [p runModal];
    printf("open ended %ld: %s\n", (long)r, p.URL.path.lastPathComponent.UTF8String);
    fflush(stdout);
    NSSavePanel *s = [NSSavePanel savePanel];
    s.title = @"Quasar save";
    s.directoryURL = [NSURL fileURLWithPath:DIR];
    s.nameFieldStringValue = @"untitled.txt";
    [s beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r2) {
        printf("save ended %ld: %s in the directory %d\n", (long)r2, s.URL.path.lastPathComponent.UTF8String,
               [s.URL.path.stringByDeletingLastPathComponent isEqual:DIR]);
        printf("terminating\n");
        fflush(stdout);
        [NSApp terminate:nil];
    }];
    printf("save shown\n");
    fflush(stdout);
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        static App *app;
        app = [App new];
        DIR = argc > 1 ? @(argv[1]) : NSTemporaryDirectory();
        [NSApplication sharedApplication].delegate = app;
    }
    return NSApplicationMain(argc, argv);
}
