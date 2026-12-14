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
| D2 Wayland session | a graphical session in the image: compositor, panel with launcher and task list, notifications, terminal, original theme (dark and light) and branding; boot-tested in QEMU with screenshots | Planned |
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

## 3. Code

`desktop/` (`desktop/README.md`). The D1 program is NovaC. It calls glibc
directly for what NovaC's standard library lacks yet (environment,
`popen`, `mkdir`, `opendir`, `rename`), as the emulator does. No C or C++
is used.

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
