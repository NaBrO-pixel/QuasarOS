/* Declaring a function by hand does not make it link: the link stubs list
 * only what Quasar provides, so the program fails at link time instead of
 * at run time. */
#include <CoreFoundation/CoreFoundation.h>

extern CFStringRef CFURLGetString(const void *url);

int main(void) {
    return CFURLGetString(NULL) != NULL;
}
