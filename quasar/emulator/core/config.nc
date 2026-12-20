// emulator.core.config: the emulator's configuration (docs/ARCHITECTURE.md
// §7). A file holds `key = value` lines; blank lines and lines whose first
// non-blank byte is '#' are ignored. Unknown keys, malformed lines,
// duplicates and invalid values are errors naming the file and line.
@mode(controlled) module emulator.core.config;
import alloc.string.{String};
import std.heap.{Heap};
import std.fs;
import emulator.core.text;
import emulator.core.error;
import emulator.core.log;

// Where a value came from, lowest priority first.
public enum Source : u8 { Default, File, Environment, CommandLine }

public str<'static> source_name(Source s) {
    switch (s) {
        case Source.Default: return "default";
        case Source.File: return "file";
        case Source.Environment: return "environment";
        case Source.CommandLine: return "command line";
    }
}

public enum GuestArch : u8 { X86_64 }

public str<'static> arch_name(GuestArch a) {
    switch (a) {
        case GuestArch.X86_64: return "x86_64";
    }
}

public struct Config {
    public log.Level log_level;
    public Source log_level_from;
    public text.Fixed prefix;   // empty when no default could be derived
    public Source prefix_from;
    public GuestArch guest_arch;
    public Source guest_arch_from;
    public text.Fixed applications; // ':'-separated directories; empty means the default
    public Source applications_from;
    public text.Fixed macos_version;   // the macOS version programs see (FOUNDATION.md FD-9)
    public Source macos_version_from;
    public text.Fixed library;   // where ~/Library is (FOUNDATION.md FD-4); empty means <prefix>/Library
    public Source library_from;
    public text.Fixed file;     // the file that was read, or empty
}

// The macOS version programs see unless configured: macOS 11.6, the
// release whose kernel (Darwin 20.6.0) uname reports.
public str<'static> default_macos_version() { return "11.6"; }

// True when v is MAJOR.MINOR or MAJOR.MINOR.PATCH, with MAJOR 10-99 and
// MINOR and PATCH 0-99, without leading zeros.
public bool valid_macos_version(str v) {
    usize i = 0;
    u32 parts = 0;
    while (true) {
        usize start = i;
        u32 n = 0;
        while (i < v.len && v[i] >= '0' && v[i] <= '9') {
            n = n * 10 + u32(v[i] - '0');
            i++;
            if (i - start > 2) return false;
        }
        usize len = i - start;
        if (len == 0) return false;
        if (len > 1 && v[start] == '0') return false;
        if (parts == 0 && (n < 10 || n > 99)) return false;
        parts++;
        if (i == v.len) break;
        if (v[i] != '.' || parts == 3) return false;
        i++;
    }
    return parts >= 2;
}

// The defaults: log level warn, guest x86_64, and the prefix
// <xdg_data>/quasar, else <home>/.local/share/quasar (each only when it is
// an absolute path), else empty.
public Config defaults(optional<str> xdg_data, optional<str> home) {
    Config c = Config{
        .log_level = log.Level.Warn, .log_level_from = Source.Default,
        .prefix = text.Fixed.empty(), .prefix_from = Source.Default,
        .guest_arch = GuestArch.X86_64, .guest_arch_from = Source.Default,
        .applications = text.Fixed.empty(), .applications_from = Source.Default,
        .macos_version = text.Fixed.empty(), .macos_version_from = Source.Default,
        .library = text.Fixed.empty(), .library_from = Source.Default,
        .file = text.Fixed.empty(),
    };
    bool v = c.macos_version.set(default_macos_version());
    bool done = false;
    if (xdg_data is some(d)) {
        if (text.starts_with(d, "/")) {
            done = c.prefix.push(d) && c.prefix.push("/quasar");
            if (!done) c.prefix.clear();
        }
    }
    if (!done) {
        if (home is some(h)) {
            if (text.starts_with(h, "/")) {
                if (!(c.prefix.push(h) && c.prefix.push("/.local/share/quasar"))) c.prefix.clear();
            }
        }
    }
    return c;
}

// The level named value, or a Config error for file:line.
result<log.Level, error.Error> level_value(str value, str file, usize line) {
    if (log.parse(value) is some(l)) return ok(l);
    return err(error.make(error.Kind.Config, "{}:{}: log.level '{}' is not one of error, warn, info, debug, trace", file, line, value));
}

// An applications search path: absolute directories separated by ':',
// none of them empty.
result<void, error.Error> check_search(str value, str file, usize line) {
    usize pos = 0;
    while (pos <= value.len) {
        str rest = value.sub(pos, value.len);
        usize end = rest.len;
        if (text.find(rest, ':') is some(i)) end = i;
        str d = rest.sub(0, end);
        if (d.len == 0) {
            return err(error.make(error.Kind.Config, "{}:{}: applications has an empty directory (check the ':' separators)", file, line));
        }
        for (usize k = 0; k < d.len; k++) {
            if (d[k] < 0x20 || d[k] == 0x7f) {
                return err(error.make(error.Kind.Config, "{}:{}: applications directory has a control character", file, line));
            }
        }
        if (d[0] != '/') {
            return err(error.make(error.Kind.Config, "{}:{}: applications directory '{}' is not an absolute path", file, line, d));
        }
        pos = pos + end + 1;
    }
    return ok();
}

// Applies the `key = value` lines of src (named file in errors) to c.
public result<void, error.Error> apply_text(Config& c, str src, str file) {
    usize pos = 0;
    usize line = 0;
    bool seen_level = false;
    bool seen_prefix = false;
    bool seen_arch = false;
    bool seen_apps = false;
    bool seen_macos = false;
    bool seen_library = false;
    while (pos < src.len) {
        line++;
        str rest = src.sub(pos, src.len);
        usize end = rest.len;
        if (text.find(rest, '\n') is some(nl)) end = nl;
        str raw = rest.sub(0, end);
        pos = pos + end + 1;
        str l = text.trim(raw);
        if (l.len == 0 || l[0] == '#') continue;
        usize eq = 0;
        if (text.find(l, '=') is some(i)) { eq = i; } else {
            return err(error.make(error.Kind.Config, "{}:{}: expected 'key = value'", file, line));
        }
        str key = text.trim(l.sub(0, eq));
        str value = text.trim(l.sub(eq + 1, l.len));
        if (key.len == 0) return err(error.make(error.Kind.Config, "{}:{}: missing key before '='", file, line));
        if (value.len == 0) return err(error.make(error.Kind.Config, "{}:{}: '{}' has no value", file, line, key));
        if (text.equals(key, "log.level")) {
            if (seen_level) return err(error.make(error.Kind.Config, "{}:{}: duplicate key 'log.level'", file, line));
            seen_level = true;
            c->log_level = try level_value(value, file, line);
            c->log_level_from = Source.File;
        } else if (text.equals(key, "prefix")) {
            if (seen_prefix) return err(error.make(error.Kind.Config, "{}:{}: duplicate key 'prefix'", file, line));
            seen_prefix = true;
            if (!text.starts_with(value, "/")) {
                return err(error.make(error.Kind.Config, "{}:{}: prefix must be an absolute path", file, line));
            }
            if (!c->prefix.set(value)) {
                return err(error.make(error.Kind.Config, "{}:{}: prefix is longer than {} bytes", file, line, text.FIXED_MAX));
            }
            c->prefix_from = Source.File;
        } else if (text.equals(key, "guest.arch")) {
            if (seen_arch) return err(error.make(error.Kind.Config, "{}:{}: duplicate key 'guest.arch'", file, line));
            seen_arch = true;
            if (!text.equals(value, "x86_64")) {
                return err(error.make(error.Kind.Config, "{}:{}: guest.arch '{}' is not supported (only x86_64)", file, line, value));
            }
            c->guest_arch = GuestArch.X86_64;
            c->guest_arch_from = Source.File;
        } else if (text.equals(key, "applications")) {
            if (seen_apps) return err(error.make(error.Kind.Config, "{}:{}: duplicate key 'applications'", file, line));
            seen_apps = true;
            try check_search(value, file, line);
            if (!c->applications.set(value)) {
                return err(error.make(error.Kind.Config, "{}:{}: applications is longer than {} bytes", file, line, text.FIXED_MAX));
            }
            c->applications_from = Source.File;
        } else if (text.equals(key, "library")) {
            if (seen_library) return err(error.make(error.Kind.Config, "{}:{}: duplicate key 'library'", file, line));
            seen_library = true;
            if (!text.starts_with(value, "/")) {
                return err(error.make(error.Kind.Config, "{}:{}: library must be an absolute path", file, line));
            }
            if (!c->library.set(value)) {
                return err(error.make(error.Kind.Config, "{}:{}: library is longer than {} bytes", file, line, text.FIXED_MAX));
            }
            c->library_from = Source.File;
        } else if (text.equals(key, "macos.version")) {
            if (seen_macos) return err(error.make(error.Kind.Config, "{}:{}: duplicate key 'macos.version'", file, line));
            seen_macos = true;
            if (!valid_macos_version(value)) {
                return err(error.make(error.Kind.Config, "{}:{}: macos.version '{}' is not a version such as 11.6 or 12.0.1", file, line, value));
            }
            bool set = c->macos_version.set(value);
            c->macos_version_from = Source.File;
        } else {
            return err(error.make(error.Kind.Config, "{}:{}: unknown key '{}'", file, line, key));
        }
    }
    return ok();
}

// Reads and applies the file at path. A missing file is an error when
// required, else leaves c unchanged and returns false.
public result<bool, error.Error> load_file(Config& c, str path, bool required) {
    result<String<Heap>, fs.Error> whole = fs.read_to_string(path);
    auto r = whole.as_ref();
    if (r is err(e)) {
        if (e->is_not_found() && !required) return ok(false);
        error.Error fail = error.os(e->code, "cannot read configuration file {}", path);
        fail.kind = error.Kind.Config;
        return err(fail);
    }
    if (r is ok(s)) {
        if (apply_text(c, s->as_str(), path) is err(bad)) return err(bad);
        if (!c->file.set(path)) {
            return err(error.make(error.Kind.Config, "configuration file path is longer than {} bytes", text.FIXED_MAX));
        }
    }
    return ok(true);
}

// The default configuration file into out: <xdg_config>/quasar/quasar.conf,
// else <home>/.config/quasar/quasar.conf; false without either. (An out
// parameter rather than optional<text.Fixed>: see LANGUAGE_DECISIONS.md
// §1.1 on large optionals.)
public bool default_file(optional<str> xdg_config, optional<str> home, text.Fixed& out) {
    out->clear();
    if (xdg_config is some(d)) {
        if (text.starts_with(d, "/") && out->push(d) && out->push("/quasar/quasar.conf")) return true;
        out->clear();
    }
    if (home is some(h)) {
        if (text.starts_with(h, "/") && out->push(h) && out->push("/.config/quasar/quasar.conf")) return true;
        out->clear();
    }
    return false;
}

// QUASAR_MACOS_VERSION: value overrides the macOS version.
public result<void, error.Error> set_macos_version(Config& c, str value) {
    if (!valid_macos_version(value)) {
        return err(error.make(error.Kind.Config, "QUASAR_MACOS_VERSION '{}' is not a version such as 11.6 or 12.0.1", value));
    }
    bool set = c->macos_version.set(value);
    c->macos_version_from = Source.Environment;
    return ok();
}

// QUASAR_LOG or --log-level: value overrides the level.
public result<void, error.Error> set_level(Config& c, str value, Source from) {
    if (log.parse(value) is some(l)) {
        c->log_level = l;
        c->log_level_from = from;
        return ok();
    }
    str what = from == Source.Environment ? "QUASAR_LOG" : "--log-level";
    error.Kind k = from == Source.Environment ? error.Kind.Config : error.Kind.Usage;
    return err(error.make(k, "{} '{}' is not one of error, warn, info, debug, trace", what, value));
}
