/* dlsym, fileno and __snprintf_chk (docs/REAL_APPLICATIONS.md R4a).
 * dlsym finds the program's own exported function and what Quasar serves
 * (libSystem, CoreFoundation, libobjc), and gives NULL for a name Quasar
 * does not serve (a host-only glibc function, an undocumented Security
 * function), for an underscore-prefixed name, for NULL, and for a handle
 * other than RTLD_DEFAULT. */
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <CoreFoundation/CoreFoundation.h>

int __snprintf_chk(char *s, size_t maxlen, int flag, size_t slen, const char *format, ...);

__attribute__((visibility("default"))) int quasar_test_exported(int x) { return x * 3; }

static void found(const char *name) {
    void *p = dlsym(RTLD_DEFAULT, name);
    printf("%s: %s\n", name, p ? "found" : "NULL");
}

int main(void) {
    int (*own)(int) = (int (*)(int))dlsym(RTLD_DEFAULT, "quasar_test_exported");
    printf("own function: %d\n", own ? own(14) : -1);
    size_t (*len)(const char *) = (size_t (*)(const char *))dlsym(RTLD_DEFAULT, "strlen");
    printf("strlen: %d\n", len ? (int)len("quasar") : -1);
    printf("strlen is the bound one: %s\n", len == strlen ? "yes" : "no");
    CFIndex (*count)(CFArrayRef) = (CFIndex (*)(CFArrayRef))dlsym(RTLD_DEFAULT, "CFArrayGetCount");
    printf("CFArrayGetCount: %s\n", count == CFArrayGetCount ? "the same function" : "different");
    found("objc_msgSend");
    found("kCFBooleanTrue");
    found("AuthorizationExecuteWithPrivileges");
    found("gnu_get_libc_version");
    found("_strlen");
    found("");
    printf("NULL name: %s\n", dlsym(RTLD_DEFAULT, NULL) ? "found" : "NULL");
    printf("RTLD_NEXT: %s\n", dlsym((void *)-1, "strlen") ? "found" : "NULL");

    printf("fileno: %d %d %d\n", fileno(stdin), fileno(stdout), fileno(stderr));
    FILE *f = fdopen(dup(1), "w");
    printf("fileno of fdopen: %s\n", fileno(f) > 2 ? "the new descriptor" : "wrong");
    fclose(f);

    char buf[16];
    int n = __snprintf_chk(buf, sizeof buf, 0, sizeof buf, "%s-%d", "ab", 42);
    printf("__snprintf_chk: %d \"%s\"\n", n, buf);
    n = __snprintf_chk(buf, 4, 1, sizeof buf, "%s", "truncated");
    printf("__snprintf_chk truncates: %d \"%s\"\n", n, buf);
    fflush(stdout);
    /* maxlen larger than the object: glibc stops the program */
    __snprintf_chk(buf, 64, 1, sizeof buf, "%s", "x");
    printf("not reached\n");
    return 0;
}
