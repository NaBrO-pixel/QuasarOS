/* libc behaviour program for the validation suite (docs/VALIDATION.md §4).
 *
 * Built natively for Linux and as a Mach-O program with the Quasar SDK;
 * the outputs must be identical. It calls only functions the SDK declares,
 * through the Darwin interface (Darwin's errno values, FILE pointers,
 * variadic calls), so a difference shows a binding or translation error.
 * Errno values are printed as names, since Darwin and Linux number some
 * of them differently. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>

static int cmp_int(const void *a, const void *b) { return *(const int *)a - *(const int *)b; }

static const char *errname(int e)
{
    switch (e) {
    case 0: return "0";
    case ENOENT: return "ENOENT";
    case EEXIST: return "EEXIST";
    case EBADF: return "EBADF";
    case ENOTDIR: return "ENOTDIR";
    case EISDIR: return "EISDIR";
    case EINVAL: return "EINVAL";
    case ERANGE: return "ERANGE";
    case EAGAIN: return "EAGAIN";
    case ENAMETOOLONG: return "ENAMETOOLONG";
    default: return "other";
    }
}

int main(void)
{
    char buf[256];
    snprintf(buf, sizeof buf, "%d %i %u %ld %lld %llu %x %X %o %#x %+d % d %05d %-5d|", -42, 7, 3000000000u, -1L,
             -9223372036854775807LL - 1, 18446744073709551615ULL, 0xbeef, 0xbeef, 8, 255, 5, 5, 42, 42);
    puts(buf);
    snprintf(buf, sizeof buf, "%f %.3f %e %.2E %g %g %g %a %10.4f %-10.2e|", 3.14159265358979, 2.0 / 3, 12345.678,
             0.000123, 1e-5, 123456789.0, 0.5, 1.0, -2.5, 6.02e23);
    puts(buf);
    snprintf(buf, sizeof buf, "%s %.3s %10s %-10s %c %% %p", "hello", "abcdef", "right", "left", 'Z', (void *)0);
    puts(buf);
    int n = snprintf(buf, 8, "%s", "truncated output");
    printf("snprintf returns %d, kept '%s'\n", n, buf);

    printf("strtol %ld %ld %ld\n", strtol("  -123abc", NULL, 10), strtol("ff", NULL, 16), strtol("0x1F", NULL, 0));
    errno = 0;
    long big = strtol("99999999999999999999", NULL, 10);
    printf("strtol overflow %ld %s\n", big, errname(errno));
    printf("strtoull %llu strtod %.6f %.3e atoi %d atof %.2f\n", strtoull("18446744073709551615", NULL, 10),
           strtod("  -1.5e3x", NULL), strtod("1e-300", NULL), atoi("77z"), atof("2.75"));
    int x = 0, y = 0;
    char word[16];
    int got = sscanf("12 34 word", "%d %d %15s", &x, &y, word);
    printf("sscanf %d %d %d %s\n", got, x, y, word);

    int v[] = {5, -3, 99, 0, 42, -3, 7, 1000, -1000, 8};
    qsort(v, 10, sizeof v[0], cmp_int);
    printf("qsort");
    for (int i = 0; i < 10; i++) printf(" %d", v[i]);
    printf("\n");

    char s[64] = "hello";
    strcat(s, ", world");
    strncat(s, "!!!!!", 2);
    printf("strings %s %zu %d %d %s %s %s\n", s, strlen(s), strcmp("abc", "abd") < 0, strncmp("abcx", "abcy", 3),
           strchr(s, 'w'), strrchr(s, 'o'), strstr(s, "lo, "));
    char m[16] = "0123456789";
    memmove(m + 2, m, 6);
    printf("memmove %s memcmp %d memchr %s\n", m, memcmp("ab", "ac", 2) < 0, (char *)memchr(m, '5', 10));
    char *d = strdup("duplicate");
    printf("strdup %s %zu\n", d, strnlen(d, 4));
    free(d);
    char pat[11] = {0};
    memset(pat, 'x', 10);
    printf("memset %s\n", pat);

    void *p = malloc(16);
    p = realloc(p, 1 << 20);
    memset(p, 0xab, 1 << 20);
    unsigned char *q = calloc(1000, 4);
    int zero = 1;
    for (int i = 0; i < 4000; i++) zero &= q[i] == 0;
    printf("alloc %d %d\n", ((unsigned char *)p)[(1 << 20) - 1], zero);
    free(p);
    free(q);

    printf("math %.10f %.10f %.10f %.10f %.1f %.1f %.4f\n", sqrt(2.0), sin(1.0), cos(1.0), pow(2.0, 0.5), floor(-2.5),
           ceil(-2.5), fabs(-3.25));

    setenv("QUASAR_VALIDATE_VAR", "set", 1);
    printf("env %s ", getenv("QUASAR_VALIDATE_VAR"));
    unsetenv("QUASAR_VALIDATE_VAR");
    printf("%s\n", getenv("QUASAR_VALIDATE_VAR") ? "still set" : "unset");

    errno = 0;
    int fd = open("/nonexistent/validate", O_RDONLY);
    printf("open missing %d %s\n", fd, errname(errno));
    fd = open("/", O_WRONLY);
    printf("open dir for writing %d %s\n", fd, errname(errno));
    errno = 0;
    printf("close bad %d %s\n", close(-1), errname(errno));
    int pfd[2];
    if (pipe(pfd) == 0) {
        write(pfd[1], "through a pipe", 14);
        char pb[32] = {0};
        long r = read(pfd[0], pb, sizeof pb - 1);
        printf("pipe %ld %s\n", r, pb);
        close(pfd[0]);
        close(pfd[1]);
    }
    printf("strerror %s\n", strerror(ENOENT));
    fflush(stdout);
    fprintf(stderr, "stderr works\n");
    return 3;
}
