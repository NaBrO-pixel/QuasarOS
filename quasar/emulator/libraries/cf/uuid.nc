// emulator.libraries.cf.uuid: CFUUID (docs/FRAMEWORKS.md §3,
// docs/FOUNDATION.md F1), written from Apple's documentation of CFUUID
// and RFC 9562 (UUIDs).
//
// A UUID is its 16 bytes. CFUUIDCreate makes a random (version 4, variant
// 10) UUID from getrandom(2). Strings are the RFC's 8-4-4-4-12 hexadecimal
// form, written in uppercase as macOS writes them; reading accepts either
// case and refuses anything else (NULL). CFUUIDGetConstantUUIDWithBytes
// returns one immortal object per distinct value.
@mode(controlled) module emulator.libraries.cf.uuid;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.string;

extern "C" {
    isize getrandom(c_void* buf, usize n, u32 flags);
}

public constexpr u64 TYPE = 26;
constexpr usize SIZE = 32;

// CFUUIDBytes, returned and passed in two registers.
public struct Bytes {
    public u64 lo;
    public u64 hi;
}

public u64 bytes(u64 u) { return u + 16; }

void check(u64 u, str what) {
    if (base.type_of(u) != TYPE) base.fatal_in(what, "the argument is not a CFUUID");
}

// A new UUID (+1) holding the 16 bytes at p.
public u64 make(u64 p) {
    u64 u = base.create(TYPE, SIZE, 0);
    if (u == 0) base.fatal("CFUUID: out of memory");
    base.copy(bytes(u), p, 16);
    return u;
}

// Fills 16 bytes at p with a random version 4 UUID.
public void random_bytes(u64 p) {
    usize got = 0;
    while (got < 16) {
        isize n = 0;
        unsafe { n = getrandom(ptr_from_addr::<c_void>(usize(p) + got), 16 - got, 0); }
        if (n <= 0) base.fatal("CFUUIDCreate: getrandom failed");
        got = got + usize(n);
    }
    base.store8(p + 6, (base.load8(p + 6) & 0x0f) | 0x40);
    base.store8(p + 8, (base.load8(p + 8) & 0x3f) | 0x80);
}

u8 hex_value(u16 c) {
    if (c >= u16('0') && c <= u16('9')) return u8(c - u16('0'));
    if (c >= u16('a') && c <= u16('f')) return u8(c - u16('a') + 10);
    if (c >= u16('A') && c <= u16('F')) return u8(c - u16('A') + 10);
    return 0xff;
}

// Parses string s into 16 bytes at p; false when it is not 8-4-4-4-12 hex.
public bool parse(u64 s, u64 p) {
    if (string.length(s) != 36) return false;
    i64 at = 0;
    for (u64 k = 0; k < 16; k++) {
        if (at == 8 || at == 13 || at == 18 || at == 23) {
            if (string.at(s, at) != u16('-')) return false;
            at++;
        }
        u8 h = hex_value(string.at(s, at));
        u8 l = hex_value(string.at(s, at + 1));
        if (h == 0xff || l == 0xff) return false;
        base.store8(p + k, (h << 4) | l);
        at = at + 2;
    }
    return true;
}

// The uppercase 8-4-4-4-12 form of the 16 bytes at p, appended to b.
public void text(buf.Buf& b, u64 p) {
    for (u64 k = 0; k < 16; k++) {
        if (k == 4 || k == 6 || k == 8 || k == 10) buf.byte(b, '-');
        u8 v = base.load8(p + k);
        u8 h = v >> 4;
        u8 l = v & 15;
        buf.byte(b, h < 10 ? u8('0') + h : u8('A') + h - 10);
        buf.byte(b, l < 10 ? u8('0') + l : u8('A') + l - 10);
    }
}

public u64 string_of(u64 p) {
    buf.Buf b = buf.make();
    text(&mut b, p);
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}

// ---- functions ---------------------------------------------------------------------------------

public extern "C" u64 quasar_CFUUIDGetTypeID() { return TYPE; }
public extern "C" u64 quasar_CFUUIDCreate(u64 alloc) {
    u64[2] b = {};
    unsafe {
        random_bytes(u64(addr(&mut b[0])));
        return make(u64(addr(&b[0])));
    }
}
u64 from_args(u8 b0, u8 b1, u8 b2, u8 b3, u8 b4, u8 b5, u8 b6, u8 b7, u8 b8, u8 b9, u8 b10, u8 b11, u8 b12, u8 b13, u8 b14,
              u8 b15, u64 out) {
    u8[16] v = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15};
    unsafe { base.copy(out, u64(addr(&v[0])), 16); }
    return out;
}
public extern "C" u64 quasar_CFUUIDCreateWithBytes(u64 alloc, u8 b0, u8 b1, u8 b2, u8 b3, u8 b4, u8 b5, u8 b6, u8 b7, u8 b8, u8 b9,
                                                   u8 b10, u8 b11, u8 b12, u8 b13, u8 b14, u8 b15) {
    u64[2] b = {};
    unsafe {
        u64 p = from_args(b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, u64(addr(&mut b[0])));
        return make(p);
    }
}
public extern "C" u64 quasar_CFUUIDCreateFromUUIDBytes(u64 alloc, Bytes v) {
    Bytes w = v;
    unsafe { return make(u64(addr(&w))); }
}
public extern "C" u64 quasar_CFUUIDCreateFromString(u64 alloc, u64 s) {
    if (base.type_of(s) != base.TYPE_STRING) return 0;
    u64[2] b = {};
    unsafe {
        if (!parse(s, u64(addr(&mut b[0])))) return 0;
        return make(u64(addr(&b[0])));
    }
}
public extern "C" u64 quasar_CFUUIDCreateString(u64 alloc, u64 u) {
    check(u, "CFUUIDCreateString");
    return string_of(bytes(u));
}
public extern "C" Bytes quasar_CFUUIDGetUUIDBytes(u64 u) {
    check(u, "CFUUIDGetUUIDBytes");
    return Bytes{.lo = base.load64(bytes(u)), .hi = base.load64(bytes(u) + 8)};
}

// The constant UUIDs: a list of immortal objects, guarded by a flag.
static u64 CONST_LOCK = 0;
static u64 CONST_LIST = 0;
static u64 CONST_COUNT = 0;
static u64 CONST_CAP = 0;

void lock() {
    unsafe {
        u64* f = &mut CONST_LOCK;
        while (atomic_cas::<u64>(f, 0, 1, acquire, relaxed) != 0) {}
    }
}
void unlock() {
    unsafe { atomic_store::<u64>(&mut CONST_LOCK, 0, release); }
}

public u64 constant(u64 p) {
    lock();
    unsafe {
        for (u64 k = 0; k < CONST_COUNT; k++) {
            u64 u = base.load64(CONST_LIST + k * 8);
            if (base.load64(bytes(u)) == base.load64(p) && base.load64(bytes(u) + 8) == base.load64(p + 8)) {
                unlock();
                return u;
            }
        }
        if (CONST_COUNT == CONST_CAP) {
            CONST_CAP = CONST_CAP < 8 ? 8 : CONST_CAP * 2;
            CONST_LIST = base.mem_grow(CONST_LIST, usize(CONST_CAP) * 8);
        }
        u64 u = make(p);
        base.store32(u + 12, 0xffffffff);   // immortal
        base.store64(CONST_LIST + CONST_COUNT * 8, u);
        CONST_COUNT++;
        unlock();
        return u;
    }
}
public extern "C" u64 quasar_CFUUIDGetConstantUUIDWithBytes(u64 alloc, u8 b0, u8 b1, u8 b2, u8 b3, u8 b4, u8 b5, u8 b6, u8 b7, u8 b8,
                                                            u8 b9, u8 b10, u8 b11, u8 b12, u8 b13, u8 b14, u8 b15) {
    u64[2] b = {};
    unsafe {
        u64 p = from_args(b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15, u64(addr(&mut b[0])));
        return constant(p);
    }
}

// ---- registered operations -----------------------------------------------------------------

public extern "C" bool quasar_cf_uuid_equal_op(u64 a, u64 b) {
    return base.load64(bytes(a)) == base.load64(bytes(b)) && base.load64(bytes(a) + 8) == base.load64(bytes(b) + 8);
}
public extern "C" u64 quasar_cf_uuid_hash_op(u64 u) { return base.load64(bytes(u)) ^ base.load64(bytes(u) + 8); }
// "<CFUUID 0x...> 68753A44-4D6F-1226-9C60-0050E4C00067"
public extern "C" u64 quasar_cf_uuid_describe_op(u64 u) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "<CFUUID 0x");
    buf.hex(&mut b, u);
    buf.text(&mut b, "> ");
    text(&mut b, bytes(u));
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}

public void init() {
    base.register(TYPE, "CFUUID", 0, base.fn_addr(quasar_cf_uuid_equal_op), base.fn_addr(quasar_cf_uuid_hash_op),
                  base.fn_addr(quasar_cf_uuid_describe_op));
}

// ---- exports ---------------------------------------------------------------------------------

public constexpr u32 COUNT = 8;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFUUIDGetTypeID";
        case 1: return "_CFUUIDCreate";
        case 2: return "_CFUUIDCreateWithBytes";
        case 3: return "_CFUUIDCreateFromUUIDBytes";
        case 4: return "_CFUUIDCreateFromString";
        case 5: return "_CFUUIDCreateString";
        case 6: return "_CFUUIDGetUUIDBytes";
        case 7: return "_CFUUIDGetConstantUUIDWithBytes";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFUUIDGetTypeID);
        case 1: return base.fn_addr(quasar_CFUUIDCreate);
        case 2: return base.fn_addr(quasar_CFUUIDCreateWithBytes);
        case 3: return base.fn_addr(quasar_CFUUIDCreateFromUUIDBytes);
        case 4: return base.fn_addr(quasar_CFUUIDCreateFromString);
        case 5: return base.fn_addr(quasar_CFUUIDCreateString);
        case 6: return base.fn_addr(quasar_CFUUIDGetUUIDBytes);
        case 7: return base.fn_addr(quasar_CFUUIDGetConstantUUIDWithBytes);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
