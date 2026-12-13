// The NovaC bindings' struct layouts match the C headers (layout.c).
@mode(controlled) module layout;
import quasar.corefoundation;
import quasar.foundation;
import quasar.coregraphics;
import quasar.libsystem;

extern "C" i32 main() {
    unsafe {
        libsystem.printf(c"CFRange %zu NSRange %zu\n", sizeof(corefoundation.CFRange), sizeof(foundation.NSRange));
        libsystem.printf(c"CGPoint %zu CGSize %zu CGRect %zu CGAffineTransform %zu\n", sizeof(coregraphics.CGPoint),
                         sizeof(coregraphics.CGSize), sizeof(coregraphics.CGRect), sizeof(coregraphics.CGAffineTransform));
        libsystem.printf(c"callbacks %zu %zu %zu\n", sizeof(corefoundation.CFArrayCallBacks),
                         sizeof(corefoundation.CFDictionaryKeyCallBacks), sizeof(corefoundation.CFDictionaryValueCallBacks));
        libsystem.printf(c"offsets %zu %zu\n", offsetof(coregraphics.CGRect, size), offsetof(coregraphics.CGAffineTransform, tx));
    }
    return 0;
}
