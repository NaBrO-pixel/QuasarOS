/* Quasar SDK: NSTextStorage (docs/FRAMEWORKS.md §7h). Written for Quasar
 * from Apple's public documentation; not an Apple header. Changes are
 * recorded and processed (delegate, notifications, layout managers) at
 * once or at the outermost endEditing. */
#ifndef QUASAR_NSTEXTSTORAGE_H
#define QUASAR_NSTEXTSTORAGE_H

#include <Foundation/Foundation.h>

@class NSTextStorage, NSLayoutManager, NSFont, NSColor;

typedef NS_OPTIONS(NSUInteger, NSTextStorageEditActions) {
    NSTextStorageEditedAttributes = (1 << 0),
    NSTextStorageEditedCharacters = (1 << 1)
};

@protocol NSTextStorageDelegate <NSObject>
@optional
- (void)textStorage:(NSTextStorage *)textStorage willProcessEditing:(NSTextStorageEditActions)editedMask range:(NSRange)editedRange changeInLength:(NSInteger)delta;
- (void)textStorage:(NSTextStorage *)textStorage didProcessEditing:(NSTextStorageEditActions)editedMask range:(NSRange)editedRange changeInLength:(NSInteger)delta;
@end

@interface NSTextStorage : NSMutableAttributedString
@property (readonly, copy) NSArray *layoutManagers;
- (void)addLayoutManager:(NSLayoutManager *)layoutManager;
- (void)removeLayoutManager:(NSLayoutManager *)layoutManager;
@property (readonly) NSTextStorageEditActions editedMask;
@property (readonly) NSRange editedRange;
@property (readonly) NSInteger changeInLength;
@property (weak) id<NSTextStorageDelegate> delegate;
- (void)edited:(NSTextStorageEditActions)editedMask range:(NSRange)editedRange changeInLength:(NSInteger)delta;
- (void)processEditing;
/* The first character's font and colour (nil when empty); setting one
 * sets it over the whole text and nil removes it (Quasar's choice: Apple
 * says only "the font for the text storage" and "the color for the
 * text"). */
@property (strong) NSFont *font;
@property (strong) NSColor *foregroundColor;
@end

extern NSNotificationName const NSTextStorageWillProcessEditingNotification;
extern NSNotificationName const NSTextStorageDidProcessEditingNotification;

#endif
