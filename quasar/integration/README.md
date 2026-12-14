# Quasar integration files

The files that connect the Quasar emulator (`../emulator/`) to a Debian
system. The Debian package `quasar-integration` installs them. Nothing here
is part of the emulator, which builds and runs without them.

| Path | Installed as | Purpose |
|---|---|---|
| `bin/quasar-exec.in` | `/usr/libexec/quasar/quasar-exec` | binfmt_misc interpreter: `quasar run PROGRAM ARGS...` |
| `binfmt/quasar-macho.conf.in` | `/usr/lib/binfmt.d/quasar-macho.conf` | the rule for systemd-binfmt |
| `binfmt/quasar-macho.in` | `/usr/share/binfmts/quasar-macho` | the same rule for binfmt-support (`update-binfmts`) |
| `tests/` | — | checks (`make test`) |

`make install PREFIX=... DESTDIR=...` writes the files. The paths inside
them come from `PREFIX`.

## What runs directly

With the package installed, an x86_64 Mach-O executable with execute
permission starts like a native program:

```
$ quasar-cc -o hello /usr/lib/quasar/sdk/samples/c/hello.c -framework Foundation
$ ./hello Ada
Hello, Ada! (3 characters)
```

The kernel hands the file to `quasar-exec`, which runs `quasar run`. The
program's exit status is returned. If Quasar refuses the program, its own
status is returned instead (docs/LOADING.md: 4 cannot load, 5 missing
symbol, ...). Only what `quasar run` supports runs this way
(`../emulator/docs/COMPATIBILITY_REPORT.md`).

## The rule

The rule compares the first 16 bytes of the file (`M` type, offset 0):

| Bytes | Field | Value | Mask |
|---|---|---|---|
| 0–3 | magic | `MH_MAGIC_64` (`cf fa ed fe`) | all bits |
| 4–7 | CPU type | `CPU_TYPE_X86_64` (`07 00 00 01`) | all bits |
| 8–11 | CPU subtype | any | none |
| 12–15 | file type | `MH_EXECUTE` (`02 00 00 00`) | all bits |

These rules follow from that:
- **Not matched:**
  - object files, dylibs and bundles;
  - arm64 and 32-bit Mach-O.
- **Fat (universal) files are not matched either.** Their magic
  `ca fe ba be` is also the magic of Java class files, which other
  packages register. `quasar run` still runs the x86_64 slice of a fat
  file.
- **No flags are set:**
  - The program runs with the caller's credentials. `C` is not set, so
    setuid bits are ignored.
  - The interpreter is looked up when the program starts. `F` is not set.
- The path the kernel passes becomes the program's `argv[0]`.

## Registration

| System | When it is registered |
|---|---|
| binfmt-support installed | the package's postinst runs `update-binfmts --import quasar-macho`; binfmt-support registers it at boot |
| systemd, no binfmt-support | the postinst runs `systemd-binfmt` on the file; `systemd-binfmt.service` registers it at boot |
| neither | at the next boot that has one of them |

The prerm removes the rule, through `update-binfmts` and directly in
`/proc/sys/fs/binfmt_misc`. The scripts are in `../../debian/`.

Two other packages register binfmt rules the same way in Debian 13:
`llvm-18-runtime` uses binfmt-support, and `libpython3.13-minimal` ships
a `binfmt.d` file. Quasar ships both formats.

## Tests

`make test QUASAR=... SDK=... [WORK=dir]` runs `tests/run.sh`:

1. **Install:**
   - the installed files and their modes;
   - template substitution;
   - that both formats state the same rule.
2. **Matching:** the kernel's comparison is reimplemented in the script.
   - It must match an executable built with the SDK, also with another
     CPU subtype.
   - It must not match:
     - a Mach-O object, dylib or bundle;
     - arm64, i386, fat or big-endian PowerPC headers;
     - a truncated header;
     - a script, or an ELF file.
3. **`quasar-exec`:**
   - arguments are passed through, including empty ones and ones with
     spaces;
   - `argv[0]` is the program's path;
   - the program's exit status is returned;
   - Quasar's own status is returned for files it refuses, and for a
     missing file.
4. **Live:** when `/proc/sys/fs/binfmt_misc/register` is writable, the
   rule is registered under a test name.
   - A program then starts directly.
   - An executable Mach-O object file is refused by the kernel.
   - The entry is removed afterwards.
   - Otherwise this step is reported as SKIP.

The Debian package build runs these tests. The installed package is
tested by `../packaging/tests/installed.sh`.
