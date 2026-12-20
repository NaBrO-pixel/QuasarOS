// Unit tests of the framework subsets (docs/FRAMEWORKS.md): the symbol
// tables (every listed symbol resolves, in its own framework, with no
// duplicates; Foundation re-exports CoreFoundation; unknown names do
// not resolve), the data/function split used by the SDK's link stubs,
// and the CoreFoundation internals: numbers and their lossy conversions,
// string encodings and the encodings refused, comparison, search and
// hashing, retain counts, dictionaries, sets and bags.
@mode(controlled) module test_frameworks;
import emulator.libraries.frameworks;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.set;
import emulator.tests.support.check;

void test_tables() {
    frameworks.init();
    check.that(frameworks.symbol_count(frameworks.CORE_FOUNDATION) == 165, "CoreFoundation: 165 symbols");
    check.that(frameworks.symbol_count(frameworks.FOUNDATION) == 65, "Foundation: 65 symbols");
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
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_CFURLGetString").is_none(), "unimplemented: _CFURLGetString");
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
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSURL").is_none(), "unimplemented: NSURL");
    check.that(frameworks.is_data("_OBJC_CLASS_$_NSArray"), "data: a class object");
    check.that(frameworks.is_data("_NSRangeException"), "data: an exception name");
    check.that(frameworks.is_data("_OBJC_EHTYPE_$_NSException"), "data: NSException's @catch type (O6)");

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
    check.that(data > 0 && data < 30, "data: a handful of CoreFoundation symbols are variables");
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

i32 main() {
    test_tables();
    test_numbers();
    test_strings();
    test_dictionary();
    test_sets();
    return check.finish("test_frameworks");
}
