/* Quasar SDK: gradients (docs/FRAMEWORKS.md §6), drawn with
 * CGContextDrawLinearGradient and CGContextDrawRadialGradient. */
#ifndef QUASAR_CGGRADIENT_H
#define QUASAR_CGGRADIENT_H

#include <stddef.h>
#include <CoreFoundation/CFArray.h>
#include <CoreGraphics/CGColor.h>

CF_EXTERN_C_BEGIN

typedef struct CGGradient *CGGradientRef;

typedef UInt32 CGGradientDrawingOptions;
enum {
    kCGGradientDrawsBeforeStartLocation = 1,
    kCGGradientDrawsAfterEndLocation = 2
};

CFTypeID CGGradientGetTypeID(void);
/* components: count colours of the space's components and alpha;
 * locations NULL spreads the colours evenly from 0 to 1. */
CGGradientRef CGGradientCreateWithColorComponents(CGColorSpaceRef space, const CGFloat *components,
                                                  const CGFloat *locations, size_t count);
/* colors: a CFArray of CGColors. */
CGGradientRef CGGradientCreateWithColors(CGColorSpaceRef space, CFArrayRef colors, const CGFloat *locations);
CGGradientRef CGGradientRetain(CGGradientRef gradient);
void CGGradientRelease(CGGradientRef gradient);

CF_EXTERN_C_END

#endif
