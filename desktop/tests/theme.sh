#!/bin/sh
# quasaros-theme tests: theme.sh THEME DATA WORKDIR.
#
# DATA is a built session data directory (xdg/dark, xdg/light). The
# session's programs are replaced by stand-ins on PATH that record their
# arguments, so the reloads can be checked without a session. Negative
# cases: bad arguments, no HOME, a variant that is not installed, a link
# path that is a real directory, a link pointing elsewhere, an unwritable
# state directory, a failing reload.
set -u
T=$1
D=$2
W=$3
pass=0
fail=0
case $T in /*) ;; *) T=$(pwd)/$T ;; esac
rm -rf "$W"
mkdir -p "$W/bin" "$W/home"
cd "$W" || exit 1
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

for p in labwc systemctl; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/calls"\nexit ${FAIL_%s:-0}\n' "$p" "$W" "$p" > "$W/bin/$p"
    chmod +x "$W/bin/$p"
done
L=$W/home/.local/state/quasaros/xdg

# t ARGS...: the tool with HOME=$W/home and the stand-ins first on PATH;
# RUNTIME=1 and LABWC=1 add a session's variables.
t() {
    env -i PATH="$W/bin:$PATH" HOME="$W/home" ${RUNTIME:+XDG_RUNTIME_DIR=/run/user/0} ${LABWC:+LABWC_PID=1} \
        ${XSTATE:+XDG_STATE_HOME=$XSTATE} ${FAIL_systemctl:+FAIL_systemctl=$FAIL_systemctl} "$T" --data "$D" "$@"
}
# expect NAME STATUS STREAM PATTERN -- ARGS...
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    : > calls
    t "$@" >out 2>err
    got=$?
    if [ "$got" -eq "$want" ] && grep -qF -- "$pattern" "$stream"; then ok; else
        bad "$name (status $got, want $want; want '$pattern' on std$stream)"
        sed 's/^/  out: /' out | head -5
        sed 's/^/  err: /' err | head -5
    fi
}
target_is() { # NAME VARIANT
    if [ "$(readlink "$L")" = "$D/xdg/$2" ]; then ok; else bad "$1: link is '$(readlink "$L")'"; fi
}

# ---- choosing ---------------------------------------------------------------------------

expect "nothing chosen" 0 out "dark (default; not chosen yet)" --
[ ! -e "$L" ] && [ ! -L "$L" ] && ok || bad "printing creates nothing"
expect "ensure" 0 out "dark" -- --ensure
target_is "ensure" dark
[ ! -s calls ] && ok || bad "--ensure reloads nothing"
expect "print" 0 out "dark" --
expect "light" 0 out "light" -- light
target_is "light" light
[ ! -s calls ] && ok || bad "no reload outside a session"
expect "ensure keeps a choice" 0 out "light" -- --ensure
target_is "ensure keeps a choice" light
expect "toggle" 0 out "dark" -- toggle
target_is "toggle" dark
expect "toggle back" 0 out "light" -- toggle
t -q dark >out 2>err
[ $? -eq 0 ] && [ ! -s out ] && ok || bad "-q prints nothing"
target_is "quiet" dark
ls -A "$W/home/.local/state/quasaros" | grep -qv '^xdg$' && bad "temporary files left" || ok

# ---- reloading a session ------------------------------------------------------------------

RUNTIME=1 LABWC=1 expect "in a session" 0 out "light" -- light
if grep -qx "labwc --reconfigure" calls && grep -qx "systemctl --user try-restart quasaros-panel.service quasaros-notifications.service quasaros-wallpaper.service quasaros-dock.service" calls; then ok; else
    bad "session reloads"; cat calls; fi
RUNTIME=1 LABWC=1 expect "--no-reload" 0 out "dark" -- --no-reload dark
[ ! -s calls ] && ok || bad "--no-reload reloads nothing"
RUNTIME=1 expect "no labwc" 0 out "light" -- light
grep -q labwc calls && bad "labwc called without LABWC_PID" || ok
FAIL_systemctl=1 RUNTIME=1 expect "failing reload" 0 err "warning: 'systemctl --user try-restart" -- dark
target_is "failing reload keeps the choice" dark
RUNTIME=1 LABWC=1 expect "same variant" 0 out "dark" -- dark
grep -q labwc calls && ok || bad "choosing the current variant still reloads"

# ---- XDG_STATE_HOME -----------------------------------------------------------------------

XSTATE=$W/state expect "XDG_STATE_HOME" 0 out "light" -- light
[ "$(readlink "$W/state/quasaros/xdg")" = "$D/xdg/light" ] && ok || bad "link under XDG_STATE_HOME"

# ---- errors -------------------------------------------------------------------------------

expect "unknown variant" 2 err "unknown variant 'blue'" -- blue
expect "two variants" 2 err "more than one variant" -- dark light
expect "ensure with a variant" 2 err "--ensure takes no variant" -- --ensure dark
expect "unknown option" 2 err "unknown option '--bogus'" -- --bogus
expect "help" 0 out "usage: quasaros-theme" -- --help
env -i PATH="$PATH" "$T" --data "$D" dark >out 2>err
[ $? -eq 2 ] && grep -qF "no absolute XDG_STATE_HOME or HOME" err && ok || bad "no HOME"
mkdir -p "$W/partial/xdg/dark"
env -i PATH="$PATH" HOME="$W/home" "$T" --data "$W/partial" light >out 2>err
[ $? -eq 5 ] && grep -qF "light is not installed" err && ok || { bad "variant not installed"; cat err; }
target_is "a missing variant changes nothing" dark
env -i PATH="$PATH" HOME="$W/home" "$T" --data "" dark >out 2>err
[ $? -eq 2 ] && ok || bad "empty --data"

# A link pointing somewhere else is shown, and replaced when choosing.
ln -sfn "$W/mine" "$L"
expect "custom link" 0 out "custom ($W/mine)" --
expect "custom link with ensure" 0 out "dark" -- --ensure
target_is "ensure replaces a broken or foreign link" dark
ln -sfn "$D/xdg/gone" "$L"
expect "broken link toggles from the default" 0 out "light" -- toggle

# A real directory where the link belongs is left alone.
rm "$L" && mkdir "$L"
expect "directory in the way" 6 err "is not a symbolic link" -- dark
[ -d "$L" ] && [ ! -L "$L" ] && ok || bad "the directory is kept"
rmdir "$L"

# An unwritable state directory (root can write anyway: a file in the way).
rm -rf "$W/home/.local/state"
mkdir -p "$W/home/.local" && touch "$W/home/.local/state"
expect "state is a file" 4 err "cannot read $W/home/.local/state/quasaros/xdg: Not a directory" -- dark

echo "theme tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
