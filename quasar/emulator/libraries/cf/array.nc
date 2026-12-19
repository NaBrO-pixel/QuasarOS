// emulator.libraries.cf.array: CFArray (docs/FRAMEWORKS.md §3).
//
// Layout: header, values (malloc'd u64s), count, capacity, then a copy of
// the callbacks the array was created with {version, retain, release,
// copyDescription, equal} (all 0 for NULL callbacks). The callbacks may
// be guest functions; they are called directly, as glibc's qsort calls a
// guest comparator. CFArraySortValues is a stable merge sort.
//
// The description is Foundation's property-list style, "(\n    a,\n
// b\n)", with strings quoted when they contain characters other than
// letters, digits, '_', '.', '$' and '/', so NSLog("%@", array) prints
// what a Foundation program prints for simple values; details such as
// escapes inside quoted strings may differ.
@mode(controlled) module emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

constexpr usize SIZE = 80;

public u64 items(u64 a) { return base.load64(a + 16); }
public i64 count(u64 a) { return base.int64(base.load64(a + 24)); }
public u64 value(u64 a, i64 i) { return base.load64(items(a) + u64(i) * 8); }
u64 cb(u64 a, usize k) { return base.load64(a + 40 + u64(k) * 8); }

public bool is_array(u64 a) { return base.type_of(a) == base.TYPE_ARRAY; }

void check(u64 a, str what) {
    if (!is_array(a)) base.fatal_in(what, "the argument is not a CFArray");
}

void check_mutable(u64 a, str what) {
    check(a, what);
    if ((base.flags(a) & base.MUTABLE) == 0) base.fatal_in(what, "the array is not mutable");
}

void check_range(u64 a, string.Range r, str what) {
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > count(a)) base.fatal_in(what, "range out of bounds");
}

void check_index(u64 a, i64 i, i64 limit, str what) {
    if (i < 0 || i >= limit) base.fatal_in(what, "index out of bounds");
}

// A new empty array with a copy of the callbacks at callbacks (or none).
public u64 make(u64 callbacks, bool mutable) {
    u64 a = base.create(base.TYPE_ARRAY, SIZE, mutable ? base.MUTABLE : 0);
    if (callbacks != 0) {
        for (usize k = 0; k < 5; k++) base.store64(a + 40 + u64(k) * 8, base.load64(callbacks + u64(k) * 8));
    }
    return a;
}

void reserve(u64 a, i64 more) {
    i64 cap = base.int64(base.load64(a + 32));
    i64 need = count(a) + more;
    if (need <= cap) return;
    i64 c = cap < 8 ? 8 : cap;
    while (c < need) c = c * 2;
    base.store64(a + 16, base.mem_grow(items(a), usize(c) * 8));
    base.store64(a + 32, u64(c));
}

u64 retain_value(u64 a, u64 v) {
    u64 r = cb(a, 1);
    if (r == 0) return v;
    return base.call2(r, 0, v);
}

void release_value(u64 a, u64 v) {
    u64 r = cb(a, 2);
    if (r != 0) u64 ignored = base.call2(r, 0, v);
}

bool equal_values(u64 a, u64 x, u64 y) {
    if (x == y) return true;
    u64 e = cb(a, 4);
    if (e == 0) return false;
    return base.boolean(base.call2(e, x, y));
}

public void insert(u64 a, i64 i, u64 v) {
    reserve(a, 1);
    i64 n = count(a);
    i64 k = n;
    while (k > i) {
        base.store64(items(a) + u64(k) * 8, value(a, k - 1));
        k--;
    }
    base.store64(items(a) + u64(i) * 8, retain_value(a, v));
    base.store64(a + 24, u64(n + 1));
}

public void append(u64 a, u64 v) { insert(a, count(a), v); }

void remove(u64 a, i64 i) {
    release_value(a, value(a, i));
    i64 n = count(a);
    for (i64 k = i; k + 1 < n; k++) base.store64(items(a) + u64(k) * 8, value(a, k + 1));
    base.store64(a + 24, u64(n - 1));
}

// ---- the C interface ------------------------------------------------------------------

public extern "C" u64 quasar_CFArrayGetTypeID() { return base.TYPE_ARRAY; }

public extern "C" u64 quasar_CFArrayCreate(u64 alloc, u64 values, i64 n, u64 callbacks) {
    if (n < 0 || (values == 0 && n > 0)) return 0;
    u64 a = make(callbacks, false);
    reserve(a, n);
    for (i64 i = 0; i < n; i++) append(a, base.load64(values + u64(i) * 8));
    return a;
}

u64 copy_of(u64 src, bool mutable) {
    u64 a = base.create(base.TYPE_ARRAY, SIZE, mutable ? base.MUTABLE : 0);
    for (usize k = 0; k < 5; k++) base.store64(a + 40 + u64(k) * 8, cb(src, k));
    i64 n = count(src);
    reserve(a, n);
    for (i64 i = 0; i < n; i++) append(a, value(src, i));
    return a;
}

public extern "C" u64 quasar_CFArrayCreateCopy(u64 alloc, u64 src) {
    check(src, "CFArrayCreateCopy");
    return copy_of(src, false);
}

public extern "C" u64 quasar_CFArrayCreateMutable(u64 alloc, i64 capacity, u64 callbacks) { return make(callbacks, true); }

public extern "C" u64 quasar_CFArrayCreateMutableCopy(u64 alloc, i64 capacity, u64 src) {
    check(src, "CFArrayCreateMutableCopy");
    return copy_of(src, true);
}

public extern "C" i64 quasar_CFArrayGetCount(u64 a) {
    check(a, "CFArrayGetCount");
    return count(a);
}

public extern "C" u64 quasar_CFArrayGetValueAtIndex(u64 a, i64 i) {
    check(a, "CFArrayGetValueAtIndex");
    check_index(a, i, count(a), "CFArrayGetValueAtIndex");
    return value(a, i);
}

public extern "C" void quasar_CFArrayGetValues(u64 a, string.Range r, u64 out) {
    check(a, "CFArrayGetValues");
    check_range(a, r, "CFArrayGetValues");
    for (i64 i = 0; i < r.len; i++) base.store64(out + u64(i) * 8, value(a, r.loc + i));
}

public extern "C" bool quasar_CFArrayContainsValue(u64 a, string.Range r, u64 v) {
    check(a, "CFArrayContainsValue");
    check_range(a, r, "CFArrayContainsValue");
    for (i64 i = r.loc; i < r.loc + r.len; i++) {
        if (equal_values(a, value(a, i), v)) return true;
    }
    return false;
}

public extern "C" i64 quasar_CFArrayGetFirstIndexOfValue(u64 a, string.Range r, u64 v) {
    check(a, "CFArrayGetFirstIndexOfValue");
    check_range(a, r, "CFArrayGetFirstIndexOfValue");
    for (i64 i = r.loc; i < r.loc + r.len; i++) {
        if (equal_values(a, value(a, i), v)) return i;
    }
    return -1;
}

public extern "C" i64 quasar_CFArrayGetLastIndexOfValue(u64 a, string.Range r, u64 v) {
    check(a, "CFArrayGetLastIndexOfValue");
    check_range(a, r, "CFArrayGetLastIndexOfValue");
    i64 i = r.loc + r.len - 1;
    while (i >= r.loc) {
        if (equal_values(a, value(a, i), v)) return i;
        i--;
    }
    return -1;
}

public extern "C" i64 quasar_CFArrayGetCountOfValue(u64 a, string.Range r, u64 v) {
    check(a, "CFArrayGetCountOfValue");
    check_range(a, r, "CFArrayGetCountOfValue");
    i64 n = 0;
    for (i64 i = r.loc; i < r.loc + r.len; i++) {
        if (equal_values(a, value(a, i), v)) n++;
    }
    return n;
}

public extern "C" void quasar_CFArrayAppendValue(u64 a, u64 v) {
    check_mutable(a, "CFArrayAppendValue");
    append(a, v);
}

public extern "C" void quasar_CFArrayInsertValueAtIndex(u64 a, i64 i, u64 v) {
    check_mutable(a, "CFArrayInsertValueAtIndex");
    check_index(a, i, count(a) + 1, "CFArrayInsertValueAtIndex");
    insert(a, i, v);
}

public extern "C" void quasar_CFArraySetValueAtIndex(u64 a, i64 i, u64 v) {
    check_mutable(a, "CFArraySetValueAtIndex");
    check_index(a, i, count(a) + 1, "CFArraySetValueAtIndex");
    if (i == count(a)) {
        append(a, v);
        return;
    }
    u64 old = value(a, i);
    base.store64(items(a) + u64(i) * 8, retain_value(a, v));
    release_value(a, old);
}

public extern "C" void quasar_CFArrayRemoveValueAtIndex(u64 a, i64 i) {
    check_mutable(a, "CFArrayRemoveValueAtIndex");
    check_index(a, i, count(a), "CFArrayRemoveValueAtIndex");
    remove(a, i);
}

public extern "C" void quasar_CFArrayRemoveAllValues(u64 a) {
    check_mutable(a, "CFArrayRemoveAllValues");
    i64 n = count(a);
    for (i64 i = 0; i < n; i++) release_value(a, value(a, i));
    base.store64(a + 24, 0);
}

public extern "C" void quasar_CFArrayExchangeValuesAtIndices(u64 a, i64 i, i64 j) {
    check_mutable(a, "CFArrayExchangeValuesAtIndices");
    check_index(a, i, count(a), "CFArrayExchangeValuesAtIndices");
    check_index(a, j, count(a), "CFArrayExchangeValuesAtIndices");
    u64 t = value(a, i);
    base.store64(items(a) + u64(i) * 8, value(a, j));
    base.store64(items(a) + u64(j) * 8, t);
}

public extern "C" void quasar_CFArrayAppendArray(u64 a, u64 other, string.Range r) {
    check_mutable(a, "CFArrayAppendArray");
    check(other, "CFArrayAppendArray");
    check_range(other, r, "CFArrayAppendArray");
    for (i64 i = r.loc; i < r.loc + r.len; i++) append(a, value(other, i));
}

public extern "C" void quasar_CFArrayApplyFunction(u64 a, string.Range r, u64 applier, u64 context) {
    check(a, "CFArrayApplyFunction");
    check_range(a, r, "CFArrayApplyFunction");
    for (i64 i = r.loc; i < r.loc + r.len; i++) u64 ignored = base.call2(applier, value(a, i), context);
}

// Stable merge sort of values [lo, hi) with the guest's comparator
// (returning a CFComparisonResult: < 0, 0, > 0), using tmp.
void merge_sort(u64 v, u64 tmp, i64 lo, i64 hi, u64 cmp, u64 context) {
    if (hi - lo < 2) return;
    i64 mid = lo + (hi - lo) / 2;
    merge_sort(v, tmp, lo, mid, cmp, context);
    merge_sort(v, tmp, mid, hi, cmp, context);
    i64 i = lo;
    i64 j = mid;
    i64 k = lo;
    while (i < mid && j < hi) {
        u64 x = base.load64(v + u64(i) * 8);
        u64 y = base.load64(v + u64(j) * 8);
        if (base.int64(base.call3(cmp, y, x, context)) < 0) {
            base.store64(tmp + u64(k) * 8, y);
            j++;
        } else {
            base.store64(tmp + u64(k) * 8, x);
            i++;
        }
        k++;
    }
    while (i < mid) { base.store64(tmp + u64(k) * 8, base.load64(v + u64(i) * 8)); i++; k++; }
    while (j < hi) { base.store64(tmp + u64(k) * 8, base.load64(v + u64(j) * 8)); j++; k++; }
    for (i64 m = lo; m < hi; m++) base.store64(v + u64(m) * 8, base.load64(tmp + u64(m) * 8));
}

public extern "C" void quasar_CFArraySortValues(u64 a, string.Range r, u64 cmp, u64 context) {
    check_mutable(a, "CFArraySortValues");
    check_range(a, r, "CFArraySortValues");
    if (cmp == 0) base.fatal_in("CFArraySortValues", "NULL comparator");
    u64 tmp = base.mem_alloc(usize(count(a)) * 8 + 8);
    merge_sort(items(a), tmp, r.loc, r.loc + r.len, cmp, context);
    base.mem_free(tmp);
}

// ---- strings and arrays -----------------------------------------------------------------

public extern "C" u64 quasar_CFStringCreateArrayBySeparatingStrings(u64 alloc, u64 s, u64 sep) {
    string.check(s, "CFStringCreateArrayBySeparatingStrings");
    string.check(sep, "CFStringCreateArrayBySeparatingStrings");
    u64 a = make(object.array_callbacks(), false);
    i64 n = string.length(s);
    i64 start = 0;
    while (true) {
        string.Range r = string.find(s, sep, start, n - start, 0);
        i64 end = r.loc < 0 ? n : r.loc;
        u64 part = substring(s, start, end - start);
        append(a, part);
        object.release(part);
        if (r.loc < 0) break;
        start = r.loc + r.len;
    }
    return a;
}

u64 substring(u64 s, i64 loc, i64 len) {
    u64 tmp = base.mem_alloc(usize(len) * 2 + 2);
    for (i64 i = 0; i < len; i++) base.store16(tmp + u64(i) * 2, string.at(s, loc + i));
    u64 o = string.from_units(tmp, len);
    base.mem_free(tmp);
    return o;
}

public extern "C" u64 quasar_CFStringCreateByCombiningStrings(u64 alloc, u64 a, u64 sep) {
    check(a, "CFStringCreateByCombiningStrings");
    string.check(sep, "CFStringCreateByCombiningStrings");
    u64 m = string.empty_mutable();
    i64 n = count(a);
    for (i64 i = 0; i < n; i++) {
        if (i > 0) string.append(m, sep);
        string.append(m, value(a, i));
    }
    u64 s = string.from_units(string.chars(m), string.length(m));
    object.release(m);
    return s;
}

// ---- descriptions ------------------------------------------------------------------------

bool plain(u8 c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
           c == '_' || c == '.' || c == '$' || c == '/';
}

// Appends the description of value v inside a collection: by its
// copyDescription callback (or "<0x...>" without one), strings quoted when
// needed, and lines after the first indented by four spaces.
public void element_text(u64 v, u64 copy_description, buf.Buf& b) {
    if (copy_description == 0) {
        buf.text(b, "<0x");
        buf.hex(b, v);
        buf.byte(b, '>');
        return;
    }
    u64 d = base.call1(copy_description, v);
    buf.Buf t = buf.make();
    if (d != 0) string.utf8(d, &mut t);
    bool quote = false;
    if (string.is_string(v)) {
        quote = t.len == 0;
        for (usize i = 0; i < t.len; i++) {
            if (!plain(base.load8(t.p + u64(i)))) quote = true;
        }
    }
    if (quote) buf.byte(b, '"');
    for (usize i = 0; i < t.len; i++) {
        u8 c = base.load8(t.p + u64(i));
        if (quote && (c == '"' || c == '\\')) buf.byte(b, '\\');
        buf.byte(b, c);
        if (c == '\n' && !quote) buf.text(b, "    ");
    }
    if (quote) buf.byte(b, '"');
    buf.release(&mut t);
    if (d != 0) object.release(d);
}

public extern "C" u64 quasar_cf_array_describe_op(u64 a) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "(\n");
    i64 n = count(a);
    for (i64 i = 0; i < n; i++) {
        buf.text(&mut b, "    ");
        element_text(value(a, i), cb(a, 3), &mut b);
        if (i + 1 < n) buf.byte(&mut b, ',');
        buf.byte(&mut b, '\n');
    }
    buf.byte(&mut b, ')');
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}

public extern "C" void quasar_cf_array_finalize(u64 a) {
    i64 n = count(a);
    for (i64 i = 0; i < n; i++) release_value(a, value(a, i));
    base.mem_free(items(a));
}

public extern "C" bool quasar_cf_array_equal_op(u64 a, u64 b) {
    i64 n = count(a);
    if (n != count(b)) return false;
    for (i64 i = 0; i < n; i++) {
        if (!equal_values(a, value(a, i), value(b, i))) return false;
    }
    return true;
}

public extern "C" u64 quasar_cf_array_hash_op(u64 a) { return u64(count(a)); }

public void init() {
    base.register(base.TYPE_ARRAY, "CFArray", base.fn_addr(quasar_cf_array_finalize), base.fn_addr(quasar_cf_array_equal_op),
                  base.fn_addr(quasar_cf_array_hash_op), base.fn_addr(quasar_cf_array_describe_op));
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 23;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFArrayGetTypeID";
        case 1: return "_CFArrayCreate";
        case 2: return "_CFArrayCreateCopy";
        case 3: return "_CFArrayCreateMutable";
        case 4: return "_CFArrayCreateMutableCopy";
        case 5: return "_CFArrayGetCount";
        case 6: return "_CFArrayGetValueAtIndex";
        case 7: return "_CFArrayGetValues";
        case 8: return "_CFArrayContainsValue";
        case 9: return "_CFArrayGetFirstIndexOfValue";
        case 10: return "_CFArrayGetLastIndexOfValue";
        case 11: return "_CFArrayGetCountOfValue";
        case 12: return "_CFArrayAppendValue";
        case 13: return "_CFArrayInsertValueAtIndex";
        case 14: return "_CFArraySetValueAtIndex";
        case 15: return "_CFArrayRemoveValueAtIndex";
        case 16: return "_CFArrayRemoveAllValues";
        case 17: return "_CFArrayExchangeValuesAtIndices";
        case 18: return "_CFArrayAppendArray";
        case 19: return "_CFArrayApplyFunction";
        case 20: return "_CFArraySortValues";
        case 21: return "_CFStringCreateArrayBySeparatingStrings";
        case 22: return "_CFStringCreateByCombiningStrings";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFArrayGetTypeID);
        case 1: return base.fn_addr(quasar_CFArrayCreate);
        case 2: return base.fn_addr(quasar_CFArrayCreateCopy);
        case 3: return base.fn_addr(quasar_CFArrayCreateMutable);
        case 4: return base.fn_addr(quasar_CFArrayCreateMutableCopy);
        case 5: return base.fn_addr(quasar_CFArrayGetCount);
        case 6: return base.fn_addr(quasar_CFArrayGetValueAtIndex);
        case 7: return base.fn_addr(quasar_CFArrayGetValues);
        case 8: return base.fn_addr(quasar_CFArrayContainsValue);
        case 9: return base.fn_addr(quasar_CFArrayGetFirstIndexOfValue);
        case 10: return base.fn_addr(quasar_CFArrayGetLastIndexOfValue);
        case 11: return base.fn_addr(quasar_CFArrayGetCountOfValue);
        case 12: return base.fn_addr(quasar_CFArrayAppendValue);
        case 13: return base.fn_addr(quasar_CFArrayInsertValueAtIndex);
        case 14: return base.fn_addr(quasar_CFArraySetValueAtIndex);
        case 15: return base.fn_addr(quasar_CFArrayRemoveValueAtIndex);
        case 16: return base.fn_addr(quasar_CFArrayRemoveAllValues);
        case 17: return base.fn_addr(quasar_CFArrayExchangeValuesAtIndices);
        case 18: return base.fn_addr(quasar_CFArrayAppendArray);
        case 19: return base.fn_addr(quasar_CFArrayApplyFunction);
        case 20: return base.fn_addr(quasar_CFArraySortValues);
        case 21: return base.fn_addr(quasar_CFStringCreateArrayBySeparatingStrings);
        case 22: return base.fn_addr(quasar_CFStringCreateByCombiningStrings);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
