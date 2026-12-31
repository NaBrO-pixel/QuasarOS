#!/bin/sh
# Application registry tests (`quasar list`, `quasar open`): run.sh QUASAR WORKDIR.
#
# Builds .app bundles around small x86_64 Mach-O programs made with clang
# and ld64.lld (no Apple SDK, header or binary; see tests/run/run.sh), puts
# them in two applications directories, and checks what `quasar list`
# reports and what `quasar open` runs, and which bundles are graphical
# (their executable loads AppKit or Cocoa). Negative cases: bundles without an
# Info.plist, with a binary Info.plist, with a missing, arm64, universal or
# non-Mach-O executable, with an unsafe CFBundleExecutable, with a
# damaged load command (not graphical); a bundle hidden
# by an earlier one of the same name; entries that are not bundles; an
# applications "directory" that is a file; unknown names.
#
# Needs clang, ld64.lld and llvm-lipo (LLVM 18 names are tried first) on an
# x86_64 host. Without them the script prints SKIP and exits 0.
set -u
Q=$1
W=$2
pass=0
fail=0

tool() {
    for n in "$1-18" "$1"; do
        if command -v "$n" >/dev/null 2>&1; then echo "$n"; return 0; fi
    done
    return 1
}
CLANG=$(tool clang) && LD=$(tool ld64.lld) && LIPO=$(tool llvm-lipo) || {
    echo "SKIP: application tests need clang, ld64.lld and llvm-lipo"
    exit 0
}
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: application tests need an x86_64 host"
    exit 0
fi

case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
case $W in /*) ;; *) W=$(pwd)/$W ;; esac
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# q ARGS...: quasar in a clean environment with HOME=$W/home.
q() { env -i PATH="$PATH" HOME="$W/home" ${LLVM_PROFILE_FILE:+LLVM_PROFILE_FILE=$LLVM_PROFILE_FILE} "$Q" "$@"; }

# expect NAME STATUS STREAM PATTERN -- ARGS...: STREAM is out or err;
# PATTERN is a fixed string that must appear on it.
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    q "$@" >out 2>err
    got=$?
    if [ "$got" -eq "$want" ] && grep -qF -- "$pattern" "$stream"; then
        ok
    else
        bad "$name (status $got, want $want; want '$pattern' on std$stream)"
        sed 's/^/  out: /' out | head -8
        sed 's/^/  err: /' err | head -5
    fi
}

build() {
    "$@" >build.log 2>&1 || { echo "FAIL: fixture build: $*"; cat build.log; exit 1; }
}
CC="$CLANG -target x86_64-apple-macos11 -O1 -fno-builtin -c"
LINK="$LD -arch x86_64 -platform_version macos 11.0 11.0"

# ---- programs ---------------------------------------------------------------------

cat > sys.c <<'EOF'
/* Names only: Quasar binds these imports to its own libSystem subset. */
void printf(void) {}
void stub_binder(void) __asm__("dyld_stub_binder");
void stub_binder(void) {}
EOF
build $CC sys.c -o sys.o
build $LINK -dylib -install_name /usr/lib/libSystem.B.dylib -current_version 1311.0 sys.o -o libSystem.dylib

# prog NAME TEXT STATUS: a program that prints TEXT and its arguments and
# exits with STATUS.
prog() {
    cat > "$1.c" <<EOF
int printf(const char *, ...);
int main(int argc, char **argv) {
    printf("%s\n", "$2");
    for (int i = 1; i < argc; i++) printf("arg %d: %s\n", i, argv[i]);
    return $3;
}
EOF
    build $CC "$1.c" -o "$1.o"
    build $LINK "$1.o" libSystem.dylib -o "$1"
}
prog hello "hello from the user's Hello.app" 3
prog syshello "hello from the system's Hello.app" 0
prog tool "tool runs" 0
build "$CLANG" -target arm64-apple-macos11 -c hello.c -o hello-arm64.o
build "$CLANG" -target arm64-apple-macos11 -c sys.c -o sys-arm64.o
build "$LD" -arch arm64 -platform_version macos 11.0 11.0 -dylib -install_name /usr/lib/libSystem.B.dylib sys-arm64.o -o libSystem-arm64.dylib
build "$LD" -arch arm64 -platform_version macos 11.0 11.0 hello-arm64.o libSystem-arm64.dylib -o hello-arm64
build "$LIPO" -create hello hello-arm64 -output hello-fat
build "$LIPO" -create hello-arm64 -output arm-fat
# Graphical programs: one loading AppKit, one loading Cocoa weakly (stub
# dylibs with the frameworks' install names; nothing of theirs is called).
echo 'void NSBeep(void) {}' > ui.c
build $CC ui.c -o ui.o
build $LINK -dylib -install_name /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit ui.o -o AppKit.dylib
build $LINK -dylib -install_name /System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa ui.o -o Cocoa.dylib
build $CC hello.c -o window.o
build $LINK window.o libSystem.dylib AppKit.dylib -o window
build $LINK window.o libSystem.dylib -weak_library Cocoa.dylib -o weakcocoa
# Universal: the AppKit program with an arm64 slice; graphical by its x86_64 slice.
build "$LIPO" -create window hello-arm64 -output window-fat
# The same program with its first load command's size zeroed: the walk
# stops there, so it is not graphical (quasar run reports the damage).
cp window damaged
printf '\000\000\000\000' | dd of=damaged bs=1 seek=36 conv=notrunc 2>/dev/null

# ---- bundles ----------------------------------------------------------------------

# plist DIR EXECUTABLE [ID [VERSION]]: an XML Info.plist.
plist() {
    mkdir -p "$1/Contents/MacOS"
    {
        echo '<?xml version="1.0" encoding="UTF-8"?>'
        echo '<plist version="1.0">'
        echo '<dict>'
        echo "  <key>CFBundleExecutable</key>"
        echo "  <string>$2</string>"
        [ -n "${3:-}" ] && printf '  <key>CFBundleIdentifier</key>\n  <string>%s</string>\n' "$3"
        [ -n "${4:-}" ] && printf '  <key>CFBundleShortVersionString</key>\n  <string>%s</string>\n' "$4"
        echo '</dict>'
        echo '</plist>'
    } > "$1/Contents/Info.plist"
}
# app DIR PROGRAM EXECUTABLE [ID [VERSION]]
app() {
    plist "$1" "$3" "${4:-}" "${5:-}"
    cp "$2" "$1/Contents/MacOS/$3"
}

U=$W/user/Applications
S=$W/system/Applications
mkdir -p "$U" "$S"
app "$U/Hello.app" hello Hello org.example.hello 1.2
app "$S/Hello.app" syshello Hello org.example.syshello 9.0
app "$S/Tool.app" tool tool org.example.tool 0.1
app "$S/Plain.app" tool Plain                       # no identifier or version
app "$S/Arm.app" hello-arm64 Arm org.example.arm
app "$S/Fat.app" hello-fat Fat org.example.fat
app "$S/ArmFat.app" arm-fat ArmFat org.example.armfat
app "$S/FatWindow.app" window-fat FatWindow org.example.fatwindow
plist "$S/Missing.app" Missing org.example.missing
plist "$S/Script.app" run org.example.script
printf '#!/bin/sh\necho no\n' > "$S/Script.app/Contents/MacOS/run"
plist "$S/Escape.app" ../../../Tool.app/Contents/MacOS/tool org.example.escape
mkdir -p "$S/NoPlist.app/Contents/MacOS"
# A binary Info.plist (made with Python's plistlib, an independent writer).
mkdir -p "$S/Binary.app/Contents/MacOS"
printf 'bplist00\323\001\002\003\004\005\006_\020\022CFBundleExecutable_\020\022CFBundleIdentifier_\020\032CFBundleShortVersionStringTtool_\020\022org.example.binaryS2.0\010\017$9V[p\000\000\000\000\000\000\001\001\000\000\000\000\000\000\000\007\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000t' > "$S/Binary.app/Contents/Info.plist"
cp tool "$S/Binary.app/Contents/MacOS/tool"
mkdir -p "$S/Corrupt.app/Contents"
printf 'bplist00\001\002' > "$S/Corrupt.app/Contents/Info.plist"
app "$S/Dup.app" tool tool org.example.tool         # same identifier as Tool.app, sorts first
app "$S/Window.app" window Window org.example.window
app "$S/Weak.app" weakcocoa Weak org.example.weak
app "$S/Damaged.app" damaged Damaged org.example.damaged
app "$S/.Hidden.app" tool tool org.example.hidden   # hidden: ignored
echo "not a bundle" > "$S/README.txt"
echo "a file" > "$S/File.app"                       # not a directory: ignored
mkdir -p "$S/.app"                                  # no name: ignored

conf() { printf 'applications = %s\n' "$1" > "$W/q.conf"; }
conf "$U:$S"

# ---- list -------------------------------------------------------------------------

q --config "$W/q.conf" list --tsv >out 2>err
st=$?
# row NAME ID VERSION STATUS BUNDLE EXECUTABLE [KIND]: one line of `list
# --tsv`; KIND is command-line unless given.
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$6" "${7:-command-line}"; }
{
    row Hello org.example.hello 1.2 x86_64 "$U/Hello.app" "$U/Hello.app/Contents/MacOS/Hello"
    row Arm org.example.arm "" "arm64 (not supported)" "$S/Arm.app" "$S/Arm.app/Contents/MacOS/Arm"
    row ArmFat org.example.armfat "" "universal binary without x86_64 code (not supported)" "$S/ArmFat.app" "$S/ArmFat.app/Contents/MacOS/ArmFat"
    row Binary org.example.binary 2.0 x86_64 "$S/Binary.app" "$S/Binary.app/Contents/MacOS/tool"
    row Corrupt "" "" "Info.plist is not a property list" "$S/Corrupt.app" ""
    row Damaged org.example.damaged "" x86_64 "$S/Damaged.app" "$S/Damaged.app/Contents/MacOS/Damaged"
    row Dup org.example.tool "" x86_64 "$S/Dup.app" "$S/Dup.app/Contents/MacOS/tool"
    row Escape org.example.escape "" "Info.plist has no usable CFBundleExecutable" "$S/Escape.app" ""
    row Fat org.example.fat "" x86_64 "$S/Fat.app" "$S/Fat.app/Contents/MacOS/Fat"
    row FatWindow org.example.fatwindow "" x86_64 "$S/FatWindow.app" "$S/FatWindow.app/Contents/MacOS/FatWindow" graphical
    row Hello org.example.syshello 9.0 shadowed "$S/Hello.app" "$S/Hello.app/Contents/MacOS/Hello"
    row Missing org.example.missing "" "executable missing" "$S/Missing.app" "$S/Missing.app/Contents/MacOS/Missing"
    row NoPlist "" "" "no Contents/Info.plist" "$S/NoPlist.app" ""
    row Plain "" "" x86_64 "$S/Plain.app" "$S/Plain.app/Contents/MacOS/Plain"
    row Script org.example.script "" "not a Mach-O executable" "$S/Script.app" "$S/Script.app/Contents/MacOS/run"
    row Tool org.example.tool 0.1 shadowed "$S/Tool.app" "$S/Tool.app/Contents/MacOS/tool"
    row Weak org.example.weak "" x86_64 "$S/Weak.app" "$S/Weak.app/Contents/MacOS/Weak" graphical
    row Window org.example.window "" x86_64 "$S/Window.app" "$S/Window.app/Contents/MacOS/Window" graphical
} > want
if [ $st -eq 0 ] && cmp -s want out && [ ! -s err ]; then ok; else
    bad "list --tsv (status $st)"; diff want out | head -20; head -3 err
fi

expect "list header"      0 out "NAME       VERSION  IDENTIFIER             STATUS" -- --config "$W/q.conf" list
expect "list row"         0 out "Hello      1.2      org.example.hello      x86_64" -- --config "$W/q.conf" list
expect "list path"        0 out "  $U/Hello.app" -- --config "$W/q.conf" list
expect "list no id"       0 out "Plain      -        -                      x86_64" -- --config "$W/q.conf" list
expect "list shadowed"    0 out "Hello      9.0      org.example.syshello   shadowed by an earlier application" -- --config "$W/q.conf" list
if grep -q "Hidden\|README\|File" out; then bad "list shows entries that are not bundles"; else ok; fi

# Search order decides which Hello is first.
conf "$S:$U"
expect "order reversed"   0 out "hello from the system's Hello.app" -- --config "$W/q.conf" open Hello
conf "$U:$S"

# ---- open -------------------------------------------------------------------------

q --config "$W/q.conf" open Hello one "two words" >out 2>err
st=$?
printf "hello from the user's Hello.app\narg 1: one\narg 2: two words\n" > want
if [ $st -eq 3 ] && cmp -s want out; then ok; else bad "open Hello (status $st)"; cat out err | head -6; fi
expect "open by id"       0 out "tool runs" -- --config "$W/q.conf" open org.example.tool
expect "open shadowed id" 0 out "hello from the system's Hello.app" -- --config "$W/q.conf" open org.example.syshello
expect "open no id"       0 out "tool runs" -- --config "$W/q.conf" open Plain
expect "open -v"          0 err "opening $S/Tool.app" -- --config "$W/q.conf" -v open Tool
expect "open options"     0 out "arg 1: --help" -- --config "$W/q.conf" open Tool --help
expect "open arm64"       5 err "$S/Arm.app: arm64 (not supported)" -- --config "$W/q.conf" open Arm
expect "open fat"         3 out "hello from the user's Hello.app" -- --config "$W/q.conf" open Fat
expect "open arm fat"     5 err "$S/ArmFat.app: universal binary without x86_64 code (not supported)" -- --config "$W/q.conf" open ArmFat
expect "open missing exe" 5 err "$S/Missing.app: executable missing" -- --config "$W/q.conf" open Missing
expect "open script"      5 err "$S/Script.app: not a Mach-O executable" -- --config "$W/q.conf" open Script
expect "open escape"      5 err "$S/Escape.app: Info.plist has no usable CFBundleExecutable" -- --config "$W/q.conf" open Escape
expect "open no plist"    5 err "$S/NoPlist.app: no Contents/Info.plist" -- --config "$W/q.conf" open NoPlist
expect "open binary"      0 out "tool runs" -- --config "$W/q.conf" open Binary
expect "open by binary id" 0 out "tool runs" -- --config "$W/q.conf" open org.example.binary
expect "open corrupt"     5 err "$S/Corrupt.app: Info.plist is not a property list" -- --config "$W/q.conf" open Corrupt
expect "open hidden"      2 err "no installed application is named '.Hidden'" -- --config "$W/q.conf" open .Hidden
expect "open file.app"    2 err "no installed application is named 'File'" -- --config "$W/q.conf" open File
expect "open with .app"   2 err "no installed application is named 'Hello.app'" -- --config "$W/q.conf" open Hello.app
expect "open case"        2 err "no installed application is named 'hello'" -- --config "$W/q.conf" open hello

# ---- directories ------------------------------------------------------------------

echo "a file" > "$W/notadir"
conf "$W/notadir:$U"
expect "dir is a file"    0 err "$W/notadir is not a directory; skipped" -- --config "$W/q.conf" list
expect "dir is a file 2"  0 out "Hello  1.2      org.example.hello  x86_64" -- --config "$W/q.conf" list

# Names with control characters are skipped with a warning (they would
# break the --tsv format).
mkdir -p "$W/ctl"
app "$W/ctl/$(printf 'Tab\tName').app" tool tool org.example.tab
app "$W/ctl/$(printf 'New\nLine').app" tool tool org.example.newline
app "$W/ctl/Fine.app" tool tool org.example.fine
conf "$W/ctl"
expect "control name warned" 0 err "$W/ctl: a bundle name with control characters is skipped" -- --config "$W/q.conf" list --tsv
q --config "$W/q.conf" list --tsv >out 2>/dev/null
if [ "$(wc -l < out)" -eq 1 ] && grep -q '^Fine	org.example.fine	' out; then ok; else bad "control names listed"; cat out; fi
expect "control name open" 2 err "no installed application is named 'org.example.tab'" -- --config "$W/q.conf" open org.example.tab
conf "$U:$S"

# The default: <prefix>/Applications, /usr/local/lib/quasar/Applications,
# then <install>/lib/quasar/Applications.
mkdir -p "$W/home/.local/share/quasar/Applications"
app "$W/home/.local/share/quasar/Applications/Mine.app" tool tool org.example.mine 2.0
expect "default user dir" 0 out "Mine  2.0      org.example.mine  x86_64" -- list
expect "default open"     0 out "tool runs" -- open Mine
mkdir -p inst/bin inst/lib/quasar/Applications
cp "$Q" inst/bin/quasar
app inst/lib/quasar/Applications/Sys.app tool tool org.example.sys
env -i PATH="$PATH" HOME="$W/home" "$W/inst/bin/quasar" config >out 2>&1
if grep -qF "applications = $W/home/.local/share/quasar/Applications:/usr/local/lib/quasar/Applications:$W/inst/lib/quasar/Applications    # default" out; then ok; else
    bad "default search path"; cat out
fi
env -i PATH="$PATH" HOME="$W/home" "$W/inst/bin/quasar" open org.example.sys >out 2>&1
if grep -qF "tool runs" out; then ok; else bad "open from the installation's directory"; cat out; fi
# A symbolic link to the program still finds the installation (readlink -f).
ln -s "$W/inst/bin/quasar" "$W/link-quasar"
env -i PATH="$PATH" HOME="$W/home" "$W/link-quasar" open Sys >out 2>&1
if grep -qF "tool runs" out; then ok; else bad "open through a symbolic link"; cat out; fi

echo "application tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
