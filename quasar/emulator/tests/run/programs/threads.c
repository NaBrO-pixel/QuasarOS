/* A Quasar program test (tests/run/run.sh): see darwin.h. */
#include "darwin.h"
typedef unsigned long pthread_t;
typedef struct { long sig; char opaque[56]; } pthread_attr_t;
typedef struct { long sig; char opaque[56]; } pthread_mutex_t;
typedef struct { long sig; char opaque[8]; } pthread_mutexattr_t;
typedef struct { long sig; char opaque[40]; } pthread_cond_t;
typedef struct { long sig; char opaque[192]; } pthread_rwlock_t;
typedef struct { long sig; char opaque[8]; } pthread_once_t;
typedef unsigned long pthread_key_t;
int pthread_create(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
void pthread_exit(void *);
int pthread_attr_init(pthread_attr_t *);
int pthread_attr_setdetachstate(pthread_attr_t *, int);
int pthread_attr_getdetachstate(const pthread_attr_t *, int *);
int pthread_attr_setstacksize(pthread_attr_t *, size_t);
int pthread_mutex_lock(pthread_mutex_t *);
int pthread_mutex_trylock(pthread_mutex_t *);
int pthread_mutex_unlock(pthread_mutex_t *);
int pthread_mutex_init(pthread_mutex_t *, const pthread_mutexattr_t *);
int pthread_mutex_destroy(pthread_mutex_t *);
int pthread_mutexattr_init(pthread_mutexattr_t *);
int pthread_mutexattr_settype(pthread_mutexattr_t *, int);
int pthread_cond_wait(pthread_cond_t *, pthread_mutex_t *);
int pthread_cond_signal(pthread_cond_t *);
int pthread_rwlock_rdlock(pthread_rwlock_t *);
int pthread_rwlock_trywrlock(pthread_rwlock_t *);
int pthread_rwlock_unlock(pthread_rwlock_t *);
int pthread_once(pthread_once_t *, void (*)(void));
int pthread_key_create(pthread_key_t *, void (*)(void *));
int pthread_setspecific(pthread_key_t, const void *);
void *pthread_getspecific(pthread_key_t);
pthread_t pthread_self(void);
int pthread_equal(pthread_t, pthread_t);
int pthread_threadid_np(pthread_t, unsigned long long *);
int pthread_main_np(void);
static pthread_mutex_t lock = { 0x32AAABA7, {0} };
static pthread_mutex_t rec = { 0x32AAABA2, {0} };
static pthread_mutex_t chk = { 0x32AAABA1, {0} };
static pthread_cond_t cond = { 0x3CB0B1BB, {0} };
static pthread_rwlock_t rw = { 0x2DA8B3B4, {0} };
static pthread_once_t once = { 0x30B1BCBA, {0} };
static pthread_key_t key;
static long counter, ready_flag, once_runs, destructed;
static void init_once(void) { once_runs++; }
static void dtor(void *v) { pthread_mutex_lock(&lock); destructed += (long)v; pthread_mutex_unlock(&lock); }
static void *worker(void *arg) {
    pthread_once(&once, init_once);
    pthread_setspecific(key, arg);
    for (int i = 0; i < 20000; i++) { pthread_mutex_lock(&lock); counter++; pthread_mutex_unlock(&lock); }
    return (void *)((long)pthread_getspecific(key) * 10);
}
static void *exiter(void *arg) { pthread_exit((void *)42); return 0; }
static void *waiter(void *arg) {
    pthread_mutex_lock(&lock);
    while (!ready_flag) pthread_cond_wait(&cond, &lock);
    pthread_mutex_unlock(&lock);
    return (void *)7;
}
static void *gs_reader(void *arg) {
    unsigned long self;
    __asm__ volatile("mov %%gs:0, %0" : "=r"(self));
    return (void *)(long)(self != 0);
}
int main(void) {
    pthread_key_create(&key, dtor);
    pthread_t t[4];
    for (long i = 0; i < 4; i++) pthread_create(&t[i], 0, worker, (void *)(i + 1));
    long sum = 0;
    for (int i = 0; i < 4; i++) { void *r; pthread_join(t[i], &r); sum += (long)r; }
    printf("counter %ld, results %ld, once %ld, destructors %ld\n", counter, sum, once_runs, destructed);
    pthread_t e; void *ev;
    pthread_create(&e, 0, exiter, 0);
    pthread_join(e, &ev);
    printf("pthread_exit value %ld\n", (long)ev);
    pthread_t w; void *wv;
    pthread_create(&w, 0, waiter, 0);
    pthread_mutex_lock(&lock); ready_flag = 1; pthread_cond_signal(&cond); pthread_mutex_unlock(&lock);
    pthread_join(w, &wv);
    printf("condition %ld\n", (long)wv);
    pthread_attr_t attr; int ds = 0;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 1 << 20);
    pthread_attr_setdetachstate(&attr, 1);
    pthread_attr_getdetachstate(&attr, &ds);
    pthread_t g; void *gv;
    pthread_create(&g, &attr, gs_reader, 0);
    pthread_join(g, &gv);
    printf("detachstate %d, thread TSD at %%gs %ld\n", ds, (long)gv);
    printf("recursive: %d %d %d %d\n", pthread_mutex_lock(&rec), pthread_mutex_lock(&rec), pthread_mutex_unlock(&rec), pthread_mutex_unlock(&rec));
    pthread_mutex_lock(&chk);
    printf("errorcheck relock: %d (EDEADLK is 11)\n", pthread_mutex_lock(&chk));
    pthread_mutex_unlock(&chk);
    pthread_mutex_lock(&lock);
    printf("trylock busy: %d\n", pthread_mutex_trylock(&lock));
    pthread_mutex_unlock(&lock);
    pthread_mutex_t m; pthread_mutexattr_t ma;
    pthread_mutexattr_init(&ma);
    pthread_mutexattr_settype(&ma, 2);
    printf("init recursive: %d %d %d\n", pthread_mutex_init(&m, &ma), pthread_mutex_lock(&m), pthread_mutex_lock(&m));
    pthread_mutex_t bad = { 0, {0} };
    printf("uninitialised: %d\n", pthread_mutex_lock(&bad));
    printf("rwlock: %d %d %d\n", pthread_rwlock_rdlock(&rw), pthread_rwlock_trywrlock(&rw), pthread_rwlock_unlock(&rw));
    unsigned long long tid = 0;
    printf("main %d, self equal %d, threadid %d\n", pthread_main_np(), pthread_equal(pthread_self(), pthread_self()), pthread_threadid_np(0, &tid) == 0 && tid > 0);
    return 0;
}
