// emulator.objc.fnumfmt: NSNumberFormatter and NSByteCountFormatter
// (docs/FOUNDATION.md F7b), from Apple's documentation of both classes
// and the number pattern syntax of Unicode TR35 ("Number Format
// Patterns").
//
// Locale data is en_US_POSIX's for every locale (FD-6): from CLDR's
// en_US_POSIX, the decimal pattern "0.######", percent "0%", currency
// "¤ 0.00" (a no-break space) with USD and "$", scientific "0.000000E+000", infinity "INF",
// NaN "NaN" (unconfirmed against macOS's own output, OW-1). Setting the
// number style resets the pattern's attributes to the style's;
// setPositiveFormat: and setNegativeFormat: read a TR35 pattern (prefix
// and suffix text, quotes, # and 0 digits, grouping, the decimal point,
// %, ‰, ¤ and ¤¤, E with an optional +). Doubles are formatted from their
// shortest round-trip decimal digits (so 2.675 rounds half-even to
// 2.68), integers exactly; the rounding modes are TR35's. Spell-out and
// ordinal styles are English ("one hundred twenty-three point four",
// "123rd"). Parsing takes the format's prefix and suffix, digits,
// grouping separators when grouping is used, the decimal separator (if
// allowsFloats) and an exponent in scientific style; it gives an
// integer NSNumber when there is no fraction and the value fits, a
// double otherwise, and nil when the whole string is not a number (with
// lenient on, surrounding spaces and a missing prefix or suffix are
// accepted). minimum and maximum bound what parsing accepts.
//
// NSByteCountFormatter: count styles File and Decimal (1000) and Memory
// and Binary (1024), units bytes to YB with KB, MB, ... names in both,
// allowedUnits, adaptive fraction digits (none for bytes and KB, one for
// MB, two above; trailing zeros dropped unless zeroPadsFractionDigits),
// "Zero KB" when allowsNonnumericFormatting, "1 byte", includesUnit,
// includesCount and includesActualByteCount ("(1,500,000 bytes)").
//
// Planned: NSDecimalNumber results, the plural and accounting currency
// styles (treated as the currency style), currency names beyond a few
// symbols (USD $, EUR €, GBP £, JPY ¥; others print their code), padding
// (formatWidth), CFNumberFormatter.
@mode(controlled) module emulator.objc.fnumfmt;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
i64 rdi(u64 o, u64 off) { return bitcast::<i64>(base.load64(o + off)); }
void wri(u64 o, u64 off, i64 v) { base.store64(o + off, bitcast::<u64>(v)); }
u64 sel(str s) { return fbase.sel(s); }
i64 floor_div(i64 a, i64 b) {
    i64 q = a / b;
    if ((a % b != 0) && ((a < 0) != (b < 0))) q = q - 1;
    return q;
}
bool is_string(u64 o) { return o != 0 && fbase.kind_of(o, fbase.cls(fbase.NSSTRING)); }

// ---- decimal digits -------------------------------------------------------------------------
//
// A value is ±0.d1d2...dn × 10^exp: up to 40 digits (bytes 0..9).

struct Dec {
    u8[48] d;
    i64 n;
    i64 exp;
    bool neg;
    bool inf;
    bool nan;
}
Dec dec_zero() { return Dec{.d = {}, .n = 0, .exp = 0, .neg = false, .inf = false, .nan = false}; }
void trim(Dec& x) {
    while (x->n > 0 && x->d[usize(x->n - 1)] == 0) x->n--;
    i64 lead = 0;
    while (lead < x->n && x->d[usize(lead)] == 0) lead++;
    if (lead > 0) {
        for (i64 i = lead; i < x->n; i++) x->d[usize(i - lead)] = x->d[usize(i)];
        x->n = x->n - lead;
        x->exp = x->exp - lead;
    }
    if (x->n == 0) x->exp = 0;
}
Dec dec_int(i64 v) {
    Dec x = dec_zero();
    x.neg = v < 0;
    u64 u = v < 0 ? bitcast::<u64>(-(v + 1)) + 1 : bitcast::<u64>(v);
    u8[24] tmp = {};
    i64 k = 0;
    while (u > 0) {
        tmp[usize(k)] = u8(u % 10);
        u = u / 10;
        k++;
    }
    for (i64 i = 0; i < k; i++) x.d[usize(i)] = tmp[usize(k - 1 - i)];
    x.n = k;
    x.exp = k;
    trim(&mut x);
    return x;
}
Dec dec_double(f64 v) {
    Dec x = dec_zero();
    if (v != v) {
        x.nan = true;
        return x;
    }
    x.neg = v < 0.0 || (v == 0.0 && bitcast::<u64>(v) != 0);
    f64 a = v < 0.0 ? -v : v;
    if (a > 1.7976931348623157e308) {
        x.inf = true;
        return x;
    }
    buf.Buf b = buf.make();
    number.double_text(a, &mut b);
    i64 point = -1;
    i64 e = 0;
    bool in_exp = false;
    bool eneg = false;
    for (usize i = 0; i < b.len; i++) {
        u8 c = base.load8(b.p + u64(i));
        if (in_exp) {
            if (c == '-') { eneg = true; } else if (c >= '0' && c <= '9') { e = e * 10 + i64(c - '0'); }
        } else if (c == '.') {
            point = x.n;
        } else if (c == 'e' || c == 'E') {
            in_exp = true;
        } else if (c >= '0' && c <= '9' && x.n < 40) {
            x.d[usize(x.n)] = c - '0';
            x.n++;
        }
    }
    buf.release(&mut b);
    if (point < 0) point = x.n;
    x.exp = point + (eneg ? -e : e);
    trim(&mut x);
    return x;
}
bool dec_is_zero(Dec& x) { return x->n == 0; }
// Rounds x to keep digits up to position pos (digits with index < pos
// after the point counted from exp: keep = exp + pos digits).
void round_at(Dec& x, i64 keep, i64 mode) {
    if (keep >= x->n) return;
    if (keep < 0) {
        // Everything is below the kept position: the rounding decides
        // between zero and one unit there.
        bool any = x->n > 0;
        bool up = false;
        if (mode == 0) up = !x->neg && any;
        if (mode == 1) up = x->neg && any;
        if (mode == 3) up = any;
        x->n = 0;
        if (up) {
            x->d[0] = 1;
            x->n = 1;
            x->exp = x->exp - keep;
        } else {
            x->exp = 0;
        }
        return;
    }
    u8 first = x->d[usize(keep)];
    bool rest = false;
    for (i64 i = keep + 1; i < x->n; i++) {
        if (x->d[usize(i)] != 0) rest = true;
    }
    bool any = first != 0 || rest;
    bool odd = keep > 0 && x->d[usize(keep - 1)] % 2 == 1;
    bool up = false;
    switch (mode) {
        case 0: up = !x->neg && any; break;
        case 1: up = x->neg && any; break;
        case 2: up = false; break;
        case 3: up = any; break;
        case 4: up = first > 5 || (first == 5 && (rest || odd)); break;
        case 5: up = first > 5 || (first == 5 && rest); break;
        default: up = first >= 5; break;
    }
    x->n = keep;
    if (up) {
        i64 i = keep - 1;
        bool carry = true;
        while (carry && i >= 0) {
            if (x->d[usize(i)] == 9) {
                x->d[usize(i)] = 0;
                i--;
            } else {
                x->d[usize(i)] = x->d[usize(i)] + 1;
                carry = false;
            }
        }
        if (carry) {
            for (i64 j = x->n; j > 0; j--) x->d[usize(j)] = x->d[usize(j - 1)];
            x->d[0] = 1;
            x->n++;
            x->exp++;
        }
    }
    trim(x);
}
// The digit at position k counted from the point (k = 0 the units digit,
// -1 the tens, 1 the first fraction digit).
u8 digit_at(Dec& x, i64 k) {
    i64 i = x->exp - 1 + k;
    if (k > 0) i = x->exp + k - 1;
    if (k <= 0) i = x->exp - 1 + k;
    if (i < 0 || i >= x->n) return 0;
    return x->d[usize(i)];
}

// ---- the formatter's attributes -------------------------------------------------------------
//
// NSNumberFormatter (344 bytes): +8 style, +16 minInt, +24 maxInt, +32
// minFrac, +40 maxFrac, +48 grouping, +56 grouping size, +64 secondary
// grouping size, +72 rounding mode, +80 multiplier (an NSNumber, or 0),
// +88 positive prefix, +96 positive suffix, +104 negative prefix, +112
// negative suffix, +120 decimal separator, +128 grouping separator,
// +136 currency symbol, +144 currency code, +152 percent symbol, +160
// nil symbol, +168 zero symbol (or 0), +176 NaN symbol, +184 positive
// infinity, +192 negative infinity, +200 minus sign, +208 plus sign, +216
// exponent symbol, +224 locale (or 0), +232 lenient, +240 allowsFloats,
// +248 minimum, +256 maximum (NSNumbers or 0), +264 uses significant
// digits, +272 minSig, +280 maxSig, +288 positive format, +296 negative
// format (or 0: derived), +304 always shows the decimal separator, +312
// scientific (minimum exponent digits, 0 when not scientific), +320
// exponent shows a plus sign, +328 per-mill symbol, +336 rounding
// increment (f64 bits).

constexpr u64 SIZE = 344;
constexpr u64 STYLE = 8;
constexpr u64 MIN_INT = 16;
constexpr u64 MAX_INT = 24;
constexpr u64 MIN_FRAC = 32;
constexpr u64 MAX_FRAC = 40;
constexpr u64 GROUPING = 48;
constexpr u64 GSIZE = 56;
constexpr u64 GSIZE2 = 64;
constexpr u64 ROUNDING = 72;
constexpr u64 MULT = 80;
constexpr u64 POS_PRE = 88;
constexpr u64 POS_SUF = 96;
constexpr u64 NEG_PRE = 104;
constexpr u64 NEG_SUF = 112;
constexpr u64 DEC_SEP = 120;
constexpr u64 GRP_SEP = 128;
constexpr u64 CUR_SYM = 136;
constexpr u64 CUR_CODE = 144;
constexpr u64 PCT_SYM = 152;
constexpr u64 NIL_SYM = 160;
constexpr u64 ZERO_SYM = 168;
constexpr u64 NAN_SYM = 176;
constexpr u64 POS_INF = 184;
constexpr u64 NEG_INF = 192;
constexpr u64 MINUS = 200;
constexpr u64 PLUS = 208;
constexpr u64 EXP_SYM = 216;
constexpr u64 LOCALE = 224;
constexpr u64 LENIENT = 232;
constexpr u64 FLOATS = 240;
constexpr u64 MINIMUM = 248;
constexpr u64 MAXIMUM = 256;
constexpr u64 USE_SIG = 264;
constexpr u64 MIN_SIG = 272;
constexpr u64 MAX_SIG = 280;
constexpr u64 POS_FMT = 288;
constexpr u64 NEG_FMT = 296;
constexpr u64 SHOW_POINT = 304;
constexpr u64 EXP_DIGITS = 312;
constexpr u64 EXP_PLUS = 320;
constexpr u64 PERMILL_SYM = 328;
constexpr u64 INCREMENT = 336;

public constexpr i64 S_NONE = 0;
public constexpr i64 S_DECIMAL = 1;
public constexpr i64 S_CURRENCY = 2;
public constexpr i64 S_PERCENT = 3;
public constexpr i64 S_SCIENTIFIC = 4;
public constexpr i64 S_SPELLOUT = 5;
public constexpr i64 S_ORDINAL = 6;
public constexpr i64 S_CURRENCY_ISO = 8;
public constexpr i64 S_CURRENCY_PLURAL = 9;
public constexpr i64 S_CURRENCY_ACCOUNTING = 10;

static u64 C_NUMBER = 0;
static u64 C_BYTES = 0;

u64 cstr(str s) { return string.from_str(s); }
// Replaces string slot off with v (retained; 0 clears).
void set_str(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v == 0 ? 0 : dispatch.send0(v, sel("copy")));
    if (old != 0) arc.quasar_objc_release(old);
}
void set_lit(u64 o, u64 off, str v) {
    u64 s = cstr(v);
    set_str(o, off, s);
    object.release(s);
}
void set_obj(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v == 0 ? 0 : arc.quasar_objc_retain(v));
    if (old != 0) arc.quasar_objc_release(old);
}

// ---- patterns -------------------------------------------------------------------------------

// Reads TR35 pattern pat into o's attributes (positive part; the
// negative part, after ';', sets the negative prefix and suffix). False
// when the pattern is malformed.
bool apply_pattern(u64 o, u64 pat) {
    i64 n = string.length(pat);
    buf.Buf pre = buf.make();
    buf.Buf out = buf.make();
    i64 i = 0;
    bool in_num = false;
    bool after = false;
    i64 min_int = 0;
    i64 max_frac = 0;
    i64 min_frac = 0;
    bool point = false;
    i64 last_group = -1;
    i64 group2 = -1;
    i64 int_digits = 0;
    bool grouping = false;
    i64 exp_digits = 0;
    bool exp_plus = false;
    i64 mult = 1;
    bool currency = false;
    bool iso = false;
    i64 neg_at = -1;
    while (i < n) {
        u32 c = u32(string.at(pat, i));
        if (c == 0x3b) {
            neg_at = i + 1;
            break;
        }
        bool digit_char = c == 0x23 || c == 0x30 || (c >= 0x31 && c <= 0x39) || c == 0x2c || c == 0x2e || c == 0x40;
        if (!after && digit_char) {
            if (!in_num) {
                pre = out;
                out = buf.make();
            }
            in_num = true;
            if (c == 0x2c) {
                if (point) return false;
                if (last_group >= 0) group2 = int_digits - last_group;
                last_group = int_digits;
                grouping = true;
            } else if (c == 0x2e) {
                if (point) return false;
                point = true;
            } else if (point) {
                max_frac++;
                if (c != 0x23) min_frac = max_frac;
            } else {
                int_digits++;
                if (c != 0x23) min_int++;
            }
            i++;
            continue;
        }
        if (in_num && !after && c == 0x45) {
            i++;
            if (i < n && string.at(pat, i) == 0x2b) {
                exp_plus = true;
                i++;
            }
            while (i < n && string.at(pat, i) == 0x30) {
                exp_digits++;
                i++;
            }
            if (exp_digits == 0) return false;
            after = true;
            continue;
        }
        if (in_num) after = true;
        if (c == 0x27) {
            // Quoted text; '' is a quote.
            i++;
            if (i < n && string.at(pat, i) == 0x27) {
                buf.byte(&mut out, 0x27);
                i++;
                continue;
            }
            while (i < n) {
                if (string.at(pat, i) == 0x27) {
                    if (i + 1 < n && string.at(pat, i + 1) == 0x27) {
                        buf.byte(&mut out, 0x27);
                        i = i + 2;
                        continue;
                    }
                    break;
                }
                buf.scalar(&mut out, u32(string.at(pat, i)));
                i++;
            }
            i++;
            continue;
        }
        if (c == 0x25) {
            mult = 100;
            string.utf8(rd(o, PCT_SYM), &mut out);
        } else if (c == 0x2030) {
            mult = 1000;
            string.utf8(rd(o, PERMILL_SYM), &mut out);
        } else if (c == 0xa4) {
            currency = true;
            if (i + 1 < n && string.at(pat, i + 1) == 0xa4) {
                iso = true;
                i++;
                string.utf8(rd(o, CUR_CODE), &mut out);
            } else {
                string.utf8(rd(o, CUR_SYM), &mut out);
            }
        } else if (c == 0x2d) {
            string.utf8(rd(o, MINUS), &mut out);
        } else {
            buf.scalar(&mut out, c);
        }
        i++;
    }
    buf.Buf suf = out;
    if (!in_num) {
        buf.release(&mut pre);
        buf.release(&mut suf);
        return false;
    }
    wri(o, MIN_INT, min_int);
    wri(o, MAX_INT, 42);
    wri(o, MIN_FRAC, min_frac);
    wri(o, MAX_FRAC, max_frac);
    wr(o, GROUPING, grouping ? 1 : 0);
    if (grouping) {
        i64 g = int_digits - last_group;
        wri(o, GSIZE, g);
        wri(o, GSIZE2, group2 > 0 ? group2 : g);
    }
    wri(o, EXP_DIGITS, exp_digits);
    wr(o, EXP_PLUS, exp_plus ? 1 : 0);
    if (exp_digits > 0) wri(o, MAX_INT, int_digits > 0 ? int_digits : 1);
    if (exp_digits > 0 && min_int == 0 && int_digits <= 1) wri(o, MIN_INT, 1);
    u64 m = mult == 1 ? 0 : number.make_int(mult);
    set_obj(o, MULT, m);
    if (m != 0) object.release(m);
    u64 ps = string.from_bytes(pre.p, pre.len, string.ENC_UTF8);
    u64 ss = string.from_bytes(suf.p, suf.len, string.ENC_UTF8);
    set_str(o, POS_PRE, ps);
    set_str(o, POS_SUF, ss);
    // The negative form: the pattern after ';', or the minus sign before
    // the positive prefix.
    buf.Buf np = buf.make();
    string.utf8(rd(o, MINUS), &mut np);
    buf.bytes(&mut np, pre.p, pre.len);
    u64 nps = string.from_bytes(np.p, np.len, string.ENC_UTF8);
    set_str(o, NEG_PRE, nps);
    set_str(o, NEG_SUF, ss);
    object.release(nps);
    buf.release(&mut np);
    object.release(ps);
    object.release(ss);
    buf.release(&mut pre);
    buf.release(&mut suf);
    if (neg_at >= 0) {
        u64 neg = string.quasar_CFStringCreateWithSubstring(0, pat, string.Range{.loc = neg_at, .len = n - neg_at});
        bool ok = apply_negative(o, neg);
        object.release(neg);
        if (!ok) return false;
    }
    return true;
}
// The negative part of a pattern: only its prefix and suffix count.
bool apply_negative(u64 o, u64 pat) {
    i64 n = string.length(pat);
    buf.Buf pre = buf.make();
    buf.Buf out = buf.make();
    bool in_num = false;
    bool after = false;
    i64 i = 0;
    while (i < n) {
        u32 c = u32(string.at(pat, i));
        bool digit_char = c == 0x23 || (c >= 0x30 && c <= 0x39) || c == 0x2c || c == 0x2e;
        if (!after && digit_char) {
            if (!in_num) {
                pre = out;
                out = buf.make();
            }
            in_num = true;
            i++;
            continue;
        }
        if (in_num) after = true;
        if (c == 0x27) {
            i++;
            while (i < n) {
                if (string.at(pat, i) == 0x27) {
                    if (i + 1 < n && string.at(pat, i + 1) == 0x27) {
                        buf.byte(&mut out, 0x27);
                        i = i + 2;
                        continue;
                    }
                    break;
                }
                buf.scalar(&mut out, u32(string.at(pat, i)));
                i++;
            }
            i++;
            continue;
        }
        if (c == 0x25) {
            string.utf8(rd(o, PCT_SYM), &mut out);
        } else if (c == 0xa4) {
            string.utf8(rd(o, CUR_SYM), &mut out);
        } else if (c == 0x2d) {
            string.utf8(rd(o, MINUS), &mut out);
        } else {
            buf.scalar(&mut out, c);
        }
        i++;
    }
    buf.Buf suf = out;
    if (!in_num) {
        buf.release(&mut pre);
        buf.release(&mut suf);
        return false;
    }
    u64 ps = string.from_bytes(pre.p, pre.len, string.ENC_UTF8);
    u64 ss = string.from_bytes(suf.p, suf.len, string.ENC_UTF8);
    set_str(o, NEG_PRE, ps);
    set_str(o, NEG_SUF, ss);
    object.release(ps);
    object.release(ss);
    buf.release(&mut pre);
    buf.release(&mut suf);
    return true;
}

str<'static> style_pattern(i64 s) {
    switch (s) {
        case S_DECIMAL: return "0.######";
        case S_CURRENCY: return "\u{a4}\u{a0}0.00";
        case S_CURRENCY_ISO: return "\u{a4}\u{a4}\u{a0}0.00";
        case S_CURRENCY_PLURAL: return "\u{a4}\u{a0}0.00";
        case S_CURRENCY_ACCOUNTING: return "\u{a4}\u{a0}0.00";
        case S_PERCENT: return "0%";
        case S_SCIENTIFIC: return "0.000000E+000";
        default: break;
    }
    return "0";
}
void apply_style(u64 o, i64 s) {
    wri(o, STYLE, s);
    u64 p = cstr(style_pattern(s));
    bool ok = apply_pattern(o, p);
    set_str(o, POS_FMT, p);
    set_str(o, NEG_FMT, 0);
    object.release(p);
    if (s == S_NONE || s == S_SPELLOUT || s == S_ORDINAL) {
        wri(o, MIN_INT, 1);
        wri(o, MAX_FRAC, 0);
        wri(o, MIN_FRAC, 0);
    }
    if (s == S_SPELLOUT) wri(o, MAX_FRAC, 10);
}

public extern "C" u64 quasar_NSNumberFormatter_init(u64 o, u64 cmd) {
    set_lit(o, DEC_SEP, ".");
    set_lit(o, GRP_SEP, ",");
    set_lit(o, CUR_SYM, "$");
    set_lit(o, CUR_CODE, "USD");
    set_lit(o, PCT_SYM, "%");
    set_lit(o, PERMILL_SYM, "\u{2030}");
    set_lit(o, NIL_SYM, "");
    set_lit(o, NAN_SYM, "NaN");
    set_lit(o, POS_INF, "INF");
    set_lit(o, NEG_INF, "-INF");
    set_lit(o, MINUS, "-");
    set_lit(o, PLUS, "+");
    set_lit(o, EXP_SYM, "E");
    wri(o, GSIZE, 3);
    wri(o, GSIZE2, 3);
    wri(o, ROUNDING, 4);
    wr(o, FLOATS, 1);
    wri(o, MIN_SIG, 1);
    wri(o, MAX_SIG, 6);
    apply_style(o, S_NONE);
    return o;
}
extern "C" void quasar_NSNumberFormatter_dealloc(u64 o, u64 cmd) {
    u64[24] strs = {MULT, POS_PRE, POS_SUF, NEG_PRE, NEG_SUF, DEC_SEP, GRP_SEP, CUR_SYM, CUR_CODE, PCT_SYM, NIL_SYM, ZERO_SYM, NAN_SYM, POS_INF, NEG_INF, MINUS, PLUS, EXP_SYM, LOCALE, MINIMUM, MAXIMUM, POS_FMT, NEG_FMT, PERMILL_SYM};
    for (usize i = 0; i < 24; i++) {
        u64 v = rd(o, strs[i]);
        if (v != 0) arc.quasar_objc_release(v);
    }
    nsobject.dispose(o);
}

// ---- formatting -----------------------------------------------------------------------------

str<'static> small_word(i64 n) {
    str[20] w = {"zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"};
    return w[usize(n)];
}
str<'static> tens_word(i64 n) {
    str[10] w = {"", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"};
    return w[usize(n)];
}
// English words for 0 <= v < 1000 (non-zero) into b.
void words_999(buf.Buf& b, i64 v) {
    i64 h = v / 100;
    i64 r = v % 100;
    if (h > 0) {
        buf.text(b, small_word(h));
        buf.text(b, " hundred");
        if (r > 0) buf.byte(b, ' ');
    }
    if (r > 0) {
        if (r < 20) {
            buf.text(b, small_word(r));
        } else {
            buf.text(b, tens_word(r / 10));
            if (r % 10 != 0) {
                buf.byte(b, '-');
                buf.text(b, small_word(r % 10));
            }
        }
    }
}
// English words for v >= 0.
void words(buf.Buf& b, u64 v) {
    if (v == 0) {
        buf.text(b, "zero");
        return;
    }
    str[7] scale = {"", " thousand", " million", " billion", " trillion", " quadrillion", " quintillion"};
    i64[7] parts = {};
    i64 k = 0;
    u64 x = v;
    while (x > 0) {
        parts[usize(k)] = i64(x % 1000);
        x = x / 1000;
        k++;
    }
    bool first = true;
    i64 i = k - 1;
    while (i >= 0) {
        if (parts[usize(i)] != 0) {
            if (!first) buf.byte(b, ' ');
            words_999(b, parts[usize(i)]);
            buf.text(b, scale[usize(i)]);
            first = false;
        }
        i--;
    }
}

// x (non-negative digits) as the formatter's digits into b: integer
// part with minimum digits and grouping, then the fraction.
void write_plain(u64 o, Dec& x, buf.Buf& b) {
    i64 int_len = x->exp > 0 ? x->exp : 0;
    i64 min_int = rdi(o, MIN_INT);
    i64 max_int = rdi(o, MAX_INT);
    i64 shown = int_len < min_int ? min_int : int_len;
    if (shown > max_int && max_int >= 0) shown = max_int;
    bool grouping = rd(o, GROUPING) != 0;
    i64 g1 = rdi(o, GSIZE);
    i64 g2 = rdi(o, GSIZE2);
    for (i64 k = shown - 1; k >= 0; k--) {
        // Position k: the digit for 10^k.
        i64 idx = x->exp - 1 - k;
        u8 dg = idx >= 0 && idx < x->n ? x->d[usize(idx)] : 0;
        buf.byte(b, '0' + dg);
        if (grouping && g1 > 0 && k > 0) {
            bool sep = k == g1 || (k > g1 && g2 > 0 && (k - g1) % g2 == 0);
            if (sep) string.utf8(rd(o, GRP_SEP), b);
        }
    }
    i64 frac_len = x->n - x->exp;
    if (frac_len < 0) frac_len = 0;
    i64 min_frac = rdi(o, MIN_FRAC);
    i64 show_frac = frac_len < min_frac ? min_frac : frac_len;
    if (show_frac > 0 || rd(o, SHOW_POINT) != 0) string.utf8(rd(o, DEC_SEP), b);
    for (i64 j = 1; j <= show_frac; j++) {
        i64 idx = x->exp - 1 + j;
        u8 dg = idx >= 0 && idx < x->n ? x->d[usize(idx)] : 0;
        buf.byte(b, '0' + dg);
    }
}

// The text for number v (+1), or 0 when v is not a number.
u64 format(u64 o, u64 v) {
    if (v == 0) return arc.quasar_objc_retain(rd(o, NIL_SYM));
    if (base.type_of(v) != base.TYPE_NUMBER && base.type_of(v) != base.TYPE_BOOLEAN) {
        if (!fbase.kind_of(v, fbase.cls(fbase.NSNUMBER))) return 0;
    }
    bool is_f = base.type_of(v) == base.TYPE_NUMBER && number.is_float(v);
    Dec x = dec_zero();
    if (base.type_of(v) == base.TYPE_NUMBER) {
        x = is_f ? dec_double(number.float_value(v)) : dec_int(number.int_value(v));
    } else {
        x = dec_int(bitcast::<i64>(dispatch.send0(v, sel("longLongValue"))));
    }
    if (x.nan) return arc.quasar_objc_retain(rd(o, NAN_SYM));
    if (x.inf) return arc.quasar_objc_retain(rd(o, x.neg ? NEG_INF : POS_INF));
    if (dec_is_zero(&mut x) && rd(o, ZERO_SYM) != 0) return arc.quasar_objc_retain(rd(o, ZERO_SYM));
    i64 style = rdi(o, STYLE);
    // The multiplier.
    u64 m = rd(o, MULT);
    if (m != 0) {
        i64 mv = bitcast::<i64>(dispatch.send0(m, sel("longLongValue")));
        f64 md = bitcast::<f64>(0);
        if (base.type_of(m) == base.TYPE_NUMBER && number.is_float(m)) {
            f64 val = (is_f ? number.float_value(v) : f64(number.int_value(v))) * number.float_value(m);
            x = dec_double(val);
        } else if (mv == 100 || mv == 1000 || mv == 10) {
            i64 shift = mv == 10 ? 1 : (mv == 100 ? 2 : 3);
            if (!dec_is_zero(&mut x)) x.exp = x.exp + shift;
        } else {
            f64 val = (is_f ? number.float_value(v) : f64(number.int_value(v))) * f64(mv);
            x = dec_double(val);
        }
    }
    buf.Buf b = buf.make();
    if (style == S_SPELLOUT) {
        {
        i64 keep = x.exp + rdi(o, MAX_FRAC);
        round_at(&mut x, keep, rdi(o, ROUNDING));
    }
        if (x.neg) buf.text(&mut b, "minus ");
        u64 whole = 0;
        for (i64 i = 0; i < x.exp && i < x.n; i++) whole = whole * 10 + u64(x.d[usize(i)]);
        for (i64 i = x.n; i < x.exp; i++) whole = whole * 10;
        words(&mut b, whole);
        if (x.n > x.exp) {
            buf.text(&mut b, " point");
            for (i64 i = x.exp; i < x.n; i++) {
                buf.byte(&mut b, ' ');
                buf.text(&mut b, small_word(i < 0 ? 0 : i64(x.d[usize(i)])));
            }
        }
        u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        return s;
    }
    if (style == S_ORDINAL) {
        {
        i64 keep = x.exp;
        round_at(&mut x, keep, rdi(o, ROUNDING));
    }
        Dec y = x;
        y.neg = false;
        if (x.neg && !dec_is_zero(&mut x)) string.utf8(rd(o, MINUS), &mut b);
        write_plain(o, &mut y, &mut b);
        i64 last2 = i64(digit_at(&mut y, -1)) * 10 + i64(digit_at(&mut y, 0));
        i64 last = last2 % 10;
        str suffix = "th";
        if (last2 < 11 || last2 > 13) {
            if (last == 1) suffix = "st";
            if (last == 2) suffix = "nd";
            if (last == 3) suffix = "rd";
        }
        buf.text(&mut b, suffix);
        u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        return s;
    }
    i64 exp10 = 0;
    i64 exp_digits = rdi(o, EXP_DIGITS);
    // The sign is the value's before rounding, as ICU writes it (-0.001
    // with no fraction digits is "-0").
    bool negative = x.neg;
    i64 max_int = rdi(o, MAX_INT);
    i64 min_int = rdi(o, MIN_INT);
    // TR35 engineering notation: more integer digits allowed than
    // required makes the exponent a multiple of the maximum, with
    // min-int + max-frac significant digits.
    bool eng = exp_digits > 0 && max_int > min_int && max_int > 1;
    if (exp_digits > 0 && !dec_is_zero(&mut x)) {
        if (eng) {
            i64 sig = min_int + rdi(o, MAX_FRAC);
            if (sig < 1) sig = 1;
            round_at(&mut x, sig, rdi(o, ROUNDING));
            exp10 = floor_div(x.exp - 1, max_int) * max_int;
        } else {
            i64 ints = min_int < 1 ? 1 : min_int;
            exp10 = x.exp - ints;
        }
        x.exp = x.exp - exp10;
    }
    if (rd(o, USE_SIG) != 0) {
        round_at(&mut x, rdi(o, MAX_SIG), rdi(o, ROUNDING));
    } else {
        i64 keep = x.exp + rdi(o, MAX_FRAC);
        round_at(&mut x, keep, rdi(o, ROUNDING));
    }
    if (exp_digits > 0 && !dec_is_zero(&mut x)) {
        // Rounding carried into a new digit (9.9999995 -> 10.000000).
        i64 limit = eng ? max_int : (min_int < 1 ? 1 : min_int);
        if (x.exp > limit) {
            i64 step = eng ? max_int : x.exp - limit;
            exp10 = exp10 + step;
            x.exp = x.exp - step;
        }
    }
    string.utf8(rd(o, negative ? NEG_PRE : POS_PRE), &mut b);
    if (rd(o, USE_SIG) != 0) {
        // Minimum significant digits: pad the fraction.
        i64 sig = x.n;
        i64 want = rdi(o, MIN_SIG);
        i64 save = rdi(o, MIN_FRAC);
        i64 fr = x.n - x.exp;
        if (sig < want) fr = fr + (want - sig);
        wri(o, MIN_FRAC, fr < 0 ? 0 : fr);
        write_plain(o, &mut x, &mut b);
        wri(o, MIN_FRAC, save);
    } else {
        write_plain(o, &mut x, &mut b);
    }
    if (exp_digits > 0) {
        string.utf8(rd(o, EXP_SYM), &mut b);
        if (exp10 < 0) {
            string.utf8(rd(o, MINUS), &mut b);
        } else if (rd(o, EXP_PLUS) != 0) {
            string.utf8(rd(o, PLUS), &mut b);
        }
        i64 a = exp10 < 0 ? -exp10 : exp10;
        u8[24] tmp = {};
        i64 k = 0;
        while (a > 0 || k < exp_digits) {
            tmp[usize(k)] = u8(a % 10);
            a = a / 10;
            k++;
        }
        for (i64 i = k - 1; i >= 0; i--) buf.byte(&mut b, '0' + tmp[usize(i)]);
    }
    string.utf8(rd(o, negative ? NEG_SUF : POS_SUF), &mut b);
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}

// ---- parsing --------------------------------------------------------------------------------

// Whether s at i starts with t (all of it); the length matched, or -1.
i64 starts(u64 s, i64 i, u64 t, bool fold) {
    if (t == 0) return 0;
    i64 tl = string.length(t);
    if (i + tl > string.length(s)) return -1;
    for (i64 k = 0; k < tl; k++) {
        u32 a = u32(string.at(s, i + k));
        u32 b = u32(string.at(t, k));
        if (fold) {
            if (a >= 0x41 && a <= 0x5a) a = a + 32;
            if (b >= 0x41 && b <= 0x5a) b = b + 32;
        }
        if (a != b) return -1;
    }
    return tl;
}
// The number s reads as (+1), or 0.
u64 parse(u64 o, u64 s) {
    if (!is_string(s)) return 0;
    bool lenient = rd(o, LENIENT) != 0;
    i64 n = string.length(s);
    i64 i = 0;
    if (lenient) {
        while (i < n && string.at(s, i) == 0x20) i++;
        while (n > i && string.at(s, n - 1) == 0x20) n--;
    }
    u64 sub = string.quasar_CFStringCreateWithSubstring(0, s, string.Range{.loc = i, .len = n - i});
    u64 r = parse_exact(o, sub, lenient);
    object.release(sub);
    return r;
}
u64 parse_exact(u64 o, u64 s, bool lenient) {
    i64 n = string.length(s);
    if (starts(s, 0, rd(o, NAN_SYM), false) == n && n > 0) return number.make_double(bitcast::<f64>(0x7ff8000000000000));
    if (starts(s, 0, rd(o, POS_INF), false) == n && n > 0) return number.make_double(bitcast::<f64>(0x7ff0000000000000));
    if (starts(s, 0, rd(o, NEG_INF), false) == n && n > 0) return number.make_double(bitcast::<f64>(0xfff0000000000000));
    if (rd(o, ZERO_SYM) != 0 && starts(s, 0, rd(o, ZERO_SYM), false) == n && n > 0) return number.make_int(0);
    // The negative form first (its prefix is usually the longer).
    bool neg = false;
    i64 i = 0;
    i64 end = n;
    i64 np = starts(s, 0, rd(o, NEG_PRE), false);
    u64 nsuf = rd(o, NEG_SUF);
    i64 nsl = nsuf == 0 ? 0 : string.length(nsuf);
    u64 psuf = rd(o, POS_SUF);
    i64 psl = psuf == 0 ? 0 : string.length(psuf);
    i64 pp = starts(s, 0, rd(o, POS_PRE), false);
    if (np > 0 && (pp < 0 || np > pp) && nsl <= n - np && starts(s, n - nsl, nsuf, false) == nsl) {
        neg = true;
        i = np;
        end = n - nsl;
    } else if (pp >= 0 && psl <= n - pp && starts(s, n - psl, psuf, false) == psl) {
        i = pp;
        end = n - psl;
    } else if (lenient) {
        if (i < n && string.at(s, i) == 0x2d) {
            neg = true;
            i++;
        }
        if (pp > 0) i = i + (starts(s, i, rd(o, POS_PRE), false) > 0 ? pp : 0);
        if (psl > 0 && psl <= end - i && starts(s, end - psl, psuf, false) == psl) end = end - psl;
    } else {
        return 0;
    }
    // Digits.
    Dec x = dec_zero();
    bool any = false;
    bool point = false;
    i64 frac = 0;
    i64 int_digits = 0;
    bool grouping = rd(o, GROUPING) != 0 || lenient;
    while (i < end) {
        u32 c = u32(string.at(s, i));
        if (c >= 0x30 && c <= 0x39) {
            any = true;
            if (x.n < 40) {
                x.d[usize(x.n)] = u8(c - 0x30);
                x.n++;
            } else if (!point) {
                int_digits++;
            }
            if (point) { frac++; } else { int_digits++; }
            i++;
            continue;
        }
        i64 ds = starts(s, i, rd(o, DEC_SEP), false);
        if (ds > 0 && !point && rd(o, FLOATS) != 0) {
            point = true;
            i = i + ds;
            continue;
        }
        i64 gs = starts(s, i, rd(o, GRP_SEP), false);
        if (gs > 0 && grouping && !point && any) {
            i = i + gs;
            continue;
        }
        break;
    }
    if (!any) return 0;
    i64 e10 = 0;
    if (i < end) {
        i64 es = starts(s, i, rd(o, EXP_SYM), true);
        if (es <= 0 || rdi(o, STYLE) != S_SCIENTIFIC) return 0;
        i = i + es;
        bool eneg = false;
        if (i < end && string.at(s, i) == 0x2d) {
            eneg = true;
            i++;
        } else if (i < end && string.at(s, i) == 0x2b) {
            i++;
        }
        bool edig = false;
        while (i < end && string.at(s, i) >= 0x30 && string.at(s, i) <= 0x39) {
            if (e10 < 10000) e10 = e10 * 10 + i64(string.at(s, i) - 0x30);
            edig = true;
            i++;
        }
        if (!edig) return 0;
        if (eneg) e10 = -e10;
    }
    if (i != end) return 0;
    x.exp = int_digits + e10;
    x.neg = neg;
    // The multiplier divides.
    i64 div = 0;
    u64 m = rd(o, MULT);
    if (m != 0) {
        i64 mv = bitcast::<i64>(dispatch.send0(m, sel("longLongValue")));
        if (mv == 100) div = 2;
        if (mv == 1000) div = 3;
        if (mv == 10) div = 1;
    }
    x.exp = x.exp - div;
    trim(&mut x);
    u64 r = 0;
    // An integer when there is no fraction and it fits in 64 bits.
    bool fits = x.n <= x.exp && x.exp <= 19;
    u64 uv = 0;
    if (fits) {
        for (i64 k = 0; k < x.exp && fits; k++) {
            u64 dg = k < x.n ? u64(x.d[usize(k)]) : 0;
            if (uv > (0xffffffffffffffff - dg) / 10) {
                fits = false;
            } else {
                uv = uv * 10 + dg;
            }
        }
        if (fits && uv > (neg ? 0x8000000000000000 : 0x7fffffffffffffff)) fits = false;
    }
    if (fits) {
        i64 v = uv == 0x8000000000000000 ? bitcast::<i64>(uv) : (neg ? -bitcast::<i64>(uv) : bitcast::<i64>(uv));
        r = number.make_int(v);
    } else {
        buf.Buf t = buf.make();
        if (neg) buf.byte(&mut t, '-');
        buf.text(&mut t, "0.");
        if (x.n == 0) buf.byte(&mut t, '0');
        for (i64 k = 0; k < x.n; k++) buf.byte(&mut t, '0' + x.d[usize(k)]);
        buf.text(&mut t, "e");
        buf.signed(&mut t, x.exp);
        u64 ts = string.from_bytes(t.p, t.len, string.ENC_UTF8);
        buf.release(&mut t);
        r = number.make_double(string.quasar_CFStringGetDoubleValue(ts));
        object.release(ts);
    }
    // minimum and maximum.
    u64 lo = rd(o, MINIMUM);
    u64 hi = rd(o, MAXIMUM);
    if ((lo != 0 && number.compare(r, lo) < 0) || (hi != 0 && number.compare(r, hi) > 0)) {
        object.release(r);
        return 0;
    }
    return r;
}

// ---- NSNumberFormatter methods ---------------------------------------------------------------

extern "C" u64 quasar_NSNumberFormatter_stringFromNumber(u64 o, u64 cmd, u64 v) {
    if (v == 0) return 0;
    u64 s = format(o, v);
    return s == 0 ? 0 : fbase.ar(s);
}
extern "C" u64 quasar_NSNumberFormatter_stringForObjectValue(u64 o, u64 cmd, u64 v) {
    if (v == 0) return 0;
    u64 s = format(o, v);
    return s == 0 ? 0 : fbase.ar(s);
}
extern "C" u64 quasar_NSNumberFormatter_numberFromString(u64 o, u64 cmd, u64 s) {
    u64 r = parse(o, s);
    return r == 0 ? 0 : fbase.ar(r);
}
extern "C" u8 quasar_NSNumberFormatter_getObjectValue(u64 o, u64 cmd, u64 out, u64 s, u64 err) {
    u64 r = parse(o, s);
    if (r == 0) {
        if (err != 0) base.store64(err, fbase.ar(string.from_str("Invalid number")));
        return 0;
    }
    if (out != 0) base.store64(out, fbase.ar(r)); else object.release(r);
    return 1;
}
extern "C" u64 quasar_NSNumberFormatter_localizedString(u64 c, u64 cmd, u64 v, u64 style) {
    u64 o = nsobject.create(c, 0);
    o = quasar_NSNumberFormatter_init(o, 0);
    apply_style(o, bitcast::<i64>(style));
    u64 s = format(o, v);
    arc.quasar_objc_release(o);
    return s == 0 ? 0 : fbase.ar(s);
}
extern "C" u64 quasar_NSNumberFormatter_numberStyle(u64 o, u64 cmd) { return rd(o, STYLE); }
extern "C" void quasar_NSNumberFormatter_setNumberStyle(u64 o, u64 cmd, u64 s) {
    i64 st = bitcast::<i64>(s);
    if (st < 0 || st > 10 || st == 7) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSNumberFormatter setNumberStyle:]: unknown style");
    apply_style(o, st);
}
extern "C" u64 quasar_NSNumberFormatter_positiveFormat(u64 o, u64 cmd) { return rd(o, POS_FMT); }
extern "C" void quasar_NSNumberFormatter_setPositiveFormat(u64 o, u64 cmd, u64 p) {
    if (!is_string(p) || !apply_pattern(o, p)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSNumberFormatter setPositiveFormat:]: a malformed format");
    set_str(o, POS_FMT, p);
}
extern "C" u64 quasar_NSNumberFormatter_negativeFormat(u64 o, u64 cmd) {
    if (rd(o, NEG_FMT) != 0) return rd(o, NEG_FMT);
    buf.Buf b = buf.make();
    string.utf8(rd(o, MINUS), &mut b);
    if (rd(o, POS_FMT) != 0) string.utf8(rd(o, POS_FMT), &mut b);
    return fbase.ar(string.from_bytes(b.p, b.len, string.ENC_UTF8));
}
extern "C" void quasar_NSNumberFormatter_setNegativeFormat(u64 o, u64 cmd, u64 p) {
    if (!is_string(p) || !apply_negative(o, p)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSNumberFormatter setNegativeFormat:]: a malformed format");
    set_str(o, NEG_FMT, p);
}
extern "C" void quasar_NSNumberFormatter_setFormat(u64 o, u64 cmd, u64 p) { quasar_NSNumberFormatter_setPositiveFormat(o, cmd, p); }

// Integer and string properties, by offset.
u64 get_int(u64 o, u64 off) { return rd(o, off); }
extern "C" u64 quasar_NSNumberFormatter_minimumIntegerDigits(u64 o, u64 cmd) { return rd(o, MIN_INT); }
extern "C" void quasar_NSNumberFormatter_setMinimumIntegerDigits(u64 o, u64 cmd, u64 v) { wr(o, MIN_INT, v); }
extern "C" u64 quasar_NSNumberFormatter_maximumIntegerDigits(u64 o, u64 cmd) { return rd(o, MAX_INT); }
extern "C" void quasar_NSNumberFormatter_setMaximumIntegerDigits(u64 o, u64 cmd, u64 v) { wr(o, MAX_INT, v); }
extern "C" u64 quasar_NSNumberFormatter_minimumFractionDigits(u64 o, u64 cmd) { return rd(o, MIN_FRAC); }
extern "C" void quasar_NSNumberFormatter_setMinimumFractionDigits(u64 o, u64 cmd, u64 v) {
    wr(o, MIN_FRAC, v);
    if (rdi(o, MAX_FRAC) < bitcast::<i64>(v)) wr(o, MAX_FRAC, v);
}
extern "C" u64 quasar_NSNumberFormatter_maximumFractionDigits(u64 o, u64 cmd) { return rd(o, MAX_FRAC); }
extern "C" void quasar_NSNumberFormatter_setMaximumFractionDigits(u64 o, u64 cmd, u64 v) {
    wr(o, MAX_FRAC, v);
    if (rdi(o, MIN_FRAC) > bitcast::<i64>(v)) wr(o, MIN_FRAC, v);
}
extern "C" u8 quasar_NSNumberFormatter_usesGroupingSeparator(u64 o, u64 cmd) { return u8(rd(o, GROUPING)); }
extern "C" void quasar_NSNumberFormatter_setUsesGroupingSeparator(u64 o, u64 cmd, u8 v) { wr(o, GROUPING, v != 0 ? 1 : 0); }
extern "C" u64 quasar_NSNumberFormatter_groupingSize(u64 o, u64 cmd) { return rd(o, GSIZE); }
extern "C" void quasar_NSNumberFormatter_setGroupingSize(u64 o, u64 cmd, u64 v) {
    wr(o, GSIZE, v);
    wr(o, GSIZE2, v);
}
extern "C" u64 quasar_NSNumberFormatter_secondaryGroupingSize(u64 o, u64 cmd) { return rd(o, GSIZE2); }
extern "C" void quasar_NSNumberFormatter_setSecondaryGroupingSize(u64 o, u64 cmd, u64 v) { wr(o, GSIZE2, v); }
extern "C" u64 quasar_NSNumberFormatter_roundingMode(u64 o, u64 cmd) { return rd(o, ROUNDING); }
extern "C" void quasar_NSNumberFormatter_setRoundingMode(u64 o, u64 cmd, u64 v) {
    if (v > 6) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSNumberFormatter setRoundingMode:]: unknown mode");
    wr(o, ROUNDING, v);
}
extern "C" u8 quasar_NSNumberFormatter_usesSignificantDigits(u64 o, u64 cmd) { return u8(rd(o, USE_SIG)); }
extern "C" void quasar_NSNumberFormatter_setUsesSignificantDigits(u64 o, u64 cmd, u8 v) { wr(o, USE_SIG, v != 0 ? 1 : 0); }
extern "C" u64 quasar_NSNumberFormatter_minimumSignificantDigits(u64 o, u64 cmd) { return rd(o, MIN_SIG); }
extern "C" void quasar_NSNumberFormatter_setMinimumSignificantDigits(u64 o, u64 cmd, u64 v) {
    wr(o, MIN_SIG, v);
    wr(o, USE_SIG, 1);
}
extern "C" u64 quasar_NSNumberFormatter_maximumSignificantDigits(u64 o, u64 cmd) { return rd(o, MAX_SIG); }
extern "C" void quasar_NSNumberFormatter_setMaximumSignificantDigits(u64 o, u64 cmd, u64 v) {
    wr(o, MAX_SIG, v);
    wr(o, USE_SIG, 1);
}
extern "C" u8 quasar_NSNumberFormatter_alwaysShowsDecimalSeparator(u64 o, u64 cmd) { return u8(rd(o, SHOW_POINT)); }
extern "C" void quasar_NSNumberFormatter_setAlwaysShowsDecimalSeparator(u64 o, u64 cmd, u8 v) { wr(o, SHOW_POINT, v != 0 ? 1 : 0); }
extern "C" u8 quasar_NSNumberFormatter_isLenient(u64 o, u64 cmd) { return u8(rd(o, LENIENT)); }
extern "C" void quasar_NSNumberFormatter_setLenient(u64 o, u64 cmd, u8 v) { wr(o, LENIENT, v != 0 ? 1 : 0); }
extern "C" u8 quasar_NSNumberFormatter_allowsFloats(u64 o, u64 cmd) { return u8(rd(o, FLOATS)); }
extern "C" void quasar_NSNumberFormatter_setAllowsFloats(u64 o, u64 cmd, u8 v) { wr(o, FLOATS, v != 0 ? 1 : 0); }
extern "C" u64 quasar_NSNumberFormatter_multiplier(u64 o, u64 cmd) { return rd(o, MULT); }
extern "C" void quasar_NSNumberFormatter_setMultiplier(u64 o, u64 cmd, u64 v) { set_obj(o, MULT, v); }
extern "C" u64 quasar_NSNumberFormatter_minimum(u64 o, u64 cmd) { return rd(o, MINIMUM); }
extern "C" void quasar_NSNumberFormatter_setMinimum(u64 o, u64 cmd, u64 v) { set_obj(o, MINIMUM, v); }
extern "C" u64 quasar_NSNumberFormatter_maximum(u64 o, u64 cmd) { return rd(o, MAXIMUM); }
extern "C" void quasar_NSNumberFormatter_setMaximum(u64 o, u64 cmd, u64 v) { set_obj(o, MAXIMUM, v); }
extern "C" u64 quasar_NSNumberFormatter_locale(u64 o, u64 cmd) { return rd(o, LOCALE); }
extern "C" void quasar_NSNumberFormatter_setLocale(u64 o, u64 cmd, u64 v) { set_obj(o, LOCALE, v); }

// String properties: the getter returns the slot; the setter replaces it
// and, for symbols that appear in the prefix or suffix, reapplies the
// current format.
u64 sget(u64 o, u64 off) { return rd(o, off); }
void sset(u64 o, u64 off, u64 v, bool reformat) {
    set_str(o, off, v);
    if (reformat && rd(o, POS_FMT) != 0) {
        u64 p = arc.quasar_objc_retain(rd(o, POS_FMT));
        bool ok = apply_pattern(o, p);
        arc.quasar_objc_release(p);
    }
}
extern "C" u64 quasar_NSNumberFormatter_positivePrefix(u64 o, u64 cmd) { return sget(o, POS_PRE); }
extern "C" void quasar_NSNumberFormatter_setPositivePrefix(u64 o, u64 cmd, u64 v) { sset(o, POS_PRE, v, false); }
extern "C" u64 quasar_NSNumberFormatter_positiveSuffix(u64 o, u64 cmd) { return sget(o, POS_SUF); }
extern "C" void quasar_NSNumberFormatter_setPositiveSuffix(u64 o, u64 cmd, u64 v) { sset(o, POS_SUF, v, false); }
extern "C" u64 quasar_NSNumberFormatter_negativePrefix(u64 o, u64 cmd) { return sget(o, NEG_PRE); }
extern "C" void quasar_NSNumberFormatter_setNegativePrefix(u64 o, u64 cmd, u64 v) { sset(o, NEG_PRE, v, false); }
extern "C" u64 quasar_NSNumberFormatter_negativeSuffix(u64 o, u64 cmd) { return sget(o, NEG_SUF); }
extern "C" void quasar_NSNumberFormatter_setNegativeSuffix(u64 o, u64 cmd, u64 v) { sset(o, NEG_SUF, v, false); }
extern "C" u64 quasar_NSNumberFormatter_decimalSeparator(u64 o, u64 cmd) { return sget(o, DEC_SEP); }
extern "C" void quasar_NSNumberFormatter_setDecimalSeparator(u64 o, u64 cmd, u64 v) { sset(o, DEC_SEP, v, false); }
extern "C" u64 quasar_NSNumberFormatter_groupingSeparator(u64 o, u64 cmd) { return sget(o, GRP_SEP); }
extern "C" void quasar_NSNumberFormatter_setGroupingSeparator(u64 o, u64 cmd, u64 v) { sset(o, GRP_SEP, v, false); }
extern "C" u64 quasar_NSNumberFormatter_currencySymbol(u64 o, u64 cmd) { return sget(o, CUR_SYM); }
extern "C" void quasar_NSNumberFormatter_setCurrencySymbol(u64 o, u64 cmd, u64 v) { sset(o, CUR_SYM, v, true); }
extern "C" u64 quasar_NSNumberFormatter_currencyCode(u64 o, u64 cmd) { return sget(o, CUR_CODE); }
str<'static> symbol_for(u64 code, i64& digits) {
    *digits = 2;
    if (string.equal(code, fbase.ar(string.from_str("USD")))) return "$";
    if (string.equal(code, fbase.ar(string.from_str("EUR")))) return "\u{20ac}";
    if (string.equal(code, fbase.ar(string.from_str("GBP")))) return "\u{a3}";
    if (string.equal(code, fbase.ar(string.from_str("JPY")))) {
        *digits = 0;
        return "\u{a5}";
    }
    return "";
}
extern "C" void quasar_NSNumberFormatter_setCurrencyCode(u64 o, u64 cmd, u64 v) {
    if (!is_string(v)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSNumberFormatter setCurrencyCode:]: not a string");
    set_str(o, CUR_CODE, v);
    i64 digits = 2;
    str sym = symbol_for(v, &mut digits);
    if (sym.len == 0) {
        set_str(o, CUR_SYM, v);
    } else {
        set_lit(o, CUR_SYM, sym);
    }
    i64 st = rdi(o, STYLE);
    if (st == S_CURRENCY || st == S_CURRENCY_ISO || st == S_CURRENCY_PLURAL || st == S_CURRENCY_ACCOUNTING) {
        sset(o, CUR_SYM, rd(o, CUR_SYM), true);
        wri(o, MIN_FRAC, digits);
        wri(o, MAX_FRAC, digits);
    }
}
extern "C" u64 quasar_NSNumberFormatter_percentSymbol(u64 o, u64 cmd) { return sget(o, PCT_SYM); }
extern "C" void quasar_NSNumberFormatter_setPercentSymbol(u64 o, u64 cmd, u64 v) { sset(o, PCT_SYM, v, true); }
extern "C" u64 quasar_NSNumberFormatter_nilSymbol(u64 o, u64 cmd) { return sget(o, NIL_SYM); }
extern "C" void quasar_NSNumberFormatter_setNilSymbol(u64 o, u64 cmd, u64 v) { sset(o, NIL_SYM, v, false); }
extern "C" u64 quasar_NSNumberFormatter_zeroSymbol(u64 o, u64 cmd) { return sget(o, ZERO_SYM); }
extern "C" void quasar_NSNumberFormatter_setZeroSymbol(u64 o, u64 cmd, u64 v) { sset(o, ZERO_SYM, v, false); }
extern "C" u64 quasar_NSNumberFormatter_notANumberSymbol(u64 o, u64 cmd) { return sget(o, NAN_SYM); }
extern "C" void quasar_NSNumberFormatter_setNotANumberSymbol(u64 o, u64 cmd, u64 v) { sset(o, NAN_SYM, v, false); }
extern "C" u64 quasar_NSNumberFormatter_positiveInfinitySymbol(u64 o, u64 cmd) { return sget(o, POS_INF); }
extern "C" void quasar_NSNumberFormatter_setPositiveInfinitySymbol(u64 o, u64 cmd, u64 v) { sset(o, POS_INF, v, false); }
extern "C" u64 quasar_NSNumberFormatter_negativeInfinitySymbol(u64 o, u64 cmd) { return sget(o, NEG_INF); }
extern "C" void quasar_NSNumberFormatter_setNegativeInfinitySymbol(u64 o, u64 cmd, u64 v) { sset(o, NEG_INF, v, false); }
extern "C" u64 quasar_NSNumberFormatter_minusSign(u64 o, u64 cmd) { return sget(o, MINUS); }
extern "C" void quasar_NSNumberFormatter_setMinusSign(u64 o, u64 cmd, u64 v) { sset(o, MINUS, v, true); }
extern "C" u64 quasar_NSNumberFormatter_plusSign(u64 o, u64 cmd) { return sget(o, PLUS); }
extern "C" void quasar_NSNumberFormatter_setPlusSign(u64 o, u64 cmd, u64 v) { sset(o, PLUS, v, false); }
extern "C" u64 quasar_NSNumberFormatter_exponentSymbol(u64 o, u64 cmd) { return sget(o, EXP_SYM); }
extern "C" void quasar_NSNumberFormatter_setExponentSymbol(u64 o, u64 cmd, u64 v) { sset(o, EXP_SYM, v, false); }

// ---- NSByteCountFormatter -------------------------------------------------------------------
//
// 88 bytes: +8 allowed units, +16 count style, +24 allowsNonnumericFormatting,
// +32 includesUnit, +40 includesCount, +48 includesActualByteCount, +56
// adaptive, +64 zeroPadsFractionDigits, +72 formattingContext (kept).

extern "C" u64 quasar_NSByteCountFormatter_init(u64 o, u64 cmd) {
    wr(o, 24, 1);
    wr(o, 32, 1);
    wr(o, 40, 1);
    wr(o, 56, 1);
    return o;
}
// The text for count bytes (+1).
u64 bytes_text(u64 o, i64 count) {
    u64 style = rd(o, 16);
    u64 kilo = style == 1 || style == 3 ? 1024 : 1000;
    u64 allowed = rd(o, 8);
    if (allowed == 0) allowed = 0xffff;
    str[9] names = {"bytes", "KB", "MB", "GB", "TB", "PB", "EB", "ZB", "YB"};
    u64 mag = count < 0 ? bitcast::<u64>(-(count + 1)) + 1 : bitcast::<u64>(count);
    // The largest allowed unit not above the count (the smallest allowed
    // when the count is below all of them).
    i64 unit = -1;
    f64 scale = 1.0;
    f64 sc = 1.0;
    for (i64 k = 0; k < 9; k++) {
        u64 bitv = k == 8 ? 0xff00 : (u64(1) << u64(k));
        if ((allowed & bitv) != 0) {
            if (unit < 0 || f64(mag) >= sc) {
                unit = k;
                scale = sc;
            }
        }
        sc = sc * f64(kilo);
    }
    if (unit < 0) unit = 0;
    // A count that rounds up to the next unit's size moves to it when
    // that unit is allowed (999,999 bytes is "1 MB", not "1,000 KB").
    i64 fr0 = rd(o, 56) == 0 ? 0 : (unit >= 3 ? 2 : (unit == 2 ? 1 : 0));
    if (unit > 0 && unit < 8) {
        u64 nbit = unit + 1 == 8 ? 0xff00 : (u64(1) << u64(unit + 1));
        f64 q = f64(mag) / scale;
        f64 p10 = 1.0;
        for (i64 k = 0; k < fr0; k++) p10 = p10 * 10.0;
        f64 rounded = f64(i64(q * p10 + 0.5)) / p10;
        if ((allowed & nbit) != 0 && rounded >= f64(kilo)) {
            unit = unit + 1;
            scale = scale * f64(kilo);
        }
    }
    buf.Buf b = buf.make();
    bool unit_shown = rd(o, 32) != 0;
    bool count_shown = rd(o, 40) != 0;
    if (count == 0 && rd(o, 24) != 0 && count_shown) {
        buf.text(&mut b, "Zero");
        if (unit_shown) {
            buf.byte(&mut b, ' ');
            buf.text(&mut b, unit == 0 ? "bytes" : names[usize(unit)]);
        }
    } else {
        i64 frac = 0;
        if (rd(o, 56) != 0) {
            if (unit >= 3) frac = 2;
            if (unit == 2) frac = 1;
        }
        Dec x = dec_double(f64(mag) / scale);
        if (unit == 0) x = dec_int(bitcast::<i64>(mag));
        {
        i64 keep = x.exp + frac;
        round_at(&mut x, keep, 4);
    }
        bool one = x.n == 1 && x.exp == 1 && x.d[0] == 1;
        if (count_shown) {
            if (count < 0) buf.byte(&mut b, '-');
            i64 int_len = x.exp > 0 ? x.exp : 0;
            if (int_len == 0) buf.byte(&mut b, '0');
            for (i64 k = 0; k < int_len; k++) {
                u8 dg = k < x.n ? x.d[usize(k)] : 0;
                buf.byte(&mut b, '0' + dg);
                i64 left = int_len - 1 - k;
                if (left > 0 && left % 3 == 0) buf.byte(&mut b, ',');
            }
            i64 shown = x.n - x.exp;
            if (shown < 0) shown = 0;
            if (rd(o, 64) != 0) shown = frac;
            if (shown > 0) {
                buf.byte(&mut b, '.');
                for (i64 j = 1; j <= shown; j++) {
                    i64 idx = x.exp - 1 + j;
                    u8 dg = idx >= 0 && idx < x.n ? x.d[usize(idx)] : 0;
                    buf.byte(&mut b, '0' + dg);
                }
            }
        }
        if (unit_shown) {
            if (count_shown) buf.byte(&mut b, ' ');
            if (unit == 0) {
                buf.text(&mut b, one && count >= 0 ? "byte" : "bytes");
            } else {
                buf.text(&mut b, names[usize(unit)]);
            }
        }
    }
    if (rd(o, 48) != 0 && unit > 0) {
        buf.text(&mut b, " (");
        u8[24] tmp = {};
        i64 k = 0;
        u64 a = mag;
        while (a > 0 || k == 0) {
            tmp[usize(k)] = u8(a % 10);
            a = a / 10;
            k++;
        }
        if (count < 0) buf.byte(&mut b, '-');
        for (i64 i = k - 1; i >= 0; i--) {
            buf.byte(&mut b, '0' + tmp[usize(i)]);
            if (i > 0 && i % 3 == 0) buf.byte(&mut b, ',');
        }
        buf.text(&mut b, mag == 1 ? " byte)" : " bytes)");
    }
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}
extern "C" u64 quasar_NSByteCountFormatter_stringFromByteCount(u64 o, u64 cmd, i64 n) { return fbase.ar(bytes_text(o, n)); }
extern "C" u64 quasar_NSByteCountFormatter_stringForObjectValue(u64 o, u64 cmd, u64 v) {
    if (v == 0 || !fbase.kind_of(v, fbase.cls(fbase.NSNUMBER))) return 0;
    return fbase.ar(bytes_text(o, bitcast::<i64>(dispatch.send0(v, sel("longLongValue")))));
}
extern "C" u64 quasar_NSByteCountFormatter_classString(u64 c, u64 cmd, i64 n, u64 style) {
    u64 o = nsobject.create(c, 0);
    o = quasar_NSByteCountFormatter_init(o, 0);
    wr(o, 16, style);
    u64 s = bytes_text(o, n);
    arc.quasar_objc_release(o);
    return fbase.ar(s);
}
extern "C" u64 quasar_NSByteCountFormatter_get8(u64 o, u64 cmd) { return rd(o, 8); }
extern "C" void quasar_NSByteCountFormatter_set8(u64 o, u64 cmd, u64 v) { wr(o, 8, v); }
extern "C" u64 quasar_NSByteCountFormatter_get16(u64 o, u64 cmd) { return rd(o, 16); }
extern "C" void quasar_NSByteCountFormatter_set16(u64 o, u64 cmd, u64 v) {
    if (v > 3) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSByteCountFormatter setCountStyle:]: unknown style");
    wr(o, 16, v);
}
extern "C" u8 quasar_NSByteCountFormatter_get24(u64 o, u64 cmd) { return u8(rd(o, 24)); }
extern "C" void quasar_NSByteCountFormatter_set24(u64 o, u64 cmd, u8 v) { wr(o, 24, v != 0 ? 1 : 0); }
extern "C" u8 quasar_NSByteCountFormatter_get32(u64 o, u64 cmd) { return u8(rd(o, 32)); }
extern "C" void quasar_NSByteCountFormatter_set32(u64 o, u64 cmd, u8 v) { wr(o, 32, v != 0 ? 1 : 0); }
extern "C" u8 quasar_NSByteCountFormatter_get40(u64 o, u64 cmd) { return u8(rd(o, 40)); }
extern "C" void quasar_NSByteCountFormatter_set40(u64 o, u64 cmd, u8 v) { wr(o, 40, v != 0 ? 1 : 0); }
extern "C" u8 quasar_NSByteCountFormatter_get48(u64 o, u64 cmd) { return u8(rd(o, 48)); }
extern "C" void quasar_NSByteCountFormatter_set48(u64 o, u64 cmd, u8 v) { wr(o, 48, v != 0 ? 1 : 0); }
extern "C" u8 quasar_NSByteCountFormatter_get56(u64 o, u64 cmd) { return u8(rd(o, 56)); }
extern "C" void quasar_NSByteCountFormatter_set56(u64 o, u64 cmd, u8 v) { wr(o, 56, v != 0 ? 1 : 0); }
extern "C" u8 quasar_NSByteCountFormatter_get64(u64 o, u64 cmd) { return u8(rd(o, 64)); }
extern "C" void quasar_NSByteCountFormatter_set64(u64 o, u64 cmd, u8 v) { wr(o, 64, v != 0 ? 1 : 0); }

public void install() {
    u64 nf = fbase.cls(fbase.NSFORMATTER);
    u64 c = fbase.define("NSNumberFormatter", nf, 0, u32(SIZE));
    u64 bc = fbase.define("NSByteCountFormatter", nf, 0, 88);
    unsafe {
        C_NUMBER = c;
        C_BYTES = bc;
    }
    fbase.set_cls(fbase.NSNUMBERFORMATTER, c);
    fbase.set_cls(fbase.NSBYTECOUNTFORMATTER, bc);
    fbase.im(c, "init", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_init));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSNumberFormatter_dealloc));
    fbase.im(c, "stringFromNumber:", "@24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_stringFromNumber));
    fbase.im(c, "stringForObjectValue:", "@24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_stringForObjectValue));
    fbase.im(c, "numberFromString:", "@24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_numberFromString));
    fbase.im(c, "getObjectValue:forString:errorDescription:", "c40@0:8^@16@24^@32", base.fn_addr(quasar_NSNumberFormatter_getObjectValue));
    fbase.cm(c, "localizedStringFromNumber:numberStyle:", "@32@0:8@16Q24", base.fn_addr(quasar_NSNumberFormatter_localizedString));
    fbase.im(c, "numberStyle", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_numberStyle));
    fbase.im(c, "setNumberStyle:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setNumberStyle));
    fbase.im(c, "positiveFormat", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_positiveFormat));
    fbase.im(c, "setPositiveFormat:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setPositiveFormat));
    fbase.im(c, "negativeFormat", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_negativeFormat));
    fbase.im(c, "setNegativeFormat:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setNegativeFormat));
    fbase.im(c, "format", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_positiveFormat));
    fbase.im(c, "setFormat:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setFormat));
    fbase.im(c, "minimumIntegerDigits", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_minimumIntegerDigits));
    fbase.im(c, "setMinimumIntegerDigits:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setMinimumIntegerDigits));
    fbase.im(c, "maximumIntegerDigits", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_maximumIntegerDigits));
    fbase.im(c, "setMaximumIntegerDigits:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setMaximumIntegerDigits));
    fbase.im(c, "minimumFractionDigits", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_minimumFractionDigits));
    fbase.im(c, "setMinimumFractionDigits:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setMinimumFractionDigits));
    fbase.im(c, "maximumFractionDigits", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_maximumFractionDigits));
    fbase.im(c, "setMaximumFractionDigits:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setMaximumFractionDigits));
    fbase.im(c, "usesGroupingSeparator", "c16@0:8", base.fn_addr(quasar_NSNumberFormatter_usesGroupingSeparator));
    fbase.im(c, "setUsesGroupingSeparator:", "v20@0:8c16", base.fn_addr(quasar_NSNumberFormatter_setUsesGroupingSeparator));
    fbase.im(c, "groupingSize", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_groupingSize));
    fbase.im(c, "setGroupingSize:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setGroupingSize));
    fbase.im(c, "secondaryGroupingSize", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_secondaryGroupingSize));
    fbase.im(c, "setSecondaryGroupingSize:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setSecondaryGroupingSize));
    fbase.im(c, "roundingMode", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_roundingMode));
    fbase.im(c, "setRoundingMode:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setRoundingMode));
    fbase.im(c, "usesSignificantDigits", "c16@0:8", base.fn_addr(quasar_NSNumberFormatter_usesSignificantDigits));
    fbase.im(c, "setUsesSignificantDigits:", "v20@0:8c16", base.fn_addr(quasar_NSNumberFormatter_setUsesSignificantDigits));
    fbase.im(c, "minimumSignificantDigits", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_minimumSignificantDigits));
    fbase.im(c, "setMinimumSignificantDigits:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setMinimumSignificantDigits));
    fbase.im(c, "maximumSignificantDigits", "Q16@0:8", base.fn_addr(quasar_NSNumberFormatter_maximumSignificantDigits));
    fbase.im(c, "setMaximumSignificantDigits:", "v24@0:8Q16", base.fn_addr(quasar_NSNumberFormatter_setMaximumSignificantDigits));
    fbase.im(c, "alwaysShowsDecimalSeparator", "c16@0:8", base.fn_addr(quasar_NSNumberFormatter_alwaysShowsDecimalSeparator));
    fbase.im(c, "setAlwaysShowsDecimalSeparator:", "v20@0:8c16", base.fn_addr(quasar_NSNumberFormatter_setAlwaysShowsDecimalSeparator));
    fbase.im(c, "isLenient", "c16@0:8", base.fn_addr(quasar_NSNumberFormatter_isLenient));
    fbase.im(c, "setLenient:", "v20@0:8c16", base.fn_addr(quasar_NSNumberFormatter_setLenient));
    fbase.im(c, "allowsFloats", "c16@0:8", base.fn_addr(quasar_NSNumberFormatter_allowsFloats));
    fbase.im(c, "setAllowsFloats:", "v20@0:8c16", base.fn_addr(quasar_NSNumberFormatter_setAllowsFloats));
    fbase.im(c, "multiplier", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_multiplier));
    fbase.im(c, "setMultiplier:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setMultiplier));
    fbase.im(c, "minimum", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_minimum));
    fbase.im(c, "setMinimum:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setMinimum));
    fbase.im(c, "maximum", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_maximum));
    fbase.im(c, "setMaximum:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setMaximum));
    fbase.im(c, "locale", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_locale));
    fbase.im(c, "setLocale:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setLocale));
    fbase.im(c, "positivePrefix", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_positivePrefix));
    fbase.im(c, "setPositivePrefix:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setPositivePrefix));
    fbase.im(c, "positiveSuffix", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_positiveSuffix));
    fbase.im(c, "setPositiveSuffix:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setPositiveSuffix));
    fbase.im(c, "negativePrefix", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_negativePrefix));
    fbase.im(c, "setNegativePrefix:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setNegativePrefix));
    fbase.im(c, "negativeSuffix", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_negativeSuffix));
    fbase.im(c, "setNegativeSuffix:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setNegativeSuffix));
    fbase.im(c, "decimalSeparator", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_decimalSeparator));
    fbase.im(c, "setDecimalSeparator:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setDecimalSeparator));
    fbase.im(c, "groupingSeparator", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_groupingSeparator));
    fbase.im(c, "setGroupingSeparator:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setGroupingSeparator));
    fbase.im(c, "currencySymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_currencySymbol));
    fbase.im(c, "setCurrencySymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setCurrencySymbol));
    fbase.im(c, "currencyCode", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_currencyCode));
    fbase.im(c, "setCurrencyCode:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setCurrencyCode));
    fbase.im(c, "percentSymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_percentSymbol));
    fbase.im(c, "setPercentSymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setPercentSymbol));
    fbase.im(c, "nilSymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_nilSymbol));
    fbase.im(c, "setNilSymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setNilSymbol));
    fbase.im(c, "zeroSymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_zeroSymbol));
    fbase.im(c, "setZeroSymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setZeroSymbol));
    fbase.im(c, "notANumberSymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_notANumberSymbol));
    fbase.im(c, "setNotANumberSymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setNotANumberSymbol));
    fbase.im(c, "positiveInfinitySymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_positiveInfinitySymbol));
    fbase.im(c, "setPositiveInfinitySymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setPositiveInfinitySymbol));
    fbase.im(c, "negativeInfinitySymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_negativeInfinitySymbol));
    fbase.im(c, "setNegativeInfinitySymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setNegativeInfinitySymbol));
    fbase.im(c, "minusSign", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_minusSign));
    fbase.im(c, "setMinusSign:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setMinusSign));
    fbase.im(c, "plusSign", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_plusSign));
    fbase.im(c, "setPlusSign:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setPlusSign));
    fbase.im(c, "exponentSymbol", "@16@0:8", base.fn_addr(quasar_NSNumberFormatter_exponentSymbol));
    fbase.im(c, "setExponentSymbol:", "v24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_setExponentSymbol));

    fbase.im(bc, "init", "@16@0:8", base.fn_addr(quasar_NSByteCountFormatter_init));
    fbase.im(bc, "stringFromByteCount:", "@24@0:8q16", base.fn_addr(quasar_NSByteCountFormatter_stringFromByteCount));
    fbase.im(bc, "stringForObjectValue:", "@24@0:8@16", base.fn_addr(quasar_NSByteCountFormatter_stringForObjectValue));
    fbase.cm(bc, "stringFromByteCount:countStyle:", "@32@0:8q16q24", base.fn_addr(quasar_NSByteCountFormatter_classString));
    fbase.im(bc, "allowedUnits", "Q16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get8));
    fbase.im(bc, "setAllowedUnits:", "v24@0:8Q16", base.fn_addr(quasar_NSByteCountFormatter_set8));
    fbase.im(bc, "countStyle", "q16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get16));
    fbase.im(bc, "setCountStyle:", "v24@0:8q16", base.fn_addr(quasar_NSByteCountFormatter_set16));
    fbase.im(bc, "allowsNonnumericFormatting", "c16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get24));
    fbase.im(bc, "setAllowsNonnumericFormatting:", "v20@0:8c16", base.fn_addr(quasar_NSByteCountFormatter_set24));
    fbase.im(bc, "includesUnit", "c16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get32));
    fbase.im(bc, "setIncludesUnit:", "v20@0:8c16", base.fn_addr(quasar_NSByteCountFormatter_set32));
    fbase.im(bc, "includesCount", "c16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get40));
    fbase.im(bc, "setIncludesCount:", "v20@0:8c16", base.fn_addr(quasar_NSByteCountFormatter_set40));
    fbase.im(bc, "includesActualByteCount", "c16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get48));
    fbase.im(bc, "setIncludesActualByteCount:", "v20@0:8c16", base.fn_addr(quasar_NSByteCountFormatter_set48));
    fbase.im(bc, "isAdaptive", "c16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get56));
    fbase.im(bc, "setAdaptive:", "v20@0:8c16", base.fn_addr(quasar_NSByteCountFormatter_set56));
    fbase.im(bc, "zeroPadsFractionDigits", "c16@0:8", base.fn_addr(quasar_NSByteCountFormatter_get64));
    fbase.im(bc, "setZeroPadsFractionDigits:", "v20@0:8c16", base.fn_addr(quasar_NSByteCountFormatter_set64));
}
