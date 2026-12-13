// emulator.runtime.libc: what every libSystem shim shares (docs/RUNTIME.md §2).
//
// errno. Guest code reads errno through ___error, which is glibc's
// __errno_location: one per-thread int shared by glibc and the guest. Each
// shim that calls a glibc function which may set errno brackets the call:
//
//     i32 saved = libc.enter();   // remember errno, clear it
//     ... call glibc ...
//     libc.leave(saved);          // a new value is made Darwin's; else restore
//
// so the guest sees Darwin numbers after a failure and an unchanged errno
// after a success, as on Darwin. Shims never call other shims, so a value
// is translated once. Functions bound directly to glibc (loader.libsystem)
// leave Linux values; those differ from Darwin's only above 34 and at 11.
@mode(controlled) module emulator.runtime.libc;
import emulator.runtime.darwin;

extern "C" {
    c_int* __errno_location();
}

public i32 errno() { unsafe { return i32(*__errno_location()); } }
public void set_errno(i32 v) { unsafe { *__errno_location() = c_int(v); } }

// Saves errno and clears it.
public i32 enter() {
    i32 saved = errno();
    set_errno(0);
    return saved;
}

// After a glibc call: a value it set becomes Darwin's, else the saved one
// is restored.
public void leave(i32 saved) {
    i32 e = errno();
    if (e != 0) { set_errno(darwin.errno_to_darwin(e)); } else { set_errno(saved); }
}

// Sets a Darwin errno and returns -1, for shims that fail themselves.
public i32 fail(i32 darwin_errno) {
    set_errno(darwin_errno);
    return -1;
}

// The address of a function, as guest code calls it. (NovaC has no
// conversion from a function pointer to an integer yet; the pointer's
// bytes are read instead. LANGUAGE_DECISIONS.md §1.3.)
public u64 fn_addr<F>(F f) {
    unsafe { return *ptr_from_addr::<u64>(addr(&f)); }
}

// Bytes of guest or host memory at a, as a slice (callers check the
// pointer is not null).
public slice<u8, 'static> bytes_at(u64 a, usize n) {
    unsafe {
        u8* p = ptr_from_addr::<u8>(usize(a));
        return slice_from_raw(p, n);
    }
}

// Calls the C-convention function at address f (guest or host code). The
// address is written over a local function pointer of the right type.
public void call0(u64 f) {
    @callconv(c) void fn() p = nothing;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; p(); }
}
public void call1(u64 f, u64 a) {
    @callconv(c) void fn(u64) p = nothing1;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; p(a); }
}
public u64 call1r(u64 f, u64 a) {
    @callconv(c) u64 fn(u64) p = same1;
    unsafe { *ptr_from_addr::<u64>(addr(&mut p)) = f; return p(a); }
}

extern "C" void nothing() {}
extern "C" void nothing1(u64 a) {}
extern "C" u64 same1(u64 a) { return a; }

// A C int's bits as unsigned (flags and masks; NovaC's conversions check
// ranges, and a guest may pass any bits).
public u32 bits(c_int v) { return v >= 0 ? u32(v) : u32(i64(v) + 0x100000000); }

// The low 32 bits of a register as a signed int, and a register as a signed
// 64-bit value (NovaC's conversions check ranges; registers are raw bits).
public i32 int32(u64 v) {
    u32 u = u32(v & 0xffffffff);
    return u <= 0x7fffffff ? i32(u) : i32(i64(u) - 0x100000000);
}
public i64 int64(u64 v) { return v <= 0x7fffffffffffffff ? i64(v) : -i64(~v) - 1; }
