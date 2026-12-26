/* The general pasteboard on the desktop (docs/APPKIT.md A5): "clip copy
 * TEXT" puts TEXT on it at its first key down and keeps it there;
 * "clip paste" prints what is there at its first key down and quits. A
 * Wayland client may only set the clipboard after input, hence the keys. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int COPY;
static NSString *TEXT;
@interface V : NSView
@end
@implementation V
- (BOOL)acceptsFirstResponder { return YES; }
- (void)keyDown:(NSEvent *)e {
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    if (COPY) {
        NSInteger n = [pb clearContents];
        BOOL ok = [pb setString:TEXT forType:NSPasteboardTypeString];
        printf("copied %d, changeCount %ld -> %ld, types %lu\n", ok, (long)n, (long)pb.changeCount, (unsigned long)pb.types.count);
        printf("reads back its own: %s\n", [pb stringForType:NSPasteboardTypeString].UTF8String);
    } else {
        NSString *s = [pb stringForType:NSPasteboardTypeString];
        printf("pasted: %s (string type offered %d)\n", s ? s.UTF8String : "(nil)",
               [pb availableTypeFromArray:@[ NSPasteboardTypePNG, NSPasteboardTypeString ]] != nil);
        NSArray *strings = [pb readObjectsForClasses:@[ [NSString class] ] options:nil];
        printf("readObjects: %lu\n", (unsigned long)strings.count);
        fflush(stdout);
        [NSApp terminate:nil];
    }
    fflush(stdout);
}
@end
int main(int argc, const char **argv) {
    @autoreleasepool {
        COPY = argc > 2 && !strcmp(argv[1], "copy");
        if (COPY) TEXT = [NSString stringWithUTF8String:argv[2]];
        NSApplication *app = [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        w.title = COPY ? @"Quasar copy" : @"Quasar paste";
        V *v = [[V alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        w.contentView = v;
        [w makeFirstResponder:v];
        [w makeKeyAndOrderFront:nil];
        printf("ready\n");
        fflush(stdout);
        [app run];
    }
    return 0;
}
