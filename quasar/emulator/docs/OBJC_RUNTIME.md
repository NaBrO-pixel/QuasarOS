# Objective-C runtime: requirements and decision (Phase 6 investigation)

Status: **milestones O1–O7 done** (§7.5): the metadata reader, classes
and messages (with the assembly method cache and the SDK's libobjc),
`NSObject`, memory management and ARC, blocks, Foundation's basic
classes over CoreFoundation with forwarding, exceptions (`@try`,
`@catch`, `@finally`), and validation with the SDK and the image.
`quasar run` runs programs that use the runtime, `NSObject`, blocks,
exceptions and Foundation's basic classes, with or without ARC; which
programs run and which do not is in COMPATIBILITY_REPORT.md §2a. Quasar
still runs no general macOS application: AppKit's classes, the rest of
Foundation (FOUNDATION.md) and a window system are planned, not started.
§1–§6 are the Phase 6 investigation; §7 is the
implementation plan (2026-12-19), milestones O1–O7.

This file records:

- what a Mach-O program built from Objective-C needs from the runtime;
- the options for providing it;
- the recommendation.

It answers LD-003 in LANGUAGE_DECISIONS.md.

## 1. What a compiled program contains (observed)

`tests/frameworks/programs/objc-class.m` is a root class with one class
method. clang 18 compiles it with `-fobjc-runtime=macosx-11.0`, and the
result was inspected with `llvm-objdump --macho --objc-meta-data`. It
contains:

| Section | Contents |
|---|---|
| `__TEXT,__objc_methname` | selector names (`answer`) |
| `__TEXT,__objc_classname`, `__objc_methtype` | class names and type encodings (`i16@0:8`; in this build they were merged into `__cstring`) |
| `__DATA_CONST,__objc_classlist` | pointers to every class defined in the image |
| `__DATA_CONST,__objc_imageinfo` | version 0, flags (`0x40`, category class properties) |
| `__DATA,__objc_data` | the class and metaclass objects (`class_t`: isa, superclass, cache, vtable, data) |
| `__DATA,__objc_const` | read-only class data (`class_ro_t`: flags, instance start and size, name, method lists, protocols, ivars, properties) |
| `__DATA,__objc_classrefs` | class references the code loads, fixed up by the runtime |
| `__DATA,__objc_selrefs` | selector references the code loads, uniqued by the runtime |

The undefined symbols are `_objc_msgSend` and `__objc_empty_cache`. The
call `[Thing answer]` compiles to:

1. load the class from `__objc_classrefs`;
2. load the selector from `__objc_selrefs`;
3. call `objc_msgSend(class, selector)`.

Larger programs add:

- `__objc_catlist` (categories) and `__objc_protolist`/`__objc_protorefs`
  (protocols);
- `__objc_superrefs` (calls to `super`);
- `__objc_ivar` (ivar offset variables, which the runtime may slide);
- `__objc_nlclslist` and `__objc_nlcatlist` (classes and categories with
  `+load`).

## 2. What the runtime must do

1. **Image registration at load time**, before initializers run:
   - read the sections above from every loaded image;
   - unique selectors, so that every `__objc_selrefs` entry holding the
     same name points to one canonical selector;
   - realize classes: link superclasses across images, which needs
     `NSObject` from Foundation/libobjc; compute ivar offsets, sliding
     subclasses of classes from other images (non-fragile ivars); build
     method lists, including any relative method lists newer deployment
     targets emit;
   - attach categories;
   - register protocols;
   - run `+load` methods in the documented order (superclass first, class
     before category).
2. **Message dispatch:**
   - `objc_msgSend`, `objc_msgSendSuper2` and the `_stret` and `_fpret`
     variants on x86_64;
   - a per-class method cache;
   - the slow-path lookup with `+resolveInstanceMethod:` and
     forwarding (`forwardingTargetForSelector:`, `forwardInvocation:`).

   The trampoline must keep every argument register, including xmm0–7
   and `%al`, intact. It is assembly in every runtime.
3. **The C runtime API** that Foundation and applications call:
   - `objc_getClass`, `objc_lookUpClass`, `objc_allocateClassPair`;
   - `class_getInstanceMethod`, `class_addMethod`, `class_getName`;
   - `method_getImplementation`, `method_setImplementation`,
     `method_exchangeImplementations`;
   - `sel_registerName`, `sel_getName`;
   - `object_getClass`, `object_setClass`;
   - `objc_setAssociatedObject` and `objc_getAssociatedObject`;
   - `objc_enumerationMutation`;
   - `objc_sync_enter` and `objc_sync_exit` (for `@synchronized`);
   - and others.
4. **ARC and memory entry points**, emitted by clang under ARC:
   - `objc_retain`, `objc_release`, `objc_autorelease`;
   - `objc_retainAutoreleasedReturnValue`,
     `objc_autoreleaseReturnValue`;
   - `objc_storeStrong`;
   - `objc_loadWeakRetained`, `objc_storeWeak`, `objc_initWeak`,
     `objc_destroyWeak` (weak references need a side table);
   - `objc_autoreleasePoolPush` and `objc_autoreleasePoolPop`;
   - `objc_alloc`, `objc_alloc_init`, `objc_opt_new`, `objc_opt_class`
     and `objc_opt_isKindOfClass` (fast paths emitted for newer
     deployment targets).
5. **Exceptions:** `objc_exception_throw` and `@try`/`@catch`. These need
   unwinding through `__unwind_info`/`__eh_frame` (LD-004) and a
   personality routine (`__objc_personality_v0`).
6. **Blocks:**
   - `_NSConcreteStackBlock`, `_NSConcreteGlobalBlock`, `_Block_copy`,
     `_Block_release` and `_Block_object_assign/dispose`;
   - the block ABI is documented in clang's `Block-ABI-Apple` notes.
7. **The root classes:**
   - `NSObject`, with `alloc`, `init`, `dealloc`, `retain`/`release`,
     `class`, `respondsToSelector:`, `isKindOfClass:` and the other
     `NSObject` protocol methods;
   - Foundation's class clusters on top: `NSString`, `NSArray`,
     `NSDictionary`, `NSNumber`;
   - toll-free bridging to the CF objects of FRAMEWORKS.md, which means
     an object's `isa` must be valid for both runtimes.

## 3. Options

| Option | Licence | Fits Apple's Mach-O ABI | Language | Effort | Notes |
|---|---|---|---|---|---|
| A. Port objc4 (Apple's runtime) | APSL-2.0 | exactly: it *is* the ABI | C++ / assembly | medium to port, but it depends on dyld, libdispatch and libmalloc internals | APSL needs an owner decision before any copying (LANGUAGE_DECISIONS.md §2). Cannot be "silently rewritten" in NovaC; would be a C++ component under LD-003. |
| B. Extend libobjc2 (GNUstep) | MIT | no: it uses the GNUstep ABI and its own metadata sections. A Mach-O metadata reader must be added. | C / C++ / assembly | medium | Reusable with attribution. Its `objc_msgSend` and ARC entry points are close to Apple's. Darling's fork shows the approach is feasible but was not inspected for licence per file. |
| C. New runtime in NovaC | Quasar's own | written to the ABI documented by the metadata layout above | NovaC + module asm (trampolines) | large | Fits the project rule that emulator code is NovaC. Uses the loader and fixup code already written. The parts NovaC cannot express are `objc_msgSend`'s register-preserving trampoline, which the module-asm trampoline of `libraries/variadic.nc` already shows is possible, and unwinding (LD-004), which is needed by every option. |

What all options share:

- The loader must give the runtime each image's sections before
  initializers run. `loader/image.nc` already finds and refuses them, so
  the hook point exists.
- Toll-free bridging needs agreement between the runtime's class layout
  and `libraries/cf/base.nc`'s header. The CF header already puts `isa`
  at offset 0, matching an Objective-C object.
- Exceptions need LD-004 (unwinding) first.

## 4. Recommendation

**Option C, a NovaC runtime, built in stages, with libobjc2 (MIT) as the
reference for algorithms where its licence allows reuse with
attribution.**

- It keeps the emulator in one language, which is the project rule. The
  CoreFoundation code shows NovaC can implement object models, atomics
  and C ABIs.
- Apple's ABI is defined by the metadata the compiler emits. That
  metadata can be read with public tools (`llvm-objdump --objc-meta-data`,
  as in §1) without reading objc4's source.
- Option A brings APSL code and a C++ toolchain into the emulator, and
  needs an owner decision on the APSL first. Option B would need its
  metadata loader rewritten anyway, which is the larger part of C.

Stages (each with tests, as in the other phases):

1. Metadata reader: parse `class_t`, `class_ro_t`, method, ivar,
   protocol and category lists from loaded images. Unit tests on
   compiler-produced binaries.
2. Selector uniquing, class realization and `objc_msgSend` (normal and
   super) with a simple cache, `+load`, and the C runtime API above.
   Test: the `objc-class` program runs and exits 42.
3. `NSObject`, ARC entry points, autorelease pools, weak references.
   Test: ARC programs with retain cycles and weak references.
4. Blocks.
5. Foundation classes over the existing CF types, with toll-free
   bridging.
6. Exceptions, after LD-004.

## 5. Not decided here

- Whether Swift programs are in scope. They need the Swift runtime as well
  (API_COMPATIBILITY_MATRIX.md).
- Unwinding (LD-004).

## 6. Schedule

The milestones given for this project put SDK work (Phase 7) and
validation (Phase 8) before integration. Phase 6 asks for an investigation
of the Objective-C requirements, which this file is. Stage 1 above is the
first implementation step after Phase 8.

## 7. Implementation plan (2026-12-19)

The plan carries out §4's recommendation (a NovaC runtime, built in
stages). It adds what was checked again before planning, the decisions
the stages need, and milestones O1–O7 with their tests. The milestones
are done in order; each ends with tests and a verification record, as in
the other phases.

### 7.1 Checked again before planning

clang 18 (Debian 13), x86_64, `-target x86_64-apple-macos10.13`, `macos11`
and `macos14`, on two probe programs: a class hierarchy with a category, a
protocol, `super` calls, `+load` and a property; and an ARC program with
strong and weak properties, a `__weak` variable, a block,
`@autoreleasepool` and `@synchronized`.

- **Sections:** as in §1, plus `__objc_ivar`, `__objc_superrefs`,
  `__objc_protolist`, `__objc_nlclslist` and `__objc_catlist`.
- **Method lists:** absolute (entry size 24) for all three targets.
  clang 18 did not emit relative method lists for x86_64. Binaries from
  other compilers may contain them, so the reader must accept both; its
  tests for relative lists use fixtures built by hand.
- **Imports of the class program:** `_objc_msgSend`,
  `_objc_msgSendSuper2`, `__objc_empty_cache`, and the classes it does not
  define (`_OBJC_CLASS_$_Root`, `_OBJC_METACLASS_$_Root`).
- **Imports of the ARC program:**
  - `_objc_alloc` (10.13), or `_objc_alloc_init` (11 and 14);
  - `_objc_retain`, `_objc_release`, `_objc_autoreleaseReturnValue`,
    `_objc_storeStrong`;
  - `_objc_initWeak`, `_objc_storeWeak`, `_objc_loadWeakRetained`,
    `_objc_destroyWeak`;
  - `_objc_getProperty`, `_objc_setProperty_atomic`;
  - `_objc_autoreleasePoolPush`, `_objc_autoreleasePoolPop`;
  - `_objc_retainBlock`, `__NSConcreteStackBlock`;
  - `_objc_sync_enter`, `_objc_sync_exit`.
- **`@synchronized` also imports `__Unwind_Resume` and
  `___objc_personality_v0`**, for the cleanup that releases the lock if an
  exception passes. So a program that never throws still needs both
  symbols to load. This matters for the order of the milestones (OD-7).

### 7.2 Decisions

**OD-1. Language.**
- **Choice:** NovaC, in a new directory `quasar/emulator/objc/`, with
  module-level assembly for the dispatch trampolines. This is how
  `libraries/variadic.nc` already writes its register-preserving entry
  points.
- **Not C, C++ or Objective-C**, so LD-003 needs no exception to the
  NovaC rule. If a milestone finds something NovaC cannot express, it is
  recorded in LANGUAGE_DECISIONS.md before any other language is used.

**OD-2. Sources.**
- **Used:** the metadata as the compiler emits it, read with
  `llvm-objdump --objc-meta-data` (§1, §7.1); LLVM's own sources
  (Apache-2.0 with the LLVM exception) for the layouts clang writes and
  for the block ABI notes; Apple's public runtime and Foundation
  documentation.
- **Not used:** objc4 (APSL-2.0) or any other Apple source, unless the
  owner decides on the APSL first (INTEGRATION.md §4).
- **libobjc2 (MIT):** may be read for algorithms. No code is copied
  unless the licence of that file has been checked and its notice is
  kept, as for the protocol XML in `desktop/wayland/`.

**OD-3. Where a class's runtime state lives.**
- **Options:**
  1. replace the class's `data` pointer with a runtime structure, as
     objc4 does;
  2. a side table from class address to state;
  3. the class's two `cache` words, which the compiler fills with
     `__objc_empty_cache` and 0 and which only the runtime reads.
- **Choice:** (3). The `cache` words point to the runtime's state for the
  class: its realized method table, method cache, flags and
  `+initialize` state. `data` keeps pointing to the compiler's read-only
  data. The state is found in one load, with no lock, and the guest's
  metadata is left as compiled.
- **Against (1):** the guest's own pages would be rewritten, and every
  reader would need to tell both forms apart. **Against (2):** a lookup
  on every message.

**OD-4. An object's header and reference counts.**
- **Options:**
  1. a packed ("non-pointer") `isa` with an inline count, as objc4 on
     macOS;
  2. a hidden word before each object;
  3. side tables keyed by object address, in stripes, each with its own
     lock.
- **Choice:** (3). `isa` is a plain class pointer. A side-table entry
  holds the extra retain count and the flags *weakly referenced*, *has
  associated objects* and *deallocating*. Objects that never had an extra
  retain have no entry.
- **Why:** it works for every object, including those that a guest
  allocates itself and then gives a class (`object_setClass` on its own
  memory, which (2) would break). Code that reads `isa` directly gets a
  real class (which (1) would break).
- **CoreFoundation objects** keep their own count at offset 12
  (FRAMEWORKS.md §2). Their classes are marked as bridged (OD-8), and
  `retain` and `release` go to `CFRetain` and `CFRelease`.
- **Cost:** a hashed lookup and a lock on retain and release. Measured
  in O3 (§7.5): 42–77 ns per retain and release pair, which is slow
  next to a message (2–4 ns) but scales across threads. A faster form
  ((2) for the objects Quasar allocates, with the side table kept for
  the rest) is left for when a real program shows the need.

**OD-5. Dispatch.**
- `objc_msgSend` and its variants are assembly. They:
  1. return zeros for a nil receiver (`rax`, `rdx`, `xmm0` and `xmm1`);
  2. load the class from `isa`, and its state from `cache` (OD-3);
  3. look the selector up in the class's cache;
  4. on a hit, jump to the method with every argument register as it
     came;
  5. on a miss, save every argument register (including `xmm0`–`xmm7`
     and `rax`), call the NovaC slow path, restore them and jump.
- **The slow path:** `+initialize` first; then the method tables of the
  class and its superclasses; then `+resolveInstanceMethod:` or
  `+resolveClassMethod:`; then forwarding (OD-9). It fills the cache.
- **Thread safety:** a cache is never changed in place. It is replaced
  by a larger copy, published with one atomic store, and the old copy is
  kept until the process ends (bounded by the number of times caches
  grow). Readers take no lock.
  - As implemented (§7.5, O2b): a table also takes new entries in place,
    each written implementation first and selector last, into a bucket
    that was empty; nothing in a table is ever changed or removed. Only
    growing and emptying replace a table.
- **The order of work:** O2 first writes steps 1, 2 and 5 only, with a
  hash table looked up in NovaC. The assembly cache probe (steps 3 and 4)
  comes when O2's tests pass, and is measured against that first
  version.
- **Variants:** `objc_msgSend`, `objc_msgSendSuper`,
  `objc_msgSendSuper2`, the `_stret` forms of all three, `objc_msgSend_fpret`
  and `objc_msgSend_fp2ret` (x86_64 `long double` and its complex form).

**OD-6. Tagged pointers.** None. Quasar's Foundation (O5) never makes
them, and the dispatch treats every non-nil receiver as an object
pointer. A program that builds tagged pointers by hand is out of scope.

**OD-7. Exceptions before unwinding exists (LD-004).**
- `objc_exception_throw` prints the uncaught-exception message macOS
  prints (`*** Terminating app due to uncaught exception '<name>',
  reason: '<reason>'`) and stops the program with SIGABRT (status 134).
- `__Unwind_Resume` and `___objc_personality_v0` are provided. They are
  reached only while an exception unwinds, which cannot happen yet. If
  either is reached, it stops the program with a message that names
  LD-004.
- So programs that use `@synchronized` or `@try` load and run while
  nothing is thrown. Throwing ends the program, as an uncaught exception
  does on macOS.
- `@catch` that works needs an unwinder. That is O6 and its own decision
  (§7.4).
- As implemented (§7.5, O6): exceptions unwind to a `@catch`; one that
  no `@catch` takes still ends the program as above, before any
  `@finally` runs (no handler was found, as on macOS).

**OD-8. Libraries and install names.**
- `/usr/lib/libobjc.A.dylib` is served by Quasar, like libSystem
  (`loader/libsystem.nc`). Its exports are the runtime's functions and
  the classes `NSObject` (O3), with their `_OBJC_CLASS_$_` and
  `_OBJC_METACLASS_$_` symbols.
- The block entry points (`_Block_copy`, `_Block_release`,
  `_Block_object_assign`, `_Block_object_dispose`, `_NSConcrete*Block`)
  join the libSystem subset, where macOS has them.
- Foundation's classes (O5) are exported by Quasar's Foundation, which
  already re-exports CoreFoundation.
- The SDK gains `libobjc.tbd` and its own headers: `objc/objc.h`,
  `objc/runtime.h`, `objc/message.h`, `objc/NSObject.h` and `Block.h`
  (O2–O4), then Foundation's class headers (O5). They are written from
  the public documentation. No Apple header is copied. `quasar-cc`
  accepts `.m` files.

**OD-9. Unknown selectors.** When nothing handles a message, Quasar
prints what macOS prints (`-[Class selector]: unrecognized selector sent
to instance 0x...`) and treats it as an uncaught exception (OD-7). Full
forwarding (`forwardInvocation:`) needs `NSInvocation` and method
signatures. It comes with O5; `forwardingTargetForSelector:` comes in O3.
- As implemented (§7.5, O5): with Foundation loaded, a message nothing
  implements goes from the slow path to `_objc_msgForward` (or
  `_objc_msgForward_stret`), which asks `-methodSignatureForSelector:`
  and sends `-forwardInvocation:`; without a signature, the stop above.

**OD-10. Not planned.**
- Swift (its runtime is separate; §5).
- Garbage-collected images (the image-info flag is refused with
  status 5).
- 32-bit and arm64 code (CPU_AND_MEMORY.md).
- Tagged pointers (OD-6).
- Loading another image's classes at run time with `dlopen`, which the
  loader does not support yet.

### 7.3 Milestones

| Milestone | Content | Tests that prove it |
|---|---|---|
| O1 Metadata reader | `macho/objc.nc`, pure: image info, class lists, `class_t`, `class_ro_t`, method lists (absolute and relative), ivars, properties, protocols, categories, selector and class references, `+load` lists. Every pointer is checked against the image's segments. `quasar inspect --objc` prints what it read. The loader still refuses (status 5). | Unit tests on objects compiled from probe programs, compared with `llvm-objdump --objc-meta-data`. Relative method lists from fixtures built by hand. Malformed metadata gives status 7 and never crashes: the mutation run of VALIDATION.md extended to the new sections, with memcheck. |
| O2 Classes and messages | `objc/`: selector table; class registry; realization (superclasses across images, metaclasses, method tables with categories attached, ivar offsets slid for superclasses of other sizes); protocols; `+load` in order; `+initialize` on the first message, once, thread-safe; `objc_msgSend` and its variants (OD-5); the C runtime API of §2.3 except what needs NSObject; `libobjc.A.dylib` served (OD-8); `__Unwind_Resume`, the personality and `objc_exception_throw` as in OD-7; the loader registers each image's metadata before its initializers. | `objc-class` runs and exits 42 (today: refused). Programs with inheritance, categories, `super`, class methods, protocols, `+load` and `+initialize` order, ivar sliding, structure and `double` returns (`_stret`, `_fpret`), many arguments in registers and on the stack, nil receivers. Messaging from 4 threads at once. Unknown selectors give macOS's message. C runtime API tests (`class_addMethod`, `method_exchangeImplementations`, `objc_allocateClassPair`). |
| O3 NSObject and memory | `NSObject` (class and protocol methods); `alloc`, `init`, `new`, `dealloc`, `retain`, `release`, `autorelease`, `retainCount`; side tables (OD-4); ARC entry points (§7.1 and `objc_opt_*`, `objc_retainAutoreleasedReturnValue`, `objc_claimAutoreleasedReturnValue`); weak references; per-thread autorelease pools; associated objects; `objc_sync_enter`/`exit`; `objc_getProperty` and `objc_setProperty_*`; `forwardingTargetForSelector:`. | ARC programs from C sources compiled with `-fobjc-arc` for 10.13, 11 and 14: retain cycles broken by weak references, weak variables cleared on dealloc, `dealloc` order, autorelease pools nested and per thread, `@synchronized` from 4 threads, associated objects released with their owner. memcheck finds no leak in them. Measurements of message and retain/release costs, recorded. |
| O4 Blocks | The block runtime (clang's Block ABI): stack, global and heap blocks; copy and dispose helpers; `__block` variables; blocks as objects (`retain`, `release`, `copy` messages). | Programs with blocks that capture scalars, objects (strong and weak) and `__block` variables, copied, stored and called after their frame returns, under ARC and manual counting. |
| O5 Foundation classes | `NSString` (with `@"..."` constants over `CFSTR`), `NSMutableString`, `NSNumber`, `NSArray`, `NSDictionary`, `NSData` and their mutable forms, as classes over the CF types with toll-free bridging both ways; `NSAutoreleasePool`; `description` and `NSLog` with `%@`; fast enumeration; `NSException` and `@throw` (uncaught, OD-7); `NSMethodSignature`, `NSInvocation` and `forwardInvocation:`. | The CF tests of FRAMEWORKS.md repeated through the classes; bridged objects passed both ways (`CFArrayGetCount` on an `NSArray`, `count` on a `CFArrayRef`); `for ... in`; literals (`@[]`, `@{}`, `@42`); a forwarding proxy; an uncaught `@throw` prints macOS's message. |
| O6 Exceptions | `@try`, `@catch`, `@finally` and C++-style cleanups through the guest's `__unwind_info` and `__eh_frame`. Starts with LD-004's decision (§7.4). | Throw and catch across frames, `@finally`, rethrow, an exception crossing `@synchronized` (the lock is released), an uncaught one still ending as in OD-7. |
| O7 Validation and SDK | The SDK's headers and `libobjc.tbd`, Objective-C samples, `quasar-cc` with `.m`; COMPATIBILITY_REPORT.md and API_COMPATIBILITY_MATRIX.md updated; a test bundle written in Objective-C added to the image test. | The SDK builds the samples, and they run. The image test starts the Objective-C bundle from the launcher. The report says which Objective-C programs run and which do not. |

After O7, Quasar still runs no general macOS application. AppKit's classes
and a window system bridge are the next stage (§6 of
COMPATIBILITY_REPORT.md lists the rest), and no claim is made before an
application runs and is tested.

### 7.4 Owner and later decisions

- **LD-004, the unwinder (before O6).** Options: LLVM's libunwind
  (C++, Apache-2.0 with the LLVM exception), built for the host and
  driven over the guest's tables, which needs an exception to the NovaC
  rule; or an unwinder in NovaC that reads `__unwind_info` compact
  encodings and DWARF CFI from `__eh_frame`. Recommendation for then: the
  NovaC unwinder, because the guest's tables are Mach-O and the parsing
  code is close to `macho/`. The decision is taken when O6 starts, after
  a prototype shows the size of the DWARF part.
  - Decided (2026-12-19): the NovaC unwinder (LANGUAGE_DECISIONS.md
    LD-004); the DWARF part is about 300 lines.
- **APSL (OD-2).** Not needed for this plan. If the owner accepts the
  APSL later, objc4's behaviour could be compared directly; until then
  it is not read.

### 7.5 Progress

**O1, the metadata reader: done (2026-12-19).**
- `macho/objc.nc` reads, from a linked x86_64 image: the image info; the
  list sections (`__objc_classlist`, `catlist`, `protolist`, `selrefs`,
  `classrefs`, `superrefs`, `nlclslist`, `nlcatlist`, `protorefs`) in any
  segment; `class_t` (with Swift's data-pointer bits), `class_ro_t`,
  method lists (absolute, and relative with the name through a selector
  reference), ivar lists (with the offset variable's value), property
  lists, protocol lists, `category_t` (with class properties when the
  image info says so) and `protocol_t` (extended types and class
  properties when its size covers them).
- Pointer fields are read through the image's fixups (`fixups.each`, new:
  either encoding): a rebase gives its target, a bind the imported
  symbol. So a superclass in another image shows as, for example,
  `NSObject (imported from /usr/lib/libobjc.A.dylib)`.
- Every address must lie in a segment's file bytes, every string must
  end there, and every list must fit; nothing is followed recursively.
  A problem is an error of kind Invalid with what and where. The 32-bit
  runtime's `__OBJC` segment and method lists carrying a loaded image's
  flags are Unsupported.
- `quasar inspect --objc` prints it; without `--objc`, `inspect` notes
  that metadata is present. The loader still refuses these programs
  (status 5) until O2.
- **Tests:** `test_objc` 52 (a synthetic image and 17 damaged variants);
  `tests/objc/run.sh` 246 (`make objc-test`, part of `make test`), on
  programs built for 10.13, 11 and 14 with both fixup encodings, an ARC
  program, a root class, a dylib and an assembly class with a relative
  method list; against `/bin/true` and `/bin/false` in place of `quasar`
  it failed 217 and 233 checks. The rest of the emulator's suite passed.
  The validation's robustness run now includes these fixtures and
  `inspect --objc`: 32 fixtures × 30 mutants, 3840 runs, all with a
  defined status; `inspect --objc` reported a problem in 557 mutants
  (`inspect` alone in 274). memcheck: 133 runs, no error.
- **Found while testing:** llvm-objdump 18 does not follow chained fixups
  in `--objc-meta-data` and does not decode protocols, so the comparison
  with it uses dyld-info images and leaves protocols out; protocols are
  checked against the source instead.
- **Not done in O1:** reading the metadata from a mapped image after its
  fixups (O2 decides whether the runtime uses these readers on memory or
  the layouts only); `__objc_catlist2`; the shared cache's forms (direct
  selectors, preoptimized lists), which do not occur in files.

**O2, classes and messages: done (2026-12-19).** First the runtime with
the NovaC slow path only (O2a, below), then the assembly method cache and
the SDK (O2b, after it).
- `objc/` (NovaC; the message senders are module assembly, LD-003):
  - `classes.nc`: the tables, under one lock. A selector is the address
    of the first copy of its name seen. A class's runtime state is a
    host structure that its two cache words point to (OD-3): method table
    (categories' methods override the class's), lookup cache, flags,
    sizes, protocols, `+initialize` state. Every method-table change
    empties every cache.
  - `images.nc`: registration of one image. Its metadata is first read in
    full with the O1 reader, so damaged metadata stops the load with
    status 7, and garbage-collected or Swift images with status 5. Then
    in memory: selector references uniqued in place, protocols
    registered, classes realized (superclass first, also across images;
    metaclasses), ivar offsets slid when a superclass from another image
    has grown (a superclass must be a registered class or one the image
    lists; a class listed only in `__objc_nlclslist`, as a static
    start-up shim's `__ARCLite__` is, is realized and registered like
    the others: REAL_APPLICATIONS.md R3), categories attached, `+load` methods queued (classes in
    `__objc_nlclslist` order, each after its superclass, then categories).
  - `dispatch.nc`: `objc_msgSend`, `_stret`, `_fpret`, `_fp2ret`,
    `objc_msgSendSuper`, `objc_msgSendSuper2` and their `_stret` forms
    (OD-5 steps 1, 2 and 5: every argument register saved, the NovaC slow
    path called). The slow path: `+initialize` (once, superclasses first,
    other threads wait on a condition variable, the initializing thread
    goes on), the method tables through the cache,
    `+resolveInstanceMethod:` and `+resolveClassMethod:`, then the
    unknown-selector stop of OD-9. `objc_exception_throw`,
    `__objc_personality_v0` and `_Unwind_Resume` stop the program as OD-7
    says.
  - `api.nc`: 49 functions of `<objc/runtime.h>`: selectors, class and
    object queries, `class_createInstance`, adding, replacing and
    exchanging methods, `class_copyMethodList`, the class list,
    protocols, ivars, `objc_allocateClassPair`, `class_addIvar`,
    `objc_registerClassPair`, `objc_disposeClassPair`.
  - `libobjc.nc`: the 58 symbols of `/usr/lib/libobjc.A.dylib`, which the
    loader serves like libSystem (`quasar deps` shows "Quasar's
    Objective-C runtime"). `_Unwind_Resume` joined the libSystem subset
    (245 names).
- The loader accepts `__objc_*` sections, registers each image after its
  fixups and before its protections (dependencies first), and runs an
  image's `+load` methods before its initializers. The old runtime's
  `__OBJC` segment and Swift sections are still refused.
- **Tests:** `test_objcrt` 54 (the tables and the C functions in host
  memory); `tests/objc/runtime.sh` 34 (`make objc-runtime-test`, part of
  `make test`): inheritance, categories (adding and replacing), `super`,
  class methods, protocols, nil receivers, `+load` and `+initialize`
  order, returns in every register class and in memory with their super
  forms, 10 integer and 10 floating-point arguments, a structure on the
  stack, a variadic method, the C functions (including resolution and a
  class made at run time), 4 threads messaging while one adds methods,
  ivar sliding across a dylib, unknown selectors to an instance and to a
  class (macOS's two lines, status 134), `@throw` (134), an `objc_alloc`
  import refused (5), damaged, garbage-collected and Swift images (7, 5,
  5), and a superclass that is not a class (5); both fixup encodings, and macOS 10.13 and 14 builds. The
  programs make objects with `class_createInstance`: there is no
  `NSObject` yet. `objc-class` now runs and exits 42. Against `/bin/true`
  and `/bin/false` the runtime tests failed all of their checks (33
  of 33 for both; 34 of 34 for `/bin/true` after the superclass check was
  added). Three mutants of the
  runtime were caught: no ivar sliding (2 failures), no waiting for
  another thread's `+initialize` and no superclass-first `+load` (9).
  The suite passed with an `-O0` build too.
- **Found while testing:** the first `sel_registerName` before the
  tables existed was not recorded (found by `test_objcrt`, fixed);
  `class_replaceMethod` changed an existing method's type encoding,
  which macOS keeps (fixed). Quasar's `printf("%p", NULL)` prints
  `(nil)` (glibc's form) where macOS prints `0x0`: a libSystem
  difference, not fixed here.
- **Left for later:** `+load` of classes in images that dlopen loads
  (Quasar has no dlopen); `class_copyMethodList` and `objc_copyClassList`
  give the tables' order, not the compiled one.

**O2b: the method cache and the SDK (2026-12-19).**
- **The cache (OD-5 steps 3 and 4).** Each class's runtime block starts
  with a pointer to its cache: `{mask, count, buckets}`, 16-byte buckets
  `{selector, implementation}`, probed forward from
  `(selector >> 3) & mask` to the first empty bucket; the last bucket is
  always empty, so a probe ends without wrapping. Every message sender
  probes it in assembly with `r10` and `r11` only (no register the
  caller passes is touched) and jumps to the implementation on a hit; a
  class without Quasar's tag, or a miss, takes the slow path as before.
  - Tables are only added to, implementation before selector; a full one
    is copied into one twice its size and published with one release
    store. A method-table change publishes a shared empty table. Old
    tables are kept until the process ends (bounded by the number of
    grows and flushes).
  - The slow path fills a cache only when the receiver's class is
    initialized, so a hit never runs a method before `+initialize` has
    finished on another thread.
- **Measured** (`make objc-bench BASE=...`, `tests/objc/bench.sh`, 2×10⁷
  calls each, three runs, 4-core host, nanoseconds per call):

  | | slow path only (O2a) | with the cache |
  |---|---|---|
  | C call through a function pointer | 1.6–1.8 | 1.6–1.7 |
  | instance message | 20.6–23.7 | 2.0–2.6 |
  | class message | 19.3–23.1 | 2.1–2.2 |
  | message whose method sends to `super` | 41.9–50.6 | 4.5–5.0 |
  | 4 threads at once, wall time per message per thread | 422–524 | 3.1–4.5 |

  The slow path takes the runtime's lock on every message, so threads
  queue on it; with the cache they do not take it.
- **SDK (OD-8).** `quasar sdk` lists libobjc (58 symbols) and writes its
  stub at `usr/lib/libobjc.A.tbd` and `usr/lib/libobjc.tbd` (`-lobjc`).
  New headers `objc/objc.h`, `objc/runtime.h` and `objc/message.h`,
  written from the public documentation, declare only what libobjc
  provides. `quasar-cc` builds `.m` files; `samples/objc/zoo.m` is the
  sample.
- **Tests:** `test_objcrt` 60 (the cache: no fill on request, emptied by a
  change, 40 selectors through growth, every entry found in the published
  table); `tests/objc/runtime.sh` 34, with the threads program now
  sending to its class from its `+initialize` and checking that other
  threads see no method before it finishes; `tests/sdk/run.sh` 105 (the
  libobjc stubs, the three headers as C11, C++17 and Objective-C, every
  declaration provided, `zoo.m` at -O0 and -O2, linking without `-lobjc`
  and an `objc_alloc` import refused). Two more mutants were caught:
  filling the cache during `+initialize` (7 failures, all in the threads
  program) and not emptying caches on a method change (`capi` twice,
  `test_objcrt` 9).

**O3, NSObject and memory management: done (2026-12-19).**
- `objc/` (NovaC):
  - `memory.nc`: the side tables of OD-4 (64 stripes, each lock on its
    own cache line; an entry stays from an object's first retain until
    it is freed), weak references (referent → slots, cleared when the
    referent is destroyed; a weak load of a deallocating object gives
    nil), associated objects with their five policies, per-thread
    autorelease pools (a stack with boundaries, drained when a guest
    thread ends), recursive `@synchronized` locks, the striped locks of
    atomic properties, and a count of live objects.
  - `nsobject.nc`: the root class `NSObject`, its metaclass and the
    `NSObject` protocol in Quasar's memory, exported as
    `_OBJC_CLASS_$_NSObject` and `_OBJC_METACLASS_$_NSObject`; the class
    `Protocol` (a protocol's isa is now that class, as on macOS, so ARC
    can retain one); 16 class and 27 instance methods (listed in the
    file), with `.cxx_construct` run root first and `.cxx_destruct` leaf
    first. No `-description` until NSString (O5).
  - `arc.nc`: the ARC and runtime entry points, 43 functions:
    `objc_retain`, `release`, `autorelease` and their return-value forms,
    `objc_storeStrong`, the weak functions, `objc_alloc`,
    `objc_allocWithZone`, `objc_alloc_init`, `objc_opt_new`, `self`,
    `class`, `isKindOfClass`, `respondsToSelector`, `objc_getProperty`,
    the `objc_setProperty` forms, `objc_copyStruct`, associations,
    `objc_sync_enter`/`exit`, `objc_autoreleasePoolPush`/`Pop`,
    `objc_constructInstance`, `objc_destructInstance`, `object_getIvar`
    and `object_setIvar`. Classes that keep NSObject's `retain` and
    `release` take a path that sends no message.
  - `dispatch.nc`: `forwardingTargetForSelector:` (the new receiver is
    written where the sender saved the old one; 16 hops at most), then
    `doesNotRecognizeSelector:`, then the stop of OD-9.
  - A weak reference to an object being deallocated, or to one whose
    class overrides `retain` and answers NO to `allowsWeakReference`,
    stops the program with macOS's message (as on macOS, a class that
    keeps NSObject's `retain` is not asked).
- libobjc now has 103 symbols. The SDK gains `objc/NSObject.h` and
  `objc/objc-sync.h`, associations and two weak functions in
  `objc/runtime.h`, and the sample `samples/objc/shelter.m` (ARC).
- **Measured** (`make objc-bench`, `programs/bench-rr.m`, 2×10⁶
  operations, three runs, nanoseconds per operation):

  | | first build | locks padded, entries kept |
  |---|---|---|
  | `objc_retain` + `objc_release` | 58–77 | 42–71 |
  | `retain` + `release` messages | 53–76 | 43–73 |
  | `alloc` + `init` + `release` | 146–231 | 168–229 |
  | `retain` + `autorelease`, then the pool popped | 71–122 | 96–126 |
  | weak store + load | 154–231 | 186–209 |
  | 4 threads, `objc_retain` + `objc_release`, wall time per pair per thread | 404–1246 | 68–74 |

  The first build's stripe locks shared cache lines (16 to a line) and
  every pair inserted and removed a table entry; padding the locks fixed
  the scaling. A pair still costs a hashed lookup and a lock (OD-4), so
  memory management is about 20 times the cost of a message; messages
  were unchanged (2.5–3.5 ns on this run).
- **Tests:** `test_objcrt` 94 (retain counts, deallocating once, weak
  slots cleared, associations replaced and removed, pools nested and
  popped twice, recursive locks, the live count);
  `tests/objc/runtime.sh` 41:
  - `arc.m` with `-fobjc-arc` for 10.13, 11 and 14 (and with chained
    fixups): a retain cycle broken by a weak property, two weak variables
    cleared on dealloc, `dealloc` order (subclass, then superclass, then
    the ivars), nested pools, pools in 4 threads and threads with no pool
    (drained when they end), `@synchronized` (nested) from 4 threads
    reaching 80000, `objc_sync_exit` without the lock (-1), associations
    with retain, copy and assign policies released with their owner,
    atomic, nonatomic and copy properties and an atomic structure written
    and read by 4 threads (never torn), `forwardingTargetForSelector:`,
    `respondsToSelector:`, `isKindOfClass:`, `isMemberOfClass:`,
    `isSubclassOfClass:`, `isEqual:`, `conformsToProtocol:`. Every
    object counts itself, and the count must return to 0 after each part.
  - `mrc.m` without ARC: `retainCount` through retains, releases and
    nested pools, `copy`, `performSelector:withObject:`,
    `methodForSelector:`, a class's `retainCount`, and a class overriding
    `retain` and `release` (the ARC entry points send them).
  - `weak.m`: weak references refused (status 134, macOS's message), and
    allowed to a class that answers NO but keeps NSObject's `retain`.
  - The `objc_alloc` program, refused in O2, now runs.

  `tests/sdk/run.sh` 115: the new headers as C11, C++17 and Objective-C,
  `shelter.m` with `-fobjc-arc` at -O0 and -O2, and a program using
  NSString refused at link time. Five mutants were caught by
  `runtime.sh`: weak references not cleared (4 failures), pools that
  release nothing (5), no drain at thread end (4), associations not
  released (4), `@synchronized` without its mutex (4). An atomic
  structure copied under one lock instead of two was caught while
  writing the tests (torn reads). The suite passed with an `-O0` build
  too.
- **Not as planned:** the plan asked for memcheck on the ARC programs.
  There is no valgrind in the build environment, and the guest runs
  inside Quasar's own process, so leaks are checked instead by the
  programs' own counts (every object counts itself, and each part
  checks the count returns to 0) and by the runtime's live count in
  `test_objcrt`.
- **Found while testing:** ARC retains what `objc_getProtocol` returns,
  and a protocol had no class (fixed with `Protocol`); the capi program
  now counts 6 classes (`NSObject` and `Protocol`).
- **Left for later:** `objc_retainAutoreleasedReturnValue` did not
  skip the pool as macOS's handshake does (done in O4, below); a custom
  `retainWeakReference` is sent outside the weak table's lock;
  `@synchronized` records are kept after their object is freed (a later
  object at the same address reuses the record); `+description` and
  `-description` wait for NSString (O5).

**O4, blocks: done (2026-12-19).**
- `objc/blocks.nc` (NovaC), from clang's documentation of the block ABI:
  `_Block_copy` (a stack block copied to the heap, its copy helper run;
  a heap block counted; a global block returned as is), `_Block_release`
  (the dispose helper and the memory with the last reference; weak
  references to the block cleared), the latching count in bits 1–15 of
  the flags, `__block` variables moved to the heap on the first copy
  (the stack copy's forwarding pointer then points there; the keep and
  destroy helpers run), `_Block_object_assign` and
  `_Block_object_dispose` for objects, blocks, `__block` variables and
  the caller forms, `_Block_signature`, `_Block_has_signature`,
  `_Block_use_stret`, `_Block_isDeallocating`, `_Block_tryRetain`, and
  libobjc's `objc_retainBlock`.
- Blocks are objects: `_NSConcreteStackBlock`, `_NSConcreteMallocBlock`
  and `_NSConcreteGlobalBlock` are the classes `__NSStackBlock__`,
  `__NSMallocBlock__` and `__NSGlobalBlock__` (subclasses of `NSBlock`, a
  subclass of `NSObject`). `copy`, `retain` and `release` go to the
  functions above (a stack block's `retain` returns it, as on macOS);
  `retainCount`, weak references and `isKindOfClass:` work.
- The libSystem subset has 257 names (the 12 block names); libobjc 104.
  The SDK gains `Block.h` (`Block_copy`, `Block_release`), and the
  `shelter.m` sample uses a block with a `__block` variable.
- **The return-value handover** (left from O3): macOS skips the
  autorelease of a returned object and the caller's retain when the
  caller's code shows it retains the result at once. Quasar reads no
  code: `objc_autoreleaseReturnValue` marks the object it autoreleases,
  and `objc_retainAutoreleasedReturnValue` (and `claim`) of that same
  object, while it is still the newest entry of the thread's pool, takes
  the entry back and skips the retain; `unsafeClaim` releases it. The
  effect is macOS's: an object returned this way dies when its last
  owner lets go, not when the pool is popped (the blocks test shows it:
  a weakly captured object is gone at once).
- **Tests:** `test_objcrt` 113 (heap copies counted and freed, global
  blocks untouched, a latched count, a `__block` variable moved, shared
  and released, the caller forms, the handover taken once and not after
  another autorelease); `tests/objc/runtime.sh` 46:
  - `blocks.m` with `-fobjc-arc` for 10.13, 11 and 14 (and chained
    fixups): counters and adders returned from functions and called
    after their frames are gone, a captured object kept by its block and
    released with it, a `__block` integer shared by two blocks and its
    frame, a `__block` object replaced from a block and one released with
    the last block, a weakly captured object, a block capturing a block,
    a global block, the three classes, a block in a `copy` property, a
    weak reference to a block cleared when it goes; every object counted
    back to 0.
  - `blocks-mrc.m` without ARC: `Block_copy` and `Block_release`,
    `retain`, `release` and `copy` sent to blocks, a heap block's
    `retainCount`, the copy and dispose helpers retaining and releasing a
    captured object, a stack block's `retain`, a global block's copy, and
    NULL.

  `tests/sdk/run.sh` 118 (`Block.h` as C11, C++17 and Objective-C, the
  sample's block). Six mutants were caught: no copy helper (5 failures),
  no forwarding pointer (4), no dispose helper (5), no handover (4), and
  `__block` variables never freed (4, after a test was added for it: the
  first run of that mutant passed every test). The suite passed with an
  `-O0` build too.
- **Left for later:** a weak load of a heap block races with its last
  release on another thread (the block's own count is checked without
  the weak table's lock); `_Block_extended_layout` and the layout
  strings are not read (the helpers do the work); `NSBlock`'s
  `-description` waits for NSString (O5; it now has
  `NSObject`'s).

**O5, Foundation's classes: done (2026-12-19).**
- **Bridging (OD-8):** every CoreFoundation type's class word is now a
  40-byte class slot (`libraries/cf/base.nc`), and Foundation makes each
  slot an Objective-C class: `__NSCFString` (a subclass of
  `NSMutableString`, a subclass of `NSString`), `__NSCFNumber` and
  `__NSCFBoolean` (under `NSNumber` and `NSValue`), `NSNull` (CFNull's
  slot), `__NSCFArray`, `__NSCFDictionary` and `__NSCFData` (under the
  mutable classes), and `__NSCFType` for the other CF types. So a CF
  object answers messages, and what the classes make is a CF object: the
  abstract classes' `+alloc` gives a placeholder that each initializer
  frees and replaces with a CF object. CF in turn takes Objective-C
  objects: CF's base has hooks (`retain`, `release`, `isEqual:`, `hash`,
  `description`, `retainCount`, and one before a CF object is freed),
  which `CFRetain`, `CFRelease`, `CFEqual`, `CFHash`, `CFCopyDescription`,
  `CFGetRetainCount`, the collections' callbacks, `%@` in formats and
  `CFShow` use for an object that is not CF's. `@"..."` constants are
  CF constant strings (`___CFConstantStringClassReference` is the string
  slot), so they are `NSString`s.
- **The classes** (`objc/fbase.nc`, `fstring.nc`, `fvalue.nc`,
  `fcollect.nc`, `fmethod.nc`, `fvarargs.nc`, `fclasses.nc`; NovaC, and
  module assembly for the variadic entry points): `NSString` and
  `NSMutableString` (making, comparing, searching, substrings, case,
  splitting and joining, replacing, formats, `UTF8String`, the
  mutators), `NSNumber` (every `numberWith...`, values, `compare:`,
  `objCType`), `NSNull`, `NSArray` and `NSMutableArray` (with
  subscripting, block enumeration, sorting by selector or block,
  enumerators), `NSDictionary` and `NSMutableDictionary`, `NSData` and
  `NSMutableData`, `NSEnumerator`, `NSException` (`raise`,
  `raise:format:`; uncaught ones print macOS's message, OD-7),
  `NSAutoreleasePool`, `NSMethodSignature` and `NSInvocation`, and
  `-description` (`<Name: 0x...>`), `-debugDescription`,
  `-methodSignatureForSelector:` and `-forwardInvocation:` on `NSObject`.
  The variadic methods (`stringWithFormat:`, `arrayWithObjects:`,
  `dictionaryWithObjectsAndKeys:`, `raise:format:` and four more) are
  assembly entry points that build a System V `va_list`, as
  `libraries/variadic.nc` does. Fast enumeration hands out batches in
  the caller's buffer; a mutable collection's count is its mutation
  word, and a change during `for ... in` raises `NSGenericException`
  through `objc_enumerationMutation`.
- **Forwarding** (`objc/fmethod.nc`, `objc/dispatch.nc`): signatures are
  parsed from type encodings (qualifiers, scalars, pointers, objects and
  blocks, bit-fields, arrays, structures and unions) with sizes,
  alignments and the System V class of each eightbyte. `-invoke` places
  the arguments as the ABI does (registers, then the stack; `char` and
  `short` extended) and calls `objc_msgSend`, or `objc_msgSend_stret`
  for a structure returned in memory, through a small assembly caller.
  The forwarding entry saves the sender's registers, reads the
  arguments out of them and the stack into an invocation, sends
  `-forwardInvocation:` and puts the return value back.
- **Exports:** Foundation 50 symbols (the 14 C functions, 16 classes
  and their metaclasses, 4 exception names); libobjc 106
  (`_objc_enumerationMutation`, `__objc_msgForward_stret`); 621 in all.
  The SDK gains Foundation's class headers (`NSObjCRuntime.h`,
  `NSString.h`, `NSValue.h`, `NSNull.h`, `NSEnumerator.h`, `NSArray.h`,
  `NSDictionary.h`, `NSData.h`, `NSException.h`, `NSAutoreleasePool.h`,
  `NSMethodSignature.h`, `NSInvocation.h`), included by
  `Foundation/Foundation.h` in Objective-C, where its functions take and
  return `NSString *`; `objc/NSObject.h` declares `-description`. The
  `library.m` sample uses them.
- **Tests:** `tests/objc/runtime.sh` 63:
  - `foundation.m` under ARC for 10.13, 11 and 14 (and chained fixups):
    strings, numbers, arrays, dictionaries and data through their
    classes and the literals, subscripting, `for ... in` over arrays
    (40 elements, more than one batch) and dictionaries, block
    enumeration with `stop`, sorting, `%@` and `-description` of
    collections and of a guest class, copies, `NSNull`, and bridging
    both ways (`CFArrayGetCount` on an `NSArray`, `addObject:` on a
    `CFMutableArrayRef`, `CFCopyDescription` of a guest object, a CF
    dictionary subscripted); every guest object counted back to 0.
  - `forward.m` under ARC: signatures from encodings, invocations built
    by hand (an integer method, a structure returned in memory, an
    object argument kept by `-retainArguments`), and a proxy forwarding
    integers, `char` and `short`, `double` and `float`, two small
    structures in registers, a mixed one, a large one both ways, eight
    integer and ten `double` arguments (the stack), an object; and a
    class forwarding a class method.
  - `foundation-errors.m` without ARC, each ending as macOS does:
    `@throw`, `raise:format:`, an index out of range, a mutation during
    `for ... in`, `nil` added, a mutation of an immutable array, a
    message without a signature, a bad type encoding, an invocation
    index out of range (status 134 each); `NSLog` with `%@`, and
    `NSAutoreleasePool` with `autorelease` and `retainCount`.

  `test_frameworks` 84 (the 50 Foundation symbols resolve; classes and
  names are data), `tests/sdk/run.sh` 136 (the class headers as
  Objective-C, an `@interface` for each exported class, `library.m` at
  `-O0` and `-O2`), `tests/cli/run.sh` 86. Seven mutants were caught:
  `float` and `double` classed as integers (2 failures), stack arguments
  read from the wrong place (2), forwarding without the `_stret` entry
  (2), `char` not extended (2), `-setArgument:atIndex:` not retaining
  once arguments are retained (2, after the test was changed to retain
  first: the first run of that mutant passed every test), no mutation
  word (1), class methods not replacing the shared bridged ones (4). The
  suite passed with an `-O0` build too.
- **Found while testing:** a class's own methods (`isEqual:` and `hash`
  of strings and numbers) were silently dropped when the shared bridged
  methods had been installed first; Foundation's definitions now
  replace.
- **Differences from macOS:** immutable and mutable objects share one
  class each (`__NSCFArray` for both, as CF-made arrays are on macOS),
  so `isKindOfClass:[NSMutableArray class]` is YES for an immutable
  array and messages name `__NSCFArray` where macOS often says
  `__NSArrayI` or `__NSArrayM`; mutating an immutable object raises, as
  on macOS. `%@` of a CF boolean formats as CF describes it (`true`),
  while `-description` of `@YES` is `1`. No tagged pointers (OD-6).
  `long double` arguments go in memory rather than on the x87 stack;
  messages to `super` are not forwarded; `-retainArguments` does not copy
  C strings or blocks. Exceptions could not be caught until O6 (below).

**O6, exceptions: done (2026-12-19).**
- **LD-004 decided:** an unwinder in NovaC (`objc/unwind.nc`), written from
  the public descriptions of the Itanium C++ ABI's exception handling and
  LSDA, DWARF call-frame information and Mach-O compact unwinding.
  - Guest frames: the loader registers each image's `__unwind_info` and
    `__eh_frame`. Compact encodings (RBP frames, frameless with an
    immediate or indirect stack size and the register permutation) are
    decoded directly; DWARF-mode entries and images without
    `__unwind_info` go to the CFI interpreter.
  - Host frames: `.eh_frame_hdr` through glibc's `_dl_find_object`, and
    the same CFI interpreter. Quasar is built with NovaC's new
    `-funwind-tables` (NovaC D-098), so an exception raised inside a
    Foundation method, or thrown by a block Foundation calls, unwinds
    through Quasar's own frames. The assembly of `objc_msgSend`'s slow
    path, the forwarding entries, `-invoke`'s caller and the variadic
    entry points carries `.cfi` directives.
  - Throwing: `objc_exception_throw`, `objc_exception_rethrow` and
    `_Unwind_Resume` are assembly entry points that record the caller's
    callee-saved registers, stack pointer and return address. Phase 1
    walks the frames and reads the LSDA of each frame whose personality
    is `___objc_personality_v0` (Quasar reads it itself; the function
    only exists to be referred to); a `@catch` matches by class and
    superclasses, `@catch (id)` and catch-alls take everything. Phase 2
    lands in each cleanup (`@finally`, ARC releases with
    `-fobjc-arc-exceptions`, `@synchronized`'s exit), which resumes, and
    then in the handler with the record in rax and the selector in edx.
    `objc_begin_catch`, `objc_end_catch` keep a per-thread stack of the
    exceptions being handled; `@throw;` rethrows the innermost.
  - No handler: the uncaught stop of OD-7, unchanged.
- **Unknown selectors** raise `NSInvalidArgumentException` when Foundation
  is loaded (a `@catch` can take it), after the line macOS logs; without
  Foundation they stop as before.
- **Exports:** libobjc 112 (`objc_begin_catch`, `objc_end_catch`,
  `objc_exception_rethrow`, `objc_terminate`, `objc_ehtype_vtable`,
  `OBJC_EHTYPE_id`); Foundation 51 (`OBJC_EHTYPE_$_NSException`); 628 in
  all. The SDK gains `objc/objc-exception.h`.
- **Tests:** `test_objcrt` 132 (LEB128, pointer encodings with a null
  that stays null, an RBP frame, a frameless frame with a permutation, a
  hand-built CIE and FDE inside and after the prologue, and Quasar's own
  functions found in its `.eh_frame`); `tests/objc/runtime.sh` 69:
  - `exceptions.m` (`-fobjc-arc -fobjc-exceptions -fobjc-arc-exceptions`,
    for 10.13, 11 and 14 and with chained fixups): `+raise:format:` five
    frames down, caught with the frames' ARC objects released; the first
    matching `@catch` (a subclass before its superclass), a subclass
    caught as its superclass, `@catch (id)` of a non-NSException object;
    `@finally` on both paths; `@throw;` with an inner `@finally`; a new
    exception thrown from a `@catch`; Foundation's index and mutation
    exceptions, an unknown selector, an exception thrown by a block that
    `enumerateObjectsUsingBlock:` calls and by a method reached through
    `-forwardInvocation:`; a `@synchronized` lock released (another thread
    takes it); 800 exceptions on four threads; every object back to 0.
  - `foundation-errors.m`: an exception only a `@finally` sees and one no
    `@catch` takes end as uncaught (status 134).
  - `throw.m` (O2): `@throw` with nothing to catch it still ends as
    before.

  The whole suite passed, also built at `-O0`. Eight mutants were caught:
  a null type pointer made relative (5 failures), an RBP frame's stack
  pointer off by 8 (4), a wrong permutation digit (3 in `test_objcrt`),
  cleanups never landed in (4), no superclass matching (4, after a test
  for it was added: the first run of that mutant passed), a wrong handler
  selector (4), a CFA offset off by 8 (4), and Quasar built without
  `-funwind-tables` (4).
- **Differences from macOS:** NovaC frames between a throw and the
  `@catch` are discarded without cleanup (NovaC has none, D-015): a lock
  Quasar's own code held while calling guest code, or a class whose
  `+initialize` threw, stays as it was. No `NSSetUncaughtExceptionHandler`
  or `objc_setUncaughtExceptionHandler`. C++ exceptions are not served.
  DWARF expressions in CFI (`DW_CFA_def_cfa_expression` and the like) end
  the walk, which then counts as uncaught.
- **Fixed in F4 (2026-12-21): caught exceptions leaked.** Every exception
  that a `@catch` handled stayed alive, with its reason: Foundation threw
  its own exceptions at +1 and nothing released them, and the throw
  record did not own the object. Found by Foundation's leak check (FOUNDATION.md
  §4), which counts CoreFoundation objects; `exceptions.m`'s "every
  object back to 0" counted only the program's own. Now the record keeps a
  reference from `objc_exception_throw` to `objc_end_catch` (a
  rethrow keeps the same record), and Foundation throws an autoreleased
  exception, like one made with `+exceptionWithName:reason:userInfo:`. The leak check gains a
  round with every kind of throw (made, allocated, `+raise:format:`, a
  string, a rethrow and Foundation's own); live objects no longer grow
  with the rounds.

**O7, validation and SDK: done (2026-12-19).**
- **SDK:** the headers (`objc/*.h` with `objc/objc-exception.h`,
  `Block.h`, `Foundation/NS*.h`) and `libobjc.tbd` were finished in
  O2–O6; `quasar-cc` builds `.m` files. A new sample, `tasks.m`, shows
  exceptions (SDK.md §5). `tests/sdk` (145) builds and runs `zoo.m`,
  `shelter.m`, `library.m` and `tasks.m` at -O0 and -O2 and refuses
  `@try` with `-fno-objc-exceptions` and `tasks.m` linked without
  `-framework Foundation`.
  - Finding: with `-fobjc-arc`, clang's Darwin driver adds `-framework
    Foundation -lobjc` to the link by itself (as on macOS), so that
    negative case is built without ARC.
- **Negative case added:** `missing.m` uses NSDate and NSFileManager,
  links against a stand-in Foundation that has them, and is refused at
  load with status 5: `2 symbols are not available:
  _OBJC_CLASS_$_NSDate, _OBJC_CLASS_$_NSFileManager`
  (`tests/objc/runtime.sh`, 70). Since FOUNDATION.md F2a provides
  NSDate, the case uses NSXMLDocument and NSUserNotification, which the
  plan leaves out.
- **Image test:** `tests/image/notes.m` is built with the packaged SDK
  into `Notes.app` on the test disk. In the booted image, `quasar list`
  shows it and `quasar open` runs it; in the desktop session QuasarOS
  Launcher starts it in foot under its app ID and it writes its report
  to the user's home (IMAGE.md §5). One run of
  `scripts/image-in-chroot.sh` with packages built from this tree (before
  `missing.m` was added): boot 1 161 and boot 2 165 guest checks passed
  (the eight new ones in each), 49 host-side checks passed, two builds
  identical. The screen dump of the session shows the Notes window with
  the program's output.
- **Report:** COMPATIBILITY_REPORT.md §2a lists which Objective-C
  programs run, which stop as on macOS and which are refused, each with
  its test, and what has not been tried. API_COMPATIBILITY_MATRIX.md
  points to it.
- **Full suite** (`make test`) passed after these changes: unit tests,
  CLI 86, objc 246, runtime 70, run 54, apps 35, framework 17, SDK 145,
  install 25.
- **Not done (planned):** AppKit's classes, the rest of Foundation
  (NSDate, NSURL, NSError, NSFileManager, run loops), C++ and
  Objective-C++, `NSSetUncaughtExceptionHandler`. No application
  distributed for macOS has been run.

**After O7: functions real binaries import (2026-12-31, REAL_APPLICATIONS.md
R2).** The binaries surveyed in R1 import five libobjc functions the
runtime lacked, without weak linking. Four of them are documented by Apple
and now provided (libobjc 117 symbols, declared in `<objc/runtime.h>`):
`protocol_getMethodDescription` (the required or optional, instance or
class list of the protocol; Quasar's choice where the documentation is
silent: the protocols it incorporates are searched too, depth first),
`objc_copyClassNamesForImage` (the classes registered from the image whose
path the loader used, NULL and 0 for any other path),
`class_getIvarLayout` (the layout the compiler recorded in `class_ro_t`,
NULL for a class made at run time) and `object_getIndexedIvars` (the first
pointer-aligned address after the instance's ivars). The fifth,
`objc_initializeClassPair`, has no public documentation: it is exported
so that binaries importing it load, and calling it prints that Quasar does
not provide it and exits with status 5. Three more are imported weakly
(`class_addProperty`, `objc_readClassPair`, `property_copyAttributeList`)
and stay absent, bound to 0 as weak imports are. Tests:
`tests/objc/programs/r2.m` (runtime.sh, both fixup encodings).
