/* Quasar SDK: NSTableRowView (docs/FRAMEWORKS.md §7f). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSTABLEROWVIEW_H
#define QUASAR_NSTABLEROWVIEW_H

#include <AppKit/NSView.h>

@class NSColor;

typedef NS_ENUM(NSInteger, NSTableViewSelectionHighlightStyle) {
    NSTableViewSelectionHighlightStyleNone = -1,
    NSTableViewSelectionHighlightStyleRegular = 0
};

@interface NSTableRowView : NSView
@property (getter=isSelected) BOOL selected;
@property (getter=isEmphasized) BOOL emphasized;
@property (copy) NSColor *backgroundColor;
@property NSTableViewSelectionHighlightStyle selectionHighlightStyle;
- (void)drawBackgroundInRect:(NSRect)dirtyRect;
- (void)drawSelectionInRect:(NSRect)dirtyRect;
@end

#endif
