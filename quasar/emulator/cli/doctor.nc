// emulator.cli.doctor: `quasar doctor` checks that the host provides what
// the execution strategy of docs/ARCHITECTURE.md §2 needs. Every check
// performs the real operation (system/host.nc); nothing is assumed.
@mode(controlled) module emulator.cli.doctor;
import core.fmt;
import std.io;
import emulator.core.error;
import emulator.core.config;
import emulator.core.text;
import emulator.system.host;
import emulator.cli.out;
import emulator.graphics.cairo;
import emulator.graphics.pango;
import emulator.graphics.pixbuf;

public enum Status : u8 { Ok, Warn, Fail }

public struct Tally { public u32 ok; public u32 warn; public u32 fail; }

@format void line(Tally& t, Status s, fmt.Args args) {
    out.Stdout o = out.stdout();
    switch (s) {
        case Status.Ok: { t->ok++; o.write_str("[ ok ] "); break; }
        case Status.Warn: { t->warn++; o.write_str("[warn] "); break; }
        case Status.Fail: { t->fail++; o.write_str("[FAIL] "); break; }
    }
    fmt.write(&mut o, &args);
    o.write_str("\n");
}

// The Mach-O x86_64 default image base and the commpage (ARCHITECTURE.md §2.2, §5).
public constexpr u64 IMAGE_BASE = 0x100000000;
public constexpr u64 COMMPAGE = 0x7fffffe00000;
public constexpr usize PAGE = 4096;

// Runs every check; the tally says how many passed, warned and failed.
public Tally run(const config.Config& c) {
    Tally t = Tally{0, 0, 0};
    bool x86 = false;

    auto u = host.uname_info();
    if (u is ok(n)) {
        line(&mut t, text.equals(n.sysname(), "Linux") ? Status.Ok : Status.Fail, "host system: {}", n.sysname());
        x86 = text.equals(n.machine(), "x86_64");
        if (x86) {
            line(&mut t, Status.Ok, "host architecture: x86_64 (x86_64 Mach-O code can run natively)");
        } else {
            line(&mut t, Status.Fail, "host architecture: {} (native execution needs x86_64; translation is not scheduled)", n.machine());
        }
        if (host.parse_kernel_version(n.release()) is some(v)) {
            if (host.at_least(v, 5, 11)) {
                line(&mut t, Status.Ok, "kernel: {}", n.release());
            } else {
                line(&mut t, Status.Warn, "kernel: {} (older than 5.11: no Syscall User Dispatch)", n.release());
            }
        } else {
            line(&mut t, Status.Warn, "kernel: cannot read the version in '{}'", n.release());
        }
    }
    if (u is err(e)) { line(&mut t, Status.Fail, "host identity: {}", e); }

    line(&mut t, Status.Ok, "glibc: {}", host.glibc_version());

    if (c->file.is_empty()) {
        line(&mut t, Status.Ok, "configuration: no file, defaults in use");
    } else {
        line(&mut t, Status.Ok, "configuration: {}", c->file.as_str());
    }
    if (c->prefix.is_empty()) {
        line(&mut t, Status.Warn, "prefix: not set (HOME and XDG_DATA_HOME are unset or relative); set 'prefix' in the configuration");
    } else {
        line(&mut t, Status.Ok, "prefix: {} ({})", c->prefix.as_str(), config.source_name(c->prefix_from));
    }

    if (host.probe_fixed_map(IMAGE_BASE, PAGE, true) is err(e)) {
        line(&mut t, Status.Warn, "Mach-O image base 0x{:x}: {} (PIE images can slide; fixed images cannot load)", IMAGE_BASE, e);
    } else {
        line(&mut t, Status.Ok, "Mach-O image base 0x{:x}: mappable", IMAGE_BASE);
    }

    auto min = host.mmap_min_addr();
    if (min is ok(lo)) {
        if (lo >= IMAGE_BASE) {
            line(&mut t, Status.Fail, "__PAGEZERO: vm.mmap_min_addr 0x{:x} is above the image base", lo);
        } else if (host.probe_fixed_map(lo, usize(IMAGE_BASE - lo), false) is err(e)) {
            line(&mut t, Status.Warn, "__PAGEZERO: cannot reserve 0x{:x}-0x{:x}: {}", lo, IMAGE_BASE, e);
        } else {
            line(&mut t, Status.Ok, "__PAGEZERO: 0x{:x}-0x{:x} can be reserved", lo, IMAGE_BASE);
        }
    }
    if (min is err(e)) { line(&mut t, Status.Warn, "__PAGEZERO: {}", e); }

    if (host.probe_fixed_map(COMMPAGE, PAGE, true) is err(e)) {
        line(&mut t, Status.Warn, "commpage 0x{:x}: {} (must be reserved before anything else maps there)", COMMPAGE, e);
    } else {
        line(&mut t, Status.Ok, "commpage 0x{:x}: mappable", COMMPAGE);
    }

    if (host.probe_seccomp_trap() is err(e)) {
        line(&mut t, Status.Fail, "Darwin syscall trapping (seccomp): {}", e);
    } else {
        line(&mut t, Status.Ok, "Darwin syscall trapping (seccomp): a Darwin syscall 0x{:x} raised SIGSYS", host.DARWIN_GETPID);
    }
    if (host.probe_syscall_user_dispatch() is err(e)) {
        line(&mut t, Status.Warn, "Syscall User Dispatch: {} (only the alternative mechanism)", e);
    } else {
        line(&mut t, Status.Ok, "Syscall User Dispatch: available");
    }

    if (x86) {
        auto gs = host.gs_base();
        if (gs is ok(v)) {
            if (v == 0) {
                line(&mut t, Status.Ok, "%gs base: unused by the host, free for guest thread-local storage");
            } else {
                line(&mut t, Status.Warn, "%gs base: already 0x{:x}; guest thread-local storage would conflict", v);
            }
        }
        if (gs is err(e)) { line(&mut t, Status.Fail, "%gs base: {}", e); }
        line(&mut t, Status.Ok, "FSGSBASE instructions: {}", host.fsgsbase_enabled() ? "enabled" : "not enabled (arch_prctl will be used)");
    }

    if (host.probe_dlsym(c"libc.so.6", c"strlen") is err(e)) {
        line(&mut t, Status.Fail, "dynamic loading: {}", e);
    } else {
        line(&mut t, Status.Ok, "dynamic loading: dlopen(libc.so.6) and dlsym work");
    }
    // Drawing (CoreGraphics, docs/APPKIT.md AD-2, AD-4): only programs that
    // draw need cairo, so its absence is a warning.
    if (cairo.available()) {
        u64 v = cairo.version();
        line(&mut t, Status.Ok, "drawing: cairo {}.{}.{} loaded", v / 10000, v / 100 % 100, v % 100);
    } else {
        line(&mut t, Status.Warn, "drawing: {}; bitmap contexts cannot be made", cairo.why());
    }
    // JPEG (ImageIO, docs/APPKIT.md A2) needs gdk-pixbuf; PNG needs only cairo.
    if (pixbuf.available()) {
        line(&mut t, Status.Ok, "images: JPEG through gdk-pixbuf");
    } else {
        line(&mut t, Status.Warn, "images: {}; JPEG cannot be read or written", pixbuf.why());
    }
    // Text (CoreText and AppKit's string drawing, docs/APPKIT.md A3) needs
    // Pango, HarfBuzz and fontconfig.
    if (pango.available()) {
        u64 p = pango.version();
        line(&mut t, Status.Ok, "text: Pango {}.{}.{} loaded", p / 10000, p / 100 % 100, p % 100);
    } else {
        line(&mut t, Status.Warn, "text: {}; text cannot be set", pango.why());
    }
    return t;
}
