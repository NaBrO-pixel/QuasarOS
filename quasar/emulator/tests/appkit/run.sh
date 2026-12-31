#!/bin/sh
# The AppKit suite (docs/APPKIT.md §5): run.sh QUASAR SDK WORKDIR [SNAPCMP [MAINNIB]].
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
# panels.m (A8): frame autosave, NSWorkspace (with a test handler: a
# desktop entry in a private XDG_DATA_HOME, made the default for
# text/plain and qtest: URLs by a private mimeapps.list; its program
# appends its argument to a file) and the file panels, answered by the
# script; the negative runs check the answers a panel refuses.
# documents.m (A8): a document-based application, built into Notes.app
# with documents.plist as its Info.plist (the document types) and run
# with HOME set to a fresh directory.
# dragdrop.m (A8): drag sessions between views and windows, driven by its
# script: drops accepted, refused, failing, cancelled and outside.
# search.m (A12c): search fields driven by search.script (incremental,
# immediate and whole-string searches, the buttons, the delegate, the
# predicate binding), with a fresh HOME; snapshots in both appearances.
# matrix.m (A12d): NSMatrix's grid, selection, actions and refusals, then
# radio, list and highlight matrices driven by matrix.script; snapshots
# in both appearances.
# formatters.m (A13b): cells' formatters (the value shown, strings
# converted), then three fields edited by formatters.script (the
# delegate's didFailToFormatString, the editing string, a field that keeps
# the editing); its text is drawn, so it has no snapshots.
# cells.m (A13c): NSSliderCell, NSStepperCell and NSSegmentedCell (state,
# clamping, exceptions, copies, +cellClass), then a program's subclass of
# each driven by cells.script (their overrides reached by tracking, keys
# and clicks); drawing is the controls', so it has no snapshots.
# tokens.m (A12d): NSTokenField's value, tokenizing characters, delegate
# and refusals, then typing tokenized by tokens.script; snapshots of
# tokens in four styles (empty display strings), both appearances.
# desktopkit.m (REAL_APPLICATIONS.md R4c): the older pasteboard names,
# NSFontManager, usesThreadedAnimation, NSTextStorage's font and colour;
# with the argument "statusbar", NSStatusBar's refusal (status 5).
# controllers.m (A11c): object and array controllers, table bindings;
# Sparkle's SUUpdatePermissionPrompt nibs (1.16.0, and 2.9.4's macOS 11
# and 10.13 variants; the 10.13 one loads since A12b reads NSTableViewStyle).
# bindings.m (A11a, A11b): Sparkle's SUStatus.nib and
# SUAutomaticUpdateAlert.nib loaded for owners whose properties their
# bindings show; value transformers, validation, bindings, the user
# defaults controller; then controls bound to a model, driven by its
# script.
# nibapp.m (A9d): an application started from its main nib, built into
# NibApp.app with nibapp.plist and a MainMenu.nib that mainnib (the fifth
# argument) writes.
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

# The test handler for NSWorkspace (panels.m): handler_env prints the
# environment for a run with a fresh output file.
H=$W/handler
mkdir -p "$H/data/applications" "$H/config"
printf '#!/bin/sh\necho "$1" >> "$QUASAR_TEST_HANDLER_OUT"\n' > "$H/handler"
chmod +x "$H/handler"
printf '[Desktop Entry]\nType=Application\nName=Quasar test handler\nExec=%s %%u\nMimeType=text/plain;x-scheme-handler/qtest;\nNoDisplay=true\n' \
    "$H/handler" > "$H/data/applications/quasar-test-handler.desktop"
printf '[Default Applications]\ntext/plain=quasar-test-handler.desktop\nx-scheme-handler/qtest=quasar-test-handler.desktop\n' > "$H/config/mimeapps.list"
handler_env() {
    rm -f "$H/out"
    echo "XDG_DATA_HOME=$H/data XDG_CONFIG_HOME=$H/config QUASAR_TEST_HANDLER_OUT=$H/out"
}

# Whether text can be set: quasar doctor's text line.
text=yes
"$Q" doctor 2>/dev/null | grep -q '^\[ ok \] text:' || text=no

ARC="-fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions"
for prog in text drawing views events pasteboard controls fields menus scroll tables layout containers textview modal panels dragdrop bindings controllers search matrix tokens formatters cells desktopkit; do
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
        if [ "$prog" = dragdrop ]; then
            expect "$prog-$v" 0 "$E/$prog.txt" -- env QUASAR_APPKIT_SCRIPT="$P/$prog.script" "$Q" run "./$prog-$v"
            continue
        fi
        if [ "$prog" = bindings ]; then
            rm -rf "$W/home-$prog-$v"
            mkdir -p "$W/home-$prog-$v"
            expect "$prog-$v" 0 "$E/$prog.txt" -- env HOME="$W/home-$prog-$v" QUASAR_APPKIT_SCRIPT="$P/$prog.script" "$Q" run "./$prog-$v" "$HERE/nibs/sparkle-1.16.0/SUStatus.nib" "$HERE/nibs/sparkle-1.16.0/en.lproj/SUAutomaticUpdateAlert.nib"
            continue
        fi
        if [ "$prog" = search ]; then
            # Driven by its script, with a fresh HOME (the recent searches
            # go to the user defaults); snapshots compared as below.
            rm -rf "$W/home-$prog-$v" "$prog-light.png" "$prog-dark.png"
            mkdir -p "$W/home-$prog-$v"
            expect "$prog-$v" 0 "$E/$prog.txt" -- env HOME="$W/home-$prog-$v" QUASAR_APPKIT_SCRIPT="$P/$prog.script" QUASAR_SNAPSHOT_DIR="$W" "$Q" run "./$prog-$v"
            [ -n "$SNAPCMP" ] || continue
            for a in light dark; do
                if "$SNAPCMP" "$E/$prog-$a.png" "$prog-$a.png" 2>snap.txt; then ok; else
                    bad "$prog-$v: $a snapshot differs"
                    sed 's/^/  | /' snap.txt
                fi
            done
            continue
        fi
        if [ "$prog" = controllers ]; then
            expect "$prog-$v" 0 "$E/$prog.txt" -- "$Q" run "./$prog-$v" "$HERE/nibs/sparkle-1.16.0/en.lproj/SUUpdatePermissionPrompt.nib" "$HERE/nibs/sparkle-2.9.4/SUUpdatePermissionPrompt.nib/keyedobjects-110000.nib" "$HERE/nibs/sparkle-2.9.4/SUUpdatePermissionPrompt.nib/keyedobjects-101300.nib"
            continue
        fi
        if [ "$prog" = formatters ] || [ "$prog" = cells ]; then
            expect "$prog-$v" 0 "$E/$prog.txt" -- env QUASAR_APPKIT_SCRIPT="$P/$prog.script" "$Q" run "./$prog-$v"
            continue
        fi
        if [ "$prog" = panels ]; then
            # shellcheck disable=SC2046
            expect "$prog-$v" 0 "$E/$prog.txt" -- env $(handler_env) QUASAR_APPKIT_SCRIPT="$P/$prog.script" "$Q" run "./$prog-$v"
            continue
        fi
        if [ "$prog" = controls ] || [ "$prog" = fields ] || [ "$prog" = menus ] || [ "$prog" = scroll ] || [ "$prog" = tables ] || [ "$prog" = layout ] || [ "$prog" = containers ] || [ "$prog" = textview ] || [ "$prog" = modal ] || [ "$prog" = matrix ] || [ "$prog" = tokens ]; then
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
# NSStatusBar is refused by name: status 5, after the program's own output.
if [ -x desktopkit-11 ]; then
    "$Q" run ./desktopkit-11 statusbar >out.txt 2>err.txt
    got=$?
    if [ $got -eq 5 ] && [ "$(cat out.txt)" = "asking for the status bar" ] && grep -qF "+[NSStatusBar systemStatusBar] was sent; Quasar has no menu-bar extras" err.txt; then ok; else
        bad "desktopkit statusbar: status $got, want 5"
        sed 's/^/  | /' err.txt | head -4
    fi
fi
# preventsApplicationTerminationWhenModal (R4d): a quit while a panel
# runs modal is refused when it is YES (the end of the script finds the
# application still running), and ends the application when it is NO.
if [ -x desktopkit-11 ]; then
    printf 'wait 0.2\nquit\n' >modalquit.script
    QUASAR_APPKIT_SCRIPT="$W/modalquit.script" "$Q" run ./desktopkit-11 modal yes >out.txt 2>err.txt
    got=$?
    if [ $got -eq 0 ] && ! grep -q 'will terminate' out.txt && grep -qF 'terminate: refused: a modal window or sheet is open' err.txt && grep -q 'did not terminate' err.txt; then ok; else
        bad "desktopkit modal yes: status $got"; sed 's/^/  | /' out.txt err.txt | head -6
    fi
    QUASAR_APPKIT_SCRIPT="$W/modalquit.script" "$Q" run ./desktopkit-11 modal no >out.txt 2>err.txt
    got=$?
    if [ $got -eq 0 ] && grep -q 'will terminate' out.txt && ! grep -q 'refused' err.txt; then ok; else
        bad "desktopkit modal no: status $got"; sed 's/^/  | /' out.txt err.txt | head -6
    fi
fi
# The file panels' negative runs: an answer the panel refuses stops the
# script (status 2) with the reason; without a script (offscreen) the
# panel is cancelled with a warning; an answer when no panel waits.
if [ -x panels-11 ]; then
    neg_panel() {
        want=$1
        shift
        printf '%s\n' "$@" > neg.script
        QUASAR_TEST_MODE=open QUASAR_APPKIT_SCRIPT=neg.script "$Q" run ./panels-11 >/dev/null 2>err.txt
        got=$?
        if [ $got -eq 2 ] && grep -q "line 1: $want" err.txt; then ok; else
            bad "panels: '$*': status $got, want 2 and '$want'"
            sed 's/^/  | /' err.txt | head -4
        fi
    }
    neg_panel "choose: a path does not exist" "choose nothing.txt"
    neg_panel "choose: a directory, and the panel cannot choose directories" "choose sub"
    neg_panel "choose: more than one path, and the panel does not allow multiple selection" "choose a.txt b.txt"
    neg_panel "expected choose PATH" "choose"
    neg_panel "expected cancel" "cancel now"
    printf 'cancel\n' > neg.script
    if [ "$(QUASAR_TEST_MODE=open QUASAR_APPKIT_SCRIPT=neg.script "$Q" run ./panels-11 2>/dev/null)" = "open: 0" ]; then ok; else bad "panels: cancel"; fi
    out=$(QUASAR_APPKIT_BACKEND=offscreen QUASAR_TEST_MODE=open "$Q" run ./panels-11 2>err.txt)
    if [ "$out" = "open: 0" ] && grep -q "no script to answer; the panel is cancelled" err.txt; then ok; else bad "panels: no script: '$out'"; fi
    printf 'choose a.txt\n' > neg.script
    # shellcheck disable=SC2046
    env $(handler_env) QUASAR_APPKIT_SCRIPT=neg.script "$Q" run ./panels-11 >/dev/null 2>err.txt
    got=$?
    if [ $got -eq 2 ] && grep -q "line 1: no file panel is waiting" err.txt; then ok; else bad "panels: no panel waiting: status $got"; fi
fi

# The document-based application (Notes.app), for macOS 11 at -O2 and -O0.
for v in O2 O0; do
    app=Notes-$v.app
    rm -rf "$app" "home-$v"
    mkdir -p "$app/Contents/MacOS" "home-$v"
    build "$app/Contents/MacOS/Notes" -target x86_64-apple-macos11 "-$v" $ARC "$P/documents.m"
    cp "$P/documents.plist" "$app/Contents/Info.plist"
    [ -x "$app/Contents/MacOS/Notes" ] || continue
    expect "documents-$v" 0 "$E/documents.txt" -- env HOME="$W/home-$v" QUASAR_APPKIT_SCRIPT="$P/documents.script" "$Q" run "./$app/Contents/MacOS/Notes"
    if [ -s err.txt ]; then bad "documents-$v: stderr"; sed 's/^/  | /' err.txt | head -5; else ok; fi
done
# Without the Info.plist's types the program is not document-based: no
# untitled document at launch, and newDocument: has no type to make (the
# error is shown with an alert the script answers).
if [ -x Notes-O2.app/Contents/MacOS/Notes ]; then
    mkdir -p bare home-bare
    cp Notes-O2.app/Contents/MacOS/Notes bare/Notes
    printf 'click 30 30\nkey return\nclick 150 30\nquit\n' > bare.script
    out=$(HOME="$W/home-bare" QUASAR_APPKIT_SCRIPT=bare.script "$Q" run ./bare/Notes 2>err.txt)
    if [ "$out" = "launched: 0 documents
report: 0 documents, current nil, edited 0; files first.note (none), second.txt (none), third.note (none), copy.note (none)" ]; then ok; else
        bad "documents without types: '$out'"
    fi
fi
# The nib application (A9d): NibApp.app, started from its main nib (en.lproj/
# MainMenu.nib, written by mainnib), for macOS 11 at -O2 and -O0; its
# delegate, window, button and main menu come from the nib. A main nib
# with a class the program does not have, and one that is missing, end
# the program with status 5 and the reason.
MAINNIB=${5:-}
if [ -n "$MAINNIB" ]; then
    for v in O2 O0; do
        app=NibApp-$v.app
        rm -rf "$app"
        mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/en.lproj" home-nib
        build "$app/Contents/MacOS/NibApp" -target x86_64-apple-macos11 "-$v" $ARC "$P/nibapp.m"
        cp "$P/nibapp.plist" "$app/Contents/Info.plist"
        "$MAINNIB" "$app/Contents/Resources/en.lproj/MainMenu.nib" && ok || bad "mainnib"
        [ -x "$app/Contents/MacOS/NibApp" ] || continue
        expect "nibapp-$v" 0 "$E/nibapp.txt" -- env HOME="$W/home-nib" QUASAR_APPKIT_BACKEND=offscreen "$Q" run "./$app/Contents/MacOS/NibApp"
        if [ -s err.txt ]; then bad "nibapp-$v: stderr"; sed 's/^/  | /' err.txt | head -5; else ok; fi
    done
    if [ -x NibApp-O2.app/Contents/MacOS/NibApp ]; then
        rm -rf Bad.app
        cp -R NibApp-O2.app Bad.app
        "$MAINNIB" Bad.app/Contents/Resources/en.lproj/MainMenu.nib missing
        HOME="$W/home-nib" QUASAR_APPKIT_BACKEND=offscreen "$Q" run ./Bad.app/Contents/MacOS/NibApp >out.txt 2>err.txt
        got=$?
        if [ $got -eq 5 ] && [ ! -s out.txt ] && grep -q "class NibMissingDelegate (a custom object) is not available" err.txt &&
            grep -q "the main nib (NSMainNibFile) cannot be loaded: MainMenu" err.txt; then ok; else
            bad "a main nib with a missing class: status $got"
            sed 's/^/  | /' err.txt | head -4
        fi
        rm Bad.app/Contents/Resources/en.lproj/MainMenu.nib
        HOME="$W/home-nib" QUASAR_APPKIT_BACKEND=offscreen "$Q" run ./Bad.app/Contents/MacOS/NibApp >out.txt 2>err.txt
        got=$?
        if [ $got -eq 5 ] && [ ! -s out.txt ] && grep -q "the nib MainMenu is not in the bundle's resources" err.txt; then ok; else
            bad "a missing main nib: status $got"
            sed 's/^/  | /' err.txt | head -4
        fi
    fi
else
    echo "appkit tests: the nib application is skipped (give mainnib as the fifth argument)"
fi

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
    # windows: one line a window on screen; it takes no argument.
    printf 'windows\n' >win.script
    QUASAR_APPKIT_SCRIPT="$W/win.script" "$Q" run ./events-11 >/dev/null 2>err.txt
    if [ "$(grep -c '^quasar: window: ' err.txt)" -ge 1 ]; then ok; else bad "script windows: no window listed"; sed 's/^/  | /' err.txt | head -3; fi
    printf 'windows 1\n' >bad.script
    QUASAR_APPKIT_SCRIPT="$W/bad.script" "$Q" run ./events-11 >/dev/null 2>err.txt
    st=$?
    if [ $st -eq 2 ] && grep -q 'line 1: expected windows' err.txt; then ok; else bad "script windows 1: status $st"; fi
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
