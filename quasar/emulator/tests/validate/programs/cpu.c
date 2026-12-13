/* CPU coverage program for the validation suite (docs/VALIDATION.md §4).
 *
 * Built twice from this source: natively for Linux and as an x86_64
 * Mach-O program with the Quasar SDK, which runs under `quasar run`. The
 * two outputs must be identical. Each line exercises one class of
 * instructions; guest code runs natively, so this checks that Quasar's
 * loader, calling convention and process state (stack alignment, %gs,
 * MXCSR and x87 control words, signal masks) leave them working.
 * Optional extensions are used only when CPUID reports them; both runs
 * are on the same CPU, so they take the same branches. */
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdarg.h>
#include <emmintrin.h>

static void cpuid(uint32_t leaf, uint32_t sub, uint32_t r[4])
{
    __asm__ volatile("cpuid" : "=a"(r[0]), "=b"(r[1]), "=c"(r[2]), "=d"(r[3]) : "a"(leaf), "c"(sub));
}

static volatile uint64_t sink;

static uint64_t integer_ops(uint64_t x)
{
    uint64_t a = x * 0x9E3779B97F4A7C15ULL;
    uint32_t b = (uint32_t)(a >> 17) / 7u;
    int64_t c = (int64_t)a / -13;
    int64_t d = (int64_t)a % 1000003;
    uint64_t e = (a << 13) | (a >> 51); /* rotate */
    unsigned __int128 m = (unsigned __int128)a * 0xFFFFFFFFFFFFFFC5ULL;
    return a ^ b ^ (uint64_t)c ^ (uint64_t)d ^ e ^ (uint64_t)(m >> 64) ^ (uint64_t)m;
}

static unsigned bits(uint64_t x)
{
    return (unsigned)__builtin_popcountll(x) * 1000000u + (unsigned)__builtin_clzll(x | 1) * 1000u +
           (unsigned)__builtin_ctzll(x | (1ULL << 63)) + (unsigned)(__builtin_bswap32((uint32_t)x) & 0xff);
}

static double floating(int n)
{
    double s = 0;
    for (int i = 1; i <= n; i++) s += 1.0 / ((double)i * (double)i);
    float f = 0;
    for (int i = 1; i <= n; i++) f += 1.0f / (float)i;
    return s + (double)f;
}

static long double x87(int n)
{
    long double s = 1;
    for (int i = 1; i <= n; i++) s *= 1.0L + 1.0L / (long double)i;
    return s;
}

static int sse2(void)
{
    __m128i a = _mm_set_epi32(4, 3, 2, 1), b = _mm_set_epi32(40, 30, 20, 10);
    __m128i c = _mm_add_epi32(_mm_mullo_epi16(a, b), _mm_shuffle_epi32(a, 0x1B));
    int out[4];
    _mm_storeu_si128((__m128i *)out, c);
    __m128d x = _mm_set_pd(2.5, -1.25), y = _mm_sqrt_pd(_mm_mul_pd(x, x));
    double d[2];
    _mm_storeu_pd(d, y);
    return out[0] + out[1] * 10 + out[2] * 100 + out[3] * 1000 + (int)(d[0] * 100 + d[1] * 1000);
}

__attribute__((target("avx2"))) static int avx2(void)
{
    __asm__ volatile("vpxor %%ymm0, %%ymm0, %%ymm0" ::: "xmm0");
    int a[8], b[8], c[8];
    for (int i = 0; i < 8; i++) { a[i] = i + 1; b[i] = (i + 1) * 3; }
    for (int i = 0; i < 8; i++) c[i] = a[i] * b[i]; /* vectorised with AVX2 at -O2 */
    int s = 0;
    for (int i = 0; i < 8; i++) s += c[i];
    __asm__ volatile("vzeroupper");
    return s;
}

__attribute__((target("aes"))) static uint64_t aes(void)
{
    __m128i k = _mm_set_epi64x(0x0123456789abcdefLL, 0x0fedcba987654321LL);
    __m128i v = _mm_set_epi64x(0x1111111111111111LL, 0x2222222222222222LL);
    __m128i r;
    __asm__("aesenc %1, %0" : "=x"(r) : "x"(k), "0"(v));
    uint64_t o[2];
    _mm_storeu_si128((__m128i *)o, r);
    return o[0] ^ o[1];
}

static int atomics(void)
{
    int v = 5;
    __atomic_fetch_add(&v, 3, __ATOMIC_SEQ_CST);
    int expect = 8;
    __atomic_compare_exchange_n(&v, &expect, 42, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
    long w = __atomic_exchange_n((long *)&sink, 7L, __ATOMIC_ACQ_REL);
    (void)w;
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    return v + (int)__atomic_load_n((long *)&sink, __ATOMIC_ACQUIRE);
}

static int depth(int n) { return n == 0 ? 0 : 1 + depth(n - 1) + (int)(sink & 0); }

static int dispatch(int k)
{
    switch (k) { /* a jump table */
    case 0: return 11; case 1: return 23; case 2: return 37; case 3: return 41;
    case 4: return 53; case 5: return 67; case 6: return 71; default: return -1;
    }
}

static long sum_va(int n, ...)
{
    va_list ap;
    va_start(ap, n);
    long s = 0;
    for (int i = 0; i < n; i++) s += (i % 2) ? (long)va_arg(ap, double) : va_arg(ap, long);
    va_end(ap);
    return s;
}

struct big { long a, b, c; double d; };
static struct big make_big(long x) { struct big r = {x, x * 2, x * 3, (double)x / 4}; return r; }

int main(void)
{
    uint32_t r[4];
    cpuid(0, 0, r);
    char vendor[13];
    memcpy(vendor, &r[1], 4);
    memcpy(vendor + 4, &r[3], 4);
    memcpy(vendor + 8, &r[2], 4);
    vendor[12] = 0;
    cpuid(1, 0, r);
    int has_aes = (r[2] >> 25) & 1, has_osxsave = (r[2] >> 27) & 1, has_avx = (r[2] >> 28) & 1;
    cpuid(7, 0, r);
    int has_avx2 = (r[1] >> 5) & 1;
    if (has_avx2 && has_avx && has_osxsave) {
        uint32_t lo, hi;
        __asm__ volatile("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
        if ((lo & 6) != 6) has_avx2 = 0;
    } else {
        has_avx2 = 0;
    }
    printf("cpuid vendor %s aes %d avx2 %d\n", vendor, has_aes, has_avx2);

    uint64_t acc = 0;
    for (uint64_t i = 1; i < 1000; i++) acc ^= integer_ops(i * 7919);
    printf("integer %016llx\n", (unsigned long long)acc);
    printf("bits %u %u\n", bits(0xF0F0F0F0F0F0F0F0ULL), bits(12345));
    printf("float %.12f\n", floating(10000));
    printf("x87 %.10Lf\n", x87(50));
    printf("sse2 %d\n", sse2());
    if (has_avx2) printf("avx2 %d\n", avx2());
    else printf("avx2 not available\n");
    if (has_aes) printf("aes %016llx\n", (unsigned long long)aes());
    else printf("aes not available\n");
    unsigned mxcsr;
    __asm__ volatile("stmxcsr %0" : "=m"(mxcsr));
    unsigned short fcw;
    __asm__ volatile("fnstcw %0" : "=m"(fcw));
    printf("mxcsr %04x fcw %04x\n", mxcsr & 0xffc0, fcw);
    printf("atomics %d\n", atomics());
    printf("recursion %d\n", depth(20000));
    int t = 0;
    for (int k = 0; k < 8; k++) t += dispatch(k);
    printf("switch %d\n", t);
    printf("varargs %ld\n", sum_va(6, 1L, 2.9, 3L, 4.1, 5L, 6.5));
    struct big b = make_big(9);
    printf("struct %ld %ld %ld %.2f\n", b.a, b.b, b.c, b.d);
    uintptr_t sp;
    __asm__ volatile("mov %%rsp, %0" : "=r"(sp));
    printf("stack aligned %d\n", (int)((sp & 15) == 0 || (sp & 15) == 8));
    return 0;
}
