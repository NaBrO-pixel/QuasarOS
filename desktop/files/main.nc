// desktop.files.main: quasaros-files, the QuasarOS file manager
// (docs/DESKTOP.md D5, DD-10).
//
//     quasaros-files [FOLDER]
//     quasaros-files --list [--all] FOLDER
//     quasaros-files --open PATH
//     quasaros-files --copy SOURCE... FOLDER
//     quasaros-files --move SOURCE... FOLDER
//     quasaros-files --trash PATH...
//     quasaros-files --new-folder FOLDER NAME
//     quasaros-files --rename PATH NAME
//
// Without an option it opens the window (GTK 4) on FOLDER, by default the
// home folder. A second start while the window is open shows the running
// window instead, on FOLDER when it is given. The options do what the
// window's actions do, without a window, so that scripts and the tests can
// use them; --list writes what the window shows for FOLDER.
//
// Exit status: 0; 1 an action failed (the reason is on standard error);
// 2 usage.
@mode(controlled) module desktop.files.main;
import std.env;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.common.sys;
import desktop.files.model;
import desktop.files.system;
import desktop.files.ui;

constexpr i32 FAILED = 1;
constexpr i32 USAGE = 2;

void usage() {
    io.println("usage: quasaros-files [FOLDER]");
    io.println("       quasaros-files --list [--all] FOLDER");
    io.println("       quasaros-files --open PATH");
    io.println("       quasaros-files --copy SOURCE... FOLDER");
    io.println("       quasaros-files --move SOURCE... FOLDER");
    io.println("       quasaros-files --trash PATH...");
    io.println("       quasaros-files --new-folder FOLDER NAME");
    io.println("       quasaros-files --rename PATH NAME");
    io.println("");
    io.println("The QuasarOS file manager. Opening a macOS application (NAME.app) runs it");
    io.println("with Quasar; other files open in the default application for their type.");
    io.println("");
    io.println("  --list FOLDER     write what the window shows for FOLDER (--all: hidden");
    io.println("                    files too): kind, name, size, modified, description");
    io.println("  --open PATH       open PATH as a double click does");
    io.println("  --copy, --move    copy or move SOURCEs into FOLDER; a name that is taken");
    io.println("                    gets a copy name: \"a (copy).txt\"");
    io.println("  --trash PATH...   move PATHs to the trash");
    io.println("  --new-folder FOLDER NAME, --rename PATH NAME");
    io.println("  -h, --help        print this text");
}

String<Heap> owned(str s) { return String::<Heap>.from(s, Heap.new()); }

str<'static> home() {
    if (sys.env("HOME") is some(h)) return h;
    return "/";
}

// path as an absolute, normal path (relative to the current directory).
String<Heap> absolute(str path) {
    String<Heap> c = sys.cwd();
    return model.resolve(path, home(), c.as_str());
}

i32 fail(str what, str why) {
    io.eprintln("quasaros-files: {}: {}", what, why);
    return FAILED;
}

i32 list(str folder, bool all) {
    String<Heap> dir = absolute(folder);
    Vec<model.Entry, Heap> es = Vec::<model.Entry, Heap>.with(Heap.new());
    i32 r = system.read_dir(dir.as_str(), all, &mut es);
    if (r != 0) return fail(folder, sys.describe(-r));
    for (usize i = 0; i < es.len(); i++) {
        const model.Entry& e = es.at(i);
        String<Heap> size = owned("");
        if (e->kind == model.FILE) size = model.human_size(e->size);
        String<Heap> when = sys.local_time(e->mtime, "%Y-%m-%d %H:%M");
        String<Heap> d = system.describe(e);
        io.println("{}\t{}\t{}\t{}\t{}", model.kind_word(e->kind), e->name.as_str(), size.as_str(), when.as_str(),
                   d.as_str());
    }
    return 0;
}

i32 open(str path) {
    String<Heap> p = absolute(path);
    sys.Info info = sys.Info{.mode = 0, .size = 0, .mtime = 0};
    i32 r = sys.file_info(p.as_str(), true, &mut info);
    if (r != 0) return fail(path, sys.describe(-r));
    String<Heap> m = owned("");
    i32 st = 0;
    if (sys.is_dir(info.mode)) {
        String<Heap> plist = model.join(p.as_str(), "Contents/Info.plist");
        if (!model.bundle_name(model.base(p.as_str())) || !sys.exists(plist.as_str())) {
            Vec<String<Heap>, Heap> args = Vec::<String<Heap>, Heap>.with(Heap.new());
            args.push(owned("quasaros-files"));
            args.push(owned(p.as_str()));
            return ui.run(&args);
        }
        st = system.run_bundle(p.as_str(), &mut m);
    } else if (sys.is_file(info.mode)) {
        st = system.open_file(p.as_str(), &mut m);
    } else {
        return fail(path, "not a file, folder or application");
    }
    if (st != 0) return fail(path, m.as_str());
    io.println("{}", m.as_str());
    return 0;
}

// Copies or moves sources into folder dest, as the window's Paste does.
i32 paste(const Vec<String<Heap>, Heap>& args, bool move) {
    String<Heap> dest = absolute(args->at(args->len() - 1)->as_str());
    sys.Info info = sys.Info{.mode = 0, .size = 0, .mtime = 0};
    i32 r = sys.file_info(dest.as_str(), true, &mut info);
    if (r != 0) return fail(args->at(args->len() - 1)->as_str(), sys.describe(-r));
    if (!sys.is_dir(info.mode)) return fail(args->at(args->len() - 1)->as_str(), "not a folder");
    Vec<String<Heap>, Heap> sources = Vec::<String<Heap>, Heap>.with(Heap.new());
    Vec<bool, Heap> dirs = Vec::<bool, Heap>.with(Heap.new());
    for (usize i = 0; i + 1 < args->len(); i++) {
        String<Heap> s = absolute(args->at(i)->as_str());
        sys.Info si = sys.Info{.mode = 0, .size = 0, .mtime = 0};
        if (sys.file_info(s.as_str(), false, &mut si) != 0) return fail(args->at(i)->as_str(), "no such file or folder");
        sys.Info fi = sys.Info{.mode = 0, .size = 0, .mtime = 0};
        bool dir = !sys.is_link(si.mode) && sys.file_info(s.as_str(), true, &mut fi) == 0 && sys.is_dir(fi.mode);
        sources.push(owned(s.as_str()));
        dirs.push(dir);
    }
    Vec<String<Heap>, Heap> taken = Vec::<String<Heap>, Heap>.with(Heap.new());
    r = sys.names(dest.as_str(), &mut taken);
    if (r != 0) return fail(dest.as_str(), sys.describe(-r));
    Vec<model.Step, Heap> steps = Vec::<model.Step, Heap>.with(Heap.new());
    str bad = model.plan_paste(&sources, &dirs, dest.as_str(), move, &taken, &mut steps);
    if (bad.len > 0) return fail(move ? "move" : "copy", bad);
    i32 st = 0;
    for (usize i = 0; i < steps.len(); i++) {
        const model.Step& s = steps.at(i);
        Vec<String<Heap>, Heap> cmd = system.step_command(move, s->from.as_str(), s->to.as_str());
        String<Heap> err = owned("");
        i32 rc = system.run_wait(&cmd, &mut err);
        if (rc != 0) {
            String<Heap> why = owned(cmd.at(0)->as_str());
            why.push_str(rc < 0 ? " could not be started" : " failed");
            if (err.len() > 0) { why.push_str(": "); why.push_str(model.trim_end(err.as_str())); }
            st = fail(s->from.as_str(), why.as_str());
        }
    }
    return st;
}

i32 trash(const Vec<String<Heap>, Heap>& paths) {
    i32 st = 0;
    for (usize i = 0; i < paths->len(); i++) {
        String<Heap> p = absolute(paths->at(i)->as_str());
        if (!sys.exists(p.as_str())) { st = fail(paths->at(i)->as_str(), "no such file or folder"); continue; }
        String<Heap> why = system.trash(p.as_str());
        if (why.len() > 0) st = fail(paths->at(i)->as_str(), why.as_str());
    }
    return st;
}

i32 run() {
    usize n = env.args_len();
    Vec<String<Heap>, Heap> rest = Vec::<String<Heap>, Heap>.with(Heap.new());
    str mode = "";
    bool all = false;
    for (usize i = 1; i < n; i++) {
        str<'static> a = env.arg(i).unwrap();
        if (a == "-h" || a == "--help") { usage(); return 0; }
        if (a == "--all") { all = true; continue; }
        if (a == "--list" || a == "--open" || a == "--copy" || a == "--move" || a == "--trash" ||
            a == "--new-folder" || a == "--rename") {
            if (mode.len > 0) {
                io.eprintln("quasaros-files: error: {} and {} exclude each other", mode, a);
                return USAGE;
            }
            mode = a;
            continue;
        }
        if (a == "--") {
            for (usize k = i + 1; k < n; k++) rest.push(owned(env.arg(k).unwrap()));
            break;
        }
        if (a.len > 1 && a[0] == '-') {
            io.eprintln("quasaros-files: error: unknown option '{}'; run 'quasaros-files --help'", a);
            return USAGE;
        }
        rest.push(owned(a));
    }
    if (all && mode != "--list") {
        io.eprintln("quasaros-files: error: --all goes with --list");
        return USAGE;
    }
    usize k = rest.len();
    if (mode == "--list") {
        if (k != 1) { io.eprintln("quasaros-files: error: --list needs one FOLDER"); return USAGE; }
        return list(rest.at(0)->as_str(), all);
    }
    if (mode == "--open") {
        if (k != 1) { io.eprintln("quasaros-files: error: --open needs one PATH"); return USAGE; }
        return open(rest.at(0)->as_str());
    }
    if (mode == "--copy" || mode == "--move") {
        if (k < 2) { io.eprintln("quasaros-files: error: {} needs SOURCE... FOLDER", mode); return USAGE; }
        return paste(&rest, mode == "--move");
    }
    if (mode == "--trash") {
        if (k < 1) { io.eprintln("quasaros-files: error: --trash needs PATH..."); return USAGE; }
        return trash(&rest);
    }
    if (mode == "--new-folder" || mode == "--rename") {
        if (k != 2) {
            io.eprintln("quasaros-files: error: {} needs {} NAME", mode, mode == "--rename" ? "PATH" : "FOLDER");
            return USAGE;
        }
        String<Heap> p = absolute(rest.at(0)->as_str());
        String<Heap> why = mode == "--rename" ? system.rename(p.as_str(), rest.at(1)->as_str())
                                              : system.new_folder(p.as_str(), rest.at(1)->as_str());
        if (why.len() > 0) return fail(rest.at(0)->as_str(), why.as_str());
        return 0;
    }
    if (k > 1) { io.eprintln("quasaros-files: error: one FOLDER at most"); return USAGE; }
    Vec<String<Heap>, Heap> args = Vec::<String<Heap>, Heap>.with(Heap.new());
    args.push(owned("quasaros-files"));
    if (k == 1) {
        String<Heap> p = absolute(rest.at(0)->as_str());
        args.push(owned(p.as_str()));
    }
    return ui.run(&args);
}

int main(void) {
    return run();
}
