// Unit tests of emulator.system.dirs and emulator.loader.registry (the
// bundles themselves are built and checked in tests/apps/run.sh).
@mode(controlled) module test_registry;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import emulator.core.error;
import emulator.core.text;
import emulator.system.dirs;
import emulator.loader.registry;
import emulator.tests.support.check;

void search(str prefix, str exe, str want, str what) {
    text.Fixed out = text.Fixed.empty();
    check.that(registry.default_search(prefix, exe, &mut out), what);
    check.str_eq(out.as_str(), want, what);
}

int main(void) {
    check.that(dirs.compare("a", "b") < 0 && dirs.compare("b", "a") > 0, "compare orders bytes");
    check.that(dirs.compare("a", "ab") < 0 && dirs.compare("ab", "a") > 0, "a prefix sorts first");
    check.that(dirs.compare("", "") == 0 && dirs.compare("x", "x") == 0, "equal names");
    check.that(dirs.compare("Z", "a") < 0, "bytewise: upper case before lower case");

    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    check.that(dirs.names("/", &mut names).is_ok(), "the root directory can be listed");
    bool proc = false;
    bool sorted = true;
    bool dots = false;
    for (usize i = 0; i < names.len(); i++) {
        str n = names.at(i)->as_str();
        if (text.equals(n, "proc")) proc = true;
        if (text.equals(n, ".") || text.equals(n, "..")) dots = true;
        if (i > 0 && dirs.compare(names.at(i - 1)->as_str(), n) > 0) sorted = false;
    }
    check.that(proc, "/ lists proc");
    check.that(sorted, "names are sorted");
    check.that(!dots, ". and .. are left out");
    auto missing = dirs.names("/nonexistent-quasar-dir", &mut names);
    if (missing is err(e)) {
        check.that(e.os_code == 2, "a missing directory is ENOENT");
    } else {
        check.that(false, "listing a missing directory must fail");
    }
    auto file = dirs.names("/proc/self/exe", &mut names);
    check.that(file.is_err(), "listing a file fails");

    text.Fixed exe = text.Fixed.empty();
    check.that(dirs.self_exe(&mut exe), "self_exe works");
    str e = exe.as_str();
    check.that(text.starts_with(e, "/"), "self_exe is an absolute path");
    check.that(e.len > 14 && text.equals(e.sub(e.len - 14, e.len), "/test_registry"), "self_exe names this program");

    search("/h/q", "/usr/bin/quasar", "/h/q/Applications:/usr/local/lib/quasar/Applications:/usr/lib/quasar/Applications", "prefix, local and installation");
    search("", "/usr/bin/quasar", "/usr/local/lib/quasar/Applications:/usr/lib/quasar/Applications", "no prefix");
    search("/h/q", "/usr/local/bin/quasar", "/h/q/Applications:/usr/local/lib/quasar/Applications", "installed in /usr/local: not repeated");
    search("/h/q", "", "/h/q/Applications:/usr/local/lib/quasar/Applications", "no program path");
    search("/h/q", "quasar", "/h/q/Applications:/usr/local/lib/quasar/Applications", "relative program path ignored");
    search("/h/q", "/quasar", "/h/q/Applications:/usr/local/lib/quasar/Applications", "program in / has no installation directory");
    search("", "/bin/quasar", "/usr/local/lib/quasar/Applications:/lib/quasar/Applications", "program in /bin");
    search("", "", "/usr/local/lib/quasar/Applications", "nothing else");

    check.that(registry.has_control("a\tb") && registry.has_control("a\nb") && registry.has_control("\x7f"), "control characters found");
    check.that(!registry.has_control("Hello World.app") && !registry.has_control(""), "no control characters");
    Vec<registry.App, Heap> apps = Vec::<registry.App, Heap>.with(Heap.new());
    check.that(registry.scan("/nonexistent-a:/nonexistent-b", &mut apps).is_ok(), "missing directories are skipped");
    check.that(apps.len() == 0, "no applications found");
    check.that(registry.scan("", &mut apps).is_ok() && apps.len() == 0, "empty search path");
    check.that(registry.find(&apps, "Anything").is_none(), "find on nothing");
    return check.finish("test_registry");
}
