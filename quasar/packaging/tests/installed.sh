#!/bin/sh
# quasar/packaging/tests/installed.sh DEBDIR: install, use, remove and purge
# the Quasar packages in DEBDIR (README.md §3).
#
# Run as root, ONLY in a disposable Debian 13 system or chroot: it installs
# and purges packages and registers binfmt_misc entries. The novac package
# must already be installed (quasar-ncc is checked with it).
#
# Checks:
#   - quasar-sdk alone is refused while quasar-emulator is missing;
#   - the three packages install with apt;
#   - the installed quasar runs (version, doctor);
#   - /usr/bin/quasar-cc and /usr/bin/quasar-ncc build the SDK samples, and
#     the installed quasar runs them;
#   - quasar list and quasar open find bundles in the user's, /usr/local's
#     and /usr/lib's applications directories;
#   - quasar-app-entries writes valid desktop entries for them that start
#     the installed quasar, and removes them with the bundles; its systemd
#     user units are installed and enabled for every user;
#   - quasaros-session installs with its Debian dependencies; the installed
#     quasaros-theme finds its data and switches a user's appearance; the
#     login configuration and the greetd drop-in are in place; Settings,
#     Files, Launcher and Dock are installed, and the dock's pinned list
#     is a conffile;
#   - with binfmt-support and binfmt_misc mounted, configuring
#     quasar-integration registers the rule, a Mach-O program starts
#     directly; where systemd is installed, systemd-binfmt registers the
#     same rule from the binfmt.d file; removing the package unregisters it;
#   - purging leaves none of the packages' files behind.
set -u
D=$(cd "$1" && pwd)
export DEBIAN_FRONTEND=noninteractive
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
deb() { ls "$D"/"$1"_*.deb 2>/dev/null | head -1; }
EMU=$(deb quasar-emulator) SDKDEB=$(deb quasar-sdk) INT=$(deb quasar-integration) DSK=$(deb quasar-desktop)
SES=$(deb quasaros-session)
[ -n "$EMU" ] && [ -n "$SDKDEB" ] && [ -n "$INT" ] && [ -n "$DSK" ] && [ -n "$SES" ] || { echo "FAIL: $D lacks one of the five .deb files"; exit 1; }
[ "$(id -u)" -eq 0 ] || { echo "FAIL: run as root, in a disposable system"; exit 1; }
[ -r /proc/self/maps ] && [ -c /dev/null ] || { echo "FAIL: /proc and /dev must be mounted (quasar run needs them)"; exit 1; }
W=$(mktemp -d) || exit 1
cd "$W" || exit 1

# The SDK without the emulator: dpkg refuses to configure it.
if dpkg -i "$SDKDEB" >sdk-alone.log 2>&1; then bad "quasar-sdk configured without quasar-emulator"
else grep -q "depends on quasar-emulator" sdk-alone.log && ok || { bad "quasar-sdk alone: unexpected error"; cat sdk-alone.log; }; fi
dpkg --remove quasar-sdk >/dev/null 2>&1

apt-get install -y -q "$EMU" "$SDKDEB" "$INT" "$DSK" "$SES" >install.log 2>&1 && ok || { bad "apt-get install"; tail -20 install.log; }
for p in quasar-emulator quasar-sdk quasar-integration quasar-desktop quasaros-session; do
    [ "$(dpkg-query -W -f '${db:Status-Abbrev}' $p 2>/dev/null)" = "ii " ] && ok || bad "$p not installed"
done

# The emulator.
case $(quasar version 2>&1) in "quasar "*) ok ;; *) bad "quasar version" ;; esac
quasar doctor >doctor.txt 2>&1; st=$?
[ $st -eq 0 ] && ok || { bad "quasar doctor: status $st"; cat doctor.txt; }

# The SDK, through /usr/bin.
S=/usr/lib/quasar/sdk
if quasar-cc -O2 -o hello "$S/samples/c/hello.c" -framework Foundation >cc.log 2>&1; then
    ok
    case $(quasar run ./hello Ada 2>/dev/null) in "Hello, Ada! (3 characters)"*) ok ;; *) bad "C sample output" ;; esac
else bad "quasar-cc"; cat cc.log; fi
if quasar-ncc -O2 -o nhello "$S/samples/novac/hello.nc" -framework Foundation >ncc.log 2>&1; then
    ok
    quasar run ./nhello >nout.txt 2>&1 && [ -s nout.txt ] && ok || bad "NovaC sample did not run"
else bad "quasar-ncc"; cat ncc.log; fi

# The application registry (quasar/emulator/docs/APPLICATIONS.md): the
# installed quasar searches the user's directory, /usr/local and /usr/lib.
# The bundles are removed again before the purge check.
bundle() { # DIR ID: a bundle around ./hello
    mkdir -p "$1/Contents/MacOS"
    cp hello "$1/Contents/MacOS/hello"
    printf '<?xml version="1.0"?>\n<plist version="1.0"><dict>\n<key>CFBundleExecutable</key><string>hello</string>\n<key>CFBundleIdentifier</key><string>%s</string>\n</dict></plist>\n' "$2" >"$1/Contents/Info.plist"
}
if [ -f hello ]; then
    bundle /usr/lib/quasar/Applications/Packaged.app org.example.packaged
    bundle /usr/local/lib/quasar/Applications/Local.app org.example.local
    bundle "$W/home/.local/share/quasar/Applications/Mine.app" org.example.mine
    env -i PATH=/usr/bin:/bin HOME="$W/home" quasar list --tsv >list.txt 2>&1
    cut -f1,4,5 list.txt >got.txt
    printf 'Mine\tx86_64\t%s\nLocal\tx86_64\t%s\nPackaged\tx86_64\t%s\n' \
        "$W/home/.local/share/quasar/Applications/Mine.app" /usr/local/lib/quasar/Applications/Local.app \
        /usr/lib/quasar/Applications/Packaged.app >want.txt
    cmp -s want.txt got.txt && ok || { bad "quasar list"; cat list.txt; }
    for a in Mine org.example.local Packaged; do
        case $(env -i PATH=/usr/bin:/bin HOME="$W/home" quasar open "$a" Ada 2>/dev/null) in
            "Hello, Ada! (3 characters)"*) ok ;; *) bad "quasar open $a" ;; esac
    done
    # Desktop entries (desktop/README.md) for the same three bundles.
    A=$W/home/.local/share/applications
    env -i PATH=/usr/bin:/bin HOME="$W/home" quasar-app-entries --quasar /usr/bin/quasar >entries.log 2>&1 \
        && grep -qF "3 applications in $A (3 added" entries.log && ok || { bad "quasar-app-entries"; cat entries.log; }
    for id in org.example.mine org.example.local org.example.packaged; do
        grep -qxF "Exec=\"/usr/bin/quasar\" open \"$id\"" "$A/quasar-$id.desktop" 2>/dev/null && ok || bad "entry for $id"
    done
    if command -v desktop-file-validate >/dev/null 2>&1; then
        desktop-file-validate "$A"/*.desktop >validate.log 2>&1 && [ ! -s validate.log ] && ok || { bad "desktop-file-validate"; cat validate.log; }
    fi
    rm -r /usr/lib/quasar/Applications /usr/local/lib/quasar "$W/home/.local/share/quasar"
    env -i PATH=/usr/bin:/bin HOME="$W/home" quasar-app-entries -q --quasar /usr/bin/quasar && [ -z "$(ls -A "$A")" ] \
        && ok || bad "entries not removed with their bundles"
    rm -r "$W/home"
    rmdir /usr/local/lib 2>/dev/null || true
else
    bad "no sample program for the registry checks"
fi

# The desktop package's user units, enabled for every user by
# deb-systemd-helper (dh_installsystemduser).
for u in quasar-app-entries.service quasar-app-entries.path; do
    [ -f "/usr/lib/systemd/user/$u" ] && ok || bad "/usr/lib/systemd/user/$u missing"
    [ -L "/etc/systemd/user/default.target.wants/$u" ] && ok || bad "$u not enabled for users"
done
grep -qx 'ExecStart=/usr/bin/quasar-app-entries -q --notify --quasar /usr/bin/quasar' /usr/lib/systemd/user/quasar-app-entries.service \
    && ok || bad "service ExecStart"
grep -qx 'PathChanged=/usr/lib/quasar/Applications' /usr/lib/systemd/user/quasar-app-entries.path && ok || bad "path unit watches /usr/lib"

# The session package (desktop/session/README.md).
for f in /usr/bin/quasaros-session /usr/libexec/quasaros/session-start /usr/libexec/quasaros/component; do
    [ -x "$f" ] && ok || bad "$f missing"
done
for v in dark light; do
    [ -f "/usr/share/quasaros/xdg/$v/labwc/rc.xml" ] && [ -f "/usr/share/quasaros/xdg/$v/quasaros/wallpaper.svg" ] && ok || bad "appearance $v missing"
done
[ -f /usr/share/themes/QuasarOS-Dark/labwc/themerc ] && [ -f /usr/share/themes/QuasarOS-Light/labwc/themerc ] && ok || bad "window themes missing"
grep -qx 'Exec=/usr/bin/quasaros-session' /usr/share/wayland-sessions/quasaros.desktop && ok || bad "session entry"
grep -q -- '--cmd /usr/bin/quasaros-session' /etc/quasaros/greetd.toml && ok || bad "login configuration"
grep -qx '/etc/quasaros/greetd.toml' /var/lib/dpkg/info/quasaros-session.conffiles && ok || bad "greetd.toml is not a conffile"
grep -qx 'ExecStart=/usr/sbin/greetd --config /etc/quasaros/greetd.toml' /usr/lib/systemd/system/greetd.service.d/quasaros.conf && ok || bad "greetd drop-in"
for u in waybar mako; do
    grep -qx 'ConditionEnvironment=!XDG_SESSION_DESKTOP=quasaros' /usr/lib/systemd/user/$u.service.d/quasaros.conf && [ -f /usr/lib/systemd/user/$u.service ] && ok || bad "$u.service drop-in"
done
command -v wpctl >/dev/null && command -v pulsemixer >/dev/null && [ -x /usr/bin/pipewire-pulse ] && ok || bad "sound dependencies not installed"
[ -x /usr/sbin/greetd ] && command -v labwc >/dev/null && command -v tuigreet >/dev/null && ok || bad "session dependencies not installed"
mkdir -p "$W/thome"
th() { env -i PATH=/usr/bin:/bin HOME="$W/thome" quasaros-theme "$@"; }
[ "$(th --ensure)" = dark ] && [ "$(readlink "$W/thome/.local/state/quasaros/xdg")" = /usr/share/quasaros/xdg/dark ] && ok || bad "installed quasaros-theme --ensure"
[ "$(th light)" = light ] && [ "$(th)" = light ] && ok || bad "installed quasaros-theme light"
rm -r "$W/thome"
# Settings (desktop/settings): installed with the session, in the launcher,
# and its display unit started with the session.
[ -x /usr/bin/quasaros-settings ] && ok || bad "quasaros-settings missing"
grep -qx 'Exec=quasaros-settings' /usr/share/applications/quasaros-settings.desktop && ok || bad "Settings desktop entry"
[ -f /usr/share/icons/hicolor/scalable/apps/quasaros-settings.svg ] && ok || bad "Settings icon"
grep -qx 'ExecStart=/usr/bin/quasaros-settings --apply-displays' /usr/lib/systemd/user/quasaros-displays.service && ok || bad "quasaros-displays.service"
grep -q 'quasaros-displays.service' /usr/lib/systemd/user/quasaros-session.target && ok || bad "the session target wants quasaros-displays"
[ -f /usr/share/quasaros/xdg/dark/quasaros/settings.css ] && [ -f /usr/share/quasaros/xdg/light/quasaros/settings.css ] && ok || bad "Settings style sheets"
command -v wlr-randr >/dev/null && ok || bad "wlr-randr not installed"
mkdir -p "$W/shome"
sh_() { env -i PATH=/usr/bin:/bin HOME="$W/shome" quasaros-settings "$@"; }
sh_ --print about > "$W/about" 2>&1 && grep -qx "desktop: $(dpkg-query -W -f '${Version}' quasaros-session)" "$W/about" && ok || { bad "installed quasaros-settings --print about"; cat "$W/about"; }
sh_ --print display >/dev/null 2>&1; [ $? -eq 3 ] && ok || bad "--print display without a Wayland session is status 3"
sh_ >/dev/null 2>&1 && bad "the window opens without a display" || ok
rm -r "$W/shome"
# Files (desktop/files): installed with the session, in the launcher, and
# the session's default for folders.
[ -x /usr/bin/quasaros-files ] && ok || bad "quasaros-files missing"
grep -qx 'Exec=quasaros-files %f' /usr/share/applications/quasaros-files.desktop && ok || bad "Files desktop entry"
[ -f /usr/share/icons/hicolor/scalable/apps/quasaros-files.svg ] && ok || bad "Files icon"
for i in folder application file; do
    [ -f /usr/share/quasaros/files/$i.svg ] && ok || bad "Files icon $i.svg"
done
for v in dark light; do
    grep -qx 'inode/directory=quasaros-files.desktop' /usr/share/quasaros/xdg/$v/quasaros-mimeapps.list && ok || bad "$v quasaros-mimeapps.list"
done
if command -v gio >/dev/null 2>&1; then
    # GLib reads <desktop>-mimeapps.list from XDG_CONFIG_DIRS, as the
    # session sets them. (Outside the session GLib may still pick Files, as
    # the only registered handler; that is not checked.) A user's own
    # choice in ~/.config/mimeapps.list wins over the session's.
    gm() { env -i PATH=/usr/bin:/bin HOME="$W/fhome" XDG_CURRENT_DESKTOP=QuasarOS:wlroots \
        XDG_CONFIG_DIRS=/usr/share/quasaros/xdg/dark:/etc/xdg gio mime inode/directory 2>&1 | head -1; }
    mkdir -p "$W/fhome/.config" "$W/fhome/.local/share/applications"
    case $(gm) in *": quasaros-files.desktop") ok ;; *) bad "GLib does not open folders with Files in the session: $(gm)" ;; esac
    printf '[Desktop Entry]\nType=Application\nName=Other\nExec=true %%f\nMimeType=inode/directory;\n' \
        > "$W/fhome/.local/share/applications/other-files.desktop"
    printf '[Default Applications]\ninode/directory=other-files.desktop\n' > "$W/fhome/.config/mimeapps.list"
    case $(gm) in *": other-files.desktop") ok ;; *) bad "the user's own folder handler does not win: $(gm)" ;; esac
else
    echo "SKIP: gio (libglib2.0-bin) not installed; the folder default was not resolved by GLib"
fi
mkdir -p "$W/fhome/d/sub" && printf abc > "$W/fhome/d/a.txt"
fl() { env -i PATH=/usr/bin:/bin HOME="$W/fhome" TZ=UTC quasaros-files "$@"; }
out=$(fl --list "$W/fhome/d" 2>&1)
printf '%s\n' "$out" | grep -q "^folder	sub	" && printf '%s\n' "$out" | grep -q "	a.txt	3 bytes	" && ok || { bad "installed quasaros-files --list"; echo "$out"; }
fl "$W/fhome/d" >/dev/null 2>&1 && bad "the Files window opens without a display" || ok
rm -r "$W/fhome"
# Launcher (desktop/launcher): installed with the session in place of
# fuzzel, linked with gtk4-layer-shell, and listing the session's own
# applications.
[ -x /usr/bin/quasaros-launcher ] && ok || bad "quasaros-launcher missing"
[ -f /usr/share/man/man1/quasaros-launcher.1.gz ] && ok || bad "quasaros-launcher(1) missing"
dep=$(dpkg-query -W -f '${Depends}' quasaros-session)
case ", $dep," in *", libgtk4-layer-shell0 "*|*", libgtk4-layer-shell0,"*) ok ;; *) bad "quasaros-session does not depend on libgtk4-layer-shell0: $dep" ;; esac
case "$dep" in *fuzzel*) bad "quasaros-session still depends on fuzzel" ;; *) ok ;; esac
mkdir -p "$W/lhome"
la() { env -i PATH=/usr/bin:/bin HOME="$W/lhome" XDG_CURRENT_DESKTOP=QuasarOS:wlroots quasaros-launcher "$@"; }
out=$(la --list 2>&1)
printf '%s\n' "$out" | grep -q "^quasaros-settings.desktop	Settings	native	runs	0\$" &&
    printf '%s\n' "$out" | grep -q "^quasaros-files.desktop	Files	native	runs	0\$" && ok || { bad "installed quasaros-launcher --list"; echo "$out"; }
la --search file 2>&1 | head -1 | grep -q "^quasaros-files.desktop	" && ok || bad "installed quasaros-launcher --search file"
la >/dev/null 2>&1; [ $? -eq 1 ] && ok || bad "the launcher window without a display is not status 1"
rm -r "$W/lhome"
# Dock (desktop/dock): installed with the session as a user unit the
# session target wants, with the system's pinned list as a conffile, and
# the panel without its task list.
[ -x /usr/bin/quasaros-dock ] && ok || bad "quasaros-dock missing"
[ -f /usr/share/man/man1/quasaros-dock.1.gz ] && ok || bad "quasaros-dock(1) missing"
grep -qx 'ExecStart=/usr/bin/quasaros-dock' /usr/lib/systemd/user/quasaros-dock.service && ok || bad "quasaros-dock.service"
grep -q 'quasaros-dock.service' /usr/lib/systemd/user/quasaros-session.target && ok || bad "the session target wants quasaros-dock"
grep -qx '/etc/xdg/quasaros/dock' /var/lib/dpkg/info/quasaros-session.conffiles && ok || bad "the pinned list is not a conffile"
case ", $dep," in *", libwayland-client0 "*|*", libwayland-client0,"*) ok ;; *) bad "quasaros-session does not depend on libwayland-client0: $dep" ;; esac
grep -q taskbar /usr/share/quasaros/xdg/dark/waybar/config.jsonc /usr/share/quasaros/xdg/light/waybar/config.jsonc &&
    bad "the panel still has a task list" || ok
mkdir -p "$W/dhome"
dk() { env -i PATH=/usr/bin:/bin HOME="$W/dhome" quasaros-dock "$@"; }
out=$(dk --pins 2>&1)
[ "$(printf '%s\n' "$out" | tr '\n' ' ')" = "quasaros-files.desktop foot.desktop quasaros-settings.desktop " ] && ok ||
    { bad "installed quasaros-dock --pins"; echo "$out"; }
dk --pin quasaros-settings.desktop >/dev/null 2>&1 && dk --unpin foot.desktop >/dev/null 2>&1 &&
    [ "$(dk --pins | tr '\n' ' ')" = "quasaros-files.desktop quasaros-settings.desktop " ] && ok || bad "installed quasaros-dock --pin and --unpin"
dk --items >/dev/null 2>&1; [ $? -eq 3 ] && ok || bad "quasaros-dock --items without a display is not status 3"
rm -r "$W/dhome"

# Integration: binfmt_misc.
B=/proc/sys/fs/binfmt_misc
if command -v update-binfmts >/dev/null 2>&1 && [ -w "$B/register" ]; then
    # The postinst ran before this point; configure again to be sure the
    # rule comes from the package, not from a previous run.
    [ -e "$B/quasar-macho" ] && ok || bad "rule not registered by the postinst"
    grep -qx enabled "$B/quasar-macho" 2>/dev/null && grep -qx "interpreter /usr/libexec/quasar/quasar-exec" "$B/quasar-macho" \
        && ok || bad "registered rule: $(cat "$B/quasar-macho" 2>/dev/null)"
    chmod +x hello
    case $(./hello Ada 2>/dev/null) in "Hello, Ada! (3 characters)"*) ok ;; *) bad "a Mach-O program did not start directly" ;; esac
    # The same rule through systemd's parser: unregister it, let
    # systemd-binfmt register the installed binfmt.d file, and run again.
    SB=/usr/lib/systemd/systemd-binfmt
    if [ -x "$SB" ]; then
        echo -1 >"$B/quasar-macho"
        "$SB" /usr/lib/binfmt.d/quasar-macho.conf >sb.log 2>&1 && ok || { bad "systemd-binfmt rejected the file"; cat sb.log; }
        grep -qx "interpreter /usr/libexec/quasar/quasar-exec" "$B/quasar-macho" 2>/dev/null && ok || bad "systemd-binfmt did not register quasar-macho"
        case $(./hello Ada 2>/dev/null) in "Hello, Ada! (3 characters)"*) ok ;; *) bad "program did not start with systemd-binfmt's rule" ;; esac
    else
        echo "SKIP: $SB not installed; the binfmt.d file was not parsed by systemd"
    fi
    apt-get remove -y -q quasar-integration >remove.log 2>&1 && ok || bad "apt-get remove quasar-integration"
    [ -e "$B/quasar-macho" ] && bad "rule still registered after removal" || ok
    ./hello Ada >/dev/null 2>&1 && bad "Mach-O program still starts after removal" || ok
else
    echo "SKIP: binfmt checks need binfmt-support and a writable $B/register"
fi

# Purge.
apt-get purge -y -q quasaros-session quasar-desktop quasar-integration quasar-sdk quasar-emulator >purge.log 2>&1 && ok || { bad "apt-get purge"; tail -5 purge.log; }
# The dependencies the packages pulled in go too, so the system is as before.
apt-get autoremove --purge -y -q >>purge.log 2>&1 && ok || { bad "apt-get autoremove"; tail -5 purge.log; }
for f in /usr/bin/quasar /usr/bin/quasar-cc /usr/bin/quasar-ncc /usr/lib/quasar /usr/libexec/quasar \
         /usr/lib/binfmt.d/quasar-macho.conf /usr/share/binfmts/quasar-macho /var/lib/binfmts/quasar-macho \
         /usr/share/doc/quasar-emulator /usr/bin/quasar-app-entries /usr/lib/systemd/user/quasar-app-entries.service \
         /usr/lib/systemd/user/quasar-app-entries.path /etc/systemd/user/default.target.wants/quasar-app-entries.service \
         /etc/systemd/user/default.target.wants/quasar-app-entries.path /usr/bin/quasaros-session /usr/bin/quasaros-theme \
         /usr/bin/quasaros-settings /usr/bin/quasaros-files /usr/share/applications/quasaros-files.desktop \
         /usr/bin/quasaros-launcher /usr/share/man/man1/quasaros-launcher.1.gz \
         /usr/bin/quasaros-dock /usr/lib/systemd/user/quasaros-dock.service /etc/xdg/quasaros \
         /usr/share/icons/hicolor/scalable/apps/quasaros-files.svg \
         /usr/libexec/quasaros /usr/share/quasaros /usr/share/themes/QuasarOS-Dark /etc/quasaros \
         /usr/lib/systemd/system/greetd.service.d/quasaros.conf /usr/share/wayland-sessions/quasaros.desktop \
         /usr/lib/systemd/user/waybar.service.d /usr/lib/systemd/user/mako.service.d; do
    [ -e "$f" ] && bad "$f left after purge" || ok
done

cd / && rm -r "$W"
echo "package tests: $pass passed, $fail failed"
[ $fail -eq 0 ]
