/* Quasar SDK: NSScrollView (docs/FRAMEWORKS.md §7f). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSSCROLLVIEW_H
#define QUASAR_NSSCROLLVIEW_H

#include <AppKit/NSClipView.h>
#include <AppKit/NSScroller.h>

typedef NS_ENUM(NSUInteger, NSBorderType) {
    NSNoBorder = 0,
    NSLineBorder = 1,
    NSBezelBorder = 2,
    NSGrooveBorder = 3
};

@interface NSScrollView : NSView
+ (NSSize)contentSizeForFrameSize:(NSSize)fSize horizontalScrollerClass:(Class)horizontalScrollerClass verticalScrollerClass:(Class)verticalScrollerClass borderType:(NSBorderType)type controlSize:(NSControlSize)controlSize scrollerStyle:(NSScrollerStyle)scrollerStyle;
+ (NSSize)frameSizeForContentSize:(NSSize)cSize horizontalScrollerClass:(Class)horizontalScrollerClass verticalScrollerClass:(Class)verticalScrollerClass borderType:(NSBorderType)type controlSize:(NSControlSize)controlSize scrollerStyle:(NSScrollerStyle)scrollerStyle;
@property (strong) NSClipView *contentView;
@property (strong) NSView *documentView;
@property BOOL hasVerticalScroller;
@property BOOL hasHorizontalScroller;
@property (strong) NSScroller *verticalScroller;
@property (strong) NSScroller *horizontalScroller;
@property BOOL autohidesScrollers;
@property NSBorderType borderType;
@property NSScrollerStyle scrollerStyle;
@property CGFloat lineScroll;
@property CGFloat verticalLineScroll;
@property CGFloat pageScroll;
@property CGFloat verticalPageScroll;
@property BOOL drawsBackground;
@property (copy) NSColor *backgroundColor;
@property (readonly) NSSize contentSize;
@property (readonly) NSRect documentVisibleRect;
- (void)tile;
- (void)reflectScrolledClipView:(NSClipView *)cView;
@end

#endif
