// emulator.objc.fcollect: NSArray, NSMutableArray, NSDictionary,
// NSMutableDictionary and NSEnumerator over CFArray and CFDictionary
// (docs/OBJC_RUNTIME.md §7, milestone O5), with fast enumeration (for
// ... in) and the block-based enumeration and sorting methods.
//
// __NSCFArray and __NSCFDictionary are CFArray's and CFDictionary's slots,
// subclasses of the mutable classes, as on macOS. Arrays use
// kCFTypeArrayCallBacks; dictionaries copy string keys and retain other
// keys and the values (kCFCopyStringDictionaryKeyCallBacks), as
// NSDictionary copies its keys. Inserting nil, an index out of bounds and
// mutating an immutable collection raise Foundation's exceptions.
//
// A program's own subclass of NSDictionary or NSMutableDictionary (the
// class-cluster subclassing Apple documents: the subclass supplies count,
// objectForKey: and keyEnumerator, and for a mutable one setObject:forKey:
// and removeObjectForKey:, usually over a dictionary it keeps) is a plain
// object, not a CF dictionary: the abstract classes' initializers return
// it unchanged, the other methods it inherits work through its primitive
// methods (reading ones over a CF snapshot of it made with keyEnumerator
// and objectForKey:), and a primitive it does not override raises
// NSInvalidArgumentException naming it. CF functions are not given such an
// object's contents (planned: docs/FOUNDATION.md), and neither is property
// list serialization except of the receiver of -writeToFile:atomically:
// and the -writeToURL: methods.
//
// Fast enumeration hands out the objects in batches copied into the
// caller's buffer. A mutable collection's mutation word is its count, so
// adding or removing during for ... in calls objc_enumerationMutation,
// which raises NSGenericException; replacing an object without changing
// the count is not detected.
@mode(controlled) module emulator.objc.fcollect;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fstring;
import emulator.objc.nsobject;

public constexpr u64 NOT_FOUND = 0x7fffffffffffffff;

// ---- helpers ------------------------------------------------------------------------------

public u64 empty_array(bool mutable) {
    if (mutable) return array.quasar_CFArrayCreateMutable(0, 0, object.array_callbacks());
    return array.quasar_CFArrayCreate(0, 0, 0, object.array_callbacks());
}
u64 empty_dictionary(bool mutable) {
    if (mutable) return dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.copy_key_callbacks(), object.value_callbacks());
    return dictionary.quasar_CFDictionaryCreate(0, 0, 0, 0, object.copy_key_callbacks(), object.value_callbacks());
}
public bool mutable(u64 o) { return (base.flags(o) & base.MUTABLE) != 0; }
bool array_class_mutable(u64 c) {
    u64 m = fbase.cls(fbase.NSMUTABLEARRAY);
    return c == m || classes.superclass(c) == m;
}
bool dict_class_mutable(u64 c) {
    u64 m = fbase.cls(fbase.NSMUTABLEDICTIONARY);
    return c == m || classes.superclass(c) == m;
}
bool placeholder_mutable(u64 o, u32 id) { return fbase.placeholder(o) && fbase.kind_of(o, fbase.cls(id)); }

// ---- subclasses of the dictionary classes ---------------------------------------------------

// Whether o is an instance of a program's own subclass of NSDictionary
// (allocated, not a CF dictionary, and not of the abstract classes).
public bool foreign_dictionary(u64 o) {
    if (o == 0 || base.type_of(o) != 0) return false;
    u64 c = classes.isa(o);
    if (c == fbase.cls(fbase.NSDICTIONARY) || c == fbase.cls(fbase.NSMUTABLEDICTIONARY)) return false;
    return fbase.kind_of(o, fbase.cls(fbase.NSDICTIONARY));
}
// A CF dictionary (autoreleased) holding subclass instance d's contents,
// read through its keyEnumerator and objectForKey:.
u64 snapshot(u64 d) {
    u64 r = empty_dictionary(true);
    u64 en = dispatch.send0(d, fbase.sel("keyEnumerator"));
    u64 next = fbase.sel("nextObject");
    u64 get = fbase.sel("objectForKey:");
    while (en != 0) {
        u64 k = dispatch.send0(en, next);
        if (k == 0) break;
        u64 v = dispatch.send1(d, get, k);
        if (v != 0) dictionary.quasar_CFDictionarySetValue(r, k, v);
    }
    return fbase.ar(r);
}
// d itself when it is a CF dictionary; a snapshot of a subclass instance.
public u64 view(u64 d) { return foreign_dictionary(d) ? snapshot(d) : d; }

// A primitive method that subclass instance o does not override.
void abstract(u64 o, str method) {
    buf.Buf t = buf.make();
    buf.text(&mut t, "*** -[");
    buf.text(&mut t, fbase.class_name(o));
    buf.text(&mut t, " ");
    buf.text(&mut t, method);
    buf.text(&mut t, "]: method only defined for abstract class; a subclass of NSDictionary must override it");
    fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(t.p, t.len));
}

public void raise_text(u32 name, str a, u64 n1, str b, u64 n2, str c) {
    buf.Buf t = buf.make();
    buf.text(&mut t, a);
    buf.unsigned(&mut t, n1);
    buf.text(&mut t, b);
    buf.unsigned(&mut t, n2);
    buf.text(&mut t, c);
    fbase.raise_cf(name, string.from_ascii(t.p, t.len));
}

public void need_mutable(u64 o, str what) {
    if (!mutable(o)) {
        u64 m = string.empty_mutable();
        string.append_str(m, "Attempt to mutate immutable object with ");
        string.append_str(m, what);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
}

public void need_index(u64 a, u64 i, str what) {
    u64 n = u64(array.count(a));
    if (i < n) return;
    buf.Buf t = buf.make();
    buf.text(&mut t, "*** -[__NSCFArray ");
    buf.text(&mut t, what);
    buf.text(&mut t, "]: index ");
    buf.unsigned(&mut t, i);
    if (n == 0) {
        buf.text(&mut t, " beyond bounds for empty array");
    } else {
        buf.text(&mut t, " beyond bounds [0 .. ");
        buf.unsigned(&mut t, n - 1);
        buf.byte(&mut t, ']');
    }
    fbase.raise_cf(fbase.RANGE, string.from_ascii(t.p, t.len));
}

void need_object(u64 o, str what) {
    if (o == 0) {
        u64 m = string.empty_mutable();
        string.append_str(m, "*** -[__NSCFArray ");
        string.append_str(m, what);
        string.append_str(m, "]: object cannot be nil");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
    }
}

// A new array (+1) of n objects at p, none nil.
public u64 array_of(bool m, u64 p, u64 n) {
    for (u64 i = 0; i < n; i++) {
        if (base.load64(p + i * 8) == 0) {
            raise_text(fbase.INVALID_ARGUMENT, "*** -[__NSPlaceholderArray initWithObjects:count:]: attempt to insert nil object from objects[", i, "]", 0, "");
        }
    }
    if (m) {
        u64 a = empty_array(true);
        for (u64 i = 0; i < n; i++) array.quasar_CFArrayAppendValue(a, base.load64(p + i * 8));
        return a;
    }
    return array.quasar_CFArrayCreate(0, p, base.int64(n), object.array_callbacks());
}

// ---- NSArray --------------------------------------------------------------------------------

extern "C" u64 quasar_NSArray_array(u64 c, u64 cmd) { return fbase.ar(empty_array(array_class_mutable(c))); }
extern "C" u64 quasar_NSArray_arrayWithObject(u64 c, u64 cmd, u64 o) {
    u64 p = o;
    unsafe { return fbase.ar(array_of(array_class_mutable(c), u64(addr(&mut p)), 1)); }
}
extern "C" u64 quasar_NSArray_arrayWithObjectsCount(u64 c, u64 cmd, u64 p, u64 n) { return fbase.ar(array_of(array_class_mutable(c), p, n)); }
extern "C" u64 quasar_NSArray_arrayWithArray(u64 c, u64 cmd, u64 a) {
    if (a == 0) return fbase.ar(empty_array(array_class_mutable(c)));
    return fbase.ar(array_of(array_class_mutable(c), array.items(a), u64(array.count(a))));
}
extern "C" u64 quasar_NSMutableArray_arrayWithCapacity(u64 c, u64 cmd, u64 n) { return fbase.ar(empty_array(true)); }

extern "C" u64 quasar_NSArray_init(u64 o, u64 cmd) {
    bool m = placeholder_mutable(o, fbase.NSMUTABLEARRAY);
    fbase.drop(o);
    return empty_array(m);
}
extern "C" u64 quasar_NSArray_initWithObjectsCount(u64 o, u64 cmd, u64 p, u64 n) {
    bool m = placeholder_mutable(o, fbase.NSMUTABLEARRAY);
    fbase.drop(o);
    return array_of(m, p, n);
}
extern "C" u64 quasar_NSArray_initWithArray(u64 o, u64 cmd, u64 a) {
    bool m = placeholder_mutable(o, fbase.NSMUTABLEARRAY);
    fbase.drop(o);
    if (a == 0) return empty_array(m);
    return array_of(m, array.items(a), u64(array.count(a)));
}
extern "C" u64 quasar_NSMutableArray_initWithCapacity(u64 o, u64 cmd, u64 n) {
    fbase.drop(o);
    return empty_array(true);
}

// The va_list forms of +arrayWithObjects: and -initWithObjects: (nil
// ends the list).
public u64 list_of(bool m, u64 first, u64 va) {
    u64 a = empty_array(true);
    u64 o = first;
    while (o != 0) {
        array.quasar_CFArrayAppendValue(a, o);
        o = fbase.va_next(va);
    }
    if (m) return a;
    u64 r = array.quasar_CFArrayCreateCopy(0, a);
    object.release(a);
    return r;
}
public extern "C" u64 quasar_NSArray_arrayWithObjectsv(u64 c, u64 cmd, u64 first, u64 va) { return fbase.ar(list_of(array_class_mutable(c), first, va)); }
public extern "C" u64 quasar_NSArray_initWithObjectsv(u64 o, u64 cmd, u64 first, u64 va) {
    bool m = placeholder_mutable(o, fbase.NSMUTABLEARRAY);
    fbase.drop(o);
    return list_of(m, first, va);
}

extern "C" u64 quasar_NSArray_count(u64 a, u64 cmd) { return u64(array.count(a)); }
extern "C" u64 quasar_NSArray_objectAtIndex(u64 a, u64 cmd, u64 i) {
    need_index(a, i, "objectAtIndex:");
    return array.value(a, base.int64(i));
}
extern "C" u64 quasar_NSArray_objectAtIndexedSubscript(u64 a, u64 cmd, u64 i) {
    need_index(a, i, "objectAtIndexedSubscript:");
    return array.value(a, base.int64(i));
}
extern "C" u64 quasar_NSArray_firstObject(u64 a, u64 cmd) { return array.count(a) == 0 ? 0 : array.value(a, 0); }
extern "C" u64 quasar_NSArray_lastObject(u64 a, u64 cmd) {
    i64 n = array.count(a);
    return n == 0 ? 0 : array.value(a, n - 1);
}
extern "C" u8 quasar_NSArray_containsObject(u64 a, u64 cmd, u64 o) {
    if (o == 0) return 0;
    return array.quasar_CFArrayContainsValue(a, string.Range{.loc = 0, .len = array.count(a)}, o) ? 1 : 0;
}
extern "C" u64 quasar_NSArray_indexOfObject(u64 a, u64 cmd, u64 o) {
    if (o == 0) return NOT_FOUND;
    i64 i = array.quasar_CFArrayGetFirstIndexOfValue(a, string.Range{.loc = 0, .len = array.count(a)}, o);
    return i < 0 ? NOT_FOUND : u64(i);
}
// The first index of o itself (pointer identity, not isEqual:).
extern "C" u64 quasar_NSArray_indexOfObjectIdenticalTo(u64 a, u64 cmd, u64 o) {
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) {
        if (array.value(a, i) == o) return u64(i);
    }
    return NOT_FOUND;
}
extern "C" u64 quasar_NSArray_arrayByAddingObject(u64 a, u64 cmd, u64 o) {
    need_object(o, "arrayByAddingObject:");
    u64 m = array.quasar_CFArrayCreateMutableCopy(0, 0, a);
    array.quasar_CFArrayAppendValue(m, o);
    u64 r = array.quasar_CFArrayCreateCopy(0, m);
    object.release(m);
    return fbase.ar(r);
}
extern "C" u64 quasar_NSArray_componentsJoinedByString(u64 a, u64 cmd, u64 sep) {
    u64 m = string.empty_mutable();
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) {
        if (i > 0 && sep != 0) string.append(m, sep);
        u64 v = array.value(a, i);
        if (string.is_string(v)) {
            string.append(m, v);
        } else {
            u64 d = object.describe(v);
            string.append(m, d);
            object.release(d);
        }
    }
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return fbase.ar(r);
}
extern "C" u8 quasar_NSArray_isEqualToArray(u64 a, u64 cmd, u64 o) { return o != 0 && object.equal(a, o) ? 1 : 0; }
extern "C" u64 quasar_NSArray_copy(u64 a, u64 cmd) { return array.quasar_CFArrayCreateCopy(0, a); }
extern "C" u64 quasar_NSArray_copyWithZone(u64 a, u64 cmd, u64 z) { return array.quasar_CFArrayCreateCopy(0, a); }
extern "C" u64 quasar_NSArray_mutableCopy(u64 a, u64 cmd) { return array.quasar_CFArrayCreateMutableCopy(0, 0, a); }
extern "C" u64 quasar_NSArray_mutableCopyWithZone(u64 a, u64 cmd, u64 z) { return array.quasar_CFArrayCreateMutableCopy(0, 0, a); }

// Blocks: invoke is the word at +16 of a block literal.
public u64 invoke(u64 block) { return classes.rd(block + 16); }

extern "C" void quasar_NSArray_enumerateObjectsUsingBlock(u64 a, u64 cmd, u64 block) {
    i64 n = array.count(a);
    for (i64 i = 0; i < n && i < array.count(a); i++) {
        u8 stop = 0;
        unsafe { u64 r = dispatch.call4(invoke(block), block, array.value(a, i), u64(i), u64(addr(&mut stop))); }
        if (stop != 0) break;
    }
}

extern "C" i64 quasar_fnd_compare_selector(u64 x, u64 y, u64 sel) { return base.int64(dispatch.send1(x, sel, y)); }
extern "C" i64 quasar_fnd_compare_block(u64 x, u64 y, u64 block) { return base.int64(base.call3(invoke(block), block, x, y)); }

u64 sorted(u64 a, u64 cmp, u64 ctx) {
    u64 m = array.quasar_CFArrayCreateMutableCopy(0, 0, a);
    array.quasar_CFArraySortValues(m, string.Range{.loc = 0, .len = array.count(m)}, cmp, ctx);
    u64 r = array.quasar_CFArrayCreateCopy(0, m);
    object.release(m);
    return fbase.ar(r);
}
extern "C" u64 quasar_NSArray_sortedArrayUsingSelector(u64 a, u64 cmd, u64 sel) { return sorted(a, base.fn_addr(quasar_fnd_compare_selector), sel); }
extern "C" u64 quasar_NSArray_sortedArrayUsingComparator(u64 a, u64 cmd, u64 block) { return sorted(a, base.fn_addr(quasar_fnd_compare_block), block); }

// ---- NSMutableArray -----------------------------------------------------------------------

extern "C" void quasar_NSMutableArray_addObject(u64 a, u64 cmd, u64 o) {
    need_mutable(a, "addObject:");
    need_object(o, "insertObject:atIndex:");
    array.quasar_CFArrayAppendValue(a, o);
}
extern "C" void quasar_NSMutableArray_insertObject(u64 a, u64 cmd, u64 o, u64 i) {
    need_mutable(a, "insertObject:atIndex:");
    need_object(o, "insertObject:atIndex:");
    if (i > u64(array.count(a))) need_index(a, i, "insertObject:atIndex:");
    array.quasar_CFArrayInsertValueAtIndex(a, base.int64(i), o);
}
extern "C" void quasar_NSMutableArray_removeObjectAtIndex(u64 a, u64 cmd, u64 i) {
    need_mutable(a, "removeObjectAtIndex:");
    need_index(a, i, "removeObjectAtIndex:");
    array.quasar_CFArrayRemoveValueAtIndex(a, base.int64(i));
}
extern "C" void quasar_NSMutableArray_removeLastObject(u64 a, u64 cmd) {
    need_mutable(a, "removeLastObject");
    i64 n = array.count(a);
    if (n > 0) array.quasar_CFArrayRemoveValueAtIndex(a, n - 1);
}
extern "C" void quasar_NSMutableArray_removeAllObjects(u64 a, u64 cmd) {
    need_mutable(a, "removeAllObjects");
    array.quasar_CFArrayRemoveAllValues(a);
}
extern "C" void quasar_NSMutableArray_removeObject(u64 a, u64 cmd, u64 o) {
    need_mutable(a, "removeObject:");
    if (o == 0) return;
    i64 i = array.count(a) - 1;
    while (i >= 0) {
        if (object.equal(array.value(a, i), o)) array.quasar_CFArrayRemoveValueAtIndex(a, i);
        i--;
    }
}
// Removes every occurrence of o itself (pointer identity).
extern "C" void quasar_NSMutableArray_removeObjectIdenticalTo(u64 a, u64 cmd, u64 o) {
    need_mutable(a, "removeObjectIdenticalTo:");
    if (o == 0) return;
    i64 i = array.count(a) - 1;
    while (i >= 0) {
        if (array.value(a, i) == o) array.quasar_CFArrayRemoveValueAtIndex(a, i);
        i--;
    }
}
extern "C" void quasar_NSMutableArray_replaceObjectAtIndex(u64 a, u64 cmd, u64 i, u64 o) {
    need_mutable(a, "replaceObjectAtIndex:withObject:");
    need_object(o, "replaceObjectAtIndex:withObject:");
    need_index(a, i, "replaceObjectAtIndex:withObject:");
    array.quasar_CFArraySetValueAtIndex(a, base.int64(i), o);
}
// a[i] = o: replaces, or appends when i is the count.
extern "C" void quasar_NSMutableArray_setObjectAtIndexedSubscript(u64 a, u64 cmd, u64 o, u64 i) {
    need_mutable(a, "setObject:atIndexedSubscript:");
    need_object(o, "setObject:atIndexedSubscript:");
    if (i == u64(array.count(a))) {
        array.quasar_CFArrayAppendValue(a, o);
        return;
    }
    need_index(a, i, "setObject:atIndexedSubscript:");
    array.quasar_CFArraySetValueAtIndex(a, base.int64(i), o);
}
extern "C" void quasar_NSMutableArray_addObjectsFromArray(u64 a, u64 cmd, u64 o) {
    need_mutable(a, "addObjectsFromArray:");
    if (o == 0) return;
    array.quasar_CFArrayAppendArray(a, o, string.Range{.loc = 0, .len = array.count(o)});
}
extern "C" void quasar_NSMutableArray_exchange(u64 a, u64 cmd, u64 i, u64 j) {
    need_mutable(a, "exchangeObjectAtIndex:withObjectAtIndex:");
    need_index(a, i, "exchangeObjectAtIndex:withObjectAtIndex:");
    need_index(a, j, "exchangeObjectAtIndex:withObjectAtIndex:");
    array.quasar_CFArrayExchangeValuesAtIndices(a, base.int64(i), base.int64(j));
}
extern "C" void quasar_NSMutableArray_sortUsingSelector(u64 a, u64 cmd, u64 sel) {
    need_mutable(a, "sortUsingSelector:");
    array.quasar_CFArraySortValues(a, string.Range{.loc = 0, .len = array.count(a)}, base.fn_addr(quasar_fnd_compare_selector), sel);
}
extern "C" void quasar_NSMutableArray_sortUsingComparator(u64 a, u64 cmd, u64 block) {
    need_mutable(a, "sortUsingComparator:");
    array.quasar_CFArraySortValues(a, string.Range{.loc = 0, .len = array.count(a)}, base.fn_addr(quasar_fnd_compare_block), block);
}

// ---- fast enumeration ---------------------------------------------------------------------

// state: {state, itemsPtr, mutationsPtr, extra[5]}. Up to len objects from
// index state->state, copied into buf.
public u64 enumerate(u64 st, u64 bufp, u64 len, u64 items, u64 n, u64 mutation_word) {
    u64 i = base.load64(st);
    if (i == 0) base.store64(st + 16, mutation_word != 0 ? mutation_word : st + 24);
    u64 k = 0;
    while (i < n && k < len) {
        base.store64(bufp + k * 8, base.load64(items + i * 8));
        i++;
        k++;
    }
    base.store64(st, i);
    base.store64(st + 8, bufp);
    return k;
}
extern "C" u64 quasar_NSArray_countByEnumerating(u64 a, u64 cmd, u64 st, u64 bufp, u64 len) {
    return enumerate(st, bufp, len, array.items(a), u64(array.count(a)), mutable(a) ? a + 24 : 0);
}
extern "C" u64 quasar_NSDictionary_countByEnumerating(u64 dd, u64 cmd, u64 st, u64 bufp, u64 len) {
    u64 d = view(dd);
    if (d != dd) return enumerate(st, bufp, len, dictionary.keys(d), u64(dictionary.count(d)), 0);
    return enumerate(st, bufp, len, dictionary.keys(d), u64(dictionary.count(d)), mutable(d) ? d + 40 : 0);
}

// objc_enumerationMutation: a collection changed during for ... in.
public extern "C" void quasar_objc_enumerationMutation(u64 o) {
    buf.Buf t = buf.make();
    buf.text(&mut t, "*** Collection <");
    buf.text(&mut t, fbase.class_name(o));
    buf.text(&mut t, ": 0x");
    buf.hex(&mut t, o);
    buf.text(&mut t, "> was mutated while being enumerated.");
    fbase.raise_cf(fbase.GENERIC, string.from_ascii(t.p, t.len));
}

// ---- NSEnumerator -------------------------------------------------------------------------

// An enumerator: isa, an array (retained), the next index.
public u64 enumerator_of(u64 a) {
    u64 e = nsobject.create(fbase.cls(fbase.NSENUMERATOR), 0);
    classes.wr(e + 8, a);
    classes.wr(e + 16, 0);
    return fbase.ar(e);
}
extern "C" u64 quasar_NSEnumerator_nextObject(u64 e, u64 cmd) {
    u64 a = classes.rd(e + 8);
    u64 i = classes.rd(e + 16);
    if (a == 0 || i >= u64(array.count(a))) return 0;
    classes.wr(e + 16, i + 1);
    return array.value(a, base.int64(i));
}
extern "C" u64 quasar_NSEnumerator_allObjects(u64 e, u64 cmd) {
    u64 a = classes.rd(e + 8);
    u64 i = classes.rd(e + 16);
    u64 n = a == 0 ? 0 : u64(array.count(a));
    classes.wr(e + 16, n);
    if (i >= n) return fbase.ar(empty_array(false));
    return fbase.ar(array_of(false, array.items(a) + i * 8, n - i));
}
extern "C" u64 quasar_NSEnumerator_countByEnumerating(u64 e, u64 cmd, u64 st, u64 bufp, u64 len) {
    u64 k = 0;
    while (k < len) {
        u64 o = quasar_NSEnumerator_nextObject(e, cmd);
        if (o == 0) break;
        base.store64(bufp + k * 8, o);
        k++;
    }
    base.store64(st, base.load64(st) + k);
    base.store64(st + 8, bufp);
    base.store64(st + 16, st + 24);
    return k;
}
extern "C" void quasar_NSEnumerator_dealloc(u64 e, u64 cmd) {
    u64 a = classes.rd(e + 8);
    if (a != 0) object.release(a);
    nsobject.dispose(e);
}
extern "C" u64 quasar_NSArray_objectEnumerator(u64 a, u64 cmd) { return enumerator_of(array.quasar_CFArrayCreateCopy(0, a)); }
extern "C" u64 quasar_NSArray_reverseObjectEnumerator(u64 a, u64 cmd) {
    u64 m = empty_array(true);
    i64 i = array.count(a) - 1;
    while (i >= 0) {
        array.quasar_CFArrayAppendValue(m, array.value(a, i));
        i--;
    }
    return enumerator_of(m);
}

// ---- NSDictionary -------------------------------------------------------------------------

u64 dictionary_of(bool m, u64 vs, u64 ks, u64 n) {
    for (u64 i = 0; i < n; i++) {
        if (base.load64(vs + i * 8) == 0) {
            raise_text(fbase.INVALID_ARGUMENT, "*** -[__NSPlaceholderDictionary initWithObjects:forKeys:count:]: attempt to insert nil object from objects[", i, "]", 0, "");
        }
        if (base.load64(ks + i * 8) == 0) {
            raise_text(fbase.INVALID_ARGUMENT, "*** -[__NSPlaceholderDictionary initWithObjects:forKeys:count:]: attempt to insert nil key from keys[", i, "]", 0, "");
        }
    }
    u64 d = empty_dictionary(true);
    for (u64 i = 0; i < n; i++) dictionary.quasar_CFDictionarySetValue(d, base.load64(ks + i * 8), base.load64(vs + i * 8));
    if (m) return d;
    u64 r = dictionary.quasar_CFDictionaryCreateCopy(0, d);
    object.release(d);
    return r;
}

extern "C" u64 quasar_NSDictionary_dictionary(u64 c, u64 cmd) { return fbase.ar(empty_dictionary(dict_class_mutable(c))); }
extern "C" u64 quasar_NSDictionary_dictionaryWithObjectForKey(u64 c, u64 cmd, u64 v, u64 k) {
    u64 vv = v;
    u64 kk = k;
    unsafe { return fbase.ar(dictionary_of(dict_class_mutable(c), u64(addr(&mut vv)), u64(addr(&mut kk)), 1)); }
}
extern "C" u64 quasar_NSDictionary_dictionaryWithObjectsForKeysCount(u64 c, u64 cmd, u64 vs, u64 ks, u64 n) {
    return fbase.ar(dictionary_of(dict_class_mutable(c), vs, ks, n));
}
extern "C" u64 quasar_NSDictionary_dictionaryWithDictionary(u64 c, u64 cmd, u64 d) {
    if (d == 0) return fbase.ar(empty_dictionary(dict_class_mutable(c)));
    return fbase.ar(dictionary_of(dict_class_mutable(c), dictionary.vals(d), dictionary.keys(d), u64(dictionary.count(d))));
}
extern "C" u64 quasar_NSMutableDictionary_dictionaryWithCapacity(u64 c, u64 cmd, u64 n) { return fbase.ar(empty_dictionary(true)); }
extern "C" u64 quasar_NSDictionary_init(u64 o, u64 cmd) {
    if (foreign_dictionary(o)) return o;
    bool m = placeholder_mutable(o, fbase.NSMUTABLEDICTIONARY);
    fbase.drop(o);
    return empty_dictionary(m);
}
extern "C" u64 quasar_NSDictionary_initWithObjectsForKeysCount(u64 o, u64 cmd, u64 vs, u64 ks, u64 n) {
    if (foreign_dictionary(o)) {
        u64 set = fbase.sel("setObject:forKey:");
        for (u64 i = 0; i < n; i++) u64 x = dispatch.send2(o, set, base.load64(vs + i * 8), base.load64(ks + i * 8));
        return o;
    }
    bool m = placeholder_mutable(o, fbase.NSMUTABLEDICTIONARY);
    fbase.drop(o);
    return dictionary_of(m, vs, ks, n);
}

// +dictionaryWithObjectsAndKeys: (value, key, ..., nil).
public extern "C" u64 quasar_NSDictionary_dictionaryWithObjectsAndKeysv(u64 c, u64 cmd, u64 first, u64 va) {
    u64 d = empty_dictionary(true);
    u64 v = first;
    while (v != 0) {
        u64 k = fbase.va_next(va);
        if (k == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSDictionary dictionaryWithObjectsAndKeys:]: second object of each pair must be non-nil.");
        dictionary.quasar_CFDictionarySetValue(d, k, v);
        v = fbase.va_next(va);
    }
    if (dict_class_mutable(c)) return fbase.ar(d);
    u64 r = dictionary.quasar_CFDictionaryCreateCopy(0, d);
    object.release(d);
    return fbase.ar(r);
}

extern "C" u64 quasar_NSDictionary_count(u64 d, u64 cmd) {
    if (foreign_dictionary(d)) abstract(d, "count");
    return u64(dictionary.count(d));
}
extern "C" u64 quasar_NSDictionary_objectForKeyedSubscript(u64 d, u64 cmd, u64 k) {
    if (foreign_dictionary(d)) return dispatch.send1(d, fbase.sel("objectForKey:"), k);
    if (k == 0) return 0;
    return dictionary.quasar_CFDictionaryGetValue(d, k);
}
extern "C" u64 quasar_NSDictionary_description(u64 d, u64 cmd) { return fbase.quasar_NSCF_description(view(d), cmd); }
extern "C" u64 quasar_NSDictionary_objectForKey(u64 d, u64 cmd, u64 k) {
    if (foreign_dictionary(d)) abstract(d, "objectForKey:");
    if (k == 0) return 0;
    return dictionary.quasar_CFDictionaryGetValue(d, k);
}
extern "C" u64 quasar_NSDictionary_allKeys(u64 dd, u64 cmd) {
    u64 d = view(dd);
    return fbase.ar(array_of(false, dictionary.keys(d), u64(dictionary.count(d)))); }
extern "C" u64 quasar_NSDictionary_allValues(u64 dd, u64 cmd) {
    u64 d = view(dd);
    return fbase.ar(array_of(false, dictionary.vals(d), u64(dictionary.count(d))));
}
extern "C" u64 quasar_NSDictionary_keyEnumerator(u64 d, u64 cmd) {
    if (foreign_dictionary(d)) abstract(d, "keyEnumerator");
    return enumerator_of(array_of(false, dictionary.keys(d), u64(dictionary.count(d)))); }
extern "C" u64 quasar_NSDictionary_objectEnumerator(u64 dd, u64 cmd) {
    u64 d = view(dd);
    return enumerator_of(array_of(false, dictionary.vals(d), u64(dictionary.count(d)))); }
extern "C" u8 quasar_NSDictionary_isEqualToDictionary(u64 d, u64 cmd, u64 o) { return o != 0 && object.equal(view(d), view(o)) ? 1 : 0; }
extern "C" void quasar_NSDictionary_enumerateKeysAndObjects(u64 dd, u64 cmd, u64 block) {
    u64 d = view(dd);
    i64 n = dictionary.count(d);
    for (i64 i = 0; i < n && i < dictionary.count(d); i++) {
        u8 stop = 0;
        unsafe { u64 r = dispatch.call4(invoke(block), block, dictionary.key_at(d, i), dictionary.value_at(d, i), u64(addr(&mut stop))); }
        if (stop != 0) break;
    }
}
extern "C" u64 quasar_NSDictionary_copy(u64 d, u64 cmd) { return dictionary.quasar_CFDictionaryCreateCopy(0, view(d)); }
extern "C" u64 quasar_NSDictionary_copyWithZone(u64 d, u64 cmd, u64 z) { return dictionary.quasar_CFDictionaryCreateCopy(0, view(d)); }
extern "C" u64 quasar_NSDictionary_mutableCopy(u64 d, u64 cmd) { return dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, view(d)); }
extern "C" u64 quasar_NSDictionary_mutableCopyWithZone(u64 d, u64 cmd, u64 z) { return dictionary.quasar_CFDictionaryCreateMutableCopy(0, 0, view(d)); }

extern "C" void quasar_NSMutableDictionary_setObjectForKey(u64 d, u64 cmd, u64 v, u64 k) {
    if (foreign_dictionary(d)) abstract(d, "setObject:forKey:");
    need_mutable(d, "setObject:forKey:");
    if (k == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[__NSCFDictionary setObject:forKey:]: key cannot be nil");
    if (v == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[__NSCFDictionary setObject:forKey:]: object cannot be nil");
    dictionary.quasar_CFDictionarySetValue(d, k, v);
}
// d[k] = v: nil removes the key.
extern "C" void quasar_NSMutableDictionary_setObjectForKeyedSubscript(u64 d, u64 cmd, u64 v, u64 k) {
    if (foreign_dictionary(d)) {
        if (k == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSMutableDictionary setObject:forKeyedSubscript:]: key cannot be nil");
        if (v == 0) {
            u64 x = dispatch.send1(d, fbase.sel("removeObjectForKey:"), k);
        } else {
            u64 x = dispatch.send2(d, fbase.sel("setObject:forKey:"), v, k);
        }
        return;
    }
    need_mutable(d, "setObject:forKeyedSubscript:");
    if (k == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[__NSCFDictionary setObject:forKeyedSubscript:]: key cannot be nil");
    if (v == 0) {
        dictionary.quasar_CFDictionaryRemoveValue(d, k);
    } else {
        dictionary.quasar_CFDictionarySetValue(d, k, v);
    }
}
extern "C" void quasar_NSMutableDictionary_removeObjectForKey(u64 d, u64 cmd, u64 k) {
    if (foreign_dictionary(d)) abstract(d, "removeObjectForKey:");
    need_mutable(d, "removeObjectForKey:");
    if (k != 0) dictionary.quasar_CFDictionaryRemoveValue(d, k);
}
extern "C" void quasar_NSMutableDictionary_removeAllObjects(u64 d, u64 cmd) {
    if (foreign_dictionary(d)) {
        u64 s = snapshot(d);
        i64 n = dictionary.count(s);
        for (i64 i = 0; i < n; i++) u64 x = dispatch.send1(d, fbase.sel("removeObjectForKey:"), dictionary.key_at(s, i));
        return;
    }
    need_mutable(d, "removeAllObjects");
    dictionary.quasar_CFDictionaryRemoveAllValues(d);
}
extern "C" void quasar_NSMutableDictionary_addEntriesFromDictionary(u64 d, u64 cmd, u64 oo) {
    if (oo == 0) {
        if (!foreign_dictionary(d)) need_mutable(d, "addEntriesFromDictionary:");
        return;
    }
    u64 o = view(oo);
    if (foreign_dictionary(d)) {
        i64 c = dictionary.count(o);
        for (i64 i = 0; i < c; i++) u64 x = dispatch.send2(d, fbase.sel("setObject:forKey:"), dictionary.value_at(o, i), dictionary.key_at(o, i));
        return;
    }
    need_mutable(d, "addEntriesFromDictionary:");
    i64 n = dictionary.count(o);
    for (i64 i = 0; i < n; i++) dictionary.quasar_CFDictionarySetValue(d, dictionary.key_at(o, i), dictionary.value_at(o, i));
}

// For -[NSString componentsSeparatedByString:].
extern "C" u64 quasar_fnd_split(u64 s, u64 sep) { return array.quasar_CFStringCreateArrayBySeparatingStrings(0, s, sep); }

// ---- installing ---------------------------------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    fstring.set_split(base.fn_addr(quasar_fnd_split));
    u64 na = fbase.define("NSArray", root, 0, 8);
    u64 ma = fbase.define("NSMutableArray", na, 0, 8);
    u64 cfa = fbase.define("__NSCFArray", ma, base.class_word(base.TYPE_ARRAY), 8);
    fbase.set_cls(fbase.NSARRAY, na);
    fbase.set_cls(fbase.NSMUTABLEARRAY, ma);
    fbase.set_cls(fbase.NSCFARRAY, cfa);
    fbase.bridged(cfa);
    fbase.cm(na, "array", "@16@0:8", base.fn_addr(quasar_NSArray_array));
    fbase.cm(na, "arrayWithObject:", "@24@0:8@16", base.fn_addr(quasar_NSArray_arrayWithObject));
    fbase.cm(na, "arrayWithObjects:count:", "@32@0:8r^@16Q24", base.fn_addr(quasar_NSArray_arrayWithObjectsCount));
    fbase.cm(na, "arrayWithArray:", "@24@0:8@16", base.fn_addr(quasar_NSArray_arrayWithArray));
    fbase.cm(ma, "arrayWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableArray_arrayWithCapacity));
    fbase.im(na, "init", "@16@0:8", base.fn_addr(quasar_NSArray_init));
    fbase.im(na, "initWithObjects:count:", "@32@0:8r^@16Q24", base.fn_addr(quasar_NSArray_initWithObjectsCount));
    fbase.im(na, "initWithArray:", "@24@0:8@16", base.fn_addr(quasar_NSArray_initWithArray));
    fbase.im(ma, "initWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableArray_initWithCapacity));
    fbase.im(na, "count", "Q16@0:8", base.fn_addr(quasar_NSArray_count));
    fbase.im(na, "objectAtIndex:", "@24@0:8Q16", base.fn_addr(quasar_NSArray_objectAtIndex));
    fbase.im(na, "objectAtIndexedSubscript:", "@24@0:8Q16", base.fn_addr(quasar_NSArray_objectAtIndexedSubscript));
    fbase.im(na, "firstObject", "@16@0:8", base.fn_addr(quasar_NSArray_firstObject));
    fbase.im(na, "lastObject", "@16@0:8", base.fn_addr(quasar_NSArray_lastObject));
    fbase.im(na, "containsObject:", "c24@0:8@16", base.fn_addr(quasar_NSArray_containsObject));
    fbase.im(na, "indexOfObject:", "Q24@0:8@16", base.fn_addr(quasar_NSArray_indexOfObject));
    fbase.im(na, "indexOfObjectIdenticalTo:", "Q24@0:8@16", base.fn_addr(quasar_NSArray_indexOfObjectIdenticalTo));
    fbase.im(na, "arrayByAddingObject:", "@24@0:8@16", base.fn_addr(quasar_NSArray_arrayByAddingObject));
    fbase.im(na, "componentsJoinedByString:", "@24@0:8@16", base.fn_addr(quasar_NSArray_componentsJoinedByString));
    fbase.im(na, "isEqualToArray:", "c24@0:8@16", base.fn_addr(quasar_NSArray_isEqualToArray));
    fbase.im(na, "copy", "@16@0:8", base.fn_addr(quasar_NSArray_copy));
    fbase.im(na, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSArray_copyWithZone));
    fbase.im(na, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSArray_mutableCopy));
    fbase.im(na, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSArray_mutableCopyWithZone));
    fbase.im(na, "enumerateObjectsUsingBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSArray_enumerateObjectsUsingBlock));
    fbase.im(na, "sortedArrayUsingSelector:", "@24@0:8:16", base.fn_addr(quasar_NSArray_sortedArrayUsingSelector));
    fbase.im(na, "sortedArrayUsingComparator:", "@24@0:8@?16", base.fn_addr(quasar_NSArray_sortedArrayUsingComparator));
    fbase.im(na, "countByEnumeratingWithState:objects:count:", "Q40@0:8^v16^@24Q32", base.fn_addr(quasar_NSArray_countByEnumerating));
    fbase.im(na, "objectEnumerator", "@16@0:8", base.fn_addr(quasar_NSArray_objectEnumerator));
    fbase.im(na, "reverseObjectEnumerator", "@16@0:8", base.fn_addr(quasar_NSArray_reverseObjectEnumerator));
    fbase.im(ma, "addObject:", "v24@0:8@16", base.fn_addr(quasar_NSMutableArray_addObject));
    fbase.im(ma, "insertObject:atIndex:", "v32@0:8@16Q24", base.fn_addr(quasar_NSMutableArray_insertObject));
    fbase.im(ma, "removeObjectAtIndex:", "v24@0:8Q16", base.fn_addr(quasar_NSMutableArray_removeObjectAtIndex));
    fbase.im(ma, "removeLastObject", "v16@0:8", base.fn_addr(quasar_NSMutableArray_removeLastObject));
    fbase.im(ma, "removeAllObjects", "v16@0:8", base.fn_addr(quasar_NSMutableArray_removeAllObjects));
    fbase.im(ma, "removeObject:", "v24@0:8@16", base.fn_addr(quasar_NSMutableArray_removeObject));
    fbase.im(ma, "removeObjectIdenticalTo:", "v24@0:8@16", base.fn_addr(quasar_NSMutableArray_removeObjectIdenticalTo));
    fbase.im(ma, "replaceObjectAtIndex:withObject:", "v32@0:8Q16@24", base.fn_addr(quasar_NSMutableArray_replaceObjectAtIndex));
    fbase.im(ma, "setObject:atIndexedSubscript:", "v32@0:8@16Q24", base.fn_addr(quasar_NSMutableArray_setObjectAtIndexedSubscript));
    fbase.im(ma, "addObjectsFromArray:", "v24@0:8@16", base.fn_addr(quasar_NSMutableArray_addObjectsFromArray));
    fbase.im(ma, "exchangeObjectAtIndex:withObjectAtIndex:", "v32@0:8Q16Q24", base.fn_addr(quasar_NSMutableArray_exchange));
    fbase.im(ma, "sortUsingSelector:", "v24@0:8:16", base.fn_addr(quasar_NSMutableArray_sortUsingSelector));
    fbase.im(ma, "sortUsingComparator:", "v24@0:8@?16", base.fn_addr(quasar_NSMutableArray_sortUsingComparator));

    u64 en = fbase.define("NSEnumerator", root, 0, 24);
    fbase.set_cls(fbase.NSENUMERATOR, en);
    fbase.im(en, "nextObject", "@16@0:8", base.fn_addr(quasar_NSEnumerator_nextObject));
    fbase.im(en, "allObjects", "@16@0:8", base.fn_addr(quasar_NSEnumerator_allObjects));
    fbase.im(en, "countByEnumeratingWithState:objects:count:", "Q40@0:8^v16^@24Q32", base.fn_addr(quasar_NSEnumerator_countByEnumerating));
    fbase.im(en, "dealloc", "v16@0:8", base.fn_addr(quasar_NSEnumerator_dealloc));

    u64 nd = fbase.define("NSDictionary", root, 0, 8);
    u64 md = fbase.define("NSMutableDictionary", nd, 0, 8);
    u64 cfd = fbase.define("__NSCFDictionary", md, base.class_word(base.TYPE_DICTIONARY), 8);
    fbase.set_cls(fbase.NSDICTIONARY, nd);
    fbase.set_cls(fbase.NSMUTABLEDICTIONARY, md);
    fbase.set_cls(fbase.NSCFDICTIONARY, cfd);
    fbase.bridged(cfd);
    fbase.cm(nd, "dictionary", "@16@0:8", base.fn_addr(quasar_NSDictionary_dictionary));
    fbase.cm(nd, "dictionaryWithObject:forKey:", "@32@0:8@16@24", base.fn_addr(quasar_NSDictionary_dictionaryWithObjectForKey));
    fbase.cm(nd, "dictionaryWithObjects:forKeys:count:", "@40@0:8r^@16r^@24Q32", base.fn_addr(quasar_NSDictionary_dictionaryWithObjectsForKeysCount));
    fbase.cm(nd, "dictionaryWithDictionary:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_dictionaryWithDictionary));
    fbase.cm(md, "dictionaryWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableDictionary_dictionaryWithCapacity));
    fbase.im(nd, "init", "@16@0:8", base.fn_addr(quasar_NSDictionary_init));
    fbase.im(nd, "initWithObjects:forKeys:count:", "@40@0:8r^@16r^@24Q32", base.fn_addr(quasar_NSDictionary_initWithObjectsForKeysCount));
    fbase.im(nd, "count", "Q16@0:8", base.fn_addr(quasar_NSDictionary_count));
    fbase.im(nd, "objectForKey:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_objectForKey));
    fbase.im(nd, "objectForKeyedSubscript:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_objectForKeyedSubscript));
    fbase.im(nd, "description", "@16@0:8", base.fn_addr(quasar_NSDictionary_description));
    fbase.im(nd, "allKeys", "@16@0:8", base.fn_addr(quasar_NSDictionary_allKeys));
    fbase.im(nd, "allValues", "@16@0:8", base.fn_addr(quasar_NSDictionary_allValues));
    fbase.im(nd, "keyEnumerator", "@16@0:8", base.fn_addr(quasar_NSDictionary_keyEnumerator));
    fbase.im(nd, "objectEnumerator", "@16@0:8", base.fn_addr(quasar_NSDictionary_objectEnumerator));
    fbase.im(nd, "isEqualToDictionary:", "c24@0:8@16", base.fn_addr(quasar_NSDictionary_isEqualToDictionary));
    fbase.im(nd, "enumerateKeysAndObjectsUsingBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSDictionary_enumerateKeysAndObjects));
    fbase.im(nd, "countByEnumeratingWithState:objects:count:", "Q40@0:8^v16^@24Q32", base.fn_addr(quasar_NSDictionary_countByEnumerating));
    fbase.im(nd, "copy", "@16@0:8", base.fn_addr(quasar_NSDictionary_copy));
    fbase.im(nd, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSDictionary_copyWithZone));
    fbase.im(nd, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSDictionary_mutableCopy));
    fbase.im(nd, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSDictionary_mutableCopyWithZone));
    fbase.im(md, "setObject:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_NSMutableDictionary_setObjectForKey));
    fbase.im(md, "setObject:forKeyedSubscript:", "v32@0:8@16@24", base.fn_addr(quasar_NSMutableDictionary_setObjectForKeyedSubscript));
    fbase.im(md, "removeObjectForKey:", "v24@0:8@16", base.fn_addr(quasar_NSMutableDictionary_removeObjectForKey));
    fbase.im(md, "removeAllObjects", "v16@0:8", base.fn_addr(quasar_NSMutableDictionary_removeAllObjects));
    fbase.im(md, "addEntriesFromDictionary:", "v24@0:8@16", base.fn_addr(quasar_NSMutableDictionary_addEntriesFromDictionary));
}
