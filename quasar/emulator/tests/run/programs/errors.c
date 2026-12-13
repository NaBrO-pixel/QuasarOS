/* A Quasar program test (tests/run/run.sh): see darwin.h. */
#include "darwin.h"
int main(void) {
    printf("35: %s\n", strerror(35));
    printf("11: %s\n", strerror(11));
    printf("88: %s\n", strerror(88));
    printf("0: %s\n", strerror(0));
    printf("999: %s\n", strerror(999));
    char small[8];
    printf("strerror_r small: %d\n", strerror_r(2, small, sizeof small));
    char big[64];
    printf("strerror_r: %d %s\n", strerror_r(2, big, sizeof big), big);
    printf("strerror_r unknown: %d\n", strerror_r(999, big, sizeof big));
    errno = 45;
    perror("perror");
    printf("errno kept: %d\n", errno);
    return 0;
}
