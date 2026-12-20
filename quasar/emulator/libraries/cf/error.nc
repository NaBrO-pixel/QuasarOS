// emulator.libraries.cf.error: CFError (docs/FRAMEWORKS.md §3,
// docs/FOUNDATION.md F1), written from Apple's documentation of CFError
// and NSError, with which it is toll-free bridged.
//
// An error is a domain (a string), a code and a user-info dictionary
// (copied; empty when none is given). The description follows CFError's
// documented order: the localized description if the user info has one;
// otherwise a generic sentence completed by the localized failure reason,
// or the description key, or the domain and code. The generic sentence is
// "The operation couldn’t be completed." (with U+2019): its exact text on
// macOS is to be recorded under OW-1 (FOUNDATION.md §5).
//
// The domain and key constants are the strings NSError's constants hold
// (toll-free bridging makes them equal): kCFErrorDomainPOSIX is
// "NSPOSIXErrorDomain", kCFErrorLocalizedDescriptionKey is
// "NSLocalizedDescription", and so on.
@mode(controlled) module emulator.libraries.cf.error;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

public constexpr u64 TYPE = 25;
constexpr usize SIZE = 40;

// The string constants, by index (CONSTANTS cells, made at init).
public constexpr u32 DOMAIN_POSIX = 0;
public constexpr u32 DOMAIN_OSSTATUS = 1;
public constexpr u32 DOMAIN_MACH = 2;
public constexpr u32 DOMAIN_COCOA = 3;
public constexpr u32 LOCALIZED_DESCRIPTION = 4;
public constexpr u32 LOCALIZED_FAILURE_REASON = 5;
public constexpr u32 LOCALIZED_RECOVERY_SUGGESTION = 6;
public constexpr u32 DESCRIPTION = 7;
public constexpr u32 UNDERLYING_ERROR = 8;
public constexpr u32 URL = 9;
public constexpr u32 FILE_PATH = 10;
public constexpr u32 DEBUG_DESCRIPTION = 11;
public constexpr u32 LOCALIZED_FAILURE = 12;
constexpr u32 NCONSTANTS = 13;

static u64[13] CONSTANTS = {};

public str<'static> constant_text(u32 i) {
    switch (i) {
        case 0: return "NSPOSIXErrorDomain";
        case 1: return "NSOSStatusErrorDomain";
        case 2: return "NSMachErrorDomain";
        case 3: return "NSCocoaErrorDomain";
        case 4: return "NSLocalizedDescription";
        case 5: return "NSLocalizedFailureReason";
        case 6: return "NSLocalizedRecoverySuggestion";
        case 7: return "NSDescription";
        case 8: return "NSUnderlyingError";
        case 9: return "NSURL";
        case 10: return "NSFilePath";
        case 11: return "NSDebugDescription";
        default: return "NSLocalizedFailure";
    }
}
// The address of constant i's cell (a data symbol holding the string).
public u64 cell(u32 i) { unsafe { return u64(addr(&CONSTANTS[usize(i)])); } }
public u64 constant(u32 i) { unsafe { return CONSTANTS[usize(i)]; } }

// The bits of v as a u64 (two's complement).
public u64 word(i64 v) { return v >= 0 ? u64(v) : ~u64(-(v + 1)); }

public u64 domain(u64 e) { return base.load64(e + 16); }
public i64 code(u64 e) { return base.int64(base.load64(e + 24)); }
public u64 user_info(u64 e) { return base.load64(e + 32); }

void check(u64 e, str what) {
    if (base.type_of(e) != TYPE) base.fatal_in(what, "the argument is not a CFError");
}

// A new error (+1); info may be 0. The caller has checked domain.
public u64 make(u64 dom, i64 c, u64 info) {
    u64 e = base.create(TYPE, SIZE, 0);
    if (e == 0) base.fatal("CFError: out of memory");
    base.store64(e + 16, string.quasar_CFStringCreateCopy(0, dom));
    base.store64(e + 24, word(c));
    u64 d = 0;
    if (info == 0) {
        d = dictionary.quasar_CFDictionaryCreate(0, 0, 0, 0, object.key_callbacks(), object.value_callbacks());
    } else {
        d = dictionary.quasar_CFDictionaryCreateCopy(0, info);
    }
    base.store64(e + 32, d);
    return e;
}

// User-info value for constant key k, or 0 (not retained).
public u64 info_value(u64 e, u32 k) { return dictionary.quasar_CFDictionaryGetValue(user_info(e), constant(k)); }

bool is_string(u64 o) { return o != 0 && base.type_of(o) == base.TYPE_STRING; }

// The description (+1), by CFError's documented order.
public u64 description(u64 e) {
    u64 d = info_value(e, LOCALIZED_DESCRIPTION);
    if (is_string(d)) return string.quasar_CFStringCreateCopy(0, d);
    u64 m = string.empty_mutable();
    string.append_str(m, "The operation couldn’t be completed.");
    u64 r = info_value(e, LOCALIZED_FAILURE_REASON);
    if (!is_string(r)) r = info_value(e, DESCRIPTION);
    if (is_string(r)) {
        string.append_str(m, " ");
        string.append(m, r);
        return m;
    }
    string.append_str(m, " (");
    string.append(m, domain(e));
    buf.Buf b = buf.make();
    buf.text(&mut b, " error ");
    buf.signed(&mut b, code(e));
    buf.text(&mut b, ".)");
    u64 tail = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    string.append(m, tail);
    object.release(tail);
    return m;
}

// ---- functions ---------------------------------------------------------------------------------

public extern "C" u64 quasar_CFErrorGetTypeID() { return TYPE; }
public extern "C" u64 quasar_CFErrorCreate(u64 alloc, u64 dom, i64 c, u64 info) {
    if (base.type_of(dom) != base.TYPE_STRING) base.fatal_in("CFErrorCreate", "the domain is not a CFString");
    if (info != 0 && base.type_of(info) != base.TYPE_DICTIONARY) base.fatal_in("CFErrorCreate", "the user info is not a CFDictionary");
    return make(dom, c, info);
}
public extern "C" u64 quasar_CFErrorCreateWithUserInfoKeysAndValues(u64 alloc, u64 dom, i64 c, u64 ks, u64 vs, i64 n) {
    if (base.type_of(dom) != base.TYPE_STRING) base.fatal_in("CFErrorCreateWithUserInfoKeysAndValues", "the domain is not a CFString");
    if (n < 0 || (n > 0 && (ks == 0 || vs == 0))) base.fatal_in("CFErrorCreateWithUserInfoKeysAndValues", "the keys and values are missing");
    u64 d = dictionary.quasar_CFDictionaryCreate(0, ks, vs, n, object.key_callbacks(), object.value_callbacks());
    u64 e = make(dom, c, d);
    object.release(d);
    return e;
}
public extern "C" u64 quasar_CFErrorGetDomain(u64 e) {
    check(e, "CFErrorGetDomain");
    return domain(e);
}
public extern "C" i64 quasar_CFErrorGetCode(u64 e) {
    check(e, "CFErrorGetCode");
    return code(e);
}
public extern "C" u64 quasar_CFErrorCopyUserInfo(u64 e) {
    check(e, "CFErrorCopyUserInfo");
    base.retain(user_info(e));
    return user_info(e);
}
public extern "C" u64 quasar_CFErrorCopyDescription(u64 e) {
    check(e, "CFErrorCopyDescription");
    return description(e);
}
u64 copy_info(u64 e, u32 k) {
    u64 v = info_value(e, k);
    if (!is_string(v)) return 0;
    base.retain(v);
    return v;
}
public extern "C" u64 quasar_CFErrorCopyFailureReason(u64 e) {
    check(e, "CFErrorCopyFailureReason");
    return copy_info(e, LOCALIZED_FAILURE_REASON);
}
public extern "C" u64 quasar_CFErrorCopyRecoverySuggestion(u64 e) {
    check(e, "CFErrorCopyRecoverySuggestion");
    return copy_info(e, LOCALIZED_RECOVERY_SUGGESTION);
}

// ---- registered operations -----------------------------------------------------------------

public extern "C" void quasar_cf_error_finalize(u64 e) {
    object.release(domain(e));
    object.release(user_info(e));
}
public extern "C" bool quasar_cf_error_equal_op(u64 a, u64 b) {
    return code(a) == code(b) && object.equal(domain(a), domain(b)) && object.equal(user_info(a), user_info(b));
}
@overflow(wrap) public extern "C" u64 quasar_cf_error_hash_op(u64 e) { return base.load64(e + 24) * 31 + object.hash(domain(e)); }
// "Error Domain=D Code=C \"description\"", then " UserInfo={...}" when
// the user info is not empty (Quasar's text; macOS's form is similar but
// not documented).
public extern "C" u64 quasar_cf_error_describe_op(u64 e) {
    u64 m = string.empty_mutable();
    string.append_str(m, "Error Domain=");
    string.append(m, domain(e));
    buf.Buf b = buf.make();
    buf.text(&mut b, " Code=");
    buf.signed(&mut b, code(e));
    buf.text(&mut b, " \"");
    u64 t = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    string.append(m, t);
    object.release(t);
    u64 d = description(e);
    string.append(m, d);
    object.release(d);
    string.append_str(m, "\"");
    if (dictionary.count(user_info(e)) > 0) {
        string.append_str(m, " UserInfo=");
        u64 u = object.describe(user_info(e));
        string.append(m, u);
        object.release(u);
    }
    return m;
}

public void init() {
    base.register(TYPE, "CFError", base.fn_addr(quasar_cf_error_finalize), base.fn_addr(quasar_cf_error_equal_op),
                  base.fn_addr(quasar_cf_error_hash_op), base.fn_addr(quasar_cf_error_describe_op));
    unsafe {
        for (u32 i = 0; i < NCONSTANTS; i++) {
            if (CONSTANTS[usize(i)] != 0) continue;
            u64 s = string.from_str(constant_text(i));
            base.store32(s + 12, 0xffffffff);   // immortal
            CONSTANTS[usize(i)] = s;
        }
    }
}

// ---- exports ---------------------------------------------------------------------------------

constexpr u32 NFUNCTIONS = 9;
// The functions and the 11 kCFError constants (the last two constants,
// NSDebugDescription and NSLocalizedFailure, are Foundation's only).
public constexpr u32 COUNT = 20;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFErrorGetTypeID";
        case 1: return "_CFErrorCreate";
        case 2: return "_CFErrorCreateWithUserInfoKeysAndValues";
        case 3: return "_CFErrorGetDomain";
        case 4: return "_CFErrorGetCode";
        case 5: return "_CFErrorCopyUserInfo";
        case 6: return "_CFErrorCopyDescription";
        case 7: return "_CFErrorCopyFailureReason";
        case 8: return "_CFErrorCopyRecoverySuggestion";
        case 9: return "_kCFErrorDomainPOSIX";
        case 10: return "_kCFErrorDomainOSStatus";
        case 11: return "_kCFErrorDomainMach";
        case 12: return "_kCFErrorDomainCocoa";
        case 13: return "_kCFErrorLocalizedDescriptionKey";
        case 14: return "_kCFErrorLocalizedFailureReasonKey";
        case 15: return "_kCFErrorLocalizedRecoverySuggestionKey";
        case 16: return "_kCFErrorDescriptionKey";
        case 17: return "_kCFErrorUnderlyingErrorKey";
        case 18: return "_kCFErrorURLKey";
        case 19: return "_kCFErrorFilePathKey";
        default: return "";
    }
}

public u64 address(u32 i) {
    if (i >= NFUNCTIONS && i < COUNT) return cell(i - NFUNCTIONS);
    switch (i) {
        case 0: return base.fn_addr(quasar_CFErrorGetTypeID);
        case 1: return base.fn_addr(quasar_CFErrorCreate);
        case 2: return base.fn_addr(quasar_CFErrorCreateWithUserInfoKeysAndValues);
        case 3: return base.fn_addr(quasar_CFErrorGetDomain);
        case 4: return base.fn_addr(quasar_CFErrorGetCode);
        case 5: return base.fn_addr(quasar_CFErrorCopyUserInfo);
        case 6: return base.fn_addr(quasar_CFErrorCopyDescription);
        case 7: return base.fn_addr(quasar_CFErrorCopyFailureReason);
        case 8: return base.fn_addr(quasar_CFErrorCopyRecoverySuggestion);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
