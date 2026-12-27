/* Quasar SDK: NSAlert (docs/FRAMEWORKS.md §7i): a panel with an icon,
 * the message and informative texts, an accessory view, a suppression
 * check box and buttons (the first rightmost, with Return; "Cancel" with
 * Escape; "Don't Save" with Command-D), run modally or as a sheet.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSALERT_H
#define QUASAR_NSALERT_H

#include <AppKit/NSApplication.h>
#include <AppKit/NSPanel.h>

@class NSButton, NSImage, NSView, NSError;

typedef NS_ENUM(NSUInteger, NSAlertStyle) {
    NSAlertStyleWarning = 0,
    NSAlertStyleInformational = 1,
    NSAlertStyleCritical = 2
};
static const NSModalResponse NSAlertFirstButtonReturn = 1000;
static const NSModalResponse NSAlertSecondButtonReturn = 1001;
static const NSModalResponse NSAlertThirdButtonReturn = 1002;

@interface NSAlert : NSObject
+ (NSAlert *)alertWithError:(NSError *)error;
@property (copy) NSString *messageText;
@property (copy) NSString *informativeText;
@property NSAlertStyle alertStyle;
/* The application's icon when none is set. */
@property (strong) NSImage *icon;
@property (strong) NSView *accessoryView;
@property BOOL showsSuppressionButton;
@property (readonly, strong) NSButton *suppressionButton;
@property (readonly, copy) NSArray *buttons;
- (NSButton *)addButtonWithTitle:(NSString *)title;
@property (readonly, strong) NSWindow *window;
- (void)layout;
- (NSModalResponse)runModal;
- (void)beginSheetModalForWindow:(NSWindow *)sheetWindow completionHandler:(void (^)(NSModalResponse returnCode))handler;
@end

#endif
