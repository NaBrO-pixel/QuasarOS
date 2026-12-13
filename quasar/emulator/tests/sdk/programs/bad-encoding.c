/* Only the encodings Quasar supports are declared. */
#include <CoreFoundation/CoreFoundation.h>

int main(void) {
    return CFStringIsEncodingAvailable(kCFStringEncodingWindowsLatin1);
}
