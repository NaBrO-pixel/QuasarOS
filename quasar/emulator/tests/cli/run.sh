#!/bin/sh
# CLI tests: run.sh QUASAR FIXTURES. Each case runs the real binary in a
# clean environment (HOME in a temporary directory, no XDG_* or QUASAR_*
# variables) and checks the exit status and text on stdout or stderr.
# LLVM_PROFILE_FILE is kept, for coverage builds (make coverage).
set -u
Q=$1
F=$2
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PROF=""
[ -n "${LLVM_PROFILE_FILE:-}" ] && PROF="LLVM_PROFILE_FILE=$LLVM_PROFILE_FILE"
pass=0
fail=0

# expect NAME STATUS STREAM PATTERN -- ARGS...: STREAM is out or err;
# PATTERN is a fixed string that must appear ("" skips the text check).
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    env -i PATH="$PATH" HOME="$T/home" $PROF ${EXTRA_ENV:-} "$Q" "$@" >"$T/out" 2>"$T/err"
    got=$?
    ok=1
    [ "$got" -eq "$want" ] || ok=0
    if [ -n "$pattern" ] && ! grep -qF -- "$pattern" "$T/$stream"; then ok=0; fi
    if [ $ok -eq 1 ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL: $name (status $got, want $want; want '$pattern' on std$stream)"
        sed 's/^/  out: /' "$T/out" | head -5
        sed 's/^/  err: /' "$T/err" | head -5
    fi
}

mkdir -p "$T/home"

# Help and version need no configuration.
expect "no command"        2 out "usage: quasar" --
expect "help"              0 out "usage: quasar" -- help
expect "--help"            0 out "Commands:" -- --help
expect "-h"                0 out "Commands:" -- -h
expect "version"           0 out "quasar 0.1.0-dev (development phase 8 of 8)" -- version
expect "--version"         0 out "quasar 0.1.0-dev" -- --version
expect "version extra"     2 err "'version' takes no arguments" -- version x

# info reports real host data and the build compiler.
expect "info"              0 out "Built with ncc" -- info
expect "info host"         0 out "glibc:" -- info
expect "info honest"       0 out "applications:   none (no AppKit classes yet: docs/FOUNDATION.md)" -- info
expect "info objc"         0 out "Objective-C:    classes, messages, NSObject, ARC, blocks, exceptions; a subset of Foundation (docs/FOUNDATION.md)" -- info
expect "info frameworks"   0 out "frameworks:     C-function subsets of CoreFoundation, Foundation, CoreGraphics, ImageIO, AppKit" -- info
expect "info loader"       0 out "loader     implemented: Mach-O loading and linking" -- info
expect "info prefix"       0 out "prefix:   $T/home/.local/share/quasar" -- info

# config: defaults, file, environment and options, with their sources.
expect "config default"    0 out "log.level = warn    # default" -- config
expect "config file"       0 out "log.level = info    # file" -- --config "$F/valid.conf" config
expect "config prefix"     0 out "prefix = /opt/quasar-test    # file" -- --config "$F/valid.conf" config
expect "config =form"      0 out "# file: $F/valid.conf" -- --config="$F/valid.conf" config
expect "--log-level"       0 out "log.level = trace    # command line" -- --config "$F/valid.conf" --log-level trace config
expect "-v"                0 out "log.level = info    # command line" -- -v config
expect "-vv"               0 out "log.level = debug    # command line" -- -vv config
expect "-q"                0 out "log.level = error    # command line" -- -q config
expect "debug log"         0 err "quasar: debug: configuration file: none" -- --log-level debug config
EXTRA_ENV="QUASAR_LOG=debug" expect "QUASAR_LOG" 0 out "log.level = debug    # environment" -- config
expect "macos.version"     0 out "macos.version = 11.6    # default" -- config
# FD-4: the library directory, <prefix>/Library by default.
expect "library default"   0 out "library = $T/home/.local/share/quasar/Library    # default" -- config
printf 'library = /srv/lib\n' >"$T/lib.conf"
expect "library file"      0 out "library = /srv/lib    # file" -- --config "$T/lib.conf" config
printf 'library = rel\n' >"$T/badlib.conf"
expect "library relative"  3 err "library must be an absolute path" -- --config "$T/badlib.conf" config
EXTRA_ENV="QUASAR_MACOS_VERSION=12.3.1" expect "QUASAR_MACOS_VERSION" 0 out "macos.version = 12.3.1    # environment" -- config
EXTRA_ENV="QUASAR_MACOS_VERSION=12" expect "bad QUASAR_MACOS_VERSION" 3 err "QUASAR_MACOS_VERSION '12' is not a version" -- config
EXTRA_ENV="QUASAR_CONFIG=$F/valid.conf" expect "QUASAR_CONFIG" 0 out "# file: $F/valid.conf" -- config
mkdir -p "$T/home/.config/quasar"
cp "$F/valid.conf" "$T/home/.config/quasar/quasar.conf"
expect "default file"      0 out "# file: $T/home/.config/quasar/quasar.conf" -- config
rm "$T/home/.config/quasar/quasar.conf"
EXTRA_ENV="XDG_DATA_HOME=/xdg" expect "XDG_DATA_HOME" 0 out "prefix = /xdg/quasar    # default" -- config

# Rejected configuration: exit 3 with file and line.
expect "unknown key"       3 err "unknown_key.conf:2: unknown key 'bogus.key'" -- --config "$F/unknown_key.conf" config
expect "duplicate"         3 err "duplicate.conf:2: duplicate key 'prefix'" -- --config "$F/duplicate.conf" config
expect "bad level"         3 err "bad_level.conf:1: log.level 'loud'" -- --config "$F/bad_level.conf" info
expect "malformed"         3 err "malformed.conf:1: expected 'key = value'" -- --config "$F/malformed.conf" doctor
expect "arm64"             3 err "guest.arch 'arm64' is not supported" -- --config "$F/arm64.conf" config
expect "missing --config"  3 err "cannot read configuration file $T/nope.conf: No such file or directory" -- --config "$T/nope.conf" config
EXTRA_ENV="QUASAR_CONFIG=$T/nope.conf" expect "missing QUASAR_CONFIG" 3 err "cannot read configuration file" -- config
EXTRA_ENV="QUASAR_LOG=loud" expect "bad QUASAR_LOG" 3 err "QUASAR_LOG 'loud'" -- config

# Usage errors: exit 2.
expect "unknown command"   2 err "unknown command 'frobnicate'" -- frobnicate
expect "unknown option"    2 err "unknown option '--bogus'" -- --bogus info
expect "--config no value" 2 err "--config needs a value" -- --config
expect "bad --log-level"   2 err "--log-level 'x' is not one of" -- --log-level x config
expect "config extra"      2 err "'config' takes no arguments" -- config extra

# inspect: argument handling and non-Mach-O input. Real Mach-O files are
# covered by tests/macho/run.sh.
expect "inspect no path"   2 err "inspect needs a path: quasar inspect [--symbols] [--objc] [--arch NAME] PATH" -- inspect
expect "inspect two paths" 2 err "inspect takes one path" -- inspect a b
expect "inspect --arch"    2 err "--arch needs a value" -- inspect /bin/true --arch
expect "inspect option"    2 err "inspect: unknown option '--frob'" -- inspect --frob /bin/true
expect "inspect ELF"       5 err "not a Mach-O file (it is an ELF file)" -- inspect /bin/true
expect "inspect missing"   4 err "No such file or directory" -- inspect "$T/nope"
expect "inspect text file" 5 err "not a Mach-O file" -- inspect "$F/valid.conf"

# run: argument handling and non-Mach-O input. Real programs are covered by
# tests/run/run.sh.
expect "run no program"    2 err "run needs a program: quasar run PATH [ARGS...]" -- run
expect "run missing"       2 err "no such file" -- run "$T/nope"
expect "run ELF"           5 err "not a Mach-O file (it is an ELF file)" -- run /bin/true
expect "run text file"     5 err "not a Mach-O file" -- run "$F/valid.conf"
expect "run non-bundle"    5 err "is a directory without Contents/Info.plist" -- run "$T"

# deps: argument handling and non-Mach-O input (programs: tests/run/run.sh).
expect "deps no program"   2 err "deps needs a program: quasar deps [--survey] PATH" -- deps
expect "survey no program" 2 err "deps needs a program: quasar deps [--survey] PATH" -- deps --survey
expect "survey two paths"  2 err "deps takes one path" -- deps --survey /bin/true /bin/true
expect "survey missing"    2 err "no such file" -- deps --survey "$T/nope"
expect "survey ELF"        5 err "not a Mach-O file (it is an ELF file)" -- deps --survey /bin/true
expect "deps two paths"    2 err "deps takes one path" -- deps /bin/true /bin/true
expect "deps missing"      2 err "no such file" -- deps "$T/nope"
expect "deps ELF"          5 err "not a Mach-O file (it is an ELF file)" -- deps /bin/true
expect "deps non-bundle"   5 err "is a directory without Contents/Info.plist" -- deps "$T"

# sdk: information, symbol lists and stubs (the stubs themselves are
# checked by tests/sdk/run.sh).
: >"$T/file"   # a file, so no stubs can be written under it
expect "sdk info"          0 out "libSystem  336  /usr/lib/libSystem.B.dylib" -- sdk info
expect "sdk info CF"       0 out "CoreFoundation  448  /System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation" -- sdk info
expect "sdk info Foundation" 0 out "Foundation  299  /System/Library/Frameworks/Foundation.framework/Versions/C/Foundation" -- sdk info
expect "sdk info objc"     0 out "libobjc  117  /usr/lib/libobjc.A.dylib" -- sdk info
expect "sdk info Cocoa"    0 out "Cocoa  0  /System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa" -- sdk info
expect "sdk symbols Cocoa" 0 out "" -- sdk symbols Cocoa
expect "sdk info CoreServices" 0 out "CoreServices  7  /System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices" -- sdk info
expect "sdk symbols CoreServices" 0 out "_LSRegisterURL" -- sdk symbols CoreServices
expect "sdk info Security" 0 out "Security  3  /System/Library/Frameworks/Security.framework/Versions/A/Security" -- sdk info
expect "sdk symbols Security" 0 out "_AuthorizationCopyRights" -- sdk symbols Security
expect "sdk info WebKit"   0 out "WebKit  4  /System/Library/Frameworks/WebKit.framework/Versions/A/WebKit" -- sdk info
expect "sdk symbols WebKit" 0 out "_OBJC_CLASS_\$_WebView" -- sdk symbols WebKit
expect "sdk info total"    0 out "total: 1883 symbols" -- sdk info
expect "sdk symbols"       0 out "_NSBeep" -- sdk symbols AppKit
expect "sdk symbols lib"   0 out "_memset_pattern16" -- sdk symbols libSystem
expect "sdk symbols objc"  0 out "_objc_msgSend" -- sdk symbols libobjc
expect "sdk no subcommand" 2 err "sdk needs a subcommand: info, symbols LIBRARY or stubs DIR" -- sdk
expect "sdk unknown"       2 err "unknown sdk subcommand 'build'" -- sdk build
expect "sdk info extra"    2 err "'sdk info' takes no arguments" -- sdk info x
expect "sdk symbols none"  2 err "sdk symbols needs one library" -- sdk symbols
expect "sdk symbols bad"   2 err "unknown library 'Metal'" -- sdk symbols Metal
expect "sdk stubs none"    2 err "sdk stubs needs one directory" -- sdk stubs
expect "sdk stubs"         0 out "AppKit  $T/stubs/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit.tbd" -- sdk stubs "$T/stubs"
expect "sdk stubs file"    4 err "$T/file/usr/lib/libSystem.B.tbd" -- sdk stubs "$T/file"

# list and open with no applications installed (tests/apps has the rest).
expect "list empty"        0 out "No applications installed (searched: $T/home/.local/share/quasar/Applications:/usr/local/lib/quasar/Applications:" -- list
expect "list tsv empty"    0 "" "" -- list --tsv
expect "list bad option"   2 err "list: unknown argument '--json'; usage: quasar list [--tsv]" -- list --json
expect "open nothing"      2 err "open needs an application: quasar open NAME [ARGS...]" -- open
expect "open empty"        2 err "open needs an application name" -- open ""
expect "open unknown"      2 err "no installed application is named 'Nope' (see 'quasar list')" -- open Nope
expect "config apps"       0 out "applications = $T/home/.local/share/quasar/Applications:/usr/local/lib/quasar/Applications:" -- config
printf 'applications = relative/Applications\n' >"$T/apps-rel.conf"
printf 'applications = /a::/b\n' >"$T/apps-empty.conf"
printf 'applications = /a\napplications = /b\n' >"$T/apps-dup.conf"
printf 'applications = /a:/b\n' >"$T/apps-ok.conf"
expect "apps relative"     3 err "$T/apps-rel.conf:1: applications directory 'relative/Applications' is not an absolute path" -- --config "$T/apps-rel.conf" list
expect "apps empty part"   3 err "$T/apps-empty.conf:1: applications has an empty directory (check the ':' separators)" -- --config "$T/apps-empty.conf" list
expect "apps duplicate"    3 err "$T/apps-dup.conf:2: duplicate key 'applications'" -- --config "$T/apps-dup.conf" list
expect "apps file"         0 out "applications = /a:/b    # file" -- --config "$T/apps-ok.conf" config
expect "apps missing dirs" 0 out "No applications installed (searched: /a:/b)" -- --config "$T/apps-ok.conf" list

# doctor runs every probe; on an x86_64 Linux host the core checks pass.
# Its exit status depends on the host, so only the report is checked.
env -i PATH="$PATH" HOME="$T/home" $PROF "$Q" doctor >"$T/out" 2>"$T/err"
st=$?
if grep -q '^\[ ok \] host system: Linux' "$T/out" && grep -qE '^[0-9]+ passed, [0-9]+ warnings, [0-9]+ failed$' "$T/out" \
   && { [ $st -eq 0 ] || [ $st -eq 1 ]; } \
   && { ! grep -q '^\[FAIL\]' "$T/out" || [ $st -eq 1 ]; }; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    echo "FAIL: doctor report (status $st)"
    cat "$T/out" "$T/err"
fi

# The drawing line: cairo found (the test image has it), or a warning
# naming the missing library.
env -i PATH="$PATH" HOME="$T/home" $PROF "$Q" doctor >"$T/out" 2>"$T/err"
env -i PATH="$PATH" HOME="$T/home" QUASAR_CAIRO_LIBRARY=/nonexistent/libcairo.so.2 $PROF "$Q" doctor >"$T/out2" 2>"$T/err2"
if grep -qE '^\[ ok \] drawing: cairo 1\.[0-9]+\.[0-9]+ loaded$' "$T/out" \
   && grep -q '^\[warn\] drawing: cairo (libcairo.so.2, or QUASAR_CAIRO_LIBRARY) could not be loaded' "$T/out2"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    echo "FAIL: doctor drawing line"
    grep drawing "$T/out" "$T/out2"
fi

# The images line: gdk-pixbuf found, or a warning naming it.
env -i PATH="$PATH" HOME="$T/home" QUASAR_PIXBUF_LIBRARY=/nonexistent/libgdk_pixbuf-2.0.so.0 $PROF "$Q" doctor >"$T/out3" 2>"$T/err3"
if grep -q '^\[ ok \] images: JPEG through gdk-pixbuf$' "$T/out" \
   && grep -q '^\[warn\] images: gdk-pixbuf (libgdk_pixbuf-2.0.so.0, or QUASAR_PIXBUF_LIBRARY) could not be loaded' "$T/out3"; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    echo "FAIL: doctor images line"
    grep images "$T/out" "$T/out3"
fi

echo "cli tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
