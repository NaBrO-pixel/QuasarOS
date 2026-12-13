// emulator.macho.bytes: bounds-checked reads of fixed-width integers and
// strings from a byte slice, in either byte order. Callers check `fits`
// first; an out-of-range read is a bug and panics (slice indexing is
// checked), it never reads outside the slice.
@mode(controlled) module emulator.macho.bytes;

// Whether n bytes at off lie inside b (no overflow for any off, n).
public bool fits(slice<const u8> b, u64 off, u64 n) {
    return off <= u64(b.len) && n <= u64(b.len) - off;
}

public u16 u16_at(slice<const u8> b, usize off, bool big) {
    u16 x = u16(b[off]);
    u16 y = u16(b[off + 1]);
    return big ? (x << 8) | y : (y << 8) | x;
}

public u32 u32_at(slice<const u8> b, usize off, bool big) {
    u32 v = 0;
    for (usize i = 0; i < 4; i++) {
        u32 byte = u32(b[off + i]);
        v = v | (big ? byte << u32(8 * (3 - i)) : byte << u32(8 * i));
    }
    return v;
}

public u64 u64_at(slice<const u8> b, usize off, bool big) {
    u64 lo = u64(u32_at(b, off, big));
    u64 hi = u64(u32_at(b, off + 4, big));
    return big ? (lo << 32) | hi : (hi << 32) | lo;
}

// The bytes at off up to the first NUL, looking at most max bytes (and
// never past the end of b); none when no NUL is found in that range.
public optional<str<'a>> cstr<'a>(slice<const u8, 'a> b, usize off, usize max) {
    if (off >= b.len) return none;
    usize end = b.len - off < max ? b.len : off + max;
    for (usize i = off; i < end; i++) {
        if (b[i] == 0) return some(b.sub(off, i));
    }
    return none;
}

// A fixed 16-byte name field (segment and section names): up to the first
// NUL, or all 16 bytes.
public str<'a> name16<'a>(slice<const u8, 'a> b, usize off) {
    for (usize i = 0; i < 16; i++) {
        if (b[off + i] == 0) return b.sub(off, off + i);
    }
    return b.sub(off, off + 16);
}

// Whether every byte of s is printable ASCII (names are shown only then).
public bool printable(str s) {
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < 0x20 || s[i] > 0x7e) return false;
    }
    return true;
}

// A position inside [pos, end) of a byte slice, for the variable-length
// encodings of dyld's opcode streams and exports trie.
public struct Cursor {
    public u64 pos;
    public u64 end;
}

impl Cursor {
    public Self over(u64 start, u64 len) { return Self{start, start + len}; }
    public bool done(const Self& self) { return self->pos >= self->end; }

    public optional<u8> byte(Self& self, slice<const u8> b) {
        if (self->pos >= self->end || self->pos >= u64(b.len)) return none;
        u8 v = b[usize(self->pos)];
        self->pos = self->pos + 1;
        return some(v);
    }

    // An unsigned LEB128 value of at most 64 bits.
    public optional<u64> uleb(Self& self, slice<const u8> b) {
        u64 v = 0;
        u32 shift = 0;
        while (true) {
            u8 x = 0;
            if (self->byte(b) is some(c)) { x = c; } else { return none; }
            u64 bits = u64(x & 0x7f);
            if (shift >= 64 || (shift > 0 && (bits >> (64 - shift)) != 0)) return none;
            v = v | (bits << u64(shift));
            shift = shift + 7;
            if ((x & 0x80) == 0) return some(v);
        }
        return none;
    }

    // A signed LEB128 value of at most 64 bits.
    public optional<i64> sleb(Self& self, slice<const u8> b) {
        u64 v = 0;
        u32 shift = 0;
        u8 x = 0;
        while (true) {
            if (self->byte(b) is some(c)) { x = c; } else { return none; }
            if (shift >= 64) return none;
            v = v | (u64(x & 0x7f) << u64(shift));
            shift = shift + 7;
            if ((x & 0x80) == 0) break;
        }
        if (shift < 64 && (x & 0x40) != 0) v = v | (~u64(0) << u64(shift));
        return some(bitcast::<i64>(v));
    }

    // A NUL-terminated string inside the range; the cursor moves past it.
    public optional<str<'a>> string<'a>(Self& self, slice<const u8, 'a> b) {
        if (self->pos >= self->end) return none;
        if (cstr(b, usize(self->pos), usize(self->end - self->pos)) is some(s)) {
            self->pos = self->pos + u64(s.len) + 1;
            return some(s);
        }
        return none;
    }
}
