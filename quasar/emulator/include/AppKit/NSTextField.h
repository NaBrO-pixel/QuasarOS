/* Quasar SDK: NSTextField, NSSecureTextField (docs/FRAMEWORKS.md §7e):
 * labels and one-line editable fields with Quasar's own field editor (no
 * NSText object: currentEditor is not provided). Written for Quasar from
 * Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSTEXTFIELD_H
#define QUASAR_NSTEXTFIELD_H

#include <AppKit/NSControl.h>
#include <AppKit/NSTextFieldCell.h>

@protocol NSTextFieldDelegate <NSControlTextEditingDelegate>
@end

@interface NSTextField : NSControl
+ (instancetype)labelWithString:(NSString *)stringValue;
+ (instancetype)textFieldWithString:(NSString *)stringValue;
@property (weak) id<NSTextFieldDelegate> delegate;
@property (copy) NSString *placeholderString;
@property (copy) NSColor *textColor;
@property (copy) NSColor *backgroundColor;
@property BOOL drawsBackground;
@property NSTextFieldBezelStyle bezelStyle;
@property (getter=isBezeled) BOOL bezeled;
@property (getter=isBordered) BOOL bordered;
@property (getter=isEditable) BOOL editable;
@property (getter=isSelectable) BOOL selectable;
- (void)validateEditing;
- (void)selectAll:(id)sender;
- (void)copy:(id)sender;
- (void)cut:(id)sender;
- (void)paste:(id)sender;
- (void)delete:(id)sender;
@end

@interface NSSecureTextField : NSTextField
@end

#endif
