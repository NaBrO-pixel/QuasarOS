# Objective-C runtime: requirements and decision (Phase 6 investigation)

Status: **investigated, not implemented.** `quasar run` refuses programs
that contain Objective-C metadata, with status 5 and a pointer to this
file. Implementation is scheduled after Phase 8's validation (see §6).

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
