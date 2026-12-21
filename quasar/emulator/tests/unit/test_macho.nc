// Unit tests of emulator.macho.bytes and emulator.macho.parse on images
// built byte by byte here: valid thin and universal files in both byte
// orders and widths, and each malformation the parser must reject.
@mode(controlled) module test_macho;
import emulator.core.error;
import emulator.core.text;
import emulator.macho.bytes;
import emulator.macho.format;
import emulator.macho.parse;
import emulator.loader.bundle;
import emulator.tests.support.check;

void put32(slice<u8> b, usize off, u32 v, bool big) {
    for (usize i = 0; i < 4; i++) {
        u32 shift = big ? u32(8 * (3 - i)) : u32(8 * i);
        b[off + i] = u8((v >> shift) & 0xff);
    }
}
void put64(slice<u8> b, usize off, u64 v) {
    put32(b, off, u32(v & 0xffffffff), false);
    put32(b, off + 4, u32(v >> 32), false);
}
void puts(slice<u8> b, usize off, str s) {
    for (usize i = 0; i < s.len; i++) b[off + i] = s[i];
}

// A 64-bit little-endian x86_64 executable header with ncmds commands of
// sizeofcmds bytes.
void header64(slice<u8> b, u32 ncmds, u32 sizeofcmds) {
    put32(b, 0, format.MH_MAGIC_64, false);
    put32(b, 4, format.CPU_TYPE_X86_64, false);
    put32(b, 8, 3, false);
    put32(b, 12, format.MH_EXECUTE, false);
    put32(b, 16, ncmds, false);
    put32(b, 20, sizeofcmds, false);
    put32(b, 24, format.MH_PIE, false);
}

// The string, or "<none>", so a failed lookup is reported rather than panicking.
str<'a> got<'a>(optional<str<'a>> o) {
    if (o is some(v)) return v;
    return "<none>";
}

bool invalid_with(result<parse.Image, error.Error> r, str part) {
    if (r is err(e)) {
        bool found = bundle_contains(e.message(), part);
        if (!found) check.str_eq(e.message(), part, "error message");
        return e.kind == error.Kind.Invalid && found;
    }
    return false;
}

bool bundle_contains(str s, str part) {
    if (part.len > s.len) return false;
    for (usize i = 0; i + part.len <= s.len; i++) {
        if (text.equals(s.sub(i, i + part.len), part)) return true;
    }
    return false;
}

void test_bytes() {
    u8[8] a = {0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08};
    slice<const u8> s = &a;
    check.that(bytes.u32_at(s, 0, false) == 0x04030201 && bytes.u32_at(s, 0, true) == 0x01020304, "u32 both orders");
    check.that(bytes.u64_at(s, 0, false) == 0x0807060504030201 && bytes.u64_at(s, 0, true) == 0x0102030405060708, "u64 both orders");
    check.that(bytes.u16_at(s, 6, false) == 0x0807 && bytes.u16_at(s, 6, true) == 0x0708, "u16 both orders");
    check.that(bytes.fits(s, 0, 8) && bytes.fits(s, 8, 0) && !bytes.fits(s, 1, 8) && !bytes.fits(s, 9, 0), "fits");
    check.that(!bytes.fits(s, ~u64(0), 2) && !bytes.fits(s, 2, ~u64(0)), "fits never overflows");
    u8[6] t = {'a', 'b', 0, 'c', 'd', 'e'};
    slice<const u8> ts = &t;
    check.str_eq(got(bytes.cstr(ts, 0, 6)), "ab", "cstr");
    check.that(bytes.cstr(ts, 3, 6).is_none(), "cstr without NUL");
    check.that(bytes.cstr(ts, 0, 2).is_none(), "cstr NUL past max");
    check.that(bytes.cstr(ts, 9, 2).is_none(), "cstr past end");
    check.that(bytes.printable("_main") && !bytes.printable("a\x01"), "printable");
}

void test_container() {
    u8[64] z = {};
    slice<u8> b = &mut z;
    check.that(parse.universal(b.sub(0, 3)).is_err(), "3 bytes is not Mach-O");
    u8[4] elf = {0x7f, 'E', 'L', 'F'};
    auto r = parse.universal(&elf);
    if (r is err(e)) {
        check.that(e.kind == error.Kind.Unsupported, "ELF is unsupported, not invalid");
        check.str_eq(e.message(), "not a Mach-O file (it is an ELF file)", "ELF message");
    } else { check.that(false, "ELF rejected"); }

    // Universal: count 0, a Java-like count, a truncated table, and one valid entry.
    put32(b, 0, format.FAT_MAGIC, true);
    put32(b, 4, 0, true);
    check.that(parse.universal(b).is_err(), "fat with no architectures");
    put32(b, 4, 52, true);
    auto java = parse.universal(b);
    check.that(java.is_err() && java.unwrap_err().kind == error.Kind.Unsupported, "0xcafebabe with 52 entries is not fat");
    put32(b, 4, 3, true);
    check.that(parse.universal(b).is_err(), "fat table past the end");
    put32(b, 4, 1, true);
    auto u = parse.universal(b);
    check.that(u.is_ok() && u.unwrap().fat && !u.unwrap().fat64 && u.unwrap().count == 1, "fat with one entry");
    put32(b, 8, format.CPU_TYPE_ARM64, true);
    put32(b, 12, 0, true);
    put32(b, 16, 32, true);   // offset
    put32(b, 20, 32, true);   // size
    put32(b, 24, 5, true);    // align
    parse.Universal uv = u.unwrap();
    auto a = parse.arch(b, &uv, 0);
    check.that(a.is_ok() && a.unwrap().offset == 32 && a.unwrap().size == 32 && a.unwrap().align == 5, "fat_arch read big-endian");
    put32(b, 20, 33, true);
    check.that(parse.arch(b, &uv, 0).is_err(), "slice past the end of the file");
    put32(b, 16, 8, true);
    put32(b, 20, 8, true);
    check.that(parse.arch(b, &uv, 0).is_err(), "slice overlapping the header");
    check.that(parse.arch(b, &uv, 1).is_err(), "index past the count");
}

void test_image() {
    u8[512] z = {};
    slice<u8> b = &mut z;
    // A valid image: one LC_UUID (24 bytes) and one LC_LOAD_DYLIB (40 bytes).
    header64(b, 2, 64);
    put32(b, 32, format.LC_UUID, false);
    put32(b, 36, 24, false);
    put32(b, 56, format.LC_LOAD_DYLIB, false);
    put32(b, 60, 40, false);
    put32(b, 64, 24, false);            // name offset
    put32(b, 72, 0x10f0000, false);     // current 271.0.0
    put32(b, 76, 0x10000, false);       // compat 1.0.0
    puts(b, 56 + 24, "/usr/lib/libz.1.dylib");   // 21 bytes + NUL > 16: too long for 40
    auto bad = parse.image(b, 0, 512);
    check.that(bad.is_ok(), "image header and command walk");
    parse.Image im = bad.unwrap();
    check.that(im.is64 && !im.big && im.ncmds == 2 && im.cmds == 32 && im.filetype == format.MH_EXECUTE, "header fields");
    parse.Command c0 = parse.command(b, &im, im.cmds, 0);
    check.that(c0.cmd == format.LC_UUID && c0.size == 24, "first command");
    parse.Command c1 = parse.command(b, &im, im.cmds + 24, 1);
    check.that(parse.is_dependency(c1.cmd), "LC_LOAD_DYLIB is a dependency");
    check.that(parse.dylib(b, &im, &c1).is_err(), "dylib name not terminated inside its command");
    puts(b, 56 + 24, "/usr/lib/libz.1");   // 15 bytes + NUL fills the command
    b[56 + 24 + 15] = 0;
    auto d = parse.dylib(b, &im, &c1);
    check.that(d.is_ok(), "dylib decodes");
    if (d is ok(v)) {
        check.str_eq(parse.text(b, &c1, v.name), "/usr/lib/libz.1", "dylib name");
        check.that(format.version(v.current).major == 271 && format.version(v.compat).major == 1, "dylib versions");
    }
    put32(b, 64, 8, false);
    check.that(parse.dylib(b, &im, &c1).is_err(), "name offset inside the fixed part");
    put32(b, 64, 40, false);
    check.that(parse.dylib(b, &im, &c1).is_err(), "name offset past cmdsize");
    put32(b, 64, 24, false);

    check.that(invalid_with(parse.image(b, 0, 16), "Mach-O header is truncated"), "truncated header");
    put32(b, 20, 600, false);
    check.that(invalid_with(parse.image(b, 0, 512), "extend past the end"), "sizeofcmds too large");
    put32(b, 20, 64, false);
    put32(b, 16, 3, false);
    check.that(invalid_with(parse.image(b, 0, 512), "ncmds 3 is too large"), "ncmds too large");
    put32(b, 16, 2, false);
    put32(b, 36, 4, false);
    check.that(invalid_with(parse.image(b, 0, 512), "cmdsize 4, less than 8"), "cmdsize under 8");
    put32(b, 36, 28, false);
    check.that(invalid_with(parse.image(b, 0, 512), "not a multiple of 8"), "misaligned cmdsize");
    put32(b, 36, 72, false);
    check.that(invalid_with(parse.image(b, 0, 512), "extends past the load commands"), "command past sizeofcmds");
    put32(b, 36, 24, false);
    check.that(parse.image(b, 0, 512).is_ok(), "restored image is valid");
    put32(b, 0, 0x12345678, false);
    check.that(invalid_with(parse.image(b, 0, 512), "not a Mach-O header"), "bad magic inside a slice");
}

void test_big_endian_32() {
    // A big-endian 32-bit PowerPC header with one LC_SEGMENT holding one section.
    u8[256] z = {};
    slice<u8> b = &mut z;
    put32(b, 0, format.MH_MAGIC, true);
    put32(b, 4, format.CPU_TYPE_POWERPC, true);
    put32(b, 12, format.MH_EXECUTE, true);
    put32(b, 16, 1, true);
    put32(b, 20, 56 + 68, true);
    usize c = 28;
    put32(b, c, format.LC_SEGMENT, true);
    put32(b, c + 4, 56 + 68, true);
    puts(b, c + 8, "__TEXT");
    put32(b, c + 24, 0x1000, true);
    put32(b, c + 28, 0x2000, true);
    put32(b, c + 48, 1, true);
    puts(b, c + 56, "__text");
    puts(b, c + 72, "__TEXT");
    put32(b, c + 56 + 32, 0x1100, true);
    put32(b, c + 56 + 36, 0x40, true);
    auto u = parse.universal(b);
    check.that(u.is_ok() && !u.unwrap().fat, "big-endian thin file");
    parse.Universal uv = u.unwrap();
    auto a = parse.arch(b, &uv, 0);
    check.that(a.is_ok() && a.unwrap().cputype == format.CPU_TYPE_POWERPC, "ppc cputype read big-endian");
    auto r = parse.image(b, 0, 256);
    check.that(r.is_ok(), "ppc image");
    parse.Image im = r.unwrap();
    check.that(!im.is64 && im.big, "32-bit big-endian");
    check.str_eq(format.cpu_name(im.cputype, im.cpusubtype), "ppc", "ppc name");
    parse.Command cmd = parse.command(b, &im, im.cmds, 0);
    auto s = parse.segment(b, &im, &cmd);
    check.that(s.is_ok(), "32-bit segment");
    if (s is ok(seg)) {
        check.str_eq(bytes.name16(b, usize(seg.name)), "__TEXT", "segment name");
        check.that(seg.vmaddr == 0x1000 && seg.vmsize == 0x2000 && seg.nsects == 1 && !seg.is64, "segment fields");
        parse.Section x = parse.section(b, &im, &seg, 0);
        check.str_eq(bytes.name16(b, usize(x.name)), "__text", "section name");
        check.that(x.addr == 0x1100 && x.size == 0x40, "section fields");
    }
    put32(b, c + 48, 2, true);
    check.that(parse.segment(b, &im, &cmd).is_err(), "more sections than cmdsize holds");
}

void test_symbols_and_fixups() {
    // Symbol table: 2 nlist_64 at 64, strings at 96.
    u8[256] z = {};
    slice<u8> b = &mut z;
    header64(b, 1, 24);
    put32(b, 32, format.LC_SYMTAB, false);
    put32(b, 36, 24, false);
    put32(b, 40, 64, false);   // symoff
    put32(b, 44, 2, false);    // nsyms
    put32(b, 48, 96, false);   // stroff
    put32(b, 52, 16, false);   // strsize
    put32(b, 64, 1, false);
    b[68] = format.N_SECT | format.N_EXT;
    b[69] = 1;
    put64(b, 72, 0x100000f00);
    put32(b, 80, 7, false);
    b[84] = format.N_UNDF | format.N_EXT;
    b[86] = 0;
    b[87] = 1;                 // library ordinal 1
    puts(b, 96, "\x00_main\x00_puts\x00");
    parse.Image im = parse.image(b, 0, 256).unwrap();
    parse.Command c = parse.command(b, &im, im.cmds, 0);
    auto st = parse.symtab(b, &im, &c);
    check.that(st.is_ok(), "symtab");
    parse.Symtab t = st.unwrap();
    parse.Symbol s0 = parse.symbol(b, &im, &t, 0);
    parse.Symbol s1 = parse.symbol(b, &im, &t, 1);
    check.str_eq(got(parse.symbol_name(b, &im, &t, &s0)), "_main", "symbol 0 name");
    check.str_eq(got(parse.symbol_name(b, &im, &t, &s1)), "_puts", "symbol 1 name");
    check.that(s0.value == 0x100000f00 && !parse.is_undefined(&s0) && parse.is_external(&s0), "defined symbol");
    check.that(parse.is_undefined(&s1) && parse.library_ordinal(&s1) == 1, "undefined symbol and ordinal");
    put32(b, 80, 16, false);
    parse.Symbol s2 = parse.symbol(b, &im, &t, 1);
    check.that(parse.symbol_name(b, &im, &t, &s2).is_none(), "name offset outside the string table");
    put32(b, 44, 20, false);
    check.that(parse.symtab(b, &im, &c).is_err(), "symbols past the image");
    put32(b, 44, 2, false);
    put32(b, 52, 200, false);
    check.that(parse.symtab(b, &im, &c).is_err(), "string table past the image");

    // Chained fixups: header at 128, two DYLD_CHAINED_IMPORT entries, names.
    put32(b, 128, 0, false);        // version
    put32(b, 132, 0, false);
    put32(b, 136, 28, false);       // imports_offset
    put32(b, 140, 36, false);       // symbols_offset
    put32(b, 144, 2, false);        // imports_count
    put32(b, 148, 1, false);        // DYLD_CHAINED_IMPORT
    put32(b, 152, 0, false);
    put32(b, 156, 1 | (1 << 9), false);          // ordinal 1, name 1
    put32(b, 160, 0xff | (1 << 8) | (7 << 9), false);  // ordinal -1, weak, name 7
    puts(b, 164, "\x00_puts\x00_exit\x00");
    parse.Range r = parse.Range{128, 49};   // through the last NUL
    auto ch = parse.chained(b, &im, r);
    check.that(ch.is_ok(), "chained header");
    parse.Chained h = ch.unwrap();
    parse.Import i0 = parse.chained_import(b, &h, 0);
    parse.Import i1 = parse.chained_import(b, &h, 1);
    check.that(i0.lib_ordinal == 1 && !i0.weak, "import 0");
    check.that(i1.lib_ordinal == -1 && i1.weak, "import 1: main executable, weak");
    check.str_eq(got(parse.import_name(b, &h, &i0)), "_puts", "import 0 name");
    check.str_eq(got(parse.import_name(b, &h, &i1)), "_exit", "import 1 name");
    parse.Chained cut = parse.chained(b, &im, parse.Range{128, 48}).unwrap();
    check.that(parse.import_name(b, &cut, &i1).is_none(), "import name whose NUL lies past the data");
    put32(b, 148, 9, false);
    check.that(parse.chained(b, &im, r).is_err(), "unknown imports format");
    put32(b, 148, 1, false);
    put32(b, 144, 100, false);
    check.that(parse.chained(b, &im, r).is_err(), "imports past the data");
    put32(b, 144, 2, false);
    check.that(parse.chained(b, &im, parse.Range{128, 20}).is_err(), "data smaller than its header");
}

bool kind_is(result<void, error.Error> r, error.Kind k) {
    if (r is err(e)) return e.kind == k;
    return false;
}
// Whether the CFBundleExecutable of plist p reads as want.
bool value_is(str p, str want) {
    text.Fixed out = text.Fixed.empty();
    if (bundle.string_value(p, "CFBundleExecutable", "p", &mut out).is_err()) return false;
    return text.equals(out.as_str(), want);
}

void test_plist() {
    text.Fixed v = text.Fixed.empty();
    str good = "<?xml version=\"1.0\"?>\n<plist version=\"1.0\"><dict>\n  <key>CFBundleName</key><string>Demo</string>\n  <key>CFBundleExecutable</key>\n  <string>Demo Tool</string>\n</dict></plist>\n";
    check.that(value_is(good, "Demo Tool"), "XML plist value");
    check.that(value_is("<plist><dict><key>CFBundleExecutable</key><string>a&amp;b</string></dict></plist>", "a&b"), "entities are decoded");
    check.that(value_is("{ CFBundleExecutable = \"Old Style\"; }", "Old Style"), "OpenStep plist value");
    // {CFBundleExecutable = Demo} in the binary format (Python's plistlib).
    str bin = "bplist00\xd1\x01\x02_\x10\x12CFBundleExecutableTDemo\x08\x0b\x20\x00\x00\x00\x00\x00\x00\x01\x01\x00\x00\x00\x00\x00\x00\x00\x03\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x25";
    check.that(value_is(bin, "Demo"), "binary plist value");
    check.that(kind_is(bundle.string_value("bplist00\x01", "CFBundleExecutable", "p", &mut v), error.Kind.Invalid), "short binary plist");
    check.that(kind_is(bundle.string_value("hello", "CFBundleExecutable", "p", &mut v), error.Kind.Invalid), "not a dictionary");
    check.that(kind_is(bundle.string_value("<plist><dict></dict></plist>", "CFBundleExecutable", "p", &mut v), error.Kind.Invalid), "missing key");
    check.that(kind_is(bundle.string_value("<plist><dict><key>CFBundleExecutable</key><true/></dict></plist>", "CFBundleExecutable", "p", &mut v), error.Kind.Invalid), "value not a string");
    check.that(kind_is(bundle.string_value("<plist><dict><key>CFBundleExecutable</key><string>x</dict></plist>", "CFBundleExecutable", "p", &mut v), error.Kind.Invalid), "unterminated string");
    check.that(v.is_empty(), "a refusal leaves the value empty");
    check.that(bundle.index_of("abcabc", "ca").unwrap() == 2 && bundle.index_of("ab", "abc").is_none() && bundle.index_of("ab", "").is_none(), "index_of");
}

int main(void) {
    test_plist();
    test_bytes();
    test_container();
    test_image();
    test_big_endian_32();
    test_symbols_and_fixups();
    check.str_eq(format.command_name(format.LC_MAIN), "LC_MAIN", "command name");
    check.that(format.command_name(0x7777).len == 0, "unknown command has no name");
    check.str_eq(format.cpu_name(format.CPU_TYPE_ARM64, 2), "arm64e", "arm64e");
    check.str_eq(format.platform_name(1), "macOS", "platform");
    return check.finish("test_macho");
}
