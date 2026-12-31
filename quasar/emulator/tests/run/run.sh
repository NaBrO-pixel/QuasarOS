#!/bin/sh
# Program tests for `quasar run`: run.sh QUASAR WORKDIR.
#
# Builds small x86_64 Mach-O programs from C with clang and LLVM's ld64.lld,
# with no Apple SDK, header or binary: the programs declare the C functions
# they call themselves, and they link against a stand-in library whose
# install name is /usr/lib/libSystem.B.dylib (its bodies are never run:
# Quasar binds those imports to its own libSystem subset). Each program is
# built with LC_DYLD_INFO opcodes and with chained fixups, then run under
# quasar, and its output and exit status are checked. Negative cases check
# that what is outside the supported subset (docs/LOADING.md) is refused
# with a reason and the documented exit status. The runtime's programs
# (docs/RUNTIME.md) are in programs/; darwin.h declares the Darwin
# interfaces they use, written from the public documentation.
#
# Needs clang, ld64.lld and llvm-lipo (LLVM 18 names are tried first) on an
# x86_64 host. Without them the script prints SKIP and exits 0.
set -u
Q=$1
W=$2
PROGRAMS=$(cd "$(dirname "$0")" && pwd)/programs
pass=0
fail=0

tool() {
    for n in "$1-18" "$1"; do
        if command -v "$n" >/dev/null 2>&1; then echo "$n"; return 0; fi
    done
    return 1
}
CLANG=$(tool clang) && LD=$(tool ld64.lld) && LIPO=$(tool llvm-lipo) || {
    echo "SKIP: run tests need clang, ld64.lld and llvm-lipo"
    exit 0
}
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: run tests need an x86_64 host"
    exit 0
fi

case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# expect NAME STATUS FILE -- COMMAND...: runs COMMAND; its exit status must be
# STATUS and its stdout and stderr together must equal FILE's content
# (lines starting with "~" in FILE are fixed strings that must appear instead).
expect() {
    name=$1 want=$2 file=$3
    shift 4
    "$@" >out.txt 2>&1
    got=$?
    if [ "$got" -ne "$want" ]; then
        bad "$name: status $got, want $want"
        sed 's/^/  | /' out.txt | head -8
        return
    fi
    if grep -q '^~' "$file"; then
        miss=0
        while IFS= read -r line; do
            case $line in "~"*) grep -qF -- "${line#\~}" out.txt || { miss=1; echo "  missing: ${line#\~}"; } ;; esac
        done <"$file"
        if [ $miss -eq 0 ]; then ok; else bad "$name: output"; sed 's/^/  | /' out.txt | head -8; fi
    elif cmp -s "$file" out.txt; then
        ok
    else
        bad "$name: output differs"
        diff "$file" out.txt | head -10
    fi
}

build() {
    "$@" >build.log 2>&1 || { echo "FAIL: fixture build: $*"; cat build.log; exit 1; }
}
CC="$CLANG -target x86_64-apple-macos11 -O1 -fno-builtin -c"
LINK="$LD -arch x86_64 -platform_version macos 11.0 11.0"

# ---- the stand-in libSystem (link-time only) ------------------------------------

cat > sys.c <<'EOF'
/* Names only: Quasar binds these imports to its own libSystem subset. */
#define F(n) void n(void) {}
#define A(n, s) void n(void) __asm__(s); void n(void) {}
F(printf) F(fprintf) F(snprintf) F(puts) F(putchar) F(strlen) F(strcmp)
F(strtol) F(malloc) F(free) F(memcpy) F(memset) F(qsort) F(getenv) F(exit)
F(atexit) F(__error) F(__stack_chk_fail) F(write) F(abort) F(frobnicate)
F(_tlv_bootstrap)
/* the runtime's programs */
F(strerror) F(perror) F(strerror_r) F(_exit) F(getpid) F(getppid)
F(open) F(close) F(read) F(pread) F(lseek) F(fcntl) F(unlink) F(mkdir) F(rmdir)
F(rename) F(access) F(pipe) F(fork) F(waitpid) F(closedir)
A(stat64_, "_stat$INODE64") A(fstat64_, "_fstat$INODE64") A(lstat64_, "_lstat$INODE64")
A(opendir64_, "_opendir$INODE64") A(readdir64_, "_readdir$INODE64")
F(uname) F(sysctl) F(sysctlbyname) F(_NSGetArgc) F(_NSGetArgv) F(_NSGetEnviron)
F(_NSGetExecutablePath) F(getprogname) F(issetugid) F(clock_gettime) F(clock_gettime_nsec_np)
F(mach_absolute_time) F(mach_timebase_info)
F(pthread_create) F(pthread_join) F(pthread_exit) F(pthread_attr_init) F(pthread_attr_setdetachstate)
F(pthread_attr_getdetachstate) F(pthread_attr_setstacksize) F(pthread_mutex_lock) F(pthread_mutex_trylock)
F(pthread_mutex_unlock) F(pthread_mutex_init) F(pthread_mutex_destroy) F(pthread_mutexattr_init)
F(pthread_mutexattr_settype) F(pthread_cond_wait) F(pthread_cond_signal) F(pthread_rwlock_rdlock)
F(pthread_rwlock_trywrlock) F(pthread_rwlock_unlock) F(pthread_once) F(pthread_key_create)
F(pthread_setspecific) F(pthread_getspecific) F(pthread_self) F(pthread_equal) F(pthread_threadid_np)
F(pthread_main_np)
F(signal) F(sigaction) F(raise) F(kill) F(sigemptyset) F(sigaddset) F(sigismember) F(sigprocmask)
F(sigpending) F(pause) F(mmap) F(munmap)
/* REAL_APPLICATIONS.md R3 */
F(asprintf) F(vasprintf) F(mkstemp) F(mkdtemp) F(getopt_long) F(_dyld_register_func_for_add_image)
F(hash_create) F(hash_search)
char *optarg; int optind, opterr, optopt;
char _DefaultRuneLocale[4096];
void *__stdoutp, *__stderrp;
long __stack_chk_guard;
void stub_binder(void) __asm__("dyld_stub_binder");
void stub_binder(void) {}
EOF
build $CC sys.c -o sys.o
build $LINK -dylib -install_name /usr/lib/libSystem.B.dylib -current_version 1311.0 sys.o -o libSystem.dylib

# both NAME SOURCE.o [LINK ARGS]: links NAME (LC_DYLD_INFO) and NAME-chained.
both() {
    n=$1
    shift
    build $LINK "$@" libSystem.dylib -o "$n"
    build $LINK -fixup_chains "$@" libSystem.dylib -o "$n-chained"
}

# ---- programs -------------------------------------------------------------------

cat > hello.c <<'EOF'
int printf(const char *, ...);
int puts(const char *);
int main(void) {
    puts("hello from a Mach-O program");
    printf("%s %d %x %.2f\n", "printf works:", 42, 0xbeef, 2.5);
    return 0;
}
EOF
build $CC hello.c -o hello.o
both hello hello.o
build $LINK -no_pie hello.o libSystem.dylib -o hello-nopie
build "$CLANG" -target arm64-apple-macos11 -c hello.c -o hello-arm64.o
build "$CLANG" -target arm64-apple-macos11 -c sys.c -o sys-arm64.o
build "$LD" -arch arm64 -platform_version macos 11.0 11.0 -dylib -install_name /usr/lib/libSystem.B.dylib sys-arm64.o -o libSystem-arm64.dylib
build "$LD" -arch arm64 -platform_version macos 11.0 11.0 hello-arm64.o libSystem-arm64.dylib -o hello-arm64
build "$LIPO" -create hello hello-arm64 -output hello-fat
printf 'hello from a Mach-O program\nprintf works: 42 beef 2.50\n' >hello.want

cat > args.c <<'EOF'
int printf(const char *, ...);
char *getenv(const char *);
int main(int argc, char **argv, char **envp, char **apple) {
    printf("argc %d\n", argc);
    for (int i = 1; i < argc; i++) printf("argv[%d] %s\n", i, argv[i]);
    int n = 0;
    while (envp[n]) n++;
    printf("environment %s\n", n > 0 ? "passed" : "empty");
    printf("QUASAR_FIXTURE=%s\n", getenv("QUASAR_FIXTURE"));
    printf("apple[0] %s\n", apple[0]);
    return argc;
}
EOF
build $CC args.c -o args.o
both args args.o
printf 'argc 4\nargv[1] one\nargv[2] two words\nargv[3] --flag\nenvironment passed\nQUASAR_FIXTURE=yes\napple[0] executable_path=./args\n' >args.want
sed 's|executable_path=./args|executable_path=./args-chained|' args.want >args-chained.want

cat > libc.c <<'EOF'
int printf(const char *, ...);
int fprintf(void *, const char *, ...);
int snprintf(char *, unsigned long, const char *, ...);
unsigned long strlen(const char *);
int strcmp(const char *, const char *);
long strtol(const char *, char **, int);
void *malloc(unsigned long);
void free(void *);
void *memcpy(void *, const void *, unsigned long);
void qsort(void *, unsigned long, unsigned long, int (*)(const void *, const void *));
int *__error(void);
long write(int, const void *, unsigned long);
int atexit(void (*)(void));
void exit(int);
extern void *__stdoutp, *__stderrp;

static int cmp(const void *a, const void *b) { return *(const int *)a - *(const int *)b; }
static void bye(void) { printf("atexit handler ran\n"); }
int main(void) {
    char *p = malloc(64);
    snprintf(p, 64, "%s-%d", "joined", 7);
    printf("%s (%lu bytes)\n", p, strlen(p));
    char copy[16];
    memcpy(copy, p, 7);
    copy[6] = 0;
    printf("strcmp %d\n", strcmp(copy, "joined"));
    free(p);
    int v[5] = {5, 3, 9, 1, 4};
    qsort(v, 5, sizeof v[0], cmp);   /* glibc calls back into guest code */
    printf("sorted %d %d %d %d %d\n", v[0], v[1], v[2], v[3], v[4]);
    *__error() = 0;
    long big = strtol("99999999999999999999", 0, 10);
    printf("strtol overflow: errno %d, max %d\n", *__error(), big == 0x7fffffffffffffffL);
    fprintf(__stdoutp, "fprintf to stdout\n");
    fprintf(__stderrp, "fprintf to stderr\n");
    write(1, "", 0);
    atexit(bye);
    exit(5);
}
EOF
build $CC libc.c -o libc.o
both libc libc.o
cat > libc.want <<'EOF'
~joined-7 (8 bytes)
~strcmp 0
~sorted 1 3 4 5 9
~strtol overflow: errno 34, max 1
~fprintf to stdout
~fprintf to stderr
~atexit handler ran
EOF

cat > guard.c <<'EOF'
int printf(const char *, ...);
static int fill(char *b, int n) { for (int i = 0; i < n; i++) b[i] = (char)i; return b[n - 1]; }
int safe(void) { char b[64]; return fill(b, 64); }
int smash(int n) { char b[8]; return fill(b, n); }
int main(int argc, char **argv) {
    printf("guarded call %d\n", safe());
    if (argc > 1) printf("smashed %d\n", smash(64));
    return 0;
}
EOF
build "$CLANG" -target x86_64-apple-macos11 -O0 -fstack-protector-all -c guard.c -o guard.o
both guard guard.o
printf 'guarded call 63\n' >guard.want
# (abort does not flush stdio, so only the message from glibc is certain)
printf '~stack smashing detected\n' >guard-smash.want

# A dylib found through @rpath, with an initializer and exported code and
# data, and a program with its own initializer that uses them.
mkdir -p lib
cat > fix.c <<'EOF'
int printf(const char *, ...);
int fix_value = 7;
int fix_ready;
int fix_add(int a, int b) { return a + b + fix_ready; }
__attribute__((constructor)) static void fix_init(void) { fix_ready = 100; printf("libfix initializer\n"); }
EOF
cat > uselib.c <<'EOF'
int printf(const char *, ...);
extern int fix_value, fix_ready;
int fix_add(int, int);
static int seen = -1;
__attribute__((constructor)) static void main_init(int argc) { seen = fix_ready; printf("program initializer (argc %d)\n", argc); }
int main(void) {
    printf("initializer saw %d; fix_add(2, 3) = %d; fix_value = %d\n", seen, fix_add(2, 3), fix_value);
    return 0;
}
EOF
build $CC fix.c -o fix.o
build $LINK -dylib -install_name @rpath/libfix.dylib fix.o libSystem.dylib -o lib/libfix.dylib
build $CC uselib.c -o uselib.o
both uselib uselib.o -rpath @executable_path/lib lib/libfix.dylib
printf 'libfix initializer\nprogram initializer (argc 1)\ninitializer saw 100; fix_add(2, 3) = 105; fix_value = 7\n' >uselib.want

# A weak dependency: used when present, skipped (symbols 0) when missing.
cat > opt.c <<'EOF'
int opt_fn(void) { return 11; }
EOF
cat > useopt.c <<'EOF'
int printf(const char *, ...);
extern int opt_fn(void) __attribute__((weak_import));
int main(void) {
    if (opt_fn) printf("optional library: %d\n", opt_fn()); else printf("optional library missing\n");
    return 0;
}
EOF
mkdir -p weak
build $CC opt.c -o opt.o
build $LINK -dylib -install_name @executable_path/libopt.dylib opt.o -o weak/libopt.dylib
build $CC useopt.c -o useopt.o
build $LINK -weak_library weak/libopt.dylib useopt.o libSystem.dylib -o weak/useopt
build $LINK -fixup_chains -weak_library weak/libopt.dylib useopt.o libSystem.dylib -o weak/useopt-chained
mkdir -p weak-missing
cp weak/useopt weak/useopt-chained weak-missing/

# A raw Darwin system call (getpid, BSD class): trapped, fails with ENOSYS.
cat > crash.c <<'EOF'
int puts(const char *);
int main(void) { puts("about to crash"); *(volatile int *)16 = 1; return 0; }
EOF
build $CC crash.c -o crash.o
both crash crash.o
printf '~about to crash\n~the program crashed in main: SIGSEGV\n~data address 0x10,\n' >crash.want
printf '~./crash address 0x1000\n~_main+0x\n' >>crash.want
sed 's|./crash address|./crash-chained address|' crash.want >crash-chained.want

# The runtime (programs/*.c).
cp "$PROGRAMS"/darwin.h .
for n in files errors sysinfo threads signals syscalls thread-crash; do
    build $CC -I. "$PROGRAMS/$n.c" -o "$n.o"
    both "$n" "$n.o"
done
cat > files.want <<'EOF'
open: ok
append flag kept: 1
F_GETPATH ends with f.txt: 1
exclusive create: -1 errno 17
size by lseek: 12
pread: world
fstat: size 12, regular 1, links 1
lock: 0
child saw the lock: 7
stat dir: 1
readdir: a b c (types right: 3)
renamed: -1 0
rmdir: 0
missing: -1 errno 2
lstat missing: -1 errno 2
empty pipe: -1 errno 35 (EAGAIN is 35)
EOF
# perror writes to stderr at once; stdout is a file, written at exit.
cat > errors.want <<'EOF'
perror: Operation not supported
35: Resource temporarily unavailable
11: Resource deadlock avoided
88: Malformed Mach-o file
0: Undefined error: 0
999: Unknown error: 999
strerror_r small: 34
strerror_r: 0 No such file or directory
strerror_r unknown: 22
errno kept: 45
EOF
for v in "" -chained; do
    cat > "sysinfo$v.want" <<EOF
uname: Darwin 20.6.0 x86_64, nodename set
kern.ostype: Darwin (7 bytes)
kern.osproductversion needs 5 bytes
hw.ncpu: 0, positive 1
hw.memsize over 64 MiB: 1
hw.pagesize by MIB: 0 4096
too small: -1 errno 12
unknown: -1 errno 2
set: -1 errno 1
_NSGetArgc 2, argv[1] arg1, environ set
executable ./sysinfo$v, small buffer -1 (needs $((10 + ${#v})))
progname sysinfo$v, issetugid 0
timebase 1/1, monotonic 1
CLOCK_MONOTONIC: 0, CLOCK_UPTIME_RAW ns positive 1
bad clock: -1 errno 22
EOF
done
cat > threads.want <<'EOF'
counter 80000, results 100, once 1, destructors 10
pthread_exit value 42
condition 7
detachstate 1, thread TSD at %gs 1
recursive: 0 0 0 0
errorcheck relock: 11 (EDEADLK is 11)
trylock busy: 16
init recursive: 0 0 0
uninitialised: 22
rwlock: 0 16 0
main 1, self equal 1, threadid 1
EOF
# Quasar's log flushes standard output before it writes a warning.
cat > signals.want <<'EOF'
SIGUSR1 handled: 1
SIGUSR2 by kill: 1
old handler is ours: 1
blocked, pending: 1, handled: 1
unblocked, handled: 2
child exit status 3, SIGCHLD 1
child killed by signal 31
quasar: warn: SA_SIGINFO handlers are not supported yet (signal 30)
SA_SIGINFO: -1 errno 45
quasar: warn: a handler for signal 11 is not supported: Quasar uses this signal itself
SIGSEGV handler: -1 errno 45
bad signal: -1 errno 22
SIG_IGN: 1
ignored: 2
EOF
cat > syscalls.want <<'EOF'
raw write
getpid: same 1, carry 0
write: 10, carry 0
open missing: 2, carry 1
unknown: 78, carry 1
task_self: 0x103
getentropy: 0, carry 0, bytes 1
getentropy too much: 5, carry 1
raw mmap: carry 0, xy
raw munmap: 0
mmap: z, munmap 0
mmap bad flags: 1 errno 22
EOF
printf '~the program crashed in a thread: SIGSEGV\n~_boom+0x\n~data address 0x18,\n~starting a thread\n' >thread-crash.want
printf "~needs /usr/lib/libSystem.B.dylib: Quasar's libSystem subset\n~_pthread_create  libSystem (Quasar runtime)\n~_puts  libSystem (glibc)\n~Result: everything needed is available\n" >deps.want
printf '~_frobnicate  MISSING\n~Result: cannot run: 1 symbol is missing\n' >deps-unres.want
printf '~needs @executable_path/libopt.dylib (weak): \n~_opt_fn  \n~Result: everything needed is available\n' >deps-weak.want

# Outside the subset.
cat > tls.c <<'EOF'
__thread int counter;
int main(void) { return ++counter; }
EOF
build $CC tls.c -o tls.o
both tls tls.o
cat > unres.c <<'EOF'
int frobnicate(void);
int main(void) { return frobnicate(); }
EOF
build $CC unres.c -o unres.o
both unres unres.o
cat > cxx.c <<'EOF'
void cxx_thing(void) {}
EOF
build $CC cxx.c -o cxx.o
build $LINK -dylib -install_name /usr/lib/libc++.1.dylib cxx.o -o libcxx-stub.dylib
cat > usecxx.c <<'EOF'
void cxx_thing(void);
int main(void) { cxx_thing(); return 0; }
EOF
build $CC usecxx.c -o usecxx.o
both usecxx usecxx.o libcxx-stub.dylib
mkdir -p nolib
cp uselib nolib/
cp libSystem.dylib not-a-program.dylib
# A damaged chained-fixups header: an import count far beyond the data.
cp hello-chained damaged
off=$("$Q" inspect hello-chained | sed -n 's/.*LC_DYLD_CHAINED_FIXUPS.*data 0x\([0-9a-f]*\),.*/\1/p')
printf '\377\377\377\000' | dd of=damaged bs=1 seek=$((0x$off + 16)) conv=notrunc 2>/dev/null

# ---- run ------------------------------------------------------------------------

for v in "" -chained; do
    expect "hello$v" 0 hello.want -- "$Q" run "./hello$v"
    QUASAR_FIXTURE=yes expect "args$v" 4 "args$v.want" -- "$Q" run "./args$v" one "two words" --flag
    expect "libc$v" 5 libc.want -- "$Q" run "./libc$v"
    expect "guard$v" 0 guard.want -- "$Q" run "./guard$v"
    expect "uselib$v" 0 uselib.want -- "$Q" run "./uselib$v"
    expect "crash$v" 139 "crash$v.want" -- "$Q" run "./crash$v"
    rm -rf f.txt d
    expect "files$v" 0 files.want -- "$Q" run "./files$v"
    expect "errors$v" 0 errors.want -- "$Q" run "./errors$v"
    expect "sysinfo$v" 0 "sysinfo$v.want" -- "$Q" run "./sysinfo$v" arg1
    # The configured macOS version (FOUNDATION.md FD-9): "12.3.1" and its NUL.
    sed 's/osproductversion needs 5/osproductversion needs 7/' "sysinfo$v.want" >"sysinfo$v-ver.want"
    expect "sysinfo$v macos.version" 0 "sysinfo$v-ver.want" -- env QUASAR_MACOS_VERSION=12.3.1 "$Q" run "./sysinfo$v" arg1
    expect "threads$v" 0 threads.want -- "$Q" run "./threads$v"
    expect "signals$v" 0 signals.want -- "$Q" run "./signals$v"
    expect "syscalls$v" 0 syscalls.want -- "$Q" run "./syscalls$v"
    expect "thread-crash$v" 139 thread-crash.want -- "$Q" run "./thread-crash$v"
    expect "deps$v" 0 deps.want -- "$Q" deps "./thread-crash$v"
    expect "deps-unres$v" 5 deps-unres.want -- "$Q" deps "./unres$v"
done
expect hello-nopie 0 hello.want -- "$Q" run ./hello-nopie
expect hello-fat 0 hello.want -- "$Q" run ./hello-fat
printf '~loaded ./hello-nopie at 0x100000000-\n~slide 0x0)\n' >nopie.want
expect hello-nopie-address 0 nopie.want -- "$Q" -vv run ./hello-nopie
printf 'optional library: 11\n' >weak.want
expect weak-present 0 weak.want -- "$Q" run weak/useopt
expect weak-present-chained 0 weak.want -- "$Q" run weak/useopt-chained
printf 'optional library missing\n' >weak-missing.want
expect weak-missing 0 weak-missing.want -- "$Q" run weak-missing/useopt
expect weak-missing-chained 0 weak-missing.want -- "$Q" run weak-missing/useopt-chained
expect deps-weak 0 deps-weak.want -- "$Q" deps weak/useopt
printf '~depends on @rpath/libfix.dylib, which was not found\n' >deps-nolib.want
expect deps-missing-dylib 5 deps-nolib.want -- "$Q" deps nolib/uselib
printf '~deps needs a program\n' >deps-noarg.want
expect deps-no-path 2 deps-noarg.want -- "$Q" deps
printf '~has no x86_64 code (arm64)\n' >deps-arm64.want
expect deps-arm64 5 deps-arm64.want -- "$Q" deps ./hello-arm64

# deps --survey (docs/REAL_APPLICATIONS.md R1): nothing loaded, every
# problem of the closure listed, dylibs accepted as the first image.
mkdir -p armlib/lib
cp uselib armlib/
cp libSystem-arm64.dylib armlib/lib/libfix.dylib
printf '~(executable, LC_MAIN)\n~needs /usr/lib/libSystem.B.dylib: Quasar'"'"'s libSystem subset\n~  imports not provided:\n    none\n~Result: 1 image; everything needed is available\n' >survey-hello.want
expect survey-hello 0 survey-hello.want -- "$Q" deps --survey ./hello
expect survey-hello-chained 0 survey-hello.want -- "$Q" deps --survey ./hello-chained
printf '~(executable, LC_MAIN)\n~lib/libfix.dylib (dynamic library)\n~Result: 2 images; everything needed is available\n' >survey-uselib.want
expect survey-uselib 0 survey-uselib.want -- "$Q" deps --survey ./uselib
printf '~not-a-program.dylib (dynamic library)\n~Result: 1 image; everything needed is available\n' >survey-dylib.want
expect survey-dylib 0 survey-dylib.want -- "$Q" deps --survey ./not-a-program.dylib
printf '~    MISSING _frobnicate (/usr/lib/libSystem.B.dylib)\n~ imports, 1 missing\n~Result: cannot run: 1 image, 0 refusals, 0 libraries not available, 1 symbol missing\n' >survey-unres.want
expect survey-unres 5 survey-unres.want -- "$Q" deps --survey ./unres
expect survey-unres-chained 5 survey-unres.want -- "$Q" deps --survey ./unres-chained
printf '~  refused: thread-local variables\n~    MISSING __tlv_bootstrap (/usr/lib/libSystem.B.dylib)\n~Result: cannot run: 1 image, 1 refusal, 0 libraries not available, 1 symbol missing\n' >survey-tls.want
expect survey-tls 5 survey-tls.want -- "$Q" deps --survey ./tls
printf '~  needs /usr/lib/libc++.1.dylib: NOT PROVIDED by Quasar\n~    MISSING _cxx_thing (/usr/lib/libc++.1.dylib)\n~Result: cannot run: 1 image, 0 refusals, 1 library not available, 1 symbol missing\n' >survey-cxx.want
expect survey-cxx 5 survey-cxx.want -- "$Q" deps --survey ./usecxx
printf '~  needs @rpath/libfix.dylib: NOT FOUND\n~    MISSING _fix_add (@rpath/libfix.dylib)\n~Result: cannot run: 1 image, 0 refusals, 1 library not available, 3 symbols missing\n' >survey-nolib.want
expect survey-nolib 5 survey-nolib.want -- "$Q" deps --survey nolib/uselib
printf '~  needs @rpath/libfix.dylib: CANNOT BE LOADED\n~Result: cannot run: 1 image, 0 refusals, 1 library not available, 3 symbols missing\n' >survey-armlib.want
expect survey-armlib 5 survey-armlib.want -- "$Q" deps --survey armlib/uselib
printf '~  needs @executable_path/libopt.dylib (weak): not available (its symbols resolve to 0)\n~    missing (weak, bound to 0) _opt_fn (@executable_path/libopt.dylib)\n~Result: 1 image; everything needed is available\n' >survey-weak.want
expect survey-weak-missing 0 survey-weak.want -- "$Q" deps --survey weak-missing/useopt
expect survey-arm64 5 deps-arm64.want -- "$Q" deps --survey ./hello-arm64
# QUASAR_MISSING=trap (REAL_APPLICATIONS.md RD-3): a missing function
# bound lazily is trapped when called, and only then; chained fixups and
# other values of the variable are refused.
cat > maybe.c <<'EOF2'
int printf(const char *, ...);
int frobnicate(void);
int main(int argc, char **argv) { if (argc > 1) return frobnicate(); printf("frobnicate not called\n"); return 0; }
EOF2
build $CC maybe.c -o maybe.o
both maybe maybe.o
printf '~QUASAR_MISSING=trap: 1 missing function is bound to traps; this run does not count as compatible\n~frobnicate not called\n' >trap-uncalled.want
expect trap-uncalled 0 trap-uncalled.want -- env QUASAR_MISSING=trap "$Q" run ./maybe
printf '~quasar: _frobnicate (imported by ./maybe), which Quasar does not provide, was called (QUASAR_MISSING=trap)\n' >trap-called.want
expect trap-called 5 trap-called.want -- env QUASAR_MISSING=trap "$Q" run ./maybe now
printf '~1 symbol is not available: _frobnicate\n' >trap-off.want
expect trap-off 5 trap-off.want -- "$Q" run ./maybe now
expect trap-chained 5 trap-off.want -- env QUASAR_MISSING=trap "$Q" run ./maybe-chained now
printf '~QUASAR_MISSING is '"'"'yes'"'"'; the only value is '"'"'trap'"'"'\n' >trap-bad.want
expect trap-bad-value 2 trap-bad.want -- env QUASAR_MISSING=yes "$Q" run ./hello
expect trap-empty 0 hello.want -- env QUASAR_MISSING= "$Q" run ./hello
printf '~imports at offset\n' >survey-damaged.want
expect survey-damaged 7 survey-damaged.want -- "$Q" deps --survey ./damaged
# A thread-local variable exported by a library: provided in a form the
# loader refuses (UNSUPPORTED). A section named like Swift metadata: a
# refusal with nothing else missing still means the program cannot run.
cat > tlvlib.c <<'EOF2'
__thread int tlv_counter = 3;
EOF2
cat > usetlv.c <<'EOF2'
extern __thread int tlv_counter;
int main(void) { return tlv_counter; }
EOF2
cat > swiftsec.c <<'EOF2'
__attribute__((section("__TEXT,__swift5_types"), used)) static const int swift_types[2] = {1, 2};
int main(void) { return 0; }
EOF2
mkdir -p tlv
build $CC tlvlib.c -o tlvlib.o
build $LINK -dylib -install_name @executable_path/libtlv.dylib tlvlib.o libSystem.dylib -o tlv/libtlv.dylib
build $CC usetlv.c -o usetlv.o
build $LINK usetlv.o tlv/libtlv.dylib libSystem.dylib -o tlv/usetlv
build $CC swiftsec.c -o swiftsec.o
build $LINK swiftsec.o libSystem.dylib -o swiftsec
printf '~    UNSUPPORTED _tlv_counter (@executable_path/libtlv.dylib: a re-export, resolver or thread-local export)\n~libtlv.dylib (dynamic library)\n~  refused: thread-local variables\n~Result: cannot run: 2 images, 1 refusal, 0 libraries not available,\n' >survey-tlvlib.want
expect survey-tlvlib 5 survey-tlvlib.want -- "$Q" deps --survey tlv/usetlv
printf '~  refused: Swift metadata\n~  imports not provided:\n    none\n~Result: cannot run: 1 image, 1 refusal, 0 libraries not available, 0 symbols missing\n' >survey-swift.want
expect survey-swift 5 survey-swift.want -- "$Q" deps --survey ./swiftsec
# glibc's __stack_chk_fail aborts the process (SIGABRT, status 134 from sh).
expect guard-smash 134 guard-smash.want -- sh -c "exec '$Q' run ./guard x 2>&1"

printf '~has no x86_64 code (arm64)\n' >arm64.want
expect arm64 5 arm64.want -- "$Q" run ./hello-arm64
printf '~uses thread-local variables\n' >tls.want
expect tls 5 tls.want -- "$Q" run ./tls
expect tls-chained 5 tls.want -- "$Q" run ./tls-chained
printf '~1 symbol is not available: _frobnicate\n' >unres.want
expect unres 5 unres.want -- "$Q" run ./unres
expect unres-chained 5 unres.want -- "$Q" run ./unres-chained
printf '~depends on /usr/lib/libc++.1.dylib, which Quasar does not provide\n' >cxx.want
expect usecxx 5 cxx.want -- "$Q" run ./usecxx
expect usecxx-chained 5 cxx.want -- "$Q" run ./usecxx-chained
printf '~depends on @rpath/libfix.dylib, which was not found\n' >nolib.want
expect missing-dylib 5 nolib.want -- "$Q" run nolib/uselib
printf '~(dynamic library), not an executable\n' >dylib.want
expect run-a-dylib 5 dylib.want -- "$Q" run ./not-a-program.dylib
printf '~imports at offset\n' >damaged.want
expect damaged-chains 7 damaged.want -- "$Q" run ./damaged
printf '~no such file\n' >nofile.want
expect no-file 2 nofile.want -- "$Q" run ./does-not-exist
printf '~run needs a program\n' >noarg.want
expect no-program 2 noarg.want -- "$Q" run

# Fixed-address relaunch (docs/ARCHITECTURE.md): when the commpage address
# is taken while the layout is randomized, quasar runs itself again with
# ADDR_NO_RANDOMIZE, keeping the arguments; when randomization is already
# off it refuses instead of looping. The hook simulates the collision.
{ printf 'quasar: the commpage address is in use; running again with address randomization off\n'; cat args.want; } >relaunch.want
expect relaunch 4 relaunch.want -- env QUASAR_FIXTURE=yes QUASAR_TEST_FIXED_TAKEN=random "$Q" run ./args one "two words" --flag
printf '~commpage address is in use; running again\n~is already in use, and address randomization is already off\n' >relaunch-refused.want
expect relaunch-refused 5 relaunch-refused.want -- env QUASAR_TEST_FIXED_TAKEN=always "$Q" run ./hello
printf '~commpage address is in use; running again\n~libSystem\n' >relaunch-deps.want
expect relaunch-deps 0 relaunch-deps.want -- env QUASAR_TEST_FIXED_TAKEN=random "$Q" deps ./hello
if command -v setarch >/dev/null 2>&1 && setarch "$(uname -m)" -R true 2>/dev/null; then
    expect relaunch-not-needed 0 hello.want -- env QUASAR_TEST_FIXED_TAKEN=random setarch "$(uname -m)" -R "$Q" run ./hello
else
    echo "SKIP: relaunch-not-needed needs setarch -R"
fi

# ---- REAL_APPLICATIONS.md R3: libSystem functions real binaries import ----------
cat > r3.c <<'EOF2'
#include <stdarg.h>
int printf(const char *, ...);
int puts(const char *);
int strcmp(const char *, const char *);
unsigned long strlen(const char *);
int asprintf(char **, const char *, ...);
int vasprintf(char **, const char *, va_list);
void free(void *);
int mkstemp(char *);
char *mkdtemp(char *);
long write(int, const void *, unsigned long);
long read(int, void *, unsigned long);
long lseek(int, long, int);
int close(int);
int unlink(const char *);
int rmdir(const char *);
struct option { const char *name; int has_arg; int *flag; int val; };
int getopt_long(int, char *const *, const char *, const struct option *, int *);
extern char *optarg;
extern int optind, opterr, optopt;
void _dyld_register_func_for_add_image(void (*)(const void *, long));
void *hash_create(int);
extern char _DefaultRuneLocale[];

static int seen, magic_ok, slide_ok, second;
static void on_image(const void *mh, long slide) {
    seen++;
    if (*(const unsigned *)mh == 0xfeedfacf) magic_ok++;
    if ((unsigned long)mh - (unsigned long)slide == 0x100000000UL) slide_ok++;
}
static void on_image2(const void *mh, long slide) { (void)mh; (void)slide; second++; }

static int fmt(char **out, const char *f, ...) {
    va_list ap;
    va_start(ap, f);
    int n = vasprintf(out, f, ap);
    va_end(ap);
    return n;
}

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    if (!strcmp(argv[1], "opts")) {
        static int verbose;
        static const struct option longs[] = {
            {"name", 1, 0, 'n'}, {"all", 0, 0, 'a'}, {"verbose", 0, &verbose, 7}, {"level", 2, 0, 'l'}, {0, 0, 0, 0}};
        int ch, index = -1;
        opterr = 0;
        optind = 2;
        while ((ch = getopt_long(argc, argv, "an:l::", longs, &index)) != -1) {
            if (ch == 0) printf("flag set: verbose=%d (index %d)\n", verbose, index);
            else if (ch == '?') printf("unknown option (optopt %d)\n", optopt);
            else if (ch == ':') printf("missing argument\n");
            else printf("option %c%s%s\n", ch, optarg ? " " : "", optarg ? optarg : "");
        }
        printf("optind %d:", optind);
        for (int i = optind; i < argc; i++) printf(" [%s]", argv[i]);
        printf("\n");
        return 0;
    }
    if (!strcmp(argv[1], "asprintf")) {
        char *s = 0, *t = 0;
        int n = asprintf(&s, "%s-%d-%x", "abc", 42, 255);
        int m = fmt(&t, "%5.2f|%c", 3.14159, 'z');
        printf("%d [%s] %d [%s]\n", n, s, m, t);
        free(s);
        free(t);
        return 0;
    }
    if (!strcmp(argv[1], "mkstemp")) {
        char path[] = "/tmp/quasar-r3-XXXXXX";
        int fd = mkstemp(path);
        if (fd < 0) { puts("mkstemp failed"); return 1; }
        int replaced = strcmp(path + 15, "XXXXXX") != 0 && strlen(path) == 21;
        char buf[8] = {0};
        long w = write(fd, "data", 4);
        lseek(fd, 0, 0);
        long r = read(fd, buf, 4);
        close(fd);
        unlink(path);
        char dir[] = "/tmp/quasar-r3d-XXXXXX";
        char *d = mkdtemp(dir);
        int dok = d == dir && rmdir(dir) == 0;
        char bad[] = "/tmp/no-xs";
        int refused = mkstemp(bad) < 0;
        printf("mkstemp: replaced %d, wrote %ld, read %ld [%s]; mkdtemp %d; no Xs refused %d\n", replaced, w, r, buf, dok, refused);
        return 0;
    }
    if (!strcmp(argv[1], "images")) {
        _dyld_register_func_for_add_image(on_image);
        printf("images %d, Mach headers %d, slides %d\n", seen, magic_ok, slide_ok);
        _dyld_register_func_for_add_image(on_image2);
        _dyld_register_func_for_add_image(0);
        printf("second function called %d time(s); first still %d\n", second, seen);
        return 0;
    }
    if (!strcmp(argv[1], "hash")) return hash_create(0) != 0;
    if (!strcmp(argv[1], "rune")) return _DefaultRuneLocale[0x3c + 4 * '7'];
    return 2;
}
EOF2
build $CC r3.c -o r3.o
both r3 r3.o
printf 'option a\noption n x\noption n foo\nflag set: verbose=7 (index 2)\noption l\noption l 3\nunknown option (optopt 122)\noptind 11: [file1] [file2] [--all]\n' >r3-opts.want
expect r3-getopt-long 0 r3-opts.want -- "$Q" run ./r3 opts -a -n x file1 --name=foo --verbose --level -l3 -z -- file2 --all
expect r3-getopt-long-chained 0 r3-opts.want -- "$Q" run ./r3-chained opts -a -n x file1 --name=foo --verbose --level -l3 -z -- file2 --all
printf 'option n foo\nunknown option (optopt 0)\noptind 5:\n' >r3-opts3.want
expect r3-getopt-long-unknown 0 r3-opts3.want -- "$Q" run ./r3 opts --name foo --bogus
printf '9 [abc-42-ff] 7 [ 3.14|z]\n' >r3-asprintf.want
expect r3-asprintf 0 r3-asprintf.want -- "$Q" run ./r3 asprintf
printf 'mkstemp: replaced 1, wrote 4, read 4 [data]; mkdtemp 1; no Xs refused 1\n' >r3-mkstemp.want
expect r3-mkstemp 0 r3-mkstemp.want -- "$Q" run ./r3 mkstemp
printf 'images 1, Mach headers 1, slides 1\nsecond function called 1 time(s); first still 1\n' >r3-images.want
expect r3-images 0 r3-images.want -- "$Q" run ./r3 images
expect r3-images-chained 0 r3-images.want -- "$Q" run ./r3-chained images
# With a library of the guest's own: both images, the library first.
cat > r3lib.c <<'EOF2'
extern const char __dso_handle;
const void *r3_lib_header(void) { return &__dso_handle; }
EOF2
cat > r3order.c <<'EOF2'
int printf(const char *, ...);
extern const char __dso_handle;
const void *r3_lib_header(void);
void _dyld_register_func_for_add_image(void (*)(const void *, long));
static const void *got[4];
static int n;
static long slides[4];
static void on_image(const void *mh, long slide) { if (n < 4) { got[n] = mh; slides[n] = slide; } n++; }
int main(void) {
    _dyld_register_func_for_add_image(on_image);
    /* The library's __TEXT starts at 0, so its slide is its header's address. */
    printf("%d images: library first %d, program second %d, library slide %d\n", n, got[0] == r3_lib_header(),
           got[1] == (const void *)&__dso_handle, slides[0] == (long)got[0] && slides[0] != 0);
    return 0;
}
EOF2
mkdir -p r3dir
build $CC r3lib.c -o r3lib.o
build $LINK -dylib -install_name @executable_path/libr3.dylib r3lib.o -o r3dir/libr3.dylib
build $CC r3order.c -o r3order.o
build $LINK r3order.o r3dir/libr3.dylib libSystem.dylib -o r3dir/r3order
printf '2 images: library first 1, program second 1, library slide 1\n' >r3-order.want
expect r3-images-order 0 r3-order.want -- "$Q" run ./r3dir/r3order
printf '~quasar: hash_create was called; Apple documents no behaviour for it, so Quasar does not provide it\n' >r3-hash.want
expect r3-hash-refused 5 r3-hash.want -- "$Q" run ./r3 hash
printf '~__DefaultRuneLocale was read or written; Apple documents no behaviour for it, so Quasar does not provide it\n' >r3-rune.want
expect r3-rune-refused 5 r3-rune.want -- "$Q" run ./r3 rune
expect r3-rune-refused-chained 5 r3-rune.want -- "$Q" run ./r3-chained rune
printf '~_hash_create  libSystem (Quasar: refused when used (docs/REAL_APPLICATIONS.md RD-7))\n~__DefaultRuneLocale  libSystem (Quasar: refused when used\n~__dyld_register_func_for_add_image  libSystem (Quasar: dyld'"'"'s image notification)\n~_getopt_long  libSystem (glibc)\n~_optarg  libSystem (glibc)\n' >r3-deps.want
expect r3-deps 0 r3-deps.want -- "$Q" deps ./r3

echo "run tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
