#!/bin/sh
# The Foundation suite (docs/FOUNDATION.md §4): run.sh QUASAR SDK WORKDIR.
#
# Each program in programs/ is built with the SDK's quasar-cc (clang and
# ld64.lld, the SDK's headers and link stubs, no Apple SDK) and run under
# quasar; its output and exit status are checked against expected/.
#
# - Under ARC with exceptions, for macOS 10.13, 11 and 14 at -O2, for 11 at
#   -O0, and for 11 with chained fixups: foundation.m (O5's classes) and
#   F1's sets.m, charsets.m, misc.m and text.m. Their negative cases
#   (refused arguments, ranges, immutable receivers, invalid UTF-8) are
#   caught in the programs and printed by name.
# - realapi.m (docs/REAL_APPLICATIONS.md R3): the API the first real
#   application needed: a subclass of NSMutableDictionary, NSAssertionHandler,
#   NSAppleScript's error path, NSURL resource values; its messages on
#   standard error are checked too.
# - Under manual retain and release, at -O0 and -O2: mrc.m, the ownership
#   of F1's classes (what they retain and when they release it).
# - The leak check: leaks.m runs F1's classes for 1 and for 300 rounds,
#   each in an autorelease pool, with QUASAR_LEAK_CHECK=1; the objects
#   still alive at exit (CoreFoundation and Objective-C) must be the same
#   in both runs (caches made once are alive in both, so any difference
#   is a leak per round), and the counts must not grow with the rounds.
#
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
tool clang >/dev/null && tool ld64.lld >/dev/null || { echo "SKIP: the Foundation suite needs clang and ld64.lld"; exit 0; }
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: the Foundation suite needs an x86_64 host"
    exit 0
fi
case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
CC=$SDK/bin/quasar-cc
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# build NAME ARGS...: compiles and links with quasar-cc; a failure is a
# failed test (and NAME is not run).
build() {
    name=$1
    shift
    if "$CC" -Wall -Werror -framework Foundation -framework CoreFoundation -lobjc "$@" -o "$name" >"$name.log" 2>&1; then
        ok
    else
        bad "build $name"
        sed 's/^/  | /' "$name.log" | head -10
    fi
}

# expect NAME STATUS FILE -- COMMAND...: stdout must equal FILE and the
# exit status must be STATUS.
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

ARC="-fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions"
# url.m needs a subdirectory "sub" of the working directory.
mkdir -p sub
for prog in foundation sets charsets misc text dates calendar locale url files plist json archive dispatch runloop threads operations kvc kvo predicate undo regex numfmt datefmt attr task descriptors realapi desktop; do
    for t in 10.13 11 14; do
        build "$prog-$t" -target "x86_64-apple-macos$t" -O2 $ARC "$P/$prog.m"
    done
    build "$prog-O0" -O0 $ARC "$P/$prog.m"
    build "$prog-chained" -O2 $ARC -Wl,-fixup_chains "$P/$prog.m"
    for v in 10.13 11 14 O0 chained; do
        [ -x "$prog-$v" ] || continue
        expect "$prog-$v" 0 "$E/$prog.txt" -- "$Q" run "./$prog-$v"
    done
done

# realapi.m's messages on standard error: the assertion failures, logged
# as NSLog does, and NSAppleScript's warnings.
if [ -x realapi-11 ]; then
    "$Q" run ./realapi-11 >/dev/null 2>err.txt
    for w in "*** Assertion failure in -[Checker check:], $P/realapi.m:" "*** Assertion failure in +[Checker classCheck], " \
             "*** Assertion failure in cfunction(), " "*** Assertion failure in direct(), f.m:12" \
             "quasar: warn: NSAppleScript: compileAndReturnError:: AppleScript is not available in Quasar"; do
        if grep -qF "$w" err.txt; then ok; else bad "realapi: no message $w"; fi
    done
fi

# desktop.m's messages on standard error: the delivered notifications,
# logged (Quasar shows no desktop notifications yet: REAL_APPLICATIONS.md
# RD-10).
if [ -x desktop-11 ]; then
    "$Q" run ./desktop-11 >/dev/null 2>err.txt
    for w in "NSUserNotification: Done: The script finished (Quasar shows no desktop notifications yet)" \
             "NSUserNotification: Second (Quasar shows no desktop notifications yet)"; do
        if grep -qF "$w" err.txt; then ok; else bad "desktop: no message $w"; fi
    done
fi

# The system time zone (dates.m's system mode): TZ set to a name, to
# ":name", to an absolute path, to a POSIX rule and to nothing valid (GMT,
# with a warning), and unset (the zone /etc/localtime links to).
if [ -x dates-11 ] && [ -f /usr/share/zoneinfo/Europe/Berlin ]; then
    tzcase() {   # tzcase LABEL WANT-FILE TZ-SETTING...
        label=$1 file=$2
        shift 2
        expect "system zone $label" 0 "$file" -- env "$@" "$Q" run ./dates-11 system "$want"
    }
    want=Europe/Berlin; printf 'system Europe/Berlin matches 1 offset at 1720000000 7200\n' >tz1.txt
    cat "$E/dates-system-tail.txt" >>tz1.txt
    tzcase name tz1.txt TZ=Europe/Berlin
    want=Asia/Kolkata; printf 'system Asia/Kolkata matches 1 offset at 1720000000 19800\n' >tz2.txt
    cat "$E/dates-system-tail.txt" >>tz2.txt
    tzcase colon tz2.txt TZ=:Asia/Kolkata
    want=/usr/share/zoneinfo/America/New_York; printf 'system /usr/share/zoneinfo/America/New_York matches 1 offset at 1720000000 -14400\n' >tz3.txt
    cat "$E/dates-system-tail.txt" >>tz3.txt
    tzcase path tz3.txt TZ=/usr/share/zoneinfo/America/New_York
    want='XST3XDT,M3.2.0,M11.1.0'; printf 'system XST3XDT,M3.2.0,M11.1.0 matches 1 offset at 1720000000 -7200\n' >tz4.txt
    cat "$E/dates-system-tail.txt" >>tz4.txt
    tzcase rule tz4.txt 'TZ=XST3XDT,M3.2.0,M11.1.0'
    want=GMT; printf 'system GMT matches 1 offset at 1720000000 0\n' >tz5.txt
    cat "$E/dates-system-tail.txt" >>tz5.txt
    tzcase invalid tz5.txt TZ=Nowhere/Never
    if grep -q 'names no time zone' err.txt; then ok; else bad "system zone invalid: no warning"; fi
    link=$(readlink /etc/localtime 2>/dev/null)
    case $link in
    */zoneinfo/*)
        want=${link#*zoneinfo/}
        z=$(TZ=$want date -d @1720000000 +%z)
        hh=$(printf '%s' "$z" | cut -c2-3 | sed 's/^0//')
        mm=$(printf '%s' "$z" | cut -c4-5 | sed 's/^0//')
        secs=$((hh * 3600 + mm * 60))
        case $z in -*) secs=$((0 - secs)) ;; esac
        printf 'system %s matches 1 offset at 1720000000 %s\n' "$want" "$secs" >tz6.txt
        cat "$E/dates-system-tail.txt" >>tz6.txt
        expect "system zone unset" 0 tz6.txt -- env -u TZ "$Q" run ./dates-11 system "$want"
        ;;
    *) echo "SKIP: system zone unset (/etc/localtime is not a link into zoneinfo)" ;;
    esac
else
    echo "SKIP: the system zone cases need tzdata"
fi

# Bundles (bundle.m, F3c): BundleTest.app, installed in an applications
# directory and run through `quasar open`, reads its Info.plist (every
# value type), its resources (in subdirectories, Base.lproj and en.lproj)
# and bundles beside it (a flat one with a binary Info.plist, one whose
# Info.plist is malformed, a plain directory); the same program run outside a bundle has its
# directory as the main bundle.
for v in 11 O0; do
    case $v in
    11) build "bundle-$v" -target x86_64-apple-macos11 -O2 $ARC "$P/bundle.m" ;;
    O0) build "bundle-$v" -O0 $ARC "$P/bundle.m" ;;
    esac
    [ -x "bundle-$v" ] || continue
    A=$W/bapps-$v
    R=$A/BundleTest.app/Contents/Resources
    mkdir -p "$A/BundleTest.app/Contents/MacOS" "$R/sub dir" "$R/Base.lproj" "$R/en.lproj" "$R/de.lproj" \
        "$A/others/Flat.bundle" "$A/others/Broken.app/Contents" "$W/bare-$v"
    cp "bundle-$v" "$A/BundleTest.app/Contents/MacOS/BundleTest"
    cat >"$A/BundleTest.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>BundleTest</string>
	<key>CFBundleIdentifier</key>
	<string>org.quasar.bundletest</string>
	<key>CFBundleName</key>
	<string>Bundle Test</string>
	<key>CFBundleShortVersionString</key>
	<string>1.2</string>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>Escaped</key>
	<string>&lt;tag&gt; &amp; more</string>
	<key>Cdata</key>
	<string><![CDATA[<raw>]]></string>
	<key>Count</key>
	<integer>42</integer>
	<key>Negative</key>
	<integer>-7</integer>
	<key>Hex</key>
	<integer>0xff</integer>
	<key>Ratio</key>
	<real>0.125</real>
	<key>Yes</key>
	<true/>
	<key>No</key>
	<false/>
	<key>When</key>
	<date>2020-01-01T00:00:00Z</date>
	<key>Blob</key>
	<data>aGkgdGhlcmU=</data>
	<key>List</key>
	<array>
		<string>a</string>
		<string>b</string>
		<string>c</string>
	</array>
	<key>Nested</key>
	<dict>
		<key>Inner</key>
		<array><string>deep value</string></array>
	</dict>
	<key>EmptyArray</key>
	<array/>
	<key>EmptyDict</key>
	<dict/>
	<key>EmptyString</key>
	<string/>
</dict>
</plist>
PLIST
    printf 'hello bundle' >"$R/greeting.txt"
    printf 'x' >"$R/other.txt"
    printf 'deep' >"$R/sub dir/deep.txt"
    printf '"k" = "v";\n' >"$R/Base.lproj/Main.strings"
    printf 'en' >"$R/en.lproj/only-en.txt"
    # Flat.bundle's Info.plist is binary (made with Python's plistlib):
    # {CFBundleIdentifier = org.quasar.flat; CFBundleExecutable = nothing}.
    printf 'bplist00\322\001\002\003\004_\020\022CFBundleIdentifier_\020\022CFBundleExecutable_\020\017org.quasar.flatWnothing\010\015"7I\000\000\000\000\000\000\001\001\000\000\000\000\000\000\000\005\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000Q' \
        >"$A/others/Flat.bundle/Info.plist"
    printf 'inside' >"$A/others/Flat.bundle/inside.txt"
    printf '<plist><dict><key>CFBundleIdentifier</key></dict></plist>\n' >"$A/others/Broken.app/Contents/Info.plist"
    mkdir -p "$A/others/Array.bundle"
    printf '<plist><array><string>x</string></array></plist>\n' >"$A/others/Array.bundle/Info.plist"
    printf 'applications = %s\n' "$A" >"$W/bapps-$v.conf"
    expect "bundle-$v app" 0 "$E/bundle-app.txt" -- env LANGUAGE=en QUASAR_CONFIG="$W/bapps-$v.conf" "$Q" open BundleTest app
    if grep -q 'Broken.app/Contents/Info.plist: ignored (a <key> without a value at byte' err.txt; then ok; else
        bad "bundle-$v: no warning for the malformed Info.plist"
        sed 's/^/  | /' err.txt | head -5
    fi
    if grep -q 'Array.bundle/Info.plist: ignored (the top level is not a dictionary' err.txt; then ok; else bad "bundle-$v: no warning for an Info.plist that is not a dictionary"; fi
    cp "bundle-$v" "$W/bare-$v/bundle-bare"
    printf 'n' >"$W/bare-$v/neighbour.txt"
    expect "bundle-$v bare" 0 "$E/bundle-bare.txt" -- env LANGUAGE=en "$Q" run "$W/bare-$v/bundle-bare"
done

# NSProcessInfo (process.m): arguments and environment as given, the
# host's name, CPUs, memory and uptime as the host reports them, and the
# macOS version from the configuration (default 11.6; QUASAR_MACOS_VERSION
# overrides; a malformed value is refused with status 3).
build process -target x86_64-apple-macos11 -O2 $ARC "$P/process.m"
if [ -x process ]; then
    pcase() {   # pcase LABEL VERSION SETTING...
        label=$1 ver=$2
        shift 2
        full=$ver
        case $ver in *.*.*) ;; *) full=$ver.0 ;; esac
        {
            echo "shared 1"
            echo "arguments 4 [one] [two words] []"
            echo "argv[0] matches 1 name process"
            echo "environment alpha a=b missing 1"
            echo "live set by the program"
            echo "pid 1"
            echo "unique 1 length ok 1"
            echo "host 1"
            echo "cpus 1 1 memory 1"
            echo "uptime 1"
            echo "version $full matches 1 string Version $ver (Quasar)"
            echo "at least same 1 older 1 newer 0 patch 0"
            echo "system 5 NSMACHOperatingSystem thermal 0 low power 0 catalyst 0"
            echo "renamed renamed"
            echo "nil name: NSInvalidArgumentException"
        } >proc.txt
        expect "process $label" 0 proc.txt -- env -u QUASAR_TEST_UNSET QUASAR_TEST_A=alpha QUASAR_TEST_EQ=a=b \
            HOST_NAME="$(uname -n)" HOST_CPUS="$(getconf _NPROCESSORS_ONLN)" \
            HOST_MEMORY="$(($(getconf _PHYS_PAGES) * $(getconf PAGESIZE)))" HOST_UPTIME="$(cut -d' ' -f1 /proc/uptime)" \
            WANT_VERSION="$full" "$@" "$Q" run ./process one "two words" ""
    }
    pcase default 11.6
    pcase configured 12.3.1 QUASAR_MACOS_VERSION=12.3.1
    printf 'macos.version = 13.0\n' >mac.conf
    pcase file 13.0 QUASAR_CONFIG="$W/mac.conf"
    env QUASAR_MACOS_VERSION=13 "$Q" run ./process >/dev/null 2>err.txt
    st=$?
    if [ "$st" -eq 3 ] && grep -q "QUASAR_MACOS_VERSION '13' is not a version" err.txt; then ok; else bad "process: malformed QUASAR_MACOS_VERSION (status $st)"; fi
fi

# The current locale (locale.m's current mode): LC_ALL, then LC_MESSAGES,
# then LANG, without codeset and modifier; C, POSIX, nothing and a value
# that is not an identifier give en_US_POSIX. LANGUAGE lists the preferred
# languages.
if [ -x locale-11 ]; then
    lcase() {   # lcase LABEL EXPECTED-LINE SETTING...
        label=$1
        printf '%s\n' "$2" >lc.txt
        shift 2
        expect "current locale $label" 0 lc.txt -- env -u LC_ALL -u LC_MESSAGES -u LANG -u LANGUAGE "$@" "$Q" run ./locale-11 current
    }
    lcase unset "current en_US_POSIX lang en region US preferred en"
    lcase C "current en_US_POSIX lang en region US preferred en" LANG=C
    lcase POSIX "current en_US_POSIX lang en region US preferred en" LC_ALL=POSIX LANG=de_DE.UTF-8
    lcase LANG "current de_DE lang de region DE preferred de-DE" LANG=de_DE.UTF-8
    lcase LC_ALL "current fr_CA lang fr region CA preferred fr-CA" LANG=de_DE.UTF-8 LC_ALL=fr_CA.UTF-8
    lcase LC_MESSAGES "current it_IT lang it region IT preferred it-IT" LANG=de_DE.UTF-8 LC_MESSAGES=it_IT.UTF-8
    lcase modifier "current sr_RS lang sr region RS preferred sr-RS" LANG=sr_RS.UTF-8@latin
    lcase "modifier alone" "current de_DE lang de region DE preferred de-DE" LANG=de_DE@euro
    lcase LANGUAGE "current de_DE lang de region DE preferred pt-BR en" LANG=de_DE.UTF-8 LANGUAGE=pt_BR:en
    lcase invalid "current en_US_POSIX lang en region US preferred en" 'LANG=!!'
fi

# NSUserDefaults and CFPreferences (F4c): defaults.m, at -O2 and -O0, each
# with a Preferences directory of its own (XDG_DATA_HOME). A first run
# writes every type and checks the search list; a second process reads
# what it wrote, including a change written only at exit; two processes
# writing different keys at once lose none; a file that is not a property
# list is ignored with a warning and replaced; then the CF functions;
# then NSUserDefaultsDidChangeNotification (A11b).
for v in O2 O0; do
    build "defaults-$v" "-$v" $ARC "$P/defaults.m"
    [ -x "defaults-$v" ] || continue
    X=$W/xdg-$v
    rm -rf "$X"
    D="env XDG_DATA_HOME=$X $Q run ./defaults-$v"
    expect "defaults-$v write" 0 "$E/defaults-write.txt" -- $D write -argString fromArgs -argNumber 7 -argArray '(1, 2)' \
        -argDict '{k = v;}' -argBool YES -argBad '(unterminated'
    expect "defaults-$v read" 0 "$E/defaults-read.txt" -- $D read
    $D race A >race-a.txt 2>&1 &
    $D race B >race-b.txt 2>&1
    wait
    if [ "$(cat race-a.txt race-b.txt)" = "$(printf 'race A done\nrace B done')" ]; then ok; else
        bad "defaults-$v race: $(cat race-a.txt race-b.txt)"
    fi
    expect "defaults-$v count" 0 "$E/defaults-count.txt" -- $D count
    printf 'not a property list' >"$X/quasar/Library/Preferences/defaults-$v.plist"
    expect "defaults-$v corrupt" 0 "$E/defaults-corrupt.txt" -- $D corrupt
    if grep -q "defaults-$v.plist: preferences ignored" err.txt; then ok; else bad "defaults-$v corrupt: no warning"; fi
    expect "defaults-$v cf" 0 "$E/defaults-cf.txt" -- $D cf
    expect "defaults-$v notify" 0 "$E/defaults-notify.txt" -- $D notify
done

# Damaged archives (F4d): 3000 copies of an archive with a few bytes
# changed, each decoded securely and not, with no crash.
if [ -x archive-11 ]; then
    if "$Q" run ./archive-11 fuzz 3000 >out.txt 2>err.txt && grep -q "^fuzz 3000 done" out.txt; then ok; else
        bad "archive fuzz: status $?"; tail -5 err.txt
    fi
fi

# Dispatch (F5a): the checks again 25 times (threads make each run
# different), the ordering, group, barrier and semaphore checks 200 times
# in one process, and the misuse that stops a program on macOS: each
# stops with status 134 (SIGABRT) and libdispatch's message.
if [ -x dispatch-11 ]; then
    i=0
    while [ $i -lt 25 ]; do
        i=$((i + 1))
        if "$Q" run ./dispatch-11 >out.txt 2>err.txt && cmp -s out.txt "$E/dispatch.txt"; then ok; else
            bad "dispatch run $i"; diff "$E/dispatch.txt" out.txt | head -5; tail -3 err.txt
        fi
    done
    expect "dispatch stress" 0 "$E/dispatch-stress.txt" -- "$Q" run ./dispatch-11 stress 200
    for m in sync-self:"dispatch_sync called on queue already owned by current thread" \
             sync-main:"dispatch_sync called on queue already owned by current thread" \
             leave:"unbalanced call to dispatch_group_leave()" \
             resume:"over-resume of an object"; do
        expect "dispatch ${m%%:*}" 134 /dev/null -- "$Q" run ./dispatch-11 "${m%%:*}"
        if grep -qF "libdispatch: ${m#*:}" err.txt; then ok; else bad "dispatch ${m%%:*}: no message"; sed 's/^/  | /' err.txt | head -3; fi
    done
fi

# Run loops (F5b): runloop.m again 25 times (its timers and threads make
# each run different).
if [ -x runloop-11 ]; then
    i=0
    while [ $i -lt 25 ]; do
        i=$((i + 1))
        if "$Q" run ./runloop-11 >out.txt 2>err.txt && cmp -s out.txt "$E/runloop.txt"; then ok; else
            bad "runloop run $i"; diff "$E/runloop.txt" out.txt | head -5; tail -3 err.txt
        fi
    done
    for w in "CFRunLoopAddTimer: a timer can be in one run loop only; not added" "CFRunLoopSourceCreate: version 1 (Mach port) sources are not supported"; do
        if grep -qF "$w" err.txt; then ok; else bad "runloop: no warning $w"; fi
    done
fi

# Notifications, threads and locks (F5c): threads.m again 25 times, and
# the two lock warnings (unlocking an unlocked NSLock and NSConditionLock).
if [ -x threads-11 ]; then
    i=0
    while [ $i -lt 25 ]; do
        i=$((i + 1))
        if "$Q" run ./threads-11 >out.txt 2>err.txt && cmp -s out.txt "$E/threads.txt"; then ok; else
            bad "threads run $i"; diff "$E/threads.txt" out.txt | head -5; tail -3 err.txt
        fi
    done
    for w in "*** -[NSLock unlock]: unlocked when not locked" "*** -[NSConditionLock unlock]: unlocked when not locked"; do
        if grep -qF -- "$w" err.txt; then ok; else bad "threads: no warning $w"; fi
    done
fi

# Operation queues (F5d): operations.m again 25 times (its queues run on
# the dispatch workers, so each run is scheduled differently).
if [ -x operations-11 ]; then
    i=0
    while [ $i -lt 25 ]; do
        i=$((i + 1))
        if "$Q" run ./operations-11 >out.txt 2>err.txt && cmp -s out.txt "$E/operations.txt"; then ok; else
            bad "operations run $i"; diff "$E/operations.txt" out.txt | head -5; tail -3 err.txt
        fi
    done
fi

# Localized strings (F4e): localize.m with Loc.bundle (development
# region en; en, fr and de; tables as OpenStep text, UTF-16 in both byte
# orders and binary; malformed tables) and the program's own directory as
# its main bundle. LANGUAGE chooses French, then a language the bundle
# lacks (the development region), then the argument domain's
# AppleLanguages wins over LANGUAGE.
build localize -O2 $ARC "$P/localize.m"
if [ -x localize ]; then
    rm -rf "$W/loc"
    L=$W/loc/Loc.bundle
    mkdir -p "$L/en.lproj" "$L/fr.lproj" "$L/de.lproj" "$L/Base.lproj" "$W/loc/bare/en.lproj"
    cat >"$L/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>org.quasar.loc</string>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleName</key>
	<string>Thing</string>
</dict>
</plist>
PLIST
    printf '/* English */\n"hello" = "Hello";\n"escapes" = "tab\\there \\"quoted\\" \\U00e9";\n"only-en" = "English only";\n' >"$L/en.lproj/Localizable.strings"
    printf '"hello" = "Bonjour";\n"escapes" = "fr";\n' >"$L/fr.lproj/Localizable.strings"
    printf '"hello" = "Hallo";\n' >"$L/de.lproj/Localizable.strings"
    printf '"title" = "English title";\n' >"$L/en.lproj/Other.strings"
    printf '"title" = "Titre";\n' >"$L/fr.lproj/Other.strings"
    printf '"CFBundleName" = "Chose";\n' >"$L/fr.lproj/InfoPlist.strings"
    printf '"CFBundleName" = "Ding";\n' >"$L/de.lproj/InfoPlist.strings"
    # UTF-16LE with a byte order mark: "wide" = "\u00e9t\u00e9";
    printf '\377\376"\000w\000i\000d\000e\000"\000 \000=\000 \000"\000\351\000t\000\351\000"\000;\000\n\000' >"$L/Base.lproj/Wide.strings"
    # UTF-16BE with a byte order mark: "big" = "\u03a9"; and one with an odd
    # number of bytes, which is refused.
    printf '\376\377\000"\000b\000i\000g\000"\000=\000"\003\251\000"\000;' >"$L/Base.lproj/WideBE.strings"
    printf '\376\377\000"\000k\000"\000=\000"\000v\000"\000;\000' >"$L/Base.lproj/BadWide.strings"
    # Binary (made with Python's plistlib): {packed = "binary value"}.
    printf 'bplist00\321\001\002Vpacked\134binary value\010\013\022\000\000\000\000\000\000\001\001\000\000\000\000\000\000\000\003\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\037' >"$L/Base.lproj/Packed.strings"
    printf '"x" = ;\n' >"$L/Base.lproj/Broken.strings"
    printf 'en' >"$L/en.lproj/flag.txt"
    printf 'fr' >"$L/fr.lproj/flag.txt"
    printf '"main-key" = "main value";\n' >"$W/loc/bare/en.lproj/Localizable.strings"
    cp localize "$W/loc/bare/localize"
    LENV="env -u LC_ALL -u LC_MESSAGES -u LANG"
    expect "localize fr" 0 "$E/localize-fr.txt" -- $LENV LANGUAGE=fr:en "$Q" run "$W/loc/bare/localize" "$W/loc/Loc.bundle"
    for w in "Broken.strings: ignored (expected a string at byte 6)" "BadWide.strings: ignored (UTF-16 text that does not decode)"; do
        if grep -qF "$w" err.txt; then ok; else bad "localize: no warning $w"; fi
    done
    expect "localize development region" 0 "$E/localize-ja.txt" -- $LENV LANGUAGE=ja "$Q" run "$W/loc/bare/localize" "$W/loc/Loc.bundle"
    expect "localize arguments" 0 "$E/localize-args.txt" -- $LENV LANGUAGE=fr "$Q" run "$W/loc/bare/localize" "$W/loc/Loc.bundle" -AppleLanguages '(de)'
fi

for o in O0 O2; do
    build "mrc-$o" "-$o" -fno-objc-arc "$P/mrc.m"
    [ -x "mrc-$o" ] && expect "mrc-$o" 0 "$E/mrc.txt" -- "$Q" run "./mrc-$o"
done

build leaks -O2 $ARC "$P/leaks.m"
if [ -x leaks ]; then
    expect "leaks-1" 0 "$E/leaks-1.txt" -- env XDG_DATA_HOME="$W/xdg-leaks" QUASAR_LEAK_CHECK=1 "$Q" run ./leaks 1
    one=$(grep '^quasar: live objects at exit' err.txt)
    expect "leaks-300" 0 "$E/leaks-300.txt" -- env XDG_DATA_HOME="$W/xdg-leaks" QUASAR_LEAK_CHECK=1 "$Q" run ./leaks 300
    many=$(grep '^quasar: live objects at exit' err.txt)
    if [ -n "$one" ] && [ "$one" = "$many" ]; then ok; else
        bad "leaks: after 1 round: '$one'; after 300 rounds: '$many'"
    fi
    # The check itself: without QUASAR_LEAK_CHECK nothing is reported.
    env XDG_DATA_HOME="$W/xdg-leaks" "$Q" run ./leaks 1 >/dev/null 2>err.txt
    if grep -q 'live objects' err.txt; then bad "leaks: reported without QUASAR_LEAK_CHECK"; else ok; fi
fi

echo "foundation tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
