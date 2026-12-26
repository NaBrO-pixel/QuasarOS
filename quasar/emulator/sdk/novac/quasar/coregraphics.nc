// quasar.coregraphics: NovaC bindings for Quasar's CoreGraphics subset
// (docs/FRAMEWORKS.md §6): geometry, affine transforms, colour spaces,
// colours, gradients, paths and bitmap contexts. The structs have C layout
// and pass by value as in C. It does not import quasar.corefoundation, so
// a program can link CoreGraphics alone: CFStringRef and CFArrayRef
// arguments are c_void* here (corefoundation.ref, or ptr_cast, converts).
@mode(controlled) module quasar.coregraphics;

public typedef u8 Boolean;      // CoreFoundation's Boolean
public typedef u64 CFTypeID;    // CoreFoundation's CFTypeID

public typedef f64 CGFloat;
@repr(C) public struct CGPoint { public CGFloat x; public CGFloat y; }
@repr(C) public struct CGSize { public CGFloat width; public CGFloat height; }
@repr(C) public struct CGRect { public CGPoint origin; public CGSize size; }
@repr(C) public struct CGAffineTransform {
    public CGFloat a; public CGFloat b; public CGFloat c; public CGFloat d;
    public CGFloat tx; public CGFloat ty;
}

// The header inlines of the C API.
public CGPoint CGPointMake(CGFloat x, CGFloat y) { return CGPoint{.x = x, .y = y}; }
public CGSize CGSizeMake(CGFloat w, CGFloat h) { return CGSize{.width = w, .height = h}; }
public CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    return CGRect{.origin = CGPoint{.x = x, .y = y}, .size = CGSize{.width = w, .height = h}};
}

public typedef u32 CGRectEdge;
public constexpr CGRectEdge CGRectMinXEdge = 0;
public constexpr CGRectEdge CGRectMinYEdge = 1;
public constexpr CGRectEdge CGRectMaxXEdge = 2;
public constexpr CGRectEdge CGRectMaxYEdge = 3;

public struct CGColorSpace;
public struct CGContext;
public struct CGColor;
public struct CGGradient;
public struct CGPath;
public struct CGImage;
public struct CGDataProvider;
public typedef CGImage* CGImageRef;
public typedef CGDataProvider* CGDataProviderRef;
public typedef i32 CGInterpolationQuality;
public constexpr CGInterpolationQuality kCGInterpolationDefault = 0;
public constexpr CGInterpolationQuality kCGInterpolationNone = 1;
public constexpr CGInterpolationQuality kCGInterpolationLow = 2;
public constexpr CGInterpolationQuality kCGInterpolationHigh = 3;
public constexpr CGInterpolationQuality kCGInterpolationMedium = 4;
public typedef i32 CGBlendMode;
public constexpr CGBlendMode kCGBlendModeNormal = 0;
public constexpr CGBlendMode kCGBlendModeMultiply = 1;
public constexpr CGBlendMode kCGBlendModeScreen = 2;
public constexpr CGBlendMode kCGBlendModeDarken = 4;
public constexpr CGBlendMode kCGBlendModeLighten = 5;
public constexpr CGBlendMode kCGBlendModeDifference = 10;
public constexpr CGBlendMode kCGBlendModeClear = 16;
public constexpr CGBlendMode kCGBlendModeCopy = 17;
public constexpr CGBlendMode kCGBlendModeDestinationOver = 21;
public constexpr CGBlendMode kCGBlendModeXOR = 25;
public constexpr CGBlendMode kCGBlendModePlusLighter = 27;
public typedef CGColorSpace* CGColorSpaceRef;
public typedef CGContext* CGContextRef;
public typedef CGColor* CGColorRef;
public typedef CGGradient* CGGradientRef;
public typedef CGPath* CGMutablePathRef;
public typedef CGPath* CGPathRef;
public typedef i32 CGColorSpaceModel;
public constexpr CGColorSpaceModel kCGColorSpaceModelCMYK = 2;
public typedef i32 CGLineCap;
public constexpr CGLineCap kCGLineCapButt = 0;
public constexpr CGLineCap kCGLineCapRound = 1;
public constexpr CGLineCap kCGLineCapSquare = 2;
public typedef i32 CGLineJoin;
public constexpr CGLineJoin kCGLineJoinMiter = 0;
public constexpr CGLineJoin kCGLineJoinRound = 1;
public constexpr CGLineJoin kCGLineJoinBevel = 2;
public typedef i32 CGPathDrawingMode;
public constexpr CGPathDrawingMode kCGPathFill = 0;
public constexpr CGPathDrawingMode kCGPathEOFill = 1;
public constexpr CGPathDrawingMode kCGPathStroke = 2;
public constexpr CGPathDrawingMode kCGPathFillStroke = 3;
public constexpr CGPathDrawingMode kCGPathEOFillStroke = 4;
public typedef u32 CGGradientDrawingOptions;
public constexpr CGGradientDrawingOptions kCGGradientDrawsBeforeStartLocation = 1;
public constexpr CGGradientDrawingOptions kCGGradientDrawsAfterEndLocation = 2;
public typedef i32 CGPathElementType;
public constexpr CGPathElementType kCGPathElementMoveToPoint = 0;
public constexpr CGPathElementType kCGPathElementAddLineToPoint = 1;
public constexpr CGPathElementType kCGPathElementAddQuadCurveToPoint = 2;
public constexpr CGPathElementType kCGPathElementAddCurveToPoint = 3;
public constexpr CGPathElementType kCGPathElementCloseSubpath = 4;
@repr(C) public struct CGPathElement { public CGPathElementType type; public CGPoint* points; }
public typedef u32 CGBitmapInfo;
public typedef u32 CGImageAlphaInfo;
public constexpr CGColorSpaceModel kCGColorSpaceModelMonochrome = 0;
public constexpr CGColorSpaceModel kCGColorSpaceModelRGB = 1;
public constexpr CGImageAlphaInfo kCGImageAlphaNone = 0;
public constexpr CGImageAlphaInfo kCGImageAlphaPremultipliedLast = 1;
public constexpr CGImageAlphaInfo kCGImageAlphaPremultipliedFirst = 2;
public constexpr CGImageAlphaInfo kCGImageAlphaLast = 3;
public constexpr CGImageAlphaInfo kCGImageAlphaFirst = 4;
public constexpr CGImageAlphaInfo kCGImageAlphaNoneSkipLast = 5;
public constexpr CGImageAlphaInfo kCGImageAlphaNoneSkipFirst = 6;
public constexpr CGBitmapInfo kCGBitmapByteOrderDefault = 0;
public constexpr CGBitmapInfo kCGBitmapByteOrder32Little = 0x2000;
public constexpr CGBitmapInfo kCGBitmapByteOrder32Big = 0x4000;

extern "C" {
    public static CGPoint CGPointZero;
    public static CGSize CGSizeZero;
    public static CGRect CGRectZero;
    public static CGRect CGRectNull;
    public static CGRect CGRectInfinite;
    public static CGAffineTransform CGAffineTransformIdentity;

    public CGFloat CGRectGetMinX(CGRect r);
    public CGFloat CGRectGetMidX(CGRect r);
    public CGFloat CGRectGetMaxX(CGRect r);
    public CGFloat CGRectGetMinY(CGRect r);
    public CGFloat CGRectGetMidY(CGRect r);
    public CGFloat CGRectGetMaxY(CGRect r);
    public CGFloat CGRectGetWidth(CGRect r);
    public CGFloat CGRectGetHeight(CGRect r);
    public Boolean CGRectIsNull(CGRect r);
    public Boolean CGRectIsEmpty(CGRect r);
    public Boolean CGRectIsInfinite(CGRect r);
    public CGRect CGRectStandardize(CGRect r);
    public Boolean CGRectEqualToRect(CGRect a, CGRect b);
    public Boolean CGRectContainsPoint(CGRect r, CGPoint p);
    public Boolean CGRectContainsRect(CGRect a, CGRect b);
    public Boolean CGRectIntersectsRect(CGRect a, CGRect b);
    public CGRect CGRectIntersection(CGRect a, CGRect b);
    public CGRect CGRectUnion(CGRect a, CGRect b);
    public CGRect CGRectOffset(CGRect r, CGFloat dx, CGFloat dy);
    public CGRect CGRectInset(CGRect r, CGFloat dx, CGFloat dy);
    public CGRect CGRectIntegral(CGRect r);
    public void CGRectDivide(CGRect r, CGRect* slice, CGRect* remainder, CGFloat amount, CGRectEdge edge);
    public Boolean CGPointEqualToPoint(CGPoint a, CGPoint b);
    public Boolean CGSizeEqualToSize(CGSize a, CGSize b);

    public CGAffineTransform CGAffineTransformMake(CGFloat a, CGFloat b, CGFloat c, CGFloat d, CGFloat tx, CGFloat ty);
    public CGAffineTransform CGAffineTransformMakeTranslation(CGFloat tx, CGFloat ty);
    public CGAffineTransform CGAffineTransformMakeScale(CGFloat sx, CGFloat sy);
    public CGAffineTransform CGAffineTransformMakeRotation(CGFloat angle);
    public Boolean CGAffineTransformIsIdentity(CGAffineTransform t);
    public Boolean CGAffineTransformEqualToTransform(CGAffineTransform a, CGAffineTransform b);
    public CGAffineTransform CGAffineTransformTranslate(CGAffineTransform t, CGFloat tx, CGFloat ty);
    public CGAffineTransform CGAffineTransformScale(CGAffineTransform t, CGFloat sx, CGFloat sy);
    public CGAffineTransform CGAffineTransformRotate(CGAffineTransform t, CGFloat angle);
    public CGAffineTransform CGAffineTransformInvert(CGAffineTransform t);
    public CGAffineTransform CGAffineTransformConcat(CGAffineTransform a, CGAffineTransform b);
    public CGPoint CGPointApplyAffineTransform(CGPoint p, CGAffineTransform t);
    public CGSize CGSizeApplyAffineTransform(CGSize s, CGAffineTransform t);
    public CGRect CGRectApplyAffineTransform(CGRect r, CGAffineTransform t);

    public CFTypeID CGColorSpaceGetTypeID();
    public CGColorSpaceRef CGColorSpaceCreateDeviceRGB();
    public CGColorSpaceRef CGColorSpaceCreateDeviceGray();
    public CGColorSpaceRef CGColorSpaceRetain(CGColorSpaceRef space);
    public void CGColorSpaceRelease(CGColorSpaceRef space);
    public CGColorSpaceModel CGColorSpaceGetModel(CGColorSpaceRef space);
    public usize CGColorSpaceGetNumberOfComponents(CGColorSpaceRef space);

    public CFTypeID CGContextGetTypeID();
    public CGContextRef CGBitmapContextCreate(c_void* data, usize width, usize height, usize bits_per_component,
                                              usize bytes_per_row, CGColorSpaceRef space, u32 bitmap_info);
    public c_void* CGBitmapContextGetData(CGContextRef c);
    public usize CGBitmapContextGetWidth(CGContextRef c);
    public usize CGBitmapContextGetHeight(CGContextRef c);
    public usize CGBitmapContextGetBytesPerRow(CGContextRef c);
    public usize CGBitmapContextGetBitsPerComponent(CGContextRef c);
    public usize CGBitmapContextGetBitsPerPixel(CGContextRef c);
    public CGBitmapInfo CGBitmapContextGetBitmapInfo(CGContextRef c);
    public CGImageAlphaInfo CGBitmapContextGetAlphaInfo(CGContextRef c);
    public CGColorSpaceRef CGBitmapContextGetColorSpace(CGContextRef c);
    public CGContextRef CGContextRetain(CGContextRef c);
    public void CGContextRelease(CGContextRef c);
    public void CGContextSetRGBFillColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a);
    public void CGContextSetGrayFillColor(CGContextRef c, CGFloat gray, CGFloat a);
    public void CGContextSetAlpha(CGContextRef c, CGFloat a);
    public void CGContextSetShouldAntialias(CGContextRef c, Boolean on);
    public void CGContextSetAllowsAntialiasing(CGContextRef c, Boolean on);
    public CGAffineTransform CGContextGetCTM(CGContextRef c);
    public void CGContextConcatCTM(CGContextRef c, CGAffineTransform t);
    public void CGContextTranslateCTM(CGContextRef c, CGFloat tx, CGFloat ty);
    public void CGContextScaleCTM(CGContextRef c, CGFloat sx, CGFloat sy);
    public void CGContextRotateCTM(CGContextRef c, CGFloat angle);
    public void CGContextSaveGState(CGContextRef c);
    public void CGContextRestoreGState(CGContextRef c);
    public void CGContextFillRect(CGContextRef c, CGRect r);
    public void CGContextFillRects(CGContextRef c, const CGRect* rects, usize count);
    public void CGContextClearRect(CGContextRef c, CGRect r);
    public void CGContextFillEllipseInRect(CGContextRef c, CGRect r);

    public static c_void* kCGColorSpaceSRGB;
    public static c_void* kCGColorSpaceGenericRGB;
    public static c_void* kCGColorSpaceGenericRGBLinear;
    public static c_void* kCGColorSpaceLinearSRGB;
    public static c_void* kCGColorSpaceExtendedSRGB;
    public static c_void* kCGColorSpaceDisplayP3;
    public static c_void* kCGColorSpaceGenericGray;
    public static c_void* kCGColorSpaceGenericGrayGamma2_2;
    public static c_void* kCGColorSpaceLinearGray;
    public static c_void* kCGColorSpaceGenericCMYK;
    public static c_void* kCGColorWhite;
    public static c_void* kCGColorBlack;
    public static c_void* kCGColorClear;
    public CGColorSpaceRef CGColorSpaceCreateDeviceCMYK();
    public CGColorSpaceRef CGColorSpaceCreateWithName(c_void* name);
    public c_void* CGColorSpaceGetName(CGColorSpaceRef space);
    public c_void* CGColorSpaceCopyName(CGColorSpaceRef space);

    public CFTypeID CGColorGetTypeID();
    public CGColorRef CGColorCreate(CGColorSpaceRef space, const CGFloat* components);
    public CGColorRef CGColorCreateGenericRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a);
    public CGColorRef CGColorCreateSRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a);
    public CGColorRef CGColorCreateGenericGray(CGFloat gray, CGFloat a);
    public CGColorRef CGColorCreateGenericGrayGamma2_2(CGFloat gray, CGFloat a);
    public CGColorRef CGColorCreateGenericCMYK(CGFloat c, CGFloat m, CGFloat y, CGFloat k, CGFloat a);
    public CGColorRef CGColorCreateCopy(CGColorRef color);
    public CGColorRef CGColorCreateCopyWithAlpha(CGColorRef color, CGFloat a);
    public CGColorRef CGColorRetain(CGColorRef color);
    public void CGColorRelease(CGColorRef color);
    public Boolean CGColorEqualToColor(CGColorRef a, CGColorRef b);
    public usize CGColorGetNumberOfComponents(CGColorRef color);
    public const CGFloat* CGColorGetComponents(CGColorRef color);
    public CGFloat CGColorGetAlpha(CGColorRef color);
    public CGColorSpaceRef CGColorGetColorSpace(CGColorRef color);
    public CGColorRef CGColorGetConstantColor(c_void* name);

    public CFTypeID CGGradientGetTypeID();
    public CGGradientRef CGGradientCreateWithColorComponents(CGColorSpaceRef space, const CGFloat* components,
                                                             const CGFloat* locations, usize count);
    public CGGradientRef CGGradientCreateWithColors(CGColorSpaceRef space, c_void* colors, const CGFloat* locations);
    public CGGradientRef CGGradientRetain(CGGradientRef g);
    public void CGGradientRelease(CGGradientRef g);

    public CFTypeID CGPathGetTypeID();
    public CGMutablePathRef CGPathCreateMutable();
    public CGPathRef CGPathCreateCopy(CGPathRef p);
    public CGMutablePathRef CGPathCreateMutableCopy(CGPathRef p);
    public CGPathRef CGPathCreateCopyByTransformingPath(CGPathRef p, const CGAffineTransform* t);
    public CGMutablePathRef CGPathCreateMutableCopyByTransformingPath(CGPathRef p, const CGAffineTransform* t);
    public CGPathRef CGPathCreateWithRect(CGRect r, const CGAffineTransform* t);
    public CGPathRef CGPathCreateWithEllipseInRect(CGRect r, const CGAffineTransform* t);
    public CGPathRef CGPathCreateWithRoundedRect(CGRect r, CGFloat cw, CGFloat ch, const CGAffineTransform* t);
    public CGPathRef CGPathRetain(CGPathRef p);
    public void CGPathRelease(CGPathRef p);
    public Boolean CGPathEqualToPath(CGPathRef a, CGPathRef b);
    public void CGPathMoveToPoint(CGMutablePathRef p, const CGAffineTransform* m, CGFloat x, CGFloat y);
    public void CGPathAddLineToPoint(CGMutablePathRef p, const CGAffineTransform* m, CGFloat x, CGFloat y);
    public void CGPathAddQuadCurveToPoint(CGMutablePathRef p, const CGAffineTransform* m, CGFloat cpx, CGFloat cpy, CGFloat x, CGFloat y);
    public void CGPathAddCurveToPoint(CGMutablePathRef p, const CGAffineTransform* m, CGFloat c1x, CGFloat c1y, CGFloat c2x,
                                      CGFloat c2y, CGFloat x, CGFloat y);
    public void CGPathCloseSubpath(CGMutablePathRef p);
    public void CGPathAddRect(CGMutablePathRef p, const CGAffineTransform* m, CGRect r);
    public void CGPathAddRects(CGMutablePathRef p, const CGAffineTransform* m, const CGRect* rects, usize count);
    public void CGPathAddLines(CGMutablePathRef p, const CGAffineTransform* m, const CGPoint* points, usize count);
    public void CGPathAddEllipseInRect(CGMutablePathRef p, const CGAffineTransform* m, CGRect r);
    public void CGPathAddArc(CGMutablePathRef p, const CGAffineTransform* m, CGFloat x, CGFloat y, CGFloat radius,
                             CGFloat start, CGFloat end, Boolean clockwise);
    public void CGPathAddRelativeArc(CGMutablePathRef p, const CGAffineTransform* m, CGFloat x, CGFloat y, CGFloat radius,
                                     CGFloat start, CGFloat delta);
    public void CGPathAddArcToPoint(CGMutablePathRef p, const CGAffineTransform* m, CGFloat x1, CGFloat y1, CGFloat x2,
                                    CGFloat y2, CGFloat radius);
    public void CGPathAddRoundedRect(CGMutablePathRef p, const CGAffineTransform* m, CGRect r, CGFloat cw, CGFloat ch);
    public void CGPathAddPath(CGMutablePathRef p, const CGAffineTransform* m, CGPathRef other);
    public Boolean CGPathIsEmpty(CGPathRef p);
    public Boolean CGPathIsRect(CGPathRef p, CGRect* rect);
    public CGPoint CGPathGetCurrentPoint(CGPathRef p);
    public CGRect CGPathGetBoundingBox(CGPathRef p);
    public CGRect CGPathGetPathBoundingBox(CGPathRef p);
    public Boolean CGPathContainsPoint(CGPathRef p, const CGAffineTransform* m, CGPoint point, Boolean eo);
    // function: a C function (c_void* info, const CGPathElement* element).
    public void CGPathApply(CGPathRef p, c_void* info, c_void* function);

    public void CGContextSetCMYKFillColor(CGContextRef c, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a);
    public void CGContextSetFillColorWithColor(CGContextRef c, CGColorRef color);
    public void CGContextSetFillColorSpace(CGContextRef c, CGColorSpaceRef space);
    public void CGContextSetFillColor(CGContextRef c, const CGFloat* components);
    public void CGContextSetRGBStrokeColor(CGContextRef c, CGFloat r, CGFloat g, CGFloat b, CGFloat a);
    public void CGContextSetGrayStrokeColor(CGContextRef c, CGFloat gray, CGFloat a);
    public void CGContextSetCMYKStrokeColor(CGContextRef c, CGFloat cy, CGFloat m, CGFloat y, CGFloat k, CGFloat a);
    public void CGContextSetStrokeColorWithColor(CGContextRef c, CGColorRef color);
    public void CGContextSetStrokeColorSpace(CGContextRef c, CGColorSpaceRef space);
    public void CGContextSetStrokeColor(CGContextRef c, const CGFloat* components);
    public void CGContextSetLineWidth(CGContextRef c, CGFloat width);
    public void CGContextSetLineCap(CGContextRef c, CGLineCap cap);
    public void CGContextSetLineJoin(CGContextRef c, CGLineJoin join);
    public void CGContextSetMiterLimit(CGContextRef c, CGFloat limit);
    public void CGContextSetLineDash(CGContextRef c, CGFloat phase, const CGFloat* lengths, usize count);
    public void CGContextSetFlatness(CGContextRef c, CGFloat flatness);
    public void CGContextStrokeRect(CGContextRef c, CGRect r);
    public void CGContextStrokeRectWithWidth(CGContextRef c, CGRect r, CGFloat width);
    public void CGContextStrokeEllipseInRect(CGContextRef c, CGRect r);
    public void CGContextStrokeLineSegments(CGContextRef c, const CGPoint* points, usize count);
    public void CGContextBeginPath(CGContextRef c);
    public void CGContextMoveToPoint(CGContextRef c, CGFloat x, CGFloat y);
    public void CGContextAddLineToPoint(CGContextRef c, CGFloat x, CGFloat y);
    public void CGContextAddCurveToPoint(CGContextRef c, CGFloat c1x, CGFloat c1y, CGFloat c2x, CGFloat c2y, CGFloat x, CGFloat y);
    public void CGContextAddQuadCurveToPoint(CGContextRef c, CGFloat cpx, CGFloat cpy, CGFloat x, CGFloat y);
    public void CGContextClosePath(CGContextRef c);
    public void CGContextAddRect(CGContextRef c, CGRect r);
    public void CGContextAddRects(CGContextRef c, const CGRect* rects, usize count);
    public void CGContextAddLines(CGContextRef c, const CGPoint* points, usize count);
    public void CGContextAddEllipseInRect(CGContextRef c, CGRect r);
    public void CGContextAddArc(CGContextRef c, CGFloat x, CGFloat y, CGFloat radius, CGFloat start, CGFloat end, i32 clockwise);
    public void CGContextAddArcToPoint(CGContextRef c, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat radius);
    public void CGContextAddPath(CGContextRef c, CGPathRef p);
    public CGPathRef CGContextCopyPath(CGContextRef c);
    public Boolean CGContextIsPathEmpty(CGContextRef c);
    public CGPoint CGContextGetPathCurrentPoint(CGContextRef c);
    public CGRect CGContextGetPathBoundingBox(CGContextRef c);
    public Boolean CGContextPathContainsPoint(CGContextRef c, CGPoint point, CGPathDrawingMode mode);
    public void CGContextDrawPath(CGContextRef c, CGPathDrawingMode mode);
    public void CGContextFillPath(CGContextRef c);
    public void CGContextEOFillPath(CGContextRef c);
    public void CGContextStrokePath(CGContextRef c);
    public void CGContextClip(CGContextRef c);
    public void CGContextEOClip(CGContextRef c);
    public void CGContextClipToRect(CGContextRef c, CGRect r);
    public void CGContextClipToRects(CGContextRef c, const CGRect* rects, usize count);
    public CGRect CGContextGetClipBoundingBox(CGContextRef c);
    public CFTypeID CGDataProviderGetTypeID();
    // release: a C function (c_void* info, const c_void* data, usize size), or null.
    public CGDataProviderRef CGDataProviderCreateWithData(c_void* info, const c_void* data, usize size, c_void* release);
    public CGDataProviderRef CGDataProviderCreateWithCFData(c_void* data);
    public CGDataProviderRef CGDataProviderCreateWithURL(c_void* url);
    public CGDataProviderRef CGDataProviderCreateWithFilename(const c_char* filename);
    public c_void* CGDataProviderCopyData(CGDataProviderRef provider);
    public CGDataProviderRef CGDataProviderRetain(CGDataProviderRef provider);
    public void CGDataProviderRelease(CGDataProviderRef provider);

    public CFTypeID CGImageGetTypeID();
    public CGImageRef CGImageCreate(usize width, usize height, usize bits_per_component, usize bits_per_pixel, usize bytes_per_row,
                                    CGColorSpaceRef space, CGBitmapInfo info, CGDataProviderRef provider, const CGFloat* decode,
                                    Boolean should_interpolate, i32 intent);
    public CGImageRef CGImageCreateCopy(CGImageRef image);
    public CGImageRef CGImageCreateWithImageInRect(CGImageRef image, CGRect rect);
    public CGImageRef CGImageRetain(CGImageRef image);
    public void CGImageRelease(CGImageRef image);
    public usize CGImageGetWidth(CGImageRef image);
    public usize CGImageGetHeight(CGImageRef image);
    public usize CGImageGetBitsPerComponent(CGImageRef image);
    public usize CGImageGetBitsPerPixel(CGImageRef image);
    public usize CGImageGetBytesPerRow(CGImageRef image);
    public CGColorSpaceRef CGImageGetColorSpace(CGImageRef image);
    public CGBitmapInfo CGImageGetBitmapInfo(CGImageRef image);
    public CGImageAlphaInfo CGImageGetAlphaInfo(CGImageRef image);
    public CGDataProviderRef CGImageGetDataProvider(CGImageRef image);
    public Boolean CGImageGetShouldInterpolate(CGImageRef image);
    public i32 CGImageGetRenderingIntent(CGImageRef image);
    public Boolean CGImageIsMask(CGImageRef image);

    public void CGContextSetBlendMode(CGContextRef c, CGBlendMode mode);
    public void CGContextSetShadow(CGContextRef c, CGSize offset, CGFloat blur);
    public void CGContextSetShadowWithColor(CGContextRef c, CGSize offset, CGFloat blur, CGColorRef color);
    public void CGContextBeginTransparencyLayer(CGContextRef c, c_void* aux);
    public void CGContextBeginTransparencyLayerWithRect(CGContextRef c, CGRect rect, c_void* aux);
    public void CGContextEndTransparencyLayer(CGContextRef c);
    public CGImageRef CGBitmapContextCreateImage(CGContextRef c);
    public void CGContextDrawImage(CGContextRef c, CGRect rect, CGImageRef image);
    public void CGContextSetInterpolationQuality(CGContextRef c, CGInterpolationQuality quality);
    public CGInterpolationQuality CGContextGetInterpolationQuality(CGContextRef c);
    public void CGContextDrawLinearGradient(CGContextRef c, CGGradientRef g, CGPoint start, CGPoint end, CGGradientDrawingOptions options);
    public void CGContextDrawRadialGradient(CGContextRef c, CGGradientRef g, CGPoint start, CGFloat start_radius, CGPoint end,
                                            CGFloat end_radius, CGGradientDrawingOptions options);
    // Text (FRAMEWORKS.md §6b): the text matrix and position CoreText draws at.
    public void CGContextSetTextMatrix(CGContextRef c, CGAffineTransform t);
    public CGAffineTransform CGContextGetTextMatrix(CGContextRef c);
    public void CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y);
    public CGPoint CGContextGetTextPosition(CGContextRef c);
    public void CGContextSetTextDrawingMode(CGContextRef c, i32 mode);
}
