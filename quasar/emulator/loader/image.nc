// emulator.loader.image: loading an x86_64 Mach-O executable and the
// dylibs it depends on into guest memory, and linking them (docs/LOADING.md).
//
// The supported subset, checked here and refused with a named reason
// otherwise:
//
// - 64-bit little-endian x86_64 images (the x86_64 slice of a universal
//   file); an MH_EXECUTE with LC_MAIN, and MH_DYLIB dependencies;
// - fixups from LC_DYLD_INFO(_ONLY) opcode streams or LC_DYLD_CHAINED_FIXUPS
//   (pointer formats 2 and 6); every bind, lazy ones included, is bound at
//   load time;
// - dependencies: /usr/lib/libSystem.B.dylib, served by Quasar's own subset
//   (loader.libsystem); /usr/lib/libobjc.A.dylib, served by Quasar's
//   Objective-C runtime (objc.libobjc, docs/OBJC_RUNTIME.md); the
//   CoreFoundation, Foundation, CoreGraphics and
//   AppKit frameworks, served by Quasar's subsets (libraries.frameworks,
//   docs/FRAMEWORKS.md); and Mach-O dylibs found through @executable_path,
//   @loader_path or @rpath. Other system libraries and frameworks are not
//   available; a weak dependency that is missing is skipped;
// - Objective-C metadata of the modern runtime (__objc_* sections), which
//   is registered with the runtime (objc.images) after the fixups, each
//   image after its dependencies;
// - no thread-local variables, metadata of the old Objective-C runtime
//   (an __OBJC segment), Swift metadata, re-exports, symbol resolvers or
//   encrypted segments.
@mode(controlled) module emulator.loader.image;
import emulator.core.error;
import emulator.core.log;
import emulator.core.text;
import emulator.macho.bytes;
import emulator.macho.exports;
import emulator.macho.fixups;
import emulator.macho.format;
import emulator.macho.parse;
import emulator.memory.regions;
import emulator.objc.images;
import emulator.objc.libobjc;
import emulator.objc.unwind;
import emulator.memory.space;
import emulator.system.mapfile;
import emulator.loader.libsystem;
import emulator.libraries.frameworks;
import emulator.loader.dyld;
import emulator.loader.traps;

extern "C" {
    c_void* memcpy(c_void* dst, const c_void* src, usize n);
    c_void* calloc(usize n, usize size);
    void free(c_void* p);
}

public constexpr u32 MAX_IMAGES = 16;
public constexpr u32 MAX_DEPS = 32;
public constexpr u32 MAX_RPATHS = 8;
public constexpr usize PATH_MAX = 1024;

// A dependency slot: an image index, or one of these.
public constexpr i32 DEP_LIBSYSTEM = -1;
public constexpr i32 DEP_MISSING = -2;   // a weak dependency that is not there
public constexpr i32 DEP_LIBOBJC = -3;    // Quasar's Objective-C runtime
// Survey only (open_survey): a dependency that cannot be served.
public constexpr i32 DEP_UNPROVIDED = -4; // a macOS install name Quasar does not provide
public constexpr i32 DEP_NOTFOUND = -5;   // a relative dylib that is not on the host
public constexpr i32 DEP_UNLOADABLE = -6; // a dylib that is there but cannot be opened

// What a survey found that loading refuses (Image.refused, a bit set).
public constexpr u32 R_UNIXTHREAD = 1;    // starts through LC_UNIXTHREAD
public constexpr u32 R_NO_ENTRY = 2;      // an executable without LC_MAIN or LC_UNIXTHREAD
public constexpr u32 R_TLV = 4;           // thread-local variables
public constexpr u32 R_SWIFT = 8;         // Swift metadata
public constexpr u32 R_REEXPORT = 16;     // LC_REEXPORT_DYLIB
public constexpr u32 R_ENCRYPTED = 32;    // FairPlay-encrypted
public constexpr u32 R_OLD_OBJC = 64;     // the old Objective-C runtime's __OBJC segment
public constexpr u32 R_UNALIGNED = 128;   // a segment that is not page-aligned
public constexpr u32 R_DEPS = 256;        // more dependencies than MAX_DEPS
// A framework Quasar provides: DEP_FRAMEWORK - its frameworks id.
public constexpr i32 DEP_FRAMEWORK = -16;

public bool is_framework_dep(i32 d) { return d <= DEP_FRAMEWORK; }
public u32 framework_of(i32 d) { return u32(DEP_FRAMEWORK - d); }

public struct Image {
    u64 data;              // the whole file, mapped until exit
    u64 len;
    public parse.Image im;
    public fixups.Segs segs;
    public u64 low;        // lowest unslid address of the image's segments
    public u64 base;       // located the image is mapped (low + slide)
    public u64 span;
    public u64 slide;
    public u64 header;     // runtime address of the Mach header
    u8[1024] path_bytes;
    usize path_len;
    public i32[32] deps;   // by library ordinal - 1
    public u32 ndeps;
    u64[8] rpaths;         // file offsets of LC_RPATH strings
    u32 nrpaths;
    public bool has_info;
    public parse.DyldInfo info;
    public bool has_chained;
    public parse.Range chained;
    public exports.Trie trie;
    public bool has_main;
    public u64 entryoff;
    public u64 stacksize;
    public bool has_symtab;
    public parse.Symtab symtab;
    public u32 refused;    // survey only: R_* bits
}

// The bytes of a file map the loader keeps until exit.
slice<const u8, 'static> mapped(u64 data, u64 len) {
    unsafe {
        const u8* d = ptr_from_addr::<u8>(usize(data));
        return slice_from_raw(d, usize(len));
    }
}

impl Image {
    // The file's bytes (the map is kept until the process exits).
    public slice<const u8> file(const Self& self) {
        unsafe {
            const u8* d = ptr_from_addr::<u8>(usize(self->data));
            return slice_from_raw(d, usize(self->len));
        }
    }
    public str path(const Self& self) {
        str all = &self->path_bytes;
        return all.sub(0, self->path_len);
    }
}

public struct Process {
    public Image[16] images;
    public u32 count;
    public u32 binds;      // fixups applied, for the log and tests
    public u32 rebases;
    // A survey (quasar deps --survey): nothing is mapped, and what loading
    // would refuse is recorded (Image.refused, the DEP_* survey slots)
    // instead of stopping at the first problem.
    public bool survey;
}

parse.Range no_range() { return parse.Range{0, 0}; }

public Process empty() {
    return Process{.count = 0, .binds = 0, .rebases = 0, .survey = false};
}

// The directory part of path ("." when it has none).
public str dirname(str path) {
    usize i = path.len;
    while (i > 0) {
        if (path[i - 1] == '/') {
            if (i == 1) return path.sub(0, 1);
            return path.sub(0, i - 1);
        }
        i--;
    }
    return ".";
}

// ---- dependency paths ---------------------------------------------------------------

// Expands a leading @executable_path/ or @loader_path/ of name into out.
// False when name uses neither (out then holds name unchanged) — @rpath is
// expanded by the caller. Errors: the result does not fit.
result<bool, error.Error> expand(str name, str exe, str loader, text.Fixed& out) {
    out->clear();
    str rest = name;
    bool did = false;
    if (text.starts_with(name, "@executable_path/")) {
        if (!out->push(dirname(exe))) return err(error.make(error.Kind.Unsupported, "path too long: {}", name));
        rest = name.sub(16, name.len);
        did = true;
    } else if (text.starts_with(name, "@loader_path/")) {
        if (!out->push(dirname(loader))) return err(error.make(error.Kind.Unsupported, "path too long: {}", name));
        rest = name.sub(12, name.len);
        did = true;
    }
    if (!out->push(rest) || out->as_str().len >= PATH_MAX) return err(error.make(error.Kind.Unsupported, "path too long: {}", name));
    return ok(did);
}

bool is_file(str path) {
    if (mapfile.kind_of(path) is ok(k)) return k == mapfile.Kind.Regular;
    return false;
}

// Where a dependency named name, loaded by image li, is on the host:
// true and out set, or false when it is not found.
result<bool, error.Error> locate(const Process& p, u32 li, str name, text.Fixed& out) {
    const Image& m = &p->images[li];
    str exe = p->images[0].path();
    if (text.starts_with(name, "@rpath/")) {
        str rest = name.sub(6, name.len);   // keeps the '/'
        // The loading image's LC_RPATHs, then the executable's.
        for (u32 pass = 0; pass < 2; pass++) {
            const Image& r = pass == 0 ? m : &p->images[0];
            if (pass == 1 && li == 0) break;
            for (u32 k = 0; k < r->nrpaths; k++) {
                str rp = bytes.cstr(r->file(), usize(r->rpaths[k]), 4096).unwrap();
                text.Fixed dir = text.Fixed.empty();
                if (expand(rp, exe, r->path(), &mut dir) is err(e)) return err(e);
                out->clear();
                if (!out->push(dir.as_str()) || !out->push(rest) || out->as_str().len >= PATH_MAX) {
                    return err(error.make(error.Kind.Unsupported, "path too long: {}{}", rp, rest));
                }
                if (is_file(out->as_str())) return ok(true);
            }
        }
        return ok(false);
    }
    bool relative = try expand(name, exe, m->path(), out);
    if (!relative) {
        // An install path on macOS (/usr/lib/..., /System/Library/...): only
        // libSystem and the frameworks are provided, and the caller handled them.
        return err(error.make(error.Kind.Unsupported,
            "{} depends on {}, which Quasar does not provide (it provides subsets of {}, libobjc and the CoreFoundation, Foundation, CoreGraphics and AppKit frameworks, and loads dylibs found through @executable_path, @loader_path or @rpath)",
            m->path(), name, libsystem.install_name()));
    }
    return ok(is_file(out->as_str()));
}

// ---- loading ------------------------------------------------------------------------

bool is_pagezero(const fixups.Seg& g) {
    return g->vmaddr == 0 && g->filesize == 0 && g->initprot == 0 && g->maxprot == 0;
}

// The x86_64 image of the file: its offset and size.
result<parse.Arch, error.Error> pick_x86_64(slice<const u8> f, str path) {
    parse.Universal u = try parse.universal(f);
    str<'static> other = "";
    for (u32 i = 0; i < u.count; i++) {
        parse.Arch a = try parse.arch(f, &u, i);
        if (a.cputype == format.CPU_TYPE_X86_64) return ok(a);
        other = format.cpu_name(a.cputype, a.cpusubtype);
    }
    return err(error.make(error.Kind.Unsupported, "{} has no x86_64 code ({}{}); Quasar runs x86_64 programs only",
                          path, other, u.count > 1 ? " and others" : ""));
}

// Refuses sections Quasar cannot support yet. In a survey, adds R_* bits
// to *refused instead.
result<void, error.Error> check_sections(slice<const u8> f, const parse.Image& im, const parse.Segment& g, str path, bool survey, u32& refused) {
    str seg = bytes.name16(f, usize(g->name));
    if (text.starts_with(seg, "__OBJC")) {
        if (survey) { *refused = *refused | R_OLD_OBJC; return ok(); }
        return err(error.make(error.Kind.Unsupported, "{} contains metadata of the old Objective-C runtime (segment {}), which is not supported (docs/OBJC_RUNTIME.md)", path, seg));
    }
    for (u32 i = 0; i < g->nsects; i++) {
        parse.Section s = parse.section(f, im, g, i);
        str name = bytes.name16(f, usize(s.name));
        u32 t = s.flags & format.SECTION_TYPE;
        if (t == format.S_THREAD_LOCAL_REGULAR || t == format.S_THREAD_LOCAL_ZEROFILL || t == format.S_THREAD_LOCAL_VARIABLES) {
            if (survey) { *refused = *refused | R_TLV; continue; }
            return err(error.make(error.Kind.Unsupported, "{} uses thread-local variables (section {},{}), which are not supported yet", path, seg, name));
        }
        if (text.starts_with(name, "__swift")) {
            if (survey) { *refused = *refused | R_SWIFT; continue; }
            return err(error.make(error.Kind.Unsupported, "{} contains Swift metadata (section {},{}), which is not supported", path, seg, name));
        }
        if (t == format.S_MOD_TERM_FUNC_POINTERS) {
            log.debug("{}: termination functions in {},{} are not called", path, seg, name);
        }
    }
    return ok();
}

// Reads the load commands of image m (already set up with its file and
// header) and records what loading needs.
result<void, error.Error> scan(Image& m, bool main, bool survey) {
    slice<const u8, 'static> f = mapped(m->data, m->len);
    text.Fixed path_copy = text.Fixed.empty();
    path_copy.set(m->path());
    str path = path_copy.as_str();
    bool thread = false;
    u64 off = m->im.cmds;
    for (u32 i = 0; i < m->im.ncmds; i++) {
        parse.Command c = parse.command(f, &m->im, off, i);
        off = off + u64(c.size);
        u32 cmd = c.cmd;
        if (cmd == format.LC_SEGMENT_64) {
            parse.Segment g = try parse.segment(f, &m->im, &c);
            if (!regions.page_aligned(g.vmaddr)) {
                if (survey) { m->refused = m->refused | R_UNALIGNED; continue; }
                return err(error.make(error.Kind.Unsupported, "{}: segment {} at 0x{:x} is not page-aligned", path, bytes.name16(f, usize(g.name)), g.vmaddr));
            }
            try check_sections(f, &m->im, &g, path, survey, &mut m->refused);
        } else if (cmd == format.LC_DYLD_INFO || cmd == format.LC_DYLD_INFO_ONLY) {
            m->info = try parse.dyld_info(f, &m->im, &c);
            m->has_info = true;
            if (m->info.export_info.size > 0) {
                m->trie = exports.Trie{m->im.base + u64(m->info.export_info.off), u64(m->info.export_info.size)};
            }
        } else if (cmd == format.LC_DYLD_CHAINED_FIXUPS) {
            m->chained = try parse.linkedit(f, &m->im, &c);
            m->has_chained = true;
        } else if (cmd == format.LC_DYLD_EXPORTS_TRIE) {
            parse.Range r = try parse.linkedit(f, &m->im, &c);
            m->trie = exports.Trie{m->im.base + u64(r.off), u64(r.size)};
        } else if (cmd == format.LC_MAIN) {
            parse.EntryPoint e = try parse.main_command(f, &m->im, &c);
            m->has_main = true;
            m->entryoff = e.entryoff;
            m->stacksize = e.stacksize;
        } else if (cmd == format.LC_UNIXTHREAD) {
            thread = true;
        } else if (cmd == format.LC_SYMTAB) {
            m->symtab = try parse.symtab(f, &m->im, &c);
            m->has_symtab = true;
        } else if (cmd == format.LC_REEXPORT_DYLIB) {
            parse.Dylib d = try parse.dylib(f, &m->im, &c);
            if (survey) { m->refused = m->refused | R_REEXPORT; continue; }
            return err(error.make(error.Kind.Unsupported, "{} re-exports {}; re-exported libraries are not supported yet", path, parse.text(f, &c, d.name)));
        } else if (parse.is_dependency(cmd)) {
            if (m->ndeps == MAX_DEPS && survey) { m->refused = m->refused | R_DEPS; continue; }
            if (m->ndeps == MAX_DEPS) return err(error.make(error.Kind.Unsupported, "{} has more than {} dependencies", path, MAX_DEPS));
            // The command's offset for now; resolved to an image by link_deps.
            m->deps[m->ndeps] = i32(i);
            m->ndeps++;
        } else if (cmd == format.LC_RPATH) {
            u64 at = try parse.lc_str(f, &m->im, &c, 8, 12);
            if (m->nrpaths < MAX_RPATHS) {
                m->rpaths[m->nrpaths] = at;
                m->nrpaths++;
            } else {
                log.warn("{}: LC_RPATH entries after the first {} are ignored", path, MAX_RPATHS);
            }
        } else if (cmd == format.LC_ENCRYPTION_INFO_64) {
            parse.Encryption e = try parse.encryption(f, &m->im, &c);
            if (e.cryptid != 0 && survey) { m->refused = m->refused | R_ENCRYPTED; continue; }
            if (e.cryptid != 0) return err(error.make(error.Kind.Unsupported, "{} is encrypted (FairPlay); encrypted programs cannot run", path));
        }
    }
    if (m->has_info && m->has_chained) {
        return err(error.invalid("{} has both LC_DYLD_INFO and LC_DYLD_CHAINED_FIXUPS", path));
    }
    if (main && !m->has_main && survey && m->im.filetype == format.MH_EXECUTE) {
        m->refused = m->refused | (thread ? R_UNIXTHREAD : R_NO_ENTRY);
    } else if (main && !m->has_main && !survey) {
        if (thread) return err(error.make(error.Kind.Unsupported, "{} starts through LC_UNIXTHREAD (a static or pre-10.8 program); only LC_MAIN programs are supported", path));
        return err(error.invalid("{} has no entry point (LC_MAIN)", path));
    }
    return ok();
}

// Maps image m's segments into guest memory and copies their file bytes.
result<void, error.Error> map_image(Image& m, bool main) {
    u64 low = ~u64(0);
    u64 high = 0;
    for (u32 i = 0; i < m->segs.count; i++) {
        const fixups.Seg& g = &m->segs.items[i];
        if (g->vmsize == 0 || is_pagezero(g)) continue;
        if (g->vmaddr < low) low = g->vmaddr;
        if (g->vmaddr + g->vmsize > high) high = g->vmaddr + g->vmsize;
    }
    if (high == 0) return err(error.invalid("{} has no segments to load", m->path()));
    u64 span = 0;
    if (regions.align_up(high - low, regions.PAGE) is some(v)) { span = v; } else { return err(error.invalid("{}: segments too large", m->path())); }
    space.Place place = space.Place.Anywhere;
    if (main) {
        place = (m->im.flags & format.MH_PIE) != 0 ? space.Place.Preferred : space.Place.Exact;
    } else if (low != 0) {
        place = space.Place.Preferred;
    }
    space.Request req = space.Request{low, span, regions.PROT_READ | regions.PROT_WRITE, regions.Kind.Image, main ? "executable" : "dylib", place};
    if (place == space.Place.Anywhere) req.addr = 0;
    auto mapped = space.map(&req);
    if (mapped is err(e)) {
        if (place == space.Place.Exact) {
            return err(error.make(e.kind, "{} must load at 0x{:x}-0x{:x} (it is not position-independent): {}", m->path(), low, low + span, e));
        }
        return err(e);
    }
    m->base = mapped.unwrap();
    m->low = low;
    m->span = span;
    m->slide = m->base - low;
    m->header = 0;
    for (u32 i = 0; i < m->segs.count; i++) {
        const fixups.Seg& g = &m->segs.items[i];
        if (g->filesize == 0 || is_pagezero(g)) continue;
        if (g->fileoff == m->im.base) m->header = g->vmaddr + m->slide;
        unsafe {
            memcpy(ptr_from_addr::<c_void>(usize(g->vmaddr + m->slide)), ptr_from_addr::<c_void>(addr(&m->file()[usize(g->fileoff)])), usize(g->filesize));
        }
    }
    if (m->header == 0) return err(error.invalid("{}: no segment maps the Mach header", m->path()));
    log.debug("loaded {} at 0x{:x}-0x{:x} (slide 0x{:x})", m->path(), m->base, m->base + span, m->slide);
    return ok();
}

// Opens, checks and maps the image at path; returns its index. A survey
// maps nothing, and its first image may also be a dylib.
result<u32, error.Error> open(Process& p, str path, bool main) {
    if (p->count == MAX_IMAGES) return err(error.make(error.Kind.Unsupported, "more than {} images to load", MAX_IMAGES));
    if (path.len >= PATH_MAX) return err(error.make(error.Kind.Unsupported, "path too long: {}", path));
    mapfile.MappedFile mf = mapfile.MappedFile.empty();
    try mapfile.map(path, &mut mf);
    slice<const u8, 'static> f = mf.keep();
    parse.Arch a = try pick_x86_64(f, path);
    parse.Image im = try parse.image(f, a.offset, a.size);
    if (!im.is64 || im.big || im.cputype != format.CPU_TYPE_X86_64) {
        return err(error.make(error.Kind.Unsupported, "{}: not a 64-bit little-endian x86_64 image", path));
    }
    u32 want = main ? format.MH_EXECUTE : format.MH_DYLIB;
    bool root_dylib = p->survey && main && im.filetype == format.MH_DYLIB;
    if (im.filetype != want && !root_dylib) {
        return err(error.make(error.Kind.Unsupported, "{} is a {}, not {}", path, format.filetype_name(im.filetype), main ? "an executable" : "a dylib"));
    }
    u32 idx = p->count;
    Image& m = &mut p->images[idx];
    m->data = u64(addr(&f[0]));
    m->len = u64(f.len);
    m->im = im;
    m->segs = try fixups.segments(f, &im);
    for (usize i = 0; i < path.len; i++) m->path_bytes[i] = path[i];
    m->path_len = path.len;
    m->ndeps = 0;
    m->nrpaths = 0;
    m->has_info = false;
    m->has_chained = false;
    m->chained = no_range();
    m->trie = exports.Trie{0, 0};
    m->has_main = false;
    m->entryoff = 0;
    m->stacksize = 0;
    m->has_symtab = false;
    m->refused = 0;
    m->header = 0;
    m->slide = 0;
    try scan(m, main, p->survey);
    if (!p->survey) try map_image(m, main);
    p->count++;
    return ok(idx);
}

// The image already loaded from path.
optional<u32> find(const Process& p, str path) {
    for (u32 i = 0; i < p->count; i++) {
        if (text.equals(p->images[i].path(), path)) return some(i);
    }
    return none;
}

// Resolves image idx's dependency commands into image indices, loading
// the dylibs (depth first) as they are found.
result<void, error.Error> link_deps(Process& p, u32 idx) {
    u32 n = p->images[idx].ndeps;
    for (u32 k = 0; k < n; k++) {
        // Re-read the command: deps[k] holds its index until resolved here.
        u32 ci = u32(p->images[idx].deps[k]);
        slice<const u8> f = p->images[idx].file();
        u64 off = p->images[idx].im.cmds;
        parse.Command c = parse.command(f, &p->images[idx].im, off, 0);
        for (u32 i = 0; i <= ci; i++) {
            c = parse.command(f, &p->images[idx].im, off, i);
            off = off + u64(c.size);
        }
        parse.Dylib d = try parse.dylib(f, &p->images[idx].im, &c);
        str name = parse.text(f, &c, d.name);
        bool weak = c.cmd == format.LC_LOAD_WEAK_DYLIB;
        if (libsystem.is_libsystem(name)) {
            p->images[idx].deps[k] = DEP_LIBSYSTEM;
            continue;
        }
        if (text.equals(name, libobjc.install_name())) {
            p->images[idx].deps[k] = DEP_LIBOBJC;
            continue;
        }
        if (frameworks.find(name) is some(fw)) {
            p->images[idx].deps[k] = DEP_FRAMEWORK - i32(fw);
            continue;
        }
        text.Fixed located = text.Fixed.empty();
        auto found = locate(p, idx, name, &mut located);
        bool there = false;
        if (found is ok(v)) {
            there = v;
        } else if (p->survey) {
            p->images[idx].deps[k] = weak ? DEP_MISSING : DEP_UNPROVIDED;
            continue;
        } else if (!weak) {
            return err(found.unwrap_err());
        }
        if (!there) {
            if (p->survey && !weak) {
                p->images[idx].deps[k] = DEP_NOTFOUND;
                continue;
            }
            if (weak) {
                log.debug("{}: weak dependency {} is not available; its symbols resolve to 0", p->images[idx].path(), name);
                p->images[idx].deps[k] = DEP_MISSING;
                continue;
            }
            return err(error.make(error.Kind.Unsupported, "{} depends on {}, which was not found", p->images[idx].path(), name));
        }
        if (find(p, located.as_str()) is some(j)) {
            p->images[idx].deps[k] = i32(j);
            continue;
        }
        if (p->survey) {
            auto opened = open(p, located.as_str(), false);
            if (opened is err(e)) {
                if (e.kind != error.Kind.Unsupported && e.kind != error.Kind.Invalid) return err(e);
                log.info("{}: {}", p->images[idx].path(), e);
                p->images[idx].deps[k] = DEP_UNLOADABLE;
                continue;
            }
            p->images[idx].deps[k] = i32(opened.unwrap());
            try link_deps(p, opened.unwrap());
            continue;
        }
        u32 j = try open(p, located.as_str(), false);
        p->images[idx].deps[k] = i32(j);
        try link_deps(p, j);
    }
    return ok();
}

// ---- symbols ------------------------------------------------------------------------

// The address image idx exports for name.
result<optional<u64>, error.Error> exported(const Process& p, u32 idx, str name) {
    const Image& m = &p->images[idx];
    auto found = try exports.lookup(m->file(), m->trie, name);
    if (found is some(e)) {
        if (e.is_reexport()) return err(error.make(error.Kind.Unsupported, "{}: {} is re-exported from another library, which is not supported yet", m->path(), name));
        if (e.has_resolver()) return err(error.make(error.Kind.Unsupported, "{}: {} has a resolver function, which is not supported yet", m->path(), name));
        u64 k = e.kind();
        if (k == format.EXPORT_SYMBOL_FLAGS_KIND_ABSOLUTE) return ok(some(e.address));
        if (k == format.EXPORT_SYMBOL_FLAGS_KIND_THREAD_LOCAL) return err(error.make(error.Kind.Unsupported, "{}: {} is a thread-local variable, which is not supported yet", m->path(), name));
        return ok(some(m->header + e.address));
    }
    return ok(none);
}

// The address of name for a bind of image idx with library ordinal ord.
public result<optional<u64>, error.Error> resolve(const Process& p, u32 idx, i64 ord, str name) {
    const Image& m = &p->images[idx];
    if (ord > 0) {
        if (ord > i64(m->ndeps)) return err(error.invalid("{}: library ordinal {} for {} (it has {} dependencies)", m->path(), ord, name, m->ndeps));
        i32 d = m->deps[usize(ord - 1)];
        if (d == DEP_LIBSYSTEM) return ok(libsystem.resolve(name));
        if (d == DEP_MISSING || d == DEP_UNPROVIDED || d == DEP_NOTFOUND || d == DEP_UNLOADABLE) return ok(none);
        if (d == DEP_LIBOBJC) return ok(libobjc.lookup(name));
        if (is_framework_dep(d)) return ok(frameworks.resolve(framework_of(d), name));
        return exported(p, u32(d), name);
    }
    if (ord == 0) return exported(p, idx, name);
    if (ord == -1) return exported(p, 0, name);
    if (ord == -2 || ord == -3) {
        // Flat namespace, or a weak definition: the first image that has it.
        for (u32 i = 0; i < p->count; i++) {
            auto a = try exported(p, i, name);
            if (a.is_some()) return ok(a);
        }
        if (libsystem.resolve(name) is some(a)) return ok(some(a));
        if (libobjc.lookup(name) is some(a)) return ok(some(a));
        return ok(frameworks.any(name));
    }
    return err(error.invalid("{}: unknown special library ordinal {} for {}", m->path(), ord, name));
}

// ---- fixups -------------------------------------------------------------------------

constexpr usize MISSING_MAX = 160;

struct Linker {
    Process* p;
    u32 idx;
    u32 missing;
    bool trap;            // QUASAR_MISSING=trap (traps.nc)
    u8[160] names;
    usize names_len;
}

void poke(u64 at, u64 v) {
    unsafe { memcpy(ptr_from_addr::<c_void>(usize(at)), ptr_from_addr::<c_void>(addr(&v)), 8); }
}

void note_missing(Linker& l, str name) {
    l->missing++;
    if (l->names_len + name.len + 2 > MISSING_MAX) return;
    if (l->names_len > 0) {
        l->names[l->names_len] = ',';
        l->names[l->names_len + 1] = ' ';
        l->names_len = l->names_len + 2;
    }
    for (usize i = 0; i < name.len; i++) l->names[l->names_len + i] = name[i];
    l->names_len = l->names_len + name.len;
}

result<void, error.Error> apply(u64 ctx, const fixups.Fixup& x) {
    unsafe {
        Linker& l = &mut *ptr_from_addr::<Linker>(usize(ctx));
        Process* pp = l->p;
        Process& p = &mut *pp;
        const Image& m = &p->images[l->idx];
        u64 at = x->vmaddr + m->slide;
        if (x->kind == fixups.Kind.Rebase) {
            poke(at, (x->target + m->slide) | (u64(x->high8) << 56));
            p->rebases++;
            return ok();
        }
        str name = "";
        if (bytes.cstr(m->file(), usize(x->name), 4096) is some(s)) { name = s; } else {
            return err(error.invalid("{}: a bind's symbol name is not NUL-terminated", m->path()));
        }
        auto found = try resolve(p, l->idx, x->ordinal, name);
        if (found is some(v)) {
            poke(at, v + u64(x->addend));
        } else if (x->weak) {
            poke(at, 0);
        } else if (l->trap && x->lazy) {
            poke(at, try traps.make(name, m->path()));
        } else {
            note_missing(l, name);
        }
        p->binds++;
        return ok();
    }
}

// Applies image idx's rebases and binds.
result<void, error.Error> link(Process& p, u32 idx) {
    Linker l = Linker{.p = p, .idx = idx, .missing = 0, .trap = try traps.enabled(), .names = {}, .names_len = 0};
    fixups.Visitor v = fixups.Visitor{u64(addr(&mut l)), apply};
    slice<const u8> f = p->images[idx].file();
    parse.Image im = p->images[idx].im;
    fixups.Segs segs = p->images[idx].segs;
    if (p->images[idx].has_chained) {
        u32 n = try fixups.chains(f, &im, &segs, p->images[idx].chained, p->images[idx].low, &v);
        log.trace("{}: {} chained fixups", p->images[idx].path(), n);
    } else if (p->images[idx].has_info) {
        parse.DyldInfo info = p->images[idx].info;
        u32 n = try fixups.rebases(f, &im, &segs, info.rebase, &v);
        n = n + try fixups.binds(f, &im, &segs, info.bind, false, &v);
        n = n + try fixups.binds(f, &im, &segs, info.weak_bind, false, &v);
        n = n + try fixups.binds(f, &im, &segs, info.lazy_bind, true, &v);
        log.trace("{}: {} fixups from LC_DYLD_INFO", p->images[idx].path(), n);
    }
    if (l.missing > 0) {
        str names = &l.names;
        return err(error.make(error.Kind.Unsupported, "{}: {} symbol{} not available: {}{}", p->images[idx].path(), l.missing,
                              l.missing == 1 ? " is" : "s are", names.sub(0, l.names_len), l.missing > 1 && l.names_len + 20 > MISSING_MAX ? ", ..." : ""));
    }
    return ok();
}

// Sets each segment of image idx to its initial protection.
result<void, error.Error> protect(const Image& m) {
    for (u32 i = 0; i < m->segs.count; i++) {
        const fixups.Seg& g = &m->segs.items[i];
        if (g->vmsize == 0 || is_pagezero(g)) continue;
        try space.protect(g->vmaddr + m->slide, g->vmsize, g->initprot & 7);
    }
    return ok();
}

// Loads the executable at path and everything it depends on, applies all
// fixups and sets the final protections. p must be empty().
public result<void, error.Error> load(Process& p, str path) {
    u32 main_index = try open(p, path, true);
    if (main_index != 0) return err(error.make(error.Kind.Internal, "load: the process was not empty"));
    try link_deps(p, 0);
    for (u32 i = 0; i < p->count; i++) try link(p, i);
    traps.seal();
    if (traps.count() > 0) {
        log.warn("QUASAR_MISSING=trap: {} missing function{} bound to traps; this run does not count as compatible", traps.count(), traps.count() == 1 ? " is" : "s are");
    }
    // Objective-C metadata, dependencies first, while the pages are still
    // writable (the runtime rewrites selector references, ivar offsets and
    // the classes' cache words).
    u32[16] order = {};
    u32 n = init_order(p, &mut order);
    for (u32 k = 0; k < n; k++) {
        const Image& m = &p->images[order[k]];
        dyld.added(m->header, m->slide);
        try images.register(m->file(), &m->im, m->slide, m->header, m->path());
    }
    // Each image's unwind tables, for Objective-C exceptions (O6).
    for (u32 i = 0; i < p->count; i++) {
        const Image& m = &p->images[i];
        unwind.register_image(m->file(), &m->im, m->slide, m->header, m->base, m->span);
    }
    for (u32 i = 0; i < p->count; i++) try protect(&p->images[i]);
    log.debug("{} images, {} rebases, {} binds", p->count, p->rebases, p->binds);
    return ok();
}

// ---- dependency reports (quasar deps) ------------------------------------------------

// Opens the executable at path and every library it needs, as load does,
// but applies no fixups: the images are only examined. p must be empty().
public result<void, error.Error> open_all(Process& p, str path) {
    u32 main_index = try open(p, path, true);
    if (main_index != 0) return err(error.make(error.Kind.Internal, "open_all: the process was not empty"));
    try link_deps(p, 0);
    return ok();
}

// Opens the program or dylib at path and every library it needs for a
// survey: nothing is mapped or run, and what loading would refuse is
// recorded instead of stopping the walk (Process.survey). p must be empty().
public result<void, error.Error> open_survey(Process& p, str path) {
    p->survey = true;
    u32 main_index = try open(p, path, true);
    if (main_index != 0) return err(error.make(error.Kind.Internal, "open_survey: the process was not empty"));
    try link_deps(p, 0);
    return ok();
}

// One imported symbol of an image, with what it resolves to.
public struct Import {
    public str<'static> name;
    public i64 ordinal;           // the bind's library ordinal
    public bool weak;
    public optional<u64> address; // none: nothing provides it
    public bool unsupported;      // survey only: provided in a form the loader refuses (re-export, resolver, thread-local)
}

constexpr u32 SEEN_MAX = 4096;

struct Scan {
    const Process* p;
    u32 idx;
    u64 ctx;
    void fn(u64, Import) report;
    u64[4096] seen;   // name offsets already reported
    u32 nseen;
    u32 count;
}

result<void, error.Error> scan_bind(u64 ctx, const fixups.Fixup& x) {
    unsafe {
        Scan& sc = &mut *ptr_from_addr::<Scan>(usize(ctx));
        if (x->kind == fixups.Kind.Rebase) return ok();
        const Process& p = &*sc->p;
        const Image& m = &p->images[sc->idx];
        slice<const u8, 'static> f = mapped(m->data, m->len);
        str<'static> name = "";
        if (bytes.cstr(f, usize(x->name), 4096) is some(s)) { name = s; } else {
            return err(error.invalid("{}: a bind's symbol name is not NUL-terminated", m->path()));
        }
        for (u32 i = 0; i < sc->nseen; i++) {
            if (bytes.cstr(f, usize(sc->seen[i]), 4096) is some(o)) {
                if (text.equals(o, name)) return ok();
            }
        }
        if (sc->nseen < SEEN_MAX) {
            sc->seen[sc->nseen] = x->name;
            sc->nseen++;
        }
        optional<u64> a = none;
        bool unsupported = false;
        auto r = resolve(p, sc->idx, x->ordinal, name);
        if (r is ok(v)) {
            a = v;
        } else if (p->survey && r.unwrap_err().kind == error.Kind.Unsupported) {
            unsupported = true;
        } else {
            return err(r.unwrap_err());
        }
        Import im = Import{.name = name, .ordinal = x->ordinal, .weak = x->weak, .address = a, .unsupported = unsupported};
        sc->count++;
        sc->report(sc->ctx, im);
        return ok();
    }
}

// Reports each distinct symbol image idx imports, in fixup order; returns
// how many there were.
public result<u32, error.Error> imports(const Process& p, u32 idx, u64 ctx, void fn(u64, Import) report) {
    Scan* sc = null;
    unsafe {
        sc = ptr_from_addr::<Scan>(addr(calloc(1, sizeof(Scan))));
        if (sc == null) return err(error.make(error.Kind.Internal, "out of memory"));
        sc->p = p;
        sc->idx = idx;
        sc->ctx = ctx;
        sc->report = report;
    }
    defer unsafe { free(ptr_from_addr::<c_void>(addr(sc))); }
    fixups.Visitor v = fixups.Visitor{u64(addr(sc)), scan_bind};
    slice<const u8> f = p->images[idx].file();
    parse.Image im = p->images[idx].im;
    fixups.Segs segs = p->images[idx].segs;
    if (p->images[idx].has_chained) {
        u32 n = try fixups.chains(f, &im, &segs, p->images[idx].chained, p->images[idx].low, &v);
    } else if (p->images[idx].has_info) {
        parse.DyldInfo info = p->images[idx].info;
        u32 n = try fixups.binds(f, &im, &segs, info.bind, false, &v);
        n = n + try fixups.binds(f, &im, &segs, info.weak_bind, false, &v);
        n = n + try fixups.binds(f, &im, &segs, info.lazy_bind, true, &v);
    }
    unsafe { return ok(sc->count); }
}

// The install name of dependency k of image m (its LC_*_DYLIB command).
public result<str<'static>, error.Error> dependency_name(const Image& m, u32 k) {
    slice<const u8, 'static> f = mapped(m->data, m->len);
    u64 off = m->im.cmds;
    u32 seen = 0;
    for (u32 i = 0; i < m->im.ncmds; i++) {
        parse.Command c = parse.command(f, &m->im, off, i);
        off = off + u64(c.size);
        if (!parse.is_dependency(c.cmd)) continue;
        if (seen == k) {
            parse.Dylib d = try parse.dylib(f, &m->im, &c);
            return ok(parse.text(f, &c, d.name));
        }
        seen++;
    }
    return err(error.make(error.Kind.Internal, "dependency {} not found", k));
}

// Whether dependency k of image m is weak (LC_LOAD_WEAK_DYLIB).
public bool dependency_weak(const Image& m, u32 k) {
    slice<const u8, 'static> f = mapped(m->data, m->len);
    u64 off = m->im.cmds;
    u32 seen = 0;
    for (u32 i = 0; i < m->im.ncmds; i++) {
        parse.Command c = parse.command(f, &m->im, off, i);
        off = off + u64(c.size);
        if (!parse.is_dependency(c.cmd)) continue;
        if (seen == k) return c.cmd == format.LC_LOAD_WEAK_DYLIB;
        seen++;
    }
    return false;
}

// ---- initializers -------------------------------------------------------------------

// The order to run initializers in: every image after its dependencies.
// Returns how many entries of out it filled.
public u32 init_order(const Process& p, u32[16]& out) {
    bool[16] done = {};
    u32 n = 0;
    // Iterative post-order over the dependency graph (at most 16 images).
    u32[16] stack = {};
    u32[16] next = {};
    u32 sp = 0;
    stack[0] = 0;
    next[0] = 0;
    sp = 1;
    bool[16] on = {};
    on[0] = true;
    while (sp > 0) {
        u32 i = stack[sp - 1];
        const Image& m = &p->images[i];
        bool pushed = false;
        while (next[sp - 1] < m->ndeps) {
            i32 d = m->deps[next[sp - 1]];
            next[sp - 1]++;
            if (d < 0) continue;
            u32 j = u32(d);
            if (done[j] || on[j]) continue;
            stack[sp] = j;
            next[sp] = 0;
            on[j] = true;
            sp++;
            pushed = true;
            break;
        }
        if (pushed) continue;
        sp--;
        on[i] = false;
        done[i] = true;
        (*out)[n] = i;
        n++;
    }
    return n;
}

// The initializer functions of image m, in section order, through visit.
public result<u32, error.Error> initializers(const Image& m, u64 ctx, result<void, error.Error> fn(u64, u64) visit) {
    slice<const u8> f = m->file();
    u64 off = m->im.cmds;
    u32 n = 0;
    for (u32 i = 0; i < m->im.ncmds; i++) {
        parse.Command c = parse.command(f, &m->im, off, i);
        off = off + u64(c.size);
        if (c.cmd != format.LC_SEGMENT_64) continue;
        parse.Segment g = try parse.segment(f, &m->im, &c);
        for (u32 k = 0; k < g.nsects; k++) {
            parse.Section s = parse.section(f, &m->im, &g, k);
            u32 t = s.flags & format.SECTION_TYPE;
            if (t != format.S_MOD_INIT_FUNC_POINTERS && t != format.S_INIT_FUNC_OFFSETS) continue;
            if (s.addr < g.vmaddr || s.addr + s.size > g.vmaddr + g.vmsize) {
                return err(error.invalid("{}: initializer section outside its segment", m->path()));
            }
            u64 at = s.addr + m->slide;
            if (t == format.S_MOD_INIT_FUNC_POINTERS) {
                for (u64 e = 0; e + 8 <= s.size; e = e + 8) {
                    u64 fnp = 0;
                    unsafe { memcpy(ptr_from_addr::<c_void>(addr(&mut fnp)), ptr_from_addr::<c_void>(usize(at + e)), 8); }
                    if (fnp < m->base || fnp >= m->base + m->span) {
                        return err(error.invalid("{}: initializer 0x{:x} lies outside the image", m->path(), fnp));
                    }
                    try visit(ctx, fnp);
                    n++;
                }
            } else {
                for (u64 e = 0; e + 4 <= s.size; e = e + 4) {
                    u32 o = 0;
                    unsafe { memcpy(ptr_from_addr::<c_void>(addr(&mut o)), ptr_from_addr::<c_void>(usize(at + e)), 4); }
                    u64 fnp = m->header + u64(o);
                    if (fnp >= m->base + m->span) return err(error.invalid("{}: initializer offset 0x{:x} lies outside the image", m->path(), o));
                    try visit(ctx, fnp);
                    n++;
                }
            }
        }
    }
    return ok(n);
}

// ---- symbols, for crash reports --------------------------------------------------

public struct Near {
    public str<'static> name;
    public u64 offset;   // from the symbol's address
}

// The defined symbol of image m at or below the unslid address a, the
// nearest one (none without LC_SYMTAB or such a symbol).
public optional<Near> nearest(const Image& m, u64 a) {
    if (!m->has_symtab) return none;
    slice<const u8, 'static> f = mapped(m->data, m->len);
    bool found = false;
    parse.Symbol best = parse.Symbol{0, 0, 0, 0, 0};
    for (u32 i = 0; i < m->symtab.nsyms; i++) {
        parse.Symbol s = parse.symbol(f, &m->im, &m->symtab, i);
        if (parse.is_stab(&s) || (s.kind & format.N_TYPE) != format.N_SECT) continue;
        if (s.value > a) continue;
        if (!found || s.value > best.value) {
            best = s;
            found = true;
        }
    }
    if (!found) return none;
    if (parse.symbol_name(f, &m->im, &m->symtab, &best) is some(n)) {
        return some(Near{.name = n, .offset = a - best.value});
    }
    return none;
}
