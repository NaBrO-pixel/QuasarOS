// emulator.objc.libobjc: the symbols of Quasar's libobjc.A.dylib
// (docs/OBJC_RUNTIME.md §7, OD-8): the message senders, the C runtime
// functions of emulator.objc.api, the exception entry points of OD-7 and
// the two data symbols compiled classes point to (__objc_empty_cache and
// __objc_empty_vtable, never read through: OD-3).
//
// Generated once from the list of entry points; keep name() and
// address() in the same order.
@mode(controlled) module emulator.objc.libobjc;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.objc.api;
import emulator.objc.dispatch;

public str<'static> install_name() { return "/usr/lib/libobjc.A.dylib"; }

public constexpr u32 COUNT = 58;

// What compiled classes' cache and vtable words point to.
static u64[4] EMPTY_CACHE = {};
static u64[4] EMPTY_VTABLE = {};
u64 empty_cache() { unsafe { return u64(addr(&EMPTY_CACHE)); } }
u64 empty_vtable() { unsafe { return u64(addr(&EMPTY_VTABLE)); } }

// Whether symbol n is data (for the SDK's link stubs).
public bool is_data(str n) { return text.equals(n, "__objc_empty_cache") || text.equals(n, "__objc_empty_vtable"); }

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
        case 13: return "_sel_registerName";
        case 14: return "_sel_getUid";
        case 15: return "_sel_getName";
        case 16: return "_sel_isEqual";
        case 17: return "_objc_getClass";
        case 18: return "_objc_lookUpClass";
        case 19: return "_objc_getRequiredClass";
        case 20: return "_objc_getMetaClass";
        case 21: return "_object_getClass";
        case 22: return "_object_setClass";
        case 23: return "_object_getClassName";
        case 24: return "_class_getName";
        case 25: return "_class_getSuperclass";
        case 26: return "_class_isMetaClass";
        case 27: return "_class_getInstanceSize";
        case 28: return "_class_createInstance";
        case 29: return "_object_dispose";
        case 30: return "_objc_getClassList";
        case 31: return "_objc_copyClassList";
        case 32: return "_class_getInstanceMethod";
        case 33: return "_class_getClassMethod";
        case 34: return "_class_getMethodImplementation";
        case 35: return "_class_respondsToSelector";
        case 36: return "_class_addMethod";
        case 37: return "_class_replaceMethod";
        case 38: return "_method_getName";
        case 39: return "_method_getImplementation";
        case 40: return "_method_getTypeEncoding";
        case 41: return "_method_setImplementation";
        case 42: return "_method_exchangeImplementations";
        case 43: return "_class_copyMethodList";
        case 44: return "_objc_getProtocol";
        case 45: return "_protocol_getName";
        case 46: return "_protocol_conformsToProtocol";
        case 47: return "_protocol_isEqual";
        case 48: return "_class_conformsToProtocol";
        case 49: return "_class_addProtocol";
        case 50: return "_class_getInstanceVariable";
        case 51: return "_ivar_getName";
        case 52: return "_ivar_getTypeEncoding";
        case 53: return "_ivar_getOffset";
        case 54: return "_objc_allocateClassPair";
        case 55: return "_class_addIvar";
        case 56: return "_objc_registerClassPair";
        case 57: return "_objc_disposeClassPair";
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
        case 9: return base.fn_addr(dispatch.quasar_objc_exception_throw);
        case 10: return base.fn_addr(dispatch.quasar_objc_personality);
        case 11: return empty_cache();
        case 12: return empty_vtable();
        case 13: return base.fn_addr(api.quasar_sel_registerName);
        case 14: return base.fn_addr(api.quasar_sel_registerName);
        case 15: return base.fn_addr(api.quasar_sel_getName);
        case 16: return base.fn_addr(api.quasar_sel_isEqual);
        case 17: return base.fn_addr(api.quasar_objc_getClass);
        case 18: return base.fn_addr(api.quasar_objc_getClass);
        case 19: return base.fn_addr(api.quasar_objc_getRequiredClass);
        case 20: return base.fn_addr(api.quasar_objc_getMetaClass);
        case 21: return base.fn_addr(api.quasar_object_getClass);
        case 22: return base.fn_addr(api.quasar_object_setClass);
        case 23: return base.fn_addr(api.quasar_object_getClassName);
        case 24: return base.fn_addr(api.quasar_class_getName);
        case 25: return base.fn_addr(api.quasar_class_getSuperclass);
        case 26: return base.fn_addr(api.quasar_class_isMetaClass);
        case 27: return base.fn_addr(api.quasar_class_getInstanceSize);
        case 28: return base.fn_addr(api.quasar_class_createInstance);
        case 29: return base.fn_addr(api.quasar_object_dispose);
        case 30: return base.fn_addr(api.quasar_objc_getClassList);
        case 31: return base.fn_addr(api.quasar_objc_copyClassList);
        case 32: return base.fn_addr(api.quasar_class_getInstanceMethod);
        case 33: return base.fn_addr(api.quasar_class_getClassMethod);
        case 34: return base.fn_addr(api.quasar_class_getMethodImplementation);
        case 35: return base.fn_addr(api.quasar_class_respondsToSelector);
        case 36: return base.fn_addr(api.quasar_class_addMethod);
        case 37: return base.fn_addr(api.quasar_class_replaceMethod);
        case 38: return base.fn_addr(api.quasar_method_getName);
        case 39: return base.fn_addr(api.quasar_method_getImplementation);
        case 40: return base.fn_addr(api.quasar_method_getTypeEncoding);
        case 41: return base.fn_addr(api.quasar_method_setImplementation);
        case 42: return base.fn_addr(api.quasar_method_exchangeImplementations);
        case 43: return base.fn_addr(api.quasar_class_copyMethodList);
        case 44: return base.fn_addr(api.quasar_objc_getProtocol);
        case 45: return base.fn_addr(api.quasar_protocol_getName);
        case 46: return base.fn_addr(api.quasar_protocol_conformsToProtocol);
        case 47: return base.fn_addr(api.quasar_protocol_isEqual);
        case 48: return base.fn_addr(api.quasar_class_conformsToProtocol);
        case 49: return base.fn_addr(api.quasar_class_addProtocol);
        case 50: return base.fn_addr(api.quasar_class_getInstanceVariable);
        case 51: return base.fn_addr(api.quasar_ivar_getName);
        case 52: return base.fn_addr(api.quasar_ivar_getTypeEncoding);
        case 53: return base.fn_addr(api.quasar_ivar_getOffset);
        case 54: return base.fn_addr(api.quasar_objc_allocateClassPair);
        case 55: return base.fn_addr(api.quasar_class_addIvar);
        case 56: return base.fn_addr(api.quasar_objc_registerClassPair);
        case 57: return base.fn_addr(api.quasar_objc_disposeClassPair);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (text.equals(name(i), n)) return some(address(i));
    }
    return none;
}
