/* Blend modes, shadows and transparency layers (docs/FRAMEWORKS.md §6,
 * docs/APPKIT.md A2). Antialiasing is off, so shapes cover whole pixels
 * and every value below can be worked out by hand. */
#include <CoreGraphics/CoreGraphics.h>

int printf(const char *, ...);

static CGContextRef bgra(int w, int h) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    CGContextSetShouldAntialias(c, false);
    return c;
}

/* Pixel (x, y), y from the top (memory order), as "r g b a". */
static void px(const char *label, CGContextRef c, int x, int y) {
    unsigned char *p = (unsigned char *)CGBitmapContextGetData(c) + y * CGBitmapContextGetBytesPerRow(c) + x * 4;
    printf("%s %d %d %d %d\n", label, p[2], p[1], p[0], p[3]);
}
static int alpha_at(CGContextRef c, int x, int y) {
    return ((unsigned char *)CGBitmapContextGetData(c))[y * CGBitmapContextGetBytesPerRow(c) + x * 4 + 3];
}

/* An opaque base colour, then a fill with mode in another colour. */
static void blend(const char *label, CGBlendMode mode, CGFloat r0, CGFloat g0, CGFloat b0, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGContextRef c = bgra(2, 1);
    CGContextSetRGBFillColor(c, r0, g0, b0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 2, 1));
    CGContextSetBlendMode(c, mode);
    CGContextSetRGBFillColor(c, r, g, b, a);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    px(label, c, 0, 0);
    CGContextRelease(c);
}

static void blend_modes(void) {
    printf("-- blend modes (left pixel drawn on, right untouched)\n");
    blend("multiply red by gray", kCGBlendModeMultiply, 1, 0, 0, 0.5, 0.5, 0.5, 1);
    blend("screen red with blue", kCGBlendModeScreen, 1, 0, 0, 0, 0, 1, 1);
    blend("darken gray with red", kCGBlendModeDarken, 0.5, 0.5, 0.5, 1, 0, 0, 1);
    blend("lighten gray with red", kCGBlendModeLighten, 0.5, 0.5, 0.5, 1, 0, 0, 1);
    blend("difference red, white", kCGBlendModeDifference, 1, 0, 0, 1, 1, 1, 1);
    blend("exclusion white, white", kCGBlendModeExclusion, 1, 1, 1, 1, 1, 1, 1);
    blend("plus lighter red, green", kCGBlendModePlusLighter, 1, 0, 0, 0, 1, 0, 1);
    blend("copy half-transparent blue", kCGBlendModeCopy, 1, 0, 0, 0, 0, 1, 0.5);
    blend("clear", kCGBlendModeClear, 1, 0, 0, 0, 0, 1, 1);
    blend("destination over", kCGBlendModeDestinationOver, 1, 0, 0, 0, 0, 1, 1);
    blend("normal, half alpha", kCGBlendModeNormal, 1, 0, 0, 0, 0, 1, 0.5);

    /* Under a transparent destination, the Porter-Duff modes. */
    CGContextRef c = bgra(2, 1);
    CGContextSetBlendMode(c, kCGBlendModeDestinationOver);
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    px("destination over nothing", c, 0, 0);
    CGContextSetBlendMode(c, kCGBlendModeXOR);
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 2, 1));
    px("XOR over green", c, 0, 0);
    px("XOR over nothing", c, 1, 0);
    /* The mode is part of the saved state. */
    CGContextSaveGState(c);
    CGContextSetBlendMode(c, kCGBlendModeClear);
    CGContextRestoreGState(c);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    px("restored to XOR (Clear would leave nothing): blue over nothing", c, 0, 0);
    /* Refused modes leave the mode as it was. */
    CGContextSetBlendMode(c, kCGBlendModeNormal);
    CGContextSetBlendMode(c, kCGBlendModePlusDarker);
    CGContextSetBlendMode(c, (CGBlendMode)99);
    CGContextSetRGBFillColor(c, 1, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    px("still normal", c, 0, 0);
    CGContextRelease(c);
    /* ClearRect ignores the blend mode. */
    c = bgra(1, 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    CGContextSetBlendMode(c, kCGBlendModeDestinationOver);
    CGContextClearRect(c, CGRectMake(0, 0, 1, 1));
    px("cleared under destination over", c, 0, 0);
    CGContextRelease(c);
}

static void shadows(void) {
    printf("-- shadows\n");
    /* A 3x3 red square at (2, 4) in a 10x10 context: device rows 3-5,
     * columns 2-4. An opaque blue shadow offset (2, -2) without blur:
     * columns 4-6, rows 5-7, under the square. */
    CGContextRef c = bgra(10, 10);
    CGColorRef blue = CGColorCreateGenericRGB(0, 0, 1, 1);
    CGContextSetShadowWithColor(c, CGSizeMake(2, -2), 0, blue);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(2, 4, 3, 3));
    px("square", c, 2, 3);
    px("square over its shadow", c, 4, 5);
    px("shadow", c, 6, 7);
    px("shadow, left edge", c, 4, 7);
    px("beyond the shadow", c, 7, 7);
    px("above the square", c, 2, 2);
    CGContextRelease(c);

    /* The default shadow: black at a third. */
    c = bgra(6, 6);
    CGContextSetShadow(c, CGSizeMake(3, 0), 0);
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 2, 2));
    px("default shadow", c, 3, 5);
    px("shape", c, 0, 5);
    /* Saved and restored with the state; a NULL colour turns it off. */
    CGContextSaveGState(c);
    CGContextSetShadowWithColor(c, CGSizeMake(3, 0), 0, NULL);
    CGContextFillRect(c, CGRectMake(0, 4, 2, 2));
    px("no shadow with a NULL colour", c, 3, 0);
    CGContextRestoreGState(c);
    CGContextFillRect(c, CGRectMake(0, 2, 2, 1));
    px("shadow again after restore", c, 3, 3);
    CGContextRelease(c);

    /* Global alpha reaches the shadow through the shape. */
    c = bgra(6, 1);
    CGContextSetAlpha(c, 0.5);
    CGContextSetShadowWithColor(c, CGSizeMake(3, 0), 0, blue);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 2, 1));
    px("half-alpha shape", c, 0, 0);
    px("its shadow", c, 3, 0);
    CGContextRelease(c);

    /* The clip cuts the shadow. */
    c = bgra(6, 1);
    CGContextClipToRect(c, CGRectMake(0, 0, 4, 1));
    CGContextSetShadowWithColor(c, CGSizeMake(3, 0), 0, blue);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 2, 1));
    px("shadow inside the clip", c, 3, 0);
    px("shadow outside the clip", c, 4, 0);
    CGContextRelease(c);

    /* Quasar's choice (docs/FRAMEWORKS.md §6): the shape is clipped
     * before it casts its shadow. Clip x 2-6, shape x 0-3, offset 3: only
     * x 2 of the shape remains, and its shadow falls at x 5. */
    c = bgra(7, 1);
    CGContextClipToRect(c, CGRectMake(2, 0, 4, 1));
    CGContextSetShadowWithColor(c, CGSizeMake(3, 0), 0, blue);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 3, 1));
    px("clipped shape", c, 2, 0);
    px("no shadow from the part clipped away", c, 3, 0);
    px("shadow of the part left", c, 5, 0);
    CGContextRelease(c);

    /* ClearRect clears even with a shadow set. */
    c = bgra(1, 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    CGContextSetShadowWithColor(c, CGSizeMake(0, 0), 0, blue);
    CGContextClearRect(c, CGRectMake(0, 0, 1, 1));
    px("cleared with a shadow set", c, 0, 0);
    CGContextRelease(c);

    /* Blur: a soft edge, and the shadow's total alpha is about the same. */
    CGContextRef sharp = bgra(40, 40), soft = bgra(40, 40);
    CGContextSetShadowWithColor(sharp, CGSizeMake(0, 0), 0, blue);
    CGContextSetShadowWithColor(soft, CGSizeMake(0, 0), 6, blue);
    CGContextSetRGBFillColor(sharp, 1, 0, 0, 0);   /* only the shadow shows */
    CGContextSetRGBFillColor(soft, 1, 0, 0, 0);
    CGContextFillRect(sharp, CGRectMake(15, 15, 10, 10));
    CGContextFillRect(soft, CGRectMake(15, 15, 10, 10));
    printf("an invisible shape casts no shadow: %d\n", alpha_at(sharp, 20, 20));
    CGContextRelease(sharp);
    sharp = bgra(40, 40);
    CGContextSetShadowWithColor(sharp, CGSizeMake(0, 0), 0, blue);
    CGContextSetShadowWithColor(soft, CGSizeMake(0, 0), 6, blue);
    CGContextSetRGBFillColor(sharp, 0, 0, 1, 1);
    CGContextSetRGBFillColor(soft, 0, 0, 1, 1);
    CGContextSetBlendMode(soft, kCGBlendModeNormal);
    /* Draw the shapes' shadows only: the shape is drawn in the same blue,
     * so measure the alpha outside the shape. */
    CGContextFillRect(sharp, CGRectMake(15, 15, 10, 10));
    CGContextFillRect(soft, CGRectMake(15, 15, 10, 10));
    long outside_sharp = 0, outside_soft = 0;
    for (int y = 0; y < 40; y++) {
        for (int x = 0; x < 40; x++) {
            if (x >= 15 && x < 25 && y >= 15 && y < 25) continue;
            outside_sharp += alpha_at(sharp, x, y);
            outside_soft += alpha_at(soft, x, y);
        }
    }
    printf("outside the shape: sharp %ld, blurred > 0 %d\n", outside_sharp, outside_soft > 0);
    printf("blurred: fading with distance from the edge %d %d, partly transparent 1 pixel out %d, nothing 13 pixels out %d\n",
           alpha_at(soft, 25, 20) > alpha_at(soft, 27, 20), alpha_at(soft, 27, 20) > alpha_at(soft, 32, 20),
           alpha_at(soft, 25, 20) > 0 && alpha_at(soft, 25, 20) < 255, alpha_at(soft, 38, 20) == 0);
    printf("far corner untouched: %d\n", alpha_at(soft, 0, 0));
    CGContextRelease(sharp);
    CGContextRelease(soft);
    CGColorRelease(blue);
}

static void layers(void) {
    printf("-- transparency layers\n");
    /* Two overlapping opaque squares at alpha 0.5: without a layer the
     * overlap shows both; in a layer it is the top one at half alpha. */
    CGContextRef c = bgra(3, 2);
    CGContextSetAlpha(c, 0.5);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 1, 2, 1));
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, CGRectMake(1, 1, 2, 1));
    px("no layer, overlap", c, 1, 0);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 2, 1));
    printf("inside the layer the bitmap is unchanged: alpha %d\n", alpha_at(c, 0, 1));
    CGImageRef during = CGBitmapContextCreateImage(c);
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, CGRectMake(1, 0, 2, 1));
    CGContextEndTransparencyLayer(c);
    px("layer, overlap", c, 1, 1);
    px("layer, red only", c, 0, 1);
    /* An image made inside the layer has the bitmap without it. */
    CGContextRef check = bgra(3, 2);
    CGContextDrawImage(check, CGRectMake(0, 0, 3, 2), during);
    printf("image made in the layer: bottom row alpha %d\n", alpha_at(check, 0, 1));
    CGContextRelease(check);
    CGImageRelease(during);
    CGContextRelease(c);

    /* One shadow for the whole layer, and the state comes back. */
    c = bgra(12, 1);
    CGColorRef green = CGColorCreateGenericRGB(0, 1, 0, 1);
    CGContextSetShadowWithColor(c, CGSizeMake(4, 0), 0, green);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    CGContextFillRect(c, CGRectMake(2, 0, 1, 1));
    px("no shadow inside the layer", c, 4, 0);
    CGContextEndTransparencyLayer(c);
    px("layer's shadow", c, 4, 0);
    px("between", c, 5, 0);
    px("layer's shadow", c, 6, 0);
    px("no shadow of a shadow (the layer drew without one)", c, 8, 0);
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CGContextFillRect(c, CGRectMake(1, 0, 1, 1));
    px("shadow restored after the layer", c, 5, 0);
    CGColorRelease(green);
    CGContextRelease(c);

    /* With a rectangle: the layer is clipped to it. Nested layers. */
    c = bgra(4, 1);
    CGContextBeginTransparencyLayerWithRect(c, CGRectMake(0, 0, 2, 1), NULL);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 1, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 4, 1));
    CGContextEndTransparencyLayer(c);
    CGContextEndTransparencyLayer(c);
    px("inside the rectangle", c, 1, 0);
    px("outside the rectangle", c, 2, 0);
    CGContextEndTransparencyLayer(c);   /* none open: a warning */
    /* A layer left open when the context is released. */
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextRelease(c);
    printf("released with two layers open\n");

    /* A gray context composites its layer in gray. */
    CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
    c = CGBitmapContextCreate(NULL, 2, 1, 8, 0, gs, kCGImageAlphaNone);
    CGContextSetShouldAntialias(c, false);
    CGContextSetAlpha(c, 0.5);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetGrayFillColor(c, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 1, 1));
    CGContextEndTransparencyLayer(c);
    unsigned char *g = CGBitmapContextGetData(c);
    printf("gray: half white over black %d, untouched %d\n", g[0], g[1]);
    CGContextRelease(c);
    CGColorSpaceRelease(gs);
}

int main(void) {
    blend_modes();
    shadows();
    layers();
    return 0;
}
