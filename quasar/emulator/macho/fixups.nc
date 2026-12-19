// emulator.macho.fixups: the pointer fixups an image needs before it runs,
// decoded from either encoding the public mach-o headers describe:
//
// - LC_DYLD_INFO(_ONLY) rebase and bind opcode streams (the bind, and lazy
//   bind, streams; lazy binds are reported like the others, so the loader
//   binds them all eagerly);
// - LC_DYLD_CHAINED_FIXUPS pointer chains, formats DYLD_CHAINED_PTR_64 and
//   DYLD_CHAINED_PTR_64_OFFSET (the x86_64 formats).
//
// Each fixup is reported to a visitor with its unslid location; the
// decoder writes nothing. Every location must lie inside the file-backed
// part of a segment, and every count, offset and ordinal is checked.
@mode(controlled) module emulator.macho.fixups;
import emulator.core.error;
import emulator.macho.bytes;
import emulator.macho.format;
import emulator.macho.parse;

public constexpr u32 MAX_SEGMENTS = 32;

public struct Seg {
    public u64 vmaddr;
    public u64 vmsize;
    public u64 fileoff;   // offset in the file (the slice's offset included)
    public u64 filesize;
    public u32 maxprot;
    public u32 initprot;
    public u64 name;      // file offset of segname[16]
}

// An image's segments in load-command order (the order opcode streams and
// chained fixups number them).
public struct Segs {
    public Seg[32] items;
    public u32 count;
}

public result<Segs, error.Error> segments(slice<const u8> f, const parse.Image& im) {
    Segs s = Segs{.count = 0};
    u64 off = im->cmds;
    for (u32 i = 0; i < im->ncmds; i++) {
        parse.Command c = parse.command(f, im, off, i);
        off = off + u64(c.size);
        if (c.cmd != format.LC_SEGMENT_64) continue;
        parse.Segment g = try parse.segment(f, im, &c);
        if (s.count == MAX_SEGMENTS) return err(error.make(error.Kind.Unsupported, "more than {} segments", MAX_SEGMENTS));
        if (g.filesize > 0 && !parse.in_image(im, g.fileoff, g.filesize)) {
            return err(error.invalid("segment {}: file range 0x{:x}+0x{:x} lies outside the image", s.count, g.fileoff, g.filesize));
        }
        if (g.filesize > g.vmsize) return err(error.invalid("segment {}: filesize 0x{:x} exceeds vmsize 0x{:x}", s.count, g.filesize, g.vmsize));
        if (g.vmaddr > ~u64(0) - g.vmsize) return err(error.invalid("segment {}: address range wraps around", s.count));
        s.items[s.count] = Seg{g.vmaddr, g.vmsize, im->base + g.fileoff, g.filesize, g.maxprot, g.initprot, g.name};
        s.count++;
    }
    return ok(s);
}

public enum Kind { Rebase, Bind }

public struct Fixup {
    public Kind kind;
    public u64 vmaddr;    // the pointer's location (unslid)
    public u32 segment;
    public u64 target;    // Rebase: the unslid address it must point to
    public u8 high8;      // Rebase (chained): top byte to keep in the pointer
    public i64 ordinal;   // Bind: library ordinal (0 self, -1 main, -2 flat, -3 weak)
    public u64 name;      // Bind: file offset of the symbol's NUL-terminated name
    public bool weak;     // Bind: a weak import (may stay unresolved)
    public i64 addend;    // Bind
    public bool lazy;     // Bind: came from the lazy bind stream
}

public struct Visitor {
    public u64 ctx;
    public result<void, error.Error> fn(u64, const Fixup&) visit;
}

Fixup blank() {
    return Fixup{Kind.Rebase, 0, 0, 0, 0, 0, 0, false, 0, false};
}

// The location seg + offset, checked to hold an 8-byte pointer inside the
// segment's file-backed bytes.
// dyld's address arithmetic: 64 bits, wrapping. A ULEB added to the
// address can encode a step backwards (ld64.lld emits such steps in
// lazy bind streams); location() then checks the result.
@overflow(wrap) u64 advance(u64 offset, u64 by) { return offset + by; }

result<u64, error.Error> location(const Segs& s, u32 seg, u64 offset, str what) {
    if (seg >= s->count) return err(error.invalid("{}: segment index {} (the image has {})", what, seg, s->count));
    const Seg& g = &s->items[seg];
    if (offset > g->filesize || g->filesize - offset < 8) {
        return err(error.invalid("{}: offset 0x{:x} lies outside segment {}'s 0x{:x} file bytes", what, offset, seg, g->filesize));
    }
    return ok(g->vmaddr + offset);
}

error.Error truncated(str what) { return error.invalid("{}: the opcode stream is truncated", what); }

// ---- LC_DYLD_INFO rebase opcodes -----------------------------------------------------

public result<u32, error.Error> rebases(slice<const u8> f, const parse.Image& im, const Segs& s, parse.Range r, const Visitor& v) {
    if (r.size == 0) return ok(0);
    if (!parse.in_image(im, u64(r.off), u64(r.size))) return err(error.invalid("rebase info lies outside the image"));
    bytes.Cursor c = bytes.Cursor.over(im->base + u64(r.off), u64(r.size));
    u32 seg = ~u32(0);
    u64 offset = 0;
    u32 n = 0;
    while (true) {
        u8 b = 0;
        if (c.byte(f) is some(x)) { b = x; } else { break; }
        u8 op = b & 0xf0;
        u8 imm = b & 0x0f;
        u64 times = 1;
        u64 skip = 0;
        if (op == format.REBASE_OPCODE_DONE) break;
        if (op == format.REBASE_OPCODE_SET_TYPE_IMM) {
            if (imm != format.REBASE_TYPE_POINTER) return err(error.make(error.Kind.Unsupported, "rebase type {} (only pointers)", imm));
            continue;
        }
        if (op == format.REBASE_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB) {
            seg = u32(imm);
            if (c.uleb(f) is some(x)) { offset = x; } else { return err(truncated("rebase")); }
            continue;
        }
        if (op == format.REBASE_OPCODE_ADD_ADDR_ULEB) {
            if (c.uleb(f) is some(x)) { offset = advance(offset, x); } else { return err(truncated("rebase")); }
            continue;
        }
        if (op == format.REBASE_OPCODE_ADD_ADDR_IMM_SCALED) { offset = advance(offset, u64(imm) * 8); continue; }
        if (op == format.REBASE_OPCODE_DO_REBASE_IMM_TIMES) {
            times = u64(imm);
        } else if (op == format.REBASE_OPCODE_DO_REBASE_ULEB_TIMES) {
            if (c.uleb(f) is some(x)) { times = x; } else { return err(truncated("rebase")); }
        } else if (op == format.REBASE_OPCODE_DO_REBASE_ADD_ADDR_ULEB) {
            if (c.uleb(f) is some(x)) { skip = x; } else { return err(truncated("rebase")); }
        } else if (op == format.REBASE_OPCODE_DO_REBASE_ULEB_TIMES_SKIPPING_ULEB) {
            if (c.uleb(f) is some(x)) { times = x; } else { return err(truncated("rebase")); }
            if (c.uleb(f) is some(x)) { skip = x; } else { return err(truncated("rebase")); }
        } else {
            return err(error.invalid("rebase: unknown opcode 0x{:x}", b));
        }
        if (times > u64(r.size) * 256) return err(error.invalid("rebase: repeat count {} is implausible", times));
        for (u64 k = 0; k < times; k++) {
            u64 at = try location(s, seg, offset, "rebase");
            Fixup x = blank();
            x.kind = Kind.Rebase;
            x.vmaddr = at;
            x.segment = seg;
            x.target = bytes.u64_at(f, usize(s->items[seg].fileoff + offset), false);
            try v->visit(v->ctx, &x);
            n++;
            offset = advance(advance(offset, 8), skip);
        }
    }
    return ok(n);
}

// ---- LC_DYLD_INFO bind opcodes (bind and lazy bind streams) ---------------------------

public result<u32, error.Error> binds(slice<const u8> f, const parse.Image& im, const Segs& s, parse.Range r, bool lazy, const Visitor& v) {
    if (r.size == 0) return ok(0);
    if (!parse.in_image(im, u64(r.off), u64(r.size))) return err(error.invalid("bind info lies outside the image"));
    bytes.Cursor c = bytes.Cursor.over(im->base + u64(r.off), u64(r.size));
    u32 seg = ~u32(0);
    u64 offset = 0;
    i64 ordinal = 0;
    u64 name = 0;
    bool have_name = false;
    bool weak = false;
    i64 addend = 0;
    u32 n = 0;
    while (true) {
        u8 b = 0;
        if (c.byte(f) is some(x)) { b = x; } else { break; }
        u8 op = b & 0xf0;
        u8 imm = b & 0x0f;
        u64 times = 1;
        u64 skip = 0;
        if (op == format.BIND_OPCODE_DONE) {
            // The lazy stream separates its entries with DONE.
            if (lazy) continue;
            break;
        }
        if (op == format.BIND_OPCODE_SET_DYLIB_ORDINAL_IMM) { ordinal = i64(imm); continue; }
        if (op == format.BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB) {
            if (c.uleb(f) is some(x)) { ordinal = i64(x & 0xffff); } else { return err(truncated("bind")); }
            continue;
        }
        if (op == format.BIND_OPCODE_SET_DYLIB_SPECIAL_IMM) {
            ordinal = imm == 0 ? 0 : i64(imm) - 16;   // sign-extended: 0xf -1, 0xe -2, 0xd -3
            continue;
        }
        if (op == format.BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM) {
            weak = (imm & format.BIND_SYMBOL_FLAGS_WEAK_IMPORT) != 0;
            name = c.pos;
            if (c.string(f).is_none()) return err(truncated("bind"));
            have_name = true;
            continue;
        }
        if (op == format.BIND_OPCODE_SET_TYPE_IMM) {
            if (imm != format.BIND_TYPE_POINTER) return err(error.make(error.Kind.Unsupported, "bind type {} (only pointers)", imm));
            continue;
        }
        if (op == format.BIND_OPCODE_SET_ADDEND_SLEB) {
            if (c.sleb(f) is some(x)) { addend = x; } else { return err(truncated("bind")); }
            continue;
        }
        if (op == format.BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB) {
            seg = u32(imm);
            if (c.uleb(f) is some(x)) { offset = x; } else { return err(truncated("bind")); }
            continue;
        }
        if (op == format.BIND_OPCODE_ADD_ADDR_ULEB) {
            if (c.uleb(f) is some(x)) { offset = advance(offset, x); } else { return err(truncated("bind")); }
            continue;
        }
        if (op == format.BIND_OPCODE_DO_BIND) {
            // one bind
        } else if (op == format.BIND_OPCODE_DO_BIND_ADD_ADDR_ULEB) {
            if (c.uleb(f) is some(x)) { skip = x; } else { return err(truncated("bind")); }
        } else if (op == format.BIND_OPCODE_DO_BIND_ADD_ADDR_IMM_SCALED) {
            skip = u64(imm) * 8;
        } else if (op == format.BIND_OPCODE_DO_BIND_ULEB_TIMES_SKIPPING_ULEB) {
            if (c.uleb(f) is some(x)) { times = x; } else { return err(truncated("bind")); }
            if (c.uleb(f) is some(x)) { skip = x; } else { return err(truncated("bind")); }
        } else if (op == format.BIND_OPCODE_THREADED) {
            return err(error.make(error.Kind.Unsupported, "threaded binds (arm64e)"));
        } else {
            return err(error.invalid("bind: unknown opcode 0x{:x}", b));
        }
        if (!have_name) return err(error.invalid("bind: a bind before any symbol name"));
        if (times > u64(r.size) * 256) return err(error.invalid("bind: repeat count {} is implausible", times));
        for (u64 k = 0; k < times; k++) {
            u64 at = try location(s, seg, offset, "bind");
            Fixup x = blank();
            x.kind = Kind.Bind;
            x.vmaddr = at;
            x.segment = seg;
            x.ordinal = ordinal;
            x.name = name;
            x.weak = weak;
            x.addend = addend;
            x.lazy = lazy;
            try v->visit(v->ctx, &x);
            n++;
            offset = advance(advance(offset, 8), skip);
        }
    }
    return ok(n);
}

// ---- LC_DYLD_CHAINED_FIXUPS ------------------------------------------------------------

// base: the unslid address of the image's Mach header (DYLD_CHAINED_PTR_64_OFFSET
// targets are offsets from it).
public result<u32, error.Error> chains(slice<const u8> f, const parse.Image& im, const Segs& s, parse.Range r, u64 base, const Visitor& v) {
    parse.Chained h = try parse.chained(f, im, r);
    u64 data = h.data;
    u64 starts_off = u64(bytes.u32_at(f, usize(data) + 4, false));
    if (starts_off > u64(r.size) || u64(r.size) - starts_off < 4) return err(error.invalid("chained fixups: starts offset {} lies outside the data", starts_off));
    u64 starts = data + starts_off;
    u32 nseg = bytes.u32_at(f, usize(starts), false);
    if (u64(nseg) * 4 > u64(r.size) - starts_off - 4) return err(error.invalid("chained fixups: {} segment entries do not fit", nseg));
    if (nseg > s->count) return err(error.invalid("chained fixups: {} segments, the image has {}", nseg, s->count));
    u32 n = 0;
    for (u32 si = 0; si < nseg; si++) {
        u64 info = u64(bytes.u32_at(f, usize(starts) + 4 + usize(si) * 4, false));
        if (info == 0) continue;
        u64 seg_at = starts + info;
        if (starts_off + info > u64(r.size) || u64(r.size) - (starts_off + info) < 22) {
            return err(error.invalid("chained fixups: segment {} start information lies outside the data", si));
        }
        u64 page_size = u64(bytes.u16_at(f, usize(seg_at) + 4, false));
        u16 fmt_id = bytes.u16_at(f, usize(seg_at) + 6, false);
        u16 pages = bytes.u16_at(f, usize(seg_at) + 20, false);
        if (fmt_id != format.DYLD_CHAINED_PTR_64 && fmt_id != format.DYLD_CHAINED_PTR_64_OFFSET) {
            return err(error.make(error.Kind.Unsupported, "chained pointer format {} (only 2 and 6, the x86_64 formats)", fmt_id));
        }
        if (page_size == 0) return err(error.invalid("chained fixups: segment {} has page size 0", si));
        if (starts_off + info + 22 + u64(pages) * 2 > u64(r.size)) return err(error.invalid("chained fixups: segment {} page table lies outside the data", si));
        for (u64 p = 0; p < u64(pages); p++) {
            u16 first = bytes.u16_at(f, usize(seg_at) + 22 + usize(p) * 2, false);
            if (first == format.DYLD_CHAINED_PTR_START_NONE) continue;
            if ((first & 0x8000) != 0) return err(error.make(error.Kind.Unsupported, "chained fixups: multiple starts per page (32-bit formats)"));
            u64 offset = p * page_size + u64(first);
            u32 links = 0;
            while (true) {
                u64 at = try location(s, si, offset, "chained fixup");
                u64 raw = bytes.u64_at(f, usize(s->items[si].fileoff + offset), false);
                Fixup x = blank();
                x.vmaddr = at;
                x.segment = si;
                if ((raw >> 63) != 0) {
                    u32 idx = u32(raw & 0xffffff);
                    if (idx >= h.imports_count) return err(error.invalid("chained fixup at 0x{:x}: import {} of {}", at, idx, h.imports_count));
                    parse.Import m = parse.chained_import(f, &h, idx);
                    u64 name_off = u64(h.symbols_offset) + u64(m.name_offset);
                    if (name_off >= u64(r.size)) return err(error.invalid("chained import {}: name offset outside the data", idx));
                    x.kind = Kind.Bind;
                    x.ordinal = i64(m.lib_ordinal);
                    x.name = data + name_off;
                    x.weak = m.weak;
                    x.addend = m.addend + i64((raw >> 24) & 0xff);
                } else {
                    x.kind = Kind.Rebase;
                    u64 target = raw & 0xfffffffff;
                    x.target = fmt_id == format.DYLD_CHAINED_PTR_64_OFFSET ? base + target : target;
                    x.high8 = u8((raw >> 36) & 0xff);
                }
                try v->visit(v->ctx, &x);
                n++;
                u64 next = (raw >> 51) & 0xfff;
                if (next == 0) break;
                offset = offset + next * 4;
                links++;
                if (u64(links) > page_size) return err(error.invalid("chained fixups: a chain in segment {} does not end", si));
            }
        }
    }
    return ok(n);
}

// ---- every fixup of an image ---------------------------------------------------------

// The unslid address of the image's Mach header: the lowest address of a
// segment that is not __PAGEZERO (DYLD_CHAINED_PTR_64_OFFSET targets are
// offsets from it).
public u64 header_address(const Segs& s) {
    u64 low = ~u64(0);
    for (u32 i = 0; i < s->count; i++) {
        const Seg& g = &s->items[i];
        if (g->vmsize == 0 || (g->vmaddr == 0 && g->filesize == 0 && g->initprot == 0 && g->maxprot == 0)) continue;
        if (g->vmaddr < low) low = g->vmaddr;
    }
    return low == ~u64(0) ? 0 : low;
}

// Visits every fixup of the image, from LC_DYLD_CHAINED_FIXUPS if it has
// one, else from LC_DYLD_INFO(_ONLY)'s rebase, bind, weak bind and lazy
// bind streams; an image with neither has no fixups. Returns the count.
public result<u32, error.Error> each(slice<const u8> f, const parse.Image& im, const Segs& s, const Visitor& v) {
    u64 off = im->cmds;
    optional<parse.Range> chained = none;
    optional<parse.DyldInfo> info = none;
    for (u32 i = 0; i < im->ncmds; i++) {
        parse.Command c = parse.command(f, im, off, i);
        off = off + u64(c.size);
        if (c.cmd == format.LC_DYLD_CHAINED_FIXUPS) chained = some(try parse.linkedit(f, im, &c));
        if (c.cmd == format.LC_DYLD_INFO || c.cmd == format.LC_DYLD_INFO_ONLY) info = some(try parse.dyld_info(f, im, &c));
    }
    if (chained is some(r)) return chains(f, im, s, r, header_address(s), v);
    if (info is some(d)) {
        u32 n = try rebases(f, im, s, d.rebase, v);
        n = n + try binds(f, im, s, d.bind, false, v);
        n = n + try binds(f, im, s, d.weak_bind, false, v);
        n = n + try binds(f, im, s, d.lazy_bind, true, v);
        return ok(n);
    }
    return ok(0);
}
