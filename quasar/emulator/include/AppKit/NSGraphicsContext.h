/* Quasar SDK: NSGraphicsContext (docs/FRAMEWORKS.md §7a, §7b): a bitmap
 * CGContext, flipped or not, and the current context drawing uses (one
 * per process, not one per thread).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSGRAPHICSCONTEXT_H
#define QUASAR_NSGRAPHICSCONTEXT_H

#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <AppKit/NSGraphics.h>

@class NSBitmapImageRep;

typedef enum {
    NSImageInterpolationDefault = 0,
    NSImageInterpolationNone = 1,
    NSImageInterpolationLow = 2,
    NSImageInterpolationMedium = 4,
    NSImageInterpolationHigh = 3
} NSImageInterpolation;

@interface NSGraphicsContext : NSObject
/* nil (with a warning) for a context that is not a bitmap context. */
+ (NSGraphicsContext *)graphicsContextWithCGContext:(CGContextRef)graphicsPort flipped:(BOOL)initialFlippedState;
+ (NSGraphicsContext *)graphicsContextWithBitmapImageRep:(NSBitmapImageRep *)bitmapRep;
+ (NSGraphicsContext *)currentContext;
+ (BOOL)currentContextDrawingToScreen;
+ (void)setCurrentContext:(NSGraphicsContext *)context;
+ (void)saveGraphicsState;
+ (void)restoreGraphicsState;
@property(readonly) CGContextRef CGContext;
@property(readonly) void *graphicsPort;
@property(readonly, getter=isFlipped) BOOL flipped;
@property NSCompositingOperation compositingOperation;
@property BOOL shouldAntialias;
@property NSImageInterpolation imageInterpolation;
@property(readonly, getter=isDrawingToScreen) BOOL drawingToScreen;
- (void)flushGraphics;
- (void)saveGraphicsState;
- (void)restoreGraphicsState;
@end

#endif
