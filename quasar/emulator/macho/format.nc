// emulator.macho.format: Mach-O constants and their names, as published in
// Apple's open-source <mach-o/loader.h>, <mach-o/fat.h>, <mach-o/nlist.h>,
// <mach-o/fixup-chains.h> and <mach/machine.h> (APSL-2.0 headers, used here
// only as the specification of the file format; no code is copied).
@mode(controlled) module emulator.macho.format;
import core.fmt;

public constexpr u32 MH_MAGIC = 0xfeedface;
public constexpr u32 MH_CIGAM = 0xcefaedfe;
public constexpr u32 MH_MAGIC_64 = 0xfeedfacf;
public constexpr u32 MH_CIGAM_64 = 0xcffaedfe;
public constexpr u32 FAT_MAGIC = 0xcafebabe;    // big-endian on disk
public constexpr u32 FAT_MAGIC_64 = 0xcafebabf;

public constexpr u64 MACH_HEADER_SIZE = 28;
public constexpr u64 MACH_HEADER_64_SIZE = 32;
public constexpr u64 FAT_HEADER_SIZE = 8;
public constexpr u64 FAT_ARCH_SIZE = 20;
public constexpr u64 FAT_ARCH_64_SIZE = 32;
// More slices than this in a 0xcafebabe file means it is not a universal
// binary (a Java class file has the same magic and a version here).
public constexpr u32 FAT_MAX_ARCHS = 30;

// CPU types (<mach/machine.h>).
public constexpr u32 CPU_ARCH_ABI64 = 0x01000000;
public constexpr u32 CPU_ARCH_ABI64_32 = 0x02000000;
public constexpr u32 CPU_TYPE_X86 = 7;
public constexpr u32 CPU_TYPE_X86_64 = 0x01000007;
public constexpr u32 CPU_TYPE_ARM = 12;
public constexpr u32 CPU_TYPE_ARM64 = 0x0100000c;
public constexpr u32 CPU_TYPE_ARM64_32 = 0x0200000c;
public constexpr u32 CPU_TYPE_POWERPC = 18;
public constexpr u32 CPU_TYPE_POWERPC64 = 0x01000012;
public constexpr u32 CPU_SUBTYPE_MASK = 0xff000000;

public str<'static> cpu_name(u32 cputype, u32 cpusubtype) {
    u32 sub = cpusubtype & ~CPU_SUBTYPE_MASK;
    if (cputype == CPU_TYPE_X86_64) return sub == 8 ? "x86_64h" : "x86_64";
    if (cputype == CPU_TYPE_X86) return "i386";
    if (cputype == CPU_TYPE_ARM64) return sub == 2 ? "arm64e" : "arm64";
    if (cputype == CPU_TYPE_ARM64_32) return "arm64_32";
    if (cputype == CPU_TYPE_ARM) return "arm";
    if (cputype == CPU_TYPE_POWERPC) return "ppc";
    if (cputype == CPU_TYPE_POWERPC64) return "ppc64";
    return "unknown";
}

// File types.
public constexpr u32 MH_OBJECT = 1;
public constexpr u32 MH_EXECUTE = 2;
public constexpr u32 MH_DYLIB = 6;
public constexpr u32 MH_DYLINKER = 7;
public constexpr u32 MH_BUNDLE = 8;

public str<'static> filetype_name(u32 t) {
    switch (t) {
        case 1: return "MH_OBJECT (relocatable object)";
        case 2: return "MH_EXECUTE (executable)";
        case 3: return "MH_FVMLIB (fixed VM library)";
        case 4: return "MH_CORE (core dump)";
        case 5: return "MH_PRELOAD (preloaded executable)";
        case 6: return "MH_DYLIB (dynamic library)";
        case 7: return "MH_DYLINKER (dynamic linker)";
        case 8: return "MH_BUNDLE (bundle)";
        case 9: return "MH_DYLIB_STUB (library stub)";
        case 10: return "MH_DSYM (debug symbols)";
        case 11: return "MH_KEXT_BUNDLE (kernel extension)";
        case 12: return "MH_FILESET (file set)";
        default: return "unknown";
    }
}

// Header flag i (0..31) or "" when the bit has no name.
public str<'static> flag_name(u32 bit) {
    switch (bit) {
        case 0: return "NOUNDEFS";
        case 1: return "INCRLINK";
        case 2: return "DYLDLINK";
        case 3: return "BINDATLOAD";
        case 4: return "PREBOUND";
        case 5: return "SPLIT_SEGS";
        case 6: return "LAZY_INIT";
        case 7: return "TWOLEVEL";
        case 8: return "FORCE_FLAT";
        case 9: return "NOMULTIDEFS";
        case 10: return "NOFIXPREBINDING";
        case 11: return "PREBINDABLE";
        case 12: return "ALLMODSBOUND";
        case 13: return "SUBSECTIONS_VIA_SYMBOLS";
        case 14: return "CANONICAL";
        case 15: return "WEAK_DEFINES";
        case 16: return "BINDS_TO_WEAK";
        case 17: return "ALLOW_STACK_EXECUTION";
        case 18: return "ROOT_SAFE";
        case 19: return "SETUID_SAFE";
        case 20: return "NO_REEXPORTED_DYLIBS";
        case 21: return "PIE";
        case 22: return "DEAD_STRIPPABLE_DYLIB";
        case 23: return "HAS_TLV_DESCRIPTORS";
        case 24: return "NO_HEAP_EXECUTION";
        case 25: return "APP_EXTENSION_SAFE";
        case 26: return "NLIST_OUTOFSYNC_WITH_DYLDINFO";
        case 27: return "SIM_SUPPORT";
        case 31: return "DYLIB_IN_CACHE";
        default: return "";
    }
}

public constexpr u32 MH_PIE = 0x200000;

// Load commands.
public constexpr u32 LC_REQ_DYLD = 0x80000000;
public constexpr u32 LC_SEGMENT = 0x1;
public constexpr u32 LC_SYMTAB = 0x2;
public constexpr u32 LC_THREAD = 0x4;
public constexpr u32 LC_UNIXTHREAD = 0x5;
public constexpr u32 LC_DYSYMTAB = 0xb;
public constexpr u32 LC_LOAD_DYLIB = 0xc;
public constexpr u32 LC_ID_DYLIB = 0xd;
public constexpr u32 LC_LOAD_DYLINKER = 0xe;
public constexpr u32 LC_ID_DYLINKER = 0xf;
public constexpr u32 LC_LOAD_WEAK_DYLIB = 0x80000018;
public constexpr u32 LC_SEGMENT_64 = 0x19;
public constexpr u32 LC_UUID = 0x1b;
public constexpr u32 LC_RPATH = 0x8000001c;
public constexpr u32 LC_CODE_SIGNATURE = 0x1d;
public constexpr u32 LC_SEGMENT_SPLIT_INFO = 0x1e;
public constexpr u32 LC_REEXPORT_DYLIB = 0x8000001f;
public constexpr u32 LC_LAZY_LOAD_DYLIB = 0x20;
public constexpr u32 LC_ENCRYPTION_INFO = 0x21;
public constexpr u32 LC_DYLD_INFO = 0x22;
public constexpr u32 LC_DYLD_INFO_ONLY = 0x80000022;
public constexpr u32 LC_LOAD_UPWARD_DYLIB = 0x80000023;
public constexpr u32 LC_VERSION_MIN_MACOSX = 0x24;
public constexpr u32 LC_VERSION_MIN_IPHONEOS = 0x25;
public constexpr u32 LC_FUNCTION_STARTS = 0x26;
public constexpr u32 LC_DYLD_ENVIRONMENT = 0x27;
public constexpr u32 LC_MAIN = 0x80000028;
public constexpr u32 LC_DATA_IN_CODE = 0x29;
public constexpr u32 LC_SOURCE_VERSION = 0x2a;
public constexpr u32 LC_DYLIB_CODE_SIGN_DRS = 0x2b;
public constexpr u32 LC_ENCRYPTION_INFO_64 = 0x2c;
public constexpr u32 LC_LINKER_OPTION = 0x2d;
public constexpr u32 LC_LINKER_OPTIMIZATION_HINT = 0x2e;
public constexpr u32 LC_VERSION_MIN_TVOS = 0x2f;
public constexpr u32 LC_VERSION_MIN_WATCHOS = 0x30;
public constexpr u32 LC_NOTE = 0x31;
public constexpr u32 LC_BUILD_VERSION = 0x32;
public constexpr u32 LC_DYLD_EXPORTS_TRIE = 0x80000033;
public constexpr u32 LC_DYLD_CHAINED_FIXUPS = 0x80000034;
public constexpr u32 LC_FILESET_ENTRY = 0x80000035;
public constexpr u32 LC_ATOM_INFO = 0x36;

// The name of load command cmd, or "" for a number this table lacks.
public str<'static> command_name(u32 cmd) {
    switch (cmd) {
        case 0x1: return "LC_SEGMENT";
        case 0x2: return "LC_SYMTAB";
        case 0x3: return "LC_SYMSEG";
        case 0x4: return "LC_THREAD";
        case 0x5: return "LC_UNIXTHREAD";
        case 0x6: return "LC_LOADFVMLIB";
        case 0x7: return "LC_IDFVMLIB";
        case 0x8: return "LC_IDENT";
        case 0x9: return "LC_FVMFILE";
        case 0xa: return "LC_PREPAGE";
        case 0xb: return "LC_DYSYMTAB";
        case 0xc: return "LC_LOAD_DYLIB";
        case 0xd: return "LC_ID_DYLIB";
        case 0xe: return "LC_LOAD_DYLINKER";
        case 0xf: return "LC_ID_DYLINKER";
        case 0x10: return "LC_PREBOUND_DYLIB";
        case 0x11: return "LC_ROUTINES";
        case 0x12: return "LC_SUB_FRAMEWORK";
        case 0x13: return "LC_SUB_UMBRELLA";
        case 0x14: return "LC_SUB_CLIENT";
        case 0x15: return "LC_SUB_LIBRARY";
        case 0x16: return "LC_TWOLEVEL_HINTS";
        case 0x17: return "LC_PREBIND_CKSUM";
        case 0x80000018: return "LC_LOAD_WEAK_DYLIB";
        case 0x19: return "LC_SEGMENT_64";
        case 0x1a: return "LC_ROUTINES_64";
        case 0x1b: return "LC_UUID";
        case 0x8000001c: return "LC_RPATH";
        case 0x1d: return "LC_CODE_SIGNATURE";
        case 0x1e: return "LC_SEGMENT_SPLIT_INFO";
        case 0x8000001f: return "LC_REEXPORT_DYLIB";
        case 0x20: return "LC_LAZY_LOAD_DYLIB";
        case 0x21: return "LC_ENCRYPTION_INFO";
        case 0x22: return "LC_DYLD_INFO";
        case 0x80000022: return "LC_DYLD_INFO_ONLY";
        case 0x80000023: return "LC_LOAD_UPWARD_DYLIB";
        case 0x24: return "LC_VERSION_MIN_MACOSX";
        case 0x25: return "LC_VERSION_MIN_IPHONEOS";
        case 0x26: return "LC_FUNCTION_STARTS";
        case 0x27: return "LC_DYLD_ENVIRONMENT";
        case 0x80000028: return "LC_MAIN";
        case 0x29: return "LC_DATA_IN_CODE";
        case 0x2a: return "LC_SOURCE_VERSION";
        case 0x2b: return "LC_DYLIB_CODE_SIGN_DRS";
        case 0x2c: return "LC_ENCRYPTION_INFO_64";
        case 0x2d: return "LC_LINKER_OPTION";
        case 0x2e: return "LC_LINKER_OPTIMIZATION_HINT";
        case 0x2f: return "LC_VERSION_MIN_TVOS";
        case 0x30: return "LC_VERSION_MIN_WATCHOS";
        case 0x31: return "LC_NOTE";
        case 0x32: return "LC_BUILD_VERSION";
        case 0x80000033: return "LC_DYLD_EXPORTS_TRIE";
        case 0x80000034: return "LC_DYLD_CHAINED_FIXUPS";
        case 0x80000035: return "LC_FILESET_ENTRY";
        case 0x36: return "LC_ATOM_INFO";
        default: return "";
    }
}

public str<'static> platform_name(u32 p) {
    switch (p) {
        case 1: return "macOS";
        case 2: return "iOS";
        case 3: return "tvOS";
        case 4: return "watchOS";
        case 5: return "bridgeOS";
        case 6: return "Mac Catalyst";
        case 7: return "iOS Simulator";
        case 8: return "tvOS Simulator";
        case 9: return "watchOS Simulator";
        case 10: return "DriverKit";
        case 11: return "visionOS";
        case 12: return "visionOS Simulator";
        default: return "unknown";
    }
}

// Symbol table (<mach-o/nlist.h>).
public constexpr u8 N_STAB = 0xe0;
public constexpr u8 N_PEXT = 0x10;
public constexpr u8 N_TYPE = 0x0e;
public constexpr u8 N_EXT = 0x01;
public constexpr u8 N_UNDF = 0x0;
public constexpr u8 N_ABS = 0x2;
public constexpr u8 N_SECT = 0xe;
public constexpr u8 N_PBUD = 0xc;
public constexpr u8 N_INDR = 0xa;
public constexpr u16 N_WEAK_REF = 0x40;
public constexpr u16 N_WEAK_DEF = 0x80;
// Two-level namespace library ordinals in n_desc bits 8-15.
public constexpr u32 SELF_LIBRARY_ORDINAL = 0;
public constexpr u32 DYNAMIC_LOOKUP_ORDINAL = 0xfe;
public constexpr u32 EXECUTABLE_ORDINAL = 0xff;

// Chained fixups (<mach-o/fixup-chains.h>).
public constexpr u32 DYLD_CHAINED_IMPORT = 1;
public constexpr u32 DYLD_CHAINED_IMPORT_ADDEND = 2;
public constexpr u32 DYLD_CHAINED_IMPORT_ADDEND64 = 3;

// x86_THREAD_STATE64 in LC_UNIXTHREAD (<mach/i386/thread_status.h>).
public constexpr u32 X86_THREAD_STATE64 = 4;
public constexpr u32 X86_THREAD_STATE64_COUNT = 42;

// A packed X.Y.Z version (xxxx.yy.zz in 16.8.8 bits), as in dylib and
// build-version commands.
public struct Version { public u32 major; public u32 minor; public u32 patch; }
public Version version(u32 v) { return Version{v >> 16, (v >> 8) & 0xff, v & 0xff}; }

impl fmt.Display for Version {
    void fmt(const Self& self, fmt.Out& o) { fmt.put(o, "{}.{}.{}", self->major, self->minor, self->patch); }
}

// ---- Phase 4: sections, dyld opcodes, exports, chained pointers ------------------------
// From the public mach-o/loader.h and mach-o/fixup-chains.h.

public constexpr u32 SECTION_TYPE = 0xff;
public constexpr u32 S_ZEROFILL = 0x1;
public constexpr u32 S_NON_LAZY_SYMBOL_POINTERS = 0x6;
public constexpr u32 S_LAZY_SYMBOL_POINTERS = 0x7;
public constexpr u32 S_MOD_INIT_FUNC_POINTERS = 0x9;
public constexpr u32 S_MOD_TERM_FUNC_POINTERS = 0xa;
public constexpr u32 S_THREAD_LOCAL_REGULAR = 0x11;
public constexpr u32 S_THREAD_LOCAL_ZEROFILL = 0x12;
public constexpr u32 S_THREAD_LOCAL_VARIABLES = 0x13;
public constexpr u32 S_INIT_FUNC_OFFSETS = 0x16;

public constexpr u8 REBASE_TYPE_POINTER = 1;
public constexpr u8 REBASE_OPCODE_DONE = 0x00;
public constexpr u8 REBASE_OPCODE_SET_TYPE_IMM = 0x10;
public constexpr u8 REBASE_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB = 0x20;
public constexpr u8 REBASE_OPCODE_ADD_ADDR_ULEB = 0x30;
public constexpr u8 REBASE_OPCODE_ADD_ADDR_IMM_SCALED = 0x40;
public constexpr u8 REBASE_OPCODE_DO_REBASE_IMM_TIMES = 0x50;
public constexpr u8 REBASE_OPCODE_DO_REBASE_ULEB_TIMES = 0x60;
public constexpr u8 REBASE_OPCODE_DO_REBASE_ADD_ADDR_ULEB = 0x70;
public constexpr u8 REBASE_OPCODE_DO_REBASE_ULEB_TIMES_SKIPPING_ULEB = 0x80;

public constexpr u8 BIND_TYPE_POINTER = 1;
public constexpr u8 BIND_SYMBOL_FLAGS_WEAK_IMPORT = 0x1;
public constexpr u8 BIND_OPCODE_DONE = 0x00;
public constexpr u8 BIND_OPCODE_SET_DYLIB_ORDINAL_IMM = 0x10;
public constexpr u8 BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB = 0x20;
public constexpr u8 BIND_OPCODE_SET_DYLIB_SPECIAL_IMM = 0x30;
public constexpr u8 BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM = 0x40;
public constexpr u8 BIND_OPCODE_SET_TYPE_IMM = 0x50;
public constexpr u8 BIND_OPCODE_SET_ADDEND_SLEB = 0x60;
public constexpr u8 BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB = 0x70;
public constexpr u8 BIND_OPCODE_ADD_ADDR_ULEB = 0x80;
public constexpr u8 BIND_OPCODE_DO_BIND = 0x90;
public constexpr u8 BIND_OPCODE_DO_BIND_ADD_ADDR_ULEB = 0xa0;
public constexpr u8 BIND_OPCODE_DO_BIND_ADD_ADDR_IMM_SCALED = 0xb0;
public constexpr u8 BIND_OPCODE_DO_BIND_ULEB_TIMES_SKIPPING_ULEB = 0xc0;
public constexpr u8 BIND_OPCODE_THREADED = 0xd0;

public constexpr u64 EXPORT_SYMBOL_FLAGS_KIND_MASK = 0x03;
public constexpr u64 EXPORT_SYMBOL_FLAGS_KIND_REGULAR = 0x00;
public constexpr u64 EXPORT_SYMBOL_FLAGS_KIND_THREAD_LOCAL = 0x01;
public constexpr u64 EXPORT_SYMBOL_FLAGS_KIND_ABSOLUTE = 0x02;
public constexpr u64 EXPORT_SYMBOL_FLAGS_WEAK_DEFINITION = 0x04;
public constexpr u64 EXPORT_SYMBOL_FLAGS_REEXPORT = 0x08;
public constexpr u64 EXPORT_SYMBOL_FLAGS_STUB_AND_RESOLVER = 0x10;

public constexpr u16 DYLD_CHAINED_PTR_64 = 2;
public constexpr u16 DYLD_CHAINED_PTR_64_OFFSET = 6;
public constexpr u16 DYLD_CHAINED_PTR_START_NONE = 0xffff;
