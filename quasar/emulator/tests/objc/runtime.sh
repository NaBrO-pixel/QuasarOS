#!/bin/sh
# Objective-C runtime tests: runtime.sh QUASAR WORKDIR
# (docs/OBJC_RUNTIME.md §7, milestones O2 and O3).
#
# Builds the Objective-C programs in programs/ with clang and LLVM's
# ld64.lld for macOS 11 (some also for 10.13 and 14), against stand-in
# libraries carrying the install names of libSystem and libobjc (no Apple
# SDK, header or binary: the stand-ins are generated C whose bodies never
# run, since Quasar serves both install names). Each program runs under
# `quasar run`, linked with dyld-info fixups and with chained fixups; its
# output and exit status are checked against expected/. The O2 programs
# make objects with class_createInstance (programs/rt.h); arc.m uses
# NSObject under ARC (milestone O3), built for 10.13, 11 and 14, and mrc.m
# and weak.m use it with manual retain and release (all with the SDK's
# <objc/NSObject.h>); blocks.m (ARC) and blocks-mrc.m use blocks
# (milestone O4, with <Block.h>); foundation.m (ARC, for 10.13, 11 and
# 14), forward.m (ARC) and foundation-errors.m use Foundation's classes
# (milestone O5, with <Foundation/Foundation.h>), linked against
# stand-ins for CoreFoundation and Foundation as well.
#
# Negative cases: unknown selectors, @throw and Foundation's exceptions
# (foundation-errors.m) end the program with
# macOS's messages and SIGABRT (134), as do weak references to an object
# in its dealloc or to one whose class refuses them; damaged metadata (7),
# garbage-collected images (5), Swift images (5), a superclass that is
# not a class (5) and Foundation classes Quasar lacks (missing.m, 5) are
# refused.
#
# Needs clang, ld64.lld, llvm-nm and llvm-objdump (LLVM 18 names are tried
# first) on an x86_64 host; without them it prints SKIP and exits 0.
set -u
Q=$1
W=$2
HERE=$(cd "$(dirname "$0")" && pwd)
INCLUDE=$(cd "$HERE/../../include" && pwd)
pass=0
fail=0

tool() {
    for n in "$1-18" "$1"; do
        if command -v "$n" >/dev/null 2>&1; then echo "$n"; return 0; fi
    done
    return 1
}
CLANG=$(tool clang) && LD=$(tool ld64.lld) && NM=$(tool llvm-nm) && OBJDUMP=$(tool llvm-objdump) || {
    echo "SKIP: Objective-C runtime tests need clang, ld64.lld, llvm-nm and llvm-objdump"
    exit 0
}
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: Objective-C runtime tests need an x86_64 host"
    exit 0
fi

case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
build() {
    "$@" >build.log 2>&1 || { echo "FAIL: fixture build: $*"; cat build.log; exit 1; }
}

# expect NAME STATUS FILE -- COMMAND...: the command exits with STATUS and
# prints FILE (stdout and stderr together); when FILE has lines starting
# with "~", each of those is a fixed string that must appear instead.
expect() {
    name=$1 want=$2 file=$3
    shift 4
    "$@" >out.txt 2>&1
    got=$?
    if [ "$got" -ne "$want" ]; then
        bad "$name: status $got, want $want"
        sed 's/^/  | /' out.txt | head -20
        return
    fi
    if grep -q '^~' "$file"; then
        miss=0
        while IFS= read -r line; do
            case $line in "~"*) grep -qF -- "${line#\~}" out.txt || { miss=1; echo "  missing: ${line#\~}"; } ;; esac
        done <"$file"
        if [ $miss -eq 0 ]; then ok; else bad "$name: output"; sed 's/^/  | /' out.txt | head -20; fi
    elif cmp -s "$file" out.txt; then
        ok
    else
        bad "$name: output differs"
        diff "$file" out.txt | head -20
    fi
}

P=$HERE/programs
E=$HERE/expected
FLAGS="-fobjc-runtime=macosx-11.0 -fno-objc-convert-messages-to-runtime-calls -O1 -ffreestanding -fno-builtin -Wall -Werror -I$INCLUDE -I$P"
cc() {   # cc TARGET SOURCE OBJECT [FLAGS...]
    t=$1 s=$2 o=$3
    shift 3
    build "$CLANG" -target "x86_64-apple-macos$t" $FLAGS "$@" -c "$s" -o "$o"
}

# ---- programs and their stand-in libraries ----------------------------------------

PROGRAMS="basic order returns capi threads unknown throw"
for n in $PROGRAMS; do cc 11 "$P/$n.m" "$n.o"; done
cc 10.13 "$P/basic.m" basic-10.13.o
cc 14 "$P/basic.m" basic-14.o
cc 11 "$P/base.m" base-v1.o
cc 11 "$P/base.m" base-v2.o -DBIG
cc 11 "$P/slide.m" slide.o
# Without -fno-objc-convert-messages-to-runtime-calls: imports objc_alloc.
build "$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 -O1 -ffreestanding -I"$INCLUDE" -I"$P" -c "$P/alloc.m" -o alloc.o
# NSObject: ARC (clang's runtime calls on: objc_alloc_init and the like
# for newer targets) and manual retain and release.
OFLAGS="-O1 -ffreestanding -fno-builtin -Wall -Werror -I$INCLUDE"
for t in 10.13 11 14; do
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc -fobjc-exceptions $OFLAGS -c "$P/arc.m" -o "arc-$t.o"
done
build "$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 $OFLAGS -c "$P/weak.m" -o weak.o
build "$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 $OFLAGS -c "$P/mrc.m" -o mrc.o
# Blocks (milestone O4): under ARC for each target, and without ARC.
for t in 10.13 11 14; do
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc $OFLAGS -c "$P/blocks.m" -o "blocks-$t.o"
done
build "$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 $OFLAGS -c "$P/blocks-mrc.m" -o blocks-mrc.o
# Foundation's classes (milestone O5): under ARC for each target, and
# without ARC for the errors, NSLog and NSAutoreleasePool.
for t in 10.13 11 14; do
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc $OFLAGS -c "$P/foundation.m" -o "foundation-$t.o"
done
build "$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 -fobjc-exceptions $OFLAGS -c "$P/foundation-errors.m" -o foundation-errors.o
build "$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 -fobjc-arc $OFLAGS -c "$P/forward.m" -o forward.o
build "$CLANG" -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 -fobjc-arc $OFLAGS -c "$P/missing.m" -o missing.o
# Sets, ordered sets, index sets, character sets, and errors, values,
# UUIDs and sort descriptors (docs/FOUNDATION.md F1): under ARC
# with exceptions for each target.
for t in 10.13 11 14; do
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions $OFLAGS -c "$P/sets.m" -o "sets-$t.o"
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions $OFLAGS -c "$P/charsets.m" -o "charsets-$t.o"
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions $OFLAGS -c "$P/misc.m" -o "misc-$t.o"
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions $OFLAGS -c "$P/text.m" -o "text-$t.o"
done
# Exceptions (milestone O6), for 10.13, 11 and 14.
for t in 10.13 11 14; do
    build "$CLANG" -target "x86_64-apple-macos$t" -fobjc-runtime="macosx-$t" -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions $OFLAGS -c "$P/exceptions.m" -o "exceptions-$t.o"
done

# libobjc's names (NSObject's class included) go to the libobjc stand-in,
# the classes of base.m to libbase, CF's names to CoreFoundation, NS names
# and the other Foundation classes to Foundation, the rest to libSystem.
$NM -u ./*.o 2>/dev/null | awk 'NF == 1 || NF == 2 { print $NF }' | grep '^_' | grep -Ev '^_OBJC_' | sort -u >undefined.txt
$NM -u ./*.o 2>/dev/null | awk 'NF == 1 || NF == 2 { print $NF }' | grep -E '^_OBJC_((META)?CLASS|EHTYPE)_\$_NS|^_OBJC_EHTYPE_id$' | sort -u >>undefined.txt
grep -E '^_(objc_|sel_|class_|object_|method_|protocol_|ivar_)|^__objc_|^___objc_|^_OBJC_(META)?CLASS_\$_NSObject$|^_OBJC_EHTYPE_id$' undefined.txt >objc-names.txt
grep -E '^_(_*CF|kCF)|^___NS(Array|Dictionary)0__$' undefined.txt >cf-names.txt
grep -E '^_NS|^_OBJC_((META)?CLASS|EHTYPE)_\$_NS' undefined.txt | grep -vxF -f objc-names.txt >foundation-names.txt
cat objc-names.txt cf-names.txt foundation-names.txt | grep -vxF -f - undefined.txt >system-names.txt
stub() {   # stub NAMES FILE: C definitions of the names
    : >"$2"
    i=0
    while read -r s; do
        case $s in
            __objc_empty_cache|___stderrp|___stdoutp|___stdinp|___stack_chk_guard|_OBJC_*|__NSConcrete*|_kCF*|___CFConstantStringClassReference|_NS*Exception) echo "char d$i[64] __asm__(\"$s\");" >>"$2" ;;
            *) echo "void f$i(void) __asm__(\"$s\"); void f$i(void) {}" >>"$2" ;;
        esac
        i=$((i + 1))
    done <"$1"
}
stub objc-names.txt objc.c
stub system-names.txt system.c
stub cf-names.txt cf.c
stub foundation-names.txt foundation.c
echo 'void stub_binder(void) __asm__("dyld_stub_binder"); void stub_binder(void) {}' >>system.c
LINK="$LD -arch x86_64 -platform_version macos 11.0 11.0"
lib() {   # lib NAME INSTALL_NAME OBJECT...
    n=$1 i=$2
    shift 2
    build $LINK -dylib -install_name "$i" "$@" -o "$n.dylib"
}
build "$CLANG" -target x86_64-apple-macos11 -w -c objc.c -o objc-stub.o
build "$CLANG" -target x86_64-apple-macos11 -w -c system.c -o system-stub.o
lib objc /usr/lib/libobjc.A.dylib objc-stub.o
lib system /usr/lib/libSystem.B.dylib system-stub.o
build "$CLANG" -target x86_64-apple-macos11 -w -c cf.c -o cf-stub.o
build "$CLANG" -target x86_64-apple-macos11 -w -c foundation.c -o foundation-stub.o
FW=/System/Library/Frameworks
lib cf $FW/CoreFoundation.framework/Versions/A/CoreFoundation cf-stub.o
lib foundation $FW/Foundation.framework/Versions/C/Foundation foundation-stub.o
lib base-v1 @executable_path/libbase.dylib base-v1.o objc.dylib system.dylib
lib base-v2 @executable_path/libbase.dylib base-v2.o objc.dylib system.dylib

for n in $PROGRAMS alloc; do
    build $LINK "$n.o" objc.dylib system.dylib -o "$n"
    build $LINK -fixup_chains "$n.o" objc.dylib system.dylib -o "$n-chained"
done
build $LD -arch x86_64 -platform_version macos 10.13 10.13 basic-10.13.o objc.dylib system.dylib -o basic-10.13
for t in 10.13 11 14; do
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "arc-$t.o" objc.dylib system.dylib -o "arc-$t"
done
build $LINK -fixup_chains arc-11.o objc.dylib system.dylib -o arc-chained
build $LINK weak.o objc.dylib system.dylib -o weak
build $LINK mrc.o objc.dylib system.dylib -o mrc
for t in 10.13 11 14; do
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "blocks-$t.o" objc.dylib system.dylib -o "blocks-$t"
done
build $LINK -fixup_chains blocks-11.o objc.dylib system.dylib -o blocks-chained
build $LINK blocks-mrc.o objc.dylib system.dylib -o blocks-mrc
for t in 10.13 11 14; do
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "foundation-$t.o" foundation.dylib cf.dylib objc.dylib system.dylib -o "foundation-$t"
done
build $LINK -fixup_chains foundation-11.o foundation.dylib cf.dylib objc.dylib system.dylib -o foundation-chained
for t in 10.13 11 14; do
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "sets-$t.o" foundation.dylib cf.dylib objc.dylib system.dylib -o "sets-$t"
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "charsets-$t.o" foundation.dylib cf.dylib objc.dylib system.dylib -o "charsets-$t"
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "misc-$t.o" foundation.dylib cf.dylib objc.dylib system.dylib -o "misc-$t"
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "text-$t.o" foundation.dylib cf.dylib objc.dylib system.dylib -o "text-$t"
done
build $LINK -fixup_chains sets-11.o foundation.dylib cf.dylib objc.dylib system.dylib -o sets-chained
build $LINK -fixup_chains charsets-11.o foundation.dylib cf.dylib objc.dylib system.dylib -o charsets-chained
build $LINK -fixup_chains misc-11.o foundation.dylib cf.dylib objc.dylib system.dylib -o misc-chained
build $LINK -fixup_chains text-11.o foundation.dylib cf.dylib objc.dylib system.dylib -o text-chained
build $LINK foundation-errors.o foundation.dylib cf.dylib objc.dylib system.dylib -o foundation-errors
build $LINK forward.o foundation.dylib cf.dylib objc.dylib system.dylib -o forward
build $LINK missing.o foundation.dylib cf.dylib objc.dylib system.dylib -o missing
build $LINK -fixup_chains forward.o foundation.dylib cf.dylib objc.dylib system.dylib -o forward-chained
for t in 10.13 11 14; do
    build $LD -arch x86_64 -platform_version macos "$t" "$t" "exceptions-$t.o" foundation.dylib cf.dylib objc.dylib system.dylib -o "exceptions-$t"
done
build $LINK -fixup_chains exceptions-11.o foundation.dylib cf.dylib objc.dylib system.dylib -o exceptions-chained
build $LD -arch x86_64 -platform_version macos 14.0 14.0 basic-14.o objc.dylib system.dylib -o basic-14
mkdir v1 v2
build $LINK slide.o base-v1.dylib objc.dylib system.dylib -o v1/slide
build $LINK -fixup_chains slide.o base-v1.dylib objc.dylib system.dylib -o v1/slide-chained
cp v1/slide v1/slide-chained v2/
cp base-v1.dylib v1/libbase.dylib
cp base-v2.dylib v2/libbase.dylib
# A libbase whose class symbols are plain data: Sub's superclass is then
# not a class.
cat >fake-base.c <<'CEOF'
char base[40] __asm__("_OBJC_CLASS_$_Base");
char base_meta[40] __asm__("_OBJC_METACLASS_$_Base");
char root_meta[40] __asm__("_OBJC_METACLASS_$_Root");
CEOF
build "$CLANG" -target x86_64-apple-macos11 -c fake-base.c -o fake-base.o
mkdir v3
lib v3/libbase @executable_path/libbase.dylib fake-base.o
cp v1/slide v3/

# ---- running them -------------------------------------------------------------------

for v in "" -chained; do
    expect "basic$v" 0 "$E/basic.txt" -- "$Q" run "./basic$v"
    expect "order$v" 0 "$E/order.txt" -- "$Q" run "./order$v"
    expect "returns$v" 0 "$E/returns.txt" -- "$Q" run "./returns$v"
    expect "capi$v" 0 "$E/capi.txt" -- "$Q" run "./capi$v"
    expect "threads$v" 0 "$E/threads.txt" -- "$Q" run "./threads$v"
    expect "slide-v1$v" 0 "$E/slide-v1.txt" -- "$Q" run "./v1/slide$v"
    expect "slide-v2$v" 0 "$E/slide-v2.txt" -- "$Q" run "./v2/slide$v"
    expect "unknown-instance$v" 134 "$E/unknown-instance.txt" -- sh -c "exec '$Q' run ./unknown$v i 2>&1"
    expect "unknown-class$v" 134 "$E/unknown-class.txt" -- sh -c "exec '$Q' run ./unknown$v c 2>&1"
    expect "throw$v" 134 "$E/throw.txt" -- sh -c "exec '$Q' run ./throw$v 2>&1"
    expect "alloc$v" 0 "$E/alloc.txt" -- "$Q" run "./alloc$v"
done
expect basic-10.13 0 "$E/basic.txt" -- "$Q" run ./basic-10.13
expect basic-14 0 "$E/basic.txt" -- "$Q" run ./basic-14
for n in arc-10.13 arc-11 arc-14 arc-chained; do
    expect "$n" 0 "$E/arc.txt" -- "$Q" run "./$n"
done
expect mrc 0 "$E/mrc.txt" -- "$Q" run ./mrc
for n in blocks-10.13 blocks-11 blocks-14 blocks-chained; do
    expect "$n" 0 "$E/blocks.txt" -- "$Q" run "./$n"
done
expect blocks-mrc 0 "$E/blocks-mrc.txt" -- "$Q" run ./blocks-mrc
for n in foundation-10.13 foundation-11 foundation-14 foundation-chained; do
    expect "$n" 0 "$E/foundation.txt" -- "$Q" run "./$n"
done
for n in sets-10.13 sets-11 sets-14 sets-chained; do
    # stderr has the unknown selectors' log lines, with addresses.
    expect "$n" 0 "$E/sets.txt" -- sh -c "exec '$Q' run ./$n 2>/dev/null"
done
for n in charsets-10.13 charsets-11 charsets-14 charsets-chained; do
    expect "$n" 0 "$E/charsets.txt" -- "$Q" run "./$n"
done
for n in misc-10.13 misc-11 misc-14 misc-chained; do
    # stderr has the unknown selector's log line, with an address.
    expect "$n" 0 "$E/misc.txt" -- sh -c "exec '$Q' run ./$n 2>/dev/null"
done
for n in text-10.13 text-11 text-14 text-chained; do
    expect "$n" 0 "$E/text.txt" -- "$Q" run "./$n"
done
for k in t r i m n c f s a u w; do
    expect "foundation-errors $k" 134 "$E/foundation-errors-$k.txt" -- sh -c "exec '$Q' run ./foundation-errors $k 2>&1"
done
expect "foundation-errors l" 0 "$E/foundation-errors-l.txt" -- sh -c "exec '$Q' run ./foundation-errors l 2>&1"
expect "foundation-errors p" 0 "$E/foundation-errors-p.txt" -- "$Q" run ./foundation-errors p
expect forward 0 "$E/forward.txt" -- "$Q" run ./forward
for n in exceptions-10.13 exceptions-11 exceptions-14 exceptions-chained; do
    # stderr has the unknown selector's log line, with an address.
    expect "$n" 0 "$E/exceptions.txt" -- sh -c "exec '$Q' run ./$n 2>/dev/null"
done
expect forward-chained 0 "$E/forward.txt" -- "$Q" run ./forward-chained
expect weak-dealloc 134 "$E/weak-dealloc.txt" -- sh -c "exec '$Q' run ./weak d 2>&1"
expect weak-refused 134 "$E/weak-refused.txt" -- sh -c "exec '$Q' run ./weak a 2>&1"
# The threads program again, a few times: an ordering problem may not show
# on every run.
for k in 1 2 3 4 5; do
    expect "threads (run $k)" 0 "$E/threads.txt" -- "$Q" run ./threads
done

# quasar deps names the runtime.
"$Q" deps ./basic >deps.txt 2>&1
if grep -qF "needs /usr/lib/libobjc.A.dylib: Quasar's Objective-C runtime" deps.txt &&
   grep -qF "_objc_msgSend  libobjc (Quasar)" deps.txt; then ok; else bad "deps: libobjc"; sed 's/^/  | /' deps.txt | head -20; fi

# ---- damaged and unsupported images ----------------------------------------------------

# The file offset of section NAME of FILE.
section_offset() {
    "$OBJDUMP" --macho --private-headers "$1" |
        awk -v s="$2" '$1 == "sectname" && $2 == s { f = 1 } f && $1 == "offset" { print $2; exit }'
}
# poke FILE OFFSET HEXBYTES: writes the bytes at OFFSET.
poke() {
    printf "$(echo "$3" | sed 's/../& /g' | awk '{ h = "0123456789abcdef"; for (i = 1; i <= NF; i++) printf "\\%03o", (index(h, substr($i, 1, 1)) - 1) * 16 + index(h, substr($i, 2, 1)) - 1 }')" |
        dd of="$1" bs=1 seek="$2" conv=notrunc 2>/dev/null
}
printf '~Objective-C metadata\n~lies outside\n' >bad-classlist.txt
cp basic bad-classlist
poke bad-classlist "$(section_offset bad-classlist __objc_classlist)" efbeadde00000000
expect bad-classlist 7 bad-classlist.txt -- "$Q" run ./bad-classlist

printf '~the superclass of Sub is not an Objective-C class Quasar knows\n' >fake-base.txt
expect fake-base 5 fake-base.txt -- "$Q" run ./v3/slide

printf '~_OBJC_CLASS_$_NSDate\n~_OBJC_CLASS_$_NSFileManager\n' >missing.txt
expect missing-classes 5 missing.txt -- sh -c "exec '$Q' run ./missing 2>&1"

printf '~garbage collection\n' >gc.txt
cp basic gc
poke gc $(($(section_offset gc __objc_imageinfo) + 4)) 02000000
expect gc 5 gc.txt -- "$Q" run ./gc

printf '~Swift\n' >swift.txt
cp basic swift
poke swift $(($(section_offset swift __objc_imageinfo) + 4)) 00050000
expect swift 5 swift.txt -- "$Q" run ./swift

echo "Objective-C runtime tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
