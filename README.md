# QuasarOS

QuasarOS is a planned Debian-based Linux distribution. Quasar, its macOS
application compatibility layer, is being built first, as an independent
project.

| Path | Contents | Status |
|---|---|---|
| [quasar/emulator/](quasar/emulator/) | The Quasar emulator, self-contained | In development (see its README) |

The distribution, desktop and Debian packaging belong to the QuasarOS
integration stage, which follows the emulator's Phase 8 validation and has not
begun. Their directories (`boot/`, `debian/`,
`desktop/`, ...) will be created when they first get content.

Quasar cannot run macOS applications yet. It runs small x86_64 Mach-O
programs within a documented subset of libSystem and of the C APIs of
CoreFoundation, Foundation, CoreGraphics and AppKit
([quasar/emulator/docs/LOADING.md](quasar/emulator/docs/LOADING.md),
[quasar/emulator/docs/FRAMEWORKS.md](quasar/emulator/docs/FRAMEWORKS.md)).
An SDK builds such programs from C or NovaC
([quasar/emulator/docs/SDK.md](quasar/emulator/docs/SDK.md)). What works and
what does not is in the Phase 8
[compatibility report](quasar/emulator/docs/COMPATIBILITY_REPORT.md).
