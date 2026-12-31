/* Quasar SDK: CoreServices, the subset Quasar implements
   (libraries/coreservices.nc, docs/REAL_APPLICATIONS.md R3): Launch
   Services registration and lookup, and five uniform type identifiers.
   Quasar's Launch Services database is the applications the process
   registered. Failures return -1: Apple names the kLS error codes but does
   not document their values, so they are not declared here. The LSRolesMask
   values are not documented either; Quasar does not apply the mask, and
   any value may be passed. */
#ifndef QUASAR_CORESERVICES_H
#define QUASAR_CORESERVICES_H

#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef SInt32 OSStatus;
typedef UInt32 LSRolesMask;

/* Registers the application bundle at the file URL inURL. 0 (noErr) or -1. */
OSStatus LSRegisterURL(CFURLRef inURL, Boolean inUpdate);
/* The registered applications that can open inURL (+1), or NULL. */
CFArrayRef LSCopyApplicationURLsForURL(CFURLRef inURL, LSRolesMask inRoleMask);

extern const CFStringRef kUTTypeItem;              /* "public.item" */
extern const CFStringRef kUTTypeFolder;            /* "public.folder" */
extern const CFStringRef kUTTypePlainText;         /* "public.plain-text" */
extern const CFStringRef kUTTypeApplicationBundle; /* "com.apple.application-bundle" */
extern const CFStringRef kUTTypeAppleICNS;         /* "com.apple.icns" */

#ifdef __cplusplus
}
#endif

#endif
