// emulator.libraries.cf.timezone: CFTimeZone (docs/FOUNDATION.md F2),
// written from Apple's documentation of CFTimeZone and NSTimeZone, RFC 8536
// (the TZif format) and POSIX's description of the TZ variable.
//
// - A named zone is the TZif file /usr/share/zoneinfo/<name> (the host's
//   tzdata). Names are refused unless they are relative paths of letters,
//   digits and "_+-./" without "..": a name never reaches outside the
//   zoneinfo directory. Versions 1 to 4 are read; every count, index and
//   offset is checked against the file, and a damaged file gives NULL.
// - Times after the last transition follow the file's footer (a POSIX TZ
//   rule) when there is one, else the last transition's type; times
//   before the first transition use type 0 (RFC 8536 §3.2).
// - The system zone: $TZ when it is set and not empty (":name", a zone
//   name, an absolute path to a TZif file, or a POSIX rule string such as
//   "EST5EDT,M3.2.0,M11.1.0"); otherwise /etc/localtime (its name taken
//   from the link's target under .../zoneinfo/); otherwise GMT. A $TZ that
//   is none of these gives GMT, with one warning.
// - CFTimeZoneCreateWithTimeIntervalFromGMT makes zones named "GMT+HHMM"
//   (offsets within 18 hours), whose abbreviation is "GMT+H" or "GMT+H:MM"
//   (OW-1: unconfirmed). CFTimeZoneCreateWithName's abbreviation lookup
//   knows "UTC" and "GMT" only.
// - Known names: the canonical zones ("Z" lines) of tzdata.zi, sorted.
@mode(controlled) module emulator.libraries.cf.timezone;
import core.ffi;
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

extern "C" {
    c_int open(const c_char* path, c_int flags, ...);
    i64 read(c_int fd, c_void* buf, usize n);
    c_int close(c_int fd);
    isize readlink(const c_char* path, c_char* buf, usize n);
    c_char* getenv(const c_char* name);
}

public constexpr u64 TYPE = 28;
constexpr usize SIZE = 96;
constexpr usize FILE_MAX = 1048576;

// Layout: +16 name (CFString), +24 data (CFData or 0), +32 transition
// times (i64 each), +40 their count, +48 their type indexes (u8 each),
// +56 types (8 bytes: i32 offset, u8 isdst, u8 0, u16 abbreviation
// index), +64 their count, +72 abbreviation characters (NUL-separated),
// +80 their count, +88 the footer rule (a Rule, or 0).
public u64 name_of(u64 z) { return base.load64(z + 16); }
public u64 data_of(u64 z) { return base.load64(z + 24); }
u64 times(u64 z) { return base.load64(z + 32); }
u64 ntimes(u64 z) { return base.load64(z + 40); }
u64 idxs(u64 z) { return base.load64(z + 48); }
u64 types(u64 z) { return base.load64(z + 56); }
u64 ntypes(u64 z) { return base.load64(z + 64); }
u64 chars(u64 z) { return base.load64(z + 72); }
u64 nchars(u64 z) { return base.load64(z + 80); }
u64 rule_of(u64 z) { return base.load64(z + 88); }

public bool is_zone(u64 z) { return z != 0 && base.type_of(z) == TYPE; }

void check(u64 z, str what) {
    if (!is_zone(z)) base.fatal_in(what, "the argument is not a CFTimeZone");
}

// ---- POSIX TZ rules ------------------------------------------------------------------------

// When a rule's daylight time starts or ends: kind 0 "Jn" (1-365, no leap
// day), 1 "n" (0-365), 2 "Mm.w.d"; at seconds after local midnight.
public struct When {
    public i64 kind;
    public i64 a;
    public i64 b;
    public i64 c;
    public i64 secs;
}

public struct Rule {
    public i64 std_off;      // seconds east of UTC
    public i64 dst_off;
    public bool has_dst;
    public When start;
    public When end;
    public u64 std_abbr;     // CFString (+1)
    public u64 dst_abbr;     // CFString (+1) or 0
}

Rule* rule_ptr(u64 p) { unsafe { return ptr_from_addr::<Rule>(usize(p)); } }

struct Cursor {
    u64 p;
    usize n;
    usize i;
}

u8 peek(const Cursor& c) { return c->i < c->n ? base.load8(c->p + u64(c->i)) : 0; }

bool is_digit(u8 c) { return c >= u8('0') && c <= u8('9'); }
bool is_alpha(u8 c) { return (c >= u8('a') && c <= u8('z')) || (c >= u8('A') && c <= u8('Z')); }

// An abbreviation: three or more letters, or <...> of letters, digits, + and -.
u64 parse_abbr(Cursor& c) {
    usize start = c->i;
    if (peek(c) == u8('<')) {
        c->i++;
        usize s = c->i;
        while (c->i < c->n && peek(c) != u8('>')) {
            u8 k = peek(c);
            if (!is_alpha(k) && !is_digit(k) && k != u8('+') && k != u8('-')) return 0;
            c->i++;
        }
        if (peek(c) != u8('>') || c->i - s < 3) return 0;
        u64 r = string.from_ascii(c->p + u64(s), c->i - s);
        c->i++;
        return r;
    }
    while (c->i < c->n && is_alpha(peek(c))) c->i++;
    if (c->i - start < 3) return 0;
    return string.from_ascii(c->p + u64(start), c->i - start);
}

// [+|-]hh[:mm[:ss]]; hours up to max. -1 << 40 when malformed.
constexpr i64 BAD = -1099511627776;
i64 parse_hms(Cursor& c, i64 max) {
    i64 sign = 1;
    if (peek(c) == u8('+')) c->i++; else if (peek(c) == u8('-')) { sign = -1; c->i++; }
    if (!is_digit(peek(c))) return BAD;
    i64 h = 0;
    u32 nd = 0;
    while (is_digit(peek(c)) && nd < 3) { h = h * 10 + i64(peek(c) - u8('0')); c->i++; nd++; }
    if (h > max) return BAD;
    i64 m = 0;
    i64 s = 0;
    if (peek(c) == u8(':')) {
        c->i++;
        if (!is_digit(peek(c))) return BAD;
        m = i64(peek(c) - u8('0'));
        c->i++;
        if (is_digit(peek(c))) { m = m * 10 + i64(peek(c) - u8('0')); c->i++; }
        if (m > 59) return BAD;
        if (peek(c) == u8(':')) {
            c->i++;
            if (!is_digit(peek(c))) return BAD;
            s = i64(peek(c) - u8('0'));
            c->i++;
            if (is_digit(peek(c))) { s = s * 10 + i64(peek(c) - u8('0')); c->i++; }
            if (s > 59) return BAD;
        }
    }
    return sign * (h * 3600 + m * 60 + s);
}

i64 parse_num(Cursor& c) {
    if (!is_digit(peek(c))) return -1;
    i64 v = 0;
    u32 nd = 0;
    while (is_digit(peek(c)) && nd < 4) { v = v * 10 + i64(peek(c) - u8('0')); c->i++; nd++; }
    return v;
}

bool parse_when(Cursor& c, When& w) {
    w->secs = 7200;
    if (peek(c) == u8('J')) {
        c->i++;
        w->kind = 0;
        w->a = parse_num(c);
        if (w->a < 1 || w->a > 365) return false;
    } else if (peek(c) == u8('M')) {
        c->i++;
        w->kind = 2;
        w->a = parse_num(c);
        if (w->a < 1 || w->a > 12 || peek(c) != u8('.')) return false;
        c->i++;
        w->b = parse_num(c);
        if (w->b < 1 || w->b > 5 || peek(c) != u8('.')) return false;
        c->i++;
        w->c = parse_num(c);
        if (w->c < 0 || w->c > 6) return false;
    } else {
        w->kind = 1;
        w->a = parse_num(c);
        if (w->a < 0 || w->a > 365) return false;
    }
    if (peek(c) == u8('/')) {
        c->i++;
        i64 t = parse_hms(c, 167);
        if (t == BAD) return false;
        w->secs = t;
    }
    return true;
}

void free_rule(u64 r) {
    if (r == 0) return;
    Rule* p = rule_ptr(r);
    unsafe {
        if (p->std_abbr != 0) object.release(p->std_abbr);
        if (p->dst_abbr != 0) object.release(p->dst_abbr);
    }
    base.mem_free(r);
}

// A rule (a heap Rule) from n bytes at p, or 0 when they are not one.
// POSIX offsets are west of UTC; the Rule's are east.
public u64 parse_rule(u64 p, usize n) {
    Cursor c = Cursor{.p = p, .n = n, .i = 0};
    u64 r = base.mem_zalloc(sizeof(Rule));
    Rule* q = rule_ptr(r);
    unsafe {
        q->std_abbr = parse_abbr(&mut c);
        if (q->std_abbr == 0) { free_rule(r); return 0; }
        i64 off = parse_hms(&mut c, 24);
        if (off == BAD) { free_rule(r); return 0; }
        q->std_off = -off;
        if (c.i == c.n) return r;
        q->dst_abbr = parse_abbr(&mut c);
        if (q->dst_abbr == 0) { free_rule(r); return 0; }
        q->has_dst = true;
        q->dst_off = q->std_off + 3600;
        if (c.i < c.n && peek(&c) != u8(',')) {
            i64 d = parse_hms(&mut c, 24);
            if (d == BAD) { free_rule(r); return 0; }
            q->dst_off = -d;
        }
        if (c.i == c.n) {
            // No dates: the US rules POSIX leaves to the implementation
            // (tzcode's default, M3.2.0 and M11.1.0).
            q->start = When{.kind = 2, .a = 3, .b = 2, .c = 0, .secs = 7200};
            q->end = When{.kind = 2, .a = 11, .b = 1, .c = 0, .secs = 7200};
            return r;
        }
        if (peek(&c) != u8(',')) { free_rule(r); return 0; }
        c.i++;
        if (!parse_when(&mut c, &mut q->start)) { free_rule(r); return 0; }
        if (peek(&c) != u8(',')) { free_rule(r); return 0; }
        c.i++;
        if (!parse_when(&mut c, &mut q->end)) { free_rule(r); return 0; }
        if (c.i != c.n) { free_rule(r); return 0; }
    }
    return r;
}

// The day number (from 1970) of When w in year y.
i64 rule_day(const When& w, i64 y) {
    if (w->kind == 0) {
        i64 d = w->a - 1;
        if (civil.is_leap(y) && w->a >= 60) d = d + 1;
        return civil.days_from_civil(y, 1, 1) + d;
    }
    if (w->kind == 1) return civil.days_from_civil(y, 1, 1) + w->a;
    i64 first = civil.days_from_civil(y, w->a, 1);
    i64 wd = civil.weekday(first);
    i64 d = first + civil.floor_mod(w->c - wd, 7) + (w->b - 1) * 7;
    i64 last = first + civil.days_in_month(y, w->a) - 1;
    while (d > last) d = d - 7;
    return d;
}

// The UTC second at which daylight time starts (start) or ends in year y.
i64 transition(const Rule* q, bool start, i64 y) {
    unsafe {
        if (start) return rule_day(&q->start, y) * civil.DAY + q->start.secs - q->std_off;
        return rule_day(&q->end, y) * civil.DAY + q->end.secs - q->dst_off;
    }
}

bool rule_dst_at(const Rule* q, i64 t) {
    unsafe {
        if (!q->has_dst) return false;
        i64 y = civil.civil_from_days(civil.floor_div(t + q->std_off, civil.DAY)).year;
        i64 s = transition(q, true, y);
        i64 e = transition(q, false, y);
        if (s < e) return t >= s && t < e;
        return t < e || t >= s;
    }
}

// ---- TZif ---------------------------------------------------------------------------------

u32 be32(u64 p) {
    return (u32(base.load8(p)) << 24) | (u32(base.load8(p + 1)) << 16) | (u32(base.load8(p + 2)) << 8) | u32(base.load8(p + 3));
}
i64 be64(u64 p) {
    u64 v = (u64(be32(p)) << 32) | u64(be32(p + 4));
    return bitcast::<i64>(v);
}

struct Counts { u64 isut; u64 isstd; u64 leap; u64 time; u64 type; u64 chr; }

Counts counts_at(u64 p) {
    return Counts{.isut = u64(be32(p + 20)), .isstd = u64(be32(p + 24)), .leap = u64(be32(p + 28)),
                  .time = u64(be32(p + 32)), .type = u64(be32(p + 36)), .chr = u64(be32(p + 40))};
}

u64 block_size(const Counts& c, u64 tsize) {
    return c->time * tsize + c->time + c->type * 6 + c->chr + c->leap * (tsize + 4) + c->isstd + c->isut;
}

// Reads a TZif file's n bytes at p into zone z; false when it is damaged.
bool load_tzif(u64 z, u64 p, u64 n) {
    if (n < 44) return false;
    if (base.load8(p) != u8('T') || base.load8(p + 1) != u8('Z') || base.load8(p + 2) != u8('i') || base.load8(p + 3) != u8('f')) return false;
    u8 version = base.load8(p + 4);
    if (version != 0 && version != u8('2') && version != u8('3') && version != u8('4')) return false;
    Counts c1 = counts_at(p);
    if (c1.time > 100000 || c1.type > 256 || c1.chr > 4096 || c1.leap > 10000 || c1.isstd > 256 || c1.isut > 256) return false;
    u64 size1 = block_size(&c1, 4);
    if (44 + size1 > n) return false;
    u64 hdr = p;
    u64 tsize = 4;
    Counts c = c1;
    u64 end = 44 + size1;
    if (version != 0) {
        hdr = p + 44 + size1;
        if (44 + size1 + 44 > n) return false;
        if (base.load8(hdr) != u8('T') || base.load8(hdr + 1) != u8('Z') || base.load8(hdr + 2) != u8('i') || base.load8(hdr + 3) != u8('f')) return false;
        c = counts_at(hdr);
        if (c.time > 100000 || c.type > 256 || c.chr > 4096 || c.leap > 10000 || c.isstd > 256 || c.isut > 256) return false;
        tsize = 8;
        u64 size2 = block_size(&c, 8);
        end = 44 + size1 + 44 + size2;
        if (end > n) return false;
    }
    if (c.type == 0 || c.chr == 0) return false;
    if (c.isstd != 0 && c.isstd != c.type) return false;
    if (c.isut != 0 && c.isut != c.type) return false;
    u64 q = hdr + 44;
    u64 tt = base.mem_alloc(usize(c.time) * 8 + 8);
    u64 ix = base.mem_alloc(usize(c.time) + 1);
    u64 ty = base.mem_alloc(usize(c.type) * 8);
    u64 ch = base.mem_alloc(usize(c.chr) + 1);
    base.store64(z + 32, tt);
    base.store64(z + 40, c.time);
    base.store64(z + 48, ix);
    base.store64(z + 56, ty);
    base.store64(z + 64, c.type);
    base.store64(z + 72, ch);
    base.store64(z + 80, c.chr);
    i64 prev = 0;
    for (u64 k = 0; k < c.time; k++) {
        i64 t = tsize == 8 ? be64(q + k * 8) : i64(bitcast::<i32>(be32(q + k * 4)));
        if (k > 0 && t <= prev) return false;
        prev = t;
        base.store64(tt + k * 8, bitcast::<u64>(t));
    }
    q = q + c.time * tsize;
    for (u64 k = 0; k < c.time; k++) {
        u8 i = base.load8(q + k);
        if (u64(i) >= c.type) return false;
        base.store8(ix + k, i);
    }
    q = q + c.time;
    for (u64 k = 0; k < c.type; k++) {
        i32 off = bitcast::<i32>(be32(q + k * 6));
        u8 dst = base.load8(q + k * 6 + 4);
        u8 ai = base.load8(q + k * 6 + 5);
        if (off <= -89999 || off >= 93600 || dst > 1 || u64(ai) >= c.chr) return false;
        base.store32(ty + k * 8, bitcast::<u32>(off));
        base.store8(ty + k * 8 + 4, dst);
        base.store8(ty + k * 8 + 5, 0);
        base.store16(ty + k * 8 + 6, u16(ai));
    }
    q = q + c.type * 6;
    for (u64 k = 0; k < c.chr; k++) base.store8(ch + k, base.load8(q + k));
    base.store8(ch + c.chr, 0);
    if (base.load8(ch + c.chr - 1) != 0) return false;
    if (version != 0) {
        // The footer: "\n" rule "\n".
        if (end >= n || base.load8(p + end) != u8('\n')) return false;
        u64 s = end + 1;
        u64 e = s;
        while (e < n && base.load8(p + e) != u8('\n')) e++;
        if (e >= n) return false;
        if (e > s) {
            u64 r = parse_rule(p + s, usize(e - s));
            if (r == 0) return false;
            base.store64(z + 88, r);
        }
    }
    return true;
}

// ---- making zones -----------------------------------------------------------------------------

u64 empty_zone(u64 name) {
    u64 z = base.create(TYPE, SIZE, 0);
    if (z == 0) base.fatal("CFTimeZone: out of memory");
    base.store64(z + 16, name);
    return z;
}

// A zone of one type: offset seconds east, abbreviation abbr (ASCII).
public u64 fixed(u64 name, i64 offset, str abbr) {
    u64 z = empty_zone(name);
    u64 ty = base.mem_alloc(8);
    base.store32(ty, bitcast::<u32>(i32(offset)));
    base.store8(ty + 4, 0);
    base.store8(ty + 5, 0);
    base.store16(ty + 6, 0);
    u64 ch = base.mem_alloc(abbr.len + 1);
    base.copy(ch, u64(addr(abbr.as_ptr())), abbr.len);
    base.store8(ch + u64(abbr.len), 0);
    base.store64(z + 56, ty);
    base.store64(z + 64, 1);
    base.store64(z + 72, ch);
    base.store64(z + 80, u64(abbr.len + 1));
    return z;
}

// The zone made from TZif bytes (+1), or 0 when damaged. The name is
// retained.
public u64 from_data(u64 name, u64 d) {
    object.retain(name);
    u64 z = empty_zone(name);
    u64 copy = cfdata.quasar_CFDataCreate(0, cfdata.bytes(d), cfdata.length(d));
    base.store64(z + 24, copy);
    if (!load_tzif(z, cfdata.bytes(copy), u64(cfdata.length(copy)))) {
        object.release(z);
        return 0;
    }
    return z;
}

// A zone from a POSIX rule string (+1), named by it, or 0.
public u64 from_rule_text(u64 name, str t) {
    u64 r = parse_rule(u64(addr(t.as_ptr())), t.len);
    if (r == 0) return 0;
    object.retain(name);
    u64 z = empty_zone(name);
    Rule* q = rule_ptr(r);
    // One type for standard time; the rule decides everything else.
    u64 ty = base.mem_alloc(8);
    unsafe { base.store32(ty, bitcast::<u32>(i32(q->std_off))); }
    base.store8(ty + 4, 0);
    base.store8(ty + 5, 0);
    base.store16(ty + 6, 0);
    u64 ch = base.mem_alloc(1);
    base.store8(ch, 0);
    base.store64(z + 56, ty);
    base.store64(z + 64, 1);
    base.store64(z + 72, ch);
    base.store64(z + 80, 1);
    base.store64(z + 88, r);
    return z;
}

// A file's bytes as a CFData (+1), or 0.
u64 read_file(const c_char* path) {
    c_int fd = -1;
    unsafe { fd = open(path, 0); }
    if (fd < 0) return 0;
    u64 b = base.mem_alloc(65536);
    usize cap = 65536;
    usize n = 0;
    while (true) {
        if (n == cap) {
            if (cap >= FILE_MAX) { unsafe { close(fd); } base.mem_free(b); return 0; }
            cap = cap * 2;
            b = base.mem_grow(b, cap);
        }
        i64 r = 0;
        unsafe { r = read(fd, ptr_from_addr::<c_void>(usize(b) + n), cap - n); }
        if (r < 0) { unsafe { close(fd); } base.mem_free(b); return 0; }
        if (r == 0) break;
        n = n + usize(r);
    }
    unsafe { close(fd); }
    u64 d = cfdata.quasar_CFDataCreate(0, b, i64(n));
    base.mem_free(b);
    return d;
}

// True when n is a safe zone name (relative, no "..", allowed characters).
public bool safe_name(str n) {
    if (n.len == 0 || n.len > 200) return false;
    unsafe {
        if (n.as_ptr()[0] == u8('/')) return false;
        for (usize i = 0; i < n.len; i++) {
            u8 c = n.as_ptr()[i];
            if (!is_alpha(c) && !is_digit(c) && c != u8('_') && c != u8('+') && c != u8('-') && c != u8('/') && c != u8('.')) return false;
            if (c == u8('.') && i + 1 < n.len && n.as_ptr()[i + 1] == u8('.')) return false;
        }
    }
    return true;
}

// The zone in zoneinfo for name (UTF-8), +1, or 0.
u64 load_named(u64 name, str n) {
    if (!safe_name(n)) return 0;
    u8[300] path = {};
    str dir = "/usr/share/zoneinfo/";
    for (usize i = 0; i < dir.len; i++) unsafe { path[i] = dir.as_ptr()[i]; }
    for (usize i = 0; i < n.len; i++) unsafe { path[dir.len + i] = n.as_ptr()[i]; }
    path[dir.len + n.len] = 0;
    u64 d = 0;
    unsafe { d = read_file(ptr_cast::<const c_char*>(&path[0])); }
    if (d == 0) return 0;
    u64 z = from_data(name, d);
    object.release(d);
    return z;
}

// UTF-8 text of string s, valid until b is released.
str text_of(u64 s, buf.Buf& b) {
    string.utf8(s, b);
    return buf.view(b);
}

static u64 GMT = 0;
static u64 SYSTEM = 0;
static u64 DEFAULT = 0;
static u64 LOCK = 0;

void lock() { unsafe { while (atomic_cas::<u64>(&mut LOCK, 0, 1, seq_cst, relaxed) != 0) {} } }
void unlock() { unsafe { atomic_store::<u64>(&mut LOCK, 0, seq_cst); } }

// The GMT zone (shared, never freed).
public u64 gmt() {
    lock();
    unsafe {
        if (GMT == 0) {
            GMT = fixed(string.from_str("GMT"), 0, "GMT");
            base.store32(GMT + 12, 0xffffffff);
        }
        u64 g = GMT;
        unlock();
        return g;
    }
}

static bool WARNED_TZ = false;

// The system zone from $TZ, /etc/localtime or GMT (+1).
u64 find_system() {
    c_char* tz = null;
    unsafe { tz = getenv(ptr_cast::<const c_char*>("TZ\0".as_ptr())); }
    if (tz != null) {
        str t = "";
        unsafe { t = ffi.to_str(tz); }
        if (t.len > 0) {
            str v = t;
            unsafe { if (t.as_ptr()[0] == u8(':')) v = str_from(t, 1); }
            u64 name = string.from_str(v);
            u64 z = 0;
            unsafe {
                if (v.len > 0 && v.as_ptr()[0] == u8('/')) {
                    u8[512] pb = {};
                    u64 d = 0;
                    if (ffi.to_cstr(v, &mut pb) is some(cp)) d = read_file(cp);
                    if (d != 0) {
                        z = from_data(name, d);
                        object.release(d);
                    }
                } else {
                    z = load_named(name, v);
                    if (z == 0) z = from_rule_text(name, v);
                }
            }
            object.release(name);
            if (z != 0) return z;
            unsafe {
                if (!WARNED_TZ) {
                    WARNED_TZ = true;
                    log.warn("TZ=\"{}\" names no time zone; GMT is used (docs/FOUNDATION.md F2)", t);
                }
            }
            u64 g = gmt();
            return g;
        }
    }
    // /etc/localtime: a link into the zoneinfo directory names the zone.
    u8[512] target = {};
    isize k = 0;
    unsafe { k = readlink(ptr_cast::<const c_char*>("/etc/localtime\0".as_ptr()), ptr_cast::<c_char*>(&mut target[0]), 511); }
    if (k > 0) {
        str full = "";
        unsafe { full = str_of_bytes(&target[0], usize(k)); }
        optional<usize> at = find_sub(full, "zoneinfo/");
        if (at is some(i)) {
            str n = str_from(full, i + 9);
            u64 name = string.from_str(n);
            u64 z = load_named(name, n);
            object.release(name);
            if (z != 0) return z;
        }
    }
    u64 d = 0;
    unsafe { d = read_file(ptr_cast::<const c_char*>("/etc/localtime\0".as_ptr())); }
    if (d != 0) {
        u64 name = string.from_str("localtime");
        u64 z = from_data(name, d);
        object.release(name);
        object.release(d);
        if (z != 0) return z;
    }
    return gmt();
}

str str_from(str s, usize i) { return s.sub(i, s.len); }
str<'static> str_of_bytes(const u8* p, usize n) { unsafe { return slice_from_raw(p, n); } }
optional<usize> find_sub(str s, str f) {
    if (f.len > s.len) return none;
    for (usize i = 0; i + f.len <= s.len; i++) {
        bool same = true;
        for (usize k = 0; k < f.len; k++) {
            unsafe { if (s.as_ptr()[i + k] != f.as_ptr()[k]) { same = false; break; } }
        }
        if (same) return some(i);
    }
    return none;
}

// ---- queries -------------------------------------------------------------------------------

// The index of the type in effect at Unix second t, or -1 when the footer
// rule decides.
i64 type_at(u64 z, i64 t) {
    u64 n = ntimes(z);
    if (n == 0) return rule_of(z) != 0 ? -1 : 0;
    if (t < bitcast::<i64>(base.load64(times(z)))) return 0;
    i64 last = bitcast::<i64>(base.load64(times(z) + (n - 1) * 8));
    if (t >= last) {
        if (rule_of(z) != 0) return -1;
        return i64(base.load8(idxs(z) + n - 1));
    }
    u64 lo = 0;
    u64 hi = n - 1;
    while (lo + 1 < hi) {
        u64 mid = (lo + hi) / 2;
        if (bitcast::<i64>(base.load64(times(z) + mid * 8)) <= t) lo = mid; else hi = mid;
    }
    return i64(base.load8(idxs(z) + lo));
}

i64 type_off(u64 z, i64 k) { return i64(bitcast::<i32>(base.load32(types(z) + u64(k) * 8))); }
bool type_dst(u64 z, i64 k) { return base.load8(types(z) + u64(k) * 8 + 4) != 0; }
u64 type_abbr(u64 z, i64 k) { return chars(z) + u64(base.load16(types(z) + u64(k) * 8 + 6)); }

public struct Local {
    public i64 offset;
    public bool dst;
    public u64 abbr_cstr;    // or 0 when abbr_string is set
    public u64 abbr_string;
}

public Local local_at(u64 z, i64 t) {
    i64 k = type_at(z, t);
    if (k >= 0) return Local{.offset = type_off(z, k), .dst = type_dst(z, k), .abbr_cstr = type_abbr(z, k), .abbr_string = 0};
    Rule* q = rule_ptr(rule_of(z));
    bool d = rule_dst_at(q, t);
    unsafe {
        return Local{.offset = d ? q->dst_off : q->std_off, .dst = d, .abbr_cstr = 0, .abbr_string = d ? q->dst_abbr : q->std_abbr};
    }
}

public i64 offset_at(u64 z, f64 at) { return local_at(z, civil.unix_floor(at)).offset; }

// The standard offset at t: the offset minus daylight saving's amount.
i64 dst_amount(u64 z, i64 t) {
    Local l = local_at(z, t);
    if (!l.dst) return 0;
    i64 k = type_at(z, t);
    if (k < 0) {
        Rule* q = rule_ptr(rule_of(z));
        unsafe { return q->dst_off - q->std_off; }
    }
    // The nearest standard-time type before this transition.
    u64 n = ntimes(z);
    i64 i = i64(n) - 1;
    while (i >= 0 && bitcast::<i64>(base.load64(times(z) + u64(i) * 8)) > t) i--;
    while (i >= 0) {
        i64 tk = i64(base.load8(idxs(z) + u64(i)));
        if (!type_dst(z, tk)) return l.offset - type_off(z, tk);
        i--;
    }
    return 3600;
}

// The first Unix second after t at which the offset or daylight saving
// changes, or none.
public optional<i64> next_transition(u64 z, i64 t) {
    u64 n = ntimes(z);
    Local now = local_at(z, t);
    for (u64 i = 0; i < n; i++) {
        i64 tt = bitcast::<i64>(base.load64(times(z) + i * 8));
        if (tt <= t) continue;
        Local after = local_at(z, tt);
        if (after.offset != now.offset || after.dst != now.dst) return some(tt);
        now = after;
    }
    u64 r = rule_of(z);
    if (r == 0) return none;
    Rule* q = rule_ptr(r);
    unsafe { if (!q->has_dst) return none; }
    i64 from = t;
    if (n > 0) {
        i64 last = bitcast::<i64>(base.load64(times(z) + (n - 1) * 8));
        if (last > from) from = last;
    }
    i64 y = 0;
    unsafe { y = civil.civil_from_days(civil.floor_div(from + q->std_off, civil.DAY)).year; }
    optional<i64> best = none;
    for (i64 k = y - 1; k <= y + 1; k++) {
        i64 s = transition(q, true, k);
        i64 e = transition(q, false, k);
        if (s > t) { if (best is some(b)) { if (s < b) best = some(s); } else { best = some(s); } }
        if (e > t) { if (best is some(b)) { if (e < b) best = some(e); } else { best = some(e); } }
    }
    return best;
}

u64 abbreviation(u64 z, i64 t) {
    Local l = local_at(z, t);
    if (l.abbr_string != 0) return string.quasar_CFStringCreateCopy(0, l.abbr_string);
    usize n = 0;
    while (base.load8(l.abbr_cstr + u64(n)) != 0) n++;
    return string.from_ascii(l.abbr_cstr, n);
}

// ---- the C interface -------------------------------------------------------------------------

public extern "C" u64 quasar_CFTimeZoneGetTypeID() { return TYPE; }

public extern "C" u64 quasar_CFTimeZoneCreateWithName(u64 alloc, u64 name, bool try_abbrev) {
    string.check(name, "CFTimeZoneCreateWithName");
    buf.Buf b = buf.make();
    str n = text_of(name, &mut b);
    u64 z = 0;
    if (base.same(n, "GMT")) {
        z = gmt();
    } else {
        z = load_named(name, n);
        if (z == 0 && try_abbrev && base.same(n, "UTC")) {
            u64 u = string.from_str("UTC");
            z = load_named(u, "UTC");
            object.release(u);
        }
    }
    buf.release(&mut b);
    return z;
}

public extern "C" u64 quasar_CFTimeZoneCreate(u64 alloc, u64 name, u64 d) {
    string.check(name, "CFTimeZoneCreate");
    if (d == 0) return quasar_CFTimeZoneCreateWithName(alloc, name, false);
    if (base.type_of(d) != base.TYPE_DATA) base.fatal_in("CFTimeZoneCreate", "the data is not a CFData");
    return from_data(name, d);
}

// "GMT+HHMM" for offsets within 18 hours (seconds dropped from the name).
public extern "C" u64 quasar_CFTimeZoneCreateWithTimeIntervalFromGMT(u64 alloc, f64 ti) {
    if (!(ti >= -64800.0 && ti <= 64800.0)) return 0;
    i64 secs = i64(ti);
    if (secs == 0) return gmt();
    buf.Buf b = buf.make();
    buf.text(&mut b, "GMT");
    i64 a = secs < 0 ? -secs : secs;
    buf.byte(&mut b, secs < 0 ? u8('-') : u8('+'));
    u64 hh = u64(a / 3600);
    u64 mm = u64((a / 60) % 60);
    if (hh < 10) buf.byte(&mut b, u8('0'));
    buf.unsigned(&mut b, hh);
    if (mm < 10) buf.byte(&mut b, u8('0'));
    buf.unsigned(&mut b, mm);
    u64 name = string.from_ascii(b.p, b.len);
    buf.Buf ab = buf.make();
    buf.text(&mut ab, "GMT");
    buf.byte(&mut ab, secs < 0 ? u8('-') : u8('+'));
    buf.unsigned(&mut ab, hh);
    if (mm != 0) {
        buf.byte(&mut ab, u8(':'));
        if (mm < 10) buf.byte(&mut ab, u8('0'));
        buf.unsigned(&mut ab, mm);
    }
    u64 z = fixed(name, secs, buf.view(&ab));
    buf.release(&mut b);
    buf.release(&mut ab);
    return z;
}

public extern "C" u64 quasar_CFTimeZoneCopySystem() {
    lock();
    unsafe {
        if (SYSTEM != 0) {
            u64 s = SYSTEM;
            object.retain(s);
            unlock();
            return s;
        }
    }
    unlock();
    u64 z = find_system();
    lock();
    unsafe {
        if (SYSTEM == 0) {
            SYSTEM = z;
            object.retain(z);
        }
        u64 s = SYSTEM;
        object.retain(s);
        unlock();
        object.release(z);
        return s;
    }
}

public extern "C" void quasar_CFTimeZoneResetSystem() {
    lock();
    u64 old = 0;
    unsafe {
        old = SYSTEM;
        SYSTEM = 0;
    }
    unlock();
    if (old != 0) object.release(old);
}

public extern "C" u64 quasar_CFTimeZoneCopyDefault() {
    lock();
    unsafe {
        if (DEFAULT != 0) {
            u64 d = DEFAULT;
            object.retain(d);
            unlock();
            return d;
        }
    }
    unlock();
    return quasar_CFTimeZoneCopySystem();
}

public extern "C" void quasar_CFTimeZoneSetDefault(u64 z) {
    check(z, "CFTimeZoneSetDefault");
    object.retain(z);
    lock();
    u64 old = 0;
    unsafe {
        old = DEFAULT;
        DEFAULT = z;
    }
    unlock();
    if (old != 0) object.release(old);
}

public extern "C" u64 quasar_CFTimeZoneGetName(u64 z) {
    check(z, "CFTimeZoneGetName");
    return name_of(z);
}

public extern "C" u64 quasar_CFTimeZoneGetData(u64 z) {
    check(z, "CFTimeZoneGetData");
    u64 d = data_of(z);
    if (d == 0) {
        // Fixed and rule zones have no file: an empty data, kept with the zone.
        d = cfdata.quasar_CFDataCreate(0, 0, 0);
        base.store64(z + 24, d);
    }
    return d;
}

public extern "C" f64 quasar_CFTimeZoneGetSecondsFromGMT(u64 z, f64 at) {
    check(z, "CFTimeZoneGetSecondsFromGMT");
    return f64(offset_at(z, at));
}

public extern "C" u64 quasar_CFTimeZoneCopyAbbreviation(u64 z, f64 at) {
    check(z, "CFTimeZoneCopyAbbreviation");
    return abbreviation(z, civil.unix_floor(at));
}

public extern "C" bool quasar_CFTimeZoneIsDaylightSavingTime(u64 z, f64 at) {
    check(z, "CFTimeZoneIsDaylightSavingTime");
    return local_at(z, civil.unix_floor(at)).dst;
}

public extern "C" f64 quasar_CFTimeZoneGetDaylightSavingTimeOffset(u64 z, f64 at) {
    check(z, "CFTimeZoneGetDaylightSavingTimeOffset");
    return f64(dst_amount(z, civil.unix_floor(at)));
}

// The next transition after at, or 0.0 when there is none (as documented).
public extern "C" f64 quasar_CFTimeZoneGetNextDaylightSavingTimeTransition(u64 z, f64 at) {
    check(z, "CFTimeZoneGetNextDaylightSavingTimeTransition");
    if (next_transition(z, civil.unix_floor(at)) is some(t)) return f64(t - civil.SINCE_1970);
    return 0.0;
}

// The canonical names of tzdata.zi ("Z" lines), sorted (+1 array).
public extern "C" u64 quasar_CFTimeZoneCopyKnownNames() {
    u64 a = array.make(object.array_callbacks(), true);
    u64 d = 0;
    unsafe { d = read_file(ptr_cast::<const c_char*>("/usr/share/zoneinfo/tzdata.zi\0".as_ptr())); }
    if (d == 0) return a;
    u64 p = cfdata.bytes(d);
    u64 n = u64(cfdata.length(d));
    u64 i = 0;
    while (i < n) {
        u64 e = i;
        while (e < n && base.load8(p + e) != u8('\n')) e++;
        if (e > i + 2 && base.load8(p + i) == u8('Z') && base.load8(p + i + 1) == u8(' ')) {
            u64 s = i + 2;
            u64 k = s;
            while (k < e && base.load8(p + k) != u8(' ')) k++;
            u64 name = string.from_ascii(p + s, usize(k - s));
            array.append(a, name);
            object.release(name);
        }
        i = e + 1;
    }
    object.release(d);
    sort_strings(a);
    return a;
}

// Sorts an array of strings in place (insertion sort; tzdata has about
// 400 canonical names).
void sort_strings(u64 a) {
    i64 n = array.count(a);
    u64 it = array.items(a);
    for (i64 i = 1; i < n; i++) {
        u64 v = base.load64(it + u64(i) * 8);
        i64 j = i - 1;
        while (j >= 0 && string.quasar_CFStringCompare(base.load64(it + u64(j) * 8), v, 0) > 0) {
            base.store64(it + u64(j + 1) * 8, base.load64(it + u64(j) * 8));
            j--;
        }
        base.store64(it + u64(j + 1) * 8, v);
    }
}

public extern "C" void quasar_cf_timezone_finalize(u64 z) {
    if (name_of(z) != 0) object.release(name_of(z));
    if (data_of(z) != 0) object.release(data_of(z));
    base.mem_free(times(z));
    base.mem_free(idxs(z));
    base.mem_free(types(z));
    base.mem_free(chars(z));
    free_rule(rule_of(z));
}
public extern "C" bool quasar_cf_timezone_equal_op(u64 a, u64 b) {
    if (!object.equal(name_of(a), name_of(b))) return false;
    u64 da = data_of(a);
    u64 db = data_of(b);
    if (da == 0 || db == 0) return da == db || (ntimes(a) == ntimes(b) && ntypes(a) == ntypes(b) && type_off(a, 0) == type_off(b, 0));
    return object.equal(da, db);
}
public extern "C" u64 quasar_cf_timezone_hash_op(u64 z) { return string.hash(name_of(z)); }

// "Europe/Berlin (CET) offset 3600", with " (Daylight)" in daylight time
// (NSTimeZone's form; OW-1: unconfirmed).
public u64 describe(u64 z, f64 at) {
    buf.Buf b = buf.make();
    string.utf8(name_of(z), &mut b);
    buf.text(&mut b, " (");
    i64 t = civil.unix_floor(at);
    u64 ab = abbreviation(z, t);
    string.utf8(ab, &mut b);
    object.release(ab);
    buf.text(&mut b, ") offset ");
    Local l = local_at(z, t);
    buf.signed(&mut b, l.offset);
    if (l.dst) buf.text(&mut b, " (Daylight)");
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return s;
}
public extern "C" u64 quasar_cf_timezone_describe_op(u64 z) { return describe(z, civil_now()); }

f64 civil_now() { return object.quasar_CFAbsoluteTimeGetCurrent(); }

public void init() {
    base.register(TYPE, "CFTimeZone", base.fn_addr(quasar_cf_timezone_finalize), base.fn_addr(quasar_cf_timezone_equal_op),
                  base.fn_addr(quasar_cf_timezone_hash_op), base.fn_addr(quasar_cf_timezone_describe_op));
}

// ---- exports ---------------------------------------------------------------------------------

public constexpr u32 COUNT = 17;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFTimeZoneGetTypeID";
        case 1: return "_CFTimeZoneCreateWithName";
        case 2: return "_CFTimeZoneCreate";
        case 3: return "_CFTimeZoneCreateWithTimeIntervalFromGMT";
        case 4: return "_CFTimeZoneCopySystem";
        case 5: return "_CFTimeZoneResetSystem";
        case 6: return "_CFTimeZoneCopyDefault";
        case 7: return "_CFTimeZoneSetDefault";
        case 8: return "_CFTimeZoneGetName";
        case 9: return "_CFTimeZoneGetData";
        case 10: return "_CFTimeZoneGetSecondsFromGMT";
        case 11: return "_CFTimeZoneCopyAbbreviation";
        case 12: return "_CFTimeZoneIsDaylightSavingTime";
        case 13: return "_CFTimeZoneGetDaylightSavingTimeOffset";
        case 14: return "_CFTimeZoneGetNextDaylightSavingTimeTransition";
        case 15: return "_CFTimeZoneCopyKnownNames";
        case 16: return "_kCFTimeZoneSystemTimeZoneDidChangeNotification";
        default: return "";
    }
}

static u64 DID_CHANGE = 0;

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFTimeZoneGetTypeID);
        case 1: return base.fn_addr(quasar_CFTimeZoneCreateWithName);
        case 2: return base.fn_addr(quasar_CFTimeZoneCreate);
        case 3: return base.fn_addr(quasar_CFTimeZoneCreateWithTimeIntervalFromGMT);
        case 4: return base.fn_addr(quasar_CFTimeZoneCopySystem);
        case 5: return base.fn_addr(quasar_CFTimeZoneResetSystem);
        case 6: return base.fn_addr(quasar_CFTimeZoneCopyDefault);
        case 7: return base.fn_addr(quasar_CFTimeZoneSetDefault);
        case 8: return base.fn_addr(quasar_CFTimeZoneGetName);
        case 9: return base.fn_addr(quasar_CFTimeZoneGetData);
        case 10: return base.fn_addr(quasar_CFTimeZoneGetSecondsFromGMT);
        case 11: return base.fn_addr(quasar_CFTimeZoneCopyAbbreviation);
        case 12: return base.fn_addr(quasar_CFTimeZoneIsDaylightSavingTime);
        case 13: return base.fn_addr(quasar_CFTimeZoneGetDaylightSavingTimeOffset);
        case 14: return base.fn_addr(quasar_CFTimeZoneGetNextDaylightSavingTimeTransition);
        case 15: return base.fn_addr(quasar_CFTimeZoneCopyKnownNames);
        case 16:
            unsafe {
                if (DID_CHANGE == 0) {
                    u64 s = string.from_str("kCFTimeZoneSystemTimeZoneDidChangeNotification");
                    base.store32(s + 12, 0xffffffff);
                    DID_CHANGE = s;
                }
                return u64(addr(&DID_CHANGE));
            }
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
