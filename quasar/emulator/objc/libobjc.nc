// emulator.objc.libobjc: the symbols of Quasar's libobjc.A.dylib
// (docs/OBJC_RUNTIME.md §7, OD-8): the message senders, the C runtime
// functions (objc.api), the ARC, property, weak-reference, association,
// @synchronized and autorelease-pool entry points (objc.arc), NSObject's
// class objects (objc.nsobject), the exception entry points of OD-7 and
// the two data symbols compiled classes point to (__objc_empty_cache and
// __objc_empty_vtable, never read through: OD-3).
//
// Looking a symbol up sets the runtime up (NSObject and the side tables)
// first: the loader binds before it registers metadata.
//
// Keep name() and address() in the same order.
@mode(controlled) module emulator.objc.libobjc;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.objc.api;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.dispatch;
import emulator.objc.fcollect;
import emulator.objc.nsobject;
import emulator.objc.unwind;

public str<'static> install_name() { return "/usr/lib/libobjc.A.dylib"; }

public constexpr u32 COUNT = 117;

// What compiled classes' cache and vtable words point to.
static u64[4] EMPTY_CACHE = {};
static u64[4] EMPTY_VTABLE = {};
u64 empty_cache() { unsafe { return u64(addr(&EMPTY_CACHE)); } }
u64 empty_vtable() { unsafe { return u64(addr(&EMPTY_VTABLE)); } }

// Whether symbol n is data (for the SDK's link stubs).
public bool is_data(str n) {
    return text.equals(n, "__objc_empty_cache") || text.equals(n, "__objc_empty_vtable") ||
           text.equals(n, "_objc_ehtype_vtable") || text.equals(n, "_OBJC_EHTYPE_id") ||
           text.starts_with(n, "_OBJC_CLASS_$_") || text.starts_with(n, "_OBJC_METACLASS_$_");
}

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_objc_msgSend";
        case 1: return "_objc_msgSend_fpret";
        case 2: return "_objc_msgSend_fp2ret";
        case 3: return "_objc_msgSend_stret";
        case 4: return "_objc_msgSendSuper";
        case 5: return "_objc_msgSendSuper2";
        case 6: return "_objc_msgSendSuper_stret";
        case 7: return "_objc_msgSendSuper2_stret";
        case 8: return "__objc_msgForward";
        case 9: return "_objc_exception_throw";
        case 10: return "___objc_personality_v0";
        case 11: return "__objc_empty_cache";
        case 12: return "__objc_empty_vtable";
        case 13: return "_OBJC_CLASS_$_NSObject";
        case 14: return "_OBJC_METACLASS_$_NSObject";
        case 15: return "_sel_registerName";
        case 16: return "_sel_getUid";
        case 17: return "_sel_getName";
        case 18: return "_sel_isEqual";
        case 19: return "_objc_getClass";
        case 20: return "_objc_lookUpClass";
        case 21: return "_objc_getRequiredClass";
        case 22: return "_objc_getMetaClass";
        case 23: return "_object_getClass";
        case 24: return "_object_setClass";
        case 25: return "_object_getClassName";
        case 26: return "_class_getName";
        case 27: return "_class_getSuperclass";
        case 28: return "_class_isMetaClass";
        case 29: return "_class_getInstanceSize";
        case 30: return "_class_createInstance";
        case 31: return "_object_dispose";
        case 32: return "_objc_getClassList";
        case 33: return "_objc_copyClassList";
        case 34: return "_class_getInstanceMethod";
        case 35: return "_class_getClassMethod";
        case 36: return "_class_getMethodImplementation";
        case 37: return "_class_respondsToSelector";
        case 38: return "_class_addMethod";
        case 39: return "_class_replaceMethod";
        case 40: return "_method_getName";
        case 41: return "_method_getImplementation";
        case 42: return "_method_getTypeEncoding";
        case 43: return "_method_setImplementation";
        case 44: return "_method_exchangeImplementations";
        case 45: return "_class_copyMethodList";
        case 46: return "_objc_getProtocol";
        case 47: return "_protocol_getName";
        case 48: return "_protocol_conformsToProtocol";
        case 49: return "_protocol_isEqual";
        case 50: return "_class_conformsToProtocol";
        case 51: return "_class_addProtocol";
        case 52: return "_class_getInstanceVariable";
        case 53: return "_ivar_getName";
        case 54: return "_ivar_getTypeEncoding";
        case 55: return "_ivar_getOffset";
        case 56: return "_objc_allocateClassPair";
        case 57: return "_class_addIvar";
        case 58: return "_objc_registerClassPair";
        case 59: return "_objc_disposeClassPair";
        case 60: return "_objc_retain";
        case 61: return "_objc_release";
        case 62: return "_objc_autorelease";
        case 63: return "_objc_retainAutorelease";
        case 64: return "_objc_autoreleaseReturnValue";
        case 65: return "_objc_retainAutoreleaseReturnValue";
        case 66: return "_objc_retainAutoreleasedReturnValue";
        case 67: return "_objc_claimAutoreleasedReturnValue";
        case 68: return "_objc_unsafeClaimAutoreleasedReturnValue";
        case 69: return "_objc_storeStrong";
        case 70: return "_objc_initWeak";
        case 71: return "_objc_storeWeak";
        case 72: return "_objc_destroyWeak";
        case 73: return "_objc_loadWeakRetained";
        case 74: return "_objc_loadWeak";
        case 75: return "_objc_copyWeak";
        case 76: return "_objc_moveWeak";
        case 77: return "_objc_alloc";
        case 78: return "_objc_allocWithZone";
        case 79: return "_objc_alloc_init";
        case 80: return "_objc_opt_new";
        case 81: return "_objc_opt_self";
        case 82: return "_objc_opt_class";
        case 83: return "_objc_opt_isKindOfClass";
        case 84: return "_objc_opt_respondsToSelector";
        case 85: return "_objc_getProperty";
        case 86: return "_objc_setProperty";
        case 87: return "_objc_setProperty_atomic";
        case 88: return "_objc_setProperty_nonatomic";
        case 89: return "_objc_setProperty_atomic_copy";
        case 90: return "_objc_setProperty_nonatomic_copy";
        case 91: return "_objc_copyStruct";
        case 92: return "_objc_setAssociatedObject";
        case 93: return "_objc_getAssociatedObject";
        case 94: return "_objc_removeAssociatedObjects";
        case 95: return "_objc_sync_enter";
        case 96: return "_objc_sync_exit";
        case 97: return "_objc_autoreleasePoolPush";
        case 98: return "_objc_autoreleasePoolPop";
        case 99: return "_objc_destructInstance";
        case 100: return "_objc_constructInstance";
        case 101: return "_object_getIvar";
        case 102: return "_object_setIvar";
        case 103: return "_objc_retainBlock";
        case 104: return "_objc_enumerationMutation";
        case 105: return "__objc_msgForward_stret";
        case 106: return "_objc_begin_catch";
        case 107: return "_objc_end_catch";
        case 108: return "_objc_exception_rethrow";
        case 109: return "_objc_terminate";
        case 110: return "_objc_ehtype_vtable";
        case 111: return "_OBJC_EHTYPE_id";
        case 112: return "_class_getIvarLayout";
        case 113: return "_object_getIndexedIvars";
        case 114: return "_objc_copyClassNamesForImage";
        case 115: return "_protocol_getMethodDescription";
        case 116: return "_objc_initializeClassPair";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return dispatch.msgSend();
        case 1: return dispatch.msgSend_fpret();
        case 2: return dispatch.msgSend_fp2ret();
        case 3: return dispatch.msgSend_stret();
        case 4: return dispatch.msgSendSuper();
        case 5: return dispatch.msgSendSuper2();
        case 6: return dispatch.msgSendSuper_stret();
        case 7: return dispatch.msgSendSuper2_stret();
        case 8: return dispatch.msgForward();
        case 9: return unwind.throw_entry();
        case 10: return base.fn_addr(unwind.quasar_objc_personality);
        case 11: return empty_cache();
        case 12: return empty_vtable();
        case 13: return nsobject.class_object();
        case 14: return nsobject.metaclass();
        case 15: return base.fn_addr(api.quasar_sel_registerName);
        case 16: return base.fn_addr(api.quasar_sel_registerName);
        case 17: return base.fn_addr(api.quasar_sel_getName);
        case 18: return base.fn_addr(api.quasar_sel_isEqual);
        case 19: return base.fn_addr(api.quasar_objc_getClass);
        case 20: return base.fn_addr(api.quasar_objc_getClass);
        case 21: return base.fn_addr(api.quasar_objc_getRequiredClass);
        case 22: return base.fn_addr(api.quasar_objc_getMetaClass);
        case 23: return base.fn_addr(api.quasar_object_getClass);
        case 24: return base.fn_addr(api.quasar_object_setClass);
        case 25: return base.fn_addr(api.quasar_object_getClassName);
        case 26: return base.fn_addr(api.quasar_class_getName);
        case 27: return base.fn_addr(api.quasar_class_getSuperclass);
        case 28: return base.fn_addr(api.quasar_class_isMetaClass);
        case 29: return base.fn_addr(api.quasar_class_getInstanceSize);
        case 30: return base.fn_addr(api.quasar_class_createInstance);
        case 31: return base.fn_addr(api.quasar_object_dispose);
        case 32: return base.fn_addr(api.quasar_objc_getClassList);
        case 33: return base.fn_addr(api.quasar_objc_copyClassList);
        case 34: return base.fn_addr(api.quasar_class_getInstanceMethod);
        case 35: return base.fn_addr(api.quasar_class_getClassMethod);
        case 36: return base.fn_addr(api.quasar_class_getMethodImplementation);
        case 37: return base.fn_addr(api.quasar_class_respondsToSelector);
        case 38: return base.fn_addr(api.quasar_class_addMethod);
        case 39: return base.fn_addr(api.quasar_class_replaceMethod);
        case 40: return base.fn_addr(api.quasar_method_getName);
        case 41: return base.fn_addr(api.quasar_method_getImplementation);
        case 42: return base.fn_addr(api.quasar_method_getTypeEncoding);
        case 43: return base.fn_addr(api.quasar_method_setImplementation);
        case 44: return base.fn_addr(api.quasar_method_exchangeImplementations);
        case 45: return base.fn_addr(api.quasar_class_copyMethodList);
        case 46: return base.fn_addr(api.quasar_objc_getProtocol);
        case 47: return base.fn_addr(api.quasar_protocol_getName);
        case 48: return base.fn_addr(api.quasar_protocol_conformsToProtocol);
        case 49: return base.fn_addr(api.quasar_protocol_isEqual);
        case 50: return base.fn_addr(api.quasar_class_conformsToProtocol);
        case 51: return base.fn_addr(api.quasar_class_addProtocol);
        case 52: return base.fn_addr(api.quasar_class_getInstanceVariable);
        case 53: return base.fn_addr(api.quasar_ivar_getName);
        case 54: return base.fn_addr(api.quasar_ivar_getTypeEncoding);
        case 55: return base.fn_addr(api.quasar_ivar_getOffset);
        case 56: return base.fn_addr(api.quasar_objc_allocateClassPair);
        case 57: return base.fn_addr(api.quasar_class_addIvar);
        case 58: return base.fn_addr(api.quasar_objc_registerClassPair);
        case 59: return base.fn_addr(api.quasar_objc_disposeClassPair);
        case 60: return base.fn_addr(arc.quasar_objc_retain);
        case 61: return base.fn_addr(arc.quasar_objc_release);
        case 62: return base.fn_addr(arc.quasar_objc_autorelease);
        case 63: return base.fn_addr(arc.quasar_objc_retainAutorelease);
        case 64: return base.fn_addr(arc.quasar_objc_autoreleaseReturnValue);
        case 65: return base.fn_addr(arc.quasar_objc_retainAutoreleaseReturnValue);
        case 66: return base.fn_addr(arc.quasar_objc_retainAutoreleasedReturnValue);
        case 67: return base.fn_addr(arc.quasar_objc_claimAutoreleasedReturnValue);
        case 68: return base.fn_addr(arc.quasar_objc_unsafeClaimAutoreleasedReturnValue);
        case 69: return base.fn_addr(arc.quasar_objc_storeStrong);
        case 70: return base.fn_addr(arc.quasar_objc_initWeak);
        case 71: return base.fn_addr(arc.quasar_objc_storeWeak);
        case 72: return base.fn_addr(arc.quasar_objc_destroyWeak);
        case 73: return base.fn_addr(arc.quasar_objc_loadWeakRetained);
        case 74: return base.fn_addr(arc.quasar_objc_loadWeak);
        case 75: return base.fn_addr(arc.quasar_objc_copyWeak);
        case 76: return base.fn_addr(arc.quasar_objc_moveWeak);
        case 77: return base.fn_addr(arc.quasar_objc_alloc);
        case 78: return base.fn_addr(arc.quasar_objc_allocWithZone);
        case 79: return base.fn_addr(arc.quasar_objc_alloc_init);
        case 80: return base.fn_addr(arc.quasar_objc_opt_new);
        case 81: return base.fn_addr(arc.quasar_objc_opt_self);
        case 82: return base.fn_addr(arc.quasar_objc_opt_class);
        case 83: return base.fn_addr(arc.quasar_objc_opt_isKindOfClass);
        case 84: return base.fn_addr(arc.quasar_objc_opt_respondsToSelector);
        case 85: return base.fn_addr(arc.quasar_objc_getProperty);
        case 86: return base.fn_addr(arc.quasar_objc_setProperty);
        case 87: return base.fn_addr(arc.quasar_objc_setProperty_atomic);
        case 88: return base.fn_addr(arc.quasar_objc_setProperty_nonatomic);
        case 89: return base.fn_addr(arc.quasar_objc_setProperty_atomic_copy);
        case 90: return base.fn_addr(arc.quasar_objc_setProperty_nonatomic_copy);
        case 91: return base.fn_addr(arc.quasar_objc_copyStruct);
        case 92: return base.fn_addr(arc.quasar_objc_setAssociatedObject);
        case 93: return base.fn_addr(arc.quasar_objc_getAssociatedObject);
        case 94: return base.fn_addr(arc.quasar_objc_removeAssociatedObjects);
        case 95: return base.fn_addr(arc.quasar_objc_sync_enter);
        case 96: return base.fn_addr(arc.quasar_objc_sync_exit);
        case 97: return base.fn_addr(arc.quasar_objc_autoreleasePoolPush);
        case 98: return base.fn_addr(arc.quasar_objc_autoreleasePoolPop);
        case 99: return base.fn_addr(arc.quasar_objc_destructInstance);
        case 100: return base.fn_addr(arc.quasar_objc_constructInstance);
        case 101: return base.fn_addr(arc.quasar_object_getIvar);
        case 102: return base.fn_addr(arc.quasar_object_setIvar);
        case 103: return base.fn_addr(blocks.quasar_objc_retainBlock);
        case 104: return base.fn_addr(fcollect.quasar_objc_enumerationMutation);
        case 105: return dispatch.msgForward_stret();
        case 106: return base.fn_addr(unwind.quasar_objc_begin_catch);
        case 107: return base.fn_addr(unwind.quasar_objc_end_catch);
        case 108: return unwind.rethrow_entry();
        case 109: return base.fn_addr(unwind.quasar_objc_terminate);
        case 110: return unwind.ehtype_vtable();
        case 111: return unwind.ehtype_id();
        case 112: return base.fn_addr(api.quasar_class_getIvarLayout);
        case 113: return base.fn_addr(api.quasar_object_getIndexedIvars);
        case 114: return base.fn_addr(api.quasar_objc_copyClassNamesForImage);
        case 115: return base.fn_addr(api.quasar_protocol_getMethodDescription);
        case 116: return base.fn_addr(api.quasar_objc_initializeClassPair);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    arc.init();
    for (u32 i = 0; i < COUNT; i++) {
        if (text.equals(name(i), n)) return some(address(i));
    }
    return none;
}
