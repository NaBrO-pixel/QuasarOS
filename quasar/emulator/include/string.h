/* Quasar SDK: the string part of Quasar's libSystem subset. Written for
 * Quasar from the C standard and POSIX; declares only what Quasar
 * provides. strerror_r is the XSI form (it returns an int), as on
 * Darwin. */
#ifndef QUASAR_STRING_H
#define QUASAR_STRING_H

#include <quasar/_types.h>

QUASAR_BEGIN

size_t strlen(const char *s);
size_t strnlen(const char *s, size_t max);
int strcmp(const char *a, const char *b);
int strncmp(const char *a, const char *b, size_t n);
char *strcpy(char *dst, const char *src);
char *strncpy(char *dst, const char *src, size_t n);
char *strcat(char *dst, const char *src);
char *strncat(char *dst, const char *src, size_t n);
char *strchr(const char *s, int c);
char *strrchr(const char *s, int c);
char *strstr(const char *s, const char *find);
char *strdup(const char *s);
void *memcpy(void *dst, const void *src, size_t n);
void *memmove(void *dst, const void *src, size_t n);
void *memset(void *p, int c, size_t n);
int memcmp(const void *a, const void *b, size_t n);
void *memchr(const void *p, int c, size_t n);
void bzero(void *p, size_t n);
void memset_pattern4(void *b, const void *pattern4, size_t len);
void memset_pattern8(void *b, const void *pattern8, size_t len);
void memset_pattern16(void *b, const void *pattern16, size_t len);
char *strerror(int error);
int strerror_r(int error, char *buf, size_t n);

QUASAR_END

#endif
