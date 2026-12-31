# Runtime and system compatibility (Phase 5)

Phase 5 adds the runtime that sits between a loaded Darwin program and
Linux. Phase 4 (LOADING.md) could run programs whose libSystem calls had
the same interface as glibc's. The runtime adds the calls whose interfaces
differ, and the raw system calls guest code makes itself. It also adds
`quasar deps`, a report of what a program imports and what provides it.

This is an early runtime for command-line programs. It covers what the
programs in `tests/run/programs/` use. It is not evidence that general
macOS applications run: they need frameworks, the Objective-C runtime and
much more of libSystem (Phase 6 and later).

All of it is in NovaC, in `runtime/`. Nothing in it comes from Apple's
source code. The constants and structure layouts are interface facts,
taken from the public macOS SDK documentation, the open-source xnu and
Libc headers (APSL, read for facts only, never copied), and the Linux UAPI
and glibc headers.

## 1. How a call reaches the runtime

The loader resolves each libSystem import (`loader/libsystem.nc`) in
this order:

1. `___stack_chk_guard`, Quasar's own canary.
2. An assembly shim (`loader/shims.nc`): `_atexit`.
3. A **runtime shim** (`runtime/symbols.nc`, 146 names). This is a NovaC
   function with C linkage (`extern "C"`) that converts the arguments,
   calls glibc, and converts the results and errno back.
4. A **direct binding** to the glibc function of the same interface (96
   names, listed in LOADING.md).

A name that none of these provide stays unresolved, and the program is
refused with its name.

Raw system calls (a `syscall` instruction with a Darwin number) are
trapped by seccomp (`cpu/trap.nc`). They are answered by
`runtime/syscalls.nc` (§8).

| Module | Contents |
|---|---|
| `runtime/darwin.nc` | Darwin constants and pure translation functions: errno, open/at/fcntl/lseek arguments, clocks, signals, `sigaction` flags, signal sets, wait statuses, `mmap` flags, pthread signatures and types |
| `runtime/convert.nc` | structure conversions: `stat` from `statx`, `dirent`, `flock`, `utsname` |
| `runtime/libc.nc` | errno bracketing, function addresses, calls through addresses, register conversions |
| `runtime/files.nc` | files, paths, `stat`, `fcntl`, directories, stdio errno |
| `runtime/errors.nc` | `strerror`, `strerror_r`, `perror` |
| `runtime/time.nc` | clocks and Mach time |
| `runtime/sysinfo.nc` | process state (`_NSGet*`), `uname`, `sysctl` |
| `runtime/signals.nc` | signal handlers, masks, `kill`, `wait` |
| `runtime/threads.nc` | threads, mutexes, condition variables, read-write locks, `pthread_once`, keys |
| `runtime/syscalls.nc` | raw system calls; `mmap`, `munmap`, `mprotect` |
| `runtime/strings.nc` | Darwin-only string functions: `memset_pattern4/8/16` (SDK.md §6) |
| `runtime/symbols.nc` | the name → shim table |
| `cli/deps.nc` | `quasar deps` |

## 2. errno

Darwin and Linux share errno values 1–10 and 12–34. Value 11 is
`EDEADLK` on Darwin but `EAGAIN` on Linux. Above 34 the two numberings
differ entirely: Darwin `EAGAIN` is 35, `ENOSYS` is 78 and `ENOTSUP` is 45.

- `___error` is glibc's `__errno_location`, so the guest and glibc share
  one errno per thread.
- Each runtime shim saves errno, clears it, calls glibc and checks it. If
  glibc set a value, the shim replaces it with Darwin's value (`libc.enter`
  and `libc.leave`). If not, it restores the saved value. A Linux value
  with no Darwin counterpart becomes `EIO`.
- Functions bound directly (string, memory, `malloc` and so on) leave
  Linux's values. Of those, only the allocation functions (`ENOMEM`, 12)
  and `strtol`-style conversions (`ERANGE`, 34; `EINVAL`, 22) normally set
  errno, and those values are the same on both systems.
- `strerror(e)` maps Darwin's value back to Linux's and asks glibc for the
  text. Darwin-only values (for example 88, "Malformed Mach-o file") have
  their own text. Unknown values give `Unknown error: N`, and 0 gives
  `Undefined error: 0`, as on Darwin. `strerror_r` is the XSI version
  (0, `EINVAL` or `ERANGE`). `perror` writes `prefix: message` to standard
  error and keeps errno.

## 3. Files

| Function | Translation |
|---|---|
| `open`, `openat`, `creat` | `O_*` flags are renumbered (Darwin `O_CREAT` is `0x200`, Linux `0x40`, ...). `O_SHLOCK`, `O_EXLOCK`, `O_SYMLINK`, `O_EVTONLY`, unknown bits and access mode 3 are refused (`EINVAL`). `AT_FDCWD` is -2 on Darwin and -100 on Linux |
| `*at` functions | `AT_*` flags are renumbered; unknown flags are refused |
| `stat$INODE64`, `lstat$INODE64`, `fstat$INODE64`, `fstatat$INODE64` | Linux `statx`, converted to Darwin's 144-byte `struct stat` (64-bit inodes). The birth time is `statx`'s when the file system has one, otherwise the change time. `st_nlink` is clamped to 65535 |
| `fcntl` | `F_DUPFD`, `F_GETFD`/`F_SETFD`, `F_GETFL`/`F_SETFL` (flags renumbered), `F_GETOWN`/`F_SETOWN`, `F_GETLK`/`F_SETLK`/`F_SETLKW` (Darwin's 24-byte `flock` ↔ Linux's 32-byte one, lock types renumbered), `F_DUPFD_CLOEXEC` (67), `F_GETPATH` (50, from `/proc/self/fd`), `F_FULLFSYNC` (`fsync`), `F_NOCACHE` (accepted, no effect). Other commands fail with `EINVAL` |
| `lseek`, `fseeko` | `SEEK_HOLE` and `SEEK_DATA` are 3 and 4 on Darwin, and 4 and 3 on Linux |
| `opendir$INODE64`, `fdopendir$INODE64`, `readdir$INODE64`, `rewinddir$INODE64`, `closedir`, `dirfd` | A Darwin `DIR*` is a block holding glibc's `DIR*` and the current Darwin `dirent`: `d_ino`, `d_seekoff`, `d_reclen`, `d_namlen`, `d_type` and a 1024-byte name |
| `read`, `write`, `pread`, `pwrite`, `close`, `dup`, `dup2`, `pipe`, `isatty`, `fsync`, `ftruncate`, `truncate`, `unlink`, `mkdir`, `rmdir`, `rename`, `renameat`, `access`, `faccessat`, `chdir`, `fchdir`, `getcwd`, `readlink`, `symlink`, `link`, `chmod`, `fchmod`, `realpath` | same arguments; errno translated |
| stdio: `fopen`, `fdopen`, `freopen`, `fclose`, `fflush`, `fread`, `fwrite`, `fgets`, `fputs`, `fgetc`/`getc`, `fputc`/`putc`, `fseeko`, `ftello`, `remove`, `tmpfile`, `popen`, `pclose`, `getline` | glibc's `FILE*`; errno translated; `pclose`'s status converted as for `wait` |

`$DARWIN_EXTSN` variants of `realpath`, `fdopen` and `popen` have the
same behaviour and resolve to the same shims.

The `stat` functions without `$INODE64` use the old 32-bit-inode layout.
They are not provided: programs built with the macOS 10.6 or later SDK for
x86_64 do not use them.

## 4. Time

`struct timespec`, `timeval` and `tm` have the same layout on both
systems, so `time`, `gettimeofday`, `localtime`, `mktime`, `strftime`,
`nanosleep` and similar functions are bound directly.

| Darwin | Linux |
|---|---|
| `CLOCK_REALTIME` (0) | `CLOCK_REALTIME` |
| `CLOCK_MONOTONIC` (6; counts sleep) | `CLOCK_BOOTTIME` |
| `CLOCK_MONOTONIC_RAW` (4), `_APPROX` (5), `CLOCK_UPTIME_RAW` (8), `_APPROX` (9) | `CLOCK_MONOTONIC_RAW` |
| `CLOCK_PROCESS_CPUTIME_ID` (12), `CLOCK_THREAD_CPUTIME_ID` (16) | the same clocks |

Other clock ids fail with `EINVAL`. `clock_gettime_nsec_np` is provided.
`mach_absolute_time` counts nanoseconds of `CLOCK_MONOTONIC_RAW`, and
`mach_timebase_info` reports 1/1, as on Intel Macs. `mach_continuous_time`
uses `CLOCK_BOOTTIME`.

## 5. System and process information

Quasar reports itself as **Darwin 20.6.0 on x86_64, macOS 11.6**. That is
the oldest release whose x86_64 programs Quasar targets. The macOS version
(`kern.osproductversion`, and `NSProcessInfo`'s) is the configuration's
`macos.version` or `$QUASAR_MACOS_VERSION` when set (FOUNDATION.md FD-9);
the Darwin release stays 20.6.0. The host's name,
CPU count, memory size and page size are reported as they are.

- `uname`: Darwin's five 256-byte fields.
- `sysctl` and `sysctlbyname` support these names:
  - `kern.ostype`, `kern.osrelease`, `kern.osproductversion`,
    `kern.version`, `kern.hostname`;
  - `hw.machine`, `hw.ncpu`, `hw.logicalcpu`, `hw.physicalcpu`,
    `hw.activecpu` (and the `_max` forms), `hw.byteorder`, `hw.pagesize`,
    `hw.memsize`;
  - the MIBs `{CTL_KERN, KERN_OSTYPE / OSRELEASE / HOSTNAME}` and
    `{CTL_HW, HW_MACHINE / NCPU / BYTEORDER / PAGESIZE / MEMSIZE}`.

  The calling conventions are Darwin's:
  - a NULL `oldp` returns the size;
  - a buffer that is too small fails with `ENOMEM` (a string is copied as
    far as it fits);
  - setting a value fails with `EPERM`;
  - an unknown name fails with `ENOENT`.

  Integers are written in whichever of 4 or 8 bytes the caller's buffer
  has.
- `_NSGetArgc`, `_NSGetArgv`, `_NSGetProgname` and `_NSGetExecutablePath`
  (Darwin's size rules) come from the process state `quasar run` records
  before any guest code runs. `_NSGetEnviron` returns glibc's `environ`,
  so `setenv` shows up in it.
- `getprogname`, `setprogname`; `issetugid` (from `AT_SECURE`).

## 6. Signals

Darwin and Linux number some signals differently: `SIGUSR1` is 30 on
Darwin and 10 on Linux, `SIGCHLD` is 20 and 17, `SIGBUS` is 10 and 7, and
so on. Darwin's `SIGEMT` (7) and `SIGINFO` (29) have no Linux equivalent.
`kill`, `killpg`, `raise`, `pthread_kill`, the signal sets and the wait
statuses all convert between the two. A signal Linux cannot deliver fails
with `EINVAL`.

- **Handlers** (`sigaction`, `signal`): the guest's handler is recorded,
  and glibc installs a host trampoline. When the Linux signal arrives,
  the trampoline calls the guest handler with the Darwin number.
  - `signal` has BSD semantics: `SA_RESTART`, and the handler stays
    installed.
  - Darwin's 16-byte `struct sigaction` (handler, 32-bit mask, flags) is
    converted. `SA_ONSTACK`, `SA_RESTART`, `SA_RESETHAND`, `SA_NOCLDSTOP`,
    `SA_NODEFER` and `SA_NOCLDWAIT` are supported.
  - `oldact` reports the guest's handler.
- **Not supported**, refused with `ENOTSUP` and a warning:
  - `SA_SIGINFO` handlers. Darwin's `siginfo_t` and `ucontext` differ from
    Linux's and are not converted yet.
  - Handlers for `SIGSEGV`, `SIGBUS`, `SIGILL`, `SIGFPE`, `SIGTRAP` and
    `SIGSYS`. Quasar uses these signals itself, to report guest crashes and
    to trap system calls. `SIG_DFL` and `SIG_IGN` are not refused.
- **Masks:** `sigemptyset`, `sigfillset`, `sigaddset`, `sigdelset`,
  `sigismember` work on Darwin's 32-bit `sigset_t`. `sigprocmask`,
  `pthread_sigmask`, `sigpending` and `sigsuspend` convert sets, and
  `SIG_BLOCK`/`SIG_UNBLOCK`/`SIG_SETMASK` are 1–3 on Darwin and 0–2 on
  Linux.
- **wait:** `wait`, `waitpid` and `wait4` convert the options (Darwin
  `WCONTINUED` is `0x10`) and the status. A signal number in the status
  becomes Darwin's, and Linux's "continued" status `0xffff` becomes
  Darwin's `0x137f`.
- `fork` is bound directly. The child continues under the same runtime.
  `exec` of a Mach-O program is not provided yet (it would need
  `quasar run` to start the new image).

## 7. Threads

- **pthread_create:** each thread is a glibc thread. A host trampoline
  prepares it the way `quasar run` prepares the main thread, then calls
  the start routine with `guest.call`:
  - an alternate signal stack;
  - its own two-page TSD block as `%gs` (slot 0 points to itself);
  - a guest stack with a guard page: the attribute's stack size, or 512
    KiB as on Darwin.
- **Thread end:** when the start routine returns, the thread's key
  destructors run on the guest stack. Then the stack and the TSD block are
  released.
- **pthread_exit** in a guest thread leaves the guest call
  (`guest.leave`, a jump to `quasar_guest_exit`). On the main thread it
  ends that thread through glibc, and the process lives on while other
  threads run, as on Darwin.
- **Crashes:** a crash in a thread is reported like one in `main`: image,
  unslid address, nearest symbol. It ends the process with 128 + signal.
- `pthread_t` values are glibc's. `pthread_self`, `pthread_equal`,
  `pthread_attr_init` / `destroy` / `setstacksize` / `getstacksize`,
  `pthread_getspecific` and `pthread_setspecific` are bound directly.
  - Detach state is translated: Darwin `JOINABLE` 1 and `DETACHED` 2,
    glibc 0 and 1.
  - Return codes are translated: for example `EDEADLK` 35 on Linux is 11
    on Darwin.
  - `pthread_setname_np` names the calling thread, as on Darwin.
  - `pthread_threadid_np` reports the Linux thread id.
  - `pthread_main_np` is provided.
- **Synchronisation objects** keep Darwin's sizes and static
  initialisers. A program can initialise them with
  `PTHREAD_MUTEX_INITIALIZER` and the rest, and allocate them with
  Darwin's sizes:

| Object | Darwin size | glibc object | Static signatures |
|---|---|---|---|
| `pthread_mutex_t` | 64 | at offset 8 (40 bytes) | `0x32AAABA7` normal, `0x32AAABA1` error-checking, `0x32AAABA2` recursive, `0x32AAABA3` first-fit |
| `pthread_cond_t` | 48 | allocated, pointer at offset 8 | `0x3CB0B1BB` |
| `pthread_rwlock_t` | 200 | at offset 8 (56 bytes) | `0x2DA8B3B4` |
| `pthread_once_t` | 16 | state word at offset 8 | `0x30B1BCBA` |
| `pthread_mutexattr_t` | 16 | Quasar's: signature and type | — |

- **Initialisation:** an object with a static signature is set up on
  first use. One thread claims it with a compare-and-swap on the
  signature word, and the others wait until it carries Quasar's "ready"
  signature. An object with neither signature gives `EINVAL`, as an
  uninitialised object does on Darwin.
- **Mutex types:** Darwin `ERRORCHECK` 1 and `RECURSIVE` 2 are glibc's 2
  and 1.
- **Not provided yet:** condition-variable and read-write-lock attributes
  (a non-NULL attribute gives `EINVAL`); process-shared objects;
  `pthread_attr_setstack` (guest stacks are always Quasar's).
- **Keys:** keys are glibc's. Darwin's key type is `unsigned long`. At
  most 1024 keys.

## 8. Raw system calls

`runtime/syscalls.nc` is installed as the trap dispatcher by
`quasar run`. It runs in the SIGSYS handler, on the thread's alternate
signal stack (1 MiB, so that it can map memory). It preserves the
handler's errno. Results follow Darwin's convention: `rax` (and `rdx`)
on success, or the carry flag set and a Darwin errno in `rax`.

| Class | Calls |
|---|---|
| BSD (2) | 1 `exit`, 3 `read`, 4 `write`, 5 `open`, 6 `close`, 20 `getpid`, 24 `getuid`, 25 `geteuid`, 33 `access`, 37 `kill`, 39 `getppid`, 41 `dup`, 43 `getegid`, 47 `getgid`, 73 `munmap`, 74 `mprotect`, 90 `dup2`, 197 `mmap`, 199 `lseek`, 202 `sysctl`, 327 `issetugid`, 338 `stat64`, 339 `fstat64`, 340 `lstat64`, 500 `getentropy` |
| Mach (1) | 26 `mach_reply_port`, 27 `thread_self_trap`, 28 `task_self_trap`, 29 `host_self_trap`: fixed port names. No Mach messaging yet |
| machine-dependent (3) | 3 `thread_fast_set_cthread_self` (the `%gs` base) |

- Every other call still fails with `ENOSYS` and is counted.
  `quasar -vv run` reports the count and the last number.
- **Mappings:** `mmap`, `munmap` and `mprotect`, both the system calls
  and the libSystem functions, go through `memory/space.nc`, so Quasar's
  region map stays right:
  - Darwin's `MAP_ANON` is `0x1000`.
  - An anonymous private mapping is made by `space.map`.
  - A file or shared mapping is placed the same way, then replaced in
    place by the host `mmap` with its flags.
  - A `MAP_FIXED` request over existing guest memory fails with `EINVAL`
    instead of replacing it: this difference is planned to go.

## 9. Dependency reports: `quasar deps PATH`

`deps` opens a program and every library it needs, as `run` would, but
runs nothing and applies no fixups. For each image it lists:

- each dependency and how it is satisfied: Quasar's libSystem subset, a
  library file, or a weak dependency that is missing;
- each distinct imported symbol and what provides it:
  - `libSystem (glibc)`, `libSystem (Quasar runtime)` or
    `libSystem (Quasar)`;
  - a loaded library;
  - `MISSING`, or `missing (weak: bound to 0)`.

The exit status is 0 when everything the program needs is available, and
5 when a symbol is missing. A program that cannot be loaded fails with
`run`'s message and status: an arm64-only binary, a missing library, a
refused feature.

### `quasar deps --survey PATH`

The survey (REAL_APPLICATIONS.md R1) answers a different question: what
stands between a downloaded binary and running it. It maps nothing, and
PATH may also be a dylib. Instead of stopping at the first problem, it
walks the whole dependency closure and records:

- for each image, how it starts (`LC_MAIN`, or `LC_UNIXTHREAD`, refused)
  and the content loading refuses: thread-local variables, Swift
  metadata, `LC_REEXPORT_DYLIB`, encryption, the old Objective-C runtime,
  unaligned segments, more than 32 dependencies;
- each dependency: one of Quasar's providers, a library file, `NOT
  PROVIDED by Quasar` (a macOS install name Quasar lacks), `NOT FOUND` (a
  relative dylib that is not there), or `CANNOT BE LOADED` (a dylib that
  is there but refused, for example an arm64-only one; the reason is in
  the `-v` log);
- only the imports nothing provides: `MISSING`, `missing (weak, bound to
  0)`, or `UNSUPPORTED` (provided as a re-export, through a resolver or
  as a thread-local export), each with the library its ordinal names.

The last line counts images, refusals, libraries that are not available
and missing symbols. The exit status is 0 when nothing stands in the way,
5 otherwise. The input errors are those of `deps`: status 2 for no path or
a missing file, 5 for a file with no x86_64 code or one that is not
Mach-O, and 7 for a malformed file.

## 10. Crash reports

A crash report names the image, the unslid address and, when the image
has a symbol table, the nearest defined symbol at or below it, for example
`./crash address 0x100000f64, _main+0x14`. This applies to the main
thread, initializers and other threads.

## 11. Tests

- `tests/unit/test_runtime.nc` (175 checks) covers:
  - every translation table, in both directions where there is one;
  - the values each table must refuse;
  - the structure conversions on synthetic buffers;
  - `sysctl`'s size, `ENOMEM` and `EPERM` rules;
  - errno messages, including Darwin-only and unknown values;
  - register conversions;
  - the symbol table and providers;
  - `memset_pattern4/8/16`, including a partial last copy;
  - `pthread_cond_destroy` and the old action of a signal with no Linux
    number (`SIGINFO`), which both panicked until Phase 8 found them
    (COMPATIBILITY_REPORT.md §5).
- `tests/validate/programs/threads.c` and `stdio.c` (VALIDATION.md §3)
  compare condition variables, read-write locks, mutex kinds, keys and the
  `FILE` functions with native Linux runs.
- `tests/run/programs/*.c` are built and run by `tests/run/run.sh`, with
  `LC_DYLD_INFO` and with chained fixups:

  | Program | What it checks |
  |---|---|
  | `files` | `open` flags; `O_APPEND` through `F_GETFL`; `F_GETPATH`; `EEXIST`; `lseek`; `pread`; `fstat`/`stat`/`lstat`; a record lock seen by a forked child through `F_GETLK`; directory listing with types; `rename`, `unlink`, `rmdir`; `ENOENT`; `EAGAIN` (35) from an empty non-blocking pipe |
  | `errors` | `strerror` of 35, 11, 88, 0 and 999; `strerror_r` results; `perror` keeping errno |
  | `sysinfo` | `uname`; `sysctlbyname` and `sysctl` values, sizes, `ENOMEM`, `ENOENT`, `EPERM`; `_NSGet*`; `getprogname`; `issetugid`; Mach time; clocks; a bad clock id |
  | `threads` | 4 threads × 20000 increments under a static mutex; results through `pthread_join`; `pthread_once`; key destructors; `pthread_exit`; a static condition variable; attributes and `%gs` in a new thread; recursive and error-checking mutexes; `trylock`; an uninitialised mutex; a static read-write lock |
  | `signals` | `signal` and `raise`; `sigaction` and `kill`; `oldact`; blocking, pending and unblocking; `SIGCHLD` and the exit status of a forked child; a child killed by `SIGUSR2` seen as 31; `SA_SIGINFO` and `SIGSEGV` handlers refused; a bad signal; `SIG_IGN` |
  | `syscalls` | raw `getpid`, `write`, a failing `open` (carry, `ENOENT`), an unknown call (`ENOSYS`), `task_self_trap`, `getentropy` and its size limit, raw `mmap`/`munmap`, and the libSystem `mmap` with good and bad flags |
  | `thread-crash` | a crash in a second thread: status 139 and the report with `_boom+0x...` |

  `deps` is checked on these programs and on the Phase 4 fixtures: a
  missing symbol (status 5), a weak library, a missing library, an
  arm64-only binary and no path. `deps --survey` is checked on a program
  and its library, a dylib given directly, a missing symbol, thread-local
  variables, a library Quasar does not provide, a missing and an arm64-only
  library, a missing weak library, an arm64-only program, damaged fixups,
  a thread-local variable imported from a library and a Swift-named
  section (both fixup encodings where it matters).
- `tests/cli/run.sh` covers `deps`'s and `deps --survey`'s argument
  handling and non-Mach-O input.
- `tests/realapps/run.sh` checks the survey of eight real application
  binaries against `tests/realapps/expected/` (REAL_APPLICATIONS.md).

## 12. Not done yet

- Darwin `FILE` layout (code using `getc`/`putc` macros, or `__sF`).
- `SA_SIGINFO` handlers and Darwin's `siginfo_t`/`ucontext`.
- Thread-local variables (`_tlv_bootstrap`). Programs using them are
  still refused at load.
- `exec*` and `posix_spawn` of Mach-O programs.
- Mach messaging (`mach_msg`), `vm_allocate`, and other Mach interfaces
  beyond the port-name traps.
- Condition-variable and read-write-lock attributes, process-shared
  objects.
- `MAP_FIXED` replacing existing guest mappings.
- The commpage contents.
- Sockets and networking, `poll`/`select`/`kqueue`, locale and `ctype`
  (Darwin's `ctype` macros read `_DefaultRuneLocale`).
