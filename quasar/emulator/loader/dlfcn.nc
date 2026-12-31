// emulator.loader.dlfcn: dlsym(3) for guest programs (docs/LOADING.md,
// docs/REAL_APPLICATIONS.md R4a).
//
// dlsym(3) returns the address of a symbol named without its leading
// underscore; with the special handle RTLD_DEFAULT it searches every image
// of the process in load order, and it returns NULL when the symbol is not
// found. Quasar searches what it serves to the guest, never the host:
// the guest's images in load order, then Quasar's libSystem subset,
// libobjc and frameworks (the same resolution as the loader's flat lookup).
// A name Quasar does not serve gives NULL, so a program that looks up an
// optional function (Platypus's STPrivilegedTask looks up
// AuthorizationExecuteWithPrivileges) takes its own "not available" path.
//
// Quasar's choices where the man page is silent:
// - The value of RTLD_DEFAULT is not in Apple's documentation; the
//   material passes -2 (ScriptExec: `movq $-0x2, %rdi` before the call).
// - Quasar has no dlopen, so no other handle can be valid. RTLD_NEXT
//   (search only the images after the caller) and every other handle give
//   NULL with a warning naming the handle.
// - dlerror is not served; nothing records the error condition.
@mode(controlled) module emulator.loader.dlfcn;
import std.io;
import emulator.core.text;
import emulator.runtime.libc;

extern "C" { usize strlen(const u8* s); }

public constexpr u64 RTLD_DEFAULT = 0xfffffffffffffffe;   // (void*)-2
public constexpr usize NAME_MAX = 255;

// The search over the running process, set by loader.launch (which knows
// the images): the address of the Darwin symbol name (with its underscore),
// or 0.
u64 nothing(str name) { return 0; }
static u64 fn(str) FIND = nothing;
public void set_finder(u64 fn(str) f) { unsafe { FIND = f; } }

public extern "C" u64 quasar_dlsym(u64 handle, u64 symbol) {
    if (symbol == 0) return 0;
    if (handle != RTLD_DEFAULT) {
        io.eprintln("quasar: warning: dlsym with handle 0x{:x}: Quasar has no dlopen and serves only RTLD_DEFAULT; NULL returned", handle);
        return 0;
    }
    unsafe {
        const u8* p = ptr_from_addr::<u8>(usize(symbol));
        usize n = strlen(p);
        if (n == 0 || n > NAME_MAX) return 0;
        u8[257] buf = {};
        buf[0] = u8('_');
        for (usize i = 0; i < n; i++) buf[i + 1] = p[i];
        return FIND(slice_from_raw(ptr_from_addr::<u8>(addr(&buf)), n + 1));
    }
}

public optional<u64> lookup(str n) {
    if (text.equals(n, "_dlsym")) return some(libc.fn_addr(quasar_dlsym));
    return none;
}

public constexpr u32 COUNT = 1;
