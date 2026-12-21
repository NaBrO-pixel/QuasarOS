/* Imports a CoreFoundation function Quasar does not provide: the program
 * must be refused at load time, naming it. */
#include <CoreFoundation/CoreFoundation.h>

unsigned long CFMachPortGetTypeID(void);

int main(void) { return CFMachPortGetTypeID() != 0; }
