/* WebView (docs/REAL_APPLICATIONS.md R4b, RD-5): reached by class name,
 * since the SDK does not declare WebKit. What is set on it is kept;
 * loading content stops the program with the message's name (status 5),
 * so "not reached" must never print. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        Class wv = objc_getClass("WebView");
        Class wp = objc_getClass("WebPreferences");
        printf("classes: %s %s\n", wv ? "WebView" : "none", wp ? "WebPreferences" : "none");
        printf("a view: %s\n", [wv isSubclassOfClass:[NSView class]] ? "yes" : "no");
        id w = ((id (*)(id, SEL, NSRect, id, id))objc_msgSend)([wv alloc], sel_registerName("initWithFrame:frameName:groupName:"),
                                                                NSMakeRect(0, 0, 200, 100), @"main", @"group");
        printf("frame: %s\n", [NSStringFromRect([w frame]) UTF8String]);
        printf("group: %s\n", [[w valueForKey:@"groupName"] UTF8String]);
        printf("back-forward list: %d\n", (int)((BOOL (*)(id, SEL))objc_msgSend)(w, sel_registerName("maintainsBackForwardList")));
        ((void (*)(id, SEL, BOOL))objc_msgSend)(w, sel_registerName("setAllowsUndo:"), YES);
        printf("allows undo: %d\n", (int)((BOOL (*)(id, SEL))objc_msgSend)(w, sel_registerName("allowsUndo")));
        NSObject *delegate = [NSObject new];
        [w setValue:delegate forKey:@"UIDelegate"];
        [w setValue:delegate forKey:@"frameLoadDelegate"];
        printf("delegates kept: %s\n", [w valueForKey:@"UIDelegate"] == delegate && [w valueForKey:@"frameLoadDelegate"] == delegate ? "yes" : "no");
        printf("preferences: %s\n", [w valueForKey:@"preferences"] ? "set" : "nil");
        @try {
            ((void (*)(id, SEL, id))objc_msgSend)(w, sel_registerName("setPreferences:"), @"not preferences");
            printf("setPreferences: accepted a string\n");
        } @catch (NSException *e) {
            printf("setPreferences: %s\n", [[e name] UTF8String]);
        }
        printf("responds to mainFrame: %s\n", [w respondsToSelector:sel_registerName("mainFrame")] ? "yes" : "no");
        fflush(stdout);
        ((id (*)(id, SEL))objc_msgSend)(w, sel_registerName("mainFrame"));
        printf("not reached\n");
    }
    return 0;
}
