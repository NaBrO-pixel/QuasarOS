// Unit tests of desktop.entries.entry and desktop.entries.sys (the command
// itself is tested in tests/run.sh).
@mode(controlled) module desktop.tests.test_entry;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.entries.entry;
import desktop.common.sys;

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

entry.Row row(str line) {
    entry.Row r = entry.empty_row();
    that(entry.parse_row(line, &mut r), "parses");
    return r;
}

void rejects(str line, str what) {
    entry.Row r = entry.empty_row();
    that(!entry.parse_row(line, &mut r), what);
}

void exec_arg(str a, str want, str what) {
    String<Heap> s = String::<Heap>.from("", Heap.new());
    entry.push_exec_arg(&mut s, a);
    str_eq(s.as_str(), want, what);
}

int main(void) {
    // parse_row
    entry.Row r = row("Hello\torg.example.hello\t1.0\tx86_64\t/a/Hello.app\t/a/Hello.app/Contents/MacOS/hello");
    str_eq(r.name.as_str(), "Hello", "name");
    str_eq(r.id.as_str(), "org.example.hello", "id");
    str_eq(r.version.as_str(), "1.0", "version");
    str_eq(r.status.as_str(), "x86_64", "status");
    str_eq(r.bundle.as_str(), "/a/Hello.app", "bundle");
    str_eq(r.exe.as_str(), "/a/Hello.app/Contents/MacOS/hello", "exe");
    that(entry.runnable(&r), "x86_64 is runnable");
    entry.Row e = row("Tool\t\t\texecutable missing\t/a/Tool.app\t");
    str_eq(e.id.as_str(), "", "empty id");
    str_eq(e.exe.as_str(), "", "empty last field");
    that(!entry.runnable(&e), "a missing executable is not runnable");
    entry.Row sh = row("Hello\torg.example.hello\t1.0\tshadowed\t/b/Hello.app\t/b/x");
    that(!entry.runnable(&sh), "a shadowed bundle is not runnable");
    entry.Row near = row("X\t\t\tx86_64 \t/a/X.app\t/a/x");
    that(!entry.runnable(&near), "status must be exactly x86_64");
    rejects("", "empty line");
    rejects("Hello\torg\t1\tx86_64\t/a", "five fields");
    rejects("Hello\torg\t1\tx86_64\t/a\t/b\textra", "a seventh field that is not a kind");
    rejects("Hello\torg\t1\tx86_64\t/a\t/b\tgraphical\tx", "eight fields");
    rejects("Hello\torg\t1\tx86_64\t/a\t/b\t", "an empty kind");
    that(!r.graphical, "six fields: command-line");
    entry.Row cl = row("Tool\torg.example.tool\t1\tx86_64\t/a/Tool.app\t/a/t\tcommand-line");
    that(!cl.graphical && entry.runnable(&cl), "command-line kind");
    entry.Row gui = row("Checklist\torg.example.checklist\t1.0\tx86_64\t/a/Checklist.app\t/a/c\tgraphical");
    that(gui.graphical, "graphical kind");
    str_eq(gui.exe.as_str(), "/a/c", "the executable before the kind");
    rejects("\torg\t1\tx86_64\t/a\t/b", "no name");
    rejects("Hello\torg\t1\tx86_64\t\t/b", "no bundle path");

    // has_control
    that(!entry.has_control("plain name.app"), "no control characters");
    that(entry.has_control("a\tb"), "tab");
    that(entry.has_control("a\nb"), "newline");
    that(entry.has_control("\x7f"), "DEL");
    that(!entry.has_control("caf\xc3\xa9"), "UTF-8 is not control");

    // file_id
    String<Heap> id = entry.file_id(&r);
    str_eq(id.as_str(), "quasar-org.example.hello.desktop", "id from the identifier");
    String<Heap> id2 = entry.file_id(&e);
    str_eq(id2.as_str(), "quasar-app-Tool.desktop", "id from the name");
    entry.Row odd = row("My App!\tcom.ex/am ple\t\tx86_64\t/a/My App!.app\t/a/x");
    String<Heap> id3 = entry.file_id(&odd);
    str_eq(id3.as_str(), "quasar-com.ex_am_ple.desktop", "unsafe identifier bytes become _");
    entry.Row odd2 = row("My App!\t\t\tx86_64\t/a/My App!.app\t/a/x");
    String<Heap> id4 = entry.file_id(&odd2);
    str_eq(id4.as_str(), "quasar-app-My_App_.desktop", "unsafe name bytes become _");
    entry.Row dots = row("..\t../..\t\tx86_64\t/a/...app\t/a/x");
    String<Heap> id5 = entry.file_id(&dots);
    str_eq(id5.as_str(), "quasar-.._...desktop", "no path separator survives");

    // app_id and terminal
    String<Heap> a1 = entry.app_id("org.example.hello", "Hello");
    str_eq(a1.as_str(), "quasar.org.example.hello", "app ID from the identifier");
    String<Heap> a2 = entry.app_id("", "Plain Tool");
    str_eq(a2.as_str(), "quasar.app-Plain_Tool", "app ID from the name");
    String<Heap> a3 = entry.app_id("a/b c$", "x");
    str_eq(a3.as_str(), "quasar.a_b_c_", "app ID bytes outside [A-Za-z0-9._-]");
    String<Heap> a4 = entry.app_id("", "");
    str_eq(a4.as_str(), "quasar.app-", "app ID of nothing");
    Vec<String<Heap>, Heap> tv = Vec::<String<Heap>, Heap>.with(Heap.new());
    entry.terminal("org.example.hello", "Hello", &mut tv);
    String<Heap> tj = String::<Heap>.from("", Heap.new());
    for (usize i = 0; i < tv.len(); i++) { if (i > 0) tj.push(' '); tj.push_str(tv.at(i)->as_str()); }
    str_eq(tj.as_str(), "foot --title Hello --app-id quasar.org.example.hello --hold", "terminal");

    // push_exec_arg
    exec_arg("quasar", "\"quasar\"", "plain");
    exec_arg("a b", "\"a b\"", "space stays inside quotes");
    exec_arg("a\"b", "\"a\\\\\"b\"", "double quote");
    exec_arg("$HOME", "\"\\\\$HOME\"", "dollar");
    exec_arg("`x`", "\"\\\\`x\\\\`\"", "backquote");
    exec_arg("a\\b", "\"a\\\\\\\\b\"", "backslash");
    exec_arg("100%", "\"100%%\"", "percent");

    // render
    String<Heap> text = entry.render(&r, "/usr/bin/quasar");
    str_eq(text.as_str(),
           "[Desktop Entry]\nType=Application\nVersion=1.5\nName=Hello\nComment=macOS command-line application, run by Quasar\nExec=\"/usr/bin/quasar\" open \"org.example.hello\"\nTryExec=/usr/bin/quasar\nTerminal=true\nIcon=application-x-executable\nStartupWMClass=quasar.org.example.hello\nCategories=Utility;X-Quasar;\nX-Quasar-Bundle=/a/Hello.app\nX-Quasar-Version=1.0\nX-Quasar-Generated=true\n",
           "the whole entry");
    entry.Row nov = row(" Lead\\ing\t\t\tx86_64\t/a/ Lead\\ing.app\t/a/x");
    String<Heap> t2 = entry.render(&nov, "quasar");
    str_eq(t2.as_str(),
           "[Desktop Entry]\nType=Application\nVersion=1.5\nName=\\sLead\\\\ing\nComment=macOS command-line application, run by Quasar\nExec=\"quasar\" open \" Lead\\\\\\\\ing\"\nTryExec=quasar\nTerminal=true\nIcon=application-x-executable\nStartupWMClass=quasar.app-_Lead_ing\nCategories=Utility;X-Quasar;\nX-Quasar-Bundle=/a/ Lead\\\\ing.app\nX-Quasar-Generated=true\n",
           "escaping, no identifier, no version");
    that(entry.generated(text.as_str()), "a rendered entry is generated");
    String<Heap> t3 = entry.render(&gui, "/usr/bin/quasar");
    str_eq(t3.as_str(),
           "[Desktop Entry]\nType=Application\nVersion=1.5\nName=Checklist\nComment=macOS application, run by Quasar\nExec=\"/usr/bin/quasar\" open \"org.example.checklist\"\nTryExec=/usr/bin/quasar\nTerminal=false\nIcon=application-x-executable\nStartupWMClass=quasar.org.example.checklist\nCategories=Utility;X-Quasar;\nX-Quasar-Bundle=/a/Checklist.app\nX-Quasar-Version=1.0\nX-Quasar-Generated=true\n",
           "a graphical application's entry: no terminal");

    // generated
    that(entry.generated("X-Quasar-Generated=true"), "marker alone");
    that(entry.generated("[Desktop Entry]\nX-Quasar-Generated=true"), "marker at the end without newline");
    that(!entry.generated("[Desktop Entry]\nName=x\n"), "no marker");
    that(!entry.generated("X-Quasar-Generated=truex\n"), "longer key value");
    that(!entry.generated("#X-Quasar-Generated=true\n"), "commented");
    that(!entry.generated("X-Quasar-Generated=false\n"), "false");
    that(!entry.generated(""), "empty file");

    // sys
    that(sys.env("QUASAR_DESKTOP_SURELY_UNSET").is_none(), "unset variable");
    String<Heap> out = String::<Heap>.from("", Heap.new());
    that(sys.run("printf 'a\\tb\\n'", &mut out) == 0, "run status 0");
    str_eq(out.as_str(), "a\tb\n", "run output");
    out.clear();
    that(sys.run("exit 7", &mut out) == 7, "run exit status");
    that(sys.run("kill -TERM $$", &mut out) == 128 + 15, "run killed by a signal");
    that(sys.move("/nonexistent-quasar-a", "/nonexistent-quasar-b") == -2, "move a missing file: ENOENT");
    that(sys.make_dirs("/proc/nonexistent-quasar/x") < 0, "make_dirs under /proc fails");
    Vec<String<Heap>, Heap> names = Vec::<String<Heap>, Heap>.with(Heap.new());
    that(sys.names("/", &mut names) == 0, "list /");
    bool proc = false;
    bool dot = false;
    for (usize i = 0; i < names.len(); i++) {
        if (names.at(i)->as_str() == "proc") proc = true;
        if (names.at(i)->as_str() == "." || names.at(i)->as_str() == "..") dot = true;
    }
    that(proc && !dot, "/ has proc and no dot entries");
    that(sys.names("/nonexistent-quasar-dir", &mut names) == -2, "list a missing directory: ENOENT");
    str_eq(sys.describe(2), "No such file or directory", "describe");

    // The notice for new applications.
    str_eq(entry.notice_summary(1).as_str(), "New application", "summary for one");
    str_eq(entry.notice_summary(12).as_str(), "12 new applications", "summary for twelve");
    str[3] one = {"Hello", "", ""};
    str_eq(entry.notice_body(one, 1).as_str(), "Hello is in the application launcher, run by Quasar.", "body for one");
    str[3] two = {"Hello", "Clock", ""};
    str_eq(entry.notice_body(two, 2).as_str(), "Hello and Clock are in the application launcher, run by Quasar.", "body for two");
    str[3] three = {"A", "B", "C"};
    str_eq(entry.notice_body(three, 3).as_str(), "A, B and C are in the application launcher, run by Quasar.", "body for three");
    str_eq(entry.notice_body(three, 4).as_str(), "A, B, C and 1 other are in the application launcher, run by Quasar.", "body for four");
    str_eq(entry.notice_body(three, 10).as_str(), "A, B, C and 7 others are in the application launcher, run by Quasar.", "body for ten");
    str[3] markup = {"Tom & <Jerry>", "", ""};
    str_eq(entry.notice_body(markup, 1).as_str(), "Tom &amp; &lt;Jerry&gt; is in the application launcher, run by Quasar.", "body escapes markup");

    unsafe {
        io.println("test_entry: {} passed, {} failed", PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
