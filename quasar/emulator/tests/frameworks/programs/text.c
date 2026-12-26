/* CoreText (docs/FRAMEWORKS.md §6b, docs/APPKIT.md A3): fonts and
 * descriptors over Pango and fontconfig. Quasar's own numbers are
 * checked for consistency, not macOS's (AD-6). */
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>

int printf(const char *, ...);
void *memset(void *, int, unsigned long);

static void show(const char *label, CFStringRef s) {
    char b[128] = "(null)";
    if (s) CFStringGetCString(s, b, sizeof b, kCFStringEncodingUTF8);
    printf("%s %s\n", label, b);
}

static void fonts(void) {
    printf("-- fonts\n");
    CTFontRef f = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
    CFStringRef ps = CTFontCopyPostScriptName(f), fam = CTFontCopyFamilyName(f), full = CTFontCopyFullName(f);
    show("Helvetica is", fam);
    show("  PostScript", ps);
    show("  full", full);
    printf("  size %g, ascent %.3f, descent %.3f, leading %.3f, units per em %u\n", CTFontGetSize(f), CTFontGetAscent(f),
           CTFontGetDescent(f), CTFontGetLeading(f), CTFontGetUnitsPerEm(f));
    printf("  cap height %.3f, x height %.3f, underline %.3f / %.3f, traits %#x\n", CTFontGetCapHeight(f), CTFontGetXHeight(f),
           CTFontGetUnderlinePosition(f), CTFontGetUnderlineThickness(f), CTFontGetSymbolicTraits(f));
    CFRelease(ps);
    CFRelease(fam);
    CFRelease(full);
    const char *names[] = {"Helvetica-Bold", "Times-Italic", "Menlo-Regular", "Courier New", ".AppleSystemUIFont", "Arial BoldItalic",
                           "NoSuchFontAnywhere"};
    for (int i = 0; i < 7; i++) {
        CFStringRef n = CFStringCreateWithCString(NULL, names[i], kCFStringEncodingUTF8);
        CTFontRef g = CTFontCreateWithName(n, 0, NULL);
        CFStringRef p = CTFontCopyPostScriptName(g);
        char b[96];
        CFStringGetCString(p, b, sizeof b, kCFStringEncodingUTF8);
        printf("%s -> %s, size %g, traits %#x\n", names[i], b, CTFontGetSize(g), CTFontGetSymbolicTraits(g));
        CFRelease(p);
        CFRelease(g);
        CFRelease(n);
    }
    UniChar chars[3] = {'A', 'W', 0x05d0};
    CGGlyph glyphs[3];
    CGSize adv[3];
    bool all = CTFontGetGlyphsForCharacters(f, chars, glyphs, 3);
    double total = CTFontGetAdvancesForGlyphs(f, kCTFontOrientationHorizontal, glyphs, adv, 3);
    printf("glyphs found %d, nonzero %d %d %d, advances %.3f + %.3f + %.3f = %.3f\n", all, glyphs[0] != 0, glyphs[1] != 0,
           glyphs[2] != 0, adv[0].width, adv[1].width, adv[2].width, total);
    CGRect rects[3];
    CGRect u = CTFontGetBoundingRectsForGlyphs(f, kCTFontOrientationHorizontal, glyphs, rects, 1);
    printf("A's ink: %.2f %.2f %.2f %.2f, union %.2f\n", rects[0].origin.x, rects[0].origin.y, rects[0].size.width, rects[0].size.height,
           u.size.height);
    CTFontRef b = CTFontCreateCopyWithSymbolicTraits(f, 0, NULL, kCTFontBoldTrait, kCTFontBoldTrait);
    CFStringRef bp = CTFontCopyPostScriptName(b);
    show("bold copy", bp);
    CFRelease(bp);
    printf("  bold trait %d, size %g\n", (CTFontGetSymbolicTraits(b) & kCTFontBoldTrait) != 0, CTFontGetSize(b));
    CFRelease(b);
    CTFontRef sys = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 0, NULL);
    CTFontRef small = CTFontCreateUIFontForLanguage(kCTFontUIFontSmallSystem, 0, NULL);
    CTFontRef fixed = CTFontCreateUIFontForLanguage(kCTFontUIFontUserFixedPitch, 0, NULL);
    printf("system %g, small %g, fixed %g monospace %d, none NULL %d\n", CTFontGetSize(sys), CTFontGetSize(small), CTFontGetSize(fixed),
           (CTFontGetSymbolicTraits(fixed) & kCTFontMonoSpaceTrait) != 0, CTFontCreateUIFontForLanguage(kCTFontUIFontNone, 0, NULL) == NULL);
    CFRelease(sys);
    CFRelease(small);
    CFRelease(fixed);
    CTFontDescriptorRef d = CTFontCopyFontDescriptor(f);
    CFNumberRef sz = CTFontDescriptorCopyAttribute(d, kCTFontSizeAttribute);
    double v = 0;
    CFNumberGetValue(sz, kCFNumberDoubleType, &v);
    printf("descriptor size %g\n", v);
    CTFontDescriptorRef it = CTFontDescriptorCreateCopyWithSymbolicTraits(d, kCTFontItalicTrait, kCTFontItalicTrait);
    CTFontRef itf = CTFontCreateWithFontDescriptor(it, 30, NULL);
    printf("italic from descriptor: %d, size %g\n", (CTFontGetSymbolicTraits(itf) & kCTFontItalicTrait) != 0, CTFontGetSize(itf));
    CFRelease(itf);
    CFRelease(it);
    CFRelease(sz);
    CFRelease(d);
    CFArrayRef families = CTFontManagerCopyAvailableFontFamilyNames();
    printf("families: at least one %d\n", CFArrayGetCount(families) >= 1);
    CFRelease(families);
    CFRelease(f);
}

static CFAttributedStringRef attributed(const char *utf8, CTFontRef font, CGColorRef color) {
    CFStringRef s = CFStringCreateWithCString(NULL, utf8, kCFStringEncodingUTF8);
    const void *keys[2] = {kCTFontAttributeName, kCTForegroundColorAttributeName};
    const void *values[2] = {font, color};
    CFDictionaryRef d = CFDictionaryCreate(NULL, keys, values, color ? 2 : 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef a = CFAttributedStringCreate(NULL, s, d);
    CFRelease(d);
    CFRelease(s);
    return a;
}

static void describe_runs(CTLineRef line) {
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex i = 0; i < CFArrayGetCount(runs); i++) {
        CTRunRef r = CFArrayGetValueAtIndex(runs, i);
        CFRange sr = CTRunGetStringRange(r);
        CFIndex n = CTRunGetGlyphCount(r);
        const CGPoint *p = CTRunGetPositionsPtr(r);
        const CFIndex *ix = CTRunGetStringIndicesPtr(r);
        printf("  run %ld: string %ld+%ld, %ld glyphs, rtl %d, x", (long)i, (long)sr.location, (long)sr.length, (long)n,
               (CTRunGetStatus(r) & kCTRunStatusRightToLeft) != 0);
        for (CFIndex k = 0; k < n && k < 8; k++) printf(" %.1f@%ld", p[k].x, (long)ix[k]);
        printf("\n");
    }
}

static int ink(const unsigned char *px, int w, int x0, int y0, int x1, int y1) {
    int n = 0;
    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++) n += px[(y * w + x) * 4 + 3] > 0;
    return n;
}

static void lines(void) {
    printf("-- lines\n");
    CTFontRef f = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
    CFAttributedStringRef a = attributed("Hello, world", f, NULL);
    CTLineRef line = CTLineCreateWithAttributedString(a);
    CGFloat asc, desc, lead;
    double w = CTLineGetTypographicBounds(line, &asc, &desc, &lead);
    printf("width %.2f, ascent %.3f (font %.3f), descent %.3f (font %.3f), leading %.1f\n", w, asc, CTFontGetAscent(f), desc,
           CTFontGetDescent(f), lead);
    CFRange r = CTLineGetStringRange(line);
    printf("range %ld+%ld, glyphs %ld, trailing white %.2f\n", (long)r.location, (long)r.length, (long)CTLineGetGlyphCount(line),
           CTLineGetTrailingWhitespaceWidth(line));
    describe_runs(line);
    CGFloat o5 = CTLineGetOffsetForStringIndex(line, 5, NULL);
    printf("offset of 5 %.2f, index at it %ld, at -10 %ld, at 1000 %ld\n", o5, (long)CTLineGetStringIndexForPosition(line, CGPointMake(o5 + 0.1, 0)),
           (long)CTLineGetStringIndexForPosition(line, CGPointMake(-10, 0)), (long)CTLineGetStringIndexForPosition(line, CGPointMake(1000, 0)));
    CGRect ib = CTLineGetImageBounds(line, NULL);
    printf("image bounds inside: %d %d %d\n", ib.origin.x >= 0 && ib.origin.x < 3, ib.size.width <= w + 1 && ib.size.width > w - 6,
           ib.origin.y < 0 && ib.origin.y + ib.size.height <= asc + 0.01);
    printf("flush centre in 200: %.2f\n", CTLineGetPenOffsetForFlush(line, 0.5, 200));

    /* Advances are the sum of the glyph advances the font gives. */
    UniChar abc[3] = {'a', 'b', 'c'};
    CGGlyph g[3];
    CTFontGetGlyphsForCharacters(f, abc, g, 3);
    double fw = CTFontGetAdvancesForGlyphs(f, kCTFontOrientationHorizontal, g, NULL, 3);
    CFAttributedStringRef abcs = attributed("abc", f, NULL);
    CTLineRef abcl = CTLineCreateWithAttributedString(abcs);
    printf("abc: line %.3f, font %.3f\n", CTLineGetTypographicBounds(abcl, NULL, NULL, NULL), fw);
    CFRelease(abcl);
    CFRelease(abcs);

    /* Trailing spaces. */
    CFAttributedStringRef sp = attributed("ab  ", f, NULL);
    CTLineRef spl = CTLineCreateWithAttributedString(sp);
    printf("trailing white of \"ab  \" %.2f (two spaces)\n", CTLineGetTrailingWhitespaceWidth(spl));
    CFRelease(spl);
    CFRelease(sp);

    /* Right to left with a left-to-right number, and combining marks. */
    CFAttributedStringRef he = attributed("\xd7\xa9\xd7\x9c\xd7\x95\xd7\x9d 42", f, NULL);
    CTLineRef hel = CTLineCreateWithAttributedString(he);
    printf("Hebrew: glyphs %ld\n", (long)CTLineGetGlyphCount(hel));
    describe_runs(hel);
    printf("  first letter right of the last: %d\n", CTLineGetOffsetForStringIndex(hel, 0, NULL) > CTLineGetOffsetForStringIndex(hel, 3, NULL));
    CFRelease(hel);
    CFRelease(he);
    CFAttributedStringRef comb = attributed("e\xcc\x81x", f, NULL);
    CTLineRef combl = CTLineCreateWithAttributedString(comb);
    CFAttributedStringRef plain = attributed("ex", f, NULL);
    CTLineRef plainl = CTLineCreateWithAttributedString(plain);
    printf("e + combining acute + x: width %.2f, e + x: %.2f\n", CTLineGetTypographicBounds(combl, NULL, NULL, NULL),
           CTLineGetTypographicBounds(plainl, NULL, NULL, NULL));
    describe_runs(combl);
    CFRelease(combl);
    CFRelease(comb);
    CFRelease(plainl);
    CFRelease(plain);
    /* Arabic: joined letters, right to left. */
    CFAttributedStringRef ar = attributed("\xd8\xb3\xd9\x84\xd8\xa7\xd9\x85", f, NULL);
    CTLineRef arl = CTLineCreateWithAttributedString(ar);
    printf("Arabic: glyphs %ld\n", (long)CTLineGetGlyphCount(arl));
    describe_runs(arl);
    CTRunRef arr = CFArrayGetValueAtIndex(CTLineGetGlyphRuns(arl), 0);
    const CGPoint *ap = CTRunGetPositionsPtr(arr);
    int dec = 1;
    for (CFIndex k = 1; k < CTRunGetGlyphCount(arr); k++) dec &= ap[k].x < ap[k - 1].x;
    printf("  positions decrease in string order: %d\n", dec);
    /* Joining: the initial form of sin differs from the isolated one. */
    UniChar sin = 0x0633;
    CGGlyph isolated;
    CTFontGetGlyphsForCharacters(f, &sin, &isolated, 1);
    printf("  sin shaped to a joining form: %d\n", CTRunGetGlyphsPtr(arr)[0] != isolated);
    CFRelease(arl);
    CFRelease(ar);
    /* A mark over a capital is raised: its position has a y offset. */
    CFAttributedStringRef xm = attributed("X\xcc\x81", f, NULL);
    CTLineRef xml = CTLineCreateWithAttributedString(xm);
    CTRunRef xr = CFArrayGetValueAtIndex(CTLineGetGlyphRuns(xml), 0);
    if (CTRunGetGlyphCount(xr) == 2)
        printf("X + combining acute: mark raised %d, over the X %d\n", CTRunGetPositionsPtr(xr)[1].y > 0,
               CTRunGetPositionsPtr(xr)[1].x < CTRunGetPositionsPtr(xr)[0].x + 14);
    else
        printf("X + combining acute: %ld glyphs\n", (long)CTRunGetGlyphCount(xr));
    CFRelease(xml);
    CFRelease(xm);
    /* Surrogate pairs keep UTF-16 indices. */
    CFAttributedStringRef sur = attributed("a\xf0\x9d\x90\x80" "b", f, NULL);
    CTLineRef surl = CTLineCreateWithAttributedString(sur);
    CFRange sr = CTLineGetStringRange(surl);
    printf("surrogates: range %ld+%ld\n", (long)sr.location, (long)sr.length);
    describe_runs(surl);
    CFRelease(surl);
    CFRelease(sur);

    /* Two fonts give two runs. */
    CFMutableAttributedStringRef two = CFAttributedStringCreateMutableCopy(NULL, 0, a);
    CTFontRef bold = CTFontCreateCopyWithSymbolicTraits(f, 0, NULL, kCTFontBoldTrait, kCTFontBoldTrait);
    CFAttributedStringSetAttribute(two, CFRangeMake(7, 5), kCTFontAttributeName, bold);
    CTLineRef twol = CTLineCreateWithAttributedString(two);
    printf("two fonts: wider %d\n", CTLineGetTypographicBounds(twol, NULL, NULL, NULL) > w);
    describe_runs(twol);
    CFDictionaryRef ra = CTRunGetAttributes(CFArrayGetValueAtIndex(CTLineGetGlyphRuns(twol), 1));
    printf("  second run's font is the bold one: %d\n", CFDictionaryGetValue(ra, kCTFontAttributeName) == bold);
    CFRelease(twol);
    CFRelease(two);
    CFRelease(bold);

    /* Drawing: black text by default, at the text position, y up. */
    int W = 200, H = 40;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    const unsigned char *px = CGBitmapContextGetData(c);
    CGContextSetTextPosition(c, 10, 10);
    CTLineDraw(line, c);
    CGPoint tp = CGContextGetTextPosition(c);
    printf("drawn: ink above the baseline %d, below the descent none %d, left of 9 none %d, position kept %g %g\n",
           ink(px, W, 10, H - 10 - 15, 60, H - 10) > 50, ink(px, W, 0, H - 4, W, H) == 0, ink(px, W, 0, 0, 9, H) == 0, tp.x, tp.y);
    int x0 = -1;
    for (int x = 0; x < W && x0 < 0; x++)
        for (int y = 0; y < H; y++)
            if (px[(y * W + x) * 4 + 3]) { x0 = x; break; }
    printf("first inked column %d\n", x0);
    int k = ((H - 10 - 8) * W + 12) * 4;
    int any = 0;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            const unsigned char *q = px + (y * W + x) * 4;
            if (q[3] == 255 && (q[0] || q[1] || q[2])) any = 1;
        }
    printf("opaque pixels are black: %d (%d)\n", !any, k > 0);
    /* The ink lies within the measured image bounds (to a pixel). */
    {
        int t = H, b = -1, l = W, r = -1;
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++)
                if (px[(y * W + x) * 4 + 3]) {
                    if (y < t) t = y;
                    if (y > b) b = y;
                    if (x < l) l = x;
                    if (x > r) r = x;
                }
        CGRect ib2 = CTLineGetImageBounds(line, c);
        double bx0 = 10 + ib2.origin.x, bx1 = bx0 + ib2.size.width;
        double by0 = H - (10 + ib2.origin.y + ib2.size.height), by1 = H - (10 + ib2.origin.y);
        printf("ink within image bounds: %d\n", l >= bx0 - 1 && r <= bx1 + 1 && t >= by0 - 1 && b <= by1 + 1);
    }
    /* A coloured run, and the context colour with FromContext. */
    memset((void *)px, 0, W * H * 4);
    CGFloat red[4] = {1, 0, 0, 1};
    CGColorRef rc = CGColorCreate(rgb, red);
    CFAttributedStringRef ra2 = attributed("IIII", f, rc);
    CTLineRef rl = CTLineCreateWithAttributedString(ra2);
    CGContextSetTextPosition(c, 5, 10);
    CTLineDraw(rl, c);
    int reds = 0, others = 0;
    for (int i = 0; i < W * H; i++) {
        const unsigned char *q = px + i * 4;
        if (q[3] == 255) {
            if (q[0] == 255 && !q[1] && !q[2]) reds++;
            else others++;
        }
    }
    printf("red run: red pixels %d, other opaque %d\n", reds > 20, others);
    CFRelease(rl);
    CFRelease(ra2);
    memset((void *)px, 0, W * H * 4);
    CFMutableAttributedStringRef fc = CFAttributedStringCreateMutable(NULL, 0);
    CFAttributedStringReplaceString(fc, CFRangeMake(0, 0), CFSTR("IIII"));
    CFAttributedStringSetAttribute(fc, CFRangeMake(0, 4), kCTFontAttributeName, f);
    CFAttributedStringSetAttribute(fc, CFRangeMake(0, 2), kCTForegroundColorFromContextAttributeName, kCFBooleanTrue);
    CTLineRef fcl = CTLineCreateWithAttributedString(fc);
    CGContextSetRGBFillColor(c, 0, 0, 1, 1);
    CTLineDraw(fcl, c);
    int blue_left = 0, black_right = 0;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            const unsigned char *q = px + (y * W + x) * 4;
            if (q[3] == 255 && q[2] == 255 && !q[0] && !q[1] && x < 5 + o5 / 2) blue_left++;
            if (q[3] == 255 && !q[0] && !q[1] && !q[2]) black_right++;
        }
    printf("from context: blue %d, black %d\n", blue_left > 10, black_right > 10);
    CFRelease(fcl);
    CFRelease(fc);
    /* The text matrix scales; the CTM moves. */
    memset((void *)px, 0, W * H * 4);
    CGContextSetTextMatrix(c, CGAffineTransformMakeScale(2, 2));
    CGContextSetTextPosition(c, 0, 0);
    CGContextTranslateCTM(c, 5, 5);
    CGAffineTransform tm = CGContextGetTextMatrix(c);
    CFAttributedStringRef i1 = attributed("I", f, NULL);
    CTLineRef il = CTLineCreateWithAttributedString(i1);
    CTLineDraw(il, c);
    int top = H;
    for (int y = 0; y < H && top == H; y++)
        for (int x = 0; x < W; x++)
            if (px[(y * W + x) * 4 + 3]) { top = y; break; }
    printf("text matrix %g: the I is %d rows tall (twice the 20-point I)\n", tm.a, 35 - top);
    CGContextSetTextMatrix(c, CGAffineTransformIdentity);
    CGContextSetTextDrawingMode(c, kCGTextStroke);
    CFRelease(il);
    CFRelease(i1);
    /* Kerning adds after each character; underline and strikethrough
     * draw lines; global alpha scales the ink. */
    {
        CFMutableAttributedStringRef k = CFAttributedStringCreateMutable(NULL, 0);
        CFAttributedStringReplaceString(k, CFRangeMake(0, 0), CFSTR("IIII"));
        CFAttributedStringSetAttribute(k, CFRangeMake(0, 4), kCTFontAttributeName, f);
        CTLineRef k0 = CTLineCreateWithAttributedString(k);
        double kw0 = CTLineGetTypographicBounds(k0, NULL, NULL, NULL);
        double three = 3;
        CFNumberRef kn = CFNumberCreate(NULL, kCFNumberDoubleType, &three);
        CFAttributedStringSetAttribute(k, CFRangeMake(0, 4), kCTKernAttributeName, kn);
        CTLineRef k1 = CTLineCreateWithAttributedString(k);
        printf("kern 3 on four characters: width grows by %.2f (between them)\n", CTLineGetTypographicBounds(k1, NULL, NULL, NULL) - kw0);
        CFRelease(k1);
        CFRelease(kn);
        CFAttributedStringRemoveAttribute(k, CFRangeMake(0, 4), kCTKernAttributeName);
        int styles[3] = {kCTUnderlineStyleSingle, kCTUnderlineStyleDouble, 0};
        int rows[3];
        for (int u = 0; u < 3; u++) {
            memset((void *)px, 0, W * H * 4);
            CGContextSetTextMatrix(c, CGAffineTransformIdentity);
            CGContextSetTextPosition(c, 10, 20);
            CFNumberRef un = CFNumberCreate(NULL, kCFNumberIntType, &styles[u]);
            CFAttributedStringSetAttribute(k, CFRangeMake(0, 4), kCTUnderlineStyleAttributeName, un);
            if (u == 2) {
                int one = 1;
                CFNumberRef sn = CFNumberCreate(NULL, kCFNumberIntType, &one);
                CFAttributedStringSetAttribute(k, CFRangeMake(0, 4), CFSTR("NSStrikethrough"), sn);
                CFRelease(sn);
            }
            CFRelease(un);
            CTLineRef kl = CTLineCreateWithAttributedString(k);
            CTLineDraw(kl, c);
            CFRelease(kl);
            /* Rows below the baseline with ink across the gaps between
             * the I's; and, for strikethrough, rows above it. (The CTM
             * still moves by 5, 5: the baseline is at y 25, the text
             * starts at x 15.) */
            int n = 0;
            for (int y = 0; y < H; y++) {
                int across = 1;
                for (int x = 17; x < 33; x++) across &= px[(y * W + x) * 4 + 3] > 64;
                if (across && (u == 2 ? y < H - 25 : y >= H - 25)) n++;
            }
            rows[u] = n;
        }
        printf("underline rows: single %d, double more %d; strikethrough rows above the baseline %d\n", rows[0] > 0,
               rows[1] > rows[0], rows[2] > 0);
        memset((void *)px, 0, W * H * 4);
        CGContextSetAlpha(c, 0.5);
        CGContextSetTextPosition(c, 10, 20);
        CTLineDraw(k0, c);
        CGContextSetAlpha(c, 1);
        int maxa = 0;
        for (int i = 0; i < W * H; i++)
            if (px[i * 4 + 3] > maxa) maxa = px[i * 4 + 3];
        printf("global alpha 0.5: darkest %d\n", maxa);
        CFRelease(k0);
        CFRelease(k);
    }
    CTLineDraw(line, NULL);
    printf("NULL line and context survive: %d\n", CTLineGetTypographicBounds(NULL, NULL, NULL, NULL) == 0);
    CGContextRelease(c);
    CGColorRelease(rc);
    CGColorSpaceRelease(rgb);
    CFRelease(line);
    CFRelease(a);
    CFRelease(f);
}

static CTParagraphStyleRef style(CTTextAlignment align, CTLineBreakMode mode, CGFloat spacing, CGFloat head) {
    CTParagraphStyleSetting set[4] = {{kCTParagraphStyleSpecifierAlignment, sizeof align, &align},
                                      {kCTParagraphStyleSpecifierLineBreakMode, sizeof mode, &mode},
                                      {kCTParagraphStyleSpecifierParagraphSpacing, sizeof spacing, &spacing},
                                      {kCTParagraphStyleSpecifierHeadIndent, sizeof head, &head}};
    return CTParagraphStyleCreate(set, 4);
}

static void show_frame(CTFrameRef fr) {
    CFArrayRef ls = CTFrameGetLines(fr);
    CFIndex n = CFArrayGetCount(ls);
    CGPoint o[16];
    CTFrameGetLineOrigins(fr, CFRangeMake(0, 0), o);
    CFRange v = CTFrameGetVisibleStringRange(fr);
    printf("  %ld lines, visible %ld+%ld\n", (long)n, (long)v.location, (long)v.length);
    for (CFIndex i = 0; i < n && i < 16; i++) {
        CFRange r = CTLineGetStringRange(CFArrayGetValueAtIndex(ls, i));
        double w = CTLineGetTypographicBounds(CFArrayGetValueAtIndex(ls, i), NULL, NULL, NULL);
        printf("  line %ld: %ld+%ld at %.2f, %.2f, width %.2f\n", (long)i, (long)r.location, (long)r.length, o[i].x, o[i].y, w);
    }
}

static void frames(void) {
    printf("-- frames\n");
    CTFontRef f = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    CFAttributedStringRef a = attributed("The quick brown fox jumps over the lazy dog.\nSecond paragraph.\n\nAfter an empty one.", f, NULL);
    CTFramesetterRef fs = CTFramesetterCreateWithAttributedString(a);
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathAddRect(p, NULL, CGRectMake(10, 20, 120, 200));
    CTFrameRef fr = CTFramesetterCreateFrame(fs, CFRangeMake(0, 0), p, NULL);
    printf("word wrapping in 120 x 200:\n");
    show_frame(fr);
    printf("  path kept %d, string range %ld\n", CTFrameGetPath(fr) == p, (long)CTFrameGetStringRange(fr).length);
    {
        /* Indices in a later paragraph are the whole string's. */
        CTLineRef l3 = CFArrayGetValueAtIndex(CTFrameGetLines(fr), 3);
        CTRunRef r3 = CFArrayGetValueAtIndex(CTLineGetGlyphRuns(l3), 0);
        CFRange rr = CTRunGetStringRange(r3);
        printf("  line 3's run: %ld+%ld, first index %ld, offset of 52 %.2f, index at that offset %ld\n", (long)rr.location,
               (long)rr.length, (long)CTRunGetStringIndicesPtr(r3)[0], CTLineGetOffsetForStringIndex(l3, 52, NULL),
               (long)CTLineGetStringIndexForPosition(l3, CGPointMake(CTLineGetOffsetForStringIndex(l3, 52, NULL) + 0.1, 0)));
    }
    CFRange fit;
    CGSize sz = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRangeMake(0, 0), NULL, CGSizeMake(120, 1e9), &fit);
    printf("  suggested %.2f x %.2f, fits %ld\n", sz.width, sz.height, (long)fit.length);
    CGSize one = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRangeMake(0, 19), NULL, CGSizeMake(1e9, 1e9), NULL);
    printf("  unlimited first 19 characters: %.2f x %.2f\n", one.width, one.height);
    CFRelease(fr);
    /* A short box keeps the lines that fit. */
    CGMutablePathRef shortp = CGPathCreateMutable();
    CGPathAddRect(shortp, NULL, CGRectMake(0, 0, 120, 30));
    fr = CTFramesetterCreateFrame(fs, CFRangeMake(0, 0), shortp, NULL);
    printf("30 high:\n");
    show_frame(fr);
    CFRelease(fr);
    /* A sub-range. */
    fr = CTFramesetterCreateFrame(fs, CFRangeMake(45, 18), p, NULL);
    printf("range 45+18:\n");
    show_frame(fr);
    CFRelease(fr);
    CFRelease(fs);

    /* Alignment, char wrapping, paragraph spacing, head indent. */
    const char *names[] = {"right", "center", "char wrap", "spacing 10 + indent 8", "justified"};
    CTParagraphStyleRef styles[5] = {style(kCTTextAlignmentRight, 0, 0, 0), style(kCTTextAlignmentCenter, 0, 0, 0),
                                     style(kCTTextAlignmentLeft, kCTLineBreakByCharWrapping, 0, 0), style(kCTTextAlignmentLeft, 0, 10, 8),
                                     style(kCTTextAlignmentJustified, 0, 0, 0)};
    for (int i = 0; i < 5; i++) {
        CFMutableAttributedStringRef m = CFAttributedStringCreateMutableCopy(NULL, 0, a);
        CFAttributedStringSetAttribute(m, CFRangeMake(0, CFAttributedStringGetLength(m)), kCTParagraphStyleAttributeName, styles[i]);
        CTFramesetterRef ms = CTFramesetterCreateWithAttributedString(m);
        CTFrameRef mf = CTFramesetterCreateFrame(ms, CFRangeMake(0, 0), p, NULL);
        printf("%s:\n", names[i]);
        show_frame(mf);
        if (i == 4) {
            CTLineRef l0 = CFArrayGetValueAtIndex(CTFrameGetLines(mf), 0);
            printf("  justified first line fills: %d\n", CTLineGetTypographicBounds(l0, NULL, NULL, NULL) - CTLineGetTrailingWhitespaceWidth(l0) > 119);
        }
        CFRelease(mf);
        CFRelease(ms);
        CFRelease(m);
    }
    {
        CGFloat two = 2, before = 7;
        CTParagraphStyleSetting set[2] = {{kCTParagraphStyleSpecifierLineHeightMultiple, sizeof two, &two},
                                          {kCTParagraphStyleSpecifierParagraphSpacingBefore, sizeof before, &before}};
        CTParagraphStyleRef ps = CTParagraphStyleCreate(set, 2);
        CFMutableAttributedStringRef m = CFAttributedStringCreateMutableCopy(NULL, 0, a);
        CFAttributedStringSetAttribute(m, CFRangeMake(0, CFAttributedStringGetLength(m)), kCTParagraphStyleAttributeName, ps);
        CTFramesetterRef ms = CTFramesetterCreateWithAttributedString(m);
        CTFrameRef mf = CTFramesetterCreateFrame(ms, CFRangeMake(0, 0), p, NULL);
        printf("line height x2, 7 before paragraphs:\n");
        show_frame(mf);
        CFRelease(mf);
        CFRelease(ms);
        CFRelease(m);
        CFRelease(ps);
    }
    CTTextAlignment got = 9;
    CGFloat sp = 0;
    printf("style values: %d %d, alignment %d, spacing %g, wrong size refused %d\n",
           CTParagraphStyleGetValueForSpecifier(styles[1], kCTParagraphStyleSpecifierAlignment, sizeof got, &got),
           CTParagraphStyleGetValueForSpecifier(styles[3], kCTParagraphStyleSpecifierParagraphSpacing, sizeof sp, &sp), got, sp,
           !CTParagraphStyleGetValueForSpecifier(styles[1], kCTParagraphStyleSpecifierAlignment, 8, &sp));
    CTParagraphStyleRef dflt = CTParagraphStyleCreate(NULL, 0);
    CTParagraphStyleGetValueForSpecifier(dflt, kCTParagraphStyleSpecifierAlignment, 1, &got);
    printf("default alignment natural %d\n", got == kCTTextAlignmentNatural);
    CTParagraphStyleSetting bad = {kCTParagraphStyleSpecifierAlignment, 4, &got};
    CFRelease(CTParagraphStyleCreate(&bad, 1));
    CFRelease(dflt);
    for (int i = 0; i < 5; i++) CFRelease(styles[i]);

    /* Trailing spaces at a paragraph's end do not count when aligning
     * right: the visible text ends at the edge. */
    {
        CTParagraphStyleRef right = style(kCTTextAlignmentRight, 0, 0, 0);
        CFAttributedStringRef sp0 = attributed("ab   ", f, NULL);
        CFMutableAttributedStringRef sp = CFAttributedStringCreateMutableCopy(NULL, 0, sp0);
        CFRelease(sp0);
        CFAttributedStringSetAttribute(sp, CFRangeMake(0, 5), kCTParagraphStyleAttributeName, right);
        CTFramesetterRef ss = CTFramesetterCreateWithAttributedString(sp);
        CTFrameRef sf = CTFramesetterCreateFrame(ss, CFRangeMake(0, 0), p, NULL);
        CTLineRef l0 = CFArrayGetValueAtIndex(CTFrameGetLines(sf), 0);
        CGPoint o0;
        CTFrameGetLineOrigins(sf, CFRangeMake(0, 1), &o0);
        double vis = CTLineGetTypographicBounds(l0, NULL, NULL, NULL) - CTLineGetTrailingWhitespaceWidth(l0);
        printf("right-aligned \"ab   \": visible end at %.2f\n", o0.x + vis);
        CFRelease(sf);
        CFRelease(ss);
        CFRelease(sp);
        CFRelease(right);
    }
    /* Right to left paragraphs align right by default. */
    CFAttributedStringRef he = attributed("\xd7\xa9\xd7\x9c\xd7\x95\xd7\x9d", f, NULL);
    CTFramesetterRef hs = CTFramesetterCreateWithAttributedString(he);
    CTFrameRef hf = CTFramesetterCreateFrame(hs, CFRangeMake(0, 0), p, NULL);
    printf("Hebrew:\n");
    show_frame(hf);

    /* Drawing a frame: ink inside the box only. */
    int W = 160, H = 240;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    const unsigned char *px = CGBitmapContextGetData(c);
    CTFramesetterRef ds = CTFramesetterCreateWithAttributedString(a);
    CTFrameRef df = CTFramesetterCreateFrame(ds, CFRangeMake(0, 0), p, NULL);
    CGContextSetTextPosition(c, 3, 4);
    CTFrameDraw(df, c);
    CGPoint kept = CGContextGetTextPosition(c);
    printf("text position kept by CTFrameDraw: %g %g\n", kept.x, kept.y);
    /* Antialiasing may reach one pixel past a glyph's box. */
    int inside = ink(px, W, 9, H - 221, 132, H - 19), all = ink(px, W, 0, 0, W, H);
    printf("frame drawn: ink %d, all inside (within a pixel) %d\n", inside > 100, inside == all);
    CTFrameDraw(hf, NULL);
    CFRelease(df);
    CFRelease(ds);
    CFRelease(hf);
    CFRelease(hs);
    CFRelease(he);
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
    printf("non-path refused: %d\n", CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(a), CFRangeMake(0, 0), (CGPathRef)f, NULL) == NULL);
    CGPathRelease(p);
    CGPathRelease(shortp);
    CFRelease(a);
    CFRelease(f);
}

/* Without Pango: everything that needs a font is refused. */
static void nopango(void) {
    CTFontRef f = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    CTFontRef u = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 0, NULL);
    CFAttributedStringRef a = CFAttributedStringCreate(NULL, CFSTR("x"), NULL);
    CTLineRef l = CTLineCreateWithAttributedString(a);
    CTFramesetterRef fs = CTFramesetterCreateWithAttributedString(a);
    printf("no Pango: font %d, UI font %d, line %d, framesetter %d\n", f == NULL, u == NULL, l == NULL, fs == NULL);
    CTParagraphStyleRef p = CTParagraphStyleCreate(NULL, 0);
    printf("paragraph styles need no font: %d\n", p != NULL);
    CFRelease(p);
    CFRelease(a);
}

/* The expected image: text drawn at 16 points, one character per pixel
 * (# for alpha 128 or more, + for less, . for none). */
static void picture(const char *utf8) {
    int W = 64, H = 22;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    CTFontRef f = CTFontCreateWithName(CFSTR("Helvetica"), 16, NULL);
    CFAttributedStringRef a = attributed(utf8, f, NULL);
    CTLineRef l = CTLineCreateWithAttributedString(a);
    CGContextSetTextPosition(c, 2, 6);
    CTLineDraw(l, c);
    const unsigned char *px = CGBitmapContextGetData(c);
    for (int y = 0; y < H; y++) {
        char row[80];
        for (int x = 0; x < W; x++) {
            unsigned char v = px[(y * W + x) * 4 + 3];
            row[x] = v >= 128 ? '#' : v ? '+' : '.';
        }
        row[W] = 0;
        printf("  %s\n", row);
    }
    CFRelease(l);
    CFRelease(a);
    CFRelease(f);
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
}

static void pictures(void) {
    printf("-- images\n");
    printf("Ag:\n");
    picture("Ag");
    printf("Hebrew shalom:\n");
    picture("\xd7\xa9\xd7\x9c\xd7\x95\xd7\x9d");
    printf("Arabic salam:\n");
    picture("\xd8\xb3\xd9\x84\xd8\xa7\xd9\x85");
}

/* CFAttributedString (FRAMEWORKS.md §3), the C API over NSAttributedString. */
static void attributes(void) {
    printf("-- attributed strings\n");
    CFStringRef k1 = CFSTR("one"), k2 = CFSTR("two");
    const void *keys[2] = {k1, k2};
    const void *vals[2] = {kCFBooleanTrue, kCFBooleanFalse};
    CFDictionaryRef both = CFDictionaryCreate(NULL, keys, vals, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionaryRef first = CFDictionaryCreate(NULL, keys, vals, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef a = CFAttributedStringCreate(NULL, CFSTR("hello world"), both);
    CFRange r;
    printf("length %ld, attributes %ld\n", (long)CFAttributedStringGetLength(a), (long)CFDictionaryGetCount(CFAttributedStringGetAttributes(a, 3, &r)));
    printf("  effective %ld+%ld\n", (long)r.location, (long)r.length);
    CFMutableAttributedStringRef m = CFAttributedStringCreateMutableCopy(NULL, 0, a);
    CFAttributedStringBeginEditing(m);
    CFAttributedStringSetAttributes(m, CFRangeMake(0, 5), first, false);
    printf("added without clearing: %ld\n", (long)CFDictionaryGetCount(CFAttributedStringGetAttributes(m, 0, NULL)));
    CFAttributedStringSetAttributes(m, CFRangeMake(0, 5), first, true);
    printf("replaced (clearing): %ld, effective ", (long)CFDictionaryGetCount(CFAttributedStringGetAttributes(m, 0, &r)));
    printf("%ld+%ld\n", (long)r.location, (long)r.length);
    CFAttributedStringRemoveAttribute(m, CFRangeMake(6, 5), k2);
    printf("removed two from world: %d, one still %d\n", CFAttributedStringGetAttribute(m, 8, k2, NULL) == NULL,
           CFAttributedStringGetAttribute(m, 8, k1, NULL) == kCFBooleanTrue);
    CFAttributedStringReplaceString(m, CFRangeMake(0, 5), CFSTR("goodbye"));
    char b[64];
    CFStringGetCString(CFAttributedStringGetString(m), b, sizeof b, kCFStringEncodingUTF8);
    printf("replaced string: %s, length %ld\n", b, (long)CFAttributedStringGetLength(m));
    CFAttributedStringRef sub = CFAttributedStringCreateWithSubstring(NULL, m, CFRangeMake(8, 5));
    CFStringGetCString(CFAttributedStringGetString(sub), b, sizeof b, kCFStringEncodingUTF8);
    printf("substring: %s, one %d\n", b, CFAttributedStringGetAttribute(sub, 0, k1, NULL) == kCFBooleanTrue);
    CFAttributedStringReplaceAttributedString(m, CFRangeMake(0, 7), sub);
    CFStringGetCString(CFAttributedStringGetString(m), b, sizeof b, kCFStringEncodingUTF8);
    printf("replaced with attributed: %s\n", b);
    CFRange longest;
    CFAttributedStringGetAttributesAndLongestEffectiveRange(m, 0, CFRangeMake(0, CFAttributedStringGetLength(m)), &longest);
    printf("longest effective at 0: %ld+%ld\n", (long)longest.location, (long)longest.length);
    CFAttributedStringEndEditing(m);
    CFAttributedStringRef copy = CFAttributedStringCreateCopy(NULL, m);
    printf("copy equal length %d\n", CFAttributedStringGetLength(copy) == CFAttributedStringGetLength(m));
    CFRelease(copy);
    CFRelease(sub);
    CFRelease(m);
    CFRelease(a);
    CFRelease(first);
    CFRelease(both);
}

/* Random text (a fixed seed): lone surrogates, controls, newlines, marks,
 * Hebrew, Arabic, CJK and emoji, set as lines and in frames of odd sizes.
 * Nothing may crash; a line covers its string; a frame's lines cover the
 * visible range in order without gaps. */
static unsigned rnd_state = 12345;
static unsigned rnd(void) {
    rnd_state = rnd_state * 1103515245u + 12345u;
    return rnd_state >> 8;
}
static void fuzz(void) {
    printf("-- random text\n");
    static const UniChar pool[] = {'a', 'Z', ' ', ' ', '\n', '\r', '\t', 0, 0x301, 0x5d0, 0x5e9, 0x627, 0x644, 0x4e2d, 0xd83d, 0xde00,
                                   0xdc00, 0xd800, 0x2028, 0x2029, 0x200b, 0xfffd, '.', '-', 0x0e01, 0x0e31};
    CTFontRef f = CTFontCreateWithName(CFSTR("Helvetica"), 11, NULL);
    CTFontRef g = CTFontCreateWithName(CFSTR("Times-Bold"), 17, NULL);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 64, 64, 8, 256, rgb, kCGImageAlphaPremultipliedLast);
    int bad = 0, lines = 0, frames = 0;
    for (int round = 0; round < 300; round++) {
        UniChar u[64];
        int n = (int)(rnd() % 40);
        for (int i = 0; i < n; i++) u[i] = pool[rnd() % (sizeof pool / sizeof pool[0])];
        CFStringRef str = CFStringCreateWithCharacters(NULL, u, n);
        CFMutableAttributedStringRef m = CFAttributedStringCreateMutable(NULL, 0);
        CFAttributedStringReplaceString(m, CFRangeMake(0, 0), str);
        if (n > 0) {
            CFAttributedStringSetAttribute(m, CFRangeMake(0, n), kCTFontAttributeName, f);
            int a = (int)(rnd() % n), l = (int)(rnd() % (n - a)) + 1;
            CFAttributedStringSetAttribute(m, CFRangeMake(a, l), kCTFontAttributeName, g);
        }
        CTLineRef line = CTLineCreateWithAttributedString(m);
        CFRange r = CTLineGetStringRange(line);
        if (r.location != 0 || r.length != n) bad++;
        CFArrayRef runs = CTLineGetGlyphRuns(line);
        for (CFIndex k = 0; k < CFArrayGetCount(runs); k++) {
            CTRunRef run = CFArrayGetValueAtIndex(runs, k);
            CFRange rr = CTRunGetStringRange(run);
            const CFIndex *ix = CTRunGetStringIndicesPtr(run);
            for (CFIndex j = 0; j < CTRunGetGlyphCount(run); j++)
                if (ix[j] < rr.location || ix[j] >= rr.location + rr.length) bad++;
        }
        CTLineGetStringIndexForPosition(line, CGPointMake((double)(rnd() % 200) - 20, 0));
        CTLineGetOffsetForStringIndex(line, (CFIndex)(rnd() % (n + 2)) - 1, NULL);
        CGContextSetTextPosition(c, 2, 30);
        CTLineDraw(line, c);
        CFRelease(line);
        lines++;
        CTFramesetterRef fs = CTFramesetterCreateWithAttributedString(m);
        double widths[4] = {0.5, 7, 40, 300};
        CGMutablePathRef p = CGPathCreateMutable();
        CGPathAddRect(p, NULL, CGRectMake(0, 0, widths[rnd() % 4], (double)(rnd() % 120)));
        CTFrameRef fr = CTFramesetterCreateFrame(fs, CFRangeMake(0, 0), p, NULL);
        CFArrayRef ls = CTFrameGetLines(fr);
        CFIndex at = 0;
        for (CFIndex k = 0; k < CFArrayGetCount(ls); k++) {
            CFRange lr = CTLineGetStringRange(CFArrayGetValueAtIndex(ls, k));
            if (lr.location != at || lr.length < 0) bad++;
            at = lr.location + lr.length;
        }
        CFRange v = CTFrameGetVisibleStringRange(fr);
        if (v.location != 0 || v.length != at) bad++;
        CTFrameDraw(fr, c);
        CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRangeMake(0, 0), NULL, CGSizeMake(widths[rnd() % 4], 1e9), NULL);
        CFRelease(fr);
        CFRelease(p);
        CFRelease(fs);
        frames++;
        CFRelease(m);
        CFRelease(str);
    }
    printf("%d lines and %d frames set and drawn, %d broken invariants\n", lines, frames, bad);
    /* The case that found Pango 1.56's abort: a space before a combining
     * mark, wrapped at one point (Quasar gives Pango a no-break space). */
    {
        static const UniChar t[] = {0x4e2d, 0x5e9, ' ', 0x301, 0xfffd};
        CFStringRef str = CFStringCreateWithCharacters(NULL, t, 5);
        CFMutableAttributedStringRef m = CFAttributedStringCreateMutable(NULL, 0);
        CFAttributedStringReplaceString(m, CFRangeMake(0, 0), str);
        CFAttributedStringSetAttribute(m, CFRangeMake(0, 5), kCTFontAttributeName, f);
        CFAttributedStringSetAttribute(m, CFRangeMake(4, 1), kCTFontAttributeName, g);
        CTFramesetterRef fs = CTFramesetterCreateWithAttributedString(m);
        CGMutablePathRef p = CGPathCreateMutable();
        CGPathAddRect(p, NULL, CGRectMake(0, 0, 1, 500));
        CTFrameRef fr = CTFramesetterCreateFrame(fs, CFRangeMake(0, 0), p, NULL);
        CFArrayRef ls = CTFrameGetLines(fr);
        printf("space and mark at width 1: %ld lines, visible %ld", (long)CFArrayGetCount(ls), (long)CTFrameGetVisibleStringRange(fr).length);
        for (CFIndex k = 0; k < CFArrayGetCount(ls); k++) {
            CFRange lr = CTLineGetStringRange(CFArrayGetValueAtIndex(ls, k));
            printf(" %ld+%ld", (long)lr.location, (long)lr.length);
        }
        printf("\n");
        CFRelease(fr);
        CFRelease(p);
        CFRelease(fs);
        CFRelease(m);
        CFRelease(str);
    }
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
    CFRelease(f);
    CFRelease(g);
}

int main(int argc, char **argv) {
    if (argc > 1 && argv[1][0] == 'n') {
        nopango();
        return 0;
    }
    attributes();
    fonts();
    lines();
    frames();
    pictures();
    fuzz();
    return 0;
}
