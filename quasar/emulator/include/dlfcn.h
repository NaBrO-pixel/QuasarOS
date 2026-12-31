/* Quasar SDK: dlsym from Quasar's libSystem subset (docs/LOADING.md).
 * Written for Quasar from dlsym(3). Quasar has no dlopen: RTLD_DEFAULT is
 * the only handle it serves, and dlsym searches the program's images and
 * what Quasar serves, never the host's symbols. */
#ifndef QUASAR_DLFCN_H
#define QUASAR_DLFCN_H

#include <quasar/_types.h>

QUASAR_BEGIN

#define RTLD_DEFAULT ((void *)-2)

void *dlsym(void *handle, const char *symbol);

QUASAR_END

#endif
