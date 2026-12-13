// A failed check in a NovaC program under Quasar: NovaC's panic handler
// reports it and aborts (status 134).
@mode(controlled) module panic_test;
import quasar.libsystem;

extern "C" i32 main() {
    u32[3] xs = {1, 2, 3};
    usize i = 3;
    unsafe {
        libsystem.puts(c"before");
        libsystem.fflush(libsystem.__stdoutp);
        if (libsystem.getenv(c"QUASAR_SDK_TEST_NEVER_SET") == null) i = 5;   // not known at compile time
    }
    return i32(xs[i]);
}
