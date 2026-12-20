// Unit tests of the framework subsets (docs/FRAMEWORKS.md): the symbol
// tables (every listed symbol resolves, in its own framework, with no
// duplicates; Foundation re-exports CoreFoundation; unknown names do
// not resolve), the data/function split used by the SDK's link stubs,
// and the CoreFoundation internals: numbers and their lossy conversions,
// string encodings and the encodings refused, comparison, search and
// hashing, retain counts, dictionaries, sets and bags, character sets,
// errors and UUIDs, the calendar arithmetic of dates, and POSIX time
// zone rules, the calendar (fields, composing, adding, differences), and
// locale identifiers (canonical forms, refusals, parts, keys), and URLs
// (RFC 3986's parsing and its §5.4 resolution examples).
@mode(controlled) module test_frameworks;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.libraries.frameworks;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.set;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.unicode;
import emulator.libraries.cf.error;
import emulator.libraries.cf.uuid;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.date;
import emulator.libraries.cf.timezone;
import emulator.libraries.cf.calendar;
import emulator.libraries.cf.locale;
import emulator.libraries.cf.url;
import emulator.libraries.cf.plist as cfplist;
import emulator.libraries.cf.array;
import emulator.support.plist;
import emulator.tests.support.check;

void test_tables() {
    frameworks.init();
    check.that(frameworks.symbol_count(frameworks.CORE_FOUNDATION) == 334, "CoreFoundation: 334 symbols");
    check.that(frameworks.symbol_count(frameworks.FOUNDATION) == 158, "Foundation: 158 symbols");
    check.that(frameworks.symbol_count(frameworks.CORE_GRAPHICS) == 80, "CoreGraphics: 80 symbols");
    check.that(frameworks.symbol_count(frameworks.APPKIT) == 1, "AppKit: 1 symbol");
    u32 unresolved = 0;
    u32 misnamed = 0;
    u32 duplicates = 0;
    for (u32 f = 0; f < frameworks.COUNT; f++) {
        for (u32 i = 0; i < frameworks.symbol_count(f); i++) {
            str n = frameworks.symbol(f, i);
            if (n.len < 2 || !base.same(n.sub(0, 1), "_")) misnamed++;
            if (frameworks.resolve(f, n).is_none()) unresolved++;
            for (u32 j = 0; j < i; j++) {
                if (base.same(frameworks.symbol(f, j), n)) duplicates++;
            }
        }
    }
    check.that(unresolved == 0, "tables: every listed symbol resolves in its framework");
    check.that(misnamed == 0, "tables: every symbol has the leading underscore");
    check.that(duplicates == 0, "tables: no symbol is listed twice");

    // Foundation re-exports CoreFoundation; the others do not.
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_CFRelease").is_some(), "Foundation re-exports _CFRelease");
    check.that(frameworks.resolve(frameworks.CORE_GRAPHICS, "_CFRelease").is_none(), "CoreGraphics does not");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_NSLog").is_none(), "CoreFoundation has no _NSLog");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_CFRunLoopGetCurrent").is_none(), "unimplemented: _CFRunLoopGetCurrent");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "CFRelease").is_none(), "no match without the underscore");
    check.that(frameworks.any("_CGRectUnion").is_some(), "flat lookup finds _CGRectUnion");
    check.that(frameworks.any("_CGRectMake").is_none(), "_CGRectMake is a header inline, not a symbol");
    check.that(frameworks.any("_NSApplicationMain").is_none(), "flat lookup: _NSApplicationMain is not there");

    // Foundation's classes (milestone O5): the class objects, the bridged
    // ones being CoreFoundation's type slots, and the exception names.
    optional<u64> ns = frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSString");
    check.that(ns.is_some(), "Foundation exports NSString's class");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSInvocation").is_some(), "and NSInvocation's metaclass");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSInvalidArgumentException").is_some(), "and the exception names");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_OBJC_CLASS_$_NSString").is_none(), "CoreFoundation has no NSString class");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSRunLoop").is_none(), "unimplemented: NSRunLoop");
    check.that(frameworks.is_data("_OBJC_CLASS_$_NSArray"), "data: a class object");
    check.that(frameworks.is_data("_NSRangeException"), "data: an exception name");
    check.that(frameworks.is_data("_OBJC_EHTYPE_$_NSException"), "data: NSException's @catch type (O6)");
    // F3b: the file classes, the attribute keys and NSFileHandle's exception name.
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSFileManager").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSDirectoryEnumerator").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSFileHandle").is_some(), "Foundation exports the file classes");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSFileSize").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_NSFileTypeUnknown").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_NSFileHandleOperationException").is_some(), "and the attribute keys and exception name");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSFileBusy").is_none(), "unimplemented: NSFileBusy");
    check.that(frameworks.is_data("_NSFileSize") && frameworks.is_data("_NSLocaleIdentifier") && frameworks.is_data("_NSCalendarIdentifierGregorian"),
               "data: Foundation's string constants");
    check.that(!frameworks.is_data("_NSHomeDirectory"), "function: NSHomeDirectory");

    // Install names.
    check.that(frameworks.find("/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation").is_some(),
               "Foundation's install name is known");
    check.that(frameworks.find("/System/Library/Frameworks/Foundation.framework/Foundation").is_none(),
               "an unversioned path is not an install name");
    check.that(frameworks.find("/System/Library/Frameworks/Metal.framework/Versions/A/Metal").is_none(), "Metal is not served");

    // Data symbols.
    check.that(frameworks.is_data("___CFConstantStringClassReference"), "data: the string class word");
    check.that(frameworks.is_data("_kCFBooleanTrue"), "data: kCFBooleanTrue");
    check.that(frameworks.is_data("_CGRectZero"), "data: CGRectZero");
    check.that(!frameworks.is_data("_CFRelease"), "function: CFRelease");
    check.that(!frameworks.is_data("_CGRectMake"), "function: CGRectMake");
    u32 data = 0;
    for (u32 i = 0; i < frameworks.symbol_count(frameworks.CORE_FOUNDATION); i++) {
        if (frameworks.is_data(frameworks.symbol(frameworks.CORE_FOUNDATION, i))) data++;
    }
    check.that(data > 0 && data < 50, "data: a handful of CoreFoundation symbols are variables");
}

void test_numbers() {
    u64 n = number.make_int(300);
    check.that(base.type_of(n) == base.TYPE_NUMBER, "number: type");
    check.that(base.retain_count(n) == 1, "number: created with one retain");
    u64[1] out = {};
    u64 p = u64(addr(&out[0]));
    check.that(number.get_value(n, number.SINT32, p), "number: 300 fits SInt32");
    check.that(base.load32(p) == 300, "number: ... as 300");
    check.that(!number.get_value(n, number.SINT8, p), "number: 300 does not fit SInt8 (lossy)");
    check.that(base.load8(p) == 44, "number: ... and is truncated to 44");
    u64 d = number.make_double(2.5);
    check.that(!number.get_value(d, number.SINT64, p), "number: 2.5 to SInt64 is lossy");
    check.that(base.load64(p) == 2, "number: ... giving 2");
    check.that(number.get_value(d, number.FLOAT64, p), "number: 2.5 as double");
    u64 two = number.make_int(2);
    u64 two_f = number.make_double(2.0);
    check.that(number.compare(two, two_f) == 0, "number: 2 == 2.0");
    check.that(number.compare(two, d) < 0, "number: 2 < 2.5");
    check.that(number.compare(d, two) > 0, "number: 2.5 > 2");

    buf.Buf b = buf.make();
    number.double_text(0.1, &mut b);
    check.str_eq(buf.view(&b), "0.1", "number: shortest text of 0.1");
    b.len = 0;
    number.double_text(1.0 / 3.0, &mut b);
    check.str_eq(buf.view(&b), "0.3333333333333333", "number: 1/3 round-trips");
    b.len = 0;
    number.double_text(10.0, &mut b);
    check.str_eq(buf.view(&b), "10", "number: 10 without an exponent");
    b.len = 0;
    number.double_text(640.0, &mut b);
    check.str_eq(buf.view(&b), "640", "number: 640 without an exponent");
    b.len = 0;
    number.double_text(-1.0e15, &mut b);
    check.str_eq(buf.view(&b), "-1000000000000000", "number: -1e15 written out");
    b.len = 0;
    number.double_text(1.0e16, &mut b);
    check.str_eq(buf.view(&b), "1e+16", "number: 1e16 keeps its exponent");
    b.len = 0;
    number.double_text(0.00001, &mut b);
    check.str_eq(buf.view(&b), "1e-05", "number: small numbers keep their exponent");
    buf.release(&mut b);

    check.that(base.type_of(number.true_obj()) == base.TYPE_BOOLEAN, "boolean: type");
    check.that(base.type_of(number.null_obj()) == base.TYPE_NULL, "null: type");
    check.that(!base.is_heap(number.true_obj()), "boolean: static (immortal)");
    base.retain(n);
    check.that(base.retain_count(n) == 2, "retain: count 2");
    check.that(!base.release(n), "release: not freed at 2");
    check.that(base.release(n), "release: freed at 1");
    check.that(base.release(d) && base.release(two) && base.release(two_f), "release: the others are freed");
}

void test_strings() {
    u64 s = string.from_str("héllo");
    check.that(string.length(s) == 5, "string: 5 UTF-16 units");
    check.that(string.at(s, 1) == u16(0xe9), "string: é decoded");
    buf.Buf b = buf.make();
    check.that(string.encode(s, string.ENC_LATIN1, &mut b), "string: é encodes to Latin-1");
    check.that(b.len == 5, "string: ... in 5 bytes");
    b.len = 0;
    check.that(!string.encode(s, string.ENC_ASCII, &mut b), "string: é does not encode to ASCII");
    b.len = 0;
    check.that(string.encode(s, string.ENC_UTF8, &mut b), "string: UTF-8");
    check.that(b.len == 6, "string: ... in 6 bytes");
    buf.release(&mut b);

    // Invalid UTF-8 (a lone continuation byte) is refused.
    u8[2] bad = {0x80, 0x41};
    check.that(string.from_bytes(u64(addr(&bad[0])), 2, string.ENC_UTF8) == 0, "string: invalid UTF-8 refused");
    check.that(!string.supported(0x0c01), "string: an unsupported encoding is refused");
    check.that(string.supported(string.ENC_UTF16LE), "string: UTF-16LE supported");

    u64 a = string.from_str("Apple");
    u64 a2 = string.from_str("apple");
    check.that(string.compare_range(a, 0, 5, a2, 0) < 0, "compare: A < a");
    check.that(string.compare_range(a, 0, 5, a2, string.COMPARE_CASE_INSENSITIVE) == 0, "compare: case-insensitive");
    check.that(!string.equal(a, a2), "equal: case matters");
    check.that(string.hash(a) == string.hash(string.from_str("Apple")), "hash: equal strings hash equally");
    u64 pl = string.from_str("pl");
    string.Range r = string.find(a, pl, 0, 5, 0);
    check.that(r.loc == 2 && r.len == 2, "find: pl at 2");
    string.Range r2 = string.find(a, string.from_str("xyz"), 0, 5, 0);
    check.that(r2.loc == -1 && r2.len == 0, "find: not found is {-1, 0}");
    string.Range r3 = string.find(a, pl, 0, 5, string.COMPARE_ANCHORED);
    check.that(r3.loc == -1, "find: anchored does not match in the middle");

    u64 m = string.empty_mutable();
    check.that(string.is_mutable(m), "mutable: flag");
    check.that(!string.is_mutable(a), "immutable: no flag");
    string.append(m, a);
    string.append(m, pl);
    check.that(string.length(m) == 7, "append: 7 units");
}

// F1d: case mapping, normalization, folding, trimming, character search.
u64 mstr(str t) {
    u64 m = string.empty_mutable();
    string.append_str(m, t);
    return m;
}
void test_text() {
    u64 m = mstr("Stra\u{df}e \u{3a3}\u{391}\u{3a3}");
    string.quasar_CFStringUppercase(m, 0);
    check.that(text_is(m, "STRASSE \u{3a3}\u{391}\u{3a3}"), "uppercase: full mapping (ß to SS)");
    string.quasar_CFStringLowercase(m, 0);
    check.that(text_is(m, "strasse \u{3c3}\u{3b1}\u{3c2}"), "lowercase: final sigma");
    u64 c = mstr("hello  wORLD\t\u{1c6}x");
    string.quasar_CFStringCapitalize(c, 0);
    check.that(text_is(c, "Hello  World\t\u{1c5}x"), "capitalize: words, title case of dz");
    u64 n = mstr("e\u{301}\u{323}");
    string.quasar_CFStringNormalize(n, string.NORM_D);
    check.that(text_is(n, "e\u{323}\u{301}"), "normalize D: canonical order");
    string.quasar_CFStringNormalize(n, string.NORM_C);
    check.that(text_is(n, "\u{1eb9}\u{301}"), "normalize C: composes the first mark");
    u64 k = mstr("\u{fb01}");
    string.quasar_CFStringNormalize(k, string.NORM_KC);
    check.that(text_is(k, "fi"), "normalize KC: ligature");
    u64 f = mstr("\u{c5}ngstr\u{f6}m \u{ff21}");
    string.quasar_CFStringFold(f, string.COMPARE_CASE_INSENSITIVE | string.COMPARE_DIACRITIC_INSENSITIVE | string.COMPARE_WIDTH_INSENSITIVE, 0);
    check.that(text_is(f, "angstrom a"), "fold: case, diacritics and width");
    u64 g = mstr("\u{c5}");
    string.quasar_CFStringFold(g, 0, 0);
    check.that(text_is(g, "\u{c5}"), "fold: no options change nothing");
    u64 t = mstr("abab-x-abab");
    string.quasar_CFStringTrim(t, string.from_str("ab"));
    check.that(text_is(t, "-x-"), "trim: repeated at both ends");
    u64 w = mstr("\u{a0}\n x y \u{2028}");
    string.quasar_CFStringTrimWhitespace(w);
    check.that(text_is(w, "x y"), "trim whitespace: NBSP and line separator too");
    u64 e = mstr("   ");
    string.quasar_CFStringTrimWhitespace(e);
    check.that(string.length(e) == 0, "trim whitespace: all space gives empty");
    check.that(string.fold(u16(0x3a3)) == u16(0x3c3), "fold unit: sigma");
    check.that(string.fold(u16(0xd801)) == u16(0xd801), "fold unit: a surrogate is kept");
    u64 a = string.from_str("Σ");
    u64 b = string.from_str("σ");
    check.that(string.compare_range(a, 0, 1, b, string.COMPARE_CASE_INSENSITIVE) == 0, "compare: case-insensitive beyond ASCII");

    u64 digits = charset.predefined(charset.DECIMAL_DIGIT);
    u64 s = string.from_str("ab12\u{1d7ce}");
    string.Range r = charset.find_in(s, digits, 0, string.length(s), 0);
    check.that(r.loc == 2 && r.len == 1, "find in set: first digit");
    string.Range rb = charset.find_in(s, digits, 0, string.length(s), string.COMPARE_BACKWARDS);
    check.that(rb.loc == 4 && rb.len == 2, "find in set: backwards finds the surrogate pair (U+1D7CE is Nd)");
    string.Range ra = charset.find_in(s, digits, 0, string.length(s), string.COMPARE_ANCHORED);
    check.that(ra.loc == -1, "find in set: anchored fails on a letter");
    string.Range rr = charset.find_in(s, digits, 3, 1, 0);
    check.that(rr.loc == 3 && rr.len == 1, "find in set: within a range");
    string.Range rh = charset.find_in(s, digits, 4, 1, 0);
    check.that(rh.loc == -1, "find in set: half a pair is not the character");
    u64 res = base.mem_alloc(16);
    check.that(charset.quasar_CFStringFindCharacterFromSet(s, digits, string.Range{.loc = 0, .len = 2}, 0, res) == false, "CFStringFindCharacterFromSet: none in range");
    check.that(charset.quasar_CFStringFindCharacterFromSet(s, digits, string.Range{.loc = 0, .len = 6}, 0, res), "CFStringFindCharacterFromSet: found");
    check.that(base.load64(res) == 2 && base.load64(res + 8) == 1, "CFStringFindCharacterFromSet: result range");
    base.mem_free(res);

    u64 pts = string.from_str("x\u{10400}");
    Vec<u32, Heap> v = string.points_vec();
    string.points(pts, 0, string.length(pts), &mut v);
    check.that(v.len() == 2 && *v.at(1) == 0x10400, "points: surrogate pair joined");
    u8[4] lone = {0x3d, 0xd8, 0x41, 0x00};
    u64 ls = string.from_units(u64(addr(&lone[0])), 2);
    Vec<u32, Heap> lv = string.points_vec();
    string.points(ls, 0, 2, &mut lv);
    check.that(lv.len() == 2 && *lv.at(0) == 0xd83d, "points: a lone surrogate is kept");
}

void test_dictionary() {
    u64 d = dictionary.quasar_CFDictionaryCreateMutable(0, 0, 0, 0);
    check.that(base.type_of(d) == base.TYPE_DICTIONARY, "dictionary: type");
    for (u64 i = 1; i <= 200; i++) dictionary.quasar_CFDictionarySetValue(d, i * 16, i);
    check.that(dictionary.count(d) == 200, "dictionary: 200 entries");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 16 * 77) == 77, "dictionary: lookup after growth");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 8) == 0, "dictionary: absent key");
    dictionary.quasar_CFDictionarySetValue(d, 16, 999);
    check.that(dictionary.count(d) == 200, "dictionary: set replaces");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 16) == 999, "dictionary: ... the value");
    dictionary.quasar_CFDictionaryAddValue(d, 32, 5);
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 32) == 2, "dictionary: add keeps an existing value");
    for (u64 i = 1; i <= 200; i += 2) dictionary.quasar_CFDictionaryRemoveValue(d, i * 16);
    check.that(dictionary.count(d) == 100, "dictionary: 100 left after removals");
    check.that(dictionary.find(d, 16 * 3) == -1, "dictionary: removed key gone");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 16 * 4) == 4, "dictionary: kept key still there");
    check.that(dictionary.key_at(d, 0) == 32, "dictionary: insertion order kept");
    check.that(base.release(d), "dictionary: freed");
}

// CFSet and CFBag with no callbacks: values are compared as pointers.
void test_sets() {
    u64[4] vs = {16, 32, 16, 48};
    u64 p = u64(addr(&vs[0]));
    u64 s = set.quasar_CFSetCreate(0, p, 4, 0);
    check.that(base.type_of(s) == base.TYPE_SET, "set: type");
    check.that(set.quasar_CFSetGetCount(s) == 3, "set: a duplicate counts once");
    check.that(set.quasar_CFSetContainsValue(s, 48) && !set.quasar_CFSetContainsValue(s, 64), "set: membership");
    check.that(set.quasar_CFSetGetCountOfValue(s, 16) == 1 && set.quasar_CFSetGetCountOfValue(s, 8) == 0, "set: count of a value");
    u64[3] out = {};
    set.quasar_CFSetGetValues(s, u64(addr(&out[0])));
    check.that(out[0] == 16 && out[1] == 32 && out[2] == 48, "set: values in insertion order");
    check.that(set.quasar_CFSetCreate(0, 0, 2, 0) == 0, "set: values missing for a count is refused");
    check.that(set.quasar_CFSetCreate(0, p, -1, 0) == 0, "set: a negative count is refused");
    u64 m = set.quasar_CFSetCreateMutableCopy(0, 0, s);
    set.quasar_CFSetReplaceValue(m, 64);
    check.that(set.quasar_CFSetGetCount(m) == 3, "set: replace does not add");
    set.quasar_CFSetSetValue(m, 64);
    check.that(set.quasar_CFSetGetCount(m) == 4, "set: set adds");
    for (u64 i = 1; i <= 300; i++) set.quasar_CFSetAddValue(m, 1000 + i * 8);
    check.that(set.quasar_CFSetGetCount(m) == 304, "set: grows");
    set.quasar_CFSetRemoveValue(m, 32);
    set.quasar_CFSetRemoveValue(m, 33);
    check.that(set.quasar_CFSetGetCount(m) == 303 && !set.quasar_CFSetContainsValue(m, 32), "set: remove (absent ignored)");
    check.that(!object.equal(s, m), "set: unequal sets");
    set.quasar_CFSetRemoveAllValues(m);
    check.that(set.quasar_CFSetGetCount(m) == 0, "set: remove all");
    check.that(base.release(m), "set: mutable copy freed");
    u64 c = set.quasar_CFSetCreateCopy(0, s);
    check.that(object.equal(s, c), "set: copy is equal");
    check.that(base.release(c) && base.release(s), "set: freed");

    u64 b = set.quasar_CFBagCreate(0, p, 4, 0);
    check.that(base.type_of(b) == base.TYPE_BAG, "bag: type");
    check.that(set.quasar_CFBagGetCount(b) == 4, "bag: every occurrence counts");
    check.that(set.quasar_CFBagGetCountOfValue(b, 16) == 2, "bag: two of 16");
    u64 mb = set.quasar_CFBagCreateMutableCopy(0, 0, b);
    set.quasar_CFBagAddValue(mb, 32);
    set.quasar_CFBagRemoveValue(mb, 16);
    check.that(set.quasar_CFBagGetCountOfValue(mb, 16) == 1 && set.quasar_CFBagGetCountOfValue(mb, 32) == 2, "bag: add and remove one occurrence");
    set.quasar_CFBagRemoveValue(mb, 16);
    check.that(!set.quasar_CFBagContainsValue(mb, 16), "bag: the last occurrence removed");
    u64[3] bout = {};
    set.quasar_CFBagGetValues(mb, u64(addr(&bout[0])));
    check.that(bout[0] == 32 && bout[1] == 32 && bout[2] == 48, "bag: values with repeats");
    check.that(base.release(mb) && base.release(b), "bag: freed");
}

// The documented definition of predefined set w, from the categories.
bool documented(u64 w, u32 c) {
    u8 g = unicode.category(c);
    if (w == charset.CONTROL) return g == unicode.CC || g == unicode.CF;
    if (w == charset.WHITESPACE) return g == unicode.ZS || c == 9;
    if (w == charset.WHITESPACE_AND_NEWLINE) return g == unicode.ZS || g == unicode.ZL || g == unicode.ZP || (c >= 9 && c <= 13) || c == 0x85;
    if (w == charset.DECIMAL_DIGIT) return g == unicode.ND;
    if (w == charset.LETTER) return unicode.is_letter(c) || unicode.is_mark(c);
    if (w == charset.LOWERCASE_LETTER) return g == unicode.LL;
    if (w == charset.UPPERCASE_LETTER) return g == unicode.LU || g == unicode.LT;
    if (w == charset.NON_BASE) return unicode.is_mark(c);
    if (w == charset.DECOMPOSABLE) return unicode.has_canonical_decomposition(c);
    if (w == charset.ALPHANUMERIC) return unicode.is_letter(c) || unicode.is_mark(c) || unicode.is_number(c);
    if (w == charset.PUNCTUATION) return unicode.is_punctuation(c);
    if (w == charset.ILLEGAL) return g == unicode.CN;
    if (w == charset.CAPITALIZED_LETTER) return g == unicode.LT;
    if (w == charset.SYMBOL) return g == unicode.SM || g == unicode.SC || g == unicode.SK || g == unicode.SO;
    return (c >= 10 && c <= 13) || c == 0x85 || c == 0x2028 || c == 0x2029;
}

void test_charsets() {
    // Every predefined set against its definition, every code point.
    u64 bad = 0;
    for (u64 w = 1; w <= 15; w++) {
        u64 s = charset.predefined(w);
        for (u32 c = 0; c < 0x110000; c++) {
            if (charset.contains(s, c) != documented(w, c)) bad++;
        }
    }
    check.that(bad == 0, "charset: the 15 predefined sets match their definitions at every code point");
    check.that(charset.predefined(charset.LETTER) == charset.predefined(charset.LETTER), "charset: predefined sets are shared");
    check.that(charset.predefined(0) == 0 && charset.predefined(16) == 0, "charset: 0 and 16 are not predefined sets");
    u64 ws = charset.predefined(charset.WHITESPACE);
    base.retain(ws);
    check.that(!base.release(ws) && !base.release(ws), "charset: predefined sets are immortal");
    // Spot checks named in Apple's documentation and the UCD.
    check.that(charset.contains(charset.predefined(charset.WHITESPACE), 0xa0), "charset: U+00A0 is whitespace (Zs)");
    check.that(!charset.contains(charset.predefined(charset.WHITESPACE), 10), "charset: U+000A is not whitespace");
    check.that(charset.contains(charset.predefined(charset.NEWLINE), 0x2028), "charset: U+2028 is a newline");
    check.that(charset.contains(charset.predefined(charset.NON_BASE), 0x301), "charset: U+0301 is non-base");
    check.that(charset.contains(charset.predefined(charset.LETTER), 0x301), "charset: marks are letters (L*, M*)");
    check.that(charset.contains(charset.predefined(charset.DECOMPOSABLE), 0xe9), "charset: U+00E9 decomposes");
    check.that(charset.contains(charset.predefined(charset.DECOMPOSABLE), 0xac00), "charset: Hangul syllables decompose");
    check.that(charset.contains(charset.predefined(charset.UPPERCASE_LETTER), 0x1c5), "charset: titlecase U+01C5 counts as uppercase");
    check.that(charset.contains(charset.predefined(charset.SYMBOL), 0x1f600), "charset: U+1F600 is a symbol");
    check.that(charset.contains(charset.predefined(charset.ILLEGAL), 0x378), "charset: unassigned U+0378 is illegal");
    check.that(charset.contains(charset.predefined(charset.DECIMAL_DIGIT), 0x664), "charset: Arabic-Indic four is a digit");

    // Range algebra.
    u64 m = charset.make(true);
    charset.add_range(m, 10, 20);
    charset.add_range(m, 30, 40);
    charset.add_range(m, 20, 25);
    check.that(charset.nranges(m) == 2 && charset.end(m, 0) == 25, "charset: touching ranges merge");
    charset.add_range(m, 22, 35);
    check.that(charset.nranges(m) == 1 && charset.lo(m, 0) == 10 && charset.end(m, 0) == 40, "charset: an overlap joins ranges");
    charset.remove_range(m, 15, 18);
    check.that(charset.nranges(m) == 2 && !charset.contains(m, 15) && !charset.contains(m, 17) && charset.contains(m, 18), "charset: removal splits a range");
    charset.add_range(m, 5, 6);
    check.that(charset.lo(m, 0) == 5 && charset.nranges(m) == 3, "charset: a range inserted first");
    charset.add_range(m, 0x10fff0, 0x200000);
    check.that(charset.end(m, charset.nranges(m) - 1) == 0x110000, "charset: ranges end at U+10FFFF");
    u64 inv = charset.copy(m, true);
    charset.invert(inv);
    check.that(charset.contains(inv, 0) && !charset.contains(inv, 5) && charset.contains(inv, 6) && !charset.contains(inv, 0x10ffff), "charset: inversion");
    charset.invert(inv);
    check.that(object.equal(inv, m), "charset: inverting twice gives the set back");
    u64 big = charset.make(true);
    charset.add_range(big, 0, 100);
    u64 small = charset.make(true);
    charset.add_range(small, 12, 14);
    charset.add_range(small, 50, 51);
    check.that(charset.superset(big, small) && !charset.superset(small, big) && !charset.superset(m, small), "charset: superset");
    u64 over = charset.make(true);
    charset.add_range(over, 30, 45);
    check.that(!charset.superset(m, over), "charset: no superset when a range runs past the end of one");
    charset.intersect_with(big, m);
    check.that(charset.nranges(big) == 3 && charset.lo(big, 1) == 10 && charset.end(big, 2) == 40, "charset: intersection");
    charset.union_with(small, m);
    check.that(charset.superset(small, m), "charset: union");
    check.that(charset.has_plane(m, 16) && !charset.has_plane(m, 1) && charset.has_plane(m, 0), "charset: planes with members");

    // The bitmap: 8192 bytes plus 8193 per other plane, and back.
    u64 bm = charset.bitmap(m);
    check.that(cfdata.length(bm) == 8192 + 8193, "charset: bitmap of planes 0 and 16");
    check.that(base.load8(cfdata.bytes(bm) + 8192) == 16, "charset: ... the plane byte");
    check.that((base.load8(cfdata.bytes(bm) + 1) & 0x04) != 0, "charset: ... bit of U+000A");
    u64 back = charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, bm);
    check.that(back != 0 && object.equal(back, m), "charset: the bitmap gives the set back");
    u8[3] three = {1, 2, 3};
    u64 short_data = cfdata.quasar_CFDataCreate(0, u64(addr(&three[0])), 3);
    check.that(charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, short_data) == 0, "charset: a bitmap of 3 bytes is refused");
    u64 plane0 = cfdata.quasar_CFDataCreateMutableCopy(0, 0, bm);
    base.store8(cfdata.bytes(plane0) + 8192, 0);
    check.that(charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, plane0) == 0, "charset: a later block for plane 0 is refused");
    base.store8(cfdata.bytes(plane0) + 8192, 17);
    check.that(charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, plane0) == 0, "charset: plane 17 is refused");
    check.that(base.release(plane0) && base.release(over), "charset: freed (0)");

    // Strings: a surrogate pair is one code point; a lone surrogate is itself.
    u16[4] units = {0x61, 0xd83d, 0xde00, 0xd800};
    u64 str = string.quasar_CFStringCreateWithCharacters(0, u64(addr(&units[0])), 4);
    u64 fs = charset.quasar_CFCharacterSetCreateWithCharactersInString(0, str);
    check.that(charset.contains(fs, 0x61) && charset.contains(fs, 0x1f600) && charset.contains(fs, 0xd800) && !charset.contains(fs, 0xd83d), "charset: from a string with a surrogate pair");
    check.that(base.release(fs) && base.release(str) && base.release(short_data) && base.release(back) && base.release(bm), "charset: freed (1)");
    check.that(base.release(big) && base.release(small) && base.release(inv) && base.release(m), "charset: freed (2)");
}

bool text_is(u64 s, str want) {
    u64 w = string.from_str(want);
    bool r = object.equal(s, w);
    object.release(w);
    return r;
}

void test_errors() {
    u64 dom = string.from_str("QuasarTest");
    u64 e = error.quasar_CFErrorCreate(0, dom, 42, 0);
    check.that(base.type_of(e) == error.TYPE && error.quasar_CFErrorGetCode(e) == 42, "error: type and code");
    check.that(object.equal(error.quasar_CFErrorGetDomain(e), dom), "error: domain");
    u64 d = error.quasar_CFErrorCopyDescription(e);
    check.that(text_is(d, "The operation couldn’t be completed. (QuasarTest error 42.)"), "error: description from domain and code");
    object.release(d);
    check.that(error.quasar_CFErrorCopyFailureReason(e) == 0, "error: no failure reason");
    u64 info = error.quasar_CFErrorCopyUserInfo(e);
    check.that(dictionary.count(info) == 0, "error: empty user info");
    object.release(info);
    u64 neg = error.quasar_CFErrorCreate(0, dom, -7, 0);
    u64 nd = error.quasar_CFErrorCopyDescription(neg);
    check.that(text_is(nd, "The operation couldn’t be completed. (QuasarTest error -7.)"), "error: a negative code");
    object.release(nd);

    u64[2] ks = {error.constant(error.LOCALIZED_FAILURE_REASON), error.constant(error.LOCALIZED_RECOVERY_SUGGESTION)};
    u64 why = string.from_str("the disk is full");
    u64 fix = string.from_str("free some space");
    u64[2] vs = {why, fix};
    u64 r = error.quasar_CFErrorCreateWithUserInfoKeysAndValues(0, dom, 3, u64(addr(&ks[0])), u64(addr(&vs[0])), 2);
    u64 rd = error.quasar_CFErrorCopyDescription(r);
    check.that(text_is(rd, "The operation couldn’t be completed. the disk is full"), "error: description from the failure reason");
    object.release(rd);
    u64 fr = error.quasar_CFErrorCopyFailureReason(r);
    u64 rs = error.quasar_CFErrorCopyRecoverySuggestion(r);
    check.that(fr == why && rs == fix, "error: failure reason and recovery suggestion");
    object.release(fr);
    object.release(rs);
    u64[1] lk = {error.constant(error.LOCALIZED_DESCRIPTION)};
    u64 said = string.from_str("Could not save.");
    u64[1] lv = {said};
    u64 l = error.quasar_CFErrorCreateWithUserInfoKeysAndValues(0, dom, 3, u64(addr(&lk[0])), u64(addr(&lv[0])), 1);
    u64 ld = error.quasar_CFErrorCopyDescription(l);
    check.that(text_is(ld, "Could not save."), "error: the localized description wins");
    object.release(ld);
    u64 e2 = error.quasar_CFErrorCreate(0, dom, 42, 0);
    check.that(object.equal(e, e2) && !object.equal(e, neg) && !object.equal(e, r), "error: equality by domain, code and user info");
    u64 e3 = error.quasar_CFErrorCreateWithUserInfoKeysAndValues(0, dom, 42, u64(addr(&lk[0])), u64(addr(&lv[0])), 1);
    check.that(!object.equal(e, e3), "error: same domain and code, other user info: not equal");
    object.release(e3);
    u64 desc = object.describe(r);
    check.that(string.length(desc) > 0 && string.at(desc, 0) == u16('E'), "error: CFCopyDescription");
    object.release(desc);
    check.that(text_is(error.constant(error.DOMAIN_POSIX), "NSPOSIXErrorDomain") && text_is(error.constant(error.LOCALIZED_DESCRIPTION), "NSLocalizedDescription"), "error: the constants' strings");
    check.that(base.load64(error.cell(error.DOMAIN_COCOA)) == error.constant(error.DOMAIN_COCOA), "error: data symbols hold the strings");
    object.release(e2);
    object.release(l);
    object.release(said);
    object.release(r);
    object.release(why);
    object.release(fix);
    object.release(neg);
    object.release(e);
    object.release(dom);
}

void test_uuids() {
    // RFC 9562's example of a version 4 UUID is not fixed; this is a value
    // in its 8-4-4-4-12 form.
    u64 s = string.from_str("f81d4fae-7dec-11d0-a765-00a0c91e6bf6");
    u64 u = uuid.quasar_CFUUIDCreateFromString(0, s);
    check.that(u != 0 && base.type_of(u) == uuid.TYPE, "uuid: parsed");
    u64 t = uuid.quasar_CFUUIDCreateString(0, u);
    check.that(text_is(t, "F81D4FAE-7DEC-11D0-A765-00A0C91E6BF6"), "uuid: written in uppercase");
    uuid.Bytes b = uuid.quasar_CFUUIDGetUUIDBytes(u);
    check.that((b.lo & 0xff) == 0xf8 && (b.hi >> 56) == 0xf6, "uuid: bytes in order");
    u64 again = uuid.quasar_CFUUIDCreateFromUUIDBytes(0, b);
    check.that(object.equal(u, again), "uuid: from its bytes");
    u64 w = uuid.quasar_CFUUIDCreateWithBytes(0, 0xf8, 0x1d, 0x4f, 0xae, 0x7d, 0xec, 0x11, 0xd0, 0xa7, 0x65, 0x00, 0xa0, 0xc9, 0x1e, 0x6b, 0xf6);
    check.that(object.equal(u, w) && object.hash(u) == object.hash(w), "uuid: from 16 arguments, equal and same hash");
    u64 c1 = uuid.quasar_CFUUIDGetConstantUUIDWithBytes(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
    u64 c2 = uuid.quasar_CFUUIDGetConstantUUIDWithBytes(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
    u64 c3 = uuid.quasar_CFUUIDGetConstantUUIDWithBytes(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 17);
    check.that(c1 == c2 && c1 != c3, "uuid: constants are shared per value");
    check.that(!base.release(c1), "uuid: constants are immortal");
    u64 r1 = uuid.quasar_CFUUIDCreate(0);
    u64 r2 = uuid.quasar_CFUUIDCreate(0);
    check.that(!object.equal(r1, r2), "uuid: two random UUIDs differ");
    check.that((base.load8(uuid.bytes(r1) + 6) >> 4) == 4 && (base.load8(uuid.bytes(r1) + 8) >> 6) == 2, "uuid: version 4, variant 10");
    // Refused strings.
    u64[5] bad = {string.from_str("f81d4fae7dec11d0a76500a0c91e6bf6"), string.from_str("f81d4fae-7dec-11d0-a765-00a0c91e6bfg"),
                  string.from_str("f81d4fae-7dec-11d0-a765_00a0c91e6bf6"), string.from_str("{f81d4fae-7dec-11d0-a765-00a0c91e6bf6}"),
                  string.from_str("")};
    bool none_parsed = true;
    for (usize i = 0; i < 5; i++) {
        if (uuid.quasar_CFUUIDCreateFromString(0, bad[i]) != 0) none_parsed = false;
        object.release(bad[i]);
    }
    check.that(none_parsed, "uuid: no dashes, a non-hex digit, a misplaced dash, braces and the empty string are refused");
    u64 d = object.describe(u);
    check.that(string.length(d) > 40, "uuid: CFCopyDescription");
    object.release(d);
    object.release(r1);
    object.release(r2);
    object.release(w);
    object.release(again);
    object.release(t);
    object.release(u);
    object.release(s);
}

void put32(u8[128]& f, usize at, u32 v) {
    (*f)[at] = u8(v >> 24);
    (*f)[at + 1] = u8((v >> 16) & 255);
    (*f)[at + 2] = u8((v >> 8) & 255);
    (*f)[at + 3] = u8(v & 255);
}

// Dates and time zones (F2a): the day arithmetic, the Julian calendar
// before 1582-10-15, descriptions, POSIX TZ rules and the rules refused.
void test_dates() {
    check.that(civil.days_from_civil(1970, 1, 1) == 0 && civil.days_from_civil(2001, 1, 1) * civil.DAY == civil.SINCE_1970,
               "civil: 1970 is day 0; 2001-01-01 is the reference date");
    check.that(civil.days_from_civil(2000, 3, 1) - civil.days_from_civil(2000, 2, 28) == 2, "civil: 2000 is a leap year");
    check.that(civil.days_from_civil(1900, 3, 1) - civil.days_from_civil(1900, 2, 28) == 1, "civil: 1900 is not");
    bool round = true;
    for (i64 z = -800000; z <= 800000; z += 997) {
        civil.Ymd c = civil.civil_from_days(z);
        if (civil.days_from_civil(c.year, c.month, c.day) != z) round = false;
        civil.Ymd h = civil.hybrid_from_days(z);
        if (civil.days_from_hybrid(h.year, h.month, h.day) != z) round = false;
    }
    check.that(round, "civil: Gregorian and hybrid dates round-trip");
    check.that(civil.floor_div(-1, 86400) == -1 && civil.floor_mod(-1, 7) == 6, "civil: division rounds down");
    check.that(civil.weekday(0) == 4 && civil.weekday(-1) == 3, "civil: 1970-01-01 was a Thursday");
    check.that(civil.day_of_year(civil.days_from_civil(2024, 12, 31)) == 366, "civil: day 366 of 2024");
    check.that(civil.days_from_civil(1582, 10, 15) == civil.CUTOVER, "hybrid: the cutover is 1582-10-15");
    civil.Ymd before = civil.hybrid_from_days(civil.CUTOVER - 1);
    check.that(before.year == 1582 && before.month == 10 && before.day == 4, "hybrid: the day before is 1582-10-04 (Julian)");
    check.that(civil.days_from_hybrid(1, 1, 1) * civil.DAY - civil.SINCE_1970 == i64(date.DISTANT_PAST), "hybrid: distantPast is 0001-01-01");
    check.that(civil.hybrid_leap(1500) && !civil.is_leap(1500) && !civil.hybrid_leap(1700), "hybrid: 1500 is a Julian leap year, 1700 is not");
    check.that(civil.unix_floor(-f64(civil.SINCE_1970) - 0.5) == -1 && civil.unix_floor(0.5) == civil.SINCE_1970, "civil: times round down");

    u64 d = date.describe_time(-978307201.0);
    u64 want = string.from_str("1969-12-31 23:59:59 +0000");
    check.that(string.equal(d, want), "date: description before 1970");
    object.release(d);
    object.release(want);

    // POSIX rules: US rules for 2024 (2024-03-10 and 2024-11-03 at 2:00 local).
    u64 n = string.from_str("rule");
    u64 z = timezone.from_rule_text(n, "EST5EDT,M3.2.0,M11.1.0");
    check.that(z != 0, "rule: EST5EDT,M3.2.0,M11.1.0");
    check.that(timezone.local_at(z, 1710053999).offset == -18000 && timezone.local_at(z, 1710054000).offset == -14400,
               "rule: daylight time starts at 07:00 UTC on 2024-03-10");
    check.that(timezone.local_at(z, 1730613599).dst && !timezone.local_at(z, 1730613600).dst, "rule: and ends at 06:00 UTC on 2024-11-03");
    optional<i64> next = timezone.next_transition(z, 1710054000);
    check.that(next is some && next.unwrap() == 1730613600, "rule: the next transition");
    object.release(z);
    u64 j = timezone.from_rule_text(n, "<+0330>-3:30<+0430>,J79/24,J263/24");
    check.that(j != 0 && timezone.local_at(j, 1700000000).offset == 12600, "rule: quoted names, minutes, Julian days, hour 24");
    if (j != 0) object.release(j);
    // The southern hemisphere: daylight time spans the new year.
    u64 lh = timezone.from_rule_text(n, "<+1030>-10:30<+11>-11,M10.1.0,M4.1.0");
    check.that(lh != 0 && timezone.local_at(lh, 1704067200).dst && !timezone.local_at(lh, 1719792000).dst,
               "rule: southern daylight time in January, not in July");
    if (lh != 0) object.release(lh);
    // Jn never counts February 29: J60 is March 1 in 2024 too.
    u64 jl = timezone.from_rule_text(n, "XST3XDT,J60/0,J300/0");
    check.that(jl != 0 && !timezone.local_at(jl, 1709261999).dst && timezone.local_at(jl, 1709262000).dst, "rule: J60 in a leap year");
    if (jl != 0) object.release(jl);
    u64 s = timezone.from_rule_text(n, "JST-9");
    check.that(s != 0 && timezone.local_at(s, 0).offset == 32400 && timezone.next_transition(s, 0).is_none(), "rule: no daylight time");
    if (s != 0) object.release(s);
    str[9] bad = {"", "E5", "EST", "EST5EDT,M13.1.0,M11.1.0", "EST5EDT,M3.6.0,M11.1.0", "EST5EDT,M3.2.7,M11.1.0",
                  "EST5EDT,M3.2.0", "EST25", "EST5EDT,J0,J100"};
    bool refused = true;
    for (usize i = 0; i < 9; i++) {
        u64 b = timezone.from_rule_text(n, bad[i]);
        if (b != 0) { refused = false; object.release(b); }
    }
    check.that(refused, "rule: short names, bad months, weeks and days, a missing end, offsets over 24 hours and J0 are refused");

    // A version 1 file made here: its first transition (at 1000) is real,
    // and the one at 2000 changes only the abbreviation.
    u8[128] f = {};
    usize k = 0;
    f[0] = u8('T'); f[1] = u8('Z'); f[2] = u8('i'); f[3] = u8('f');
    u32[6] counts = {0, 0, 0, 3, 3, 12};
    for (usize i = 0; i < 6; i++) put32(&mut f, 20 + i * 4, counts[i]);
    k = 44;
    u32[3] at = {1000, 2000, 3000};
    for (usize i = 0; i < 3; i++) { put32(&mut f, k, at[i]); k += 4; }
    f[k] = 1; f[k + 1] = 2; f[k + 2] = 0;
    k += 3;
    u32[3] offs = {3600, 7200, 7200};
    for (usize i = 0; i < 3; i++) {
        put32(&mut f, k, offs[i]);
        f[k + 4] = 0;
        f[k + 5] = u8(i * 4);
        k += 6;
    }
    str abbrs = "AAA\0BBB\0CCC\0";
    for (usize i = 0; i < 12; i++) { unsafe { f[k + i] = abbrs.as_ptr()[i]; } }
    k += 12;
    u64 fd = cfdata.quasar_CFDataCreate(0, u64(addr(&f[0])), i64(k));
    u64 fz = timezone.from_data(n, fd);
    check.that(fz != 0, "tzif: a hand-made version 1 file");
    if (fz != 0) {
        check.that(timezone.local_at(fz, 0).offset == 3600 && timezone.local_at(fz, 1000).offset == 7200,
                   "tzif: type 0 before the first transition");
        optional<i64> nx = timezone.next_transition(fz, 1500);
        check.that(nx is some && nx.unwrap() == 3000, "tzif: a transition that changes nothing is skipped");
        object.release(fz);
    }
    object.release(fd);
    object.release(n);

    check.that(timezone.safe_name("Europe/Berlin") && timezone.safe_name("Etc/GMT+5"), "zone names: relative paths");
    check.that(!timezone.safe_name("../etc/passwd") && !timezone.safe_name("/etc/localtime") && !timezone.safe_name("a/../b")
                   && !timezone.safe_name("") && !timezone.safe_name("a b"), "zone names: .., absolute paths, empty and spaces are refused");
}

// The calendar (F2b), in UTC and in a POSIX-rule zone.
f64 at_unix(i64 t) { return f64(t - civil.SINCE_1970); }

void test_calendar() {
    u64 n = string.from_str("UTC");
    u64 utc = timezone.from_rule_text(n, "UTC0");
    object.release(n);
    u64 c = calendar.make("gregorian", utc);
    check.that(c != 0 && calendar.first_weekday(c) == 1 && calendar.min_days(c) == 1, "calendar: gregorian, Sunday, 1 day");
    check.that(calendar.make("hebrew", utc) == 0, "calendar: unknown identifiers are refused");
    calendar.Parts p = calendar.decompose(c, at_unix(951782400));
    check.that(p.v[calendar.YEAR] == 2000 && p.v[calendar.MONTH] == 2 && p.v[calendar.DAY] == 29 && p.v[calendar.WEEKDAY] == 3 &&
                   p.v[calendar.DAY_OF_YEAR] == 60, "calendar: 2000-02-29 is a Tuesday, day 60");
    // Lenient composing: 2023-14-00 is 2024-01-31.
    calendar.Parts q = calendar.undefined_parts();
    q.v[calendar.YEAR] = 2023;
    q.v[calendar.MONTH] = 14;
    q.v[calendar.DAY] = 0;
    optional<f64> t = calendar.compose(c, &q);
    check.that(t is some && t.unwrap() == at_unix(1706659200), "calendar: month 14, day 0");
    q.v[calendar.YEAR] = 100000000000;
    check.that(calendar.compose(c, &q).is_none(), "calendar: a huge year is refused");
    // Month ends.
    calendar.Parts d = calendar.zero_parts();
    d.v[calendar.MONTH] = 1;
    check.that(calendar.add(c, at_unix(1706659200), &d) == at_unix(1709164800), "calendar: January 31 + 1 month = February 29");
    d.v[calendar.MONTH] = 0;
    d.v[calendar.YEAR] = 1;
    check.that(calendar.add(c, at_unix(1709164800), &d) == at_unix(1740700800), "calendar: February 29 + 1 year = February 28");
    // Differences.
    calendar.Parts x = calendar.difference(c, at_unix(1706659200), at_unix(1709251200),
                                           calendar.unit_of(calendar.MONTH) | calendar.unit_of(calendar.DAY));
    check.that(x.v[calendar.MONTH] == 1 && x.v[calendar.DAY] == 1, "calendar: January 31 to March 1 is 1 month 1 day");
    calendar.Parts y = calendar.difference(c, at_unix(1709251200), at_unix(1706659200), calendar.unit_of(calendar.DAY));
    check.that(y.v[calendar.DAY] == -30, "calendar: backwards differences are negative");
    // Ranges and ordinality.
    calendar.Span r = calendar.range(c, calendar.unit_of(calendar.DAY), calendar.unit_of(calendar.MONTH), at_unix(-2206310400));
    check.that(r.loc == 1 && r.len == 28, "calendar: February 1900 has 28 days");
    check.that(calendar.range(c, calendar.unit_of(calendar.YEAR), calendar.unit_of(calendar.DAY), 0.0).len == 0, "calendar: unsupported ranges");
    check.that(calendar.ordinality(c, calendar.unit_of(calendar.DAY), calendar.unit_of(calendar.YEAR), at_unix(1735603200)) == 366,
               "calendar: December 31 2024 is day 366");
    // Weeks: ISO 8601 and US.
    u64 iso = calendar.make("iso8601", utc);
    calendar.Parts w = calendar.decompose(iso, at_unix(1609459200));
    check.that(w.v[calendar.WEEK_OF_YEAR] == 53 && w.v[calendar.YEAR_FOR_WEEK] == 2020, "calendar: 2021-01-01 is ISO week 53 of 2020");
    calendar.Parts us = calendar.decompose(c, at_unix(1609459200));
    check.that(us.v[calendar.WEEK_OF_YEAR] == 1 && us.v[calendar.YEAR_FOR_WEEK] == 2021, "calendar: and US week 1 of 2021");
    check.that(calendar.ordinality(iso, calendar.unit_of(calendar.DAY), calendar.unit_of(calendar.WEEK_OF_YEAR), at_unix(1735603200)) == 2,
               "calendar: a Tuesday is day 2 of an ISO week");
    check.that(!calendar.set_first_weekday(c, 0) && !calendar.set_first_weekday(c, 8) && !calendar.set_min_days(c, 0) &&
                   calendar.set_first_weekday(c, 2) && calendar.first_weekday(c) == 2, "calendar: weekdays outside 1-7 are refused");
    // A rule zone: skipped and repeated local times.
    u64 rn = string.from_str("rule");
    u64 ny = timezone.from_rule_text(rn, "EST5EDT,M3.2.0,M11.1.0");
    object.release(rn);
    check.that(calendar.to_utc(ny, 1710037800, none) == 1710055800, "calendar: 02:30 skipped gives 03:30 EDT");
    check.that(calendar.to_utc(ny, 1730597400, none) == 1730611800, "calendar: 01:30 repeated gives the first (EDT)");
    check.that(calendar.to_utc(ny, 1730597400, some(-18000)) == 1730615400, "calendar: or the preferred offset (EST)");
    object.release(ny);
    object.release(iso);
    object.release(c);
    object.release(utc);
}

// Canonical form of t (sep "_" or "-"), or "" when refused.
bool canon_is(str<'static> t, u8 sep, str want) {
    u64 c = locale.canonical_text(t, sep);
    if (c == 0) return want.len == 0;
    bool ok = text_is(c, want);
    object.release(c);
    return ok;
}

void test_locale() {
    check.that(canon_is("EN-us", u8('_'), "en_US") && canon_is("zh-hant-tw", u8('_'), "zh_Hant_TW") &&
                   canon_is("es_419", u8('_'), "es_419") && canon_is("en_US", u8('-'), "en-US"),
               "locale: case and separators are canonical");
    check.that(canon_is("sr-latn-rs@CALENDAR=gregorian", u8('_'), "sr_Latn_RS@calendar=gregorian"), "locale: keyword names are lower case");
    check.that(canon_is("sr_RS@calendar=gregorian", u8('-'), "sr-RS"), "locale: language identifiers drop keywords");
    check.that(canon_is("en__posix", u8('_'), "en__POSIX") && canon_is("root", u8('_'), "root"), "locale: variants with no region");
    str<'static>[10] bad = {"", "e", "english", "1x", "en_", "_US", "en__", "en US", "en@a=b c", "en_US_x!"};
    bool refused = true;
    for (usize i = 0; i < 10; i++) {
        if (locale.canonical_text(bad[i], u8('_')) != 0) refused = false;
    }
    check.that(refused, "locale: malformed identifiers are refused");
    optional<locale.Parts> p = locale.split("zh_Hant_TW_x1@collation=stroke");
    check.that(p is some && base.same(p.unwrap().language, "zh") && base.same(p.unwrap().script, "Hant") && base.same(p.unwrap().region, "TW") &&
                   base.same(p.unwrap().variant, "x1") && base.same(p.unwrap().keywords, "collation=stroke"),
               "locale: the parts of an identifier");
    optional<locale.Parts> n = locale.split("de_276");
    check.that(n is some && base.same(n.unwrap().region, "276") && base.same(n.unwrap().script, ""), "locale: numeric regions");
    u64 us = locale.make_owned(string.from_str("en_US"));
    u64 de = locale.make_owned(string.from_str("de_DE"));
    check.that(!locale.metric(us) && locale.metric(de), "locale: the US does not use the metric system");
    check.that(text_is(locale.value(de, locale.K_COUNTRY), "DE") && text_is(locale.value(de, locale.K_LANGUAGE), "de") &&
                   locale.value(de, locale.K_SCRIPT) == 0 && locale.value(de, locale.K_VARIANT) == 0,
               "locale: language, country, no script or variant");
    u64 other = string.from_str("x");
    check.that(locale.key_index(locale.key(locale.K_COUNTRY)) == locale.K_COUNTRY && locale.key_index(other) == locale.KEYS,
               "locale: key lookup");
    object.release(other);
    object.release(us);
    object.release(de);
}

// The absolute string of ref resolved against base_text.
bool resolves(u64 b, str<'static> ref, str want) {
    u64 u = url.from_text(ref, b);
    if (u == 0) return false;
    buf.Buf o = buf.make();
    url.absolute_into(u, &mut o);
    bool ok = base.same(buf.view(&o), want);
    buf.release(&mut o);
    object.release(u);
    return ok;
}

void test_url() {
    u64 b = url.from_text("http://a/b/c/d;p?q", 0);
    check.that(b != 0, "url: the RFC 3986 base parses");
    // RFC 3986 §5.4.1, normal examples.
    str<'static>[23] nref = {"g:h", "g", "./g", "g/", "/g", "//g", "?y", "g?y", "#s", "g#s", "g?y#s", ";x", "g;x", "g;x?y#s", "", ".",
                             "./", "..", "../", "../g", "../..", "../../", "../../g"};
    str<'static>[23] nwant = {"g:h", "http://a/b/c/g", "http://a/b/c/g", "http://a/b/c/g/", "http://a/g", "http://g", "http://a/b/c/d;p?y",
                              "http://a/b/c/g?y", "http://a/b/c/d;p?q#s", "http://a/b/c/g#s", "http://a/b/c/g?y#s", "http://a/b/c/;x",
                              "http://a/b/c/g;x", "http://a/b/c/g;x?y#s", "http://a/b/c/d;p?q", "http://a/b/c/", "http://a/b/c/",
                              "http://a/b/", "http://a/b/", "http://a/b/g", "http://a/", "http://a/", "http://a/g"};
    u32 bad = 0;
    for (usize i = 0; i < 23; i++) {
        if (!resolves(b, nref[i], nwant[i])) bad++;
    }
    check.that(bad == 0, "url: RFC 3986 §5.4.1 normal examples");
    // §5.2.3: a base with an authority and an empty path merges as "/".
    u64 bare = url.from_text("http://h", 0);
    check.that(resolves(bare, "g", "http://h/g") && resolves(bare, "./x/../y", "http://h/y"), "url: merging with an empty base path");
    object.release(bare);
    // Percent-encoding: a surrogate pair is one scalar; an unpaired one is refused.
    u16[3] pair = {0x61, 0xd83d, 0xde00};
    u64 ps = 0;
    unsafe { ps = string.from_units(u64(addr(&pair[0])), 3); }
    u64 pe = url.encode_allowed(ps, url.url_set(url.SET_PATH));
    buf.Buf pb = buf.make();
    if (pe != 0) string.utf8(pe, &mut pb);
    check.that(pe != 0 && base.same(buf.view(&pb), "a%F0%9F%98%80"), "url: a surrogate pair encodes as one scalar");
    buf.release(&mut pb);
    if (pe != 0) object.release(pe);
    object.release(ps);
    u64 lone = 0;
    unsafe { lone = string.from_units(u64(addr(&pair[0])), 2); }
    check.that(url.encode_allowed(lone, url.url_set(url.SET_PATH)) == 0, "url: an unpaired surrogate is not encoded");
    object.release(lone);
    // CFURL equality: the strings and the bases (none equals only none).
    u64 rel = url.from_text("g", b);
    u64 alone = url.from_text("g", 0);
    u64 rel2 = url.from_text("g", b);
    check.that(!object.equal(rel, alone) && !object.equal(alone, rel) && object.equal(rel, rel2), "url: equality compares the bases");
    object.release(rel);
    object.release(alone);
    object.release(rel2);
    // §5.4.2, abnormal examples.
    str<'static>[19] aref = {"../../../g", "../../../../g", "/./g", "/../g", "g.", ".g", "g..", "..g", "./../g", "./g/.", "g/./h", "g/../h",
                             "g;x=1/./y", "g;x=1/../y", "g?y/./x", "g?y/../x", "g#s/./x", "g#s/../x", "http:g"};
    str<'static>[19] awant = {"http://a/g", "http://a/g", "http://a/g", "http://a/g", "http://a/b/c/g.", "http://a/b/c/.g", "http://a/b/c/g..",
                              "http://a/b/c/..g", "http://a/b/g", "http://a/b/c/g/", "http://a/b/c/g/h", "http://a/b/c/h", "http://a/b/c/g;x=1/y",
                              "http://a/b/c/y", "http://a/b/c/g?y/./x", "http://a/b/c/g?y/../x", "http://a/b/c/g#s/./x", "http://a/b/c/g#s/../x",
                              "http:g"};
    bad = 0;
    for (usize i = 0; i < 19; i++) {
        if (!resolves(b, aref[i], awant[i])) bad++;
    }
    check.that(bad == 0, "url: RFC 3986 §5.4.2 abnormal examples");
    object.release(b);
    // Refused references.
    str<'static>[10] refused = {"http://a b", "%zz", "a%2", "1http:x", ":x", "http://[::1", "http://h:8a/", "a]b", "x#y#z", "a:b/c:d e"};
    bool all = true;
    for (usize i = 0; i < 10; i++) {
        if (url.parse(refused[i]).is_some()) all = false;
    }
    check.that(all, "url: malformed references are refused");
    check.that(url.parse("a:b").is_some() && url.parse("").is_some() && url.parse("x/y:z").is_some(), "url: odd but valid references");
    // Parts.
    u64 u = url.from_text("http://us%20er:pw@[::1]:8080/p/a%20b/?q=1#f", 0);
    check.that(u != 0 && text_is(url.part(u, url.P_HOST, true), "::1") && url.port(u) == 8080 &&
                   text_is(url.part(u, url.P_USER, true), "us er") && text_is(url.part(u, url.P_PASSWORD, true), "pw") &&
                   text_is(url.part(u, url.P_PATH, true), "/p/a b") && text_is(url.part(u, url.P_QUERY, true), "q=1") &&
                   text_is(url.part(u, url.P_FRAGMENT, true), "f") && url.has_directory_path(u),
               "url: the parts of a URL, decoded where NSURL decodes them");
    object.release(u);
    u64 bad_utf8 = url.from_text("http://h/%FF", 0);
    check.that(bad_utf8 != 0 && url.part(bad_utf8, url.P_PATH, true) == 0, "url: a path that is not UTF-8 once decoded has no path string");
    object.release(bad_utf8);
    // File URLs.
    u64 f = url.file_url("/tmp/a b/c#d", 0);
    buf.Buf o = buf.make();
    url.absolute_into(f, &mut o);
    check.that(base.same(buf.view(&o), "file:///tmp/a%20b/c%23d"), "url: file URLs escape what a path may not hold");
    buf.release(&mut o);
    buf.Buf fp = buf.make();
    check.that(url.file_path_into(f, &mut fp) && base.same(buf.view(&fp), "/tmp/a b/c#d"), "url: and give the path back");
    buf.release(&mut fp);
    object.release(f);
    u64 d = url.file_url("/", -1);
    check.that(d != 0 && url.has_directory_path(d), "url: the root is a directory");
    object.release(d);
}


slice<const u8> bytes_of(str<'static> t) { unsafe { return slice_from_raw(t.as_ptr(), t.len); } }
// The value for key in CF dictionary d.
u64 get(u64 d, str<'static> key) {
    u64 k = string.from_str(key);
    u64 v = dictionary.quasar_CFDictionaryGetValue(d, k);
    object.release(k);
    return v;
}
bool utf8_is(u64 s, str want) {
    if (s == 0 || !string.is_string(s)) return false;
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    bool r = base.same(buf.view(&b), want);
    buf.release(&mut b);
    return r;
}
bool refused(str<'static> t) {
    plist.Doc d = plist.read_xml(bytes_of(t));
    return !d.ok && d.error.len > 0;
}

void test_plist() {
    str<'static> doc = "\xef\xbb\xbf<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<!-- a comment -->\n<plist version=\"1.0\">\n<dict>\n  <key>Name</key><string>a &lt;b&gt; &amp; &quot;c&quot; &apos;d&apos; &#65;&#x42;&#233;&#x1F600;</string>\n  <key>Cdata</key><string><![CDATA[x<y>&z]]> tail</string>\n  <key>Int</key><integer> -42 </integer>\n  <key>Hex</key><integer>0x1F</integer>\n  <key>Max</key><integer>9223372036854775807</integer>\n  <key>Min</key><integer>-9223372036854775808</integer>\n  <key>Big</key><integer>18446744073709551615</integer>\n  <key>Real</key><real>-2.5e3</real>\n  <key>Inf</key><real>-inf</real>\n  <key>T</key><true/>\n  <key>F</key><false></false>\n  <key>Epoch</key><date>2001-01-01T00:00:00Z</date>\n  <key>Unix</key><date>1970-01-01T00:00:00Z</date>\n  <key>Leap</key><date>2024-02-29T12:30:45Z</date>\n  <key>Blob</key><data>\n  aGVs\n  bG8=\n  </data>\n  <key>List</key><array><string>one</string><integer>2</integer><array/><dict/></array>\n  <key>Empty</key><string/>\n  <key>Dup</key><string>first</string>\n  <key>Dup</key><string>second</string>\n  <key/><string>empty key</string>\n</dict>\n</plist>\n";
    plist.Doc d = plist.read_xml(bytes_of(doc));
    check.that(d.ok, "plist: a document with every type reads");
    check.that(plist.kind(&d, d.root) == plist.T_DICT && plist.count(&d, d.root) == 20, "plist: the top dictionary has 20 pairs");
    str<'static> why = "";
    usize at = 0;
    u64 v = cfplist.from_xml(bytes_of(doc), &mut why, &mut at);
    check.that(v != 0 && base.type_of(v) == base.TYPE_DICTIONARY && dictionary.count(v) == 19, "plist: as CF, a repeated key keeps one entry");
    check.that(utf8_is(get(v, "Name"), "a <b> & \"c\" 'd' AB\xc3\xa9\xf0\x9f\x98\x80"), "plist: entities and character references");
    check.that(utf8_is(get(v, "Cdata"), "x<y>&z tail"), "plist: CDATA");
    check.that(number.int_value(get(v, "Int")) == -42 && number.int_value(get(v, "Hex")) == 31, "plist: integers with spaces, signs and hex");
    check.that(number.int_value(get(v, "Max")) == 9223372036854775807 && number.int_value(get(v, "Min")) == -9223372036854775807 - 1,
               "plist: the 64-bit limits");
    check.that(number.is_float(get(v, "Big")) && number.float_value(get(v, "Big")) > 1.8e19, "plist: an unsigned value above i64 as a double");
    check.that(number.float_value(get(v, "Real")) == -2500.0 && number.float_value(get(v, "Inf")) < -1.0e308, "plist: reals");
    check.that(get(v, "T") == number.true_obj() && get(v, "F") == number.false_obj(), "plist: booleans");
    check.that(date.time(get(v, "Epoch")) == 0.0 && date.time(get(v, "Unix")) == -978307200.0 &&
               date.time(get(v, "Leap")) == 730902645.0, "plist: dates");
    u64 blob = get(v, "Blob");
    check.that(cfdata.length(blob) == 5 && base.load8(cfdata.bytes(blob)) == u8('h') && base.load8(cfdata.bytes(blob) + 4) == u8('o'),
               "plist: base64 data with line breaks");
    u64 list = get(v, "List");
    check.that(array.count(list) == 4 && utf8_is(array.value(list, 0), "one") && array.count(array.value(list, 2)) == 0 &&
               dictionary.count(array.value(list, 3)) == 0, "plist: arrays and empty containers");
    check.that(utf8_is(get(v, "Empty"), "") && utf8_is(get(v, "Dup"), "second") && utf8_is(get(v, ""), "empty key"),
               "plist: empty strings, the last of a repeated key, an empty key");
    if (v != 0) object.release(v);

    // A plain top-level value.
    plist.Doc one = plist.read_xml(bytes_of("<plist><integer>7</integer></plist>"));
    check.that(one.ok && plist.kind(&one, one.root) == plist.T_INTEGER && plist.integer(&one, one.root) == 7, "plist: a top-level integer");

    // Malformed and hostile documents are refused with a reason.
    str<'static>[34] bad = {
        "", "<dict></dict>", "bplist00", "<plist></plist>", "<plist><dict></plist>", "<plist><string>x</plist>",
        "<plist><string>a</string></plist> trailing", "<plist><dict><string>v</string></dict></plist>",
        "<plist><dict><key>k</key></dict></plist>", "<plist><dict><key>k</key><key>j</key></dict></plist>",
        "<plist><array><key>k</key></array></plist>", "<plist><integer>12x</integer></plist>", "<plist><integer></integer></plist>",
        "<plist><integer>18446744073709551616</integer></plist>", "<plist><integer>-9223372036854775809</integer></plist>",
        "<plist><real>1.2.3</real></plist>", "<plist><real>e5</real></plist>", "<plist><date>2001-02-29T00:00:00Z</date></plist>",
        "<plist><date>2001-01-01 00:00:00</date></plist>", "<plist><data>a$==</data></plist>", "<plist><data>aGVsbG8=x</data></plist>",
        "<plist><string>&bogus;</string></plist>", "<plist><string>&#0;</string></plist>", "<plist><string>&#xD800;</string></plist>",
        "<plist><string>&#x110000;</string></plist>", "<plist><string>a & b</string></plist>", "<plist><unknown/></plist>",
        "<plist><string><![CDATA[x</string></plist>", "<!DOCTYPE x [<!ENTITY e \"y\">]><plist><string>&e;</string></plist>",
        "<plist><!-- open <string/></plist>", "<plist><string>a</strin></plist>", "<plist><true>x</true></plist>",
        "<plist><data>a</data></plist>", "<plist><string>a</strinG></plist>"};
    u32 accepted = 0;
    for (usize i = 0; i < 34; i++) {
        if (!refused(bad[i])) accepted++;
    }
    check.that(accepted == 0, "plist: 34 malformed documents are refused");
    plist.Doc located = plist.read_xml(bytes_of("<plist>\n<dict>\n<key>k</key>\n<integer>z</integer>\n</dict></plist>"));
    check.that(!located.ok && located.error_at == 28 && base.same(located.error, "a malformed <integer>"), "plist: the error names the place");

    // Nesting: 200 levels read, 300 are refused (no unbounded recursion).
    buf.Buf deep = buf.make();
    buf.text(&mut deep, "<plist>");
    for (u32 i = 0; i < 200; i++) buf.text(&mut deep, "<array>");
    for (u32 i = 0; i < 200; i++) buf.text(&mut deep, "</array>");
    buf.text(&mut deep, "</plist>");
    plist.Doc ok200 = plist.read_xml(bytes_of(buf.view(&deep)));
    deep.len = 0;
    buf.text(&mut deep, "<plist>");
    for (u32 i = 0; i < 300; i++) buf.text(&mut deep, "<array>");
    for (u32 i = 0; i < 300; i++) buf.text(&mut deep, "</array>");
    buf.text(&mut deep, "</plist>");
    plist.Doc bad300 = plist.read_xml(bytes_of(buf.view(&deep)));
    check.that(ok200.ok && !bad300.ok && base.same(bad300.error, "nesting deeper than 256"), "plist: nesting is limited to 256");
    buf.release(&mut deep);

    // Strings must be UTF-8 for CF.
    u64 latin = cfplist.from_xml(bytes_of("<plist><string>\xe9</string></plist>"), &mut why, &mut at);
    check.that(latin == 0 && base.same(why, "a string that is not UTF-8"), "plist: a string that is not UTF-8 gives no object");
}

i32 main() {
    test_tables();
    test_numbers();
    test_strings();
    test_text();
    test_dictionary();
    test_sets();
    test_charsets();
    test_errors();
    test_uuids();
    test_dates();
    test_calendar();
    test_locale();
    test_url();
    test_plist();
    return check.finish("test_frameworks");
}
