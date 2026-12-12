/* The C side of the NovaC/C interoperability test (LANGUAGE_DECISIONS.md
 * LD-001). Everything NovaC exports comes from the header that
 * `ncc --emit=c-header` generated from interop.nc. */
#include <stddef.h>
#include <string.h>
#include "interop.h"

int c_triple(int x) { return 3 * x; }

static int add_one(int x) { return x + 1; }

int c_run(void)
{
    int v[4] = {1, 2, 3, 4};
    if (quasar_interop_sum(v, 4) != 10) return 1;
    if (quasar_interop_sum(v, 0) != 0) return 2;
    if (quasar_interop_sum(NULL, 3) != -1) return 3;

    char buf[32];
    long long n = quasar_interop_version(buf, sizeof buf);
    if (n <= 0 || (size_t)n != strlen(buf)) return 4;
    char tiny[2];
    if (quasar_interop_version(tiny, sizeof tiny) != -1) return 5;
    if (quasar_interop_version(NULL, 64) != -1) return 6;

    if (quasar_interop_apply(add_one, 41) != 42) return 7;
    if (quasar_interop_apply(NULL, 41) != -1) return 8;
    return 0;
}
