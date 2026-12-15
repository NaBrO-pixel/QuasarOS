#!/bin/sh
# quasaros-settings tests: settings.sh SETTINGS WORKDIR.
#
# The programs Settings runs (nmcli, wpctl, wlr-randr, quasar,
# quasaros-theme, quasar-app-entries, dpkg-query, setsid) are replaced by
# stand-ins on PATH that print fixed text in their real formats and record
# their arguments. The window itself is tested in the image
# (image/tests/desktop-check.sh); these tests cover the command-line modes,
# which use the same code to read and change the system. Negative cases:
# usage errors, missing tools, failing tools, invalid display choices, an
# unwritable configuration directory.
set -u
S=$1
W=$2
pass=0
fail=0
case $S in /*) ;; *) S=$(pwd)/$S ;; esac
rm -rf "$W"
mkdir -p "$W/bin" "$W/home"
cd "$W" || exit 1
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

# stand PROGRAM BODY: a stand-in that records "PROGRAM ARGS" in calls,
# fails with status $FAIL_PROGRAM when that is set, and else runs BODY.
stand() {
    v=FAIL_$(echo "$1" | tr - _)
    {
        echo '#!/bin/sh'
        echo "echo \"$1 \$*\" >> \"$W/calls\""
        echo "[ -z \"\${$v:-}\" ] || exit \"\$$v\""
        echo "$2"
    } > "$W/bin/$1"
    chmod +x "$W/bin/$1"
}
stand nmcli 'case "$*" in
"-t networking") echo enabled ;;
"-t -f DEVICE,TYPE,STATE,CONNECTION device") printf "%s\n" "enp0s2:ethernet:connected:Wired connection 1" "lo:loopback:connected (externally):lo" "wlp1s0:wifi:unavailable:" ;;
"-t -f NAME,UUID,TYPE,DEVICE connection show") printf "%s\n" "Wired connection 1:3c1e0d3a-1b2c-4d5e-8f90-123456789abc:802-3-ethernet:enp0s2" "Home\\: 5G:0a1b2c3d-0000-4000-8000-000000000001:802-11-wireless:" "lo:6b0f6f6a-0000-4000-8000-000000000002:loopback:lo" ;;
"-t -f IP4.ADDRESS device show enp0s2") echo "IP4.ADDRESS[1]:10.0.2.15/24" ;;
"-t -f IP4.ADDRESS device show wlp1s0") : ;;
*) exit 0 ;;
esac'
stand wpctl 'case "$1" in
status) cat <<EOF
PipeWire '"'"'pipewire-0'"'"' [1.4.2, ada@quasaros, cookie:12345]
 └─ Clients:
        33. WirePlumber                         [1.4.2, ada@quasaros, pid:801]

Audio
 ├─ Devices:
 │      45. Built-in Audio                      [alsa]
 │
 ├─ Sinks:
 │  *   46. Built-in Audio Analog Stereo        [vol: 0.40]
 │      52. HDMI / DisplayPort 2 Output         [vol: 1.00 MUTED]
 │
 ├─ Sources:
 │  *   47. Built-in Audio Analog Stereo        [vol: 1.00]
 │
 └─ Streams:
EOF
;;
get-volume) echo "Volume: 0.40${MUTED:+ [MUTED]}" ;;
esac'
stand wlr-randr 'case "$1" in
--output)
    # CANCEL=N: the first N changes are cancelled, as the compositor does
    # when the outputs changed meanwhile; FAIL_APPLY=1: every change fails.
    if [ -n "${FAIL_APPLY:-}" ]; then echo "failed to apply configuration" >&2; exit 1; fi
    n=$(cat "'"$W"'/cancels" 2>/dev/null || echo 0)
    if [ "$n" -lt "${CANCEL:-0}" ]; then echo $((n + 1)) > "'"$W"'/cancels"; echo "configuration cancelled, please try again" >&2; exit 1; fi
    exit 0 ;;
esac
cat <<EOF
Virtual-1 "Red Hat, Inc. QEMU Monitor (Virtual-1)"
  Make: Red Hat, Inc.
  Enabled: yes
  Modes:
    1280x800 px, 74.994003 Hz (preferred, current)
    1024x768 px, 60.004002 Hz
    1024x768 px, 75.028999 Hz
    800x600 px, 60.316540 Hz
  Position: 0,0
  Scale: 1.500000
EOF'
stand quasar 'case "$1" in
list) printf "Hello\torg.example.hello\t1.0\tx86_64\t/Applications/Hello.app\t/Applications/Hello.app/Contents/MacOS/hello\n"
      printf "Phone\torg.example.phone\t2.1\tarm64\t/Applications/Phone.app\t/Applications/Phone.app/Contents/MacOS/phone\n" ;;
version) printf "quasar 0.1.0~dev\nNovaC 0.3.0\n" ;;
esac'
stand quasaros-theme 'echo ${THEME:-dark}'
stand quasar-app-entries ':'
stand dpkg-query 'case "$*" in *" quasaros-session") printf 0.1.0~dev ;; *) exit 1 ;; esac'
stand setsid ':'

# t ARGS...: Settings with HOME=$W/home and the stand-ins first on PATH.
t() {
    env -i PATH="$W/bin:$PATH" HOME="$W/home" ${XCONF:+XDG_CONFIG_HOME=$XCONF} ${MUTED:+MUTED=1} \
        ${FAIL_nmcli:+FAIL_nmcli=$FAIL_nmcli} ${FAIL_wpctl:+FAIL_wpctl=$FAIL_wpctl} \
        ${FAIL_wlr_randr:+FAIL_wlr_randr=$FAIL_wlr_randr} ${FAIL_quasar:+FAIL_quasar=$FAIL_quasar} \
        ${THEME:+THEME=$THEME} ${CANCEL:+CANCEL=$CANCEL} ${FAIL_APPLY:+FAIL_APPLY=$FAIL_APPLY} "$S" "$@"
}
# expect NAME STATUS STREAM PATTERN -- ARGS... (an empty PATTERN checks the status only)
expect() {
    name=$1 want=$2 stream=$3 pattern=$4
    shift 5
    : > calls
    t "$@" >out 2>err
    got=$?
    if [ "$got" -eq "$want" ] && { [ -z "$pattern" ] || grep -qF -- "$pattern" "$stream"; }; then ok; else
        bad "$name (status $got, want $want; want '$pattern' on std$stream)"
        sed 's/^/  out: /' out | head -8
        sed 's/^/  err: /' err | head -5
    fi
}
has() { # NAME FILE PATTERN
    if grep -qF -- "$3" "$2"; then ok; else bad "$1: no '$3' in $2"; sed 's/^/  /' "$2" | head -8; fi
}
hasnt() { # NAME FILE PATTERN
    if grep -qF -- "$3" "$2"; then bad "$1: '$3' in $2"; else ok; fi
}

# ---- usage --------------------------------------------------------------------------

expect "help" 0 out "usage: quasaros-settings [--page PAGE]" -- --help
expect "help lists pages" 0 out "Pages: appearance, display, network, sound, applications, about." -- -h
expect "unknown option" 2 err "unknown argument '--frobnicate'" -- --frobnicate
expect "unknown page" 2 err "unknown page 'wifi'" -- --print wifi
expect "unknown window page" 2 err "unknown page 'x'" -- --page x
expect "page without value" 2 err "--print needs a page" -- --print
expect "two modes" 2 err "exclude each other" -- --print about --apply-displays
expect "set-display short" 2 err "--set-display needs OUTPUT WIDTHxHEIGHT SCALE" -- --set-display Virtual-1 800x600

# ---- appearance ---------------------------------------------------------------------

expect "appearance" 0 out "appearance: dark" -- --print appearance
THEME=light expect "appearance light" 0 out "appearance: light" -- --print appearance
THEME=custom expect "appearance custom" 3 err "quasaros-theme did not report" -- --print appearance

# ---- network ------------------------------------------------------------------------

expect "networking" 0 out "networking: enabled" -- --print network
has "device" out "device: enp0s2"
has "device type" out "  type: Wired"
has "device state" out "  state: Connected"
has "device address" out "  address: 10.0.2.15/24"
has "unavailable device" out "  state: Unavailable"
has "connection with a colon" out "connection: Home: 5G"
has "active connection" out "  active on: enp0s2"
has "inactive connection" out "  active on: none"
hasnt "no loopback" out "device: lo"
has "nmcli asked for devices" calls "nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device"
FAIL_nmcli=8 expect "nmcli fails" 3 err "nmcli did not answer" -- --print network

# ---- sound --------------------------------------------------------------------------

expect "outputs" 0 out "output: Built-in Audio Analog Stereo (default)" -- --print sound
has "second output" out "output: HDMI / DisplayPort 2 Output"
hasnt "no sources" out "Sources"
has "volume" out "volume: 40%"
has "not muted" out "muted: no"
MUTED=1 expect "muted" 0 out "muted: yes" -- --print sound
FAIL_wpctl=1 expect "wpctl fails" 3 err "wpctl did not answer" -- --print sound

# ---- applications -------------------------------------------------------------------

expect "application" 0 out "application: Hello" -- --print applications
has "identifier" out "  identifier: org.example.hello"
has "version" out "  version: 1.0"
has "status" out "  status: arm64"
has "quasar list --tsv" calls "quasar list --tsv"
FAIL_quasar=3 expect "quasar fails" 3 err "'quasar list --tsv' failed (status 3)" -- --print applications

# ---- about --------------------------------------------------------------------------

expect "about" 0 out "desktop: 0.1.0~dev" -- --print about
has "quasar version" out "quasar: quasar 0.1.0~dev"
has "kernel" out "kernel: Linux"
if grep -q '^system: .' out && grep -q '^memory: [0-9.]* [MG]iB$' out && grep -q '^processor: ' out; then ok; else
    bad "about: system, memory and processor lines"; cat out; fi

# ---- display ------------------------------------------------------------------------

C=$W/home/.config/quasaros/displays
expect "display" 0 out "output: Virtual-1" -- --print display
has "description" out "  description: Red Hat, Inc. QEMU Monitor (Virtual-1)"
has "current mode" out "  mode: 1280x800 (current)"
[ "$(grep -c '^  mode: 1024x768$' out)" -eq 1 ] && ok || bad "a size listed once per refresh rate is shown once"
has "scale" out "  scale: 1.5"
hasnt "nothing saved" out "saved:"
FAIL_wlr_randr=1 expect "wlr-randr fails" 3 err "wlr-randr failed (status 1)" -- --print display

expect "nothing to apply" 0 out "" -- --apply-displays
hasnt "no wlr-randr without choices" calls "wlr-randr"

expect "set display" 0 out "" -- --set-display Virtual-1 1024x768 1.25
has "set display applies" calls "wlr-randr --output Virtual-1 --mode 1024x768 --scale 1.25"
has "set display saves" "$C" "Virtual-1 1024x768 1.25"
[ ! -e "$C.tmp" ] && ok || bad "no temporary file left"
expect "saved choice shown" 0 out "  saved: 1024x768 1.25" -- --print display
expect "set display again" 0 out "" -- --set-display Virtual-1 800x600 2
[ "$(grep -c '^Virtual-1 ' "$C")" -eq 1 ] && ok || bad "a choice replaces the earlier one"
has "replaced" "$C" "Virtual-1 800x600 2"

expect "bad scale" 2 err "not a valid choice" -- --set-display Virtual-1 800x600 3
expect "bad mode" 2 err "not a valid choice" -- --set-display Virtual-1 800by600 1
expect "bad output name" 2 err "not a valid choice" -- --set-display "Virtual 1" 800x600 1
expect "mode not offered" 1 err "no output Virtual-1 with mode 640x480" -- --set-display Virtual-1 640x480 1
expect "no such output" 1 err "no output HDMI-A-1" -- --set-display HDMI-A-1 800x600 1
hasnt "nothing applied for a missing output" calls "--output HDMI-A-1"

# Applying the saved choices: one valid, one for a display that is not
# connected, one with a mode it does not have, one invalid line.
printf '# comment\nVirtual-1 800x600 2\nHDMI-A-1 1920x1080 1\nnot a choice\n' > "$C"
expect "apply" 0 err "HDMI-A-1 is not connected; its choice is kept" -- --apply-displays
has "apply runs wlr-randr" calls "wlr-randr --output Virtual-1 --mode 800x600 --scale 2"
has "invalid line reported" err "1 invalid line(s)"
printf 'Virtual-1 640x480 1\n' > "$C"
expect "apply missing mode" 1 err "Virtual-1 has no mode 640x480; skipped" -- --apply-displays
hasnt "missing mode not applied" calls "--mode 640x480"
printf 'Virtual-1 800x600 1\n' > "$C"
FAIL_wlr_randr=1 expect "apply without wlr-randr" 3 err "wlr-randr failed" -- --apply-displays

# A cancelled change is tried again (twice at most); a failed one is
# reported with wlr-randr's message and not saved.
rm -f cancels
CANCEL=2 expect "cancelled twice, then applied" 0 out "" -- --set-display Virtual-1 1024x768 1
[ "$(grep -c -- '--output Virtual-1 --mode 1024x768' calls)" -eq 3 ] && ok || bad "three attempts"
rm -f cancels
CANCEL=5 expect "cancelled three times" 1 err "configuration cancelled, please try again" -- --set-display Virtual-1 800x600 1
[ "$(grep -c -- '--output Virtual-1 --mode 800x600' calls)" -eq 3 ] && ok || bad "no more than three attempts"
hasnt "a cancelled choice is not saved" "$C" "Virtual-1 800x600 1"
FAIL_APPLY=1 expect "failed change" 1 err "failed to apply configuration" -- --set-display Virtual-1 800x600 1
[ "$(grep -c -- '--output Virtual-1' calls)" -eq 1 ] && ok || bad "a failure is not retried"
printf 'Virtual-1 1024x768 1\n' > "$C"
FAIL_APPLY=1 expect "apply-displays reports the message" 1 err "(status 1): failed to apply configuration" -- --apply-displays

# XDG_CONFIG_HOME is used when it is absolute.
XCONF=$W/xconf expect "XDG_CONFIG_HOME" 0 out "" -- --set-display Virtual-1 1280x800 1
has "saved under XDG_CONFIG_HOME" "$W/xconf/quasaros/displays" "Virtual-1 1280x800 1"

# A file where the configuration directory belongs: applied, not saved.
XCONF=$W/blocked
touch "$W/blocked"
XCONF=$XCONF expect "unwritable configuration" 4 err "could not be saved" -- --set-display Virtual-1 1280x800 1

# ---- the window needs a display --------------------------------------------------------

env -i PATH="$W/bin:$PATH" HOME="$W/home" "$S" >out 2>err
st=$?
[ "$st" -ne 0 ] && ok || bad "the window without a display fails (status $st)"

echo "settings tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
