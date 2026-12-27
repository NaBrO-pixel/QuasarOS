/* Quasar SDK: NSOutlineView (docs/FRAMEWORKS.md §7f). Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSOUTLINEVIEW_H
#define QUASAR_NSOUTLINEVIEW_H

#include <AppKit/NSTableView.h>

@protocol NSOutlineViewDataSource, NSOutlineViewDelegate;

@interface NSOutlineView : NSTableView
@property (weak) id<NSOutlineViewDataSource> dataSource;
@property (weak) id<NSOutlineViewDelegate> delegate;
@property (strong) NSTableColumn *outlineTableColumn;
@property CGFloat indentationPerLevel;
- (void)reloadItem:(id)item;
- (void)reloadItem:(id)item reloadChildren:(BOOL)reloadChildren;
- (id)itemAtRow:(NSInteger)row;
- (NSInteger)rowForItem:(id)item;
- (NSInteger)levelForRow:(NSInteger)row;
- (NSInteger)levelForItem:(id)item;
- (id)parentForItem:(id)item;
- (BOOL)isItemExpanded:(id)item;
- (BOOL)isExpandable:(id)item;
- (void)expandItem:(id)item;
- (void)expandItem:(id)item expandChildren:(BOOL)expandChildren;
- (void)collapseItem:(id)item;
- (void)collapseItem:(id)item collapseChildren:(BOOL)collapseChildren;
@end

@protocol NSOutlineViewDataSource <NSObject>
@optional
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item;
- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item;
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item;
- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)tableColumn byItem:(id)item;
@end

@protocol NSOutlineViewDelegate <NSObject>
@optional
- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)tableColumn item:(id)item;
- (NSTableRowView *)outlineView:(NSOutlineView *)outlineView rowViewForItem:(id)item;
- (CGFloat)outlineView:(NSOutlineView *)outlineView heightOfRowByItem:(id)item;
- (BOOL)outlineView:(NSOutlineView *)outlineView shouldExpandItem:(id)item;
- (BOOL)outlineView:(NSOutlineView *)outlineView shouldCollapseItem:(id)item;
- (BOOL)outlineView:(NSOutlineView *)outlineView shouldSelectItem:(id)item;
- (BOOL)selectionShouldChangeInOutlineView:(NSOutlineView *)outlineView;
- (void)outlineViewSelectionDidChange:(NSNotification *)notification;
- (void)outlineViewItemWillExpand:(NSNotification *)notification;
- (void)outlineViewItemDidExpand:(NSNotification *)notification;
- (void)outlineViewItemWillCollapse:(NSNotification *)notification;
- (void)outlineViewItemDidCollapse:(NSNotification *)notification;
- (void)outlineView:(NSOutlineView *)outlineView mouseDownInHeaderOfTableColumn:(NSTableColumn *)tableColumn;
- (void)outlineView:(NSOutlineView *)outlineView didClickTableColumn:(NSTableColumn *)tableColumn;
@end

extern NSNotificationName const NSOutlineViewSelectionDidChangeNotification;
extern NSNotificationName const NSOutlineViewItemWillExpandNotification;
extern NSNotificationName const NSOutlineViewItemDidExpandNotification;
extern NSNotificationName const NSOutlineViewItemWillCollapseNotification;
extern NSNotificationName const NSOutlineViewItemDidCollapseNotification;

#endif
