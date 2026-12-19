/* Messages from 4 threads at once: a class whose +initialize is slow (the
 * other threads must wait for it, and it must run once), instance and
 * class methods in a loop, and one thread adding methods to another class
 * meanwhile (every cache is flushed each time). */
#include <stdio.h>
#include <unistd.h>
#include "rt.h"

typedef void *pthread_t;
int pthread_create(pthread_t *thread, const void *attr, void *(*start)(void *), void *arg);
int pthread_join(pthread_t thread, void **value);
pthread_t pthread_self(void);

static volatile int initializations;
static volatile int ready;
static pthread_t volatile owner;

@interface Slow : Root
- (long)add:(long)a :(long)b;
+ (long)twice:(long)x;
@end
@implementation Slow
+ (void)initialize {
    initializations++;
    owner = pthread_self();
    /* A message to the class being initialized, from the thread running
     * +initialize: it must not fill the cache, or the other threads would
     * skip waiting for +initialize (twice: then returns a wrong value). */
    if ([self twice:1] != 2) initializations += 100;
    usleep(200000);
    ready = 1;
}
- (long)add:(long)a :(long)b { return ready ? a + b : -1000000; }
+ (long)twice:(long)x { return ready || pthread_self() == owner ? 2 * x : -1000000; }
@end

@interface Grow : Root
@end
@implementation Grow
@end

typedef long (*Fn)(id, SEL);
static long answer(id self, SEL cmd) { (void)self; (void)cmd; return 42; }

static void *worker(void *arg) {
    long me = (long)arg;
    long total = 0;
    Slow *s = [[Slow create] init];
    for (long i = 0; i < 20000; i++) total += [s add:i :me] - [Slow twice:i] + i;
    if (me == 0) {
        Grow *g = [[Grow create] init];
        char name[32];
        for (int k = 0; k < 200; k++) {
            snprintf(name, sizeof name, "m%d", k);
            SEL sel = sel_registerName(name);
            class_addMethod([Grow klass], sel, (IMP)answer, "q@:");
            if (((Fn)objc_msgSend)((id)g, sel) != 42) total = -1;
        }
        [g destroy];
    }
    [s destroy];
    return (void *)total;
}

int main(void) {
    pthread_t t[4];
    for (long i = 0; i < 4; i++) pthread_create(&t[i], 0, worker, (void *)i);
    int good = 0;
    for (long i = 0; i < 4; i++) {
        void *v = 0;
        pthread_join(t[i], &v);
        if ((long)v == i * 20000) good++;
        else printf("thread %ld: total %ld, want %ld\n", i, (long)v, i * 20000);
    }
    printf("threads with the right total: %d of 4\n", good);
    printf("+initialize ran %d time(s)\n", initializations);
    return good == 4 ? 0 : 1;
}
