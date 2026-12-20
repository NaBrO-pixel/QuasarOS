// emulator.objc.fset: NSSet, NSMutableSet, NSCountedSet, NSOrderedSet,
// NSMutableOrderedSet, NSIndexSet and NSMutableIndexSet
// (docs/FOUNDATION.md F1), and NSArray's index-set methods.
//
// - NSSet and NSMutableSet are toll-free bridged with CFSet: __NSCFSet is
//   CFSet's class slot, a subclass of NSMutableSet. Elements are retained
//   (kCFTypeSetCallBacks), compared with -isEqual: and -hash.
// - NSCountedSet's instances are CFBags (__NSCFBag, CFBag's slot, a
//   subclass of NSCountedSet). -count is the number of distinct objects,
//   as NSSet's; -countForObject: the occurrences of one. On macOS
//   NSCountedSet is not bridged with CFBag; in Quasar it is, which a
//   program can only see by passing one to CFBag's functions.
// - NSOrderedSet keeps an array (the order) and a set (membership); both
//   are CF objects held in the instance. Adding an object that is already
//   present does nothing, as documented; replacing an element by an object
//   present at another index does nothing either (Quasar's choice: the
//   documentation does not say).
// - NSIndexSet keeps sorted, disjoint, non-adjacent ranges. Indexes run
//   from 0 to NSNotFound - 1; NSNotFound itself, or a range reaching it,
//   raises NSInvalidArgumentException (NSRangeException for removal).
// - Descriptions: NSSet's "{(\n    a,\n    b\n)}" (CF's describe
//   operation, libraries/cf/set.nc); NSIndexSet's
//   "<NSIndexSet: 0x...>[number of indexes: 3 (in 2 ranges), indexes: (1-2 5)]".
//   Element order and the exact text are not documented by Apple.
@mode(controlled) module emulator.objc.fset;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.set;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fcollect;
import emulator.objc.nsobject;

constexpr u64 NOT_FOUND = 0x7fffffffffffffff;

// ---- NSSet, NSMutableSet, NSCountedSet ------------------------------------------------------

// Whether class c is k or a subclass of it.
bool subclass_of(u64 c, u64 k) {
    u64 x = c;
    u32 guard = 0;
    while (x != 0 && guard < 64) {
        if (x == k) return true;
        x = classes.superclass(x);
        guard++;
    }
    return false;
}

// What a class makes: 0 an immutable set, 1 a mutable set, 2 a bag.
u32 kind_of_class(u64 c) {
    u64 cs = fbase.cls(fbase.NSCOUNTEDSET);
    u64 ms = fbase.cls(fbase.NSMUTABLESET);
    u64 k = c;
    u32 guard = 0;
    while (k != 0 && guard < 64) {
        if (k == cs) return 2;
        if (k == ms) return 1;
        k = classes.superclass(k);
        guard++;
    }
    return 0;
}
// The same for a placeholder from +alloc.
u32 kind_of_placeholder(u64 o) {
    u32 k = kind_of_class(classes.isa(o));
    fbase.drop(o);
    return k;
}

u64 empty_of(u32 kind) {
    if (kind == 2) return set.create(base.TYPE_BAG, 0, 0, object.key_callbacks(), true);
    return set.create(base.TYPE_SET, 0, 0, object.key_callbacks(), kind == 1);
}

void need_member(u64 o, str what) {
    if (o != 0) return;
    u64 m = string.empty_mutable();
    string.append_str(m, "*** -[__NSCFSet ");
    string.append_str(m, what);
    string.append_str(m, "]: attempt to insert nil");
    fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
}

// A collection of kind from n objects at p (nil raises).
u64 set_of(u32 kind, u64 p, u64 n) {
    for (u64 i = 0; i < n; i++) {
        if (base.load64(p + i * 8) == 0) {
            fcollect.raise_text(fbase.INVALID_ARGUMENT, "*** -[__NSPlaceholderSet initWithObjects:count:]: attempt to insert nil object from objects[", i, "]", 0, "");
        }
    }
    u64 s = empty_of(kind == 0 ? 1 : kind);
    for (u64 i = 0; i < n; i++) set.add(s, base.load64(p + i * 8));
    if (kind == 0) base.set_flags(s, base.flags(s) & ~base.MUTABLE);
    return s;
}

// Elements of an NSArray, NSSet or NSOrderedSet argument (nil: none) as
// a CF array the caller releases.
u64 items_of(u64 o) {
    u64 a = fcollect.empty_array(true);
    if (o == 0) return a;
    u64 t = base.type_of(o);
    if (t == base.TYPE_ARRAY) {
        i64 n = array.count(o);
        for (i64 i = 0; i < n; i++) array.quasar_CFArrayAppendValue(a, array.value(o, i));
    } else if (t == base.TYPE_SET || t == base.TYPE_BAG) {
        i64 n = set.count(o);
        for (i64 i = 0; i < n; i++) array.quasar_CFArrayAppendValue(a, set.value_at(o, i));
    } else if (fbase.kind_of(o, fbase.cls(fbase.NSORDEREDSET))) {
        u64 oa = classes.rd(o + 8);
        i64 n = array.count(oa);
        for (i64 i = 0; i < n; i++) array.quasar_CFArrayAppendValue(a, array.value(oa, i));
    } else {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** the argument is not an NSArray, NSSet or NSOrderedSet");
    }
    return a;
}

u64 set_from(u32 kind, u64 o) {
    u64 a = items_of(o);
    u64 s = set_of(kind, array.items(a), u64(array.count(a)));
    object.release(a);
    return s;
}

extern "C" u64 quasar_NSSet_set(u64 c, u64 cmd) { return fbase.ar(empty_of(kind_of_class(c))); }
extern "C" u64 quasar_NSSet_setWithObject(u64 c, u64 cmd, u64 o) {
    u64 p = o;
    unsafe { return fbase.ar(set_of(kind_of_class(c), u64(addr(&mut p)), 1)); }
}
extern "C" u64 quasar_NSSet_setWithObjectsCount(u64 c, u64 cmd, u64 p, u64 n) { return fbase.ar(set_of(kind_of_class(c), p, n)); }
extern "C" u64 quasar_NSSet_setWithArray(u64 c, u64 cmd, u64 a) { return fbase.ar(set_from(kind_of_class(c), a)); }
extern "C" u64 quasar_NSSet_setWithSet(u64 c, u64 cmd, u64 s) { return fbase.ar(set_from(kind_of_class(c), s)); }
extern "C" u64 quasar_NSMutableSet_setWithCapacity(u64 c, u64 cmd, u64 n) { return fbase.ar(empty_of(kind_of_class(c))); }
extern "C" u64 quasar_NSSet_init(u64 o, u64 cmd) { return empty_of(kind_of_placeholder(o)); }
extern "C" u64 quasar_NSSet_initWithObjectsCount(u64 o, u64 cmd, u64 p, u64 n) { return set_of(kind_of_placeholder(o), p, n); }
extern "C" u64 quasar_NSSet_initWithArray(u64 o, u64 cmd, u64 a) { return set_from(kind_of_placeholder(o), a); }
extern "C" u64 quasar_NSSet_initWithSet(u64 o, u64 cmd, u64 s) { return set_from(kind_of_placeholder(o), s); }
extern "C" u64 quasar_NSMutableSet_initWithCapacity(u64 o, u64 cmd, u64 n) { return empty_of(kind_of_placeholder(o)); }

// +setWithObjects: and -initWithObjects: (nil-terminated).
public extern "C" u64 quasar_NSSet_setWithObjectsv(u64 c, u64 cmd, u64 first, u64 va) {
    u64 a = fcollect.list_of(true, first, va);
    u64 s = set_of(kind_of_class(c), array.items(a), u64(array.count(a)));
    object.release(a);
    return fbase.ar(s);
}
public extern "C" u64 quasar_NSSet_initWithObjectsv(u64 o, u64 cmd, u64 first, u64 va) {
    u32 k = kind_of_placeholder(o);
    u64 a = fcollect.list_of(true, first, va);
    u64 s = set_of(k, array.items(a), u64(array.count(a)));
    object.release(a);
    return s;
}

extern "C" u64 quasar_NSSet_count(u64 s, u64 cmd) { return u64(set.count(s)); }
extern "C" u64 quasar_NSSet_member(u64 s, u64 cmd, u64 o) {
    if (o == 0) return 0;
    i64 i = set.find(s, o);
    return i < 0 ? 0 : set.value_at(s, i);
}
extern "C" u8 quasar_NSSet_containsObject(u64 s, u64 cmd, u64 o) { return o != 0 && set.find(s, o) >= 0 ? 1 : 0; }
extern "C" u64 quasar_NSSet_anyObject(u64 s, u64 cmd) { return set.count(s) == 0 ? 0 : set.value_at(s, 0); }
extern "C" u64 quasar_NSSet_allObjects(u64 s, u64 cmd) { return fbase.ar(fcollect.array_of(false, set.values(s), u64(set.count(s)))); }
extern "C" u64 quasar_NSSet_objectEnumerator(u64 s, u64 cmd) { return fcollect.enumerator_of(fcollect.array_of(false, set.values(s), u64(set.count(s)))); }
extern "C" u64 quasar_NSSet_countByEnumerating(u64 s, u64 cmd, u64 st, u64 bufp, u64 len) {
    return fcollect.enumerate(st, bufp, len, set.values(s), u64(set.count(s)), fcollect.mutable(s) ? s + 40 : 0);
}
bool subset(u64 a, u64 b) {
    i64 n = set.count(a);
    for (i64 i = 0; i < n; i++) {
        if (set.find(b, set.value_at(a, i)) < 0) return false;
    }
    return true;
}
extern "C" u8 quasar_NSSet_isEqualToSet(u64 s, u64 cmd, u64 o) {
    if (o == 0) return 0;
    return set.count(s) == set.count(o) && subset(s, o) ? 1 : 0;
}
extern "C" u8 quasar_NSSet_isSubsetOfSet(u64 s, u64 cmd, u64 o) {
    if (o == 0) return set.count(s) == 0 ? 1 : 0;
    return subset(s, o) ? 1 : 0;
}
extern "C" u8 quasar_NSSet_intersectsSet(u64 s, u64 cmd, u64 o) {
    if (o == 0) return 0;
    i64 n = set.count(s);
    for (i64 i = 0; i < n; i++) {
        if (set.find(o, set.value_at(s, i)) >= 0) return 1;
    }
    return 0;
}
// A new immutable set (or bag) of s's elements and those of o.
u64 union_of(u64 s, u64 o) {
    u64 r = set.copy(s, true);
    u64 a = items_of(o);
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) set.add(r, array.value(a, i));
    object.release(a);
    if (base.type_of(r) == base.TYPE_SET) base.set_flags(r, base.flags(r) & ~base.MUTABLE);
    return r;
}
extern "C" u64 quasar_NSSet_setByAddingObject(u64 s, u64 cmd, u64 o) {
    need_member(o, "setByAddingObject:");
    u64 r = set.copy(s, true);
    set.add(r, o);
    if (base.type_of(r) == base.TYPE_SET) base.set_flags(r, base.flags(r) & ~base.MUTABLE);
    return fbase.ar(r);
}
extern "C" u64 quasar_NSSet_setByAddingObjectsFromSet(u64 s, u64 cmd, u64 o) { return fbase.ar(union_of(s, o)); }
extern "C" u64 quasar_NSSet_setByAddingObjectsFromArray(u64 s, u64 cmd, u64 o) { return fbase.ar(union_of(s, o)); }
extern "C" void quasar_NSSet_enumerateObjectsUsingBlock(u64 s, u64 cmd, u64 block) {
    i64 n = set.count(s);
    for (i64 i = 0; i < n && i < set.count(s); i++) {
        u8 stop = 0;
        unsafe { u64 r = base.call3(fcollect.invoke(block), block, set.value_at(s, i), u64(addr(&mut stop))); }
        if (stop != 0) break;
    }
}
// -objectsPassingTest: ^BOOL(id obj, BOOL *stop)
extern "C" u64 quasar_NSSet_objectsPassingTest(u64 s, u64 cmd, u64 block) {
    u64 r = empty_of(1);
    i64 n = set.count(s);
    for (i64 i = 0; i < n && i < set.count(s); i++) {
        u8 stop = 0;
        u64 v = set.value_at(s, i);
        u64 keep = 0;
        unsafe { keep = base.call3(fcollect.invoke(block), block, v, u64(addr(&mut stop))); }
        if ((keep & 0xff) != 0) set.add(r, v);
        if (stop != 0) break;
    }
    base.set_flags(r, base.flags(r) & ~base.MUTABLE);
    return fbase.ar(r);
}
extern "C" void quasar_NSSet_makeObjectsPerformSelector(u64 s, u64 cmd, u64 sel) {
    u64 a = items_of(s);
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) u64 r = dispatch.send0(array.value(a, i), sel);
    object.release(a);
}
u64 copy_set(u64 s, bool m) {
    if (base.type_of(s) == base.TYPE_BAG) return set.copy(s, true);
    return set.copy(s, m);
}
extern "C" u64 quasar_NSSet_copy(u64 s, u64 cmd) { return copy_set(s, false); }
extern "C" u64 quasar_NSSet_copyWithZone(u64 s, u64 cmd, u64 z) { return copy_set(s, false); }
extern "C" u64 quasar_NSSet_mutableCopy(u64 s, u64 cmd) { return copy_set(s, true); }
extern "C" u64 quasar_NSSet_mutableCopyWithZone(u64 s, u64 cmd, u64 z) { return copy_set(s, true); }

extern "C" void quasar_NSMutableSet_addObject(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "addObject:");
    need_member(o, "addObject:");
    set.add(s, o);
}
extern "C" void quasar_NSMutableSet_removeObject(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "removeObject:");
    if (o != 0) set.remove(s, o);
}
extern "C" void quasar_NSMutableSet_removeAllObjects(u64 s, u64 cmd) {
    fcollect.need_mutable(s, "removeAllObjects");
    set.remove_all(s);
}
extern "C" void quasar_NSMutableSet_addObjectsFromArray(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "addObjectsFromArray:");
    u64 a = items_of(o);
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) set.add(s, array.value(a, i));
    object.release(a);
}
extern "C" void quasar_NSMutableSet_unionSet(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "unionSet:");
    u64 a = items_of(o);
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) set.add(s, array.value(a, i));
    object.release(a);
}
extern "C" void quasar_NSMutableSet_minusSet(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "minusSet:");
    u64 a = items_of(o);
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) {
        // As -removeObject: would: a bag loses one occurrence per object
        // (Apple does not document minusSet: on a counted set).
        set.remove(s, array.value(a, i));
    }
    object.release(a);
}
extern "C" void quasar_NSMutableSet_intersectSet(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "intersectSet:");
    u64 keep = set_from(1, o);
    u64 a = items_of(s);
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) {
        u64 v = array.value(a, i);
        if (set.find(keep, v) < 0) {
            while (set.find(s, v) >= 0) set.remove(s, v);
        }
    }
    object.release(a);
    object.release(keep);
}
extern "C" void quasar_NSMutableSet_setSet(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "setSet:");
    u64 a = items_of(o);
    set.remove_all(s);
    i64 n = array.count(a);
    for (i64 i = 0; i < n; i++) set.add(s, array.value(a, i));
    object.release(a);
}
extern "C" u64 quasar_NSCountedSet_countForObject(u64 s, u64 cmd, u64 o) {
    if (o == 0) return 0;
    i64 i = set.find(s, o);
    if (i < 0) return 0;
    return base.type_of(s) == base.TYPE_BAG ? set.occurrences(s, i) : 1;
}

// ---- NSOrderedSet -----------------------------------------------------------------------------

// Instance: isa, +8 the order (CFMutableArray), +16 membership
// (CFMutableSet), +24 1 when mutable.
constexpr u32 OSET_SIZE = 32;

bool oset_mutable_class(u64 c) { return subclass_of(c, fbase.cls(fbase.NSMUTABLEORDEREDSET)); }

// Fills a fresh instance o from n objects at p; returns o.
u64 oset_fill(u64 o, bool m, u64 p, u64 n) {
    for (u64 i = 0; i < n; i++) {
        if (base.load64(p + i * 8) == 0) {
            fcollect.raise_text(fbase.INVALID_ARGUMENT, "*** -[NSOrderedSet initWithObjects:count:]: attempt to insert nil object from objects[", i, "]", 0, "");
        }
    }
    u64 a = fcollect.empty_array(true);
    u64 s = empty_of(1);
    for (u64 i = 0; i < n; i++) {
        u64 v = base.load64(p + i * 8);
        if (set.find(s, v) >= 0) continue;
        set.add(s, v);
        array.quasar_CFArrayAppendValue(a, v);
    }
    classes.wr(o + 8, a);
    classes.wr(o + 16, s);
    classes.wr(o + 24, m ? 1 : 0);
    return o;
}
u64 oset_new(u64 c, bool m, u64 p, u64 n) { return oset_fill(nsobject.create(c, 0), m, p, n); }
u64 oset_from(u64 c, bool m, u64 o) {
    u64 a = items_of(o);
    u64 r = oset_new(c, m, array.items(a), u64(array.count(a)));
    object.release(a);
    return r;
}
u64 oset_init(u64 o, u64 p, u64 n) {
    bool m = oset_mutable_class(classes.isa(o));
    return oset_fill(o, m, p, n);
}
u64 order(u64 o) { return classes.rd(o + 8); }
u64 members(u64 o) { return classes.rd(o + 16); }
void oset_need_mutable(u64 o, str what) {
    if (classes.rd(o + 24) != 0) return;
    u64 m = string.empty_mutable();
    string.append_str(m, "Attempt to mutate immutable object with ");
    string.append_str(m, what);
    fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
}
void oset_need_index(u64 o, u64 i, u64 limit, str what) {
    if (i < limit) return;
    buf.Buf t = buf.make();
    buf.text(&mut t, "*** -[NSOrderedSet ");
    buf.text(&mut t, what);
    buf.text(&mut t, "]: index ");
    buf.unsigned(&mut t, i);
    buf.text(&mut t, " beyond bounds ");
    if (limit == 0) { buf.text(&mut t, "for empty ordered set"); } else {
        buf.text(&mut t, "[0 .. ");
        buf.unsigned(&mut t, limit - 1);
        buf.byte(&mut t, ']');
    }
    fbase.raise_cf(fbase.RANGE, string.from_ascii(t.p, t.len));
}

extern "C" u64 quasar_NSOrderedSet_orderedSet(u64 c, u64 cmd) { return fbase.ar(oset_new(c, oset_mutable_class(c), 0, 0)); }
extern "C" u64 quasar_NSOrderedSet_orderedSetWithObject(u64 c, u64 cmd, u64 v) {
    u64 p = v;
    unsafe { return fbase.ar(oset_new(c, oset_mutable_class(c), u64(addr(&mut p)), 1)); }
}
extern "C" u64 quasar_NSOrderedSet_orderedSetWithObjectsCount(u64 c, u64 cmd, u64 p, u64 n) { return fbase.ar(oset_new(c, oset_mutable_class(c), p, n)); }
extern "C" u64 quasar_NSOrderedSet_orderedSetWithCollection(u64 c, u64 cmd, u64 o) { return fbase.ar(oset_from(c, oset_mutable_class(c), o)); }
extern "C" u64 quasar_NSMutableOrderedSet_orderedSetWithCapacity(u64 c, u64 cmd, u64 n) { return fbase.ar(oset_new(c, true, 0, 0)); }
extern "C" u64 quasar_NSOrderedSet_init(u64 o, u64 cmd) { return oset_init(o, 0, 0); }
extern "C" u64 quasar_NSOrderedSet_initWithObjectsCount(u64 o, u64 cmd, u64 p, u64 n) { return oset_init(o, p, n); }
extern "C" u64 quasar_NSOrderedSet_initWithCollection(u64 o, u64 cmd, u64 c) {
    u64 a = items_of(c);
    u64 r = oset_init(o, array.items(a), u64(array.count(a)));
    object.release(a);
    return r;
}
extern "C" u64 quasar_NSMutableOrderedSet_initWithCapacity(u64 o, u64 cmd, u64 n) { return oset_init(o, 0, 0); }
extern "C" void quasar_NSOrderedSet_dealloc(u64 o, u64 cmd) {
    if (order(o) != 0) object.release(order(o));
    if (members(o) != 0) object.release(members(o));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSOrderedSet_count(u64 o, u64 cmd) { return u64(array.count(order(o))); }
extern "C" u64 quasar_NSOrderedSet_objectAtIndex(u64 o, u64 cmd, u64 i) {
    oset_need_index(o, i, u64(array.count(order(o))), "objectAtIndex:");
    return array.value(order(o), base.int64(i));
}
u64 oset_index(u64 o, u64 v) {
    if (v == 0 || set.find(members(o), v) < 0) return NOT_FOUND;
    i64 n = array.count(order(o));
    for (i64 i = 0; i < n; i++) {
        u64 x = array.value(order(o), i);
        if (x == v || object.equal(x, v)) return u64(i);
    }
    return NOT_FOUND;
}
extern "C" u64 quasar_NSOrderedSet_indexOfObject(u64 o, u64 cmd, u64 v) { return oset_index(o, v); }
extern "C" u8 quasar_NSOrderedSet_containsObject(u64 o, u64 cmd, u64 v) { return v != 0 && set.find(members(o), v) >= 0 ? 1 : 0; }
extern "C" u64 quasar_NSOrderedSet_firstObject(u64 o, u64 cmd) { return array.count(order(o)) == 0 ? 0 : array.value(order(o), 0); }
extern "C" u64 quasar_NSOrderedSet_lastObject(u64 o, u64 cmd) {
    i64 n = array.count(order(o));
    return n == 0 ? 0 : array.value(order(o), n - 1);
}
extern "C" u64 quasar_NSOrderedSet_array(u64 o, u64 cmd) { return fbase.ar(array.quasar_CFArrayCreateCopy(0, order(o))); }
extern "C" u64 quasar_NSOrderedSet_set(u64 o, u64 cmd) { return fbase.ar(set.copy(members(o), false)); }
extern "C" u64 quasar_NSOrderedSet_objectEnumerator(u64 o, u64 cmd) { return fcollect.enumerator_of(array.quasar_CFArrayCreateCopy(0, order(o))); }
extern "C" u64 quasar_NSOrderedSet_reverseObjectEnumerator(u64 o, u64 cmd) {
    u64 m = fcollect.empty_array(true);
    i64 i = array.count(order(o)) - 1;
    while (i >= 0) {
        array.quasar_CFArrayAppendValue(m, array.value(order(o), i));
        i--;
    }
    return fcollect.enumerator_of(m);
}
extern "C" u64 quasar_NSOrderedSet_countByEnumerating(u64 o, u64 cmd, u64 st, u64 bufp, u64 len) {
    u64 a = order(o);
    return fcollect.enumerate(st, bufp, len, array.items(a), u64(array.count(a)), classes.rd(o + 24) != 0 ? a + 24 : 0);
}
extern "C" u8 quasar_NSOrderedSet_isEqualToOrderedSet(u64 o, u64 cmd, u64 x) {
    if (x == 0 || !fbase.kind_of(x, fbase.cls(fbase.NSORDEREDSET))) return 0;
    return object.equal(order(o), order(x)) ? 1 : 0;
}
extern "C" u8 quasar_NSOrderedSet_isEqual(u64 o, u64 cmd, u64 x) {
    if (x == o) return 1;
    return quasar_NSOrderedSet_isEqualToOrderedSet(o, cmd, x);
}
extern "C" u64 quasar_NSOrderedSet_hash(u64 o, u64 cmd) { return u64(array.count(order(o))); }
extern "C" u64 quasar_NSOrderedSet_description(u64 o, u64 cmd) {
    u64 a = order(o);
    u64 d = base.load64(object.array_callbacks() + 24);
    i64 n = array.count(a);
    buf.Buf b = buf.make();
    buf.text(&mut b, "{(");
    for (i64 i = 0; i < n; i++) {
        buf.text(&mut b, i == 0 ? "\n    " : ",\n    ");
        array.element_text(array.value(a, i), d, &mut b);
    }
    buf.text(&mut b, n > 0 ? "\n)}" : ")}");
    u64 r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return fbase.ar(r);
}
u64 oset_copy(u64 o, bool m) {
    u64 c = fbase.cls(m ? fbase.NSMUTABLEORDEREDSET : fbase.NSORDEREDSET);
    u64 a = order(o);
    return oset_new(c, m, array.items(a), u64(array.count(a)));
}
extern "C" u64 quasar_NSOrderedSet_copy(u64 o, u64 cmd) { return oset_copy(o, false); }
extern "C" u64 quasar_NSOrderedSet_copyWithZone(u64 o, u64 cmd, u64 z) { return oset_copy(o, false); }
extern "C" u64 quasar_NSOrderedSet_mutableCopy(u64 o, u64 cmd) { return oset_copy(o, true); }
extern "C" u64 quasar_NSOrderedSet_mutableCopyWithZone(u64 o, u64 cmd, u64 z) { return oset_copy(o, true); }
extern "C" void quasar_NSOrderedSet_enumerateObjectsUsingBlock(u64 o, u64 cmd, u64 block) {
    u64 a = order(o);
    i64 n = array.count(a);
    for (i64 i = 0; i < n && i < array.count(a); i++) {
        u8 stop = 0;
        unsafe { u64 r = dispatch.call4(fcollect.invoke(block), block, array.value(a, i), u64(i), u64(addr(&mut stop))); }
        if (stop != 0) break;
    }
}

void oset_insert(u64 o, u64 v, u64 i) {
    if (set.find(members(o), v) >= 0) return;
    set.add(members(o), v);
    array.quasar_CFArrayInsertValueAtIndex(order(o), base.int64(i), v);
}
void oset_remove_at(u64 o, u64 i) {
    u64 v = array.value(order(o), base.int64(i));
    set.remove(members(o), v);
    array.quasar_CFArrayRemoveValueAtIndex(order(o), base.int64(i));
}
void oset_need_object(u64 v, str what) {
    if (v != 0) return;
    u64 m = string.empty_mutable();
    string.append_str(m, "*** -[NSMutableOrderedSet ");
    string.append_str(m, what);
    string.append_str(m, "]: object cannot be nil");
    fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
}
extern "C" void quasar_NSMutableOrderedSet_addObject(u64 o, u64 cmd, u64 v) {
    oset_need_mutable(o, "addObject:");
    oset_need_object(v, "addObject:");
    oset_insert(o, v, u64(array.count(order(o))));
}
extern "C" void quasar_NSMutableOrderedSet_addObjectsFromArray(u64 o, u64 cmd, u64 a) {
    oset_need_mutable(o, "addObjectsFromArray:");
    u64 items = items_of(a);
    i64 n = array.count(items);
    for (i64 i = 0; i < n; i++) oset_insert(o, array.value(items, i), u64(array.count(order(o))));
    object.release(items);
}
extern "C" void quasar_NSMutableOrderedSet_insertObjectAtIndex(u64 o, u64 cmd, u64 v, u64 i) {
    oset_need_mutable(o, "insertObject:atIndex:");
    oset_need_object(v, "insertObject:atIndex:");
    oset_need_index(o, i, u64(array.count(order(o))) + 1, "insertObject:atIndex:");
    oset_insert(o, v, i);
}
extern "C" void quasar_NSMutableOrderedSet_removeObject(u64 o, u64 cmd, u64 v) {
    oset_need_mutable(o, "removeObject:");
    u64 i = oset_index(o, v);
    if (i != NOT_FOUND) oset_remove_at(o, i);
}
extern "C" void quasar_NSMutableOrderedSet_removeObjectAtIndex(u64 o, u64 cmd, u64 i) {
    oset_need_mutable(o, "removeObjectAtIndex:");
    oset_need_index(o, i, u64(array.count(order(o))), "removeObjectAtIndex:");
    oset_remove_at(o, i);
}
extern "C" void quasar_NSMutableOrderedSet_removeAllObjects(u64 o, u64 cmd) {
    oset_need_mutable(o, "removeAllObjects");
    array.quasar_CFArrayRemoveAllValues(order(o));
    set.remove_all(members(o));
}
extern "C" void quasar_NSMutableOrderedSet_replaceObjectAtIndex(u64 o, u64 cmd, u64 i, u64 v) {
    oset_need_mutable(o, "replaceObjectAtIndex:withObject:");
    oset_need_object(v, "replaceObjectAtIndex:withObject:");
    oset_need_index(o, i, u64(array.count(order(o))), "replaceObjectAtIndex:withObject:");
    u64 at = oset_index(o, v);
    if (at != NOT_FOUND) return;   // present (here or elsewhere): unchanged
    set.remove(members(o), array.value(order(o), base.int64(i)));
    set.add(members(o), v);
    array.quasar_CFArraySetValueAtIndex(order(o), base.int64(i), v);
}
// -setObject:atIndexedSubscript: replaces, or appends at index == count.
extern "C" void quasar_NSMutableOrderedSet_setObjectAtIndexedSubscript(u64 o, u64 cmd, u64 v, u64 i) {
    oset_need_mutable(o, "setObject:atIndexedSubscript:");
    oset_need_object(v, "setObject:atIndexedSubscript:");
    u64 n = u64(array.count(order(o)));
    if (i == n) {
        oset_insert(o, v, n);
        return;
    }
    quasar_NSMutableOrderedSet_replaceObjectAtIndex(o, cmd, i, v);
}
extern "C" void quasar_NSMutableOrderedSet_exchange(u64 o, u64 cmd, u64 i, u64 j) {
    oset_need_mutable(o, "exchangeObjectAtIndex:withObjectAtIndex:");
    u64 n = u64(array.count(order(o)));
    oset_need_index(o, i, n, "exchangeObjectAtIndex:withObjectAtIndex:");
    oset_need_index(o, j, n, "exchangeObjectAtIndex:withObjectAtIndex:");
    array.quasar_CFArrayExchangeValuesAtIndices(order(o), base.int64(i), base.int64(j));
}

// ---- NSIndexSet -------------------------------------------------------------------------------

// Instance: isa, +8 ranges (pairs of u64: location, length), +16 number
// of ranges, +24 capacity in ranges, +32 1 when mutable.
constexpr u32 ISET_SIZE = 40;

u64 rloc(u64 o, u64 k) { return base.load64(classes.rd(o + 8) + k * 16); }
u64 rlen(u64 o, u64 k) { return base.load64(classes.rd(o + 8) + k * 16 + 8); }
u64 nranges(u64 o) { return classes.rd(o + 16); }

void set_range(u64 o, u64 k, u64 loc, u64 len) {
    base.store64(classes.rd(o + 8) + k * 16, loc);
    base.store64(classes.rd(o + 8) + k * 16 + 8, len);
}

void reserve(u64 o, u64 n) {
    if (n <= classes.rd(o + 24)) return;
    u64 c = classes.rd(o + 24) < 4 ? 4 : classes.rd(o + 24) * 2;
    if (c < n) c = n;
    classes.wr(o + 8, base.mem_grow(classes.rd(o + 8), usize(c) * 16));
    classes.wr(o + 24, c);
}

void need_range(u64 loc, u64 len, str what) {
    if (loc < NOT_FOUND && len <= NOT_FOUND - loc) return;
    buf.Buf t = buf.make();
    buf.text(&mut t, "*** -[NSIndexSet ");
    buf.text(&mut t, what);
    buf.text(&mut t, "]: Range {");
    buf.unsigned(&mut t, loc);
    buf.text(&mut t, ", ");
    buf.unsigned(&mut t, len);
    buf.text(&mut t, "} exceeds maximum index value of NSNotFound - 1");
    fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(t.p, t.len));
}

// Adds [loc, loc + len), merging touching and overlapping ranges.
void add_range(u64 o, u64 loc, u64 len) {
    if (len == 0) return;
    u64 end = loc + len;
    u64 n = nranges(o);
    // First range that ends at or after loc (touching counts).
    u64 i = 0;
    while (i < n && rloc(o, i) + rlen(o, i) < loc) i++;
    // Ranges from i that start at or before end merge with the new one.
    u64 j = i;
    u64 lo = loc;
    u64 hi = end;
    while (j < n && rloc(o, j) <= end) {
        if (rloc(o, j) < lo) lo = rloc(o, j);
        if (rloc(o, j) + rlen(o, j) > hi) hi = rloc(o, j) + rlen(o, j);
        j++;
    }
    // Replace ranges [i, j) by one.
    u64 removed = j - i;
    if (removed == 0) {
        reserve(o, n + 1);
        u64 k = n;
        while (k > i) {
            set_range(o, k, rloc(o, k - 1), rlen(o, k - 1));
            k--;
        }
        set_range(o, i, lo, hi - lo);
        classes.wr(o + 16, n + 1);
        return;
    }
    set_range(o, i, lo, hi - lo);
    for (u64 k = j; k < n; k++) set_range(o, k - removed + 1, rloc(o, k), rlen(o, k));
    classes.wr(o + 16, n - removed + 1);
}

// Removes [loc, loc + len).
void remove_range(u64 o, u64 loc, u64 len) {
    if (len == 0) return;
    u64 end = loc + len;
    u64 n = nranges(o);
    u64 tmp = base.mem_alloc(usize(n + 1) * 16);
    u64 m = 0;
    for (u64 k = 0; k < n; k++) {
        u64 a = rloc(o, k);
        u64 b = a + rlen(o, k);
        if (b <= loc || a >= end) {
            base.store64(tmp + m * 16, a);
            base.store64(tmp + m * 16 + 8, b - a);
            m++;
            continue;
        }
        if (a < loc) {
            base.store64(tmp + m * 16, a);
            base.store64(tmp + m * 16 + 8, loc - a);
            m++;
        }
        if (b > end) {
            base.store64(tmp + m * 16, end);
            base.store64(tmp + m * 16 + 8, b - end);
            m++;
        }
    }
    reserve(o, m);
    for (u64 k = 0; k < m; k++) set_range(o, k, base.load64(tmp + k * 16), base.load64(tmp + k * 16 + 8));
    classes.wr(o + 16, m);
    base.mem_free(tmp);
}

u64 iset_total(u64 o) {
    u64 t = 0;
    for (u64 k = 0; k < nranges(o); k++) t = t + rlen(o, k);
    return t;
}

bool iset_contains(u64 o, u64 i) {
    for (u64 k = 0; k < nranges(o); k++) {
        if (i < rloc(o, k)) return false;
        if (i < rloc(o, k) + rlen(o, k)) return true;
    }
    return false;
}

u64 iset_fill(u64 o, bool m) {
    classes.wr(o + 8, 0);
    classes.wr(o + 16, 0);
    classes.wr(o + 24, 0);
    classes.wr(o + 32, m ? 1 : 0);
    return o;
}
bool iset_mutable_class(u64 c) { return subclass_of(c, fbase.cls(fbase.NSMUTABLEINDEXSET)); }
u64 iset_new(u64 c) { return iset_fill(nsobject.create(c, 0), iset_mutable_class(c)); }
void iset_copy_into(u64 d, u64 s) {
    reserve(d, nranges(s));
    for (u64 k = 0; k < nranges(s); k++) set_range(d, k, rloc(s, k), rlen(s, k));
    classes.wr(d + 16, nranges(s));
}
void iset_need_mutable(u64 o, str what) {
    if (classes.rd(o + 32) != 0) return;
    u64 m = string.empty_mutable();
    string.append_str(m, "Attempt to mutate immutable object with ");
    string.append_str(m, what);
    fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
}

extern "C" u64 quasar_NSIndexSet_indexSet(u64 c, u64 cmd) { return fbase.ar(iset_new(c)); }
extern "C" u64 quasar_NSIndexSet_indexSetWithIndex(u64 c, u64 cmd, u64 i) {
    need_range(i, 1, "indexSetWithIndex:");
    u64 o = iset_new(c);
    add_range(o, i, 1);
    return fbase.ar(o);
}
extern "C" u64 quasar_NSIndexSet_indexSetWithIndexesInRange(u64 c, u64 cmd, u64 loc, u64 len) {
    need_range(loc, len, "indexSetWithIndexesInRange:");
    u64 o = iset_new(c);
    add_range(o, loc, len);
    return fbase.ar(o);
}
extern "C" u64 quasar_NSIndexSet_init(u64 o, u64 cmd) { return iset_fill(o, iset_mutable_class(classes.isa(o))); }
extern "C" u64 quasar_NSIndexSet_initWithIndex(u64 o, u64 cmd, u64 i) {
    need_range(i, 1, "initWithIndex:");
    add_range(iset_fill(o, iset_mutable_class(classes.isa(o))), i, 1);
    return o;
}
extern "C" u64 quasar_NSIndexSet_initWithIndexesInRange(u64 o, u64 cmd, u64 loc, u64 len) {
    need_range(loc, len, "initWithIndexesInRange:");
    add_range(iset_fill(o, iset_mutable_class(classes.isa(o))), loc, len);
    return o;
}
extern "C" u64 quasar_NSIndexSet_initWithIndexSet(u64 o, u64 cmd, u64 s) {
    iset_fill(o, iset_mutable_class(classes.isa(o)));
    if (s != 0) iset_copy_into(o, s);
    return o;
}
extern "C" void quasar_NSIndexSet_dealloc(u64 o, u64 cmd) {
    if (classes.rd(o + 8) != 0) base.mem_free(classes.rd(o + 8));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSIndexSet_count(u64 o, u64 cmd) { return iset_total(o); }
extern "C" u64 quasar_NSIndexSet_firstIndex(u64 o, u64 cmd) { return nranges(o) == 0 ? NOT_FOUND : rloc(o, 0); }
extern "C" u64 quasar_NSIndexSet_lastIndex(u64 o, u64 cmd) {
    u64 n = nranges(o);
    return n == 0 ? NOT_FOUND : rloc(o, n - 1) + rlen(o, n - 1) - 1;
}
// The smallest index >= i, or NOT_FOUND.
u64 at_or_after(u64 o, u64 i) {
    for (u64 k = 0; k < nranges(o); k++) {
        u64 a = rloc(o, k);
        u64 b = a + rlen(o, k);
        if (i < a) return a;
        if (i < b) return i;
    }
    return NOT_FOUND;
}
// The largest index <= i, or NOT_FOUND.
u64 at_or_before(u64 o, u64 i) {
    u64 k = nranges(o);
    while (k > 0) {
        k--;
        u64 a = rloc(o, k);
        u64 b = a + rlen(o, k);
        if (i >= b) return b - 1;
        if (i >= a) return i;
    }
    return NOT_FOUND;
}
extern "C" u64 quasar_NSIndexSet_indexGreaterThanIndex(u64 o, u64 cmd, u64 i) { return i >= NOT_FOUND - 1 ? NOT_FOUND : at_or_after(o, i + 1); }
extern "C" u64 quasar_NSIndexSet_indexGreaterThanOrEqualToIndex(u64 o, u64 cmd, u64 i) { return at_or_after(o, i); }
extern "C" u64 quasar_NSIndexSet_indexLessThanIndex(u64 o, u64 cmd, u64 i) { return i == 0 ? NOT_FOUND : at_or_before(o, i - 1); }
extern "C" u64 quasar_NSIndexSet_indexLessThanOrEqualToIndex(u64 o, u64 cmd, u64 i) { return at_or_before(o, i); }
extern "C" u8 quasar_NSIndexSet_containsIndex(u64 o, u64 cmd, u64 i) { return iset_contains(o, i) ? 1 : 0; }
extern "C" u8 quasar_NSIndexSet_containsIndexesInRange(u64 o, u64 cmd, u64 loc, u64 len) {
    if (len == 0) return 0;
    for (u64 k = 0; k < nranges(o); k++) {
        if (loc >= rloc(o, k) && loc + len <= rloc(o, k) + rlen(o, k)) return 1;
    }
    return 0;
}
extern "C" u8 quasar_NSIndexSet_containsIndexes(u64 o, u64 cmd, u64 s) {
    if (s == 0) return 1;
    for (u64 k = 0; k < nranges(s); k++) {
        if (quasar_NSIndexSet_containsIndexesInRange(o, cmd, rloc(s, k), rlen(s, k)) == 0) return 0;
    }
    return 1;
}
u64 count_in(u64 o, u64 loc, u64 len) {
    u64 end = loc + len;
    u64 t = 0;
    for (u64 k = 0; k < nranges(o); k++) {
        u64 a = rloc(o, k) > loc ? rloc(o, k) : loc;
        u64 b = rloc(o, k) + rlen(o, k) < end ? rloc(o, k) + rlen(o, k) : end;
        if (b > a) t = t + (b - a);
    }
    return t;
}
extern "C" u8 quasar_NSIndexSet_intersectsIndexesInRange(u64 o, u64 cmd, u64 loc, u64 len) { return count_in(o, loc, len) > 0 ? 1 : 0; }
extern "C" u64 quasar_NSIndexSet_countOfIndexesInRange(u64 o, u64 cmd, u64 loc, u64 len) { return count_in(o, loc, len); }
// ^(NSUInteger idx, BOOL *stop)
extern "C" void quasar_NSIndexSet_enumerateIndexesUsingBlock(u64 o, u64 cmd, u64 block) {
    u64 copy = iset_fill(base.mem_alloc(40), false);
    iset_copy_into(copy, o);
    bool stopped = false;
    for (u64 k = 0; k < nranges(copy) && !stopped; k++) {
        for (u64 i = rloc(copy, k); i < rloc(copy, k) + rlen(copy, k); i++) {
            u8 stop = 0;
            unsafe { u64 r = base.call3(fcollect.invoke(block), block, i, u64(addr(&mut stop))); }
            if (stop != 0) { stopped = true; break; }
        }
    }
    if (classes.rd(copy + 8) != 0) base.mem_free(classes.rd(copy + 8));
    base.mem_free(copy);
}
// ^(NSRange range, BOOL *stop): the range arrives in two registers.
extern "C" void quasar_NSIndexSet_enumerateRangesUsingBlock(u64 o, u64 cmd, u64 block) {
    u64 copy = iset_fill(base.mem_alloc(40), false);
    iset_copy_into(copy, o);
    for (u64 k = 0; k < nranges(copy); k++) {
        u8 stop = 0;
        unsafe { u64 r = dispatch.call4(fcollect.invoke(block), block, rloc(copy, k), rlen(copy, k), u64(addr(&mut stop))); }
        if (stop != 0) break;
    }
    if (classes.rd(copy + 8) != 0) base.mem_free(classes.rd(copy + 8));
    base.mem_free(copy);
}
extern "C" u8 quasar_NSIndexSet_isEqualToIndexSet(u64 o, u64 cmd, u64 s) {
    if (s == 0 || nranges(s) != nranges(o)) return 0;
    for (u64 k = 0; k < nranges(o); k++) {
        if (rloc(o, k) != rloc(s, k) || rlen(o, k) != rlen(s, k)) return 0;
    }
    return 1;
}
extern "C" u8 quasar_NSIndexSet_isEqual(u64 o, u64 cmd, u64 s) {
    if (s == o) return 1;
    if (s == 0 || !fbase.kind_of(s, fbase.cls(fbase.NSINDEXSET))) return 0;
    return quasar_NSIndexSet_isEqualToIndexSet(o, cmd, s);
}
extern "C" u64 quasar_NSIndexSet_hash(u64 o, u64 cmd) { return iset_total(o); }
u64 iset_copy(u64 o, bool m) {
    u64 d = iset_new(fbase.cls(m ? fbase.NSMUTABLEINDEXSET : fbase.NSINDEXSET));
    iset_copy_into(d, o);
    return d;
}
extern "C" u64 quasar_NSIndexSet_copy(u64 o, u64 cmd) { return iset_copy(o, false); }
extern "C" u64 quasar_NSIndexSet_copyWithZone(u64 o, u64 cmd, u64 z) { return iset_copy(o, false); }
extern "C" u64 quasar_NSIndexSet_mutableCopy(u64 o, u64 cmd) { return iset_copy(o, true); }
extern "C" u64 quasar_NSIndexSet_mutableCopyWithZone(u64 o, u64 cmd, u64 z) { return iset_copy(o, true); }
extern "C" u64 quasar_NSIndexSet_description(u64 o, u64 cmd) {
    buf.Buf t = buf.make();
    buf.byte(&mut t, '<');
    buf.text(&mut t, fbase.class_name(o));
    buf.text(&mut t, ": 0x");
    buf.hex(&mut t, o);
    buf.text(&mut t, ">[number of indexes: ");
    buf.unsigned(&mut t, iset_total(o));
    buf.text(&mut t, " (in ");
    buf.unsigned(&mut t, nranges(o));
    buf.text(&mut t, nranges(o) == 1 ? " range), indexes: (" : " ranges), indexes: (");
    for (u64 k = 0; k < nranges(o); k++) {
        if (k > 0) buf.byte(&mut t, ' ');
        buf.unsigned(&mut t, rloc(o, k));
        if (rlen(o, k) > 1) {
            buf.byte(&mut t, '-');
            buf.unsigned(&mut t, rloc(o, k) + rlen(o, k) - 1);
        }
    }
    buf.text(&mut t, ")]");
    return fbase.ar(string.from_ascii(t.p, t.len));
}
extern "C" void quasar_NSMutableIndexSet_addIndex(u64 o, u64 cmd, u64 i) {
    iset_need_mutable(o, "addIndex:");
    need_range(i, 1, "addIndex:");
    add_range(o, i, 1);
}
extern "C" void quasar_NSMutableIndexSet_addIndexesInRange(u64 o, u64 cmd, u64 loc, u64 len) {
    iset_need_mutable(o, "addIndexesInRange:");
    need_range(loc, len, "addIndexesInRange:");
    add_range(o, loc, len);
}
extern "C" void quasar_NSMutableIndexSet_addIndexes(u64 o, u64 cmd, u64 s) {
    iset_need_mutable(o, "addIndexes:");
    if (s == 0) return;
    u64 n = nranges(s);
    u64 tmp = base.mem_alloc(usize(n + 1) * 16);
    for (u64 k = 0; k < n; k++) {
        base.store64(tmp + k * 16, rloc(s, k));
        base.store64(tmp + k * 16 + 8, rlen(s, k));
    }
    for (u64 k = 0; k < n; k++) add_range(o, base.load64(tmp + k * 16), base.load64(tmp + k * 16 + 8));
    base.mem_free(tmp);
}
extern "C" void quasar_NSMutableIndexSet_removeIndex(u64 o, u64 cmd, u64 i) {
    iset_need_mutable(o, "removeIndex:");
    if (i < NOT_FOUND) remove_range(o, i, 1);
}
extern "C" void quasar_NSMutableIndexSet_removeIndexesInRange(u64 o, u64 cmd, u64 loc, u64 len) {
    iset_need_mutable(o, "removeIndexesInRange:");
    if (loc >= NOT_FOUND) return;
    if (len > NOT_FOUND - loc) len = NOT_FOUND - loc;
    remove_range(o, loc, len);
}
extern "C" void quasar_NSMutableIndexSet_removeIndexes(u64 o, u64 cmd, u64 s) {
    iset_need_mutable(o, "removeIndexes:");
    if (s == 0) return;
    u64 n = nranges(s);
    u64 tmp = base.mem_alloc(usize(n + 1) * 16);
    for (u64 k = 0; k < n; k++) {
        base.store64(tmp + k * 16, rloc(s, k));
        base.store64(tmp + k * 16 + 8, rlen(s, k));
    }
    for (u64 k = 0; k < n; k++) remove_range(o, base.load64(tmp + k * 16), base.load64(tmp + k * 16 + 8));
    base.mem_free(tmp);
}
extern "C" void quasar_NSMutableIndexSet_removeAllIndexes(u64 o, u64 cmd) {
    iset_need_mutable(o, "removeAllIndexes");
    classes.wr(o + 16, 0);
}
// -shiftIndexesStartingAtIndex:by: moves every index >= start by delta
// (negative: down, deleting the indexes the shift covers).
extern "C" void quasar_NSMutableIndexSet_shift(u64 o, u64 cmd, u64 start, i64 delta) {
    iset_need_mutable(o, "shiftIndexesStartingAtIndex:by:");
    if (delta == 0) return;
    u64 n = nranges(o);
    u64 tmp = base.mem_alloc(usize(n + 1) * 16);
    u64 m = 0;
    for (u64 k = 0; k < n; k++) {
        base.store64(tmp + m * 16, rloc(o, k));
        base.store64(tmp + m * 16 + 8, rlen(o, k));
        m++;
    }
    classes.wr(o + 16, 0);
    for (u64 k = 0; k < m; k++) {
        u64 a = base.load64(tmp + k * 16);
        u64 b = a + base.load64(tmp + k * 16 + 8);
        // Below start, indexes stay, except that a shift down deletes
        // those in [start - d, start), which the shifted ones cover.
        u64 keep = start;
        if (delta < 0) keep = start >= u64(-delta) ? start - u64(-delta) : 0;
        if (a < keep) {
            u64 e = b < keep ? b : keep;
            add_range(o, a, e - a);
        }
        if (a < start) a = start;
        if (a >= b) continue;
        if (delta > 0) {
            u64 d = u64(delta);
            if (a >= NOT_FOUND - d) continue;
            u64 nb = b > NOT_FOUND - d ? NOT_FOUND : b + d;
            add_range(o, a + d, nb - (a + d));
        } else {
            u64 d = u64(-delta);
            // indexes below d would move below 0: they are deleted
            u64 na = a >= d ? a - d : 0;
            u64 nb = b >= d ? b - d : 0;
            if (nb > na) add_range(o, na, nb - na);
        }
    }
    base.mem_free(tmp);
}

// ---- NSArray's index-set methods ---------------------------------------------------------------

extern "C" u64 quasar_NSArray_objectsAtIndexes(u64 a, u64 cmd, u64 s) {
    if (s == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSArray objectsAtIndexes:]: index set cannot be nil");
    u64 n = u64(array.count(a));
    u64 last = quasar_NSIndexSet_lastIndex(s, cmd);
    if (last != NOT_FOUND && last >= n) {
        fcollect.raise_text(fbase.RANGE, "*** -[NSArray objectsAtIndexes:]: index ", last, " beyond bounds [0 .. ", n == 0 ? 0 : n - 1, "]");
    }
    u64 r = fcollect.empty_array(true);
    for (u64 k = 0; k < nranges(s); k++) {
        for (u64 i = rloc(s, k); i < rloc(s, k) + rlen(s, k); i++) array.quasar_CFArrayAppendValue(r, array.value(a, base.int64(i)));
    }
    u64 c = array.quasar_CFArrayCreateCopy(0, r);
    object.release(r);
    return fbase.ar(c);
}
extern "C" void quasar_NSMutableArray_removeObjectsAtIndexes(u64 a, u64 cmd, u64 s) {
    fcollect.need_mutable(a, "removeObjectsAtIndexes:");
    if (s == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSMutableArray removeObjectsAtIndexes:]: index set cannot be nil");
    u64 n = u64(array.count(a));
    u64 last = quasar_NSIndexSet_lastIndex(s, cmd);
    if (last != NOT_FOUND && last >= n) {
        fcollect.raise_text(fbase.RANGE, "*** -[NSMutableArray removeObjectsAtIndexes:]: index ", last, " in index set beyond bounds [0 .. ", n == 0 ? 0 : n - 1, "]");
    }
    u64 k = nranges(s);
    while (k > 0) {
        k--;
        u64 i = rloc(s, k) + rlen(s, k);
        while (i > rloc(s, k)) {
            i--;
            array.quasar_CFArrayRemoveValueAtIndex(a, base.int64(i));
        }
    }
}
// ^BOOL(id obj, NSUInteger idx, BOOL *stop)
extern "C" u64 quasar_NSArray_indexesOfObjectsPassingTest(u64 a, u64 cmd, u64 block) {
    u64 r = iset_new(fbase.cls(fbase.NSINDEXSET));
    i64 n = array.count(a);
    for (i64 i = 0; i < n && i < array.count(a); i++) {
        u8 stop = 0;
        u64 keep = 0;
        unsafe { keep = dispatch.call4(fcollect.invoke(block), block, array.value(a, i), u64(i), u64(addr(&mut stop))); }
        if ((keep & 0xff) != 0) add_range(r, u64(i), 1);
        if (stop != 0) break;
    }
    return fbase.ar(r);
}

// ---- installing ---------------------------------------------------------------------------------

public void install() {
    u64 root = nsobject.class_object();
    u64 ns = fbase.define("NSSet", root, 0, 8);
    u64 ms = fbase.define("NSMutableSet", ns, 0, 8);
    u64 cfs = fbase.define("__NSCFSet", ms, base.class_word(base.TYPE_SET), 8);
    u64 cs = fbase.define("NSCountedSet", ms, 0, 8);
    u64 cfb = fbase.define("__NSCFBag", cs, base.class_word(base.TYPE_BAG), 8);
    fbase.set_cls(fbase.NSSET, ns);
    fbase.set_cls(fbase.NSMUTABLESET, ms);
    fbase.set_cls(fbase.NSCFSET, cfs);
    fbase.set_cls(fbase.NSCOUNTEDSET, cs);
    fbase.set_cls(fbase.NSCFBAG, cfb);
    fbase.bridged(cfs);
    fbase.bridged(cfb);
    fbase.cm(ns, "set", "@16@0:8", base.fn_addr(quasar_NSSet_set));
    fbase.cm(ns, "setWithObject:", "@24@0:8@16", base.fn_addr(quasar_NSSet_setWithObject));
    fbase.cm(ns, "setWithObjects:count:", "@32@0:8r^@16Q24", base.fn_addr(quasar_NSSet_setWithObjectsCount));
    fbase.cm(ns, "setWithArray:", "@24@0:8@16", base.fn_addr(quasar_NSSet_setWithArray));
    fbase.cm(ns, "setWithSet:", "@24@0:8@16", base.fn_addr(quasar_NSSet_setWithSet));
    fbase.cm(ms, "setWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableSet_setWithCapacity));
    fbase.im(ns, "init", "@16@0:8", base.fn_addr(quasar_NSSet_init));
    fbase.im(ns, "initWithObjects:count:", "@32@0:8r^@16Q24", base.fn_addr(quasar_NSSet_initWithObjectsCount));
    fbase.im(ns, "initWithArray:", "@24@0:8@16", base.fn_addr(quasar_NSSet_initWithArray));
    fbase.im(ns, "initWithSet:", "@24@0:8@16", base.fn_addr(quasar_NSSet_initWithSet));
    fbase.im(ms, "initWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableSet_initWithCapacity));
    fbase.im(ns, "count", "Q16@0:8", base.fn_addr(quasar_NSSet_count));
    fbase.im(ns, "member:", "@24@0:8@16", base.fn_addr(quasar_NSSet_member));
    fbase.im(ns, "containsObject:", "c24@0:8@16", base.fn_addr(quasar_NSSet_containsObject));
    fbase.im(ns, "anyObject", "@16@0:8", base.fn_addr(quasar_NSSet_anyObject));
    fbase.im(ns, "allObjects", "@16@0:8", base.fn_addr(quasar_NSSet_allObjects));
    fbase.im(ns, "objectEnumerator", "@16@0:8", base.fn_addr(quasar_NSSet_objectEnumerator));
    fbase.im(ns, "countByEnumeratingWithState:objects:count:", "Q40@0:8^v16^@24Q32", base.fn_addr(quasar_NSSet_countByEnumerating));
    fbase.im(ns, "isEqualToSet:", "c24@0:8@16", base.fn_addr(quasar_NSSet_isEqualToSet));
    fbase.im(ns, "isSubsetOfSet:", "c24@0:8@16", base.fn_addr(quasar_NSSet_isSubsetOfSet));
    fbase.im(ns, "intersectsSet:", "c24@0:8@16", base.fn_addr(quasar_NSSet_intersectsSet));
    fbase.im(ns, "setByAddingObject:", "@24@0:8@16", base.fn_addr(quasar_NSSet_setByAddingObject));
    fbase.im(ns, "setByAddingObjectsFromSet:", "@24@0:8@16", base.fn_addr(quasar_NSSet_setByAddingObjectsFromSet));
    fbase.im(ns, "setByAddingObjectsFromArray:", "@24@0:8@16", base.fn_addr(quasar_NSSet_setByAddingObjectsFromArray));
    fbase.im(ns, "enumerateObjectsUsingBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSSet_enumerateObjectsUsingBlock));
    fbase.im(ns, "objectsPassingTest:", "@24@0:8@?16", base.fn_addr(quasar_NSSet_objectsPassingTest));
    fbase.im(ns, "makeObjectsPerformSelector:", "v24@0:8:16", base.fn_addr(quasar_NSSet_makeObjectsPerformSelector));
    fbase.im(ns, "copy", "@16@0:8", base.fn_addr(quasar_NSSet_copy));
    fbase.im(ns, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSSet_copyWithZone));
    fbase.im(ns, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSSet_mutableCopy));
    fbase.im(ns, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSSet_mutableCopyWithZone));
    fbase.im(ms, "addObject:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_addObject));
    fbase.im(ms, "removeObject:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_removeObject));
    fbase.im(ms, "removeAllObjects", "v16@0:8", base.fn_addr(quasar_NSMutableSet_removeAllObjects));
    fbase.im(ms, "addObjectsFromArray:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_addObjectsFromArray));
    fbase.im(ms, "unionSet:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_unionSet));
    fbase.im(ms, "minusSet:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_minusSet));
    fbase.im(ms, "intersectSet:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_intersectSet));
    fbase.im(ms, "setSet:", "v24@0:8@16", base.fn_addr(quasar_NSMutableSet_setSet));
    fbase.im(cs, "countForObject:", "Q24@0:8@16", base.fn_addr(quasar_NSCountedSet_countForObject));

    u64 os = fbase.define("NSOrderedSet", root, 0, OSET_SIZE);
    u64 mos = fbase.define("NSMutableOrderedSet", os, 0, OSET_SIZE);
    fbase.set_cls(fbase.NSORDEREDSET, os);
    fbase.set_cls(fbase.NSMUTABLEORDEREDSET, mos);
    fbase.cm(os, "orderedSet", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_orderedSet));
    fbase.cm(os, "orderedSetWithObject:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_orderedSetWithObject));
    fbase.cm(os, "orderedSetWithObjects:count:", "@32@0:8r^@16Q24", base.fn_addr(quasar_NSOrderedSet_orderedSetWithObjectsCount));
    fbase.cm(os, "orderedSetWithArray:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_orderedSetWithCollection));
    fbase.cm(os, "orderedSetWithSet:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_orderedSetWithCollection));
    fbase.cm(os, "orderedSetWithOrderedSet:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_orderedSetWithCollection));
    fbase.cm(mos, "orderedSetWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableOrderedSet_orderedSetWithCapacity));
    fbase.im(os, "init", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_init));
    fbase.im(os, "initWithObjects:count:", "@32@0:8r^@16Q24", base.fn_addr(quasar_NSOrderedSet_initWithObjectsCount));
    fbase.im(os, "initWithArray:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_initWithCollection));
    fbase.im(os, "initWithSet:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_initWithCollection));
    fbase.im(os, "initWithOrderedSet:", "@24@0:8@16", base.fn_addr(quasar_NSOrderedSet_initWithCollection));
    fbase.im(mos, "initWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableOrderedSet_initWithCapacity));
    fbase.im(os, "dealloc", "v16@0:8", base.fn_addr(quasar_NSOrderedSet_dealloc));
    fbase.im(os, "count", "Q16@0:8", base.fn_addr(quasar_NSOrderedSet_count));
    fbase.im(os, "objectAtIndex:", "@24@0:8Q16", base.fn_addr(quasar_NSOrderedSet_objectAtIndex));
    fbase.im(os, "objectAtIndexedSubscript:", "@24@0:8Q16", base.fn_addr(quasar_NSOrderedSet_objectAtIndex));
    fbase.im(os, "indexOfObject:", "Q24@0:8@16", base.fn_addr(quasar_NSOrderedSet_indexOfObject));
    fbase.im(os, "containsObject:", "c24@0:8@16", base.fn_addr(quasar_NSOrderedSet_containsObject));
    fbase.im(os, "firstObject", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_firstObject));
    fbase.im(os, "lastObject", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_lastObject));
    fbase.im(os, "array", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_array));
    fbase.im(os, "set", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_set));
    fbase.im(os, "objectEnumerator", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_objectEnumerator));
    fbase.im(os, "reverseObjectEnumerator", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_reverseObjectEnumerator));
    fbase.im(os, "countByEnumeratingWithState:objects:count:", "Q40@0:8^v16^@24Q32", base.fn_addr(quasar_NSOrderedSet_countByEnumerating));
    fbase.im(os, "isEqualToOrderedSet:", "c24@0:8@16", base.fn_addr(quasar_NSOrderedSet_isEqualToOrderedSet));
    fbase.im(os, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSOrderedSet_isEqual));
    fbase.im(os, "hash", "Q16@0:8", base.fn_addr(quasar_NSOrderedSet_hash));
    fbase.im(os, "description", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_description));
    fbase.im(os, "copy", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_copy));
    fbase.im(os, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSOrderedSet_copyWithZone));
    fbase.im(os, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSOrderedSet_mutableCopy));
    fbase.im(os, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSOrderedSet_mutableCopyWithZone));
    fbase.im(os, "enumerateObjectsUsingBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSOrderedSet_enumerateObjectsUsingBlock));
    fbase.im(mos, "addObject:", "v24@0:8@16", base.fn_addr(quasar_NSMutableOrderedSet_addObject));
    fbase.im(mos, "addObjectsFromArray:", "v24@0:8@16", base.fn_addr(quasar_NSMutableOrderedSet_addObjectsFromArray));
    fbase.im(mos, "insertObject:atIndex:", "v32@0:8@16Q24", base.fn_addr(quasar_NSMutableOrderedSet_insertObjectAtIndex));
    fbase.im(mos, "removeObject:", "v24@0:8@16", base.fn_addr(quasar_NSMutableOrderedSet_removeObject));
    fbase.im(mos, "removeObjectAtIndex:", "v24@0:8Q16", base.fn_addr(quasar_NSMutableOrderedSet_removeObjectAtIndex));
    fbase.im(mos, "removeAllObjects", "v16@0:8", base.fn_addr(quasar_NSMutableOrderedSet_removeAllObjects));
    fbase.im(mos, "replaceObjectAtIndex:withObject:", "v32@0:8Q16@24", base.fn_addr(quasar_NSMutableOrderedSet_replaceObjectAtIndex));
    fbase.im(mos, "setObject:atIndexedSubscript:", "v32@0:8@16Q24", base.fn_addr(quasar_NSMutableOrderedSet_setObjectAtIndexedSubscript));
    fbase.im(mos, "exchangeObjectAtIndex:withObjectAtIndex:", "v32@0:8Q16Q24", base.fn_addr(quasar_NSMutableOrderedSet_exchange));

    u64 xs = fbase.define("NSIndexSet", root, 0, ISET_SIZE);
    u64 mis = fbase.define("NSMutableIndexSet", xs, 0, ISET_SIZE);
    fbase.set_cls(fbase.NSINDEXSET, xs);
    fbase.set_cls(fbase.NSMUTABLEINDEXSET, mis);
    fbase.cm(xs, "indexSet", "@16@0:8", base.fn_addr(quasar_NSIndexSet_indexSet));
    fbase.cm(xs, "indexSetWithIndex:", "@24@0:8Q16", base.fn_addr(quasar_NSIndexSet_indexSetWithIndex));
    fbase.cm(xs, "indexSetWithIndexesInRange:", "@32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSIndexSet_indexSetWithIndexesInRange));
    fbase.im(xs, "init", "@16@0:8", base.fn_addr(quasar_NSIndexSet_init));
    fbase.im(xs, "initWithIndex:", "@24@0:8Q16", base.fn_addr(quasar_NSIndexSet_initWithIndex));
    fbase.im(xs, "initWithIndexesInRange:", "@32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSIndexSet_initWithIndexesInRange));
    fbase.im(xs, "initWithIndexSet:", "@24@0:8@16", base.fn_addr(quasar_NSIndexSet_initWithIndexSet));
    fbase.im(xs, "dealloc", "v16@0:8", base.fn_addr(quasar_NSIndexSet_dealloc));
    fbase.im(xs, "count", "Q16@0:8", base.fn_addr(quasar_NSIndexSet_count));
    fbase.im(xs, "firstIndex", "Q16@0:8", base.fn_addr(quasar_NSIndexSet_firstIndex));
    fbase.im(xs, "lastIndex", "Q16@0:8", base.fn_addr(quasar_NSIndexSet_lastIndex));
    fbase.im(xs, "indexGreaterThanIndex:", "Q24@0:8Q16", base.fn_addr(quasar_NSIndexSet_indexGreaterThanIndex));
    fbase.im(xs, "indexGreaterThanOrEqualToIndex:", "Q24@0:8Q16", base.fn_addr(quasar_NSIndexSet_indexGreaterThanOrEqualToIndex));
    fbase.im(xs, "indexLessThanIndex:", "Q24@0:8Q16", base.fn_addr(quasar_NSIndexSet_indexLessThanIndex));
    fbase.im(xs, "indexLessThanOrEqualToIndex:", "Q24@0:8Q16", base.fn_addr(quasar_NSIndexSet_indexLessThanOrEqualToIndex));
    fbase.im(xs, "containsIndex:", "c24@0:8Q16", base.fn_addr(quasar_NSIndexSet_containsIndex));
    fbase.im(xs, "containsIndexesInRange:", "c32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSIndexSet_containsIndexesInRange));
    fbase.im(xs, "containsIndexes:", "c24@0:8@16", base.fn_addr(quasar_NSIndexSet_containsIndexes));
    fbase.im(xs, "intersectsIndexesInRange:", "c32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSIndexSet_intersectsIndexesInRange));
    fbase.im(xs, "countOfIndexesInRange:", "Q32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSIndexSet_countOfIndexesInRange));
    fbase.im(xs, "enumerateIndexesUsingBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSIndexSet_enumerateIndexesUsingBlock));
    fbase.im(xs, "enumerateRangesUsingBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSIndexSet_enumerateRangesUsingBlock));
    fbase.im(xs, "isEqualToIndexSet:", "c24@0:8@16", base.fn_addr(quasar_NSIndexSet_isEqualToIndexSet));
    fbase.im(xs, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSIndexSet_isEqual));
    fbase.im(xs, "hash", "Q16@0:8", base.fn_addr(quasar_NSIndexSet_hash));
    fbase.im(xs, "copy", "@16@0:8", base.fn_addr(quasar_NSIndexSet_copy));
    fbase.im(xs, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSIndexSet_copyWithZone));
    fbase.im(xs, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSIndexSet_mutableCopy));
    fbase.im(xs, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSIndexSet_mutableCopyWithZone));
    fbase.im(xs, "description", "@16@0:8", base.fn_addr(quasar_NSIndexSet_description));
    fbase.im(mis, "addIndex:", "v24@0:8Q16", base.fn_addr(quasar_NSMutableIndexSet_addIndex));
    fbase.im(mis, "addIndexesInRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSMutableIndexSet_addIndexesInRange));
    fbase.im(mis, "addIndexes:", "v24@0:8@16", base.fn_addr(quasar_NSMutableIndexSet_addIndexes));
    fbase.im(mis, "removeIndex:", "v24@0:8Q16", base.fn_addr(quasar_NSMutableIndexSet_removeIndex));
    fbase.im(mis, "removeIndexesInRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSMutableIndexSet_removeIndexesInRange));
    fbase.im(mis, "removeIndexes:", "v24@0:8@16", base.fn_addr(quasar_NSMutableIndexSet_removeIndexes));
    fbase.im(mis, "removeAllIndexes", "v16@0:8", base.fn_addr(quasar_NSMutableIndexSet_removeAllIndexes));
    fbase.im(mis, "shiftIndexesStartingAtIndex:by:", "v32@0:8Q16q24", base.fn_addr(quasar_NSMutableIndexSet_shift));

    u64 na = fbase.cls(fbase.NSARRAY);
    fbase.im(na, "objectsAtIndexes:", "@24@0:8@16", base.fn_addr(quasar_NSArray_objectsAtIndexes));
    fbase.im(na, "indexesOfObjectsPassingTest:", "@24@0:8@?16", base.fn_addr(quasar_NSArray_indexesOfObjectsPassingTest));
    fbase.im(fbase.cls(fbase.NSMUTABLEARRAY), "removeObjectsAtIndexes:", "v24@0:8@16", base.fn_addr(quasar_NSMutableArray_removeObjectsAtIndexes));
}
