# Mach-O inspection (Phase 2)

`quasar inspect` reads a Mach-O file, or the executable of an `.app`
bundle, and reports what it contains. It maps the file read-only and never
loads or runs anything.

```bash
quasar inspect PATH
quasar inspect --symbols PATH       # also list every symbol
quasar inspect --objc PATH          # also list the Objective-C metadata (O1)
quasar inspect --arch x86_64 PATH   # one slice of a universal file
```

## Sources

The parser was written from the publicly documented Mach-O format: the
structure layouts and constants in `mach-o/loader.h`, `mach-o/fat.h`,
`mach-o/nlist.h` and `mach-o/fixup-chains.h`, as published in Apple's open
source releases (APSL-2.0). Only layouts and constant values were taken
from them; no code was copied. No Apple SDK, binary or proprietary document was used,
and the test fixtures are built from C with LLVM's clang and ld64.lld.

## Modules

| Module | Contents |
|---|---|
| `system/mapfile.nc` | `kind_of` (missing, regular, directory, other) and a read-only `mmap` of a regular file, unmapped on drop |
| `macho/bytes.nc` | bounds-checked reads: `fits`, `u16_at`/`u32_at`/`u64_at` in either byte order, `cstr`, `name16`, `printable` |
| `macho/format.nc` | magic numbers, CPU types, file types, header flags, every `LC_*` command, platforms, `nlist` and chained-import constants, `Version` |
| `macho/parse.nc` | the parser: containers, slices, headers, the load-command walk and decoders for the commands below |
| `macho/objc.nc` | the Objective-C metadata reader (OBJC_RUNTIME.md §7, O1), reading pointer fields through `fixups.each` |
| `loader/bundle.nc` | `Contents/Info.plist` (XML, binary or OpenStep, read by `support/plist.nc`) → `CFBundleExecutable` → `Contents/MacOS/<name>` |
| `cli/inspect.nc` | the report |

Every offset and length is checked against the file, the slice or the load
command before it is read. Structures that are not checked again (sections
of a validated segment, entries of a validated symbol table) are only read
after their container was validated.

## What is read

- **Containers:** thin files and universal files (`fat_arch` and
  `fat_arch_64`, at most 30 entries). Each slice must lie inside the file
  and must not overlap the universal header. The slice's CPU type must match
  its header.
- **Headers:** 32- and 64-bit, little- and big-endian: CPU type and
  subtype, file type, flags (by name), command count and size.
- **Load commands:** every command is walked. `cmdsize` must be at least 8,
  a multiple of 8 (64-bit) or 4 (32-bit), and inside `sizeofcmds`;
  `sizeofcmds` must fit in the slice. Unknown commands are counted and
  reported, not rejected.
- **Decoded commands:**
  - `LC_SEGMENT`, `LC_SEGMENT_64` and their sections (name, address,
    size, offset, alignment, protections; file ranges are checked);
  - the dylib commands (`LC_LOAD_DYLIB`, `LC_ID_DYLIB`,
    `LC_LOAD_WEAK_DYLIB`, `LC_REEXPORT_DYLIB`, `LC_LAZY_LOAD_DYLIB`,
    `LC_LOAD_UPWARD_DYLIB`): install name and versions;
  - `LC_LOAD_DYLINKER`, `LC_ID_DYLINKER`, `LC_DYLD_ENVIRONMENT`, `LC_RPATH`;
  - `LC_MAIN` and the `rip` of an x86_64 `LC_UNIXTHREAD`;
  - `LC_UUID`, `LC_BUILD_VERSION`, `LC_VERSION_MIN_*`, `LC_SOURCE_VERSION`;
  - `LC_SYMTAB` (with range checks), `LC_DYSYMTAB` counts;
  - `LC_DYLD_INFO`/`LC_DYLD_INFO_ONLY` (sizes of the opcode streams);
  - `LC_DYLD_CHAINED_FIXUPS` (header and imports, formats 1–3);
  - `LC_ENCRYPTION_INFO`/`_64`;
  - the linkedit data commands (`LC_CODE_SIGNATURE`,
    `LC_FUNCTION_STARTS`, `LC_DATA_IN_CODE`, `LC_DYLD_EXPORTS_TRIE`, ...)
    as an offset and size inside the slice.
- **Symbols:** counts by kind; with `--symbols`, every non-debugging
  symbol with its address, `nm`-style letter and, for undefined symbols
  in two-level-namespace images, the library it comes from.
- **Chained-fixup imports:** each name, library and weak flag.
- **Objective-C metadata** (x86_64 images; with `--objc`, otherwise only
  a note that it is there): the image info; each class with its
  superclass (local, or imported and from which library), flags, instance
  size, ivars (offset, size, alignment), properties, protocols and
  instance and class methods (name and type encoding; absolute and
  relative method lists); categories; protocols with their required and
  optional methods; selector, class and superclass references; classes
  with `+load`. Pointer fields are read through the image's fixups (both
  encodings), so a field bound to another image shows the imported
  symbol. Every address, string and list is checked; a problem makes the
  exit status 7. The 32-bit runtime's `__OBJC` segment is reported as
  unsupported.
- **Bundles:** a directory with `Contents/Info.plist`; the executable named
  by the string value of `CFBundleExecutable` (Info.plist in any of the
  three property-list formats). The name must be a plain file name (no
  `/`, `.` or `..`).

## Exit statuses

| Status | When |
|---|---|
| 0 | every slice shown is well-formed |
| 2 | usage error (no path, two paths, unknown option) |
| 4 | the file cannot be read, or a bundle's executable is missing |
| 5 | not a Mach-O file (ELF, PE, script, archive, Java class and others are named), a directory that is not a bundle, `--arch` naming a slice the file lacks |
| 7 | a malformed file: every structural problem is printed as `problem:`; an `Info.plist` that is not a property list, or whose `CFBundleExecutable` is missing or not a string |

## Not shown by inspection

- **Exports trie** (`LC_DYLD_EXPORTS_TRIE`, export part of `LC_DYLD_INFO`):
  decoded since Phase 4 (`macho/exports.nc`); inspection shows its size and
  the number of exports, and a malformed trie is a problem (exit 7).
- **dyld bind and rebase opcodes** (`LC_DYLD_INFO`) and **chained-fixup
  pointer chains**: decoded since Phase 4 (`macho/fixups.nc`) for the
  loader; inspection shows only the stream sizes and the import table.
  Malformed streams are reported by `quasar run` (exit 7).
- **Compressed chained-fixup symbol names** (`symbols_format` 1, zlib):
  reported as unsupported.
- **Chained fixups in big-endian images:** reported as unsupported (none
  are produced in practice).
- **Code signatures:** the blob is located but not parsed or verified.
- **Static archives (`.a`):** not Mach-O images; reported as "it is an ar
  archive" (exit 5). Their members are not inspected.

Inspection only reads files. Whether an executable can run depends on the
loader's supported subset and on the symbols it imports (`LOADING.md`):
`quasar run` checks both when it loads, and refuses with the reason.

## Tests

- `tests/unit/test_macho.nc` builds images byte by byte and checks:
  - valid thin, universal, 32-bit big-endian and 64-bit little-endian
    images;
  - rejection of truncated headers, `cmdsize` below 8 or misaligned, too
    many commands, `sizeofcmds` past the image, empty or truncated fat
    tables, Java-like `0xcafebabe` files, slices past the file or over the
    header, `lc_str` offsets outside their command, unterminated strings,
    symbol and string tables past the image, unknown chained-import
    formats and import tables past their data;
  - `Info.plist` values in the XML, binary and OpenStep formats, and their errors.
- `tests/macho/run.sh` (`make macho-test`) builds an x86_64 and an arm64
  executable, a stand-in `libSystem.B.dylib`, a chained-fixups executable,
  a universal file, an i386 object and three bundles. It compares
  dependencies, headers, sections, symbols and the UUID with
  `llvm-objdump` and `llvm-nm`, then damages copies of the files and
  checks each is rejected. Without clang and ld64.lld it prints SKIP.
- `tests/unit/test_objc.nc` builds an image with Objective-C metadata
  byte by byte (a root class, absolute and relative method lists, ivars,
  properties, a category, a protocol) and checks what the reader returns,
  then 17 damaged variants (lists past their segment, names outside the
  image or unterminated, entry sizes too small, loaded-image list flags,
  relative offsets out of the image, instance start past size, no data,
  unnamed methods, ivar alignment, short protocols, duplicate and
  misaligned sections, short image info, the old runtime's segment).
- `tests/objc/run.sh` (`make objc-test`) builds Objective-C programs (a
  class hierarchy with a category, protocol, properties, `super` and
  `+load`; an ARC program with weak properties, blocks and
  `@synchronized`; a root class; a dylib) for macOS 10.13, 11 and 14 with
  both fixup encodings, against stand-in libSystem and libobjc dylibs
  written in C, plus a class with a relative method list written in
  assembly. It checks the report's lines, that both encodings give the
  same report, that the class and category methods and the class count
  agree with `llvm-objdump --objc-meta-data` (dyld-info images: llvm-objdump
  18 does not follow chained fixups or decode protocols), and that four
  damaged copies give status 7.
- `tests/cli/run.sh` covers `inspect` usage errors and non-Mach-O input.

ld64.lld cannot link i386, so no 32-bit *executable* fixture is built; the
i386 object and the synthetic big-endian 32-bit image cover the 32-bit
paths.
