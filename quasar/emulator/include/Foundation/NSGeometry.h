/* Quasar SDK: NSPoint, NSSize and NSRect (docs/FOUNDATION.md F1), which
 * on x86-64 macOS are CoreGraphics' CGPoint, CGSize and CGRect. Written
 * for Quasar from Apple's public documentation; not an Apple header. */
#ifndef QUASAR_NSGEOMETRY_H
#define QUASAR_NSGEOMETRY_H

#include <CoreGraphics/CGGeometry.h>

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

#endif
