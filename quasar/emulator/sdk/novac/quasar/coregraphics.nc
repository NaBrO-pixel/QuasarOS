// quasar.coregraphics: NovaC bindings for Quasar's CoreGraphics subset
// (docs/FRAMEWORKS.md §6): geometry, affine transforms and bitmap
// contexts. The structs have C layout and pass by value as in C. It does
// not import quasar.corefoundation, so a program can link CoreGraphics
// alone.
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
public typedef CGColorSpace* CGColorSpaceRef;
public typedef CGContext* CGContextRef;
public typedef i32 CGColorSpaceModel;
public typedef u32 CGBitmapInfo;
public typedef u32 CGImageAlphaInfo;
public constexpr CGColorSpaceModel kCGColorSpaceModelMonochrome = 0;
public constexpr CGColorSpaceModel kCGColorSpaceModelRGB = 1;
public constexpr CGImageAlphaInfo kCGImageAlphaNone = 0;
public constexpr CGImageAlphaInfo kCGImageAlphaPremultipliedLast = 1;
public constexpr CGImageAlphaInfo kCGImageAlphaPremultipliedFirst = 2;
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
}
