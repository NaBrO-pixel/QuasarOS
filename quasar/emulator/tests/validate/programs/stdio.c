/* Files and stdio program for the validation suite (docs/VALIDATION.md §4).
 *
 * Built natively for Linux and as a Mach-O program with the Quasar SDK;
 * the outputs must be identical. It exercises the FILE functions (Quasar's
 * shims around glibc's FILE objects), descriptors and the file-system
 * calls the SDK declares, in a scratch directory under the current one. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#ifdef __APPLE__
int mkdir(const char *path, unsigned short mode); /* <sys/stat.h> is not in the SDK yet */
#else
#include <sys/stat.h>
#endif

#define DIR "validate-stdio.tmp"

static const char *errname(int e)
{
    if (e == ENOENT) return "ENOENT";
    if (e == EEXIST) return "EEXIST";
    if (e == EBADF) return "EBADF";
    if (e == ENOTDIR) return "ENOTDIR";
    if (e == EISDIR) return "EISDIR";
    if (e == EINVAL) return "EINVAL";
    return e ? "other" : "0";
}

int main(void)
{
    unlink(DIR "/a.txt");
    unlink(DIR "/b.txt");
    unlink(DIR "/link");
    unlink(DIR "/hard");
    rmdir(DIR);
    printf("mkdir %d\n", mkdir(DIR, 0755));
    errno = 0;
    printf("mkdir again %d %s\n", mkdir(DIR, 0755), errname(errno));

    FILE *f = fopen(DIR "/a.txt", "w");
    printf("fopen w %d\n", f != NULL);
    for (int i = 0; i < 5; i++) fprintf(f, "line %d: %s\n", i, i % 2 ? "odd" : "even");
    fputs("last line without newline", f);
    fputc('!', f);
    printf("ftello %lld\n", (long long)ftello(f));
    printf("fclose %d\n", fclose(f));

    f = fopen(DIR "/a.txt", "r");
    char buf[128];
    int n = 0;
    while (fgets(buf, sizeof buf, f)) n++;
    printf("fgets lines %d last '%s'\n", n, buf);
    fseeko(f, 5, SEEK_SET);
    printf("fgetc %c getc %c\n", fgetc(f), getc(f));
    fseeko(f, -4, SEEK_END);
    size_t r = fread(buf, 1, sizeof buf, f);
    buf[r] = 0;
    printf("fread %zu '%s'\n", r, buf);
    fseeko(f, 0, SEEK_SET);
    char *line = NULL;
    size_t cap = 0;
    long len, total = 0;
    while ((len = (long)getline(&line, &cap, f)) > 0) total += len;
    free(line);
    printf("getline total %ld\n", total);
    fclose(f);

    f = fopen(DIR "/b.txt", "w+");
    double data[4] = {1.5, -2.25, 1e10, 0};
    printf("fwrite %zu\n", fwrite(data, sizeof data[0], 4, f));
    fflush(f);
    fseeko(f, 0, SEEK_SET);
    double back[4] = {0};
    printf("fread %zu %g %g %g\n", fread(back, sizeof back[0], 4, f), back[0], back[1], back[2]);
    fclose(f);
    errno = 0;
    printf("fopen missing %d %s\n", fopen(DIR "/missing/x", "r") != NULL, errname(errno));

    int fd = open(DIR "/a.txt", O_RDWR);
    int fd2 = dup(fd);
    char c4[5] = {0};
    pread(fd2, c4, 4, 0);
    printf("dup pread '%s' lseek %lld\n", c4, (long long)lseek(fd, 0, SEEK_END));
    printf("pwrite %ld\n", (long)pwrite(fd, "LINE", 4, 0));
    printf("ftruncate %d size %lld\n", ftruncate(fd, 10), (long long)lseek(fd, 0, SEEK_END));
    printf("dup2 %d isatty %d fsync %d\n", dup2(fd, 100) == 100, isatty(fd), fsync(fd));
    close(100);
    close(fd2);
    FILE *g = fdopen(fd, "r");
    fseeko(g, 0, SEEK_SET);
    printf("fdopen read '%s'\n", fgets(buf, sizeof buf, g) ? buf : "(none)");
    fclose(g);
    errno = 0;
    printf("closed fd %d %s\n", close(fd), errname(errno));

    printf("symlink %d link %d\n", symlink("a.txt", DIR "/link"), link(DIR "/a.txt", DIR "/hard"));
    ssize_t rl = readlink(DIR "/link", buf, sizeof buf - 1);
    buf[rl > 0 ? rl : 0] = 0;
    printf("readlink %ld '%s'\n", (long)rl, buf);
    printf("access %d %d truncate %d\n", access(DIR "/hard", 0), access(DIR "/nope", 0), truncate(DIR "/hard", 3));
    f = fopen(DIR "/link", "r");
    printf("through link '%s'\n", fgets(buf, sizeof buf, f) ? buf : "(none)");
    fclose(f);

    FILE *t = tmpfile();
    fputs("temporary", t);
    fseeko(t, 0, SEEK_SET);
    printf("tmpfile '%s'\n", fgets(buf, sizeof buf, t) ? buf : "(none)");
    fclose(t);

    errno = 0;
    printf("rmdir non-empty %d\n", rmdir(DIR));
    printf("remove %d %d %d %d\n", remove(DIR "/a.txt"), remove(DIR "/b.txt"), unlink(DIR "/link"), unlink(DIR "/hard"));
    errno = 0;
    printf("remove again %d %s\n", remove(DIR "/a.txt"), errname(errno));
    printf("chdir %d getcwd ends %d\n", chdir(DIR), getcwd(buf, sizeof buf) && strstr(buf, DIR) != NULL);
    chdir("..");
    printf("rmdir %d\n", rmdir(DIR));
    return 0;
}
