# The QuasarOS session

The QuasarOS Wayland desktop (`docs/DESKTOP.md` D2–D5). It is made of stock
Debian 13 programs, in QuasarOS's own configuration and appearance:

| Part | Program | Configured in |
| --- | --- | --- |
| login screen | greetd with tuigreet | `greetd/greetd.toml.in`, `greetd/quasaros.conf.in` |
| compositor, window decorations, desktop menu | labwc | `xdg/labwc/rc.xml`, `xdg/labwc/menu.xml`, `themes/themerc` |
| panel: QuasarOS button, tray, network, volume, appearance switch, clock | waybar | `xdg/waybar/` |
| dock: pinned applications and those with windows | QuasarOS Dock (`../dock/`) | `../dock/data/dock` (the system's pinned list), `xdg/quasaros/settings.css` |
| settings | QuasarOS Settings (`../settings/`; Super+I, Super+N for the network, Super+A for sound) | `xdg/waybar/config.jsonc`, `xdg/labwc/rc.xml`, `xdg/labwc/menu.xml`, `xdg/quasaros/settings.css` |
| files | QuasarOS Files (`../files/`; Super+E, the desktop menu, and the default for folders in this session) | `xdg/labwc/rc.xml`, `xdg/labwc/menu.xml`, `xdg/quasaros-mimeapps.list`, `xdg/quasaros/settings.css` |
| network connections | NetworkManager; nmtui behind Settings' "Advanced" | |
| sound | PipeWire with WirePlumber; wpctl for the volume keys; pulsemixer behind Settings' "Advanced" | `xdg/labwc/rc.xml` |
| application launcher | QuasarOS Launcher (`../launcher/`; Super+Space, the panel's QuasarOS button and the desktop menu's Applications) | `xdg/labwc/rc.xml`, `xdg/labwc/menu.xml`, `xdg/waybar/config.jsonc`, `xdg/quasaros/settings.css` |
| notifications | mako | `xdg/mako/config` |
| terminal | foot | `xdg/foot/foot.ini` |
| wallpaper | swaybg | `xdg/quasaros/wallpaper.svg` |

The session is `bin/quasaros-session.in`; the man page
`man/quasaros-session.1` describes what it does, and its keys.

## Appearance

`palette/dark.env` and `palette/light.env` hold the colours. The Makefile
fills every file in `xdg/` and `themes/themerc` once per palette
(`@NAME@` is the colour, `@NAME_RAW@` the colour without `#`), giving
`share/quasaros/xdg/{dark,light}` and the window themes
`share/themes/QuasarOS-{Dark,Light}`.

Each user's choice is one symbolic link, `~/.local/state/quasaros/xdg`,
set by `quasaros-theme` (NovaC, `../theme/`, `man/quasaros-theme.1`). The
session puts it first in `XDG_CONFIG_DIRS`, where labwc, foot and the
GTK programs look; waybar and mako are given the files explicitly
(`bin/component.in`), because they do not search `XDG_CONFIG_DIRS`.
Files in `~/.config` still win for every program.

`tests/session.sh` checks that the text colours have a WCAG 2 contrast
ratio of at least 4.5:1 (3:1 for muted text and accents) in both palettes.

## Artwork and branding

The wallpaper (`xdg/quasaros/wallpaper.svg`) and the logo
(`branding/quasaros-logo.svg`) are original QuasarOS artwork, drawn for
this project: a quasar's bright core, tilted accretion disk and two jets.
No third-party or Apple artwork, icon or font is used. The text is set in
DejaVu (Debian's `fonts-dejavu-core`), and the panel uses no icon font.

## Programs that are not NovaC

`bin/quasaros-session.in`, `bin/session-start.in` and `bin/component.in`
are POSIX shell. They only set environment variables and start programs
with `exec`. NovaC's standard library has no way to replace the process
yet. Each one is under 40 lines. `quasaros-theme`, which holds the logic,
is NovaC.

## Tests

- `tests/test_theme.nc` and `tests/theme.sh`: the theme tool.
- `tests/session.sh`: palettes, contrast, generated files, XML, JSONC and
  TOML syntax, the scripts, and the session entry.
- `tests/units.sh`: the user units and the greetd drop-in, with
  `systemd-analyze verify`.
- The system image test (`docs/IMAGE.md` §5) logs in through the login
  screen with keystrokes sent by QEMU. It checks the following, comparing
  screen pixels with the palettes:
  - the session, panel, notifications, launcher and appearance switch
    work;
  - the network and volume controls, the volume keys and the notice for
    a newly installed application work, and the panel shows offline and
    muted states in the alert colour;
  - the choice is kept across a reboot.
