// Unit tests of what the SDK is generated from (docs/SDK.md): the
// libSystem name list matches the lookups that define the subset (same
// count, every name resolves, no duplicates), and the runtime's structures
// have the sizes the SDK's C headers and NovaC bindings declare
// (tests/sdk/programs/layout.c and layout.nc check those sides).
@mode(controlled) module test_sdk;
import emulator.core.text;
import emulator.loader.libsystem;
import emulator.loader.libsystem_names;
import emulator.libraries.cf.string;
import emulator.graphics.geometry;
import emulator.tests.support.check;

void test_names() {
    check.that(libsystem_names.COUNT == libsystem.count(), "names: as many as libsystem.count()");
    u32 unresolved = 0;
    u32 duplicates = 0;
    for (u32 i = 0; i < libsystem_names.COUNT; i++) {
        str n = libsystem_names.name(i);
        if (libsystem.provider(n).is_none()) {
            unresolved++;
            check.str_eq(n, "", "names: unresolved");
        }
        for (u32 j = 0; j < i; j++) {
            if (text.equals(libsystem_names.name(j), n)) duplicates++;
        }
    }
    check.that(unresolved == 0, "names: every name has a provider");
    check.that(duplicates == 0, "names: no duplicates");
    check.that(libsystem_names.name(libsystem_names.COUNT).len == 0, "names: nothing past the end");
    // A sample of each kind of provider.
    bool glibc = false;
    bool runtime = false;
    bool own = false;
    for (u32 i = 0; i < libsystem_names.COUNT; i++) {
        str n = libsystem_names.name(i);
        if (text.equals(n, "_strlen")) glibc = true;
        if (text.equals(n, "_open")) runtime = true;
        if (text.equals(n, "___stack_chk_guard")) own = true;
    }
    check.that(glibc && runtime && own, "names: glibc-bound, runtime and Quasar's own names are listed");
}

void test_layouts() {
    check.that(sizeof(geometry.Point) == 16 && sizeof(geometry.Size) == 16, "layout: CGPoint, CGSize");
    check.that(sizeof(geometry.Rect) == 32 && offsetof(geometry.Rect, size) == 16, "layout: CGRect");
    check.that(sizeof(geometry.Affine) == 48, "layout: CGAffineTransform");
    check.that(sizeof(string.Range) == 16, "layout: CFRange");
}

i32 main() {
    test_names();
    test_layouts();
    return check.finish("test_sdk");
}
