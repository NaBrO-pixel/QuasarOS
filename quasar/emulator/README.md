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
  - Phase 2, Mach-O inspection (`quasar inspect`, see
    [docs/MACHO_INSPECTION.md](docs/MACHO_INSPECTION.md)):
    - thin and universal (fat) files, 32- and 64-bit, either byte order;
    - headers, every load command, segments and sections;
    - dependencies, symbols and chained-fixup imports;
    - `.app` bundles with an XML `Info.plist`;
    - malformed files are rejected with exit status 7.
  - Phase 3, the CPU and memory foundation (see
    [docs/CPU_AND_MEMORY.md](docs/CPU_AND_MEMORY.md)):
    - native calls into guest x86_64 code on guest stacks;
    - guest faults returned to the host instead of crashing it;
    - `%gs` for guest thread-local data;
    - trapping of raw Darwin system calls (none translated yet);
    - the guest address space: `__PAGEZERO`, the commpage, regions,
      stacks with guard pages.
  - Phase 4, initial executable loading (`quasar run`, see
    [docs/LOADING.md](docs/LOADING.md)):
    - x86_64 `LC_MAIN` executables and their `@rpath`/`@executable_path`
      dylibs, mapped and linked (dyld-info opcodes and chained fixups);
    - a documented libSystem subset bound to glibc;
    - initializers, `main` with argv/envp/apple, exit status, crash reports;
    - tested by running C programs built in the tests.
  - Phase 5, the early compatibility runtime (see
    [docs/RUNTIME.md](docs/RUNTIME.md)):
    - Darwin errno, file, time, error-message and system-information
      (`sysctl`, `uname`) shims with structure and flag translation;
    - guest threads (pthread mutexes, conditions, rwlocks, once, keys),
      guest signal handlers, `fork`/`wait`;
    - a subset of raw Darwin system calls, including `mmap` through
      Quasar's address space;
    - `quasar deps` reports which provider resolves each import, and
      exits with status 5 when one is missing.
  - Phase 6, initial framework compatibility (see
    [docs/FRAMEWORKS.md](docs/FRAMEWORKS.md)):
    - CoreFoundation: the object model, CFString (with format strings),
      CFNumber, CFBoolean, CFNull, CFData, CFArray, CFDictionary;
    - Foundation's C functions (`NSLog`, user and directory functions,
      ranges, page sizes);
    - CoreGraphics geometry, affine transforms and software bitmap
      contexts;
    - AppKit's `NSBeep`;
    - C headers for exactly these functions in `include/`;
    - the Objective-C runtime requirements investigated
      ([docs/OBJC_RUNTIME.md](docs/OBJC_RUNTIME.md)).
  - Phase 7, the SDK foundation (see [docs/SDK.md](docs/SDK.md)):
    - `make sdk` assembles headers, `.tbd` link stubs generated from
      Quasar's own symbol tables, NovaC bindings, drivers and samples;
    - `quasar-cc` (C) and `quasar-ncc` (NovaC) build x86_64 Mach-O
      programs with LLVM tools only, which then run under `quasar run`;
    - `quasar sdk info | symbols | stubs`;
    - tests that every declaration is provided, that layouts match, and
      that the samples compile, link and run.
  - Phase 8, emulator validation (see [docs/VALIDATION.md](docs/VALIDATION.md)
    and [docs/COMPATIBILITY_REPORT.md](docs/COMPATIBILITY_REPORT.md)):
    - `make validate`: the tests at -O2 and -O0, reproducible builds,
      differential tests against native Linux runs, repeated-run
      stability, Mach-O mutation testing, valgrind, function coverage;
    - the compatibility report: what works, what does not, and what is
      implemented but untested.
- **After Phase 8:** the Objective-C runtime (O1–O7), Foundation (F1–F8)
  and AppKit with a window system (A1–A13) were built and tested with
  programs built by the SDK and with nibs from real applications
  ([docs/FOUNDATION.md](docs/FOUNDATION.md), [docs/APPKIT.md](docs/APPKIT.md)).
- **Unmodified applications (R1–R5):** two Apple-built binaries from
  Platypus 5.3 run unmodified: the command-line tool `platypus_clt`, and
  `ScriptExec`, the small AppKit application it builds around a script
  (its text window, progress bar, droplet and windowless interfaces,
  tested with the offscreen backend). See
  [docs/REAL_APPLICATIONS.md](docs/REAL_APPLICATIONS.md) §1b.
- **Not yet:**
  - Quasar does not run macOS applications in general. The other
    surveyed applications (Platypus itself, Sparkle, Cyberduck, VLC) do
    not load; REAL_APPLICATIONS.md lists what each lacks and the later
    targets.
- **Integration (after Phase 8):** the emulator installs with
  `make install` ([docs/INSTALL.md](docs/INSTALL.md)), and QuasarOS packages
  it for Debian 13 (`../../docs/INTEGRATION.md`). `quasar list` and
  `quasar open` list and run the installed `.app` bundles
  ([docs/APPLICATIONS.md](docs/APPLICATIONS.md)). Running applications still
  needs the work listed in
  [docs/COMPATIBILITY_REPORT.md](docs/COMPATIBILITY_REPORT.md) §6.

## Building

Requirements:
- GNU make.
- A C compiler (`cc`), used as the link driver and for the interop test.
- glibc.
- NovaC's `ncc` from the `dev` branch of https://github.com/NaBrO-pixel/NovaC
  (commit `0af1f0a` or later), built with `make` in that repository.

```bash
make -C quasar/emulator NCC=/path/to/NovaC/build/release-cc/ncc
```

The `make` targets:

| Target | What it does |
|---|---|
| `make` | builds `build/out/quasar` |
| `make test` | unit tests (NovaC), the NovaC/C interop test, the CLI tests, the Mach-O and Objective-C fixture tests, the program tests, the framework tests, the SDK tests and the install tests |
| `make sdk` | assembles the SDK in `build/out/sdk` (docs/SDK.md) |
| `make install PREFIX=/usr/local` | installs `quasar` and the SDK (docs/INSTALL.md); `install-emulator`, `install-sdk` do one each; `DESTDIR` for staging |
| `make validate` | Phase 8 validation (docs/VALIDATION.md); summary in `build/out/validation.txt` |
| `make validate-suite` | differential, stability, robustness and memcheck sections only (after `make test`) |
| `make coverage` | function coverage of the tests with an instrumented build |
| `make sdk-test` | builds C and NovaC programs with the SDK and runs them under `quasar run`; checks stubs, headers and bindings; prints SKIP if tools are missing |
| `make framework-test` | builds C programs against `include/` with clang and ld64.lld and runs them under `quasar run` with Quasar's frameworks; prints SKIP if those tools are missing |
| `make run-test` | builds small Mach-O programs with clang and ld64.lld and runs them under `quasar run`; prints SKIP if those tools are missing |
| `make macho-test` | builds Mach-O fixtures with clang and ld64.lld and compares `quasar inspect` with llvm-objdump and llvm-nm; prints SKIP if those tools are missing |
| `make objc-runtime-test` | builds Objective-C programs with clang and ld64.lld and runs them under `quasar run` (classes, messages, `+load`/`+initialize`, the C runtime functions, threads, unknown selectors); prints SKIP if those tools are missing |
| `make objc-bench` | measures message costs (`BASE=` another quasar to compare with); prints numbers, not a test |
| `make objc-test` | builds Objective-C fixtures with clang and ld64.lld and checks `quasar inspect --objc` against their source and llvm-objdump; prints SKIP if those tools are missing |
| `make repro-check` | builds twice in separate directories and compares the binaries |
| `make clean` | removes `build/out/` |

## Usage

```bash
quasar info
quasar doctor
quasar config
quasar inspect [--symbols] [--arch NAME] PATH
quasar run PATH [ARGS...]
quasar deps PATH
quasar sdk info | symbols LIBRARY | stubs DIR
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
- `quasar inspect PATH`: reports a Mach-O file or the executable of an
  `.app` bundle: format, architectures, header, load commands,
  dependencies, symbol counts, imports and what Quasar does not support.
  `--symbols` lists every symbol; `--arch NAME` shows one slice of a
  universal file. It reads the file only; nothing is loaded or run.
- `quasar run PATH [ARGS...]`: loads and runs an x86_64 Mach-O program
  (or a bundle's executable) within the subset in `docs/LOADING.md`, with
  the given arguments. The exit status is the program's (128 + signal if
  it crashes). A program outside the subset is refused with the reason.
- `quasar sdk`: `info` lists the libraries the SDK links against,
  `symbols LIBRARY` prints one library's symbols, and `stubs DIR` writes
  the `.tbd` link stubs (docs/SDK.md).

Exit statuses:
- 0 success;
- 1 check failed;
- 2 usage;
- 3 configuration;
- 4 I/O;
- 5 unsupported;
- 6 not implemented;
- 7 invalid input (a malformed Mach-O file or bundle);
- 70 internal error.

## Layout

| Path | Contents |
|---|---|
| `core/` | configuration, logging, errors, text helpers, version |
| `system/` | host facts and probes over glibc; read-only file mapping |
| `macho/` | Mach-O format constants, bounds-checked byte access and the parser |
| `loader/` | application bundles; loading and linking Mach-O images; the libSystem subset; program start-up |
| `memory/` | the guest address space: region map and mappings |
| `cpu/` | native guest calls, fault capture, `%gs`, Darwin system-call trap |
| `libraries/` | CoreFoundation (`cf/`), Foundation's C functions, variadic entry points, the framework table |
| `graphics/` | CoreGraphics |
| `cocoa/` | AppKit |
| `include/` | C headers for the implemented framework and libSystem APIs |
| `sdk/` | SDK drivers, NovaC bindings and samples |
| `runtime/` | the process runtime (RUNTIME.md) |
| `cli/` | the `quasar` command |
| `tests/unit/`, `tests/support/` | NovaC unit tests and their assertion helpers |
| `tests/cli/` | CLI tests and configuration fixtures |
| `tests/macho/` | Mach-O fixture tests (fixtures are built, not committed) |
| `tests/run/` | program tests for `quasar run` (programs are built, not committed) |
| `tests/frameworks/` | framework tests: C programs, expected output |
| `tests/sdk/` | SDK tests: programs, expected output |
| `tests/validate/` | validation suite: differential programs, the Mach-O mutation tool, coverage summary |
| `tests/install/` | install tests: layout, modes, the installed drivers and emulator |
| `tests/interop/` | NovaC/C interoperability test (C side: LANGUAGE_DECISIONS.md LD-001) |
| `build/` | build outputs under `build/out/` (not committed) |
| `docs/` | the documents below |

NovaC modules are named after their path from `quasar/`, for example
`emulator.core.config` for `core/config.nc`.

## Documents

| Document | Contents |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | `make install`: what is installed where, and its tests |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Execution strategy (native x86_64), process model, memory layout, module status |
| [docs/CPU_AND_MEMORY.md](docs/CPU_AND_MEMORY.md) | Execution and memory foundation, architecture coverage |
| [docs/MACHO_INSPECTION.md](docs/MACHO_INSPECTION.md) | What `quasar inspect` reads, checks and does not support yet |
| [docs/LOADING.md](docs/LOADING.md) | What `quasar run` loads and refuses, the libSystem subset, start-up, tests |
| [docs/FRAMEWORKS.md](docs/FRAMEWORKS.md) | The CoreFoundation, Foundation, CoreGraphics and AppKit subsets |
| [docs/OBJC_RUNTIME.md](docs/OBJC_RUNTIME.md) | Objective-C runtime requirements, options and recommendation |
| [docs/FOUNDATION.md](docs/FOUNDATION.md) | Plan for the rest of Foundation: decisions and milestones F1–F8 (done) |
| [docs/APPKIT.md](docs/APPKIT.md) | Plan for AppKit and the window system: decisions, owner decisions and milestones A1–A14 (A1–A13 done) |
| [docs/REAL_APPLICATIONS.md](docs/REAL_APPLICATIONS.md) | Running unmodified macOS application binaries: surveys, decisions RD-1–RD-10, milestones R1–R5 and what runs |
| [docs/LANGUAGE_DECISIONS.md](docs/LANGUAGE_DECISIONS.md) | NovaC capabilities as verified, and every non-NovaC component |
| [docs/COMPATIBILITY_PROJECT_RESEARCH.md](docs/COMPATIBILITY_PROJECT_RESEARCH.md) | Darling, PureDarwin, Acidanthera, GNUstep, Cocotron, Apple open source, licences |
| [docs/API_COMPATIBILITY_MATRIX.md](docs/API_COMPATIBILITY_MATRIX.md) | Every investigated API and its status |
| [docs/VALIDATION.md](docs/VALIDATION.md) | How the emulator is validated (Phase 8) |
| [docs/COMPATIBILITY_REPORT.md](docs/COMPATIBILITY_REPORT.md) | What works, what does not, and what is untested |
| [docs/SDK.md](docs/SDK.md) | The SDK: layout, drivers, stubs, headers, bindings, tests |
| [docs/SDK_ARCHITECTURE.md](docs/SDK_ARCHITECTURE.md) | The SDK's original design |
