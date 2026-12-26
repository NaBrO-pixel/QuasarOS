/* Quasar SDK: string drawing and measuring (docs/FRAMEWORKS.md §7a),
 * set as CoreText frames set text, into the current NSGraphicsContext
 * (nothing is drawn, with a warning, without one). Missing attributes are
 * Helvetica 12 and black; NSBackgroundColor, NSBaselineOffset and
 * NSLigature are kept but not drawn. Widths are the widest line without
 * its trailing white space. Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSSTRINGDRAWING_H
#define QUASAR_NSSTRINGDRAWING_H

#include <Foundation/Foundation.h>

typedef NSString *NSAttributedStringKey;
extern NSAttributedStringKey const NSFontAttributeName;
extern NSAttributedStringKey const NSForegroundColorAttributeName; /* a CGColor until NSColor (A4) */
extern NSAttributedStringKey const NSParagraphStyleAttributeName;
extern NSAttributedStringKey const NSKernAttributeName;
extern NSAttributedStringKey const NSUnderlineStyleAttributeName;
extern NSAttributedStringKey const NSStrikethroughStyleAttributeName;
extern NSAttributedStringKey const NSBackgroundColorAttributeName;
extern NSAttributedStringKey const NSBaselineOffsetAttributeName;
extern NSAttributedStringKey const NSLigatureAttributeName;

typedef NSInteger NSUnderlineStyle;
enum {
    NSUnderlineStyleNone = 0x00,
    NSUnderlineStyleSingle = 0x01,
    NSUnderlineStyleThick = 0x02, /* drawn single */
    NSUnderlineStyleDouble = 0x09
};

typedef NSInteger NSStringDrawingOptions;
enum {
    NSStringDrawingUsesLineFragmentOrigin = 1 << 0,
    NSStringDrawingUsesFontLeading = 1 << 1,
    NSStringDrawingUsesDeviceMetrics = 1 << 3,
    NSStringDrawingTruncatesLastVisibleLine = 1 << 5
};

/* Accepted and ignored. */
@class NSStringDrawingContext;

@interface NSString (NSStringDrawing)
- (NSSize)sizeWithAttributes:(NSDictionary *)attrs;
/* At a point: not wrapped; the point is the text's bottom left (top left
 * in a flipped context). */
- (void)drawAtPoint:(NSPoint)point withAttributes:(NSDictionary *)attrs;
/* In a rectangle: wrapped at its width, clipped to it. */
- (void)drawInRect:(NSRect)rect withAttributes:(NSDictionary *)attrs;
/* With NSStringDrawingUsesLineFragmentOrigin: wrapped at the width (0:
 * unlimited) within the height, from (0, 0); without: one line, from the
 * baseline (y is minus the descent). The other options are ignored. */
- (NSRect)boundingRectWithSize:(NSSize)size
                       options:(NSStringDrawingOptions)options
                    attributes:(NSDictionary *)attributes;
- (NSRect)boundingRectWithSize:(NSSize)size
                       options:(NSStringDrawingOptions)options
                    attributes:(NSDictionary *)attributes
                       context:(NSStringDrawingContext *)context;
@end

@interface NSAttributedString (NSStringDrawing)
- (NSSize)size;
- (void)drawAtPoint:(NSPoint)point;
- (void)drawInRect:(NSRect)rect;
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options;
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options context:(NSStringDrawingContext *)context;
@end

#endif
