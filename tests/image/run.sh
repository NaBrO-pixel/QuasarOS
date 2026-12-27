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
#
# The desktop checks need a keyboard and a screen. The guest asks for them
# with "HOST ..." lines on the check port: "type TEXT", "key KEYS",
# "sleep N", "screendump NAME" and "click X Y [BUTTON]". This script carries
# them out in order through QEMU's monitor (sendkey, screendump) and its
# QMP socket (a USB tablet's absolute pointer events) and answers each with
# "done REQUEST" on the guest's third serial port (a pipe), which the
# guest waits for. Afterwards it compares pixels of the "desktop-*",
# "notification-*", alert ("muted-*", "offline-*"), Settings, Files,
# Launcher and Dock dumps with the colours in desktop/session/palette, and
# checks that the "checklist-*" dumps show the AppKit window in the
# session's appearance.
set -u
[ $# -eq 3 ] || { echo "usage: $0 IMAGE SDKDEB WORKDIR" >&2; exit 2; }
IMAGE=$1 SDKDEB=$2 W=$3
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/../../config/image/image.conf"
: "${QEMU_TIMEOUT:=1500}"
PALETTES=$HERE/../../desktop/session/palette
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
# Notes.app: an Objective-C program (classes, ARC, blocks, Foundation,
# exceptions; defaults, a timer and a file in FD-4's library), started from
# the launcher in the guest (docs/OBJC_RUNTIME.md O7, docs/FOUNDATION.md F8).
"$S/bin/quasar-cc" -O2 -fobjc-arc -fobjc-exceptions -Wall -Wextra -Werror -o "$TD/notes" "$HERE/notes.m" \
    -framework Foundation -lobjc >"$W/cc-notes.log" 2>&1 \
    || { echo "FAIL: building the Objective-C test program"; cat "$W/cc-notes.log"; exit 1; }
mkdir -p "$TD/Notes.app/Contents/MacOS"
mv "$TD/notes" "$TD/Notes.app/Contents/MacOS/notes"
cat > "$TD/Notes.app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>notes</string>
  <key>CFBundleIdentifier</key>
  <string>org.quasaros.test.notes</string>
</dict>
</plist>
EOF
# Checklist.app: the SDK's AppKit sample (samples/objc/checklist.m) built
# with the packaged SDK, started from the launcher in the guest and driven
# with keys and clicks through the compositor (docs/APPKIT.md A10).
"$S/bin/quasar-cc" -O2 -fobjc-arc -Wall -Wextra -Werror -o "$TD/checklist" "$S/samples/objc/checklist.m" \
    -framework AppKit -framework Foundation -lobjc >"$W/cc-checklist.log" 2>&1 \
    || { echo "FAIL: building the AppKit test program"; cat "$W/cc-checklist.log"; exit 1; }
mkdir -p "$TD/Checklist.app/Contents/MacOS"
mv "$TD/checklist" "$TD/Checklist.app/Contents/MacOS/checklist"
cat > "$TD/Checklist.app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>checklist</string>
  <key>CFBundleIdentifier</key>
  <string>org.quasaros.test.checklist</string>
</dict>
</plist>
EOF
printf 'quit\n' > "$TD/quit.script"
cp "$HERE/guest-checks.sh" "$TD/"
PASSWORD=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')
# The desktop test user's password; hexadecimal, so the host can type it.
USER_PASSWORD=$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
DISK_MB=4608
cat > "$TD/expect.env" <<EOF
ROOT_GUID=$IMAGE_ROOT_GUID
PASSWORD=$PASSWORD
USER_PASSWORD=$USER_PASSWORD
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

# ---- the keyboard and the screen ---------------------------------------------------------

# mon COMMAND: a QEMU monitor command (fd 3 is the monitor's input).
mon() { echo "$1" >&3; }
# qmp JSON: a QMP command (fd 5 is the QMP pipe's input).
qmp() { echo "$1" >&5; }
# ev EVENTS: one input-send-event with the given events (JSON objects).
ev() { qmp "{\"execute\": \"input-send-event\", \"arguments\": {\"events\": [$1]}}"; }
SCREEN_W=1280 SCREEN_H=800
# act N VERB ARGS: carry out one "HOST" request of boot N.
act() {
    n=$1 verb=$2
    shift 2
    case $verb in
    type)
        # The newline matters: read drops a last line without one.
        printf '%s\n' "$*" | fold -w1 | while IFS= read -r c; do
            case $c in
                [a-z0-9]) k=$c ;; -) k=minus ;; .) k=dot ;; ' ') k=spc ;; /) k=slash ;; ';') k=semicolon ;;
                '>') k=shift-dot ;; *) echo "FAIL: cannot type '$c'"; continue ;;
            esac
            mon "sendkey $k"
            sleep 0.2
        done ;;
    key) mon "sendkey $1"; sleep 0.5 ;;
    sleep) sleep "$1" ;;
    click)
        # The tablet's axes run from 0 to 32767 across the screen.
        x=$(( ($1 * 32767 + SCREEN_W / 2) / SCREEN_W )) y=$(( ($2 * 32767 + SCREEN_H / 2) / SCREEN_H ))
        ev "{\"type\": \"abs\", \"data\": {\"axis\": \"x\", \"value\": $x}}, {\"type\": \"abs\", \"data\": {\"axis\": \"y\", \"value\": $y}}"
        sleep 0.5
        if [ -n "${3:-}" ]; then
            ev "{\"type\": \"btn\", \"data\": {\"down\": true, \"button\": \"$3\"}}"
            sleep 0.1
            ev "{\"type\": \"btn\", \"data\": {\"down\": false, \"button\": \"$3\"}}"
            sleep 0.5
        fi ;;
    screendump)
        mon "screendump $W/shot-$n-$1.ppm"
        sleep 2 ;;
    *) echo "FAIL: unknown host request '$verb'" ;;
    esac
}
# serve N PID: carry out boot N's requests until PID ends.
serve() {
    done_n=0
    while kill -0 "$2" 2>/dev/null; do
        tr -d '\r' < "$W/checks-$1.log" 2>/dev/null | grep -a '^HOST ' > "$W/host-$1.req"
        total=$(wc -l < "$W/host-$1.req")
        while [ "$done_n" -lt "$total" ]; do
            done_n=$((done_n + 1))
            r=$(sed -n "${done_n}p" "$W/host-$1.req" | cut -d' ' -f2-)
            act "$1" $r
            # The guest waits for this answer (third serial port).
            echo "done $r" >&4
        done
        sleep 1
    done
}
# pixel FILE X Y: the colour at (X, Y) of a binary PPM file, as rrggbb.
pixel() {
    hdr=$(head -n 3 "$1" | tr '\n' ' ')
    set -- "$1" "$2" "$3" $hdr
    [ "$4" = P6 ] || { echo none; return; }
    hlen=$(printf '%s\n%s %s\n%s\n' "$4" "$5" "$6" "$7" | wc -c)
    od -An -tx1 -j $((hlen + ($3 * $5 + $2) * 3)) -N3 "$1" | tr -d ' \n'
}
# near A B TOL: whether colours A and B (rrggbb) differ by at most TOL in
# each channel.
near() {
    for i in 1 3 5; do
        a=$(printf '%d' "0x$(echo "$1" | cut -c$i-$((i + 1)))")
        b=$(printf '%d' "0x$(echo "$2" | cut -c$i-$((i + 1)))")
        d=$((a - b))
        [ ${d#-} -le "$3" ] || return 1
    done
}
colour() { sed -n "s/^$2=#//p" "$PALETTES/$1.env"; }
# shows FILE Y0 Y1 COLOUR TOL: whether rows Y0..Y1 of a binary PPM file have
# a pixel within TOL per channel of COLOUR (rrggbb).
shows() {
    hdr=$(head -n 3 "$1" | tr '\n' ' ')
    set -- "$1" "$2" "$3" "$4" "$5" $hdr
    [ "$6" = P6 ] || return 1
    hlen=$(printf '%s\n%s %s\n%s\n' "$6" "$7" "$8" "$9" | wc -c)
    od -An -v -tu1 -w3 -j $((hlen + $2 * $7 * 3)) -N $(( ($3 - $2 + 1) * $7 * 3 )) "$1" |
        awk -v r="$(printf '%d' "0x$(echo "$4" | cut -c1-2)")" -v g="$(printf '%d' "0x$(echo "$4" | cut -c3-4)")" \
            -v b="$(printf '%d' "0x$(echo "$4" | cut -c5-6)")" -v t="$5" '
            function d(x, y) { return x > y ? x - y : y - x }
            d($1, r) <= t && d($2, g) <= t && d($3, b) <= t { found = 1; exit } END { exit !found }'
}
# alert N NAME VARIANT WANT: the panel of dump NAME-VARIANT shows text in the
# variant's URGENT colour (WANT yes: a muted sound or lost network) or not.
alert() {
    f=$W/shot-$1-$2-$3.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump $2-$3"; return; }
    if shows "$f" 4 26 "$(colour "$3" URGENT)" 24; then got=yes; else got=no; fi
    [ "$got" = "$4" ] && ok || bad "boot $1: $2-$3: URGENT colour in the panel: $got, want $4"
}
# screen N VARIANT: the panel and the wallpaper of dump desktop-VARIANT
# have the variant's colours.
screen() {
    f=$W/shot-$1-desktop-$2.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump desktop-$2"; return; }
    p=$(pixel "$f" 900 4) && near "$p" "$(colour "$2" SURFACE)" 3 && ok || bad "boot $1: panel colour $p, want $2 $(colour "$2" SURFACE)"
    p=$(pixel "$f" 3 796) && near "$p" "$(colour "$2" BG_DEEP)" 16 && ok || bad "boot $1: wallpaper colour $p, want about $2 $(colour "$2" BG_DEEP)"
}
# note N VARIANT: dump notification-VARIANT shows the notification: mako's
# box (top right, 360 wide, 12 from the edges, below the panel or not) has
# the variant's surface colour where the wallpaper would be darker or
# lighter.
note() {
    f=$W/shot-$1-notification-$2.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump notification-$2"; return; }
    p=$(pixel "$f" 1250 60) && near "$p" "$(colour "$2" SURFACE)" 3 && ok || bad "boot $1: no notification drawn (colour $p at 1250,60, want $2 $(colour "$2" SURFACE))"
}

# win N NAME VARIANT: dump NAME of boot N shows the Settings window (860x600,
# centred below the panel) in VARIANT's colours: the page's background is
# BG and the sidebar's SURFACE, from settings.css.
win() {
    f=$W/shot-$1-$2.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump $2"; return; }
    p=$(pixel "$f" 1000 600) && near "$p" "$(colour "$3" BG)" 3 && ok || bad "boot $1: $2: page colour $p at 1000,600, want $3 $(colour "$3" BG)"
    p=$(pixel "$f" 260 600) && near "$p" "$(colour "$3" SURFACE)" 3 && ok || bad "boot $1: $2: sidebar colour $p at 260,600, want $3 $(colour "$3" SURFACE)"
}

# fwin N NAME VARIANT: dump NAME of boot N shows the Files window (960x620,
# centred below the panel): the empty part of its list has VARIANT's BG
# (list.qs-files in settings.css), not the darker wallpaper.
fwin() {
    f=$W/shot-$1-$2.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump $2"; return; }
    p=$(pixel "$f" 900 450) && near "$p" "$(colour "$3" BG)" 3 && ok || bad "boot $1: $2: list colour $p at 900,450, want $3 $(colour "$3" BG)"
}

# lwin N VARIANT: dump launcher-VARIANT of boot N shows the launcher (560x440,
# a layer-shell overlay centred on the 1280x800 screen, or on the part
# between the 30-pixel panel and the dock's exclusive zone, or below the
# panel: its first row spans y 236-282, 251-297 or 221-267 or so) with one
# row, selected:
# the empty part of its list has VARIANT's BG (list.qs-launcher), and the
# screen outside it does not.
lwin() {
    f=$W/shot-$1-launcher-$2.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump launcher-$2"; return; }
    p=$(pixel "$f" 640 520) && near "$p" "$(colour "$2" BG)" 3 && ok || bad "boot $1: launcher list colour $p at 640,520, want $2 $(colour "$2" BG)"
    p=$(pixel "$f" 640 258) && ! near "$p" "$(colour "$2" BG)" 3 && ok || bad "boot $1: no selected row at 640,258 (colour $p is the list's background)"
}

# dock N VARIANT: dump dock-VARIANT of boot N shows the dock (a layer-shell
# bar at the bottom, 6 pixels up, with four buttons: x 519-760, y 729-793)
# with its last button (Hello, centred at 727,761) active: the bar has
# VARIANT's SURFACE and the active button SURFACE_ALT (settings.css).
dock() {
    f=$W/shot-$1-dock-$2.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump dock-$2"; return; }
    p=$(pixel "$f" 521 761) && near "$p" "$(colour "$2" SURFACE)" 3 && ok || bad "boot $1: dock colour $p at 521,761, want $2 $(colour "$2" SURFACE)"
    p=$(pixel "$f" 703 761) && near "$p" "$(colour "$2" SURFACE_ALT)" 3 && ok || bad "boot $1: active button colour $p at 703,761, want $2 $(colour "$2" SURFACE_ALT)"
}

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
    rm -f "$W/mon.in" "$W/mon.out" "$W/ack.in" "$W/ack.out" "$W/qmp.in" "$W/qmp.out"
    mkfifo "$W/mon.in" "$W/mon.out" "$W/ack.in" "$W/ack.out" "$W/qmp.in" "$W/qmp.out"
    : > "$W/checks-$n.log"
    timeout "$QEMU_TIMEOUT" qemu-system-x86_64 -machine q35 -m 2048 -smp 2 -vga std \
        -drive if=pflash,format=raw,unit=0,readonly=on,file=$OVMF_CODE \
        -drive if=pflash,format=raw,unit=1,file="$W/vars.fd" \
        -drive file="$W/disk.img",format=raw,if=virtio \
        -drive file="$W/testdisk.img",format=raw,if=virtio,readonly=on \
        -smbios "$(cred systemd.extra-unit.quasaros-image-test.service "$W/test.service")" \
        -smbios "$(cred systemd.unit-dropin.multi-user.target "$W/dropin.conf")" \
        -smbios "$(cred passwd.plaintext-password.root "$W/password")" \
        -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
        -device qemu-xhci -device usb-tablet \
        -display none -monitor pipe:"$W/mon" -qmp pipe:"$W/qmp" -serial file:"$W/serial-$n.log" -serial file:"$W/checks-$n.log" \
        -serial pipe:"$W/ack" \
        -audiodev none,id=snd0 -device ich9-intel-hda -device hda-duplex,audiodev=snd0 -no-reboot &
    qpid=$!
    cat "$W/mon.out" > "$W/monitor-$n.log" &
    exec 3>"$W/mon.in"
    cat "$W/ack.out" > /dev/null &
    exec 4>"$W/ack.in"
    cat "$W/qmp.out" > "$W/qmp-$n.log" &
    exec 5>"$W/qmp.in"
    qmp '{"execute": "qmp_capabilities"}'
    serve "$n" "$qpid"
    wait "$qpid"
    st=$?
    exec 3>&- 4>&- 5>&-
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
screen 1 dark
screen 1 light
note 1 dark
alert 1 desktop dark no
alert 1 muted dark yes
alert 1 offline dark yes
for d in settings network sound applications; do win 1 $d-dark dark; done
win 1 settings-switched-light light
fwin 1 files-dark dark
lwin 1 dark
dock 1 dark
boot 2
screen 2 light
note 2 light
alert 2 desktop light no
alert 2 muted light yes
alert 2 offline light yes
for d in settings network sound applications; do win 2 $d-light light; done
fwin 2 files-light light
lwin 2 light
dock 2 light
# appkit N VARIANT: dump checklist-VARIANT of boot N shows Checklist's
# window in the session's appearance: the window's background (left of
# the table, at content point 5,150) dark or light, and the first row's
# check box drawn (not the background).
appkit() {
    f=$W/shot-$1-checklist-$2.ppm
    [ -s "$f" ] || { bad "boot $1: no screen dump checklist-$2"; return; }
    p=$(pixel "$f" 465 408)
    r=$(printf '%d' "0x$(echo "$p" | cut -c1-2)") g=$(printf '%d' "0x$(echo "$p" | cut -c3-4)") b=$(printf '%d' "0x$(echo "$p" | cut -c5-6)")
    if [ "$2" = dark ]; then [ $r -lt 90 ] && [ $g -lt 90 ] && [ $b -lt 90 ]; else [ $r -gt 170 ] && [ $g -gt 170 ] && [ $b -gt 170 ]; fi \
        && ok || bad "boot $1: Checklist's background $p at 465,408 is not $2"
    q=$(pixel "$f" 491 325)
    [ "$q" != "$p" ] && ok || bad "boot $1: no check box at 491,325 in checklist-$2"
}
appkit 1 dark
appkit 2 light
# The serial console showed the boot menu and the login prompt.
grep -q "quasaros login:" "$W/serial-1.txt" && ok || bad "no login prompt on the serial console"

echo "image tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
