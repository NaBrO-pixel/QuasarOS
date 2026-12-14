/* Prints its arguments, one per line in brackets, and exits with 40 + argc:
 * tests/run.sh checks that quasar-exec passes both through unchanged. */
#include <stdio.h>

int main(int argc, char **argv) {
    for (int i = 0; i < argc; i++) printf("[%s]\n", argv[i]);
    return 40 + argc;
}
