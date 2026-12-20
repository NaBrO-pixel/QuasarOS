// emulator.libraries.cf.locale: CFLocale (docs/FOUNDATION.md F2c, FD-6),
// written from Apple's documentation of CFLocale and NSLocale and the
// locale identifier syntax of Unicode TR35.
//
// FD-6: a locale has any identifier, but its data (separators, quotation
// marks, measurement system, calendar) is en_US_POSIX's, whatever the
// identifier; localized names are not available (OW-3).
// - Identifiers are canonicalized: "-" becomes "_", the language is lower
//   case, a script title case, a region upper case, variants upper case;
//   "@key=value" keywords are kept, keys in lower case. A string that does
//   not start with a 2-3 letter language (or is "root") is refused.
// - The current locale: the first of LC_ALL, LC_MESSAGES and LANG that is
//   set and not empty, without its ".codeset" and "@modifier"; "C",
//   "POSIX" and nothing give en_US_POSIX.
// - Preferred languages: LANGUAGE (a ":"-separated list) when set, else
//   the current locale's language and region, as language identifiers
//   ("de-DE"); "en" when there is none.
// - The system locale has the empty identifier.
// - usesMetricSystem follows the region (not metric: US, LR, MM) as the
//   documentation describes; everything else is en_US_POSIX's.
@mode(controlled) module emulator.libraries.cf.locale;
import core.ffi;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.calendar;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

extern "C" {
    c_char* getenv(const c_char* name);
}

public constexpr u64 TYPE = 30;
// isa, flags, +16 identifier, +24 its Gregorian calendar, +32 a CFArray
// of its language, script, region and variant ("" when absent): both made
// with the locale, so CFLocaleGetValue can return them unowned.
constexpr usize SIZE = 40;

public bool is_locale(u64 l) { return l != 0 && base.type_of(l) == TYPE; }
public u64 identifier(u64 l) { return base.load64(l + 16); }

void check(u64 l, str what) {
    if (!is_locale(l)) base.fatal_in(what, "the argument is not a CFLocale");
}

// ---- identifiers ----------------------------------------------------------------------------

bool alpha(u8 c) { return (c >= u8('a') && c <= u8('z')) || (c >= u8('A') && c <= u8('Z')); }
bool digit(u8 c) { return c >= u8('0') && c <= u8('9'); }
u8 lower(u8 c) { return c >= u8('A') && c <= u8('Z') ? c + 32 : c; }
u8 upper(u8 c) { return c >= u8('a') && c <= u8('z') ? c - 32 : c; }

bool all_alpha(str s) {
    unsafe {
        for (usize i = 0; i < s.len; i++) {
            if (!alpha(s.as_ptr()[i])) return false;
        }
    }
    return true;
}
bool all_alnum(str s) {
    unsafe {
        for (usize i = 0; i < s.len; i++) {
            u8 c = s.as_ptr()[i];
            if (!alpha(c) && !digit(c)) return false;
        }
    }
    return true;
}
bool all_digit(str s) {
    unsafe {
        for (usize i = 0; i < s.len; i++) {
            if (!digit(s.as_ptr()[i])) return false;
        }
    }
    return true;
}

void put_case(buf.Buf& b, str s, u32 mode) {   // 0 lower, 1 upper, 2 title
    unsafe {
        for (usize i = 0; i < s.len; i++) {
            u8 c = s.as_ptr()[i];
            if (mode == 1 || (mode == 2 && i == 0)) {
                buf.byte(b, upper(c));
            } else {
                buf.byte(b, lower(c));
            }
        }
    }
}

// The parts of an identifier.
public struct Parts {
    public str<'static> language;
    public str<'static> script;
    public str<'static> region;
    public str<'static> variant;    // possibly several, "_"-separated as given
    public str<'static> keywords;   // after "@", or empty
}

// Bytes a..b of s, as long-lived as s's bytes (callers keep them alive).
str<'static> sub(str<'static> s, usize a, usize b) {
    if (b <= a) return "";
    unsafe { return slice_from_raw(s.as_ptr() + a, b - a); }
}

// Splits identifier s (bytes that live as long as s), or none.
public optional<Parts> split(str<'static> s) {
    Parts p = Parts{.language = "", .script = "", .region = "", .variant = "", .keywords = ""};
    usize end = s.len;
    unsafe {
        for (usize i = 0; i < s.len; i++) {
            if (s.as_ptr()[i] == u8('@')) {
                end = i;
                p.keywords = sub(s, i + 1, s.len);
                break;
            }
        }
    }
    str<'static> head = sub(s, 0, end);
    usize i = 0;
    u32 field = 0;
    usize vstart = 0;
    bool in_variant = false;
    while (i <= head.len) {
        usize j = i;
        unsafe {
            while (j < head.len && head.as_ptr()[j] != u8('_') && head.as_ptr()[j] != u8('-')) j++;
        }
        str<'static> part = sub(head, i, j);
        if (part.len == 0 && field == 1 && j < head.len) {
            // "en__POSIX": a variant with no script or region.
            field = 3;
            i = j + 1;
            continue;
        }
        if (part.len == 0) return none;
        if (field == 0) {
            bool root = part.len == 4 && base.same(part, "root");
            if (!root && (part.len < 2 || part.len > 3 || !all_alpha(part))) return none;
            p.language = part;
            field = 1;
        } else if (field == 1 && part.len == 4 && all_alpha(part)) {
            p.script = part;
            field = 2;
        } else if (field <= 2 && ((part.len == 2 && all_alpha(part)) || (part.len == 3 && all_digit(part)))) {
            p.region = part;
            field = 3;
        } else {
            if (!all_alnum(part)) return none;
            if (!in_variant) {
                vstart = i;
                in_variant = true;
            }
            p.variant = sub(head, vstart, j);
            field = 4;
        }
        if (j >= head.len) break;
        i = j + 1;
    }
    if (p.keywords.len > 0) {
        unsafe {
            for (usize k = 0; k < p.keywords.len; k++) {
                u8 c = p.keywords.as_ptr()[k];
                if (!alpha(c) && !digit(c) && c != u8('=') && c != u8(';') && c != u8('-') && c != u8('_') && c != u8('/')) return none;
            }
        }
    }
    return some(p);
}

// The canonical identifier of p, written to b; sep is "_" for locale
// identifiers and "-" for language identifiers (which drop keywords).
public void write(buf.Buf& b, const Parts& p, u8 sep) {
    put_case(b, p->language, 0);
    if (p->script.len > 0) {
        buf.byte(b, sep);
        put_case(b, p->script, 2);
    }
    if (p->region.len > 0) {
        buf.byte(b, sep);
        put_case(b, p->region, 1);
    }
    if (p->variant.len > 0) {
        buf.byte(b, sep);
        if (sep == u8('_') && p->region.len == 0 && p->script.len == 0) buf.byte(b, sep);
        unsafe {
            for (usize i = 0; i < p->variant.len; i++) {
                u8 c = p->variant.as_ptr()[i];
                buf.byte(b, c == u8('-') || c == u8('_') ? sep : upper(c));
            }
        }
    }
    if (sep == u8('_') && p->keywords.len > 0) {
        buf.byte(b, u8('@'));
        bool key = true;
        unsafe {
            for (usize i = 0; i < p->keywords.len; i++) {
                u8 c = p->keywords.as_ptr()[i];
                if (c == u8('=')) key = false;
                if (c == u8(';')) key = true;
                buf.byte(b, key ? lower(c) : c);
            }
        }
    }
}

// The canonical form (+1 string) of the identifier in UTF-8 text t, or 0.
public u64 canonical_text(str<'static> t, u8 sep) {
    if (split(t) is some(p)) {
        buf.Buf b = buf.make();
        write(&mut b, &p, sep);
        u64 s = string.from_ascii(b.p, b.len);
        buf.release(&mut b);
        return s;
    }
    return 0;
}

// The canonical form (+1) of CFString s, or 0 when it is not an identifier.
public u64 canonical(u64 s, u8 sep) {
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    u64 r = canonical_text(buf.view(&b), sep);
    buf.release(&mut b);
    return r;
}

// ---- the environment --------------------------------------------------------------------------

str<'static> env(str<'static> name_z) {
    c_char* v = null;
    unsafe { v = getenv(ptr_cast::<const c_char*>(name_z.as_ptr())); }
    if (v == null) return "";
    unsafe { return ffi.to_str(v); }
}

// The POSIX locale name in effect for messages, without codeset and
// modifier, or "" when none is set.
public str<'static> posix_name() {
    str<'static> v = env("LC_ALL\0");
    if (v.len == 0) v = env("LC_MESSAGES\0");
    if (v.len == 0) v = env("LANG\0");
    usize end = v.len;
    unsafe {
        for (usize i = 0; i < v.len; i++) {
            u8 c = v.as_ptr()[i];
            if (c == u8('.') || c == u8('@')) {
                end = i;
                break;
            }
        }
    }
    // "C" and "POSIX" are not identifiers, so they give en_US_POSIX too.
    return v.sub(0, end);
}

// The current locale's identifier (+1 string).
public u64 current_identifier() {
    str<'static> n = posix_name();
    if (n.len > 0) {
        u64 c = canonical_text(n, u8('_'));
        if (c != 0) return c;
    }
    return string.from_str("en_US_POSIX");
}

// ---- the object ---------------------------------------------------------------------------------

// A locale (+1) whose identifier is s (+1, consumed).
public u64 make_owned(u64 s) {
    u64 l = base.create(TYPE, SIZE, 0);
    if (l == 0) base.fatal("CFLocale: out of memory");
    base.store64(l + 16, s);
    base.store64(l + 24, calendar.make("gregorian", 0));
    u64 a = array.make(object.array_callbacks(), true);
    for (u32 w = 0; w < 4; w++) {
        u64 v = part_string(l, w);
        if (v == 0) v = string.from_str("");
        array.append(a, v);
        object.release(v);
    }
    base.store64(l + 32, a);
    return l;
}

public u64 make_current() { return make_owned(current_identifier()); }

// The parts of locale l's identifier, with a buffer holding its text.
Parts parts_of(u64 l, buf.Buf& b) {
    string.utf8(identifier(l), b);
    if (split(buf.view(b)) is some(p)) return p;
    return Parts{.language = "", .script = "", .region = "", .variant = "", .keywords = ""};
}

u64 part_string(u64 l, u32 which) {
    buf.Buf b = buf.make();
    Parts p = parts_of(l, &mut b);
    buf.Buf o = buf.make();
    str<'static> s = which == 0 ? p.language : which == 1 ? p.script : which == 2 ? p.region : p.variant;
    put_case(&mut o, s, which == 0 ? 0 : which == 1 ? 2 : 1);
    u64 r = o.len == 0 ? 0 : string.from_ascii(o.p, o.len);
    buf.release(&mut o);
    buf.release(&mut b);
    return r;
}

public bool metric(u64 l) {
    u64 r = part_string(l, 2);
    if (r == 0) return true;
    buf.Buf b = buf.make();
    string.utf8(r, &mut b);
    str<'static> v = buf.view(&b);
    bool m = !(base.same(v, "US") || base.same(v, "LR") || base.same(v, "MM"));
    buf.release(&mut b);
    object.release(r);
    return m;
}

// ---- keys ------------------------------------------------------------------------------------

public constexpr u32 K_IDENTIFIER = 0;
public constexpr u32 K_LANGUAGE = 1;
public constexpr u32 K_COUNTRY = 2;
public constexpr u32 K_SCRIPT = 3;
public constexpr u32 K_VARIANT = 4;
public constexpr u32 K_CALENDAR_ID = 5;
public constexpr u32 K_CALENDAR = 6;
public constexpr u32 K_DECIMAL = 7;
public constexpr u32 K_GROUPING = 8;
public constexpr u32 K_METRIC = 9;
public constexpr u32 K_MEASUREMENT = 10;
public constexpr u32 K_QUOTE_BEGIN = 11;
public constexpr u32 K_QUOTE_END = 12;
public constexpr u32 K_ALT_QUOTE_BEGIN = 13;
public constexpr u32 K_ALT_QUOTE_END = 14;
public constexpr u32 KEYS = 15;

// The keys' values (OW-1: the strings macOS uses are unconfirmed).
public str<'static> key_text(u32 k) {
    switch (k) {
        case 0: return "kCFLocaleIdentifierKey";
        case 1: return "kCFLocaleLanguageCodeKey";
        case 2: return "kCFLocaleCountryCodeKey";
        case 3: return "kCFLocaleScriptCodeKey";
        case 4: return "kCFLocaleVariantCodeKey";
        case 5: return "kCFLocaleCalendarIdentifierKey";
        case 6: return "kCFLocaleCalendarKey";
        case 7: return "kCFLocaleDecimalSeparatorKey";
        case 8: return "kCFLocaleGroupingSeparatorKey";
        case 9: return "kCFLocaleUsesMetricSystemKey";
        case 10: return "kCFLocaleMeasurementSystemKey";
        case 11: return "kCFLocaleQuotationBeginDelimiterKey";
        case 12: return "kCFLocaleQuotationEndDelimiterKey";
        case 13: return "kCFLocaleAlternateQuotationBeginDelimiterKey";
        default: return "kCFLocaleAlternateQuotationEndDelimiterKey";
    }
}
// The exported names (CoreFoundation's; Foundation's NSLocale names are
// the same cells).
public str<'static> key_symbol(u32 k) {
    switch (k) {
        case 0: return "_kCFLocaleIdentifier";
        case 1: return "_kCFLocaleLanguageCode";
        case 2: return "_kCFLocaleCountryCode";
        case 3: return "_kCFLocaleScriptCode";
        case 4: return "_kCFLocaleVariantCode";
        case 5: return "_kCFLocaleCalendarIdentifier";
        case 6: return "_kCFLocaleCalendar";
        case 7: return "_kCFLocaleDecimalSeparator";
        case 8: return "_kCFLocaleGroupingSeparator";
        case 9: return "_kCFLocaleUsesMetricSystem";
        case 10: return "_kCFLocaleMeasurementSystem";
        case 11: return "_kCFLocaleQuotationBeginDelimiterKey";
        case 12: return "_kCFLocaleQuotationEndDelimiterKey";
        case 13: return "_kCFLocaleAlternateQuotationBeginDelimiterKey";
        default: return "_kCFLocaleAlternateQuotationEndDelimiterKey";
    }
}
public str<'static> ns_key_symbol(u32 k) {
    switch (k) {
        case 0: return "_NSLocaleIdentifier";
        case 1: return "_NSLocaleLanguageCode";
        case 2: return "_NSLocaleCountryCode";
        case 3: return "_NSLocaleScriptCode";
        case 4: return "_NSLocaleVariantCode";
        case 5: return "_NSLocaleCalendarIdentifier";
        case 6: return "_NSLocaleCalendar";
        case 7: return "_NSLocaleDecimalSeparator";
        case 8: return "_NSLocaleGroupingSeparator";
        case 9: return "_NSLocaleUsesMetricSystem";
        case 10: return "_NSLocaleMeasurementSystem";
        case 11: return "_NSLocaleQuotationBeginDelimiterKey";
        case 12: return "_NSLocaleQuotationEndDelimiterKey";
        case 13: return "_NSLocaleAlternateQuotationBeginDelimiterKey";
        default: return "_NSLocaleAlternateQuotationEndDelimiterKey";
    }
}

static u64[15] KEY_CELLS = {};

public u64 key_cell(u32 k) {
    unsafe {
        if (KEY_CELLS[usize(k)] == 0) {
            u64 s = string.from_str(key_text(k));
            base.store32(s + 12, 0xffffffff);
            KEY_CELLS[usize(k)] = s;
        }
        return u64(addr(&KEY_CELLS[usize(k)]));
    }
}
public u64 key(u32 k) { return base.load64(key_cell(k)); }

// The key index of CFString s, or KEYS.
public u32 key_index(u64 s) {
    if (s == 0 || !string.is_string(s)) return KEYS;
    for (u32 k = 0; k < KEYS; k++) {
        if (s == key(k) || object.equal(s, key(k))) return k;
    }
    return KEYS;
}

static u64[10] VALUE_CELLS = {};

// An immortal string constant.
u64 constant(u32 i, str<'static> s) {
    unsafe {
        if (VALUE_CELLS[usize(i)] == 0) {
            u64 c = string.from_str(s);
            base.store32(c + 12, 0xffffffff);
            VALUE_CELLS[usize(i)] = c;
        }
        return VALUE_CELLS[usize(i)];
    }
}

// The value of key k for locale l, not owned (CFLocaleGetValue's rule):
// parts of the identifier are kept until the locale is freed.
public u64 value(u64 l, u32 k) {
    switch (k) {
        case 0: return identifier(l);
        case 7: return constant(0, ".");
        case 8: return constant(1, ",");
        case 9: return metric(l) ? number.true_obj() : number.false_obj();
        case 10: return metric(l) ? constant(2, "Metric") : constant(3, "U.S.");
        case 11: return constant(4, "“");
        case 12: return constant(5, "”");
        case 13: return constant(6, "‘");
        case 14: return constant(7, "’");
        case 5: return calendar.identifier(calendar_of(l));
        case 6: return calendar_of(l);
        case 1:
        case 2:
        case 3:
        case 4: {
            // The parts array is language, script, region, variant.
            i64 at = k == K_LANGUAGE ? 0 : k == K_SCRIPT ? 1 : k == K_COUNTRY ? 2 : 3;
            u64 v = array.value(base.load64(l + 32), at);
            return string.length(v) == 0 ? 0 : v;
        }
        default: return 0;
    }
}

// The locale's Gregorian calendar.
public u64 calendar_of(u64 l) { return base.load64(l + 24); }

// ---- the C interface -------------------------------------------------------------------------

public extern "C" u64 quasar_CFLocaleGetTypeID() { return TYPE; }
public extern "C" u64 quasar_CFLocaleCopyCurrent() { return make_current(); }

static u64 SYSTEM = 0;
public extern "C" u64 quasar_CFLocaleGetSystem() {
    unsafe {
        if (SYSTEM == 0) {
            u64 l = make_owned(string.from_str(""));
            base.store32(l + 12, 0xffffffff);
            SYSTEM = l;
        }
        return SYSTEM;
    }
}
public extern "C" u64 quasar_CFLocaleCreate(u64 alloc, u64 id) {
    if (id == 0) return 0;
    string.check(id, "CFLocaleCreate");
    if (string.length(id) == 0) return make_owned(string.from_str(""));
    u64 c = canonical(id, u8('_'));
    if (c == 0) return 0;
    return make_owned(c);
}
public extern "C" u64 quasar_CFLocaleCreateCopy(u64 alloc, u64 l) {
    check(l, "CFLocaleCreateCopy");
    object.retain(l);
    return l;
}
public extern "C" u64 quasar_CFLocaleGetIdentifier(u64 l) {
    check(l, "CFLocaleGetIdentifier");
    return identifier(l);
}
public extern "C" u64 quasar_CFLocaleGetValue(u64 l, u64 key) {
    check(l, "CFLocaleGetValue");
    u32 k = key_index(key);
    if (k >= KEYS) return 0;
    return value(l, k);
}

public extern "C" u64 quasar_CFLocaleCreateCanonicalLocaleIdentifierFromString(u64 alloc, u64 s) {
    string.check(s, "CFLocaleCreateCanonicalLocaleIdentifierFromString");
    return canonical(s, u8('_'));
}
public extern "C" u64 quasar_CFLocaleCreateCanonicalLanguageIdentifierFromString(u64 alloc, u64 s) {
    string.check(s, "CFLocaleCreateCanonicalLanguageIdentifierFromString");
    return canonical(s, u8('-'));
}
public extern "C" u64 quasar_CFLocaleCreateComponentsFromLocaleIdentifier(u64 alloc, u64 s) {
    string.check(s, "CFLocaleCreateComponentsFromLocaleIdentifier");
    u64 d = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    if (split(buf.view(&b)) is some(p)) {
        str<'static>[4] parts = {p.language, p.script, p.region, p.variant};
        u32[4] modes = {0, 2, 1, 1};
        u32[4] keys = {K_LANGUAGE, K_SCRIPT, K_COUNTRY, K_VARIANT};
        for (u32 w = 0; w < 4; w++) {
            if (parts[w].len == 0) continue;
            buf.Buf o = buf.make();
            put_case(&mut o, parts[w], modes[w]);
            u64 v = string.from_ascii(o.p, o.len);
            buf.release(&mut o);
            dictionary.add(d, key(keys[w]), v);
            object.release(v);
        }
        // Keywords: each "key=value" as its own entry.
        str<'static> kw = p.keywords;
        usize i = 0;
        while (i < kw.len) {
            usize j = i;
            unsafe { while (j < kw.len && kw.as_ptr()[j] != u8(';')) j++; }
            str<'static> item = kw.sub(i, j);
            usize eq = item.len;
            unsafe {
                for (usize q = 0; q < item.len; q++) {
                    if (item.as_ptr()[q] == u8('=')) {
                        eq = q;
                        break;
                    }
                }
            }
            if (eq < item.len) {
                buf.Buf kb = buf.make();
                put_case(&mut kb, item.sub(0, eq), 0);
                u64 ks = string.from_ascii(kb.p, kb.len);
                buf.release(&mut kb);
                u64 vs = string.from_str(item.sub(eq + 1, item.len));
                dictionary.add(d, ks, vs);
                object.release(ks);
                object.release(vs);
            }
            i = j + 1;
        }
    }
    buf.release(&mut b);
    return d;
}

// Whether dictionary key k names a keyword: a string of ASCII letters and
// digits that is not one of the locale keys.
bool keyword_name(u64 k) {
    if (k == 0 || !string.is_string(k) || string.length(k) == 0) return false;
    for (u32 i = 0; i < KEYS; i++) {
        if (string.equal(k, key(i))) return false;
    }
    buf.Buf b = buf.make();
    string.utf8(k, &mut b);
    bool ok = all_alnum(buf.view(&b)) && buf.view(&b).len == usize(string.length(k));
    buf.release(&mut b);
    return ok;
}

// The identifier from a dictionary of parts (language required), or 0.
public extern "C" u64 quasar_CFLocaleCreateLocaleIdentifierFromComponents(u64 alloc, u64 d) {
    if (d == 0 || base.type_of(d) != base.TYPE_DICTIONARY) base.fatal_in("CFLocaleCreateLocaleIdentifierFromComponents", "the argument is not a CFDictionary");
    buf.Buf b = buf.make();
    u32[4] keys = {K_LANGUAGE, K_SCRIPT, K_COUNTRY, K_VARIANT};
    for (u32 w = 0; w < 4; w++) {
        u64 v = dictionary.quasar_CFDictionaryGetValue(d, key(keys[w]));
        if (v == 0 || !string.is_string(v)) {
            if (w == 0) {
                buf.release(&mut b);
                return 0;
            }
            continue;
        }
        // A variant with no script or region comes out "en__POSIX" from
        // the canonical form.
        if (w > 0) buf.byte(&mut b, u8('_'));
        string.utf8(v, &mut b);
    }
    // Other string keys made of letters and digits are keywords, written
    // "@key=value;key=value" in key order.
    bool first = true;
    u64 last = 0;
    while (true) {
        u64 best = 0;
        u64 best_v = 0;
        for (i64 i = 0; i < dictionary.count(d); i++) {
            u64 k = dictionary.key_at(d, i);
            u64 v = dictionary.value_at(d, i);
            if (!keyword_name(k) || !string.is_string(v) || string.length(v) == 0) continue;
            if (last != 0 && string.compare_range(k, 0, string.length(k), last, 0) <= 0) continue;
            if (best == 0 || string.compare_range(k, 0, string.length(k), best, 0) < 0) {
                best = k;
                best_v = v;
            }
        }
        if (best == 0) break;
        buf.byte(&mut b, first ? u8('@') : u8(';'));
        first = false;
        string.utf8(best, &mut b);
        buf.byte(&mut b, u8('='));
        string.utf8(best_v, &mut b);
        last = best;
    }
    u64 r = canonical_text(buf.view(&b), u8('_'));
    buf.release(&mut b);
    return r;
}

public extern "C" u64 quasar_CFLocaleCopyAvailableLocaleIdentifiers() {
    u64 a = array.make(object.array_callbacks(), true);
    u64 s = string.from_str("en_US_POSIX");
    array.append(a, s);
    object.release(s);
    return a;
}

public extern "C" u64 quasar_CFLocaleCopyPreferredLanguages() {
    u64 a = array.make(object.array_callbacks(), true);
    str<'static> list = env("LANGUAGE\0");
    usize i = 0;
    while (i < list.len) {
        usize j = i;
        unsafe { while (j < list.len && list.as_ptr()[j] != u8(':')) j++; }
        str<'static> item = list.sub(i, j);
        u64 c = canonical_text(item, u8('-'));
        if (c != 0) {
            array.append(a, c);
            object.release(c);
        }
        i = j + 1;
    }
    if (array.count(a) == 0) {
        str<'static> n = posix_name();
        u64 c = n.len > 0 ? canonical_text(n, u8('-')) : 0;
        if (c == 0) c = string.from_str("en");
        array.append(a, c);
        object.release(c);
    }
    return a;
}

// kCFLocaleLanguageDirectionLeftToRight (1), or RightToLeft (2) for
// Arabic, Hebrew, Persian, Urdu, Yiddish, Pashto, Sindhi, Dhivehi, Uyghur.
public extern "C" i64 quasar_CFLocaleGetLanguageCharacterDirection(u64 iso) {
    string.check(iso, "CFLocaleGetLanguageCharacterDirection");
    buf.Buf b = buf.make();
    string.utf8(iso, &mut b);
    str<'static> v = buf.view(&b);
    i64 d = 1;
    if (split(v) is some(p)) {
        str<'static> l = p.language;
        str<'static>[9] rtl = {"ar", "he", "fa", "ur", "yi", "ps", "sd", "dv", "ug"};
        for (usize k = 0; k < 9; k++) {
            if (l.len == 2) {
                unsafe {
                    if (lower(l.as_ptr()[0]) == rtl[k].as_ptr()[0] && lower(l.as_ptr()[1]) == rtl[k].as_ptr()[1]) d = 2;
                }
            }
        }
    } else {
        d = 0;
    }
    buf.release(&mut b);
    return d;
}

public extern "C" void quasar_cf_locale_finalize(u64 l) {
    object.release(identifier(l));
    object.release(base.load64(l + 24));
    object.release(base.load64(l + 32));
}
public extern "C" bool quasar_cf_locale_equal_op(u64 a, u64 b) { return object.equal(identifier(a), identifier(b)); }
public extern "C" u64 quasar_cf_locale_hash_op(u64 l) { return string.hash(identifier(l)); }
public extern "C" u64 quasar_cf_locale_describe_op(u64 l) { return string.quasar_CFStringCreateCopy(0, identifier(l)); }

public void init() {
    base.register(TYPE, "CFLocale", base.fn_addr(quasar_cf_locale_finalize), base.fn_addr(quasar_cf_locale_equal_op),
                  base.fn_addr(quasar_cf_locale_hash_op), base.fn_addr(quasar_cf_locale_describe_op));
}

// ---- exports ---------------------------------------------------------------------------------

constexpr u32 NFUNCS = 14;
public constexpr u32 COUNT = 29;   // 14 functions and 15 keys

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFLocaleGetTypeID";
        case 1: return "_CFLocaleCopyCurrent";
        case 2: return "_CFLocaleGetSystem";
        case 3: return "_CFLocaleCreate";
        case 4: return "_CFLocaleCreateCopy";
        case 5: return "_CFLocaleGetIdentifier";
        case 6: return "_CFLocaleGetValue";
        case 7: return "_CFLocaleCreateCanonicalLocaleIdentifierFromString";
        case 8: return "_CFLocaleCreateCanonicalLanguageIdentifierFromString";
        case 9: return "_CFLocaleCreateComponentsFromLocaleIdentifier";
        case 10: return "_CFLocaleCreateLocaleIdentifierFromComponents";
        case 11: return "_CFLocaleCopyAvailableLocaleIdentifiers";
        case 12: return "_CFLocaleCopyPreferredLanguages";
        case 13: return "_CFLocaleGetLanguageCharacterDirection";
        default: return i < COUNT ? key_symbol(i - NFUNCS) : "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFLocaleGetTypeID);
        case 1: return base.fn_addr(quasar_CFLocaleCopyCurrent);
        case 2: return base.fn_addr(quasar_CFLocaleGetSystem);
        case 3: return base.fn_addr(quasar_CFLocaleCreate);
        case 4: return base.fn_addr(quasar_CFLocaleCreateCopy);
        case 5: return base.fn_addr(quasar_CFLocaleGetIdentifier);
        case 6: return base.fn_addr(quasar_CFLocaleGetValue);
        case 7: return base.fn_addr(quasar_CFLocaleCreateCanonicalLocaleIdentifierFromString);
        case 8: return base.fn_addr(quasar_CFLocaleCreateCanonicalLanguageIdentifierFromString);
        case 9: return base.fn_addr(quasar_CFLocaleCreateComponentsFromLocaleIdentifier);
        case 10: return base.fn_addr(quasar_CFLocaleCreateLocaleIdentifierFromComponents);
        case 11: return base.fn_addr(quasar_CFLocaleCopyAvailableLocaleIdentifiers);
        case 12: return base.fn_addr(quasar_CFLocaleCopyPreferredLanguages);
        case 13: return base.fn_addr(quasar_CFLocaleGetLanguageCharacterDirection);
        default: return i < COUNT ? key_cell(i - NFUNCS) : 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
