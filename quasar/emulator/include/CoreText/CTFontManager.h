/* Quasar SDK: the font families fontconfig knows (docs/FRAMEWORKS.md §6b). */
#ifndef QUASAR_CTFONTMANAGER_H
#define QUASAR_CTFONTMANAGER_H

#include <CoreText/CTFont.h>

CF_EXTERN_C_BEGIN
CFArrayRef CTFontManagerCopyAvailableFontFamilyNames(void);
CF_EXTERN_C_END

#endif
