# QuasarOS

QuasarOS is a planned Debian-based Linux distribution. Quasar, its macOS
application compatibility layer, is being built first, as an independent
project.

| Path | Contents | Status |
|---|---|---|
| [quasar/emulator/](quasar/emulator/) | The Quasar emulator, self-contained | Phases 0–8 complete (see its README) |
| [quasar/integration/](quasar/integration/) | binfmt_misc registration: x86_64 Mach-O executables start with Quasar | Integration milestone I1 |
| [quasar/packaging/](quasar/packaging/) | Building and testing the Debian packages in Debian 13 | Integration milestone I1 |
| [debian/](debian/) | Debian source package: `quasar-emulator`, `quasar-sdk`, `quasar-integration`, `quasar-desktop`, `quasaros-session` | Integration milestone I1, desktop milestones D1 to D3 |
| [desktop/](desktop/) | QuasarOS desktop components: `quasar-app-entries` puts installed `.app` bundles in desktop launchers; the QuasarOS Wayland session with dark and light appearances, network and sound controls | Desktop milestones D1 to D3 |
| [config/image/](config/image/), [boot/](boot/) | The disk image's definition: packages, settings, added files, boot loader configuration | Integration milestone I4 |
| [scripts/](scripts/) | `build-image.sh` (builds the disk image) and `image-in-chroot.sh` (builds and boot-tests it in a Debian 13 chroot) | Integration milestone I4 |
| [tests/image/](tests/image/) | Image tests: refusals, and two boots in QEMU checked from the inside | Integration milestone I4 |
| [docs/IMAGE.md](docs/IMAGE.md) | The disk image: contents, layout, first boot, tests, reproducibility | — |
| [docs/INTEGRATION.md](docs/INTEGRATION.md) | The integration stage: milestones, packages, decisions, open owner decisions | — |
| [docs/DESKTOP.md](docs/DESKTOP.md) | The desktop stage: milestones, decisions, verification | — |

The integration stage has begun ([docs/INTEGRATION.md](docs/INTEGRATION.md)).
Its first milestone packages the emulator, its SDK and the binfmt_misc
integration for Debian 13. The packages are built, tested and installed in
a Debian 13 system. The application registry is done: `quasar list` shows
the installed `.app` bundles and `quasar open NAME` runs one
([quasar/emulator/docs/APPLICATIONS.md](quasar/emulator/docs/APPLICATIONS.md)).
A bootable QuasarOS disk image (Debian 13 with Quasar, UEFI) is built
reproducibly and boot-tested in QEMU ([docs/IMAGE.md](docs/IMAGE.md)).
The desktop stage is done ([docs/DESKTOP.md](docs/DESKTOP.md), D1–D7): installed
bundles that Quasar can run appear in desktop launchers as desktop entries,
and the image boots to a login screen and a QuasarOS Wayland session
(compositor, panel, notifications, terminal, dark and light appearances,
network and volume controls, a notice when an application is installed)
built from Debian's own components, with QuasarOS's own programs, written
in NovaC: Settings (appearance, displays, network, sound, applications),
Files (a file manager that starts `.app` bundles with Quasar), Launcher
and Dock.
Not yet done:
- publishing the APT repository and images (the tooling is done; the
  signing key and location are owner decisions);
- an installer;

Other directories of the planned layout (`packages/`, `tools/`,
...) will be created when they first get content. QuasarOS has no licence yet. That decision, and
others, are listed in [docs/INTEGRATION.md](docs/INTEGRATION.md) §4.

Quasar does not run macOS applications in general. Two unmodified
binaries from Platypus 5.3 run, the command-line tool `platypus_clt` and
the small AppKit application it builds (tested offscreen;
[quasar/emulator/docs/REAL_APPLICATIONS.md](quasar/emulator/docs/REAL_APPLICATIONS.md)
§1b). Otherwise it runs x86_64 Mach-O programs within a documented subset
of libSystem, the Objective-C runtime and the APIs of CoreFoundation,
Foundation, CoreGraphics and AppKit
([quasar/emulator/docs/LOADING.md](quasar/emulator/docs/LOADING.md),
[quasar/emulator/docs/FRAMEWORKS.md](quasar/emulator/docs/FRAMEWORKS.md)).
An SDK builds such programs from C or NovaC
([quasar/emulator/docs/SDK.md](quasar/emulator/docs/SDK.md)). What works and
what does not is in the Phase 8
[compatibility report](quasar/emulator/docs/COMPATIBILITY_REPORT.md).
