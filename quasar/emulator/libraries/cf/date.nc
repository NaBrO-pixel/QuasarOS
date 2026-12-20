// emulator.libraries.cf.date: CFDate (docs/FOUNDATION.md F2), written
// from Apple's documentation of CFDate and CFTimeZone's absolute times.
//
// A date is one CFAbsoluteTime: seconds (an f64) since the reference date
// 2001-01-01 00:00:00 UTC. Dates are immutable; equal when their times are
// equal. The description is the time in UTC as "YYYY-MM-DD HH:MM:SS +0000",
// the form NSDate's -description has (OW-1: unconfirmed on macOS), in the
// Gregorian calendar with the Julian calendar before 1582-10-15, as
// NSCalendar's (civil.nc).
@mode(controlled) module emulator.libraries.cf.date;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.string;

public constexpr u64 TYPE = 27;
constexpr usize SIZE = 24;

// The constants of NSDate's +distantPast and +distantFuture: 0001-01-01 and
// 4001-01-01 00:00:00 UTC.
public constexpr f64 DISTANT_PAST = -63114076800.0;
public constexpr f64 DISTANT_FUTURE = 63113904000.0;

public bool is_date(u64 d) { return d != 0 && base.type_of(d) == TYPE; }
public f64 time(u64 d) { return bitcast::<f64>(base.load64(d + 16)); }

void check(u64 d, str what) {
    if (!is_date(d)) base.fatal_in(what, "the argument is not a CFDate");
}

// A new date (+1).
public u64 make(f64 at) {
    u64 d = base.create(TYPE, SIZE, 0);
    if (d == 0) base.fatal("CFDate: out of memory");
    base.store64(d + 16, bitcast::<u64>(at));
    return d;
}

// Two decimal digits (or more for years), zero-padded to width.
public void padded(buf.Buf& b, i64 v, u32 width) {
    i64 x = v;
    if (x < 0) {
        buf.byte(b, u8('-'));
        x = -x;
    }
    u8[24] digits = {};
    u32 n = 0;
    while (true) {
        digits[n] = u8('0') + u8(x % 10);
        n++;
        x = x / 10;
        if (x == 0) break;
    }
    while (n < width) {
        digits[n] = u8('0');
        n++;
    }
    while (n > 0) {
        n--;
        buf.byte(b, digits[n]);
    }
}

// "YYYY-MM-DD HH:MM:SS" of local seconds since 1970, then " " and the
// offset as +HHMM.
public void write_time(buf.Buf& b, i64 local, i64 offset) {
    i64 days = civil.floor_div(local, civil.DAY);
    i64 secs = local - days * civil.DAY;
    civil.Ymd c = civil.hybrid_from_days(days);
    padded(b, c.year, 4);
    buf.byte(b, u8('-'));
    padded(b, c.month, 2);
    buf.byte(b, u8('-'));
    padded(b, c.day, 2);
    buf.byte(b, u8(' '));
    padded(b, secs / 3600, 2);
    buf.byte(b, u8(':'));
    padded(b, (secs / 60) % 60, 2);
    buf.byte(b, u8(':'));
    padded(b, secs % 60, 2);
    buf.byte(b, u8(' '));
    i64 o = offset;
    buf.byte(b, o < 0 ? u8('-') : u8('+'));
    if (o < 0) o = -o;
    padded(b, o / 3600, 2);
    padded(b, (o / 60) % 60, 2);
}

// The description of absolute time at in UTC (+1 string).
public u64 describe_time(f64 at) {
    buf.Buf b = buf.make();
    write_time(&mut b, civil.unix_floor(at), 0);
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}

// ---- the C interface -----------------------------------------------------------------------

public extern "C" u64 quasar_CFDateGetTypeID() { return TYPE; }

public extern "C" u64 quasar_CFDateCreate(u64 alloc, f64 at) { return make(at); }

public extern "C" f64 quasar_CFDateGetAbsoluteTime(u64 d) {
    check(d, "CFDateGetAbsoluteTime");
    return time(d);
}

public extern "C" f64 quasar_CFDateGetTimeIntervalSinceDate(u64 d, u64 other) {
    check(d, "CFDateGetTimeIntervalSinceDate");
    check(other, "CFDateGetTimeIntervalSinceDate");
    return time(d) - time(other);
}

public i64 compare_times(f64 a, f64 b) {
    if (a < b) return -1;
    if (a > b) return 1;
    return 0;
}

public extern "C" i64 quasar_CFDateCompare(u64 a, u64 b, u64 context) {
    check(a, "CFDateCompare");
    check(b, "CFDateCompare");
    return compare_times(time(a), time(b));
}

public extern "C" bool quasar_cf_date_equal_op(u64 a, u64 b) { return time(a) == time(b); }
@overflow(wrap) public extern "C" u64 quasar_cf_date_hash_op(u64 d) {
    f64 t = time(d);
    i64 whole = i64(t);
    if (f64(whole) == t) return bitcast::<u64>(whole);
    return bitcast::<u64>(t) * 0x9e3779b97f4a7c15;
}
public extern "C" u64 quasar_cf_date_describe_op(u64 d) { return describe_time(time(d)); }

public void init() {
    base.register(TYPE, "CFDate", 0, base.fn_addr(quasar_cf_date_equal_op), base.fn_addr(quasar_cf_date_hash_op),
                  base.fn_addr(quasar_cf_date_describe_op));
}

// ---- exports ---------------------------------------------------------------------------------

public constexpr u32 COUNT = 5;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFDateGetTypeID";
        case 1: return "_CFDateCreate";
        case 2: return "_CFDateGetAbsoluteTime";
        case 3: return "_CFDateGetTimeIntervalSinceDate";
        case 4: return "_CFDateCompare";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFDateGetTypeID);
        case 1: return base.fn_addr(quasar_CFDateCreate);
        case 2: return base.fn_addr(quasar_CFDateGetAbsoluteTime);
        case 3: return base.fn_addr(quasar_CFDateGetTimeIntervalSinceDate);
        case 4: return base.fn_addr(quasar_CFDateCompare);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
