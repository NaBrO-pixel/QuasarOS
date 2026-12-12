// Unit tests of emulator.system.host: parsing, and probes whose result is
// known on any Linux host.
@mode(controlled) module test_host;
import emulator.system.host;
import emulator.core.text;
import emulator.tests.support.check;

int main(void) {
    auto v = host.parse_kernel_version("6.18.44-fc-v1607");
    check.that(v.is_some() && v.unwrap().major == 6 && v.unwrap().minor == 18, "kernel version parsed");
    check.that(host.parse_kernel_version("5.11").unwrap().minor == 11, "two-part version");
    check.that(host.parse_kernel_version("").is_none(), "empty version");
    check.that(host.parse_kernel_version("6").is_none(), "no minor");
    check.that(host.parse_kernel_version("x.1").is_none(), "no major digits");
    check.that(host.parse_kernel_version("6.x").is_none(), "no minor digits");
    check.that(host.parse_kernel_version("99999999999.1").is_none(), "major out of range");
    host.KernelVersion k = host.KernelVersion{5, 11};
    check.that(host.at_least(k, 5, 11) && host.at_least(k, 4, 20) && !host.at_least(k, 5, 12) && !host.at_least(k, 6, 0), "at_least");

    auto u = host.uname_info();
    check.that(u.is_ok(), "uname works");
    if (u is ok(n)) {
        check.str_eq(n.sysname(), "Linux", "sysname");
        check.that(n.machine().len > 0 && n.release().len > 0, "machine and release present");
    }
    check.that(host.glibc_version().len >= 3, "glibc version present");

    check.that(host.env("QUASAR_TEST_SURELY_UNSET_VARIABLE").is_none(), "unset variable");
    check.that(host.env("PATH").is_some(), "PATH is set");

    // A mapping at the image base works and can be repeated (it is unmapped).
    check.that(host.probe_fixed_map(0x100000000, 4096, true).is_ok(), "fixed map");
    check.that(host.probe_fixed_map(0x100000000, 4096, true).is_ok(), "fixed map released");
    // Address 0 is below vm.mmap_min_addr: refused.
    check.that(host.probe_fixed_map(0, 4096, true).is_err(), "mapping page 0 is refused");
    check.that(host.mmap_min_addr().is_ok(), "mmap_min_addr readable");

    check.that(host.probe_dlsym(c"libc.so.6", c"strlen").is_ok(), "dlsym strlen");
    check.that(host.probe_dlsym(c"libc.so.6", c"quasar_no_such_symbol").is_err(), "dlsym missing symbol");
    check.that(host.probe_dlsym(c"libquasar-no-such-library.so", c"x").is_err(), "dlopen missing library");
    return check.finish("test_host");
}
