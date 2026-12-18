// Unit tests of desktop.files.model (the program is tested in
// tests/files.sh and in the image test).
@mode(controlled) module desktop.tests.test_files;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.files.model;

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

void size(u64 b, str want) { String<Heap> s = model.human_size(b); str_eq(s.as_str(), want, want); }

void resolve(str typed, str want) {
    String<Heap> r = model.resolve(typed, "/home/ada", "/srv/w");
    str_eq(r.as_str(), want, typed);
}

Vec<String<Heap>, Heap> list(str a, str b, str c) {
    Vec<String<Heap>, Heap> v = Vec::<String<Heap>, Heap>.with(Heap.new());
    if (a.len > 0) v.push(model.owned(a));
    if (b.len > 0) v.push(model.owned(b));
    if (c.len > 0) v.push(model.owned(c));
    return v;
}

int main(void) {
    str_eq(model.trim_end("cp: error\n\n"), "cp: error", "trim_end");
    str_eq(model.trim_end(" \t"), "", "trim_end blank");
    // ---- kinds and bundles
    that(model.bundle_name("Hello.app"), "bundle name");
    that(!model.bundle_name(".app"), "bare .app");
    that(!model.bundle_name(".Hidden.app"), "hidden .app");
    that(!model.bundle_name("Hello.App"), "case of .app");
    that(!model.bundle_name("Hello.app.zip"), "not at the end");
    str_eq(model.app_title("Hello.app"), "Hello", "title");
    str_eq(model.app_title("notes.txt"), "notes.txt", "title of a file");
    that(model.hidden(".x") && !model.hidden("x") && !model.hidden(""), "hidden");
    str_eq(model.kind_word(model.FOLDER), "folder", "kind folder");
    str_eq(model.kind_word(model.APPLICATION), "application", "kind app");
    str_eq(model.kind_word(model.FILE), "file", "kind file");
    str_eq(model.kind_word(model.BROKEN), "broken-link", "kind broken");
    str_eq(model.kind_word(model.OTHER), "other", "kind other");
    str_eq(model.kind_word(9), "other", "kind unknown");

    // ---- order
    that(model.compare_names("a", "B") < 0, "case ignored");
    that(model.compare_names("B", "a") > 0, "case ignored, reversed");
    that(model.compare_names("A", "a") < 0, "ties bytewise");
    that(model.compare_names("ab", "abc") < 0, "prefix first");
    that(model.compare_names("x", "x") == 0, "equal");
    Vec<model.Entry, Heap> es = Vec::<model.Entry, Heap>.with(Heap.new());
    es.push(model.entry("zeta.txt", model.FILE, 1, 0, false));
    es.push(model.entry("Hello.app", model.APPLICATION, 0, 0, false));
    es.push(model.entry("beta", model.FOLDER, 0, 0, false));
    es.push(model.entry("Alpha", model.FOLDER, 0, 0, false));
    es.push(model.entry("alpha.txt", model.FILE, 2, 0, false));
    es.push(model.entry("gone", model.BROKEN, 0, 0, true));
    model.sort(&mut es);
    str_eq(es.at(0)->name.as_str(), "Alpha", "sorted 0: folders first");
    str_eq(es.at(1)->name.as_str(), "beta", "sorted 1");
    str_eq(es.at(2)->name.as_str(), "alpha.txt", "sorted 2: then by name");
    str_eq(es.at(3)->name.as_str(), "gone", "sorted 3");
    str_eq(es.at(4)->name.as_str(), "Hello.app", "sorted 4: applications among files");
    str_eq(es.at(5)->name.as_str(), "zeta.txt", "sorted 5");
    that(es.at(5)->size == 1 && es.at(3)->link, "fields kept by the sort");
    Vec<model.Entry, Heap> zero = Vec::<model.Entry, Heap>.with(Heap.new());
    model.sort(&mut zero);
    that(zero.len() == 0, "sort empty");
    // stable for equal names, many entries
    Vec<model.Entry, Heap> many = Vec::<model.Entry, Heap>.with(Heap.new());
    for (u64 i = 0; i < 37; i++) many.push(model.entry(i % 2 == 0 ? "b" : "a", model.FILE, i, 0, false));
    model.sort(&mut many);
    bool ok = true;
    for (usize i = 0; i < 37; i++) {
        if (i < 18 && many.at(i)->name.as_str() != "a") ok = false;
        if (i >= 18 && many.at(i)->name.as_str() != "b") ok = false;
        if (i > 0 && many.at(i)->name.as_str() == many.at(i - 1)->name.as_str() && many.at(i)->size < many.at(i - 1)->size) ok = false;
    }
    that(ok, "sort of 37: grouped and stable");

    // ---- sizes
    size(0, "0 bytes");
    size(1, "1 byte");
    size(999, "999 bytes");
    size(1000, "1.0 kB");
    size(1049, "1.0 kB");
    size(1050, "1.1 kB");
    size(1500, "1.5 kB");
    size(999949, "999.9 kB");
    size(999950, "1.0 MB");
    size(1234567, "1.2 MB");
    size(5000000000, "5.0 GB");
    size(1000000000000, "1.0 TB");
    size(2500000000000000, "2.5 PB");
    size(9000000000000000000, "9000.0 PB");

    // ---- names
    str_eq(model.check_name("notes.txt"), "", "good name");
    str_eq(model.check_name(" spaced "), "", "spaces allowed");
    str_eq(model.check_name(""), "A name cannot be empty.", "empty name");
    str_eq(model.check_name("."), "\".\" and \"..\" cannot be used as names.", "dot");
    str_eq(model.check_name(".."), "\".\" and \"..\" cannot be used as names.", "dot dot");
    str_eq(model.check_name("a/b"), "A name cannot contain \"/\".", "slash");
    String<Heap> long = model.owned("");
    for (usize i = 0; i < 256; i++) long.push('x');
    str_eq(model.check_name(long.as_str()), "The name is longer than 255 bytes.", "too long");
    long.pop();
    str_eq(model.check_name(long.as_str()), "", "255 bytes");
    u8[3] nul = {'a', 0, 'b'};
    str nuls = &nul;
    str_eq(model.check_name(nuls), "A name cannot contain a NUL byte.", "NUL");

    String<Heap> c1 = model.copy_name("a.txt", 1, true);
    str_eq(c1.as_str(), "a (copy).txt", "first copy");
    String<Heap> c2 = model.copy_name("a.txt", 2, true);
    str_eq(c2.as_str(), "a (copy 2).txt", "second copy");
    String<Heap> c3 = model.copy_name("a.tar.gz", 1, true);
    str_eq(c3.as_str(), "a.tar (copy).gz", "last extension only");
    String<Heap> c4 = model.copy_name(".bashrc", 1, true);
    str_eq(c4.as_str(), ".bashrc (copy)", "hidden file has no extension");
    String<Heap> c5 = model.copy_name("trail.", 1, true);
    str_eq(c5.as_str(), "trail. (copy)", "trailing dot");
    String<Heap> c6 = model.copy_name("my.folder", 1, false);
    str_eq(c6.as_str(), "my.folder (copy)", "folder keeps its whole name");
    String<Heap> c7 = model.copy_name("Hello.app", 3, true);
    str_eq(c7.as_str(), "Hello (copy 3).app", "bundle");

    Vec<String<Heap>, Heap> taken = list("a.txt", "a (copy).txt", "b");
    String<Heap> f1 = model.free_name("new.txt", true, &taken);
    str_eq(f1.as_str(), "new.txt", "free name unchanged");
    String<Heap> f2 = model.free_name("a.txt", true, &taken);
    str_eq(f2.as_str(), "a (copy 2).txt", "free name skips taken copies");
    String<Heap> f3 = model.free_name("b", false, &taken);
    str_eq(f3.as_str(), "b (copy)", "free folder name");

    // ---- paths
    String<Heap> j1 = model.join("/a", "b");
    str_eq(j1.as_str(), "/a/b", "join");
    String<Heap> j2 = model.join("/", "b");
    str_eq(j2.as_str(), "/b", "join root");
    str_eq(model.parent("/a/b/c"), "/a/b", "parent");
    str_eq(model.parent("/a"), "/", "parent of top");
    str_eq(model.parent("/"), "/", "parent of root");
    str_eq(model.base("/a/b.txt"), "b.txt", "base");
    str_eq(model.base("/"), "/", "base of root");
    that(model.inside("/a/b", "/a"), "inside");
    that(model.inside("/a", "/a"), "inside itself");
    that(!model.inside("/ab", "/a"), "prefix is not inside");
    that(!model.inside("/a", "/a/b"), "parent not inside child");
    that(model.inside("/x", "/"), "inside root");
    resolve("~", "/home/ada");
    resolve("~/Downloads/", "/home/ada/Downloads");
    resolve("/etc//apt/./sources.list.d", "/etc/apt/sources.list.d");
    resolve("docs", "/srv/w/docs");
    resolve("../x", "/srv/x");
    resolve("/../..", "/");
    resolve("/a/b/../../c", "/c");
    resolve("", "/srv/w");
    resolve("~x", "/srv/w/~x");
    String<Heap> p1 = model.pretty("/home/ada", "/home/ada");
    str_eq(p1.as_str(), "~", "pretty home");
    String<Heap> p2 = model.pretty("/home/ada/Downloads", "/home/ada");
    str_eq(p2.as_str(), "~/Downloads", "pretty under home");
    String<Heap> p3 = model.pretty("/home/adam", "/home/ada");
    str_eq(p3.as_str(), "/home/adam", "pretty not under home");
    String<Heap> p4 = model.pretty("/etc", "/");
    str_eq(p4.as_str(), "/etc", "pretty with root as home");

    str dirs = "# comment\nXDG_DESKTOP_DIR=\"$HOME/Desktop\"\nXDG_DOWNLOAD_DIR=\"$HOME/Downloads\"\nXDG_DOCUMENTS_DIR=\"/data/docs/\"\nXDG_MUSIC_DIR=\"$HOME/\"\nXDG_VIDEOS_DIR=$HOME/Videos\nXDG_PICTURES_DIR=\"relative\"\n";
    String<Heap> u1 = model.user_dir(dirs, "XDG_DOWNLOAD_DIR", "/home/ada");
    str_eq(u1.as_str(), "/home/ada/Downloads", "user dir under home");
    String<Heap> u2 = model.user_dir(dirs, "XDG_DOCUMENTS_DIR", "/home/ada");
    str_eq(u2.as_str(), "/data/docs", "user dir absolute");
    String<Heap> u3 = model.user_dir(dirs, "XDG_MUSIC_DIR", "/home/ada");
    str_eq(u3.as_str(), "", "user dir disabled (home)");
    String<Heap> u4 = model.user_dir(dirs, "XDG_VIDEOS_DIR", "/home/ada");
    str_eq(u4.as_str(), "", "user dir without quotes");
    String<Heap> u5 = model.user_dir(dirs, "XDG_PICTURES_DIR", "/home/ada");
    str_eq(u5.as_str(), "", "user dir relative");
    String<Heap> u6 = model.user_dir(dirs, "XDG_TEMPLATES_DIR", "/home/ada");
    str_eq(u6.as_str(), "", "user dir missing");
    String<Heap> u7 = model.user_dir("", "XDG_DOWNLOAD_DIR", "/home/ada");
    str_eq(u7.as_str(), "", "user dir empty file");

    // ---- paste
    Vec<model.Step, Heap> steps = Vec::<model.Step, Heap>.with(Heap.new());
    Vec<String<Heap>, Heap> src = list("/h/a.txt", "/h/Hello.app", "/h/dir");
    Vec<bool, Heap> isdir = Vec::<bool, Heap>.with(Heap.new());
    isdir.push(false); isdir.push(true); isdir.push(true);
    Vec<String<Heap>, Heap> there = list("x", "", "");
    str_eq(model.plan_paste(&src, &isdir, "/h/Downloads", false, &there, &mut steps), "", "copy elsewhere");
    that(steps.len() == 3, "three steps");
    str_eq(steps.at(0)->to.as_str(), "/h/Downloads/a.txt", "copy keeps the name");
    str_eq(steps.at(1)->from.as_str(), "/h/Hello.app", "step from");
    Vec<String<Heap>, Heap> here = list("a.txt", "Hello.app", "dir");
    str_eq(model.plan_paste(&src, &isdir, "/h", false, &here, &mut steps), "", "copy into the same folder");
    str_eq(steps.at(0)->to.as_str(), "/h/a (copy).txt", "same folder: copy name");
    str_eq(steps.at(1)->to.as_str(), "/h/Hello (copy).app", "bundle copy keeps .app");
    str_eq(steps.at(2)->to.as_str(), "/h/dir (copy)", "folder copy");
    str_eq(model.plan_paste(&src, &isdir, "/h", true, &here, &mut steps), "", "move into the same folder");
    that(steps.len() == 0, "moving into the same folder does nothing");
    Vec<String<Heap>, Heap> twins = list("/h/one/a.txt", "/h/two/a.txt", "");
    Vec<bool, Heap> files = Vec::<bool, Heap>.with(Heap.new());
    files.push(false); files.push(false);
    Vec<String<Heap>, Heap> empty = list("", "", "");
    str_eq(model.plan_paste(&twins, &files, "/h/x", true, &empty, &mut steps), "", "two of one name");
    str_eq(steps.at(0)->to.as_str(), "/h/x/a.txt", "first keeps its name");
    str_eq(steps.at(1)->to.as_str(), "/h/x/a (copy).txt", "second gets a copy name");
    str_eq(model.plan_paste(&src, &isdir, "/h/dir/sub", false, &empty, &mut steps),
           "A folder cannot be copied into itself.", "copy into itself refused");
    that(steps.len() == 0, "nothing planned when refused");
    str_eq(model.plan_paste(&src, &isdir, "/h/dir", true, &empty, &mut steps),
           "A folder cannot be moved into itself.", "move into itself refused");
    Vec<String<Heap>, Heap> nothing = list("", "", "");
    str_eq(model.plan_paste(&nothing, &files, "/h", false, &empty, &mut steps), "", "nothing to paste");
    that(steps.len() == 0, "no steps");

    unsafe {
        io.println("test_files: {} passed, {} failed", PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
