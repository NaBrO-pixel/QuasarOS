// Quasar SDK sample: CoreGraphics geometry and a bitmap context from
// NovaC, printed as text.
//
//     quasar-ncc -o shapes shapes.nc -framework CoreGraphics
//     quasar run ./shapes
@mode(controlled) module shapes;
import quasar.coregraphics;
import quasar.libsystem;

constexpr usize W = 24;
constexpr usize H = 12;

extern "C" i32 main() {
    u8[288] pixels = {};   // W * H, 8-bit gray
    unsafe {
        coregraphics.CGColorSpaceRef gray = coregraphics.CGColorSpaceCreateDeviceGray();
        coregraphics.CGContextRef c = coregraphics.CGBitmapContextCreate(ptr_cast::<c_void*>(&mut pixels[0]), W, H, 8, W, gray,
                                                                       coregraphics.kCGImageAlphaNone);
        // Whole pixels only, for text output (antialiasing is on by default).
        coregraphics.CGContextSetShouldAntialias(c, 0);
        // A diamond: a square rotated 45 degrees about the image centre.
        coregraphics.CGContextTranslateCTM(c, 12.0, 6.0);
        coregraphics.CGContextRotateCTM(c, 0.7853981633974483);
        coregraphics.CGContextSetGrayFillColor(c, 1.0, 1.0);
        coregraphics.CGContextFillRect(c, coregraphics.CGRectMake(-3.5, -3.5, 7.0, 7.0));

        coregraphics.CGAffineTransform t = coregraphics.CGContextGetCTM(c);
        coregraphics.CGPoint p = coregraphics.CGPointApplyAffineTransform(coregraphics.CGPointMake(1.0, 0.0), t);
        libsystem.printf(c"(1, 0) maps to (%.3f, %.3f)\n", p.x, p.y);

        for (usize y = 0; y < H; y++) {
            for (usize x = 0; x < W; x++) libsystem.putchar(pixels[y * W + x] == 0 ? 46 : 35);   // '.' or '#'
            libsystem.putchar(10);
        }
        coregraphics.CGRect r = coregraphics.CGRectIntersection(coregraphics.CGRectMake(0.0, 0.0, 10.0, 10.0),
                                                                coregraphics.CGRectMake(5.0, 5.0, 10.0, 10.0));
        libsystem.printf(c"intersection %.0f %.0f %.0f %.0f\n", r.origin.x, r.origin.y, r.size.width, r.size.height);
        coregraphics.CGPathRef e = coregraphics.CGPathCreateWithEllipseInRect(coregraphics.CGRectMake(0.0, 0.0, 4.0, 2.0), null);
        libsystem.printf(c"ellipse path contains its centre %d, a corner %d\n",
                         i32(coregraphics.CGPathContainsPoint(e, null, coregraphics.CGPointMake(2.0, 1.0), 0)),
                         i32(coregraphics.CGPathContainsPoint(e, null, coregraphics.CGPointMake(0.1, 0.1), 0)));
        coregraphics.CGPathRelease(e);
        coregraphics.CGContextRelease(c);
        coregraphics.CGColorSpaceRelease(gray);
    }
    return 0;
}
