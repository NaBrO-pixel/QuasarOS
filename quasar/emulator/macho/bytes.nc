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
