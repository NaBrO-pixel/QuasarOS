// emulator.objc.fbase: what Foundation's classes share (docs/OBJC_RUNTIME.md
// §7, milestone O5): defining classes in Quasar's memory, the registry of
// Foundation's classes, the methods every bridged CoreFoundation class
// has, CF's hooks for Objective-C objects, and NSException with raising.
//
// Toll-free bridging (OD-8): a CoreFoundation object's isa is its type's
// class slot (libraries.cf.base), and each slot is made an Objective-C
// class here (__NSCFString and the others), so CF objects answer messages;
// [[NSString alloc] init...] and the other initializers return CF
// objects, so what Foundation makes, CF takes. CF functions given
// Objective-C objects send them retain, release, isEqual:, hash and
// description through the hooks set here.
@mode(controlled) module emulator.objc.fbase;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.format;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.memory;
import emulator.objc.nsobject;

extern "C" {
    c_int write(c_int fd, const u8* buf, usize n);
    void abort();
}

// ---- the registry ------------------------------------------------------------------------

public constexpr u32 NSSTRING = 0;
public constexpr u32 NSMUTABLESTRING = 1;
public constexpr u32 NSCFSTRING = 2;
public constexpr u32 NSVALUE = 3;
public constexpr u32 NSNUMBER = 4;
public constexpr u32 NSCFNUMBER = 5;
public constexpr u32 NSCFBOOLEAN = 6;
public constexpr u32 NSNULL = 7;
public constexpr u32 NSARRAY = 8;
public constexpr u32 NSMUTABLEARRAY = 9;
public constexpr u32 NSCFARRAY = 10;
public constexpr u32 NSDICTIONARY = 11;
public constexpr u32 NSMUTABLEDICTIONARY = 12;
public constexpr u32 NSCFDICTIONARY = 13;
public constexpr u32 NSDATA = 14;
public constexpr u32 NSMUTABLEDATA = 15;
public constexpr u32 NSCFDATA = 16;
public constexpr u32 NSEXCEPTION = 17;
public constexpr u32 NSAUTORELEASEPOOL = 18;
public constexpr u32 NSENUMERATOR = 19;
public constexpr u32 NSMETHODSIGNATURE = 20;
public constexpr u32 NSINVOCATION = 21;
public constexpr u32 NSSET = 22;
public constexpr u32 NSMUTABLESET = 23;
public constexpr u32 NSCFSET = 24;
public constexpr u32 NSCOUNTEDSET = 25;
public constexpr u32 NSCFBAG = 26;
public constexpr u32 NSORDEREDSET = 27;
public constexpr u32 NSMUTABLEORDEREDSET = 28;
public constexpr u32 NSINDEXSET = 29;
public constexpr u32 NSMUTABLEINDEXSET = 30;
public constexpr u32 NSCHARACTERSET = 31;
public constexpr u32 NSMUTABLECHARACTERSET = 32;
public constexpr u32 NSCFCHARACTERSET = 33;
public constexpr u32 NSERROR = 34;
public constexpr u32 NSUUID = 35;
public constexpr u32 NSSORTDESCRIPTOR = 36;
public constexpr u32 NSSCANNER = 37;
public constexpr u32 NSDATE = 38;
public constexpr u32 NSCFDATE = 39;
public constexpr u32 NSTIMEZONE = 40;
public constexpr u32 NSCFTIMEZONE = 41;
public constexpr u32 NSCALENDAR = 42;
public constexpr u32 NSCFCALENDAR = 43;
public constexpr u32 NSDATECOMPONENTS = 44;
public constexpr u32 NSDATEINTERVAL = 45;
public constexpr u32 NSFORMATTER = 46;
public constexpr u32 NSISO8601DATEFORMATTER = 47;
public constexpr u32 NSLOCALE = 48;
public constexpr u32 NSCFLOCALE = 49;
public constexpr u32 NSPROCESSINFO = 50;
public constexpr u32 NSURL = 51;
public constexpr u32 NSCFURL = 52;
public constexpr u32 NSURLCOMPONENTS = 53;
public constexpr u32 NSURLQUERYITEM = 54;
public constexpr u32 NSFILEMANAGER = 55;
public constexpr u32 NSDIRECTORYENUMERATOR = 56;
public constexpr u32 NSFILEHANDLE = 57;
public constexpr u32 NSBUNDLE = 58;
public constexpr u32 NSPROPERTYLISTSERIALIZATION = 59;
public constexpr u32 NSJSONSERIALIZATION = 60;
public constexpr u32 NSUSERDEFAULTS = 61;
public constexpr u32 NSCODER = 62;
public constexpr u32 NSKEYEDARCHIVER = 63;
public constexpr u32 NSKEYEDUNARCHIVER = 64;
public constexpr u32 NSRUNLOOP = 65;
public constexpr u32 NSTIMER = 66;
public constexpr u32 NSCFTIMER = 67;
public constexpr u32 NSNOTIFICATION = 68;
public constexpr u32 NSNOTIFICATIONCENTER = 69;
public constexpr u32 NSTHREAD = 70;
public constexpr u32 NSLOCK = 71;
public constexpr u32 NSRECURSIVELOCK = 72;
public constexpr u32 NSCONDITION = 73;
public constexpr u32 NSCONDITIONLOCK = 74;
public constexpr u32 NSOPERATION = 75;
public constexpr u32 NSBLOCKOPERATION = 76;
public constexpr u32 NSOPERATIONQUEUE = 77;
public constexpr u32 NSPREDICATE = 78;
public constexpr u32 NSCOMPARISONPREDICATE = 79;
public constexpr u32 NSCOMPOUNDPREDICATE = 80;
public constexpr u32 NSEXPRESSION = 81;
public constexpr u32 NSUNDOMANAGER = 82;
public constexpr u32 NSREGULAREXPRESSION = 83;
public constexpr u32 NSTEXTCHECKINGRESULT = 84;
public constexpr u32 NSNUMBERFORMATTER = 85;
public constexpr u32 NSBYTECOUNTFORMATTER = 86;
public constexpr u32 NSDATEFORMATTER = 87;
public constexpr u32 NSATTRIBUTEDSTRING = 88;
public constexpr u32 NSMUTABLEATTRIBUTEDSTRING = 89;
public constexpr u32 NSTASK = 90;
public constexpr u32 NSPIPE = 91;
public constexpr u32 COUNT = 92;

static u64[COUNT] CLASSES = {};

public u64 cls(u32 id) { unsafe { return CLASSES[usize(id)]; } }
public void set_cls(u32 id, u64 c) { unsafe { CLASSES[usize(id)] = c; } }

// ---- defining classes (the caller holds classes.LOCK) ------------------------------------

// A class named name, a subclass of sup, whose instances are size bytes;
// at is the class object's memory (a CF type's slot), or 0 for new
// memory. Returns the class.
public u64 define(str<'static> name, u64 sup, u64 at, u32 size) {
    u64 c = at != 0 ? at : classes.alloc(40);
    u64 m = classes.alloc(40);
    u64 n = classes.copy_cstr(name);
    classes.wr(c, m);
    classes.wr(c + 8, sup);
    classes.wr(m, nsobject.metaclass());
    classes.wr(m + 8, classes.isa(sup));
    classes.State& ms = classes.attach(m, n, classes.META | classes.REALIZED);
    ms->instance_size = 40;
    ms->instance_start = 40;
    classes.State& cs = classes.attach(c, n, classes.REALIZED);
    cs->instance_size = size;
    cs->instance_start = 8;
    bool fresh = classes.register_name(c, name);
    return c;
}

// An instance method of class c; a later definition replaces an earlier
// one (a class's own methods after the bridged ones it shares).
public void im(u64 c, str sel, str types, u64 imp) {
    if (classes.state(c) is some(s)) {
        u64 r = classes.put_method(s, classes.sel_intern_str(sel), classes.copy_cstr(types), imp, true);
    }
}
// A class method of class c.
public void cm(u64 c, str sel, str types, u64 imp) { im(classes.isa(c), sel, types, imp); }

// Whether object o's class is c or a subclass of it.
public bool kind_of(u64 o, u64 c) {
    if (o == 0) return false;
    u64 k = classes.isa(o);
    u32 guard = 0;
    while (k != 0 && guard < 64) {
        if (k == c) return true;
        k = classes.superclass(k);
        guard++;
    }
    return false;
}

// Whether instance o of an abstract class is a placeholder from +alloc
// (not yet a CF object) of class c or a subclass.
public bool placeholder(u64 o) { return o != 0 && base.type_of(o) == 0; }

// Frees a placeholder that an initializer replaced.
public void drop(u64 o) {
    if (placeholder(o)) nsobject.dispose(o);
}

// ---- small helpers ------------------------------------------------------------------------

public u64 ar(u64 o) { return arc.quasar_objc_autorelease(o); }
public u64 retain(u64 o) { return arc.quasar_objc_retain(o); }
public void release(u64 o) { arc.quasar_objc_release(o); }
public u64 send0(u64 o, u64 sel) { return dispatch.send0(o, sel); }
public u64 send1(u64 o, u64 sel, u64 a) { return dispatch.send1(o, sel, a); }
// The selector named s (takes the runtime's lock: never call it while
// holding it).
public u64 sel(str s) {
    classes.LOCK.lock();
    u64 r = classes.sel_intern_str(s);
    classes.LOCK.unlock();
    return r;
}

// A new CF string (+1) of UTF-8 text s.
public u64 cfstr(str s) { return string.from_str(s); }

// The next integer or pointer argument of a System V va_list at va
// ({gp_offset, fp_offset, overflow_arg_area, reg_save_area}).
public u64 va_next(u64 va) {
    u32 gp = base.load32(va);
    if (gp < 48) {
        base.store32(va, gp + 8);
        return base.load64(base.load64(va + 16) + u64(gp));
    }
    u64 o = base.load64(va + 8);
    base.store64(va + 8, o + 8);
    return base.load64(o);
}

// The class name of o, for messages.
public str<'static> class_name(u64 o) { return classes.name(classes.isa(o)); }

// ---- the methods of every bridged class ---------------------------------------------------

extern "C" u64 quasar_NSCF_retain(u64 o, u64 cmd) {
    base.retain(o);
    return o;
}
extern "C" void quasar_NSCF_release(u64 o, u64 cmd) { object.release(o); }
extern "C" u64 quasar_NSCF_retainCount(u64 o, u64 cmd) { return base.retain_count(o); }
extern "C" u64 quasar_NSCF_hash(u64 o, u64 cmd) { return object.hash(o); }
extern "C" u8 quasar_NSCF_isEqual(u64 o, u64 cmd, u64 x) { return x != 0 && object.equal(o, x) ? 1 : 0; }
public extern "C" u64 quasar_NSCF_description(u64 o, u64 cmd) { return ar(object.describe(o)); }

// Installs them on class c (a CF type's slot).
public void bridged(u64 c) {
    im(c, "retain", "@16@0:8", base.fn_addr(quasar_NSCF_retain));
    im(c, "release", "v16@0:8", base.fn_addr(quasar_NSCF_release));
    im(c, "retainCount", "Q16@0:8", base.fn_addr(quasar_NSCF_retainCount));
    im(c, "hash", "Q16@0:8", base.fn_addr(quasar_NSCF_hash));
    im(c, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSCF_isEqual));
    im(c, "description", "@16@0:8", base.fn_addr(quasar_NSCF_description));
    im(c, "debugDescription", "@16@0:8", base.fn_addr(quasar_NSCF_description));
}

// ---- NSObject's description -------------------------------------------------------------

// "<Name: 0x...>" for an instance, the name for a class.
extern "C" u64 quasar_NSObject_description(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    buf.byte(&mut b, '<');
    buf.text(&mut b, class_name(o));
    buf.text(&mut b, ": 0x");
    buf.hex(&mut b, o);
    buf.byte(&mut b, '>');
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return ar(s);
}
extern "C" u64 quasar_NSObject_class_description(u64 c, u64 cmd) { return ar(cfstr(classes.name(c))); }

// ---- CF's hooks ----------------------------------------------------------------------------

extern "C" u8 quasar_fnd_is_objc(u64 o) { return classes.is_class(classes.isa(o)) ? 1 : 0; }
extern "C" u64 quasar_fnd_retain(u64 o) { return arc.quasar_objc_retain(o); }
extern "C" u64 quasar_fnd_release(u64 o) {
    arc.quasar_objc_release(o);
    return 0;
}
extern "C" u64 quasar_fnd_equal(u64 a, u64 b) { return send1(a, sel("isEqual:"), b) & 0xff; }
extern "C" u64 quasar_fnd_hash(u64 o) { return send0(o, sel("hash")); }
extern "C" u64 quasar_fnd_describe(u64 o) {
    u64 d = send0(o, sel("description"));
    if (d == 0) return cfstr("(null)");
    object.retain(d);
    return d;
}
extern "C" u64 quasar_fnd_retain_count(u64 o) { return send0(o, sel("retainCount")); }
extern "C" u64 quasar_fnd_freeing(u64 o) {
    memory.clear(o);
    return 0;
}

public void set_hooks() {
    base.set_objc(0, base.fn_addr(quasar_fnd_is_objc));
    base.set_objc(base.OBJC_RETAIN, base.fn_addr(quasar_fnd_retain));
    base.set_objc(base.OBJC_RELEASE, base.fn_addr(quasar_fnd_release));
    base.set_objc(base.OBJC_EQUAL, base.fn_addr(quasar_fnd_equal));
    base.set_objc(base.OBJC_HASH, base.fn_addr(quasar_fnd_hash));
    base.set_objc(base.OBJC_DESCRIBE, base.fn_addr(quasar_fnd_describe));
    base.set_objc(base.OBJC_RETAIN_COUNT, base.fn_addr(quasar_fnd_retain_count));
    base.set_objc(base.OBJC_FREEING, base.fn_addr(quasar_fnd_freeing));
}

// ---- NSException ---------------------------------------------------------------------------

// The NSInvalidArgumentException of an unknown selector (dispatch's hook;
// dispatch has printed the first line already).
public extern "C" u64 quasar_fnd_unrecognized(u64 receiver, u64 sel) {
    u64 c = classes.isa(receiver);
    bool meta = classes.is_meta(c);
    buf.Buf t = buf.make();
    buf.text(&mut t, meta ? "+[" : "-[");
    buf.text(&mut t, meta ? classes.name(receiver) : classes.name(c));
    buf.byte(&mut t, ' ');
    buf.text(&mut t, classes.cstr(sel));
    buf.text(&mut t, meta ? "]: unrecognized selector sent to class 0x" : "]: unrecognized selector sent to instance 0x");
    buf.hex(&mut t, receiver);
    raise_cf(INVALID_ARGUMENT, string.from_ascii(t.p, t.len));
    return 0;
}

// An exception: isa, name, reason, userInfo (each retained).
public constexpr u32 EXCEPTION_SIZE = 32;

// The exception names Foundation exports (NSString * const), made once.
public constexpr u32 INVALID_ARGUMENT = 0;
public constexpr u32 RANGE = 1;
public constexpr u32 GENERIC = 2;
public constexpr u32 INTERNAL_INCONSISTENCY = 3;
public constexpr u32 FILE_HANDLE_OPERATION = 4;
public constexpr u32 UNDEFINED_KEY = 5;
public constexpr u32 NAMES = 6;
static u64[6] NAME_CELLS = {};

public str<'static> name_text(u32 i) {
    switch (i) {
        case 0: return "NSInvalidArgumentException";
        case 1: return "NSRangeException";
        case 2: return "NSGenericException";
        case 3: return "NSInternalInconsistencyException";
        case 4: return "NSFileHandleOperationException";
        default: return "NSUndefinedKeyException";
    }
}
public u64 name_cell(u32 i) { unsafe { return u64(addr(&NAME_CELLS[usize(i)])); } }
public u64 name_of(u32 i) {
    unsafe {
        if (NAME_CELLS[usize(i)] == 0) NAME_CELLS[usize(i)] = cfstr(name_text(i));
        return NAME_CELLS[usize(i)];
    }
}

// A new exception (+1).
public u64 make_exception(u64 c, u64 name, u64 reason, u64 info) {
    u64 e = nsobject.create(c, 0);
    classes.wr(e + 8, name != 0 ? retain(name) : 0);
    classes.wr(e + 16, reason != 0 ? retain(reason) : 0);
    classes.wr(e + 24, info != 0 ? retain(info) : 0);
    return e;
}

// Raises exception name (one of the names above) with reason (UTF-8).
public void raise(u32 name, str reason) {
    u64 r = cfstr(reason);
    u64 e = make_exception(cls(NSEXCEPTION), name_of(name), r, 0);
    object.release(r);
    dispatch.quasar_objc_exception_throw(ar(e));
}
// The same with a reason already made (a CF string, consumed).
public void raise_cf(u32 name, u64 reason) {
    u64 e = make_exception(cls(NSEXCEPTION), name_of(name), reason, 0);
    object.release(reason);
    dispatch.quasar_objc_exception_throw(ar(e));
}

extern "C" u64 quasar_NSException_exceptionWithName(u64 c, u64 cmd, u64 name, u64 reason, u64 info) {
    return ar(make_exception(c, name, reason, info));
}
extern "C" u64 quasar_NSException_initWithName(u64 e, u64 cmd, u64 name, u64 reason, u64 info) {
    classes.wr(e + 8, name != 0 ? retain(name) : 0);
    classes.wr(e + 16, reason != 0 ? retain(reason) : 0);
    classes.wr(e + 24, info != 0 ? retain(info) : 0);
    return e;
}
extern "C" u64 quasar_NSException_name(u64 e, u64 cmd) { return classes.rd(e + 8); }
extern "C" u64 quasar_NSException_reason(u64 e, u64 cmd) { return classes.rd(e + 16); }
extern "C" u64 quasar_NSException_userInfo(u64 e, u64 cmd) { return classes.rd(e + 24); }
extern "C" void quasar_NSException_raise(u64 e, u64 cmd) { dispatch.quasar_objc_exception_throw(e); }
// +raise:format: (va_list form; objc.fvarargs is the entry point).
public extern "C" void quasar_NSException_raiseFormatv(u64 c, u64 cmd, u64 name, u64 fmt, u64 va) {
    u64 r = fmt != 0 ? format.quasar_CFStringCreateWithFormatAndArguments(0, 0, fmt, va) : 0;
    u64 e = make_exception(c, name, r, 0);
    if (r != 0) object.release(r);
    dispatch.quasar_objc_exception_throw(ar(e));
}
extern "C" u64 quasar_NSException_description(u64 e, u64 cmd) {
    u64 r = classes.rd(e + 16);
    return r != 0 ? r : classes.rd(e + 8);
}
extern "C" void quasar_NSException_dealloc(u64 e, u64 cmd) {
    for (u64 k = 8; k <= 24; k = k + 8) {
        u64 v = classes.rd(e + k);
        if (v != 0) release(v);
    }
    nsobject.dispose(e);
}

void put_text(buf.Buf& b, u64 s) {
    if (s == 0) {
        buf.text(b, "(null)");
    } else if (string.is_string(s)) {
        string.utf8(s, b);
    } else {
        u64 d = quasar_fnd_describe(s);
        string.utf8(d, b);
        object.release(d);
    }
}

// What an uncaught NSException prints (OD-7); 0 for other objects.
public extern "C" u64 quasar_fnd_uncaught(u64 e) {
    if (!kind_of(e, cls(NSEXCEPTION))) return 0;
    buf.Buf b = buf.make();
    buf.text(&mut b, "*** Terminating app due to uncaught exception '");
    put_text(&mut b, classes.rd(e + 8));
    buf.text(&mut b, "', reason: '");
    put_text(&mut b, classes.rd(e + 16));
    buf.text(&mut b, "'\n");
    unsafe { c_int n = write(2, ptr_from_addr::<u8>(usize(b.p)), b.len); }
    buf.release(&mut b);
    return 1;
}

// ---- NSAutoreleasePool -----------------------------------------------------------------------

// A pool: isa, the token of its boundary.
extern "C" u64 quasar_NSAutoreleasePool_init(u64 p, u64 cmd) {
    classes.wr(p + 8, memory.pool_push());
    return p;
}
extern "C" void quasar_NSAutoreleasePool_drain(u64 p, u64 cmd) {
    memory.pool_pop(classes.rd(p + 8));
    nsobject.dispose(p);
}
extern "C" void quasar_NSAutoreleasePool_addObject(u64 p, u64 cmd, u64 o) { memory.autorelease(o); }
extern "C" u64 quasar_NSAutoreleasePool_retain(u64 p, u64 cmd) {
    raise(INVALID_ARGUMENT, "*** -[NSAutoreleasePool retain]: Cannot retain an autorelease pool");
    return p;
}

// ---- installing -----------------------------------------------------------------------------

// NSObject's description, NSException, NSAutoreleasePool (caller holds
// classes.LOCK).
public void install() {
    u64 root = nsobject.class_object();
    im(root, "description", "@16@0:8", base.fn_addr(quasar_NSObject_description));
    im(root, "debugDescription", "@16@0:8", base.fn_addr(quasar_NSObject_description));
    cm(root, "description", "@16@0:8", base.fn_addr(quasar_NSObject_class_description));
    cm(root, "debugDescription", "@16@0:8", base.fn_addr(quasar_NSObject_class_description));

    u64 e = define("NSException", root, 0, EXCEPTION_SIZE);
    set_cls(NSEXCEPTION, e);
    cm(e, "exceptionWithName:reason:userInfo:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSException_exceptionWithName));
    im(e, "initWithName:reason:userInfo:", "@40@0:8@16@24@32", base.fn_addr(quasar_NSException_initWithName));
    im(e, "name", "@16@0:8", base.fn_addr(quasar_NSException_name));
    im(e, "reason", "@16@0:8", base.fn_addr(quasar_NSException_reason));
    im(e, "userInfo", "@16@0:8", base.fn_addr(quasar_NSException_userInfo));
    im(e, "raise", "v16@0:8", base.fn_addr(quasar_NSException_raise));
    im(e, "description", "@16@0:8", base.fn_addr(quasar_NSException_description));
    im(e, "dealloc", "v16@0:8", base.fn_addr(quasar_NSException_dealloc));

    u64 p = define("NSAutoreleasePool", root, 0, 16);
    set_cls(NSAUTORELEASEPOOL, p);
    im(p, "init", "@16@0:8", base.fn_addr(quasar_NSAutoreleasePool_init));
    im(p, "drain", "v16@0:8", base.fn_addr(quasar_NSAutoreleasePool_drain));
    im(p, "release", "v16@0:8", base.fn_addr(quasar_NSAutoreleasePool_drain));
    im(p, "retain", "@16@0:8", base.fn_addr(quasar_NSAutoreleasePool_retain));
    im(p, "addObject:", "v24@0:8@16", base.fn_addr(quasar_NSAutoreleasePool_addObject));
    cm(p, "addObject:", "v24@0:8@16", base.fn_addr(quasar_NSAutoreleasePool_addObject));
}
