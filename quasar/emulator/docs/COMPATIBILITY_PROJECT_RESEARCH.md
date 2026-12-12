# Compatibility project research

Phase 0, 2026-12-12.

## Method

Licences were checked against the projects' published files, fetched from
`raw.githubusercontent.com` on 2026-12-12:
- `LICENSE`, `COPYING` and `APPLE_LICENSE`;
- Darling's `.gitmodules`;
- the READMEs;
- PureDarwin's `NOTICE`.

Statements marked **(project claim)** come from the project's own README and
were not reproduced by Quasar. Statements marked **(not inspected)** come from
general knowledge and need checking before any decision depends on them.

**No third-party code has been copied into Quasar.**

---

## 1. Darling

- **Repository:** https://github.com/darlinghq/darling. The README describes
  it as a runtime environment for macOS applications on Linux.
- **Licence:** GPL-3.0 for Darling's own code (`LICENSE`).
  - The README says individual submodules may be licensed differently.
  - `.gitmodules` lists 172 submodules.
  - Licences of submodules checked:

    | Submodule | Licence | Source |
    |---|---|---|
    | darling-corefoundation | MPL-2.0 for files without their own notice; other files carry their own licences | `LICENSE` |
    | darling-foundation | LGPL-2.1 | `LICENSE` |
    | darling-appkit | GPL-3.0 | `LICENSE` |
    | darling-cocotron | MIT-style | `LICENSE` |
    | darling-libobjc2 | MIT | `COPYING` |
    | darling-dyld | APSL-2.0 | `APPLE_LICENSE` |
- **Languages:** C, C++, Objective-C, assembly. Swift is used for overlays.
- **Architecture (project claim, README):**
  - a Mach-O loader;
  - a userspace kernel server, *darlingserver*, implementing Mach IPC,
    POSIX and Darwin syscall interfaces over Linux;
  - low-level components (XNU, libSystem, Security) built from Apple's
    open-source releases;
  - reimplemented frameworks: Foundation, AppKit (based on Cocotron),
    CoreAudio, CoreFoundation;
  - "an initial Metal backend powered by Vulkan translation";
  - CLI tools described as largely functional, GUI support "in active
    development".
- **Other components:**
  - submodules for dyld, objc4, xnu, libdispatch, libpthread, libmalloc,
    libclosure, IOKitUser, Security, cctools and ld64 ports, OpenSwiftUI,
    `metal` and `dynarmic`;
  - prefixes (`~/.darling`, overlayfs);
  - PowerPC programs through an extra toolchain.
- **Exposes:** real runtime implementations, not just declarations. Coverage
  per framework varies and is not documented as complete.
- **Benefit to Quasar:**
  - Its design is the main reference for these Quasar components:
    - `loader/` (Mach-O loading, the mldr equivalent);
    - `system/` (syscall and Mach trap semantics);
    - `runtime/` (TLS, commpage, entry);
    - `libraries/` (which APIs CLI programs need first).
  - Its AppDB lists which applications work.
- **Code reuse:**
  - Only if Quasar's licence is GPL-3.0-compatible. Darling's own code is
    GPL-3.0.
  - Each submodule must be judged separately: APSL-2.0 parts are not
    GPL-compatible, and Darling's combination of them is its own legal
    position, not one Quasar inherits.
  - Until QuasarOS has a licence, *nothing* is reused. Darling is used only
    as an architecture reference.
- **Limitations:** Darling runs Apple's userland as Mach-O compiled from C.
  That path cannot be NovaC (F-955), which is why Quasar chose library-level
  bridging first (`ARCHITECTURE.md` §4).
- **Recommendation:** primary architecture reference. Re-examine reuse of
  individual MIT/BSD/MPL submodules once Quasar's licence is set.

## 2. PureDarwin

- **Repository:** https://github.com/PureDarwin/PureDarwin
- **Purpose:** a bootable operating system built from Apple's Darwin
  releases, plus PureDarwin's own:
  - drivers;
  - frameworks: AppKit, Foundation, CoreFoundation, CoreGraphics, CoreText,
    QuartzCore, OpenGL/CGL, Metal;
  - a desktop;
  - a Nix build.

  Its kernel is XNU.
- **Licence (`NOTICE`):**
  - Each file's SPDX line decides its licence.
  - New PureDarwin code is "as a rule" MPL-2.0 OR BSD-2-Clause. The air2spv
    translator is MPL-2.0 OR BSD-3-Clause.
  - Code from Apple, Cocotron, ravynOS and other projects keeps its own
    licence.
- **Claims (project claims):**
  - Unmodified macOS applications run on its frameworks, including the stock
    macOS Firefox build since October 2026.
  - elftrans runs Linux binaries on XNU.
  - It builds with its own open-source SDK, with no Apple SDK.
- **Relevance:**
  - PureDarwin runs on XNU, not Linux. Its kernel, drivers and boot pieces
    do not apply to Quasar.
  - Its framework implementations and its open-source SDK could apply to
    `libraries/`, `cocoa/`, `graphics/` and the SDK. They assume a
    Darwin-like libSystem underneath, which Quasar would have to provide.
  - air2spv (Metal AIR to SPIR-V) bears on any future Metal-over-Vulkan
    work.
- **Code reuse:** MPL-2.0 OR BSD-licensed PureDarwin files are the most
  reusable framework code found in this survey. Each file must be checked
  for its SPDX line and for any Apple- or Cocotron-derived content.
- **Recommendation:** high-value candidate for Phase 6. Check its framework
  sources' licences file by file before use.

## 3. OpenCorePkg (Acidanthera)

- **Repository:** https://github.com/acidanthera/OpenCorePkg
- **Licence:** BSD-3-Clause (`LICENSE.txt`).
- **Purpose:** a UEFI boot loader that boots macOS on non-Apple hardware.
  Language: C (EDK II).
- **Exposes:** UEFI protocols, and parsers for Mach-O, kernel caches and
  prelinked kernels (**not inspected**: module names to be confirmed).
  - It contains no macOS user-space API implementation.
- **Benefit to Quasar:** possibly a BSD-licensed Mach-O parsing reference for
  `macho/` (Phase 2). Nothing at runtime.
- **Recommendation:** reference only, for Phase 2 parsing edge cases. Not a
  framework source.

## 4. Lilu

- **Repository:** https://github.com/acidanthera/Lilu
- **Licence:** BSD-3-Clause (`LICENSE.txt`).
- **Purpose:** a kernel extension providing a patching API for other kexts:
  kernel/kext patching, symbol solving, user-space process patching inside
  macOS. Language: C++.
- **Exposes:** a plugin API for patching *macOS itself*. It does not
  implement any macOS API for another OS.
- **Benefit to Quasar:** none at runtime. Its patching techniques depend on
  XNU.
- **Recommendation:** not used.

## 5. WhateverGreen

- **Repository:** https://github.com/acidanthera/WhateverGreen
- **Licence:** BSD-3-Clause (`LICENSE.txt`).
- **Purpose:** a Lilu plugin that patches GPU drivers on macOS. Language: C++.
- **Benefit to Quasar:** none. It changes Apple's GPU drivers. It is not a
  graphics API implementation.
- **Recommendation:** not used.

## 6. VirtualSMC

- **Repository:** https://github.com/acidanthera/VirtualSMC
- **Licence:** BSD-3-Clause (`LICENSE.txt`).
- **Purpose:** emulates the Apple System Management Controller for macOS on
  non-Apple hardware. Language: C++.
- **Benefit to Quasar:** its documentation of SMC keys might help if `devices/`
  ever answers IOKit SMC queries (for example applications reading fan or
  temperature sensors). That is low priority.
- **Recommendation:** reference only; no current use.

**Hackintosh summary:** these projects make *macOS* run on PC hardware. They
are not macOS API implementations. Their only plausible use for Quasar is
BSD-licensed Mach-O parsing reference code (OpenCorePkg).

## 7. GNUstep

- **Repositories:**
  - https://github.com/gnustep/libs-base (Foundation);
  - https://github.com/gnustep/libs-gui (AppKit);
  - https://github.com/gnustep/libobjc2 (Objective-C runtime).
- **Licences:**
  - libs-base: LGPL-2.1 (`COPYING.LIB`);
  - libs-gui: LGPL-2.1 (`COPYING.LIB`);
  - libobjc2: MIT (`COPYING`).
- **Languages:** Objective-C and C.
- **Exposes:** real implementations of the OpenStep/Cocoa Foundation and
  AppKit APIs on Linux, *source* compatible.
  - They are not binary compatible with Apple's frameworks: different
    Objective-C ABI, class layouts and ivar offsets.
  - A macOS binary cannot link to them unchanged.
- **Benefit to Quasar:**
  - Behavioural reference for Foundation and AppKit.
  - libobjc2 is an MIT-licensed runtime candidate (LD-003), but Apple's
    Mach-O Objective-C metadata would need an added loader.
- **Code reuse:** libobjc2 is MIT, so it can be reused with attribution. The
  LGPL-2.1 libraries can be used as separate shared libraries, but code
  cannot be copied into differently licensed files.
- **Recommendation:** evaluate libobjc2 in Phase 6. Use libs-base/libs-gui as
  behavioural references.

## 8. Cocotron

- **Repositories:** Darling's fork https://github.com/darlinghq/darling-cocotron
  was checked. The original repository at cjwl/cocotron has no root
  `LICENSE` at the fetched path (**not inspected** further).
- **Licence:** MIT-style (darling-cocotron `LICENSE`; copyright C. J. W. Lloyd
  and others).
- **Purpose:** a cross-platform implementation of Foundation, AppKit,
  CoreGraphics and related APIs. Language: Objective-C.
- **Benefit to Quasar:** the basis of Darling's AppKit and partly of
  PureDarwin's frameworks. MIT, so it is reusable for `cocoa/` and
  `graphics/` with attribution.
- **Recommendation:** candidate for Phase 6 AppKit/CoreGraphics, behind the
  Objective-C runtime decision.

## 9. CPU execution engines (for non-native guests)

- **Unicorn:** https://github.com/unicorn-engine/unicorn. GPL-2.0
  (`COPYING`). A CPU emulator built on QEMU.
- **QEMU** (user mode): GPL-2.0 (**not inspected** this pass). Translates
  instructions for Linux user binaries, but not Darwin syscalls.
- **dynarmic:** an ARM-to-host recompiler, present as a Darling submodule.
  Licence **not inspected**.
- **Relevance:** only for arm64 guests on x86_64 hosts, which is not
  scheduled. x86_64 guests run natively (`ARCHITECTURE.md` §2).
- **Recommendation:** no engine is adopted now. GPL-2.0-only engines would
  constrain Quasar's licence.

## 10. Apple open-source releases and Mach-O tooling

- **apple-oss-distributions** (xnu, objc4, CF, dyld, Libc and others):
  - xnu, objc4 and CF carry APSL-2.0 (`APPLE_LICENSE`). The dyld repository
    has no `LICENSE` at the fetched path; Darling's dyld fork carries
    APSL-2.0.
  - These releases are the legitimate source for Darwin *interfaces*: the
    Mach-O format (`mach-o/loader.h`), syscall numbers, Mach message
    formats, the commpage layout and the Objective-C metadata layout.
  - Reading them to learn data formats and documented behaviour is
    appropriate.
  - Copying their code into Quasar requires an APSL-compatible licence
    decision, and APSL is not GPL-compatible.
- **swift-corelibs-foundation and swift-corelibs-libdispatch:** Apache-2.0.
  - These are Apple's Linux Foundation (Swift) and libdispatch.
  - libdispatch is directly usable on Linux, with a C API.
  - Foundation here is a Swift API, not the Objective-C class ABI.
- **cctools-port:** APSL-2.0 (`cctools/APPLE_LICENSE`). Apple's
  `otool`/`ld64`/`lipo` ported to Linux.
- **LIEF:** Apache-2.0. A C++ library for parsing and modifying executables,
  including Mach-O.
- **LLVM 18** (already a NovaC dependency): `llvm-objdump --macho`,
  `llvm-otool`, `llvm-lipo` and `ld64.lld`.
  - These are the independent check for Quasar's Phase 2 `quasar inspect`:
    test fixtures can be compared against `llvm-objdump` output.
  - `ld64.lld` plus clang `-target x86_64-apple-macos` can *produce* Mach-O
    test binaries without an Apple SDK, as long as the fixtures do not link
    Apple libraries. This is how Phase 2/4 fixtures will be made, so no Apple
    binaries are needed.
- **Recommendation:** implement `macho/` in NovaC from the published format
  (APSL headers as the reference for layouts). Use LLVM tools as the test
  oracle. Do not depend on LIEF; it would be a C++ dependency with no need.

## 11. Metal, MoltenVK and graphics

- **MoltenVK:** Apache-2.0. Implements Vulkan *on top of* Metal, the
  opposite direction to what Quasar needs.
  - Useful only as a semantic map between the two APIs.
- **Metal over Vulkan (project claims):**
  - Darling: an "initial Metal backend powered by Vulkan translation".
  - PureDarwin: a Metal framework and air2spv.
- **Recommendation:** no Metal work before Phase 6. Quasar will not claim
  Metal support until a real application renders through it. The first
  candidate source is PureDarwin's MPL/BSD code.

## 12. Licensing summary

| Licence | Projects | Can Quasar reuse code? |
|---|---|---|
| MIT, BSD-2/3 | libobjc2, Cocotron, Acidanthera projects, PureDarwin (MPL-2.0 OR BSD) | Yes, with attribution. The best-suited licences. |
| Apache-2.0 | swift-corelibs-*, MoltenVK, LIEF | Yes, with NOTICE handling. Incompatible with GPL-2.0-only. |
| MPL-2.0 | darling-corefoundation parts, PureDarwin | Yes, file-level copyleft (changes to those files stay MPL). |
| LGPL-2.1 | GNUstep base/gui, darling-foundation | As separate shared libraries. Copying code imposes LGPL on that code. |
| GPL-2.0 / GPL-3.0 | Unicorn, QEMU, Darling (own code), darling-appkit | Only if Quasar adopts a compatible GPL licence. |
| APSL-2.0 | xnu, objc4, CF, dyld, cctools | Reading the formats is fine. Copying code needs an APSL decision. Incompatible with GPL. |

**Open owner decisions**, which block all code reuse:
1. QuasarOS's own licence.
2. The licensing of NovaC's library in compiled Quasar binaries (NovaC
   F-905, PolyForm Noncommercial; see `LANGUAGE_DECISIONS.md` §2).

## 13. Never used

- Apple's proprietary SDKs or framework binaries.
- Leaked source code.
- Documentation obtained in breach of its terms.
- Apple artwork or branding.

Category B and C APIs in `API_COMPATIBILITY_MATRIX.md` are approached only
through public documentation, open-source releases, clean-room behavioural
observation on legitimately owned systems, and the projects above.
