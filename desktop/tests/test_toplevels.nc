// Unit tests of desktop.wayland.toplevels (the protocol client is tested
// against labwc in tests/windows.sh).
@mode(controlled) module desktop.tests.test_toplevels;
import std.io;
import alloc.string.{String};
import alloc.vec.{Vec};
import std.heap.{Heap};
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

// The lines of the listed windows, joined by '|'.
String<Heap> lines(const toplevels.List& l) {
    String<Heap> s = toplevels.owned("");
    for (usize i = 0; i < l->windows.len(); i++) {
        if (!l->windows.at(i)->ready) continue;
        if (s.len() > 0) s.push('|');
        s.push_str(toplevels.line(l->windows.at(i)).as_str());
    }
    return s;
}

u32 bits(u32 a, u32 b, u32 c) {
    Vec<u32, Heap> v = Vec::<u32, Heap>.with(Heap.new());
    if (a != 99) v.push(a);
    if (b != 99) v.push(b);
    if (c != 99) v.push(c);
    return toplevels.state_bits(&v);
}

int main(void) {
    toplevels.List l = toplevels.empty();

    // ---- a window's first announcement
    toplevels.add(&mut l, 100);
    toplevels.set_title(&mut l, 100, "One");
    toplevels.set_app_id(&mut l, 100, "test.one");
    str_eq(lines(&l).as_str(), "", "not listed before its first done");
    that(toplevels.done(&mut l, 100), "the first done is news");
    str_eq(lines(&l).as_str(), "1\ttest.one\t-\tOne", "listed after done");
    that(!toplevels.done(&mut l, 100), "a later done is not");

    // ---- changes take effect together, on done
    toplevels.set_title(&mut l, 100, "One, changed");
    toplevels.set_state(&mut l, 100, bits(2, 0, 99));
    str_eq(lines(&l).as_str(), "1\ttest.one\t-\tOne", "nothing changes before done");
    toplevels.done(&mut l, 100);
    str_eq(lines(&l).as_str(), "1\ttest.one\tmaximized,activated\tOne, changed", "both change on done");
    toplevels.set_state(&mut l, 100, 0);
    toplevels.done(&mut l, 100);
    str_eq(lines(&l).as_str(), "1\ttest.one\t-\tOne, changed", "states can be cleared; the title stays");

    // ---- a second window, IDs in order, repeats and unknown handles
    toplevels.add(&mut l, 200);
    toplevels.add(&mut l, 100);
    that(l.windows.len() == 2, "a repeated handle is not added twice");
    toplevels.set_app_id(&mut l, 200, "test.two");
    toplevels.set_title(&mut l, 200, "Two");
    toplevels.done(&mut l, 200);
    str_eq(lines(&l).as_str(), "1\ttest.one\t-\tOne, changed|2\ttest.two\t-\tTwo", "two windows");
    toplevels.set_title(&mut l, 999, "nobody");
    that(!toplevels.done(&mut l, 999), "done for an unknown handle");
    that(!toplevels.closed(&mut l, 999), "closed for an unknown handle");

    // ---- states
    that(bits(0, 1, 2) == (toplevels.MAXIMIZED | toplevels.MINIMIZED | toplevels.ACTIVATED), "state values");
    that(bits(3, 99, 99) == toplevels.FULLSCREEN, "fullscreen");
    that(bits(7, 42, 99) == 0, "unknown state values are left out");
    str_eq(toplevels.state_names(toplevels.FULLSCREEN | toplevels.MINIMIZED).as_str(), "minimized,fullscreen", "state names");

    // ---- text from the compositor
    toplevels.set_title(&mut l, 200, "a\tb\nc");
    toplevels.done(&mut l, 200);
    str_eq(l.windows.at(1)->title.as_str(), "a b c", "tabs and newlines become spaces");
    u8[3] ctl = {'x', 1, 0x7f};
    str ctls = &ctl;
    str_eq(toplevels.clean(ctls).as_str(), "x  ", "control characters");
    str_eq(toplevels.clean("Grüße").as_str(), "Grüße", "UTF-8 is kept");

    // ---- targets
    Vec<usize, Heap> m = Vec::<usize, Heap>.with(Heap.new());
    toplevels.matching(&l, "test.two", &mut m);
    that(m.len() == 1 && *m.at(0) == 1, "by app ID");
    toplevels.matching(&l, "2", &mut m);
    that(m.len() == 1 && *m.at(0) == 1, "by ID");
    toplevels.matching(&l, "3", &mut m);
    that(m.len() == 0, "an ID nobody has");
    toplevels.matching(&l, "test", &mut m);
    that(m.len() == 0, "an app ID must match whole");
    toplevels.matching(&l, "", &mut m);
    that(m.len() == 0, "an empty target");
    toplevels.matching(&l, "12345678901", &mut m);
    that(m.len() == 0, "a long number is an app ID");
    toplevels.add(&mut l, 300);
    toplevels.set_app_id(&mut l, 300, "test.two");
    toplevels.matching(&l, "test.two", &mut m);
    that(m.len() == 1, "a window not done yet does not match");
    toplevels.done(&mut l, 300);
    toplevels.matching(&l, "test.two", &mut m);
    that(m.len() == 2, "two windows with one app ID");

    // ---- closing
    that(toplevels.closed(&mut l, 200), "closed");
    str_eq(lines(&l).as_str(), "1\ttest.one\t-\tOne, changed|3\ttest.two\t-\t", "the others keep their IDs");
    toplevels.add(&mut l, 200);
    toplevels.done(&mut l, 200);
    that(l.windows.at(2)->id == 4, "a handle seen again is a new window with a new ID");

    // ---- globals
    Vec<toplevels.Global, Heap> g = Vec::<toplevels.Global, Heap>.with(Heap.new());
    g.push(toplevels.Global{.name = 1, .interface_name = toplevels.owned("wl_seat"), .version = 9});
    g.push(toplevels.Global{.name = 7, .interface_name = toplevels.owned("zwlr_foreign_toplevel_manager_v1"), .version = 2});
    that(toplevels.find_global(&g, "zwlr_foreign_toplevel_manager_v1", 1) == 1, "found");
    that(toplevels.find_global(&g, "zwlr_foreign_toplevel_manager_v1", 3) == 2, "too old a version is not found");
    that(toplevels.find_global(&g, "ext_foreign_toplevel_list_v1", 1) == 2, "a global the compositor lacks");
    that(toplevels.bind_version(2, 3) == 2 && toplevels.bind_version(9, 3) == 3, "the bound version");
    toplevels.remove_global(&mut g, 7);
    that(toplevels.find_global(&g, "zwlr_foreign_toplevel_manager_v1", 1) == 1 && g.len() == 1, "a removed global");
    toplevels.remove_global(&mut g, 42);
    that(g.len() == 1, "removing an unknown global");

    // ---- when each window was last active
    toplevels.List t = toplevels.empty();
    toplevels.add(&mut t, 1);
    toplevels.add(&mut t, 2);
    toplevels.done(&mut t, 1);
    toplevels.done(&mut t, 2);
    that(t.windows.at(0)->active_at == 0 && t.windows.at(1)->active_at == 0, "never active: 0");
    toplevels.set_state(&mut t, 2, toplevels.ACTIVATED);
    toplevels.done(&mut t, 2);
    toplevels.set_state(&mut t, 2, 0);
    toplevels.done(&mut t, 2);
    toplevels.set_state(&mut t, 1, toplevels.ACTIVATED);
    toplevels.done(&mut t, 1);
    that(t.windows.at(1)->active_at == 1 && t.windows.at(0)->active_at == 2, "each activation counts on");
    toplevels.set_title(&mut t, 1, "still active");
    toplevels.done(&mut t, 1);
    that(t.windows.at(0)->active_at == 2, "staying active does not count again");
    toplevels.set_state(&mut t, 2, toplevels.MINIMIZED);
    toplevels.done(&mut t, 2);
    that(t.windows.at(1)->active_at == 1, "other states do not count");

    unsafe {
        io.println("test_toplevels: {} passed, {} failed", PASSED, FAILED);
        return FAILED == 0 ? 0 : 1;
    }
}
