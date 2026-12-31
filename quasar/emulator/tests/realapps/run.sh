#!/bin/sh
# Real application binaries (docs/REAL_APPLICATIONS.md):
#   sh run.sh QUASAR WORK [MATERIAL [SNAPCMP]]
# MATERIAL is a directory filled by fetch.sh. Without it the tests are
# skipped (the binaries are not committed, RD-2).
#
# R1: `quasar deps --survey` on each target's executable or library; the
# report, with MATERIAL's path replaced by "MATERIAL", must equal
# expected/NAME.txt, and the exit status must be the recorded one.
#
# R3: the unmodified platypus_clt runs: --version and -h, a profile to
# standard output and to a file, an application built from a profile
# whose support files point into Platypus.app (its ScriptExec is
# compressed, so platypus_clt runs gunzip with NSTask), checked file by
# file, overwriting with -y, and the program's own errors for a missing
# script or profile, an existing destination and absent support files.
#
# R4: applications platypus_clt builds from one script, one per
# interface, run offscreen (QUASAR_APPKIT_BACKEND=offscreen, a test script
# where the application waits for a user): Text Window and Progress Bar
# with snapshots compared by SNAPCMP (while the script runs and after it
# ends), quitting after the script (-R) with no test script, None (the
# output on standard error), Droplet (run, no snapshot: its label does not
# wrap yet), Web View and Status Menu refused by name (status 5), and a
# bundle without its script, whose own alert is answered by the script
# (and a quit while it is up refused).
set -u
Q=$1
W=$2
MATERIAL=${3:-}
SNAPCMP=${4:-}
HERE=$(cd "$(dirname "$0")" && pwd)
pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

if [ -z "$MATERIAL" ] || [ ! -d "$MATERIAL/platypus-5.3" ]; then
    echo "realapps tests: skipped (run tests/realapps/fetch.sh DIR and give DIR)"
    exit 0
fi
case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
MATERIAL=$(cd "$MATERIAL" && pwd)
rm -rf "$W"
mkdir -p "$W"

# survey NAME STATUS PATH: the survey of MATERIAL/PATH.
survey() {
    "$Q" deps --survey "$MATERIAL/$3" 2>&1 | sed "s#$MATERIAL/#MATERIAL/#g" >"$W/$1.txt"
    got=$("$Q" deps --survey "$MATERIAL/$3" >/dev/null 2>&1; echo $?)
    if [ "$got" -ne "$2" ]; then bad "survey $1: status $got, want $2"; return; fi
    if cmp -s "$HERE/expected/$1.txt" "$W/$1.txt"; then ok; else
        bad "survey $1: the report differs from expected/$1.txt"
        diff "$HERE/expected/$1.txt" "$W/$1.txt" | head -20
    fi
}

survey platypus_clt 0 platypus-5.3/bin/platypus_clt
survey ScriptExec 0 platypus-5.3/bin/ScriptExec
survey Platypus 5 platypus-5.3/Platypus.app/Contents/MacOS/Platypus
survey Updater 5 sparkle-2.9.4/Sparkle.framework/Versions/B/Updater.app/Contents/MacOS/Updater
survey Autoupdate 5 sparkle-2.9.4/Sparkle.framework/Versions/B/Autoupdate
survey Sparkle 5 sparkle-2.9.4/Sparkle.framework/Versions/B/Sparkle
survey Cyberduck 5 cyberduck-9.7.0/Cyberduck
survey VLC 5 vlc-3.0.24-bin/VLC.app/Contents/MacOS/VLC

# ---- R3: platypus_clt ------------------------------------------------------------

CLT=$MATERIAL/platypus-5.3/bin/platypus_clt
RES=$MATERIAL/platypus-5.3/Platypus.app/Contents/Resources
R=$W/clt
mkdir -p "$R"
printf '#!/bin/sh\necho hello from script\n' >"$R/hello.sh"
chmod +x "$R/hello.sh"
# clt NAME STATUS ARGS...: runs platypus_clt in R; its output goes to
# R/NAME.out and R/NAME.err; the status must be STATUS.
clt() {
    name=$1 want=$2
    shift 2
    (cd "$R" && "$Q" run "$CLT" "$@" >"$name.out" 2>"$name.err")
    got=$?
    if [ "$got" -eq "$want" ]; then ok; else bad "platypus_clt $name: status $got, want $want"; sed 's/^/  | /' "$R/$name.err" | head -10; fi
}
# has NAME FILE TEXT: FILE (in R) contains TEXT.
has() {
    if grep -qF -- "$3" "$R/$2"; then ok; else bad "platypus_clt $1: $2 lacks '$3'"; sed 's/^/  | /' "$R/$2" | head -10; fi
}

clt version 0 --version
if [ "$(cat "$R/version.out")" = "platypus version 5.3" ]; then ok; else bad "platypus_clt version: '$(cat "$R/version.out")'"; fi
clt help 0 -h
has help help.out "-O --generate-profile                Generate a profile instead of an app"
has help help.out "See 'man platypus'"
clt bogus 0 --bogus
has bogus bogus.err "unrecognized option '--bogus'"
clt none 1
has none none.err "Error: Missing argument"

# A profile on standard output and in a file.
clt profile-stdout 0 -O -a Hello -o 'Text Window' -
has profile-stdout profile-stdout.out "<key>Name</key>"
has profile-stdout profile-stdout.out "<string>Hello</string>"
has profile-stdout profile-stdout.out "<string>Text Window</string>"
clt profile 0 -O -a Hello -o 'Text Window' p
has profile profile.err "Warning: Appending .platypus extension"
if cmp -s "$R/p.platypus" "$R/profile-stdout.out"; then ok; else bad "platypus_clt: the profile file differs from the one on standard output"; fi

# The profile, pointed at Platypus.app's support files and the script.
sed -e "s#/usr/local/share/platypus/ScriptExec#$RES/ScriptExec.gz#" \
    -e "s#/usr/local/share/platypus/MainMenu.nib#$RES/MainMenu.nib#" \
    -e "s#/usr/local/share/platypus/PlatypusDefault.icns#$RES/PlatypusDefault.icns#" \
    -e "/<key>ScriptPath<\/key>/{n;s#<string></string>#<string>$R/hello.sh</string>#;}" "$R/p.platypus" >"$R/hello.platypus"
clt build 0 -P hello.platypus "$R/Hello.app"
for step in "Copying executable to bundle" "Copying nib file to bundle" "Copying script to bundle" "Writing AppSettings.plist" \
            "Writing application icon" "Writing Info.plist" "Moving app to destination" "Registering app with Launch Services" "Done"; do
    has build build.err "$step"
done
has build build.err "quasar: warn: NSAppleScript: executeAndReturnError:: AppleScript is not available in Quasar"
A=$R/Hello.app/Contents
if cmp -s "$A/MacOS/Hello" "$MATERIAL/platypus-5.3/bin/ScriptExec"; then ok; else bad "platypus_clt build: MacOS/Hello is not the decompressed ScriptExec"; fi
if [ -x "$A/MacOS/Hello" ]; then ok; else bad "platypus_clt build: MacOS/Hello is not executable"; fi
if cmp -s "$A/Resources/script" "$R/hello.sh"; then ok; else bad "platypus_clt build: Resources/script differs from the script"; fi
if cmp -s "$A/Resources/AppIcon.icns" "$RES/PlatypusDefault.icns"; then ok; else bad "platypus_clt build: the icon differs"; fi
if [ -f "$A/Resources/MainMenu.nib/keyedobjects.nib" ]; then ok; else bad "platypus_clt build: no MainMenu.nib"; fi
if [ "$(head -c 8 "$A/Resources/AppSettings.plist")" = bplist00 ]; then ok; else bad "platypus_clt build: AppSettings.plist is not a binary property list"; fi
for t in /bin/sh "Text Window" Platypus-5.3 Monaco; do
    if grep -qaF "$t" "$A/Resources/AppSettings.plist"; then ok; else bad "platypus_clt build: AppSettings.plist lacks $t"; fi
done
# Info.plist is written in the binary format too.
if [ "$(head -c 8 "$A/Info.plist")" = bplist00 ]; then ok; else bad "platypus_clt build: Info.plist is not a binary property list"; fi
for t in CFBundleExecutable Hello AppIcon.icns MainMenu NSApplication org.root.Application; do
    if grep -qaF "$t" "$A/Info.plist"; then ok; else bad "platypus_clt build: Info.plist lacks $t"; fi
done
# The built application's executable is a Platypus program Quasar loads.
"$Q" deps --survey "$A/MacOS/Hello" >"$R/hello-survey.txt" 2>&1
has build hello-survey.txt "Result:"

# The program's own errors, then overwriting (options apply in order, so
# -y must follow -P: the profile's Overwrite would replace it).
clt missing-script 1 "$R/nope.sh" "$R/X.app"
has missing-script missing-script.err "Error: No script file exists at path '$R/nope.sh'"
clt missing-profile 1 -P "$R/none.platypus" "$R/Y.app"
has missing-profile missing-profile.err "Error: No profile found at path '$R/none.platypus'."
clt exists 1 -P hello.platypus "$R/Hello.app"
has exists exists.err "Error: App already exists at path $R/Hello.app. Use -y flag to overwrite."
clt support 1 -a Z "$R/hello.sh" "$R/Z.app"
has support support.err "Error: Executable binary not found at path '/usr/local/share/platypus/ScriptExec'"
if [ ! -e "$R/Z.app" ] && [ ! -e "$R/X.app" ] && [ ! -e "$R/Y.app" ]; then ok; else bad "platypus_clt: a failed build left a bundle"; fi
printf '#!/bin/sh\necho second\n' >"$R/hello.sh"
clt overwrite 0 -P hello.platypus -y "$R/Hello.app"
if cmp -s "$A/Resources/script" "$R/hello.sh"; then ok; else bad "platypus_clt overwrite: the script was not replaced"; fi

# ---- R4: ScriptExec's interfaces ------------------------------------------------

S4=$W/r4
mkdir -p "$S4/home"
printf '#!/bin/sh\necho first line\necho PROGRESS:40\necho second line\n' >"$S4/s.sh"
printf '#!/bin/sh\necho first line\necho PROGRESS:40\necho second line\nsleep 8\n' >"$S4/slow.sh"
chmod +x "$S4/s.sh" "$S4/slow.sh"
# app NAME SCRIPT INTERFACE [OPTIONS]: S4/NAME.app, built by platypus_clt
# from a profile pointed at Platypus.app's support files, as R3 does.
app() {
    n=$1 sc=$2 i=$3
    shift 3
    (cd "$S4" && "$Q" run "$CLT" -O -a "$n" -o "$i" "$@" "p-$n" >/dev/null 2>&1)
    sed -e "s#/usr/local/share/platypus/ScriptExec#$RES/ScriptExec.gz#" \
        -e "s#/usr/local/share/platypus/MainMenu.nib#$RES/MainMenu.nib#" \
        -e "s#/usr/local/share/platypus/PlatypusDefault.icns#$RES/PlatypusDefault.icns#" \
        -e "/<key>ScriptPath<\/key>/{n;s#<string></string>#<string>$S4/$sc</string>#;}" "$S4/p-$n.platypus" >"$S4/$n.platypus"
    if (cd "$S4" && "$Q" run "$CLT" -P "$n.platypus" "$S4/$n.app" >/dev/null 2>"$n.build.err"); then ok; else bad "R4: building $n"; fi
}
# runapp NAME EXEC STATUS [SCRIPT-LINES...]: runs S4/NAME.app offscreen
# (with the lines as its test script, if any), output in S4/NAME.out and
# .err, snapshots in S4; the status must be STATUS.
runapp() {
    n=$1 x=$2 want=$3
    shift 3
    if [ $# -gt 0 ]; then
        printf '%s\n' "$@" >"$S4/$n.script"
        set -- env QUASAR_APPKIT_SCRIPT="$S4/$n.script"
    else
        set -- env
    fi
    "$@" HOME="$S4/home" QUASAR_APPKIT_BACKEND=offscreen QUASAR_SNAPSHOT_DIR="$S4" timeout 60 "$Q" run "$S4/$n.app/Contents/MacOS/$x" >"$S4/$n.out" 2>"$S4/$n.err"
    got=$?
    if [ "$got" -eq "$want" ]; then ok; else bad "R4 $n: status $got, want $want"; sed 's/^/  | /' "$S4/$n.err" | head -6; fi
}
# snap NAME [EXPECTED]: S4/NAME.png equals expected/EXPECTED.png (NAME's
# by default).
snap() {
    if [ -z "$SNAPCMP" ]; then echo "SKIP: R4 snapshot $1 (no snapcmp)"; return; fi
    if "$SNAPCMP" "$HERE/expected/${2:-$1}.png" "$S4/$1.png" >"$S4/$1.cmp" 2>&1; then ok; else bad "R4 snapshot $1 differs"; sed 's/^/  | /' "$S4/$1.cmp" | head -4; fi
}
# shows NAME FILE TEXT: the windows the script's "windows" listed in
# S4/FILE are exactly TEXT (one line).
shows() {
    got=$(grep '^quasar: window: ' "$S4/$2")
    if [ "$got" = "$3" ]; then ok; else bad "R4 $1: windows '$got', want '$3'"; fi
}
# says NAME FILE TEXT: S4/FILE has the line TEXT.
says() {
    if grep -qxF -- "$3" "$S4/$2"; then ok; else bad "R4 $1: $2 lacks the line '$3'"; sed 's/^/  | /' "$S4/$2" | head -6; fi
}

app TextWin s.sh 'Text Window'
app TextQuit s.sh 'Text Window' -R
app Progress s.sh 'Progress Bar'
app ProgressSlow slow.sh 'Progress Bar'
app NoneApp s.sh 'None' -R
app Droplet s.sh 'Droplet'
app WebApp s.sh 'Web View'
app StatusApp s.sh 'Status Menu'

# Text Window: the script's output in the text view (a user would quit).
runapp TextWin TextWin 0 "wait 2" "snapshot textwin" "windows" "quit"
snap textwin
shows TextWin TextWin.err "quasar: window: TextWin (580 x 420)"
# Launched again, it restores its saved frame: the same window.
runapp TextWin TextWin 0 "wait 2" "snapshot textwin-again" "quit"
snap textwin-again textwin
# Progress Bar: 40% and the last line while the script runs; full when it
# has ended (ScriptExec sets 100).
runapp ProgressSlow ProgressSlow 0 "wait 3" "snapshot progress-running" "quit"
snap progress-running
runapp Progress Progress 0 "wait 2" "snapshot progress-done" "windows" "quit"
snap progress-done
shows Progress Progress.err "quasar: window: Progress (438 x 83)"
# Quitting after the script (-R): the application ends by itself.
runapp TextQuit TextQuit 0
# None: no window; the output on standard error, the application ends.
runapp NoneApp NoneApp 0
for l in "first line" "PROGRESS:40" "second line"; do says None NoneApp.err "$l"; done
if [ ! -s "$S4/NoneApp.out" ]; then ok; else bad "R4 None: standard output is not empty"; fi
# Droplet: it runs and quits (its label is not wrapped yet: no snapshot).
runapp Droplet Droplet 0 "wait 2" "quit"
# Web View and Status Menu: refused by name.
runapp WebApp WebApp 5
says WebView WebApp.err "quasar: -[WebView mainFrame] was sent; Quasar does not provide WebKit, so a web view cannot load or show content (docs/REAL_APPLICATIONS.md RD-5)"
runapp StatusApp StatusApp 5
says StatusMenu StatusApp.err "quasar: +[NSStatusBar systemStatusBar] was sent; Quasar has no menu-bar extras, so status items cannot be shown (docs/REAL_APPLICATIONS.md RD-10)"
# A bundle without its script: ScriptExec's own fatal alert, answered;
# a quit while it is up is refused (preventsApplicationTerminationWhenModal).
if [ -d "$S4/TextQuit.app" ]; then
    rm -rf "$S4/Broken.app"
    cp -R "$S4/TextQuit.app" "$S4/Broken.app"
    rm "$S4/Broken.app/Contents/Resources/script"
    runapp Broken TextQuit 0 "wait 1" "snapshot broken" "windows" "key return" "wait 1"
    snap broken
    shows Broken Broken.err "quasar: window:  (420 x 125)"
    runapp Broken TextQuit 0 "wait 1" "quit" "wait 1" "key return"
    says Broken Broken.err "quasar: warn: terminate: refused: a modal window or sheet is open that prevents termination (preventsApplicationTerminationWhenModal)"
fi

echo "realapps tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
