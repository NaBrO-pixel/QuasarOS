/* Quasar SDK: AppKit's C functions (docs/FRAMEWORKS.md §7). AppKit's
 * classes need the Objective-C runtime, which Quasar does not have yet. */
#ifndef QUASAR_APPKIT_H
#define QUASAR_APPKIT_H

#include <Foundation/Foundation.h>

CF_EXTERN_C_BEGIN

/* Beeps the terminal (standard error) when it is one; no sound output yet. */
void NSBeep(void);

CF_EXTERN_C_END

#endif
