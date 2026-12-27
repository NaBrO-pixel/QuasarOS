// emulator.objc.fattr: NSAttributedString and NSMutableAttributedString
// (docs/FOUNDATION.md F7c), from Apple's documentation of both classes.
//
// An attributed string keeps its characters (an NSString; an
// NSMutableString in the mutable class) and a list of runs: a length and
// an attribute dictionary (an immutable copy). Runs never have length
// zero, and neighbouring runs never have equal dictionaries, so the
// range attributesAtIndex:effectiveRange: reports is always the longest
// one (which Apple allows but does not promise).
//
// Mutation follows Apple's documented rules: replaced characters take the
// attributes of the first character replaced, or, when the range is
// empty, of the character before it (the one after it at the start);
// setAttributes: replaces, addAttribute(s): merges into, and
// removeAttribute: removes from every run in the range. Ranges outside
// the string raise NSRangeException; a nil string, attribute name or
// value raises NSInvalidArgumentException.
//
// Enumeration (enumerateAttributesInRange:options:usingBlock: and
// enumerateAttribute:inRange:options:usingBlock:) passes each run (or,
// for one attribute, each longest stretch with an equal value) clipped to
// the range, forwards or with NSAttributedStringEnumerationReverse
// backwards, and stops when the block sets *stop. The string may not be
// changed during enumeration (as Apple documents) except through the
// ranges already passed; Quasar enumerates a snapshot of the runs.
//
// description writes each run's characters followed by its dictionary's
// description, as Apple's does.
//
// Planned: mutableString (a live proxy), NSCoding, CFAttributedString,
// the AppKit/UIKit attribute keys and HTML/RTF reading.
@mode(controlled) module emulator.objc.fattr;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fcollect;
import emulator.objc.nsobject;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
i64 rdi(u64 o, u64 off) { return bitcast::<i64>(base.load64(o + off)); }
void wri(u64 o, u64 off, i64 v) { base.store64(o + off, bitcast::<u64>(v)); }
u64 sel(str s) { return fbase.sel(s); }

// isa, +8 the string, +16 runs (16 bytes each: length, dictionary), +24
// their count, +32 the space for them.
public constexpr u64 SIZE = 40;
constexpr u64 STR = 8;
constexpr u64 RUNS = 16;
constexpr u64 NRUNS = 24;
constexpr u64 CAP = 32;

constexpr u64 ENUM_REVERSE = 2;

i64 length(u64 o) { return string.length(rd(o, STR)); }
i64 nruns(u64 o) { return rdi(o, NRUNS); }
i64 run_len(u64 o, i64 i) { return bitcast::<i64>(base.load64(rd(o, RUNS) + u64(i) * 16)); }
u64 run_attrs(u64 o, i64 i) { return base.load64(rd(o, RUNS) + u64(i) * 16 + 8); }
void set_run(u64 o, i64 i, i64 len, u64 attrs) {
    base.store64(rd(o, RUNS) + u64(i) * 16, bitcast::<u64>(len));
    base.store64(rd(o, RUNS) + u64(i) * 16 + 8, attrs);
}
void reserve(u64 o, i64 n) {
    if (n <= rdi(o, CAP)) return;
    i64 cap = rdi(o, CAP) * 2;
    if (cap < n) cap = n;
    if (cap < 4) cap = 4;
    u64 p = rd(o, RUNS) == 0 ? base.mem_alloc(usize(cap) * 16) : base.mem_grow(rd(o, RUNS), usize(cap) * 16);
    wr(o, RUNS, p);
    wri(o, CAP, cap);
}
// Inserts a run (taking the reference to attrs) at index i.
void insert_run(u64 o, i64 i, i64 len, u64 attrs) {
    reserve(o, nruns(o) + 1);
    u64 p = rd(o, RUNS);
    i64 n = nruns(o);
    for (i64 k = n; k > i; k--) {
        base.store64(p + u64(k) * 16, base.load64(p + u64(k - 1) * 16));
        base.store64(p + u64(k) * 16 + 8, base.load64(p + u64(k - 1) * 16 + 8));
    }
    wri(o, NRUNS, n + 1);
    set_run(o, i, len, attrs);
}
// Removes run i, releasing its dictionary.
void remove_run(u64 o, i64 i) {
    u64 p = rd(o, RUNS);
    i64 n = nruns(o);
    arc.quasar_objc_release(run_attrs(o, i));
    for (i64 k = i; k + 1 < n; k++) {
        base.store64(p + u64(k) * 16, base.load64(p + u64(k + 1) * 16));
        base.store64(p + u64(k) * 16 + 8, base.load64(p + u64(k + 1) * 16 + 8));
    }
    wri(o, NRUNS, n - 1);
}
void clear_runs(u64 o) {
    while (nruns(o) > 0) remove_run(o, nruns(o) - 1);
}
bool same_attrs(u64 a, u64 b) {
    if (a == b) return true;
    return (dispatch.send1(a, sel("isEqualToDictionary:"), b) & 0xff) != 0;
}
// Joins equal neighbours. (No operation makes an empty run: split_at
// splits only inside a run, and inserted runs are never empty.)
void normalize(u64 o) {
    i64 i = 0;
    while (i < nruns(o)) {
        if (i > 0 && same_attrs(run_attrs(o, i - 1), run_attrs(o, i))) {
            i64 merged = run_len(o, i - 1) + run_len(o, i);
            u64 keep = run_attrs(o, i - 1);
            set_run(o, i - 1, merged, keep);
            remove_run(o, i);
            continue;
        }
        i++;
    }
}
// Makes a run start at index at (0 <= at <= length); the run's index.
i64 split_at(u64 o, i64 at) {
    i64 start = 0;
    for (i64 i = 0; i < nruns(o); i++) {
        if (start == at) return i;
        i64 len = run_len(o, i);
        if (at < start + len) {
            u64 a = run_attrs(o, i);
            set_run(o, i, at - start, a);
            insert_run(o, i + 1, start + len - at, arc.quasar_objc_retain(a));
            return i + 1;
        }
        start = start + len;
    }
    return nruns(o);
}
// The run holding index at (< length) and where it starts.
struct Found {
    i64 run;
    i64 start;
}
Found find(u64 o, i64 at) {
    i64 start = 0;
    for (i64 i = 0; i < nruns(o); i++) {
        i64 len = run_len(o, i);
        if (at < start + len) return Found{.run = i, .start = start};
        start = start + len;
    }
    return Found{.run = nruns(o), .start = start};
}

u64 empty_dict() { return dispatch.send0(dispatch.send0(fbase.cls(fbase.NSDICTIONARY), sel("alloc")), sel("init")); }
// An immutable copy (+1) of d, or an empty dictionary for nil.
u64 dict_copy(u64 d) {
    if (d == 0) return empty_dict();
    return dispatch.send0(d, sel("copy"));
}

// ---- checks ---------------------------------------------------------------------------------

void need_range(u64 o, string.Range r, str what) {
    i64 n = length(o);
    if (r.loc < 0 || r.len < 0 || r.loc > n || r.len > n - r.loc) {
        buf.Buf b = buf.make();
        buf.text(&mut b, what);
        buf.text(&mut b, ": Out of bounds");
        fbase.raise(fbase.RANGE, buf.view(&b));
    }
}
void need_index(u64 o, i64 i, str what) {
    if (i < 0 || i >= length(o)) {
        buf.Buf b = buf.make();
        buf.text(&mut b, what);
        buf.text(&mut b, ": Out of bounds");
        fbase.raise(fbase.RANGE, buf.view(&b));
    }
}
void need(bool ok, str what) {
    if (!ok) fbase.raise(fbase.INVALID_ARGUMENT, what);
}
bool is_attributed(u64 x) { return x != 0 && fbase.kind_of(x, fbase.cls(fbase.NSATTRIBUTEDSTRING)); }
bool is_mutable(u64 o) { return fbase.kind_of(o, fbase.cls(fbase.NSMUTABLEATTRIBUTEDSTRING)); }

// ---- set-up ---------------------------------------------------------------------------------

// Sets o's characters to a copy of s with one run of attrs.
void setup(u64 o, u64 s, u64 attrs) {
    u64 cp = is_mutable(o) ? dispatch.send0(s, sel("mutableCopy")) : dispatch.send0(s, sel("copy"));
    wr(o, STR, cp);
    i64 n = string.length(cp);
    if (n > 0) insert_run(o, 0, n, dict_copy(attrs));
}
// Copies the runs of src's range r into o (which has none), after its
// characters are set.
void copy_runs(u64 o, u64 src, string.Range r) {
    i64 start = 0;
    i64 end = r.loc + r.len;
    for (i64 i = 0; i < nruns(src); i++) {
        i64 len = run_len(src, i);
        i64 a = start < r.loc ? r.loc : start;
        i64 b = start + len > end ? end : start + len;
        if (b > a) insert_run(o, nruns(o), b - a, arc.quasar_objc_retain(run_attrs(src, i)));
        start = start + len;
    }
    normalize(o);
}

extern "C" u64 quasar_NSAttributedString_init(u64 o, u64 cmd) {
    u64 e = string.from_str("");
    setup(o, e, 0);
    object.release(e);
    return o;
}
extern "C" u64 quasar_NSAttributedString_initWithString(u64 o, u64 cmd, u64 s) {
    if (s == 0 || !string.is_string(s)) {
        arc.quasar_objc_release(o);
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSAttributedString initWithString:]: nil value");
    }
    setup(o, s, 0);
    return o;
}
extern "C" u64 quasar_NSAttributedString_initWithStringAttributes(u64 o, u64 cmd, u64 s, u64 attrs) {
    if (s == 0 || !string.is_string(s)) {
        arc.quasar_objc_release(o);
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSAttributedString initWithString:attributes:]: nil value");
    }
    setup(o, s, attrs);
    return o;
}
extern "C" u64 quasar_NSAttributedString_initWithAttributedString(u64 o, u64 cmd, u64 src) {
    if (!is_attributed(src)) {
        arc.quasar_objc_release(o);
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSAttributedString initWithAttributedString:]: nil value");
    }
    u64 s = rd(src, STR);
    u64 cp = is_mutable(o) ? dispatch.send0(s, sel("mutableCopy")) : dispatch.send0(s, sel("copy"));
    wr(o, STR, cp);
    copy_runs(o, src, string.Range{.loc = 0, .len = length(src)});
    return o;
}
public extern "C" void quasar_NSAttributedString_dealloc(u64 o, u64 cmd) {
    clear_runs(o);
    if (rd(o, RUNS) != 0) base.mem_free(rd(o, RUNS));
    if (rd(o, STR) != 0) arc.quasar_objc_release(rd(o, STR));
    nsobject.dispose(o);
}

// A new attributed string (+1) of class c with o's range r.
u64 sub(u64 c, u64 o, string.Range r) {
    u64 n = nsobject.create(c, 0);
    u64 s = string.quasar_CFStringCreateWithSubstring(0, rd(o, STR), r);
    u64 cp = is_mutable(n) ? dispatch.send0(s, sel("mutableCopy")) : arc.quasar_objc_retain(s);
    object.release(s);
    wr(n, STR, cp);
    copy_runs(n, o, r);
    return n;
}

// ---- reading --------------------------------------------------------------------------------

extern "C" u64 quasar_NSAttributedString_string(u64 o, u64 cmd) { return rd(o, STR); }
extern "C" u64 quasar_NSAttributedString_length(u64 o, u64 cmd) { return bitcast::<u64>(length(o)); }

void put_range(u64 out, i64 loc, i64 len) {
    if (out == 0) return;
    base.store64(out, bitcast::<u64>(loc));
    base.store64(out + 8, bitcast::<u64>(len));
}
extern "C" u64 quasar_NSAttributedString_attributesAtIndex(u64 o, u64 cmd, u64 i, u64 out) {
    i64 at = bitcast::<i64>(i);
    need_index(o, at, "-[NSAttributedString attributesAtIndex:effectiveRange:]");
    Found f = find(o, at);
    put_range(out, f.start, run_len(o, f.run));
    return run_attrs(o, f.run);
}
extern "C" u64 quasar_NSAttributedString_attributesAtIndexLongest(u64 o, u64 cmd, u64 i, u64 out, string.Range lim) {
    i64 at = bitcast::<i64>(i);
    need_index(o, at, "-[NSAttributedString attributesAtIndex:longestEffectiveRange:inRange:]");
    need_range(o, lim, "-[NSAttributedString attributesAtIndex:longestEffectiveRange:inRange:]");
    Found f = find(o, at);
    i64 a = f.start;
    i64 b = f.start + run_len(o, f.run);
    if (a < lim.loc) a = lim.loc;
    if (b > lim.loc + lim.len) b = lim.loc + lim.len;
    if (at < lim.loc || at >= lim.loc + lim.len) {
        a = at;
        b = at + 1;
    }
    put_range(out, a, b - a);
    return run_attrs(o, f.run);
}
u64 value_in(u64 attrs, u64 key) { return dispatch.send1(attrs, sel("objectForKey:"), key); }
bool same_value(u64 a, u64 b) {
    if (a == b) return true;
    if (a == 0 || b == 0) return false;
    return (dispatch.send1(a, sel("isEqual:"), b) & 0xff) != 0;
}
// The stretch around index at where key's value equals the one at at.
struct Span {
    i64 loc;
    i64 end;
    u64 value;
}
Span value_span(u64 o, u64 key, i64 at) {
    Found f = find(o, at);
    u64 v = value_in(run_attrs(o, f.run), key);
    i64 a = f.start;
    i64 b = f.start + run_len(o, f.run);
    i64 i = f.run - 1;
    while (i >= 0 && same_value(value_in(run_attrs(o, i), key), v)) {
        a = a - run_len(o, i);
        i--;
    }
    i = f.run + 1;
    while (i < nruns(o) && same_value(value_in(run_attrs(o, i), key), v)) {
        b = b + run_len(o, i);
        i++;
    }
    return Span{.loc = a, .end = b, .value = v};
}
extern "C" u64 quasar_NSAttributedString_attributeAtIndex(u64 o, u64 cmd, u64 key, u64 i, u64 out) {
    need(key != 0, "-[NSAttributedString attribute:atIndex:effectiveRange:]: nil attribute name");
    i64 at = bitcast::<i64>(i);
    need_index(o, at, "-[NSAttributedString attribute:atIndex:effectiveRange:]");
    Span s = value_span(o, key, at);
    put_range(out, s.loc, s.end - s.loc);
    return s.value;
}
extern "C" u64 quasar_NSAttributedString_attributeAtIndexLongest(u64 o, u64 cmd, u64 key, u64 i, u64 out, string.Range lim) {
    need(key != 0, "-[NSAttributedString attribute:atIndex:longestEffectiveRange:inRange:]: nil attribute name");
    i64 at = bitcast::<i64>(i);
    need_index(o, at, "-[NSAttributedString attribute:atIndex:longestEffectiveRange:inRange:]");
    need_range(o, lim, "-[NSAttributedString attribute:atIndex:longestEffectiveRange:inRange:]");
    Span s = value_span(o, key, at);
    i64 a = s.loc < lim.loc ? lim.loc : s.loc;
    i64 b = s.end > lim.loc + lim.len ? lim.loc + lim.len : s.end;
    if (at < lim.loc || at >= lim.loc + lim.len) {
        a = at;
        b = at + 1;
    }
    put_range(out, a, b - a);
    return s.value;
}
extern "C" u64 quasar_NSAttributedString_attributedSubstring(u64 o, u64 cmd, string.Range r) {
    need_range(o, r, "-[NSAttributedString attributedSubstringFromRange:]");
    return fbase.ar(sub(fbase.cls(fbase.NSATTRIBUTEDSTRING), o, r));
}
bool equal_to(u64 o, u64 x) {
    if (o == x) return true;
    if (!is_attributed(x)) return false;
    if (!string.equal(rd(o, STR), rd(x, STR))) return false;
    if (nruns(o) != nruns(x)) return false;
    for (i64 i = 0; i < nruns(o); i++) {
        if (run_len(o, i) != run_len(x, i)) return false;
        if (!same_attrs(run_attrs(o, i), run_attrs(x, i))) return false;
    }
    return true;
}
extern "C" u8 quasar_NSAttributedString_isEqualToAttributedString(u64 o, u64 cmd, u64 x) { return equal_to(o, x) ? 1 : 0; }
extern "C" u8 quasar_NSAttributedString_isEqual(u64 o, u64 cmd, u64 x) { return equal_to(o, x) ? 1 : 0; }
extern "C" u64 quasar_NSAttributedString_hash(u64 o, u64 cmd) { return string.hash(rd(o, STR)); }
extern "C" u64 quasar_NSAttributedString_copy(u64 o, u64 cmd) {
    if (!is_mutable(o)) return arc.quasar_objc_retain(o);
    return sub(fbase.cls(fbase.NSATTRIBUTEDSTRING), o, string.Range{.loc = 0, .len = length(o)});
}
extern "C" u64 quasar_NSAttributedString_copyWithZone(u64 o, u64 cmd, u64 z) { return quasar_NSAttributedString_copy(o, cmd); }
extern "C" u64 quasar_NSAttributedString_mutableCopy(u64 o, u64 cmd) {
    return sub(fbase.cls(fbase.NSMUTABLEATTRIBUTEDSTRING), o, string.Range{.loc = 0, .len = length(o)});
}
extern "C" u64 quasar_NSAttributedString_mutableCopyWithZone(u64 o, u64 cmd, u64 z) { return quasar_NSAttributedString_mutableCopy(o, cmd); }
extern "C" u64 quasar_NSAttributedString_description(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    i64 start = 0;
    for (i64 i = 0; i < nruns(o); i++) {
        i64 len = run_len(o, i);
        u64 s = string.quasar_CFStringCreateWithSubstring(0, rd(o, STR), string.Range{.loc = start, .len = len});
        string.utf8(s, &mut b);
        object.release(s);
        u64 d = dispatch.send0(run_attrs(o, i), sel("description"));
        string.utf8(d, &mut b);
        start = start + len;
    }
    u64 r = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return fbase.ar(r);
}

// ---- enumeration ----------------------------------------------------------------------------

// Calls block(a, loc, len, stop).
u64 call5(u64 f, u64 a, u64 b, u64 c, u64 d, u64 e) {
    @callconv(c) u64 fn(u64, u64, u64, u64, u64) p = quasar_attr_pick5;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a, b, c, d, e); }
}
extern "C" u64 quasar_attr_pick5(u64 a, u64 b, u64 c, u64 d, u64 e) { return a; }

// The pieces to pass: (start, length, value) triples, for whole runs
// (key 0) or stretches of key's value, clipped to r.
struct Pieces {
    u64 p;
    i64 n;
}
Pieces pieces(u64 o, u64 key, string.Range r) {
    Pieces ps = Pieces{.p = base.mem_alloc(usize(nruns(o) + 1) * 24), .n = 0};
    i64 start = 0;
    i64 end = r.loc + r.len;
    for (i64 i = 0; i < nruns(o); i++) {
        i64 len = run_len(o, i);
        i64 a = start < r.loc ? r.loc : start;
        i64 b = start + len > end ? end : start + len;
        if (b > a) {
            u64 v = key == 0 ? run_attrs(o, i) : value_in(run_attrs(o, i), key);
            bool join = false;
            if (key != 0 && ps.n > 0) {
                u64 last = ps.p + u64(ps.n - 1) * 24;
                join = same_value(base.load64(last + 16), v);
            }
            if (join) {
                u64 last = ps.p + u64(ps.n - 1) * 24;
                base.store64(last + 8, base.load64(last + 8) + u64(b - a));
            } else {
                u64 at = ps.p + u64(ps.n) * 24;
                base.store64(at, bitcast::<u64>(a));
                base.store64(at + 8, bitcast::<u64>(b - a));
                base.store64(at + 16, v == 0 ? 0 : arc.quasar_objc_retain(v));
                ps.n++;
            }
        }
        start = start + len;
    }
    return ps;
}
void run_pieces(Pieces& ps, u64 opts, u64 block) {
    u8 stop = 0;
    for (i64 k = 0; k < ps->n; k++) {
        i64 j = (opts & ENUM_REVERSE) != 0 ? ps->n - 1 - k : k;
        u64 at = ps->p + u64(j) * 24;
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        unsafe { u64 r = call5(fcollect.invoke(block), block, base.load64(at + 16), base.load64(at), base.load64(at + 8), u64(addr(&mut stop))); }
        arc.quasar_objc_autoreleasePoolPop(pool);
        if (stop != 0) break;
    }
    for (i64 k = 0; k < ps->n; k++) {
        u64 v = base.load64(ps->p + u64(k) * 24 + 16);
        if (v != 0) arc.quasar_objc_release(v);
    }
    base.mem_free(ps->p);
}
extern "C" void quasar_NSAttributedString_enumerateAttributes(u64 o, u64 cmd, string.Range r, u64 opts, u64 block) {
    need(block != 0, "-[NSAttributedString enumerateAttributesInRange:options:usingBlock:]: nil block");
    need_range(o, r, "-[NSAttributedString enumerateAttributesInRange:options:usingBlock:]");
    Pieces ps = pieces(o, 0, r);
    run_pieces(&mut ps, opts, block);
}
extern "C" void quasar_NSAttributedString_enumerateAttribute(u64 o, u64 cmd, u64 key, string.Range r, u64 opts, u64 block) {
    need(block != 0, "-[NSAttributedString enumerateAttribute:inRange:options:usingBlock:]: nil block");
    need(key != 0, "-[NSAttributedString enumerateAttribute:inRange:options:usingBlock:]: nil attribute name");
    need_range(o, r, "-[NSAttributedString enumerateAttribute:inRange:options:usingBlock:]");
    Pieces ps = pieces(o, key, r);
    run_pieces(&mut ps, opts, block);
}

// ---- mutation -------------------------------------------------------------------------------

// Replaces the attributes of every run in r with f(old) (+1).
void each_run(u64 o, string.Range r, u64 mode, u64 a, u64 b) {
    if (r.len == 0) return;
    i64 first = split_at(o, r.loc);
    i64 last = split_at(o, r.loc + r.len);
    for (i64 i = first; i < last; i++) {
        u64 old = run_attrs(o, i);
        u64 nd = 0;
        if (mode == 0) {
            nd = dict_copy(a);
        } else {
            u64 m = dispatch.send0(old, sel("mutableCopy"));
            if (mode == 1) u64 x = dispatch.send2(m, sel("setObject:forKey:"), b, a);
            if (mode == 2) u64 x = dispatch.send1(m, sel("addEntriesFromDictionary:"), a);
            if (mode == 3) u64 x = dispatch.send1(m, sel("removeObjectForKey:"), a);
            nd = dispatch.send0(m, sel("copy"));
            arc.quasar_objc_release(m);
        }
        set_run(o, i, run_len(o, i), nd);
        arc.quasar_objc_release(old);
    }
    normalize(o);
}
public extern "C" void quasar_NSMutableAttributedString_setAttributes(u64 o, u64 cmd, u64 attrs, string.Range r) {
    need_range(o, r, "-[NSMutableAttributedString setAttributes:range:]");
    each_run(o, r, 0, attrs, 0);
}
public extern "C" void quasar_NSMutableAttributedString_addAttribute(u64 o, u64 cmd, u64 key, u64 value, string.Range r) {
    need(key != 0, "-[NSMutableAttributedString addAttribute:value:range:]: nil attribute name");
    need(value != 0, "-[NSMutableAttributedString addAttribute:value:range:]: nil value");
    need_range(o, r, "-[NSMutableAttributedString addAttribute:value:range:]");
    each_run(o, r, 1, key, value);
}
public extern "C" void quasar_NSMutableAttributedString_addAttributes(u64 o, u64 cmd, u64 attrs, string.Range r) {
    need(attrs != 0, "-[NSMutableAttributedString addAttributes:range:]: nil value");
    need_range(o, r, "-[NSMutableAttributedString addAttributes:range:]");
    each_run(o, r, 2, attrs, 0);
}
public extern "C" void quasar_NSMutableAttributedString_removeAttribute(u64 o, u64 cmd, u64 key, string.Range r) {
    need(key != 0, "-[NSMutableAttributedString removeAttribute:range:]: nil attribute name");
    need_range(o, r, "-[NSMutableAttributedString removeAttribute:range:]");
    each_run(o, r, 3, key, 0);
}

// Replaces r's characters with s's units and its runs with those of
// src's range sr (src 0: one run of attrs, retained by the caller's
// reference).
void replace(u64 o, string.Range r, u64 s, u64 src, u64 attrs) {
    u64 ms = rd(o, STR);
    u64 x = call5(dispatch.imp_for(ms, sel("replaceCharactersInRange:withString:")), ms, sel("replaceCharactersInRange:withString:"), bitcast::<u64>(r.loc), bitcast::<u64>(r.len), s);
    i64 first = split_at(o, r.loc);
    i64 last = split_at(o, r.loc + r.len);
    for (i64 i = last - 1; i >= first; i--) remove_run(o, i);
    i64 at = first;
    if (src != 0) {
        i64 start = 0;
        for (i64 i = 0; i < nruns(src); i++) {
            insert_run(o, at, run_len(src, i), arc.quasar_objc_retain(run_attrs(src, i)));
            at++;
        }
    } else {
        i64 n = string.length(s);
        if (n > 0) {
            insert_run(o, at, n, attrs);
        } else {
            arc.quasar_objc_release(attrs);
        }
    }
    normalize(o);
}
public extern "C" void quasar_NSMutableAttributedString_replaceCharacters(u64 o, u64 cmd, string.Range r, u64 s) {
    need(s != 0 && string.is_string(s), "-[NSMutableAttributedString replaceCharactersInRange:withString:]: nil argument");
    need_range(o, r, "-[NSMutableAttributedString replaceCharactersInRange:withString:]");
    // The attributes the new characters take.
    u64 attrs = 0;
    i64 n = length(o);
    if (n == 0) {
        attrs = empty_dict();
    } else {
        i64 at = r.len > 0 ? r.loc : (r.loc > 0 ? r.loc - 1 : 0);
        attrs = arc.quasar_objc_retain(run_attrs(o, find(o, at).run));
    }
    replace(o, r, s, 0, attrs);
}
public extern "C" void quasar_NSMutableAttributedString_replaceWithAttributed(u64 o, u64 cmd, string.Range r, u64 src) {
    need(is_attributed(src), "-[NSMutableAttributedString replaceCharactersInRange:withAttributedString:]: nil argument");
    need_range(o, r, "-[NSMutableAttributedString replaceCharactersInRange:withAttributedString:]");
    // src may be o itself: work from a copy.
    u64 cp = sub(fbase.cls(fbase.NSATTRIBUTEDSTRING), src, string.Range{.loc = 0, .len = length(src)});
    replace(o, r, rd(cp, STR), cp, 0);
    arc.quasar_objc_release(cp);
}
public extern "C" void quasar_NSMutableAttributedString_insert(u64 o, u64 cmd, u64 src, u64 i) {
    i64 at = bitcast::<i64>(i);
    need(is_attributed(src), "-[NSMutableAttributedString insertAttributedString:atIndex:]: nil argument");
    need_range(o, string.Range{.loc = at, .len = 0}, "-[NSMutableAttributedString insertAttributedString:atIndex:]");
    quasar_NSMutableAttributedString_replaceWithAttributed(o, cmd, string.Range{.loc = at, .len = 0}, src);
}
public extern "C" void quasar_NSMutableAttributedString_append(u64 o, u64 cmd, u64 src) {
    need(is_attributed(src), "-[NSMutableAttributedString appendAttributedString:]: nil argument");
    quasar_NSMutableAttributedString_replaceWithAttributed(o, cmd, string.Range{.loc = length(o), .len = 0}, src);
}
public extern "C" void quasar_NSMutableAttributedString_delete(u64 o, u64 cmd, string.Range r) {
    need_range(o, r, "-[NSMutableAttributedString deleteCharactersInRange:]");
    u64 e = string.from_str("");
    replace(o, r, e, 0, empty_dict());
    object.release(e);
}
public extern "C" void quasar_NSMutableAttributedString_setAttributedString(u64 o, u64 cmd, u64 src) {
    need(is_attributed(src), "-[NSMutableAttributedString setAttributedString:]: nil argument");
    quasar_NSMutableAttributedString_replaceWithAttributed(o, cmd, string.Range{.loc = 0, .len = length(o)}, src);
}
public extern "C" void quasar_NSMutableAttributedString_beginEditing(u64 o, u64 cmd) {}
public extern "C" void quasar_NSMutableAttributedString_endEditing(u64 o, u64 cmd) {}

public void install() {
    u64 root = nsobject.class_object();
    u64 c = fbase.define("NSAttributedString", root, 0, u32(SIZE));
    u64 m = fbase.define("NSMutableAttributedString", c, 0, u32(SIZE));
    fbase.set_cls(fbase.NSATTRIBUTEDSTRING, c);
    fbase.set_cls(fbase.NSMUTABLEATTRIBUTEDSTRING, m);
    fbase.im(c, "init", "@16@0:8", base.fn_addr(quasar_NSAttributedString_init));
    fbase.im(c, "initWithString:", "@24@0:8@16", base.fn_addr(quasar_NSAttributedString_initWithString));
    fbase.im(c, "initWithString:attributes:", "@32@0:8@16@24", base.fn_addr(quasar_NSAttributedString_initWithStringAttributes));
    fbase.im(c, "initWithAttributedString:", "@24@0:8@16", base.fn_addr(quasar_NSAttributedString_initWithAttributedString));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSAttributedString_dealloc));
    fbase.im(c, "string", "@16@0:8", base.fn_addr(quasar_NSAttributedString_string));
    fbase.im(c, "length", "Q16@0:8", base.fn_addr(quasar_NSAttributedString_length));
    fbase.im(c, "attributesAtIndex:effectiveRange:", "@32@0:8Q16^{_NSRange=QQ}24", base.fn_addr(quasar_NSAttributedString_attributesAtIndex));
    fbase.im(c, "attributesAtIndex:longestEffectiveRange:inRange:", "@48@0:8Q16^{_NSRange=QQ}24{_NSRange=QQ}32", base.fn_addr(quasar_NSAttributedString_attributesAtIndexLongest));
    fbase.im(c, "attribute:atIndex:effectiveRange:", "@40@0:8@16Q24^{_NSRange=QQ}32", base.fn_addr(quasar_NSAttributedString_attributeAtIndex));
    fbase.im(c, "attribute:atIndex:longestEffectiveRange:inRange:", "@56@0:8@16Q24^{_NSRange=QQ}32{_NSRange=QQ}40", base.fn_addr(quasar_NSAttributedString_attributeAtIndexLongest));
    fbase.im(c, "attributedSubstringFromRange:", "@32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSAttributedString_attributedSubstring));
    fbase.im(c, "isEqualToAttributedString:", "c24@0:8@16", base.fn_addr(quasar_NSAttributedString_isEqualToAttributedString));
    fbase.im(c, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSAttributedString_isEqual));
    fbase.im(c, "hash", "Q16@0:8", base.fn_addr(quasar_NSAttributedString_hash));
    fbase.im(c, "copy", "@16@0:8", base.fn_addr(quasar_NSAttributedString_copy));
    fbase.im(c, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSAttributedString_copyWithZone));
    fbase.im(c, "mutableCopy", "@16@0:8", base.fn_addr(quasar_NSAttributedString_mutableCopy));
    fbase.im(c, "mutableCopyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSAttributedString_mutableCopyWithZone));
    fbase.im(c, "description", "@16@0:8", base.fn_addr(quasar_NSAttributedString_description));
    fbase.im(c, "enumerateAttributesInRange:options:usingBlock:", "v48@0:8{_NSRange=QQ}16Q32@?40", base.fn_addr(quasar_NSAttributedString_enumerateAttributes));
    fbase.im(c, "enumerateAttribute:inRange:options:usingBlock:", "v56@0:8@16{_NSRange=QQ}24Q40@?48", base.fn_addr(quasar_NSAttributedString_enumerateAttribute));

    fbase.im(m, "setAttributes:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSMutableAttributedString_setAttributes));
    fbase.im(m, "addAttribute:value:range:", "v48@0:8@16@24{_NSRange=QQ}32", base.fn_addr(quasar_NSMutableAttributedString_addAttribute));
    fbase.im(m, "addAttributes:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSMutableAttributedString_addAttributes));
    fbase.im(m, "removeAttribute:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSMutableAttributedString_removeAttribute));
    fbase.im(m, "replaceCharactersInRange:withString:", "v40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSMutableAttributedString_replaceCharacters));
    fbase.im(m, "replaceCharactersInRange:withAttributedString:", "v40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSMutableAttributedString_replaceWithAttributed));
    fbase.im(m, "insertAttributedString:atIndex:", "v32@0:8@16Q24", base.fn_addr(quasar_NSMutableAttributedString_insert));
    fbase.im(m, "appendAttributedString:", "v24@0:8@16", base.fn_addr(quasar_NSMutableAttributedString_append));
    fbase.im(m, "deleteCharactersInRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSMutableAttributedString_delete));
    fbase.im(m, "setAttributedString:", "v24@0:8@16", base.fn_addr(quasar_NSMutableAttributedString_setAttributedString));
    fbase.im(m, "beginEditing", "v16@0:8", base.fn_addr(quasar_NSMutableAttributedString_beginEditing));
    fbase.im(m, "endEditing", "v16@0:8", base.fn_addr(quasar_NSMutableAttributedString_endEditing));
}
