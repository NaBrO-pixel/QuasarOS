// emulator.cli.inspect: `quasar inspect [--symbols] [--objc] [--arch NAME] PATH`,
// the Mach-O inspection utility (Phase 2). PATH is a Mach-O file
// (thin or universal) or an application bundle directory. Everything
// printed comes from the file; structural problems are reported with what
// and where, and make the command exit with status 7.
@mode(controlled) module emulator.cli.inspect;
import std.io;
import emulator.core.error;
import emulator.core.log;
import emulator.core.text;
import emulator.macho.bytes;
import emulator.macho.exports;
import emulator.macho.format;
import emulator.macho.objc;
import emulator.macho.parse;
import emulator.system.mapfile;
import emulator.loader.bundle;

public struct Options {
    public bool symbols;
    public bool objc;
    public optional<str<'static>> arch;
    public str<'static> path;
}

str prot(u32 p, u8[3]& buf) {
    (*buf)[0] = (p & 1) != 0 ? 'r' : '-';
    (*buf)[1] = (p & 2) != 0 ? 'w' : '-';
    (*buf)[2] = (p & 4) != 0 ? 'x' : '-';
    str s = buf;
    return s;
}

// The n-th (1-based) dependency's install name.
optional<str<'a>> dependency<'a>(slice<const u8, 'a> f, const parse.Image& im, u32 n) {
    u64 off = im->cmds;
    u32 seen = 0;
    for (u32 i = 0; i < im->ncmds; i++) {
        parse.Command c = parse.command(f, im, off, i);
        off = off + u64(c.size);
        if (!parse.is_dependency(c.cmd)) continue;
        seen++;
        if (seen != n) continue;
        if (parse.dylib(f, im, &c) is ok(d)) return some(parse.text(f, &c, d.name));
        return none;
    }
    return none;
}

// The section numbered n (1-based, in load-command order), as segname and
// sectname offsets.
// A damaged file can name section 0 or have counts that overflow u32;
// both give none.
optional<parse.Section> section_number(slice<const u8> f, const parse.Image& im, u32 n) {
    if (n == 0) return none;
    u64 off = im->cmds;
    u64 seen = 0;
    for (u32 i = 0; i < im->ncmds; i++) {
        parse.Command c = parse.command(f, im, off, i);
        off = off + u64(c.size);
        if (c.cmd != format.LC_SEGMENT_64 && c.cmd != format.LC_SEGMENT) continue;
        if (parse.segment(f, im, &c) is ok(s)) {
            if (u64(n) <= seen + u64(s.nsects)) return some(parse.section(f, im, &s, u32(u64(n) - seen - 1)));
            seen = seen + u64(s.nsects);
        }
    }
    return none;
}

// An nm-style letter: U undefined, A absolute, I indirect, T text, D data,
// B bss, S other section; lower case when the symbol is not external.
u8 symbol_letter(slice<const u8> f, const parse.Image& im, const parse.Symbol& s) {
    u8 t = s->kind & format.N_TYPE;
    u8 l = '?';
    if (t == format.N_UNDF || t == format.N_PBUD) l = 'U';
    if (t == format.N_ABS) l = 'A';
    if (t == format.N_INDR) l = 'I';
    if (t == format.N_SECT) {
        l = 'S';
        if (section_number(f, im, u32(s->sect)) is some(sec)) {
            str name = bytes.name16(f, usize(sec.name));
            if (text.equals(name, "__text")) l = 'T';
            if (text.equals(name, "__data")) l = 'D';
            if (text.equals(name, "__bss") || text.equals(name, "__common")) l = 'B';
        }
    }
    if (!parse.is_external(s) && l >= 'A' && l <= 'Z') l = l + 32;
    return l;
}

// The letter l as a one-byte string.
str<'static> letter(u8 l) {
    str<'static> all = "UAITDBSuaitdbs?";
    if (text.find(all, l) is some(i)) return all.sub(i, i + 1);
    return "?";
}

str<'static> ordinal_owner(i32 ord) {
    if (ord == 0) return "this image";
    if (ord == -1) return "the main executable";
    if (ord == -2) return "flat lookup";
    if (ord == -3) return "weak lookup";
    return "";
}

// Prints one image; returns the number of problems found (each printed).
u32 report_image(slice<const u8> f, const parse.Image& im, bool symbols, bool show_objc) {
    u32 problems = 0;
    io.println("  Header");
    io.println("    type:           {}", format.filetype_name(im->filetype));
    io.println("    cpu:            {} (cputype 0x{:x}, subtype 0x{:x})", format.cpu_name(im->cputype, im->cpusubtype), im->cputype, im->cpusubtype);
    io.println("    layout:         {}-bit {}-endian", im->is64 ? 64 : 32, im->big ? "big" : "little");
    io.print("    flags:          0x{:x}", im->flags);
    for (u32 bit = 0; bit < 32; bit++) {
        if ((im->flags & (u32(1) << bit)) == 0) continue;
        str<'static> n = format.flag_name(bit);
        if (n.len > 0) { io.print(" {}", n); } else { io.print(" bit{}", bit); }
    }
    io.println("");
    io.println("    load commands:  {} ({} bytes)", im->ncmds, im->sizeofcmds);

    // Pass 1: the command list, with a short description of each.
    io.println("  Load commands");
    u64 off = im->cmds;
    u32 unknown = 0;
    u32 ndeps = 0;
    u32 encrypted = 0;
    bool has_entry = false;
    optional<parse.Symtab> st = none;
    optional<parse.Chained> chained = none;
    exports.Trie trie = exports.Trie{0, 0};
    for (u32 i = 0; i < im->ncmds; i++) {
        parse.Command c = parse.command(f, im, off, i);
        off = off + u64(c.size);
        str<'static> name = format.command_name(c.cmd);
        if (name.len == 0) {
            unknown++;
            io.println("    {:>3}  unknown command 0x{:x} ({} bytes)", i, c.cmd, c.size);
            continue;
        }
        io.print("    {:>3}  {:<28} {:>5} bytes", i, name, c.size);
        if (c.cmd == format.LC_SEGMENT_64 || c.cmd == format.LC_SEGMENT) {
            auto r = parse.segment(f, im, &c);
            if (r is ok(s)) {
                u8[3] pb = {};
                u8[3] pm = {};
                io.println("  {} vm 0x{:x}-0x{:x} file 0x{:x}+0x{:x} {}/{} sections {}",
                           bytes.name16(f, usize(s.name)), s.vmaddr, s.vmaddr +% s.vmsize, s.fileoff, s.filesize,
                           prot(s.initprot, &mut pb), prot(s.maxprot, &mut pm), s.nsects);
                if (!parse.in_image(im, s.fileoff, s.filesize)) {
                    problems++;
                    io.println("         problem: the segment's file range lies outside the image");
                }
                for (u32 k = 0; k < s.nsects; k++) {
                    parse.Section x = parse.section(f, im, &s, k);
                    io.println("           {},{} addr 0x{:x} size 0x{:x} offset 0x{:x} align 2^{}",
                               bytes.name16(f, usize(x.segname)), bytes.name16(f, usize(x.name)), x.addr, x.size, x.offset, x.align);
                }
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (parse.is_dylib_command(c.cmd)) {
            auto r = parse.dylib(f, im, &c);
            if (r is ok(d)) {
                if (parse.is_dependency(c.cmd)) ndeps++;
                io.println("  {} (compatibility {}, current {})", parse.text(f, &c, d.name), format.version(d.compat), format.version(d.current));
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_LOAD_DYLINKER || c.cmd == format.LC_ID_DYLINKER || c.cmd == format.LC_RPATH
                   || c.cmd == format.LC_DYLD_ENVIRONMENT) {
            auto r = parse.lc_str(f, im, &c, 8, 12);
            if (r is ok(p)) io.println("  {}", parse.text(f, &c, p));
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_MAIN) {
            auto r = parse.main_command(f, im, &c);
            if (r is ok(ep)) {
                has_entry = true;
                io.println("  entry offset 0x{:x}, stack size {}", ep.entryoff, ep.stacksize);
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_UNIXTHREAD) {
            auto r = parse.unixthread_rip(f, im, &c);
            if (r is ok(rip)) {
                has_entry = true;
                if (rip is some(a)) { io.println("  x86_64 rip 0x{:x}", a); } else { io.println("  thread state of another architecture"); }
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_UUID) {
            auto r = parse.uuid(&c);
            if (r is ok(u)) {
                io.print("  ");
                for (usize k = 0; k < 16; k++) {
                    if (k == 4 || k == 6 || k == 8 || k == 10) io.print("-");
                    io.print("{:02X}", f[usize(u) + k]);
                }
                io.println("");
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_BUILD_VERSION) {
            auto r = parse.build_version(f, im, &c);
            if (r is ok(v)) io.println("  {} {}, SDK {}", format.platform_name(v.platform), format.version(v.minos), format.version(v.sdk));
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_VERSION_MIN_MACOSX || c.cmd == format.LC_VERSION_MIN_IPHONEOS
                   || c.cmd == format.LC_VERSION_MIN_TVOS || c.cmd == format.LC_VERSION_MIN_WATCHOS) {
            auto r = parse.version_min(f, im, &c);
            if (r is ok(v)) io.println("  minimum {}, SDK {}", format.version(v.version), format.version(v.sdk));
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_SOURCE_VERSION) {
            auto r = parse.source_version(f, im, &c);
            if (r is ok(v)) io.println("  {}.{}.{}.{}.{}", v >> 40, (v >> 30) & 0x3ff, (v >> 20) & 0x3ff, (v >> 10) & 0x3ff, v & 0x3ff);
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_SYMTAB) {
            auto r = parse.symtab(f, im, &c);
            if (r is ok(s)) {
                st = some(s);
                io.println("  {} symbols, {}-byte string table", s.nsyms, s.strsize);
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_DYSYMTAB) {
            auto r = parse.dysymtab(f, im, &c);
            if (r is ok(d)) io.println("  {} local, {} external defined, {} undefined", d.nlocal, d.nextdef, d.nundef);
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_DYLD_INFO || c.cmd == format.LC_DYLD_INFO_ONLY) {
            auto r = parse.dyld_info(f, im, &c);
            if (r is ok(d)) {
                io.println("  rebase {} B, bind {} B, weak bind {} B, lazy bind {} B, export {} B",
                           d.rebase.size, d.bind.size, d.weak_bind.size, d.lazy_bind.size, d.export_info.size);
                if (d.export_info.size > 0) trie = exports.Trie{im->base + u64(d.export_info.off), u64(d.export_info.size)};
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_ENCRYPTION_INFO || c.cmd == format.LC_ENCRYPTION_INFO_64) {
            auto r = parse.encryption(f, im, &c);
            if (r is ok(x)) {
                if (x.cryptid != 0) encrypted++;
                io.println("  cryptid {} ({}), range 0x{:x}+0x{:x}", x.cryptid, x.cryptid != 0 ? "encrypted" : "not encrypted", x.cryptoff, x.cryptsize);
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else if (c.cmd == format.LC_CODE_SIGNATURE || c.cmd == format.LC_FUNCTION_STARTS || c.cmd == format.LC_DATA_IN_CODE
                   || c.cmd == format.LC_SEGMENT_SPLIT_INFO || c.cmd == format.LC_DYLIB_CODE_SIGN_DRS
                   || c.cmd == format.LC_LINKER_OPTIMIZATION_HINT || c.cmd == format.LC_DYLD_EXPORTS_TRIE
                   || c.cmd == format.LC_DYLD_CHAINED_FIXUPS || c.cmd == format.LC_ATOM_INFO) {
            auto r = parse.linkedit(f, im, &c);
            if (r is ok(d)) {
                io.println("  data 0x{:x}, {} bytes", d.off, d.size);
                if (c.cmd == format.LC_DYLD_EXPORTS_TRIE) trie = exports.Trie{im->base + u64(d.off), u64(d.size)};
                if (c.cmd == format.LC_DYLD_CHAINED_FIXUPS) {
                    auto h = parse.chained(f, im, d);
                    if (h is ok(ch)) {
                        chained = some(ch);
                        io.println("         chained fixups version {}, {} imports (format {})", ch.version, ch.imports_count, ch.imports_format);
                    }
                    if (h is err(e)) {
                        if (e.kind == error.Kind.Invalid) problems++;
                        io.println("         {}: {}", e.kind == error.Kind.Invalid ? "problem" : "unsupported", e);
                    }
                }
            }
            if (r is err(e)) { problems++; io.println("  problem: {}", e); }
        } else {
            io.println("");
        }
    }

    // Symbols.
    if (st is some(s)) {
        u32 nstab = 0;
        u32 nundef = 0;
        u32 next = 0;
        u32 nlocal = 0;
        u32 bad_names = 0;
        for (u32 i = 0; i < s.nsyms; i++) {
            parse.Symbol y = parse.symbol(f, im, &s, i);
            if (parse.symbol_name(f, im, &s, &y).is_none()) bad_names++;
            if (parse.is_stab(&y)) { nstab++; } else if (parse.is_undefined(&y)) { nundef++; } else if (parse.is_external(&y)) { next++; } else { nlocal++; }
        }
        io.println("  Symbols: {} ({} external defined, {} undefined, {} local, {} debugging)", s.nsyms, next, nundef, nlocal, nstab);
        if (bad_names > 0) {
            problems++;
            io.println("    problem: {} symbol names lie outside the string table", bad_names);
        }
        if (symbols) {
            bool twolevel = (im->flags & 0x80) != 0;
            for (u32 i = 0; i < s.nsyms; i++) {
                parse.Symbol y = parse.symbol(f, im, &s, i);
                if (parse.is_stab(&y)) continue;
                str name = "<invalid name>";
                if (parse.symbol_name(f, im, &s, &y) is some(n)) { name = bytes.printable(n) ? n : "<unprintable name>"; }
                str<'static> l = letter(symbol_letter(f, im, &y));
                if (parse.is_undefined(&y)) {
                    u32 ord = parse.library_ordinal(&y);
                    if (!twolevel) {
                        io.println("    {:>18} {} {}", "", l, name);
                    } else if (ord == format.SELF_LIBRARY_ORDINAL) {
                        io.println("    {:>18} {} {}  (this image)", "", l, name);
                    } else if (ord == format.DYNAMIC_LOOKUP_ORDINAL) {
                        io.println("    {:>18} {} {}  (dynamic lookup)", "", l, name);
                    } else if (ord == format.EXECUTABLE_ORDINAL) {
                        io.println("    {:>18} {} {}  (the main executable)", "", l, name);
                    } else if (dependency(f, im, ord) is some(dep)) {
                        io.println("    {:>18} {} {}  (from {})", "", l, name, dep);
                    } else {
                        problems++;
                        io.println("    {:>18} {} {}  (problem: library ordinal {} has no dependency)", "", l, name, ord);
                    }
                } else {
                    io.println("    0x{:016x} {} {}", y.value, l, name);
                }
            }
        }
    } else {
        io.println("  Symbols: no LC_SYMTAB");
    }

    if (chained is some(ch)) {
        io.println("  Imports (chained fixups): {}", ch.imports_count);
        u32 bad = 0;
        for (u32 i = 0; i < ch.imports_count; i++) {
            parse.Import m = parse.chained_import(f, &ch, i);
            str name = "<invalid name>";
            bool named = false;
            if (parse.import_name(f, &ch, &m) is some(n)) { named = true; name = bytes.printable(n) ? n : "<unprintable name>"; }
            if (!named) bad++;
            if (!symbols) continue;
            str<'static> special = ordinal_owner(m.lib_ordinal);
            str weak = m.weak ? " weak" : "";
            if (special.len > 0) {
                io.println("    {}{}  ({})", name, weak, special);
            } else {
                optional<str> dep = none;
                if (m.lib_ordinal > 0) dep = dependency(f, im, u32(m.lib_ordinal));
                if (dep is some(d)) {
                    io.println("    {}{}  (from {})", name, weak, d);
                } else {
                    bad++;
                    io.println("    {}{}  (problem: library ordinal {} has no dependency)", name, weak, m.lib_ordinal);
                }
            }
        }
        if (bad > 0) {
            problems++;
            io.println("    problem: {} imports have an invalid name or library ordinal", bad);
        }
    }
    if (trie.size > 0) {
        auto n = exports.count(f, trie);
        if (n is ok(v)) io.println("  Exports trie: {} bytes, {} exports", trie.size, v);
        if (n is err(e)) {
            if (e.kind == error.Kind.Invalid) problems++;
            io.println("  Exports trie: {} bytes; problem: {}", trie.size, e);
        }
    }

    if (objc.has_metadata(f, im)) {
        if (show_objc) {
            problems = problems + report_objc(f, im);
        } else {
            io.println("  Objective-C: metadata present (--objc shows it)");
        }
    }

    // What Quasar can do with this image.
    io.println("  Quasar support");
    bool x86 = im->cputype == format.CPU_TYPE_X86_64;
    if (x86) {
        io.println("    architecture:   x86_64, executed natively");
    } else {
        io.println("    architecture:   {} is not supported for execution (only x86_64)", format.cpu_name(im->cputype, im->cpusubtype));
    }
    bool runnable_type = im->filetype == format.MH_EXECUTE || im->filetype == format.MH_DYLIB || im->filetype == format.MH_BUNDLE;
    if (!runnable_type) io.println("    file type:      {} cannot be loaded", format.filetype_name(im->filetype));
    if (im->filetype == format.MH_EXECUTE && !has_entry) {
        problems++;
        io.println("    problem:        executable without LC_MAIN or LC_UNIXTHREAD");
    }
    if (encrypted > 0) io.println("    encryption:     the image is encrypted (cryptid != 0) and cannot be run");
    if (unknown > 0) io.println("    unknown:        {} load commands this version does not know", unknown);
    if (x86 && im->filetype == format.MH_EXECUTE) {
        io.println("    loading:        `quasar run` loads executables within the subset in docs/LOADING.md;");
        io.println("                    it checks dependencies and imports when it loads");
    }
    return problems;
}

// ---- Objective-C metadata (--objc) ---------------------------------------------------

// Counts and prints a reader error as a problem.
u32 objc_problem(str indent, error.Error e) {
    io.println("{}problem: {}", indent, e);
    return e.kind == error.Kind.Invalid ? 1 : 0;
}

// Where an imported symbol comes from, for a pointer bound to it.
void print_origin(slice<const u8> f, const parse.Image& im, const objc.Ptr& p) {
    str<'static> special = ordinal_owner(i32(p->ordinal));
    if (special.len > 0) {
        io.print(" (imported, {})", special);
    } else if (p->ordinal > 0) {
        if (dependency(f, im, u32(p->ordinal)) is some(d)) { io.print(" (imported from {})", d); } else { io.print(" (imported)"); }
    } else {
        io.print(" (imported)");
    }
}

// The methods of the list at a, one line each: "SIGN name  types".
// imps: whether the list has implementations (not a protocol's).
u32 objc_methods(slice<const u8> f, const objc.Reader& r, u64 a, str sign, str note, bool imps) {
    if (a == 0) return 0;
    u32 problems = 0;
    auto lr = r->method_list(a);
    if (lr is err(e)) return objc_problem("      ", e);
    objc.List l = lr.unwrap();
    if (objc.relative(&l)) io.println("      (relative method list, {} methods)", l.count);
    for (u32 i = 0; i < l.count; i++) {
        auto mr = r->method(&l, i);
        if (mr is err(e)) { problems = problems + objc_problem("      ", e); continue; }
        objc.Method m = mr.unwrap();
        str name = "";
        str types = "";
        if (r->string(m.name, "method name") is ok(n)) name = bytes.printable(n) ? n : "<unprintable name>";
        if (m.types != 0) {
            if (r->string(m.types, "method types") is ok(t)) types = bytes.printable(t) ? t : "<unprintable types>";
        }
        io.print("      {} {}  {}{}", sign, name, types, note);
        if (imps && m.imp.kind == objc.PtrKind.Null) io.print("  (no implementation)");
        if (m.imp.kind == objc.PtrKind.Import) io.print("  (implementation {})", r->import_name(&m.imp));
        io.println("");
    }
    return problems;
}

u32 objc_ivars(const objc.Reader& r, u64 a) {
    if (a == 0) return 0;
    u32 problems = 0;
    auto lr = r->ivar_list(a);
    if (lr is err(e)) return objc_problem("      ", e);
    objc.List l = lr.unwrap();
    for (u32 i = 0; i < l.count; i++) {
        auto vr = r->ivar(&l, i);
        if (vr is err(e)) { problems = problems + objc_problem("      ", e); continue; }
        objc.Ivar v = vr.unwrap();
        str name = "";
        str type = "";
        if (v.name != 0) { if (r->string(v.name, "ivar name") is ok(n)) name = bytes.printable(n) ? n : "<unprintable name>"; }
        if (v.type != 0) { if (r->string(v.type, "ivar type") is ok(t)) type = bytes.printable(t) ? t : "<unprintable type>"; }
        io.println("      ivar {}  {}  offset {}, size {}, alignment 2^{}", name, type, v.offset, v.size, v.alignment);
    }
    return problems;
}

u32 objc_properties(const objc.Reader& r, u64 a, str kind) {
    if (a == 0) return 0;
    u32 problems = 0;
    auto lr = r->property_list(a);
    if (lr is err(e)) return objc_problem("      ", e);
    objc.List l = lr.unwrap();
    for (u32 i = 0; i < l.count; i++) {
        auto pr = r->property(&l, i);
        if (pr is err(e)) { problems = problems + objc_problem("      ", e); continue; }
        objc.Property p = pr.unwrap();
        str name = "";
        str attrs = "";
        if (r->string(p.name, "property name") is ok(n)) name = bytes.printable(n) ? n : "<unprintable name>";
        if (p.attributes != 0) { if (r->string(p.attributes, "property attributes") is ok(t)) attrs = bytes.printable(t) ? t : "<unprintable attributes>"; }
        io.println("      {} {}  {}", kind, name, attrs);
    }
    return problems;
}

u32 objc_protocol_refs(const objc.Reader& r, u64 a) {
    if (a == 0) return 0;
    u32 problems = 0;
    auto nr = r->protocol_count(a);
    if (nr is err(e)) return objc_problem("      ", e);
    u64 n = nr.unwrap();
    for (u64 i = 0; i < n; i++) {
        auto pr = r->protocol_entry(a, i);
        if (pr is err(e)) { problems = problems + objc_problem("      ", e); continue; }
        objc.Ptr p = pr.unwrap();
        auto name = r->protocol_name(&p);
        if (name is err(e)) { problems = problems + objc_problem("      ", e); continue; }
        str s = name.unwrap();
        io.println("      conforms to {}", bytes.printable(s) ? s : "<unprintable name>");
    }
    return problems;
}

// "root meta arc ..." for class_ro_t flags.
void print_ro_flags(u32 flags) {
    if ((flags & objc.RO_ROOT) != 0) io.print(" root");
    if ((flags & objc.RO_HIDDEN) != 0) io.print(" hidden");
    if ((flags & objc.RO_EXCEPTION) != 0) io.print(" exception");
    if ((flags & objc.RO_IS_ARC) != 0) io.print(" arc");
    if ((flags & objc.RO_HAS_CXX_STRUCTORS) != 0) io.print(" c++-structors");
    if ((flags & objc.RO_HAS_CXX_DTOR_ONLY) != 0) io.print(" c++-destructor-only");
    if ((flags & objc.RO_HAS_WEAK_WITHOUT_ARC) != 0) io.print(" weak-without-arc");
}

// A pointer to a class, as a name with its origin.
u32 print_class_ref(slice<const u8> f, const parse.Image& im, const objc.Reader& r, const objc.Ptr& p) {
    if (p->kind == objc.PtrKind.Null) { io.print("none"); return 0; }
    auto nr = r->class_name(p);
    if (nr is err(e)) { io.println(""); return objc_problem("      ", e); }
    str n = nr.unwrap();
    io.print("{}", bytes.printable(n) ? n : "<unprintable name>");
    if (p->kind == objc.PtrKind.Import) print_origin(f, im, p);
    return 0;
}

u32 objc_class(slice<const u8> f, const parse.Image& im, const objc.Reader& r, u64 a) {
    u32 problems = 0;
    auto cr = r->class_at(a);
    if (cr is err(e)) return objc_problem("    ", e);
    objc.Class c = cr.unwrap();
    auto rr = r->ro_at(c.data);
    if (rr is err(e)) return objc_problem("    ", e);
    objc.Ro ro = rr.unwrap();
    str name = "";
    if (r->string(ro.name, "class name") is ok(n)) name = bytes.printable(n) ? n : "<unprintable name>";
    io.println("    class {}", name);
    io.print("      superclass: ");
    problems = problems + print_class_ref(f, im, r, &c.superclass);
    io.println("");
    io.print("      flags:");
    print_ro_flags(ro.flags);
    if ((c.data_bits & (objc.DATA_SWIFT_LEGACY | objc.DATA_SWIFT_STABLE)) != 0) io.print(" swift");
    if ((ro.flags & objc.RO_META) != 0) {
        problems++;
        io.print(" (problem: a class's data is marked as a metaclass's)");
    }
    io.println("");
    io.println("      instance size {} (ivars start at {})", ro.instance_size, ro.instance_start);
    problems = problems + objc_ivars(r, ro.ivars);
    problems = problems + objc_properties(r, ro.properties, "property");
    problems = problems + objc_protocol_refs(r, ro.protocols);
    problems = problems + objc_methods(f, r, ro.methods, "-", "", true);
    // The class methods are the metaclass's instance methods.
    if (c.isa.kind == objc.PtrKind.Local) {
        auto mr = r->class_at(c.isa.addr);
        if (mr is err(e)) return problems + objc_problem("      ", e);
        objc.Class m = mr.unwrap();
        auto mro = r->ro_at(m.data);
        if (mro is err(e)) return problems + objc_problem("      ", e);
        objc.Ro mo = mro.unwrap();
        if ((mo.flags & objc.RO_META) == 0) {
            problems++;
            io.println("      problem: the metaclass's data is not marked as a metaclass's");
        }
        io.print("      metaclass superclass: ");
        problems = problems + print_class_ref(f, im, r, &m.superclass);
        io.println("");
        problems = problems + objc_properties(r, mo.properties, "class property");
        problems = problems + objc_methods(f, r, mo.methods, "+", "", true);
    } else {
        problems++;
        io.println("      problem: the class's isa is not this image's metaclass");
    }
    return problems;
}

u32 objc_category(slice<const u8> f, const parse.Image& im, const objc.Reader& r, u64 a) {
    u32 problems = 0;
    auto cr = r->category_at(a);
    if (cr is err(e)) return objc_problem("    ", e);
    objc.Category c = cr.unwrap();
    str name = "";
    if (r->string(c.name, "category name") is ok(n)) name = bytes.printable(n) ? n : "<unprintable name>";
    io.print("    category {} on ", name);
    problems = problems + print_class_ref(f, im, r, &c.cls);
    io.println("");
    problems = problems + objc_protocol_refs(r, c.protocols);
    problems = problems + objc_properties(r, c.instance_properties, "property");
    problems = problems + objc_properties(r, c.class_properties, "class property");
    problems = problems + objc_methods(f, r, c.instance_methods, "-", "", true);
    problems = problems + objc_methods(f, r, c.class_methods, "+", "", true);
    return problems;
}

u32 objc_protocol(slice<const u8> f, const objc.Reader& r, u64 a) {
    u32 problems = 0;
    auto pr = r->protocol_at(a);
    if (pr is err(e)) return objc_problem("    ", e);
    objc.Protocol p = pr.unwrap();
    str name = "";
    if (r->string(p.name, "protocol name") is ok(n)) name = bytes.printable(n) ? n : "<unprintable name>";
    io.println("    protocol {}", name);
    problems = problems + objc_protocol_refs(r, p.protocols);
    problems = problems + objc_properties(r, p.instance_properties, "property");
    problems = problems + objc_properties(r, p.class_properties, "class property");
    problems = problems + objc_methods(f, r, p.instance_methods, "-", "", false);
    problems = problems + objc_methods(f, r, p.class_methods, "+", "", false);
    problems = problems + objc_methods(f, r, p.optional_instance_methods, "-", "  (optional)", false);
    problems = problems + objc_methods(f, r, p.optional_class_methods, "+", "  (optional)", false);
    return problems;
}

// The class names a reference section's entries stand for, on one line.
u32 objc_class_names(slice<const u8> f, const parse.Image& im, const objc.Reader& r, u32 k, str label) {
    u64 n = r->count(k);
    if (n == 0) return 0;
    u32 problems = 0;
    io.print("    {}:", label);
    for (u64 i = 0; i < n; i++) {
        auto er = r->entry(k, i);
        if (er is err(e)) { io.println(""); return problems + objc_problem("      ", e); }
        objc.Ptr p = er.unwrap();
        io.print(" ");
        problems = problems + print_class_ref(f, im, r, &p);
    }
    io.println("");
    return problems;
}

// The Objective-C part of `inspect --objc`; returns the problems found.
u32 report_objc(slice<const u8> f, const parse.Image& im) {
    io.println("  Objective-C");
    auto rr = objc.Reader.open(f, im);
    if (rr.as_ref() is err(e)) return objc_problem("    ", *e);
    objc.Reader r = rr.unwrap();
    u32 problems = 0;
    if (r.has_info) {
        io.print("    image info: version {}, flags 0x{:x}", r.info_version, r.info_flags);
        if ((r.info_flags & objc.INFO_HAS_CATEGORY_CLASS_PROPERTIES) != 0) io.print(" category-class-properties");
        if ((r.info_flags & objc.INFO_SUPPORTS_GC) != 0) io.print(" supports-gc");
        if ((r.info_flags & objc.INFO_REQUIRES_GC) != 0) io.print(" requires-gc");
        if ((r.info_flags & objc.INFO_OPTIMIZED_BY_DYLD) != 0) io.print(" optimized-by-dyld");
        if ((r.info_flags & objc.INFO_IS_SIMULATED) != 0) io.print(" simulated");
        if (objc.swift_version(r.info_flags) != 0) io.print(" swift-{}", objc.swift_version(r.info_flags));
        io.println("");
    } else {
        io.println("    image info: none");
    }
    io.println("    classes: {}, categories: {}, protocols: {}", r.count(objc.CLASSLIST), r.count(objc.CATLIST), r.count(objc.PROTOLIST));
    for (u64 i = 0; i < r.count(objc.CLASSLIST); i++) {
        auto er = r.entry(objc.CLASSLIST, i);
        if (er is err(e)) { problems = problems + objc_problem("    ", e); continue; }
        objc.Ptr p = er.unwrap();
        if (p.kind != objc.PtrKind.Local) { problems++; io.println("    problem: class list entry {} is not a class of this image", i); continue; }
        problems = problems + objc_class(f, im, &r, p.addr);
    }
    for (u64 i = 0; i < r.count(objc.CATLIST); i++) {
        auto er = r.entry(objc.CATLIST, i);
        if (er is err(e)) { problems = problems + objc_problem("    ", e); continue; }
        objc.Ptr p = er.unwrap();
        if (p.kind != objc.PtrKind.Local) { problems++; io.println("    problem: category list entry {} is not a category of this image", i); continue; }
        problems = problems + objc_category(f, im, &r, p.addr);
    }
    for (u64 i = 0; i < r.count(objc.PROTOLIST); i++) {
        auto er = r.entry(objc.PROTOLIST, i);
        if (er is err(e)) { problems = problems + objc_problem("    ", e); continue; }
        objc.Ptr p = er.unwrap();
        if (p.kind != objc.PtrKind.Local) { problems++; io.println("    problem: protocol list entry {} is not a protocol of this image", i); continue; }
        problems = problems + objc_protocol(f, &r, p.addr);
    }
    // Selector references: each must hold a selector name.
    u64 nsel = r.count(objc.SELREFS);
    u32 bad = 0;
    for (u64 i = 0; i < nsel; i++) {
        auto er = r.entry(objc.SELREFS, i);
        bool good = false;
        if (er is ok(p)) {
            if (p.kind == objc.PtrKind.Local) good = r.string(p.addr, "selector").is_ok();
        }
        if (!good) bad++;
    }
    io.println("    selector references: {}", nsel);
    if (bad > 0) { problems++; io.println("      problem: {} selector references do not hold a selector name", bad); }
    problems = problems + objc_class_names(f, im, &r, objc.CLASSREFS, "class references");
    problems = problems + objc_class_names(f, im, &r, objc.SUPERREFS, "superclass references");
    problems = problems + objc_class_names(f, im, &r, objc.NLCLSLIST, "classes with +load");
    u64 nprot = r.count(objc.PROTOREFS);
    if (nprot > 0) io.println("    protocol references: {}", nprot);
    u64 nlcat = r.count(objc.NLCATLIST);
    if (nlcat > 0) io.println("    categories with +load: {}", nlcat);
    return problems;
}

// Inspects the Mach-O file at path; returns the exit status.
public i32 run(const Options& o) {
    str path = o->path;
    text.Fixed exe = text.Fixed.empty();
    mapfile.Kind k = mapfile.Kind.Missing;
    auto kind = mapfile.kind_of(path);
    if (kind is ok(v)) { k = v; }
    if (kind is err(e)) { log.error("{}", e); return e.exit_status(); }
    if (k == mapfile.Kind.Missing) {
        error.Error e = error.os(2, "cannot open {}", path);
        log.error("{}", e);
        return e.exit_status();
    }
    io.println("File: {}", path);
    if (k == mapfile.Kind.Directory) {
        auto b = bundle.executable(path, &mut exe);
        if (b is err(e)) { log.error("{}", e); return e.exit_status(); }
        if (b is ok(found)) {
            if (!found) {
                error.Error e = error.make(error.Kind.Unsupported, "{} is a directory without Contents/Info.plist, not an application bundle", path);
                log.error("{}", e);
                return e.exit_status();
            }
        }
        path = exe.as_str();
        io.println("Bundle executable: {}", path);
    }
    mapfile.MappedFile m = mapfile.MappedFile.empty();
    if (mapfile.map(path, &mut m) is err(e)) { log.error("{}", e); return e.exit_status(); }
    slice<const u8> f = m.bytes();
    io.println("Size: {} bytes", f.len);

    parse.Universal u = parse.Universal{false, false, 0};
    auto ur = parse.universal(f);
    if (ur is ok(v)) { u = v; }
    if (ur is err(e)) { log.error("{}", e); return e.exit_status(); }
    if (u.fat) {
        io.println("Format: Mach-O universal binary ({}), {} architectures", u.fat64 ? "fat_arch_64" : "fat_arch", u.count);
    } else {
        io.println("Format: Mach-O (single architecture)");
    }

    u32 problems = 0;
    u32 shown = 0;
    for (u32 i = 0; i < u.count; i++) {
        auto ar = parse.arch(f, &u, i);
        if (ar is err(e)) {
            problems++;
            io.println("");
            io.println("Architecture {} of {}", i + 1, u.count);
            io.println("  problem: {}", e);
            continue;
        }
        parse.Arch a = ar.unwrap();
        str<'static> cpu = format.cpu_name(a.cputype, a.cpusubtype);
        if (o->arch is some(want)) {
            if (!text.equals(cpu, want)) continue;
        }
        shown++;
        io.println("");
        if (u.fat) {
            io.println("Architecture {} of {}: {} (offset 0x{:x}, {} bytes, align 2^{})", i + 1, u.count, cpu, a.offset, a.size, a.align);
        } else {
            io.println("Architecture: {}", cpu);
        }
        auto ir = parse.image(f, a.offset, a.size);
        if (ir is err(e)) {
            problems++;
            io.println("  problem: {}", e);
            continue;
        }
        parse.Image im = ir.unwrap();
        if (u.fat && (im.cputype != a.cputype || im.cpusubtype != a.cpusubtype)) {
            problems++;
            io.println("  problem: the universal header says {} but the image header says {}", cpu, format.cpu_name(im.cputype, im.cpusubtype));
        }
        problems = problems + report_image(f, &im, o->symbols, o->objc);
    }
    if (o->arch is some(want)) {
        if (shown == 0) {
            error.Error e = error.make(error.Kind.Unsupported, "{} has no {} architecture", path, want);
            log.error("{}", e);
            return e.exit_status();
        }
    }
    io.println("");
    if (problems > 0) {
        io.println("Result: {} problem(s) found; the file is malformed", problems);
        return error.exit_status_of(error.Kind.Invalid);
    }
    io.println("Result: well-formed Mach-O");
    return 0;
}
