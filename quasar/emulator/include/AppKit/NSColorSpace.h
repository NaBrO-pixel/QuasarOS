/* Quasar SDK: NSColorSpace (docs/FRAMEWORKS.md §7b): RGB and gray spaces
 * (no colour management).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSCOLORSPACE_H
#define QUASAR_NSCOLORSPACE_H

#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>

typedef enum {
    NSColorSpaceModelUnknown = -1,
    NSColorSpaceModelGray = 0,
    NSColorSpaceModelRGB = 1
} NSColorSpaceModel;

@interface NSColorSpace : NSObject
@property(class, readonly) NSColorSpace *sRGBColorSpace;
@property(class, readonly) NSColorSpace *genericRGBColorSpace;
@property(class, readonly) NSColorSpace *deviceRGBColorSpace;
@property(class, readonly) NSColorSpace *extendedSRGBColorSpace;
@property(class, readonly) NSColorSpace *displayP3ColorSpace;
@property(class, readonly) NSColorSpace *genericGrayColorSpace;
@property(class, readonly) NSColorSpace *genericGamma22GrayColorSpace;
@property(class, readonly) NSColorSpace *deviceGrayColorSpace;
@property(readonly) NSColorSpaceModel colorSpaceModel;
@property(readonly) NSInteger numberOfColorComponents;
@property(readonly) CGColorSpaceRef CGColorSpace;
@property(readonly, copy) NSString *localizedName;
@end

#endif
