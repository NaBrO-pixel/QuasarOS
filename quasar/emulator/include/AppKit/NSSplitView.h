/* Quasar SDK: NSSplitView (docs/FRAMEWORKS.md §7g). Written for Quasar
 * from Apple's public documentation; not an Apple header. Holding
 * priorities, arrangesAllSubviews, autosaving and divider double-clicks
 * are not provided. */
#ifndef QUASAR_NSSPLITVIEW_H
#define QUASAR_NSSPLITVIEW_H

#include <AppKit/NSView.h>

@class NSSplitView, NSColor;

typedef NS_ENUM(NSInteger, NSSplitViewDividerStyle) {
    NSSplitViewDividerStyleThick = 1,
    NSSplitViewDividerStyleThin = 2,
    NSSplitViewDividerStylePaneSplitter = 3
};

@protocol NSSplitViewDelegate <NSObject>
@optional
- (BOOL)splitView:(NSSplitView *)splitView canCollapseSubview:(NSView *)subview;
- (CGFloat)splitView:(NSSplitView *)splitView constrainMinCoordinate:(CGFloat)proposedMinimumPosition ofSubviewAt:(NSInteger)dividerIndex;
- (CGFloat)splitView:(NSSplitView *)splitView constrainMaxCoordinate:(CGFloat)proposedMaximumPosition ofSubviewAt:(NSInteger)dividerIndex;
- (CGFloat)splitView:(NSSplitView *)splitView constrainSplitPosition:(CGFloat)proposedPosition ofSubviewAt:(NSInteger)dividerIndex;
- (void)splitView:(NSSplitView *)splitView resizeSubviewsWithOldSize:(NSSize)oldSize;
- (BOOL)splitView:(NSSplitView *)splitView shouldAdjustSizeOfSubview:(NSView *)view;
- (void)splitViewWillResizeSubviews:(NSNotification *)notification;
- (void)splitViewDidResizeSubviews:(NSNotification *)notification;
@end

@interface NSSplitView : NSView
@property (getter=isVertical) BOOL vertical;
@property NSSplitViewDividerStyle dividerStyle;
@property (readonly) CGFloat dividerThickness;
@property (readonly, copy) NSColor *dividerColor;
@property (weak) id<NSSplitViewDelegate> delegate;
- (void)adjustSubviews;
- (CGFloat)minPossiblePositionOfDividerAtIndex:(NSInteger)dividerIndex;
- (CGFloat)maxPossiblePositionOfDividerAtIndex:(NSInteger)dividerIndex;
- (void)setPosition:(CGFloat)position ofDividerAtIndex:(NSInteger)dividerIndex;
- (BOOL)isSubviewCollapsed:(NSView *)subview;
- (void)drawDividerInRect:(NSRect)rect;
@end

extern NSNotificationName const NSSplitViewWillResizeSubviewsNotification;
extern NSNotificationName const NSSplitViewDidResizeSubviewsNotification;

#endif
