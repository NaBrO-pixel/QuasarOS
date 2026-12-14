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
| D3 System controls | network (NetworkManager) and audio (PipeWire) controls in the panel; notification of new applications | Done (§6) |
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
    QuasarOS configuration. `quasar-app-entries` avoids this (DD-8);
    other programs that send a notification during start-up can still
    cause it. The image test checks that the session's mako owns the
    notification service after login.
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

**DD-7. Network and sound controls (D3).**
- **Network manager:**
  - **Options:**
    1. NetworkManager.
    2. systemd-networkd, used by the image until D2, with iwd for Wi-Fi.
    3. ConnMan.
  - **Choice:** (1). It is Debian's default for desktops. It handles wired
    links, Wi-Fi, VPNs and mobile broadband. It comes with a text
    interface (`nmtui`) and a D-Bus API, and polkit lets the logged-in
    user change connections without root.
  - **Why not the others:** (2) has no tool for users to choose a Wi-Fi
    network or change a connection. (3) is less used in Debian.
  - DNS stays with systemd-resolved, which NetworkManager uses.
- **Sound:** PipeWire with WirePlumber and `pipewire-pulse`, Debian 13's
  default sound server. PulseAudio itself would also work with the
  panel, but PipeWire also serves PulseAudio and JACK clients.
- **Panel:**
  - **Network:** waybar's own `network` module shows "Wired",
    "Wi-Fi NAME 70%" or "Offline". Clicking it opens the network settings.
  - **Sound:** waybar's `wireplumber` module shows "Vol 40%" or "Muted".
    A click mutes, scrolling changes the volume, and a right click opens
    the mixer.
  - Lost network and muted sound are shown in the palette's URGENT colour.
  - The labels are text: no icon font is needed.
- **Settings tools:** `nmtui` and `pulsemixer`, each in a foot window.
  - **Alternatives:** nm-connection-editor (GTK 3) and pavucontrol (GTK 4,
    which nothing else in the session needs).
  - The text tools are small, and they match the terminal-based tools of
    this stage. QuasarOS's own settings application (D4) is to take over
    these windows.
- **Keys:**
  - Super+N opens the network settings and Super+A the mixer.
  - The volume and mute keys work through `wpctl`.
  - The desktop menu also has "Network" and "Sound".
- **Packages:** `quasaros-session` depends on WirePlumber, `pipewire-pulse`
  and pulsemixer, and recommends NetworkManager. A system that manages
  its network otherwise keeps doing so; the panel still shows the link.
  The image installs NetworkManager, wpa_supplicant and polkit
  (`docs/IMAGE.md`).

**DD-8. Notice of new applications (D3).**
- `quasar-app-entries --notify` sends one desktop notification for the
  entries it added. The notification names up to three applications and
  counts the rest. The user units pass `--notify`.
- **How:** the Desktop Notifications Specification's `Notify` call, made
  with `busctl`, which systemd ships. Any notification daemon shows it,
  not only mako, and no package is added.
  - **Alternative:** `notify-send` (`libnotify-bin`), which would be a new
    dependency.
  - The call's arguments follow `--`: busctl parses options with getopt,
    and the expiry argument `-1` would otherwise be read as an option and
    the call refused. The first image test found this; the host test's
    stand-in busctl now parses options the same way.
  - `--auto-start=no`: only a notification daemon that is already running
    gets the notice. With D-Bus activation, a notice sent while the
    session was still starting (at login, for the bundles already
    installed) started mako without QuasarOS's configuration. The first
    recorded D3 image run found this (DD-5's limit); the image test now
    checks that the session's mako owns the notification service.
- **When:**
  - only with `WAYLAND_DISPLAY` or `DISPLAY` set, so outside a graphical
    session no notification daemon is started for nothing;
  - only for added entries, not updated or removed ones.
- **Markup:** names are escaped for the body's markup.
- **Failure:** a notification that fails is a warning. The entries are
  still written.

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

## 6. D3 verification record

The record below is from 2026-12-14. It covers one run of the package build
(`quasar/packaging/README.md` §4) and one run of the image test
(`docs/IMAGE.md` §5) on the tree as committed with this record.

| Check | Result |
|---|---|
| `desktop/tests/test_entry.nc`, now with the notice's summary and text (one and several applications, the count of the rest, markup escaping) | 71 passed |
| `desktop/tests/run.sh`: `--notify` with a stand-in `busctl` that parses options as busctl does (no session, empty display variables, the exact D-Bus call, nothing added, four added, a failing call, no `--notify`) | 62 passed (with `desktop-file-validate`) |
| `desktop/tests/session.sh`: the network and sound actions in both appearances, the volume keys, the URGENT colour's contrast | 50 passed |
| `desktop/tests/units.sh`: the units with `--notify` | 30 passed |
| Package tests: the session package's sound dependencies among the rest | part of 80 passed |
| Image, boot 1 (guest checks) | 88 passed |
| Image, boot 2 (guest checks) | 89 passed |
| Image, host-side checks (now also the URGENT colour in the panel: not on the normal desktop, yes when muted and when offline, in both appearances) | 21 passed |

**What the image test does** in both boots, after D2's checks:
- checks that NetworkManager, not systemd-networkd, manages the network,
  and that systemd-resolved has the DNS server from DHCP;
- opens the network settings with Super+N and closes them;
- types a command into a terminal of the session that shows that the
  user may control the network;
- checks PipeWire, WirePlumber and `pipewire-pulse`, and that QEMU's
  Intel HDA sound card is the default output;
- presses the volume keys and the mute key (QEMU's `volumeup`,
  `volumedown`, `audiomute`) and reads the volume back with `wpctl`;
- opens the mixer with Super+A;
- turns networking off and on again;
- copies in a bundle while the user is logged in, waits for the entry
  and the notice, then removes it again;
- checks that the session's mako, not one started by D-Bus activation,
  owns the notification service.

The screen dumps were also looked at by eye. They show, in both
appearances:
- the panel's "Wired" and "Vol 40%";
- nmtui in a window titled "Network", and pulsemixer in one titled
  "Sound", showing "Built-in Audio Analog Stereo";
- "Muted" and "Offline" in the URGENT colour;
- the notice "New application: Greeter is in the application launcher,
  run by Quasar." in QuasarOS's notification style.

**Findings.** The first runs found the following, each fixed before the
run above:
- systemd-networkd ran next to NetworkManager: the first boot applies
  systemd's presets, which enable it (`docs/IMAGE.md` §4).
- The notice was never sent: busctl read the expiry `-1` as an option
  (DD-8). The host test's stand-in had accepted it.
- At login, the notice for the bundles already installed started mako
  through D-Bus activation, without QuasarOS's configuration (DD-5, DD-8).
  The D2 pixel check of the notification found it.
- pulsemixer replaced its window's title; the windows now keep theirs
  (foot's `locked-title`).
- The image test's own mistakes: a DNS check that needed a lookup first,
  a bundle left installed for the second boot, and a check for the
  notice's text in `makoctl list`, which in mako 1.10 shows only the
  summary and the sender.

**Not tested:**
- Wi-Fi, VPNs and other connection types (QEMU's wired network only);
- changing a connection in nmtui, or a setting in pulsemixer;
- sound actually reaching a speaker (QEMU's audio back end is `none`),
  and microphones;
- clicking or scrolling on the panel's network and volume (the mouse is
  not driven; the keys and `wpctl` are);
- Bluetooth.

**Known limits:**
- nmtui keeps its own colours; it is not themed.
- The Network and Sound windows have no icon of their own; their title
  bars show a fallback icon.
