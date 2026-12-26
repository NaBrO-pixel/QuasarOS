/* Quasar SDK: image destinations, PNG and JPEG (docs/FRAMEWORKS.md §6a).
 * A destination takes one image; JPEG is written without alpha. */
#ifndef QUASAR_CGIMAGEDESTINATION_H
#define QUASAR_CGIMAGEDESTINATION_H

#include <stddef.h>
#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFArray.h>
#include <CoreFoundation/CFData.h>
#include <CoreFoundation/CFDictionary.h>
#include <CoreFoundation/CFURL.h>
#include <CoreGraphics/CGImage.h>

CF_EXTERN_C_BEGIN

typedef struct CGImageDestination *CGImageDestinationRef;

/* A CFNumber from 0 to 1 (default 0.9) in AddImage's properties. */
extern const CFStringRef kCGImageDestinationLossyCompressionQuality;

CFTypeID CGImageDestinationGetTypeID(void);
CFArrayRef CGImageDestinationCopyTypeIdentifiers(void);
/* type: "public.png" or "public.jpeg"; others give NULL with a warning. */
CGImageDestinationRef CGImageDestinationCreateWithURL(CFURLRef url, CFStringRef type, size_t count, CFDictionaryRef options);
CGImageDestinationRef CGImageDestinationCreateWithData(CFMutableDataRef data, CFStringRef type, size_t count,
                                                       CFDictionaryRef options);
void CGImageDestinationAddImage(CGImageDestinationRef idst, CGImageRef image, CFDictionaryRef properties);
bool CGImageDestinationFinalize(CGImageDestinationRef idst);

CF_EXTERN_C_END

#endif
