#!/bin/sh
# tests/dock.sh QUASAROS_DOCK QUASAROS_WINDOWS WORKDIR: QuasarOS Dock
# against a real compositor (docs/DESKTOP.md D7b). Starts labwc headless,
# with test applications only (desktop entries in a private
# XDG_DATA_HOME, XDG_DATA_DIRS empty), and checks:
#   - the pinned list: the default from XDG_CONFIG_DIRS, --pin and
#     --unpin writing the user's file, refused IDs, skipped lines;
#   - the items: pinned applications, windows joined to them by
#     StartupWMClass or file ID (ignoring case), others after them;
#   - clicks: start, activate, minimise, show again, the next window,
#     a middle click starting again, nothing for unknown windows;
#   - the dock window: it starts, is not one of the compositor's windows
#     (a layer-shell surface), follows the pinned list, and a second start
#     leaves it alone;
#   - failures: usage, no display, no such item.
# quasaros-windows (desktop/wayland's test client) checks the windows'
# states independently.
#
# Needs labwc, foot and dbus-run-session (Debian: labwc, foot, dbus-bin),
# which are not build dependencies: `make test-windows` runs this.
# Not covered here: what the window looks like (harness screenshots) and
# clicks with a pointer on its buttons (no pointer tool in the harness).
set -u
P=$1 WIN=$2 W=$3
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
for t in labwc foot dbus-run-session; do
    command -v $t >/dev/null 2>&1 || { echo "dock tests: $t is not installed"; exit 2; }
done
rm -rf "$W"
mkdir -p "$W/run" "$W/home" "$W/data/applications" "$W/sysdata" "$W/config" "$W/etc/quasaros"
chmod 700 "$W/run"
export XDG_RUNTIME_DIR="$W/run" HOME="$W/home" LC_ALL=C.UTF-8
export XDG_DATA_HOME="$W/data" XDG_DATA_DIRS="$W/sysdata" XDG_CONFIG_HOME="$W/config" XDG_CONFIG_DIRS="$W/etc"
unset WAYLAND_DISPLAY DISPLAY

# Test One is matched by its StartupWMClass, Test Two by its file ID.
cat > "$W/data/applications/test-one.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Test One
Exec=foot --app-id test.one --title One
StartupWMClass=test.one
EOF
cat > "$W/data/applications/test.two.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Test Two
Exec=foot --app-id test.two --title Two
EOF

# expect NAME STATUS STREAM PATTERN -- ARGS...
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    "$P" "$@" >"$W/out" 2>"$W/err"
    got=$?
    if [ "$got" -eq "$want" ] && { [ -z "$pattern" ] || grep -qE -- "$pattern" "$W/$stream"; }; then ok; else
        bad "$name (status $got, want $want; want /$pattern/ on std$stream)"
        sed 's/^/  out: /' "$W/out" | head -8
        sed 's/^/  err: /' "$W/err" | head -4
    fi
}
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
TAB=$(printf '\t')
item() { "$P" --items 2>/dev/null | grep -E "^$1${TAB}"; }

# ---- usage ---------------------------------------------------------------------------------

expect "help" 0 out "^usage: quasaros-dock\$" -- --help
expect "unknown option" 2 err "unknown option: --bogus" -- --bogus
expect "--items with an argument" 2 err "--items takes no arguments" -- --items x
expect "--pins with an argument" 2 err "--pins takes no arguments" -- --pins x
expect "--click alone" 2 err "--click needs TARGET" -- --click
expect "--click with a stray option" 2 err "takes only --middle" -- --click 1 --bogus
expect "--click with too much" 2 err "too many arguments" -- --click 1 --middle x
expect "--pin alone" 2 err "--pin needs one ID" -- --pin
expect "--unpin with two" 2 err "--unpin needs one ID" -- --unpin a.desktop b.desktop

# ---- the pinned list --------------------------------------------------------------------------

expect "no pinned list" 0 out "" -- --pins
[ ! -s "$W/out" ] && ok || bad "no pinned list: nothing pinned"
printf '# the system default\ntest-one.desktop\n' > "$W/etc/quasaros/dock"
expect "the default list" 0 out "^test-one\.desktop\$" -- --pins
expect "pin something not an ID" 1 err "not an application ID: foot" -- --pin foot
expect "pin a path" 1 err "not an application ID" -- --pin ../x.desktop
expect "pin an ID nobody has" 1 err "no application has the ID nothing.desktop" -- --pin nothing.desktop
[ ! -e "$W/config/quasaros/dock" ] && ok || bad "refused pins write nothing"
expect "pin" 0 out "^pinned test\.two\.desktop\$" -- --pin test.two.desktop
[ "$(grep -v '^#' "$W/config/quasaros/dock" | tr '\n' ' ')" = "test-one.desktop test.two.desktop " ] && ok ||
    { bad "the user's list starts from the default"; cat "$W/config/quasaros/dock"; }
expect "pin again" 0 out "already pinned" -- --pin test.two.desktop
expect "unpin" 0 out "^unpinned test-one\.desktop\$" -- --unpin test-one.desktop
expect "unpin again" 1 err "test-one.desktop is not pinned" -- --unpin test-one.desktop
expect "pin at the end" 0 out "^pinned test-one\.desktop\$" -- --pin test-one.desktop
expect "the user's list" 0 out "" -- --pins
[ "$(tr '\n' ' ' < "$W/out")" = "test.two.desktop test-one.desktop " ] && ok || { bad "order after unpin and pin"; cat "$W/out"; }
printf 'other.desktop\n' > "$W/etc/quasaros/dock"
expect "the user's list wins over the default" 0 out "^test\.two\.desktop\$" -- --pins
grep -q other "$W/out" && bad "the default is not read while the user has a list" || ok
cp "$W/config/quasaros/dock" "$W/dock.good"
printf 'not an id\n' >> "$W/config/quasaros/dock"
expect "a bad line is skipped" 0 err "1 lines of .*/config/quasaros/dock are not application IDs" -- --pins
cp "$W/dock.good" "$W/config/quasaros/dock"

# ---- without a compositor -----------------------------------------------------------------------

expect "items without a display" 3 err "no Wayland display" -- --items
expect "click without a display" 3 err "no Wayland display" -- --click 1

# ---- labwc ----------------------------------------------------------------------------------------

mkdir -p "$W/home/.config/labwc"
printf '<?xml version="1.0"?>\n<labwc_config><core><decoration>server</decoration></core></labwc_config>\n' \
    > "$W/home/.config/labwc/rc.xml"
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_HEADLESS_OUTPUTS=1 WLR_LIBINPUT_NO_DEVICES=1 \
    labwc >"$W/labwc.log" 2>&1 &
LABWC=$!
until_ 100 sh -c "ls '$W/run' | grep -q '^wayland-[0-9]*\$'" || { echo "labwc did not start"; cat "$W/labwc.log"; exit 1; }
export WAYLAND_DISPLAY=$(ls "$W/run" | grep '^wayland-[0-9]*$' | head -1)

expect "pinned items" 0 out "^1${TAB}test\.two\.desktop${TAB}test\.two${TAB}pinned${TAB}-${TAB}Test Two\$" -- --items
grep -qE "^2${TAB}test-one\.desktop${TAB}test\.one${TAB}pinned${TAB}-${TAB}Test One\$" "$W/out" && ok || bad "the second pinned item"
[ "$(wc -l < "$W/out")" -eq 2 ] && ok || bad "two items"

# A click on a pinned application without windows starts it.
expect "click starts" 0 out "^start test-one\.desktop\$" -- --click test-one.desktop
until_ 100 sh -c "'$P' --items | grep -qE '^2${TAB}test-one.desktop${TAB}test.one${TAB}pinned,running'" && ok ||
    { bad "the started window joins its item (StartupWMClass)"; "$P" --items; }

# Windows of other app IDs: one matching a file ID in another case, one
# that no application stands for.
foot --app-id Test.Two --title Two >/dev/null 2>&1 &
until_ 100 sh -c "'$P' --items | grep -qE '^1${TAB}test.two.desktop${TAB}test.two${TAB}pinned,running'" && ok ||
    { bad "a window joins by file ID, ignoring case"; "$P" --items; }
foot --app-id test.free --title Free >/dev/null 2>&1 &
FREE=$!
until_ 100 sh -c "'$P' --items | grep -qE '^3${TAB}-${TAB}test.free${TAB}running[a-z,]*${TAB}[0-9]+${TAB}Free\$'" && ok ||
    { bad "an unknown app ID comes after the pinned items"; "$P" --items; }

# Window IDs hold for one connection, so windows are told apart by title.
state_of() { "$WIN" --list 2>/dev/null | awk -F "$TAB" -v t="$1" '$4 == t { print $3 }'; }
is_state() { "$WIN" --list 2>/dev/null | awk -F "$TAB" -v t="$1" '$4 == t { print $3 }' | grep -q "$2"; }
W2="activate${TAB}[0-9]+${TAB}Test\.Two${TAB}[a-z,-]+${TAB}Two\$"

# Activate, minimise, show again.
expect "click activates" 0 out "^$W2" -- --click 1
until_ 50 sh -c "'$P' --items | grep -qE '^1${TAB}.*pinned,running,active'" && ok || bad "the item is active"
until_ 50 is_state Two activated && ok || bad "the window is active ($(state_of Two))"
expect "click minimises the active window" 0 out "^minimize${TAB}[0-9]+${TAB}Test\.Two${TAB}" -- --click 1
until_ 50 is_state Two minimized && ok || bad "the window is minimised ($(state_of Two))"
expect "click shows it again" 0 out "^$W2" -- --click 1
until_ 50 is_state Two activated && ok || bad "the window is active again ($(state_of Two))"
is_state Two minimized && bad "the window is no longer minimised" || ok

# Two windows of one application: the one active last, then the next.
foot --app-id test.one --title "One again" >/dev/null 2>&1 &
until_ 100 sh -c "'$P' --items | grep -qE '^2${TAB}test-one.desktop${TAB}test.one${TAB}[a-z,]*running[a-z,]*${TAB}[0-9]+,[0-9]+${TAB}'" && ok ||
    { bad "a second window joins the item"; "$P" --items; }
"$WIN" --activate test.free >/dev/null 2>&1
until_ 50 is_state Free activated && ok || bad "another application is active"
expect "click activates the window active last" 0 out "^activate${TAB}.*${TAB}One again\$" -- --click 2
until_ 50 is_state "One again" activated && ok || bad "One again is active"
expect "click on the active application: the next window" 0 out "^activate${TAB}.*${TAB}One\$" -- --click 2
until_ 50 is_state One activated && ok || bad "One is active"
expect "and round again" 0 out "^activate${TAB}.*${TAB}One again\$" -- --click test.one

# A middle click starts the application again.
expect "middle click starts again" 0 out "^start test-one\.desktop\$" -- --click 2 --middle
until_ 100 sh -c "'$P' --items | grep -qE '^2${TAB}.*${TAB}[0-9]+,[0-9]+,[0-9]+${TAB}'" && ok || bad "a third window"

# Windows no application stands for: activated, never started.
expect "click on an unknown app's window" 0 out "^activate${TAB}[0-9]+${TAB}test\.free${TAB}" -- --click test.free
expect "middle click on it does nothing" 1 err "No application stands for these windows" -- --click test.free --middle
expect "no such item" 1 err "no item is 9" -- --click 9
expect "no such ID" 1 err "no item is nothing.desktop" -- --click nothing.desktop
expect "names are not targets" 1 err "no item is Test One" -- --click "Test One"

# An unpinned item goes when its last window does.
kill $FREE
until_ 100 sh -c "! '$P' --items | grep -q test.free" && ok || bad "the unknown app's item goes with its window"

# ---- the window ------------------------------------------------------------------------------

GTK_A11Y=none dbus-run-session -- sh -c "
    '$P' >'$W/dock.log' 2>&1 &
    D=\$!
    sleep 3
    kill -0 \$D && echo alive >'$W/dock.alive'
    '$WIN' --list >'$W/dock.windows' 2>&1
    '$P' --pin test.two.desktop >/dev/null 2>&1
    '$P' --unpin test.two.desktop >'$W/dock.unpin' 2>&1
    sleep 1
    kill -0 \$D && echo alive >>'$W/dock.alive'
    timeout 10 '$P' >'$W/dock.second' 2>&1
    echo \$? >'$W/dock.second.status'
    kill -0 \$D && echo alive >>'$W/dock.alive'
    kill \$D
" 2>"$W/dbus.log"
[ "$(grep -c alive "$W/dock.alive" 2>/dev/null)" = 3 ] && ok || { bad "the dock runs throughout"; cat "$W/dock.log"; }
grep -qi dock "$W/dock.windows" && bad "the dock is not a window in the compositor's list" || ok
grep -q "^unpinned test.two.desktop" "$W/dock.unpin" && ok || bad "unpinned while the dock runs"
[ "$(cat "$W/dock.second.status")" = 0 ] && ok || bad "a second start returns at once with 0"
grep -qE "CRITICAL|WARNING|failed" "$W/dock.log" && { bad "the dock wrote warnings"; cat "$W/dock.log"; } || ok

kill $LABWC
wait $LABWC 2>/dev/null
expect "items after the compositor went" 3 err "no Wayland display" -- --items

echo "dock tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
