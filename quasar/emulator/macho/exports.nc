// emulator.macho.exports: dyld's exports trie (LC_DYLD_EXPORTS_TRIE, or the
// export part of LC_DYLD_INFO), as the public mach-o/loader.h describes it.
//
// A node is: a ULEB128 terminal size; when non-zero, the export's flags
// and either its address (an offset from the image's Mach header), a
// re-export (library ordinal and imported name) or a stub and resolver
// pair; then a child count byte and, per child, a NUL-terminated edge
// label and the ULEB128 offset of the child node from the trie's start.
//
// Every read is bounds-checked against the trie. A trie whose walk loops
// or is deeper than MAX_DEPTH is reported as malformed.
@mode(controlled) module emulator.macho.exports;
import emulator.core.error;
import emulator.macho.bytes;
import emulator.macho.format;

public constexpr u32 MAX_DEPTH = 128;

public struct Export {
    public u64 flags;
    public u64 address;      // offset from the Mach header (or absolute value)
    public u64 ordinal;      // re-export: library ordinal
    public u64 import_name;  // re-export: file offset of the imported name (0: same name)
    public u64 resolver;     // stub-and-resolver: resolver offset
}

impl Export {
    public bool is_reexport(const Self& self) { return (self->flags & format.EXPORT_SYMBOL_FLAGS_REEXPORT) != 0; }
    public bool has_resolver(const Self& self) { return (self->flags & format.EXPORT_SYMBOL_FLAGS_STUB_AND_RESOLVER) != 0; }
    public u64 kind(const Self& self) { return self->flags & format.EXPORT_SYMBOL_FLAGS_KIND_MASK; }
}

error.Error bad(u64 at) { return error.invalid("exports trie: malformed node at offset {}", at); }

// The trie of size bytes at file offset off.
public struct Trie {
    public u64 off;
    public u64 size;
}

// The terminal information of the node whose terminal size was just read
// (cursor at the flags).
result<Export, error.Error> terminal(slice<const u8> f, bytes.Cursor& c, u64 node) {
    Export e = Export{0, 0, 0, 0, 0};
    if (c->uleb(f) is some(v)) { e.flags = v; } else { return err(bad(node)); }
    if ((e.flags & format.EXPORT_SYMBOL_FLAGS_REEXPORT) != 0) {
        if (c->uleb(f) is some(v)) { e.ordinal = v; } else { return err(bad(node)); }
        u64 at = c->pos;
        if (c->string(f) is some(s)) { e.import_name = s.len == 0 ? 0 : at; } else { return err(bad(node)); }
        return ok(e);
    }
    if (c->uleb(f) is some(v)) { e.address = v; } else { return err(bad(node)); }
    if ((e.flags & format.EXPORT_SYMBOL_FLAGS_STUB_AND_RESOLVER) != 0) {
        if (c->uleb(f) is some(v)) { e.resolver = v; } else { return err(bad(node)); }
    }
    return ok(e);
}

// The export named name (with its leading underscore), if the trie has it.
public result<optional<Export>, error.Error> lookup(slice<const u8> f, Trie t, str name) {
    if (t.size == 0) return ok(none);
    if (!bytes.fits(f, t.off, t.size)) return err(error.invalid("exports trie lies outside the file"));
    u64 node = 0;
    usize matched = 0;
    for (u32 depth = 0; depth < MAX_DEPTH; depth++) {
        bytes.Cursor c = bytes.Cursor.over(t.off + node, t.size - node);
        u64 tsize = 0;
        if (c.uleb(f) is some(v)) { tsize = v; } else { return err(bad(node)); }
        if (tsize > c.end - c.pos) return err(bad(node));
        if (matched == name.len) {
            if (tsize == 0) return ok(none);
            bytes.Cursor tc = bytes.Cursor{c.pos, c.pos + tsize};
            Export e = try terminal(f, &mut tc, node);
            return ok(some(e));
        }
        c.pos = c.pos + tsize;
        u8 children = 0;
        if (c.byte(f) is some(v)) { children = v; } else { return err(bad(node)); }
        bool next = false;
        for (u32 i = 0; i < u32(children); i++) {
            str edge = "";
            if (c.string(f) is some(s)) { edge = s; } else { return err(bad(node)); }
            u64 child = 0;
            if (c.uleb(f) is some(v)) { child = v; } else { return err(bad(node)); }
            if (edge.len == 0 || child == 0 || child >= t.size) return err(bad(node));
            str rest = name.sub(matched, name.len);
            if (edge.len <= rest.len && equal(rest.sub(0, edge.len), edge)) {
                // Children of one node have distinct first bytes: this is
                // the only edge that can match.
                node = child;
                matched = matched + edge.len;
                next = true;
                break;
            }
        }
        if (!next) return ok(none);
    }
    return err(error.invalid("exports trie is deeper than {} nodes", MAX_DEPTH));
}

bool equal(str a, str b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) { if (a[i] != b[i]) return false; }
    return true;
}

// The number of exports in the trie (its terminal nodes). Each node is
// visited once; a node reached twice is a malformed (looping) trie.
public result<u32, error.Error> count(slice<const u8> f, Trie t) {
    if (t.size == 0) return ok(0);
    if (!bytes.fits(f, t.off, t.size)) return err(error.invalid("exports trie lies outside the file"));
    u64[4096] stack = {};
    u32[4096] depth = {};
    u32 top = 1;
    stack[0] = 0;
    depth[0] = 0;
    u32 n = 0;
    u32 visited = 0;
    while (top > 0) {
        top--;
        u64 node = stack[top];
        u32 d = depth[top];
        visited++;
        if (u64(visited) > t.size) return err(error.invalid("exports trie loops"));
        bytes.Cursor c = bytes.Cursor.over(t.off + node, t.size - node);
        u64 tsize = 0;
        if (c.uleb(f) is some(v)) { tsize = v; } else { return err(bad(node)); }
        if (tsize > c.end - c.pos) return err(bad(node));
        if (tsize > 0) n++;
        c.pos = c.pos + tsize;
        u8 children = 0;
        if (c.byte(f) is some(v)) { children = v; } else { return err(bad(node)); }
        for (u32 i = 0; i < u32(children); i++) {
            if (c.string(f).is_none()) return err(bad(node));
            u64 child = 0;
            if (c.uleb(f) is some(v)) { child = v; } else { return err(bad(node)); }
            if (child == 0 || child >= t.size) return err(bad(node));
            if (d + 1 >= MAX_DEPTH) return err(error.invalid("exports trie is deeper than {} nodes", MAX_DEPTH));
            if (top >= 4096) return err(error.make(error.Kind.Unsupported, "exports trie has more than 4096 pending nodes"));
            stack[top] = child;
            depth[top] = d + 1;
            top++;
        }
    }
    return ok(n);
}
