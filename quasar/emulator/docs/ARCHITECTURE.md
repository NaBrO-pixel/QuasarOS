# Quasar emulator architecture

Status: Phase 0 design, written 2026-12-12. Nothing here runs a macOS program
yet. The "Status" column of each section says what is implemented. Phase 1
code exists only for the core, system probes and the CLI.

## 1. What problem is being solved

Running a macOS program on Linux involves six separate problems. A Mach-O
loader solves only one of them.

| Layer | Question | Quasar component |
|---|---|---|
| CPU instructions | Can the host CPU run the program's machine code? | `cpu/` |
| Binary format | Can the Mach-O file be parsed, mapped and bound? | `macho/`, `loader/`, `memory/` |
| OS interface | Do system calls, Mach traps, signals, TLS and the commpage behave as on macOS? | `system/`, `runtime/` |
| Libraries/frameworks | Do libSystem, CoreFoundation, Foundation, the Objective-C runtime and AppKit exist with compatible ABIs and behaviour? | `libraries/`, `cocoa/` |
| Graphics | Do windows, OpenGL, Metal and CoreAnimation render? | `graphics/` |
| Developer SDK | Can developers compile against Quasar's API subset? | SDK (see `SDK_ARCHITECTURE.md`) |

## 2. CPU execution strategy (decision)

### 2.1 Guest architectures

| Guest | Host | Strategy | Phase |
|---|---|---|---|
| x86_64 Mach-O | x86_64 Linux | **Native execution** in the Quasar process | 3–4 (first target) |
| arm64 Mach-O | aarch64 Linux | Native execution, plus Apple arm64 ABI differences (variadic arguments on the stack, x18 reserved, 16 KiB segment alignment) | after x86_64; not scheduled |
| arm64 Mach-O | x86_64 Linux | Binary translation (candidate engines in `COMPATIBILITY_PROJECT_RESEARCH.md` §9) | not scheduled |
| i386, ppc | any | Unsupported. macOS 10.15+ runs no 32-bit code, and NovaC has no 32-bit target (F-954). | — |

x86_64 comes first. macOS and Linux both use the System V AMD64 calling
convention, and x86_64 Mach-O code runs unchanged on an x86_64 Linux CPU.
Interpreting or translating it would add a very large component and gain
nothing. Full x86_64 emulation is rejected for x86_64 hosts.

### 2.2 What still differs under native execution

The instructions are identical. These are the differences:

1. **System calls.** macOS x86_64 encodes a class in the syscall number:
   - `0x1000000 | n` for Mach traps;
   - `0x2000000 | n` for BSD calls;
   - `0x3000000 | n` for machine-dependent calls.

   macOS signals errors with the carry flag and a positive errno. Linux
   returns `-errno`.
2. **Thread-local storage.** Darwin x86_64 reaches the thread's TSD slots
   through `%gs`. glibc uses `%fs`. Linux x86_64 user space leaves `%gs`
   unused, so Quasar can give each guest thread a `%gs` base (`arch_prctl
   ARCH_SET_GS`, or `wrgsbase` when the CPU and kernel support FSGSBASE)
   without disturbing glibc.
3. **Commpage.** macOS maps a read-only page at `0x7fffffe00000` (x86_64)
   that libSystem reads directly. That address is inside the range where
   Linux may place the main thread's stack, so it must be reserved early.
   `quasar doctor` tests it.
4. **Address-space layout.** The default image base is `0x100000000`, below
   a 4 GiB `__PAGEZERO`. Linux allows mappings from `vm.mmap_min_addr`
   (usually 64 KiB), so Quasar reserves the zero page range itself. It maps
   with `MAP_FIXED_NOREPLACE` and slides `MH_PIE` images when the address is
   taken.
5. **Process entry.** dyld's entry stack carries `apple[]` strings after
   `envp`, and `LC_MAIN` programs are called as `main(argc, argv, envp,
   apple)`. Quasar's loader builds this.
6. **Signals.** Darwin's `ucontext`/`mcontext` layout and signal numbers
   differ from Linux's (for example SIGBUS 10 vs 7, SIGUSR1 30 vs 10).
   Handlers need a translated frame.

### 2.3 Trapping raw system calls

Most programs reach the kernel only through libSystem. Quasar replaces
libSystem, so most calls never become raw syscalls. Raw syscalls still
occur: statically inlined wrappers, Go binaries and libSystem pieces taken
from Apple's open-source releases (§4). Three ways to catch them were
compared:

| Option | How | For | Against |
|---|---|---|---|
| **seccomp filter on the number range** (recommended) | A BPF filter returns `SECCOMP_RET_TRAP` when `nr >= 0x1000000` and the arch is `AUDIT_ARCH_X86_64`. The SIGSYS handler translates the call. | Every Darwin x86_64 syscall has class bits set, so it is never a valid Linux number. Glibc's own syscalls pass untouched. Needs only Linux 3.5+. | Irreversible for the process (acceptable: one emulator process per guest program). A guest Linux-numbered syscall, which a real macOS binary cannot issue, is not caught. |
| Syscall User Dispatch (`PR_SET_SYSCALL_USER_DISPATCH`, Linux 5.11+) | Every syscall from outside an allowed address range raises SIGSYS. Wine uses this for Windows binaries. | Region-based, independent of the number. | Each glibc call made from guest-called code must run with the selector flipped. Needs 5.11+. |
| ptrace supervisor | A second process intercepts syscalls. | No in-process signal tricks. | Two context switches per syscall; complicates threads and debugging. |

Decision: the seccomp range filter. The trap itself was implemented in
Phase 3 (`cpu/trap.nc`, see `CPU_AND_MEMORY.md`); a first subset of calls
is translated since Phase 5 (`runtime/syscalls.nc`, see `RUNTIME.md`). Keep SUD as a documented alternative. `quasar doctor` reports the availability of both
(Phase 1).

### 2.4 Unsupported instructions

A guest x86_64 instruction the host CPU lacks (for example AVX-512 on a host
without it) raises SIGILL. The CPU module's handler records the signal and
the instruction's address and ends the guest call with a `Fault`
(implemented in Phase 3); `quasar run` reports the image and the unslid
address of the instruction (Phase 4). The instruction is
not emulated. The Phase 3 tests cover the handler and the context switch,
not an x86 decoder.

## 3. Process model

One Linux process per guest program:

```
quasar run Foo.app
  └─ quasar (ELF, NovaC + glibc)
       ├─ core        config, logging, errors, compatibility checks
       ├─ memory      reservation of __PAGEZERO, commpage, guest regions
       ├─ macho       parse fat/thin Mach-O, load commands, symbols
       ├─ loader      map segments, rebase, bind (dyld info / chained fixups)
       ├─ runtime     entry stack, TLS (%gs), thread creation, signal translation
       ├─ system      Darwin syscall/Mach trap translation over glibc
       └─ libraries   guest-visible libSystem, CoreFoundation, ... (host ELF code)
```

The guest's Mach-O images live in the same address space as the host's
ELF code. Guest calls into Quasar's libraries are ordinary System V calls
through bound symbol pointers. Guest code never calls glibc directly.

## 4. Library strategy: two alternatives

**A. Syscall-level emulation (Darling's approach).**
- Compile Apple's open-source userland (Libc, libpthread, libmalloc, dyld,
  objc4, libclosure, all APSL-2.0) as Mach-O, and emulate only the kernel
  interface.
- For: highest fidelity, because the real libSystem code runs.
- Against: needs a Mach-O toolchain (LLVM's `ld64.lld` can link Mach-O) and
  the open-source Darwin headers. NovaC cannot emit Mach-O (F-955), so this
  path is almost entirely C.
- It ties Quasar to APSL-2.0 code, which is compatible with neither GPL
  version and is not on Debian's DFSG-free list without review.

**B. Library-level bridging (recommended first).**
- Quasar implements guest-facing libSystem entry points as host ELF code in
  NovaC, over glibc.
- Pure functions with identical ABIs (`strlen`, `memcpy`, `sin`) bind straight
  to glibc.
- Functions whose types differ get shims. Examples: `struct stat`, `DIR`,
  `FILE`, `pthread_mutex_t` (64 bytes on Darwin, 40 in glibc), `jmp_buf`,
  locale, errno.
- For: NovaC-first, small, fast. Uses glibc as the project brief requires.
- Against: each shim is hand-written and must be tested against documented
  Darwin behaviour.

Decision:
- Start with B for libSystem's C runtime subset, so that small command-line
  Mach-O test programs (Phase 4–5) can run.
- Reassess A for the Objective-C runtime in Phase 6. Apple's modern
  Objective-C metadata (`__objc_classlist`, `class_ro_t`, relative method
  lists) is parsed by objc4. libobjc2 uses its own ABI, and Darling replaced
  it with objc4 for this reason.

Phase 4 implements B's first step:
- a libSystem subset of functions whose Darwin and glibc interfaces agree,
  bound straight to glibc;
- one assembly shim (`atexit`).

It is listed in `LOADING.md`.

Variadic libSystem functions cannot be defined in NovaC (F-962):
- Those that bind directly, such as the `printf` family, need nothing.
- Those that must translate their arguments (`open`, `fcntl`, `ioctl`)
  will be thin C entry points that forward to NovaC. See
  `LANGUAGE_DECISIONS.md` LD-002.

## 5. Memory layout (implemented, Phase 3; see CPU_AND_MEMORY.md)

| Range | Owner | Notes |
|---|---|---|
| `mmap_min_addr` – 4 GiB | Quasar reservation (`PROT_NONE`) | Guest `__PAGEZERO`. NULL dereferences fault as on macOS. |
| `0x100000000` + slide | Guest main image | `MAP_FIXED_NOREPLACE`, slide if taken and `MH_PIE`. |
| dylib area | Guest dylibs (those Quasar loads as Mach-O) | Allocated by `memory/`. |
| ELF area (kernel chosen) | quasar, glibc, Quasar libraries | Host side. |
| `0x7fffffe00000` | Commpage | Reserved at startup. |

Emulated address-space bookkeeping lives in `memory/`. The kernel's own
mapping is not mirrored. Quasar records which guest image owns each range,
for diagnostics and `dladdr`.

## 6. Error handling and logging (implemented, Phase 1)

- Every fallible operation returns `result<T, core.error.Error>`.
- An `Error` carries:
  - a `Kind`: usage, config, io, unsupported, not-implemented, invalid
    (malformed input, Phase 2), internal;
  - an optional errno;
  - a message of up to 200 bytes (longer messages are truncated, never
    overflow).
- Each kind maps to a process exit status:
  - 0 success;
  - 1 failed check;
  - 2 usage;
  - 3 config;
  - 4 io;
  - 5 unsupported;
  - 6 not implemented;
  - 7 invalid input;
  - 70 internal.
- The logger writes `quasar: <level>: <message>` to stderr. The levels are
  error, warn, info, debug and trace.
- The level comes from, highest priority first:
  - `--log-level`, `-v`/`-vv` (one or two levels more) or `-q` (errors only);
  - `QUASAR_LOG`;
  - the configuration file;
  - the default `warn`.

## 7. Configuration (implemented, Phase 1)

File format: UTF-8 lines of `key = value`. Blank lines and lines whose
first non-blank character is `#` are ignored; `#` later in a line is part of
the value. Any of these is an error reporting the file and line, with exit
status 3:
- an unknown key;
- a malformed line;
- a duplicate key;
- a value that does not validate.

Lookup order:
1. `--config FILE` (must exist);
2. `$QUASAR_CONFIG` (must exist);
3. `$XDG_CONFIG_HOME/quasar/quasar.conf`;
4. `$HOME/.config/quasar/quasar.conf` (optional).

| Key | Values | Default |
|---|---|---|
| `log.level` | error, warn, info, debug, trace | warn |
| `prefix` | absolute path | `$XDG_DATA_HOME/quasar`, else `$HOME/.local/share/quasar` |
| `guest.arch` | x86_64 | x86_64 |
| `library` | absolute path: the directory that stands for `~/Library` | `<prefix>/Library` (FOUNDATION.md FD-4) |
| `macos.version` | `MAJOR.MINOR[.PATCH]`, major 10–99 (`$QUASAR_MACOS_VERSION` overrides) | 11.6 (FOUNDATION.md FD-9) |

`quasar config` prints the effective value of each key and where it came
from.

## 8. Module layout and status

NovaC modules use `quasar/` as the module root, so `emulator.core.log` is
`quasar/emulator/core/log.nc`. This keeps the emulator's modules apart from
NovaC's own `core`/`std` library modules.

| Directory | Purpose | Status |
|---|---|---|
| `core/` | config, logging, errors, text helpers, version | Phase 1: implemented |
| `system/` | host probes (uname, glibc version, mmap, prctl, auxv), read-only file mapping; later Darwin syscall translation | Phase 1: probes implemented. Phase 2: `mapfile.nc`. Integration: `dirs.nc` (directory listing) |
| `cli/` | `quasar` command | Phase 1: `help`, `version`, `info`, `doctor`, `config`. Phase 2: `inspect`. Phase 4: `run`. Phase 5: `deps`. Phase 6: `deps` lists framework imports. Phase 7: `sdk`. Integration: `list`, `open` (APPLICATIONS.md). |
| `tests/` | unit, CLI, interop, Mach-O fixture, program, framework and SDK tests; the validation suite | Phase 1–8 |
| `build/` | build scripts; outputs under `build/out/` (ignored) | Phase 1 |
| `macho/` | Mach-O parser (`bytes`, `format`, `parse`), fixups and exports | Phase 2: implemented for inspection (see MACHO_INSPECTION.md). Phase 4: `fixups.nc`, `exports.nc` |
| `cpu/` | guest calls, fault capture, `%gs`, Darwin syscall trap | Phase 3: implemented (`guest.nc`, `trap.nc`) |
| `memory/` | guest address space bookkeeping and mappings | Phase 3: implemented (`regions.nc`, `space.nc`) |
| `loader/` | bundles, mapping, binding, entry | Phase 2: `bundle.nc` (XML Info.plist). Phase 4: `image.nc`, `libsystem.nc`, `shims.nc`, `launch.nc` (see LOADING.md). Integration: `registry.nc` (APPLICATIONS.md) |
| `runtime/` | process runtime: errno, files, time, system information, signals, threads, raw system calls | Phase 5: implemented for command-line programs (see RUNTIME.md) |
| `libraries/` | CoreFoundation (`cf/`), Foundation's C functions, variadic trampolines, framework table | Phase 6: initial subsets (see FRAMEWORKS.md) |
| `graphics/` | CoreGraphics geometry, colours, paths, images and bitmap contexts drawn with cairo (with blend modes, shadows and transparency layers) (loaded on first use); ImageIO's PNG (cairo) and JPEG (gdk-pixbuf); CoreText over Pango, HarfBuzz and fontconfig (loaded on first use) | Phase 6; AppKit A2, A3 (APPKIT.md) |
| `cocoa/` | AppKit | Phase 6: `NSBeep`; A3: the text classes (`NSFont`, `NSFontDescriptor`, `NSParagraphStyle`, `NSGraphicsContext`) and string drawing; A4: drawing classes (`nscolor`, `bezier`, `nsimage`), the application core offscreen (`view`, `window`, `event`, `application`, `msg` for typed sends) and the AD-10 test script; A5: the GTK 4 window-system backend loaded on first use (`gtkwin`: windows, GLib's loop in the run loop, input, cursors, the clipboard, the appearance) and `NSPasteboard` (`pasteboard`); A6: cells, controls and buttons (`control`), text fields, sliders, steppers and segmented controls (`fields`), menus, the in-window menu bar and pop-up buttons (`menu`); A7: scroll views (`scroll`), tables and outlines (`table`), Auto Layout and its solver (`layout`, `lsolve`), stack, split and tab views (`container`), view and window controllers (`controller`), TextKit 1 (`textstore`) and text views (`textview`); A8: panels, alerts, modal sessions and sheets (`modal`, `alert`), file panels (`filepanel`, over GTK's file dialog), `NSWorkspace` over GIO (`workspace`), documents (`document`), drag and drop (`drag`); nibs and the rest planned (APPKIT.md A9 and later) |
| `include/` | C headers for the implemented APIs | Phase 6: frameworks. Phase 7: libSystem headers |
| `sdk/` | SDK drivers (`quasar-cc`, `quasar-ncc`), NovaC bindings, samples | Phase 7 (see SDK.md) |
| `devices/` | IOKit-facing device emulation | not scheduled |

Directories without code are not created (project rule).
