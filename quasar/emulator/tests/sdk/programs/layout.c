/* The SDK headers' struct layouts are the ones Quasar's runtime reads and
 * writes (checked at compile time), and the documented Darwin x86_64 ones. */
#include <CoreFoundation/CoreFoundation.h>
#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <fcntl.h>

_Static_assert(F_GETFL == 3 && F_SETFL == 4 && O_NONBLOCK == 0x4, "fcntl: Darwin's values");
_Static_assert(sizeof(CFRange) == 16, "CFRange");
_Static_assert(offsetof(CFRange, length) == 8, "CFRange.length");
_Static_assert(sizeof(NSRange) == 16, "NSRange");
_Static_assert(sizeof(CGPoint) == 16 && sizeof(CGSize) == 16, "CGPoint, CGSize");
_Static_assert(sizeof(CGRect) == 32 && offsetof(CGRect, size) == 16, "CGRect");
_Static_assert(sizeof(CGAffineTransform) == 48 && offsetof(CGAffineTransform, tx) == 32, "CGAffineTransform");
_Static_assert(sizeof(CFArrayCallBacks) == 40, "CFArrayCallBacks");
_Static_assert(sizeof(CFDictionaryKeyCallBacks) == 48, "CFDictionaryKeyCallBacks");
_Static_assert(sizeof(CFDictionaryValueCallBacks) == 40, "CFDictionaryValueCallBacks");
_Static_assert(sizeof(CFIndex) == 8 && sizeof(Boolean) == 1 && sizeof(UniChar) == 2, "scalar types");
_Static_assert(sizeof(CGFloat) == 8 && sizeof(NSUInteger) == 8, "CGFloat, NSUInteger");
_Static_assert(sizeof(off_t) == 8 && sizeof(ssize_t) == 8, "off_t, ssize_t");

int main(void) {
    printf("layouts checked\n");
    return 0;
}
