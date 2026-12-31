// emulator.cli.deps: `quasar deps PATH` (docs/RUNTIME.md §9).
//
// Loads a program the way `run` would, without running it or applying its
// fixups, and reports each image's dependencies and every symbol it
// imports, with what provides it: Quasar's libSystem subset (and whether
// Quasar implements the function or binds it to glibc), one of Quasar's
// framework subsets (docs/FRAMEWORKS.md), another loaded image, or nothing. Exit status 0 when everything the program needs is
// there, 5 when something is missing; a program that cannot be loaded at
// all fails as `run` would.
@mode(controlled) module emulator.cli.deps;
import std.io;
import emulator.core.error;
import emulator.core.log;
import emulator.memory.space;
import emulator.system.host;
import emulator.loader.image;
import emulator.loader.libsystem;
import emulator.libraries.frameworks;

struct Tally {
    const image.Process* p;
    u32 idx;
    u32 missing;
    u32 weak_missing;
}

// Prints an available import and what provides it (by its library ordinal).
void print_found(const image.Process& p, u32 idx, const image.Import& im) {
    const image.Image& m = &p->images[idx];
    i64 ord = im->ordinal;
    if (ord > 0 && ord <= i64(m->ndeps)) {
        i32 d = m->deps[usize(ord - 1)];
        if (d >= 0) {
            io.println("    {}  {}", im->name, p->images[u32(d)].path());
            return;
        }
        if (image.is_framework_dep(d)) {
            io.println("    {}  {} (Quasar)", im->name, frameworks.name(image.framework_of(d)));
            return;
        }
        if (d == image.DEP_LIBOBJC) {
            io.println("    {}  libobjc (Quasar)", im->name);
            return;
        }
        if (libsystem.provider(im->name) is some(v)) {
            io.println("    {}  libSystem ({})", im->name, v);
            return;
        }
        io.println("    {}  libSystem", im->name);
        return;
    }
    if (ord == 0) {
        io.println("    {}  this image", im->name);
    } else if (ord == -1) {
        io.println("    {}  the executable", im->name);
    } else {
        io.println("    {}  first image that defines it (flat namespace or weak definition)", im->name);
    }
}

void report(u64 ctx, image.Import im) {
    unsafe {
        Tally& t = &mut *ptr_from_addr::<Tally>(usize(ctx));
        const image.Process& p = &*t->p;
        if (im.address.is_some()) {
            print_found(p, t->idx, &im);
        } else if (im.weak) {
            t->weak_missing++;
            io.println("    {}  missing (weak: bound to 0)", im.name);
        } else {
            t->missing++;
            io.println("    {}  MISSING", im.name);
        }
    }
}

public result<i32, error.Error> run(str path) {
    if (!space.ready()) {
        u64 min = try host.mmap_min_addr();
        try host.ensure_fixed_free(space.COMMPAGE, usize(space.COMMPAGE_SIZE), "commpage");
        try space.init(min);
    }
    image.Process p = image.empty();
    try image.open_all(&mut p, path);
    Tally t = Tally{.p = &p, .idx = 0, .missing = 0, .weak_missing = 0};
    for (u32 i = 0; i < p.count; i++) {
        const image.Image& m = &p.images[i];
        io.println("{} ({})", m->path(), i == 0 ? "executable" : "dynamic library");
        for (u32 k = 0; k < m->ndeps; k++) {
            str<'static> name = try image.dependency_name(m, k);
            i32 d = m->deps[k];
            str<'static> weak = image.dependency_weak(m, k) ? " (weak)" : "";
            if (d == image.DEP_LIBSYSTEM) {
                io.println("  needs {}{}: Quasar's libSystem subset", name, weak);
            } else if (image.is_framework_dep(d)) {
                io.println("  needs {}{}: Quasar's {} subset", name, weak, frameworks.name(image.framework_of(d)));
            } else if (d == image.DEP_LIBOBJC) {
                io.println("  needs {}{}: Quasar's Objective-C runtime", name, weak);
            } else if (d == image.DEP_MISSING) {
                io.println("  needs {}{}: not found (its symbols resolve to 0)", name, weak);
            } else {
                io.println("  needs {}{}: {}", name, weak, p.images[u32(d)].path());
            }
        }
        t.idx = i;
        u32 before = t.missing;
        io.println("  imports:");
        u32 n = try image.imports(&p, i, u64(addr(&mut t)), report);
        if (n == 0) io.println("    none");
        log.debug("{}: {} imports, {} missing", m->path(), n, t.missing - before);
    }
    io.println("");
    if (t.missing > 0) {
        io.println("Result: cannot run: {} symbol{} missing", t.missing, t.missing == 1 ? " is" : "s are");
        return ok(error.exit_status_of(error.Kind.Unsupported));
    }
    if (t.weak_missing > 0) {
        io.println("Result: everything needed is available ({} weak symbol{} missing)", t.weak_missing, t.weak_missing == 1 ? " is" : "s are");
    } else {
        io.println("Result: everything needed is available");
    }
    return ok(0);
}

// ---- quasar deps --survey -------------------------------------------------------------
//
// The whole dependency closure of a program or dylib, without loading it:
// for each image, how it starts, what loading would refuse, each
// dependency and whether Quasar serves it, and only the imports nothing
// provides (docs/REAL_APPLICATIONS.md R1). Exit status 0 when the program
// could load, 5 otherwise.

struct Survey {
    const image.Process* p;
    u32 idx;
    u32 imports;
    u32 missing;
    u32 weak_missing;
    u32 unsupported;
}

// The install name of the library a bind with ordinal ord names.
str<'static> library_of(const image.Process& p, u32 idx, i64 ord) {
    const image.Image& m = &p->images[idx];
    if (ord > 0 && ord <= i64(m->ndeps)) {
        if (image.dependency_name(m, u32(ord - 1)) is ok(n)) return n;
        return "?";
    }
    if (ord == 0) return "this image";
    if (ord == -1) return "the executable";
    return "any image (flat namespace or weak definition)";
}

void survey_one(u64 ctx, image.Import im) {
    unsafe {
        Survey& s = &mut *ptr_from_addr::<Survey>(usize(ctx));
        const image.Process& p = &*s->p;
        s->imports++;
        if (im.address.is_some()) return;
        str<'static> lib = library_of(p, s->idx, im.ordinal);
        if (im.unsupported) {
            s->unsupported++;
            io.println("    UNSUPPORTED {} ({}: a re-export, resolver or thread-local export)", im.name, lib);
        } else if (im.weak) {
            s->weak_missing++;
            io.println("    missing (weak, bound to 0) {} ({})", im.name, lib);
        } else {
            s->missing++;
            io.println("    MISSING {} ({})", im.name, lib);
        }
    }
}

void print_refusals(u32 r) {
    if ((r & image.R_UNIXTHREAD) != 0) io.println("  refused: starts through LC_UNIXTHREAD (a static or pre-10.8 program); only LC_MAIN programs load");
    if ((r & image.R_NO_ENTRY) != 0) io.println("  refused: no entry point (LC_MAIN)");
    if ((r & image.R_TLV) != 0) io.println("  refused: thread-local variables");
    if ((r & image.R_SWIFT) != 0) io.println("  refused: Swift metadata");
    if ((r & image.R_REEXPORT) != 0) io.println("  refused: re-exports a library (LC_REEXPORT_DYLIB)");
    if ((r & image.R_ENCRYPTED) != 0) io.println("  refused: encrypted (FairPlay)");
    if ((r & image.R_OLD_OBJC) != 0) io.println("  refused: metadata of the old Objective-C runtime (__OBJC)");
    if ((r & image.R_UNALIGNED) != 0) io.println("  refused: a segment that is not page-aligned");
    if ((r & image.R_DEPS) != 0) io.println("  refused: more than {} dependencies (the rest are not listed)", image.MAX_DEPS);
}

public result<i32, error.Error> survey(str path) {
    image.Process p = image.empty();
    try image.open_survey(&mut p, path);
    Survey s = Survey{.p = &p, .idx = 0, .imports = 0, .missing = 0, .weak_missing = 0, .unsupported = 0};
    u32 refusals = 0;
    u32 libraries = 0;
    for (u32 i = 0; i < p.count; i++) {
        const image.Image& m = &p.images[i];
        str<'static> kind = "dynamic library";
        if (m->im.filetype == 2) kind = m->has_main ? "executable, LC_MAIN" : "executable";
        io.println("{} ({})", m->path(), kind);
        print_refusals(m->refused);
        for (u32 b = 0; b < 9; b++) {
            if ((m->refused & (u32(1) << b)) != 0) refusals++;
        }
        for (u32 k = 0; k < m->ndeps; k++) {
            str<'static> name = try image.dependency_name(m, k);
            i32 d = m->deps[k];
            str<'static> weak = image.dependency_weak(m, k) ? " (weak)" : "";
            if (d == image.DEP_LIBSYSTEM) {
                io.println("  needs {}{}: Quasar's libSystem subset", name, weak);
            } else if (image.is_framework_dep(d)) {
                io.println("  needs {}{}: Quasar's {} subset", name, weak, frameworks.name(image.framework_of(d)));
            } else if (d == image.DEP_LIBOBJC) {
                io.println("  needs {}{}: Quasar's Objective-C runtime", name, weak);
            } else if (d == image.DEP_MISSING) {
                io.println("  needs {}{}: not available (its symbols resolve to 0)", name, weak);
            } else if (d == image.DEP_UNPROVIDED) {
                libraries++;
                io.println("  needs {}{}: NOT PROVIDED by Quasar", name, weak);
            } else if (d == image.DEP_NOTFOUND) {
                libraries++;
                io.println("  needs {}{}: NOT FOUND", name, weak);
            } else if (d == image.DEP_UNLOADABLE) {
                libraries++;
                io.println("  needs {}{}: CANNOT BE LOADED (quasar deps --survey on it says why)", name, weak);
            } else {
                io.println("  needs {}{}: {}", name, weak, p.images[u32(d)].path());
            }
        }
        s.idx = i;
        u32 before = s.imports;
        u32 missing_before = s.missing + s.unsupported;
        io.println("  imports not provided:");
        u32 scanned = try image.imports(&p, i, u64(addr(&mut s)), survey_one);
        log.debug("{}: {} imports scanned", m->path(), scanned);
        if (s.missing + s.unsupported == missing_before && s.weak_missing == 0) io.println("    none");
        io.println("  {} imports, {} missing", s.imports - before, s.missing + s.unsupported - missing_before);
    }
    io.println("");
    if (refusals + libraries + s.missing + s.unsupported == 0) {
        io.println("Result: {} image{}; everything needed is available", p.count, p.count == 1 ? "" : "s");
        return ok(0);
    }
    io.println("Result: cannot run: {} image{}, {} refusal{}, {} librar{} not available, {} symbol{} missing",
               p.count, p.count == 1 ? "" : "s", refusals, refusals == 1 ? "" : "s",
               libraries, libraries == 1 ? "y" : "ies", s.missing + s.unsupported, s.missing + s.unsupported == 1 ? "" : "s");
    return ok(error.exit_status_of(error.Kind.Unsupported));
}
