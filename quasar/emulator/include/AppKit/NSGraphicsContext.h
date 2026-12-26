/* Quasar SDK: NSGraphicsContext (docs/FRAMEWORKS.md §7a), so far a
 * bitmap CGContext and whether it is flipped, and the current context
 * string drawing uses (one per process until A4 makes it per thread).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSGRAPHICSCONTEXT_H
#define QUASAR_NSGRAPHICSCONTEXT_H

#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>

@interface NSGraphicsContext : NSObject
/* nil (with a warning) for a context that is not a bitmap context. */
+ (NSGraphicsContext *)graphicsContextWithCGContext:(CGContextRef)graphicsPort flipped:(BOOL)initialFlippedState;
+ (NSGraphicsContext *)currentContext;
+ (void)setCurrentContext:(NSGraphicsContext *)context;
+ (void)saveGraphicsState;
+ (void)restoreGraphicsState;
@property(readonly) CGContextRef CGContext;
@property(readonly) void *graphicsPort;
@property(readonly, getter=isFlipped) BOOL flipped;
- (void)saveGraphicsState;
- (void)restoreGraphicsState;
@end

#endif
