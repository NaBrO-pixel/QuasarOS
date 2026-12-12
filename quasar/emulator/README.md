# Quasar emulator

Quasar is the macOS application compatibility layer for QuasarOS. This
directory holds all of its code. It builds and tests on its own, without
the rest of QuasarOS.

**Status:** Phase 0 (research and architecture) is complete.
- Quasar cannot run any macOS program yet.
- No macOS API is implemented.

## Documents

| Document | Contents |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Execution strategy (native x86_64), process model, memory layout, module status |
| [docs/LANGUAGE_DECISIONS.md](docs/LANGUAGE_DECISIONS.md) | NovaC capabilities as verified, and every non-NovaC component |
| [docs/COMPATIBILITY_PROJECT_RESEARCH.md](docs/COMPATIBILITY_PROJECT_RESEARCH.md) | Darling, PureDarwin, Acidanthera, GNUstep, Cocotron, Apple open source, licences |
| [docs/API_COMPATIBILITY_MATRIX.md](docs/API_COMPATIBILITY_MATRIX.md) | Every investigated API and its status |
| [docs/SDK_ARCHITECTURE.md](docs/SDK_ARCHITECTURE.md) | Planned developer SDK |
