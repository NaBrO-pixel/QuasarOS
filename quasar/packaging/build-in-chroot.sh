#!/bin/sh
# quasar/packaging/build-in-chroot.sh CHROOT NOVAC_SRC [OUTDIR]: build and
# test the novac and Quasar packages in a Debian 13 chroot (README.md §2).
#
# CHROOT is a Debian 13 (trixie) tree, for example from
#     debootstrap --variant=minbase trixie CHROOT http://deb.debian.org/debian
# with the build dependencies of both source packages, lintian,
# binfmt-support, systemd, apt-utils and gnupg installed. Run as root. The script:
#   1. copies NOVAC_SRC and this QuasarOS checkout into new directories in
#      CHROOT/build (without build/ or .git/);
#   2. builds novac with dpkg-buildpackage (which runs its test suite) and
#      installs it;
#   3. builds the Quasar packages the same way;
#   4. runs lintian on every package (reported, not fatal);
#   5. mounts binfmt_misc in the chroot if it can, and runs
#      tests/installed.sh there;
#   6. runs repo/test.sh: a signed APT repository of the packages, made
#      with a throw-away key, used and refused by apt.
# The .deb files and logs are copied to OUTDIR (default ./build/packages).
set -eu
C=$(cd "$1" && pwd)
N=$(cd "$2" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
TOP=$(cd "$HERE/../.." && pwd)
OUT=${3:-$TOP/build/packages}
[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }
grep -q '^VERSION_CODENAME=trixie' "$C/etc/os-release" || { echo "$C is not Debian 13 (trixie)" >&2; exit 1; }
mkdir -p "$OUT" "$C/build"
J=$(mktemp -d "$C/build/job.XXXXXX")
JR=/build/${J##*/}
mkdir "$J/novac" "$J/quasar"
copy() { (cd "$1" && tar --exclude=./build --exclude=./.git --exclude='__pycache__' -cf - .) | tar -xf - -C "$2"; }
copy "$N" "$J/novac"
copy "$TOP" "$J/quasar"
for m in proc dev; do mountpoint -q "$C/$m" || mount --bind "/$m" "$C/$m"; done
in_chroot() { chroot "$C" /bin/sh -c "$1"; }

echo "== novac"
in_chroot "cd $JR/novac && dpkg-buildpackage -b -uc -us" >"$OUT/novac-build.log" 2>&1 || { tail -30 "$OUT/novac-build.log"; exit 1; }
in_chroot "apt-get install -y -q --reinstall $JR/novac_*.deb" >"$OUT/novac-install.log" 2>&1 || { tail -20 "$OUT/novac-install.log"; exit 1; }
echo "== quasar"
in_chroot "cd $JR/quasar && dpkg-buildpackage -b -uc -us" >"$OUT/quasar-build.log" 2>&1 || { tail -30 "$OUT/quasar-build.log"; exit 1; }
cp "$J"/*.deb "$J"/*.buildinfo "$J"/*.changes "$OUT/"
echo "== lintian"
in_chroot "lintian --info $JR/*.changes" >"$OUT/lintian.txt" 2>&1 || true
cat "$OUT/lintian.txt"
echo "== package tests"
B=$C/proc/sys/fs/binfmt_misc
[ -e "$B/register" ] || mount -t binfmt_misc binfmt_misc "$B" 2>/dev/null || echo "binfmt_misc could not be mounted; binfmt checks will be skipped"
in_chroot "sh $JR/quasar/quasar/packaging/tests/installed.sh $JR" 2>&1 | tee "$OUT/installed-test.log"
echo "== repository tests"
in_chroot "sh $JR/quasar/quasar/packaging/repo/test.sh $JR" 2>&1 | grep -v '^gpg:' | tee "$OUT/repo-test.log"
grep -q "package tests: .* 0 failed" "$OUT/installed-test.log"
grep -q "repository tests: .* 0 failed" "$OUT/repo-test.log"
