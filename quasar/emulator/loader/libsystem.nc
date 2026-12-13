// emulator.loader.libsystem: the libSystem symbols a Phase 4 guest may
// import (docs/LOADING.md, ARCHITECTURE.md §4, strategy B).
//
// Each entry maps a Darwin symbol to a glibc symbol whose x86_64 System V
// interface is the same for the documented uses (C strings, memory,
// integers, `FILE*` used only through these functions). The address is
// found with dlsym in Quasar's own process, so guest code calls glibc
// directly. Anything not listed stays unresolved and the load fails with
// its name: Quasar never binds a symbol to a function with a different
// interface.
//
// Known differences that remain (Phase 5): errno values above 34 differ
// between Darwin and Linux; `FILE` is glibc's, so guest code that reads a
// FILE's fields (Darwin macros such as getc's) would misbehave.
@mode(controlled) module emulator.loader.libsystem;
import core.ffi;
import emulator.core.text;
import emulator.loader.shims;

extern "C" {
    c_void* dlsym(c_void* handle, const c_char* name);
    u64 getauxval(u64 type);
}

public str<'static> install_name() { return "/usr/lib/libSystem.B.dylib"; }

constexpr u32 N = 67;

// Darwin name (with its leading underscore) -> glibc name. An if-chain
// because NovaC statics cannot hold str values yet and switch takes no str.
optional<str<'static>> host_name(str n) {
    // stdio (FILE* values are glibc's and only passed back to glibc)
    if (text.equals(n, "_printf")) return some("printf");
    if (text.equals(n, "_fprintf")) return some("fprintf");
    if (text.equals(n, "_sprintf")) return some("sprintf");
    if (text.equals(n, "_snprintf")) return some("snprintf");
    if (text.equals(n, "_vprintf")) return some("vprintf");
    if (text.equals(n, "_vfprintf")) return some("vfprintf");
    if (text.equals(n, "_vsnprintf")) return some("vsnprintf");
    if (text.equals(n, "_puts")) return some("puts");
    if (text.equals(n, "_putchar")) return some("putchar");
    if (text.equals(n, "_fputs")) return some("fputs");
    if (text.equals(n, "_fputc")) return some("fputc");
    if (text.equals(n, "_fwrite")) return some("fwrite");
    if (text.equals(n, "_fflush")) return some("fflush");
    if (text.equals(n, "_getchar")) return some("getchar");
    if (text.equals(n, "_perror")) return some("perror");
    if (text.equals(n, "___stdoutp")) return some("stdout");
    if (text.equals(n, "___stderrp")) return some("stderr");
    if (text.equals(n, "___stdinp")) return some("stdin");
    // strings and memory
    if (text.equals(n, "_strlen")) return some("strlen");
    if (text.equals(n, "_strnlen")) return some("strnlen");
    if (text.equals(n, "_strcmp")) return some("strcmp");
    if (text.equals(n, "_strncmp")) return some("strncmp");
    if (text.equals(n, "_strcpy")) return some("strcpy");
    if (text.equals(n, "_strncpy")) return some("strncpy");
    if (text.equals(n, "_strcat")) return some("strcat");
    if (text.equals(n, "_strchr")) return some("strchr");
    if (text.equals(n, "_strrchr")) return some("strrchr");
    if (text.equals(n, "_strstr")) return some("strstr");
    if (text.equals(n, "_strdup")) return some("strdup");
    if (text.equals(n, "_memcpy")) return some("memcpy");
    if (text.equals(n, "_memmove")) return some("memmove");
    if (text.equals(n, "_memset")) return some("memset");
    if (text.equals(n, "_memcmp")) return some("memcmp");
    if (text.equals(n, "_memchr")) return some("memchr");
    if (text.equals(n, "_bzero")) return some("bzero");
    // conversions
    if (text.equals(n, "_atoi")) return some("atoi");
    if (text.equals(n, "_atol")) return some("atol");
    if (text.equals(n, "_strtol")) return some("strtol");
    if (text.equals(n, "_strtoul")) return some("strtoul");
    if (text.equals(n, "_strtoll")) return some("strtoll");
    if (text.equals(n, "_strtoull")) return some("strtoull");
    if (text.equals(n, "_abs")) return some("abs");
    if (text.equals(n, "_labs")) return some("labs");
    // memory allocation (both return 16-byte aligned blocks on x86_64)
    if (text.equals(n, "_malloc")) return some("malloc");
    if (text.equals(n, "_calloc")) return some("calloc");
    if (text.equals(n, "_realloc")) return some("realloc");
    if (text.equals(n, "_free")) return some("free");
    // process
    if (text.equals(n, "_exit")) return some("exit");
    if (text.equals(n, "__exit")) return some("_exit");
    if (text.equals(n, "_abort")) return some("abort");
    if (text.equals(n, "_getenv")) return some("getenv");
    if (text.equals(n, "_qsort")) return some("qsort");
    if (text.equals(n, "_getpid")) return some("getpid");
    if (text.equals(n, "_getppid")) return some("getppid");
    // file descriptors
    if (text.equals(n, "_write")) return some("write");
    if (text.equals(n, "_read")) return some("read");
    if (text.equals(n, "_close")) return some("close");
    // errno: Darwin's __error() and glibc's __errno_location() both return int*
    if (text.equals(n, "___error")) return some("__errno_location");
    // stack protector: the guard is Quasar's (below); the failure handler aborts
    if (text.equals(n, "___stack_chk_fail")) return some("__stack_chk_fail");
    // lazy-binding helper: Quasar binds everything at load, so this is never
    // called; if it were, abort is the safe outcome
    if (text.equals(n, "dyld_stub_binder")) return some("abort");
    // math (no errno-dependent behaviour used by the fixtures)
    if (text.equals(n, "_sqrt")) return some("sqrt");
    if (text.equals(n, "_floor")) return some("floor");
    if (text.equals(n, "_ceil")) return some("ceil");
    if (text.equals(n, "_fabs")) return some("fabs");
    if (text.equals(n, "_pow")) return some("pow");
    if (text.equals(n, "_sin")) return some("sin");
    if (text.equals(n, "_cos")) return some("cos");
    return none;
}

// ___stack_chk_guard: Darwin keeps the stack protector's canary in this
// global (glibc keeps it in TLS). Set from the kernel's AT_RANDOM bytes.
static u64 STACK_GUARD = 0;

public bool is_libsystem(str name) { return text.equals(name, install_name()); }

public u32 count() { return N + 2; }   // the table, ___stack_chk_guard and _atexit

// The address of the Darwin symbol name in Quasar's libSystem subset.
public optional<u64> resolve(str name) {
    if (text.equals(name, "___stack_chk_guard")) {
        unsafe {
            if (STACK_GUARD == 0) {
                u64 rnd = getauxval(25);   // AT_RANDOM: 16 random bytes
                STACK_GUARD = rnd != 0 ? *ptr_from_addr::<u64>(usize(rnd)) : 0x2f8a5c3e91d47b60;
                STACK_GUARD = STACK_GUARD & ~u64(0xff);   // a NUL byte stops string overflows
            }
            return some(u64(addr(&mut STACK_GUARD)));
        }
    }
    if (shims.address(name) is some(a)) return some(a);
    if (host_name(name) is some(host)) {
        u8[64] buf = {};
        if (ffi.to_cstr(host, &mut buf) is some(c)) {
            unsafe {
                c_void* p = dlsym(null, c);
                if (p == null) return none;
                return some(u64(addr(p)));
            }
        }
    }
    return none;
}
