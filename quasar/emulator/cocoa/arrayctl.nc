// emulator.cocoa.arrayctl: NSObjectController and NSArrayController
// (docs/APPKIT.md A11c, AD-14), from Apple's documentation of the two
// classes and the "Cocoa Bindings Programming Topics".
//
// NSObjectController (an NSController) manages one content object:
// content / setContent:, -initWithContent:, objectClass (the class of
// newObject; NSMutableDictionary when none is set), newObject (+1, an
// instance of objectClass made with init), add: (newObject added),
// addObject: (it becomes the content), remove: and removeObject: (the
// content removed), canAdd and canRemove (editable, and for removing a
// selection), isEditable (YES by default), automaticallyPreparesContent
// (NO) with prepareContent (a new object for nil content; also done
// after loading from a nib when the flag is set), selectedObjects (the
// content, or none) and selection.
//
// selection is a proxy, key-value coding and observing compliant, for
// the selected objects: for a key it answers NSNoSelectionMarker with no
// selection, the object's value with one, and with several their common
// value, or NSMultipleValuesMarker when they differ (always the marker
// with alwaysUsesMultipleValuesMarker); a value set through it is set on
// every selected object. Its observers hear of a key when the selection
// changes and when a selected object's value for the key changes (the
// proxy observes the selected objects for the keys it has answered).
// Quasar observes one key after selection ("selection.name"); a longer
// key path is answered (valueForKeyPath:) but observed to its first key.
//
// NSArrayController manages an array: content (an array; Quasar keeps
// its own mutable copy), arrangedObjects (the content filtered by
// filterPredicate and sorted by sortDescriptors, arranged again by
// rearrangeObjects, by changes to the content, to the predicate or to the
// descriptors), arrangeObjects: (an array arranged so), selectionIndexes
// (indexes of arrangedObjects) with setSelectionIndexes:,
// selectionIndex, setSelectionIndex:, selectedObjects, setSelectedObjects:,
// addObject:, addObjects:, removeObject:, removeObjects:,
// insertObject:atArrangedObjectIndex:, removeObjectAtArrangedObjectIndex:,
// removeObjectsAtArrangedObjectIndexes:, add:, insert: (at the selection
// index, or at the end), remove: (the selected objects), canInsert,
// selectNext:, selectPrevious:, canSelectNext, canSelectPrevious, and the
// flags avoidsEmptySelection, preservesSelection, selectsInsertedObjects,
// clearsFilterPredicateOnInsertion (YES by default),
// alwaysUsesMultipleValuesMarker, automaticallyRearrangesObjects (NO).
// Quasar's readings: objects are added at once (Apple defers add: to the
// run loop); after any change the objects are arranged again (with
// automaticallyRearrangesObjects too, Quasar arranges again only on those
// changes, not on changes to the objects' values); objects are compared
// by identity; a preserved selection keeps the selected objects that are
// still arranged; an empty selection with avoidsEmptySelection becomes the
// first object.
//
// Changes are announced to key-value observers by the controller itself
// for content, arrangedObjects, selectionIndexes, selectionIndex,
// selectedObjects, sortDescriptors and filterPredicate (no automatic
// notification for those keys); objects added or removed through the
// controller are set back through a content binding (bindings.nc).
//
// In nibs: NSEditable, NSAutomaticallyPreparesContent, NSObjectClassName
// (resolved when newObject is made), NSDeclaredKeys (Interface Builder's
// list of keys; read and not applied), _NSManagedProxy (Core Data's
// managed object context placeholder, an entry with no keys; read and not
// applied: Quasar has no Core Data) and, for an array controller,
// NSAvoidsEmptySelection, NSPreservesSelection, NSSelectsInsertedObjects,
// NSClearsFilterPredicateOnInsertion, NSFilterRestrictsInsertion (kept;
// Quasar's insertions do not check the predicate),
// NSAlwaysUsesMultipleValuesMarker, NSAutomaticallyRearrangesObjects.
// Interface Builder writes these flags only when they are YES: an absent
// key is NO.
@mode(controlled) module emulator.cocoa.arrayctl;
import emulator.cocoa.bindctl;
import emulator.cocoa.bindings;
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibviews as nv;
import emulator.libraries.cf.base;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
void swap(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v);
    if (old != 0) fbase.release(old);
}
u64 cf(str s) { return fbase.ar(string.from_str(s)); }
u64 count(u64 a) { return a == 0 ? 0 : msg.send0(a, sel("count")); }
u64 item(u64 a, u64 i) { return msg.send1(a, sel("objectAtIndex:"), i); }
bool is_null(u64 v) { return v == 0 || v == number.null_obj(); }
bool same(u64 a, u64 b) {
    if (is_null(a) || is_null(b)) return is_null(a) && is_null(b);
    return a == b || msg.send1_bool(a, sel("isEqual:"), b);
}
void will(u64 o, str key) { u64 x = msg.send1(o, sel("willChangeValueForKey:"), cf(key)); }
void did(u64 o, str key) { u64 x = msg.send1(o, sel("didChangeValueForKey:"), cf(key)); }
void will_k(u64 o, u64 key) { u64 x = msg.send1(o, sel("willChangeValueForKey:"), key); }
void did_k(u64 o, u64 key) { u64 x = msg.send1(o, sel("didChangeValueForKey:"), key); }
constexpr u64 NOT_FOUND = 0x7fffffffffffffff;

extern "C" u64 quasar_arrayctl_stub_4(u64 o, u64 s, u64 a, u64 b, u64 c, u64 d) { return o; }
// addObserver:forKeyPath:options:context: (options 0, context 0).
void observe(u64 obj, u64 observer, u64 key) {
    u64 s = sel("addObserver:forKeyPath:options:context:");
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64) f = quasar_arrayctl_stub_4;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(obj, s);
        u64 x = f(obj, s, observer, key, 0, 0);
    }
}
void unobserve(u64 obj, u64 observer, u64 key) { u64 x = msg.send2(obj, sel("removeObserver:forKeyPath:"), observer, key); }

// ---- classes and layout --------------------------------------------------------------------------

static u64[3] CLS = {};   // NSObjectController, NSArrayController, _QuasarSelectionProxy
u64 cls(usize i) { unsafe { return CLS[i]; } }
bool is_array(u64 c) { return fbase.kind_of(c, cls(1)); }

// After NSController (+8 its editors): +16 content (retained; an array
// controller's own NSMutableArray, or 0), +24 objectClass (or 0), +32
// flags, +40 the selection proxy, +48 arrangedObjects (NSArray), +56
// selectionIndexes (NSIndexSet), +64 sortDescriptors, +72 filterPredicate,
// +80 the object class's name from a nib (or 0).
constexpr u32 C_SIZE = 88;
constexpr u64 F_EDITABLE = 1;
constexpr u64 F_PREPARES = 2;
constexpr u64 F_AVOIDS_EMPTY = 4;
constexpr u64 F_PRESERVES = 8;
constexpr u64 F_SELECTS_INSERTED = 16;
constexpr u64 F_CLEARS_FILTER = 32;
constexpr u64 F_ALWAYS_MULTIPLE = 64;
constexpr u64 F_REARRANGES = 128;
constexpr u64 F_FILTER_RESTRICTS = 256;
bool flag(u64 c, u64 f) { return (rd(c, 32) & f) != 0; }
void set_flag(u64 c, u64 f, bool on) { wr(c, 32, on ? (rd(c, 32) | f) : (rd(c, 32) & ~f)); }

// _QuasarSelectionProxy: +8 the controller (not retained), +16 the keys it
// has answered (NSMutableArray), +24 the objects it observes (NSMutableArray).
constexpr u32 P_SIZE = 32;

u64 new_marray() { return msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("alloc")), sel("init")); }
u64 empty_set() { return msg.send0(fbase.cls(fbase.NSINDEXSET), sel("indexSet")); }

// ---- the selection proxy -------------------------------------------------------------------------

// The controller's selected objects (+0).
u64 selected(u64 c) {
    if (is_array(c)) {
        u64 a = rd(c, 48);
        u64 ix = rd(c, 56);
        if (a == 0 || ix == 0) return msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
        return msg.send1(a, sel("objectsAtIndexes:"), ix);
    }
    u64 o = rd(c, 16);
    if (o == 0) return msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
    return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithObject:"), o);
}
// Observes the selected objects for the keys the proxy has answered (and
// no longer the objects it observed before).
void reobserve(u64 p) {
    u64 keys = rd(p, 16);
    u64 old = rd(p, 24);
    for (u64 i = 0; i < count(old); i++) {
        for (u64 k = 0; k < count(keys); k++) unobserve(item(old, i), p, item(keys, k));
    }
    u64 x = msg.send0(old, sel("removeAllObjects"));
    u64 c = rd(p, 8);
    if (c == 0) return;
    u64 now = selected(c);
    x = msg.send1(old, sel("addObjectsFromArray:"), now);
    for (u64 i = 0; i < count(now); i++) {
        for (u64 k = 0; k < count(keys); k++) observe(item(now, i), p, item(keys, k));
    }
}
// The selection changed: observe the new objects, tell the observers of
// every key answered.
void selection_changed(u64 c) {
    u64 p = rd(c, 40);
    if (p == 0) return;
    u64 keys = msg.send0(rd(p, 16), sel("copy"));
    for (u64 k = 0; k < count(keys); k++) will_k(p, item(keys, k));
    reobserve(p);
    for (u64 k = 0; k < count(keys); k++) did_k(p, item(keys, k));
    fbase.release(keys);
}
// The value for key path (a string) of the selection.
u64 selection_value(u64 p, u64 path, bool is_path) {
    u64 c = rd(p, 8);
    if (c == 0) return bindings.marker(bindings.NOT_APPLICABLE);
    u64 objs = selected(c);
    u64 n = count(objs);
    if (n == 0) return bindings.marker(bindings.NO_SELECTION);
    // The first key is observed from now on.
    u64 key = path;
    if (is_path) {
        i64 len = string.length(path);
        for (i64 i = 0; i < len; i++) {
            if (string.at(path, i) == 0x2e) {
                key = msg.send1(path, sel("substringToIndex:"), bitcast::<u64>(i));
                break;
            }
        }
    }
    if (!msg.send1_bool(rd(p, 16), sel("containsObject:"), key)) {
        u64 k = msg.send0(key, sel("copy"));
        u64 x = msg.send1(rd(p, 16), sel("addObject:"), k);
        fbase.release(k);
        for (u64 i = 0; i < count(rd(p, 24)); i++) observe(item(rd(p, 24), i), p, k);
    }
    str<'static> get = is_path ? "valueForKeyPath:" : "valueForKey:";
    if (n > 1 && flag(c, F_ALWAYS_MULTIPLE)) return bindings.marker(bindings.MULTIPLE_VALUES);
    u64 first = msg.send1(item(objs, 0), sel(get), path);
    for (u64 i = 1; i < n; i++) {
        if (!same(first, msg.send1(item(objs, i), sel(get), path))) return bindings.marker(bindings.MULTIPLE_VALUES);
    }
    return first;
}
extern "C" u64 quasar_QuasarSelectionProxy_valueForKey(u64 p, u64 cmd, u64 key) { return key == 0 ? 0 : selection_value(p, key, false); }
extern "C" u64 quasar_QuasarSelectionProxy_valueForKeyPath(u64 p, u64 cmd, u64 path) { return path == 0 ? 0 : selection_value(p, path, true); }
void set_selection_value(u64 p, u64 v, u64 path, bool is_path) {
    u64 c = rd(p, 8);
    if (c == 0) return;
    u64 objs = selected(c);
    str<'static> set = is_path ? "setValue:forKeyPath:" : "setValue:forKey:";
    for (u64 i = 0; i < count(objs); i++) u64 x = msg.send2(item(objs, i), sel(set), v, path);
}
extern "C" void quasar_QuasarSelectionProxy_setValueForKey(u64 p, u64 cmd, u64 v, u64 key) { set_selection_value(p, v, key, false); }
extern "C" void quasar_QuasarSelectionProxy_setValueForKeyPath(u64 p, u64 cmd, u64 v, u64 path) { set_selection_value(p, v, path, true); }
// A selected object's value changed: the proxy's observers hear of it.
extern "C" void quasar_QuasarSelectionProxy_observe(u64 p, u64 cmd, u64 path, u64 obj, u64 change, u64 ctx) {
    will_k(p, path);
    did_k(p, path);
}
extern "C" u8 quasar_QuasarSelectionProxy_automaticallyNotifies(u64 c, u64 cmd, u64 key) { return 0; }
extern "C" void quasar_QuasarSelectionProxy_dealloc(u64 p, u64 cmd) {
    wr(p, 8, 0);
    reobserve(p);
    fbase.release(rd(p, 16));
    fbase.release(rd(p, 24));
    nsobject.dispose(p);
}
u64 make_proxy(u64 c) {
    u64 p = nsobject.create(cls(2), 0);
    wr(p, 8, c);
    wr(p, 16, new_marray());
    wr(p, 24, new_marray());
    return p;
}

// ---- NSObjectController ---------------------------------------------------------------------------

// The common set-up of both controllers' initializers.
u64 setup(u64 c, u64 flags) {
    wr(c, 32, flags);
    wr(c, 40, make_proxy(c));
    if (is_array(c)) {
        wr(c, 16, new_marray());
        wr(c, 48, msg.send0(msg.send0(fbase.cls(fbase.NSARRAY), sel("alloc")), sel("init")));
        wr(c, 56, msg.send0(msg.send0(fbase.cls(fbase.NSINDEXSET), sel("alloc")), sel("init")));
    }
    return c;
}
constexpr u64 OBJECT_FLAGS = F_EDITABLE;
constexpr u64 ARRAY_FLAGS = F_EDITABLE | F_AVOIDS_EMPTY | F_PRESERVES | F_SELECTS_INSERTED | F_CLEARS_FILTER;
u64 default_flags(u64 c) { return is_array(c) ? ARRAY_FLAGS : OBJECT_FLAGS; }

extern "C" u64 quasar_NSObjectController_init(u64 c, u64 cmd) { return setup(c, default_flags(c)); }
extern "C" u64 quasar_NSObjectController_initWithContent(u64 c, u64 cmd, u64 o) {
    setup(c, default_flags(c));
    if (o != 0) u64 x = msg.send1(c, sel("setContent:"), o);
    return c;
}
extern "C" void quasar_NSObjectController_dealloc(u64 c, u64 cmd) {
    u64 p = rd(c, 40);
    if (p != 0) {
        wr(p, 8, 0);
        reobserve(p);
        fbase.release(p);
    }
    for (u64 off = 16; off <= 80; off = off + 8) {
        if (off == 32 || off == 40 || off == 24) continue;
        if (rd(c, off) != 0) fbase.release(rd(c, off));
    }
    bindctl.controller_dealloc(c);
}
extern "C" u64 quasar_NSObjectController_content(u64 c, u64 cmd) { return rd(c, 16); }
extern "C" void quasar_NSObjectController_setContent(u64 c, u64 cmd, u64 o) {
    if (is_array(c)) {
        set_array_content(c, o);
        return;
    }
    will(c, "content");
    will(c, "selectedObjects");
    swap(c, 16, o != 0 ? fbase.retain(o) : 0);
    did(c, "selectedObjects");
    did(c, "content");
    selection_changed(c);
}
extern "C" u64 quasar_NSObjectController_selection(u64 c, u64 cmd) { return rd(c, 40); }
extern "C" u64 quasar_NSObjectController_selectedObjects(u64 c, u64 cmd) { return selected(c); }
extern "C" u64 quasar_NSObjectController_objectClass(u64 c, u64 cmd) {
    if (rd(c, 24) != 0) return rd(c, 24);
    if (rd(c, 80) != 0) {
        u64 k = nibcoder.class_for_name(rd(c, 80));
        if (k != 0) return k;
    }
    return fbase.cls(fbase.NSMUTABLEDICTIONARY);
}
extern "C" void quasar_NSObjectController_setObjectClass(u64 c, u64 cmd, u64 k) { wr(c, 24, k); }
// +1, as its name says.
extern "C" u64 quasar_NSObjectController_newObject(u64 c, u64 cmd) {
    u64 k = msg.send0(c, sel("objectClass"));
    return msg.send0(msg.send0(k, sel("alloc")), sel("init"));
}
extern "C" u8 quasar_NSObjectController_isEditable(u64 c, u64 cmd) { return flag(c, F_EDITABLE) ? 1 : 0; }
extern "C" void quasar_NSObjectController_setEditable(u64 c, u64 cmd, u8 b) {
    will(c, "canAdd");
    will(c, "canRemove");
    set_flag(c, F_EDITABLE, b != 0);
    did(c, "canRemove");
    did(c, "canAdd");
}
extern "C" u8 quasar_NSObjectController_automaticallyPreparesContent(u64 c, u64 cmd) { return flag(c, F_PREPARES) ? 1 : 0; }
extern "C" void quasar_NSObjectController_setAutomaticallyPreparesContent(u64 c, u64 cmd, u8 b) { set_flag(c, F_PREPARES, b != 0); }
extern "C" void quasar_NSObjectController_prepareContent(u64 c, u64 cmd) {
    if (is_array(c)) {
        u64 e = msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
        u64 x = msg.send1(c, sel("setContent:"), e);
        return;
    }
    u64 o = msg.send0(c, sel("newObject"));
    u64 x = msg.send1(c, sel("setContent:"), o);
    fbase.release(o);
}
extern "C" void quasar_NSObjectController_awakeFromNib(u64 c, u64 cmd) {
    // (An array controller always has content: Quasar's own array.)
    if (!is_array(c) && flag(c, F_PREPARES) && rd(c, 16) == 0) u64 x = msg.send0(c, sel("prepareContent"));
}
extern "C" u8 quasar_NSObjectController_canAdd(u64 c, u64 cmd) { return flag(c, F_EDITABLE) ? 1 : 0; }
extern "C" u8 quasar_NSObjectController_canRemove(u64 c, u64 cmd) { return flag(c, F_EDITABLE) && count(selected(c)) > 0 ? 1 : 0; }
extern "C" void quasar_NSObjectController_addObject(u64 c, u64 cmd, u64 o) {
    u64 x = msg.send1(c, sel("setContent:"), o);
    bindings.content_changed(c);
}
extern "C" void quasar_NSObjectController_removeObject(u64 c, u64 cmd, u64 o) {
    if (o == 0 || o != rd(c, 16)) return;
    u64 x = msg.send1(c, sel("setContent:"), 0);
    bindings.content_changed(c);
}
extern "C" void quasar_NSObjectController_add(u64 c, u64 cmd, u64 sender) {
    if (!msg.send0_bool(c, sel("canAdd"))) return;
    u64 o = msg.send0(c, sel("newObject"));
    u64 x = msg.send1(c, sel("addObject:"), o);
    fbase.release(o);
}
extern "C" void quasar_NSObjectController_remove(u64 c, u64 cmd, u64 sender) {
    if (!msg.send0_bool(c, sel("canRemove"))) return;
    u64 x = msg.send1(c, sel("removeObject:"), rd(c, 16));
}
// What a content binding sets back: the content (an array controller's
// as an array).
extern "C" u64 quasar_NSObjectController_boundContent(u64 c, u64 cmd) {
    if (is_array(c)) return fbase.ar(msg.send0(rd(c, 16), sel("copy")));
    return rd(c, 16);
}
extern "C" void quasar_NSObjectController_setBoundContent(u64 c, u64 cmd, u64 o) { u64 x = msg.send1(c, sel("setContent:"), o); }
// The keys the controllers announce themselves.
extern "C" u8 quasar_NSObjectController_automaticallyNotifies(u64 k, u64 cmd, u64 key) {
    str<'static>[7] manual = {"content", "arrangedObjects", "selectionIndexes", "selectionIndex", "selectedObjects", "sortDescriptors", "filterPredicate"};
    for (usize i = 0; i < 7; i++) {
        if (nv.text_is(key, manual[i])) return 0;
    }
    return 1;
}

// ---- NSArrayController ----------------------------------------------------------------------------

// arr arranged: filtered, then sorted (+0).
u64 arranged_from(u64 c, u64 arr) {
    u64 a = arr != 0 ? arr : msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
    if (rd(c, 72) != 0) a = msg.send1(a, sel("filteredArrayUsingPredicate:"), rd(c, 72));
    if (count(rd(c, 64)) > 0) a = msg.send1(a, sel("sortedArrayUsingDescriptors:"), rd(c, 64));
    return a;
}
// The indexes in a of the objects of objs (by identity).
u64 indexes_of(u64 a, u64 objs) {
    u64 ix = msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), sel("indexSet"));
    for (u64 i = 0; i < count(objs); i++) {
        u64 at = msg.send1(a, sel("indexOfObjectIdenticalTo:"), item(objs, i));
        if (at != NOT_FOUND) u64 x = msg.send1(ix, sel("addIndex:"), at);
    }
    return ix;
}
// ix without the indexes past n; the first index when it is empty, there
// are objects and the controller avoids an empty selection.
u64 fit(u64 c, u64 ix, u64 n) {
    u64 out = msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), sel("indexSet"));
    if (ix != 0) {
        u64 i = msg.send0(ix, sel("firstIndex"));
        while (i != NOT_FOUND && i < n) {
            u64 x = msg.send1(out, sel("addIndex:"), i);
            i = msg.send1(ix, sel("indexGreaterThanIndex:"), i);
        }
    }
    if (count(out) == 0 && n > 0 && flag(c, F_AVOIDS_EMPTY)) u64 x = msg.send1(out, sel("addIndex:"), 0);
    return out;
}
// Sets the selection (an index set fitted to arrangedObjects); announces
// it when it changed. Returns whether it changed.
bool select(u64 c, u64 ix) {
    u64 f = fit(c, ix, count(rd(c, 48)));
    if (msg.send1_bool(rd(c, 56), sel("isEqualToIndexSet:"), f)) return false;
    will(c, "selectionIndexes");
    will(c, "selectionIndex");
    will(c, "selectedObjects");
    will(c, "canRemove");
    swap(c, 56, msg.send0(f, sel("copy")));
    did(c, "canRemove");
    did(c, "selectedObjects");
    did(c, "selectionIndex");
    did(c, "selectionIndexes");
    selection_changed(c);
    return true;
}
// Arranges the content again, keeping the selection as the flags say.
void arrange(u64 c) {
    u64 before = fbase.retain(selected(c));
    u64 old = fbase.retain(rd(c, 56));
    will(c, "arrangedObjects");
    swap(c, 48, msg.send0(arranged_from(c, rd(c, 16)), sel("copy")));
    did(c, "arrangedObjects");
    u64 ix = flag(c, F_PRESERVES) ? indexes_of(rd(c, 48), before) : old;
    if (!select(c, ix)) selection_changed(c);   // same indexes, maybe other objects
    fbase.release(before);
    fbase.release(old);
}
void set_array_content(u64 c, u64 a) {
    u64 m = a != 0 ? msg.send0(a, sel("mutableCopy")) : new_marray();
    will(c, "content");
    swap(c, 16, m);
    did(c, "content");
    arrange(c);
}
extern "C" u64 quasar_NSArrayController_arrangedObjects(u64 c, u64 cmd) { return rd(c, 48); }
extern "C" u64 quasar_NSArrayController_arrangeObjects(u64 c, u64 cmd, u64 a) { return arranged_from(c, a); }
extern "C" void quasar_NSArrayController_rearrangeObjects(u64 c, u64 cmd) { arrange(c); }
extern "C" u64 quasar_NSArrayController_selectionIndexes(u64 c, u64 cmd) { return rd(c, 56); }
extern "C" u8 quasar_NSArrayController_setSelectionIndexes(u64 c, u64 cmd, u64 ix) { return select(c, ix) ? 1 : 0; }
extern "C" u64 quasar_NSArrayController_selectionIndex(u64 c, u64 cmd) { return msg.send0(rd(c, 56), sel("firstIndex")); }
extern "C" u8 quasar_NSArrayController_setSelectionIndex(u64 c, u64 cmd, u64 i) {
    u64 ix = i == NOT_FOUND ? empty_set() : msg.send1(fbase.cls(fbase.NSINDEXSET), sel("indexSetWithIndex:"), i);
    return select(c, ix) ? 1 : 0;
}
extern "C" u8 quasar_NSArrayController_setSelectedObjects(u64 c, u64 cmd, u64 objs) { return select(c, indexes_of(rd(c, 48), objs)) ? 1 : 0; }
extern "C" u64 quasar_NSArrayController_sortDescriptors(u64 c, u64 cmd) {
    return rd(c, 64) != 0 ? rd(c, 64) : msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
}
extern "C" void quasar_NSArrayController_setSortDescriptors(u64 c, u64 cmd, u64 a) {
    will(c, "sortDescriptors");
    swap(c, 64, a != 0 ? msg.send0(a, sel("copy")) : 0);
    did(c, "sortDescriptors");
    arrange(c);
}
extern "C" u64 quasar_NSArrayController_filterPredicate(u64 c, u64 cmd) { return rd(c, 72); }
extern "C" void quasar_NSArrayController_setFilterPredicate(u64 c, u64 cmd, u64 p) {
    will(c, "filterPredicate");
    swap(c, 72, p != 0 ? fbase.retain(p) : 0);
    did(c, "filterPredicate");
    arrange(c);
}
// After objects were inserted: the filter cleared (when the flag says),
// arranged again, the inserted ones selected (when the flag says); the
// content binding told.
void inserted(u64 c, u64 objs) {
    if (flag(c, F_CLEARS_FILTER) && rd(c, 72) != 0) {
        will(c, "filterPredicate");
        swap(c, 72, 0);
        did(c, "filterPredicate");
    }
    arrange(c);
    if (flag(c, F_SELECTS_INSERTED) && count(objs) > 0) bool b = select(c, indexes_of(rd(c, 48), objs));
    bindings.content_changed(c);
}
void content_will(u64 c) { will(c, "content"); }
void content_did(u64 c) { did(c, "content"); }
extern "C" void quasar_NSArrayController_addObjects(u64 c, u64 cmd, u64 objs) {
    if (count(objs) == 0) return;
    content_will(c);
    u64 x = msg.send1(rd(c, 16), sel("addObjectsFromArray:"), objs);
    content_did(c);
    inserted(c, objs);
}
extern "C" void quasar_NSArrayController_addObject(u64 c, u64 cmd, u64 o) {
    if (o == 0) return;
    quasar_NSArrayController_addObjects(c, 0, msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithObject:"), o));
}
extern "C" void quasar_NSArrayController_insertObjectAtArrangedObjectIndex(u64 c, u64 cmd, u64 o, u64 i) {
    if (o == 0) return;
    u64 a = rd(c, 48);
    u64 at = count(rd(c, 16));
    if (i < count(a)) {
        u64 k = msg.send1(rd(c, 16), sel("indexOfObjectIdenticalTo:"), item(a, i));
        if (k != NOT_FOUND) at = k;
    }
    content_will(c);
    u64 x = msg.send2(rd(c, 16), sel("insertObject:atIndex:"), o, at);
    content_did(c);
    inserted(c, msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithObject:"), o));
}
extern "C" void quasar_NSArrayController_removeObjects(u64 c, u64 cmd, u64 objs) {
    u64 keep = fbase.retain(objs);
    bool any = false;
    content_will(c);
    for (u64 i = 0; i < count(keep); i++) {
        u64 k = msg.send1(rd(c, 16), sel("indexOfObjectIdenticalTo:"), item(keep, i));
        if (k != NOT_FOUND) {
            u64 x = msg.send1(rd(c, 16), sel("removeObjectAtIndex:"), k);
            any = true;
        }
    }
    content_did(c);
    fbase.release(keep);
    if (!any) return;
    arrange(c);
    bindings.content_changed(c);
}
extern "C" void quasar_NSArrayController_removeObject(u64 c, u64 cmd, u64 o) {
    if (o == 0) return;
    quasar_NSArrayController_removeObjects(c, 0, msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithObject:"), o));
}
extern "C" void quasar_NSArrayController_removeObjectsAtArrangedObjectIndexes(u64 c, u64 cmd, u64 ix) {
    quasar_NSArrayController_removeObjects(c, 0, msg.send1(rd(c, 48), sel("objectsAtIndexes:"), fit_plain(ix, count(rd(c, 48)))));
}
// ix without the indexes past n.
u64 fit_plain(u64 ix, u64 n) {
    u64 out = msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), sel("indexSet"));
    u64 i = ix == 0 ? NOT_FOUND : msg.send0(ix, sel("firstIndex"));
    while (i != NOT_FOUND && i < n) {
        u64 x = msg.send1(out, sel("addIndex:"), i);
        i = msg.send1(ix, sel("indexGreaterThanIndex:"), i);
    }
    return out;
}
extern "C" void quasar_NSArrayController_removeObjectAtArrangedObjectIndex(u64 c, u64 cmd, u64 i) {
    if (i >= count(rd(c, 48))) return;
    quasar_NSArrayController_removeObject(c, 0, item(rd(c, 48), i));
}
extern "C" void quasar_NSArrayController_insert(u64 c, u64 cmd, u64 sender) {
    if (!msg.send0_bool(c, sel("canInsert"))) return;
    u64 o = msg.send0(c, sel("newObject"));
    u64 i = msg.send0(rd(c, 56), sel("firstIndex"));
    quasar_NSArrayController_insertObjectAtArrangedObjectIndex(c, 0, o, i == NOT_FOUND ? count(rd(c, 48)) : i);
    fbase.release(o);
}
extern "C" void quasar_NSArrayController_remove(u64 c, u64 cmd, u64 sender) {
    if (!msg.send0_bool(c, sel("canRemove"))) return;
    quasar_NSArrayController_removeObjects(c, 0, selected(c));
}
extern "C" u8 quasar_NSArrayController_canInsert(u64 c, u64 cmd) { return flag(c, F_EDITABLE) ? 1 : 0; }
extern "C" u8 quasar_NSArrayController_canSelectNext(u64 c, u64 cmd) {
    u64 i = msg.send0(rd(c, 56), sel("lastIndex"));
    return i != NOT_FOUND && i + 1 < count(rd(c, 48)) ? 1 : 0;
}
extern "C" u8 quasar_NSArrayController_canSelectPrevious(u64 c, u64 cmd) {
    u64 i = msg.send0(rd(c, 56), sel("firstIndex"));
    return i != NOT_FOUND && i > 0 ? 1 : 0;
}
extern "C" void quasar_NSArrayController_selectNext(u64 c, u64 cmd, u64 sender) {
    if (quasar_NSArrayController_canSelectNext(c, 0) == 0) return;
    u8 b = quasar_NSArrayController_setSelectionIndex(c, 0, msg.send0(rd(c, 56), sel("lastIndex")) + 1);
}
extern "C" void quasar_NSArrayController_selectPrevious(u64 c, u64 cmd, u64 sender) {
    if (quasar_NSArrayController_canSelectPrevious(c, 0) == 0) return;
    u8 b = quasar_NSArrayController_setSelectionIndex(c, 0, msg.send0(rd(c, 56), sel("firstIndex")) - 1);
}

// The flags, as properties.
u8 get_flag(u64 c, u64 f) { return flag(c, f) ? 1 : 0; }
extern "C" u8 quasar_NSArrayController_avoidsEmptySelection(u64 c, u64 cmd) { return get_flag(c, F_AVOIDS_EMPTY); }
extern "C" void quasar_NSArrayController_setAvoidsEmptySelection(u64 c, u64 cmd, u8 b) { set_flag(c, F_AVOIDS_EMPTY, b != 0); }
extern "C" u8 quasar_NSArrayController_preservesSelection(u64 c, u64 cmd) { return get_flag(c, F_PRESERVES); }
extern "C" void quasar_NSArrayController_setPreservesSelection(u64 c, u64 cmd, u8 b) { set_flag(c, F_PRESERVES, b != 0); }
extern "C" u8 quasar_NSArrayController_selectsInsertedObjects(u64 c, u64 cmd) { return get_flag(c, F_SELECTS_INSERTED); }
extern "C" void quasar_NSArrayController_setSelectsInsertedObjects(u64 c, u64 cmd, u8 b) { set_flag(c, F_SELECTS_INSERTED, b != 0); }
extern "C" u8 quasar_NSArrayController_clearsFilterPredicateOnInsertion(u64 c, u64 cmd) { return get_flag(c, F_CLEARS_FILTER); }
extern "C" void quasar_NSArrayController_setClearsFilterPredicateOnInsertion(u64 c, u64 cmd, u8 b) { set_flag(c, F_CLEARS_FILTER, b != 0); }
extern "C" u8 quasar_NSArrayController_alwaysUsesMultipleValuesMarker(u64 c, u64 cmd) { return get_flag(c, F_ALWAYS_MULTIPLE); }
extern "C" void quasar_NSArrayController_setAlwaysUsesMultipleValuesMarker(u64 c, u64 cmd, u8 b) {
    set_flag(c, F_ALWAYS_MULTIPLE, b != 0);
    selection_changed(c);
}
extern "C" u8 quasar_NSArrayController_automaticallyRearrangesObjects(u64 c, u64 cmd) { return get_flag(c, F_REARRANGES); }
extern "C" void quasar_NSArrayController_setAutomaticallyRearrangesObjects(u64 c, u64 cmd, u8 b) { set_flag(c, F_REARRANGES, b != 0); }

// ---- nibs ---------------------------------------------------------------------------------------

extern "C" void quasar_nib_managed_proxy(u64 c, u64 arg) {}
public extern "C" u64 quasar_NSObjectController_initWithCoder(u64 c, u64 cmd, u64 coder) {
    bool array = is_array(c);
    u64 f = 0;
    if (nv.boolean(coder, "NSEditable")) f = f | F_EDITABLE;
    if (nv.boolean(coder, "NSAutomaticallyPreparesContent")) f = f | F_PREPARES;
    if (array) {
        if (nv.boolean(coder, "NSAvoidsEmptySelection")) f = f | F_AVOIDS_EMPTY;
        if (nv.boolean(coder, "NSPreservesSelection")) f = f | F_PRESERVES;
        if (nv.boolean(coder, "NSSelectsInsertedObjects")) f = f | F_SELECTS_INSERTED;
        if (nv.boolean(coder, "NSClearsFilterPredicateOnInsertion")) f = f | F_CLEARS_FILTER;
        if (nv.boolean(coder, "NSFilterRestrictsInsertion")) f = f | F_FILTER_RESTRICTS;
        if (nv.boolean(coder, "NSAlwaysUsesMultipleValuesMarker")) f = f | F_ALWAYS_MULTIPLE;
        if (nv.boolean(coder, "NSAutomaticallyRearrangesObjects")) f = f | F_REARRANGES;
    }
    setup(c, f);
    u64 n = nv.obj(coder, "NSObjectClassName");
    if (n != 0 && !nv.is_string(n)) {
        nv.fail_entry(coder, "NSObjectClassName is not a string");
        return c;
    }
    if (n != 0) wr(c, 80, msg.send0(n, sel("copy")));
    u64 keys = nv.obj(coder, "NSDeclaredKeys");
    if (keys != 0) {
        bool ok = msg.responds(keys, sel("objectAtIndex:"));
        for (u64 i = 0; ok && i < count(keys); i++) ok = nv.is_string(item(keys, i));
        if (!ok) {
            nv.fail_entry(coder, "NSDeclaredKeys is not an array of strings");
            return c;
        }
    }
    u64 mp = nibcoder.owned_entry(coder, "_NSManagedProxy");
    if (mp != 0) bool ok = nibcoder.owned_read(coder, mp, "_NSManagedProxy", base.fn_addr(quasar_nib_managed_proxy), 0);
    return c;
}

// ---- exported symbols -----------------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSObjectController";
        case 1: return "_OBJC_METACLASS_$_NSObjectController";
        case 2: return "_OBJC_CLASS_$_NSArrayController";
        default: return "_OBJC_METACLASS_$_NSArrayController";
    }
}
public u64 address(u32 i) {
    if (i >= COUNT) return 0;
    u64 c = cls(usize(i / 2));
    if (c == 0) return 0;
    return i % 2 == 0 ? c : classes.isa(c);
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) {
            u64 a = address(i);
            if (a == 0) return none;
            return some(a);
        }
    }
    return none;
}
public bool is_data(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 oc = fbase.define("NSObjectController", bindctl.controller_class(), 0, C_SIZE);
    u64 ac = fbase.define("NSArrayController", oc, 0, C_SIZE);
    u64 pc = fbase.define("_QuasarSelectionProxy", root, 0, P_SIZE);
    unsafe {
        CLS[0] = oc;
        CLS[1] = ac;
        CLS[2] = pc;
    }
    fbase.cm(oc, "automaticallyNotifiesObserversForKey:", "c24@0:8@16", base.fn_addr(quasar_NSObjectController_automaticallyNotifies));
    fbase.im(oc, "init", "@16@0:8", base.fn_addr(quasar_NSObjectController_init));
    fbase.im(oc, "initWithContent:", "@24@0:8@16", base.fn_addr(quasar_NSObjectController_initWithContent));
    fbase.im(oc, "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSObjectController_initWithCoder));
    fbase.im(oc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSObjectController_dealloc));
    fbase.im(oc, "awakeFromNib", "v16@0:8", base.fn_addr(quasar_NSObjectController_awakeFromNib));
    fbase.im(oc, "content", "@16@0:8", base.fn_addr(quasar_NSObjectController_content));
    fbase.im(oc, "setContent:", "v24@0:8@16", base.fn_addr(quasar_NSObjectController_setContent));
    fbase.im(oc, "selection", "@16@0:8", base.fn_addr(quasar_NSObjectController_selection));
    fbase.im(oc, "selectedObjects", "@16@0:8", base.fn_addr(quasar_NSObjectController_selectedObjects));
    fbase.im(oc, "objectClass", "#16@0:8", base.fn_addr(quasar_NSObjectController_objectClass));
    fbase.im(oc, "setObjectClass:", "v24@0:8#16", base.fn_addr(quasar_NSObjectController_setObjectClass));
    fbase.im(oc, "newObject", "@16@0:8", base.fn_addr(quasar_NSObjectController_newObject));
    fbase.im(oc, "isEditable", "c16@0:8", base.fn_addr(quasar_NSObjectController_isEditable));
    fbase.im(oc, "setEditable:", "v20@0:8c16", base.fn_addr(quasar_NSObjectController_setEditable));
    fbase.im(oc, "automaticallyPreparesContent", "c16@0:8", base.fn_addr(quasar_NSObjectController_automaticallyPreparesContent));
    fbase.im(oc, "setAutomaticallyPreparesContent:", "v20@0:8c16", base.fn_addr(quasar_NSObjectController_setAutomaticallyPreparesContent));
    fbase.im(oc, "prepareContent", "v16@0:8", base.fn_addr(quasar_NSObjectController_prepareContent));
    fbase.im(oc, "canAdd", "c16@0:8", base.fn_addr(quasar_NSObjectController_canAdd));
    fbase.im(oc, "canRemove", "c16@0:8", base.fn_addr(quasar_NSObjectController_canRemove));
    fbase.im(oc, "addObject:", "v24@0:8@16", base.fn_addr(quasar_NSObjectController_addObject));
    fbase.im(oc, "removeObject:", "v24@0:8@16", base.fn_addr(quasar_NSObjectController_removeObject));
    fbase.im(oc, "add:", "v24@0:8@16", base.fn_addr(quasar_NSObjectController_add));
    fbase.im(oc, "remove:", "v24@0:8@16", base.fn_addr(quasar_NSObjectController_remove));
    fbase.im(oc, "_quasarBoundContent", "@16@0:8", base.fn_addr(quasar_NSObjectController_boundContent));
    fbase.im(oc, "_quasarSetBoundContent:", "v24@0:8@16", base.fn_addr(quasar_NSObjectController_setBoundContent));

    fbase.im(ac, "arrangedObjects", "@16@0:8", base.fn_addr(quasar_NSArrayController_arrangedObjects));
    fbase.im(ac, "arrangeObjects:", "@24@0:8@16", base.fn_addr(quasar_NSArrayController_arrangeObjects));
    fbase.im(ac, "rearrangeObjects", "v16@0:8", base.fn_addr(quasar_NSArrayController_rearrangeObjects));
    fbase.im(ac, "selectionIndexes", "@16@0:8", base.fn_addr(quasar_NSArrayController_selectionIndexes));
    fbase.im(ac, "setSelectionIndexes:", "c24@0:8@16", base.fn_addr(quasar_NSArrayController_setSelectionIndexes));
    fbase.im(ac, "selectionIndex", "Q16@0:8", base.fn_addr(quasar_NSArrayController_selectionIndex));
    fbase.im(ac, "setSelectionIndex:", "c24@0:8Q16", base.fn_addr(quasar_NSArrayController_setSelectionIndex));
    fbase.im(ac, "setSelectedObjects:", "c24@0:8@16", base.fn_addr(quasar_NSArrayController_setSelectedObjects));
    fbase.im(ac, "sortDescriptors", "@16@0:8", base.fn_addr(quasar_NSArrayController_sortDescriptors));
    fbase.im(ac, "setSortDescriptors:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_setSortDescriptors));
    fbase.im(ac, "filterPredicate", "@16@0:8", base.fn_addr(quasar_NSArrayController_filterPredicate));
    fbase.im(ac, "setFilterPredicate:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_setFilterPredicate));
    fbase.im(ac, "addObject:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_addObject));
    fbase.im(ac, "addObjects:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_addObjects));
    fbase.im(ac, "removeObject:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_removeObject));
    fbase.im(ac, "removeObjects:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_removeObjects));
    fbase.im(ac, "insertObject:atArrangedObjectIndex:", "v32@0:8@16Q24", base.fn_addr(quasar_NSArrayController_insertObjectAtArrangedObjectIndex));
    fbase.im(ac, "removeObjectAtArrangedObjectIndex:", "v24@0:8Q16", base.fn_addr(quasar_NSArrayController_removeObjectAtArrangedObjectIndex));
    fbase.im(ac, "removeObjectsAtArrangedObjectIndexes:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_removeObjectsAtArrangedObjectIndexes));
    fbase.im(ac, "insert:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_insert));
    fbase.im(ac, "remove:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_remove));
    fbase.im(ac, "canInsert", "c16@0:8", base.fn_addr(quasar_NSArrayController_canInsert));
    fbase.im(ac, "canSelectNext", "c16@0:8", base.fn_addr(quasar_NSArrayController_canSelectNext));
    fbase.im(ac, "canSelectPrevious", "c16@0:8", base.fn_addr(quasar_NSArrayController_canSelectPrevious));
    fbase.im(ac, "selectNext:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_selectNext));
    fbase.im(ac, "selectPrevious:", "v24@0:8@16", base.fn_addr(quasar_NSArrayController_selectPrevious));
    fbase.im(ac, "avoidsEmptySelection", "c16@0:8", base.fn_addr(quasar_NSArrayController_avoidsEmptySelection));
    fbase.im(ac, "setAvoidsEmptySelection:", "v20@0:8c16", base.fn_addr(quasar_NSArrayController_setAvoidsEmptySelection));
    fbase.im(ac, "preservesSelection", "c16@0:8", base.fn_addr(quasar_NSArrayController_preservesSelection));
    fbase.im(ac, "setPreservesSelection:", "v20@0:8c16", base.fn_addr(quasar_NSArrayController_setPreservesSelection));
    fbase.im(ac, "selectsInsertedObjects", "c16@0:8", base.fn_addr(quasar_NSArrayController_selectsInsertedObjects));
    fbase.im(ac, "setSelectsInsertedObjects:", "v20@0:8c16", base.fn_addr(quasar_NSArrayController_setSelectsInsertedObjects));
    fbase.im(ac, "clearsFilterPredicateOnInsertion", "c16@0:8", base.fn_addr(quasar_NSArrayController_clearsFilterPredicateOnInsertion));
    fbase.im(ac, "setClearsFilterPredicateOnInsertion:", "v20@0:8c16", base.fn_addr(quasar_NSArrayController_setClearsFilterPredicateOnInsertion));
    fbase.im(ac, "alwaysUsesMultipleValuesMarker", "c16@0:8", base.fn_addr(quasar_NSArrayController_alwaysUsesMultipleValuesMarker));
    fbase.im(ac, "setAlwaysUsesMultipleValuesMarker:", "v20@0:8c16", base.fn_addr(quasar_NSArrayController_setAlwaysUsesMultipleValuesMarker));
    fbase.im(ac, "automaticallyRearrangesObjects", "c16@0:8", base.fn_addr(quasar_NSArrayController_automaticallyRearrangesObjects));
    fbase.im(ac, "setAutomaticallyRearrangesObjects:", "v20@0:8c16", base.fn_addr(quasar_NSArrayController_setAutomaticallyRearrangesObjects));

    fbase.im(pc, "valueForKey:", "@24@0:8@16", base.fn_addr(quasar_QuasarSelectionProxy_valueForKey));
    fbase.im(pc, "valueForKeyPath:", "@24@0:8@16", base.fn_addr(quasar_QuasarSelectionProxy_valueForKeyPath));
    fbase.im(pc, "setValue:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_QuasarSelectionProxy_setValueForKey));
    fbase.im(pc, "setValue:forKeyPath:", "v32@0:8@16@24", base.fn_addr(quasar_QuasarSelectionProxy_setValueForKeyPath));
    fbase.im(pc, "observeValueForKeyPath:ofObject:change:context:", "v48@0:8@16@24@32^v40", base.fn_addr(quasar_QuasarSelectionProxy_observe));
    fbase.im(pc, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarSelectionProxy_dealloc));
    fbase.cm(pc, "automaticallyNotifiesObserversForKey:", "c24@0:8@16", base.fn_addr(quasar_QuasarSelectionProxy_automaticallyNotifies));
}
