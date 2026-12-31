// emulator.loader.refused: imports Quasar provides only to refuse them by
// name when they are used (docs/REAL_APPLICATIONS.md RD-7, docs/LOADING.md).
//
// Some symbols that real binaries import have no public documentation, so
// Quasar cannot implement them, yet the binaries use them only on paths
// that are never taken for the programs Quasar targets (Platypus's
// platypus_clt reaches these only for Swift class names, which it has
// none of). Binding them lets such a binary load; using them stops the
// program with the symbol's name and status 5:
// - a function prints "quasar: NAME was called; Apple documents no
//   behaviour for it, so Quasar does not provide it" and exits;
// - a data symbol is bound to pages that cannot be read or written; the
//   fault is reported as "quasar: NAME was read or written; ..." by the
//   crash report (loader.launch), which exits with status 5.
// `quasar deps` shows them as "refused when used".
@mode(controlled) module emulator.loader.refused;
import std.io;
import emulator.core.text;
import emulator.runtime.libc;

extern "C" {
    c_void* mmap(c_void* a, usize n, c_int prot, c_int flags, c_int fd, i64 off);
    void exit(c_int status);
}

constexpr usize DATA_SIZE = 8192;

static u64 RUNE_AT = 0;   // __DefaultRuneLocale's guard pages, or 0 until bound

void refuse(str name) {
    io.eprintln("quasar: {} was called; Apple documents no behaviour for it, so Quasar does not provide it (docs/REAL_APPLICATIONS.md RD-7)", name);
    unsafe { exit(5); }
}

public extern "C" u64 quasar_refused_hash_create(u64 a) { refuse("hash_create"); return 0; }
public extern "C" u64 quasar_refused_hash_search(u64 a, u64 b, u64 c, u64 d) { refuse("hash_search"); return 0; }

// The guard pages of a refused data symbol: mapped once, never readable.
u64 guard() {
    unsafe {
        c_void* p = mmap(null, DATA_SIZE, 0, 0x22, -1, 0);   // PROT_NONE, MAP_PRIVATE|MAP_ANONYMOUS
        if (addr(p) == usize(0xffffffffffffffff)) return 0;
        return u64(addr(p));
    }
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "_hash_create")) return some(libc.fn_addr(quasar_refused_hash_create));
    if (text.equals(n, "_hash_search")) return some(libc.fn_addr(quasar_refused_hash_search));
    if (text.equals(n, "__DefaultRuneLocale")) {
        unsafe {
            if (RUNE_AT == 0) RUNE_AT = guard();
            if (RUNE_AT == 0) return none;
            return some(RUNE_AT);
        }
    }
    return none;
}

public constexpr u32 COUNT = 3;

// The refused data symbol whose guard pages hold address a, if any.
public optional<str<'static>> data_at(u64 a) {
    unsafe {
        if (RUNE_AT != 0 && a >= RUNE_AT && a < RUNE_AT + u64(DATA_SIZE)) return some("__DefaultRuneLocale");
    }
    return none;
}
