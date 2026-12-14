# QuasarOS desktop components

The parts of the QuasarOS desktop written for QuasarOS (`docs/DESKTOP.md`
has the plan, its milestones and the decisions). They run on Debian's own
desktop stack and replace none of it.

| Path | What | Milestone |
| --- | --- | --- |
| `entries/` | `quasar-app-entries`: a desktop entry for each installed `.app` bundle Quasar can run (NovaC) | D1 |
| `systemd/` | user units that run it at login and when an applications directory changes; the session's units | D1, D2 |
| `theme/` | `quasaros-theme`: shows and sets the appearance, dark or light (NovaC) | D2 |
| `session/` | the QuasarOS Wayland session: configuration, palettes, window themes, artwork, login screen (`session/README.md`) | D2 |
| `common/` | glibc declarations shared by the programs (`sys.nc`) | D1, D2 |
| `man/` | manual pages | D1, D2 |
| `tests/` | unit tests (`test_entry.nc`, `test_theme.nc`), command tests (`run.sh`, `theme.sh`), session files (`session.sh`), unit-file checks (`units.sh`) | D1, D2 |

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

The tests need a built `quasar` (default: the emulator's build directory).
`desktop-file-validate` (Debian package `desktop-file-utils`) and
`systemd-analyze` are used when installed; without them those checks are
reported as not run. The Debian packages are `quasar-desktop` (the
entries) and `quasaros-session` (the session and `quasaros-theme`), in
`debian/`. `make install` installs both parts; `install-entries` and
`install-session` install one.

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
