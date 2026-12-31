// emulator.libraries.cf.urlkeys: CoreFoundation's version number and the
// URL resource keys that binaries bind through CoreFoundation's install
// name (docs/FRAMEWORKS.md, docs/REAL_APPLICATIONS.md R3).
//
// - kCFCoreFoundationVersionNumber: Apple documents the variable and the
//   per-release constants to compare it with, but not their values.
//   Quasar's choice is 1212.0: the threshold at and above which the
//   material's start-up shim treats the system as having the collection
//   subscripting methods Quasar provides (it patches them in below it).
//   A program that tests for a later release sees an older system and
//   takes its compatibility path, which uses public API.
// - NSURLIsRegularFileKey, NSURLIsDirectoryKey, NSURLFileSizeKey,
//   NSURLFileAllocatedSizeKey and NSURLTotalFileAllocatedSizeKey, used
//   with -[NSURL getResourceValue:forKey:error:] (objc/furl.nc). Apple
//   does not document the strings; Quasar's choice is each constant's own
//   name.
@mode(controlled) module emulator.libraries.cf.urlkeys;
import emulator.libraries.cf.base;
import emulator.libraries.cf.string;

public constexpr u32 IS_REGULAR_FILE = 0;
public constexpr u32 IS_DIRECTORY = 1;
public constexpr u32 FILE_SIZE = 2;
public constexpr u32 FILE_ALLOCATED_SIZE = 3;
public constexpr u32 TOTAL_FILE_ALLOCATED_SIZE = 4;
constexpr u32 NKEYS = 5;

static u64[5] KEYS = {};
static f64 VERSION = 1212.0;

str<'static> key_text(u32 i) {
    switch (i) {
        case 0: return "NSURLIsRegularFileKey";
        case 1: return "NSURLIsDirectoryKey";
        case 2: return "NSURLFileSizeKey";
        case 3: return "NSURLFileAllocatedSizeKey";
        default: return "NSURLTotalFileAllocatedSizeKey";
    }
}

public void init() {
    unsafe {
        for (u32 i = 0; i < NKEYS; i++) {
            if (KEYS[usize(i)] != 0) continue;
            u64 s = string.from_str(key_text(i));
            base.store32(s + 12, 0xffffffff);   // immortal
            KEYS[usize(i)] = s;
        }
    }
}

// The key object for key i.
public u64 key(u32 i) { init(); unsafe { return KEYS[usize(i)]; } }

// Which key string k is (by value), or none.
public optional<u32> which(u64 k) {
    if (k == 0 || !string.is_string(k)) return none;
    for (u32 i = 0; i < NKEYS; i++) {
        if (string.equal(k, key(i))) return some(i);
    }
    return none;
}

public constexpr u32 COUNT = 6;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_kCFCoreFoundationVersionNumber";
        case 1: return "_NSURLIsRegularFileKey";
        case 2: return "_NSURLIsDirectoryKey";
        case 3: return "_NSURLFileSizeKey";
        case 4: return "_NSURLFileAllocatedSizeKey";
        case 5: return "_NSURLTotalFileAllocatedSizeKey";
        default: return "";
    }
}

public u64 address(u32 i) {
    init();
    unsafe {
        if (i == 0) return u64(addr(&VERSION));
        if (i < COUNT) return u64(addr(&KEYS[usize(i - 1)]));
    }
    return 0;
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}

public bool is_data(str n) { return lookup(n).is_some(); }
