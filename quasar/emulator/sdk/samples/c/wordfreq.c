/* Quasar SDK sample: counting words with CFArray, CFDictionary and
 * CFNumber.
 *
 *     quasar-cc -o wordfreq wordfreq.c -framework CoreFoundation
 *     quasar run ./wordfreq "the cat and the hat and the bat"
 */
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>

static CFComparisonResult by_string(const void *a, const void *b, void *context) {
    (void)context;
    return CFStringCompare((CFStringRef)a, (CFStringRef)b, 0);
}

int main(int argc, char **argv) {
    const char *text = argc > 1 ? argv[1] : "the quick brown fox jumps over the lazy dog the end";
    CFStringRef all = CFStringCreateWithCString(NULL, text, kCFStringEncodingUTF8);
    CFArrayRef words = CFStringCreateArrayBySeparatingStrings(NULL, all, CFSTR(" "));

    CFMutableDictionaryRef counts =
        CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    for (CFIndex i = 0; i < CFArrayGetCount(words); i++) {
        CFStringRef w = CFArrayGetValueAtIndex(words, i);
        if (CFStringGetLength(w) == 0) continue;
        int n = 0;
        CFNumberRef old = CFDictionaryGetValue(counts, w);
        if (old) CFNumberGetValue(old, kCFNumberIntType, &n);
        n++;
        CFNumberRef now = CFNumberCreate(NULL, kCFNumberIntType, &n);
        CFDictionarySetValue(counts, w, now);
        CFRelease(now);
    }

    CFIndex distinct = CFDictionaryGetCount(counts);
    const void *keys[64];
    if (distinct > 64) distinct = 64;
    CFDictionaryGetKeysAndValues(counts, keys, NULL);
    CFMutableArrayRef sorted = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < distinct; i++) CFArrayAppendValue(sorted, keys[i]);
    CFArraySortValues(sorted, CFRangeMake(0, distinct), by_string, NULL);

    printf("%ld words, %ld distinct\n", (long)CFArrayGetCount(words), (long)distinct);
    for (CFIndex i = 0; i < distinct; i++) {
        CFStringRef w = CFArrayGetValueAtIndex(sorted, i);
        int n = 0;
        CFNumberGetValue(CFDictionaryGetValue(counts, w), kCFNumberIntType, &n);
        char buf[64];
        CFStringGetCString(w, buf, sizeof buf, kCFStringEncodingUTF8);
        printf("%-8s %d\n", buf, n);
    }

    CFRelease(sorted);
    CFRelease(counts);
    CFRelease(words);
    CFRelease(all);
    return 0;
}
