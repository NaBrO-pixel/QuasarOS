// emulator.objc.fscanner: NSScanner (docs/FOUNDATION.md F1d), after
// Apple's NSScanner documentation. The scan location counts UTF-16 units.
// Every scan first skips charactersToBeSkipped (by default white space and
// line terminators); when a scan fails, the location is left where it was
// before the skipping. Numbers are decimal (the locale is not used) with
// at least one digit:
// - scanInt:, scanInteger:, scanLongLong: take an optional sign; a value
//   out of range gives the type's maximum or minimum (all of its digits
//   are consumed).
// - scanUnsignedLongLong: takes no sign; out of range gives ULLONG_MAX.
// - scanHexInt:, scanHexLongLong: take an optional 0x or 0X; out of range
//   gives the type's maximum.
// - scanDouble:, scanFloat: take [sign] digits [. digits] [e|E [sign]
//   digits], at least one digit before or after the point.
// String scans honour caseSensitive (NO by default: simple case folding).
@mode(controlled) module emulator.objc.fscanner;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fstring;
import emulator.objc.nsobject;

extern "C" {
    f64 strtod(const u8* s, u64* end);
}

// An NSScanner: isa, +8 the string (a copy), +16 location, +24 the set to
// skip (retained, or 0), +32 case sensitive, +40 locale (retained, or 0).
constexpr u32 SIZE = 48;

u64 str_of(u64 o) { return classes.rd(o + 8); }
i64 loc_of(u64 o) { return base.int64(classes.rd(o + 16)); }
void set_loc(u64 o, i64 l) { classes.wr(o + 16, u64(l)); }
u64 skip_of(u64 o) { return classes.rd(o + 24); }
bool sensitive(u64 o) { return classes.rd(o + 32) != 0; }

u64 fill(u64 o, u64 s) {
    fstring.need_string(s, "-[NSScanner initWithString:]");
    classes.wr(o + 8, fstring.copy_of(s));
    classes.wr(o + 16, 0);
    u64 ws = charset.predefined(charset.WHITESPACE_AND_NEWLINE);
    base.retain(ws);
    classes.wr(o + 24, ws);
    classes.wr(o + 32, 0);
    classes.wr(o + 40, 0);
    return o;
}

extern "C" u64 quasar_NSScanner_scannerWithString(u64 c, u64 cmd, u64 s) { return fbase.ar(fill(nsobject.create(c, 0), s)); }
extern "C" u64 quasar_NSScanner_initWithString(u64 o, u64 cmd, u64 s) { return fill(o, s); }
extern "C" void quasar_NSScanner_dealloc(u64 o, u64 cmd) {
    if (str_of(o) != 0) object.release(str_of(o));
    if (skip_of(o) != 0) object.release(skip_of(o));
    if (classes.rd(o + 40) != 0) fbase.release(classes.rd(o + 40));
    nsobject.dispose(o);
}

extern "C" u64 quasar_NSScanner_string(u64 o, u64 cmd) { return str_of(o); }
extern "C" u64 quasar_NSScanner_scanLocation(u64 o, u64 cmd) { return u64(loc_of(o)); }
extern "C" void quasar_NSScanner_setScanLocation(u64 o, u64 cmd, u64 l) {
    if (base.int64(l) < 0 || base.int64(l) > string.length(str_of(o))) {
        fbase.raise(fbase.RANGE, "*** -[NSScanner setScanLocation:]: Index out of bounds");
    }
    set_loc(o, base.int64(l));
}
extern "C" u64 quasar_NSScanner_charactersToBeSkipped(u64 o, u64 cmd) { return skip_of(o); }
extern "C" void quasar_NSScanner_setCharactersToBeSkipped(u64 o, u64 cmd, u64 set) {
    if (set != 0 && base.type_of(set) != charset.TYPE) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSScanner setCharactersToBeSkipped:]: the argument is not a character set");
    u64 copy = set == 0 ? 0 : charset.copy(set, false);
    if (skip_of(o) != 0) object.release(skip_of(o));
    classes.wr(o + 24, copy);
}
extern "C" u8 quasar_NSScanner_caseSensitive(u64 o, u64 cmd) { return sensitive(o) ? 1 : 0; }
extern "C" void quasar_NSScanner_setCaseSensitive(u64 o, u64 cmd, u64 v) { classes.wr(o + 32, v & 0xff); }
extern "C" u64 quasar_NSScanner_locale(u64 o, u64 cmd) { return classes.rd(o + 40); }
extern "C" void quasar_NSScanner_setLocale(u64 o, u64 cmd, u64 l) {
    if (l != 0) fbase.retain(l);
    if (classes.rd(o + 40) != 0) fbase.release(classes.rd(o + 40));
    classes.wr(o + 40, l);
}

// The location after skipping from the current one.
i64 skipped(u64 o) {
    u64 s = str_of(o);
    i64 n = string.length(s);
    i64 i = loc_of(o);
    u64 set = skip_of(o);
    if (set == 0) return i;
    while (i < n) {
        string.Range r = charset.find_in(s, set, i, n - i, 8);
        if (r.loc < 0) break;
        i = r.loc + r.len;
    }
    return i;
}

extern "C" u8 quasar_NSScanner_isAtEnd(u64 o, u64 cmd) { return skipped(o) >= string.length(str_of(o)) ? 1 : 0; }

bool digit(u16 c) { return c >= u16('0') && c <= u16('9'); }
i64 hexval(u16 c) {
    if (c >= u16('0') && c <= u16('9')) return i64(c - u16('0'));
    if (c >= u16('a') && c <= u16('f')) return i64(c - u16('a')) + 10;
    if (c >= u16('A') && c <= u16('F')) return i64(c - u16('A')) + 10;
    return -1;
}

// A decimal integer from the skipped location: none when there is no
// digit. The value saturates at [min, max] (min = 0 when unsigned).
struct IntScan { bool okay; u64 mag; bool neg; bool over; i64 end; }

IntScan scan_decimal(u64 o, bool sign) {
    u64 s = str_of(o);
    i64 n = string.length(s);
    i64 i = skipped(o);
    IntScan r = IntScan{.okay = false, .mag = 0, .neg = false, .over = false, .end = i};
    if (sign && i < n && (string.at(s, i) == u16('-') || string.at(s, i) == u16('+'))) {
        r.neg = string.at(s, i) == u16('-');
        i++;
    }
    i64 start = i;
    while (i < n && digit(string.at(s, i))) {
        u64 d = u64(string.at(s, i) - u16('0'));
        if (r.mag > (0xffffffffffffffff - d) / 10) r.over = true; else r.mag = r.mag * 10 + d;
        i++;
    }
    if (i == start) return r;
    r.okay = true;
    r.end = i;
    return r;
}

// The scanned signed value clamped to [-(lim+1), lim].
i64 clamp_signed(IntScan r, u64 lim) {
    if (r.neg) {
        if (r.over || r.mag > lim + 1) return -bitcast::<i64>(lim) - 1;
        if (r.mag == lim + 1) return -bitcast::<i64>(lim) - 1;
        return -bitcast::<i64>(r.mag);
    }
    if (r.over || r.mag > lim) return bitcast::<i64>(lim);
    return bitcast::<i64>(r.mag);
}

extern "C" u8 quasar_NSScanner_scanInt(u64 o, u64 cmd, u64 out) {
    IntScan r = scan_decimal(o, true);
    if (!r.okay) return 0;
    if (out != 0) base.store32(out, u32(bitcast::<u64>(clamp_signed(r, 0x7fffffff)) & 0xffffffff));
    set_loc(o, r.end);
    return 1;
}
extern "C" u8 quasar_NSScanner_scanLongLong(u64 o, u64 cmd, u64 out) {
    IntScan r = scan_decimal(o, true);
    if (!r.okay) return 0;
    if (out != 0) base.store64(out, bitcast::<u64>(clamp_signed(r, 0x7fffffffffffffff)));
    set_loc(o, r.end);
    return 1;
}
extern "C" u8 quasar_NSScanner_scanUnsignedLongLong(u64 o, u64 cmd, u64 out) {
    IntScan r = scan_decimal(o, false);
    if (!r.okay) return 0;
    if (out != 0) base.store64(out, r.over ? 0xffffffffffffffff : r.mag);
    set_loc(o, r.end);
    return 1;
}

bool scan_hex(u64 o, u64 lim, u64 out, bool wide) {
    u64 s = str_of(o);
    i64 n = string.length(s);
    i64 i = skipped(o);
    if (i + 1 < n && string.at(s, i) == u16('0') && (string.at(s, i + 1) == u16('x') || string.at(s, i + 1) == u16('X'))) {
        if (i + 2 < n && hexval(string.at(s, i + 2)) >= 0) i = i + 2;
    }
    i64 start = i;
    u64 v = 0;
    bool over = false;
    while (i < n && hexval(string.at(s, i)) >= 0) {
        u64 d = u64(hexval(string.at(s, i)));
        if (v > (lim - d) / 16) over = true; else v = v * 16 + d;
        i++;
    }
    if (i == start) return false;
    if (over) v = lim;
    if (out != 0) {
        if (wide) base.store64(out, v); else base.store32(out, u32(v));
    }
    set_loc(o, i);
    return true;
}
extern "C" u8 quasar_NSScanner_scanHexInt(u64 o, u64 cmd, u64 out) { return scan_hex(o, 0xffffffff, out, false) ? 1 : 0; }
extern "C" u8 quasar_NSScanner_scanHexLongLong(u64 o, u64 cmd, u64 out) { return scan_hex(o, 0xffffffffffffffff, out, true) ? 1 : 0; }

// [sign] digits [. digits] [e|E [sign] digits]: the end, or -1.
i64 float_end(u64 s, i64 i) {
    i64 n = string.length(s);
    if (i < n && (string.at(s, i) == u16('-') || string.at(s, i) == u16('+'))) i++;
    i64 digits = 0;
    while (i < n && digit(string.at(s, i))) { i++; digits++; }
    if (i < n && string.at(s, i) == u16('.')) {
        i++;
        while (i < n && digit(string.at(s, i))) { i++; digits++; }
    }
    if (digits == 0) return -1;
    if (i < n && (string.at(s, i) == u16('e') || string.at(s, i) == u16('E'))) {
        i64 k = i + 1;
        if (k < n && (string.at(s, k) == u16('-') || string.at(s, k) == u16('+'))) k++;
        i64 ks = k;
        while (k < n && digit(string.at(s, k))) k++;
        if (k > ks) i = k;
    }
    return i;
}

bool scan_float(u64 o, u64 out, bool dbl) {
    u64 s = str_of(o);
    i64 start = skipped(o);
    i64 end = float_end(s, start);
    if (end < 0) return false;
    buf.Buf b = buf.make();
    for (i64 i = start; i < end; i++) buf.byte(&mut b, u8(string.at(s, i)));
    buf.byte(&mut b, 0);
    f64 v = 0.0;
    unsafe { v = strtod(ptr_from_addr::<u8>(usize(b.p)), null); }
    buf.release(&mut b);
    if (out != 0) {
        if (dbl) base.store64(out, bitcast::<u64>(v)); else base.store32(out, bitcast::<u32>(f32(v)));
    }
    set_loc(o, end);
    return true;
}
extern "C" u8 quasar_NSScanner_scanDouble(u64 o, u64 cmd, u64 out) { return scan_float(o, out, true) ? 1 : 0; }
extern "C" u8 quasar_NSScanner_scanFloat(u64 o, u64 cmd, u64 out) { return scan_float(o, out, false) ? 1 : 0; }

void give(u64 out, u64 s, i64 loc, i64 len) {
    if (out == 0) return;
    base.store64(out, fbase.ar(fstring.sub(s, loc, len)));
}

extern "C" u8 quasar_NSScanner_scanString(u64 o, u64 cmd, u64 t, u64 out) {
    fstring.need_string(t, "-[NSScanner scanString:intoString:]");
    u64 s = str_of(o);
    i64 i = skipped(o);
    i64 tl = string.length(t);
    if (tl == 0 || i + tl > string.length(s)) return 0;
    u64 opts = sensitive(o) ? 0 : string.COMPARE_CASE_INSENSITIVE;
    if (string.compare_range(s, i, tl, t, opts) != 0) return 0;
    give(out, s, i, tl);
    set_loc(o, i + tl);
    return 1;
}

extern "C" u8 quasar_NSScanner_scanUpToString(u64 o, u64 cmd, u64 t, u64 out) {
    fstring.need_string(t, "-[NSScanner scanUpToString:intoString:]");
    u64 s = str_of(o);
    i64 n = string.length(s);
    i64 i = skipped(o);
    if (i >= n) return 0;
    u64 opts = sensitive(o) ? 0 : string.COMPARE_CASE_INSENSITIVE;
    i64 end = n;
    if (string.length(t) > 0) {
        string.Range f = string.find(s, t, i, n - i, opts);
        if (f.loc >= 0) end = f.loc;
    }
    if (end == i) return 0;
    give(out, s, i, end - i);
    set_loc(o, end);
    return 1;
}

void need_set(u64 set, str what) {
    if (set == 0 || base.type_of(set) != charset.TYPE) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "*** -[NSScanner ");
        buf.text(&mut b, what);
        buf.text(&mut b, "]: nil or not a character set");
        fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
    }
}

extern "C" u8 quasar_NSScanner_scanCharacters(u64 o, u64 cmd, u64 set, u64 out) {
    need_set(set, "scanCharactersFromSet:intoString:");
    u64 s = str_of(o);
    i64 n = string.length(s);
    i64 start = skipped(o);
    i64 i = start;
    while (i < n) {
        string.Range r = charset.find_in(s, set, i, n - i, 8);
        if (r.loc < 0) break;
        i = r.loc + r.len;
    }
    if (i == start) return 0;
    give(out, s, start, i - start);
    set_loc(o, i);
    return 1;
}

extern "C" u8 quasar_NSScanner_scanUpToCharacters(u64 o, u64 cmd, u64 set, u64 out) {
    need_set(set, "scanUpToCharactersFromSet:intoString:");
    u64 s = str_of(o);
    i64 n = string.length(s);
    i64 start = skipped(o);
    if (start >= n) return 0;
    string.Range r = charset.find_in(s, set, start, n - start, 0);
    i64 end = r.loc < 0 ? n : r.loc;
    if (end == start) return 0;
    give(out, s, start, end - start);
    set_loc(o, end);
    return 1;
}

extern "C" u64 quasar_NSScanner_description(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "<NSScanner: 0x");
    buf.hex(&mut b, o);
    buf.text(&mut b, ">");
    u64 r = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return fbase.ar(r);
}

public void install() {
    u64 root = nsobject.class_object();
    u64 sc = fbase.define("NSScanner", root, 0, SIZE);
    fbase.set_cls(fbase.NSSCANNER, sc);
    fbase.cm(sc, "scannerWithString:", "@24@0:8@16", base.fn_addr(quasar_NSScanner_scannerWithString));
    fbase.im(sc, "initWithString:", "@24@0:8@16", base.fn_addr(quasar_NSScanner_initWithString));
    fbase.im(sc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSScanner_dealloc));
    fbase.im(sc, "string", "@16@0:8", base.fn_addr(quasar_NSScanner_string));
    fbase.im(sc, "scanLocation", "Q16@0:8", base.fn_addr(quasar_NSScanner_scanLocation));
    fbase.im(sc, "setScanLocation:", "v24@0:8Q16", base.fn_addr(quasar_NSScanner_setScanLocation));
    fbase.im(sc, "currentIndex", "Q16@0:8", base.fn_addr(quasar_NSScanner_scanLocation));
    fbase.im(sc, "setCurrentIndex:", "v24@0:8Q16", base.fn_addr(quasar_NSScanner_setScanLocation));
    fbase.im(sc, "charactersToBeSkipped", "@16@0:8", base.fn_addr(quasar_NSScanner_charactersToBeSkipped));
    fbase.im(sc, "setCharactersToBeSkipped:", "v24@0:8@16", base.fn_addr(quasar_NSScanner_setCharactersToBeSkipped));
    fbase.im(sc, "caseSensitive", "c16@0:8", base.fn_addr(quasar_NSScanner_caseSensitive));
    fbase.im(sc, "setCaseSensitive:", "v20@0:8c16", base.fn_addr(quasar_NSScanner_setCaseSensitive));
    fbase.im(sc, "locale", "@16@0:8", base.fn_addr(quasar_NSScanner_locale));
    fbase.im(sc, "setLocale:", "v24@0:8@16", base.fn_addr(quasar_NSScanner_setLocale));
    fbase.im(sc, "isAtEnd", "c16@0:8", base.fn_addr(quasar_NSScanner_isAtEnd));
    fbase.im(sc, "scanInt:", "c24@0:8^i16", base.fn_addr(quasar_NSScanner_scanInt));
    fbase.im(sc, "scanInteger:", "c24@0:8^q16", base.fn_addr(quasar_NSScanner_scanLongLong));
    fbase.im(sc, "scanLongLong:", "c24@0:8^q16", base.fn_addr(quasar_NSScanner_scanLongLong));
    fbase.im(sc, "scanUnsignedLongLong:", "c24@0:8^Q16", base.fn_addr(quasar_NSScanner_scanUnsignedLongLong));
    fbase.im(sc, "scanHexInt:", "c24@0:8^I16", base.fn_addr(quasar_NSScanner_scanHexInt));
    fbase.im(sc, "scanHexLongLong:", "c24@0:8^Q16", base.fn_addr(quasar_NSScanner_scanHexLongLong));
    fbase.im(sc, "scanDouble:", "c24@0:8^d16", base.fn_addr(quasar_NSScanner_scanDouble));
    fbase.im(sc, "scanFloat:", "c24@0:8^f16", base.fn_addr(quasar_NSScanner_scanFloat));
    fbase.im(sc, "scanString:intoString:", "c32@0:8@16^@24", base.fn_addr(quasar_NSScanner_scanString));
    fbase.im(sc, "scanUpToString:intoString:", "c32@0:8@16^@24", base.fn_addr(quasar_NSScanner_scanUpToString));
    fbase.im(sc, "scanCharactersFromSet:intoString:", "c32@0:8@16^@24", base.fn_addr(quasar_NSScanner_scanCharacters));
    fbase.im(sc, "scanUpToCharactersFromSet:intoString:", "c32@0:8@16^@24", base.fn_addr(quasar_NSScanner_scanUpToCharacters));
    fbase.im(sc, "description", "@16@0:8", base.fn_addr(quasar_NSScanner_description));
}
