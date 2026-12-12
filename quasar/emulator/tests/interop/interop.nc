// The NovaC side of the NovaC/C interoperability test (LANGUAGE_DECISIONS.md
// LD-001). It exports functions with the C ABI (their header is generated
// with `ncc --emit=c-header`), calls C functions, and lets C call back.
// Boundary rules: the caller owns every buffer it passes; the callee never
// frees or keeps it. Failures are negative return values.
@mode(controlled) module quasar_interop;
import emulator.core.version;

extern "C" c_int c_run(void);
extern "C" i32 c_triple(i32 x);

// The sum of n values at v; -1 when v is null.
extern "C" i64 quasar_interop_sum(const i32* v, usize n) {
    if (v == null) return -1;
    i64 total = 0;
    unsafe {
        for (usize i = 0; i < n; i++) total = total + i64(v[i]);
    }
    return total;
}

// Copies the version and a NUL into buf (cap bytes, owned by the caller);
// the length without the NUL, or -1 when it does not fit.
extern "C" i64 quasar_interop_version(c_char* buf, usize cap) {
    str v = version.label();
    if (buf == null || v.len + 1 > cap) return -1;
    unsafe {
        for (usize i = 0; i < v.len; i++) buf[i] = c_char(v[i]);
        buf[v.len] = c_char(0);
    }
    return i64(v.len);
}

// f(x) through a C function pointer; -1 when f is null.
extern "C" i32 quasar_interop_apply(optional<@callconv(c) i32 fn(i32)> f, i32 x) {
    if (f is some(g)) { unsafe { return g(x); } }
    return -1;
}

int main(void) {
    i32 status = 0;
    unsafe {
        if (c_triple(14) != 42) status = 1;
        c_int r = c_run();
        if (r != 0) status = 10 + i32(r);
    }
    return status;
}
