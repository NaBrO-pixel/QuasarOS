/* Quasar SDK: NSSavePanel (docs/FRAMEWORKS.md §7i): answered by the
 * window system's file dialog (GTK's), or by the AD-10 script ("choose
 * PATH" or "cancel") with the offscreen backend. One panel waits at a
 * time.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSSAVEPANEL_H
#define QUASAR_NSSAVEPANEL_H

#include <AppKit/NSPanel.h>

@class NSURL;

@interface NSSavePanel : NSPanel
+ (NSSavePanel *)savePanel;
@property (readonly, copy) NSURL *URL;
@property (copy) NSURL *directoryURL;
@property (copy) NSString *nameFieldStringValue;
@property (copy) NSString *prompt;
@property (copy) NSString *message;
/* Extensions without the dot; a chosen name without one of them gets
 * the first appended. */
@property (copy) NSArray *allowedFileTypes;
@property BOOL canCreateDirectories;
@property BOOL showsHiddenFiles;
- (NSModalResponse)runModal;
- (void)beginSheetModalForWindow:(NSWindow *)window completionHandler:(void (^)(NSModalResponse result))handler;
- (void)beginWithCompletionHandler:(void (^)(NSModalResponse result))handler;
@end

#endif
