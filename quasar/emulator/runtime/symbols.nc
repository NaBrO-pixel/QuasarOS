// emulator.runtime.symbols: the libSystem functions Quasar implements
// itself (its shims), by Darwin symbol name (docs/RUNTIME.md §1).
// loader.libsystem asks here first and binds the remaining names of its
// subset directly to glibc.
@mode(controlled) module emulator.runtime.symbols;
import emulator.runtime.errors;
import emulator.runtime.files;
import emulator.runtime.signals;
import emulator.runtime.strings;
import emulator.runtime.syscalls;
import emulator.runtime.sysinfo;
import emulator.runtime.threads;
import emulator.runtime.time;

public optional<u64> lookup(str n) {
    if (files.lookup(n) is some(a)) return some(a);
    if (errors.lookup(n) is some(a)) return some(a);
    if (time.lookup(n) is some(a)) return some(a);
    if (sysinfo.lookup(n) is some(a)) return some(a);
    if (signals.lookup(n) is some(a)) return some(a);
    if (threads.lookup(n) is some(a)) return some(a);
    if (syscalls.lookup(n) is some(a)) return some(a);
    if (strings.lookup(n) is some(a)) return some(a);
    return none;
}

// How many names lookup answers (kept in step by tests/unit/test_runtime).
public constexpr u32 COUNT = 146;
