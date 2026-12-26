/* Quasar SDK: colour spaces (docs/FRAMEWORKS.md §6). Quasar does no colour
 * management: every RGB space is drawn as device RGB, every gray space as
 * device gray, CMYK converted naively. */
#ifndef QUASAR_CGCOLORSPACE_H
#define QUASAR_CGCOLORSPACE_H

#include <stddef.h>
#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFString.h>

CF_EXTERN_C_BEGIN

typedef struct CGColorSpace *CGColorSpaceRef;

typedef SInt32 CGColorSpaceModel;
enum {
    kCGColorSpaceModelUnknown = -1,
    kCGColorSpaceModelMonochrome = 0,
    kCGColorSpaceModelRGB = 1,
    kCGColorSpaceModelCMYK = 2
};

/* The names CGColorSpaceCreateWithName knows. */
extern const CFStringRef kCGColorSpaceSRGB;
extern const CFStringRef kCGColorSpaceGenericRGB;
extern const CFStringRef kCGColorSpaceGenericRGBLinear;
extern const CFStringRef kCGColorSpaceLinearSRGB;
extern const CFStringRef kCGColorSpaceExtendedSRGB;
extern const CFStringRef kCGColorSpaceDisplayP3;
extern const CFStringRef kCGColorSpaceGenericGray;
extern const CFStringRef kCGColorSpaceGenericGrayGamma2_2;
extern const CFStringRef kCGColorSpaceLinearGray;
extern const CFStringRef kCGColorSpaceGenericCMYK;

CFTypeID CGColorSpaceGetTypeID(void);
CGColorSpaceRef CGColorSpaceCreateDeviceRGB(void);
CGColorSpaceRef CGColorSpaceCreateDeviceGray(void);
CGColorSpaceRef CGColorSpaceCreateDeviceCMYK(void);
/* NULL for a name not listed above. */
CGColorSpaceRef CGColorSpaceCreateWithName(CFStringRef name);
CFStringRef CGColorSpaceGetName(CGColorSpaceRef space);
CFStringRef CGColorSpaceCopyName(CGColorSpaceRef space);
CGColorSpaceRef CGColorSpaceRetain(CGColorSpaceRef space);
void CGColorSpaceRelease(CGColorSpaceRef space);
CGColorSpaceModel CGColorSpaceGetModel(CGColorSpaceRef space);
size_t CGColorSpaceGetNumberOfComponents(CGColorSpaceRef space);

CF_EXTERN_C_END

#endif
