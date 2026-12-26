#!/bin/sh
# Framework tests for `quasar run`: run.sh QUASAR WORKDIR (docs/FRAMEWORKS.md).
#
# Builds the C programs in programs/ as x86_64 Mach-O executables with
# clang and ld64.lld, against Quasar's own headers (include/) and no Apple
# SDK, header or binary. They link against stand-in libraries carrying the
# real install names of libSystem and the CoreFoundation, Foundation,
# CoreGraphics and AppKit frameworks; their bodies are never run, since
# Quasar serves those install names itself. Each program runs under quasar
# with LC_DYLD_INFO opcodes and with chained fixups; its output and exit
# status are checked. Negative cases check misuse and missing symbols.
#
# Needs clang, ld64.lld and llvm-nm (LLVM 18 names are tried first) on an
# x86_64 host. Without them the script prints SKIP and exits 0.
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
CLANG=$(tool clang) && LD=$(tool ld64.lld) && NM=$(tool llvm-nm) || {
    echo "SKIP: framework tests need clang, ld64.lld and llvm-nm"
    exit 0
}
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: framework tests need an x86_64 host"
    exit 0
fi

case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# expect NAME STATUS FILE -- COMMAND...: as in tests/run/run.sh (lines of
# FILE starting with "~" are fixed strings that must appear instead).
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

build() {
    "$@" >build.log 2>&1 || { echo "FAIL: fixture build: $*"; cat build.log; exit 1; }
}
CC="$CLANG -target x86_64-apple-macos11 -O1 -fno-builtin -Wall -Werror -I$INCLUDE -c"
LINK="$LD -arch x86_64 -platform_version macos 11.0 11.0"

# ---- programs and their stand-in libraries ----------------------------------------

# FD-4: a fixed library directory for the search-path checks.
mkdir -p "$W"
printf 'library = /quasar-test/Library\n' >"$W/lib.conf"
PROGRAMS="cf-strings cf-collections foundation graphics drawing images effects text no-cairo misuse-release missing-symbol"
for n in $PROGRAMS; do
    build $CC "$HERE/programs/$n.c" -o "$n.o"
done

# Each undefined symbol goes to the library that exports it on macOS, by
# name: CF and kCF to CoreFoundation, NS to Foundation (NSBeep to AppKit),
# CG to CoreGraphics, the rest to libSystem. Data symbols become variables.
$NM -u $(for n in $PROGRAMS; do echo "$n.o"; done) 2>/dev/null | awk 'NF == 1 || NF == 2 { print $NF }' | grep '^_' | sort -u >undefined.txt
stub() {   # stub FILE PATTERN: C definitions of the matching names
    : >"$1"
    grep -E "$2" undefined.txt | while read -r s; do
        c=${s#_}
        case $c in
            kCF*|kCG*|kCT*|__CFConstantStringClassReference|__stack_chk_guard|CGRectZero|CGRectNull|CGRectInfinite|CGPointZero|CGSizeZero|CGAffineTransformIdentity)
                echo "char $c[64];" >>"$1" ;;
            *) echo "void $c(void) {}" >>"$1" ;;
        esac
    done
}
stub cf.c '^_(_*CF|kCF)'
stub foundation.c '^_NS' && grep -v 'NSBeep' foundation.c >f.tmp && mv f.tmp foundation.c
stub appkit.c '^_NSBeep$'
stub cg.c '^_(CG|kCG)' && grep -v -E 'CGImageSource|CGImageDestination|kCGImageDestination|kCGImageProperty' cg.c >g.tmp && mv g.tmp cg.c
stub coretext.c '^_(CT|kCT)'
stub imageio.c '^_(CGImageSource|CGImageDestination|kCGImageDestination|kCGImageProperty)'
stub system.c '^_[^CNk_]|^___[a-z]|^__[a-z]'
echo 'void stub_binder(void) __asm__("dyld_stub_binder"); void stub_binder(void) {}' >>system.c
FW=/System/Library/Frameworks
lib() {   # lib NAME INSTALL_NAME: a stand-in dylib from NAME.c
    build $CLANG -target x86_64-apple-macos11 -w -c "$1.c" -o "$1-stub.o"
    build $LINK -dylib -install_name "$2" "$1-stub.o" -o "$1.dylib"
}
lib system /usr/lib/libSystem.B.dylib
lib cf $FW/CoreFoundation.framework/Versions/A/CoreFoundation
lib foundation $FW/Foundation.framework/Versions/C/Foundation
lib appkit $FW/AppKit.framework/Versions/C/AppKit
lib cg $FW/CoreGraphics.framework/Versions/A/CoreGraphics
lib imageio $FW/ImageIO.framework/Versions/A/ImageIO
lib coretext $FW/CoreText.framework/Versions/A/CoreText

# both NAME LIBS...: links NAME (LC_DYLD_INFO) and NAME-chained.
both() {
    n=$1
    shift
    build $LINK "$n.o" "$@" system.dylib -o "$n"
    build $LINK -fixup_chains "$n.o" "$@" system.dylib -o "$n-chained"
}
both cf-strings cf.dylib
both cf-collections cf.dylib
both foundation foundation.dylib appkit.dylib cf.dylib
both graphics cg.dylib
both no-cairo cg.dylib
both drawing cg.dylib cf.dylib
both images imageio.dylib cg.dylib cf.dylib
both effects cg.dylib
both text coretext.dylib cg.dylib cf.dylib
both misuse-release cf.dylib
both missing-symbol cf.dylib

# Linked against a Foundation that also exports the CF symbols, as macOS's
# re-exports CoreFoundation: the CF imports bind to Foundation's ordinal.
cat cf.c foundation.c >foundation-all.c
lib foundation-all $FW/Foundation.framework/Versions/C/Foundation
build $LINK foundation.o foundation-all.dylib appkit.dylib system.dylib -o foundation-only

# An Objective-C class (docs/OBJC_RUNTIME.md, milestone O2).
build $CLANG -target x86_64-apple-macos11 -fobjc-runtime=macosx-11.0 -c "$HERE/programs/objc-class.m" -o objc-class.o
build $LINK objc-class.o system.dylib -o objc-class -undefined dynamic_lookup

# ---- running them -------------------------------------------------------------------

E=$HERE/expected
for v in "" -chained; do
    expect "cf-strings$v" 0 "$E/cf-strings.txt" -- "$Q" run "./cf-strings$v"
    expect "cf-collections$v" 0 "$E/cf-collections.txt" -- "$Q" run "./cf-collections$v"
    expect "graphics$v" 0 "$E/graphics.txt" -- "$Q" run "./graphics$v"
    expect "drawing$v" 0 "$E/drawing.txt" -- sh -c "exec '$Q' run ./drawing$v 2>&1"
    expect "effects$v" 0 "$E/effects.txt" -- sh -c "exec '$Q' run ./effects$v 2>&1"
    expect "text$v" 0 "$E/text.txt" -- sh -c "exec '$Q' run ./text$v 2>&1"
    # Pango hidden: CoreText refuses (NULL, with a warning) as docs/FRAMEWORKS.md §6b says.
    expect "text-nopango$v" 0 "$E/text-nopango.txt" -- sh -c "QUASAR_PANGO_LIBRARY=/nonexistent/libpangocairo-1.0.so.0 exec '$Q' run ./text$v nopango 2>&1"
    expect "images$v" 0 "$E/images.txt" -- sh -c "exec '$Q' run ./images$v 2>&1"
    # gdk-pixbuf hidden: JPEG is refused as docs/FRAMEWORKS.md §6a says; PNG still works.
    expect "images-nopixbuf$v" 0 "$E/images-nopixbuf.txt" -- sh -c "QUASAR_PIXBUF_LIBRARY=/nonexistent/libgdk_pixbuf-2.0.so.0 exec '$Q' run ./images$v nopixbuf 2>&1"
    expect "no-cairo$v" 0 "$E/no-cairo.txt" -- sh -c "QUASAR_CAIRO_LIBRARY=/nonexistent/libcairo.so.2 exec '$Q' run ./no-cairo$v 2>&1"
    expect "foundation$v" 0 "$E/foundation.txt" -- env QUASAR_CONFIG="$W/lib.conf" WANT_LIBRARY=/quasar-test/Library "$Q" run "./foundation$v"
    # CoreFoundation's own reaction to CFRelease(NULL) is to stop the program.
    expect "misuse-release$v" 134 "$E/misuse-release.txt" -- sh -c "exec '$Q' run ./misuse-release$v 2>&1"
    expect "missing-symbol$v" 5 "$E/missing-symbol.txt" -- "$Q" run "./missing-symbol$v"
    expect "deps-missing-symbol$v" 5 "$E/deps-missing-symbol.txt" -- "$Q" deps "./missing-symbol$v"
done
expect foundation-reexports-cf 0 "$E/foundation.txt" -- env QUASAR_CONFIG="$W/lib.conf" WANT_LIBRARY=/quasar-test/Library "$Q" run ./foundation-only
expect deps-frameworks 0 "$E/deps-frameworks.txt" -- "$Q" deps ./foundation-only
expect objc-class 42 "$E/objc-class.txt" -- "$Q" run ./objc-class

echo "framework tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
