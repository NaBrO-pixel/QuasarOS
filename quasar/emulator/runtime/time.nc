// emulator.runtime.time: Darwin clocks and Mach time (docs/RUNTIME.md §4).
//
// struct timespec, timeval and tm have the same x86_64 layout on both
// systems, so time(), gettimeofday(), localtime() and friends bind to glibc
// directly (loader.libsystem). Only the clock ids differ, and Mach's
// absolute time has no glibc counterpart.
@mode(controlled) module emulator.runtime.time;
import emulator.core.text;
import emulator.runtime.darwin;
import emulator.runtime.libc;

extern "C" {
    c_int clock_gettime(c_int id, i64* ts);
    c_int clock_getres(c_int id, i64* ts);
}

constexpr c_int L_CLOCK_MONOTONIC_RAW = 4;

// Nanoseconds of a Linux clock, or 0 if it cannot be read.
public u64 now_ns(i32 linux_clock) {
    i64[2] ts = {0, 0};
    c_int r = 0;
    unsafe { r = clock_gettime(c_int(linux_clock), &mut ts[0]); }
    if (r != 0) return 0;
    return u64(ts[0]) * 1000000000 + u64(ts[1]);
}

extern "C" c_int quasar_clock_gettime(u32 id, i64* ts) {
    if (darwin.clock_to_linux(id) is some(l)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = clock_gettime(c_int(l), ts); }
        libc.leave(s);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

extern "C" c_int quasar_clock_getres(u32 id, i64* ts) {
    if (darwin.clock_to_linux(id) is some(l)) {
        i32 s = libc.enter();
        c_int r = 0;
        unsafe { r = clock_getres(c_int(l), ts); }
        libc.leave(s);
        return r;
    }
    return c_int(libc.fail(darwin.EINVAL));
}

// Darwin: nanoseconds of the clock, 0 with errno EINVAL for an unknown one.
extern "C" u64 quasar_clock_gettime_nsec_np(u32 id) {
    if (darwin.clock_to_linux(id) is some(l)) return now_ns(l);
    libc.set_errno(darwin.EINVAL);
    return 0;
}

// Mach absolute time counts nanoseconds here (the timebase is 1/1, as on
// Intel Macs), from the monotonic raw clock.
extern "C" u64 quasar_mach_absolute_time() { return now_ns(L_CLOCK_MONOTONIC_RAW); }
extern "C" u64 quasar_mach_continuous_time() { return now_ns(7); }   // CLOCK_BOOTTIME

// struct mach_timebase_info { u32 numer; u32 denom; }; KERN_SUCCESS is 0.
extern "C" c_int quasar_mach_timebase_info(u32* info) {
    if (info == null) return 4;   // KERN_INVALID_ARGUMENT
    unsafe {
        *info = 1;
        *ptr_from_addr::<u32>(addr(info) + 4) = 1;
    }
    return 0;
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "_clock_gettime")) return some(libc.fn_addr(quasar_clock_gettime));
    if (text.equals(n, "_clock_getres")) return some(libc.fn_addr(quasar_clock_getres));
    if (text.equals(n, "_clock_gettime_nsec_np")) return some(libc.fn_addr(quasar_clock_gettime_nsec_np));
    if (text.equals(n, "_mach_absolute_time")) return some(libc.fn_addr(quasar_mach_absolute_time));
    if (text.equals(n, "_mach_continuous_time")) return some(libc.fn_addr(quasar_mach_continuous_time));
    if (text.equals(n, "_mach_timebase_info")) return some(libc.fn_addr(quasar_mach_timebase_info));
    return none;
}
