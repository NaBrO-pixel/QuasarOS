/* Quasar SDK: NSTableHeaderView (docs/FRAMEWORKS.md §7f). Written for
 * Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSTABLEHEADERVIEW_H
#define QUASAR_NSTABLEHEADERVIEW_H

#include <AppKit/NSView.h>

@class NSTableView;

@interface NSTableHeaderView : NSView
@property (weak) NSTableView *tableView;
- (NSInteger)columnAtPoint:(NSPoint)point;
- (NSRect)headerRectOfColumn:(NSInteger)column;
@end

#endif
