# API compatibility matrix

Phase 0 inventory, 2026-12-12; updated for Phases 6, 7 and 8. Phase 8's
findings, including what is implemented but untested, are in
COMPATIBILITY_REPORT.md.

Quasar implements parts of the Darwin base (section 1) for command-line
programs: loading (Phase 4) and an early runtime (Phase 5, RUNTIME.md).
Phase 6 added the C-callable subsets of CoreFoundation, Foundation,
CoreGraphics and AppKit listed in FRAMEWORKS.md. No Objective-C class is
implemented. Phase 7 added the SDK (SDK.md): headers, link stubs and
NovaC bindings for the implemented subsets, shown in the Developer SDK
column. A row changes only when
code and tests exist. The test files are then named in the Test coverage
column.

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
| libc string/memory/math (`strlen`, `memcpy`, `sin`, ...) | A (POSIX/ISO C) | documented | glibc (LGPL-2.1+) | none | direct glibc bindings (`loader/libsystem.nc`) | `string.h`, `stdlib.h`, `math.h` and link stubs (SDK.md) | `tests/run/run.sh` (`libc` program) | partial: the subset in LOADING.md binds directly; locale and `ctype` not provided | glibc is linked dynamically |
| stdio (`FILE*`, `printf` family) | A | documented | glibc; Apple Libc (APSL) | none | direct glibc bindings and errno-translating shims (`loader/libsystem.nc`, `runtime/files.nc`); `___stdoutp`/`___stderrp`/`___stdinp` are glibc `FILE*` | `stdio.h` and link stubs (SDK.md) | `tests/run/run.sh` (formatting, both streams, flushing at exit; `perror`); `tests/validate/programs/stdio.c`, `libc.c` (differential) | partial: the functions in LOADING.md and RUNTIME.md §3 work with glibc `FILE*`; code reading Darwin `FILE` fields (`getc`/`putc` macros, `__sF`) does not | glibc is linked dynamically |
| POSIX file and process APIs (`open`, `stat`, `readdir`, `fcntl`, `fork`, `wait`, `posix_spawn`) | A | documented | glibc | none | `runtime/files.nc`, `runtime/convert.nc`, `runtime/signals.nc` (flags, `stat$INODE64` from `statx`, Darwin `dirent`, `flock`, wait statuses) | `fcntl.h`, `unistd.h` (no `stat`/`dirent` headers yet) and link stubs (SDK.md) | `test_runtime`; `tests/run/programs/files.c`, `signals.c` | partial: files, directories, `stat`, `fcntl` (RUNTIME.md §3), `fork`, `wait*`; no `exec*`/`posix_spawn` of Mach-O programs, no 32-bit-inode `stat` | — |
| errno values and messages | A | documented | glibc | none | `runtime/libc.nc` (translation around each shim), `runtime/errors.nc` (`strerror`, `strerror_r`, `perror`) | `errno.h` (Darwin values) and link stubs (SDK.md) | `test_runtime`; `tests/run/programs/errors.c`, `files.c` | partial: shims report Darwin values; directly bound functions leave Linux's (the same values for what they set) | — |
| time and Mach time (`clock_gettime`, `mach_absolute_time`, `mach_timebase_info`) | A | documented | glibc | none | `runtime/time.nc`; `time`, `gettimeofday`, `localtime`... bound directly | none | `test_runtime`; `tests/run/programs/sysinfo.c` | partial: Darwin clock ids and Mach time (RUNTIME.md §4) | — |
| system information (`uname`, `sysctl`, `sysctlbyname`, `_NSGet*`, `getprogname`) | A (`sysctl` names partly documented) | partial | xnu (APSL) for names | none | `runtime/sysinfo.nc` | none | `test_runtime`; `tests/run/programs/sysinfo.c` | partial: the names in RUNTIME.md §5; reports Darwin 20.6.0 / macOS 11.6 | Names and numbers are interface facts |
| signals (`sigaction`, `signal`, masks, `kill`) | A | documented | glibc | none | `runtime/signals.nc` (number mapping, host trampoline) | none | `test_runtime`; `tests/run/programs/signals.c` | partial: handlers without `SA_SIGINFO`; Quasar keeps SEGV/BUS/ILL/FPE/TRAP/SYS (RUNTIME.md §6) | — |
| BSD syscalls (raw `0x2000000\|n`) | B (numbers published only in xnu `syscalls.master`) | partial | xnu (APSL); Darling | none | trap (`cpu/trap.nc`) and dispatcher (`runtime/syscalls.nc`) | none | `test_trap`; `tests/run/programs/syscalls.c` | partial: 25 calls translated (RUNTIME.md §8); the rest return ENOSYS | Numbers are facts read from open-source xnu |
| Mach traps and Mach IPC (`mach_msg`, ports, `task_self_trap`) | A (`mach/*.h` in open-source xnu); behaviour partial | partial | xnu (APSL); Darling darlingserver (GPL-3.0) | none | `runtime/syscalls.nc` (class 1), `runtime/time.nc` | none | `test_trap`; `tests/run/programs/syscalls.c`, `sysinfo.c` | partial: port-name traps (fixed names) and Mach time; no `mach_msg`, `vm_allocate` | — |
| pthreads (Darwin layout: 64-byte mutex, static initialisers) | A | documented | glibc (layout differs); Apple libpthread (APSL) | none | `runtime/threads.nc` | none | `tests/run/programs/threads.c`, `thread-crash.c`; `tests/validate/programs/threads.c` (differential) | partial: threads, mutexes (all static initialisers), condition variables, read-write locks, once, keys (RUNTIME.md §7); no cond/rwlock attributes, process-shared objects | Signatures are interface facts |
| TSD / `%gs` thread-local layout | B (slots fixed by xnu/libpthread sources) | partial | Apple libpthread (APSL) | none | `%gs` base per thread (`cpu/guest.nc`, `runtime/threads.nc`) | none | `test_cpu`; `tests/run/programs/threads.c` (`%gs:0` in a new thread) | partial: every guest thread has a TSD block whose slot 0 points to itself; other slot contents not set | — |
| commpage | B (layout in xnu `cpu_capabilities.h`) | partial | xnu (APSL) | none | reserved read-only page at `0x7fffffe00000` (`memory/space.nc`) | none | `test_memory` | partial: reserved (Phase 3); contents not set yet | — |
| memory mapping (`mmap`, `munmap`, `mprotect`) | A | documented | glibc | none | `runtime/syscalls.nc` through `memory/space.nc` | none | `tests/run/programs/syscalls.c` | partial: anonymous, file and shared mappings; `MAP_FIXED` cannot replace existing guest memory yet | — |
| malloc zones (`malloc_zone_*`) | A | documented | Apple libmalloc (APSL) | none | none | none | none | planned | — |
| libdispatch (GCD) | A | documented | swift-corelibs-libdispatch (Apache-2.0; not used, LD-006) | `include/dispatch/dispatch.h` | `objc/gcd.nc` (NovaC: queues, groups, semaphores, once, after, apply, time, queue-specific data, timer sources; 61 libSystem symbols) | header, libSystem stubs | `tests/unit/test_dispatch.nc`, `tests/foundation` (`dispatch.m`) | partial: FOUNDATION.md F5a (no file-descriptor sources, dispatch I/O or dispatch data) | Written from Apple's public documentation |
| Blocks runtime (`_Block_copy`, `_NSConcreteStackBlock`) | A (clang Block ABI spec) | documented | Apple libclosure (APSL); compiler-rt BlocksRuntime (Apache-2.0 with LLVM exception) | none | none | none | none | planned (Phase 6) | — |
| `os_log` / unified logging | A (API) / B (wire format) | partial | Darling (GPL) | none | none | none | none | planned (log to stderr) | — |
| notify, xpc, launchd interfaces | B (xpc partly documented) | partial | Darling libxpc (submodule, licence not inspected) | none | none | none | none | planned (later) | — |

## 2. Core frameworks

| API/framework | Category | Interface status | Existing implementation | Declarations | Runtime | Developer SDK | Test coverage | Compatibility status | Legal notes |
|---|---|---|---|---|---|---|---|---|---|
| Objective-C runtime (Apple ABI v2 metadata, `objc_msgSend`) | A (runtime API) / B (metadata layout, documented only by objc4 source) | partial | objc4 (APSL, not read); libobjc2 (MIT, different ABI) | `include/objc/` (`objc.h`, `runtime.h`, `message.h`, `NSObject.h`, `objc-sync.h`, `objc-exception.h`), `include/Block.h` | `objc/` (NovaC: metadata reader, classes, assembly `objc_msgSend` with method cache, NSObject, ARC, weak references, blocks, forwarding, exceptions with a NovaC unwinder; 112 libobjc symbols) | headers, `libobjc.tbd`, samples `zoo.m`, `shelter.m`, `tasks.m` (SDK.md) | `tests/objc/runtime.sh`, `tests/unit/test_objcrt.nc`, `tests/macho` | partial: O1–O7 of OBJC_RUNTIME.md §7 (which programs run: COMPATIBILITY_REPORT.md §2a) | Written from Apple's public documentation and observed clang output |
| CoreFoundation (CFString, CFArray, CFDictionary, CFRunLoop) | A | documented | Apple CF-Lite (APSL); darling-corefoundation (MPL-2.0 + per-file); swift-corelibs-foundation's CF (Apache-2.0) | `include/CoreFoundation/` | `libraries/cf/` (425 symbols: base, CFString with formats, Unicode case mapping, normalization, folding and trimming, CFNumber/Boolean/Null, CFData, CFArray, CFDictionary, CFSet, CFBag, CFCharacterSet, CFError, CFUUID, CFDate, CFTimeZone, CFCalendar, CFLocale, CFURL, CFBundle, CFPropertyList, CFPreferences, CFFileDescriptor (APPKIT.md A1); `support/plist.nc` reads XML, binary and OpenStep property lists and writes XML and binary) | headers, link stubs and NovaC bindings (SDK.md) | `tests/unit/test_frameworks.nc`; `tests/frameworks` (cf-strings, cf-collections, negative cases) | partial (FRAMEWORKS.md §2–4); CFLocale has en_US_POSIX data only; no Mach-port sources, CFStream, CFNotificationCenter or CF formatters | Written from Apple's documentation; no code copied |
| Foundation (NSString, collections, NSData, NSDate, NSURL, NSError) | A | documented | GNUstep base (LGPL-2.1); darling-foundation (LGPL-2.1); Cocotron (MIT); PureDarwin (MPL/BSD) | `include/Foundation/` (C functions; in Objective-C, 77 classes) | `libraries/foundation.nc` (14 C functions) and `objc/f*.nc` (NSString, NSNumber, NSNull, NSArray, NSDictionary, NSData and mutable forms, NSEnumerator, NSException, NSAutoreleasePool, NSMethodSignature, NSInvocation, NSSet/NSMutableSet/NSCountedSet, NSOrderedSet, NSIndexSet, NSCharacterSet, NSError, NSUUID, NSSortDescriptor, NSValue structures, NSScanner, NSDate, NSTimeZone, NSCalendar, NSDateComponents, NSDateInterval, NSISO8601DateFormatter, NSLocale, NSProcessInfo, NSURL, NSURLComponents, NSURLQueryItem, NSFileManager, NSDirectoryEnumerator, NSFileHandle, NSBundle, NSPropertyListSerialization, NSJSONSerialization, NSUserDefaults, NSCoder, NSKeyedArchiver, NSKeyedUnarchiver, NSRunLoop, NSTimer, NSNotification, NSNotificationCenter, NSThread, NSLock, NSRecursiveLock, NSCondition, NSConditionLock, NSOperation, NSBlockOperation, NSOperationQueue, key-value coding and observing, NSPredicate, NSComparisonPredicate, NSCompoundPredicate, NSExpression, NSUndoManager, NSRegularExpression, NSTextCheckingResult, NSNumberFormatter, NSByteCountFormatter, NSDateFormatter, NSAttributedString, NSMutableAttributedString, NSTask, NSPipe, performSelector after a delay and on threads; file reading and writing for NSData and NSString; NSString's text, encoding and path methods; toll-free bridged over CF) | headers, link stubs, NovaC bindings for the C functions, samples `library.m`, `glossary.m`, `tasks.m`, `journal.m`, `workshop.m`, `toolbox.m` (SDK.md) | `tests/frameworks`, `tests/foundation` (foundation, sets, charsets, misc, text, dates, calendar, locale, process, url, files, bundle, plist, json, defaults, archive, localize, dispatch, runloop, threads, operations, kvc, kvo, predicate, undo, regex, numfmt, datefmt, attr, task, mrc, leaks), `tests/objc/runtime.sh` (forward, foundation-errors) | partial: basic classes (FRAMEWORKS.md §5, §5a); no asynchronous operations, no KVO of collection mutations, no predicate functions, no regular expression look-behind, formatters with English (en_US_POSIX) data only, no CFNotificationCenter; each class's status, what it lacks and its test: COMPATIBILITY_REPORT.md §2b (the planned items of F1–F7 in FOUNDATION.md) | Binary compatibility needs Apple's class layouts; Quasar's are its own |
| Security / CommonCrypto | A (API) | documented | Apple open-source Security, CommonCrypto (APSL) | none | none | none | none | planned (later) | — |
| CFNetwork / NSURLSession | A | documented | Darling cfnetwork (licence not inspected) | none | none | none | none | planned (later) | — |
| SystemConfiguration | A | documented | Apple configd (APSL) | none | none | none | none | planned (later) | — |
| IOKit (user-space `IOServiceGetMatchingService` and others) | A (API) / B (driver properties) | partial | Apple IOKitUser (APSL) | none | none | none | none | planned (later, `devices/`) | — |

## 3. Application frameworks and graphics

| API/framework | Category | Interface status | Existing implementation | Declarations | Runtime | Developer SDK | Test coverage | Compatibility status | Legal notes |
|---|---|---|---|---|---|---|---|---|---|
| AppKit (NSApplication, NSWindow, NSEvent, NSMenu, controls) | A | documented | Cocotron (MIT); GNUstep gui (LGPL-2.1); darling-appkit (GPL-3.0); PureDarwin (MPL/BSD claim) | `include/AppKit/` (`NSBeep`; in Objective-C the text classes, `NSColor`, `NSBezierPath`, `NSImage`, `NSGraphicsContext`, `NSResponder`, `NSView`, `NSWindow`, `NSEvent`, `NSTrackingArea`, `NSScreen`, `NSCursor`, `NSApplication`, `NSPasteboard`, string drawing) | `cocoa/` (119 symbols: `appkit.nc` and its parts `textkit`, `nscolor`, `bezier`, `nsimage`, `view`, `window`, `event`, `application`, `pasteboard`; the GTK 4 backend `gtkwin`) | headers, stubs (SDK.md); `NSBeep` binding | `tests/unit/test_frameworks.nc`; `tests/appkit` (text, drawing, views, events, pasteboard in five builds; events driven by a script with a snapshot); `tests/window` (under headless labwc: windows, input, clipboard, appearance) | partial (FRAMEWORKS.md §7–§7d): text, drawing, the application core, windows on the desktop through GTK 4 (AD-3), input, the pasteboard; planned: APPKIT.md A6–A9 (controls, menus, containers, panels, documents, nibs) | No Apple artwork, fonts or branding may be copied (APPKIT.md rules) |
| CoreGraphics (Quartz 2D) | A | documented | Cocotron (MIT); PureDarwin (project claim) | `include/CoreGraphics/` | `graphics/` (237 symbols: geometry, affine transforms, colour spaces, `CGColor`, `CGGradient`, `CGPath`, `CGImage`, `CGDataProvider`, RGB/gray 8-bit bitmap contexts drawn with cairo: fills, strokes, dashes, clipping, gradients, images, blend modes, shadows, transparency layers; the text matrix and position) | headers, link stubs and NovaC bindings (SDK.md) | `tests/unit/test_frameworks.nc`; `tests/frameworks` (graphics, drawing, images, effects, text, no-cairo) | partial (FRAMEWORKS.md §6); text through CoreText only (no `CGFont`, glyph drawing or text modes other than fill), no patterns, image masks, `CGLayer`, PDF yet (APPKIT.md A3 and later) | — |
| ImageIO (`CGImageSource`, `CGImageDestination`) | A | documented | none used (PNG through cairo, JPEG through gdk-pixbuf, both Debian libraries opened with `dlopen`) | `include/ImageIO/` | `graphics/imageio.nc` (21 symbols: PNG and JPEG, one image per source or destination, three properties) | headers, link stubs and NovaC bindings (SDK.md) | `tests/frameworks` (images, images-nopixbuf); validation `imagecheck` on mutated PNG and JPEG | partial (FRAMEWORKS.md §6a); no GIF, TIFF, HEIC, metadata, incremental loading or thumbnails | cairo (LGPL-2.1/MPL-1.1) and gdk-pixbuf (LGPL-2.1) are loaded at run time, not bundled |
| CoreText | A | documented | none used (Pango, HarfBuzz and fontconfig, Debian libraries opened with `dlopen`) | `include/CoreText/` | `graphics/font.nc`, `line.nc`, `paragraph.nc`, `frame.nc` (93 symbols: fonts and descriptors by AD-6's name table, lines and runs, paragraph styles, framesetters and frames) | headers, link stubs and NovaC bindings (SDK.md) | `tests/unit/test_frameworks.nc`; `tests/frameworks` (text, text-nopango) | partial (FRAMEWORKS.md §6b); no truncation, typesetters, glyph drawing, vertical text, tab stops | Apple fonts are not bundled (APPKIT.md AD-6); Pango (LGPL-2.1+), HarfBuzz (MIT) and fontconfig (MIT) are loaded at run time, not bundled |
| QuartzCore / Core Animation | A | documented | PureDarwin (project claim) | none | none | none | none | planned (later); not in APPKIT.md beyond layer-backed drawing | — |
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
