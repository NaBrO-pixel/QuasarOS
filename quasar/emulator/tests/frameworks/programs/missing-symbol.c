/* Imports a CoreFoundation function Quasar does not provide: the program
 * must be refused at load time, naming it. */
#include <CoreFoundation/CoreFoundation.h>

CFStringRef CFURLGetString(const void *url);

int main(void) { return CFURLGetString(0) != 0; }
