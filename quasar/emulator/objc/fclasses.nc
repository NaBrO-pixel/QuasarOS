// emulator.objc.fclasses: Foundation's classes, set up and exported
// (docs/OBJC_RUNTIME.md §7, milestone O5, OD-8).
//
// init() makes every class (objc.fbase, fstring, fvalue, fcollect,
// fmethod), sets the forwarding handler, turns
// the remaining CoreFoundation types' slots into __NSCFType classes, adds
// the variadic methods (objc.fvarargs) and sets CF's hooks. It runs once,
// when the frameworks are set up (libraries.frameworks.init), before any
// guest code. Foundation exports the classes as _OBJC_CLASS_$_ and
// _OBJC_METACLASS_$_ symbols and the exception names as NSString
// constants.
@mode(controlled) module emulator.objc.fclasses;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.error;
import emulator.libraries.cf.date;
import emulator.libraries.cf.timezone;
import emulator.libraries.cf.calendar;
import emulator.libraries.cf.locale;
import emulator.libraries.cf.url;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fcharset;
import emulator.objc.fmisc;
import emulator.objc.fcollect;
import emulator.objc.fmethod;
import emulator.objc.fset;
import emulator.objc.fstring;
import emulator.objc.ftext;
import emulator.objc.fpath;
import emulator.objc.fscanner;
import emulator.objc.fdate;
import emulator.objc.fcalendar;
import emulator.objc.flocale;
import emulator.objc.fprocess;
import emulator.objc.ffile;
import emulator.objc.fhandle;
import emulator.objc.fbundle;
import emulator.objc.fplist;
import emulator.objc.fjson;
import emulator.objc.fdefaults;
import emulator.objc.fcoder;
import emulator.libraries.cf.runloop;
import emulator.objc.frunloop;
import emulator.objc.fnotify;
import emulator.objc.fthread;
import emulator.objc.foperation;
import emulator.objc.fkvc;
import emulator.objc.fkvo;
import emulator.objc.fpredicate;
import emulator.objc.fundo;
import emulator.objc.ftransform;
import emulator.objc.fregex;
import emulator.objc.fnumfmt;
import emulator.objc.fdatefmt;
import emulator.objc.fattr;
import emulator.objc.ftask;
import emulator.objc.furl;
import emulator.objc.fvalue;
import emulator.cocoa.appkit;
import emulator.cocoa.textkit;
import emulator.objc.faffine;
import emulator.objc.fdesktop;
import emulator.objc.fscript;
import emulator.objc.fvarargs;
import emulator.objc.nsobject;
import emulator.objc.unwind;

static bool READY = false;
// The va_list functions the assembly entry points call, kept referenced.
static u64[8] KEEP = {};

bool bridged_type(u64 t) {
    return t == base.TYPE_STRING || t == base.TYPE_NUMBER || t == base.TYPE_BOOLEAN || t == base.TYPE_NULL ||
           t == base.TYPE_ARRAY || t == base.TYPE_DICTIONARY || t == base.TYPE_DATA ||
           t == base.TYPE_SET || t == base.TYPE_BAG || t == charset.TYPE || t == error.TYPE || t == date.TYPE || t == timezone.TYPE || t == calendar.TYPE || t == locale.TYPE || t == url.TYPE || t == runloop.TYPE_TIMER || textkit.owns_type(t);
}

public void init() {
    unsafe {
        if (READY) return;
        READY = true;
        KEEP[0] = base.fn_addr(fstring.quasar_NSString_stringWithFormatv);
        KEEP[1] = base.fn_addr(fstring.quasar_NSString_initWithFormatv);
        KEEP[2] = base.fn_addr(fstring.quasar_NSString_stringByAppendingFormatv);
        KEEP[3] = base.fn_addr(fstring.quasar_NSMutableString_appendFormatv);
        KEEP[4] = base.fn_addr(fcollect.quasar_NSArray_arrayWithObjectsv);
        KEEP[5] = base.fn_addr(fcollect.quasar_NSArray_initWithObjectsv);
        KEEP[6] = base.fn_addr(fcollect.quasar_NSDictionary_dictionaryWithObjectsAndKeysv);
        KEEP[7] = base.fn_addr(fbase.quasar_NSException_raiseFormatv);
    }
    nsobject.init();
    fbase.set_hooks();
    unwind.set_uncaught(base.fn_addr(fbase.quasar_fnd_uncaught));
    dispatch.set_unrecognized(base.fn_addr(fbase.quasar_fnd_unrecognized));
    dispatch.set_forwarding(base.fn_addr(fmethod.quasar_fnd_forward));
    for (u32 i = 0; i < fbase.NAMES; i++) {
        u64 n = fbase.name_of(i);
    }
    classes.LOCK.lock();
    fbase.install();
    fstring.install();
    fvalue.install();
    fcollect.install();
    fmethod.install();
    fset.install();
    fcharset.install();
    fmisc.install();
    ftext.install();
    fpath.install();
    fscanner.install();
    fdate.install();
    fcalendar.install();
    flocale.install();
    fprocess.install();
    furl.install();
    ffile.install();
    fhandle.install();
    fbundle.install();
    fplist.install();
    fjson.install();
    fdefaults.install();
    fcoder.install();
    frunloop.install();
    fnotify.install();
    fthread.install();
    foperation.install();
    fkvc.install();
    fkvo.install();
    fpredicate.install(fvarargs.entry(fvarargs.PREDICATE_WITH_FORMAT));
    fundo.install();
    ftransform.install();
    fregex.install();
    fnumfmt.install();
    fdatefmt.install();
    fattr.install();
    ftask.install();
    fscript.install(fvarargs.entry(fvarargs.ASSERT_METHOD), fvarargs.entry(fvarargs.ASSERT_FUNCTION));
    fdesktop.install();
    faffine.install();
    appkit.install();
    u64 root = nsobject.class_object();
    for (u64 t = 1; t < base.MAX_TYPES; t++) {
        if (!base.is_registered(t) || bridged_type(t)) continue;
        u64 c = fbase.define("__NSCFType", root, base.class_word(t), 8);
        fbase.bridged(c);
    }
    u64 ns = fbase.cls(fbase.NSSTRING);
    fbase.cm(ns, "stringWithFormat:", "@24@0:8@16", fvarargs.entry(fvarargs.STRING_WITH_FORMAT));
    fbase.im(ns, "initWithFormat:", "@24@0:8@16", fvarargs.entry(fvarargs.INIT_WITH_FORMAT));
    // The va_list form: a System V va_list is passed as a pointer to its
    // record, which is what the variadic entry hands the same function.
    fbase.im(ns, "initWithFormat:arguments:", "@32@0:8@16^v24", base.fn_addr(fstring.quasar_NSString_initWithFormatv));
    fbase.im(ns, "stringByAppendingFormat:", "@24@0:8@16", fvarargs.entry(fvarargs.STRING_BY_APPENDING_FORMAT));
    fbase.im(fbase.cls(fbase.NSMUTABLESTRING), "appendFormat:", "v24@0:8@16", fvarargs.entry(fvarargs.APPEND_FORMAT));
    fbase.cm(fbase.cls(fbase.NSARRAY), "arrayWithObjects:", "@24@0:8@16", fvarargs.entry(fvarargs.ARRAY_WITH_OBJECTS));
    fbase.im(fbase.cls(fbase.NSARRAY), "initWithObjects:", "@24@0:8@16", fvarargs.entry(fvarargs.INIT_WITH_OBJECTS));
    fbase.cm(fbase.cls(fbase.NSDICTIONARY), "dictionaryWithObjectsAndKeys:", "@24@0:8@16", fvarargs.entry(fvarargs.DICTIONARY_WITH_OBJECTS_AND_KEYS));
    fbase.cm(fbase.cls(fbase.NSEXCEPTION), "raise:format:", "v32@0:8@16@24", fvarargs.entry(fvarargs.RAISE_FORMAT));
    fbase.cm(fbase.cls(fbase.NSSET), "setWithObjects:", "@24@0:8@16", fvarargs.entry(fvarargs.SET_WITH_OBJECTS));
    fbase.im(fbase.cls(fbase.NSSET), "initWithObjects:", "@24@0:8@16", fvarargs.entry(fvarargs.SET_INIT_WITH_OBJECTS));
    classes.LOCK.unlock();
}

// ---- exports ----------------------------------------------------------------------------

// The exported classes, in symbol order.
constexpr u32 NCLASSES = 77;
u32 class_id(u32 i) {
    switch (i) {
        case 0: return fbase.NSSTRING;
        case 1: return fbase.NSMUTABLESTRING;
        case 2: return fbase.NSVALUE;
        case 3: return fbase.NSNUMBER;
        case 4: return fbase.NSNULL;
        case 5: return fbase.NSARRAY;
        case 6: return fbase.NSMUTABLEARRAY;
        case 7: return fbase.NSDICTIONARY;
        case 8: return fbase.NSMUTABLEDICTIONARY;
        case 9: return fbase.NSDATA;
        case 10: return fbase.NSMUTABLEDATA;
        case 11: return fbase.NSEXCEPTION;
        case 12: return fbase.NSAUTORELEASEPOOL;
        case 13: return fbase.NSENUMERATOR;
        case 14: return fbase.NSMETHODSIGNATURE;
        case 15: return fbase.NSINVOCATION;
        case 16: return fbase.NSSET;
        case 17: return fbase.NSMUTABLESET;
        case 18: return fbase.NSCOUNTEDSET;
        case 19: return fbase.NSORDEREDSET;
        case 20: return fbase.NSMUTABLEORDEREDSET;
        case 21: return fbase.NSINDEXSET;
        case 22: return fbase.NSMUTABLEINDEXSET;
        case 23: return fbase.NSCHARACTERSET;
        case 24: return fbase.NSMUTABLECHARACTERSET;
        case 25: return fbase.NSERROR;
        case 26: return fbase.NSUUID;
        case 27: return fbase.NSSORTDESCRIPTOR;
        case 28: return fbase.NSSCANNER;
        case 29: return fbase.NSDATE;
        case 30: return fbase.NSTIMEZONE;
        case 31: return fbase.NSCALENDAR;
        case 32: return fbase.NSDATECOMPONENTS;
        case 33: return fbase.NSDATEINTERVAL;
        case 34: return fbase.NSFORMATTER;
        case 35: return fbase.NSISO8601DATEFORMATTER;
        case 36: return fbase.NSLOCALE;
        case 37: return fbase.NSPROCESSINFO;
        case 38: return fbase.NSURL;
        case 39: return fbase.NSURLCOMPONENTS;
        case 40: return fbase.NSURLQUERYITEM;
        case 41: return fbase.NSFILEMANAGER;
        case 42: return fbase.NSDIRECTORYENUMERATOR;
        case 43: return fbase.NSFILEHANDLE;
        case 44: return fbase.NSBUNDLE;
        case 45: return fbase.NSPROPERTYLISTSERIALIZATION;
        case 46: return fbase.NSJSONSERIALIZATION;
        case 47: return fbase.NSUSERDEFAULTS;
        case 48: return fbase.NSCODER;
        case 49: return fbase.NSKEYEDARCHIVER;
        case 50: return fbase.NSKEYEDUNARCHIVER;
        case 51: return fbase.NSRUNLOOP;
        case 52: return fbase.NSTIMER;
        case 53: return fbase.NSNOTIFICATION;
        case 54: return fbase.NSNOTIFICATIONCENTER;
        case 55: return fbase.NSTHREAD;
        case 56: return fbase.NSLOCK;
        case 57: return fbase.NSRECURSIVELOCK;
        case 58: return fbase.NSCONDITION;
        case 59: return fbase.NSCONDITIONLOCK;
        case 60: return fbase.NSOPERATION;
        case 61: return fbase.NSBLOCKOPERATION;
        case 62: return fbase.NSOPERATIONQUEUE;
        case 63: return fbase.NSPREDICATE;
        case 64: return fbase.NSCOMPARISONPREDICATE;
        case 65: return fbase.NSCOMPOUNDPREDICATE;
        case 66: return fbase.NSEXPRESSION;
        case 67: return fbase.NSUNDOMANAGER;
        case 68: return fbase.NSREGULAREXPRESSION;
        case 69: return fbase.NSTEXTCHECKINGRESULT;
        case 70: return fbase.NSNUMBERFORMATTER;
        case 71: return fbase.NSBYTECOUNTFORMATTER;
        case 72: return fbase.NSDATEFORMATTER;
        case 73: return fbase.NSATTRIBUTEDSTRING;
        case 74: return fbase.NSMUTABLEATTRIBUTEDSTRING;
        case 75: return fbase.NSTASK;
        default: return fbase.NSPIPE;
    }
}
str<'static> class_symbol(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSString";
        case 1: return "_OBJC_CLASS_$_NSMutableString";
        case 2: return "_OBJC_CLASS_$_NSValue";
        case 3: return "_OBJC_CLASS_$_NSNumber";
        case 4: return "_OBJC_CLASS_$_NSNull";
        case 5: return "_OBJC_CLASS_$_NSArray";
        case 6: return "_OBJC_CLASS_$_NSMutableArray";
        case 7: return "_OBJC_CLASS_$_NSDictionary";
        case 8: return "_OBJC_CLASS_$_NSMutableDictionary";
        case 9: return "_OBJC_CLASS_$_NSData";
        case 10: return "_OBJC_CLASS_$_NSMutableData";
        case 11: return "_OBJC_CLASS_$_NSException";
        case 12: return "_OBJC_CLASS_$_NSAutoreleasePool";
        case 13: return "_OBJC_CLASS_$_NSEnumerator";
        case 14: return "_OBJC_CLASS_$_NSMethodSignature";
        case 15: return "_OBJC_CLASS_$_NSInvocation";
        case 16: return "_OBJC_CLASS_$_NSSet";
        case 17: return "_OBJC_CLASS_$_NSMutableSet";
        case 18: return "_OBJC_CLASS_$_NSCountedSet";
        case 19: return "_OBJC_CLASS_$_NSOrderedSet";
        case 20: return "_OBJC_CLASS_$_NSMutableOrderedSet";
        case 21: return "_OBJC_CLASS_$_NSIndexSet";
        case 22: return "_OBJC_CLASS_$_NSMutableIndexSet";
        case 23: return "_OBJC_CLASS_$_NSCharacterSet";
        case 24: return "_OBJC_CLASS_$_NSMutableCharacterSet";
        case 25: return "_OBJC_CLASS_$_NSError";
        case 26: return "_OBJC_CLASS_$_NSUUID";
        case 27: return "_OBJC_CLASS_$_NSSortDescriptor";
        case 28: return "_OBJC_CLASS_$_NSScanner";
        case 29: return "_OBJC_CLASS_$_NSDate";
        case 30: return "_OBJC_CLASS_$_NSTimeZone";
        case 31: return "_OBJC_CLASS_$_NSCalendar";
        case 32: return "_OBJC_CLASS_$_NSDateComponents";
        case 33: return "_OBJC_CLASS_$_NSDateInterval";
        case 34: return "_OBJC_CLASS_$_NSFormatter";
        case 35: return "_OBJC_CLASS_$_NSISO8601DateFormatter";
        case 36: return "_OBJC_CLASS_$_NSLocale";
        case 37: return "_OBJC_CLASS_$_NSProcessInfo";
        case 38: return "_OBJC_CLASS_$_NSURL";
        case 39: return "_OBJC_CLASS_$_NSURLComponents";
        case 40: return "_OBJC_CLASS_$_NSURLQueryItem";
        case 41: return "_OBJC_CLASS_$_NSFileManager";
        case 42: return "_OBJC_CLASS_$_NSDirectoryEnumerator";
        case 43: return "_OBJC_CLASS_$_NSFileHandle";
        case 44: return "_OBJC_CLASS_$_NSBundle";
        case 45: return "_OBJC_CLASS_$_NSPropertyListSerialization";
        case 46: return "_OBJC_CLASS_$_NSJSONSerialization";
        case 47: return "_OBJC_CLASS_$_NSUserDefaults";
        case 48: return "_OBJC_CLASS_$_NSCoder";
        case 49: return "_OBJC_CLASS_$_NSKeyedArchiver";
        case 50: return "_OBJC_CLASS_$_NSKeyedUnarchiver";
        case 51: return "_OBJC_CLASS_$_NSRunLoop";
        case 52: return "_OBJC_CLASS_$_NSTimer";
        case 53: return "_OBJC_CLASS_$_NSNotification";
        case 54: return "_OBJC_CLASS_$_NSNotificationCenter";
        case 55: return "_OBJC_CLASS_$_NSThread";
        case 56: return "_OBJC_CLASS_$_NSLock";
        case 57: return "_OBJC_CLASS_$_NSRecursiveLock";
        case 58: return "_OBJC_CLASS_$_NSCondition";
        case 59: return "_OBJC_CLASS_$_NSConditionLock";
        case 60: return "_OBJC_CLASS_$_NSOperation";
        case 61: return "_OBJC_CLASS_$_NSBlockOperation";
        case 62: return "_OBJC_CLASS_$_NSOperationQueue";
        case 63: return "_OBJC_CLASS_$_NSPredicate";
        case 64: return "_OBJC_CLASS_$_NSComparisonPredicate";
        case 65: return "_OBJC_CLASS_$_NSCompoundPredicate";
        case 66: return "_OBJC_CLASS_$_NSExpression";
        case 67: return "_OBJC_CLASS_$_NSUndoManager";
        case 68: return "_OBJC_CLASS_$_NSRegularExpression";
        case 69: return "_OBJC_CLASS_$_NSTextCheckingResult";
        case 70: return "_OBJC_CLASS_$_NSNumberFormatter";
        case 71: return "_OBJC_CLASS_$_NSByteCountFormatter";
        case 72: return "_OBJC_CLASS_$_NSDateFormatter";
        case 73: return "_OBJC_CLASS_$_NSAttributedString";
        case 74: return "_OBJC_CLASS_$_NSMutableAttributedString";
        case 75: return "_OBJC_CLASS_$_NSTask";
        default: return "_OBJC_CLASS_$_NSPipe";
    }
}
str<'static> meta_symbol(u32 i) {
    switch (i) {
        case 0: return "_OBJC_METACLASS_$_NSString";
        case 1: return "_OBJC_METACLASS_$_NSMutableString";
        case 2: return "_OBJC_METACLASS_$_NSValue";
        case 3: return "_OBJC_METACLASS_$_NSNumber";
        case 4: return "_OBJC_METACLASS_$_NSNull";
        case 5: return "_OBJC_METACLASS_$_NSArray";
        case 6: return "_OBJC_METACLASS_$_NSMutableArray";
        case 7: return "_OBJC_METACLASS_$_NSDictionary";
        case 8: return "_OBJC_METACLASS_$_NSMutableDictionary";
        case 9: return "_OBJC_METACLASS_$_NSData";
        case 10: return "_OBJC_METACLASS_$_NSMutableData";
        case 11: return "_OBJC_METACLASS_$_NSException";
        case 12: return "_OBJC_METACLASS_$_NSAutoreleasePool";
        case 13: return "_OBJC_METACLASS_$_NSEnumerator";
        case 14: return "_OBJC_METACLASS_$_NSMethodSignature";
        case 15: return "_OBJC_METACLASS_$_NSInvocation";
        case 16: return "_OBJC_METACLASS_$_NSSet";
        case 17: return "_OBJC_METACLASS_$_NSMutableSet";
        case 18: return "_OBJC_METACLASS_$_NSCountedSet";
        case 19: return "_OBJC_METACLASS_$_NSOrderedSet";
        case 20: return "_OBJC_METACLASS_$_NSMutableOrderedSet";
        case 21: return "_OBJC_METACLASS_$_NSIndexSet";
        case 22: return "_OBJC_METACLASS_$_NSMutableIndexSet";
        case 23: return "_OBJC_METACLASS_$_NSCharacterSet";
        case 24: return "_OBJC_METACLASS_$_NSMutableCharacterSet";
        case 25: return "_OBJC_METACLASS_$_NSError";
        case 26: return "_OBJC_METACLASS_$_NSUUID";
        case 27: return "_OBJC_METACLASS_$_NSSortDescriptor";
        case 28: return "_OBJC_METACLASS_$_NSScanner";
        case 29: return "_OBJC_METACLASS_$_NSDate";
        case 30: return "_OBJC_METACLASS_$_NSTimeZone";
        case 31: return "_OBJC_METACLASS_$_NSCalendar";
        case 32: return "_OBJC_METACLASS_$_NSDateComponents";
        case 33: return "_OBJC_METACLASS_$_NSDateInterval";
        case 34: return "_OBJC_METACLASS_$_NSFormatter";
        case 35: return "_OBJC_METACLASS_$_NSISO8601DateFormatter";
        case 36: return "_OBJC_METACLASS_$_NSLocale";
        case 37: return "_OBJC_METACLASS_$_NSProcessInfo";
        case 38: return "_OBJC_METACLASS_$_NSURL";
        case 39: return "_OBJC_METACLASS_$_NSURLComponents";
        case 40: return "_OBJC_METACLASS_$_NSURLQueryItem";
        case 41: return "_OBJC_METACLASS_$_NSFileManager";
        case 42: return "_OBJC_METACLASS_$_NSDirectoryEnumerator";
        case 43: return "_OBJC_METACLASS_$_NSFileHandle";
        case 44: return "_OBJC_METACLASS_$_NSBundle";
        case 45: return "_OBJC_METACLASS_$_NSPropertyListSerialization";
        case 46: return "_OBJC_METACLASS_$_NSJSONSerialization";
        case 47: return "_OBJC_METACLASS_$_NSUserDefaults";
        case 48: return "_OBJC_METACLASS_$_NSCoder";
        case 49: return "_OBJC_METACLASS_$_NSKeyedArchiver";
        case 50: return "_OBJC_METACLASS_$_NSKeyedUnarchiver";
        case 51: return "_OBJC_METACLASS_$_NSRunLoop";
        case 52: return "_OBJC_METACLASS_$_NSTimer";
        case 53: return "_OBJC_METACLASS_$_NSNotification";
        case 54: return "_OBJC_METACLASS_$_NSNotificationCenter";
        case 55: return "_OBJC_METACLASS_$_NSThread";
        case 56: return "_OBJC_METACLASS_$_NSLock";
        case 57: return "_OBJC_METACLASS_$_NSRecursiveLock";
        case 58: return "_OBJC_METACLASS_$_NSCondition";
        case 59: return "_OBJC_METACLASS_$_NSConditionLock";
        case 60: return "_OBJC_METACLASS_$_NSOperation";
        case 61: return "_OBJC_METACLASS_$_NSBlockOperation";
        case 62: return "_OBJC_METACLASS_$_NSOperationQueue";
        case 63: return "_OBJC_METACLASS_$_NSPredicate";
        case 64: return "_OBJC_METACLASS_$_NSComparisonPredicate";
        case 65: return "_OBJC_METACLASS_$_NSCompoundPredicate";
        case 66: return "_OBJC_METACLASS_$_NSExpression";
        case 67: return "_OBJC_METACLASS_$_NSUndoManager";
        case 68: return "_OBJC_METACLASS_$_NSRegularExpression";
        case 69: return "_OBJC_METACLASS_$_NSTextCheckingResult";
        case 70: return "_OBJC_METACLASS_$_NSNumberFormatter";
        case 71: return "_OBJC_METACLASS_$_NSByteCountFormatter";
        case 72: return "_OBJC_METACLASS_$_NSDateFormatter";
        case 73: return "_OBJC_METACLASS_$_NSAttributedString";
        case 74: return "_OBJC_METACLASS_$_NSMutableAttributedString";
        case 75: return "_OBJC_METACLASS_$_NSTask";
        default: return "_OBJC_METACLASS_$_NSPipe";
    }
}
str<'static> name_symbol(u32 i) {
    switch (i) {
        case 0: return "_NSInvalidArgumentException";
        case 1: return "_NSRangeException";
        case 2: return "_NSGenericException";
        case 3: return "_NSInternalInconsistencyException";
        case 4: return "_NSFileHandleOperationException";
        default: return "_NSUndefinedKeyException";
    }
}

// Every symbol: the classes, the metaclasses, the exception names, and
// NSException's @catch type (O6).
public constexpr u32 COUNT = 161;
constexpr u32 EHTYPE = 160;

// _OBJC_EHTYPE_$_NSException: {objc_ehtype_vtable + 16, "NSException",
// the class}, what @catch (NSException *) refers to.
static u64[3] EHTYPE_NSEXCEPTION = {};
u64 ehtype() {
    unsafe {
        if (EHTYPE_NSEXCEPTION[0] == 0) {
            EHTYPE_NSEXCEPTION[0] = unwind.ehtype_vtable() + 16;
            EHTYPE_NSEXCEPTION[1] = classes.copy_cstr("NSException");
            EHTYPE_NSEXCEPTION[2] = fbase.cls(fbase.NSEXCEPTION);
        }
        return u64(addr(&EHTYPE_NSEXCEPTION));
    }
}

public str<'static> name(u32 i) {
    if (i == EHTYPE) return "_OBJC_EHTYPE_$_NSException";
    if (i < NCLASSES) return class_symbol(i);
    if (i < 2 * NCLASSES) return meta_symbol(i - NCLASSES);
    return name_symbol(i - 2 * NCLASSES);
}

public u64 address(u32 i) {
    init();
    if (i == EHTYPE) return ehtype();
    if (i < NCLASSES) return fbase.cls(class_id(i));
    if (i < 2 * NCLASSES) {
        u64 c = fbase.cls(class_id(i - NCLASSES));
        return c == 0 ? 0 : classes.isa(c);
    }
    return fbase.name_cell(i - 2 * NCLASSES);
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (text.equals(n, name(i))) {
            u64 a = address(i);
            if (a == 0) return none;
            return some(a);
        }
    }
    return none;
}

public bool is_data(str n) { return lookup_index(n); }
bool lookup_index(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (text.equals(n, name(i))) return true;
    }
    return false;
}
