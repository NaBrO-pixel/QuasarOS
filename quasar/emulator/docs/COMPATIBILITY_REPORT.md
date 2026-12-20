# Compatibility report (Phase 8)

Date: 2026-12-13. Emulator: `quasar 0.1.0-dev`. NovaC: `dev`, commit
`0af1f0a`. Host: x86_64 Linux 6.18, glibc 2.39, clang and ld64.lld 18.1.3,
valgrind 3.22. Method: VALIDATION.md. Reproduce with `make validate`.

## Summary

- **Quasar cannot run macOS applications.** No graphical application,
  Swift program, C++ program or program built by Apple's toolchain has
  been run. Objective-C programs built with clang run when they use
  their own classes, NSObject, blocks, exceptions and Foundation's basic
  classes (§2a, OBJC_RUNTIME.md §7.5); AppKit's classes and a window
  system are not implemented.
- **What it does run.** Small x86_64 command-line Mach-O programs, in C
  or NovaC, built with clang and ld64.lld, either:
  - against Quasar's SDK;
  - or against the documented subsets, with a stand-in libSystem.

  These programs may use the documented subsets of libSystem (245
  symbols) and of the C interfaces of CoreFoundation, Foundation,
  CoreGraphics and AppKit (222 symbols). Within those subsets, every
  check below passes.
- Every claim in this report is backed by a test named here. What has no
  test is listed as untested, even if code exists.

## 1. Validation results

All results are from one `make validate` run on the host above.

| Check | Result |
|---|---|
| Unit tests (13 programs) | 718 checks passed, 0 failed |
| Interop, CLI, Mach-O fixture, program, framework and SDK tests | 1, 71, 49, 54, 17 and 87 passed, 0 failed |
| The same tests at -O0 | all passed |
| Reproducible build (`repro-check`) | two builds identical |
| Differential (4 programs × 2 optimisation levels × 2 link modes vs. native Linux) | 16 passed, 0 failed |
| Stability (23 programs × 25 runs) | 23 passed, 0 failed |
| Robustness (128 Mach-O fixtures × 30 mutants × 3 commands) | 11,520 runs, 0 crashes, panics, internal errors or time-outs |
| Memcheck (10 unit tests, 128 fixtures, 50 mutants) | 188 passed, 0 errors |
| Function coverage | 1157 of 1304 emulator functions executed (89%) |

**Robustness.** Mutated files ended as follows:

| Status | `inspect` | `deps` |
|---|---|---|
| 0, accepted | 2544 | 1138 |
| 7, malformed | 1252 | 865 |
| 5, unsupported | 44 | 1830 |
| 4, a dependency unreadable | — | 7 |

A mutant can still be a valid file, for example when only code or data
bytes changed; such files are accepted.

## 2. What works

Each row names the tests that show it.

### Mach-O files

| Area | Works | Tests |
|---|---|---|
| Parsing | thin and universal files, 32- and 64-bit, both byte orders; headers, all load commands, segments, sections, symbols, dependencies, chained-fixup imports; `.app` bundles with XML `Info.plist` | `test_macho` (80), `tests/macho` (49, compared with llvm-objdump and llvm-nm) |
| Malformed input | rejected with status 7, never a crash | 11,520 mutant runs; memcheck on fixtures and mutants |
| Loading | x86_64 `LC_MAIN` executables and dylibs; dyld-info opcodes, including backward address steps; chained fixups (formats 2 and 6); two-level and flat binding; weak imports; initializers; PIE and non-PIE | `test_loader` (83), `tests/run` (58), differential programs in both link modes |
| Dependency resolution | `@rpath`, `@executable_path`, `@loader_path`; Quasar's libSystem and framework install names; Foundation re-exporting CoreFoundation; missing libraries and symbols reported, all at once, with status 5 | `tests/run` (`deps`, `nolib`, `unres`, `weak`), `tests/frameworks` (`missing-symbol`, `foundation-only`), `quasar deps` in the robustness runs |

### CPU and memory

| Area | Works | Tests |
|---|---|---|
| CPU | native execution of guest x86_64 code. Verified instruction classes: integer, 128-bit multiplication, bit instructions, SSE2, x87, AVX2, AES-NI, atomics, `cpuid`/`xgetbv`. Also: start-up MXCSR and x87 control words, deep recursion, jump tables, variadic calls, structures returned in memory | `cpu.c` (differential), `test_cpu` (74) |
| Faults | guest crashes reported with signal, symbol and address, without crashing Quasar; in threads too | `test_cpu`, `tests/run` (`crash`, `thread-crash`, `guard-smash`) |
| Memory | `__PAGEZERO`, commpage reservation, guest stacks with guard pages, guest `mmap` through Quasar's address space | `test_regions` (41), `test_memory` (47), `syscalls.c` |
| Darwin system calls | 25 BSD calls and the Mach port-name and time traps translated; the rest fail with ENOSYS | `test_trap` (24), `syscalls.c` |

### Runtime (libSystem)

| Area | Works | Tests |
|---|---|---|
| errno | Darwin values, messages | `test_runtime`, `errors.c`, `libc.c` |
| Files | descriptors, `open` flags, `stat`, directories, `fcntl`, `flock`, links | `test_runtime`, `files.c`, `stdio.c` |
| stdio | `FILE` functions: `fopen`, `fread`, `fwrite`, `fgets`, `getline`, seeking, `fdopen`, `tmpfile` | `stdio.c` (differential) |
| libc | formatting, conversions, strings, memory, sorting, environment | `libc.c` (differential) |
| Time | clocks, Mach time | `sysinfo.c` |
| System information | `sysctl`, `uname` (reports macOS 11.6) | `sysinfo.c` |
| Signals | handlers without `SA_SIGINFO`, masks, `kill` | `signals.c` |
| Processes | `fork`, `wait` | `signals.c` |
| Threads | threads, all mutex kinds, condition variables, read-write locks, keys with destructors, `once`, detached threads | `threads.c` from `tests/run`; `threads.c` differential, run 25 times |

### Frameworks (C interfaces)

| Area | Works | Tests |
|---|---|---|
| CoreFoundation | object model; CFString with format strings; CFNumber, CFBoolean, CFNull, CFData, CFArray, CFDictionary | `test_frameworks` (77), `tests/frameworks` (17), SDK samples |
| Foundation | `NSLog` and the other C functions in FRAMEWORKS.md §5 | `tests/frameworks`, SDK `foundation.nc` |
| CoreGraphics | geometry, affine transforms, software bitmap contexts | `tests/frameworks` (`graphics`), SDK `draw.c`, `shapes.nc` |
| AppKit | `NSBeep` only | `tests/frameworks` |

### SDK and command

| Area | Works | Tests |
|---|---|---|
| Headers | 347 declarations, every one provided by Quasar; compile as C11 and C++17 with `-pedantic`; struct layouts match | `tests/sdk` (87), `test_sdk` (9) |
| SDK builds | C and NovaC programs compile, link and run; mistakes are reported at compile or link time | `tests/sdk` |
| CLI | `info`, `doctor`, `config`, `inspect`, `run`, `deps`, `sdk`, every documented exit status | `tests/cli` (71) |

## 2a. Objective-C programs (2026-12-19, OBJC_RUNTIME.md §7, O7)

Which Objective-C programs run, as of milestone O7. Each line names the
tests that show it; the programs are built with clang 18 and ld64.lld
(no Apple SDK, header or binary), for x86_64.

**Run** (output and exit status checked):

| Kind of program | Tests |
|---|---|
| Classes of its own: a root class, inheritance, protocols, categories, class and instance methods, `+initialize` and `+load` order, struct and floating-point returns, the C runtime API (`class_addMethod`, `objc_msgSend` by hand) | `tests/objc/runtime.sh` (basic, order, returns, capi, alloc), SDK sample `zoo.m` |
| `NSObject` with ARC or manual retain and release, weak references, autorelease pools, `@synchronized`, associated objects | `runtime.sh` (arc, mrc, weak), SDK sample `shelter.m` |
| Threads sending messages and filling method caches | `runtime.sh` (threads, 4 runs) |
| Blocks (stack, heap and global; `__block`; captured objects) | `runtime.sh` (blocks, blocks-mrc) |
| Foundation's basic classes: NSString, NSNumber, NSNull, NSArray, NSDictionary, NSData and their mutable forms, enumeration, literals, NSLog, toll-free bridging | `tests/foundation` (foundation), SDK sample `library.m` |
| F1's classes: sets, counted, ordered and index sets, character sets, NSError, NSUUID, NSValue structures, NSSortDescriptor, NSScanner, NSString's Unicode case mapping, normalization, encodings and path methods; ownership under manual retain and release; no leak per round | `tests/foundation` (sets, charsets, misc, text, mrc, leaks; 10.13, 11, 14, -O0, chained), SDK sample `glossary.m` |
| Forwarding through `-forwardInvocation:` for every kind of argument and return value, NSInvocation, NSMethodSignature | `runtime.sh` (forward) |
| Exceptions: `@try`, `@catch`, `@finally`, `@throw;`, Foundation's exceptions, across blocks, forwarding and threads | `runtime.sh` (exceptions), SDK sample `tasks.m` |
| Binaries for macOS 10.13, 11 and 14, with and without chained fixups; classes whose superclass is in another image and grew (non-fragile ivars) | `runtime.sh` (the -10.13, -14 and -chained variants, slide-v1, slide-v2) |
| An application bundle, `Notes.app`, built with the packaged SDK, installed in the image, listed by `quasar list`, run by `quasar open` and started from QuasarOS Launcher in the desktop session | image test (docs/IMAGE.md §5) |

**Stopped as on macOS** (exit status 134, macOS's message): an unknown
selector without Foundation, an exception no `@catch` takes, a weak
reference to an object in its `dealloc` or whose class refuses them
(`runtime.sh`: unknown, throw, foundation-errors, weak-dealloc,
weak-refused).

**Refused at load** (status 5 or 7, with the reason):

| Program | Status | Test |
|---|---|---|
| uses a Foundation class Quasar does not have (NSDate, NSFileManager, NSURL, ...) | 5, naming the missing symbols | `runtime.sh` (missing-classes) |
| garbage-collected image | 5 | `runtime.sh` (gc) |
| Swift | 5 | `runtime.sh` (swift) |
| superclass that is not an Objective-C class Quasar knows | 5 | `runtime.sh` (fake-base) |
| damaged class list | 7 | `runtime.sh` (bad-classlist) |

**Does not run, not tested:** AppKit's classes (`NSApplication`,
`NSWindow`: no window system, FRAMEWORKS.md), Objective-C++ and C++
(no libc++), arm64 code, programs built by Apple's toolchain against
Apple's SDK (not tried: Quasar may not use Apple's SDK). No application
distributed for macOS has been run.

## 3. What does not work

**Applications and languages:**

- Objective-C: classes, messages, NSObject, ARC, weak references,
  autorelease pools, `@synchronized`, associated objects, blocks,
  exceptions (`@try`, `@catch`, `@finally`) and Foundation's basic
  classes (strings, numbers, collections, data, exceptions, invocations
  and forwarding) work (milestones O2–O6 of OBJC_RUNTIME.md §7), tested
  on programs built with clang. Programs that use other Foundation classes
  (`NSURL`, `NSDate`, `NSFileManager` and the rest) are refused at load
  (status 5, naming the missing symbols).
- AppKit beyond `NSBeep`, windows, events, drawing to a screen; Metal,
  OpenGL, CoreText, Core Animation, audio and video frameworks.
- Swift: no runtime. Programs are refused.
- C++: no libc++. Linking fails with "library not found for -lc++".
  Existing C++ binaries are refused for the missing `libc++.1.dylib`
  (`tests/run`, `cxx`).
- Every framework and library not listed in FRAMEWORKS.md and LOADING.md.

**Binary formats:**

- arm64 and arm64e code, which is most current macOS software. Such files
  are refused with status 5, though `quasar inspect` reads them.
- i386 and PowerPC.
- `LC_UNIXTHREAD` executables.
- Encrypted images.
- Thread-local variables: no `_tlv_bootstrap`. Binaries with TLV sections
  are refused, and SDK builds fail to link.
- Re-exports from user dylibs, stub-and-resolver exports, `dlopen`,
  termination functions.
- Binaries from Apple's toolchain are untested.

**Runtime:**

- `__int128` division: `___udivti3` and `___divti3` are missing, so
  linking fails.
- Math: only `sqrt`, `floor`, `ceil`, `fabs`, `pow`, `sin` and `cos`.
  `exp`, `log`, `fmod`, `tan`, `atan2` and the rest are missing.
- Locale and `ctype`: Darwin's `ctype` macros read `_DefaultRuneLocale`,
  which is not provided.
- Sockets, networking, `poll`, `select`, `kqueue`, `exec*`,
  `posix_spawn`, Mach messaging, `vm_allocate`.
- `SA_SIGINFO` handlers; condition-variable and rwlock attributes;
  process-shared objects.
- Darwin's `FILE` layout. Code that uses `getc`/`putc` as macros, or
  `__sF`, does not work. The functions work.
- Behaviour follows glibc where glibc and macOS's libc differ. For
  example, `printf("%p", NULL)` prints `(nil)`, not `0x0`. Only
  documented differences are translated (errno values, flags, structure
  layouts).
- Not checked against a Mac: all expectations come from public
  documentation and native Linux runs (VALIDATION.md §7).

**SDK headers:**

- `pthread.h`, `time.h`, `sys/stat.h`, `dirent.h`, `signal.h` and
  `sys/sysctl.h` are not provided, although their functions are. Programs
  declare them, as the validation programs do.
- `errno.h` defines 20 of Darwin's values.

**Hosts:**

- Only x86_64 Linux with:
  - `MAP_FIXED_NOREPLACE`;
  - seccomp with TSYNC;
  - `arch_prctl`;
  - 4 KiB pages.
- No aarch64 host, because that would need binary translation.

## 4. Implemented but untested

Coverage (VALIDATION.md §6) found 147 functions with no recorded
execution. Most are written and compiled but never run by a test, so they
are **not** claimed to work. A few do run, but only in processes that end
with `_exit` or a fatal signal, which write no profile. Examples are
`quasar doctor`'s seccomp probe handler, which runs in a forked child that
`doctor` checks, and the crash-report paths, which `tests/run` checks by
their output. The full list is in `build/out/cov/profiles/unexecuted.txt`
after `make coverage`.

**C entry points (113 of 380):**

- **CoreFoundation, 54:**
  - allocator functions;
  - `CFArray` copy, exchange, search and set;
  - `CFDictionary` create, copy, replace and remove-all;
  - `CFData` mutable functions;
  - `CFString` with bytes or characters, lowercase, replace-all;
  - the `GetTypeID` functions;
  - equality and hash callbacks of collections nested in collections.
- **CoreGraphics, 26:**
  - `CGAffineTransformMake`, `Rotate` and `Translate`;
  - `CGContextConcatCTM` and `ScaleCTM`, alpha and antialiasing setters,
    `CGContextFillRects`;
  - several `CGRect` getters and comparisons;
  - bitmap context getters.
- **Files:** `openat`, `mkdirat`, `unlinkat`, `renameat`, `faccessat`,
  `fstatat`, `fdopendir`, `rewinddir`, `dirfd`, `chmod`, `fchmod`,
  `fchdir`, `creat`, `realpath`, `freopen`, `popen`, `pclose`.
- **Processes and signals:** `wait`, `wait4`, `killpg`, `sigsuspend`,
  `sigfillset`, `sigdelset`, `pthread_sigmask`, `pthread_kill`.
- **Others:** `pthread_cond_timedwait`, `pthread_setname_np`,
  `mprotect`, `clock_getres`, `mach_continuous_time`, `setprogname`,
  `_NSGetProgname`, and `quasar doctor`'s seccomp probe handler.

**Internal (34):** mostly error paths. Examples:

- fatal CF misuse reports for some types;
- the guest-fault paths of nested guest calls;
- `LC_UNIXTHREAD`, `LC_ENCRYPTION_INFO` and `LC_SOURCE_VERSION` details
  in `inspect` output;
- the raw-syscall handlers for `mprotect` and machine-dependent calls.

## 5. Defects found by Phases 7 and 8

All are fixed, with regression tests.

| Found by | Defect | Fix |
|---|---|---|
| SDK samples (Phase 7) | ld64.lld steps backwards in lazy-bind streams with a wrapping `ADD_ADDR_ULEB`; the loader stopped with an overflow panic | wrap like dyld, still bounds-checked (`macho/fixups.nc`, `test_loader`) |
| SDK samples (Phase 7) | `___bzero`, `memset_pattern4/8/16` and `dprintf`, which clang-built programs import, were missing | added (`runtime/strings.nc`, `test_runtime`) |
| CLI tests at -O0 (Phase 7) | NovaC gave generic instances over same-named types from different modules one symbol; `std.fs.Error` was printed by Quasar's own `Error` formatter and panicked | NovaC D-094 (`tests/run/same_type_names.nc` in NovaC) |
| mutation tool (Phase 8) | NovaC dropped an `is` binding where its pattern had not matched (a crash at -O0), and leaked in `while (… is some(t))` | NovaC D-095 (`tests/run/is_binding_drop.nc` in NovaC) |
| `threads.c` differential (Phase 8) | `pthread_cond_destroy` panicked: it cleared 16 bytes through an 8-byte helper | fixed (`runtime/threads.nc`, `test_runtime`) |
| code review after that (Phase 8) | `sigaction` reading the old action of `SIGEMT` or `SIGINFO` had the same defect | fixed (`runtime/signals.nc`, `test_runtime`) |

`pthread_cond_destroy` had been listed as implemented since Phase 5. No
test had called it. That is why section 4 does not count code without a
test as working.

## 6. Status of the project

- The emulator, its SDK and this validation are complete for Phases 0–8.
- The QuasarOS integration (`../../../docs/INTEGRATION.md`):
  installation, Debian packages, binfmt registration, an APT repository
  tool (publishing waits on owner decisions), the application registry
  (`quasar list`, `quasar open`, APPLICATIONS.md), a reproducible,
  boot-tested system image (`../../../docs/IMAGE.md`), and the desktop's
  milestones D1–D7 (`../../../docs/DESKTOP.md`). Not done: an installer,
  and publishing.
- **Before applications can run:**
  1. the rest of Foundation's classes (the basic ones are done,
     OBJC_RUNTIME.md §7, O5; exceptions work, O6);
  2. AppKit's classes;
  3. thread-local variables;
  4. libc++;
  5. arm64 code, which needs binary translation on x86_64 hosts or an
     arm64 host;
  6. AppKit and a window system bridge.
