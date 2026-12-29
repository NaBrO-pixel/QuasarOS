/* Quasar SDK: NSSearchFieldCell (docs/FRAMEWORKS.md §7e, APPKIT.md A12c).
 * The search and cancel buttons are NSButtonCells aimed at the cell
 * (actions _searchFieldSearch: and _searchFieldCancel:); recent searches
 * are kept (maximumRecents 255 by default, Quasar's choice) and, with an
 * autosave name, saved in the standard user defaults. The search menu
 * template is not provided. Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSSEARCHFIELDCELL_H
#define QUASAR_NSSEARCHFIELDCELL_H

#include <AppKit/NSTextFieldCell.h>
#include <AppKit/NSButtonCell.h>

@interface NSSearchFieldCell : NSTextFieldCell
@property (strong) NSButtonCell *searchButtonCell;
@property (strong) NSButtonCell *cancelButtonCell;
- (void)resetSearchButtonCell;
- (void)resetCancelButtonCell;
- (NSRect)searchTextRectForBounds:(NSRect)rect;
- (NSRect)searchButtonRectForBounds:(NSRect)rect;
- (NSRect)cancelButtonRectForBounds:(NSRect)rect;
@property NSInteger maximumRecents;
/* Strings, most recent first; raises NSInvalidArgumentException for
 * anything else. */
@property (copy) NSArray *recentSearches;
@property (copy) NSString *recentsAutosaveName;
@property BOOL sendsWholeSearchString;
@property BOOL sendsSearchStringImmediately;
@end

#endif
