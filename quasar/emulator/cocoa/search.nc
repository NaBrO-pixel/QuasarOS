// emulator.cocoa.search: NSSearchFieldCell and NSSearchField (docs/APPKIT.md
// A12c, docs/FRAMEWORKS.md §7e), from AppKit's documentation of the two
// classes and of NSSearchFieldDelegate.
//
// A search field is a text field (cocoa/fields.nc: the field editor, the
// delegate's text notifications) with a search button left of its text
// and a cancel button right of it; the cell keeps the room for them
// (fields.T_INSET_LEFT and T_INSET_RIGHT, 20 points each, whether or not
// the cancel button shows). The cell's searchButtonCell and
// cancelButtonCell are NSButtonCells whose target is the cell and whose
// actions are _searchFieldSearch: and _searchFieldCancel: (the names the
// studied nibs archive for them); a click released over a button sends
// its cell's action to its target, so a program may give a button another
// action. The cancel button shows, and takes clicks, only while there is
// text. Quasar draws both itself (a magnifier, a cross in a circle).
//
// Sending the search ("searching"): the search string is the text (the
// editor's while edited). Searching sets the predicate binding's model
// (cocoa/bindings.nc), tells the delegate searchFieldDidStartSearching:
// when the string becomes non-empty and searchFieldDidEndSearching: when
// it becomes empty again, and sends the field's action. When it happens:
// - Return, and a click on the search button, always (and the string, if
//   not empty, becomes the most recent search);
// - the cancel button: the text is cleared first;
// - each change of the text with sendsSearchStringImmediately;
// - with neither that nor sendsWholeSearchString (the default, an
//   incremental search), once typing pauses: Quasar waits 0.25 seconds
//   after the last change (Apple's documentation gives no figure);
// - with sendsWholeSearchString, only Return and the buttons.
//
// Recent searches: recentSearches (strings, most recent first, no two
// alike), at most maximumRecents (Quasar's default 255, the value every
// studied nib archives; values below 0 are taken as 0). With a
// recentsAutosaveName they are saved in the standard user defaults under
// the key "QuasarSearchFieldRecents <name>" (Quasar's own key) and read
// back when the name is set. The search menu (searchMenuTemplate) and the
// recents menu are not provided.
@mode(controlled) module emulator.cocoa.search;

import emulator.cocoa.bindings;
import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.fields;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.view;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

// 0 NSSearchFieldCell, 1 NSSearchField.
static u64[2] CLS = {};
public u64 cell_class() { unsafe { return CLS[0]; } }
public u64 field_class() { unsafe { return CLS[1]; } }
public bool is_search_cell(u64 c) { return c != 0 && cell_class() != 0 && fbase.kind_of(c, cell_class()); }
public bool is_search_field(u64 v) { return v != 0 && field_class() != 0 && fbase.kind_of(v, field_class()); }

// ---- NSSearchFieldCell ----------------------------------------------------------------------------
//
// After NSTextFieldCell: +0 the search button cell, +8 the cancel button
// cell (retained), +16 maximumRecents, +24 the recent searches (an
// NSMutableArray), +32 the autosave name (a copy, or 0), +40
// sendsWholeSearchString, +48 sendsSearchStringImmediately.
constexpr u64 C_SEARCH = u64(fields.TF_CELL_SIZE) + 0;
constexpr u64 C_CANCEL = u64(fields.TF_CELL_SIZE) + 8;
constexpr u64 C_MAX = u64(fields.TF_CELL_SIZE) + 16;
constexpr u64 C_RECENTS = u64(fields.TF_CELL_SIZE) + 24;
constexpr u64 C_AUTOSAVE = u64(fields.TF_CELL_SIZE) + 32;
constexpr u64 C_WHOLE = u64(fields.TF_CELL_SIZE) + 40;
constexpr u64 C_IMMEDIATE = u64(fields.TF_CELL_SIZE) + 48;
constexpr u32 CELL_SIZE = fields.TF_CELL_SIZE + 56;
public constexpr f64 BUTTON_ROOM = 20.0;
public constexpr i64 DEFAULT_MAX_RECENTS = 255;

u64 new_of(u32 k) { return msg.send0(msg.send0(fbase.cls(k), msg.get(msg.ALLOC)), msg.get(msg.INIT)); }
u64 button_cell(u64 target, str action) {
    u64 b = msg.send0(msg.send0(control.cls(control.C_BUTTON_CELL), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 x = msg.send1(b, sel("setTarget:"), target);
    x = msg.send1(b, sel("setAction:"), sel(action));
    x = msg.send1(b, sel("setBordered:"), 0);
    return b;
}
// Sets the cell up (init, and a nib's cell before its keys).
public extern "C" u64 quasar_NSSearchFieldCell_init(u64 c, u64 cmd) {
    u64 x = fields.quasar_NSTextFieldCell_init(c, cmd);
    // As a search field: editable, selectable, bezeled, with a background.
    wr(c, control.L_EDITABLE, 1);
    wr(c, control.L_SELECTABLE, 1);
    wr(c, control.L_BEZELED, 1);
    x = msg.send1(c, sel("setDrawsBackground:"), 1);
    control.setf(c, fields.T_INSET_LEFT, BUTTON_ROOM);
    control.setf(c, fields.T_INSET_RIGHT, BUTTON_ROOM);
    wr(c, C_SEARCH, button_cell(c, "_searchFieldSearch:"));
    wr(c, C_CANCEL, button_cell(c, "_searchFieldCancel:"));
    wr(c, C_MAX, bitcast::<u64>(DEFAULT_MAX_RECENTS));
    wr(c, C_RECENTS, new_of(fbase.NSMUTABLEARRAY));
    return c;
}
public extern "C" void quasar_NSSearchFieldCell_dealloc(u64 c, u64 cmd) {
    for (u64 off = C_SEARCH; off <= C_AUTOSAVE; off = off + 8) {
        if (off == C_MAX) continue;
        if (rd(c, off) != 0) fbase.release(rd(c, off));
    }
    fields.quasar_NSTextFieldCell_dealloc(c, cmd);
}
public extern "C" u64 quasar_NSSearchFieldCell_copyWithZone(u64 c, u64 cmd, u64 zone) {
    u64 n = fields.quasar_NSTextFieldCell_copyWithZone(c, cmd, zone);
    // The buttons are the copy's own, aimed at the copy.
    for (u64 off = C_SEARCH; off <= C_CANCEL; off = off + 8) {
        u64 b = msg.send0(rd(c, off), msg.get(msg.COPY));
        if (msg.send0(b, sel("target")) == c) u64 x = msg.send1(b, sel("setTarget:"), n);
        wr(n, off, b);
    }
    wr(n, C_RECENTS, msg.send0(rd(c, C_RECENTS), sel("mutableCopy")));
    if (rd(c, C_AUTOSAVE) != 0) wr(n, C_AUTOSAVE, fbase.retain(rd(c, C_AUTOSAVE)));
    return n;
}
public extern "C" u64 quasar_NSSearchFieldCell_searchButtonCell(u64 c, u64 cmd) { return rd(c, C_SEARCH); }
public extern "C" u64 quasar_NSSearchFieldCell_cancelButtonCell(u64 c, u64 cmd) { return rd(c, C_CANCEL); }
void set_button(u64 c, u64 off, u64 b) {
    if (b != 0 && !control.is_button_cell(b)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSSearchFieldCell setSearchButtonCell:]: not an NSButtonCell");
    if (b != 0) fbase.retain(b);
    if (rd(c, off) != 0) fbase.release(rd(c, off));
    wr(c, off, b);
    control.changed(c);
}
public extern "C" void quasar_NSSearchFieldCell_setSearchButtonCell(u64 c, u64 cmd, u64 b) { set_button(c, C_SEARCH, b); }
public extern "C" void quasar_NSSearchFieldCell_setCancelButtonCell(u64 c, u64 cmd, u64 b) { set_button(c, C_CANCEL, b); }
// The buttons' actions back to their default (searchButtonCell's target
// the cell and _searchFieldSearch:; the cancel button's likewise).
public extern "C" void quasar_NSSearchFieldCell_resetSearchButtonCell(u64 c, u64 cmd) { set_button_new(c, C_SEARCH, "_searchFieldSearch:"); }
public extern "C" void quasar_NSSearchFieldCell_resetCancelButtonCell(u64 c, u64 cmd) { set_button_new(c, C_CANCEL, "_searchFieldCancel:"); }
void set_button_new(u64 c, u64 off, str action) {
    u64 b = button_cell(c, action);
    set_button(c, off, b);
    fbase.release(b);
}
public extern "C" i64 quasar_NSSearchFieldCell_maximumRecents(u64 c, u64 cmd) { return bitcast::<i64>(rd(c, C_MAX)); }
public extern "C" void quasar_NSSearchFieldCell_setMaximumRecents(u64 c, u64 cmd, i64 n) {
    wr(c, C_MAX, bitcast::<u64>(n < 0 ? 0 : n));
    trim(c);
    save(c);
}
public extern "C" u64 quasar_NSSearchFieldCell_recentSearches(u64 c, u64 cmd) { return fbase.ar(msg.send0(rd(c, C_RECENTS), msg.get(msg.COPY))); }
public extern "C" void quasar_NSSearchFieldCell_setRecentSearches(u64 c, u64 cmd, u64 a) {
    u64 m = rd(c, C_RECENTS);
    u64 x = msg.send0(m, sel("removeAllObjects"));
    u64 n = a == 0 ? 0 : msg.send0(a, msg.get(msg.COUNT));
    for (u64 i = 0; i < n; i++) {
        u64 s = msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i);
        if (s == 0 || base.type_of(s) != base.TYPE_STRING) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSSearchFieldCell setRecentSearches:]: the recent searches must be strings");
        if (!msg.send1_bool(m, sel("containsObject:"), s)) x = msg.send1(m, msg.get(msg.ADD_OBJECT), s);
    }
    trim(c);
    save(c);
}
void trim(u64 c) {
    u64 m = rd(c, C_RECENTS);
    u64 max = rd(c, C_MAX);
    while (msg.send0(m, msg.get(msg.COUNT)) > max) u64 x = msg.send0(m, sel("removeLastObject"));
}
// s becomes the most recent search.
public void add_recent(u64 c, u64 s) {
    if (s == 0 || string.length(s) == 0) return;
    u64 m = rd(c, C_RECENTS);
    u64 k = msg.send0(s, msg.get(msg.COPY));
    u64 x = msg.send1(m, msg.get(msg.REMOVE_OBJECT), k);
    x = msg.send2(m, msg.get(msg.INSERT_OBJECT_AT_INDEX), k, 0);
    fbase.release(k);
    trim(c);
    save(c);
}
u64 defaults_key(u64 name) {
    u64 k = string.empty_mutable();
    string.append_str(k, "QuasarSearchFieldRecents ");
    string.append(k, name);
    return fbase.ar(k);
}
u64 defaults() { return msg.send0(fbase.cls(fbase.NSUSERDEFAULTS), sel("standardUserDefaults")); }
void save(u64 c) {
    u64 name = rd(c, C_AUTOSAVE);
    if (name == 0) return;
    u64 a = msg.send0(rd(c, C_RECENTS), msg.get(msg.COPY));
    u64 x = msg.send2(defaults(), sel("setObject:forKey:"), a, defaults_key(name));
    fbase.release(a);
}
public extern "C" u64 quasar_NSSearchFieldCell_recentsAutosaveName(u64 c, u64 cmd) { return rd(c, C_AUTOSAVE); }
// Setting a name reads the searches saved under it (if any).
public extern "C" void quasar_NSSearchFieldCell_setRecentsAutosaveName(u64 c, u64 cmd, u64 name) {
    u64 old = rd(c, C_AUTOSAVE);
    wr(c, C_AUTOSAVE, name != 0 && string.length(name) > 0 ? msg.send0(name, msg.get(msg.COPY)) : 0);
    if (old != 0) fbase.release(old);
    if (rd(c, C_AUTOSAVE) == 0) return;
    u64 saved = msg.send1(defaults(), sel("arrayForKey:"), defaults_key(rd(c, C_AUTOSAVE)));
    if (saved != 0) {
        u64 m = rd(c, C_RECENTS);
        u64 x = msg.send0(m, sel("removeAllObjects"));
        u64 n = msg.send0(saved, msg.get(msg.COUNT));
        for (u64 i = 0; i < n; i++) {
            u64 s = msg.send1(saved, msg.get(msg.OBJECT_AT_INDEX), i);
            if (s != 0 && base.type_of(s) == base.TYPE_STRING && !msg.send1_bool(m, sel("containsObject:"), s)) x = msg.send1(m, msg.get(msg.ADD_OBJECT), s);
        }
        trim(c);
    }
}
public extern "C" u8 quasar_NSSearchFieldCell_sendsWholeSearchString(u64 c, u64 cmd) { return u8(rd(c, C_WHOLE)); }
public extern "C" void quasar_NSSearchFieldCell_setSendsWholeSearchString(u64 c, u64 cmd, u8 b) { wr(c, C_WHOLE, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSSearchFieldCell_sendsSearchStringImmediately(u64 c, u64 cmd) { return u8(rd(c, C_IMMEDIATE)); }
public extern "C" void quasar_NSSearchFieldCell_setSendsSearchStringImmediately(u64 c, u64 cmd, u8 b) { wr(c, C_IMMEDIATE, b != 0 ? 1 : 0); }

// The rectangles, in the control's bounds.
public extern "C" geometry.Rect quasar_NSSearchFieldCell_searchButtonRectForBounds(u64 c, u64 cmd, geometry.Rect b) {
    return control.rect(b.origin.x, b.origin.y, BUTTON_ROOM, b.size.height);
}
public extern "C" geometry.Rect quasar_NSSearchFieldCell_cancelButtonRectForBounds(u64 c, u64 cmd, geometry.Rect b) {
    return control.rect(b.origin.x + b.size.width - BUTTON_ROOM, b.origin.y, BUTTON_ROOM, b.size.height);
}
public extern "C" geometry.Rect quasar_NSSearchFieldCell_searchTextRectForBounds(u64 c, u64 cmd, geometry.Rect b) {
    f64 w = b.size.width - 2.0 * BUTTON_ROOM;
    return control.rect(b.origin.x + BUTTON_ROOM, b.origin.y, w < 0.0 ? 0.0 : w, b.size.height);
}

// The buttons' default actions (sent by their cells, with the button
// cell as the sender).
public extern "C" void quasar_NSSearchFieldCell_searchFieldSearch(u64 c, u64 cmd, u64 sender) {
    u64 v = rd(c, control.L_VIEW);
    if (!is_search_field(v)) return;
    u64 x = msg.send0(v, sel("validateEditing"));
    search(v, true);
    control.fire(v);
}
public extern "C" void quasar_NSSearchFieldCell_searchFieldCancel(u64 c, u64 cmd, u64 sender) {
    u64 v = rd(c, control.L_VIEW);
    if (!is_search_field(v)) return;
    u64 e = string.from_str("");
    u64 x = msg.send1(v, sel("setStringValue:"), e);
    object.release(e);
    search(v, false);
    control.fire(v);
}

// ---- NSSearchField ---------------------------------------------------------------------------------
//
// After NSTextField: +0 the pending search's timer (a CFRunLoopTimer, or
// 0), +8 1 while searching (the delegate was told it started), +16 the
// button pressed (1 search, 2 cancel; 0 none).
constexpr u64 F_TIMER = 328;
constexpr u64 F_SEARCHING = 336;
constexpr u64 F_PRESSED = 344;
constexpr u32 FIELD_SIZE = 352;
public constexpr f64 DELAY = 0.25;

u64 cell_of(u64 v) { return control.cell_of(v); }
bool search_cell(u64 v) { return is_search_cell(cell_of(v)); }

public extern "C" u64 quasar_NSSearchField_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 x = fields.quasar_NSTextField_initWithFrame(v, cmd, r);
    return v;
}
void stop_timer(u64 v) {
    u64 t = rd(v, F_TIMER);
    if (t == 0) return;
    wr(v, F_TIMER, 0);
    runloop.quasar_CFRunLoopTimerInvalidate(t);
    object.release(t);
}
public extern "C" void quasar_NSSearchField_dealloc(u64 v, u64 cmd) {
    stop_timer(v);
    fields.quasar_NSTextField_dealloc(v, cmd);
}

// Searches: the predicate binding, the delegate, the recents (commit:
// Return or the search button). The caller sends the action.
public void search(u64 v, bool commit) {
    stop_timer(v);
    u64 s = msg.send0(v, sel("stringValue"));
    bindings.searched(v, s);
    bool any = s != 0 && string.length(s) > 0;
    u64 d = msg.send0(v, sel("delegate"));
    if (any && rd(v, F_SEARCHING) == 0) {
        wr(v, F_SEARCHING, 1);
        if (d != 0 && msg.responds(d, sel("searchFieldDidStartSearching:"))) u64 x = msg.send1(d, sel("searchFieldDidStartSearching:"), v);
    } else if (!any && rd(v, F_SEARCHING) != 0) {
        wr(v, F_SEARCHING, 0);
        if (d != 0 && msg.responds(d, sel("searchFieldDidEndSearching:"))) u64 x = msg.send1(d, sel("searchFieldDidEndSearching:"), v);
    }
    if (commit && any && search_cell(v)) add_recent(cell_of(v), s);
}
extern "C" void quasar_search_timer_fired(u64 t, u64 v) {
    if (rd(v, F_TIMER) != t) return;
    search(v, false);
    control.fire(v);
}
static u64[5] TIMER_CONTEXT = {};
void start_timer(u64 v) {
    stop_timer(v);
    u64 ctx = 0;
    unsafe {
        TIMER_CONTEXT[1] = v;
        ctx = u64(addr(&TIMER_CONTEXT[0]));
    }
    u64 t = runloop.make_timer(object.quasar_CFAbsoluteTimeGetCurrent() + DELAY, 0.0, 0, base.fn_addr(quasar_search_timer_fired), ctx);
    wr(v, F_TIMER, t);
    runloop.quasar_CFRunLoopAddTimer(runloop.quasar_CFRunLoopGetMain(), t, runloop.common_modes());
}
// fields.nc's hook: 1 the text changed while edited, 2 Return (3 and 4,
// A12d's, are not the search field's).
extern "C" void quasar_search_edit_hook(u64 v, u64 what) {
    if (!is_search_field(v) || !search_cell(v) || what > 2) return;
    u64 c = cell_of(v);
    if (what == 2) {
        search(v, true);
        return;
    }
    if (rd(c, C_WHOLE) != 0) return;
    if (rd(c, C_IMMEDIATE) != 0) {
        search(v, false);
        control.fire(v);
        return;
    }
    start_timer(v);
}

// Whether the search string is not empty (the cancel button shows).
bool has_text(u64 v) {
    u64 s = msg.send0(v, sel("stringValue"));
    return s != 0 && string.length(s) > 0;
}
// The button at local point p: 1 search, 2 cancel, 0 none.
u64 button_at(u64 v, geometry.Point p) {
    if (!search_cell(v)) return 0;
    geometry.Rect b = view.bounds(v);
    if (p.y < b.origin.y || p.y >= b.origin.y + b.size.height) return 0;
    if (p.x >= b.origin.x && p.x < b.origin.x + BUTTON_ROOM) return 1;
    if (p.x >= b.origin.x + b.size.width - BUTTON_ROOM && p.x < b.origin.x + b.size.width && has_text(v)) return 2;
    return 0;
}
public extern "C" void quasar_NSSearchField_mouseDown(u64 v, u64 cmd, u64 e) {
    u64 k = control.enabled(v) ? button_at(v, control.local_point(v, e)) : 0;
    if (k == 0) {
        fields.quasar_NSTextField_mouseDown(v, cmd, e);
        return;
    }
    wr(v, F_PRESSED, k);
    view.quasar_NSView_setNeedsDisplay(v, 0, 1);
}
public extern "C" void quasar_NSSearchField_mouseDragged(u64 v, u64 cmd, u64 e) {
    if (rd(v, F_PRESSED) == 0) fields.quasar_NSTextField_mouseDragged(v, cmd, e);
}
public extern "C" void quasar_NSSearchField_mouseUp(u64 v, u64 cmd, u64 e) {
    u64 k = rd(v, F_PRESSED);
    if (k == 0) return;
    wr(v, F_PRESSED, 0);
    view.quasar_NSView_setNeedsDisplay(v, 0, 1);
    if (button_at(v, control.local_point(v, e)) != k) return;
    u64 b = rd(cell_of(v), k == 1 ? C_SEARCH : C_CANCEL);
    if (b == 0) return;
    bool sent = control.send_action(b, msg.send0(b, sel("action")), msg.send0(b, sel("target")));
}

public extern "C" void quasar_NSSearchField_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    fields.quasar_NSTextField_drawRect(v, cmd, dirty);
    u64 g = control.cg();
    if (g == 0 || !search_cell(v)) return;
    geometry.Rect b = view.bounds(v);
    u64 pressed = rd(v, F_PRESSED);
    u32 ink = control.enabled(v) ? control.P_SECONDARY : control.P_DISABLED;
    // The magnifier: a ring and a handle.
    f64 cx = b.origin.x + 9.0;
    f64 cy = b.origin.y + b.size.height / 2.0;
    bool fl = view.flipped(v);
    f64 up = fl ? -1.0 : 1.0;
    control.stroke(g, pressed == 1 ? control.P_TEXT : ink);
    bitmap.quasar_CGContextSetLineWidth(g, 1.5);
    bitmap.quasar_CGContextBeginPath(g);
    bitmap.quasar_CGContextAddEllipseInRect(g, control.rect(cx - 4.0, cy - 4.0 + up, 8.0, 8.0));
    bitmap.quasar_CGContextStrokePath(g);
    bitmap.quasar_CGContextBeginPath(g);
    bitmap.quasar_CGContextMoveToPoint(g, cx + 2.8, cy + up - 2.8 * up);
    bitmap.quasar_CGContextAddLineToPoint(g, cx + 6.0, cy + up - 6.0 * up);
    bitmap.quasar_CGContextStrokePath(g);
    // The cancel button: a cross in a filled circle, while there is text.
    if (!has_text(v)) return;
    f64 kx = b.origin.x + b.size.width - 10.0;
    control.fill(g, pressed == 2 ? control.P_TEXT : ink);
    bitmap.quasar_CGContextFillEllipseInRect(g, control.rect(kx - 6.0, cy - 6.0, 12.0, 12.0));
    control.stroke(g, control.P_SURFACE);
    bitmap.quasar_CGContextSetLineWidth(g, 1.5);
    bitmap.quasar_CGContextBeginPath(g);
    bitmap.quasar_CGContextMoveToPoint(g, kx - 2.5, cy - 2.5);
    bitmap.quasar_CGContextAddLineToPoint(g, kx + 2.5, cy + 2.5);
    bitmap.quasar_CGContextMoveToPoint(g, kx - 2.5, cy + 2.5);
    bitmap.quasar_CGContextAddLineToPoint(g, kx + 2.5, cy - 2.5);
    bitmap.quasar_CGContextStrokePath(g);
}

// The field's own copies of its cell's properties (forwarded).
u64 forward(u64 v, str s) { return msg.send0(cell_of(v), sel(s)); }
public extern "C" u64 quasar_NSSearchField_recentSearches(u64 v, u64 cmd) { return forward(v, "recentSearches"); }
public extern "C" void quasar_NSSearchField_setRecentSearches(u64 v, u64 cmd, u64 a) { u64 x = msg.send1(cell_of(v), sel("setRecentSearches:"), a); }
public extern "C" u64 quasar_NSSearchField_recentsAutosaveName(u64 v, u64 cmd) { return forward(v, "recentsAutosaveName"); }
public extern "C" void quasar_NSSearchField_setRecentsAutosaveName(u64 v, u64 cmd, u64 n) { u64 x = msg.send1(cell_of(v), sel("setRecentsAutosaveName:"), n); }
public extern "C" i64 quasar_NSSearchField_maximumRecents(u64 v, u64 cmd) { return bitcast::<i64>(forward(v, "maximumRecents")); }
public extern "C" void quasar_NSSearchField_setMaximumRecents(u64 v, u64 cmd, i64 n) { u64 x = msg.send1(cell_of(v), sel("setMaximumRecents:"), bitcast::<u64>(n)); }
public extern "C" u8 quasar_NSSearchField_sendsWholeSearchString(u64 v, u64 cmd) { return u8(forward(v, "sendsWholeSearchString") & 0xff); }
public extern "C" void quasar_NSSearchField_setSendsWholeSearchString(u64 v, u64 cmd, u8 b) { u64 x = msg.send1(cell_of(v), sel("setSendsWholeSearchString:"), u64(b)); }
public extern "C" u8 quasar_NSSearchField_sendsSearchStringImmediately(u64 v, u64 cmd) { return u8(forward(v, "sendsSearchStringImmediately") & 0xff); }
public extern "C" void quasar_NSSearchField_setSendsSearchStringImmediately(u64 v, u64 cmd, u8 b) { u64 x = msg.send1(cell_of(v), sel("setSendsSearchStringImmediately:"), u64(b)); }
public extern "C" geometry.Rect quasar_NSSearchField_searchTextBounds(u64 v, u64 cmd) { return quasar_NSSearchFieldCell_searchTextRectForBounds(cell_of(v), 0, view.bounds(v)); }
public extern "C" geometry.Rect quasar_NSSearchField_searchButtonBounds(u64 v, u64 cmd) { return quasar_NSSearchFieldCell_searchButtonRectForBounds(cell_of(v), 0, view.bounds(v)); }
public extern "C" geometry.Rect quasar_NSSearchField_cancelButtonBounds(u64 v, u64 cmd) { return quasar_NSSearchFieldCell_cancelButtonRectForBounds(cell_of(v), 0, view.bounds(v)); }

// ---- exported symbols -----------------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSSearchFieldCell";
        case 1: return "_OBJC_METACLASS_$_NSSearchFieldCell";
        case 2: return "_OBJC_CLASS_$_NSSearchField";
        default: return "_OBJC_METACLASS_$_NSSearchField";
    }
}
public u64 address(u32 i) {
    if (i >= COUNT) return 0;
    u64 c = i < 2 ? cell_class() : field_class();
    if (c == 0) return 0;
    return i % 2 == 0 ? c : classes.isa(c);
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
    u64 cell = fbase.define("NSSearchFieldCell", classes.find_class("NSTextFieldCell"), 0, CELL_SIZE);
    u64 field = fbase.define("NSSearchField", classes.find_class("NSTextField"), 0, FIELD_SIZE);
    unsafe {
        CLS[0] = cell;
        CLS[1] = field;
    }
    control.set_default_cell_class(field, cell);
    fields.set_edit_hook(base.fn_addr(quasar_search_edit_hook));

    str rect_t = "{CGRect={CGPoint=dd}{CGSize=dd}}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16";
    fbase.im(cell, "init", "@16@0:8", base.fn_addr(quasar_NSSearchFieldCell_init));
    fbase.im(cell, "dealloc", "v16@0:8", base.fn_addr(quasar_NSSearchFieldCell_dealloc));
    fbase.im(cell, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSSearchFieldCell_copyWithZone));
    getset(cell, "searchButtonCell", "setSearchButtonCell:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSearchFieldCell_searchButtonCell), base.fn_addr(quasar_NSSearchFieldCell_setSearchButtonCell));
    getset(cell, "cancelButtonCell", "setCancelButtonCell:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSearchFieldCell_cancelButtonCell), base.fn_addr(quasar_NSSearchFieldCell_setCancelButtonCell));
    fbase.im(cell, "resetSearchButtonCell", "v16@0:8", base.fn_addr(quasar_NSSearchFieldCell_resetSearchButtonCell));
    fbase.im(cell, "resetCancelButtonCell", "v16@0:8", base.fn_addr(quasar_NSSearchFieldCell_resetCancelButtonCell));
    getset(cell, "maximumRecents", "setMaximumRecents:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSearchFieldCell_maximumRecents), base.fn_addr(quasar_NSSearchFieldCell_setMaximumRecents));
    getset(cell, "recentSearches", "setRecentSearches:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSearchFieldCell_recentSearches), base.fn_addr(quasar_NSSearchFieldCell_setRecentSearches));
    getset(cell, "recentsAutosaveName", "setRecentsAutosaveName:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSearchFieldCell_recentsAutosaveName), base.fn_addr(quasar_NSSearchFieldCell_setRecentsAutosaveName));
    getset(cell, "sendsWholeSearchString", "setSendsWholeSearchString:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSearchFieldCell_sendsWholeSearchString), base.fn_addr(quasar_NSSearchFieldCell_setSendsWholeSearchString));
    getset(cell, "sendsSearchStringImmediately", "setSendsSearchStringImmediately:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSearchFieldCell_sendsSearchStringImmediately), base.fn_addr(quasar_NSSearchFieldCell_setSendsSearchStringImmediately));
    fbase.im(cell, "searchButtonRectForBounds:", rect_t, base.fn_addr(quasar_NSSearchFieldCell_searchButtonRectForBounds));
    fbase.im(cell, "cancelButtonRectForBounds:", rect_t, base.fn_addr(quasar_NSSearchFieldCell_cancelButtonRectForBounds));
    fbase.im(cell, "searchTextRectForBounds:", rect_t, base.fn_addr(quasar_NSSearchFieldCell_searchTextRectForBounds));
    fbase.im(cell, "_searchFieldSearch:", "v24@0:8@16", base.fn_addr(quasar_NSSearchFieldCell_searchFieldSearch));
    fbase.im(cell, "_searchFieldCancel:", "v24@0:8@16", base.fn_addr(quasar_NSSearchFieldCell_searchFieldCancel));

    str brect = "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8";
    fbase.im(field, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSSearchField_initWithFrame));
    fbase.im(field, "dealloc", "v16@0:8", base.fn_addr(quasar_NSSearchField_dealloc));
    fbase.im(field, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSSearchField_mouseDown));
    fbase.im(field, "mouseDragged:", "v24@0:8@16", base.fn_addr(quasar_NSSearchField_mouseDragged));
    fbase.im(field, "mouseUp:", "v24@0:8@16", base.fn_addr(quasar_NSSearchField_mouseUp));
    fbase.im(field, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSSearchField_drawRect));
    getset(field, "recentSearches", "setRecentSearches:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSearchField_recentSearches), base.fn_addr(quasar_NSSearchField_setRecentSearches));
    getset(field, "recentsAutosaveName", "setRecentsAutosaveName:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSearchField_recentsAutosaveName), base.fn_addr(quasar_NSSearchField_setRecentsAutosaveName));
    getset(field, "maximumRecents", "setMaximumRecents:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSearchField_maximumRecents), base.fn_addr(quasar_NSSearchField_setMaximumRecents));
    getset(field, "sendsWholeSearchString", "setSendsWholeSearchString:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSearchField_sendsWholeSearchString), base.fn_addr(quasar_NSSearchField_setSendsWholeSearchString));
    getset(field, "sendsSearchStringImmediately", "setSendsSearchStringImmediately:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSearchField_sendsSearchStringImmediately), base.fn_addr(quasar_NSSearchField_setSendsSearchStringImmediately));
    fbase.im(field, "searchTextBounds", brect, base.fn_addr(quasar_NSSearchField_searchTextBounds));
    fbase.im(field, "searchButtonBounds", brect, base.fn_addr(quasar_NSSearchField_searchButtonBounds));
    fbase.im(field, "cancelButtonBounds", brect, base.fn_addr(quasar_NSSearchField_cancelButtonBounds));
}
