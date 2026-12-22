# Language decisions

Policy: NovaC first. C or C++ is used only when NovaC lacks a specific
capability, and every such use is recorded here. Working fallbacks are
migrated only when that brings a measurable benefit and the same tests pass.

## 1. NovaC as inspected (Phase 0)

The NovaC repository was inspected at `dev` commit `d1025d0` (`ncc 0.3.0-dev`,
LLVM 18.1.3). The facts below were checked by building and running programs,
not only by reading documentation.

| Capability needed by Quasar | NovaC today | How it was verified |
|---|---|---|
| Hosted x86_64 Linux executable linked against glibc | Yes (`--target=x86_64-linux-gnu`, default) | Prototype and the Phase 1 build |
| Calling glibc through the C ABI (`extern "C"`) | Yes, including variadic *calls* (`printf`) | `uname`, `mmap`, `munmap`, `dlopen`, `dlsym`, `prctl`, `getauxval`, `gnu_get_libc_version` called from NovaC |
| Fixed-address mappings (`ptr_from_addr`, `addr`) | Yes (unsafe) | `mmap(0x100000000, MAP_FIXED_NOREPLACE)` probe |
| C structs with fixed arrays (`struct utsname`) | Yes | `system/host.nc` |
| Calling NovaC from C | Yes (`extern "C"` definitions; `--emit=c-header`) | `tests/interop/` |
| Modules across directories | Yes (`--module-path`) | Every Quasar module |
| Formatting, `String`, `Vec`, `Map`, files, argv | Yes (`core.fmt`, `alloc`, `std.fs`, `std.env`) | Phase 1 code and tests |
| Threads, atomics, mutexes | Yes (`std.thread`, `std.sync`, atomics) | Not used by Phase 1 |
| Inline/module assembly, `@naked` | Yes, but only in `@mode(kernel)` modules (E6002); works in hosted programs | NovaC `tests/run/naked_asm.nc` (hosted) |
| Function pointers, including C-variadic types | Yes (F-312) | NovaC test suite |
| **Defining** variadic functions, `va_list` | **No** (F-962, unsupported) | Documented in NovaC FEATURE_STATUS |
| Mach-O output | **No** (F-955, unsupported) | Documented |
| Exceptions/unwinding | **No** (F-953, unsupported) | Documented |
| Bitfields, flexible array members, `long double` | **No** (F-962) | Documented |
| C preprocessor / compiling C headers | **No** (F-950/F-951). The libclang binding generator is planned (F-803). | Documented |
| Dynamic dispatch / interface objects | Planned (F-510/F-902). Function pointers serve meanwhile. | Documented |
| Closures | Open (F-900) | Documented |
| Reproducible builds | Planned (F-801). Phase 1 tests repeatability of the Quasar build directly (`make repro-check`). | `make repro-check` |

### 1.1 NovaC limitation found in Phase 1: large optional/result values

- **What happens:** NovaC lowers `optional<T>` and `result<T, E>` returned
  by value to first-class LLVM aggregates, for example `{ %struct.Fixed, i1 }`.
  For a 4 KiB payload (`optional<text.Fixed>`), LLVM's SROA split the
  value into 4096 scalars:
  - `core/config.nc` grew to 2.5 MB of optimised IR;
  - `llc -O1` did not finish within 60 s;
  - a `-O2` build of `cli/main.nc` did not finish within 100 s.

  At `-O0` the same code compiled in 8 s.
- **Workaround in Quasar:** functions that produce a large value take an
  out parameter (`text.Fixed&`, `config.Config&`) and return a `bool` or
  `result<void, Error>`. The payloads of Quasar's optionals and results stay
  small (`error.Error` is 224 bytes and causes no problem). The whole Phase 1
  build then takes about 2 s at `-O2`.
- **Fix belongs in NovaC:** lower large optional/result payloads through
  memory (an `sret` return) instead of LLVM aggregate values.
- **To reassess** when NovaC changes that lowering. The workaround can then
  be removed by returning the values directly, if the build time stays
  small.

### 1.2 NovaC defect found and fixed in Phase 2: untyped `?:`

- **What happened:** `b ? 64 : 32`, with both branches untyped integer
  constants, used where no type was imposed (a format argument, an `auto`
  initialiser, a comparison operand), stopped `ncc` with an internal error,
  "untyped constant reached lowering".
- **Fix:** made in NovaC itself, not worked around here: the coercion now
  types both branches of an untyped conditional (NovaC decision D-091,
  `dev` commit `9ac848f`, with run and diagnostic tests). The same commit
  initialises the session's interface tables, which fixed three NovaC test
  cases that crashed on some hosts.
- **Consequence:** Quasar needs NovaC `9ac848f` or later.

### 1.3 NovaC changes and gaps found in Phase 3

- **`@thread_local` (fixed in NovaC, D-092, commit `c01ea22`).** The
  specification listed it, but the compiler rejected it (E9001). The CPU
  layer needs per-thread state that a signal handler can read: the active
  guest frame. It was implemented in NovaC, with tests, rather than worked
  around with `pthread_getspecific`.
- **`try` on `result<void, E>` (fixed in NovaC, D-093, commit `d97a22f`).**
  A `try f();` statement was warned as an unused value (W4001, an error
  under `-Werror`). Quasar's Phase 1 and 2 code worked around it with
  `if (f() is err(e)) return err(e);`. New code uses `try`; the old code
  still works.
- **Same-named types in generic instances (fixed in NovaC, D-094, commit
  `f3334f3`).** Generic instances over two types of the same name from
  different modules shared one symbol, and the linker kept one body. In
  Quasar, `core.fmt`'s instance for `emulator.core.error.Error` replaced
  the one for `std.fs.Error`. At -O0, `quasar sdk stubs` on a path
  through a regular file then formatted an `std.fs.Error` as Quasar's own
  `Error` and panicked. The CLI test for that path found it. Type codes
  now include the declaring module.
- **Drops of `is` bindings (fixed in NovaC, D-095, commit `0af1f0a`).**
  `if (r is ok(t))` dropped `t` even where the pattern had not matched. The
  drop ran on uninitialised storage and crashed at -O0 for `String`.
  `while (x is some(t))` leaked every value but the last. Phase 8's
  mutation tool found it while handling a failed `fs.read_to_string`.
- **Gap: a function pointer's address as an integer.** `bitcast` refuses
  function pointers. The CPU tests read the pointer's bytes through its
  address. Phase 5 passes many host function addresses to guest code;
  `runtime/libc.nc` wraps that read in `fn_addr<F>`. A direct conversion is
  still proposed to NovaC.
- **Gap: statics of types with private fields.** Such a static can only be
  initialised in its type's own module, and a `constexpr` function cannot
  yet build a struct (D-059). The process's region map therefore lives in
  `memory/regions.nc` (`regions.process()`).
- **Consequence:** Quasar needs NovaC `0af1f0a` or later.

## 2. Licensing issue to resolve (owner decision)

- NovaC is under the **PolyForm Noncommercial 1.0.0** licence (`LICENSE` in the
  NovaC repository). Its library (`lib/core`, `lib/alloc`, `lib/std`) is
  compiled into every Quasar binary.
- NovaC's own open question F-905 ("runtime/library licensing for compiled
  programs") is unresolved.
- Until it is resolved, Quasar binaries may carry noncommercial terms. That
  would keep them out of Debian `main`, which requires DFSG-free software.
- QuasarOS itself has no licence file yet.
- Both decisions belong to the project owner. They are recorded here because
  they decide which third-party code Quasar can reuse
  (`COMPATIBILITY_PROJECT_RESEARCH.md` §11).

## 3. Components and their languages

| ID | Component | Language | Status |
|---|---|---|---|
| — | core (config, logging, errors, text, version) | NovaC | Implemented (Phase 1) |
| — | system host probes | NovaC | Implemented (Phase 1) |
| — | CLI | NovaC | Implemented (Phase 1) |
| — | unit tests | NovaC | Implemented (Phase 1) |
| LD-001 | C side of the interop test | C | Implemented (test only) |
| LD-002 | Variadic libSystem entry points that translate arguments | NovaC (C not needed so far) | `open`, `openat`, `fcntl` implemented in Phase 5; `ioctl` planned (§LD-002) |
| LD-003 | Objective-C runtime | NovaC with module-asm trampolines (planned: OBJC_RUNTIME.md §7, OD-1) | Phase 6, plan 2026-12-19 |
| LD-004 | Unwinding for guest exceptions | NovaC (`objc/unwind.nc`) with module-asm entry points; NovaC built with `-funwind-tables` | Implemented (OBJC_RUNTIME.md §7.5, O6) |
| LD-005 | Graphics bindings (Vulkan/OpenGL/Wayland) | Planned: NovaC over C ABI first | Phase 6 |
| LD-006 | libdispatch for guest programs | NovaC: a subset in `objc/gcd.nc`, served by Quasar's libSystem (FOUNDATION.md FD-5 (a)) | Decided 2026-12-21; implemented (FOUNDATION.md §7, F5a) |
| LD-007 | Unicode and locale data | NovaC: tables generated at build time from the Unicode Character Database by a NovaC tool (`tools/ucdgen.nc`), lookups in `libraries/cf/unicode.nc`; `en_US_POSIX` behaviour | Decided 2026-12-20; implemented (FOUNDATION.md §7, F1) |

### LD-001: C side of the NovaC/C interop test

- **Component:** `tests/interop/interop_main.c`, a test program, not
  shipped code.
- **Language:** C (built with the host `cc`).
- **Why not NovaC:** The test must show that *C code* can call NovaC
  functions through a header that `ncc --emit=c-header` generated, and that
  NovaC can call C back. Only a C translation unit can show that.
- **Missing feature:** none; this is inherent to the test.
- **Interop:**
  - C calls `quasar_interop_*` functions, which are defined in NovaC with
    `extern "C"`.
  - NovaC calls the C callback through a function pointer.
  - Ownership rule: C owns buffers it passes. NovaC never frees or keeps
    them.
  - Errors are returned as negative integers.
- **Migration:** not applicable.

### 1.4 NovaC gaps met in Phase 4

All of Phase 4 is NovaC (no C was added).

- **Statics cannot hold `str` values.** A table of `str` pairs is not a
  constant expression (E4082), and `switch` does not take `str` operands
  (E4073). The libSystem symbol table (`loader/libsystem.nc`) is therefore
  an `if` chain in a function. Proposed to NovaC: `str` in static
  initialisers.
- **Fields that cannot be zero-initialised.** A struct with a `slice`
  field cannot be left out of a designated initialiser (E4081). The loader
  keeps each file map as an address and a length and makes the slice when
  it is used.
- **Module assembly needs a kernel-mode module (E6002).** The one assembly
  shim Phase 4 needs (`atexit`, which glibc exports only as
  `__cxa_atexit`) is in its own small kernel-mode module,
  `loader/shims.nc`, like the Phase 3 guest-call trampoline.
- **Variadics need no C yet.** Guest code calls glibc's `printf` family
  directly: the Darwin and glibc x86_64 variadic conventions are the same,
  so no wrapper is needed. LD-002's C wrappers are needed only when a
  variadic function must *translate* its arguments. Phase 5 found that
  even these need no C so far (LD-002).

### LD-002: Variadic libSystem entry points (NovaC so far)

- **Phase 5 outcome:** no C was needed. `open`, `openat` and `fcntl` have
  one optional integer argument. On x86_64 a variadic caller passes it in
  the same register as a fixed parameter (and only sets `%al` in
  addition), so the NovaC shims in `runtime/files.nc` take it as a fixed
  parameter and read it only when the flags or command say it is present.
  This holds only for integer and pointer arguments within the six
  argument registers. A function whose optional arguments can be floating
  point or spill to the stack, or that must forward a `va_list`, still
  needs the C wrapper described below. `ioctl` is not implemented.

- **Phase 6 outcome:** still no C. The functions that take a format and
  `...` (`NSLog`, `CFStringCreateWithFormat`, `CFStringAppendFormat`) must
  read arguments of any type, including floating-point and stack-passed
  ones. They are a small module-asm trampoline in a kernel-mode NovaC
  module (`libraries/variadic.nc`): it stores the six argument registers
  and xmm0–7 in a register save area, builds a System V `va_list` and
  calls the `...v`/`...AndArguments` NovaC function, which reads the
  `va_list` directly (`libraries/cf/format.nc`). The trampoline is about
  30 instructions per entry point, generated by one assembler macro.
  This replaces the C wrapper of the original plan for all variadic
  functions Quasar defines. FRAMEWORKS.md §4.

The original plan, kept for reference:


- **Component:** guest-visible variadic functions whose arguments must be
  translated: `open`, `openat`, `fcntl`, `ioctl` and their relatives, in
  `libraries/`. The `printf` family binds directly to glibc since Phase 4
  (§1.4). It needs a wrapper only if Darwin-specific formats are added.
- **Language:** C, as thin wrappers: each takes the variadic arguments and
  calls the `v*` glibc function or a fixed-arity NovaC function.
- **Why not NovaC:** NovaC can *call* variadic C functions but cannot
  *define* one or use `va_list` (F-962).
- **Interop:** each C wrapper forwards to a NovaC function with fixed
  parameters (for example `quasar_open(path, flags, mode)`). Behaviour lives in
  NovaC.
- **Migration:** practical once NovaC supports defining C-variadic functions.

### LD-003: Objective-C runtime (investigated in Phase 6)

- **Plan (2026-12-19):** NovaC in `quasar/emulator/objc/`, with the
  dispatch trampolines in module-level assembly; no other language
  (OBJC_RUNTIME.md §7, OD-1, milestones O1–O7).
- **Phase 6 outcome:** the requirements and options are in
  OBJC_RUNTIME.md. The recommendation is a NovaC runtime built in stages,
  with `objc_msgSend` as a module-asm trampoline, and libobjc2 (MIT) as
  the algorithmic reference. Not implemented yet. The original analysis
  follows.

- **Component:** the Objective-C runtime used by guest code.
- **Why not NovaC:** It must parse Apple's Objective-C metadata and provide
  `objc_msgSend` with exact register preservation. NovaC can write the
  trampoline with `@naked` assembly in a kernel-mode module. However, the
  existing open-source runtimes are C/C++/Objective-C:
  - objc4: APSL-2.0;
  - libobjc2: MIT.

  Reimplementing one is a large separate project.
- **Decision deferred to Phase 6.** The options are porting objc4,
  extending libobjc2, or a NovaC runtime. Licences are in the research
  report.

### LD-004: Unwinding (decided: NovaC, 2026-12-19)

- **Component:** support for Objective-C exceptions thrown inside guest
  code (OBJC_RUNTIME.md §7, milestone O6).
- **Alternatives:**
  1. LLVM's libunwind (C++, Apache-2.0 with the LLVM exception), built
     for the host and driven over the guest's tables. An exception to
     the NovaC rule, a C++ runtime in the emulator, and libunwind would
     still need Quasar's own description of where guest images are.
  2. An unwinder in NovaC reading `__unwind_info` compact encodings,
     DWARF CFI (`__eh_frame` of guest images, `.eh_frame` of the host
     through glibc's `_dl_find_object`) and the LSDA itself.
- **Decision:** (2), in `objc/unwind.nc` (about 1,100 lines; the DWARF
  part about 300). NovaC itself still never unwinds (F-953): the
  unwinder is ordinary code that reads tables and moves registers; the
  only assembly is the context capture at the throw entry points and the
  final jump to a landing pad (module asm in a kernel-mode module).
- **What it needed from NovaC:** frames of Quasar's own code lie between
  a throw in a Foundation method and the guest's `@catch`, and NovaC
  emitted no call-frame information for them. NovaC gained
  `-funwind-tables` (NovaC D-098, F-807), which Quasar's Makefile passes;
  the hand-written assembly carries `.cfi` directives.
- **C++ exceptions** (`__gxx_personality_v0`) are not served: C++
  programs are refused for want of libc++ anyway.

### LD-005: Graphics bindings (planned)

- **Phase 6:** CoreGraphics bitmap contexts render in software in NovaC
  (FRAMEWORKS.md §6) and need no host graphics library. The plan below
  applies to window and GPU output, which is not started.

- **Plan:** call Vulkan, EGL/OpenGL and Wayland client libraries from NovaC
  through `extern "C"` declarations.
- C is introduced only if a binding needs bitfields, unions with
  non-trivial layout, or macros that cannot be expressed in NovaC.
- No such need has been found yet.
- **2026-12-22:** APPKIT.md proposes how this applies to AppKit: cairo
  for CoreGraphics's rasterizing (AD-2), GTK 4 as the window, input
  and clipboard layer (AD-3), both loaded with `dlopen` on first use
  (AD-4), all called from NovaC. Decided per milestone (A2, A5) after
  their prototypes.

### LD-006: libdispatch (decided 2026-12-21)

- **Component:** Grand Central Dispatch for guest programs (queues,
  groups, semaphores, once, timers), which macOS programs import from
  libSystem (FOUNDATION.md FD-5, milestone F5).
- **Alternatives:** (a) a subset in NovaC inside Quasar's libSystem;
  (b) swift-corelibs-libdispatch (Apache-2.0, C) built for the host: C
  code in the emulator, and it copies blocks with the host's
  `libBlocksRuntime`, which does not know Quasar's guest blocks or
  guest threads, so every entry point would need a shim; (c) refusing
  programs that use it.
- **Decision:** (a). The prototype (queues, the worker pool, the main
  queue's drain) settled the size: the whole subset is one module of
  about 1,500 lines, `objc/gcd.nc`, with no new dependency. Dispatch
  objects are Objective-C objects of Quasar's runtime, work runs on
  guest threads started like `pthread_create`'s, and blocks go through
  Quasar's block runtime (O4). File-descriptor sources, dispatch I/O and
  dispatch data are planned, not part of the subset.
- **License:** nothing copied; written from Apple's public documentation
  of the dispatch API. swift-corelibs-libdispatch was not read.

### LD-007: Unicode data (decided 2026-12-20)

- **Component:** character properties, case mapping and normalization
  for Foundation and CoreFoundation (FOUNDATION.md FD-6, milestone F1).
- **Alternatives:** the host's ICU (a large new dependency the image does
  not have, and a different ICU version from macOS's anyway); glibc's
  locale functions (only the C locale in the image, different behaviour);
  tables generated from the Unicode Character Database.
- **Decision:** the tables, all in NovaC. `tools/ucdgen.nc` reads
  UnicodeData.txt, SpecialCasing.txt, CaseFolding.txt,
  DerivedCoreProperties.txt, DerivedNormalizationProps.txt and
  DerivedAge.txt from Debian's `unicode-data` package (a build
  dependency; version 15.1.0 in Debian 13) and writes the module
  `emulator.unicodedata` (about 570 KB of source) into the build
  directory; nothing generated is committed. `libraries/cf/unicode.nc`
  does the lookups, Final_Sigma and the normalization algorithm of UAX #15.
- **License:** the Unicode License v3 (inspected 2026-12-20; text in
  `licenses/Unicode-3.0.txt`): use, modification and distribution are
  allowed if the copyright and permission notice appears with the copies
  or in their documentation. The generated module carries the notice and
  says it was modified; `debian/copyright` carries it for the packages.
- **Locale data:** none. Quasar behaves as the root locale and formats as
  `en_US_POSIX` (FOUNDATION.md FD-6); language-specific case mappings
  (Turkish, Lithuanian) are not applied.

### 1.5 NovaC notes from Phase 6

- No defects were found. The framework code uses `extern "C"` functions
  with by-value structs (`CGRect`, `CGAffineTransform`, `CFRange`).
  NovaC's C ABI lowering was checked from C for structs passed in
  registers, in memory and returned through a hidden pointer.
- Limits worked around:
  - C-variadic functions cannot be defined (LD-002, Phase 6 outcome).
  - Adjacent string literals do not concatenate. The long symbol tables
    use `switch` statements instead.
  - `extern "C"` names are global across modules, so they carry a module
    prefix (`quasar_cf_<module>_...`) when two modules need the same
    helper.
  - Hash functions that rely on wrapping multiplication need
    `@overflow(wrap)`.
- `-lm` is linked for `sin`, `cos` and `floor` (CoreGraphics).

### 1.6 NovaC notes from Phase 7

- NovaC programs are built for Quasar by compiling to LLVM IR for the
  hosted x86_64 Linux target and retargeting the IR to Mach-O with clang
  (SDK.md §4). This works because both use the System V x86_64 ABI.
- Limits worked around:
  - The freestanding targets refuse floating point (E7010), so the hosted
    target is used. Its default panic handler needs `dprintf`, now in
    Quasar's libSystem.
  - ncc emits COMDATs for generic instances, which Mach-O cannot hold.
    `quasar-ncc` removes them; the instances stay weak definitions.
  - `main` cannot take parameters (E8005).
  - `ptr_cast` cannot drop `const`; `ptr_cast_mut` in `unsafe` is used.
  - C callback types need a `@callconv(c)` typedef (E7030 otherwise).
- No compiler defects were found.
- The SDK drivers are POSIX shell scripts that call the LLVM tools; they
  contain no C or C++.

## 4. Build tools

- **GNU make** drives the build.
- **`ncc`** compiles every NovaC module.
- **`cc`** is used only:
  - as the link driver, which `ncc` invokes;
  - to build the LD-001 test.

  No C++ compiler is needed.
- **clang and ld64.lld** (LLVM 18) build the Mach-O test programs, and are
  what the SDK drivers run (SDK.md). They are optional: the tests that
  need them print SKIP without them.

## 5. NovaC compiler issue met in Phase 5

- **Slow -O2 compile of a large by-value optional.** `ncc -O2` ran for more
  than ten minutes (and over 1 GB of memory) on `runtime/sysinfo.nc` while a
  struct embedding a 4 KiB `text.Fixed` was returned in `optional<...>`.
  `opt-18 -O2` on the same IR took about 5 seconds, so the time is spent in
  ncc's own pipeline. Workaround: the struct (`sysinfo.Value`) holds a
  256-byte buffer. To be reported to NovaC with a reduced test case.
