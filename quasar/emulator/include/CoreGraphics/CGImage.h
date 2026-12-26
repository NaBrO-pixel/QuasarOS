/* Quasar SDK: images (docs/FRAMEWORKS.md §6). CGImageCreate takes 8 bits
 * per component: RGB in 32 bits (alpha premultiplied, not premultiplied or
 * skipped, first or last, any 32-bit byte order) or 24 bits without alpha;
 * gray in 8 bits, or 16 bits with alpha last. Other formats give NULL with
 * a warning; a decode array is ignored with a warning. */
#ifndef QUASAR_CGIMAGE_H
#define QUASAR_CGIMAGE_H

#include <stddef.h>
#include <CoreGraphics/CGGeometry.h>
#include <CoreGraphics/CGColorSpace.h>
#include <CoreGraphics/CGDataProvider.h>

CF_EXTERN_C_BEGIN

typedef struct CGImage *CGImageRef;

typedef UInt32 CGImageAlphaInfo;
enum {
    kCGImageAlphaNone = 0,
    kCGImageAlphaPremultipliedLast = 1,
    kCGImageAlphaPremultipliedFirst = 2,
    kCGImageAlphaLast = 3,
    kCGImageAlphaFirst = 4,
    kCGImageAlphaNoneSkipLast = 5,
    kCGImageAlphaNoneSkipFirst = 6
};
typedef UInt32 CGBitmapInfo;
enum {
    kCGBitmapAlphaInfoMask = 0x1F,
    kCGBitmapByteOrderMask = 0x7000,
    kCGBitmapByteOrderDefault = 0,
    kCGBitmapByteOrder32Little = 2 << 12,
    kCGBitmapByteOrder32Big = 4 << 12
};
typedef SInt32 CGColorRenderingIntent;
enum {
    kCGRenderingIntentDefault = 0,
    kCGRenderingIntentAbsoluteColorimetric = 1,
    kCGRenderingIntentRelativeColorimetric = 2,
    kCGRenderingIntentPerceptual = 3,
    kCGRenderingIntentSaturation = 4
};

CFTypeID CGImageGetTypeID(void);
CGImageRef CGImageCreate(size_t width, size_t height, size_t bitsPerComponent, size_t bitsPerPixel, size_t bytesPerRow,
                         CGColorSpaceRef space, CGBitmapInfo bitmapInfo, CGDataProviderRef provider, const CGFloat *decode,
                         bool shouldInterpolate, CGColorRenderingIntent intent);
CGImageRef CGImageCreateCopy(CGImageRef image);
/* rect in the image's own coordinates (rows from the top), made integral
 * and cut to the image; NULL when nothing is left. */
CGImageRef CGImageCreateWithImageInRect(CGImageRef image, CGRect rect);
CGImageRef CGImageRetain(CGImageRef image);
void CGImageRelease(CGImageRef image);
size_t CGImageGetWidth(CGImageRef image);
size_t CGImageGetHeight(CGImageRef image);
size_t CGImageGetBitsPerComponent(CGImageRef image);
size_t CGImageGetBitsPerPixel(CGImageRef image);
size_t CGImageGetBytesPerRow(CGImageRef image);
CGColorSpaceRef CGImageGetColorSpace(CGImageRef image);
CGBitmapInfo CGImageGetBitmapInfo(CGImageRef image);
CGImageAlphaInfo CGImageGetAlphaInfo(CGImageRef image);
CGDataProviderRef CGImageGetDataProvider(CGImageRef image);
bool CGImageGetShouldInterpolate(CGImageRef image);
CGColorRenderingIntent CGImageGetRenderingIntent(CGImageRef image);
/* Always false: image masks are not provided. */
bool CGImageIsMask(CGImageRef image);

CF_EXTERN_C_END

#endif
