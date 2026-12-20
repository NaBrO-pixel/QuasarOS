// emulator.objc.ftext: NSString's text methods beyond O5 (docs/FOUNDATION.md
// F1d): case mapping and normalization over the Unicode module (the root
// locale: the locale arguments are accepted and ignored, as LD-007 records),
// character-set searching, trimming and splitting, searching and replacing
// within ranges, padding, common prefixes, and conversion to and from
// NSData in the encodings CFString supports.
//
// Search options: NSCaseInsensitiveSearch (simple case folding),
// NSBackwardsSearch and NSAnchoredSearch are applied; NSLiteralSearch
// changes nothing (comparison is always by UTF-16 unit); the others
// (numeric, diacritic- and width-insensitive, regular expression) are
// ignored by searching with a warning, as CFString's comparison does.
@mode(controlled) module emulator.objc.ftext;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.fbase;
import emulator.objc.fstring;

constexpr u64 NS_BACKWARDS = 4;
constexpr u64 NS_ANCHORED = 8;

void need_set(u64 set, str what) {
    if (set == 0 || base.type_of(set) != charset.TYPE) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** -[__NSCFString ");
        buf.text(&mut b, what);
        buf.text(&mut b, set == 0 ? "]: nil argument" : "]: the argument is not a character set");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

void need_arg(u64 s, str what) {
    if (s == 0 || base.type_of(s) != base.TYPE_STRING) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** -[__NSCFString ");
        buf.text(&mut b, what);
        buf.text(&mut b, s == 0 ? "]: nil argument" : "]: the argument is not a string");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

// An autoreleased immutable copy of s changed by op on a mutable copy:
// 0 upper, 1 lower, 2 capitalize, 3 normalize (arg = form), 4 fold (arg = options).
u64 transformed(u64 s, u32 op, u64 arg) {
    u64 m = string.empty_mutable();
    string.append(m, s);
    if (op == 0) string.quasar_CFStringUppercase(m, 0);
    if (op == 1) string.quasar_CFStringLowercase(m, 0);
    if (op == 2) string.quasar_CFStringCapitalize(m, 0);
    if (op == 3) string.quasar_CFStringNormalize(m, base.int64(arg));
    if (op == 4) string.quasar_CFStringFold(m, arg, 0);
    u64 r = fstring.copy_of(m);
    object.release(m);
    return fbase.ar(r);
}

// ---- case and normalization ----------------------------------------------------------

extern "C" u64 quasar_NSString_capitalizedString(u64 s, u64 cmd) { return transformed(s, 2, 0); }
extern "C" u64 quasar_NSString_uppercaseWithLocale(u64 s, u64 cmd, u64 l) { return transformed(s, 0, 0); }
extern "C" u64 quasar_NSString_lowercaseWithLocale(u64 s, u64 cmd, u64 l) { return transformed(s, 1, 0); }
extern "C" u64 quasar_NSString_capitalizedWithLocale(u64 s, u64 cmd, u64 l) { return transformed(s, 2, 0); }
extern "C" u64 quasar_NSString_localizedUppercase(u64 s, u64 cmd) { return transformed(s, 0, 0); }
extern "C" u64 quasar_NSString_localizedLowercase(u64 s, u64 cmd) { return transformed(s, 1, 0); }
extern "C" u64 quasar_NSString_localizedCapitalized(u64 s, u64 cmd) { return transformed(s, 2, 0); }
extern "C" u64 quasar_NSString_nfc(u64 s, u64 cmd) { return transformed(s, 3, u64(string.NORM_C)); }
extern "C" u64 quasar_NSString_nfd(u64 s, u64 cmd) { return transformed(s, 3, u64(string.NORM_D)); }
extern "C" u64 quasar_NSString_nfkc(u64 s, u64 cmd) { return transformed(s, 3, u64(string.NORM_KC)); }
extern "C" u64 quasar_NSString_nfkd(u64 s, u64 cmd) { return transformed(s, 3, u64(string.NORM_KD)); }
extern "C" u64 quasar_NSString_folding(u64 s, u64 cmd, u64 opts, u64 l) { return transformed(s, 4, opts); }

// ---- character sets --------------------------------------------------------------------

extern "C" u64 quasar_NSString_trimming(u64 s, u64 cmd, u64 set) {
    need_set(set, "stringByTrimmingCharactersInSet:");
    i64 n = string.length(s);
    i64 a = 0;
    while (a < n) {
        string.Range r = charset.find_in(s, set, a, n - a, NS_ANCHORED);
        if (r.loc < 0) break;
        a = r.loc + r.len;
    }
    i64 b = n;
    while (b > a) {
        string.Range r = charset.find_in(s, set, a, b - a, NS_ANCHORED | NS_BACKWARDS);
        if (r.loc < 0) break;
        b = r.loc;
    }
    return fbase.ar(fstring.sub(s, a, b - a));
}

string.Range char_range(u64 s, u64 set, u64 opts, i64 loc, i64 len, str what) {
    need_set(set, what);
    fstring.need_range(s, loc, len, what);
    return fstring.found(charset.find_in(s, set, loc, len, opts));
}
extern "C" string.Range quasar_NSString_rangeOfCharacter(u64 s, u64 cmd, u64 set) {
    return char_range(s, set, 0, 0, string.length(s), "rangeOfCharacterFromSet:");
}
extern "C" string.Range quasar_NSString_rangeOfCharacterOptions(u64 s, u64 cmd, u64 set, u64 opts) {
    return char_range(s, set, opts, 0, string.length(s), "rangeOfCharacterFromSet:options:");
}
extern "C" string.Range quasar_NSString_rangeOfCharacterOptionsRange(u64 s, u64 cmd, u64 set, u64 opts, string.Range r) {
    return char_range(s, set, opts, r.loc, r.len, "rangeOfCharacterFromSet:options:range:");
}

extern "C" u64 quasar_NSString_componentsByCharacters(u64 s, u64 cmd, u64 set) {
    need_set(set, "componentsSeparatedByCharactersInSet:");
    u64 a = array.make(object.array_callbacks(), false);
    i64 n = string.length(s);
    i64 start = 0;
    while (true) {
        string.Range r = charset.find_in(s, set, start, n - start, 0);
        i64 end = r.loc < 0 ? n : r.loc;
        u64 part = fstring.sub(s, start, end - start);
        array.append(a, part);
        object.release(part);
        if (r.loc < 0) break;
        start = r.loc + r.len;
    }
    return fbase.ar(a);
}

// ---- searching and replacing ---------------------------------------------------------

extern "C" string.Range quasar_NSString_rangeOfStringOptionsRange(u64 s, u64 cmd, u64 f, u64 opts, string.Range r) {
    need_arg(f, "rangeOfString:options:range:");
    fstring.need_range(s, r.loc, r.len, "rangeOfString:options:range:");
    if (string.length(f) == 0) return fstring.found(string.Range{.loc = -1, .len = 0});
    return fstring.found(string.find(s, f, r.loc, r.len, opts));
}

// Replaces in mutable m, within [loc, loc+len), every occurrence of t by
// r (only the first, or with NSBackwardsSearch the last, when anchored).
// The number of replacements.
u64 replace_in(u64 m, u64 t, u64 r, u64 opts, i64 loc, i64 len) {
    i64 tl = string.length(t);
    i64 rl = string.length(r);
    if (tl == 0) return 0;
    if ((opts & NS_ANCHORED) != 0) {
        string.Range f = string.find(m, t, loc, len, opts);
        if (f.loc < 0) return 0;
        string.replace(m, f.loc, f.len, r, 0, rl);
        return 1;
    }
    u64 count = 0;
    i64 from = loc;
    i64 end = loc + len;
    u64 forward = opts & ~NS_BACKWARDS;
    while (from + tl <= end) {
        string.Range f = string.find(m, t, from, end - from, forward);
        if (f.loc < 0) break;
        string.replace(m, f.loc, f.len, r, 0, rl);
        end = end - tl + rl;
        from = f.loc + rl;
        count++;
    }
    return count;
}

extern "C" u64 quasar_NSString_replacingOptionsRange(u64 s, u64 cmd, u64 t, u64 r, u64 opts, string.Range g) {
    need_arg(t, "stringByReplacingOccurrencesOfString:withString:options:range:");
    need_arg(r, "stringByReplacingOccurrencesOfString:withString:options:range:");
    fstring.need_range(s, g.loc, g.len, "stringByReplacingOccurrencesOfString:withString:options:range:");
    u64 m = string.empty_mutable();
    string.append(m, s);
    replace_in(m, t, r, opts, g.loc, g.len);
    u64 res = fstring.copy_of(m);
    object.release(m);
    return fbase.ar(res);
}

extern "C" u64 quasar_NSMutableString_replaceOccurrences(u64 s, u64 cmd, u64 t, u64 r, u64 opts, string.Range g) {
    fstring.need_mutable(s, "replaceOccurrencesOfString:withString:options:range:");
    need_arg(t, "replaceOccurrencesOfString:withString:options:range:");
    need_arg(r, "replaceOccurrencesOfString:withString:options:range:");
    fstring.need_range(s, g.loc, g.len, "replaceOccurrencesOfString:withString:options:range:");
    return replace_in(s, t, r, opts, g.loc, g.len);
}

extern "C" u64 quasar_NSString_replacingRange(u64 s, u64 cmd, string.Range g, u64 r) {
    need_arg(r, "stringByReplacingCharactersInRange:withString:");
    fstring.need_range(s, g.loc, g.len, "stringByReplacingCharactersInRange:withString:");
    u64 m = string.empty_mutable();
    string.append(m, s);
    string.replace(m, g.loc, g.len, r, 0, string.length(r));
    u64 res = fstring.copy_of(m);
    object.release(m);
    return fbase.ar(res);
}

extern "C" u64 quasar_NSString_commonPrefix(u64 s, u64 cmd, u64 o, u64 opts) {
    need_arg(o, "commonPrefixWithString:options:");
    i64 n = string.length(s);
    i64 k = string.length(o);
    i64 i = 0;
    while (i < n && i < k) {
        u16 x = string.at(s, i);
        u16 y = string.at(o, i);
        if ((opts & string.COMPARE_CASE_INSENSITIVE) != 0) { x = string.fold(x); y = string.fold(y); }
        if (x != y) break;
        i++;
    }
    // Never end between the halves of a surrogate pair.
    if (i > 0 && i < n) {
        u16 c = string.at(s, i - 1);
        if (c >= 0xd800 && c < 0xdc00) i--;
    }
    return fbase.ar(fstring.sub(s, 0, i));
}

extern "C" u64 quasar_NSString_padding(u64 s, u64 cmd, u64 len, u64 pad, u64 at) {
    need_arg(pad, "stringByPaddingToLength:withString:startingAtIndex:");
    i64 want = base.int64(len);
    i64 n = string.length(s);
    if (want < 0) fbase.raise(fbase.RANGE, "*** -[__NSCFString stringByPaddingToLength:withString:startingAtIndex:]: the length is out of range");
    if (want <= n) return fbase.ar(fstring.sub(s, 0, want));
    i64 pl = string.length(pad);
    i64 start = base.int64(at);
    if (start < 0 || start >= pl) {
        fbase.raise(fbase.RANGE, "*** -[__NSCFString stringByPaddingToLength:withString:startingAtIndex:]: the starting index is out of the pad string");
    }
    u64 m = string.empty_mutable();
    string.append(m, s);
    i64 j = start;
    while (string.length(m) < want) {
        string.replace(m, string.length(m), 0, pad, j, 1);
        j = (j + 1) % pl;
    }
    u64 res = fstring.copy_of(m);
    object.release(m);
    return fbase.ar(res);
}

extern "C" i64 quasar_NSString_localizedCaseInsensitiveCompare(u64 s, u64 cmd, u64 o) {
    need_arg(o, "localizedCaseInsensitiveCompare:");
    return string.quasar_CFStringCompare(s, o, string.COMPARE_CASE_INSENSITIVE);
}
extern "C" i64 quasar_NSString_localizedCompare(u64 s, u64 cmd, u64 o) {
    need_arg(o, "localizedCompare:");
    return string.quasar_CFStringCompare(s, o, 0);
}

// ---- encodings ----------------------------------------------------------------------------

extern "C" u8 quasar_NSString_canBeConverted(u64 s, u64 cmd, u64 enc) {
    u32 e = fstring.cf_encoding(enc);
    if (e == 0xffffffff) return 0;
    buf.Buf b = buf.make();
    bool okay = string.encode(s, e, &mut b);
    buf.release(&mut b);
    return okay ? 1 : 0;
}

// The bytes of s in e, with '?' for each character e cannot hold (and for
// lone surrogates in UTF-8).
void lossy(u64 s, u32 e, buf.Buf& b) {
    u64 m = string.empty_mutable();
    i64 n = string.length(s);
    i64 i = 0;
    while (i < n) {
        i64 w = 1;
        u16 c = string.at(s, i);
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < n) {
            u16 d = string.at(s, i + 1);
            if (d >= 0xdc00 && d < 0xe000) w = 2;
        }
        u64 one = fstring.sub(s, i, w);
        buf.Buf t = buf.make();
        if (string.encode(one, e, &mut t)) string.append(m, one); else string.append_str(m, "?");
        buf.release(&mut t);
        object.release(one);
        i = i + w;
    }
    string.encode(m, e, b);
    object.release(m);
}

u64 data_of(u64 s, u64 enc, bool allow_lossy) {
    u32 e = fstring.cf_encoding(enc);
    if (e == 0xffffffff) return 0;
    buf.Buf b = buf.make();
    // NSUnicodeStringEncoding starts with a byte-order mark (host order).
    if (e == string.ENC_UNICODE) {
        buf.byte(&mut b, 0xff);
        buf.byte(&mut b, 0xfe);
    }
    if (!string.encode(s, e, &mut b)) {
        buf.release(&mut b);
        if (!allow_lossy) return 0;
        b = buf.make();
        if (e == string.ENC_UNICODE) {
            buf.byte(&mut b, 0xff);
            buf.byte(&mut b, 0xfe);
        }
        lossy(s, e, &mut b);
    }
    u64 d = cfdata.quasar_CFDataCreate(0, b.p, i64(b.len));
    buf.release(&mut b);
    return fbase.ar(d);
}
extern "C" u64 quasar_NSString_dataUsingEncoding(u64 s, u64 cmd, u64 enc) { return data_of(s, enc, false); }
extern "C" u64 quasar_NSString_dataUsingEncodingLossy(u64 s, u64 cmd, u64 enc, u64 lossy_ok) { return data_of(s, enc, (lossy_ok & 0xff) != 0); }

extern "C" u64 quasar_NSString_initWithData(u64 o, u64 cmd, u64 d, u64 enc) {
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) {
        fbase.drop(o);
        fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSString initWithData:encoding:]: nil argument");
    }
    u32 e = fstring.cf_encoding(enc);
    u64 s = 0;
    if (e != 0xffffffff) s = string.from_bytes(cfdata.bytes(d), usize(cfdata.length(d)), e);
    return fstring.init_result(o, s);
}

extern "C" u64 quasar_NSString_maximumLength(u64 s, u64 cmd, u64 enc) {
    u32 e = fstring.cf_encoding(enc);
    if (e == 0xffffffff) return 0;
    return u64(string.quasar_CFStringGetMaximumSizeForEncoding(string.length(s), e));
}

// ---- installing -------------------------------------------------------------------------------

public void install() {
    u64 ns = fbase.cls(fbase.NSSTRING);
    u64 nm = fbase.cls(fbase.NSMUTABLESTRING);
    fbase.im(ns, "capitalizedString", "@16@0:8", base.fn_addr(quasar_NSString_capitalizedString));
    fbase.im(ns, "uppercaseStringWithLocale:", "@24@0:8@16", base.fn_addr(quasar_NSString_uppercaseWithLocale));
    fbase.im(ns, "lowercaseStringWithLocale:", "@24@0:8@16", base.fn_addr(quasar_NSString_lowercaseWithLocale));
    fbase.im(ns, "capitalizedStringWithLocale:", "@24@0:8@16", base.fn_addr(quasar_NSString_capitalizedWithLocale));
    fbase.im(ns, "localizedUppercaseString", "@16@0:8", base.fn_addr(quasar_NSString_localizedUppercase));
    fbase.im(ns, "localizedLowercaseString", "@16@0:8", base.fn_addr(quasar_NSString_localizedLowercase));
    fbase.im(ns, "localizedCapitalizedString", "@16@0:8", base.fn_addr(quasar_NSString_localizedCapitalized));
    fbase.im(ns, "precomposedStringWithCanonicalMapping", "@16@0:8", base.fn_addr(quasar_NSString_nfc));
    fbase.im(ns, "decomposedStringWithCanonicalMapping", "@16@0:8", base.fn_addr(quasar_NSString_nfd));
    fbase.im(ns, "precomposedStringWithCompatibilityMapping", "@16@0:8", base.fn_addr(quasar_NSString_nfkc));
    fbase.im(ns, "decomposedStringWithCompatibilityMapping", "@16@0:8", base.fn_addr(quasar_NSString_nfkd));
    fbase.im(ns, "stringByFoldingWithOptions:locale:", "@32@0:8Q16@24", base.fn_addr(quasar_NSString_folding));

    fbase.im(ns, "stringByTrimmingCharactersInSet:", "@24@0:8@16", base.fn_addr(quasar_NSString_trimming));
    fbase.im(ns, "rangeOfCharacterFromSet:", "{_NSRange=QQ}24@0:8@16", base.fn_addr(quasar_NSString_rangeOfCharacter));
    fbase.im(ns, "rangeOfCharacterFromSet:options:", "{_NSRange=QQ}32@0:8@16Q24", base.fn_addr(quasar_NSString_rangeOfCharacterOptions));
    fbase.im(ns, "rangeOfCharacterFromSet:options:range:", "{_NSRange=QQ}48@0:8@16Q24{_NSRange=QQ}32", base.fn_addr(quasar_NSString_rangeOfCharacterOptionsRange));
    fbase.im(ns, "componentsSeparatedByCharactersInSet:", "@24@0:8@16", base.fn_addr(quasar_NSString_componentsByCharacters));

    fbase.im(ns, "rangeOfString:options:range:", "{_NSRange=QQ}48@0:8@16Q24{_NSRange=QQ}32", base.fn_addr(quasar_NSString_rangeOfStringOptionsRange));
    fbase.im(ns, "stringByReplacingOccurrencesOfString:withString:options:range:", "@56@0:8@16@24Q32{_NSRange=QQ}40", base.fn_addr(quasar_NSString_replacingOptionsRange));
    fbase.im(ns, "stringByReplacingCharactersInRange:withString:", "@40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSString_replacingRange));
    fbase.im(ns, "commonPrefixWithString:options:", "@32@0:8@16Q24", base.fn_addr(quasar_NSString_commonPrefix));
    fbase.im(ns, "stringByPaddingToLength:withString:startingAtIndex:", "@40@0:8Q16@24Q32", base.fn_addr(quasar_NSString_padding));
    fbase.im(ns, "localizedCaseInsensitiveCompare:", "q24@0:8@16", base.fn_addr(quasar_NSString_localizedCaseInsensitiveCompare));
    fbase.im(ns, "localizedCompare:", "q24@0:8@16", base.fn_addr(quasar_NSString_localizedCompare));
    fbase.im(nm, "replaceOccurrencesOfString:withString:options:range:", "Q56@0:8@16@24Q32{_NSRange=QQ}40", base.fn_addr(quasar_NSMutableString_replaceOccurrences));

    fbase.im(ns, "canBeConvertedToEncoding:", "c24@0:8Q16", base.fn_addr(quasar_NSString_canBeConverted));
    fbase.im(ns, "dataUsingEncoding:", "@24@0:8Q16", base.fn_addr(quasar_NSString_dataUsingEncoding));
    fbase.im(ns, "dataUsingEncoding:allowLossyConversion:", "@28@0:8Q16c24", base.fn_addr(quasar_NSString_dataUsingEncodingLossy));
    fbase.im(ns, "initWithData:encoding:", "@32@0:8@16Q24", base.fn_addr(quasar_NSString_initWithData));
    fbase.im(ns, "maximumLengthOfBytesUsingEncoding:", "Q24@0:8Q16", base.fn_addr(quasar_NSString_maximumLength));
}
