// emulator.libraries.cf.civil: proleptic Gregorian calendar arithmetic on
// whole days and seconds (docs/FOUNDATION.md F2), for CFDate, CFTimeZone
// and CFCalendar. Days count from 1970-01-01; the conversions are Howard
// Hinnant's public-domain algorithms ("chrono-Compatible Low-Level Date
// Algorithms"), valid for every i64 day count that does not overflow.
@mode(controlled) module emulator.libraries.cf.civil;

// Seconds from 1970-01-01 to CF's reference date, 2001-01-01 00:00:00 UTC.
public constexpr i64 SINCE_1970 = 978307200;
public constexpr i64 DAY = 86400;

public struct Ymd {
    public i64 year;
    public i64 month;   // 1-12
    public i64 day;     // 1-31
}

// a / b rounded towards negative infinity (b > 0).
public i64 floor_div(i64 a, i64 b) {
    i64 q = a / b;
    if ((a % b) != 0 && (a < 0)) q = q - 1;
    return q;
}

// a mod b in [0, b) (b > 0).
public i64 floor_mod(i64 a, i64 b) { return a - floor_div(a, b) * b; }

public bool is_leap(i64 y) { return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0; }

public i64 days_in_month(i64 y, i64 m) {
    if (m == 2) return is_leap(y) ? 29 : 28;
    if (m == 4 || m == 6 || m == 9 || m == 11) return 30;
    return 31;
}

// The day number of y-m-d (1970-01-01 is 0).
public i64 days_from_civil(i64 y0, i64 m, i64 d) {
    i64 y = m <= 2 ? y0 - 1 : y0;
    i64 era = floor_div(y, 400);
    i64 yoe = y - era * 400;
    i64 mp = m > 2 ? m - 3 : m + 9;
    i64 doy = (153 * mp + 2) / 5 + d - 1;
    i64 doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}

public Ymd civil_from_days(i64 z0) {
    i64 z = z0 + 719468;
    i64 era = floor_div(z, 146097);
    i64 doe = z - era * 146097;
    i64 yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    i64 y = yoe + era * 400;
    i64 doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    i64 mp = (5 * doy + 2) / 153;
    i64 d = doy - (153 * mp + 2) / 5 + 1;
    i64 m = mp < 10 ? mp + 3 : mp - 9;
    return Ymd{.year = m <= 2 ? y + 1 : y, .month = m, .day = d};
}

// ---- the Gregorian calendar of macOS (ICU's GregorianCalendar) -----------------------------
//
// NSCalendar's Gregorian calendar, and NSDate's description, are a hybrid:
// the Julian calendar before 1582-10-15 (Gregorian), the Gregorian
// calendar from that day on (ICU's documented default cutover). Day
// numbers are continuous across it (1582-10-04 Julian is followed by
// 1582-10-15 Gregorian).

public constexpr i64 CUTOVER = -141427;   // 1582-10-15 Gregorian

// The day number of a Julian calendar date (Julian day number arithmetic).
public i64 days_from_julian(i64 y, i64 m, i64 d) {
    i64 a = (14 - m) / 12;
    i64 y2 = y + 4800 - a;
    i64 m2 = m + 12 * a - 3;
    i64 jdn = d + (153 * m2 + 2) / 5 + 365 * y2 + floor_div(y2, 4) - 32083;
    return jdn - 2440588;
}

public Ymd julian_from_days(i64 z) {
    i64 c = z + 2440588 + 32082;
    i64 d = floor_div(4 * c + 3, 1461);
    i64 e = c - floor_div(1461 * d, 4);
    i64 m = floor_div(5 * e + 2, 153);
    return Ymd{.year = d - 4800 + m / 10, .month = m + 3 - 12 * (m / 10), .day = e - (153 * m + 2) / 5 + 1};
}

public Ymd hybrid_from_days(i64 z) {
    if (z >= CUTOVER) return civil_from_days(z);
    return julian_from_days(z);
}

// Dates before 1582-10-15 are Julian (so 1582-10-05..14 name days after
// the cutover, as a lenient calendar does).
public i64 days_from_hybrid(i64 y, i64 m, i64 d) {
    if (y > 1582 || (y == 1582 && (m > 10 || (m == 10 && d >= 15)))) return days_from_civil(y, m, d);
    return days_from_julian(y, m, d);
}

public bool hybrid_leap(i64 y) {
    if (y > 1582) return is_leap(y);
    return floor_mod(y, 4) == 0;
}

public i64 hybrid_days_in_month(i64 y, i64 m) {
    if (m == 2) return hybrid_leap(y) ? 29 : 28;
    return days_in_month(y, m);
}

// 0 = Sunday ... 6 = Saturday.
public i64 weekday(i64 days) { return floor_mod(days + 4, 7); }

// The day of the year, 1-366.
public i64 day_of_year(i64 days) {
    Ymd c = civil_from_days(days);
    return days - days_from_civil(c.year, 1, 1) + 1;
}

// Unix seconds of an absolute time (seconds since 2001), rounded down.
public i64 unix_floor(f64 at) {
    f64 f = at + f64(SINCE_1970);
    i64 s = i64(f);
    if (f64(s) > f) s = s - 1;
    return s;
}
