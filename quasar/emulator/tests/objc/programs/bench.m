/* The cost of a message (docs/OBJC_RUNTIME.md §7.5): N calls each of a C
 * function through a pointer (the floor), an instance method, a class
 * method and a super call, then the same instance message from 4 threads
 * at once. Prints nanoseconds per call. Not a pass/fail test: the
 * numbers are recorded by hand. */
#include <stdio.h>
#include "rt.h"

typedef void *pthread_t;
int pthread_create(pthread_t *thread, const void *attr, void *(*start)(void *), void *arg);
int pthread_join(pthread_t thread, void **value);
typedef struct { uint32_t numer, denom; } mach_timebase_info_data_t;
uint64_t mach_absolute_time(void);
int mach_timebase_info(mach_timebase_info_data_t *info);

#define N 20000000L

@interface Counter : Root {
@public
    long n;
}
- (void)inc;
+ (long)twice:(long)x;
@end
@implementation Counter
- (void)inc { n++; }
+ (long)twice:(long)x { return 2 * x; }
@end
@interface Sub : Counter
@end
@implementation Sub
- (void)inc { [super inc]; }
@end

static void c_inc(long *p) { ++*p; }
static void (*volatile fp)(long *) = c_inc;
static mach_timebase_info_data_t tb;

static double ns(uint64_t a, uint64_t b) { return (double)(b - a) * tb.numer / tb.denom / N; }

static void *worker(void *arg) {
    Counter *c = (Counter *)arg;
    for (long i = 0; i < N; i++) [c inc];
    return 0;
}

int main(void) {
    mach_timebase_info(&tb);
    Counter *c = [[Counter create] init];
    Sub *s = [[Sub create] init];
    long x = 0, t = 0;
    uint64_t a = mach_absolute_time();
    for (long i = 0; i < N; i++) fp(&x);
    uint64_t b = mach_absolute_time();
    for (long i = 0; i < N; i++) [c inc];
    uint64_t d = mach_absolute_time();
    for (long i = 0; i < N; i++) t += [Counter twice:i];
    uint64_t e = mach_absolute_time();
    for (long i = 0; i < N; i++) [s inc];
    uint64_t f = mach_absolute_time();
    printf("C call through a pointer  %6.2f ns\n", ns(a, b));
    printf("instance message          %6.2f ns\n", ns(b, d));
    printf("class message             %6.2f ns\n", ns(d, e));
    printf("message with a super call %6.2f ns\n", ns(e, f));
    Counter *w[4];
    pthread_t th[4];
    /* Padded, so that the counters are not in one cache line. */
    for (int i = 0; i < 4; i++) w[i] = class_createInstance([Counter klass], 256);
    uint64_t g = mach_absolute_time();
    for (int i = 0; i < 4; i++) pthread_create(&th[i], 0, worker, w[i]);
    for (int i = 0; i < 4; i++) pthread_join(th[i], 0);
    uint64_t h = mach_absolute_time();
    printf("4 threads, wall time per message per thread %6.2f ns\n", ns(g, h));
    long total = c->n + s->n + w[0]->n + w[1]->n + w[2]->n + w[3]->n;
    return x == N && total == 6 * N && t != 0 ? 0 : 1;
}
