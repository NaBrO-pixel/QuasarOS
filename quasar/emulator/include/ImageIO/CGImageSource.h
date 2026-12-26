/* Quasar SDK: image sources, PNG and JPEG (docs/FRAMEWORKS.md §6a). */
#ifndef QUASAR_CGIMAGESOURCE_H
#define QUASAR_CGIMAGESOURCE_H

#include <stddef.h>
#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFArray.h>
#include <CoreFoundation/CFData.h>
#include <CoreFoundation/CFDictionary.h>
#include <CoreFoundation/CFURL.h>
#include <CoreGraphics/CGImage.h>

CF_EXTERN_C_BEGIN

typedef struct CGImageSource *CGImageSourceRef;

typedef SInt32 CGImageSourceStatus;
enum {
    kCGImageStatusUnexpectedEOF = -5,
    kCGImageStatusInvalidData = -4,
    kCGImageStatusUnknownType = -3,
    kCGImageStatusReadingHeader = -2,
    kCGImageStatusIncomplete = -1,
    kCGImageStatusComplete = 0
};

CFTypeID CGImageSourceGetTypeID(void);
/* "public.png" and "public.jpeg". */
CFArrayRef CGImageSourceCopyTypeIdentifiers(void);
/* The bytes are copied; options are ignored. NULL for an unreadable URL. */
CGImageSourceRef CGImageSourceCreateWithData(CFDataRef data, CFDictionaryRef options);
CGImageSourceRef CGImageSourceCreateWithURL(CFURLRef url, CFDictionaryRef options);
CGImageSourceRef CGImageSourceCreateWithDataProvider(CGDataProviderRef provider, CFDictionaryRef options);
/* NULL when the data is neither PNG nor JPEG. */
CFStringRef CGImageSourceGetType(CGImageSourceRef isrc);
size_t CGImageSourceGetCount(CGImageSourceRef isrc);
/* kCGImageStatusInvalidData once decoding failed. */
CGImageSourceStatus CGImageSourceGetStatus(CGImageSourceRef isrc);
CGImageSourceStatus CGImageSourceGetStatusAtIndex(CGImageSourceRef isrc, size_t index);
/* NULL for damaged data. */
CGImageRef CGImageSourceCreateImageAtIndex(CGImageSourceRef isrc, size_t index, CFDictionaryRef options);
/* kCGImagePropertyPixelWidth, PixelHeight and HasAlpha. */
CFDictionaryRef CGImageSourceCopyPropertiesAtIndex(CGImageSourceRef isrc, size_t index, CFDictionaryRef options);

CF_EXTERN_C_END

#endif
