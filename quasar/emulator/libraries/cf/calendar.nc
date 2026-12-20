// emulator.libraries.cf.calendar: CFCalendar (docs/FOUNDATION.md F2b),
// written from Apple's documentation of CFCalendar and NSCalendar and ICU's
// documented Gregorian calendar rules.
//
// - Two calendars: "gregorian" (first weekday Sunday, 1 day in the first
//   week, en_US_POSIX's values: FD-6) and "iso8601" (Monday, 4 days). Both
//   are the hybrid calendar of civil.nc: Julian before 1582-10-15.
// - Fields are computed in the calendar's time zone. A local time that
//   does not exist (skipped by a daylight saving change) gives the instant
//   the clock skipped to (02:30 -> 03:30); one that occurs twice gives the
//   first occurrence, unless an addition started from the other one.
// - Composing is lenient: month 13 is January of the next year, day 0 is
//   the last day of the month before, hour 25 is 01:00 the next day.
// - Adding: years and months first (the day clamped to the month's
//   length: January 31 + 1 month = February 28 or 29), then days and weeks
//   keeping the wall-clock time, then hours, minutes, seconds and
//   nanoseconds as elapsed time.
// - Differences: for each unit asked for, from the largest, the largest
//   count that, added to the start with the counts found so far, does
//   not pass the end.
@mode(controlled) module emulator.libraries.cf.calendar;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.timezone;

public constexpr u64 TYPE = 29;
// isa, flags, +16 identifier (CFString), +24 time zone, +32 first weekday
// (1 = Sunday), +40 minimum days in the first week, +48 locale (or 0).
constexpr usize SIZE = 56;

// NSDateComponentUndefined (NSIntegerMax).
public constexpr i64 UNDEFINED = 9223372036854775807;

// The fields, in the order of NSDateComponents' storage.
public constexpr u32 ERA = 0;
public constexpr u32 YEAR = 1;
public constexpr u32 MONTH = 2;
public constexpr u32 DAY = 3;
public constexpr u32 HOUR = 4;
public constexpr u32 MINUTE = 5;
public constexpr u32 SECOND = 6;
public constexpr u32 NANOSECOND = 7;
public constexpr u32 WEEKDAY = 8;
public constexpr u32 WEEKDAY_ORDINAL = 9;
public constexpr u32 QUARTER = 10;
public constexpr u32 WEEK_OF_MONTH = 11;
public constexpr u32 WEEK_OF_YEAR = 12;
public constexpr u32 YEAR_FOR_WEEK = 13;
public constexpr u32 DAY_OF_YEAR = 14;
public constexpr u32 FIELDS = 15;

// The NSCalendarUnit (and kCFCalendarUnit) bit of a field.
public u64 unit_of(u32 f) {
    switch (f) {
        case 0: return 2;
        case 1: return 4;
        case 2: return 8;
        case 3: return 16;
        case 4: return 32;
        case 5: return 64;
        case 6: return 128;
        case 7: return 32768;
        case 8: return 512;
        case 9: return 1024;
        case 10: return 2048;
        case 11: return 4096;
        case 12: return 8192;
        case 13: return 16384;
        default: return 65536;
    }
}
// The field of a unit with exactly one bit, or FIELDS.
public u32 field_of(u64 unit) {
    for (u32 f = 0; f < FIELDS; f++) {
        if (unit_of(f) == unit) return f;
    }
    return FIELDS;
}

public struct Parts {
    public i64[15] v;
}

public Parts undefined_parts() {
    Parts p = Parts{.v = {}};
    for (usize i = 0; i < 15; i++) p.v[i] = UNDEFINED;
    return p;
}
public Parts zero_parts() { return Parts{.v = {}}; }

// ---- the object ------------------------------------------------------------------------------

public bool is_calendar(u64 c) { return c != 0 && base.type_of(c) == TYPE; }
public u64 identifier(u64 c) { return base.load64(c + 16); }
public u64 zone(u64 c) { return base.load64(c + 24); }
public i64 first_weekday(u64 c) { return bitcast::<i64>(base.load64(c + 32)); }
public i64 min_days(u64 c) { return bitcast::<i64>(base.load64(c + 40)); }
public u64 locale(u64 c) { return base.load64(c + 48); }

void check(u64 c, str what) {
    if (!is_calendar(c)) base.fatal_in(what, "the argument is not a CFCalendar");
}

public bool known(str id) { return base.same(id, "gregorian") || base.same(id, "iso8601"); }

// A calendar (+1) for a known identifier, in zone z (retained; the default
// zone when 0), or 0.
public u64 make(str id, u64 z) {
    if (!known(id)) return 0;
    u64 c = base.create(TYPE, SIZE, 0);
    if (c == 0) base.fatal("CFCalendar: out of memory");
    base.store64(c + 16, string.from_str(id));
    u64 tz = z;
    if (tz == 0) {
        tz = timezone.quasar_CFTimeZoneCopyDefault();
    } else {
        object.retain(tz);
    }
    base.store64(c + 24, tz);
    bool iso = base.same(id, "iso8601");
    base.store64(c + 32, iso ? 2 : 1);
    base.store64(c + 40, iso ? 4 : 1);
    base.store64(c + 48, 0);
    return c;
}

// A copy (+1) with the same settings.
public u64 copy(u64 c) {
    buf.Buf b = buf.make();
    string.utf8(identifier(c), &mut b);
    u64 r = make(buf.view(&b), zone(c));
    buf.release(&mut b);
    base.store64(r + 32, base.load64(c + 32));
    base.store64(r + 40, base.load64(c + 40));
    if (locale(c) != 0) {
        object.retain(locale(c));
        base.store64(r + 48, locale(c));
    }
    return r;
}

public void set_zone(u64 c, u64 z) {
    object.retain(z);
    u64 old = zone(c);
    base.store64(c + 24, z);
    object.release(old);
}
public void set_locale(u64 c, u64 l) {
    if (l != 0) object.retain(l);
    u64 old = locale(c);
    base.store64(c + 48, l);
    if (old != 0) object.release(old);
}
// Values outside 1-7 are refused (false), as are minimum days outside 1-7.
public bool set_first_weekday(u64 c, i64 v) {
    if (v < 1 || v > 7) return false;
    base.store64(c + 32, bitcast::<u64>(v));
    return true;
}
public bool set_min_days(u64 c, i64 v) {
    if (v < 1 || v > 7) return false;
    base.store64(c + 40, bitcast::<u64>(v));
    return true;
}

// ---- local time ---------------------------------------------------------------------------------

i64 offset(u64 z, i64 t) { return timezone.local_at(z, t).offset; }

// The UTC second of local second `local` in zone z (see the module's
// comment for skipped and repeated times); prefer is an offset to keep
// when it is one of the two of a repeated time.
public i64 to_utc(u64 z, i64 local, optional<i64> prefer) {
    i64 ob = offset(z, local - civil.DAY);
    i64 oa = offset(z, local + civil.DAY);
    i64 om = offset(z, local - ob);
    i64[4] cand = {ob, om, oa, ob};
    usize n = 3;
    if (prefer is some(p)) {
        if (offset(z, local - p) == p) return local - p;
    }
    bool found = false;
    i64 best = 0;
    for (usize i = 0; i < n; i++) {
        i64 t = local - cand[i];
        if (offset(z, t) == cand[i]) {
            if (!found || t < best) best = t;
            found = true;
        }
    }
    if (found) return best;
    return local - ob;
}

// The local day number and second of the day of absolute time at.
struct Local {
    i64 utc;      // Unix seconds, rounded down
    f64 frac;     // at's fraction of a second
    i64 offset;
    i64 days;
    i64 secs;
}

Local local_of(u64 c, f64 at) {
    i64 s = civil.unix_floor(at);
    f64 frac = at - f64(s - civil.SINCE_1970);
    if (frac < 0.0) frac = 0.0;
    i64 o = offset(zone(c), s);
    i64 l = s + o;
    i64 d = civil.floor_div(l, civil.DAY);
    return Local{.utc = s, .frac = frac, .offset = o, .days = d, .secs = l - d * civil.DAY};
}

// ns weekday (1 = Sunday) of a day number.
public i64 ns_weekday(i64 days) { return civil.weekday(days) + 1; }

// The first day of week 1 of year y.
public i64 week1_start(u64 c, i64 y) {
    i64 j = civil.days_from_hybrid(y, 1, 1);
    i64 rel = civil.floor_mod(ns_weekday(j) - first_weekday(c), 7);
    i64 s = j - rel;
    if (7 - rel < min_days(c)) s = s + 7;
    return s;
}

i64 month_week1_start(u64 c, i64 y, i64 m) {
    i64 j = civil.days_from_hybrid(y, m, 1);
    i64 rel = civil.floor_mod(ns_weekday(j) - first_weekday(c), 7);
    i64 s = j - rel;
    if (7 - rel < min_days(c)) s = s + 7;
    return s;
}

// The fields of absolute time at.
public Parts decompose(u64 c, f64 at) {
    Local l = local_of(c, at);
    civil.Ymd d = civil.hybrid_from_days(l.days);
    Parts p = zero_parts();
    p.v[ERA] = d.year > 0 ? 1 : 0;
    p.v[YEAR] = d.year > 0 ? d.year : 1 - d.year;
    p.v[MONTH] = d.month;
    p.v[DAY] = d.day;
    p.v[HOUR] = l.secs / 3600;
    p.v[MINUTE] = (l.secs / 60) % 60;
    p.v[SECOND] = l.secs % 60;
    i64 ns = i64(l.frac * 1000000000.0);
    if (ns > 999999999) ns = 999999999;
    p.v[NANOSECOND] = ns;
    p.v[WEEKDAY] = ns_weekday(l.days);
    p.v[WEEKDAY_ORDINAL] = (d.day - 1) / 7 + 1;
    p.v[QUARTER] = (d.month - 1) / 3 + 1;
    p.v[WEEK_OF_MONTH] = civil.floor_div(l.days - month_week1_start(c, d.year, d.month), 7) + 1;
    i64 wy = d.year;
    i64 s = week1_start(c, wy);
    if (l.days < s) {
        wy = wy - 1;
        s = week1_start(c, wy);
    } else {
        i64 s2 = week1_start(c, wy + 1);
        if (l.days >= s2) {
            wy = wy + 1;
            s = s2;
        }
    }
    p.v[WEEK_OF_YEAR] = (l.days - s) / 7 + 1;
    p.v[YEAR_FOR_WEEK] = wy;
    p.v[DAY_OF_YEAR] = l.days - civil.days_from_hybrid(d.year, 1, 1) + 1;
    return p;
}

bool has(const Parts& p, u32 f) { return p->v[f] != UNDEFINED; }
i64 get_or(const Parts& p, u32 f, i64 d) { return p->v[f] != UNDEFINED ? p->v[f] : d; }

bool sane(i64 v, i64 limit) { return v == UNDEFINED || (v >= -limit && v <= limit); }

// The absolute time of the fields (undefined ones take their smallest
// value), or none when a field is too large to compute with.
public optional<f64> compose(u64 c, const Parts& p) {
    for (u32 f = 0; f < FIELDS; f++) {
        if (!sane(p->v[f], f == NANOSECOND || f == SECOND ? 1000000000000 : 100000000)) return none;
    }
    i64 y = get_or(p, YEAR, 1);
    if (has(p, ERA) && p->v[ERA] == 0) y = 1 - y;
    i64 days = 0;
    if (has(p, YEAR_FOR_WEEK) && has(p, WEEK_OF_YEAR) && !has(p, MONTH) && !has(p, DAY)) {
        i64 wd = get_or(p, WEEKDAY, first_weekday(c));
        days = week1_start(c, p->v[YEAR_FOR_WEEK]) + (p->v[WEEK_OF_YEAR] - 1) * 7 + civil.floor_mod(wd - first_weekday(c), 7);
    } else {
        i64 m = get_or(p, MONTH, 1);
        y = y + civil.floor_div(m - 1, 12);
        m = civil.floor_mod(m - 1, 12) + 1;
        i64 first = civil.days_from_hybrid(y, m, 1);
        if (has(p, DAY)) {
            days = first + p->v[DAY] - 1;
        } else if (has(p, WEEKDAY) && has(p, WEEKDAY_ORDINAL)) {
            i64 k = p->v[WEEKDAY_ORDINAL];
            if (k > 0) {
                days = first + civil.floor_mod(p->v[WEEKDAY] - ns_weekday(first), 7) + (k - 1) * 7;
            } else {
                i64 last = first + civil.hybrid_days_in_month(y, m) - 1;
                days = last - civil.floor_mod(ns_weekday(last) - p->v[WEEKDAY], 7) + (k + 1) * 7;
            }
        } else if (has(p, DAY_OF_YEAR) && !has(p, MONTH)) {
            days = civil.days_from_hybrid(y, 1, 1) + p->v[DAY_OF_YEAR] - 1;
        } else {
            days = first;
        }
    }
    i64 local = days * civil.DAY + get_or(p, HOUR, 0) * 3600 + get_or(p, MINUTE, 0) * 60 + get_or(p, SECOND, 0);
    i64 t = to_utc(zone(c), local, none);
    return some(f64(t - civil.SINCE_1970) + f64(get_or(p, NANOSECOND, 0)) / 1000000000.0);
}

// at plus the amounts in d (zero for nothing; see the module's comment).
public f64 add(u64 c, f64 at, const Parts& d) {
    Local l = local_of(c, at);
    bool dated = d->v[YEAR] != 0 || d->v[MONTH] != 0 || d->v[QUARTER] != 0 || d->v[DAY] != 0 || d->v[WEEK_OF_YEAR] != 0 ||
                 d->v[WEEK_OF_MONTH] != 0 || d->v[WEEKDAY] != 0 || d->v[WEEKDAY_ORDINAL] != 0 || d->v[ERA] != 0 ||
                 d->v[DAY_OF_YEAR] != 0 || d->v[YEAR_FOR_WEEK] != 0;
    i64 utc = l.utc;
    if (dated) {
        civil.Ymd x = civil.hybrid_from_days(l.days);
        i64 y = x.year + d->v[YEAR] + d->v[YEAR_FOR_WEEK];
        i64 m = x.month + d->v[MONTH] + 3 * d->v[QUARTER];
        y = y + civil.floor_div(m - 1, 12);
        m = civil.floor_mod(m - 1, 12) + 1;
        i64 dd = x.day;
        i64 dim = civil.hybrid_days_in_month(y, m);
        if (dd > dim) dd = dim;
        i64 days = civil.days_from_hybrid(y, m, dd) + d->v[DAY] + d->v[DAY_OF_YEAR] + d->v[WEEKDAY] +
                   7 * (d->v[WEEK_OF_YEAR] + d->v[WEEK_OF_MONTH] + d->v[WEEKDAY_ORDINAL]);
        utc = to_utc(zone(c), days * civil.DAY + l.secs, some(l.offset));
    }
    utc = utc + d->v[HOUR] * 3600 + d->v[MINUTE] * 60 + d->v[SECOND];
    return f64(utc - civil.SINCE_1970) + l.frac + f64(d->v[NANOSECOND]) / 1000000000.0;
}

bool within(bool forward, f64 t, f64 end) { return forward ? t <= end : t >= end; }

// The differences from start to end in the units of mask.
public Parts difference(u64 c, f64 start, f64 end, u64 mask) {
    Parts acc = zero_parts();
    bool forward = end >= start;
    i64 step = forward ? 1 : -1;
    u32[5] dated = {YEAR, MONTH, WEEK_OF_YEAR, WEEK_OF_MONTH, DAY};
    bool week_done = false;
    for (usize i = 0; i < 5; i++) {
        u32 f = dated[i];
        if ((mask & unit_of(f)) == 0) continue;
        if ((f == WEEK_OF_YEAR || f == WEEK_OF_MONTH) && week_done) continue;
        f64 cur = add(c, start, &acc);
        i64 n = 0;
        if (f == YEAR || f == MONTH) {
            civil.Ymd a = civil.hybrid_from_days(local_of(c, cur).days);
            civil.Ymd b = civil.hybrid_from_days(local_of(c, end).days);
            n = f == YEAR ? b.year - a.year : (b.year - a.year) * 12 + b.month - a.month;
        } else {
            f64 span = f == DAY ? 86400.0 : 604800.0;
            n = i64((end - cur) / span);
        }
        for (u32 guard = 0; guard < 4; guard++) {
            acc.v[f] = n + step;
            if (!within(forward, add(c, start, &acc), end)) break;
            n = n + step;
        }
        for (u32 guard = 0; guard < 4; guard++) {
            acc.v[f] = n;
            if (within(forward, add(c, start, &acc), end) || n == 0) break;
            n = n - step;
        }
        acc.v[f] = n;
        if (f == WEEK_OF_YEAR || f == WEEK_OF_MONTH) week_done = true;
    }
    // Weeks were counted in one field; the other one asked for is 0.
    f64 rest = end - add(c, start, &acc);
    i64 secs = i64(rest);
    f64 frac = rest - f64(secs);
    if ((mask & unit_of(HOUR)) != 0) {
        acc.v[HOUR] = secs / 3600;
        secs = secs - acc.v[HOUR] * 3600;
    }
    if ((mask & unit_of(MINUTE)) != 0) {
        acc.v[MINUTE] = secs / 60;
        secs = secs - acc.v[MINUTE] * 60;
    }
    if ((mask & unit_of(SECOND)) != 0) {
        acc.v[SECOND] = secs;
        secs = 0;
    }
    if ((mask & unit_of(NANOSECOND)) != 0) {
        f64 r = (f64(secs) + frac) * 1000000000.0;
        acc.v[NANOSECOND] = i64(r < 0.0 ? r - 0.5 : r + 0.5);
    }
    return acc;
}

// The start of the unit (day, week, month, year, hour, minute, second,
// quarter) containing at, or none for other units.
public optional<f64> start_of(u64 c, u64 unit, f64 at) {
    Parts p = decompose(c, at);
    Parts q = undefined_parts();
    q.v[ERA] = p.v[ERA];
    q.v[YEAR] = p.v[YEAR];
    u32 f = field_of(unit);
    if (f == YEAR) return compose(c, &q);
    if (f == QUARTER) {
        q.v[MONTH] = (p.v[QUARTER] - 1) * 3 + 1;
        return compose(c, &q);
    }
    q.v[MONTH] = p.v[MONTH];
    if (f == MONTH) return compose(c, &q);
    q.v[DAY] = p.v[DAY];
    if (f == WEEK_OF_YEAR || f == WEEK_OF_MONTH || f == WEEKDAY) {
        if (f != WEEKDAY) q.v[DAY] = p.v[DAY] - civil.floor_mod(p.v[WEEKDAY] - first_weekday(c), 7);
        return compose(c, &q);
    }
    if (f == DAY) return compose(c, &q);
    // Hours, minutes and seconds are elapsed time: truncate the local time.
    Local l = local_of(c, at);
    i64 size = f == HOUR ? 3600 : f == MINUTE ? 60 : f == SECOND ? 1 : 0;
    if (size == 0) return none;
    i64 local = l.days * civil.DAY + l.secs;
    i64 start = civil.floor_div(local, size) * size;
    return some(f64(l.utc - (local - start) - civil.SINCE_1970));
}

// The length of the unit containing at, for start_of's units.
public f64 length_of(u64 c, u64 unit, f64 start) {
    Parts d = zero_parts();
    u32 f = field_of(unit);
    if (f == WEEKDAY) f = DAY;
    if (f == WEEK_OF_MONTH) f = WEEK_OF_YEAR;
    d.v[f] = 1;
    return add(c, start, &d) - start;
}

public struct Span {
    public i64 loc;
    public i64 len;
}

// The range of values of the smaller unit within the larger one at at
// (CFCalendarGetRangeOfUnit), or len 0 and loc -1 when not supported.
public Span range(u64 c, u64 small, u64 large, f64 at) {
    u32 s = field_of(small);
    u32 g = field_of(large);
    Span none_span = Span{.loc = -1, .len = 0};
    Parts p = decompose(c, at);
    i64 y = p.v[ERA] == 0 ? 1 - p.v[YEAR] : p.v[YEAR];
    if (s == DAY && g == MONTH) return Span{.loc = 1, .len = civil.hybrid_days_in_month(y, p.v[MONTH])};
    if ((s == DAY || s == DAY_OF_YEAR) && g == YEAR) {
        return Span{.loc = 1, .len = civil.days_from_hybrid(y + 1, 1, 1) - civil.days_from_hybrid(y, 1, 1)};
    }
    if (s == MONTH && g == YEAR) return Span{.loc = 1, .len = 12};
    if (s == MONTH && g == QUARTER) return Span{.loc = (p.v[QUARTER] - 1) * 3 + 1, .len = 3};
    if (s == QUARTER && g == YEAR) return Span{.loc = 1, .len = 4};
    if (s == WEEKDAY && (g == WEEK_OF_YEAR || g == WEEK_OF_MONTH || g == MONTH || g == YEAR)) return Span{.loc = 1, .len = 7};
    if (s == HOUR && g == DAY) return Span{.loc = 0, .len = 24};
    if (s == MINUTE && g == HOUR) return Span{.loc = 0, .len = 60};
    if (s == SECOND && g == MINUTE) return Span{.loc = 0, .len = 60};
    if (s == NANOSECOND && g == SECOND) return Span{.loc = 0, .len = 1000000000};
    if (s == WEEK_OF_MONTH && g == MONTH) {
        i64 first = civil.days_from_hybrid(y, p.v[MONTH], 1);
        i64 last = first + civil.hybrid_days_in_month(y, p.v[MONTH]) - 1;
        i64 w0 = civil.floor_div(first - month_week1_start(c, y, p.v[MONTH]), 7) + 1;
        i64 w1 = civil.floor_div(last - month_week1_start(c, y, p.v[MONTH]), 7) + 1;
        return Span{.loc = w0, .len = w1 - w0 + 1};
    }
    if (s == WEEK_OF_YEAR && g == YEAR) {
        // Weeks 1 to the week of the last day that still belongs to this
        // year's weeks.
        i64 last_week_day = week1_start(c, y + 1) - 1;
        return Span{.loc = 1, .len = (last_week_day - week1_start(c, y)) / 7 + 1};
    }
    return none_span;
}

// The ordinal of the smaller unit within the larger one at at
// (CFCalendarGetOrdinalityOfUnit), or 0 when not supported.
public i64 ordinality(u64 c, u64 small, u64 large, f64 at) {
    u32 s = field_of(small);
    u32 g = field_of(large);
    Parts p = decompose(c, at);
    if (s == DAY && g == MONTH) return p.v[DAY];
    if ((s == DAY || s == DAY_OF_YEAR) && g == YEAR) return p.v[DAY_OF_YEAR];
    if ((s == DAY || s == WEEKDAY) && (g == WEEK_OF_YEAR || g == WEEK_OF_MONTH)) return civil.floor_mod(p.v[WEEKDAY] - first_weekday(c), 7) + 1;
    if (s == WEEKDAY && g == MONTH) return p.v[WEEKDAY_ORDINAL];
    if (s == WEEK_OF_MONTH && g == MONTH) return p.v[WEEK_OF_MONTH];
    if (s == WEEK_OF_YEAR && g == YEAR) return p.v[WEEK_OF_YEAR];
    if (s == MONTH && g == YEAR) return p.v[MONTH];
    if (s == MONTH && g == QUARTER) return (p.v[MONTH] - 1) % 3 + 1;
    if (s == QUARTER && g == YEAR) return p.v[QUARTER];
    if (s == HOUR && g == DAY) return p.v[HOUR] + 1;
    if (s == MINUTE && g == HOUR) return p.v[MINUTE] + 1;
    if (s == SECOND && g == MINUTE) return p.v[SECOND] + 1;
    if (s == YEAR && g == ERA) return p.v[YEAR];
    return 0;
}

// ---- the C interface -------------------------------------------------------------------------

public extern "C" u64 quasar_CFCalendarGetTypeID() { return TYPE; }

public extern "C" u64 quasar_CFCalendarCopyCurrent() { return make("gregorian", 0); }

public extern "C" u64 quasar_CFCalendarCreateWithIdentifier(u64 alloc, u64 id) {
    string.check(id, "CFCalendarCreateWithIdentifier");
    buf.Buf b = buf.make();
    string.utf8(id, &mut b);
    u64 c = make(buf.view(&b), 0);
    buf.release(&mut b);
    return c;
}
public extern "C" u64 quasar_CFCalendarGetIdentifier(u64 c) {
    check(c, "CFCalendarGetIdentifier");
    return identifier(c);
}
public extern "C" u64 quasar_CFCalendarCopyTimeZone(u64 c) {
    check(c, "CFCalendarCopyTimeZone");
    object.retain(zone(c));
    return zone(c);
}
public extern "C" void quasar_CFCalendarSetTimeZone(u64 c, u64 z) {
    check(c, "CFCalendarSetTimeZone");
    if (z == 0) {
        u64 d = timezone.quasar_CFTimeZoneCopyDefault();
        set_zone(c, d);
        object.release(d);
        return;
    }
    if (!timezone.is_zone(z)) base.fatal_in("CFCalendarSetTimeZone", "the argument is not a CFTimeZone");
    set_zone(c, z);
}
public extern "C" i64 quasar_CFCalendarGetFirstWeekday(u64 c) {
    check(c, "CFCalendarGetFirstWeekday");
    return first_weekday(c);
}
public extern "C" void quasar_CFCalendarSetFirstWeekday(u64 c, i64 v) {
    check(c, "CFCalendarSetFirstWeekday");
    bool ok = set_first_weekday(c, v);
}
public extern "C" i64 quasar_CFCalendarGetMinimumDaysInFirstWeek(u64 c) {
    check(c, "CFCalendarGetMinimumDaysInFirstWeek");
    return min_days(c);
}
public extern "C" void quasar_CFCalendarSetMinimumDaysInFirstWeek(u64 c, i64 v) {
    check(c, "CFCalendarSetMinimumDaysInFirstWeek");
    bool ok = set_min_days(c, v);
}
public extern "C" string.Range quasar_CFCalendarGetRangeOfUnit(u64 c, u64 small, u64 large, f64 at) {
    check(c, "CFCalendarGetRangeOfUnit");
    Span s = range(c, small, large, at);
    return string.Range{.loc = s.loc, .len = s.len};
}
public extern "C" i64 quasar_CFCalendarGetOrdinalityOfUnit(u64 c, u64 small, u64 large, f64 at) {
    check(c, "CFCalendarGetOrdinalityOfUnit");
    return ordinality(c, small, large, at);
}

public extern "C" void quasar_cf_calendar_finalize(u64 c) {
    object.release(identifier(c));
    object.release(zone(c));
    if (locale(c) != 0) object.release(locale(c));
}
public extern "C" bool quasar_cf_calendar_equal_op(u64 a, u64 b) {
    return object.equal(identifier(a), identifier(b)) && object.equal(zone(a), zone(b)) && first_weekday(a) == first_weekday(b) &&
           min_days(a) == min_days(b);
}
public extern "C" u64 quasar_cf_calendar_hash_op(u64 c) { return string.hash(identifier(c)); }
// "gregorian (Europe/Berlin)" (OW-1: macOS's form is unknown).
public extern "C" u64 quasar_cf_calendar_describe_op(u64 c) {
    buf.Buf b = buf.make();
    string.utf8(identifier(c), &mut b);
    buf.text(&mut b, " (");
    string.utf8(timezone.name_of(zone(c)), &mut b);
    buf.text(&mut b, ")");
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}

public void init() {
    base.register(TYPE, "CFCalendar", base.fn_addr(quasar_cf_calendar_finalize), base.fn_addr(quasar_cf_calendar_equal_op),
                  base.fn_addr(quasar_cf_calendar_hash_op), base.fn_addr(quasar_cf_calendar_describe_op));
}

// ---- exports ---------------------------------------------------------------------------------

public constexpr u32 COUNT = 14;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFCalendarGetTypeID";
        case 1: return "_CFCalendarCopyCurrent";
        case 2: return "_CFCalendarCreateWithIdentifier";
        case 3: return "_CFCalendarGetIdentifier";
        case 4: return "_CFCalendarCopyTimeZone";
        case 5: return "_CFCalendarSetTimeZone";
        case 6: return "_CFCalendarGetFirstWeekday";
        case 7: return "_CFCalendarSetFirstWeekday";
        case 8: return "_CFCalendarGetMinimumDaysInFirstWeek";
        case 9: return "_CFCalendarSetMinimumDaysInFirstWeek";
        case 10: return "_CFCalendarGetRangeOfUnit";
        case 11: return "_CFCalendarGetOrdinalityOfUnit";
        case 12: return "_kCFGregorianCalendar";
        case 13: return "_kCFISO8601Calendar";
        default: return "";
    }
}

static u64 GREGORIAN = 0;
static u64 ISO8601 = 0;

// An immortal CFString constant.
u64 constant(str s) {
    u64 c = string.from_str(s);
    base.store32(c + 12, 0xffffffff);
    return c;
}

// The cells holding the identifier constants (shared with Foundation's
// NSCalendarIdentifierGregorian and NSCalendarIdentifierISO8601).
public u64 gregorian_cell() {
    unsafe {
        if (GREGORIAN == 0) GREGORIAN = constant("gregorian");
        return u64(addr(&GREGORIAN));
    }
}
public u64 iso8601_cell() {
    unsafe {
        if (ISO8601 == 0) ISO8601 = constant("iso8601");
        return u64(addr(&ISO8601));
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFCalendarGetTypeID);
        case 1: return base.fn_addr(quasar_CFCalendarCopyCurrent);
        case 2: return base.fn_addr(quasar_CFCalendarCreateWithIdentifier);
        case 3: return base.fn_addr(quasar_CFCalendarGetIdentifier);
        case 4: return base.fn_addr(quasar_CFCalendarCopyTimeZone);
        case 5: return base.fn_addr(quasar_CFCalendarSetTimeZone);
        case 6: return base.fn_addr(quasar_CFCalendarGetFirstWeekday);
        case 7: return base.fn_addr(quasar_CFCalendarSetFirstWeekday);
        case 8: return base.fn_addr(quasar_CFCalendarGetMinimumDaysInFirstWeek);
        case 9: return base.fn_addr(quasar_CFCalendarSetMinimumDaysInFirstWeek);
        case 10: return base.fn_addr(quasar_CFCalendarGetRangeOfUnit);
        case 11: return base.fn_addr(quasar_CFCalendarGetOrdinalityOfUnit);
        case 12: return gregorian_cell();
        case 13: return iso8601_cell();
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
