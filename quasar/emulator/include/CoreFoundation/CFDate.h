/* Quasar SDK: absolute time (docs/FRAMEWORKS.md §3). */
#ifndef QUASAR_CFDATE_H
#define QUASAR_CFDATE_H

#include <CoreFoundation/CFBase.h>

CF_EXTERN_C_BEGIN

typedef double CFTimeInterval;
typedef CFTimeInterval CFAbsoluteTime;   /* seconds since 2001-01-01 00:00:00 UTC */

extern const CFTimeInterval kCFAbsoluteTimeIntervalSince1970;
extern const CFTimeInterval kCFAbsoluteTimeIntervalSince1904;
CFAbsoluteTime CFAbsoluteTimeGetCurrent(void);

CF_EXTERN_C_END

#endif
