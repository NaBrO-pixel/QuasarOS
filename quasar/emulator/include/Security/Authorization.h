/* Quasar SDK: Authorization Services, the subset Quasar implements
   (libraries/security.nc, docs/REAL_APPLICATIONS.md RD-9). Quasar has no
   Security Server: it makes authorization references but grants no right,
   so asking for any right fails. Success is errAuthorizationSuccess (0);
   every failure is -1, because Apple names the other result codes without
   documenting their values. Apple documents the flags' meanings but not
   their values either: none are declared, Quasar does not use the flags,
   and 0 may be passed. Pass NULL for the environment. */
#ifndef QUASAR_SECURITY_AUTHORIZATION_H
#define QUASAR_SECURITY_AUTHORIZATION_H

#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef SInt32 OSStatus;
typedef UInt32 AuthorizationFlags;
typedef const struct AuthorizationOpaqueRef *AuthorizationRef;

typedef struct {
    const char *name;
    size_t valueLength;
    void *value;
    UInt32 flags;
} AuthorizationItem;

typedef struct {
    UInt32 count;
    AuthorizationItem *items;
} AuthorizationItemSet;

typedef AuthorizationItemSet AuthorizationRights;
typedef AuthorizationItemSet AuthorizationEnvironment;

#define errAuthorizationSuccess 0

/* Makes a reference in *authorization (when not NULL). Asking for rights
   (a set with items) fails: Quasar grants none. */
OSStatus AuthorizationCreate(const AuthorizationRights *rights, const AuthorizationEnvironment *environment,
                             AuthorizationFlags flags, AuthorizationRef *authorization);
/* Succeeds only for an empty set; *authorizedRights is set to NULL. */
OSStatus AuthorizationCopyRights(AuthorizationRef authorization, const AuthorizationRights *rights,
                                 const AuthorizationEnvironment *environment, AuthorizationFlags flags,
                                 AuthorizationRights **authorizedRights);
/* Frees a reference; -1 for one that is not a reference or already freed. */
OSStatus AuthorizationFree(AuthorizationRef authorization, AuthorizationFlags flags);

#ifdef __cplusplus
}
#endif

#endif
