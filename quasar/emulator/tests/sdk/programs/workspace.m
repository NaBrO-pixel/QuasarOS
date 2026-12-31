// NSWorkspace's additions for real applications (docs/REAL_APPLICATIONS.md
// R3): fullPathForApplication: over Quasar's applications search path
// (run.sh sets it with QUASAR_CONFIG), noteFileSystemChanged: and
// NSUpdateDynamicServices, which do nothing. Negative cases: names that
// are not installed, a path, an empty name, nil.
#import <AppKit/AppKit.h>
#include <stdio.h>

static void full(NSWorkspace *w, NSString *name) {
    NSString *p = [w fullPathForApplication:name];
    printf("%s: %s\n", name == nil ? "(nil)" : name.UTF8String, p == nil ? "nil" : p.lastPathComponent.UTF8String);
    if (p != nil) printf("  in %s\n", p.stringByDeletingLastPathComponent.lastPathComponent.UTF8String);
}

int main(void) {
    @autoreleasepool {
        NSWorkspace *w = NSWorkspace.sharedWorkspace;
        full(w, @"First");
        full(w, @"First.app");
        full(w, @"Second");
        full(w, @"Shared");
        full(w, @"Xcode");
        full(w, @"First/Contents");
        full(w, @"");
        full(w, nil);
        [w noteFileSystemChanged:@"/tmp"];
        [w noteFileSystemChanged];
        NSUpdateDynamicServices();
        printf("notes and services: done\n");
    }
    return 0;
}
