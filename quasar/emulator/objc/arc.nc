// emulator.objc.arc: the entry points clang emits for ARC, properties,
// @synchronized, associated objects and autorelease pools
// (docs/OBJC_RUNTIME.md §7, milestone O3), over emulator.objc.memory.
//
// retain, release and autorelease go straight to the side tables when
// the object's class does not override them (its method is NSObject's);
// otherwise the message is sent. A value returned with
// objc_autoreleaseReturnValue and taken at once with
// objc_retainAutoreleasedReturnValue skips the pool, as on macOS (below).
@mode(controlled) module emulator.objc.arc;
import emulator.libraries.cf.base;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.memory;
import emulator.objc.nsobject;

extern "C" {
    c_void* memmove(c_void* dst, const c_void* src, usize n);
}

// ---- retain, release, autorelease -------------------------------------------------------------

public extern "C" u64 quasar_objc_retain(u64 o) {
    if (o == 0) return 0;
    u64 sel = nsobject.sels().retain;
    u64 imp = dispatch.imp_for(o, sel);
    if (imp == nsobject.retain_imp()) {
        memory.retain(o);
        return o;
    }
    return base.call2(imp, o, sel);
}

public extern "C" void quasar_objc_release(u64 o) {
    if (o == 0) return;
    u64 sel = nsobject.sels().release;
    u64 imp = dispatch.imp_for(o, sel);
    if (imp == nsobject.release_imp()) {
        nsobject.release(o);
        return;
    }
    u64 r = base.call2(imp, o, sel);
}

public extern "C" u64 quasar_objc_autorelease(u64 o) {
    if (o == 0) return 0;
    u64 sel = nsobject.sels().autorelease;
    u64 imp = dispatch.imp_for(o, sel);
    if (imp == nsobject.autorelease_imp()) {
        memory.autorelease(o);
        return o;
    }
    return base.call2(imp, o, sel);
}

public extern "C" u64 quasar_objc_retainAutorelease(u64 o) { return quasar_objc_autorelease(quasar_objc_retain(o)); }
// The return-value handover. macOS skips the autorelease and the retain
// when the caller's code shows it will retain the result at once; Quasar
// gets the same effect without reading code: the callee's autorelease is
// marked, and when the caller retains that same object while it is still
// the newest entry of this thread's pool, the entry is taken back and the
// retain skipped (the reference passes from the pool to the caller).
public extern "C" u64 quasar_objc_autoreleaseReturnValue(u64 o) {
    u64 r = quasar_objc_autorelease(o);
    memory.mark_returned(o);
    return r;
}
public extern "C" u64 quasar_objc_retainAutoreleaseReturnValue(u64 o) {
    return quasar_objc_autoreleaseReturnValue(quasar_objc_retain(o));
}
public extern "C" u64 quasar_objc_retainAutoreleasedReturnValue(u64 o) {
    if (memory.take_returned(o)) return o;
    return quasar_objc_retain(o);
}
public extern "C" u64 quasar_objc_claimAutoreleasedReturnValue(u64 o) { return quasar_objc_retainAutoreleasedReturnValue(o); }
// The caller does not keep the result: when the handover applies, the
// reference it would have taken is dropped at once.
public extern "C" u64 quasar_objc_unsafeClaimAutoreleasedReturnValue(u64 o) {
    if (memory.take_returned(o)) quasar_objc_release(o);
    return o;
}

public extern "C" void quasar_objc_storeStrong(u64 slot, u64 v) {
    u64 old = classes.rd(slot);
    if (old == v) return;
    u64 r = quasar_objc_retain(v);
    classes.wr(slot, v);
    quasar_objc_release(old);
}

// ---- weak references ------------------------------------------------------------------------

// Whether o's class keeps NSObject's retain (then a weak load can retain
// under the weak table's lock).
bool plain(u64 o) { return dispatch.imp_for(o, nsobject.sels().retain) == nsobject.retain_imp(); }

// A weak reference to o may be formed: not while it is being
// deallocated, nor when its class overrides retain and answers NO to
// allowsWeakReference.
void check_weak(u64 o) {
    if (o == 0 || classes.is_meta(classes.isa(o))) return;
    if (memory.deallocating(o)) dispatch.weak_refused(o);
    if (plain(o)) return;
    u64 s = nsobject.sels().allows_weak;
    if (dispatch.responds(o, s) != 0 && (dispatch.send0(o, s) & 0xff) == 0) dispatch.weak_refused(o);
}

public extern "C" u64 quasar_objc_initWeak(u64 slot, u64 o) {
    check_weak(o);
    return memory.init_weak(slot, o);
}
public extern "C" u64 quasar_objc_storeWeak(u64 slot, u64 o) {
    check_weak(o);
    return memory.store_weak(slot, o);
}
public extern "C" void quasar_objc_destroyWeak(u64 slot) { u64 r = memory.store_weak(slot, 0); }

public extern "C" u64 quasar_objc_loadWeakRetained(u64 slot) {
    u64 o = classes.rd(slot);
    if (o == 0) return 0;
    if (plain(o)) return memory.load_weak_retained(slot, true);
    u64 v = memory.load_weak_retained(slot, false);
    return quasar_objc_retain(v);
}

public extern "C" u64 quasar_objc_loadWeak(u64 slot) { return quasar_objc_autorelease(quasar_objc_loadWeakRetained(slot)); }

public extern "C" void quasar_objc_copyWeak(u64 dst, u64 src) {
    u64 o = quasar_objc_loadWeakRetained(src);
    u64 r = memory.init_weak(dst, o);
    quasar_objc_release(o);
}

public extern "C" void quasar_objc_moveWeak(u64 dst, u64 src) {
    quasar_objc_copyWeak(dst, src);
    quasar_objc_destroyWeak(src);
}

// ---- allocation shortcuts (clang emits these for newer targets) -----------------------------

public extern "C" u64 quasar_objc_alloc(u64 cls) { return dispatch.send0(cls, nsobject.sels().alloc); }
public extern "C" u64 quasar_objc_allocWithZone(u64 cls) { return dispatch.send1(cls, nsobject.sels().alloc_with_zone, 0); }
public extern "C" u64 quasar_objc_alloc_init(u64 cls) { return dispatch.send0(quasar_objc_alloc(cls), nsobject.sels().init); }
public extern "C" u64 quasar_objc_opt_new(u64 cls) {
    if (cls == 0) return 0;
    classes.LOCK.lock();
    u64 s = classes.sel_intern_str("new");
    classes.LOCK.unlock();
    return dispatch.send0(cls, s);
}
public extern "C" u64 quasar_objc_opt_self(u64 o) { return o; }
public extern "C" u64 quasar_objc_opt_class(u64 o) { return dispatch.send0(o, nsobject.sels().class_); }
public extern "C" u8 quasar_objc_opt_isKindOfClass(u64 o, u64 c) {
    if (o == 0) return 0;
    return u8(dispatch.send1(o, nsobject.sels().is_kind, c) & 0xff);
}
public extern "C" u8 quasar_objc_opt_respondsToSelector(u64 o, u64 s) {
    if (o == 0) return 0;
    return u8(dispatch.send1(o, nsobject.sels().responds, s) & 0xff);
}

// ---- properties -----------------------------------------------------------------------------

public extern "C" u64 quasar_objc_getProperty(u64 self_, u64 cmd, i64 offset, u8 atomic) {
    u64 slot = self_ + bitcast::<u64>(offset);
    if (atomic == 0) return classes.rd(slot);
    memory.property_lock(slot)->lock();
    u64 v = classes.rd(slot);
    u64 r = quasar_objc_retain(v);
    memory.property_lock(slot)->unlock();
    return quasar_objc_autorelease(v);
}

// copy: 0 retain, 1 copy, 2 mutableCopy.
void set_property(u64 self_, i64 offset, u64 v, bool atomic, u64 copy) {
    u64 slot = self_ + bitcast::<u64>(offset);
    u64 nv = 0;
    if (copy == 1) {
        nv = dispatch.send1(v, nsobject.sels().copy_with_zone, 0);
    } else if (copy == 2) {
        nv = dispatch.send1(v, nsobject.sels().mutable_copy_with_zone, 0);
    } else {
        if (classes.rd(slot) == v) return;
        nv = quasar_objc_retain(v);
    }
    u64 old = 0;
    if (atomic) memory.property_lock(slot)->lock();
    old = classes.rd(slot);
    classes.wr(slot, nv);
    if (atomic) memory.property_lock(slot)->unlock();
    quasar_objc_release(old);
}

public extern "C" void quasar_objc_setProperty(u64 self_, u64 cmd, i64 offset, u64 v, u8 atomic, i8 copy) {
    set_property(self_, offset, v, atomic != 0, copy == 1 ? 1 : (copy == 2 ? 2 : 0));
}
public extern "C" void quasar_objc_setProperty_atomic(u64 self_, u64 cmd, u64 v, i64 offset) { set_property(self_, offset, v, true, 0); }
public extern "C" void quasar_objc_setProperty_nonatomic(u64 self_, u64 cmd, u64 v, i64 offset) { set_property(self_, offset, v, false, 0); }
public extern "C" void quasar_objc_setProperty_atomic_copy(u64 self_, u64 cmd, u64 v, i64 offset) { set_property(self_, offset, v, true, 1); }
public extern "C" void quasar_objc_setProperty_nonatomic_copy(u64 self_, u64 cmd, u64 v, i64 offset) { set_property(self_, offset, v, false, 1); }

// The getter copies from the ivar, the setter to it: atomic copies take
// the stripe locks of both addresses (lower stripe first; once when they
// share one).
public extern "C" void quasar_objc_copyStruct(u64 dst, u64 src, i64 size, u8 atomic, u8 strong) {
    if (atomic == 0) {
        unsafe { c_void* r = memmove(ptr_from_addr::<c_void>(usize(dst)), ptr_from_addr::<c_void>(usize(src)), usize(size)); }
        return;
    }
    u64 a = memory.property_stripe(src);
    u64 b = memory.property_stripe(dst);
    u64 lo = a < b ? a : b;
    u64 hi = a < b ? b : a;
    memory.stripe_lock(lo)->lock();
    if (hi != lo) memory.stripe_lock(hi)->lock();
    unsafe { c_void* r = memmove(ptr_from_addr::<c_void>(usize(dst)), ptr_from_addr::<c_void>(usize(src)), usize(size)); }
    if (hi != lo) memory.stripe_lock(hi)->unlock();
    memory.stripe_lock(lo)->unlock();
}

// ---- associated objects --------------------------------------------------------------------

public extern "C" void quasar_objc_setAssociatedObject(u64 o, u64 key, u64 v, u64 policy) {
    if (o == 0) return;
    u64 kept = v;
    if (v != 0) {
        if ((policy & 3) == 3) {
            kept = dispatch.send1(v, nsobject.sels().copy_with_zone, 0);
        } else if ((policy & 3) == 1) {
            kept = quasar_objc_retain(v);
        }
    }
    u64 old_policy = 0;
    u64 old = memory.set_association(o, key, kept, policy, &mut old_policy);
    if (old != 0 && (old_policy & 3) != 0) quasar_objc_release(old);
}

public extern "C" u64 quasar_objc_getAssociatedObject(u64 o, u64 key) {
    if (o == 0) return 0;
    u64 policy = 0;
    u64 v = memory.get_association(o, key, &mut policy);
    if (v != 0 && policy == memory.RETAIN) return quasar_objc_autorelease(quasar_objc_retain(v));
    return v;
}

public extern "C" void quasar_objc_removeAssociatedObjects(u64 o) {
    if (o != 0) memory.remove_associations(o);
}

// ---- @synchronized and pools ----------------------------------------------------------------

public extern "C" i32 quasar_objc_sync_enter(u64 o) { return memory.sync_enter(o); }
public extern "C" i32 quasar_objc_sync_exit(u64 o) { return memory.sync_exit(o); }
public extern "C" u64 quasar_objc_autoreleasePoolPush() { return memory.pool_push(); }
public extern "C" void quasar_objc_autoreleasePoolPop(u64 token) { memory.pool_pop(token); }

// A guest thread ending: what it left in its pools is released (run on
// its guest stack by runtime.threads).
public extern "C" u64 quasar_objc_thread_exit(u64 unused) {
    memory.drain_thread();
    return 0;
}

// ---- instances --------------------------------------------------------------------------------

public extern "C" u64 quasar_objc_destructInstance(u64 o) {
    nsobject.destruct(o);
    return o;
}

public extern "C" u64 quasar_objc_constructInstance(u64 cls, u64 bytes) {
    if (cls == 0 || bytes == 0) return 0;
    classes.wr(bytes, cls);
    return bytes;
}

public extern "C" u64 quasar_object_getIvar(u64 o, u64 ivar) {
    if (o == 0 || ivar == 0) return 0;
    u64 off = classes.rd(ivar);
    if (off == 0) return 0;
    return classes.rd(o + u64(classes.rd32(off)));
}

public extern "C" void quasar_object_setIvar(u64 o, u64 ivar, u64 v) {
    if (o == 0 || ivar == 0) return;
    u64 off = classes.rd(ivar);
    if (off != 0) classes.wr(o + u64(classes.rd32(off)), v);
}

// Set-up at load time: memory's release hook.
public void init() {
    nsobject.init();
    memory.set_release(base.fn_addr(quasar_objc_release));
}
