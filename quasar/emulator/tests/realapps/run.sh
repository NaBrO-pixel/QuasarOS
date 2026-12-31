#!/bin/sh
# Real application binaries (docs/REAL_APPLICATIONS.md):
#   sh run.sh QUASAR WORK [MATERIAL]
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
set -u
Q=$1
W=$2
MATERIAL=${3:-}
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

echo "realapps tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
