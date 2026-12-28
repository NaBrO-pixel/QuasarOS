#!/bin/sh
# Fetches the nibs of APPKIT.md A9's GPL-licensed material, which is not
# committed (SOURCES.md says why), into DIR:
#   DIR/cyberduck-9.7.0/Cyberduck.app/Contents/Resources/...
#   DIR/vlc-3.0.24/VLC.app/Contents/Resources/English.lproj/...
# The archives are downloaded from the projects' own servers, checked
# against the SHA-256 recorded here, and only the nibs listed in
# fetched/*.sha256 are extracted and checked in turn. Anything that does
# not match is refused and removed. Needs curl, unzip and 7z (7-Zip reads
# the dmg). Nothing here runs code from the archives.
#
# usage: sh fetch.sh DIR
set -eu
DIR=${1:?usage: sh fetch.sh DIR}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$DIR"
DIR=$(cd "$DIR" && pwd)

for tool in curl unzip 7z sha256sum; do
    command -v "$tool" >/dev/null || { echo "fetch.sh: $tool is needed" >&2; exit 2; }
done

# get NAME URL SHA256: download into DIR/NAME unless it is there and matches.
get() {
    if [ -f "$DIR/$1" ] && echo "$3  $DIR/$1" | sha256sum -c --status; then return 0; fi
    rm -f "$DIR/$1.part"
    curl -fsSL --retry 3 -o "$DIR/$1.part" "$2"
    if ! echo "$3  $DIR/$1.part" | sha256sum -c --status; then
        rm -f "$DIR/$1.part"
        echo "fetch.sh: $1 does not have the recorded SHA-256; refused" >&2
        exit 1
    fi
    mv "$DIR/$1.part" "$DIR/$1"
}

# check OUT LIST: every file of LIST under OUT has its recorded SHA-256.
check() {
    grep -v '^#' "$2" | (cd "$1" && sha256sum -c --quiet --strict) || {
        rm -rf "$1"
        echo "fetch.sh: a file extracted into $1 does not match $2; removed" >&2
        exit 1
    }
}

get Cyberduck-9.7.0.46636.zip https://update.cyberduck.io/release/Cyberduck-9.7.0.46636.zip \
    d5b96898ebf50c742168805825f865c89b890bb3195dcec7e38c9e5538b3341d
rm -rf "$DIR/cyberduck-9.7.0"
grep -v '^#' "$HERE/fetched/cyberduck-9.7.0.sha256" | sed 's/^[0-9a-f]*  //' > "$DIR/cyberduck.list"
unzip -q -o "$DIR/Cyberduck-9.7.0.46636.zip" $(cat "$DIR/cyberduck.list") -d "$DIR/cyberduck-9.7.0"
check "$DIR/cyberduck-9.7.0" "$HERE/fetched/cyberduck-9.7.0.sha256"

get vlc-3.0.24-intel64.dmg https://download.videolan.org/pub/videolan/vlc/3.0.24/macosx/vlc-3.0.24-intel64.dmg \
    1ef6c903e2dc026d4e58ddf7b2a9ed0eb6f8caf80a9a9f46f96490340b962707
rm -rf "$DIR/vlc-3.0.24" "$DIR/vlc.x"
7z x -y -bd -o"$DIR/vlc.x" "$DIR/vlc-3.0.24-intel64.dmg" 'VLC media player/VLC.app/Contents/Resources/English.lproj/*.nib' -r >/dev/null
mv "$DIR/vlc.x/VLC media player" "$DIR/vlc-3.0.24"
rm -rf "$DIR/vlc.x"
check "$DIR/vlc-3.0.24" "$HERE/fetched/vlc-3.0.24.sha256"

echo "fetch.sh: $(grep -vc '^#' "$HERE/fetched/cyberduck-9.7.0.sha256") Cyberduck and $(grep -vc '^#' "$HERE/fetched/vlc-3.0.24.sha256") VLC nibs in $DIR"
