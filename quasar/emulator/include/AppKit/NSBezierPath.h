/* Quasar SDK: NSBezierPath (docs/FRAMEWORKS.md §7b). A line or curve
 * with no current point raises NSGenericException.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSBEZIERPATH_H
#define QUASAR_NSBEZIERPATH_H

#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>

typedef NSPoint *NSPointArray;

typedef enum {
    NSLineCapStyleButt = 0,
    NSLineCapStyleRound = 1,
    NSLineCapStyleSquare = 2
} NSLineCapStyle;
typedef enum {
    NSLineJoinStyleMiter = 0,
    NSLineJoinStyleRound = 1,
    NSLineJoinStyleBevel = 2
} NSLineJoinStyle;
typedef enum {
    NSWindingRuleNonZero = 0,
    NSWindingRuleEvenOdd = 1
} NSWindingRule;
typedef enum {
    NSBezierPathElementMoveTo = 0,
    NSBezierPathElementLineTo = 1,
    NSBezierPathElementCurveTo = 2,
    NSBezierPathElementClosePath = 3,
    NSBezierPathElementQuadraticCurveTo = 4
} NSBezierPathElement;
#define NSMoveToBezierPathElement NSBezierPathElementMoveTo
#define NSLineToBezierPathElement NSBezierPathElementLineTo
#define NSCurveToBezierPathElement NSBezierPathElementCurveTo
#define NSClosePathBezierPathElement NSBezierPathElementClosePath

@interface NSBezierPath : NSObject
+ (NSBezierPath *)bezierPath;
+ (NSBezierPath *)bezierPathWithRect:(NSRect)rect;
+ (NSBezierPath *)bezierPathWithOvalInRect:(NSRect)rect;
+ (NSBezierPath *)bezierPathWithRoundedRect:(NSRect)rect xRadius:(CGFloat)xRadius yRadius:(CGFloat)yRadius;
+ (NSBezierPath *)bezierPathWithCGPath:(CGPathRef)cgPath;
+ (void)fillRect:(NSRect)rect;
+ (void)strokeRect:(NSRect)rect;
+ (void)clipRect:(NSRect)rect;
+ (void)strokeLineFromPoint:(NSPoint)point1 toPoint:(NSPoint)point2;
@property(class) CGFloat defaultLineWidth;

- (void)moveToPoint:(NSPoint)point;
- (void)lineToPoint:(NSPoint)point;
- (void)curveToPoint:(NSPoint)endPoint controlPoint1:(NSPoint)controlPoint1 controlPoint2:(NSPoint)controlPoint2;
- (void)curveToPoint:(NSPoint)endPoint controlPoint:(NSPoint)controlPoint;
- (void)closePath;
- (void)relativeMoveToPoint:(NSPoint)point;
- (void)relativeLineToPoint:(NSPoint)point;
- (void)relativeCurveToPoint:(NSPoint)endPoint controlPoint1:(NSPoint)controlPoint1 controlPoint2:(NSPoint)controlPoint2;
- (void)appendBezierPath:(NSBezierPath *)path;
- (void)appendBezierPathWithRect:(NSRect)rect;
- (void)appendBezierPathWithOvalInRect:(NSRect)rect;
- (void)appendBezierPathWithRoundedRect:(NSRect)rect xRadius:(CGFloat)xRadius yRadius:(CGFloat)yRadius;
- (void)appendBezierPathWithArcWithCenter:(NSPoint)center radius:(CGFloat)radius startAngle:(CGFloat)startAngle endAngle:(CGFloat)endAngle clockwise:(BOOL)clockwise;
- (void)appendBezierPathWithArcWithCenter:(NSPoint)center radius:(CGFloat)radius startAngle:(CGFloat)startAngle endAngle:(CGFloat)endAngle;
- (void)appendBezierPathWithArcFromPoint:(NSPoint)point1 toPoint:(NSPoint)point2 radius:(CGFloat)radius;
- (void)appendBezierPathWithPoints:(NSPointArray)points count:(NSInteger)count;
- (void)removeAllPoints;
- (void)transformUsingAffineTransform:(NSAffineTransform *)transform;

@property(readonly) NSRect bounds;
@property(readonly) NSRect controlPointBounds;
@property(readonly) NSPoint currentPoint;
@property(readonly, getter=isEmpty) BOOL empty;
@property(readonly) NSInteger elementCount;
- (NSBezierPathElement)elementAtIndex:(NSInteger)index associatedPoints:(NSPointArray)points;
- (NSBezierPathElement)elementAtIndex:(NSInteger)index;
- (BOOL)containsPoint:(NSPoint)point;
@property(readonly) CGPathRef CGPath;

@property CGFloat lineWidth;
@property NSLineCapStyle lineCapStyle;
@property NSLineJoinStyle lineJoinStyle;
@property CGFloat miterLimit;
@property CGFloat flatness;
@property NSWindingRule windingRule;
- (void)setLineDash:(const CGFloat *)pattern count:(NSInteger)count phase:(CGFloat)phase;
- (void)getLineDash:(CGFloat *)pattern count:(NSInteger *)count phase:(CGFloat *)phase;

- (void)stroke;
- (void)fill;
- (void)addClip;
@end

@interface NSAffineTransform (NSAppKitAdditions)
- (NSBezierPath *)transformBezierPath:(NSBezierPath *)path;
- (void)set;
- (void)concat;
@end

#endif
