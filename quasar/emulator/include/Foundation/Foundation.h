/* Quasar SDK: Foundation's C functions (docs/FRAMEWORKS.md §5).
 *
 * Foundation is an Objective-C framework and Quasar has no Objective-C
 * runtime yet. These are the plain C functions Quasar implements, declared
 * for C: where Foundation's own declarations use NSString * and NSArray *,
 * these use the toll-free bridged CFStringRef and CFArrayRef, which are
 * the same objects at run time. Objects the functions return are not
 * owned by the caller (do not release them). */
#ifndef QUASAR_FOUNDATION_H
#define QUASAR_FOUNDATION_H

#include <CoreFoundation/CoreFoundation.h>

CF_EXTERN_C_BEGIN

typedef long NSInteger;
typedef unsigned long NSUInteger;

typedef struct _NSRange {
    NSUInteger location;
    NSUInteger length;
} NSRange;

static inline NSRange NSMakeRange(NSUInteger loc, NSUInteger len) {
    NSRange r = {loc, len};
    return r;
}
static inline NSUInteger NSMaxRange(NSRange range) { return range.location + range.length; }
static inline Boolean NSLocationInRange(NSUInteger loc, NSRange range) {
    return loc - range.location < range.length;
}
static inline Boolean NSEqualRanges(NSRange a, NSRange b) {
    return a.location == b.location && a.length == b.length;
}
NSRange NSUnionRange(NSRange range1, NSRange range2);
NSRange NSIntersectionRange(NSRange range1, NSRange range2);

/* "date time program[pid:tid] message" on standard error. */
void NSLog(CFStringRef format, ...);
void NSLogv(CFStringRef format, __builtin_va_list args);

CFStringRef NSHomeDirectory(void);
CFStringRef NSTemporaryDirectory(void);
CFStringRef NSUserName(void);
CFStringRef NSFullUserName(void);

typedef NSUInteger NSSearchPathDirectory;
enum {
    NSApplicationDirectory = 1,
    NSDeveloperDirectory = 4,
    NSLibraryDirectory = 5,
    NSDocumentDirectory = 9,
    NSDesktopDirectory = 12,
    NSCachesDirectory = 13,
    NSApplicationSupportDirectory = 14,
    NSDownloadsDirectory = 15,
    NSMoviesDirectory = 17,
    NSMusicDirectory = 18,
    NSPicturesDirectory = 19
};
typedef NSUInteger NSSearchPathDomainMask;
enum {
    NSUserDomainMask = 1,
    NSLocalDomainMask = 2,
    NSNetworkDomainMask = 4,
    NSSystemDomainMask = 8,
    NSAllDomainsMask = 0x0ffff
};
/* macOS locations (~/Documents, /Library/...), not translated to Linux ones. */
CFArrayRef NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory directory, NSSearchPathDomainMask domainMask,
                                               Boolean expandTilde);

NSUInteger NSPageSize(void);
NSUInteger NSLogPageSize(void);
NSUInteger NSRoundUpToMultipleOfPageSize(NSUInteger bytes);
NSUInteger NSRoundDownToMultipleOfPageSize(NSUInteger bytes);
unsigned long long NSRealMemoryAvailable(void);

CF_EXTERN_C_END

#endif
