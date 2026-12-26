/* CoreGraphics images and ImageIO (docs/FRAMEWORKS.md §6, §6a; docs/APPKIT.md
 * A2): data providers, CGImageCreate's formats, drawing images, a
 * context's image, PNG and JPEG written and read back, damaged files.
 * With the argument "nopixbuf" (gdk-pixbuf hidden by the test) only the
 * JPEG paths run, and fail as documented. */
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <CoreFoundation/CoreFoundation.h>

int printf(const char *, ...);
int strcmp(const char *, const char *);
int unlink(const char *);

static int released;
static void release_bytes(void *info, const void *data, size_t size) {
    (void)data;
    released += (int)size + (info == &released ? 1000 : 0);
}

static CGContextRef bgra(int w, int h) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    return c;
}

/* Pixel (x, y), y from the top (memory order), as "r g b a". */
static void px(const char *label, CGContextRef c, int x, int y) {
    unsigned char *p = (unsigned char *)CGBitmapContextGetData(c) + y * CGBitmapContextGetBytesPerRow(c) + x * 4;
    printf("%s %d %d %d %d\n", label, p[2], p[1], p[0], p[3]);
}

/* A 4x2 RGBA image, alpha last, not premultiplied: red, green, blue,
 * half-transparent white; then black, white, gray, transparent. */
static unsigned char pixels[32] = {
    255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 128,
    0, 0, 0, 255, 255, 255, 255, 255, 128, 128, 128, 255, 9, 9, 9, 0,
};

static CGImageRef make_image(void) {
    CGDataProviderRef p = CGDataProviderCreateWithData(&released, pixels, sizeof pixels, release_bytes);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGImageRef i = CGImageCreate(4, 2, 8, 32, 16, rgb, kCGImageAlphaLast, p, NULL, true, kCGRenderingIntentDefault);
    CGColorSpaceRelease(rgb);
    CGDataProviderRelease(p);
    return i;
}

static void providers(void) {
    printf("-- data providers\n");
    released = 0;
    CGImageRef i = make_image();
    CGDataProviderRef p = CGImageGetDataProvider(i);
    CFDataRef d = CGDataProviderCopyData(p);
    printf("the image keeps the provider: %d, its data %ld bytes, first %d, released yet %d\n", p != NULL, (long)CFDataGetLength(d),
           CFDataGetBytePtr(d)[0], released);
    CFRelease(d);
    CGImageRelease(i);
    printf("released with the image: %d (32 bytes, info passed)\n", released);
    CFDataRef cf = CFDataCreate(NULL, (const UInt8 *)"abc", 3);
    CGDataProviderRef q = CGDataProviderCreateWithCFData(cf);
    CFRelease(cf);
    CFDataRef back = CGDataProviderCopyData(q);
    printf("from CFData: %ld bytes, '%c'\n", (long)CFDataGetLength(back), CFDataGetBytePtr(back)[2]);
    CFRelease(back);
    CGDataProviderRelease(q);
    printf("missing file: NULL %d\n", CGDataProviderCreateWithFilename("/nonexistent/quasar-image") == NULL);
    printf("type %d\n", CGDataProviderGetTypeID() != CGImageGetTypeID());
}

static void creating(void) {
    printf("-- CGImageCreate\n");
    CGImageRef i = make_image();
    printf("%zux%zu, %zu bits per component, %zu per pixel, %zu per row, alpha info %u, rgb %d, interpolates %d, not a mask %d\n",
           CGImageGetWidth(i), CGImageGetHeight(i), CGImageGetBitsPerComponent(i), CGImageGetBitsPerPixel(i),
           CGImageGetBytesPerRow(i), CGImageGetAlphaInfo(i), CGColorSpaceGetModel(CGImageGetColorSpace(i)) == kCGColorSpaceModelRGB,
           CGImageGetShouldInterpolate(i), !CGImageIsMask(i));
    CGContextRef c = bgra(4, 2);
    CGContextDrawImage(c, CGRectMake(0, 0, 4, 2), i);
    printf("drawn at its own size (rows from the top):\n");
    px("  red", c, 0, 0);
    px("  blue", c, 2, 0);
    px("  half-transparent white, premultiplied", c, 3, 0);
    px("  gray", c, 2, 1);
    px("  transparent", c, 3, 1);
    CGContextRelease(c);

    c = bgra(8, 4);
    CGContextSetInterpolationQuality(c, kCGInterpolationNone);
    printf("interpolation quality %d\n", CGContextGetInterpolationQuality(c));
    CGContextDrawImage(c, CGRectMake(0, 0, 8, 4), i);
    printf("scaled twice, nearest pixel: (1, 1) and (0, 0) the same %d, (2, 3) gray %d\n",
           ((unsigned *)CGBitmapContextGetData(c))[0] == ((unsigned *)CGBitmapContextGetData(c))[8 + 1],
           ((unsigned char *)CGBitmapContextGetData(c))[3 * 32 + 4 * 4 + 1] == 128);
    CGContextRelease(c);

    c = bgra(4, 2);
    CGContextClipToRect(c, CGRectMake(0, 0, 2, 2));
    CGContextSetAlpha(c, 0.5);
    CGContextDrawImage(c, CGRectMake(0, 0, 4, 2), i);
    px("clipped, half alpha: red", c, 0, 0);
    px("outside the clip", c, 2, 0);
    CGContextRelease(c);

    CGImageRef sub = CGImageCreateWithImageInRect(i, CGRectMake(1.5, 0, 2, 1));
    printf("in rect (1.5, 0, 2, 1): %zux%zu, alpha info %u\n", CGImageGetWidth(sub), CGImageGetHeight(sub), CGImageGetAlphaInfo(sub));
    c = bgra(3, 1);
    CGContextDrawImage(c, CGRectMake(0, 0, 3, 1), sub);
    px("  first pixel green", c, 0, 0);
    CGContextRelease(c);
    CGImageRelease(sub);
    printf("outside: NULL %d; cut to the image: %zu wide\n", CGImageCreateWithImageInRect(i, CGRectMake(10, 0, 2, 2)) == NULL,
           CGImageGetWidth(CGImageCreateWithImageInRect(i, CGRectMake(3, 0, 5, 1))));
    CGImageRef copy = CGImageCreateCopy(i);
    printf("copy %zu wide\n", CGImageGetWidth(copy));
    CGImageRelease(copy);
    CGImageRelease(i);

    /* Gray, and gray with alpha. */
    unsigned char g[3] = {0, 128, 255};
    CGDataProviderRef gp = CGDataProviderCreateWithData(NULL, g, 3, NULL);
    CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
    CGImageRef gi = CGImageCreate(3, 1, 8, 8, 3, gs, kCGImageAlphaNone, gp, NULL, false, kCGRenderingIntentDefault);
    c = bgra(3, 1);
    CGContextDrawImage(c, CGRectMake(0, 0, 3, 1), gi);
    px("gray image, middle", c, 1, 0);
    CGContextRelease(c);
    /* It should not interpolate: scaled at the default quality it still
     * takes the nearest pixel (0 0 128 128 255 255). */
    c = bgra(6, 1);
    CGContextDrawImage(c, CGRectMake(0, 0, 6, 1), gi);
    px("not interpolated, scaled: second", c, 1, 0);
    px("third", c, 2, 0);
    CGContextRelease(c);
    CGImageRelease(gi);
    unsigned char ga[4] = {255, 128, 0, 255};
    CGDataProviderRef gap = CGDataProviderCreateWithData(NULL, ga, 4, NULL);
    CGImageRef gai = CGImageCreate(2, 1, 8, 16, 4, gs, kCGImageAlphaLast, gap, NULL, true, kCGRenderingIntentDefault);
    c = bgra(2, 1);
    CGContextDrawImage(c, CGRectMake(0, 0, 2, 1), gai);
    px("gray with alpha, white at half", c, 0, 0);
    CGContextRelease(c);
    CGImageRelease(gai);
    unsigned char rgb24[6] = {10, 20, 30, 40, 50, 60};
    CGDataProviderRef p24 = CGDataProviderCreateWithData(NULL, rgb24, 6, NULL);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGImageRef i24 = CGImageCreate(2, 1, 8, 24, 6, rgb, kCGImageAlphaNone, p24, NULL, true, kCGRenderingIntentDefault);
    c = bgra(2, 1);
    CGContextDrawImage(c, CGRectMake(0, 0, 2, 1), i24);
    px("24-bit RGB, second pixel", c, 1, 0);
    CGContextRelease(c);
    CGImageRelease(i24);

    /* Refusals. */
    printf("16 bits per component NULL %d\n", CGImageCreate(1, 1, 16, 64, 8, rgb, kCGImageAlphaLast, p24, NULL, true, 0) == NULL);
    CGColorSpaceRef cmyk = CGColorSpaceCreateDeviceCMYK();
    printf("CMYK NULL %d\n", CGImageCreate(1, 1, 8, 32, 4, cmyk, kCGImageAlphaNone, p24, NULL, true, 0) == NULL);
    printf("too few bytes NULL %d\n", CGImageCreate(2, 2, 8, 24, 6, rgb, kCGImageAlphaNone, p24, NULL, true, 0) == NULL);
    printf("row too short NULL %d\n", CGImageCreate(2, 1, 8, 24, 5, rgb, kCGImageAlphaNone, p24, NULL, true, 0) == NULL);
    printf("no width NULL %d\n", CGImageCreate(0, 1, 8, 24, 6, rgb, kCGImageAlphaNone, p24, NULL, true, 0) == NULL);
    printf("24 bits with alpha NULL %d\n", CGImageCreate(2, 1, 8, 24, 6, rgb, kCGImageAlphaLast, p24, NULL, true, 0) == NULL);
    printf("no provider NULL %d\n", CGImageCreate(2, 1, 8, 24, 6, rgb, kCGImageAlphaNone, NULL, NULL, true, 0) == NULL);
    CGFloat decode[6] = {1, 0, 1, 0, 1, 0};
    CGImageRef dec = CGImageCreate(2, 1, 8, 24, 6, rgb, kCGImageAlphaNone, p24, decode, true, 0);
    printf("with a decode array: made %d\n", dec != NULL);
    CGImageRelease(dec);
    CGColorSpaceRelease(cmyk);
    CGColorSpaceRelease(rgb);
    CGColorSpaceRelease(gs);
    CGDataProviderRelease(p24);
    CGDataProviderRelease(gap);
    CGDataProviderRelease(gp);
}

static void context_image(void) {
    printf("-- a context's image\n");
    CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
    CGContextRef c = CGBitmapContextCreate(NULL, 4, 2, 8, 0, gs, kCGImageAlphaNone);
    CGContextSetGrayFillColor(c, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 1, 2, 1));   /* the top-left quarter */
    CGImageRef i = CGBitmapContextCreateImage(c);
    CGContextFillRect(c, CGRectMake(0, 0, 4, 2));   /* later drawing does not change the image */
    CFDataRef d = CGDataProviderCopyData(CGImageGetDataProvider(i));
    const UInt8 *b = CFDataGetBytePtr(d);
    printf("gray, %zu bits per pixel, %zu per row, %ld bytes: %d %d %d %d / %d %d %d %d\n", CGImageGetBitsPerPixel(i),
           CGImageGetBytesPerRow(i), (long)CFDataGetLength(d), b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]);
    CFRelease(d);
    CGContextRef out = bgra(4, 2);
    CGContextDrawImage(out, CGRectMake(0, 0, 4, 2), i);
    px("drawn: top left", out, 0, 0);
    px("bottom right", out, 3, 1);
    CGContextRelease(out);
    CGImageRelease(i);
    CGContextRelease(c);
    CGColorSpaceRelease(gs);
}

static int same_within(CGImageRef a, CGImageRef b, int tolerance) {
    size_t w = CGImageGetWidth(a), h = CGImageGetHeight(a);
    if (CGImageGetWidth(b) != w || CGImageGetHeight(b) != h) return 0;
    CGContextRef ca = bgra(w, h), cb = bgra(w, h);
    CGContextDrawImage(ca, CGRectMake(0, 0, w, h), a);
    CGContextDrawImage(cb, CGRectMake(0, 0, w, h), b);
    unsigned char *pa = CGBitmapContextGetData(ca), *pb = CGBitmapContextGetData(cb);
    int worst = 0;
    for (size_t k = 0; k < w * h * 4; k++) {
        int dd = pa[k] > pb[k] ? pa[k] - pb[k] : pb[k] - pa[k];
        if (dd > worst) worst = dd;
    }
    CGContextRelease(ca);
    CGContextRelease(cb);
    return worst <= tolerance ? 1 : -worst;
}

static CFDataRef encode(CGImageRef i, const char *type, double quality) {
    CFMutableDataRef out = CFDataCreateMutable(NULL, 0);
    CFStringRef t = CFStringCreateWithCString(NULL, type, kCFStringEncodingUTF8);
    CGImageDestinationRef d = CGImageDestinationCreateWithData(out, t, 1, NULL);
    CFRelease(t);
    CFDictionaryRef props = NULL;
    if (quality >= 0) {
        CFNumberRef q = CFNumberCreate(NULL, kCFNumberDoubleType, &quality);
        const void *k[1] = {kCGImageDestinationLossyCompressionQuality};
        const void *v[1] = {q};
        props = CFDictionaryCreate(NULL, k, v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFRelease(q);
    }
    CGImageDestinationAddImage(d, i, props);
    if (props) CFRelease(props);
    int ok = CGImageDestinationFinalize(d);
    CFRelease(d);
    if (!ok) {
        CFRelease(out);
        return NULL;
    }
    return out;
}

static CGImageRef decode(CFDataRef data, int print) {
    CGImageSourceRef s = CGImageSourceCreateWithData(data, NULL);
    CGImageRef i = CGImageSourceCreateImageAtIndex(s, 0, NULL);
    if (print) {
        CFStringRef t = CGImageSourceGetType(s);
        char name[32] = "(none)";
        if (t) CFStringGetCString(t, name, sizeof name, kCFStringEncodingUTF8);
        printf("  source: type %s, count %zu, status %d, image %d\n", name, CGImageSourceGetCount(s), CGImageSourceGetStatus(s),
               i != NULL);
    }
    CFRelease(s);
    return i;
}

static void png(void) {
    printf("-- PNG\n");
    CGImageRef i = make_image();
    CFDataRef d = encode(i, "public.png", -1);
    const UInt8 *b = CFDataGetBytePtr(d);
    printf("written: signature %d, %d bytes or more %d\n", b[0] == 0x89 && b[1] == 'P' && b[2] == 'N' && b[3] == 'G', 50,
           CFDataGetLength(d) >= 50);
    CGImageRef back = decode(d, 1);
    printf("read back %zux%zu, alpha info %u, equal within one step %d\n", CGImageGetWidth(back), CGImageGetHeight(back),
           CGImageGetAlphaInfo(back), same_within(i, back, 1));
    CGImageSourceRef s = CGImageSourceCreateWithData(d, NULL);
    CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(s, 0, NULL);
    int w = 0, h = 0;
    CFNumberGetValue(CFDictionaryGetValue(props, kCGImagePropertyPixelWidth), kCFNumberIntType, &w);
    CFNumberGetValue(CFDictionaryGetValue(props, kCGImagePropertyPixelHeight), kCFNumberIntType, &h);
    printf("properties: %d x %d, alpha %d; index 1: NULL %d\n", w, h, CFDictionaryGetValue(props, kCGImagePropertyHasAlpha) == kCFBooleanTrue,
           CGImageSourceCreateImageAtIndex(s, 1, NULL) == NULL);
    CFRelease(props);
    CFRelease(s);

    /* Through a file. */
    CFURLRef url = CFURLCreateWithFileSystemPath(NULL, CFSTR("/tmp/quasar-images-test.png"), kCFURLPOSIXPathStyle, false);
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(dest, back, NULL);
    CGImageDestinationAddImage(dest, back, NULL);
    printf("to a file: %d\n", CGImageDestinationFinalize(dest));
    printf("finalized twice: %d\n", CGImageDestinationFinalize(dest));
    CFRelease(dest);
    CGImageSourceRef fs = CGImageSourceCreateWithURL(url, NULL);
    CGImageRef fi = CGImageSourceCreateImageAtIndex(fs, 0, NULL);
    printf("from the file: equal %d\n", same_within(back, fi, 0));
    CGDataProviderRef fp = CGDataProviderCreateWithURL(url);
    CGImageSourceRef ps = CGImageSourceCreateWithDataProvider(fp, NULL);
    CGImageRef pi = CGImageSourceCreateImageAtIndex(ps, 0, NULL);
    printf("through a data provider: equal %d\n", same_within(back, pi, 0));
    CGImageRelease(pi);
    CFRelease(ps);
    CGDataProviderRelease(fp);
    CGImageRelease(fi);
    CFRelease(fs);
    CFRelease(url);
    unlink("/tmp/quasar-images-test.png");
    CFURLRef missing = CFURLCreateWithFileSystemPath(NULL, CFSTR("/nonexistent/x.png"), kCFURLPOSIXPathStyle, false);
    printf("a missing file: source NULL %d\n", CGImageSourceCreateWithURL(missing, NULL) == NULL);
    CGImageDestinationRef bad = CGImageDestinationCreateWithURL(missing, CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(bad, back, NULL);
    printf("into a missing directory: %d\n", CGImageDestinationFinalize(bad));
    CFRelease(bad);
    CFRelease(missing);
    CGImageRelease(back);
    CFRelease(d);
    CGImageRelease(i);
}

/* An opaque 16x16 image with smooth changes, which JPEG keeps well. */
static CGImageRef smooth(void) {
    static unsigned char p[16 * 16 * 4];
    for (int y = 0; y < 16; y++) {
        for (int x = 0; x < 16; x++) {
            unsigned char *q = p + (y * 16 + x) * 4;
            q[0] = x * 16;
            q[1] = y * 16;
            q[2] = 128;
            q[3] = 255;
        }
    }
    CGDataProviderRef dp = CGDataProviderCreateWithData(NULL, p, sizeof p, NULL);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGImageRef i = CGImageCreate(16, 16, 8, 32, 64, rgb, kCGImageAlphaNoneSkipLast, dp, NULL, true, 0);
    CGColorSpaceRelease(rgb);
    CGDataProviderRelease(dp);
    return i;
}

static void jpeg(void) {
    printf("-- JPEG\n");
    CGImageRef i = smooth();
    CFDataRef good = encode(i, "public.jpeg", 0.95);
    CFDataRef poor = encode(i, "public.jpeg", 0.1);
    const UInt8 *b = CFDataGetBytePtr(good);
    printf("written: starts FF D8 %d, lower quality is smaller %d\n", b[0] == 0xff && b[1] == 0xd8,
           CFDataGetLength(poor) < CFDataGetLength(good));
    CGImageRef back = decode(good, 1);
    printf("read back %zux%zu, opaque %d, close (within 12) %d\n", CGImageGetWidth(back), CGImageGetHeight(back),
           CGImageGetAlphaInfo(back) == kCGImageAlphaNoneSkipFirst, same_within(i, back, 12));
    CGImageSourceRef s = CGImageSourceCreateWithData(good, NULL);
    CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(s, 0, NULL);
    printf("properties: alpha %d\n", CFDictionaryGetValue(props, kCGImagePropertyHasAlpha) == kCFBooleanTrue);
    CFRelease(props);
    CFRelease(s);
    CGImageRelease(back);
    CFRelease(poor);
    CFRelease(good);
    CGImageRelease(i);
}

static CFDataRef bytes(const UInt8 *p, long n) { return CFDataCreate(NULL, p, n); }

static void damaged(void) {
    printf("-- damaged and unknown data\n");
    CGImageRef i = make_image();
    CFDataRef pngd = encode(i, "public.png", -1);
    CFDataRef cut = bytes(CFDataGetBytePtr(pngd), 40);
    CGImageRef r = decode(cut, 1);
    printf("cut PNG: image NULL %d\n", r == NULL);
    CFMutableDataRef flipped = CFDataCreateMutableCopy(NULL, 0, pngd);
    UInt8 *fb = CFDataGetMutableBytePtr(flipped);
    for (long k = 40; k < CFDataGetLength(flipped) - 12; k++) fb[k] ^= 0x5a;   /* the compressed pixels and their checksums */
    r = decode(flipped, 1);
    printf("corrupted PNG: image NULL %d\n", r == NULL);
    CGImageRef j = smooth();
    CFDataRef jpg = encode(j, "public.jpeg", 0.9);
    CFDataRef jcut = bytes(CFDataGetBytePtr(jpg), 20);
    r = decode(jcut, 1);
    printf("JPEG cut in its header: image NULL %d\n", r == NULL);
    CFMutableDataRef jbad = CFDataCreateMutableCopy(NULL, 0, jpg);
    UInt8 *jb = CFDataGetMutableBytePtr(jbad);
    for (long k = 2; k < 40; k++) jb[k] = 0xff;
    r = decode(jbad, 1);
    printf("JPEG with a destroyed header: image NULL %d\n", r == NULL);
    CFDataRef junk = bytes((const UInt8 *)"GIF89a not supported", 20);
    r = decode(junk, 1);
    CFDataRef empty = bytes((const UInt8 *)"", 0);
    r = decode(empty, 1);
    printf("no data: source NULL %d\n", CGImageSourceCreateWithData(NULL, NULL) == NULL);
    CFRelease(empty);
    CFRelease(junk);
    CFRelease(jbad);
    CFRelease(jcut);
    CFRelease(jpg);
    CGImageRelease(j);
    CFRelease(flipped);
    CFRelease(cut);
    CFRelease(pngd);

    CFMutableDataRef out = CFDataCreateMutable(NULL, 0);
    printf("unknown destination type: NULL %d\n", CGImageDestinationCreateWithData(out, CFSTR("com.compuserve.gif"), 1, NULL) == NULL);
    printf("no images: NULL %d\n", CGImageDestinationCreateWithData(out, CFSTR("public.png"), 0, NULL) == NULL);
    CFDataRef fixed = bytes((const UInt8 *)"x", 1);
    printf("an immutable CFData: NULL %d\n", CGImageDestinationCreateWithData((CFMutableDataRef)fixed, CFSTR("public.png"), 1, NULL) == NULL);
    CFRelease(fixed);
    CGImageDestinationRef none = CGImageDestinationCreateWithData(out, CFSTR("public.png"), 1, NULL);
    printf("finalized with no image: %d, nothing written %d\n", CGImageDestinationFinalize(none), CFDataGetLength(out) == 0);
    CFRelease(none);
    CFRelease(out);
    CFArrayRef ids = CGImageSourceCopyTypeIdentifiers();
    printf("type identifiers: %ld, png first %d\n", (long)CFArrayGetCount(ids), CFEqual(CFArrayGetValueAtIndex(ids, 0), CFSTR("public.png")));
    CFRelease(ids);
    CGImageRelease(i);
}

static void no_pixbuf(void) {
    CGImageRef i = smooth();
    printf("JPEG written without gdk-pixbuf: NULL %d\n", encode(i, "public.jpeg", 0.9) == NULL);
    /* The smallest JPEG start: the decoder is never reached. */
    const UInt8 start[4] = {0xff, 0xd8, 0xff, 0xe0};
    CFDataRef d = bytes(start, 4);
    CGImageRef r = decode(d, 1);
    printf("JPEG read without gdk-pixbuf: NULL %d\n", r == NULL);
    CFDataRef p = encode(i, "public.png", -1);
    CGImageRef back = decode(p, 0);
    printf("PNG still works: %d\n", back != NULL);
    CGImageRelease(back);
    CFRelease(p);
    CFRelease(d);
    CGImageRelease(i);
}

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "nopixbuf") == 0) {
        no_pixbuf();
        return 0;
    }
    providers();
    creating();
    context_image();
    png();
    jpeg();
    damaged();
    return 0;
}
