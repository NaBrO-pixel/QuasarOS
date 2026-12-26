/* Quasar SDK: data providers (docs/FRAMEWORKS.md §6). A provider made
 * from a URL or a file name reads the whole file when it is made. */
#ifndef QUASAR_CGDATAPROVIDER_H
#define QUASAR_CGDATAPROVIDER_H

#include <stddef.h>
#include <CoreFoundation/CFBase.h>
#include <CoreFoundation/CFData.h>
#include <CoreFoundation/CFURL.h>

CF_EXTERN_C_BEGIN

typedef struct CGDataProvider *CGDataProviderRef;
typedef void (*CGDataProviderReleaseDataCallback)(void *info, const void *data, size_t size);

CFTypeID CGDataProviderGetTypeID(void);
/* The bytes stay the caller's; releaseData (may be NULL) is called when
 * the provider is freed. */
CGDataProviderRef CGDataProviderCreateWithData(void *info, const void *data, size_t size,
                                               CGDataProviderReleaseDataCallback releaseData);
CGDataProviderRef CGDataProviderCreateWithCFData(CFDataRef data);
CGDataProviderRef CGDataProviderCreateWithURL(CFURLRef url);
CGDataProviderRef CGDataProviderCreateWithFilename(const char *filename);
CFDataRef CGDataProviderCopyData(CGDataProviderRef provider);
CGDataProviderRef CGDataProviderRetain(CGDataProviderRef provider);
void CGDataProviderRelease(CGDataProviderRef provider);

CF_EXTERN_C_END

#endif
