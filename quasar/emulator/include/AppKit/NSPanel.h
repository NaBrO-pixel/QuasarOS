/* Quasar SDK: NSPanel (docs/FRAMEWORKS.md §7i): a window that cannot
 * become main; floatingPanel puts it at NSFloatingWindowLevel;
 * worksWhenModal lets it take input while a modal loop runs;
 * becomesKeyOnlyIfNeeded lets a click reach it without making it key
 * unless the view clicked needsPanelToBecomeKey.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSPANEL_H
#define QUASAR_NSPANEL_H

#include <AppKit/NSWindow.h>

@interface NSPanel : NSWindow
@property (getter=isFloatingPanel) BOOL floatingPanel;
@property BOOL becomesKeyOnlyIfNeeded;
@property BOOL worksWhenModal;
@end

#endif
