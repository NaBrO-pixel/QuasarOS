// emulator.cli.main: the `quasar` command (docs/ARCHITECTURE.md §8).
//
//     quasar [--config FILE] [--log-level LEVEL] [-v...] [-q] COMMAND
//
@mode(controlled) module emulator.cli.main;
import std.env;
import std.io;
import std.process;
import emulator.core.config;
import emulator.core.error;
import emulator.core.log;
import emulator.core.text;
import emulator.core.version;
import emulator.system.host;
import emulator.cli.deps;
import emulator.cli.sdk;
import emulator.cli.doctor;
import emulator.cli.inspect;
import emulator.loader.bundle;
import emulator.loader.launch;
import emulator.loader.registry;
import emulator.system.dirs;
import emulator.system.mapfile;
import emulator.runtime.sysinfo;
import emulator.libraries.foundation;
import emulator.cocoa.workspace;
import alloc.vec.{Vec};
import std.heap.{Heap};
import emulator.buildinfo;

struct Options {
    optional<str<'static>> config;
    optional<str<'static>> level;
    u8 verbose;
    bool quiet;
    usize command; // index of the command in argv; 0 when there is none
}

void usage() {
    io.println("usage: quasar [options] <command>");
    io.println("");
    io.println("Commands:");
    io.println("  info       version, build, host and the status of each subsystem");
    io.println("  inspect [--symbols] [--objc] [--arch NAME] PATH");
    io.println("             describe a Mach-O file or .app bundle: architectures, header,");
    io.println("             load commands, segments, dependencies, symbols, Objective-C metadata");
    io.println("  run PATH [ARGS...]");
    io.println("             run a command-line x86_64 Mach-O program (or a bundle's executable);");
    io.println("             only programs within the documented subset load (docs/LOADING.md,");
    io.println("             docs/RUNTIME.md)");
    io.println("  list [--tsv]");
    io.println("             list the installed applications: the .app bundles in the");
    io.println("             applications directories (see `quasar config`)");
    io.println("  open NAME [ARGS...]");
    io.println("             run the installed application whose bundle name or identifier");
    io.println("             is NAME, the first in search order");
    io.println("  deps [--survey] PATH");
    io.println("             report a program's libraries and imported symbols, and whether");
    io.println("             Quasar provides each (exit status 5 if something is missing);");
    io.println("             --survey also takes a dylib, loads nothing and lists every");
    io.println("             problem instead of stopping at the first");
    io.println("  doctor     check that this host provides what Quasar needs");
    io.println("  config     show the effective configuration and where each value came from");
    io.println("  version    print the version");
    io.println("  help       print this text");
    io.println("");
    io.println("  sdk info | symbols LIBRARY | stubs DIR");
    io.println("             the SDK's libraries and symbols; write its link stubs (docs/SDK.md)");
    io.println("");
    io.println("Options:");
    io.println("  --config FILE       read FILE instead of the default configuration file");
    io.println("  --log-level LEVEL   error, warn, info, debug or trace");
    io.println("  -v, -vv, -q         more output (info, debug) / errors only");
    io.println("  -h, --help          print this text");
    io.println("  --version           print the version");
}

// "-v", "-vv", ...
bool all_v(str a) {
    if (a.len < 2 || a[0] != '-') return false;
    for (usize k = 1; k < a.len; k++) {
        if (a[k] != 'v') return false;
    }
    return true;
}

result<Options, error.Error> parse_options() {
    Options o = Options{.config = none, .level = none, .verbose = 0, .quiet = false, .command = 0};
    usize n = env.args_len();
    usize i = 1;
    while (i < n) {
        str<'static> a = env.arg(i).unwrap();
        if (a.len == 0 || a[0] != '-') {
            o.command = i;
            return ok(o);
        }
        if (text.equals(a, "--config") || text.equals(a, "--log-level")) {
            if (i + 1 >= n) return err(error.make(error.Kind.Usage, "{} needs a value", a));
            str<'static> v = env.arg(i + 1).unwrap();
            if (text.equals(a, "--config")) { o.config = some(v); } else { o.level = some(v); }
            i = i + 2;
            continue;
        }
        if (text.starts_with(a, "--config=")) {
            o.config = some(a.sub(9, a.len));
        } else if (text.starts_with(a, "--log-level=")) {
            o.level = some(a.sub(12, a.len));
        } else if (all_v(a)) {
            for (usize k = 1; k < a.len; k++) {
                if (o.verbose < 4) o.verbose++;
            }
        } else if (text.equals(a, "-q")) {
            o.quiet = true;
        } else if (text.equals(a, "-h") || text.equals(a, "--help")) {
            o.command = i; // handled as `help`
            return ok(o);
        } else if (text.equals(a, "--version")) {
            o.command = i;
            return ok(o);
        } else {
            return err(error.make(error.Kind.Usage, "unknown option '{}'", a));
        }
        i++;
    }
    return ok(o);
}

optional<str> nonempty(optional<str<'static>> v) {
    if (v is some(s)) {
        if (s.len > 0) return some(s);
    }
    return none;
}

// Defaults, then the configuration file, then QUASAR_LOG, then options;
// the applications search path defaults from the prefix and the program's
// location.
// (c is an out parameter rather than a result payload: LANGUAGE_DECISIONS.md §1.1.)
result<void, error.Error> load(const Options& o, config.Config& c) {
    *c = config.defaults(nonempty(host.env("XDG_DATA_HOME")), nonempty(host.env("HOME")));
    if (o->config is some(p)) {
        if (p.len == 0) return err(error.make(error.Kind.Usage, "--config needs a file name"));
        if (config.load_file(c, p, true) is err(e)) return err(e);
    } else if (nonempty(host.env("QUASAR_CONFIG")) is some(p)) {
        if (config.load_file(c, p, true) is err(e)) return err(e);
    } else {
        text.Fixed f = text.Fixed.empty();
        if (config.default_file(nonempty(host.env("XDG_CONFIG_HOME")), nonempty(host.env("HOME")), &mut f)) {
            if (config.load_file(c, f.as_str(), false) is err(e)) return err(e);
        }
    }
    if (nonempty(host.env("QUASAR_LOG")) is some(v)) {
        if (config.set_level(c, v, config.Source.Environment) is err(e)) return err(e);
    }
    if (nonempty(host.env("QUASAR_MACOS_VERSION")) is some(v)) {
        if (config.set_macos_version(c, v) is err(e)) return err(e);
    }
    if (o->level is some(v)) {
        if (config.set_level(c, v, config.Source.CommandLine) is err(e)) return err(e);
    }
    if (o->quiet) {
        c->log_level = log.Level.Error;
        c->log_level_from = config.Source.CommandLine;
    } else if (o->verbose > 0) {
        u8 r = log.rank(c->log_level) + o->verbose;
        c->log_level = log.from_rank(r > 4 ? 4 : r);
        c->log_level_from = config.Source.CommandLine;
    }
    // FD-4: ~/Library is <prefix>/Library unless configured.
    if (c->library.is_empty() && !c->prefix.is_empty()) {
        if (!(c->library.push(c->prefix.as_str()) && c->library.push("/Library"))) {
            return err(error.make(error.Kind.Config, "the default library directory is longer than {} bytes", text.FIXED_MAX));
        }
    }
    if (c->applications.is_empty()) {
        text.Fixed exe = text.Fixed.empty();
        if (!dirs.self_exe(&mut exe)) exe.clear();
        if (!registry.default_search(c->prefix.as_str(), exe.as_str(), &mut c->applications)) {
            return err(error.make(error.Kind.Config, "the default applications search path is longer than {} bytes", text.FIXED_MAX));
        }
    }
    return ok();
}

void print_version() {
    io.println("quasar {} (development phase {} of 8)", version.label(), version.PHASE);
}

void cmd_info(const config.Config& c) {
    print_version();
    io.println("Built with {}", buildinfo.novac_version());
    io.println("");
    io.println("Host");
    bool x86 = false;
    if (host.uname_info() is ok(u)) {
        io.println("  system:   {} {}", u.sysname(), u.release());
        io.println("  machine:  {}", u.machine());
        x86 = text.equals(u.machine(), "x86_64");
    } else {
        io.println("  system:   unknown (uname failed)");
    }
    io.println("  glibc:    {}", host.glibc_version());
    io.println("");
    io.println("Guest support");
    io.println("  x86_64 Mach-O:  native execution {}; command-line programs within the loading subset run",
               x86 ? "is possible on this host" : "is not possible on this host");
    io.println("  arm64 Mach-O:   not supported");
    io.println("  frameworks:     C-function subsets of CoreFoundation, Foundation, CoreGraphics, ImageIO, AppKit");
    io.println("  Objective-C:    classes, messages, NSObject, ARC, blocks, exceptions; a subset of Foundation (docs/FOUNDATION.md)");
    io.println("  applications:   none (no AppKit classes yet: docs/FOUNDATION.md)");
    io.println("");
    io.println("Subsystems");
    io.println("  core       implemented: configuration, logging, errors");
    io.println("  macho      implemented: inspection of Mach-O files (`quasar inspect`)");
    io.println("  system     implemented: host probes (see `quasar doctor`)");
    io.println("  cli        implemented: help, version, info, doctor, config, inspect, run, list,");
    io.println("             open, deps, sdk");
    io.println("  cpu        implemented: native guest calls, fault capture, %gs, Darwin syscall trap");
    io.println("  memory     implemented: guest address space (__PAGEZERO, commpage, regions, stacks)");
    io.println("  loader     implemented: Mach-O loading and linking, a libSystem subset (docs/LOADING.md)");
    io.println("  runtime    implemented: files, errno, time, system information, signals, threads,");
    io.println("             a subset of Darwin system calls (docs/RUNTIME.md)");
    io.println("  libraries  partial: CoreFoundation and Foundation C APIs (docs/FRAMEWORKS.md)");
    io.println("  cocoa      partial: AppKit's NSBeep; classes need the Objective-C runtime");
    io.println("  graphics   partial: CoreGraphics geometry and bitmap contexts");
    io.println("  sdk        implemented: link stubs, headers, NovaC bindings, samples (docs/SDK.md)");
    io.println("");
    io.println("Configuration");
    io.println("  file:     {}", c->file.is_empty() ? "none" : c->file.as_str());
    io.println("  prefix:   {}", c->prefix.is_empty() ? "not set" : c->prefix.as_str());
}

void cmd_config(const config.Config& c) {
    io.println("# file: {}", c->file.is_empty() ? "none" : c->file.as_str());
    io.println("log.level = {}    # {}", log.name(c->log_level), config.source_name(c->log_level_from));
    if (c->prefix.is_empty()) {
        io.println("# prefix is not set (no absolute HOME or XDG_DATA_HOME)");
    } else {
        io.println("prefix = {}    # {}", c->prefix.as_str(), config.source_name(c->prefix_from));
    }
    io.println("guest.arch = {}    # {}", config.arch_name(c->guest_arch), config.source_name(c->guest_arch_from));
    if (c->applications.is_empty()) {
        io.println("# applications is not set (no prefix and no installation directory)");
    } else {
        io.println("applications = {}    # {}", c->applications.as_str(), config.source_name(c->applications_from));
    }
    if (c->library.is_empty()) {
        io.println("# library is not set (no prefix): ~/Library is $HOME/Library");
    } else {
        io.println("library = {}    # {}", c->library.as_str(), config.source_name(c->library_from));
    }
    io.println("macos.version = {}    # {}", c->macos_version.as_str(), config.source_name(c->macos_version_from));
}

// The arguments of `inspect`, from argv index first on.
result<inspect.Options, error.Error> inspect_options(usize first) {
    inspect.Options io2 = inspect.Options{.symbols = false, .objc = false, .arch = none, .path = ""};
    bool have_path = false;
    usize n = env.args_len();
    usize i = first;
    while (i < n) {
        str<'static> a = env.arg(i).unwrap();
        if (text.equals(a, "--symbols")) {
            io2.symbols = true;
        } else if (text.equals(a, "--objc")) {
            io2.objc = true;
        } else if (text.equals(a, "--arch")) {
            if (i + 1 >= n) return err(error.make(error.Kind.Usage, "--arch needs a value"));
            io2.arch = env.arg(i + 1);
            i++;
        } else if (text.starts_with(a, "--arch=")) {
            io2.arch = some(a.sub(7, a.len));
        } else if (a.len > 1 && a[0] == '-') {
            return err(error.make(error.Kind.Usage, "inspect: unknown option '{}'", a));
        } else {
            if (have_path) return err(error.make(error.Kind.Usage, "inspect takes one path"));
            io2.path = a;
            have_path = true;
        }
        i++;
    }
    if (!have_path) return err(error.make(error.Kind.Usage, "inspect needs a path: quasar inspect [--symbols] [--objc] [--arch NAME] PATH"));
    return ok(io2);
}

// `quasar list [--tsv]`.
i32 cmd_list(const config.Config& c, usize first) {
    bool tsv = false;
    for (usize i = first; i < env.args_len(); i++) {
        str a = env.arg(i).unwrap();
        if (text.equals(a, "--tsv")) { tsv = true; continue; }
        return fail(error.make(error.Kind.Usage, "list: unknown argument '{}'; usage: quasar list [--tsv]", a));
    }
    Vec<registry.App, Heap> apps = Vec::<registry.App, Heap>.with(Heap.new());
    if (registry.scan(c->applications.as_str(), &mut apps) is err(e)) return fail(e);
    if (tsv) {
        for (usize i = 0; i < apps.len(); i++) {
            const registry.App& a = apps.at(i);
            io.println("{}\t{}\t{}\t{}\t{}\t{}\t{}", a->name.as_str(), a->id.as_str(), a->version.as_str(),
                       a->shadowed ? "shadowed" : a->status, a->path.as_str(), a->exe.as_str(),
                       a->graphical ? "graphical" : "command-line");
        }
        return 0;
    }
    if (apps.len() == 0) {
        io.println("No applications installed (searched: {})", c->applications.is_empty() ? "nothing" : c->applications.as_str());
        return 0;
    }
    usize wn = 4;
    usize wv = 7;
    usize wi = 10;
    for (usize i = 0; i < apps.len(); i++) {
        const registry.App& a = apps.at(i);
        if (a->name.len() > wn) wn = a->name.len();
        if (a->version.len() > wv) wv = a->version.len();
        if (a->id.len() > wi) wi = a->id.len();
    }
    io.println("{:<*}  {:<*}  {:<*}  {}", wn, "NAME", wv, "VERSION", wi, "IDENTIFIER", "STATUS");
    for (usize i = 0; i < apps.len(); i++) {
        const registry.App& a = apps.at(i);
        str v = a->version.len() > 0 ? a->version.as_str() : "-";
        str id = a->id.len() > 0 ? a->id.as_str() : "-";
        str st = a->shadowed ? "shadowed by an earlier application" : a->status;
        io.println("{:<*}  {:<*}  {:<*}  {}", wn, a->name.as_str(), wv, v, wi, id, st);
        io.println("  {}", a->path.as_str());
    }
    return 0;
}

// `quasar open NAME [ARGS...]`.
i32 cmd_open(const config.Config& c, usize first) {
    usize n = env.args_len();
    if (first >= n) return fail(error.make(error.Kind.Usage, "open needs an application: quasar open NAME [ARGS...]"));
    str<'static> want = env.arg(first).unwrap();
    if (want.len == 0) return fail(error.make(error.Kind.Usage, "open needs an application name"));
    Vec<registry.App, Heap> apps = Vec::<registry.App, Heap>.with(Heap.new());
    if (registry.scan(c->applications.as_str(), &mut apps) is err(e)) return fail(e);
    usize at = 0;
    if (registry.find(&apps, want) is some(i)) { at = i; } else {
        return fail(error.make(error.Kind.Usage, "no installed application is named '{}' (see 'quasar list')", want));
    }
    const registry.App& a = apps.at(at);
    log.info("opening {}", a->path.as_str());
    if (!a->runnable) {
        return fail(error.make(error.Kind.Unsupported, "{}: {}", a->path.as_str(), a->status));
    }
    Vec<str<'static>, Heap> args = Vec::<str<'static>, Heap>.with(Heap.new());
    for (usize i = first + 1; i < n; i++) args.push(env.arg(i).unwrap());
    auto r = launch.run(a->exe.as_str(), args.as_slice());
    if (r is err(e)) return fail(e);
    return r.unwrap();
}

i32 fail(error.Error e) {
    log.error("{}", e);
    return e.exit_status();
}

// `quasar run PATH [ARGS...]`, from argv index first on. Everything after
// PATH is the program's, options included.
i32 cmd_run(usize first) {
    usize n = env.args_len();
    if (first >= n) return fail(error.make(error.Kind.Usage, "run needs a program: quasar run PATH [ARGS...]"));
    str<'static> path = env.arg(first).unwrap();
    text.Fixed exe = text.Fixed.empty();
    exe.set(path);
    auto k = mapfile.kind_of(path);
    if (k is err(e)) return fail(e);
    if (k.unwrap() == mapfile.Kind.Missing) return fail(error.make(error.Kind.Usage, "{}: no such file", path));
    if (k.unwrap() == mapfile.Kind.Directory) {
        auto b = bundle.executable(path, &mut exe);
        if (b is err(e)) return fail(e);
        if (!b.unwrap()) return fail(error.make(error.Kind.Unsupported, "{} is a directory without Contents/Info.plist, not an application bundle", path));
    }
    Vec<str<'static>, Heap> args = Vec::<str<'static>, Heap>.with(Heap.new());
    for (usize i = first + 1; i < n; i++) args.push(env.arg(i).unwrap());
    auto r = launch.run(exe.as_str(), args.as_slice());
    if (r is err(e)) return fail(e);
    return r.unwrap();
}

// `quasar deps PATH` (a program or a bundle).
i32 cmd_deps(usize first) {
    usize n = env.args_len();
    bool survey = false;
    if (first < n && text.equals(env.arg(first).unwrap(), "--survey")) {
        survey = true;
        first++;
    }
    if (first >= n) return fail(error.make(error.Kind.Usage, "deps needs a program: quasar deps [--survey] PATH"));
    if (first + 1 < n) return fail(error.make(error.Kind.Usage, "deps takes one path"));
    str<'static> path = env.arg(first).unwrap();
    text.Fixed exe = text.Fixed.empty();
    exe.set(path);
    auto k = mapfile.kind_of(path);
    if (k is err(e)) return fail(e);
    if (k.unwrap() == mapfile.Kind.Missing) return fail(error.make(error.Kind.Usage, "{}: no such file", path));
    if (k.unwrap() == mapfile.Kind.Directory) {
        auto b = bundle.executable(path, &mut exe);
        if (b is err(e)) return fail(e);
        if (!b.unwrap()) return fail(error.make(error.Kind.Unsupported, "{} is a directory without Contents/Info.plist, not an application bundle", path));
    }
    auto r = survey ? deps.survey(exe.as_str()) : deps.run(exe.as_str());
    if (r is err(e)) return fail(e);
    return r.unwrap();
}

i32 run() {
    Options o = Options{.config = none, .level = none, .verbose = 0, .quiet = false, .command = 0};
    auto parsed = parse_options();
    if (parsed is ok(v)) { o = v; }
    if (parsed is err(e)) {
        log.error("{}", e);
        log.error("run 'quasar help' for usage");
        return e.exit_status();
    }
    if (o.command == 0) {
        usage();
        return error.exit_status_of(error.Kind.Usage);
    }
    str<'static> cmd = env.arg(o.command).unwrap();
    usize extra = env.args_len() - o.command - 1;
    if (text.equals(cmd, "help") || text.equals(cmd, "-h") || text.equals(cmd, "--help")) {
        usage();
        return 0;
    }
    if (text.equals(cmd, "version") || text.equals(cmd, "--version")) {
        if (extra > 0) return fail(error.make(error.Kind.Usage, "'version' takes no arguments"));
        print_version();
        return 0;
    }
    bool known = text.equals(cmd, "info") || text.equals(cmd, "doctor") || text.equals(cmd, "config") || text.equals(cmd, "inspect")
        || text.equals(cmd, "run") || text.equals(cmd, "deps") || text.equals(cmd, "sdk")
        || text.equals(cmd, "list") || text.equals(cmd, "open");
    if (!known) {
        return fail(error.make(error.Kind.Usage, "unknown command '{}'; run 'quasar help'", cmd));
    }

    config.Config c = config.defaults(none, none);
    if (load(&o, &mut c) is err(e)) return fail(e);
    log.set_level(c.log_level);
    log.debug("log level {} ({})", log.name(c.log_level), config.source_name(c.log_level_from));
    log.debug("configuration file: {}", c.file.is_empty() ? "none" : c.file.as_str());

    if (text.equals(cmd, "inspect")) {
        auto io_opts = inspect_options(o.command + 1);
        if (io_opts is err(e)) return fail(e);
        inspect.Options io2 = io_opts.unwrap();
        return inspect.run(&io2);
    }
    sysinfo.set_product_version(c.macos_version.as_str());
    foundation.set_library(c.library.as_str());
    workspace.set_applications(c.applications.as_str());
    if (text.equals(cmd, "run")) return cmd_run(o.command + 1);
    if (text.equals(cmd, "deps")) return cmd_deps(o.command + 1);
    if (text.equals(cmd, "list")) return cmd_list(&c, o.command + 1);
    if (text.equals(cmd, "open")) return cmd_open(&c, o.command + 1);
    if (text.equals(cmd, "sdk")) {
        Vec<str<'static>, Heap> args = Vec::<str<'static>, Heap>.with(Heap.new());
        for (usize i = o.command + 1; i < env.args_len(); i++) args.push(env.arg(i).unwrap());
        auto r = sdk.run(args.as_slice());
        if (r is err(e)) return fail(e);
        return r.unwrap();
    }
    if (extra > 0) return fail(error.make(error.Kind.Usage, "'{}' takes no arguments", cmd));
    if (text.equals(cmd, "info")) {
        cmd_info(&c);
        return 0;
    }
    if (text.equals(cmd, "config")) {
        cmd_config(&c);
        return 0;
    }
    doctor.Tally t = doctor.run(&c);
    io.println("");
    io.println("{} passed, {} warnings, {} failed", t.ok, t.warn, t.fail);
    return t.fail > 0 ? error.exit_status_of(error.Kind.Check) : 0;
}

int main(void) {
    return run();
}
