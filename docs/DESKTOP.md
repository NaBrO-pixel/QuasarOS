# QuasarOS desktop

The desktop stage (the brief's §11) follows the integration milestones
I1–I4 (`docs/INTEGRATION.md`). The brief asks for:
- a Wayland session;
- an application launcher;
- a taskbar or dock;
- window management;
- settings;
- a file manager;
- notifications;
- network and audio controls;
- dark and light themes;
- original QuasarOS branding.

The desktop "should eventually detect compatible `.app` bundles and expose
them in the application launcher". Apple's interface assets and branding
are not copied.

Quasar still runs only small x86_64 command-line Mach-O programs
(`quasar/emulator/docs/COMPATIBILITY_REPORT.md`). The desktop does not
change that. Graphical macOS applications do not run.

## 1. Milestones

They are done in order. Each one ends with tests and a verification record.

| Milestone | Content | Status |
|---|---|---|
| D1 Applications in launchers | `quasar-app-entries`: a freedesktop.org desktop entry for each installed bundle Quasar can run, refreshed by systemd user units; the `quasar-desktop` package | Done (§4) |
| D2 Wayland session | a graphical session in the image: compositor, panel with launcher and task list, notifications, terminal, original theme (dark and light) and branding; boot-tested in QEMU with screenshots | Done (§5) |
| D3 System controls | network (NetworkManager) and audio (PipeWire) controls in the panel; notification of new applications | Planned |
| D4 Settings | a QuasarOS settings application (theme, display, network, sound, applications) | Planned |
| D5 Files | a file manager; opening `.app` bundles in it runs them with Quasar | Planned |
| Later | QuasarOS's own launcher and dock in NovaC, replacing the D2 components where that is worth it | Planned |

## 2. Decisions

**DD-1. What the desktop is built from.**
- **Options:**
  1. Debian's Wayland components (a wlroots compositor, a panel, a
     launcher, a notification daemon) with QuasarOS configuration, theme
     and branding. QuasarOS-written NovaC components join or replace them
     where that is worth it.
  2. GNOME or KDE Plasma as Debian ships them, themed.
  3. A QuasarOS compositor in NovaC over wlroots.
- **Recommended and chosen:** (1).
  - Every part is a stock Debian 13 package, so nothing of Debian is
    replaced (brief §10).
  - The parts are small and each one can be swapped later.
  - QuasarOS's own code goes where it adds something: Quasar integration
    first (D1).
- **Why not the others:**
  - (2) works, but it is large, and the theme and branding work fights the
    desktop's own design.
  - (3) is a project the size of the emulator. wlroots's API is unstable
    between releases, and NovaC would need bindings to it and to Wayland's
    protocol code. It could come after D5 if a reason appears.
- **Candidates for D2**, all in Debian 13, to be confirmed by D2's tests:

| Role | Package |
|---|---|
| compositor | `labwc` 0.8.3 |
| panel | `waybar` 0.12.0 |
| launcher | `fuzzel` 1.12.0 |
| notifications | `mako-notifier` 1.10.0 |
| terminal | `foot` 1.21.0 |
| login | `greetd` 0.10.3 |

**DD-2. How bundles reach the launchers (D1).**
- **Options:**
  1. Generate desktop entries from the registry (`quasar list --tsv`).
  2. A launcher that scans the applications directories itself.
  3. Desktop entries installed with each bundle.
- **Choice:** (1). Every freedesktop.org launcher, file chooser and menu
  reads desktop entries, so the bundles appear in all of them, whatever
  D2 chooses.
  - The registry stays the only source of truth (`docs/INTEGRATION.md`
    ID-7).
  - Entries are generated per user in `~/.local/share/applications`,
    because the user's own applications directory is per user.
  - Copying a bundle in and deleting it stay the whole install and
    uninstall procedure.
- **Why not the others:** (2) works in one launcher only. (3) needs an
  install step, which ID-7 rejected.

**DD-3. When entries are refreshed.**
- **How:** a systemd user `.path` unit watches Quasar's three default
  applications directories, and the service also runs at login.
- **Settle time:** the service waits two seconds before scanning, so that
  a bundle being copied is complete.
- **Alternatives:**
  - a daemon with inotify: more code, and a process running all the time;
  - refreshing only at login: new applications would appear late.
- **Limits** (`desktop/README.md`):
  - directories set with the `applications` key are not watched;
  - a copy that takes longer than the settle time is picked up by the
    next change or login.

**DD-4. What an entry runs.**
- An entry runs `quasar open <identifier>` with `Terminal=true`, because
  every program Quasar can run is a command-line program.
- **Why the identifier:** it survives renaming the bundle.
- **Why not the executable path:** going through `quasar open` keeps
  Quasar's checks and error messages.
- `TryExec` hides the entries if Quasar is uninstalled.

**DD-5. How the session is assembled (D2).**
- **Components:** DD-1's candidates were confirmed. A wallpaper program
  (`swaybg`) and a greeter for greetd (`tuigreet`) were added. tuigreet is
  a text login screen. A graphical greeter (`gtkgreet`) would need a
  compositor of its own before login.
- **Starting the session:** `quasaros-session` sets the environment and
  runs labwc. labwc's start-up command imports the environment into the
  user's systemd manager and starts `quasaros-session.target`. The target
  pulls in the panel, notification and wallpaper services.
  - **Why systemd user units:** a crashed panel is restarted, and the
    session's programs are stopped when it ends.
  - **Alternative:** labwc's `autostart` file, which runs the programs
    once and does not restart them.
- **Login:** greetd starts with QuasarOS's configuration through a
  systemd drop-in (`greetd.service.d/quasaros.conf`, `--config
  /etc/quasaros/greetd.toml`). Debian's `/etc/greetd/config.toml` is left
  unchanged. Removing the package therefore leaves Debian's own
  configuration in force.
- **Debian's own units:** Debian's waybar and mako packages enable
  `waybar.service` and `mako.service` in every graphical session, with
  their default configuration. A drop-in
  (`ConditionEnvironment=!XDG_SESSION_DESKTOP=quasaros`) skips them in the
  QuasarOS session only, so each program runs once, with QuasarOS's files.
  Other sessions keep Debian's behaviour.
  - **Limit:** mako's D-Bus activation file is unchanged. A notification
    sent before the session's units start would start mako without the
    QuasarOS configuration. That case is not tested. The image test sends
    its notification after start-up, and QuasarOS's mako shows it.
- **Rendering:** without a GPU render node, the session asks wlroots for
  its software renderer (`WLR_RENDERER=pixman`). That is the case in QEMU
  with `-vga std`.

**DD-6. How dark and light appearances work.**
- **Options:**
  1. Generate every program's configuration twice, once per palette, as
     package data. Each user's choice is one symbolic link, placed first in
     `XDG_CONFIG_DIRS`.
  2. Write the configuration into each user's `~/.config` when the
     appearance changes.
  3. One configuration per program that reads colours at run time.
- **Choice:** (1).
  - Nothing is written into `~/.config`, so the user's own files there
    still win.
  - Switching is one atomic `rename` of a link.
  - The data is checked at build time: contrast, syntax, and no unfilled
    names.
- **Why not the others:**
  - (2) mixes generated and user files.
  - (3) is not possible: labwc, foot, fuzzel and mako take fixed colours.
- **Programs that do not search `XDG_CONFIG_DIRS`:** waybar and mako. Their
  units pass the files on the command line, unless the user has their own
  file in `~/.config`.
- **The default is dark.** The choice is kept per user in
  `~/.local/state/quasaros/xdg`.
- **The tool:** `quasaros-theme` sets the link and asks the running
  session to reload. That means `labwc --reconfigure`, then restarting the
  panel, notification and wallpaper units. The panel's ◐ button,
  Super+T, and the desktop menu all run it.

## 3. Code

`desktop/` (`desktop/README.md`).
- **NovaC programs:** `quasar-app-entries` (D1) and `quasaros-theme` (D2).
  They call glibc directly for what NovaC's standard library lacks yet
  (environment, `popen`, `mkdir`, `opendir`, `rename`, `symlink`,
  `readlink`), as the emulator does. No C or C++ is used.
- **Shell:** the session's three start-up scripts are POSIX shell. They
  set the environment and `exec` programs, which NovaC cannot do yet
  (`desktop/session/README.md`).

## 4. D1 verification record

The record below is from 2026-12-14. The work also hardened Quasar's
registry. Bundle names with control characters are skipped with a warning,
and the `applications` key refuses them, so `quasar list --tsv` lines
cannot be broken.

| Check | Result |
|---|---|
| `desktop/tests/test_entry.nc`: row parsing, file IDs, escaping, the whole entry text, the marker, the glibc calls | 63 passed |
| `desktop/tests/run.sh` on the build host (no `desktop-file-validate`) | 50 passed |
| `desktop/tests/run.sh` in the Debian 13 chroot, with `desktop-file-validate` | 51 passed |
| `desktop/tests/units.sh`: `systemd-analyze --user verify` of the filled units, a broken copy reported | 9 passed |

`run.sh` checks the following:
- the exact entry text;
- names and identifiers with spaces, `%`, `"` and `$`;
- a Quasar path that needs quoting;
- non-runnable bundles, and bundles shadowed by name or identifier;
- two bundles that give one file name;
- that a second run changes nothing;
- updates;
- removal, with foreign files left untouched;
- `--dir`, `XDG_DATA_HOME` and a missing `HOME`;
- a directory that cannot be created, and an entry path that is a
  directory;
- a missing, failing or garbled quasar;
- usage errors.

The package build in the Debian 13 chroot (`quasar/packaging/README.md`
§4) runs these tests. The package tests (52 passed) check the installed
program, `desktop-file-validate` and that the user units are enabled.

In the system image (`docs/IMAGE.md` §5), both boots start root's systemd
user manager and check the following:
- the packaged units are active;
- an entry appears when a bundle is copied into
  `/usr/local/lib/quasar/Applications`, a directory that did not exist
  when the path unit started;
- the entry starts `/usr/bin/quasar`;
- the entry goes when the bundle is removed.

Boot 1 passed 39 checks and boot 2 passed 41. This check found that the
image lacked `libpam-systemd`, without which no user manager starts; the
image now includes it.

## 5. D2 verification record

The record below is from 2026-12-14. It covers one run of the package build
(`quasar/packaging/README.md` §4) and one run of the image test
(`docs/IMAGE.md` §5) on the tree as committed with this record.

| Check | Result |
|---|---|
| `desktop/tests/test_theme.nc`: variants, paths, link targets, data directory | 37 passed |
| `desktop/tests/theme.sh`: `quasaros-theme` with stand-in `labwc` and `systemctl` (showing, setting, toggling, `--ensure`, reloading, custom links, missing data, files in the way, usage errors) | 45 passed |
| `desktop/tests/session.sh` in the Debian 13 chroot: palettes, contrast, both generated appearances, XML, JSONC and TOML syntax, the scripts, the session entry with `desktop-file-validate` | 45 passed |
| `desktop/tests/units.sh`: `systemd-analyze verify` of the session units, the greetd drop-in and the drop-in for Debian's waybar and mako units, with broken copies reported | 30 passed |
| Package tests: the session package's files, conffile, drop-ins and dependencies, the installed `quasaros-theme`, purge | part of 79 passed |
| Image, boot 1 (guest checks) | 65 passed |
| Image, boot 2 (guest checks) | 66 passed |
| Image, host-side checks (pixels of the screen dumps, among others) | 15 passed |

**What the image test does** in both boots:
- logs in through the login screen;
- checks the session's processes and units;
- sends a notification;
- opens the launcher with Super+Space;
- starts the Hello bundle from it. The terminal shows the program's
  output, run by Quasar.

In boot 1, Super+T switches to the light appearance. Boot 2 starts in
light and remembers the user name. The screen dumps were also looked at
by eye. They show:
- the login screen;
- the dark and light desktops, with panel and wallpaper;
- the notification;
- the launcher, listing "Hello";
- the program's output in foot.

**Not tested:**
- real hardware and GPUs (QEMU's `-vga std` with the software renderer
  only);
- other screen sizes than 1280×800;
- the tray, which has no item in the test;
- logging out from the desktop menu;
- the activation race in DD-5;
- keyboard layouts other than US (QEMU's `sendkey`).
