# API compatibility matrix

Phase 0 inventory, 2026-12-12.

**Quasar implements none of these APIs yet.** Every Declarations, Runtime and
Developer SDK cell is "none", and every Compatibility status is "planned" or
"unsupported". A row changes only when code and tests exist. The test files
are then named in the Test coverage column.

## Key

- **Category:**
  - A: publicly documented by Apple.
  - B: undocumented, private or only partly documented.
  - C: available only as Apple's binary framework, with no open
    specification or open implementation of the binary interface.
- **Interface status:** documented, partial or unknown.
- **Compatibility status:**
  - planned;
  - partial: some functions implemented and tested;
  - implemented: whole listed scope implemented;
  - tested: implemented and covered by application-level tests;
  - unsupported: no plan.
- **Priority:** how early the API is needed. It is based on what a minimal
  command-line Mach-O program links, then a Foundation tool, then an AppKit
  application. It does not follow framework size.

## 1. Darwin base (libSystem): needed by every program

| API/framework | Category | Interface status | Existing implementation | Declarations | Runtime | Developer SDK | Test coverage | Compatibility status | Legal notes |
|---|---|---|---|---|---|---|---|---|---|
| dyld loading semantics (`LC_*`, binding, rebasing, chained fixups) | A (format in `mach-o/loader.h`, `fixup-chains.h`) | documented | Apple dyld (APSL-2.0); Darling mldr/dyld (GPL-3.0/APSL) | none | `loader/image.nc`, `loader/launch.nc`, `macho/fixups.nc`, `macho/exports.nc` | none | `test_loader` (opcode streams, chains, tries, malformed input); `tests/run/run.sh` (C programs linked both ways, run under `quasar run`) | partial: x86_64 `LC_MAIN` executables, `@rpath`/`@executable_path`/`@loader_path` dylibs, two-level and flat binds, weak imports, initializers (Phase 4); no TLV, re-exports, resolvers, `dlopen` (see LOADING.md) | Reimplemented from the documented format; no Apple code used |
| libc string/memory/math (`strlen`, `memcpy`, `sin`, ...) | A (POSIX/ISO C) | documented | glibc (LGPL-2.1+) | none | direct glibc bindings (`loader/libsystem.nc`) | none | `tests/run/run.sh` (`libc` program) | partial: the subset in LOADING.md binds directly (Phase 4); the rest planned (Phase 5) | glibc is linked dynamically |
| stdio (`FILE*`, `printf` family) | A | documented | glibc; Apple Libc (APSL) | none | direct glibc bindings; `___stdoutp`/`___stderrp`/`___stdinp` are glibc `FILE*` (`loader/libsystem.nc`) | none | `tests/run/run.sh` (formatting, `fprintf` to both streams, flushing at exit) | partial: the `printf` family and `FILE*` passed back to glibc work (Phase 4); code reading Darwin `FILE` fields (`getc`/`putc` macros, `__sF`) does not (Phase 5) | glibc is linked dynamically |
| POSIX file and process APIs (`open`, `stat`, `readdir`, `fork`, `posix_spawn`) | A | documented | glibc | none | none | none | none | planned (Phase 5: `struct stat`/`dirent` layouts differ) | — |
| BSD syscalls (raw `0x2000000\|n`) | B (numbers published only in xnu `syscalls.master`) | partial | xnu (APSL); Darling | none | trap only (`cpu/trap.nc`) | none | `test_trap`: trapping, argument registers, carry-flag errors, all threads | partial: every call is trapped and decoded (Phase 3); none is translated yet, all return ENOSYS (Phase 5) | Numbers are facts read from open-source xnu |
| Mach traps and Mach IPC (`mach_msg`, ports, `task_self_trap`) | A (`mach/*.h` in open-source xnu); behaviour partial | partial | xnu (APSL); Darling darlingserver (GPL-3.0) | none | trap only (`cpu/trap.nc`, class 1) | none | `test_trap` (decoding) | planned (Phase 5: minimal `mach_task_self`, `mach_absolute_time`, `vm_allocate`); traps are caught since Phase 3 | — |
| pthreads (Darwin layout: 64-byte mutex, `pthread_t` as pointer) | A | documented | glibc (layout differs); Apple libpthread (APSL) | none | none | none | none | planned (Phase 5) | — |
| TSD / `%gs` thread-local layout | B (slots fixed by xnu/libpthread sources) | partial | Apple libpthread (APSL) | none | `%gs` base per thread (`cpu/guest.nc`) | none | `test_cpu`: guest `gs:`-relative reads and writes | partial: the mechanism works (Phase 3); `quasar run` gives the main thread a TSD block whose slot 0 points to itself (Phase 4); other slot contents are Phase 5 | — |
| commpage | B (layout in xnu `cpu_capabilities.h`) | partial | xnu (APSL) | none | reserved read-only page at `0x7fffffe00000` (`memory/space.nc`) | none | `test_memory` | partial: reserved (Phase 3); contents planned (Phase 5) | — |
| malloc zones (`malloc_zone_*`) | A | documented | Apple libmalloc (APSL) | none | none | none | none | planned | — |
| libdispatch (GCD) | A | documented | swift-corelibs-libdispatch (Apache-2.0) | none | none | none | none | planned (Phase 6) | Apache-2.0 usable |
| Blocks runtime (`_Block_copy`, `_NSConcreteStackBlock`) | A (clang Block ABI spec) | documented | Apple libclosure (APSL); compiler-rt BlocksRuntime (Apache-2.0 with LLVM exception) | none | none | none | none | planned (Phase 6) | — |
| `os_log` / unified logging | A (API) / B (wire format) | partial | Darling (GPL) | none | none | none | none | planned (log to stderr) | — |
| notify, xpc, launchd interfaces | B (xpc partly documented) | partial | Darling libxpc (submodule, licence not inspected) | none | none | none | none | planned (later) | — |

## 2. Core frameworks

| API/framework | Category | Interface status | Existing implementation | Declarations | Runtime | Developer SDK | Test coverage | Compatibility status | Legal notes |
|---|---|---|---|---|---|---|---|---|---|
| Objective-C runtime (Apple ABI v2 metadata, `objc_msgSend`) | A (runtime API) / B (metadata layout, documented only by objc4 source) | partial | objc4 (APSL); libobjc2 (MIT, different ABI) | none | none | none | none | planned (Phase 6, LD-003) | — |
| CoreFoundation (CFString, CFArray, CFDictionary, CFRunLoop) | A | documented | Apple CF-Lite (APSL); darling-corefoundation (MPL-2.0 + per-file); swift-corelibs-foundation's CF (Apache-2.0) | none | none | none | none | planned (Phase 6) | Apache-2.0 copy preferred |
| Foundation (NSString, collections, NSData, NSDate, NSURL, NSError) | A | documented | GNUstep base (LGPL-2.1); darling-foundation (LGPL-2.1); Cocotron (MIT); PureDarwin (MPL/BSD) | none | none | none | none | planned (Phase 6) | Binary compatibility needs Apple's class layouts |
| Security / CommonCrypto | A (API) | documented | Apple open-source Security, CommonCrypto (APSL) | none | none | none | none | planned (later) | — |
| CFNetwork / NSURLSession | A | documented | Darling cfnetwork (licence not inspected) | none | none | none | none | planned (later) | — |
| SystemConfiguration | A | documented | Apple configd (APSL) | none | none | none | none | planned (later) | — |
| IOKit (user-space `IOServiceGetMatchingService` and others) | A (API) / B (driver properties) | partial | Apple IOKitUser (APSL) | none | none | none | none | planned (later, `devices/`) | — |

## 3. Application frameworks and graphics

| API/framework | Category | Interface status | Existing implementation | Declarations | Runtime | Developer SDK | Test coverage | Compatibility status | Legal notes |
|---|---|---|---|---|---|---|---|---|---|
| AppKit (NSApplication, NSWindow, NSEvent, NSMenu, controls) | A | documented | Cocotron (MIT); GNUstep gui (LGPL-2.1); darling-appkit (GPL-3.0); PureDarwin (MPL/BSD claim) | none | none | none | none | planned (Phase 6) | No Apple artwork may be copied |
| CoreGraphics (Quartz 2D) | A | documented | Cocotron (MIT); PureDarwin (project claim) | none | none | none | none | planned (Phase 6) | — |
| CoreText | A | documented | PureDarwin (project claim) | none | none | none | none | planned | — |
| QuartzCore / Core Animation | A | documented | PureDarwin (project claim) | none | none | none | none | planned | — |
| OpenGL / CGL | A (deprecated) | documented | Mesa (MIT) as backend; CGL glue in Darling/PureDarwin | none | none | none | none | planned | — |
| Metal | A (API) / B (AIR binary format) | partial | Darling (Vulkan backend, project claim); PureDarwin air2spv (MPL/BSD, project claim) | none | none | none | none | planned. No claim until a real application renders. | — |
| Private window-server calls (`CGS*`, SkyLight) | B | unknown | Darling/PureDarwin partial (not inspected) | none | none | none | none | planned (only on evidence that target applications need it) | Clean-room only |
| CoreAudio / AudioToolbox | A | documented | Darling (project claim); OpenAL-soft (LGPL-2.0+) for OpenAL | none | none | none | none | planned (later) | — |
| CoreVideo / CoreMedia / AVFoundation | A | documented | none found | none | none | none | none | planned (later) | — |
| Carbon / HIToolbox | A (deprecated) | partial | none found | none | none | none | none | unsupported (no plan) | — |
| Swift runtime and standard library | A | documented | swift.org (Apache-2.0) | none | none | none | none | planned (later; Swift Mach-O binaries need it) | Apache-2.0 |
| SwiftUI / Combine | A | documented | OpenSwiftUI, OpenCombine (used by Darling; licences not inspected) | none | none | none | none | planned (later) | — |

## 4. Category C: Apple binary-only frameworks

- Some applications link private frameworks that exist only as Apple
  binaries, for example `/System/Library/PrivateFrameworks/*`.
- Quasar will not load, copy or redistribute these binaries.
- The loader will report each missing framework by its install name (Phase
  4) and exit with a "missing dependency" error.
- Whether to write a replacement is decided per framework, based on how many
  target applications need it.
