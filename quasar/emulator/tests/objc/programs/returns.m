/* Return values in every register class and in memory (objc_msgSend_stret,
 * _fpret, _fp2ret and their super forms), arguments in registers and on
 * the stack, a variadic method (rax carries the vector register count),
 * and nil receivers. */
#include <stdarg.h>
#include <stdio.h>
#include "rt.h"

typedef struct { int a, b; } Pair;               /* rax */
typedef struct { double x, y; } Point2;          /* xmm0, xmm1 */
typedef struct { long a; double b; } Mixed;      /* rax, xmm0 */
typedef struct { long a, b, c, d; } Big;         /* memory: _stret */

@interface Calc : Root
- (Pair)pair:(int)k;
- (Point2)point:(double)k;
- (Mixed)mixed:(long)k;
- (Big)big:(long)k;
+ (Big)classBig:(long)k;
- (double)half:(double)x;
- (float)third:(float)x;
- (long double)ld:(long double)x;
- (_Complex long double)cld:(long double)x;
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f :(long)g :(long)h :(long)i :(long)j;
- (double)dsum:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(double)i :(double)j;
- (double)mix:(int)a :(double)b :(long)c :(float)d :(char)e :(Big)big :(double)f :(int)g :(double)h;
- (double)count:(int)n, ...;
@end

@implementation Calc
- (Pair)pair:(int)k { Pair p = {k, k + 1}; return p; }
- (Point2)point:(double)k { Point2 p = {k, k * 2}; return p; }
- (Mixed)mixed:(long)k { Mixed m = {k, k / 4.0}; return m; }
- (Big)big:(long)k { Big b = {k, k + 1, k + 2, k + 3}; return b; }
+ (Big)classBig:(long)k { Big b = {k, k * 2, k * 3, k * 4}; return b; }
- (double)half:(double)x { return x / 2; }
- (float)third:(float)x { return x / 3; }
- (long double)ld:(long double)x { return x * 3; }
- (_Complex long double)cld:(long double)x {
    _Complex long double z;
    __real__ z = x;
    __imag__ z = -x;
    return z;
}
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f :(long)g :(long)h :(long)i :(long)j {
    return a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f + 7 * g + 8 * h + 9 * i + 10 * j;
}
- (double)dsum:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(double)i :(double)j {
    return a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f + 7 * g + 8 * h + 9 * i + 10 * j;
}
- (double)mix:(int)a :(double)b :(long)c :(float)d :(char)e :(Big)big :(double)f :(int)g :(double)h {
    return a + b + c + d + e + big.a + big.b + big.c + big.d + f + g + h;
}
- (double)count:(int)n, ... {
    va_list ap;
    va_start(ap, n);
    double t = 0;
    for (int i = 0; i < n; i++) t += va_arg(ap, double);
    va_end(ap);
    return t;
}
@end

@interface Calc2 : Calc
@end
@implementation Calc2
- (Big)big:(long)k {
    Big b = [super big:k];
    b.d += 1000;
    return b;
}
+ (Big)classBig:(long)k {
    Big b = [super classBig:k];
    b.a = -b.a;
    return b;
}
- (long double)ld:(long double)x { return [super ld:x] + 1; }
- (double)half:(double)x { return [super half:x] + 100; }
@end

int main(void) {
    Calc *c = [[Calc create] init];
    Calc *c2 = [[Calc2 create] init];
    Pair p = [c pair:5];
    Point2 q = [c point:1.5];
    Mixed m = [c mixed:10];
    Big b = [c big:7];
    Big cb = [Calc classBig:2];
    printf("pair %d %d; point %g %g; mixed %ld %g\n", p.a, p.b, q.x, q.y, m.a, m.b);
    printf("big %ld %ld %ld %ld; class big %ld %ld %ld %ld\n", b.a, b.b, b.c, b.d, cb.a, cb.b, cb.c, cb.d);
    printf("half %g; third %g; long double %g\n", [c half:9], (double)[c third:9], (double)[c ld:1.5]);
    _Complex long double z = [c cld:2];
    printf("complex long double %g %g\n", (double)__real__ z, (double)__imag__ z);
    printf("sum %ld; dsum %g\n", [c sum:1 :2 :3 :4 :5 :6 :7 :8 :9 :10],
           [c dsum:0.5 :1 :1.5 :2 :2.5 :3 :3.5 :4 :4.5 :5]);
    Big big = {100, 200, 300, 400};
    printf("mix %g\n", [c mix:1 :2.5 :3 :4.5f :5 :big :6.25 :7 :8.75]);
    printf("variadic %g\n", [c count:4, 1.5, 2.5, 3.5, 4.5]);
    Big b2 = [c2 big:7];
    Big cb2 = [Calc2 classBig:2];
    printf("super: big %ld %ld %ld %ld; class big %ld %ld; long double %g; half %g\n", b2.a, b2.b, b2.c, b2.d,
           cb2.a, cb2.d, (double)[c2 ld:1.5], [c2 half:9]);
    Calc *none = 0;
    Pair np = [none pair:5];
    Point2 nq = [none point:1.5];
    Mixed nm = [none mixed:10];
    _Complex long double nz = [none cld:2];
    printf("nil: %d %d; %g %g; %ld %g; %g %g; %g %g %g\n", np.a, np.b, nq.x, nq.y, nm.a, nm.b,
           [none half:9], (double)[none third:9], (double)[none ld:1.5],
           (double)__real__ nz, (double)__imag__ nz);
    [c destroy];
    [c2 destroy];
    return 0;
}
