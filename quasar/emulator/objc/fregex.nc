// emulator.objc.fregex: NSRegularExpression and NSTextCheckingResult
// (docs/FOUNDATION.md F7a), over the engine in libraries/cf/regex.nc,
// from Apple's NSRegularExpression and NSTextCheckingResult
// documentation.
//
// A pattern that does not compile gives nil and an NSError
// (NSCocoaErrorDomain 2048, NSInvalidValue the pattern). Matches are
// found left to right in the range; after an empty match the next search
// starts one character later. The matching options: NSMatchingAnchored
// (each match must start where the previous one ended, the first at the
// range's start), NSMatchingWithTransparentBounds (look-aheads and \b see
// past the range), NSMatchingWithoutAnchoringBounds (^ and $ match only at
// the string's ends), NSMatchingReportCompletion (a last call with
// NSMatchingCompleted). NSMatchingReportProgress calls are not made.
// When a search runs out of its step budget (engine comment) the
// enumeration stops; the block then sees NSMatchingInternalError (with
// NSMatchingCompleted if completion was asked for).
//
// Templates: $0..$n (as many digits as name a group), ${name}, \ quotes
// the next character; a $ followed by anything else is itself.
//
// NSString's rangeOfString:options:(range:),
// stringByReplacingOccurrencesOfString:withString:options:range: and
// NSMutableString's replaceOccurrencesOfString:withString:options:range:
// take NSRegularExpressionSearch (the replacement is then a template;
// NSCaseInsensitiveSearch and NSAnchoredSearch apply).
@mode(controlled) module emulator.objc.fregex;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.error;
import emulator.libraries.cf.object;
import emulator.libraries.cf.regex;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fstring;
import emulator.objc.nsobject;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
u64 sel(str s) { return fbase.sel(s); }

public constexpr u64 M_PROGRESS = 1;
public constexpr u64 M_COMPLETION = 2;
public constexpr u64 M_ANCHORED = 4;
public constexpr u64 M_TRANSPARENT = 8;
public constexpr u64 M_NO_ANCHORING = 16;
public constexpr u64 F_COMPLETED = 2;
public constexpr u64 F_INTERNAL_ERROR = 16;
public constexpr u64 TYPE_REGULAR_EXPRESSION = 1024;
public constexpr u64 NS_REGEX_SEARCH = 1024;
constexpr i64 NOT_FOUND = 0x7fffffffffffffff;

static u64 C_REGEX = 0;
static u64 C_RESULT = 0;
u64 c_regex() { unsafe { return C_REGEX; } }
u64 c_result() { unsafe { return C_RESULT; } }

bool is_string(u64 o) { return o != 0 && fbase.kind_of(o, fbase.cls(fbase.NSSTRING)); }

// ---- NSRegularExpression --------------------------------------------------------------------
//
// 40 bytes: +8 the pattern (a copy), +16 options, +24 the compiled engine
// expression, +32 the number of groups.

// A +1 NSError for a pattern that does not compile.
u64 pattern_error(u64 pattern) {
    u64 info = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    u64 k = string.from_str("NSInvalidValue");
    dictionary.add(info, k, pattern);
    object.release(k);
    u64 e = error.make(error.constant(error.DOMAIN_COCOA), 2048, info);
    object.release(info);
    return e;
}
// Initializes o (an allocated NSRegularExpression): o, or 0 (o freed)
// with *err set.
u64 init_regex(u64 o, u64 pattern, u64 options, u64 err) {
    if (!is_string(pattern)) {
        fbase.drop(o);
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSRegularExpression initWithPattern:options:error:]: the pattern is not a string");
    }
    str<'static> why = "";
    u64 re = regex.compile(pattern, options, &mut why);
    if (re == 0) {
        fbase.drop(o);
        if (err != 0) base.store64(err, fbase.ar(pattern_error(pattern)));
        return 0;
    }
    wr(o, 8, string.quasar_CFStringCreateCopy(0, pattern));
    wr(o, 16, options);
    wr(o, 24, re);
    wr(o, 32, regex.groups(re));
    return o;
}
extern "C" u64 quasar_NSRegularExpression_initWithPattern(u64 o, u64 cmd, u64 pattern, u64 options, u64 err) { return init_regex(o, pattern, options, err); }
extern "C" u64 quasar_NSRegularExpression_regularExpressionWithPattern(u64 c, u64 cmd, u64 pattern, u64 options, u64 err) {
    u64 o = init_regex(nsobject.create(c, 0), pattern, options, err);
    return o == 0 ? 0 : fbase.ar(o);
}
extern "C" void quasar_NSRegularExpression_dealloc(u64 o, u64 cmd) {
    if (rd(o, 8) != 0) object.release(rd(o, 8));
    regex.release(rd(o, 24));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSRegularExpression_pattern(u64 o, u64 cmd) { return rd(o, 8); }
extern "C" u64 quasar_NSRegularExpression_options(u64 o, u64 cmd) { return rd(o, 16); }
extern "C" u64 quasar_NSRegularExpression_numberOfCaptureGroups(u64 o, u64 cmd) { return rd(o, 32); }
extern "C" u64 quasar_NSRegularExpression_copyWithZone(u64 o, u64 cmd, u64 z) { return arc.quasar_objc_retain(o); }
extern "C" u8 quasar_NSRegularExpression_isEqual(u64 o, u64 cmd, u64 x) {
    if (x == o) return 1;
    if (x == 0 || !fbase.kind_of(x, c_regex())) return 0;
    return string.equal(rd(o, 8), rd(x, 8)) && rd(o, 16) == rd(x, 16) ? 1 : 0;
}
extern "C" u64 quasar_NSRegularExpression_hash(u64 o, u64 cmd) { return object.hash(rd(o, 8)) ^ rd(o, 16); }

// ---- NSTextCheckingResult -------------------------------------------------------------------
//
// 40 bytes: +8 resultType, +16 the number of ranges, +24 the ranges (a
// malloc'd {location, length} array), +32 the regular expression
// (retained).

u64 new_result(u64 rx, u64 n, u64 ranges) {
    u64 r = nsobject.create(c_result(), 0);
    wr(r, 8, TYPE_REGULAR_EXPRESSION);
    wr(r, 16, n);
    u64 p = base.mem_alloc(usize(n * 16 + 16));
    base.copy(p, ranges, usize(n * 16));
    wr(r, 24, p);
    wr(r, 32, rx == 0 ? 0 : arc.quasar_objc_retain(rx));
    return fbase.ar(r);
}
extern "C" void quasar_NSTextCheckingResult_dealloc(u64 r, u64 cmd) {
    base.mem_free(rd(r, 24));
    if (rd(r, 32) != 0) arc.quasar_objc_release(rd(r, 32));
    nsobject.dispose(r);
}
string.Range range_at(u64 r, u64 i) {
    u64 p = rd(r, 24) + i * 16;
    return string.Range{.loc = bitcast::<i64>(base.load64(p)), .len = bitcast::<i64>(base.load64(p + 8))};
}
extern "C" string.Range quasar_NSTextCheckingResult_range(u64 r, u64 cmd) {
    if (rd(r, 16) == 0) return string.Range{.loc = NOT_FOUND, .len = 0};
    return range_at(r, 0);
}
extern "C" string.Range quasar_NSTextCheckingResult_rangeAtIndex(u64 r, u64 cmd, u64 i) {
    if (i >= rd(r, 16)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, "-[NSTextCheckingResult rangeAtIndex:]: index ");
        buf.unsigned(&mut b, i);
        buf.text(&mut b, " beyond bounds [0 .. ");
        buf.unsigned(&mut b, rd(r, 16) - 1);
        buf.text(&mut b, "]");
        u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        fbase.raise_cf(fbase.RANGE, s);
    }
    return range_at(r, i);
}
extern "C" string.Range quasar_NSTextCheckingResult_rangeWithName(u64 r, u64 cmd, u64 name) {
    u64 rx = rd(r, 32);
    u64 g = rx == 0 ? 0 : regex.group_named(rd(rx, 24), name);
    if (g == 0 || g >= rd(r, 16)) return string.Range{.loc = NOT_FOUND, .len = 0};
    return range_at(r, g);
}
extern "C" u64 quasar_NSTextCheckingResult_numberOfRanges(u64 r, u64 cmd) { return rd(r, 16); }
extern "C" u64 quasar_NSTextCheckingResult_resultType(u64 r, u64 cmd) { return rd(r, 8); }
extern "C" u64 quasar_NSTextCheckingResult_regularExpression(u64 r, u64 cmd) { return rd(r, 32); }
extern "C" u64 quasar_NSTextCheckingResult_adjust(u64 r, u64 cmd, i64 offset) {
    u64 n = rd(r, 16);
    u64 p = base.mem_alloc(usize(n * 16 + 16));
    for (u64 i = 0; i < n; i++) {
        string.Range g = range_at(r, i);
        i64 loc = g.loc == NOT_FOUND ? NOT_FOUND : g.loc + offset;
        base.store64(p + i * 16, bitcast::<u64>(loc));
        base.store64(p + i * 16 + 8, bitcast::<u64>(g.len));
    }
    u64 res = new_result(rd(r, 32), n, p);
    base.mem_free(p);
    return res;
}
extern "C" u64 quasar_NSTextCheckingResult_withRanges(u64 c, u64 cmd, u64 ranges, u64 n, u64 rx) {
    if (ranges == 0 && n != 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSTextCheckingResult regularExpressionCheckingResultWithRanges:count:regularExpression:]: NULL ranges");
    return new_result(rx, n, ranges);
}

// ---- matching -------------------------------------------------------------------------------

void need_range(u64 s, string.Range r, str what) {
    if (!is_string(s)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, what);
        buf.text(&mut b, ": nil string argument");
        u64 t = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, t);
    }
    i64 n = string.length(s);
    if (r.loc < 0 || r.len < 0 || r.loc > n || r.len > n - r.loc) {
        buf.Buf b = buf.make();
        buf.text(&mut b, what);
        buf.text(&mut b, ": Range {");
        buf.signed(&mut b, r.loc);
        buf.text(&mut b, ", ");
        buf.signed(&mut b, r.len);
        buf.text(&mut b, "} out of bounds; string length ");
        buf.signed(&mut b, n);
        u64 t = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        fbase.raise_cf(fbase.RANGE, t);
    }
}

// A search over s: its units and matcher.
public struct Scan {
    public u64 units;
    public regex.M m;
    public i64 pos;
    public bool anchored;
    public bool done;
    public bool error;
}
public Scan scan(u64 re, u64 s, u64 opts, string.Range r) {
    i64 n = string.length(s);
    u64 u = regex.units_of(s);
    regex.M m = regex.matcher(re, u, n);
    m.rs = r.loc;
    m.re_end = r.loc + r.len;
    m.as_ = (opts & M_NO_ANCHORING) != 0 ? 0 : m.rs;
    m.ae = (opts & M_NO_ANCHORING) != 0 ? n : m.re_end;
    m.ls = (opts & M_TRANSPARENT) != 0 ? 0 : m.rs;
    m.le = (opts & M_TRANSPARENT) != 0 ? n : m.re_end;
    return Scan{.units = u, .m = m, .pos = r.loc, .anchored = (opts & M_ANCHORED) != 0, .done = false, .error = false};
}
public void end_scan(Scan& sc) {
    regex.done(&mut sc->m);
    base.mem_free(sc->units);
}
// The next match: true with sc->m's registers set.
public bool next(Scan& sc) {
    if (sc->done || sc->pos > sc->m.re_end) return false;
    bool ok = regex.find(&mut sc->m, sc->pos, sc->anchored);
    if (sc->m.status != regex.ST_OK) {
        sc->error = true;
        sc->done = true;
        return false;
    }
    if (!ok) {
        sc->done = true;
        return false;
    }
    i64 s0 = regex.reg(&mut sc->m, 0);
    i64 e0 = regex.reg(&mut sc->m, 1);
    if (e0 > s0) {
        sc->pos = e0;
    } else if (e0 >= sc->m.re_end) {
        sc->done = true;
    } else {
        u32 c = u32(base.load16(sc->units + u64(e0) * 2));
        bool pair = c >= 0xd800 && c < 0xdc00 && e0 + 1 < sc->m.re_end;
        sc->pos = e0 + (pair ? 2 : 1);
        // An anchored scan cannot step past an empty match.
        if (sc->anchored) sc->done = true;
    }
    return true;
}
// The ranges of the current match (malloc'd, n entries).
u64 ranges_of(Scan& sc, u64 n) {
    u64 p = base.mem_alloc(usize(n * 16 + 16));
    for (u64 i = 0; i < n; i++) {
        i64 s0 = regex.reg(&mut sc->m, i * 2);
        i64 e0 = regex.reg(&mut sc->m, i * 2 + 1);
        if (s0 < 0 || e0 < 0) {
            base.store64(p + i * 16, bitcast::<u64>(NOT_FOUND));
            base.store64(p + i * 16 + 8, 0);
        } else {
            base.store64(p + i * 16, bitcast::<u64>(s0));
            base.store64(p + i * 16 + 8, bitcast::<u64>(e0 - s0));
        }
    }
    return p;
}
u64 result_of(u64 rx, Scan& sc) {
    u64 n = rd(rx, 32) + 1;
    u64 p = ranges_of(sc, n);
    u64 r = new_result(rx, n, p);
    base.mem_free(p);
    return r;
}

// Every match: mode 0 an array of results, 1 the count, 2 the first
// result (or nil), 3 the block, 4 the first range.
constexpr u64 MODE_ARRAY = 0;
constexpr u64 MODE_COUNT = 1;
constexpr u64 MODE_FIRST = 2;
constexpr u64 MODE_BLOCK = 3;
u64 each(u64 rx, u64 s, u64 opts, string.Range r, u64 mode, u64 blk, str what) {
    need_range(s, r, what);
    Scan sc = scan(rd(rx, 24), s, opts, r);
    u64 out = mode == MODE_ARRAY ? dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array")) : 0;
    u64 count = 0;
    u64 stop = base.mem_zalloc(8);
    while (next(&mut sc)) {
        count++;
        if (mode == MODE_COUNT) continue;
        if (mode == MODE_FIRST) {
            out = result_of(rx, &mut sc);
            break;
        }
        if (mode == MODE_ARRAY) {
            u64 x = dispatch.send1(out, sel("addObject:"), result_of(rx, &mut sc));
            continue;
        }
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 res = result_of(rx, &mut sc);
        u64 y = dispatch.call4(base.load64(blk + 16), blk, res, 0, stop);
        arc.quasar_objc_autoreleasePoolPop(pool);
        if (base.load8(stop) != 0) break;
    }
    if (mode == MODE_BLOCK && base.load8(stop) == 0 && ((opts & M_COMPLETION) != 0 || sc.error)) {
        u64 flags = sc.error ? F_INTERNAL_ERROR : 0;
        if ((opts & M_COMPLETION) != 0) flags = flags | F_COMPLETED;
        u64 z = dispatch.call4(base.load64(blk + 16), blk, 0, flags, stop);
    }
    base.mem_free(stop);
    end_scan(&mut sc);
    if (mode == MODE_COUNT) return count;
    return out;
}
extern "C" void quasar_NSRegularExpression_enumerate(u64 rx, u64 cmd, u64 s, u64 opts, string.Range r, u64 blk) {
    if (blk == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSRegularExpression enumerateMatchesInString:options:range:usingBlock:]: nil block");
    u64 x = each(rx, s, opts, r, MODE_BLOCK, blk, "-[NSRegularExpression enumerateMatchesInString:options:range:usingBlock:]");
}
extern "C" u64 quasar_NSRegularExpression_matches(u64 rx, u64 cmd, u64 s, u64 opts, string.Range r) {
    return each(rx, s, opts, r, MODE_ARRAY, 0, "-[NSRegularExpression matchesInString:options:range:]");
}
extern "C" u64 quasar_NSRegularExpression_numberOfMatches(u64 rx, u64 cmd, u64 s, u64 opts, string.Range r) {
    return each(rx, s, opts, r, MODE_COUNT, 0, "-[NSRegularExpression numberOfMatchesInString:options:range:]");
}
extern "C" u64 quasar_NSRegularExpression_firstMatch(u64 rx, u64 cmd, u64 s, u64 opts, string.Range r) {
    return each(rx, s, opts, r, MODE_FIRST, 0, "-[NSRegularExpression firstMatchInString:options:range:]");
}
extern "C" string.Range quasar_NSRegularExpression_rangeOfFirstMatch(u64 rx, u64 cmd, u64 s, u64 opts, string.Range r) {
    u64 res = each(rx, s, opts, r, MODE_FIRST, 0, "-[NSRegularExpression rangeOfFirstMatchInString:options:range:]");
    if (res == 0) return string.Range{.loc = NOT_FOUND, .len = 0};
    return range_at(res, 0);
}

// ---- templates ------------------------------------------------------------------------------

// Appends UTF-16 unit u to b.
void unit(buf.Buf& b, u32 u) {
    buf.byte(b, u8(u & 0xff));
    buf.byte(b, u8(u >> 8));
}
void units(buf.Buf& b, u64 src, i64 loc, i64 len) {
    for (i64 i = loc; i < loc + len; i++) unit(b, u32(base.load16(src + u64(i) * 2)));
}
// Appends template t expanded for the match with ranges (n entries, each
// moved by offset) of text (units).
void expand(buf.Buf& b, u64 t, u64 rx, u64 ranges, u64 n, u64 text, i64 offset) {
    i64 tl = string.length(t);
    i64 i = 0;
    while (i < tl) {
        u32 c = u32(string.at(t, i));
        if (c == 0x5c && i + 1 < tl) {
            unit(b, u32(string.at(t, i + 1)));
            i = i + 2;
            continue;
        }
        if (c == 0x24 && i + 1 < tl) {
            u32 d = u32(string.at(t, i + 1));
            i64 g = -1;
            i64 j = i + 1;
            if (d >= 0x30 && d <= 0x39) {
                g = i64(d - 0x30);
                j = i + 2;
                while (j < tl) {
                    u32 e = u32(string.at(t, j));
                    if (e < 0x30 || e > 0x39) break;
                    i64 g2 = g * 10 + i64(e - 0x30);
                    if (u64(g2) >= n) break;
                    g = g2;
                    j++;
                }
            } else if (d == 0x7b) {
                i64 k = i + 2;
                while (k < tl && string.at(t, k) != 0x7d) k++;
                if (k < tl && rx != 0) {
                    u64 name = string.quasar_CFStringCreateWithSubstring(0, t, string.Range{.loc = i + 2, .len = k - i - 2});
                    g = i64(regex.group_named(rd(rx, 24), name));
                    object.release(name);
                    if (g == 0) g = -2;
                    j = k + 1;
                }
            }
            if (g >= 0 && u64(g) < n) {
                i64 loc = bitcast::<i64>(base.load64(ranges + u64(g) * 16));
                i64 len = bitcast::<i64>(base.load64(ranges + u64(g) * 16 + 8));
                if (loc != NOT_FOUND) units(b, text, loc + offset, len);
                i = j;
                continue;
            }
            if (g == -2 || g >= 0) {
                // An unknown name or a group beyond the expression's.
                i = j;
                continue;
            }
        }
        unit(b, c);
        i++;
    }
}
u64 string_of(buf.Buf& b) {
    u64 s = string.from_units(b->p, i64(b->len / 2));
    buf.release(b);
    return s;
}
// s with the matches in r replaced by template t (+1), and the count.
u64 replaced(u64 rx, u64 s, u64 opts, string.Range r, u64 t, u64& count) {
    Scan sc = scan(rd(rx, 24), s, opts, r);
    u64 n = rd(rx, 32) + 1;
    buf.Buf b = buf.make();
    i64 last = 0;
    *count = 0;
    while (next(&mut sc)) {
        u64 p = ranges_of(&mut sc, n);
        i64 s0 = regex.reg(&mut sc.m, 0);
        i64 e0 = regex.reg(&mut sc.m, 1);
        units(&mut b, sc.units, last, s0 - last);
        expand(&mut b, t, rx, p, n, sc.units, 0);
        base.mem_free(p);
        last = e0;
        *count = *count + 1;
    }
    units(&mut b, sc.units, last, string.length(s) - last);
    end_scan(&mut sc);
    return string_of(&mut b);
}
void need_template(u64 t, str what) {
    if (!is_string(t)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, what);
        buf.text(&mut b, ": nil template");
        u64 x = string.from_bytes(b.p, b.len, string.ENC_UTF8);
        buf.release(&mut b);
        fbase.raise_cf(fbase.INVALID_ARGUMENT, x);
    }
}
extern "C" u64 quasar_NSRegularExpression_stringByReplacing(u64 rx, u64 cmd, u64 s, u64 opts, string.Range r, u64 t) {
    str what = "-[NSRegularExpression stringByReplacingMatchesInString:options:range:withTemplate:]";
    need_range(s, r, what);
    need_template(t, what);
    u64 count = 0;
    return fbase.ar(replaced(rx, s, opts, r, t, &mut count));
}
extern "C" u64 quasar_NSRegularExpression_replaceMatches(u64 rx, u64 cmd, u64 s, u64 opts, string.Range r, u64 t) {
    str what = "-[NSRegularExpression replaceMatchesInString:options:range:withTemplate:]";
    need_range(s, r, what);
    need_template(t, what);
    u64 count = 0;
    u64 res = replaced(rx, s, opts, r, t, &mut count);
    if (count != 0) {
        u64 x = dispatch.send1(s, sel("setString:"), res);
    }
    object.release(res);
    return count;
}
extern "C" u64 quasar_NSRegularExpression_replacementString(u64 rx, u64 cmd, u64 result, u64 s, i64 offset, u64 t) {
    need_template(t, "-[NSRegularExpression replacementStringForResult:inString:offset:template:]");
    if (result == 0 || !is_string(s)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSRegularExpression replacementStringForResult:inString:offset:template:]: nil argument");
    u64 u = regex.units_of(s);
    buf.Buf b = buf.make();
    expand(&mut b, t, rx, rd(result, 24), rd(result, 16), u, offset);
    base.mem_free(u);
    return fbase.ar(string_of(&mut b));
}
u64 escaped(u64 s, str specials) {
    if (!is_string(s)) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSRegularExpression escapedPatternForString:]: nil string");
    buf.Buf b = buf.make();
    i64 n = string.length(s);
    for (i64 i = 0; i < n; i++) {
        u32 c = u32(string.at(s, i));
        for (usize k = 0; k < specials.len; k++) {
            if (u32(specials[k]) == c) {
                unit(&mut b, 0x5c);
                break;
            }
        }
        unit(&mut b, c);
    }
    return fbase.ar(string_of(&mut b));
}
extern "C" u64 quasar_NSRegularExpression_escapedPattern(u64 c, u64 cmd, u64 s) { return escaped(s, "\\*?+[](){}^$|./-"); }
extern "C" u64 quasar_NSRegularExpression_escapedTemplate(u64 c, u64 cmd, u64 s) { return escaped(s, "\\$"); }

// ---- NSString with NSRegularExpressionSearch ------------------------------------------------

static u64 ORIG_RANGE_OPTIONS = 0;
static u64 ORIG_RANGE_OPTIONS_RANGE = 0;
static u64 ORIG_REPLACING = 0;
static u64 ORIG_REPLACE_MUTABLE = 0;

// A temporary expression for search string f with string options opts
// (+1 object), raising for a bad pattern.
u64 temp_regex(u64 f, u64 opts) {
    u64 o = nsobject.create(c_regex(), 0);
    u64 ro = (opts & 1) != 0 ? regex.CASE_INSENSITIVE : 0;
    o = init_regex(o, f, ro, 0);
    if (o == 0) fbase.raise(fbase.INVALID_ARGUMENT, "NSRegularExpressionSearch: the search string is not a valid regular expression");
    return o;
}
u64 match_opts(u64 opts) { return (opts & 8) != 0 ? M_ANCHORED : 0; }
string.Range regex_range(u64 s, u64 f, u64 opts, string.Range r) {
    u64 rx = temp_regex(f, opts);
    u64 res = each(rx, s, match_opts(opts), r, MODE_FIRST, 0, "-[NSString rangeOfString:options:range:]");
    arc.quasar_objc_release(rx);
    if (res == 0) return string.Range{.loc = NOT_FOUND, .len = 0};
    return range_at(res, 0);
}
extern "C" string.Range quasar_regex_rangeOfStringOptions(u64 s, u64 cmd, u64 f, u64 opts) {
    if ((opts & NS_REGEX_SEARCH) != 0 && is_string(f)) return regex_range(s, f, opts, string.Range{.loc = 0, .len = string.length(s)});
    @callconv(c) string.Range fn(u64, u64, u64, u64) p = quasar_regex_rangeOfStringOptions;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = ORIG_RANGE_OPTIONS;
        return p(s, cmd, f, opts);
    }
}
extern "C" string.Range quasar_regex_rangeOfStringOptionsRange(u64 s, u64 cmd, u64 f, u64 opts, string.Range r) {
    if ((opts & NS_REGEX_SEARCH) != 0 && is_string(f)) return regex_range(s, f, opts, r);
    @callconv(c) string.Range fn(u64, u64, u64, u64, string.Range) p = quasar_regex_rangeOfStringOptionsRange;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = ORIG_RANGE_OPTIONS_RANGE;
        return p(s, cmd, f, opts, r);
    }
}
extern "C" u64 quasar_regex_replacing(u64 s, u64 cmd, u64 t, u64 rep, u64 opts, string.Range r) {
    if ((opts & NS_REGEX_SEARCH) != 0 && is_string(t) && is_string(rep)) {
        need_range(s, r, "-[NSString stringByReplacingOccurrencesOfString:withString:options:range:]");
        u64 rx = temp_regex(t, opts);
        u64 count = 0;
        u64 res = replaced(rx, s, match_opts(opts), r, rep, &mut count);
        arc.quasar_objc_release(rx);
        return fbase.ar(res);
    }
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, string.Range) p = quasar_regex_replacing;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = ORIG_REPLACING;
        return p(s, cmd, t, rep, opts, r);
    }
}
extern "C" u64 quasar_regex_replaceOccurrences(u64 s, u64 cmd, u64 t, u64 rep, u64 opts, string.Range r) {
    if ((opts & NS_REGEX_SEARCH) != 0 && is_string(t) && is_string(rep)) {
        fstring.need_mutable(s, "replaceOccurrencesOfString:withString:options:range:");
        need_range(s, r, "-[NSMutableString replaceOccurrencesOfString:withString:options:range:]");
        u64 rx = temp_regex(t, opts);
        u64 count = 0;
        u64 res = replaced(rx, s, match_opts(opts), r, rep, &mut count);
        arc.quasar_objc_release(rx);
        if (count != 0) {
            u64 x = dispatch.send1(s, sel("setString:"), res);
        }
        object.release(res);
        return count;
    }
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, string.Range) p = quasar_regex_replaceOccurrences;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut p)) = ORIG_REPLACE_MUTABLE;
        return p(s, cmd, t, rep, opts, r);
    }
}

// The implementation of sel in class c (install runs with classes.LOCK
// held).
u64 own_imp(u64 c, str s) {
    u64 m = classes.own_method(c, classes.sel_intern_str(s));
    return m == 0 ? 0 : base.load64(m + 16);
}

public void install() {
    u64 root = nsobject.class_object();
    u64 rx = fbase.define("NSRegularExpression", root, 0, 40);
    u64 tr = fbase.define("NSTextCheckingResult", root, 0, 40);
    unsafe {
        C_REGEX = rx;
        C_RESULT = tr;
    }
    fbase.set_cls(fbase.NSREGULAREXPRESSION, rx);
    fbase.set_cls(fbase.NSTEXTCHECKINGRESULT, tr);
    fbase.cm(rx, "regularExpressionWithPattern:options:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSRegularExpression_regularExpressionWithPattern));
    fbase.im(rx, "initWithPattern:options:error:", "@40@0:8@16Q24^@32", base.fn_addr(quasar_NSRegularExpression_initWithPattern));
    fbase.im(rx, "dealloc", "v16@0:8", base.fn_addr(quasar_NSRegularExpression_dealloc));
    fbase.im(rx, "pattern", "@16@0:8", base.fn_addr(quasar_NSRegularExpression_pattern));
    fbase.im(rx, "options", "Q16@0:8", base.fn_addr(quasar_NSRegularExpression_options));
    fbase.im(rx, "numberOfCaptureGroups", "Q16@0:8", base.fn_addr(quasar_NSRegularExpression_numberOfCaptureGroups));
    fbase.im(rx, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSRegularExpression_copyWithZone));
    fbase.im(rx, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSRegularExpression_isEqual));
    fbase.im(rx, "hash", "Q16@0:8", base.fn_addr(quasar_NSRegularExpression_hash));
    fbase.im(rx, "enumerateMatchesInString:options:range:usingBlock:", "v48@0:8@16Q24{_NSRange=QQ}32@?48", base.fn_addr(quasar_NSRegularExpression_enumerate));
    fbase.im(rx, "matchesInString:options:range:", "@48@0:8@16Q24{_NSRange=QQ}32", base.fn_addr(quasar_NSRegularExpression_matches));
    fbase.im(rx, "numberOfMatchesInString:options:range:", "Q48@0:8@16Q24{_NSRange=QQ}32", base.fn_addr(quasar_NSRegularExpression_numberOfMatches));
    fbase.im(rx, "firstMatchInString:options:range:", "@48@0:8@16Q24{_NSRange=QQ}32", base.fn_addr(quasar_NSRegularExpression_firstMatch));
    fbase.im(rx, "rangeOfFirstMatchInString:options:range:", "{_NSRange=QQ}48@0:8@16Q24{_NSRange=QQ}32", base.fn_addr(quasar_NSRegularExpression_rangeOfFirstMatch));
    fbase.im(rx, "stringByReplacingMatchesInString:options:range:withTemplate:", "@56@0:8@16Q24{_NSRange=QQ}32@48", base.fn_addr(quasar_NSRegularExpression_stringByReplacing));
    fbase.im(rx, "replaceMatchesInString:options:range:withTemplate:", "Q56@0:8@16Q24{_NSRange=QQ}32@48", base.fn_addr(quasar_NSRegularExpression_replaceMatches));
    fbase.im(rx, "replacementStringForResult:inString:offset:template:", "@48@0:8@16@24q32@40", base.fn_addr(quasar_NSRegularExpression_replacementString));
    fbase.cm(rx, "escapedPatternForString:", "@24@0:8@16", base.fn_addr(quasar_NSRegularExpression_escapedPattern));
    fbase.cm(rx, "escapedTemplateForString:", "@24@0:8@16", base.fn_addr(quasar_NSRegularExpression_escapedTemplate));

    fbase.cm(tr, "regularExpressionCheckingResultWithRanges:count:regularExpression:", "@40@0:8^{_NSRange=QQ}16Q24@32", base.fn_addr(quasar_NSTextCheckingResult_withRanges));
    fbase.im(tr, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTextCheckingResult_dealloc));
    fbase.im(tr, "range", "{_NSRange=QQ}16@0:8", base.fn_addr(quasar_NSTextCheckingResult_range));
    fbase.im(tr, "rangeAtIndex:", "{_NSRange=QQ}24@0:8Q16", base.fn_addr(quasar_NSTextCheckingResult_rangeAtIndex));
    fbase.im(tr, "rangeWithName:", "{_NSRange=QQ}24@0:8@16", base.fn_addr(quasar_NSTextCheckingResult_rangeWithName));
    fbase.im(tr, "numberOfRanges", "Q16@0:8", base.fn_addr(quasar_NSTextCheckingResult_numberOfRanges));
    fbase.im(tr, "resultType", "Q16@0:8", base.fn_addr(quasar_NSTextCheckingResult_resultType));
    fbase.im(tr, "regularExpression", "@16@0:8", base.fn_addr(quasar_NSTextCheckingResult_regularExpression));
    fbase.im(tr, "resultByAdjustingRangesWithOffset:", "@24@0:8q16", base.fn_addr(quasar_NSTextCheckingResult_adjust));

    u64 ns = fbase.cls(fbase.NSSTRING);
    u64 ms = fbase.cls(fbase.NSMUTABLESTRING);
    unsafe {
        ORIG_RANGE_OPTIONS = own_imp(ns, "rangeOfString:options:");
        ORIG_RANGE_OPTIONS_RANGE = own_imp(ns, "rangeOfString:options:range:");
        ORIG_REPLACING = own_imp(ns, "stringByReplacingOccurrencesOfString:withString:options:range:");
        ORIG_REPLACE_MUTABLE = own_imp(ms, "replaceOccurrencesOfString:withString:options:range:");
    }
    fbase.im(ns, "rangeOfString:options:", "{_NSRange=QQ}32@0:8@16Q24", base.fn_addr(quasar_regex_rangeOfStringOptions));
    fbase.im(ns, "rangeOfString:options:range:", "{_NSRange=QQ}48@0:8@16Q24{_NSRange=QQ}32", base.fn_addr(quasar_regex_rangeOfStringOptionsRange));
    fbase.im(ns, "stringByReplacingOccurrencesOfString:withString:options:range:", "@56@0:8@16@24Q32{_NSRange=QQ}40", base.fn_addr(quasar_regex_replacing));
    fbase.im(ms, "replaceOccurrencesOfString:withString:options:range:", "Q56@0:8@16@24Q32{_NSRange=QQ}40", base.fn_addr(quasar_regex_replaceOccurrences));
}
