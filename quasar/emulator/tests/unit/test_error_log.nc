// Unit tests of emulator.core.error and emulator.core.log.
@mode(controlled) module test_error_log;
import core.fmt;
import emulator.core.error;
import emulator.core.log;
import emulator.tests.support.check;

int main(void) {
    error.Error e = error.make(error.Kind.Config, "{}:{}: bad '{}'", "a.conf", 3, "x");
    check.str_eq(e.message(), "a.conf:3: bad 'x'", "message formatting");
    check.that(e.exit_status() == 3 && e.os_code == 0 && !e.truncated(), "config error fields");

    check.that(error.exit_status_of(error.Kind.Check) == 1, "exit Check");
    check.that(error.exit_status_of(error.Kind.Usage) == 2, "exit Usage");
    check.that(error.exit_status_of(error.Kind.Io) == 4, "exit Io");
    check.that(error.exit_status_of(error.Kind.Unsupported) == 5, "exit Unsupported");
    check.that(error.exit_status_of(error.Kind.NotImplemented) == 6, "exit NotImplemented");
    check.that(error.exit_status_of(error.Kind.Invalid) == 7, "exit Invalid");
    check.that(error.exit_status_of(error.Kind.Internal) == 70, "exit Internal");

    // Display appends the C library's text for errno 2 (ENOENT).
    error.Error o = error.os(2, "open {}", "/x");
    u8[256] buf = {};
    usize n = fmt.format(&mut buf, "{}", o);
    str whole = &buf;
    check.str_eq(whole.sub(0, n), "open /x: No such file or directory", "os error display");
    check.that(o.kind == error.Kind.Io && o.exit_status() == 4, "os error kind");

    // A message longer than MESSAGE_MAX is cut, not overflowed.
    u8[300] big = {};
    for (usize i = 0; i < 300; i++) big[i] = 'm';
    str long_text = &big;
    error.Error t = error.make(error.Kind.Internal, "{}", long_text);
    check.that(t.truncated() && t.message().len == error.MESSAGE_MAX, "long message truncated");

    check.that(log.parse("debug").unwrap() == log.Level.Debug, "parse debug");
    check.that(log.parse("trace").unwrap() == log.Level.Trace, "parse trace");
    check.that(log.parse("DEBUG").is_none(), "parse is case-sensitive");
    check.that(log.parse("").is_none(), "parse empty");
    for (u8 r = 0; r <= 4; r++) {
        check.that(log.rank(log.from_rank(r)) == r, "rank round trip");
        check.that(log.parse(log.name(log.from_rank(r))).unwrap() == log.from_rank(r), "name round trip");
    }
    check.that(log.level() == log.Level.Warn, "default level warn");
    check.that(log.enabled(log.Level.Error) && log.enabled(log.Level.Warn) && !log.enabled(log.Level.Info), "warn filters info");
    log.set_level(log.Level.Trace);
    check.that(log.enabled(log.Level.Trace), "trace enables everything");
    log.set_level(log.Level.Error);
    check.that(!log.enabled(log.Level.Warn), "error filters warn");
    return check.finish("test_error_log");
}
