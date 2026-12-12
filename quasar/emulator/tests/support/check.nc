// emulator.tests.support.check: the assertions of the unit tests. Each
// failed check prints its location and description; a test program ends
// with `return check.finish("name");`, which reports and returns the
// process status (0 when every check passed).
@mode(controlled) module emulator.tests.support.check;
import std.io;
import emulator.core.text;

static u32 PASSED = 0;
static u32 FAILED = 0;

public void that(bool ok, str what) {
    unsafe {
        if (ok) {
            PASSED++;
        } else {
            FAILED++;
            io.println("FAIL: {}", what);
        }
    }
}

public void str_eq(str got, str want, str what) {
    bool ok = text.equals(got, want);
    that(ok, what);
    if (!ok) io.println("      got '{}', want '{}'", got, want);
}

public i32 finish(str name) {
    unsafe {
        io.println("{}: {} passed, {} failed", name, PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
