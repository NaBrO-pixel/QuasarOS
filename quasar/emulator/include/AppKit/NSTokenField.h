/* Quasar SDK: NSTokenField (docs/FRAMEWORKS.md §7e, APPKIT.md A12d): a
 * text field whose value is an array of represented objects, shown as
 * tokens; typed text is tokenized at the tokenizing characters (by
 * default the comma), on Return and when the editing ends. Written for
 * Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSTOKENFIELD_H
#define QUASAR_NSTOKENFIELD_H

#include <AppKit/NSTextField.h>
#include <AppKit/NSTokenFieldCell.h>

@class NSTokenField;
@protocol NSTokenFieldDelegate <NSTextFieldDelegate>
@optional
- (id)tokenField:(NSTokenField *)tokenField representedObjectForEditingString:(NSString *)editingString;
- (NSString *)tokenField:(NSTokenField *)tokenField displayStringForRepresentedObject:(id)representedObject;
- (NSArray *)tokenField:(NSTokenField *)tokenField shouldAddObjects:(NSArray *)tokens atIndex:(NSUInteger)index;
- (NSTokenStyle)tokenField:(NSTokenField *)tokenField styleForRepresentedObject:(id)representedObject;
@end

@interface NSTokenField : NSTextField
@property (weak) id<NSTokenFieldDelegate> delegate;
@property NSTokenStyle tokenStyle;
@property NSTimeInterval completionDelay;
@property (class, readonly) NSTimeInterval defaultCompletionDelay;
@property (copy) NSCharacterSet *tokenizingCharacterSet;
@property (class, readonly, copy) NSCharacterSet *defaultTokenizingCharacterSet;
@end

#endif
