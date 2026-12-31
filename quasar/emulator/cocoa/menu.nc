// emulator.cocoa.menu: NSMenu, NSMenuItem, NSPopUpButton, context menus
// and the in-window menu bar (docs/FRAMEWORKS.md §7e, docs/APPKIT.md A6,
// AD-8 (a)), from AppKit's documentation.
//
// Menus hold items; an item has a title, an action and target, a tag, a
// key equivalent with its modifier mask (Command by default), a state, an
// image, a submenu, and enabled and hidden flags. An item is in at most
// one menu, a menu under at most one item (inserting one that is
// elsewhere raises NSInternalInconsistencyException).
//
// Validation (autoenablesItems, the default): before a menu is shown and
// before a key equivalent is performed, each item is enabled when it has
// a submenu, or has an action whose target (the item's, or the first
// responder chain's through NSApp's targetForAction:to:from:) answers
// it and, if that target answers validateMenuItem: (else
// validateUserInterfaceItem:), says YES. Without autoenablesItems the
// item's own enabled flag is used. The menu's delegate is sent
// menuNeedsUpdate: and menuWillOpen: before a menu is shown and
// menuDidClose: after.
//
// Choosing an item sends its action through NSApp's sendAction:to:from:
// (the item as sender). Key equivalents: a key down with Command (or
// Control) goes to the key window's performKeyEquivalent: and then to the
// main menu's; keys without them that no one took (function keys,
// Escape) are offered to the main menu last. A matching item that is
// disabled is not performed and the key goes on.
//
// Showing menus (Quasar's choice): menus are drawn over their window's
// content, not in windows of their own (Wayland does not let a program
// place them), so a menu stays within its window (moved up or left to
// fit). popUpMenuPositioningItem:atLocation:inView: and the others track
// the mouse and keys until an item is chosen or the menu dismissed: the
// pointer highlights enabled items and opens submenus, a release or click
// on an item chooses it, a click elsewhere or Escape dismisses, the arrow
// keys move (right opens a submenu, left closes it) and Return or the
// space bar chooses.
//
// The menu bar (AD-8 (a)): while NSApp has a main menu, each titled window
// shows its items' titles in a bar above the content view (the frame
// grows by its height; the content keeps its size). A click on a title
// opens that item's submenu below it; left and right move between them.
// The first item's title is the process name when empty. Key equivalents
// are shown as the keys a PC keyboard types: AD-9's mapping, Ctrl for
// Command (Super with QUASAR_COMMAND_KEY=super), Alt for Option.
//
// Context menus: a right mouse down on a view sends it menuForEvent:
// (its menu by default) and shows the menu at the pointer
// (popUpContextMenu:withEvent:forView:); without one the event goes up
// the responder chain.
//
// NSPopUpButton: a button with a menu: pop-up (the selected item shown,
// its state on, the menu opened over the button with the selected item
// under the pointer) or pull-down (the first item is the title, the menu
// opens below). Choosing an item selects it and sends the item's action
// if it has one, else the button's. Its cell is an NSButtonCell (no
// NSPopUpButtonCell).
//
// Not done: menus in windows of their own, scrolling menus taller than
// the window, alternate items, attributed titles, typing to select an
// item, indentation, tooltips, NSMenuItem views, the services and
// windows menus AppKit fills in, a global menu (AO-4).
@mode(controlled) module emulator.cocoa.menu;

import emulator.cocoa.application;
import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.gtkwin;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

// 0 NSMenuItem, 1 NSMenu, 2 NSPopUpButton.
constexpr u32 NCLASSES = 3;
static u64[3] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }

u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return control.getf(o, off); }
void setf(u64 o, u64 off, f64 v) { control.setf(o, off, v); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return control.rect(x, y, w, h); }
u64 empty() { return control.empty_string(); }
u64 count_of(u64 a) { return msg.send0(a, msg.get(msg.COUNT)); }
u64 at(u64 a, u64 i) { return msg.send1(a, sel("objectAtIndex:"), i); }

// ---- NSMenuItem ---------------------------------------------------------------------------------
//
// +8 title (copied), +16 action, +24 target (not retained), +32 tag,
// +40 key equivalent (copied), +48 its modifier mask, +56 state,
// +64 image, +72 submenu (retained), +80 the menu it is in (not retained),
// +88 1 when disabled, +96 hidden, +104 represented object, +112 1 for a
// separator.
constexpr u64 I_TITLE = 8;
constexpr u64 I_ACTION = 16;
constexpr u64 I_TARGET = 24;
constexpr u64 I_TAG = 32;
constexpr u64 I_KEY = 40;
constexpr u64 I_MASK = 48;
constexpr u64 I_STATE = 56;
constexpr u64 I_IMAGE = 64;
constexpr u64 I_SUBMENU = 72;
constexpr u64 I_MENU = 80;
constexpr u64 I_DISABLED = 88;
constexpr u64 I_HIDDEN = 96;
constexpr u64 I_REPRESENTED = 104;
constexpr u64 I_SEPARATOR = 112;
constexpr u64 I_TOOLTIP = 120;   // R4c: kept (copied), not shown
constexpr u32 ITEM_SIZE = 128;

bool is_item(u64 o) { return o != 0 && fbase.kind_of(o, cls(0)); }
u64 title_of(u64 i) {
    u64 t = base.load64(i + I_TITLE);
    return t != 0 ? t : empty();
}
u64 submenu_of(u64 i) { return base.load64(i + I_SUBMENU); }
bool hidden(u64 i) { return base.load64(i + I_HIDDEN) != 0; }
bool separator(u64 i) { return base.load64(i + I_SEPARATOR) != 0; }
void item_changed(u64 i) {
    u64 m = base.load64(i + I_MENU);
    if (m != 0) menu_changed(m);
}
public extern "C" u64 quasar_NSMenuItem_init(u64 i, u64 cmd) {
    base.store64(i + I_MASK, event.COMMAND);
    return i;
}
public extern "C" u64 quasar_NSMenuItem_initWithTitle(u64 i, u64 cmd, u64 title, u64 action, u64 key) {
    u64 x = quasar_NSMenuItem_init(i, cmd);
    control.swap(i, I_TITLE, title, true);
    base.store64(i + I_ACTION, action);
    control.swap(i, I_KEY, key, true);
    return i;
}
public extern "C" u64 quasar_NSMenuItem_separatorItem(u64 c, u64 cmd) {
    u64 i = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    base.store64(i + I_SEPARATOR, 1);
    base.store64(i + I_DISABLED, 1);
    return fbase.ar(i);
}
public extern "C" void quasar_NSMenuItem_dealloc(u64 i, u64 cmd) {
    u64 sub = submenu_of(i);
    if (sub != 0) base.store64(sub + M_SUPER, 0);
    u64[6] offs = {I_TITLE, I_KEY, I_IMAGE, I_SUBMENU, I_REPRESENTED, I_TOOLTIP};
    for (usize k = 0; k < 6; k++) {
        u64 o = base.load64(i + offs[k]);
        if (o != 0) fbase.release(o);
    }
    nsobject.dispose(i);
}
// Makes item i a separator (a nib's NSIsSeparator).
public void make_separator(u64 i) {
    base.store64(i + I_SEPARATOR, 1);
    base.store64(i + I_DISABLED, 1);
}
// The name a nib gives menu m (NSName), or 0.
public u64 nib_name(u64 m) { return base.load64(m + M_NIB_NAME); }
public void set_nib_name(u64 m, u64 n) { control.swap(m, M_NIB_NAME, n, true); }
public extern "C" u8 quasar_NSMenuItem_isSeparatorItem(u64 i, u64 cmd) { return separator(i) ? 1 : 0; }
public extern "C" u64 quasar_NSMenuItem_title(u64 i, u64 cmd) { return title_of(i); }
public extern "C" void quasar_NSMenuItem_setTitle(u64 i, u64 cmd, u64 t) { control.swap(i, I_TITLE, t, true); item_changed(i); }
public extern "C" u64 quasar_NSMenuItem_action(u64 i, u64 cmd) { return base.load64(i + I_ACTION); }
public extern "C" void quasar_NSMenuItem_setAction(u64 i, u64 cmd, u64 a) { base.store64(i + I_ACTION, a); }
public extern "C" u64 quasar_NSMenuItem_target(u64 i, u64 cmd) { return base.load64(i + I_TARGET); }
public extern "C" void quasar_NSMenuItem_setTarget(u64 i, u64 cmd, u64 t) { base.store64(i + I_TARGET, t); }
public extern "C" i64 quasar_NSMenuItem_tag(u64 i, u64 cmd) { return bitcast::<i64>(base.load64(i + I_TAG)); }
public extern "C" void quasar_NSMenuItem_setTag(u64 i, u64 cmd, i64 t) { base.store64(i + I_TAG, bitcast::<u64>(t)); }
public extern "C" u64 quasar_NSMenuItem_keyEquivalent(u64 i, u64 cmd) {
    u64 k = base.load64(i + I_KEY);
    return k != 0 ? k : empty();
}
public extern "C" void quasar_NSMenuItem_setKeyEquivalent(u64 i, u64 cmd, u64 k) { control.swap(i, I_KEY, k, true); item_changed(i); }
public extern "C" u64 quasar_NSMenuItem_keyEquivalentModifierMask(u64 i, u64 cmd) { return base.load64(i + I_MASK); }
public extern "C" void quasar_NSMenuItem_setKeyEquivalentModifierMask(u64 i, u64 cmd, u64 m) { base.store64(i + I_MASK, m); item_changed(i); }
public extern "C" i64 quasar_NSMenuItem_state(u64 i, u64 cmd) { return bitcast::<i64>(base.load64(i + I_STATE)); }
public extern "C" void quasar_NSMenuItem_setState(u64 i, u64 cmd, i64 s) {
    i64 v = s == 0 ? 0 : (s < 0 ? -1 : 1);
    base.store64(i + I_STATE, bitcast::<u64>(v));
    item_changed(i);
}
public extern "C" u64 quasar_NSMenuItem_image(u64 i, u64 cmd) { return base.load64(i + I_IMAGE); }
public extern "C" void quasar_NSMenuItem_setImage(u64 i, u64 cmd, u64 img) { control.swap(i, I_IMAGE, img, false); item_changed(i); }
public extern "C" u64 quasar_NSMenuItem_submenu(u64 i, u64 cmd) { return submenu_of(i); }
public extern "C" void quasar_NSMenuItem_setSubmenu(u64 i, u64 cmd, u64 m) {
    u64 old = submenu_of(i);
    if (old == m) return;
    if (m != 0 && base.load64(m + M_SUPER) != 0) {
        fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSMenuItem setSubmenu:]: the submenu already has a supermenu");
        return;
    }
    if (old != 0) base.store64(old + M_SUPER, 0);
    control.swap(i, I_SUBMENU, m, false);
    if (m != 0) base.store64(m + M_SUPER, base.load64(i + I_MENU));
    item_changed(i);
}
public extern "C" u8 quasar_NSMenuItem_hasSubmenu(u64 i, u64 cmd) { return submenu_of(i) != 0 ? 1 : 0; }
public extern "C" u64 quasar_NSMenuItem_menu(u64 i, u64 cmd) { return base.load64(i + I_MENU); }
public extern "C" u64 quasar_NSMenuItem_parentItem(u64 i, u64 cmd) {
    u64 m = base.load64(i + I_MENU);
    if (m == 0) return 0;
    u64 sup = base.load64(m + M_SUPER);
    if (sup == 0) return 0;
    u64 items = base.load64(sup + M_ITEMS);
    for (u64 k = 0; k < count_of(items); k++) {
        if (submenu_of(at(items, k)) == m) return at(items, k);
    }
    return 0;
}
public extern "C" u8 quasar_NSMenuItem_isEnabled(u64 i, u64 cmd) { return base.load64(i + I_DISABLED) == 0 ? 1 : 0; }
public extern "C" void quasar_NSMenuItem_setEnabled(u64 i, u64 cmd, u8 b) { base.store64(i + I_DISABLED, b != 0 ? 0 : 1); item_changed(i); }
public extern "C" u8 quasar_NSMenuItem_isHidden(u64 i, u64 cmd) { return hidden(i) ? 1 : 0; }
public extern "C" void quasar_NSMenuItem_setHidden(u64 i, u64 cmd, u8 b) { base.store64(i + I_HIDDEN, b != 0 ? 1 : 0); item_changed(i); }
public extern "C" u64 quasar_NSMenuItem_representedObject(u64 i, u64 cmd) { return base.load64(i + I_REPRESENTED); }
public extern "C" void quasar_NSMenuItem_setRepresentedObject(u64 i, u64 cmd, u64 o) { control.swap(i, I_REPRESENTED, o, false); }
// toolTip (REAL_APPLICATIONS.md R4c: Platypus's nibs give menu items tool
// tips): kept and copied; Quasar's menus do not show tool tips yet.
public extern "C" u64 quasar_NSMenuItem_toolTip(u64 i, u64 cmd) { return base.load64(i + I_TOOLTIP); }
public extern "C" void quasar_NSMenuItem_setToolTip(u64 i, u64 cmd, u64 t) { control.swap(i, I_TOOLTIP, t, true); }

// ---- NSMenu ---------------------------------------------------------------------------------------
//
// +8 title (copied), +16 the items (a mutable array), +24 supermenu (not
// retained), +32 1 when it does not autoenable, +40 delegate (not
// retained), +48 minimumWidth, +56 the pop-up button whose menu it is,
// +64 the name a nib gives it (NSName: _NSMainMenu, _NSWindowsMenu, ...;
// retained), which nib loading reads.
constexpr u64 M_TITLE = 8;
constexpr u64 M_ITEMS = 16;
constexpr u64 M_SUPER = 24;
constexpr u64 M_NO_AUTO = 32;
constexpr u64 M_DELEGATE = 40;
constexpr u64 M_MIN_WIDTH = 48;
constexpr u64 M_OWNER = 56;
constexpr u64 M_NIB_NAME = 64;
constexpr u32 MENU_SIZE = 72;

u64 items_of(u64 m) { return base.load64(m + M_ITEMS); }
u64 nitems(u64 m) { return count_of(items_of(m)); }
u64 item_at(u64 m, u64 i) { return at(items_of(m), i); }
public extern "C" u64 quasar_NSMenu_initWithTitle(u64 m, u64 cmd, u64 t) {
    control.swap(m, M_TITLE, t == 0 ? empty() : t, true);
    u64 a = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    base.store64(m + M_ITEMS, a);
    return m;
}
public extern "C" u64 quasar_NSMenu_init(u64 m, u64 cmd) { return quasar_NSMenu_initWithTitle(m, cmd, 0); }
public extern "C" void quasar_NSMenu_dealloc(u64 m, u64 cmd) {
    u64 a = items_of(m);
    if (a != 0) {
        for (u64 k = 0; k < count_of(a); k++) base.store64(at(a, k) + I_MENU, 0);
        fbase.release(a);
    }
    u64 t = base.load64(m + M_TITLE);
    if (t != 0) fbase.release(t);
    u64 nn = base.load64(m + M_NIB_NAME);
    if (nn != 0) fbase.release(nn);
    nsobject.dispose(m);
}
public extern "C" u64 quasar_NSMenu_title(u64 m, u64 cmd) { return base.load64(m + M_TITLE); }
public extern "C" void quasar_NSMenu_setTitle(u64 m, u64 cmd, u64 t) { control.swap(m, M_TITLE, t == 0 ? empty() : t, true); menu_changed(m); }
public extern "C" u64 quasar_NSMenu_itemArray(u64 m, u64 cmd) { return fbase.ar(msg.send1(items_of(m), sel("copyWithZone:"), 0)); }
public extern "C" i64 quasar_NSMenu_numberOfItems(u64 m, u64 cmd) { return i64(nitems(m)); }
public extern "C" u64 quasar_NSMenu_supermenu(u64 m, u64 cmd) { return base.load64(m + M_SUPER); }
public extern "C" u8 quasar_NSMenu_autoenablesItems(u64 m, u64 cmd) { return base.load64(m + M_NO_AUTO) == 0 ? 1 : 0; }
public extern "C" void quasar_NSMenu_setAutoenablesItems(u64 m, u64 cmd, u8 b) { base.store64(m + M_NO_AUTO, b != 0 ? 0 : 1); }
public extern "C" u64 quasar_NSMenu_delegate(u64 m, u64 cmd) { return base.load64(m + M_DELEGATE); }
public extern "C" void quasar_NSMenu_setDelegate(u64 m, u64 cmd, u64 d) { base.store64(m + M_DELEGATE, d); }
public extern "C" f64 quasar_NSMenu_minimumWidth(u64 m, u64 cmd) { return getf(m, M_MIN_WIDTH); }
public extern "C" void quasar_NSMenu_setMinimumWidth(u64 m, u64 cmd, f64 w) { setf(m, M_MIN_WIDTH, w); }
public extern "C" void quasar_NSMenu_insertItem(u64 m, u64 cmd, u64 item, i64 index) {
    if (item == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSMenu insertItem:atIndex:]: nil item");
        return;
    }
    if (base.load64(item + I_MENU) != 0) {
        fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSMenu insertItem:atIndex:]: Item to be inserted into menu already is in another menu");
        return;
    }
    if (index < 0 || u64(index) > nitems(m)) {
        fbase.raise(fbase.RANGE, "-[NSMenu insertItem:atIndex:]: index out of bounds");
        return;
    }
    u64 x = msg.send2(items_of(m), sel("insertObject:atIndex:"), item, u64(index));
    base.store64(item + I_MENU, m);
    u64 sub = submenu_of(item);
    if (sub != 0) base.store64(sub + M_SUPER, m);
    menu_changed(m);
}
public extern "C" void quasar_NSMenu_addItem(u64 m, u64 cmd, u64 item) { quasar_NSMenu_insertItem(m, cmd, item, i64(nitems(m))); }
public extern "C" u64 quasar_NSMenu_insertItemWithTitle(u64 m, u64 cmd, u64 t, u64 action, u64 key, i64 index) {
    u64 item = msg.send0(cls(0), msg.get(msg.ALLOC));
    item = quasar_NSMenuItem_initWithTitle(item, 0, t, action, key);
    quasar_NSMenu_insertItem(m, 0, item, index);
    return fbase.ar(item);
}
public extern "C" u64 quasar_NSMenu_addItemWithTitle(u64 m, u64 cmd, u64 t, u64 action, u64 key) {
    return quasar_NSMenu_insertItemWithTitle(m, cmd, t, action, key, i64(nitems(m)));
}
public extern "C" void quasar_NSMenu_removeItemAtIndex(u64 m, u64 cmd, i64 index) {
    if (index < 0 || u64(index) >= nitems(m)) {
        fbase.raise(fbase.RANGE, "-[NSMenu removeItemAtIndex:]: index out of bounds");
        return;
    }
    u64 item = item_at(m, u64(index));
    base.store64(item + I_MENU, 0);
    u64 sub = submenu_of(item);
    if (sub != 0) base.store64(sub + M_SUPER, 0);
    u64 x = msg.send1(items_of(m), sel("removeObjectAtIndex:"), u64(index));
    menu_changed(m);
}
public extern "C" i64 quasar_NSMenu_indexOfItem(u64 m, u64 cmd, u64 item) {
    for (u64 k = 0; k < nitems(m); k++) {
        if (item_at(m, k) == item) return i64(k);
    }
    return -1;
}
public extern "C" void quasar_NSMenu_removeItem(u64 m, u64 cmd, u64 item) {
    i64 i = quasar_NSMenu_indexOfItem(m, cmd, item);
    if (i >= 0) quasar_NSMenu_removeItemAtIndex(m, cmd, i);
}
public extern "C" void quasar_NSMenu_removeAllItems(u64 m, u64 cmd) {
    while (nitems(m) > 0) quasar_NSMenu_removeItemAtIndex(m, cmd, i64(nitems(m)) - 1);
}
public extern "C" u64 quasar_NSMenu_itemAtIndex(u64 m, u64 cmd, i64 index) {
    if (index < 0 || u64(index) >= nitems(m)) {
        fbase.raise(fbase.RANGE, "-[NSMenu itemAtIndex:]: index out of bounds");
        return 0;
    }
    return item_at(m, u64(index));
}
public extern "C" i64 quasar_NSMenu_indexOfItemWithTitle(u64 m, u64 cmd, u64 t) {
    for (u64 k = 0; k < nitems(m); k++) {
        if (t != 0 && object.equal(title_of(item_at(m, k)), t)) return i64(k);
    }
    return -1;
}
public extern "C" i64 quasar_NSMenu_indexOfItemWithTag(u64 m, u64 cmd, i64 tag) {
    for (u64 k = 0; k < nitems(m); k++) {
        if (bitcast::<i64>(base.load64(item_at(m, k) + I_TAG)) == tag) return i64(k);
    }
    return -1;
}
public extern "C" i64 quasar_NSMenu_indexOfItemWithSubmenu(u64 m, u64 cmd, u64 sub) {
    for (u64 k = 0; k < nitems(m); k++) {
        if (sub != 0 && submenu_of(item_at(m, k)) == sub) return i64(k);
    }
    return -1;
}
public extern "C" u64 quasar_NSMenu_itemWithTitle(u64 m, u64 cmd, u64 t) {
    i64 i = quasar_NSMenu_indexOfItemWithTitle(m, cmd, t);
    return i < 0 ? 0 : item_at(m, u64(i));
}
public extern "C" u64 quasar_NSMenu_itemWithTag(u64 m, u64 cmd, i64 tag) {
    i64 i = quasar_NSMenu_indexOfItemWithTag(m, cmd, tag);
    return i < 0 ? 0 : item_at(m, u64(i));
}
public extern "C" void quasar_NSMenu_setSubmenuForItem(u64 m, u64 cmd, u64 sub, u64 item) { quasar_NSMenuItem_setSubmenu(item, 0, sub); }

// The menu bar shows the main menu: changes to it redraw the bars.
void menu_changed(u64 m) {
    u64 a = application.app();
    if (a == 0 || application.quasar_NSApplication_mainMenu(a, 0) != m) return;
    for (u64 k = 0; k < window.window_count(); k++) {
        u64 w = window.window_at(k);
        f64 h = view.bar_height(w);
        if (h > 0.0) {
            geometry.Size z = view.area_size(w);
            view.dirty(w, rect(0.0, z.height - h, z.width, h));
        }
    }
}

// Validation: whether item i is enabled now (and, autoenabling, its
// enabled flag set so).
u64 target_for(u64 i) {
    u64 action = base.load64(i + I_ACTION);
    u64 t = base.load64(i + I_TARGET);
    // A pop-up button's items without an action stand for its own.
    u64 m = base.load64(i + I_MENU);
    u64 owner = m != 0 ? base.load64(m + M_OWNER) : 0;
    if (action == 0 && owner != 0) {
        u64 c = control.cell_of(owner);
        action = base.load64(c + control.L_ACTION);
        t = base.load64(c + control.L_TARGET);
        if (action == 0) return owner;
    }
    if (action == 0) return 0;
    if (t != 0) return msg.responds(t, action) ? t : 0;
    u64 a = application.app();
    if (a == 0) return 0;
    return application.quasar_NSApplication_targetForActionToFrom(a, 0, action, 0, i);
}
public bool validate(u64 i) {
    u64 m = base.load64(i + I_MENU);
    if (separator(i)) return false;
    if (m != 0 && base.load64(m + M_NO_AUTO) != 0) return base.load64(i + I_DISABLED) == 0;
    bool ok = false;
    if (submenu_of(i) != 0) {
        ok = true;
    } else {
        u64 t = target_for(i);
        if (t != 0) {
            ok = true;
            if (msg.responds(t, sel("validateMenuItem:"))) ok = msg.send1_bool(t, sel("validateMenuItem:"), i);
            else if (msg.responds(t, sel("validateUserInterfaceItem:"))) ok = msg.send1_bool(t, sel("validateUserInterfaceItem:"), i);
        }
    }
    base.store64(i + I_DISABLED, ok ? 0 : 1);
    return ok;
}
void will_show(u64 m) {
    u64 d = base.load64(m + M_DELEGATE);
    if (d != 0 && msg.responds(d, sel("menuNeedsUpdate:"))) {
        u64 x = msg.send1(d, sel("menuNeedsUpdate:"), m);
    }
    quasar_NSMenu_update(m, 0);
}
public extern "C" void quasar_NSMenu_update(u64 m, u64 cmd) {
    for (u64 k = 0; k < nitems(m); k++) {
        bool b = validate(item_at(m, k));
    }
}
void delegate_say(u64 m, str what) {
    u64 d = base.load64(m + M_DELEGATE);
    if (d != 0 && msg.responds(d, sel(what))) {
        u64 x = msg.send1(d, sel(what), m);
    }
}
// Sends item i's action (the item as sender).
public bool perform(u64 i) {
    u64 action = base.load64(i + I_ACTION);
    if (action == 0) return false;
    u64 t = base.load64(i + I_TARGET);
    u64 a = application.app();
    if (a != 0) return application.quasar_NSApplication_sendAction(a, 0, action, t, i) != 0;
    if (t == 0 || !msg.responds(t, action)) return false;
    u64 x = msg.send1(t, action, i);
    return true;
}
public extern "C" void quasar_NSMenu_performActionForItemAtIndex(u64 m, u64 cmd, i64 index) {
    u64 i = quasar_NSMenu_itemAtIndex(m, cmd, index);
    if (i != 0) {
        bool b = perform(i);
    }
}
// The key equivalent: the first visible item (submenus searched in
// order) whose key and mask match, performed when it validates.
public extern "C" u8 quasar_NSMenu_performKeyEquivalent(u64 m, u64 cmd, u64 e) {
    if (m == 0 || e == 0) return 0;
    delegate_say(m, "menuNeedsUpdate:");
    for (u64 k = 0; k < nitems(m); k++) {
        u64 i = item_at(m, k);
        if (hidden(i) || separator(i)) continue;
        u64 sub = submenu_of(i);
        if (sub != 0) {
            if (quasar_NSMenu_performKeyEquivalent(sub, cmd, e) != 0) return 1;
            continue;
        }
        if (!control.key_matches(base.load64(i + I_KEY), base.load64(i + I_MASK), e)) continue;
        if (!validate(i)) continue;
        bool b = perform(i);
        return 1;
    }
    return 0;
}
public extern "C" u64 quasar_menu_key(u64 e) {
    u64 a = application.app();
    if (a == 0) return 0;
    u64 m = application.quasar_NSApplication_mainMenu(a, 0);
    return m != 0 && quasar_NSMenu_performKeyEquivalent(m, 0, e) != 0 ? 1 : 0;
}

// The key equivalent as shown: the PC keys AD-9 maps (Ctrl for Command,
// or Super with QUASAR_COMMAND_KEY=super; Alt for Option), then the key.
public u64 key_label(u64 k, u64 mask) {
    if (k == 0 || string.length(k) == 0) return 0;
    u64 s = string.empty_mutable();
    u16 c = string.at(k, 0);
    bool capital = string.length(k) == 1 && c >= 65 && c <= 90;
    bool sup = gtkwin.super_is_command();
    if ((mask & event.COMMAND) != 0) string.append_str(s, sup ? "Super+" : "Ctrl+");
    if ((mask & event.CONTROL) != 0) string.append_str(s, "Ctrl+");
    if ((mask & event.OPTION) != 0) string.append_str(s, "Alt+");
    if ((mask & event.SHIFT) != 0 || capital) string.append_str(s, "Shift+");
    if (string.length(k) != 1) {
        string.append(s, k);
        return s;
    }
    if (c == 13 || c == 3) string.append_str(s, "Return");
    else if (c == 27) string.append_str(s, "Esc");
    else if (c == 9) string.append_str(s, "Tab");
    else if (c == 32) string.append_str(s, "Space");
    else if (c == 8 || c == 127) string.append_str(s, "Backspace");
    else if (c == 0xF728) string.append_str(s, "Delete");
    else if (c == 0xF700) string.append_str(s, "Up");
    else if (c == 0xF701) string.append_str(s, "Down");
    else if (c == 0xF702) string.append_str(s, "Left");
    else if (c == 0xF703) string.append_str(s, "Right");
    else if (c == 0xF729) string.append_str(s, "Home");
    else if (c == 0xF72B) string.append_str(s, "End");
    else if (c >= 0xF704 && c <= 0xF70F) {
        string.append_str(s, "F");
        u16 n = c - 0xF704 + 1;
        if (n >= 10) {
            u16 t = 48 + n / 10;
            string.quasar_CFStringAppendCharacters(s, u64(addr(&t)), 1);
        }
        u16 o = 48 + n % 10;
        string.quasar_CFStringAppendCharacters(s, u64(addr(&o)), 1);
    } else {
        u16 u = c >= 97 && c <= 122 ? c - 32 : c;
        string.quasar_CFStringAppendCharacters(s, u64(addr(&u)), 1);
    }
    return s;
}

// ---- showing menus -------------------------------------------------------------------------------
//
// The open menus (levels: a menu and its open submenus) are drawn over one
// window; in the menu bar's tracking, BAR_OPEN is the title open.
constexpr f64 ITEM_H = 22.0;
constexpr f64 SEP_H = 9.0;
constexpr f64 PAD_Y = 4.0;
constexpr f64 LEFT = 22.0;
constexpr f64 RIGHT = 14.0;
constexpr f64 ARROW = 16.0;
constexpr f64 KEY_GAP = 24.0;
public constexpr f64 BAR_H = 24.0;
constexpr usize MAXLV = 6;
static u64 OV_WINDOW = 0;
static u64[6] LV_MENU = {};
static f64[24] LV_RECT = {};
static i64[6] LV_HIGH = {};
static u64[6] LV_SKIP = {};
static usize NLV = 0;
static i64 BAR_OPEN = -1;

u64 font() { return textkit.quasar_NSFont_systemFontOfSize(0, 0, 13.0); }
u64 lv_menu(usize k) { unsafe { return LV_MENU[k]; } }
i64 lv_high(usize k) { unsafe { return LV_HIGH[k]; } }
void set_high(usize k, i64 i) { unsafe { LV_HIGH[k] = i; } }
usize nlv() { unsafe { return NLV; } }
geometry.Rect lv_rect(usize k) {
    unsafe { return rect(LV_RECT[k * 4], LV_RECT[k * 4 + 1], LV_RECT[k * 4 + 2], LV_RECT[k * 4 + 3]); }
}
// Whether item k of level l is shown (not hidden; a pull-down's first
// item is its title).
bool shown_in(usize l, u64 k) {
    u64 skip = 0;
    unsafe { skip = LV_SKIP[l]; }
    if (skip != 0 && k == 0) return false;
    return !hidden(item_at(lv_menu(l), k));
}
f64 item_h(u64 i) {
    if (separator(i)) return SEP_H;
    u64 img = base.load64(i + I_IMAGE);
    if (img != 0) {
        f64 h = control.image_size(img).height + 6.0;
        if (h > ITEM_H) return h;
    }
    return ITEM_H;
}
f64 item_w(u64 i) {
    if (separator(i)) return 0.0;
    f64 w = LEFT + RIGHT;
    u64 img = base.load64(i + I_IMAGE);
    if (img != 0) w += control.image_size(img).width + 4.0;
    w += control.text_size(title_of(i), font()).width;
    u64 k = key_label(base.load64(i + I_KEY), base.load64(i + I_MASK));
    if (k != 0) {
        w += KEY_GAP + control.text_size(k, font()).width;
        object.release(k);
    }
    if (submenu_of(i) != 0) w += ARROW;
    return w;
}
// Opens menu m as level l: its top left at (x, top) in window
// coordinates, at least minw wide, moved to fit the window's area.
void open_level(u64 w, usize l, u64 m, f64 x, f64 top, f64 minw, bool skip_first) {
    will_show(m);
    delegate_say(m, "menuWillOpen:");
    unsafe {
        LV_MENU[l] = m;
        LV_SKIP[l] = skip_first ? 1 : 0;
        LV_HIGH[l] = -1;
        NLV = l + 1;
    }
    f64 wd = minw;
    if (getf(m, M_MIN_WIDTH) > wd) wd = getf(m, M_MIN_WIDTH);
    f64 h = 2.0 * PAD_Y;
    for (u64 k = 0; k < nitems(m); k++) {
        if (!shown_in(l, k)) continue;
        u64 i = item_at(m, k);
        h += item_h(i);
        f64 iw = item_w(i);
        if (iw > wd) wd = iw;
    }
    if (wd < 100.0) wd = 100.0;
    geometry.Size area = view.area_size(w);
    f64 y = top - h;
    if (y < 0.0) y = 0.0;
    if (y + h > area.height) y = area.height - h;
    if (y < 0.0) y = 0.0;
    f64 xx = x;
    if (xx + wd > area.width) xx = area.width - wd;
    if (xx < 0.0) xx = 0.0;
    unsafe {
        LV_RECT[l * 4] = xx;
        LV_RECT[l * 4 + 1] = y;
        LV_RECT[l * 4 + 2] = wd;
        LV_RECT[l * 4 + 3] = h;
    }
}
void close_from(usize l) {
    while (nlv() > l) {
        usize k = nlv() - 1;
        u64 m = lv_menu(k);
        unsafe {
            NLV = k;
            LV_MENU[k] = 0;
        }
        delegate_say(m, "menuDidClose:");
    }
}
// Item k of level l's rectangle; the y of the item below.
geometry.Rect item_rect(usize l, u64 k) {
    geometry.Rect r = lv_rect(l);
    f64 y = r.origin.y + r.size.height - PAD_Y;
    u64 m = lv_menu(l);
    for (u64 j = 0; j < nitems(m); j++) {
        if (!shown_in(l, j)) continue;
        f64 h = item_h(item_at(m, j));
        if (j == k) return rect(r.origin.x, y - h, r.size.width, h);
        y -= h;
    }
    return rect(0.0, 0.0, 0.0, 0.0);
}
bool in_rect(geometry.Rect r, geometry.Point p) {
    return p.x >= r.origin.x && p.x < r.origin.x + r.size.width && p.y >= r.origin.y && p.y < r.origin.y + r.size.height;
}
// The item of level l at p, or -1.
i64 item_at_point(usize l, geometry.Point p) {
    u64 m = lv_menu(l);
    for (u64 k = 0; k < nitems(m); k++) {
        if (shown_in(l, k) && in_rect(item_rect(l, k), p)) return i64(k);
    }
    return -1;
}
bool selectable(u64 i) { return !separator(i) && !hidden(i) && base.load64(i + I_DISABLED) == 0; }

// The menu bar's titles: the main menu's visible items from x = 6.
u64 main_menu() {
    u64 a = application.app();
    return a == 0 ? 0 : application.quasar_NSApplication_mainMenu(a, 0);
}
u64 bar_title(u64 i, u64 k) {
    u64 t = title_of(i);
    if (k == 0 && string.length(t) == 0) {
        u64 pi = msg.send0(fbase.cls(fbase.NSPROCESSINFO), sel("processInfo"));
        return msg.send0(pi, sel("processName"));
    }
    return t;
}
// Title k's [x0, x1) (0 width when hidden).
geometry.Rect bar_rect(u64 w, u64 k) {
    u64 m = main_menu();
    geometry.Size area = view.area_size(w);
    f64 x = 6.0;
    for (u64 j = 0; j < nitems(m); j++) {
        u64 i = item_at(m, j);
        f64 tw = hidden(i) ? 0.0 : control.text_size(bar_title(i, j), font()).width + 18.0;
        if (j == k) return rect(x, area.height - BAR_H, tw, BAR_H);
        x += tw;
    }
    return rect(0.0, 0.0, 0.0, 0.0);
}
i64 bar_index_at(u64 w, geometry.Point p) {
    u64 m = main_menu();
    if (m == 0) return -1;
    for (u64 k = 0; k < nitems(m); k++) {
        geometry.Rect r = bar_rect(w, k);
        if (r.size.width > 0.0 && in_rect(r, p)) return i64(k);
    }
    return -1;
}

// Drawing: the bar, then the open menus.
void chevron_right(u64 g, f64 x, f64 mid) {
    bitmap.quasar_CGContextBeginPath(g);
    bitmap.quasar_CGContextMoveToPoint(g, x, mid + 4.0);
    bitmap.quasar_CGContextAddLineToPoint(g, x + 4.0, mid);
    bitmap.quasar_CGContextAddLineToPoint(g, x, mid - 4.0);
    bitmap.quasar_CGContextStrokePath(g);
}
void draw_level(u64 g, usize l) {
    geometry.Rect r = lv_rect(l);
    control.fill_rounded(g, r, 6.0, control.P_SURFACE);
    control.stroke_rounded(g, r, 6.0, control.P_BORDER, 1.0);
    u64 m = lv_menu(l);
    u64 f = font();
    for (u64 k = 0; k < nitems(m); k++) {
        if (!shown_in(l, k)) continue;
        u64 i = item_at(m, k);
        geometry.Rect ir = item_rect(l, k);
        f64 mid = ir.origin.y + ir.size.height / 2.0;
        if (separator(i)) {
            control.stroke(g, control.P_BORDER);
            bitmap.quasar_CGContextSetLineWidth(g, 1.0);
            bitmap.quasar_CGContextBeginPath(g);
            bitmap.quasar_CGContextMoveToPoint(g, ir.origin.x + 8.0, f64(i64(mid)) + 0.5);
            bitmap.quasar_CGContextAddLineToPoint(g, ir.origin.x + ir.size.width - 8.0, f64(i64(mid)) + 0.5);
            bitmap.quasar_CGContextStrokePath(g);
            continue;
        }
        bool high = lv_high(l) == i64(k);
        bool en = base.load64(i + I_DISABLED) == 0;
        if (high) control.fill_rounded(g, control.inset(ir, 4.0, 1.0), 4.0, control.P_ACCENT);
        u32 pc = high ? control.P_ON_ACCENT : (en ? control.P_TEXT : control.P_DISABLED);
        u64 color = nscolor.system_color(pc);
        i64 st = bitcast::<i64>(base.load64(i + I_STATE));
        control.stroke(g, pc);
        bitmap.quasar_CGContextSetLineWidth(g, 1.5);
        if (st == 1) {
            bitmap.quasar_CGContextBeginPath(g);
            bitmap.quasar_CGContextMoveToPoint(g, ir.origin.x + 7.0, mid);
            bitmap.quasar_CGContextAddLineToPoint(g, ir.origin.x + 10.0, mid - 3.5);
            bitmap.quasar_CGContextAddLineToPoint(g, ir.origin.x + 15.0, mid + 4.0);
            bitmap.quasar_CGContextStrokePath(g);
        } else if (st == -1) {
            bitmap.quasar_CGContextBeginPath(g);
            bitmap.quasar_CGContextMoveToPoint(g, ir.origin.x + 7.0, mid);
            bitmap.quasar_CGContextAddLineToPoint(g, ir.origin.x + 14.0, mid);
            bitmap.quasar_CGContextStrokePath(g);
        }
        f64 x = ir.origin.x + LEFT;
        u64 img = base.load64(i + I_IMAGE);
        if (img != 0) {
            geometry.Size z = control.image_size(img);
            control.draw_image(img, rect(x, mid - z.height / 2.0, z.width, z.height), en ? 1.0 : 0.5);
            x += z.width + 4.0;
        }
        f64 right = ir.origin.x + ir.size.width - RIGHT;
        if (submenu_of(i) != 0) {
            chevron_right(g, right - 6.0, mid);
            right -= ARROW;
        }
        u64 kl = key_label(base.load64(i + I_KEY), base.load64(i + I_MASK));
        if (kl != 0) {
            u64 kc = high ? color : nscolor.system_color(en ? control.P_SECONDARY : control.P_DISABLED);
            control.draw_text(kl, f, kc, rect(x, ir.origin.y, right - x, ir.size.height), 1);
            object.release(kl);
        }
        control.draw_text(title_of(i), f, color, rect(x, ir.origin.y, right - x, ir.size.height), 0);
    }
}
public extern "C" u64 quasar_menu_overlay(u64 w, u64 g) {
    f64 bh = view.bar_height(w);
    u64 m = main_menu();
    if (bh > 0.0 && m != 0) {
        geometry.Size area = view.area_size(w);
        geometry.Rect bar = rect(0.0, area.height - bh, area.width, bh);
        control.fill(g, control.P_CONTROL);
        bitmap.quasar_CGContextFillRect(g, bar);
        control.stroke(g, control.P_BORDER);
        bitmap.quasar_CGContextSetLineWidth(g, 1.0);
        bitmap.quasar_CGContextBeginPath(g);
        bitmap.quasar_CGContextMoveToPoint(g, 0.0, bar.origin.y + 0.5);
        bitmap.quasar_CGContextAddLineToPoint(g, area.width, bar.origin.y + 0.5);
        bitmap.quasar_CGContextStrokePath(g);
        i64 open = -1;
        unsafe {
            if (OV_WINDOW == w) open = BAR_OPEN;
        }
        for (u64 k = 0; k < nitems(m); k++) {
            u64 i = item_at(m, k);
            if (hidden(i)) continue;
            geometry.Rect r = bar_rect(w, k);
            bool on = i64(k) == open;
            if (on) control.fill_rounded(g, control.inset(r, 1.0, 2.0), 4.0, control.P_ACCENT);
            u32 pc = on ? control.P_ON_ACCENT : control.P_TEXT;
            control.draw_text(bar_title(i, k), font(), nscolor.system_color(pc), control.inset(r, 9.0, 0.0), 0);
        }
    }
    u64 ow = 0;
    unsafe { ow = OV_WINDOW; }
    if (ow == w) {
        for (usize l = 0; l < nlv(); l++) draw_level(g, l);
    }
    return 0;
}
void redraw_area(u64 w) {
    view.dirty(w, geometry.Rect{geometry.Point{0.0, 0.0}, view.area_size(w)});
    view.display_if_needed(w);
}

// Tracking: until an item is chosen (returned) or the menus dismissed (0).
u64 next_event() {
    u64 a = application.app();
    if (a == 0) return 0;
    u64 future = msg.send0(fbase.cls(fbase.NSDATE), sel("distantFuture"));
    return application.quasar_NSApplication_nextEvent(a, 0, 0xffffffffffffffff, future, application.tracking_mode(), 1);
}
// Opens the submenu of level l's highlighted item (if any) as level l + 1.
void open_sub(u64 w, usize l, bool highlight_first) {
    close_from(l + 1);
    i64 h = lv_high(l);
    if (h < 0 || nlv() >= MAXLV) return;
    u64 i = item_at(lv_menu(l), u64(h));
    u64 sub = submenu_of(i);
    if (sub == 0 || base.load64(i + I_DISABLED) != 0) return;
    geometry.Rect ir = item_rect(l, u64(h));
    open_level(w, l + 1, sub, ir.origin.x + ir.size.width - 4.0, ir.origin.y + ir.size.height + PAD_Y, 0.0, false);
    if (highlight_first) move_high(l + 1, 1);
}
// Moves level l's highlight to the next (d 1) or previous (-1)
// selectable item.
void move_high(usize l, i64 d) {
    u64 m = lv_menu(l);
    i64 n = i64(nitems(m));
    i64 k = lv_high(l);
    for (i64 step = 0; step < n; step++) {
        k = k + d;
        if (k < 0) k = n - 1;
        if (k >= n) k = 0;
        if (shown_in(l, u64(k)) && selectable(item_at(m, u64(k)))) {
            set_high(l, k);
            return;
        }
    }
}
void open_bar(u64 w, i64 k) {
    close_from(0);
    unsafe { BAR_OPEN = k; }
    u64 m = main_menu();
    if (k < 0 || m == 0) return;
    u64 i = item_at(m, u64(k));
    u64 sub = submenu_of(i);
    geometry.Rect r = bar_rect(w, u64(k));
    if (sub != 0) open_level(w, 0, sub, r.origin.x, r.origin.y, 0.0, false);
}
i64 bar_step(i64 k, i64 d) {
    u64 m = main_menu();
    i64 n = i64(nitems(m));
    i64 j = k;
    for (i64 s = 0; s < n; s++) {
        j = j + d;
        if (j < 0) j = n - 1;
        if (j >= n) j = 0;
        if (!hidden(item_at(m, u64(j)))) return j;
    }
    return k;
}
u64 track(u64 w) {
    unsafe { OV_WINDOW = w; }
    u64 chosen = 0;
    bool done = false;
    // The release of the click that opened the menus does not choose
    // (the menus stay open); a release after a drag or another press does.
    bool armed = false;
    redraw_area(w);
    while (!done) {
        u64 e = next_event();
        if (e == 0) break;
        u64 t = event.type_of(e);
        bool here = base.load64(e + event.E_WINDOW) == w;
        geometry.Point p = event.location(e);
        i64 bar_mode = -1;
        unsafe { bar_mode = BAR_OPEN; }
        if (t == event.LEFT_DRAGGED || t == event.RIGHT_DRAGGED || t == event.LEFT_DOWN || t == event.RIGHT_DOWN) armed = true;
        if (t == event.MOVED || t == event.LEFT_DRAGGED || t == event.RIGHT_DRAGGED || t == event.LEFT_DOWN || t == event.RIGHT_DOWN) {
            // The deepest level under the pointer.
            bool over = false;
            usize l = nlv();
            while (here && l > 0) {
                l--;
                if (in_rect(lv_rect(l), p)) {
                    over = true;
                    i64 k = item_at_point(l, p);
                    i64 hk = k >= 0 && selectable(item_at(lv_menu(l), u64(k))) ? k : -1;
                    if (hk != lv_high(l) || nlv() > l + 1 && hk < 0) {
                        set_high(l, hk);
                        open_sub(w, l, false);
                    }
                    break;
                }
            }
            if (!over && here && bar_mode >= 0) {
                i64 b = bar_index_at(w, p);
                if (b >= 0 && b != bar_mode) open_bar(w, b);
                else if (b >= 0 && b == bar_mode && (t == event.LEFT_DOWN)) done = true;
                over = b >= 0;
            }
            if (!over && (t == event.LEFT_DOWN || t == event.RIGHT_DOWN)) done = true;
        } else if ((t == event.LEFT_UP || t == event.RIGHT_UP) && !armed) {
            armed = true;
        } else if (t == event.LEFT_UP || t == event.RIGHT_UP) {
            usize l = nlv();
            while (here && l > 0) {
                l--;
                if (in_rect(lv_rect(l), p)) {
                    i64 k = item_at_point(l, p);
                    if (k >= 0) {
                        u64 i = item_at(lv_menu(l), u64(k));
                        if (selectable(i) && submenu_of(i) == 0) {
                            chosen = i;
                            done = true;
                        }
                    }
                    break;
                }
            }
        } else if (t == event.KEY_DOWN) {
            u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
            u16 c = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
            usize l = nlv() > 0 ? nlv() - 1 : 0;
            if (c == 27) {
                done = true;
            } else if (nlv() > 0 && c == 0xF701) {
                move_high(l, 1);
            } else if (nlv() > 0 && c == 0xF700) {
                move_high(l, -1);
            } else if (nlv() > 0 && c == 0xF703) {
                i64 h = lv_high(l);
                if (h >= 0 && submenu_of(item_at(lv_menu(l), u64(h))) != 0) open_sub(w, l, true);
                else if (bar_mode >= 0) {
                    open_bar(w, bar_step(bar_mode, 1));
                    if (nlv() > 0) move_high(0, 1);
                }
            } else if (c == 0xF702) {
                if (nlv() > 1) close_from(nlv() - 1);
                else if (bar_mode >= 0) {
                    open_bar(w, bar_step(bar_mode, -1));
                    if (nlv() > 0) move_high(0, 1);
                }
            } else if (nlv() > 0 && (c == 13 || c == 3 || c == 32)) {
                i64 h = lv_high(l);
                if (h >= 0) {
                    u64 i = item_at(lv_menu(l), u64(h));
                    if (submenu_of(i) != 0) open_sub(w, l, true);
                    else if (selectable(i)) {
                        chosen = i;
                        done = true;
                    }
                }
            }
        }
        if (nlv() == 0 && bar_mode < 0) done = true;
        redraw_area(w);
    }
    close_from(0);
    unsafe {
        OV_WINDOW = 0;
        BAR_OPEN = -1;
    }
    redraw_area(w);
    return chosen;
}

// -popUpMenuPositioningItem:atLocation:inView:: the item's top left at
// location (the view's coordinates; the first item when nil); YES when an
// item was chosen (its action sent).
u64 popup(u64 m, u64 item, geometry.Point loc, u64 v, f64 minw, bool skip_first) {
    u64 w = v != 0 ? view.window_of(v) : window.key_window();
    if (w == 0 || application.app() == 0 || nitems(m) == 0) return 0;
    geometry.Point p = loc;
    if (v != 0) p = view.quasar_NSView_convertPointToView(v, 0, loc, 0);
    else {
        geometry.Rect f = window.frame(w);
        p = geometry.Point{loc.x - f.origin.x, loc.y - f.origin.y};
    }
    open_level(w, 0, m, p.x, p.y, minw, skip_first);
    // Lift the menu so the positioning item's top is at the location.
    if (item != 0) {
        i64 k = quasar_NSMenu_indexOfItem(m, 0, item);
        if (k >= 0 && shown_in(0, u64(k))) {
            geometry.Rect ir = item_rect(0, u64(k));
            geometry.Rect r = lv_rect(0);
            f64 off = r.origin.y + r.size.height - (ir.origin.y + ir.size.height);
            close_from(0);
            open_level(w, 0, m, p.x, p.y + off, minw, skip_first);
            set_high(0, k);
        }
    }
    return track(w);
}
public extern "C" u8 quasar_NSMenu_popUpPositioningItem(u64 m, u64 cmd, u64 item, geometry.Point loc, u64 v) {
    u64 chosen = popup(m, item, loc, v, 0.0, false);
    if (chosen == 0) return 0;
    bool b = perform(chosen);
    return 1;
}
public extern "C" void quasar_NSMenu_popUpContextMenu(u64 c, u64 cmd, u64 m, u64 e, u64 v) {
    if (m == 0 || v == 0) return;
    geometry.Point p = view.quasar_NSView_convertPointFromView(v, 0, event.location(e), 0);
    u64 chosen = popup(m, 0, p, v, 0.0, false);
    if (chosen != 0) {
        bool b = perform(chosen);
    }
}
public extern "C" void quasar_NSMenu_cancelTracking(u64 m, u64 cmd) {}

// The menu bar takes mouse-downs above the content.
public extern "C" u64 quasar_menu_bar_height(u64 w) {
    if (main_menu() == 0) return 0;
    if ((base.load64(w + view.W_STYLE) & window.TITLED) == 0) return 0;
    return u64(BAR_H);
}
public extern "C" u64 quasar_menu_bar_mouse(u64 w, u64 e) {
    f64 bh = view.bar_height(w);
    if (bh <= 0.0) return 0;
    geometry.Point p = event.location(e);
    if (p.y < view.content_size(w).height) return 0;
    if (event.type_of(e) != event.LEFT_DOWN) return 1;
    i64 k = bar_index_at(w, p);
    if (k < 0) return 1;
    open_bar(w, k);
    u64 chosen = track(w);
    if (chosen != 0) {
        bool b = perform(chosen);
    }
    return 1;
}

// ---- NSView's menu and context menus --------------------------------------------------------------

static u8 MENU_KEY_TAG = 0;
u64 assoc_key() { unsafe { return u64(addr(&MENU_KEY_TAG)); } }
public extern "C" u64 quasar_NSView_menu(u64 v, u64 cmd) { return arc.quasar_objc_getAssociatedObject(v, assoc_key()); }
public extern "C" void quasar_NSView_setMenu(u64 v, u64 cmd, u64 m) { arc.quasar_objc_setAssociatedObject(v, assoc_key(), m, 1); }
public extern "C" u64 quasar_NSView_menuForEvent(u64 v, u64 cmd, u64 e) { return msg.send0(v, sel("menu")); }
public extern "C" void quasar_NSView_rightMouseDown(u64 v, u64 cmd, u64 e) {
    u64 m = msg.send1(v, sel("menuForEvent:"), e);
    if (m != 0) {
        quasar_NSMenu_popUpContextMenu(cls(1), 0, m, e, v);
        return;
    }
    view.quasar_NSResponder_forward(v, cmd, e);
}

// ---- NSPopUpButton --------------------------------------------------------------------------------
//
// After NSControl: +0 the menu (retained), +8 pullsDown, +16 the selected
// index (-1: none).
constexpr u64 PB_MENU = 256;
constexpr u64 PB_PULLS = 264;
constexpr u64 PB_SELECTED = 272;
constexpr u32 POPUP_SIZE = 280;

u64 pmenu(u64 b) { return base.load64(b + PB_MENU); }
bool pulls(u64 b) { return base.load64(b + PB_PULLS) != 0; }
i64 psel(u64 b) {
    i64 s = bitcast::<i64>(base.load64(b + PB_SELECTED));
    if (s >= i64(nitems(pmenu(b)))) return -1;
    return s;
}
void pselect(u64 b, i64 index) {
    u64 m = pmenu(b);
    i64 n = i64(nitems(m));
    i64 s = index >= 0 && index < n ? index : -1;
    base.store64(b + PB_SELECTED, bitcast::<u64>(s));
    if (!pulls(b)) {
        for (i64 k = 0; k < n; k++) base.store64(item_at(m, u64(k)) + I_STATE, bitcast::<u64>(k == s ? i64(1) : i64(0)));
    }
    view.quasar_NSView_setNeedsDisplay(b, 0, 1);
}
// A selection that went away: the first item, if any.
void pfix(u64 b) {
    if (psel(b) < 0 && nitems(pmenu(b)) > 0) pselect(b, 0);
    else pselect(b, psel(b));
}
u64 new_menu() {
    u64 m = msg.send0(cls(1), msg.get(msg.ALLOC));
    return quasar_NSMenu_initWithTitle(m, 0, 0);
}
public extern "C" u64 quasar_NSPopUpButton_initWithFramePullsDown(u64 b, u64 cmd, geometry.Rect r, u8 pd) {
    u64 x = control.quasar_NSControl_initWithFrame(b, 0, r);
    u64 m = new_menu();
    base.store64(m + M_OWNER, b);
    base.store64(b + PB_MENU, m);
    base.store64(b + PB_PULLS, pd != 0 ? 1 : 0);
    base.store64(b + PB_SELECTED, bitcast::<u64>(i64(-1)));
    u64 c = control.cell_of(b);
    if (c != 0) control.quasar_NSCell_setTitle(c, 0, empty());
    return b;
}
public extern "C" u64 quasar_NSPopUpButton_initWithFrame(u64 b, u64 cmd, geometry.Rect r) { return quasar_NSPopUpButton_initWithFramePullsDown(b, cmd, r, 0); }
public extern "C" void quasar_NSPopUpButton_dealloc(u64 b, u64 cmd) {
    u64 m = pmenu(b);
    if (m != 0) {
        base.store64(m + M_OWNER, 0);
        fbase.release(m);
    }
    control.quasar_NSControl_dealloc(b, cmd);
}
public extern "C" u64 quasar_NSPopUpButton_menu(u64 b, u64 cmd) { return pmenu(b); }
public extern "C" void quasar_NSPopUpButton_setMenu(u64 b, u64 cmd, u64 m) {
    u64 old = pmenu(b);
    if (old == m || m == 0) return;
    fbase.retain(m);
    base.store64(m + M_OWNER, b);
    base.store64(b + PB_MENU, m);
    if (old != 0) {
        base.store64(old + M_OWNER, 0);
        fbase.release(old);
    }
    base.store64(b + PB_SELECTED, bitcast::<u64>(i64(-1)));
    pfix(b);
}
public extern "C" u8 quasar_NSPopUpButton_pullsDown(u64 b, u64 cmd) { return pulls(b) ? 1 : 0; }
public extern "C" void quasar_NSPopUpButton_setPullsDown(u64 b, u64 cmd, u8 v) {
    base.store64(b + PB_PULLS, v != 0 ? 1 : 0);
    view.quasar_NSView_setNeedsDisplay(b, 0, 1);
}
// addItemWithTitle: an item with the title goes first.
public extern "C" void quasar_NSPopUpButton_insertItemWithTitle(u64 b, u64 cmd, u64 t, i64 index) {
    u64 m = pmenu(b);
    i64 old = quasar_NSMenu_indexOfItemWithTitle(m, 0, t);
    i64 at_ = index;
    if (old >= 0) {
        quasar_NSPopUpButton_removeItemAtIndex(b, 0, old);
        if (old < at_) at_ = at_ - 1;
    }
    if (at_ > i64(nitems(m))) at_ = i64(nitems(m));
    u64 x = quasar_NSMenu_insertItemWithTitle(m, 0, t, 0, empty(), at_);
    i64 s = psel(b);
    if (s >= at_ && s >= 0) base.store64(b + PB_SELECTED, bitcast::<u64>(s + 1));
    pfix(b);
}
public extern "C" void quasar_NSPopUpButton_addItemWithTitle(u64 b, u64 cmd, u64 t) {
    quasar_NSPopUpButton_insertItemWithTitle(b, cmd, t, i64(nitems(pmenu(b))));
}
public extern "C" void quasar_NSPopUpButton_addItemsWithTitles(u64 b, u64 cmd, u64 titles) {
    for (u64 k = 0; k < count_of(titles); k++) quasar_NSPopUpButton_addItemWithTitle(b, cmd, at(titles, k));
}
public extern "C" void quasar_NSPopUpButton_removeItemAtIndex(u64 b, u64 cmd, i64 index) {
    i64 s = psel(b);
    quasar_NSMenu_removeItemAtIndex(pmenu(b), 0, index);
    if (s == index) s = -1;
    else if (s > index) s = s - 1;
    base.store64(b + PB_SELECTED, bitcast::<u64>(s));
    pfix(b);
}
public extern "C" void quasar_NSPopUpButton_removeItemWithTitle(u64 b, u64 cmd, u64 t) {
    i64 i = quasar_NSMenu_indexOfItemWithTitle(pmenu(b), 0, t);
    if (i >= 0) quasar_NSPopUpButton_removeItemAtIndex(b, cmd, i);
}
public extern "C" void quasar_NSPopUpButton_removeAllItems(u64 b, u64 cmd) {
    quasar_NSMenu_removeAllItems(pmenu(b), 0);
    base.store64(b + PB_SELECTED, bitcast::<u64>(i64(-1)));
    view.quasar_NSView_setNeedsDisplay(b, 0, 1);
}
public extern "C" void quasar_NSPopUpButton_selectItemAtIndex(u64 b, u64 cmd, i64 i) { pselect(b, i); }
public extern "C" void quasar_NSPopUpButton_selectItem(u64 b, u64 cmd, u64 item) { pselect(b, item == 0 ? -1 : quasar_NSMenu_indexOfItem(pmenu(b), 0, item)); }
public extern "C" void quasar_NSPopUpButton_selectItemWithTitle(u64 b, u64 cmd, u64 t) { pselect(b, quasar_NSMenu_indexOfItemWithTitle(pmenu(b), 0, t)); }
public extern "C" u8 quasar_NSPopUpButton_selectItemWithTag(u64 b, u64 cmd, i64 tag) {
    i64 i = quasar_NSMenu_indexOfItemWithTag(pmenu(b), 0, tag);
    if (i < 0) return 0;
    pselect(b, i);
    return 1;
}
public extern "C" i64 quasar_NSPopUpButton_indexOfSelectedItem(u64 b, u64 cmd) { return psel(b); }
public extern "C" u64 quasar_NSPopUpButton_selectedItem(u64 b, u64 cmd) {
    i64 s = psel(b);
    return s < 0 ? 0 : item_at(pmenu(b), u64(s));
}
public extern "C" u64 quasar_NSPopUpButton_titleOfSelectedItem(u64 b, u64 cmd) {
    i64 s = psel(b);
    return s < 0 ? 0 : title_of(item_at(pmenu(b), u64(s)));
}
public extern "C" i64 quasar_NSPopUpButton_selectedTag(u64 b, u64 cmd) {
    i64 s = psel(b);
    return s < 0 ? -1 : bitcast::<i64>(base.load64(item_at(pmenu(b), u64(s)) + I_TAG));
}
public extern "C" u64 quasar_NSPopUpButton_itemArray(u64 b, u64 cmd) { return quasar_NSMenu_itemArray(pmenu(b), 0); }
public extern "C" i64 quasar_NSPopUpButton_numberOfItems(u64 b, u64 cmd) { return i64(nitems(pmenu(b))); }
public extern "C" u64 quasar_NSPopUpButton_itemAtIndex(u64 b, u64 cmd, i64 i) { return quasar_NSMenu_itemAtIndex(pmenu(b), 0, i); }
public extern "C" u64 quasar_NSPopUpButton_itemWithTitle(u64 b, u64 cmd, u64 t) { return quasar_NSMenu_itemWithTitle(pmenu(b), 0, t); }
public extern "C" u64 quasar_NSPopUpButton_itemTitleAtIndex(u64 b, u64 cmd, i64 i) { return title_of(quasar_NSMenu_itemAtIndex(pmenu(b), 0, i)); }
public extern "C" u64 quasar_NSPopUpButton_itemTitles(u64 b, u64 cmd) {
    u64 a = fbase.ar(msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    u64 m = pmenu(b);
    for (u64 k = 0; k < nitems(m); k++) {
        u64 x = msg.send1(a, sel("addObject:"), title_of(item_at(m, k)));
    }
    return a;
}
public extern "C" i64 quasar_NSPopUpButton_indexOfItem(u64 b, u64 cmd, u64 item) { return quasar_NSMenu_indexOfItem(pmenu(b), 0, item); }
public extern "C" i64 quasar_NSPopUpButton_indexOfItemWithTitle(u64 b, u64 cmd, u64 t) { return quasar_NSMenu_indexOfItemWithTitle(pmenu(b), 0, t); }
public extern "C" i64 quasar_NSPopUpButton_indexOfItemWithTag(u64 b, u64 cmd, i64 t) { return quasar_NSMenu_indexOfItemWithTag(pmenu(b), 0, t); }
public extern "C" u64 quasar_NSPopUpButton_lastItem(u64 b, u64 cmd) {
    u64 n = nitems(pmenu(b));
    return n == 0 ? 0 : item_at(pmenu(b), n - 1);
}
// The title: the selected item's (pop-up) or the first item's (pull-down).
u64 shown_title(u64 b) {
    u64 m = pmenu(b);
    if (pulls(b)) return nitems(m) > 0 ? title_of(item_at(m, 0)) : empty();
    i64 s = psel(b);
    return s < 0 ? empty() : title_of(item_at(m, u64(s)));
}
public extern "C" u64 quasar_NSPopUpButton_title(u64 b, u64 cmd) { return shown_title(b); }
public extern "C" void quasar_NSPopUpButton_setTitle(u64 b, u64 cmd, u64 t) {
    u64 m = pmenu(b);
    if (pulls(b)) {
        if (nitems(m) == 0) quasar_NSPopUpButton_addItemWithTitle(b, 0, t);
        else quasar_NSMenuItem_setTitle(item_at(m, 0), 0, t);
        return;
    }
    if (quasar_NSMenu_indexOfItemWithTitle(m, 0, t) < 0) quasar_NSPopUpButton_addItemWithTitle(b, 0, t);
    quasar_NSPopUpButton_selectItemWithTitle(b, 0, t);
}
// The size the widest item needs (sizeToFit, intrinsicContentSize).
public geometry.Size popup_size(u64 b) {
    f64 w = 60.0;
    u64 m = pmenu(b);
    for (u64 k = 0; k < nitems(m); k++) {
        f64 tw = control.text_size(title_of(item_at(m, k)), control.cell_font(control.cell_of(b))).width + 44.0;
        if (tw > w) w = tw;
    }
    return geometry.Size{f64(i64(w + 0.999)), 24.0};
}
public extern "C" void quasar_NSPopUpButton_sizeToFit(u64 b, u64 cmd) {
    msg.send_size(b, msg.get(msg.SET_FRAME_SIZE), popup_size(b));
}
// Opens the menu over (pop-up) or below (pull-down) the button.
void pop(u64 b) {
    if (!control.enabled(b) || nitems(pmenu(b)) == 0) return;
    geometry.Rect r = view.bounds(b);
    bool fl = view.flipped(b);
    f64 top = fl ? r.origin.y : r.origin.y + r.size.height;
    f64 bottom = fl ? r.origin.y + r.size.height : r.origin.y;
    u64 chosen = 0;
    if (pulls(b)) {
        chosen = popup(pmenu(b), 0, geometry.Point{r.origin.x, bottom}, b, r.size.width, true);
    } else {
        i64 s = psel(b);
        u64 item = s >= 0 ? item_at(pmenu(b), u64(s)) : 0;
        chosen = popup(pmenu(b), item, geometry.Point{r.origin.x, top}, b, r.size.width, false);
    }
    if (chosen == 0) return;
    pselect(b, quasar_NSMenu_indexOfItem(pmenu(b), 0, chosen));
    if (base.load64(chosen + I_ACTION) != 0) {
        bool x = perform(chosen);
    } else {
        control.fire(b);
    }
}
public extern "C" void quasar_NSPopUpButton_mouseDown(u64 b, u64 cmd, u64 e) { pop(b); }
public extern "C" void quasar_NSPopUpButton_mouseUp(u64 b, u64 cmd, u64 e) {}
public extern "C" void quasar_NSPopUpButton_mouseDragged(u64 b, u64 cmd, u64 e) {}
public extern "C" void quasar_NSPopUpButton_performClick(u64 b, u64 cmd, u64 sender) { pop(b); }
public extern "C" void quasar_NSPopUpButton_keyDown(u64 b, u64 cmd, u64 e) {
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u16 c = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    if (c == 32 || c == 0xF700 || c == 0xF701) {
        pop(b);
        return;
    }
    view.quasar_NSResponder_forward(b, cmd, e);
}
public extern "C" void quasar_NSPopUpButton_drawRect(u64 b, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    geometry.Rect bz = control.inset(view.bounds(b), 2.0, 2.0);
    bool en = control.enabled(b);
    control.fill_rounded(g, bz, 6.0, control.P_CONTROL);
    control.stroke_rounded(g, bz, 6.0, control.P_BORDER, 1.0);
    if (control.shows_focus(b)) control.focus_ring(g, control.inset(bz, -1.0, -1.0), 7.0);
    u32 pc = en ? control.P_TEXT : control.P_DISABLED;
    f64 ax = bz.origin.x + bz.size.width - 14.0;
    f64 mid = bz.origin.y + bz.size.height / 2.0;
    control.stroke(g, pc);
    bitmap.quasar_CGContextSetLineWidth(g, 1.5);
    bool fl = view.flipped(b);
    f64 up = fl ? -1.0 : 1.0;
    if (pulls(b)) {
        bitmap.quasar_CGContextBeginPath(g);
        bitmap.quasar_CGContextMoveToPoint(g, ax - 3.5, mid + 1.5 * up);
        bitmap.quasar_CGContextAddLineToPoint(g, ax, mid - 2.0 * up);
        bitmap.quasar_CGContextAddLineToPoint(g, ax + 3.5, mid + 1.5 * up);
        bitmap.quasar_CGContextStrokePath(g);
    } else {
        bitmap.quasar_CGContextBeginPath(g);
        bitmap.quasar_CGContextMoveToPoint(g, ax - 3.0, mid + 2.0 * up);
        bitmap.quasar_CGContextAddLineToPoint(g, ax, mid + 5.0 * up);
        bitmap.quasar_CGContextAddLineToPoint(g, ax + 3.0, mid + 2.0 * up);
        bitmap.quasar_CGContextMoveToPoint(g, ax - 3.0, mid - 2.0 * up);
        bitmap.quasar_CGContextAddLineToPoint(g, ax, mid - 5.0 * up);
        bitmap.quasar_CGContextAddLineToPoint(g, ax + 3.0, mid - 2.0 * up);
        bitmap.quasar_CGContextStrokePath(g);
    }
    // The shown item's image, then its title.
    f64 x = bz.origin.x + 9.0;
    u64 m = pmenu(b);
    i64 k = pulls(b) ? (nitems(m) > 0 ? 0 : -1) : psel(b);
    u64 img = k >= 0 ? base.load64(item_at(m, u64(k)) + I_IMAGE) : 0;
    if (img != 0) {
        geometry.Size z = control.image_size(img);
        f64 iy = bz.origin.y + (bz.size.height - z.height) / 2.0;
        control.draw_image(img, rect(x, f64(i64(iy)), z.width, z.height), en ? 1.0 : 0.5);
        x += z.width + 4.0;
    }
    u64 t = shown_title(b);
    control.draw_text(t, control.cell_font(control.cell_of(b)), nscolor.system_color(pc), rect(x, bz.origin.y, bz.origin.x + bz.size.width - 23.0 - x, bz.size.height), 0);
}

// ---- exports and installation -----------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSMenuItem";
        case 1: return "_OBJC_CLASS_$_NSMenu";
        case 2: return "_OBJC_CLASS_$_NSPopUpButton";
        case 3: return "_OBJC_METACLASS_$_NSMenuItem";
        case 4: return "_OBJC_METACLASS_$_NSMenu";
        case 5: return "_OBJC_METACLASS_$_NSPopUpButton";
        default: return "";
    }
}
public u64 address(u32 i) {
    if (i < NCLASSES) return cls(i);
    if (i < COUNT) {
        u64 c = cls(i - NCLASSES);
        return c == 0 ? 0 : classes.isa(c);
    }
    return 0;
}
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) {
            u64 a = address(i);
            if (a == 0) return none;
            return some(a);
        }
    }
    return none;
}
public bool is_data(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}
void getset(u64 c, str get, str set, str gt, str st, u64 g, u64 s) {
    fbase.im(c, get, gt, g);
    fbase.im(c, set, st, s);
}
public void install() {
    u64 root = nsobject.class_object();
    u64 it = fbase.define("NSMenuItem", root, 0, ITEM_SIZE);
    u64 mn = fbase.define("NSMenu", root, 0, MENU_SIZE);
    u64 pb = fbase.define("NSPopUpButton", control.cls(control.C_BUTTON), 0, POPUP_SIZE);
    unsafe {
        CLS[0] = it;
        CLS[1] = mn;
        CLS[2] = pb;
    }
    view.set_menu_hooks(base.fn_addr(quasar_menu_bar_height), base.fn_addr(quasar_menu_overlay), base.fn_addr(quasar_menu_bar_mouse),
                        base.fn_addr(quasar_menu_key));

    // NSMenuItem.
    fbase.cm(it, "separatorItem", "@16@0:8", base.fn_addr(quasar_NSMenuItem_separatorItem));
    fbase.im(it, "init", "@16@0:8", base.fn_addr(quasar_NSMenuItem_init));
    fbase.im(it, "initWithTitle:action:keyEquivalent:", "@40@0:8@16:24@32", base.fn_addr(quasar_NSMenuItem_initWithTitle));
    fbase.im(it, "dealloc", "v16@0:8", base.fn_addr(quasar_NSMenuItem_dealloc));
    fbase.im(it, "isSeparatorItem", "c16@0:8", base.fn_addr(quasar_NSMenuItem_isSeparatorItem));
    getset(it, "title", "setTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenuItem_title), base.fn_addr(quasar_NSMenuItem_setTitle));
    getset(it, "action", "setAction:", ":16@0:8", "v24@0:8:16", base.fn_addr(quasar_NSMenuItem_action), base.fn_addr(quasar_NSMenuItem_setAction));
    getset(it, "target", "setTarget:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenuItem_target), base.fn_addr(quasar_NSMenuItem_setTarget));
    getset(it, "tag", "setTag:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSMenuItem_tag), base.fn_addr(quasar_NSMenuItem_setTag));
    getset(it, "keyEquivalent", "setKeyEquivalent:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenuItem_keyEquivalent), base.fn_addr(quasar_NSMenuItem_setKeyEquivalent));
    getset(it, "keyEquivalentModifierMask", "setKeyEquivalentModifierMask:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSMenuItem_keyEquivalentModifierMask), base.fn_addr(quasar_NSMenuItem_setKeyEquivalentModifierMask));
    getset(it, "state", "setState:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSMenuItem_state), base.fn_addr(quasar_NSMenuItem_setState));
    getset(it, "image", "setImage:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenuItem_image), base.fn_addr(quasar_NSMenuItem_setImage));
    getset(it, "submenu", "setSubmenu:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenuItem_submenu), base.fn_addr(quasar_NSMenuItem_setSubmenu));
    fbase.im(it, "hasSubmenu", "c16@0:8", base.fn_addr(quasar_NSMenuItem_hasSubmenu));
    fbase.im(it, "menu", "@16@0:8", base.fn_addr(quasar_NSMenuItem_menu));
    fbase.im(it, "parentItem", "@16@0:8", base.fn_addr(quasar_NSMenuItem_parentItem));
    getset(it, "isEnabled", "setEnabled:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMenuItem_isEnabled), base.fn_addr(quasar_NSMenuItem_setEnabled));
    getset(it, "isHidden", "setHidden:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMenuItem_isHidden), base.fn_addr(quasar_NSMenuItem_setHidden));
    getset(it, "toolTip", "setToolTip:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenuItem_toolTip), base.fn_addr(quasar_NSMenuItem_setToolTip));
    getset(it, "representedObject", "setRepresentedObject:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenuItem_representedObject), base.fn_addr(quasar_NSMenuItem_setRepresentedObject));

    // NSMenu.
    fbase.cm(mn, "popUpContextMenu:withEvent:forView:", "v40@0:8@16@24@32", base.fn_addr(quasar_NSMenu_popUpContextMenu));
    fbase.im(mn, "init", "@16@0:8", base.fn_addr(quasar_NSMenu_init));
    fbase.im(mn, "initWithTitle:", "@24@0:8@16", base.fn_addr(quasar_NSMenu_initWithTitle));
    fbase.im(mn, "dealloc", "v16@0:8", base.fn_addr(quasar_NSMenu_dealloc));
    getset(mn, "title", "setTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenu_title), base.fn_addr(quasar_NSMenu_setTitle));
    fbase.im(mn, "itemArray", "@16@0:8", base.fn_addr(quasar_NSMenu_itemArray));
    fbase.im(mn, "numberOfItems", "q16@0:8", base.fn_addr(quasar_NSMenu_numberOfItems));
    fbase.im(mn, "supermenu", "@16@0:8", base.fn_addr(quasar_NSMenu_supermenu));
    getset(mn, "autoenablesItems", "setAutoenablesItems:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMenu_autoenablesItems), base.fn_addr(quasar_NSMenu_setAutoenablesItems));
    getset(mn, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMenu_delegate), base.fn_addr(quasar_NSMenu_setDelegate));
    getset(mn, "minimumWidth", "setMinimumWidth:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSMenu_minimumWidth), base.fn_addr(quasar_NSMenu_setMinimumWidth));
    fbase.im(mn, "addItem:", "v24@0:8@16", base.fn_addr(quasar_NSMenu_addItem));
    fbase.im(mn, "insertItem:atIndex:", "v32@0:8@16q24", base.fn_addr(quasar_NSMenu_insertItem));
    fbase.im(mn, "addItemWithTitle:action:keyEquivalent:", "@40@0:8@16:24@32", base.fn_addr(quasar_NSMenu_addItemWithTitle));
    fbase.im(mn, "insertItemWithTitle:action:keyEquivalent:atIndex:", "@48@0:8@16:24@32q40", base.fn_addr(quasar_NSMenu_insertItemWithTitle));
    fbase.im(mn, "removeItem:", "v24@0:8@16", base.fn_addr(quasar_NSMenu_removeItem));
    fbase.im(mn, "removeItemAtIndex:", "v24@0:8q16", base.fn_addr(quasar_NSMenu_removeItemAtIndex));
    fbase.im(mn, "removeAllItems", "v16@0:8", base.fn_addr(quasar_NSMenu_removeAllItems));
    fbase.im(mn, "itemAtIndex:", "@24@0:8q16", base.fn_addr(quasar_NSMenu_itemAtIndex));
    fbase.im(mn, "itemWithTitle:", "@24@0:8@16", base.fn_addr(quasar_NSMenu_itemWithTitle));
    fbase.im(mn, "itemWithTag:", "@24@0:8q16", base.fn_addr(quasar_NSMenu_itemWithTag));
    fbase.im(mn, "indexOfItem:", "q24@0:8@16", base.fn_addr(quasar_NSMenu_indexOfItem));
    fbase.im(mn, "indexOfItemWithTitle:", "q24@0:8@16", base.fn_addr(quasar_NSMenu_indexOfItemWithTitle));
    fbase.im(mn, "indexOfItemWithTag:", "q24@0:8q16", base.fn_addr(quasar_NSMenu_indexOfItemWithTag));
    fbase.im(mn, "indexOfItemWithSubmenu:", "q24@0:8@16", base.fn_addr(quasar_NSMenu_indexOfItemWithSubmenu));
    fbase.im(mn, "setSubmenu:forItem:", "v32@0:8@16@24", base.fn_addr(quasar_NSMenu_setSubmenuForItem));
    fbase.im(mn, "update", "v16@0:8", base.fn_addr(quasar_NSMenu_update));
    fbase.im(mn, "performKeyEquivalent:", "c24@0:8@16", base.fn_addr(quasar_NSMenu_performKeyEquivalent));
    fbase.im(mn, "performActionForItemAtIndex:", "v24@0:8q16", base.fn_addr(quasar_NSMenu_performActionForItemAtIndex));
    fbase.im(mn, "popUpMenuPositioningItem:atLocation:inView:", "c48@0:8@16{CGPoint=dd}24@40", base.fn_addr(quasar_NSMenu_popUpPositioningItem));
    fbase.im(mn, "cancelTracking", "v16@0:8", base.fn_addr(quasar_NSMenu_cancelTracking));

    // NSView's menu.
    u64 nv = view.view_class();
    getset(nv, "menu", "setMenu:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSView_menu), base.fn_addr(quasar_NSView_setMenu));
    fbase.im(nv, "menuForEvent:", "@24@0:8@16", base.fn_addr(quasar_NSView_menuForEvent));
    fbase.im(nv, "rightMouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSView_rightMouseDown));

    // NSPopUpButton.
    fbase.im(pb, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSPopUpButton_initWithFrame));
    fbase.im(pb, "initWithFrame:pullsDown:", "@52@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16c48", base.fn_addr(quasar_NSPopUpButton_initWithFramePullsDown));
    fbase.im(pb, "dealloc", "v16@0:8", base.fn_addr(quasar_NSPopUpButton_dealloc));
    getset(pb, "menu", "setMenu:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_menu), base.fn_addr(quasar_NSPopUpButton_setMenu));
    getset(pb, "pullsDown", "setPullsDown:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSPopUpButton_pullsDown), base.fn_addr(quasar_NSPopUpButton_setPullsDown));
    fbase.im(pb, "addItemWithTitle:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_addItemWithTitle));
    fbase.im(pb, "addItemsWithTitles:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_addItemsWithTitles));
    fbase.im(pb, "insertItemWithTitle:atIndex:", "v32@0:8@16q24", base.fn_addr(quasar_NSPopUpButton_insertItemWithTitle));
    fbase.im(pb, "removeItemWithTitle:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_removeItemWithTitle));
    fbase.im(pb, "removeItemAtIndex:", "v24@0:8q16", base.fn_addr(quasar_NSPopUpButton_removeItemAtIndex));
    fbase.im(pb, "removeAllItems", "v16@0:8", base.fn_addr(quasar_NSPopUpButton_removeAllItems));
    fbase.im(pb, "selectItem:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_selectItem));
    fbase.im(pb, "selectItemAtIndex:", "v24@0:8q16", base.fn_addr(quasar_NSPopUpButton_selectItemAtIndex));
    fbase.im(pb, "selectItemWithTitle:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_selectItemWithTitle));
    fbase.im(pb, "selectItemWithTag:", "c24@0:8q16", base.fn_addr(quasar_NSPopUpButton_selectItemWithTag));
    fbase.im(pb, "selectedItem", "@16@0:8", base.fn_addr(quasar_NSPopUpButton_selectedItem));
    fbase.im(pb, "indexOfSelectedItem", "q16@0:8", base.fn_addr(quasar_NSPopUpButton_indexOfSelectedItem));
    fbase.im(pb, "titleOfSelectedItem", "@16@0:8", base.fn_addr(quasar_NSPopUpButton_titleOfSelectedItem));
    fbase.im(pb, "selectedTag", "q16@0:8", base.fn_addr(quasar_NSPopUpButton_selectedTag));
    fbase.im(pb, "itemArray", "@16@0:8", base.fn_addr(quasar_NSPopUpButton_itemArray));
    fbase.im(pb, "numberOfItems", "q16@0:8", base.fn_addr(quasar_NSPopUpButton_numberOfItems));
    fbase.im(pb, "itemAtIndex:", "@24@0:8q16", base.fn_addr(quasar_NSPopUpButton_itemAtIndex));
    fbase.im(pb, "itemWithTitle:", "@24@0:8@16", base.fn_addr(quasar_NSPopUpButton_itemWithTitle));
    fbase.im(pb, "itemTitleAtIndex:", "@24@0:8q16", base.fn_addr(quasar_NSPopUpButton_itemTitleAtIndex));
    fbase.im(pb, "itemTitles", "@16@0:8", base.fn_addr(quasar_NSPopUpButton_itemTitles));
    fbase.im(pb, "indexOfItem:", "q24@0:8@16", base.fn_addr(quasar_NSPopUpButton_indexOfItem));
    fbase.im(pb, "indexOfItemWithTitle:", "q24@0:8@16", base.fn_addr(quasar_NSPopUpButton_indexOfItemWithTitle));
    fbase.im(pb, "indexOfItemWithTag:", "q24@0:8q16", base.fn_addr(quasar_NSPopUpButton_indexOfItemWithTag));
    fbase.im(pb, "lastItem", "@16@0:8", base.fn_addr(quasar_NSPopUpButton_lastItem));
    getset(pb, "title", "setTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_title), base.fn_addr(quasar_NSPopUpButton_setTitle));
    fbase.im(pb, "sizeToFit", "v16@0:8", base.fn_addr(quasar_NSPopUpButton_sizeToFit));
    fbase.im(pb, "performClick:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_performClick));
    fbase.im(pb, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_mouseDown));
    fbase.im(pb, "mouseDragged:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_mouseDragged));
    fbase.im(pb, "mouseUp:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_mouseUp));
    fbase.im(pb, "keyDown:", "v24@0:8@16", base.fn_addr(quasar_NSPopUpButton_keyDown));
    fbase.im(pb, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSPopUpButton_drawRect));
}
