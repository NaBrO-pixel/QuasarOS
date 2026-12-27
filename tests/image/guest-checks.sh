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
# The Objective-C bundle (notes.m) runs and writes its report to $HOME.
# It also keeps defaults in, and writes a file to, FD-4's library
# (docs/FOUNDATION.md F8).
NOTES="notes: 1:read Middlemarch, 2:call Ada, 3:water the plants | caught: NSRangeException | defaults: read Middlemarch | timer: 3 ticks | library file: 3 lines | runtime: Quasar Objective-C"
NOTES_LIB=".local/share/quasar/Library"
cp -R "$T/Notes.app" /usr/local/lib/quasar/Applications/
check "quasar list shows the Objective-C bundle" wait_for 30 sh -c "quasar list --tsv | grep -q '^Notes	org.quasaros.test.notes	'"
rm -f /root/notes-report.txt
out=$(HOME=/root quasar open org.quasaros.test.notes 2>/dev/null)
if [ "$out" = "$NOTES" ]; then ok "quasar open of the Objective-C bundle"; else bad "quasar open of the Objective-C bundle" "$out"; fi
check "the Objective-C bundle wrote its report" grep -qxF "$NOTES" /root/notes-report.txt
check "its defaults are in the library's Preferences" test -s "/root/$NOTES_LIB/Preferences/org.quasaros.test.notes.plist"
check "its file is in the library's Application Support" test -s "/root/$NOTES_LIB/Application Support/Notes/notes.txt"
rm -rf /root/notes-report.txt "/root/$NOTES_LIB/Preferences/org.quasaros.test.notes.plist" "/root/$NOTES_LIB/Application Support/Notes"
rm -r /usr/local/lib/quasar/Applications/Notes.app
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
# us ARGS...: a command as the session's user, in the session's
# environment (Wayland display, D-Bus).
WD=$(cd "$RT" && ls -d wayland-[0-9] 2>/dev/null | head -1)
us() { runuser -u "$TU" -- env HOME="$H" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$RT" WAYLAND_DISPLAY="$WD" DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" "$@"; }
# settings_up NAME: Settings runs and owns its D-Bus name, then has time to
# draw (it shows its window first and reads the pages afterwards).
settings_up() {
    check "$1" wait_for 90 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus busctl --user status org.quasaros.Settings >/dev/null 2>&1"
    host sleep 12
}
# The display choice saved in boot 1 (see the end) is applied at login.
check "the display choices are applied at login" wait_for 60 sh -c "[ \"\$(runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -P Result quasaros-displays.service)\" = success ] && runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -P ExecMainStartTimestampMonotonic quasaros-displays.service | grep -qv '^0\$' || { runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -p Result -p ActiveState -p ExecMainStatus quasaros-displays.service | tr '\n' ' '; runuser -u $TU -- env XDG_RUNTIME_DIR=$RT journalctl -q --user -u quasaros-displays.service -n 5 --no-pager; false; }"
if [ "$BOOT" -eq 2 ]; then
    saved=$(sed -n 's/^\([^ #][^ ]*\) \([0-9]*x[0-9]*\) \(.*\)$/\1 \2 \3/p' "$H/.config/quasaros/displays" | head -1)
    set -- $saved
    check "boot 1 saved a display choice ($saved)" test -n "$saved"
    check "the saved mode is the display's mode after login" sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT WAYLAND_DISPLAY=$WD wlr-randr | grep -q '^    $2 px.*current' || runuser -u $TU -- env XDG_RUNTIME_DIR=$RT WAYLAND_DISPLAY=$WD wlr-randr"
    # Back to the display's preferred mode for the screen dumps that follow.
    pref=$(us wlr-randr | sed -n 's/^    \([0-9]*x[0-9]*\) px.*preferred.*/\1/p' | head -1)
    check "Settings restores the preferred mode ($pref)" us quasaros-settings --set-display "$1" "$pref" 1
fi
# Debian's own waybar and mako units are enabled for every graphical
# session; the QuasarOS drop-in skips them here, so each program runs once.
for u in waybar mako; do
    check "Debian's $u.service skipped in the session" sh -c "[ \"\$(runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -P ConditionResult $u.service)\" = no ]"
done
check "one panel" test "$(pgrep -u "$TU" -x waybar | wc -l)" -eq 1
check "one notification daemon" test "$(pgrep -u "$TU" -x mako | wc -l)" -eq 1
# The notification daemon on the bus is the session's, with QuasarOS's
# configuration, not one that D-Bus activation started (docs/DESKTOP.md DD-5).
check "the session's mako owns the notification service" wait_for 30 sh -c "o=\$(runuser -u $TU -- env XDG_RUNTIME_DIR=$RT DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus busctl --user status org.freedesktop.Notifications | sed -n 's/^PID=//p'); m=\$(runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -P MainPID quasaros-notifications.service); echo \"owner \$o, service \$m\"; [ -n \"\$o\" ] && [ \"\$o\" = \"\$m\" ]"
pid=$(pgrep -u "$TU" -x labwc | head -1)
check "labwc reads the user's appearance first" sh -c "tr '\\0' '\\n' < /proc/$pid/environ | grep -qx 'XDG_CONFIG_DIRS=$H/.local/state/quasaros/xdg:/etc/xdg'"
[ "$BOOT" -eq 1 ] && V=dark || V=light
check "appearance at login is $V" test "$(readlink "$H/.local/state/quasaros/xdg")" = /usr/share/quasaros/xdg/$V
check "foot accepts its configuration" runuser -u "$TU" -- env XDG_CONFIG_DIRS="$H/.local/state/quasaros/xdg" foot --check-config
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

# The launcher (Super+Space, QuasarOS Launcher since D6) lists the macOS
# application and starts it in foot under the bundle's app ID. A second
# Super+Space closes it. (The process name is cut to 15 characters.)
check "fuzzel is not installed" sh -c "! command -v fuzzel"
host key meta_l-spc
check "launcher opens with Super+Space" wait_for 30 pgrep -u "$TU" -x quasaros-launch
host sleep 3
host key meta_l-spc
check "a second Super+Space closes it" wait_for 20 sh -c "! pgrep -u $TU -x quasaros-launch"
host key meta_l-spc
check "launcher opens again" wait_for 30 pgrep -u "$TU" -x quasaros-launch
host sleep 3
host type hello
host sleep 2
host screendump launcher-$V
host key ret
check "launcher starts the macOS application in foot under its app ID" wait_for 60 pgrep -u "$TU" -f "^foot --title Hello --app-id quasar.org.quasaros.test.hello --hold quasar run /usr/local/lib/quasar/Applications/Hello.app\$"
check "the launcher closes after the start" wait_for 20 sh -c "! pgrep -u $TU -x quasaros-launch"
check "the start is counted ($BOOT)" grep -qx "$BOOT	quasar-org.quasaros.test.hello.desktop" "$H/.local/state/quasaros/launcher-uses"
host sleep 4
host screendump application-$V

# ---- The dock (docs/DESKTOP.md D7) ---------------------------------------------------------
# quasaros-dock replaces the panel's task list. The bundle is pinned next
# to the system's pins (Files, Foot, Settings); its window, started by the
# launcher above, is the active one. The host clicks the dock with the
# USB tablet: its last button is at 727,761 on the 1280x800 screen
# (tests/image/run.sh checks the dump's colours there).
check "quasaros-dock running" wait_for 60 uctl is-active --quiet quasaros-dock.service
check "the panel has no task list" sh -c "! grep -q 'wlr/taskbar' /etc/xdg/waybar/config.jsonc /usr/share/quasaros/xdg/*/waybar/config.jsonc 2>/dev/null"
if [ "$BOOT" -eq 1 ]; then
    check "the bundle is pinned" us quasaros-dock --pin quasar-org.quasaros.test.hello.desktop
else
    check "the pin is kept" sh -c "runuser -u $TU -- env HOME=$H PATH=/usr/bin:/bin quasaros-dock --pin quasar-org.quasaros.test.hello.desktop 2>&1 | grep -q 'already pinned'"
fi
# items FLAGS: the dock lists the system's pins, then the bundle with FLAGS
# (its window "Hello" running, or none).
HELLO_ITEM="4	quasar-org.quasaros.test.hello.desktop	quasar.org.quasaros.test.hello	"
items() {
    us quasaros-dock --items > /tmp/qd-items 2>&1 &&
        grep -qx "1	quasaros-files.desktop	org.quasaros.Files	pinned	-	Files" /tmp/qd-items &&
        grep -qx "2	foot.desktop	foot	pinned	-	Foot" /tmp/qd-items &&
        grep -qx "3	quasaros-settings.desktop	org.quasaros.Settings	pinned	-	Settings" /tmp/qd-items &&
        grep -q "^$HELLO_ITEM$1	" /tmp/qd-items && test "$(wc -l < /tmp/qd-items)" -eq 4
}
dock_shows() { # NAME FLAGS
    if wait_for 30 items "$2"; then ok "$1"; else bad "$1" "$(tr '\t\n' ' |' < /tmp/qd-items)"; fi
}
dock_shows "the dock shows the pins and the running bundle, active" pinned,running,active
host sleep 3
host screendump dock-$V
host click 727 761 left
dock_shows "a click on the active bundle minimises its window" pinned,running,minimized
host click 727 761 left
dock_shows "a second click shows it again, active" pinned,running,active
pkill -u "$TU" -f "^foot --title Hello --app-id quasar.org.quasaros.test.hello "
dock_shows "the dock sees the window close" pinned
host click 727 761 left
check "a click on the pinned bundle starts it as the launcher does" wait_for 60 pgrep -u "$TU" -f "^foot --title Hello --app-id quasar.org.quasaros.test.hello --hold quasar run /usr/local/lib/quasar/Applications/Hello.app\$"
dock_shows "its window shows in the dock" pinned,running,active
pkill -u "$TU" -f "^foot --title Hello --app-id quasar.org.quasaros.test.hello "
dock_shows "the dock sees it close" pinned
# The menu (right click) on Files: its first entry, Open, starts Files.
host click 553 761 right
host sleep 2
host screendump dock-menu-$V
host click 553 661 left
files_running() { runuser -u "$TU" -- env XDG_RUNTIME_DIR="$RT" DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" busctl --user status org.quasaros.Files >/dev/null 2>&1; }
check "Open in the Files button's menu starts Files" wait_for 60 files_running
host sleep 5
host key meta_l-q
check "Files closes" wait_for 30 sh -c "! pgrep -u $TU -x quasaros-files"
pkill -u "$TU" -x quasaros-files
# The pointer out of the way of later screen dumps.
host click 1279 400

# ---- System controls (docs/DESKTOP.md D3) ------------------------------------------------
# Network: NetworkManager, not systemd-networkd, manages the wired link.
check "NetworkManager active" systemctl is-active --quiet NetworkManager.service
check "systemd-networkd not running" sh -c "s=\$(systemctl is-active systemd-networkd.service); echo \"networkd: \$s, \$(systemctl is-enabled systemd-networkd.service)\"; [ \"\$s\" != active ]"
check "NetworkManager connected" wait_for 60 sh -c "nmcli -t -f STATE general | grep -qx connected"
# NetworkManager gives systemd-resolved the DNS server from DHCP (QEMU's
# user network: 10.0.2.3).
check "DNS through systemd-resolved" wait_for 30 sh -c "resolvectl dns | grep -q '10\.0\.2\.3' || { resolvectl dns; false; }"
# Settings' Network page shows what NetworkManager reports.
us quasaros-settings --print network > /tmp/qs-network 2>&1
check "Settings reads the network" grep -qx "networking: enabled" /tmp/qs-network
for d in $(nmcli -t -f DEVICE,TYPE device | awk -F: '$2 != "loopback" { print $1 }'); do
    check "Settings lists device $d" grep -qx "device: $d" /tmp/qs-network
    a=$(nmcli -g IP4.ADDRESS device show "$d" | head -1 | cut -d'|' -f1 | tr -d ' ')
    [ -n "$a" ] && check "Settings shows $d's address $a" grep -qx "  address: $a" /tmp/qs-network
done
nmcli -t -f NAME,TYPE connection show | grep -v ':loopback$' | sed 's/\\:/:/g; s/:[^:]*$//' > /tmp/nm-cons
check "Settings lists every saved connection" sh -c "n=0; while read -r c; do grep -qxF \"connection: \$c\" /tmp/qs-network || { echo \"missing \$c\"; cat /tmp/qs-network; exit 1; }; n=\$((n + 1)); done < /tmp/nm-cons; [ \$n -gt 0 ]"
# Super+N opens Settings on the Network page; its Advanced button
# (Alt+A) opens nmtui in a terminal. Super+Q closes each window.
host key meta_l-n
settings_up "Super+N opens Settings"
host screendump network-$V
host key alt-a
check "Settings' Advanced button opens nmtui" wait_for 30 pgrep -u "$TU" -x nmtui
host sleep 3
host key meta_l-q
check "nmtui closes" wait_for 30 sh -c "! pgrep -u $TU -x nmtui"
host sleep 1
host key meta_l-q
check "Settings closes" wait_for 30 sh -c "! pgrep -u $TU -x quasaros-settin"
# The session's user may change the network (polkit): asked from a
# terminal of the session, which logind counts as the active session.
rm -f /tmp/nm-perm
host key meta_l-ret
host sleep 3
host type "nmcli -t general permissions >/tmp/nm-perm; exit"
host key ret
check "the session's user may control the network" wait_for 30 grep -qx "org.freedesktop.NetworkManager.network-control:yes" /tmp/nm-perm
# Sound: PipeWire and WirePlumber for the user, the emulated sound card as
# the default output; the volume keys and the mute key work.
wp() { runuser -u "$TU" -- env XDG_RUNTIME_DIR="$RT" wpctl "$@"; }
check "PipeWire runs for the user" wait_for 30 pgrep -u "$TU" -x pipewire
check "WirePlumber runs for the user" wait_for 30 pgrep -u "$TU" -x wireplumber
check "PipeWire's PulseAudio server runs" wait_for 30 pgrep -u "$TU" -x pipewire-pulse
check "the sound card is the default output" wait_for 30 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT wpctl inspect @DEFAULT_AUDIO_SINK@ | grep -q 'api.alsa.pcm.card'"
wp set-mute @DEFAULT_AUDIO_SINK@ 0
wp set-volume @DEFAULT_AUDIO_SINK@ 0.40
host key volumeup
check "the volume-up key raises the volume" wait_for 10 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -qx 'Volume: 0.45'"
host key volumedown
host key volumedown
check "the volume-down key lowers it" wait_for 10 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -qx 'Volume: 0.35'"
host key audiomute
check "the mute key mutes" wait_for 10 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q MUTED"
host sleep 3
host screendump muted-$V
host key audiomute
check "the mute key unmutes" wait_for 10 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -qx 'Volume: 0.35'"
# Settings' Sound page shows what WirePlumber reports.
us quasaros-settings --print sound > /tmp/qs-sound 2>&1
dn=$(wp inspect @DEFAULT_AUDIO_SINK@ | sed -n 's/^ *\*\{0,1\} *node.description = "\(.*\)"$/\1/p' | head -1)
check "Settings shows the default output ($dn)" grep -qxF "output: $dn (default)" /tmp/qs-sound
check "Settings shows the volume" grep -qx "volume: 35%" /tmp/qs-sound
check "Settings shows the output is not muted" grep -qx "muted: no" /tmp/qs-sound
# Super+A opens Settings on the Sound page; Alt+M mutes and unmutes;
# Advanced (Alt+A) opens pulsemixer.
host key meta_l-a
settings_up "Super+A opens Settings"
host screendump sound-$V
host key alt-m
check "Settings' Mute button mutes" wait_for 10 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q MUTED"
host key alt-m
check "Settings' Mute button unmutes" wait_for 10 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -qx 'Volume: 0.35'"
host key alt-a
check "Settings' Advanced button opens pulsemixer" wait_for 30 pgrep -u "$TU" -f "pulsemixer"
host sleep 3
host key meta_l-q
check "pulsemixer closes" wait_for 30 sh -c "! pgrep -u $TU -f pulsemixer"
host sleep 1
host key meta_l-q
check "Settings closes" wait_for 30 sh -c "! pgrep -u $TU -x quasaros-settin"
# The panel shows a lost connection (the host checks the colour).
nmcli networking off
check "networking off" wait_for 30 sh -c "nmcli -t -f STATE general | grep -qx asleep"
host sleep 3
host screendump offline-$V
nmcli networking on
check "networking back on" wait_for 60 sh -c "nmcli -t -f STATE general | grep -qx connected"
# A new application is announced (quasar-app-entries --notify).
nt makoctl dismiss --all >/dev/null 2>&1
cp -R "$T/Hello.app" /tmp/Greeter.app
sed -i 's/org.quasaros.test.hello/org.quasaros.test.greeter/' /tmp/Greeter.app/Contents/Info.plist
mv /tmp/Greeter.app /usr/local/lib/quasar/Applications/
check "the new application gets an entry" wait_for 60 test -f "$H/.local/share/applications/quasar-org.quasaros.test.greeter.desktop"
# mako 1.10's "makoctl list" shows each notice's summary and application
# name, not its body; the screen dump that follows shows the body.
check "the new application is announced" wait_for 30 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus makoctl list > /tmp/mako-list; grep -q '^Notification [0-9]*: New application\$' /tmp/mako-list && grep -q '^  App name: Quasar\$' /tmp/mako-list || { cat /tmp/mako-list; runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show-environment | grep -E '^(WAYLAND_)?DISPLAY='; runuser -u $TU -- env XDG_RUNTIME_DIR=$RT journalctl -q --user -u quasar-app-entries.service -n 3 --no-pager; false; }"
host sleep 2
host screendump new-application-$V
nt makoctl dismiss --all >/dev/null 2>&1
# Removing it removes its entry, so the next boot installs it afresh.
rm -r /usr/local/lib/quasar/Applications/Greeter.app
check "the removed application loses its entry" wait_for 60 test ! -e "$H/.local/share/applications/quasar-org.quasaros.test.greeter.desktop"

# ---- Settings (docs/DESKTOP.md D4)
# (pgrep matches a process name's first 15 characters: "quasaros-settin".) ------------------------------------------------------
check "Settings is in the launcher" test -f /usr/share/applications/quasaros-settings.desktop
# Displays: the outputs the kernel reports connected, as wlr-randr sees them.
us quasaros-settings --print display > /tmp/qs-display 2>&1
for c in /sys/class/drm/card*-*; do
    [ "$(cat "$c/status" 2>/dev/null)" = connected ] || continue
    o=${c##*/card[0-9]-}
    check "Settings lists display $o" grep -qx "output: $o" /tmp/qs-display
done
OUT=$(sed -n 's/^output: //p' /tmp/qs-display | head -1)
ORIG_MODE=$(sed -n 's/^  mode: \(.*\) (current)$/\1/p' /tmp/qs-display | head -1)
# A smaller mode: QEMU's standard VGA has 16 MB of video memory, too
# little for two buffers of a larger one (1920x1080).
OTHER=$(sed -n 's/^  mode: \([0-9]*\)x\([0-9]*\)$/\1 \2/p' /tmp/qs-display | awk -v c="$ORIG_MODE" 'BEGIN { split(c, a, "x") } $1 * $2 < a[1] * a[2] { print $1 "x" $2; exit }')
check "the display has a current mode ($ORIG_MODE) and another ($OTHER)" sh -c "[ -n '$ORIG_MODE' ] && [ -n '$OTHER' ] || cat /tmp/qs-display"
if [ -n "$OTHER" ]; then
    check "Settings changes the mode to $OTHER" us quasaros-settings --set-display "$OUT" "$OTHER" 1
    check "the display shows $OTHER" sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT WAYLAND_DISPLAY=$WD wlr-randr | grep -q '^    $OTHER px.*current'"
    check "Settings changes it back" us quasaros-settings --set-display "$OUT" "$ORIG_MODE" 1
    check "the display shows $ORIG_MODE again" sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT WAYLAND_DISPLAY=$WD wlr-randr | grep -q '^    $ORIG_MODE px.*current'"
    check "the choice is saved" grep -qx "$OUT $ORIG_MODE 1" "$H/.config/quasaros/displays"
fi
check "a mode the display does not have is refused" sh -c "! runuser -u $TU -- env HOME=$H XDG_RUNTIME_DIR=$RT WAYLAND_DISPLAY=$WD quasaros-settings --set-display $OUT 7x7 1 2>/dev/null"
# Applications: the bundle installed above; Open (Alt+O) runs it.
us quasaros-settings --print applications > /tmp/qs-apps 2>&1
check "Settings lists the installed application" grep -qx "  identifier: org.quasaros.test.hello" /tmp/qs-apps
us setsid -f quasaros-settings --page applications >/dev/null 2>&1
settings_up "Settings opens on the Applications page"
host screendump applications-$V
pkill -u "$TU" -f "foot --hold .*quasar.* open org.quasaros.test.hello"
host key alt-o
check "Settings' Open button starts the application under its app ID" wait_for 60 pgrep -u "$TU" -f "foot --title Hello --app-id quasar.org.quasaros.test.hello --hold quasar open org.quasaros.test.hello"
host sleep 3
host key meta_l-q
host sleep 1
host key meta_l-q
check "Settings closes" wait_for 30 sh -c "! pgrep -u $TU -x quasaros-settin"
# ---- Files (docs/DESKTOP.md D5) -------------------------------------------------------------
check "Files is in the launcher" test -f /usr/share/applications/quasaros-files.desktop
# GLib opens folders with the application that <desktop>-mimeapps.list in
# XDG_CONFIG_DIRS names; the session sets both (the image has no gio
# command, so the files are checked; tests/installed.sh asks GLib).
uctl show-environment > /tmp/qs-senv
check "the session names its desktop QuasarOS" grep -qx "XDG_CURRENT_DESKTOP=QuasarOS:wlroots" /tmp/qs-senv
xd=$(sed -n 's/^XDG_CONFIG_DIRS=\([^:]*\).*/\1/p' /tmp/qs-senv)
check "the session's first configuration folder ($xd) opens folders with Files" grep -qx "inode/directory=quasaros-files.desktop" "$xd/quasaros-mimeapps.list"
# files_up NAME: Files runs and owns its D-Bus name, then has time to draw.
files_up() {
    check "$1" wait_for 90 sh -c "runuser -u $TU -- env XDG_RUNTIME_DIR=$RT DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus busctl --user status org.quasaros.Files >/dev/null 2>&1"
    host sleep 8
}
# The command line: list, copy into the user's applications folder (the
# launcher entries follow it), move to the trash.
UA=$H/.local/share/quasar/Applications
us quasaros-files --list /usr/local/lib/quasar/Applications > /tmp/qf-list 2>&1
check "Files lists the bundle as a macOS application" sh -c "grep -q '^application	Hello.app		.*	macOS application\$' /tmp/qf-list || cat /tmp/qf-list"
us mkdir -p "$UA"
check "Files copies the bundle into the user's applications" us quasaros-files --copy /usr/local/lib/quasar/Applications/Hello.app "$UA"
check "the copy is complete" cmp /usr/local/lib/quasar/Applications/Hello.app/Contents/MacOS/hello "$UA/Hello.app/Contents/MacOS/hello"
check "Quasar finds the user's copy" wait_for 30 sh -c "runuser -u $TU -- env HOME=$H quasar list --tsv | grep -qF '$UA/Hello.app'"
check "a second copy gets a free name, not the first's" sh -c "runuser -u $TU -- env HOME=$H PATH=/usr/bin:/bin quasaros-files --copy /usr/local/lib/quasar/Applications/Hello.app $UA && test -d '$UA/Hello (copy).app' && cmp -s /usr/local/lib/quasar/Applications/Hello.app/Contents/MacOS/hello $UA/Hello.app/Contents/MacOS/hello"
check "Files moves both to the trash" us quasaros-files --trash "$UA/Hello.app" "$UA/Hello (copy).app"
check "the trash holds them" sh -c "test -d $H/.local/share/Trash/files/Hello.app && test -f $H/.local/share/Trash/info/Hello.app.trashinfo && test -z \"\$(ls -A $UA)\""
check "the launcher entry stays (the system's copy)" wait_for 60 test -f "$H/.local/share/applications/quasar-org.quasaros.test.hello.desktop"
rm -r "$H/.local/share/Trash"
# The window: Super+E opens it at home; Ctrl+L goes to a typed folder,
# Enter opens the folder in the first row (Applications) and then the
# bundle in it, which Quasar runs in a terminal.
host key meta_l-e
files_up "Super+E opens Files"
host screendump files-$V
host key ctrl-l
host type /usr/local/lib/quasar
host key ret
host sleep 2
host key ret
host sleep 2
host key ret
check "Files starts the bundle with Quasar under its app ID" wait_for 60 pgrep -u "$TU" -f "foot --title Hello --app-id quasar.org.quasaros.test.hello --hold quasar run /usr/local/lib/quasar/Applications/Hello.app"
host sleep 3
pkill -u "$TU" -f "foot --title Hello .*--hold quasar run"
host sleep 2
host key meta_l-q
check "Files closes" wait_for 30 sh -c "! pgrep -u $TU -x quasaros-files"
pkill -u "$TU" -x quasaros-files

# ---- An Objective-C application (docs/OBJC_RUNTIME.md O7) ---------------------------------
# Notes.app (tests/image/notes.m) is installed now, after the dumps whose
# lists are checked, and the launcher starts it like Hello. It writes its
# report to the user's home, since the terminal's text cannot be read.
nt makoctl dismiss --all >/dev/null 2>&1
rm -f "$H/notes-report.txt"
cp -R "$T/Notes.app" /usr/local/lib/quasar/Applications/
check "the Objective-C bundle gets an entry" wait_for 60 test -f "$H/.local/share/applications/quasar-org.quasaros.test.notes.desktop"
host sleep 3
nt makoctl dismiss --all >/dev/null 2>&1
host key meta_l-spc
check "launcher opens for the Objective-C bundle" wait_for 30 pgrep -u "$TU" -x quasaros-launch
host sleep 3
host type notes
host sleep 2
host key ret
check "launcher starts the Objective-C application in foot under its app ID" wait_for 60 pgrep -u "$TU" -f "^foot --title Notes --app-id quasar.org.quasaros.test.notes --hold quasar run /usr/local/lib/quasar/Applications/Notes.app\$"
if wait_for 120 grep -qxF "$NOTES" "$H/notes-report.txt"; then ok "the Objective-C application ran to the end in the session"; else
    bad "the Objective-C application ran to the end in the session" "$(cat "$H/notes-report.txt" 2>&1)"
fi
check "its report belongs to the user" test "$(stat -c %U "$H/notes-report.txt" 2>/dev/null)" = "$TU"
check "its library file belongs to the user" test "$(stat -c %U "$H/$NOTES_LIB/Application Support/Notes/notes.txt" 2>/dev/null)" = "$TU"
host sleep 2
host screendump objc-$V
pkill -u "$TU" -f "^foot --title Notes "
rm -r /usr/local/lib/quasar/Applications/Notes.app "$H/notes-report.txt" "$H/$NOTES_LIB/Application Support/Notes"
rm -f "$H/$NOTES_LIB/Preferences/org.quasaros.test.notes.plist"
check "the Objective-C bundle's entry goes" wait_for 60 test ! -e "$H/.local/share/applications/quasar-org.quasaros.test.notes.desktop"
nt makoctl dismiss --all >/dev/null 2>&1

# ---- An AppKit application (docs/APPKIT.md A10) -------------------------------------------
# Checklist.app (the SDK's samples/objc/checklist.m) loads AppKit, so
# Quasar lists it as graphical, and its entry and the launcher start it
# without a terminal (DESKTOP.md DD-12). labwc centres its window (360x324
# with the in-window menu bar, a 34-pixel title bar and 1-pixel borders)
# between the panel and the dock's exclusive zone, so the point (x, y) of
# its 300-point content view (y up from the bottom) is at screen
# (460 + x, 558 - y). Keys and clicks come from the host.
CL_PREFS="$H/$NOTES_LIB/Preferences/org.quasaros.test.checklist.plist"
CL_RUN="^quasar run /usr/local/lib/quasar/Applications/Checklist.app\$"
rm -f "$CL_PREFS"
cp "$T/quit.script" /tmp/qs-quit.script
chmod 644 /tmp/qs-quit.script
cp -R "$T/Checklist.app" /usr/local/lib/quasar/Applications/
check "quasar lists the AppKit bundle as graphical" wait_for 30 sh -c "quasar list --tsv | grep -q '^Checklist	org.quasaros.test.checklist	.*	graphical\$'"
check "the AppKit bundle gets an entry without a terminal" wait_for 60 grep -qx "Terminal=false" "$H/.local/share/applications/quasar-org.quasaros.test.checklist.desktop"
host sleep 3
nt makoctl dismiss --all >/dev/null 2>&1
host key meta_l-spc
check "launcher opens for the AppKit bundle" wait_for 30 pgrep -u "$TU" -x quasaros-launch
host sleep 3
host type checklist
host sleep 2
host key ret
check "launcher starts the AppKit application without a terminal" wait_for 60 pgrep -u "$TU" -f "$CL_RUN"
check "no terminal is started for it" sh -c "! pgrep -u $TU -f 'foot --title Checklist'"
# The dock lists its window under the entry, matched by the app ID that
# AppKit gives it (DD-12), running and active.
CL_ITEM="	quasar-org.quasaros.test.checklist.desktop	quasar.org.quasaros.test.checklist	running,active	"
for i in $(seq 60); do
    us quasaros-dock --items > /tmp/qd-items 2>&1
    grep -q "$CL_ITEM" /tmp/qd-items && break
    sleep 1
done
if grep -q "$CL_ITEM" /tmp/qd-items; then ok "the dock shows its window under its entry, by its app ID, active"; else
    bad "the dock shows its window under its entry, by its app ID, active" "$(tr '\t\n' ' |' < /tmp/qd-items)"
fi
host sleep 3
# Three items typed into the field (the first responder), each added with
# Return; the check boxes of bread (content 31,207) and milk (31,233)
# clicked.
host type milk
host key ret
host type bread
host key ret
host type eggs
host key ret
host sleep 2
host click 491 351 left
host sleep 1
host click 491 325 left
host sleep 2
host screendump checklist-$V
# Remove Done (content 80,30) asks in a sheet; Return answers Remove.
host click 540 528 left
host sleep 3
host key ret
host sleep 2
# Command-Q is Ctrl+Q (APPKIT.md AO-1).
host key ctrl-q
check "Ctrl+Q (Command-Q) quits it" wait_for 30 sh -c "! pgrep -u $TU -f '$CL_RUN'"
# Started again offscreen with a script that quits at once, it finds in its
# defaults what was typed and clicked: eggs, the two checked items removed.
runuser -u "$TU" -- env HOME="$H" PATH=/usr/bin:/bin QUASAR_APPKIT_SCRIPT=/tmp/qs-quit.script quasar open org.quasaros.test.checklist > /tmp/qs-cl 2>&1
if grep -qx 'Checklist: 1 items kept from the last time, content 360 x 300' /tmp/qs-cl && grep -qx '  \[ \] eggs' /tmp/qs-cl; then
    ok "the typed items were kept, the checked ones removed through the sheet"
else
    bad "the typed items were kept, the checked ones removed through the sheet" "$(head -5 /tmp/qs-cl)"
fi
check "its defaults belong to the user" test "$(stat -c %U "$CL_PREFS" 2>/dev/null)" = "$TU"
rm -r /usr/local/lib/quasar/Applications/Checklist.app
rm -f "$CL_PREFS" /tmp/qs-quit.script
check "the AppKit bundle's entry goes" wait_for 60 test ! -e "$H/.local/share/applications/quasar-org.quasaros.test.checklist.desktop"
nt makoctl dismiss --all >/dev/null 2>&1

# About: the system's own description of itself.
us quasaros-settings --print about > /tmp/qs-about 2>&1
check "About names the system" grep -qx "system: $(. /etc/os-release && echo "$PRETTY_NAME")" /tmp/qs-about
check "About shows the desktop's version" grep -qx "desktop: $(dpkg-query -W -f '${Version}' quasaros-session)" /tmp/qs-about
check "About shows Quasar's version" grep -q "^quasar: quasar " /tmp/qs-about
check "About shows the kernel" grep -qx "kernel: $(uname -sr)" /tmp/qs-about
# Appearance: Super+I opens Settings on its first page.
host key meta_l-i
settings_up "Super+I opens Settings"
host screendump settings-$V
if [ "$BOOT" -eq 1 ]; then
    # Light (Alt+L) switches the session to the light appearance, which
    # the next boot keeps.
    ppid=$(uctl show -P MainPID quasaros-panel.service)
    host key alt-l
    check "Settings switches to light" wait_for 30 sh -c "test \"\$(readlink $H/.local/state/quasaros/xdg)\" = /usr/share/quasaros/xdg/light"
    check "the panel restarts with it" wait_for 30 sh -c "p=\$(runuser -u $TU -- env XDG_RUNTIME_DIR=$RT systemctl --user show -P MainPID quasaros-panel.service); [ -n \"\$p\" ] && [ \"\$p\" != 0 ] && [ \"\$p\" != $ppid ]"
    host sleep 8
    host screendump settings-switched-light
    host key meta_l-q
    check "Settings closes" wait_for 30 sh -c "! pgrep -u $TU -x quasaros-settin"
    host sleep 4
    host screendump desktop-light
    # A display choice for the next login (checked at boot 2's login).
    [ -n "$OTHER" ] && check "a display choice is saved for the next boot" us quasaros-settings --set-display "$OUT" "$OTHER" 1
else
    host key meta_l-q
    check "Settings closes" wait_for 30 sh -c "! pgrep -u $TU -x quasaros-settin"
    # Super+T still switches the appearance.
    host key meta_l-t
    check "Super+T switches to dark" wait_for 30 sh -c "test \"\$(readlink $H/.local/state/quasaros/xdg)\" = /usr/share/quasaros/xdg/dark"
fi
rm -r /usr/local/lib/quasar

echo "CHECKS DONE boot=$BOOT pass=$pass fail=$fail"
