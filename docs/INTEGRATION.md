# QuasarOS integration

The integration stage brings the Quasar emulator into Debian 13 (the
brief's §10). It began after the emulator's Phase 8 validation
(`quasar/emulator/docs/COMPATIBILITY_REPORT.md`). It does not change what
Quasar can run. That is still only small x86_64 command-line Mach-O
programs within the documented subsets.

## 1. Milestones

| Milestone | Content | Status |
|---|---|---|
| I1 Packaging foundation | `make install` for NovaC and the emulator; the `novac` package; the `quasar-emulator`, `quasar-sdk` and `quasar-integration` packages; manual pages; binfmt_misc registration through binfmt-support and systemd-binfmt; built, tested and installed in Debian 13 | Done (`quasar/packaging/README.md` §4) |
| I2 Package repository | an APT repository with signed metadata, so QuasarOS systems install Quasar with `apt` | In progress. The tooling is done and tested with apt (`quasar/packaging/README.md` §5). Publishing needs the owner decisions in §4: the signing key and the location. |
| I3 Application registry | where `.app` bundles are installed; `quasar list` lists them and `quasar open NAME` runs one by name or bundle identifier | Done in the emulator and tested (`quasar/emulator/docs/APPLICATIONS.md`). Applications still run only if they stay within the emulator's subsets. |
| I4 System image | a bootable QuasarOS disk image built with Debian's tools (`config/image/`, `boot/`, `scripts/build-image.sh`) | Done and boot-tested in QEMU, reproducible (`docs/IMAGE.md`). An installer, BIOS boot and Secure Boot are planned (`docs/IMAGE.md` §9). |

The desktop (the brief's §11) follows I1–I4. Its plan, milestones and
decisions are in `docs/DESKTOP.md`. Its packages are `quasar-desktop` and
`quasaros-session`.

## 2. Packages

| Package | Contents | Status |
|---|---|---|
| `novac` (NovaC repository) | `/usr/bin/ncc`, `/usr/lib/novac` | Built and tested (NovaC D-096) |
| `quasar-emulator` | `/usr/bin/quasar` and documentation | Built and tested |
| `quasar-sdk` | `/usr/lib/quasar/sdk`; `/usr/bin/quasar-cc` and `quasar-ncc` | Built and tested |
| `quasar-integration` | `quasar-exec` and the binfmt_misc rule (`quasar/integration/`) | Built and tested |
| `quasar-runtime` | — | **Not created.** Quasar's runtime and frameworks are linked into the `quasar` binary (`quasar/emulator/docs/ARCHITECTURE.md`), so the package would be empty. It will be created when runtime libraries ship on their own, for example for the SDK's planned Linux-native target (`SDK_ARCHITECTURE.md` §3). |
| `quasar-desktop` | `quasar-app-entries` and its systemd user units (`desktop/`, `docs/DESKTOP.md` D1) | Built and tested |
| `quasaros-session` | the QuasarOS Wayland session: configuration and appearances for Debian's labwc, waybar, mako, foot and greetd, with network and sound controls; `quasaros-theme`, Settings, Files and Launcher (`desktop/session/`, `docs/DESKTOP.md` D2, D3) | Built and tested |

The packages need nothing but stock Debian 13:
- `quasar-emulator` depends only on glibc.
- `quasar-sdk` depends on `clang-18` and `lld-18`.
- `quasar-integration` works with Debian's systemd or binfmt-support.
- `quasar-desktop` depends on glibc and `quasar-emulator`.
- `quasaros-session` depends on glibc and Debian 13's desktop packages. It
  configures greetd through a systemd drop-in and its own file in
  `/etc/quasaros`, not by editing greetd's configuration.

None of them replaces or diverts a Debian file. The kernel, glibc, systemd
and dpkg/APT are used as Debian ships them.

## 3. Decisions

**ID-1. How Quasar's package gets NovaC.**
- **Options:**
  1. A `novac` package built from the NovaC repository.
  2. Quasar vendors and builds NovaC itself.
  3. Ship a prebuilt ncc.
- **Choice:** (1). See NovaC D-096.
- **Why:** (2) duplicates the compiler. (3) does not build from source,
  which Debian requires.

**ID-2. Where the Debian source package lives.**
- `dpkg-buildpackage` requires `debian/` at the root of the source tree,
  so it is the top-level `debian/`.
- `debian/rules` only calls `quasar/emulator/Makefile` and
  `quasar/integration/Makefile`. The emulator stays independently
  buildable and testable (`make -C quasar/emulator test`).
- Integration files live in `quasar/integration/`.
- The packaging tests and the chroot build script live in
  `quasar/packaging/`.

**ID-3. How Mach-O executables start directly.**
- **Options:**
  1. binfmt_misc, through systemd-binfmt.
  2. binfmt_misc, through binfmt-support.
  3. Both.
  4. No registration; users type `quasar run`.
- **Choice:** (3). Debian 13 packages already do the same
  (`quasar/integration/README.md`). It works with or without
  binfmt-support.
- **Opt-in:** registration is in its own package, so installing only
  `quasar-emulator` registers nothing.

**ID-4. What the rule matches.**
- Only x86_64 `MH_EXECUTE`, the one file type `quasar run` runs.
- Fat files are left out. Their magic is the Java class file magic, which
  `quasar run` can still be given explicitly.
- No `C` flag (credentials) and no `F` flag.

**ID-5. Archive area.**
- All packages are `non-free`. NovaC's licence is not DFSG-free.
- QuasarOS has no licence yet.
- The packages are for local QuasarOS testing until §4 is decided.

**ID-6. How the repository is generated.**
- **Options:**
  1. `apt-ftparchive` with `gpg`.
  2. `reprepro`.
  3. `aptly`.
- **Choice:** (1). It is in `apt-utils`, part of apt itself, and is
  enough for one suite.
- **Why not the others:** (2) and (3) keep their own databases and add a
  dependency. They would pay off with several suites or with history.

**ID-7. The application registry.**
- **Options:**
  1. A database that an install command updates.
  2. Desktop entries as the registry.
  3. Applications directories scanned on each use, as on macOS.
- **Choice:** (3). Install by copying a bundle in, uninstall by deleting
  it. There is no state to go stale. Desktop entries are generated from it
  (`docs/DESKTOP.md` DD-2).
- **Directories:** the user's `<prefix>/Applications`, then
  `/usr/local/lib/quasar/Applications` (installed by hand), then
  `/usr/lib/quasar/Applications` (installed by packages), configurable with
  the `applications` key. The packages create none of these directories.
  An application package ships its own, and Debian Policy keeps
  `/usr/local` for the administrator.

**ID-8. How the system image is built.**
- **Choice:** mmdebstrap plus a script that assembles a GPT disk image
  booted by systemd-boot, without loop devices.
- **Alternatives considered:** live-build, debos/vmdb2, and
  debian-installer/Calamares. `docs/IMAGE.md` §8 says why each was not
  chosen.

## 4. Owner decisions needed

These are recorded, not decided:

1. **A licence for QuasarOS.** There is none. `debian/copyright` states
   that no licence has been granted.
2. **NovaC's licence for compiled programs** (NovaC Q-01). It decides the
   terms of every Quasar binary.
3. **A maintainer name and address for the packages.** Both `debian/control`
   files use `.invalid` placeholder addresses.
4. **Where packages and images are published, and the key that signs
   the repository and the image checksums** (I2, I4). `make-repo.sh` takes the key as `SIGNING_KEY`, and
   no key is stored in this repository. Whether `Release` should carry a
   `Valid-Until` date, which makes clients reject stale metadata, is part
   of this decision.

## 5. Building

See `quasar/packaging/README.md`.
