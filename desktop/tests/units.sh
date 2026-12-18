#!/bin/sh
# Checks of the systemd units: units.sh DESKTOP_DIR ENTRIES QUASAR.
#
# Fills the unit templates in DESKTOP_DIR (systemd/: quasar-app-entries;
# session/systemd/: the session's user units; session/greetd/: the greetd
# drop-in) with the directories of ENTRIES and QUASAR and with stand-in
# programs, and runs `systemd-analyze verify` on them. verify exits
# 0 on many problems it reports (an unknown setting, a bad value), so any
# message other than the missing bus of a build machine is a failure; a
# copy with a broken setting checks that such messages are seen. Without
# systemd-analyze the script prints SKIP and exits 0. Running the units is
# checked in the system image (docs/IMAGE.md).
set -u
T=$1/systemd
SS=$1/session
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

# mine: drop the messages about units of the build machine that are not
# under test (a unit another installed package ships may have its own
# problems), and the build machine's missing bus.
mine() {
    grep -v -e 'Failed to connect to system bus' -e 'Failed to connect to user bus' |
        awk '!/^[A-Za-z0-9@_.-]+\.(service|socket|target|path|timer|mount|slice|scope): / || /^(quasar|waybar|mako|greetd)/' || true
}
# verify UNIT...: the messages about the units under test.
verify() {
    (cd "$W/units" && XDG_RUNTIME_DIR="$W/run" systemd-analyze --user --man=no verify "$@" 2>&1) | mine
}

m=$(verify ./quasar-app-entries.service ./quasar-app-entries.path)
if [ -z "$m" ]; then ok; else bad "systemd-analyze verify reports:"; echo "$m"; fi

grep -qx 'ExecStart=.*/quasar-app-entries -q --notify --quasar .*/quasar' "$W/units/quasar-app-entries.service" && ok || bad "ExecStart"
grep -qx 'Unit=quasar-app-entries.service' "$W/units/quasar-app-entries.path" && ok || bad "path unit starts the service"
n=$(grep -c '^PathChanged=' "$W/units/quasar-app-entries.path")
[ "$n" -eq 3 ] && ok || bad "three watched directories ($n)"
for u in service path; do
    grep -qx 'WantedBy=default.target' "$W/units/quasar-app-entries.$u" && ok || bad "$u is started at login"
done

# The session's user units, with a stand-in for the component wrapper.
mkdir -p "$W/libexec/quasaros"
printf '#!/bin/sh\n' > "$W/libexec/quasaros/component" && chmod +x "$W/libexec/quasaros/component"
cp "$SS/systemd/quasaros-session.target" "$W/units/"
for u in panel notifications wallpaper; do
    sed "s|@LIBEXECDIR@|$W/libexec|g" "$SS/systemd/quasaros-$u.service.in" > "$W/units/quasaros-$u.service"
    grep -q '@[A-Z_]*@' "$W/units/quasaros-$u.service" && bad "quasaros-$u: unfilled template variable" || ok
    grep -qx "ExecStart=$W/libexec/quasaros/component $u %S/quasaros/xdg" "$W/units/quasaros-$u.service" && ok || bad "quasaros-$u ExecStart"
    grep -qx 'PartOf=graphical-session.target' "$W/units/quasaros-$u.service" && ok || bad "quasaros-$u ends with the session"
    grep -q "quasaros-$u.service" "$W/units/quasaros-session.target" && ok || bad "the session target wants quasaros-$u"
done
# The unit that applies the saved display choices (quasaros-settings), with
# a stand-in program.
printf '#!/bin/sh\n' > "$W/libexec/quasaros-settings" && chmod +x "$W/libexec/quasaros-settings"
sed "s|@BINDIR@|$W/libexec|g" "$1/settings/data/quasaros-displays.service.in" > "$W/units/quasaros-displays.service"
grep -q '@[A-Z_]*@' "$W/units/quasaros-displays.service" && bad "quasaros-displays: unfilled template variable" || ok
grep -qx "ExecStart=$W/libexec/quasaros-settings --apply-displays" "$W/units/quasaros-displays.service" && ok || bad "quasaros-displays ExecStart"
grep -qx 'Type=oneshot' "$W/units/quasaros-displays.service" && ok || bad "quasaros-displays runs once"
grep -qx 'PartOf=graphical-session.target' "$W/units/quasaros-displays.service" && ok || bad "quasaros-displays ends with the session"
grep -q "quasaros-displays.service" "$W/units/quasaros-session.target" && ok || bad "the session target wants quasaros-displays"
# QuasarOS Dock's unit (D7), with a stand-in program.
printf '#!/bin/sh\n' > "$W/libexec/quasaros-dock" && chmod +x "$W/libexec/quasaros-dock"
sed "s|@BINDIR@|$W/libexec|g" "$1/dock/data/quasaros-dock.service.in" > "$W/units/quasaros-dock.service"
grep -q '@[A-Z_]*@' "$W/units/quasaros-dock.service" && bad "quasaros-dock: unfilled template variable" || ok
grep -qx "ExecStart=$W/libexec/quasaros-dock" "$W/units/quasaros-dock.service" && ok || bad "quasaros-dock ExecStart"
grep -qx 'PartOf=graphical-session.target' "$W/units/quasaros-dock.service" && ok || bad "quasaros-dock ends with the session"
grep -qx 'Restart=on-failure' "$W/units/quasaros-dock.service" && ok || bad "quasaros-dock restarts after a failure"
grep -q "quasaros-dock.service" "$W/units/quasaros-session.target" && ok || bad "the session target wants quasaros-dock"
m=$(verify ./quasaros-session.target ./quasaros-panel.service ./quasaros-notifications.service ./quasaros-wallpaper.service ./quasaros-displays.service ./quasaros-dock.service)
if [ -z "$m" ]; then ok; else bad "systemd-analyze verify (session units) reports:"; echo "$m"; fi
grep -qx 'BindsTo=graphical-session.target' "$W/units/quasaros-session.target" && ok || bad "the session target binds graphical-session.target"

# The drop-in that skips Debian's waybar and mako units in the session, on
# copies of those units with stand-in programs.
mkdir -p "$W/bin"
for u in waybar mako; do
    printf '#!/bin/sh\n' > "$W/bin/$u" && chmod +x "$W/bin/$u"
    printf '[Unit]\nPartOf=graphical-session.target\n[Service]\nExecStart=%s\n[Install]\nWantedBy=graphical-session.target\n' "$W/bin/$u" > "$W/units/$u.service"
    mkdir -p "$W/units/$u.service.d" && cp "$SS/systemd/stock-off.conf" "$W/units/$u.service.d/quasaros.conf"
done
grep -qx 'ConditionEnvironment=!XDG_SESSION_DESKTOP=quasaros' "$SS/systemd/stock-off.conf" && ok || bad "stock-off condition"
grep -q 'XDG_SESSION_DESKTOP=quasaros$' "$SS/bin/quasaros-session.in" && ok || bad "the session sets the name the drop-in tests"
m=$(cd "$W/units" && XDG_RUNTIME_DIR="$W/run" SYSTEMD_UNIT_PATH="$W/units:" systemd-analyze --user --man=no verify ./waybar.service ./mako.service 2>&1 | mine)
if [ -z "$m" ]; then ok; else bad "systemd-analyze verify (stock units with the drop-in) reports:"; echo "$m"; fi

# The greetd drop-in, on a copy of the system unit greetd ships, with a
# stand-in greetd.
mkdir -p "$W/sys/greetd.service.d" "$W/sbin"
printf '#!/bin/sh\n' > "$W/sbin/greetd" && chmod +x "$W/sbin/greetd"
printf '[Unit]\nDescription=Greeter daemon\n[Service]\nType=simple\nExecStart=greetd\n' > "$W/sys/greetd.service"
sed -e "s|@SBINDIR@|$W/sbin|g" -e "s|@SYSCONFDIR@|/etc|g" "$SS/greetd/quasaros.conf.in" > "$W/sys/greetd.service.d/quasaros.conf"
grep -qx "ExecStart=$W/sbin/greetd --config /etc/quasaros/greetd.toml" "$W/sys/greetd.service.d/quasaros.conf" && ok || bad "greetd drop-in ExecStart"
grep -qx 'ExecStart=' "$W/sys/greetd.service.d/quasaros.conf" && ok || bad "greetd drop-in resets ExecStart"
m=$( (cd "$W/sys" && SYSTEMD_UNIT_PATH="$W/sys:" systemd-analyze --man=no verify ./greetd.service 2>&1) |
    grep -v -e 'Operation not permitted' | mine)
if [ -z "$m" ]; then ok; else bad "systemd-analyze verify (greetd drop-in) reports:"; echo "$m"; fi

# Negative: a broken setting must be reported.
sed -i 's/^Type=oneshot/Type=oneshotx/' "$W/units/quasar-app-entries.service"
m=$(verify ./quasar-app-entries.service)
case $m in *oneshotx*) ok ;; *) bad "a broken Type= is not reported" ;; esac
# Negative: a misspelt condition in the stock-unit drop-in must be reported.
sed -i 's/^ConditionEnvironment=/ConditionEnvironmentx=/' "$W/units/waybar.service.d/quasaros.conf"
m=$(cd "$W/units" && XDG_RUNTIME_DIR="$W/run" SYSTEMD_UNIT_PATH="$W/units:" systemd-analyze --user --man=no verify ./waybar.service 2>&1 | mine)
case $m in *ConditionEnvironmentx*) ok ;; *) bad "a broken drop-in setting is not reported" ;; esac

echo "unit checks: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
