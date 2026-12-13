/* A Quasar program test (tests/run/run.sh): see darwin.h. */
#include "darwin.h"
static long sc(long nr, long a, long b, long c, int *carry) {
    long r; unsigned char cf;
    __asm__ volatile("syscall; setc %1" : "=a"(r), "=r"(cf) : "a"(nr), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory");
    *carry = cf;
    return r;
}
static long sc6(long nr, long a, long b, long c, long d, long e, long f, int *carry) {
    long r; unsigned char cf;
    register long r10 __asm__("r10") = d; register long r8 __asm__("r8") = e; register long r9 __asm__("r9") = f;
    __asm__ volatile("syscall; setc %1" : "=a"(r), "=r"(cf) : "a"(nr), "D"(a), "S"(b), "d"(c), "r"(r10), "r"(r8), "r"(r9) : "rcx", "r11", "memory");
    *carry = cf;
    return r;
}
void *mmap(void *, size_t, int, int, int, off_t);
int munmap(void *, size_t);
int main(void) {
    int c;
    long pid = sc(0x2000014, 0, 0, 0, &c);
    printf("getpid: same %d, carry %d\n", pid == getpid(), c);
    long w = sc(0x2000004, 1, (long)"raw write\n", 10, &c);
    printf("write: %ld, carry %d\n", w, c);
    long r = sc(0x2000005, (long)"/nonexistent/x", 0, 0, &c);
    printf("open missing: %ld, carry %d\n", r, c);
    r = sc(0x2000000 + 999, 0, 0, 0, &c);
    printf("unknown: %ld, carry %d\n", r, c);
    printf("task_self: 0x%lx\n", sc(0x100001c, 0, 0, 0, &c));
    char rnd[32] = {0};
    r = sc(0x20001f4, (long)rnd, 32, 0, &c);
    int nz = 0; for (int i = 0; i < 32; i++) nz |= rnd[i];
    printf("getentropy: %ld, carry %d, bytes %d\n", r, c, nz != 0);
    r = sc(0x20001f4, (long)rnd, 300, 0, &c);
    printf("getentropy too much: %ld, carry %d\n", r, c);
    char *p = (char *)sc6(0x20000c5, 0, 8192, 3, 0x1002, -1, 0, &c);
    p[0] = 'x'; p[8191] = 'y';
    printf("raw mmap: carry %d, %c%c\n", c, p[0], p[8191]);
    printf("raw munmap: %ld\n", sc(0x2000049, (long)p, 8192, 0, &c));
    char *q = mmap(0, 4096, 3, 0x1002, -1, 0);
    q[100] = 'z';
    printf("mmap: %c, munmap %d\n", q[100], munmap(q, 4096));
    printf("mmap bad flags: %d errno %d\n", mmap(0, 4096, 3, 0x80000, -1, 0) == (void *)-1, errno);
    return 0;
}
