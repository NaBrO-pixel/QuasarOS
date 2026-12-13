// Quasar SDK sample: CoreFoundation from NovaC.
//
//     quasar-ncc -o hello hello.nc -framework CoreFoundation
//     quasar run ./hello
@mode(controlled) module hello;
import quasar.corefoundation;
import quasar.libsystem;

// A comparator CoreFoundation calls back: an extern "C" function, so it
// has C's calling convention and matches CFComparatorFunction.
extern "C" corefoundation.CFComparisonResult by_length(const c_void* a, const c_void* b, c_void* context) {
    unsafe {
        i64 la = corefoundation.CFStringGetLength(ptr_cast_mut::<corefoundation.CFString*>(a));
        i64 lb = corefoundation.CFStringGetLength(ptr_cast_mut::<corefoundation.CFString*>(b));
        return la < lb ? -1 : (la > lb ? 1 : 0);
    }
}

void print(corefoundation.CFStringRef s) {
    u8[256] buf = {};
    unsafe {
        if (corefoundation.CFStringGetCString(s, ptr_cast::<c_char*>(&mut buf[0]), 256, corefoundation.kCFStringEncodingUTF8) != 0) {
            libsystem.puts(ptr_cast::<const c_char*>(&buf[0]));
        }
    }
}

extern "C" i32 main() {
    unsafe {
        corefoundation.CFStringRef csv = corefoundation.CFSTR(c"pear,fig,banana,kiwi,apple");
        corefoundation.CFArrayRef parts = corefoundation.CFStringCreateArrayBySeparatingStrings(null, csv, corefoundation.CFSTR(c","));
        corefoundation.CFMutableArrayRef sorted = corefoundation.CFArrayCreateMutableCopy(null, 0, parts);
        i64 n = corefoundation.CFArrayGetCount(sorted);
        corefoundation.CFArraySortValues(sorted, corefoundation.CFRangeMake(0, n), by_length, null);
        corefoundation.CFStringRef joined = corefoundation.CFStringCreateByCombiningStrings(null, sorted, corefoundation.CFSTR(c" < "));
        libsystem.printf(c"%ld fruits, shortest first:\n", n);
        print(joined);

        i64 total = 0;
        for (i64 i = 0; i < n; i++) {
            const c_void* v = corefoundation.CFArrayGetValueAtIndex(sorted, i);
            total += corefoundation.CFStringGetLength(ptr_cast_mut::<corefoundation.CFString*>(v));
        }
        corefoundation.CFNumberRef sum = corefoundation.CFNumberCreate(null, corefoundation.kCFNumberSInt64Type, ptr_cast::<const c_void*>(&total));
        corefoundation.CFStringRef text = corefoundation.CFCopyDescription(corefoundation.ref(sum));
        libsystem.printf(c"letters: ");
        print(text);

        corefoundation.CFRelease(corefoundation.ref(text));
        corefoundation.CFRelease(corefoundation.ref(sum));
        corefoundation.CFRelease(corefoundation.ref(joined));
        corefoundation.CFRelease(corefoundation.ref(sorted));
        corefoundation.CFRelease(corefoundation.ref(parts));
    }
    return 0;
}
