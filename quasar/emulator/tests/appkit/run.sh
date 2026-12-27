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
# drawing.m (A4): colours, transforms, paths, images, geometry.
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
SNAPCMP=${4:-}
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
for prog in text drawing views events pasteboard controls fields menus scroll tables layout containers textview modal; do
    for t in 10.13 11 14; do
        build "$prog-$t" -target "x86_64-apple-macos$t" -O2 $ARC "$P/$prog.m"
    done
    build "$prog-O0" -O0 $ARC "$P/$prog.m"
    build "$prog-chained" -O2 $ARC -Wl,-fixup_chains "$P/$prog.m"
    if { [ "$prog" = text ] || [ "$prog" = textview ]; } && [ $text = no ]; then
        echo "SKIP: $prog (Pango is not available: quasar doctor)"
        continue
    fi
    for v in 10.13 11 14 O0 chained; do
        [ -x "$prog-$v" ] || continue
        if [ "$prog" = events ]; then
            # Driven by the AD-10 script; the window's snapshot is compared
            # with the expected image (exactly: no text, no curves).
            rm -f events-window.png
            expect "$prog-$v" 0 "$E/$prog.txt" -- env QUASAR_APPKIT_SCRIPT="$P/events.script" QUASAR_SNAPSHOT_DIR="$W" "$Q" run "./$prog-$v"
            if [ -z "$SNAPCMP" ]; then
                :
            elif "$SNAPCMP" "$E/events-window.png" events-window.png 2>snap.txt; then ok; else
                bad "$prog-$v: snapshot differs"
                sed 's/^/  | /' snap.txt
            fi
            continue
        fi
        if [ "$prog" = controls ] || [ "$prog" = fields ] || [ "$prog" = menus ] || [ "$prog" = scroll ] || [ "$prog" = tables ] || [ "$prog" = layout ] || [ "$prog" = containers ] || [ "$prog" = textview ] || [ "$prog" = modal ]; then
            # Driven by their scripts; the snapshots (light, then dark)
            # have no text (textview's is drawn in the clear colour), so
            # they are compared exactly.
            rm -f "$prog-light.png" "$prog-dark.png"
            expect "$prog-$v" 0 "$E/$prog.txt" -- env QUASAR_APPKIT_SCRIPT="$P/$prog.script" QUASAR_SNAPSHOT_DIR="$W" "$Q" run "./$prog-$v"
            [ -n "$SNAPCMP" ] || continue
            for a in light dark; do
                if "$SNAPCMP" "$E/$prog-$a.png" "$prog-$a.png" 2>snap.txt; then ok; else
                    bad "$prog-$v: $a snapshot differs"
                    sed 's/^/  | /' snap.txt
                fi
            done
            continue
        fi
        expect "$prog-$v" 0 "$E/$prog.txt" -- "$Q" run "./$prog-$v"
    done
done
# Drawing without a current context warns.
if [ -x text-11 ] && [ $text = yes ]; then
    "$Q" run ./text-11 >/dev/null 2>err.txt
    if grep -q 'drawAtPoint:withAttributes:\]: there is no current graphics context' err.txt; then ok; else bad "no-context warning missing"; fi
fi

if [ -x drawing-11 ]; then
    "$Q" run ./drawing-11 >/dev/null 2>err.txt
    if grep -q 'NSImage drawInRect:\]: there is no current graphics context' err.txt; then ok; else bad "drawing: no-context warning missing"; fi
fi

# Script errors: an unknown command stops the application with status 2
# and the line; nextEventMatchingMask: is the only reader of the script.
if [ -x events-11 ]; then
    printf 'move 1 1\nfly 2 3\n' >bad.script
    QUASAR_APPKIT_SCRIPT="$W/bad.script" "$Q" run ./events-11 >/dev/null 2>err.txt
    st=$?
    if [ $st -eq 2 ] && grep -q 'QUASAR_APPKIT_SCRIPT line 2: unknown command' err.txt; then ok; else bad "script error: status $st"; sed 's/^/  | /' err.txt | head -3; fi
    printf 'click 1\n' >bad.script
    QUASAR_APPKIT_SCRIPT="$W/bad.script" "$Q" run ./events-11 >/dev/null 2>err.txt
    if grep -q 'line 1: expected X Y' err.txt; then ok; else bad "script error: missing coordinates"; fi
    QUASAR_APPKIT_SCRIPT="$W/no-such.script" "$Q" run ./events-11 >/dev/null 2>err.txt
    st=$?
    if [ $st -eq 2 ] && grep -q 'cannot open' err.txt; then ok; else bad "missing script: status $st"; fi
    # The end of a script terminates the application.
    printf 'move 1 1\n' >short.script
    QUASAR_APPKIT_SCRIPT="$W/short.script" "$Q" run ./events-11 >out.txt 2>err.txt
    st=$?
    if [ $st -eq 0 ] && grep -q 'should terminate (1)? cancel' out.txt && grep -q 'did not terminate' err.txt; then ok; else bad "end of script: status $st"; fi
fi
if [ -n "$SNAPCMP" ] && [ -f "$E/events-window.png" ]; then
    # The checker itself: a different image is found, a missing one refused.
    "$SNAPCMP" "$E/events-window.png" "$E/events-window.png" && ok || bad "snapcmp: an image differs from itself"
    # A snapshot before any input (no drag path, the original size) differs.
    if [ -x events-11 ]; then
        printf 'snapshot early\nquit\nquit\n' >early.script
        QUASAR_APPKIT_SCRIPT="$W/early.script" QUASAR_SNAPSHOT_DIR="$W" "$Q" run ./events-11 >/dev/null 2>&1
        "$SNAPCMP" "$E/events-window.png" early.png 2>/dev/null
        [ $? -eq 1 ] && ok || bad "snapcmp: a different snapshot is not status 1"
    fi
    "$SNAPCMP" "$E/events-window.png" "$W/no-such.png" 2>/dev/null
    [ $? -eq 2 ] && ok || bad "snapcmp: a missing file is not status 2"
fi

echo "appkit tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
