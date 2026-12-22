// emulator.objc.fdatefmt: NSDateFormatter (docs/FOUNDATION.md F7b), from
// Apple's documentation of the class and the date field symbols of
// Unicode TR35 ("Date Format Patterns").
//
// Names are English (en_US_POSIX's in CLDR) for every locale (FD-6). The
// Gregorian calendar of NSCalendar (F2b) supplies the fields; the
// formatter's time zone (the default zone unless set) the offset.
//
// Pattern letters written: G y Y u Q q M L w W d D F E e c a h H K k m s
// S A z Z O X x v V (VV is the zone's identifier); text in quotes ('' is
// a quote) and every other character is literal. Fractions of a second
// (S) are kept to the millisecond, as ICU's calendars keep them, in
// writing and in reading. Letters TR35 reserves
// that Quasar does not know (b B C g j J U r and the rest) are written
// literally. z to zzz is the zone's abbreviation; zzzz, vvvv, V and VVVV
// have no long names here and use the localized GMT form ("GMT-08:00"),
// v uses the abbreviation (OW-1: unconfirmed).
//
// dateStyle and timeStyle choose CLDR en's patterns: short "M/d/yy" and
// "h:mm a", medium "MMM d, y" and "h:mm:ss a", long "MMMM d, y" and
// "h:mm:ss a z", full "EEEE, MMMM d, y" and "h:mm:ss a zzzz"; the date and
// time join with ", " (short and medium dates) or " 'at' " (long and full).
// Setting a style rewrites dateFormat; setting dateFormat keeps the styles.
//
// Reading (dateFromString:, getObjectValue:forString:errorDescription:)
// follows the pattern: numeric fields take as many digits as are there,
// or exactly the pattern's count when another numeric field follows
// directly; names match case-insensitively; "yy" reads two digits into
// the hundred years that start at twoDigitStartDate (1950-01-01 by
// default); zones read "Z", "GMT", "UTC", "GMT±h[:mm]", "±hh[[:]mm]" or the
// formatter zone's own abbreviations. The whole string must be read.
// Fields that are not in the pattern come from defaultDate, or else from
// 2000-01-01 00:00:00 (Apple's documented behaviour for formats without a
// year is unconfirmed, OW-1). Unless lenient, field values out of range
// (month 13, February 30, hour 24) give nil; lenient formatters let them
// carry and also accept any run of spaces for a space.
//
// Planned: dateFormatFromTemplate:options:locale:, relative formatting
// (kept but not used), getObjectValue:forString:range:error:, setting the
// symbol arrays, non-Gregorian calendars, long zone names.
@mode(controlled) module emulator.objc.fdatefmt;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.calendar;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.date;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.timezone;
import emulator.objc.arc;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
bool is_string(u64 o) { return o != 0 && string.is_string(o); }

// NSDateFormatter (120 bytes): +8 format (a string, or 0), +16 date
// style, +24 time style, +32 time zone (retained, or 0: the default),
// +40 locale (or 0), +48 calendar (or 0), +56 lenient, +64 default date
// (or 0), +72 two-digit start (f64 bits), +80 AM symbol, +88 PM symbol,
// +96 doesRelativeDateFormatting, +104 formatter behavior, +112 whether
// a two-digit start was set.
constexpr u64 SIZE = 120;
constexpr u64 FORMAT = 8;
constexpr u64 DSTYLE = 16;
constexpr u64 TSTYLE = 24;
constexpr u64 ZONE = 32;
constexpr u64 LOCALE = 40;
constexpr u64 CAL = 48;
constexpr u64 LENIENT = 56;
constexpr u64 DEFAULT = 64;
constexpr u64 TWO_START = 72;
constexpr u64 AM = 80;
constexpr u64 PM = 88;
constexpr u64 RELATIVE = 96;
constexpr u64 BEHAVIOR = 104;

// 1950-01-01 00:00:00 GMT.
constexpr f64 DEFAULT_TWO_START = -1609459200.0;

void set_obj(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v == 0 ? 0 : arc.quasar_objc_retain(v));
    if (old != 0) arc.quasar_objc_release(old);
}
void set_copy(u64 o, u64 off, u64 v) {
    u64 old = rd(o, off);
    wr(o, off, v == 0 ? 0 : dispatch.send0(v, fbase.sel("copy")));
    if (old != 0) arc.quasar_objc_release(old);
}

// ---- names ----------------------------------------------------------------------------------

str<'static> month_name(i64 m, i64 width) {
    str[12] full = {"January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"};
    str[12] short = {"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"};
    str[12] narrow = {"J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"};
    usize i = usize(m - 1);
    if (width == 4) return full[i];
    if (width == 5) return narrow[i];
    return short[i];
}
// Weekday d (1 = Sunday) at width 3 (short), 4 (full), 5 (narrow), 6.
str<'static> weekday_name(i64 d, i64 width) {
    str[7] full = {"Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"};
    str[7] short = {"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"};
    str[7] narrow = {"S", "M", "T", "W", "T", "F", "S"};
    str[7] two = {"Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"};
    usize i = usize(d - 1);
    if (width == 4) return full[i];
    if (width == 5) return narrow[i];
    if (width == 6) return two[i];
    return short[i];
}
str<'static> era_name(i64 e, i64 width) {
    if (width == 4) return e == 0 ? "Before Christ" : "Anno Domini";
    if (width == 5) return e == 0 ? "B" : "A";
    return e == 0 ? "BC" : "AD";
}
str<'static> quarter_name(i64 q, i64 width) {
    str[4] full = {"1st quarter", "2nd quarter", "3rd quarter", "4th quarter"};
    str[4] short = {"Q1", "Q2", "Q3", "Q4"};
    str[4] narrow = {"1", "2", "3", "4"};
    usize i = usize(q - 1);
    if (width == 4) return full[i];
    if (width == 5) return narrow[i];
    return short[i];
}

// ---- patterns -------------------------------------------------------------------------------

bool is_letter(u32 c) { return (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a); }
bool known_letter(u32 c) {
    str k = "GyYuQqMLwWdDFEecahHKkmsSAzZOXxvV";
    for (usize i = 0; i < k.len; i++) {
        if (u32(k[i]) == c) return true;
    }
    return false;
}
bool numeric_field(u32 c, i64 n) {
    if (c == 0x4d || c == 0x4c || c == 0x51 || c == 0x71) return n <= 2;   // M L Q q
    if (c == 0x65 || c == 0x63) return n <= 2;                              // e c
    str k = "yYudDFwWhHKkmsSA";
    for (usize i = 0; i < k.len; i++) {
        if (u32(k[i]) == c) return true;
    }
    return false;
}

void padded(buf.Buf& b, i64 v, i64 width) {
    if (v < 0) {
        buf.byte(b, '-');
        padded(b, -v, width);
        return;
    }
    u8[24] tmp = {};
    i64 k = 0;
    i64 x = v;
    while (x > 0 || k == 0) {
        tmp[usize(k)] = u8(x % 10);
        x = x / 10;
        k++;
    }
    for (i64 i = k; i < width; i++) buf.byte(b, '0');
    for (i64 i = k - 1; i >= 0; i--) buf.byte(b, '0' + tmp[usize(i)]);
}
// "GMT-8", "GMT-08:00", "GMT+5:30", "GMT".
void gmt_form(buf.Buf& b, i64 off, bool long_form) {
    buf.text(b, "GMT");
    if (off == 0) return;
    i64 a = off < 0 ? -off : off;
    buf.byte(b, off < 0 ? '-' : '+');
    padded(b, a / 3600, long_form ? 2 : 1);
    i64 mins = (a / 60) % 60;
    if (long_form || mins != 0) {
        buf.byte(b, ':');
        padded(b, mins, 2);
    }
}
// ISO 8601 forms: X (n = 1..5) with z_ok, x without "Z".
void iso_form(buf.Buf& b, i64 off, i64 n, bool z_ok) {
    if (off == 0 && z_ok) {
        buf.byte(b, 'Z');
        return;
    }
    i64 a = off < 0 ? -off : off;
    buf.byte(b, off < 0 ? '-' : '+');
    padded(b, a / 3600, 2);
    i64 mins = (a / 60) % 60;
    i64 secs = a % 60;
    if (n == 1) {
        if (mins != 0) padded(b, mins, 2);
        return;
    }
    if (n == 3 || n == 5) buf.byte(b, ':');
    padded(b, mins, 2);
    if (n >= 4 && secs != 0) {
        if (n == 5) buf.byte(b, ':');
        padded(b, secs, 2);
    }
}

// The zone to use (+1).
u64 zone_of(u64 o) {
    if (rd(o, ZONE) != 0) {
        object.retain(rd(o, ZONE));
        return rd(o, ZONE);
    }
    return timezone.quasar_CFTimeZoneCopyDefault();
}
// A Gregorian calendar (+1) in zone z with the formatter's calendar's
// week settings.
u64 cal_in(u64 o, u64 z) {
    u64 c = calendar.make("gregorian", z);
    u64 mine = rd(o, CAL);
    if (mine != 0 && calendar.is_calendar(mine)) {
        bool a = calendar.set_first_weekday(c, calendar.first_weekday(mine));
        bool b = calendar.set_min_days(c, calendar.min_days(mine));
    }
    return c;
}

// Calls f for each element of pattern p: a field (letter, count) or a
// literal (letter 0, the text's units [from, to) with quotes resolved
// into lit).
struct Item {
    u32 letter;
    i64 count;
    i64 lit_from;   // in the literal buffer
    i64 lit_len;
}
// The pattern's items, with literal text in units (UTF-16) at lits.
struct Items {
    u64 items;    // Item array (32 bytes each)
    i64 n;
    u64 lits;     // u16 units
    i64 nlits;
}
Items items_of(u64 p) {
    i64 len = string.length(p);
    Items r = Items{.items = base.mem_alloc(usize(len + 1) * 32), .n = 0, .lits = base.mem_alloc(usize(len + 1) * 2), .nlits = 0};
    i64 i = 0;
    while (i < len) {
        u32 c = u32(string.at(p, i));
        if (is_letter(c)) {
            i64 j = i;
            while (j < len && u32(string.at(p, j)) == c) j++;
            if (known_letter(c)) {
                add_item(&mut r, c, j - i, 0, 0);
            } else {
                i64 from = r.nlits;
                for (i64 k = i; k < j; k++) add_lit(&mut r, u16(c));
                add_item(&mut r, 0, 0, from, j - i);
            }
            i = j;
            continue;
        }
        i64 from = r.nlits;
        if (c == 0x27) {
            if (i + 1 < len && string.at(p, i + 1) == 0x27) {
                add_lit(&mut r, 0x27);
                i = i + 2;
            } else {
                i++;
                while (i < len) {
                    if (string.at(p, i) == 0x27) {
                        if (i + 1 < len && string.at(p, i + 1) == 0x27) {
                            add_lit(&mut r, 0x27);
                            i = i + 2;
                            continue;
                        }
                        i++;
                        break;
                    }
                    add_lit(&mut r, string.at(p, i));
                    i++;
                }
            }
        } else {
            add_lit(&mut r, u16(c));
            i++;
        }
        i64 nl = r.nlits - from;
        if (nl > 0) {
            // Join with a literal just before.
            if (r.n > 0) {
                u64 last = r.items + u64(r.n - 1) * 32;
                if (base.load32(last) == 0 && bitcast::<i64>(base.load64(last + 16)) + bitcast::<i64>(base.load64(last + 24)) == from) {
                    base.store64(last + 24, bitcast::<u64>(bitcast::<i64>(base.load64(last + 24)) + nl));
                    continue;
                }
            }
            add_item(&mut r, 0, 0, from, nl);
        }
    }
    return r;
}
void add_item(Items& r, u32 letter, i64 count, i64 from, i64 n) {
    u64 at = r->items + u64(r->n) * 32;
    base.store32(at, letter);
    base.store64(at + 8, bitcast::<u64>(count));
    base.store64(at + 16, bitcast::<u64>(from));
    base.store64(at + 24, bitcast::<u64>(n));
    r->n++;
}
void add_lit(Items& r, u16 u) {
    base.store16(r->lits + u64(r->nlits) * 2, u);
    r->nlits++;
}
void free_items(Items& r) {
    base.mem_free(r->items);
    base.mem_free(r->lits);
}
u32 item_letter(Items& r, i64 i) { return base.load32(r->items + u64(i) * 32); }
i64 item_count(Items& r, i64 i) { return bitcast::<i64>(base.load64(r->items + u64(i) * 32 + 8)); }
i64 item_from(Items& r, i64 i) { return bitcast::<i64>(base.load64(r->items + u64(i) * 32 + 16)); }
i64 item_len(Items& r, i64 i) { return bitcast::<i64>(base.load64(r->items + u64(i) * 32 + 24)); }

// ---- writing --------------------------------------------------------------------------------

void name(buf.Buf& b, str s) { buf.text(b, s); }

void write_field(u64 o, buf.Buf& b, u32 c, i64 n, calendar.Parts& p, u64 z, f64 t, i64 first_wd) {
    i64 off = timezone.offset_at(z, t);
    switch (c) {
        case 0x47: { // G
            name(b, era_name(p->v[calendar.ERA], n));
            break;
        }
        case 0x79: { // y
            i64 y = p->v[calendar.YEAR];
            if (n == 2) { padded(b, y % 100, 2); } else { padded(b, y, n); }
            break;
        }
        case 0x59: { // Y
            i64 y = p->v[calendar.YEAR_FOR_WEEK];
            if (n == 2) { padded(b, civil.floor_mod(y, 100), 2); } else { padded(b, y, n); }
            break;
        }
        case 0x75: { // u
            i64 y = p->v[calendar.ERA] == 0 ? 1 - p->v[calendar.YEAR] : p->v[calendar.YEAR];
            padded(b, y, n);
            break;
        }
        case 0x51: case 0x71: { // Q q
            i64 q = p->v[calendar.QUARTER];
            if (n <= 2) { padded(b, q, n); } else { name(b, quarter_name(q, n)); }
            break;
        }
        case 0x4d: case 0x4c: { // M L
            i64 m = p->v[calendar.MONTH];
            if (n <= 2) { padded(b, m, n); } else { name(b, month_name(m, n)); }
            break;
        }
        case 0x77: { padded(b, p->v[calendar.WEEK_OF_YEAR], n); break; }
        case 0x57: { padded(b, p->v[calendar.WEEK_OF_MONTH], n); break; }
        case 0x64: { padded(b, p->v[calendar.DAY], n); break; }
        case 0x44: { padded(b, p->v[calendar.DAY_OF_YEAR], n); break; }
        case 0x46: { padded(b, p->v[calendar.WEEKDAY_ORDINAL], n); break; }
        case 0x45: { // E
            name(b, weekday_name(p->v[calendar.WEEKDAY], n <= 3 ? 3 : n));
            break;
        }
        case 0x65: case 0x63: { // e c
            i64 wd = p->v[calendar.WEEKDAY];
            if (n <= 2) {
                padded(b, civil.floor_mod(wd - first_wd, 7) + 1, n);
            } else {
                name(b, weekday_name(wd, n));
            }
            break;
        }
        case 0x61: { // a
            bool pm = p->v[calendar.HOUR] >= 12;
            if (n == 5) {
                buf.byte(b, pm ? 'p' : 'a');
            } else {
                string.utf8(rd(o, pm ? PM : AM), b);
            }
            break;
        }
        case 0x68: { // h
            i64 h = p->v[calendar.HOUR] % 12;
            padded(b, h == 0 ? 12 : h, n);
            break;
        }
        case 0x48: { padded(b, p->v[calendar.HOUR], n); break; }
        case 0x4b: { padded(b, p->v[calendar.HOUR] % 12, n); break; }
        case 0x6b: { padded(b, p->v[calendar.HOUR] == 0 ? 24 : p->v[calendar.HOUR], n); break; }
        case 0x6d: { padded(b, p->v[calendar.MINUTE], n); break; }
        case 0x73: { padded(b, p->v[calendar.SECOND], n); break; }
        case 0x53: { // S: the fraction, in milliseconds as ICU keeps it
            i64 ns = (p->v[calendar.NANOSECOND] / 1000000) * 1000000;
            i64 div = 100000000;
            for (i64 k = 0; k < n; k++) {
                buf.byte(b, '0' + u8(div > 0 ? (ns / div) % 10 : 0));
                div = div / 10;
            }
            break;
        }
        case 0x41: { // A
            i64 ms = ((p->v[calendar.HOUR] * 60 + p->v[calendar.MINUTE]) * 60 + p->v[calendar.SECOND]) * 1000 + p->v[calendar.NANOSECOND] / 1000000;
            padded(b, ms, n);
            break;
        }
        case 0x7a: case 0x76: { // z v
            if (n == 4) {
                gmt_form(b, off, true);
            } else {
                u64 a = timezone.quasar_CFTimeZoneCopyAbbreviation(z, t);
                if (a != 0) {
                    string.utf8(a, b);
                    object.release(a);
                } else {
                    gmt_form(b, off, false);
                }
            }
            break;
        }
        case 0x5a: { // Z
            if (n <= 3) {
                iso_form(b, off, 2, false);
            } else if (n == 4) {
                gmt_form(b, off, true);
            } else {
                iso_form(b, off, 3, true);
            }
            break;
        }
        case 0x4f: { gmt_form(b, off, n >= 4); break; }
        case 0x58: { iso_form(b, off, n, true); break; }
        case 0x78: { iso_form(b, off, n, false); break; }
        case 0x56: {
            if (n == 2) {
                string.utf8(timezone.name_of(z), b);
            } else {
                gmt_form(b, off, true);
            }
            break;
        }
        default: break;
    }
}

// The text for absolute time t with pattern p (+1).
u64 format_time(u64 o, u64 p, f64 t) {
    u64 z = zone_of(o);
    u64 c = cal_in(o, z);
    calendar.Parts parts = calendar.decompose(c, t);
    i64 fw = calendar.first_weekday(c);
    Items it = items_of(p);
    buf.Buf b = buf.make();
    for (i64 i = 0; i < it.n; i++) {
        u32 l = item_letter(&mut it, i);
        if (l == 0) {
            u64 from = it.lits + u64(item_from(&mut it, i)) * 2;
            i64 len = item_len(&mut it, i);
            u64 s = string.from_units(from, len);
            string.utf8(s, &mut b);
            object.release(s);
        } else {
            i64 n = item_count(&mut it, i);
            write_field(o, &mut b, l, n, &mut parts, z, t, fw);
        }
    }
    free_items(&mut it);
    object.release(c);
    object.release(z);
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}

// ---- styles ---------------------------------------------------------------------------------

str<'static> date_pattern(u64 s) {
    switch (s) {
        case 1: return "M/d/yy";
        case 2: return "MMM d, y";
        case 3: return "MMMM d, y";
        case 4: return "EEEE, MMMM d, y";
        default: break;
    }
    return "";
}
str<'static> time_pattern(u64 s) {
    switch (s) {
        case 1: return "h:mm a";
        case 2: return "h:mm:ss a";
        case 3: return "h:mm:ss a z";
        case 4: return "h:mm:ss a zzzz";
        default: break;
    }
    return "";
}
// The pattern (+1) for date style ds and time style ts.
u64 style_pattern(u64 ds, u64 ts) {
    buf.Buf b = buf.make();
    buf.text(&mut b, date_pattern(ds));
    if (ds != 0 && ts != 0) buf.text(&mut b, ds >= 3 ? " 'at' " : ", ");
    buf.text(&mut b, time_pattern(ts));
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}
void restyle(u64 o) {
    u64 p = style_pattern(rd(o, DSTYLE), rd(o, TSTYLE));
    set_copy(o, FORMAT, p);
    object.release(p);
}

// ---- reading --------------------------------------------------------------------------------

struct Reader {
    u64 s;
    i64 pos;
    i64 len;
    bool lenient;
}
bool r_lit(Reader& r, u64 lits, i64 from, i64 n) {
    for (i64 k = 0; k < n; k++) {
        u16 u = base.load16(lits + u64(from + k) * 2);
        if (r->lenient && (u == 0x20 || u == 0xa0 || u == 0x202f)) {
            bool any = false;
            while (r->pos < r->len && is_space(string.at(r->s, r->pos))) {
                r->pos++;
                any = true;
            }
            continue;
        }
        if (r->pos >= r->len) return false;
        u16 v = string.at(r->s, r->pos);
        bool same = v == u || (is_space(u) && is_space(v) && (u == 0x202f || u == 0xa0 || v == 0x202f || v == 0xa0));
        if (!same) return false;
        r->pos++;
    }
    return true;
}
bool is_space(u16 u) { return u == 0x20 || u == 0xa0 || u == 0x202f || u == 0x09; }
// Up to max digits (at least one); none when there is no digit.
optional<i64> r_num(Reader& r, i64 max) {
    i64 v = 0;
    i64 k = 0;
    bool neg = false;
    while (r->pos < r->len && k < max) {
        u16 u = string.at(r->s, r->pos);
        if (u < 0x30 || u > 0x39) break;
        if (v < 100000000000) v = v * 10 + i64(u - 0x30);
        r->pos++;
        k++;
    }
    if (k == 0) return none;
    return some(v);
}
u32 fold(u16 u) {
    u32 c = u32(u);
    if (c >= 0x41 && c <= 0x5a) return c + 32;
    return c;
}
// Matches name s at the reader's position (case-insensitively); its
// length, or 0.
i64 r_match(Reader& r, str s) {
    if (s.len == 0) return 0;
    if (r->pos + i64(s.len) > r->len) return 0;
    for (usize i = 0; i < s.len; i++) {
        u32 a = fold(string.at(r->s, r->pos + i64(i)));
        u32 b = u32(s[i]);
        if (b >= 0x41 && b <= 0x5a) b = b + 32;
        if (a != b) return 0;
    }
    return i64(s.len);
}
i64 r_match_string(Reader& r, u64 s) {
    i64 n = string.length(s);
    if (n == 0 || r->pos + n > r->len) return 0;
    for (i64 i = 0; i < n; i++) {
        if (fold(string.at(r->s, r->pos + i)) != fold(string.at(s, i))) return 0;
    }
    return n;
}

// What reading found.
struct Got {
    i64[16] v;     // calendar fields (calendar.UNDEFINED when not read)
    i64 hour12;    // -1, or h/K's hour
    i64 pm;        // -1, 0, 1
    i64 offset;    // seconds, when has_offset
    bool has_offset;
    i64 two_digit; // -1, or a yy value
    i64 frac_ns;   // -1, or S
    i64 k24;       // -1, or k's hour
}

// The offset text forms; the offset in seconds or none.
optional<i64> r_offset(Reader& r, u64 z) {
    if (r->pos < r->len && (string.at(r->s, r->pos) == 0x5a)) {
        r->pos++;
        return some(0);
    }
    i64 start = r->pos;
    bool gmt = false;
    i64 g = r_match(r, "GMT");
    if (g == 0) g = r_match(r, "UTC");
    if (g > 0) {
        r->pos = r->pos + g;
        gmt = true;
        if (r->pos >= r->len || (string.at(r->s, r->pos) != 0x2b && string.at(r->s, r->pos) != 0x2d)) return some(0);
    }
    if (r->pos < r->len && (string.at(r->s, r->pos) == 0x2b || string.at(r->s, r->pos) == 0x2d)) {
        bool neg = string.at(r->s, r->pos) == 0x2d;
        r->pos++;
        i64 dstart = r->pos;
        optional<i64> h = r_num(r, 2);
        if (h is some(hv)) {
            i64 digits = r->pos - dstart;
            i64 mins = 0;
            if (r->pos < r->len && string.at(r->s, r->pos) == 0x3a) {
                r->pos++;
                if (r_num(r, 2) is some(mv)) { mins = mv; } else { return none; }
            } else if (digits == 2 && r->pos + 1 < r->len && string.at(r->s, r->pos) >= 0x30 && string.at(r->s, r->pos) <= 0x39) {
                if (r_num(r, 2) is some(mv)) mins = mv;
            }
            if (hv > 18 || mins > 59) return none;
            i64 off = hv * 3600 + mins * 60;
            return some(neg ? -off : off);
        }
        r->pos = start;
        return none;
    }
    if (gmt) return some(0);
    // The zone's own abbreviations (standard and daylight) this year.
    f64 now = 0.0;
    for (i64 k = 0; k < 2; k++) {
        f64 at = k == 0 ? 0.0 : 15552000.0;
        u64 a = timezone.quasar_CFTimeZoneCopyAbbreviation(z, at);
        if (a != 0) {
            i64 n = r_match_string(r, a);
            object.release(a);
            if (n > 0) {
                r->pos = r->pos + n;
                return some(timezone.offset_at(z, at));
            }
        }
    }
    return none;
}

// Reads one field into g; false on a mismatch.
bool r_field(u64 o, Reader& r, u32 c, i64 n, i64 max_digits, Got& g, u64 z) {
    switch (c) {
        case 0x47: {
            for (i64 e = 0; e < 2; e++) {
                for (i64 w = 4; w >= 3; w--) {
                    i64 k = r_match(r, era_name(e, w));
                    if (k > 0) {
                        r->pos = r->pos + k;
                        g->v[calendar.ERA] = e;
                        return true;
                    }
                }
            }
            return false;
        }
        case 0x4d: case 0x4c: case 0x51: case 0x71: case 0x45: case 0x65: case 0x63: {
            bool month = c == 0x4d || c == 0x4c;
            bool quarter = c == 0x51 || c == 0x71;
            if (n <= 2 && c != 0x45) {
                i64 start = r->pos;
                if (r_num(r, max_digits) is some(v)) {
                    if (month) g->v[calendar.MONTH] = v;
                    if (quarter) g->v[calendar.QUARTER] = v;
                    if (!month && !quarter) g->v[calendar.WEEKDAY] = civil.floor_mod(v - 1 + 0, 7) + 1;
                    return true;
                }
                return false;
            }
            i64 count = month ? 12 : (quarter ? 4 : 7);
            // Longest name first: full, then short.
            for (i64 w = 4; w >= 3; w--) {
                for (i64 i = 1; i <= count; i++) {
                    str nm = month ? month_name(i, w) : (quarter ? quarter_name(i, w) : weekday_name(i, w));
                    i64 k = r_match(r, nm);
                    if (k > 0) {
                        r->pos = r->pos + k;
                        if (month) g->v[calendar.MONTH] = i;
                        if (quarter) g->v[calendar.QUARTER] = i;
                        if (!month && !quarter) g->v[calendar.WEEKDAY] = i;
                        return true;
                    }
                }
            }
            return false;
        }
        case 0x61: {
            i64 k = r_match_string(r, rd(o, AM));
            if (k > 0) {
                r->pos = r->pos + k;
                g->pm = 0;
                return true;
            }
            k = r_match_string(r, rd(o, PM));
            if (k > 0) {
                r->pos = r->pos + k;
                g->pm = 1;
                return true;
            }
            return false;
        }
        case 0x7a: case 0x5a: case 0x4f: case 0x58: case 0x78: case 0x76: case 0x56: {
            if (r_offset(r, z) is some(off)) {
                g->offset = off;
                g->has_offset = true;
                return true;
            }
            return false;
        }
        case 0x53: {
            i64 start = r->pos;
            if (r_num(r, max_digits) is some(v)) {
                i64 digits = r->pos - start;
                i64 ns = v;
                for (i64 k = digits; k < 9; k++) ns = ns * 10;
                for (i64 k = 9; k < digits; k++) ns = ns / 10;
                g->frac_ns = (ns / 1000000) * 1000000;
                return true;
            }
            return false;
        }
        default: break;
    }
    // Numbers.
    i64 start = r->pos;
    optional<i64> got = r_num(r, max_digits);
    i64 v = -1;
    if (got is some(x)) v = x;
    if (v < 0) return false;
    i64 digits = r->pos - start;
    switch (c) {
        case 0x79: {
            if (n == 2 && digits == 2) {
                g->two_digit = v;
            } else {
                g->v[calendar.YEAR] = v;
            }
            break;
        }
        case 0x75: { g->v[calendar.YEAR] = v; break; }
        case 0x59: { g->v[calendar.YEAR_FOR_WEEK] = v; break; }
        case 0x77: { g->v[calendar.WEEK_OF_YEAR] = v; break; }
        case 0x57: { g->v[calendar.WEEK_OF_MONTH] = v; break; }
        case 0x64: { g->v[calendar.DAY] = v; break; }
        case 0x44: { g->v[calendar.DAY_OF_YEAR] = v; break; }
        case 0x46: { g->v[calendar.WEEKDAY_ORDINAL] = v; break; }
        case 0x68: case 0x4b: { g->hour12 = v; break; }
        case 0x48: { g->v[calendar.HOUR] = v; break; }
        case 0x6b: { g->k24 = v; break; }
        case 0x6d: { g->v[calendar.MINUTE] = v; break; }
        case 0x73: { g->v[calendar.SECOND] = v; break; }
        case 0x41: {
            g->v[calendar.HOUR] = v / 3600000;
            g->v[calendar.MINUTE] = (v / 60000) % 60;
            g->v[calendar.SECOND] = (v / 1000) % 60;
            g->frac_ns = (v % 1000) * 1000000;
            break;
        }
        default: break;
    }
    return true;
}

// The absolute time pattern p reads s as, or none.
optional<f64> parse_time(u64 o, u64 p, u64 s) {
    u64 z = zone_of(o);
    Items it = items_of(p);
    Reader r = Reader{.s = s, .pos = 0, .len = string.length(s), .lenient = rd(o, LENIENT) != 0};
    Got g = Got{.v = {}, .hour12 = -1, .pm = -1, .offset = 0, .has_offset = false, .two_digit = -1, .frac_ns = -1, .k24 = -1};
    for (usize i = 0; i < 16; i++) g.v[i] = calendar.UNDEFINED;
    bool ok = true;
    if (r.lenient) {
        while (r.pos < r.len && is_space(string.at(s, r.pos))) r.pos++;
    }
    for (i64 i = 0; i < it.n && ok; i++) {
        u32 l = item_letter(&mut it, i);
        if (l == 0) {
            u64 lits = it.lits;
            i64 from = item_from(&mut it, i);
            i64 len = item_len(&mut it, i);
            ok = r_lit(&mut r, lits, from, len);
            continue;
        }
        i64 n = item_count(&mut it, i);
        // Abutting numeric fields: this one takes exactly n digits.
        i64 max = 10;
        if (i + 1 < it.n) {
            u32 nl = item_letter(&mut it, i + 1);
            i64 nn = item_count(&mut it, i + 1);
            if (nl != 0 && numeric_field(nl, nn) && numeric_field(l, n)) max = n < 2 ? 2 : n;
            if (l == 0x79 && n == 2) max = 2;
        }
        ok = r_field(o, &mut r, l, n, max, &mut g, z);
    }
    if (r.lenient) {
        while (r.pos < r.len && is_space(string.at(s, r.pos))) r.pos++;
    }
    if (ok && r.pos != r.len) ok = false;
    free_items(&mut it);
    if (!ok) {
        object.release(z);
        return none;
    }
    optional<f64> res = resolve(o, &mut g, z);
    object.release(z);
    return res;
}

// The time the fields read give, or none when one is out of range (not
// lenient).
optional<f64> resolve(u64 o, Got& g, u64 z) {
    bool lenient = rd(o, LENIENT) != 0;
    u64 zc = g->has_offset ? timezone.gmt() : z;
    u64 c = cal_in(o, zc);
    // The defaults: the default date's fields, or 2000-01-01 00:00:00.
    calendar.Parts d = calendar.undefined_parts();
    if (rd(o, DEFAULT) != 0) {
        d = calendar.decompose(c, date.time(rd(o, DEFAULT)));
    } else {
        d.v[calendar.ERA] = 1;
        d.v[calendar.YEAR] = 2000;
        d.v[calendar.MONTH] = 1;
        d.v[calendar.DAY] = 1;
        d.v[calendar.HOUR] = 0;
        d.v[calendar.MINUTE] = 0;
        d.v[calendar.SECOND] = 0;
        d.v[calendar.NANOSECOND] = 0;
    }
    if (g->two_digit >= 0) {
        f64 st = bitcast::<f64>(rd(o, TWO_START));
        u64 gc = cal_in(o, timezone.gmt());
        calendar.Parts sp = calendar.decompose(gc, st);
        object.release(gc);
        i64 sy = sp.v[calendar.YEAR];
        i64 y = (sy / 100) * 100 + g->two_digit;
        if (y < sy) y = y + 100;
        g->v[calendar.YEAR] = y;
    }
    if (g->hour12 >= 0) {
        if (!lenient && (g->hour12 > 12)) {
            object.release(c);
            return none;
        }
        i64 h = g->hour12 % 12;
        if (g->pm == 1) h = h + 12;
        g->v[calendar.HOUR] = h;
    } else if (g->k24 >= 0) {
        g->v[calendar.HOUR] = g->k24 == 24 ? 0 : g->k24;
    } else if (g->pm >= 0 && g->v[calendar.HOUR] != calendar.UNDEFINED && g->v[calendar.HOUR] < 12 && g->pm == 1) {
        g->v[calendar.HOUR] = g->v[calendar.HOUR] + 12;
    }
    calendar.Parts p = calendar.undefined_parts();
    bool week_based = g->v[calendar.YEAR_FOR_WEEK] != calendar.UNDEFINED && g->v[calendar.WEEK_OF_YEAR] != calendar.UNDEFINED &&
                      g->v[calendar.MONTH] == calendar.UNDEFINED && g->v[calendar.DAY] == calendar.UNDEFINED;
    if (week_based) {
        p.v[calendar.YEAR_FOR_WEEK] = g->v[calendar.YEAR_FOR_WEEK];
        p.v[calendar.WEEK_OF_YEAR] = g->v[calendar.WEEK_OF_YEAR];
        p.v[calendar.WEEKDAY] = g->v[calendar.WEEKDAY];
    } else {
        p.v[calendar.ERA] = g->v[calendar.ERA] != calendar.UNDEFINED ? g->v[calendar.ERA] : d.v[calendar.ERA];
        p.v[calendar.YEAR] = g->v[calendar.YEAR] != calendar.UNDEFINED ? g->v[calendar.YEAR] : d.v[calendar.YEAR];
        if (g->v[calendar.DAY_OF_YEAR] != calendar.UNDEFINED && g->v[calendar.MONTH] == calendar.UNDEFINED) {
            p.v[calendar.DAY_OF_YEAR] = g->v[calendar.DAY_OF_YEAR];
        } else {
            p.v[calendar.MONTH] = g->v[calendar.MONTH] != calendar.UNDEFINED ? g->v[calendar.MONTH] : d.v[calendar.MONTH];
            if (g->v[calendar.DAY] != calendar.UNDEFINED) {
                p.v[calendar.DAY] = g->v[calendar.DAY];
            } else if (g->v[calendar.WEEKDAY] != calendar.UNDEFINED && g->v[calendar.WEEKDAY_ORDINAL] != calendar.UNDEFINED) {
                p.v[calendar.WEEKDAY] = g->v[calendar.WEEKDAY];
                p.v[calendar.WEEKDAY_ORDINAL] = g->v[calendar.WEEKDAY_ORDINAL];
            } else {
                p.v[calendar.DAY] = d.v[calendar.DAY];
            }
        }
    }
    p.v[calendar.HOUR] = g->v[calendar.HOUR] != calendar.UNDEFINED ? g->v[calendar.HOUR] : d.v[calendar.HOUR];
    p.v[calendar.MINUTE] = g->v[calendar.MINUTE] != calendar.UNDEFINED ? g->v[calendar.MINUTE] : d.v[calendar.MINUTE];
    p.v[calendar.SECOND] = g->v[calendar.SECOND] != calendar.UNDEFINED ? g->v[calendar.SECOND] : d.v[calendar.SECOND];
    p.v[calendar.NANOSECOND] = g->frac_ns >= 0 ? g->frac_ns : (g->v[calendar.SECOND] != calendar.UNDEFINED ? 0 : d.v[calendar.NANOSECOND]);
    if (!lenient) {
        bool bad = false;
        if (p.v[calendar.MONTH] != calendar.UNDEFINED) {
            i64 m = p.v[calendar.MONTH];
            if (m < 1 || m > 12) {
                bad = true;
            } else if (p.v[calendar.DAY] != calendar.UNDEFINED) {
                i64 y = p.v[calendar.ERA] == 0 ? 1 - p.v[calendar.YEAR] : p.v[calendar.YEAR];
                i64 dd = p.v[calendar.DAY];
                if (dd < 1 || dd > civil.hybrid_days_in_month(y, m)) bad = true;
            }
        }
        if (g->v[calendar.HOUR] != calendar.UNDEFINED && (g->v[calendar.HOUR] < 0 || g->v[calendar.HOUR] > 23)) bad = true;
        if (g->hour12 == 0 && g->pm < 0) bad = false;
        if (p.v[calendar.MINUTE] > 59 || p.v[calendar.SECOND] > 59) bad = true;
        if (g->v[calendar.WEEKDAY] != calendar.UNDEFINED && (g->v[calendar.WEEKDAY] < 1 || g->v[calendar.WEEKDAY] > 7)) bad = true;
        if (g->v[calendar.DAY_OF_YEAR] != calendar.UNDEFINED && (g->v[calendar.DAY_OF_YEAR] < 1 || g->v[calendar.DAY_OF_YEAR] > 366)) bad = true;
        if (bad) {
            object.release(c);
            return none;
        }
    }
    optional<f64> t = calendar.compose(c, &mut p);
    object.release(c);
    if (t is some(v)) {
        // Without a day, a weekday read must agree (strictly).
        return some(g->has_offset ? v - f64(g->offset) : v);
    }
    return none;
}

// ---- methods --------------------------------------------------------------------------------

extern "C" u64 quasar_NSDateFormatter_init(u64 o, u64 cmd) {
    u64 am = string.from_str("AM");
    u64 pm = string.from_str("PM");
    wr(o, AM, am);
    wr(o, PM, pm);
    wr(o, FORMAT, string.from_str(""));
    wr(o, TWO_START, bitcast::<u64>(DEFAULT_TWO_START));
    wr(o, BEHAVIOR, 1040);
    return o;
}
extern "C" void quasar_NSDateFormatter_dealloc(u64 o, u64 cmd) {
    u64[8] slots = {FORMAT, ZONE, LOCALE, CAL, DEFAULT, AM, PM, 0};
    for (usize i = 0; i < 7; i++) {
        u64 v = rd(o, slots[i]);
        if (v != 0) arc.quasar_objc_release(v);
    }
    nsobject.dispose(o);
}
f64 time_or_raise(u64 d, str what) {
    if (d == 0 || !date.is_date(d)) fbase.raise(fbase.INVALID_ARGUMENT, what);
    return date.time(d);
}
extern "C" u64 quasar_NSDateFormatter_stringFromDate(u64 o, u64 cmd, u64 d) {
    if (d == 0) return 0;
    f64 t = time_or_raise(d, "-[NSDateFormatter stringFromDate:]: not a date");
    return fbase.ar(format_time(o, rd(o, FORMAT), t));
}
extern "C" u64 quasar_NSDateFormatter_stringForObjectValue(u64 o, u64 cmd, u64 v) {
    if (v == 0 || !date.is_date(v)) return 0;
    return fbase.ar(format_time(o, rd(o, FORMAT), date.time(v)));
}
extern "C" u64 quasar_NSDateFormatter_dateFromString(u64 o, u64 cmd, u64 s) {
    if (!is_string(s)) return 0;
    if (parse_time(o, rd(o, FORMAT), s) is some(t)) return fbase.ar(date.make(t));
    return 0;
}
extern "C" u8 quasar_NSDateFormatter_getObjectValue(u64 o, u64 cmd, u64 out, u64 s, u64 err) {
    if (is_string(s)) {
        if (parse_time(o, rd(o, FORMAT), s) is some(t)) {
            if (out != 0) base.store64(out, fbase.ar(date.make(t)));
            return 1;
        }
    }
    if (err != 0) base.store64(err, fbase.ar(string.from_str("Invalid date")));
    return 0;
}
extern "C" u64 quasar_NSDateFormatter_localizedString(u64 c, u64 cmd, u64 d, u64 ds, u64 ts) {
    f64 t = time_or_raise(d, "+[NSDateFormatter localizedStringFromDate:dateStyle:timeStyle:]: not a date");
    u64 o = nsobject.create(c, 0);
    o = quasar_NSDateFormatter_init(o, 0);
    wr(o, DSTYLE, ds);
    wr(o, TSTYLE, ts);
    restyle(o);
    u64 s = format_time(o, rd(o, FORMAT), t);
    arc.quasar_objc_release(o);
    return fbase.ar(s);
}
extern "C" u64 quasar_NSDateFormatter_dateFormat(u64 o, u64 cmd) { return rd(o, FORMAT); }
extern "C" void quasar_NSDateFormatter_setDateFormat(u64 o, u64 cmd, u64 f) {
    if (f != 0 && !is_string(f)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setDateFormat:]: not a string");
    if (f == 0) {
        u64 e = string.from_str("");
        set_copy(o, FORMAT, e);
        object.release(e);
        return;
    }
    set_copy(o, FORMAT, f);
}
extern "C" u64 quasar_NSDateFormatter_dateStyle(u64 o, u64 cmd) { return rd(o, DSTYLE); }
extern "C" void quasar_NSDateFormatter_setDateStyle(u64 o, u64 cmd, u64 v) {
    if (v > 4) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setDateStyle:]: unknown style");
    wr(o, DSTYLE, v);
    restyle(o);
}
extern "C" u64 quasar_NSDateFormatter_timeStyle(u64 o, u64 cmd) { return rd(o, TSTYLE); }
extern "C" void quasar_NSDateFormatter_setTimeStyle(u64 o, u64 cmd, u64 v) {
    if (v > 4) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setTimeStyle:]: unknown style");
    wr(o, TSTYLE, v);
    restyle(o);
}
extern "C" u64 quasar_NSDateFormatter_timeZone(u64 o, u64 cmd) {
    if (rd(o, ZONE) != 0) return rd(o, ZONE);
    return fbase.ar(timezone.quasar_CFTimeZoneCopyDefault());
}
extern "C" void quasar_NSDateFormatter_setTimeZone(u64 o, u64 cmd, u64 z) {
    if (z != 0 && !timezone.is_zone(z)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setTimeZone:]: not a time zone");
    set_obj(o, ZONE, z);
}
extern "C" u64 quasar_NSDateFormatter_locale(u64 o, u64 cmd) {
    if (rd(o, LOCALE) != 0) return rd(o, LOCALE);
    return dispatch.send0(fbase.cls(fbase.NSLOCALE), fbase.sel("currentLocale"));
}
extern "C" void quasar_NSDateFormatter_setLocale(u64 o, u64 cmd, u64 l) { set_obj(o, LOCALE, l); }
extern "C" u64 quasar_NSDateFormatter_calendar(u64 o, u64 cmd) {
    if (rd(o, CAL) != 0) return rd(o, CAL);
    u64 z = zone_of(o);
    u64 c = cal_in(o, z);
    object.release(z);
    return fbase.ar(c);
}
extern "C" void quasar_NSDateFormatter_setCalendar(u64 o, u64 cmd, u64 c) {
    if (c != 0) {
        if (!calendar.is_calendar(c)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setCalendar:]: not a calendar");
        u64 id = calendar.identifier(c);
        u64 g = string.from_str("gregorian");
        bool greg = string.equal(id, g);
        object.release(g);
        if (!greg) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setCalendar:]: only the Gregorian calendar is supported");
    }
    set_obj(o, CAL, c);
}
extern "C" u8 quasar_NSDateFormatter_isLenient(u64 o, u64 cmd) { return u8(rd(o, LENIENT)); }
extern "C" void quasar_NSDateFormatter_setLenient(u64 o, u64 cmd, u8 v) { wr(o, LENIENT, v != 0 ? 1 : 0); }
extern "C" u64 quasar_NSDateFormatter_defaultDate(u64 o, u64 cmd) { return rd(o, DEFAULT); }
extern "C" void quasar_NSDateFormatter_setDefaultDate(u64 o, u64 cmd, u64 d) {
    if (d != 0 && !date.is_date(d)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setDefaultDate:]: not a date");
    set_obj(o, DEFAULT, d);
}
extern "C" u64 quasar_NSDateFormatter_twoDigitStartDate(u64 o, u64 cmd) { return fbase.ar(date.make(bitcast::<f64>(rd(o, TWO_START)))); }
extern "C" void quasar_NSDateFormatter_setTwoDigitStartDate(u64 o, u64 cmd, u64 d) {
    if (d == 0) {
        wr(o, TWO_START, bitcast::<u64>(DEFAULT_TWO_START));
        return;
    }
    wr(o, TWO_START, bitcast::<u64>(time_or_raise(d, "-[NSDateFormatter setTwoDigitStartDate:]: not a date")));
}
extern "C" u64 quasar_NSDateFormatter_AMSymbol(u64 o, u64 cmd) { return rd(o, AM); }
extern "C" void quasar_NSDateFormatter_setAMSymbol(u64 o, u64 cmd, u64 s) {
    if (!is_string(s)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setAMSymbol:]: not a string");
    set_copy(o, AM, s);
}
extern "C" u64 quasar_NSDateFormatter_PMSymbol(u64 o, u64 cmd) { return rd(o, PM); }
extern "C" void quasar_NSDateFormatter_setPMSymbol(u64 o, u64 cmd, u64 s) {
    if (!is_string(s)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSDateFormatter setPMSymbol:]: not a string");
    set_copy(o, PM, s);
}
extern "C" u8 quasar_NSDateFormatter_doesRelative(u64 o, u64 cmd) { return u8(rd(o, RELATIVE)); }
extern "C" void quasar_NSDateFormatter_setDoesRelative(u64 o, u64 cmd, u8 v) { wr(o, RELATIVE, v != 0 ? 1 : 0); }
extern "C" u64 quasar_NSDateFormatter_behavior(u64 o, u64 cmd) { return rd(o, BEHAVIOR); }
extern "C" void quasar_NSDateFormatter_setBehavior(u64 o, u64 cmd, u64 v) { wr(o, BEHAVIOR, v); }

// The symbol arrays (autoreleased NSArrays of strings).
u64 names_array(i64 kind, i64 width) {
    i64 count = kind == 0 ? 12 : (kind == 1 ? 7 : (kind == 2 ? 2 : 4));
    u64 a = dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), fbase.sel("array"));
    for (i64 i = 0; i < count; i++) {
        str s = "";
        if (kind == 0) s = month_name(i + 1, width);
        if (kind == 1) s = weekday_name(i + 1, width);
        if (kind == 2) s = era_name(i, width);
        if (kind == 3) s = quarter_name(i + 1, width);
        u64 x = string.from_str(s);
        u64 r = dispatch.send1(a, fbase.sel("addObject:"), x);
        object.release(x);
    }
    return a;
}
extern "C" u64 quasar_NSDateFormatter_monthSymbols(u64 o, u64 cmd) { return names_array(0, 4); }
extern "C" u64 quasar_NSDateFormatter_shortMonthSymbols(u64 o, u64 cmd) { return names_array(0, 3); }
extern "C" u64 quasar_NSDateFormatter_veryShortMonthSymbols(u64 o, u64 cmd) { return names_array(0, 5); }
extern "C" u64 quasar_NSDateFormatter_weekdaySymbols(u64 o, u64 cmd) { return names_array(1, 4); }
extern "C" u64 quasar_NSDateFormatter_shortWeekdaySymbols(u64 o, u64 cmd) { return names_array(1, 3); }
extern "C" u64 quasar_NSDateFormatter_veryShortWeekdaySymbols(u64 o, u64 cmd) { return names_array(1, 5); }
extern "C" u64 quasar_NSDateFormatter_eraSymbols(u64 o, u64 cmd) { return names_array(2, 3); }
extern "C" u64 quasar_NSDateFormatter_longEraSymbols(u64 o, u64 cmd) { return names_array(2, 4); }
extern "C" u64 quasar_NSDateFormatter_quarterSymbols(u64 o, u64 cmd) { return names_array(3, 4); }
extern "C" u64 quasar_NSDateFormatter_shortQuarterSymbols(u64 o, u64 cmd) { return names_array(3, 3); }

public void install() {
    u64 nf = fbase.cls(fbase.NSFORMATTER);
    u64 c = fbase.define("NSDateFormatter", nf, 0, u32(SIZE));
    fbase.set_cls(fbase.NSDATEFORMATTER, c);
    fbase.im(c, "init", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_init));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDateFormatter_dealloc));
    fbase.im(c, "stringFromDate:", "@24@0:8@16", base.fn_addr(quasar_NSDateFormatter_stringFromDate));
    fbase.im(c, "stringForObjectValue:", "@24@0:8@16", base.fn_addr(quasar_NSDateFormatter_stringForObjectValue));
    fbase.im(c, "dateFromString:", "@24@0:8@16", base.fn_addr(quasar_NSDateFormatter_dateFromString));
    fbase.im(c, "getObjectValue:forString:errorDescription:", "c40@0:8^@16@24^@32", base.fn_addr(quasar_NSDateFormatter_getObjectValue));
    fbase.cm(c, "localizedStringFromDate:dateStyle:timeStyle:", "@40@0:8@16Q24Q32", base.fn_addr(quasar_NSDateFormatter_localizedString));
    fbase.im(c, "dateFormat", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_dateFormat));
    fbase.im(c, "setDateFormat:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setDateFormat));
    fbase.im(c, "dateStyle", "Q16@0:8", base.fn_addr(quasar_NSDateFormatter_dateStyle));
    fbase.im(c, "setDateStyle:", "v24@0:8Q16", base.fn_addr(quasar_NSDateFormatter_setDateStyle));
    fbase.im(c, "timeStyle", "Q16@0:8", base.fn_addr(quasar_NSDateFormatter_timeStyle));
    fbase.im(c, "setTimeStyle:", "v24@0:8Q16", base.fn_addr(quasar_NSDateFormatter_setTimeStyle));
    fbase.im(c, "timeZone", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_timeZone));
    fbase.im(c, "setTimeZone:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setTimeZone));
    fbase.im(c, "locale", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_locale));
    fbase.im(c, "setLocale:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setLocale));
    fbase.im(c, "calendar", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_calendar));
    fbase.im(c, "setCalendar:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setCalendar));
    fbase.im(c, "isLenient", "c16@0:8", base.fn_addr(quasar_NSDateFormatter_isLenient));
    fbase.im(c, "setLenient:", "v20@0:8c16", base.fn_addr(quasar_NSDateFormatter_setLenient));
    fbase.im(c, "defaultDate", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_defaultDate));
    fbase.im(c, "setDefaultDate:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setDefaultDate));
    fbase.im(c, "twoDigitStartDate", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_twoDigitStartDate));
    fbase.im(c, "setTwoDigitStartDate:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setTwoDigitStartDate));
    fbase.im(c, "AMSymbol", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_AMSymbol));
    fbase.im(c, "setAMSymbol:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setAMSymbol));
    fbase.im(c, "PMSymbol", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_PMSymbol));
    fbase.im(c, "setPMSymbol:", "v24@0:8@16", base.fn_addr(quasar_NSDateFormatter_setPMSymbol));
    fbase.im(c, "doesRelativeDateFormatting", "c16@0:8", base.fn_addr(quasar_NSDateFormatter_doesRelative));
    fbase.im(c, "setDoesRelativeDateFormatting:", "v20@0:8c16", base.fn_addr(quasar_NSDateFormatter_setDoesRelative));
    fbase.im(c, "formatterBehavior", "Q16@0:8", base.fn_addr(quasar_NSDateFormatter_behavior));
    fbase.im(c, "setFormatterBehavior:", "v24@0:8Q16", base.fn_addr(quasar_NSDateFormatter_setBehavior));
    fbase.im(c, "monthSymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_monthSymbols));
    fbase.im(c, "shortMonthSymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_shortMonthSymbols));
    fbase.im(c, "veryShortMonthSymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_veryShortMonthSymbols));
    fbase.im(c, "weekdaySymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_weekdaySymbols));
    fbase.im(c, "shortWeekdaySymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_shortWeekdaySymbols));
    fbase.im(c, "veryShortWeekdaySymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_veryShortWeekdaySymbols));
    fbase.im(c, "eraSymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_eraSymbols));
    fbase.im(c, "longEraSymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_longEraSymbols));
    fbase.im(c, "quarterSymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_quarterSymbols));
    fbase.im(c, "shortQuarterSymbols", "@16@0:8", base.fn_addr(quasar_NSDateFormatter_shortQuarterSymbols));
}
