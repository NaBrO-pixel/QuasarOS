/* Declaring a function by hand does not make it link: the link stubs list
 * only what Quasar provides, so the program fails at link time instead of
 * at run time. */
#include <CoreFoundation/CoreFoundation.h>

extern unsigned long CFMachPortGetTypeID(void);

int main(void) {
    return CFMachPortGetTypeID() != 0;
}
