/* Quasar SDK: Foundation's basic types (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSOBJCRUNTIME_H
#define QUASAR_NSOBJCRUNTIME_H

#ifdef __OBJC__
#include <objc/NSObject.h>
#endif

typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef NSInteger NSComparisonResult;
enum { NSOrderedAscending = -1L, NSOrderedSame = 0, NSOrderedDescending = 1 };
#define NSNotFound ((NSInteger)0x7fffffffffffffffL)

/* MIN, MAX and ABS, each argument evaluated once (GNU statement
 * expressions, which clang supports). */
#if !defined(MIN)
#define MIN(A, B) ({ __typeof__(A) __a = (A); __typeof__(B) __b = (B); __a < __b ? __a : __b; })
#endif
#if !defined(MAX)
#define MAX(A, B) ({ __typeof__(A) __a = (A); __typeof__(B) __b = (B); __a < __b ? __b : __a; })
#endif
#if !defined(ABS)
#define ABS(A) ({ __typeof__(A) __a = (A); __a < 0 ? -__a : __a; })
#endif

/* Enumerations with a fixed underlying type, as the SDK's macros declare
 * them (clang supports the fixed type in C and Objective-C). */
#ifndef NS_ENUM
#define NS_ENUM(_type, _name) enum _name : _type _name; enum _name : _type
#define NS_OPTIONS(_type, _name) enum _name : _type _name; enum _name : _type
#define NS_CLOSED_ENUM(_type, _name) NS_ENUM(_type, _name)
#endif

typedef struct _NSRange {
    NSUInteger location;
    NSUInteger length;
} NSRange;
typedef NSRange *NSRangePointer;

static inline NSRange NSMakeRange(NSUInteger loc, NSUInteger len) {
    NSRange r = {loc, len};
    return r;
}
static inline NSUInteger NSMaxRange(NSRange range) { return range.location + range.length; }
static inline unsigned char NSLocationInRange(NSUInteger loc, NSRange range) {
    return loc - range.location < range.length;
}
static inline unsigned char NSEqualRanges(NSRange a, NSRange b) {
    return a.location == b.location && a.length == b.length;
}

#ifdef __OBJC__
typedef NSComparisonResult (^NSComparator)(id obj1, id obj2);
#endif

#endif
