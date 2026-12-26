/* CoreGraphics geometry and bitmap contexts (docs/FRAMEWORKS.md §6). */
#include <CoreGraphics/CoreGraphics.h>

int printf(const char *, ...);

static void rect(const char *label, CGRect r) {
    printf("%s: {%g, %g, %g, %g}\n", label, r.origin.x, r.origin.y, r.size.width, r.size.height);
}

/* One character per pixel: the red (or gray) value's top hex digit. */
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

int main(void) {
    CGRect r = CGRectMake(10, 20, -4, 6);
    rect("standardized", CGRectStandardize(r));
    printf("min/max x %g %g, mid y %g, width %g\n", CGRectGetMinX(r), CGRectGetMaxX(r), CGRectGetMidY(r), CGRectGetWidth(r));
    CGRect a = CGRectMake(0, 0, 10, 10), b = CGRectMake(5, 5, 10, 10), c = CGRectMake(10, 0, 5, 5);
    rect("intersection", CGRectIntersection(a, b));
    rect("union", CGRectUnion(a, b));
    printf("touching edges intersect: %d, null: %d\n", CGRectIntersectsRect(a, c), CGRectIsNull(CGRectIntersection(a, c)));
    printf("contains (0,0) %d (10,10) %d (9.5,9.5) %d\n", CGRectContainsPoint(a, CGPointMake(0, 0)),
           CGRectContainsPoint(a, CGPointMake(10, 10)), CGRectContainsPoint(a, CGPointMake(9.5, 9.5)));
    rect("inset", CGRectInset(a, 2, 3));
    printf("inset too far is null: %d\n", CGRectIsNull(CGRectInset(a, 6, 0)));
    rect("integral", CGRectIntegral(CGRectMake(0.5, 1.2, 2.2, 2.9)));
    CGRect slice, rest;
    CGRectDivide(a, &slice, &rest, 3, CGRectMaxXEdge);
    rect("slice", slice);
    rect("remainder", rest);
    printf("null %d empty %d infinite %d zero-empty %d\n", CGRectIsNull(CGRectNull), CGRectIsEmpty(CGRectNull),
           CGRectIsInfinite(CGRectInfinite), CGRectIsEmpty(CGRectZero));
    rect("union with null", CGRectUnion(CGRectNull, b));

    CGAffineTransform t = CGAffineTransformMakeTranslation(10, 20);
    t = CGAffineTransformScale(t, 2, 3);
    CGPoint p = CGPointApplyAffineTransform(CGPointMake(1, 1), t);
    printf("translate then scale: (%g, %g)\n", p.x, p.y);
    CGAffineTransform rot = CGAffineTransformMakeRotation(3.14159265358979323846 / 2);
    CGPoint q = CGPointApplyAffineTransform(CGPointMake(1, 0), rot);
    printf("rotate 90: (%.3f, %.3f)\n", q.x, q.y);
    CGAffineTransform inv = CGAffineTransformInvert(t);
    CGPoint back = CGPointApplyAffineTransform(p, inv);
    printf("inverse: (%g, %g), identity after concat: %d\n", back.x, back.y,
           CGAffineTransformIsIdentity(CGAffineTransformConcat(t, inv)));
    CGAffineTransform singular = CGAffineTransformMakeScale(0, 1);
    printf("singular inverse unchanged: %d\n", CGAffineTransformEqualToTransform(CGAffineTransformInvert(singular), singular));
    rect("rect through rotation", CGRectApplyAffineTransform(CGRectMake(0, 0, 2, 1), rot));
    printf("identity constant: %d\n", CGAffineTransformIsIdentity(CGAffineTransformIdentity));

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    printf("rgb: model %d components %zu\n", CGColorSpaceGetModel(rgb), CGColorSpaceGetNumberOfComponents(rgb));
    CGContextRef ctx = CGBitmapContextCreate(NULL, 8, 4, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    printf("context: %zux%zu, %zu bytes per row, %zu bits per pixel, alpha info %u\n", CGBitmapContextGetWidth(ctx),
           CGBitmapContextGetHeight(ctx), CGBitmapContextGetBytesPerRow(ctx), CGBitmapContextGetBitsPerPixel(ctx),
           CGBitmapContextGetAlphaInfo(ctx));
    CGContextSetRGBFillColor(ctx, 1, 0, 0, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 4, 2));   /* bottom-left quarter */
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, 4, 2);
    CGContextSetRGBFillColor(ctx, 0.5, 0, 0, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 4, 2));   /* top-right quarter */
    CGContextRestoreGState(ctx);
    CGContextFillRect(ctx, CGRectMake(7, 3, 1, 1));   /* red again after restore */
    printf("red channel:\n");
    dump(ctx);
    unsigned char *px = CGBitmapContextGetData(ctx);
    size_t row = CGBitmapContextGetBytesPerRow(ctx);
    unsigned char *bl = px + 3 * row;   /* bottom-left pixel */
    printf("bottom-left RGBA %d %d %d %d\n", bl[0], bl[1], bl[2], bl[3]);
    CGContextSetRGBFillColor(ctx, 0, 0, 1, 0.5);
    CGContextFillRect(ctx, CGRectMake(0, 0, 1, 1));
    printf("half blue over red: %d %d %d %d\n", bl[0], bl[1], bl[2], bl[3]);
    CGContextClearRect(ctx, CGRectMake(0, 0, 1, 1));
    printf("cleared: %d %d %d %d\n", bl[0], bl[1], bl[2], bl[3]);
    CGContextRelease(ctx);

    CGContextRef bgra = CGBitmapContextCreate(NULL, 1, 1, 8, 0, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextSetRGBFillColor(bgra, 1, 0.5, 0, 1);
    CGContextFillRect(bgra, CGRectMake(0, 0, 1, 1));
    unsigned char *o = CGBitmapContextGetData(bgra);
    printf("little-endian ARGB bytes: %d %d %d %d\n", o[0], o[1], o[2], o[3]);
    CGContextRelease(bgra);

    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef g = CGBitmapContextCreate(NULL, 12, 8, 8, 0, gray, kCGImageAlphaNone);
    /* Without antialiasing a pixel is covered when its centre is inside. */
    CGContextSetShouldAntialias(g, false);
    CGContextSetGrayFillColor(g, 1, 1);
    CGContextFillEllipseInRect(g, CGRectMake(0, 0, 12, 8));
    printf("ellipse:\n");
    dump(g);
    CGContextSetGrayFillColor(g, 0.5, 1);
    CGContextTranslateCTM(g, 6, 4);
    CGContextRotateCTM(g, 3.14159265358979323846 / 4);
    CGContextFillRect(g, CGRectMake(-2, -2, 4, 4));
    printf("rotated square:\n");
    dump(g);
    CGContextRelease(g);

    /* Antialiased (the default): edge pixels are partly covered. */
    CGContextRef aa = CGBitmapContextCreate(NULL, 12, 8, 8, 0, gray, kCGImageAlphaNone);
    CGContextSetGrayFillColor(aa, 1, 1);
    CGContextFillEllipseInRect(aa, CGRectMake(0, 0, 12, 8));
    CGContextFillRect(aa, CGRectMake(0.5, 0, 1, 1));
    printf("antialiased ellipse and half-covered pixels:\n");
    dump(aa);
    unsigned char *ap = CGBitmapContextGetData(aa);
    size_t arow = CGBitmapContextGetBytesPerRow(aa);
    printf("bottom row, first three pixels: %d %d %d\n", ap[7 * arow], ap[7 * arow + 1], ap[7 * arow + 2]);
    CGContextSaveGState(aa);
    CGContextSetShouldAntialias(aa, false);
    CGContextRestoreGState(aa);
    CGContextFillRect(aa, CGRectMake(10.5, 0, 1, 1));
    printf("antialiasing restored: %d %d\n", ap[7 * arow + 10], ap[7 * arow + 11]);
    CGContextRelease(aa);

    CGContextRef bad = CGBitmapContextCreate(NULL, 4, 4, 16, 0, rgb, kCGImageAlphaPremultipliedLast);
    printf("16 bits per component gives NULL: %d\n", bad == NULL);
    CGContextRef bad2 = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaNone);
    printf("RGB without alpha gives NULL: %d\n", bad2 == NULL);
    CGColorSpaceRelease(gray);
    CGColorSpaceRelease(rgb);
    return 0;
}
