/* A Quasar program test (tests/run/run.sh): see darwin.h. */
#include "darwin.h"
typedef unsigned long pthread_t;
int pthread_create(pthread_t *, const void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
static void *boom(void *arg) { *(volatile int *)arg = 1; return 0; }
int main(void) {
    pthread_t t;
    puts("starting a thread");
    pthread_create(&t, 0, boom, (void *)24);
    pthread_join(t, 0);
    puts("not reached");
    return 0;
}
