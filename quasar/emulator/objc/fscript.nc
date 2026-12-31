// emulator.objc.fscript: NSAssertionHandler and NSAppleScript
// (docs/FOUNDATION.md, docs/REAL_APPLICATIONS.md R3), written from Apple's
// documentation of Foundation.
//
// NSAssertionHandler: +currentHandler returns the handler of the current
// thread: the object stored in the thread's dictionary under
// NSAssertionHandlerKey, or a new one stored there. Its two methods
// (which NSAssert and NSCAssert send) log "*** Assertion failure in
// -[Class selector], FILE:LINE" ("+[...]" when the object is a class;
// "FUNCTION(), FILE:LINE" for the function form) as NSLog does, then
// raise NSInternalInconsistencyException with the formatted description
// as its reason. Apple documents the content of the message, not its
// words; NSAssertionHandlerKey's string is Quasar's choice, the
// constant's name.
//
// NSAppleScript (REAL_APPLICATIONS.md RD-8): Quasar has no AppleScript.
// A script object keeps its source, is never compiled, and
// -compileAndReturnError: and -executeAndReturnError: fail through their
// documented error path: NO or nil, and an error dictionary with
// NSAppleScriptErrorNumber -1750 ("A scripting component error has
// occurred", from the AppleScript Language Guide's error list),
// NSAppleScriptErrorMessage and NSAppleScriptErrorBriefMessage. Each
// failure also logs a warning naming NSAppleScript, so a program that
// depends on a script's effect shows why it is missing. The error keys'
// strings are Quasar's choice, each constant's name.
@mode(controlled) module emulator.objc.fscript;
import emulator.core.log;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.format;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.foundation;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fthread;
import emulator.objc.nsobject;

// ---- constants ------------------------------------------------------------------------------

constexpr u32 K_HANDLER = 0;
constexpr u32 K_MESSAGE = 1;
constexpr u32 K_NUMBER = 2;
constexpr u32 K_BRIEF = 3;
constexpr u32 NKEYS = 4;
static u64[4] KEYS = {};

str<'static> key_text(u32 i) {
    switch (i) {
        case 0: return "NSAssertionHandlerKey";
        case 1: return "NSAppleScriptErrorMessage";
        case 2: return "NSAppleScriptErrorNumber";
        default: return "NSAppleScriptErrorBriefMessage";
    }
}
u64 key_cell(u32 i) {
    unsafe {
        if (KEYS[usize(i)] == 0) {
            u64 s = string.from_str(key_text(i));
            base.store32(s + 12, 0xffffffff);   // immortal
            KEYS[usize(i)] = s;
        }
        return u64(addr(&KEYS[usize(i)]));
    }
}
u64 key(u32 i) { return base.load64(key_cell(i)); }

static u64 HANDLER_CLASS = 0;
static u64 SCRIPT_CLASS = 0;

// ---- NSAssertionHandler ---------------------------------------------------------------------

extern "C" u64 quasar_NSAssertionHandler_currentHandler(u64 c, u64 cmd) {
    u64 d = fthread.quasar_NSThread_threadDictionary(fthread.current(), 0);
    u64 h = dictionary.quasar_CFDictionaryGetValue(d, key(K_HANDLER));
    if (h != 0) return h;
    u64 n = 0;
    unsafe { n = nsobject.create(HANDLER_CLASS, 0); }
    dictionary.add(d, key(K_HANDLER), n);
    fbase.release(n);
    return n;
}

void put_utf8(buf.Buf& b, u64 s) {
    if (s != 0 && string.is_string(s)) {
        string.utf8(s, b);
    } else {
        buf.text(b, "(null)");
    }
}

void put_cstr(buf.Buf& b, u64 p) {
    if (p == 0) return;
    for (u64 i = 0; base.load8(p + i) != 0; i++) buf.byte(b, base.load8(p + i));
}

// Logs line (bytes in b), then raises NSInternalInconsistencyException with
// the description formatted from fmt and va.
void fail(buf.Buf& b, u64 fmt, u64 va) {
    u64 line = string.from_bytes(b->p, b->len, string.ENC_UTF8);
    foundation.log_string(line);
    object.release(line);
    u64 reason = fmt != 0 ? format.quasar_CFStringCreateWithFormatAndArguments(0, 0, fmt, va) : 0;
    fbase.raise_cf(fbase.INTERNAL_INCONSISTENCY, reason);
}

// -handleFailureInMethod:object:file:lineNumber:description:, from its
// variadic entry: va starts at lineNumber (objc.fvarargs).
public extern "C" void quasar_NSAssertionHandler_methodv(u64 h, u64 cmd, u64 sel, u64 obj, u64 file, u64 va) {
    u64 line_no = fbase.va_next(va);
    u64 fmt = fbase.va_next(va);
    buf.Buf b = buf.make();
    buf.text(&mut b, "*** Assertion failure in ");
    bool meta = obj != 0 && classes.is_meta(classes.isa(obj));
    buf.text(&mut b, meta ? "+[" : "-[");
    if (obj != 0) buf.text(&mut b, classes.name(meta ? obj : classes.isa(obj)));
    buf.text(&mut b, " ");
    put_cstr(&mut b, sel);
    buf.text(&mut b, "], ");
    put_utf8(&mut b, file);
    buf.text(&mut b, ":");
    buf.signed(&mut b, i64(i32(u32(line_no & 0xffffffff))));
    fail(&mut b, fmt, va);
}

// -handleFailureInFunction:file:lineNumber:description:, from its
// variadic entry: va starts at lineNumber.
public extern "C" void quasar_NSAssertionHandler_functionv(u64 h, u64 cmd, u64 func, u64 file, u64 va) {
    u64 line_no = fbase.va_next(va);
    u64 fmt = fbase.va_next(va);
    buf.Buf b = buf.make();
    buf.text(&mut b, "*** Assertion failure in ");
    put_utf8(&mut b, func);
    buf.text(&mut b, "(), ");
    put_utf8(&mut b, file);
    buf.text(&mut b, ":");
    buf.signed(&mut b, i64(i32(u32(line_no & 0xffffffff))));
    fail(&mut b, fmt, va);
}

// ---- NSAppleScript --------------------------------------------------------------------------

constexpr u32 SCRIPT_SIZE = 16;   // isa, source

extern "C" u64 quasar_NSAppleScript_initWithSource(u64 o, u64 cmd, u64 src) {
    if (src == 0 || !string.is_string(src)) {
        nsobject.dispose(o);
        return 0;
    }
    classes.wr(o + 8, string.quasar_CFStringCreateCopy(0, src));
    return o;
}
extern "C" u64 quasar_NSAppleScript_source(u64 o, u64 cmd) { return classes.rd(o + 8); }
extern "C" u8 quasar_NSAppleScript_isCompiled(u64 o, u64 cmd) { return 0; }

// Stores the error dictionary at out (an NSDictionary **, may be 0) and
// logs the warning.
void unavailable(u64 out, str what) {
    log.warn("NSAppleScript: {}: AppleScript is not available in Quasar; the script was not run (docs/REAL_APPLICATIONS.md RD-8)", what);
    if (out == 0) return;
    u64 d = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    u64 n = number.make_int(-1750);
    dictionary.add(d, key(K_NUMBER), n);
    object.release(n);
    u64 m = string.from_str("A scripting component error has occurred: AppleScript is not available in Quasar.");
    dictionary.add(d, key(K_MESSAGE), m);
    object.release(m);
    u64 brief = string.from_str("AppleScript is not available.");
    dictionary.add(d, key(K_BRIEF), brief);
    object.release(brief);
    classes.wr(out, fbase.ar(d));
}
extern "C" u8 quasar_NSAppleScript_compile(u64 o, u64 cmd, u64 err) {
    unavailable(err, "compileAndReturnError:");
    return 0;
}
extern "C" u64 quasar_NSAppleScript_execute(u64 o, u64 cmd, u64 err) {
    unavailable(err, "executeAndReturnError:");
    return 0;
}
extern "C" void quasar_NSAppleScript_dealloc(u64 o, u64 cmd) {
    if (classes.rd(o + 8) != 0) object.release(classes.rd(o + 8));
    nsobject.dispose(o);
}

// ---- installation and exports --------------------------------------------------------------

public void install(u64 method_entry, u64 function_entry) {
    u64 root = nsobject.class_object();
    u64 h = fbase.define("NSAssertionHandler", root, 0, 8);
    fbase.cm(h, "currentHandler", "@16@0:8", base.fn_addr(quasar_NSAssertionHandler_currentHandler));
    fbase.im(h, "handleFailureInMethod:object:file:lineNumber:description:", "v56@0:8:16@24@32q40@48", method_entry);
    fbase.im(h, "handleFailureInFunction:file:lineNumber:description:", "v48@0:8@16@24q32@40", function_entry);
    u64 s = fbase.define("NSAppleScript", root, 0, SCRIPT_SIZE);
    fbase.im(s, "initWithSource:", "@24@0:8@16", base.fn_addr(quasar_NSAppleScript_initWithSource));
    fbase.im(s, "source", "@16@0:8", base.fn_addr(quasar_NSAppleScript_source));
    fbase.im(s, "isCompiled", "c16@0:8", base.fn_addr(quasar_NSAppleScript_isCompiled));
    fbase.im(s, "compileAndReturnError:", "c24@0:8^@16", base.fn_addr(quasar_NSAppleScript_compile));
    fbase.im(s, "executeAndReturnError:", "@24@0:8^@16", base.fn_addr(quasar_NSAppleScript_execute));
    fbase.im(s, "dealloc", "v16@0:8", base.fn_addr(quasar_NSAppleScript_dealloc));
    unsafe {
        HANDLER_CLASS = h;
        SCRIPT_CLASS = s;
    }
}

public constexpr u32 COUNT = 8;
public str<'static> symbol_name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSAssertionHandler";
        case 1: return "_OBJC_METACLASS_$_NSAssertionHandler";
        case 2: return "_OBJC_CLASS_$_NSAppleScript";
        case 3: return "_OBJC_METACLASS_$_NSAppleScript";
        case 4: return "_NSAssertionHandlerKey";
        case 5: return "_NSAppleScriptErrorMessage";
        case 6: return "_NSAppleScriptErrorNumber";
        default: return "_NSAppleScriptErrorBriefMessage";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i == 0) return HANDLER_CLASS;
        if (i == 1) return HANDLER_CLASS == 0 ? 0 : classes.isa(HANDLER_CLASS);
        if (i == 2) return SCRIPT_CLASS;
        if (i == 3) return SCRIPT_CLASS == 0 ? 0 : classes.isa(SCRIPT_CLASS);
    }
    return key_cell(i - 4);
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(symbol_name(i), n)) return some(address(i));
    }
    return none;
}
public bool is_data(str n) { return lookup(n).is_some(); }
