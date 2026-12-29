/* Quasar SDK: NSTableView, view-based (docs/FRAMEWORKS.md §7f). Written
 * for Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSTABLEVIEW_H
#define QUASAR_NSTABLEVIEW_H

#include <AppKit/NSControl.h>
#include <AppKit/NSNib.h>
#include <AppKit/NSTableColumn.h>
#include <AppKit/NSTableCellView.h>
#include <AppKit/NSTableRowView.h>
#include <AppKit/NSTableHeaderView.h>

@protocol NSTableViewDataSource, NSTableViewDelegate;

typedef NS_OPTIONS(NSUInteger, NSTableViewGridLineStyle) {
    NSTableViewGridNone = 0,
    NSTableViewSolidVerticalGridLineMask = 1 << 0,
    NSTableViewSolidHorizontalGridLineMask = 1 << 1
};

typedef NS_ENUM(NSInteger, NSTableViewStyle) {
    NSTableViewStyleAutomatic = 0,
    NSTableViewStyleFullWidth = 1,
    NSTableViewStyleInset = 2,
    NSTableViewStyleSourceList = 3,
    NSTableViewStylePlain = 4
};

@interface NSTableView : NSControl
@property (weak) id<NSTableViewDataSource> dataSource;
@property (weak) id<NSTableViewDelegate> delegate;
- (void)reloadData;
- (void)noteNumberOfRowsChanged;
- (void)reloadDataForRowIndexes:(NSIndexSet *)rowIndexes columnIndexes:(NSIndexSet *)columnIndexes;
- (void)noteHeightOfRowsWithIndexesChanged:(NSIndexSet *)indexSet;
@property (readonly) NSInteger numberOfRows;
@property (readonly) NSInteger numberOfColumns;
@property (readonly, copy) NSArray *tableColumns;
- (void)addTableColumn:(NSTableColumn *)tableColumn;
- (void)removeTableColumn:(NSTableColumn *)tableColumn;
- (void)moveColumn:(NSInteger)oldIndex toColumn:(NSInteger)newIndex;
- (NSInteger)columnWithIdentifier:(NSUserInterfaceItemIdentifier)identifier;
- (NSTableColumn *)tableColumnWithIdentifier:(NSUserInterfaceItemIdentifier)identifier;
@property CGFloat rowHeight;
@property NSSize intercellSpacing;
@property NSTableViewGridLineStyle gridStyleMask;
@property BOOL usesAlternatingRowBackgroundColors;
@property BOOL allowsMultipleSelection;
@property BOOL allowsEmptySelection;
@property BOOL allowsColumnSelection;
@property NSTableViewSelectionHighlightStyle selectionHighlightStyle;
/* Kept; Quasar draws rows full width in every style. effectiveStyle
 * resolves automatic to full width. */
@property NSTableViewStyle style;
@property (readonly) NSTableViewStyle effectiveStyle;
@property (copy) NSColor *backgroundColor;
@property (strong) NSTableHeaderView *headerView;
@property SEL doubleAction;
@property (copy) NSArray *sortDescriptors;
@property (readonly) NSInteger clickedRow;
@property (readonly) NSInteger clickedColumn;
- (NSRect)rectOfRow:(NSInteger)row;
- (NSRect)rectOfColumn:(NSInteger)column;
- (NSRect)frameOfCellAtColumn:(NSInteger)column row:(NSInteger)row;
- (NSInteger)rowAtPoint:(NSPoint)point;
- (NSInteger)columnAtPoint:(NSPoint)point;
- (NSRange)rowsInRect:(NSRect)rect;
- (__kindof NSView *)makeViewWithIdentifier:(NSUserInterfaceItemIdentifier)identifier owner:(id)owner;
- (void)registerNib:(NSNib *)nib forIdentifier:(NSUserInterfaceItemIdentifier)identifier;
@property (readonly, copy) NSDictionary *registeredNibsByIdentifier;
- (__kindof NSTableRowView *)rowViewAtRow:(NSInteger)row makeIfNecessary:(BOOL)makeIfNecessary;
- (__kindof NSView *)viewAtColumn:(NSInteger)column row:(NSInteger)row makeIfNecessary:(BOOL)makeIfNecessary;
- (NSInteger)rowForView:(NSView *)view;
- (NSInteger)columnForView:(NSView *)view;
- (void)enumerateAvailableRowViewsUsingBlock:(void (^)(__kindof NSTableRowView *rowView, NSInteger row))handler;
- (void)selectRowIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend;
@property (readonly, copy) NSIndexSet *selectedRowIndexes;
@property (readonly) NSInteger selectedRow;
@property (readonly) NSInteger numberOfSelectedRows;
- (BOOL)isRowSelected:(NSInteger)row;
- (void)deselectRow:(NSInteger)row;
- (void)deselectAll:(id)sender;
- (void)selectAll:(id)sender;
- (void)scrollRowToVisible:(NSInteger)row;
- (void)scrollColumnToVisible:(NSInteger)column;
- (void)tile;
@end

@protocol NSTableViewDataSource <NSObject>
@optional
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView;
- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row;
- (void)tableView:(NSTableView *)tableView sortDescriptorsDidChange:(NSArray *)oldDescriptors;
@end

@protocol NSTableViewDelegate <NSObject>
@optional
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row;
- (NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row;
- (void)tableView:(NSTableView *)tableView didAddRowView:(NSTableRowView *)rowView forRow:(NSInteger)row;
- (void)tableView:(NSTableView *)tableView didRemoveRowView:(NSTableRowView *)rowView forRow:(NSInteger)row;
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row;
- (BOOL)selectionShouldChangeInTableView:(NSTableView *)tableView;
- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row;
- (void)tableViewSelectionDidChange:(NSNotification *)notification;
- (void)tableView:(NSTableView *)tableView mouseDownInHeaderOfTableColumn:(NSTableColumn *)tableColumn;
- (void)tableView:(NSTableView *)tableView didClickTableColumn:(NSTableColumn *)tableColumn;
@end

extern NSNotificationName const NSTableViewSelectionDidChangeNotification;

#endif
