#!/bin/sh
# The Foundation suite (docs/FOUNDATION.md §4): run.sh QUASAR SDK WORKDIR.
#
# Each program in programs/ is built with the SDK's quasar-cc (clang and
# ld64.lld, the SDK's headers and link stubs, no Apple SDK) and run under
# quasar; its output and exit status are checked against expected/.
#
# - Under ARC with exceptions, for macOS 10.13, 11 and 14 at -O2, for 11 at
#   -O0, and for 11 with chained fixups: foundation.m (O5's classes) and
#   F1's sets.m, charsets.m, misc.m and text.m. Their negative cases
#   (refused arguments, ranges, immutable receivers, invalid UTF-8) are
#   caught in the programs and printed by name.
# - Under manual retain and release, at -O0 and -O2: mrc.m, the ownership
#   of F1's classes (what they retain and when they release it).
# - The leak check: leaks.m runs F1's classes for 1 and for 300 rounds,
#   each in an autorelease pool, with QUASAR_LEAK_CHECK=1; the objects
#   still alive at exit (CoreFoundation and Objective-C) must be the same
#   in both runs (caches made once are alive in both, so any difference
#   is a leak per round), and the counts must not grow with the rounds.
#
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
tool clang >/dev/null && tool ld64.lld >/dev/null || { echo "SKIP: the Foundation suite needs clang and ld64.lld"; exit 0; }
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: the Foundation suite needs an x86_64 host"
    exit 0
fi
case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
CC=$SDK/bin/quasar-cc
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# build NAME ARGS...: compiles and links with quasar-cc; a failure is a
# failed test (and NAME is not run).
build() {
    name=$1
    shift
    if "$CC" -Wall -Werror -framework Foundation -framework CoreFoundation -lobjc "$@" -o "$name" >"$name.log" 2>&1; then
        ok
    else
        bad "build $name"
        sed 's/^/  | /' "$name.log" | head -10
    fi
}

# expect NAME STATUS FILE -- COMMAND...: stdout must equal FILE and the
# exit status must be STATUS.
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

ARC="-fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions"
for prog in foundation sets charsets misc text; do
    for t in 10.13 11 14; do
        build "$prog-$t" -target "x86_64-apple-macos$t" -O2 $ARC "$P/$prog.m"
    done
    build "$prog-O0" -O0 $ARC "$P/$prog.m"
    build "$prog-chained" -O2 $ARC -Wl,-fixup_chains "$P/$prog.m"
    for v in 10.13 11 14 O0 chained; do
        [ -x "$prog-$v" ] || continue
        expect "$prog-$v" 0 "$E/$prog.txt" -- "$Q" run "./$prog-$v"
    done
done

for o in O0 O2; do
    build "mrc-$o" "-$o" -fno-objc-arc "$P/mrc.m"
    [ -x "mrc-$o" ] && expect "mrc-$o" 0 "$E/mrc.txt" -- "$Q" run "./mrc-$o"
done

build leaks -O2 $ARC "$P/leaks.m"
if [ -x leaks ]; then
    expect "leaks-1" 0 "$E/leaks-1.txt" -- env QUASAR_LEAK_CHECK=1 "$Q" run ./leaks 1
    one=$(grep '^quasar: live objects at exit' err.txt)
    expect "leaks-300" 0 "$E/leaks-300.txt" -- env QUASAR_LEAK_CHECK=1 "$Q" run ./leaks 300
    many=$(grep '^quasar: live objects at exit' err.txt)
    if [ -n "$one" ] && [ "$one" = "$many" ]; then ok; else
        bad "leaks: after 1 round: '$one'; after 300 rounds: '$many'"
    fi
    # The check itself: without QUASAR_LEAK_CHECK nothing is reported.
    "$Q" run ./leaks 1 >/dev/null 2>err.txt
    if grep -q 'live objects' err.txt; then bad "leaks: reported without QUASAR_LEAK_CHECK"; else ok; fi
fi

echo "foundation tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
