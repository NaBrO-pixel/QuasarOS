/* Quasar SDK sample: drawing into a CoreGraphics bitmap context and
 * printing it as text.
 *
 *     quasar-cc -o draw draw.c -framework CoreGraphics
 *     quasar run ./draw
 */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

enum { W = 32, H = 16 };

int main(void) {
    static unsigned char pixels[W * H];
    memset(pixels, 0, sizeof pixels);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef c = CGBitmapContextCreate(pixels, W, H, 8, W, gray, kCGImageAlphaNone);
    if (c == NULL) {
        printf("no context\n");
        return 1;
    }
    /* Whole pixels only, for text output: an edge pixel is drawn when its
     * centre is inside the shape (antialiasing is on by default). */
    CGContextSetShouldAntialias(c, false);

    CGContextSetGrayFillColor(c, 0.5, 1.0);
    CGContextFillRect(c, CGRectMake(2, 2, 12, 12));     /* a square */
    CGContextSetGrayFillColor(c, 1.0, 1.0);
    CGContextFillEllipseInRect(c, CGRectMake(18, 2, 12, 12));   /* a circle */
    CGContextSetGrayFillColor(c, 0.0, 1.0);
    CGContextFillRect(c, CGRectInset(CGRectMake(2, 2, 12, 12), 4, 4));   /* a hole */

    /* Row 0 of the buffer is the top of the image. */
    for (int y = 0; y < H; y++) {
        char line[W + 1];
        for (int x = 0; x < W; x++) {
            unsigned char v = pixels[y * W + x];
            line[x] = v == 0 ? '.' : v < 200 ? '+' : '#';
        }
        line[W] = 0;
        puts(line);
    }

    CGRect u = CGRectUnion(CGRectMake(2, 2, 12, 12), CGRectMake(18, 2, 12, 12));
    printf("union %.0f %.0f %.0f %.0f\n", u.origin.x, u.origin.y, u.size.width, u.size.height);

    CGContextRelease(c);
    CGColorSpaceRelease(gray);
    return 0;
}
