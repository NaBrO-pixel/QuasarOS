/* CFNumber, CFBoolean, CFData, CFArray, CFDictionary (docs/FRAMEWORKS.md §3). */
#include <CoreFoundation/CoreFoundation.h>

int printf(const char *, ...);

static void show(CFTypeRef o) {
    char buf[512];
    CFStringRef d = CFCopyDescription(o);
    CFStringGetCString(d, buf, sizeof buf, kCFStringEncodingUTF8);
    printf("%s\n", buf);
    CFRelease(d);
}

static CFComparisonResult by_value(const void *a, const void *b, void *ctx) {
    int x, y;
    CFNumberGetValue((CFNumberRef)a, kCFNumberIntType, &x);
    CFNumberGetValue((CFNumberRef)b, kCFNumberIntType, &y);
    ++*(int *)ctx;
    return x < y ? kCFCompareLessThan : (x > y ? kCFCompareGreaterThan : kCFCompareEqualTo);
}

static void sum(const void *value, void *ctx) { *(long *)ctx += (long)value; }

static void count_entries(const void *k, const void *v, void *ctx) { ++*(int *)ctx; }

int main(void) {
    int i42 = 42;
    double d = 2.5;
    long big = 3000000000L;
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &i42);
    CFNumberRef f = CFNumberCreate(NULL, kCFNumberDoubleType, &d);
    CFNumberRef b = CFNumberCreate(NULL, kCFNumberLongType, &big);
    int out = 0;
    double dout = 0;
    printf("int: type %ld float %d\n", (long)CFNumberGetType(n), CFNumberIsFloatType(n));
    printf("double -> int: ok %d value %d\n", CFNumberGetValue(f, kCFNumberIntType, &out), out);
    printf("int -> double: ok %d value %.1f\n", CFNumberGetValue(n, kCFNumberDoubleType, &dout), dout);
    printf("big -> int: ok %d\n", CFNumberGetValue(b, kCFNumberSInt32Type, &out));
    printf("compare: %ld %ld\n", (long)CFNumberCompare(n, f, NULL), (long)CFNumberCompare(f, n, NULL));
    int two = 2;
    double twod = 2.0;
    CFNumberRef t1 = CFNumberCreate(NULL, kCFNumberIntType, &two);
    CFNumberRef t2 = CFNumberCreate(NULL, kCFNumberDoubleType, &twod);
    printf("2 == 2.0: %d, hashes %d\n", CFEqual(t1, t2), CFHash(t1) == CFHash(t2));
    printf("booleans: %d %d %d\n", CFBooleanGetValue(kCFBooleanTrue), CFBooleanGetValue(kCFBooleanFalse),
           CFGetTypeID(kCFBooleanTrue) == CFBooleanGetTypeID());
    show(f);

    const UInt8 bytes[] = {1, 2, 3, 4, 0xab};
    CFDataRef data = CFDataCreate(NULL, bytes, 5);
    show(data);
    CFMutableDataRef md = CFDataCreateMutableCopy(NULL, 0, data);
    CFDataAppendBytes(md, bytes, 2);
    CFDataSetLength(md, 9);
    printf("mutable data: length %ld, last %d, equal %d\n", (long)CFDataGetLength(md), CFDataGetBytePtr(md)[8],
           CFEqual(data, md));

    CFMutableArrayRef a = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    int vals[] = {5, 3, 9, 1, 7};
    for (int i = 0; i < 5; i++) {
        CFNumberRef v = CFNumberCreate(NULL, kCFNumberIntType, &vals[i]);
        CFArrayAppendValue(a, v);
        if (i == 0) printf("retained by the array: %ld\n", (long)CFGetRetainCount(v));
        CFRelease(v);
    }
    int calls = 0;
    CFArraySortValues(a, CFRangeMake(0, CFArrayGetCount(a)), by_value, &calls);
    printf("sorted (comparator called: %d)\n", calls > 0);
    show(a);
    CFArrayInsertValueAtIndex(a, 0, CFSTR("first"));
    CFArrayAppendValue(a, CFSTR("two words"));
    CFArrayRemoveValueAtIndex(a, 1);
    printf("count %ld, index of \"first\" %ld, contains %d\n", (long)CFArrayGetCount(a),
           (long)CFArrayGetFirstIndexOfValue(a, CFRangeMake(0, CFArrayGetCount(a)), CFSTR("first")),
           CFArrayContainsValue(a, CFRangeMake(0, CFArrayGetCount(a)), CFSTR("two words")));
    show(a);

    const void *raw[] = {(void *)1, (void *)20, (void *)300};
    CFArrayRef plain = CFArrayCreate(NULL, raw, 3, NULL);
    long total = 0;
    CFArrayApplyFunction(plain, CFRangeMake(0, 3), sum, &total);
    printf("plain values sum %ld\n", total);

    CFMutableDictionaryRef dict = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                            &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(dict, CFSTR("name"), CFSTR("Quasar"));
    CFDictionarySetValue(dict, CFSTR("answer"), n);
    CFDictionarySetValue(dict, CFSTR("list"), plain);
    CFStringRef key = CFStringCreateWithCString(NULL, "name", kCFStringEncodingUTF8);
    CFStringRef got = CFDictionaryGetValue(dict, key);
    char buf[32];
    CFStringGetCString(got, buf, sizeof buf, kCFStringEncodingUTF8);
    printf("dict: count %ld, name %s, missing is NULL %d\n", (long)CFDictionaryGetCount(dict), buf,
           CFDictionaryGetValue(dict, CFSTR("nope")) == NULL);
    CFDictionaryRemoveValue(dict, CFSTR("list"));
    CFDictionaryAddValue(dict, CFSTR("name"), CFSTR("ignored"));
    CFDictionaryAddValue(dict, CFSTR("flag"), kCFBooleanTrue);
    int entries = 0;
    CFDictionaryApplyFunction(dict, count_entries, &entries);
    printf("after remove/add: %ld entries, applied %d\n", (long)CFDictionaryGetCount(dict), entries);
    for (int i = 0; i < 100; i++) {
        CFStringRef k2 = CFStringCreateWithFormat(NULL, NULL, CFSTR("key%d"), i);
        CFDictionarySetValue(dict, k2, k2);
        CFRelease(k2);
    }
    CFStringRef k50 = CFStringCreateWithCString(NULL, "key50", kCFStringEncodingUTF8);
    printf("after 100 more: %ld entries, key50 found %d\n", (long)CFDictionaryGetCount(dict),
           CFDictionaryContainsKey(dict, k50));
    for (int i = 0; i < 100; i++) {
        CFStringRef k2 = CFStringCreateWithFormat(NULL, NULL, CFSTR("key%d"), i);
        CFDictionaryRemoveValue(dict, k2);
        CFRelease(k2);
    }
    show(dict);
    CFStringRef desc = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@ and %@"), n, kCFBooleanFalse);
    show(desc);

    CFRelease(desc);
    CFRelease(k50);
    CFRelease(key);
    CFRelease(dict);
    CFRelease(plain);
    CFRelease(a);
    CFRelease(md);
    CFRelease(data);
    CFRelease(t1);
    CFRelease(t2);
    CFRelease(n);
    CFRelease(f);
    CFRelease(b);
    printf("released\n");
    return 0;
}
