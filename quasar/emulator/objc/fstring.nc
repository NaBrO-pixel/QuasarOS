// emulator.objc.fstring: NSString and NSMutableString over CFString
// (docs/OBJC_RUNTIME.md §7, milestone O5).
//
// Every string is a CFString: __NSCFString is CFString's class slot, a
// subclass of NSMutableString (as on macOS, so an immutable CF string is
// also "kind of" NSMutableString; mutating it raises). +alloc gives a
// placeholder instance of NSString or NSMutableString; its initializer
// returns a new CF string (mutable for NSMutableString) and frees the
// placeholder. Methods follow Apple's documentation of NSString; the
// formats are CFString's (docs/FRAMEWORKS.md §4).
@mode(controlled) module emulator.objc.fstring;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data;
import emulator.libraries.cf.format;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

public constexpr u64 NOT_FOUND = 0x7fffffffffffffff;

// ---- helpers ---------------------------------------------------------------------------

bool mutable_class(u64 o) { return fbase.kind_of(o, fbase.cls(fbase.NSMUTABLESTRING)) && fbase.placeholder(o); }

// The result of an initializer of o: s (+1), made mutable when o is a
// placeholder of NSMutableString; o is freed when it was a placeholder.
public u64 init_result(u64 o, u64 s) {
    if (s == 0) {
        fbase.drop(o);
        return 0;
    }
    if (mutable_class(o)) {
        u64 m = string.empty_mutable();
        string.append(m, s);
        object.release(s);
        fbase.drop(o);
        return m;
    }
    fbase.drop(o);
    return s;
}

// A new string (+1) of class c's kind: mutable for NSMutableString.
public u64 of_class(u64 c, u64 s) {
    if (s == 0) return 0;
    if (c == fbase.cls(fbase.NSMUTABLESTRING) || classes.superclass(c) == fbase.cls(fbase.NSMUTABLESTRING)) {
        u64 m = string.empty_mutable();
        string.append(m, s);
        object.release(s);
        return m;
    }
    return s;
}

public void need_string(u64 s, str what) {
    if (s == 0) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** ");
        buf.text(&mut b, what);
        buf.text(&mut b, ": nil argument");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

public void need_mutable(u64 s, str what) {
    if (!string.is_mutable(s)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "Attempt to mutate immutable object with ");
        buf.text(&mut b, what);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

public void need_range(u64 s, i64 loc, i64 len, str what) {
    if (loc < 0 || len < 0 || loc + len > string.length(s)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "-[__NSCFString ");
        buf.text(&mut b, what);
        buf.text(&mut b, "]: Range or index out of bounds");
        fbase.raise_cf(fbase.RANGE, string.from_ascii(b.p, b.len));
    }
}

// An immutable copy (+1) of string s.
public u64 copy_of(u64 s) { return sub(s, 0, string.length(s)); }

public u64 sub(u64 s, i64 loc, i64 len) {
    u64 tmp = base.mem_alloc(usize(len) * 2 + 2);
    for (i64 i = 0; i < len; i++) base.store16(tmp + u64(i) * 2, string.at(s, loc + i));
    u64 o = string.from_units(tmp, len);
    base.mem_free(tmp);
    return o;
}

// ---- class methods ---------------------------------------------------------------------

extern "C" u64 quasar_NSString_string(u64 c, u64 cmd) { return fbase.ar(of_class(c, string.from_str(""))); }
extern "C" u64 quasar_NSString_stringWithUTF8String(u64 c, u64 cmd, u64 p) {
    need_string(p, "+[NSString stringWithUTF8String:]");
    return fbase.ar(of_class(c, string.quasar_CFStringCreateWithCString(0, ptr_from_addr_c(p), string.ENC_UTF8)));
}
extern "C" u64 quasar_NSString_stringWithCString(u64 c, u64 cmd, u64 p, u64 enc) {
    need_string(p, "+[NSString stringWithCString:encoding:]");
    return fbase.ar(of_class(c, string.quasar_CFStringCreateWithCString(0, ptr_from_addr_c(p), cf_encoding(enc))));
}
extern "C" u64 quasar_NSString_stringWithString(u64 c, u64 cmd, u64 s) {
    need_string(s, "+[NSString stringWithString:]");
    return fbase.ar(of_class(c, copy_of(s)));
}
extern "C" u64 quasar_NSString_stringWithCharacters(u64 c, u64 cmd, u64 p, u64 n) {
    return fbase.ar(of_class(c, string.from_units(p, base.int64(n))));
}
extern "C" u64 quasar_NSMutableString_stringWithCapacity(u64 c, u64 cmd, u64 n) { return fbase.ar(string.empty_mutable()); }

const c_char* ptr_from_addr_c(u64 p) { unsafe { return ptr_from_addr::<c_char>(usize(p)); } }

// NSStringEncoding -> CFStringEncoding (the ones CFString supports).
public u32 cf_encoding(u64 e) {
    if (e == 4) return string.ENC_UTF8;
    if (e == 1) return string.ENC_ASCII;
    if (e == 5) return string.ENC_LATIN1;
    if (e == 10) return string.ENC_UNICODE;
    if (e == 30) return string.ENC_MACROMAN;
    if (e == 0x90000100) return string.ENC_UTF16BE;
    if (e == 0x94000100) return string.ENC_UTF16LE;
    return 0xffffffff;
}

// ---- initializers ---------------------------------------------------------------------

extern "C" u64 quasar_NSString_init(u64 o, u64 cmd) { return init_result(o, string.from_str("")); }
extern "C" u64 quasar_NSString_initWithUTF8String(u64 o, u64 cmd, u64 p) {
    need_string(p, "-[NSString initWithUTF8String:]");
    return init_result(o, string.quasar_CFStringCreateWithCString(0, ptr_from_addr_c(p), string.ENC_UTF8));
}
extern "C" u64 quasar_NSString_initWithCString(u64 o, u64 cmd, u64 p, u64 enc) {
    need_string(p, "-[NSString initWithCString:encoding:]");
    return init_result(o, string.quasar_CFStringCreateWithCString(0, ptr_from_addr_c(p), cf_encoding(enc)));
}
extern "C" u64 quasar_NSString_initWithString(u64 o, u64 cmd, u64 s) {
    need_string(s, "-[NSString initWithString:]");
    return init_result(o, copy_of(s));
}
extern "C" u64 quasar_NSString_initWithCharacters(u64 o, u64 cmd, u64 p, u64 n) {
    return init_result(o, string.from_units(p, base.int64(n)));
}
extern "C" u64 quasar_NSString_initWithBytes(u64 o, u64 cmd, u64 p, u64 n, u64 enc) {
    return init_result(o, string.quasar_CFStringCreateWithBytes(0, p, base.int64(n), cf_encoding(enc), 0));
}

// The va_list forms behind the variadic methods (objc.fvarargs).
public extern "C" u64 quasar_NSString_stringWithFormatv(u64 c, u64 cmd, u64 fmt, u64 va) {
    need_string(fmt, "+[NSString stringWithFormat:]");
    return fbase.ar(of_class(c, format.quasar_CFStringCreateWithFormatAndArguments(0, 0, fmt, va)));
}
public extern "C" u64 quasar_NSString_initWithFormatv(u64 o, u64 cmd, u64 fmt, u64 va) {
    need_string(fmt, "-[NSString initWithFormat:]");
    return init_result(o, format.quasar_CFStringCreateWithFormatAndArguments(0, 0, fmt, va));
}
public extern "C" u64 quasar_NSString_stringByAppendingFormatv(u64 s, u64 cmd, u64 fmt, u64 va) {
    need_string(fmt, "-[NSString stringByAppendingFormat:]");
    u64 m = string.empty_mutable();
    string.append(m, s);
    format.quasar_CFStringAppendFormatAndArguments(m, 0, fmt, va);
    u64 r = copy_of(m);
    object.release(m);
    return fbase.ar(r);
}
public extern "C" void quasar_NSMutableString_appendFormatv(u64 s, u64 cmd, u64 fmt, u64 va) {
    need_mutable(s, "appendFormat:");
    need_string(fmt, "-[NSMutableString appendFormat:]");
    format.quasar_CFStringAppendFormatAndArguments(s, 0, fmt, va);
}

// ---- queries ------------------------------------------------------------------------

extern "C" u64 quasar_NSString_length(u64 s, u64 cmd) { return u64(string.length(s)); }
extern "C" u16 quasar_NSString_characterAtIndex(u64 s, u64 cmd, u64 i) {
    if (base.int64(i) < 0 || base.int64(i) >= string.length(s)) {
        fbase.raise(fbase.RANGE, "-[__NSCFString characterAtIndex:]: Range or index out of bounds");
    }
    return string.at(s, base.int64(i));
}
extern "C" void quasar_NSString_getCharacters(u64 s, u64 cmd, u64 out, string.Range r) {
    need_range(s, r.loc, r.len, "getCharacters:range:");
    for (i64 i = 0; i < r.len; i++) base.store16(out + u64(i) * 2, string.at(s, r.loc + i));
}

// The text in encoding e, NUL-terminated, in an autoreleased CFData: valid
// while the current pool lives, as on macOS. 0 when it cannot be encoded.
public u64 c_text(u64 s, u32 e) {
    i64 max = string.quasar_CFStringGetMaximumSizeForEncoding(string.length(s), e) + 1;
    u64 tmp = base.mem_alloc(usize(max));
    if (!string.quasar_CFStringGetCString(s, tmp, max, e)) {
        base.mem_free(tmp);
        return 0;
    }
    usize n = 0;
    while (base.load8(tmp + u64(n)) != 0) n++;
    u64 d = data.quasar_CFDataCreate(0, tmp, i64(n + 1));
    base.mem_free(tmp);
    fbase.ar(d);
    return data.bytes(d);
}
extern "C" u64 quasar_NSString_UTF8String(u64 s, u64 cmd) { return c_text(s, string.ENC_UTF8); }
extern "C" u64 quasar_NSString_cStringUsingEncoding(u64 s, u64 cmd, u64 enc) { return c_text(s, cf_encoding(enc)); }
extern "C" u8 quasar_NSString_getCString(u64 s, u64 cmd, u64 out, u64 max, u64 enc) {
    return string.quasar_CFStringGetCString(s, out, base.int64(max), cf_encoding(enc)) ? 1 : 0;
}
extern "C" u64 quasar_NSString_lengthOfBytes(u64 s, u64 cmd, u64 enc) {
    u64 p = c_text(s, cf_encoding(enc));
    if (p == 0) return 0;
    u64 n = 0;
    while (base.load8(p + n) != 0) n++;
    return n;
}

extern "C" u8 quasar_NSString_isEqualToString(u64 s, u64 cmd, u64 o) {
    return o != 0 && string.is_string(o) && string.equal(s, o) ? 1 : 0;
}
extern "C" i64 quasar_NSString_compare(u64 s, u64 cmd, u64 o) {
    need_string(o, "-[__NSCFString compare:]");
    return string.quasar_CFStringCompare(s, o, 0);
}
extern "C" i64 quasar_NSString_compareOptions(u64 s, u64 cmd, u64 o, u64 opts) {
    need_string(o, "-[__NSCFString compare:options:]");
    return string.quasar_CFStringCompare(s, o, opts);
}
extern "C" i64 quasar_NSString_caseInsensitiveCompare(u64 s, u64 cmd, u64 o) {
    need_string(o, "-[__NSCFString caseInsensitiveCompare:]");
    return string.quasar_CFStringCompare(s, o, string.COMPARE_CASE_INSENSITIVE);
}
extern "C" u8 quasar_NSString_hasPrefix(u64 s, u64 cmd, u64 p) { return p != 0 && string.quasar_CFStringHasPrefix(s, p) ? 1 : 0; }
extern "C" u8 quasar_NSString_hasSuffix(u64 s, u64 cmd, u64 p) { return p != 0 && string.quasar_CFStringHasSuffix(s, p) ? 1 : 0; }

public string.Range found(string.Range r) {
    if (r.loc < 0) return string.Range{.loc = bitcast::<i64>(NOT_FOUND), .len = 0};
    return r;
}
extern "C" string.Range quasar_NSString_rangeOfString(u64 s, u64 cmd, u64 f) {
    need_string(f, "-[__NSCFString rangeOfString:]");
    if (string.length(f) == 0) return string.Range{.loc = bitcast::<i64>(NOT_FOUND), .len = 0};
    return found(string.find(s, f, 0, string.length(s), 0));
}
extern "C" string.Range quasar_NSString_rangeOfStringOptions(u64 s, u64 cmd, u64 f, u64 opts) {
    need_string(f, "-[__NSCFString rangeOfString:options:]");
    if (string.length(f) == 0) return string.Range{.loc = bitcast::<i64>(NOT_FOUND), .len = 0};
    return found(string.find(s, f, 0, string.length(s), opts));
}
extern "C" u8 quasar_NSString_containsString(u64 s, u64 cmd, u64 f) {
    need_string(f, "-[__NSCFString containsString:]");
    if (string.length(f) == 0) return 0;
    return string.find(s, f, 0, string.length(s), 0).loc >= 0 ? 1 : 0;
}

extern "C" i32 quasar_NSString_intValue(u64 s, u64 cmd) { return string.quasar_CFStringGetIntValue(s); }
extern "C" i64 quasar_NSString_integerValue(u64 s, u64 cmd) { return i64(string.quasar_CFStringGetDoubleValue(s)); }
extern "C" f64 quasar_NSString_doubleValue(u64 s, u64 cmd) { return string.quasar_CFStringGetDoubleValue(s); }
extern "C" f32 quasar_NSString_floatValue(u64 s, u64 cmd) { return f32(string.quasar_CFStringGetDoubleValue(s)); }
// YES for a leading Y, y, T, t or a digit 1-9 (after spaces and zeros), as
// documented.
extern "C" u8 quasar_NSString_boolValue(u64 s, u64 cmd) {
    i64 n = string.length(s);
    for (i64 i = 0; i < n; i++) {
        u16 c = string.at(s, i);
        if (c == u16(' ') || c == u16('0') || c == u16('+') || c == u16('-')) continue;
        return c == u16('Y') || c == u16('y') || c == u16('T') || c == u16('t') || (c >= u16('1') && c <= u16('9')) ? 1 : 0;
    }
    return 0;
}

// ---- new strings ----------------------------------------------------------------------

extern "C" u64 quasar_NSString_substringFromIndex(u64 s, u64 cmd, u64 i) {
    i64 n = string.length(s);
    need_range(s, base.int64(i), 0, "substringFromIndex:");
    return fbase.ar(sub(s, base.int64(i), n - base.int64(i)));
}
extern "C" u64 quasar_NSString_substringToIndex(u64 s, u64 cmd, u64 i) {
    need_range(s, 0, base.int64(i), "substringToIndex:");
    return fbase.ar(sub(s, 0, base.int64(i)));
}
extern "C" u64 quasar_NSString_substringWithRange(u64 s, u64 cmd, string.Range r) {
    need_range(s, r.loc, r.len, "substringWithRange:");
    return fbase.ar(sub(s, r.loc, r.len));
}
extern "C" u64 quasar_NSString_stringByAppendingString(u64 s, u64 cmd, u64 o) {
    need_string(o, "-[__NSCFString stringByAppendingString:]");
    u64 m = string.empty_mutable();
    string.append(m, s);
    string.append(m, o);
    u64 r = copy_of(m);
    object.release(m);
    return fbase.ar(r);
}
u64 cased(u64 s, bool upper) {
    u64 m = string.empty_mutable();
    string.append(m, s);
    if (upper) string.quasar_CFStringUppercase(m, 0); else string.quasar_CFStringLowercase(m, 0);
    u64 r = copy_of(m);
    object.release(m);
    return fbase.ar(r);
}
extern "C" u64 quasar_NSString_uppercaseString(u64 s, u64 cmd) { return cased(s, true); }
extern "C" u64 quasar_NSString_lowercaseString(u64 s, u64 cmd) { return cased(s, false); }
extern "C" u64 quasar_NSString_componentsSeparatedByString(u64 s, u64 cmd, u64 sep) {
    need_string(sep, "-[__NSCFString componentsSeparatedByString:]");
    return fbase.ar(string_array_split(s, sep));
}
u64 string_array_split(u64 s, u64 sep) { return array_split(s, sep); }

// Every occurrence of t replaced by r.
extern "C" u64 quasar_NSString_stringByReplacingOccurrences(u64 s, u64 cmd, u64 t, u64 r) {
    need_string(t, "-[__NSCFString stringByReplacingOccurrencesOfString:withString:]");
    need_string(r, "-[__NSCFString stringByReplacingOccurrencesOfString:withString:]");
    u64 m = string.empty_mutable();
    string.append(m, s);
    i64 tl = string.length(t);
    i64 rl = string.length(r);
    if (tl > 0) {
        i64 from = 0;
        while (from <= string.length(m) - tl) {
            string.Range f = string.find(m, t, from, string.length(m) - from, 0);
            if (f.loc < 0) break;
            string.replace(m, f.loc, f.len, r, 0, rl);
            from = f.loc + rl;
        }
    }
    u64 res = copy_of(m);
    object.release(m);
    return fbase.ar(res);
}

extern "C" u64 quasar_NSString_description(u64 s, u64 cmd) { return s; }
extern "C" u64 quasar_NSString_copy(u64 s, u64 cmd) { return string.quasar_CFStringCreateCopy(0, s); }
extern "C" u64 quasar_NSString_copyWithZone(u64 s, u64 cmd, u64 z) { return string.quasar_CFStringCreateCopy(0, s); }
extern "C" u64 quasar_NSString_mutableCopy(u64 s, u64 cmd) { return string.quasar_CFStringCreateMutableCopy(0, 0, s); }
extern "C" u64 quasar_NSString_mutableCopyWithZone(u64 s, u64 cmd, u64 z) { return string.quasar_CFStringCreateMutableCopy(0, 0, s); }

// ---- NSMutableString ---------------------------------------------------------------------

extern "C" void quasar_NSMutableString_appendString(u64 s, u64 cmd, u64 o) {
    need_mutable(s, "appendString:");
    need_string(o, "-[__NSCFString appendString:]");
    string.append(s, o);
}
extern "C" void quasar_NSMutableString_setString(u64 s, u64 cmd, u64 o) {
    need_mutable(s, "setString:");
    need_string(o, "-[__NSCFString setString:]");
    string.quasar_CFStringReplaceAll(s, o);
}
extern "C" void quasar_NSMutableString_insertString(u64 s, u64 cmd, u64 o, u64 i) {
    need_mutable(s, "insertString:atIndex:");
    need_string(o, "-[__NSCFString insertString:atIndex:]");
    need_range(s, base.int64(i), 0, "insertString:atIndex:");
    string.replace(s, base.int64(i), 0, o, 0, string.length(o));
}
extern "C" void quasar_NSMutableString_deleteCharactersInRange(u64 s, u64 cmd, string.Range r) {
    need_mutable(s, "deleteCharactersInRange:");
    need_range(s, r.loc, r.len, "deleteCharactersInRange:");
    string.quasar_CFStringDelete(s, r);
}
extern "C" void quasar_NSMutableString_replaceCharactersInRange(u64 s, u64 cmd, string.Range r, u64 o) {
    need_mutable(s, "replaceCharactersInRange:withString:");
    need_string(o, "-[__NSCFString replaceCharactersInRange:withString:]");
    need_range(s, r.loc, r.len, "replaceCharactersInRange:withString:");
    string.replace(s, r.loc, r.len, o, 0, string.length(o));
}

// ---- installing -------------------------------------------------------------------------

// The array of the parts of s between separators (set by objc.fcollect,
// which owns arrays).
static u64 SPLIT = 0;
public void set_split(u64 f) { unsafe { SPLIT = f; } }
u64 array_split(u64 s, u64 sep) {
    u64 f = 0;
    unsafe { f = SPLIT; }
    return base.call2(f, s, sep);
}

public void install() {
    u64 root = nsobject.class_object();
    u64 ns = fbase.define("NSString", root, 0, 8);
    u64 nm = fbase.define("NSMutableString", ns, 0, 8);
    u64 cf = fbase.define("__NSCFString", nm, base.class_word(base.TYPE_STRING), 8);
    fbase.set_cls(fbase.NSSTRING, ns);
    fbase.set_cls(fbase.NSMUTABLESTRING, nm);
    fbase.set_cls(fbase.NSCFSTRING, cf);
    fbase.bridged(cf);
    fbase.im(cf, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSString_isEqualToString));

    fbase.cm(ns, "string", "@16@0:8", base.fn_addr(quasar_NSString_string));
    fbase.cm(ns, "stringWithUTF8String:", "@24@0:8r*16", base.fn_addr(quasar_NSString_stringWithUTF8String));
    fbase.cm(ns, "stringWithCString:encoding:", "@32@0:8r*16Q24", base.fn_addr(quasar_NSString_stringWithCString));
    fbase.cm(ns, "stringWithString:", "@24@0:8@16", base.fn_addr(quasar_NSString_stringWithString));
    fbase.cm(ns, "stringWithCharacters:length:", "@32@0:8r^S16Q24", base.fn_addr(quasar_NSString_stringWithCharacters));
    fbase.cm(nm, "stringWithCapacity:", "@24@0:8Q16", base.fn_addr(quasar_NSMutableString_stringWithCapacity));

    fbase.im(ns, "init", "@16@0:8", base.fn_addr(quasar_NSString_init));
    fbase.im(ns, "initWithUTF8String:", "@24@0:8r*16", base.fn_addr(quasar_NSString_initWithUTF8String));
    fbase.im(ns, "initWithCString:encoding:", "@32@0:8r*16Q24", base.fn_addr(quasar_NSString_initWithCString));
    fbase.im(ns, "initWithString:", "@24@0:8@16", base.fn_addr(quasar_NSString_initWithString));
    fbase.im(ns, "initWithCharacters:length:", "@32@0:8r^S16Q24", base.fn_addr(quasar_NSString_initWithCharacters));
    fbase.im(ns, "initWithBytes:length:encoding:", "@40@0:8r^v16Q24Q32", base.fn_addr(quasar_NSString_initWithBytes));

    fbase.im(ns, "length", "Q16@0:8", base.fn_addr(quasar_NSString_length));
    fbase.im(ns, "characterAtIndex:", "S24@0:8Q16", base.fn_addr(quasar_NSString_characterAtIndex));
    fbase.im(ns, "getCharacters:range:", "v40@0:8^S16{_NSRange=QQ}24", base.fn_addr(quasar_NSString_getCharacters));
    fbase.im(ns, "UTF8String", "r*16@0:8", base.fn_addr(quasar_NSString_UTF8String));
    fbase.im(ns, "cStringUsingEncoding:", "r*24@0:8Q16", base.fn_addr(quasar_NSString_cStringUsingEncoding));
    fbase.im(ns, "getCString:maxLength:encoding:", "c40@0:8*16Q24Q32", base.fn_addr(quasar_NSString_getCString));
    fbase.im(ns, "lengthOfBytesUsingEncoding:", "Q24@0:8Q16", base.fn_addr(quasar_NSString_lengthOfBytes));
    fbase.im(ns, "isEqualToString:", "c24@0:8@16", base.fn_addr(quasar_NSString_isEqualToString));
    fbase.im(ns, "compare:", "q24@0:8@16", base.fn_addr(quasar_NSString_compare));
    fbase.im(ns, "compare:options:", "q32@0:8@16Q24", base.fn_addr(quasar_NSString_compareOptions));
    fbase.im(ns, "caseInsensitiveCompare:", "q24@0:8@16", base.fn_addr(quasar_NSString_caseInsensitiveCompare));
    fbase.im(ns, "hasPrefix:", "c24@0:8@16", base.fn_addr(quasar_NSString_hasPrefix));
    fbase.im(ns, "hasSuffix:", "c24@0:8@16", base.fn_addr(quasar_NSString_hasSuffix));
    fbase.im(ns, "rangeOfString:", "{_NSRange=QQ}24@0:8@16", base.fn_addr(quasar_NSString_rangeOfString));
    fbase.im(ns, "rangeOfString:options:", "{_NSRange=QQ}32@0:8@16Q24", base.fn_addr(quasar_NSString_rangeOfStringOptions));
    fbase.im(ns, "containsString:", "c24@0:8@16", base.fn_addr(quasar_NSString_containsString));
    fbase.im(ns, "intValue", "i16@0:8", base.fn_addr(quasar_NSString_intValue));
    fbase.im(ns, "integerValue", "q16@0:8", base.fn_addr(quasar_NSString_integerValue));
    fbase.im(ns, "longLongValue", "q16@0:8", base.fn_addr(quasar_NSString_integerValue));
    fbase.im(ns, "doubleValue", "d16@0:8", base.fn_addr(quasar_NSString_doubleValue));
    fbase.im(ns, "floatValue", "f16@0:8", base.fn_addr(quasar_NSString_floatValue));
    fbase.im(ns, "boolValue", "c16@0:8", base.fn_addr(quasar_NSString_boolValue));
    fbase.im(ns, "substringFromIndex:", "@24@0:8Q16", base.fn_addr(quasar_NSString_substringFromIndex));
    fbase.im(ns, "substringToIndex:", "@24@0:8Q16", base.fn_addr(quasar_NSString_substringToIndex));
    fbase.im(ns, "substringWithRange:", "@32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSString_substringWithRange));
    fbase.im(ns, "stringByAppendingString:", "@24@0:8@16", base.fn_addr(quasar_NSString_stringByAppendingString));
    fbase.im(ns, "uppercaseString", "@16@0:8", base.fn_addr(quasar_NSString_uppercaseString));
    fbase.im(ns, "lowercaseString", "@16@0:8", base.fn_addr(quasar_NSString_lowercaseString));
    fbase.im(ns, "componentsSeparatedByString:", "@24@0:8@16", base.fn_addr(quasar_NSString_componentsSeparatedByString));
    fbase.im(ns, "stringByReplacingOccurrencesOfString:withString:", "@32@0:8@16@24", base.fn_addr(quasar_NSString_stringByReplacingOccurrences));
    fbase.im(ns, "description", "@16@0:8", base.fn_addr(quasar_NSString_description));
    fbase.im(ns, "copy", "@16@0:8", base.fn_addr(quasar_NSString_copy));
    fbase.im(ns, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSString_copyWithZone));
    fbase.im(ns, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSString_mutableCopy));
    fbase.im(ns, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSString_mutableCopyWithZone));
    fbase.im(cf, "description", "@16@0:8", base.fn_addr(quasar_NSString_description));

    fbase.im(nm, "appendString:", "v24@0:8@16", base.fn_addr(quasar_NSMutableString_appendString));
    fbase.im(nm, "setString:", "v24@0:8@16", base.fn_addr(quasar_NSMutableString_setString));
    fbase.im(nm, "insertString:atIndex:", "v32@0:8@16Q24", base.fn_addr(quasar_NSMutableString_insertString));
    fbase.im(nm, "deleteCharactersInRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSMutableString_deleteCharactersInRange));
    fbase.im(nm, "replaceCharactersInRange:withString:", "v40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSMutableString_replaceCharactersInRange));
}
