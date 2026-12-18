#!/bin/sh
# Static checks of the QuasarOS session (desktop/session/): session.sh
# DESKTOP_DIR GENERATED_DIR. Running it is checked in the system image
# (docs/IMAGE.md).
#
#   - both palettes define the same names, each colour is #rrggbb, and the
#     text colours have enough contrast (WCAG 2 ratio: 4.5 for text, 3 for
#     muted text and the accent);
#   - both variants have the same files, with no unfilled @NAME@;
#   - the XML, JSONC and TOML files parse (with python3; reported as not
#     checked without it);
#   - the shell scripts parse (sh -n), and the session entry passes
#     desktop-file-validate when it is installed.
# Negative checks feed each checker a broken file, so a checker that
# accepts everything is caught.
set -u
H=$1
G=$2
S=$H/session
pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

# ---- palettes ----------------------------------------------------------------------------

names() { sed -n 's/^\([A-Z_]*\)=.*/\1/p' "$1" | sort; }
if [ "$(names "$S/palette/dark.env")" = "$(names "$S/palette/light.env")" ]; then ok; else bad "the palettes define different names"; fi
for v in dark light; do
    p=$S/palette/$v.env
    n=$(grep -c '^[A-Z_]*=#' "$p")
    m=$(grep -Ec '^[A-Z_]*=#[0-9a-f]{6}$' "$p")
    [ "$n" -eq "$m" ] && [ "$n" -ge 10 ] && ok || bad "$v: colours must be #rrggbb ($m of $n)"
done

# contrast P FG BG MIN: WCAG 2 contrast ratio of two palette colours.
contrast() {
    f=$(sed -n "s/^$2=#//p" "$1")
    b=$(sed -n "s/^$3=#//p" "$1")
    echo "$f $b" | awk -v min="$4" '
        function lin(c) { c = c / 255; return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        function lum(h,  r, g, b) {
            r = index("0123456789abcdef", substr(h,1,1)) * 16 + index("0123456789abcdef", substr(h,2,1)) - 17
            g = index("0123456789abcdef", substr(h,3,1)) * 16 + index("0123456789abcdef", substr(h,4,1)) - 17
            b = index("0123456789abcdef", substr(h,5,1)) * 16 + index("0123456789abcdef", substr(h,6,1)) - 17
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        }
        { a = lum($1); b = lum($2); if (a < b) { t = a; a = b; b = t }
          r = (a + 0.05) / (b + 0.05); printf "%.2f\n", r; exit (r >= min ? 0 : 1) }'
}
for v in dark light; do
    p=$S/palette/$v.env
    for c in "TEXT SURFACE 4.5" "TEXT SURFACE_ALT 4.5" "TEXT BG 4.5" "ACCENT_TEXT ACCENT 4.5" "MUTED SURFACE 3" "ACCENT SURFACE 3" "JET SURFACE 3" "URGENT SURFACE 4.5"; do
        set -- $c
        r=$(contrast "$p" "$1" "$2" "$3") && ok || bad "$v: contrast of $1 on $2 is $r (need $3)"
    done
done
# The contrast check itself: black on near-black must fail.
printf 'A=#000000\nB=#111111\n' > "$W/p.env"
contrast "$W/p.env" A B 4.5 >/dev/null && bad "contrast check accepts 1.1:1" || ok

# ---- generated variants ------------------------------------------------------------------

[ -f "$G/stamp" ] || { echo "FAIL: $G is not a generated session directory"; exit 1; }
(cd "$G/xdg/dark" && find . -type f | sort) > "$W/dark.list"
(cd "$G/xdg/light" && find . -type f | sort) > "$W/light.list"
cmp -s "$W/dark.list" "$W/light.list" && ok || bad "the variants have different files"
[ "$(wc -l < "$W/dark.list")" -eq 9 ] && ok || bad "9 files per variant"
# @DEFAULT_AUDIO_SINK@ is wpctl's name for the default output, kept as is.
grep -rn '@[A-Z_]*@' "$G" | grep -v '@DEFAULT_AUDIO_SINK@' >/dev/null && bad "unfilled template variables" || ok
grep -q 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle' "$G/xdg/dark/labwc/rc.xml" && ok || bad "the mute key keeps wpctl's @DEFAULT_AUDIO_SINK@"
for v in dark light; do
    bgc=$(sed -n 's/^BG=//p' "$S/palette/$v.env")
    grep -q 'key="W-n"><action name="Execute" command="quasaros-settings --page network"' "$G/xdg/$v/labwc/rc.xml" &&
        grep -q 'key="W-a"><action name="Execute" command="quasaros-settings --page sound"' "$G/xdg/$v/labwc/rc.xml" &&
        grep -q 'key="W-i"><action name="Execute" command="quasaros-settings"' "$G/xdg/$v/labwc/rc.xml" &&
        grep -q '"on-click": "quasaros-settings --page network"' "$G/xdg/$v/waybar/config.jsonc" &&
        grep -q '"on-click-right": "quasaros-settings --page sound"' "$G/xdg/$v/waybar/config.jsonc" &&
        grep -q 'label="Settings"><action name="Execute" command="quasaros-settings"' "$G/xdg/$v/labwc/menu.xml" &&
        grep -q 'command="quasaros-settings --page sound"' "$G/xdg/$v/labwc/menu.xml" && ok || bad "$v: settings, network and sound actions"
    # nmtui and pulsemixer are reached through Settings' Advanced buttons only.
    grep -q 'nmtui\|pulsemixer' "$G/xdg/$v/labwc/rc.xml" "$G/xdg/$v/labwc/menu.xml" "$G/xdg/$v/waybar/config.jsonc" &&
        bad "$v: a terminal tool is still bound directly" || ok
    grep -q 'key="W-e"><action name="Execute" command="quasaros-files"' "$G/xdg/$v/labwc/rc.xml" &&
        grep -q 'label="Files"><action name="Execute" command="quasaros-files"' "$G/xdg/$v/labwc/menu.xml" &&
        ok || bad "$v: Super+E and the menu open Files"
    # QuasarOS Launcher replaced fuzzel (D6): Super+Space, the panel's
    # button and the menu's Applications start it, and nothing names fuzzel.
    grep -q 'key="W-space"><action name="Execute" command="quasaros-launcher"' "$G/xdg/$v/labwc/rc.xml" &&
        grep -q 'label="Applications"><action name="Execute" command="quasaros-launcher"' "$G/xdg/$v/labwc/menu.xml" &&
        grep -q '"on-click": "quasaros-launcher"' "$G/xdg/$v/waybar/config.jsonc" &&
        ok || bad "$v: Super+Space, the panel and the menu open the launcher"
    grep -rq fuzzel "$G/xdg/$v" && bad "$v: fuzzel is still named" || ok
    grep -A2 'list.qs-launcher, list.qs-launcher row' "$G/xdg/$v/quasaros/settings.css" | grep -q "background-color: $bgc;" &&
        ok || bad "$v: the launcher list has the palette's background"
    # Folders open in Files: GLib reads <desktop>-mimeapps.list in XDG_CONFIG_DIRS.
    grep -qx 'inode/directory=quasaros-files.desktop' "$G/xdg/$v/quasaros-mimeapps.list" &&
        grep -qx '\[Default Applications\]' "$G/xdg/$v/quasaros-mimeapps.list" && ok || bad "$v: folders open in Files"
    # The Settings style sheet, which Files shares, uses the palette's colours.
    grep -q "background-color: $bgc;" "$G/xdg/$v/quasaros/settings.css" && ok || bad "$v: settings.css has the palette's background"
    grep -A2 'list.qs-files, list.qs-files row' "$G/xdg/$v/quasaros/settings.css" | grep -q "background-color: $bgc;" &&
        ok || bad "$v: the Files list has the palette's background"
done
[ -f "$G/themes/QuasarOS-Dark/labwc/themerc" ] && [ -f "$G/themes/QuasarOS-Light/labwc/themerc" ] && ok || bad "window themes"
grep -qx '    <name>QuasarOS-Light</name>' "$G/xdg/light/labwc/rc.xml" && ok || bad "light rc.xml names the light theme"
cmp -s "$G/xdg/dark/waybar/style.css" "$G/xdg/light/waybar/style.css" && bad "the variants' styles are equal" || ok

if command -v python3 >/dev/null 2>&1; then
    xmlok() { python3 -c 'import sys, xml.etree.ElementTree as E; E.parse(sys.argv[1])' "$1" 2>/dev/null; }
    jsoncok() { python3 -c '
import json, re, sys
t = open(sys.argv[1], encoding="utf-8").read()
json.loads(re.sub(r"^\s*//.*$", "", t, flags=re.M))' "$1" 2>/dev/null; }
    tomlok() { python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$1" 2>/dev/null; }
    for v in dark light; do
        for f in labwc/rc.xml labwc/menu.xml quasaros/wallpaper.svg; do
            xmlok "$G/xdg/$v/$f" && ok || bad "$v/$f is not well-formed XML"
        done
        jsoncok "$G/xdg/$v/waybar/config.jsonc" && ok || bad "$v/waybar/config.jsonc does not parse"
    done
    xmlok "$S/branding/quasaros-logo.svg" && ok || bad "the logo is not well-formed XML"
    xmlok "$H/settings/data/quasaros-settings.svg" && ok || bad "the Settings icon is not well-formed XML"
    for f in quasaros-files folder file application; do
        xmlok "$H/files/data/$f.svg" && ok || bad "the Files icon $f.svg is not well-formed XML"
    done
    sed 's|@[A-Z]*@|/x|g' "$S/greetd/greetd.toml.in" > "$W/greetd.toml"
    tomlok "$W/greetd.toml" && ok || bad "greetd.toml does not parse"
    grep -q '^command = .*--cmd /x/quasaros-session' "$W/greetd.toml" && ok || bad "the greeter starts quasaros-session"
    # The checkers reject broken input.
    printf '<a><b></a>' > "$W/bad.xml"; xmlok "$W/bad.xml" && bad "XML check accepts broken XML" || ok
    printf '{"a": 1,}' > "$W/bad.jsonc"; jsoncok "$W/bad.jsonc" && bad "JSONC check accepts broken JSON" || ok
    printf 'a = "b\n' > "$W/bad.toml"; tomlok "$W/bad.toml" && bad "TOML check accepts broken TOML" || ok
else
    echo "note: python3 is not installed; XML, JSONC and TOML not checked"
fi

# ---- scripts and the session entry --------------------------------------------------------

for f in bin/quasaros-session.in bin/session-start.in bin/component.in; do
    sed 's|@[A-Z]*@|/x|g' "$S/$f" > "$W/s"
    sh -n "$W/s" && ok || bad "$f does not parse"
done
printf 'if then\n' > "$W/bad.sh"; sh -n "$W/bad.sh" 2>/dev/null && bad "sh -n accepts broken shell" || ok
sed 's|@BINDIR@|/usr/bin|g' "$S/quasaros.desktop.in" > "$W/quasaros.desktop"
if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$W/quasaros.desktop" > "$W/v" 2>&1 && [ ! -s "$W/v" ] && ok || { bad "quasaros.desktop"; cat "$W/v"; }
    desktop-file-validate "$H/settings/data/quasaros-settings.desktop" > "$W/v" 2>&1 && [ ! -s "$W/v" ] && ok ||
        { bad "quasaros-settings.desktop"; cat "$W/v"; }
    desktop-file-validate "$H/files/data/quasaros-files.desktop" > "$W/v" 2>&1 && [ ! -s "$W/v" ] && ok ||
        { bad "quasaros-files.desktop"; cat "$W/v"; }
else
    echo "note: desktop-file-validate is not installed; the session entry was not validated"
fi
# The entries name the app IDs the programs' windows have (their
# GApplication IDs), so that the dock matches windows to them (DD-11).
for p in files:Files settings:Settings; do
    d=${p%%:*} n=${p#*:}
    grep -qx "StartupWMClass=org.quasaros.$n" "$H/$d/data/quasaros-$d.desktop" &&
        grep -q "return \"org.quasaros.$n\";" "$H/$d/ui.nc" && ok || bad "quasaros-$d.desktop: StartupWMClass is the window's app ID"
done
# The dock (D7) replaces the panel's task list: one place for windows.
for v in dark light; do
    grep -q 'taskbar' "$G/xdg/$v/waybar/config.jsonc" "$G/xdg/$v/waybar/style.css" &&
        bad "$v: the panel still has a task list" || ok
done
# The system's pinned list: IDs only, each an entry QuasarOS installs or
# foot's.
P=$H/dock/data/dock
n=0
while IFS= read -r l; do
    case $l in ''|'#'*) continue ;; esac
    n=$((n + 1))
    case $l in
        foot.desktop) ok ;;
        quasaros-*.desktop) f=${l#quasaros-}; f=${f%.desktop}
            [ -f "$H/$f/data/$l" ] && ok || bad "the pinned $l is not an entry QuasarOS installs" ;;
        *) bad "the pinned list has an unexpected line: $l" ;;
    esac
done < "$P"
[ "$n" -eq 3 ] && ok || bad "the system's pinned list has $n applications, want 3"
# The component wrapper refuses an unknown component.
sh "$S/bin/component.in" bogus /x >/dev/null 2>&1; [ $? -eq 2 ] && ok || bad "component refuses an unknown name"
sh "$S/bin/component.in" >/dev/null 2>&1; [ $? -eq 2 ] && ok || bad "component needs two arguments"

echo "session checks: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
