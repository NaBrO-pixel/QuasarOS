// Unit tests of desktop.launcher.model (the program is tested in
// tests/launcher.sh).
@mode(controlled) module desktop.tests.test_launcher;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.entries.entry;
import desktop.launcher.model;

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

void u32_eq(u32 got, u32 want, str what) {
    that(got == want, what);
    if (got != want) io.println("  got:  {}\n  want: {}", got, want);
}

// The IDs of apps in the order rank gives for query, joined by spaces.
String<Heap> order(const Vec<model.App, Heap>& apps, str query) {
    Vec<usize, Heap> o = Vec::<usize, Heap>.with(Heap.new());
    model.rank(apps, query, &mut o);
    String<Heap> s = model.owned("");
    for (usize i = 0; i < o.len(); i++) {
        if (i > 0) s.push(' ');
        s.push_str(apps->at(*o.at(i))->id.as_str());
    }
    return s;
}

Vec<model.App, Heap> sample() {
    Vec<model.App, Heap> v = Vec::<model.App, Heap>.with(Heap.new());
    v.push(model.app("foot.desktop", "Foot", "Terminal", "shell;prompt;command;commandline;", ""));
    v.push(model.app("quasaros-files.desktop", "Files", "File Manager", "folder;directory;", ""));
    v.push(model.app("quasaros-settings.desktop", "Settings", "", "preferences;display;network;", ""));
    v.push(model.app("text-editor.desktop", "Text Editor", "Text Editor", "notepad;", ""));
    v.push(model.app("quasar-org.example.hello.desktop", "Hello", "", "",
                     "/usr/lib/quasar/Applications/Hello.app"));
    return v;
}

int main(void) {
    // ---- occurs
    u32_eq(model.occurs("Text Editor", "tex"), 3, "at the start");
    u32_eq(model.occurs("Text Editor", "EDIT"), 2, "word start, case ignored");
    u32_eq(model.occurs("Text Editor", "dit"), 1, "inside a word");
    u32_eq(model.occurs("Text Editor", "t E"), 1, "across words");
    u32_eq(model.occurs("Text Editor", "z"), 0, "absent");
    u32_eq(model.occurs("", "a"), 0, "empty text");
    u32_eq(model.occurs("abc", "abcd"), 0, "longer than the text");
    u32_eq(model.occurs("org.example.hello", "hello"), 2, "after a dot");
    u32_eq(model.occurs("shell;prompt;", "prom"), 2, "after a semicolon");
    u32_eq(model.occurs("Ünïcode", "ü"), 0, "non-ASCII is compared bytewise, not folded");
    u32_eq(model.occurs("Ünïcode", "Ü"), 3, "the same bytes match");

    // ---- score
    Vec<model.App, Heap> apps = sample();
    u32_eq(model.score(apps.at(0), ""), 1, "empty query matches");
    u32_eq(model.score(apps.at(0), "   "), 1, "blank query matches");
    u32_eq(model.score(apps.at(0), "foot"), 100, "name prefix");
    u32_eq(model.score(apps.at(3), "editor"), 80, "name word");
    u32_eq(model.score(apps.at(3), "itor"), 60, "inside the name");
    u32_eq(model.score(apps.at(0), "term"), 40, "generic name");
    u32_eq(model.score(apps.at(0), "prompt"), 30, "keyword");
    u32_eq(model.score(apps.at(0), "rompt"), 0, "keywords only from their start");
    u32_eq(model.score(apps.at(1), "anager"), 20, "inside the generic name");
    u32_eq(model.score(apps.at(0), "foot shell"), 130, "two words add up");
    u32_eq(model.score(apps.at(0), "foot zebra"), 0, "every word must match");
    u32_eq(model.score(apps.at(0), "  foot\t "), 100, "spaces and tabs around words");

    // ---- rank
    String<Heap> o = order(&apps, "");
    str_eq(o.as_str(), "quasaros-files.desktop foot.desktop quasaros-settings.desktop text-editor.desktop quasar-org.example.hello.desktop",
           "empty query: runnable first (Hello has no status before the join), then by name");
    o = order(&apps, "te");
    str_eq(o.as_str(), "text-editor.desktop foot.desktop", "prefix before generic name");
    o = order(&apps, "zebra");
    str_eq(o.as_str(), "", "nothing matches");
    Vec<model.Use, Heap> uses = Vec::<model.Use, Heap>.with(Heap.new());
    model.bump(&mut uses, "text-editor.desktop");
    model.bump(&mut uses, "text-editor.desktop");
    model.bump(&mut uses, "quasaros-settings.desktop");
    model.apply_uses(&mut apps, &uses);
    u32_eq(apps.at(3)->uses, 2, "uses applied");
    u32_eq(apps.at(0)->uses, 0, "no uses");
    o = order(&apps, "");
    str_eq(o.as_str(), "text-editor.desktop quasaros-settings.desktop quasaros-files.desktop foot.desktop quasar-org.example.hello.desktop",
           "the most used first among equal scores");
    o = order(&apps, "s");
    str_eq(o.as_str(), "quasaros-settings.desktop quasaros-files.desktop foot.desktop",
           "score before uses: name start, inside the name, keyword");

    // ---- join with Quasar's list
    Vec<entry.Row, Heap> rows = Vec::<entry.Row, Heap>.with(Heap.new());
    str tsv = "Hello\torg.example.hello\t1.0\tx86_64\t/usr/lib/quasar/Applications/Hello.app\t/usr/lib/quasar/Applications/Hello.app/Contents/MacOS/hello\n\nbroken line\nPhone\tcom.example.phone\t2.1\tarm64 (not supported)\t/home/ada/Applications/Phone.app\t/x\nHello\torg.example.hello\t0.9\tshadowed\t/usr/local/lib/quasar/Applications/Hello.app\t/y\n";
    usize bad = model.parse_rows(tsv, &mut rows);
    that(bad == 1, "one bad line");
    that(rows.len() == 3, "three rows");
    model.join(&mut apps, &rows);
    that(apps.len() == 7, "two bundles without entries added");
    that(!apps.at(4)->graphical, "six fields: not graphical");
    {
        // The kind (DD-12): joined into an entry's application and into a
        // bundle without one.
        Vec<model.App, Heap> g = Vec::<model.App, Heap>.with(Heap.new());
        g.push(model.app("quasar-org.example.checklist.desktop", "Checklist", "", "", "/A/Checklist.app"));
        Vec<entry.Row, Heap> gr = Vec::<entry.Row, Heap>.with(Heap.new());
        usize gb = model.parse_rows("Checklist\torg.example.checklist\t1.0\tx86_64\t/A/Checklist.app\t/z\tgraphical\nTool\t\t\tx86_64\t/A/Tool.app\t/t\tcommand-line\nPaint\t\t\tx86_64\t/A/Paint.app\t/p\tgraphical\n", &mut gr);
        model.join(&mut g, &gr);
        that(gb == 0 && g.len() == 3, "three applications");
        that(g.at(0)->graphical, "an entry's application is graphical");
        that(!g.at(1)->graphical && g.at(2)->graphical, "bundles without entries keep their kind");
    }
    str_eq(apps.at(4)->status.as_str(), "x86_64", "entry gets the status");
    str_eq(apps.at(4)->identifier.as_str(), "org.example.hello", "entry gets the identifier");
    that(model.macos(apps.at(4)) && model.runnable(apps.at(4)), "runnable macOS application");
    str_eq(apps.at(5)->id.as_str(), "quasar:/home/ada/Applications/Phone.app", "bundle ID");
    str_eq(apps.at(5)->name.as_str(), "Phone", "bundle name");
    that(!model.runnable(apps.at(5)), "arm64 does not run");
    String<Heap> r = model.reason(apps.at(5));
    str_eq(r.as_str(), "Quasar cannot run it: arm64 (not supported).", "reason");
    r = model.reason(apps.at(6));
    str_eq(r.as_str(), "Another application with the same name or identifier is used instead.", "shadowed reason");
    r = model.reason(apps.at(0));
    str_eq(r.as_str(), "", "native app has no reason");
    model.App gone = model.app("quasar-gone.desktop", "Gone", "", "", "/nowhere/Gone.app");
    that(!model.runnable(&gone), "an entry whose bundle Quasar does not list");
    r = model.reason(&gone);
    str_eq(r.as_str(), "Quasar does not list this application any more.", "gone reason");
    o = order(&apps, "");
    str_eq(o.as_str(), "text-editor.desktop quasaros-settings.desktop quasaros-files.desktop foot.desktop quasar-org.example.hello.desktop quasar:/usr/local/lib/quasar/Applications/Hello.app quasar:/home/ada/Applications/Phone.app",
           "applications that cannot run come last");
    o = order(&apps, "example");
    str_eq(o.as_str(), "quasar-org.example.hello.desktop quasar:/usr/local/lib/quasar/Applications/Hello.app quasar:/home/ada/Applications/Phone.app",
           "found by identifier");
    model.join(&mut apps, &rows);
    that(apps.len() == 7, "joining twice adds nothing");

    // ---- usage file
    Vec<model.Use, Heap> u = Vec::<model.Use, Heap>.with(Heap.new());
    model.parse_uses("3\tfoot.desktop\n12\tquasar:/a b/C.app\nx\tbad.desktop\n\t\n5\t\n\tnocount\n7\tfoot.desktop\n1000001\tbig\n1000000\tmax\n99999999999999\twrap\n2\tlast", &mut u);
    that(u.len() == 4, "four good lines");
    u32_eq(model.count(&u, "foot.desktop"), 3, "first of a repeated ID");
    u32_eq(model.count(&u, "quasar:/a b/C.app"), 12, "spaces in an ID");
    u32_eq(model.count(&u, "max"), 1000000, "a million");
    u32_eq(model.count(&u, "big"), 0, "above a million skipped");
    u32_eq(model.count(&u, "wrap"), 0, "huge count skipped");
    u32_eq(model.count(&u, "last"), 2, "last line without a newline");
    u32_eq(model.count(&u, "nothing"), 0, "unknown ID");
    model.bump(&mut u, "max");
    u32_eq(model.count(&u, "max"), 1000000, "never above a million");
    model.bump(&mut u, "new.desktop");
    String<Heap> f = model.format_uses(&u);
    str_eq(f.as_str(), "3\tfoot.desktop\n12\tquasar:/a b/C.app\n1000000\tmax\n2\tlast\n1\tnew.desktop\n", "format");
    Vec<model.Use, Heap> again = Vec::<model.Use, Heap>.with(Heap.new());
    model.parse_uses(f.as_str(), &mut again);
    String<Heap> f2 = model.format_uses(&again);
    str_eq(f2.as_str(), f.as_str(), "round trip");
    Vec<model.Use, Heap> empty = Vec::<model.Use, Heap>.with(Heap.new());
    model.parse_uses("", &mut empty);
    that(empty.len() == 0, "empty file");
    u8[6] ctl = {'4', '\t', 'c', 't', 1, 'l'};
    str ctls = &ctl;
    model.parse_uses(ctls, &mut empty);
    that(empty.len() == 0, "an ID with a control character");

    // ---- what the window shows
    model.App plain = model.app("x.desktop", "X", "", "", "");
    str_eq(model.icon_name(&plain), "application-x-executable", "default icon");
    plain.icon = model.owned("org.example.X");
    str_eq(model.icon_name(&plain), "org.example.X", "the entry's icon");
    str_eq(model.detail(&plain).as_str(), "", "no generic name");
    plain.generic = model.owned("Viewer");
    str_eq(model.detail(&plain).as_str(), "Viewer", "generic name");
    model.App mac = model.app("quasar:/A.app", "A", "", "", "/A.app");
    mac.status = model.owned("x86_64");
    str_eq(model.detail(&mac).as_str(), "macOS application", "a bundle without a generic name");
    mac.generic = model.owned("Game");
    str_eq(model.detail(&mac).as_str(), "Game", "a bundle's generic name");
    mac.status = model.owned("arm64 only");
    str_eq(model.detail(&mac).as_str(), "Quasar cannot run it: arm64 only.", "the reason comes first");
    that(model.move_selection(0, 5, 1) == 1, "down");
    that(model.move_selection(4, 5, 1) == 4, "down stops at the end");
    that(model.move_selection(0, 5, -1) == 0, "up stops at the start");
    that(model.move_selection(3, 5, -1) == 2, "up");
    that(model.move_selection(1, 5, 10) == 4, "page down");
    that(model.move_selection(3, 5, -10) == 0, "page up");
    that(model.move_selection(9, 5, 0) == 4, "a row past the end");
    that(model.move_selection(0, 0, 1) == 0, "empty list");

    unsafe {
        io.println("test_launcher: {} passed, {} failed", PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
