#!/bin/sh
# scripts/build-image.sh DEBDIR OUTDIR: build the QuasarOS disk image
# (docs/IMAGE.md) from stock Debian 13 packages and the Quasar .deb files in
# DEBDIR (built by quasar/packaging/build-in-chroot.sh).
#
# Run as root in a Debian 13 system or chroot with mmdebstrap, e2fsprogs,
# dosfstools, mtools and fdisk installed, and network access to the
# mirror. Nothing on the build system is changed outside a temporary work
# directory and OUTDIR; no loop device is needed (the file systems are
# made from directories with mkfs.ext4 -d and mtools, and the disk is
# assembled with sfdisk and dd).
#
# OUTDIR receives:
#   quasaros-amd64.img   the raw GPT disk image (UEFI, systemd-boot)
#   manifest.txt         every installed package and version
#   SHA256SUMS           the image's checksum
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
[ $# -eq 2 ] || { echo "usage: $0 DEBDIR OUTDIR" >&2; exit 2; }
DEBDIR=$(cd "$1" && pwd)
mkdir -p "$2"
OUT=$(cd "$2" && pwd)
[ "$(id -u)" -eq 0 ] || { echo "error: run as root (in a Debian 13 system or chroot)" >&2; exit 1; }
for t in mmdebstrap mkfs.ext4 mkfs.vfat mcopy sfdisk; do
    command -v $t >/dev/null 2>&1 || { echo "error: $t is not installed" >&2; exit 1; }
done

. "$HERE/config/image/image.conf"

# SOURCE_DATE_EPOCH (reproducible-builds.org), when set, is the time of every
# file in the image and of the file systems (docs/IMAGE.md §6).
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
    export SOURCE_DATE_EPOCH
    export E2FSPROGS_FAKE_TIME=$SOURCE_DATE_EPOCH
fi

# The Quasar packages, one .deb each.
DEBS=""
for p in $IMAGE_QUASAR_PACKAGES; do
    n=$(ls "$DEBDIR/${p}"_*.deb 2>/dev/null | wc -l)
    [ "$n" -eq 1 ] || { echo "error: want one ${p}_*.deb in $DEBDIR, found $n" >&2; exit 1; }
    DEBS="$DEBS $(ls "$DEBDIR/${p}"_*.deb)"
done

W=$(mktemp -d /var/tmp/quasaros-image.XXXXXX)
ROOT=$W/root
ESP=$W/esp
cleanup() {
    mountpoint -q "$ROOT/efi" 2>/dev/null && umount "$ROOT/efi"
    rm -rf "$W"
}
trap cleanup EXIT
mkdir -p "$ESP" "$W/debs"
cp $DEBS "$W/debs/"

CMDLINE="root=PARTUUID=$IMAGE_ROOT_GUID $IMAGE_CMDLINE"
FSTAB="# QuasarOS image (docs/IMAGE.md).
PARTUUID=$IMAGE_ROOT_GUID  /     ext4  errors=remount-ro,x-systemd.growfs  0  1
PARTUUID=$IMAGE_ESP_GUID  /efi  vfat  umask=0077,shortname=winnt  0  2"

# The root file system. The customize hooks run in this order, with the
# target's /proc, /sys and /dev mounted by mmdebstrap.
echo "== root file system ($IMAGE_SUITE from $IMAGE_MIRROR)"
mmdebstrap --mode=root --variant=important --components="$IMAGE_COMPONENTS" \
    --include="$(echo $IMAGE_PACKAGES | tr ' ' ',')" \
    --customize-hook="mkdir -p \"\$1/tmp/quasar-debs\" && cp $W/debs/*.deb \"\$1/tmp/quasar-debs/\"" \
    --customize-hook='chroot "$1" sh -c "apt-get install -y -q /tmp/quasar-debs/*.deb && rm -r /tmp/quasar-debs"' \
    --customize-hook="cp -R $HERE/config/image/overlay/. \"\$1/\"" \
    --customize-hook="echo $IMAGE_HOSTNAME > \"\$1/etc/hostname\"" \
    --customize-hook="printf '127.0.0.1 localhost\n127.0.1.1 $IMAGE_HOSTNAME\n::1 localhost ip6-localhost ip6-loopback\n' > \"\$1/etc/hosts\"" \
    --customize-hook="printf '%s\n' \"$FSTAB\" > \"\$1/etc/fstab\"" \
    --customize-hook="mkdir -p \"\$1/efi\" \"\$1/etc/kernel\" && echo '$CMDLINE' > \"\$1/etc/kernel/cmdline\" && echo quasaros > \"\$1/etc/kernel/entry-token\" && echo layout=bls > \"\$1/etc/kernel/install.conf\"" \
    --customize-hook='chroot "$1" systemctl enable systemd-networkd.service systemd-resolved.service' \
    --customize-hook="mount --bind $ESP \"\$1/efi\"" \
    --customize-hook='chroot "$1" env SYSTEMD_RELAX_ESP_CHECKS=1 bootctl install --esp-path=/efi --no-variables --entry-token=literal:quasaros' \
    --customize-hook='for k in "$1"/boot/vmlinuz-*; do v=${k##*/vmlinuz-}; chroot "$1" env SYSTEMD_RELAX_ESP_CHECKS=1 BOOT_MNT=/efi kernel-install --esp-path=/efi add "$v" "/boot/vmlinuz-$v"; done' \
    --customize-hook="umount \"\$1/efi\"" \
    --customize-hook="chroot \"\$1\" dpkg-query -W -f '\${binary:Package} \${Version}\n' > $W/manifest.txt" \
    "$IMAGE_SUITE" "$ROOT" "$IMAGE_MIRROR"

# Per-machine state must not be shipped: each installation gets its own
# machine ID and boot-loader random seed. "uninitialized" (machine-id(5))
# makes the first boot a first boot (ConditionFirstBoot=yes); an empty file
# would not.
rm -f "$ESP/loader/random-seed"
echo uninitialized > "$ROOT/etc/machine-id"
cp "$HERE/boot/loader.conf" "$ESP/loader/loader.conf"

# Checks on what was built, before it becomes an image.
fail() { echo "error: $*" >&2; exit 1; }
n=$(ls "$ESP"/loader/entries/quasaros-*.conf 2>/dev/null | wc -l)
[ "$n" -ge 1 ] || fail "no boot entry was written"
for e in "$ESP"/loader/entries/quasaros-*.conf; do
    grep -q "^options .*root=PARTUUID=$IMAGE_ROOT_GUID" "$e" || fail "$e lacks the root partition"
    for f in $(awk '$1 == "linux" || $1 == "initrd" { print $2 }' "$e"); do
        [ -s "$ESP$f" ] || fail "$e names $f, which is not on the ESP"
    done
done
[ -s "$ESP/EFI/BOOT/BOOTX64.EFI" ] || fail "no EFI/BOOT/BOOTX64.EFI"
[ "$(cat "$ROOT/etc/machine-id")" = uninitialized ] || fail "/etc/machine-id is not 'uninitialized'"
[ ! -e "$ROOT/var/lib/dbus/machine-id" ] || [ -L "$ROOT/var/lib/dbus/machine-id" ] || fail "a D-Bus machine ID was left in the image"
[ ! -e "$ROOT/var/lib/systemd/random-seed" ] || fail "a random seed was left in the image"
for p in $IMAGE_QUASAR_PACKAGES; do grep -q "^$p " "$W/manifest.txt" || fail "$p is not installed"; done
[ ! -e "$ROOT/tmp/quasar-debs" ] || fail "the .deb files were left in the image"
grep -rqs "file:\|copy:\|trusted=yes" "$ROOT/etc/apt/sources.list" "$ROOT/etc/apt/sources.list.d" && fail "a build-only apt source was left in the image"

# The file systems.
echo "== file systems"
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
    find "$ROOT" "$ESP" -newermt "@$SOURCE_DATE_EPOCH" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
fi
used=$(du -sm "$ROOT" | cut -f1)
[ $((used + used / 4 + 256)) -le "$IMAGE_ROOT_MB" ] || fail "IMAGE_ROOT_MB=$IMAGE_ROOT_MB is too small for $used MiB"
mkfs.ext4 -q -L quasaros-root -U "$IMAGE_ROOT_FS_UUID" -E "hash_seed=$IMAGE_ROOT_FS_UUID,root_owner=0:0" \
    -d "$ROOT" "$W/root.img" "${IMAGE_ROOT_MB}M"
INVARIANT=""
[ -n "${SOURCE_DATE_EPOCH:-}" ] && INVARIANT=--invariant
mkfs.vfat -C -F 32 $INVARIANT -n QUASAR-ESP -i "$IMAGE_ESP_VOLID" "$W/esp.img" $((IMAGE_ESP_MB * 1024)) >/dev/null
MTOOLS_SKIP_CHECK=1 mcopy -s -m -i "$W/esp.img" "$ESP"/* ::/

# The disk: GPT, 1 MiB alignment, the ESP then the root partition, with the
# discoverable-partitions type for x86-64 roots.
echo "== disk"
IMG=$W/quasaros-amd64.img
total=$((1 + IMAGE_ESP_MB + IMAGE_ROOT_MB + 1))
truncate -s "${total}M" "$IMG"
sfdisk -q "$IMG" <<EOF
label: gpt
label-id: $IMAGE_DISK_GUID
unit: sectors
first-lba: 2048

start=2048, size=$((IMAGE_ESP_MB * 2048)), type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=$IMAGE_ESP_GUID, name="esp"
start=$((2048 + IMAGE_ESP_MB * 2048)), size=$((IMAGE_ROOT_MB * 2048)), type=4F68BCE3-E8CD-4DB1-96E7-FBCAF984B709, uuid=$IMAGE_ROOT_GUID, name="root"
EOF
dd if="$W/esp.img" of="$IMG" bs=1M seek=1 conv=notrunc,sparse status=none
dd if="$W/root.img" of="$IMG" bs=1M seek=$((1 + IMAGE_ESP_MB)) conv=notrunc,sparse status=none

mv "$IMG" "$OUT/quasaros-amd64.img"
mv "$W/manifest.txt" "$OUT/manifest.txt"
(cd "$OUT" && sha256sum quasaros-amd64.img > SHA256SUMS)
echo "== $OUT/quasaros-amd64.img ($total MiB, $(wc -l < "$OUT/manifest.txt") packages)"
