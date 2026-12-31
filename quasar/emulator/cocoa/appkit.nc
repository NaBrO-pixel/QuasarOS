// emulator.cocoa.appkit: AppKit's symbol table (docs/FRAMEWORKS.md §7).
//
// So far: NSBeep, and the text classes, attribute keys and string drawing
// of A3 (cocoa/textkit.nc). Windows, views, events and NSApplication come
// with A4 and later (docs/APPKIT.md §4).
@mode(controlled) module emulator.cocoa.appkit;
import emulator.cocoa.arrayctl;
import emulator.cocoa.bezier;
import emulator.cocoa.bindctl;
import emulator.cocoa.bindings;
import emulator.cocoa.cells;
import emulator.cocoa.nscolor;
import emulator.cocoa.nsimage;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.cocoa.event;
import emulator.cocoa.application;
import emulator.cocoa.pasteboard;
import emulator.cocoa.container;
import emulator.cocoa.control;
import emulator.cocoa.controller;
import emulator.cocoa.textstore;
import emulator.cocoa.textview;
import emulator.cocoa.fields;
import emulator.cocoa.search;
import emulator.cocoa.matrix;
import emulator.cocoa.tokens;
import emulator.cocoa.menu;
import emulator.cocoa.scroll;
import emulator.cocoa.table;
import emulator.cocoa.layout;
import emulator.cocoa.modal;
import emulator.cocoa.alert;
import emulator.cocoa.workspace;
import emulator.cocoa.filepanel;
import emulator.cocoa.document;
import emulator.cocoa.drag;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibviews;
import emulator.cocoa.nibcontrols;
import emulator.cocoa.nibwindows;
import emulator.cocoa.nibtables;
import emulator.cocoa.nibload;
import emulator.cocoa.fontmanager;
import emulator.cocoa.webkit;
import emulator.cocoa.nibstack;
import emulator.libraries.cf.base;

extern "C" {
    c_int write(c_int fd, const u8* buf, usize n);
    c_int isatty(c_int fd);
}

// There is no sound output yet: the BEL character goes to standard error
// when it is a terminal, which makes the terminal beep.
extern "C" void quasar_NSBeep() {
    unsafe {
        if (isatty(2) != 0) write(2, "\x07".as_ptr(), 1);
    }
}

// The C names this module provides (with Mach-O's leading underscore), by
// index; address(i) is the definition of name(i).
// The parts of AppKit, each a module with its own exported symbols.
constexpr u32 PARTS = 34;
u32 part_count(u32 j) {
    switch (j) {
        case 0: return textkit.COUNT;
        case 1: return nscolor.COUNT;
        case 2: return bezier.COUNT;
        case 3: return nsimage.COUNT;
        case 4: return view.COUNT;
        case 5: return window.COUNT;
        case 6: return event.COUNT;
        case 7: return application.COUNT;
        case 8: return pasteboard.COUNT;
        case 9: return control.COUNT;
        case 10: return fields.COUNT;
        case 11: return menu.COUNT;
        case 12: return scroll.COUNT;
        case 13: return table.COUNT;
        case 14: return layout.COUNT;
        case 15: return container.COUNT;
        case 16: return controller.COUNT;
        case 17: return textstore.COUNT;
        case 18: return textview.COUNT;
        case 19: return modal.COUNT;
        case 20: return alert.COUNT;
        case 21: return workspace.COUNT;
        case 22: return filepanel.COUNT;
        case 23: return document.COUNT;
        case 24: return drag.COUNT;
        case 25: return bindings.COUNT;
        case 26: return nibload.COUNT;
        case 27: return bindctl.COUNT;
        case 28: return arrayctl.COUNT;
        case 29: return search.COUNT;
        case 30: return matrix.COUNT;
        case 31: return tokens.COUNT;
        case 32: return cells.COUNT;
        case 33: return fontmanager.COUNT;
        default: return 0;
    }
}
str<'static> part_name(u32 j, u32 k) {
    switch (j) {
        case 0: return textkit.name(k);
        case 1: return nscolor.name(k);
        case 2: return bezier.name(k);
        case 3: return nsimage.name(k);
        case 4: return view.name(k);
        case 5: return window.name(k);
        case 6: return event.name(k);
        case 7: return application.name(k);
        case 8: return pasteboard.name(k);
        case 9: return control.name(k);
        case 10: return fields.name(k);
        case 11: return menu.name(k);
        case 12: return scroll.name(k);
        case 13: return table.name(k);
        case 14: return layout.name(k);
        case 15: return container.name(k);
        case 16: return controller.name(k);
        case 17: return textstore.name(k);
        case 18: return textview.name(k);
        case 19: return modal.name(k);
        case 20: return alert.name(k);
        case 21: return workspace.name(k);
        case 22: return filepanel.name(k);
        case 23: return document.name(k);
        case 24: return drag.name(k);
        case 25: return bindings.name(k);
        case 26: return nibload.name(k);
        case 27: return bindctl.name(k);
        case 28: return arrayctl.name(k);
        case 29: return search.name(k);
        case 30: return matrix.name(k);
        case 31: return tokens.name(k);
        case 32: return cells.name(k);
        case 33: return fontmanager.name(k);
        default: return "";
    }
}
u64 part_address(u32 j, u32 k) {
    switch (j) {
        case 0: return textkit.address(k);
        case 1: return nscolor.address(k);
        case 2: return bezier.address(k);
        case 3: return nsimage.address(k);
        case 4: return view.address(k);
        case 5: return window.address(k);
        case 6: return event.address(k);
        case 7: return application.address(k);
        case 8: return pasteboard.address(k);
        case 9: return control.address(k);
        case 10: return fields.address(k);
        case 11: return menu.address(k);
        case 12: return scroll.address(k);
        case 13: return table.address(k);
        case 14: return layout.address(k);
        case 15: return container.address(k);
        case 16: return controller.address(k);
        case 17: return textstore.address(k);
        case 18: return textview.address(k);
        case 19: return modal.address(k);
        case 20: return alert.address(k);
        case 21: return workspace.address(k);
        case 22: return filepanel.address(k);
        case 23: return document.address(k);
        case 24: return drag.address(k);
        case 25: return bindings.address(k);
        case 26: return nibload.address(k);
        case 27: return bindctl.address(k);
        case 28: return arrayctl.address(k);
        case 29: return search.address(k);
        case 30: return matrix.address(k);
        case 31: return tokens.address(k);
        case 32: return cells.address(k);
        case 33: return fontmanager.address(k);
        default: return 0;
    }
}

public constexpr u32 COUNT = 1 + textkit.COUNT + nscolor.COUNT + bezier.COUNT + nsimage.COUNT + view.COUNT + window.COUNT + event.COUNT + application.COUNT + pasteboard.COUNT + control.COUNT + fields.COUNT + menu.COUNT + scroll.COUNT + table.COUNT + layout.COUNT + container.COUNT + controller.COUNT + textstore.COUNT + textview.COUNT + modal.COUNT + alert.COUNT + workspace.COUNT + filepanel.COUNT + document.COUNT + drag.COUNT + bindings.COUNT + nibload.COUNT + bindctl.COUNT + arrayctl.COUNT + search.COUNT + matrix.COUNT + tokens.COUNT + cells.COUNT + fontmanager.COUNT;

public str<'static> name(u32 i) {
    if (i == 0) return "_NSBeep";
    u32 k = i - 1;
    for (u32 j = 0; j < PARTS; j++) {
        if (k < part_count(j)) return part_name(j, k);
        k = k - part_count(j);
    }
    return "";
}

public u64 address(u32 i) {
    if (i == 0) return base.fn_addr(quasar_NSBeep);
    u32 k = i - 1;
    for (u32 j = 0; j < PARTS; j++) {
        if (k < part_count(j)) return part_address(j, k);
        k = k - part_count(j);
    }
    return 0;
}

public optional<u64> lookup(str n) {
    if (base.same(n, "_NSBeep")) return some(base.fn_addr(quasar_NSBeep));
    if (textkit.lookup(n) is some(a)) return some(a);
    if (nscolor.lookup(n) is some(a)) return some(a);
    if (bezier.lookup(n) is some(a)) return some(a);
    if (nsimage.lookup(n) is some(a)) return some(a);
    if (view.lookup(n) is some(a)) return some(a);
    if (window.lookup(n) is some(a)) return some(a);
    if (event.lookup(n) is some(a)) return some(a);
    if (application.lookup(n) is some(a)) return some(a);
    if (pasteboard.lookup(n) is some(a)) return some(a);
    if (control.lookup(n) is some(a)) return some(a);
    if (fields.lookup(n) is some(a)) return some(a);
    if (menu.lookup(n) is some(a)) return some(a);
    if (scroll.lookup(n) is some(a)) return some(a);
    if (table.lookup(n) is some(a)) return some(a);
    if (layout.lookup(n) is some(a)) return some(a);
    if (container.lookup(n) is some(a)) return some(a);
    if (controller.lookup(n) is some(a)) return some(a);
    if (textstore.lookup(n) is some(a)) return some(a);
    if (textview.lookup(n) is some(a)) return some(a);
    if (modal.lookup(n) is some(a)) return some(a);
    if (alert.lookup(n) is some(a)) return some(a);
    if (workspace.lookup(n) is some(a)) return some(a);
    if (filepanel.lookup(n) is some(a)) return some(a);
    if (document.lookup(n) is some(a)) return some(a);
    if (drag.lookup(n) is some(a)) return some(a);
    if (bindings.lookup(n) is some(a)) return some(a);
    if (nibload.lookup(n) is some(a)) return some(a);
    if (bindctl.lookup(n) is some(a)) return some(a);
    if (arrayctl.lookup(n) is some(a)) return some(a);
    if (search.lookup(n) is some(a)) return some(a);
    if (matrix.lookup(n) is some(a)) return some(a);
    if (tokens.lookup(n) is some(a)) return some(a);
    if (cells.lookup(n) is some(a)) return some(a);
    if (fontmanager.lookup(n) is some(a)) return some(a);
    return none;
}

public bool is_data(str n) { return textkit.is_data(n) || nscolor.is_data(n) || bezier.is_data(n) || nsimage.is_data(n) || view.is_data(n) || window.is_data(n) || event.is_data(n) || application.is_data(n) || pasteboard.is_data(n) || control.is_data(n) || fields.is_data(n) || menu.is_data(n) || scroll.is_data(n) || table.is_data(n) || layout.is_data(n) || container.is_data(n) || controller.is_data(n) || textstore.is_data(n) || textview.is_data(n) || modal.is_data(n) || alert.is_data(n) || workspace.is_data(n) || filepanel.is_data(n) || document.is_data(n) || drag.is_data(n) || bindings.is_data(n) || nibload.is_data(n) || bindctl.is_data(n) || arrayctl.is_data(n) || search.is_data(n) || matrix.is_data(n) || tokens.is_data(n) || cells.is_data(n) || fontmanager.is_data(n); }

public void install() {
    textkit.install();
    nscolor.install();
    bezier.install();
    nsimage.install();
    view.install();
    window.install();
    event.install();
    application.install();
    pasteboard.install();
    control.install();
    cells.install();
    fields.install();
    search.install();
    matrix.install();
    tokens.install();
    menu.install();
    scroll.install();
    table.install();
    layout.install();
    container.install();
    controller.install();
    textstore.install();
    textview.install();
    modal.install();
    alert.install();
    workspace.install();
    filepanel.install();
    document.install();
    drag.install();
    bindings.install();
    nibcoder.install();
    nibviews.install();
    nibcontrols.install();
    nibwindows.install();
    nibtables.install();
    nibstack.install();
    nibload.install();
    webkit.install();
    fontmanager.install();
    bindctl.install();
    arrayctl.install();
}
