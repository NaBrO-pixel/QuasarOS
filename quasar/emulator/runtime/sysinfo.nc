// emulator.runtime.sysinfo: process and system information a Darwin
// program asks libSystem for: uname, a subset of sysctl, the _NSGet*
// accessors, getprogname and issetugid (docs/RUNTIME.md §5).
//
// The system identifies itself as Darwin 20.6.0 on x86_64 (macOS 11),
// the oldest release whose x86_64 binaries Quasar targets; the host's
// name, CPU count, memory and page size are reported as they are.
@mode(controlled) module emulator.runtime.sysinfo;
import core.ffi;
import emulator.core.text;
import emulator.runtime.convert;
import emulator.runtime.darwin;
import emulator.runtime.libc;

extern "C" {
    c_int gethostname(c_char* name, usize len);
    i64 sysconf(c_int name);
    u64 getauxval(u64 type);
    c_void* dlsym(c_void* handle, const c_char* name);
}

public str<'static> SYSNAME() { return "Darwin"; }
public str<'static> RELEASE() { return "20.6.0"; }
// The macOS version programs see (kern.osproductversion, NSProcessInfo):
// "11.6" unless the configuration's macos.version sets another
// (docs/FOUNDATION.md FD-9; the CLI checks the form).
static u8[16] PRODUCT = {'1', '1', '.', '6', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
static usize PRODUCT_LEN = 4;
public void set_product_version(str v) {
    if (v.len == 0 || v.len > 15) return;
    unsafe {
        for (usize i = 0; i < v.len; i++) PRODUCT[i] = v[i];
        PRODUCT[v.len] = 0;
        PRODUCT_LEN = v.len;
    }
}
public str<'static> PRODUCT_VERSION() { unsafe { str<'static> s = &PRODUCT; return s.sub(0, PRODUCT_LEN); } }
// The version's three numbers (a missing patch is 0).
public struct OsVersion {
    public i64 major;
    public i64 minor;
    public i64 patch;
}
public OsVersion product_numbers() {
    str<'static> v = PRODUCT_VERSION();
    i64[3] n = {0, 0, 0};
    usize k = 0;
    for (usize i = 0; i < v.len; i++) {
        if (v[i] == '.') {
            if (k < 2) k++;
        } else {
            n[k] = n[k] * 10 + i64(v[i] - '0');
        }
    }
    return OsVersion{.major = n[0], .minor = n[1], .patch = n[2]};
}
public str<'static> VERSION() { return "Darwin Kernel Version 20.6.0 (Quasar compatibility runtime)"; }
public str<'static> MACHINE() { return "x86_64"; }

// ---- process state (set by loader.launch before any guest code runs) ----------------

static i32 ARGC = 0;
static u64 ARGV = 0;
static u64 PROGNAME = 0;      // a C string pointer, as getprogname returns it
static u8[1024] EXE_PATH = {};
static usize EXE_LEN = 0;

// Records the guest's arguments and the path of its executable.
public void set_process(i32 argc, u64 argv, str exe) {
    unsafe {
        ARGC = argc;
        ARGV = argv;
        usize n = exe.len < 1023 ? exe.len : 1023;
        for (usize i = 0; i < n; i++) EXE_PATH[i] = exe[i];
        EXE_PATH[n] = 0;
        EXE_LEN = n;
        PROGNAME = 0;
        if (argc > 0 && argv != 0) PROGNAME = basename_of(*ptr_from_addr::<u64>(usize(argv)));
    }
}

// The guest's argument count and vector (as _NSGetArgc/_NSGetArgv give).
public i32 argc() { unsafe { return ARGC; } }
public u64 argv() { unsafe { return ARGV; } }
// The live environment vector (glibc's environ).
public u64 environment() {
    u64 p = quasar_NSGetEnviron();
    if (p == 0) return 0;
    unsafe { return *ptr_from_addr::<u64>(usize(p)); }
}
public u64 memory_bytes() { return memory(); }
public u64 cpu_count() { return cpus(); }

public str<'static> exe_path() { unsafe { str<'static> s = &EXE_PATH; return s.sub(0, EXE_LEN); } }

// The address just after the last '/' of the C string at p.
u64 basename_of(u64 p) {
    if (p == 0) return 0;
    u64 last = p;
    u64 i = p;
    unsafe {
        while (*ptr_from_addr::<u8>(usize(i)) != 0) {
            if (*ptr_from_addr::<u8>(usize(i)) == u8('/')) last = i + 1;
            i++;
        }
    }
    return last;
}

extern "C" u64 quasar_NSGetArgc() { unsafe { return u64(addr(&mut ARGC)); } }
extern "C" u64 quasar_NSGetArgv() { unsafe { return u64(addr(&mut ARGV)); } }
extern "C" u64 quasar_NSGetProgname() { unsafe { return u64(addr(&mut PROGNAME)); } }
// The live environment: glibc's environ, so setenv and putenv show up.
extern "C" u64 quasar_NSGetEnviron() {
    u8[8] name = {'e', 'n', 'v', 'i', 'r', 'o', 'n', 0};
    unsafe { return u64(addr(dlsym(null, ptr_cast::<const c_char*>(&name[0])))); }
}
extern "C" c_int quasar_NSGetExecutablePath(u8* buf, u32* size) {
    if (size == null) return -1;
    unsafe {
        u32 have = *size;
        if (buf == null || u64(have) < u64(EXE_LEN) + 1) {
            *size = u32(EXE_LEN + 1);
            return -1;
        }
        slice<u8> out = libc.bytes_at(u64(addr(buf)), EXE_LEN + 1);
        for (usize i = 0; i <= EXE_LEN; i++) out[i] = EXE_PATH[i];
    }
    return 0;
}
extern "C" u64 quasar_getprogname() { unsafe { return PROGNAME; } }
public u64 progname() { unsafe { return PROGNAME; } }
extern "C" void quasar_setprogname(u64 name) { unsafe { PROGNAME = basename_of(name); } }
public extern "C" c_int quasar_issetugid() {
    u64 secure = 0;
    unsafe { secure = getauxval(23); }   // AT_SECURE
    return secure != 0 ? 1 : 0;
}

// ---- uname ----------------------------------------------------------------------------

// The host's name, cut to fit (empty if it cannot be read).
public void hostname(text.Fixed& out) {
    u8[256] buf = {};
    unsafe {
        if (gethostname(ptr_cast::<c_char*>(&mut buf[0]), 255) != 0) return;
    }
    usize n = 0;
    while (n < 255 && buf[n] != 0) n++;
    str s = &buf;
    bool fits = out->set(s.sub(0, n));
}

// Darwin struct utsname: five char[256] fields.
extern "C" c_int quasar_uname(u8* u) {
    if (u == null) return c_int(libc.fail(darwin.EFAULT));
    slice<u8> b = libc.bytes_at(u64(addr(u)), convert.UTSNAME_SIZE);
    text.Fixed host = text.Fixed.empty();
    hostname(&mut host);
    convert.utsname_field(b, 0, SYSNAME());
    convert.utsname_field(b, 1, host.as_str());
    convert.utsname_field(b, 2, RELEASE());
    convert.utsname_field(b, 3, VERSION());
    convert.utsname_field(b, 4, MACHINE());
    return 0;
}

// ---- sysctl ---------------------------------------------------------------------------

public constexpr i32 CTL_KERN = 1;
public constexpr i32 CTL_HW = 6;
public constexpr i32 KERN_OSTYPE = 1;
public constexpr i32 KERN_OSRELEASE = 2;
public constexpr i32 KERN_HOSTNAME = 10;
public constexpr i32 HW_MACHINE = 1;
public constexpr i32 HW_NCPU = 3;
public constexpr i32 HW_BYTEORDER = 4;
public constexpr i32 HW_PAGESIZE = 7;
public constexpr i32 HW_MEMSIZE = 24;

// A sysctl value: an integer of `size` bytes (4 or 8), or a string.
// Strings are at most 255 bytes (a host name's limit).
public constexpr usize TEXT_MAX = 255;
public struct Value {
    bool is_text;
    u64 number;
    u32 size;
    u8[256] bytes;
    usize len;
}

impl Value {
    public str text(const Self& self) {
        str all = &self->bytes;
        return all.sub(0, self->len);
    }
}

Value int_value(u64 v, u32 size) {
    return Value{.is_text = false, .number = v, .size = size, .bytes = {}, .len = 0};
}

Value text_value(str v) {
    Value r = Value{.is_text = true, .number = 0, .size = 0, .bytes = {}, .len = 0};
    usize n = v.len < TEXT_MAX ? v.len : TEXT_MAX;
    for (usize i = 0; i < n; i++) r.bytes[i] = v[i];
    r.len = n;
    return r;
}

u64 cpus() {
    i64 n = 0;
    unsafe { n = sysconf(84); }   // _SC_NPROCESSORS_ONLN
    return n > 0 ? u64(n) : 1;
}

u64 page_size() {
    i64 n = 0;
    unsafe { n = sysconf(30); }   // _SC_PAGESIZE
    return n > 0 ? u64(n) : 4096;
}

u64 memory() {
    i64 n = 0;
    unsafe { n = sysconf(85); }   // _SC_PHYS_PAGES
    return n > 0 ? u64(n) * page_size() : 0;
}

// The value of a sysctl name, if Quasar provides it.
public optional<Value> by_name(str n) {
    if (text.equals(n, "kern.ostype")) return some(text_value(SYSNAME()));
    if (text.equals(n, "kern.osrelease")) return some(text_value(RELEASE()));
    if (text.equals(n, "kern.osproductversion")) return some(text_value(PRODUCT_VERSION()));
    if (text.equals(n, "kern.version")) return some(text_value(VERSION()));
    if (text.equals(n, "kern.hostname")) {
        text.Fixed h = text.Fixed.empty();
        hostname(&mut h);
        return some(text_value(h.as_str()));
    }
    if (text.equals(n, "hw.machine")) return some(text_value(MACHINE()));
    if (text.equals(n, "hw.ncpu") || text.equals(n, "hw.logicalcpu") || text.equals(n, "hw.physicalcpu")
        || text.equals(n, "hw.activecpu") || text.equals(n, "hw.logicalcpu_max") || text.equals(n, "hw.physicalcpu_max")) {
        return some(int_value(cpus(), 4));
    }
    if (text.equals(n, "hw.byteorder")) return some(int_value(1234, 4));
    if (text.equals(n, "hw.pagesize")) return some(int_value(page_size(), 8));
    if (text.equals(n, "hw.memsize")) return some(int_value(memory(), 8));
    return none;
}

// The name of a two-level MIB, if Quasar provides it.
public optional<str<'static>> mib_name(i32 top, i32 second) {
    if (top == CTL_KERN) {
        if (second == KERN_OSTYPE) return some("kern.ostype");
        if (second == KERN_OSRELEASE) return some("kern.osrelease");
        if (second == KERN_HOSTNAME) return some("kern.hostname");
    }
    if (top == CTL_HW) {
        if (second == HW_MACHINE) return some("hw.machine");
        if (second == HW_NCPU) return some("hw.ncpu");
        if (second == HW_BYTEORDER) return some("hw.byteorder");
        if (second == HW_PAGESIZE) return some("hw.pagesize");
        if (second == HW_MEMSIZE) return some("hw.memsize");
    }
    return none;
}

// sysctl's result rules: with oldp NULL, the size is reported; a buffer too
// small fails with ENOMEM (after a partial copy, as Darwin does for strings);
// setting a value fails with EPERM. Integers also fit in a 4- or 8-byte
// buffer, whichever the caller gives.
public i32 answer(const Value& v, u64 oldp, u64 oldlenp, u64 newp) {
    if (newp != 0) return darwin.EPERM;
    if (oldlenp == 0) return oldp == 0 ? 0 : darwin.EFAULT;
    slice<u8> lenb = libc.bytes_at(oldlenp, 8);
    u64 have = convert.get(lenb, 0, 8);
    str sv = v->text();
    u64 need = v->is_text ? u64(sv.len) + 1 : u64(v->size);
    if (oldp == 0) {
        convert.set(lenb, 0, 8, need);
        return 0;
    }
    if (!v->is_text) {
        u64 n = have >= u64(v->size) ? u64(v->size) : (have == 4 || have == 8 ? have : 0);
        if (n == 0 || (n == 4 && v->number > 0xffffffff)) return darwin.ENOMEM;
        convert.set(libc.bytes_at(oldp, usize(n)), 0, usize(n), v->number);
        convert.set(lenb, 0, 8, n);
        return 0;
    }
    slice<u8> out = libc.bytes_at(oldp, usize(have));
    u64 n = have < need ? have : need;
    for (u64 i = 0; i < n; i++) out[usize(i)] = i < u64(sv.len) ? sv[usize(i)] : 0;
    convert.set(lenb, 0, 8, n);
    return have < need ? darwin.ENOMEM : 0;
}

public extern "C" c_int quasar_sysctl(i32* name, u32 namelen, u64 oldp, u64 oldlenp, u64 newp, usize newlen) {
    if (name == null || namelen < 2) return c_int(libc.fail(darwin.EINVAL));
    i32 top = 0;
    i32 second = 0;
    unsafe {
        top = *name;
        second = *ptr_from_addr::<i32>(addr(name) + 4);
    }
    if (namelen == 2) {
        if (mib_name(top, second) is some(n)) {
            if (by_name(n) is some(v)) {
                i32 e = answer(&v, oldp, oldlenp, newp);
                return e == 0 ? 0 : c_int(libc.fail(e));
            }
        }
    }
    return c_int(libc.fail(darwin.ENOENT));
}

extern "C" c_int quasar_sysctlbyname(const c_char* name, u64 oldp, u64 oldlenp, u64 newp, usize newlen) {
    if (name == null) return c_int(libc.fail(darwin.EFAULT));
    str n = "";
    unsafe { n = ffi.to_str(name); }
    if (by_name(n) is some(v)) {
        i32 e = answer(&v, oldp, oldlenp, newp);
        return e == 0 ? 0 : c_int(libc.fail(e));
    }
    return c_int(libc.fail(darwin.ENOENT));
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "__NSGetArgc")) return some(libc.fn_addr(quasar_NSGetArgc));
    if (text.equals(n, "__NSGetArgv")) return some(libc.fn_addr(quasar_NSGetArgv));
    if (text.equals(n, "__NSGetEnviron")) return some(libc.fn_addr(quasar_NSGetEnviron));
    if (text.equals(n, "__NSGetProgname")) return some(libc.fn_addr(quasar_NSGetProgname));
    if (text.equals(n, "__NSGetExecutablePath")) return some(libc.fn_addr(quasar_NSGetExecutablePath));
    if (text.equals(n, "_getprogname")) return some(libc.fn_addr(quasar_getprogname));
    if (text.equals(n, "_setprogname")) return some(libc.fn_addr(quasar_setprogname));
    if (text.equals(n, "_issetugid")) return some(libc.fn_addr(quasar_issetugid));
    if (text.equals(n, "_uname")) return some(libc.fn_addr(quasar_uname));
    if (text.equals(n, "_sysctl")) return some(libc.fn_addr(quasar_sysctl));
    if (text.equals(n, "_sysctlbyname")) return some(libc.fn_addr(quasar_sysctlbyname));
    return none;
}
