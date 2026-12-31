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

The desktop does not change what Quasar runs
(`quasar/emulator/docs/COMPATIBILITY_REPORT.md`): programs within its
documented subsets, and of unmodified macOS applications only the two
Platypus 5.3 binaries of REAL_APPLICATIONS.md §1b. Graphical macOS
applications in general do not run.

## 1. Milestones

They are done in order. Each one ends with tests and a verification record.

| Milestone | Content | Status |
|---|---|---|
| D1 Applications in launchers | `quasar-app-entries`: a freedesktop.org desktop entry for each installed bundle Quasar can run, refreshed by systemd user units; the `quasar-desktop` package | Done (§4) |
| D2 Wayland session | a graphical session in the image: compositor, panel with launcher and task list, notifications, terminal, original theme (dark and light) and branding; boot-tested in QEMU with screenshots | Done (§5) |
| D3 System controls | network (NetworkManager) and audio (PipeWire) controls in the panel; notification of new applications | Done (§6) |
| D4 Settings | QuasarOS Settings, a GTK 4 application in NovaC: appearance, displays, network, sound, applications, about | Done (§7) |
| D5 Files | QuasarOS Files, a GTK 4 file manager in NovaC; opening a `.app` bundle in it runs it with Quasar | Done (§8) |
| D6 Launcher | `quasaros-launcher`, a GTK 4 launcher in NovaC replacing fuzzel: search, macOS applications marked with what Quasar reports, keyboard first (DD-11) | Done (§9) |
| D7 Dock | `quasaros-dock`, a GTK 4 dock in NovaC: pinned and running applications, from the compositor's window list (DD-11) | Done (§10) |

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
  every program Quasar could run was a command-line program. Since AppKit
  (Quasar's APPKIT.md A4–A8), graphical applications run without a
  terminal: DD-12.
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
    this stage. Since D4, QuasarOS Settings opens instead (DD-9), and
    nmtui and pulsemixer are behind its "Advanced" buttons.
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

**DD-9. QuasarOS Settings (D4).**
- **What:** one program, `quasaros-settings`, with six pages:
  - Appearance;
  - Displays (resolution and scale);
  - Network (networking on or off, devices and addresses, saved
    connections up or down);
  - Sound (output, volume, mute);
  - Applications (the bundles Quasar finds; Open; refresh the launcher);
  - About.
- **Toolkit options:**
  1. GTK 4, called directly from NovaC (`extern "C"` declarations and
     `@callconv(c)` callbacks, F-303 and F-307), with a style sheet per
     palette.
  2. A NovaC text interface in a foot window, like nmtui.
  3. fuzzel's dmenu mode: one menu per setting.
- **Chosen:** (1).
  - A window with real controls (switches, sliders, drop-down lists)
    is what the brief's "settings" means. The D3 text tools stay
    available behind "Advanced".
  - The image already has GTK 3's whole stack for waybar. GTK 4 adds five
    packages, about 29 MB: `libgtk-4-1`, `libgtk-4-common`,
    `libgraphene-1.0-0`, `libharfbuzz-subset0` and
    `libcairo-script-interpreter2`.
  - A prototype window rendered in a headless labwc before the work
    started, so the risk was known.
  - **Why not the others:** (2) would rebuild widgets that GTK has, and
    could not show a slider or a drop-down list. (3) cannot show state,
    such as the volume or the addresses.
- **Bindings:** `desktop/gtk/gtk.nc` (in `desktop/settings/` until D5)
  declares the GTK 4, GObject and GLib functions it uses, with their C
  signatures from GTK 4.18's headers.
  - It is written by hand: NovaC's C header import cannot read GObject's
    macros.
  - Every unsafe call is in that module. The window code
    (`desktop/settings/ui.nc`) calls safe wrappers.
  - Each signal handler is a NovaC `extern "C"` function. Widgets carry
    their data as GObject data: the connection's UUID, the output's name.
- **No copies of the system's state:**
  - Each page is filled from the system's own tools, and filled again
    after a change.
  - The window is shown first. The pages are read afterwards, one at a
    time with GTK drawing in between, the page asked for first: reading
    all of them runs about ten programs, which took more than eight
    seconds in the image under QEMU without KVM.
  - Network changes run in the background (`setsid -f nmcli ...`), and the
    page is read again three seconds later.
  - The tools' output is parsed by pure functions
    (`desktop/settings/model.nc`) that the unit tests cover:
    - `nmcli -t`, with its `\:` escapes;
    - the "Sinks:" list of the "Audio" section of `wpctl status`;
    - `wpctl get-volume`;
    - `wlr-randr`'s text output (sizes listed once per refresh rate are
      shown once);
    - `/etc/os-release`, `/proc/cpuinfo` and `/proc/meminfo`.
- **Displays:**
  - "Apply" runs `wlr-randr --output O --mode WxH --scale S` and saves
    the choice in `~/.config/quasaros/displays`, one line per output.
  - The user unit `quasaros-displays.service`, which the session target
    wants, applies the saved choices at each login
    (`quasaros-settings --apply-displays`).
  - The scales offered are 1, 1.25, 1.5, 1.75 and 2.
  - The compositor cancels a change when the outputs changed after
    wlr-randr read them: a change made just before, or the session still
    starting. wlr-randr then asks to try again. Settings does so, up to
    three times, a second apart, and otherwise shows wlr-randr's message.
  - **Alternative:** kanshi, a daemon that applies output profiles. It
    would be one more program in the session for what one command at
    login does.
- **Appearance:** "Dark" and "Light" run `quasaros-theme`. The window
  restyles itself at once: `settings.css` is one more template filled per
  palette, read through the user's appearance link, with GTK's dark
  preference set for the dark appearance.
- **One window:** a GtkApplication with the ID `org.quasaros.Settings`
  that handles its command line. A second start (`--page sound` from the
  panel, for example) hands its arguments to the running window over
  D-Bus, and that window shows and rereads the page. The session has a
  D-Bus session bus (`dbus-user-session`).
- **Entry points:**
  - the panel's network item, and a right click on its volume item;
  - Super+N (Network), Super+A (Sound) and Super+I (Settings);
  - the desktop menu's "Settings", "Network" and "Sound";
  - the launcher (`quasaros-settings.desktop`, with an original icon).
- **Testable without a window:**
  - `--print PAGE` writes what a page shows as text;
  - `--set-display` does what "Apply" does;
  - `tests/settings.sh` runs these against stand-in tools;
  - the image test compares them with the real system, and drives the
    window with keys: every action has a mnemonic (Alt+letter).
- **Package:** `quasaros-settings` is part of `quasaros-session`, which
  now depends on `wlr-randr`; GTK 4 comes through `${shlibs:Depends}`.
  - **Alternative:** a package of its own. The panel and the keys start
    Settings, so the session would have to depend on it, while Settings
    needs the session's appearance files: two packages that need each
    other.
- **Planned, not offered:**
  - choosing a Wi-Fi network (QEMU has no Wi-Fi to test it with; nmtui
    does it, behind "Advanced");
  - display arrangement, rotation and refresh rate;
  - volumes above 100% (the slider stops at 100%, as the panel does);
  - input devices, date and time, users.

**DD-10. QuasarOS Files (D5).**
- **What:** `quasaros-files`, a file manager:
  - a window that lists a folder (name, kind, size, modified), with
    places (Home, Documents, Downloads, Applications, Computer), Back,
    Up, a location entry and a status line;
  - it opens files with the application GLib names for their type, and
    folders in itself;
  - it starts a `.app` bundle (a folder with `Contents/Info.plist`) with
    `quasar run` in a foot window, as the launcher entries do (DD-4);
  - it copies, cuts and pastes, renames, makes folders, moves items to
    the trash, shows hidden files and opens a terminal in the folder.
- **Options:**
  1. A QuasarOS file manager in NovaC on GTK 4, sharing Settings' GTK
     bindings and style sheet (DD-9).
  2. Thunar, Nautilus or PCManFM-Qt from Debian, themed, with a custom
     action for bundles.
  3. A text file manager (such as `mc`) in foot.
- **Chosen:** (1).
  - To every file manager in (2) a `.app` bundle is a folder: double-click
    enters it. Running it instead needs the file manager's own extension
    mechanism (Thunar's custom actions give a menu item, not the default
    action; Nautilus offers scripts in a menu, or extensions in Python),
    and the MIME type
    `inode/directory` cannot tell a bundle from a folder.
  - Nautilus would pull in much of GNOME; Thunar would bring XFCE's
    configuration store (`xfconf`) and GTK 3 theming of its own. (1) adds no
    package: GTK 4 and GIO are already in the image (DD-9).
  - (3) cannot show a bundle's icon or be the session's folder handler
    for other applications.
  - **Cost:** a smaller feature set than (2) (see "Planned" below).
- **Structure:**
  - `desktop/gtk/gtk.nc` (moved from `desktop/settings/`) is the one
    module of unsafe GTK, GLib and GIO calls, shared by Settings and Files.
  - `desktop/files/model.nc` is pure and unit-tested: sorting (folders
    first, then names without regard to ASCII case), sizes ("1.5 kB", SI
    units), name checks, free names for copies ("a (copy).txt",
    "a (copy 2).txt"), paths (`~`, `..`), and the paste plan, which
    refuses to put a folder into itself.
  - `desktop/files/system.nc` reads folders with glibc (`lstat`, `stat`),
    asks GIO for types, descriptions, default applications and the trash
    (`g_file_trash`, the freedesktop.org trash), and runs `cp -a -n` and
    `mv -n` through `GSubprocess`, in the background for the window.
    Copies and moves never overwrite: the window and the command line
    pick a free name instead, and rename refuses a taken name.
  - `desktop/files/ui.nc` is the window: a GtkApplication with the ID
    `org.quasaros.Files`; a second start hands its folder to the running
    window. A GFileMonitor rereads the folder after changes (debounced by
    300 ms).
- **Folders open in Files:** the session's appearance folder (DD-6)
  holds `quasaros-mimeapps.list` with `inode/directory=quasaros-files.desktop`.
  GLib reads `<desktop>-mimeapps.list` from `XDG_CONFIG_DIRS` for each name
  in `XDG_CURRENT_DESKTOP`, which the session sets to `QuasarOS:wlroots`.
  Outside the session nothing changes. A user's own `~/.config/mimeapps.list`
  still takes precedence.
- **Entry points:** Super+E, the desktop menu's "Files", the launcher
  (`quasaros-files.desktop`, with an original icon), and any application
  that asks GLib to open a folder.
- **Testable without a window:** `--list`, `--open`, `--copy`, `--move`,
  `--trash`, `--new-folder` and `--rename` do what the window does
  (quasaros-files(1)). `tests/files.sh` runs them against stand-in `foot`,
  `quasar` and viewer programs; the image test drives the window with keys.
- **Keys:** every button has a mnemonic. Shortcuts are Ctrl+C, Ctrl+X,
  Ctrl+V, Delete, F2, Alt+Left, Alt+Up, Backspace, Alt+Home, F5, Ctrl+L,
  Ctrl+H and Escape. New folder is Alt+F. Ctrl+Shift+N, the usual key,
  is not offered: under the headless test compositor no shortcut with
  two modifiers reached GTK, and whether wtype or GTK was at fault was
  not settled.
- **Package:** part of `quasaros-session`, like Settings (DD-9), for the
  same reason: it needs the session's style sheet and the session needs
  it for folders.
- **Planned, not offered:**
  - browsing, restoring and emptying the trash;
  - a context menu, drag and drop, and the system clipboard (cut and
    copy are inside Files only);
  - search, thumbnails, and progress for a single large copy;
  - icons for bundles from their own `.icns` files;
  - changing appearance while open: the style is read at each start.

**DD-11. QuasarOS launcher and dock (D6, D7). Done.**
- **Why replace parts that work:** fuzzel and waybar's task list show
  every application the same way. Quasar knows more about a bundle than a
  desktop entry can say (runs, does not run and why, version, where it is
  installed), and the brief asks for an original desktop. These are the
  places where QuasarOS-written code adds something (DD-1).
- **What exists in Debian 13:**
  - launchers: fuzzel (today), wofi, tofi, rofi;
  - docks: none for wlroots compositors; a second waybar or yambar
    instance with a task list can stand in;
  - building blocks: `libgtk4-layer-shell0` 1.0.4 (62 KB; GTK 4 windows
    as layer-shell surfaces: panels, docks, overlays) and
    `libwayland-client0`, already installed with GTK;
  - labwc 0.8.3 offers `zwlr_layer_shell_v1`,
    `zwlr_foreign_toplevel_manager_v1` (list, activate, minimise and
    close windows) and `ext_foreign_toplevel_list_v1` (list only), read
    from the binary's protocol names.
- **Launcher options:**
  1. Keep fuzzel, themed (today).
  2. Another Debian launcher (wofi, tofi): same limits as (1).
  3. `quasaros-launcher`, GTK 4 in NovaC, on the shared bindings
     (`desktop/gtk/gtk.nc`), shown as a layer-shell overlay.
- **Recommended for D6:** (3).
  - Applications come from GIO (`g_app_info_get_all`, the same entries
    fuzzel reads), so nothing is lost. Quasar's bundles are joined with
    `quasar list --tsv` and marked "macOS", with their status; bundles
    Quasar cannot run are listed greyed with the reason, instead of being
    left out.
  - Search over name, generic name, keywords and the bundle identifier;
    the most used first (counts kept in `~/.local/state/quasaros`).
  - Opened by Super+Space and the panel's QuasarOS button; Escape or
    clicking elsewhere closes it. One instance (GtkApplication), so a
    second Super+Space closes it.
  - **Cost:** a new package dependency, `libgtk4-layer-shell0`. Without
    it the launcher would be an ordinary window that labwc places and
    decorates. A window rule (`<windowRule identifier=...>` without
    decorations, centred) is the fallback if layer shell misbehaves.
  - fuzzel stays installed until D6's image tests pass, then leaves
    `quasaros-session`'s Depends.
- **Dock options:**
  1. Keep the task list in the top panel (today).
  2. A second waybar at the bottom with `wlr/taskbar` and launcher
     buttons: configuration only, but no pinning, and pinned and running
     applications cannot be merged.
  3. `quasaros-dock`, GTK 4 in NovaC with gtk4-layer-shell for its place
     and `zwlr_foreign_toplevel_manager_v1` for the windows.
- **Recommended for D7:** (3).
  - Pinned applications (a list in `~/.config/quasaros/dock`, edited by
    dragging and by "Pin"/"Unpin" in the launcher, added in D7) and running windows
    are merged by application ID. A click starts, activates or minimises;
    a dot marks running ones; a middle click opens a new window.
  - The top panel keeps its task list until the dock passes its tests;
    then the panel drops it (one place for windows).
  - **Wayland in NovaC:** GTK has no API for other clients' windows, so
    the dock speaks the protocol itself through `libwayland-client` on
    GDK's own connection (`gdk_wayland_display_get_wl_display`):
    `wl_proxy_marshal_flags` (variadic, scalar arguments: supported by
    F-303) and `wl_proxy_add_listener` with `extern "C"` callbacks.
  - **Finding from a probe (2026-12-18):** libwayland needs each
    protocol described as `wl_interface` and `wl_message` tables that
    point at one another. NovaC rejects the address of a static inside a
    static's initialiser (E4082), so the tables cannot be static data
    as wayland-scanner writes them in C. Options:
    a. fill the tables in mutable statics at start-up (unsafe, in one
       module, `desktop/wayland/`), from the protocol's XML transcribed
       by hand — works today;
    b. extend NovaC so that addresses of statics are constant
       expressions (a compiler change with its own decision and tests);
    c. let wayland-scanner generate the C tables and link them — a
       non-NovaC fallback, which the brief allows only when documented.
    **Recommended:** (a) now, (b) proposed to NovaC as a later
    improvement; (c) is not needed.
  - The protocol XML (`wlr-foreign-toplevel-management-unstable-v1`,
    from wlr-protocols; not packaged in Debian 13) has its own copyright
    notice. Its licence is inspected before anything is transcribed, and
    the notice kept with the tables.
- **Application IDs for Quasar's programs:** today every bundle runs in
  foot with the app ID `foot` (launcher entries, `Terminal=true`) or
  `quasaros-application` (Files). The dock could not tell them apart or
  match them to pinned entries. D6 gives each its own
  (`foot --app-id quasar.<identifier>`, the entry's `StartupWMClass`
  likewise), in `quasar-app-entries`, Files and Settings alike.
- **Steps, each ending with tests:**
  - D6a: application list model (GIO entries joined with `quasar list`;
    search, ranking, usage counts) as pure NovaC with unit tests;
    `--list` and `--search` modes testable without a window.
    **Done (2026-12-18):** `desktop/launcher/` (`model.nc` pure,
    `system.nc` GIO and Quasar, `main.nc`), built by `make` but not yet
    installed or packaged. `quasaros-launcher --list`, `--search WORD...`
    and `--launch ID`; without an option it prints its usage (status 2)
    until the window exists. Search scores: name start 100, start of a
    later word in the name 80, inside the name 60, generic name 40 (start
    of a word) or 20, keyword start 30, bundle identifier 10; every word
    must match and the scores add up. Ties go to applications that can
    run, then the most started, then the name. Matching ignores ASCII
    case only. Usage counts are lines "COUNT<TAB>ID" in
    `$XDG_STATE_HOME/quasaros/launcher-uses`, capped at a million,
    rewritten through a temporary file. A bundle without a desktop entry
    starts as Files starts it (app ID `quasaros-application` until D6b).
    Tests: `tests/test_launcher.nc` 60 passed; `tests/launcher.sh` 70
    passed (against stand-in `quasar` and `foot` and entries GIO must hide;
    23 and 12 pass against `/bin/true` and `/bin/false`). The package and
    image tests come with D6c.
  - D6b: the window, layer-shell bindings, keys; app IDs for Quasar's
    programs; harness screenshots.
    **Done (2026-12-18):** `desktop/launcher/ui.nc` (GtkApplication
    `org.quasaros.Launcher`; a second start closes the window) and
    `desktop/gtk/layer.nc` (gtk4-layer-shell 1.0.4, MIT; overlay layer,
    keyboard on demand, namespace `quasaros-launcher`; an ordinary
    window when the compositor lacks the protocol). The window is a
    search field, a list of at most 60 rows (icon, name, generic name or
    the reason it cannot run, a "macOS" tag) and a status line. Keys:
    Up, Down, Page Up/Down (captured before the search field), Enter,
    a click, Escape; it also closes when it stops being the active
    window and after a start. Without a display it exits with status 1
    (GTK's "Failed to open display"). App IDs: one function,
    `desktop.entries.entry.app_id`, gives `quasar.<identifier>` or
    `quasar.app-<name>` (bytes outside `[A-Za-z0-9._-]` become `_`);
    `quasar-app-entries` writes it as `StartupWMClass` (entries keep
    `Terminal=true` for other launchers); Files (which asks `quasar list
    --tsv` for the bundle's identifier, and uses the name's ID for a
    bundle Quasar does not list), Settings' Open button and the
    launcher run `foot --title NAME --app-id ID --hold quasar ...`.
    Settings' Open button now falls back to the bundle's name when it has
    no identifier (it ran `quasar open ''` before). New build
    dependency: `libgtk4-layer-shell-dev` (runtime `libgtk4-layer-shell0`
    comes with the package in D6c). Tests: `test_launcher.nc` 75,
    `launcher.sh` 71, `test_entry.nc` 76, `files.sh` 98, the rest of the
    desktop suite unchanged; all passed. With foot installed in
    `/usr/bin` (as in the harness), the two "without foot" cases are
    skipped, since the tests keep `/usr/bin` on `PATH`. **Harness
    (headless labwc 0.8.3 in the chroot, real `quasar` and the image
    test's Hello.app):** the window opened as a centred overlay with the
    keyboard (typing reached the search field without a click), listed
    Files, Foot (three entries), Hello (macOS) and Settings with their
    icons, searched, closed on Escape, started Hello with Enter (foot
    titled "Hello" printed the program's output), closed after the
    start, and counted it; dark and light were both looked at. The
    first key of the first `wtype` run in the session was lost ("se"
    arrived as "e"); later runs typed every key. This was not traced
    further and is taken to be the virtual keyboard's, not the
    launcher's, since the window already had the keyboard. Not tried in
    the harness: closing by clicking elsewhere (no pointer tool), and
    the app ID as the compositor sees it (D7a lists windows).
  - D6c: session wiring (Super+Space, panel button), package (new
    dependency), package tests, image test (open, type, start the test
    bundle; its foot runs with `--app-id quasar.<identifier>`, checked
    on the process; D7 checks it again in the compositor's window list),
    records. fuzzel removed.
    **Done (2026-12-18):** record in §9.
  - D7a: `desktop/wayland/` (protocol tables built at start-up, the
    toplevel manager), with a test client run under headless labwc that
    lists, activates and closes windows; negative cases (no such
    protocol, a window that goes away during a request).
    **Done (2026-12-18):** the protocol is
    wlr-foreign-toplevel-management-unstable-v1, version 3 (labwc 0.8.3
    offers it). Its XML was taken from Debian's `wlroots` 0.18.2 source
    (checksum checked against the `.dsc` from the same mirror; the
    `.dsc`'s signature was not checked). Its licence is a permissive
    HPND-style notice (copyright 2018 Ilia Bozhinov), kept in full in
    `desktop/wayland/proto.nc`. `ext-foreign-toplevel-list-v1` was not
    used: it lists windows but cannot activate or close them. The
    protocol tables (`wl_interface`, `wl_message`) are built at start-up
    from the XML's names and signatures, option (a), with the core
    interfaces they refer to (`wl_seat`, `wl_surface`, `wl_output`)
    taken from libwayland-client with `dlsym`; no generated C. Requests
    go through `wl_proxy_marshal_array_flags`, so no variadic calls.
    Modules: `toplevels.nc` (the window list, pure: state bits, titles,
    app IDs, matching by number or whole app ID), `proto.nc`,
    `client.nc` (registry, listeners, event loop with `poll`, requests,
    protocol errors). Test client `quasaros-windows` (built, not
    installed): `--list`, `--watch`, `--activate`, `--close`, with
    exit statuses for no match (1), usage (2), no display or no
    protocol (3), several matches (4) and a lost connection (5). New
    build dependency: `libwayland-dev`. Tests: `test_toplevels.nc` 35;
    `windows.sh` 46 (`make test-windows`; its own headless labwc and two
    to four foot windows with set app IDs): lists with app IDs and
    states, activates each window and sees the state move, closes one
    and sees foot exit, sees windows come and go with `--watch`, two
    windows with one app ID refused, a partial app ID not matched, no
    display, a window killed during `--activate` (1, "closed before it
    could be activated") and during `--close` (0), and labwc killed
    during `--watch` (5). The rest of the desktop suite passed
    unchanged. Run against `/bin/true` and `/bin/false` in its place,
    `windows.sh` failed 37 and 40 checks. Not tested end to end: a
    compositor without the protocol (the client's check is unit-tested
    on the global list only; no such compositor is in the chroot).
  - D7b: the dock model (pinned plus running, merging, order) with unit
    tests; the window; harness screenshots.
    **Done (2026-12-18):** `desktop/dock/` (`model.nc` pure,
    `system.nc`, `ui.nc`, `main.nc`, `quasaros-dock.1`), built by `make`
    but not yet installed or packaged. Items: the pinned applications in
    the list's order (an ID no application has is left out, and kept in
    the file), then the other applications with windows, in the order of
    their first window still open. A window joins an application whose
    `StartupWMClass`, or whose file ID without `.desktop`, is its app ID,
    ignoring ASCII case; a bundle without an entry by `quasar.<identifier>`.
    Windows no application stands for share an item per app ID; a window
    without an app ID has its own. A click starts the application; else
    activates the window that was active most recently (shown again if
    minimised; the window list now records when each window became
    active); with the application active, minimises its only window or
    activates the next of several. A middle click starts it again. The
    pinned list is `$XDG_CONFIG_HOME/quasaros/dock`, else the first
    `quasaros/dock` in `$XDG_CONFIG_DIRS` (the system's default, shipped
    in D7c); `--pin`, `--unpin` and the menu write the user's file. The
    window is a layer-shell bar (top layer, bottom edge, auto exclusive
    zone, no keyboard); a right click opens a popover with Open or New
    Window, Keep in Dock or Remove from Dock, and Close Window(s). The
    dock follows the pinned list's folder (GFileMonitor) and the
    installed applications (GAppInfoMonitor). It takes the appearance
    when it starts; a running dock is restarted by `quasaros-theme` once
    it is a session unit (D7c). **Changes from the plan:** the dock reads
    the compositor on a connection of its own, watched with
    `g_unix_fd_add`, not on GDK's: the D7a client is used unchanged, and
    nothing depends on how GDK dispatches its queue. Pinning from the
    launcher and reordering by dragging are not done (planned). Also:
    Files' and Settings' entries name their windows' app IDs
    (`StartupWMClass=org.quasaros.Files`, `org.quasaros.Settings`;
    `session.sh` checks them against the programs); the launcher's
    application list carries each entry's `StartupWMClass`; the
    appearance code the launcher had moved to `desktop/gtk/appearance.nc`
    for both. Tests: `test_dock.nc` 69, `test_toplevels.nc` 39 (4 new),
    `dock.sh` 65 (`make test-windows`; its own labwc, test entries only):
    the pinned list (default, pin, unpin, refused IDs, skipped lines), the
    items (by `StartupWMClass`, by file ID in another case, unknown app
    IDs after the pinned), clicks (start, activate, minimise, show again,
    the window active last, the next window, middle click, nothing to
    start for unknown windows), the window (starts under labwc, is not one
    of the compositor's windows, follows `--unpin`, a second start leaves
    it), and failures (usage, no display, no such item). Run against
    `/bin/true` and `/bin/false` in its place, `dock.sh` failed 54 and 57
    checks. The rest of the desktop suite passed (`session.sh` 75).
    **Harness (headless labwc 0.8.3, the image test's Hello.app):** the
    bar showed Files, Foot, Settings and Hello pinned; Files' window
    joined its item by `StartupWMClass`; `--click` on Hello started it in
    foot as `quasar.org.quasaros.test.hello`, joined to its item; a foot
    window with an unknown app ID came after a separator with a generic
    icon; Files was activated (lit) and minimised by clicks; dark and
    light were both looked at; `--unpin` removed Foot from the running
    dock. A first look showed every button framed, so the active one did
    not stand out; dock buttons are now transparent unless active or
    hovered. Not tried in the harness: clicks and the right-click menu
    with a pointer (no pointer tool; `--click` runs the same model and
    requests), tooltips, and several screens.
  - D7c: session wiring, panel change, packaging, image test (pinned
    bundle starts from the dock; a running window shows and is activated
    and minimised), records.
    **Done (2026-12-18; record in §10):** the user unit
    `quasaros-dock.service` (`PartOf`, `After` and `Requisite`
    `graphical-session.target`, restarted on failure), wanted by
    `quasaros-session.target` and restarted by `quasaros-theme` with the
    panel; the panel's `wlr/taskbar` module and its style are gone; the
    system's pinned list `/etc/xdg/quasaros/dock` (Files, Foot, Settings)
    is a conffile of `quasaros-session`, which installs the program, its
    manual page and the unit (`make install-dock`). An item now also says
    `minimized` when every window it has is minimised (`--items`; the
    button's state for the image test). The image test gained a pointer:
    a USB tablet driven through QMP (`HOST click X Y [BUTTON]`), with
    which it minimises, shows and starts the pinned bundle from the dock
    and opens Files from the dock's menu. Tests: `test_dock.nc` 71,
    `units.sh` 40 (the unit), `session.sh` 81 (no task list, the
    system's pinned list names entries that exist), and the package test
    (the dock's files, the conffile, the dependency, the pinned list from
    a clean environment, `--pin`, `--unpin`, no display).
- **Tests that prove it:** as for D4 and D5: unit tests for the models,
  command-line modes against stand-ins, harness screenshots in the
  chroot, and the QEMU image test driven by keys with pixel checks.
- **Not planned:** a menu of categories (search replaces it), window
  previews in the dock (screencopy), workspaces, notifications or a
  clock in the dock (the panel keeps them).

**DD-12. Graphical macOS applications (Quasar's APPKIT.md A10). Done.**
- **Why:** DD-4 started every bundle in foot. A program that uses AppKit
  opens its own windows on the desktop (GTK 4, Quasar's AD-3); a terminal
  beside it would be empty and closing it would kill the program.
- **How a bundle is known to be graphical — options:**
  1. Info.plist keys (`NSPrincipalClass`, `NSMainNibFile`): optional, and
     programs that build their interfaces in code often have neither.
  2. The executable's load commands: a graphical macOS program loads
     AppKit (or Cocoa, which re-exports it). Quasar reads them without
     loading the program.
  3. Ask Quasar to start the program and see whether a window appears:
     slow and racy.
- **Chosen: (2).** `quasar list --tsv` prints a seventh field, `graphical`
  or `command-line` (APPLICATIONS.md in the Quasar tree); readers accept
  the six-field format of older Quasar versions as command-line.
- **What changes:**
  - entries of graphical bundles say `Terminal=false` and "macOS
    application, run by Quasar";
  - the launcher, Files and Settings start them with `quasar run BUNDLE`
    (or `quasar open`) without foot, and do not ask for foot;
  - AppKit gives its windows DD-11's app ID (`quasar.` and the bundle
    identifier, or `quasar.app-` and the program's file name), so the
    dock matches them to the entry as it matches the terminals of
    command-line applications. For a bundle without an identifier, the
    entry's app ID uses the bundle's name and AppKit's the executable's
    name; they agree when the two names are the same.
- **Limits:** a graphical program's standard output and error go where
  the starting program's go (the user's journal for the launcher and
  dock), not to a terminal.
- **Tests:** `tests/apps` in Quasar (programs loading stub dylibs named
  AppKit and Cocoa); `desktop/tests` (`test_entry`, `test_launcher`, and
  `run.sh` with a bundle whose header loads AppKit); the image test
  starts Quasar's Checklist sample from the launcher and drives it
  (IMAGE.md).

## 3. Code

`desktop/` (`desktop/README.md`).
- **NovaC programs:** `quasar-app-entries` (D1), `quasaros-theme` (D2),
  `quasaros-settings` (D4), `quasaros-files` (D5),
  `quasaros-launcher` (D6) and `quasaros-dock` (D7).
  - They call glibc directly for what NovaC's standard library lacks yet
    (environment, `popen`, `mkdir`, `opendir`, `rename`, `symlink`,
    `readlink`), as the emulator does.
  - `quasaros-settings`, `quasaros-files` and `quasaros-launcher` also
    call GTK 4, GLib and GIO directly, through one shared module,
    `desktop/gtk/gtk.nc` (DD-9, DD-10); the launcher also calls
    gtk4-layer-shell (`desktop/gtk/layer.nc`, DD-11).
  - `desktop/wayland/` calls libwayland-client directly, with the
    toplevel protocol's tables built at start-up (DD-11, D7a);
    `quasaros-dock` (D7) uses it, GTK 4 and gtk4-layer-shell.
  - No C or C++ is used.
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

## 7. D4 verification record

The record below is from 2026-12-15. It covers one run of the package build
(`quasar/packaging/README.md` §4) and one run of the image test
(`docs/IMAGE.md` §5) on the tree as committed with this record.

| Check | Result |
|---|---|
| `desktop/tests/test_settings.nc`: the parsers for nmcli, wpctl and wlr-randr output, the display choices and their file, mode names, the About data; malformed and empty input | 129 passed |
| `desktop/tests/settings.sh`: `quasaros-settings` against stand-in `nmcli`, `wpctl`, `wlr-randr`, `quasar`, `quasaros-theme`, `quasar-app-entries` and `dpkg-query`: every `--print` page, `--set-display` and `--apply-displays` (including wlr-randr's "cancelled" answer and its retries), bad options and arguments, failing programs, a saved mode or output the display no longer has, an unwritable configuration directory, no window without a display | 81 passed |
| `desktop/tests/session.sh`: the panel's, keyboard's and menu's actions now open Settings; its style sheet in both appearances; its desktop entry | 56 passed |
| `desktop/tests/units.sh`: `quasaros-displays.service` | 35 passed |
| Package tests: Settings' program, entry, icon, unit, style sheet, `--print about` and `--print display` in the chroot | part of 90 passed |
| Image, boot 1 (guest checks) | 122 passed |
| Image, boot 2 (guest checks) | 126 passed |
| Image, host-side checks (now also the Settings window's colours) | 39 passed |

**What the image test does** for D4, in both boots:
- checks that the session has the Settings entry and that
  `--print display` matches the kernel's view of the screen
  (`/sys/class/drm`);
- switches the display to a smaller mode with `--set-display`, checks it
  with wlr-randr, switches back, and checks that the choice was saved;
  checks that an impossible mode (7x7) is refused;
- compares `--print network` and `--print sound` with nmcli and wpctl,
  then opens Settings with Super+N and Super+A, uses the Mute button
  twice, and opens nmtui and pulsemixer from the "Advanced" buttons;
- opens Settings on its Applications page and starts the test bundle
  with its Open button;
- checks `--print about` against the installed package version;
- opens Settings with Super+I and dumps the screen.

In boot 1 it presses the Light button and checks that the panel and the
open window turned light. It then saves a smaller display mode for the
next login. Boot 2 checks that `quasaros-displays.service` applied that
mode at login.

The screen dumps were also looked at by eye. They show Settings in dark
and light, the Appearance page with the chosen button in the accent
colour, the panel and window turning light together with "Appearance:
Light." in the status line, and the Applications page listing "Hello"
as "can run".

**Findings.** The first runs found the following, each fixed before the
run above:
- NovaC rejected `T(c ? 1 : 0)` with an internal error. It was fixed in
  NovaC (decision D-097, with tests) and the fixed package used here.
- `pgrep -x quasaros-settings` never matched: the kernel keeps 15
  characters of a process name. The test uses `quasaros-settin`.
- wlr-randr reported "failed to apply configuration" when switching to
  1920x1080: QEMU's standard VGA has 16 MiB of video memory. The test
  uses a smaller mode than the current one.
- wlr-randr sometimes answers "configuration cancelled, please try
  again" while another change is being applied. Settings now tries up to
  three times (DD-9).
- Under TCG, reading every page before drawing took more than eight
  seconds. The window is now shown first, and the pages are filled one
  at a time, the requested page first (DD-9).
- Mute set in boot 1 carried over to boot 2, as WirePlumber keeps it.
  The test unmutes first.
- The volume slider was drawn in GTK's default blue. The style sheet now
  gives it the accent colour.
- `--print display` listed each mode once per refresh rate, and the
  network page called a Wi-Fi device without a connection "no cable".
- The image test's own mistakes: waiting a fixed time for the window
  instead of for its D-Bus name.

**Not tested:**
- clicking with the mouse (the test uses the keyboard: mnemonics and
  shortcuts);
- several displays, and scales other than 1 in the image;
- Wi-Fi, which Settings only shows (connecting to new Wi-Fi networks is
  planned; nmtui does it today);
- a real sound device and microphones.

**Known limits:**
- Settings shows only the network connections NetworkManager already
  has; new ones are made in nmtui.
- Display choices are kept per output name. A display moved to another
  connector gets no saved choice.
- Settings' text is English only.

## 8. D5 verification record

The record below is from 2026-12-18. It covers one run of the package build
(`quasar/packaging/README.md` §4) and one run of the image test
(`docs/IMAGE.md` §5) on the tree as committed with this record. The Debian
13 chroot they ran in was built afresh for this milestone.

| Check | Result |
|---|---|
| `desktop/tests/test_files.nc`: sorting, sizes, kinds, hidden names, bundle names, name checks (empty, `.`, `..`, `/`, NUL, too long), free names for copies, paths (`~`, `.`, `..`, relative), `user-dirs.dirs`, the paste plan (into itself, moves within one folder, taken names) | 113 passed |
| `desktop/tests/files.sh`: `quasaros-files` without a window, with stand-in `foot`, `quasar` and viewer programs and its own `mimeapps.list`: `--list` (sizes, dates, kinds, links, broken links, bundles, hidden files), `--open` (a file with and without a default application, a bundle with and without Quasar or foot), `--copy` and `--move` (free names, into itself, missing sources), `--trash`, `--new-folder` and `--rename` (taken and bad names), bad options and arguments, no window without a display | 95 passed (22 when run against `/bin/true`, so the checks tell a working program from a broken one) |
| `desktop/tests/session.sh`: Super+E and the menu's "Files", the folder default in both appearances, the Files list's colours, the icons' XML, the desktop entry | 67 passed |
| Package tests: Files' program, entry, icons, folder default; GLib's answer for `inode/directory` in the session's environment, and a user's own choice winning; `--list`; no window without a display | part of 106 passed |
| Image, boot 1 (guest checks) | 136 passed |
| Image, boot 2 (guest checks) | 140 passed |
| Image, host-side checks (now also the Files list's colour) | 41 passed |

**What the image test does** for D5, in both boots:
- checks that the session names its desktop `QuasarOS` and that the
  first folder of its `XDG_CONFIG_DIRS` makes Files the default for
  folders;
- lists the test bundle with `--list`, copies it into the user's
  applications folder (Quasar finds the copy), copies it again (the copy
  gets a free name), moves both to the trash and checks the trash, and
  checks that the launcher entry stays for the system's copy;
- opens Files with Super+E and dumps the screen, then goes to a folder
  typed after Ctrl+L, opens the Applications folder with Enter and the
  bundle with Enter, and checks that foot runs `quasar run` on it;
- closes Files with Super+Q.

The screen dumps were also looked at by eye. They show Files at the
empty home folder in dark and light, with the places, the column headings,
the buttons and "This folder is empty." in the status line. The harness
screenshots taken during development (headless labwc in the chroot) also
showed a pasted copy selected, the rename bar with the name's stem
selected, hidden files, and the status messages for opening a file
without an application.

**Findings.** The work found the following, each fixed or settled before
the run above:
- Debian 13's apt verifies repositories with `sqv`, so `gpgv` was missing
  from the rebuilt chroot and the repository tests failed. The chroot's
  package list now names it (`quasar/packaging/README.md`).
- GtkListBox does not take keyboard focus itself; the window now focuses
  the first selected row, else the first row, after each change of
  folder, so the keys work at once.
- Rereading the folder after a paste kept the previous selection; the
  pasted items are now selected.
- The list was drawn in GTK's default grey and the places as heavy
  buttons; `settings.css` now styles both.
- Ctrl+Shift+N never reached the window under the headless test
  compositor, also with GTK's alternative trigger syntax; Alt+F is the
  key instead (DD-10).
- The first package test assumed GLib finds no default for folders
  outside the session. Once installed, Files is registered for
  `inode/directory`, so GLib falls back to it; the test now checks that a
  user's own choice wins instead.
- `files.sh` wrote some expected-output files to the wrong folder after a
  `cd`; the paths are absolute now.

**Not tested:**
- the mouse (the test uses keys);
- copies of large files in the window (the image test copies a bundle
  of a few kilobytes);
- another application asking GLib to open a folder in the image (the
  image has no `gio` command; the package test asks GLib directly);
- folders on other file systems, where `g_file_trash` may refuse and
  Files reports GIO's message.

**Known limits:** the ones under "Planned, not offered" in DD-10. Files'
text is English only.

## 9. D6 verification record

The record below is from 2026-12-18. It covers one run of the package build
(`quasar/packaging/README.md` §4) and one run of the image test
(`docs/IMAGE.md` §5) on the tree as committed with this record (c5667da;
the record itself was added afterwards). The chroot was D5's, with
`libgtk4-layer-shell-dev` added; the harness programs installed for
D6b's screenshots (labwc, grim, wtype, foot and their dependencies) were
purged before the run.

| Check | Result |
|---|---|
| `desktop/tests/test_launcher.nc`: joining entries and bundles, reasons, search scores and order, the usage file, a row's icon and detail line, moving the selection | 75 passed |
| `desktop/tests/launcher.sh`: `quasaros-launcher` without a window, with stand-in `quasar` and `foot` and entries GIO must hide: `--list`, `--search`, `--launch` (native and macOS, with app IDs; applications that cannot run; unknown and hidden IDs; without foot), usage counts (corrupt file, unwritable state), bad options, no window without a display | 71 passed |
| `desktop/tests/test_entry.nc`, `run.sh`, `files.sh` (app IDs, `StartupWMClass`, Files' identifier lookup) | 76, 62, 98 passed |
| `desktop/tests/session.sh`: Super+Space, the panel's button and the menu's "Applications" start the launcher, nothing names fuzzel, the launcher list's colours | 73 passed |
| Package tests: the launcher, its manual page, the `libgtk4-layer-shell0` dependency and no `fuzzel`, `--list` and `--search` against the installed entries, no window without a display | part of 115 passed |
| Image, boot 1 (guest checks) | 140 passed |
| Image, boot 2 (guest checks) | 144 passed |
| Image, host-side checks (now also the launcher's list and selected row) | 45 passed |

**What the image test does** for D6, in both boots: checks that fuzzel is
not installed; opens the launcher with Super+Space, closes it with a
second Super+Space and opens it again; types `hello`, dumps the screen
and presses Enter; checks that foot runs `foot --title Hello --app-id
quasar.org.quasaros.test.hello --hold quasar run
/usr/local/lib/quasar/Applications/Hello.app`, that the launcher has
closed, and that the start was counted (1 after boot 1, 2 after boot 2).
Settings' Open button and Files are checked to start the bundle under the
same app ID.

The launcher's screen dumps were also looked at by eye. They show it
centred below the panel, in dark (boot 1) and light (boot 2), with
`hello` in the search field and one row, Hello, selected, marked
"macOS", with the bundle's icon. The development screenshots in headless
labwc (D6b) also showed the full list, a search with several matches and
the program's output in foot after Enter.

**Findings.** The work found the following, each fixed before the run
above:
- Settings' Open button ran `quasar open ''` for a bundle without an
  identifier; it now opens the bundle by name.
- Bundles started from Files, Settings and the launcher all ran in foot
  with the same app ID; each now has its own (`quasar.<identifier>`).
- The tests of `files.sh` and `launcher.sh` that run without foot failed
  wherever foot is installed in `/usr/bin`, which their `PATH` keeps;
  they are now skipped there, and say so.
- The first package build gave a new lintian warning: a line of
  `quasaros-session`'s description was longer than 80 characters.

**Not checked:** closing the launcher by clicking elsewhere (no pointer
in the tests), the app ID as the compositor reports it (D7a lists the
compositor's windows), and the launcher on a compositor without
wlr-layer-shell.

**Known limits:** no categories (search replaces them), no pinning (D7),
English only.

## 10. D7 verification record

The record below is from 2026-12-18. It covers one run of the package build
(`quasar/packaging/README.md` §4) and one run of the image test
(`docs/IMAGE.md` §5) on the tree as committed with this record (4c52a40;
the record itself was added afterwards). The chroot was D6's; the harness
programs installed for D7's screenshots and pointer tests (labwc, grim,
wtype, foot, wlrctl and their dependencies) were purged before the run.
`make test-windows` (`test_toplevels`, `test_dock`, `windows.sh`,
`dock.sh`; it needs labwc and foot) ran in the chroot before the purge,
on the same code: 39, 71, 46 and 65 passed.

| Check | Result |
|---|---|
| `desktop/tests/test_dock.nc`: the pinned list, matching windows to applications, the items, their flags (now `minimized`), clicks | 71 passed |
| `desktop/tests/test_toplevels.nc` | 39 passed |
| `desktop/tests/units.sh`: the dock's unit (program, `PartOf`, `Restart`, wanted by the session target, `systemd-analyze verify`) | 40 passed |
| `desktop/tests/session.sh`: no task list in either appearance's panel; the system's pinned list names three entries that exist | 81 passed |
| `desktop/tests/theme.sh`: `quasaros-theme` restarts the dock with the panel | 45 passed |
| Package tests: the dock, its manual page, unit and pinned list (a conffile), the `libwayland-client0` dependency, no task list, `--pins` from a clean environment, `--pin` and `--unpin`, status 3 without a display | part of 128 passed |
| Image, boot 1 (guest checks) | 152 passed |
| Image, boot 2 (guest checks) | 156 passed |
| Image, host-side checks (now also the dock's bar and active button) | 49 passed |

**What the image test does** for D7, in both boots, after the launcher
has started Hello: checks that `quasaros-dock.service` is active and the
panel has no task list; pins the bundle with `quasaros-dock --pin`
(boot 2: it is already pinned); checks with `--items` that the dock
lists Files, Foot, Settings and Hello, running and active; dumps the
screen; clicks Hello's button with the pointer (a USB tablet driven
through QMP) and checks that its window is minimised, clicks again and
checks that it is active; closes the window, checks that the dock sees
it go, clicks the pinned button and checks that foot runs `foot --title
Hello --app-id quasar.org.quasaros.test.hello --hold quasar run
/usr/local/lib/quasar/Applications/Hello.app`, as from the launcher;
right-clicks Files' button, dumps the menu, clicks Open and checks that
Files starts.

The dock's screen dumps were also looked at by eye. In dark (boot 1) and
light (boot 2) they show the bar centred at the bottom with Files, Foot,
Settings and Hello, Hello lit with a dot under it, and Hello's window
ending above the bar; the menu dumps show Files' menu (Open, Remove from
Dock) above its button, with the pointer on it.

**Findings.** The recorded run found nothing. During D7c: the dock had no
way to tell a minimised application's state, which the image test needs;
items now carry `minimized`. The image test had no pointer; it now has a
USB tablet, which also leaves a cursor on later dumps, so the test moves
it to the right edge, away from the checked pixels.

**Not checked:** the menu's other entries with a pointer (Remove from
Dock, New Window and Close Windows were only shown in the harness; what
the first two do is checked through `--unpin` and `--click --middle`
in `dock.sh`; closing all of an application's windows is not checked),
tooltips,
several screens, and a compositor without wlr-layer-shell or the
foreign-toplevel protocol.

**Known limits:** no reordering by dragging, no pinning from the
launcher (both planned), no window previews (not planned), English only.
