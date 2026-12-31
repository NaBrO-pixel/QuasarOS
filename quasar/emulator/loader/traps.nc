// emulator.loader.traps: the diagnostic QUASAR_MISSING=trap
// (docs/REAL_APPLICATIONS.md RD-3, docs/LOADING.md).
//
// With it, each lazily bound import that nothing provides (a function:
// the lazy bind stream binds only functions) is bound to a trap of its own
// instead of stopping the load. Calling the trap prints the symbol and the
// image that imports it, and exits with status 5. Data imports, non-lazy
// binds and chained fixups are not trapped: a missing one still stops the
// load. The mode is a diagnostic only; nothing that runs with it is counted
// as compatible.
//
// A trap is 22 bytes of host memory mapped read-write, then read-execute:
//   mov rdi, <message>   48 BF imm64
//   mov rax, <handler>   48 B8 imm64
//   jmp rax              FF E0
// It is entered by a jump through a lazy pointer, so the stack is as at
// any function's entry.
@mode(controlled) module emulator.loader.traps;
import std.io;
import emulator.core.error;
import emulator.core.text;
import emulator.libraries.cf.base;
import emulator.system.host;

extern "C" {
    c_void* mmap(c_void* a, usize n, c_int prot, c_int flags, c_int fd, i64 off);
    c_int mprotect(c_void* a, usize n, c_int prot);
    c_void* malloc(usize n);
    void exit(c_int status);
}

constexpr usize PAGE = 4096;
constexpr usize STUB = 24;          // 22 bytes, rounded
constexpr usize PER_PAGE = 170;     // 170 * 24 = 4080

static u64 PAGE_AT = 0;             // the page being filled (writable), or 0
static usize USED = 0;
static u32 COUNT = 0;

// Whether QUASAR_MISSING asks for traps; an error for any other value.
public result<bool, error.Error> enabled() {
    if (host.env("QUASAR_MISSING") is some(v)) {
        if (text.equals(v, "trap")) return ok(true);
        if (v.len == 0) return ok(false);
        return err(error.make(error.Kind.Usage, "QUASAR_MISSING is '{}'; the only value is 'trap' (docs/LOADING.md)", v));
    }
    return ok(false);
}

public u32 count() { unsafe { return COUNT; } }

extern "C" void quasar_missing_called(u64 message) {
    unsafe {
        const u8* p = ptr_from_addr::<u8>(usize(message));
        usize n = 0;
        while (*(p + n) != 0) n++;
        str m = slice_from_raw(p, n);
        io.eprintln("quasar: {}, which Quasar does not provide, was called (QUASAR_MISSING=trap)", m);
        exit(5);
    }
}

void put64(u64 at, u64 v) {
    unsafe {
        u8* p = ptr_from_addr::<u8>(usize(at));
        for (usize i = 0; i < 8; i++) *(p + i) = u8((v >> (8 * u64(i))) & 0xff);
    }
}

// Seals the page being filled (read-execute).
public void seal() {
    unsafe {
        if (PAGE_AT != 0) {
            c_int r = mprotect(ptr_from_addr::<c_void>(usize(PAGE_AT)), PAGE, 5);
            PAGE_AT = 0;
        }
    }
}

// A trap for symbol name imported by image; its address.
public result<u64, error.Error> make(str name, str image) {
    unsafe {
        if (PAGE_AT == 0 || USED == PER_PAGE) {
            seal();
            c_void* m = mmap(null, PAGE, 3, 0x22, -1, 0);   // PROT_READ|WRITE, MAP_PRIVATE|ANONYMOUS
            if (addr(m) == usize(~u64(0)) || addr(m) == 0) return err(error.make(error.Kind.Io, "cannot map memory for a trap"));
            PAGE_AT = u64(addr(m));
            USED = 0;
        }
        // "<name> (imported by <image>)" with a NUL, kept until exit.
        str mid = " (imported by ";
        usize len = name.len + mid.len + image.len + 2;
        u8* msg = ptr_from_addr::<u8>(addr(malloc(len)));
        if (addr(msg) == 0) return err(error.make(error.Kind.Io, "out of memory"));
        usize k = 0;
        for (usize i = 0; i < name.len; i++) { *(msg + k) = name[i]; k++; }
        for (usize i = 0; i < mid.len; i++) { *(msg + k) = mid[i]; k++; }
        for (usize i = 0; i < image.len; i++) { *(msg + k) = image[i]; k++; }
        *(msg + k) = ')';
        *(msg + k + 1) = 0;
        u64 at = PAGE_AT + u64(USED * STUB);
        u8* s = ptr_from_addr::<u8>(usize(at));
        *s = 0x48; *(s + 1) = 0xbf;
        put64(at + 2, u64(addr(msg)));
        *(s + 10) = 0x48; *(s + 11) = 0xb8;
        put64(at + 12, base.fn_addr(quasar_missing_called));
        *(s + 20) = 0xff; *(s + 21) = 0xe0;
        USED++;
        COUNT++;
        return ok(at);
    }
}
