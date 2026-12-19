/* The cost of memory management (docs/OBJC_RUNTIME.md §7.5, milestone
 * O3), with manual retain and release: objc_retain plus objc_release (what
 * ARC emits), the retain and release messages, alloc/init/release, an
 * autorelease drained by a pool, a weak store plus load, and
 * objc_retain/objc_release from 4 threads at once on their own objects.
 * Prints nanoseconds per operation. Not a pass/fail test: the numbers are
 * recorded by hand. */
#include <stdio.h>
#include <stdint.h>
#include <objc/NSObject.h>
#include <objc/runtime.h>

typedef void *pthread_t;
int pthread_create(pthread_t *thread, const void *attr, void *(*start)(void *), void *arg);
int pthread_join(pthread_t thread, void **value);
typedef struct { uint32_t numer, denom; } mach_timebase_info_data_t;
uint64_t mach_absolute_time(void);
int mach_timebase_info(mach_timebase_info_data_t *info);
id objc_retain(id o);
void objc_release(id o);
id objc_loadWeakRetained(id *location);
void *objc_autoreleasePoolPush(void);
void objc_autoreleasePoolPop(void *pool);

#define N 2000000L

static mach_timebase_info_data_t tb;
static double ns(uint64_t a, uint64_t b) { return (double)(b - a) * tb.numer / tb.denom / N; }

static void *worker(void *arg) {
    id o = (id)arg;
    for (long i = 0; i < N; i++) objc_release(objc_retain(o));
    return 0;
}

int main(void) {
    mach_timebase_info(&tb);
    NSObject *o = [NSObject new];
    uint64_t a = mach_absolute_time();
    for (long i = 0; i < N; i++) objc_release(objc_retain(o));
    uint64_t b = mach_absolute_time();
    for (long i = 0; i < N; i++) [[o retain] release];
    uint64_t c = mach_absolute_time();
    for (long i = 0; i < N; i++) [[[NSObject alloc] init] release];
    uint64_t d = mach_absolute_time();
    void *pool = objc_autoreleasePoolPush();
    for (long i = 0; i < N; i++) [[o retain] autorelease];
    objc_autoreleasePoolPop(pool);
    uint64_t e = mach_absolute_time();
    id w = nil;
    for (long i = 0; i < N; i++) {
        objc_storeWeak(&w, o);
        objc_release(objc_loadWeakRetained(&w));
    }
    objc_storeWeak(&w, nil);
    uint64_t f = mach_absolute_time();
    printf("objc_retain + objc_release       %7.2f ns\n", ns(a, b));
    printf("retain + release messages        %7.2f ns\n", ns(b, c));
    printf("alloc + init + release           %7.2f ns\n", ns(c, d));
    printf("retain + autorelease + pool pop  %7.2f ns\n", ns(d, e));
    printf("weak store + load                %7.2f ns\n", ns(e, f));
    NSObject *v[4];
    pthread_t th[4];
    for (int i = 0; i < 4; i++) v[i] = [NSObject new];
    uint64_t g = mach_absolute_time();
    for (int i = 0; i < 4; i++) pthread_create(&th[i], 0, worker, v[i]);
    for (int i = 0; i < 4; i++) pthread_join(th[i], 0);
    uint64_t h = mach_absolute_time();
    printf("4 threads, objc_retain + objc_release, wall time per pair per thread %7.2f ns\n", ns(g, h));
    int ok = [o retainCount] == 1;
    for (int i = 0; i < 4; i++) ok = ok && [v[i] retainCount] == 1;
    return ok ? 0 : 1;
}
