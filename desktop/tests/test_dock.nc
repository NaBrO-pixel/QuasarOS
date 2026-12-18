// Unit tests of desktop.dock.model (the window and the command line are
// tested against labwc in tests/dock.sh).
@mode(controlled) module desktop.tests.test_dock;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
import desktop.dock.model;
import desktop.launcher.model as launcher;
import desktop.wayland.toplevels;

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

String<Heap> joined(const Vec<String<Heap>, Heap>& v) {
    String<Heap> s = model.owned("");
    for (usize i = 0; i < v->len(); i++) {
        if (i > 0) s.push('|');
        s.push_str(v->at(i)->as_str());
    }
    return s;
}

// The items' lines, joined by '|'.
String<Heap> items(const Vec<model.Item, Heap>& v, const toplevels.List& l) {
    String<Heap> s = model.owned("");
    for (usize i = 0; i < v->len(); i++) {
        if (i > 0) s.push('|');
        s.push_str(model.line(i + 1, v->at(i), l).as_str());
    }
    return s;
}

// A window announced and done, with handle h.
void window(toplevels.List& l, usize h, str app_id, str title, u32 state) {
    toplevels.add(l, h);
    toplevels.set_app_id(l, h, app_id);
    toplevels.set_title(l, h, title);
    toplevels.set_state(l, h, state);
    toplevels.done(l, h);
}

void set(toplevels.List& l, usize h, u32 state) {
    toplevels.set_state(l, h, state);
    toplevels.done(l, h);
}

str<'static> kind(model.Action a) { return model.action_name(a.kind); }

Vec<launcher.App, Heap> apps() {
    Vec<launcher.App, Heap> v = Vec::<launcher.App, Heap>.with(Heap.new());
    v.push(launcher.app("foot.desktop", "Foot", "Terminal", "", ""));
    launcher.App f = launcher.app("quasaros-files.desktop", "Files", "File Manager", "", "");
    f.wm_class = model.owned("org.quasaros.Files");
    f.icon = model.owned("quasaros-files");
    v.push(f);
    v.push(launcher.app("quasaros-settings.desktop", "Settings", "", "", ""));
    launcher.App h = launcher.app("quasar-org.example.hello.desktop", "Hello", "", "", "/Applications/Hello.app");
    h.wm_class = model.owned("quasar.org.example.hello");
    h.identifier = model.owned("org.example.hello");
    v.push(h);
    launcher.App b = launcher.app("quasar:/Applications/My Tool.app", "My Tool", "", "", "/Applications/My Tool.app");
    v.push(b);
    launcher.App c = launcher.app("quasar:/opt/Calc.app", "Calculator", "", "", "/opt/Calc.app");
    c.identifier = model.owned("org.example.calc");
    v.push(c);
    return v;
}

int main(void) {
    // ---- pinned list: parsing
    Vec<String<Heap>, Heap> pins = Vec::<String<Heap>, Heap>.with(Heap.new());
    usize bad = model.parse_pins("# comment\n\nfoot.desktop\n  quasaros-files.desktop \t\r\nfoot.desktop\nnot-an-id\n../x.desktop\nquasar:/Applications/Hello.app\nquasar:relative.app\n.desktop\n#quasaros-settings.desktop\nlast.desktop", &mut pins);
    str_eq(joined(&pins).as_str(), "foot.desktop|quasaros-files.desktop|quasar:/Applications/Hello.app|last.desktop",
           "IDs kept in order, trimmed, repeats and comments dropped");
    that(bad == 4, "four lines are not IDs");
    that(model.parse_pins("", &mut pins) == 0 && pins.len() == 0, "an empty file pins nothing");
    that(model.parse_pins("a.desktop\tb.desktop\n", &mut pins) == 1 && pins.len() == 0, "a tab inside an ID is refused");

    // ---- pinned list: what is an ID
    that(model.valid_pin("foot.desktop"), "desktop file ID");
    that(model.valid_pin("org.gnome.Calculator.desktop"), "reverse-DNS desktop file ID");
    that(model.valid_pin("quasar:/Applications/My Tool.app"), "bundle path with a space");
    that(!model.valid_pin(""), "empty refused");
    that(!model.valid_pin(".desktop"), "only the suffix refused");
    that(!model.valid_pin("foot"), "no suffix refused");
    that(!model.valid_pin("apps/foot.desktop"), "slash refused");
    that(!model.valid_pin("quasar:"), "bundle prefix alone refused");
    that(!model.valid_pin("quasar:Hello.app"), "relative bundle path refused");
    that(!model.valid_pin("foo\x01.desktop"), "control character refused");

    // ---- pinned list: pin, unpin, text
    model.parse_pins("foot.desktop\n", &mut pins);
    that(model.pin(&mut pins, "quasaros-files.desktop"), "pin adds");
    that(!model.pin(&mut pins, "quasaros-files.desktop"), "pinning twice changes nothing");
    that(!model.pin(&mut pins, "bad id"), "an invalid ID is not pinned");
    str_eq(joined(&pins).as_str(), "foot.desktop|quasaros-files.desktop", "pinned at the end");
    that(model.unpin(&mut pins, "foot.desktop"), "unpin removes");
    that(!model.unpin(&mut pins, "foot.desktop"), "unpinning what is not pinned changes nothing");
    str_eq(joined(&pins).as_str(), "quasaros-files.desktop", "one left");
    str_eq(model.pins_text(&pins).as_str(),
           "# QuasarOS Dock: the pinned applications, one desktop file ID per line.\nquasaros-files.desktop\n",
           "the file's text");
    Vec<String<Heap>, Heap> back = Vec::<String<Heap>, Heap>.with(Heap.new());
    that(model.parse_pins(model.pins_text(&pins).as_str(), &mut back) == 0 && joined(&back).as_str() == joined(&pins).as_str(),
         "the text reads back as the same list");

    // ---- window classes
    Vec<launcher.App, Heap> a = apps();
    str_eq(model.window_class(a.at(0)).as_str(), "foot", "file ID without .desktop");
    str_eq(model.window_class(a.at(1)).as_str(), "org.quasaros.Files", "StartupWMClass first");
    str_eq(model.window_class(a.at(3)).as_str(), "quasar.org.example.hello", "a bundle's entry");
    str_eq(model.window_class(a.at(4)).as_str(), "quasar.app-My_Tool", "a bundle without identifier or entry");
    str_eq(model.window_class(a.at(5)).as_str(), "quasar.org.example.calc", "a bundle with identifier, no entry");
    that(model.owns(a.at(1), "org.quasaros.Files"), "Files owns its class");
    that(model.owns(a.at(1), "quasaros-files"), "and its file ID's stem");
    that(model.owns(a.at(0), "Foot"), "ASCII case is ignored");
    that(!model.owns(a.at(0), "foo"), "a prefix is not a match");
    that(!model.owns(a.at(0), ""), "an empty app ID belongs to nobody");
    that(!model.owns(a.at(3), "quasar-org.example.hello"), "a bundle's file ID stem does not count");
    that(model.owner(&a, "quasar.org.example.calc") == 5, "owner finds a bundle without entry");
    that(model.owner(&a, "nothing.here") == a.len(), "no owner");
    that(model.same("ABC", "abc") && !model.same("abc", "abd") && !model.same("ab", "abc"), "same");

    // ---- items: pinned only
    toplevels.List l = toplevels.empty();
    Vec<model.Item, Heap> it = Vec::<model.Item, Heap>.with(Heap.new());
    model.parse_pins("quasaros-files.desktop\nfoot.desktop\nmissing.desktop\nquasar:/opt/Calc.app\n", &mut pins);
    model.build(&a, &pins, &l, &mut it);
    str_eq(items(&it, &l).as_str(),
           "1\tquasaros-files.desktop\torg.quasaros.Files\tpinned\t-\tFiles|2\tfoot.desktop\tfoot\tpinned\t-\tFoot|3\tquasar:/opt/Calc.app\tquasar.org.example.calc\tpinned\t-\tCalculator",
           "pinned in the list's order; an ID no application has is left out");
    str_eq(it.at(0)->icon.as_str(), "quasaros-files", "the application's icon");

    // ---- items: windows join their pinned application or come after
    window(&mut l, 10, "foot", "shell 1", 0);
    window(&mut l, 11, "unknown.app", "Some Tool", 0);
    window(&mut l, 12, "org.quasaros.Files", "Home", toplevels.ACTIVATED);
    window(&mut l, 13, "quasaros-settings", "Settings", 0);
    window(&mut l, 14, "foot", "shell 2", 0);
    window(&mut l, 15, "unknown.app", "Some Tool 2", 0);
    window(&mut l, 16, "", "", 0);
    window(&mut l, 17, "", "Untitled", 0);
    toplevels.add(&mut l, 18);   // announced, not done: not listed
    toplevels.set_app_id(&mut l, 18, "late.app");
    model.build(&a, &pins, &l, &mut it);
    str_eq(items(&it, &l).as_str(),
           "1\tquasaros-files.desktop\torg.quasaros.Files\tpinned,running,active\t3\tFiles|2\tfoot.desktop\tfoot\tpinned,running\t1,5\tFoot|3\tquasar:/opt/Calc.app\tquasar.org.example.calc\tpinned\t-\tCalculator|4\t-\tunknown.app\trunning\t2,6\tSome Tool|5\tquasaros-settings.desktop\tquasaros-settings\trunning\t4\tSettings|6\t-\t\trunning\t7\tWindow|7\t-\t\trunning\t8\tUntitled",
           "merged by app ID; others by first window; no app ID, one item each");
    that(!it.at(3)->has_app && it.at(4)->has_app, "an item without an application");

    // ---- items: order follows the first window still open
    toplevels.closed(&mut l, 11);
    model.build(&a, &pins, &l, &mut it);
    str_eq(it.at(3)->class_.as_str(), "quasaros-settings", "Settings moves up when Some Tool's first window closes");
    str_eq(it.at(4)->name.as_str(), "Some Tool 2", "the name comes from its first window still open");
    toplevels.closed(&mut l, 15);
    toplevels.closed(&mut l, 16);
    toplevels.closed(&mut l, 17);
    model.build(&a, &pins, &l, &mut it);
    that(it.len() == 4, "items without windows and pins go");

    // ---- find
    that(model.find(&it, "1") == 0, "position 1");
    that(model.find(&it, "4") == 3, "position 4");
    that(model.find(&it, "0") == it.len(), "position 0 is none");
    that(model.find(&it, "5") == it.len(), "past the end is none");
    that(model.find(&it, "foot.desktop") == 1, "by ID");
    that(model.find(&it, "org.quasaros.Files") == 0, "by app ID");
    that(model.find(&it, "Foot") == it.len(), "names do not count");
    that(model.find(&it, "") == it.len(), "empty is none");

    // ---- clicks: a pinned application without windows starts
    model.build(&a, &pins, &l, &mut it);
    str_eq(kind(model.click(it.at(2), &l)), "start", "no window: start");
    str_eq(kind(model.middle_click(it.at(2))), "start", "middle click: start");

    // ---- clicks: the active application's only window is minimised
    model.Action c = model.click(it.at(0), &l);
    str_eq(kind(c), "minimize", "active, one window: minimise");
    that(l.windows.at(c.window)->id == 3, "Files's window");

    // ---- clicks: an application not active gets its most recent window
    set(&mut l, 12, 0);
    set(&mut l, 14, toplevels.ACTIVATED);
    set(&mut l, 14, 0);
    set(&mut l, 12, toplevels.ACTIVATED);
    model.build(&a, &pins, &l, &mut it);
    c = model.click(it.at(1), &l);
    str_eq(kind(c), "activate", "not active: activate");
    that(l.windows.at(c.window)->id == 5, "the window active last (shell 2)");
    that(!c.restore, "not minimised: no restore");

    // ---- clicks: with several windows, the next one after the active
    set(&mut l, 12, 0);
    set(&mut l, 10, toplevels.ACTIVATED);
    model.build(&a, &pins, &l, &mut it);
    c = model.click(it.at(1), &l);
    str_eq(kind(c), "activate", "active with two windows: activate");
    that(l.windows.at(c.window)->id == 5, "the next one");
    set(&mut l, 10, 0);
    set(&mut l, 14, toplevels.ACTIVATED);
    model.build(&a, &pins, &l, &mut it);
    c = model.click(it.at(1), &l);
    that(l.windows.at(c.window)->id == 1, "after the last, the first");

    // ---- clicks: a minimised window is shown again
    set(&mut l, 14, 0);
    set(&mut l, 13, toplevels.MINIMIZED);
    model.build(&a, &pins, &l, &mut it);
    usize s = model.find(&it, "quasaros-settings.desktop");
    c = model.click(it.at(s), &l);
    str_eq(kind(c), "activate", "minimised: activate");
    that(c.restore, "with restore");
    str_eq(model.flags(it.at(s)).as_str(), "running,minimized", "its only window minimised: the flag");
    window(&mut l, 30, "quasaros-settings", "Settings 2", 0);
    model.build(&a, &pins, &l, &mut it);
    s = model.find(&it, "quasaros-settings.desktop");
    str_eq(model.flags(it.at(s)).as_str(), "running", "one of two windows minimised: no flag");
    toplevels.closed(&mut l, 30);

    // ---- clicks: never active, the first window
    toplevels.List fresh = toplevels.empty();
    window(&mut fresh, 1, "foot", "a", 0);
    window(&mut fresh, 2, "foot", "b", 0);
    model.build(&a, &pins, &fresh, &mut it);
    c = model.click(it.at(1), &fresh);
    that(c.kind == model.ACTIVATE && fresh.windows.at(c.window)->id == 1, "none active yet: the first");

    // ---- clicks: windows no application stands for
    window(&mut fresh, 3, "unknown.app", "x", 0);
    model.build(&a, &pins, &fresh, &mut it);
    usize u = model.find(&it, "unknown.app");
    str_eq(kind(model.click(it.at(u), &fresh)), "activate", "an unknown app's window is activated");
    str_eq(kind(model.middle_click(it.at(u))), "nothing", "but nothing can start it");
    model.Item empty_item = model.Item{.id = model.owned(""), .name = model.owned("x"), .icon = model.owned(""),
                                       .class_ = model.owned("x"), .pinned = false, .has_app = false, .app = 0,
                                       .windows = Vec::<usize, Heap>.with(Heap.new()), .active = false,
                                       .minimized = false};
    str_eq(kind(model.click(&empty_item, &fresh)), "nothing", "no application and no window: nothing");

    // ---- names in lines are one line
    window(&mut fresh, 4, "weird.app", "two\tparts\nlines", 0);
    model.build(&a, &pins, &fresh, &mut it);
    usize wd = model.find(&it, "weird.app");
    str_eq(model.line(1, it.at(wd), &fresh).as_str(), "1\t-\tweird.app\trunning\t4\ttwo parts lines",
           "control characters in the title become spaces");

    unsafe {
        io.println("test_dock: {} passed, {} failed", PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
