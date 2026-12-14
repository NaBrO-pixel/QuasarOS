// Unit tests of desktop.theme.theme and the symbolic-link calls of
// desktop.common.sys (the command is tested in tests/theme.sh).
@mode(controlled) module desktop.tests.test_theme;
import std.io;
import std.fs;
import alloc.string.{String};
import std.heap.{Heap};
import desktop.theme.theme;
import desktop.common.sys;

static u32 PASSED = 0;
static u32 FAILED = 0;

void that(bool ok, str what) {
    unsafe {
        if (ok) { PASSED++; } else { FAILED++; io.println("FAIL: {}", what); }
    }
}

void str_eq(str got, str want, str what) {
    that(got == want, what);
    if (got != want) io.println("  got:  [{}]\n  want: [{}]", got, want);
}

void state(str xdg, str home, bool ok, str want, str what) {
    String<Heap> s = String::<Heap>.from("x", Heap.new());
    that(theme.state_dir(xdg, home, &mut s) == ok, what);
    if (ok) str_eq(s.as_str(), want, what);
}

void data(str exe, bool ok, str want, str what) {
    String<Heap> s = String::<Heap>.from("", Heap.new());
    that(theme.data_from_exe(exe, &mut s) == ok, what);
    if (ok) str_eq(s.as_str(), want, what);
}

int main(void) {
    that(theme.is_variant("dark") && theme.is_variant("light"), "dark and light are variants");
    that(!theme.is_variant("Dark") && !theme.is_variant("") && !theme.is_variant("toggle"), "other words are not");
    str_eq(theme.default_variant(), "dark", "the default is dark");
    str_eq(theme.other("dark"), "light", "other of dark");
    str_eq(theme.other("light"), "dark", "other of light");

    state("/s", "/home/u", true, "/s", "XDG_STATE_HOME wins");
    state("rel", "/home/u", true, "/home/u/.local/state", "a relative XDG_STATE_HOME is ignored");
    state("", "/home/u/", true, "/home/u/.local/state", "HOME with a trailing slash");
    state("", "", false, "", "neither");
    state("", "home", false, "", "a relative HOME");

    String<Heap> l = theme.link_path("/s");
    str_eq(l.as_str(), "/s/quasaros/xdg", "link path");
    String<Heap> l2 = theme.link_path("/s/");
    str_eq(l2.as_str(), "/s/quasaros/xdg", "link path, trailing slash");
    String<Heap> v = theme.variant_dir("/usr/share/quasaros", "light");
    str_eq(v.as_str(), "/usr/share/quasaros/xdg/light", "variant directory");

    str_eq(theme.variant_of("/usr/share/quasaros/xdg/dark", "/usr/share/quasaros"), "dark", "dark target");
    str_eq(theme.variant_of("/usr/share/quasaros/xdg/light", "/usr/share/quasaros/"), "light", "light target, data with slash");
    str_eq(theme.variant_of("/usr/share/quasaros/xdg/blue", "/usr/share/quasaros"), "", "unknown variant");
    str_eq(theme.variant_of("/home/u/my-theme", "/usr/share/quasaros"), "", "a user's own directory");
    str_eq(theme.variant_of("/usr/local/share/quasaros/xdg/dark", "/usr/share/quasaros"), "", "another installation");

    data("/usr/bin/quasaros-theme", true, "/usr/share/quasaros", "data of /usr/bin");
    data("/opt/q/bin/quasaros-theme", true, "/opt/q/share/quasaros", "data of /opt/q/bin");
    data("/bin/quasaros-theme", true, "/share/quasaros", "data of /bin");
    data("quasaros-theme", false, "", "no directory");
    data("bin/x", false, "", "one level");

    // Symbolic links through glibc.
    str dir = "/tmp/quasaros-test_theme-links";
    String<Heap> link = String::<Heap>.from(dir, Heap.new());
    link.push_str("/l");
    that(sys.make_dirs(dir) == 0, "make the test directory");
    auto gone = fs.remove(link.as_str());
    that(sys.make_link("/target/somewhere", link.as_str()) == 0, "make a link");
    String<Heap> t = String::<Heap>.from("old", Heap.new());
    that(sys.link_target(link.as_str(), &mut t) == 0, "read it");
    str_eq(t.as_str(), "/target/somewhere", "its target");
    that(sys.make_link("/x", link.as_str()) == -17, "a link over an existing one: EEXIST");
    that(sys.link_target(dir, &mut t) == -22, "a directory is not a link: EINVAL");
    that(sys.link_target("/nonexistent-quasaros-link", &mut t) == -2, "a missing link: ENOENT");
    that(fs.remove(link.as_str()).is_ok(), "remove the link");

    unsafe {
        io.println("test_theme: {} passed, {} failed", PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
