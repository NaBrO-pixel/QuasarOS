# Running real macOS applications (R milestones)

Everything before this plan was tested with programs built for Quasar
(`quasar-cc`, `quasar-ncc`) and with nibs taken from real applications.
This plan is about running **unmodified, Apple-built application
binaries** that were downloaded from their projects, one documented step at
a time.

The rule in force: Quasar does not claim to run general macOS
applications. Each milestone below claims exactly what its tests show,
names the application, version and checksum, and says what still fails.

## 1. Where Quasar stood (survey, 2026-12-31)

These are the x86_64 binaries of the downloads Quasar already uses for
its nib material (APPKIT.md A9), plus one new download (§2, RD-1). The
imports of each binary were compared with Quasar's providers
(`quasar sdk symbols`) using `llvm-nm`. No binary was run.

| Binary | Entry and format | Libraries Quasar lacks | Missing imports from provided libraries |
|---|---|---|---|
| VLC 3.0.24 `VLC` | `LC_UNIXTHREAD` (minimum 10.7), refused by the loader | Cocoa (umbrella), libiconv, Breakpad, libvlc, libvlccore | 3 (libSystem) |
| VLC 3.0.24 `libvlccore.9.dylib` | thread-local variables | CoreServices, libiconv | 104 (libSystem) |
| VLC 3.0.24 `Sparkle.framework` 1.x | dylib | Security, CoreServices, WebKit, libxar, libbz2 | 52 |
| Sparkle 2.9.4 `Updater.app` (from Cyberduck 9.7.0) | universal, `LC_MAIN` | Cocoa (umbrella), ApplicationServices | 24 (and 3 XPC classes) |
| Sparkle 2.9.4 `Autoupdate` | universal, `LC_MAIN` | Security, libxar, libbz2, libcompression, libz | 49 |
| Cyberduck 9.7.0 `Cyberduck` | `LC_MAIN` | Quartz, and a Java runtime (`Runtime.jre`, `JavaNativeFoundation`) | 4 |
| Platypus 5.3 `platypus_clt` | `LC_MAIN` | CoreServices | 24 |
| Platypus 5.3 `ScriptExec` | `LC_MAIN` | Cocoa (umbrella), CoreServices, Security, WebKit | 30 |
| Platypus 5.3 `Platypus` | `LC_MAIN` | Accelerate, ApplicationServices, CoreServices, Security | 45 |

The same eight libobjc functions are missing in almost every binary.
They come from code the linker adds for old deployment targets. R1's
survey showed that three of them are weak imports (`class_addProperty`,
`objc_readClassPair`, `property_copyAttributeList`), which a load binds to 0.
The other five (`class_getIvarLayout`, `objc_copyClassNamesForImage`,
`objc_initializeClassPair`, `object_getIndexedIvars`,
`protocol_getMethodDescription`) have to be provided before any of these
binaries loads.

R1's survey also showed that modern binaries bind Foundation's common
classes through CoreFoundation's install name: `NSArray`, `NSDictionary`,
`NSURL`, `NSUserDefaults`, `NSTimer`, `NSData`, `NSDate`, `NSSet`,
`NSException`, `NSObject` and others (`_OBJC_CLASS_$_NSArray` with
CoreFoundation's library ordinal). Quasar serves those classes from
Foundation only, so every Objective-C target misses them (R2).

What follows from the table:

- No binary loads today. Every one either imports a library Quasar does
  not provide or misses symbols, and the loader stops at the first
  library it lacks and lists the missing symbols (LOADING.md).
- Cocoa is an umbrella framework. Several binaries link only against
  Cocoa and import AppKit and Foundation symbols through it.
- The smallest distance is Platypus's: two `LC_MAIN` x86_64 programs, one of them a
  command-line tool, with fewer than 40 missing symbols each.
- VLC needs `LC_UNIXTHREAD`, thread-local variables, libiconv and two
  large libraries of its own with their plug-ins. Cyberduck is a Java
  application, and running a Java runtime is out of scope. Sparkle's
  Updater shows its window only after an XPC exchange with its installer.

## 1b. Where Quasar stands after R5 (survey, 2026-12-31)

`quasar deps --survey` on the same material (the reports are
`tests/realapps/expected/*.txt`, checked by the realapps suite), with
what the suite runs:

| Binary | Survey | Runs under Quasar |
|---|---|---|
| Platypus 5.3 `platypus_clt` | 139 imports, nothing missing (three weak imports bound to 0) | yes, unmodified: version, help, profiles, building an application bundle from a script, its own error messages (R3) |
| Platypus 5.3 `ScriptExec` (the executable of every application `platypus_clt` builds) | 143 imports, nothing missing (three weak imports bound to 0) | yes, unmodified, tested with the offscreen backend: the "Text Window", "Progress Bar", "None" and "Droplet" interfaces, the end with the script, its own alert for a damaged bundle; "Web View" (RD-5) and "Status Menu" (RD-10) refused by name with status 5 (R4) |
| Platypus 5.3 `Platypus` | 2 images, 7 libraries not available (Accelerate among them), 122 symbols missing | no |
| Sparkle 2.9.4 `Updater.app` | 1 library not available, 22 symbols missing | no |
| Sparkle 2.9.4 `Autoupdate` | 4 libraries not available, 92 symbols missing | no |
| Sparkle 2.9.4 `Sparkle` (dylib) | 4 libraries not available, 65 symbols missing | no |
| Cyberduck 9.7.0 `Cyberduck` | 3 libraries not available (Sparkle, JavaNativeFoundation, Quartz), 5 symbols missing | no (a Java application: out of scope) |
| VLC 3.0.24 `VLC` | refused (`LC_UNIXTHREAD`, thread-local variables), 5 libraries not available, 227 symbols missing | no |

So two unmodified binaries built by Apple's toolchain run: one
command-line tool and one small AppKit application, from one project.
That is evidence for these two programs, not general macOS application
compatibility. Not tested with them: the GTK desktop backend (only the
offscreen one; the desktop backend is tested with SDK-built programs,
APPKIT.md A5), files dropped on a droplet, administrator privileges
(they fail with RD-9's warning), and Platypus's other options.

## 2. Decisions

### RD-1: the first target applications

| Option | For | Against |
|---|---|---|
| **Platypus 5.3** (BSD-3, sveinbjorn.org): `platypus_clt`, then the `ScriptExec` apps it builds, then `Platypus.app` | Three binaries of increasing size from one project; a command-line tool first; `ScriptExec` is a real AppKit app with windows and a nib (`MainMenu.nib`, shipped with its `.xib` source); everything it does can be checked from outside (files written, window contents) | Its web-view interface and administrator mode need WebKit and Security |
| Sparkle 2.9.4 `Updater.app` (MIT) | Small AppKit app; its source is public | Its window appears only after XPC messages from the installer; it needs `NSXPCConnection` with a peer first |
| VLC 3.0.24 | The best-known application in the material | `LC_UNIXTHREAD`, thread-local variables, libiconv, libvlccore and 341 plug-ins before any window |
| Cyberduck 9.7.0 | Its nibs are already the material | It is a Java application: a Java runtime would have to run under Quasar |

**Recommended and chosen: Platypus 5.3.** Its download comes from the
author's own server, which this build environment can reach. (GitHub
release downloads cannot be reached from here.) Its archive is checked
against the SHA-256 recorded in `tests/realapps/fetch.sh`. The others stay as later
targets (§4).

### RD-2: running downloaded binaries

Until now the fetch scripts only extracted nibs and ran nothing from the
archives. Running the applications is the point of this plan, so:

- Binaries come only from the projects' own servers, at a pinned version
  and SHA-256. Anything that does not match is removed.
- They are never committed or redistributed. Like the nibs, they are
  fetched into the build directory by the tests (APPKIT.md A9, AD-11).
- They run only under Quasar, inside the build chroot, as the test user.
  Nothing is installed on the host.
- Each licence is read before use and recorded (§5).

The alternative would be building the projects from source, but that needs
Xcode and macOS, which this project does not have. An application built by
Quasar's own SDK would also not be an Apple-built binary.

### RD-3: imports Quasar lacks

| Option | For | Against |
|---|---|---|
| Keep the current rule: any missing import stops the load and is listed | Honest; nothing runs with holes | It says what a program imports, not what it uses; a 30-symbol gap blocks every step |
| Bind missing imports to stubs that return 0 | Programs get further | Fakes behaviour; forbidden ("placeholders as completed functionality") |
| **A diagnostic mode, `QUASAR_MISSING=trap`**: each missing *function* import is bound to a trap that names the symbol and the image, prints it and exits with status 5; missing data and class imports still stop the load | Shows which missing functions a run actually reaches, in order, so the work goes where the application needs it; still refuses by name | Only a diagnostic, and it must never count as compatibility |

**Recommended and chosen: the diagnostic mode, off by default.** No test
that claims an application works may set it. Tests of the mode itself
check the trap message and the exit status.

### RD-4: umbrella frameworks

Apple documents Cocoa as an umbrella framework that includes AppKit,
Foundation and Core Data. A binary that links against Cocoa binds AppKit
and Foundation symbols with Cocoa's library ordinal.

**Chosen:** Quasar provides the Cocoa install name as a re-exporting
provider. Its symbols are found in AppKit, then Foundation, which already
re-exports CoreFoundation. Core Data is not provided, so a Core Data
symbol imported through Cocoa is reported missing by name.
ApplicationServices, which includes CoreGraphics, CoreText, ImageIO and
HIServices, is handled the same way when a target needs it (R4).

### RD-5: classes a target's nib needs but Quasar cannot provide

`ScriptExec`'s `MainMenu.nib` has a `WebView` (WebKit) in its web-view
window, and loading a nib fails on a class Quasar does not have
(AD-11). There are three options:

- Implement WebKit. This is out of scope.
- Skip unknown classes, which AD-11 forbids.
- **Provide `WebView` as an `NSView` subclass that decodes from a nib
  (frame, autoresizing, the keys the material uses) and refuses by name
  every message that would load or show web content.**

**Chosen: the third option** (R4). A program that uses a web view still
fails, with the method's name. One that only loads the nib works. The
class is not declared in the SDK, because programs built with the SDK
cannot use it.

### RD-9: Authorization Services without a Security Server

`ScriptExec` links Security for `STPrivilegedTask`, which runs the script
as root after asking for `system.privilege.admin`; only applications
built with "Run with root privileges" take that path. Quasar has no
Security Server and must not raise a program's privileges on its own.
The options:

- Leave Security unserved. Every Platypus application then fails to load,
  whether it asks for privileges or not.
- Grant rights (succeed without asking). That pretends to authorize and
  would leave `AuthorizationExecuteWithPrivileges`, which Apple deprecated
  and documents only as a deprecated symbol, as the next step; Quasar
  would have to run programs as root on the program's word.
- **Serve `AuthorizationCreate`, `AuthorizationCopyRights` and
  `AuthorizationFree`: references are made and freed, and asking for any
  right fails with a warning naming it.**

**Chosen: the third option** (R4b). The program takes its own failure
path: `STPrivilegedTask` returns the error, and `ScriptExec`'s source
(`ScriptExecController.m`) then shows its fatal alert "Failed to execute
script" with the error number (-1). R4d does not run that path. Apple names the result
codes without documenting their values, so success is 0 (`noErr`) and
every failure -1, as RD-8 chose for CoreServices.
`AuthorizationExecuteWithPrivileges` is not served: `dlsym` gives NULL
for it, which `STPrivilegedTask` expects on systems that removed it.

### RD-10: desktop services Quasar answers without the service

`ScriptExec` links classes whose real work is a macOS service Quasar
does not have: notifications in the desktop's notification centre
(`NSUserNotification`), Apple events (`NSAppleEventManager`, which it
uses to receive URLs), status items in the menu bar (`NSStatusBar`, the
"Status Menu" interface) and URL loading (`NSURLRequest`, for the web
view). Every application links all of them whichever interface it
uses. The options for each:

- Leave it unserved: no Platypus application loads.
- Pretend: report a notification as shown, a status item as placed.
  A program could not tell, and its user would never see either.
- **Serve what can be honest: keep what the program gives and say, on
  standard error, what Quasar did not show; refuse by name what cannot
  be honest at all.**

**Chosen: the third option** (R4c):

- `NSUserNotificationCenter` keeps delivered notifications, marks them
  presented and dated, tells the delegate, and writes "NSUserNotification:
  TITLE: TEXT (Quasar shows no desktop notifications yet)" to the log.
  Showing them on the desktop is planned. No sound is played; Apple does
  not document `NSUserNotificationDefaultSoundName`'s value, so it is
  its own name (RD-8).
- `NSAppleEventManager` keeps handlers, one per event class and ID (at
  most 32), and never calls them: Quasar receives no Apple events.
  `currentAppleEvent` is nil.
- `NSStatusBar`: `+systemStatusBar` stops the program with status 5 and
  a message. A status item that cannot be shown would leave a "Status
  Menu" application with no window and no way to be used.
- `NSURLRequest` keeps its URL; nothing loads it (the web view already
  stops at content, RD-5).
- The older pasteboard type names: `NSStringPboardType` has
  `NSPasteboardTypeString`'s value, which Apple names as its
  replacement; `NSURLPboardType` is "public.url"
  (`NSPasteboardTypeURL`'s value); `NSFilenamesPboardType` has no
  replacement with the same contents (filenames, not file URLs), so its
  value is its own name and no pasteboard holds it yet. Translating file
  URLs to filenames is planned.
- `NSFontManager`: the shared font manager and `convertFont:toSize:`
  only; the font panel and the Font menu's actions are planned with a
  font panel.
- `-[NSFileHandle readInBackgroundAndNotify]` is not a desktop service
  but is how `ScriptExec` reads its script's output: the current run
  loop watches the descriptor and posts one notification per call, the
  data under `NSFileHandleNotificationDataItem`, empty at end of file.
  On a read error the data is empty and `@"NSFileHandleError"` holds the
  errno, as Apple documents. A second call while a read is pending
  changes nothing, and nil or no modes raise `NSInvalidArgumentException`
  (Quasar's choices: Apple does not say).

### RD-6: Foundation's classes bound through CoreFoundation

Apple's SDKs have moved classes between CoreFoundation and Foundation
over time. A binary records the library its SDK named, and the material
binds `_OBJC_CLASS_$_NSArray` and 18 other classes with CoreFoundation's
ordinal. Apple does not document which library exports which class
symbol.

| Option | For | Against |
|---|---|---|
| **CoreFoundation's provider also serves the class symbols (`_OBJC_CLASS_$_`, `_OBJC_METACLASS_$_`) of Foundation's classes** | Quasar has one implementation of each class whichever install name finds it; no list to maintain | A binary could find through CoreFoundation a class that Apple's CoreFoundation does not export (harmless: the class is the same object) |
| A fixed list of the classes the material binds through CoreFoundation | Exactly what was observed | The list grows with every new binary; an unlisted class fails the load though Quasar has it |

**Chosen: the first option.** Only class and metaclass symbols are served
this way. Functions and constants keep their own library.

### RD-7: undocumented imports on paths the targets never take

Six of the eight surveyed binaries link the same static start-up shim.
It imports `hash_create` and `hash_search`, which have no public
documentation (Apple's `hash(3)` describes the `dbopen` hash method,
not these). It also imports `__DefaultRuneLocale`, whose layout Apple
does not document. The shim uses them only to translate Swift class names
(`_TtC`…), and the Objective-C targets have none of those. There are
three options:

| Option | For | Against |
|---|---|---|
| Leave them missing | Nothing pretends to exist | Every one of these binaries fails to load over code it never runs |
| Implement them from another libc's sources or headers | The names would work | Forbidden by the project's rules (no other implementations); the behaviour would still be a guess |
| **Bind them to Quasar's own refusals: a function prints its name and exits with status 5 when called; a data symbol is bound to pages that cannot be read or written, and the crash report names it and exits with status 5** | The binaries load; using the symbol stops the program with the symbol's name, never with a wrong result | A program whose real path uses them fails at run time instead of at load |

**Chosen: the third option** (`loader/refused.nc`). `quasar deps` shows
these symbols as "refused when used". The list is kept to symbols with no
public documentation that the material shows on unused paths. Any program
reaching one is incompatible, and says so. Unlike the trap mode of RD-3,
these refusals are part of normal runs: a program counts as compatible
when its tests pass without reaching them.

### RD-8: what Apple documents no value for, on the path a target takes

`platypus_clt` meets three things on its ordinary path that Apple
documents without giving the values a replacement needs:

- **`NSAppleScript`.** Every build ends with `notifyFinderFileChangedAtPath:`,
  which runs an AppleScript telling the Finder to update. Quasar has no
  AppleScript.
- **`kCFCoreFoundationVersionNumber`.** The start-up shim compares it with
  1212.0 and below that patches collection subscripting into the
  runtime. Apple documents the variable and the release constants to
  compare it with, not their values.
- **Launch Services' error codes.** `LSRegisterURL` returns an `OSStatus`;
  Apple names `kLSNotAnApplicationErr` and the others without their
  values.

| Option | For | Against |
|---|---|---|
| Refuse each by name when used (as RD-5 and AD-11 do for classes) | Nothing pretends to work | `platypus_clt` could never finish a build: the AppleScript runs on every one, its result unused |
| Invent Apple-like values (a version number for "the current macOS", error numbers) | Programs see something plausible | The values would be guesses presented as Apple's |
| **Use each API's documented failure path, and where a value is needed choose it, say so in the code, the headers and here, and warn when a script is not run** | The program sees a documented outcome (a failed script with an error dictionary; a failed registration) and carries on; nothing is presented as Apple's | A program that depends on a script's effect loses it, though it is warned |

**Chosen: the third option.**

- `NSAppleScript`'s `-compileAndReturnError:` answers NO and
  `-executeAndReturnError:` nil. Both give an error dictionary with
  `NSAppleScriptErrorNumber` -1750, the AppleScript Language Guide's
  "A scripting component error has occurred", and a message saying
  AppleScript is not available. Each failure also logs a warning naming
  NSAppleScript and this decision.
- `kCFCoreFoundationVersionNumber` is 1212.0: the lowest value at which
  the material treats the system as having what Quasar provides. A
  program that tests for a later release sees an older system and takes
  its compatibility path, which uses public API.
- Every Launch Services failure is -1 (FRAMEWORKS.md §5b).
- The string values of constants Apple does not give
  (`NSAssertionHandlerKey`, the NSURL resource keys, the AppleScript error
  keys) are each constant's own name.

## 3. Milestones

Every milestone ends as the earlier ones did. That means tests including
negative ones, mutants of the new code, documents, a commit and a verified
push.

| Milestone | Content | Done when |
|---|---|---|
| **R1** survey | `tests/realapps/fetch.sh` (Platypus 5.3; the Sparkle 2.9.4 and VLC 3.0.24 binaries from the archives A9 already uses). `quasar deps --survey` reports the whole dependency closure of an executable or a dylib (the x86_64 slice) without mapping or running anything. For each image it gives the entry kind and refused content (`LC_UNIXTHREAD`, thread-local variables), and lists the missing libraries and symbols per library instead of stopping at the first. The expected reports are committed. | the reports match; negative tests for a missing file, a non-Mach-O file and an arm64-only file |
| **R2** loader | Cocoa as an umbrella provider (RD-4). Foundation's classes found through CoreFoundation's install name (§1, RD-6). The diagnostic `QUASAR_MISSING=trap` (RD-3). `quasar list` accepts universal executables with an x86_64 slice. The five libobjc functions of §1 that are not weak imports, and the three that are. | unit and CLI tests with SDK-built programs linked against Cocoa and binding classes through CoreFoundation; trap message and status; runtime tests of the eight functions; the R1 reports updated with each change explained |
| **R3** `platypus_clt` | The CoreServices subset it imports (Launch Services registration and lookup over Quasar's application registry; the UTType constants). `getopt_long` and its globals; `mkstemp`, `asprintf`; `_dyld_register_func_for_add_image`, which a static start-up shim calls; the undocumented imports of RD-7; the Foundation and CoreFoundation symbols it lacks; `NSAppleScript` through its documented error path (RD-8). | the unmodified tool prints its version and help, and builds an application bundle from a script; the bundle's files and `AppSettings.plist` are checked; negative tests for bad options and an AppleScript script |
| **R4** `ScriptExec` | The application R3 builds runs with the "None", "Progress Bar" and "Text Window" interfaces. That needs `MainMenu.nib` loaded (RD-5 `WebView`), `NSFontManager`, the pasteboard type constants, and `NSStatusBar` or a refusal by name. The script's output appears in the window. | offscreen-backend tests: window title, the text view's contents, progress, exit when the script ends; the web-view and status-menu interfaces refused by name |
| **R5** record | The survey run again. README, COMPATIBILITY_REPORT and this document updated with exactly what runs. | the reports and documents match the tests |

R1–R5 are done (§5). What runs is §1b's table, and nothing more.

### Later targets (planned, not scheduled)

- `Platypus.app` itself (Accelerate, more of ApplicationServices and CoreServices).
- Sparkle 2.9.4 `Updater.app`: `NSXPCConnection` between Quasar processes.
- VLC 3.0.24: `LC_UNIXTHREAD` start-up, thread-local variables (RUNTIME.md §12), libiconv, then libvlccore and its plug-ins.
- arm64-only applications: not possible on x86_64 hosts without binary translation (COMPATIBILITY_REPORT §6).
- Java, Swift and Catalyst applications: out of scope.

The AppKit plan's A14 (APPKIT.md) stays planned. Its parts are taken up
when a target here needs them.

## 4. Material

| Material | Licence | Source | SHA-256 |
|---|---|---|---|
| Platypus 5.3 (`platypus5.3.zip`) | BSD-3-Clause (`Platypus.app/Contents/Resources/License.html`) | https://sveinbjorn.org/files/software/platypus/platypus5.3.zip | `efc66e943e6327896d0c1b82b0c1798c9ea17cffa03581e4949541c30d9833b0` |
| Sparkle 2.9.4, inside Cyberduck 9.7.0 | MIT (Sparkle); Cyberduck GPL-3.0 (`tests/appkit/nibs/SOURCES.md`) | the Cyberduck archive of APPKIT.md A9 | as recorded in `tests/appkit/nibs/fetch.sh` |
| VLC 3.0.24 intel64 | GPL-2.0-or-later (`tests/appkit/nibs/SOURCES.md`) | the VLC archive of APPKIT.md A9 | as recorded in `tests/appkit/nibs/fetch.sh` |

## 5. Records

### R1 (2026-12-31): the survey

- `quasar deps --survey PATH` (`cli/deps.nc`, `loader/image.nc`'s survey
  mode, RUNTIME.md §9). A survey maps nothing and accepts a dylib as the
  first image. Refused content is recorded as bits on the image.
  Dependencies Quasar cannot serve are recorded in three new slots: not
  provided, not found, cannot be loaded. Imports that are provided in a
  form the loader refuses are marked unsupported. `run` and `deps` behave
  as before.
- `tests/realapps/fetch.sh` fetches Platypus 5.3 and reuses the
  Cyberduck and VLC archives. It checks the archives and the eleven VLC,
  three Sparkle, three Platypus and one Cyberduck binaries it extracts
  against `fetched/*.sha256`.
- `tests/realapps/run.sh` (`make realapps-test REAL_MATERIAL=DIR`, part of
  `make test`, skipped without material) compares eight surveys with
  `expected/`:

  | Binary | Images | Refusals | Libraries not available | Symbols missing |
  |---|---|---|---|---|
  | Platypus 5.3 `platypus_clt` | 1 | 0 | 2 (Cocoa, CoreServices) | 38 |
  | Platypus 5.3 `ScriptExec` | 1 | 0 | 4 (Cocoa, Security, WebKit, CoreServices) | 39 |
  | Platypus 5.3 `Platypus` | 2 | 0 | 13 | 204 |
  | Sparkle 2.9.4 `Updater` | 1 | 0 | 3 | 35 |
  | Sparkle 2.9.4 `Autoupdate` | 1 | 0 | 6 | 111 |
  | Sparkle 2.9.4 `Sparkle` | 1 | 0 | 6 | 86 |
  | Cyberduck 9.7.0 `Cyberduck` | 1 | 0 | 3 | 13 |
  | VLC 3.0.24 `VLC` | 5 | 2 (`LC_UNIXTHREAD`; thread-local variables in libvlccore) | 9 | 259 |

  These counts include the imports bound through libraries Quasar does
  not provide, so they are higher than §1's, which counted only
  provided libraries.
- Fixture tests (`tests/run/run.sh`, 15 new): a program and its library,
  a dylib given directly, a missing symbol (both fixup encodings),
  thread-local variables, libc++ not provided, a missing library, an
  arm64-only library, a missing weak library, an arm64-only program,
  damaged chained fixups, a thread-local variable imported from a library
  (`UNSUPPORTED`), and a program whose only problem is a refused section
  (Swift metadata). `tests/cli/run.sh` has four new cases for
  arguments and non-Mach-O input. Two of its older checks had stale
  symbol counts (Foundation 273, total 1748). They were corrected to 280
  and 1815, the counts since the F and A milestones.
- Mutants: 15 of the survey code (`loader/image.nc`, `cli/deps.nc`,
  `cli/main.nc`), run against the fixture and material tests. 13 were
  caught at first. The 2 that survived (the unsupported-import path, and
  refusals counted in the result) led to the last two fixtures, which
  catch them.
- Findings that change the plan: three of the eight libobjc functions are
  weak imports, and the common Foundation classes are bound through
  CoreFoundation (§1, RD-6). Both go into R2.

### R2 (2026-12-31): the loader

- **Cocoa** (RD-4, `libraries/frameworks.nc`). Cocoa's install name is
  served: it defines nothing, and a symbol bound through it is looked up in
  AppKit, then Foundation (which re-exports CoreFoundation). Core Data is
  not provided. The SDK has `Cocoa.framework` (a stub that re-exports
  AppKit and Foundation) and `<Cocoa/Cocoa.h>`. ld64.lld links a
  re-exported library's public children directly, so an SDK program linked
  with `-framework Cocoa` also names AppKit and Foundation; binaries built
  by Apple's linker bind through Cocoa itself, which `tests/objc/runtime.sh`
  checks with a stand-in Cocoa dylib.
- **Foundation's classes through CoreFoundation** (RD-6). A class or
  metaclass symbol bound through CoreFoundation's install name is also
  looked up among Foundation's classes. Functions and data are not, and
  AppKit's classes are not.
- **`QUASAR_MISSING=trap`** (RD-3, `loader/traps.nc`, LOADING.md). Missing
  functions bound lazily become traps that name the symbol and the image
  when called, then exit with status 5. The load prints how many traps it
  made and says that the run does not count as compatible. Any other value
  of the variable is a usage error.
- **libobjc** (OBJC_RUNTIME.md, after O7): `protocol_getMethodDescription`,
  `objc_copyClassNamesForImage`, `class_getIvarLayout` and
  `object_getIndexedIvars` are provided. `objc_initializeClassPair`
  (no public documentation) is exported, so that binaries importing it
  load, and calling it exits with status 5 and says why. The three weak
  imports are not provided: two need property introspection, which the
  runtime does not have, and `objc_readClassPair` has no public
  documentation. libobjc has 117 symbols; the SDK has 1820 in all.
- **Universal executables** (APPLICATIONS.md). `quasar list` and `open`
  describe a universal executable by its x86_64 slice, including whether
  it loads AppKit. One without an x86_64 slice is listed as `universal
  binary without x86_64 code (not supported)`.
- **The surveys again** (`tests/realapps/expected/`):

  | Binary | Libraries not available | Symbols missing |
  |---|---|---|
  | Platypus 5.3 `platypus_clt` | 2 → 1 (CoreServices) | 38 → 23 |
  | Platypus 5.3 `ScriptExec` | 4 → 3 (Security, WebKit, CoreServices) | 39 → 28 |
  | Platypus 5.3 `Platypus` | 13 → 12 | 204 → 169 |
  | Sparkle 2.9.4 `Updater` | 3 → 2 | 35 → 24 |
  | Sparkle 2.9.4 `Autoupdate` | 6 | 111 → 97 |
  | Sparkle 2.9.4 `Sparkle` | 6 | 86 → 73 |
  | Cyberduck 9.7.0 `Cyberduck` | 3 | 13 → 6 |
  | VLC 3.0.24 `VLC` | 9 → 7 | 259 → 247 |

  Every change comes from this milestone: Cocoa now counts as
  provided (it was a library not available, and its imports were
  missing), classes bound through CoreFoundation are found, and the four
  libobjc functions are provided. No binary runs yet. `platypus_clt` now
  lacks only the CoreServices framework, eleven libSystem functions and
  data symbols, Foundation's `NSAppleScript` and `NSAssertionHandler`,
  four CoreFoundation constants, `NSUpdateDynamicServices` and the three
  weak libobjc functions: R3.
- **Tests.** `tests/objc/programs/r2.m` covers the four functions in both
  fixup encodings, the nil and unknown cases, and an instance whose size
  is not pointer-aligned. `tests/objc/runtime.sh` (7 new) also checks
  Foundation's classes through CoreFoundation, the Cocoa umbrella
  (`deps` and running), a symbol no Cocoa framework has (status 5), and
  `objc_initializeClassPair` (status 5). `tests/run/run.sh` has 6 trap
  cases: an uncalled trap, a called one, the variable unset, chained
  fixups (no traps), a bad value and an empty value. `tests/apps/run.sh`
  covers a universal command-line app (opened), a universal AppKit app
  (listed graphical) and one with only an arm64 slice (refused).
  `tests/sdk/run.sh` (5 new) covers a sample linked with `-framework
  Cocoa` and `<Cocoa/Cocoa.h>`. `tests/unit/test_frameworks.nc` (9 new) covers
  Cocoa's lookup, Core Data's absence and RD-6; an older check that
  CoreFoundation has no NSString class now checks the RD-6 rule instead.
  `tests/cli/run.sh` checks the SDK's new counts and Cocoa's row.
- **Mutants:** 16 of the R2 code. 14 were caught at first. Of the other
  two, one (the universal slice not used for the AppKit check) led to the
  universal AppKit bundle above, which catches it. The other (the nil
  protocol check in `protocol_getMethodDescription`) is equivalent: the
  search it guards returns the same empty description for nil.

### R3a (2026-12-31): libSystem for `platypus_clt`

The first part of R3: everything `platypus_clt` imports from libSystem.

- **Bound to glibc** (LOADING.md): `asprintf`, `vasprintf`, `mkstemp`,
  `mkdtemp`, `getopt_long` and the variables `optarg`, `optind`, `opterr`
  and `optopt`. The differences Apple's `getopt_long(3)` lists against
  glibc are recorded as known differences. `getopt` stays unbound, since
  Darwin's does not permute the arguments.
- **`_dyld_register_func_for_add_image`** (`loader/dyld.nc`). Six of the
  eight surveyed binaries link a static start-up shim. When
  `objc_readClassPair` is absent (a weak import Quasar does not provide)
  the shim registers an image function at start-up, then reads each image's
  symbol tables and repoints eleven of its runtime imports at wrappers that
  translate Swift class names. Quasar calls the function for every guest
  image, dependencies first, with its Mach header and slide. Quasar loads
  no image after start-up.
- **RD-7 refusals** (`loader/refused.nc`): `hash_create`, `hash_search`
  and `__DefaultRuneLocale`, which the same shim uses only for Swift
  names.
- **Surveys:** `platypus_clt` 23 → 14 missing symbols, `ScriptExec`
  28 → 23, `Platypus` 169 → 156, `Autoupdate` 97 → 95, `Sparkle` 73 → 72,
  VLC 247 → 230. All of these changes come from the symbols above.
- **Tests** (`tests/run/run.sh`, 13 new, each binding encoding where it
  matters): `getopt_long` with short and long options, `=` and separate
  arguments, an optional argument, a flag option, an unknown option,
  permutation around a non-option and `--`; `asprintf` and `vasprintf`;
  `mkstemp` and `mkdtemp`, including a template without `X`s; the image
  function called for the program, then for a guest library before the
  program, with the library's slide; `hash_create` and
  `__DefaultRuneLocale` refused with status 5; and `quasar deps` naming
  the providers. The SDK has 1833 symbols (libSystem 333).
- **Mutants:** 16 of the new code, 14 caught at first. One (the slide
  passed as 0) survived because the program loads at its preferred
  address, where the slide really is 0. The library's slide is now
  checked, which catches it. The other (registered functions not
  recorded) showed that the record was dead code, since no image is added
  after start-up, and it was removed.

### R3 (2026-12-31): `platypus_clt` runs unmodified

**Claim, and only this:** the unmodified `platypus_clt` of Platypus 5.3
(the material of §4, checksum in `tests/realapps/fetched/platypus-5.3.sha256`)
runs under Quasar. It prints its version and help, writes profiles, and
builds an application bundle from a script. Its own error messages appear
for wrong input. Nothing here claims that the application it builds runs:
that is R4.

What it took, after R3a:

- **The start-up shim's class** (`objc/images.nc`). The shim's
  `__ARCLite__` class is listed only in `__objc_nlclslist`, not in
  `__objc_classlist`. The runtime realized classes only from the class
  list, so queueing its `+load` failed. A class listed only as non-lazy is
  now validated, realized and registered with the others (OBJC_RUNTIME.md
  §2).
- **CoreServices** (`libraries/coreservices.nc`, FRAMEWORKS.md §5b): the
  seventh served framework, with `LSRegisterURL`,
  `LSCopyApplicationURLsForURL` and five type identifiers.
- **CoreFoundation**: `kCFCoreFoundationVersionNumber` (RD-8) and the five
  NSURL resource keys the tool imports through CoreFoundation's install
  name (`libraries/cf/urlkeys.nc`).
- **Foundation** (FRAMEWORKS.md §5a): `NSAssertionHandler` (with the SDK's
  assertion macros), `NSAppleScript` through its documented error path
  (RD-8), `-[NSURL getResourceValue:forKey:error:]`,
  `-[NSString initWithFormat:arguments:]`, and subclasses of
  `NSMutableDictionary`: the tool's `PlatypusAppSpec` is one, over a
  dictionary it keeps, as Apple's subclassing notes describe.
- **AppKit**: `-[NSWorkspace fullPathForApplication:]` (the tool looks for
  Xcode's `ibtool`; nil, so it skips the nib optimization),
  `noteFileSystemChanged:` and `NSUpdateDynamicServices`, which do
  nothing.
- **SDK**: the declarations of all of these, `<CoreServices/CoreServices.h>`
  and `<Foundation/NSAppleScript.h>`; 1855 symbols (CoreFoundation 448,
  Foundation 288, AppKit 306, CoreServices 7).

What the tests show (`tests/realapps/run.sh`, R3 part: 56 checks besides the
eight surveys):

- `--version` prints "platypus version 5.3"; `-h` prints the help; an
  unknown option gets getopt's message (glibc's wording, LOADING.md) and
  the help; no arguments gives "Error: Missing argument" with status 1.
- `-O` writes the same profile (an XML property list) to standard output
  and to a file, warning that it appends `.platypus`.
- From a profile pointed at `Platypus.app`'s support files, the tool
  builds `Hello.app` and reports every step. `MacOS/Hello` is
  byte-identical to the material's `ScriptExec`: the tool decompressed
  `ScriptExec.gz` by running `gunzip` with `NSTask`. The script, the icon
  and `MainMenu.nib` are copied. `AppSettings.plist` and `Info.plist` are
  binary property lists with the expected settings. The AppleScript step
  fails with RD-8's warning, and the tool goes on to register the bundle
  with Launch Services.
- The tool's own errors: a missing script, a missing profile, an existing
  destination without `-y`, the default support files absent
  (`/usr/local/share/platypus`). None of them leaves a bundle behind.
  `-y` after `-P` overwrites (the options apply in order, so a profile
  read later would reset it).
- The surveys: `platypus_clt` has nothing missing except three weak
  imports bound to 0 (status 0). `ScriptExec` 23 → 20 missing symbols,
  `Platypus` 156 → 139, `Updater` 24 → 23, `Autoupdate` 95 → 93,
  `Sparkle` 72 → 71, VLC 230 → 228 (`Cyberduck` stays at 6), and
  CoreServices is now served where they link it.

Tests of the API itself: `tests/foundation/programs/realapi.m` (five
builds; a dictionary subclass with every inherited method, a subclass
without primitives, the assertion handler on two threads and its log
lines, AppleScript's error dictionaries, resource values of a file, a
directory, a missing item and an `http` URL, the version number),
`tests/sdk/programs/coreservices.c` (registration failures and successes,
lookups by extension without case, by `*` and by scheme, NULL when nothing
matches) and `tests/sdk/programs/workspace.m` (the search path's order, a
name with `.app`, a path, an empty name and nil). Unit tests check the
counts and that each new symbol is data or a function.

- **Mutants:** 18 of the new code, each run against `realapi.m`, the
  CoreServices and NSWorkspace programs (output and log lines) and the
  realapps suite. 16 were caught at first. One more (a non-string
  AppleScript source accepted) is caught since `realapi.m` passes one. The
  last (the separate fast-enumeration path for a subclass's snapshot) has
  no effect a test can see. Without it the mutation word points into the
  snapshot, which lives until the pool drains, so it is kept for safety,
  not for a visible result.
- **The mutant harness itself:** the first run reported each mutant with
  the previous mutant's binary. The binary was not rebuilt reliably
  between mutants, so mutant 10 looked as if it survived. The harness now
  deletes the binary before each build, and every result above comes from
  that second run. R3a's mutants were run with the old harness; run
  again with the fixed one, the 15 that still apply were caught (the
  16th mutated the record removed as dead code).

### R4 plan (2026-12-31): what `ScriptExec` needs

The application R3 builds (`Hello.app`, whose executable is the
material's `ScriptExec`) stops at load: it links Security and WebKit,
which Quasar does not serve. Its source (BSD, `Platypus-5.3/ScriptExec`
and `Shared/STPrivilegedTask.m`) shows where each missing import is used.
R4 is split so that each part ends with tests:

| Part | Content | Used by |
|---|---|---|
| **R4a** libSystem | `fileno`, `__snprintf_chk` bound to glibc; `dlsym` as Quasar's own: `RTLD_DEFAULT` and the special handles look a name up among what Quasar serves to the guest (never the host's symbols), NULL when absent | `STPrivilegedTask` (only for administrator privileges) |
| **R4b** Security and WebKit served | Security (RD-9): `AuthorizationCreate` (a reference), `AuthorizationCopyRights` (fails for any right: no Security Server; a warning), `AuthorizationFree`; success is 0 and every failure -1. WebKit (RD-5): `WebView` decodes from nibs (`ScriptExec`'s `MainMenu.nib` always holds one, an `STDragWebView`, with a `WebPreferences`) and keeps what is set on it; loading or showing content stops the program with the message's name | the "Web View" interface and administrator privileges only |
| **R4c** Foundation and AppKit | `-[NSFileHandle readInBackgroundAndNotify]` with `NSFileHandleReadCompletionNotification` and `NSFileHandleNotificationDataItem` (the script's output reaches the window this way); `NSAppleEventManager` (handlers stored, never called: Quasar has no Apple events); `NSUserNotification` and its centre (delivery logs the notification: no desktop notifications yet, planned); `NSURLRequest` (for the web view, construction only); the pasteboard type constants (`NSStringPboardType` and the others, whose documented replacements give their values where Apple names one); `NSFontManager` (`sharedFontManager`, `convertFont:toSize:`); `NSStatusBar` refused by name when used (the "Status Menu" interface) | every interface |
| **R4d** the run | `Hello.app` started offscreen with the "None", "Progress Bar" and "Text Window" interfaces: the window and its title, the script's output in the text view, the progress bar, the application ending with the script when `RemainRunning` is off; the web view and status menu refused by name; tests, mutants, record | — |

The SDK header `NSApplication.h` still said `NSMainNibFile` is refused;
A9d made it load. The comment was corrected in R4d.

### R4a record (2026-12-31): `dlsym`, `fileno`, `__snprintf_chk`

- `dlsym` is Quasar's (`loader/dlfcn.nc`). With `RTLD_DEFAULT` it runs the
  loader's flat lookup over the running program's images and what
  Quasar serves; it never returns a host symbol. The value -2 is taken
  from the material (ScriptExec loads `$-0x2` into `%rdi` before the
  call); Apple's man page gives no value. Every other handle gives NULL
  with a warning, since Quasar has no `dlopen`.
- `fileno` and `__snprintf_chk` are glibc's, bound by name; Quasar's
  `FILE` values are glibc's and the fortified function takes the same
  arguments in both C libraries.
- SDK: `dlfcn.h` (`dlsym`, `RTLD_DEFAULT`), `fileno` in `stdio.h`;
  libSystem 336 symbols, 1858 in all.
- Tests: `tests/sdk/programs/dlfcn.c`. It covers the program's own
  exported function, glibc-bound, CoreFoundation and libobjc symbols
  (the very functions the loader bound), and NULL for an undocumented
  Security function, a host-only glibc function, an underscored name, an
  empty name, NULL and `RTLD_NEXT`. It also checks `fileno` on the
  standard streams and an `fdopen`ed descriptor, and `__snprintf_chk`
  formatting, truncating and stopping the program (SIGABRT) when the
  length exceeds the object. The surveys drop the three names (ScriptExec
  now misses 17 symbols).
- Mutants: 4 (the handle check, the underscore, the finder not set,
  `fileno` unbound), all caught; sdk-test passes without a mutant.
- Results: unit, cli 102, sdk 373, run 93, realapps 64.

### R4b record (2026-12-31): Security and WebKit

- RD-9 decided (above). `libraries/security.nc` serves the three
  Authorization functions; `<Security/Security.h>` and
  `<Security/Authorization.h>` declare them with the documented
  structures and `errAuthorizationSuccess`, and no flag values.
- RD-5 carried out: `cocoa/webkit.nc` makes `WebView` (an `NSView`
  subclass registered with the nib decoder) and `WebPreferences`.
  `ScriptExec`'s `MainMenu.nib` encodes, for its `STDragWebView`,
  `Preferences`, `GroupName`, `FrameName`, `UseBackForwardList`,
  `AllowsUndo` and `NSDragTypes` besides NSView's keys, and six delegate
  outlets; all are read or connected. Content messages stop the program
  with their names (status 5).
- Frameworks: Security 3 symbols, WebKit 4 (not declared in the SDK);
  1865 in all.
- Two more of the studied nibs load now: Sparkle 1.16.0's `SUUpdateAlert`
  and VLC's `Help` (each has a `WebView`); the nib suite's expected
  results say so.
- Tests: `tests/sdk/programs/security.c` (references made, used and
  freed; rights refused at creation and later; NULL rights; a NULL,
  freed or foreign reference; a second free) and `webkit.m` (reached by
  class name: the class and its superclass, the frame, names, flags,
  delegates, a wrong preferences object raising
  `NSInvalidArgumentException`, and `mainFrame` stopping the program with
  status 5 and its name). The unit tests check the install names, the
  counts and that `AuthorizationExecuteWithPrivileges` and `WKWebView`
  are not served; the SDK suite checks Security's declarations and that
  WebKit is not declared.
- `Hello.app` now loads past Security and WebKit and stops at the 12
  Foundation and AppKit symbols R4c provides.
- Mutants: 9 (Security: the rights checks of `AuthorizationCopyRights`
  and `AuthorizationCreate`, freeing that leaves the reference valid,
  the reference check; WebKit: `mainFrame` not refused, the back-forward
  default, `NSDragTypes` not read, the nib registration dropped, the
  preferences type check), all caught by sdk-test or nib-test.
- Results: unit, cli 106, sdk 384, run 93, foundation 464, appkit 389,
  nib 97, realapps 64.

### R4c record (2026-12-31): Foundation and AppKit for `ScriptExec`

- RD-10 decided (above). Foundation (`objc/fdesktop.nc`, new):
  `NSUserNotification`, `NSUserNotificationCenter`,
  `NSAppleEventManager`, `NSURLRequest` and
  `NSUserNotificationDefaultSoundName`; `objc/fhandle.nc`:
  `readInBackgroundAndNotify`, `readInBackgroundAndNotifyForModes:`,
  `NSFileHandleReadCompletionNotification` and
  `NSFileHandleNotificationDataItem`. AppKit: the three older pasteboard
  type names (`cocoa/pasteboard.nc`), `NSFontManager` and `NSStatusBar`
  (`cocoa/fontmanager.nc`, new). Foundation 299 symbols, AppKit 313;
  1883 in all. Headers: `NSUserNotification.h`, `NSAppleEventManager.h`,
  `NSURLRequest.h`, `NSFontManager.h`, `NSStatusBar.h`, and the additions
  to `NSFileHandle.h`, `NSPasteboard.h`, `NSProgressIndicator.h`,
  `NSTextStorage.h` and `NSMenuItem.h`.
- With those symbols `Hello.app` loaded and reached `NSApplicationMain`;
  its `MainMenu.nib` and startup then needed, one after another:
  - `NSButtonFlags` bit 17 on the three Quit buttons, which comes with an
    `NSFont` where `NSAlternateImage` should be an image: read, the font
    not applied; the bit without such a font, or such a font without the
    bit, is still refused (NIBS.md, bit 17);
  - `NSTextViewSharedData` `NSFlags` bits 14 and 18, only in this nib's
    two text views, whose `.xib` alone among those studied says
    `linkDetection` and `allowsDocumentBackgroundColorChange`: read, not
    applied (NIBS.md);
  - a help connector with `NSFile` `NSToolTipHelpKey`, which is how
    Interface Builder archives a tool tip: now the destination's
    `setToolTip:` (every help connector in Platypus's nibs is one); other
    help connectors are still refused;
  - `-[NSProgressIndicator setUsesThreadedAnimation:]` (kept; a hint);
  - `-[NSTextStorage setFont:]` and `foregroundColor` (the font and colour
    of the whole text; Apple documents them only as "the font for the text
    storage" and "the color for the text", so the getter's first character
    and the setter's whole range are Quasar's choice);
  - `NSMenuItem`'s `toolTip`, which Platypus's own nibs give menu items
    (kept; not shown).
- Run offscreen with its Text Window interface (as R3 built it, script
  `echo hello from script`, `RemainRunning` on) and a test script that
  waits, takes a snapshot and quits, `Hello.app` showed its menu bar, its
  window with "hello from script" in the text view (Monaco, mapped to the
  host's monospace font) and its Quit button, and exited with status 0.
  This was observed by hand; R4d makes it a test, with the other
  interfaces.
- Nib material: VLC's `VLCStatusBarIconMainMenu.nib` gets past
  `NSFontManager` to its `VLCImageButton` (and loads with a stand-in);
  Cyberduck's `Info.nib` loads with its stand-in, its help connector
  being a tool tip. The surveys: `ScriptExec` needs nothing Quasar lacks
  (status 0); Platypus misses 4 fewer AppKit and 1 fewer Foundation
  symbols.
- Tests: `tests/foundation/programs/desktop.m` (background reads on a
  pipe: data, a second call while pending, nothing without a call,
  another mode, end of file, a read error (EBADF, 9), no modes, nil
  modes, a closed handle; notifications: copies, delivery with and
  without a delegate, removal, a wrong argument, nil; Apple event
  handlers: kept, replaced, removed, never called, the 33rd refused; URL
  requests: URL, copy, nil, a string), its log lines checked by run.sh;
  `tests/appkit/programs/desktopkit.m` (pasteboard names both ways,
  the font manager, `usesThreadedAnimation`, a menu item's tool tip, a
  text storage's font and colour, empty and nil) and its `statusbar` run
  (status 5 with the message); unit tests for bit 17 (with the font,
  without it, the font without the bit), bits 14 and 18, and a tool-tip
  help connector setting a button's tool tip beside the help-anchor one
  still refused.
- Mutants: 23. Foundation: the pending-read check (caught only once
  `desktop.m` checked that the handle goes after its read: the mutant
  watched twice and leaked the handle), modes ignored, the error number
  dropped, the closed-handle check, empty modes accepted, `presented` not
  set, the delegate not told, removal that removes nothing, the
  notification type check, titles retained instead of copied, the URL
  type check, the handler limit. AppKit: `-[NSFontManager init]` not
  giving the shared manager, `convertFont:toSize:` ignoring the size,
  `NSStatusBar` not stopping the program, `setUsesThreadedAnimation:`
  dropped, `setFont:` on the first character only, a menu item's tool tip
  retained instead of copied. Nibs: bit 17 unread, bit 17 without the
  font accepted, bits 14 and 18 unread, every help connector taken as a
  tool tip, tool tips not set. All 23 caught (desktop.m, desktopkit.m
  and its status-bar run, or the unit tests).
- Results: unit (test_nibcoder 327), cli 106, sdk 389, run 93,
  foundation 476, appkit 400, nib 97, realapps 64.

### R4d record (2026-12-31): `ScriptExec`'s interfaces run

- `tests/realapps/run.sh` builds eight applications with `platypus_clt`
  from one script (two lines of output around `PROGRESS:40`) and runs
  them offscreen with `HOME` in the work directory. What each one
  showed, now checked:
  - **Text Window**: the window `TextWin` (580 x 420) with the script's
    three lines in its text view and the Quit button (snapshot
    `textwin`). Launched a second time, it restores its saved frame and
    is the same window (snapshot compared with the same image).
  - **Progress Bar**: while a script that sleeps afterwards runs, the bar
    at 40%, the last line above it and a Cancel button (snapshot
    `progress-running`); once the script has ended, the bar full and
    the button Quit, as `ScriptExec` sets them (`progress-done`); the
    window `Progress` (438 x 83).
  - **None** with "remain running" off: no window; the output on
    standard error, nothing on standard output; status 0.
  - **Text Window** with "remain running" off: it ends by itself,
    status 0.
  - **Droplet**: it runs and quits. Its "Drop files here" label, which
    wraps on macOS, is one clipped line: Quasar's text field cells do not
    wrap yet (NIBS.md, the line break mode; planned). No snapshot is
    taken until they do.
  - **Web View** and **Status Menu**: status 5 with RD-5's and RD-10's
    messages.
  - A bundle whose script was removed: `ScriptExec`'s own alert
    "Corrupt app bundle" (snapshot `broken`, the window untitled,
    420 x 125), answered with Return; status 0.
- Found and fixed on the way:
  - **Frame autosave and the menu bar.** The progress window showed its
    hidden details text view at the second launch. The cause was not
    clipping: `stringWithSavedFrame` saved the frame with Quasar's
    in-window menu bar (AD-8 (a)) and `setFrameFromString:` restored it
    as the whole frame, before the bar was added again, so each launch
    grew the window by the bar's 24 points and uncovered the view placed
    below the content. Saved frames now leave the bar out, as macOS's
    have only the title bar (FRAMEWORKS.md, frame autosave).
  - **`preventsApplicationTerminationWhenModal`** (`NSWindow`), which
    `ScriptExec`'s fatal alert sets: YES by default; while such a window
    runs modal or is a sheet, `terminate:` is refused with a warning and
    the delegate is not asked (FRAMEWORKS.md, termination while modal).
    Declared in `NSWindow.h`.
  - `NSApplication.h`'s comment no longer says `NSMainNibFile` is
    refused.
- The offscreen script's new command `windows` lists the windows on
  screen with their titles and content sizes (FRAMEWORKS.md, the
  offscreen script), so the tests check titles without reading pixels.
  `make realapps-test` passes `snapcmp` to the suite.
- Known, not changed: the in-window menu bar's first menu reads
  "Application", the title `MainMenu.nib` gives it. macOS shows the
  application's name there whatever the nib says; Quasar draws the
  nib's title (planned with the menu bar's other application-level
  items).
- Tests: realapps (the runs above: statuses, the four snapshots, window
  lists, standard error lines, the refused quit while the alert is up);
  `desktopkit.m` (a frame saved and restored with a main menu keeps its
  content size, a frame string sets it; the property's default and
  setter) and its `modal yes` and `modal no` runs (a quit during a modal
  panel refused, or ending the application through the delegate);
  appkit's script tests for `windows` and `windows 1` (status 2).
- Mutants: 9. The bar not left out when saving (caught by the second
  launch's snapshot and the window list) or not added when restoring
  (desktopkit); `terminate:` not checking (modal yes, the broken
  bundle's warning); the window's NO ignored (modal no); modal loops not
  counted (modal yes, the broken bundle); the setter dropped (desktopkit,
  modal no); the title or the height wrong in `windows` (the window
  lists). One was equivalent: skipping windows not visible, since the
  window list holds only those ordered in; the check was removed. The
  other 8 caught.
- Results: unit (test_nibcoder 327), cli 106, sdk 389, run 93,
  foundation 476, appkit 404, nib 97, realapps 98.

### R5 record (2026-12-31): what runs

- The survey run again (`deps --survey` on the eight binaries): the
  reports are unchanged since R4c and match `tests/realapps/expected`.
  §1b gives the result beside what the realapps suite runs.
- README, COMPATIBILITY_REPORT (summary, §2d, §3, §4, §6) and this
  document say what runs: the two Platypus binaries above, as tested,
  and no other application. The words "Quasar cannot run macOS
  applications" are replaced by that statement; there is no claim of
  general compatibility.
- R3's record no longer says R3a's mutants are being run again: they
  were (15 caught, one obsolete).
- Results: as R4d's; the realapps suite 98 passed.
