// emulator.cli.out: standard output for the CLI, as a core.fmt.Write sink,
// so that functions taking format arguments can write their own lines.
@mode(controlled) module emulator.cli.out;
import core.fmt;

extern "C" c_int printf(const c_char* fmt, ...);

public struct Stdout { u8 unused; }
impl fmt.Write for Stdout {
    void write_str(Self& self, str s) {
        if (s.len > 0) { unsafe { printf(c"%.*s", c_int(s.len), s.as_ptr()); } }
    }
}

public Stdout stdout() { return Stdout{0}; }
