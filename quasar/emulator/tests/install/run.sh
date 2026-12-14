#!/bin/sh
# tests/install/run.sh EMULATOR_DIR OUT WORKDIR NCC: `make install` checks
# (docs/INSTALL.md).
#
# Installs the build in OUT twice, under WORKDIR/a/usr and WORKDIR/b/usr,
# and checks that:
#   - quasar, the SDK tree, the driver links and the manual pages are
#     installed with fixed modes, nothing else is, and the two installs are
#     identical;
#   - the manual pages have no groff warnings and name every command and
#     option of `quasar help` and of quasar-ncc's usage;
#   - the installed quasar runs;
#   - the drivers, called through their links in bin/ with no QUASAR_SDK,
#     find the installed SDK and build C and NovaC programs that the
#     installed quasar runs;
#   - a driver copied away from its SDK refuses to run.
set -u
E=$1 OUT=$2 W=$3 NCC=$4
MAKE=${MAKE:-make}
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

case $NCC in */*) NCC=$(cd "$(dirname "$NCC")" && pwd)/$(basename "$NCC") ;; esac
mkdir -p "$W" || exit 1
for r in a b; do
    [ -e "$W/$r" ] && { echo "FAIL: $W/$r exists; use a fresh WORKDIR"; exit 1; }
    $MAKE --no-print-directory -C "$E" OUT="$OUT" NCC="$NCC" PREFIX=/usr DESTDIR="$W/$r" install \
        >"$W/install-$r.log" 2>&1 || { tail -20 "$W/install-$r.log"; echo "FAIL: make install"; exit 1; }
done
R=$W/a/usr

# Layout and modes.
[ "$(stat -c %a "$R/bin/quasar" 2>/dev/null)" = 755 ] && ok || bad "bin/quasar missing or not mode 755"
for d in quasar-cc quasar-ncc; do
    [ "$(readlink "$R/bin/$d")" = "../lib/quasar/sdk/bin/$d" ] && ok || bad "bin/$d is not a link into the SDK"
    [ "$(stat -c %a "$R/lib/quasar/sdk/bin/$d" 2>/dev/null)" = 755 ] && ok || bad "sdk/bin/$d not mode 755"
done
want=$(cd "$OUT/sdk" && find . -type f | wc -l)
got=$(cd "$R/lib/quasar/sdk" && find . -type f | wc -l)
[ "$want" -eq "$got" ] && ok || bad "SDK files: $got installed, $want built"
odd=$(find "$R/lib/quasar/sdk" -type f ! -path '*/sdk/bin/*' ! -perm 0644 | head -1)
[ -z "$odd" ] && ok || bad "SDK file mode: $odd"
extra=$(cd "$W/a" && find . ! -type d ! -path ./usr/bin/quasar ! -path ./usr/bin/quasar-cc ! -path ./usr/bin/quasar-ncc ! -path './usr/lib/quasar/sdk/*' \
    ! -path ./usr/share/man/man1/quasar.1 ! -path ./usr/share/man/man1/quasar-cc.1 ! -path ./usr/share/man/man1/quasar-ncc.1 | head -1)
[ -z "$extra" ] && ok || bad "installed outside bin/, lib/quasar/sdk and the manual pages: $extra"

# Manual pages: installed; without groff warnings where groff exists; and
# naming every command and option of `quasar help` and quasar-ncc's usage.
M=$R/share/man/man1
for m in quasar quasar-cc quasar-ncc; do
    [ "$(stat -c %a "$M/$m.1" 2>/dev/null)" = 644 ] && ok || bad "$m.1 missing or not mode 644"
    if command -v groff >/dev/null 2>&1; then
        w=$(groff -man -Tutf8 -ww -z "$M/$m.1" 2>&1)
        [ -z "$w" ] && ok || bad "$m.1: groff: $w"
    fi
done
# covers PAGE WORD...: every WORD appears in PAGE, outside a longer word.
covers() {
    page=$(sed -e 's/\\-/-/g' -e 's/\\f[BIRP]//g' "$1"); shift
    missing=""
    for o in "$@"; do
        printf '%s\n' "$page" | grep -qE -- "(^|[^A-Za-z0-9-])$o([^a-z0-9-]|$)" || missing="$missing $o"
    done
    [ -z "$missing" ] && ok || bad "${PAGE_NAME}: not described:$missing"
}
help=$("$R/bin/quasar" help)
cmds=$(printf '%s\n' "$help" | sed -n 's/^  \([a-z][a-z]*\) .*/\1/p; s/^  \([a-z][a-z]*\)$/\1/p' | sort -u)
opts=$(printf '%s\n' "$help" | grep -E '^ +-' | grep -oE -- '(^|[ ,])-{1,2}[A-Za-z][a-z0-9-]*' | tr -d ' ,' | sort -u)
[ "$(echo $cmds | wc -w)" -ge 10 ] && [ "$(echo $opts | wc -w)" -ge 8 ] && ok || bad "could not read quasar help ($cmds / $opts)"
PAGE_NAME=quasar.1 covers "$M/quasar.1" $cmds $opts
nopts=$(grep -o 'usage: quasar-ncc [^"]*' "$R/lib/quasar/sdk/bin/quasar-ncc" | head -1 | grep -oE -- '(^|[ [|])-[A-Za-z][a-z0-9-]*' | tr -d ' [|' | sort -u)
[ "$(echo $nopts | wc -w)" -ge 5 ] && ok || bad "could not read quasar-ncc's usage ($nopts)"
PAGE_NAME=quasar-ncc.1 covers "$M/quasar-ncc.1" $nopts
list() { (cd "$1" && find . -printf '%p %y %m %l\n' | LC_ALL=C sort); }
if [ "$(list "$W/a")" = "$(list "$W/b")" ] && diff -r "$W/a" "$W/b" >/dev/null; then ok; else bad "two installs differ"; fi

# The installed quasar.
v=$("$R/bin/quasar" version 2>&1)
case $v in "quasar "*) ok ;; *) bad "quasar version: '$v'" ;; esac

have() { command -v "$1" >/dev/null 2>&1; }
if ! { { have clang-18 || have clang; } && { have ld64.lld-18 || have ld64.lld; }; } || [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: building with the installed SDK needs clang, ld64.lld and an x86_64 host"
else
    mkdir -p "$W/build" && cd "$W/build" || exit 1
    # C, through the bin/ link, with no QUASAR_SDK.
    if env -u QUASAR_SDK "$R/bin/quasar-cc" -O2 -o hello "$E/sdk/samples/c/hello.c" -framework Foundation >cc.log 2>&1; then
        ok
        out=$("$R/bin/quasar" run ./hello Ada 2>/dev/null)
        case $out in "Hello, Ada! (3 characters)"*) ok ;; *) bad "installed C sample printed '$out'" ;; esac
    else
        bad "quasar-cc through its link"; head -5 cc.log
    fi
    # NovaC, the same way.
    if have "$NCC"; then
        if env -u QUASAR_SDK NCC="$NCC" "$R/bin/quasar-ncc" -O2 -o nhello "$E/sdk/samples/novac/hello.nc" -framework Foundation >ncc.log 2>&1; then
            ok
            "$R/bin/quasar" run ./nhello >nout.txt 2>&1 && [ -s nout.txt ] && ok || { bad "installed NovaC sample did not run"; head -5 nout.txt; }
        else
            bad "quasar-ncc through its link"; head -5 ncc.log
        fi
    else
        echo "SKIP: quasar-ncc needs ncc ('$NCC')"
    fi
    # A driver copied out of its SDK.
    mkdir -p "$W/away/bin" && cp "$R/lib/quasar/sdk/bin/quasar-cc" "$W/away/bin/"
    env -u QUASAR_SDK "$W/away/bin/quasar-cc" -c "$E/sdk/samples/c/hello.c" >away.log 2>&1
    st=$?
    [ $st -eq 2 ] && grep -q "is not a Quasar SDK" away.log && ok || bad "copied quasar-cc: status $st"
fi

echo "install tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
