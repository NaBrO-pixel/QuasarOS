// emulator.cocoa.appkit: the start of AppKit (docs/FRAMEWORKS.md §7).
//
// AppKit's windows, views, events and NSApplication are Objective-C
// classes and need the Objective-C runtime, which Quasar does not have
// yet (docs/OBJC_RUNTIME.md). Until then only AppKit's C functions that
// need no Objective-C object are provided: NSBeep.
@mode(controlled) module emulator.cocoa.appkit;
import emulator.libraries.cf.base;

extern "C" {
    c_int write(c_int fd, const u8* buf, usize n);
    c_int isatty(c_int fd);
}

// There is no sound output yet: the BEL character goes to standard error
// when it is a terminal, which makes the terminal beep.
extern "C" void quasar_NSBeep() {
    unsafe {
        if (isatty(2) != 0) write(2, "\x07".as_ptr(), 1);
    }
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
public constexpr u32 COUNT = 1;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_NSBeep";
        default: return "";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_NSBeep);
        default: return 0;
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
