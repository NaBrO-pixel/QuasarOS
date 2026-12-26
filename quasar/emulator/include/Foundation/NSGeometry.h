/* Quasar SDK: NSPoint, NSSize and NSRect (docs/FOUNDATION.md F1), which
 * on x86-64 macOS are CoreGraphics' CGPoint, CGSize and CGRect, and
 * Foundation's geometry functions (docs/APPKIT.md A4; the rules are in
 * objc/fgeometry.nc). Written for Quasar from Apple's public
 * documentation; not an Apple header. */
#ifndef QUASAR_NSGEOMETRY_H
#define QUASAR_NSGEOMETRY_H

#include <CoreGraphics/CGGeometry.h>
#include <objc/objc.h>

typedef CGPoint NSPoint;
typedef CGSize NSSize;
typedef CGRect NSRect;

static inline NSPoint NSMakePoint(CGFloat x, CGFloat y) {
    NSPoint p = {x, y};
    return p;
}
static inline NSSize NSMakeSize(CGFloat w, CGFloat h) {
    NSSize s = {w, h};
    return s;
}
static inline NSRect NSMakeRect(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    NSRect r = {{x, y}, {w, h}};
    return r;
}

typedef CGPoint *NSPointPointer;
typedef CGRect *NSRectPointer;
typedef struct NSEdgeInsets {
    CGFloat top, left, bottom, right;
} NSEdgeInsets;
typedef enum {
    NSMinXEdge = 0,
    NSMinYEdge = 1,
    NSMaxXEdge = 2,
    NSMaxYEdge = 3
} NSRectEdge;

CF_EXTERN_C_BEGIN
extern const NSPoint NSZeroPoint;
extern const NSSize NSZeroSize;
extern const NSRect NSZeroRect;
extern const NSEdgeInsets NSZeroEdgeInsets;

static inline CGFloat NSMinX(NSRect r) { return r.origin.x; }
static inline CGFloat NSMinY(NSRect r) { return r.origin.y; }
static inline CGFloat NSMaxX(NSRect r) { return r.origin.x + r.size.width; }
static inline CGFloat NSMaxY(NSRect r) { return r.origin.y + r.size.height; }
static inline CGFloat NSMidX(NSRect r) { return r.origin.x + r.size.width / 2; }
static inline CGFloat NSMidY(NSRect r) { return r.origin.y + r.size.height / 2; }
static inline CGFloat NSWidth(NSRect r) { return r.size.width; }
static inline CGFloat NSHeight(NSRect r) { return r.size.height; }
static inline NSEdgeInsets NSEdgeInsetsMake(CGFloat top, CGFloat left, CGFloat bottom, CGFloat right) {
    NSEdgeInsets e = {top, left, bottom, right};
    return e;
}

BOOL NSEqualRects(NSRect a, NSRect b);
BOOL NSEqualPoints(NSPoint a, NSPoint b);
BOOL NSEqualSizes(NSSize a, NSSize b);
BOOL NSIsEmptyRect(NSRect r);
NSRect NSInsetRect(NSRect r, CGFloat dx, CGFloat dy);
NSRect NSOffsetRect(NSRect r, CGFloat dx, CGFloat dy);
NSRect NSIntersectionRect(NSRect a, NSRect b);
NSRect NSUnionRect(NSRect a, NSRect b);
NSRect NSIntegralRect(NSRect r);
BOOL NSMouseInRect(NSPoint p, NSRect r, BOOL flipped);
BOOL NSPointInRect(NSPoint p, NSRect r);
BOOL NSContainsRect(NSRect a, NSRect b);
BOOL NSIntersectsRect(NSRect a, NSRect b);
void NSDivideRect(NSRect r, NSRect *slice, NSRect *remainder, CGFloat amount, NSRectEdge edge);
CF_EXTERN_C_END

#ifdef __OBJC__
@class NSString;
CF_EXTERN_C_BEGIN
NSString *NSStringFromPoint(NSPoint p);
NSString *NSStringFromSize(NSSize s);
NSString *NSStringFromRect(NSRect r);
NSPoint NSPointFromString(NSString *s);
NSSize NSSizeFromString(NSString *s);
NSRect NSRectFromString(NSString *s);
CF_EXTERN_C_END
#endif

#endif
