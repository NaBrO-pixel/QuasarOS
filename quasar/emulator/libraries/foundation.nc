// emulator.libraries.foundation: Foundation's C functions
// (docs/FRAMEWORKS.md §5).
//
// Foundation is an Objective-C framework; Quasar has no Objective-C
// runtime yet, so only its plain C functions are provided. NSString and
// NSArray values are CoreFoundation strings and arrays (toll-free
// bridging), which C code handles with the CF functions.
//
// Functions that return an object they do not create (Foundation's
// autoreleased results: NSHomeDirectory, NSTemporaryDirectory, NSUserName,
// NSFullUserName, NSSearchPathForDirectoriesInDomains) return objects
// that live as long as the process: there is no autorelease pool without
// the Objective-C runtime. Each distinct result is made once and kept.
@mode(controlled) module emulator.libraries.foundation;
import core.ffi;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.format;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.runtime.sysinfo;

extern "C" {
    c_int getpid();
    c_int gettid();
    c_int gettimeofday(u64* tv, c_void* tz);
    c_void* localtime_r(const i64* t, u8* tm);
    c_char* getenv(const c_char* name);
    u32 getuid();
    c_void* getpwuid(u32 uid);
    i64 sysconf(c_int name);
    c_int write(c_int fd, const u8* buf, usize n);
}

// ---- NSLog ------------------------------------------------------------------------------

void two(buf.Buf& b, i32 v) {
    buf.byte(b, u8(i32('0') + v / 10));
    buf.byte(b, u8(i32('0') + v % 10));
}

i32 tm_field(slice<u8> tm, usize at) {
    u32 v = u32(tm[at]) | (u32(tm[at + 1]) << 8) | (u32(tm[at + 2]) << 16) | (u32(tm[at + 3]) << 24);
    return base.int32(u64(v));
}

// "2026-12-13 10:15:42.123 prog[pid:tid] message\n" on standard error;
// the newline only when the message does not end with one.
// NSLog's prefix: the date and time, the process name, its pid and thread.
void log_prefix(buf.Buf& line) {
    u64[2] tv = {0, 0};
    u8[64] tm = {};
    unsafe {
        gettimeofday(&mut tv[0], null);
        i64 secs = base.int64(tv[0]);
        localtime_r(&secs, &mut tm[0]);
    }
    i32 year = tm_field(&mut tm, 20) + 1900;
    buf.signed(line, i64(year));
    buf.byte(line, '-');
    two(line, tm_field(&mut tm, 16) + 1);
    buf.byte(line, '-');
    two(line, tm_field(&mut tm, 12));
    buf.byte(line, ' ');
    two(line, tm_field(&mut tm, 8));
    buf.byte(line, ':');
    two(line, tm_field(&mut tm, 4));
    buf.byte(line, ':');
    two(line, tm_field(&mut tm, 0));
    buf.byte(line, '.');
    i32 ms = i32(tv[1] / 1000);
    buf.byte(line, u8(i32('0') + ms / 100));
    two(line, ms % 100);
    buf.byte(line, ' ');
    u64 name = 0;
    name = sysinfo.progname();
    if (name != 0) {
        unsafe { buf.text(line, ffi.to_str(ptr_from_addr::<c_char>(usize(name)))); }
    } else {
        buf.text(line, "quasar");
    }
    buf.byte(line, '[');
    unsafe {
        buf.signed(line, i64(getpid()));
        buf.byte(line, ':');
        buf.signed(line, i64(gettid()));
    }
    buf.text(line, "] ");
}
// Writes line to standard error with a newline, and releases it.
void log_finish(buf.Buf& line) {
    if (line->len == 0 || base.load8(line->p + u64(line->len - 1)) != '\n') buf.byte(line, '\n');
    unsafe { write(2, ptr_from_addr::<u8>(usize(line->p)), line->len); }
    buf.release(line);
}
// Logs the string s as NSLog(@"%@", s) does (AppKit's own messages).
public void log_string(u64 s) {
    buf.Buf line = buf.make();
    log_prefix(&mut line);
    if (s == 0) buf.text(&mut line, "(null)");
    else string.utf8(s, &mut line);
    log_finish(&mut line);
}
public extern "C" void quasar_NSLogv(u64 fmt, u64 va) {
    buf.Buf line = buf.make();
    log_prefix(&mut line);
    if (fmt == 0) {
        buf.text(&mut line, "(null)");
    } else {
        string.check(fmt, "NSLog");
        format.format(fmt, va, &mut line);
    }
    log_finish(&mut line);
}

// ---- the user's directories ----------------------------------------------------------------

static u64 HOME = 0;
static u64 TEMP = 0;
static u64 USER = 0;
static u64 FULL_USER = 0;

// A string that is never freed.
u64 keep(u64 s) {
    base.set_flags(s, base.flags(s) & ~base.HEAP);
    return s;
}

str<'static> env(str<'static> name_z) {
    unsafe {
        c_char* v = getenv(ptr_cast::<const c_char*>(name_z.as_ptr()));
        if (v == null) return "";
        return ffi.to_str(v);
    }
}

// The passwd entry's field at offset off (pw_name 0, pw_gecos 24, pw_dir 32).
str<'static> passwd_field(usize off) {
    unsafe {
        c_void* pw = getpwuid(getuid());
        if (pw == null) return "";
        u64 p = *ptr_from_addr::<u64>(addr(pw) + off);
        if (p == 0) return "";
        return ffi.to_str(ptr_from_addr::<c_char>(usize(p)));
    }
}

public str<'static> home_text() {
    str<'static> h = env("HOME\0");
    if (h.len > 0) return h;
    return passwd_field(32);
}

public extern "C" u64 quasar_NSHomeDirectory() {
    unsafe {
        if (HOME == 0) HOME = keep(string.from_str(home_text()));
        return HOME;
    }
}

public extern "C" u64 quasar_NSTemporaryDirectory() {
    unsafe {
        if (TEMP == 0) {
            str<'static> t = env("TMPDIR\0");
            u64 m = string.empty_mutable();
            string.append_str(m, t.len > 0 ? t : "/tmp/");
            if (string.at(m, string.length(m) - 1) != u16('/')) string.append_str(m, "/");
            TEMP = keep(string.from_units(string.chars(m), string.length(m)));
            object.release(m);
        }
        return TEMP;
    }
}

public extern "C" u64 quasar_NSUserName() {
    unsafe {
        if (USER == 0) {
            str<'static> u = passwd_field(0);
            if (u.len == 0) u = env("USER\0");
            USER = keep(string.from_str(u));
        }
        return USER;
    }
}

// The passwd comment (GECOS) field up to its first comma, else the user name.
public extern "C" u64 quasar_NSFullUserName() {
    unsafe {
        if (FULL_USER == 0) {
            str<'static> g = passwd_field(24);
            usize n = 0;
            while (n < g.len && g[n] != ',') n++;
            if (n == 0) {
                base.retain(quasar_NSUserName());
                FULL_USER = quasar_NSUserName();
            } else {
                FULL_USER = keep(string.from_str(g.sub(0, n)));
            }
        }
        return FULL_USER;
    }
}

// NSSearchPathDirectory values and the path under a domain's root.
str<'static> search_path(u64 dir) {
    if (dir == 1) return "Applications";
    if (dir == 4) return "Developer";
    if (dir == 5) return "Library";
    if (dir == 9) return "Documents";
    if (dir == 12) return "Desktop";
    if (dir == 13) return "Library/Caches";
    if (dir == 14) return "Library/Application Support";
    if (dir == 15) return "Downloads";
    if (dir == 17) return "Movies";
    if (dir == 18) return "Music";
    if (dir == 19) return "Pictures";
    return "";
}

// FD-4: the directory that stands for the user's ~/Library (the
// configuration's library, default <prefix>/Library), or empty for
// $HOME/Library. Set by the command line before the program starts.
static u8[4096] LIBRARY = {};
static usize LIBRARY_LEN = 0;
public void set_library(str p) {
    if (p.len >= 4096) return;
    unsafe {
        for (usize i = 0; i < p.len; i++) LIBRARY[i] = p[i];
        LIBRARY_LEN = p.len;
    }
}
public str<'static> library() { unsafe { str<'static> s = &LIBRARY; return s.sub(0, LIBRARY_LEN); } }

static u64[64] SEARCH_KEYS = {};
static u64[64] SEARCH_RESULTS = {};
static usize SEARCH_COUNT = 0;

// The macOS locations, without translating them to Linux conventions:
// user domain (1) under the home directory (or "~" when expandTilde is
// false), local domain (2) under "/", system domain (8) under "/System"
// for Library directories. Home folders exist only in the user domain.
public extern "C" u64 quasar_NSSearchPathForDirectoriesInDomains(u64 dir, u64 domains, u64 expand_tilde) {
    bool expand = base.boolean(expand_tilde);
    u64 key = (dir << 8) | ((domains & 0xf) << 1) | (expand ? 1 : 0);
    unsafe {
        for (usize i = 0; i < SEARCH_COUNT; i++) {
            if (SEARCH_KEYS[i] == key) return SEARCH_RESULTS[i];
        }
    }
    u64 a = array.make(object.array_callbacks(), false);
    str<'static> rel = search_path(dir);
    if (rel.len > 0) {
        bool home_only = dir == 9 || dir == 12 || dir == 15 || dir == 17 || dir == 18 || dir == 19;
        for (u64 bit = 1; bit <= 8; bit = bit * 2) {
            if ((domains & bit) == 0 || bit == 4) continue;
            if (bit != 1 && home_only) continue;
            if (bit == 8 && dir != 5 && dir != 13 && dir != 14) continue;
            u64 m = string.empty_mutable();
            bool in_library = bit == 1 && (dir == 5 || dir == 13 || dir == 14) && library().len > 0;
            if (in_library) {
                // Always absolute: "~/Library" would name the wrong place.
                string.append_str(m, library());
                string.append_str(m, rel.sub(7, rel.len));
            } else if (bit == 1) {
                string.append_str(m, expand ? home_text() : "~");
                string.append_str(m, "/");
            } else if (bit == 2) {
                string.append_str(m, "/");
            } else {
                string.append_str(m, "/System/");
            }
            if (!in_library) string.append_str(m, rel);
            u64 s = string.from_units(string.chars(m), string.length(m));
            array.append(a, s);
            object.release(s);
            object.release(m);
        }
    }
    keep(a);
    unsafe {
        if (SEARCH_COUNT < 64) {
            SEARCH_KEYS[SEARCH_COUNT] = key;
            SEARCH_RESULTS[SEARCH_COUNT] = a;
            SEARCH_COUNT++;
        }
    }
    return a;
}

// ---- ranges and memory ------------------------------------------------------------------

public extern "C" string.Range quasar_NSUnionRange(string.Range a, string.Range b) {
    u64 lo = u64(a.loc) < u64(b.loc) ? u64(a.loc) : u64(b.loc);
    u64 ae = u64(a.loc) + u64(a.len);
    u64 be = u64(b.loc) + u64(b.len);
    u64 hi = ae > be ? ae : be;
    return string.Range{.loc = base.int64(lo), .len = base.int64(hi - lo)};
}

public extern "C" string.Range quasar_NSIntersectionRange(string.Range a, string.Range b) {
    u64 ae = u64(a.loc) + u64(a.len);
    u64 be = u64(b.loc) + u64(b.len);
    if (ae < u64(b.loc) || be < u64(a.loc)) return string.Range{.loc = 0, .len = 0};
    u64 lo = u64(a.loc) > u64(b.loc) ? u64(a.loc) : u64(b.loc);
    u64 hi = ae < be ? ae : be;
    if (hi <= lo) return string.Range{.loc = 0, .len = 0};
    return string.Range{.loc = base.int64(lo), .len = base.int64(hi - lo)};
}

public extern "C" u64 quasar_NSPageSize() { return 4096; }
public extern "C" u64 quasar_NSLogPageSize() { return 12; }
public extern "C" u64 quasar_NSRoundUpToMultipleOfPageSize(u64 n) { return (n + 4095) & ~u64(4095); }
public extern "C" u64 quasar_NSRoundDownToMultipleOfPageSize(u64 n) { return n & ~u64(4095); }

public extern "C" u64 quasar_NSRealMemoryAvailable() {
    unsafe {
        i64 pages = sysconf(85);   // _SC_PHYS_PAGES
        i64 size = sysconf(30);    // _SC_PAGESIZE
        if (pages <= 0 || size <= 0) return 0;
        return u64(pages) * u64(size);
    }
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 13;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_NSLogv";
        case 1: return "_NSHomeDirectory";
        case 2: return "_NSTemporaryDirectory";
        case 3: return "_NSUserName";
        case 4: return "_NSFullUserName";
        case 5: return "_NSSearchPathForDirectoriesInDomains";
        case 6: return "_NSUnionRange";
        case 7: return "_NSIntersectionRange";
        case 8: return "_NSPageSize";
        case 9: return "_NSLogPageSize";
        case 10: return "_NSRoundUpToMultipleOfPageSize";
        case 11: return "_NSRoundDownToMultipleOfPageSize";
        case 12: return "_NSRealMemoryAvailable";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_NSLogv);
        case 1: return base.fn_addr(quasar_NSHomeDirectory);
        case 2: return base.fn_addr(quasar_NSTemporaryDirectory);
        case 3: return base.fn_addr(quasar_NSUserName);
        case 4: return base.fn_addr(quasar_NSFullUserName);
        case 5: return base.fn_addr(quasar_NSSearchPathForDirectoriesInDomains);
        case 6: return base.fn_addr(quasar_NSUnionRange);
        case 7: return base.fn_addr(quasar_NSIntersectionRange);
        case 8: return base.fn_addr(quasar_NSPageSize);
        case 9: return base.fn_addr(quasar_NSLogPageSize);
        case 10: return base.fn_addr(quasar_NSRoundUpToMultipleOfPageSize);
        case 11: return base.fn_addr(quasar_NSRoundDownToMultipleOfPageSize);
        case 12: return base.fn_addr(quasar_NSRealMemoryAvailable);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
