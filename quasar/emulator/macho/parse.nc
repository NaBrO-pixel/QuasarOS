// emulator.macho.parse: a validating parser for Mach-O files: universal
// (fat) headers, thin images in either byte order and width, the load
// command list, and decoders for the commands Quasar inspects.
//
// Nothing is copied out of the file: every structure records offsets into
// the caller's byte slice, which the caller keeps alive. `image` validates
// the header and the whole load command list once; each decoder validates
// its own command's size and the ranges it refers to. A structural problem
// is an error of kind Invalid naming what is wrong and where; a file that
// is not Mach-O at all is Unsupported.
@mode(controlled) module emulator.macho.parse;
import core.fmt;
import emulator.core.error;
import emulator.macho.bytes;
import emulator.macho.format;

// A load command number shown with its name, or as hexadecimal.
public struct CmdName { public u32 cmd; }
impl fmt.Display for CmdName {
    void fmt(const Self& self, fmt.Out& o) {
        str<'static> n = format.command_name(self->cmd);
        if (n.len > 0) { o->write_str(n); } else { fmt.put(o, "unknown command 0x{:x}", self->cmd); }
    }
}

// ---- container ----------------------------------------------------------------------

public struct Universal {
    public bool fat;      // a universal header (fat_arch or fat_arch_64 table)
    public bool fat64;
    public u32 count;     // number of images (1 for a thin file)
}

// What a non-Mach-O file looks like, for the error message.
str<'static> guess_format(slice<const u8> f) {
    if (bytes.fits(f, 0, 4) && f[0] == 0x7f && f[1] == 'E' && f[2] == 'L' && f[3] == 'F') return " (it is an ELF file)";
    if (bytes.fits(f, 0, 2) && f[0] == '#' && f[1] == '!') return " (it is a script)";
    if (bytes.fits(f, 0, 2) && f[0] == 'M' && f[1] == 'Z') return " (it is a DOS/PE file)";
    if (bytes.fits(f, 0, 8) && f[0] == '!' && f[1] == '<' && f[2] == 'a' && f[3] == 'r') return " (it is an ar archive)";
    return "";
}

public result<Universal, error.Error> universal(slice<const u8> f) {
    if (!bytes.fits(f, 0, 4)) {
        return err(error.make(error.Kind.Unsupported, "not a Mach-O file: only {} bytes", f.len));
    }
    u32 be = bytes.u32_at(f, 0, true);
    if (be == format.FAT_MAGIC || be == format.FAT_MAGIC_64) {
        bool wide = be == format.FAT_MAGIC_64;
        if (!bytes.fits(f, 0, format.FAT_HEADER_SIZE)) return err(error.invalid("universal header is truncated"));
        u32 n = bytes.u32_at(f, 4, true);
        if (n == 0) return err(error.invalid("universal header lists no architectures"));
        if (n > format.FAT_MAX_ARCHS) {
            return err(error.make(error.Kind.Unsupported, "not a Mach-O file: magic 0xcafebabe with {} entries is not a universal binary (it may be a Java class file)", n));
        }
        u64 entry = wide ? format.FAT_ARCH_64_SIZE : format.FAT_ARCH_SIZE;
        if (!bytes.fits(f, format.FAT_HEADER_SIZE, u64(n) * entry)) {
            return err(error.invalid("universal header lists {} architectures but the file ends inside the table", n));
        }
        return ok(Universal{true, wide, n});
    }
    u32 le = bytes.u32_at(f, 0, false);
    if (le == format.MH_MAGIC_64 || le == format.MH_CIGAM_64 || le == format.MH_MAGIC || le == format.MH_CIGAM) {
        return ok(Universal{false, false, 1});
    }
    return err(error.make(error.Kind.Unsupported, "not a Mach-O file{}", guess_format(f)));
}

public struct Arch {
    public u32 cputype;
    public u32 cpusubtype;
    public u64 offset;   // of the image in the file
    public u64 size;
    public u32 align;    // log2; 0 for a thin file
}

// Image i of the file. For a thin file, i is 0 and the image is the file.
public result<Arch, error.Error> arch(slice<const u8> f, const Universal& u, u32 i) {
    if (i >= u->count) return err(error.make(error.Kind.Internal, "architecture index {} of {}", i, u->count));
    if (!u->fat) {
        if (!bytes.fits(f, 0, 12)) return err(error.invalid("Mach-O header is truncated ({} bytes)", f.len));
        bool big = bytes.u32_at(f, 0, false) == format.MH_CIGAM || bytes.u32_at(f, 0, false) == format.MH_CIGAM_64;
        return ok(Arch{bytes.u32_at(f, 4, big), bytes.u32_at(f, 8, big), 0, u64(f.len), 0});
    }
    Arch a = Arch{0, 0, 0, 0, 0};
    if (u->fat64) {
        usize e = usize(format.FAT_HEADER_SIZE + u64(i) * format.FAT_ARCH_64_SIZE);
        a = Arch{bytes.u32_at(f, e, true), bytes.u32_at(f, e + 4, true), bytes.u64_at(f, e + 8, true),
                 bytes.u64_at(f, e + 16, true), bytes.u32_at(f, e + 24, true)};
    } else {
        usize e = usize(format.FAT_HEADER_SIZE + u64(i) * format.FAT_ARCH_SIZE);
        a = Arch{bytes.u32_at(f, e, true), bytes.u32_at(f, e + 4, true), u64(bytes.u32_at(f, e + 8, true)),
                 u64(bytes.u32_at(f, e + 12, true)), bytes.u32_at(f, e + 16, true)};
    }
    if (!bytes.fits(f, a.offset, a.size)) {
        return err(error.invalid("architecture {} ({}): offset 0x{:x} and size {} lie outside the {}-byte file",
                                 i, format.cpu_name(a.cputype, a.cpusubtype), a.offset, a.size, f.len));
    }
    u64 table_end = format.FAT_HEADER_SIZE + u64(u->count) * (u->fat64 ? format.FAT_ARCH_64_SIZE : format.FAT_ARCH_SIZE);
    if (a.offset < table_end) {
        return err(error.invalid("architecture {} ({}): offset 0x{:x} overlaps the universal header",
                                 i, format.cpu_name(a.cputype, a.cpusubtype), a.offset));
    }
    return ok(a);
}

// ---- image and load commands -------------------------------------------------------

public struct Image {
    public u64 base;       // offset of the image in the file
    public u64 size;
    public bool is64;
    public bool big;       // big-endian (PowerPC)
    public u32 cputype;
    public u32 cpusubtype;
    public u32 filetype;
    public u32 ncmds;
    public u32 sizeofcmds;
    public u32 flags;
    public u64 cmds;       // file offset of the first load command
}

public struct Command {
    public u32 index;
    public u32 cmd;
    public u32 size;
    public u64 off;        // file offset of the command
}

// The image of size bytes at base: header checks and a walk of every load
// command (each at least 8 bytes, a multiple of 8 (64-bit) or 4 (32-bit),
// and inside sizeofcmds).
public result<Image, error.Error> image(slice<const u8> f, u64 base, u64 size) {
    if (!bytes.fits(f, base, size)) return err(error.invalid("image at 0x{:x} of {} bytes lies outside the file", base, size));
    if (size < 4) return err(error.invalid("image at 0x{:x} is only {} bytes", base, size));
    usize b = usize(base);
    u32 m = bytes.u32_at(f, b, false);
    bool is64 = m == format.MH_MAGIC_64 || m == format.MH_CIGAM_64;
    bool big = m == format.MH_CIGAM_64 || m == format.MH_CIGAM;
    if (!is64 && m != format.MH_MAGIC && m != format.MH_CIGAM) {
        return err(error.invalid("image at 0x{:x} has magic 0x{:x}, not a Mach-O header", base, bytes.u32_at(f, b, true)));
    }
    u64 hdr = is64 ? format.MACH_HEADER_64_SIZE : format.MACH_HEADER_SIZE;
    if (size < hdr) return err(error.invalid("Mach-O header is truncated: {} of {} bytes", size, hdr));
    Image im = Image{
        .base = base, .size = size, .is64 = is64, .big = big,
        .cputype = bytes.u32_at(f, b + 4, big), .cpusubtype = bytes.u32_at(f, b + 8, big),
        .filetype = bytes.u32_at(f, b + 12, big), .ncmds = bytes.u32_at(f, b + 16, big),
        .sizeofcmds = bytes.u32_at(f, b + 20, big), .flags = bytes.u32_at(f, b + 24, big),
        .cmds = base + hdr,
    };
    if (u64(im.sizeofcmds) > size - hdr) {
        return err(error.invalid("load commands ({} bytes) extend past the end of the {}-byte image", im.sizeofcmds, size));
    }
    u64 align = is64 ? 8 : 4;
    u64 end = im.cmds + u64(im.sizeofcmds);
    u64 off = im.cmds;
    for (u32 i = 0; i < im.ncmds; i++) {
        if (end - off < 8) {
            return err(error.invalid("load command {} starts outside the {} bytes of load commands (ncmds {} is too large)", i, im.sizeofcmds, im.ncmds));
        }
        u32 cmd = bytes.u32_at(f, usize(off), big);
        u32 cs = bytes.u32_at(f, usize(off) + 4, big);
        if (cs < 8) return err(error.invalid("load command {} ({}) has cmdsize {}, less than 8", i, CmdName{cmd}, cs));
        if (u64(cs) % align != 0) {
            return err(error.invalid("load command {} ({}) has cmdsize {}, not a multiple of {}", i, CmdName{cmd}, cs, align));
        }
        if (u64(cs) > end - off) {
            return err(error.invalid("load command {} ({}) of {} bytes extends past the load commands", i, CmdName{cmd}, cs));
        }
        off = off + u64(cs);
    }
    return ok(im);
}

// The command at file offset off (from a walk that `image` validated).
public Command command(slice<const u8> f, const Image& im, u64 off, u32 index) {
    return Command{index, bytes.u32_at(f, usize(off), im->big), bytes.u32_at(f, usize(off) + 4, im->big), off};
}

result<void, error.Error> need(const Command& c, u32 n) {
    if (c->size < n) {
        return err(error.invalid("load command {} ({}): cmdsize {} is smaller than its {}-byte structure", c->index, CmdName{c->cmd}, c->size, n));
    }
    return ok();
}

// Whether len bytes at the image-relative offset off lie inside the image.
public bool in_image(const Image& im, u64 off, u64 len) {
    return off <= im->size && len <= im->size - off;
}

u32 rd32(slice<const u8> f, const Image& im, const Command& c, u32 at) { return bytes.u32_at(f, usize(c->off) + usize(at), im->big); }
u64 rd64(slice<const u8> f, const Image& im, const Command& c, u32 at) { return bytes.u64_at(f, usize(c->off) + usize(at), im->big); }

// An lc_str: the u32 at `field` is an offset inside the command to a
// NUL-terminated string. Returns the string's file offset.
public result<u64, error.Error> lc_str(slice<const u8> f, const Image& im, const Command& c, u32 field, u32 min) {
    if (need(c, min) is err(e)) return err(e);
    u32 o = rd32(f, im, c, field);
    if (o < min || o >= c->size) {
        return err(error.invalid("load command {} ({}): string offset {} is outside the command", c->index, CmdName{c->cmd}, o));
    }
    if (bytes.cstr(f, usize(c->off) + usize(o), usize(c->size - o)).is_none()) {
        return err(error.invalid("load command {} ({}): string is not NUL-terminated inside the command", c->index, CmdName{c->cmd}));
    }
    return ok(c->off + u64(o));
}

// The string at off (from lc_str) inside command c.
public str<'a> text<'a>(slice<const u8, 'a> f, const Command& c, u64 off) {
    return bytes.cstr(f, usize(off), usize(c->off + u64(c->size) - off)).unwrap();
}

// ---- segments ----------------------------------------------------------------------

public struct Segment {
    public u64 name;      // file offset of segname[16]
    public u64 vmaddr;
    public u64 vmsize;
    public u64 fileoff;
    public u64 filesize;
    public u32 maxprot;
    public u32 initprot;
    public u32 nsects;
    public u32 flags;
    public u64 sections;  // file offset of the first section
    public bool is64;
}

public result<Segment, error.Error> segment(slice<const u8> f, const Image& im, const Command& c) {
    bool wide = c->cmd == format.LC_SEGMENT_64;
    u32 head = wide ? 72 : 56;
    u64 sect = wide ? 80 : 68;
    if (need(c, head) is err(e)) return err(e);
    Segment s = Segment{.name = c->off + 8, .is64 = wide, .sections = c->off + u64(head),
                        .vmaddr = 0, .vmsize = 0, .fileoff = 0, .filesize = 0,
                        .maxprot = 0, .initprot = 0, .nsects = 0, .flags = 0};
    if (wide) {
        s.vmaddr = rd64(f, im, c, 24);
        s.vmsize = rd64(f, im, c, 32);
        s.fileoff = rd64(f, im, c, 40);
        s.filesize = rd64(f, im, c, 48);
        s.maxprot = rd32(f, im, c, 56);
        s.initprot = rd32(f, im, c, 60);
        s.nsects = rd32(f, im, c, 64);
        s.flags = rd32(f, im, c, 68);
    } else {
        s.vmaddr = u64(rd32(f, im, c, 24));
        s.vmsize = u64(rd32(f, im, c, 28));
        s.fileoff = u64(rd32(f, im, c, 32));
        s.filesize = u64(rd32(f, im, c, 36));
        s.maxprot = rd32(f, im, c, 40);
        s.initprot = rd32(f, im, c, 44);
        s.nsects = rd32(f, im, c, 48);
        s.flags = rd32(f, im, c, 52);
    }
    if (u64(s.nsects) * sect > u64(c->size - head)) {
        return err(error.invalid("load command {} ({}): {} sections do not fit in cmdsize {}", c->index, CmdName{c->cmd}, s.nsects, c->size));
    }
    return ok(s);
}

public struct Section {
    public u64 name;      // file offset of sectname[16]
    public u64 segname;   // file offset of segname[16]
    public u64 addr;
    public u64 size;
    public u32 offset;
    public u32 align;
    public u32 flags;
}

// Section i (< s.nsects) of a segment that `segment` returned.
public Section section(slice<const u8> f, const Image& im, const Segment& s, u32 i) {
    usize at = usize(s->sections) + usize(i) * (s->is64 ? 80 : 68);
    bool big = im->big;
    if (s->is64) {
        return Section{u64(at), u64(at + 16), bytes.u64_at(f, at + 32, big), bytes.u64_at(f, at + 40, big),
                       bytes.u32_at(f, at + 48, big), bytes.u32_at(f, at + 52, big), bytes.u32_at(f, at + 64, big)};
    }
    return Section{u64(at), u64(at + 16), u64(bytes.u32_at(f, at + 32, big)), u64(bytes.u32_at(f, at + 36, big)),
                   bytes.u32_at(f, at + 40, big), bytes.u32_at(f, at + 44, big), bytes.u32_at(f, at + 56, big)};
}

// ---- other commands ------------------------------------------------------------------

public struct Dylib { public u64 name; public u32 timestamp; public u32 current; public u32 compat; }

// LC_LOAD_DYLIB, LC_ID_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB,
// LC_LAZY_LOAD_DYLIB, LC_LOAD_UPWARD_DYLIB.
public result<Dylib, error.Error> dylib(slice<const u8> f, const Image& im, const Command& c) {
    u64 name = try lc_str(f, im, c, 8, 24);
    return ok(Dylib{name, rd32(f, im, c, 12), rd32(f, im, c, 16), rd32(f, im, c, 20)});
}

public bool is_dylib_command(u32 cmd) {
    return cmd == format.LC_LOAD_DYLIB || cmd == format.LC_ID_DYLIB || cmd == format.LC_LOAD_WEAK_DYLIB
        || cmd == format.LC_REEXPORT_DYLIB || cmd == format.LC_LAZY_LOAD_DYLIB || cmd == format.LC_LOAD_UPWARD_DYLIB;
}

// A dependency: any dylib command except LC_ID_DYLIB.
public bool is_dependency(u32 cmd) { return is_dylib_command(cmd) && cmd != format.LC_ID_DYLIB; }

public struct EntryPoint { public u64 entryoff; public u64 stacksize; }

public result<EntryPoint, error.Error> main_command(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 24) is err(e)) return err(e);
    return ok(EntryPoint{rd64(f, im, c, 8), rd64(f, im, c, 16)});
}

// The x86_64 rip of an LC_UNIXTHREAD; none for other flavors.
public result<optional<u64>, error.Error> unixthread_rip(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 16) is err(e)) return err(e);
    u32 flavor = rd32(f, im, c, 8);
    u32 count = rd32(f, im, c, 12);
    if (flavor != format.X86_THREAD_STATE64 || count != format.X86_THREAD_STATE64_COUNT) return ok(none);
    if (need(c, 16 + 4 * format.X86_THREAD_STATE64_COUNT) is err(e)) return err(e);
    return ok(some(rd64(f, im, c, 16 + 16 * 8)));
}

// The 16 UUID bytes start at the returned file offset.
public result<u64, error.Error> uuid(const Command& c) {
    if (need(c, 24) is err(e)) return err(e);
    return ok(c->off + 8);
}

public struct BuildVersion { public u32 platform; public u32 minos; public u32 sdk; public u32 ntools; }

public result<BuildVersion, error.Error> build_version(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 24) is err(e)) return err(e);
    BuildVersion v = BuildVersion{rd32(f, im, c, 8), rd32(f, im, c, 12), rd32(f, im, c, 16), rd32(f, im, c, 20)};
    if (u64(v.ntools) * 8 > u64(c->size - 24)) {
        return err(error.invalid("load command {} (LC_BUILD_VERSION): {} tools do not fit in cmdsize {}", c->index, v.ntools, c->size));
    }
    return ok(v);
}

public struct VersionMin { public u32 version; public u32 sdk; }

public result<VersionMin, error.Error> version_min(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 16) is err(e)) return err(e);
    return ok(VersionMin{rd32(f, im, c, 8), rd32(f, im, c, 12)});
}

public result<u64, error.Error> source_version(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 16) is err(e)) return err(e);
    return ok(rd64(f, im, c, 8));
}

public struct Range { public u32 off; public u32 size; }

// A linkedit_data_command (code signature, function starts, chained
// fixups, exports trie, ...): its range must lie inside the image.
public result<Range, error.Error> linkedit(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 16) is err(e)) return err(e);
    Range r = Range{rd32(f, im, c, 8), rd32(f, im, c, 12)};
    if (!in_image(im, u64(r.off), u64(r.size))) {
        return err(error.invalid("load command {} ({}): data at 0x{:x} of {} bytes lies outside the image", c->index, CmdName{c->cmd}, r.off, r.size));
    }
    return ok(r);
}

public struct DyldInfo { public Range rebase; public Range bind; public Range weak_bind; public Range lazy_bind; public Range export_info; }

public result<DyldInfo, error.Error> dyld_info(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 48) is err(e)) return err(e);
    Range[5] r = {};
    for (u32 i = 0; i < 5; i++) {
        r[i] = Range{rd32(f, im, c, 8 + 8 * i), rd32(f, im, c, 12 + 8 * i)};
        if (r[i].size > 0 && !in_image(im, u64(r[i].off), u64(r[i].size))) {
            return err(error.invalid("load command {} ({}): table {} at 0x{:x} of {} bytes lies outside the image", c->index, CmdName{c->cmd}, i, r[i].off, r[i].size));
        }
    }
    return ok(DyldInfo{r[0], r[1], r[2], r[3], r[4]});
}

public struct Encryption { public u32 cryptoff; public u32 cryptsize; public u32 cryptid; }

public result<Encryption, error.Error> encryption(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, c->cmd == format.LC_ENCRYPTION_INFO_64 ? 24 : 20) is err(e)) return err(e);
    return ok(Encryption{rd32(f, im, c, 8), rd32(f, im, c, 12), rd32(f, im, c, 16)});
}

// ---- symbols -----------------------------------------------------------------------

public struct Symtab { public u32 symoff; public u32 nsyms; public u32 stroff; public u32 strsize; }

public u64 nlist_size(const Image& im) { return im->is64 ? 16 : 12; }

public result<Symtab, error.Error> symtab(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 24) is err(e)) return err(e);
    Symtab s = Symtab{rd32(f, im, c, 8), rd32(f, im, c, 12), rd32(f, im, c, 16), rd32(f, im, c, 20)};
    if (!in_image(im, u64(s.symoff), u64(s.nsyms) * nlist_size(im))) {
        return err(error.invalid("LC_SYMTAB: {} symbols at 0x{:x} lie outside the image", s.nsyms, s.symoff));
    }
    if (!in_image(im, u64(s.stroff), u64(s.strsize))) {
        return err(error.invalid("LC_SYMTAB: string table at 0x{:x} of {} bytes lies outside the image", s.stroff, s.strsize));
    }
    return ok(s);
}

public struct Dysymtab { public u32 nlocal; public u32 nextdef; public u32 nundef; }

public result<Dysymtab, error.Error> dysymtab(slice<const u8> f, const Image& im, const Command& c) {
    if (need(c, 80) is err(e)) return err(e);
    return ok(Dysymtab{rd32(f, im, c, 12), rd32(f, im, c, 20), rd32(f, im, c, 28)});
}

public struct Symbol { public u32 strx; public u8 kind; public u8 sect; public u16 desc; public u64 value; }

// Symbol i (< st.nsyms) of a table that `symtab` validated.
public Symbol symbol(slice<const u8> f, const Image& im, const Symtab& st, u32 i) {
    usize at = usize(im->base) + usize(st->symoff) + usize(i) * usize(nlist_size(im));
    bool big = im->big;
    u64 v = im->is64 ? bytes.u64_at(f, at + 8, big) : u64(bytes.u32_at(f, at + 8, big));
    return Symbol{bytes.u32_at(f, at, big), f[at + 4], f[at + 5], bytes.u16_at(f, at + 6, big), v};
}

// The symbol's name; none when its offset or terminator lies outside the
// string table.
public optional<str<'a>> symbol_name<'a>(slice<const u8, 'a> f, const Image& im, const Symtab& st, const Symbol& s) {
    if (s->strx >= st->strsize) return none;
    usize at = usize(im->base) + usize(st->stroff) + usize(s->strx);
    return bytes.cstr(f, at, usize(st->strsize - s->strx));
}

public bool is_stab(const Symbol& s) { return (s->kind & format.N_STAB) != 0; }
public bool is_undefined(const Symbol& s) {
    return !is_stab(s) && (s->kind & format.N_TYPE) == format.N_UNDF && (s->kind & format.N_EXT) != 0;
}
public bool is_external(const Symbol& s) { return (s->kind & format.N_EXT) != 0; }
// The two-level namespace library ordinal of an undefined symbol.
public u32 library_ordinal(const Symbol& s) { return u32(s->desc >> 8) & 0xff; }

// ---- chained fixups ------------------------------------------------------------------

public struct Chained {
    public u64 data;      // file offset of dyld_chained_fixups_header
    public u32 size;
    public u32 version;
    public u32 imports_offset;
    public u32 symbols_offset;
    public u32 imports_count;
    public u32 imports_format;
    public u32 symbols_format;
}

public u64 import_size(u32 fmt_id) { return fmt_id == format.DYLD_CHAINED_IMPORT ? 4 : (fmt_id == format.DYLD_CHAINED_IMPORT_ADDEND ? 8 : 16); }

// The header of LC_DYLD_CHAINED_FIXUPS data r (from `linkedit`).
public result<Chained, error.Error> chained(slice<const u8> f, const Image& im, Range r) {
    if (im->big) return err(error.make(error.Kind.Unsupported, "chained fixups in a big-endian image"));
    if (r.size < 28) return err(error.invalid("LC_DYLD_CHAINED_FIXUPS: {} bytes is smaller than its 28-byte header", r.size));
    usize at = usize(im->base) + usize(r.off);
    Chained c = Chained{u64(at), r.size, bytes.u32_at(f, at, false), bytes.u32_at(f, at + 8, false), bytes.u32_at(f, at + 12, false),
                        bytes.u32_at(f, at + 16, false), bytes.u32_at(f, at + 20, false), bytes.u32_at(f, at + 24, false)};
    if (c.imports_format < 1 || c.imports_format > 3) {
        return err(error.make(error.Kind.Unsupported, "LC_DYLD_CHAINED_FIXUPS: imports format {} is unknown", c.imports_format));
    }
    if (c.symbols_format != 0) {
        return err(error.make(error.Kind.Unsupported, "LC_DYLD_CHAINED_FIXUPS: compressed symbol names (format {}) are not supported", c.symbols_format));
    }
    if (u64(c.imports_offset) > u64(r.size) || u64(c.imports_count) * import_size(c.imports_format) > u64(r.size) - u64(c.imports_offset)) {
        return err(error.invalid("LC_DYLD_CHAINED_FIXUPS: {} imports at offset {} do not fit in {} bytes", c.imports_count, c.imports_offset, r.size));
    }
    if (c.symbols_offset > r.size) {
        return err(error.invalid("LC_DYLD_CHAINED_FIXUPS: symbol names at offset {} lie outside its {} bytes", c.symbols_offset, r.size));
    }
    return ok(c);
}

public struct Import {
    public i32 lib_ordinal;   // >0: dependency number; 0 self, -1 main executable, -2 flat, -3 weak lookup
    public bool weak;
    public u32 name_offset;
    public i64 addend;
}

// Import i (< imports_count) of a table that `chained` validated.
public Import chained_import(slice<const u8> f, const Chained& c, u32 i) {
    usize at = usize(c->data) + usize(c->imports_offset) + usize(u64(i) * import_size(c->imports_format));
    if (c->imports_format == format.DYLD_CHAINED_IMPORT_ADDEND64) {
        u64 raw = bytes.u64_at(f, at, false);
        i32 ord = i32(raw & 0xffff);
        if (ord >= 0xfff0) ord = ord - 0x10000;
        return Import{ord, ((raw >> 16) & 1) != 0, u32(raw >> 32), bitcast::<i64>(bytes.u64_at(f, at + 8, false))};
    }
    u32 raw = bytes.u32_at(f, at, false);
    i32 ord = i32(raw & 0xff);
    if (ord >= 0xf0) ord = ord - 0x100;
    i64 addend = 0;
    if (c->imports_format == format.DYLD_CHAINED_IMPORT_ADDEND) addend = i64(bitcast::<i32>(bytes.u32_at(f, at + 4, false)));
    return Import{ord, ((raw >> 8) & 1) != 0, raw >> 9, addend};
}

public optional<str<'a>> import_name<'a>(slice<const u8, 'a> f, const Chained& c, const Import& m) {
    u64 start = u64(c->symbols_offset) + u64(m->name_offset);
    if (start >= u64(c->size)) return none;
    return bytes.cstr(f, usize(c->data + start), usize(u64(c->size) - start));
}
