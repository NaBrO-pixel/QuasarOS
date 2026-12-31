# Installed applications: `quasar list` and `quasar open`

This is the application registry of the QuasarOS integration (milestone I3
in `../../../docs/INTEGRATION.md`). It answers two questions: which
applications are installed, and which program to run for a name.

What it does not change: Quasar still runs only command-line x86_64 Mach-O
programs within the documented subsets (LOADING.md, RUNTIME.md,
FRAMEWORKS.md). A graphical macOS application installed this way is listed,
but it does not run: there are no AppKit classes and only a subset of
Foundation (FOUNDATION.md), and there is no window system
(COMPATIBILITY_REPORT.md §6).

## 1. Model

On macOS an application is installed by copying its `.app` bundle into an
Applications directory and removed by deleting it. Quasar does the same:

- The registry is the list of applications directories, scanned each time
  a command needs it. There is no database or cache, so nothing can go
  stale and nothing needs repairing.
- A bundle is a directory named `NAME.app` with `Contents/Info.plist`
  (Apple's published bundle structure). Its executable is
  `Contents/MacOS/<CFBundleExecutable>`.
- Entries that are not bundles are ignored: files, names that do not end
  in `.app`, `.app` with nothing before it, and names that start with `.`.

## 2. Where applications are installed

The search path is the `applications` configuration key: absolute
directories separated by `:`. Its default, in order:

| Directory | For |
|---|---|
| `<prefix>/Applications` (default `~/.local/share/quasar/Applications`) | the user's own applications |
| `/usr/local/lib/quasar/Applications` | applications an administrator installs by hand (Debian Policy §9.1.2 keeps `/usr/local` for them) |
| `<install>/lib/quasar/Applications`, where `<install>` is the directory above the one holding the `quasar` program (`/usr` for `/usr/bin/quasar`) | applications installed by packages; not repeated when `<install>` is `/usr/local` |

The program's location comes from `/proc/self/exe`, so a symbolic link to
`quasar` still finds its installation. Directories that do not exist are
skipped; a search-path entry that is a file is skipped with a warning.
`quasar config` shows the effective path and where it came from.

Setting `applications` replaces the whole default. Each directory must be
absolute; an empty entry (`/a::/b`, a leading or trailing `:`) is a
configuration error (status 3), as is a duplicate key or a directory
name with a control character.

## 3. `quasar list [--tsv]`

Lists every bundle in search order and, within a directory, by name
(bytewise). For each bundle:

- **name:** the bundle's file name without `.app`;
- **version:** `CFBundleShortVersionString`, or `-`;
- **identifier:** `CFBundleIdentifier`, or `-`;
- **status:** `x86_64` when the executable is a 64-bit x86 Mach-O program
  (`MH_EXECUTE`), the one kind `quasar run` loads. Otherwise, what is
  wrong: `no Contents/Info.plist`, `Info.plist is not a property list`
  (in none of the three formats, or not a dictionary), `Info.plist has no usable
  CFBundleExecutable` (missing, or not a plain file name, such as
  `../x`), `executable missing`, `arm64 (not supported)`, `universal
  binary without x86_64 code (not supported)`, `32-bit Mach-O (not
  supported)`, `not a Mach-O executable`. A universal executable is
  described by its x86_64 slice (since REAL_APPLICATIONS.md R2);
- **shadowed:** an earlier bundle has the same name or the same identifier,
  so `open` never picks this one;
- the bundle's path.

`x86_64` does not promise that the program runs. Whether Quasar provides
every function it imports is checked by `quasar deps`, which loads the
program into the guest address space. `list` does not do that, because one
process can load only one program.

`--tsv` prints one line per bundle with seven tab-separated fields: name,
identifier, version, status (or `shadowed`), bundle path, executable path,
and kind: `graphical` when the status is `x86_64` and the executable
loads AppKit or Cocoa (an `LC_LOAD_DYLIB` or `LC_LOAD_WEAK_DYLIB` whose
install name has `/AppKit.framework/` or `/Cocoa.framework/`), else
`command-line`. The desktop starts graphical applications without a
terminal (DESKTOP.md DD-12 in the QuasarOS repository). The kind is read
from the load commands only; a damaged list of load commands gives
`command-line`, and `quasar run` reports the damage. Missing values are
empty fields. (Before A10 the format had six fields; readers accept
both.) Bundles whose names contain a control
character (a byte below 0x20, or 0x7f: tabs and newlines would break this
format, and no launcher can show them) are skipped by every command, with
a warning. `quasar-app-entries` (`desktop/README.md` in the QuasarOS
repository) reads this format to make desktop entries.

## 4. `quasar open NAME [ARGS...]`

Runs the first bundle in search order whose name or identifier is exactly
`NAME`. Matching is case-sensitive, and `Hello.app` does not match the
bundle `Hello`. The program receives `ARGS`, including arguments that look
like options, and the exit status is the program's, as for `quasar run`.

| Case | Status |
|---|---|
| no `NAME` | 2 |
| no bundle matches | 2 |
| the bundle's status is not `x86_64` | 5, with the status as the reason |
| a configuration error | 3 |

## 5. Alternatives considered

1. **A database of installed applications**, updated by an install
   command. It can disagree with the disk, needs locking and repair, and
   macOS has no such step. Rejected.
2. **Desktop entries (`.desktop` files) as the registry.** These are for
   the desktop (brief §11) and come later. They can be generated from this
   registry; they should not replace it.
3. **Scanning the directories on each use (chosen).** It is simple and
   always correct. The cost is one directory read and one `Info.plist` per
   bundle on each command, which is small for the number of applications
   one system has.

## 6. Tests

- `tests/unit/test_registry.nc`: name ordering, directory listing (sorted,
  without `.` and `..`, with errors for missing directories and files),
  the program's path, every case of the default search path, and empty and
  missing search paths.
- `tests/unit/test_config.nc`: the `applications` key, accepted and
  rejected (relative, empty entry, leading or trailing `:`, duplicate).
- `tests/apps/run.sh`: builds bundles around x86_64 Mach-O programs made
  with clang and ld64.lld, checks `list` and `list --tsv` exactly (with
  programs loading stub dylibs named AppKit and, weakly, Cocoa, listed
  graphical, one with a damaged load command, listed command-line, a
  universal executable with an x86_64 slice, which `open` runs, and one
  with only an arm64 slice, which it refuses), and
  checks that `open` runs the right program with its arguments and exit
  status. The negative cases cover every status above, shadowing by name
  and by identifier, search order, entries that are not bundles, a search
  entry that is a file, unknown, wrongly-cased and `.app`-suffixed names,
  the default path from `HOME` and from the program's location, and a
  symbolic link to the program.
- `tests/cli/run.sh`: `list` and `open` with nothing installed, their usage
  errors, and the configuration errors.

## 7. Not done yet

- Localized names (`CFBundleDisplayName`, `InfoPlist.strings`) and icons.
  These are for the desktop (brief §11).
- Opening documents by type, and URL schemes.
