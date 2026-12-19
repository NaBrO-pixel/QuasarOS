// emulator.libraries.cf.data: CFData (docs/FRAMEWORKS.md §3).
//
// Layout: header, bytes (malloc'd), length, capacity. Mutable data grows
// on demand; CFDataSetLength zero-fills new bytes, as documented.
@mode(controlled) module emulator.libraries.cf.data;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.string;

constexpr usize SIZE = 40;

public u64 bytes(u64 d) { return base.load64(d + 16); }
public i64 length(u64 d) { return base.int64(base.load64(d + 24)); }

u64 make(u64 src, i64 n, bool mutable) {
    u64 d = base.create(base.TYPE_DATA, SIZE, mutable ? base.MUTABLE : 0);
    u64 p = base.mem_zalloc(usize(n));
    if (src != 0 && n > 0) base.copy(p, src, usize(n));
    base.store64(d + 16, p);
    base.store64(d + 24, u64(n));
    base.store64(d + 32, u64(n));
    return d;
}

void check(u64 d, str what) {
    if (base.type_of(d) != base.TYPE_DATA) base.fatal_in(what, "the argument is not a CFData");
}

void check_mutable(u64 d, str what) {
    check(d, what);
    if ((base.flags(d) & base.MUTABLE) == 0) base.fatal_in(what, "the data is not mutable");
}

void set_length(u64 d, i64 n) {
    i64 old = length(d);
    i64 cap = base.int64(base.load64(d + 32));
    if (n > cap) {
        i64 c = cap < 16 ? 16 : cap;
        while (c < n) c = c * 2;
        base.store64(d + 16, base.mem_grow(bytes(d), usize(c)));
        base.store64(d + 32, u64(c));
    }
    for (i64 i = old; i < n; i++) base.store8(bytes(d) + u64(i), 0);
    base.store64(d + 24, u64(n));
}

public extern "C" u64 quasar_CFDataGetTypeID() { return base.TYPE_DATA; }

public extern "C" u64 quasar_CFDataCreate(u64 alloc, u64 src, i64 n) {
    if (n < 0 || (src == 0 && n > 0)) return 0;
    return make(src, n, false);
}

public extern "C" u64 quasar_CFDataCreateCopy(u64 alloc, u64 d) {
    check(d, "CFDataCreateCopy");
    return make(bytes(d), length(d), false);
}

public extern "C" u64 quasar_CFDataCreateMutable(u64 alloc, i64 capacity) { return make(0, 0, true); }

public extern "C" u64 quasar_CFDataCreateMutableCopy(u64 alloc, i64 capacity, u64 d) {
    check(d, "CFDataCreateMutableCopy");
    return make(bytes(d), length(d), true);
}

public extern "C" i64 quasar_CFDataGetLength(u64 d) {
    check(d, "CFDataGetLength");
    return length(d);
}

public extern "C" u64 quasar_CFDataGetBytePtr(u64 d) {
    check(d, "CFDataGetBytePtr");
    return bytes(d);
}

public extern "C" u64 quasar_CFDataGetMutableBytePtr(u64 d) {
    check_mutable(d, "CFDataGetMutableBytePtr");
    return bytes(d);
}

public extern "C" void quasar_CFDataGetBytes(u64 d, string.Range r, u64 out) {
    check(d, "CFDataGetBytes");
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > length(d)) base.fatal_in("CFDataGetBytes", "range out of bounds");
    base.copy(out, bytes(d) + u64(r.loc), usize(r.len));
}

public extern "C" void quasar_CFDataAppendBytes(u64 d, u64 src, i64 n) {
    check_mutable(d, "CFDataAppendBytes");
    if (n <= 0) return;
    i64 old = length(d);
    set_length(d, old + n);
    base.copy(bytes(d) + u64(old), src, usize(n));
}

public extern "C" void quasar_CFDataSetLength(u64 d, i64 n) {
    check_mutable(d, "CFDataSetLength");
    if (n < 0) base.fatal_in("CFDataSetLength", "negative length");
    set_length(d, n);
}

public extern "C" void quasar_CFDataIncreaseLength(u64 d, i64 n) {
    check_mutable(d, "CFDataIncreaseLength");
    if (n < 0) base.fatal_in("CFDataIncreaseLength", "negative length");
    set_length(d, length(d) + n);
}

public extern "C" void quasar_cf_data_finalize(u64 d) { base.mem_free(bytes(d)); }

public extern "C" bool quasar_cf_data_equal_op(u64 a, u64 b) {
    i64 n = length(a);
    if (n != length(b)) return false;
    for (i64 i = 0; i < n; i++) {
        if (base.load8(bytes(a) + u64(i)) != base.load8(bytes(b) + u64(i))) return false;
    }
    return true;
}

@overflow(wrap) extern "C" u64 quasar_cf_data_hash_op(u64 d) {
    u64 h = 0xcbf29ce484222325;
    i64 n = length(d);
    for (i64 i = 0; i < n; i++) h = (h ^ u64(base.load8(bytes(d) + u64(i)))) * 0x100000001b3;
    return h;
}

// "<01020304 0506>": hex digits, a space after every four bytes.
public extern "C" u64 quasar_cf_data_describe_op(u64 d) {
    buf.Buf b = buf.make();
    buf.byte(&mut b, '<');
    i64 n = length(d);
    str<'static> digits = "0123456789abcdef";
    for (i64 i = 0; i < n; i++) {
        if (i > 0 && i % 4 == 0) buf.byte(&mut b, ' ');
        u8 v = base.load8(bytes(d) + u64(i));
        buf.byte(&mut b, digits[usize(v >> 4)]);
        buf.byte(&mut b, digits[usize(v & 15)]);
    }
    buf.byte(&mut b, '>');
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}

public void init() {
    base.register(base.TYPE_DATA, "CFData", base.fn_addr(quasar_cf_data_finalize), base.fn_addr(quasar_cf_data_equal_op),
                  base.fn_addr(quasar_cf_data_hash_op), base.fn_addr(quasar_cf_data_describe_op));
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 12;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFDataGetTypeID";
        case 1: return "_CFDataCreate";
        case 2: return "_CFDataCreateCopy";
        case 3: return "_CFDataCreateMutable";
        case 4: return "_CFDataCreateMutableCopy";
        case 5: return "_CFDataGetLength";
        case 6: return "_CFDataGetBytePtr";
        case 7: return "_CFDataGetMutableBytePtr";
        case 8: return "_CFDataGetBytes";
        case 9: return "_CFDataAppendBytes";
        case 10: return "_CFDataSetLength";
        case 11: return "_CFDataIncreaseLength";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFDataGetTypeID);
        case 1: return base.fn_addr(quasar_CFDataCreate);
        case 2: return base.fn_addr(quasar_CFDataCreateCopy);
        case 3: return base.fn_addr(quasar_CFDataCreateMutable);
        case 4: return base.fn_addr(quasar_CFDataCreateMutableCopy);
        case 5: return base.fn_addr(quasar_CFDataGetLength);
        case 6: return base.fn_addr(quasar_CFDataGetBytePtr);
        case 7: return base.fn_addr(quasar_CFDataGetMutableBytePtr);
        case 8: return base.fn_addr(quasar_CFDataGetBytes);
        case 9: return base.fn_addr(quasar_CFDataAppendBytes);
        case 10: return base.fn_addr(quasar_CFDataSetLength);
        case 11: return base.fn_addr(quasar_CFDataIncreaseLength);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
