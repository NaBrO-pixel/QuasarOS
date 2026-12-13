/* Quasar SDK: the Darwin x86_64 integer types the libSystem headers use
 * (LP64: long and pointers are 64 bits, off_t is always 64 bits).
 * Written for Quasar; not an Apple header. */
#ifndef QUASAR__TYPES_H
#define QUASAR__TYPES_H

#include <stddef.h>   /* size_t, NULL (the compiler's own header) */

typedef long ssize_t;
typedef long long off_t;
typedef int pid_t;
typedef unsigned int uid_t;
typedef unsigned int gid_t;
typedef unsigned short mode_t;
typedef unsigned int useconds_t;
typedef long time_t;

#ifdef __cplusplus
#define QUASAR_BEGIN extern "C" {
#define QUASAR_END }
#else
#define QUASAR_BEGIN
#define QUASAR_END
#endif

#endif
