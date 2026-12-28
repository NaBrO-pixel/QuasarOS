/* Quasar SDK: NSParagraphStyle and NSMutableParagraphStyle
 * (docs/FRAMEWORKS.md §7a): CoreText's CTParagraphStyle objects, so
 * string drawing and CoreText frames apply them alike. Every paragraph
 * style's class is NSMutableParagraphStyle; the setters raise
 * NSInvalidArgumentException on an immutable one. Tab stops, writing
 * direction and hyphenation are kept but not used. Written for Quasar
 * from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSPARAGRAPHSTYLE_H
#define QUASAR_NSPARAGRAPHSTYLE_H

#include <Foundation/Foundation.h>
#include <CoreText/CoreText.h>

typedef NSInteger NSTextAlignment;
enum {
    NSTextAlignmentLeft = 0,
    NSTextAlignmentRight = 1,
    NSTextAlignmentCenter = 2,
    NSTextAlignmentJustified = 3,
    NSTextAlignmentNatural = 4
};
typedef NSUInteger NSLineBreakMode;
enum {
    NSLineBreakByWordWrapping = 0,
    NSLineBreakByCharWrapping,
    NSLineBreakByClipping,
    NSLineBreakByTruncatingHead,
    NSLineBreakByTruncatingTail,
    NSLineBreakByTruncatingMiddle
};
typedef NSInteger NSWritingDirection;
enum {
    NSWritingDirectionNatural = -1,
    NSWritingDirectionLeftToRight = 0,
    NSWritingDirectionRightToLeft = 1
};

@interface NSParagraphStyle : NSObject
/* Decoding from a nib (APPKIT.md A9c2b, NIBS.md §10); encoding is
 * not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
+ (NSParagraphStyle *)defaultParagraphStyle;
@property(readonly) CGFloat lineSpacing;
@property(readonly) CGFloat paragraphSpacing;
@property(readonly) CGFloat paragraphSpacingBefore;
@property(readonly) NSTextAlignment alignment;
@property(readonly) CGFloat headIndent;
@property(readonly) CGFloat tailIndent;
@property(readonly) CGFloat firstLineHeadIndent;
@property(readonly) CGFloat minimumLineHeight;
@property(readonly) CGFloat maximumLineHeight;
@property(readonly) NSLineBreakMode lineBreakMode;
@property(readonly) NSWritingDirection baseWritingDirection;
@property(readonly) CGFloat lineHeightMultiple;
@property(readonly) CGFloat defaultTabInterval;
@property(readonly) float hyphenationFactor;
@property(readonly, copy) NSArray *tabStops;
@end

@interface NSMutableParagraphStyle : NSParagraphStyle
@property CGFloat lineSpacing;
@property CGFloat paragraphSpacing;
@property CGFloat paragraphSpacingBefore;
@property NSTextAlignment alignment;
@property CGFloat headIndent;
@property CGFloat tailIndent;
@property CGFloat firstLineHeadIndent;
@property CGFloat minimumLineHeight;
@property CGFloat maximumLineHeight;
@property NSLineBreakMode lineBreakMode;
@property NSWritingDirection baseWritingDirection;
@property CGFloat lineHeightMultiple;
@property CGFloat defaultTabInterval;
@end

#endif
