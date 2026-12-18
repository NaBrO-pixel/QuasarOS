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
| `files/` | `quasaros-files`: QuasarOS Files, a GTK 4 file manager (NovaC; see below) | D5 |
| `launcher/` | `quasaros-launcher`: QuasarOS Launcher, a GTK 4 search window over the applications (NovaC; see below) | D6 |
| `wayland/` | a Wayland client for the compositor's window list (wlr-foreign-toplevel-management v3, tables built at start-up) and `quasaros-windows`, its test client (NovaC; built and tested, not installed; see below) | D7 |
| `dock/` | `quasaros-dock`: QuasarOS Dock, pinned applications and those with windows, at the bottom of the screen (NovaC; a session unit, see below) | D7 |
| `gtk/` | the GTK 4, GLib and GIO bindings Settings, Files, Launcher and Dock share (`gtk.nc`), gtk4-layer-shell's for Launcher and Dock (`layer.nc`), and the active appearance for both (`appearance.nc`) | D4, D5, D6, D7 |
| `session/` | the QuasarOS Wayland session: configuration, palettes, window themes, artwork, login screen (`session/README.md`) | D2 |
| `common/` | glibc declarations shared by the programs (`sys.nc`) | D1, D2 |
| `man/` | manual pages | D1, D2 |
| `tests/` | unit tests (`test_entry.nc`, `test_theme.nc`, `test_settings.nc`, `test_files.nc`, `test_launcher.nc`, `test_toplevels.nc`, `test_dock.nc`), command tests (`run.sh`, `theme.sh`, `settings.sh`, `files.sh`, `launcher.sh`), window-list and dock tests under labwc (`windows.sh`, `dock.sh`), session files (`session.sh`), unit-file checks (`units.sh`) | D1, D2, D4, D5, D6, D7 |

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

Building `quasaros-settings`, `quasaros-files` and `quasaros-launcher`
needs GTK 4's development files (Debian: `libgtk-4-dev`); the launcher
also needs gtk4-layer-shell's (`libgtk4-layer-shell-dev`);
`quasaros-windows` and `quasaros-dock` need libwayland's
(`libwayland-dev`). The tests need a built `quasar` (default: the emulator's
build directory).
`desktop-file-validate` (Debian package `desktop-file-utils`) and
`systemd-analyze` are used when installed; without them those checks are
reported as not run. The Debian packages are `quasar-desktop` (the
entries) and `quasaros-session` (the session, `quasaros-theme` and
`quasaros-settings`, `quasaros-files`, `quasaros-launcher`,
`quasaros-dock`), in `debian/`. `make install` installs every part;
`install-entries`, `install-session`, `install-settings`,
`install-files`, `install-launcher` and `install-dock` install one.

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
| `gtk/gtk.nc` (shared with Files) | the GTK 4, GObject, GLib and GIO functions used, declared by hand, and safe wrappers; all unsafe code |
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

## quasaros-files

```bash
quasaros-files [FOLDER]
quasaros-files --list [--all] FOLDER
quasaros-files --open PATH
quasaros-files --copy SOURCE... FOLDER
quasaros-files --move SOURCE... FOLDER
quasaros-files --trash PATH...
quasaros-files --new-folder FOLDER NAME
quasaros-files --rename PATH NAME
```

The QuasarOS file manager (`docs/DESKTOP.md` DD-10). It lists, opens,
copies, moves, renames and trashes files, and starts a `.app` bundle with
`quasar run` in a terminal. The options do what the window does, without
a window. `man quasaros-files` has the details and the keys.

| File | What |
| --- | --- |
| `files/model.nc` | pure: sorting, sizes, kinds, name checks, free names for copies, paths, the paste plan |
| `files/system.nc` | reads folders (`lstat`, `stat`), asks GIO for types, default applications and the trash, runs `cp`, `mv`, `foot` and `quasar` |
| `files/ui.nc` | the window: places, the list, the name bar, clipboard and paste, keys, the single-instance command line |
| `files/main.nc` | options and the commands without a window |
| `files/data/` | the launcher entry and the icons (original artwork) |
| `files/quasaros-files.1` | the manual page |

The window shares Settings' style sheet. The session makes Files the
default for folders through `session/xdg/quasaros-mimeapps.list`.

### Limits

- The trash cannot be browsed, restored or emptied in Files yet.
- No context menu, drag and drop, search or thumbnails; cut and copy work
  inside Files only, not through the system clipboard.
- Bundles show a generic application icon; `.icns` icons are not read.
- The appearance is read when Files starts.

## quasaros-launcher

```bash
quasaros-launcher
quasaros-launcher --list
quasaros-launcher --search WORD...
quasaros-launcher --launch ID
```

QuasarOS Launcher (`docs/DESKTOP.md` D6, DD-11; `quasaros-launcher(1)`).
Without an option it opens a search window over the applications, or
closes it when it is open. On labwc (wlr-layer-shell) the window is an
overlay in the middle of the screen; elsewhere an ordinary window.

The applications are the desktop entries GIO would show, joined with
`quasar list --tsv` so that macOS applications carry Quasar's status,
and bundles without an entry (including those Quasar cannot run, listed
dimmed with the reason). Typing searches; Up, Down and Page Up/Down move;
Enter or a click starts; Escape, or another window becoming active,
closes. Each start is counted in `~/.local/state/quasaros/launcher-uses`
and the most started come first.

A macOS application runs in foot with `quasar run BUNDLE` and the app ID
`quasar.<identifier>` (`quasar.app-<name>` without one), as Files and
Settings start it, so that a dock (D7) can tell Quasar's programs apart.
Desktop entries from `quasar-app-entries` name the same ID in
`StartupWMClass`.

`--list` and `--search` write one line per application: ID, name,
`native` or `macos`, `runs` or the reason, starts from the launcher.
`--launch` starts one and counts the start.

The session opens it with Super+Space and the panel's button; it is in
the `quasaros-session` package (D6c).

| File | What |
| --- | --- |
| `launcher/model.nc` | pure: joining entries and bundles, reasons, search scores and order, the usage file, what a row shows |
| `launcher/system.nc` | GIO's desktop entries and icons, `quasar list --tsv`, the usage file, starting an application |
| `launcher/ui.nc` | the window and its keys |
| `launcher/main.nc` | the options |
| `launcher/quasaros-launcher.1` | the manual page |
| `gtk/layer.nc` | gtk4-layer-shell 1.0 (MIT): the window as an overlay |

## quasaros-windows (test client)

`quasaros-windows` lists the compositor's windows and activates or
closes one, through wlr-foreign-toplevel-management-unstable-v1
(version 3; labwc offers it). It is the test client for
`desktop/wayland/`, which the dock uses; it is built but not installed.

```bash
quasaros-windows --list
quasaros-windows --watch 10
quasaros-windows --activate quasar.org.quasaros.test.hello
quasaros-windows --close 2 --wait 5
```

`--list` prints one line per window: number, app ID, states
(`activated`, `maximized`, `minimized`, `fullscreen`, or `-`) and title,
separated by tabs. A target is a window number or a whole app ID.
`--after SECONDS` waits before the request; `--wait SECONDS` (with
`--close`) waits for the window to go. Exit status: 0 done, 1 no such
window or it went away, 2 usage, 3 no Wayland display or no such
protocol, 4 several windows match, 5 the connection failed.

`make test-windows` runs `test_toplevels`, `test_dock`,
`tests/windows.sh` and `tests/dock.sh`, which start their own headless
labwc and foot windows; it needs `labwc`, `foot` and `dbus-run-session`
installed and is not part of `make test`.

The protocol's XML comes from Debian's `wlroots` 0.18.2 source; its
permissive licence notice is kept in `wayland/proto.nc`.

## quasaros-dock

```bash
quasaros-dock
quasaros-dock --items
quasaros-dock --click TARGET [--middle]
quasaros-dock --pins
quasaros-dock --pin ID
quasaros-dock --unpin ID
```

QuasarOS Dock (`docs/DESKTOP.md` D7, DD-11; `quasaros-dock(1)`). Without
an option it shows a bar at the bottom of the screen (wlr-layer-shell,
above other windows, kept clear by maximised ones): the pinned
applications, then, after a line, the other applications with windows.
A dot marks an application with windows; the active one is lit.

Windows come from the compositor through `desktop/wayland/`, on the
dock's own connection, and join an application by app ID: the entry's
`StartupWMClass`, or its file ID without `.desktop`, ignoring ASCII case
(Files and Settings name their GTK application IDs, `org.quasaros.Files`
and `org.quasaros.Settings`; Quasar's entries name `quasar.<identifier>`).
A click starts the application, activates its most recent window (shown
again if minimised), or, when it is active, minimises its window or
moves to its next one; a middle click starts it again; a right click
offers Open or New Window, Keep in Dock or Remove from Dock, and Close.

The pinned list is `~/.config/quasaros/dock` (one desktop file ID per
line), or `/etc/xdg/quasaros/dock` while the user has none. The dock
follows changes to the file and to the installed applications.
`--items` writes the items (position, ID, app ID, flags, window IDs,
name); `--click` does what a click does and says what; `--pin` and
`--unpin` edit the list.

In the session it runs as the user unit `quasaros-dock.service`
(wanted by `quasaros-session.target`, restarted by `quasaros-theme`);
the panel has no task list since. The system's pinned list
(`/etc/xdg/quasaros/dock`, a conffile of `quasaros-session`) holds Files,
Foot and Settings. `make install-dock` installs the program, its manual
page, the unit and the list.

| File | What |
| --- | --- |
| `dock/model.nc` | pure: the pinned list, matching windows to applications, the items and their order, what a click does |
| `dock/system.nc` | the pinned list's files, the launcher's applications, carrying out a click |
| `dock/ui.nc` | the bar, its buttons and menu, the compositor's connection in GTK's main loop |
| `dock/main.nc` | the options |
| `dock/quasaros-dock.1` | the manual page |
| `gtk/appearance.nc` | the active appearance's style sheet (shared with the launcher) |
