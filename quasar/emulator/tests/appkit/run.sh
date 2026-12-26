#!/bin/sh
# The AppKit suite (docs/APPKIT.md §5): run.sh QUASAR SDK WORKDIR.
#
# Each program in programs/ is built with the SDK's quasar-cc (clang and
# ld64.lld, the SDK's headers and link stubs, no Apple SDK) under ARC with
# exceptions, for macOS 10.13, 11 and 14 at -O2, for 11 at -O0 and with
# chained fixups, and run under quasar; its output and exit status are
# checked against expected/. Negative cases (immutable receivers, missing
# fonts, drawing without a context) are caught or checked in the programs.
#
# text.m (A3) needs Pango; without it the program is not run (SKIP).
# Needs clang and ld64.lld (LLVM 18 names first) on an x86_64 host.
# Without them the script prints SKIP and exits 0.
set -u
Q=$1
SDK=$2
W=$3
HERE=$(cd "$(dirname "$0")" && pwd)
P=$HERE/programs
E=$HERE/expected
pass=0
fail=0

tool() {
    for n in "$1-18" "$1"; do
        if command -v "$n" >/dev/null 2>&1; then echo "$n"; return 0; fi
    done
    return 1
}
tool clang >/dev/null && tool ld64.lld >/dev/null || { echo "SKIP: the AppKit suite needs clang and ld64.lld"; exit 0; }
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: the AppKit suite needs an x86_64 host"
    exit 0
fi
case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
CC=$SDK/bin/quasar-cc
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

build() {
    name=$1
    shift
    if "$CC" -Wall -Werror -framework AppKit -framework CoreText -framework CoreGraphics -framework Foundation \
        -framework CoreFoundation -lobjc "$@" -o "$name" >"$name.log" 2>&1; then
        ok
    else
        bad "build $name"
        sed 's/^/  | /' "$name.log" | head -10
    fi
}

# expect NAME STATUS FILE -- COMMAND...: stdout must equal FILE and the
# exit status must be STATUS; stderr is kept in err.txt.
expect() {
    name=$1 want=$2 file=$3
    shift 4
    "$@" >out.txt 2>err.txt
    got=$?
    if [ "$got" -ne "$want" ]; then
        bad "$name: status $got, want $want"
        sed 's/^/  | /' err.txt | head -8
        return
    fi
    if cmp -s out.txt "$file"; then ok; else
        bad "$name: output differs"
        diff "$file" out.txt | head -10
    fi
}

# Whether text can be set: quasar doctor's text line.
text=yes
"$Q" doctor 2>/dev/null | grep -q '^\[ ok \] text:' || text=no

ARC="-fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions"
for prog in text; do
    for t in 10.13 11 14; do
        build "$prog-$t" -target "x86_64-apple-macos$t" -O2 $ARC "$P/$prog.m"
    done
    build "$prog-O0" -O0 $ARC "$P/$prog.m"
    build "$prog-chained" -O2 $ARC -Wl,-fixup_chains "$P/$prog.m"
    if [ "$prog" = text ] && [ $text = no ]; then
        echo "SKIP: $prog (Pango is not available: quasar doctor)"
        continue
    fi
    for v in 10.13 11 14 O0 chained; do
        [ -x "$prog-$v" ] || continue
        expect "$prog-$v" 0 "$E/$prog.txt" -- "$Q" run "./$prog-$v"
    done
done
# Drawing without a current context warns.
if [ -x text-11 ] && [ $text = yes ]; then
    "$Q" run ./text-11 >/dev/null 2>err.txt
    if grep -q 'drawAtPoint:withAttributes:\]: there is no current graphics context' err.txt; then ok; else bad "no-context warning missing"; fi
fi

echo "appkit tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
