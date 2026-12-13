/* Quasar SDK: errno, with Darwin's values (docs/RUNTIME.md §2). Written
 * for Quasar from Darwin's documented values; lists the values Quasar's
 * runtime reports by name. Values 1-34 other than 11 are also Linux's. */
#ifndef QUASAR_ERRNO_H
#define QUASAR_ERRNO_H

#include <quasar/_types.h>

QUASAR_BEGIN

extern int *__error(void);
#define errno (*__error())

#define EPERM 1
#define ENOENT 2
#define ESRCH 3
#define EINTR 4
#define EIO 5
#define EBADF 9
#define EDEADLK 11
#define ENOMEM 12
#define EACCES 13
#define EFAULT 14
#define EBUSY 16
#define EEXIST 17
#define ENOTDIR 20
#define EISDIR 21
#define EINVAL 22
#define ERANGE 34
#define EAGAIN 35
#define ENOTSUP 45
#define ENAMETOOLONG 63
#define ENOSYS 78

QUASAR_END

#endif
