/* Quasar SDK: NSTextView (docs/FRAMEWORKS.md §7h). Written for Quasar from
 * Apple's public documentation; not an Apple header. TextKit 1 only (no
 * NSTextLayoutManager); not provided: the field editor, spelling, smart
 * insertion, completion, marked text, rich pasteboard types, drag and
 * drop, find, rulers, multiple selections. */
#ifndef QUASAR_NSTEXTVIEW_H
#define QUASAR_NSTEXTVIEW_H

#include <AppKit/NSText.h>
#include <AppKit/NSTextContainer.h>
#include <AppKit/NSLayoutManager.h>
#include <AppKit/NSTextStorage.h>

@class NSTextView, NSScrollView;

@protocol NSTextViewDelegate <NSTextDelegate>
@optional
- (BOOL)textView:(NSTextView *)textView shouldChangeTextInRange:(NSRange)affectedCharRange replacementString:(NSString *)replacementString;
- (void)textViewDidChangeSelection:(NSNotification *)notification;
- (BOOL)textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector;
@end

@interface NSTextView : NSText
+ (NSScrollView *)scrollableTextView;
- (instancetype)initWithFrame:(NSRect)frameRect textContainer:(NSTextContainer *)container;
@property (assign) NSTextContainer *textContainer;
@property (readonly, assign) NSLayoutManager *layoutManager;
@property (readonly, assign) NSTextStorage *textStorage;
@property NSSize textContainerInset;
@property (readonly) NSPoint textContainerOrigin;
@property (copy) NSColor *insertionPointColor;
@property BOOL allowsUndo;
@property (copy) NSDictionary *typingAttributes;
- (BOOL)shouldChangeTextInRange:(NSRange)affectedCharRange replacementString:(NSString *)replacementString;
- (void)didChangeText;
- (NSUInteger)characterIndexForInsertionAtPoint:(NSPoint)point;
- (void)insertText:(id)string;
- (void)selectParagraph:(id)sender;
- (void)selectWord:(id)sender;
- (void)selectLine:(id)sender;
@property (weak) id<NSTextViewDelegate> delegate;
@end

extern NSNotificationName const NSTextViewDidChangeSelectionNotification;

#endif
