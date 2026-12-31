# Foundation: plan for the rest of the framework

Status: **F1 done** (2026-12-20); **F2 done** (dates, time zones, calendars, locales, the process); **F3 done** (FD-4, URLs, files, bundles); **F4a done** (property lists, 2026-12-21); **F4b done** (JSON, 2026-12-21); **F4c done** (defaults, 2026-12-21); **F4 done** (F4a property lists, F4b JSON, F4c defaults, F4d keyed archives, F4e localized strings; 2026-12-21); **F5a done** (Grand Central Dispatch, LD-006, 2026-12-21); **F5b done** (run loops and timers, 2026-12-21); **F5c done** (notifications, threads, locks, performSelector; 2026-12-21); **F5 done** (F5a dispatch, F5b run loops, F5c notifications and threads, F5d operation queues; 2026-12-21); **F6 done** (F6a key-value coding, F6b key-value observing, F6c predicates, F6d undo; 2026-12-22); **F7a done** (regular expressions, 2026-12-22); **F7b done** (formatters, 2026-12-22); **F7 done** (F7a regular expressions, F7b formatters, F7c attributed strings, F7d tasks and pipes; 2026-12-22); **F8 done** (validation, 2026-12-22): **the plan is done**; what each class still lacks is in COMPATIBILITY_REPORT.md §2b and the records below. Records in §7. Plan of 2026-12-19. Foundation's basic classes
are done (OBJC_RUNTIME.md §7.5, O5–O7; FRAMEWORKS.md §5a). This file plans
the rest: what is missing, the decisions it needs, and milestones F1–F8
with the tests that prove each one.

Quasar runs no general macOS application today, and finishing this plan
will not change that alone: applications also need AppKit's classes and a
window system (planned separately). What the plan aims for is that
command-line Objective-C programs, and the non-graphical half of
applications, find the Foundation they use.

Rules that apply throughout (from the project's rules, repeated here
because Foundation is where they are easiest to break):

- Written in NovaC from Apple's public documentation and observed
  behaviour of programs Quasar runs. Apple's Foundation and
  CoreFoundation sources (CF-Lite is APSL, like objc4) are not read, and
  no Apple binary, header or asset is used or bundled.
- Other projects' code is not copied unless its license has been
  inspected and the copy is recorded (LANGUAGE_DECISIONS.md).
- A method that is declared in the SDK is implemented and tested. Nothing
  is declared as a placeholder; what is missing stays undeclared, so a
  program using it fails to link with the SDK, or is refused at load
  (status 5) when built otherwise.

## 1. Where Foundation stands (checked 2026-12-19)

| Area | State |
|---|---|
| Exported from Foundation | 51 symbols: 16 classes and their metaclasses, 14 C functions, 4 exception names, `OBJC_EHTYPE_$_NSException` (FRAMEWORKS.md §1, §5, §5a) |
| Classes | `NSString`, `NSMutableString`, `NSValue`, `NSNumber`, `NSNull`, `NSArray`, `NSMutableArray`, `NSDictionary`, `NSMutableDictionary`, `NSData`, `NSMutableData`, `NSEnumerator`, `NSException`, `NSAutoreleasePool`, `NSMethodSignature`, `NSInvocation`. Each bridged class is a CF type's class word (`objc/f*.nc`, 2,831 lines of NovaC; CF in `libraries/cf/`, 3,340) |
| CoreFoundation | base, CFString, CFNumber, CFBoolean, CFNull, CFData, CFArray, CFDictionary (127 symbols). Not available: CFRunLoop, CFURL, CFDate, CFTimeZone, CFCalendar, CFSet, CFBag, CFCharacterSet, CFAttributedString, CFLocale, formatters, property lists, CFBundle, CFPreferences, CFUUID, CFError, CFStream, CFNotificationCenter |
| Property lists | `loader/bundle.nc` reads one `<string>` value from an XML `Info.plist`; binary property lists are refused ("not supported yet") |
| libSystem (guest) | pthreads, `mach_absolute_time`, `localtime_r`, `mktime`, `strftime`, `stat`, `opendir`, `readdir`, `mkdir`, `rename`, `unlink`, `fork`, `waitpid`, `sysctl`. No `poll`, `select`, `kqueue`, sockets, `posix_spawn`, and no libdispatch (`dispatch_*`) |
| Host (Debian 13 image) | `tzdata` installed. No ICU (`libicu*`), no `locales` package. `libcurl3t64-gnutls` is present (pulled in by another package; Quasar does not use it) |
| Tests | Foundation programs live in `tests/objc/runtime.sh` (foundation, forward, exceptions, foundation-errors, missing) and `tests/sdk` (`library.m`, `tasks.m`) |

## 2. What the rest of Foundation is

Grouped by what each part depends on. "Bridged" means toll-free bridged
with a CF type on macOS; such classes get the CF type first, as in O5.

| Area | Classes and functions | Depends on | Bridged CF type | Milestone |
|---|---|---|---|---|
| Value types | `NSSet`, `NSMutableSet`, `NSCountedSet`, `NSOrderedSet`, `NSIndexSet`, `NSMutableIndexSet`, `NSCharacterSet`, `NSValue` for `NSRange`/`NSPoint`/`NSSize`/`NSRect`, `NSError`, `NSUUID`, `NSSortDescriptor` (key-less forms) | — | CFSet, CFBag, CFCharacterSet, CFError, CFUUID | F1 |
| More of NSString | splitting, replacing, trimming, case mapping beyond Latin-1, numeric values, path methods (`lastPathComponent`, `stringByAppendingPathComponent:`, `pathExtension`, `stringByStandardizingPath`, `stringByExpandingTildeInPath`), `NSScanner`, encodings to and from `NSData` | character data (FD-6) | — | F1 |
| Time and the process | `NSDate`, `NSTimeZone`, `NSCalendar` (Gregorian), `NSDateComponents`, `NSDateInterval`, `NSISO8601DateFormatter`, `NSProcessInfo`, `NSLocale` (FD-6) | tzdata on the host | CFDate, CFTimeZone, CFCalendar, CFLocale | F2 |
| Files | `NSFileManager`, `NSFileHandle`, `NSURL` (file URLs and parsing of any URL), `NSURLComponents`, `NSBundle`, reading and writing `NSData`/`NSString` with files and URLs, `NSSearchPathForDirectoriesInDomains` mapped (FD-4) | F1 (NSError), F2 (dates in attributes) | CFURL, CFBundle | F3 |
| Serialization | `NSPropertyListSerialization` (XML and binary, read and write), `NSJSONSerialization`, `NSUserDefaults`, `NSKeyedArchiver`, `NSKeyedUnarchiver`, `NSCoding`/`NSSecureCoding` for the classes Quasar provides, `.strings` files and `NSLocalizedString` | F1–F3 | CFPropertyList, CFPreferences | F4 |
| Run loop and concurrency | `NSRunLoop`, `NSTimer`, `NSNotificationCenter`, `NSNotification`, `NSThread`, `NSLock`, `NSRecursiveLock`, `NSCondition`, `NSConditionLock`, `-performSelector:withObject:afterDelay:` and the thread forms, `NSOperation`, `NSBlockOperation`, `NSOperationQueue`; libdispatch's common API (FD-5) | F2 (dates for timers) | CFRunLoop, CFRunLoopTimer, CFNotificationCenter | F5 |
| Key-value coding and observing | `valueForKey:`, `setValue:forKey:`, key paths, collection operators (`@count`, `@sum`, ...), KVO with automatic change notification, `NSSortDescriptor` with keys, `NSPredicate` (comparison, compound and string predicates from format strings), `NSUndoManager` | F1, F5 | — | F6 |
| Text and processes | `NSNumberFormatter`, `NSDateFormatter` (fixed formats and `en_US_POSIX`), `NSByteCountFormatter`, `NSRegularExpression`, `NSAttributedString` (attributes as a dictionary per range, no drawing), `NSTask`, `NSPipe` | F2, F5, FD-6, FD-10 | CFNumberFormatter, CFDateFormatter, CFAttributedString | F7 |
| Validation | SDK samples, report, image test | F1–F7 | — | F8 |

Not in this plan (§6): networking (`NSURLSession`, `NSURLConnection`,
`NSStream` over sockets), distributed objects, XPC, AppleScript, Spotlight,
iCloud, `NSXMLDocument`, `NSUserNotification`, `NSHost` lookups beyond the
local name, `NSPort` messaging, `NSSpellServer`.

## 3. Decisions

**FD-1. Language.** NovaC, like O5: CF types in `libraries/cf/`, classes
in `objc/f*.nc`, the variadic entry points through `objc/fvarargs.nc`.
Any non-NovaC part needs a LANGUAGE_DECISIONS.md entry before it is
written. FD-5 and FD-6 name the two places where one has been proposed;
both are recommended against.

**FD-2. Sources and expected behaviour.**
- Behaviour comes from Apple's API documentation (class references,
  "Property List Programming Guide", "Archives and Serializations
  Programming Guide", "Threading Programming Guide", "Key-Value Coding
  Programming Guide", "Date and Time Programming Guide"), and from
  published standards where Foundation follows one (RFC 3986 for URLs,
  RFC 8259 for JSON, ISO 8601, the TZif format of RFC 8536, the Unicode
  Character Database).
- GNUstep base (LGPL-2.1) and swift-corelibs-foundation (Apache-2.0)
  implement the same API. Their code is not copied. Reading them for
  behaviour is allowed only after their licenses are inspected and the
  reading is recorded here, so it can be audited; it is not needed for
  F1–F3.
- Where Apple's documentation does not fix the output (descriptions,
  formatted dates and numbers, error messages), tests check properties
  (round trips, ordering, equality) rather than exact text, and the
  difference from macOS is listed as unknown.
- There is no macOS host to compare with. Owner decision OW-1 (§5) asks
  whether the owner will run Quasar's own test programs on a Mac to record
  expected outputs; until then, no test claims to match macOS where the
  documentation is silent.

**FD-3. New CoreFoundation types and bridging.** Every bridged pair gets
its CF type first (functions, CF tests), then the class over it, with the
O5 pattern: the type's class word is the Objective-C class, so one object
answers both APIs. Classes without a CF counterpart (`NSFileManager`,
`NSOperationQueue`, `NSPredicate`, ...) are plain Objective-C classes in
NovaC on the runtime. Class clusters keep O5's simplification (one class
serves immutable and mutable forms; messages name `__NSCFSet` and so on);
the documented mutability errors (`NSInternalInconsistencyException` when
mutating an immutable object) are kept.

**FD-4. Where the macOS directories are.** Programs ask for
`~/Library/Application Support`, `~/Library/Preferences`, `~/Library/Caches`
and so on through `NSSearchPathForDirectoriesInDomains` and
`-[NSFileManager URLsForDirectory:inDomains:]`. Today the first returns
`$HOME/Library/...`, which does not exist on Debian.
- (a) Keep `$HOME/Library/...`: simple, but puts a macOS tree into every
  user's home, and a program creating it pollutes the home folder.
- (b) One Quasar library root: `~/Library` means
  `$XDG_DATA_HOME/quasar/Library` (default
  `~/.local/share/quasar/Library`), configurable with a new `library`
  configuration key. The search-path APIs and `NSHomeDirectory`-relative
  helpers return paths under it; `NSUserDefaults` keeps its files in its
  `Preferences`. Paths a program builds by hand (`/Users/...`,
  `$HOME/Library`) are not translated, and the report says so.
- (c) A container per application
  (`~/.local/share/quasar/Containers/<bundle id>/Data/Library`), like
  macOS's sandbox containers: separates applications, but programs that
  share files through `~/Library` stop seeing each other's.
- (d) Translate paths in every file system call: the most compatible, but
  it touches libSystem's whole file API and is a project of its own.

**Recommendation: (b)**, owner decision OW-2. It changes the documented
result of `NSSearchPathForDirectoriesInDomains` (FRAMEWORKS.md §5), so it
is made before F3 starts.

**FD-5. libdispatch (LD-006, decided 2026-12-21: (a)).** `NSOperationQueue`, many
completion-handler APIs and most modern programs use Grand Central
Dispatch. On macOS its functions are in `libdispatch.dylib`, re-exported
by libSystem, so programs bind them to `libSystem.B.dylib`.
- (a) A subset in NovaC, in Quasar's libSystem: serial and concurrent
  queues on a pool of host threads, the main queue drained by the main
  run loop (F5), `dispatch_async`/`sync`/`after`/`apply`/`once`, groups,
  semaphores, `dispatch_time`, the `_f` function forms, queue-specific
  data, and timer sources. Blocks go through Quasar's own block runtime
  (O4).
- (b) swift-corelibs-libdispatch (Apache-2.0, C) built for the host and
  wrapped: complete and tested, but C code in the emulator (an exception
  to FD-1), and it calls its own blocks runtime (`Block_copy` of the host's
  `libBlocksRuntime`), which does not know Quasar's guest blocks; a shim
  would be needed for every entry point.
- (c) None: refuse programs that use it. Blocks most of what F5 is for.

**Recommendation: (a)**, decided at the start of F5 after a prototype of
queues and the main-queue drain shows its size. File-descriptor sources
(`DISPATCH_SOURCE_TYPE_READ`) and I/O channels are left out at first.
**Decided (a)** on 2026-12-21: the prototype grew into the whole subset
in one NovaC module of about 1,500 lines (F5a record, §7).

**FD-6. Unicode and locales (LD-007, proposed).** Case mapping beyond
Latin-1, normalization (`precomposedStringWithCanonicalMapping`), character
sets (`letterCharacterSet`), and locale-aware comparison and formatting
need Unicode data, and formatting needs locale data.
- (a) The host's ICU (libicu, C API, loaded by Quasar): complete, but a
  large new dependency the image does not have, versioned symbol names,
  and its results differ from macOS's own ICU version anyway.
- (b) Tables generated at build time from the Unicode Character Database
  (UnicodeData.txt, CaseFolding.txt, DerivedNormalizationProps.txt, ...)
  into NovaC data: character properties, simple and full case mapping,
  NFC/NFD/NFKC/NFKD. Locale behaviour is `en_US_POSIX` only: `+currentLocale`
  reports the user's language identifier from `LANG`, but formats and
  compares as `en_US_POSIX`. The UCD's license (Unicode License v3) must
  be inspected and recorded before the files are used; the generated
  tables are reproducible from a pinned UCD version.
- (c) glibc's locale functions (`towupper`, `strcoll`, `strftime` with a
  locale): only the C locale exists in the image, and their behaviour
  differs from macOS's.

**Recommendation: (b)** for F1's characters and F7's formatters; localized
formatting (another language's month names, digit grouping) is not
planned, and the report lists it. Whether to add ICU later is owner
decision OW-3.

**FD-7. Property lists in one module.** One NovaC module
(`support/plist.nc`, pure, no Objective-C) reads and writes XML property
lists (all types, entities, CDATA, `<data>` in base64, `<date>` in ISO
8601), binary property lists (`bplist00`: offsets of 1–8 bytes, object
references, the trailer), and reads the old ASCII format used by
`.strings` files. CFPropertyList, `NSPropertyListSerialization`,
`NSUserDefaults`, `NSKeyedArchiver` and the loader (`Info.plist`) all use
it, and `loader/bundle.nc`'s ad-hoc reader goes, which also lets bundles
with a binary `Info.plist` run. Hostile input is the norm (application
bundles are downloaded), so the module gets the mutation and memcheck runs
of VALIDATION.md, as the Mach-O reader did.

*Amended in F3c (2026-12-20):* F3's `NSBundle.infoDictionary` needs a
whole Info.plist as objects, which F4's module was planned to provide.
Alternatives: (a) an ad-hoc Info.plist reader in CFBundle, replaced in
F4 (work thrown away, and a second parser of hostile input); (b) leave
`infoDictionary` out of F3 (F3's own test asks for Info.plist values);
(c) write the XML reading half of `support/plist.nc` in F3c, and the
rest (binary, writing, the ASCII format, switching the loader) in F4.
Chosen: (c). It is the module FD-7 describes, so nothing is redone; F4
keeps everything else.

*Completed in F4a (2026-12-21):* binary and OpenStep reading, XML and
binary writing, CFPropertyList and NSPropertyListSerialization over the
module, and the loader and CFBundle reading Info.plist with it (§7, F4a).

**FD-8. Keyed archives.** `NSKeyedArchiver` writes a binary property list
with `$archiver`, `$version`, `$objects` and `$top`, as its public
documentation and the archives themselves show. AppKit's nib files are
keyed archives, so this format matters beyond Foundation. Without a Mac
(OW-1) Quasar can only check that its archives round-trip and that they
are well-formed property lists; reading archives written on macOS is
unproven until such files are tested.

*Amended in F4d (2026-12-21): which classes archive themselves.* The
milestone asked for `NSCoding` on every class Quasar provides. An archive
is only useful if its keys are the ones macOS writes and reads, and
without a Mac (OW-1) Quasar can check those only where public material
describes them. Alternatives:
- (a) Archive the classes whose keys are publicly described and widely
  seen in archives (strings, numbers, data, dates, arrays, sets,
  dictionaries and their mutable forms, `NSNull`, `NSUUID`, `NSURL`) and
  a program's own classes; the other classes refuse, as a class without
  `NSCoding` does on macOS.
- (b) Archive every class now, choosing keys where they are not described:
  archives would round-trip within Quasar but could disagree with macOS
  in ways no test here can find.
- (c) Wait for archives written on macOS (OW-1) and archive nothing
  before.
Recommended and done: (a). The remaining classes (`NSValue` structures,
`NSIndexSet`, `NSOrderedSet`, `NSCharacterSet`, `NSError`, `NSException`,
`NSTimeZone`, `NSLocale`, `NSCalendar`, `NSDateComponents` and the
rest) are planned, each when archives from macOS can test it.

**FD-9. The macOS version a program sees.** `NSProcessInfo`'s
`operatingSystemVersion`, `isOperatingSystemAtLeastVersion:` and
`operatingSystemVersionString`, and `sysctl kern.osproductversion`.
- (a) A fixed version, 11.0, the SDK's deployment target: programs built
  for later macOS versions may refuse to run or take code paths that call
  APIs Quasar lacks (which then fail at load, status 5, anyway).
- (b) The newest minimum OS version among the loaded images
  (`LC_BUILD_VERSION`): each program sees "its" version, which passes its
  own checks but claims more than Quasar provides.
- (c) Configurable, default (a).

**Recommendation: (c)**, owner decision OW-4. The string says it is Quasar
(`"Version 11.0 (Quasar)"`), so logs show where a program ran.

**As built (F2d): (c), with default 11.6, not 11.0.** Quasar already
reported macOS 11.6 before F2 (`kern.osproductversion`, and Darwin 20.6.0
from `uname`, which is 11.6's kernel; RUNTIME.md §5). A default of 11.0
would have made `NSProcessInfo` and `sysctl` disagree, or changed what
`sysctl` reports and left `uname` saying 11.6's kernel. 11.6 is still
macOS 11, the SDK's deployment target, so the reason for (a) holds. The
version is the configuration's `macos.version` or
`$QUASAR_MACOS_VERSION` (`MAJOR.MINOR[.PATCH]`, major 10–99, no leading
zeros; anything else is a configuration error, status 3), and both
`sysctl` and `NSProcessInfo` follow it; the Darwin release stays 20.6.0.
This differs from the number the owner accepted for OW-4; changing the
default to 11.0 is a one-line change in `core/config.nc` (and
`runtime/sysinfo.nc`'s initial value) if the owner prefers it.

**FD-10. Starting other programs (`NSTask`).** Programs name macOS paths
(`/bin/ls`, `/usr/bin/sw_vers`). Recommendation: run the path on the host
as given (Debian has most of the POSIX tools at the same paths, with GNU
options and output); a Mach-O file is started through Quasar
(binfmt_misc already does this). Missing programs give the documented
launch failure (`NSInvalidArgumentException` for `-launch`, an `NSError`
for `-launchAndReturnError:`). The report lists that the tools are
Debian's. This needs `posix_spawn` and pipes on Quasar's side, not new
guest libSystem functions.

**FD-11. Not planned here: networking.** `NSURLSession` needs HTTP and
TLS. The options (the host's libcurl, which the image happens to carry;
an HTTP client in NovaC over a host TLS library) both add a dependency and
a security surface; it is owner decision OW-5 after F8. `NSURL` itself
(parsing, file URLs) is in F3, and `file:` URLs work with every API that
takes a URL.

## 4. Milestones

In order; each ends with code, SDK headers for exactly what it
implements, tests (including negative ones), the docs updated, a commit
and a push. Test programs are built with clang and ld64.lld for macOS
10.13, 11 and 14 (with and without chained fixups), at -O0 and -O2, under
ARC and, where ownership matters, manual retain and release, in a new
`tests/foundation/` suite (the O5 programs move there). Each milestone
also runs its programs under memcheck to show no leaks, and a set of
mutants (deliberate bugs) that the tests must catch.

| Milestone | Content | Tests that prove it |
|---|---|---|
| F1 Value types and text | CFSet, CFBag, CFCharacterSet, CFError, CFUUID with their classes; `NSOrderedSet`, `NSIndexSet`, `NSValue` structures, `NSError` (domains, codes, `userInfo`, `localizedDescription`); `NSSortDescriptor` with comparators; the rest of NSString's common methods, path methods and `NSScanner`; FD-6's Unicode tables (LD-007 decided first). | Sets and bags with custom and CF callbacks, bridged both ways; set algebra; index sets with ranges; character sets from strings and the predefined ones checked against UCD properties; case mapping of non-Latin text (Greek final sigma, German ß, Turkish dotless i left as the root locale does) and NFC/NFD round trips; path methods against the documented examples; `NSScanner` on numbers and malformed input. Negative: mutating immutable sets, out-of-range indexes, invalid UTF-8 to `-initWithData:encoding:` (nil). |
| F2 Time, process, locale | CFDate, CFTimeZone (TZif files from `/usr/share/zoneinfo`, `TZ`), CFCalendar (Gregorian), CFLocale (FD-6); `NSDate`, `NSTimeZone`, `NSCalendar`, `NSDateComponents`, `NSDateInterval`, `NSISO8601DateFormatter`, `NSProcessInfo` (arguments, environment, process name and identifier, host name, processor count, physical memory, system uptime, thermal state as nominal, FD-9's version), `NSLocale` as FD-6 says. | Dates across DST changes in several zones (Europe/Berlin, America/New_York, Australia/Lord_Howe's half hour, a zone with a historic offset change), leap years, component arithmetic at month ends, ISO 8601 parsing and printing round trips; a damaged TZif file is refused (nil zone), not crashed on; `TZ` unset, invalid and set. `NSProcessInfo` against what the host reports. |
| F3 Files, URLs, bundles | FD-4 applied (OW-2 decided first); CFURL and `NSURL` (RFC 3986 parsing, resolution against a base, percent encoding, file URLs, `URLByAppendingPathComponent:`), `NSURLComponents`, `NSFileManager` (exists, attributes, contents of directories, enumerators, create, copy, move, remove, links, `URLsForDirectory:inDomains:`, the current directory), `NSFileHandle` (read, write, seek, `fileHandleWithStandardOutput`), `NSData`/`NSString` with files and URLs, CFBundle and `NSBundle` (main bundle of a `.app` or a bare program, `infoDictionary`, resources, `bundleIdentifier`). | URL parsing against RFC 3986's own examples (§5.4) and the reference resolution table; file operations in a temporary tree, including names with spaces and non-ASCII, symbolic links, and permissions errors reported as `NSError` with the documented domain and code; a program run as a bundle through `quasar open` finds its resources and `Info.plist` values. Negative: missing files, a directory where a file is expected, a malformed URL (nil). |
| F4 Serialization | `support/plist.nc` (FD-7) with the loader switched to it; CFPropertyList, `NSPropertyListSerialization`; `NSJSONSerialization`; `NSUserDefaults` (registration domain, argument domain from `-key value` arguments, persistent domain in FD-4's `Preferences`, synchronization between two processes); `NSKeyedArchiver`/`NSKeyedUnarchiver` with `NSCoding` and `NSSecureCoding` for every class Quasar provides and for the program's own classes (FD-8); `.strings` files and `NSLocalizedString`. | Every plist type in XML and binary, written and read back; binary plists with 1-, 2-, 4- and 8-byte offsets; JSON against RFC 8259's examples and malformed documents (error with position); defaults surviving a restart; archives of object graphs with cycles round-tripping; secure decoding refusing an unexpected class. Negative and robustness: the mutation and memcheck runs of VALIDATION.md over plist, JSON and archive inputs, with no crash. A bundle with a binary `Info.plist` now runs. |
| F5 Run loop and concurrency | LD-006 decided first (FD-5); CFRunLoop (modes, sources, timers, observers; a host `eventfd`/`poll` wait), `NSRunLoop`, `NSTimer`, `NSNotificationCenter` and `NSNotification` (with blocks and selectors, posting from other threads), `NSThread`, the locks, `performSelector:` delays and threads, `NSOperation`/`NSBlockOperation`/`NSOperationQueue` (dependencies, priorities, cancellation, `maxConcurrentOperationCount`), the libdispatch subset. | Timers firing in order and with tolerance, in the right modes; a run loop stopping when it has no sources; notifications delivered on the posting thread; `dispatch_async` to the main queue drained by `NSRunLoop`; operation dependencies; group waits and semaphores from 8 threads; the program exits with work still queued without crashing. Negative: invalidated timers, removing observers during delivery, `dispatch_sync` to the current queue (macOS stops the program; Quasar does too, with its message). Stability: each concurrency test 25 times. |
| F6 Key-value coding and observing | KVC (accessor search order as documented, ivar fallback, `valueForUndefinedKey:` raising, scalars boxed, key paths, collection operators); KVO (automatic notification through a subclass made at run time, manual notification, dependent keys, options old/new/initial/prior, observing key paths); `NSSortDescriptor` with keys; `NSPredicate` and `NSComparisonPredicate`/`NSCompoundPredicate` from format strings (comparisons, `BEGINSWITH`, `CONTAINS`, `LIKE`, `IN`, `AND`/`OR`/`NOT`, `ANY`, substitution variables); `NSUndoManager` (groups, redo, `prepareWithInvocationTarget:`). | The documented search order exercised method by method; KVO of a property changed by its setter, by `setValue:forKey:` and by a key path, with `class` still returning the original class; predicate parsing of the documented examples and refusal of malformed formats (`NSInvalidArgumentException`); filtering arrays and sets. |
| F7 Text and processes | `NSNumberFormatter` and `NSDateFormatter` for `en_US_POSIX` and fixed formats (FD-6), `NSByteCountFormatter`, `NSRegularExpression` (an engine in NovaC for ICU's documented syntax subset: classes, quantifiers lazy and greedy, groups, anchors, backreferences, Unicode properties from F1's tables; no look-behind at first) with `NSTextCheckingResult`, `NSAttributedString`/`NSMutableAttributedString` (attributes per range, enumeration; no drawing), `NSTask` and `NSPipe` (FD-10). | Format patterns from the Unicode TR35 table that `en_US_POSIX` supports, parsed and printed; regular expressions on the documented examples and pathological patterns with a time limit (no exponential blow-up on `(a*)*b`); attributed strings with overlapping ranges; tasks with arguments, environment, pipes both ways, exit status and termination by signal; a missing executable. |
| F8 Validation | Headers and samples for F1–F7 in the SDK; COMPATIBILITY_REPORT.md and API_COMPATIBILITY_MATRIX.md updated with which Foundation programs run; the image test's Objective-C bundle extended to use defaults, a timer and a file in FD-4's library; the differential and stability runs of VALIDATION.md over the new programs. | The SDK builds and runs the samples; the image test passes; the report lists every class of §2 as working, partial (with what is missing) or missing, each with its test. |

Size, as a rough estimate from O5 (about 2,800 lines of NovaC for 16
classes over existing CF types, plus the CF types themselves): F1–F7 are
in the order of 25,000–40,000 lines. The estimate is not a commitment;
each milestone records its actual size.

## 5. Owner decisions

| | Question | Recommendation | Needed before |
|---|---|---|---|
| OW-1 | Will the owner run Quasar's own test programs on a Mac to record macOS's output where the documentation is silent (descriptions, formatted values, archives macOS writes)? Only the owner's own test programs run there; nothing from the Mac is copied into Quasar except the recorded outputs. | Yes, from F2 on | F2 (optional; without it, those outputs stay "unknown") |
| OW-2 | FD-4: where `~/Library` is | (b), one Quasar library root under `$XDG_DATA_HOME` | F3 |
| OW-3 | FD-6: ICU later for localized formatting? | Not now; reconsider after F8 with application evidence | after F8 |
| OW-4 | FD-9: which macOS version programs see | configurable, default 11.0, string names Quasar | F2 |
| OW-5 | FD-11: networking, and with which library | decide after F8 | after F8 |

**Answered 2026-12-20:** the owner accepted the recommendation for each
of OW-1 to OW-5 (and started F1). So: the owner will record macOS's
outputs of Quasar's own test programs on a Mac (from F2 on; until such
recordings exist, those outputs stay unconfirmed); `~/Library` will be one
Quasar library root under `$XDG_DATA_HOME` (FD-4 (b)); no ICU for now;
programs will see a configurable macOS version, default 11.0, whose
string names Quasar (built with default 11.6, matching what Quasar already
reported: FD-9); networking is decided after F8.

LD-006 (libdispatch, FD-5) and LD-007 (Unicode data, FD-6) are technical
decisions taken at the start of F5 and F1 and recorded in
LANGUAGE_DECISIONS.md.

## 6. Risks and limits

- **No reference system.** Without OW-1, exact outputs of descriptions,
  formatters and archives cannot be confirmed. Tests then check
  documented properties only, and the report says which outputs are
  unconfirmed.
- **Class layouts.** Quasar's objects have its own layouts (O5).
  Programs that subclass Foundation's classes and read their instance
  variables, or that depend on private classes (`__NSArrayI`), do not work
  and are not planned to.
- **Breadth.** Foundation has several hundred classes. This plan covers
  the parts command-line programs and the non-graphical side of
  applications use most, judged from Apple's documentation and its
  programming guides; there is no measurement of real applications behind
  the order, because none has been run. F8's report records what remains.
- **Concurrency bugs** are the likeliest source of intermittent failures
  (F5). Every concurrency test runs repeatedly, and the stability run of
  VALIDATION.md covers them.
- **Hostile input.** Property lists, archives, JSON, URLs, TZif files and
  regular expressions come from outside the program. Each parser gets
  mutation and memcheck runs, and the regular-expression engine has a
  backtracking limit.

## 7. Progress

Each milestone adds its record here: what was built, its tests and their
results, mutants, measurements, differences from macOS.

**F1a, Unicode data (2026-12-20).** LD-007 decided (LANGUAGE_DECISIONS.md).
- `tools/ucdgen.nc` generates `emulator.unicodedata` from UCD 15.1.0:
  two-stage tables (128-code-point blocks) for General_Category (8,704
  index entries, 32,640 block bytes), Canonical_Combining_Class and the
  Cased/Case_Ignorable bits; simple case mappings and foldings (about
  1,400 each); 102 full uppercase, 48 titlecase, 1 lowercase and 104
  folding expansions; 5,857 decompositions; 941 canonical compositions.
  It refuses a damaged or incomplete database (status 1, naming the file),
  checks that every table it searches is sorted, and gives identical
  output for identical input.
- `libraries/cf/unicode.nc`: categories and groups, combining classes,
  simple and full case mapping with Final_Sigma, full case folding,
  decomposition (Hangul algorithmically), canonical composition, and
  NFD, NFC, NFKD and NFKC.
- Tests: `test_unicode` 66 checks, including Unicode's own
  NormalizationTest.txt (every line, all four forms; every code point the
  file does not list is unchanged by all four forms) and spot checks of
  properties and case mappings against UnicodeData.txt;
  `tests/unicode/run.sh` 7 (usage, a missing database, an unknown
  category, SpecialCasing.txt emptied, an unsorted UnicodeData.txt, two
  runs identical, the license notice present).
- Mutants: 10 of 11 caught (canonical ordering, the blocking rule of
  composition, the Hangul trailing consonant, Final_Sigma's skipping of
  case-ignorable characters, compatibility decomposition, composition
  exclusions, UnicodeData.txt's ranges, the full folding and uppercase
  tables dropped). The survivor, the titlecase field defaulting to the
  uppercase mapping (UAX #44), is equivalent for UCD 15.1: no character
  leaves the field empty while having an uppercase mapping.
- Found while building it: SpecialCasing.txt is not in code point order,
  so the generator sorts it (the first run missed U+FB03's uppercase
  form).
- Not yet used by NSString: that is F1d.

**F1b, sets (2026-12-20).**
- `libraries/cf/set.nc`: `CFSet` and `CFBag`, 17 functions each, and the
  four callback constants, on the dictionary's hash table (`dictionary.nc`
  now makes tables of any type); a bag keeps a count per value. 38 more
  CoreFoundation symbols (165).
- `objc/fset.nc`: `NSSet`, `NSMutableSet` and `NSCountedSet`, bridged
  with `CFSet` (`__NSCFSet`) and, in Quasar only, `CFBag`
  (`__NSCFBag`); `NSOrderedSet` and `NSMutableOrderedSet` (an array for
  the order and a set for membership); `NSIndexSet` and
  `NSMutableIndexSet` (sorted, merged ranges); `-objectsAtIndexes:`,
  `-indexesOfObjectsPassingTest:` and `-removeObjectsAtIndexes:` on
  arrays. `+setWithObjects:` and `-initWithObjects:` are variadic entry
  points (`fvarargs.nc`). 7 classes exported (Foundation 65 symbols; 680
  in all). SDK headers `CFSet.h`, `CFBag.h`, `NSSet.h`, `NSOrderedSet.h`,
  `NSIndexSet.h`.
- Tests: `test_frameworks` +23 (sets and bags with pointer callbacks:
  duplicates, insertion order, refused arguments, replace versus set,
  growth, removal, equality, occurrence counts); `tests/objc/programs/sets.m`
  for 10.13, 11 and 14 and with chained fixups (`runtime.sh` 74): set
  algebra, fast and block enumeration with stop, counted sets, bridging
  both ways with `CFSet` and `CFBag`, ordered-set editing, index-set
  merging, removal, shifting and queries, and 14 errors caught by name
  (nil elements, immutable receivers, mutation during enumeration,
  indexes out of range, `NSNotFound` and overflowing ranges).
- Mutants: 10 of 10 caught (index-range merging of touching ranges, the
  deletion a downward shift makes, the `NSNotFound` range check, ordered
  sets accepting a duplicate, replacement by an object present elsewhere,
  `CFBagGetCount` as distinct values, mutation detection during for-in,
  counted sets made as plain sets, the subset test, the bounds check of
  `-objectsAtIndexes:`).
- Choices Apple does not document: element order is insertion order;
  replacing an ordered-set element by an object present at another index
  does nothing; `-minusSet:` on a counted set removes one occurrence per
  object; descriptions of ordered sets and index sets follow the forms in
  `fset.nc`'s header comment.

**F1c-1, character sets (2026-12-20).**
- `libraries/cf/charset.nc`: `CFCharacterSet`, 21 functions (186
  CoreFoundation symbols): sorted ranges of code points with union,
  intersection, inversion, supersets, planes, strings (a surrogate pair is
  one code point) and the documented bitmap representation. The 15
  predefined sets are built on first use from UCD 15.1 by the definitions
  Apple documents for `NSCharacterSet`, shared and immortal.
- `objc/fcharset.nc`: `NSCharacterSet` and `NSMutableCharacterSet`
  bridged with `CFCharacterSet` (`__NSCFCharacterSet`); the class methods
  return mutable copies through `NSMutableCharacterSet`. 2 classes
  exported (Foundation 69 symbols; 705 in all). SDK headers
  `CFCharacterSet.h` and `NSCharacterSet.h`.
- Tests: `test_frameworks` +38 (146): every predefined set compared with
  its definition at all 1,114,112 code points, spot checks (U+00A0,
  U+2028, U+0301, U+01C5, U+0664, U+1F600, U+0378, Hangul), range merging,
  splitting, inversion, intersection, union, supersets, the bitmap both
  ways, and refused bitmaps (3 bytes, a second plane-0 block, plane 17);
  `tests/objc/programs/charsets.m` for 10.13, 11, 14 and chained fixups
  (`runtime.sh` 78), whose expected membership table was generated from
  Python's own `unicodedata` (also UCD 15.1.0), with 8 errors caught by
  name.
- Mutants: 11 of 11 caught (tab in whitespace, Lt in uppercase, marks in
  letters, merging of touching ranges, the tail of an inversion, the step
  of an intersection, surrogate decoding, the bitmap's plane byte, the
  superset's range end, mutable copies through `NSMutableCharacterSet`,
  the U+10FFFF range check). The plane byte and range end survived the
  first run; the two tests that catch them were added.
- Differences: `NSCharacterSet`'s description is Quasar's
  (`<CFCharacterSet Items(U+0041-U+005A)>`); ranges past U+10FFFF raise
  `NSInvalidArgumentException` (Apple documents no behaviour).

**F1c-2, errors, values, UUIDs, sort descriptors (2026-12-20).**
- `libraries/cf/error.nc`: `CFError` (9 functions, 11 constants),
  bridged with `NSError` (`__NSCFError`). Descriptions follow CFError's
  documented order (localized description; else "The operation couldn’t
  be completed." with the failure reason, or with the domain and code);
  the exact macOS text is to be recorded under OW-1.
- `libraries/cf/uuid.nc`: `CFUUID` (8 functions): random version 4 UUIDs
  from getrandom(2), the 16-argument and `CFUUIDBytes` forms, uppercase
  strings, refusal of anything but 8-4-4-4-12 hexadecimal, shared
  constants.
- `objc/fmisc.nc`: `NSError`; `NSValue` with `NSRange`, `NSPoint`,
  `NSSize`, `NSRect` (returned through `objc_msgSend_stret`), pointers,
  non-retained objects and any type NSMethodSignature's parser can size;
  `NSUUID`; `NSSortDescriptor` with selectors and comparators (keys send
  `-valueForKey:`, which waits for F6), a stable merge sort for
  `-sortedArrayUsingDescriptors:` and `-sortUsingDescriptors:`; Foundation's
  12 error domain and key constants. `__NSArray0__` and
  `__NSDictionary0__` (CoreFoundation), which clang's `@[]` and `@{}`
  load for macOS 11 and later: found when the test program's `@[]` was
  refused at load. 216 CoreFoundation and 87 Foundation symbols, 753 in
  all. SDK headers `CFError.h`, `CFUUID.h`, `NSError.h`, `NSUUID.h`,
  `NSSortDescriptor.h`, `NSGeometry.h`, and `NSValue.h` extended.
- Fixed while testing: CF's shortest number text wrote 10 as "1e+01" and
  640 as "6.4e+02" (`%.1g`), so `NSNumber`'s and `NSValue`'s descriptions
  of such doubles did too; exponents from 0 to 15 are now written out.
  A negative error code panicked converting to u64; it is stored as its
  two's-complement bits.
- Tests: `test_frameworks` 176 (+30: errors, UUIDs, number texts);
  `tests/objc/programs/misc.m` for 10.13, 11, 14 and chained fixups
  (`runtime.sh` 82) with 9 errors caught by name; `tests/sdk` checks the
  new headers in C, C++ and Objective-C.
- Mutants: 15 of 15 caught, two after adding tests (errors that differ
  only in user info; values with equal bytes and different types).
- Seen once in the full run, not caused by F1: `basic-chained` refused
  with "0x7fffffe00000-0x7fffffe01000 is already in use". Sampling 3000
  host processes found no vDSO or vvar mapping near that address; the
  main-thread stack top is randomized over about 16 GiB below
  0x7ffffffff000, so the stack occasionally (about 1 run in 8000) covers
  the commpage address. Fixed after F1c-2: `host.ensure_fixed_free`
  (`system/host.nc`) probes the address before the layout is built and,
  when it is taken and the layout is randomized, runs Quasar again
  through `/proc/self/exe` with `ADDR_NO_RANDOMIZE` and the same
  arguments; with randomization already off it refuses (exit 5) rather
  than loop. Tests: `tests/run` relaunch, relaunch-refused,
  relaunch-deps, relaunch-not-needed (hook `QUASAR_TEST_FIXED_TAKEN`).

**F1d, NSString's text methods, paths and NSScanner (2026-12-20).**
- `libraries/cf/string.nc`: case mapping is now Unicode's full mapping for
  the root locale (`CFStringUppercase`, `CFStringLowercase`, new
  `CFStringCapitalize`; Final_Sigma applied; locale arguments ignored);
  `CFStringNormalize` (D, KD, C, KC), `CFStringFold` (case: full folding;
  diacritics: nonspacing marks removed after decomposition; width: the
  U+FF00–U+FFEF forms), `CFStringTrim`, `CFStringTrimWhitespace`.
  Case-insensitive comparison and search fold each UTF-16 unit with
  Unicode's simple folding (so "Σ" matches "σ", and "ß" does not match
  "ss": a documented difference from macOS). `libraries/cf/charset.nc`:
  `CFStringFindCharacterFromSet` (a surrogate pair is one character,
  forwards and backwards). 222 CoreFoundation symbols.
- `objc/ftext.nc`: `capitalizedString`, the locale and localized case
  forms, the four normalization forms, `stringByFoldingWithOptions:locale:`,
  trimming, `rangeOfCharacterFromSet:` (three forms),
  `componentsSeparatedByCharactersInSet:`, `rangeOfString:options:range:`,
  replacing within ranges (anchored and backwards honoured;
  `-replaceOccurrencesOfString:...` counts), `commonPrefixWithString:options:`
  (never splits a surrogate pair), padding, `localizedCompare:` (as
  `compare:`), `canBeConvertedToEncoding:`, `dataUsingEncoding:` (with a
  byte-order mark for `NSUnicodeStringEncoding`; lossy conversion writes
  '?' for each character that cannot be held, where macOS may transliterate),
  `initWithData:encoding:` (nil for invalid bytes: bad, overlong and
  surrogate UTF-8 are checked), `maximumLengthOfBytesUsingEncoding:`, and
  UTF-16BE/LE encodings.
- `objc/fpath.nc`: the path methods, checked against every example in
  Apple's NSString documentation; `stringByStandardizingPath` is lexical
  (no symbolic links resolved, no /private removed: recorded in the
  module); `~` uses `$HOME` or the password database, `~name` the
  password database; `fileSystemRepresentation` is UTF-8.
- `objc/fscanner.nc`: `NSScanner` (29th exported class; Foundation 89
  symbols, 761 in all): skipping, case sensitivity, decimal and
  hexadecimal integers with saturation, floating point, strings, sets, a
  failed scan leaves the location unchanged.
- SDK: `NSString.h` (the new methods and options), `NSScanner.h`,
  `CFString.h` (the new functions and constants).
- Tests: `test_frameworks` 200 (+24: case mapping and final sigma,
  capitalizing, normalization order and composition, folding with each
  option, trimming, set searches with surrogate pairs and ranges, code
  points with lone surrogates); `tests/objc/programs/text.m` for 10.13, 11,
  14 and chained fixups (`runtime.sh` 86), its Unicode values checked
  against UCD 15.1.0 with Python's unicodedata, and 15 errors caught by
  name (nil sets and strings, ranges out of bounds, mutating a constant
  string, bad pad index, nil data, a non-array of components, scanner
  location out of range).
- Mutants: 21 of 21 caught, three after adding tests (a common prefix
  ending inside a surrogate pair, an exponent marker without digits,
  scanning up to a string found at the current location).

**F1e, the Foundation suite, the leak check and the SDK; F1 closed
(2026-12-20).**
- `tests/foundation/` (`make foundation-test`, part of `make test`):
  foundation.m (O5's classes, moved from `tests/objc`) and F1's sets.m,
  charsets.m, misc.m and text.m (moved too) are built with the SDK's
  `quasar-cc` for macOS 10.13, 11 and 14 at -O2, for 11 at -O0 and with
  chained fixups, under ARC with exceptions; mrc.m checks the ownership of
  F1's classes under manual retain and release at -O0 and -O2 (what sets,
  counted and ordered sets, errors, values, sort descriptors' comparators,
  scanners and arrays picked by index sets keep, and when they let go,
  seen through dealloc order); leaks.m is the leak check. 59 tests.
  `tests/objc/runtime.sh` keeps the runtime's own programs (66 tests).
- The leak check. Valgrind cannot run `quasar run` (the commpage and guest
  stacks are at fixed addresses, which its address-space manager
  refuses: VALIDATION.md), so Quasar counts its objects instead:
  `libraries/cf/base.nc` counts heap CF objects made and freed,
  `objc/memory.nc` Objective-C instances, and with `QUASAR_LEAK_CHECK=1`
  the counts left at exit are printed on stderr. leaks.m uses every F1
  class (and NSString's F1d methods) for 1 round and for 300 rounds, each
  round in its own autorelease pool; the counts must be equal (they are 21
  CF objects, the predefined character sets and other caches made once, and
  0 Objective-C instances), so no round leaks. Without the variable nothing
  is printed (checked).
- SDK: the sample `samples/objc/glossary.m` (NSScanner, character sets,
  NSCountedSet, NSOrderedSet, sorting with a comparator that folds case
  and accents, path methods, NSError), built at -O0 and -O2 in
  `tests/sdk` (158). Headers for F1: `CFSet.h`, `CFBag.h`,
  `CFCharacterSet.h`, `CFError.h`, `CFUUID.h`, `NSSet.h`,
  `NSOrderedSet.h`, `NSIndexSet.h`, `NSCharacterSet.h`, `NSError.h`,
  `NSUUID.h`, `NSSortDescriptor.h`, `NSGeometry.h`, `NSScanner.h`, and
  `NSString.h`, `NSValue.h`, `CFString.h` extended.
- Mutants: 7 of 7 caught by `tests/foundation` alone: four leaks that
  only the leak check sees (a mutable copy not released by the case
  methods, a scanner's string, path components, the free counter itself),
  an error that does not release its user info (mrc.m's dealloc order),
  and two F1d mutants re-run against the moved programs.
- F1 in all: 222 CoreFoundation and 89 Foundation symbols (761 with
  libSystem's and libobjc's); 29 exported Foundation classes. What F1 does
  not do, recorded where it applies: locale-specific case mapping and
  comparison (the root locale only), full case folding in comparisons
  ("ß" and "ss" differ), transliteration in lossy conversions,
  `NSSortDescriptor` keys on objects without `valueForKey:` (key-value
  coding is F6), symbolic links in `stringByStandardizingPath` (F3).

**F2a, dates and time zones (2026-12-20).**
- `libraries/cf/civil.nc` (124 lines): day arithmetic on the proleptic
  Gregorian calendar (Howard Hinnant's public-domain algorithms), the
  Julian calendar, and the hybrid of the two that macOS's Gregorian
  calendar uses (Julian before 1582-10-15, ICU's documented cutover), so
  `distantPast` prints as 0001-01-01.
- `libraries/cf/date.nc` (172): `CFDate` (5 functions), descriptions as
  "YYYY-MM-DD HH:MM:SS +0000", `distantPast`/`distantFuture`.
- `libraries/cf/timezone.nc` (1,043): `CFTimeZone` (17 symbols). TZif
  versions 1–4 read from `/usr/share/zoneinfo` (RFC 8536: for version 2
  and later only the 64-bit block is used); every count, index, offset,
  the order of the transition times and the footer are checked, and a
  damaged file gives NULL. The footer's POSIX rule (`Mm.w.d`, `Jn`, `n`,
  times up to 167 hours, quoted names) decides times after the last
  transition. The system zone: `TZ` (a name, ":name", an absolute path,
  a POSIX rule; anything else gives GMT with one warning), else the zone
  `/etc/localtime` links to, else that file, else GMT.
  `timeZoneForSecondsFromGMT:` makes "GMT+HHMM" zones within 18 hours.
  Known names are tzdata.zi's canonical zones, sorted. Zone names are
  refused unless they are relative paths without "..".
- `objc/fdate.nc` (266): `NSDate` (bridged with `CFDate`) and `NSTimeZone`
  (bridged with `CFTimeZone`): creation, comparison, intervals,
  `distantPast`/`distantFuture`, `timeIntervalSince1970`; zones by name,
  abbreviation (UTC and GMT only), offset and data; `systemTimeZone`,
  `defaultTimeZone`, `localTimeZone`, `resetSystemTimeZone`;
  `secondsFromGMTForDate:`, `abbreviationForDate:`,
  `isDaylightSavingTimeForDate:`, `daylightSavingTimeOffsetForDate:`,
  `nextDaylightSavingTimeTransitionAfterDate:`, `knownTimeZoneNames`,
  `data`, `description`. Headers: `CFDate.h` extended, `CFTimeZone.h`,
  `NSDate.h`, `NSTimeZone.h`. 244 CoreFoundation and 93 Foundation
  symbols (787 in all); 31 exported Foundation classes.
- Tests: `tests/foundation/programs/dates.m` in all five builds: Berlin
  and New York on both sides of their 2024 changes, Lord Howe's half
  hour (southern hemisphere), Amsterdam's +0:20 and +1:20 of 1937–1940
  and its local mean time, Kolkata (no changes since 1945), fixed zones,
  refused names (unknown, "..", absolute), and damaged TZif data (bad
  magic and version, truncated, header only, huge counts, empty, a type
  index out of range, unsorted times, a bad offset, a bad footer, a
  footer without its newline; damage to the version 1 block is ignored,
  as RFC 8536 allows). The zone lines' expected values were computed
  independently with Python's `zoneinfo` over the same tzdata (and the
  same `daylightSavingTimeOffset` rule, below). Six system-zone cases:
  `TZ` as a name, ":name", a path, a POSIX rule, an invalid value (GMT
  and the warning), and unset (the `/etc/localtime` link). Negative: nil
  dates and zones raise `NSInvalidArgumentException`. `test_frameworks`
  227 (calendar round trips over ±2,000 years, the cutover, rounding of
  times before 1970, POSIX rules north and south of the equator, `Jn` in
  a leap year, nine refused rule strings, a version 1 file made in the
  test, zone-name safety).
- Mutants: 21 of 21 caught. The first run left five (rounding before
  1970, a southern-hemisphere rule, `Jn` in leap years, times before a
  file's first transition, transitions that change nothing): Debian's
  tzdata files list transitions up to 2037 and start with a sentinel
  transition, so the shipped zones never reached that code. The unit
  checks above were added for them.
- Differences, recorded: `daylightSavingTimeOffsetForDate:` is the
  offset minus the offset of the nearest earlier standard-time period
  (one hour when there is none), so Amsterdam in 1942 gives 6000 seconds
  where macOS's answer is unknown (OW-1); "GMT+H:MM" abbreviations of
  fixed zones are unconfirmed (OW-1); abbreviation lookup knows only UTC
  and GMT (macOS has a table; `abbreviationDictionary` is not provided).
  `kCFTimeZoneSystemTimeZoneDidChangeNotification` is exported but never
  posted (there is no notification center until F5).

**F2b, calendars (2026-12-20).**
- `libraries/cf/calendar.nc` (664 lines): `CFCalendar` (12
  functions, `kCFGregorianCalendar`, `kCFISO8601Calendar`). Two calendars:
  "gregorian" (first weekday Sunday, 1 day in the first week: FD-6's
  en_US_POSIX values) and "iso8601" (Monday, 4 days), both F2a's hybrid
  (Julian before 1582-10-15). Fields in the calendar's zone (era, year,
  month, day, time, nanosecond, weekday, weekday ordinal, quarter, week of
  month and of year, year for week of year, day of year); lenient
  composing (month 13, day 0, hour 25 roll over; weekday with a negative
  ordinal counts from the month's end; ISO year-week-weekday); a skipped
  local time gives the time the clock skipped to, a repeated one its first
  occurrence; adding years and months clamps the day to the month's
  length, days and weeks keep the wall-clock time, hours and smaller are
  elapsed time; differences count, unit by unit from the largest, the
  most that does not pass the end; ranges, ordinality and the start and
  length of a unit. Not provided yet: the variadic
  `CFCalendarComposeAbsoluteTime`, `CFCalendarDecomposeAbsoluteTime`,
  `CFCalendarAddComponents` and `CFCalendarGetComponentDifference`
  (NSCalendar has the same operations), and calendars other than these
  two (nil).
- `objc/fcalendar.nc` (987 lines): `NSCalendar` (bridged with
  `CFCalendar`), `NSDateComponents`, `NSDateInterval`, `NSFormatter` (the
  abstract superclass) and `NSISO8601DateFormatter` (writing and strict
  reading of the forms its options choose: extended and basic, weeks,
  ordinal dates, fractional seconds, "Z" or the offset). English weekday,
  month and era symbols (en_US_POSIX). `NSCalendarIdentifierGregorian` and
  `NSCalendarIdentifierISO8601`. Headers: `CFCalendar.h`, `NSCalendar.h`,
  `NSDateInterval.h`, `NSFormatter.h`, `NSISO8601DateFormatter.h`. 258
  CoreFoundation and 105 Foundation symbols (813 in all); 36 exported
  Foundation classes.
- Tests: `tests/foundation/programs/calendar.m` in all five builds: fields
  on both sides of New York's change, Berlin's, ISO and US weeks around
  the new year, the Julian calendar and 1 BC; composing (a skipped and a
  repeated time, lenient fields, nth and last weekdays, ISO weeks, eras,
  `dateBySettingHour:`, `startOfDayForDate:` on a day whose midnight is
  skipped (São Paulo, 2018-11-04), validity); month-end arithmetic,
  quarters, days across a DST change versus 24 hours, 1582-10-04 + 1 day
  = 1582-10-15; differences forwards and backwards, across a 23-hour day,
  in weeks and nanoseconds; ranges and ordinality; bridging with
  `CFCalendar`; intervals (intersection, touching and apart, inclusive
  ends); ISO 8601 output in six option sets, parsing, nine refused texts
  and round trips over about 220 years. The zone-dependent values were checked
  with Python's zoneinfo. Negative: nil dates, components and intervals,
  a time zone that is a string, a negative duration and an end before
  the start raise `NSInvalidArgumentException`; an unknown identifier
  gives nil. The leak check runs F2's classes too (equal live counts
  after 1 and 300 rounds). `test_frameworks` 245.
- Mutants: 25 (clamping the day at month ends, the first week's minimum
  days, skipped and repeated local times, wall-clock versus elapsed
  arithmetic, differences up and down, the last weekday, eras, weeks of
  the year and month, ISO 8601 parsing and writing, interval
  containment, validity). 20 were caught at first; tests were added for
  the four that survived (the weekday's ordinal in a week, the start of a
  week from a Wednesday, an empty fraction "01:00:00.Z", two times on
  different days), and the ISO colon mutant, whose first run failed to
  build, was run again: 25 of 25 caught.
- Differences, recorded: `NSDateComponents`' description is "{year 2024,
  month 3}" (macOS's form is unknown; OW-1); the hours in a day are 0–24
  even on a day with a DST change; `NSCalendarOptions` are accepted and
  not used; the `locale` property stores the object and does not change
  the first weekday (F2c).

**F2c, locales (2026-12-20).**
- `libraries/cf/locale.nc` (760 lines): `CFLocale` (14 functions and 15
  keys: identifier, language, country, script, variant, calendar
  identifier, calendar, decimal and grouping separators, metric system,
  measurement system, the four quotation marks). As FD-6 (b) says, every
  locale has en_US_POSIX's data whatever its identifier: "." and ",",
  “ ” and ‘ ’, the Gregorian calendar; only `usesMetricSystem` and the
  measurement system follow the region (not metric: US, LR, MM).
  Identifiers are canonicalized as Unicode TR35 writes them ("de-de" is
  "de_DE", "zh-hant-tw" "zh_Hant_TW", "en__POSIX" a variant with no
  region, keywords after "@" with lower-case names); text that is not an
  identifier is refused by `CFLocaleCreate` (NULL) and kept as given by
  `+localeWithLocaleIdentifier:`. Components to and from dictionaries,
  keywords included and written in key order. The current locale is the
  first of `LC_ALL`, `LC_MESSAGES` and `LANG` that is set, without
  codeset and modifier ("C", "POSIX", nothing and non-identifiers give
  en_US_POSIX); preferred languages are `LANGUAGE`'s list, else the
  current locale's language and region. The system locale's identifier
  is "". Character direction is right to left for Arabic, Hebrew, Persian,
  Urdu, Yiddish, Pashto, Sindhi, Dhivehi and Uyghur, left to right
  otherwise.
- `objc/flocale.nc` (144 lines): `NSLocale` (bridged with `CFLocale`)
  and its 15 keys, which are CFLocale's objects. Headers: `CFLocale.h`,
  `NSLocale.h`; in C, `Foundation.h` declares the keys and the calendar
  identifiers as `CFStringRef`.
- Tests: `tests/foundation/programs/locale.m` in all five builds:
  canonical identifiers and their parts, components both ways with
  keywords, en_US_POSIX's data, keys, equality and bridging; nine
  environments for the current locale and preferred languages (unset, C,
  POSIX over `LANG`, `LANG`, `LC_ALL` and `LC_MESSAGES` over `LANG`, a
  modifier, `LANGUAGE`, an invalid value). `test_frameworks`: canonical
  forms, nine malformed identifiers refused, parts, numeric regions,
  metric regions, key lookup. Negative: nil identifiers, a components
  argument that is not a dictionary and nil to the canonical methods
  raise `NSInvalidArgumentException`. The leak check covers locales.
- Mutants (with F2d's): 10 in locales. 5 caught at first. Of the
  others, tests were added for three (a modifier with no codeset,
  "de_DE@euro"; two keywords given out of order; a variant with a "!"),
  now caught; two were equivalent (the current locale treated "C" and
  "POSIX" specially, and `localeIdentifierFromComponents:` added the
  second "_" of "en__POSIX", both of which canonicalization already
  does), and that code was removed.
- Differences, recorded: the keys' string values ("kCFLocaleCountryCodeKey"
  and so on) are unconfirmed (OW-1); localized display names
  (`displayNameForKey:value:`) are not provided (OW-3);
  `availableLocaleIdentifiers` is only en_US_POSIX.

**F2d, the process (2026-12-20).**
- `objc/fprocess.nc` (235 lines): `NSProcessInfo`: one shared object;
  `arguments` (the guest's argv, UTF-8 or else ISO Latin-1), `environment`
  (live, entries without "=" left out), `processName` (settable; only what
  NSProcessInfo reports changes), `processIdentifier`,
  `globallyUniqueString` ("UUID-PID-COUNTER"), `hostName`,
  `operatingSystem` (`NSMACHOperatingSystem`), `operatingSystemVersion`
  and `isOperatingSystemAtLeastVersion:` (FD-9 as built, above),
  `operatingSystemVersionString` ("Version 11.6 (Quasar)"),
  `processorCount` and `activeProcessorCount` (the host's online CPUs),
  `physicalMemory`, `systemUptime` (`CLOCK_BOOTTIME`), `thermalState`
  nominal, low power mode and Mac Catalyst off. Header `NSProcessInfo.h`.
- `core/config.nc`: the `macos.version` key and `$QUASAR_MACOS_VERSION`
  (shown by `quasar config` with its source; ARCHITECTURE.md §7, the
  manual page).
- Tests: `tests/foundation/programs/process.m` against what the host
  reports (`uname -n`, `getconf`, `/proc/uptime`), with arguments
  including an empty one and one with a space, the environment, the
  version by default (11.6), from `$QUASAR_MACOS_VERSION` (12.3.1) and
  from a configuration file (13.0), and `isOperatingSystemAtLeastVersion:`
  with the same, an older, a newer and a later patch version.
  `tests/run`: `kern.osproductversion` follows the configured version.
  `test_config`: the key, its sources and eleven malformed versions.
  `tests/cli`: `quasar config` shows the key. Negative: a malformed
  `$QUASAR_MACOS_VERSION` stops `quasar run` with status 3 and the reason;
  `setProcessName:` with nil raises `NSInvalidArgumentException`.
- Mutants: 9 (the major, minor and patch comparisons, the version's
  numbers, the cached process name, four checks of the version's form).
  7 caught at first; the leak check now reads `processName`, which
  catches a name that is not kept. One survives: environment entries
  with an empty name ("=value") are left out, but neither `env` nor
  Perl can start a program with such an entry, so it is untested.
- Counts after F2: 287 CoreFoundation and 124 Foundation symbols (861 in
  all); 38 exported Foundation classes.

**F3a, the library directory and URLs (2026-12-20).**
- FD-4 applied as the owner decided (OW-2, (b)): a new `library`
  configuration key (an absolute path; default `<prefix>/Library`, so
  `~/.local/share/quasar/Library`), shown by `quasar config`.
  `NSSearchPathForDirectoriesInDomains` returns the user's Library,
  Caches and Application Support directories under it, always as
  absolute paths (a "~/Library" path would name the wrong directory);
  home folders (Documents, Desktop, ...) stay under `$HOME`. Nothing
  creates the directories.
- `libraries/cf/url.nc`: `CFURL` (31 functions). A URL is its string and
  an optional base. Parsing follows RFC 3986 (Appendix B's split, with
  the character set checked: a character outside it, "%" without two
  hexadecimal digits, a bad scheme, "[" or "]" outside the host, a
  second "#", or a port that is not digits gives NULL); resolution is §5.2.2 with §5.2.4's
  dot-segment removal and §5.3's recomposition. File URLs are
  "file://" and the percent-encoded path; a directory ends in "/";
  relative paths are relative to the current directory's URL, as
  `CFURLCreateWithFileSystemPath` documents. Only the POSIX path style
  (others give NULL); `CFURLCreateStringByAddingPercentEscapes` only for
  UTF-8.
- `objc/furl.nc`: `NSURL` (bridged with `CFURL`), `NSURLComponents`,
  `NSURLQueryItem`, `-[NSString stringByAddingPercentEncodingWithAllowedCharacters:]`,
  `-stringByRemovingPercentEncoding`, and NSCharacterSet's six URL sets.
  Headers: `CFURL.h`, `NSURL.h`.
- Tests: `test_frameworks`: all of RFC 3986 §5.4's normal (23) and
  abnormal (19) resolution examples, ten malformed references, parts of
  a URL with user, password, an IPv6 host, a port, an escaped path, a
  query and a fragment, a path that is not UTF-8, file URLs.
  `tests/foundation/programs/url.m` in all five builds: parts, relative
  URLs and their description, path edits, file URLs (non-ASCII and "#"
  in names, a relative path, `URLByAppendingPathComponent:` asking the
  file system), components (decoded and encoded parts, query items,
  IPv6 hosts, recomposition and the cases that cannot form a URL,
  resolving against a base), percent encoding with each set, CFURL's
  functions and bridging. Negative: five refused strings, and nil or
  empty strings, a base that is not a URL, a bad scheme, invalid encoded
  parts, a negative port, query items that are not items and a character
  set that is not one raise `NSInvalidArgumentException`. The leak check
  covers URLs and components. `tests/frameworks`: the search paths with
  a configured library; `tests/cli` and `test_config`: the `library` key.
  The negative fixtures that used `CFURLGetString` as a missing function
  now use `CFRunLoopGetCurrent` (F5).
- Differences, recorded: strings that are not URI references give nil
  for every SDK (macOS 14 percent-encodes them for programs built with
  its SDK); resolution is RFC 3986's (CFURL's own differs in corner
  cases, OW-1); `URLByDeletingLastPathComponent` of "file:///" gives
  "file:///../"; `NSURLComponents.queryItems` encodes "&" and "=" in
  names and "&" in values (what macOS does with them is unconfirmed,
  OW-1); the URL character sets are the RFC 3986 sets per component,
  with ";" left out of the path set; paths are not converted to
  Unicode's decomposed form; `URLByStandardizingPath` only removes dot
  segments (no symbolic links, no /private).
- Counts: 318 CoreFoundation and 130 Foundation symbols (898 in all);
  41 exported Foundation classes.
- Mutants: 22 (with one more re-run). 17 caught at first, 14 by
  `tests/foundation` and three by `test_frameworks` alone (a second "#",
  a bad scheme, removing "./" and "../" in the middle). Of the five
  left: merging with a base whose path is empty ("http://h" + "g"),
  CFURL equality with and without a base, and an unpaired surrogate in
  percent-encoding got tests in `test_frameworks` and are caught now;
  the extension's "k > 1" loop bound is equivalent (the check after the
  loop decides), and the check that a relative path's first segment has
  no ":" could not be reached (the scheme search takes any such ":"
  first), so it was removed. The IPv6 host's brackets, whose first
  mutant missed its pattern, were re-run and are caught. The library
  key's mapping is caught by `tests/frameworks` (the search paths), which
  the mutant harness does not run; it was checked by hand.

**F3b, files (2026-12-20).**
- `objc/ffile.nc`: `NSFileManager` (a shared `defaultManager`): exists,
  is a directory, readable, writable, executable, deletable;
  `attributesOfItemAtPath:error:` (type, size, dates, permissions, owner
  and group by number and name, link count, device and inode; a final
  symbolic link is not followed) and `setAttributes:` (permissions and
  modification date); directory contents, subpaths and
  `NSDirectoryEnumerator` (`level`, `skipDescendants`, `fileAttributes`),
  in name order; create a directory (with intermediates and
  permissions) or a file; copy (recursive, symbolic links copied as
  links, permissions kept), move (`rename(2)`, across file systems by
  copying and removing), remove (recursive), hard and symbolic links;
  the current directory; `URLsForDirectory:inDomains:` (FD-4's search
  paths as directory URLs), `temporaryDirectory`,
  `homeDirectoryForCurrentUser`, `displayNameAtPath:` (the last
  component), file system representations; the URL forms of create,
  copy, move, remove and link. `NSData` and `NSString`: read and write
  files and file URLs (atomic writes go through a temporary file beside
  the destination, renamed into place; `NSDataWritingWithoutOverwriting`;
  `usedEncoding:` reads a UTF-16 byte order mark or a UTF-8 one, else
  UTF-8).
- `objc/fhandle.nc`: `NSFileHandle` over a descriptor: opened from paths
  and URLs, the standard handles and the null device, any descriptor
  (closed on dealloc when asked); the older methods raise
  `NSFileHandleOperationException`, the newer ones (`...error:`) return
  NO or nil with an error. `availableData` reads a regular file to its
  end and otherwise returns after one read. `readInBackgroundAndNotify`
  and `readInBackgroundAndNotifyForModes:` came with REAL_APPLICATIONS.md
  R4c (RD-10): the run loop watches the descriptor and posts one
  `NSFileHandleReadCompletionNotification` per call. `readabilityHandler`
  and the other background methods are planned.
- Errors: `NSCocoaErrorDomain` with the codes Apple documents
  (`NSFileNoSuchFileError` 4 for removing, moving, linking and creating
  where a parent is missing; 256, 257, 258 and 260 for reading; 512, 513,
  514, 516, 640 and 642 for writing; 261 and 517 for encodings; 262 and
  518 for URLs that are not file URLs), `NSFilePathErrorKey`, and
  `NSUnderlyingErrorKey` holding the `NSPOSIXErrorDomain` error with
  macOS's errno. Which code macOS gives for some errno values
  (`ENOTDIR` listing a file, `EINVAL` reading a link that is not one) is
  not confirmed (OW-1); Quasar's choice is the read or write code above.
  The domain macOS uses for `NSFileHandle`'s error methods is not
  confirmed either.
- Headers: `NSFileManager.h` (with the error codes), `NSFileHandle.h`,
  `NSPathUtilities.h` (the search-path types, moved out of `Foundation.h`
  so that `NSFileManager.h` compiles on its own),
  and the file methods in `NSData.h` and `NSString.h`; in C,
  `Foundation.h` declares the attribute keys and the exception name. The
  SDK's `nil` and `Nil` are now `((void *)0)` as on macOS (they were
  typed `id` and `Class`, which made `error:nil` an error under
  `-Werror`). `frameworks.is_data` now also knows Foundation's string
  constants (NSLocale's keys, calendar identifiers, attribute keys).
- Tests: `tests/foundation/programs/files.m` in all five builds, in a
  tree with spaces and non-ASCII names: each operation above and its
  errors (missing files, a directory where a file is expected and a
  file where a directory is, existing destinations, an encoding that
  cannot hold the text, an unknown encoding, URLs that are not file
  URLs, closed handles, writing to a read handle; an unreadable file
  only when not run as root, and the runs so far were as root, so that
  case is not yet exercised), and nil paths raising `NSInvalidArgumentException`. The
  leak check covers files. `test_frameworks`: the new exports and data
  symbols.
- Differences, recorded: directory listings are sorted (macOS gives the
  file system's order); `NSFileCreationDate` is the status-change time
  (Linux's `stat` has no creation time); paths are not translated; the
  reading options (mapped, uncached) are accepted and ignored.
- Counts: 318 CoreFoundation and 156 Foundation symbols (924 in all);
  44 exported Foundation classes.
- Mutants: 23 (error codes for ENOTDIR and EEXIST, the underlying
  error, the atomic rename, refusing to overwrite, the byte order marks,
  sorting, "..", skipping descendants, copying links, removing
  directories, existing directories with intermediates, moving onto an
  existing item, nanoseconds of the modification date, the used
  encoding, the write code, hidden files, setting permissions, and in
  `NSFileHandle` the closed flag, truncation moving the offset, read
  lengths and the exception for a failed write). 22 caught at first; the
  one left (an atomic write ignoring `NSDataWritingWithoutOverwriting`)
  got a test and is caught. Not covered by a mutant: copying across
  file systems (the `EXDEV` fallback), which the test machine cannot
  arrange.

**F3c, bundles (2026-12-20).**
- `support/plist.nc` (FD-7, amended): the XML half of the property-list
  module, pure NovaC: the plist DTD's elements, the five predefined
  entities and character references (not NUL or surrogates), CDATA,
  comments, the XML declaration and a DOCTYPE without an internal subset
  (one with "[" is refused, so no entity can be declared), a byte order
  mark; integers in decimal or "0x" hex, signed 64-bit or unsigned above
  it; reals as strtod reads them (with "nan", "inf"); dates in the DTD's
  one form; base64 data with white space. Nesting stops at 256 levels.
  Every error has a reason and a byte offset. `libraries/cf/plist.nc`
  turns the tree into CF objects (a repeated key keeps its last value; an
  unsigned value above i64's range becomes a double, where CF keeps a
  128-bit number).
- `libraries/cf/bundle.nc`: `CFBundle` (16 functions): the main bundle
  (X.app for a program in X.app/Contents/MacOS with
  X.app/Contents/Info.plist, else the program's directory, as on
  macOS), bundles for other directories (application-style, flat, or a
  plain directory with an empty dictionary), one bundle per directory,
  the information dictionary (an Info.plist that does not read, or
  whose top level is not a dictionary, gives an empty dictionary and a
  warning naming the file, the reason and the byte), identifiers and
  lookup by identifier among the bundles made so far, the resources and
  executable URLs, resources by name, type and subdirectory (then
  Base.lproj, then the development region's .lproj), resources of a
  type, localizations. Code loading is not supported.
- `objc/fbundle.nc`: `NSBundle` (not bridged, as on macOS) over it:
  `mainBundle`, `bundleWithPath:`/`URL:`/`Identifier:`, `initWithPath:`,
  the paths and URLs, `infoDictionary`, `objectForInfoDictionaryKey:`,
  `pathForResource:ofType:(inDirectory:)`,
  `URLForResource:withExtension:(subdirectory:)`, the plural forms,
  `localizations`, `developmentLocalization`, `preferredLocalizations`
  (the development region; the user's languages are not consulted), and
  `load`/`isLoaded` (YES only for the main bundle). Headers `CFBundle.h`,
  `NSBundle.h`.
- Tests: `test_frameworks`: a document with every type, entity and
  CDATA, the 64-bit limits, dates, base64, empty containers, a repeated
  key; 34 malformed or hostile documents refused (including an entity
  declared in a DOCTYPE, an unterminated CDATA, nesting of 300 levels);
  the error's offset. `tests/foundation`: `bundle.m` built twice
  (macOS 11 at -O2, and -O0) and run as `BundleTest.app` through
  `quasar open` with a configured applications directory (Info.plist
  values of each type, resources, other bundles beside it, a malformed
  Info.plist and one that is an array, each with its warning, a missing
  executable, a missing directory and a file as a bundle (nil)), and run
  outside any bundle with `quasar run`.
- Differences, recorded: the information dictionary does not get the
  keys CF adds (`CFBundleInfoPlistURL`, `CFBundleNumericVersion`);
  binary Info.plist files are F4's (until then an empty dictionary and a
  warning); bundles are found by identifier only among those already
  made; a program's main bundle is computed from its path when
  CoreFoundation starts.
- Counts: 334 CoreFoundation and 158 Foundation symbols (942 in all);
  45 exported Foundation classes.
- Mutants: 26, all caught: 18 in the reader (the nesting limit,
  entities, CDATA, character references to surrogates and in hex, the
  64-bit limits and the unsigned flag, reals without digits, leap days,
  the date epoch, base64 after padding and with leftover bits, a DOCTYPE
  internal subset, end tags with another name, content after </plist>,
  keys outside dictionaries and values without keys) and 8 in bundles
  (the resources directory, finding X.app from its program, Base.lproj,
  leaving Base out of the localizations, one bundle per directory, a
  missing executable, the type filter, a top level that is not a
  dictionary). Before running them, four tests were added for mutants
  the first tests would have missed (base64 with leftover bits, an end
  tag of the same length, a missing executable, an array Info.plist).

**F4a, property lists (2026-12-21).**
- `support/plist.nc` (FD-7) is complete. Binary reading (`bplist00`):
  the trailer is checked (offset and reference widths of 1-8 bytes, the
  top object inside the table, the table inside the file, every offset
  past the header and before the table, every length checked against
  overflow); integers of 1, 2, 4 and 8 bytes and 16-byte integers in
  i64's range or the unsigned range above it; reals of 4 and 8 bytes;
  dates; data; ASCII strings (a byte above 0x7f is refused) and UTF-16
  strings (surrogates must pair); UIDs of 1-8 bytes; arrays and
  dictionaries whose keys must be strings. An object referenced twice is
  read once; a reference cycle and nesting past 256 levels are refused;
  null and the other markers that property lists do not have are refused.
  OpenStep reading (the old ASCII format and `.strings` files): quoted
  and bare strings, the escapes with octal (not NUL), `\U` and surrogate
  pairs, `<hex>` data, comments, a trailing comma in arrays, a byte order
  mark, a top-level dictionary without braces and a `"key";` entry
  (`.strings`), an empty file as an empty dictionary. Text in the XML and
  OpenStep forms must be UTF-8. `read` detects the format. Writing: XML
  in Apple's layout (tabs, the DOCTYPE, base64 in lines of 68, the
  shortest real that reads back, dates clamped to years 0-9999 and NaN as
  the epoch), and binary with the smallest widths, ASCII or UTF-16
  strings, the smallest integers, and an object shared in the tree
  written once.
- `libraries/cf/plist.nc`: CFPropertyList (6 functions:
  `CreateWithData`, `CreateData`, `IsValid`, `CreateDeepCopy`, and the
  deprecated `CreateFromXMLData`, `CreateXMLData`) with the three
  mutability options, the format out-parameter and errors in
  `NSCocoaErrorDomain` (3840 for a document that does not read, with the
  reason and byte offset; 3852 for an object that cannot be written).
  Shared objects in a CF graph are converted once both ways, and
  reading a binary plist whose shared objects would expand to too many
  mutable objects is refused instead of exhausting memory.
- The loader (`loader/bundle.nc`, `loader/registry.nc`) and CFBundle now
  read Info.plist with the module, so bundles with a binary Info.plist
  run, and the loader's own XML scanning is gone.
- `objc/fplist.nc`: `NSPropertyListSerialization` (the three methods and
  the two deprecated ones; nil data raises) and the plist file methods of
  `NSDictionary` and `NSArray` (`...WithContentsOfFile:`/`URL:`,
  `URL:error:`, the `init` forms, `writeToFile:atomically:`,
  `writeToURL:atomically:` and `writeToURL:error:`, which write XML
  atomically). Headers `CFPropertyList.h`, `NSPropertyList.h`.
- Quasar's choices, recorded in the module: a UID reads as a dictionary
  `{CF$UID = n}` and such a dictionary writes as a UID (CF has a private
  UID type); dictionary keys are written in `CFStringCompare` order;
  OpenStep is read but not written (as on macOS, writing it fails).
- Tests: `test_frameworks` (349): binary files written by Python's
  `plistlib` read byte for byte, and Quasar's output equal to plistlib's
  where the layout is defined; offsets of 1, 2, 4 and 8 bytes; 2-byte
  references; every type through CF; 40 levels of shared objects; 32
  malformed binary files and 16 malformed OpenStep files refused with
  their reasons; negative 16-byte integers; 4-byte reals; nesting of 200
  (read) and 300 (refused); NaN and far dates. `test_macho`: Info.plist
  in XML with entities, OpenStep and binary, and errors. The Mach-O and
  application tests: an application with a binary Info.plist runs, one
  that is too short is refused with its reason. `tests/foundation`:
  `plist.m` (each method, format and option, errors and files) in all
  builds; the flat test bundle's Info.plist is now binary. The leak
  check covers property lists.
- Robustness: `tests/validate/plistcheck.nc` writes fixtures (every type
  in XML and binary, 24 levels of shared objects, OpenStep, `.strings`)
  and, for a file, reads it, writes it back in XML and binary, and
  checks the round trips through the module and CF with each option.
  `run.sh` runs it over mutated fixtures and under memcheck. Runs so far:
  10,000 mutated files with no failure; 255 memcheck runs with no error.
  Python's `plistlib` reads Quasar's XML and binary output with equal
  values (UIDs aside, as above).
- Counts: 340 CoreFoundation and 160 Foundation symbols (950 in all);
  46 exported Foundation classes.
- Mutants: 46, all caught: 17 in the binary reader (each check of the
  trailer, offsets below the header, cycles, the memo of shared objects,
  the nesting limit, negative 16-byte integers, surrogate pairs, ASCII
  strings above 0x7f, non-string keys, 4-byte reals, UID lengths, integer
  counts wider than 8 bytes, the overflow check of lengths, null), 7 in
  the OpenStep reader (line ends in comments, octal NUL, `"key";`, a
  trailing comma, braceless dictionaries, nesting, lone surrogates), 5
  in the XML writer (escaping `&`, base64 padding, the precision of
  reals, the month of dates, the UID dictionary), 3 in the binary writer
  (UTF-16 strings, the reference width, shared objects written once), 10
  in CF (the memo and the budget for shared objects, writing UIDs, key
  order, the three mutability options, refusing to write OpenStep,
  non-string keys, the nesting limit, the error code) and 4 in
  `NSPropertyListSerialization` and the collection file methods (a
  mutable top level, the type check, atomic writing to URLs, nil data).
  Each was caught by a failing test, a panic or a crash, before the
  Foundation suite or in it.

**F4b, JSON (2026-12-21).**
- `support/json.nc`: RFC 8259 text read into a tree, in pure NovaC.
  The text may be UTF-8, UTF-16 or UTF-32 in either byte order, with or
  without a byte order mark (the encoding found from the zero bytes of
  the first characters, as RFC 4627 §3 described); overlong UTF-8,
  surrogates in UTF-8, UTF-16 and UTF-32 text, and odd UTF-16 lengths
  are refused. Strings take the escapes of RFC 8259 §7 only, a `\u`
  surrogate pair for characters above U+FFFF and no unpaired surrogate,
  and no unescaped character below U+0020. Numbers follow the grammar (no
  leading zero, digits after the point and in the exponent); an integer
  that fits in 64 bits is an integer, anything else a double, and one
  beyond a double's range is refused. Whitespace is space, tab, LF and CR
  only. Nesting stops at 512 levels. Every error has a reason, a line and
  a column (in characters; CR LF counts as one line end).
- `objc/fjson.nc`: `NSJSONSerialization` (`JSONObjectWithData:options:error:`,
  `dataWithJSONObject:options:error:`, `isValidJSONObject:`) with the
  reading options (mutable containers, mutable leaves, fragments) and
  the writing options (pretty printed, sorted keys, fragments, no slash
  escape). Errors are `NSCocoaErrorDomain` 3840 with
  `NSDebugDescription` naming the problem and its place; writing an
  invalid object (NaN, an infinity, a non-string key, a type JSON lacks)
  raises `NSInvalidArgumentException` (Apple documents that it raises). Header
  `NSJSONSerialization.h`.
- Quasar's choices, recorded in the module: numbers that are not 64-bit
  integers read as doubles (Apple may give `NSDecimalNumber`); a repeated
  key keeps its last value; error wording is Quasar's; pretty printing
  indents by two spaces and writes `"key" : value`, `[]` and `{}` for
  empty containers (macOS's spelling not verified); doubles are written
  in the shortest form that reads back. Planned: the JSON5 and
  top-level-dictionary reading options (the text is read as strict JSON
  with them) and the stream methods (Quasar has no `NSStream`).
- Tests: `test_frameworks`: 31 JSON checks — RFC 8259 §13's two examples
  read value by value, every encoding with and without a byte order mark,
  surrogate pairs and lone surrogates (escaped and in UTF-16/UTF-32
  text), overlong UTF-8, control characters, unknown escapes, whitespace
  other than the four, a key without its opening quote, number limits
  (i64's ends, 2^64, 1e400), leading zeros, nesting of 512 and 513, line
  and column of errors with CR LF. `tests/foundation`: `json.m` in all
  five builds (writing with each option, sorted keys in
  `CFStringCompare` order, escapes, invalid objects raising, reading
  with each option, errors with their positions, UTF-16 data, a repeated
  key, nil data raising). The leak check covers reading and writing.
- Robustness: `tests/validate/jsoncheck.nc` (VALIDATION.md): its four
  fixtures mutated, each copy read with fragments allowed, converted
  with each reading option, written compact and pretty with sorted keys
  and read back equal; a refusal must name a reason, line and column.
  Runs so far: 8,000 mutated documents with no failure; 204 memcheck runs
  with no error.
- Counts: Foundation 162 symbols (952 in all); 47 exported Foundation
  classes.
- Mutants: 35, all caught: 22 in the reader (byte order marks, the
  UTF-32 range and surrogate checks, odd UTF-16 lengths and unpaired
  UTF-16 surrogates, overlong UTF-8, control characters, unknown
  escapes, lone and unpaired `\u` surrogates, leading zeros, digits
  after the point and in the exponent, i64's two ends, numbers past a
  double, the nesting limit, the opening quote of keys, the colon,
  fragments, text after the value, whitespace, CR LF), 9 in the writer
  (the slash escape, control characters, NaN, infinities, non-string
  keys, sorted keys and their order, fragments, empty containers when
  pretty-printing) and 4 in reading through `NSJSONSerialization`
  (mutable leaves, mutable containers, a repeated key, nil data). Six
  survived the first run (overlong UTF-8, U+001F, unknown escapes,
  whitespace, a key without its opening quote, the repeated key); the
  tests above were added for them and catch them.
- Found by fuzzing the keyed-archive decoder being written for F4d, and
  fixed here (in F4a's code): reading a binary property list
  whose dictionary repeats a key could hand a freed object to a later
  reference to the replaced value (the memo of objects made for shared
  nodes held no reference). The memo now holds one; `test_frameworks`
  reads [{k = x; k = y}, x] 64 times (it crashed before the fix).

**F4c, defaults (2026-12-21).**
- `libraries/cf/prefs.nc`: CFPreferences (14 functions and the six
  `kCFPreferences...` constants). A domain is (application, user, host);
  the current user's domains are binary property lists in FD-4's
  `Preferences` directory (`<app>.plist`, and `ByHost/<app>.<host
  id>.plist` with /etc/machine-id written as a UUID), the global domain
  as `.GlobalPreferences`, an absolute-path application name as that
  file. Any user's and other users' domains, and names with another
  "/", "." or "..", are kept in memory only (synchronizing one with
  changes gives false). Values are read again when the file's inode,
  size or modification time changes. Changes are kept until the domain is
  synchronized or the process exits; synchronizing takes an flock(2) of
  the Preferences directory, re-reads the file, applies only this
  process's changes and renames a temporary file into place (mode 0600),
  so two processes writing different keys lose neither; a domain left
  empty loses its file. A file that does not read as a dictionary is
  ignored with a warning and replaced at the next write. Header
  `CFPreferences.h`.
- `objc/fdefaults.nc`: `NSUserDefaults` (standard and suite instances,
  the typed getters and setters, `registerDefaults:`,
  `dictionaryRepresentation`, persistent and volatile domains, the
  domain names `NSGlobalDomain`, `NSArgumentDomain`,
  `NSRegistrationDomain`). The search list: the argument domain (`-key
  value` pairs, the value read as a property list else a string), the
  application's domains with suites and the global domain, the
  registration domain. A value that is not a property list raises
  `NSInvalidArgumentException`. Header `NSUserDefaults.h`.
- Quasar's choices, recorded in the modules: a set or removal writes the
  domain at once (macOS writes soon after through cfprefsd), so
  `synchronize` re-reads; volatile domains belong to each object;
  `initWithSuiteName:` with `NSGlobalDomain` or the main bundle's
  identifier gives nil; nothing is ever forced; files are not fsync'ed.
  Planned: `setURL:forKey:`/`URLForKey:` and
  `NSUserDefaultsDidChangeNotification`; `CFPreferencesCopyApplicationList`.
- Tests: `test_frameworks`: 24 checks of the CF layer (booleans and
  integers from every value type, integer strings past 64 bits, any-user and other-user domains in
  memory, a removal, invalid dictionaries, the constants). `tests/foundation`:
  `defaults.m` at -O2 and -O0, each with a Preferences directory of its
  own: a first process writes every type and checks the search list
  (arguments over the application over the global and registration
  domains, suites, volatile domains, refused values and domain names); a
  second process reads it back, including a change written only at
  exit; two processes writing 80 keys each at once lose none; a corrupt
  file is ignored with its warning and replaced; then the CF functions.
  The leak check covers defaults.
- Counts: CoreFoundation 360 and Foundation 167 symbols (977 in all);
  48 exported Foundation classes.
- Mutants: 25, all caught: 14 in CFPreferences (the file stamp, merging
  pending changes when synchronizing, the lock, removals, unlinking an
  empty domain, writing at exit, the global domain, any-user domains,
  names that must stay in memory, the host id, the file mode, integer
  overflow, case folding of booleans, copying values) and 11 in
  NSUserDefaults (argument values as property lists, the argument
  domain first, refusing values, the global suite, volatile domains,
  string values, string arrays, registration, empty domains, writing
  through, checking persistent domains). The overflow mutant survived
  the first run; the integer-string tests were added for it. The lock
  mutant is caught by the two-process run, which depends on the
  processes overlapping.

**F4d, keyed archives (2026-12-21).**
- `objc/fcoder.nc`: `NSCoder`, `NSKeyedArchiver`, `NSKeyedUnarchiver`
  (FD-8 as amended). Archives are property lists (binary, or XML on
  request) with `$archiver`, `$version` 100000, `$top` and `$objects`
  (`$null` first); each object is written once and referenced by UID,
  so shared objects and cycles survive. Strings, numbers and immutable
  data are stored as themselves; other objects as dictionaries with
  `$class` naming `$classname` and `$classes`. Built in: `NSString`,
  `NSMutableString` (`NS.string`), `NSNumber`, `NSData`,
  `NSMutableData` (`NS.data`), `NSDate` (`NS.time`), `NSArray`, `NSSet`
  and their mutable forms (`NS.objects`), `NSDictionary`,
  `NSMutableDictionary` (`NS.keys`, `NS.objects`), `NSNull`, `NSUUID`
  (`NS.uuidbytes`), `NSURL` (`NS.base`, `NS.relative`). Any other object
  is sent `encodeWithCoder:` and decoded with `alloc` and
  `initWithCoder:`; an object without them raises
  `NSInvalidArgumentException` when archived, and an archive naming a
  class without `initWithCoder:` is refused.
- The API: the class methods (with and without secure coding, the
  deprecated ones, files), `initRequiringSecureCoding:`,
  `initForWritingWithMutableData:`, `outputFormat`, the keyed encoders
  and decoders of objects, booleans, integers of each width, floats,
  doubles and bytes, `containsValueForKey:`,
  `decodeObjectOfClass(es):forKey:`, `decodingFailurePolicy`, `error`;
  `NSCoding`/`NSSecureCoding` and `+supportsSecureCoding` (YES) on the
  built-in classes and `NSValue`. Exports `NSInvalidArchiveOperationException`,
  `NSInvalidUnarchiveOperationException`, `NSKeyedArchiveRootObjectKey`.
  Header `NSKeyedArchiver.h`.
- Since APPKIT.md A9c1 (AD-13): `NSCoder`'s geometry additions
  (`encodePoint:forKey:`, `encodeSize:forKey:`, `encodeRect:forKey:` and
  the three `decode...ForKey:`), for every coder: the value is the string
  `NSStringFromPoint` and its siblings write, read back with
  `NSPointFromString` and its siblings (a missing key or a value that is
  not a string reads as zero). Nibs store frames the same way. Tested in
  `archive.m`.
- Secure coding: a class must answer YES to `+supportsSecureCoding` and
  each decoded object (and a collection's elements) must be of an
  allowed class. Errors are `NSCocoaErrorDomain` 4864 (corrupt, or an
  unexpected class), 4865 (no root object), 4866 (a value that cannot be
  archived); with the raising policy, the matching exceptions. Nesting
  stops at 512; a collection that contains itself fails as corrupt; a
  64-bit value read as 32 bits fails the decoding.
- Quasar's choices, recorded in the module: `-[NSKeyedArchiver init]`
  requires secure coding (not verified on macOS);
  `encodeConditionalObject:forKey:` encodes the object;
  `decodeObjectForKey:` under secure coding accepts any class that
  supports it. Planned: unkeyed coding, `classForKeyedArchiver`,
  `awakeAfterUsingCoder:`, delegates, class-name mappings, and the
  classes FD-8 lists.
- Tests: `tests/foundation`: `archive.m` in all five builds — every
  built-in class round trip (mutability kept), a program's classes with
  a cycle and a shared object, the archive's layout, XML output, every
  scalar width with missing keys, unexpected classes, classes without
  secure coding, an object that cannot be archived, ten malformed
  archives with their reasons (a reference one past the end, a class that
  does not decode itself, 600 levels of nesting where 500 read), both
  failure policies, a file; and 3,000
  damaged copies of an archive decoded securely and not, with no crash.
  The leak check covers archiving.
- Robustness: 40,000 damaged archives decoded with no crash, once the two
  faults the first runs found were fixed:
  a dictionary lookup on a value of another type
  (every lookup now checks the kind) and the property-list bug fixed
  in F4b's record. Memcheck: the decoder runs only inside `quasar run`,
  which valgrind cannot host (VALIDATION.md); the property-list layer it
  reads through is covered by plistcheck's memcheck runs.
- Counts: Foundation 176 symbols (986 in all); 51 exported Foundation
  classes.
- Mutants: 11, all caught: the kind check of every dictionary lookup (by the
  fuzzing), the nesting limit, a collection that contains itself, the
  allowed classes, secure coding, a class without `initWithCoder:`, a
  reference one past the end, `$version`, the class check of an object
  decoded before, the 32-bit range, and the mutable array's class
  name. Five survived the first run (nesting, `initWithCoder:`, one
  past the end, `$version`, the second class check); the malformed
  archives above were added for them and catch them.

**F4e, localized strings (2026-12-21).**
- `libraries/cf/bundle.nc`: `CFBundleCopyLocalizedString`,
  `CFBundleCopyPreferredLocalizationsFromArray`,
  `CFBundleCopyLocalizationsForPreferences`; `CFBundleGetLocalInfoDictionary`
  now gives the chosen localization's `InfoPlist.strings`, and
  `CFBundleGetValueForInfoDictionaryKey` prefers its values. The
  `CFCopyLocalizedString...` macros in `CFBundle.h`.
- The user's languages: `AppleLanguages` from the argument domain
  (`-AppleLanguages '(fr)'`), else along
  the application's preference search list, else
  `CFLocaleCopyPreferredLanguages` (LANGUAGE, LC_ALL, LC_MESSAGES, LANG).
  A bundle's localization is chosen once, at first use: the first of the
  user's languages it has, exactly, by a shorter form ("fr-CA" gives
  "fr", "zh-Hant-TW" gives "zh-Hant") or by language ("en" finds
  "en-GB"); else the development region; else its first localization.
  Names compare without case, with "_" as "-", and the old names
  (English, French, German, Japanese, Spanish, Italian, Dutch) as codes.
- Resources are found in the resources directory, then the chosen
  localization's `.lproj`, `Base.lproj` and the development region's
  `.lproj`; a string table is the first `<table>.strings` found that
  way ("Localizable" when no table is named). Tables may be OpenStep
  text, XML or binary property lists, in UTF-8 or UTF-16 with a byte
  order mark; each file is read once. A table that does not read is
  ignored with a warning. A missing key gives the value when it is not
  empty, else the key.
- `NSBundle`: `localizedStringForKey:value:table:`,
  `+preferredLocalizationsFromArray:` and `...forPreferences:`,
  `localizedInfoDictionary` (the information dictionary with the
  `InfoPlist.strings` values in place), `preferredLocalizations` (the
  chosen localization); the `NSLocalizedString...` macros in
  `NSBundle.h`.
- Quasar's choices: a key missing from the chosen table is not looked
  up in the development region's table (whether macOS does is not
  verified); a lone surrogate in a UTF-16 table becomes U+FFFD; the
  localization is fixed for the process (later `AppleLanguages` changes
  are not seen). Planned: `.stringsdict` plurals (they need CLDR plural
  rules), `NSShowNonLocalizedStrings`, `CFBundleCopyResourceURLForLocalization`.
- Tests: `test_frameworks`: 14 checks of choosing a localization.
  `tests/foundation`: `localize.m` with a bundle made by `run.sh`
  (development region en; en, fr, de; tables in text, UTF-16 in both
  byte orders and binary; two malformed tables, whose warnings are
  checked), under French, under a language the bundle lacks, and with
  `-AppleLanguages '(de)'` over LANGUAGE: tables, missing keys and
  tables, values, localized resources, `InfoPlist.strings`, the CF
  functions and macros, the main bundle. The bundle tests now fix
  LANGUAGE=en (their bundle has de.lproj).
- Counts: CoreFoundation 363 symbols (989 in all).
- Mutants: 12, all caught: shortening a language ("fr-CA" to "fr"), matching
  by language, case, "_" as "-", the old names, the development-region
  fallback, the chosen `.lproj` in the resource search, UTF-16 tables
  and their byte order, an empty value, localized information values,
  and the argument domain's `AppleLanguages`. Two (case and matching
  by language) survived the first run because their test's expected
  answer was also the fallback; the tests were reordered and catch
  them.

**F5a, Grand Central Dispatch (2026-12-21).** LD-006 decided: FD-5 (a)
(LANGUAGE_DECISIONS.md).
- `objc/gcd.nc` (NovaC, about 1,500 lines), resolved by Quasar's
  libSystem after the block runtime: 61 names (58 functions; the data
  symbols `_dispatch_main_q`, `_dispatch_queue_attr_concurrent`,
  `_dispatch_source_type_timer`). Queues (serial, concurrent, the main
  queue, four global queues for the QoS classes and priorities),
  `dispatch_async`/`sync`, the barrier forms, `after`, `apply`, `once`,
  `main`, groups (async, enter/leave, wait with a timeout, notify),
  semaphores, `dispatch_time`/`walltime`, contexts and finalizers,
  queue-specific data, suspend/resume, timer sources (repeating and
  one-shot, event and cancel handlers, `get_data` counting missed
  firings), and every `_f` form.
- Dispatch objects are Objective-C objects (`OS_dispatch_queue` and the
  others, subclasses of `NSObject`), so ARC manages them; the main and
  global queues are never freed. Work runs on a pool of guest threads
  (started as `pthread_create`'s are), added while no thread is idle, up
  to 64; each block runs in its own autorelease pool. A queued item keeps
  its queue alive, and a resumed source stays alive until it is
  cancelled, as on macOS. `dispatch_sync` runs on the calling thread, at
  once when the queue is free; to the main queue it runs on the main
  thread. The main queue is drained by `dispatch_main` (and by the main
  run loop from F5b on).
- Stopped with libdispatch's message, status 134, as on macOS:
  `dispatch_sync` onto the serial queue (or the main queue) the thread
  is already running, an unbalanced `dispatch_group_leave`, and
  `dispatch_resume` of an object that is not suspended.
- `include/dispatch/dispatch.h`, included by `Foundation/Foundation.h`:
  in Objective-C the types are `NSObject<OS_dispatch_queue> *` and the
  others, and the create functions return retained objects; in C they are
  opaque pointers. `dispatch_retain`/`release` are declared only without
  ARC.
- Quasar's choices: `dispatch_set_target_queue` records the target but
  work runs on the object's own queue; QoS, inactive and
  autorelease-frequency attributes are accepted and not kept
  (`dispatch_activate` does nothing); `dispatch_apply` on a serial queue
  runs on the calling thread in order; timer leeway is not used.
  Planned: file-descriptor, signal and other sources (their types are
  not provided, so programs using them fail to load with the name),
  dispatch I/O, dispatch data, `dispatch_block_create`.
- Tests: `test_dispatch` (54 checks on one thread: time arithmetic and
  its limits, the global queues and the identifiers and flags they
  refuse, labels, semaphores and groups with timeouts, once, specific
  data, contexts, `dispatch_sync` and serial `dispatch_apply`, timer
  sources, the names). `tests/foundation`: `dispatch.m` for the five
  builds (ordering of 1,000 blocks, a group of 200, barriers, semaphores
  across threads, once from 8 threads, nested sync, apply, after,
  finalizers, suspend, repeating, one-shot and released timers, the main
  queue from 20 threads and `dispatch_sync` to it), run 25 more times;
  the core checks 200 times in one process; the four misuses.
  `tests/sdk`: the header as C11, C++17 and Objective-C.
- Counts: libSystem 318 names (61 dispatch).
- Mutants: 22, all caught: serial queues running two blocks at once,
  barriers (running, at the head, a `barrier_sync` on a free queue),
  suspension, group leave and notify, semaphore counts and their
  timeouts, once, the sync-to-own-queue check, time clamping, `after`'s
  deadline, serial `apply`, specific-data destructors, the main queue's
  sync run twice, queues and sources kept alive while used, timer
  counts, over-resume, global-queue flags, label copies, finalizers. Two
  (a notify registered on a busy group, a `barrier_sync` on a free
  concurrent queue) survived the first run; `dispatch.m` gained both
  checks and catches them. One (a barrier running beside other work) is
  caught only by the 200-round stress run.

**F5b, run loops and timers (2026-12-21).**
- `libraries/cf/runloop.nc`: `CFRunLoop` (one per thread, made when first
  asked for; the main thread's is `CFRunLoopGetMain`'s), modes and
  `kCFRunLoopCommonModes` (the run loop's set of common modes,
  `kCFRunLoopDefaultMode` at first; `CFRunLoopAddCommonMode`),
  `CFRunLoopRun`/`RunInMode` with their four results, `Stop` (also before
  a run: the next run returns at once), `WakeUp`, `IsWaiting`,
  `CopyCurrentMode`, `CopyAllModes`, `GetNextTimerFireDate`,
  `PerformBlock` (a mode or an array of modes). `CFRunLoopTimer` (also
  with a handler block): fire dates, intervals, order, tolerance (kept),
  contexts whose info is retained and released by their callbacks.
  Version-0 `CFRunLoopSource`s (schedule, cancel, perform, signal,
  invalidate) and `CFRunLoopObserver`s (the six activities, repeating or
  not, handler blocks). 51 functions and the two mode constants.
- One pass of a run: observers before timers and before sources, the
  performed blocks, the signalled sources by order, the main dispatch
  queue (the main run loop in a common mode, F5a's queue woken through the
  run loop), the timers due by date and order; then the run returns or
  sleeps on a condition variable until the next timer, the limit, a
  wakeup or a stop, with observers before and after waiting. A timer that
  falls behind fires once and moves to the first date after now; a
  one-shot timer is invalidated after it fires; a timer is in one run
  loop only (a second is refused with a warning). No callout runs while
  the run loop's lock is held: releases and cancel callbacks are queued
  until it is released.
- `objc/frunloop.nc`: `NSRunLoop` (`currentRunLoop`, `mainRunLoop`,
  `getCFRunLoop`, `currentMode`, `addTimer:forMode:`, `run`,
  `runUntilDate:`, `runMode:beforeDate:` (NO only when the mode has
  nothing to run, as Apple documents), `acceptInputForMode:beforeDate:`,
  `limitDateForMode:`, `performBlock:`, `performInModes:block:`), each
  pass in its own autorelease pool; `NSDefaultRunLoopMode`,
  `NSRunLoopCommonModes`. `NSTimer`, toll-free bridged with
  `CFRunLoopTimer` (`__NSCFTimer`): the target-and-selector and block
  forms, scheduled or not, the two initializers, `fire`, `invalidate`,
  `isValid`, `fireDate`, `timeInterval` (0 for one-shot timers),
  `userInfo`, `tolerance`; the target and user info are retained until the
  timer is invalidated; a repeating interval of 0 or less is 0.1 ms.
- Headers: `CoreFoundation/CFRunLoop.h`, `Foundation/NSRunLoop.h`,
  `Foundation/NSTimer.h`; `CFBase.h` now includes `<stdbool.h>` as
  Apple's does (`true` and `false` for `Boolean` arguments).
- Quasar's choices: waiting is a condition variable, not Mach ports;
  version-1 sources are refused (NULL, with a warning); timer tolerance
  is not used; a thread's run loop is not freed when the thread ends.
  Planned: `CFRunLoopObserver` and timer `copyDescription` in
  descriptions, `NSPort` and `NSMachPort`.
- Tests: `test_frameworks` (33 more checks: the order of timers due
  together, contexts retained and released, late repeating timers and
  their schedule, common modes, sources (performed once per signal), a
  one-shot observer, stop, the names). `tests/foundation`: `runloop.m` for the
  five builds (modes and common modes, timer order, repeating and late
  timers, a timer in a second run loop, sources signalled from another
  thread, observers, stop from another thread and before a run, the main
  queue in the main run loop, performed blocks, NSTimer's forms and the
  life of its target, three refused arguments, a run loop on another
  thread, woken without waiting for the timeout), run 25 more times, and
  its two warnings. The programs
  `tests/sdk` and `tests/frameworks` used as missing functions now use
  `CFMachPortGetTypeID`.
- Mutants: 21, all caught: the order of timers due together, a one-shot
  timer left valid, a late repeating timer's schedule, the common modes
  (never matching; the main loop empty), stop before a run and after a
  handled source, a signal left set, the cancel and schedule callbacks,
  one-shot observers, a timer added to two run loops, the context's
  retain, the wakeup broadcast, blocks in any mode, sources not
  performed, `runMode:beforeDate:` on an empty mode, `fire` on a one-shot
  NSTimer, a zero interval, an unretained target, a nil target. Five
  survived the first run and are caught by the checks added for them
  (timer order, the late timer's schedule, the signal reset, stop before
  a run, waking a waiting thread).
- Counts: CoreFoundation 416 symbols, Foundation 182 (1,109 in all).

**F5c, notifications, threads and locks (2026-12-21).**

- `objc/fnotify.nc`: `NSNotification` (`notificationWithName:object:`,
  `...userInfo:`, `initWithName:object:userInfo:`, `name`, `object`,
  `userInfo`, `copy`) and `NSNotificationCenter` (`defaultCenter`, made
  at first use and kept; `addObserver:selector:name:object:`,
  `addObserverForName:object:queue:usingBlock:` returning a token,
  `removeObserver:`, `removeObserver:name:object:`, `postNotification:`,
  `postNotificationName:object:` and `...userInfo:`). Delivery is
  synchronous on the posting thread, in the order observers were added;
  a nil name or object matches any, an object by identity. Selector
  observers are held weakly (an observer freed without being removed is
  skipped and forgotten, as since macOS 10.11); an observer removed while
  a notification is delivered does not receive it if it has not yet, and
  one added then does not receive it. A subclass of `NSNotification` is
  matched through its own accessors and delivered as itself. The center's
  lock is never held while an observer runs.
- `objc/fthread.nc`: `NSThread` (`currentThread`, `mainThread`,
  `isMainThread`, `isMultiThreaded`, `detachNewThreadSelector:...`,
  `detachNewThreadWithBlock:`, `initWithTarget:selector:object:`,
  `initWithBlock:`, `start` (an exception the second time), `main`
  (overridable), `exit`, `sleepForTimeInterval:`, `sleepUntilDate:`,
  `isExecuting`, `isFinished`, `isCancelled`, `cancel`, `name`,
  `threadDictionary`, `stackSize` (512 KB by default, rounded to pages),
  `threadPriority`, `qualityOfService`); threads are made with
  `quasar_pthread_create`, each `main` in its own autorelease pool;
  `NSWillBecomeMultiThreadedNotification` (once) and
  `NSThreadWillExitNotification` are posted. `NSLock` (an error-checking
  mutex: `tryLock`, `lockBeforeDate:`, `name`; relocking by the owner
  logs a deadlock and waits for ever, as Apple's does; unlocking when not
  locked logs), `NSRecursiveLock`, `NSCondition` (`wait`,
  `waitUntilDate:`, `signal`, `broadcast`), `NSConditionLock`
  (`initWithCondition:`, `condition`, `lockWhenCondition:` and the
  `try` and `beforeDate:` forms, `unlockWithCondition:`). NSObject's
  `performSelector:withObject:afterDelay:` (and `inModes:`, a one-shot
  timer in the current run loop), `cancelPreviousPerformRequestsWithTarget:`
  (and `selector:object:`, arguments compared with `isEqual:`),
  `performSelectorOnMainThread:...` and `performSelector:onThread:...`
  (with and without `modes:`; queued on the thread's run loop, which is
  woken, in the common modes by default; `waitUntilDone:YES` on the
  target thread itself performs at once) and
  `performSelectorInBackground:withObject:`.
- `libraries/cf/runloop.nc`: `perform_fn`, a native function queued
  with the performed blocks, waking the run loop.
- Headers: `Foundation/NSNotification.h`, `Foundation/NSThread.h`,
  `Foundation/NSLock.h` (with `NSLocking`); `NSRunLoop.h` gained
  NSObject's delayed-performing methods.
- Quasar's choices: a queue passed to `addObserverForName:...` raises
  `NSInvalidArgumentException` until operation queues exist (F5d);
  the object of a thread NSThread did not start (a dispatch worker, a
  plain pthread) is made at first use and kept while the process runs;
  `threadPriority` and `qualityOfService` are recorded, not applied; a
  `performSelector:onThread:` to a thread that is not running logs and
  does nothing. Planned: `CFNotificationCenter`,
  `NSDistributedNotificationCenter`, `NSNotificationQueue`.
- Tests: `tests/foundation` `threads.m` for the five builds
  (delivery order and filters, removal by name and in full, block
  observers and tokens, a freed observer, removal and addition during
  delivery, a subclass, separate centers, three refused arguments;
  thread start, identity, name, argument, dictionary, the two
  notifications, a second start refused, a subclass's main, detached
  blocks, `exit`, stack size, cancel, sleeping, the multithreaded
  notification posted once; locks tried and timed,
  recursive locks, 80,000 increments from four threads, a
  producer and consumer, timed waits, condition-lock steps in order;
  delayed performs and their cancellation (another target's kept),
  performs to the main thread
  and to a worker thread waiting and not, woken without waiting for a
  timeout, background performs, a nil thread refused), run 25 more times,
  and its two lock warnings. `test_frameworks`: the new names (two more
  checks).
- Mutants: 22, all caught: the name and object filters, delivery to a
  record removed during delivery, removal by name, a nil name accepted,
  a second start accepted, the multithreaded notification posted each
  time, the finished state, the current thread's object, stack rounding,
  NSLock without error checking, NSRecursiveLock not recursive, the
  condition lock's condition and any-condition taking, `exit` not
  finishing the thread, cancellation by identity or for every target,
  `waitUntilDone:` not waiting or deadlocking on its own thread, the
  perform wakeup, the thread argument, `lockBeforeDate:` not timing
  out. Three (the multithreaded notification, cancellation for every
  target, NSLock without error checking) survived the first run and are
  caught by checks added for them (the last by the warning check of
  `run.sh`). Delivering to a freed selector observer was not used as a
  mutant: messaging nil does nothing, so it cannot be told apart.
- Counts: Foundation 198 symbols (seven classes and two notification
  names more; 1,125 in all).

**F5d, operation queues (2026-12-21).**

- `objc/foperation.nc`: `NSOperation` (`start`, refused when not ready,
  executing or finished; `main`; `cancel`, which makes an operation
  ready and finishes it without running `main`; `isReady`,
  `isExecuting`, `isFinished`, `isCancelled`, `isConcurrent` and
  `isAsynchronous` (NO); `addDependency:` (not on itself, not once
  executing), `removeDependency:`, `dependencies`; `completionBlock`, run
  once after the operation finishes; `waitUntilFinished`;
  `queuePriority`, rounded to the five documented values; `name`;
  `qualityOfService`), `NSBlockOperation` (`blockOperationWithBlock:`,
  `addExecutionBlock:` (refused once started), `executionBlocks`; the
  blocks run in the order added on the operation's thread) and
  `NSOperationQueue` (`addOperation:`, refused for an operation already
  in a queue, executing or finished; `addOperations:waitUntilFinished:`,
  `addOperationWithBlock:`, `operations`, `operationCount`,
  `maxConcurrentOperationCount` (the default -1 runs up to 64 at once,
  the dispatch pool's size; below -1 refused), `suspended`,
  `cancelAllOperations`, `waitUntilAllOperationsAreFinished`, `name`,
  `qualityOfService`, `currentQueue`, `mainQueue`). A queue starts ready
  operations, highest priority first and then in the order added, on a
  global dispatch queue (the main queue's on the main dispatch queue, so
  on the main thread from its run loop); a finished operation makes every
  queue look again, so dependencies work across queues. A queue holding
  operations keeps itself alive until they finish. One lock and
  condition variable guard all operations and queues and are never held
  while an operation, a completion block or a release runs.
- `NSNotificationCenter`'s `addObserverForName:object:queue:usingBlock:`
  now takes a queue: the block runs as an operation on it and the post
  waits for it (at once when the queue is the current one, or the main
  queue on the main thread, where waiting could not end).
- Header: `Foundation/NSOperation.h`.
- Quasar's choices: asynchronous operations (`isAsynchronous` YES,
  finished later through key-value observing) wait for KVO (F6);
  operations are not observable through KVO until then;
  `addBarrierBlock:`, `progress` and `underlyingQueue` are planned; quality
  of service is recorded, not applied.
- Tests: `tests/foundation` `operations.m` for the five builds (an
  operation started by hand with its completion block, block operations
  and their blocks' order, dependencies and readiness, cancellation
  before start (also of one whose dependency never ran) and in a
  suspended queue, a queued operation behind one started by hand, dependency order in a queue,
  priority order in a serial queue, at most two at once under a limit of
  two, 100 operations on worker threads with `currentQueue`, a dependency
  across queues, the main queue on the main thread from the run loop,
  notifications through a queue, a released queue finishing its work,
  six refused calls, and exiting with work still queued), run 25 more
  times; `test_frameworks` checks the new class names.
- Mutants: 21, all caught: readiness ignoring dependencies or
  cancellation, `main` run for a cancelled operation, a second start,
  the completion block, a self-dependency, queues not looking again when
  an operation finishes, priority, the concurrency limit, suspension,
  the main queue's thread and limit, `currentQueue`, the running count,
  an operation enqueued twice, a queue not keeping itself alive,
  `cancelAllOperations`, both waits, the inline delivery of main-queue
  notifications on the main thread, a negative limit. Two (cancellation
  making an operation ready; a queued operation behind one started by
  hand) survived the first run and are caught by checks added for them.
- Counts: Foundation 204 symbols (three classes more; 1,131 in all).

**F5, closed (2026-12-21).** The plan's checks for F5 (§4): timers fire in
date order and in their modes (`runloop.m`; tolerance is recorded, not
used); a run loop with nothing in its mode finishes; notifications are
delivered on the posting thread; `dispatch_async` to the main queue is
drained by `NSRunLoop`; operation dependencies hold, also across queues;
groups, semaphores and `dispatch_once` from many threads
(`dispatch.m`, its stress mode 200 times); the program ends with work
still queued (`operations.m`). Negative: invalidated timers, observers
removed during delivery, `dispatch_sync` to the current queue (stopped
with libdispatch's message). Each concurrency program runs 25 more times
in `tests/foundation`. Differences from the plan: run loops wait on a
condition variable, not `eventfd`/`poll`, as no file-descriptor sources
exist yet; `CFNotificationCenter` is planned.

**F6a, key-value coding (2026-12-21).**

- `objc/fkvc.nc`: NSObject's `valueForKey:` in the search order Apple's
  Key-Value Coding Programming Guide documents: the methods `get<Key>`,
  `<key>`, `is<Key>`, `_<key>`; then `countOf<Key>` with
  `objectIn<Key>AtIndex:`; then, when `+accessInstanceVariablesDirectly`
  is YES (the default), the instance variables `_<key>`, `_is<Key>`,
  `<key>`, `is<Key>`; then `valueForUndefinedKey:`, which raises
  `NSUndefinedKeyException` with Apple's reason text. `setValue:forKey:`
  tries `set<Key>:` and `_set<Key>:`, then the same instance variables
  (an object is retained, the old one released), then
  `setValue:forUndefinedKey:`. Scalars and structures are boxed in
  NSNumber and NSValue and unboxed (through `NSInvocation` for accessors
  that do not take or return objects); nil for a scalar sends
  `setNilValueForKey:`, which raises `NSInvalidArgumentException`. Key
  paths (`valueForKeyPath:`, `setValue:forKeyPath:`; nil part-way gives
  nil), `dictionaryWithValuesForKeys:` (nil as NSNull),
  `setValuesForKeysWithDictionary:` (NSNull as nil). NSArray and NSSet:
  the collection of their elements' values (NSNull for nil),
  `setValue:forKey:` on each element, `@count`, and in key paths the
  operators `@count`, `@sum`, `@avg`, `@max`, `@min`, `@unionOfObjects`,
  `@distinctUnionOfObjects`, `@unionOfArrays`, `@distinctUnionOfArrays`,
  `@unionOfSets`; an unknown operator raises `NSUndefinedKeyException`.
  NSDictionary's `valueForKey:` is `objectForKey:` (an @-key goes to
  NSObject's without the @); NSMutableDictionary's `setValue:forKey:`
  sets, or removes for nil. `NSSortDescriptor` keys are now key paths
  answered by key-value coding for any object.
- `NSUndefinedKeyException` is exported (`fbase` gains it as its sixth
  exception name). Header `Foundation/NSKeyValueCoding.h`.
- Quasar's choices: `countOf<Key>`/`objectIn<Key>AtIndex:` give a
  snapshot array, not Apple's live proxy; `@sum` and `@avg` answer an
  NSNumber holding a double (Apple: NSDecimalNumber, not in Quasar yet),
  and `@avg` of an empty collection answers nil. Planned:
  `mutableArrayValueForKey:` and the other mutable proxies,
  `validateValue:forKey:error:`, NSOrderedSet's collection forms.
- Tests: `tests/foundation` `kvc.m` for the five builds (each step of the
  getter search order, the indexed form, the instance variable order and
  `accessInstanceVariablesDirectly` NO, int, double, BOOL, long, float,
  NSRange and a custom structure in and out, a setter preferred over the
  ivar, nil for scalars and objects, overridden undefined-key and
  nil-value methods, key paths through objects, dictionaries and arrays,
  each collection operator, sets, sort descriptors with key paths, six
  refused calls); `test_frameworks` checks the new name. `misc.m`'s
  sort by a key on plain NSObjects now raises `NSUndefinedKeyException`,
  as on macOS (it raised the unrecognized-selector exception before KVC).
- Mutants: 17, all caught: the getter order, the capitalized names, the
  indexed form, `accessInstanceVariablesDirectly` ignored, the ivar
  order, int boxing, nil for a scalar, an ivar not retaining what it is
  given, the rest of a key path dropped, NSNull for nil in collections,
  `@sum`, `@max` and `@min` swapped, distinct unions, NSDictionary's
  @-keys, NSMutableDictionary's removal, sort descriptors without key
  paths, NSNull not turned into nil. Two (the ivar retain, NSNull for nil)
  survived the first run and are caught by checks added for them.
- Counts: Foundation 205 symbols (1,132 in all).

**F6b, key-value observing (2026-12-21).**

- `objc/fkvo.nc`: `addObserver:forKeyPath:options:context:` (the
  observer is not retained), `removeObserver:forKeyPath:` and
  `...context:` (the most recent matching observance; none raises
  `NSRangeException` with Apple's reason text), `willChangeValueForKey:`
  and `didChangeValueForKey:` (nested changes kept per thread),
  `+automaticallyNotifiesObserversForKey:` (by default
  `+automaticallyNotifiesObserversOf<Key>` when the class has it, else
  YES), `+keyPathsForValuesAffectingValueForKey:` (by default
  `+keyPathsForValuesAffecting<Key>`, else an empty set), and NSObject's
  `observeValueForKeyPath:ofObject:change:context:`, which raises
  `NSInternalInconsistencyException`. Automatic notification switches
  the observed object to a class made at run time,
  `NSKVONotifying_<Class>`, whose `set<Key>:` wraps the original in
  will/did and whose `-class` answers the original class; setters taking
  an object, an integer of up to 8 bytes, a float or a double are
  wrapped, and so are the setters of the keys a dependent key depends on.
  Key-value coding's direct instance-variable writes notify too. The
  change dictionary: `NSKeyValueChangeKindKey` (setting), the old and new
  values as the options ask (NSNull for nil), and
  `NSKeyValueChangeNotificationIsPriorKey` for the prior notification;
  `NSKeyValueObservingOptionInitial` sends one at once. Key paths are
  observed through a helper that observes the rest of the path on the
  first key's current value and is moved when that value changes. An
  object freed with observances drops them, with a warning.
- The five change keys are exported. Header
  `Foundation/NSKeyValueObserving.h`.
- Quasar's choices: only setting changes; the insertion, removal and
  replacement kinds and `NSKeyValueChangeIndexesKey` wait for the mutable
  collection proxies (planned); setters of structures are not wrapped
  (manual notification works); toll-free bridged CF objects are observed
  with manual notification only; `observationInfo` is planned.
  `NSOperation` remains not observable for its state keys (asynchronous
  operations stay planned).
- Tests: `tests/foundation` `kvo.m` for the five builds (`-class`
  unchanged while the isa is `NSKVONotifying_Person`, setters and
  `setValue:forKey:`, int, double, float and BOOL setters, each option
  alone and together, initial and prior, a dependent key, manual
  notification with automatic notification off, a key path's end and
  middle changing, moving to the new value and to nil, two observers in
  order, a class where only a dependent key is observed, an ivar written
  by key-value coding, four refused calls, an observed object freed);
  `test_frameworks` checks two change keys.
- Mutants: 16, all caught: `-class` answering the run-time class, the
  old and new values regardless of options, prior and initial
  notifications, dependent keys, automatic notification ignoring
  `+automaticallyNotifiesObserversForKey:` and its per-key form, the key
  path helper not moved, double and float setters not wrapped, removal
  ignoring the context, removal of an unknown observer accepted, the
  ivar path of key-value coding not notifying, the dependent keys'
  setters not wrapped, the default `observeValueForKeyPath:...` not
  raising. Two (the ivar path, the dependent keys' setters) survived the
  first run and are caught by checks added for them.
- Counts: Foundation 210 symbols (1,137 in all).

**F6c, predicates (2026-12-21).**

- `objc/fpredicate.nc`: NSPredicate, NSComparisonPredicate,
  NSCompoundPredicate and NSExpression, from Apple's "Predicate Format
  String Syntax". A recursive-descent parser over the format's UTF-16
  units: OR below AND below NOT; comparisons with `=`/`==`, `!=`/`<>`,
  `<`, `<=`/`=<`, `>`, `>=`/`=>`, `BEGINSWITH`, `ENDSWITH`, `CONTAINS`,
  `LIKE`, `IN`, `BETWEEN` and the `[c]`, `[d]`, `[n]` options;
  `ANY`/`SOME`, `ALL`, `NONE` (written back as `NOT ANY`);
  `TRUEPREDICATE`, `FALSEPREDICATE`; parentheses around a predicate or
  an expression (a parenthesized predicate is tried first, then the
  parser backs up); keywords in any case; `#` before a reserved word
  used as a key. Expressions: key paths (with `@` operators), `SELF`,
  `$variables`, `nil`/`NULL`, `TRUE`/`YES`, `FALSE`/`NO`, decimal and
  `0x` numbers (a fraction or exponent makes a double), quoted strings
  with `\` escapes, `{...}` aggregates, `+ - * /`. Arguments `%@`, `%K`,
  `%d %i %u` with `l`/`ll`/`q`, `%f %lf %e %g`, from the variadic list
  (a new `fvarargs` entry), a `va_list` or an argument array. A
  malformed format raises `NSInvalidArgumentException` with "Unable to
  parse the format string".
- Evaluation as the module comment says: `isEqual:`, `compare:`,
  strings folded for `[c]`/`[d]` by `CFStringFold`, `LIKE` with `*`, `?`
  and `\`, `CONTAINS`/`IN` on collections or strings, inclusive
  `BETWEEN`; a substring operation on a non-string, `ANY`/`ALL` on a
  non-collection, `IN` something that is neither, and a variable with no
  binding raise `NSInvalidArgumentException`.
  `predicateWithSubstitutionVariables:` replaces the bound variables and
  keeps the rest. `predicateFormat` (and `description`) writes the
  predicate back in a form that parses to an equal predicate; equality
  of predicates compares those forms. `predicateWithValue:`,
  `predicateWithBlock:`, the compound and comparison constructors and
  accessors, NSExpression's constant, evaluated-object, variable, key
  path and aggregate expressions with `expressionValueWithObject:context:`.
- Filtering: `filteredArrayUsingPredicate:`, `-[NSMutableArray
  filterUsingPredicate:]`, `filteredSetUsingPredicate:`, `-[NSMutableSet
  filterUsingPredicate:]`, `filteredOrderedSetUsingPredicate:`.
- Exported classes NSPredicate, NSComparisonPredicate,
  NSCompoundPredicate, NSExpression. Headers `NSPredicate.h`,
  `NSComparisonPredicate.h`, `NSCompoundPredicate.h`, `NSExpression.h`.
- Quasar's choices: arithmetic on two integers stays integral except
  division; `[n]` is accepted and has no effect. Planned: `MATCHES`
  (with NSRegularExpression, F7; refused until then, by the parser and
  by the comparison constructor), `FUNCTION()` and the aggregate
  functions, `SUBQUERY`, indexing (`[FIRST]`, `[LAST]`, `[SIZE]`,
  `[n]`), `expressionWithFormat:`, custom-selector predicates, NSCoding.
- Tests: `tests/foundation` `predicate.m` for the five builds (every
  operator and option, nil handling, key paths and `@count`, numbers and
  arithmetic, precedence and parentheses, the modifiers including empty
  collections, each kind of argument including negative and unsigned
  integers, bindings and partial substitution, nine formats written back
  and reparsed, the classes built by hand, filtering five collection
  kinds, 22 malformed formats and ten other refusals); `test_frameworks`
  checks two of the new class symbols.
- Mutants: 22, 21 caught: precedence, the parenthesis backtracking,
  the `[c]` option, diacritic folding, `LIKE` accepting a prefix,
  `ENDSWITH`, `IN` a string reversed, `BETWEEN`'s upper bound, `ALL` of
  an empty collection, `NONE`, ordering with nil, nil equality, 32-bit
  integer arguments, double arguments, partial substitution, the
  end-of-format check, reserved words as keys, division, hexadecimal,
  escaping quotes when writing back, `filterUsingPredicate:`. Six of
  them survived the first run and are caught by checks added for them.
  Equivalent: `LIKE` trying a star's match at the end of the string
  (the rest of the pattern, with no star, cannot match nothing).
- Counts: Foundation 218 symbols (1,145 in all).

**F6d, undo (2026-12-22).**

- `objc/fundo.nc`: NSUndoManager as the module comment says. Actions
  (private `_QuasarUndoAction` objects: a selector with its object, an
  invocation with its arguments retained and its target cleared, or a
  copied block) go into groups (private `_QuasarUndoGroup`: items and an
  action name); the open groups are a stack, outermost first; a closed
  outermost group goes onto the undo stack, or onto the redo stack while
  undoing. `prepareWithInvocationTarget:` stores the target and returns
  the manager, whose `methodSignatureForSelector:` and
  `forwardInvocation:` then ask the target and record the invocation
  (with no target prepared they are NSObject's: an unknown message
  raises `NSInvalidArgumentException`). Grouping by event uses a
  `CFRunLoopObserver` (before waiting, exit) in the common modes of the
  run loop current when the first automatic group opens. `undo` with
  more than one group open, `redo` with a group open, `undo`/`redo`
  while undoing or redoing, an unmatched `endUndoGrouping` or
  `enableUndoRegistration`, and a registration with no group open and
  `groupsByEvent` off raise `NSInternalInconsistencyException`.
  `setActionName:` names the outermost open group (else the top of the
  undo stack); the group made while undoing starts with the undone
  group's name, and a name set during the undo replaces it.
  Notifications: checkpoint (opening and closing a group outside undo
  and redo, `canRedo`), will/did undo and redo, did open, will close and
  did close (for groups opened by `beginUndoGrouping` or a
  registration, not the groups undo and redo open for themselves).
- The eight notification names are exported. Header
  `Foundation/NSUndoManager.h`.
- Planned: `undoNestedGroup`, `runLoopModes`, discardable actions,
  localized menu titles.
- Tests: `tests/foundation` `undo.m` for the five builds (selector,
  invocation and block actions; undo, redo, undo again; groups undone
  last first; a new change clearing redo; nested groups; empty groups
  dropped; the redo name; levels of undo; disabling twice; removing one
  target's actions, also inside a nested group; grouping by run loop
  pass; the notification sequence; menu titles; seven refusals; targets
  not retained); `test_frameworks` checks the class and a notification
  name.
- Mutants: 16, all caught: actions performed in order instead of
  reversed, undo groups going onto the undo stack, redo not cleared,
  empty groups kept, nested undo accepted, the automatic group not
  closed by undo, levels off by one, registration while disabled,
  unmatched enable accepted, nested groups not stripped, the run loop
  observer, the redo name, an empty name in titles, invocations run
  without their target, `canUndo` ignoring the open group, the
  `canRedo` checkpoint. Two (nested stripping, the redo name) survived
  the first run and are caught by checks added for them. The mutant
  that kept undo groups on the undo stack loops until memory runs out
  (status 137).
- Counts: Foundation 228 symbols (1,155 in all).

**F6, closed (2026-12-22).** The plan's checks for F6 (§4): the
documented accessor search order, method by method (`kvc.m`); KVO of a
property changed by its setter, by `setValue:forKey:` and by a key path,
with `class` still returning the original class (`kvo.m`); predicate
parsing of the documented forms and refusal of malformed formats with
`NSInvalidArgumentException` (`predicate.m`, 22 malformed formats);
filtering arrays, sets and ordered sets; undo groups, redo and
`prepareWithInvocationTarget:` (`undo.m`). Differences from the plan:
KVO sends only setting changes (the collection mutation kinds wait for
mutable proxies); `MATCHES` waits for F7's regular expressions;
`NSUndoManager`'s nested undo and discardable actions are planned.

**F7a, regular expressions (2026-12-22).**

- `libraries/cf/regex.nc`: an engine for ICU's documented syntax (the
  module comment lists it), written from the ICU user guide's "Regular
  Expressions" page; no ICU code was read or used. The pattern is parsed
  into a tree and compiled to a program of instructions (character,
  any, class, split, jump, save, anchors, word boundary,
  back-reference, look-ahead, atomic, progress marks); counted
  repetition is unrolled (refused past 400,000 instructions). Matching
  backtracks over UTF-16 units with an explicit choice stack and a trail
  of register changes. A search that runs more than 100,000 + 64 × n
  steps restarts with a bitmap memo of (instruction, position) pairs that
  failed, which bounds it by the program's size times the text's;
  patterns with back-references cannot use the memo and have a budget of
  50 million steps, after which the search stops (as ICU's time limit
  does). Empty loop iterations are cut by the memo, or with
  back-references by progress marks.
- `objc/fregex.nc`: NSRegularExpression (creation with an NSError for a
  bad pattern: NSCocoaErrorDomain 2048 with `NSInvalidValue`; the
  matching, counting, enumerating, replacing and escaping methods; the
  matching options as the module comment says) and NSTextCheckingResult
  (regular expression results: ranges, named ranges, offsets, made by
  hand). NSString's and NSMutableString's search and replace methods take
  `NSRegularExpressionSearch`. NSPredicate's `MATCHES` (F6c's planned
  item) now matches the whole string; `[c]` is case-insensitive, `[d]`
  folds the string's diacritics.
- Exported classes NSRegularExpression and NSTextCheckingResult. Headers
  `NSRegularExpression.h`, `NSTextCheckingResult.h`;
  `NSRegularExpressionSearch` in `NSString.h`.
- Quasar's choices and differences: case-insensitive matching uses
  simple case folding (`ß` does not match `SS`); a `{` that does not
  start an interval is a literal; a quantifier after a quantifier (other
  than the lazy `?` and possessive `+`) is refused; `\p{...}` knows
  General_Category values and Any, ASCII, Alphabetic, White_Space, not
  scripts or other properties; no progress calls; HitEnd and RequiredEnd
  flags are not reported. Planned: look-behind, set operations in
  classes, scripts and binary properties, `\G`, `\X`, `\N{...}`.
- Tests: `tests/foundation` `regex.m` for the five builds (79
  patterns across the syntax with their matches and groups; 20 refused
  patterns with their errors; the result object; enumeration with
  completion and stop; anchored, anchoring and transparent bounds;
  templates with groups, names and escapes; NSString's search and
  replace; six pathological patterns on 2,000 characters, failing and
  matching at the far end, each within a 10-second limit, and a
  back-reference pattern over its budget reporting
  `NSMatchingInternalError`; six refusals); `predicate.m` gains
  `MATCHES` checks; `test_frameworks` checks the class symbols.
- Mutants: 26, all caught: the memo's check, lazy loops, alternation
  order, negated classes, case folding, word boundaries, `\Z`, multiline
  `^`, back-reference comparison, negative look-ahead, atomic groups,
  interval bounds, surrogate pairs, `NSMatchingAnchored`, completion,
  stop, unmatched groups, `rangeAtIndex:` bounds, stepping past an empty
  match over a surrogate pair, `NSRegularExpressionSearch` and its case
  option, the text after the last replacement, multi-digit template
  groups, transparent bounds, `MATCHES` requiring the whole string. Two
  (the memo's check, the text after the last replacement) survived the
  first run and are caught by checks added for them.
- Counts: Foundation 232 symbols (1,159 in all).

**F7b, formatters (2026-12-22).**

- `objc/fnumfmt.nc`: NSNumberFormatter and NSByteCountFormatter, written
  from Apple's class documentation and TR35's number patterns. Locale
  data is en_US_POSIX's from CLDR for every locale (FD-6): decimal
  "0.######", currency "¤ 0.00" (a no-break space) with USD, percent
  "0%", scientific "0.000000E+000", "INF" and "NaN". Values are held as
  decimal digits: doubles from their shortest round-trip digits (as ICU
  does), integers exactly, so the seven rounding modes work on the
  decimal value (2.675 half-even to two places is 2.68). Patterns read
  prefixes and suffixes, quotes, # and 0, primary and secondary grouping,
  %, ‰, ¤ and ¤¤, a ';' negative part, and exponents with TR35's
  engineering notation ("##0.##E+00" makes multiples of 3). Spell-out
  (English words) and ordinal ("21st", "111th") styles. Negative values
  that round to zero keep the minus ("-0", as ICU writes them). Reading
  takes the format's prefix and suffix, grouping (only when the format
  groups), the decimal separator (only with allowsFloats), an exponent in
  the scientific style, the zero and NaN and infinity symbols, minimum and
  maximum; it gives an integer NSNumber when the value is whole and fits
  in 64 bits, else a double. NSByteCountFormatter: the four count styles
  (1000 and 1024), allowed units, adaptive fraction digits (0 for bytes
  and KB, 1 for MB, 2 above), a count that rounds to 1,000 of a unit
  moving to the next one ("1 MB" for 999,999 bytes), "Zero KB", "1 byte",
  the actual byte count, zero padding.
- `objc/fdatefmt.nc`: NSDateFormatter over F2's Gregorian calendar and
  time zones: TR35 pattern letters G y Y u Q q M L w W d D F E e c a h H
  K k m s S A z Z O X x v V with quoting; English names; fractions of a
  second to the millisecond (ICU's precision); the date and time styles
  with CLDR en's patterns, joined by ", " or " 'at' "; reading with
  abutting numeric fields ("yyyyMMddHHmmss"), names in any case, "yy" in
  the hundred years from twoDigitStartDate (1950), offsets in the GMT and
  ISO forms and the zone's own abbreviations, missing fields from
  defaultDate or 2000-01-01, out-of-range fields refused unless lenient
  (which also takes runs of spaces), the whole string required.
- Quasar's choices (OW-1, not yet compared with macOS): the en_US_POSIX
  data above for every locale; ASCII spaces in the time styles (CLDR's
  newer en data puts U+202F before AM/PM); long zone names written as
  "GMT-08:00"; letters TR35 reserves but Quasar does not know written
  literally; non-adaptive byte counts written without fraction digits.
- Planned: NSDecimalNumber results, the plural and accounting currency
  styles (treated as the currency style), currency symbols beyond USD,
  EUR, GBP and JPY (others print their code), padding, CFNumberFormatter
  and CFDateFormatter, dateFormatFromTemplate:options:locale:, relative
  date formatting, getObjectValue:forString:range:error:, settable
  symbol arrays, non-Gregorian calendars, long zone names.
- Exported classes NSNumberFormatter, NSByteCountFormatter,
  NSDateFormatter. Headers `NSNumberFormatter.h`, `NSByteCountFormatter.h`,
  `NSDateFormatter.h`.
- Tests: `tests/foundation` `numfmt.m` (every style over twelve values,
  negative zero, fraction and significant digits, the seven rounding
  modes, ten patterns, symbols, currency codes, multipliers, integer
  digits, 36 strings read with lenient, integer-only, bounds and other
  styles, 64-bit limits, five refusals, byte counts in four styles and
  every option) and `datefmt.m` (all pattern letters, midnight and noon,
  zones in four places, ISO weeks, eras, literals and quotes, all 25
  style pairs, symbols, 41 strings read, lenient reading, default and
  two-digit dates, round trips, four refusals); `test_frameworks` checks
  the class symbols.
- Mutants: 48, all caught: 24 in fnumfmt (rounding, carries, grouping,
  fraction and significant digits, engineering notation, signs, ordinals,
  quotes, integer limits, parsing rules, byte counts) and 24 in fdatefmt
  (fields, zone forms, quotes, unknown letters, styles, abutting fields,
  whole-string reading, AM/PM, two-digit years, strict checks, offsets,
  abbreviations, default date, milliseconds, lenient spaces, name case,
  week dates, eras). Four (integer limits, negative zero, 12-hour and
  24-hour clocks) survived the first run and are caught by checks added
  for them.
- Counts: Foundation 238 symbols (1,165 in all).
- Fixed in passing: `runloop.m`'s main-queue order check queued its
  blocks from the global queue after staggered 1 ms sleeps, so a worker
  that started late put two blocks out of order under load (one failure
  in 25 repeated runs during the F7b full test). The blocks are now
  queued through a serial queue, so only the main queue's own order is
  tested.

**F7c, attributed strings (2026-12-22).**

- `objc/fattr.nc`: NSAttributedString and NSMutableAttributedString from
  Apple's class documentation, in Objective-C only (CFAttributedString is
  planned). The characters are an NSString (an NSMutableString in the
  mutable class, which `string` returns, so it follows edits); the
  attributes are runs of a length and an immutable dictionary, never
  empty and never two equal neighbours, so every effective range is the
  longest one. Reading by index and by attribute, with and without a
  limiting range; substrings; enumeration of runs or of one attribute's
  values, forwards and in reverse, with stop; setting, adding, merging
  and removing attributes over ranges that cross runs (the overlapping
  ranges of the plan); replacing characters (the new ones take the
  attributes of the first character replaced, or of the one before an
  empty range, or after it at the start, as Apple documents), inserting,
  appending, deleting, replacing with an attributed string (itself
  included); equality by characters and runs; copies; description in
  Apple's form (each run's characters, then its dictionary). Ranges
  outside the string raise NSRangeException, nil arguments
  NSInvalidArgumentException, and a refused change leaves the string as
  it was.
- Planned: `mutableString` (a live proxy), NSCoding, CFAttributedString,
  the AppKit and UIKit attribute keys, HTML and RTF.
- Exported classes NSAttributedString, NSMutableAttributedString. Header
  `NSAttributedString.h` (with the two enumeration options).
- Tests: `tests/foundation` `attr.m` (creation, eight mutations over
  overlapping ranges, reading with limits, substrings, both enumerations
  in both directions with stop, twelve edits including surrogate pairs
  and replacing with itself, equality and copies, description, twelve
  refusals); `test_frameworks` checks the class symbols.
- Mutants: 26: 25 caught, one in code that could not run (`normalize`
  removed empty runs, which no operation makes; the code was removed).
  Four (the limit's end, extending an attribute's range forwards, the
  first replaced character's attributes, equal runs with other values)
  survived the first run and are caught by checks added for them.
- Counts: Foundation 242 symbols (1,169 in all).

**F7d, tasks and pipes (2026-12-22).**

- `objc/ftask.nc`: NSTask and NSPipe as FD-10 recommends. The path runs
  on the host as given, with `posix_spawn` (Debian's tools at macOS's
  paths, with GNU options and output); a Mach-O file (thin or fat magic)
  runs through Quasar (`/proc/self/exe run PATH ARGS`). Arguments,
  environment (the task's alone, or this process's), working directory,
  standard input, output and error (an NSPipe, whose child end Quasar
  closes after launch as Apple's does, or an NSFileHandle; inherited when
  not set), the process id, exit status and reason (exit, or the macOS
  number of the signal that ended it), terminate, interrupt, suspend and
  resume, the termination handler (on the waiting thread) and
  NSTaskDidTerminateNotification (on the main queue), `waitUntilExit`
  running the current run loop, the two class methods. Launch failures:
  `-launch` raises NSInvalidArgumentException ("launch path not
  accessible", "working directory doesn't exist."); the error returns
  give NSCocoaErrorDomain 4 for a missing file and 257 for one that
  cannot be run (a directory included), with NSFilePath. Launching twice,
  the status of a running task, signals before launch and changing a
  launched task raise NSInvalidArgumentException.
- Pipes are made close-on-exec, so a child gets only the descriptors it
  is given.
- Planned: the quality of service (kept, not applied), process groups
  and sessions, launching on behalf of sandboxed applications.
- Exported classes NSTask and NSPipe, and NSTaskDidTerminateNotification.
  Header `NSTask.h`.
- Tests: `tests/foundation` `task.m` (`/bin/echo`, exit codes 3 and 255,
  a set and an inherited environment, `cat` through two pipes, separate
  and shared pipes for output and error, the null device, 300,000 bytes
  through a pipe, the working directory, terminate, interrupt, a child
  killing itself, suspend and resume, the termination handler and
  notification, both class methods, a Mach-O program (the test itself)
  run through Quasar with exit status 7, twelve refusals and launch
  errors); 15 repeated runs gave the same output. `test_frameworks`
  checks the symbols.
- Mutants: 20, all caught: closing the child's pipe ends, passing output
  and error, the inherited environment, exit codes, reasons, Mach-O
  detection, the working directory and its check, the missing-file
  error, launching twice, the status of a running task, the termination
  handler and notification, the signal terminate sends, argument and
  stream checks, NSFilePath, waiting. Two (closing the child's end of
  the input pipe, the inherited environment, which `sh` hid by setting a
  default PATH) survived the first run and are caught by checks added
  for them.
- Counts: Foundation 247 symbols (1,174 in all).

**F7, closed (2026-12-22).** The plan's checks for F7 (§4): TR35
patterns written and read for en_US_POSIX (`numfmt.m`, `datefmt.m`);
regular expressions on the documented syntax and on pathological
patterns within a time limit, `(a*)*b` among them (`regex.m`);
attributed strings with overlapping ranges (`attr.m`); tasks with
arguments, environment, pipes both ways, exit status, termination by
signal and a missing executable (`task.m`). Differences from the plan:
formatters write English for every locale (the plan's en_US_POSIX scope);
NSRegularExpression has no look-behind, as planned, nor set operations
in classes; the CF counterparts (CFNumberFormatter, CFDateFormatter,
CFAttributedString) are planned.

**F8, validation (2026-12-22).**
- SDK samples: three Objective-C samples in `sdk/samples/objc`, built
  by `tests/sdk/run.sh` at -O0 and -O2 with `-Wall -Wextra -Werror` and
  run against expected output (12 more SDK checks, 210 in all):
  - `journal.m` (F2–F4): NSCalendar, NSDateComponents, NSDateFormatter,
    NSISO8601DateFormatter, a directory made with NSURL and
    NSFileManager, the same entries as JSON, as a binary property list
    and as a keyed archive of an `NSSecureCoding` class, and NSError for
    a missing file;
  - `workshop.m` (F5, F6): collection operators, NSPredicate, an
    NSOperationQueue with a chain of dependencies, a dispatch group,
    KVO, a block observer of NSNotificationCenter, a repeating NSTimer
    in the run loop, NSUndoManager;
  - `toolbox.m` (F7): NSRegularExpression with groups and a template,
    NSNumberFormatter (currency, spell-out), NSByteCountFormatter,
    NSMutableAttributedString, NSTask running the host's `sort` through
    two NSPipes.

  F1's sample is `glossary.m` (F1e). SDK.md lists all eight Objective-C
  samples. The headers for F1–F7 were added with each milestone.
- Image test: `tests/image/notes.m` (Notes.app) also keeps a default
  with NSUserDefaults, runs a repeating NSTimer three times in the run
  loop, and writes and reads back a file in `Application Support` found
  through `URLsForDirectory:inDomains:`. `guest-checks.sh` checks the
  longer report, that the defaults file and the file are in FD-4's
  library (`~/.local/share/quasar/Library`), and, in the desktop
  session, that the file belongs to the user. One run of
  `build-in-chroot.sh` and `image-in-chroot.sh`: package tests 128,
  repository tests 29, refusal tests 7; the image 3330 MiB, 433
  packages, two builds identical (SOURCE_DATE_EPOCH=1797906347,
  SHA-256 750652ce...f572ce); boot 1 164 checks, boot 2 168, host side
  49, none failed. The screen dump of the launcher-started Notes shows
  the report.
- Validation (VALIDATION.md §5): the stability runs now include the 26
  Foundation programs of `tests/foundation`'s main loop (macOS 11
  builds) and the eight Objective-C samples (-O2). The first run found
  two things in the harness, not in Quasar: Foundation's diagnostics
  print object addresses, which move with address-space randomization
  (4 programs differed), and one run of `hello` printed Quasar's notice
  that it started the program again with randomization off (the
  kernel had placed something at a fixed address Quasar needs; the
  relaunch is tested in `tests/run`). Addresses are now masked, and the
  notice is removed and counted. Result: 49 programs × 25 runs, 0
  failed (0 relaunches in that run).
- The differential tests compare a Mach-O build with a native Linux
  build of the same C program; Foundation programs have no native Linux
  counterpart (no GNUstep, no Mac), so they are not in that section.
  Their cross-check is the five builds per program against one expected
  output in `tests/foundation`. VALIDATION.md and the report say so.
- COMPATIBILITY_REPORT.md §2b: every class and group of §2 with its
  status (20 rows working, 22 partial with what is missing, one row of
  missing CF types) and its tests; §2a, §3 and §6 updated (§2a's
  refused-at-load row named NSDate and NSURL, which now exist).
  API_COMPATIBILITY_MATRIX.md points to §2b and lists the samples.
- Full `make test`: test_frameworks 468, cli 92, objc 246, foundation
  437, sdk 210, the rest unchanged; none failed.
- Not done: no Foundation program was compared with macOS (no Mac);
  the robustness and memcheck sections were not run again (F8 adds no
  parser; F4's plist and JSON checks are unchanged).

**Foundation plan, closed (2026-12-22).** F1–F8 are done. The plan's
checks for F8 (§4): the SDK builds and runs the samples (`tests/sdk`);
the image test passes; the report lists every class of §2 as working,
partial (with what is missing) or missing, each with its test
(COMPATIBILITY_REPORT.md §2b). Quasar still runs no general macOS
application: AppKit's classes, a window system, libc++ and arm64 remain
(COMPATIBILITY_REPORT.md §6).
