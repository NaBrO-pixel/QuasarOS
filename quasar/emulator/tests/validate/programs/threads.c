/* Threads program for the validation suite (docs/VALIDATION.md §4).
 *
 * Built natively for Linux and as a Mach-O program with the Quasar SDK;
 * the outputs must be identical. A bounded queue with condition variables
 * (producers and consumers), a read-write lock, recursive and error-check
 * mutexes, thread-specific data with destructors, once, and detached
 * threads. The output does not depend on scheduling. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#ifdef __APPLE__
/* Darwin x86_64 layouts (the SDK has no <pthread.h> yet). */
typedef struct _opaque_pthread_t *pthread_t;
typedef struct { long sig; char opaque[56]; } pthread_attr_t;
typedef struct { long sig; char opaque[56]; } pthread_mutex_t;
typedef struct { long sig; char opaque[8]; } pthread_mutexattr_t;
typedef struct { long sig; char opaque[40]; } pthread_cond_t;
typedef struct { long sig; char opaque[8]; } pthread_condattr_t;
typedef struct { long sig; char opaque[192]; } pthread_rwlock_t;
typedef struct { long sig; char opaque[16]; } pthread_rwlockattr_t;
typedef struct { long sig; char opaque[8]; } pthread_once_t;
typedef unsigned long pthread_key_t;
#define PTHREAD_MUTEX_INITIALIZER {0x32AAABA7, {0}}
#define PTHREAD_COND_INITIALIZER {0x3CB0B1BB, {0}}
#define PTHREAD_ONCE_INIT {0x30B1BCBA, {0}}
#define PTHREAD_MUTEX_ERRORCHECK 1
#define PTHREAD_MUTEX_RECURSIVE 2
#define PTHREAD_CREATE_DETACHED 2
int pthread_create(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int pthread_detach(pthread_t);
int pthread_attr_init(pthread_attr_t *);
int pthread_attr_destroy(pthread_attr_t *);
int pthread_attr_setdetachstate(pthread_attr_t *, int);
int pthread_mutex_init(pthread_mutex_t *, const pthread_mutexattr_t *);
int pthread_mutex_destroy(pthread_mutex_t *);
int pthread_mutex_lock(pthread_mutex_t *);
int pthread_mutex_trylock(pthread_mutex_t *);
int pthread_mutex_unlock(pthread_mutex_t *);
int pthread_mutexattr_init(pthread_mutexattr_t *);
int pthread_mutexattr_destroy(pthread_mutexattr_t *);
int pthread_mutexattr_settype(pthread_mutexattr_t *, int);
int pthread_mutexattr_gettype(const pthread_mutexattr_t *, int *);
int pthread_cond_init(pthread_cond_t *, const pthread_condattr_t *);
int pthread_cond_destroy(pthread_cond_t *);
int pthread_cond_wait(pthread_cond_t *, pthread_mutex_t *);
int pthread_cond_signal(pthread_cond_t *);
int pthread_cond_broadcast(pthread_cond_t *);
int pthread_rwlock_init(pthread_rwlock_t *, const pthread_rwlockattr_t *);
int pthread_rwlock_destroy(pthread_rwlock_t *);
int pthread_rwlock_rdlock(pthread_rwlock_t *);
int pthread_rwlock_wrlock(pthread_rwlock_t *);
int pthread_rwlock_tryrdlock(pthread_rwlock_t *);
int pthread_rwlock_trywrlock(pthread_rwlock_t *);
int pthread_rwlock_unlock(pthread_rwlock_t *);
int pthread_key_create(pthread_key_t *, void (*)(void *));
int pthread_key_delete(pthread_key_t);
int pthread_setspecific(pthread_key_t, const void *);
void *pthread_getspecific(pthread_key_t);
int pthread_once(pthread_once_t *, void (*)(void));
#else
#include <pthread.h>
#endif

#define QN 4
#define ITEMS 2000
#define PRODUCERS 3
#define CONSUMERS 3

static pthread_mutex_t qlock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t not_full = PTHREAD_COND_INITIALIZER;
static pthread_cond_t not_empty;
static int queue[QN], head, count, done_producers;
static long consumed_sum[CONSUMERS];
static int consumed_n[CONSUMERS];

static void *producer(void *arg)
{
    int base = (int)(long)arg * ITEMS;
    for (int i = 1; i <= ITEMS; i++) {
        pthread_mutex_lock(&qlock);
        while (count == QN) pthread_cond_wait(&not_full, &qlock);
        queue[(head + count) % QN] = base + i;
        count++;
        pthread_cond_signal(&not_empty);
        pthread_mutex_unlock(&qlock);
    }
    pthread_mutex_lock(&qlock);
    done_producers++;
    pthread_cond_broadcast(&not_empty);
    pthread_mutex_unlock(&qlock);
    return NULL;
}

static void *consumer(void *arg)
{
    int me = (int)(long)arg;
    for (;;) {
        pthread_mutex_lock(&qlock);
        while (count == 0 && done_producers < PRODUCERS) pthread_cond_wait(&not_empty, &qlock);
        if (count == 0) {
            pthread_mutex_unlock(&qlock);
            return NULL;
        }
        int v = queue[head];
        head = (head + 1) % QN;
        count--;
        pthread_cond_signal(&not_full);
        pthread_mutex_unlock(&qlock);
        consumed_sum[me] += v;
        consumed_n[me]++;
    }
}

static pthread_rwlock_t rw;
static int table[16];
static void *writer(void *arg)
{
    for (int i = 0; i < 500; i++) {
        pthread_rwlock_wrlock(&rw);
        for (int k = 0; k < 16; k++) table[k] += (int)(long)arg;
        pthread_rwlock_unlock(&rw);
    }
    return NULL;
}
static void *reader(void *arg)
{
    long bad = 0;
    (void)arg;
    for (int i = 0; i < 500; i++) {
        pthread_rwlock_rdlock(&rw);
        for (int k = 1; k < 16; k++) bad += table[k] != table[0]; /* a writer updates all 16 at once */
        pthread_rwlock_unlock(&rw);
    }
    return (void *)bad;
}

static pthread_key_t key;
static int destructed;
static pthread_mutex_t dlock = PTHREAD_MUTEX_INITIALIZER;
static void destroy(void *p)
{
    pthread_mutex_lock(&dlock);
    destructed += *(int *)p;
    pthread_mutex_unlock(&dlock);
    free(p);
}
static void *with_key(void *arg)
{
    int *v = malloc(sizeof *v);
    *v = (int)(long)arg;
    pthread_setspecific(key, v);
    return (void *)(long)(*(int *)pthread_getspecific(key) * 2);
}

static pthread_once_t once = PTHREAD_ONCE_INIT;
static int once_runs;
static void init_once(void) { once_runs++; }
static void *call_once(void *arg) { (void)arg; pthread_once(&once, init_once); return NULL; }

static volatile int detached_ran;
static void *detached(void *arg) { (void)arg; __atomic_store_n(&detached_ran, 1, __ATOMIC_SEQ_CST); return NULL; }

int main(void)
{
    pthread_cond_init(&not_empty, NULL);
    pthread_t p[PRODUCERS], c[CONSUMERS];
    for (long i = 0; i < CONSUMERS; i++) pthread_create(&c[i], NULL, consumer, (void *)i);
    for (long i = 0; i < PRODUCERS; i++) pthread_create(&p[i], NULL, producer, (void *)i);
    for (int i = 0; i < PRODUCERS; i++) pthread_join(p[i], NULL);
    for (int i = 0; i < CONSUMERS; i++) pthread_join(c[i], NULL);
    long sum = 0;
    int n = 0;
    for (int i = 0; i < CONSUMERS; i++) { sum += consumed_sum[i]; n += consumed_n[i]; }
    long n_all = (long)PRODUCERS * ITEMS;
    printf("queue: %d items, sum %ld (expected %ld)\n", n, sum, n_all * (n_all + 1) / 2);
    pthread_cond_destroy(&not_empty);

    pthread_rwlock_init(&rw, NULL);
    pthread_t w[2], r[4];
    for (long i = 0; i < 2; i++) pthread_create(&w[i], NULL, writer, (void *)(i + 1));
    for (int i = 0; i < 4; i++) pthread_create(&r[i], NULL, reader, NULL);
    long bad = 0;
    for (int i = 0; i < 2; i++) pthread_join(w[i], NULL);
    for (int i = 0; i < 4; i++) { void *b; pthread_join(r[i], &b); bad += (long)b; }
    printf("rwlock: table %d, torn reads %ld\n", table[0], bad);
    printf("rwlock try: rd %d wr %d\n", pthread_rwlock_tryrdlock(&rw), pthread_rwlock_trywrlock(&rw) == EBUSY);
    pthread_rwlock_unlock(&rw);
    pthread_rwlock_destroy(&rw);

    pthread_mutexattr_t ma;
    pthread_mutexattr_init(&ma);
    pthread_mutexattr_settype(&ma, PTHREAD_MUTEX_RECURSIVE);
    int type = -1;
    pthread_mutexattr_gettype(&ma, &type);
    pthread_mutex_t rec;
    pthread_mutex_init(&rec, &ma);
    printf("recursive: type ok %d, lock %d %d trylock %d\n", type == PTHREAD_MUTEX_RECURSIVE, pthread_mutex_lock(&rec),
           pthread_mutex_lock(&rec), pthread_mutex_trylock(&rec));
    pthread_mutex_unlock(&rec);
    pthread_mutex_unlock(&rec);
    pthread_mutex_unlock(&rec);
    pthread_mutex_destroy(&rec);
    pthread_mutexattr_settype(&ma, PTHREAD_MUTEX_ERRORCHECK);
    pthread_mutex_t ec;
    pthread_mutex_init(&ec, &ma);
    pthread_mutex_lock(&ec);
    printf("errorcheck: relock EDEADLK %d, unlock %d, unlock again EPERM %d\n", pthread_mutex_lock(&ec) == EDEADLK,
           pthread_mutex_unlock(&ec), pthread_mutex_unlock(&ec) == EPERM);
    pthread_mutex_destroy(&ec);
    pthread_mutexattr_destroy(&ma);

    pthread_key_create(&key, destroy);
    pthread_t k[5];
    long ksum = 0;
    for (long i = 0; i < 5; i++) pthread_create(&k[i], NULL, with_key, (void *)(i + 1));
    for (int i = 0; i < 5; i++) { void *v; pthread_join(k[i], &v); ksum += (long)v; }
    printf("keys: values %ld, destructors %d\n", ksum, destructed);
    printf("key delete %d\n", pthread_key_delete(key));

    pthread_t o[4];
    for (int i = 0; i < 4; i++) pthread_create(&o[i], NULL, call_once, NULL);
    for (int i = 0; i < 4; i++) pthread_join(o[i], NULL);
    printf("once: %d\n", once_runs);

    pthread_attr_t at;
    pthread_attr_init(&at);
    pthread_attr_setdetachstate(&at, PTHREAD_CREATE_DETACHED);
    pthread_t d;
    pthread_create(&d, &at, detached, NULL);
    pthread_attr_destroy(&at);
    pthread_t d2;
    pthread_create(&d2, NULL, detached, NULL);
    printf("detach %d\n", pthread_detach(d2));
    for (int i = 0; i < 1000 && !__atomic_load_n(&detached_ran, __ATOMIC_SEQ_CST); i++) usleep(1000);
    printf("detached ran %d\n", detached_ran);
    return 0;
}
