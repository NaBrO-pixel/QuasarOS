/* Quasar SDK: NSMatrix (docs/FRAMEWORKS.md §7e, APPKIT.md A12d): a
 * control holding a grid of cells, in radio, highlight, list or track
 * mode. Written for Quasar from Apple's public documentation; not an
 * Apple header. */
#ifndef QUASAR_NSMATRIX_H
#define QUASAR_NSMATRIX_H

#include <AppKit/NSControl.h>
#include <AppKit/NSColor.h>

typedef NS_ENUM(NSUInteger, NSMatrixMode) {
    NSRadioModeMatrix = 0,
    NSHighlightModeMatrix = 1,
    NSListModeMatrix = 2,
    NSTrackModeMatrix = 3,
};

@interface NSMatrix : NSControl
- (instancetype)initWithFrame:(NSRect)frameRect;
- (instancetype)initWithFrame:(NSRect)frameRect mode:(NSMatrixMode)mode cellClass:(Class)factoryId
                 numberOfRows:(NSInteger)rowsHigh numberOfColumns:(NSInteger)colsWide;
- (instancetype)initWithFrame:(NSRect)frameRect mode:(NSMatrixMode)mode prototype:(NSCell *)cell
                 numberOfRows:(NSInteger)rowsHigh numberOfColumns:(NSInteger)colsWide;
@property NSMatrixMode mode;
@property (assign) Class cellClass;
@property (strong) NSCell *prototype;
- (NSCell *)makeCellAtRow:(NSInteger)row column:(NSInteger)col;
@property (readonly) NSInteger numberOfRows;
@property (readonly) NSInteger numberOfColumns;
- (void)getNumberOfRows:(NSInteger *)rowCount columns:(NSInteger *)colCount;
@property (readonly, copy) NSArray *cells;
- (NSCell *)cellAtRow:(NSInteger)row column:(NSInteger)col;
- (NSCell *)cellWithTag:(NSInteger)tag;
- (BOOL)getRow:(NSInteger *)row column:(NSInteger *)col ofCell:(NSCell *)cell;
- (BOOL)getRow:(NSInteger *)row column:(NSInteger *)col forPoint:(NSPoint)point;
- (NSRect)cellFrameAtRow:(NSInteger)row column:(NSInteger)col;
- (void)addRow;
- (void)addRowWithCells:(NSArray *)newCells;
- (void)insertRow:(NSInteger)row;
- (void)insertRow:(NSInteger)row withCells:(NSArray *)newCells;
- (void)removeRow:(NSInteger)row;
- (void)addColumn;
- (void)addColumnWithCells:(NSArray *)newCells;
- (void)insertColumn:(NSInteger)column;
- (void)insertColumn:(NSInteger)column withCells:(NSArray *)newCells;
- (void)removeColumn:(NSInteger)col;
- (void)renewRows:(NSInteger)newRows columns:(NSInteger)newCols;
- (void)putCell:(NSCell *)newCell atRow:(NSInteger)row column:(NSInteger)col;
@property NSSize cellSize;
@property NSSize intercellSpacing;
@property BOOL autosizesCells;
- (void)sizeToCells;
@property BOOL allowsEmptySelection;
@property (getter=isSelectionByRect) BOOL selectionByRect;
@property BOOL tabKeyTraversesCells;
@property BOOL drawsBackground;
@property (copy) NSColor *backgroundColor;
@property BOOL drawsCellBackground;
@property (copy) NSColor *cellBackgroundColor;
@property (readonly, strong) NSCell *selectedCell;
@property (readonly, copy) NSArray *selectedCells;
@property (readonly) NSInteger selectedRow;
@property (readonly) NSInteger selectedColumn;
- (void)selectCellAtRow:(NSInteger)row column:(NSInteger)col;
- (BOOL)selectCellWithTag:(NSInteger)tag;
- (void)selectAll:(id)sender;
- (void)deselectAllCells;
- (void)deselectSelectedCell;
- (void)setState:(NSInteger)value atRow:(NSInteger)row column:(NSInteger)col;
- (void)highlightCell:(BOOL)flag atRow:(NSInteger)row column:(NSInteger)col;
@property (strong) NSCell *keyCell;
@property SEL doubleAction;
- (BOOL)sendAction;
- (void)sendDoubleAction;
@end

#endif
