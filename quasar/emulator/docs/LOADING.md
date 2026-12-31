# Loading and running Mach-O programs (Phase 4)

`quasar run PATH [ARGS...]` loads an x86_64 Mach-O executable and the
dylibs it depends on, links them, and runs the program natively on the
host CPU (`ARCHITECTURE.md` §2). This document defines the **supported
subset**: what is loaded, what is refused and why, and how it is tested.

Quasar does **not** run general macOS applications. Only small
command-line programs whose imports fall inside the libSystem subset below
run. Every program the tests run is built from C in the tests themselves;
no Apple binary, SDK or header is used.

## Usage

```bash
quasar run ./program arg1 arg2
quasar -vv run ./program        # debug log: images, addresses, fixup counts
quasar run Foo.app              # the bundle's CFBundleExecutable
```

The exit status is the program's own:
- `main`'s return value (low 8 bits), or the value passed to `exit`;
- 128 + the signal number if the program faults in its own code (for
  example 139 for SIGSEGV). Quasar prints the signal, the instruction
  address, the image and its unslid address, the data address and the
  stack pointer.

If the program cannot be loaded, Quasar prints why and uses its own
statuses:

| Status | Meaning |
|---|---|
| 2 | no program given, or the path does not exist |
| 4 | the file cannot be read |
| 5 | outside the supported subset; the message names the feature, library or symbols |
| 7 | the file is malformed (bad load commands, fixup streams, chains or exports trie) |

## The supported subset

### Images

| Feature | Status |
|---|---|
| x86_64, 64-bit little-endian | supported; the x86_64 slice of a universal file is used |
| arm64, i386, PowerPC | refused (status 5): "has no x86_64 code" |
| `MH_EXECUTE` with `LC_MAIN` | supported |
| `LC_UNIXTHREAD` entry (static and pre-10.8 programs) | refused (status 5) |
| `MH_DYLIB` dependencies | supported |
| `MH_BUNDLE`, `MH_OBJECT` and other file types | refused (status 5) |
| PIE executables | loaded at their preferred address (0x100000000) when it is free, else anywhere |
| non-PIE executables | loaded at their linked address, or refused if it is taken |
| `__PAGEZERO` | the 4 GiB reservation made at start-up (`CPU_AND_MEMORY.md`) |
| encrypted images (`cryptid != 0`) | refused (status 5) |
| segments | page-aligned segments only; each gets its initial protection after linking |

### Fixups

| Encoding | Status |
|---|---|
| `LC_DYLD_INFO(_ONLY)` rebase opcodes | supported (pointer type only) |
| `LC_DYLD_INFO(_ONLY)` bind, weak bind and lazy bind opcodes | supported; lazy binds are bound at load time, so `dyld_stub_binder` is never called |
| `BIND_OPCODE_THREADED` (arm64e) | refused (status 5) |
| `LC_DYLD_CHAINED_FIXUPS`, pointer formats 2 and 6 (`DYLD_CHAINED_PTR_64`, `_64_OFFSET`) | supported, with import formats 1–3 |
| other chained pointer formats (arm64e, 32-bit) | refused (status 5) |
| compressed import names (`symbols_format` 1) | refused (status 5) |

Every fixup location must hold an 8-byte pointer inside its segment's file
data; every count, offset, ordinal and chain is bounds-checked
(`macho/fixups.nc`). A violation is reported as a malformed file.

### Dependencies

Dependencies are resolved in this order:

1. `/usr/lib/libSystem.B.dylib` is Quasar's own libSystem subset (below).
   Apple's library is never loaded and never needed.
2. Names starting with `@executable_path/`, `@loader_path/` or `@rpath/` are
   Mach-O dylibs on the host, next to the program. `@rpath` searches the
   loading image's `LC_RPATH` entries, then the executable's.
3. The install names of CoreFoundation, Foundation, CoreGraphics, AppKit,
   ImageIO and CoreText are Quasar's own framework subsets (FRAMEWORKS.md
   §1). Foundation re-exports CoreFoundation. Cocoa's install name is an
   umbrella that defines nothing and finds AppKit's, then Foundation's
   symbols; Apple's Cocoa also includes Core Data, which is not provided
   (REAL_APPLICATIONS.md RD-4). A class or metaclass symbol bound through
   CoreFoundation's install name is also found among Foundation's classes,
   as real binaries bind `NSArray` and others that way (RD-6).
4. Any other install name (`/usr/lib/libc++.1.dylib`, other frameworks) is
   refused (status 5): Quasar does not provide those libraries yet.

A missing dependency loaded with `LC_LOAD_WEAK_DYLIB` is skipped: its
symbols resolve to 0, as on macOS. A missing ordinary dependency is an
error. Each image is loaded once, including in dependency cycles. At most 16
images and 32 dependencies per image are supported.

### Symbols

- Two-level namespace: a bind's library ordinal selects the dependency;
  ordinals 0 (self), -1 (main executable), -2 (flat lookup) and -3 (weak
  definition lookup) are supported.
- Exports are read from the exports trie (`macho/exports.nc`). Regular and
  absolute exports are supported. Re-exports (`LC_REEXPORT_DYLIB` and
  re-exported trie entries), stub-and-resolver exports and thread-local
  exports are refused (status 5).
- A weak import that cannot be resolved is bound to 0.
- Any other unresolved import stops the load. All of them are listed (up
  to the message limit) with status 5, so the report shows everything the
  program needs and Quasar lacks.
- **Diagnostic: `QUASAR_MISSING=trap`** (REAL_APPLICATIONS.md RD-3). Each
  unresolved import of a lazy bind stream (`LC_DYLD_INFO`; those are
  functions) is bound to a trap of its own instead, and the load goes on
  with a warning that says how many. Calling a trap prints `quasar: SYMBOL
  (imported by IMAGE), which Quasar does not provide, was called
  (QUASAR_MISSING=trap)` and exits with status 5. Data imports, non-lazy
  binds and chained fixups are never trapped. Any value other than `trap`
  or empty is a usage error (status 2). A run with traps never counts as
  compatibility: no test that claims an application works sets it.

### Objective-C

Images with Objective-C metadata (`__objc_*` sections) are loaded, and
`/usr/lib/libobjc.A.dylib` is served by Quasar's runtime
(OBJC_RUNTIME.md §7). After all fixups and before the protections are
set, each image's metadata is checked and registered with the runtime,
dependencies first. Before an image's initializers run, its `+load`
methods do.

### Refused content

| Content | Why |
|---|---|
| thread-local variables (`S_THREAD_LOCAL_*` sections) | Darwin TLV descriptors need `_tlv_bootstrap` and per-thread storage (not done yet; RUNTIME.md §12) |
| the old Objective-C runtime's `__OBJC` segment | 32-bit macOS only; not supported (OBJC_RUNTIME.md) |
| Objective-C metadata that is damaged, or built for garbage collection or with Swift | status 7, or 5 (OBJC_RUNTIME.md §7.5) |
| Swift metadata (`__swift*` sections) | needs the Swift runtime; not scheduled |

### Start-up

What Quasar sets up before `main`, following what dyld does for an
`LC_MAIN` program:

- **Stack:** `LC_MAIN`'s `stacksize`, or 8 MiB, with a guard page below.
- **Arguments:** `main(argc, argv, envp, apple)`. `argv[0]` is the path
  given to `quasar run`. `envp` is Quasar's environment. `apple[0]` is
  `executable_path=<path>`. The strings are copied onto the guest stack.
- **Thread data:** a two-page TSD block whose first slot points to itself,
  as the `%gs` base. Other threads get their own (RUNTIME.md §7).
- **Runtime:** the process state behind `_NSGetArgv` and friends is
  recorded, and raw Darwin system calls (numbers `0x1000000` and up,
  trapped by `cpu/trap.nc`) go to the runtime's dispatcher. A subset is
  translated (RUNTIME.md §8); the others fail with ENOSYS (78) and the
  carry flag set, as Darwin reports errors.
- **Initializers:** every image's `S_MOD_INIT_FUNC_POINTERS` and
  `S_INIT_FUNC_OFFSETS` functions run, dependencies first, each as
  `f(argc, argv, envp, apple, NULL)`. Termination functions
  (`S_MOD_TERM_FUNC_POINTERS`) are not called. `atexit` handlers are.
- **Exit:** when `main` returns, Quasar exits with its value, flushing
  stdio and running `atexit` handlers. A program that calls `exit` exits
  through glibc directly.

## The libSystem subset

`loader/libsystem.nc` resolves libSystem names. Since Phase 5 it first
asks the runtime (RUNTIME.md §1), which provides 146 functions whose Darwin
interface differs from glibc's: files, directories, `stat`, `fcntl`,
errno messages, clocks, `sysctl`, signals, pthreads and `mmap`. The
remaining names below map directly to glibc functions with the same
x86_64 System V interface for the documented uses. Their addresses come
from `dlsym` in Quasar's own process, so guest code calls glibc directly,
without a wrapper. A symbol is mapped only when the two interfaces agree.
Anything not provided stays unresolved, and the load fails with its name;
`quasar deps` lists everything a program imports and what provides it.

| Group | Darwin symbols |
|---|---|
| stdio | `_printf` `_fprintf` `_dprintf` `_sprintf` `_snprintf` `_vprintf` `_vfprintf` `_vsnprintf` `_puts` `_putchar` `_getchar` `_sscanf`; `___stdoutp` `___stderrp` `___stdinp` (glibc's `stdout`, `stderr`, `stdin`). The other stdio functions are runtime shims |
| strings and memory | `_strlen` `_strnlen` `_strcmp` `_strncmp` `_strcpy` `_strncpy` `_strcat` `_strchr` `_strrchr` `_strstr` `_strdup` `_memcpy` `_memmove` `_memset` `_memcmp` `_memchr` `_bzero` `___bzero` (glibc's `bzero`; clang emits it for `memset(p, 0, n)` on Darwin) |
| strings, more | `_strncat` |
| conversions | `_atoi` `_atol` `_atof` `_strtol` `_strtoul` `_strtoll` `_strtoull` `_strtod` `_abs` `_labs` `_rand` `_srand` |
| allocation | `_malloc` `_calloc` `_realloc` `_free` |
| process | `_exit` `__exit` `_abort` `_atexit` (a shim calling `__cxa_atexit`, since glibc exports no `atexit`) `_getenv` `_setenv` `_unsetenv` `_qsort` `_getpid` `_getppid` `_fork` `_getuid` `_geteuid` `_getgid` `_getegid` `_alarm` `_pause` `_sched_yield` |
| time | `_time` `_gettimeofday` `_localtime` `_localtime_r` `_gmtime` `_gmtime_r` `_mktime` `_strftime` `_sleep` `_usleep` `_nanosleep` |
| pthreads (same interface) | `_pthread_self` `_pthread_equal` `_pthread_attr_init` `_pthread_attr_destroy` `_pthread_attr_setstacksize` `_pthread_attr_getstacksize` `_pthread_getspecific` `_pthread_setspecific` |
| errno | `___error` (glibc's `__errno_location`) |
| stack protector | `___stack_chk_guard` (Quasar's canary, from `AT_RANDOM`, low byte 0) and `___stack_chk_fail` |
| math | `_sqrt` `_floor` `_ceil` `_fabs` `_pow` `_sin` `_cos` |
| strings, formatted | `_asprintf` `_vasprintf` |
| temporary files | `_mkstemp` `_mkdtemp` |
| options | `_getopt_long`; `_optarg` `_optind` `_opterr` `_optopt` (glibc's variables). `_getopt` is not bound: Darwin's does not permute the arguments, glibc's does |
| dyld | `dyld_stub_binder` (bound to `abort`: lazy binding never happens); `__dyld_register_func_for_add_image` (Quasar's, `loader/dyld.nc`: the function is called with each guest image's Mach header and slide, dependencies first, when it is registered; Quasar adds no image later) |
| dlfcn (REAL_APPLICATIONS.md R4a) | `_dlsym` (Quasar's, `loader/dlfcn.nc`): with `RTLD_DEFAULT` (-2, the value the material passes; Apple's man page gives none) it searches the program's images in load order, then Quasar's libSystem subset, libobjc and frameworks, the loader's flat lookup; never the host's symbols. A name Quasar does not serve gives NULL. Quasar has no `dlopen`, so every other handle (`RTLD_NEXT` included) gives NULL with a warning naming the handle; `dlerror` is not served |
| stdio additions (R4a) | `_fileno` (glibc's: `FILE` values are glibc's); `___snprintf_chk` (glibc's `__snprintf_chk`, the same arguments; a length larger than the object stops the program with SIGABRT) |
| refused when used (REAL_APPLICATIONS.md RD-7) | `_hash_create` `_hash_search` (calling one exits with status 5 and its name); `__DefaultRuneLocale` (bound to pages that cannot be read; reading it exits with status 5 and its name) |

### Known differences

These are the places where the direct mapping is not yet exact:

- **`getopt_long`:** Apple's `getopt_long(3)` lists how it differs from
  glibc's: `optopt` after a long option with a flag (0 on Darwin, the
  value with glibc); `-W` with `W;` in the option string; and the moments
  at which the arguments are permuted (the order once -1 is returned, and
  `optind`, are the same). Those cases follow glibc. The messages printed
  for unknown options, when `opterr` is set, are glibc's wording.

- **errno values:** values 1–10 and 12–34 are the same on Darwin and
  Linux; 11 is `EDEADLK` on Darwin and `EAGAIN` on Linux, and higher
  values differ (`EAGAIN` is 35 on Darwin). The runtime shims set Darwin's
  values (RUNTIME.md §2). The directly bound functions above leave
  Linux's; the ones that normally set errno (allocation, number
  conversions) use values that are the same on both.
- **`FILE`:** `___stdoutp` and the others point to glibc `FILE` objects.
  Code that only passes them to the functions above works. Code that reads
  `FILE` fields directly, as Darwin's `getc`/`putc` macros do, would not.
- **Faults inside glibc:** a fault in guest code is reported and gives
  status 128 + signal. A fault inside a glibc function called by the guest
  (for example `strlen(NULL)`) is not attributed to the guest. The process
  ends with the default action of the signal (status 139 from a shell for
  SIGSEGV), without Quasar's message.
- **`printf("%p", NULL)`:** glibc prints `(nil)`, macOS prints `0x0`.
  The CoreFoundation and Foundation format functions print `0x0`
  (FRAMEWORKS.md §4); the directly bound `printf` family does not.
- **Stack-protector failures:** they end in glibc's `__stack_chk_fail`
  ("stack smashing detected", SIGABRT), not Darwin's message.

## Implementation

| Module | Role |
|---|---|
| `macho/bytes.nc` | `Cursor`: bounds-checked ULEB128/SLEB128 and string reads |
| `macho/fixups.nc` | segment table; rebase and bind opcode decoders; chained-fixup walker. Each fixup goes to a visitor and the decoders write nothing |
| `macho/exports.nc` | exports trie lookup and export count (`inspect` shows the count) |
| `loader/image.nc` | x86_64 slice selection, load-command scan and refusals, mapping and copying segments, dependency resolution, symbol resolution, applying fixups, final protections, initializer order |
| `loader/libsystem.nc`, `loader/shims.nc` | the libSystem subset (with `runtime/`, RUNTIME.md) |
| `loader/launch.nc` | guest stack and arguments, TSD and `%gs`, runtime state and syscall dispatcher, initializers, `main`, crash reports with the nearest symbol |
| `cli/main.nc`, `cli/deps.nc` | `quasar run`, `quasar deps` |

File maps of loaded images stay mapped until the process exits.

## Tests

- `tests/unit/test_loader.nc` (83 checks) works on byte streams built in
  the test:
  - rebase opcodes: immediate and ULEB repeat counts, skips;
  - address steps that wrap around 64 bits, as dyld's do: ld64.lld steps
    backwards in a lazy bind stream with a huge `ADD_ADDR_ULEB` value. The
    result is still checked against the segment;
  - bind opcodes: ordinals (including special ordinals), names, addends,
    weak flags, the lazy stream's DONE separators;
  - chained fixups in both x86_64 formats, high8 and addends;
  - exports tries: regular exports, re-exports, absent names, prefixes;
  - the libSystem subset;
  - dependency order with a cycle;
  - ordinal resolution.

  The negative cases cover:
  - unknown opcodes, truncated ULEB/SLEB values and unterminated names;
  - segment indices out of range, pointers past a segment's file data, and
    a step before a segment's start;
  - a bind before any symbol name, threaded binds and non-pointer types;
  - an unsupported chain format, an import index out of range, and a chain
    or start leaving its segment;
  - an oversized import table and multiple starts per page;
  - trie children outside the trie, oversized terminals and looping tries;
  - unknown special ordinals, and ordinals past the dependency list.
- `tests/run/run.sh` (`make run-test`) builds programs from C with clang
  and ld64.lld against a stand-in `libSystem.B.dylib`. The stand-in exists
  only to satisfy the linker: its functions are empty and never run.
  Each program is linked twice, once with `LC_DYLD_INFO` and once with
  chained fixups, and run under `quasar run`. The output and status are
  checked:
  - `printf`/`puts` formatting;
  - `argc`/`argv`, the environment, `getenv` and `apple[0]`;
  - `malloc`, `snprintf`, `strcmp` and `memcpy`;
  - `qsort` calling back into guest code;
  - `errno` through `___error`;
  - `fprintf` to `___stdoutp`/`___stderrp`;
  - `atexit` handlers and the status from `exit(5)`;
  - stack-protected code, and an overflow caught by the canary;
  - an `@rpath` dylib with an initializer, exported code and data, and
    initializer order;
  - a weak dylib, both present and missing;
  - a crash reported with status 139 and the nearest symbol;
  - the runtime's programs (RUNTIME.md §11);
  - a non-PIE executable at its fixed address;
  - a universal binary.

  The negative cases check the status and message for:
  - an arm64-only binary;
  - thread-local variables;
  - an unresolved symbol;
  - an unavailable system library;
  - a missing `@rpath` dylib;
  - a dylib given as a program;
  - a damaged chained-fixups header;
  - a missing file, and no program given.

  The script prints SKIP without clang, ld64.lld and llvm-lipo, or on a
  non-x86_64 host.
- `tests/macho/run.sh` checks `inspect`'s export count against llvm-nm.
- `tests/cli/run.sh` covers `run`'s argument handling and non-Mach-O input.

## Next

The runtime is described in RUNTIME.md, with what it does not do yet
(§12). For loading itself:

- Thread-local variables.
- Termination functions.
- Re-exported libraries and resolver functions.
