/* A Quasar program test (tests/run/run.sh): see darwin.h. */
#include "darwin.h"
#define O_RDONLY 0
#define O_WRONLY 1
#define O_RDWR 2
#define O_NONBLOCK 0x4
#define O_APPEND 0x8
#define O_CREAT 0x200
#define O_TRUNC 0x400
#define O_EXCL 0x800
#define F_GETFL 3
#define F_SETFL 4
#define F_GETLK 7
#define F_SETLK 8
#define F_GETPATH 50
#define F_RDLCK 1
#define F_UNLCK 2
#define F_WRLCK 3
#define SEEK_SET 0
#define SEEK_END 2
#define S_IFMT 0170000
#define S_IFREG 0100000
#define S_IFDIR 0040000
#define DT_REG 8
#define DT_DIR 4
struct timespec { long tv_sec; long tv_nsec; };
struct stat {                    /* struct stat with 64-bit inodes */
    int st_dev; unsigned short st_mode; unsigned short st_nlink;
    unsigned long long st_ino; unsigned st_uid; unsigned st_gid; int st_rdev;
    struct timespec st_atimespec, st_mtimespec, st_ctimespec, st_birthtimespec;
    off_t st_size; long long st_blocks; int st_blksize; unsigned st_flags; unsigned st_gen;
    int st_lspare; long long st_qspare[2];
};
struct dirent {
    unsigned long long d_ino; unsigned long long d_seekoff; unsigned short d_reclen;
    unsigned short d_namlen; unsigned char d_type; char d_name[1024];
};
struct flock { off_t l_start; off_t l_len; int l_pid; short l_type; short l_whence; };
typedef struct DIR DIR;
int open(const char *, int, ...);
int close(int);
ssize_t read(int, void *, size_t);
ssize_t write(int, const void *, size_t);
ssize_t pread(int, void *, size_t, off_t);
off_t lseek(int, off_t, int);
int fcntl(int, int, ...);
int unlink(const char *);
int mkdir(const char *, unsigned short);
int rmdir(const char *);
int rename(const char *, const char *);
int access(const char *, int);
int pipe(int *);
int fork(void);
int waitpid(int, int *, int);
int getppid(void);
int stat(const char *, struct stat *) __asm__("_stat$INODE64");
int fstat(int, struct stat *) __asm__("_fstat$INODE64");
int lstat(const char *, struct stat *) __asm__("_lstat$INODE64");
DIR *opendir(const char *) __asm__("_opendir$INODE64");
struct dirent *readdir(DIR *) __asm__("_readdir$INODE64");
int closedir(DIR *);
static int cmp(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }
int main(void) {
    int fd = open("f.txt", O_CREAT | O_TRUNC | O_WRONLY | O_APPEND, 0644);
    printf("open: %s\n", fd >= 0 ? "ok" : "failed");
    write(fd, "hello ", 6);
    write(fd, "world\n", 6);
    printf("append flag kept: %d\n", (fcntl(fd, F_GETFL) & O_APPEND) != 0);
    char path[1024];
    printf("F_GETPATH ends with f.txt: %d\n", fcntl(fd, F_GETPATH, path) == 0 && strcmp(path + strlen(path) - 5, "f.txt") == 0);
    close(fd);
    printf("exclusive create: %d errno %d\n", open("f.txt", O_CREAT | O_EXCL | O_WRONLY, 0644), errno);
    fd = open("f.txt", O_RDWR);
    printf("size by lseek: %ld\n", (long)lseek(fd, 0, SEEK_END));
    char buf[16] = {0};
    pread(fd, buf, 5, 6);
    printf("pread: %s\n", buf);
    struct stat st;
    fstat(fd, &st);
    printf("fstat: size %ld, regular %d, links %d\n", (long)st.st_size, (st.st_mode & S_IFMT) == S_IFREG, st.st_nlink);
    struct flock fl = { 0, 0, 0, F_WRLCK, SEEK_SET };
    printf("lock: %d\n", fcntl(fd, F_SETLK, &fl));
    int pid = fork();
    if (pid == 0) {
        struct flock q = { 0, 0, 0, F_WRLCK, SEEK_SET };
        int r = fcntl(fd, F_GETLK, &q);
        _exit(r == 0 && q.l_type == F_WRLCK && q.l_pid == getppid() ? 7 : 1);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    printf("child saw the lock: %d\n", (status >> 8) & 0xff);
    close(fd);
    mkdir("d", 0755);
    close(open("d/b", O_CREAT | O_WRONLY, 0644));
    close(open("d/a", O_CREAT | O_WRONLY, 0644));
    mkdir("d/c", 0755);
    struct stat ds;
    printf("stat dir: %d\n", stat("d", &ds) == 0 && (ds.st_mode & S_IFMT) == S_IFDIR);
    DIR *dir = opendir("d");
    char *names[8]; int n = 0; int types = 0;
    struct dirent *e;
    while ((e = readdir(dir)) != 0 && n < 8) {
        if (e->d_name[0] == '.') continue;
        if (e->d_namlen != strlen(e->d_name)) types = -100;
        if ((e->d_name[0] == 'c' && e->d_type == DT_DIR) || (e->d_name[0] != 'c' && e->d_type == DT_REG)) types++;
        char *s = malloc(8); snprintf(s, 8, "%s", e->d_name); names[n++] = s;
    }
    closedir(dir);
    qsort(names, n, sizeof(char *), cmp);
    printf("readdir:");
    for (int i = 0; i < n; i++) printf(" %s", names[i]);
    printf(" (types right: %d)\n", types);
    rename("d/a", "d/z");
    printf("renamed: %d %d\n", access("d/a", 0), access("d/z", 0));
    unlink("d/z"); unlink("d/b"); rmdir("d/c");
    printf("rmdir: %d\n", rmdir("d"));
    printf("missing: %d errno %d\n", open("nope/x", O_RDONLY), errno);
    struct stat ls;
    printf("lstat missing: %d errno %d\n", lstat("nope", &ls), errno);
    int p[2];
    pipe(p);
    fcntl(p[0], F_SETFL, O_NONBLOCK);
    printf("empty pipe: %ld errno %d (EAGAIN is 35)\n", (long)read(p[0], buf, 1), errno);
    unlink("f.txt");
    return 0;
}
