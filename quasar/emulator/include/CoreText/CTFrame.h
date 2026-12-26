/* Quasar SDK: frames (docs/FRAMEWORKS.md §6b): lines set in a path's
 * bounding box, from the top. Line origins are from the box's origin. */
#ifndef QUASAR_CTFRAME_H
#define QUASAR_CTFRAME_H

#include <CoreText/CTLine.h>

CF_EXTERN_C_BEGIN

typedef const struct __CTFrame *CTFrameRef;

CFTypeID CTFrameGetTypeID(void);
CFRange CTFrameGetStringRange(CTFrameRef frame);
CFRange CTFrameGetVisibleStringRange(CTFrameRef frame);
CGPathRef CTFrameGetPath(CTFrameRef frame);
CFDictionaryRef CTFrameGetFrameAttributes(CTFrameRef frame);
CFArrayRef CTFrameGetLines(CTFrameRef frame);
void CTFrameGetLineOrigins(CTFrameRef frame, CFRange range, CGPoint origins[]);
void CTFrameDraw(CTFrameRef frame, CGContextRef context);

CF_EXTERN_C_END

#endif
