// emulator.objc.cfattr: CFAttributedString and CFMutableAttributedString
// (docs/FRAMEWORKS.md §3, docs/APPKIT.md A3), toll-free bridged with
// NSAttributedString as on macOS: each function sends the matching
// message to an NSAttributedString (objc/fattr.nc), so a subclass made in
// Objective-C works as well.
//
// CFAttributedStringSetAttributes with clearOtherAttributes false adds
// the attributes (addAttributes:range:), true replaces them
// (setAttributes:range:). A NULL attributes dictionary is an empty one.
// Ranges outside the string raise NSRangeException, which ends a program
// that does not catch it, where CoreFoundation's behaviour is undefined.
// CFAttributedStringGetMutableString and GetTypeID are not provided.
@mode(controlled) module emulator.objc.cfattr;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 sel(str s) { return fbase.sel(s); }

u64 call6(u64 f, u64 a, u64 b, u64 c, u64 d, u64 e, u64 g) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64) p = quasar_cfattr_pick6;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a, b, c, d, e, g); }
}
public extern "C" u64 quasar_cfattr_pick6(u64 a, u64 b, u64 c, u64 d, u64 e, u64 g) { return a; }

// A message with up to four word arguments (a range is two).
u64 send4(u64 o, u64 s, u64 a, u64 b, u64 c, u64 d) {
    if (o == 0) return 0;
    return call6(dispatch.imp_for(o, s), o, s, a, b, c, d);
}

public bool is_attributed(u64 x) { return x != 0 && base.is_objc(x) && fbase.kind_of(x, fbase.cls(fbase.NSATTRIBUTEDSTRING)); }
bool is_mutable(u64 x) { return is_attributed(x) && fbase.kind_of(x, fbase.cls(fbase.NSMUTABLEATTRIBUTEDSTRING)); }

void need(bool ok, str what, str why) {
    if (!ok) base.fatal_in(what, why);
}

public extern "C" u64 quasar_CFAttributedStringCreate(u64 alloc, u64 s, u64 attrs) {
    if (s == 0 || !string.is_string(s)) return 0;
    u64 o = nsobject.create(fbase.cls(fbase.NSATTRIBUTEDSTRING), 0);
    if (attrs == 0) return dispatch.send1(o, sel("initWithString:"), s);
    return dispatch.send2(o, sel("initWithString:attributes:"), s, attrs);
}

public extern "C" u64 quasar_CFAttributedStringCreateCopy(u64 alloc, u64 a) {
    need(is_attributed(a), "CFAttributedStringCreateCopy", "the argument is not an attributed string");
    return dispatch.send0(a, sel("copy"));
}

public extern "C" u64 quasar_CFAttributedStringCreateWithSubstring(u64 alloc, u64 a, string.Range r) {
    need(is_attributed(a), "CFAttributedStringCreateWithSubstring", "the argument is not an attributed string");
    u64 sub = send4(a, sel("attributedSubstringFromRange:"), bitcast::<u64>(r.loc), bitcast::<u64>(r.len), 0, 0);
    return dispatch.send0(sub, sel("copy"));
}

public extern "C" u64 quasar_CFAttributedStringCreateMutable(u64 alloc, i64 max) {
    u64 o = nsobject.create(fbase.cls(fbase.NSMUTABLEATTRIBUTEDSTRING), 0);
    return dispatch.send0(o, sel("init"));
}

public extern "C" u64 quasar_CFAttributedStringCreateMutableCopy(u64 alloc, i64 max, u64 a) {
    need(is_attributed(a), "CFAttributedStringCreateMutableCopy", "the argument is not an attributed string");
    return dispatch.send0(a, sel("mutableCopy"));
}

// The characters (not retained).
public extern "C" u64 quasar_CFAttributedStringGetString(u64 a) {
    need(is_attributed(a), "CFAttributedStringGetString", "the argument is not an attributed string");
    return dispatch.send0(a, sel("string"));
}

public extern "C" i64 quasar_CFAttributedStringGetLength(u64 a) {
    need(is_attributed(a), "CFAttributedStringGetLength", "the argument is not an attributed string");
    return bitcast::<i64>(dispatch.send0(a, sel("length")));
}

// The attributes at loc (not retained); *effective, when given, the run.
public extern "C" u64 quasar_CFAttributedStringGetAttributes(u64 a, i64 loc, u64 effective) {
    need(is_attributed(a), "CFAttributedStringGetAttributes", "the argument is not an attributed string");
    return dispatch.send2(a, sel("attributesAtIndex:effectiveRange:"), bitcast::<u64>(loc), effective);
}

public extern "C" u64 quasar_CFAttributedStringGetAttribute(u64 a, i64 loc, u64 name, u64 effective) {
    need(is_attributed(a), "CFAttributedStringGetAttribute", "the argument is not an attributed string");
    return send4(a, sel("attribute:atIndex:effectiveRange:"), name, bitcast::<u64>(loc), effective, 0);
}

public extern "C" u64 quasar_CFAttributedStringGetAttributesAndLongestEffectiveRange(u64 a, i64 loc, string.Range within, u64 longest) {
    need(is_attributed(a), "CFAttributedStringGetAttributesAndLongestEffectiveRange", "the argument is not an attributed string");
    return send4(a, sel("attributesAtIndex:longestEffectiveRange:inRange:"), bitcast::<u64>(loc), longest, bitcast::<u64>(within.loc),
                 bitcast::<u64>(within.len));
}

u64 mutable_arg(u64 a, str what) {
    need(is_mutable(a), what, "the argument is not a mutable attributed string");
    return a;
}

public extern "C" void quasar_CFAttributedStringReplaceString(u64 a, string.Range r, u64 s) {
    u64 r2 = send4(mutable_arg(a, "CFAttributedStringReplaceString"), sel("replaceCharactersInRange:withString:"), bitcast::<u64>(r.loc),
                   bitcast::<u64>(r.len), s, 0);
}

public extern "C" void quasar_CFAttributedStringReplaceAttributedString(u64 a, string.Range r, u64 src) {
    u64 r2 = send4(mutable_arg(a, "CFAttributedStringReplaceAttributedString"), sel("replaceCharactersInRange:withAttributedString:"),
                   bitcast::<u64>(r.loc), bitcast::<u64>(r.len), src, 0);
}

public extern "C" void quasar_CFAttributedStringSetAttributes(u64 a, string.Range r, u64 attrs, u8 clear) {
    mutable_arg(a, "CFAttributedStringSetAttributes");
    u64 d = attrs;
    bool made = false;
    if (d == 0) {
        d = dispatch.send0(nsobject.create(fbase.cls(fbase.NSDICTIONARY), 0), sel("init"));
        made = true;
    }
    u64 s = clear != 0 ? sel("setAttributes:range:") : sel("addAttributes:range:");
    u64 r2 = send4(a, s, d, bitcast::<u64>(r.loc), bitcast::<u64>(r.len), 0);
    if (made) object.release(d);
}

public extern "C" void quasar_CFAttributedStringSetAttribute(u64 a, string.Range r, u64 name, u64 value) {
    u64 r2 = send4(mutable_arg(a, "CFAttributedStringSetAttribute"), sel("addAttribute:value:range:"), name, value, bitcast::<u64>(r.loc),
                   bitcast::<u64>(r.len));
}

public extern "C" void quasar_CFAttributedStringRemoveAttribute(u64 a, string.Range r, u64 name) {
    u64 r2 = send4(mutable_arg(a, "CFAttributedStringRemoveAttribute"), sel("removeAttribute:range:"), name, bitcast::<u64>(r.loc),
                   bitcast::<u64>(r.len), 0);
}

public extern "C" void quasar_CFAttributedStringBeginEditing(u64 a) { u64 r = dispatch.send0(mutable_arg(a, "CFAttributedStringBeginEditing"), sel("beginEditing")); }
public extern "C" void quasar_CFAttributedStringEndEditing(u64 a) { u64 r = dispatch.send0(mutable_arg(a, "CFAttributedStringEndEditing"), sel("endEditing")); }

public constexpr u32 COUNT = 17;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFAttributedStringCreate";
        case 1: return "_CFAttributedStringCreateCopy";
        case 2: return "_CFAttributedStringCreateWithSubstring";
        case 3: return "_CFAttributedStringCreateMutable";
        case 4: return "_CFAttributedStringCreateMutableCopy";
        case 5: return "_CFAttributedStringGetString";
        case 6: return "_CFAttributedStringGetLength";
        case 7: return "_CFAttributedStringGetAttributes";
        case 8: return "_CFAttributedStringGetAttribute";
        case 9: return "_CFAttributedStringGetAttributesAndLongestEffectiveRange";
        case 10: return "_CFAttributedStringReplaceString";
        case 11: return "_CFAttributedStringReplaceAttributedString";
        case 12: return "_CFAttributedStringSetAttributes";
        case 13: return "_CFAttributedStringSetAttribute";
        case 14: return "_CFAttributedStringRemoveAttribute";
        case 15: return "_CFAttributedStringBeginEditing";
        case 16: return "_CFAttributedStringEndEditing";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFAttributedStringCreate);
        case 1: return base.fn_addr(quasar_CFAttributedStringCreateCopy);
        case 2: return base.fn_addr(quasar_CFAttributedStringCreateWithSubstring);
        case 3: return base.fn_addr(quasar_CFAttributedStringCreateMutable);
        case 4: return base.fn_addr(quasar_CFAttributedStringCreateMutableCopy);
        case 5: return base.fn_addr(quasar_CFAttributedStringGetString);
        case 6: return base.fn_addr(quasar_CFAttributedStringGetLength);
        case 7: return base.fn_addr(quasar_CFAttributedStringGetAttributes);
        case 8: return base.fn_addr(quasar_CFAttributedStringGetAttribute);
        case 9: return base.fn_addr(quasar_CFAttributedStringGetAttributesAndLongestEffectiveRange);
        case 10: return base.fn_addr(quasar_CFAttributedStringReplaceString);
        case 11: return base.fn_addr(quasar_CFAttributedStringReplaceAttributedString);
        case 12: return base.fn_addr(quasar_CFAttributedStringSetAttributes);
        case 13: return base.fn_addr(quasar_CFAttributedStringSetAttribute);
        case 14: return base.fn_addr(quasar_CFAttributedStringRemoveAttribute);
        case 15: return base.fn_addr(quasar_CFAttributedStringBeginEditing);
        case 16: return base.fn_addr(quasar_CFAttributedStringEndEditing);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
