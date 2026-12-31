#!/bin/sh
# SDK tests (docs/SDK.md §7): run.sh QUASAR SDK WORKDIR [NCC]
#
# SDK is the tree `make sdk` assembles. The script checks:
# - the link stubs: one per library, listing exactly `quasar sdk symbols`;
# - every public header compiles on its own as C11 and as C++17 with
#   -Wall -Wextra -Werror -pedantic;
# - every function and variable the headers declare is in the stubs (no
#   header promises what Quasar does not provide), and every framework
#   symbol is declared (one documented exception);
# - every symbol the NovaC bindings declare is in the stubs;
# - struct layouts, in C at compile time and in NovaC at run time;
# - the samples and test programs compile, link and run under `quasar run`
#   with the expected output, in C at -O0 and -O2 and in NovaC;
# - negative cases: an undeclared API, an unsupported constant, a
#   hand-declared missing function (link error), a NovaC panic, a binding
#   the SDK does not have, and driver misuse.
#
# Needs clang, ld64.lld (LLVM 18 names first) and ncc on an x86_64 host;
# prints SKIP without them.
set -u
Q=$1
SDK=$2
W=$3
NCC=${4:-ncc}
HERE=$(cd "$(dirname "$0")" && pwd)
pass=0
fail=0

have() { command -v "$1" >/dev/null 2>&1; }
{ have clang-18 || have clang; } && { have ld64.lld-18 || have ld64.lld; } || {
    echo "SKIP: SDK tests need clang and ld64.lld"
    exit 0
}
have "$NCC" || { echo "SKIP: SDK tests need ncc ('$NCC')"; exit 0; }
if [ "$(uname -m)" != x86_64 ]; then
    echo "SKIP: SDK tests need an x86_64 host"
    exit 0
fi
CLANGXX=$(command -v clang++-18 || command -v clang++ || true)

case $Q in /*) ;; *) Q=$(pwd)/$Q ;; esac
case $SDK in /*) ;; *) SDK=$(pwd)/$SDK ;; esac
case $NCC in */*) NCC=$(cd "$(dirname "$NCC")" && pwd)/$(basename "$NCC") ;; esac
export NCC
CC=$SDK/bin/quasar-cc
NC=$SDK/bin/quasar-ncc
rm -rf "$W"
mkdir -p "$W"
cd "$W" || exit 1

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# expect NAME STATUS FILE -- COMMAND...: as in tests/run/run.sh (lines of
# FILE starting with "~" are fixed strings that must appear instead).
expect() {
    name=$1 want=$2 file=$3
    shift 4
    "$@" >out.txt 2>&1
    got=$?
    if [ "$got" -ne "$want" ]; then
        bad "$name: status $got, want $want"
        sed 's/^/  | /' out.txt | head -20
        return
    fi
    if grep -q '^~' "$file"; then
        miss=0
        while IFS= read -r line; do
            case $line in "~"*) grep -qF -- "${line#\~}" out.txt || { miss=1; echo "  missing: ${line#\~}"; } ;; esac
        done <"$file"
        if [ $miss -eq 0 ]; then ok; else bad "$name: output"; sed 's/^/  | /' out.txt | head -20; fi
    elif cmp -s "$file" out.txt; then
        ok
    else
        bad "$name: output differs"
        diff "$file" out.txt | head -20
    fi
}

# builds NAME COMMAND...: the build must succeed.
builds() {
    name=$1
    shift
    if "$@" >build.log 2>&1; then ok; else bad "$name: build failed"; sed 's/^/  | /' build.log | head -20; fi
}

# refused NAME TEXT COMMAND...: the command must fail, printing TEXT.
refused() {
    name=$1 text=$2
    shift 2
    if "$@" >build.log 2>&1; then
        bad "$name: succeeded, should fail"
    elif grep -qF -- "$text" build.log; then
        ok
    else
        bad "$name: failed without '$text'"
        sed 's/^/  | /' build.log | head -10
    fi
}

LIBS="libSystem CoreFoundation Foundation CoreGraphics AppKit ImageIO CoreText CoreServices Security WebKit libobjc"

# ---- link stubs -------------------------------------------------------------------

for l in $LIBS; do
    "$Q" sdk symbols "$l" >"sym-$l.txt"
done
stub_of() {
    case $1 in
        libSystem) echo "$SDK/lib/stubs/usr/lib/libSystem.tbd" ;;
        libobjc) echo "$SDK/lib/stubs/usr/lib/libobjc.tbd" ;;
        *) echo "$SDK/lib/stubs/System/Library/Frameworks/$1.framework/$1.tbd" ;;
    esac
}
for l in $LIBS; do
    f=$(stub_of "$l")
    if [ -f "$f" ]; then
        sed -n "s/^      - '\(.*\)'$/\1/p" "$f" >"tbd-$l.txt"
        if cmp -s "sym-$l.txt" "tbd-$l.txt"; then ok; else bad "stub $l: symbols differ from 'quasar sdk symbols'"; fi
    else
        bad "stub $l: $f missing"
    fi
done
grep -q "reexported-libraries" "$(stub_of Foundation)" && ok || bad "stub Foundation: no re-export of CoreFoundation"
cmp -s "$(stub_of libobjc)" "$SDK/lib/stubs/usr/lib/libobjc.A.tbd" && ok || bad "stub libobjc: no libobjc.A.tbd like libobjc.tbd"
grep -q "install-name:    '/usr/lib/libobjc.A.dylib'" "$(stub_of libobjc)" && ok || bad "stub libobjc: install name"
sed 's/^_//' sym-*.txt | sort -u >provided.txt

# ---- headers ----------------------------------------------------------------------

HEADERS="CoreFoundation/CoreFoundation.h CoreFoundation/CFBase.h CoreFoundation/CFString.h CoreFoundation/CFArray.h
CoreFoundation/CFDictionary.h CoreFoundation/CFNumber.h CoreFoundation/CFData.h CoreFoundation/CFDate.h
Foundation/Foundation.h CoreGraphics/CoreGraphics.h CoreGraphics/CGGeometry.h CoreGraphics/CGAffineTransform.h
CoreGraphics/CGContext.h CoreGraphics/CGColorSpace.h CoreGraphics/CGColor.h CoreGraphics/CGPath.h CoreGraphics/CGGradient.h CoreGraphics/CGDataProvider.h CoreGraphics/CGImage.h ImageIO/ImageIO.h ImageIO/CGImageSource.h ImageIO/CGImageDestination.h ImageIO/CGImageProperties.h CoreFoundation/CFAttributedString.h CoreGraphics/CGFont.h
CoreText/CoreText.h CoreText/CTFont.h CoreText/CTFontDescriptor.h CoreText/CTFontManager.h CoreText/CTStringAttributes.h CoreServices/CoreServices.h Security/Security.h Security/Authorization.h
CoreText/CTLine.h CoreText/CTRun.h CoreText/CTParagraphStyle.h CoreText/CTFrame.h CoreText/CTFramesetter.h AppKit/AppKit.h stdio.h stdlib.h string.h math.h errno.h fcntl.h unistd.h dlfcn.h
objc/objc.h objc/runtime.h objc/message.h objc/objc-sync.h objc/objc-exception.h objc/NSObject.h Block.h dispatch/dispatch.h"
n=0
for h in $HEADERS; do
    n=$((n + 1))
    printf '#include <%s>\n' "$h" >"h$n.c"
    builds "header $h (C11)" "$CC" -std=c11 -Wall -Wextra -Werror -pedantic -fsyntax-only "h$n.c"
    if [ -n "$CLANGXX" ]; then
        builds "header $h (C++17)" env QUASAR_CLANG="$CLANGXX" "$CC" -x c++ -std=c++17 -Wall -Wextra -Werror -pedantic -fsyntax-only "h$n.c"
    fi
done
[ -n "$CLANGXX" ] || echo "note: clang++ not found; C++ header checks skipped"
# The Objective-C headers also as Objective-C, where id, Class and SEL are
# the compiler's own types.
for h in objc/objc.h objc/runtime.h objc/message.h objc/objc-sync.h objc/objc-exception.h objc/NSObject.h Block.h dispatch/dispatch.h \
         Foundation/Foundation.h $(cd "$SDK/include" && ls Foundation/NS*.h) AppKit/AppKit.h $(cd "$SDK/include" && ls AppKit/NS*.h); do
    n=$((n + 1))
    printf '#include <%s>\n' "$h" >"h$n.m"
    builds "header $h (Objective-C)" "$CC" -Wall -Wextra -Werror -pedantic -fsyntax-only "h$n.m"
done

# Every extern function and variable the headers declare (not the static
# inline helpers), from clang's AST.
for h in $HEADERS; do printf '#include <%s>\n' "$h"; done >all.c
"$CC" -fsyntax-only -Xclang -ast-dump all.c 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' |
    grep -E '^[|`]-(FunctionDecl|VarDecl) ' | grep -v ' implicit ' | grep -v -E "' static( inline)?$|static inline| static cinit$" |
    sed -E "s/^([^']*) ([A-Za-z_0-9]+) '.*/\2/" | sort -u >declared.txt
# AppKit's classes and constants are declared for Objective-C only.
printf '#include <AppKit/AppKit.h>\n' >all.m
"$CC" -fsyntax-only -Xclang -ast-dump all.m 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' |
    grep -E '^[|`]-(FunctionDecl|VarDecl) ' | grep -v ' implicit ' | grep -v -E "' static( inline)?$|static inline| static cinit$" |
    sed -E "s/^([^']*) ([A-Za-z_0-9]+) '.*/\2/" | sort -u >declared-objc.txt
sort -u declared.txt declared-objc.txt >declared-all.txt
mv declared-all.txt declared.txt
if [ "$(wc -l <declared.txt)" -gt 300 ]; then ok; else bad "headers: only $(wc -l <declared.txt) declarations found"; fi
comm -23 declared.txt provided.txt >extra.txt
if [ -s extra.txt ]; then bad "headers declare what Quasar does not provide:"; sed 's/^/  | /' extra.txt; else ok; fi
# Each framework symbol is declared (WebKit's classes are served for
# binaries and not declared, REAL_APPLICATIONS.md RD-5), except those
# clang refers to by itself: the string class word (CFSTR) and the empty collections of the
# literals @[] and @{} (macOS 11 and later).
cat sym-CoreFoundation.txt sym-Foundation.txt sym-CoreGraphics.txt sym-AppKit.txt sym-ImageIO.txt sym-CoreText.txt sym-CoreServices.txt sym-Security.txt | sed 's/^_//' | sort -u |
    grep -v -E '^OBJC_((META)?CLASS|EHTYPE)_\$_' | comm -23 - declared.txt | grep -v -x -e '__CFConstantStringClassReference' -e '__NSArray0__' -e '__NSDictionary0__' >undeclared.txt
if [ -s undeclared.txt ]; then bad "framework symbols without a declaration:"; sed 's/^/  | /' undeclared.txt; else ok; fi
if grep -q "WebView" declared.txt "$SDK"/include/*/*.h 2>/dev/null; then bad "WebKit: declared in the SDK"; else ok; fi
# Each Objective-C class Foundation exports has an @interface.
sed -n 's/^_OBJC_CLASS_\$_//p' sym-Foundation.txt | while read -r c; do
    grep -q "^@interface $c\( : \| <\|<\)" "$SDK"/include/Foundation/*.h || echo "$c"
done >nointerface.txt
if [ -s nointerface.txt ]; then bad "Foundation classes without an @interface:"; sed 's/^/  | /' nointerface.txt; else ok; fi
sed -n 's/^_OBJC_CLASS_\$_//p' sym-AppKit.txt | while read -r c; do
    grep -q "^@interface $c\( : \| <\|<\)" "$SDK"/include/AppKit/*.h || echo "$c"
done >nointerface.txt
if [ -s nointerface.txt ]; then bad "AppKit classes without an @interface:"; sed 's/^/  | /' nointerface.txt; else ok; fi
echo "headers: $(wc -l <declared.txt) declarations; libSystem: $(sed 's/^_//' sym-libSystem.txt | sort -u | comm -12 - declared.txt | wc -l) of $(wc -l <sym-libSystem.txt) names declared"

# ---- NovaC bindings ---------------------------------------------------------------

# The names declared inside `extern "C" { ... }` blocks.
for f in "$SDK"/novac/quasar/*.nc; do
    awk '/^extern "C" \{/ { inside = 1; next } inside && /^\}/ { inside = 0 } inside' "$f"
done | sed -n -E 's/^ *public (static )?.*[ *]([A-Za-z_][A-Za-z_0-9]*) *[(;].*/\2/p' | sort -u >bound.txt
if [ "$(wc -l <bound.txt)" -gt 150 ]; then ok; else bad "bindings: only $(wc -l <bound.txt) declarations found"; fi
comm -23 bound.txt provided.txt >extra.txt
if [ -s extra.txt ]; then bad "bindings declare what Quasar does not provide:"; sed 's/^/  | /' extra.txt; else ok; fi

# ---- layouts ----------------------------------------------------------------------

E=$HERE/expected
P=$HERE/programs
builds "layout.c" "$CC" -std=c11 -Wall -Werror -o layout-c "$P/layout.c"
expect "layout.c runs" 0 "$E/layout-c.txt" -- "$Q" run ./layout-c
builds "layout.nc" "$NC" -o layout-nc "$P/layout.nc" -framework Foundation
expect "layout.nc runs" 0 "$E/layout-nc.txt" -- "$Q" run ./layout-nc

# ---- samples ----------------------------------------------------------------------

S=$SDK/samples
for o in -O0 -O2; do
    builds "hello.c $o" "$CC" $o -Wall -Wextra -Werror -o "hello$o" "$S/c/hello.c" -framework Foundation
    expect "hello.c $o runs" 0 "$E/hello-c.txt" -- "$Q" run "./hello$o" Ada
    builds "wordfreq.c $o" "$CC" $o -Wall -Wextra -Werror -o "wordfreq$o" "$S/c/wordfreq.c" -framework CoreFoundation
    expect "wordfreq.c $o runs" 0 "$E/wordfreq-c.txt" -- "$Q" run "./wordfreq$o"
    builds "draw.c $o" "$CC" $o -Wall -Wextra -Werror -o "draw$o" "$S/c/draw.c" -framework CoreGraphics
    expect "draw.c $o runs" 0 "$E/draw-c.txt" -- "$Q" run "./draw$o"
done
builds "hello.nc" "$NC" -O2 -o hello-nc "$S/novac/hello.nc" -framework CoreFoundation
expect "hello.nc runs" 0 "$E/hello-nc.txt" -- "$Q" run ./hello-nc
builds "shapes.nc" "$NC" -O2 -o shapes-nc "$S/novac/shapes.nc" -framework CoreGraphics
expect "shapes.nc runs" 0 "$E/shapes-nc.txt" -- "$Q" run ./shapes-nc
builds "foundation.nc" "$NC" -o foundation-nc "$P/foundation.nc" -framework Foundation
expect "foundation.nc runs" 0 "$E/foundation-nc.txt" -- "$Q" run ./foundation-nc
for o in -O0 -O2; do
    builds "zoo.m $o" "$CC" $o -Wall -Wextra -Werror -o "zoo$o" "$S/objc/zoo.m" -lobjc
    expect "zoo.m $o runs" 0 "$E/zoo.txt" -- "$Q" run "./zoo$o"
    builds "shelter.m $o" "$CC" $o -fobjc-arc -Wall -Wextra -Werror -o "shelter$o" "$S/objc/shelter.m" -lobjc
    expect "shelter.m $o runs" 0 "$E/shelter.txt" -- "$Q" run "./shelter$o"
    builds "library.m $o" "$CC" $o -fobjc-arc -Wall -Wextra -Werror -o "library$o" "$S/objc/library.m" -framework Foundation -lobjc
    expect "library.m $o runs" 0 "$E/library.txt" -- "$Q" run "./library$o"
    builds "tasks.m $o" "$CC" $o -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions -Wall -Wextra -Werror -o "tasks$o" "$S/objc/tasks.m" -framework Foundation -lobjc
    expect "tasks.m $o runs" 0 "$E/tasks.txt" -- "$Q" run "./tasks$o"
    builds "glossary.m $o" "$CC" $o -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions -Wall -Wextra -Werror -o "glossary$o" "$S/objc/glossary.m" -framework Foundation -lobjc
    expect "glossary.m $o runs" 0 "$E/glossary.txt" -- "$Q" run "./glossary$o"
    builds "journal.m $o" "$CC" $o -fobjc-arc -Wall -Wextra -Werror -o "journal$o" "$S/objc/journal.m" -framework Foundation -lobjc
    expect "journal.m $o runs" 0 "$E/journal.txt" -- "$Q" run "./journal$o"
    builds "workshop.m $o" "$CC" $o -fobjc-arc -Wall -Wextra -Werror -o "workshop$o" "$S/objc/workshop.m" -framework Foundation -lobjc
    expect "workshop.m $o runs" 0 "$E/workshop.txt" -- "$Q" run "./workshop$o"
    builds "toolbox.m $o" "$CC" $o -fobjc-arc -Wall -Wextra -Werror -o "toolbox$o" "$S/objc/toolbox.m" -framework Foundation -lobjc
    expect "toolbox.m $o runs" 0 "$E/toolbox.txt" -- "$Q" run "./toolbox$o"
done
# A1–A8 (APPKIT.md A10). poster.c sets text, so it needs Pango (quasar
# doctor's text line). checklist.m is driven by its script with a fresh
# HOME: the list it saves through the panel, and a second start that
# finds the items and the frame kept in the defaults.
text=yes
"$Q" doctor 2>/dev/null | grep -q '^\[ ok \] text:' || text=no
printf 'type tea\nkey return\nquit\n' > again.script
for o in -O0 -O2; do
    builds "poster.c $o" "$CC" $o -Wall -Wextra -Werror -o "poster$o" "$S/c/poster.c" \
        -framework CoreText -framework ImageIO -framework CoreGraphics -framework CoreFoundation
    if [ $text = yes ]; then
        expect "poster.c $o runs" 0 "$E/poster-c.txt" -- "$Q" run "./poster$o"
    else
        echo "SKIP: poster.c $o (Pango is not available: quasar doctor)"
    fi
    builds "checklist.m $o" "$CC" $o -fobjc-arc -Wall -Wextra -Werror -o "checklist$o" "$S/objc/checklist.m" \
        -framework AppKit -framework Foundation -lobjc
    rm -rf "home$o"
    mkdir "home$o"
    expect "checklist.m $o runs" 0 "$E/checklist.txt" -- env HOME="$W/home$o" QUASAR_APPKIT_SCRIPT="$S/objc/checklist.script" "$Q" run "./checklist$o"
    if cmp -s "$E/checklist-saved.txt" "home$o/checklist.txt"; then ok; else bad "checklist.m $o: the saved list"; fi
    expect "checklist.m $o again" 0 "$E/checklist-again.txt" -- env HOME="$W/home$o" QUASAR_APPKIT_SCRIPT=again.script "$Q" run "./checklist$o"
done
# `quasar deps` agrees with what the linker recorded.
expect "deps of a sample" 0 "$E/deps-hello.txt" -- "$Q" deps ./hello-O2
# Cocoa, the umbrella (REAL_APPLICATIONS.md RD-4): a sample linked with
# -framework Cocoa binds through Cocoa's install name and runs the same.
builds "library.m with Cocoa" "$CC" -O2 -fobjc-arc -Wall -Wextra -Werror -o library-cocoa "$S/objc/library.m" -framework Cocoa -lobjc
expect "library.m with Cocoa runs" 0 "$E/library.txt" -- "$Q" run ./library-cocoa
printf '#import <Cocoa/Cocoa.h>\nint main(void) { NSLog(@"%%@", [NSColor colorWithRed:1 green:0 blue:0 alpha:1] ? @"Cocoa" : @"none"); return 0; }\n' >cocoa.m
builds "Cocoa/Cocoa.h" "$CC" -O2 -fobjc-arc -Wall -Wextra -Werror -o cocoa-umbrella cocoa.m -framework Cocoa -lobjc
"$Q" deps ./cocoa-umbrella >cocoa-deps.txt 2>&1
# ld64.lld links Cocoa's public children (AppKit, Foundation) implicitly and
# binds their symbols to them; Cocoa itself must still be served.
if grep -q "needs /System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa: Quasar's Cocoa subset" cocoa-deps.txt &&
   grep -q "Result: everything needed is available" cocoa-deps.txt; then ok; else bad "deps of a Cocoa program"; sed 's/^/  | /' cocoa-deps.txt | head -20; fi
printf '~Cocoa\n' >cocoa-run.txt
expect "Cocoa/Cocoa.h program runs" 0 cocoa-run.txt -- "$Q" run ./cocoa-umbrella

# CoreServices (REAL_APPLICATIONS.md R3): Launch Services over bundles made
# here, its failures (-1 with a warning) and the type identifiers.
mkapp() { # NAME EXECUTABLE(yes/no) EXTRA-INFO-PLIST-KEYS
    mkdir -p "cs/$1.app/Contents/MacOS"
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleExecutable</key><string>%s</string><key>CFBundleIdentifier</key><string>org.quasar.%s</string>%s</dict></plist>\n' "$1" "$1" "$3" >"cs/$1.app/Contents/Info.plist"
    if [ "$2" = yes ]; then printf 'x' >"cs/$1.app/Contents/MacOS/$1"; fi
}
mkapp Text yes '<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeExtensions</key><array><string>md</string><string>txt</string></array></dict></array>'
mkapp Any yes '<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeExtensions</key><array><string>*</string></array></dict></array>'
mkapp Web yes '<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>quasartest</string></array></dict></array>'
mkapp Broken no ''
mkdir -p cs/plain
builds "coreservices.c" "$CC" -std=c11 -Wall -Werror -o coreservices "$P/coreservices.c" -framework CoreServices -framework CoreFoundation
sed "s#@DIR@#$W/cs#g" "$E/coreservices.txt" >coreservices-want.txt
expect "coreservices.c runs" 0 coreservices-want.txt -- "$Q" run ./coreservices "$W/cs"

# dlsym, fileno and __snprintf_chk (R4a). The last call passes a length
# larger than the buffer: glibc's check stops the program (SIGABRT, 134),
# and "not reached" must not be printed.
builds "dlfcn.c" "$CC" -std=c11 -Wall -Werror -o dlfcn "$P/dlfcn.c" -framework CoreFoundation
expect "dlfcn.c runs" 134 "$E/dlfcn.txt" -- "$Q" run ./dlfcn
if grep -q "not reached" out.txt; then bad "dlfcn.c: ran past the failed check"; else ok; fi

# Security (R4b, RD-9): references made and freed, no right granted.
builds "security.c" "$CC" -std=c11 -Wall -Werror -o security "$P/security.c" -framework Security -framework CoreFoundation
expect "security.c runs" 0 "$E/security.txt" -- "$Q" run ./security

# WebKit (R4b, RD-5): WebView keeps what is set on it and refuses web
# content by name with status 5; the program reaches it by class name, as
# the SDK does not declare WebKit.
builds "webkit.m" "$CC" -fobjc-arc -Wall -Werror -o webkit "$P/webkit.m" -framework AppKit -framework Foundation
expect "webkit.m runs" 5 "$E/webkit.txt" -- "$Q" run ./webkit

# NSWorkspace's additions (R3) over an applications search path of two
# directories: the first match wins.
mkdir -p apps1/First.app apps1/Shared.app apps2/Second.app apps2/Shared.app
printf 'applications = %s/apps1:%s/apps2\n' "$W" "$W" >apps.conf
builds "workspace.m" "$CC" -O2 -fobjc-arc -Wall -Werror -o workspace "$P/workspace.m" -framework AppKit -framework Foundation -lobjc
expect "workspace.m runs" 0 "$E/workspace.txt" -- env QUASAR_CONFIG="$W/apps.conf" "$Q" run ./workspace

# ---- negative cases ---------------------------------------------------------------

refused "undeclared API" "CFMachPortGetTypeID" "$CC" -std=c11 -Werror -c -o x.o "$P/undeclared.c"
refused "unsupported encoding" "kCFStringEncodingWindowsLatin1" "$CC" -std=c11 -c -o x.o "$P/bad-encoding.c"
refused "missing function at link time" "undefined symbol: CFMachPortGetTypeID" "$CC" -o x "$P/undefined.c" -framework CoreFoundation
refused "missing framework at link time" "undefined symbol: CFStringGetLength" "$CC" -o x "$S/c/hello.c" -framework CoreGraphics
refused "unknown framework" "Metal" "$CC" -o x "$P/layout.c" -framework Metal
refused "Objective-C without -lobjc" "objc_msgSend" "$CC" -o x "$S/objc/zoo.m"
refused "@try with exceptions turned off" "Objective-C exceptions disabled" "$CC" -fobjc-arc -fno-objc-exceptions -c -o x.o "$S/objc/tasks.m"
# (Without -fobjc-arc: with it, clang's Darwin driver adds -framework
# Foundation by itself, as on macOS.)
refused "@try without -framework Foundation" "undefined symbol: OBJC_CLASS_\$_NSException" "$CC" -o x "$S/objc/tasks.m" -lobjc
refused "NSString without -framework Foundation" "undefined symbol: OBJC_CLASS_\$_NSString" "$CC" -o x "$P/nsstring.m" -lobjc
builds "panic.nc" "$NC" -o panic-nc "$P/panic.nc"
expect "panic.nc aborts" 134 "$E/panic-nc.txt" -- sh -c "exec '$Q' run ./panic-nc 2>&1"
refused "missing binding" "no SDK module quasar.metal" "$NC" -o x "$P/missing-binding.nc"
refused "quasar-ncc without files" "usage: quasar-ncc" "$NC" -o x
refused "quasar-ncc with a C file" "is not a .nc file" "$NC" "$P/layout.c"
refused "quasar-cc outside an SDK" "is not a Quasar SDK" env QUASAR_SDK="$W" "$CC" -c "$P/layout.c"

echo "sdk tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
