// emulator.objc.fdate: NSDate and NSTimeZone (docs/FOUNDATION.md F2),
// toll-free bridged with CFDate and CFTimeZone (libraries/cf/date.nc,
// timezone.nc): __NSDate and __NSTimeZone are the CF types' class slots,
// subclasses of NSDate and NSTimeZone. Both are immutable; -copy retains.
@mode(controlled) module emulator.objc.fdate;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.date;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.timezone;
import emulator.objc.fbase;
import emulator.objc.nsobject;

f64 now() { return object.quasar_CFAbsoluteTimeGetCurrent(); }

void need_date(u64 d, str what) {
    if (!date.is_date(d)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** ");
        buf.text(&mut b, what);
        buf.text(&mut b, d == 0 ? ": nil argument" : ": the argument is not a date");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

// ---- NSDate ------------------------------------------------------------------------------------

extern "C" u64 quasar_NSDate_date(u64 c, u64 cmd) { return fbase.ar(date.make(now())); }
extern "C" u64 quasar_NSDate_dateWithSinceNow(u64 c, u64 cmd, f64 t) { return fbase.ar(date.make(now() + t)); }
extern "C" u64 quasar_NSDate_dateWithSince1970(u64 c, u64 cmd, f64 t) { return fbase.ar(date.make(t - f64(civil.SINCE_1970))); }
extern "C" u64 quasar_NSDate_dateWithSinceReference(u64 c, u64 cmd, f64 t) { return fbase.ar(date.make(t)); }
extern "C" u64 quasar_NSDate_dateWithIntervalSinceDate(u64 c, u64 cmd, f64 t, u64 d) {
    need_date(d, "+[NSDate dateWithTimeInterval:sinceDate:]");
    return fbase.ar(date.make(date.time(d) + t));
}
extern "C" u64 quasar_NSDate_distantPast(u64 c, u64 cmd) { return fbase.ar(date.make(date.DISTANT_PAST)); }
extern "C" u64 quasar_NSDate_distantFuture(u64 c, u64 cmd) { return fbase.ar(date.make(date.DISTANT_FUTURE)); }
extern "C" f64 quasar_NSDate_classSinceReference(u64 c, u64 cmd) { return now(); }
extern "C" u64 quasar_NSDate_now(u64 c, u64 cmd) { return fbase.ar(date.make(now())); }

extern "C" u64 quasar_NSDate_init(u64 o, u64 cmd) {
    fbase.drop(o);
    return date.make(now());
}
extern "C" u64 quasar_NSDate_initSinceReference(u64 o, u64 cmd, f64 t) {
    fbase.drop(o);
    return date.make(t);
}
extern "C" u64 quasar_NSDate_initSince1970(u64 o, u64 cmd, f64 t) {
    fbase.drop(o);
    return date.make(t - f64(civil.SINCE_1970));
}
extern "C" u64 quasar_NSDate_initSinceNow(u64 o, u64 cmd, f64 t) {
    fbase.drop(o);
    return date.make(now() + t);
}
extern "C" u64 quasar_NSDate_initIntervalSinceDate(u64 o, u64 cmd, f64 t, u64 d) {
    fbase.drop(o);
    need_date(d, "-[NSDate initWithTimeInterval:sinceDate:]");
    return date.make(date.time(d) + t);
}

extern "C" f64 quasar_NSDate_sinceReference(u64 d, u64 cmd) { return date.time(d); }
extern "C" f64 quasar_NSDate_since1970(u64 d, u64 cmd) { return date.time(d) + f64(civil.SINCE_1970); }
extern "C" f64 quasar_NSDate_sinceNow(u64 d, u64 cmd) { return date.time(d) - now(); }
extern "C" f64 quasar_NSDate_sinceDate(u64 d, u64 cmd, u64 o) {
    need_date(o, "-[NSDate timeIntervalSinceDate:]");
    return date.time(d) - date.time(o);
}
extern "C" u64 quasar_NSDate_byAdding(u64 d, u64 cmd, f64 t) { return fbase.ar(date.make(date.time(d) + t)); }
extern "C" i64 quasar_NSDate_compare(u64 d, u64 cmd, u64 o) {
    need_date(o, "-[NSDate compare:]");
    return date.compare_times(date.time(d), date.time(o));
}
extern "C" u8 quasar_NSDate_isEqualToDate(u64 d, u64 cmd, u64 o) {
    return date.is_date(o) && date.time(o) == date.time(d) ? 1 : 0;
}
extern "C" u8 quasar_NSDate_isEqual(u64 d, u64 cmd, u64 o) { return quasar_NSDate_isEqualToDate(d, cmd, o); }
extern "C" u64 quasar_NSDate_hash(u64 d, u64 cmd) { return date.quasar_cf_date_hash_op(d); }
extern "C" u64 quasar_NSDate_earlierDate(u64 d, u64 cmd, u64 o) {
    need_date(o, "-[NSDate earlierDate:]");
    return date.time(o) < date.time(d) ? o : d;
}
extern "C" u64 quasar_NSDate_laterDate(u64 d, u64 cmd, u64 o) {
    need_date(o, "-[NSDate laterDate:]");
    return date.time(o) > date.time(d) ? o : d;
}
extern "C" u64 quasar_NSDate_description(u64 d, u64 cmd) { return fbase.ar(date.describe_time(date.time(d))); }
extern "C" u64 quasar_NSDate_descriptionWithLocale(u64 d, u64 cmd, u64 l) { return fbase.ar(date.describe_time(date.time(d))); }
extern "C" u64 quasar_NSDate_copy(u64 d, u64 cmd) { return fbase.retain(d); }
extern "C" u64 quasar_NSDate_copyWithZone(u64 d, u64 cmd, u64 z) { return fbase.retain(d); }

// ---- NSTimeZone ---------------------------------------------------------------------------------

void need_zone_name(u64 n, str what) {
    if (n == 0 || base.type_of(n) != base.TYPE_STRING) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** ");
        buf.text(&mut b, what);
        buf.text(&mut b, n == 0 ? ": nil argument" : ": the name is not a string");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

extern "C" u64 quasar_NSTimeZone_withName(u64 c, u64 cmd, u64 n) {
    need_zone_name(n, "+[NSTimeZone timeZoneWithName:]");
    u64 z = timezone.quasar_CFTimeZoneCreateWithName(0, n, true);
    return z == 0 ? 0 : fbase.ar(z);
}
extern "C" u64 quasar_NSTimeZone_withNameData(u64 c, u64 cmd, u64 n, u64 d) {
    need_zone_name(n, "+[NSTimeZone timeZoneWithName:data:]");
    if (d != 0 && base.type_of(d) != base.TYPE_DATA) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSTimeZone timeZoneWithName:data:]: the data is not NSData");
    u64 z = timezone.quasar_CFTimeZoneCreate(0, n, d);
    return z == 0 ? 0 : fbase.ar(z);
}
extern "C" u64 quasar_NSTimeZone_withAbbreviation(u64 c, u64 cmd, u64 a) {
    need_zone_name(a, "+[NSTimeZone timeZoneWithAbbreviation:]");
    u64 z = 0;
    u64 gmt = string.from_str("GMT");
    u64 utc = string.from_str("UTC");
    if (object.equal(a, gmt)) z = timezone.quasar_CFTimeZoneCreateWithName(0, gmt, false);
    if (object.equal(a, utc)) z = timezone.quasar_CFTimeZoneCreateWithName(0, utc, true);
    object.release(gmt);
    object.release(utc);
    return z == 0 ? 0 : fbase.ar(z);
}
extern "C" u64 quasar_NSTimeZone_forSeconds(u64 c, u64 cmd, i64 s) {
    u64 z = timezone.quasar_CFTimeZoneCreateWithTimeIntervalFromGMT(0, f64(s));
    return z == 0 ? 0 : fbase.ar(z);
}
extern "C" u64 quasar_NSTimeZone_system(u64 c, u64 cmd) { return fbase.ar(timezone.quasar_CFTimeZoneCopySystem()); }
extern "C" void quasar_NSTimeZone_resetSystem(u64 c, u64 cmd) { timezone.quasar_CFTimeZoneResetSystem(); }
extern "C" u64 quasar_NSTimeZone_default(u64 c, u64 cmd) { return fbase.ar(timezone.quasar_CFTimeZoneCopyDefault()); }
extern "C" void quasar_NSTimeZone_setDefault(u64 c, u64 cmd, u64 z) {
    if (!timezone.is_zone(z)) fbase.raise(fbase.INVALID_ARGUMENT, "*** +[NSTimeZone setDefaultTimeZone:]: the argument is not a time zone");
    timezone.quasar_CFTimeZoneSetDefault(z);
}
extern "C" u64 quasar_NSTimeZone_knownNames(u64 c, u64 cmd) { return fbase.ar(timezone.quasar_CFTimeZoneCopyKnownNames()); }

extern "C" u64 quasar_NSTimeZone_initWithName(u64 o, u64 cmd, u64 n) {
    fbase.drop(o);
    need_zone_name(n, "-[NSTimeZone initWithName:]");
    return timezone.quasar_CFTimeZoneCreateWithName(0, n, true);
}
extern "C" u64 quasar_NSTimeZone_initWithNameData(u64 o, u64 cmd, u64 n, u64 d) {
    fbase.drop(o);
    need_zone_name(n, "-[NSTimeZone initWithName:data:]");
    if (d != 0 && base.type_of(d) != base.TYPE_DATA) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSTimeZone initWithName:data:]: the data is not NSData");
    return timezone.quasar_CFTimeZoneCreate(0, n, d);
}

f64 at_of(u64 d, str what) {
    need_date(d, what);
    return date.time(d);
}

extern "C" u64 quasar_NSTimeZone_name(u64 z, u64 cmd) { return timezone.name_of(z); }
extern "C" u64 quasar_NSTimeZone_data(u64 z, u64 cmd) { return timezone.quasar_CFTimeZoneGetData(z); }
extern "C" i64 quasar_NSTimeZone_secondsFromGMT(u64 z, u64 cmd) { return timezone.offset_at(z, now()); }
extern "C" i64 quasar_NSTimeZone_secondsFromGMTForDate(u64 z, u64 cmd, u64 d) {
    return timezone.offset_at(z, at_of(d, "-[NSTimeZone secondsFromGMTForDate:]"));
}
extern "C" u64 quasar_NSTimeZone_abbreviation(u64 z, u64 cmd) { return fbase.ar(timezone.quasar_CFTimeZoneCopyAbbreviation(z, now())); }
extern "C" u64 quasar_NSTimeZone_abbreviationForDate(u64 z, u64 cmd, u64 d) {
    return fbase.ar(timezone.quasar_CFTimeZoneCopyAbbreviation(z, at_of(d, "-[NSTimeZone abbreviationForDate:]")));
}
extern "C" u8 quasar_NSTimeZone_isDST(u64 z, u64 cmd) { return timezone.quasar_CFTimeZoneIsDaylightSavingTime(z, now()) ? 1 : 0; }
extern "C" u8 quasar_NSTimeZone_isDSTForDate(u64 z, u64 cmd, u64 d) {
    return timezone.quasar_CFTimeZoneIsDaylightSavingTime(z, at_of(d, "-[NSTimeZone isDaylightSavingTimeForDate:]")) ? 1 : 0;
}
extern "C" f64 quasar_NSTimeZone_dstOffset(u64 z, u64 cmd) { return timezone.quasar_CFTimeZoneGetDaylightSavingTimeOffset(z, now()); }
extern "C" f64 quasar_NSTimeZone_dstOffsetForDate(u64 z, u64 cmd, u64 d) {
    return timezone.quasar_CFTimeZoneGetDaylightSavingTimeOffset(z, at_of(d, "-[NSTimeZone daylightSavingTimeOffsetForDate:]"));
}
u64 next_after(u64 z, f64 at) {
    f64 t = timezone.quasar_CFTimeZoneGetNextDaylightSavingTimeTransition(z, at);
    if (t == 0.0) return 0;
    return fbase.ar(date.make(t));
}
extern "C" u64 quasar_NSTimeZone_nextTransition(u64 z, u64 cmd) { return next_after(z, now()); }
extern "C" u64 quasar_NSTimeZone_nextTransitionAfter(u64 z, u64 cmd, u64 d) {
    return next_after(z, at_of(d, "-[NSTimeZone nextDaylightSavingTimeTransitionAfterDate:]"));
}
extern "C" u8 quasar_NSTimeZone_isEqualToTimeZone(u64 z, u64 cmd, u64 o) {
    return timezone.is_zone(o) && object.equal(z, o) ? 1 : 0;
}
extern "C" u64 quasar_NSTimeZone_hash(u64 z, u64 cmd) { return timezone.quasar_cf_timezone_hash_op(z); }
extern "C" u64 quasar_NSTimeZone_description(u64 z, u64 cmd) { return fbase.ar(timezone.describe(z, now())); }
extern "C" u64 quasar_NSTimeZone_copy(u64 z, u64 cmd) { return fbase.retain(z); }
extern "C" u64 quasar_NSTimeZone_copyWithZone(u64 z, u64 cmd, u64 zone) { return fbase.retain(z); }

public void install() {
    u64 root = nsobject.class_object();
    u64 nd = fbase.define("NSDate", root, 0, 8);
    u64 cd = fbase.define("__NSDate", nd, base.class_word(date.TYPE), 8);
    fbase.set_cls(fbase.NSDATE, nd);
    fbase.set_cls(fbase.NSCFDATE, cd);
    fbase.bridged(cd);
    fbase.cm(nd, "date", "@16@0:8", base.fn_addr(quasar_NSDate_date));
    fbase.cm(nd, "now", "@16@0:8", base.fn_addr(quasar_NSDate_now));
    fbase.cm(nd, "dateWithTimeIntervalSinceNow:", "@24@0:8d16", base.fn_addr(quasar_NSDate_dateWithSinceNow));
    fbase.cm(nd, "dateWithTimeIntervalSince1970:", "@24@0:8d16", base.fn_addr(quasar_NSDate_dateWithSince1970));
    fbase.cm(nd, "dateWithTimeIntervalSinceReferenceDate:", "@24@0:8d16", base.fn_addr(quasar_NSDate_dateWithSinceReference));
    fbase.cm(nd, "dateWithTimeInterval:sinceDate:", "@32@0:8d16@24", base.fn_addr(quasar_NSDate_dateWithIntervalSinceDate));
    fbase.cm(nd, "distantPast", "@16@0:8", base.fn_addr(quasar_NSDate_distantPast));
    fbase.cm(nd, "distantFuture", "@16@0:8", base.fn_addr(quasar_NSDate_distantFuture));
    fbase.cm(nd, "timeIntervalSinceReferenceDate", "d16@0:8", base.fn_addr(quasar_NSDate_classSinceReference));
    fbase.im(nd, "init", "@16@0:8", base.fn_addr(quasar_NSDate_init));
    fbase.im(nd, "initWithTimeIntervalSinceReferenceDate:", "@24@0:8d16", base.fn_addr(quasar_NSDate_initSinceReference));
    fbase.im(nd, "initWithTimeIntervalSince1970:", "@24@0:8d16", base.fn_addr(quasar_NSDate_initSince1970));
    fbase.im(nd, "initWithTimeIntervalSinceNow:", "@24@0:8d16", base.fn_addr(quasar_NSDate_initSinceNow));
    fbase.im(nd, "initWithTimeInterval:sinceDate:", "@32@0:8d16@24", base.fn_addr(quasar_NSDate_initIntervalSinceDate));
    fbase.im(nd, "timeIntervalSinceReferenceDate", "d16@0:8", base.fn_addr(quasar_NSDate_sinceReference));
    fbase.im(nd, "timeIntervalSince1970", "d16@0:8", base.fn_addr(quasar_NSDate_since1970));
    fbase.im(nd, "timeIntervalSinceNow", "d16@0:8", base.fn_addr(quasar_NSDate_sinceNow));
    fbase.im(nd, "timeIntervalSinceDate:", "d24@0:8@16", base.fn_addr(quasar_NSDate_sinceDate));
    fbase.im(nd, "dateByAddingTimeInterval:", "@24@0:8d16", base.fn_addr(quasar_NSDate_byAdding));
    fbase.im(nd, "compare:", "q24@0:8@16", base.fn_addr(quasar_NSDate_compare));
    fbase.im(nd, "isEqualToDate:", "c24@0:8@16", base.fn_addr(quasar_NSDate_isEqualToDate));
    fbase.im(cd, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSDate_isEqual));
    fbase.im(cd, "hash", "Q16@0:8", base.fn_addr(quasar_NSDate_hash));
    fbase.im(nd, "earlierDate:", "@24@0:8@16", base.fn_addr(quasar_NSDate_earlierDate));
    fbase.im(nd, "laterDate:", "@24@0:8@16", base.fn_addr(quasar_NSDate_laterDate));
    fbase.im(cd, "description", "@16@0:8", base.fn_addr(quasar_NSDate_description));
    fbase.im(nd, "descriptionWithLocale:", "@24@0:8@16", base.fn_addr(quasar_NSDate_descriptionWithLocale));
    fbase.im(nd, "copy", "@16@0:8", base.fn_addr(quasar_NSDate_copy));
    fbase.im(nd, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSDate_copyWithZone));

    u64 nz = fbase.define("NSTimeZone", root, 0, 8);
    u64 cz = fbase.define("__NSTimeZone", nz, base.class_word(timezone.TYPE), 8);
    fbase.set_cls(fbase.NSTIMEZONE, nz);
    fbase.set_cls(fbase.NSCFTIMEZONE, cz);
    fbase.bridged(cz);
    fbase.cm(nz, "timeZoneWithName:", "@24@0:8@16", base.fn_addr(quasar_NSTimeZone_withName));
    fbase.cm(nz, "timeZoneWithName:data:", "@32@0:8@16@24", base.fn_addr(quasar_NSTimeZone_withNameData));
    fbase.cm(nz, "timeZoneWithAbbreviation:", "@24@0:8@16", base.fn_addr(quasar_NSTimeZone_withAbbreviation));
    fbase.cm(nz, "timeZoneForSecondsFromGMT:", "@24@0:8q16", base.fn_addr(quasar_NSTimeZone_forSeconds));
    fbase.cm(nz, "systemTimeZone", "@16@0:8", base.fn_addr(quasar_NSTimeZone_system));
    fbase.cm(nz, "resetSystemTimeZone", "v16@0:8", base.fn_addr(quasar_NSTimeZone_resetSystem));
    fbase.cm(nz, "defaultTimeZone", "@16@0:8", base.fn_addr(quasar_NSTimeZone_default));
    fbase.cm(nz, "localTimeZone", "@16@0:8", base.fn_addr(quasar_NSTimeZone_default));
    fbase.cm(nz, "setDefaultTimeZone:", "v24@0:8@16", base.fn_addr(quasar_NSTimeZone_setDefault));
    fbase.cm(nz, "knownTimeZoneNames", "@16@0:8", base.fn_addr(quasar_NSTimeZone_knownNames));
    fbase.im(nz, "initWithName:", "@24@0:8@16", base.fn_addr(quasar_NSTimeZone_initWithName));
    fbase.im(nz, "initWithName:data:", "@32@0:8@16@24", base.fn_addr(quasar_NSTimeZone_initWithNameData));
    fbase.im(nz, "name", "@16@0:8", base.fn_addr(quasar_NSTimeZone_name));
    fbase.im(nz, "data", "@16@0:8", base.fn_addr(quasar_NSTimeZone_data));
    fbase.im(nz, "secondsFromGMT", "q16@0:8", base.fn_addr(quasar_NSTimeZone_secondsFromGMT));
    fbase.im(nz, "secondsFromGMTForDate:", "q24@0:8@16", base.fn_addr(quasar_NSTimeZone_secondsFromGMTForDate));
    fbase.im(nz, "abbreviation", "@16@0:8", base.fn_addr(quasar_NSTimeZone_abbreviation));
    fbase.im(nz, "abbreviationForDate:", "@24@0:8@16", base.fn_addr(quasar_NSTimeZone_abbreviationForDate));
    fbase.im(nz, "isDaylightSavingTime", "c16@0:8", base.fn_addr(quasar_NSTimeZone_isDST));
    fbase.im(nz, "isDaylightSavingTimeForDate:", "c24@0:8@16", base.fn_addr(quasar_NSTimeZone_isDSTForDate));
    fbase.im(nz, "daylightSavingTimeOffset", "d16@0:8", base.fn_addr(quasar_NSTimeZone_dstOffset));
    fbase.im(nz, "daylightSavingTimeOffsetForDate:", "d24@0:8@16", base.fn_addr(quasar_NSTimeZone_dstOffsetForDate));
    fbase.im(nz, "nextDaylightSavingTimeTransition", "@16@0:8", base.fn_addr(quasar_NSTimeZone_nextTransition));
    fbase.im(nz, "nextDaylightSavingTimeTransitionAfterDate:", "@24@0:8@16", base.fn_addr(quasar_NSTimeZone_nextTransitionAfter));
    fbase.im(nz, "isEqualToTimeZone:", "c24@0:8@16", base.fn_addr(quasar_NSTimeZone_isEqualToTimeZone));
    fbase.im(cz, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSTimeZone_isEqualToTimeZone));
    fbase.im(cz, "hash", "Q16@0:8", base.fn_addr(quasar_NSTimeZone_hash));
    fbase.im(cz, "description", "@16@0:8", base.fn_addr(quasar_NSTimeZone_description));
    fbase.im(nz, "copy", "@16@0:8", base.fn_addr(quasar_NSTimeZone_copy));
    fbase.im(nz, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSTimeZone_copyWithZone));
}
