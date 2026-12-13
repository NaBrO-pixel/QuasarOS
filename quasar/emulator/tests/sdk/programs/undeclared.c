/* CFURL is not in Quasar's subset: the headers do not declare it, so this
 * does not compile (an implicit declaration is an error in C99 and later). */
#include <CoreFoundation/CoreFoundation.h>

int main(void) {
    return CFURLCreateWithString(NULL, CFSTR("https://example.org"), NULL) != NULL;
}
