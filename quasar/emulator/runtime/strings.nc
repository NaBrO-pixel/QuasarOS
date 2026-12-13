// emulator.runtime.strings: Darwin string functions that glibc does not
// have (docs/RUNTIME.md §1). LLVM emits calls to memset_pattern16 (and
// the 4- and 8-byte forms) when it compiles a loop that fills memory with
// a repeating pattern for a Darwin target, so any clang-built program may
// import them.
//
// memset_pattern<N>(b, pattern, len) fills len bytes at b with the
// N-byte pattern repeated; a last partial copy is cut to fit (Apple's
// documented behaviour).
@mode(controlled) module emulator.runtime.strings;
import emulator.core.text;
import emulator.runtime.libc;

void fill(u64 b, u64 pattern, usize n, usize len) {
    if (len == 0) return;
    slice<u8> dst = libc.bytes_at(b, len);
    slice<u8> pat = libc.bytes_at(pattern, n);
    for (usize i = 0; i < len; i++) dst[i] = pat[i % n];
}

public extern "C" void quasar_memset_pattern4(u64 b, u64 pattern, usize len) { fill(b, pattern, 4, len); }
public extern "C" void quasar_memset_pattern8(u64 b, u64 pattern, usize len) { fill(b, pattern, 8, len); }
public extern "C" void quasar_memset_pattern16(u64 b, u64 pattern, usize len) { fill(b, pattern, 16, len); }

public optional<u64> lookup(str n) {
    if (text.equals(n, "_memset_pattern4")) return some(libc.fn_addr(quasar_memset_pattern4));
    if (text.equals(n, "_memset_pattern8")) return some(libc.fn_addr(quasar_memset_pattern8));
    if (text.equals(n, "_memset_pattern16")) return some(libc.fn_addr(quasar_memset_pattern16));
    return none;
}
