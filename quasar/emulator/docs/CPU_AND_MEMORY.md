# CPU and memory foundation (Phase 3)

Phase 3 implements the execution strategy chosen in `ARCHITECTURE.md` §2
(native x86_64 execution) and the guest address space of §5. The Phase 4
loader (`LOADING.md`) runs Mach-O programs on this layer, and the Phase 5
runtime (`RUNTIME.md`) translates a subset of Darwin system calls. The layer itself is tested by running
real x86_64 machine code.

## Architecture coverage

| Guest code | Host | Status |
|---|---|---|
| x86_64 | x86_64 Linux | **Runs natively.** Calls, faults, `%gs` TSD access and Darwin syscall trapping are implemented and tested. |
| x86_64 | aarch64 Linux | Not supported: needs binary translation (not scheduled). |
| arm64 / arm64e | any | Not supported (`ARCHITECTURE.md` §2.1). `quasar inspect` reads such files. |
| i386, ppc, ppc64 | any | Not supported, and not planned. |

Instruction coverage is the host CPU's: Quasar does not decode or emulate
instructions. An instruction the host lacks (for example AVX-512) ends the
guest call with SIGILL and its address; it is not emulated.

Host requirements:
- x86_64 Linux with 4 KiB pages (checked by `space.init`);
- `MAP_FIXED_NOREPLACE` (Linux 4.17+; `quasar doctor` maps the image base,
  `__PAGEZERO` and the commpage);
- seccomp filters with `SECCOMP_FILTER_FLAG_TSYNC` (Linux 3.17+;
  `quasar doctor` checks seccomp trapping, `trap.install` reports a missing
  TSYNC);
- `arch_prctl(ARCH_SET_GS)` (`quasar doctor` reads the `%gs` base);
- a PIE `quasar` binary, so the low 4 GiB are free for `__PAGEZERO`.
  `ncc` links PIE executables.

## Memory (`memory/`)

### Layout

| Range | Region kind | Protection | Made by |
|---|---|---|---|
| `vm.mmap_min_addr` (at least 4 KiB) – `0x100000000` | `PageZero` | none | `space.init` |
| `0x100000000` and up | `Image` (Phase 4) | per segment | `space.map`, `Exact` or `Preferred` |
| kernel-chosen | `Anonymous`, `Image` (slid) | any | `space.map`, `Anywhere` |
| kernel-chosen | `Stack` + `Guard` (one page below) | rw / none | `space.stack` |
| `0x7fffffe00000` – `+4 KiB` | `Commpage` | read | `space.init` |

The commpage is reserved and zero-filled; its contents (the fields
libSystem reads) are not set yet (RUNTIME.md §12). Mach `VM_PROT_*` and Linux `PROT_*` use the
same bits, so protections pass through unchanged.

### `memory/regions.nc`

A sorted array of disjoint, page-aligned regions with protection, kind and
an owner name (up to 40 bytes). Its capacity is fixed at 1024 and the array
is never reallocated, so the fault handler can search it without locking.

- `insert` rejects empty, unaligned and overlapping regions.
- `remove` and `protect` split regions at the range's ends, as `munmap`
  and `mprotect` split kernel mappings.
- `protect` merges neighbours that become identical.
- `find` and `first_overlap` are binary searches.
- Every operation either completes or changes nothing. A split that would
  exceed the capacity is refused before anything is modified.

### `memory/space.nc`

The process's guest address space. Every guest mapping is made through it,
so the region map always matches the kernel.

- `init(mmap_min_addr)` reserves `__PAGEZERO` and the commpage. It can run
  once; `reset` undoes everything, for tests.
- Before `init`, `quasar run` and `quasar deps` call
  `host.ensure_fixed_free(COMMPAGE, ...)`. The host's randomized
  main-thread stack can rarely cover `0x7fffffe00000`; then Quasar prints
  a note on stderr and executes `/proc/self/exe` again with the same
  arguments and `ADDR_NO_RANDOMIZE` set in its personality (what
  `setarch -R` does), which puts the stack at the top of the address
  space. The personality is inherited, so a guest's child processes also
  run without address randomization. If the address is taken while
  randomization is already off, the run is refused with exit status 5.
  The test hook `QUASAR_TEST_FIXED_TAKEN=random|always` simulates the
  collision (`tests/run/run.sh`).
- `map(Request)`: anonymous, zero-filled memory.
  - `Exact` maps at the address with `MAP_FIXED_NOREPLACE`. It fails if a
    guest region or any host mapping is there.
  - `Preferred` tries the address and falls back to `Anywhere`. This is
    how a PIE image will be slid.
  - `Anywhere` lets the kernel choose.
  - `PageZero` and `Commpage` regions cannot be requested.
- `protect` and `unmap` apply only to ranges entirely covered by guest
  regions, and never to `__PAGEZERO` or the commpage.
- `stack(size, name)` maps a stack with an inaccessible guard page below
  it. Its top is 16-byte aligned.
- `lookup(addr)` takes no lock, so a signal handler can call it.
- A mutex serialises changes, so guest threads can map concurrently.
  Mappings a guest makes (`mmap`, raw or through libSystem) go through
  `space` too (RUNTIME.md §8).

## CPU (`cpu/`)

### `cpu/guest.nc`: calls into guest code

`guest.call(entry, args[6], stack_top)` runs guest code on the host CPU:

1. The assembly stub `quasar_guest_call` saves `rbp`, `rbx`, `r12`–`r15`
   and the host `rsp` in a `Frame`.
2. It switches to the guest stack, which must be 16-byte aligned, and
   loads the six System V argument registers. macOS and Linux share this
   calling convention.
3. It calls `entry`, with `rax` (the variadic vector count) and `rbp`
   zeroed.
4. When the guest returns, `quasar_guest_exit` restores the host stack and
   registers and the call returns `ok(rax)`.

Guest code can call host functions through ordinary pointers; Quasar's
runtime shims are reached this way (RUNTIME.md §1). `guest.leave(value)`
ends the innermost guest call as if the guest had returned (`pthread_exit`). A host function can call
`guest.call` again on another stack. Each thread keeps its innermost
active `Frame` in a `@thread_local` static.

**Faults.**
- `guest.install()` handles SIGSEGV, SIGBUS, SIGILL, SIGFPE and SIGTRAP
  on an alternate signal stack, which `guest.prepare_thread()` creates
  once per thread. A guest stack overflow can therefore still be handled.
- A fault is the guest's when this thread is inside `guest.call` and the
  faulting instruction is in a guest region or in `__PAGEZERO` (a jump
  through NULL).
- For a guest fault, the handler records the signal, `si_code`, the
  faulting address, `rip` and `rsp`. It then resumes the thread at
  `quasar_guest_exit` and the call returns `err(Fault)`. Quasar keeps
  running, and the same thread can call guest code again.
- Any other fault (a bug in Quasar, or in a host function the guest
  called) restores the default action, and the process ends with that
  signal. Quasar never hides its own crashes.

**`%gs`.** `set_gs_base` and `gs_base` use `arch_prctl`. Darwin x86_64
code reaches its thread-specific data (TSD) through `%gs`; glibc uses
`%fs` and never reads `%gs`. Each guest thread gets a TSD block whose slot
0 points to itself (RUNTIME.md §7); other slots are not set.

**Limits.**
- A guest that breaks the ABI by returning with a changed `r12` corrupts
  the host stack. A faulting guest cannot do this: the handler resets
  `r12`.
- The x87 control word and MXCSR are not restored after a guest call.
- Signals the guest handles itself go through the runtime's trampoline
  (RUNTIME.md §6); the fault signals stay Quasar's.
- The alternate signal stack is 1 MiB: it also runs the system-call
  dispatcher.

### `cpu/trap.nc`: Darwin system calls

`trap.install()` applies a seccomp filter to every thread (TSYNC). The
filter traps any system call numbered `0x1000000` or above; Darwin's
classes are Mach 1, BSD 2, machine-dependent 3 and diagnostics 4, and no
Linux number is that large. The SIGSYS handler then:

1. decodes the class and number, and the arguments from `rdi`, `rsi`,
   `rdx`, `r10`, `r8`, `r9`;
2. calls the dispatcher (`trap.set_dispatcher`);
3. writes the result in XNU's convention: on success `rax` (and `rdx`)
   with the carry flag clear; on failure a positive Darwin errno in `rax`
   with the carry flag set.

Linux-numbered system calls, from glibc or from the guest, are not
affected. The filter cannot be removed, so `quasar` installs it only
when it runs a guest (`quasar run`, Phase 4). Without a dispatcher every call fails with
`ENOSYS` (78) and is counted (`trap.unhandled`, `trap.last_unhandled`).
`quasar run` sets the runtime's dispatcher (`runtime/syscalls.nc`), which
translates a subset and counts the rest the same way.

## Tests

All tests run real machine code. The encodings were produced with
`llvm-mc`, and each is listed in the test next to its instructions.

| Test | Checks |
|---|---|
| `test_regions` (41) | ordering, overlap and alignment rejection, edge lookups, coverage, splitting on remove and protect, merging, holes, capacity (including splits refused at capacity without changes) |
| `test_memory` (47) | `__PAGEZERO` and commpage reservation, exact, preferred (slid) and anywhere mappings, rejected overlaps and bad requests, protection splits and merges, unmapping with holes, reserved regions protected, stacks with guard pages, reset. Every mapping is checked in `/proc/self/maps`. |
| `test_cpu` (74) | arguments in all six registers, return values, stack alignment at entry, 1000 calls in a row, `%gs` reads and writes of TSD slots, guest calls into host functions, nested guest calls and nested faults, and faults: `__PAGEZERO` read, NULL read, `ud2`, `int3`, division by zero, jump to NULL, write to code, stack overflow into the guard page, fault with clobbered callee-saved registers. Also: the handlers keep working after repeated faults, and a host fault during a guest call still kills the process (checked in a child). |
| `test_trap` (24) | ENOSYS without a dispatcher, decoding of class, number and arguments (`r10`, not `rcx`), carry flag set and cleared, second return value in `rdx`, Linux syscalls not trapped, a thread created before `install` is filtered too |

`test_cpu`, `test_memory` and `test_regions` also pass when built at `-O0`.
