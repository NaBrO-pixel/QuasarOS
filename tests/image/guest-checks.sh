#!/bin/sh
# tests/image/guest-checks.sh BOOT: runs inside the booted QuasarOS image
# (tests/image/run.sh puts it on the test disk; its output goes to the
# second serial port). BOOT is 1 on
# the first boot and 2 on the second. Prints "CHECK ok NAME" or
# "CHECK FAIL NAME: detail" per check, then "CHECKS DONE boot=B pass=P fail=F".
set -u
BOOT=$1
T=$(cd "$(dirname "$0")" && pwd)
. "$T/expect.env"   # ROOT_GUID, PASSWORD, MIN_ROOT_MB
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "CHECK ok $1"; }
bad() { fail=$((fail + 1)); echo "CHECK FAIL $1: $2"; }
check() { # NAME COMMAND...: ok when COMMAND succeeds
    n=$1
    shift
    if out=$("$@" 2>&1); then ok "$n"; else bad "$n" "$(echo "$out" | tail -3 | tr '\n' ' ')"; fi
}

# The system came up without a failed unit.
state=$(systemctl is-system-running --wait 2>&1)
if [ "$state" = running ]; then ok "system running"; else
    bad "system running" "$state; failed: $(systemctl --failed --no-legend --plain | awk '{print $1}' | tr '\n' ' ')"
fi

# Boot chain: UEFI, systemd-boot, the root partition by PARTUUID.
check "booted with UEFI" test -d /sys/firmware/efi
loader=$(bootctl status 2>/dev/null | sed -n 's/^ *Product: //p' | head -1)
case $loader in "systemd-boot "*) ok "booted by systemd-boot" ;; *) bad "booted by systemd-boot" "loader '$loader'" ;; esac
check "root= on the command line" grep -q "root=PARTUUID=$ROOT_GUID" /proc/cmdline
src=$(findmnt -n -o SOURCE /)
check "root partition is the image's" test "$(blkid -s PARTUUID -o value "$src")" = "$ROOT_GUID"
check "ESP mounted at /efi" test "$(findmnt -n -o FSTYPE /efi)" = vfat
check "bootctl is-installed" bootctl is-installed --quiet
check "boot entry for the running kernel" test -s "/efi/loader/entries/quasaros-$(uname -r).conf"
check "boot loader random seed created" test -s /efi/loader/random-seed

# First boot: identity, root password, growth to the disk's size.
check "hostname" test "$(hostname)" = quasaros
mid=$(cat /etc/machine-id)
case $mid in [0-9a-f]*) [ ${#mid} -eq 32 ] && ok "machine ID set" || bad "machine ID set" "'$mid'" ;; *) bad "machine ID set" "'$mid'" ;; esac
hash=$(getent shadow root | cut -d: -f2)
case $hash in '$'*) ok "root password set" ;; *) bad "root password set" "shadow field '$hash'" ;; esac
# crypt(3) through perl-base (essential in Debian) with the stored salt.
matches() { perl -e 'exit(crypt($ARGV[0], $ARGV[1]) eq $ARGV[1] ? 0 : 1)' "$1" "$hash"; }
check "root password is the credential's" matches "$PASSWORD"
if matches "wrong-$PASSWORD"; then bad "another password does not match" "it matched"; else ok "another password does not match"; fi
mb=$(df -BM --output=size / | tail -1 | tr -dc 0-9)
check "root file system grew (${mb} MiB)" test "$mb" -ge "$MIN_ROOT_MB"
if [ "$BOOT" -eq 1 ]; then
    if systemctl is-active --quiet quasaros-firstboot.service; then ok "first-boot unit ran"; else
        bad "first-boot unit ran" "$(systemctl show -p ActiveState,Result,ConditionResult,ExecMainStatus quasaros-firstboot.service | tr '\n' ' ') $(journalctl -b -u quasaros-firstboot.service --no-pager -o cat 2>&1 | tail -5 | tr '\n' ' ')"
    fi
    mkdir -p /var/lib/quasaros-image-test
    echo "$mid" > /var/lib/quasaros-image-test/machine-id
    echo "$hash" > /var/lib/quasaros-image-test/root-hash
else
    check "machine ID kept" test "$mid" = "$(cat /var/lib/quasaros-image-test/machine-id)"
    check "root password kept" test "$hash" = "$(cat /var/lib/quasaros-image-test/root-hash)"
    r=$(systemctl show -P ConditionResult quasaros-firstboot.service)
    check "first-boot unit skipped (ConditionResult=$r)" test "$r" = no
fi

# Network: DHCP from QEMU's user network; resolved runs.
check "DHCP address" sh -c "ip -4 -o addr show | grep -q 'inet 10.0.2.15/'"
check "systemd-resolved" systemctl is-active --quiet systemd-resolved.service

# Packages: stock Debian sources only, a consistent dpkg database.
check "apt sources are Debian's" sh -c "! grep -rhsE 'file:|copy:|trusted=yes' /etc/apt/sources.list /etc/apt/sources.list.d"
check "apt sources name the mirror" sh -c "grep -rqs 'deb.debian.org' /etc/apt/sources.list /etc/apt/sources.list.d"
check "dpkg --audit" test -z "$(dpkg --audit 2>&1)"
check "apt-get check" apt-get check -q
for p in quasar-emulator quasar-integration quasar-desktop; do
    check "$p installed" sh -c "dpkg-query -W -f '\${db:Status-Abbrev}' $p | grep -q '^ii'"
done
check "quasar-sdk not installed" sh -c "! dpkg-query -W -f '\${db:Status-Abbrev}' quasar-sdk 2>/dev/null | grep -q '^ii'"

# Quasar.
check "quasar version" sh -c "quasar version | grep -q '^quasar '"
check "quasar doctor" quasar doctor
# (the sample also logs a line to standard error with NSLog)
out=$(quasar run "$T/hello" Ada 2>/dev/null)
case $out in "Hello, Ada! (3 characters)"*) ok "quasar run" ;; *) bad "quasar run" "$out" ;; esac
check "binfmt rule enabled" grep -qx enabled /proc/sys/fs/binfmt_misc/quasar-macho
cp "$T/hello" /tmp/hello && chmod +x /tmp/hello
out=$(/tmp/hello Ada 2>/dev/null)
case $out in "Hello, Ada! (3 characters)"*) ok "Mach-O program starts directly" ;; *) bad "Mach-O program starts directly" "$out" ;; esac
# Desktop entries (docs/DESKTOP.md D1): root's user manager runs the
# packaged user units; the path unit watches /usr/local/lib/quasar/
# Applications, which does not exist yet.
U="env XDG_RUNTIME_DIR=/run/user/0 systemctl --user"
E=/root/.local/share/applications/quasar-org.quasaros.test.hello.desktop
# wait_for SECONDS COMMAND...: until COMMAND succeeds.
wait_for() {
    w=$1
    shift
    while [ "$w" -gt 0 ]; do "$@" && return 0; sleep 1; w=$((w - 1)); done
    return 1
}
if systemctl start user@0.service 2>/dev/null; then ok "root's user manager starts"; else
    bad "root's user manager starts" "$(journalctl -b --no-pager -o cat -u user@0.service -u user-runtime-dir@0.service 2>&1 | tail -12 | tr '\n' ' ')"
fi
check "entries path unit active" wait_for 30 $U is-active --quiet quasar-app-entries.path
check "entries service ran at start" wait_for 30 sh -c "$U show -P Result quasar-app-entries.service | grep -qx success && test -d /root/.local/share/applications"
mkdir -p /usr/local/lib/quasar/Applications
cp -R "$T/Hello.app" /usr/local/lib/quasar/Applications/
if wait_for 60 test -f "$E"; then ok "entry appears when a bundle is copied in"; else
    bad "entry appears when a bundle is copied in" "$($U status quasar-app-entries.path quasar-app-entries.service 2>&1 | tail -6 | tr '\n' ' ')"
fi
check "entry runs the installed quasar" grep -qx 'Exec="/usr/bin/quasar" open "org.quasaros.test.hello"' "$E"
check "quasar list" sh -c "quasar list --tsv | grep -q '^Hello	org.quasaros.test.hello		x86_64	/usr/local/lib/quasar/Applications/Hello.app	'"
out=$(quasar open org.quasaros.test.hello Ada 2>/dev/null)
case $out in "Hello, Ada! (3 characters)"*) ok "quasar open" ;; *) bad "quasar open" "$out" ;; esac
rm -r /usr/local/lib/quasar/Applications/Hello.app
check "entry goes when the bundle is removed" wait_for 60 sh -c "! test -e $E"
rm -r /usr/local/lib/quasar
systemctl stop user@0.service

echo "CHECKS DONE boot=$BOOT pass=$pass fail=$fail"
