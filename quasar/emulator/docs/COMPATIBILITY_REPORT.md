# Compatibility report (Phase 8)

Date: 2026-12-13. Emulator: `quasar 0.1.0-dev`. NovaC: `dev`, commit
`0af1f0a`. Host: x86_64 Linux 6.18, glibc 2.39, clang and ld64.lld 18.1.3,
valgrind 3.22. Method: VALIDATION.md. Reproduce with `make validate`.

## Summary

- **Quasar does not run macOS applications in general.** Two unmodified
  binaries built by Apple's toolchain run, both from Platypus 5.3: the
  command-line tool `platypus_clt`, and `ScriptExec`, the small AppKit
  application it builds around a script, tested with the offscreen
  backend (§2d, REAL_APPLICATIONS.md R3–R5). No other application of the
  surveyed material loads, and no Swift or C++ program has been run.
  Objective-C programs built with clang run when they use
  their own classes, NSObject, blocks, exceptions and the Foundation
  classes §2b lists as working or partial (§2a, §2b, OBJC_RUNTIME.md
  §7.5, FOUNDATION.md); AppKit's text, drawing and application-core
  classes run (APPKIT.md A3, A4), offscreen under a test script or on
  the desktop through GTK 4 (A5: windows, keys, pointer, the clipboard,
  tested under a headless compositor), and so do the controls, menus,
  tables, text views, alerts, panels and documents of A6–A8, class by
  class as §2c lists them. Interfaces are built in code or loaded from
  nibs (A9: the classes NIBS.md lists; with the controls' bindings,
  `NSUserDefaultsController`, the object and array controllers and the
  tables' bindings, A11a–A11c); of the 52 studied nibs of
  open-source applications, 28 load whole (A12d) and 39 with stand-ins
  for the applications' own classes (A13c; a stand-in has none of its
  class's behaviour), and the applications themselves do not run here (their own classes are
  program code Quasar does not have: VLC needs libvlc, Cyberduck Java).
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
| CoreGraphics | geometry, affine transforms, colour spaces, colours, gradients, paths, images and data providers; bitmap contexts drawn with cairo (fills, strokes, clipping, gradients, images, blend modes, shadows, transparency layers) | `tests/frameworks` (`graphics`, `drawing`, `images`, `effects`, `no-cairo`), SDK `draw.c`, `shapes.nc` |
| ImageIO | PNG (cairo) and JPEG (gdk-pixbuf) image sources and destinations, one image each; damaged files refused | `tests/frameworks` (`images`, `images-nopixbuf`), validation `imagecheck` |
| CoreText | fonts by Apple's names mapped to the host's (AD-6), metrics and glyphs, lines and runs shaped by HarfBuzz (right to left, joining, marks), paragraph styles, framesetters and frames, drawing into bitmap contexts; without Pango, refused with a warning | `tests/frameworks` (`text`, `text-nopango`) |
| AppKit | `NSBeep`; the text classes and string drawing (A3); `NSColor`, `NSBezierPath`, `NSImage`, `NSGraphicsContext`, `NSAffineTransform`; `NSApplication`, `NSResponder`, `NSView`, `NSWindow`, `NSEvent`, `NSTrackingArea`, `NSScreen`, `NSCursor`, offscreen driven by the AD-10 script (A4) or on the desktop through GTK 4 with input, cursors, full screen and the appearance (A5); `NSPasteboard` (strings, data, URLs; the general one shared with the desktop's clipboard); controls (buttons, text fields with a field editor, sliders, steppers, segmented controls, boxes, image views, progress indicators) and menus (validation, key equivalents, context menus, pop-up buttons, a menu bar drawn in each window: AD-8 (a)) (A6); scroll views, view-based tables and outlines, Auto Layout with Quasar's solver, stack, split and tab views, view and window controllers, TextKit 1 and `NSTextView` with the standard key bindings and undo (A7); `NSPanel`, `NSAlert`, modal sessions and sheets, `NSSavePanel` and `NSOpenPanel` (GTK's file dialog, or the script's answer), `NSWorkspace` over GIO, window frame autosave, `NSDocument` and `NSDocumentController`, drag and drop between the views and windows of an application (A8); nibs (A9: decoded, connected, `NSMainNibFile`); the controls' bindings and `NSUserDefaultsController` (A11a, A11b); `NSObjectController`, `NSArrayController` and the tables' bindings (A11c); no drags between applications | `tests/frameworks`, `tests/appkit` (`text.m`, `drawing.m`, `views.m`, `events.m` with a snapshot, `pasteboard.m`; `controls.m`, `fields.m`, `menus.m`, `scroll.m`, `tables.m`, `layout.m`, `containers.m`, `textview.m`, `modal.m` scripted with snapshots in both appearances; `panels.m`, `dragdrop.m` and the document-based `documents.m` (Notes.app) scripted), `tests/window` (under headless labwc, with a sheet, a modal alert and GTK's file dialogs) |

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
| Foundation's other classes (F1–F7): see §2b, class by class | `tests/foundation`, SDK samples `glossary.m`, `journal.m`, `workshop.m`, `toolbox.m` |
| An application bundle, `Notes.app`, built with the packaged SDK, installed in the image, listed by `quasar list`, run by `quasar open` and started from QuasarOS Launcher in the desktop session; it keeps a default in, and writes a file to, FD-4's library and runs a timer (F8) | image test (docs/IMAGE.md §5) |
| An AppKit application, `Checklist.app` (SDK sample `checklist.m`), built with the packaged SDK and installed in the image: listed as graphical, given an entry without a terminal (DESKTOP.md DD-12), started from QuasarOS Launcher, shown in the dock under its entry by its app ID, driven with keys and clicks through the compositor (typing, check boxes, a sheet answered with Return, Ctrl+Q), its items kept in the user defaults; screen dumps in the dark and light themes (A10) | image test (docs/IMAGE.md §5) |

**Stopped as on macOS** (exit status 134, macOS's message): an unknown
selector without Foundation, an exception no `@catch` takes, a weak
reference to an object in its `dealloc` or whose class refuses them
(`runtime.sh`: unknown, throw, foundation-errors, weak-dealloc,
weak-refused).

**Refused at load** (status 5 or 7, with the reason):

| Program | Status | Test |
|---|---|---|
| uses a Foundation class Quasar does not have (the test uses NSXMLDocument and NSUserNotification) | 5, naming the missing symbols | `runtime.sh` (missing-classes) |
| garbage-collected image | 5 | `runtime.sh` (gc) |
| Swift | 5 | `runtime.sh` (swift) |
| superclass that is not an Objective-C class Quasar knows | 5 | `runtime.sh` (fake-base) |
| damaged class list | 7 | `runtime.sh` (bad-classlist) |

**Does not run, not tested:** nibs with the bindings Quasar does not
provide (NIBS.md §16, refused by name), tree and dictionary controllers, help anchors, storyboards or
classes outside NIBS.md's list (APPKIT.md A9, refused with the reason), and the
classes §2c lists as missing; AppKit at scale factors above 1 and on more than one screen; AppKit
on a GPU-rendered or X11 desktop (tested only under labwc with pixman
and GTK's cairo renderer) (FRAMEWORKS.md §7), Objective-C++ and C++
(no libc++), arm64 code, programs built by Apple's toolchain against
Apple's SDK (not tried: Quasar may not use Apple's SDK). No application
distributed for macOS has been run.

## 2b. Foundation classes (2026-12-22, FOUNDATION.md F8)

Every class and function group of FOUNDATION.md §2, after milestones
F1–F7. "Working" means the scope §2 and §4 give for it is implemented
and tested; "partial" names what is missing (each item is recorded as
planned in that milestone's record in FOUNDATION.md §7); "missing"
means not implemented. The tests are `tests/foundation` programs (most
built five ways: for macOS 10.13, 11 and 14, at -O0, and with chained
fixups, and checked against one expected output), `test_frameworks`
for the C layer, and the SDK samples (`tests/sdk`, at -O0 and -O2).
Output is checked against what the macOS documentation describes, not
against a Mac (no Mac is available, §7); where Quasar's output is a
choice, FOUNDATION.md records it (OW-1).

| Class or group | Status | What is missing | Tests |
|---|---|---|---|
| `NSSet`, `NSMutableSet`, `NSCountedSet` | working | — | sets, glossary.m |
| `NSOrderedSet`, `NSMutableOrderedSet` | working | its key-value coding collection forms (see KVC) | sets, glossary.m |
| `NSIndexSet`, `NSMutableIndexSet` | working | — | sets |
| `NSCharacterSet`, `NSMutableCharacterSet` | working | — (the description is Quasar's own) | charsets, glossary.m |
| `NSValue` with `NSRange`, `NSPoint`, `NSSize`, `NSRect` | working | — | misc |
| `NSError` | working | — | misc, files, journal.m |
| `NSUUID` | working | — | misc |
| `NSSortDescriptor` | working | — | misc, kvc, glossary.m |
| NSString's text, encoding and path methods | working | locale-aware comparison beyond the root locale | text, glossary.m |
| `NSScanner` | working | — | text, glossary.m |
| `NSDate` | working | — | dates |
| `NSTimeZone` | partial | abbreviations other than UTC and GMT, `abbreviationDictionary`, localized names | dates (and the system-zone cases in `tests/foundation/run.sh`) |
| `NSCalendar`, `NSDateComponents` | partial | calendars other than Gregorian and ISO 8601; CFCalendar's variadic functions | calendar, journal.m |
| `NSDateInterval`, `NSISO8601DateFormatter` | working | — | calendar, journal.m |
| `NSLocale` | partial | locale data: every locale has en_US_POSIX's (FD-6); display names (OW-3); `availableLocaleIdentifiers` is en_US_POSIX alone | locale |
| `NSProcessInfo` | working | — (thermal state is always nominal) | process |
| `NSURL` | partial | path styles other than POSIX; loading anything but files (networking is not planned, FD-11) | url, journal.m |
| `NSURLComponents`, `NSURLQueryItem` | working | — | url |
| `NSFileManager`, `NSDirectoryEnumerator` | working | — (listings are sorted; the creation date is the status-change time) | files, journal.m |
| `NSFileHandle` | working | — | files, toolbox.m |
| `NSSearchPathForDirectoriesInDomains`, `URLsForDirectory:inDomains:` (FD-4) | working | — | files; the image test's Notes.app |
| `NSBundle` | partial | loading code from a bundle | bundle |
| `NSPropertyListSerialization` | working | the stream methods (there is no `NSStream`) | plist, journal.m |
| `NSJSONSerialization` | partial | the JSON5 and top-level-dictionary reading options; the stream methods | json, journal.m |
| `NSUserDefaults` | partial | `setURL:forKey:`, `URLForKey:`, `NSUserDefaultsDidChangeNotification` | defaults; the image test's Notes.app |
| `NSCoder`, `NSKeyedArchiver`, `NSKeyedUnarchiver` | partial | unkeyed coding, `classForKeyedArchiver`, `awakeAfterUsingCoder:`, delegates, class-name mappings | archive, journal.m |
| `.strings` files, `NSLocalizedString` | partial | `.stringsdict` plurals | localize |
| libdispatch (FD-5) | partial | signal, process and the other source types (read and write sources on descriptors are done, APPKIT.md A1), dispatch I/O, dispatch data, `dispatch_block_create` | dispatch, descriptors, workshop.m |
| `NSRunLoop`, `NSTimer` | partial | `NSPort`, `NSMachPort` | runloop, workshop.m; the image test's Notes.app |
| `NSNotificationCenter`, `NSNotification` | partial | `NSNotificationQueue`, `NSDistributedNotificationCenter` | threads, workshop.m |
| `NSThread`, `NSLock`, `NSRecursiveLock`, `NSCondition`, `NSConditionLock`, `performSelector:` after a delay and on threads | working | — | threads |
| `NSOperation`, `NSBlockOperation`, `NSOperationQueue` | partial | asynchronous operations; `addBarrierBlock:`, `progress`, `underlyingQueue`; quality of service is kept, not applied | operations, workshop.m |
| Key-value coding | partial | `mutableArrayValueForKey:` and the other mutable proxies, `validateValue:forKey:error:` | kvc, workshop.m |
| Key-value observing | partial | changes of collections (they need the mutable proxies), `observationInfo`, automatic notification of structure setters and of bridged CF objects | kvo, workshop.m |
| `NSPredicate`, `NSComparisonPredicate`, `NSCompoundPredicate`, `NSExpression` | partial | `FUNCTION()`, aggregate functions, `SUBQUERY`, indexing, `expressionWithFormat:`, NSCoding | predicate, regex (MATCHES), workshop.m |
| `NSUndoManager` | partial | `undoNestedGroup`, `runLoopModes`, discardable actions | undo, workshop.m |
| `NSValueTransformer` | partial | `NSUnarchiveFromData`, `NSSecureUnarchiveFromData` | `tests/appkit` (`bindings.m`) |
| `NSUserDefaultsDidChangeNotification` | done | — | `tests/foundation` (`defaults.m notify`: set, removed, domains; not for registered defaults or another defaults object) |
| `NSRegularExpression`, `NSTextCheckingResult` | partial | look-behind; set operations, scripts and binary properties in classes; `\G`, `\X`, `\N{...}` | regex, toolbox.m |
| `NSNumberFormatter` | partial | locale data beyond en_US_POSIX; NSDecimalNumber results; plural and accounting currency styles; padding | numfmt, toolbox.m |
| `NSDateFormatter` | partial | locale data beyond en_US_POSIX; `dateFormatFromTemplate:options:locale:`; relative formatting | datefmt, journal.m |
| `NSByteCountFormatter` | working | — | numfmt, toolbox.m |
| `NSAttributedString`, `NSMutableAttributedString` | partial | `mutableString` as a live proxy, NSCoding, HTML and RTF | attr, toolbox.m |
| `NSTask`, `NSPipe` | partial | process groups and sessions; quality of service is kept, not applied | task, toolbox.m |
| CFNumberFormatter, CFDateFormatter, CFAttributedString, CFNotificationCenter | missing | the CF types of the formatters, attributed strings and notifications (the Objective-C classes exist) | — (programs using them are refused at load, naming the symbol) |

Not in the plan, so not implemented (FOUNDATION.md §6): networking
(`NSURLSession`, `NSURLConnection`, `NSStream`), distributed objects,
XPC, AppleScript, Spotlight, iCloud, `NSXMLDocument`,
`NSUserNotification`, `NSHost` lookups, `NSPort` messaging.

**Validation of the Foundation programs (F8).**
- *Stability:* the 26 programs of `tests/foundation`'s main loop (the macOS 11 build of
  each) and the eight Objective-C SDK samples (-O2) are now in
  VALIDATION.md's stability runs: each runs `VALIDATE_RUNS` times and
  every run must equal the first.
- *Differential:* VALIDATION.md's differential tests compare a Mach-O
  build with a native Linux build of the same C program. Foundation
  programs have no native counterpart on Linux (Quasar does not use
  GNUstep, and no Mac is available), so for them the comparison is
  between Quasar's builds: the five builds of each program must give the
  same output, which is also the expected file. This finds differences
  between deployment targets, optimisation levels and link modes, not
  differences from macOS.

## 2c. AppKit classes (2026-12-27, APPKIT.md A10)

Every area and class of APPKIT.md §2, after milestones A1–A10 (A9, nibs,
done 2026-12-28). "Working", "partial" and "missing" mean
what they mean in §2b; what is missing is recorded as planned in the
milestone's record (APPKIT.md §7) and in FRAMEWORKS.md §7–§7i. The tests
are `test_frameworks` (`tests/frameworks`, the C layer), the
`tests/appkit` programs (each built five ways, driven offscreen by its
AD-10 script, most with snapshots in both appearances compared exactly),
`tests/window` (on the desktop through GTK 4 under a headless labwc) and
the SDK samples (`tests/sdk`). Output and pictures are checked against
what Apple's documentation describes and against Quasar's own reviewed
images, not against a Mac.

| Class or group | Status | What is missing | Tests |
|---|---|---|---|
| `CFRunLoop` waits on descriptors, `CFFileDescriptor`, dispatch read and write sources | working | kqueue, dispatch's signal, process, vnode and memory-pressure sources, dispatch I/O | frameworks (runloop), poster.c |
| `CGPath`, `CGMutablePath`, stroking, fill rules, clipping | partial | `CGPathCreateCopyByStrokingPath` and `...ByDashingPath` | frameworks (drawing) |
| `CGColor`, `CGColorSpace`, `CGGradient` | partial | colour management (spaces are tags; no conversion between profiles) | frameworks (drawing) |
| `CGImage`, data providers, bitmap contexts | partial | image masks, patterns | frameworks (images), poster.c |
| `CGImageSource`, `CGImageDestination` (ImageIO) | partial | formats other than PNG and JPEG | frameworks (images, images-nopixbuf), poster.c |
| Blend modes, shadows, transparency layers | working | — | frameworks (effects) |
| `CGLayer`, PDF contexts | missing | (planned) | — |
| `CTFont`, `CTFontDescriptor` | partial | glyph and path drawing (`CTFontDrawGlyphs`, `CTFontCreatePathForGlyph`), font collections, descriptor matching | frameworks (text), text.m |
| `CTLine`, `CTRun`, `CTFramesetter`, `CTFrame`, `CTParagraphStyle` | partial | truncation, typesetters, vertical text, tab stops, drawing modes other than fill | frameworks (text), text.m, poster.c |
| `NSFont`, `NSFontDescriptor`, `NSParagraphStyle`, string drawing and measuring | working | — | text.m |
| `NSFontManager` | missing | (planned, with the font panel) | — |
| `NSApplication`, `NSApplicationMain`, `NSResponder` | partial | storyboards (`NSMainStoryboardFile`, status 5), global event monitors (return nil); the main nib is loaded (A9d) | views.m, events.m, controls.m, checklist.m, the image test |
| `NSEvent` | working | — | events.m, fields.m, tests/window |
| `NSWindow` | partial | scale factors above 1, more than one screen, window levels and ordering on the desktop | views.m, events.m, modal.m, panels.m, tests/window |
| `NSView`, `NSTrackingArea`, cursor rectangles | partial | layers (`wantsLayer` is kept and ignored) | views.m, events.m |
| `NSGraphicsContext`, `NSColor`, `NSBezierPath`, `NSAffineTransform` | working | — | drawing.m |
| `NSImage`, `NSBitmapImageRep` | partial | TIFF, PDF and EPS representations, several representations an image, template tinting, cap insets | drawing.m, pasteboard.m |
| `NSScreen`, `NSCursor`, `NSAppearance` | partial | more than one screen; scale factors above 1 | views.m, events.m, tests/window |
| `NSPasteboard` | partial | `NSPasteboardItem`, property lists, promised data, RTF | pasteboard.m, tests/window |
| `NSControl`, `NSCell`, `NSButton`, `NSBox`, `NSImageView`, `NSProgressIndicator` | partial | small and mini control sizes (drawn as regular), the bezel styles' own shapes, cell drawing methods | controls.m, checklist.m |
| `NSTextField`, `NSSecureTextField` | partial | undo in fields (each keeps its own field editor) | fields.m, checklist.m |
| Cell and control formatters (A13b) | partial | `isPartialStringValid:` while typing, attributed strings from formatters | formatters.m, test_nibcoder |
| `NSMatrix` (A12d) | partial | `tabKeyTraversesCells`, editing text cells in place, `NSMatrixDelegate`, autoscrolling | matrix.m, test_nibcoder |
| `NSTokenField`, `NSTokenFieldCell` (A12d) | partial | completions, selecting and editing tokens, drops, wrapping tokens to more lines | tokens.m, test_nibcoder |
| `NSSearchField`, `NSSearchFieldCell` (A12c) | partial | the search menu (`searchMenuTemplate`) and the recents menu, `centersPlaceholder`, `NSSearchToolbarItem` | search.m, test_nibcoder |
| `NSSlider`, `NSStepper`, `NSSegmentedControl`, `NSPopUpButton` | working | — | controls.m, fields.m, menus.m |
| `NSSliderCell`, `NSStepperCell`, `NSSegmentedCell` (A13c) | partial | the cells' drawing methods (the controls draw), `knobThickness`, circular sliders, segment menus | cells.m, test_nibcoder |
| `NSColorWell` | missing | (planned, with the colour panel) | — |
| `NSMenu`, `NSMenuItem`, validation, key equivalents, context menus | partial | menus in windows of their own and taller than their window, alternate items, item views, the services and windows menus, a global menu (AO-4) | menus.m, checklist.m, tests/window |
| `NSScrollView`, `NSClipView`, `NSScroller` | partial | rulers, magnification, elastic scrolling, the live-scroll notifications | scroll.m |
| `NSTableView` and its column, header, row and cell views | partial | cell-based tables, column resizing and moving by the user, editing in place, drag and drop, type select, group rows, animations, drawing by `style` (kept, A12b) | tables.m, checklist.m, layout.m |
| `NSOutlineView` | partial | autosaving expanded items, `NSTreeController` | tables.m |
| Auto Layout (`NSLayoutConstraint`, anchors) | partial | the visual format language, layout guides and margins, multi-line text's baselines, right-to-left (baselines since A12b) | layout.m |
| `NSStackView`, `NSSplitView`, `NSTabView` | partial | gravity areas other than leading, holding priorities, autosaving, tab images and keyboard navigation | layout.m, containers.m |
| `NSViewController`, `NSWindowController` | partial | presentations, segues, storyboards; their nibs are loaded (A9d) | containers.m, documents.m |
| `NSTextView`, `NSTextStorage`, `NSLayoutManager`, `NSTextContainer` | partial | find, spelling, marked text and input methods' composition, links and attachments, rich pasteboard types, several containers | textview.m |
| `NSPanel`, `NSAlert`, modal sessions, sheets | partial | critical alerts, sheets of sheets, the legacy sheet method, the alert's help button | modal.m, checklist.m, tests/window |
| `NSSavePanel`, `NSOpenPanel` | partial | `allowedContentTypes`, the delegate, accessory views | panels.m, checklist.m, tests/window |
| `NSWorkspace` | partial | icons for files, running applications, notifications | panels.m |
| Window frame autosave | working | — | panels.m, checklist.m |
| `NSDocument`, `NSDocumentController` | partial | autosaving and versions, the recent documents list, reviewing unsaved documents at termination, `NSFileWrapper` | documents.m |
| Drag and drop (`NSDraggingSource`, `NSDraggingDestination`, sessions and items) | partial | drags between applications and between an application's windows on the desktop, the dragging image, file promises | dragdrop.m |
| `NSSound` | missing | (planned) | — |
| Interface files (`NSNib`, `loadNibNamed:owner:topLevelObjects:`, `NSMainNibFile`) | partial | help connectors (refused), the bindings Quasar does not provide (refused by name, NIBS.md §16), storyboards, classes outside NIBS.md's list (refused by name) | `test_nibcoder`, `tests/appkit` (`nibapp.m`: NibApp.app started from its main nib; a missing or refused main nib stops with status 5), `tests/appkit/nibs` (the 52 studied nibs decoded, compared with their `.xib`, loaded), VALIDATION.md's robustness runs |
| Cocoa bindings (`NSKeyValueBindingCreation`: `bind:toObject:withKeyPath:options:`, `unbind:`, `infoForBinding:`, `exposedBindings`, `+exposeBinding:`, `valueClassForBinding:`; the markers, `NSIsControllerMarker`) | partial | the bindings of pop-up buttons and segmented controls, a search field's `recentSearches`, `textColor`, `font`; the controllers' `contentArrayForMultipleSelection`, `contentValues`, `sortDescriptors`; `optionDescriptionsForBinding:` | `tests/appkit` (`bindings.m`: transformers, validation, model to view and back through its script, Sparkle's `SUStatus.nib` and `SUAutomaticUpdateAlert.nib` with an owner), `test_nibcoder` (nibs with bindings and their refusals) |
| `NSController`, `NSUserDefaultsController` (`values`, initial values, applying immediately or on `save:`, `revert:`, `revertToInitialValues:`, `hasUnappliedChanges`; the shared one in nibs) | partial | `NSController`'s `NSEditorRegistration` from the controls (the controls do not register as editors yet) | `tests/appkit` (`bindings.m`: a checkbox and a text field bound to `values.<key>`, changes made outside, Sparkle's `SUAutomaticUpdateAlert.nib`), `test_nibcoder` (the shared controller in a nib; one that is not shared a new controller, A11c; declared keys that are not strings refused) |
| `NSObjectController`, `NSArrayController` (content, `arrangedObjects` sorted and filtered, the selection proxy with its markers, `selectionIndexes`, adding, inserting and removing, the flags; `contentObject`, `contentArray` and `content` bindings set back); the tables' `content`, `selectionIndexes` and column `value` bindings (view-based tables) | partial | `NSTreeController`, `NSDictionaryController`; `NSEditorRegistration` from the controls; add: deferred to the run loop as Apple does (Quasar adds at once); rearranging when the objects' values change; cell-based tables | `tests/appkit` (`controllers.m`: both controllers, a field bound to the selection, a table bound to an array controller, Sparkle's `SUUpdatePermissionPrompt` nibs with an owner), `test_nibcoder` (an array controller decoded; unknown keys, an array key on an object controller, declared keys, a class name and a managed proxy with a key refused) |

## 2d. Unmodified application binaries (2026-12-31, REAL_APPLICATIONS.md R1–R5)

The binaries are downloaded by `tests/realapps/fetch.sh` (checksums in
`tests/realapps/fetched`) and not committed; `make realapps-test
REAL_MATERIAL=DIR` runs the checks (98).

| Binary | Result | Tests |
|---|---|---|
| Platypus 5.3 `platypus_clt` | runs: version, help, profiles, an application bundle built from a script, its own errors for wrong input; the AppleScript step fails with RD-8's warning | realapps R3 part |
| Platypus 5.3 `ScriptExec` | runs offscreen: the "Text Window" interface (the script's output in the window, its saved frame restored), "Progress Bar" (while the script runs and after), "None" (output on standard error), "Droplet" (starts and quits), the end with the script when "remain running" is off, its alert for a bundle without its script; "Web View" and "Status Menu" refused by name (status 5) | realapps R4 part: statuses, four snapshots, the windows' titles and sizes, output lines |
| Platypus 5.3 `Platypus`, Sparkle 2.9.4 (`Updater`, `Autoupdate`, the framework), Cyberduck 9.7.0, VLC 3.0.24 | do not load: libraries Quasar does not provide and missing symbols, listed per binary | `deps --survey` reports in `tests/realapps/expected` |

## 3. What does not work

**Applications and languages:**

- Objective-C: classes, messages, NSObject, ARC, weak references,
  autorelease pools, `@synchronized`, associated objects, blocks,
  exceptions (`@try`, `@catch`, `@finally`) and Foundation's basic
  classes (strings, numbers, collections, data, exceptions, invocations
  and forwarding) work (milestones O2–O6 of OBJC_RUNTIME.md §7), tested
  on programs built with clang, and so do the Foundation classes of
  FOUNDATION.md F1–F7, with the gaps §2b lists. Programs that use a
  Foundation class or function Quasar does not have (§2b's missing row
  and FOUNDATION.md §6: networking, `NSXMLDocument` and the rest) are
  refused at load (status 5, naming the missing symbols).
- AppKit beyond FRAMEWORKS.md §7–§7j (§2c: the tree and dictionary controllers, the font and colour
  panels, `NSSound`, drags between applications and the rest it lists);
  Metal, OpenGL, Core Animation, audio and video frameworks.
  CoreText beyond FRAMEWORKS.md §6b's subset.
- Unmodified applications other than §2d's two: the surveyed ones stop
  at load (§2d); others are untried.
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

**§2d's applications:** `ScriptExec` on the desktop through GTK 4 (only
the offscreen backend runs it in tests), files dropped on its droplet,
its administrator-privileges path (RD-9 refuses the right), and
`platypus_clt`'s options beyond those R3 lists.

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

**Open (2026-12-27, APPKIT.md A10):** in one package build,
`tests/foundation`'s 25 repeated runs of `threads.m` (FOUNDATION.md F5c)
had one run in which Quasar itself was killed by SIGSEGV: the shell
reported "Segmentation fault", Quasar's guest-fault report did not
appear, and standard output was empty (not yet flushed). It has not
recurred in about 10,600 further runs: 300 in a row, 600 in four
parallel loops, 960 in sixteen loops on four CPUs, 600 with the package
build's own binaries and 8,000 in eight loops with core dumps enabled.
The empty output suggests the end of the process: the guest's `exit` is
the host C library's `exit`, which runs the host's exit handlers while
guest threads may still be running. That is a hypothesis, not a
finding; no fix is made without a reproduction.

## 6. Status of the project

- The emulator, its SDK and this validation are complete for Phases 0–8.
- The QuasarOS integration (`../../../docs/INTEGRATION.md`):
  installation, Debian packages, binfmt registration, an APT repository
  tool (publishing waits on owner decisions), the application registry
  (`quasar list`, `quasar open`, APPLICATIONS.md), a reproducible,
  boot-tested system image (`../../../docs/IMAGE.md`), and the desktop's
  milestones D1–D7 (`../../../docs/DESKTOP.md`). Not done: an installer,
  and publishing.
- **Unmodified applications** (REAL_APPLICATIONS.md R1–R5): two
  Platypus 5.3 binaries run (§2d); the later targets are planned there.
- **Before more applications can run:**
  1. the planned parts of Foundation (§2b; FOUNDATION.md F1–F8 are
     done, OBJC_RUNTIME.md O5 and O6 before them), and locale data
     beyond en_US_POSIX;
  2. the bindings of pop-up buttons and segmented controls, tree and
     dictionary controllers (APPKIT.md A11; a nib that uses them is
     refused by name) and the parts §2c lists as partial or missing;
  3. thread-local variables;
  4. libc++;
  5. arm64 code, which needs binary translation on x86_64 hosts or an
     arm64 host;
  6. lightweight generics in the SDK's headers (`NSArray<NSString *>`
     does not compile against them; the classes are not generic).
