/* Darwin x86_64 declarations for the fixtures, written from the public
   interface (values and layouts as documented for macOS 11); no SDK. */
typedef unsigned long size_t;
typedef long ssize_t;
typedef long off_t;
int printf(const char *, ...);
int puts(const char *);
int snprintf(char *, size_t, const char *, ...);
int strcmp(const char *, const char *);
size_t strlen(const char *);
void *malloc(size_t);
void free(void *);
void qsort(void *, size_t, size_t, int (*)(const void *, const void *));
int *__error(void);
#define errno (*__error())
char *strerror(int);
void perror(const char *);
int strerror_r(int, char *, size_t);
void exit(int);
void _exit(int);
int getpid(void);
