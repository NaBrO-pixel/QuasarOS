/* Quasar SDK: CFBag (docs/FRAMEWORKS.md §3, docs/FOUNDATION.md F1).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_CFBAG_H
#define QUASAR_CFBAG_H

#include <CoreFoundation/CFBase.h>

CF_EXTERN_C_BEGIN

typedef const void *(*CFBagRetainCallBack)(CFAllocatorRef allocator, const void *value);
typedef void (*CFBagReleaseCallBack)(CFAllocatorRef allocator, const void *value);
typedef CFStringRef (*CFBagCopyDescriptionCallBack)(const void *value);
typedef Boolean (*CFBagEqualCallBack)(const void *value1, const void *value2);
typedef CFHashCode (*CFBagHashCallBack)(const void *value);
typedef struct {
    CFIndex version;
    CFBagRetainCallBack retain;
    CFBagReleaseCallBack release;
    CFBagCopyDescriptionCallBack copyDescription;
    CFBagEqualCallBack equal;
    CFBagHashCallBack hash;
} CFBagCallBacks;
typedef void (*CFBagApplierFunction)(const void *value, void *context);

typedef const struct __CFBag *CFBagRef;
typedef struct __CFBag *CFMutableBagRef;

extern const CFBagCallBacks kCFTypeBagCallBacks;
extern const CFBagCallBacks kCFCopyStringBagCallBacks;

CFTypeID CFBagGetTypeID(void);
CFBagRef CFBagCreate(CFAllocatorRef allocator, const void **values, CFIndex numValues, const CFBagCallBacks *callBacks);
CFBagRef CFBagCreateCopy(CFAllocatorRef allocator, CFBagRef theBag);
CFMutableBagRef CFBagCreateMutable(CFAllocatorRef allocator, CFIndex capacity, const CFBagCallBacks *callBacks);
CFMutableBagRef CFBagCreateMutableCopy(CFAllocatorRef allocator, CFIndex capacity, CFBagRef theBag);
CFIndex CFBagGetCount(CFBagRef theBag);
CFIndex CFBagGetCountOfValue(CFBagRef theBag, const void *value);
Boolean CFBagContainsValue(CFBagRef theBag, const void *value);
const void *CFBagGetValue(CFBagRef theBag, const void *value);
Boolean CFBagGetValueIfPresent(CFBagRef theBag, const void *candidate, const void **value);
/* Each distinct value once per occurrence, in insertion order. */
void CFBagGetValues(CFBagRef theBag, const void **values);
void CFBagApplyFunction(CFBagRef theBag, CFBagApplierFunction applier, void *context);
void CFBagAddValue(CFMutableBagRef theBag, const void *value);
void CFBagReplaceValue(CFMutableBagRef theBag, const void *value);
void CFBagSetValue(CFMutableBagRef theBag, const void *value);
void CFBagRemoveValue(CFMutableBagRef theBag, const void *value);
void CFBagRemoveAllValues(CFMutableBagRef theBag);

CF_EXTERN_C_END

#endif
