#!/bin/sh
# tests/image/run.sh IMAGE SDKDEB WORKDIR: boot the QuasarOS image in QEMU
# and check it from the inside (docs/IMAGE.md §5).
#
# Run in a Debian 13 system or chroot with qemu-system-x86, ovmf,
# e2fsprogs, clang-18 and lld-18. The image file itself is not changed:
# the test boots a sparse copy, enlarged to check that the root partition
# and file system grow on first boot.
#
# The checks run in the guest from a second disk and report on the second
# serial port (the first one has the console and a login prompt). They are started by a
# unit passed to the guest's systemd as a credential (QEMU's SMBIOS type
# 11), together with the root password, so the image carries no test
# hooks. The same copy is booted twice: first boot (first-boot setup,
# growth) and second boot (nothing re-done, state kept).
set -u
[ $# -eq 3 ] || { echo "usage: $0 IMAGE SDKDEB WORKDIR" >&2; exit 2; }
IMAGE=$1 SDKDEB=$2 W=$3
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../config/image/image.conf"
: "${QEMU_TIMEOUT:=900}"
for t in qemu-system-x86_64 mkfs.ext4 dpkg-deb base64; do
    command -v $t >/dev/null 2>&1 || { echo "FAIL: $t is not installed"; exit 1; }
done
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
[ -r $OVMF_CODE ] || { echo "FAIL: OVMF is not installed (package ovmf)"; exit 1; }
mkdir -p "$W"
W=$(cd "$W" && pwd)
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# ---- the test disk -------------------------------------------------------------------

TD=$W/testdisk
mkdir -p "$TD" "$W/sdk"
dpkg-deb -x "$SDKDEB" "$W/sdk"
S=$W/sdk/usr/lib/quasar/sdk
"$S/bin/quasar-cc" -O2 -o "$TD/hello" "$S/samples/c/hello.c" -framework Foundation >"$W/cc.log" 2>&1 \
    || { echo "FAIL: building the test program"; cat "$W/cc.log"; exit 1; }
mkdir -p "$TD/Hello.app/Contents/MacOS"
cp "$TD/hello" "$TD/Hello.app/Contents/MacOS/hello"
cat > "$TD/Hello.app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>hello</string>
  <key>CFBundleIdentifier</key>
  <string>org.quasaros.test.hello</string>
</dict>
</plist>
EOF
cp "$HERE/guest-checks.sh" "$TD/"
PASSWORD=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')
DISK_MB=4608
cat > "$TD/expect.env" <<EOF
ROOT_GUID=$IMAGE_ROOT_GUID
PASSWORD=$PASSWORD
MIN_ROOT_MB=$((DISK_MB - IMAGE_ESP_MB - 512))
EOF
rm -f "$W/testdisk.img"
mkfs.ext4 -q -L QUASARTEST -d "$TD" "$W/testdisk.img" 64M

# ---- the disk ------------------------------------------------------------------------

cp --sparse=always "$IMAGE" "$W/disk.img"
truncate -s ${DISK_MB}M "$W/disk.img"
cp $OVMF_VARS "$W/vars.fd"

# cred NAME FILE: a QEMU -smbios argument passing FILE as credential NAME.
cred() { echo "type=11,value=io.systemd.credential.binary:$1=$(base64 -w0 "$2")"; }

boot() { # N: boot the disk, run guest-checks.sh N, check the result
    n=$1
    cat > "$W/test.service" <<EOF
[Unit]
Description=QuasarOS image test (boot $n)
After=multi-user.target

[Service]
Type=exec
ExecStart=/bin/sh -c 'mkdir -p /run/quasaros-test && mount -o ro LABEL=QUASARTEST /run/quasaros-test && sh /run/quasaros-test/guest-checks.sh $n >/dev/ttyS1 2>&1; systemctl poweroff --no-block'
EOF
    printf '[Unit]\nWants=quasaros-image-test.service\n' > "$W/dropin.conf"
    printf '%s' "$PASSWORD" > "$W/password"
    timeout "$QEMU_TIMEOUT" qemu-system-x86_64 -machine q35 -m 2048 -smp 2 \
        -drive if=pflash,format=raw,unit=0,readonly=on,file=$OVMF_CODE \
        -drive if=pflash,format=raw,unit=1,file="$W/vars.fd" \
        -drive file="$W/disk.img",format=raw,if=virtio \
        -drive file="$W/testdisk.img",format=raw,if=virtio,readonly=on \
        -smbios "$(cred systemd.extra-unit.quasaros-image-test.service "$W/test.service")" \
        -smbios "$(cred systemd.unit-dropin.multi-user.target "$W/dropin.conf")" \
        -smbios "$(cred passwd.plaintext-password.root "$W/password")" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
        -display none -monitor none -serial file:"$W/serial-$n.log" -serial file:"$W/checks-$n.log" -no-reboot
    st=$?
    sed 's/\x1b\[[0-9;?!]*[a-zA-Z]//g' "$W/serial-$n.log" | tr -d '\r' > "$W/serial-$n.txt"
    tr -d '\r' < "$W/checks-$n.log" > "$W/checks-$n.txt"
    [ $st -eq 0 ] && ok || bad "boot $n: qemu status $st (124 is a timeout)"
    grep '^CHECK ' "$W/checks-$n.txt" | sed "s/^/  boot $n: /"
    done_line=$(grep "^CHECKS DONE boot=$n " "$W/checks-$n.txt")
    case $done_line in
        *" fail=0") ok ;;
        "") bad "boot $n: the checks did not finish (see $W/checks-$n.txt and serial-$n.txt)" ;;
        *) bad "boot $n: $done_line" ;;
    esac
    np=$(grep -c '^CHECK ok ' "$W/checks-$n.txt")
    [ "$np" -ge 20 ] && ok || bad "boot $n: only $np checks passed"
}

boot 1
boot 2
# The serial console showed the boot menu and the login prompt.
grep -q "quasaros login:" "$W/serial-1.txt" && ok || bad "no login prompt on the serial console"

echo "image tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
