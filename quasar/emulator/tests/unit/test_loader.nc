// Unit tests of the Phase 4 decoders and loader helpers on data built byte
// by byte here: LC_DYLD_INFO rebase and bind opcode streams, chained
// fixups, exports tries, the libSystem subset, dependency order and symbol
// resolution — and each malformation the decoders must reject.
@mode(controlled) module test_loader;
import emulator.core.error;
import emulator.core.text;
import emulator.macho.bytes;
import emulator.macho.exports;
import emulator.macho.fixups;
import emulator.macho.format;
import emulator.macho.parse;
import emulator.loader.image;
import emulator.loader.libsystem;
import emulator.tests.support.check;

void put8(slice<u8> b, usize off, u8 v) { b[off] = v; }
void put16(slice<u8> b, usize off, u16 v) { b[off] = u8(v & 0xff); b[off + 1] = u8(v >> 8); }
void put32(slice<u8> b, usize off, u32 v) {
    for (usize i = 0; i < 4; i++) b[off + i] = u8((v >> u32(8 * i)) & 0xff);
}
void put64(slice<u8> b, usize off, u64 v) {
    put32(b, off, u32(v & 0xffffffff));
    put32(b, off + 4, u32(v >> 32));
}
// Writes bytes s at off; returns the offset after them.
usize put(slice<u8> b, usize off, slice<const u8> s) {
    for (usize i = 0; i < s.len; i++) b[off + i] = s[i];
    return off + s.len;
}

bool contains(str s, str part) {
    if (part.len > s.len) return false;
    for (usize i = 0; i + part.len <= s.len; i++) {
        if (text.equals(s.sub(i, i + part.len), part)) return true;
    }
    return false;
}

// The error of a result, if it failed.
optional<error.Error> err_of<T>(result<T, error.Error> r) {
    if (r is err(e)) return some(e);
    return none;
}

// e is an error of kind k that mentions part.
bool fails(optional<error.Error> e, error.Kind k, str part) {
    if (e is some(x)) {
        bool found = contains(x.message(), part);
        if (!found || x.kind != k) check.str_eq(x.message(), part, "error message");
        return x.kind == k && found;
    }
    return false;
}

// ---- a synthetic image ---------------------------------------------------------------
//
// 1024 bytes. Segment 0: vmaddr 0x1000, file 0x000-0x100. Segment 1:
// vmaddr 0x2000, file 0x100-0x140. Opcode streams and tables from 0x200.

constexpr usize SIZE = 1024;
constexpr usize DATA = 0x200;

parse.Image synthetic() {
    return parse.Image{.base = 0, .size = u64(SIZE), .is64 = true, .big = false, .cputype = format.CPU_TYPE_X86_64,
                       .cpusubtype = 3, .filetype = format.MH_EXECUTE, .ncmds = 0, .sizeofcmds = 0, .flags = 0, .cmds = 32};
}

fixups.Segs two_segments() {
    fixups.Segs s = fixups.Segs{.count = 2};
    s.items[0] = fixups.Seg{0x1000, 0x1000, 0, 0x100, 5, 5, 0};
    s.items[1] = fixups.Seg{0x2000, 0x1000, 0x100, 0x40, 3, 3, 0};
    return s;
}

struct Seen {
    u32 n;
    fixups.Fixup[16] items;
}

result<void, error.Error> record(u64 ctx, const fixups.Fixup& x) {
    unsafe {
        Seen& s = &mut *ptr_from_addr::<Seen>(usize(ctx));
        if (s->n < 16) s->items[s->n] = *x;
        s->n++;
    }
    return ok();
}

Seen seen() { return Seen{.n = 0}; }

// ---- rebase opcodes ------------------------------------------------------------------

void test_rebases() {
    u8[1024] z = {};
    slice<u8> b = &mut z;
    parse.Image im = synthetic();
    fixups.Segs segs = two_segments();
    put64(b, 0x110, 0x1234);
    put64(b, 0x118, 0x5678);
    put64(b, 0x120, 0x9abc);
    // type pointer; segment 1 offset 0x10; rebase 2; skip-rebase 1x with
    // 0 bytes between; done.
    u8[9] ops = {0x11, 0x21, 0x10, 0x52, 0x00};
    usize end = put(b, DATA, &ops);
    Seen s = seen();
    fixups.Visitor v = fixups.Visitor{u64(addr(&mut s)), record};
    auto r = fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, &v);
    check.that(r.is_ok() && r.unwrap() == 2 && s.n == 2, "rebase: two pointers");
    check.that(s.items[0].kind == fixups.Kind.Rebase && s.items[0].vmaddr == 0x2010 && s.items[0].target == 0x1234 && s.items[0].segment == 1, "rebase: first location and target");
    check.that(s.items[1].vmaddr == 0x2018 && s.items[1].target == 0x5678, "rebase: second location and target");

    // DO_REBASE_ULEB_TIMES_SKIPPING_ULEB: 2 times, skipping 8 bytes.
    u8[6] ops2 = {0x11, 0x21, 0x10, 0x80, 0x02, 0x08};
    end = put(b, DATA, &ops2);
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, &v);
    check.that(r.is_ok() && s.n == 2 && s.items[0].vmaddr == 0x2010 && s.items[1].vmaddr == 0x2020 && s.items[1].target == 0x9abc, "rebase: times with skip");

    // An empty stream does nothing.
    r = fixups.rebases(b, &im, &segs, parse.Range{0, 0}, &v);
    check.that(r.is_ok() && r.unwrap() == 0, "rebase: empty stream");

    // Malformed streams.
    u8[1] unknown = {0x90};
    end = put(b, DATA, &unknown);
    check.that(fails(err_of(fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), 1}, &v)), error.Kind.Invalid, "unknown opcode 0x90"), "rebase: unknown opcode");
    u8[3] outside = {0x21, 0x3c, 0x51};   // offset 0x3c: only 4 bytes left in the segment's file data
    end = put(b, DATA, &outside);
    check.that(fails(err_of(fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), 3}, &v)), error.Kind.Invalid, "lies outside segment 1"), "rebase: pointer past the segment's file bytes");
    u8[2] cut = {0x21, 0x80};
    end = put(b, DATA, &cut);
    check.that(fails(err_of(fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), 2}, &v)), error.Kind.Invalid, "truncated"), "rebase: truncated uleb");
    u8[3] badseg = {0x25, 0x00, 0x51};
    end = put(b, DATA, &badseg);
    check.that(fails(err_of(fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), 3}, &v)), error.Kind.Invalid, "segment index 5"), "rebase: segment index out of range");
    u8[1] badtype = {0x12};
    end = put(b, DATA, &badtype);
    check.that(fails(err_of(fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), 1}, &v)), error.Kind.Unsupported, "rebase type 2"), "rebase: non-pointer type");
    u8[1] noseg = {0x52};
    end = put(b, DATA, &noseg);
    check.that(fails(err_of(fixups.rebases(b, &im, &segs, parse.Range{u32(DATA), 1}, &v)), error.Kind.Invalid, "segment index"), "rebase: no segment set");
    check.that(fails(err_of(fixups.rebases(b, &im, &segs, parse.Range{u32(SIZE - 2), 8}, &v)), error.Kind.Invalid, "outside the image"), "rebase: stream outside the image");
}

// ---- bind opcodes --------------------------------------------------------------------

str name_at(slice<const u8> b, u64 off) {
    if (bytes.cstr(b, usize(off), 64) is some(s)) return s;
    return "<none>";
}

void test_binds() {
    u8[1024] z = {};
    slice<u8> b = &mut z;
    parse.Image im = synthetic();
    fixups.Segs segs = two_segments();
    // ordinal 1; "_puts"; pointer; addend -8; segment 1 offset 8; bind;
    // weak "_opt" with special ordinal -2 (0x3e); bind at +8 (imm scaled 0).
    u8[20] ops = {0x11, 0x40, '_', 'p', 'u', 't', 's', 0, 0x51, 0x60, 0x78, 0x71, 0x08, 0x90,
                  0x41, '_', 'o', 'p', 't', 0};
    usize end = put(b, DATA, &ops);
    u8[3] tail = {0x3e, 0xb0, 0x00};
    end = put(b, end, &tail);
    Seen s = seen();
    fixups.Visitor v = fixups.Visitor{u64(addr(&mut s)), record};
    auto r = fixups.binds(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, false, &v);
    check.that(r.is_ok() && s.n == 2, "bind: two binds");
    fixups.Fixup f0 = s.items[0];
    check.that(f0.kind == fixups.Kind.Bind && f0.vmaddr == 0x2008 && f0.ordinal == 1 && f0.addend == -8 && !f0.weak && !f0.lazy, "bind: first fields");
    check.str_eq(name_at(b, f0.name), "_puts", "bind: first name");
    fixups.Fixup f1 = s.items[1];
    check.that(f1.vmaddr == 0x2010 && f1.ordinal == -2 && f1.weak, "bind: special ordinal -2, weak, next pointer");
    check.str_eq(name_at(b, f1.name), "_opt", "bind: second name");

    // Special ordinals 0 (self), -1 (main executable), -3 (weak lookup).
    u8[13] special = {0x40, '_', 'x', 0, 0x71, 0x00, 0x30, 0x90, 0x3f, 0x90, 0x3d, 0x90, 0x00};
    end = put(b, DATA, &special);
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.binds(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, false, &v);
    check.that(r.is_ok() && s.n == 3 && s.items[0].ordinal == 0 && s.items[1].ordinal == -1 && s.items[2].ordinal == -3, "bind: special ordinals");

    // The lazy stream: entries separated by DONE, all reported, marked lazy.
    u8[16] lazy = {0x71, 0x00, 0x11, 0x40, '_', 'a', 0, 0x90, 0x00, 0x71, 0x08, 0x12, 0x40, '_', 'b', 0};
    end = put(b, DATA, &lazy);
    u8[2] lazy_tail = {0x90, 0x00};
    end = put(b, end, &lazy_tail);
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.binds(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, true, &v);
    check.that(r.is_ok() && s.n == 2 && s.items[0].lazy && s.items[1].ordinal == 2 && s.items[1].vmaddr == 0x2008, "bind: lazy stream with DONE separators");
    // In the bind stream, DONE ends the stream.
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.binds(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, false, &v);
    check.that(r.is_ok() && s.n == 1, "bind: DONE ends the non-lazy stream");

    // ADD_ADDR_ULEB with a step backwards: the ULEB is -0x20 as 64 bits
    // and the address wraps, as in dyld (ld64.lld emits these).
    u8[20] back = {0x40, '_', 'b', 0, 0x71, 0x18, 0x90, 0x80, 0xe0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01, 0x90, 0x00};
    end = put(b, DATA, &back);
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.binds(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, false, &v);
    check.that(r.is_ok() && s.n == 2 && s.items[0].vmaddr == 0x2018 && s.items[1].vmaddr == 0x2000, "bind: a step backwards wraps");
    // A step back past the segment's start is reported, not wrapped into it.
    back[8] = 0xd0;   // -0x30
    end = put(b, DATA, &back);
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.binds(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, false, &v);
    check.that(fails(err_of(r), error.Kind.Invalid, "lies outside segment 1"), "bind: a step back before the segment is refused");

    // ULEB times with skip.
    u8[9] times = {0x40, '_', 'y', 0, 0x71, 0x00, 0xc0, 0x03, 0x00};
    end = put(b, DATA, &times);
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.binds(b, &im, &segs, parse.Range{u32(DATA), u32(end - DATA)}, false, &v);
    check.that(r.is_ok() && s.n == 3 && s.items[2].vmaddr == 0x2010, "bind: times with skip");

    // Malformed streams.
    u8[3] noname = {0x71, 0x00, 0x90};
    end = put(b, DATA, &noname);
    check.that(fails(err_of(fixups.binds(b, &im, &segs, parse.Range{u32(DATA), 3}, false, &v)), error.Kind.Invalid, "before any symbol name"), "bind: bind before a name");
    u8[1] threaded = {0xd0};
    end = put(b, DATA, &threaded);
    check.that(fails(err_of(fixups.binds(b, &im, &segs, parse.Range{u32(DATA), 1}, false, &v)), error.Kind.Unsupported, "threaded"), "bind: threaded (arm64e)");
    u8[1] unknown = {0xe0};
    end = put(b, DATA, &unknown);
    check.that(fails(err_of(fixups.binds(b, &im, &segs, parse.Range{u32(DATA), 1}, false, &v)), error.Kind.Invalid, "unknown opcode 0xe0"), "bind: unknown opcode");
    u8[3] cutname = {0x40, '_', 'z'};
    end = put(b, DATA, &cutname);
    check.that(fails(err_of(fixups.binds(b, &im, &segs, parse.Range{u32(DATA), 3}, false, &v)), error.Kind.Invalid, "truncated"), "bind: unterminated name");
    u8[2] cutsleb = {0x60, 0x80};
    end = put(b, DATA, &cutsleb);
    check.that(fails(err_of(fixups.binds(b, &im, &segs, parse.Range{u32(DATA), 2}, false, &v)), error.Kind.Invalid, "truncated"), "bind: truncated sleb");
    u8[1] badtype = {0x53};
    end = put(b, DATA, &badtype);
    check.that(fails(err_of(fixups.binds(b, &im, &segs, parse.Range{u32(DATA), 1}, false, &v)), error.Kind.Unsupported, "bind type 3"), "bind: non-pointer type");
    u8[7] outside = {0x40, '_', 'q', 0, 0x71, 0x40, 0x90};
    end = put(b, DATA, &outside);
    check.that(fails(err_of(fixups.binds(b, &im, &segs, parse.Range{u32(DATA), 7}, false, &v)), error.Kind.Invalid, "lies outside segment 1"), "bind: location past the segment");
}

// ---- chained fixups ------------------------------------------------------------------

// A dyld_chained_fixups blob at DATA: one import ("_puts", ordinal 1,
// weak when asked), format fmt, segment 1 with a chain starting at 0x10.
usize chained_blob(slice<u8> b, u16 fmt, u32 imports_count) {
    usize h = DATA;
    put32(b, h + 0, 0);         // version
    put32(b, h + 4, 32);        // starts offset
    put32(b, h + 8, 72);        // imports offset
    put32(b, h + 12, 76);       // symbols offset
    put32(b, h + 16, imports_count);
    put32(b, h + 20, 1);        // DYLD_CHAINED_IMPORT
    put32(b, h + 24, 0);        // uncompressed names
    put32(b, h + 32, 2);        // two segments
    put32(b, h + 36, 0);        // segment 0: no fixups
    put32(b, h + 40, 12);       // segment 1: info at starts + 12
    usize si = h + 44;
    put32(b, si + 0, 24);
    put16(b, si + 4, 0x1000);   // page size
    put16(b, si + 6, fmt);
    put64(b, si + 8, 0x1000);
    put32(b, si + 16, 0);
    put16(b, si + 20, 1);       // one page
    put16(b, si + 22, 0x10);    // the chain starts at 0x10
    put32(b, h + 72, 1 | (u32(1) << 9));   // ordinal 1, not weak, name at symbols + 1
    u8[7] names = {0, '_', 'p', 'u', 't', 's', 0};
    usize end = put(b, h + 76, &names);
    return end - h;
}

void test_chains() {
    u8[1024] z = {};
    slice<u8> b = &mut z;
    parse.Image im = synthetic();
    fixups.Segs segs = two_segments();
    usize size = chained_blob(b, format.DYLD_CHAINED_PTR_64_OFFSET, 1);
    // 0x110: rebase to offset 0x1234 with high8 0x7f, next 2 (8 bytes);
    // 0x118: bind import 0, addend 5, last.
    put64(b, 0x110, 0x1234 | (u64(0x7f) << 36) | (u64(2) << 51));
    put64(b, 0x118, (u64(1) << 63) | (u64(5) << 24));
    Seen s = seen();
    fixups.Visitor v = fixups.Visitor{u64(addr(&mut s)), record};
    parse.Range rg = parse.Range{u32(DATA), u32(size)};
    auto r = fixups.chains(b, &im, &segs, rg, 0x1000, &v);
    check.that(r.is_ok() && s.n == 2, "chains: two fixups");
    check.that(s.items[0].kind == fixups.Kind.Rebase && s.items[0].vmaddr == 0x2010 && s.items[0].target == 0x1000 + 0x1234 && s.items[0].high8 == 0x7f,
               "chains: format 6 rebase is base + offset, high8 kept");
    check.that(s.items[1].kind == fixups.Kind.Bind && s.items[1].vmaddr == 0x2018 && s.items[1].ordinal == 1 && s.items[1].addend == 5 && !s.items[1].weak,
               "chains: bind fields");
    check.str_eq(name_at(b, s.items[1].name), "_puts", "chains: bind name");

    // Format 2: the rebase target is the address itself.
    size = chained_blob(b, format.DYLD_CHAINED_PTR_64, 1);
    s = seen();
    v = fixups.Visitor{u64(addr(&mut s)), record};
    r = fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v);
    check.that(r.is_ok() && s.n == 2 && s.items[0].target == 0x1234, "chains: format 2 rebase target");

    // Malformed or unsupported.
    size = chained_blob(b, 1, 1);
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Unsupported, "chained pointer format 1"), "chains: arm64e format");
    size = chained_blob(b, format.DYLD_CHAINED_PTR_64_OFFSET, 1);
    put64(b, 0x118, (u64(1) << 63) | 3);   // import 3 of 1
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Invalid, "import 3 of 1"), "chains: import index out of range");
    put64(b, 0x118, u64(0xfff) << 51);     // next far past the segment
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Invalid, "lies outside segment 1"), "chains: chain leaves the segment");
    put16(b, DATA + 44 + 22, 0x3c);
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Invalid, "lies outside segment 1"), "chains: start past the file bytes");
    size = chained_blob(b, format.DYLD_CHAINED_PTR_64_OFFSET, 1);
    put32(b, DATA + 4, 4000);
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Invalid, "starts offset"), "chains: starts offset outside");
    size = chained_blob(b, format.DYLD_CHAINED_PTR_64_OFFSET, 1);
    put32(b, DATA + 32, 9);
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Invalid, "segment"), "chains: more segments than the image");
    size = chained_blob(b, format.DYLD_CHAINED_PTR_64_OFFSET, 100);
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Invalid, "do not fit"), "chains: import table too large");
    size = chained_blob(b, format.DYLD_CHAINED_PTR_64_OFFSET, 1);
    put16(b, DATA + 44 + 22, 0x8000);
    check.that(fails(err_of(fixups.chains(b, &im, &segs, parse.Range{u32(DATA), u32(size)}, 0x1000, &v)), error.Kind.Unsupported, "multiple starts"), "chains: multiple starts per page");
}

// ---- exports trie --------------------------------------------------------------------

void test_exports() {
    u8[64] z = {};
    slice<u8> b = &mut z;
    // root (0): no terminal, two children: "_f" -> 10, "_r" -> 14.
    // 10: terminal (flags 0, address 0x10), no children.
    // 14: terminal re-export (flags 8, ordinal 1, same name), no children.
    u8[22] trie = {0x00, 0x02, '_', 'f', 0, 10, '_', 'r', 0, 14,
                   0x02, 0x00, 0x10, 0x00,
                   0x03, 0x08, 0x01, 0x00, 0x00};
    usize n = put(b, 0, &trie);
    exports.Trie tr = exports.Trie{0, 19};
    auto f = exports.lookup(b, tr, "_f");
    bool found = false;
    if (f is ok(o)) {
        if (o is some(e)) found = e.address == 0x10 && e.kind() == format.EXPORT_SYMBOL_FLAGS_KIND_REGULAR && !e.is_reexport();
    }
    check.that(found, "exports: _f at 0x10");
    auto re = exports.lookup(b, tr, "_r");
    bool reexp = false;
    if (re is ok(o)) {
        if (o is some(e)) reexp = e.is_reexport() && e.ordinal == 1 && e.import_name == 0;
    }
    check.that(reexp, "exports: _r is a re-export from library 1");
    auto g = exports.lookup(b, tr, "_g");
    check.that(g.is_ok() && g.unwrap().is_none(), "exports: _g is absent");
    auto part = exports.lookup(b, tr, "_");
    check.that(part.is_ok() && part.unwrap().is_none(), "exports: a prefix is not an export");
    auto longer = exports.lookup(b, tr, "_fx");
    check.that(longer.is_ok() && longer.unwrap().is_none(), "exports: a longer name is not an export");
    auto cnt = exports.count(b, tr);
    check.that(cnt.is_ok() && cnt.unwrap() == 2, "exports: two terminal nodes");
    check.that(exports.lookup(b, exports.Trie{0, 0}, "_f").is_ok(), "exports: empty trie");

    // Malformed tries.
    b[5] = 40;   // child offset past the trie
    check.that(fails(err_of(exports.lookup(b, tr, "_f")), error.Kind.Invalid, "malformed node"), "exports: child outside the trie");
    check.that(fails(err_of(exports.count(b, tr)), error.Kind.Invalid, "malformed node"), "exports: count rejects it too");
    b[5] = 10;
    b[10] = 0x30;   // terminal size larger than the trie
    check.that(fails(err_of(exports.lookup(b, tr, "_f")), error.Kind.Invalid, "malformed node"), "exports: terminal too large");
    b[10] = 0x02;
    // A loop: node 10 gets a child pointing back to the root's child 10.
    u8[22] loop = {0x00, 0x01, '_', 0, 5, 0x00, 0x01, 'a', 0, 5};
    for (usize i = 0; i < 64; i++) b[i] = 0;
    n = put(b, 0, &loop);
    exports.Trie lt = exports.Trie{0, 10};
    check.that(fails(err_of(exports.count(b, lt)), error.Kind.Invalid, "loops"), "exports: count detects a loop");
    check.that(fails(err_of(exports.lookup(b, lt, "_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")),
                     error.Kind.Invalid, "deeper than"), "exports: lookup stops a loop");
    check.that(fails(err_of(exports.lookup(b, exports.Trie{60, 10}, "_f")), error.Kind.Invalid, "outside the file"), "exports: trie outside the file");
    check.that(n > 0, "exports: fixture written");
}

// ---- the libSystem subset ------------------------------------------------------------

void test_libsystem() {
    check.that(libsystem.is_libsystem("/usr/lib/libSystem.B.dylib"), "libsystem: install name");
    check.that(!libsystem.is_libsystem("/usr/lib/libc++.1.dylib"), "libsystem: another library");
    check.that(libsystem.resolve("_strlen").is_some(), "libsystem: _strlen resolves");
    check.that(libsystem.resolve("_printf").is_some(), "libsystem: _printf resolves");
    check.that(libsystem.resolve("___error").is_some(), "libsystem: ___error resolves (__errno_location)");
    check.that(libsystem.resolve("___stdoutp").is_some(), "libsystem: ___stdoutp resolves (stdout)");
    check.that(libsystem.resolve("_atexit").is_some(), "libsystem: _atexit resolves (shim)");
    check.that(libsystem.resolve("strlen").is_none(), "libsystem: names need the Darwin underscore");
    check.that(libsystem.resolve("_frobnicate").is_none(), "libsystem: unknown names do not resolve");
    check.that(libsystem.resolve("_dlopen").is_none(), "libsystem: functions outside the subset do not resolve");
    check.that(libsystem.resolve("").is_none(), "libsystem: empty name");
    // The canary has a NUL low byte and is the same each time.
    u64 g1 = libsystem.resolve("___stack_chk_guard").unwrap();
    u64 g2 = libsystem.resolve("___stack_chk_guard").unwrap();
    u64 canary = 0;
    unsafe { canary = *ptr_from_addr::<u64>(usize(g1)); }
    check.that(g1 == g2 && (canary & 0xff) == 0 && canary != 0, "libsystem: ___stack_chk_guard");
    check.that(libsystem.count() > 60, "libsystem: subset size");
}

// ---- loader helpers ------------------------------------------------------------------

void test_paths() {
    check.str_eq(image.dirname("/a/b/prog"), "/a/b", "dirname: absolute");
    check.str_eq(image.dirname("prog"), ".", "dirname: bare name");
    check.str_eq(image.dirname("./prog"), ".", "dirname: dot");
    check.str_eq(image.dirname("/prog"), "/", "dirname: root");
    check.str_eq(image.dirname("lib/x/y.dylib"), "lib/x", "dirname: relative");
}

void test_order() {
    image.Process p = image.empty();
    p.count = 4;
    // 0 -> 1, libSystem, 2;  1 -> 3;  2 -> 3, 1;  3 -> 2 (a cycle 2 <-> 3).
    p.images[0].ndeps = 3;
    p.images[0].deps[0] = 1;
    p.images[0].deps[1] = image.DEP_LIBSYSTEM;
    p.images[0].deps[2] = 2;
    p.images[1].ndeps = 1;
    p.images[1].deps[0] = 3;
    p.images[2].ndeps = 2;
    p.images[2].deps[0] = 3;
    p.images[2].deps[1] = 1;
    p.images[3].ndeps = 2;
    p.images[3].deps[0] = 2;
    p.images[3].deps[1] = image.DEP_MISSING;
    u32[16] order = {};
    u32 n = image.init_order(&p, &mut order);
    check.that(n == 4, "init order: every image once");
    check.that(order[3] == 0, "init order: the executable last");
    // 3 before 1 (1 depends on 3), 1 before 2's end (2 depends on 1).
    usize pos1 = 0;
    usize pos3 = 0;
    for (usize i = 0; i < 4; i++) {
        if (order[i] == 1) pos1 = i;
        if (order[i] == 3) pos3 = i;
    }
    check.that(pos3 < pos1, "init order: dependencies first");

    // Symbol resolution by ordinal, without any loaded file.
    auto r = image.resolve(&p, 3, 2, "_x");
    check.that(r.is_ok() && r.unwrap().is_none(), "resolve: a missing weak library gives nothing");
    r = image.resolve(&p, 0, 2, "_strlen");
    check.that(r.is_ok() && r.unwrap().is_some(), "resolve: ordinal of libSystem");
    check.that(fails(err_of(image.resolve(&p, 0, 4, "_x")), error.Kind.Invalid, "library ordinal 4"), "resolve: ordinal past the dependencies");
    check.that(fails(err_of(image.resolve(&p, 0, -4, "_x")), error.Kind.Invalid, "special library ordinal -4"), "resolve: unknown special ordinal");
    r = image.resolve(&p, 0, -2, "_strlen");
    check.that(r.is_ok() && r.unwrap().is_some(), "resolve: flat lookup reaches libSystem");
}

i32 main() {
    test_rebases();
    test_binds();
    test_chains();
    test_exports();
    test_libsystem();
    test_paths();
    test_order();
    return check.finish("test_loader");
}
