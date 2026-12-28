// mainnib: writes the main nib of the AppKit suite's nib application
// (tests/appkit/programs/nibapp.m; docs/APPKIT.md A9d): a NIBArchive
// file made byte by byte (tests/support/nibwrite.nc, as the unit tests
// make theirs), Quasar's own test material.
//
//   mainnib FILE [missing]
//
// File's Owner is the application; the nib has the program's delegate
// (NibDelegate; with "missing", a class the program does not have), a
// window visible at launch with a button whose action goes to the
// delegate, and the main menu (File > Quit, terminate: to First
// Responder); the application's delegate outlet and the delegate's window
// outlet. Exit status 0, or 2 on a usage or write error.
@mode(controlled) module emulator.tests.validate.mainnib;
import std.env;
import std.fs;
import std.heap.{Heap};
import std.io;
import alloc.vec.{Vec};
import emulator.tests.support.nibframe.{Frame, frame_new, string_class, nsstring, head};
import emulator.tests.support.nibwrite as nw;
import emulator.tests.support.nibwrite.{W, w_new, key, class, v_int, v_bool, v_double, v_float, v_data, v_nil, v_ref, finish};

Vec<u8, Heap> main_nib(u32 v) {
    Frame f = frame_new();
    u32 cs = string_class(&mut f);
    u32 kb = key(&mut f.w, "NS.bytes");
    u32 c_NSButton = class(&mut f.w, "NSButton");
    u32 c_NSButtonCell = class(&mut f.w, "NSButtonCell");
    u32 c_NSMenu = class(&mut f.w, "NSMenu");
    u32 c_NSMenuItem = class(&mut f.w, "NSMenuItem");
    u32 c_NSNibControlConnector = class(&mut f.w, "NSNibControlConnector");
    u32 c_NSNibOutletConnector = class(&mut f.w, "NSNibOutletConnector");
    u32 c_NSView = class(&mut f.w, "NSView");
    u32 c_NSWindowTemplate = class(&mut f.w, "NSWindowTemplate");
    u32 k_NSCell = key(&mut f.w, "NSCell");
    u32 k_NSContents = key(&mut f.w, "NSContents");
    u32 k_NSControlView = key(&mut f.w, "NSControlView");
    u32 k_NSDestination = key(&mut f.w, "NSDestination");
    u32 k_NSFrame = key(&mut f.w, "NSFrame");
    u32 k_NSFrameSize = key(&mut f.w, "NSFrameSize");
    u32 k_NSKeyEquiv = key(&mut f.w, "NSKeyEquiv");
    u32 k_NSKeyEquivModMask = key(&mut f.w, "NSKeyEquivModMask");
    u32 k_NSLabel = key(&mut f.w, "NSLabel");
    u32 k_NSMenu = key(&mut f.w, "NSMenu");
    u32 k_NSMenuItems = key(&mut f.w, "NSMenuItems");
    u32 k_NSName = key(&mut f.w, "NSName");
    u32 k_NSScreenRect = key(&mut f.w, "NSScreenRect");
    u32 k_NSSource = key(&mut f.w, "NSSource");
    u32 k_NSSubmenu = key(&mut f.w, "NSSubmenu");
    u32 k_NSSubviews = key(&mut f.w, "NSSubviews");
    u32 k_NSSuperview = key(&mut f.w, "NSSuperview");
    u32 k_NSTitle = key(&mut f.w, "NSTitle");
    u32 k_NSWTFlags = key(&mut f.w, "NSWTFlags");
    u32 k_NSWindowBacking = key(&mut f.w, "NSWindowBacking");
    u32 k_NSWindowClass = key(&mut f.w, "NSWindowClass");
    u32 k_NSWindowRect = key(&mut f.w, "NSWindowRect");
    u32 k_NSWindowStyleMask = key(&mut f.w, "NSWindowStyleMask");
    u32 k_NSWindowTitle = key(&mut f.w, "NSWindowTitle");
    u32 k_NSWindowView = key(&mut f.w, "NSWindowView");
    head(&mut f, 0);
    nw.object(&mut f.w, f.c_custom, 1);  // #2 owner
    v_ref(&mut f.w, f.k_name, 23);
    nw.object(&mut f.w, f.c_arr, 9);  // #3 keys
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 7);
    v_ref(&mut f.w, f.k_elem, 8);
    v_ref(&mut f.w, f.k_elem, 9);
    v_ref(&mut f.w, f.k_elem, 11);
    v_ref(&mut f.w, f.k_elem, 13);
    v_ref(&mut f.w, f.k_elem, 15);
    v_ref(&mut f.w, f.k_elem, 16);
    v_ref(&mut f.w, f.k_elem, 18);
    nw.object(&mut f.w, f.c_arr, 9);  // #4 vals
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 8);
    v_ref(&mut f.w, f.k_elem, 9);
    v_ref(&mut f.w, f.k_elem, 2);
    v_ref(&mut f.w, f.k_elem, 13);
    v_ref(&mut f.w, f.k_elem, 15);
    v_ref(&mut f.w, f.k_elem, 16);
    nw.object(&mut f.w, f.c_marr, 5);  // #5 conns
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 19);
    v_ref(&mut f.w, f.k_elem, 20);
    v_ref(&mut f.w, f.k_elem, 21);
    v_ref(&mut f.w, f.k_elem, 22);
    nw.object(&mut f.w, f.c_mset, 2);  // #6 vis
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 8);
    nw.object(&mut f.w, f.c_custom, 1);  // #7 del
    v_ref(&mut f.w, f.k_name, v == 1 ? 24 : 25);
    nw.object(&mut f.w, c_NSWindowTemplate, 8);  // #8 win
    v_ref(&mut f.w, k_NSWindowClass, 26);
    v_ref(&mut f.w, k_NSWindowRect, 27);
    v_int(&mut f.w, k_NSWindowStyleMask, 15);
    v_int(&mut f.w, k_NSWindowBacking, 2);
    v_int(&mut f.w, k_NSWTFlags, 0x60781000);
    v_ref(&mut f.w, k_NSWindowTitle, 28);
    v_ref(&mut f.w, k_NSWindowView, 9);
    v_ref(&mut f.w, k_NSScreenRect, 29);
    nw.object(&mut f.w, c_NSView, 2);  // #9 cview
    v_ref(&mut f.w, k_NSFrameSize, 30);
    v_ref(&mut f.w, k_NSSubviews, 10);
    nw.object(&mut f.w, f.c_marr, 2);  // #10 csubs
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 11);
    nw.object(&mut f.w, c_NSButton, 3);  // #11 btn
    v_ref(&mut f.w, k_NSFrame, 31);
    v_ref(&mut f.w, k_NSCell, 12);
    v_ref(&mut f.w, k_NSSuperview, 9);
    nw.object(&mut f.w, c_NSButtonCell, 2);  // #12 bcell
    v_ref(&mut f.w, k_NSContents, 32);
    v_ref(&mut f.w, k_NSControlView, 11);
    nw.object(&mut f.w, c_NSMenu, 3);  // #13 menu
    v_ref(&mut f.w, k_NSTitle, 33);
    v_ref(&mut f.w, k_NSMenuItems, 14);
    v_ref(&mut f.w, k_NSName, 34);
    nw.object(&mut f.w, f.c_marr, 2);  // #14 items
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 15);
    nw.object(&mut f.w, c_NSMenuItem, 4);  // #15 i_file
    v_ref(&mut f.w, k_NSTitle, 35);
    v_ref(&mut f.w, k_NSKeyEquiv, 36);
    v_ref(&mut f.w, k_NSMenu, 13);
    v_ref(&mut f.w, k_NSSubmenu, 16);
    nw.object(&mut f.w, c_NSMenu, 2);  // #16 sub
    v_ref(&mut f.w, k_NSTitle, 35);
    v_ref(&mut f.w, k_NSMenuItems, 17);
    nw.object(&mut f.w, f.c_marr, 2);  // #17 subitems
    v_bool(&mut f.w, f.k_inl, true);
    v_ref(&mut f.w, f.k_elem, 18);
    nw.object(&mut f.w, c_NSMenuItem, 4);  // #18 i_quit
    v_ref(&mut f.w, k_NSTitle, 37);
    v_ref(&mut f.w, k_NSKeyEquiv, 38);
    v_int(&mut f.w, k_NSKeyEquivModMask, 0x100000);
    v_ref(&mut f.w, k_NSMenu, 16);
    nw.object(&mut f.w, c_NSNibOutletConnector, 3);  // #19 c_del
    v_ref(&mut f.w, k_NSSource, 2);
    v_ref(&mut f.w, k_NSDestination, 7);
    v_ref(&mut f.w, k_NSLabel, 39);
    nw.object(&mut f.w, c_NSNibOutletConnector, 3);  // #20 c_win
    v_ref(&mut f.w, k_NSSource, 7);
    v_ref(&mut f.w, k_NSDestination, 8);
    v_ref(&mut f.w, k_NSLabel, 40);
    nw.object(&mut f.w, c_NSNibControlConnector, 3);  // #21 c_btn
    v_ref(&mut f.w, k_NSSource, 11);
    v_ref(&mut f.w, k_NSDestination, 7);
    v_ref(&mut f.w, k_NSLabel, 41);
    nw.object(&mut f.w, c_NSNibControlConnector, 3);  // #22 c_quit
    v_ref(&mut f.w, k_NSSource, 18);
    v_nil(&mut f.w, k_NSDestination);
    v_ref(&mut f.w, k_NSLabel, 42);
    nsstring(&mut f, cs, kb, "NSApplication");  // #23
    nsstring(&mut f, cs, kb, "NibMissingDelegate");  // #24
    nsstring(&mut f, cs, kb, "NibDelegate");  // #25
    nsstring(&mut f, cs, kb, "NSWindow");  // #26
    nsstring(&mut f, cs, kb, "{{100, 200}, {320, 120}}");  // #27
    nsstring(&mut f, cs, kb, "From the nib");  // #28
    nsstring(&mut f, cs, kb, "{{0, 0}, {1280, 800}}");  // #29
    nsstring(&mut f, cs, kb, "{320, 120}");  // #30
    nsstring(&mut f, cs, kb, "{{20, 20}, {100, 24}}");  // #31
    nsstring(&mut f, cs, kb, "Press");  // #32
    nsstring(&mut f, cs, kb, "Main");  // #33
    nsstring(&mut f, cs, kb, "_NSMainMenu");  // #34
    nsstring(&mut f, cs, kb, "File");  // #35
    nsstring(&mut f, cs, kb, "");  // #36
    nsstring(&mut f, cs, kb, "Quit");  // #37
    nsstring(&mut f, cs, kb, "q");  // #38
    nsstring(&mut f, cs, kb, "delegate");  // #39
    nsstring(&mut f, cs, kb, "window");  // #40
    nsstring(&mut f, cs, kb, "pressed:");  // #41
    nsstring(&mut f, cs, kb, "terminate:");  // #42
    return finish(&f.w);
}

int main(void) {
    usize n = env.args_len();
    if (n != 2 && n != 3) {
        io.eprintln("usage: mainnib FILE [missing]");
        return 2;
    }
    u32 v = 0;
    if (n == 3) {
        str a = env.arg(2).unwrap();
        if (a.len != 7 || a[0] != u8('m')) {
            io.eprintln("usage: mainnib FILE [missing]");
            return 2;
        }
        v = 1;
    }
    Vec<u8, Heap> b = main_nib(v);
    str path = env.arg(1).unwrap();
    if (fs.write_file(path, b.as_slice()) is err(e)) {
        io.eprintln("mainnib: cannot write {}", path);
        return 2;
    }
    return 0;
}
