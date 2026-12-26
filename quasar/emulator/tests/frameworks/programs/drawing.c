/* CoreGraphics paths, strokes, clipping, colours and gradients
 * (docs/FRAMEWORKS.md §6, docs/APPKIT.md A2). Pixel shapes are drawn with
 * antialiasing off unless a check is about antialiasing. */
#include <CoreGraphics/CoreGraphics.h>

int printf(const char *, ...);

static void dump(CGContextRef c) {
    unsigned char *p = CGBitmapContextGetData(c);
    size_t w = CGBitmapContextGetWidth(c), h = CGBitmapContextGetHeight(c);
    size_t row = CGBitmapContextGetBytesPerRow(c), bpp = CGBitmapContextGetBitsPerPixel(c) / 8;
    for (size_t y = 0; y < h; y++) {
        char line[64];
        for (size_t x = 0; x < w; x++) line[x] = "0123456789abcdef"[p[y * row + x * bpp] >> 4];
        line[w] = 0;
        printf("  %s\n", line);
    }
}

/* Gray value at (x, y) with y counted from the bottom, as CoreGraphics does. */
static int at(CGContextRef c, int x, int y) {
    unsigned char *p = CGBitmapContextGetData(c);
    return p[(CGBitmapContextGetHeight(c) - 1 - y) * CGBitmapContextGetBytesPerRow(c) + x];
}

static CGContextRef gray(int w, int h) {
    CGColorSpaceRef s = CGColorSpaceCreateDeviceGray();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, s, kCGImageAlphaNone);
    CGColorSpaceRelease(s);
    CGContextSetShouldAntialias(c, false);
    return c;
}

static void element(void *info, const CGPathElement *e) {
    int *n = info;
    static const char kinds[] = "MLQCZ";
    int k = e->type, np = k == 0 || k == 1 ? 1 : k == 2 ? 2 : k == 3 ? 3 : 0;
    printf(" %c", kinds[k]);
    for (int i = 0; i < np; i++) printf("(%g,%g)", e->points[i].x, e->points[i].y);
    (*n)++;
}

static void counter(void *info, const CGPathElement *e) {
    (void)e;
    (*(int *)info)++;
}

/* The number of elements. */
static int elements(CGPathRef p, int unused) {
    (void)unused;
    int n = 0;
    CGPathApply(p, &n, counter);
    return n;
}

/* Prints the elements. */
static int count_only(CGPathRef p) {
    int n = 0;
    CGPathApply(p, &n, element);
    printf("\n");
    return n;
}

static void rect(const char *label, CGRect r) {
    printf("%s: {%.3f, %.3f, %.3f, %.3f}\n", label, r.origin.x, r.origin.y, r.size.width, r.size.height);
}

static void last_point(void *info, const CGPathElement *e) {
    CGPoint *q = info;
    int k = e->type;
    if (k == 0 || k == 1) *q = e->points[0];
    if (k == 2) *q = e->points[1];
    if (k == 3) *q = e->points[2];
}

static CGPoint end_of(CGPathRef p) {
    CGPoint q = CGPointZero;
    CGPathApply(p, &q, last_point);
    return q;
}

static void paths(void) {
    printf("-- paths\n");
    CGMutablePathRef p = CGPathCreateMutable();
    printf("new: empty %d, type %d\n", CGPathIsEmpty(p), CFGetTypeID(p) == CGPathGetTypeID());
    CGPathAddRect(p, NULL, CGRectMake(0, 0, 4, 3));
    printf("rect:");
    count_only(p);
    CGRect r;
    printf("is rect %d", CGPathIsRect(p, &r));
    rect("", r);
    CGPathMoveToPoint(p, NULL, 10, 10);
    printf("with a move after it, is rect %d\n", CGPathIsRect(p, NULL));
    CGPathRelease(p);

    CGAffineTransform t = CGAffineTransformMakeTranslation(10, 20);
    CGPathRef e = CGPathCreateWithEllipseInRect(CGRectMake(0, 0, 4, 2), &t);
    printf("ellipse, translated:");
    count_only(e);
    rect("ellipse bounding box (control points)", CGPathGetBoundingBox(e));
    rect("ellipse path bounding box", CGPathGetPathBoundingBox(e));
    printf("contains centre %d, corner %d\n", CGPathContainsPoint(e, NULL, CGPointMake(12, 21), false),
           CGPathContainsPoint(e, NULL, CGPointMake(10.2, 20.2), false));
    CGAffineTransform back = CGAffineTransformMakeTranslation(-10, -20);
    printf("contains with a transform: %d\n", CGPathContainsPoint(e, &back, CGPointMake(2, 1), false));
    CGPathRelease(e);

    /* A curve whose control points stick out: the two bounding boxes differ. */
    CGMutablePathRef c = CGPathCreateMutable();
    CGPathMoveToPoint(c, NULL, 0, 0);
    CGPathAddCurveToPoint(c, NULL, 0, 4, 4, 4, 4, 0);
    rect("curve with control points", CGPathGetBoundingBox(c));
    rect("curve itself", CGPathGetPathBoundingBox(c));
    CGPathAddQuadCurveToPoint(c, NULL, 6, -4, 8, 0);
    rect("with a quadratic curve", CGPathGetPathBoundingBox(c));
    CGPoint cp = CGPathGetCurrentPoint(c);
    printf("current point (%g, %g)\n", cp.x, cp.y);
    CGPathCloseSubpath(c);
    cp = CGPathGetCurrentPoint(c);
    printf("after closing (%g, %g)\n", cp.x, cp.y);
    CGPathRelease(c);

    /* Arcs: cubic curves of at most a quarter turn. */
    double pi = 3.14159265358979323846;
    CGMutablePathRef a = CGPathCreateMutable();
    CGPathAddArc(a, NULL, 0, 0, 10, 0, pi / 2, false);
    CGPoint q = end_of(a);
    printf("quarter arc: %d elements, ends at (%.3f, %.3f)\n", elements(a, 0), q.x, q.y);
    CGPathRelease(a);
    a = CGPathCreateMutable();
    CGPathAddArc(a, NULL, 0, 0, 10, 0, pi / 2, true);
    q = end_of(a);
    printf("the other way: %d elements, ends at (%.3f, %.3f)\n", elements(a, 0), q.x, q.y);
    rect("its bounding box", CGPathGetPathBoundingBox(a));
    CGPathRelease(a);
    a = CGPathCreateMutable();
    CGPathAddArc(a, NULL, 0, 0, 1, 0, 2 * pi, false);
    printf("full circle: %d elements\n", elements(a, 0));
    CGPathRelease(a);
    a = CGPathCreateMutable();
    CGPathAddArc(a, NULL, 0, 0, 1, 0, 7 * pi, false);
    printf("more than a turn: %d elements\n", elements(a, 0));
    CGPathRelease(a);
    a = CGPathCreateMutable();
    CGPathMoveToPoint(a, NULL, -5, 0);
    CGPathAddRelativeArc(a, NULL, 0, 0, 2, pi, -pi / 2);
    q = end_of(a);
    printf("relative arc after a move: %d elements, ends at (%.3f, %.3f)\n", elements(a, 0), q.x, q.y);
    CGPathRelease(a);

    /* A tangent arc rounding a right-angled corner. */
    a = CGPathCreateMutable();
    CGPathMoveToPoint(a, NULL, 0, 0);
    CGPathAddArcToPoint(a, NULL, 10, 0, 10, 10, 2);
    q = end_of(a);
    printf("arc to point: %d elements, ends at (%.3f, %.3f)\n", elements(a, 0), q.x, q.y);
    CGPathAddArcToPoint(a, NULL, 10, 20, 10, 30, 2);
    q = end_of(a);
    printf("collinear: a line to (%.3f, %.3f)\n", q.x, q.y);
    CGPathRelease(a);

    CGPathRef rr = CGPathCreateWithRoundedRect(CGRectMake(0, 0, 10, 6), 2, 1, NULL);
    printf("rounded rect: %d elements", elements(rr, 0));
    rect(", box", CGPathGetPathBoundingBox(rr));
    printf("corner point inside %d, just inside the rounding %d\n", CGPathContainsPoint(rr, NULL, CGPointMake(0.1, 0.1), false),
           CGPathContainsPoint(rr, NULL, CGPointMake(1, 0.5), false));
    CGPathRelease(rr);
    printf("corners too large: NULL %d\n", CGPathCreateWithRoundedRect(CGRectMake(0, 0, 4, 4), 3, 1, NULL) == NULL);

    /* Winding and even-odd: two squares drawn the same way round. */
    CGMutablePathRef w = CGPathCreateMutable();
    CGPathAddRect(w, NULL, CGRectMake(0, 0, 10, 10));
    CGPathAddRect(w, NULL, CGRectMake(3, 3, 4, 4));
    printf("nested squares: winding %d, even-odd %d, outside %d\n", CGPathContainsPoint(w, NULL, CGPointMake(5, 5), false),
           CGPathContainsPoint(w, NULL, CGPointMake(5, 5), true), CGPathContainsPoint(w, NULL, CGPointMake(11, 5), false));

    CGPathRef copy = CGPathCreateCopy(w);
    printf("copy equal %d, same object %d\n", CGPathEqualToPath(w, copy), w == (CGMutablePathRef)copy);
    CGPathMoveToPoint((CGMutablePathRef)copy, NULL, 1, 1);
    printf("an immutable copy is not changed: %d elements\n", elements(copy, 0));
    CGPathRef moved = CGPathCreateCopyByTransformingPath(w, &t);
    rect("moved copy", CGPathGetBoundingBox(moved));
    printf("moved copy equal %d\n", CGPathEqualToPath(w, moved));
    CGMutablePathRef both = CGPathCreateMutableCopy(w);
    CGPathAddPath(both, &t, w);
    printf("with itself added, moved: %d elements", elements(both, 0));
    rect(", box", CGPathGetBoundingBox(both));
    CGPathRelease(both);
    CGPathRelease(moved);
    CGPathRelease(copy);
    CGPathRelease(w);

    CGMutablePathRef l = CGPathCreateMutable();
    CGPathAddLineToPoint(l, NULL, 5, 5);
    printf("line with no current point: %d elements\n", elements(l, 0));
    CGPoint pts[3] = {{0, 0}, {2, 0}, {2, 2}};
    CGPathAddLines(l, NULL, pts, 3);
    CGRect rects[2] = {{{0, 0}, {1, 1}}, {{5, 5}, {1, 1}}};
    CGPathAddRects(l, NULL, rects, 2);
    printf("lines and rects:");
    count_only(l);
    CGPathRelease(l);
}

static void context_paths(void) {
    printf("-- the context's path\n");
    CGContextRef c = gray(8, 8);
    printf("empty at first %d\n", CGContextIsPathEmpty(c));
    CGContextTranslateCTM(c, 2, 2);
    CGContextMoveToPoint(c, 0, 0);
    CGContextAddLineToPoint(c, 4, 0);
    CGContextTranslateCTM(c, 1, 0);   /* later CTM changes do not move points already added */
    CGPoint q = CGContextGetPathCurrentPoint(c);
    printf("current point in the new user space: (%g, %g)\n", q.x, q.y);
    CGContextAddLineToPoint(c, 3, 3);
    CGContextClosePath(c);
    CGPathRef p = CGContextCopyPath(c);
    printf("copied in user space:");
    count_only(p);
    CGPathRelease(p);
    rect("bounding box", CGContextGetPathBoundingBox(c));
    printf("contains (2, 1) %d, (0, 3) %d\n", CGContextPathContainsPoint(c, CGPointMake(2, 1), kCGPathFill),
           CGContextPathContainsPoint(c, CGPointMake(0, 3), kCGPathFill));
    CGContextSetLineWidth(c, 2);
    printf("on its stroke (-1, -1) %d, (1, 1) %d\n", CGContextPathContainsPoint(c, CGPointMake(-1, -1), kCGPathStroke),
           CGContextPathContainsPoint(c, CGPointMake(1, 1), kCGPathStroke));
    CGContextSetGrayFillColor(c, 1, 1);
    CGContextFillPath(c);
    printf("filled triangle, path empty after %d:\n", CGContextIsPathEmpty(c));
    dump(c);
    printf("copy of an empty path is NULL: %d\n", CGContextCopyPath(c) == NULL);
    rect("empty path's box is null", CGContextGetPathBoundingBox(c));
    CGContextRelease(c);
}

static void strokes(void) {
    printf("-- strokes\n");
    CGContextRef c = gray(12, 6);
    CGContextSetGrayStrokeColor(c, 1, 1);
    CGContextStrokeRect(c, CGRectMake(1.5, 1.5, 9, 3));
    printf("rectangle outline, width 1 on pixel centres:\n");
    dump(c);
    CGContextRelease(c);

    c = gray(12, 4);
    CGContextSetGrayStrokeColor(c, 1, 1);
    CGContextSetLineWidth(c, 2);
    CGContextMoveToPoint(c, 2, 2);
    CGContextAddLineToPoint(c, 10, 2);
    CGContextStrokePath(c);
    printf("butt caps, width 2:\n");
    dump(c);
    CGContextClearRect(c, CGRectMake(0, 0, 12, 4));
    CGContextSetLineCap(c, kCGLineCapSquare);
    CGContextMoveToPoint(c, 2, 2);
    CGContextAddLineToPoint(c, 10, 2);
    CGContextStrokePath(c);
    printf("square caps reach one more pixel each way:\n");
    dump(c);
    CGContextClearRect(c, CGRectMake(0, 0, 12, 4));
    CGContextSetLineCap(c, kCGLineCapButt);
    CGFloat dash[2] = {2, 1};
    CGContextSetLineDash(c, 0, dash, 2);
    CGContextMoveToPoint(c, 0, 2);
    CGContextAddLineToPoint(c, 12, 2);
    CGContextStrokePath(c);
    printf("dashed 2 on, 1 off:\n");
    dump(c);
    CGContextClearRect(c, CGRectMake(0, 0, 12, 4));
    CGContextSetLineDash(c, 1, dash, 2);
    CGContextMoveToPoint(c, 0, 2);
    CGContextAddLineToPoint(c, 12, 2);
    CGContextStrokePath(c);
    printf("phase 1:\n");
    dump(c);
    CGFloat bad[2] = {1, -1};
    CGContextSetLineDash(c, 0, bad, 2);
    CGFloat zero[2] = {0, 0};
    CGContextSetLineDash(c, 0, zero, 2);
    CGContextSetLineDash(c, 0, NULL, 0);
    CGContextClearRect(c, CGRectMake(0, 0, 12, 4));
    CGContextScaleCTM(c, 2, 1);   /* line width is in user space */
    CGContextSetLineWidth(c, 1);
    CGContextMoveToPoint(c, 3, 0);
    CGContextAddLineToPoint(c, 3, 4);
    CGContextStrokePath(c);
    printf("solid again, a vertical line 1 wide scaled 2 across:\n");
    dump(c);
    CGContextRelease(c);

    c = gray(8, 4);
    CGContextSetGrayStrokeColor(c, 1, 1);
    CGContextSetLineWidth(c, 0);
    CGContextMoveToPoint(c, 0, 1.5);
    CGContextAddLineToPoint(c, 8, 1.5);
    CGContextStrokePath(c);
    printf("width 0: one device pixel\n");
    dump(c);
    CGContextSetLineWidth(c, -3);
    CGContextSetGrayStrokeColor(c, 0.5, 1);
    CGPoint seg[4] = {{0.5, 0}, {0.5, 4}, {7.5, 0}, {7.5, 4}};
    CGContextStrokeLineSegments(c, seg, 4);
    printf("a negative width is ignored (still 0); two segments:\n");
    dump(c);
    CGContextRelease(c);

    /* A sharp corner: mitred, then bevelled with a low miter limit. */
    c = gray(12, 12);
    CGContextSetGrayStrokeColor(c, 1, 1);
    CGContextSetLineWidth(c, 4);
    CGContextMoveToPoint(c, 2, 2);
    CGContextAddLineToPoint(c, 6, 9);
    CGContextAddLineToPoint(c, 10, 2);
    CGContextStrokePath(c);
    int mitre = at(c, 6, 11);
    CGContextClearRect(c, CGRectMake(0, 0, 12, 12));
    CGContextSetMiterLimit(c, 1);
    CGContextMoveToPoint(c, 2, 2);
    CGContextAddLineToPoint(c, 6, 9);
    CGContextAddLineToPoint(c, 10, 2);
    CGContextStrokePath(c);
    printf("corner tip covered: mitred %d, over the miter limit %d\n", mitre != 0, at(c, 6, 11) != 0);
    CGContextClearRect(c, CGRectMake(0, 0, 12, 12));
    CGContextSetLineJoin(c, kCGLineJoinRound);
    CGContextSetMiterLimit(c, 10);
    CGContextMoveToPoint(c, 2, 2);
    CGContextAddLineToPoint(c, 6, 9);
    CGContextAddLineToPoint(c, 10, 2);
    CGContextStrokePath(c);
    printf("round join tip covered %d\n", at(c, 6, 11) != 0);
    CGContextRelease(c);

    c = gray(10, 10);
    CGContextSetGrayStrokeColor(c, 1, 1);
    CGContextStrokeEllipseInRect(c, CGRectMake(1.5, 1.5, 7, 7));
    printf("stroked circle: centre %d, edge %d\n", at(c, 5, 5), at(c, 1, 5));
    CGContextStrokeRectWithWidth(c, CGRectMake(0, 0, 10, 10), 2);
    printf("rect with width 2: border %d %d, then width is 1 again: ", at(c, 0, 0), at(c, 9, 9));
    CGContextClearRect(c, CGRectMake(0, 0, 10, 10));
    CGContextStrokeRect(c, CGRectMake(5, 5, 0, 0));
    CGContextMoveToPoint(c, 0, 5);
    CGContextAddLineToPoint(c, 10, 5);
    CGContextStrokePath(c);
    printf("rows %d %d %d\n", at(c, 3, 4) != 0, at(c, 3, 5) != 0, at(c, 3, 6) != 0);
    CGContextRelease(c);
}

static void fills(void) {
    printf("-- fill rules\n");
    CGContextRef c = gray(10, 10);
    CGContextSetGrayFillColor(c, 1, 1);
    CGContextAddRect(c, CGRectMake(1, 1, 8, 8));
    CGContextAddRect(c, CGRectMake(3, 3, 4, 4));
    CGContextFillPath(c);
    printf("winding: hole filled %d\n", at(c, 5, 5) != 0);
    CGContextClearRect(c, CGRectMake(0, 0, 10, 10));
    CGContextAddRect(c, CGRectMake(1, 1, 8, 8));
    CGContextAddRect(c, CGRectMake(3, 3, 4, 4));
    CGContextEOFillPath(c);
    printf("even-odd:\n");
    dump(c);
    CGContextClearRect(c, CGRectMake(0, 0, 10, 10));
    CGContextSetGrayStrokeColor(c, 0.5, 1);
    CGContextSetLineWidth(c, 2);
    CGContextAddRect(c, CGRectMake(2, 2, 6, 6));
    CGContextDrawPath(c, kCGPathFillStroke);
    printf("fill then stroke: inside %d, stroke over the fill %d, stroke outside %d, beyond %d, empty after %d\n", at(c, 4, 4), at(c, 2, 4),
           at(c, 1, 4), at(c, 0, 4), CGContextIsPathEmpty(c));
    CGContextRelease(c);
}

static void clips(void) {
    printf("-- clipping\n");
    CGContextRef c = gray(10, 6);
    rect("no clip: the whole bitmap", CGContextGetClipBoundingBox(c));
    CGContextSaveGState(c);
    CGContextClipToRect(c, CGRectMake(2, 1, 4, 3));
    rect("clipped", CGContextGetClipBoundingBox(c));
    CGContextTranslateCTM(c, 1, 1);
    rect("in a moved user space", CGContextGetClipBoundingBox(c));
    CGContextClipToRect(c, CGRectMake(2, 0, 10, 10));
    rect("intersected", CGContextGetClipBoundingBox(c));
    CGContextSetGrayFillColor(c, 1, 1);
    CGContextFillRect(c, CGRectMake(-5, -5, 20, 20));
    printf("filled through the clip:\n");
    dump(c);
    CGContextRestoreGState(c);
    rect("restored", CGContextGetClipBoundingBox(c));
    CGContextClearRect(c, CGRectMake(0, 0, 10, 6));

    CGContextSaveGState(c);
    CGContextAddEllipseInRect(c, CGRectMake(0, 0, 10, 6));
    CGContextAddRect(c, CGRectMake(3, 2, 4, 2));
    CGContextEOClip(c);
    printf("clipping empties the path: %d\n", CGContextIsPathEmpty(c));
    CGContextSetGrayFillColor(c, 0.5, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 10, 6));
    printf("even-odd clip, an ellipse with a hole:\n");
    dump(c);
    CGContextRestoreGState(c);

    CGContextSaveGState(c);
    CGRect two[2] = {{{0, 0}, {2, 6}}, {{8, 0}, {2, 6}}};
    CGContextClipToRects(c, two, 2);
    CGContextClearRect(c, CGRectMake(0, 0, 10, 6));
    CGContextSetGrayFillColor(c, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 10, 6));
    printf("two rectangles: left %d, middle %d, right %d\n", at(c, 1, 3), at(c, 5, 3), at(c, 9, 3));
    CGContextClipToRect(c, CGRectMake(4, 0, 2, 6));
    rect("nothing left", CGContextGetClipBoundingBox(c));
    CGContextRestoreGState(c);
    CGContextRelease(c);
}

static void colors(void) {
    printf("-- colours\n");
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[4] = {0.25, 0.5, 1.5, 0.75};
    CGColorRef col = CGColorCreate(rgb, comps);
    const CGFloat *got = CGColorGetComponents(col);
    printf("colour: %zu components %g %g %g %g, alpha %g, rgb space %d\n", CGColorGetNumberOfComponents(col), got[0], got[1],
           got[2], got[3], CGColorGetAlpha(col), CGColorSpaceGetModel(CGColorGetColorSpace(col)) == kCGColorSpaceModelRGB);
    CGColorRef half = CGColorCreateCopyWithAlpha(col, 0.5);
    CGColorRef same = CGColorCreateCopy(col);
    printf("copy equal %d, with other alpha equal %d (alpha %g), CFEqual %d\n", CGColorEqualToColor(col, same),
           CGColorEqualToColor(col, half), CGColorGetAlpha(half), CFEqual(col, same));
    CGColorRef g = CGColorCreateGenericGray(0.5, 1);
    printf("generic gray: %zu components, model %d\n", CGColorGetNumberOfComponents(g), CGColorSpaceGetModel(CGColorGetColorSpace(g)));
    CGColorRef white = CGColorGetConstantColor(kCGColorWhite);
    CGColorRef clear = CGColorGetConstantColor(kCGColorClear);
    printf("constant white %g/%g, clear alpha %g, same object twice %d, unknown name NULL %d\n", CGColorGetComponents(white)[0],
           CGColorGetAlpha(white), CGColorGetAlpha(clear), white == CGColorGetConstantColor(kCGColorWhite),
           CGColorGetConstantColor(CFSTR("kCGColorPink")) == NULL);
    CGColorRef cmyk = CGColorCreateGenericCMYK(0, 1, 1, 0, 1);
    printf("cmyk: %zu components, model %d\n", CGColorGetNumberOfComponents(cmyk), CGColorSpaceGetModel(CGColorGetColorSpace(cmyk)));

    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CFStringRef name = CGColorSpaceCopyName(srgb);
    printf("sRGB by name: model %d, name kept %d, gray by name %d, unknown NULL %d\n", CGColorSpaceGetModel(srgb),
           CFEqual(name, kCGColorSpaceSRGB), CGColorSpaceGetModel(CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2)),
           CGColorSpaceCreateWithName(CFSTR("kCGColorSpaceNoSuchThing")) == NULL);
    CFRelease(name);
    printf("device RGB has no name: %d; CMYK has %zu components\n", CGColorSpaceCopyName(rgb) == NULL,
           CGColorSpaceGetNumberOfComponents(CGColorSpaceCreateDeviceCMYK()));
    CGColorSpaceRef cm = CGColorSpaceCreateDeviceCMYK();
    printf("a CMYK bitmap context is refused: %d\n", CGBitmapContextCreate(NULL, 2, 2, 8, 0, cm, kCGImageAlphaNone) == NULL);
    CGColorSpaceRelease(cm);

    CGContextRef c = CGBitmapContextCreate(NULL, 4, 1, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    unsigned char *px = CGBitmapContextGetData(c);
    CGContextSetFillColorWithColor(c, col);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    CGContextSetCMYKFillColor(c, 0, 1, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(1, 0, 1, 1));
    CGContextSetFillColorSpace(c, CGColorGetColorSpace(g));
    CGContextFillRect(c, CGRectMake(2, 0, 1, 1));
    CGFloat graycomps[2] = {0.5, 1};
    CGContextSetFillColor(c, graycomps);
    CGContextFillRect(c, CGRectMake(3, 0, 1, 1));
    printf("pixels: colour (clamped) %d %d %d %d, cmyk red %d %d %d, a new space's black %d %d %d %d, gray components %d %d %d\n",
           px[0], px[1], px[2], px[3], px[4], px[5], px[6], px[8], px[9], px[10], px[11], px[12], px[13], px[14]);
    CGContextSetStrokeColorWithColor(c, NULL);
    CGContextRelease(c);
    CGColorRelease(cmyk);
    CGColorRelease(g);
    CGColorRelease(same);
    CGColorRelease(half);
    CGColorRelease(col);
    CGColorSpaceRelease(srgb);
    CGColorSpaceRelease(rgb);
}

static void gradients(void) {
    printf("-- gradients\n");
    CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
    CGFloat comps[4] = {0, 1, 1, 1};   /* black to white */
    CGGradientRef g = CGGradientCreateWithColorComponents(gs, comps, NULL, 2);
    printf("type %d\n", CFGetTypeID(g) == CGGradientGetTypeID());
    CGContextRef c = gray(10, 1);
    CGContextDrawLinearGradient(c, g, CGPointMake(2, 0), CGPointMake(8, 0), 0);
    printf("linear, not extended:");
    for (int x = 0; x < 10; x++) printf(" %d", at(c, x, 0));
    printf("\n");
    CGContextClearRect(c, CGRectMake(0, 0, 10, 1));
    CGContextDrawLinearGradient(c, g, CGPointMake(2, 0), CGPointMake(8, 0), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    printf("extended both ways:");
    for (int x = 0; x < 10; x++) printf(" %d", at(c, x, 0));
    printf("\n");
    CGContextSetGrayFillColor(c, 0.5, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 10, 1));
    CGContextDrawLinearGradient(c, g, CGPointMake(2, 0), CGPointMake(8, 0), kCGGradientDrawsAfterEndLocation);
    printf("after the end only (gray 128 underneath):");
    for (int x = 0; x < 10; x++) printf(" %d", at(c, x, 0));
    printf("\n");
    CGContextFillRect(c, CGRectMake(0, 0, 10, 1));
    CGContextDrawLinearGradient(c, g, CGPointMake(2, 0), CGPointMake(8, 0), kCGGradientDrawsBeforeStartLocation);
    printf("before the start only:");
    for (int x = 0; x < 10; x++) printf(" %d", at(c, x, 0));
    printf("\n");
    CGContextRelease(c);

    c = gray(9, 9);
    CGContextDrawRadialGradient(c, g, CGPointMake(4.5, 4.5), 0, CGPointMake(4.5, 4.5), 4, 0);
    printf("radial: centre %d, half way %d, three quarters %d, outside %d, symmetric %d\n", at(c, 4, 4), at(c, 6, 4), at(c, 7, 4),
           at(c, 0, 0), at(c, 2, 4) == at(c, 6, 4) && at(c, 4, 2) == at(c, 4, 6));
    CGContextDrawRadialGradient(c, g, CGPointMake(4.5, 4.5), 0, CGPointMake(4.5, 4.5), 4, kCGGradientDrawsAfterEndLocation);
    printf("extended after the end: corner %d\n", at(c, 0, 0));
    CGContextRelease(c);

    /* Through the clip, with the global alpha. */
    c = gray(10, 1);
    CGContextClipToRect(c, CGRectMake(0, 0, 5, 1));
    CGContextSetAlpha(c, 0.5);
    CGContextDrawLinearGradient(c, g, CGPointMake(0, 0), CGPointMake(10, 0), 0);
    printf("clipped, half alpha:");
    for (int x = 0; x < 10; x++) printf(" %d", at(c, x, 0));
    printf("\n");
    CGContextRelease(c);

    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
    CGColorRef blue = CGColorCreateGenericRGB(0, 0, 1, 1);
    const void *cs[2] = {red, blue};
    CFArrayRef arr = CFArrayCreate(NULL, cs, 2, &kCFTypeArrayCallBacks);
    CGFloat locs[2] = {0, 1};
    CGGradientRef g2 = CGGradientCreateWithColors(NULL, arr, locs);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef rc = CGBitmapContextCreate(NULL, 3, 1, 8, 0, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextDrawLinearGradient(rc, g2, CGPointMake(0.5, 0), CGPointMake(2.5, 0),
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    unsigned char *p = CGBitmapContextGetData(rc);
    printf("from CGColors, BGRA: %d %d %d %d | %d %d %d %d | %d %d %d %d\n", p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8],
           p[9], p[10], p[11]);
    const void *bad[1] = {CFSTR("not a colour")};
    CFArrayRef badarr = CFArrayCreate(NULL, bad, 1, &kCFTypeArrayCallBacks);
    printf("a non-colour in the array gives NULL: %d\n", CGGradientCreateWithColors(NULL, badarr, NULL) == NULL);
    printf("no stops gives NULL: %d\n", CGGradientCreateWithColorComponents(gs, comps, NULL, 0) == NULL);
    CFRelease(badarr);
    CGContextRelease(rc);
    CGColorSpaceRelease(rgb);
    CGGradientRelease(g2);
    CFRelease(arr);
    CGColorRelease(red);
    CGColorRelease(blue);
    CGGradientRelease(g);
    CGColorSpaceRelease(gs);
}

static void antialiased(void) {
    printf("-- antialiasing and alpha\n");
    CGContextRef c = gray(8, 3);
    CGContextSetShouldAntialias(c, true);
    CGContextSetGrayStrokeColor(c, 1, 1);
    CGContextMoveToPoint(c, 0, 1);   /* on a pixel boundary: two half-covered rows */
    CGContextAddLineToPoint(c, 8, 1);
    CGContextStrokePath(c);
    printf("width 1 between two rows: %d %d %d\n", at(c, 3, 0), at(c, 3, 1), at(c, 3, 2));
    CGContextClearRect(c, CGRectMake(0, 0, 8, 3));
    CGContextSetAlpha(c, 0.5);
    CGContextMoveToPoint(c, 0, 1.5);
    CGContextAddLineToPoint(c, 8, 1.5);
    CGContextStrokePath(c);
    printf("on a row's centre at half alpha: %d %d %d\n", at(c, 3, 0), at(c, 3, 1), at(c, 3, 2));
    CGContextRelease(c);

    /* An RGBA bitmap in memory order is drawn through a copy; bytes the
     * program changes between calls are kept. */
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    c = CGBitmapContextCreate(NULL, 2, 1, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    unsigned char *p = CGBitmapContextGetData(c);
    p[4] = 10; p[5] = 20; p[6] = 30; p[7] = 255;
    CGContextSetRGBStrokeColor(c, 0, 1, 0, 1);
    CGContextSetLineWidth(c, 1);
    CGContextMoveToPoint(c, 0.5, 0);
    CGContextAddLineToPoint(c, 0.5, 1);
    CGContextStrokePath(c);
    printf("stroke in an RGBA bitmap: %d %d %d %d, the program's pixel kept: %d %d %d %d\n", p[0], p[1], p[2], p[3], p[4], p[5],
           p[6], p[7]);
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
}

/* A path turning the other way (negative winding) still contains its
 * inside under the winding rule; CMYK with black. */
static void more(void) {
    printf("-- winding and CMYK black\n");
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, 0, 0);
    CGPathAddLineToPoint(p, NULL, 0, 4);
    CGPathAddLineToPoint(p, NULL, 4, 4);
    CGPathAddLineToPoint(p, NULL, 4, 0);
    CGPathCloseSubpath(p);
    printf("clockwise square contains its centre: winding %d, even-odd %d\n", CGPathContainsPoint(p, NULL, CGPointMake(2, 2), false),
           CGPathContainsPoint(p, NULL, CGPointMake(2, 2), true));
    CGContextRef c = gray(4, 4);
    CGContextSetGrayFillColor(c, 1, 1);
    CGContextAddPath(c, p);
    CGContextFillPath(c);
    printf("filled: centre %d\n", at(c, 2, 2));
    CGContextRelease(c);
    CGPathRelease(p);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    c = CGBitmapContextCreate(NULL, 1, 1, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    CGContextSetCMYKFillColor(c, 0, 1, 1, 0.5, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    unsigned char *px = CGBitmapContextGetData(c);
    printf("cmyk 0 1 1 0.5: %d %d %d %d\n", px[0], px[1], px[2], px[3]);
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
}

int main(void) {
    paths();
    context_paths();
    strokes();
    fills();
    clips();
    colors();
    gradients();
    antialiased();
    more();
    return 0;
}
