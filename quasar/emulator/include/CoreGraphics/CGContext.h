/* Quasar SDK: colour spaces and bitmap contexts (docs/FRAMEWORKS.md §6).
 * Supported bitmaps: DeviceRGB 8 bits per component with premultiplied or
 * skipped alpha (first or last, 32-bit big- or little-endian), and
 * DeviceGray 8 bits per component without alpha. Drawn with cairo
 * (docs/APPKIT.md AD-2), antialiased by default. */
#ifndef QUASAR_CGCONTEXT_H
#define QUASAR_CGCONTEXT_H

#include <stddef.h>
#include <CoreGraphics/CGAffineTransform.h>

CF_EXTERN_C_BEGIN

typedef struct CGColorSpace *CGColorSpaceRef;
typedef struct CGContext *CGContextRef;

typedef SInt32 CGColorSpaceModel;
enum {
    kCGColorSpaceModelUnknown = -1,
    kCGColorSpaceModelMonochrome = 0,
    kCGColorSpaceModelRGB = 1
};

typedef UInt32 CGImageAlphaInfo;
enum {
    kCGImageAlphaNone = 0,
    kCGImageAlphaPremultipliedLast = 1,
    kCGImageAlphaPremultipliedFirst = 2,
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

CFTypeID CGColorSpaceGetTypeID(void);
CGColorSpaceRef CGColorSpaceCreateDeviceRGB(void);
CGColorSpaceRef CGColorSpaceCreateDeviceGray(void);
CGColorSpaceRef CGColorSpaceRetain(CGColorSpaceRef space);
void CGColorSpaceRelease(CGColorSpaceRef space);
CGColorSpaceModel CGColorSpaceGetModel(CGColorSpaceRef space);
size_t CGColorSpaceGetNumberOfComponents(CGColorSpaceRef space);

CFTypeID CGContextGetTypeID(void);
CGContextRef CGBitmapContextCreate(void *data, size_t width, size_t height, size_t bitsPerComponent,
                                   size_t bytesPerRow, CGColorSpaceRef space, UInt32 bitmapInfo);
void *CGBitmapContextGetData(CGContextRef context);
size_t CGBitmapContextGetWidth(CGContextRef context);
size_t CGBitmapContextGetHeight(CGContextRef context);
size_t CGBitmapContextGetBytesPerRow(CGContextRef context);
size_t CGBitmapContextGetBitsPerComponent(CGContextRef context);
size_t CGBitmapContextGetBitsPerPixel(CGContextRef context);
CGBitmapInfo CGBitmapContextGetBitmapInfo(CGContextRef context);
CGImageAlphaInfo CGBitmapContextGetAlphaInfo(CGContextRef context);
CGColorSpaceRef CGBitmapContextGetColorSpace(CGContextRef context);
CGContextRef CGContextRetain(CGContextRef c);
void CGContextRelease(CGContextRef c);

void CGContextSetRGBFillColor(CGContextRef c, CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha);
void CGContextSetGrayFillColor(CGContextRef c, CGFloat gray, CGFloat alpha);
void CGContextSetAlpha(CGContextRef c, CGFloat alpha);
/* Antialiasing is on by default and saved with the graphics state;
 * allowing it is not recorded (it is always allowed). */
void CGContextSetShouldAntialias(CGContextRef c, Boolean shouldAntialias);
void CGContextSetAllowsAntialiasing(CGContextRef c, Boolean allowsAntialiasing);

CGAffineTransform CGContextGetCTM(CGContextRef c);
void CGContextConcatCTM(CGContextRef c, CGAffineTransform transform);
void CGContextTranslateCTM(CGContextRef c, CGFloat tx, CGFloat ty);
void CGContextScaleCTM(CGContextRef c, CGFloat sx, CGFloat sy);
void CGContextRotateCTM(CGContextRef c, CGFloat angle);
void CGContextSaveGState(CGContextRef c);
void CGContextRestoreGState(CGContextRef c);

void CGContextFillRect(CGContextRef c, CGRect rect);
void CGContextFillRects(CGContextRef c, const CGRect *rects, size_t count);
void CGContextClearRect(CGContextRef c, CGRect rect);
void CGContextFillEllipseInRect(CGContextRef c, CGRect rect);

CF_EXTERN_C_END

#endif
