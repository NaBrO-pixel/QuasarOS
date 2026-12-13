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
# with a reason and the documented exit status.
#
# Needs clang, ld64.lld and llvm-lipo (LLVM 18 names are tried first) on an
# x86_64 host. Without them the script prints SKIP and exits 0.
set -u
Q=$1
W=$2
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
F(printf) F(fprintf) F(snprintf) F(puts) F(putchar) F(strlen) F(strcmp)
F(strtol) F(malloc) F(free) F(memcpy) F(memset) F(qsort) F(getenv) F(exit)
F(atexit) F(__error) F(__stack_chk_fail) F(write) F(abort) F(frobnicate)
F(_tlv_bootstrap)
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
cat > sysc.c <<'EOF'
int printf(const char *, ...);
int main(void) {
    long r; unsigned char cf;
    __asm__ volatile("syscall; setc %1" : "=a"(r), "=r"(cf) : "a"(0x2000014L) : "rcx", "r11", "memory");
    printf("darwin getpid: %ld, carry %d\n", r, cf);
    return 0;
}
EOF
build $CC sysc.c -o sysc.o
both sysc sysc.o
printf 'darwin getpid: 78, carry 1\n' >sysc.want

cat > crash.c <<'EOF'
int puts(const char *);
int main(void) { puts("about to crash"); *(volatile int *)16 = 1; return 0; }
EOF
build $CC crash.c -o crash.o
both crash crash.o
printf '~about to crash\n~the program crashed in main: SIGSEGV\n~data address 0x10,\n' >crash.want
printf '~./crash address 0x1000\n' >>crash.want
sed 's|./crash address|./crash-chained address|' crash.want >crash-chained.want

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
    expect "sysc$v" 0 sysc.want -- "$Q" run "./sysc$v"
    expect "crash$v" 139 "crash$v.want" -- "$Q" run "./crash$v"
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

echo "run tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
