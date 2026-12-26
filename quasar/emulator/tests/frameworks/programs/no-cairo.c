/* Without cairo (docs/APPKIT.md AD-4) a bitmap context cannot be made:
 * CGBitmapContextCreate returns NULL and says why; geometry still works. */
#include <CoreGraphics/CoreGraphics.h>

int printf(const char *, ...);

int main(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    printf("context is NULL: %d\n", c == NULL);
    CGContextRef again = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    printf("again NULL: %d\n", again == NULL);
    CGRect r = CGRectUnion(CGRectMake(0, 0, 1, 1), CGRectMake(2, 2, 1, 1));
    printf("geometry: %g %g\n", r.size.width, r.size.height);
    CGColorSpaceRelease(rgb);
    return 0;
}
