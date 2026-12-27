/* Quasar SDK: NSWindowController (docs/FRAMEWORKS.md §7g). Written for
 * Quasar from Apple's public documentation; not an Apple header. Window
 * nibs are not provided (AD-11): use initWithWindow:. Cascading is not
 * provided. */
#ifndef QUASAR_NSWINDOWCONTROLLER_H
#define QUASAR_NSWINDOWCONTROLLER_H

#include <AppKit/NSResponder.h>
#include <AppKit/NSWindow.h>
#include <AppKit/NSViewController.h>

@interface NSWindowController : NSResponder
- (instancetype)initWithWindow:(nullable NSWindow *)window;
- (instancetype)initWithWindowNibName:(NSString *)windowNibName;
- (instancetype)initWithWindowNibName:(NSString *)windowNibName owner:(id)owner;
@property (nullable, strong) NSWindow *window;
@property (readonly, getter=isWindowLoaded) BOOL windowLoaded;
- (void)loadWindow;
- (void)windowWillLoad;
- (void)windowDidLoad;
- (void)showWindow:(nullable id)sender;
- (void)close;
@property (nullable, readonly, copy) NSString *windowNibName;
@property (readonly, weak) id owner;
@property (nullable, assign) id document;
/* Given to the window (setFrameAutosaveName:) now or when it is set. */
@property (copy) NSString *windowFrameAutosaveName;
- (NSString *)windowTitleForDocumentDisplayName:(NSString *)displayName;
- (void)synchronizeWindowTitleWithDocumentName;
- (void)setDocumentEdited:(BOOL)dirtyFlag;
@property BOOL shouldCloseDocument;
@property (nullable, strong) NSViewController *contentViewController;
@end

@interface NSWindow (NSWindowController)
@property (nullable, weak) NSWindowController *windowController;
@end

#endif
