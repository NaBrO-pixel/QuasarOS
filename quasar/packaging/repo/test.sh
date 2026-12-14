#!/bin/sh
# quasar/packaging/repo/test.sh DEBDIR: checks of make-repo.sh with apt
# (README.md §5).
#
# Run as root, ONLY in a disposable Debian 13 system or chroot (it installs
# and purges packages). It creates throw-away GnuPG keys in a temporary
# directory; no key is kept. apt only reads this test's repository: the
# system's sources are not used, so no network is needed, and the packages
# installed from it (quasar-emulator, quasar-integration) need nothing that
# a Debian 13 base system lacks.
#
# Checks:
#   - make-repo.sh refuses to run without SIGNING_KEY, with an unknown key,
#     and on an existing directory;
#   - the repository has Debian's layout and a Release file signed by the
#     key (InRelease and Release.gpg verify with gpgv);
#   - apt accepts it with Signed-By naming the key, offers the packages from
#     it, and installs quasar-integration with quasar-emulator from it;
#   - apt refuses the repository when a Packages file was changed after
#     signing, when Signed-By names another key, and when it is unsigned.
set -u
D=$(cd "$1" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
MK=$HERE/make-repo.sh
export DEBIAN_FRONTEND=noninteractive
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
[ "$(id -u)" -eq 0 ] || { echo "FAIL: run as root, in a disposable system"; exit 1; }
for t in apt-ftparchive gpg gpgv; do command -v $t >/dev/null || { echo "FAIL: $t not installed"; exit 1; }; done

T=$(mktemp -d) || exit 1
chmod 755 "$T"          # apt's _apt user reads the repository
export GNUPGHOME=$T/gnupg
mkdir -m 700 "$GNUPGHOME"
newkey() {
    gpg --batch --passphrase '' --quick-gen-key "$1" ed25519 sign 1d >/dev/null 2>&1
    gpg --batch --with-colons --list-secret-keys "$1" | awk -F: '/^fpr/ { print $10; exit }'
}
KEY=$(newkey "Quasar repository test key <repo-test@invalid>")
OTHER=$(newkey "Another test key <other-test@invalid>")
[ -n "$KEY" ] && [ -n "$OTHER" ] || { echo "FAIL: could not create test keys"; exit 1; }
gpg --batch --export "$KEY" >"$T/key.gpg"
gpg --batch --export "$OTHER" >"$T/other.gpg"

# make-repo.sh refusals.
env -u SIGNING_KEY sh "$MK" "$D" "$T/r0" >/dev/null 2>&1; st=$?
[ $st -ne 0 ] && [ ! -e "$T/r0" ] && ok || bad "no SIGNING_KEY: status $st"
SIGNING_KEY=0000000000000000000000000000000000000000 sh "$MK" "$D" "$T/r0" >/dev/null 2>&1; st=$?
[ $st -eq 2 ] && [ ! -e "$T/r0" ] && ok || bad "unknown key: status $st"
mkdir "$T/r1"
SIGNING_KEY=$KEY sh "$MK" "$D" "$T/r1" >/dev/null 2>&1; st=$?
[ $st -eq 2 ] && ok || bad "existing directory: status $st"

# The repository.
R=$T/repo
SIGNING_KEY=$KEY sh "$MK" "$D" "$R" >"$T/make.log" 2>&1 && ok || { bad "make-repo.sh"; cat "$T/make.log"; }
I=$R/dists/trixie
for f in Release InRelease Release.gpg non-free/binary-amd64/Packages non-free/binary-amd64/Packages.gz; do
    [ -s "$I/$f" ] && ok || bad "missing dists/trixie/$f"
done
[ -n "$(ls "$R"/pool/non-free/q/quasar/quasar-emulator_*.deb 2>/dev/null)" ] && ok || bad "quasar-emulator not in pool/non-free/q/quasar"
ls "$R"/pool/*/*/*/*-dbgsym_* >/dev/null 2>&1 && bad "dbgsym packages in the repository" || ok
for p in quasar-emulator quasar-sdk quasar-integration quasar-desktop quasaros-session; do
    grep -qx "Package: $p" "$I/non-free/binary-amd64/Packages" && ok || bad "$p not in Packages"
done
gpgv --keyring "$T/key.gpg" "$I/InRelease" >/dev/null 2>&1 && ok || bad "InRelease does not verify"
gpgv --keyring "$T/key.gpg" "$I/Release.gpg" "$I/Release" >/dev/null 2>&1 && ok || bad "Release.gpg does not verify"
gpgv --keyring "$T/other.gpg" "$I/InRelease" >/dev/null 2>&1 && bad "InRelease verifies with another key" || ok
grep -q "^Origin: QuasarOS" "$I/Release" && grep -q "^Components: non-free" "$I/Release" && ok || bad "Release fields"

# apt against one repository only (this test's sources directory).
mkdir "$T/sources.d" "$T/lists" "$T/lists/partial"
chmod -R 755 "$T/lists"
APT="-o Dir::Etc::SourceList=/dev/null -o Dir::Etc::SourceParts=$T/sources.d -o Dir::State::Lists=$T/lists"
source_for() {   # source_for REPO KEYRING
    printf 'Types: deb\nURIs: file://%s\nSuites: trixie\nComponents: non-free\nSigned-By: %s\n' "$1" "$2" >"$T/sources.d/test.sources"
    rm -f "$T"/lists/*_* 2>/dev/null
}
source_for "$R" "$T/key.gpg"
# shellcheck disable=SC2086
apt-get $APT update >"$T/update.log" 2>&1 && ! grep -qE '^(W|E):' "$T/update.log" && ok || { bad "apt-get update"; cat "$T/update.log"; }
# shellcheck disable=SC2086
apt-cache $APT policy quasar-emulator 2>/dev/null | grep -q "file:$R trixie/non-free" && ok || bad "apt does not offer quasar-emulator from the repository"
# shellcheck disable=SC2086
apt-get $APT install -y -q quasar-integration >"$T/install.log" 2>&1 && ok || { bad "apt-get install"; tail -20 "$T/install.log"; }
case $(quasar version 2>&1) in "quasar "*) ok ;; *) bad "quasar not installed from the repository" ;; esac
[ -x /usr/libexec/quasar/quasar-exec ] && ok || bad "quasar-integration not installed from the repository"
# shellcheck disable=SC2086
apt-get $APT purge -y -q quasar-integration quasar-emulator >"$T/purge.log" 2>&1 && ok || bad "apt-get purge"

# refused NAME: apt-get update must fail with an error naming the problem.
refused() {
    name=$1 pattern=$2
    # shellcheck disable=SC2086
    apt-get $APT update >"$T/neg.log" 2>&1; st=$?
    if [ $st -ne 0 ] && grep -qE "$pattern" "$T/neg.log"; then ok
    else bad "$name: apt-get update status $st"; cat "$T/neg.log"; fi
}
# A Packages file changed after signing.
cp -a "$R" "$T/tampered"
P=$T/tampered/dists/trixie/non-free/binary-amd64
sed -i 's/^Version: .*/Version: 99/' "$P/Packages" && gzip -9nf -c "$P/Packages" >"$P/Packages.gz"
source_for "$T/tampered" "$T/key.gpg"
refused "tampered Packages" "Hash Sum mismatch|hashes do not match|File has unexpected size"
# Signed-By naming another key.
source_for "$R" "$T/other.gpg"
refused "wrong key" "NO_PUBKEY|not signed|signatures couldn't be verified|signature"
# No signature at all.
cp -a "$R" "$T/unsigned"
rm "$T/unsigned/dists/trixie/InRelease" "$T/unsigned/dists/trixie/Release.gpg"
source_for "$T/unsigned" "$T/key.gpg"
refused "unsigned" "not signed|does not have a Release file|is not signed"

gpgconf --kill gpg-agent 2>/dev/null
rm -r "$T"
echo "repository tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
