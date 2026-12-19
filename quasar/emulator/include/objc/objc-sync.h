/* Quasar SDK: the functions @synchronized compiles to (docs/OBJC_RUNTIME.md
 * §7, milestone O3). Written for Quasar from Apple's public documentation;
 * not an Apple header. Link with -lobjc. */
#ifndef QUASAR_OBJC_OBJC_SYNC_H
#define QUASAR_OBJC_OBJC_SYNC_H

#include <objc/objc.h>

QUASAR_BEGIN

enum {
    OBJC_SYNC_SUCCESS = 0,
    OBJC_SYNC_NOT_OWNING_THREAD_ERROR = -1
};
/* Takes the recursive lock that belongs to obj (nil: does nothing). */
int objc_sync_enter(id obj);
/* Releases it; OBJC_SYNC_NOT_OWNING_THREAD_ERROR when this thread does not
 * hold it. */
int objc_sync_exit(id obj);

QUASAR_END

#endif
