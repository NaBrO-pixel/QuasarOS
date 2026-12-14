#!/bin/sh
# quasar/packaging/repo/make-repo.sh DEBDIR REPODIR: build a signed APT
# repository from the .deb files in DEBDIR (README.md §5).
#
# Layout (Debian's): REPODIR/pool/<component>/<letter>/<source>/*.deb and
# REPODIR/dists/<suite>/{InRelease,Release,Release.gpg} with
# <component>/binary-<arch>/Packages{,.gz} for each architecture.
#
# Environment:
#   SIGNING_KEY   fingerprint of the GnuPG key that signs Release (required;
#                 the key is chosen by the repository's owner and is never
#                 stored in this repository; GNUPGHOME selects the keyring)
#   SUITE         default trixie (Debian 13)
#   COMPONENT     default non-free (the packages' archive area)
#   ARCHES        default "amd64" (Architecture: all packages are listed
#                 under each)
#   ORIGIN, LABEL default QuasarOS
#
# REPODIR must not exist yet. Needs apt-ftparchive (apt-utils) and gpg.
set -eu
[ $# -eq 2 ] || { echo "usage: make-repo.sh DEBDIR REPODIR" >&2; exit 2; }
D=$(cd "$1" && pwd)
R=$2
: "${SIGNING_KEY:?set SIGNING_KEY to the fingerprint of the signing key}"
SUITE=${SUITE:-trixie}
COMPONENT=${COMPONENT:-non-free}
ARCHES=${ARCHES:-amd64}
ORIGIN=${ORIGIN:-QuasarOS}
LABEL=${LABEL:-QuasarOS}
command -v apt-ftparchive >/dev/null || { echo "make-repo.sh: apt-ftparchive not found (apt-utils)" >&2; exit 2; }
command -v gpg >/dev/null || { echo "make-repo.sh: gpg not found" >&2; exit 2; }
[ -e "$R" ] && { echo "make-repo.sh: $R exists" >&2; exit 2; }
gpg --batch --list-secret-keys "$SIGNING_KEY" >/dev/null 2>&1 || { echo "make-repo.sh: no secret key $SIGNING_KEY" >&2; exit 2; }
debs=$(ls "$D"/*.deb 2>/dev/null | grep -v -- '-dbgsym_' || true)
[ -n "$debs" ] || { echo "make-repo.sh: no .deb files in $D" >&2; exit 2; }

mkdir -p "$R"
R=$(cd "$R" && pwd)
# Pool: by source package, as in Debian.
for f in $debs; do
    src=$(dpkg-deb -f "$f" Source | sed 's/ .*//')
    [ -n "$src" ] || src=$(dpkg-deb -f "$f" Package)
    p=$R/pool/$COMPONENT/$(printf %.1s "$src")/$src
    mkdir -p "$p"
    cp "$f" "$p/"
done

cd "$R"
for a in $ARCHES; do
    b=dists/$SUITE/$COMPONENT/binary-$a
    mkdir -p "$b"
    # Only this architecture's and Architecture: all packages.
    apt-ftparchive --arch "$a" packages pool >"$b/Packages"
    gzip -9n <"$b/Packages" >"$b/Packages.gz"
done
apt-ftparchive \
    -o "APT::FTPArchive::Release::Origin=$ORIGIN" \
    -o "APT::FTPArchive::Release::Label=$LABEL" \
    -o "APT::FTPArchive::Release::Suite=$SUITE" \
    -o "APT::FTPArchive::Release::Codename=$SUITE" \
    -o "APT::FTPArchive::Release::Architectures=$ARCHES" \
    -o "APT::FTPArchive::Release::Components=$COMPONENT" \
    release "dists/$SUITE" >"dists/$SUITE/Release.tmp"
mv "dists/$SUITE/Release.tmp" "dists/$SUITE/Release"
gpg --batch --yes --local-user "$SIGNING_KEY" --clearsign -o "dists/$SUITE/InRelease" "dists/$SUITE/Release"
gpg --batch --yes --local-user "$SIGNING_KEY" --armor --detach-sign -o "dists/$SUITE/Release.gpg" "dists/$SUITE/Release"
echo "repository: $R ($SUITE/$COMPONENT, $(echo $debs | wc -w) packages, signed by $SIGNING_KEY)"
