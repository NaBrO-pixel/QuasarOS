#!/bin/sh
# Validation suite (docs/VALIDATION.md): run.sh QUASAR SDK WORKDIR OUT MUTATE
#
#   QUASAR  the quasar binary
#   SDK     the assembled SDK (make sdk)
#   WORKDIR scratch directory, recreated
#   OUT     the build directory holding the unit tests and the fixtures that
#           `make test` built (macho/, run/, frameworks/, sdk-test/)
#   MUTATE  the mutation tool (tests/validate/mutate.nc)
#
# Sections, each counted separately:
#   differential  tests/validate/programs/*.c built natively for Linux and
#                 as Mach-O (SDK, -O0 and -O2, both link modes); the output
#                 and exit status under `quasar run` must equal the native run
#   stability     the same programs and the threaded, framework, Foundation and SDK
#                 programs run many times; every run must give the first
#                 run's output and status
#   robustness    every Mach-O fixture mutated (mutate.nc); `quasar inspect` (plain, --symbols, --objc);
#                 serialized-format fixtures mutated and read by their checkers (plistcheck, jsoncheck,
#                 imagecheck for PNG and JPEG, nibcheck for nibs, nibobjects decoding and loading them)
#                 and `quasar deps` must end with a defined status (0, 4, 5
#                 or 7), never a crash, an internal error or a hang
#   memcheck      valgrind on the unit tests that run under it and on
#                 `quasar inspect` of fixtures and mutants
#
# VALIDATE_MUTANTS (default 30) and VALIDATE_RUNS (default 25) set the
# sizes; VALIDATE_SECTIONS (default all four) selects sections. The summary is written to WORKDIR/summary.txt. Tools that are
# missing are reported as SKIP, never as passes.
set -u
abs() { case $1 in /*) echo "$1" ;; *) echo "$(pwd)/$1" ;; esac; }
Q=$(abs "$1")
SDK=$(abs "$2")
W=$(abs "$3")
OUT=$(abs "$4")
MUTATE=$(abs "$5")
HERE=$(cd "$(dirname "$0")" && pwd)
MUTANTS=${VALIDATE_MUTANTS:-30}
RUNS=${VALIDATE_RUNS:-25}
SECTIONS=${VALIDATE_SECTIONS:-differential stability robustness memcheck}
want() { case " $SECTIONS " in *" $1 "*) return 0 ;; esac; return 1; }

rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1
SUMMARY=$W/summary.txt
: >"$SUMMARY"
total_fail=0

tool() {
    for n in "$1-18" "$1"; do
        if command -v "$n" >/dev/null 2>&1; then echo "$n"; return 0; fi
    done
    return 1
}

pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
section_end() {
    echo "$1: $pass passed, $fail failed" | tee -a "$SUMMARY"
    total_fail=$((total_fail + fail))
    pass=0
    fail=0
}
skip() { echo "$1: SKIP ($2)" | tee -a "$SUMMARY"; }

# ---- environment ----------------------------------------------------------------------
{
    echo "host: $(uname -srm)"
    echo "glibc: $(getconf GNU_LIBC_VERSION 2>/dev/null || echo unknown)"
    echo "quasar: $("$Q" version 2>&1 | head -1)"
    CL=$(tool clang) && echo "clang: $("$CL" --version | head -1)"
    command -v valgrind >/dev/null 2>&1 && echo "valgrind: $(valgrind --version)"
} | tee -a "$SUMMARY"

# ---- differential ---------------------------------------------------------------------
CLANG=$(tool clang)
if ! want differential; then
    :
elif [ -z "$CLANG" ] || [ ! -x "$SDK/bin/quasar-cc" ] || [ "$(uname -m)" != x86_64 ]; then
    skip differential "needs clang, the SDK and an x86_64 host"
else
    for src in "$HERE"/programs/*.c; do
        p=$(basename "$src" .c)
        if ! "$CLANG" -O2 -Wall -Wextra -Werror -o "$p-native" "$src" -lm 2>build.log; then
            bad "$p: native build"; cat build.log; continue
        fi
        "./$p-native" >"$p-native.out" 2>&1
        echo "status $?" >>"$p-native.out"
        for opt in -O0 -O2; do
            for link in default chained; do
                b="$p$opt-$link"
                flags=""
                [ "$link" = chained ] && flags="-Wl,-fixup_chains"
                if ! "$SDK/bin/quasar-cc" $opt -Wall -Wextra -Werror $flags -o "$b" "$src" 2>build.log; then
                    bad "$b: Mach-O build"; cat build.log; continue
                fi
                "$Q" run "./$b" >"$b.out" 2>&1
                echo "status $?" >>"$b.out"
                if cmp -s "$p-native.out" "$b.out"; then ok; else bad "$b differs from native"; diff "$p-native.out" "$b.out" | head -10; fi
            done
        done
    done
    section_end differential
fi

# ---- stability ------------------------------------------------------------------------
# repeat NAME COUNT CMD...: COUNT runs must all equal the first. NSLog's
# date, time and process id are replaced by "<log>", and addresses of 8
# or more hexadecimal digits (objects in diagnostics, which move with
# address-space randomization) by "<addr>". Quasar's notice that it ran
# the program again with randomization off (system/host.nc: the kernel
# put something at the commpage's or __PAGEZERO's address) depends on
# where the kernel placed the first try, so it is dropped and counted.
relaunched=0
norm() {
    if grep -q '^quasar: the .* address is in use; running again with address randomization off$' "$1"; then
        relaunched=$((relaunched + 1))
    fi
    sed -E '/^quasar: the .* address is in use; running again with address randomization off$/d
        s/^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:.]+ [^ []+\[[0-9]+:[0-9]+\] /<log> /; s/0x[0-9a-f]{8,}/<addr>/g' "$1" >"$1.n"
}
repeat() {
    name=$1 count=$2
    shift 2
    "$@" >"$W/first.out" 2>&1
    echo "status $?" >>"$W/first.out"
    norm "$W/first.out"
    i=1
    while [ "$i" -lt "$count" ]; do
        "$@" >"$W/again.out" 2>&1
        echo "status $?" >>"$W/again.out"
        norm "$W/again.out"
        if ! cmp -s "$W/first.out.n" "$W/again.out.n"; then
            bad "$name: run $((i + 1)) of $count differs"
            diff "$W/first.out.n" "$W/again.out.n" | head -6
            return
        fi
        i=$((i + 1))
    done
    ok
}
# The Foundation programs of tests/foundation/run.sh (docs/FOUNDATION.md F8).
FOUNDATION_PROGRAMS="foundation sets charsets misc text dates calendar locale url files plist json archive
    dispatch runloop threads operations kvc kvo predicate undo regex numfmt datefmt attr task descriptors"
stable=0
if want stability; then
for f in cpu-O2-default libc-O2-default stdio-O2-default threads-O2-default cpu-O0-chained libc-O0-chained stdio-O0-chained threads-O0-chained; do
    [ -x "$f" ] && { repeat "$f" "$RUNS" "$Q" run "./$f"; stable=1; }
done
# Programs from make test, run from their own directories as there.
for f in run/threads run/threads-chained run/signals run/files run/syscalls run/errors \
    frameworks/cf-collections frameworks/cf-strings frameworks/foundation frameworks/graphics frameworks/text appkit/text-11 appkit/drawing-11 appkit/views-11 appkit/pasteboard-11 \
    sdk-test/hello-O2 sdk-test/wordfreq-O2 sdk-test/draw-O2 sdk-test/hello-nc sdk-test/shapes-nc \
    sdk-test/zoo-O2 sdk-test/shelter-O2 sdk-test/library-O2 sdk-test/tasks-O2 sdk-test/glossary-O2 \
    sdk-test/journal-O2 sdk-test/workshop-O2 sdk-test/toolbox-O2 sdk-test/poster-O2 \
    $(for p in $FOUNDATION_PROGRAMS; do echo "foundation/$p-11"; done); do
    [ -x "$OUT/$f" ] || continue
    cd "$OUT/$(dirname "$f")" || continue
    repeat "$f" "$RUNS" "$Q" run "./$(basename "$f")"
    stable=1
    cd "$W" || exit 1
done
# The AppKit programs driven by their scripts (APPKIT.md A4, A6, AD-10).
for p in events controls fields menus scroll tables layout containers textview modal panels dragdrop; do
    [ -x "$OUT/appkit/$p-11" ] || continue
    mkdir -p "$W/snap"
    cd "$OUT/appkit" || exit 1
    repeat "appkit/$p-11" "$RUNS" env QUASAR_APPKIT_SCRIPT="$HERE/../appkit/programs/$p.script" QUASAR_SNAPSHOT_DIR="$W/snap" "$Q" run "./$p-11"
    stable=1
    cd "$W" || exit 1
done
# The SDK's AppKit sample (APPKIT.md A10), from a fresh HOME each run: it
# keeps its items and its frame in the defaults.
if [ -x "$OUT/sdk-test/checklist-O2" ]; then
    cd "$OUT/sdk-test" || exit 1
    repeat sdk-test/checklist-O2 "$RUNS" sh -c 'rm -rf "$1" && mkdir "$1" && HOME="$1" QUASAR_APPKIT_SCRIPT="$2" exec "$3" run ./checklist-O2' \
        sh "$W/checklist-home" "$HERE/../../sdk/samples/objc/checklist.script" "$Q"
    stable=1
    cd "$W" || exit 1
fi
fi
if ! want stability; then
    :
elif [ "$stable" = 1 ]; then
    echo "stability: $relaunched runs were started again with address randomization off"
    section_end stability
else skip stability "no programs were built (run make test first)"; fi

# ---- robustness -----------------------------------------------------------------------
# Mach-O fixtures: files starting with a Mach-O or universal magic number.
is_macho() {
    m=$(od -An -tx1 -N4 "$1" 2>/dev/null | tr -d ' \n')
    case $m in cffaedfe | cefaedfe | feedfacf | feedface | cafebabe | bebafeca) return 0 ;; esac
    return 1
}
: >fixtures.txt
for d in macho objc run frameworks sdk-test; do
    [ -d "$OUT/$d" ] || continue
    for f in "$OUT/$d"/*; do
        [ -f "$f" ] && is_macho "$f" && echo "$f" >>fixtures.txt
    done
done
nfix=$(wc -l <fixtures.txt)
if ! want robustness; then
    :
elif [ "$nfix" -eq 0 ] || [ ! -x "$MUTATE" ]; then
    skip robustness "no Mach-O fixtures or no mutation tool"
else
    seed=1
    statuses=$W/statuses.txt
    : >"$statuses"
    while read -r f; do
        rm -rf mut
        mkdir mut
        if ! "$MUTATE" "$f" mut "$MUTANTS" "$seed" 2>err.txt; then bad "mutate $f"; cat err.txt; continue; fi
        i=0
        while [ "$i" -lt "$MUTANTS" ]; do
            m=mut/m$i
            for cmd in "inspect" "inspect --symbols" "inspect --objc" "deps"; do
                timeout 20 "$Q" $cmd "$m" >/dev/null 2>err.txt
                st=$?
                echo "$cmd $st" >>"$statuses"
                case $st in
                    0 | 4 | 5 | 7) ok ;;
                    *)
                        bad "quasar $cmd on mutant $i of $f (seed $seed): status $st"
                        head -3 err.txt
                        mkdir -p "$W/crashers"
                        cp "$m" "$W/crashers/$(basename "$f")-seed$seed-m$i"
                        ;;
                esac
            done
            i=$((i + 1))
        done
        seed=$((seed + 1))
    done <fixtures.txt
    echo "robustness: $nfix fixtures, $MUTANTS mutants each; statuses:" | tee -a "$SUMMARY"
    sort "$statuses" | uniq -c | sed 's/^/  /' | tee -a "$SUMMARY"
    section_end robustness
fi

# Property lists and other serialized formats (docs/FOUNDATION.md F4):
# each checker writes its fixtures, each is mutated like the Mach-O
# files, and the checker reads every mutant (every reader and writer, and
# CF). A refusal is fine; a crash, a panic, a time-out or a broken round
# trip is not. nibcheck's fixtures also take the committed nibs of
# tests/appkit/nibs (APPKIT.md A9b), and each nib mutant is also decoded
# and loaded by AppKit with nibobjects (A9e).
CHECKERS="plistcheck jsoncheck imagecheck nibcheck"
if want robustness && [ -x "$MUTATE" ]; then
    seed=500
    for tool in $CHECKERS; do
        C=$OUT/$tool
        [ -x "$C" ] || { skip "robustness $tool" "$C is missing"; continue; }
        rm -rf "fx-$tool"
        mkdir "fx-$tool"
        "$C" --fixtures "fx-$tool"
        if [ "$tool" = nibcheck ]; then
            for n in $(cd "$HERE/../appkit/nibs" && find . -name '*.nib' -type f | sort); do
                cp "$HERE/../appkit/nibs/$n" "fx-$tool/$(echo "${n#./}" | sed 's|/|_|g')"
            done
        fi
        np=0
        for f in "fx-$tool"/*; do
            if timeout 20 "$C" "$f" 2>err.txt; then ok; else bad "$tool $f: status $?"; head -3 err.txt; fi
            rm -rf mut
            mkdir mut
            "$MUTATE" "$f" mut "$MUTANTS" "$seed" 2>/dev/null || { bad "mutate $f"; continue; }
            i=0
            while [ "$i" -lt "$MUTANTS" ]; do
                timeout 20 "$C" "mut/m$i" >/dev/null 2>err.txt
                st=$?
                if [ "$st" -eq 0 ]; then ok; else
                    bad "$tool on mutant $i of $f (seed $seed): status $st"
                    head -3 err.txt
                    mkdir -p "$W/crashers"
                    cp "mut/m$i" "$W/crashers/$(basename "$f")-seed$seed-m$i"
                fi
                # Nibs are also decoded and loaded by AppKit (APPKIT.md
                # A9e): loaded or refused (status 0 or 1), never a crash.
                if [ "$tool" = nibcheck ] && [ -x "$OUT/nibobjects" ]; then
                    for mode in "" --load; do
                        h=$(mktemp -d)
                        # shellcheck disable=SC2086
                        HOME=$h timeout 20 "$OUT/nibobjects" $mode "mut/m$i" >/dev/null 2>err.txt
                        st=$?
                        rm -rf "$h"
                        if [ "$st" -eq 0 ] || { [ "$st" -eq 1 ] && grep -q ": refused: " err.txt; }; then ok; else
                            bad "nibobjects $mode on mutant $i of $f (seed $seed): status $st"
                            head -3 err.txt
                            mkdir -p "$W/crashers"
                            cp "mut/m$i" "$W/crashers/$(basename "$f")-seed$seed-m$i"
                        fi
                    done
                fi
                i=$((i + 1))
                np=$((np + 1))
            done
            seed=$((seed + 1))
        done
        echo "robustness: $tool: $(ls "fx-$tool" | wc -l) fixtures, $np mutants read" | tee -a "$SUMMARY"
    done
fi

# ---- memcheck -------------------------------------------------------------------------
# test_memory, test_cpu and test_trap map guest memory at fixed addresses
# (the commpage, guest stacks), which valgrind's address-space manager
# refuses; `quasar run` and `quasar deps` do the same. They are not run here.
if ! want memcheck; then
    :
elif ! command -v valgrind >/dev/null 2>&1; then
    skip memcheck "valgrind is not installed"
else
    for t in text error_log config host macho objc regions loader runtime frameworks sdk; do
        if [ -x "$OUT/test_$t" ]; then
            if valgrind -q --error-exitcode=99 --leak-check=no "$OUT/test_$t" >/dev/null 2>vg.txt; then ok; else bad "valgrind test_$t"; head -20 vg.txt; fi
        fi
    done
    n=0
    while read -r f; do
        if valgrind -q --error-exitcode=99 "$Q" inspect --symbols --objc "$f" >/dev/null 2>vg.txt; then ok; else
            st=$?
            [ "$st" = 99 ] && { bad "valgrind inspect $f"; head -20 vg.txt; } || ok
        fi
        n=$((n + 1))
    done <fixtures.txt
    # Mutants of the first fixtures and of the first Objective-C ones,
    # where the parsers' error paths run.
    { head -5 fixtures.txt; grep '/objc/' fixtures.txt | head -5; } >few.txt
    seed=1000
    while read -r f; do
        rm -rf mut
        mkdir mut
        "$MUTATE" "$f" mut 10 "$seed" 2>/dev/null || continue
        for m in mut/*; do
            valgrind -q --error-exitcode=99 "$Q" inspect --symbols --objc "$m" >/dev/null 2>vg.txt
            if [ $? = 99 ]; then bad "valgrind inspect mutant $m of $f (seed $seed)"; head -20 vg.txt; else ok; fi
        done
        seed=$((seed + 1))
    done <few.txt
    # Each format checker on its fixtures and ten mutants of each.
    seed=1500
    for tool in $CHECKERS; do
        C=$OUT/$tool
        [ -x "$C" ] && [ -d "fx-$tool" ] || continue
        for f in "fx-$tool"/*; do
            if valgrind -q --error-exitcode=99 "$C" "$f" >/dev/null 2>vg.txt; then ok; else bad "valgrind $tool $f"; head -20 vg.txt; fi
            rm -rf mut
            mkdir mut
            "$MUTATE" "$f" mut 10 "$seed" 2>/dev/null || continue
            for m in mut/*; do
                valgrind -q --error-exitcode=99 "$C" "$m" >/dev/null 2>vg.txt
                if [ $? = 99 ]; then bad "valgrind $tool mutant $m of $f (seed $seed)"; head -20 vg.txt; else ok; fi
            done
            seed=$((seed + 1))
        done
    done
    section_end memcheck
fi

echo "validation: $total_fail failed" | tee -a "$SUMMARY"
[ "$total_fail" -eq 0 ]
