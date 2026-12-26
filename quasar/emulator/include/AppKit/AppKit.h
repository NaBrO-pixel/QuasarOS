/* Quasar SDK: AppKit, the subset Quasar implements (docs/FRAMEWORKS.md §7,
 * docs/APPKIT.md): so far NSBeep, and (in Objective-C) the text classes
 * and string drawing of A3. */
#ifndef QUASAR_APPKIT_H
#define QUASAR_APPKIT_H

#include <Foundation/Foundation.h>

CF_EXTERN_C_BEGIN

/* Beeps the terminal (standard error) when it is one; no sound output yet. */
void NSBeep(void);

CF_EXTERN_C_END

#ifdef __OBJC__
#include <AppKit/NSFontDescriptor.h>
#include <AppKit/NSFont.h>
#include <AppKit/NSParagraphStyle.h>
#include <AppKit/NSGraphicsContext.h>
#include <AppKit/NSStringDrawing.h>
#endif

#endif
