/* Quasar SDK: CFTimeZone (docs/FOUNDATION.md F2). Written for Quasar from
 * Apple's public documentation; not an Apple header. Zones are the host's
 * tzdata (TZif files under /usr/share/zoneinfo); names are refused unless
 * they are relative zone names. A damaged file gives NULL. */
#ifndef QUASAR_CFTIMEZONE_H
#define QUASAR_CFTIMEZONE_H

#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFArray.h>
#include <CoreFoundation/CFData.h>
#include <CoreFoundation/CFDate.h>
#include <CoreFoundation/CFString.h>

CF_EXTERN_C_BEGIN

typedef const struct __CFTimeZone *CFTimeZoneRef;

CFTypeID CFTimeZoneGetTypeID(void);
CFTimeZoneRef CFTimeZoneCopySystem(void);
void CFTimeZoneResetSystem(void);
CFTimeZoneRef CFTimeZoneCopyDefault(void);
void CFTimeZoneSetDefault(CFTimeZoneRef tz);
CFArrayRef CFTimeZoneCopyKnownNames(void);
CFTimeZoneRef CFTimeZoneCreate(CFAllocatorRef allocator, CFStringRef name, CFDataRef data);
CFTimeZoneRef CFTimeZoneCreateWithTimeIntervalFromGMT(CFAllocatorRef allocator, CFTimeInterval ti);
CFTimeZoneRef CFTimeZoneCreateWithName(CFAllocatorRef allocator, CFStringRef name, Boolean tryAbbrev);
CFStringRef CFTimeZoneGetName(CFTimeZoneRef tz);
CFDataRef CFTimeZoneGetData(CFTimeZoneRef tz);
CFTimeInterval CFTimeZoneGetSecondsFromGMT(CFTimeZoneRef tz, CFAbsoluteTime at);
CFStringRef CFTimeZoneCopyAbbreviation(CFTimeZoneRef tz, CFAbsoluteTime at);
Boolean CFTimeZoneIsDaylightSavingTime(CFTimeZoneRef tz, CFAbsoluteTime at);
CFTimeInterval CFTimeZoneGetDaylightSavingTimeOffset(CFTimeZoneRef tz, CFAbsoluteTime at);
CFAbsoluteTime CFTimeZoneGetNextDaylightSavingTimeTransition(CFTimeZoneRef tz, CFAbsoluteTime at);
extern const CFStringRef kCFTimeZoneSystemTimeZoneDidChangeNotification;

CF_EXTERN_C_END

#endif
