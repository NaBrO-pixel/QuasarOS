# QuasarOS desktop components

The parts of the QuasarOS desktop written for QuasarOS (`docs/DESKTOP.md`
has the plan, its milestones and the decisions). They run on Debian's own
desktop stack and replace none of it.

| Path | What | Milestone |
| --- | --- | --- |
| `entries/` | `quasar-app-entries`: a desktop entry for each installed `.app` bundle Quasar can run (NovaC) | D1 |
| `systemd/` | user units that run it at login and when an applications directory changes; the session's units | D1, D2 |
| `theme/` | `quasaros-theme`: shows and sets the appearance, dark or light (NovaC) | D2 |
| `settings/` | `quasaros-settings`: QuasarOS Settings, a GTK 4 window (NovaC; see below) | D4 |
| `session/` | the QuasarOS Wayland session: configuration, palettes, window themes, artwork, login screen (`session/README.md`) | D2 |
| `common/` | glibc declarations shared by the programs (`sys.nc`) | D1, D2 |
| `man/` | manual pages | D1, D2 |
| `tests/` | unit tests (`test_entry.nc`, `test_theme.nc`, `test_settings.nc`), command tests (`run.sh`, `theme.sh`, `settings.sh`), session files (`session.sh`), unit-file checks (`units.sh`) | D1, D2, D4 |

## Build, test, install

```bash
make -C desktop NCC=/path/to/ncc
```

```bash
make -C desktop NCC=/path/to/ncc test QUASAR=quasar/emulator/build/out/quasar
```

```bash
make -C desktop NCC=/path/to/ncc install PREFIX=/usr/local
```

Building `quasaros-settings` needs GTK 4's development files (Debian:
`libgtk-4-dev`). The tests need a built `quasar` (default: the emulator's
build directory).
`desktop-file-validate` (Debian package `desktop-file-utils`) and
`systemd-analyze` are used when installed; without them those checks are
reported as not run. The Debian packages are `quasar-desktop` (the
entries) and `quasaros-session` (the session, `quasaros-theme` and
`quasaros-settings`), in `debian/`. `make install` installs all three
parts; `install-entries`, `install-session` and `install-settings` install
one.

## quasar-app-entries

```bash
quasar-app-entries [--quasar COMMAND] [--dir DIR] [--notify] [-q]
```

It runs `quasar list --tsv` and, for every bundle whose status is
`x86_64` (Quasar can load it, and no earlier bundle hides it), writes
`DIR/quasar-<identifier>.desktop` (or `quasar-app-<name>.desktop`) that
starts `quasar open <identifier>` in a terminal. `DIR` defaults to
`$XDG_DATA_HOME/applications`, else `~/.local/share/applications`, where
every freedesktop.org launcher looks. A file is rewritten only when its
text changes. Entries it wrote (marked `X-Quasar-Generated=true`) are
removed when their bundle goes; no other file is touched. Exit status 2 is
usage, 3 is a quasar failure, 4 is a file error. With `--notify` (which the
user units pass), applications it added are announced with a desktop
notification when a graphical session is running (D3). `man quasar-app-entries`
has the details.

Example entry:

```ini
[Desktop Entry]
Type=Application
Version=1.5
Name=Hello
Comment=macOS command-line application, run by Quasar
Exec="/usr/bin/quasar" open "org.example.hello"
TryExec=/usr/bin/quasar
Terminal=true
Icon=application-x-executable
Categories=Utility;X-Quasar;
X-Quasar-Bundle=/usr/lib/quasar/Applications/Hello.app
X-Quasar-Version=1.2
X-Quasar-Generated=true
```

### Language and system calls

The program is NovaC. NovaC's standard library has no environment access,
directory creation, directory listing, rename or process creation yet, so
`common/sys.nc` declares those glibc functions (`getenv`, `popen`,
`mkdir`, `opendir`/`readdir`, `rename`, `symlink`, `readlink`) itself, as the emulator's `system/`
layer does. No C or C++ is used.

### Limits

- Only Quasar's default applications directories are watched; directories
  set with the `applications` configuration key are listed but changes to
  them need a manual run.
- The service waits two seconds after a change before scanning, so that a
  bundle being copied is complete; a longer copy is picked up by the next
  change or login.
- Entries use a generic icon (`application-x-executable`); `.icns` icons
  are not read yet.
- Names and identifiers with control characters are skipped by Quasar's
  registry, so they never reach this program.

## quasaros-settings

```bash
quasaros-settings [--page PAGE]
quasaros-settings --print PAGE
quasaros-settings --apply-displays
quasaros-settings --set-display OUTPUT WIDTHxHEIGHT SCALE
```

The QuasarOS settings window (`docs/DESKTOP.md` DD-9): appearance,
displays, network, sound, applications and about. `man quasaros-settings`
has the details.

| File | What |
| --- | --- |
| `settings/model.nc` | pure parsers and formatters for what `nmcli -t`, `wpctl`, `wlr-randr` and `/proc` print, and for the saved display choices |
| `settings/system.nc` | runs those tools and reads those files; starts the slow changes in the background |
| `settings/gtk.nc` | the GTK 4, GObject and GLib functions used, declared by hand, and safe wrappers; all unsafe code |
| `settings/ui.nc` | the window: sidebar, six pages, handlers, the single-instance command line |
| `settings/main.nc` | options, `--print`, `--apply-displays`, `--set-display` |
| `settings/data/` | the launcher entry, the icon (original artwork) and the user unit that applies the display choices at login |
| `settings/quasaros-settings.1` | the manual page |

The window's style is `session/xdg/quasaros/settings.css`, filled per
palette like the session's other files.

### Limits

- Choosing a Wi-Fi network, display arrangement, rotation and refresh
  rate, volumes above 100%, input devices, date and time, and users are
  not offered (planned). nmtui and pulsemixer, behind "Advanced", cover
  the network and sound.
- The pages are read when the window opens, when a page is asked for by
  name, and after a change made in the window; a change made elsewhere
  while the window is open shows the next time.
