/* Quasar SDK: NSAffineTransform (docs/APPKIT.md A4; objc/faffine.nc).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSAFFINETRANSFORM_H
#define QUASAR_NSAFFINETRANSFORM_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSGeometry.h>

typedef struct NSAffineTransformStruct {
    CGFloat m11, m12, m21, m22;
    CGFloat tX, tY;
} NSAffineTransformStruct;

@interface NSAffineTransform : NSObject
+ (NSAffineTransform *)transform;
- (instancetype)init;
- (instancetype)initWithTransform:(NSAffineTransform *)transform;
- (void)translateXBy:(CGFloat)deltaX yBy:(CGFloat)deltaY;
- (void)rotateByDegrees:(CGFloat)angle;
- (void)rotateByRadians:(CGFloat)angle;
- (void)scaleBy:(CGFloat)scale;
- (void)scaleXBy:(CGFloat)scaleX yBy:(CGFloat)scaleY;
/* A singular matrix is left as it is. */
- (void)invert;
- (void)appendTransform:(NSAffineTransform *)transform;
- (void)prependTransform:(NSAffineTransform *)transform;
- (NSPoint)transformPoint:(NSPoint)aPoint;
- (NSSize)transformSize:(NSSize)aSize;
@property NSAffineTransformStruct transformStruct;
@end

#endif
