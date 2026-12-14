#!/bin/sh
# tests/image/guest-checks.sh BOOT: runs inside the booted QuasarOS image
# (tests/image/run.sh puts it on the test disk; its output goes to the
# second serial port). BOOT is 1 on
# the first boot and 2 on the second. Prints "CHECK ok NAME" or
# "CHECK FAIL NAME: detail" per check, then "CHECKS DONE boot=B pass=P fail=F".
set -u
BOOT=$1
T=$(cd "$(dirname "$0")" && pwd)
. "$T/expect.env"   # ROOT_GUID, PASSWORD, USER_PASSWORD, MIN_ROOT_MB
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
for p in quasar-emulator quasar-integration quasar-desktop quasaros-session; do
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

# ---- The desktop session (docs/DESKTOP.md D2) ------------------------------------------
# A user logs in through the login screen with keys that the host types
# (tests/image/run.sh carries out the "HOST ..." lines printed here, in
# order, and checks the screen dumps against the palettes). The host
# answers each request on the third serial port once it is carried out,
# so a screen dump shows the screen at the point where it is requested.
exec 5</dev/ttyS2
stty raw -echo <&5
host() {
    echo "HOST $*"
    a=$(timeout 120 head -n 1 <&5)
    [ "$a" = "done $*" ] || bad "host request '$*'" "answered '$a'"
}
TU=ada
check "greetd active" systemctl is-active --quiet greetd.service
check "greetd uses the QuasarOS login configuration" sh -c "systemctl show -P ExecStart greetd.service | grep -q -- '--config /etc/quasaros/greetd.toml'"
check "login screen running" wait_for 90 pgrep -u _greetd -x tuigreet
[ "$BOOT" -eq 1 ] && { useradd -m -s /bin/bash "$TU"; echo "$TU:$USER_PASSWORD" | chpasswd; }
check "test user $TU exists" id "$TU"
H=$(getent passwd "$TU" | cut -d: -f6)
RT=/run/user/$(id -u "$TU")
mkdir -p /usr/local/lib/quasar/Applications
cp -R "$T/Hello.app" /usr/local/lib/quasar/Applications/
host sleep 3
host screendump greeter
if [ "$BOOT" -eq 1 ]; then
    host type "$TU"
    host key ret
    host sleep 2
else
    # tuigreet --remember: the user name is filled in already.
    check "login screen remembers the user" grep -qx "$TU" /var/cache/tuigreet/lastuser
fi
host type "$USER_PASSWORD"
host key ret
# uctl ARGS...: systemctl for the user's manager.
uctl() { runuser -u "$TU" -- env XDG_RUNTIME_DIR="$RT" systemctl --user "$@"; }
if wait_for 120 pgrep -u "$TU" -x labwc >/dev/null; then ok "login through the login screen starts labwc"; else
    bad "login through the login screen starts labwc" "$(loginctl list-sessions --no-legend | tr '\n' ' ') $(journalctl -b -u greetd -o cat --no-pager | tail -6 | tr '\n' ' ')"
fi
check "session on seat0" sh -c "loginctl list-sessions --no-legend | awk '\$3 == \"$TU\" && \$4 == \"seat0\"' | grep -q ."
check "session target active" wait_for 60 uctl is-active --quiet quasaros-session.target
for u in panel notifications wallpaper; do
    check "quasaros-$u running" wait_for 60 uctl is-active --quiet quasaros-$u.service
done
# Debian's own waybar and mako units are enabled for every graphical
# session; the QuasarOS drop-in skips them here, so each program runs once.
for u in waybar mako; do
    check "Debian's $u.service skipped in the session" sh -c "[ \"\$(runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -P ConditionResult $u.service)\" = no ]"
done
check "one panel" test "$(pgrep -u "$TU" -x waybar | wc -l)" -eq 1
check "one notification daemon" test "$(pgrep -u "$TU" -x mako | wc -l)" -eq 1
pid=$(pgrep -u "$TU" -x labwc | head -1)
check "labwc reads the user's appearance first" sh -c "tr '\\0' '\\n' < /proc/$pid/environ | grep -qx 'XDG_CONFIG_DIRS=$H/.local/state/quasaros/xdg:/etc/xdg'"
[ "$BOOT" -eq 1 ] && V=dark || V=light
check "appearance at login is $V" test "$(readlink "$H/.local/state/quasaros/xdg")" = /usr/share/quasaros/xdg/$V
check "foot accepts its configuration" runuser -u "$TU" -- env XDG_CONFIG_DIRS="$H/.local/state/quasaros/xdg" foot --check-config
check "fuzzel accepts its configuration" runuser -u "$TU" -- env XDG_CONFIG_DIRS="$H/.local/state/quasaros/xdg" fuzzel --check-config
check "the bundle is in the user's launcher entries" wait_for 60 test -f "$H/.local/share/applications/quasar-org.quasaros.test.hello.desktop"
sleep 8
host screendump desktop-$V

# Notifications: one through D-Bus, shown by mako.
nt() { runuser -u "$TU" -- env XDG_RUNTIME_DIR="$RT" DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" "$@"; }
check "notification accepted" nt busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
    org.freedesktop.Notifications Notify susssasa{sv}i QuasarOS 0 "" "QuasarOS test" "A notification from the image test" 0 0 0
check "notification shown by mako" wait_for 20 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus makoctl list | grep -q 'QuasarOS test'"
host sleep 2
host screendump notification-$V
nt makoctl dismiss --all >/dev/null 2>&1

# The launcher (Super+Space) lists the macOS application and starts it.
host key meta_l-spc
check "launcher opens with Super+Space" wait_for 30 pgrep -u "$TU" -x fuzzel
host sleep 2
host type hello
host sleep 2
host screendump launcher-$V
host key ret
check "launcher starts the macOS application through Quasar" wait_for 60 pgrep -u "$TU" -f "foot --hold .*quasar.* open org.quasaros.test.hello"
host sleep 4
host screendump application-$V

if [ "$BOOT" -eq 1 ]; then
    # Super+T switches to the light appearance, which the next boot keeps.
    ppid=$(uctl show -P MainPID quasaros-panel.service)
    host key meta_l-t
    check "Super+T switches to light" wait_for 30 sh -c "test \"\$(readlink $H/.local/state/quasaros/xdg)\" = /usr/share/quasaros/xdg/light"
    check "the panel restarts with it" wait_for 30 sh -c "p=\$(runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -P MainPID quasaros-panel.service); [ -n \"\$p\" ] && [ \"\$p\" != 0 ] && [ \"\$p\" != $ppid ]"
    host sleep 8
    host screendump desktop-light
fi
rm -r /usr/local/lib/quasar

echo "CHECKS DONE boot=$BOOT pass=$pass fail=$fail"
