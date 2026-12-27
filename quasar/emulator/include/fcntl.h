/* Quasar SDK: open and fcntl with Darwin's flag values, which Quasar's
 * runtime translates (docs/RUNTIME.md). Written for Quasar; declares only
 * what Quasar provides. */
#ifndef QUASAR_FCNTL_H
#define QUASAR_FCNTL_H

#include <quasar/_types.h>

QUASAR_BEGIN

#define O_RDONLY 0x0
#define O_WRONLY 0x1
#define O_RDWR 0x2
#define O_NONBLOCK 0x4
#define O_APPEND 0x8
#define O_CREAT 0x200
#define O_TRUNC 0x400
#define O_EXCL 0x800
#define O_NOFOLLOW 0x100
#define O_DIRECTORY 0x100000
#define O_CLOEXEC 0x1000000

/* fcntl commands: the file status flags (O_APPEND, O_NONBLOCK). */
#define F_GETFL 3
#define F_SETFL 4

int open(const char *path, int flags, ...);
int openat(int fd, const char *path, int flags, ...);
int creat(const char *path, mode_t mode);
int fcntl(int fd, int command, ...);

QUASAR_END

#endif
