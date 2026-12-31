#!/bin/sh
# Fetches the application binaries of docs/REAL_APPLICATIONS.md, which are
# not committed (RD-2), into DIR:
#   DIR/platypus-5.3/Platypus.app/...          the whole application
#   DIR/platypus-5.3/bin/ScriptExec, platypus_clt  (gunzipped from its Resources)
#   DIR/sparkle-2.9.4/Sparkle.framework/...     from the Cyberduck 9.7.0 archive
#   DIR/cyberduck-9.7.0/Cyberduck              its executable only
#   DIR/vlc-3.0.24/VLC.app/Contents/{MacOS/VLC,MacOS/lib,Frameworks}
# The archives come from the projects' own servers and are checked against
# the SHA-256 recorded here; the Cyberduck and VLC archives are the ones
# tests/appkit/nibs/fetch.sh uses (give both scripts the same DIR to
# download them once). The binaries listed in fetched/*.sha256 are checked
# in turn; anything that does not match is refused and removed. Nothing
# here runs code from the archives: the tests run it under Quasar only.
# Needs curl, unzip, gzip and 7z (7-Zip reads the dmg).
#
# usage: sh fetch.sh DIR
set -eu
DIR=${1:?usage: sh fetch.sh DIR}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$DIR"
DIR=$(cd "$DIR" && pwd)

for tool in curl unzip gzip 7z sha256sum; do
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

get platypus5.3.zip https://sveinbjorn.org/files/software/platypus/platypus5.3.zip \
    efc66e943e6327896d0c1b82b0c1798c9ea17cffa03581e4949541c30d9833b0
rm -rf "$DIR/platypus-5.3"
mkdir -p "$DIR/platypus-5.3/bin"
unzip -q -o "$DIR/platypus5.3.zip" -d "$DIR/platypus-5.3"
gzip -dc "$DIR/platypus-5.3/Platypus.app/Contents/Resources/ScriptExec.gz" > "$DIR/platypus-5.3/bin/ScriptExec"
gzip -dc "$DIR/platypus-5.3/Platypus.app/Contents/Resources/platypus_clt.gz" > "$DIR/platypus-5.3/bin/platypus_clt"
chmod 755 "$DIR/platypus-5.3/bin/ScriptExec" "$DIR/platypus-5.3/bin/platypus_clt"
check "$DIR/platypus-5.3" "$HERE/fetched/platypus-5.3.sha256"

get Cyberduck-9.7.0.46636.zip https://update.cyberduck.io/release/Cyberduck-9.7.0.46636.zip \
    d5b96898ebf50c742168805825f865c89b890bb3195dcec7e38c9e5538b3341d
rm -rf "$DIR/sparkle-2.9.4" "$DIR/cyberduck-9.7.0" "$DIR/cd.x"
unzip -q -o "$DIR/Cyberduck-9.7.0.46636.zip" 'Cyberduck.app/Contents/Frameworks/Sparkle.framework/*' \
    'Cyberduck.app/Contents/MacOS/Cyberduck' -d "$DIR/cd.x"
mkdir -p "$DIR/sparkle-2.9.4" "$DIR/cyberduck-9.7.0"
mv "$DIR/cd.x/Cyberduck.app/Contents/Frameworks/Sparkle.framework" "$DIR/sparkle-2.9.4/"
mv "$DIR/cd.x/Cyberduck.app/Contents/MacOS/Cyberduck" "$DIR/cyberduck-9.7.0/"
rm -rf "$DIR/cd.x"
check "$DIR/sparkle-2.9.4" "$HERE/fetched/sparkle-2.9.4.sha256"
check "$DIR/cyberduck-9.7.0" "$HERE/fetched/cyberduck-9.7.0.sha256"

get vlc-3.0.24-intel64.dmg https://download.videolan.org/pub/videolan/vlc/3.0.24/macosx/vlc-3.0.24-intel64.dmg \
    1ef6c903e2dc026d4e58ddf7b2a9ed0eb6f8caf80a9a9f46f96490340b962707
rm -rf "$DIR/vlc-3.0.24-bin" "$DIR/vlc.x"
7z x -y -bd -o"$DIR/vlc.x" "$DIR/vlc-3.0.24-intel64.dmg" 'VLC media player/VLC.app/Contents/MacOS/VLC' \
    'VLC media player/VLC.app/Contents/MacOS/lib/*' 'VLC media player/VLC.app/Contents/Frameworks/*' -r >/dev/null
mv "$DIR/vlc.x/VLC media player" "$DIR/vlc-3.0.24-bin"
rm -rf "$DIR/vlc.x"
check "$DIR/vlc-3.0.24-bin" "$HERE/fetched/vlc-3.0.24.sha256"

echo "fetch.sh: Platypus 5.3, Sparkle 2.9.4, Cyberduck 9.7.0 and VLC 3.0.24 binaries in $DIR"
