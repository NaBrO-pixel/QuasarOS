/* CFRelease(NULL) stops the program, as on macOS. */
#include <CoreFoundation/CoreFoundation.h>

/* stderr is unbuffered, so the line survives the abort. */
struct __sFILE;
extern struct __sFILE *__stderrp;
int fprintf(struct __sFILE *, const char *, ...);

int main(void) {
    fprintf(__stderrp, "before\n");
    CFRelease(NULL);
    fprintf(__stderrp, "not reached\n");
    return 0;
}
