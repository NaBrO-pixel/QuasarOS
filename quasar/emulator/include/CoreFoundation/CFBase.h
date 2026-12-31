/* Quasar SDK: CoreFoundation base types (docs/FRAMEWORKS.md).
 * Written for Quasar from Apple's public API documentation; declares only
 * what Quasar implements. */
#ifndef QUASAR_CFBASE_H
#define QUASAR_CFBASE_H

#include <stddef.h>   /* NULL, size_t (the compiler's own header) */
#include <stdbool.h>  /* true, false, as Apple's CFBase.h gives them (the compiler's own header) */

#ifdef __cplusplus
#define CF_EXTERN_C_BEGIN extern "C" {
#define CF_EXTERN_C_END }
#else
#define CF_EXTERN_C_BEGIN
#define CF_EXTERN_C_END
#endif

CF_EXTERN_C_BEGIN

typedef unsigned char Boolean;
typedef unsigned char UInt8;
typedef signed char SInt8;
typedef unsigned short UInt16;
typedef signed short SInt16;
typedef unsigned int UInt32;
typedef signed int SInt32;
typedef unsigned long long UInt64;
typedef signed long long SInt64;
typedef UInt16 UniChar;

typedef signed long CFIndex;
typedef unsigned long CFTypeID;
typedef unsigned long CFOptionFlags;
typedef unsigned long CFHashCode;

typedef const void *CFTypeRef;
typedef const struct __CFString *CFStringRef;
typedef struct __CFString *CFMutableStringRef;
typedef const struct __CFAllocator *CFAllocatorRef;
typedef const struct __CFNull *CFNullRef;

typedef struct {
    CFIndex location;
    CFIndex length;
} CFRange;

static inline CFRange CFRangeMake(CFIndex location, CFIndex length) {
    CFRange r = {location, length};
    return r;
}

typedef CFIndex CFComparisonResult;
enum {
    kCFCompareLessThan = -1,
    kCFCompareEqualTo = 0,
    kCFCompareGreaterThan = 1
};

enum { kCFNotFound = -1 };

typedef CFComparisonResult (*CFComparatorFunction)(const void *val1, const void *val2, void *context);

/* Apple documents the variable but not its values: Quasar's is 1212.0
 * (docs/REAL_APPLICATIONS.md RD-8), so a test for a later release takes
 * its older-system path. */
extern double kCFCoreFoundationVersionNumber;

/* Allocators: every allocator Quasar accepts uses malloc. */
extern const CFAllocatorRef kCFAllocatorDefault;
extern const CFAllocatorRef kCFAllocatorSystemDefault;
extern const CFAllocatorRef kCFAllocatorMalloc;
extern const CFAllocatorRef kCFAllocatorNull;

CFTypeID CFAllocatorGetTypeID(void);
CFAllocatorRef CFAllocatorGetDefault(void);
void *CFAllocatorAllocate(CFAllocatorRef allocator, CFIndex size, CFOptionFlags hint);
void *CFAllocatorReallocate(CFAllocatorRef allocator, void *ptr, CFIndex newsize, CFOptionFlags hint);
void CFAllocatorDeallocate(CFAllocatorRef allocator, void *ptr);

CFTypeRef CFRetain(CFTypeRef cf);
void CFRelease(CFTypeRef cf);
CFIndex CFGetRetainCount(CFTypeRef cf);
CFTypeID CFGetTypeID(CFTypeRef cf);
Boolean CFEqual(CFTypeRef cf1, CFTypeRef cf2);
CFHashCode CFHash(CFTypeRef cf);
CFStringRef CFCopyDescription(CFTypeRef cf);
CFStringRef CFCopyTypeIDDescription(CFTypeID type_id);
CFAllocatorRef CFGetAllocator(CFTypeRef cf);
void CFShow(CFTypeRef obj);

extern const CFNullRef kCFNull;
CFTypeID CFNullGetTypeID(void);

CF_EXTERN_C_END

#endif
