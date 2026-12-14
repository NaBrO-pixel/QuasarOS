#!/bin/sh
# scripts/image-in-chroot.sh CHROOT DEBDIR [OUTDIR]: build the QuasarOS disk
# image in a Debian 13 chroot and boot-test it (docs/IMAGE.md §5).
#
# CHROOT is the Debian 13 tree used by quasar/packaging/build-in-chroot.sh,
# with mmdebstrap, dosfstools, mtools, fdisk, e2fsprogs, ovmf,
# qemu-system-x86, clang-18 and lld-18 installed. DEBDIR holds the Quasar
# .deb files that script made (quasar-emulator, quasar-integration, and
# quasar-sdk, which the test uses to build its Mach-O program). Run as
# root. The script:
#   1. copies this checkout (without build/ or .git/) and DEBDIR into a new
#      directory in CHROOT/build;
#   2. runs tests/image/refusals.sh (bad input is refused), then
#      scripts/build-image.sh;
#   3. builds the image a second time and checks that it is bit-for-bit
#      the same (SOURCE_DATE_EPOCH is the last commit's time unless set);
#   4. runs tests/image/run.sh on the image: two boots in QEMU;
#   5. copies the image, its manifest, checksums and logs to OUTDIR
#      (default ./build/image).
set -eu
C=$(cd "$1" && pwd)
D=$(cd "$2" && pwd)
TOP=$(cd "$(dirname "$0")/.." && pwd)
OUT=${3:-$TOP/build/image}
[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }
grep -q '^VERSION_CODENAME=trixie' "$C/etc/os-release" || { echo "$C is not Debian 13 (trixie)" >&2; exit 1; }
mkdir -p "$OUT" "$C/build"
J=$(mktemp -d "$C/build/image.XXXXXX")
JR=/build/${J##*/}
mkdir "$J/src" "$J/debs"
(cd "$TOP" && tar --exclude=./build --exclude=./.git -cf - .) | tar -xf - -C "$J/src"
cp "$D"/quasar-*.deb "$D"/quasaros-*.deb "$J/debs/"
for m in proc dev; do mountpoint -q "$C/$m" || mount --bind "/$m" "$C/$m"; done
in_chroot() { chroot "$C" /bin/sh -c "$1"; }
if [ -z "${SOURCE_DATE_EPOCH:-}" ]; then
    SOURCE_DATE_EPOCH=$(git -C "$TOP" log -1 --format=%ct 2>/dev/null) || { echo "set SOURCE_DATE_EPOCH (no git history)" >&2; exit 1; }
fi
SDE="SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH"

echo "== refusal tests"
in_chroot "sh $JR/src/tests/image/refusals.sh $JR/debs $JR/refusals" 2>&1 | tee "$OUT/refusals.log"
grep -q "refusal tests: .* 0 failed" "$OUT/refusals.log"
echo "== image"
in_chroot "$SDE sh $JR/src/scripts/build-image.sh $JR/debs $JR/out" >"$OUT/build.log" 2>&1 || { tail -30 "$OUT/build.log"; exit 1; }
tail -1 "$OUT/build.log"
echo "== reproducibility ($SDE)"
in_chroot "$SDE sh $JR/src/scripts/build-image.sh $JR/debs $JR/out2" >"$OUT/build2.log" 2>&1 || { tail -30 "$OUT/build2.log"; exit 1; }
if cmp -s "$J/out/SHA256SUMS" "$J/out2/SHA256SUMS" && cmp -s "$J/out/manifest.txt" "$J/out2/manifest.txt"; then
    echo "reproducible: two builds are identical ($(cut -d' ' -f1 "$J/out/SHA256SUMS"))" | tee "$OUT/repro.log"
else
    echo "FAIL: two builds differ" | tee "$OUT/repro.log"
    cat "$J/out/SHA256SUMS" "$J/out2/SHA256SUMS"
    exit 1
fi
cp "$J/out/manifest.txt" "$J/out/SHA256SUMS" "$OUT/"
cp --sparse=always "$J/out/quasaros-amd64.img" "$OUT/"
echo "== image tests"
in_chroot "sh $JR/src/tests/image/run.sh $JR/out/quasaros-amd64.img $(ls "$J"/debs/quasar-sdk_*.deb | sed "s|^$J|$JR|") $JR/test" 2>&1 \
    | grep -v '^ext2fs_check_if_mount' | tee "$OUT/test.log"
cp "$J"/test/serial-*.txt "$J"/test/checks-*.txt "$J"/test/shot-*.ppm "$OUT/" 2>/dev/null || true
grep -q "image tests: .* 0 failed" "$OUT/test.log"
