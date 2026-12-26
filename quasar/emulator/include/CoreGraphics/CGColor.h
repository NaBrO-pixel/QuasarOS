/* Quasar SDK: colours (docs/FRAMEWORKS.md §6). Components are kept as
 * given; drawing clamps them to 0...1. */
#ifndef QUASAR_CGCOLOR_H
#define QUASAR_CGCOLOR_H

#include <stddef.h>
#include <CoreGraphics/CGGeometry.h>
#include <CoreGraphics/CGColorSpace.h>

CF_EXTERN_C_BEGIN

typedef struct CGColor *CGColorRef;

/* Gray colours for CGColorGetConstantColor. */
extern const CFStringRef kCGColorWhite;
extern const CFStringRef kCGColorBlack;
extern const CFStringRef kCGColorClear;

CFTypeID CGColorGetTypeID(void);
/* components: the space's components, then alpha. */
CGColorRef CGColorCreate(CGColorSpaceRef space, const CGFloat *components);
CGColorRef CGColorCreateGenericRGB(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha);
CGColorRef CGColorCreateSRGB(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha);
CGColorRef CGColorCreateGenericGray(CGFloat gray, CGFloat alpha);
CGColorRef CGColorCreateGenericGrayGamma2_2(CGFloat gray, CGFloat alpha);
CGColorRef CGColorCreateGenericCMYK(CGFloat cyan, CGFloat magenta, CGFloat yellow, CGFloat black, CGFloat alpha);
CGColorRef CGColorCreateCopy(CGColorRef color);
CGColorRef CGColorCreateCopyWithAlpha(CGColorRef color, CGFloat alpha);
CGColorRef CGColorRetain(CGColorRef color);
void CGColorRelease(CGColorRef color);
bool CGColorEqualToColor(CGColorRef color1, CGColorRef color2);
size_t CGColorGetNumberOfComponents(CGColorRef color);
const CGFloat *CGColorGetComponents(CGColorRef color);
CGFloat CGColorGetAlpha(CGColorRef color);
CGColorSpaceRef CGColorGetColorSpace(CGColorRef color);
CGColorRef CGColorGetConstantColor(CFStringRef colorName);

CF_EXTERN_C_END

#endif
