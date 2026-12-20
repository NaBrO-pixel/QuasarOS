/* Quasar SDK: CFCalendar (docs/FOUNDATION.md F2b). Written for Quasar from
 * Apple's public documentation; not an Apple header. Declares only what
 * Quasar implements: the Gregorian and ISO 8601 calendars (Julian before
 * 1582-10-15). CFCalendarComposeAbsoluteTime, CFCalendarDecomposeAbsoluteTime,
 * CFCalendarAddComponents and CFCalendarGetComponentDifference (variadic)
 * are not provided yet; NSCalendar has the same operations. */
#ifndef QUASAR_CFCALENDAR_H
#define QUASAR_CFCALENDAR_H

#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFDate.h>
#include <CoreFoundation/CFString.h>
#include <CoreFoundation/CFTimeZone.h>

CF_EXTERN_C_BEGIN

typedef struct __CFCalendar *CFCalendarRef;

typedef CFOptionFlags CFCalendarUnit;
enum {
    kCFCalendarUnitEra = (1UL << 1),
    kCFCalendarUnitYear = (1UL << 2),
    kCFCalendarUnitMonth = (1UL << 3),
    kCFCalendarUnitDay = (1UL << 4),
    kCFCalendarUnitHour = (1UL << 5),
    kCFCalendarUnitMinute = (1UL << 6),
    kCFCalendarUnitSecond = (1UL << 7),
    kCFCalendarUnitWeekday = (1UL << 9),
    kCFCalendarUnitWeekdayOrdinal = (1UL << 10),
    kCFCalendarUnitQuarter = (1UL << 11),
    kCFCalendarUnitWeekOfMonth = (1UL << 12),
    kCFCalendarUnitWeekOfYear = (1UL << 13),
    kCFCalendarUnitYearForWeekOfYear = (1UL << 14)
};

extern const CFStringRef kCFGregorianCalendar;
extern const CFStringRef kCFISO8601Calendar;

CFTypeID CFCalendarGetTypeID(void);
CFCalendarRef CFCalendarCopyCurrent(void);
/* NULL for identifiers other than kCFGregorianCalendar and kCFISO8601Calendar. */
CFCalendarRef CFCalendarCreateWithIdentifier(CFAllocatorRef allocator, CFStringRef identifier);
CFStringRef CFCalendarGetIdentifier(CFCalendarRef calendar);
CFTimeZoneRef CFCalendarCopyTimeZone(CFCalendarRef calendar);
void CFCalendarSetTimeZone(CFCalendarRef calendar, CFTimeZoneRef tz);
CFIndex CFCalendarGetFirstWeekday(CFCalendarRef calendar);
void CFCalendarSetFirstWeekday(CFCalendarRef calendar, CFIndex wkdy);
CFIndex CFCalendarGetMinimumDaysInFirstWeek(CFCalendarRef calendar);
void CFCalendarSetMinimumDaysInFirstWeek(CFCalendarRef calendar, CFIndex mwd);
/* {kCFNotFound, 0} for unit pairs Quasar does not support. */
CFRange CFCalendarGetRangeOfUnit(CFCalendarRef calendar, CFCalendarUnit smallerUnit, CFCalendarUnit biggerUnit, CFAbsoluteTime at);
CFIndex CFCalendarGetOrdinalityOfUnit(CFCalendarRef calendar, CFCalendarUnit smallerUnit, CFCalendarUnit biggerUnit, CFAbsoluteTime at);

CF_EXTERN_C_END

#endif
