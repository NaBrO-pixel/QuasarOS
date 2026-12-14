#!/bin/sh
# tests/image/refusals.sh DEBDIR WORKDIR: scripts/build-image.sh refuses bad
# input with a reason, and leaves nothing behind (docs/IMAGE.md §5). Run as
# root in the same system as build-image.sh; the last case builds a root
# file system (about a minute) before it is refused.
set -u
[ $# -eq 2 ] || { echo "usage: $0 DEBDIR WORKDIR" >&2; exit 2; }
D=$(cd "$1" && pwd)
mkdir -p "$2"
W=$(cd "$2" && pwd)
B=$(cd "$(dirname "$0")/../.." && pwd)/scripts/build-image.sh
pass=0 fail=0

# expect NAME STATUS TEXT -- COMMAND...
expect() {
    n=$1 want=$2 text=$3
    shift 4
    "$@" >"$W/out" 2>&1
    got=$?
    if [ $got -eq "$want" ] && grep -qF -- "$text" "$W/out"; then pass=$((pass + 1)); else
        fail=$((fail + 1)); echo "FAIL: $n (status $got, want $want and '$text')"; tail -3 "$W/out"
    fi
}

mkdir -p "$W/none" "$W/two" "$W/out-none"
cp "$D"/quasar-emulator_*.deb "$W/none/"
cp "$D"/quasar-emulator_*.deb "$D"/quasar-integration_*.deb "$W/two/"
cp "$D"/quasar-emulator_*.deb "$W/two/quasar-emulator_9.9_amd64.deb"

expect "no arguments"      2 "usage: " -- sh "$B"
expect "one argument"      2 "usage: " -- sh "$B" "$D"
expect "missing package"   1 "want one quasar-integration_*.deb in $W/none, found 0" -- sh "$B" "$W/none" "$W/out-none"
expect "duplicate package" 1 "want one quasar-emulator_*.deb in $W/two, found 2" -- sh "$B" "$W/two" "$W/out-none"
expect "root too small"    1 "IMAGE_ROOT_MB=300 is too small" -- env IMAGE_ROOT_MB=300 sh "$B" "$D" "$W/out-small"
# Nothing was written, and the work directory was removed.
left=$(find "$W/out-none" "$W/out-small" -mindepth 1 2>/dev/null)
if [ -z "$left" ]; then pass=$((pass + 1)); else
    fail=$((fail + 1)); echo "FAIL: a refused build left output: $left"
fi
if ls -d /var/tmp/quasaros-image.* >/dev/null 2>&1; then
    fail=$((fail + 1)); echo "FAIL: a work directory was left in /var/tmp"
else pass=$((pass + 1)); fi

echo "refusal tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
