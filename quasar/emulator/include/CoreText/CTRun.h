/* Quasar SDK: glyph runs (docs/FRAMEWORKS.md §6b): a stretch of a line's
 * glyphs with one font and one attribute dictionary. A right-to-left run
 * keeps its glyphs in logical order. Positions are from the line's
 * origin, y up. The ...Ptr functions always return the arrays. */
#ifndef QUASAR_CTRUN_H
#define QUASAR_CTRUN_H

#include <CoreText/CTFont.h>

CF_EXTERN_C_BEGIN

typedef const struct __CTRun *CTRunRef;
typedef UInt32 CTRunStatus;
enum { kCTRunStatusNoStatus = 0, kCTRunStatusRightToLeft = 1 << 0, kCTRunStatusNonMonotonic = 1 << 1, kCTRunStatusHasNonIdentityMatrix = 1 << 2 };

CFTypeID CTRunGetTypeID(void);
CFIndex CTRunGetGlyphCount(CTRunRef run);
CFDictionaryRef CTRunGetAttributes(CTRunRef run);
CTRunStatus CTRunGetStatus(CTRunRef run);
CFRange CTRunGetStringRange(CTRunRef run);
const CGGlyph *CTRunGetGlyphsPtr(CTRunRef run);
const CGPoint *CTRunGetPositionsPtr(CTRunRef run);
const CGSize *CTRunGetAdvancesPtr(CTRunRef run);
const CFIndex *CTRunGetStringIndicesPtr(CTRunRef run);
/* A range of length 0 means to the end of the run. */
void CTRunGetGlyphs(CTRunRef run, CFRange range, CGGlyph buffer[]);
void CTRunGetPositions(CTRunRef run, CFRange range, CGPoint buffer[]);
void CTRunGetAdvances(CTRunRef run, CFRange range, CGSize buffer[]);
void CTRunGetStringIndices(CTRunRef run, CFRange range, CFIndex buffer[]);
double CTRunGetTypographicBounds(CTRunRef run, CFRange range, CGFloat *ascent, CGFloat *descent, CGFloat *leading);

CF_EXTERN_C_END

#endif
