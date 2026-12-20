// Unit tests of emulator.core.config, including every rejected input.
@mode(controlled) module test_config;
import emulator.core.config;
import emulator.core.error;
import emulator.core.log;
import emulator.core.text;
import emulator.tests.support.check;

// apply_text on fresh defaults must fail with a Config error whose message is want.
void rejects(str src, str want) {
    config.Config c = config.defaults(none, some("/h"));
    auto r = config.apply_text(&mut c, src, "t.conf");
    if (r is err(e)) {
        check.str_eq(e.message(), want, "rejected input message");
        check.that(e.kind == error.Kind.Config, "rejected input kind");
    } else {
        check.that(false, "input was accepted but must be rejected");
        check.str_eq(src, want, "the accepted input");
    }
}

int main(void) {
    config.Config d = config.defaults(some("/xdg"), some("/home/u"));
    check.str_eq(d.prefix.as_str(), "/xdg/quasar", "XDG_DATA_HOME wins");
    check.that(d.log_level == log.Level.Warn && d.log_level_from == config.Source.Default, "default level");
    check.that(d.file.is_empty(), "no file read");
    config.Config h = config.defaults(some("relative"), some("/home/u"));
    check.str_eq(h.prefix.as_str(), "/home/u/.local/share/quasar", "relative XDG_DATA_HOME ignored");
    config.Config z = config.defaults(none, some("rel"));
    check.that(z.prefix.is_empty(), "no absolute directory: prefix unset");

    config.Config c = config.defaults(none, some("/h"));
    auto r = config.apply_text(&mut c, "# comment\n\n  log.level =  debug  \nprefix=/opt/q\r\nguest.arch = x86_64", "t.conf");
    check.that(r.is_ok(), "valid file accepted");
    check.that(c.log_level == log.Level.Debug && c.log_level_from == config.Source.File, "log.level applied");
    check.str_eq(c.prefix.as_str(), "/opt/q", "prefix applied (CR stripped)");
    check.that(c.prefix_from == config.Source.File && c.guest_arch_from == config.Source.File, "sources recorded");
    check.that(config.apply_text(&mut c, "", "t.conf").is_ok(), "empty file accepted");

    rejects("bogus = 1", "t.conf:1: unknown key 'bogus'");
    rejects("applications = rel/Apps", "t.conf:1: applications directory 'rel/Apps' is not an absolute path");
    rejects("applications = /a:rel", "t.conf:1: applications directory 'rel' is not an absolute path");
    rejects("applications = /a\tb", "t.conf:1: applications directory has a control character");
    rejects("applications = /a::/b", "t.conf:1: applications has an empty directory (check the ':' separators)");
    rejects("applications = /a:", "t.conf:1: applications has an empty directory (check the ':' separators)");
    rejects("applications = :/a", "t.conf:1: applications has an empty directory (check the ':' separators)");
    rejects("applications = /a\napplications = /b", "t.conf:2: duplicate key 'applications'");
    config.Config a = config.defaults(none, some("/h"));
    check.that(a.applications.is_empty() && a.applications_from == config.Source.Default, "applications unset by default");
    check.that(config.apply_text(&mut a, "applications = /x/Apps:/y", "t.conf").is_ok(), "applications accepted");
    check.str_eq(a.applications.as_str(), "/x/Apps:/y", "applications applied");
    check.that(a.applications_from == config.Source.File, "applications source");
    rejects("\n\nlog.level", "t.conf:3: expected 'key = value'");
    rejects("= x", "t.conf:1: missing key before '='");
    rejects("prefix =", "t.conf:1: 'prefix' has no value");
    rejects("log.level = loud", "t.conf:1: log.level 'loud' is not one of error, warn, info, debug, trace");
    rejects("log.level = info\nlog.level = info", "t.conf:2: duplicate key 'log.level'");
    rejects("prefix = rel/dir", "t.conf:1: prefix must be an absolute path");
    rejects("guest.arch = arm64", "t.conf:1: guest.arch 'arm64' is not supported (only x86_64)");

    // macos.version (FOUNDATION.md FD-9): 11.6 by default, MAJOR.MINOR[.PATCH].
    config.Config mv = config.defaults(none, some("/h"));
    check.str_eq(mv.macos_version.as_str(), "11.6", "macos.version defaults to 11.6");
    check.that(mv.macos_version_from == config.Source.Default, "macos.version source: default");
    check.that(config.apply_text(&mut mv, "macos.version = 12.3.1", "t.conf").is_ok(), "macos.version accepted");
    check.str_eq(mv.macos_version.as_str(), "12.3.1", "macos.version applied");
    check.that(mv.macos_version_from == config.Source.File, "macos.version source: file");
    check.that(config.set_macos_version(&mut mv, "13.0").is_ok() && mv.macos_version_from == config.Source.Environment, "QUASAR_MACOS_VERSION");
    check.that(config.set_macos_version(&mut mv, "13").is_err(), "QUASAR_MACOS_VERSION without a minor version refused");
    str[11] malformed = {"13", "9.0", "100.0", "11.6.1.2", "11.06", "11..6", "11.6.", ".11.6", "11.6a", "011.6", "11.100"};
    bool all = true;
    for (usize i = 0; i < 11; i++) {
        if (config.valid_macos_version(malformed[i])) all = false;
    }
    check.that(all, "malformed macOS versions are refused");
    check.that(config.valid_macos_version("10.15") && config.valid_macos_version("99.99.99") && config.valid_macos_version("11.0.0"),
               "well-formed macOS versions are accepted");
    rejects("macos.version = 13", "t.conf:1: macos.version '13' is not a version such as 11.6 or 12.0.1");
    rejects("macos.version = 12.0\nmacos.version = 12.1", "t.conf:2: duplicate key 'macos.version'");
    // library (FD-4): an absolute path, empty until the CLI derives it.
    config.Config lib = config.defaults(none, some("/h"));
    check.that(lib.library.is_empty() && config.apply_text(&mut lib, "library = /srv/Library", "t.conf").is_ok(), "library accepted");
    check.str_eq(lib.library.as_str(), "/srv/Library", "library applied");
    check.that(lib.library_from == config.Source.File, "library source: file");
    rejects("library = Library", "t.conf:1: library must be an absolute path");
    rejects("library = /a\nlibrary = /b", "t.conf:2: duplicate key 'library'");

    config.Config m = config.defaults(none, some("/h"));
    auto missing = config.load_file(&mut m, "/nonexistent/quasar.conf", false);
    check.that(missing.is_ok() && !missing.unwrap() && m.file.is_empty(), "missing optional file is skipped");
    auto required = config.load_file(&mut m, "/nonexistent/quasar.conf", true);
    if (required is err(e)) {
        check.that(e.kind == error.Kind.Config && e.os_code == 2, "missing required file: Config error with ENOENT");
    } else {
        check.that(false, "missing required file must fail");
    }

    text.Fixed f = text.Fixed.empty();
    check.that(config.default_file(some("/x"), some("/h"), &mut f), "default file from XDG found");
    check.str_eq(f.as_str(), "/x/quasar/quasar.conf", "default file from XDG");
    check.that(config.default_file(none, some("/h"), &mut f), "default file from HOME found");
    check.str_eq(f.as_str(), "/h/.config/quasar/quasar.conf", "default file from HOME");
    check.that(!config.default_file(none, none, &mut f) && f.is_empty(), "no default file without HOME");
    check.that(!config.default_file(some("rel"), some("rel2"), &mut f) && f.is_empty(), "relative directories ignored");

    config.Config s = config.defaults(none, some("/h"));
    check.that(config.set_level(&mut s, "trace", config.Source.Environment).is_ok(), "set_level valid");
    check.that(s.log_level == log.Level.Trace && s.log_level_from == config.Source.Environment, "set_level applied");
    auto bad = config.set_level(&mut s, "x", config.Source.CommandLine);
    if (bad is err(e)) {
        check.that(e.kind == error.Kind.Usage, "bad --log-level is a usage error");
    } else {
        check.that(false, "bad level must fail");
    }
    check.that(s.log_level == log.Level.Trace, "failed set_level leaves the level");
    return check.finish("test_config");
}
