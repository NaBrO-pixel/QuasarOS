/* Imports a CoreFoundation function Quasar does not provide: the program
 * must be refused at load time, naming it. */
#include <CoreFoundation/CoreFoundation.h>

const void *CFRunLoopGetCurrent(void);

int main(void) { return CFRunLoopGetCurrent() != 0; }
