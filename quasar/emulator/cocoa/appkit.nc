// emulator.cocoa.appkit: AppKit's symbol table (docs/FRAMEWORKS.md §7).
//
// So far: NSBeep, and the text classes, attribute keys and string drawing
// of A3 (cocoa/textkit.nc). Windows, views, events and NSApplication come
// with A4 and later (docs/APPKIT.md §4).
@mode(controlled) module emulator.cocoa.appkit;
import emulator.cocoa.textkit;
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
public constexpr u32 COUNT = 1 + textkit.COUNT;

public str<'static> name(u32 i) {
    if (i == 0) return "_NSBeep";
    return textkit.name(i - 1);
}

public u64 address(u32 i) {
    if (i == 0) return base.fn_addr(quasar_NSBeep);
    return textkit.address(i - 1);
}

public optional<u64> lookup(str n) {
    if (base.same(n, "_NSBeep")) return some(base.fn_addr(quasar_NSBeep));
    return textkit.lookup(n);
}

public bool is_data(str n) { return textkit.is_data(n); }
