#!/bin/sh
# Compares the fetched material's decoded nibs with their .xib sources
# (docs/APPKIT.md A9c5, docs/NIBS.md §14). A study aid, not part of the
# suite: it needs python3 and the projects' sources, which are not
# fetched (SOURCES.md names the tags and commits).
#
#   sh compare.sh NIBOBJECTS MATERIAL CYBERDUCK_SRC VLC_SRC WORK
#
# NIBOBJECTS is tests/validate/nibobjects built; MATERIAL the directory
# fetch.sh filled; CYBERDUCK_SRC and VLC_SRC checkouts of the tags
# SOURCES.md records; WORK a scratch directory. For each nib that
# decodes, prints "same" or "differs" with the difference (the .xib's
# lines, then Quasar's), from tools/xibobjects.py and nibobjects.
set -u
NIBOBJECTS=$1
MATERIAL=$2
CD=$3
VLC=$4
WORK=$5
HERE=$(cd "$(dirname "$0")" && pwd)
TOOL=$HERE/../../../tools/xibobjects.py
mkdir -p "$WORK"
# xib NIB: the .xib of a material nib.
xib() {
    b=$(basename "$1" .nib)
    case $1 in
        cyberduck-*/en.lproj/*) echo "$CD/i18n/src/main/resources/en.lproj/$b.xib" ;;
        cyberduck-*) echo "$CD/osx/src/main/resources/$b.xib" ;;
        vlc-*) echo "$VLC/modules/gui/macosx/UI/$b.xib" ;;
    esac
}
for f in $(cd "$MATERIAL" && find cyberduck-9.7.0 vlc-3.0.24 -name '*.nib' -type f | sort); do
    h=$(mktemp -d)
    HOME=$h "$NIBOBJECTS" "$MATERIAL/$f" > "$WORK/nib.txt" 2>/dev/null
    st=$?
    rm -rf "$h"
    [ "$st" -eq 0 ] || continue
    x=$(xib "$f")
    if [ ! -f "$x" ]; then echo "$f: no .xib at $x"; continue; fi
    python3 -I "$TOOL" "$x" > "$WORK/xib.txt"
    if cmp -s "$WORK/xib.txt" "$WORK/nib.txt"; then echo "$f: same"; else
        echo "$f: differs"
        diff "$WORK/xib.txt" "$WORK/nib.txt" | sed 's/^/    /'
    fi
done
