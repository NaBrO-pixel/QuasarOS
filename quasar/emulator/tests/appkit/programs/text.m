/* AppKit's text (docs/APPKIT.md A3): NSFont and NSFontDescriptor over
 * CoreText's objects, NSParagraphStyle, NSGraphicsContext and string
 * drawing and measuring. Quasar's numbers come from the host's fonts
 * (AD-6); the checks are of consistency (a string measured as CoreText
 * measures it, drawn where it was measured), not macOS's values. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }

static void fonts(void) {
    printf("-- fonts\n");
    printf("sizes: system %g, small %g, label %g\n", [NSFont systemFontSize], [NSFont smallSystemFontSize], [NSFont labelFontSize]);
    NSFont *sys = [NSFont systemFontOfSize:0];
    NSFont *bold = [NSFont boldSystemFontOfSize:15];
    NSFont *semi = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    NSFont *reg = [NSFont systemFontOfSize:12 weight:NSFontWeightRegular];
    printf("system %g %s, bold %g %s, semibold bold %d, regular bold %d\n", sys.pointSize, s(sys.fontName), bold.pointSize,
           s(bold.fontName), (CTFontGetSymbolicTraits((__bridge CTFontRef)semi) & kCTFontBoldTrait) != 0,
           (CTFontGetSymbolicTraits((__bridge CTFontRef)reg) & kCTFontBoldTrait) != 0);
    NSFont *h = [NSFont fontWithName:@"Helvetica" size:14];
    printf("Helvetica 14: %s / %s / %s, %g\n", s(h.fontName), s(h.familyName), s(h.displayName), h.pointSize);
    printf("  ascender %.3f, descender %.3f, leading %.3f, cap %.3f, x %.3f, underline %.3f / %.3f, italic angle %g\n", h.ascender,
           h.descender, h.leading, h.capHeight, h.xHeight, h.underlinePosition, h.underlineThickness, h.italicAngle);
    printf("  same as CoreText: %d %d\n", h.ascender == CTFontGetAscent((__bridge CTFontRef)h),
           h.descender == -CTFontGetDescent((__bridge CTFontRef)h));
    printf("  is an NSFont %d, copy is itself %d, fixed pitch %d\n", [h isKindOfClass:[NSFont class]], [h copy] == h, h.isFixedPitch);
    NSFont *mono = [NSFont userFixedPitchFontOfSize:0];
    NSFont *mono2 = [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightBold];
    printf("fixed pitch %g %d %s, monospaced bold %g %d %s\n", mono.pointSize, mono.isFixedPitch, s(mono.fontName), mono2.pointSize,
           mono2.isFixedPitch, s(mono2.fontName));
    printf("Times-Italic: %s, angle %g\n", s([NSFont fontWithName:@"Times-Italic" size:12].fontName),
           [NSFont fontWithName:@"Times-Italic" size:12].italicAngle);
    printf("missing font: %s, host family by name: %s, generic: %s\n", s([NSFont fontWithName:@"NoSuchFontAnywhere" size:12].fontName),
           s([NSFont fontWithName:@"DejaVu Serif" size:12].fontName), s([NSFont fontWithName:@"monospace" size:12].fontName));
    /* Toll-free: a CTFont is an NSFont. */
    CTFontRef ct = CTFontCreateWithName(CFSTR("Menlo"), 9, NULL);
    NSFont *bridged = (__bridge NSFont *)ct;
    printf("CTFont as NSFont: %g %s %d\n", bridged.pointSize, s(bridged.fontName), [bridged isKindOfClass:[NSFont class]]);
    CFRelease(ct);

    NSFontDescriptor *d = [NSFontDescriptor fontDescriptorWithName:@"Helvetica" size:20];
    printf("descriptor %s %g, traits %u\n", s(d.postscriptName), d.pointSize, d.symbolicTraits);
    NSFontDescriptor *bi = [d fontDescriptorWithSymbolicTraits:NSFontDescriptorTraitBold | NSFontDescriptorTraitItalic];
    NSFont *bif = [NSFont fontWithDescriptor:bi size:0];
    printf("bold italic: traits %u, font %s %g\n", bi.symbolicTraits, s(bif.fontName), bif.pointSize);
    NSFontDescriptor *ser = [d fontDescriptorWithFamily:@"Times"];
    printf("family Times: %s\n", s([NSFont fontWithDescriptor:ser size:10].fontName));
    NSFontDescriptor *big = [d fontDescriptorByAddingAttributes:@{NSFontSizeAttribute : @30}];
    printf("adding a size: %g, attributes %lu, object %s\n", big.pointSize, (unsigned long)big.fontAttributes.count,
           s([big objectForKey:NSFontNameAttribute]));
    NSFontDescriptor *fd = h.fontDescriptor;
    printf("font's descriptor size %g\n", fd.pointSize);
}

static void paragraphs(void) {
    printf("-- paragraph styles\n");
    NSParagraphStyle *def = [NSParagraphStyle defaultParagraphStyle];
    printf("default: alignment %ld, break %lu, spacing %g, multiple %g, direction %ld, tabs %lu\n", (long)def.alignment,
           (unsigned long)def.lineBreakMode, def.lineSpacing, def.lineHeightMultiple, (long)def.baseWritingDirection,
           (unsigned long)def.tabStops.count);
    NSMutableParagraphStyle *m = [[NSMutableParagraphStyle alloc] init];
    m.alignment = NSTextAlignmentCenter;
    m.lineSpacing = 3;
    m.paragraphSpacing = 6;
    m.headIndent = 4;
    m.firstLineHeadIndent = 10;
    m.lineBreakMode = NSLineBreakByCharWrapping;
    m.minimumLineHeight = 20;
    printf("set: alignment %ld, spacing %g, after %g, indents %g %g, break %lu, min %g\n", (long)m.alignment, m.lineSpacing,
           m.paragraphSpacing, m.firstLineHeadIndent, m.headIndent, (unsigned long)m.lineBreakMode, m.minimumLineHeight);
    printf("kinds: %d %d\n", [m isKindOfClass:[NSParagraphStyle class]], [m isKindOfClass:[NSMutableParagraphStyle class]]);
    CTTextAlignment a = 9;
    CGFloat sp = 0;
    CTParagraphStyleGetValueForSpecifier((__bridge CTParagraphStyleRef)m, kCTParagraphStyleSpecifierAlignment, 1, &a);
    CTParagraphStyleGetValueForSpecifier((__bridge CTParagraphStyleRef)m, kCTParagraphStyleSpecifierLineSpacingAdjustment, 8, &sp);
    printf("as a CTParagraphStyle: alignment %d, spacing %g\n", a, sp);
    NSParagraphStyle *frozen = [m copy];
    NSMutableParagraphStyle *thawed = [frozen mutableCopy];
    @try {
        ((NSMutableParagraphStyle *)frozen).alignment = NSTextAlignmentRight;
        printf("immutable set: not raised\n");
    } @catch (NSException *e) {
        printf("immutable set: %s\n", s(e.name));
    }
    @try {
        ((NSMutableParagraphStyle *)def).lineSpacing = 1;
        printf("default set: not raised\n");
    } @catch (NSException *e) {
        printf("default set: %s\n", s(e.name));
    }
    @try {
        ((NSMutableParagraphStyle *)[[NSParagraphStyle alloc] init]).alignment = NSTextAlignmentRight;
        printf("NSParagraphStyle alloc init set: not raised\n");
    } @catch (NSException *e) {
        printf("NSParagraphStyle alloc init set: %s\n", s(e.name));
    }
    thawed.alignment = NSTextAlignmentRight;
    printf("copies: frozen %ld, thawed %ld, original %ld\n", (long)frozen.alignment, (long)thawed.alignment, (long)m.alignment);
}

static int ink_rows(CGContextRef c, int *top, int *bottom, int *left, int *right, int want_red) {
    const unsigned char *px = CGBitmapContextGetData(c);
    int w = (int)CGBitmapContextGetWidth(c), h = (int)CGBitmapContextGetHeight(c), n = 0;
    *top = h, *bottom = -1, *left = w, *right = -1;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            const unsigned char *q = px + (y * w + x) * 4;
            if (!q[3]) continue;
            if (want_red && !(q[0] && !q[1] && !q[2])) continue;
            n++;
            if (y < *top) *top = y;
            if (y > *bottom) *bottom = y;
            if (x < *left) *left = x;
            if (x > *right) *right = x;
        }
    return n;
}

static void drawing(void) {
    printf("-- measuring\n");
    NSFont *f = [NSFont fontWithName:@"Helvetica" size:20];
    NSDictionary *attrs = @{NSFontAttributeName : f};
    NSSize sz = [@"Hello" sizeWithAttributes:attrs];
    CFAttributedStringRef cas = CFAttributedStringCreate(NULL, CFSTR("Hello"), (__bridge CFDictionaryRef)attrs);
    CTLineRef line = CTLineCreateWithAttributedString(cas);
    CGFloat asc, desc;
    double lw = CTLineGetTypographicBounds(line, &asc, &desc, NULL);
    printf("size %.2f x %.2f; CoreText %.2f x %.2f\n", sz.width, sz.height, lw, asc + desc);
    CFRelease(line);
    CFRelease(cas);
    NSSize dflt = [@"Hello" sizeWithAttributes:nil];
    NSSize h12 = [@"Hello" sizeWithAttributes:@{NSFontAttributeName : [NSFont fontWithName:@"Helvetica" size:12]}];
    printf("no attributes is Helvetica 12: %d\n", dflt.width == h12.width && dflt.height == h12.height);
    NSRect one = [@"Hello world, this wraps" boundingRectWithSize:NSMakeSize(60, 0) options:0 attributes:attrs];
    NSRect wrapped = [@"Hello world, this wraps" boundingRectWithSize:NSMakeSize(60, 0)
                                                               options:NSStringDrawingUsesLineFragmentOrigin
                                                            attributes:attrs];
    printf("one line: %.2f %.2f %.2f %.2f; wrapped at 60: width <= 60 %d, lines %.0f\n", one.origin.x, one.origin.y, one.size.width,
           one.size.height, wrapped.size.width <= 60, wrapped.size.height / sz.height);
    NSAttributedString *as = [[NSAttributedString alloc] initWithString:@"Hello" attributes:attrs];
    NSSize asz = as.size;
    NSRect ar = [as boundingRectWithSize:NSMakeSize(0, 0) options:NSStringDrawingUsesLineFragmentOrigin];
    printf("attributed: size equal %d, rect %.2f x %.2f\n", asz.width == sz.width && asz.height == sz.height, ar.size.width,
           ar.size.height);
    NSString *two = @"Hello\nworld";
    NSSize tsz = [two sizeWithAttributes:attrs];
    printf("two lines: height twice %d\n", tsz.height > 1.9 * sz.height && tsz.height < 2.1 * sz.height);

    printf("-- drawing\n");
    [@"Hello" drawAtPoint:NSMakePoint(0, 0) withAttributes:attrs]; /* no context: a warning, nothing else */
    printf("no context: %s\n", [NSGraphicsContext currentContext] ? "has one" : "none");
    int W = 200, H = 60;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:gc];
    printf("current: %d, flipped %d, CGContext %d\n", [NSGraphicsContext currentContext] == gc, gc.isFlipped, gc.CGContext == c);
    CGFloat red[4] = {1, 0, 0, 1};
    CGColorRef rc = CGColorCreate(rgb, red);
    NSDictionary *redattrs = @{NSFontAttributeName : f, NSForegroundColorAttributeName : (__bridge id)rc};
    [@"Hello" drawAtPoint:NSMakePoint(10, 10) withAttributes:redattrs];
    int t, b, l, r;
    int n = ink_rows(c, &t, &b, &l, &r, 0), reds = ink_rows(c, &t, &b, &l, &r, 1);
    ink_rows(c, &t, &b, &l, &r, 0);
    /* Unflipped: the point is the bottom left of the line box. */
    printf("unflipped: ink %d, red %d, rows %d..%d within %.0f..%.0f %d, columns from %d to %d within %.0f %d\n", n > 50, reds > 30, t, b,
           H - 10 - sz.height, (double)H - 10, t >= H - 10 - sz.height - 1 && b <= H - 10, l, r, 10 + sz.width, l >= 10 && r <= 10 + sz.width + 1);
    memset(CGBitmapContextGetData(c), 0, W * H * 4);
    /* Flipped, as a flipped view's context is: y down, the point is the
     * top left, and the text is upright. */
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, 0, H);
    CGContextScaleCTM(c, 1, -1);
    NSGraphicsContext *fl = [NSGraphicsContext graphicsContextWithCGContext:c flipped:YES];
    [NSGraphicsContext setCurrentContext:fl];
    [@"T" drawAtPoint:NSMakePoint(10, 10) withAttributes:attrs];
    ink_rows(c, &t, &b, &l, &r, 0);
    const unsigned char *px = CGBitmapContextGetData(c);
    int toprow = 0, botrow = 0;
    for (int x = l; x <= r; x++) {
        toprow += px[(t * W + x) * 4 + 3] > 0;
        botrow += px[(b * W + x) * 4 + 3] > 0;
    }
    printf("flipped: rows %d..%d from 10 %d, upright T (top row wider) %d\n", t, b, t >= 10 && b <= 10 + sz.height, toprow > botrow);
    CGContextRestoreGState(c);
    memset(CGBitmapContextGetData(c), 0, W * H * 4);
    /* In a rectangle: wrapped and clipped. */
    [NSGraphicsContext setCurrentContext:gc];
    NSMutableParagraphStyle *centre = [[NSMutableParagraphStyle alloc] init];
    centre.alignment = NSTextAlignmentCenter;
    [@"Some long text that wraps and is clipped" drawInRect:NSMakeRect(20, 5, 80, 45)
                                             withAttributes:@{NSFontAttributeName : f, NSParagraphStyleAttributeName : centre}];
    ink_rows(c, &t, &b, &l, &r, 0);
    printf("in a rectangle: inside %d (rows %d..%d, columns %d..%d)\n", t >= H - 50 && b < H - 5 && l >= 20 && r < 100, t, b, l, r);
    memset(CGBitmapContextGetData(c), 0, W * H * 4);
    NSMutableAttributedString *mas = [[NSMutableAttributedString alloc] initWithString:@"A B" attributes:attrs];
    [mas addAttribute:NSForegroundColorAttributeName value:(__bridge id)rc range:NSMakeRange(2, 1)];
    [mas drawAtPoint:NSMakePoint(0, 0)];
    int blackleft = 0, redright = 0;
    px = CGBitmapContextGetData(c);
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            const unsigned char *q = px + (y * W + x) * 4;
            if (q[3] == 255 && !q[0] && !q[1] && !q[2]) blackleft += x < 15;
            if (q[3] == 255 && q[0] == 255 && !q[1]) redright += x > 15;
        }
    printf("attributed drawing: black A %d, red B %d\n", blackleft > 10, redright > 10);
    /* An NSColor as the text colour (A4), including a system colour
     * resolved for the current appearance. */
    memset(CGBitmapContextGetData(c), 0, W * H * 4);
    [@"B" drawAtPoint:NSMakePoint(0, 0) withAttributes:@{NSFontAttributeName : f, NSForegroundColorAttributeName : [NSColor blueColor]}];
    [@"B" drawAtPoint:NSMakePoint(40, 0)
        withAttributes:@{NSFontAttributeName : f, NSForegroundColorAttributeName : [NSColor windowBackgroundColor]}];
    int blue = 0, bg = 0;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            const unsigned char *q = px + (y * W + x) * 4;
            if (q[3] == 255 && !q[0] && !q[1] && q[2] == 255) blue += x < 30;
            if (q[3] == 255 && q[0] == 233 && q[1] == 237 && q[2] == 245) bg += x >= 40;
        }
    printf("NSColor text: blue %d, windowBackgroundColor %d\n", blue > 10, bg > 10);
    [NSGraphicsContext restoreGraphicsState];
    printf("restored: %s\n", [NSGraphicsContext currentContext] ? "a context" : "none");
    printf("non-bitmap refused: %d\n", [NSGraphicsContext graphicsContextWithCGContext:(CGContextRef)rc flipped:NO] == nil);
    CGColorRelease(rc);
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
}

int main(void) {
    @autoreleasepool {
        fonts();
        paragraphs();
        drawing();
    }
    return 0;
}
