/* Quasar SDK sample: strings with CoreFoundation and NSLog.
 *
 *     quasar-cc -o hello hello.c -framework Foundation
 *     quasar run ./hello Ada
 */
#include <CoreFoundation/CoreFoundation.h>
#include <Foundation/Foundation.h>
#include <stdio.h>

int main(int argc, char **argv) {
    const char *who = argc > 1 ? argv[1] : "world";
    CFStringRef name = CFStringCreateWithCString(kCFAllocatorDefault, who, kCFStringEncodingUTF8);
    CFStringRef greeting = CFStringCreateWithFormat(NULL, NULL, CFSTR("Hello, %@! (%ld characters)"), name,
                                                    (long)CFStringGetLength(name));

    char buf[128];
    if (CFStringGetCString(greeting, buf, sizeof buf, kCFStringEncodingUTF8)) printf("%s\n", buf);

    CFMutableStringRef shout = CFStringCreateMutableCopy(NULL, 0, greeting);
    CFStringUppercase(shout, NULL);
    if (CFStringGetCString(shout, buf, sizeof buf, kCFStringEncodingUTF8)) printf("%s\n", buf);

    NSLog(CFSTR("NSLog goes to standard error: %@"), name);

    CFRelease(shout);
    CFRelease(greeting);
    CFRelease(name);
    return 0;
}
