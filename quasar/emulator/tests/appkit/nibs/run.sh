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
# - with MATERIAL: its 45 nibs read and pass the same checks.
set -u
NIBCHECK=$1
WORK=$2
MATERIAL=${3:-}
HERE=$(cd "$(dirname "$0")" && pwd)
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
fi

echo "nib tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
