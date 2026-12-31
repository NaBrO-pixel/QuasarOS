# Quasar SDK (Phase 7)

Status: **foundation implemented and tested.** The SDK builds x86_64
Mach-O executables, from C or NovaC, that run under `quasar run`. They use
the libSystem subset (LOADING.md, RUNTIME.md) and the framework subsets
(FRAMEWORKS.md). Only LLVM tools are used: no Apple SDK, header, library or
binary is needed or included.

This file describes what exists. SDK_ARCHITECTURE.md is the earlier design;
§8 below lists where the implementation differs from it.

## 1. Building and using it

```bash
make -C quasar/emulator NCC=/path/to/ncc sdk   # assembles build/out/sdk
SDK=quasar/emulator/build/out/sdk
$SDK/bin/quasar-cc -O2 -o hello $SDK/samples/c/hello.c -framework Foundation
quasar run ./hello Ada
NCC=/path/to/ncc $SDK/bin/quasar-ncc -O2 -o shapes $SDK/samples/novac/shapes.nc -framework CoreGraphics
quasar run ./shapes
```

Requirements:

- clang and ld64.lld; LLVM 18 was tested, and the `-18` names are tried
  first;
- for NovaC programs, `ncc`;
- an x86_64 host, to run the results.

## 2. Layout

```
build/out/sdk/
├── bin/quasar-cc         C driver: clang + ld64.lld with the SDK's headers and stubs
├── bin/quasar-ncc        NovaC driver: ncc → LLVM IR → Mach-O objects → quasar-cc
├── include/              C headers (FRAMEWORKS.md §8 and §4 below)
│   ├── CoreFoundation/ Foundation/ CoreGraphics/ ImageIO/ CoreText/ AppKit/
│   └── stdio.h stdlib.h string.h math.h errno.h fcntl.h unistd.h  (+ quasar/_types.h)
├── lib/stubs/            link stubs (.tbd), laid out like a macOS SDK root
│   ├── usr/lib/libSystem.tbd, usr/lib/libSystem.B.tbd
│   └── System/Library/Frameworks/<F>.framework/<F>.tbd and Versions/<V>/<F>.tbd
├── novac/quasar/         NovaC binding modules (module root: novac/)
│   └── corefoundation.nc foundation.nc coregraphics.nc imageio.nc coretext.nc appkit.nc libsystem.nc
├── samples/c/            hello.c wordfreq.c draw.c poster.c
├── samples/novac/        hello.nc shapes.nc
├── samples/objc/         zoo.m shelter.m library.m glossary.m tasks.m journal.m workshop.m toolbox.m checklist.m (and checklist.script)
└── share/doc/            SDK.md, FRAMEWORKS.md
```

The sources are in the repository:

- `include/`;
- `sdk/bin/`, `sdk/novac/` and `sdk/samples/`;
- `cli/sdk.nc`, which generates the stubs.

## 3. Libraries, stubs and linking

`quasar sdk info` lists the libraries; `quasar sdk symbols LIBRARY` prints
every symbol of one, and `quasar sdk stubs DIR` writes the stubs.

| Library | Install name |
|---|---|
| libSystem (333 symbols) | `/usr/lib/libSystem.B.dylib` |
| CoreFoundation | `/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation` |
| Foundation (re-exports CoreFoundation) | `/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation` |
| CoreGraphics | `/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics` |
| AppKit | `/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit` |
| ImageIO | `/System/Library/Frameworks/ImageIO.framework/Versions/A/ImageIO` |
| CoreText | `/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText` |
| CoreServices (7 symbols: Launch Services registration and lookup, five type identifiers; `<CoreServices/CoreServices.h>`) | `/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices` |
| Security (3 symbols: Authorization Services, which grant no right; `<Security/Security.h>`) | `/System/Library/Frameworks/Security.framework/Versions/A/Security` |
| WebKit (4 symbols: `WebView` and `WebPreferences` for nibs; no header) | `/System/Library/Frameworks/WebKit.framework/Versions/A/WebKit` |
| Cocoa (no symbols of its own; re-exports AppKit and Foundation; `<Cocoa/Cocoa.h>`) | `/System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa` |
| libobjc (117 symbols; `-lobjc`) | `/usr/lib/libobjc.A.dylib` |

In all, 1883 symbols (libSystem 336 (with `dlsym`, `fileno` and `__snprintf_chk`), Security 3 (Authorization Services), WebKit 4 (`WebView` and `WebPreferences`, served for binaries and not declared: REAL_APPLICATIONS.md RD-5), CoreFoundation 448 (with `kCFCoreFoundationVersionNumber` and five NSURL resource keys), CoreServices 7, CoreGraphics 242, ImageIO 21, CoreText 93, libobjc 117, AppKit 313 (`NSBeep`, `NSUpdateDynamicServices`, `NSApp`, `NSApplicationMain`, the classes and metaclasses, the rectangle functions, the attribute keys, the font descriptor keys and the font weights, the run loop modes, the window, sheet and application notification names, the table, outline and split view notification names, the text and text storage notification names, the pasteboard's type and name constants with the three older type names, and `NSFontManager` and `NSStatusBar`: REAL_APPLICATIONS.md RD-10); Foundation's 299 include `NSAssertionHandler`, `NSAppleScript` and their keys, its geometry functions and `NSZeroRect`, `NSZeroPoint`, `NSZeroSize`, `NSAffineTransform`, and its classes, error constants, NSLocale keys, file attribute keys, the defaults domain names, the archiving exception names, the run loop modes, NSThread's two notification names the key-value observing change keys, NSUndoManager's notification names, NSTaskDidTerminateNotification, NSFileHandle's background-read names, and `NSUserNotification`, `NSUserNotificationCenter`, `NSAppleEventManager`, `NSURLRequest` and `NSUserNotificationDefaultSoundName`: RD-10). `quasar sdk info` prints the count for each library.

- **Text stubs.** The stubs are TAPI v4 `.tbd` files that ld64.lld reads.
  They are generated from the tables `quasar run` resolves symbols with:
  - `loader/libsystem_names.nc`, kept in step with the libSystem lookups
    by `tests/unit/test_sdk.nc`;
  - `libraries/frameworks.nc`;
  - `objc/libobjc.nc`, the Objective-C runtime's exports.

  A program that links against them imports only symbols Quasar provides.
  A missing function is an error at link time, not when the program runs.
- **Re-export.** Foundation's stub re-exports CoreFoundation, as on
  macOS. ld64.lld finds the re-exported library at the sysroot path of its
  install name, so each stub is written at its install-name path as well
  as at the short path that `-lSystem`, `-lobjc` and `-framework` search.
- **`quasar-cc`** runs clang with:
  - `-target x86_64-apple-macos11`;
  - `-isysroot lib/stubs` and `--ld-path` set to ld64.lld;
  - `-mlinker-version=700`, so clang passes ld64.lld the modern ld64
    arguments, including `-platform_version`;
  - `-nostdlibinc -isystem include`.

  Only the compiler's own headers (`stddef.h`, `stdarg.h`, `stdint.h`,
  ...) and the SDK's are visible. The host's glibc headers describe a
  different C library and are never used. `QUASAR_SDK`, `QUASAR_CLANG`
  and `QUASAR_LD` override the defaults. Every clang option can be passed
  through.

## 4. Headers and bindings

**C headers.**

- The framework headers declare exactly the functions in FRAMEWORKS.md.
- The libSystem headers declare part of the subset: the
  commonly used parts of stdio, stdlib, string, math, errno, fcntl,
  unistd and dlfcn (`dlsym` and `RTLD_DEFAULT` only), the block runtime (`Block.h`) and Grand Central Dispatch
  (`dispatch/dispatch.h`, included by `Foundation/Foundation.h`).
  - Not declared, though callable: the pthread, signal, stat, dirent,
    sysctl and Mach time functions. Their structures and constants need
    Darwin's layouts and values, written out and tested header by header.
    That is planned. The functions themselves are in the stubs and work.
- The headers are written for Quasar from the C standard, POSIX and
  Apple's public documentation. Constants that differ between Darwin and
  Linux use Darwin's values, taken from `runtime/darwin.nc`, which is the
  table the runtime translates with:
  - errno values;
  - `O_*` flags.
- `FILE` is opaque. Quasar's `FILE` objects are glibc's, so only the
  functions may be used on them (LOADING.md).

**NovaC bindings** (`novac/quasar/*.nc`):

- They declare the same functions and data as the C headers, inside
  `extern "C"` blocks.
- Opaque CF types are pointers to opaque structs. `corefoundation.ref(x)`
  turns any of them into a `CFTypeRef`.
- Structs (`CFRange`, `NSRange`, `CGPoint`, `CGSize`, `CGRect`,
  `CGAffineTransform`, the callback tables) have C layout and pass by
  value.
- The header inlines are NovaC functions: `CFRangeMake`, `CGRectMake`,
  `NSMakeRange`, and others.
- `corefoundation.CFSTR(c"...")` makes a constant string.
- Callback types are `@callconv(c)` function types. An `extern "C"`
  NovaC function can be passed as a comparator or applier.
- Calls need `unsafe`, as for any C function. CF objects are reference
  counted by hand, and NovaC's borrow checker does not see them.
- `quasar.coregraphics` does not import `quasar.corefoundation`, so a
  program that uses only CoreGraphics links against CoreGraphics alone.
  `quasar.imageio` imports `quasar.coregraphics` for `CGImageRef`;
  `quasar.coretext` imports both, for the CF types and the geometry.
  AppKit's classes are Objective-C; `quasar.appkit` has `NSBeep` only.
  The AppKit headers (`NSApplication.h`, `NSWindow.h`, `NSView.h`,
  `NSEvent.h`, `NSColor.h`, `NSBezierPath.h`, `NSImage.h`, ...) declare
  what FRAMEWORKS.md §7b and §7c list and nothing else.
- `quasar.libsystem` declares the output, memory and exit functions a
  NovaC program needs. NovaC's `std` is not available: it is built for
  Linux, and a program under Quasar has Darwin's libSystem instead.

**How `quasar-ncc` builds a program.** Each module is compiled separately:

1. The given files, and the binding modules they import, directly or
   through another binding. A missing binding (`import quasar.metal`) is
   reported before anything is compiled.
2. `ncc -Werror --emit=llvm-ir` for the hosted x86_64 target. Its IR uses
   the System V ABI, which Darwin x86_64 shares.
3. `clang -target x86_64-apple-macos11 -c`, which retargets the IR to a
   Mach-O object.
4. `quasar-cc` links the objects.

Two adaptations are needed:

- Mach-O has no COMDAT groups. Generic instances, which are `linkonce_odr`
  with a COMDAT, have their COMDAT annotation removed and remain weak
  definitions.
- NovaC's freestanding targets refuse floating point (E7010). The hosted
  target is used instead; its only outside references are:
  - `memcpy` and `memset`;
  - the default panic handler's `dprintf`, `fflush` and `abort`.

  Quasar's libSystem has all of them; `dprintf` was added in Phase 7. A
  failed check prints the NovaC panic message and location, and aborts
  with status 134.

A NovaC program's entry point is `extern "C" i32 main()`. NovaC does not
accept parameters on `main`, so a program reads its arguments through
other means, such as `getenv`.

**Objective-C headers.** `objc/objc.h`, `objc/runtime.h` and
`objc/message.h` declare the types (`id`, `Class`, `SEL`, `IMP`, `BOOL`,
`Method`, `Ivar`, `Protocol`, `struct objc_super`) and the runtime
functions Quasar's libobjc provides, written from Apple's public
documentation of the runtime. They compile as C11, C++17 and
Objective-C. `objc_msgSend` is declared with its variadic prototype, to
be called through a cast to the method's type. `.m` files go to
`quasar-cc` like `.c` files, linked with `-lobjc`.

`objc/NSObject.h` declares the root class `NSObject` and the `NSObject`
protocol (Objective-C only; `-description` comes from Foundation), and `objc/objc-sync.h` the functions `@synchronized` compiles
to. Programs may use ARC (`-fobjc-arc`), weak references, `@autoreleasepool`,
`@synchronized`, properties of every kind and associated objects
(`objc_setAssociatedObject` in `objc/runtime.h`). Blocks work in
Objective-C programs (tested with and without ARC); `Block.h` declares
`Block_copy` and `Block_release`.

**Foundation's classes.** In Objective-C, `Foundation/Foundation.h`
includes the class headers (`NSString.h`, `NSValue.h`, `NSNull.h`,
`NSEnumerator.h`, `NSArray.h`, `NSDictionary.h`, `NSData.h`,
`NSException.h`, `NSAutoreleasePool.h`, `NSMethodSignature.h`,
`NSInvocation.h`, with `NSObjCRuntime.h`), which declare only the
methods Quasar implements (FRAMEWORKS.md §5a), and declares the
functions with `NSString *`. Link with `-framework Foundation -lobjc`;
`samples/objc/library.m` is the example.

**Exceptions.** `@try`, `@catch`, `@finally`, `@throw` and `@throw;` work
(`-fobjc-exceptions`); `objc/objc-exception.h` declares the functions
they compile to. ARC code releases its objects while an exception passes
only when built with `-fobjc-arc-exceptions`, as on macOS.

## 5. Samples

| Sample | Shows |
|---|---|
| `samples/c/hello.c` | CFString creation, formatting with `%@`, mutation, `NSLog` |
| `samples/c/wordfreq.c` | splitting a string, counting in a CFDictionary of CFNumbers, sorting a CFArray with a C comparator |
| `samples/c/draw.c` | a gray CoreGraphics bitmap context: rectangles, an ellipse, an inset hole, printed as text |
| `samples/c/poster.c` | A1–A3: a heading measured and drawn with `CTLine`, a paragraph wrapped by `CTFramesetter`, in an RGBA bitmap context; encoded as PNG with `CGImageDestination`, sent through a pipe by a `CFRunLoopTimer` and read by a `CFFileDescriptor` callback in the run loop, decoded with `CGImageSource` and compared; a cut-off PNG gives no image (`quasar-cc poster.c -framework CoreText -framework ImageIO -framework CoreGraphics -framework CoreFoundation`; needs Pango) |
| `samples/novac/hello.nc` | CoreFoundation from NovaC: `CFSTR`, splitting, sorting with an `extern "C"` comparator, joining, CFNumber descriptions |
| `samples/novac/shapes.nc` | CoreGraphics from NovaC: a rotated CTM, transforms, a bitmap context, rectangle intersection |
| `samples/objc/shelter.m` | Objective-C with NSObject and ARC: strong and weak properties, a weak variable cleared when its object goes, `@autoreleasepool`, `dealloc`, `isKindOfClass:`, a block with a `__block` variable (`quasar-cc -fobjc-arc shelter.m -lobjc`) |
| `samples/objc/library.m` | Objective-C with Foundation under ARC: an NSMutableArray of objects, counts in an NSMutableDictionary, sorting with a block, literals, for-in, `-description` (`quasar-cc -fobjc-arc library.m -framework Foundation -lobjc`) |
| `samples/objc/glossary.m` | Objective-C with F1's Foundation classes under ARC: `NSScanner`, character sets for trimming and splitting, `NSCountedSet`, `NSOrderedSet`, an `NSSortDescriptor` comparator that folds case and accents, path methods, `NSError` (`quasar-cc -fobjc-arc -fobjc-exceptions glossary.m -framework Foundation -lobjc`) |
| `samples/objc/tasks.m` | Objective-C exceptions under ARC: `+raise:format:`, `@throw` of an NSException subclass, `@catch` by class, `@finally`, Foundation's NSRangeException, `@throw;` to an outer handler (`quasar-cc -fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions tasks.m -framework Foundation -lobjc`) |
| `samples/objc/journal.m` | F2–F4: `NSCalendar` and `NSDateComponents`, `NSDateFormatter` and `NSISO8601DateFormatter`, a directory made with `NSURL` and `NSFileManager`, the entries stored as JSON, as a binary property list and as an `NSKeyedArchiver` archive of `NSSecureCoding` objects, an `NSError` for a missing file (`quasar-cc -fobjc-arc journal.m -framework Foundation -lobjc`) |
| `samples/objc/workshop.m` | F5–F6: key-value coding with collection operators, `NSPredicate`, an `NSOperationQueue` with dependencies, a dispatch group, key-value observing, `NSNotificationCenter`, a repeating `NSTimer` in the run loop, `NSUndoManager` with `prepareWithInvocationTarget:` (`quasar-cc -fobjc-arc workshop.m -framework Foundation -lobjc`) |
| `samples/objc/toolbox.m` | F7: `NSRegularExpression` with groups and a template, `NSNumberFormatter` (currency, spell-out), `NSByteCountFormatter`, `NSMutableAttributedString` with attributes from matches, `NSTask` running the host's `/usr/bin/sort` through two `NSPipe`s (`quasar-cc -fobjc-arc toolbox.m -framework Foundation -lobjc`) |
| `samples/objc/checklist.m` | A4–A8: an AppKit application built in code (no nib): `NSApplicationMain` with a delegate, a main menu with key equivalents and validation, a window with a text field, buttons and a view-based `NSTableView` of check boxes in an `NSScrollView`, an `NSAlert` sheet, `NSSavePanel`, the items in `NSUserDefaults` and the window's frame autosaved. On the desktop it opens a window; `checklist.script` drives it offscreen (`QUASAR_APPKIT_SCRIPT`) (`quasar-cc -fobjc-arc checklist.m -framework AppKit -framework Foundation -lobjc`) |
| `samples/objc/zoo.m` | Objective-C: a root class of its own, inheritance, a protocol, a category, a method added with `class_addMethod` and sent with `objc_msgSend` (`quasar-cc zoo.m -lobjc`) |

## 6. What the SDK found in Quasar

Building real programs with the SDK found three gaps in the runtime and
loader, and they are now fixed:

- **`___bzero` and `memset_pattern4/8/16`.** clang lowers `memset(p, 0, n)`
  to `__bzero`, and pattern-filling loops to `memset_pattern16`, for
  Darwin targets. Both are in macOS's libSystem, and any clang-built
  program may import them.
  - `___bzero` is bound to glibc's `bzero`.
  - `memset_pattern*` are NovaC shims, in `runtime/strings.nc`.
- **`dprintf`** is in macOS's libSystem, and NovaC's panic handler uses
  it. It is bound to glibc's.
- **Backward steps in bind opcodes.** ld64.lld encodes a step backwards in
  a lazy bind stream as `BIND_OPCODE_ADD_ADDR_ULEB` with a value that
  wraps around 64 bits. dyld adds with wraparound. Quasar's decoder
  instead stopped with an overflow panic.
  - It now wraps (`macho/fixups.nc`, `advance`). The result is still
    checked against the segment.
  - Unit tests: a backward step, and a step before the segment's start,
    which is refused.

## 7. Tests

- **`tests/sdk/run.sh`** (`make sdk-test`) uses the assembled SDK.
  - **Stubs:** each library's stub lists exactly `quasar sdk symbols`,
    and Foundation re-exports CoreFoundation.
  - **Headers:**
    - each public header compiles on its own, as C11 and as C++17, with
      `-Wall -Wextra -Werror -pedantic`;
    - all 347 functions and variables the headers declare are in the
      stubs, read from clang's AST;
    - every framework symbol is declared, except
      `___CFConstantStringClassReference`, which clang's `CFSTR` uses
      by itself.
  - **Bindings:** every function and variable the NovaC bindings declare
    is in the stubs.
  - **Layouts:**
    - `layout.c` checks the sizes and offsets of `CFRange`, `NSRange`,
      the CG structs, the callback tables and the scalar types at compile
      time;
    - `layout.nc` prints the bindings' sizes and offsets, compared with
      the same values.
  - **Samples:** the C samples at `-O0` and `-O2`, and the NovaC samples,
    compile, link and run with the expected output.
    - A NovaC program uses Foundation: variadic `NSLog` with an int, an
      object and a double; `NSRange` returned by value; search paths;
      `kCFBooleanTrue`.
    - `quasar deps` on a sample shows its frameworks.
    - `checklist.m` runs offscreen from its script with a fresh `HOME`;
      the list it saved through the panel is checked, and a second start
      finds the items and the larger window kept in the defaults.
      `poster.c` is skipped without Pango.
  - **Negative cases:**
    - an API outside the subset is undeclared, so compilation fails;
    - an unsupported encoding constant is undeclared;
    - a hand-declared missing function fails at link time;
    - a program linked against the wrong framework fails at link time;
    - an unknown framework fails at link time;
    - a NovaC bounds-check panic gives the message and status 134;
    - a binding the SDK does not have (`quasar.metal`) is refused;
    - the drivers refuse misuse: no files, a C file given to
      `quasar-ncc`, and an SDK path that is not an SDK.
- **`tests/unit/test_sdk.nc`:**
  - the libSystem name list has the same count as the lookups, every
    name has a provider, and there are no duplicates;
  - the runtime's `CGRect`, `CGAffineTransform` and `CFRange` sizes.
- **`tests/cli/run.sh`:** `quasar sdk` subcommands, output and every
  usage error, and stubs written to a path that cannot be created (status
  4).

Without clang, ld64.lld or ncc, `tests/sdk/run.sh` reports SKIP for the
parts that need the missing tool.

## 8. Differences from SDK_ARCHITECTURE.md

| Design | Implemented |
|---|---|
| Linux-native target first, Mach-O later | Mach-O first. It needs no second runtime build, because `quasar run` already provides the APIs. A Linux-native SDK target is not implemented. |
| `api.json` inventory read by `quasar sdk info` | `quasar sdk info` and `symbols` read the same tables the loader uses, so they cannot disagree. No JSON file is generated yet. |
| `experimental/` declarations | None. Every declaration is backed by a tested runtime function. |
| `quasar-bundle` (`.app` layout) | Not implemented. `quasar run` accepts bundles (LOADING.md), but the SDK has no bundle tool yet. |
| Separate Debian packages | Not packaged. Packaging belongs to the QuasarOS integration stage, after Phase 8. |

## 9. Not provided

- Foundation classes beyond those of FRAMEWORKS.md §5a (`NSURL`,
  `NSDate`, `NSFileManager`, `NSRunLoop` and the rest): a program that
  uses one fails to link on its class symbol. No NovaC bindings for the
  runtime yet.
- Swift.
- C++ programs: there is no libc++ or C++ runtime. Linking with clang++
  fails with "library not found for -lc++" (checked in Phase 8). The
  headers compile as C++ (tested).
- `__int128` division: clang calls `___udivti3` and `___divti3`, which
  Quasar's libSystem does not provide, so linking fails. Multiplication
  is inlined and works (COMPATIBILITY_REPORT.md).
- Thread-local variables (`_Thread_local`, `__thread`): linking fails on
  `_tlv_bootstrap`.
- Frameworks and functions outside FRAMEWORKS.md.
- arm64 Mach-O.
- Debugging: `quasar run` does not read debug information.
