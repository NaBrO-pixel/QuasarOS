/* A sheet and a modal alert on the desktop (docs/APPKIT.md A8): the
 * window "Quasar sheet test" shows an alert as its sheet (titled "Quasar
 * sheet"); when that ends, an alert titled "Quasar alert" runs modally;
 * when that ends, the program prints the responses and terminates. The
 * test answers each with a key sent through the compositor. */
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 360, 240) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"Quasar sheet test";
    [self.window makeKeyAndOrderFront:nil];
    NSAlert *a = [NSAlert new];
    a.messageText = @"A sheet";
    [a addButtonWithTitle:@"OK"];
    [a addButtonWithTitle:@"Cancel"];
    a.window.title = @"Quasar sheet";
    [a beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        printf("sheet ended %ld, key the window %d\n", (long)r, NSApp.keyWindow == self.window);
        fflush(stdout);
        [self performSelector:@selector(modal) withObject:nil afterDelay:0];
    }];
    printf("sheet shown: key it %d, main the window %d\n", NSApp.keyWindow == a.window, NSApp.mainWindow == self.window);
    fflush(stdout);
}
- (void)modal {
    NSAlert *a = [NSAlert new];
    a.messageText = @"A modal alert";
    a.window.title = @"Quasar alert";
    printf("modal shown\n");
    fflush(stdout);
    NSModalResponse r = [a runModal];
    printf("modal ended %ld\n", (long)r);
    printf("terminating\n");
    fflush(stdout);
    [NSApp terminate:nil];
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        static App *app;
        app = [App new];
        [NSApplication sharedApplication].delegate = app;
    }
    return NSApplicationMain(argc, argv);
}
