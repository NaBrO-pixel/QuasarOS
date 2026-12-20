// emulator.objc.fcalendar: NSCalendar, NSDateComponents, NSDateInterval
// and NSISO8601DateFormatter (docs/FOUNDATION.md F2b), after Apple's
// documentation of the four classes.
//
// - NSCalendar is toll-free bridged with CFCalendar (libraries/cf/
//   calendar.nc, which has the rules); __NSCFCalendar is CFCalendar's
//   class slot. Identifiers other than "gregorian" and "iso8601" give nil.
// - NSDateComponents keeps fifteen fields (NSDateComponentUndefined when
//   not set), a calendar, a time zone and isLeapMonth.
// - NSDateInterval is a start date and a non-negative duration; its end
//   is included (containsDate:, intersectsDateInterval:).
// - NSISO8601DateFormatter writes and reads the ISO 8601 forms its options
//   choose (default: NSISO8601DateFormatWithInternetDateTime, GMT), with
//   ISO weeks (Monday, 4 days in the first week). Reading is strict: the
//   form the options describe, with "Z", "+hh:mm" or "+hhmm" as the zone.
@mode(controlled) module emulator.objc.fcalendar;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.calendar;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.date;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.timezone;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

constexpr u64 NOT_FOUND = 9223372036854775807;
constexpr u64 UNIT_CALENDAR = 1048576;
constexpr u64 UNIT_TIME_ZONE = 2097152;

f64 now() { return object.quasar_CFAbsoluteTimeGetCurrent(); }

void fail(str what, str why) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "*** ");
    buf.text(&mut b, what);
    buf.text(&mut b, ": ");
    buf.text(&mut b, why);
    fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
}

f64 time_of(u64 d, str what) {
    if (!date.is_date(d)) fail(what, d == 0 ? "nil argument" : "the argument is not a date");
    return date.time(d);
}
void need_zone(u64 z, str what) {
    if (!timezone.is_zone(z)) fail(what, z == 0 ? "nil argument" : "the argument is not a time zone");
}
void need_calendar(u64 c, str what) {
    if (!calendar.is_calendar(c)) fail(what, c == 0 ? "nil argument" : "the argument is not a calendar");
}

// ---- NSDateComponents ---------------------------------------------------------------------

// isa, +8 the fifteen fields, +128 calendar, +136 time zone, +144 leap month.
constexpr u32 DC_SIZE = 152;
static u64[15] GETTERS = {};
static u64[15] SETTERS = {};

i64 dc_get(u64 o, u32 f) { return base.int64(classes.rd(o + 8 + u64(f) * 8)); }
void dc_set(u64 o, u32 f, i64 v) { classes.wr(o + 8 + u64(f) * 8, bitcast::<u64>(v)); }
u64 dc_cal(u64 o) { return classes.rd(o + 128); }
u64 dc_zone(u64 o) { return classes.rd(o + 136); }

u64 dc_fill(u64 o) {
    for (u32 f = 0; f < calendar.FIELDS; f++) dc_set(o, f, calendar.UNDEFINED);
    classes.wr(o + 128, 0);
    classes.wr(o + 136, 0);
    classes.wr(o + 144, 0);
    return o;
}
u64 dc_new() { return dc_fill(nsobject.create(fbase.cls(fbase.NSDATECOMPONENTS), 0)); }

void dc_put_object(u64 o, u64 at, u64 v) {
    if (v != 0) object.retain(v);
    u64 old = classes.rd(o + at);
    classes.wr(o + at, v);
    if (old != 0) object.release(old);
}

calendar.Parts dc_parts(u64 o) {
    calendar.Parts p = calendar.undefined_parts();
    for (u32 f = 0; f < calendar.FIELDS; f++) p.v[f] = dc_get(o, f);
    return p;
}

u32 field_of_sel(u64 cmd, bool setter) {
    unsafe {
        for (u32 f = 0; f < calendar.FIELDS; f++) {
            if ((setter ? SETTERS[usize(f)] : GETTERS[usize(f)]) == cmd) return f;
        }
    }
    return calendar.FIELDS;
}

extern "C" u64 quasar_NSDateComponents_init(u64 o, u64 cmd) { return dc_fill(o); }
extern "C" void quasar_NSDateComponents_dealloc(u64 o, u64 cmd) {
    if (dc_cal(o) != 0) object.release(dc_cal(o));
    if (dc_zone(o) != 0) object.release(dc_zone(o));
    nsobject.dispose(o);
}
extern "C" i64 quasar_NSDateComponents_field(u64 o, u64 cmd) {
    u32 f = field_of_sel(cmd, false);
    return f < calendar.FIELDS ? dc_get(o, f) : calendar.UNDEFINED;
}
extern "C" void quasar_NSDateComponents_setField(u64 o, u64 cmd, i64 v) {
    u32 f = field_of_sel(cmd, true);
    if (f < calendar.FIELDS) dc_set(o, f, v);
}
extern "C" i64 quasar_NSDateComponents_valueForComponent(u64 o, u64 cmd, u64 unit) {
    u32 f = calendar.field_of(unit);
    return f < calendar.FIELDS ? dc_get(o, f) : calendar.UNDEFINED;
}
extern "C" void quasar_NSDateComponents_setValueForComponent(u64 o, u64 cmd, i64 v, u64 unit) {
    u32 f = calendar.field_of(unit);
    if (f < calendar.FIELDS) dc_set(o, f, v);
}
extern "C" u64 quasar_NSDateComponents_calendar(u64 o, u64 cmd) { return dc_cal(o); }
extern "C" void quasar_NSDateComponents_setCalendar(u64 o, u64 cmd, u64 c) {
    if (c != 0) need_calendar(c, "-[NSDateComponents setCalendar:]");
    u64 copy = c == 0 ? 0 : calendar.copy(c);
    dc_put_object(o, 128, copy);
    if (copy != 0) object.release(copy);
}
extern "C" u64 quasar_NSDateComponents_timeZone(u64 o, u64 cmd) { return dc_zone(o); }
extern "C" void quasar_NSDateComponents_setTimeZone(u64 o, u64 cmd, u64 z) {
    if (z != 0) need_zone(z, "-[NSDateComponents setTimeZone:]");
    dc_put_object(o, 136, z);
}
extern "C" u8 quasar_NSDateComponents_isLeapMonth(u64 o, u64 cmd) { return classes.rd(o + 144) != 0 ? 1 : 0; }
extern "C" void quasar_NSDateComponents_setLeapMonth(u64 o, u64 cmd, u64 v) { classes.wr(o + 144, v & 0xff); }

// The date of components x in calendar c (x's time zone when it has one).
optional<f64> date_in(u64 c, u64 x) {
    calendar.Parts p = dc_parts(x);
    if (dc_zone(x) == 0) return calendar.compose(c, &p);
    u64 t = calendar.copy(c);
    calendar.set_zone(t, dc_zone(x));
    optional<f64> r = calendar.compose(t, &p);
    object.release(t);
    return r;
}

extern "C" u64 quasar_NSDateComponents_date(u64 o, u64 cmd) {
    if (dc_cal(o) == 0) return 0;
    if (date_in(dc_cal(o), o) is some(t)) return fbase.ar(date.make(t));
    return 0;
}

// The defined fields round-trip through the calendar.
bool valid_in(u64 c, u64 o) {
    if (date_in(c, o) is some(t)) {
        u64 cal = c;
        bool own = false;
        if (dc_zone(o) != 0) {
            cal = calendar.copy(c);
            calendar.set_zone(cal, dc_zone(o));
            own = true;
        }
        calendar.Parts back = calendar.decompose(cal, t);
        if (own) object.release(cal);
        for (u32 f = 0; f < calendar.FIELDS; f++) {
            i64 v = dc_get(o, f);
            if (v != calendar.UNDEFINED && v != back.v[f]) return false;
        }
        return true;
    }
    return false;
}
extern "C" u8 quasar_NSDateComponents_isValidDate(u64 o, u64 cmd) { return dc_cal(o) != 0 && valid_in(dc_cal(o), o) ? 1 : 0; }
extern "C" u8 quasar_NSDateComponents_isValidDateInCalendar(u64 o, u64 cmd, u64 c) {
    need_calendar(c, "-[NSDateComponents isValidDateInCalendar:]");
    return valid_in(c, o) ? 1 : 0;
}

bool same_object(u64 a, u64 b) { return a == b || (a != 0 && b != 0 && object.equal(a, b)); }

extern "C" u8 quasar_NSDateComponents_isEqual(u64 o, u64 cmd, u64 x) {
    if (x == o) return 1;
    if (x == 0 || !fbase.kind_of(x, fbase.cls(fbase.NSDATECOMPONENTS))) return 0;
    for (u32 f = 0; f < calendar.FIELDS; f++) {
        if (dc_get(o, f) != dc_get(x, f)) return 0;
    }
    return same_object(dc_cal(o), dc_cal(x)) && same_object(dc_zone(o), dc_zone(x)) && classes.rd(o + 144) == classes.rd(x + 144) ? 1 : 0;
}
@overflow(wrap) extern "C" u64 quasar_NSDateComponents_hash(u64 o, u64 cmd) {
    u64 h = 0;
    for (u32 f = 0; f < calendar.FIELDS; f++) h = h * 31 + classes.rd(o + 8 + u64(f) * 8);
    return h;
}
extern "C" u64 quasar_NSDateComponents_copy(u64 o, u64 cmd) {
    u64 r = dc_new();
    for (u32 f = 0; f < calendar.FIELDS; f++) dc_set(r, f, dc_get(o, f));
    dc_put_object(r, 128, dc_cal(o));
    dc_put_object(r, 136, dc_zone(o));
    classes.wr(r + 144, classes.rd(o + 144));
    return r;
}
extern "C" u64 quasar_NSDateComponents_copyWithZone(u64 o, u64 cmd, u64 z) { return quasar_NSDateComponents_copy(o, cmd); }

str<'static> field_name(u32 f) {
    switch (f) {
        case 0: return "era";
        case 1: return "year";
        case 2: return "month";
        case 3: return "day";
        case 4: return "hour";
        case 5: return "minute";
        case 6: return "second";
        case 7: return "nanosecond";
        case 8: return "weekday";
        case 9: return "weekdayOrdinal";
        case 10: return "quarter";
        case 11: return "weekOfMonth";
        case 12: return "weekOfYear";
        case 13: return "yearForWeekOfYear";
        default: return "dayOfYear";
    }
}
str<'static> setter_name(u32 f) {
    switch (f) {
        case 0: return "setEra:";
        case 1: return "setYear:";
        case 2: return "setMonth:";
        case 3: return "setDay:";
        case 4: return "setHour:";
        case 5: return "setMinute:";
        case 6: return "setSecond:";
        case 7: return "setNanosecond:";
        case 8: return "setWeekday:";
        case 9: return "setWeekdayOrdinal:";
        case 10: return "setQuarter:";
        case 11: return "setWeekOfMonth:";
        case 12: return "setWeekOfYear:";
        case 13: return "setYearForWeekOfYear:";
        default: return "setDayOfYear:";
    }
}

// "{year 2024, month 3, day 10}": the defined fields (OW-1: macOS's
// description has another form).
extern "C" u64 quasar_NSDateComponents_description(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    buf.byte(&mut b, u8('{'));
    bool first = true;
    for (u32 f = 0; f < calendar.FIELDS; f++) {
        i64 v = dc_get(o, f);
        if (v == calendar.UNDEFINED) continue;
        if (!first) buf.text(&mut b, ", ");
        first = false;
        buf.text(&mut b, field_name(f));
        buf.byte(&mut b, u8(' '));
        buf.signed(&mut b, v);
    }
    buf.byte(&mut b, u8('}'));
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return fbase.ar(s);
}

// ---- NSCalendar -------------------------------------------------------------------------------

u64 cal_new(str id) { return calendar.make(id, 0); }

extern "C" u64 quasar_NSCalendar_current(u64 c, u64 cmd) { return fbase.ar(cal_new("gregorian")); }
extern "C" u64 quasar_NSCalendar_withIdentifier(u64 c, u64 cmd, u64 id) {
    if (id == 0 || !string.is_string(id)) fail("+[NSCalendar calendarWithIdentifier:]", "the identifier is not a string");
    u64 r = calendar.quasar_CFCalendarCreateWithIdentifier(0, id);
    return r == 0 ? 0 : fbase.ar(r);
}
extern "C" u64 quasar_NSCalendar_initWithIdentifier(u64 o, u64 cmd, u64 id) {
    fbase.drop(o);
    if (id == 0 || !string.is_string(id)) fail("-[NSCalendar initWithCalendarIdentifier:]", "the identifier is not a string");
    return calendar.quasar_CFCalendarCreateWithIdentifier(0, id);
}
extern "C" u64 quasar_NSCalendar_identifier(u64 c, u64 cmd) { return calendar.identifier(c); }
extern "C" u64 quasar_NSCalendar_timeZone(u64 c, u64 cmd) { return calendar.zone(c); }
extern "C" void quasar_NSCalendar_setTimeZone(u64 c, u64 cmd, u64 z) {
    if (z != 0) need_zone(z, "-[NSCalendar setTimeZone:]");
    calendar.quasar_CFCalendarSetTimeZone(c, z);
}
extern "C" u64 quasar_NSCalendar_locale(u64 c, u64 cmd) { return calendar.locale(c); }
extern "C" void quasar_NSCalendar_setLocale(u64 c, u64 cmd, u64 l) { calendar.set_locale(c, l); }
extern "C" u64 quasar_NSCalendar_firstWeekday(u64 c, u64 cmd) { return u64(calendar.first_weekday(c)); }
extern "C" void quasar_NSCalendar_setFirstWeekday(u64 c, u64 cmd, u64 v) { bool ok = calendar.set_first_weekday(c, base.int64(v)); }
extern "C" u64 quasar_NSCalendar_minimumDays(u64 c, u64 cmd) { return u64(calendar.min_days(c)); }
extern "C" void quasar_NSCalendar_setMinimumDays(u64 c, u64 cmd, u64 v) { bool ok = calendar.set_min_days(c, base.int64(v)); }

// Components (autoreleased) with the fields of mask set from p.
u64 components_from(u64 c, const calendar.Parts& p, u64 mask) {
    u64 r = dc_new();
    for (u32 f = 0; f < calendar.FIELDS; f++) {
        if ((mask & calendar.unit_of(f)) != 0) dc_set(r, f, p->v[f]);
    }
    if ((mask & UNIT_CALENDAR) != 0) quasar_NSDateComponents_setCalendar(r, 0, c);
    if ((mask & UNIT_TIME_ZONE) != 0) dc_put_object(r, 136, calendar.zone(c));
    return fbase.ar(r);
}

extern "C" u64 quasar_NSCalendar_componentsFromDate(u64 c, u64 cmd, u64 mask, u64 d) {
    calendar.Parts p = calendar.decompose(c, time_of(d, "-[NSCalendar components:fromDate:]"));
    return components_from(c, &p, mask);
}
extern "C" i64 quasar_NSCalendar_componentFromDate(u64 c, u64 cmd, u64 unit, u64 d) {
    calendar.Parts p = calendar.decompose(c, time_of(d, "-[NSCalendar component:fromDate:]"));
    u32 f = calendar.field_of(unit);
    return f < calendar.FIELDS ? p.v[f] : calendar.UNDEFINED;
}
extern "C" u64 quasar_NSCalendar_componentsInTimeZone(u64 c, u64 cmd, u64 z, u64 d) {
    need_zone(z, "-[NSCalendar componentsInTimeZone:fromDate:]");
    f64 t = time_of(d, "-[NSCalendar componentsInTimeZone:fromDate:]");
    u64 k = calendar.copy(c);
    calendar.set_zone(k, z);
    calendar.Parts p = calendar.decompose(k, t);
    u64 r = components_from(k, &p, 0xffffffff | UNIT_CALENDAR | UNIT_TIME_ZONE);
    object.release(k);
    return r;
}
extern "C" u64 quasar_NSCalendar_dateFromComponents(u64 c, u64 cmd, u64 x) {
    if (x == 0 || !fbase.kind_of(x, fbase.cls(fbase.NSDATECOMPONENTS))) fail("-[NSCalendar dateFromComponents:]", "the argument is not an NSDateComponents");
    if (date_in(c, x) is some(t)) return fbase.ar(date.make(t));
    return 0;
}

// The amounts of components x (undefined fields add nothing).
calendar.Parts amounts(u64 x) {
    calendar.Parts p = calendar.zero_parts();
    for (u32 f = 0; f < calendar.FIELDS; f++) {
        i64 v = dc_get(x, f);
        if (v != calendar.UNDEFINED) p.v[f] = v;
    }
    return p;
}

extern "C" u64 quasar_NSCalendar_dateByAddingComponents(u64 c, u64 cmd, u64 x, u64 d, u64 opts) {
    if (x == 0 || !fbase.kind_of(x, fbase.cls(fbase.NSDATECOMPONENTS))) fail("-[NSCalendar dateByAddingComponents:toDate:options:]", "the components are not an NSDateComponents");
    f64 t = time_of(d, "-[NSCalendar dateByAddingComponents:toDate:options:]");
    calendar.Parts p = amounts(x);
    return fbase.ar(date.make(calendar.add(c, t, &p)));
}
extern "C" u64 quasar_NSCalendar_dateByAddingUnit(u64 c, u64 cmd, u64 unit, i64 v, u64 d, u64 opts) {
    f64 t = time_of(d, "-[NSCalendar dateByAddingUnit:value:toDate:options:]");
    u32 f = calendar.field_of(unit);
    if (f >= calendar.FIELDS) return 0;
    calendar.Parts p = calendar.zero_parts();
    p.v[f] = v;
    return fbase.ar(date.make(calendar.add(c, t, &p)));
}
extern "C" u64 quasar_NSCalendar_componentsFromDateToDate(u64 c, u64 cmd, u64 mask, u64 a, u64 b, u64 opts) {
    f64 ta = time_of(a, "-[NSCalendar components:fromDate:toDate:options:]");
    f64 tb = time_of(b, "-[NSCalendar components:fromDate:toDate:options:]");
    calendar.Parts p = calendar.difference(c, ta, tb, mask);
    return components_from(c, &p, mask);
}

f64 start_of_day(u64 c, f64 t) {
    if (calendar.start_of(c, calendar.unit_of(calendar.DAY), t) is some(s)) return s;
    return t;
}
extern "C" u64 quasar_NSCalendar_startOfDay(u64 c, u64 cmd, u64 d) {
    return fbase.ar(date.make(start_of_day(c, time_of(d, "-[NSCalendar startOfDayForDate:]"))));
}
bool same_day(u64 c, f64 a, f64 b) {
    calendar.Parts p = calendar.decompose(c, a);
    calendar.Parts q = calendar.decompose(c, b);
    return p.v[calendar.ERA] == q.v[calendar.ERA] && p.v[calendar.YEAR] == q.v[calendar.YEAR] && p.v[calendar.MONTH] == q.v[calendar.MONTH] &&
           p.v[calendar.DAY] == q.v[calendar.DAY];
}
extern "C" u8 quasar_NSCalendar_isSameDay(u64 c, u64 cmd, u64 a, u64 b) {
    return same_day(c, time_of(a, "-[NSCalendar isDate:inSameDayAsDate:]"), time_of(b, "-[NSCalendar isDate:inSameDayAsDate:]")) ? 1 : 0;
}
bool day_offset(u64 c, f64 t, i64 days) {
    calendar.Parts p = calendar.zero_parts();
    p.v[calendar.DAY] = days;
    return same_day(c, t, calendar.add(c, now(), &p));
}
extern "C" u8 quasar_NSCalendar_isToday(u64 c, u64 cmd, u64 d) { return day_offset(c, time_of(d, "-[NSCalendar isDateInToday:]"), 0) ? 1 : 0; }
extern "C" u8 quasar_NSCalendar_isYesterday(u64 c, u64 cmd, u64 d) { return day_offset(c, time_of(d, "-[NSCalendar isDateInYesterday:]"), -1) ? 1 : 0; }
extern "C" u8 quasar_NSCalendar_isTomorrow(u64 c, u64 cmd, u64 d) { return day_offset(c, time_of(d, "-[NSCalendar isDateInTomorrow:]"), 1) ? 1 : 0; }
// Saturday and Sunday (en_US_POSIX's weekend).
extern "C" u8 quasar_NSCalendar_isWeekend(u64 c, u64 cmd, u64 d) {
    calendar.Parts p = calendar.decompose(c, time_of(d, "-[NSCalendar isDateInWeekend:]"));
    return p.v[calendar.WEEKDAY] == 1 || p.v[calendar.WEEKDAY] == 7 ? 1 : 0;
}
extern "C" string.Range quasar_NSCalendar_rangeOfUnit(u64 c, u64 cmd, u64 small, u64 large, u64 d) {
    calendar.Span s = calendar.range(c, small, large, time_of(d, "-[NSCalendar rangeOfUnit:inUnit:forDate:]"));
    if (s.len == 0) return string.Range{.loc = bitcast::<i64>(NOT_FOUND), .len = 0};
    return string.Range{.loc = s.loc, .len = s.len};
}
extern "C" u64 quasar_NSCalendar_ordinality(u64 c, u64 cmd, u64 small, u64 large, u64 d) {
    i64 n = calendar.ordinality(c, small, large, time_of(d, "-[NSCalendar ordinalityOfUnit:inUnit:forDate:]"));
    return n == 0 ? NOT_FOUND : u64(n);
}
extern "C" u8 quasar_NSCalendar_rangeOfUnitStart(u64 c, u64 cmd, u64 unit, u64 start_out, u64 interval_out, u64 d) {
    f64 t = time_of(d, "-[NSCalendar rangeOfUnit:startDate:interval:forDate:]");
    if (calendar.start_of(c, unit, t) is some(s)) {
        if (start_out != 0) base.store64(start_out, fbase.ar(date.make(s)));
        if (interval_out != 0) base.store64(interval_out, bitcast::<u64>(calendar.length_of(c, unit, s)));
        return 1;
    }
    return 0;
}
extern "C" u64 quasar_NSCalendar_dateWithEra(u64 c, u64 cmd, i64 era, i64 y, i64 m, i64 d, i64 h, i64 mi, i64 s, i64 ns) {
    calendar.Parts p = calendar.undefined_parts();
    p.v[calendar.ERA] = era;
    p.v[calendar.YEAR] = y;
    p.v[calendar.MONTH] = m;
    p.v[calendar.DAY] = d;
    p.v[calendar.HOUR] = h;
    p.v[calendar.MINUTE] = mi;
    p.v[calendar.SECOND] = s;
    p.v[calendar.NANOSECOND] = ns;
    if (calendar.compose(c, &p) is some(t)) return fbase.ar(date.make(t));
    return 0;
}
// Hours 0-23, minutes and seconds 0-59; otherwise nil. The date's day
// with that time (the next existing time when the clock skips it).
extern "C" u64 quasar_NSCalendar_dateBySettingHour(u64 c, u64 cmd, i64 h, i64 mi, i64 s, u64 d, u64 opts) {
    f64 t = time_of(d, "-[NSCalendar dateBySettingHour:minute:second:ofDate:options:]");
    if (h < 0 || h > 23 || mi < 0 || mi > 59 || s < 0 || s > 59) return 0;
    calendar.Parts p = calendar.decompose(c, t);
    calendar.Parts q = calendar.undefined_parts();
    q.v[calendar.ERA] = p.v[calendar.ERA];
    q.v[calendar.YEAR] = p.v[calendar.YEAR];
    q.v[calendar.MONTH] = p.v[calendar.MONTH];
    q.v[calendar.DAY] = p.v[calendar.DAY];
    q.v[calendar.HOUR] = h;
    q.v[calendar.MINUTE] = mi;
    q.v[calendar.SECOND] = s;
    if (calendar.compose(c, &q) is some(r)) return fbase.ar(date.make(r));
    return 0;
}
// Compares the starts of the units containing the two dates.
extern "C" i64 quasar_NSCalendar_compareDate(u64 c, u64 cmd, u64 a, u64 b, u64 unit) {
    f64 ta = time_of(a, "-[NSCalendar compareDate:toDate:toUnitGranularity:]");
    f64 tb = time_of(b, "-[NSCalendar compareDate:toDate:toUnitGranularity:]");
    if (unit == calendar.unit_of(calendar.NANOSECOND)) return date.compare_times(ta, tb);
    u64 u = unit;
    if (u == calendar.unit_of(calendar.ERA)) u = calendar.unit_of(calendar.YEAR);
    if (calendar.start_of(c, u, ta) is some(sa)) {
        if (calendar.start_of(c, u, tb) is some(sb)) return date.compare_times(sa, sb);
    }
    return date.compare_times(ta, tb);
}
extern "C" u8 quasar_NSCalendar_isDateEqual(u64 c, u64 cmd, u64 a, u64 b, u64 unit) {
    return quasar_NSCalendar_compareDate(c, cmd, a, b, unit) == 0 ? 1 : 0;
}

// English names (en_US_POSIX; FD-6).
u64 names(str<'static> all, u32 n) {
    u64 a = array.make(object.array_callbacks(), true);
    usize start = 0;
    for (usize i = 0; i <= all.len; i++) {
        bool end = i == all.len;
        unsafe { if (!end && all.as_ptr()[i] != u8(',')) continue; }
        u64 s = string.from_str(all.sub(start, i));
        array.append(a, s);
        object.release(s);
        start = i + 1;
    }
    return fbase.ar(a);
}
extern "C" u64 quasar_NSCalendar_weekdaySymbols(u64 c, u64 cmd) { return names("Sunday,Monday,Tuesday,Wednesday,Thursday,Friday,Saturday", 7); }
extern "C" u64 quasar_NSCalendar_shortWeekdaySymbols(u64 c, u64 cmd) { return names("Sun,Mon,Tue,Wed,Thu,Fri,Sat", 7); }
extern "C" u64 quasar_NSCalendar_veryShortWeekdaySymbols(u64 c, u64 cmd) { return names("S,M,T,W,T,F,S", 7); }
extern "C" u64 quasar_NSCalendar_monthSymbols(u64 c, u64 cmd) {
    return names("January,February,March,April,May,June,July,August,September,October,November,December", 12);
}
extern "C" u64 quasar_NSCalendar_shortMonthSymbols(u64 c, u64 cmd) { return names("Jan,Feb,Mar,Apr,May,Jun,Jul,Aug,Sep,Oct,Nov,Dec", 12); }
extern "C" u64 quasar_NSCalendar_veryShortMonthSymbols(u64 c, u64 cmd) { return names("J,F,M,A,M,J,J,A,S,O,N,D", 12); }
extern "C" u64 quasar_NSCalendar_eraSymbols(u64 c, u64 cmd) { return names("BC,AD", 2); }
extern "C" u64 quasar_NSCalendar_AMSymbol(u64 c, u64 cmd) { return fbase.ar(string.from_str("AM")); }
extern "C" u64 quasar_NSCalendar_PMSymbol(u64 c, u64 cmd) { return fbase.ar(string.from_str("PM")); }
extern "C" u64 quasar_NSCalendar_copy(u64 c, u64 cmd) { return calendar.copy(c); }
extern "C" u64 quasar_NSCalendar_copyWithZone(u64 c, u64 cmd, u64 z) { return calendar.copy(c); }
extern "C" u8 quasar_NSCalendar_isEqual(u64 c, u64 cmd, u64 o) { return calendar.is_calendar(o) && object.equal(c, o) ? 1 : 0; }
extern "C" u64 quasar_NSCalendar_hash(u64 c, u64 cmd) { return calendar.quasar_cf_calendar_hash_op(c); }

// ---- NSDateInterval ---------------------------------------------------------------------------

// isa, +8 start (a CFDate), +16 duration (f64).
constexpr u32 DI_SIZE = 24;

u64 di_start(u64 o) { return classes.rd(o + 8); }
f64 di_duration(u64 o) { return bitcast::<f64>(classes.rd(o + 16)); }

u64 di_fill(u64 o, f64 start, f64 duration, str what) {
    if (!(duration >= 0.0)) {
        nsobject.dispose(o);
        fail(what, "the duration is negative");
    }
    classes.wr(o + 8, date.make(start));
    classes.wr(o + 16, bitcast::<u64>(duration));
    return o;
}
bool is_interval(u64 o) { return o != 0 && fbase.kind_of(o, fbase.cls(fbase.NSDATEINTERVAL)); }
void need_interval(u64 o, str what) {
    if (!is_interval(o)) fail(what, o == 0 ? "nil argument" : "the argument is not an NSDateInterval");
}

extern "C" u64 quasar_NSDateInterval_init(u64 o, u64 cmd) { return di_fill(o, now(), 0.0, "-[NSDateInterval init]"); }
extern "C" u64 quasar_NSDateInterval_initDuration(u64 o, u64 cmd, u64 s, f64 d) {
    f64 t = time_of(s, "-[NSDateInterval initWithStartDate:duration:]");
    return di_fill(o, t, d, "-[NSDateInterval initWithStartDate:duration:]");
}
extern "C" u64 quasar_NSDateInterval_initEnd(u64 o, u64 cmd, u64 s, u64 e) {
    f64 a = time_of(s, "-[NSDateInterval initWithStartDate:endDate:]");
    f64 b = time_of(e, "-[NSDateInterval initWithStartDate:endDate:]");
    return di_fill(o, a, b - a, "-[NSDateInterval initWithStartDate:endDate:]");
}
extern "C" void quasar_NSDateInterval_dealloc(u64 o, u64 cmd) {
    if (di_start(o) != 0) object.release(di_start(o));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSDateInterval_startDate(u64 o, u64 cmd) { return di_start(o); }
extern "C" u64 quasar_NSDateInterval_endDate(u64 o, u64 cmd) { return fbase.ar(date.make(date.time(di_start(o)) + di_duration(o))); }
extern "C" f64 quasar_NSDateInterval_duration(u64 o, u64 cmd) { return di_duration(o); }
// By start, then by duration.
extern "C" i64 quasar_NSDateInterval_compare(u64 o, u64 cmd, u64 x) {
    need_interval(x, "-[NSDateInterval compare:]");
    i64 r = date.compare_times(date.time(di_start(o)), date.time(di_start(x)));
    if (r != 0) return r;
    return date.compare_times(di_duration(o), di_duration(x));
}
extern "C" u8 quasar_NSDateInterval_isEqualToInterval(u64 o, u64 cmd, u64 x) {
    if (!is_interval(x)) return 0;
    return date.time(di_start(o)) == date.time(di_start(x)) && di_duration(o) == di_duration(x) ? 1 : 0;
}
@overflow(wrap) extern "C" u64 quasar_NSDateInterval_hash(u64 o, u64 cmd) {
    return date.quasar_cf_date_hash_op(di_start(o)) * 31 + bitcast::<u64>(di_duration(o));
}
extern "C" u8 quasar_NSDateInterval_intersects(u64 o, u64 cmd, u64 x) {
    need_interval(x, "-[NSDateInterval intersectsDateInterval:]");
    f64 a0 = date.time(di_start(o));
    f64 b0 = date.time(di_start(x));
    return a0 <= b0 + di_duration(x) && b0 <= a0 + di_duration(o) ? 1 : 0;
}
extern "C" u64 quasar_NSDateInterval_intersection(u64 o, u64 cmd, u64 x) {
    need_interval(x, "-[NSDateInterval intersectionWithDateInterval:]");
    if (quasar_NSDateInterval_intersects(o, cmd, x) == 0) return 0;
    f64 a0 = date.time(di_start(o));
    f64 b0 = date.time(di_start(x));
    f64 s = a0 > b0 ? a0 : b0;
    f64 e1 = a0 + di_duration(o);
    f64 e2 = b0 + di_duration(x);
    f64 e = e1 < e2 ? e1 : e2;
    u64 r = nsobject.create(fbase.cls(fbase.NSDATEINTERVAL), 0);
    return fbase.ar(di_fill(r, s, e - s, "-[NSDateInterval intersectionWithDateInterval:]"));
}
extern "C" u8 quasar_NSDateInterval_contains(u64 o, u64 cmd, u64 d) {
    f64 t = time_of(d, "-[NSDateInterval containsDate:]");
    f64 s = date.time(di_start(o));
    return t >= s && t <= s + di_duration(o) ? 1 : 0;
}
extern "C" u64 quasar_NSDateInterval_copy(u64 o, u64 cmd) { return fbase.retain(o); }
extern "C" u64 quasar_NSDateInterval_copyWithZone(u64 o, u64 cmd, u64 z) { return fbase.retain(o); }
extern "C" u64 quasar_NSDateInterval_description(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    u64 s = date.describe_time(date.time(di_start(o)));
    u64 e = date.describe_time(date.time(di_start(o)) + di_duration(o));
    string.utf8(s, &mut b);
    buf.text(&mut b, " to ");
    string.utf8(e, &mut b);
    object.release(s);
    object.release(e);
    u64 r = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return fbase.ar(r);
}

// ---- NSFormatter and NSISO8601DateFormatter ----------------------------------------------------

extern "C" u64 quasar_NSFormatter_stringForObjectValue(u64 o, u64 cmd, u64 v) { return 0; }

// The NSISO8601DateFormatOptions bits.
constexpr u64 O_YEAR = 1;
constexpr u64 O_MONTH = 2;
constexpr u64 O_WEEK = 4;
constexpr u64 O_DAY = 16;
constexpr u64 O_TIME = 32;
constexpr u64 O_ZONE = 64;
constexpr u64 O_SPACE = 128;
constexpr u64 O_DASH = 256;
constexpr u64 O_COLON = 512;
constexpr u64 O_COLON_ZONE = 1024;
constexpr u64 O_FRACTION = 2048;
constexpr u64 O_INTERNET = 1907;

// isa, +8 options, +16 time zone (retained).
constexpr u32 IF_SIZE = 24;

u64 if_zone(u64 o) { return classes.rd(o + 16); }
u64 if_opts(u64 o) { return classes.rd(o + 8); }

extern "C" u64 quasar_NSISO8601DateFormatter_init(u64 o, u64 cmd) {
    classes.wr(o + 8, O_INTERNET);
    classes.wr(o + 16, timezone.gmt());
    return o;
}
extern "C" void quasar_NSISO8601DateFormatter_dealloc(u64 o, u64 cmd) {
    if (if_zone(o) != 0) object.release(if_zone(o));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSISO8601DateFormatter_formatOptions(u64 o, u64 cmd) { return if_opts(o); }
extern "C" void quasar_NSISO8601DateFormatter_setFormatOptions(u64 o, u64 cmd, u64 v) { classes.wr(o + 8, v); }
extern "C" u64 quasar_NSISO8601DateFormatter_timeZone(u64 o, u64 cmd) { return if_zone(o); }
extern "C" void quasar_NSISO8601DateFormatter_setTimeZone(u64 o, u64 cmd, u64 z) {
    u64 nz = 0;
    if (z == 0) {
        nz = timezone.gmt();
    } else {
        need_zone(z, "-[NSISO8601DateFormatter setTimeZone:]");
        object.retain(z);
        nz = z;
    }
    u64 old = if_zone(o);
    classes.wr(o + 16, nz);
    if (old != 0) object.release(old);
}

void two(buf.Buf& b, i64 v) {
    buf.byte(b, u8('0') + u8(v / 10));
    buf.byte(b, u8('0') + u8(v % 10));
}

// The text of at in zone z with options opts (+1).
public u64 iso_format(f64 at, u64 z, u64 opts) {
    u64 c = calendar.make("iso8601", z);
    calendar.Parts p = calendar.decompose(c, at);
    object.release(c);
    buf.Buf b = buf.make();
    bool week = (opts & O_WEEK) != 0;
    bool dash = (opts & O_DASH) != 0;
    bool any = false;
    if ((opts & O_YEAR) != 0) {
        i64 y = week ? p.v[calendar.YEAR_FOR_WEEK] : (p.v[calendar.ERA] == 0 ? 1 - p.v[calendar.YEAR] : p.v[calendar.YEAR]);
        date.padded(&mut b, y, 4);
        any = true;
    }
    if ((opts & O_MONTH) != 0 && !week) {
        if (any && dash) buf.byte(&mut b, u8('-'));
        two(&mut b, p.v[calendar.MONTH]);
        any = true;
    }
    if (week) {
        if (any && dash) buf.byte(&mut b, u8('-'));
        buf.byte(&mut b, u8('W'));
        two(&mut b, p.v[calendar.WEEK_OF_YEAR]);
        any = true;
    }
    if ((opts & O_DAY) != 0) {
        if (any && dash) buf.byte(&mut b, u8('-'));
        if (week) {
            buf.byte(&mut b, u8('0') + u8(civil.floor_mod(p.v[calendar.WEEKDAY] - 2, 7) + 1));
        } else if ((opts & O_MONTH) != 0) {
            two(&mut b, p.v[calendar.DAY]);
        } else {
            date.padded(&mut b, p.v[calendar.DAY_OF_YEAR], 3);
        }
        any = true;
    }
    if ((opts & O_TIME) != 0) {
        if (any) buf.byte(&mut b, (opts & O_SPACE) != 0 ? u8(' ') : u8('T'));
        bool colon = (opts & O_COLON) != 0;
        two(&mut b, p.v[calendar.HOUR]);
        if (colon) buf.byte(&mut b, u8(':'));
        two(&mut b, p.v[calendar.MINUTE]);
        if (colon) buf.byte(&mut b, u8(':'));
        two(&mut b, p.v[calendar.SECOND]);
        if ((opts & O_FRACTION) != 0) {
            buf.byte(&mut b, u8('.'));
            date.padded(&mut b, p.v[calendar.NANOSECOND] / 1000000, 3);
        }
    }
    if ((opts & O_ZONE) != 0) {
        i64 off = timezone.offset_at(z, at);
        if (off == 0) {
            buf.byte(&mut b, u8('Z'));
        } else {
            buf.byte(&mut b, off < 0 ? u8('-') : u8('+'));
            i64 a = off < 0 ? -off : off;
            two(&mut b, a / 3600);
            if ((opts & O_COLON_ZONE) != 0) buf.byte(&mut b, u8(':'));
            two(&mut b, (a / 60) % 60);
        }
    }
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}

struct In {
    u64 p;
    usize n;
    usize i;
    bool ok;
}

u8 peek(const In& r) { return r->i < r->n ? base.load8(r->p + u64(r->i)) : 0; }
void expect(In& r, u8 c) {
    if (peek(r) == c) {
        r->i++;
    } else {
        r->ok = false;
    }
}
i64 digits(In& r, u32 count) {
    i64 v = 0;
    for (u32 k = 0; k < count; k++) {
        u8 c = peek(r);
        if (c < u8('0') || c > u8('9')) {
            r->ok = false;
            return 0;
        }
        v = v * 10 + i64(c - u8('0'));
        r->i++;
    }
    return v;
}

// The date text s describes with options opts, or none.
public optional<f64> iso_parse(u64 s, u64 z, u64 opts) {
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    In r = In{.p = b.p, .n = b.len, .i = 0, .ok = true};
    bool week = (opts & O_WEEK) != 0;
    bool dash = (opts & O_DASH) != 0;
    bool any = false;
    calendar.Parts p = calendar.undefined_parts();
    i64 y = 2000;
    if ((opts & O_YEAR) != 0) {
        y = digits(&mut r, 4);
        any = true;
    }
    if ((opts & O_MONTH) != 0 && !week) {
        if (any && dash) expect(&mut r, u8('-'));
        p.v[calendar.MONTH] = digits(&mut r, 2);
        if (r.ok && (p.v[calendar.MONTH] < 1 || p.v[calendar.MONTH] > 12)) r.ok = false;
        any = true;
    }
    if (week) {
        if (any && dash) expect(&mut r, u8('-'));
        expect(&mut r, u8('W'));
        p.v[calendar.WEEK_OF_YEAR] = digits(&mut r, 2);
        if (r.ok && (p.v[calendar.WEEK_OF_YEAR] < 1 || p.v[calendar.WEEK_OF_YEAR] > 53)) r.ok = false;
        p.v[calendar.YEAR_FOR_WEEK] = y;
        any = true;
    }
    if ((opts & O_DAY) != 0) {
        if (any && dash) expect(&mut r, u8('-'));
        if (week) {
            i64 wd = digits(&mut r, 1);
            if (r.ok && (wd < 1 || wd > 7)) r.ok = false;
            p.v[calendar.WEEKDAY] = civil.floor_mod(wd, 7) + 1;
        } else if ((opts & O_MONTH) != 0) {
            p.v[calendar.DAY] = digits(&mut r, 2);
            if (r.ok && (p.v[calendar.DAY] < 1 || p.v[calendar.DAY] > civil.hybrid_days_in_month(y, p.v[calendar.MONTH]))) r.ok = false;
        } else {
            p.v[calendar.DAY_OF_YEAR] = digits(&mut r, 3);
            i64 len = civil.days_from_hybrid(y + 1, 1, 1) - civil.days_from_hybrid(y, 1, 1);
            if (r.ok && (p.v[calendar.DAY_OF_YEAR] < 1 || p.v[calendar.DAY_OF_YEAR] > len)) r.ok = false;
        }
        any = true;
    }
    if (!week) p.v[calendar.YEAR] = y;
    i64 frac_ns = 0;
    if ((opts & O_TIME) != 0) {
        if (any) expect(&mut r, (opts & O_SPACE) != 0 ? u8(' ') : u8('T'));
        bool colon = (opts & O_COLON) != 0;
        p.v[calendar.HOUR] = digits(&mut r, 2);
        if (colon) expect(&mut r, u8(':'));
        p.v[calendar.MINUTE] = digits(&mut r, 2);
        if (colon) expect(&mut r, u8(':'));
        p.v[calendar.SECOND] = digits(&mut r, 2);
        if (r.ok && (p.v[calendar.HOUR] > 23 || p.v[calendar.MINUTE] > 59 || p.v[calendar.SECOND] > 59)) r.ok = false;
        if ((opts & O_FRACTION) != 0) {
            expect(&mut r, u8('.'));
            i64 scale = 100000000;
            u32 n = 0;
            while (r.ok && peek(&r) >= u8('0') && peek(&r) <= u8('9')) {
                if (n < 9) frac_ns = frac_ns + i64(peek(&r) - u8('0')) * scale;
                scale = scale / 10;
                n++;
                r.i++;
            }
            if (n == 0) r.ok = false;
        }
    }
    optional<i64> fixed = none;
    if ((opts & O_ZONE) != 0 && r.ok) {
        u8 c = peek(&r);
        if (c == u8('Z')) {
            r.i++;
            fixed = some(0);
        } else if (c == u8('+') || c == u8('-')) {
            r.i++;
            i64 h = digits(&mut r, 2);
            if (peek(&r) == u8(':')) r.i++;
            i64 m = digits(&mut r, 2);
            if (r.ok && (h > 18 || m > 59)) r.ok = false;
            i64 off = h * 3600 + m * 60;
            fixed = some(c == u8('-') ? -off : off);
        } else {
            r.ok = false;
        }
    }
    bool ok = r.ok && r.i == r.n;
    buf.release(&mut b);
    if (!ok) return none;
    u64 zz = z;
    bool own = false;
    if (fixed is some(off)) {
        zz = timezone.quasar_CFTimeZoneCreateWithTimeIntervalFromGMT(0, f64(off));
        own = true;
    }
    u64 c = calendar.make("iso8601", zz);
    if (own) object.release(zz);
    optional<f64> t = calendar.compose(c, &p);
    object.release(c);
    if (t is some(v)) return some(v + f64(frac_ns) / 1000000000.0);
    return none;
}

extern "C" u64 quasar_NSISO8601DateFormatter_stringFromDate(u64 o, u64 cmd, u64 d) {
    f64 t = time_of(d, "-[NSISO8601DateFormatter stringFromDate:]");
    return fbase.ar(iso_format(t, if_zone(o), if_opts(o)));
}
extern "C" u64 quasar_NSISO8601DateFormatter_stringForObjectValue(u64 o, u64 cmd, u64 v) {
    if (!date.is_date(v)) return 0;
    return fbase.ar(iso_format(date.time(v), if_zone(o), if_opts(o)));
}
extern "C" u64 quasar_NSISO8601DateFormatter_dateFromString(u64 o, u64 cmd, u64 s) {
    if (s == 0 || !string.is_string(s)) fail("-[NSISO8601DateFormatter dateFromString:]", "the argument is not a string");
    if (iso_parse(s, if_zone(o), if_opts(o)) is some(t)) return fbase.ar(date.make(t));
    return 0;
}
extern "C" u64 quasar_NSISO8601DateFormatter_classString(u64 c, u64 cmd, u64 d, u64 z, u64 opts) {
    f64 t = time_of(d, "+[NSISO8601DateFormatter stringFromDate:timeZone:formatOptions:]");
    u64 zz = z;
    if (zz == 0) {
        zz = timezone.gmt();
    } else {
        need_zone(zz, "+[NSISO8601DateFormatter stringFromDate:timeZone:formatOptions:]");
        object.retain(zz);
    }
    u64 r = iso_format(t, zz, opts);
    object.release(zz);
    return fbase.ar(r);
}

// ---- exports ------------------------------------------------------------------------------------

public constexpr u32 COUNT = 2;
public str<'static> name(u32 i) { return i == 0 ? "_NSCalendarIdentifierGregorian" : "_NSCalendarIdentifierISO8601"; }
public u64 address(u32 i) { return i == 0 ? calendar.gregorian_cell() : calendar.iso8601_cell(); }
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

public void install() {
    u64 root = nsobject.class_object();

    u64 nc = fbase.define("NSCalendar", root, 0, 8);
    u64 cc = fbase.define("__NSCFCalendar", nc, base.class_word(calendar.TYPE), 8);
    fbase.set_cls(fbase.NSCALENDAR, nc);
    fbase.set_cls(fbase.NSCFCALENDAR, cc);
    fbase.bridged(cc);
    fbase.cm(nc, "currentCalendar", "@16@0:8", base.fn_addr(quasar_NSCalendar_current));
    fbase.cm(nc, "autoupdatingCurrentCalendar", "@16@0:8", base.fn_addr(quasar_NSCalendar_current));
    fbase.cm(nc, "calendarWithIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSCalendar_withIdentifier));
    fbase.im(nc, "initWithCalendarIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSCalendar_initWithIdentifier));
    fbase.im(nc, "calendarIdentifier", "@16@0:8", base.fn_addr(quasar_NSCalendar_identifier));
    fbase.im(nc, "timeZone", "@16@0:8", base.fn_addr(quasar_NSCalendar_timeZone));
    fbase.im(nc, "setTimeZone:", "v24@0:8@16", base.fn_addr(quasar_NSCalendar_setTimeZone));
    fbase.im(nc, "locale", "@16@0:8", base.fn_addr(quasar_NSCalendar_locale));
    fbase.im(nc, "setLocale:", "v24@0:8@16", base.fn_addr(quasar_NSCalendar_setLocale));
    fbase.im(nc, "firstWeekday", "Q16@0:8", base.fn_addr(quasar_NSCalendar_firstWeekday));
    fbase.im(nc, "setFirstWeekday:", "v24@0:8Q16", base.fn_addr(quasar_NSCalendar_setFirstWeekday));
    fbase.im(nc, "minimumDaysInFirstWeek", "Q16@0:8", base.fn_addr(quasar_NSCalendar_minimumDays));
    fbase.im(nc, "setMinimumDaysInFirstWeek:", "v24@0:8Q16", base.fn_addr(quasar_NSCalendar_setMinimumDays));
    fbase.im(nc, "components:fromDate:", "@32@0:8Q16@24", base.fn_addr(quasar_NSCalendar_componentsFromDate));
    fbase.im(nc, "component:fromDate:", "q32@0:8Q16@24", base.fn_addr(quasar_NSCalendar_componentFromDate));
    fbase.im(nc, "componentsInTimeZone:fromDate:", "@32@0:8@16@24", base.fn_addr(quasar_NSCalendar_componentsInTimeZone));
    fbase.im(nc, "dateFromComponents:", "@24@0:8@16", base.fn_addr(quasar_NSCalendar_dateFromComponents));
    fbase.im(nc, "dateByAddingComponents:toDate:options:", "@40@0:8@16@24Q32", base.fn_addr(quasar_NSCalendar_dateByAddingComponents));
    fbase.im(nc, "dateByAddingUnit:value:toDate:options:", "@48@0:8Q16q24@32Q40", base.fn_addr(quasar_NSCalendar_dateByAddingUnit));
    fbase.im(nc, "components:fromDate:toDate:options:", "@48@0:8Q16@24@32Q40", base.fn_addr(quasar_NSCalendar_componentsFromDateToDate));
    fbase.im(nc, "startOfDayForDate:", "@24@0:8@16", base.fn_addr(quasar_NSCalendar_startOfDay));
    fbase.im(nc, "isDate:inSameDayAsDate:", "c32@0:8@16@24", base.fn_addr(quasar_NSCalendar_isSameDay));
    fbase.im(nc, "isDateInToday:", "c24@0:8@16", base.fn_addr(quasar_NSCalendar_isToday));
    fbase.im(nc, "isDateInYesterday:", "c24@0:8@16", base.fn_addr(quasar_NSCalendar_isYesterday));
    fbase.im(nc, "isDateInTomorrow:", "c24@0:8@16", base.fn_addr(quasar_NSCalendar_isTomorrow));
    fbase.im(nc, "isDateInWeekend:", "c24@0:8@16", base.fn_addr(quasar_NSCalendar_isWeekend));
    fbase.im(nc, "rangeOfUnit:inUnit:forDate:", "{_NSRange=QQ}40@0:8Q16Q24@32", base.fn_addr(quasar_NSCalendar_rangeOfUnit));
    fbase.im(nc, "ordinalityOfUnit:inUnit:forDate:", "Q40@0:8Q16Q24@32", base.fn_addr(quasar_NSCalendar_ordinality));
    fbase.im(nc, "rangeOfUnit:startDate:interval:forDate:", "c48@0:8Q16^@24^d32@40", base.fn_addr(quasar_NSCalendar_rangeOfUnitStart));
    fbase.im(nc, "dateWithEra:year:month:day:hour:minute:second:nanosecond:", "@80@0:8q16q24q32q40q48q56q64q72",
             base.fn_addr(quasar_NSCalendar_dateWithEra));
    fbase.im(nc, "dateBySettingHour:minute:second:ofDate:options:", "@56@0:8q16q24q32@40Q48", base.fn_addr(quasar_NSCalendar_dateBySettingHour));
    fbase.im(nc, "compareDate:toDate:toUnitGranularity:", "q40@0:8@16@24Q32", base.fn_addr(quasar_NSCalendar_compareDate));
    fbase.im(nc, "isDate:equalToDate:toUnitGranularity:", "c40@0:8@16@24Q32", base.fn_addr(quasar_NSCalendar_isDateEqual));
    fbase.im(nc, "weekdaySymbols", "@16@0:8", base.fn_addr(quasar_NSCalendar_weekdaySymbols));
    fbase.im(nc, "shortWeekdaySymbols", "@16@0:8", base.fn_addr(quasar_NSCalendar_shortWeekdaySymbols));
    fbase.im(nc, "veryShortWeekdaySymbols", "@16@0:8", base.fn_addr(quasar_NSCalendar_veryShortWeekdaySymbols));
    fbase.im(nc, "monthSymbols", "@16@0:8", base.fn_addr(quasar_NSCalendar_monthSymbols));
    fbase.im(nc, "shortMonthSymbols", "@16@0:8", base.fn_addr(quasar_NSCalendar_shortMonthSymbols));
    fbase.im(nc, "veryShortMonthSymbols", "@16@0:8", base.fn_addr(quasar_NSCalendar_veryShortMonthSymbols));
    fbase.im(nc, "eraSymbols", "@16@0:8", base.fn_addr(quasar_NSCalendar_eraSymbols));
    fbase.im(nc, "AMSymbol", "@16@0:8", base.fn_addr(quasar_NSCalendar_AMSymbol));
    fbase.im(nc, "PMSymbol", "@16@0:8", base.fn_addr(quasar_NSCalendar_PMSymbol));
    fbase.im(nc, "copy", "@16@0:8", base.fn_addr(quasar_NSCalendar_copy));
    fbase.im(nc, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSCalendar_copyWithZone));
    fbase.im(cc, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSCalendar_isEqual));
    fbase.im(cc, "hash", "Q16@0:8", base.fn_addr(quasar_NSCalendar_hash));

    u64 dc = fbase.define("NSDateComponents", root, 0, DC_SIZE);
    fbase.set_cls(fbase.NSDATECOMPONENTS, dc);
    fbase.im(dc, "init", "@16@0:8", base.fn_addr(quasar_NSDateComponents_init));
    fbase.im(dc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDateComponents_dealloc));
    for (u32 f = 0; f < calendar.FIELDS; f++) {
        unsafe {
            GETTERS[usize(f)] = classes.sel_intern_str(field_name(f));
            SETTERS[usize(f)] = classes.sel_intern_str(setter_name(f));
        }
        fbase.im(dc, field_name(f), "q16@0:8", base.fn_addr(quasar_NSDateComponents_field));
        fbase.im(dc, setter_name(f), "v24@0:8q16", base.fn_addr(quasar_NSDateComponents_setField));
    }
    fbase.im(dc, "valueForComponent:", "q24@0:8Q16", base.fn_addr(quasar_NSDateComponents_valueForComponent));
    fbase.im(dc, "setValue:forComponent:", "v32@0:8q16Q24", base.fn_addr(quasar_NSDateComponents_setValueForComponent));
    fbase.im(dc, "calendar", "@16@0:8", base.fn_addr(quasar_NSDateComponents_calendar));
    fbase.im(dc, "setCalendar:", "v24@0:8@16", base.fn_addr(quasar_NSDateComponents_setCalendar));
    fbase.im(dc, "timeZone", "@16@0:8", base.fn_addr(quasar_NSDateComponents_timeZone));
    fbase.im(dc, "setTimeZone:", "v24@0:8@16", base.fn_addr(quasar_NSDateComponents_setTimeZone));
    fbase.im(dc, "isLeapMonth", "c16@0:8", base.fn_addr(quasar_NSDateComponents_isLeapMonth));
    fbase.im(dc, "setLeapMonth:", "v20@0:8c16", base.fn_addr(quasar_NSDateComponents_setLeapMonth));
    fbase.im(dc, "date", "@16@0:8", base.fn_addr(quasar_NSDateComponents_date));
    fbase.im(dc, "isValidDate", "c16@0:8", base.fn_addr(quasar_NSDateComponents_isValidDate));
    fbase.im(dc, "isValidDateInCalendar:", "c24@0:8@16", base.fn_addr(quasar_NSDateComponents_isValidDateInCalendar));
    fbase.im(dc, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSDateComponents_isEqual));
    fbase.im(dc, "hash", "Q16@0:8", base.fn_addr(quasar_NSDateComponents_hash));
    fbase.im(dc, "copy", "@16@0:8", base.fn_addr(quasar_NSDateComponents_copy));
    fbase.im(dc, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSDateComponents_copyWithZone));
    fbase.im(dc, "description", "@16@0:8", base.fn_addr(quasar_NSDateComponents_description));

    u64 di = fbase.define("NSDateInterval", root, 0, DI_SIZE);
    fbase.set_cls(fbase.NSDATEINTERVAL, di);
    fbase.im(di, "init", "@16@0:8", base.fn_addr(quasar_NSDateInterval_init));
    fbase.im(di, "initWithStartDate:duration:", "@32@0:8@16d24", base.fn_addr(quasar_NSDateInterval_initDuration));
    fbase.im(di, "initWithStartDate:endDate:", "@32@0:8@16@24", base.fn_addr(quasar_NSDateInterval_initEnd));
    fbase.im(di, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDateInterval_dealloc));
    fbase.im(di, "startDate", "@16@0:8", base.fn_addr(quasar_NSDateInterval_startDate));
    fbase.im(di, "endDate", "@16@0:8", base.fn_addr(quasar_NSDateInterval_endDate));
    fbase.im(di, "duration", "d16@0:8", base.fn_addr(quasar_NSDateInterval_duration));
    fbase.im(di, "compare:", "q24@0:8@16", base.fn_addr(quasar_NSDateInterval_compare));
    fbase.im(di, "isEqualToDateInterval:", "c24@0:8@16", base.fn_addr(quasar_NSDateInterval_isEqualToInterval));
    fbase.im(di, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSDateInterval_isEqualToInterval));
    fbase.im(di, "hash", "Q16@0:8", base.fn_addr(quasar_NSDateInterval_hash));
    fbase.im(di, "intersectsDateInterval:", "c24@0:8@16", base.fn_addr(quasar_NSDateInterval_intersects));
    fbase.im(di, "intersectionWithDateInterval:", "@24@0:8@16", base.fn_addr(quasar_NSDateInterval_intersection));
    fbase.im(di, "containsDate:", "c24@0:8@16", base.fn_addr(quasar_NSDateInterval_contains));
    fbase.im(di, "copy", "@16@0:8", base.fn_addr(quasar_NSDateInterval_copy));
    fbase.im(di, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSDateInterval_copyWithZone));
    fbase.im(di, "description", "@16@0:8", base.fn_addr(quasar_NSDateInterval_description));

    u64 nf = fbase.define("NSFormatter", root, 0, 8);
    fbase.set_cls(fbase.NSFORMATTER, nf);
    fbase.im(nf, "stringForObjectValue:", "@24@0:8@16", base.fn_addr(quasar_NSFormatter_stringForObjectValue));

    u64 isf = fbase.define("NSISO8601DateFormatter", nf, 0, IF_SIZE);
    fbase.set_cls(fbase.NSISO8601DATEFORMATTER, isf);
    fbase.im(isf, "init", "@16@0:8", base.fn_addr(quasar_NSISO8601DateFormatter_init));
    fbase.im(isf, "dealloc", "v16@0:8", base.fn_addr(quasar_NSISO8601DateFormatter_dealloc));
    fbase.im(isf, "formatOptions", "Q16@0:8", base.fn_addr(quasar_NSISO8601DateFormatter_formatOptions));
    fbase.im(isf, "setFormatOptions:", "v24@0:8Q16", base.fn_addr(quasar_NSISO8601DateFormatter_setFormatOptions));
    fbase.im(isf, "timeZone", "@16@0:8", base.fn_addr(quasar_NSISO8601DateFormatter_timeZone));
    fbase.im(isf, "setTimeZone:", "v24@0:8@16", base.fn_addr(quasar_NSISO8601DateFormatter_setTimeZone));
    fbase.im(isf, "stringFromDate:", "@24@0:8@16", base.fn_addr(quasar_NSISO8601DateFormatter_stringFromDate));
    fbase.im(isf, "stringForObjectValue:", "@24@0:8@16", base.fn_addr(quasar_NSISO8601DateFormatter_stringForObjectValue));
    fbase.im(isf, "dateFromString:", "@24@0:8@16", base.fn_addr(quasar_NSISO8601DateFormatter_dateFromString));
    fbase.cm(isf, "stringFromDate:timeZone:formatOptions:", "@40@0:8@16@24Q32", base.fn_addr(quasar_NSISO8601DateFormatter_classString));
}
