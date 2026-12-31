/* Quasar SDK: the stdio part of Quasar's libSystem subset
 * (docs/LOADING.md, docs/RUNTIME.md). Written for Quasar from the C
 * standard, POSIX and Darwin's documented ABI; declares only what Quasar
 * provides. FILE is opaque: Quasar's FILE objects are not Darwin's, so
 * use the functions, never the structure's fields. */
#ifndef QUASAR_STDIO_H
#define QUASAR_STDIO_H

#include <stdarg.h>
#include <quasar/_types.h>

QUASAR_BEGIN

typedef struct __sFILE FILE;

extern FILE *__stdinp;
extern FILE *__stdoutp;
extern FILE *__stderrp;
#define stdin __stdinp
#define stdout __stdoutp
#define stderr __stderrp

#define EOF (-1)
#define SEEK_SET 0
#define SEEK_CUR 1
#define SEEK_END 2

int printf(const char *format, ...) __attribute__((format(printf, 1, 2)));
int fprintf(FILE *stream, const char *format, ...) __attribute__((format(printf, 2, 3)));
int dprintf(int fd, const char *format, ...) __attribute__((format(printf, 2, 3)));
int sprintf(char *s, const char *format, ...) __attribute__((format(printf, 2, 3)));
int snprintf(char *s, size_t n, const char *format, ...) __attribute__((format(printf, 3, 4)));
int vprintf(const char *format, va_list ap);
int vfprintf(FILE *stream, const char *format, va_list ap);
int vsnprintf(char *s, size_t n, const char *format, va_list ap);
int sscanf(const char *s, const char *format, ...);

int puts(const char *s);
int putchar(int c);
int getchar(void);
int fputs(const char *s, FILE *stream);
char *fgets(char *s, int n, FILE *stream);
int fgetc(FILE *stream);
int getc(FILE *stream);
int fputc(int c, FILE *stream);
int putc(int c, FILE *stream);
ssize_t getline(char **line, size_t *cap, FILE *stream);
void perror(const char *s);

FILE *fopen(const char *path, const char *mode);
FILE *fdopen(int fd, const char *mode);
int fileno(FILE *stream);
FILE *freopen(const char *path, const char *mode, FILE *stream);
int fclose(FILE *stream);
int fflush(FILE *stream);
size_t fread(void *p, size_t size, size_t n, FILE *stream);
size_t fwrite(const void *p, size_t size, size_t n, FILE *stream);
int fseeko(FILE *stream, off_t offset, int whence);
off_t ftello(FILE *stream);
int remove(const char *path);
FILE *tmpfile(void);
FILE *popen(const char *command, const char *mode);
int pclose(FILE *stream);

QUASAR_END

#endif
