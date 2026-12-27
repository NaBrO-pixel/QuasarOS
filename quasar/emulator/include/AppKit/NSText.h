/* Quasar SDK: NSText (docs/FRAMEWORKS.md §7h). Written for Quasar from
 * Apple's public documentation; not an Apple header. Not provided: the
 * field editor, rulers, the font panel, RTF input and output. */
#ifndef QUASAR_NSTEXT_H
#define QUASAR_NSTEXT_H

#include <AppKit/NSView.h>
#include <AppKit/NSParagraphStyle.h>

@class NSText, NSFont, NSColor;

@protocol NSTextDelegate <NSObject>
@optional
- (BOOL)textShouldBeginEditing:(NSText *)textObject;
- (BOOL)textShouldEndEditing:(NSText *)textObject;
- (void)textDidBeginEditing:(NSNotification *)notification;
- (void)textDidEndEditing:(NSNotification *)notification;
- (void)textDidChange:(NSNotification *)notification;
@end

@interface NSText : NSView
@property (copy) NSString *string;
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string;
@property NSRange selectedRange;
@property (strong) NSFont *font;
- (void)setFont:(NSFont *)font range:(NSRange)range;
@property (copy) NSColor *textColor;
- (void)setTextColor:(NSColor *)color range:(NSRange)range;
@property NSTextAlignment alignment;
@property (getter=isEditable) BOOL editable;
@property (getter=isSelectable) BOOL selectable;
@property (getter=isRichText) BOOL richText;
@property BOOL drawsBackground;
@property (copy) NSColor *backgroundColor;
@property (weak) id<NSTextDelegate> delegate;
@property (getter=isHorizontallyResizable) BOOL horizontallyResizable;
@property (getter=isVerticallyResizable) BOOL verticallyResizable;
@property NSSize minSize;
@property NSSize maxSize;
- (void)sizeToFit;
- (void)scrollRangeToVisible:(NSRange)range;
- (void)selectAll:(id)sender;
- (void)copy:(id)sender;
- (void)cut:(id)sender;
- (void)paste:(id)sender;
- (void)delete:(id)sender;
@end

extern NSNotificationName const NSTextDidBeginEditingNotification;
extern NSNotificationName const NSTextDidEndEditingNotification;
extern NSNotificationName const NSTextDidChangeNotification;

#endif
