@mode(controlled) module emulator.cocoa.nibwindows;
// emulator.cocoa.nibwindows: windows, menus, pop-up buttons and tab views
// from nibs (APPKIT.md A9c3, NIBS.md §11).
//
// - NSWindowTemplate entries: the window of the class NSWindowClass names
//   (NSWindow, NSPanel or a program's subclass), set up by Quasar's
//   -initWithContentRect:styleMask:backing:defer: called as a function (a
//   program's override is not run), with its content view, title, sizes and
//   the flags learned from the studied nibs (NIBS.md §11).
// - NSMenu and NSMenuItem -initWithCoder:; an item's target is not applied
//   where it is Quasar's own business: a submenu's item (submenuAction: to
//   its submenu) and a pop-up's item (_popUpItemAction: to the pop-up's
//   cell), which Quasar's menus and pop-ups handle themselves.
// - NSPopUpButton: its NSPopUpButtonCell (Quasar keeps a pop-up's state in
//   the button) read as an entry its owner reads (nibcoder, AD-13).
// - NSTabView keys and NSTabViewItem -initWithCoder:.
//
// What the studied nibs do not use fails, naming the key or value.

import emulator.cocoa.container;
import emulator.cocoa.menu;
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibcontrols as nc;
import emulator.cocoa.nibviews as nv;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;

u64 sel(str s) { return fbase.sel(s); }
bool failed(u64 c) { return nibcoder.coder_failed(c); }
bool kind(u64 o, u64 k) { return o != 0 && k != 0 && fbase.kind_of(o, k); }
// Whether class k is of or descends from class of.
bool descends(u64 k, u64 of) {
    u64 x = k;
    for (u32 g = 0; x != 0 && g < 64; g++) {
        if (x == of) return true;
        x = classes.superclass(x);
    }
    return false;
}

// Classes looked up at install (classes.LOCK held): 0 NSWindow, 1 NSTabView,
// 2 NSTabViewItem.
static u64[4] KNOWN = {};
u64 known(u32 i) { unsafe { return KNOWN[usize(i)]; } }

// Fails with "class <entry>: <a><name><b>".
void fail_named(u64 c, str a, u64 name, str b) {
    u64 cn = nibcoder.entry_class_name(c);
    u64 m = string.empty_mutable();
    string.append_str(m, "class ");
    if (cn != 0) string.append(m, cn);
    string.append_str(m, ": ");
    string.append_str(m, a);
    if (name != 0) string.append(m, name);
    string.append_str(m, b);
    nibcoder.coder_fail_text(c, m);
    object.release(m);
    if (cn != 0) object.release(cn);
}

extern "C" void quasar_nibwindows_stub_size(u64 o, u64 s, geometry.Size z) {}
void set_size(u64 o, str s, geometry.Size z) {
    @callconv(c) void fn(u64, u64, geometry.Size) f = quasar_nibwindows_stub_size;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        f(o, sl, z);
    }
}
u64 selector_of(u64 name) {
    buf.Buf b = buf.make();
    string.utf8(name, &mut b);
    u64 s = sel(buf.view(&b));
    buf.release(&mut b);
    return s;
}
// The array of objects of class k that key holds (0 when absent); a
// failure when it is not one.
u64 array_of(u64 c, str key, u64 k, str bad) {
    u64 a = nv.obj(c, key);
    if (a == 0) return 0;
    if (base.type_of(a) != base.TYPE_ARRAY) {
        nv.fail_entry(c, bad);
        return 0;
    }
    for (i64 i = 0; i < array.count(a); i++) {
        if (!kind(array.value(a, i), k)) {
            nv.fail_entry(c, bad);
            return 0;
        }
    }
    return a;
}

// ---- windows -------------------------------------------------------------------------------------

// NSWTFlags (NIBS.md §11): 12 hasShadow NO; 19-22 the initial position
// struts (left, right?, top, bottom: not applied, Quasar places the window
// at NSWindowRect); 29 set in every studied window (not shown by the .xib);
// 30 releasedWhenClosed NO; 31 hidesOnDeactivate.
constexpr u64 WT_KNOWN = 0xe0781000;
// The style bits Quasar's SDK declares (NSWindowStyleMask).
constexpr u64 STYLE_KNOWN = 0xf0df;

extern "C" u64 quasar_nib_window_template(u64 c) {
    u64 cn = nv.obj(c, "NSWindowClass");
    if (!nv.is_string(cn)) {
        nv.fail_entry(c, "a window template without NSWindowClass");
        return 0;
    }
    u64 k = nibcoder.class_for_name(cn);
    if (k == 0) {
        fail_named(c, "class ", cn, " (NSWindowClass) is not available");
        return 0;
    }
    if (!descends(k, known(0))) {
        fail_named(c, "class ", cn, " (NSWindowClass) is not a window class");
        return 0;
    }
    if (nv.has(c, "NSWindowBacking") && nv.int64(c, "NSWindowBacking") != 2) {
        nv.fail_entry(c, "NSWindowBacking is not buffered (2)");
        return 0;
    }
    u64 style = bitcast::<u64>(nv.int64(c, "NSWindowStyleMask"));
    if ((style & ~STYLE_KNOWN) != 0) {
        nv.fail_entry(c, "NSWindowStyleMask has bits Quasar does not read");
        return 0;
    }
    u64 flags = nc.word(c, "NSWTFlags", WT_KNOWN, "NSWTFlags has bits Quasar does not read");
    if (failed(c)) return 0;
    geometry.Rect r = nv.rect(c, "NSWindowRect");
    u64 sub = nv.obj(c, "NSWindowSubtitle");
    if (sub != 0 && (!nv.is_string(sub) || !nv.text_is(sub, ""))) {
        nv.fail_entry(c, "NSWindowSubtitle is not empty (Quasar's windows have no subtitle)");
        return 0;
    }
    u64 tb = nv.obj(c, "NSViewClass");
    if (tb != 0) {
        nv.fail_entry(c, "NSViewClass (the window's toolbar) is not read");
        return 0;
    }
    u64 cv = nv.obj(c, "NSWindowView");
    if (failed(c)) return 0;
    if (cv != 0 && !kind(cv, view.view_class())) {
        nv.fail_entry(c, "NSWindowView is not a view");
        return 0;
    }
    u64 w = fbase.send0(k, sel("alloc"));
    u64 x = window.quasar_NSWindow_initWithContentRect(w, 0, r, style, 2, 0);
    u64 title = nv.obj(c, "NSWindowTitle");
    if (nv.is_string(title)) nc.set_obj(w, "setTitle:", title);
    if (cv != 0) nc.set_obj(w, "setContentView:", cv);
    if (nv.has(c, "NSMinSize")) set_size(w, "setMinSize:", nv.size(c, "NSMinSize"));
    if (nv.has(c, "NSMaxSize")) set_size(w, "setMaxSize:", nv.size(c, "NSMaxSize"));
    nc.set_bool(w, "setReleasedWhenClosed:", !nc.bit(flags, 30));
    if (nc.bit(flags, 12)) nc.set_bool(w, "setHasShadow:", false);
    if (nv.has(c, "NSWindowCollectionBehavior")) nc.set_int(w, "setCollectionBehavior:", nv.int64(c, "NSWindowCollectionBehavior"));
    u64 ident = nv.obj(c, "NSUserInterfaceItemIdentifier");
    if (nv.is_string(ident)) nc.set_obj(w, "setIdentifier:", ident);
    u64 save = nv.obj(c, "NSFrameAutosaveName");
    if (nv.is_string(save) && !nv.text_is(save, "")) nc.set_obj(w, "setFrameAutosaveName:", save);
    // Read and not applied (NIBS.md §11): the content sizes beside the
    // frame sizes, the building machine's screen, settings Quasar's windows
    // do not have, Interface Builder's record of the class.
    nv.skip(c, "NSWindowContentMinSize");
    nv.skip(c, "NSWindowContentMaxSize");
    nv.skip(c, "NSScreenRect");
    nv.skip(c, "NSWindowIsRestorable");
    nv.skip(c, "NSWindowAnimationBehavior");
    nv.skip(c, "NSTitlebarAppearsTransparent");
    nv.skip(c, "NSContentBorderThicknessMinY");
    nv.skip(c, "NSAutorecalculatesContentBorderThicknessMinY");
    nv.skip(c, "NSMinFullScreenContentSize");
    nv.skip(c, "NSMaxFullScreenContentSize");
    nv.skip(c, "IBClassReference");
    if (failed(c)) {
        fbase.release(w);
        return 0;
    }
    return w;
}

// ---- menus -----------------------------------------------------------------------------------------

// The modifier keys (NSEventModifierFlags) a key equivalent may have:
// shift, control, option, command.
constexpr u64 MODS_KNOWN = 0x1e0000;

public extern "C" u64 quasar_NSMenuItem_initWithCoder(u64 i, u64 cmd, u64 c) {
    u64 x = menu.quasar_NSMenuItem_init(i, 0);
    u64 title = nv.obj(c, "NSTitle");
    if (nv.is_string(title)) menu.quasar_NSMenuItem_setTitle(i, 0, title);
    if (nv.boolean(c, "NSIsSeparator")) menu.make_separator(i);
    // The plain title beside it is applied (Quasar's items have no
    // attributed title).
    u64 at = nv.obj(c, "NSAttributedTitle");
    u64 key = nv.obj(c, "NSKeyEquiv");
    if (nv.is_string(key)) menu.quasar_NSMenuItem_setKeyEquivalent(i, 0, key);
    // An item without NSKeyEquivModMask has none (the .xib's empty
    // keyEquivalentModifierMask).
    u64 mods = bitcast::<u64>(nv.int64(c, "NSKeyEquivModMask"));
    if ((mods & ~MODS_KNOWN) != 0) {
        nv.fail_entry(c, "NSKeyEquivModMask has bits Quasar does not read");
        return i;
    }
    menu.quasar_NSMenuItem_setKeyEquivalentModifierMask(i, 0, mods);
    if (nv.has(c, "NSMnemonicLoc") && nv.int64(c, "NSMnemonicLoc") != 0x7fffffff) {
        nv.fail_entry(c, "NSMnemonicLoc gives a mnemonic, which Quasar does not read");
        return i;
    }
    if (nv.has(c, "NSState")) menu.quasar_NSMenuItem_setState(i, 0, nv.int64(c, "NSState"));
    if (nv.has(c, "NSTag")) menu.quasar_NSMenuItem_setTag(i, 0, nv.int64(c, "NSTag"));
    if (nv.boolean(c, "NSIsDisabled")) menu.quasar_NSMenuItem_setEnabled(i, 0, 0);
    u64 img = nv.obj(c, "NSImage");
    if (img != 0) nc.set_obj(i, "setImage:", img);
    u64 sub = nv.obj(c, "NSSubmenu");
    if (sub != 0) {
        if (!kind(sub, menu.cls(1))) {
            nv.fail_entry(c, "NSSubmenu is not a menu");
            return i;
        }
        menu.quasar_NSMenuItem_setSubmenu(i, 0, sub);
    }
    // The action and target, unless they are Quasar's own business: a
    // submenu's item opens its submenu, a pop-up's item selects itself.
    u64 act = nv.obj(c, "NSAction");
    bool own = false;
    if (nv.is_string(act) && nv.text_is(act, "submenuAction:")) {
        u64 te = nibcoder.owned_entry(c, "NSTarget");
        own = te != 0 && te == nibcoder.owned_entry(c, "NSSubmenu");
    } else if (nv.is_string(act) && nv.text_is(act, "_popUpItemAction:")) {
        own = nibcoder.owned_is(c, nibcoder.owned_entry(c, "NSTarget"), "NSPopUpButtonCell");
    }
    if (!own) {
        if (nv.is_string(act)) menu.quasar_NSMenuItem_setAction(i, 0, selector_of(act));
        u64 t = nv.obj(c, "NSTarget");
        if (t != 0) menu.quasar_NSMenuItem_setTarget(i, 0, t);
    }
    // The menu holding the item, which adds it; the state images (the
    // system's NSMenuCheckmark and NSMenuMixedState in every studied item:
    // Quasar draws its own); settings Quasar's items do not have.
    nv.skip(c, "NSMenu");
    nv.skip(c, "NSOnImage");
    nv.skip(c, "NSMixedImage");
    nv.skip(c, "NSIsAlternate");
    nv.skip(c, "NSHiddenInRepresentation");
    nv.skip(c, "NSAllowsKeyEquivalentLocalization");
    nv.skip(c, "NSAllowsKeyEquivalentMirroring");
    return i;
}

public extern "C" u64 quasar_NSMenu_initWithCoder(u64 m, u64 cmd, u64 c) {
    u64 title = nv.obj(c, "NSTitle");
    u64 x = menu.quasar_NSMenu_initWithTitle(m, 0, nv.is_string(title) ? title : 0);
    u64 items = array_of(c, "NSMenuItems", menu.cls(0), "NSMenuItems is not an array of menu items");
    if (failed(c)) return m;
    for (i64 k = 0; items != 0 && k < array.count(items); k++) {
        u64 it = array.value(items, k);
        if (msg.send0(it, sel("menu")) != 0) {
            nv.fail_entry(c, "a menu item in two menus");
            return m;
        }
        menu.quasar_NSMenu_addItem(m, 0, it);
    }
    u64 name = nv.obj(c, "NSName");
    if (name != 0) {
        if (!nv.is_string(name)) {
            nv.fail_entry(c, "NSName is not a string");
            return m;
        }
        menu.set_nib_name(m, name);
    }
    if (nv.boolean(c, "NSNoAutoenable")) menu.quasar_NSMenu_setAutoenablesItems(m, 0, 0);
    return m;
}

// ---- pop-up buttons ----------------------------------------------------------------------------

extern "C" void quasar_nib_popup_cell(u64 c, u64 v) {
    nc.owned_common(v, c);
    u64 f1 = nc.word(c, "NSButtonFlags", nc.BF1_KNOWN, "NSButtonFlags has bits Quasar does not read");
    u64 f2 = nc.word(c, "NSButtonFlags2", nc.BF2_KNOWN, "NSButtonFlags2 has bits Quasar does not read");
    if (failed(c)) return;
    if (nv.boolean(c, "NSPullDown")) nc.set_bool(v, "setPullsDown:", true);
    u64 m = nv.obj(c, "NSMenu");
    if (failed(c)) return;
    if (m != 0) {
        if (!kind(m, menu.cls(1))) {
            nv.fail_entry(c, "NSMenu is not a menu");
            return;
        }
        nc.set_obj(v, "setMenu:", m);
    }
    u64 item = nv.obj(c, "NSMenuItem");
    if (failed(c)) return;
    bool has_index = nv.has(c, "NSSelectedIndex");
    i64 index = nv.int64(c, "NSSelectedIndex");
    if (item != 0) {
        i64 at = m != 0 ? menu.quasar_NSMenu_indexOfItem(m, 0, item) : -1;
        if (at < 0) {
            nv.fail_entry(c, "NSMenuItem is not an item of the pop-up's menu");
            return;
        }
        if (has_index && index != at) {
            nv.fail_entry(c, "NSSelectedIndex and NSMenuItem give different items");
            return;
        }
        nc.set_obj(v, "selectItem:", item);
    } else if (has_index) {
        nc.set_int(v, "selectItemAtIndex:", index);
    }
    // Read and not applied (NIBS.md §11): the title (the selected item's),
    // the button settings Quasar's pop-ups draw themselves, the arrow and
    // the edge the menu opens on.
    nv.skip(c, "NSContents");
    nv.skip(c, "NSAlternateContents");
    nv.skip(c, "NSKeyEquivalent");
    nv.skip(c, "NSAuxButtonType");
    nv.skip(c, "NSBezelStyle");
    nv.skip(c, "NSPeriodicDelay");
    nv.skip(c, "NSPeriodicInterval");
    nv.skip(c, "NSAltersState");
    nv.skip(c, "NSUsesItemFromMenu");
    nv.skip(c, "NSMenuItemRespectAlignment");
    nv.skip(c, "NSArrowPosition");
    nv.skip(c, "NSPreferredEdge");
}
extern "C" void quasar_nib_popup_keys(u64 v, u64 c) {
    nc.read_own_cell(v, c, "NSPopUpButtonCell", base.fn_addr(quasar_nib_popup_cell));
}

// ---- tab views ---------------------------------------------------------------------------------

public extern "C" u64 quasar_NSTabViewItem_initWithCoder(u64 t, u64 cmd, u64 c) {
    u64 ident = nv.obj(c, "NSIdentifier");
    u64 x = container.quasar_NSTabViewItem_initWithIdentifier(t, 0, ident);
    u64 label = nv.obj(c, "NSLabel");
    if (nv.is_string(label)) container.quasar_NSTabViewItem_setLabel(t, 0, label);
    u64 v = nv.obj(c, "NSView");
    if (v != 0) {
        if (!kind(v, view.view_class())) {
            nv.fail_entry(c, "NSView is not a view");
            return t;
        }
        container.quasar_NSTabViewItem_setView(t, 0, v);
    }
    // The tab view, which adds the item; the colour (Quasar's items have
    // none).
    nv.skip(c, "NSTabView");
    nv.skip(c, "NSColor");
    return t;
}

extern "C" void quasar_nib_tab_view_keys(u64 v, u64 c) {
    // NSTvFlags: the NSTabViewType in the studied nibs, 0 (tabs on top) or
    // 6 (no tabs, no border); other values are not guessed.
    i64 ty = nv.int64(c, "NSTvFlags");
    if (ty != 0 && ty != 6) {
        nv.fail_entry(c, "NSTvFlags has a value Quasar does not read");
        return;
    }
    container.quasar_NSTabView_setTabViewType(v, 0, u64(ty));
    u64 font = nv.obj(c, "NSFont");
    if (font != 0) nc.set_obj(v, "setFont:", font);
    // Absent when the .xib says drawsBackground="NO".
    container.quasar_NSTabView_setDrawsBackground(v, 0, nv.boolean(c, "NSDrawsBackground") ? 1 : 0);
    nv.skip(c, "NSAllowTruncatedLabels");
    u64 items = array_of(c, "NSTabViewItems", known(2), "NSTabViewItems is not an array of tab view items");
    if (failed(c)) return;
    for (i64 k = 0; items != 0 && k < array.count(items); k++) {
        u64 it = array.value(items, k);
        if (container.quasar_NSTabViewItem_tabView(it, 0) != 0) {
            nv.fail_entry(c, "a tab view item in two tab views");
            return;
        }
        container.quasar_NSTabView_addTabViewItem(v, 0, it);
    }
    u64 s = nv.obj(c, "NSSelectedTabViewItem");
    if (s != 0) {
        // NSNotFound when it is not one of them.
        u64 at = bitcast::<u64>(container.quasar_NSTabView_indexOfTabViewItem(v, 0, s));
        if (items == 0 || at >= u64(array.count(items))) {
            nv.fail_entry(c, "NSSelectedTabViewItem is not one of the tab view's items");
            return;
        }
        container.quasar_NSTabView_selectTabViewItem(v, 0, s);
    }
}

public void install() {
    unsafe {
        KNOWN[0] = classes.find_class("NSWindow");
        KNOWN[1] = classes.find_class("NSTabView");
        KNOWN[2] = classes.find_class("NSTabViewItem");
    }
    nibcoder.hook("NSWindowTemplate", base.fn_addr(quasar_nib_window_template));
    fbase.im(menu.cls(0), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSMenuItem_initWithCoder));
    fbase.im(menu.cls(1), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSMenu_initWithCoder));
    fbase.im(known(2), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSTabViewItem_initWithCoder));
    nv.register_view(menu.cls(2), base.fn_addr(menu.quasar_NSPopUpButton_initWithFrame), base.fn_addr(quasar_nib_popup_keys));
    nv.register_view(known(1), base.fn_addr(container.quasar_NSTabView_initWithFrame), base.fn_addr(quasar_nib_tab_view_keys));
    nibcoder.owned_class_name("NSPopUpButtonCell");
}
