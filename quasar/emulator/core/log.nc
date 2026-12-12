// emulator.core.log: leveled diagnostics on standard error, written as
// `quasar: <level>: <message>` (docs/ARCHITECTURE.md §6). The level is
// process-wide and set once by the CLI from its configuration.
@mode(controlled) module emulator.core.log;
import core.fmt;
import emulator.core.text;

extern "C" c_int dprintf(c_int fd, const c_char* fmt, ...);
extern "C" c_int fflush(c_void* stream);

public enum Level : u8 { Error, Warn, Info, Debug, Trace }

static Level CURRENT = Level.Warn;

public void set_level(Level l) { unsafe { CURRENT = l; } }
public Level level() { unsafe { return CURRENT; } }

public u8 rank(Level l) {
    switch (l) {
        case Level.Error: return 0;
        case Level.Warn: return 1;
        case Level.Info: return 2;
        case Level.Debug: return 3;
        case Level.Trace: return 4;
    }
}

public Level from_rank(u8 r) {
    if (r == 0) return Level.Error;
    if (r == 1) return Level.Warn;
    if (r == 2) return Level.Info;
    if (r == 3) return Level.Debug;
    return Level.Trace;
}

// True when a message at l is written at the current level.
public bool enabled(Level l) { return rank(l) <= rank(level()); }

public str<'static> name(Level l) {
    switch (l) {
        case Level.Error: return "error";
        case Level.Warn: return "warn";
        case Level.Info: return "info";
        case Level.Debug: return "debug";
        case Level.Trace: return "trace";
    }
}

// The level named s (error, warn, info, debug, trace).
public optional<Level> parse(str s) {
    for (u8 r = 0; r <= 4; r++) {
        if (text.equals(s, name(from_rank(r)))) return some(from_rank(r));
    }
    return none;
}

struct Stderr { u8 unused; }
impl fmt.Write for Stderr {
    void write_str(Self& self, str s) {
        if (s.len > 0) { unsafe { dprintf(2, c"%.*s", c_int(s.len), s.as_ptr()); } }
    }
}

void emit(Level l, const fmt.Args& args) {
    if (!enabled(l)) return;
    unsafe { fflush(null); }
    Stderr e = {0};
    e.write_str("quasar: ");
    e.write_str(name(l));
    e.write_str(": ");
    fmt.write(&mut e, args);
    e.write_str("\n");
}

@format public void error(fmt.Args args) { emit(Level.Error, &args); }
@format public void warn(fmt.Args args) { emit(Level.Warn, &args); }
@format public void info(fmt.Args args) { emit(Level.Info, &args); }
@format public void debug(fmt.Args args) { emit(Level.Debug, &args); }
@format public void trace(fmt.Args args) { emit(Level.Trace, &args); }
