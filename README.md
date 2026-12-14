# QuasarOS

QuasarOS is a planned Debian-based Linux distribution. Quasar, its macOS
application compatibility layer, is being built first, as an independent
project.

| Path | Contents | Status |
|---|---|---|
| [quasar/emulator/](quasar/emulator/) | The Quasar emulator, self-contained | Phases 0–8 complete (see its README) |
| [quasar/integration/](quasar/integration/) | binfmt_misc registration: x86_64 Mach-O executables start with Quasar | Integration milestone I1 |
| [quasar/packaging/](quasar/packaging/) | Building and testing the Debian packages in Debian 13 | Integration milestone I1 |
| [debian/](debian/) | Debian source package: `quasar-emulator`, `quasar-sdk`, `quasar-integration` | Integration milestone I1 |
| [docs/INTEGRATION.md](docs/INTEGRATION.md) | The integration stage: milestones, packages, decisions, open owner decisions | — |

The integration stage has begun ([docs/INTEGRATION.md](docs/INTEGRATION.md)).
Its first milestone packages the emulator, its SDK and the binfmt_misc
integration for Debian 13. The packages are built, tested and installed in
a Debian 13 system. The application registry is done: `quasar list` shows
the installed `.app` bundles and `quasar open NAME` runs one
([quasar/emulator/docs/APPLICATIONS.md](quasar/emulator/docs/APPLICATIONS.md)).
Not yet done:
- publishing the APT repository (the tooling is done; the signing key and
  location are owner decisions);
- the system image;
- the desktop.

Their directories (`boot/`, `config/`, `desktop/`, ...) will be created when
they first get content. QuasarOS has no licence yet. That decision, and
others, are listed in [docs/INTEGRATION.md](docs/INTEGRATION.md) §4.

Quasar cannot run macOS applications yet. It runs small x86_64 Mach-O
programs within a documented subset of libSystem and of the C APIs of
CoreFoundation, Foundation, CoreGraphics and AppKit
([quasar/emulator/docs/LOADING.md](quasar/emulator/docs/LOADING.md),
[quasar/emulator/docs/FRAMEWORKS.md](quasar/emulator/docs/FRAMEWORKS.md)).
An SDK builds such programs from C or NovaC
([quasar/emulator/docs/SDK.md](quasar/emulator/docs/SDK.md)). What works and
what does not is in the Phase 8
[compatibility report](quasar/emulator/docs/COMPATIBILITY_REPORT.md).
