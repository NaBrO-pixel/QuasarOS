/* Quasar SDK: CoreGraphics geometry (docs/FRAMEWORKS.md §6). */
#ifndef QUASAR_CGGEOMETRY_H
#define QUASAR_CGGEOMETRY_H

#include <CoreFoundation/CFBase.h>

CF_EXTERN_C_BEGIN

typedef double CGFloat;
typedef struct CGPoint { CGFloat x; CGFloat y; } CGPoint;
typedef struct CGSize { CGFloat width; CGFloat height; } CGSize;
typedef struct CGRect { CGPoint origin; CGSize size; } CGRect;

typedef UInt32 CGRectEdge;
enum { CGRectMinXEdge = 0, CGRectMinYEdge = 1, CGRectMaxXEdge = 2, CGRectMaxYEdge = 3 };

extern const CGPoint CGPointZero;
extern const CGSize CGSizeZero;
extern const CGRect CGRectZero;
extern const CGRect CGRectNull;
extern const CGRect CGRectInfinite;

static inline CGPoint CGPointMake(CGFloat x, CGFloat y) { CGPoint p = {x, y}; return p; }
static inline CGSize CGSizeMake(CGFloat w, CGFloat h) { CGSize s = {w, h}; return s; }
static inline CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    CGRect r = {{x, y}, {w, h}};
    return r;
}

CGFloat CGRectGetMinX(CGRect rect);
CGFloat CGRectGetMidX(CGRect rect);
CGFloat CGRectGetMaxX(CGRect rect);
CGFloat CGRectGetMinY(CGRect rect);
CGFloat CGRectGetMidY(CGRect rect);
CGFloat CGRectGetMaxY(CGRect rect);
CGFloat CGRectGetWidth(CGRect rect);
CGFloat CGRectGetHeight(CGRect rect);
Boolean CGRectIsNull(CGRect rect);
Boolean CGRectIsEmpty(CGRect rect);
Boolean CGRectIsInfinite(CGRect rect);
CGRect CGRectStandardize(CGRect rect);
Boolean CGRectEqualToRect(CGRect rect1, CGRect rect2);
Boolean CGRectContainsPoint(CGRect rect, CGPoint point);
Boolean CGRectContainsRect(CGRect rect1, CGRect rect2);
Boolean CGRectIntersectsRect(CGRect rect1, CGRect rect2);
CGRect CGRectIntersection(CGRect r1, CGRect r2);
CGRect CGRectUnion(CGRect r1, CGRect r2);
CGRect CGRectOffset(CGRect rect, CGFloat dx, CGFloat dy);
CGRect CGRectInset(CGRect rect, CGFloat dx, CGFloat dy);
CGRect CGRectIntegral(CGRect rect);
void CGRectDivide(CGRect rect, CGRect *slice, CGRect *remainder, CGFloat amount, CGRectEdge edge);
Boolean CGPointEqualToPoint(CGPoint point1, CGPoint point2);
Boolean CGSizeEqualToSize(CGSize size1, CGSize size2);

CF_EXTERN_C_END

#endif
