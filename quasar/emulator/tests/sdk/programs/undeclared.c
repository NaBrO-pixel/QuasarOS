/* CFMachPort is not in Quasar's subset (no Mach ports): the headers
 * do not declare it, so this does not compile (an implicit declaration is
 * an error in C99 and later). */
#include <CoreFoundation/CoreFoundation.h>

int main(void) {
    return CFMachPortGetTypeID() != 0;
}
