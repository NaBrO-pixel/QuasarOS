// emulator.objc.flocale: NSLocale (docs/FOUNDATION.md F2c, FD-6), toll-free
// bridged with CFLocale (libraries/cf/locale.nc, which has the rules):
// __NSCFLocale is CFLocale's class slot. Locales keep any identifier; their
// data is en_US_POSIX's.
@mode(controlled) module emulator.objc.flocale;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.locale;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.fbase;
import emulator.objc.nsobject;

void need_string(u64 s, str what) {
    if (s == 0 || !string.is_string(s)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** ");
        buf.text(&mut b, what);
        buf.text(&mut b, s == 0 ? ": nil argument" : ": the argument is not a string");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

extern "C" u64 quasar_NSLocale_current(u64 c, u64 cmd) { return fbase.ar(locale.make_current()); }
extern "C" u64 quasar_NSLocale_system(u64 c, u64 cmd) { return locale.quasar_CFLocaleGetSystem(); }
// An identifier that is not one gives a locale keeping the string as
// given, with no language, script, region or variant (macOS accepts any
// string); nil raises.
u64 make_for(u64 id, str what) {
    need_string(id, what);
    u64 l = locale.quasar_CFLocaleCreate(0, id);
    if (l != 0) return l;
    return locale.make_owned(string.quasar_CFStringCreateCopy(0, id));
}
extern "C" u64 quasar_NSLocale_withIdentifier(u64 c, u64 cmd, u64 id) {
    return fbase.ar(make_for(id, "+[NSLocale localeWithLocaleIdentifier:]"));
}
extern "C" u64 quasar_NSLocale_initWithIdentifier(u64 o, u64 cmd, u64 id) {
    fbase.drop(o);
    return make_for(id, "-[NSLocale initWithLocaleIdentifier:]");
}
extern "C" u64 quasar_NSLocale_identifier(u64 l, u64 cmd) { return locale.identifier(l); }
extern "C" u64 quasar_NSLocale_objectForKey(u64 l, u64 cmd, u64 k) { return locale.quasar_CFLocaleGetValue(l, k); }
extern "C" u64 quasar_NSLocale_languageCode(u64 l, u64 cmd) { return locale.value(l, locale.K_LANGUAGE); }
extern "C" u64 quasar_NSLocale_countryCode(u64 l, u64 cmd) { return locale.value(l, locale.K_COUNTRY); }
extern "C" u64 quasar_NSLocale_scriptCode(u64 l, u64 cmd) { return locale.value(l, locale.K_SCRIPT); }
extern "C" u64 quasar_NSLocale_variantCode(u64 l, u64 cmd) { return locale.value(l, locale.K_VARIANT); }
extern "C" u64 quasar_NSLocale_calendarIdentifier(u64 l, u64 cmd) { return locale.value(l, locale.K_CALENDAR_ID); }
extern "C" u64 quasar_NSLocale_calendar(u64 l, u64 cmd) { return locale.value(l, locale.K_CALENDAR); }
extern "C" u64 quasar_NSLocale_decimalSeparator(u64 l, u64 cmd) { return locale.value(l, locale.K_DECIMAL); }
extern "C" u64 quasar_NSLocale_groupingSeparator(u64 l, u64 cmd) { return locale.value(l, locale.K_GROUPING); }
extern "C" u8 quasar_NSLocale_usesMetricSystem(u64 l, u64 cmd) { return locale.metric(l) ? 1 : 0; }
extern "C" u64 quasar_NSLocale_quoteBegin(u64 l, u64 cmd) { return locale.value(l, locale.K_QUOTE_BEGIN); }
extern "C" u64 quasar_NSLocale_quoteEnd(u64 l, u64 cmd) { return locale.value(l, locale.K_QUOTE_END); }
extern "C" u64 quasar_NSLocale_altQuoteBegin(u64 l, u64 cmd) { return locale.value(l, locale.K_ALT_QUOTE_BEGIN); }
extern "C" u64 quasar_NSLocale_altQuoteEnd(u64 l, u64 cmd) { return locale.value(l, locale.K_ALT_QUOTE_END); }
extern "C" u64 quasar_NSLocale_available(u64 c, u64 cmd) { return fbase.ar(locale.quasar_CFLocaleCopyAvailableLocaleIdentifiers()); }
extern "C" u64 quasar_NSLocale_preferredLanguages(u64 c, u64 cmd) { return fbase.ar(locale.quasar_CFLocaleCopyPreferredLanguages()); }
// Strings that are not identifiers come back unchanged.
extern "C" u64 quasar_NSLocale_canonicalLocale(u64 c, u64 cmd, u64 s) {
    need_string(s, "+[NSLocale canonicalLocaleIdentifierFromString:]");
    u64 r = locale.canonical(s, u8('_'));
    return r != 0 ? fbase.ar(r) : s;
}
extern "C" u64 quasar_NSLocale_canonicalLanguage(u64 c, u64 cmd, u64 s) {
    need_string(s, "+[NSLocale canonicalLanguageIdentifierFromString:]");
    u64 r = locale.canonical(s, u8('-'));
    return r != 0 ? fbase.ar(r) : s;
}
extern "C" u64 quasar_NSLocale_components(u64 c, u64 cmd, u64 s) {
    need_string(s, "+[NSLocale componentsFromLocaleIdentifier:]");
    return fbase.ar(locale.quasar_CFLocaleCreateComponentsFromLocaleIdentifier(0, s));
}
extern "C" u64 quasar_NSLocale_fromComponents(u64 c, u64 cmd, u64 d) {
    if (d == 0 || base.type_of(d) != base.TYPE_DICTIONARY) {
        fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSLocale localeIdentifierFromComponents:]: the argument is not a dictionary");
    }
    u64 r = locale.quasar_CFLocaleCreateLocaleIdentifierFromComponents(0, d);
    return r == 0 ? 0 : fbase.ar(r);
}
// NSLocaleLanguageDirection: 0 unknown, 1 left to right, 2 right to left.
extern "C" u64 quasar_NSLocale_characterDirection(u64 c, u64 cmd, u64 s) {
    need_string(s, "+[NSLocale characterDirectionForLanguage:]");
    return u64(locale.quasar_CFLocaleGetLanguageCharacterDirection(s));
}
extern "C" u8 quasar_NSLocale_isEqual(u64 l, u64 cmd, u64 o) { return locale.is_locale(o) && object.equal(l, o) ? 1 : 0; }
extern "C" u64 quasar_NSLocale_hash(u64 l, u64 cmd) { return locale.quasar_cf_locale_hash_op(l); }
extern "C" u64 quasar_NSLocale_copy(u64 l, u64 cmd) { return fbase.retain(l); }
extern "C" u64 quasar_NSLocale_copyWithZone(u64 l, u64 cmd, u64 z) { return fbase.retain(l); }

// ---- exports --------------------------------------------------------------------------------

// NSLocale's keys: the same cells as CFLocale's.
public constexpr u32 COUNT = 15;
public str<'static> name(u32 i) { return locale.ns_key_symbol(i); }
public u64 address(u32 i) { return locale.key_cell(i); }
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 nl = fbase.define("NSLocale", root, 0, 8);
    u64 cl = fbase.define("__NSCFLocale", nl, base.class_word(locale.TYPE), 8);
    fbase.set_cls(fbase.NSLOCALE, nl);
    fbase.set_cls(fbase.NSCFLOCALE, cl);
    fbase.bridged(cl);
    fbase.cm(nl, "currentLocale", "@16@0:8", base.fn_addr(quasar_NSLocale_current));
    fbase.cm(nl, "autoupdatingCurrentLocale", "@16@0:8", base.fn_addr(quasar_NSLocale_current));
    fbase.cm(nl, "systemLocale", "@16@0:8", base.fn_addr(quasar_NSLocale_system));
    fbase.cm(nl, "localeWithLocaleIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSLocale_withIdentifier));
    fbase.cm(nl, "availableLocaleIdentifiers", "@16@0:8", base.fn_addr(quasar_NSLocale_available));
    fbase.cm(nl, "preferredLanguages", "@16@0:8", base.fn_addr(quasar_NSLocale_preferredLanguages));
    fbase.cm(nl, "canonicalLocaleIdentifierFromString:", "@24@0:8@16", base.fn_addr(quasar_NSLocale_canonicalLocale));
    fbase.cm(nl, "canonicalLanguageIdentifierFromString:", "@24@0:8@16", base.fn_addr(quasar_NSLocale_canonicalLanguage));
    fbase.cm(nl, "componentsFromLocaleIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSLocale_components));
    fbase.cm(nl, "localeIdentifierFromComponents:", "@24@0:8@16", base.fn_addr(quasar_NSLocale_fromComponents));
    fbase.cm(nl, "characterDirectionForLanguage:", "Q24@0:8@16", base.fn_addr(quasar_NSLocale_characterDirection));
    fbase.im(nl, "initWithLocaleIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSLocale_initWithIdentifier));
    fbase.im(nl, "localeIdentifier", "@16@0:8", base.fn_addr(quasar_NSLocale_identifier));
    fbase.im(nl, "objectForKey:", "@24@0:8@16", base.fn_addr(quasar_NSLocale_objectForKey));
    fbase.im(nl, "languageCode", "@16@0:8", base.fn_addr(quasar_NSLocale_languageCode));
    fbase.im(nl, "countryCode", "@16@0:8", base.fn_addr(quasar_NSLocale_countryCode));
    fbase.im(nl, "regionCode", "@16@0:8", base.fn_addr(quasar_NSLocale_countryCode));
    fbase.im(nl, "scriptCode", "@16@0:8", base.fn_addr(quasar_NSLocale_scriptCode));
    fbase.im(nl, "variantCode", "@16@0:8", base.fn_addr(quasar_NSLocale_variantCode));
    fbase.im(nl, "calendarIdentifier", "@16@0:8", base.fn_addr(quasar_NSLocale_calendarIdentifier));
    fbase.im(nl, "calendar", "@16@0:8", base.fn_addr(quasar_NSLocale_calendar));
    fbase.im(nl, "decimalSeparator", "@16@0:8", base.fn_addr(quasar_NSLocale_decimalSeparator));
    fbase.im(nl, "groupingSeparator", "@16@0:8", base.fn_addr(quasar_NSLocale_groupingSeparator));
    fbase.im(nl, "usesMetricSystem", "c16@0:8", base.fn_addr(quasar_NSLocale_usesMetricSystem));
    fbase.im(nl, "quotationBeginDelimiter", "@16@0:8", base.fn_addr(quasar_NSLocale_quoteBegin));
    fbase.im(nl, "quotationEndDelimiter", "@16@0:8", base.fn_addr(quasar_NSLocale_quoteEnd));
    fbase.im(nl, "alternateQuotationBeginDelimiter", "@16@0:8", base.fn_addr(quasar_NSLocale_altQuoteBegin));
    fbase.im(nl, "alternateQuotationEndDelimiter", "@16@0:8", base.fn_addr(quasar_NSLocale_altQuoteEnd));
    fbase.im(nl, "copy", "@16@0:8", base.fn_addr(quasar_NSLocale_copy));
    fbase.im(nl, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSLocale_copyWithZone));
    fbase.im(cl, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSLocale_isEqual));
    fbase.im(cl, "hash", "Q16@0:8", base.fn_addr(quasar_NSLocale_hash));
}
