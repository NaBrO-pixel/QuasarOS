#!/bin/sh
# tests/windows.sh QUASAROS_WINDOWS WORKDIR: desktop/wayland against a real
# compositor (docs/DESKTOP.md D7a). Starts labwc headless (wlroots'
# headless backend, pixman renderer), opens foot windows with known app
# IDs, and checks quasaros-windows' list, activation and closing, and its
# failures: no display, bad usage, no or several matching windows, a
# window that closes while a request waits, and the compositor going away.
#
# Needs labwc and foot (Debian: labwc, foot), which are not build
# dependencies: `make test-windows` runs this, `make test` does not.
# Not covered here: a compositor without wlr-foreign-toplevel-management
# (the unit tests cover finding the global).
set -u
P=$1 W=$2
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
for t in labwc foot; do
    command -v $t >/dev/null 2>&1 || { echo "windows tests: $t is not installed"; exit 2; }
done
rm -rf "$W"
mkdir -p "$W/run" "$W/home"
chmod 700 "$W/run"
export XDG_RUNTIME_DIR="$W/run" HOME="$W/home" LC_ALL=C.UTF-8
unset WAYLAND_DISPLAY DISPLAY

# expect NAME STATUS STREAM PATTERN -- ARGS...
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    "$P" "$@" >"$W/out" 2>"$W/err"
    got=$?
    if [ "$got" -eq "$want" ] && { [ -z "$pattern" ] || grep -qE -- "$pattern" "$W/$stream"; }; then ok; else
        bad "$name (status $got, want $want; want /$pattern/ on std$stream)"
        sed 's/^/  out: /' "$W/out" | head -6
        sed 's/^/  err: /' "$W/err" | head -4
    fi
}
# until N CMD...: CMD succeeds within N tenths of a second.
until_() {
    n=$1
    shift
    while [ "$n" -gt 0 ]; do
        "$@" >/dev/null 2>&1 && return 0
        sleep 0.1
        n=$((n - 1))
    done
    return 1
}
listed() { "$P" --list 2>/dev/null | grep -qE "$1"; }
count() { "$P" --list 2>/dev/null | grep -cE "$1"; }
TAB=$(printf '\t')

# ---- without a compositor ---------------------------------------------------------------

expect "help" 0 out "^usage: quasaros-windows --list" -- --help
expect "no option" 2 err "an option is needed" --
expect "unknown option" 2 err "unknown option: --bogus" -- --bogus
expect "--list with an argument" 2 err "--list takes no arguments" -- --list x
expect "--watch without SECONDS" 2 err "--watch needs SECONDS" -- --watch
expect "--watch with a word" 2 err "--watch needs SECONDS" -- --watch soon
expect "--watch too long" 2 err "--watch needs SECONDS" -- --watch 3601
expect "--activate alone" 2 err "a TARGET is needed" -- --activate
expect "an empty target" 2 err "the TARGET is empty" -- --activate ""
expect "--after without SECONDS" 2 err "an option needs SECONDS" -- --activate x --after
expect "--after with a word" 2 err "SECONDS must be 0 to 3600" -- --activate x --after soon
expect "--wait is for --close" 2 err "unknown option: --wait" -- --activate x --wait 1
expect "no display" 3 err "no Wayland display" -- --list
WAYLAND_DISPLAY=nothing-here expect "a display that is not there" 3 err "no Wayland display" -- --list

# ---- labwc ------------------------------------------------------------------------------

mkdir -p "$W/home/.config/labwc"
printf '<?xml version="1.0"?>\n<labwc_config><core><decoration>server</decoration></core></labwc_config>\n' \
    > "$W/home/.config/labwc/rc.xml"
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_HEADLESS_OUTPUTS=1 WLR_LIBINPUT_NO_DEVICES=1 \
    labwc >"$W/labwc.log" 2>&1 &
LABWC=$!
until_ 100 sh -c "ls '$W/run' | grep -q '^wayland-[0-9]*\$'" || { echo "labwc did not start"; cat "$W/labwc.log"; exit 1; }
export WAYLAND_DISPLAY=$(ls "$W/run" | grep '^wayland-[0-9]*$' | head -1)

expect "an empty list" 0 out "" -- --list
[ ! -s "$W/out" ] && ok || bad "no windows, no lines"

foot --app-id test.one --title One >/dev/null 2>&1 &
ONE=$!
until_ 100 listed "${TAB}test.one${TAB}" && ok || bad "the first window is listed"
foot --app-id test.two --title "Two" >/dev/null 2>&1 &
TWO=$!
until_ 100 listed "${TAB}test.two${TAB}" && ok || bad "the second window is listed"
expect "list" 0 out "^[0-9]+${TAB}test\.one${TAB}[a-z,-]+${TAB}One\$" -- --list
grep -qE "^[0-9]+${TAB}test\.two${TAB}[a-z,-]+${TAB}Two\$" "$W/out" && ok || bad "list: the second window's line"
[ "$(wc -l < "$W/out")" -eq 2 ] && ok || bad "list: two lines"

expect "activate the first" 0 out "^activated test.one\$" -- --activate test.one
expect "the first is active" 0 out "${TAB}test\.one${TAB}([a-z]+,)*activated" -- --list
grep -E "${TAB}test\.two${TAB}" "$W/out" | grep -q activated && bad "only one window is active" || ok
expect "activate the second" 0 out "^activated test.two\$" -- --activate test.two
expect "the second is active" 0 out "${TAB}test\.two${TAB}([a-z]+,)*activated" -- --list
grep -E "${TAB}test\.one${TAB}" "$W/out" | grep -q activated && bad "the first is no longer active" || ok
expect "activate a window nobody has" 1 err "no window matches test.none" -- --activate test.none
expect "close a window nobody has" 1 err "no window matches test.none" -- --close test.none
expect "an app ID must match whole" 1 err "no window matches test" -- --activate test

# Two windows with one app ID.
foot --app-id test.two --title "Two again" >/dev/null 2>&1 &
TWO2=$!
until_ 100 sh -c "[ \$('$P' --list | grep -c '${TAB}test.two${TAB}') -eq 2 ]" && ok || bad "a second test.two window is listed"
expect "two windows match" 4 err "2 windows have the app ID test.two" -- --activate test.two
kill $TWO2
until_ 100 sh -c "[ \$('$P' --list | grep -c '${TAB}test.two${TAB}') -eq 1 ]" && ok || bad "a killed window leaves the list"

# Windows coming and going, seen by --watch.
"$P" --watch 6 >"$W/watch" 2>"$W/watch.err" &
WATCH=$!
sleep 1
foot --app-id test.three --title Three >/dev/null 2>&1 &
THREE=$!
until_ 100 listed "${TAB}test.three${TAB}" && ok || bad "the third window is listed"
expect "close" 0 out "^closed test.three\$" -- --close test.three
until_ 50 sh -c "! kill -0 $THREE" && ok || bad "foot ended after the close"
wait $WATCH && ok || bad "--watch ended with status $?"
grep -qE "^new${TAB}[0-9]+${TAB}test\.three${TAB}.*${TAB}Three\$" "$W/watch" && ok || { bad "--watch saw the window come"; cat "$W/watch"; }
grep -qE "^closed${TAB}[0-9]+${TAB}test\.three${TAB}" "$W/watch" && ok || { bad "--watch saw the window go"; cat "$W/watch"; }
grep -q "test.one" "$W/watch" && bad "--watch reports windows that were there before" || ok

# A window that closes while a request waits (--after: the request goes
# out without the events having been read). The client must notice, and
# the compositor must not count it as a protocol error.
"$P" --activate test.one --after 3 >"$W/late" 2>"$W/late.err" &
LATE=$!
sleep 1
kill $ONE
wait $LATE
st=$?
[ "$st" -eq 1 ] && grep -q "test.one closed before it could be activated" "$W/late.err" && ok ||
    { bad "activating a window that closed meanwhile (status $st)"; cat "$W/late" "$W/late.err"; }
grep -q "connection failed" "$W/late.err" && bad "a request on a closed window broke the connection" || ok
"$P" --close test.two --after 3 >"$W/late" 2>"$W/late.err" &
LATE=$!
sleep 1
kill $TWO
wait $LATE
st=$?
[ "$st" -eq 0 ] && grep -q "^closed test.two\$" "$W/late" && ok ||
    { bad "closing a window that closed meanwhile (status $st)"; cat "$W/late" "$W/late.err"; }
expect "the list is empty again" 0 out "" -- --list
[ ! -s "$W/out" ] && ok || { bad "no windows are left"; cat "$W/out"; }

# The compositor goes away while --watch reads.
"$P" --watch 20 >"$W/watch" 2>"$W/watch.err" &
WATCH=$!
sleep 1
kill $LABWC
wait $LABWC 2>/dev/null
wait $WATCH
st=$?
[ "$st" -eq 5 ] && grep -q "the connection failed" "$W/watch.err" && ok ||
    { bad "the compositor went away (status $st)"; cat "$W/watch.err"; }

echo "windows tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
