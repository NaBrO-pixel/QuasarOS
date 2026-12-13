/* CFString through Quasar's CoreFoundation (docs/FRAMEWORKS.md §3, §4). */
#include <CoreFoundation/CoreFoundation.h>

int printf(const char *, ...);

static void show(const char *label, CFStringRef s) {
    char buf[256];
    if (!CFStringGetCString(s, buf, sizeof buf, kCFStringEncodingUTF8)) {
        printf("%s: (not convertible)\n", label);
        return;
    }
    printf("%s: [%s] length %ld\n", label, buf, (long)CFStringGetLength(s));
}

int main(void) {
    CFStringRef k = CFSTR("constant");
    show("CFSTR", k);
    printf("CFSTR ptr: %s\n", CFStringGetCStringPtr(k, kCFStringEncodingASCII));
    printf("type: %d\n", CFGetTypeID(k) == CFStringGetTypeID());

    CFStringRef u = CFStringCreateWithCString(NULL, "h\xc3\xa9llo \xf0\x9f\x98\x80", kCFStringEncodingUTF8);
    show("utf8", u);
    printf("char 1: 0x%04x, char 6: 0x%04x\n", CFStringGetCharacterAtIndex(u, 1), CFStringGetCharacterAtIndex(u, 6));
    char latin[16];
    printf("as ASCII: %d\n", CFStringGetCString(u, latin, sizeof latin, kCFStringEncodingASCII));
    printf("cstring ptr of non-ASCII is NULL: %d\n", CFStringGetCStringPtr(u, kCFStringEncodingUTF8) == NULL);
    CFStringRef bad = CFStringCreateWithCString(NULL, "\xff\xfe", kCFStringEncodingUTF8);
    printf("invalid UTF-8 gives NULL: %d\n", bad == NULL);
    CFStringRef l1 = CFStringCreateWithCString(NULL, "caf\xe9", kCFStringEncodingISOLatin1);
    show("latin1", l1);

    CFStringRef a = CFStringCreateWithCString(NULL, "constant", kCFStringEncodingASCII);
    printf("equal to CFSTR: %d, same hash: %d, retain count %ld\n", CFEqual(a, k), CFHash(a) == CFHash(k),
           (long)CFGetRetainCount(a));
    printf("compare: %ld %ld %ld\n", (long)CFStringCompare(CFSTR("apple"), CFSTR("banana"), 0),
           (long)CFStringCompare(CFSTR("Apple"), CFSTR("apple"), 0),
           (long)CFStringCompare(CFSTR("Apple"), CFSTR("apple"), kCFCompareCaseInsensitive));
    CFRange r = CFStringFind(CFSTR("one two two"), CFSTR("two"), 0);
    CFRange rb = CFStringFind(CFSTR("one two two"), CFSTR("two"), kCFCompareBackwards);
    CFRange rn = CFStringFind(CFSTR("one two two"), CFSTR("three"), 0);
    printf("find: %ld/%ld back %ld none %ld/%ld\n", (long)r.location, (long)r.length, (long)rb.location,
           (long)rn.location, (long)rn.length);
    printf("prefix %d suffix %d\n", CFStringHasPrefix(k, CFSTR("con")), CFStringHasSuffix(k, CFSTR("ant")));

    CFMutableStringRef m = CFStringCreateMutable(NULL, 0);
    CFStringAppend(m, CFSTR("hello"));
    CFStringAppendCString(m, ", world", kCFStringEncodingUTF8);
    CFStringInsert(m, 0, CFSTR(">> "));
    CFStringDelete(m, CFRangeMake(0, 1));
    CFStringUppercase(m, NULL);
    show("mutable", m);
    CFStringRef sub = CFStringCreateWithSubstring(NULL, m, CFRangeMake(2, 5));
    show("substring", sub);
    printf("int %d double %.3f\n", (int)CFStringGetIntValue(CFSTR("  -42abc")), CFStringGetDoubleValue(CFSTR("2.75")));

    CFArrayRef parts = CFStringCreateArrayBySeparatingStrings(NULL, CFSTR("a,b,,c"), CFSTR(","));
    printf("parts: %ld\n", (long)CFArrayGetCount(parts));
    CFStringRef joined = CFStringCreateByCombiningStrings(NULL, parts, CFSTR("+"));
    show("joined", joined);

    CFStringRef f = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@|%d|%s|%.2f|%x|%5s|%-4d|%C|%%|%ld|%@"),
                                             CFSTR("obj"), -7, "cstr", 3.14159, 255, "pad", 12, (UniChar)0x263A,
                                             1234567890123L, (CFStringRef)NULL);
    show("format", f);
    CFMutableStringRef m2 = CFStringCreateMutableCopy(NULL, 0, CFSTR("n="));
    CFStringAppendFormat(m2, NULL, CFSTR("%d %g %e %u %hhd %lu"), 10, 0.5, 1e10, -1, 300, 18446744073709551615UL);
    show("append format", m2);
    CFStringRef many = CFStringCreateWithFormat(NULL, NULL, CFSTR("%d %d %d %d %d %d %d %d %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f"),
                                                1, 2, 3, 4, 5, 6, 7, 8, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0);
    show("stack arguments", many);
    CFShow(CFSTR("CFShow writes to stderr"));

    CFRelease(u);
    CFRelease(l1);
    CFRelease(a);
    CFRelease(m);
    CFRelease(sub);
    CFRelease(parts);
    CFRelease(joined);
    CFRelease(f);
    CFRelease(m2);
    CFRelease(many);
    CFRelease(k);   /* constant strings ignore releases */
    show("still there", k);
    return 0;
}
