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

The same eight libobjc functions are missing in almost every binary
(`class_addProperty`, `class_getIvarLayout`, `objc_copyClassNamesForImage`,
`objc_initializeClassPair`, `objc_readClassPair`, `object_getIndexedIvars`,
`property_copyAttributeList`, `protocol_getMethodDescription`). They come
from code the linker adds for old deployment targets, so they have to be
provided before any of these binaries loads.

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

## 3. Milestones

Every milestone ends as the earlier ones did. That means tests including
negative ones, mutants of the new code, documents, a commit and a verified
push.

| Milestone | Content | Done when |
|---|---|---|
| **R1** survey | `tests/realapps/fetch.sh` (Platypus 5.3; the Sparkle 2.9.4 and VLC 3.0.24 binaries from the archives A9 already uses). `quasar deps` reports every Mach-O image of a bundle (executables, frameworks, dylibs; the x86_64 slice) without running anything. For each image it gives the entry kind and refused content (`LC_UNIXTHREAD`, thread-local variables, missing slices), and lists the missing libraries and symbols per library instead of stopping at the first. The expected reports are committed. | the reports match; negative tests for a missing file, a non-Mach-O file and an arm64-only file |
| **R2** loader | Cocoa as an umbrella provider (RD-4). The diagnostic `QUASAR_MISSING=trap` (RD-3). `quasar list` accepts universal executables with an x86_64 slice. The eight libobjc functions of §1. | unit and CLI tests with SDK-built programs linked against Cocoa; trap message and status; runtime tests of the eight functions |
| **R3** `platypus_clt` | The CoreServices subset it imports (Launch Services registration and lookup over Quasar's application registry; the UTType constants). `getopt_long` and its globals; `mkstemp`, `asprintf`; the Foundation and CoreFoundation symbols it lacks; `NSAppleScript` refused by name when used. | the unmodified tool prints its version and help, and builds an application bundle from a script; the bundle's files and `AppSettings.plist` are checked; negative tests for bad options and an AppleScript script |
| **R4** `ScriptExec` | The application R3 builds runs with the "None", "Progress Bar" and "Text Window" interfaces. That needs `MainMenu.nib` loaded (RD-5 `WebView`), `NSFontManager`, the pasteboard type constants, and `NSStatusBar` or a refusal by name. The script's output appears in the window. | offscreen-backend tests: window title, the text view's contents, progress, exit when the script ends; the web-view and status-menu interfaces refused by name |
| **R5** record | The survey run again. README, COMPATIBILITY_REPORT and this document updated with exactly what runs. | the reports and documents match the tests |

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

(Each milestone adds its record here.)
