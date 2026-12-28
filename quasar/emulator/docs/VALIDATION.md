# Validation (Phase 8)

This file describes how the emulator is validated: what is run, what each
check proves, and what it cannot prove. The results are in
COMPATIBILITY_REPORT.md.

```bash
make -C quasar/emulator NCC=/path/to/ncc validate
```

`make validate` runs the steps below in order and stops at the first that
fails. Each step's full output is in `build/out/validate-<step>.log`, and
a summary is collected in `build/out/validation.txt`.

| Step | Target | What it runs |
|---|---|---|
| tests-O2 | `make test` | all automated tests (§2) with the release build |
| tests-O0 | `make OUT=build/out/o0 NCFLAGS=-O0 test` | the same tests with an unoptimised build |
| repro | `make repro-check` | two builds in separate directories, compared byte for byte |
| suite | `make validate-suite` | `tests/validate/run.sh`: differential, stability, robustness and memcheck (§3–5) |
| coverage | `make coverage` | the tests with an instrumented build, then function coverage (§6) |

Tools: `ncc`, `cc`, clang and ld64.lld (LLVM 18), valgrind,
llvm-profdata. Without clang, ld64.lld, valgrind or llvm-profdata, the
sections that need them print SKIP. A skipped section is never counted as
passed.

## 1. Reproducible builds

`make repro-check` builds `quasar` twice, in two output directories, and
compares the binaries with `cmp`. The build embeds no time, path or host
name. The only generated input is the NovaC compiler's version string
(`gen/emulator/buildinfo.nc`), which is the same for both builds.

## 2. Automated tests

`make test` runs the following:

- **Unit tests** (`tests/unit/`, 13 programs): parsing, fixups, exports,
  the address space, guest calls and faults, system-call trapping, the
  runtime's translations, CoreFoundation, CoreGraphics and the SDK tables.
- **Interop test:** NovaC/C calls.
- **CLI tests** (`tests/cli/`): every command, option and exit status.
- **Mach-O fixture tests** (`tests/macho/`): `quasar inspect` compared
  with llvm-objdump and llvm-nm on real files, and damaged files.
- **Program tests** (`tests/run/`): C programs built as Mach-O and run
  under `quasar run`.
- **Framework tests** (`tests/frameworks/`).
- **SDK tests** (`tests/sdk/`).

Each test script compares exit statuses and output with expectations. A
negative case checks that an error is reported with the documented status
and message.

The -O0 run matters. Optimisation can hide undefined behaviour and
mis-compilations, and inlining can hide symbol clashes; at -O0, the code
runs as written. The -O0 run found two compiler defects, which are
fixed in NovaC (LANGUAGE_DECISIONS.md §1, D-094 and D-095).

## 3. Differential tests

`tests/validate/programs/` holds portable C programs:

- `cpu.c`: instruction classes (§4).
- `libc.c`: formatting, conversions, strings, memory, math, the
  environment, errno values and pipes.
- `stdio.c`: `FILE` functions, descriptors, links, `tmpfile`, directories.
- `threads.c`: condition variables (a bounded queue with three producers
  and three consumers), a read-write lock under contention, recursive and
  error-checking mutexes, keys with destructors, `pthread_once`, detached
  threads.

Each program is built twice:

1. natively for Linux with clang;
2. as a Mach-O program with the SDK's `quasar-cc`, at -O0 and -O2, with
   both the classic dyld-info link and `-fixup_chains`.

Each Mach-O build runs under `quasar run`. Its output and exit status
must equal the native run's, byte for byte. The programs avoid output
that legitimately differs between the systems: errno values are printed
as names, and no addresses or process ids are printed.

What this proves: Quasar's loader, symbol binding, calling convention,
argument passing (including variadic calls and `long double`) and the
runtime's translations give the program the same results as a native
build.

What it cannot prove: that the results equal macOS's. Quasar calls glibc
for most of libc, so where glibc and macOS's libc disagree, both runs give
glibc's answer. An example is `printf("%p", NULL)`: glibc prints `(nil)`,
macOS prints `0x0`. Matching macOS needs reference output from a Mac,
which this project does not have (§7).

## 4. CPU execution coverage

Quasar does not emulate instructions: guest x86_64 code runs natively.
CPU validation therefore checks two things:

- that Quasar leaves the processor state a guest needs intact;
- that every class of instructions a compiler emits works in a guest.

`cpu.c` covers:

- integer arithmetic, 64- and 128-bit multiplication, division by
  constants and variables, rotates;
- bit instructions: popcount, leading and trailing zeros, byte swap;
- SSE2 scalar and packed floating point;
- x87 `long double` arithmetic;
- SSE2 integer and packed-double intrinsics;
- AVX2 and AES-NI, used only when CPUID reports them (both runs are on the
  same CPU);
- `cpuid` and `xgetbv`;
- the MXCSR and x87 control words a guest starts with;
- atomics: fetch-add, compare-exchange, exchange, fences;
- 20000-deep recursion on the guest stack;
- jump tables;
- variadic functions mixing integer and floating arguments;
- structures returned in memory;
- stack alignment.

`threads.c` runs guest code on several guest threads at once, each with
its own stack and `%gs` thread data.

Not covered: AVX-512 (the host CPU decides; there is no emulation, and a
missing instruction is a SIGILL crash report), and x87 or SSE exceptions
unmasked by the guest.

## 5. Stability, robustness and memory safety

- **Stability:** each program runs `VALIDATE_RUNS` times (default 25):
  - the differential programs;
  - the threaded, signal, file and system-call programs from
    `tests/run`;
  - the framework programs (with `text`, since APPKIT.md A3) and the
    macOS 11 builds of `tests/appkit`'s `text`, `drawing`, `views` and
    `events` (since A4; `events` driven by its script) and `pasteboard`
    (since A5), and the scripted programs of A6–A8 (`controls`,
    `fields`, `menus`, `scroll`, `tables`, `layout`, `containers`,
    `textview`, `modal`, `panels`, `dragdrop`);
  - the Foundation programs of `tests/foundation` (since FOUNDATION.md
    F8; the macOS 11 build of each);
  - the SDK samples in C, NovaC and (at -O2) Objective-C, with
    `poster.c` and `checklist.m` since APPKIT.md A10 (`checklist` driven
    by its script from a fresh `HOME` each run, since it keeps its items).

  Foundation programs have no native Linux build to compare with, so
  the differential tests do not cover them; `tests/foundation` instead
  checks five builds of each (three deployment targets, -O0, chained
  fixups) against one expected output.

  Every run must give exactly the first run's output and exit status.
  NSLog's date, time and process id are masked, and so are addresses
  (`0x` and 8 or more hexadecimal digits), which Foundation's
  diagnostics print and address-space randomization moves. Quasar's
  notice that it ran a program again with randomization off (the
  kernel had put something where the commpage or `__PAGEZERO` must go)
  depends on that run's layout; it is removed before comparing and the
  number of such runs is printed. Thread interleavings
  differ between runs, so a race in Quasar's thread, mutex or signal code
  would show up as a difference or a hang.
- **Robustness:** every Mach-O file that `make test` built is a fixture:
  executables, dylibs, objects and universal files. `tests/validate/mutate.nc`
  derives `VALIDATE_MUTANTS` damaged copies of each (default 30) by:
  - bit flips;
  - boundary values written to 32- and 64-bit words in the header and
    load commands;
  - truncation;
  - overwritten byte runs.

  `quasar inspect`, `quasar inspect --symbols`, `quasar inspect --objc`
  (since O1) and `quasar deps` run on each copy, with a 20-second limit. Each must end with a defined status:
  - 0: accepted;
  - 4: a dependency could not be read;
  - 5: unsupported;
  - 7: malformed.

  A crash, an abort (a NovaC panic), an internal error (70) or a time-out
  is a failure, and the mutant is kept in `build/out/validate/crashers/`
  with its seed. `quasar run` is not used on mutants, because damaged code
  would run natively.

  Property lists (since FOUNDATION.md F4a) get the same treatment:
  `tests/validate/plistcheck.nc` writes five fixtures (every type in XML
  and in binary, a binary list with 24 levels of shared arrays, the
  OpenStep format, a `.strings` file), and `mutate` derives
  `VALIDATE_MUTANTS` copies of each. `plistcheck` reads each copy with
  every reader, writes what reads in XML and binary, reads that back
  (the same XML each time; binary only when the shared objects would
  write more than 200,000 elements of XML), and converts it to CF objects
  with each mutability option and writes those. A refusal with a reason
  is fine; a crash, a panic, a time-out or a broken round trip fails.

  JSON (since FOUNDATION.md F4b) is checked the same way by
  `tests/validate/jsoncheck.nc`: its four fixtures (an object with every
  kind of value and escape, nested arrays and objects, UTF-16 text, a
  string fragment) are mutated and each
  copy read with fragments allowed; what reads is converted to CF objects
  with each reading option, written compact and pretty with sorted keys,
  and must read back equal. A refusal must name a reason, a line and a
  column.

  PNG and JPEG (since APPKIT.md A2) are checked by
  `tests/validate/imagecheck.nc`: its four fixtures (a 23×17 image with
  and without alpha as PNG, and as JPEG at qualities 0.9 and 0.2) are
  mutated, and each copy is read as `CGImageSourceCreateImageAtIndex`
  reads it (cairo for PNG, gdk-pixbuf for JPEG). No image is fine; an
  image must have a sane size and survive being written as PNG and read
  back at that size.

  Nibs (since APPKIT.md A9b) are checked by `tests/validate/nibcheck.nc`:
  its two fixtures (one window in both containers) and the seven
  committed nibs of `tests/appkit/nibs` are mutated, and each copy read.
  A refusal must have a reason; a graph must have every reference and
  list inside it and survive being written as a NIBArchive file and read
  back (the same dump, and the same file when written again). Since APPKIT.md A9e each nib mutant is also decoded and loaded by
  AppKit (`tests/validate/nibobjects`, then with `--load`): it must load
  or be refused with a reason (status 0 or 1), never crash or hang. In a
  run of 270 mutants (seed 77), 213 were refused by the container
  reader and 57 by the decoder or the loader.
- **Memory checking:** valgrind's memcheck runs:
  - the unit tests that work under it;
  - `quasar inspect --symbols --objc` on every fixture;
  - `quasar inspect --symbols --objc` on mutants of five fixtures and of
    five Objective-C fixtures.
  - `plistcheck` on the property-list fixtures and ten mutants of each;
  - `jsoncheck` on the JSON fixtures and ten mutants of each;
  - `imagecheck` on the PNG and JPEG fixtures and ten mutants of each;
  - `nibcheck` on the nib fixtures and ten mutants of each.

  Any invalid read or write, use of uninitialised memory or invalid free
  is a failure. `test_memory`, `test_cpu` and `test_trap`, and `quasar
  run` and `quasar deps`, map guest memory at fixed addresses (the
  commpage near the top of the user address space, `__PAGEZERO`, guest
  stacks). Valgrind's address-space manager refuses those mappings, so
  they cannot run under it.

  NovaC adds its own memory safety: bounds and overflow checks in
  controlled modules panic instead of corrupting memory. The robustness
  runs count such a panic as a failure.

## 6. Coverage

`make coverage` builds `quasar` and the unit tests with
`-fprofile-generate`. It then runs `make test`; every process writes a
profile. `tests/validate/coverage.sh` merges the profiles and counts, per
emulator directory, the functions with a non-zero counter. IR
instrumentation puts a counter on every path through a function, so a
function that ran has one.

The functions that never ran are listed in
`build/out/cov/profiles/unexecuted.txt`. They are implemented but
untested, and COMPATIBILITY_REPORT.md names the larger groups.

This measures functions, not lines or branches. A function that ran once
on its success path counts as covered.

A process writes its profile at a normal exit. Code that runs only in
processes ending with `_exit` or a fatal signal is not counted: the
seccomp probe's child in `quasar doctor`, and crash reports. Those paths
are checked by the tests' expected output instead.

## 7. Limits of this validation

- **No macOS reference.** Behaviour is checked against:
  - expectations written from Apple's public documentation;
  - Linux native runs (§3).

  It is not checked against a Mac. Programs are built with clang and
  ld64.lld, not Apple's toolchain. Binaries from Xcode may use load
  commands, fixup formats or symbols these do not produce.
- **Small programs only.** No real macOS application has been run (the
  Objective-C runtime and AppKit are missing; COMPATIBILITY_REPORT.md).
- **One host.** The results are from one x86_64 Linux machine and one
  CPU model. `quasar doctor` checks the host features Quasar needs.
- **Fuzzing depth.** The mutation runs are deterministic and modest in
  size. They are a regression check, not a substitute for long
  coverage-guided fuzzing, which is not set up.
