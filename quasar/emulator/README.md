# Quasar emulator

Quasar is the macOS application compatibility layer for QuasarOS. This
directory holds all of its code. It builds and tests on its own, without
the rest of QuasarOS.

## Status

- **Done:**
  - Phase 0, research and architecture (see the documents below).
  - Phase 1, the independent foundation:
    - a build system;
    - the `quasar` command, written in NovaC and linked against glibc;
    - logging, error handling and configuration;
    - host probes for the planned execution strategy;
    - unit, CLI and NovaC/C interoperability tests.
- **Not yet:**
  - Quasar cannot inspect, load or run any macOS program yet.
  - No macOS API is implemented (see `docs/API_COMPATIBILITY_MATRIX.md`).
  - `quasar inspect`, `run`, `list` and `sdk` exit with status 6 and say
    which phase will implement them.
- **Next:** Phase 2, the Mach-O inspection utility (`quasar inspect`).

## Building

Requirements:
- GNU make.
- A C compiler (`cc`), used as the link driver and for the interop test.
- glibc.
- NovaC's `ncc` from the `dev` branch of https://github.com/NaBrO-pixel/NovaC
  (commit `d1025d0` or later), built with `make` in that repository.

```bash
make -C quasar/emulator NCC=/path/to/NovaC/build/release-cc/ncc
```

The `make` targets:

| Target | What it does |
|---|---|
| `make` | builds `build/out/quasar` |
| `make test` | unit tests (NovaC), the NovaC/C interop test and the CLI tests |
| `make repro-check` | builds twice in separate directories and compares the binaries |
| `make clean` | removes `build/out/` |

## Usage

```bash
quasar info
quasar doctor
quasar config
quasar --config FILE --log-level debug info
```

- `quasar info`: version, the NovaC compiler used, host data and the
  status of each subsystem.
- `quasar doctor`: checks this host's support for native x86_64 execution:
  - the image base and commpage mappings;
  - `__PAGEZERO` reservation;
  - seccomp trapping of a real Darwin-numbered syscall;
  - Syscall User Dispatch;
  - `%gs`;
  - `dlopen`.

  It exits with status 1 if a required check fails.
- `quasar config`: the effective configuration, and where each value came
  from.

Exit statuses:
- 0 success;
- 1 check failed;
- 2 usage;
- 3 configuration;
- 4 I/O;
- 5 unsupported;
- 6 not implemented;
- 70 internal error.

## Layout

| Path | Contents |
|---|---|
| `core/` | configuration, logging, errors, text helpers, version |
| `system/` | host facts and probes over glibc |
| `cli/` | the `quasar` command |
| `tests/unit/`, `tests/support/` | NovaC unit tests and their assertion helpers |
| `tests/cli/` | CLI tests and configuration fixtures |
| `tests/interop/` | NovaC/C interoperability test (C side: LANGUAGE_DECISIONS.md LD-001) |
| `build/` | build outputs under `build/out/` (not committed) |
| `docs/` | the documents below |

NovaC modules are named after their path from `quasar/`, for example
`emulator.core.config` for `core/config.nc`.

## Documents

| Document | Contents |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Execution strategy (native x86_64), process model, memory layout, module status |
| [docs/LANGUAGE_DECISIONS.md](docs/LANGUAGE_DECISIONS.md) | NovaC capabilities as verified, and every non-NovaC component |
| [docs/COMPATIBILITY_PROJECT_RESEARCH.md](docs/COMPATIBILITY_PROJECT_RESEARCH.md) | Darling, PureDarwin, Acidanthera, GNUstep, Cocotron, Apple open source, licences |
| [docs/API_COMPATIBILITY_MATRIX.md](docs/API_COMPATIBILITY_MATRIX.md) | Every investigated API and its status |
| [docs/SDK_ARCHITECTURE.md](docs/SDK_ARCHITECTURE.md) | Planned developer SDK |
