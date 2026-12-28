// The nib application (docs/APPKIT.md A9d): started by NSApplicationMain
// from its main nib (Info.plist NSMainNibFile), which tests/validate/
// mainnib.nc writes. The nib makes NibDelegate, the application's
// delegate (an outlet of File's Owner, the application), connects its
// window outlet, the button's action and the main menu; the program
// reports what it finds, presses the button and quits.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

@interface NibDelegate : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@end

@implementation NibDelegate {
    int _awoken;
}
- (void)awakeFromNib {
    _awoken++;
    printf("awakeFromNib: window outlet %s\n", self.window != nil ? "connected" : "nil");
}
- (void)pressed:(id)sender {
    printf("pressed: %s\n", [[sender title] UTF8String]);
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSWindow *w = self.window;
    printf("delegate: the application's %d, awoken %d time(s)\n", NSApp.delegate == self, _awoken);
    printf("window: \"%s\", visible %d, key %d, %.0fx%.0f\n", [w.title UTF8String], w.isVisible, NSApp.keyWindow == w,
           w.contentView.frame.size.width, w.contentView.frame.size.height);
    NSButton *b = w.contentView.subviews.count == 1 ? (NSButton *)w.contentView.subviews[0] : nil;
    printf("button: \"%s\", target the delegate %d, action %s\n", [b.title UTF8String], b.target == self,
           sel_getName(b.action));
    [b performClick:nil];
    NSMenu *m = NSApp.mainMenu;
    NSMenuItem *quit = [[m itemAtIndex:0].submenu itemAtIndex:0];
    printf("main menu: \"%s\" > \"%s\" > \"%s\" (%s), target nil %d\n", [m.title UTF8String], [[m itemAtIndex:0].title UTF8String],
           [quit.title UTF8String], sel_getName(quit.action), quit.target == nil);
    fflush(stdout);
    [NSApp terminate:nil];
}
@end

int main(int argc, const char *argv[]) {
    return NSApplicationMain(argc, argv);
}
