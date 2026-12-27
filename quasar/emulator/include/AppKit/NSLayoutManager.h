/* Quasar SDK: NSLayoutManager (docs/FRAMEWORKS.md §7h). Written for Quasar
 * from Apple's public documentation; not an Apple header. One glyph per
 * UTF-16 code unit (glyph and character indices are the same); the text
 * is laid out in the first text container; no temporary attributes,
 * glyph generation, hyphenation or attachments. */
#ifndef QUASAR_NSLAYOUTMANAGER_H
#define QUASAR_NSLAYOUTMANAGER_H

#include <Foundation/Foundation.h>
#include <AppKit/NSTextStorage.h>

@class NSLayoutManager, NSTextContainer, NSTextView, NSFont;

@protocol NSLayoutManagerDelegate <NSObject>
@optional
- (void)layoutManager:(NSLayoutManager *)layoutManager didCompleteLayoutForTextContainer:(NSTextContainer *)textContainer atEnd:(BOOL)layoutFinishedFlag;
@end

@interface NSLayoutManager : NSObject
@property (assign) NSTextStorage *textStorage;
- (void)replaceTextStorage:(NSTextStorage *)newTextStorage;
@property (readonly) NSArray *textContainers;
- (void)addTextContainer:(NSTextContainer *)container;
- (void)insertTextContainer:(NSTextContainer *)container atIndex:(NSUInteger)index;
- (void)removeTextContainerAtIndex:(NSUInteger)index;
@property (weak) id<NSLayoutManagerDelegate> delegate;
@property BOOL allowsNonContiguousLayout;
@property (readonly) BOOL hasNonContiguousLayout;
@property (readonly, assign) NSTextView *firstTextView;
- (CGFloat)defaultLineHeightForFont:(NSFont *)font;
- (void)processEditingForTextStorage:(NSTextStorage *)textStorage edited:(NSTextStorageEditActions)editMask range:(NSRange)newCharRange changeInLength:(NSInteger)delta invalidatedRange:(NSRange)invalidatedCharRange;
@property (readonly) NSUInteger numberOfGlyphs;
- (void)ensureLayoutForTextContainer:(NSTextContainer *)container;
- (void)ensureLayoutForCharacterRange:(NSRange)charRange;
- (void)ensureLayoutForGlyphRange:(NSRange)glyphRange;
- (NSRange)glyphRangeForTextContainer:(NSTextContainer *)container;
- (NSRect)usedRectForTextContainer:(NSTextContainer *)container;
@property (readonly) NSRect extraLineFragmentRect;
@property (readonly) NSRect extraLineFragmentUsedRect;
@property (readonly) NSTextContainer *extraLineFragmentTextContainer;
- (NSRect)lineFragmentRectForGlyphAtIndex:(NSUInteger)glyphIndex effectiveRange:(NSRangePointer)effectiveGlyphRange;
- (NSRect)lineFragmentUsedRectForGlyphAtIndex:(NSUInteger)glyphIndex effectiveRange:(NSRangePointer)effectiveGlyphRange;
- (NSTextContainer *)textContainerForGlyphAtIndex:(NSUInteger)glyphIndex effectiveRange:(NSRangePointer)effectiveGlyphRange;
- (NSPoint)locationForGlyphAtIndex:(NSUInteger)glyphIndex;
- (NSRect)boundingRectForGlyphRange:(NSRange)glyphRange inTextContainer:(NSTextContainer *)container;
- (NSUInteger)glyphIndexForPoint:(NSPoint)point inTextContainer:(NSTextContainer *)container;
- (NSUInteger)glyphIndexForPoint:(NSPoint)point inTextContainer:(NSTextContainer *)container fractionOfDistanceThroughGlyph:(CGFloat *)partialFraction;
- (NSUInteger)characterIndexForPoint:(NSPoint)point inTextContainer:(NSTextContainer *)container fractionOfDistanceBetweenInsertionPoints:(CGFloat *)partialFraction;
- (NSUInteger)characterIndexForGlyphAtIndex:(NSUInteger)glyphIndex;
- (NSUInteger)glyphIndexForCharacterAtIndex:(NSUInteger)charIndex;
- (NSRange)glyphRangeForCharacterRange:(NSRange)charRange actualCharacterRange:(NSRangePointer)actualCharRange;
- (NSRange)characterRangeForGlyphRange:(NSRange)glyphRange actualGlyphRange:(NSRangePointer)actualGlyphRange;
- (void)invalidateLayoutForCharacterRange:(NSRange)charRange actualCharacterRange:(NSRangePointer)actualCharRange;
- (void)invalidateDisplayForCharacterRange:(NSRange)charRange;
- (void)invalidateDisplayForGlyphRange:(NSRange)glyphRange;
- (void)drawBackgroundForGlyphRange:(NSRange)glyphsToShow atPoint:(NSPoint)origin;
- (void)drawGlyphsForGlyphRange:(NSRange)glyphsToShow atPoint:(NSPoint)origin;
@end

#endif
