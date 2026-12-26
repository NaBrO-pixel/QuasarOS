/* AppKit's drawing classes (docs/APPKIT.md A4): NSColor, NSColorSpace,
 * NSAppearance, NSAffineTransform, NSBezierPath, the NSRectFill
 * functions, NSImage and NSBitmapImageRep, NSGraphicsContext, and
 * Foundation's geometry functions. Pixels are read back from bitmaps
 * (y = 0 is the top row) and checked against values worked out by hand;
 * the negative cases are AppKit's documented exceptions and refusals. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }

/* An RGBA pixel of rep as "r,g,b,a" (premultiplied, 0-255). */
static const char *px(NSBitmapImageRep *rep, int x, int y) {
    static char buf[4][32];
    static int k;
    NSUInteger p[4] = {0, 0, 0, 0};
    [rep getPixel:p atX:x y:y];
    k = (k + 1) % 4;
    snprintf(buf[k], sizeof buf[k], "%lu,%lu,%lu,%lu", (unsigned long)p[0], (unsigned long)p[1], (unsigned long)p[2],
             (unsigned long)p[3]);
    return buf[k];
}

static NSBitmapImageRep *canvas(int w, int h) {
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4
                                                     hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace
                                                  bytesPerRow:0 bitsPerPixel:0];
}

static void colors(void) {
    printf("-- colours\n");
    NSColor *c = [NSColor colorWithRed:0.2 green:0.4 blue:0.6 alpha:0.5];
    printf("rgb %.2f %.2f %.2f %.2f, type %ld, space %s, components %ld\n", c.redComponent, c.greenComponent, c.blueComponent,
           c.alphaComponent, (long)c.type, s(c.colorSpaceName), (long)c.numberOfComponents);
    CGFloat h, sat, b, a;
    [[NSColor colorWithRed:1 green:0.5 blue:0 alpha:1] getHue:&h saturation:&sat brightness:&b alpha:&a];
    printf("orange hsb %.4f %.2f %.2f %.2f\n", h, sat, b, a);
    NSColor *fromHSB = [NSColor colorWithHue:h saturation:sat brightness:b alpha:a];
    printf("back to rgb %.2f %.2f %.2f\n", fromHSB.redComponent, fromHSB.greenComponent, fromHSB.blueComponent);
    printf("clamped %.2f %.2f\n", [NSColor colorWithRed:2 green:-1 blue:0 alpha:1].redComponent,
           [NSColor colorWithRed:2 green:-1 blue:0 alpha:1].greenComponent);
    NSColor *g = [NSColor colorWithWhite:0.25 alpha:1];
    printf("gray white %.2f, description %s\n", g.whiteComponent, s(g.description));
    printf("rgb description %s\n", s([NSColor redColor].description));
    printf("equal %d %d, hash equal %d, copy is itself %d\n", [c isEqual:[NSColor colorWithRed:0.2 green:0.4 blue:0.6 alpha:0.5]],
           [c isEqual:g], c.hash == [NSColor colorWithRed:0.2 green:0.4 blue:0.6 alpha:0.5].hash, [c copy] == c);
    NSColor *half = [[NSColor redColor] colorWithAlphaComponent:0.25];
    NSColor *mix = [[NSColor redColor] blendedColorWithFraction:0.5 ofColor:[NSColor blueColor]];
    printf("alpha %.2f, blend %.2f %.2f %.2f\n", half.alphaComponent, mix.redComponent, mix.greenComponent, mix.blueComponent);
    printf("gray in sRGB %.2f %.2f, red as gray %.4f\n", [g colorUsingColorSpace:[NSColorSpace sRGBColorSpace]].redComponent,
           [g colorUsingColorSpace:NSColorSpace.sRGBColorSpace].alphaComponent,
           [[NSColor redColor] colorUsingColorSpace:[NSColorSpace genericGrayColorSpace]].whiteComponent);
    printf("spaces: sRGB model %ld comps %ld, gray model %ld; named space %s\n", (long)NSColorSpace.sRGBColorSpace.colorSpaceModel,
           (long)NSColorSpace.sRGBColorSpace.numberOfColorComponents, (long)NSColorSpace.deviceGrayColorSpace.colorSpaceModel,
           s([[NSColor redColor] colorUsingColorSpaceName:@"NSNamedColorSpace"].description));
    printf("colorNamed %s\n", s([NSColor colorNamed:@"AccentColor"].description));

    /* Component accessors raise for a gray colour and a system colour. */
    @try {
        CGFloat r = g.redComponent;
        printf("no exception %g\n", r);
    } @catch (NSException *e) {
        printf("gray redComponent: %s\n", s(e.name));
    }
    @try {
        CGFloat w = c.whiteComponent;
        printf("no exception %g\n", w);
    } @catch (NSException *e) {
        printf("rgb whiteComponent: %s\n", s(e.name));
    }
    NSColor *label = [NSColor labelColor];
    @try {
        CGFloat r = label.redComponent;
        printf("no exception %g\n", r);
    } @catch (NSException *e) {
        printf("labelColor redComponent: %s, type %ld, %s\n", s(e.name), (long)label.type, s(label.description));
    }

    /* System colours follow the current appearance. */
    NSAppearance *light = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    NSAppearance *dark = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    printf("appearances %s %s, current %s, vibrant dark is dark %d\n", s(light.name), s(dark.name), s(NSAppearance.currentDrawingAppearance.name),
           [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark] == dark);
    NSColor *bg = [NSColor windowBackgroundColor];
    NSColor *l1 = [bg colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    __block NSColor *d1 = nil;
    [dark performAsCurrentDrawingAppearance:^{
      d1 = [bg colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    }];
    printf("windowBackgroundColor light %.0f %.0f %.0f, dark %.0f %.0f %.0f, back to %s\n", l1.redComponent * 255, l1.greenComponent * 255,
           l1.blueComponent * 255, d1.redComponent * 255, d1.greenComponent * 255, d1.blueComponent * 255,
           s(NSAppearance.currentDrawingAppearance.name));
    printf("best match %s, none %s\n", s([dark bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]),
           s([dark bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua ]]));
    printf("same object %d, label equal %d, tertiary alpha %.2f\n", [NSColor labelColor] == label, [label isEqual:[NSColor labelColor]],
           [NSColor tertiaryLabelColor].alphaComponent);
    printf("unknown appearance %s\n", s([NSAppearance appearanceNamed:@"NoSuchAppearance"].name));
    CGColorRef cg = [NSColor colorWithRed:0 green:1 blue:0 alpha:1].CGColor;
    printf("CGColor components %zu, green %.1f\n", CGColorGetNumberOfComponents(cg), CGColorGetComponents(cg)[1]);
    NSColor *back = [NSColor colorWithCGColor:cg];
    printf("from CGColor %.1f, nil for NULL %d\n", back.greenComponent, [NSColor colorWithCGColor:NULL] == nil);
}

static void transforms(void) {
    printf("-- transforms\n");
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:10 yBy:20];
    [t rotateByDegrees:90];
    NSPoint p = [t transformPoint:NSMakePoint(1, 0)];
    printf("translate then rotate (1,0) -> (%.1f, %.1f)\n", p.x, p.y);
    [t scaleBy:2];
    p = [t transformPoint:NSMakePoint(1, 0)];
    NSSize sz = [t transformSize:NSMakeSize(1, 0)];
    printf("then scale 2: (%.1f, %.1f), size (%.1f, %.1f)\n", p.x, p.y, sz.width, sz.height);
    NSAffineTransform *inv = [[NSAffineTransform alloc] initWithTransform:t];
    [inv invert];
    p = [inv transformPoint:p];
    printf("inverse gives back (%.1f, %.1f)\n", p.x, p.y);
    NSAffineTransform *a = [NSAffineTransform transform];
    [a translateXBy:5 yBy:0];
    NSAffineTransform *b = [NSAffineTransform transform];
    [b scaleBy:3];
    NSAffineTransform *ab = [a copy];
    [ab appendTransform:b];
    NSAffineTransform *ba = [a copy];
    [ba prependTransform:b];
    printf("append: (1,0) -> %.1f; prepend: %.1f\n", [ab transformPoint:NSMakePoint(1, 0)].x, [ba transformPoint:NSMakePoint(1, 0)].x);
    NSAffineTransformStruct m = ab.transformStruct;
    printf("struct %.1f %.1f %.1f %.1f %.1f %.1f\n", m.m11, m.m12, m.m21, m.m22, m.tX, m.tY);
    m.tY = 7;
    ab.transformStruct = m;
    printf("set struct: (0,0) -> (%.1f, %.1f), equal to copy %d, to a %d\n", [ab transformPoint:NSZeroPoint].x,
           [ab transformPoint:NSZeroPoint].y, [ab isEqual:[ab copy]], [ab isEqual:a]);
    NSAffineTransform *sing = [NSAffineTransform transform];
    [sing scaleXBy:0 yBy:1];
    [sing invert];
    printf("singular left as is: m11 %.1f; %s\n", sing.transformStruct.m11, s(a.description));
}

static void paths(void) {
    printf("-- paths\n");
    NSBezierPath *p = [NSBezierPath bezierPath];
    printf("empty %d, bounds %s, elements %ld\n", p.isEmpty, s(NSStringFromRect(p.bounds)), (long)p.elementCount);
    @try {
        [p lineToPoint:NSMakePoint(1, 1)];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("lineTo without a point: %s\n", s(e.name));
    }
    [p moveToPoint:NSMakePoint(0, 0)];
    [p lineToPoint:NSMakePoint(10, 0)];
    [p curveToPoint:NSMakePoint(10, 10) controlPoint1:NSMakePoint(15, 0) controlPoint2:NSMakePoint(15, 10)];
    [p relativeLineToPoint:NSMakePoint(-10, 0)];
    [p closePath];
    printf("elements %ld:", (long)p.elementCount);
    for (NSInteger i = 0; i < p.elementCount; i++) {
        NSPoint pts[3];
        NSBezierPathElement e = [p elementAtIndex:i associatedPoints:pts];
        printf(" %d", (int)e);
        if (e == NSBezierPathElementCurveTo) printf("(%g,%g %g,%g %g,%g)", pts[0].x, pts[0].y, pts[1].x, pts[1].y, pts[2].x, pts[2].y);
    }
    printf("\n");
    printf("bounds %s, control bounds %s, current (%g, %g)\n", s(NSStringFromRect(p.bounds)), s(NSStringFromRect(p.controlPointBounds)),
           p.currentPoint.x, p.currentPoint.y);
    printf("contains (5,5) %d, (14,5) %d, (-1,5) %d\n", [p containsPoint:NSMakePoint(5, 5)], [p containsPoint:NSMakePoint(14, 5)],
           [p containsPoint:NSMakePoint(-1, 5)]);
    @try {
        [p elementAtIndex:99];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("element 99: %s\n", s(e.name));
    }
    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(0, 0, 20, 20)];
    [ring appendBezierPathWithOvalInRect:NSMakeRect(5, 5, 10, 10)];
    printf("ring nonzero contains centre %d", [ring containsPoint:NSMakePoint(10, 10)]);
    ring.windingRule = NSWindingRuleEvenOdd;
    printf(", even-odd %d, rule %lu\n", [ring containsPoint:NSMakePoint(10, 10)], (unsigned long)ring.windingRule);
    NSBezierPath *rr = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, 0, 10, 10) xRadius:50 yRadius:50];
    printf("rounded with huge radii: bounds %s, contains corner %d, centre %d\n", s(NSStringFromRect(rr.bounds)),
           [rr containsPoint:NSMakePoint(0.5, 0.5)], [rr containsPoint:NSMakePoint(5, 5)]);
    NSBezierPath *arc = [NSBezierPath bezierPath];
    [arc appendBezierPathWithArcWithCenter:NSMakePoint(0, 0) radius:10 startAngle:0 endAngle:90];
    NSPoint end = arc.currentPoint;
    printf("arc 0..90 ends at (%.1f, %.1f)", end.x, end.y);
    [arc removeAllPoints];
    [arc appendBezierPathWithArcWithCenter:NSMakePoint(0, 0) radius:10 startAngle:0 endAngle:90 clockwise:YES];
    printf(", clockwise: bounds %s\n", s(NSStringFromRect(NSIntegralRect(arc.bounds))));
    CGFloat dash[2] = {3, 1}, got[2] = {0, 0}, phase = 0;
    NSInteger count = 0;
    p.lineWidth = 4;
    p.lineCapStyle = NSLineCapStyleRound;
    p.lineJoinStyle = NSLineJoinStyleBevel;
    [p setLineDash:dash count:2 phase:0.5];
    [p getLineDash:got count:&count phase:&phase];
    NSBezierPath *copy = [p copy];
    printf("width %g cap %lu join %lu dash %ld %g %g phase %g; copy width %g elements %ld; default width %g\n", p.lineWidth,
           (unsigned long)p.lineCapStyle, (unsigned long)p.lineJoinStyle, (long)count, got[0], got[1], phase, copy.lineWidth,
           (long)copy.elementCount, NSBezierPath.defaultLineWidth);
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:100 yBy:0];
    NSBezierPath *moved = [t transformBezierPath:p];
    printf("moved bounds %s, original %s\n", s(NSStringFromRect(moved.bounds)), s(NSStringFromRect(p.bounds)));
    NSPoint pts[3] = {{0, 0}, {4, 0}, {4, 3}};
    NSBezierPath *poly = [NSBezierPath bezierPath];
    [poly appendBezierPathWithPoints:pts count:3];
    printf("points: %ld elements, current (%g, %g)\n", (long)poly.elementCount, poly.currentPoint.x, poly.currentPoint.y);
}

static void drawing(void) {
    printf("-- drawing\n");
    NSBitmapImageRep *rep = canvas(20, 10);
    printf("rep %ldx%ld, %ld bits, %ld samples, alpha %d, row %ld, size %s, clear %s\n", (long)rep.pixelsWide, (long)rep.pixelsHigh,
           (long)rep.bitsPerPixel, (long)rep.samplesPerPixel, rep.hasAlpha, (long)rep.bytesPerRow, s(NSStringFromSize(rep.size)),
           px(rep, 0, 0));
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:gc];
    printf("context flipped %d, to screen %d %d, operation %lu, antialias %d\n", gc.isFlipped, gc.isDrawingToScreen,
           [NSGraphicsContext currentContextDrawingToScreen], (unsigned long)gc.compositingOperation, gc.shouldAntialias);
    gc.shouldAntialias = NO;
    [[NSColor colorWithRed:0 green:0 blue:1 alpha:1] setFill];
    NSRectFill(NSMakeRect(0, 0, 20, 10));
    /* NSRectFill copies: a half-transparent colour replaces the blue. */
    [[NSColor colorWithRed:1 green:0 blue:0 alpha:0.5] setFill];
    NSRectFill(NSMakeRect(0, 0, 5, 5));
    /* An NSBezierPath fill composites over it. */
    [[NSBezierPath bezierPathWithRect:NSMakeRect(5, 0, 5, 5)] fill];
    /* y up: (0,0) is the bottom left, the last row. */
    printf("copy %s, over %s, untouched %s\n", px(rep, 0, 9), px(rep, 5, 9), px(rep, 15, 9));
    [[NSColor whiteColor] set];
    NSFrameRect(NSMakeRect(10, 5, 10, 5));
    printf("frame edge %s, inside %s\n", px(rep, 10, 0), px(rep, 12, 2));
    NSEraseRect(NSMakeRect(19, 9, 1, 1));
    gc.compositingOperation = NSCompositingOperationClear;
    [[NSBezierPath bezierPathWithRect:NSMakeRect(0, 9, 1, 1)] fill];
    gc.compositingOperation = NSCompositingOperationSourceOver;
    printf("erased %s, cleared %s, operation back %lu\n", px(rep, 19, 0), px(rep, 0, 0), (unsigned long)gc.compositingOperation);
    NSBezierPath *line = [NSBezierPath bezierPath];
    [line moveToPoint:NSMakePoint(0, 7.5)];
    [line lineToPoint:NSMakePoint(10, 7.5)];
    line.lineWidth = 1;
    [[NSColor greenColor] setStroke];
    [line stroke];
    printf("stroke %s, below it %s\n", px(rep, 3, 2), px(rep, 3, 3));
    [NSGraphicsContext saveGraphicsState];
    [NSBezierPath clipRect:NSMakeRect(0, 0, 2, 10)];
    [[NSColor blackColor] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, 0, 20, 10), NSCompositingOperationSourceOver);
    [NSGraphicsContext restoreGraphicsState];
    printf("clipped fill %s, outside %s\n", px(rep, 1, 5), px(rep, 3, 5));
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:18 yBy:0];
    [NSGraphicsContext saveGraphicsState];
    [t concat];
    [[NSColor yellowColor] setFill];
    [NSBezierPath fillRect:NSMakeRect(0, 0, 1, 1)];
    [NSGraphicsContext restoreGraphicsState];
    printf("translated fill %s\n", px(rep, 18, 9));
    NSColor *at = [rep colorAtX:18 y:9];
    printf("colorAt %.1f %.1f %.1f %.1f, outside %s\n", at.redComponent, at.greenComponent, at.blueComponent, at.alphaComponent,
           s([rep colorAtX:20 y:0].description));
    [rep setColor:[NSColor colorWithRed:1 green:1 blue:1 alpha:0.5] atX:19 y:5];
    printf("set colour %s\n", px(rep, 19, 5));
    [NSGraphicsContext restoreGraphicsState];
    printf("context restored: %s\n", [NSGraphicsContext currentContext] ? "a context" : "none");

    /* PNG round trip. */
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSBitmapImageRep *again = [NSBitmapImageRep imageRepWithData:png];
    int same = again.pixelsWide == 20 && again.pixelsHigh == 10;
    for (int y = 0; y < 10 && same; y++)
        for (int x = 0; x < 20 && same; x++) same = strcmp(px(rep, x, y), px(again, x, y)) == 0;
    printf("PNG %s, read back equal %d\n", png.length > 8 && memcmp(png.bytes, "\x89PNG", 4) == 0 ? "written" : "missing", same);
    NSData *jpeg = [rep representationUsingType:NSBitmapImageFileTypeJPEG properties:@{NSImageCompressionFactor : @0.8}];
    printf("JPEG %s, TIFF %s, GIF %s\n", jpeg.length > 2 && ((const unsigned char *)jpeg.bytes)[0] == 0xff ? "written" : "missing",
           rep.TIFFRepresentation ? "written" : "nil", [rep representationUsingType:NSBitmapImageFileTypeGIF properties:@{}] ? "written" : "nil");
    printf("bad data %s, odd layout %s\n", s([NSBitmapImageRep imageRepWithData:[NSData dataWithBytes:"nope" length:4]].description),
           s([[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4 bitsPerSample:16 samplesPerPixel:4
                                                       hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace
                                                    bytesPerRow:0 bitsPerPixel:0]
                 .description));
}

static void images(void) {
    printf("-- images\n");
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(4, 4)];
    printf("valid %d, representations %lu\n", img.isValid, (unsigned long)img.representations.count);
    [img lockFocus];
    [[NSColor redColor] setFill];
    NSRectFill(NSMakeRect(0, 0, 4, 2));
    [[NSColor blueColor] setFill];
    NSRectFill(NSMakeRect(0, 2, 4, 2));
    [img unlockFocus];
    printf("after drawing: representations %lu, focus context gone %d\n", (unsigned long)img.representations.count,
           [NSGraphicsContext currentContext] == nil);
    NSBitmapImageRep *r = img.representations.firstObject;
    printf("image top %s (blue), bottom %s (red)\n", px(r, 0, 0), px(r, 0, 3));

    /* Drawn into a flipped context: drawInRect: keeps it upright, the
     * older method draws it upside down (as on macOS). */
    NSBitmapImageRep *dst = canvas(8, 4);
    CGContextRef cg = [NSGraphicsContext graphicsContextWithBitmapImageRep:dst].CGContext;
    CGContextTranslateCTM(cg, 0, 4);
    CGContextScaleCTM(cg, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
    [img drawInRect:NSMakeRect(0, 0, 4, 4)];
    [img drawInRect:NSMakeRect(4, 0, 4, 4) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    printf("upright: top %s; legacy: top %s\n", px(dst, 0, 0), px(dst, 4, 0));
    [NSGraphicsContext setCurrentContext:nil];

    NSBitmapImageRep *half = canvas(4, 4);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:half]];
    [img drawAtPoint:NSZeroPoint fromRect:NSMakeRect(0, 2, 4, 2) operation:NSCompositingOperationSourceOver fraction:0.5];
    [NSGraphicsContext setCurrentContext:nil];
    printf("top half of the image at half alpha: bottom row %s, top row %s\n", px(half, 0, 3), px(half, 0, 0));

    NSData *png = [r representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSImage *loaded = [[NSImage alloc] initWithData:png];
    printf("from PNG: size %s, CGImage %zux%zu\n", s(NSStringFromSize(loaded.size)),
           CGImageGetWidth([loaded CGImageForProposedRect:NULL context:nil hints:nil]),
           CGImageGetHeight([loaded CGImageForProposedRect:NULL context:nil hints:nil]));
    printf("bad data %s, missing file %s\n", s([[NSImage alloc] initWithData:[NSData dataWithBytes:"x" length:1]].description),
           s([[NSImage alloc] initWithContentsOfFile:@"/nonexistent/x.png"].description));
    printf("imageNamed missing %s\n", s([NSImage imageNamed:@"NoSuchImage"].description));
    [loaded setName:@"Tile"];
    printf("named: %d, name %s\n", [NSImage imageNamed:@"Tile"] == loaded, s(loaded.name));
    [loaded setName:nil];
    printf("unnamed: %s\n", s([NSImage imageNamed:@"Tile"].description));

    __block int calls = 0;
    NSImage *lazy = [NSImage imageWithSize:NSMakeSize(2, 2) flipped:NO drawingHandler:^BOOL(NSRect rect) {
      calls++;
      [[NSColor greenColor] setFill];
      NSRectFill(NSMakeRect(0, 0, rect.size.width, 1));
      return YES;
    }];
    printf("handler not yet run %d", calls);
    NSBitmapImageRep *lr = lazy.representations.firstObject;
    printf(", run once %d: bottom %s top %s\n", calls, px(lr, 0, 1), px(lr, 0, 0));
    printf("drawing with no context: ");
    fflush(stdout);
    [img drawInRect:NSMakeRect(0, 0, 1, 1)];
    printf("nothing drawn\n");
}

static void geometry(void) {
    printf("-- geometry\n");
    NSRect a = NSMakeRect(0, 0, 10, 10), b = NSMakeRect(5, 5, 10, 10), far = NSMakeRect(50, 50, 1, 1);
    printf("intersection %s, none %s, union %s, with empty %s\n", s(NSStringFromRect(NSIntersectionRect(a, b))),
           s(NSStringFromRect(NSIntersectionRect(a, far))), s(NSStringFromRect(NSUnionRect(a, b))),
           s(NSStringFromRect(NSUnionRect(a, NSMakeRect(100, 100, 0, 5)))));
    printf("point in: min %d, max %d; mouse unflipped: min %d max %d\n", NSPointInRect(NSMakePoint(0, 0), a), NSPointInRect(NSMakePoint(10, 5), a),
           NSMouseInRect(NSMakePoint(5, 0), a, NO), NSMouseInRect(NSMakePoint(5, 10), a, NO));
    printf("contains %d %d, intersects %d %d (touching), empty %d %d\n", NSContainsRect(a, NSMakeRect(1, 1, 2, 2)), NSContainsRect(a, b),
           NSIntersectsRect(a, b), NSIntersectsRect(a, NSMakeRect(10, 0, 5, 5)), NSIsEmptyRect(NSMakeRect(1, 1, 0, 5)), NSIsEmptyRect(a));
    printf("inset %s, offset %s, integral %s, integral of empty %s\n", s(NSStringFromRect(NSInsetRect(a, 2, 3))),
           s(NSStringFromRect(NSOffsetRect(a, -1, 1))), s(NSStringFromRect(NSIntegralRect(NSMakeRect(0.5, 0.25, 1.5, 1)))),
           s(NSStringFromRect(NSIntegralRect(NSMakeRect(3.5, 3.5, 0, 2)))));
    NSRect slice, rem;
    NSDivideRect(a, &slice, &rem, 3, NSMaxYEdge);
    printf("divide max y by 3: %s and %s; by 30 from min x: ", s(NSStringFromRect(slice)), s(NSStringFromRect(rem)));
    NSDivideRect(a, &slice, &rem, 30, NSMinXEdge);
    printf("%s and %s\n", s(NSStringFromRect(slice)), s(NSStringFromRect(rem)));
    NSRect parsed = NSRectFromString(@"{{1.5, -2}, {3, 4e1}}");
    printf("parsed %s, partial %s, point %s, size %s\n", s(NSStringFromRect(parsed)), s(NSStringFromRect(NSRectFromString(@"{{7"))),
           s(NSStringFromPoint(NSPointFromString(@"{3, 9}"))), s(NSStringFromSize(NSSizeFromString(@"junk"))));
    printf("equal %d %d %d, zero %s %s\n", NSEqualRects(a, NSMakeRect(0, 0, 10, 10)), NSEqualPoints(NSZeroPoint, NSMakePoint(0, 1)),
           NSEqualSizes(NSZeroSize, NSMakeSize(0, 0)), s(NSStringFromRect(NSZeroRect)), s(NSStringFromPoint(NSZeroPoint)));
    printf("accessors %g %g %g %g %g %g\n", NSMinX(b), NSMaxX(b), NSMidX(b), NSMidY(b), NSWidth(b), NSHeight(b));
}

int main(void) {
    @autoreleasepool {
        colors();
        transforms();
        paths();
        drawing();
        images();
        geometry();
    }
    return 0;
}
