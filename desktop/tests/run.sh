#!/bin/sh
# quasar-app-entries tests: run.sh ENTRIES QUASAR WORKDIR.
#
# Builds .app bundles whose executables are bare x86_64 Mach-O headers
# (`quasar list` reads only the header; nothing here is run), lists them
# through QUASAR, and checks the desktop entries ENTRIES writes: their exact
# text, that desktop-file-validate accepts them (when it is installed),
# that a second run changes nothing, that entries of removed bundles go and
# that files the tool did not write stay. Negative cases: bundles Quasar
# cannot run, bundles shadowed by name and by identifier, two bundles whose
# names give one file ID, bad
# arguments, --notify outside a graphical session and with a failing bus, a quasar that is missing, fails or prints garbage, a target
# directory that cannot be created or written.
set -u
E=$1
Q=$2
W=$3
pass=0
fail=0

case $E in /*) ;; *) E=$(pwd)/$E ;; esac
case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# A wrapper that runs Quasar with this test's configuration, in a directory
# whose name needs quoting both in the shell and in Exec.
B="$W/it's a \$dir"
mkdir -p "$B"
QW="$B/quasar"
printf '#!/bin/sh\nexec "%s" --config "%s" "$@"\n' "$Q" "$W/q.conf" > "$QW"
chmod +x "$QW"
U=$W/user
S=$W/sys
printf 'applications = %s:%s\n' "$U" "$S" > "$W/q.conf"

# e ARGS...: the tool in a clean environment with HOME=$W/home.
e() { env -i PATH="$PATH" HOME="$W/home" ${XDG:+XDG_DATA_HOME=$XDG} "$E" "$@"; }

# expect NAME STATUS STREAM PATTERN -- ARGS...
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    e "$@" >out 2>err
    got=$?
    if [ "$got" -eq "$want" ] && grep -qF -- "$pattern" "$stream"; then
        ok
    else
        bad "$name (status $got, want $want; want '$pattern' on std$stream)"
        sed 's/^/  out: /' out | head -8
        sed 's/^/  err: /' err | head -5
    fi
}

# same NAME FILE WANTFILE
same() {
    if cmp -s "$2" "$3"; then ok; else bad "$1"; diff "$3" "$2" | head -20; fi
}

# bundle DIR NAME ID VERSION [cpu]: an .app with a Mach-O header executable.
bundle() {
    mkdir -p "$1/$2.app/Contents/MacOS"
    {
        echo '<?xml version="1.0" encoding="UTF-8"?>'
        echo '<plist version="1.0"><dict>'
        echo '<key>CFBundleExecutable</key><string>main</string>'
        [ -n "$3" ] && echo "<key>CFBundleIdentifier</key><string>$3</string>"
        [ -n "$4" ] && echo "<key>CFBundleShortVersionString</key><string>$4</string>"
        echo '</dict></plist>'
    } > "$1/$2.app/Contents/Info.plist"
    case ${5:-x86_64} in
    x86_64) printf '\317\372\355\376\007\000\000\001\003\000\000\000\002\000\000\000' ;;
    arm64) printf '\317\372\355\376\014\000\000\001\000\000\000\000\002\000\000\000' ;;
    esac > "$1/$2.app/Contents/MacOS/main"
}

bundle "$U" Hello org.example.hello 1.2
bundle "$U" "Plain Tool" "" ""
bundle "$U" Arm org.example.arm 1.0 arm64
bundle "$U" "100% \"Quoted\"" 'org.example.q$x' 2
mkdir -p "$U/NoPlist.app"
bundle "$S" Hello org.example.syshello 9.0
bundle "$S" Other org.example.hello 3.0
bundle "$S" Plain_Tool "" ""

D=$W/home/.local/share/applications

# ---- first run -----------------------------------------------------------------------

expect "first run" 0 out "3 applications in $D (3 added, 0 updated, 0 removed)" -- --quasar "$QW"
for f in quasar-org.example.hello.desktop quasar-app-Plain_Tool.desktop quasar-org.example.q_x.desktop; do
    if grep -qx "added $f" out; then ok; else bad "added $f"; fi
done
if grep -qF "warning: $S/Plain_Tool.app (quasar-app-Plain_Tool.desktop) has the same desktop file ID" err; then ok; else bad "duplicate ID warning"; cat err; fi
n=$(ls -A "$D" | wc -l)
if [ "$n" -eq 3 ]; then ok; else bad "3 files in $D, found $n"; ls -A "$D"; fi
[ ! -e "$D/quasar-org.example.arm.desktop" ] && ok || bad "an arm64 bundle gets no entry"
[ ! -e "$D/quasar-org.example.syshello.desktop" ] && ok || bad "a bundle shadowed by name gets no entry"
grep -q "Other" "$D"/* && bad "a bundle shadowed by identifier gets no entry" || ok

QX=$(printf '%s' "$QW" | sed 's/\$/\\\\$/g')
cat > want-hello <<EOF
[Desktop Entry]
Type=Application
Version=1.5
Name=Hello
Comment=macOS command-line application, run by Quasar
Exec="$QX" open "org.example.hello"
TryExec=$QW
Terminal=true
Icon=application-x-executable
StartupWMClass=quasar.org.example.hello
Categories=Utility;X-Quasar;
X-Quasar-Bundle=$U/Hello.app
X-Quasar-Version=1.2
X-Quasar-Generated=true
EOF
same "Hello entry" "$D/quasar-org.example.hello.desktop" want-hello
cat > want-plain <<EOF
[Desktop Entry]
Type=Application
Version=1.5
Name=Plain Tool
Comment=macOS command-line application, run by Quasar
Exec="$QX" open "Plain Tool"
TryExec=$QW
Terminal=true
Icon=application-x-executable
StartupWMClass=quasar.app-Plain_Tool
Categories=Utility;X-Quasar;
X-Quasar-Bundle=$U/Plain Tool.app
X-Quasar-Generated=true
EOF
same "Plain Tool entry" "$D/quasar-app-Plain_Tool.desktop" want-plain
if grep -qxF 'Exec="'"$QX"'" open "org.example.q\\$x"' "$D/quasar-org.example.q_x.desktop"; then ok; else
    bad "Exec of an identifier with \$"; grep Exec "$D/quasar-org.example.q_x.desktop"; fi
if grep -qxF 'Name=100% "Quoted"' "$D/quasar-org.example.q_x.desktop"; then ok; else bad "Name keeps % and quotes"; fi

if command -v desktop-file-validate >/dev/null 2>&1; then
    if desktop-file-validate "$D"/*.desktop >val 2>&1 && [ ! -s val ]; then ok; else bad "desktop-file-validate"; cat val; fi
else
    echo "note: desktop-file-validate is not installed; validation not checked"
fi

# What the Exec line runs finds the application.
"$QW" open org.example.hello >launch.out 2>&1
st=$?
# The header-only executable cannot run; what matters is that Quasar found
# the application (status 1 from the loader, not 2 for an unknown name).
if [ "$st" -ne 2 ] && [ "$st" -ne 127 ]; then ok; else bad "quasar open by the entry's identifier (status $st)"; cat launch.out; fi

# ---- idempotence, updates, removal -----------------------------------------------------

ls -l --time-style=+%s.%N "$D" > before
expect "second run" 0 out "3 applications in $D (0 added, 0 updated, 0 removed)" -- --quasar "$QW"
[ "$(grep -c '^added\|^updated\|^removed' out)" -eq 0 ] && ok || bad "second run reports changes"
ls -l --time-style=+%s.%N "$D" > after
same "second run leaves the files alone" after before

e --quasar "$QW" -q >out 2>err
if [ $? -eq 0 ] && [ ! -s out ]; then ok; else bad "-q prints nothing"; cat out; fi

sed -i 's/1.2/1.3/' "$U/Hello.app/Contents/Info.plist"
expect "update" 0 out "updated quasar-org.example.hello.desktop" -- --quasar "$QW"
grep -qx 'X-Quasar-Version=1.3' "$D/quasar-org.example.hello.desktop" && ok || bad "updated version"

# Files the tool did not write: same prefix without the marker, another
# name with the marker, the marker commented out, a directory.
printf '[Desktop Entry]\nType=Application\nName=Mine\nExec=true\n' > "$D/quasar-mine.desktop"
printf '[Desktop Entry]\nX-Quasar-Generated=true\n' > "$D/other.desktop"
printf '[Desktop Entry]\n#X-Quasar-Generated=true\n' > "$D/quasar-commented.desktop"
mkdir "$D/quasar-dir.desktop"
rm -r "$U/Plain Tool.app" "$U/100% \"Quoted\".app"
expect "removal" 0 out "removed quasar-org.example.q_x.desktop" -- --quasar "$QW"
grep -qF "2 applications in $D (0 added, 1 updated, 1 removed)" out && ok || bad "removal summary"
# The other bundle with the same file ID takes the entry over.
grep -qx "updated quasar-app-Plain_Tool.desktop" out && ok || bad "the clashing bundle takes the entry over"
grep -qxF "X-Quasar-Bundle=$S/Plain_Tool.app" "$D/quasar-app-Plain_Tool.desktop" && ok || bad "entry now names $S/Plain_Tool.app"
for f in quasar-mine.desktop other.desktop quasar-commented.desktop quasar-dir.desktop; do
    [ -e "$D/$f" ] && ok || bad "$f is kept"
done
[ ! -e "$D/quasar-org.example.q_x.desktop" ] && ok || bad "a removed bundle's entry is deleted"

# An entry this tool wrote, edited by hand, is rewritten.
echo 'Name[fr]=Bonjour' >> "$D/quasar-org.example.hello.desktop"
expect "hand edit" 0 out "updated quasar-org.example.hello.desktop" -- --quasar "$QW"

# The last bundle goes: every generated entry goes.
rm -r "$U" "$S"
expect "all removed" 0 out "0 applications in $D (0 added, 0 updated, 2 removed)" -- --quasar "$QW"
n=$(ls -A "$D" | wc -l)
[ "$n" -eq 4 ] && ok || { bad "only foreign files remain ($n)"; ls -A "$D"; }
ls -A "$D" | grep -q '\.tmp$' && bad "temporary files left" || ok

# ---- target directory --------------------------------------------------------------------

bundle "$U" Hello org.example.hello 1.2
expect "--dir" 0 out "1 application in $W/x/y/z (1 added" -- --quasar "$QW" --dir "$W/x/y/z"
[ -f "$W/x/y/z/quasar-org.example.hello.desktop" ] && ok || bad "--dir creates the directory"
XDG=$W/xdg expect "XDG_DATA_HOME" 0 out "1 application in $W/xdg/applications" -- --quasar "$QW"
XDG=relative expect "relative XDG_DATA_HOME ignored" 0 out "in $D" -- --quasar "$QW"
env -i PATH="$PATH" "$E" --quasar "$QW" >out 2>err
st=$?
[ $st -eq 2 ] && grep -qF "no absolute XDG_DATA_HOME or HOME" err && ok || bad "no HOME (status $st)"
touch "$W/file"
expect "directory is a file" 4 err "cannot create $W/file/apps" -- --quasar "$QW" --dir "$W/file/apps"
if [ "$(id -u)" -ne 0 ]; then
    mkdir "$W/ro" && chmod 555 "$W/ro"
    expect "read-only directory" 4 err "cannot write $W/ro/.quasar-org.example.hello.desktop.tmp" -- --quasar "$QW" --dir "$W/ro"
    chmod 755 "$W/ro"
else
    # root writes anyway; a directory in the way of the temporary file fails instead.
    mkdir -p "$W/ro/.quasar-org.example.hello.desktop.tmp"
    expect "unwritable temporary file" 4 err "cannot write $W/ro/.quasar-org.example.hello.desktop.tmp" -- --quasar "$QW" --dir "$W/ro"
fi
mkdir -p "$W/blocked/quasar-org.example.hello.desktop"
expect "entry path is a directory" 4 err "$W/blocked/quasar-org.example.hello.desktop" -- --quasar "$QW" --dir "$W/blocked"

# ---- --notify -----------------------------------------------------------------------------
# A stand-in busctl records its arguments, one per line, then a line "--".
# Like busctl (getopt), it takes any argument before "--" that starts with
# "-" as an option, and knows only --user and --auto-start=no: a call whose arguments are not
# behind "--" fails as it does with busctl ("-1" is not an option).
mkdir -p "$W/fake"
cat > "$W/fake/busctl" <<STANDIN
#!/bin/sh
for a in "\$@"; do printf "%s\\n" "\$a"; done >> "$W/busctl.log"
echo -- >> "$W/busctl.log"
for a in "\$@"; do
    case \$a in
        --) break ;;
        --user|--auto-start=no) ;;
        -?*) echo "busctl: invalid option \$a" >&2; exit 1 ;;
    esac
done
[ -z "\${BUSCTL_FAIL:-}" ] || { echo "no bus" >&2; exit 1; }
STANDIN
chmod +x "$W/fake/busctl"
# n [VAR=VALUE...] -- ARGS...: the tool with the stand-in, in a clean environment.
n() {
    vars=""
    while [ "$1" != "--" ]; do vars="$vars $1"; shift; done
    shift
    env -i PATH="$W/fake:$PATH" HOME="$W/home" $vars "$E" "$@"
}
rm -rf "$W/n" "$W/nu" "$W/busctl.log"
mkdir -p "$W/nu"
printf 'applications = %s\n' "$W/nu" > "$W/qn.conf"
printf '#!/bin/sh\nexec "%s" --config "%s" "$@"\n' "$Q" "$W/qn.conf" > "$W/qn"
chmod +x "$W/qn"
bundle "$W/nu" "Tom & <Jerry's>" org.example.tom 1.0
n -- --quasar "$W/qn" --dir "$W/n" --notify -q >out 2>err
[ $? -eq 0 ] && [ -e "$W/n/quasar-org.example.tom.desktop" ] && ok || bad "--notify outside a graphical session still writes the entry"
[ ! -e "$W/busctl.log" ] && ok || bad "no notification outside a graphical session"
rm -r "$W/n"
n WAYLAND_DISPLAY= DISPLAY= -- --quasar "$W/qn" --dir "$W/n" --notify -q >out 2>err
[ ! -e "$W/busctl.log" ] && ok || bad "no notification with empty WAYLAND_DISPLAY and DISPLAY"
rm -r "$W/n"
n WAYLAND_DISPLAY=wayland-1 -- --quasar "$W/qn" --dir "$W/n" --notify -q >out 2>err
[ $? -eq 0 ] && [ ! -s err ] && ok || { bad "--notify in a session"; cat err; }
printf '%s\n' --user --auto-start=no call -- org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications Notify \
    'susssasa{sv}i' Quasar 0 application-x-executable "New application" \
    "Tom &amp; &lt;Jerry's&gt; is in the application launcher, run by Quasar." 0 0 -1 -- > "$W/busctl.want"
same "the notification's D-Bus call" "$W/busctl.log" "$W/busctl.want"
rm "$W/busctl.log"
n WAYLAND_DISPLAY=wayland-1 -- --quasar "$W/qn" --dir "$W/n" --notify -q
[ ! -e "$W/busctl.log" ] && ok || bad "no notification when nothing was added"
bundle "$W/nu" Hello org.example.hello 1.2
bundle "$W/nu" Clock org.example.clock 1.0
bundle "$W/nu" Dice org.example.dice 1.0
bundle "$W/nu" Echo org.example.echo 1.0
n DISPLAY=:0 -- --quasar "$W/qn" --dir "$W/n" --notify -q
grep -qx "4 new applications" "$W/busctl.log" && ok || bad "the summary counts the added applications (DISPLAY set)"
grep -qx "Clock, Dice, Echo and 1 other are in the application launcher, run by Quasar." "$W/busctl.log" && ok || { bad "the body names three and counts the rest"; cat "$W/busctl.log"; }
rm "$W/busctl.log"
bundle "$W/nu" Fox org.example.fox 1.0
n WAYLAND_DISPLAY=wayland-1 BUSCTL_FAIL=1 -- --quasar "$W/qn" --dir "$W/n" --notify -q >out 2>err
st=$?
[ $st -eq 0 ] && [ -e "$W/n/quasar-org.example.fox.desktop" ] && ok || bad "a failed notification is not an error (status $st)"
grep -q "warning: the notification was not sent (busctl status 1): no bus" err && ok || { bad "a failed notification is reported"; cat err; }
rm -f "$W/busctl.log"
n WAYLAND_DISPLAY=wayland-1 -- --quasar "$W/qn" --dir "$W/n" -q
bundle "$W/nu" Gnu org.example.gnu 1.0
n WAYLAND_DISPLAY=wayland-1 -- --quasar "$W/qn" --dir "$W/n" -q
[ ! -e "$W/busctl.log" ] && ok || bad "no notification without --notify"

# ---- a graphical application (DD-12) ----------------------------------------------------------

# A Mach-O header with one LC_LOAD_DYLIB of AppKit: Quasar lists the bundle
# as graphical, and its entry runs without a terminal.
G=$W/gui
mkdir -p "$G/Paint.app/Contents/MacOS"
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleExecutable</key><string>main</string><key>CFBundleIdentifier</key><string>org.example.paint</string></dict></plist>\n' > "$G/Paint.app/Contents/Info.plist"
{
    printf '\317\372\355\376\007\000\000\001\003\000\000\000\002\000\000\000\001\000\000\000\130\000\000\000\000\000\000\000\000\000\000\000'
    printf '\014\000\000\000\130\000\000\000\030\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000'
    printf '/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit\000\000\000'
} > "$G/Paint.app/Contents/MacOS/main"
printf '#!/bin/sh\nexec "%s" --config "%s" "$@"\n' "$Q" "$W/qg.conf" > "$W/qg"
chmod +x "$W/qg"
printf 'applications = %s\n' "$G" > "$W/qg.conf"
if "$W/qg" list --tsv | grep -q '	graphical$'; then ok; else bad "Quasar lists Paint as graphical"; "$W/qg" list --tsv; fi
expect "graphical entry" 0 out "1 application in $W/g (1 added" -- --quasar "$W/qg" --dir "$W/g"
cat > want-paint <<EOF
[Desktop Entry]
Type=Application
Version=1.5
Name=Paint
Comment=macOS application, run by Quasar
Exec="$W/qg" open "org.example.paint"
TryExec=$W/qg
Terminal=false
Icon=application-x-executable
StartupWMClass=quasar.org.example.paint
Categories=Utility;X-Quasar;
X-Quasar-Bundle=$G/Paint.app
X-Quasar-Generated=true
EOF
same "Paint entry" "$W/g/quasar-org.example.paint.desktop" want-paint

# ---- quasar failures and usage --------------------------------------------------------------

expect "quasar missing" 3 err "cannot run $W/none (not found)" -- --quasar "$W/none" --dir "$W/t"
printf '#!/bin/sh\necho broken >&2\nexit 5\n' > "$W/fails"; chmod +x "$W/fails"
expect "quasar fails" 3 err "'$W/fails list --tsv' failed with status 5" -- --quasar "$W/fails" --dir "$W/t"
printf '#!/bin/sh\necho "not a row"\n' > "$W/garbage"; chmod +x "$W/garbage"
expect "quasar garbage" 3 err "not six or seven tab-separated fields" -- --quasar "$W/garbage" --dir "$W/t"
printf '#!/bin/sh\nexit 0\n' > "$W/empty"; chmod +x "$W/empty"
expect "no applications" 0 out "0 applications in $W/t" -- --quasar "$W/empty" --dir "$W/t"
expect "help" 0 out "usage: quasar-app-entries" -- --help
expect "unknown argument" 2 err "unknown argument '--bogus'" -- --bogus
expect "missing value" 2 err "--dir needs a value" -- --dir
expect "empty value" 2 err "--quasar needs a value" -- --quasar ""
expect "control character" 2 err "--quasar has a control character" -- --quasar "$(printf 'a\tb')"

echo "desktop entry tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
