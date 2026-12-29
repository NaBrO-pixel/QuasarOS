/* Quasar SDK: NSSearchField (docs/FRAMEWORKS.md §7e, APPKIT.md A12c): a
 * text field with search and cancel buttons that sends its action as the
 * user searches (incrementally after a pause of 0.25 seconds, at each
 * change with sendsSearchStringImmediately, or only on Return and the
 * buttons with sendsWholeSearchString). Written for Quasar from Apple's
 * public documentation; not an Apple header. */
#ifndef QUASAR_NSSEARCHFIELD_H
#define QUASAR_NSSEARCHFIELD_H

#include <AppKit/NSTextField.h>
#include <AppKit/NSSearchFieldCell.h>

@class NSSearchField;
@protocol NSSearchFieldDelegate <NSTextFieldDelegate>
@optional
- (void)searchFieldDidStartSearching:(NSSearchField *)sender;
- (void)searchFieldDidEndSearching:(NSSearchField *)sender;
@end

@interface NSSearchField : NSTextField
@property (weak) id<NSSearchFieldDelegate> delegate;
@property (readonly) NSRect searchTextBounds;
@property (readonly) NSRect searchButtonBounds;
@property (readonly) NSRect cancelButtonBounds;
@property NSInteger maximumRecents;
@property (copy) NSArray *recentSearches;
@property (copy) NSString *recentsAutosaveName;
@property BOOL sendsWholeSearchString;
@property BOOL sendsSearchStringImmediately;
@end

#endif
