/* Quasar SDK: lines (docs/FRAMEWORKS.md §6b), shaped by HarfBuzz and
 * ordered by Pango's bidirectional algorithm. A line is drawn at the
 * context's text position along its text matrix; only bitmap contexts
 * draw text. */
#ifndef QUASAR_CTLINE_H
#define QUASAR_CTLINE_H

#include <CoreText/CTRun.h>

CF_EXTERN_C_BEGIN

typedef const struct __CTLine *CTLineRef;

CFTypeID CTLineGetTypeID(void);
CTLineRef CTLineCreateWithAttributedString(CFAttributedStringRef attrString);
CFArrayRef CTLineGetGlyphRuns(CTLineRef line);
CFIndex CTLineGetGlyphCount(CTLineRef line);
CFRange CTLineGetStringRange(CTLineRef line);
double CTLineGetTypographicBounds(CTLineRef line, CGFloat *ascent, CGFloat *descent, CGFloat *leading);
/* The ink's box; the context is not used. */
CGRect CTLineGetImageBounds(CTLineRef line, CGContextRef context);
double CTLineGetTrailingWhitespaceWidth(CTLineRef line);
CFIndex CTLineGetStringIndexForPosition(CTLineRef line, CGPoint position);
CGFloat CTLineGetOffsetForStringIndex(CTLineRef line, CFIndex charIndex, CGFloat *secondaryOffset);
double CTLineGetPenOffsetForFlush(CTLineRef line, CGFloat flushFactor, double flushWidth);
void CTLineDraw(CTLineRef line, CGContextRef context);

CF_EXTERN_C_END

#endif
