#!/bin/sh
# Message-cost measurement: bench.sh QUASAR WORKDIR [OTHER_QUASAR...]
# (docs/OBJC_RUNTIME.md §7.5). Builds programs/bench.m and bench-rr.m
# (memory management, milestone O3) like runtime.sh builds its programs
# and runs them under each quasar given, three times each. Prints the numbers; it is not a pass/fail test. Needs clang,
# ld64.lld and llvm-nm (LLVM 18 names first).
set -u
W=$2
HERE=$(cd "$(dirname "$0")" && pwd)
INCLUDE=$(cd "$HERE/../../include" && pwd)
tool() {
    for n in "$1-18" "$1"; do
        if command -v "$n" >/dev/null 2>&1; then echo "$n"; return 0; fi
    done
    return 1
}
CLANG=$(tool clang) && LD=$(tool ld64.lld) && NM=$(tool llvm-nm) || { echo "SKIP: needs clang, ld64.lld and llvm-nm"; exit 0; }
QS="$1"
shift 2
QS="$QS $*"
rm -rf "$W" && mkdir -p "$W" && cd "$W" || exit 1
set -e
"$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 -fno-objc-convert-messages-to-runtime-calls -O2 \
    -ffreestanding -fno-builtin -I"$INCLUDE" -I"$HERE/programs" -c "$HERE/programs/bench.m" -o bench.o
"$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 -O2 \
    -ffreestanding -fno-builtin -I"$INCLUDE" -c "$HERE/programs/bench-rr.m" -o bench-rr.o
"$NM" -u bench.o bench-rr.o | awk 'NF == 1 || NF == 2 { print $NF }' | grep '^_' | sort -u >undefined.txt
grep -E '^_(objc_|sel_|class_|object_)|^__objc_|^_OBJC_' undefined.txt >objc-names.txt
grep -vxF -f objc-names.txt undefined.txt >system-names.txt
stub() {   # stub NAMES FILE
    i=0
    : >"$2"
    while read -r s; do
        case $s in
            _OBJC_*|__objc_empty_cache) echo "char d$i[64] __asm__(\"$s\");" >>"$2" ;;
            *) echo "void f$i(void) __asm__(\"$s\"); void f$i(void) {}" >>"$2" ;;
        esac
        i=$((i + 1))
    done <"$1"
}
stub objc-names.txt objc.c
stub system-names.txt system.c
echo 'void stub_binder(void) __asm__("dyld_stub_binder"); void stub_binder(void) {}' >>system.c
"$CLANG" -target x86_64-apple-macos11 -w -c objc.c -o objc.o
"$CLANG" -target x86_64-apple-macos11 -w -c system.c -o system.o
LINK="$LD -arch x86_64 -platform_version macos 11.0 11.0"
$LINK -dylib -install_name /usr/lib/libobjc.A.dylib objc.o -o objc.dylib
$LINK -dylib -install_name /usr/lib/libSystem.B.dylib system.o -o system.dylib
$LINK bench.o objc.dylib system.dylib -o bench
$LINK bench-rr.o objc.dylib system.dylib -o bench-rr
for q in $QS; do
    echo "== $q"
    for k in 1 2 3; do "$q" run ./bench || echo "status $?"; echo; done
    for k in 1 2 3; do "$q" run ./bench-rr || echo "status $?"; echo; done
done
