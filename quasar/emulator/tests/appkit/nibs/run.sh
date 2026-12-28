#!/bin/sh
# The nib reader on the studied applications' nibs (docs/APPKIT.md A9b,
# docs/NIBS.md, SOURCES.md here).
#
#   sh run.sh NIBCHECK WORK [MATERIAL]
#
# NIBCHECK is tests/validate/nibcheck built; WORK a scratch directory.
# MATERIAL, when given, is a directory filled by fetch.sh (the GPL nibs,
# not committed); without it those checks are skipped with a message.
#
# - every committed nib reads, has the summary recorded in expected/ (its
#   classes, checked against its .xib and an independent reading of the
#   format when recorded, and its windows' titles), and survives being
#   written as a NIBArchive file and read again (nibcheck's checks);
# - nibcheck's two fixtures, the same graph in both containers, give the
#   same dump;
# - damaged copies (cut, a changed header, a changed archiver, nothing
#   but zeros) are refused with a reason;
# - with MATERIAL: its 45 nibs read and pass the same checks;
# - decoding (APPKIT.md A9c5): each nib decodes with Quasar's AppKit
#   (nibobjects, built beside NIBCHECK), or is refused with the reason
#   recorded in expected/decoding.txt (decoding-material.txt for the
#   material); a committed nib that decodes has the objects of its .xib
#   (expected/NAME.objects.txt, written from the .xib by
#   tools/xibobjects.py; the material's are compared by compare.sh, as
#   their .xib files are not here); damaged copies are refused;
# - loading (A9d, A11a): each nib loads for a stand-in owner (nibobjects
#   --load: bindings to File's Owner can be made) with
#   the number of top-level objects, or is refused with the reason, as
#   expected/loading.txt (loading-material.txt) records.
set -u
NIBCHECK=$1
WORK=$2
MATERIAL=${3:-}
HERE=$(cd "$(dirname "$0")" && pwd)
NIBOBJECTS=$(dirname "$NIBCHECK")/nibobjects
rm -rf "$WORK"
mkdir -p "$WORK"
cd "$WORK" || exit 1

pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }

# The committed nibs.
for f in $(cd "$HERE" && find . -name '*.nib' -type f | sort); do
    f=${f#./}
    name=$(echo "$f" | sed 's|/|_|g; s|\.nib$||')
    if "$NIBCHECK" "$HERE/$f" 2>err.txt; then ok; else bad "$f: $(cat err.txt)"; fi
    if "$NIBCHECK" --summary "$HERE/$f" > "$name.txt" 2>err.txt && cmp -s "$name.txt" "$HERE/expected/$name.txt"; then ok; else
        bad "$f: its summary differs from expected/$name.txt"
        diff "$HERE/expected/$name.txt" "$name.txt" | head -10
    fi
done
# Every expected summary belongs to a nib.
for e in "$HERE"/expected/*.txt; do
    case $(basename "$e") in decoding*.txt|loading*.txt|*.objects.txt) continue ;; esac
    [ -f "$(basename "$e")" ] && ok || bad "expected/$(basename "$e") has no nib"
done

# The fixtures: one graph, two containers.
mkdir fx
"$NIBCHECK" --fixtures fx
if "$NIBCHECK" fx/window.keyed.nib fx/window.nibarchive.nib 2>err.txt; then ok; else bad "the fixtures: $(cat err.txt)"; fi
"$NIBCHECK" --dump fx/window.keyed.nib > keyed.dump 2>&1
"$NIBCHECK" --dump fx/window.nibarchive.nib > nibarchive.dump 2>&1
if [ -s keyed.dump ] && cmp -s keyed.dump nibarchive.dump; then ok; else bad "the two containers' dumps differ"; diff keyed.dump nibarchive.dump | head; fi
grep -q '^#0 NSObject$' keyed.dump && grep -q '  NSWindowTitle = "Hello"' keyed.dump && grep -q '  NSContents = "Press \\"me\\""' keyed.dump &&
    grep -q '^not reached: 0$' keyed.dump && ok || bad "the fixture's dump lacks what it was written with"
head -c 10 fx/window.nibarchive.nib | grep -q NIBArchive && head -c 8 fx/window.keyed.nib | grep -q bplist00 && ok ||
    bad "the fixtures are not one of each container"

# Damaged copies: refused, with a reason, by --summary (status 1).
refused() {
    if "$NIBCHECK" --summary "$1" > out.txt 2>err.txt; then bad "$2: read"; return; fi
    grep -q "refused at [0-9]*: $3" err.txt && ok || bad "$2: $(cat err.txt), not '$3'"
}
P=$HERE/sparkle-2.9.4/SUUpdatePermissionPrompt.nib/keyedobjects-110000.nib
K=$HERE/sparkle-1.16.0/SUStatus.nib
head -c 20000 "$P" > cut.nib
refused cut.nib "a cut NIBArchive file" "table offsets out of order or past the end"
head -c $(($(wc -c < "$P") - 1)) "$P" > cut1.nib
refused cut1.nib "a NIBArchive file one byte short" "bytes run past their table"
head -c 30 "$P" > header.nib
refused header.nib "a cut header" "too short for a NIBArchive header"
{ head -c 14 "$P"; printf '\011'; tail -c +16 "$P"; } > version.nib
refused version.nib "another header number" "NIBArchive header numbers other than 1 and 10"
head -c 6000 "$K" > cutk.nib
refused cutk.nib "a cut keyed archive" ""
sed 's/NSKeyedArchiver/NSKeyedArchivex/' "$K" > archiver.nib
refused archiver.nib "another archiver" "not a keyed archive (no \$archiver NSKeyedArchiver)"
head -c 4096 /dev/zero > zeros.nib
refused zeros.nib "zeros" ""
if "$NIBCHECK" zeros.nib 2>err.txt; then ok; else bad "nibcheck on a refused file: $(cat err.txt)"; fi

# Decoding. Each run has a home of its own: a window with an autosave name
# would otherwise take a frame saved by an earlier run.
# decoded FILE LABEL: "LABEL: decoded" or "LABEL: refused: REASON"; the
# objects in objects.txt.
decoded() {
    h=$(mktemp -d)
    if HOME=$h "$NIBOBJECTS" "$1" > objects.txt 2> err.txt; then
        echo "$2: decoded"
    else
        echo "$2: refused: $(sed -n 's/^nibobjects: .*: refused: //p' err.txt)"
    fi
    rm -rf "$h"
}
# loaded FILE LABEL: the same for loading (nibobjects --load, A9d).
loaded() {
    h=$(mktemp -d)
    if HOME=$h "$NIBOBJECTS" --load "$1" > out.txt 2> err.txt; then
        echo "$2: $(cat out.txt)"
    else
        echo "$2: refused: $(sed -n 's/^nibobjects: .*: refused: //p' err.txt)"
    fi
    rm -rf "$h"
}
: > decoding.txt
: > loading.txt
for f in $(cd "$HERE" && find . -name '*.nib' -type f | sort); do
    f=${f#./}
    name=$(echo "$f" | sed 's|/|_|g; s|\.nib$||')
    decoded "$HERE/$f" "$f" >> decoding.txt
    loaded "$HERE/$f" "$f" >> loading.txt
    if [ -f "$HERE/expected/$name.objects.txt" ]; then
        cp objects.txt "$name.objects.txt"
        cmp -s "$name.objects.txt" "$HERE/expected/$name.objects.txt" && ok ||
            { bad "$f: its objects differ from its .xib's (expected/$name.objects.txt)"; diff "$HERE/expected/$name.objects.txt" "$name.objects.txt" | head -10; }
    fi
done
for e in "$HERE"/expected/*.objects.txt; do
    [ -f "$(basename "$e")" ] && ok || bad "expected/$(basename "$e") has no nib"
done
cmp -s decoding.txt "$HERE/expected/decoding.txt" && ok ||
    { bad "the committed nibs' decoding differs from expected/decoding.txt"; diff "$HERE/expected/decoding.txt" decoding.txt; }
cmp -s loading.txt "$HERE/expected/loading.txt" && ok ||
    { bad "the committed nibs' loading differs from expected/loading.txt"; diff "$HERE/expected/loading.txt" loading.txt; }
# Damaged copies: refused by the decoder too, with status 1.
for f in cut.nib cut1.nib header.nib version.nib cutk.nib archiver.nib zeros.nib; do
    h=$(mktemp -d)
    HOME=$h "$NIBOBJECTS" "$f" > /dev/null 2> err.txt
    st=$?
    rm -rf "$h"
    [ "$st" -eq 1 ] && grep -q "refused: " err.txt && ok || bad "nibobjects on $f: status $st, $(tail -1 err.txt)"
done

# The fetched material.
if [ -z "$MATERIAL" ] || [ ! -d "$MATERIAL/cyberduck-9.7.0" ] || [ ! -d "$MATERIAL/vlc-3.0.24" ]; then
    echo "nib tests: the fetched material is skipped (run tests/appkit/nibs/fetch.sh DIR and give DIR)"
else
    n=0
    for f in $(find "$MATERIAL/cyberduck-9.7.0" "$MATERIAL/vlc-3.0.24" -name '*.nib' -type f | sort); do
        n=$((n + 1))
        if "$NIBCHECK" "$f" 2>err.txt; then ok; else bad "$f: $(cat err.txt)"; fi
    done
    [ "$n" -eq 45 ] && ok || bad "the material has $n nibs, not 45"
    : > decoding-material.txt
    : > loading-material.txt
    for f in $(cd "$MATERIAL" && find cyberduck-9.7.0 vlc-3.0.24 -name '*.nib' -type f | sort); do
        decoded "$MATERIAL/$f" "$f" >> decoding-material.txt
        loaded "$MATERIAL/$f" "$f" >> loading-material.txt
    done
    cmp -s decoding-material.txt "$HERE/expected/decoding-material.txt" && ok ||
        { bad "the material's decoding differs from expected/decoding-material.txt"; diff "$HERE/expected/decoding-material.txt" decoding-material.txt; }
    cmp -s loading-material.txt "$HERE/expected/loading-material.txt" && ok ||
        { bad "the material's loading differs from expected/loading-material.txt"; diff "$HERE/expected/loading-material.txt" loading-material.txt; }
fi

echo "nib tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
