// emulator.loader.shims: small adapters for libSystem functions that glibc
// provides under another interface. Each is a few instructions of assembly
// (module asm is allowed only in kernel-mode modules) that guest code calls
// directly, as it would call the libSystem function.
//
// - atexit(fn): glibc's shared library has no atexit symbol (it lives in
//   libc_nonshared.a and calls __cxa_atexit); the shim calls
//   __cxa_atexit(fn, NULL, NULL), which is what that static atexit does.
@mode(kernel) module emulator.loader.shims;
import emulator.core.text;

asm(".text\n.globl quasar_shim_atexit\n.type quasar_shim_atexit, @function\nquasar_shim_atexit:\n  xor %esi, %esi\n  xor %edx, %edx\n  jmp __cxa_atexit@PLT\n.size quasar_shim_atexit, . - quasar_shim_atexit\n");

extern "C" {
    static u8 quasar_shim_atexit;
}

// The address of the shim for a Darwin symbol, if Quasar has one.
public optional<u64> address(str name) {
    if (text.equals(name, "_atexit")) {
        unsafe { return some(u64(addr(&quasar_shim_atexit))); }
    }
    return none;
}
