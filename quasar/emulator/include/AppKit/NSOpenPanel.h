/* Quasar SDK: NSOpenPanel (docs/FRAMEWORKS.md §7i).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSOPENPANEL_H
#define QUASAR_NSOPENPANEL_H

#include <AppKit/NSSavePanel.h>

@interface NSOpenPanel : NSSavePanel
+ (NSOpenPanel *)openPanel;
@property (readonly, copy) NSArray *URLs;
@property BOOL canChooseFiles;
@property BOOL canChooseDirectories;
@property BOOL allowsMultipleSelection;
@end

#endif
