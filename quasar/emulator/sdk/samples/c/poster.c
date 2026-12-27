/* Quasar SDK sample: a poster set with CoreText in a CoreGraphics bitmap
 * context, encoded as PNG with ImageIO, sent through a pipe that a
 * CFFileDescriptor watches in the run loop, and decoded again
 * (docs/APPKIT.md A1–A3).
 *
 *     quasar-cc -o poster poster.c -framework CoreText -framework ImageIO \
 *         -framework CoreGraphics -framework CoreFoundation
 *     quasar run ./poster
 *
 * Text needs Pango and a font on the host (quasar doctor's text line).
 * What it prints does not depend on which font is used. */
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

enum { W = 240, H = 160, CHUNK = 512 };

/* The PNG's bytes go through a pipe: a timer writes a chunk at a time
 * (far less than a pipe holds, so a write does not wait), the
 * descriptor's callback reads what arrived. */
struct transfer {
    CFDataRef png;
    CFIndex sent;
    int fds[2];
    CFMutableDataRef received;
    int writes, reads;
};

static void write_chunk(CFRunLoopTimerRef timer, void *info) {
    struct transfer *t = info;
    CFIndex n = CFDataGetLength(t->png) - t->sent;
    if (n > CHUNK) n = CHUNK;
    if (n > 0 && write(t->fds[1], CFDataGetBytePtr(t->png) + t->sent, (size_t)n) == n) {
        t->sent += n;
        t->writes++;
    }
    if (t->sent == CFDataGetLength(t->png)) {
        close(t->fds[1]);   /* the reader sees the end */
        CFRunLoopTimerInvalidate(timer);
    }
}

static void readable(CFFileDescriptorRef f, CFOptionFlags types, void *info) {
    struct transfer *t = info;
    (void)types;
    UInt8 buf[CHUNK];
    ssize_t n = read(CFFileDescriptorGetNativeDescriptor(f), buf, sizeof buf);
    if (n > 0) {
        CFDataAppendBytes(t->received, buf, n);
        t->reads++;
        CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);   /* callbacks are one-shot */
    } else {
        CFRunLoopStop(CFRunLoopGetCurrent());
    }
}

/* Lines that a frame of the given width makes of the text. */
static CFIndex lines_at_width(CTFramesetterRef setter, CGFloat width) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(0, 0, width, 1000));
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CFIndex n = CFArrayGetCount(CTFrameGetLines(frame));
    CFRelease(frame);
    CGPathRelease(path);
    return n;
}

static long ink(const UInt8 *rgba, size_t bytes_per_row, int x0, int y0, int x1, int y1) {
    long n = 0;
    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++) n += rgba[(size_t)y * bytes_per_row + (size_t)x * 4] < 128;   /* dark red channel */
    return n;
}

int main(void) {
    /* A white poster with a blue band and a heading on it. */
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(c, 1, 1, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 0, W, H));
    CGContextSetRGBFillColor(c, 0.85, 0.9, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 100, W, 60));

    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 18, NULL);
    CGColorRef black = CGColorCreateGenericRGB(0, 0, 0, 1);
    const void *keys[] = { kCTFontAttributeName, kCTForegroundColorAttributeName };
    const void *values[] = { font, black };
    CFDictionaryRef attrs = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

    CFAttributedStringRef heading = CFAttributedStringCreate(NULL, CFSTR("Open day"), attrs);
    CTLineRef line = CTLineCreateWithAttributedString(heading);
    CGFloat ascent, descent, leading;
    double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    CGContextSetTextPosition(c, (W - width) / 2, 120);
    CTLineDraw(line, c);
    printf("heading: %ld glyph runs, %s, centred in the band\n", (long)CFArrayGetCount(CTLineGetGlyphRuns(line)),
           width > 0 && width < W && ascent > 0 ? "measured" : "not measured");

    CFAttributedStringRef body = CFAttributedStringCreate(NULL, CFSTR("Workshops all afternoon in the old print hall, with tea and a raffle at five."), attrs);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString(body);
    CFIndex wide = lines_at_width(setter, 10000), narrow = lines_at_width(setter, W - 20);
    printf("body: 1 line in a wide frame: %s; wraps in the poster's width: %s\n", wide == 1 ? "yes" : "no", narrow > 1 ? "yes" : "no");
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(10, 0, W - 20, 95));
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CTFrameDraw(frame, c);
    CFRange shown = CTFrameGetVisibleStringRange(frame);
    printf("body: %s of the text fits under the band\n", shown.length == CFAttributedStringGetLength(body) ? "all" : "part");

    CGImageRef image = CGBitmapContextCreateImage(c);
    const UInt8 *pixels = CGBitmapContextGetData(c);
    /* Rows of the bitmap's memory run from the top. */
    printf("ink: in the band %s, under it %s, in the margin %s\n", ink(pixels, W * 4, 0, 0, W, 60) > 0 ? "yes" : "no",
           ink(pixels, W * 4, 0, 65, W, H) > 0 ? "yes" : "no", ink(pixels, W * 4, 0, 65, 8, H) > 0 ? "yes" : "no");

    /* PNG in memory. */
    CFMutableDataRef png = CFDataCreateMutable(NULL, 0);
    CGImageDestinationRef dest = CGImageDestinationCreateWithData(png, CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(dest, image, NULL);
    printf("PNG written: %s, signature %s\n", CGImageDestinationFinalize(dest) ? "yes" : "no",
           CFDataGetLength(png) > 8 && memcmp(CFDataGetBytePtr(png), "\x89PNG", 4) == 0 ? "PNG" : "unknown");

    /* Through the pipe, in the run loop. */
    struct transfer t = { png, 0, { -1, -1 }, CFDataCreateMutable(NULL, 0), 0, 0 };
    if (pipe(t.fds) != 0) return 1;
    CFFileDescriptorContext fctx = { 0, &t, NULL, NULL, NULL };
    CFFileDescriptorRef watched = CFFileDescriptorCreate(NULL, t.fds[0], true, readable, &fctx);
    CFFileDescriptorEnableCallBacks(watched, kCFFileDescriptorReadCallBack);
    CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(NULL, watched, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CFRunLoopTimerContext tctx = { 0, &t, NULL, NULL, NULL };
    CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 0.001, 0, 0, write_chunk, &tctx);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopDefaultMode);
    CFRunLoopRun();
    long chunks = (long)((CFDataGetLength(png) + CHUNK - 1) / CHUNK);
    printf("through the pipe: %s, %s, %s\n", CFDataGetLength(t.received) == CFDataGetLength(png) ? "all bytes" : "bytes missing",
           t.writes == chunks ? "one write a chunk" : "a wrong number of writes", t.reads >= 1 ? "read as they came" : "nothing read");
    CFFileDescriptorInvalidate(watched);   /* closes the read end */

    /* Decoded again and drawn into a bitmap of the poster's format (the
     * decoder chooses its own layout): the same pixels. */
    CGImageSourceRef src = CGImageSourceCreateWithData(t.received, NULL);
    CGImageRef back = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CGContextRef c2 = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    if (back) CGContextDrawImage(c2, CGRectMake(0, 0, W, H), back);
    printf("decoded: %zu x %zu, pixels %s\n", back ? CGImageGetWidth(back) : 0, back ? CGImageGetHeight(back) : 0,
           back && memcmp(pixels, CGBitmapContextGetData(c2), W * H * 4) == 0 ? "identical" : "different");
    /* Damaged data gives no image. */
    CFDataRef damaged = CFDataCreate(NULL, CFDataGetBytePtr(png), 40);
    CGImageSourceRef bad = CGImageSourceCreateWithData(damaged, NULL);
    CGImageRef none = bad ? CGImageSourceCreateImageAtIndex(bad, 0, NULL) : NULL;
    printf("a cut-off PNG: %s\n", none ? "decoded" : "no image");
    return 0;
}
