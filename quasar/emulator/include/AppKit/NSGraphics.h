/* Quasar SDK: AppKit's rectangle functions and compositing operations
 * (docs/FRAMEWORKS.md §7b). NSRectFill and NSFrameRect draw with the
 * current fill colour and NSCompositingOperationCopy.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSGRAPHICS_H
#define QUASAR_NSGRAPHICS_H

#include <Foundation/Foundation.h>

typedef enum {
    NSCompositingOperationClear = 0,
    NSCompositingOperationCopy = 1,
    NSCompositingOperationSourceOver = 2,
    NSCompositingOperationSourceIn = 3,
    NSCompositingOperationSourceOut = 4,
    NSCompositingOperationSourceAtop = 5,
    NSCompositingOperationDestinationOver = 6,
    NSCompositingOperationDestinationIn = 7,
    NSCompositingOperationDestinationOut = 8,
    NSCompositingOperationDestinationAtop = 9,
    NSCompositingOperationXOR = 10,
    NSCompositingOperationPlusDarker = 11,
    NSCompositingOperationPlusLighter = 13,
    NSCompositingOperationMultiply = 14,
    NSCompositingOperationScreen = 15,
    NSCompositingOperationOverlay = 16,
    NSCompositingOperationDarken = 17,
    NSCompositingOperationLighten = 18,
    NSCompositingOperationColorDodge = 19,
    NSCompositingOperationColorBurn = 20,
    NSCompositingOperationSoftLight = 21,
    NSCompositingOperationHardLight = 22,
    NSCompositingOperationDifference = 23,
    NSCompositingOperationExclusion = 24,
    NSCompositingOperationHue = 25,
    NSCompositingOperationSaturation = 26,
    NSCompositingOperationColor = 27,
    NSCompositingOperationLuminosity = 28
} NSCompositingOperation;
#define NSCompositeClear NSCompositingOperationClear
#define NSCompositeCopy NSCompositingOperationCopy
#define NSCompositeSourceOver NSCompositingOperationSourceOver

CF_EXTERN_C_BEGIN
void NSRectFill(NSRect rect);
void NSRectFillUsingOperation(NSRect rect, NSCompositingOperation op);
void NSRectFillList(const NSRect *rects, NSInteger count);
void NSFrameRect(NSRect rect);
void NSFrameRectWithWidth(NSRect rect, CGFloat width);
void NSRectClip(NSRect rect);
void NSEraseRect(NSRect rect);
CF_EXTERN_C_END

typedef int NSWindowDepth;

#endif
