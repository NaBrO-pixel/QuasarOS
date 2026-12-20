// emulator.objc.fcharset: NSCharacterSet and NSMutableCharacterSet
// (docs/FOUNDATION.md F1), toll-free bridged with CFCharacterSet
// (libraries/cf/charset.nc): __NSCFCharacterSet is CFCharacterSet's class
// slot, a subclass of NSMutableCharacterSet, as __NSCFArray is of
// NSMutableArray. The predefined sets are shared and immutable; through
// NSMutableCharacterSet, the class methods return mutable copies, as
// Apple documents.
@mode(controlled) module emulator.objc.fcharset;
import emulator.libraries.cf.base;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fcollect;
import emulator.objc.nsobject;

constexpr u32 LIMIT = 0x110000;

bool mutable_class(u64 c) {
    u64 m = fbase.cls(fbase.NSMUTABLECHARACTERSET);
    u64 k = c;
    u32 guard = 0;
    while (k != 0 && guard < 64) {
        if (k == m) return true;
        k = classes.superclass(k);
        guard++;
    }
    return false;
}

// Set s for class c: a mutable copy through NSMutableCharacterSet,
// otherwise s itself (+1 either way).
u64 for_class(u64 c, u64 s, bool owned) {
    if (mutable_class(c)) {
        u64 m = charset.copy(s, true);
        if (owned) fbase.release(s);
        return m;
    }
    if (!owned) base.retain(s);
    return s;
}

u64 predefined(u64 c, u64 which) { return fbase.ar(for_class(c, charset.predefined(which), false)); }

extern "C" u64 quasar_NSCharacterSet_control(u64 c, u64 cmd) { return predefined(c, charset.CONTROL); }
extern "C" u64 quasar_NSCharacterSet_whitespace(u64 c, u64 cmd) { return predefined(c, charset.WHITESPACE); }
extern "C" u64 quasar_NSCharacterSet_whitespaceAndNewline(u64 c, u64 cmd) { return predefined(c, charset.WHITESPACE_AND_NEWLINE); }
extern "C" u64 quasar_NSCharacterSet_decimalDigit(u64 c, u64 cmd) { return predefined(c, charset.DECIMAL_DIGIT); }
extern "C" u64 quasar_NSCharacterSet_letter(u64 c, u64 cmd) { return predefined(c, charset.LETTER); }
extern "C" u64 quasar_NSCharacterSet_lowercaseLetter(u64 c, u64 cmd) { return predefined(c, charset.LOWERCASE_LETTER); }
extern "C" u64 quasar_NSCharacterSet_uppercaseLetter(u64 c, u64 cmd) { return predefined(c, charset.UPPERCASE_LETTER); }
extern "C" u64 quasar_NSCharacterSet_nonBase(u64 c, u64 cmd) { return predefined(c, charset.NON_BASE); }
extern "C" u64 quasar_NSCharacterSet_decomposable(u64 c, u64 cmd) { return predefined(c, charset.DECOMPOSABLE); }
extern "C" u64 quasar_NSCharacterSet_alphanumeric(u64 c, u64 cmd) { return predefined(c, charset.ALPHANUMERIC); }
extern "C" u64 quasar_NSCharacterSet_punctuation(u64 c, u64 cmd) { return predefined(c, charset.PUNCTUATION); }
extern "C" u64 quasar_NSCharacterSet_illegal(u64 c, u64 cmd) { return predefined(c, charset.ILLEGAL); }
extern "C" u64 quasar_NSCharacterSet_capitalizedLetter(u64 c, u64 cmd) { return predefined(c, charset.CAPITALIZED_LETTER); }
extern "C" u64 quasar_NSCharacterSet_symbol(u64 c, u64 cmd) { return predefined(c, charset.SYMBOL); }
extern "C" u64 quasar_NSCharacterSet_newline(u64 c, u64 cmd) { return predefined(c, charset.NEWLINE); }

void need_string(u64 s, str what) {
    if (s != 0 && base.type_of(s) == base.TYPE_STRING) return;
    u64 m = string.empty_mutable();
    string.append_str(m, "*** -[NSCharacterSet ");
    string.append_str(m, what);
    string.append_str(m, "]: the argument is not a string");
    fbase.raise_cf(fbase.INVALID_ARGUMENT, m);
}
void need_range(u64 loc, u64 len, str what) {
    if (loc < u64(LIMIT) && len <= u64(LIMIT) - loc) return;
    fcollect.raise_text(fbase.INVALID_ARGUMENT, "*** -[NSCharacterSet range]: Range {", loc, ", ", len, "} is outside U+0000-U+10FFFF");
}
void need_set(u64 s) {
    if (s != 0 && base.type_of(s) == charset.TYPE) return;
    fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSCharacterSet]: the argument is not a character set");
}

u64 from_string(u64 str) {
    need_string(str, "characterSetWithCharactersInString:");
    u64 s = charset.make(false);
    charset.edit_string(s, str, true);
    return s;
}
u64 from_range(u64 loc, u64 len) {
    need_range(loc, len, "characterSetWithRange:");
    u64 s = charset.make(false);
    charset.add_range(s, u32(loc), u32(loc + len));
    return s;
}
u64 from_bitmap(u64 d) {
    u64 s = charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, d);
    if (s == 0) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSCharacterSet characterSetWithBitmapRepresentation:]: the data is not a character set bitmap");
    return s;
}

extern "C" u64 quasar_NSCharacterSet_withString(u64 c, u64 cmd, u64 str) { return fbase.ar(for_class(c, from_string(str), true)); }
extern "C" u64 quasar_NSCharacterSet_withRange(u64 c, u64 cmd, u64 loc, u64 len) { return fbase.ar(for_class(c, from_range(loc, len), true)); }
extern "C" u64 quasar_NSCharacterSet_withBitmap(u64 c, u64 cmd, u64 d) { return fbase.ar(for_class(c, from_bitmap(d), true)); }
extern "C" u64 quasar_NSCharacterSet_init(u64 o, u64 cmd) {
    bool m = mutable_class(classes.isa(o));
    fbase.drop(o);
    return charset.make(m);
}

extern "C" u8 quasar_NSCharacterSet_characterIsMember(u64 s, u64 cmd, u64 c) { return charset.contains(s, u32(c & 0xffff)) ? 1 : 0; }
extern "C" u8 quasar_NSCharacterSet_longCharacterIsMember(u64 s, u64 cmd, u64 c) { return charset.contains(s, u32(c & 0xffffffff)) ? 1 : 0; }
extern "C" u64 quasar_NSCharacterSet_invertedSet(u64 s, u64 cmd) { return fbase.ar(charset.quasar_CFCharacterSetCreateInvertedSet(0, s)); }
extern "C" u8 quasar_NSCharacterSet_isSupersetOfSet(u64 s, u64 cmd, u64 o) {
    need_set(o);
    return charset.superset(s, o) ? 1 : 0;
}
extern "C" u8 quasar_NSCharacterSet_hasMemberInPlane(u64 s, u64 cmd, u64 plane) {
    u8 p = u8(plane & 0xff);
    return p <= 16 && charset.has_plane(s, u32(p)) ? 1 : 0;
}
extern "C" u64 quasar_NSCharacterSet_bitmapRepresentation(u64 s, u64 cmd) { return fbase.ar(charset.bitmap(s)); }
extern "C" u64 quasar_NSCharacterSet_copy(u64 s, u64 cmd) {
    if (!fcollect.mutable(s)) {
        base.retain(s);
        return s;
    }
    return charset.copy(s, false);
}
extern "C" u64 quasar_NSCharacterSet_copyWithZone(u64 s, u64 cmd, u64 z) { return quasar_NSCharacterSet_copy(s, cmd); }
extern "C" u64 quasar_NSCharacterSet_mutableCopy(u64 s, u64 cmd) { return charset.copy(s, true); }
extern "C" u64 quasar_NSCharacterSet_mutableCopyWithZone(u64 s, u64 cmd, u64 z) { return charset.copy(s, true); }

extern "C" void quasar_NSMutableCharacterSet_addRange(u64 s, u64 cmd, u64 loc, u64 len) {
    fcollect.need_mutable(s, "addCharactersInRange:");
    need_range(loc, len, "addCharactersInRange:");
    charset.add_range(s, u32(loc), u32(loc + len));
}
extern "C" void quasar_NSMutableCharacterSet_removeRange(u64 s, u64 cmd, u64 loc, u64 len) {
    fcollect.need_mutable(s, "removeCharactersInRange:");
    need_range(loc, len, "removeCharactersInRange:");
    charset.remove_range(s, u32(loc), u32(loc + len));
}
extern "C" void quasar_NSMutableCharacterSet_addString(u64 s, u64 cmd, u64 str) {
    fcollect.need_mutable(s, "addCharactersInString:");
    need_string(str, "addCharactersInString:");
    charset.edit_string(s, str, true);
}
extern "C" void quasar_NSMutableCharacterSet_removeString(u64 s, u64 cmd, u64 str) {
    fcollect.need_mutable(s, "removeCharactersInString:");
    need_string(str, "removeCharactersInString:");
    charset.edit_string(s, str, false);
}
extern "C" void quasar_NSMutableCharacterSet_formUnion(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "formUnionWithCharacterSet:");
    need_set(o);
    charset.union_with(s, o);
}
extern "C" void quasar_NSMutableCharacterSet_formIntersection(u64 s, u64 cmd, u64 o) {
    fcollect.need_mutable(s, "formIntersectionWithCharacterSet:");
    need_set(o);
    charset.intersect_with(s, o);
}
extern "C" void quasar_NSMutableCharacterSet_invert(u64 s, u64 cmd) {
    fcollect.need_mutable(s, "invert");
    charset.invert(s);
}

public void install() {
    u64 root = nsobject.class_object();
    u64 cs = fbase.define("NSCharacterSet", root, 0, 8);
    u64 ms = fbase.define("NSMutableCharacterSet", cs, 0, 8);
    u64 cf = fbase.define("__NSCFCharacterSet", ms, base.class_word(charset.TYPE), 8);
    fbase.set_cls(fbase.NSCHARACTERSET, cs);
    fbase.set_cls(fbase.NSMUTABLECHARACTERSET, ms);
    fbase.set_cls(fbase.NSCFCHARACTERSET, cf);
    fbase.bridged(cf);
    fbase.cm(cs, "controlCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_control));
    fbase.cm(cs, "whitespaceCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_whitespace));
    fbase.cm(cs, "whitespaceAndNewlineCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_whitespaceAndNewline));
    fbase.cm(cs, "decimalDigitCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_decimalDigit));
    fbase.cm(cs, "letterCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_letter));
    fbase.cm(cs, "lowercaseLetterCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_lowercaseLetter));
    fbase.cm(cs, "uppercaseLetterCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_uppercaseLetter));
    fbase.cm(cs, "nonBaseCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_nonBase));
    fbase.cm(cs, "decomposableCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_decomposable));
    fbase.cm(cs, "alphanumericCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_alphanumeric));
    fbase.cm(cs, "punctuationCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_punctuation));
    fbase.cm(cs, "illegalCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_illegal));
    fbase.cm(cs, "capitalizedLetterCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_capitalizedLetter));
    fbase.cm(cs, "symbolCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_symbol));
    fbase.cm(cs, "newlineCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_newline));
    fbase.cm(cs, "characterSetWithCharactersInString:", "@24@0:8@16", base.fn_addr(quasar_NSCharacterSet_withString));
    fbase.cm(cs, "characterSetWithRange:", "@32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSCharacterSet_withRange));
    fbase.cm(cs, "characterSetWithBitmapRepresentation:", "@24@0:8@16", base.fn_addr(quasar_NSCharacterSet_withBitmap));
    fbase.im(cs, "init", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_init));
    fbase.im(cs, "characterIsMember:", "c20@0:8S16", base.fn_addr(quasar_NSCharacterSet_characterIsMember));
    fbase.im(cs, "longCharacterIsMember:", "c20@0:8I16", base.fn_addr(quasar_NSCharacterSet_longCharacterIsMember));
    fbase.im(cs, "invertedSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_invertedSet));
    fbase.im(cs, "isSupersetOfSet:", "c24@0:8@16", base.fn_addr(quasar_NSCharacterSet_isSupersetOfSet));
    fbase.im(cs, "hasMemberInPlane:", "c20@0:8C16", base.fn_addr(quasar_NSCharacterSet_hasMemberInPlane));
    fbase.im(cs, "bitmapRepresentation", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_bitmapRepresentation));
    fbase.im(cs, "copy", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_copy));
    fbase.im(cs, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSCharacterSet_copyWithZone));
    fbase.im(cs, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_mutableCopy));
    fbase.im(cs, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSCharacterSet_mutableCopyWithZone));
    fbase.im(ms, "addCharactersInRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSMutableCharacterSet_addRange));
    fbase.im(ms, "removeCharactersInRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSMutableCharacterSet_removeRange));
    fbase.im(ms, "addCharactersInString:", "v24@0:8@16", base.fn_addr(quasar_NSMutableCharacterSet_addString));
    fbase.im(ms, "removeCharactersInString:", "v24@0:8@16", base.fn_addr(quasar_NSMutableCharacterSet_removeString));
    fbase.im(ms, "formUnionWithCharacterSet:", "v24@0:8@16", base.fn_addr(quasar_NSMutableCharacterSet_formUnion));
    fbase.im(ms, "formIntersectionWithCharacterSet:", "v24@0:8@16", base.fn_addr(quasar_NSMutableCharacterSet_formIntersection));
    fbase.im(ms, "invert", "v16@0:8", base.fn_addr(quasar_NSMutableCharacterSet_invert));
}
