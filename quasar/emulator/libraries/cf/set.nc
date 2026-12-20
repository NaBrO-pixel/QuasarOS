// emulator.libraries.cf.set: CFSet and CFBag (docs/FRAMEWORKS.md §3,
// docs/FOUNDATION.md F1), on CFDictionary's table (libraries/cf/dictionary.nc).
//
// A set is the table's keys; its values are unused. A bag keeps each
// distinct value once, with its number of occurrences as the entry's
// value: the value is retained once per distinct value, CFBagGetCount
// counts occurrences, CFBagGetValues and CFBagApplyFunction give each
// value once per occurrence, and CFBagRemoveValue removes one occurrence.
// The callbacks (CFSetCallBacks, CFBagCallBacks) have the layout of
// CFDictionaryKeyCallBacks, so kCFTypeSetCallBacks and kCFTypeBagCallBacks
// are the dictionary key callbacks (the same addresses), and the
// kCFCopyString... forms are kCFCopyStringDictionaryKeyCallBacks.
// Iteration order is insertion order; CoreFoundation documents none.
@mode(controlled) module emulator.libraries.cf.set;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

void check(u64 s, u64 type, str what) {
    if (base.type_of(s) != type) base.fatal_in(what, type == base.TYPE_SET ? "the argument is not a CFSet" : "the argument is not a CFBag");
}

void check_mutable(u64 s, u64 type, str what) {
    check(s, type, what);
    if ((base.flags(s) & base.MUTABLE) == 0) base.fatal_in(what, type == base.TYPE_SET ? "the set is not mutable" : "the bag is not mutable");
}

// Replaces entry i's stored value by v (equal to it), retaining v and
// releasing the old one with the callbacks.
void replace_key(u64 s, i64 i, u64 v) {
    u64 r = dictionary.key_cb(s, 1);
    u64 vv = r == 0 ? v : base.call2(r, 0, v);
    u64 old = dictionary.key_at(s, i);
    base.store64(dictionary.keys(s) + u64(i) * 8, vv);
    u64 l = dictionary.key_cb(s, 2);
    if (l != 0) u64 ignored = base.call2(l, 0, old);
}

// Adds n occurrences of v (bag) or v once (set).
void put(u64 s, u64 v, u64 n) {
    i64 i = dictionary.find(s, v);
    if (i < 0) {
        dictionary.add(s, v, n);
    } else if (base.type_of(s) == base.TYPE_BAG) {
        base.store64(dictionary.vals(s) + u64(i) * 8, dictionary.value_at(s, i) + n);
    }
}

public i64 count(u64 s) { return dictionary.count(s); }
public u64 value_at(u64 s, i64 i) { return dictionary.key_at(s, i); }
public u64 values(u64 s) { return dictionary.keys(s); }
// A bag's number of occurrences of entry i.
public u64 occurrences(u64 s, i64 i) { return dictionary.value_at(s, i); }
public i64 find(u64 s, u64 v) { return dictionary.find(s, v); }

public u64 create(u64 type, u64 vs, i64 n, u64 cb, bool mutable) {
    u64 s = dictionary.make_of(type, cb, 0, true);
    for (i64 i = 0; i < n; i++) put(s, base.load64(vs + u64(i) * 8), 1);
    if (!mutable) base.set_flags(s, base.flags(s) & ~base.MUTABLE);
    return s;
}

public u64 copy(u64 src, bool mutable) { return dictionary.copy_as(base.type_of(src), src, mutable); }

// Adds v (set: when absent; bag: one more occurrence).
public void add(u64 s, u64 v) { put(s, v, 1); }

// Removes v (set: entirely; bag: one occurrence).
public void remove(u64 s, u64 v) {
    i64 i = dictionary.find(s, v);
    if (i < 0) return;
    if (base.type_of(s) == base.TYPE_BAG && dictionary.value_at(s, i) > 1) {
        base.store64(dictionary.vals(s) + u64(i) * 8, dictionary.value_at(s, i) - 1);
        return;
    }
    dictionary.remove_at(s, i);
}

public void remove_all(u64 s) { dictionary.remove_all(s); }

// ---- CFSet ---------------------------------------------------------------------------------

public extern "C" u64 quasar_CFSetGetTypeID() { return base.TYPE_SET; }
public extern "C" u64 quasar_CFSetCreate(u64 alloc, u64 vs, i64 n, u64 cb) {
    if (n < 0 || (vs == 0 && n > 0)) return 0;
    return create(base.TYPE_SET, vs, n, cb, false);
}
public extern "C" u64 quasar_CFSetCreateMutable(u64 alloc, i64 capacity, u64 cb) { return create(base.TYPE_SET, 0, 0, cb, true); }
public extern "C" u64 quasar_CFSetCreateCopy(u64 alloc, u64 s) {
    check(s, base.TYPE_SET, "CFSetCreateCopy");
    return copy(s, false);
}
public extern "C" u64 quasar_CFSetCreateMutableCopy(u64 alloc, i64 capacity, u64 s) {
    check(s, base.TYPE_SET, "CFSetCreateMutableCopy");
    return copy(s, true);
}
public extern "C" i64 quasar_CFSetGetCount(u64 s) {
    check(s, base.TYPE_SET, "CFSetGetCount");
    return count(s);
}
public extern "C" i64 quasar_CFSetGetCountOfValue(u64 s, u64 v) {
    check(s, base.TYPE_SET, "CFSetGetCountOfValue");
    return find(s, v) >= 0 ? 1 : 0;
}
public extern "C" bool quasar_CFSetContainsValue(u64 s, u64 v) {
    check(s, base.TYPE_SET, "CFSetContainsValue");
    return find(s, v) >= 0;
}
public extern "C" u64 quasar_CFSetGetValue(u64 s, u64 v) {
    check(s, base.TYPE_SET, "CFSetGetValue");
    i64 i = find(s, v);
    return i < 0 ? 0 : value_at(s, i);
}
public extern "C" bool quasar_CFSetGetValueIfPresent(u64 s, u64 v, u64 out) {
    check(s, base.TYPE_SET, "CFSetGetValueIfPresent");
    i64 i = find(s, v);
    if (i < 0) return false;
    if (out != 0) base.store64(out, value_at(s, i));
    return true;
}
public extern "C" void quasar_CFSetGetValues(u64 s, u64 out) {
    check(s, base.TYPE_SET, "CFSetGetValues");
    i64 n = count(s);
    for (i64 i = 0; i < n; i++) base.store64(out + u64(i) * 8, value_at(s, i));
}
public extern "C" void quasar_CFSetApplyFunction(u64 s, u64 applier, u64 context) {
    check(s, base.TYPE_SET, "CFSetApplyFunction");
    i64 n = count(s);
    for (i64 i = 0; i < n; i++) u64 ignored = base.call2(applier, value_at(s, i), context);
}
public extern "C" void quasar_CFSetAddValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_SET, "CFSetAddValue");
    add(s, v);
}
public extern "C" void quasar_CFSetReplaceValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_SET, "CFSetReplaceValue");
    i64 i = find(s, v);
    if (i >= 0) replace_key(s, i, v);
}
public extern "C" void quasar_CFSetSetValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_SET, "CFSetSetValue");
    i64 i = find(s, v);
    if (i >= 0) { replace_key(s, i, v); } else { add(s, v); }
}
public extern "C" void quasar_CFSetRemoveValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_SET, "CFSetRemoveValue");
    remove(s, v);
}
public extern "C" void quasar_CFSetRemoveAllValues(u64 s) {
    check_mutable(s, base.TYPE_SET, "CFSetRemoveAllValues");
    remove_all(s);
}

// ---- CFBag ---------------------------------------------------------------------------------

// The number of occurrences of every value.
public i64 total(u64 s) {
    i64 n = count(s);
    i64 t = 0;
    for (i64 i = 0; i < n; i++) t = t + base.int64(occurrences(s, i));
    return t;
}

public extern "C" u64 quasar_CFBagGetTypeID() { return base.TYPE_BAG; }
public extern "C" u64 quasar_CFBagCreate(u64 alloc, u64 vs, i64 n, u64 cb) {
    if (n < 0 || (vs == 0 && n > 0)) return 0;
    return create(base.TYPE_BAG, vs, n, cb, false);
}
public extern "C" u64 quasar_CFBagCreateMutable(u64 alloc, i64 capacity, u64 cb) { return create(base.TYPE_BAG, 0, 0, cb, true); }
public extern "C" u64 quasar_CFBagCreateCopy(u64 alloc, u64 s) {
    check(s, base.TYPE_BAG, "CFBagCreateCopy");
    return copy(s, false);
}
public extern "C" u64 quasar_CFBagCreateMutableCopy(u64 alloc, i64 capacity, u64 s) {
    check(s, base.TYPE_BAG, "CFBagCreateMutableCopy");
    return copy(s, true);
}
public extern "C" i64 quasar_CFBagGetCount(u64 s) {
    check(s, base.TYPE_BAG, "CFBagGetCount");
    return total(s);
}
public extern "C" i64 quasar_CFBagGetCountOfValue(u64 s, u64 v) {
    check(s, base.TYPE_BAG, "CFBagGetCountOfValue");
    i64 i = find(s, v);
    return i < 0 ? 0 : base.int64(occurrences(s, i));
}
public extern "C" bool quasar_CFBagContainsValue(u64 s, u64 v) {
    check(s, base.TYPE_BAG, "CFBagContainsValue");
    return find(s, v) >= 0;
}
public extern "C" u64 quasar_CFBagGetValue(u64 s, u64 v) {
    check(s, base.TYPE_BAG, "CFBagGetValue");
    i64 i = find(s, v);
    return i < 0 ? 0 : value_at(s, i);
}
public extern "C" bool quasar_CFBagGetValueIfPresent(u64 s, u64 v, u64 out) {
    check(s, base.TYPE_BAG, "CFBagGetValueIfPresent");
    i64 i = find(s, v);
    if (i < 0) return false;
    if (out != 0) base.store64(out, value_at(s, i));
    return true;
}
public extern "C" void quasar_CFBagGetValues(u64 s, u64 out) {
    check(s, base.TYPE_BAG, "CFBagGetValues");
    i64 n = count(s);
    u64 k = 0;
    for (i64 i = 0; i < n; i++) {
        for (u64 j = 0; j < occurrences(s, i); j++) {
            base.store64(out + k * 8, value_at(s, i));
            k++;
        }
    }
}
public extern "C" void quasar_CFBagApplyFunction(u64 s, u64 applier, u64 context) {
    check(s, base.TYPE_BAG, "CFBagApplyFunction");
    i64 n = count(s);
    for (i64 i = 0; i < n && i < count(s); i++) {
        u64 c = occurrences(s, i);
        for (u64 j = 0; j < c; j++) u64 ignored = base.call2(applier, value_at(s, i), context);
    }
}
public extern "C" void quasar_CFBagAddValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_BAG, "CFBagAddValue");
    add(s, v);
}
public extern "C" void quasar_CFBagReplaceValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_BAG, "CFBagReplaceValue");
    i64 i = find(s, v);
    if (i >= 0) replace_key(s, i, v);
}
public extern "C" void quasar_CFBagSetValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_BAG, "CFBagSetValue");
    i64 i = find(s, v);
    if (i >= 0) { replace_key(s, i, v); } else { add(s, v); }
}
public extern "C" void quasar_CFBagRemoveValue(u64 s, u64 v) {
    check_mutable(s, base.TYPE_BAG, "CFBagRemoveValue");
    remove(s, v);
}
public extern "C" void quasar_CFBagRemoveAllValues(u64 s) {
    check_mutable(s, base.TYPE_BAG, "CFBagRemoveAllValues");
    remove_all(s);
}

// ---- registered operations -----------------------------------------------------------------

public extern "C" bool quasar_cf_set_equal_op(u64 a, u64 b) {
    i64 n = count(a);
    if (n != count(b)) return false;
    bool bag = base.type_of(a) == base.TYPE_BAG;
    for (i64 i = 0; i < n; i++) {
        i64 j = find(b, value_at(a, i));
        if (j < 0) return false;
        if (bag && occurrences(a, i) != occurrences(b, j)) return false;
    }
    return true;
}

public extern "C" u64 quasar_cf_set_hash_op(u64 s) { return u64(count(s)); }

// NSSet's description, "{(\n    a,\n    b\n)}"; a bag adds each value's
// number of occurrences, "a [2]". Element order is the set's own.
public extern "C" u64 quasar_cf_set_describe_op(u64 s) {
    bool bag = base.type_of(s) == base.TYPE_BAG;
    i64 n = count(s);
    buf.Buf b = buf.make();
    buf.text(&mut b, "{(");
    for (i64 i = 0; i < n; i++) {
        buf.text(&mut b, i == 0 ? "\n    " : ",\n    ");
        array.element_text(value_at(s, i), dictionary.key_cb(s, 3), &mut b);
        if (bag) {
            buf.text(&mut b, " [");
            buf.unsigned(&mut b, occurrences(s, i));
            buf.byte(&mut b, ']');
        }
    }
    buf.text(&mut b, n > 0 ? "\n)}" : ")}");
    u64 r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return r;
}

public void init() {
    u64 fin = base.fn_addr(dictionary.quasar_cf_dictionary_finalize);
    u64 eq = base.fn_addr(quasar_cf_set_equal_op);
    u64 h = base.fn_addr(quasar_cf_set_hash_op);
    u64 d = base.fn_addr(quasar_cf_set_describe_op);
    base.register(base.TYPE_SET, "CFSet", fin, eq, h, d);
    base.register(base.TYPE_BAG, "CFBag", fin, eq, h, d);
}

// ---- exports ---------------------------------------------------------------------------------

public constexpr u32 COUNT = 38;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFSetGetTypeID";
        case 1: return "_CFSetCreate";
        case 2: return "_CFSetCreateMutable";
        case 3: return "_CFSetCreateCopy";
        case 4: return "_CFSetCreateMutableCopy";
        case 5: return "_CFSetGetCount";
        case 6: return "_CFSetGetCountOfValue";
        case 7: return "_CFSetContainsValue";
        case 8: return "_CFSetGetValue";
        case 9: return "_CFSetGetValueIfPresent";
        case 10: return "_CFSetGetValues";
        case 11: return "_CFSetApplyFunction";
        case 12: return "_CFSetAddValue";
        case 13: return "_CFSetReplaceValue";
        case 14: return "_CFSetSetValue";
        case 15: return "_CFSetRemoveValue";
        case 16: return "_CFSetRemoveAllValues";
        case 17: return "_CFBagGetTypeID";
        case 18: return "_CFBagCreate";
        case 19: return "_CFBagCreateMutable";
        case 20: return "_CFBagCreateCopy";
        case 21: return "_CFBagCreateMutableCopy";
        case 22: return "_CFBagGetCount";
        case 23: return "_CFBagGetCountOfValue";
        case 24: return "_CFBagContainsValue";
        case 25: return "_CFBagGetValue";
        case 26: return "_CFBagGetValueIfPresent";
        case 27: return "_CFBagGetValues";
        case 28: return "_CFBagApplyFunction";
        case 29: return "_CFBagAddValue";
        case 30: return "_CFBagReplaceValue";
        case 31: return "_CFBagSetValue";
        case 32: return "_CFBagRemoveValue";
        case 33: return "_CFBagRemoveAllValues";
        case 34: return "_kCFTypeSetCallBacks";
        case 35: return "_kCFCopyStringSetCallBacks";
        case 36: return "_kCFTypeBagCallBacks";
        case 37: return "_kCFCopyStringBagCallBacks";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFSetGetTypeID);
        case 1: return base.fn_addr(quasar_CFSetCreate);
        case 2: return base.fn_addr(quasar_CFSetCreateMutable);
        case 3: return base.fn_addr(quasar_CFSetCreateCopy);
        case 4: return base.fn_addr(quasar_CFSetCreateMutableCopy);
        case 5: return base.fn_addr(quasar_CFSetGetCount);
        case 6: return base.fn_addr(quasar_CFSetGetCountOfValue);
        case 7: return base.fn_addr(quasar_CFSetContainsValue);
        case 8: return base.fn_addr(quasar_CFSetGetValue);
        case 9: return base.fn_addr(quasar_CFSetGetValueIfPresent);
        case 10: return base.fn_addr(quasar_CFSetGetValues);
        case 11: return base.fn_addr(quasar_CFSetApplyFunction);
        case 12: return base.fn_addr(quasar_CFSetAddValue);
        case 13: return base.fn_addr(quasar_CFSetReplaceValue);
        case 14: return base.fn_addr(quasar_CFSetSetValue);
        case 15: return base.fn_addr(quasar_CFSetRemoveValue);
        case 16: return base.fn_addr(quasar_CFSetRemoveAllValues);
        case 17: return base.fn_addr(quasar_CFBagGetTypeID);
        case 18: return base.fn_addr(quasar_CFBagCreate);
        case 19: return base.fn_addr(quasar_CFBagCreateMutable);
        case 20: return base.fn_addr(quasar_CFBagCreateCopy);
        case 21: return base.fn_addr(quasar_CFBagCreateMutableCopy);
        case 22: return base.fn_addr(quasar_CFBagGetCount);
        case 23: return base.fn_addr(quasar_CFBagGetCountOfValue);
        case 24: return base.fn_addr(quasar_CFBagContainsValue);
        case 25: return base.fn_addr(quasar_CFBagGetValue);
        case 26: return base.fn_addr(quasar_CFBagGetValueIfPresent);
        case 27: return base.fn_addr(quasar_CFBagGetValues);
        case 28: return base.fn_addr(quasar_CFBagApplyFunction);
        case 29: return base.fn_addr(quasar_CFBagAddValue);
        case 30: return base.fn_addr(quasar_CFBagReplaceValue);
        case 31: return base.fn_addr(quasar_CFBagSetValue);
        case 32: return base.fn_addr(quasar_CFBagRemoveValue);
        case 33: return base.fn_addr(quasar_CFBagRemoveAllValues);
        case 34: return object.key_callbacks();
        case 35: return object.copy_key_callbacks();
        case 36: return object.key_callbacks();
        case 37: return object.copy_key_callbacks();
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
