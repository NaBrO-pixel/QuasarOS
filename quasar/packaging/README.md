# Quasar Debian packages

How the QuasarOS packages of Quasar are built, tested and published. The
decisions behind them are in `../../docs/INTEGRATION.md`.

## 1. Packages

| Package | Arch | Built from | Installs |
|---|---|---|---|
| `novac` | amd64 | NovaC repository, `debian/` | `/usr/bin/ncc`, `/usr/lib/novac/{core,alloc,std}`, `ncc(1)` |
| `quasar-emulator` | amd64 | this repository, `debian/` | `/usr/bin/quasar`, `quasar(1)` |
| `quasar-sdk` | all | this repository | `/usr/lib/quasar/sdk`, `/usr/bin/quasar-cc` and `quasar-ncc` (links), `quasar-cc(1)`, `quasar-ncc(1)` |
| `quasar-integration` | all | this repository | `/usr/libexec/quasar/quasar-exec`, `/usr/lib/binfmt.d/quasar-macho.conf`, `/usr/share/binfmts/quasar-macho` |
| `quasar-desktop` | amd64 | this repository, `desktop/` | `/usr/bin/quasar-app-entries`, `quasar-app-entries(1)`, the user units `quasar-app-entries.{service,path}` in `/usr/lib/systemd/user` (enabled for all users) |
| `quasaros-session` | amd64 | this repository, `desktop/` | the QuasarOS Wayland session: `/usr/bin/quasaros-session`, `/usr/bin/quasaros-theme`, `/usr/libexec/quasaros`, `/usr/share/quasaros` (both appearances, artwork), the window themes `/usr/share/themes/QuasarOS-{Dark,Light}`, the session entry `/usr/share/wayland-sessions/quasaros.desktop`, the user units `quasaros-*` in `/usr/lib/systemd/user`, the login configuration `/etc/quasaros/greetd.toml` (a conffile) and the drop-in `greetd.service.d/quasaros.conf`, two manual pages |

Each amd64 package also gets a `-dbgsym` package.

- **Debug symbols:**
  - `quasar` is built with `-g` (line tables).
  - `dh_dwz` is skipped, because dwz 0.15 does not read the DWARF 5
    `.debug_addr` section that ncc emits.
- **Dependencies:**
  - `quasar-sdk` depends on `clang-18` and `lld-18`.
  - `quasar-ncc` also needs `novac`, which is suggested, not required.
  - `quasaros-session` depends on the Debian programs it configures
    (`labwc`, `waybar`, `mako-notifier`, `foot`, `swaybg`,
    `greetd`, `tuigreet`), `fonts-dejavu-core`, `librsvg2-common` (SVG
    wallpaper), `dbus-user-session` and `libpam-systemd`, and on the
    sound stack the panel controls (`wireplumber`, which brings PipeWire,
    `pipewire-pulse` and `pulsemixer`), and on `wlr-randr`, which
    QuasarOS Settings uses for the displays. Settings is built with GTK 4
    (`libgtk-4-dev` in Build-Depends), whose libraries come through
    `${shlibs:Depends}`, as is QuasarOS Files. Files starts bundles
    with `quasar-emulator`, which comes with the recommended
    `quasar-desktop`; without it, Files says so. It recommends `network-manager`: the panel's
    network module reads the kernel's link state, so it works with any
    network manager, but Settings' Network page and nmtui need
    NetworkManager.
- **Manual pages:** written by hand, in the emulator's `docs/man/` and in
  NovaC's `docs/ncc.1`. The install tests check that they name every
  command and option of the programs' `--help`.

## 2. Building

On Debian 13 with the build dependencies installed, from each
repository's root:

```bash
dpkg-buildpackage -b -uc -us
```

`novac` must be installed before Quasar's package is built. Each build
runs its repository's test suite. `DEB_BUILD_OPTIONS=nocheck` skips it.

`build-in-chroot.sh CHROOT NOVAC_SRC [OUTDIR]` does the whole sequence in
a Debian 13 chroot, as root:
1. Builds `novac` and installs it.
2. Builds the Quasar packages.
3. Runs lintian.
4. Mounts binfmt_misc and runs the package tests (§3).
5. Runs the repository tests (§5).

Logs and `.deb` files go to OUTDIR, by default `build/packages`, which is
not committed.

The chroot was made with:
```bash
debootstrap --variant=minbase --include=ca-certificates trixie CHROOT http://deb.debian.org/debian
```
Then these were installed in it:
- `build-essential`
- `debhelper`
- `llvm-18-dev`, `llvm-18`, `clang-18`, `lld-18`, `libclang-rt-18-dev`
- `python3`
- `unicode-data` (the Unicode Character Database; Quasar's Unicode tables
  are generated from it at build time, LANGUAGE_DECISIONS.md LD-007)
- `lintian`
- `binfmt-support`
- `systemd` (for `systemd-binfmt`; it is not booted)
- `apt-utils`
- `gnupg` and `gpgv` (Debian 13's apt verifies with `sqv`, so `gpgv` is not pulled in)

## 3. Package tests

`tests/installed.sh DEBDIR` runs in the Debian 13 system, as root. Run it
only in a disposable system. `/proc` and `/dev` must be mounted. It
checks:

1. That `dpkg` refuses to configure `quasar-sdk` while `quasar-emulator`
   is missing.
2. That the five packages install with `apt-get`.
3. `quasar version` and `quasar doctor`, which must report a usable host.
4. That `/usr/bin/quasar-cc` and `/usr/bin/quasar-ncc` build the SDK's C
   and NovaC samples, and that the installed `quasar` runs them.
5. That `quasar list` and `quasar open` find bundles in the user's,
   `/usr/local` and `/usr/lib` applications directories, and that
   `quasar-app-entries` writes desktop entries for them that start
   `/usr/bin/quasar`, pass `desktop-file-validate` and are removed with
   the bundles.
6. That the `quasar-desktop` user units are installed and enabled for all
   users (`/etc/systemd/user/default.target.wants`).
7. That `quasaros-session` installs its programs, both appearances, the
   window themes, the session entry, the login configuration (as a
   conffile) and the greetd drop-in, that its dependencies (among them
   `wpctl`, `pulsemixer`, `pipewire-pulse` and `wlr-randr`) are
   installed, and that the installed `quasaros-theme` finds its data and
   sets a user's appearance. Also that QuasarOS Settings, its launcher
   entry, icon, style sheets and display unit are installed, that
   `--print about` reports the package's version, and that without a
   Wayland session `--print display` fails with status 3 and the window
   does not open. And that QuasarOS Files, its launcher entry, icons and
   the folder default in both appearances are installed, that GLib (where
   `gio` is installed) opens folders with Files in the session's
   environment and that a user's own choice in `~/.config/mimeapps.list`
   wins, that `--list` lists a folder, and that
   the window does not open without a display. And that QuasarOS
   Launcher and its manual page are installed, that the package depends
   on `libgtk4-layer-shell0` and no longer on `fuzzel`, that `--list`
   and `--search` find the installed Settings and Files entries, and that
   the window does not open without a display. And that QuasarOS Dock,
   its manual page, its user unit (wanted by the session target) and the
   system's pinned list (a conffile) are installed, that the package
   depends on `libwayland-client0`, that the panel has no task list, that
   `--pins` reads the system's list, `--pin` and `--unpin` write the
   user's, and that `--items` fails with status 3 without a display.
8. With binfmt-support, binfmt_misc mounted:
   - the postinst registered `quasar-macho` with the right interpreter;
   - `./hello Ada` starts directly;
   - with systemd's tools installed, `systemd-binfmt` registers the same
     rule from the `binfmt.d` file, and the program starts with it;
   - after `apt-get remove quasar-integration`, the rule is gone and the
     program no longer starts.
9. That after `apt-get purge` of all five, none of their files or
   directories remain, including binfmt-support's state in
   `/var/lib/binfmts`.

## 4. Verification record

The record below is from 2026-12-18.

**Environment:** a Debian 13 (trixie) minbase chroot on an x86_64 Linux
6.18 host, with LLVM 18.1.8, debhelper 13.24.2, lintian 2.122 and
systemd 257.

**Run:** one run of `build-in-chroot.sh` on both repositories' trees as
committed with this record.

| Step | Result |
|---|---|
| `novac` build: unit tests | 4479 checks passed |
| `novac` build: test programs (sanitizers) | 518 passed, 0 failed. Skipped: aarch64 and riscv64 (no cross toolchains or QEMU in the chroot), x86_64-novaris (no LibNovaC) |
| `novac` build: install tests | 12 passed |
| Quasar build: emulator unit tests | 963 checks in 16 programs, all passed |
| Quasar build: interop, CLI, Mach-O, Objective-C (`tests/objc`, `runtime.sh`), program, application, framework, SDK tests | 1, 86, 49, 246, 69, 54, 35, 17, 145 passed (`runtime.sh` has 70 since `missing.m` was added after this run; that run is in docs/OBJC_RUNTIME.md §7.5, O7) |
| Quasar build: install tests | 25 passed |
| Quasar build: integration tests | 27 passed; the 3 checks of the live registration were skipped (binfmt_misc's register file was not writable in this run's chroot); the package tests below make them |
| Quasar build: desktop tests | `test_entry` 76, `test_theme` 37, `test_settings` 129, `test_files` 113, `test_launcher` 75, `test_toplevels` 39, `test_dock` 71, `run.sh` 62 (with `desktop-file-validate`), `theme.sh` 45, `session.sh` 81, `units.sh` 40, `settings.sh` 81, `files.sh` 98, `launcher.sh` 71 passed |
| Package tests (§3) | 128 passed, 0 failed, none skipped (including the registry and desktop entries with bundles in the user's, `/usr/local` and `/usr/lib` directories, the session package with its sound dependencies, QuasarOS Settings, QuasarOS Files with GLib's folder default, QuasarOS Launcher, QuasarOS Dock, and the live binfmt_misc registration) |
| Repository tests (§5) | 29 passed, 0 failed |

Lintian reports only errors of one kind, in every package: `bogus-mail-host`,
for the Maintainer, Changed-By and changelog fields. These are the
`.invalid` placeholder addresses, which need an owner decision
(`../../docs/INTEGRATION.md` §4). It reports no warnings.

## 5. APT repository

`repo/make-repo.sh DEBDIR REPODIR` builds a signed APT repository from the
`.deb` files in DEBDIR. `-dbgsym` packages are left out.

- **Layout:** Debian's.
  - `pool/<component>/<letter>/<source>/` holds the packages.
  - `dists/<suite>/<component>/binary-<arch>/Packages{,.gz}` lists them.
  - `dists/<suite>/Release` carries the hashes of every index.
  - `InRelease` (clear-signed) and `Release.gpg` (detached) sign it.
- **Tools:** `apt-ftparchive` (from `apt-utils`) and `gpg`.
- **Defaults:**
  - suite `trixie`;
  - component `non-free`;
  - architectures `amd64` (with the `all` packages);
  - Origin and Label `QuasarOS`.
- **Signing key:** `SIGNING_KEY` names the key's fingerprint, and
  `GNUPGHOME` selects the keyring. The script refuses to run without the
  key, with a key it cannot find, or into an existing directory.

No signing key is in this repository, and none is chosen. The key, where
the repository is served, and whether Release gets a `Valid-Until` date
are owner decisions (`../../docs/INTEGRATION.md` §4). A client would use:

```
Types: deb
URIs: <where the repository is served>
Suites: trixie
Components: non-free
Signed-By: /usr/share/keyrings/<the QuasarOS archive key>.gpg
```

`repo/test.sh DEBDIR` checks the script with apt, in a disposable Debian 13
system, as root. It uses throw-away ed25519 keys in a temporary
directory, and only its own repository as an apt source. It checks:
1. The script's three refusals.
2. The layout.
3. That InRelease and Release.gpg verify with `gpgv` against the key, and
   not against another key.
4. That `apt-get update` accepts the repository with `Signed-By` naming
   the key.
5. That `apt-cache policy` offers the packages from it, and that
   `quasar-integration` and `quasar-emulator` install from it and are
   purged afterwards.
6. That `apt-get update` fails in each of these cases:

| Case | apt's error |
|---|---|
| a Packages file changed after signing | `Hash Sum mismatch` |
| `Signed-By` naming another key | `Missing key …`, `is not signed` |
| no InRelease or Release.gpg | `is not signed` |

Debian 13's apt verifies signatures with Sequoia's `sqv`. The ed25519
test keys are accepted by its policy.

## 6. Not covered

- **Real systems:**
  - The packages have not been installed on a booted Debian 13 system.
    `systemd-binfmt` was run directly, not as `systemd-binfmt.service` at
    boot.
  - The postinst's systemd branch, taken when systemd is running and
    binfmt-support is not installed, has not run.
- **Upgrades:** there is only one version, so upgrades are not tested.
- **Architectures:** only amd64 is built. arm64 is not, because Quasar
  runs x86_64 guest code natively.
- **Repository serving:** the repository was tested through a `file:` URI.
  No HTTP server or published location was tested.
