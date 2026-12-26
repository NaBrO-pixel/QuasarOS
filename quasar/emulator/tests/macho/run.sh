#!/bin/sh
# Mach-O fixture tests: run.sh QUASAR WORKDIR.
#
# Builds real Mach-O files from C with clang and LLVM's ld64.lld (no Apple
# SDK or Apple binary is used: a small stand-in library is linked under the
# install name /usr/lib/libSystem.B.dylib), runs `quasar inspect` on them,
# and compares what it reports with llvm-objdump and llvm-nm. Damaged copies
# check that malformed files are rejected with exit status 7.
#
# Needs clang, ld64.lld, llvm-lipo, llvm-objdump and llvm-nm (LLVM 18 names
# are tried first). Without them the script prints SKIP and exits 0; the
# synthetic tests in tests/unit/test_macho.nc still run.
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
CLANG=$(tool clang) && LD=$(tool ld64.lld) && LIPO=$(tool llvm-lipo) &&
    OBJDUMP=$(tool llvm-objdump) && NM=$(tool llvm-nm) || {
    echo "SKIP: macho fixture tests need clang, ld64.lld, llvm-lipo, llvm-objdump and llvm-nm"
    exit 0
}

rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# expect NAME STATUS PATTERN -- ARGS...: runs quasar inspect; PATTERN is a
# fixed string that must appear on stdout or stderr.
expect() {
    name=$1 want=$2 pattern=$3
    shift 4
    "$Q" inspect "$@" >out.txt 2>err.txt
    got=$?
    if [ "$got" -eq "$want" ] && { [ -z "$pattern" ] || grep -qF -- "$pattern" out.txt err.txt; }; then
        ok
    else
        bad "$name (status $got, want $want; want '$pattern')"
        sed 's/^/  out: /' out.txt | tail -5
        sed 's/^/  err: /' err.txt | head -5
    fi
}

# ---- build the fixtures -------------------------------------------------------

cat > sys.c <<'EOF'
/* Stand-in for the few libSystem symbols the fixtures import. */
int puts(const char *s) { (void)s; return 0; }
void exit(int c) { (void)c; for (;;) {} }
void stub_binder(void) __asm__("dyld_stub_binder");
void stub_binder(void) {}
EOF
cat > hello.c <<'EOF'
int puts(const char *);
int counter = 3;
static int hidden;
int main(void) { hidden++; puts("hi"); return counter + hidden; }
EOF
build() {
    "$@" >build.log 2>&1 || { echo "FAIL: fixture build: $*"; cat build.log; exit 1; }
}
for a in x86_64 arm64; do
    build "$CLANG" -target "$a-apple-macos11" -c sys.c -o "sys-$a.o"
    build "$CLANG" -target "$a-apple-macos11" -c hello.c -o "hello-$a.o"
    build "$LD" -arch "$a" -platform_version macos 11.0 11.0 -dylib \
        -install_name /usr/lib/libSystem.B.dylib -current_version 1311.0 \
        -compatibility_version 1.0 "sys-$a.o" -o "libSystem-$a.dylib"
    build "$LD" -arch "$a" -platform_version macos 11.0 11.0 "hello-$a.o" "libSystem-$a.dylib" -o "hello-$a"
done
build "$LD" -arch x86_64 -platform_version macos 11.0 11.0 -fixup_chains \
    hello-x86_64.o libSystem-x86_64.dylib -o hello-chained
build "$LIPO" -create hello-x86_64 hello-arm64 -output hello-fat
# ld64.lld cannot link i386, so a 32-bit relocatable object stands in.
build "$CLANG" -target i386-apple-macos10.13 -c hello.c -o hello-i386.o

# ---- compare with llvm-objdump and llvm-nm ------------------------------------

# Dependencies: the same install names and versions, in the same order.
for f in hello-x86_64 hello-arm64 hello-chained; do
    "$OBJDUMP" --macho --dylibs-used "$f" | tail -n +2 |
        sed 's/^[[:space:]]*//; s/ (compatibility version \(.*\), current version \(.*\))$/ (compatibility \1, current \2)/' >want.txt
    "$Q" inspect "$f" | sed -n 's/^ *[0-9]*  LC_\(LOAD\|LOAD_WEAK\|REEXPORT\|LAZY_LOAD\|LOAD_UPWARD\)_DYLIB *[0-9]* bytes  //p' >got.txt
    if [ -s want.txt ] && cmp -s want.txt got.txt; then ok; else bad "dependencies of $f differ from llvm-objdump"; diff want.txt got.txt | head; fi
done

# Header: load-command count, size and file type.
for f in hello-x86_64 hello-arm64 libSystem-x86_64.dylib hello-i386.o; do
    set -- $("$OBJDUMP" --macho --private-header "$f" | tail -1)
    ncmds=$6 sizeofcmds=$7
    if "$Q" inspect "$f" | grep -qF "load commands:  $ncmds ($sizeofcmds bytes)"; then ok; else bad "$f: header differs from llvm-objdump ($ncmds commands, $sizeofcmds bytes)"; fi
done

# Sections: every name, size and address llvm-objdump lists appears.
for f in hello-x86_64 hello-i386.o; do
    "$Q" inspect "$f" >got.txt
    "$OBJDUMP" --macho --section-headers "$f" | awk 'NR > 3 && NF >= 3 { print $2, $3, $4 }' >want.txt
    missing=0
    while read -r name size vma; do
        sz=$(printf '0x%x' "0x$size")
        ad=$(printf '0x%x' "0x$vma")
        grep -qF -- "$name addr $ad size $sz " got.txt || { missing=1; echo "  missing: $name $ad $sz"; }
    done <want.txt
    if [ -s want.txt ] && [ $missing -eq 0 ]; then ok; else bad "sections of $f differ from llvm-objdump"; fi
done

# Symbols: address, nm letter and name match llvm-nm, for both slices of the
# universal file.
for a in x86_64 arm64; do
    "$NM" "hello-$a" | awk '{ if (NF == 2) print "U", $2; else print $1, $2, $3 }' | sort >want.txt
    "$Q" inspect --symbols --arch "$a" hello-fat |
        awk '/^    0x[0-9a-f]+ [A-Za-z] / { sub(/^0x/, "", $1); print $1, $2, $3 } /^ +U / { print "U", $2 }' | sort >got.txt
    if [ -s want.txt ] && cmp -s want.txt got.txt; then ok; else bad "symbols of $a slice differ from llvm-nm"; diff want.txt got.txt | head; fi
done

# UUID.
want=$("$OBJDUMP" --macho --private-headers hello-x86_64 | awk '/cmd LC_UUID/ { u = 1 } u && $1 == "uuid" { print $2; exit }')
if [ -n "$want" ] && "$Q" inspect hello-x86_64 | grep -qF "LC_UUID                         24 bytes  $want"; then ok; else bad "UUID differs from llvm-objdump ($want)"; fi

# Exports: the trie's export count equals llvm-nm's defined external symbols
# (dyld-info and chained-fixup images, executable and dylib).
for f in hello-x86_64 hello-chained libSystem-x86_64.dylib; do
    want=$("$NM" --defined-only --extern-only "$f" | wc -l | tr -d ' ')
    if "$Q" inspect "$f" | grep -qE "Exports trie: [0-9]+ bytes, $want exports"; then ok; else bad "$f: export count differs from llvm-nm ($want)"; fi
done

# ---- reports ------------------------------------------------------------------

expect "thin x86_64"         0 "Result: well-formed Mach-O" -- hello-x86_64
expect "entry point"         0 "LC_MAIN" -- hello-x86_64
expect "x86_64 is the target" 0 "x86_64, executed natively" -- hello-x86_64
expect "dylib id"            0 "LC_ID_DYLIB                     56 bytes  /usr/lib/libSystem.B.dylib (compatibility 1.0.0, current 1311.0.0)" -- libSystem-x86_64.dylib
expect "dylib type"          0 "MH_DYLIB (dynamic library)" -- libSystem-x86_64.dylib
expect "chained fixups"      0 "Imports (chained fixups): 1" -- hello-chained
expect "chained import list" 0 "_puts  (from /usr/lib/libSystem.B.dylib)" -- --symbols hello-chained
expect "fat"                 0 "Mach-O universal binary (fat_arch), 2 architectures" -- hello-fat
expect "fat slice 2"         0 "Architecture 2 of 2: arm64" -- hello-fat
expect "arm64 unsupported"   0 "arm64 is not supported for execution (only x86_64)" -- hello-arm64
expect "--arch filter"       0 "Architecture 2 of 2: arm64" -- --arch arm64 hello-fat
expect "--arch absent"       5 "has no arm64e architecture" -- --arch arm64e hello-fat
expect "i386 object"         0 "MH_OBJECT (relocatable object) cannot be loaded" -- hello-i386.o
expect "i386 layout"         0 "32-bit little-endian" -- hello-i386.o
expect "symbols listed"      0 "T _main" -- --symbols hello-x86_64

# ---- application bundles ------------------------------------------------------

mkdir -p Demo.app/Contents/MacOS
cp hello-x86_64 Demo.app/Contents/MacOS/Demo
cat > Demo.app/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>Demo</string>
</dict>
</plist>
EOF
expect "bundle"              0 "Demo.app/Contents/MacOS/Demo" -- Demo.app
mkdir -p Binary.app/Contents/MacOS
cp hello-x86_64 Binary.app/Contents/MacOS/Demo
# A binary Info.plist made with Python's plistlib (an independent writer).
printf 'bplist00\321\001\002_\020\022CFBundleExecutableTDemo\010\013 \000\000\000\000\000\000\001\001\000\000\000\000\000\000\000\003\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\045' > Binary.app/Contents/Info.plist
expect "binary plist"        0 "Binary.app/Contents/MacOS/Demo" -- Binary.app
mkdir -p Short.app/Contents
printf 'bplist00\321\001\002' > Short.app/Contents/Info.plist
expect "short binary plist"  7 "too short for a binary property list" -- Short.app
mkdir -p Escape.app/Contents
sed 's|<string>Demo</string>|<string>../../x</string>|' Demo.app/Contents/Info.plist > Escape.app/Contents/Info.plist
expect "bundle escape"       7 "is not a plain file name" -- Escape.app
mkdir -p Empty.app/Contents/MacOS
sed 's|Demo|Gone|' Demo.app/Contents/Info.plist > Empty.app/Contents/Info.plist
expect "bundle no executable" 4 "Gone" -- Empty.app
mkdir -p plain
expect "plain directory"     5 "is a directory" -- plain

# ---- malformed files: exit 7 --------------------------------------------------

# patch FILE OFFSET HEXBYTES: overwrite bytes in place (POSIX printf has
# octal escapes only).
patch() {
    esc=""
    h=$3
    while [ -n "$h" ]; do
        esc="$esc\\$(printf '%03o' "0x$(echo "$h" | cut -c1-2)")"
        h=$(echo "$h" | cut -c3-)
    done
    printf "$esc" | dd of="$1" bs=1 seek="$2" conv=notrunc 2>/dev/null
}
head -c 20 hello-x86_64 > short
expect "truncated header"    7 "Mach-O header is truncated" -- short
head -c 1000 hello-x86_64 > cut
expect "truncated commands"  7 "extend past the end" -- cut
cp hello-x86_64 zero-cmdsize && patch zero-cmdsize 36 00000000
expect "cmdsize 0"           7 "cmdsize 0, less than 8" -- zero-cmdsize
cp hello-x86_64 odd-cmdsize && patch odd-cmdsize 36 4c000000
expect "misaligned cmdsize"  7 "not a multiple of 8" -- odd-cmdsize
cp hello-x86_64 many-cmds && patch many-cmds 16 ff000000
expect "ncmds too large"     7 "is too large" -- many-cmds
cp hello-fat fat-range && patch fat-range 16 7fffffff
expect "fat slice range"     7 "lie outside the 82800-byte file" -- fat-range
cp hello-fat fat-overlap && patch fat-overlap 16 00000000
expect "fat slice overlap"   7 "overlaps" -- fat-overlap
cp hello-fat fat-empty && patch fat-empty 4 00000000
expect "fat no architectures" 7 "no architectures" -- fat-empty
# Every symbol's section number 0 (a defined symbol names no section):
# listed with the letter S, not a crash (found by the validation suite).
cp hello-x86_64 sect-zero
symoff=$($OBJDUMP --macho --private-headers hello-x86_64 | awk '$1 == "symoff" { print $2; exit }')
nsyms=$($OBJDUMP --macho --private-headers hello-x86_64 | awk '$1 == "nsyms" { print $2; exit }')
i=0
while [ "$i" -lt "${nsyms:-0}" ]; do
    patch sect-zero $((symoff + i * 16 + 5)) 00
    i=$((i + 1))
done
expect "symbol in section 0" 0 "S _main" -- --symbols sect-zero
cp hello-x86_64 bad-magic && patch bad-magic 0 01020304
expect "bad magic"           5 "not a Mach-O file" -- bad-magic
printf '\312\376\272\276\000\000\000\064rest' > Java.class
expect "java class"          5 "Java class" -- Java.class
expect "ELF"                 5 "it is an ELF file" -- "$Q"
printf '#!/bin/sh\n' > script
expect "script"              5 "script" -- script
: > empty
expect "empty file"          5 "not a Mach-O file" -- empty
expect "missing file"        4 "No such file or directory" -- nope

echo "macho fixture tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
