/* CoreServices (docs/REAL_APPLICATIONS.md R3): LSRegisterURL and
 * LSCopyApplicationURLsForURL over bundles that run.sh makes in DIR, and the
 * uniform type identifiers. Usage: coreservices DIR. Negative cases: NULL,
 * a URL that is not a file URL, a missing path, a directory that is not an
 * application, an application without its executable, and URLs nothing
 * registered can open. */
#include <CoreServices/CoreServices.h>
#include <stdio.h>
#include <string.h>

static const char *dir;

static CFURLRef file_url(const char *name, Boolean is_dir) {
    char path[1024];
    snprintf(path, sizeof path, "%s/%s", dir, name);
    CFStringRef s = CFStringCreateWithCString(NULL, path, kCFStringEncodingUTF8);
    CFURLRef u = CFURLCreateWithFileSystemPath(NULL, s, kCFURLPOSIXPathStyle, is_dir);
    CFRelease(s);
    return u;
}

static CFURLRef url(const char *text) {
    CFStringRef s = CFStringCreateWithCString(NULL, text, kCFStringEncodingUTF8);
    CFURLRef u = CFURLCreateWithString(NULL, s, NULL);
    CFRelease(s);
    return u;
}

static void reg(const char *label, CFURLRef u) {
    printf("register %s: %d\n", label, (int)LSRegisterURL(u, true));
    if (u != NULL) CFRelease(u);
}

static void lookup(const char *label, CFURLRef u) {
    CFArrayRef a = LSCopyApplicationURLsForURL(u, 0xffffffff);
    printf("open %s:", label);
    if (a == NULL) {
        printf(" NULL\n");
    } else {
        for (CFIndex i = 0; i < CFArrayGetCount(a); i++) {
            CFStringRef n = CFURLCopyLastPathComponent((CFURLRef)CFArrayGetValueAtIndex(a, i));
            char b[256];
            CFStringGetCString(n, b, sizeof b, kCFStringEncodingUTF8);
            printf(" %s", b);
            CFRelease(n);
        }
        printf("\n");
        CFRelease(a);
    }
    if (u != NULL) CFRelease(u);
}

static void show(const char *label, CFStringRef s) {
    char b[256];
    CFStringGetCString(s, b, sizeof b, kCFStringEncodingUTF8);
    printf("%s %s\n", label, b);
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    dir = argv[1];
    lookup("before registering", file_url("notes.txt", false));
    reg("NULL", NULL);
    reg("http URL", url("http://example.com/Text.app"));
    reg("missing", file_url("Missing.app", true));
    reg("plain directory", file_url("plain", true));
    reg("no executable", file_url("Broken.app", true));
    reg("Text.app", file_url("Text.app", true));
    reg("Any.app", file_url("Any.app", true));
    reg("Web.app", file_url("Web.app", true));
    reg("Text.app again", file_url("Text.app", true));
    lookup("notes.txt", file_url("notes.txt", false));
    lookup("NOTES.TXT", file_url("NOTES.TXT", false));
    lookup("photo.png", file_url("photo.png", false));
    lookup("quasartest:", url("quasartest://item/1"));
    lookup("QUASARTEST:", url("QUASARTEST://item/1"));
    lookup("http:", url("http://example.com/"));
    lookup("NULL", NULL);
    show("kUTTypeItem", kUTTypeItem);
    show("kUTTypeFolder", kUTTypeFolder);
    show("kUTTypePlainText", kUTTypePlainText);
    show("kUTTypeApplicationBundle", kUTTypeApplicationBundle);
    show("kUTTypeAppleICNS", kUTTypeAppleICNS);
    return 0;
}
