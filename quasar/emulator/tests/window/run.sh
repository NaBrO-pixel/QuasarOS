#!/bin/sh
# AppKit on the desktop (docs/APPKIT.md A5): Quasar programs with windows
# under a headless labwc, driven through the compositor.
#
# Usage: run.sh QUASAR SDK WORK
#
# Without a display, or without GTK, the programs stop with status 5 and
# say why (checked first, with no compositor). The rest needs labwc,
# wtype, wlrctl, grim, wl-clipboard and python3 (the package's test
# Build-Depends); without one of them those checks are skipped and the
# skip is printed. labwc runs with wlroots' headless backend and its pixman
# renderer, and GTK with its cairo renderer (GSK_RENDERER=cairo: GTK's GL
# renderers need a GPU the headless compositor does not have).
#
# wtype types through a virtual keyboard with its own keymap, so the key
# codes the programs see are that keymap's, not a PC keyboard's; the
# checks look at characters and modifier flags, and tests/unit checks the
# key code table. The first key of each wtype run reaches the program as
# a key up only (the keyboard's focus arrives with it), so each run
# starts with a key the checks ignore.
set -u
Q=$1
SDK=$2
W=$3
HERE=$(cd "$(dirname "$0")" && pwd)
P=$HERE/programs
pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() {
    fail=$((fail + 1))
    echo "FAIL: $*"
}
# has NAME FILE TEXT: FILE has a line containing TEXT.
has() {
    if grep -aqF -- "$3" "$2"; then ok; else
        bad "$1: no line with '$3' in $(basename "$2")"
        sed 's/^/  | /' "$2" | head -40
    fi
}
hasnt() {
    if grep -aqF -- "$3" "$2"; then bad "$1: a line with '$3' in $(basename "$2")"; else ok; fi
}
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1
CC="$SDK/bin/quasar-cc"
for prog in window input clip sheet filedialog; do
    if "$CC" -fobjc-arc -fobjc-exceptions -framework AppKit -framework CoreText -framework CoreGraphics -framework Foundation \
        -framework CoreFoundation -lobjc "$P/$prog.m" -o "$prog" 2>build.err; then ok; else
        bad "build $prog"
        sed 's/^/  | /' build.err
    fi
done

# ---- without a display ----------------------------------------------------------------------
env -u WAYLAND_DISPLAY -u DISPLAY -u QUASAR_APPKIT_BACKEND "$Q" run ./window >out.txt 2>err.txt
st=$?
if [ "$st" = 5 ]; then ok; else bad "no display: status $st, want 5"; fi
has "no display" err.txt "AppKit: no display: GTK could not connect"
has "no display" err.txt "QUASAR_APPKIT_BACKEND=offscreen"
hasnt "no display: the program did not run on" out.txt "screen"
env -u WAYLAND_DISPLAY -u DISPLAY QUASAR_GTK_LIBRARY=/nonexistent/libgtk-4.so.1 "$Q" run ./window >out.txt 2>err.txt
st=$?
if [ "$st" = 5 ]; then ok; else bad "no GTK: status $st, want 5"; fi
has "no GTK" err.txt "GTK 4 (libgtk-4.so.1, or QUASAR_GTK_LIBRARY) could not be loaded"
env -u WAYLAND_DISPLAY -u DISPLAY QUASAR_APPKIT_BACKEND=other "$Q" run ./window >out.txt 2>err.txt
st=$?
has "an unknown backend" err.txt "QUASAR_APPKIT_BACKEND=other is not gtk or offscreen; using gtk"
if [ "$st" = 5 ]; then ok; else bad "an unknown backend: status $st, want 5"; fi
# The offscreen backend needs no display: the snapshots the desktop's
# screen dumps are compared with.
for prog in window input; do
    env -u WAYLAND_DISPLAY -u DISPLAY QUASAR_APPKIT_SCRIPT="$P/$prog.script" QUASAR_SNAPSHOT_DIR="$W" "$Q" run "./$prog" >"$prog-offscreen.txt" 2>&1
    st=$?
    if [ "$st" = 0 ] && [ -s "$prog.png" ]; then ok; else bad "$prog offscreen: status $st, snapshot $(ls "$prog.png" 2>&1)"; fi
done
if [ -s window-changed.png ] && ! cmp -s window.png window-changed.png; then ok; else bad "window offscreen: no changed snapshot"; fi
has "offscreen screen" window-offscreen.txt "screen 1440x900, appearance NSAppearanceNameAqua"

# ---- under labwc --------------------------------------------------------------------------
missing=""
for t in labwc wtype wlrctl grim wl-copy wl-paste python3; do
    command -v "$t" >/dev/null 2>&1 || missing="$missing $t"
done
if [ -n "$missing" ]; then
    echo "note: not found:$missing; the desktop checks are skipped"
    echo "window tests: $pass passed, $fail failed (desktop checks skipped)"
    [ "$fail" = 0 ]
    exit
fi
export XDG_RUNTIME_DIR="$W/xdg"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 GSK_RENDERER=cairo
unset WAYLAND_DISPLAY DISPLAY QUASAR_APPKIT_BACKEND QUASAR_APPKIT_SCRIPT QUASAR_APPEARANCE QUASAR_COMMAND_KEY
export XDG_STATE_HOME="$W/state" LC_ALL=C.UTF-8
labwc >labwc.log 2>&1 &
LABWC=$!
i=0
while [ ! -S "$XDG_RUNTIME_DIR/wayland-0" ] && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
done
export WAYLAND_DISPLAY=wayland-0
cleanup() {
    kill "$LABWC" 2>/dev/null
    wait "$LABWC" 2>/dev/null
}
trap cleanup EXIT
if [ -S "$XDG_RUNTIME_DIR/wayland-0" ]; then ok; else
    bad "labwc did not start"
    sed 's/^/  | /' labwc.log | tail -20
    exit 1
fi
# wait_line FILE TEXT: up to 10 seconds for a line.
wait_line() {
    n=0
    while ! grep -aqF -- "$2" "$1" 2>/dev/null && [ "$n" -lt 100 ]; do
        sleep 0.1
        n=$((n + 1))
    done
}
# wait_exit PID NAME: up to 10 seconds for a program that should end;
# its status, or a failure if it is still running (then it is killed).
wait_exit() {
    n=0
    while kill -0 "$1" 2>/dev/null && [ "$n" -lt 100 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    if kill -0 "$1" 2>/dev/null; then
        bad "$2: still running"
        kill "$1"
    fi
    wait "$1"
}
# state TITLE STATE: the compositor has a toplevel TITLE in STATE.
state() {
    if wlrctl toplevel find title:"$1" state:"$2" >/dev/null 2>&1; then ok; else bad "the compositor does not see '$1' $2"; fi
}
# wait_toplevel TEXT: up to 10 seconds for wlrctl's list to show it.
wait_toplevel() {
    n=0
    while ! wlrctl toplevel list 2>/dev/null | grep -qF -- "$1" && [ "$n" -lt 100 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    if wlrctl toplevel list 2>/dev/null | grep -qF -- "$1"; then ok; else
        bad "the compositor lists no '$1'"
        wlrctl toplevel list 2>&1 | sed 's/^/  | /'
    fi
}

# -- a window: listed, drawn, renamed, resized both ways, full screen,
# -- minimized, closed (refused once)
"$Q" run ./window >window.txt 2>window.err &
APP=$!
wait_toplevel "window: Quasar window test"
wait_line window.txt "key window"
sleep 0.5
grim screen.png
if python3 "$HERE/find.py" screen.png window.png >find.txt 2>&1; then ok; else
    bad "the window on the screen is not the offscreen snapshot: $(cat find.txt)"
    cp screen.png screen-failed.png
fi
has "listed" window.txt "screen 1280x720, appearance NSAppearanceNameAqua"
wlrctl toplevel focus title:"Quasar window test"
sleep 0.2
# Drawing without a resize reaches the screen.
wtype -d 50 x c
wait_line window.txt "changed"
sleep 0.5
grim screen1.png
if python3 "$HERE/find.py" screen1.png window-changed.png >find.txt 2>&1; then ok; else
    bad "the redrawn window on the screen is not the offscreen snapshot: $(cat find.txt)"
    cp screen1.png screen1-failed.png
fi
wtype -d 50 x t
wait_toplevel "window: Renamed window"
has "title" window.txt "title: Renamed window"
wtype -d 50 x s
wait_line window.txt "resized: content 400x250"
has "setContentSize" window.txt "resized: content 400x250"
sleep 0.3
grim screen2.png
wlrctl toplevel maximize title:"Renamed window"
wait_line window.txt "resized: content 1280x"
has "maximized by the compositor" window.txt "resized: content 1280x"
# The compositor's resize keeps the frame's top edge (AD-7).
tops=$(grep -a "^resized: content" window.txt | sed 's/.*, top //' | head -3 | tr '\n' ' ')
set -- $tops
if [ "$#" -ge 2 ] && [ "$1" = "$2" ]; then ok; else bad "the top edge moved on the compositor's resize: $tops"; fi
wtype -d 50 x f
wait_line window.txt "resized: content 1280x720"
sleep 0.3
state "Renamed window" fullscreen
has "full screen" window.txt "entered full screen: 1"
has "full screen size" window.txt "resized: content 1280x720"
wtype -d 50 x g
wait_line window.txt "left full screen"
has "full screen left" window.txt "left full screen"
sleep 0.3
state "Renamed window" unfullscreen
# Leaving full screen restores the frame it had (maximized: 1280x694),
# by the time the notification is posted.
has "the frame before full screen restored" window.txt "left full screen: content 1280x694"
wtype -d 50 x m
wait_line window.txt "miniaturized 1"
sleep 0.3
state "Renamed window" minimized
wait_line window.txt "deminiaturized"
sleep 0.3
state "Renamed window" unminimized
has "miniaturize" window.txt "miniaturized 1, visible 0"
has "miniaturize notification" window.txt "notified: miniaturize"
has "deminiaturize" window.txt "deminiaturized: miniaturized 0, visible 1"
wlrctl toplevel close title:"Renamed window"
wait_line window.txt "close request 1"
has "close refused" window.txt "close request 1: refused"
sleep 0.3
wlrctl toplevel close title:"Renamed window"
wait_line window.txt "terminating"
has "close allowed" window.txt "close request 2: allowed"
has "closed" window.txt "will close"
has "the last window closed ends the program" window.txt "terminating"
wait_exit "$APP" window
st=$?
if [ "$st" = 0 ]; then ok; else bad "window: status $st"; fi

# -- input
run_input() {
    "$Q" run ./input >"$1" 2>input.err &
    APP=$!
    wait_toplevel "input: Quasar input test"
    wait_line "$1" "ready"
    sleep 0.3
}
run_input input.txt
grim screen3.png
python3 "$HERE/find.py" screen3.png input.png >find.txt 2>&1
set -- $(cat find.txt)
if [ "${1:-}" = found ]; then
    ok
    X=$3
    Y=$4
else
    bad "the input window is not on the screen: $(cat find.txt)"
    X=0
    Y=0
fi
wlrctl toplevel focus title:"Quasar input test"
sleep 0.2
wtype -d 60 x a
wtype -d 60 x B
wtype -d 60 x -M shift b -m shift
wtype -d 60 x -k Left -k F5 -k Return -k BackSpace -k Tab -k Escape -k Delete
wtype -d 60 x é
wtype -d 60 x -M ctrl c -m ctrl
wtype -d 60 x -k dead_acute e
# Compose: a key inside a sequence is a key down without characters,
# the sequence's last key gives its character.
wtype -d 60 x -k Multi_key a e
# Command keys go to the program, not the input method. (GTK's simple
# input method passes them on too, so this only shows the key arrives;
# an input method such as IBus could take it.)
wtype -d 60 x -M ctrl -M shift u -m shift -m ctrl
# A key held down repeats (GTK repeats it at the compositor's rate).
wtype -d 60 x -P w -s 1200 -p w
sleep 0.5
has "a" input.txt "key down [0061] ignoring [0061]"
has "B" input.txt "key down [0042] ignoring [0042]"
has "shift flag" input.txt "mods 0x2 repeat 0"
has "left" input.txt "key down [F702] ignoring [F702]"
has "left flags" input.txt "mods 0xa0"
has "F5" input.txt "key down [F708] ignoring [F708]"
has "Return" input.txt "key down [000D]"
has "BackSpace" input.txt "key down [007F]"
has "Tab" input.txt "key down [0009]"
has "Escape" input.txt "key down [001B]"
has "Delete" input.txt "key down [F728]"
has "é" input.txt "key down [00E9] ignoring [00E9]"
has "Ctrl is Command" input.txt "key down [0063] ignoring [0063] code"
has "Ctrl is Command (flags)" input.txt "flags changed code 59 mods 0x10"
has "a dead key" input.txt "key down [] ignoring"
has "compose: inside the sequence" input.txt "key down [] ignoring [0061]"
has "compose: the result" input.txt "key down [00E6]"
# (wtype's keymap has one level: Shift does not make the letter capital.)
if grep -aF "key down [0075] ignoring [0075]" input.txt | grep -qF "mods 0x12"; then ok; else bad "Command+Shift+U did not reach the program"; fi
has "first press" input.txt "key down [0077] ignoring [0077]"
if grep -aF "key down [0077]" input.txt | grep -qF "repeat 1"; then ok; else bad "no repeated key down"; fi
has "the dead key's letter" input.txt "key down [00E9] ignoring [0065]"
# The pointer: from the top left of the screen to points of the view
# (flipped: y down from its top left).
wlrctl pointer move -5000 -5000
wlrctl pointer move $((X + 30)) $((Y + 40))
sleep 0.2
wlrctl pointer click left
sleep 0.6
wlrctl pointer click left
wlrctl pointer click left
sleep 0.6
wlrctl pointer click right
wlrctl pointer click middle
wlrctl pointer scroll 10 0
sleep 0.5
has "left click" input.txt "left down at (30, 40) clicks 1 button 0"
has "left up" input.txt "left up at (30, 40) clicks 1 button 0"
has "double click" input.txt "left down at (30, 40) clicks 2 button 0"
has "right click" input.txt "right down at (30, 40) clicks 1 button 1"
has "middle click" input.txt "other down at (30, 40) clicks 1 button 2"
has "scroll" input.txt "scroll dx 0.0 dy -10.0 precise 1"
has "cursor" input.txt "cursor is the I-beam 1"
wtype -d 60 x -M ctrl q -m ctrl
wait_line input.txt "terminating"
has "Command+Q" input.txt "terminating"
wait_exit "$APP" input
# Super as Command (AD-9 (b)): Ctrl is Control.
QUASAR_COMMAND_KEY=super run_input input2.txt
wlrctl toplevel focus title:"Quasar input test"
sleep 0.2
wtype -d 60 x -M ctrl c -m ctrl
sleep 0.5
has "Ctrl is Control" input2.txt "key down [0003] ignoring [0063]"
has "Ctrl is Control (flags)" input2.txt "mods 0x4 repeat 0"
kill "$APP"
wait "$APP" 2>/dev/null

# -- a sheet answered with Escape, then a modal alert with Return (A8)
"$Q" run ./sheet >sheet.txt 2>sheet.err &
APP=$!
wait_toplevel "Quasar sheet test"
wait_toplevel "Quasar sheet"
wait_line sheet.txt "sheet shown"
has "the sheet is key, the window main" sheet.txt "sheet shown: key it 1, main the window 1"
wlrctl toplevel focus title:"Quasar sheet"
sleep 0.3
wtype -d 60 x -k Escape
wait_line sheet.txt "sheet ended"
has "the sheet's Cancel (Escape)" sheet.txt "sheet ended 1001, key the window 1"
wait_toplevel "Quasar alert"
wlrctl toplevel focus title:"Quasar alert"
sleep 0.3
wtype -d 60 x -k Return
wait_line sheet.txt "terminating"
has "the modal alert's OK (Return)" sheet.txt "modal ended 1000"
wait_exit "$APP" sheet

# -- GTK's file dialogs: an open panel run modally, then a save panel
# begun as a sheet, answered by typing into them (A8)
mkdir -p fd/sub && echo x > fd/chosen.txt
GTK_USE_PORTAL=0 "$Q" run ./filedialog "$W/fd" >fd.txt 2>fd.err &
APP=$!
wait_toplevel "Quasar file dialog test"
wait_line fd.txt "open shown"
wait_toplevel "Quasar open"
wlrctl toplevel focus title:"Quasar open"
sleep 0.5
wtype -d 40 -M ctrl l -m ctrl
sleep 0.3
wtype -d 40 "$W/fd/chosen.txt"
sleep 0.3
wtype -k Return
wait_line fd.txt "open ended"
has "the open panel's file" fd.txt "open ended 1: chosen.txt"
wait_toplevel "Quasar save"
wlrctl toplevel focus title:"Quasar save"
sleep 0.5
wtype -M ctrl a -m ctrl
wtype -d 40 "saved.txt"
sleep 0.3
wtype -k Return
wait_line fd.txt "terminating"
has "the save panel's name" fd.txt "save ended 1: saved.txt in the directory 1"
wait_exit "$APP" filedialog

# -- the clipboard: Quasar to another program and to Quasar, and back
"$Q" run ./clip copy "Grüße from Quasar" >copy.txt 2>copy.err &
COPY=$!
wait_toplevel "clip: Quasar copy"
wait_line copy.txt ready
wlrctl toplevel focus title:"Quasar copy"
sleep 0.2
wtype -d 60 x z
wait_line copy.txt "reads back its own"
has "copy" copy.txt "reads back its own: Grüße from Quasar"
if [ "$(wl-paste -n 2>&1)" = "Grüße from Quasar" ]; then ok; else bad "wl-paste read '$(wl-paste -n 2>&1)'"; fi
offered=$(wl-paste -l 2>&1 | tr '\n' ' ')
for t in "text/plain;charset=utf-8" text/plain UTF8_STRING; do
    case " $offered " in
    *" $t "*) ok ;;
    *) bad "the clipboard does not offer $t: $offered" ;;
    esac
done
if [ "$(wl-paste -n -t 'text/plain;charset=utf-8' 2>&1)" = "Grüße from Quasar" ]; then ok; else bad "wl-paste of text/plain;charset=utf-8"; fi
"$Q" run ./clip paste >paste.txt 2>paste.err &
APP=$!
wait_toplevel "clip: Quasar paste"
wait_line paste.txt ready
wlrctl toplevel focus title:"Quasar paste"
sleep 0.2
wtype -d 60 x z
wait_line paste.txt "readObjects"
has "Quasar to Quasar" paste.txt "pasted: Grüße from Quasar (string type offered 1)"
wait_exit "$APP" paste
kill "$COPY"
wait "$COPY" 2>/dev/null
printf 'from wl-copy' | wl-copy
sleep 0.3
"$Q" run ./clip paste >paste2.txt 2>paste2.err &
APP=$!
wait_toplevel "clip: Quasar paste"
wait_line paste2.txt ready
wlrctl toplevel focus title:"Quasar paste"
sleep 0.2
wtype -d 60 x z
wait_line paste2.txt "readObjects"
has "another program to Quasar" paste2.txt "pasted: from wl-copy (string type offered 1)"
wait_exit "$APP" paste
pkill -x wl-copy 2>/dev/null

# -- the appearance from the session's choice (DESKTOP.md DD-6)
mkdir -p "$W/state/quasaros" "$W/data/xdg/dark" "$W/data/xdg/light"
for a in dark light; do
    ln -sfn "$W/data/xdg/$a" "$W/state/quasaros/xdg"
    "$Q" run ./window >"appearance-$a.txt" 2>/dev/null &
    APP=$!
    wait_line "appearance-$a.txt" "screen"
    kill "$APP"
    wait "$APP" 2>/dev/null
done
has "dark session" appearance-dark.txt "appearance NSAppearanceNameDarkAqua"
has "light session" appearance-light.txt "appearance NSAppearanceNameAqua"

echo "window tests: $pass passed, $fail failed"
[ "$fail" = 0 ]
