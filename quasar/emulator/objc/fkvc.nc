// emulator.objc.fkvc: key-value coding (docs/FOUNDATION.md F6a), from
// Apple's "Key-Value Coding Programming Guide" (the accessor search
// patterns) and Foundation's documentation.
//
// NSObject's valueForKey: looks for, in order, the methods get<Key>,
// <key>, is<Key> and _<key>; then, when countOf<Key> and
// objectIn<Key>AtIndex: exist, it gathers an array from them (Apple
// returns a live proxy: this array is a snapshot, a documented
// difference); then, when +accessInstanceVariablesDirectly returns YES
// (the default), the instance variables _<key>, _is<Key>, <key> and
// is<Key>; then it sends valueForUndefinedKey:, which raises
// NSUndefinedKeyException. setValue:forKey: looks for set<Key>: and
// _set<Key>:, then the same instance variables, then sends
// setValue:forUndefinedKey:. Scalars and structures are boxed in NSNumber
// and NSValue and unboxed from them (through NSInvocation for methods
// that do not take or return an object); nil for a scalar sends
// setNilValueForKey:, which raises NSInvalidArgumentException.
//
// Key paths are keys joined by dots. Collections: NSArray and NSSet
// answer valueForKey: with the collection of their elements' values
// (NSNull for nil), setValue:forKey: sets it on each element, and
// valueForKeyPath: takes the collection operators @count, @sum, @avg,
// @max, @min, @unionOfObjects, @distinctUnionOfObjects, @unionOfArrays,
// @distinctUnionOfArrays and @unionOfSets. @sum and @avg answer an
// NSNumber holding a double (Apple's answer is an NSDecimalNumber, which
// Quasar does not have yet). NSDictionary's valueForKey: is objectForKey:
// (a key starting with @ goes to NSObject's without it), and
// NSMutableDictionary's setValue:forKey: sets or, for nil, removes.
// validateValue:forKey:error: sends validate<Key>:error: (with the same
// value pointer and error pointer) when the receiver has it and answers
// its result, else YES; validateValue:forKeyPath:error: validates the
// last key on the object the rest of the path reaches (YES when that is
// nil). Neither sets the value.
// Planned: mutableArrayValueForKey: and the other mutable proxies,
// NSOrderedSet's collection forms.
@mode(controlled) module emulator.objc.fkvc;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fkvo;
import emulator.objc.fmethod;
import emulator.objc.nsobject;

// ---- names ----------------------------------------------------------------------------------

// The key's UTF-8 text into b.
void key_text(u64 key, buf.Buf& b) { string.utf8(key, b); }
// prefix + key (its first letter upper case when cap) + suffix, as a
// NUL-terminated string in b.
void name(buf.Buf& b, str prefix, u64 key, bool cap, str suffix) {
    b->len = 0;
    buf.text(b, prefix);
    usize at = b->len;
    key_text(key, b);
    if (cap && b->len > at) {
        u8 c = base.load8(b->p + u64(at));
        if (c >= 'a' && c <= 'z') base.store8(b->p + u64(at), c - 32);
    }
    buf.text(b, suffix);
    buf.byte(b, 0);
}
str<'static> view0(buf.Buf& b) { return classes.cstr(b->p); }
// The method named by b for instances of o's class, or 0.
u64 method_of(u64 o, buf.Buf& b) {
    return api.quasar_class_getInstanceMethod(classes.isa(o), fbase.sel(view0(b)));
}

// ---- types ----------------------------------------------------------------------------------

u8 ch(u64 t, u64 i) { return base.load8(t + i); }
// Index of the first character of the type at t after its qualifiers.
u64 skip_qualifiers(u64 t) {
    u64 i = 0;
    while (true) {
        u8 c = ch(t, i);
        if (c == 'r' || c == 'n' || c == 'N' || c == 'o' || c == 'O' || c == 'R' || c == 'V' || c == 'A' || c == 'j') { i++; } else { return i; }
    }
    return i;
}
// The first type of encoding t (a method's return type, or an argument
// type starting at t) as a NUL-terminated copy in b.
void first_type(u64 t, buf.Buf& b) {
    b->len = 0;
    u64 i = skip_qualifiers(t);
    i64 depth = 0;
    while (true) {
        u8 c = ch(t, i);
        if (c == 0) break;
        if (depth == 0 && c >= '0' && c <= '9' && b->len > 0) break;
        if (c == '{' || c == '(' || c == '[') depth++;
        if (c == '}' || c == ')' || c == ']') depth--;
        buf.byte(b, c);
        i++;
        if (depth == 0 && c != '^' && b->len > 0 && !(c == '@' && ch(t, i) == '?') && c != '{' && c != '(' && c != '[') {
            // A one-letter type ends here (a pointer goes on to its target).
            if (c == '@' && ch(t, i) == '"') {
                // @"ClassName" (ivar types)
                buf.byte(b, '"');
                i++;
                while (ch(t, i) != 0 && ch(t, i) != '"') { buf.byte(b, ch(t, i)); i++; }
                if (ch(t, i) == '"') { buf.byte(b, '"'); i++; }
            }
            break;
        }
    }
    buf.byte(b, 0);
}
// The type of argument k (0 the return, 1 self, 2 _cmd, 3...) of
// method types t, into b.
void type_at(u64 t, u64 k, buf.Buf& b) {
    u64 i = 0;
    for (u64 n = 0; n < k; n++) {
        first_type(t + i, b);
        i = i + skip_qualifiers(t + i) + u64(b->len - 1);
        while (ch(t, i) >= '0' && ch(t, i) <= '9') i++;
    }
    first_type(t + i, b);
}
bool is_object_type(u8 c) { return c == '@' || c == '#'; }

// The object for the value of type t (a NUL-terminated type at address
// t) at p: the object itself, an NSNumber, or an NSValue (autoreleased).
u64 box(u64 t, u64 p) {
    u8 c = ch(t, 0);
    i64 nt = 0;
    switch (c) {
        case '@': return base.load64(p);
        case '#': return base.load64(p);
        case 'B': return base.load8(p) != 0 ? number.true_obj() : number.false_obj();
        case 'c': nt = number.CHAR; break;
        case 's': nt = number.SHORT; break;
        case 'i': nt = number.INT; break;
        case 'l': nt = number.LONGLONG; break;
        case 'q': nt = number.LONGLONG; break;
        case 'f': nt = number.FLOAT; break;
        case 'd': nt = number.DOUBLE; break;
        default: nt = 0;
    }
    if (nt != 0) return fbase.ar(number.quasar_CFNumberCreate(0, nt, p));
    i64 wide = 0;
    bool unsigned_int = true;
    switch (c) {
        case 'C': wide = i64(base.load8(p)); break;
        case 'S': wide = i64(u64(base.load8(p)) | (u64(base.load8(p + 1)) << 8)); break;
        case 'I': wide = i64(base.load64(p) & 0xffffffff); break;
        case 'L': wide = bitcast::<i64>(base.load64(p)); break;
        case 'Q': wide = bitcast::<i64>(base.load64(p)); break;
        default: unsigned_int = false;
    }
    if (unsigned_int) {
        i64[1] w = {wide};
        unsafe { return fbase.ar(number.quasar_CFNumberCreate(0, number.LONGLONG, u64(addr(&w[0])))); }
    }
    // Structures and the rest: an NSValue of the bytes.
    return dispatch.send2(fbase.cls(fbase.NSVALUE), fbase.sel("valueWithBytes:objCType:"), p, t);
}

// The double value of v (an NSNumber, or anything answering doubleValue).
f64 double_of(u64 v) {
    if (base.type_of(v) == base.TYPE_NUMBER) {
        f64[1] d = {};
        unsafe { bool ok = number.quasar_CFNumberGetValue(v, number.FLOAT64, u64(addr(&d[0]))); }
        return d[0];
    }
    u64 r = call_scalar(v, fbase.sel("doubleValue"), "d16@0:8");
    return bitcast::<f64>(r);
}
// Sends sel to o, a method of types (a NovaC string) with a scalar return
// of at most 8 bytes; the return value's bytes.
u64 call_scalar(u64 o, u64 sel, str types) {
    buf.Buf b = buf.make();
    buf.text(&mut b, types);
    buf.byte(&mut b, 0);
    u64 r = invoke(o, sel, b.p, 0, 0);
    buf.release(&mut b);
    return r;
}
// Sends sel to o through an invocation for method types t (an address),
// with the bytes at arg as argument 2 when arg is not 0; the first 8
// bytes of the return value, or the whole value copied to out when out
// is not 0.
u64 invoke(u64 o, u64 sel, u64 t, u64 arg, u64 out) {
    u64 s = fmethod.make_signature(fbase.cls(fbase.NSMETHODSIGNATURE), t);
    if (s == 0) fbase.raise(fbase.INVALID_ARGUMENT, "key-value coding: an accessor with an unsupported type encoding");
    u64 v = fmethod.make_invocation(s);
    u64 x = dispatch.send1(v, fbase.sel("setTarget:"), o);
    x = dispatch.send1(v, fbase.sel("setSelector:"), sel);
    if (arg != 0) x = dispatch.send2(v, fbase.sel("setArgument:atIndex:"), arg, 2);
    x = dispatch.send0(v, fbase.sel("invoke"));
    u64[4] ret = {};
    unsafe {
        u64 dest = out != 0 ? out : u64(addr(&ret[0]));
        x = dispatch.send1(v, fbase.sel("getReturnValue:"), dest);
    }
    fbase.release(v);
    fbase.release(s);
    return ret[0];
}

// Writes value v unboxed as type t (an address) to p (at least 16 bytes,
// or the type's size); for a scalar, nil is refused by the caller.
void unbox(u64 v, u64 t, u64 p) {
    u8 c = ch(t, 0);
    if (is_object_type(c)) {
        base.store64(p, v);
        return;
    }
    if (c == 'f' || c == 'd') {
        f64 d = double_of(v);
        if (c == 'd') {
            base.store64(p, bitcast::<u64>(d));
        } else {
            f32 f = f32(d);
            u64 bits = u64(bitcast::<u32>(f));
            for (u64 i = 0; i < 4; i++) base.store8(p + i, u8((bits >> (i * 8)) & 0xff));
        }
        return;
    }
    if (c == 'c' || c == 'C' || c == 's' || c == 'S' || c == 'i' || c == 'I' || c == 'l' || c == 'L' || c == 'q' || c == 'Q' || c == 'B') {
        u64 w = c == 'B' ? (dispatch.send0(v, fbase.sel("boolValue")) & 0xff) : dispatch.send0(v, fbase.sel("longLongValue"));
        if (c == 'B') w = w != 0 ? 1 : 0;
        u64 size = fmethod.type_size(t);
        for (u64 i = 0; i < size; i++) base.store8(p + i, u8((w >> (i * 8)) & 0xff));
        return;
    }
    u64 x = dispatch.send1(v, fbase.sel("getValue:"), p);
}

// ---- NSObject -------------------------------------------------------------------------------

// The instance variable for key, in the documented order, or 0.
u64 ivar_for(u64 o, u64 key, buf.Buf& b) {
    u64 c = classes.isa(o);
    name(b, "_", key, false, "");
    u64 v = api.quasar_class_getInstanceVariable(c, b->p);
    if (v != 0) return v;
    name(b, "_is", key, true, "");
    v = api.quasar_class_getInstanceVariable(c, b->p);
    if (v != 0) return v;
    name(b, "", key, false, "");
    v = api.quasar_class_getInstanceVariable(c, b->p);
    if (v != 0) return v;
    name(b, "is", key, true, "");
    return api.quasar_class_getInstanceVariable(c, b->p);
}
bool direct(u64 o) {
    return (dispatch.send0(classes.isa(o), fbase.sel("accessInstanceVariablesDirectly")) & 0xff) != 0;
}

public u64 value_for_key(u64 o, u64 key) {
    if (key == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSObject valueForKey:]: attempt to retrieve a value for a nil key");
    buf.Buf b = buf.make();
    u64 r = 0;
    bool found = false;
    str[4] pre = {"get", "", "is", "_"};
    bool[4] caps = {true, false, true, false};
    for (usize i = 0; i < 4 && !found; i++) {
        name(&mut b, pre[i], key, caps[i], "");
        u64 m = method_of(o, &mut b);
        if (m == 0) continue;
        u64 sel = fbase.sel(view0(&mut b));
        u64 t = api.quasar_method_getTypeEncoding(m);
        buf.Buf rt = buf.make();
        first_type(t, &mut rt);
        if (is_object_type(base.load8(rt.p))) {
            r = dispatch.send0(o, sel);
        } else if (base.load8(rt.p) == 'v') {
            r = 0;
        } else {
            u64[8] out = {};
            unsafe {
                u64 x = invoke(o, sel, t, 0, u64(addr(&out[0])));
                r = box(rt.p, u64(addr(&out[0])));
            }
        }
        buf.release(&mut rt);
        found = true;
    }
    if (!found) {
        // countOf<Key> and objectIn<Key>AtIndex: : an array of them.
        name(&mut b, "countOf", key, true, "");
        u64 cm = method_of(o, &mut b);
        u64 csel = fbase.sel(view0(&mut b));
        name(&mut b, "objectIn", key, true, "AtIndex:");
        u64 om = method_of(o, &mut b);
        u64 osel = fbase.sel(view0(&mut b));
        if (cm != 0 && om != 0) {
            u64 a = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), fbase.sel("array"));
            u64 n = dispatch.send0(o, csel);
            for (u64 i = 0; i < n; i++) u64 x = dispatch.send1(a, fbase.sel("addObject:"), dispatch.send1(o, osel, i));
            r = a;
            found = true;
        }
    }
    if (!found && direct(o)) {
        u64 v = ivar_for(o, key, &mut b);
        if (v != 0) {
            u64 t = api.quasar_ivar_getTypeEncoding(v);
            u64 at = o + bitcast::<u64>(api.quasar_ivar_getOffset(v));
            buf.Buf it = buf.make();
            first_type(t, &mut it);
            r = box(it.p, at);
            buf.release(&mut it);
            found = true;
        }
    }
    buf.release(&mut b);
    if (!found) return dispatch.send1(o, fbase.sel("valueForUndefinedKey:"), key);
    return r;
}

public void set_value_for_key(u64 o, u64 value, u64 key) {
    if (key == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSObject setValue:forKey:]: attempt to set a value for a nil key");
    buf.Buf b = buf.make();
    bool done = false;
    str[2] pre = {"set", "_set"};
    for (usize i = 0; i < 2 && !done; i++) {
        name(&mut b, pre[i], key, true, ":");
        u64 m = method_of(o, &mut b);
        if (m == 0) continue;
        u64 sel = fbase.sel(view0(&mut b));
        u64 t = api.quasar_method_getTypeEncoding(m);
        buf.Buf at = buf.make();
        type_at(t, 3, &mut at);
        if (is_object_type(base.load8(at.p))) {
            u64 x = dispatch.send1(o, sel, value);
        } else if (value == 0) {
            buf.release(&mut at);
            buf.release(&mut b);
            u64 x = dispatch.send1(o, fbase.sel("setNilValueForKey:"), key);
            return;
        } else {
            u64[8] arg = {};
            unsafe {
                unbox(value, at.p, u64(addr(&arg[0])));
                u64 x = invoke(o, sel, t, u64(addr(&arg[0])), 0);
            }
        }
        buf.release(&mut at);
        done = true;
    }
    if (!done && direct(o)) {
        u64 v = ivar_for(o, key, &mut b);
        if (v != 0) {
            u64 t = api.quasar_ivar_getTypeEncoding(v);
            u64 p = o + bitcast::<u64>(api.quasar_ivar_getOffset(v));
            // Observers of key hear of it (F6b), as for a setter.
            bool kvo = fkvo.observed(o) && (dispatch.send1(dispatch.send0(o, fbase.sel("class")), fbase.sel("automaticallyNotifiesObserversForKey:"), key) & 0xff) != 0;
            if (is_object_type(ch(t, 0))) {
                if (kvo) fkvo.will_change(o, key);
                u64 old = base.load64(p);
                base.store64(p, arc.quasar_objc_retain(value));
                arc.quasar_objc_release(old);
                if (kvo) fkvo.did_change(o, key);
            } else if (value == 0) {
                buf.release(&mut b);
                u64 x = dispatch.send1(o, fbase.sel("setNilValueForKey:"), key);
                return;
            } else {
                buf.Buf it = buf.make();
                first_type(t, &mut it);
                u64 size = fmethod.type_size(it.p);
                u64 tmp = base.mem_zalloc(usize(size < 16 ? 16 : size));
                unbox(value, it.p, tmp);
                if (kvo) fkvo.will_change(o, key);
                base.copy(p, tmp, usize(size));
                if (kvo) fkvo.did_change(o, key);
                base.mem_free(tmp);
                buf.release(&mut it);
            }
            done = true;
        }
    }
    buf.release(&mut b);
    if (!done) u64 x = dispatch.send2(o, fbase.sel("setValue:forUndefinedKey:"), value, key);
}

// "[<Class 0x...> what]: this class is not key value coding-compliant for the key k."
void undefined(u64 o, str what, u64 key) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "[<");
    buf.text(&mut b, fbase.class_name(o));
    buf.text(&mut b, " 0x");
    buf.hex(&mut b, o);
    buf.text(&mut b, "> ");
    buf.text(&mut b, what);
    buf.text(&mut b, "]: this class is not key value coding-compliant for the key ");
    key_text(key, &mut b);
    buf.text(&mut b, ".");
    buf.byte(&mut b, 0);
    u64 r = 0;
    unsafe { r = string.quasar_CFStringCreateWithCString(0, ptr_from_addr::<c_char>(usize(b.p)), string.ENC_UTF8); }
    buf.release(&mut b);
    fbase.raise_cf(fbase.UNDEFINED_KEY, r);
}

extern "C" u64 quasar_NSObject_valueForKey(u64 o, u64 cmd, u64 key) { return value_for_key(o, key); }
extern "C" void quasar_NSObject_setValueForKey(u64 o, u64 cmd, u64 v, u64 key) { set_value_for_key(o, v, key); }
extern "C" u64 quasar_NSObject_valueForUndefinedKey(u64 o, u64 cmd, u64 key) {
    undefined(o, "valueForUndefinedKey:", key);
    return 0;
}
extern "C" void quasar_NSObject_setValueForUndefinedKey(u64 o, u64 cmd, u64 v, u64 key) { undefined(o, "setValue:forUndefinedKey:", key); }
extern "C" void quasar_NSObject_setNilValueForKey(u64 o, u64 cmd, u64 key) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "[<");
    buf.text(&mut b, fbase.class_name(o));
    buf.text(&mut b, " 0x");
    buf.hex(&mut b, o);
    buf.text(&mut b, "> setNilValueForKey]: could not set nil as the value for the key ");
    key_text(key, &mut b);
    buf.text(&mut b, ".");
    buf.byte(&mut b, 0);
    u64 r = 0;
    unsafe { r = string.quasar_CFStringCreateWithCString(0, ptr_from_addr::<c_char>(usize(b.p)), string.ENC_UTF8); }
    buf.release(&mut b);
    fbase.raise_cf(fbase.INVALID_ARGUMENT, r);
}
extern "C" u8 quasar_NSObject_accessInstanceVariablesDirectly(u64 c, u64 cmd) { return 1; }

// The keywords of the collection operators (made once, kept).
static u64[10] KW = {};
u64 kw(usize i) {
    unsafe {
        if (KW[i] == 0) {
            str[10] t = {"count", "sum", "avg", "max", "min", "unionOfObjects", "distinctUnionOfObjects", "unionOfArrays", "distinctUnionOfArrays", "unionOfSets"};
            KW[i] = string.from_str(t[i]);
        }
        return KW[i];
    }
}
// Characters [from, from + n) of s (+1).
u64 sub(u64 s, i64 from, i64 n) { return string.quasar_CFStringCreateWithSubstring(0, s, string.Range{.loc = from, .len = n}); }

// ---- key paths ------------------------------------------------------------------------------

// The text of key path p before its first dot (a new string, +1) and the
// rest after it (+1, or 0).
void split(u64 p, u64& first, u64& rest) {
    i64 n = string.length(p);
    i64 dot = -1;
    for (i64 i = 0; i < n && dot < 0; i++) {
        if (string.at(p, i) == 0x2e) dot = i;
    }
    if (dot < 0) {
        *first = arc.quasar_objc_retain(p);
        *rest = 0;
        return;
    }
    *first = sub(p, 0, dot);
    *rest = sub(p, dot + 1, n - dot - 1);
}
public u64 value_for_key_path(u64 o, u64 path) {
    if (path == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSObject valueForKeyPath:]: attempt to retrieve a value for a nil key path");
    u64 first = 0;
    u64 rest = 0;
    split(path, &mut first, &mut rest);
    u64 v = dispatch.send1(o, fbase.sel("valueForKey:"), first);
    object.release(first);
    if (rest == 0) return v;
    u64 r = v == 0 ? 0 : dispatch.send1(v, fbase.sel("valueForKeyPath:"), rest);
    object.release(rest);
    return r;
}
public void set_value_for_key_path(u64 o, u64 value, u64 path) {
    if (path == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSObject setValue:forKeyPath:]: attempt to set a value for a nil key path");
    u64 first = 0;
    u64 rest = 0;
    split(path, &mut first, &mut rest);
    if (rest == 0) {
        u64 x = dispatch.send2(o, fbase.sel("setValue:forKey:"), value, first);
    } else {
        u64 t = dispatch.send1(o, fbase.sel("valueForKey:"), first);
        if (t != 0) u64 x = dispatch.send2(t, fbase.sel("setValue:forKeyPath:"), value, rest);
        object.release(rest);
    }
    object.release(first);
}
extern "C" u64 quasar_NSObject_valueForKeyPath(u64 o, u64 cmd, u64 p) { return value_for_key_path(o, p); }
extern "C" void quasar_NSObject_setValueForKeyPath(u64 o, u64 cmd, u64 v, u64 p) { set_value_for_key_path(o, v, p); }

extern "C" u64 quasar_NSObject_dictionaryWithValuesForKeys(u64 o, u64 cmd, u64 keys) {
    u64 d = dispatch.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), fbase.sel("dictionary"));
    u64 n = dispatch.send0(keys, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 k = dispatch.send1(keys, fbase.sel("objectAtIndex:"), i);
        u64 v = dispatch.send1(o, fbase.sel("valueForKey:"), k);
        u64 x = dispatch.send2(d, fbase.sel("setObject:forKey:"), v == 0 ? number.null_obj() : v, k);
    }
    return d;
}
extern "C" void quasar_NSObject_setValuesForKeysWithDictionary(u64 o, u64 cmd, u64 d) {
    u64 keys = dispatch.send0(d, fbase.sel("allKeys"));
    u64 n = dispatch.send0(keys, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 k = dispatch.send1(keys, fbase.sel("objectAtIndex:"), i);
        u64 v = dispatch.send1(d, fbase.sel("objectForKey:"), k);
        if (v == number.null_obj()) v = 0;
        u64 x = dispatch.send2(o, fbase.sel("setValue:forKey:"), v, k);
    }
}

// ---- collections ----------------------------------------------------------------------------

bool starts_at(u64 key) { return string.length(key) > 0 && string.at(key, 0) == 0x40; }
// key without its first character (+1).
u64 strip(u64 key) { return sub(key, 1, string.length(key) - 1); }
u64 elements(u64 c) {
    if (fbase.kind_of(c, fbase.cls(fbase.NSARRAY))) return c;
    return dispatch.send0(c, fbase.sel("allObjects"));
}
bool is_set(u64 c) { return fbase.kind_of(c, fbase.cls(fbase.NSSET)); }
// An autoreleased collection like c (a set for a set, else an array) of
// the objects in mutable array a.
u64 like(u64 c, u64 a) {
    if (is_set(c)) return dispatch.send1(fbase.cls(fbase.NSSET), fbase.sel("setWithArray:"), a);
    return dispatch.send1(fbase.cls(fbase.NSARRAY), fbase.sel("arrayWithArray:"), a);
}
u64 new_list() { return dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), fbase.sel("array")); }
void add(u64 a, u64 v) { u64 x = dispatch.send1(a, fbase.sel("addObject:"), v); }

// The values of key (or key path, with path) for each element; nil as
// NSNull unless skip_nil.
u64 each_value(u64 c, u64 key, bool path, bool skip_nil) {
    u64 e = elements(c);
    u64 n = dispatch.send0(e, fbase.sel("count"));
    u64 out = new_list();
    u64 sel = fbase.sel(path ? "valueForKeyPath:" : "valueForKey:");
    for (u64 i = 0; i < n; i++) {
        u64 x = dispatch.send1(e, fbase.sel("objectAtIndex:"), i);
        u64 v = dispatch.send1(x, sel, key);
        if (v == 0 || v == number.null_obj()) {
            if (!skip_nil) add(out, number.null_obj());
            continue;
        }
        add(out, v);
    }
    return out;
}
extern "C" u64 quasar_fnd_collection_valueForKey(u64 c, u64 cmd, u64 key) {
    if (key != 0 && starts_at(key)) {
        u64 k = strip(key);
        u64 r = 0;
        if (string.equal(k, kw(0))) {
            r = box_count(dispatch.send0(c, fbase.sel("count")));
        } else {
            r = value_for_key(c, k);
        }
        object.release(k);
        return r;
    }
    return like(c, each_value(c, key, false, false));
}
extern "C" void quasar_fnd_collection_setValueForKey(u64 c, u64 cmd, u64 v, u64 key) {
    u64 e = elements(c);
    u64 n = dispatch.send0(e, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) u64 x = dispatch.send2(dispatch.send1(e, fbase.sel("objectAtIndex:"), i), fbase.sel("setValue:forKey:"), v, key);
}
u64 box_count(u64 n) {
    i64[1] w = {bitcast::<i64>(n)};
    unsafe { return fbase.ar(number.quasar_CFNumberCreate(0, number.LONGLONG, u64(addr(&w[0])))); }
}
u64 box_double(f64 d) {
    f64[1] w = {d};
    unsafe { return fbase.ar(number.quasar_CFNumberCreate(0, number.DOUBLE, u64(addr(&w[0])))); }
}

// A collection operator: op (after the @) on c, with the rest of the path.
u64 operate(u64 c, u64 op, u64 rest) {
    if (string.equal(op, kw(0))) {
        if (rest == 0) return box_count(dispatch.send0(c, fbase.sel("count")));
        return box_count(dispatch.send0(each_value(c, rest, true, true), fbase.sel("count")));
    }
    if (rest == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "[<collection> valueForKeyPath:]: this collection operator needs a key path on its right");
    }
    bool sum = string.equal(op, kw(1));
    bool avg = string.equal(op, kw(2));
    bool max = string.equal(op, kw(3));
    bool min = string.equal(op, kw(4));
    if (sum || avg || max || min) {
        u64 vals = each_value(c, rest, true, true);
        u64 n = dispatch.send0(vals, fbase.sel("count"));
        if (sum || avg) {
            f64 total = 0.0;
            for (u64 i = 0; i < n; i++) total = total + double_of(dispatch.send1(vals, fbase.sel("objectAtIndex:"), i));
            if (avg) return n == 0 ? 0 : box_double(total / f64(n));
            return box_double(total);
        }
        u64 best = 0;
        for (u64 i = 0; i < n; i++) {
            u64 v = dispatch.send1(vals, fbase.sel("objectAtIndex:"), i);
            if (best == 0) {
                best = v;
                continue;
            }
            i64 r = bitcast::<i64>(dispatch.send1(v, fbase.sel("compare:"), best));
            if ((max && r > 0) || (min && r < 0)) best = v;
        }
        return best;
    }
    bool objects = string.equal(op, kw(5));
    bool dobjects = string.equal(op, kw(6));
    bool arrays = string.equal(op, kw(7));
    bool darrays = string.equal(op, kw(8));
    bool sets = string.equal(op, kw(9));
    if (objects || dobjects) {
        u64 vals = each_value(c, rest, true, true);
        if (dobjects) return distinct(c, vals);
        return like(c, vals);
    }
    if (arrays || darrays || sets) {
        u64 out = new_list();
        u64 e = elements(c);
        u64 n = dispatch.send0(e, fbase.sel("count"));
        for (u64 i = 0; i < n; i++) {
            u64 inner = dispatch.send1(e, fbase.sel("objectAtIndex:"), i);
            u64 vals = each_value(inner, rest, true, true);
            u64 x = dispatch.send1(out, fbase.sel("addObjectsFromArray:"), vals);
        }
        if (sets) return dispatch.send1(fbase.cls(fbase.NSSET), fbase.sel("setWithArray:"), out);
        if (darrays) return distinct(c, out);
        return like(c, out);
    }
    buf.Buf b = buf.make();
    buf.text(&mut b, "[<");
    buf.text(&mut b, fbase.class_name(c));
    buf.text(&mut b, " 0x");
    buf.hex(&mut b, c);
    buf.text(&mut b, "> valueForKeyPath:]: this class does not implement the ");
    key_text(op, &mut b);
    buf.text(&mut b, " operation.");
    u64 r = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    fbase.raise_cf(fbase.UNDEFINED_KEY, r);
    return 0;
}
// The distinct objects of a (isEqual:), in first-seen order; a set for a set.
u64 distinct(u64 c, u64 a) {
    if (is_set(c)) return dispatch.send1(fbase.cls(fbase.NSSET), fbase.sel("setWithArray:"), a);
    u64 out = new_list();
    u64 n = dispatch.send0(a, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 v = dispatch.send1(a, fbase.sel("objectAtIndex:"), i);
        if ((dispatch.send1(out, fbase.sel("containsObject:"), v) & 0xff) == 0) add(out, v);
    }
    return dispatch.send1(fbase.cls(fbase.NSARRAY), fbase.sel("arrayWithArray:"), out);
}
extern "C" u64 quasar_fnd_collection_valueForKeyPath(u64 c, u64 cmd, u64 path) {
    if (path == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSArray valueForKeyPath:]: attempt to retrieve a value for a nil key path");
    if (!starts_at(path)) {
        // A whole key path on each element (Apple: the first key on each, then the rest on that collection: the same values).
        u64 first = 0;
        u64 rest = 0;
        split(path, &mut first, &mut rest);
        u64 v = dispatch.send1(c, fbase.sel("valueForKey:"), first);
        object.release(first);
        if (rest == 0) return v;
        u64 r = dispatch.send1(v, fbase.sel("valueForKeyPath:"), rest);
        object.release(rest);
        return r;
    }
    u64 first = 0;
    u64 rest = 0;
    split(path, &mut first, &mut rest);
    u64 op = strip(first);
    object.release(first);
    u64 r = operate(c, op, rest);
    object.release(op);
    if (rest != 0) object.release(rest);
    return r;
}

// NSDictionary: objectForKey:, or NSObject's for a key starting with @.
extern "C" u64 quasar_NSDictionary_valueForKey(u64 d, u64 cmd, u64 key) {
    if (key != 0 && starts_at(key)) {
        u64 k = strip(key);
        u64 r = value_for_key(d, k);
        object.release(k);
        return r;
    }
    return dispatch.send1(d, fbase.sel("objectForKey:"), key);
}
extern "C" void quasar_NSMutableDictionary_setValueForKey(u64 d, u64 cmd, u64 v, u64 key) {
    if (key == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSMutableDictionary setValue:forKey:]: key cannot be nil");
    if (v == 0) {
        u64 x = dispatch.send1(d, fbase.sel("removeObjectForKey:"), key);
    } else {
        u64 x = dispatch.send2(d, fbase.sel("setObject:forKey:"), v, key);
    }
}

// ---- validation -----------------------------------------------------------------------------

extern "C" u64 quasar_kvc_stub_3(u64 o, u64 s, u64 a, u64 b, u64 c) { return o; }
u64 send3(u64 o, u64 s, u64 a, u64 b, u64 c) {
    if (o == 0) return 0;
    @callconv(c) u64 fn(u64, u64, u64, u64, u64) f = quasar_kvc_stub_3;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, a, b, c);
    }
}

public bool validate_key(u64 o, u64 io, u64 key, u64 err) {
    if (key == 0) return true;
    buf.Buf b = buf.make();
    name(&mut b, "validate", key, true, ":error:");
    u64 m = method_of(o, &mut b);
    u64 sel = m != 0 ? fbase.sel(view0(&mut b)) : 0;
    buf.release(&mut b);
    if (m == 0) return true;
    return (dispatch.send2(o, sel, io, err) & 0xff) != 0;
}
extern "C" u8 quasar_NSObject_validateValueForKey(u64 o, u64 cmd, u64 io, u64 key, u64 err) {
    return validate_key(o, io, key, err) ? 1 : 0;
}
extern "C" u8 quasar_NSObject_validateValueForKeyPath(u64 o, u64 cmd, u64 io, u64 path, u64 err) {
    if (path == 0) return 1;
    u64 first = 0;
    u64 rest = 0;
    split(path, &mut first, &mut rest);
    if (rest == 0) {
        u8 r = u8(send3(o, fbase.sel("validateValue:forKey:error:"), io, first, err) & 0xff);
        object.release(first);
        return r;
    }
    u64 t = dispatch.send1(o, fbase.sel("valueForKey:"), first);
    object.release(first);
    u8 r = t == 0 ? 1 : u8(send3(t, fbase.sel("validateValue:forKeyPath:error:"), io, rest, err) & 0xff);
    object.release(rest);
    return r;
}

public void install() {
    u64 root = nsobject.class_object();
    fbase.im(root, "validateValue:forKey:error:", "c40@0:8^@16@24^@32", base.fn_addr(quasar_NSObject_validateValueForKey));
    fbase.im(root, "validateValue:forKeyPath:error:", "c40@0:8^@16@24^@32", base.fn_addr(quasar_NSObject_validateValueForKeyPath));
    fbase.im(root, "valueForKey:", "@24@0:8@16", base.fn_addr(quasar_NSObject_valueForKey));
    fbase.im(root, "setValue:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_NSObject_setValueForKey));
    fbase.im(root, "valueForKeyPath:", "@24@0:8@16", base.fn_addr(quasar_NSObject_valueForKeyPath));
    fbase.im(root, "setValue:forKeyPath:", "v32@0:8@16@24", base.fn_addr(quasar_NSObject_setValueForKeyPath));
    fbase.im(root, "valueForUndefinedKey:", "@24@0:8@16", base.fn_addr(quasar_NSObject_valueForUndefinedKey));
    fbase.im(root, "setValue:forUndefinedKey:", "v32@0:8@16@24", base.fn_addr(quasar_NSObject_setValueForUndefinedKey));
    fbase.im(root, "setNilValueForKey:", "v24@0:8@16", base.fn_addr(quasar_NSObject_setNilValueForKey));
    fbase.im(root, "dictionaryWithValuesForKeys:", "@24@0:8@16", base.fn_addr(quasar_NSObject_dictionaryWithValuesForKeys));
    fbase.im(root, "setValuesForKeysWithDictionary:", "v24@0:8@16", base.fn_addr(quasar_NSObject_setValuesForKeysWithDictionary));
    fbase.cm(root, "accessInstanceVariablesDirectly", "c16@0:8", base.fn_addr(quasar_NSObject_accessInstanceVariablesDirectly));
    u64[2] colls = {fbase.cls(fbase.NSARRAY), fbase.cls(fbase.NSSET)};
    for (usize i = 0; i < 2; i++) {
        fbase.im(colls[i], "valueForKey:", "@24@0:8@16", base.fn_addr(quasar_fnd_collection_valueForKey));
        fbase.im(colls[i], "setValue:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_fnd_collection_setValueForKey));
        fbase.im(colls[i], "valueForKeyPath:", "@24@0:8@16", base.fn_addr(quasar_fnd_collection_valueForKeyPath));
    }
    fbase.im(fbase.cls(fbase.NSDICTIONARY), "valueForKey:", "@24@0:8@16", base.fn_addr(quasar_NSDictionary_valueForKey));
    fbase.im(fbase.cls(fbase.NSMUTABLEDICTIONARY), "setValue:forKey:", "v32@0:8@16@24", base.fn_addr(quasar_NSMutableDictionary_setValueForKey));
}
