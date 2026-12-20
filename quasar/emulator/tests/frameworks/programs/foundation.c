/* Foundation's C functions and AppKit's NSBeep (docs/FRAMEWORKS.md §5, §7). */
#include <AppKit/AppKit.h>

int printf(const char *, ...);
char *getenv(const char *);
int strcmp(const char *, const char *);
int snprintf(char *, unsigned long, const char *, ...);

static const char *text(CFStringRef s, char *buf, long n) {
    return CFStringGetCString(s, buf, n, kCFStringEncodingUTF8) ? buf : "(not convertible)";
}

int main(void) {
    char a[512], b[512];
    NSLog(CFSTR("hello from NSLog: %@ %d %.1f"), CFSTR("object"), 42, 1.5);
    NSLog(CFSTR("ends with a newline\n"));
    printf("home matches $HOME: %d\n", strcmp(text(NSHomeDirectory(), a, sizeof a), getenv("HOME")) == 0);
    printf("same object twice: %d\n", NSHomeDirectory() == NSHomeDirectory());
    printf("temporary: %s\n", text(NSTemporaryDirectory(), a, sizeof a));
    printf("user name is set: %d\n", CFStringGetLength(NSUserName()) > 0);
    printf("full name is set: %d\n", CFStringGetLength(NSFullUserName()) > 0);
    CFArrayRef docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, 0);
    printf("documents: %ld %s\n", (long)CFArrayGetCount(docs), text(CFArrayGetValueAtIndex(docs, 0), a, sizeof a));
    CFArrayRef lib = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                         NSUserDomainMask | NSLocalDomainMask | NSSystemDomainMask, 0);
    printf("application support: %ld\n", (long)CFArrayGetCount(lib));
    for (long i = 0; i < CFArrayGetCount(lib); i++) printf("  %s\n", text(CFArrayGetValueAtIndex(lib, i), a, sizeof a));
    CFArrayRef caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, 1);
    /* FD-4: the user's Library is the configured library (run.sh sets
     * WANT_LIBRARY to it). */
    snprintf(b, sizeof b, "%s/Caches", getenv("WANT_LIBRARY") ? getenv("WANT_LIBRARY") : "");
    printf("caches expanded: %d\n", strcmp(text(CFArrayGetValueAtIndex(caches, 0), a, sizeof a), b) == 0);

    NSRange u = NSUnionRange(NSMakeRange(2, 3), NSMakeRange(8, 2));
    NSRange i = NSIntersectionRange(NSMakeRange(2, 5), NSMakeRange(4, 10));
    NSRange none = NSIntersectionRange(NSMakeRange(0, 2), NSMakeRange(5, 2));
    printf("union %lu/%lu intersection %lu/%lu disjoint %lu/%lu\n", u.location, u.length, i.location, i.length,
           none.location, none.length);
    printf("page %lu (2^%lu), up %lu, down %lu, memory > 0: %d\n", NSPageSize(), NSLogPageSize(),
           NSRoundUpToMultipleOfPageSize(5000), NSRoundDownToMultipleOfPageSize(5000), NSRealMemoryAvailable() > 0);
    NSBeep();
    printf("done\n");
    return 0;
}
