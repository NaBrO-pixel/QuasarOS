// emulator.objc.fprocess: NSProcessInfo (docs/FOUNDATION.md F2d, FD-9),
// after Apple's documentation of NSProcessInfo.
//
// - One shared object (+processInfo), never freed. arguments are the guest's argv
//   (UTF-8, or ISO Latin-1 for bytes that are not), environment the live
//   environment ("NAME=value" entries; entries without "=" or not text are
//   left out), each made when asked.
// - The macOS version is the configuration's macos.version (default 11.6,
//   the same as sysctl kern.osproductversion); operatingSystemVersionString
//   is "Version 11.6 (Quasar)" so logs show where a program ran.
// - processorCount and activeProcessorCount are the host's online CPUs,
//   physicalMemory its memory, systemUptime the time since boot
//   (CLOCK_BOOTTIME). thermalState is nominal, low power mode is off.
// - globallyUniqueString: a random UUID, the process identifier and a
//   counter, "UUID-PID-COUNTER" (hexadecimal); unique within the machine.
@mode(controlled) module emulator.objc.fprocess;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.uuid;
import emulator.core.text;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.runtime.sysinfo;

extern "C" {
    i32 getpid();
    i32 clock_gettime(i32 clock, i64* ts);
}

// isa, +8 process name (a CFString, or 0 until first asked).
constexpr u32 SIZE = 16;
static u64 SHARED = 0;
static u64 COUNTER = 0;
static u64 NAME_LOCK = 0;

// Guards the name at +8 (first lookup and setProcessName:).
void lock() {
    unsafe {
        while (atomic_cas::<u64>(&mut NAME_LOCK, 0, 1, seq_cst, seq_cst) != 0) {}
    }
}
void unlock() {
    unsafe { atomic_store::<u64>(&mut NAME_LOCK, 0, seq_cst); }
}

u64 shared() {
    unsafe {
        u64 cur = atomic_load::<u64>(&SHARED, seq_cst);
        if (cur != 0) return cur;
        u64 o = nsobject.create(fbase.cls(fbase.NSPROCESSINFO), 0);
        classes.wr(o + 8, 0);
        if (atomic_cas::<u64>(&mut SHARED, 0, o, seq_cst, seq_cst) == 0) return o;
        nsobject.dispose(o);
        return atomic_load::<u64>(&SHARED, seq_cst);
    }
}

// A C string at p as a CFString (+1): UTF-8, else ISO Latin-1.
u64 text_at(u64 p, usize n) {
    u64 s = string.from_bytes(p, n, string.ENC_UTF8);
    if (s == 0) s = string.from_bytes(p, n, string.ENC_LATIN1);
    return s;
}
usize c_len(u64 p) {
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    return n;
}

extern "C" u64 quasar_NSProcessInfo_processInfo(u64 c, u64 cmd) { return shared(); }

extern "C" u64 quasar_NSProcessInfo_arguments(u64 o, u64 cmd) {
    u64 a = array.make(object.array_callbacks(), true);
    u64 v = sysinfo.argv();
    for (i32 i = 0; i < sysinfo.argc() && v != 0; i++) {
        u64 p = base.load64(v + u64(i) * 8);
        if (p == 0) break;
        u64 s = text_at(p, c_len(p));
        array.append(a, s);
        object.release(s);
    }
    return fbase.ar(a);
}

extern "C" u64 quasar_NSProcessInfo_environment(u64 o, u64 cmd) {
    u64 d = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    u64 env = sysinfo.environment();
    if (env != 0) {
        for (u64 i = 0; true; i++) {
            u64 p = base.load64(env + i * 8);
            if (p == 0) break;
            usize n = c_len(p);
            usize eq = n;
            for (usize k = 0; k < n; k++) {
                if (base.load8(p + u64(k)) == u8('=')) {
                    eq = k;
                    break;
                }
            }
            if (eq == n || eq == 0) continue;
            u64 key = string.from_bytes(p, eq, string.ENC_UTF8);
            u64 val = string.from_bytes(p + u64(eq) + 1, n - eq - 1, string.ENC_UTF8);
            if (key != 0 && val != 0 && dictionary.find(d, key) < 0) dictionary.add(d, key, val);
            if (key != 0) object.release(key);
            if (val != 0) object.release(val);
        }
    }
    return fbase.ar(d);
}

extern "C" u64 quasar_NSProcessInfo_processName(u64 o, u64 cmd) {
    u64 n = classes.rd(o + 8);
    if (n != 0) return n;
    u64 p = sysinfo.progname();
    u64 s = p != 0 ? text_at(p, c_len(p)) : string.from_str("");
    lock();
    u64 cur = classes.rd(o + 8);
    if (cur == 0) classes.wr(o + 8, s);
    unlock();
    if (cur != 0) {
        object.release(s);
        return cur;
    }
    return s;
}
// Changes the name NSProcessInfo reports (not the process's own name).
extern "C" void quasar_NSProcessInfo_setProcessName(u64 o, u64 cmd, u64 s) {
    if (s == 0 || !string.is_string(s)) fbase.raise(fbase.INVALID_ARGUMENT, "*** -[NSProcessInfo setProcessName:]: the name is not a string");
    u64 copy = string.quasar_CFStringCreateCopy(0, s);
    lock();
    u64 old = classes.rd(o + 8);
    classes.wr(o + 8, copy);
    unlock();
    if (old != 0) object.release(old);
}
extern "C" i32 quasar_NSProcessInfo_processIdentifier(u64 o, u64 cmd) {
    unsafe { return getpid(); }
}
@overflow(wrap) extern "C" u64 quasar_NSProcessInfo_globallyUniqueString(u64 o, u64 cmd) {
    u64 u = uuid.quasar_CFUUIDCreate(0);
    u64 us = uuid.quasar_CFUUIDCreateString(0, u);
    object.release(u);
    buf.Buf b = buf.make();
    string.utf8(us, &mut b);
    object.release(us);
    buf.byte(&mut b, u8('-'));
    i32 pid = 0;
    unsafe { pid = getpid(); }
    buf.hex(&mut b, u64(pid));
    buf.byte(&mut b, u8('-'));
    u64 n = 0;
    unsafe { n = atomic_fetch_add::<u64>(&mut COUNTER, 1, seq_cst); }
    buf.hex(&mut b, n);
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return fbase.ar(s);
}
extern "C" u64 quasar_NSProcessInfo_hostName(u64 o, u64 cmd) {
    text.Fixed h = text.Fixed.empty();
    sysinfo.hostname(&mut h);
    return fbase.ar(string.from_str(h.as_str()));
}
// NSMACHOperatingSystem.
extern "C" u64 quasar_NSProcessInfo_operatingSystem(u64 o, u64 cmd) { return 5; }
extern "C" u64 quasar_NSProcessInfo_operatingSystemName(u64 o, u64 cmd) { return fbase.ar(string.from_str("NSMACHOperatingSystem")); }
extern "C" u64 quasar_NSProcessInfo_versionString(u64 o, u64 cmd) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "Version ");
    buf.text(&mut b, sysinfo.PRODUCT_VERSION());
    buf.text(&mut b, " (Quasar)");
    u64 s = string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return fbase.ar(s);
}

// NSOperatingSystemVersion: three NSIntegers, returned in memory
// (objc_msgSend_stret) and passed in memory.
public struct OsVersion {
    public i64 major;
    public i64 minor;
    public i64 patch;
}
extern "C" void quasar_NSProcessInfo_operatingSystemVersion(u64 out, u64 o, u64 cmd) {
    sysinfo.OsVersion v = sysinfo.product_numbers();
    base.store64(out, bitcast::<u64>(v.major));
    base.store64(out + 8, bitcast::<u64>(v.minor));
    base.store64(out + 16, bitcast::<u64>(v.patch));
}
extern "C" u8 quasar_NSProcessInfo_isAtLeast(u64 o, u64 cmd, OsVersion want) {
    sysinfo.OsVersion v = sysinfo.product_numbers();
    if (v.major != want.major) return v.major > want.major ? 1 : 0;
    if (v.minor != want.minor) return v.minor > want.minor ? 1 : 0;
    return v.patch >= want.patch ? 1 : 0;
}
extern "C" u64 quasar_NSProcessInfo_processorCount(u64 o, u64 cmd) { return sysinfo.cpu_count(); }
extern "C" u64 quasar_NSProcessInfo_physicalMemory(u64 o, u64 cmd) { return sysinfo.memory_bytes(); }
extern "C" f64 quasar_NSProcessInfo_systemUptime(u64 o, u64 cmd) {
    i64[2] ts = {0, 0};
    unsafe { i32 r = clock_gettime(7, &mut ts[0]); }   // CLOCK_BOOTTIME
    return f64(ts[0]) + f64(ts[1]) / 1000000000.0;
}
extern "C" i64 quasar_NSProcessInfo_thermalState(u64 o, u64 cmd) { return 0; }
extern "C" u8 quasar_NSProcessInfo_no(u64 o, u64 cmd) { return 0; }

public void install() {
    u64 root = nsobject.class_object();
    u64 pc = fbase.define("NSProcessInfo", root, 0, SIZE);
    fbase.set_cls(fbase.NSPROCESSINFO, pc);
    fbase.cm(pc, "processInfo", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_processInfo));
    fbase.im(pc, "arguments", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_arguments));
    fbase.im(pc, "environment", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_environment));
    fbase.im(pc, "processName", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_processName));
    fbase.im(pc, "setProcessName:", "v24@0:8@16", base.fn_addr(quasar_NSProcessInfo_setProcessName));
    fbase.im(pc, "processIdentifier", "i16@0:8", base.fn_addr(quasar_NSProcessInfo_processIdentifier));
    fbase.im(pc, "globallyUniqueString", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_globallyUniqueString));
    fbase.im(pc, "hostName", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_hostName));
    fbase.im(pc, "operatingSystem", "Q16@0:8", base.fn_addr(quasar_NSProcessInfo_operatingSystem));
    fbase.im(pc, "operatingSystemName", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_operatingSystemName));
    fbase.im(pc, "operatingSystemVersionString", "@16@0:8", base.fn_addr(quasar_NSProcessInfo_versionString));
    fbase.im(pc, "operatingSystemVersion", "{NSOperatingSystemVersion=qqq}16@0:8", base.fn_addr(quasar_NSProcessInfo_operatingSystemVersion));
    fbase.im(pc, "isOperatingSystemAtLeastVersion:", "c40@0:8{NSOperatingSystemVersion=qqq}16", base.fn_addr(quasar_NSProcessInfo_isAtLeast));
    fbase.im(pc, "processorCount", "Q16@0:8", base.fn_addr(quasar_NSProcessInfo_processorCount));
    fbase.im(pc, "activeProcessorCount", "Q16@0:8", base.fn_addr(quasar_NSProcessInfo_processorCount));
    fbase.im(pc, "physicalMemory", "Q16@0:8", base.fn_addr(quasar_NSProcessInfo_physicalMemory));
    fbase.im(pc, "systemUptime", "d16@0:8", base.fn_addr(quasar_NSProcessInfo_systemUptime));
    fbase.im(pc, "thermalState", "q16@0:8", base.fn_addr(quasar_NSProcessInfo_thermalState));
    fbase.im(pc, "isLowPowerModeEnabled", "c16@0:8", base.fn_addr(quasar_NSProcessInfo_no));
    fbase.im(pc, "isMacCatalystApp", "c16@0:8", base.fn_addr(quasar_NSProcessInfo_no));
    fbase.im(pc, "isiOSAppOnMac", "c16@0:8", base.fn_addr(quasar_NSProcessInfo_no));
}
