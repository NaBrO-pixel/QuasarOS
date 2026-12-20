// emulator.libraries.cf.dictionary: CFDictionary (docs/FRAMEWORKS.md §3).
//
// Entries are kept in insertion order (keys, values and hashes in three
// arrays) with an open-addressing index of entry numbers for lookup.
// CFSet and CFBag (libraries/cf/set.nc) use the same table under their
// own type: a set's values are unused, a bag's are occurrence counts.
// Removing an entry shifts the later ones down and rebuilds the index.
// Keys are compared and hashed with the key callbacks (pointer identity
// for NULL callbacks). Iteration order (GetKeysAndValues, ApplyFunction)
// is insertion order; CoreFoundation documents no order. Descriptions are
// Foundation's "{\n    key = value;\n}" with string keys sorted.
@mode(controlled) module emulator.libraries.cf.dictionary;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

constexpr usize SIZE = 160;

public u64 keys(u64 d) { return base.load64(d + 16); }
public u64 vals(u64 d) { return base.load64(d + 24); }
public u64 hashes(u64 d) { return base.load64(d + 32); }
public i64 count(u64 d) { return base.int64(base.load64(d + 40)); }
i64 cap(u64 d) { return base.int64(base.load64(d + 48)); }
u64 index(u64 d) { return base.load64(d + 56); }
i64 index_size(u64 d) { return base.int64(base.load64(d + 64)); }
public u64 key_cb(u64 d, usize k) { return base.load64(d + 72 + u64(k) * 8); }
u64 value_cb(u64 d, usize k) { return base.load64(d + 120 + u64(k) * 8); }
public u64 key_at(u64 d, i64 i) { return base.load64(keys(d) + u64(i) * 8); }
public u64 value_at(u64 d, i64 i) { return base.load64(vals(d) + u64(i) * 8); }
u64 hash_at(u64 d, i64 i) { return base.load64(hashes(d) + u64(i) * 8); }

void check(u64 d, str what) {
    if (base.type_of(d) != base.TYPE_DICTIONARY) base.fatal_in(what, "the argument is not a CFDictionary");
}

void check_mutable(u64 d, str what) {
    check(d, what);
    if ((base.flags(d) & base.MUTABLE) == 0) base.fatal_in(what, "the dictionary is not mutable");
}

u64 make(u64 kcb, u64 vcb, bool mutable) { return make_of(base.TYPE_DICTIONARY, kcb, vcb, mutable); }

// An empty table of CF type `type` with the given callbacks (NULL for
// none); kcb has CFDictionaryKeyCallBacks' layout, which CFSet's and
// CFBag's callbacks share.
public u64 make_of(u64 type, u64 kcb, u64 vcb, bool mutable) {
    u64 d = base.create(type, SIZE, mutable ? base.MUTABLE : 0);
    if (kcb != 0) {
        for (usize k = 0; k < 6; k++) base.store64(d + 72 + u64(k) * 8, base.load64(kcb + u64(k) * 8));
    }
    if (vcb != 0) {
        for (usize k = 0; k < 5; k++) base.store64(d + 120 + u64(k) * 8, base.load64(vcb + u64(k) * 8));
    }
    return d;
}

u64 key_hash(u64 d, u64 k) {
    u64 h = key_cb(d, 5);
    if (h == 0) return k;
    return base.call1(h, k);
}

bool key_equal(u64 d, u64 a, u64 b) {
    if (a == b) return true;
    u64 e = key_cb(d, 4);
    if (e == 0) return false;
    return base.boolean(base.call2(e, a, b));
}

u64 slot_addr(u64 d, i64 s) { return index(d) + u64(s) * 8; }

void rebuild(u64 d, i64 size) {
    base.mem_free(index(d));
    u64 ix = base.mem_alloc(usize(size) * 8);
    for (i64 s = 0; s < size; s++) base.store64(ix + u64(s) * 8, ~u64(0));
    base.store64(d + 56, ix);
    base.store64(d + 64, u64(size));
    i64 n = count(d);
    for (i64 i = 0; i < n; i++) place(d, i);
}

void place(u64 d, i64 i) {
    i64 size = index_size(d);
    i64 s = i64(hash_at(d, i) % u64(size));
    while (base.load64(slot_addr(d, s)) != ~u64(0)) s = (s + 1) % size;
    base.store64(slot_addr(d, s), u64(i));
}

// The entry number of key k, or -1.
public i64 find(u64 d, u64 k) {
    // (any table: dictionary, set or bag)
    i64 size = index_size(d);
    if (size == 0) return -1;
    u64 h = key_hash(d, k);
    i64 s = i64(h % u64(size));
    while (true) {
        u64 e = base.load64(slot_addr(d, s));
        if (e == ~u64(0)) return -1;
        i64 i = i64(e);
        if (hash_at(d, i) == h && key_equal(d, key_at(d, i), k)) return i;
        s = (s + 1) % size;
    }
    return -1;
}

public void add(u64 d, u64 k, u64 v) {
    i64 n = count(d);
    if (n + 1 > cap(d)) {
        i64 c = cap(d) < 8 ? 8 : cap(d) * 2;
        base.store64(d + 16, base.mem_grow(keys(d), usize(c) * 8));
        base.store64(d + 24, base.mem_grow(vals(d), usize(c) * 8));
        base.store64(d + 32, base.mem_grow(hashes(d), usize(c) * 8));
        base.store64(d + 48, u64(c));
    }
    u64 kr = key_cb(d, 1);
    u64 vr = value_cb(d, 1);
    u64 kk = kr == 0 ? k : base.call2(kr, 0, k);
    u64 vv = vr == 0 ? v : base.call2(vr, 0, v);
    base.store64(keys(d) + u64(n) * 8, kk);
    base.store64(vals(d) + u64(n) * 8, vv);
    base.store64(hashes(d) + u64(n) * 8, key_hash(d, kk));
    base.store64(d + 40, u64(n + 1));
    if ((n + 1) * 2 > index_size(d)) {
        rebuild(d, index_size(d) < 16 ? 16 : index_size(d) * 2);
    } else {
        place(d, n);
    }
}

void release_key(u64 d, u64 k) {
    u64 r = key_cb(d, 2);
    if (r != 0) u64 ignored = base.call2(r, 0, k);
}

void release_value(u64 d, u64 v) {
    u64 r = value_cb(d, 2);
    if (r != 0) u64 ignored = base.call2(r, 0, v);
}

public void replace_value(u64 d, i64 i, u64 v) {
    u64 vr = value_cb(d, 1);
    u64 vv = vr == 0 ? v : base.call2(vr, 0, v);
    u64 old = value_at(d, i);
    base.store64(vals(d) + u64(i) * 8, vv);
    release_value(d, old);
}

public void remove_at(u64 d, i64 i) {
    release_key(d, key_at(d, i));
    release_value(d, value_at(d, i));
    i64 n = count(d);
    for (i64 k = i; k + 1 < n; k++) {
        base.store64(keys(d) + u64(k) * 8, key_at(d, k + 1));
        base.store64(vals(d) + u64(k) * 8, value_at(d, k + 1));
        base.store64(hashes(d) + u64(k) * 8, hash_at(d, k + 1));
    }
    base.store64(d + 40, u64(n - 1));
    rebuild(d, index_size(d));
}

// ---- the C interface ------------------------------------------------------------------

public extern "C" u64 quasar_CFDictionaryGetTypeID() { return base.TYPE_DICTIONARY; }

public extern "C" u64 quasar_CFDictionaryCreate(u64 alloc, u64 ks, u64 vs, i64 n, u64 kcb, u64 vcb) {
    if (n < 0 || ((ks == 0 || vs == 0) && n > 0)) return 0;
    u64 d = make(kcb, vcb, false);
    for (i64 i = 0; i < n; i++) {
        u64 k = base.load64(ks + u64(i) * 8);
        u64 v = base.load64(vs + u64(i) * 8);
        i64 at = find(d, k);
        if (at >= 0) { replace_value(d, at, v); } else { add(d, k, v); }
    }
    return d;
}

public extern "C" u64 quasar_CFDictionaryCreateMutable(u64 alloc, i64 capacity, u64 kcb, u64 vcb) { return make(kcb, vcb, true); }

u64 copy_of(u64 src, bool mutable) { return copy_as(base.TYPE_DICTIONARY, src, mutable); }

// A copy of table src (keys, values and callbacks) as CF type `type`.
public u64 copy_as(u64 type, u64 src, bool mutable) {
    u64 d = base.create(type, SIZE, mutable ? base.MUTABLE : 0);
    for (usize k = 0; k < 11; k++) base.store64(d + 72 + u64(k) * 8, base.load64(src + 72 + u64(k) * 8));
    i64 n = count(src);
    for (i64 i = 0; i < n; i++) add(d, key_at(src, i), value_at(src, i));
    return d;
}

public extern "C" u64 quasar_CFDictionaryCreateCopy(u64 alloc, u64 src) {
    check(src, "CFDictionaryCreateCopy");
    return copy_of(src, false);
}

public extern "C" u64 quasar_CFDictionaryCreateMutableCopy(u64 alloc, i64 capacity, u64 src) {
    check(src, "CFDictionaryCreateMutableCopy");
    return copy_of(src, true);
}

public extern "C" i64 quasar_CFDictionaryGetCount(u64 d) {
    check(d, "CFDictionaryGetCount");
    return count(d);
}

public extern "C" u64 quasar_CFDictionaryGetValue(u64 d, u64 k) {
    check(d, "CFDictionaryGetValue");
    i64 i = find(d, k);
    return i < 0 ? 0 : value_at(d, i);
}

public extern "C" bool quasar_CFDictionaryGetValueIfPresent(u64 d, u64 k, u64 out) {
    check(d, "CFDictionaryGetValueIfPresent");
    i64 i = find(d, k);
    if (i < 0) return false;
    if (out != 0) base.store64(out, value_at(d, i));
    return true;
}

public extern "C" bool quasar_CFDictionaryContainsKey(u64 d, u64 k) {
    check(d, "CFDictionaryContainsKey");
    return find(d, k) >= 0;
}

public extern "C" bool quasar_CFDictionaryContainsValue(u64 d, u64 v) {
    check(d, "CFDictionaryContainsValue");
    i64 n = count(d);
    u64 e = value_cb(d, 4);
    for (i64 i = 0; i < n; i++) {
        u64 x = value_at(d, i);
        if (x == v || (e != 0 && base.boolean(base.call2(e, x, v)))) return true;
    }
    return false;
}

public extern "C" void quasar_CFDictionaryAddValue(u64 d, u64 k, u64 v) {
    check_mutable(d, "CFDictionaryAddValue");
    if (find(d, k) < 0) add(d, k, v);
}

public extern "C" void quasar_CFDictionarySetValue(u64 d, u64 k, u64 v) {
    check_mutable(d, "CFDictionarySetValue");
    i64 i = find(d, k);
    if (i >= 0) { replace_value(d, i, v); } else { add(d, k, v); }
}

public extern "C" void quasar_CFDictionaryReplaceValue(u64 d, u64 k, u64 v) {
    check_mutable(d, "CFDictionaryReplaceValue");
    i64 i = find(d, k);
    if (i >= 0) replace_value(d, i, v);
}

public extern "C" void quasar_CFDictionaryRemoveValue(u64 d, u64 k) {
    check_mutable(d, "CFDictionaryRemoveValue");
    i64 i = find(d, k);
    if (i >= 0) remove_at(d, i);
}

public extern "C" void quasar_CFDictionaryRemoveAllValues(u64 d) {
    check_mutable(d, "CFDictionaryRemoveAllValues");
    remove_all(d);
}

// Empties table d, releasing its keys and values.
public void remove_all(u64 d) {
    i64 n = count(d);
    for (i64 i = 0; i < n; i++) {
        release_key(d, key_at(d, i));
        release_value(d, value_at(d, i));
    }
    base.store64(d + 40, 0);
    rebuild(d, index_size(d) == 0 ? 16 : index_size(d));
}

public extern "C" void quasar_CFDictionaryGetKeysAndValues(u64 d, u64 ks, u64 vs) {
    check(d, "CFDictionaryGetKeysAndValues");
    i64 n = count(d);
    for (i64 i = 0; i < n; i++) {
        if (ks != 0) base.store64(ks + u64(i) * 8, key_at(d, i));
        if (vs != 0) base.store64(vs + u64(i) * 8, value_at(d, i));
    }
}

public extern "C" void quasar_CFDictionaryApplyFunction(u64 d, u64 applier, u64 context) {
    check(d, "CFDictionaryApplyFunction");
    i64 n = count(d);
    for (i64 i = 0; i < n; i++) u64 ignored = base.call3(applier, key_at(d, i), value_at(d, i), context);
}

// ---- registered operations --------------------------------------------------------------

public extern "C" void quasar_cf_dictionary_finalize(u64 d) {
    i64 n = count(d);
    for (i64 i = 0; i < n; i++) {
        release_key(d, key_at(d, i));
        release_value(d, value_at(d, i));
    }
    base.mem_free(keys(d));
    base.mem_free(vals(d));
    base.mem_free(hashes(d));
    base.mem_free(index(d));
}

public extern "C" bool quasar_cf_dictionary_equal_op(u64 a, u64 b) {
    i64 n = count(a);
    if (n != count(b)) return false;
    u64 e = value_cb(a, 4);
    for (i64 i = 0; i < n; i++) {
        i64 j = find(b, key_at(a, i));
        if (j < 0) return false;
        u64 x = value_at(a, i);
        u64 y = value_at(b, j);
        if (x != y && (e == 0 || !base.boolean(base.call2(e, x, y)))) return false;
    }
    return true;
}

public extern "C" u64 quasar_cf_dictionary_hash_op(u64 d) { return u64(count(d)); }

public extern "C" u64 quasar_cf_dictionary_describe_op(u64 d) {
    i64 n = count(d);
    // Entry order: string keys sorted, others in insertion order after them.
    u64 order = base.mem_alloc(usize(n) * 8 + 8);
    for (i64 i = 0; i < n; i++) base.store64(order + u64(i) * 8, u64(i));
    for (i64 i = 1; i < n; i++) {
        i64 j = i;
        while (j > 0 && before(d, i64(base.load64(order + u64(j) * 8)), i64(base.load64(order + u64(j - 1) * 8)))) {
            u64 t = base.load64(order + u64(j) * 8);
            base.store64(order + u64(j) * 8, base.load64(order + u64(j - 1) * 8));
            base.store64(order + u64(j - 1) * 8, t);
            j--;
        }
    }
    buf.Buf b = buf.make();
    buf.text(&mut b, "{\n");
    for (i64 i = 0; i < n; i++) {
        i64 e = i64(base.load64(order + u64(i) * 8));
        buf.text(&mut b, "    ");
        array.element_text(key_at(d, e), key_cb(d, 3), &mut b);
        buf.text(&mut b, " = ");
        array.element_text(value_at(d, e), value_cb(d, 3), &mut b);
        buf.text(&mut b, ";\n");
    }
    buf.byte(&mut b, '}');
    base.mem_free(order);
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}

// Whether entry x sorts before entry y in a description.
bool before(u64 d, i64 x, i64 y) {
    u64 a = key_at(d, x);
    u64 b = key_at(d, y);
    bool sa = string.is_string(a);
    bool sb = string.is_string(b);
    if (sa && sb) return string.compare_range(a, 0, string.length(a), b, 0) < 0;
    return sa && !sb;
}

public void init() {
    base.register(base.TYPE_DICTIONARY, "CFDictionary", base.fn_addr(quasar_cf_dictionary_finalize), base.fn_addr(quasar_cf_dictionary_equal_op),
                  base.fn_addr(quasar_cf_dictionary_hash_op), base.fn_addr(quasar_cf_dictionary_describe_op));
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 17;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFDictionaryGetTypeID";
        case 1: return "_CFDictionaryCreate";
        case 2: return "_CFDictionaryCreateMutable";
        case 3: return "_CFDictionaryCreateCopy";
        case 4: return "_CFDictionaryCreateMutableCopy";
        case 5: return "_CFDictionaryGetCount";
        case 6: return "_CFDictionaryGetValue";
        case 7: return "_CFDictionaryGetValueIfPresent";
        case 8: return "_CFDictionaryContainsKey";
        case 9: return "_CFDictionaryContainsValue";
        case 10: return "_CFDictionaryAddValue";
        case 11: return "_CFDictionarySetValue";
        case 12: return "_CFDictionaryReplaceValue";
        case 13: return "_CFDictionaryRemoveValue";
        case 14: return "_CFDictionaryRemoveAllValues";
        case 15: return "_CFDictionaryGetKeysAndValues";
        case 16: return "_CFDictionaryApplyFunction";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFDictionaryGetTypeID);
        case 1: return base.fn_addr(quasar_CFDictionaryCreate);
        case 2: return base.fn_addr(quasar_CFDictionaryCreateMutable);
        case 3: return base.fn_addr(quasar_CFDictionaryCreateCopy);
        case 4: return base.fn_addr(quasar_CFDictionaryCreateMutableCopy);
        case 5: return base.fn_addr(quasar_CFDictionaryGetCount);
        case 6: return base.fn_addr(quasar_CFDictionaryGetValue);
        case 7: return base.fn_addr(quasar_CFDictionaryGetValueIfPresent);
        case 8: return base.fn_addr(quasar_CFDictionaryContainsKey);
        case 9: return base.fn_addr(quasar_CFDictionaryContainsValue);
        case 10: return base.fn_addr(quasar_CFDictionaryAddValue);
        case 11: return base.fn_addr(quasar_CFDictionarySetValue);
        case 12: return base.fn_addr(quasar_CFDictionaryReplaceValue);
        case 13: return base.fn_addr(quasar_CFDictionaryRemoveValue);
        case 14: return base.fn_addr(quasar_CFDictionaryRemoveAllValues);
        case 15: return base.fn_addr(quasar_CFDictionaryGetKeysAndValues);
        case 16: return base.fn_addr(quasar_CFDictionaryApplyFunction);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
