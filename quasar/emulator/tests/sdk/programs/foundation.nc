// Foundation from NovaC: NSLog (variadic), structs returned by value, and
// the data symbols of CoreFoundation (re-exported by Foundation).
@mode(controlled) module foundation_test;
import quasar.corefoundation;
import quasar.foundation;
import quasar.libsystem;

extern "C" i32 main() {
    unsafe {
        foundation.NSLog(corefoundation.CFSTR(c"from NovaC: %d %@ %.2f"), 42, corefoundation.CFSTR(c"text"), 2.5);
        foundation.NSRange u = foundation.NSUnionRange(foundation.NSMakeRange(2, 3), foundation.NSMakeRange(8, 2));
        foundation.NSRange i = foundation.NSIntersectionRange(foundation.NSMakeRange(2, 5), foundation.NSMakeRange(4, 10));
        libsystem.printf(c"union %lu/%lu intersection %lu/%lu\n", u.location, u.length, i.location, i.length);
        libsystem.printf(c"page size %lu\n", foundation.NSPageSize());

        corefoundation.CFArrayRef paths = foundation.NSSearchPathForDirectoriesInDomains(foundation.NSLibraryDirectory,
                                                                                        foundation.NSSystemDomainMask, 0);
        corefoundation.CFStringRef first = ptr_cast_mut::<corefoundation.CFString*>(corefoundation.CFArrayGetValueAtIndex(paths, 0));
        u8[128] buf = {};
        if (corefoundation.CFStringGetCString(first, ptr_cast::<c_char*>(&mut buf[0]), 128, corefoundation.kCFStringEncodingUTF8) != 0) {
            libsystem.printf(c"system library: %s\n", ptr_cast::<const c_char*>(&buf[0]));
        }
        bool t = corefoundation.CFBooleanGetValue(corefoundation.kCFBooleanTrue) != 0;
        libsystem.printf(c"kCFBooleanTrue %d\n", t ? 1 : 0);
        corefoundation.CFRelease(corefoundation.ref(paths));
    }
    return 0;
}
