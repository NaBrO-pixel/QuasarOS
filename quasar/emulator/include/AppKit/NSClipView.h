/* Quasar SDK: NSClipView (docs/FRAMEWORKS.md §7f). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSCLIPVIEW_H
#define QUASAR_NSCLIPVIEW_H

#include <AppKit/NSView.h>

@class NSColor;

@interface NSClipView : NSView
@property (strong) NSView *documentView;
@property (readonly) NSRect documentRect;
@property (readonly) NSRect documentVisibleRect;
- (NSRect)constrainBoundsRect:(NSRect)proposedBounds;
- (void)scrollToPoint:(NSPoint)newOrigin;
@property BOOL drawsBackground;
@property (copy) NSColor *backgroundColor;
@property BOOL copiesOnScroll;
@end

#endif
