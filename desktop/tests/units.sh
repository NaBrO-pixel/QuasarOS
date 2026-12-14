#!/bin/sh
# Checks of the systemd user units: units.sh SYSTEMD_DIR ENTRIES QUASAR.
#
# Fills the unit templates in SYSTEMD_DIR with the directories of ENTRIES
# and QUASAR and runs `systemd-analyze --user verify` on them. verify exits
# 0 on many problems it reports (an unknown setting, a bad value), so any
# message other than the missing bus of a build machine is a failure; a
# copy with a broken setting checks that such messages are seen. Without
# systemd-analyze the script prints SKIP and exits 0. Running the units is
# checked in the system image (docs/IMAGE.md).
set -u
T=$1
E=$2
Q=$3
pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

if ! command -v systemd-analyze >/dev/null 2>&1; then
    echo "SKIP: unit checks need systemd-analyze"
    exit 0
fi
case $E in /*) ;; *) E=$(pwd)/$E ;; esac
case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/units" "$W/run"
chmod 700 "$W/run"
for u in service path; do
    sed -e "s|@BINDIR@|$(dirname "$E")|g" -e "s|@QUASAR_BINDIR@|$(dirname "$Q")|g" \
        -e "s|@QUASAR_PKGAPPS@|/usr/lib/quasar/Applications|g" \
        "$T/quasar-app-entries.$u.in" > "$W/units/quasar-app-entries.$u"
    grep -q '@[A-Z_]*@' "$W/units/quasar-app-entries.$u" && bad "$u: unfilled template variable" || ok
done
# The service runs the tool by these names.
[ "$(basename "$E")" = quasar-app-entries ] || { echo "error: ENTRIES must be named quasar-app-entries" >&2; exit 2; }
[ "$(basename "$Q")" = quasar ] || { echo "error: QUASAR must be named quasar" >&2; exit 2; }

# verify UNIT...: the messages, without the build machine's missing bus.
verify() {
    (cd "$W/units" && XDG_RUNTIME_DIR="$W/run" systemd-analyze --user --man=no verify "$@" 2>&1) |
        grep -v -e 'Failed to connect to system bus' -e 'Failed to connect to user bus' || true
}

m=$(verify ./quasar-app-entries.service ./quasar-app-entries.path)
if [ -z "$m" ]; then ok; else bad "systemd-analyze verify reports:"; echo "$m"; fi

grep -qx 'ExecStart=.*/quasar-app-entries -q --quasar .*/quasar' "$W/units/quasar-app-entries.service" && ok || bad "ExecStart"
grep -qx 'Unit=quasar-app-entries.service' "$W/units/quasar-app-entries.path" && ok || bad "path unit starts the service"
n=$(grep -c '^PathChanged=' "$W/units/quasar-app-entries.path")
[ "$n" -eq 3 ] && ok || bad "three watched directories ($n)"
for u in service path; do
    grep -qx 'WantedBy=default.target' "$W/units/quasar-app-entries.$u" && ok || bad "$u is started at login"
done

# Negative: a broken setting must be reported.
sed -i 's/^Type=oneshot/Type=oneshotx/' "$W/units/quasar-app-entries.service"
m=$(verify ./quasar-app-entries.service)
case $m in *oneshotx*) ok ;; *) bad "a broken Type= is not reported" ;; esac

echo "unit checks: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
