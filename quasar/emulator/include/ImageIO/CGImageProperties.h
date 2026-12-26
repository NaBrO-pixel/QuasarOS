/* Quasar SDK: the image property keys Quasar reports (docs/FRAMEWORKS.md §6a). */
#ifndef QUASAR_CGIMAGEPROPERTIES_H
#define QUASAR_CGIMAGEPROPERTIES_H

#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFString.h>

CF_EXTERN_C_BEGIN

extern const CFStringRef kCGImagePropertyPixelWidth;
extern const CFStringRef kCGImagePropertyPixelHeight;
extern const CFStringRef kCGImagePropertyHasAlpha;

CF_EXTERN_C_END

#endif
