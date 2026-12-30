// emulator.cocoa.fields: NSTextFieldCell, NSTextField,
// NSSecureTextFieldCell, NSSecureTextField, NSSlider, NSStepper and
// NSSegmentedControl (docs/FRAMEWORKS.md §7e, docs/APPKIT.md A6), from
// AppKit's documentation.
//
// Text fields: labels (labelWithString:: not editable, not selectable, no
// bezel or background) and editable fields (initWithFrame:,
// textFieldWithString:: editable, selectable, bezeled, with a background).
// The value is the cell's string. A field that is editable or selectable
// becomes first responder by a click or Tab and is then edited by the
// field editor: the text is copied, a selection and caret kept, keys
// edit it (typing, Delete and forward delete, the arrows with and without
// Shift, Command with the arrows, Home and End, Command-A, -C, -X and -V
// with the general pasteboard; the actions selectAll:, copy:, cut:,
// paste: and delete: also come through the responder chain), clicks and
// drags select (a double click a word, a triple click everything). Return
// ends the editing, sends the action and selects the text again; Tab and
// Shift-Tab end it and move to the next or previous key view; giving up
// first responder ends it. Ending the editing sets the cell's string.
// The delegate is asked control:textShouldBeginEditing: before the first
// change and control:textShouldEndEditing: before the end (NO keeps the
// field editing), and is sent controlTextDidBeginEditing:,
// controlTextDidChange: and controlTextDidEndEditing: (whose userInfo has
// NSTextMovementUserInfoKey: NSTextMovementReturn, Tab, Backtab or Other);
// the same notifications are posted on the default center. With
// sendsActionOnEndEditing the action is also sent when the editing ends
// otherwise than by Return. A secure field draws a bullet per character
// (none without echosBullets) and does not copy or cut.
//
// The field editor is the text field's own (Quasar's choice): it is not an
// NSTextView (cocoa/textview.nc), so currentEditor, the window's
// fieldEditor:forObject: and the delegate's
// control:textView:doCommandBySelector: are not provided. One line of
// text; newlines pasted become spaces; the caret does not blink; no undo
// in the field (text views have it), no input method preedit drawn
// (committed text is inserted).
//
// NSSlider: a horizontal (or, taller than wide or with vertical set,
// vertical) track from minValue to maxValue (0 and 1), the value set
// within them, a knob dragged or moved with the arrow keys (a tick mark's
// step with tick marks, else a twentieth of the range), tick marks drawn
// below (or right of) the track and, with allowsTickMarkValuesOnly, the
// value moved to the nearest; continuous by default, sending its action
// while dragged. NSStepper: the value from minValue to maxValue (0 and
// 100) by increment (1), wrapping with valueWraps; a click on the upper
// half increments, the lower decrements; the arrow keys too; autorepeat
// is kept but a held button steps once. NSSegmentedControl: segments with
// labels, images, widths (0: fitted), tags and enabled states; tracking
// select one, select any or momentary; a click selects; with the keyboard
// the left and right arrows move between segments and the space bar
// selects. NSSlider, NSStepper and NSSegmentedControl keep their state in
// the control (their cells are NSActionCells: no NSSliderCell,
// NSStepperCell or NSSegmentedCell).
//
// The look is QuasarOS's, as in emulator.cocoa.control.
@mode(controlled) module emulator.cocoa.fields;

import emulator.cocoa.bindings;
import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.pasteboard;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.graphics.line;
import emulator.libraries.cf.base;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

// 0 NSTextFieldCell, 1 NSTextField, 2 NSSecureTextFieldCell,
// 3 NSSecureTextField, 4 NSSlider, 5 NSStepper, 6 NSSegmentedControl.
constexpr u32 NCLASSES = 7;
static u64[7] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }
constexpr u32 C_TF_CELL = 0;
constexpr u32 C_TEXT_FIELD = 1;
constexpr u32 C_SECURE_CELL = 2;
constexpr u32 C_SECURE = 3;
constexpr u32 C_SLIDER = 4;
constexpr u32 C_STEPPER = 5;
constexpr u32 C_SEGMENTED = 6;

f64 getf(u64 o, u64 off) { return control.getf(o, off); }
void setf(u64 o, u64 off, f64 v) { control.setf(o, off, v); }
u64 sel(str s) { return fbase.sel(s); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return control.rect(x, y, w, h); }
void redisplay(u64 v) { view.quasar_NSView_setNeedsDisplay(v, 0, 1); }
f64 clampf(f64 x, f64 lo, f64 hi) {
    if (x < lo) return lo;
    if (x > hi) return hi;
    return x;
}

// ---- NSTextFieldCell ------------------------------------------------------------------------------
//
// After NSCell: +0 text colour, +8 background colour (retained),
// +16 drawsBackground, +24 bezel style, +32 sendsActionOnEndEditing,
// +40 1 for a secure cell, +48 1 when it does not echo bullets, +56 and
// +64 the room kept left and right of the text for a subclass's buttons
// (a search field's, cocoa/search.nc; 0 here).
constexpr u64 T_TEXT_COLOR = u64(control.CELL_SIZE) + 0;
constexpr u64 T_BG_COLOR = u64(control.CELL_SIZE) + 8;
constexpr u64 T_DRAWS_BG = u64(control.CELL_SIZE) + 16;
constexpr u64 T_BEZEL_STYLE = u64(control.CELL_SIZE) + 24;
constexpr u64 T_SENDS_ON_END = u64(control.CELL_SIZE) + 32;
constexpr u64 T_SECURE = u64(control.CELL_SIZE) + 40;
constexpr u64 T_NO_ECHO = u64(control.CELL_SIZE) + 48;
public constexpr u64 T_INSET_LEFT = u64(control.CELL_SIZE) + 56;
public constexpr u64 T_INSET_RIGHT = u64(control.CELL_SIZE) + 64;
public constexpr u32 TF_CELL_SIZE = control.CELL_SIZE + 72;

bool is_tf_cell(u64 c) { return c != 0 && fbase.kind_of(c, cls(C_TF_CELL)); }
public extern "C" u64 quasar_NSTextFieldCell_init(u64 c, u64 cmd) {
    u64 x = control.quasar_NSCell_init(c, cmd);
    base.store64(c + control.L_TAG, 0);
    return c;
}
public extern "C" u64 quasar_NSTextFieldCell_initTextCell(u64 c, u64 cmd, u64 s) {
    u64 x = quasar_NSTextFieldCell_init(c, cmd);
    control.quasar_NSCell_setStringValue(c, 0, s);
    return c;
}
public extern "C" u64 quasar_NSSecureTextFieldCell_init(u64 c, u64 cmd) {
    u64 x = quasar_NSTextFieldCell_init(c, cmd);
    base.store64(c + T_SECURE, 1);
    return c;
}
public extern "C" void quasar_NSTextFieldCell_dealloc(u64 c, u64 cmd) {
    u64 a = base.load64(c + T_TEXT_COLOR);
    if (a != 0) fbase.release(a);
    a = base.load64(c + T_BG_COLOR);
    if (a != 0) fbase.release(a);
    control.quasar_NSCell_dealloc(c, cmd);
}
public extern "C" u64 quasar_NSTextFieldCell_copyWithZone(u64 c, u64 cmd, u64 zone) {
    u64 n = control.quasar_NSCell_copyWithZone(c, cmd, zone);
    u64 a = base.load64(n + T_TEXT_COLOR);
    if (a != 0) fbase.retain(a);
    a = base.load64(n + T_BG_COLOR);
    if (a != 0) fbase.retain(a);
    return n;
}
public extern "C" u64 quasar_NSTextFieldCell_placeholderString(u64 c, u64 cmd) { return base.load64(c + control.L_PLACEHOLDER); }
public extern "C" void quasar_NSTextFieldCell_setPlaceholderString(u64 c, u64 cmd, u64 s) {
    control.swap(c, control.L_PLACEHOLDER, s, true);
    control.changed(c);
}
public extern "C" u64 quasar_NSTextFieldCell_textColor(u64 c, u64 cmd) {
    u64 k = base.load64(c + T_TEXT_COLOR);
    return k != 0 ? k : nscolor.system_color(control.P_TEXT);
}
public extern "C" void quasar_NSTextFieldCell_setTextColor(u64 c, u64 cmd, u64 k) {
    control.swap(c, T_TEXT_COLOR, k, false);
    control.changed(c);
}
public extern "C" u64 quasar_NSTextFieldCell_backgroundColor(u64 c, u64 cmd) {
    u64 k = base.load64(c + T_BG_COLOR);
    return k != 0 ? k : nscolor.system_color(control.P_SURFACE);
}
public extern "C" void quasar_NSTextFieldCell_setBackgroundColor(u64 c, u64 cmd, u64 k) {
    control.swap(c, T_BG_COLOR, k, false);
    control.changed(c);
}
public extern "C" u8 quasar_NSTextFieldCell_drawsBackground(u64 c, u64 cmd) { return u8(base.load64(c + T_DRAWS_BG)); }
public extern "C" void quasar_NSTextFieldCell_setDrawsBackground(u64 c, u64 cmd, u8 b) {
    base.store64(c + T_DRAWS_BG, b != 0 ? 1 : 0);
    control.changed(c);
}
public extern "C" u64 quasar_NSTextFieldCell_bezelStyle(u64 c, u64 cmd) { return base.load64(c + T_BEZEL_STYLE); }
public extern "C" void quasar_NSTextFieldCell_setBezelStyle(u64 c, u64 cmd, u64 s) {
    base.store64(c + T_BEZEL_STYLE, s);
    control.changed(c);
}
public extern "C" u8 quasar_NSTextFieldCell_sendsActionOnEndEditing(u64 c, u64 cmd) { return u8(base.load64(c + T_SENDS_ON_END)); }
public extern "C" void quasar_NSTextFieldCell_setSendsActionOnEndEditing(u64 c, u64 cmd, u8 b) { base.store64(c + T_SENDS_ON_END, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSSecureTextFieldCell_echosBullets(u64 c, u64 cmd) { return base.load64(c + T_NO_ECHO) == 0 ? 1 : 0; }
public extern "C" void quasar_NSSecureTextFieldCell_setEchosBullets(u64 c, u64 cmd, u8 b) {
    base.store64(c + T_NO_ECHO, b != 0 ? 0 : 1);
    control.changed(c);
}
bool framed(u64 c) { return base.load64(c + control.L_BEZELED) != 0 || base.load64(c + control.L_NOT_BORDERED) == 0 && bordered_set(c); }
// NSCell's bordered is "not not bordered"; a text field cell is bordered
// only when set so (L_NOT_BORDERED holds 2 for "bordered" here).
bool bordered_set(u64 c) { return base.load64(c + control.L_NOT_BORDERED) == 2; }
public extern "C" u8 quasar_NSTextFieldCell_isBordered(u64 c, u64 cmd) { return bordered_set(c) ? 1 : 0; }
public extern "C" void quasar_NSTextFieldCell_setBordered(u64 c, u64 cmd, u8 b) {
    base.store64(c + control.L_NOT_BORDERED, b != 0 ? 2 : 0);
    control.changed(c);
}
// The horizontal and vertical room round the text.
f64 pad_x(u64 c) { return framed(c) ? 5.0 : 2.0; }
f64 pad_y(u64 c) { return framed(c) ? 3.0 : 0.0; }
// The string shown: the value, or bullets for a secure cell.
u64 shown(u64 c, u64 s) {
    if (base.load64(c + T_SECURE) == 0) return s;
    i64 n = string.quasar_CFStringGetLength(s);
    if (base.load64(c + T_NO_ECHO) != 0) n = 0;
    u64 m = string.empty_mutable();
    for (i64 i = 0; i < n; i++) string.append_str(m, "\u{2022}");
    return fbase.ar(m);
}
public extern "C" geometry.Size quasar_NSTextFieldCell_cellSize(u64 c, u64 cmd) {
    u64 f = control.cell_font(c);
    u64 s = control.string_value(c);
    if (string.quasar_CFStringGetLength(s) == 0) {
        u64 p = base.load64(c + control.L_PLACEHOLDER);
        if (p != 0) s = p;
    }
    geometry.Size t = control.text_size(shown(c, s), f);
    geometry.Size one = control.text_size(fbase.ar(string.from_str("Ag")), f);
    return geometry.Size{t.width + 2.0 * pad_x(c) + 1.0 + getf(c, T_INSET_LEFT) + getf(c, T_INSET_RIGHT), one.height + 2.0 * pad_y(c)};
}

// ---- NSTextField and its field editor --------------------------------------------------------------
//
// After NSControl: +0 1 while edited, +8 the text being edited (a mutable
// string), +16 and +24 the selection (location, length), +32 the anchor
// a Shift extension keeps, +40 the scroll offset, +48 the delegate (not
// retained), +56 1 once the editing changed the text, +64 the text
// movement that ends it.
constexpr u64 F_EDITING = 256;
constexpr u64 F_TEXT = 264;
constexpr u64 F_SEL = 272;
constexpr u64 F_SEL_LEN = 280;
constexpr u64 F_ANCHOR = 288;
constexpr u64 F_SCROLL = 296;
constexpr u64 F_DELEGATE = 304;
constexpr u64 F_CHANGED = 312;
constexpr u64 F_MOVEMENT = 320;
public constexpr u32 TEXT_FIELD_SIZE = 328;

// NSTextMovement.
public constexpr i64 MOVE_OTHER = 0;
public constexpr i64 MOVE_RETURN = 0x10;
public constexpr i64 MOVE_TAB = 0x11;
public constexpr i64 MOVE_BACKTAB = 0x12;

public bool is_text_field(u64 v) { return v != 0 && fbase.kind_of(v, cls(C_TEXT_FIELD)); }
u64 cell(u64 v) { return control.cell_of(v); }
bool editing(u64 v) { return base.load64(v + F_EDITING) != 0; }
u64 text(u64 v) { return base.load64(v + F_TEXT); }
i64 sel_loc(u64 v) { return bitcast::<i64>(base.load64(v + F_SEL)); }
i64 sel_len(u64 v) { return bitcast::<i64>(base.load64(v + F_SEL_LEN)); }
i64 text_len(u64 v) { return string.length(text(v)); }
bool editable(u64 v) { return base.load64(cell(v) + control.L_EDITABLE) != 0; }
bool secure(u64 v) { return base.load64(cell(v) + T_SECURE) != 0; }

public extern "C" u64 quasar_NSTextField_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 x = control.quasar_NSControl_initWithFrame(v, cmd, r);
    u64 c = cell(v);
    if (c != 0) {
        base.store64(c + control.L_EDITABLE, 1);
        base.store64(c + control.L_SELECTABLE, 1);
        base.store64(c + control.L_BEZELED, 1);
        base.store64(c + T_DRAWS_BG, 1);
        if (control.quasar_NSCell_objectValue(c, 0) == 0) control.quasar_NSCell_setStringValue(c, 0, control.empty_string());
    }
    return v;
}
public extern "C" void quasar_NSTextField_dealloc(u64 v, u64 cmd) {
    u64 t = text(v);
    if (t != 0) object.release(t);
    control.quasar_NSControl_dealloc(v, cmd);
}
u64 new_field(u64 c, u64 s) {
    u64 v = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    control.quasar_NSCell_setStringValue(cell(v), 0, s);
    return v;
}
void fit(u64 v) {
    geometry.Size z = quasar_NSTextFieldCell_cellSize(cell(v), 0);
    msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), z);
}
// +labelWithString: a label: not editable or selectable, no bezel,
// border or background, sized to fit.
public extern "C" u64 quasar_NSTextField_label(u64 c, u64 cmd, u64 s) {
    u64 v = new_field(c, s);
    u64 k = cell(v);
    base.store64(k + control.L_EDITABLE, 0);
    base.store64(k + control.L_SELECTABLE, 0);
    base.store64(k + control.L_BEZELED, 0);
    base.store64(k + T_DRAWS_BG, 0);
    quasar_NSTextFieldCell_setTextColor(k, 0, nscolor.system_color(0));   // labelColor
    fit(v);
    return fbase.ar(v);
}
// +textFieldWithString: an editable field, sized to fit the string.
public extern "C" u64 quasar_NSTextField_field(u64 c, u64 cmd, u64 s) {
    u64 v = new_field(c, s);
    fit(v);
    return fbase.ar(v);
}
public extern "C" u64 quasar_NSTextField_delegate(u64 v, u64 cmd) { return base.load64(v + F_DELEGATE); }
public extern "C" void quasar_NSTextField_setDelegate(u64 v, u64 cmd, u64 d) { base.store64(v + F_DELEGATE, d); }
public extern "C" u8 quasar_NSTextField_acceptsFirstResponder(u64 v, u64 cmd) {
    u64 c = cell(v);
    if (c == 0 || !control.enabled(v) || base.load64(c + control.L_REFUSES) != 0) return 0;
    return base.load64(c + control.L_EDITABLE) != 0 || base.load64(c + control.L_SELECTABLE) != 0 ? 1 : 0;
}
// The string value: while edited, the editor's text.
public extern "C" u64 quasar_NSTextField_stringValue(u64 v, u64 cmd) {
    if (editing(v)) return fbase.ar(string.quasar_CFStringCreateCopy(0, text(v)));
    return control.quasar_NSControl_get(v, cmd);
}
public extern "C" void quasar_NSTextField_setStringValue(u64 v, u64 cmd, u64 s) {
    control.quasar_NSControl_set(v, cmd, s);
    if (editing(v)) restart(v);
}
public extern "C" void quasar_NSTextField_setObjectValue(u64 v, u64 cmd, u64 o) {
    control.quasar_NSControl_set(v, cmd, o);
    if (editing(v)) restart(v);
}
// Sets the cell's value from the editor (validateEditing). (A13b) With a
// formatter the text is converted by getObjectValue:forString:
// errorDescription:. When it cannot be converted: ending the editing
// (ask) goes to the delegate's control:didFailToFormatString:
// errorDescription:, YES taking the string as the value, NO (or no such
// method: Quasar's choice) keeping the editing and the old value;
// validateEditing and the values read while editing keep the old value
// without asking (Quasar's choice). Whether the value was taken.
bool commit(u64 v, bool ask) {
    if (!editing(v)) return true;
    u64 c = cell(v);
    u64 s = string.quasar_CFStringCreateCopy(0, text(v));
    u64 f = control.formatter_of(c);
    if (f == 0) {
        control.quasar_NSCell_setStringValue(c, 0, s);
        object.release(s);
        return true;
    }
    u64 err = 0;
    if (control.format_object(f, s, &mut err) is some(o)) {
        u64 x = msg.send1(c, sel("setObjectValue:"), o);
        object.release(s);
        return true;
    }
    bool take = false;
    u64 d = delegate_of(v);
    u64 k = sel("control:didFailToFormatString:errorDescription:");
    if (ask && d != 0 && msg.responds(d, k)) take = (msg.send3(d, k, v, s, err) & 0xff) != 0;
    if (take) u64 x = msg.send1(c, sel("setObjectValue:"), s);
    object.release(s);
    return take;
}
public extern "C" void quasar_NSTextField_validateEditing(u64 v, u64 cmd) { bool x = commit(v, false); }

// (A12d) For a subclass: whether the field is edited, the editor's text,
// and replacing it (the caret at the end; no notification).
public bool is_editing(u64 v) { return editing(v); }
public u64 editor_text(u64 v) { return text(v); }
public void set_editor_text(u64 v, u64 s) {
    u64 old = text(v);
    base.store64(v + F_TEXT, string.quasar_CFStringCreateMutableCopy(0, 0, s));
    if (old != 0) object.release(old);
    select(v, text_len(v), 0);
    base.store64(v + F_ANCHOR, bitcast::<u64>(text_len(v)));
    redisplay(v);
}

// The editor: starts with the cell's string, everything selected.
void restart(u64 v) {
    u64 old = text(v);
    u64 m = string.quasar_CFStringCreateMutableCopy(0, 0, control.editing_string(cell(v)));
    base.store64(v + F_TEXT, m);
    if (old != 0) object.release(old);
    select(v, 0, text_len(v));
    base.store64(v + F_ANCHOR, 0);
    setf(v, F_SCROLL, 0.0);
    base.store64(v + F_CHANGED, 0);
    redisplay(v);
}
public extern "C" u8 quasar_NSTextField_becomeFirstResponder(u64 v, u64 cmd) {
    if (!editing(v)) {
        base.store64(v + F_EDITING, 1);
        base.store64(v + F_MOVEMENT, 0);
        restart(v);
    }
    return 1;
}
u64 delegate_of(u64 v) { return base.load64(v + F_DELEGATE); }
bool ask_delegate(u64 v, str what) {
    u64 d = delegate_of(v);
    u64 s = sel(what);
    if (d == 0 || !msg.responds(d, s)) return true;
    return u8(msg.send2(d, s, v, 0)) != 0;
}
public extern "C" u8 quasar_NSTextField_resignFirstResponder(u64 v, u64 cmd) {
    if (!editing(v)) return 1;
    if (!ask_delegate(v, "control:textShouldEndEditing:")) return 0;
    return end_editing(v, bitcast::<i64>(base.load64(v + F_MOVEMENT))) ? 1 : 0;
}
// Ends the editing: the cell gets the text, the delegate and observers
// hear of it, and (with sendsActionOnEndEditing) the action is sent.
// (A13b) False, the field still edited, when its formatter's conversion
// failed and was not accepted.
bool end_editing(u64 v, i64 movement) {
    edit_hook(v, 4);
    if (!commit(v, true)) {
        redisplay(v);
        return false;
    }
    base.store64(v + F_EDITING, 0);
    u64 t = text(v);
    base.store64(v + F_TEXT, 0);
    if (t != 0) object.release(t);
    setf(v, F_SCROLL, 0.0);
    notify_end(v, movement);
    if (movement != MOVE_RETURN && base.load64(cell(v) + T_SENDS_ON_END) != 0) control.fire(v);
    redisplay(v);
    return true;
}

// The notifications (their names are AppKit's exported strings).
constexpr u32 N_BEGIN = 0;
constexpr u32 N_CHANGE = 1;
constexpr u32 N_END = 2;
constexpr u32 NSTRINGS = 4;   // the three names and NSTextMovementUserInfoKey
str<'static> string_value_of(u32 i) {
    switch (i) {
        case 0: return "NSControlTextDidBeginEditingNotification";
        case 1: return "NSControlTextDidChangeNotification";
        case 2: return "NSControlTextDidEndEditingNotification";
        default: return "NSTextMovement";
    }
}
str<'static> delegate_method(u32 i) {
    switch (i) {
        case 0: return "controlTextDidBeginEditing:";
        case 1: return "controlTextDidChange:";
        default: return "controlTextDidEndEditing:";
    }
}
static u64[4] STRINGS = {};
static u64[4] CELLS = {};
u64 str_at(u32 i) {
    unsafe {
        if (STRINGS[0] == 0) {
            for (u32 k = 0; k < NSTRINGS; k++) {
                u64 s = string.from_str(string_value_of(k));
                base.store32(s + 12, 0xffffffff);
                STRINGS[usize(k)] = s;
            }
        }
        return STRINGS[usize(i)];
    }
}
void notify(u64 v, u32 i, u64 info) {
    if (i != N_BEGIN) bindings.edited(v, i == N_END);
    u64 name = str_at(i);
    u64 d = delegate_of(v);
    u64 s = sel(delegate_method(i));
    if (d != 0 && msg.responds(d, s)) {
        u64 note = fnotify.make_note(name, v, info);
        u64 x = msg.send1(d, s, note);
        fbase.release(note);
    }
    fnotify.post_name(name, v, info);
}
void notify_end(u64 v, i64 movement) {
    u64 info = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 n = number.make_int(movement);
    u64 x = msg.send2(info, sel("setObject:forKey:"), n, str_at(3));
    fbase.release(n);
    notify(v, N_END, info);
    fbase.release(info);
}

// Editing operations. The selection is [loc, loc + len).
void select(u64 v, i64 loc, i64 len) {
    i64 n = text_len(v);
    i64 a = loc < 0 ? 0 : (loc > n ? n : loc);
    i64 b = a + len;
    if (b > n) b = n;
    if (b < a) b = a;
    base.store64(v + F_SEL, bitcast::<u64>(a));
    base.store64(v + F_SEL_LEN, bitcast::<u64>(b - a));
    redisplay(v);
}
// Selects from the anchor to i (a Shift extension or a drag).
void extend_to(u64 v, i64 i) {
    i64 a = bitcast::<i64>(base.load64(v + F_ANCHOR));
    if (i < a) select(v, i, a - i);
    else select(v, a, i - a);
}
void caret_to(u64 v, i64 i) {
    select(v, i, 0);
    base.store64(v + F_ANCHOR, bitcast::<u64>(sel_loc(v)));
}
// Whether a change may be made: an editable field whose delegate agrees
// (asked before the first change of an editing).
bool may_change(u64 v) {
    if (!editable(v)) {
        view.beep();
        return false;
    }
    if (base.load64(v + F_CHANGED) == 0) {
        if (!ask_delegate(v, "control:textShouldBeginEditing:")) {
            view.beep();
            return false;
        }
        base.store64(v + F_CHANGED, 1);
        notify(v, N_BEGIN, 0);
    }
    return true;
}
// Replaces the selection with s (newlines become spaces).
void replace_selection(u64 v, u64 s) {
    if (!may_change(v)) return;
    u64 ins = string.empty_mutable();
    i64 n = s == 0 ? 0 : string.length(s);
    for (i64 i = 0; i < n; i++) {
        u16 ch = string.at(s, i);
        if (ch == 10 || ch == 13) ch = 32;
        string.quasar_CFStringAppendCharacters(ins, u64(addr(&ch)), 1);
    }
    i64 loc = sel_loc(v);
    string.replace(text(v), loc, sel_len(v), ins, 0, n);
    object.release(ins);
    caret_to(v, loc + n);
    notify(v, N_CHANGE, 0);
    edit_hook(v, 1);
}
void delete_range(u64 v, i64 loc, i64 len) {
    if (len <= 0) return;
    if (!may_change(v)) return;
    u64 e = string.empty_mutable();
    string.replace(text(v), loc, len, e, 0, 0);
    object.release(e);
    caret_to(v, loc);
    notify(v, N_CHANGE, 0);
    edit_hook(v, 1);
}
// The index one character before or after i (surrogate pairs kept
// together).
public i64 step_index(u64 s, i64 i, bool forward) {
    i64 n = string.length(s);
    if (forward) {
        if (i >= n) return n;
        u16 c = string.at(s, i);
        if (c >= 0xD800 && c <= 0xDBFF && i + 1 < n) return i + 2;
        return i + 1;
    }
    if (i <= 0) return 0;
    u16 c = string.at(s, i - 1);
    if (c >= 0xDC00 && c <= 0xDFFF && i >= 2) return i - 2;
    return i - 1;
}
public bool word_unit(u16 c) {
    return c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 95 || c >= 0xC0 && c != 0x2022 && !(c >= 0xD800 && c <= 0xDFFF) && !(c >= 0x2000 && c <= 0x206F) && !(c >= 0x3000 && c <= 0x303F);
}
// The word round i: [start, end) of the letters and digits there.
public i64 word_start(u64 s, i64 i) {
    i64 k = i;
    while (k > 0 && word_unit(string.at(s, k - 1))) k--;
    return k;
}
public i64 word_end(u64 s, i64 i) {
    i64 n = string.length(s);
    i64 k = i;
    while (k < n && word_unit(string.at(s, k))) k++;
    return k;
}

// Layout: the text's rectangle, its line, offsets and hit testing.
public geometry.Rect text_rect(u64 v) {
    u64 c = cell(v);
    geometry.Rect b = view.bounds(v);
    geometry.Rect r = control.inset(b, pad_x(c), pad_y(c));
    f64 l = getf(c, T_INSET_LEFT);
    f64 w = r.size.width - l - getf(c, T_INSET_RIGHT);
    return rect(r.origin.x + l, r.origin.y, w < 0.0 ? 0.0 : w, r.size.height);
}
// (A12c) A subclass's hook, f(v, what): what 1 after the text changed
// while edited, 2 when Return is about to send the action; (A12d) 3 when
// Delete is pressed with the caret at the start and nothing selected, 4
// when the editing is about to end (by Return too, before 2).
// Each subclass adds its own (they check the field's class).
static u64[4] EDIT_HOOKS = {};
public void set_edit_hook(u64 f) {
    unsafe {
        for (usize i = 0; i < 4; i++) {
            if (EDIT_HOOKS[i] == 0 || EDIT_HOOKS[i] == f) {
                EDIT_HOOKS[i] = f;
                return;
            }
        }
    }
}
extern "C" void quasar_fields_stub_hook(u64 v, u64 what) {}
void edit_hook(u64 v, u64 what) {
    for (usize i = 0; i < 4; i++) {
        u64 h = 0;
        unsafe { h = EDIT_HOOKS[i]; }
        if (h == 0) return;
        @callconv(c) void fn(u64, u64) f = quasar_fields_stub_hook;
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut f)) = h;
            f(v, what);
        }
    }
}
u64 display_string(u64 v) { return shown(cell(v), editing(v) ? text(v) : control.string_value(cell(v))); }
u64 make_line(u64 v, u64 s) {
    u64 attrs = control.attributes(control.cell_font(cell(v)), nscolor.system_color(control.P_TEXT));
    u64 a = msg.send2(msg.send0(fbase.cls(fbase.NSATTRIBUTEDSTRING), msg.get(msg.ALLOC)), sel("initWithString:attributes:"), s, attrs);
    u64 l = line.quasar_CTLineCreateWithAttributedString(a);
    fbase.release(a);
    return l;
}
f64 offset_of(u64 v, i64 i) {
    if (i <= 0 || !line.text_ready("NSTextField")) return 0.0;
    u64 l = make_line(v, display_string(v));
    f64 x = line.quasar_CTLineGetOffsetForStringIndex(l, i, 0);
    object.release(l);
    return x;
}
i64 index_at(u64 v, geometry.Point p) {
    if (!line.text_ready("NSTextField")) return 0;
    geometry.Rect r = text_rect(v);
    u64 l = make_line(v, display_string(v));
    i64 i = line.quasar_CTLineGetStringIndexForPosition(l, geometry.Point{p.x - r.origin.x + getf(v, F_SCROLL), 0.0});
    object.release(l);
    if (i < 0) i = 0;
    if (i > text_len(v)) i = text_len(v);
    return i;
}
// Scrolls so the caret (the selection's moving end) is visible.
void scroll_to_caret(u64 v, i64 i) {
    geometry.Rect r = text_rect(v);
    f64 x = offset_of(v, i);
    f64 sc = getf(v, F_SCROLL);
    if (x - sc > r.size.width - 1.0) sc = x - r.size.width + 1.0;
    if (x < sc) sc = x;
    if (sc < 0.0) sc = 0.0;
    setf(v, F_SCROLL, sc);
}

// Keys while edited.
constexpr u16 K_UP = 0xF700;
constexpr u16 K_DOWN = 0xF701;
constexpr u16 K_LEFT = 0xF702;
constexpr u16 K_RIGHT = 0xF703;
constexpr u16 K_DELETE_FORWARD = 0xF728;
constexpr u16 K_HOME = 0xF729;
constexpr u16 K_END = 0xF72B;
void move(u64 v, i64 to, bool extend) {
    if (extend) extend_to(v, to);
    else caret_to(v, to);
    scroll_to_caret(v, to);
}
// The moving end of the selection (for Shift with the arrows).
i64 moving_end(u64 v) {
    i64 a = bitcast::<i64>(base.load64(v + F_ANCHOR));
    i64 loc = sel_loc(v);
    return a == loc ? loc + sel_len(v) : loc;
}
public extern "C" void quasar_NSTextField_keyDown(u64 v, u64 cmd, u64 e) {
    if (!editing(v)) {
        view.quasar_NSResponder_forward(v, cmd, e);
        return;
    }
    u64 chars = event.quasar_NSEvent_characters(e, 0);
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u64 flags = base.load64(e + event.E_FLAGS);
    bool shift = (flags & event.SHIFT) != 0;
    bool command = (flags & event.COMMAND) != 0;
    u16 k = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    i64 n = text_len(v);
    if (k == K_LEFT || k == K_RIGHT || k == K_UP || k == K_DOWN || k == K_HOME || k == K_END) {
        bool fwd = k == K_RIGHT || k == K_DOWN || k == K_END;
        i64 to = 0;
        if (k == K_UP || k == K_HOME || k == K_DOWN || k == K_END || command) to = fwd ? n : 0;
        else if (shift) to = step_index(text(v), moving_end(v), fwd);
        else if (sel_len(v) > 0) to = fwd ? sel_loc(v) + sel_len(v) : sel_loc(v);
        else to = step_index(text(v), sel_loc(v), fwd);
        move(v, to, shift);
        return;
    }
    if (command) {
        if (k == 97) quasar_NSTextField_selectAll(v, 0, 0);
        else if (k == 99) quasar_NSTextField_copy(v, 0, 0);
        else if (k == 120) quasar_NSTextField_cut(v, 0, 0);
        else if (k == 118) quasar_NSTextField_paste(v, 0, 0);
        else view.quasar_NSResponder_forward(v, cmd, e);
        return;
    }
    if (k == 127 || k == 8) {
        if (sel_len(v) == 0 && sel_loc(v) == 0) edit_hook(v, 3);
        if (sel_len(v) > 0) delete_range(v, sel_loc(v), sel_len(v));
        else {
            i64 a = step_index(text(v), sel_loc(v), false);
            delete_range(v, a, sel_loc(v) - a);
        }
        scroll_to_caret(v, sel_loc(v));
        return;
    }
    if (k == K_DELETE_FORWARD) {
        if (sel_len(v) > 0) delete_range(v, sel_loc(v), sel_len(v));
        else delete_range(v, sel_loc(v), step_index(text(v), sel_loc(v), true) - sel_loc(v));
        return;
    }
    if (k == 13 || k == 3) {
        // Return ends the editing and sends the action; the field goes on
        // being edited with its text selected.
        if (!ask_delegate(v, "control:textShouldEndEditing:")) return;
        if (!end_editing(v, MOVE_RETURN)) return;
        edit_hook(v, 2);
        control.fire(v);
        if (view.window_of(v) != 0 && base.load64(view.window_of(v) + view.W_FIRST) == v) {
            base.store64(v + F_EDITING, 1);
            restart(v);
        }
        return;
    }
    // Option-Tab inserts a tab (insertTabIgnoringFieldEditor:, the
    // standard binding), without moving along the key view loop.
    if (k == 9 && (flags & event.OPTION) != 0 && !shift) {
        replace_selection(v, fbase.ar(string.from_str("\t")));
        scroll_to_caret(v, sel_loc(v));
        return;
    }
    if (k == 9 || k == 0x19) {
        u64 w = view.window_of(v);
        if (w == 0) return;
        bool back = k == 0x19 || shift;
        base.store64(v + F_MOVEMENT, bitcast::<u64>(back ? MOVE_BACKTAB : MOVE_TAB));
        if (back) window.quasar_NSWindow_selectPreviousKeyView(w, 0, v);
        else window.quasar_NSWindow_selectNextKeyView(w, 0, v);
        base.store64(v + F_MOVEMENT, 0);
        return;
    }
    if ((flags & event.CONTROL) != 0 || k == 27 || k >= 0xF700 && k <= 0xF8FF || k < 32) {
        view.quasar_NSResponder_forward(v, cmd, e);
        return;
    }
    if (chars != 0 && string.length(chars) > 0) {
        replace_selection(v, chars);
        scroll_to_caret(v, sel_loc(v));
    }
}
// The editing actions (the responder chain's selectAll:, copy:, cut:,
// paste: and delete:).
public extern "C" void quasar_NSTextField_selectAll(u64 v, u64 cmd, u64 sender) {
    if (!editing(v)) {
        if (quasar_NSTextField_acceptsFirstResponder(v, 0) == 0) return;
        u64 w = view.window_of(v);
        if (w == 0 || window.quasar_NSWindow_makeFirstResponder(w, 0, v) == 0) return;
    }
    select(v, 0, text_len(v));
    base.store64(v + F_ANCHOR, 0);
}
u64 selected_text(u64 v) {
    return fbase.ar(string.quasar_CFStringCreateWithSubstring(0, text(v), string.Range{.loc = sel_loc(v), .len = sel_len(v)}));
}
public extern "C" void quasar_NSTextField_copy(u64 v, u64 cmd, u64 sender) {
    if (!editing(v) || sel_len(v) == 0 || secure(v)) {
        view.beep();
        return;
    }
    u64 pb = pasteboard.quasar_NSPasteboard_general(pasteboard.pasteboard_class(), 0);
    i64 x = pasteboard.quasar_NSPasteboard_clearContents(pb, 0);
    u8 ok = pasteboard.quasar_NSPasteboard_setString(pb, 0, selected_text(v), pasteboard.type_string(0));
}
public extern "C" void quasar_NSTextField_cut(u64 v, u64 cmd, u64 sender) {
    if (!editing(v) || sel_len(v) == 0 || secure(v) || !editable(v)) {
        view.beep();
        return;
    }
    quasar_NSTextField_copy(v, 0, sender);
    delete_range(v, sel_loc(v), sel_len(v));
}
public extern "C" void quasar_NSTextField_paste(u64 v, u64 cmd, u64 sender) {
    if (!editing(v)) return;
    u64 pb = pasteboard.quasar_NSPasteboard_general(pasteboard.pasteboard_class(), 0);
    u64 s = pasteboard.quasar_NSPasteboard_stringForType(pb, 0, pasteboard.type_string(0));
    if (s == 0) {
        view.beep();
        return;
    }
    replace_selection(v, s);
    scroll_to_caret(v, sel_loc(v));
}
public extern "C" void quasar_NSTextField_delete(u64 v, u64 cmd, u64 sender) {
    if (editing(v) && sel_len(v) > 0) delete_range(v, sel_loc(v), sel_len(v));
}
public extern "C" u8 quasar_NSTextField_respondsToEditAction(u64 v, u64 cmd, u64 s) { return editing(v) ? 1 : 0; }

// Clicks place the caret; Shift extends; a drag selects; a double click
// selects a word, a triple click everything.
public extern "C" void quasar_NSTextField_mouseDown(u64 v, u64 cmd, u64 e) {
    if (!control.enabled(v)) return;
    if (!editing(v)) {
        u64 w = view.window_of(v);
        // A label (neither editable nor selectable) passes the click on,
        // as AppKit's do (a click on a table row's label selects the row).
        if (quasar_NSTextField_acceptsFirstResponder(v, 0) == 0) {
            view.quasar_NSResponder_forward(v, cmd, e);
            return;
        }
        if (w == 0) return;
        if (window.quasar_NSWindow_makeFirstResponder(w, 0, v) == 0) return;
    }
    i64 i = index_at(v, control.local_point(v, e));
    i64 clicks = event.quasar_NSEvent_clickCount(e, 0);
    u64 flags = base.load64(e + event.E_FLAGS);
    if (clicks >= 3) {
        select(v, 0, text_len(v));
        base.store64(v + F_ANCHOR, 0);
    } else if (clicks == 2 && !secure(v)) {
        i64 a = word_start(text(v), i);
        i64 b = word_end(text(v), i);
        select(v, a, b - a);
        base.store64(v + F_ANCHOR, bitcast::<u64>(a));
    } else if ((flags & event.SHIFT) != 0) {
        extend_to(v, i);
    } else {
        caret_to(v, i);
    }
}
public extern "C" void quasar_NSTextField_mouseDragged(u64 v, u64 cmd, u64 e) {
    if (!editing(v)) return;
    i64 i = index_at(v, control.local_point(v, e));
    extend_to(v, i);
    scroll_to_caret(v, i);
}
public extern "C" void quasar_NSTextField_mouseUp(u64 v, u64 cmd, u64 e) {}

public extern "C" void quasar_NSTextField_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    u64 c = cell(v);
    if (g == 0 || c == 0) return;
    geometry.Rect b = view.bounds(v);
    bool enabled = control.enabled(v);
    if (base.load64(c + T_DRAWS_BG) != 0 || framed(c)) {
        geometry.Rect bz = control.inset(b, 1.0, 1.0);
        if (base.load64(c + T_DRAWS_BG) != 0) {
            control.fill_color(g, quasar_NSTextFieldCell_backgroundColor(c, 0));
            control.rounded(g, bz, framed(c) ? 5.0 : 0.0);
            bitmap.quasar_CGContextFillPath(g);
        }
        if (framed(c)) control.stroke_rounded(g, bz, 5.0, control.P_BORDER, 1.0);
    }
    if (editing(v) && control.shows_focus(v)) control.focus_ring(g, control.inset(b, 0.0, 0.0), 6.0);
    geometry.Rect r = text_rect(v);
    u64 font = control.cell_font(c);
    u64 color = enabled ? quasar_NSTextFieldCell_textColor(c, 0) : nscolor.system_color(control.P_DISABLED);
    if (!editing(v)) {
        u64 s = control.string_value(c);
        i64 align = bitcast::<i64>(base.load64(c + control.L_ALIGN));
        if (align == 4 || align == 3) align = 0;
        if (string.length(s) == 0) {
            u64 p = base.load64(c + control.L_PLACEHOLDER);
            if (p != 0) control.draw_text(p, font, nscolor.system_color(5), r, align);
            return;
        }
        control.draw_text(shown(c, s), font, color, r, align);
        return;
    }
    // Edited: the selection, the text from the scroll offset, the caret.
    u64 s = display_string(v);
    f64 sc = getf(v, F_SCROLL);
    geometry.Size one = control.text_size(fbase.ar(string.from_str("Ag")), font);
    f64 y = r.origin.y + (r.size.height - one.height) / 2.0;
    bitmap.quasar_CGContextSaveGState(g);
    bitmap.quasar_CGContextClipToRect(g, r);
    bool key = window.key_window() == view.window_of(v);
    if (sel_len(v) > 0) {
        f64 x0 = offset_of(v, sel_loc(v)) - sc;
        f64 x1 = offset_of(v, sel_loc(v) + sel_len(v)) - sc;
        control.fill(g, key ? 8 : 24);   // selectedTextBackgroundColor
        bitmap.quasar_CGContextFillRect(g, rect(r.origin.x + x0, y, x1 - x0, one.height));
    }
    if (string.length(s) > 0) {
        u64 attrs = control.attributes(font, color);
        textkit.quasar_NSString_drawAtPoint(s, 0, geometry.Point{r.origin.x - sc, y}, attrs);
    } else {
        u64 p = base.load64(c + control.L_PLACEHOLDER);
        if (p != 0) control.draw_text(p, font, nscolor.system_color(5), r, 0);
    }
    if (sel_len(v) == 0 && key) {
        f64 x = r.origin.x + offset_of(v, sel_loc(v)) - sc;
        f64 px = f64(i64(x)) + 0.5;
        if (px < r.origin.x + 0.5) px = r.origin.x + 0.5;
        control.stroke(g, control.P_TEXT);
        bitmap.quasar_CGContextSetLineWidth(g, 1.0);
        bitmap.quasar_CGContextBeginPath(g);
        bitmap.quasar_CGContextMoveToPoint(g, px, y);
        bitmap.quasar_CGContextAddLineToPoint(g, px, y + one.height);
        bitmap.quasar_CGContextStrokePath(g);
    }
    bitmap.quasar_CGContextRestoreGState(g);
}

// ---- NSSlider ---------------------------------------------------------------------------------
//
// After NSControl: +0 minValue, +8 maxValue, +16 vertical (0 by the
// frame, 1 horizontal, 2 vertical), +24 numberOfTickMarks,
// +32 allowsTickMarkValuesOnly, +40 altIncrementValue, +48 1 while
// dragged. The value is the cell's (a number).
constexpr u64 S_MIN = 256;
constexpr u64 S_MAX = 264;
constexpr u64 S_VERTICAL = 272;
constexpr u64 S_TICKS = 280;
constexpr u64 S_ONLY_TICKS = 288;
constexpr u64 S_ALT = 296;
constexpr u64 S_DRAGGING = 304;
constexpr u32 SLIDER_SIZE = 312;
constexpr f64 KNOB = 16.0;

// The value of a position f (0..1 along the track): within min and max,
// at the nearest tick mark when only those are allowed.
public f64 slider_value(f64 f, f64 lo, f64 hi, i64 ticks, bool only_ticks) {
    f64 v = lo + clampf(f, 0.0, 1.0) * (hi - lo);
    if (only_ticks && ticks > 0) return closest_tick(v, lo, hi, ticks);
    return v;
}
public f64 tick_value(i64 i, f64 lo, f64 hi, i64 ticks) {
    if (ticks <= 1) return lo;
    return lo + f64(i) * (hi - lo) / f64(ticks - 1);
}
public f64 closest_tick(f64 v, f64 lo, f64 hi, i64 ticks) {
    if (ticks <= 0) return v;
    if (ticks == 1) return lo;
    f64 step = (hi - lo) / f64(ticks - 1);
    if (step == 0.0) return lo;
    f64 k = (v - lo) / step + 0.5;
    i64 i = i64(k);
    if (k < 0.0) i = 0;
    if (i > ticks - 1) i = ticks - 1;
    return tick_value(i, lo, hi, ticks);
}
f64 smin(u64 v) { return getf(v, S_MIN); }
f64 smax(u64 v) { return getf(v, S_MAX); }
i64 ticks(u64 v) { return bitcast::<i64>(base.load64(v + S_TICKS)); }
bool only_ticks(u64 v) { return base.load64(v + S_ONLY_TICKS) != 0; }
f64 slider_get(u64 v) { return control.double_value(cell(v)); }
void slider_put(u64 v, f64 d) {
    f64 x = clampf(d, smin(v), smax(v));
    control.quasar_NSCell_setDoubleValue(cell(v), 0, x);
    redisplay(v);
}
public extern "C" u64 quasar_NSSlider_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 x = control.quasar_NSControl_initWithFrame(v, cmd, r);
    setf(v, S_MAX, 1.0);
    u64 c = cell(v);
    if (c != 0) {
        base.store64(c + control.L_CONTINUOUS, 1);
        control.quasar_NSCell_setDoubleValue(c, 0, 0.0);
    }
    return v;
}
public extern "C" u64 quasar_NSSlider_withValue(u64 c, u64 cmd, f64 value, f64 lo, f64 hi, u64 target, u64 action) {
    u64 v = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    setf(v, S_MIN, lo);
    setf(v, S_MAX, hi);
    slider_put(v, value);
    u64 x = msg.send1(cell(v), sel("setTarget:"), target);
    x = msg.send1(cell(v), sel("setAction:"), action);
    msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), geometry.Size{160.0, 22.0});
    return fbase.ar(v);
}
public extern "C" u64 quasar_NSSlider_withTarget(u64 c, u64 cmd, u64 target, u64 action) {
    return quasar_NSSlider_withValue(c, cmd, 0.0, 0.0, 1.0, target, action);
}
public extern "C" f64 quasar_NSSlider_doubleValue(u64 v, u64 cmd) { return slider_get(v); }
public extern "C" void quasar_NSSlider_setDoubleValue(u64 v, u64 cmd, f64 d) { slider_put(v, d); }
public extern "C" f32 quasar_NSSlider_floatValue(u64 v, u64 cmd) { return f32(slider_get(v)); }
public extern "C" void quasar_NSSlider_setFloatValue(u64 v, u64 cmd, f32 d) { slider_put(v, f64(d)); }
public extern "C" i64 quasar_NSSlider_integerValue(u64 v, u64 cmd) { return i64(slider_get(v)); }
public extern "C" void quasar_NSSlider_setIntegerValue(u64 v, u64 cmd, i64 d) { slider_put(v, f64(d)); }
public extern "C" i32 quasar_NSSlider_intValue(u64 v, u64 cmd) { return i32(slider_get(v)); }
public extern "C" void quasar_NSSlider_setIntValue(u64 v, u64 cmd, i32 d) { slider_put(v, f64(d)); }
public extern "C" void quasar_NSSlider_setObjectValue(u64 v, u64 cmd, u64 o) {
    f64 d = 0.0;
    if (o != 0 && msg.responds(o, sel("doubleValue"))) d = msg.send_ret_double(o, sel("doubleValue"));
    slider_put(v, d);
}
public extern "C" void quasar_NSSlider_setStringValue(u64 v, u64 cmd, u64 s) { quasar_NSSlider_setObjectValue(v, cmd, s); }
public extern "C" f64 quasar_NSSlider_minValue(u64 v, u64 cmd) { return smin(v); }
public extern "C" void quasar_NSSlider_setMinValue(u64 v, u64 cmd, f64 d) {
    setf(v, S_MIN, d);
    slider_put(v, slider_get(v));
}
public extern "C" f64 quasar_NSSlider_maxValue(u64 v, u64 cmd) { return smax(v); }
public extern "C" void quasar_NSSlider_setMaxValue(u64 v, u64 cmd, f64 d) {
    setf(v, S_MAX, d);
    slider_put(v, slider_get(v));
}
public extern "C" f64 quasar_NSSlider_altIncrementValue(u64 v, u64 cmd) { return getf(v, S_ALT); }
public extern "C" void quasar_NSSlider_setAltIncrementValue(u64 v, u64 cmd, f64 d) { setf(v, S_ALT, d); }
public extern "C" i64 quasar_NSSlider_numberOfTickMarks(u64 v, u64 cmd) { return ticks(v); }
public extern "C" void quasar_NSSlider_setNumberOfTickMarks(u64 v, u64 cmd, i64 n) {
    base.store64(v + S_TICKS, bitcast::<u64>(n < 0 ? 0 : n));
    if (only_ticks(v)) slider_put(v, closest_tick(slider_get(v), smin(v), smax(v), ticks(v)));
    redisplay(v);
}
public extern "C" u8 quasar_NSSlider_allowsTickMarkValuesOnly(u64 v, u64 cmd) { return only_ticks(v) ? 1 : 0; }
public extern "C" void quasar_NSSlider_setAllowsTickMarkValuesOnly(u64 v, u64 cmd, u8 b) {
    base.store64(v + S_ONLY_TICKS, b != 0 ? 1 : 0);
    if (b != 0 && ticks(v) > 0) slider_put(v, closest_tick(slider_get(v), smin(v), smax(v), ticks(v)));
}
public extern "C" f64 quasar_NSSlider_tickMarkValueAtIndex(u64 v, u64 cmd, i64 i) {
    if (i < 0 || i >= ticks(v)) fbase.raise(fbase.RANGE, "-[NSSlider tickMarkValueAtIndex:]: index out of bounds");
    return tick_value(i, smin(v), smax(v), ticks(v));
}
public extern "C" f64 quasar_NSSlider_closestTickMarkValueToValue(u64 v, u64 cmd, f64 d) {
    return ticks(v) == 0 ? d : closest_tick(d, smin(v), smax(v), ticks(v));
}
bool vertical(u64 v) {
    u64 o = base.load64(v + S_VERTICAL);
    if (o != 0) return o == 2;
    geometry.Rect b = view.bounds(v);
    return b.size.height > b.size.width;
}
public extern "C" u8 quasar_NSSlider_isVertical(u64 v, u64 cmd) { return vertical(v) ? 1 : 0; }
public extern "C" void quasar_NSSlider_setVertical(u64 v, u64 cmd, u8 b) {
    base.store64(v + S_VERTICAL, b != 0 ? 2 : 1);
    redisplay(v);
}
public extern "C" u8 quasar_NSSlider_acceptsFirstResponder(u64 v, u64 cmd) { return control.quasar_NSControl_acceptsFirstResponder(v, cmd); }
// The track: from (a) to (b) along the slider's axis, in view coordinates.
f64 track_lo(u64 v) {
    geometry.Rect r = view.bounds(v);
    return (vertical(v) ? r.origin.y : r.origin.x) + KNOB / 2.0;
}
f64 track_len(u64 v) {
    geometry.Rect r = view.bounds(v);
    f64 l = (vertical(v) ? r.size.height : r.size.width) - KNOB;
    return l > 1.0 ? l : 1.0;
}
// The position of the value along the track (0..1); a vertical slider's
// minimum is at the bottom.
f64 slider_fraction(u64 v) { return control.progress_fraction(slider_get(v), smin(v), smax(v)); }
f64 axis_fraction(u64 v, geometry.Point p) {
    f64 f = ((vertical(v) ? p.y : p.x) - track_lo(v)) / track_len(v);
    if (vertical(v) && view.flipped(v)) f = 1.0 - f;
    return f;
}
void slider_track(u64 v, u64 e, bool up) {
    f64 old = slider_get(v);
    f64 nv = slider_value(axis_fraction(v, control.local_point(v, e)), smin(v), smax(v), ticks(v), only_ticks(v));
    slider_put(v, nv);
    u64 c = cell(v);
    bool cont = base.load64(c + control.L_CONTINUOUS) != 0;
    if (cont && slider_get(v) != old || up && (!cont || slider_get(v) != old)) control.fire(v);
}
public extern "C" void quasar_NSSlider_mouseDown(u64 v, u64 cmd, u64 e) {
    if (!control.enabled(v)) return;
    base.store64(v + S_DRAGGING, 1);
    slider_track(v, e, false);
}
public extern "C" void quasar_NSSlider_mouseDragged(u64 v, u64 cmd, u64 e) {
    if (base.load64(v + S_DRAGGING) != 0) slider_track(v, e, false);
}
public extern "C" void quasar_NSSlider_mouseUp(u64 v, u64 cmd, u64 e) {
    if (base.load64(v + S_DRAGGING) == 0) return;
    base.store64(v + S_DRAGGING, 0);
    slider_track(v, e, true);
}
// The step of an arrow key: to the next tick mark with tick marks, else a
// twentieth of the range.
public f64 slider_step(f64 value, f64 lo, f64 hi, i64 ticks, bool up) {
    if (ticks > 1) {
        f64 step = (hi - lo) / f64(ticks - 1);
        f64 c = closest_tick(value, lo, hi, ticks);
        f64 n = c;
        if (up && c <= value + step / 1000000.0) n = c + step;
        if (!up && c >= value - step / 1000000.0) n = c - step;
        return clampf(n, lo, hi);
    }
    f64 d = (hi - lo) / 20.0;
    return clampf(up ? value + d : value - d, lo, hi);
}
public extern "C" void quasar_NSSlider_keyDown(u64 v, u64 cmd, u64 e) {
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u16 k = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    if (control.enabled(v) && (k == K_LEFT || k == K_RIGHT || k == K_UP || k == K_DOWN)) {
        bool up = k == K_RIGHT || k == K_UP;
        f64 old = slider_get(v);
        slider_put(v, slider_step(old, smin(v), smax(v), ticks(v), up));
        if (slider_get(v) != old) control.fire(v);
        return;
    }
    view.quasar_NSResponder_forward(v, cmd, e);
}
public extern "C" void quasar_NSSlider_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    geometry.Rect b = view.bounds(v);
    bool vert = vertical(v);
    bool enabled = control.enabled(v);
    f64 lo = track_lo(v);
    f64 len = track_len(v);
    f64 f = slider_fraction(v);
    if (vert && view.flipped(v)) f = 1.0 - f;
    f64 mid = vert ? b.origin.x + b.size.width / 2.0 : b.origin.y + b.size.height / 2.0;
    f64 pos = lo + f * len;
    geometry.Rect track = vert ? rect(mid - 2.0, lo, 4.0, len) : rect(lo, mid - 2.0, len, 4.0);
    control.fill_rounded(g, track, 2.0, control.P_TRACK);
    // The filled part: from the minimum to the knob.
    geometry.Rect done = track;
    if (vert) {
        if (view.flipped(v)) done = rect(track.origin.x, pos, 4.0, lo + len - pos);
        else done.size.height = pos - lo;
    } else {
        done.size.width = pos - lo;
    }
    if (enabled) control.fill_rounded(g, done, 2.0, control.P_ACCENT);
    i64 n = ticks(v);
    if (n > 0) {
        control.stroke(g, control.P_BORDER);
        bitmap.quasar_CGContextSetLineWidth(g, 1.0);
        bitmap.quasar_CGContextBeginPath(g);
        for (i64 i = 0; i < n; i++) {
            f64 t = n == 1 ? 0.0 : f64(i) / f64(n - 1);
            f64 p = f64(i64(lo + t * len)) + 0.5;
            if (vert) {
                bitmap.quasar_CGContextMoveToPoint(g, mid + 5.0, p);
                bitmap.quasar_CGContextAddLineToPoint(g, mid + 8.0, p);
            } else {
                f64 below = view.flipped(v) ? mid + 5.0 : mid - 5.0;
                bitmap.quasar_CGContextMoveToPoint(g, p, below);
                bitmap.quasar_CGContextAddLineToPoint(g, p, view.flipped(v) ? below + 3.0 : below - 3.0);
            }
        }
        bitmap.quasar_CGContextStrokePath(g);
    }
    geometry.Rect knob = vert ? rect(mid - KNOB / 2.0, pos - KNOB / 2.0, KNOB, KNOB) : rect(pos - KNOB / 2.0, mid - KNOB / 2.0, KNOB, KNOB);
    control.fill_rounded(g, knob, KNOB / 2.0, control.P_SURFACE);
    control.stroke_rounded(g, knob, KNOB / 2.0, control.P_BORDER, 1.0);
    if (control.shows_focus(v)) control.focus_ring(g, control.inset(knob, -2.0, -2.0), KNOB / 2.0 + 2.0);
}

// ---- NSStepper ------------------------------------------------------------------------------------
//
// After NSControl: +0 minValue, +8 maxValue, +16 increment,
// +24 valueWraps, +32 autorepeat, +40 the half pressed (1 up, 2 down).
constexpr u64 P_MIN = 256;
constexpr u64 P_MAX = 264;
constexpr u64 P_INC = 272;
constexpr u64 P_WRAPS = 280;
constexpr u64 P_AUTOREPEAT = 288;
constexpr u64 P_PRESSED = 296;
constexpr u32 STEPPER_SIZE = 304;

// The value after a step up or down: within min and max, or wrapping
// round to the other end with valueWraps.
public f64 stepper_next(f64 value, f64 inc, f64 lo, f64 hi, bool wraps, bool up) {
    f64 n = up ? value + inc : value - inc;
    if (n > hi) return wraps ? lo : hi;
    if (n < lo) return wraps ? hi : lo;
    return n;
}
f64 pget(u64 v) { return control.double_value(cell(v)); }
void pput(u64 v, f64 d) {
    control.quasar_NSCell_setDoubleValue(cell(v), 0, clampf(d, getf(v, P_MIN), getf(v, P_MAX)));
    redisplay(v);
}
public extern "C" u64 quasar_NSStepper_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 x = control.quasar_NSControl_initWithFrame(v, cmd, r);
    setf(v, P_MAX, 100.0);
    setf(v, P_INC, 1.0);
    base.store64(v + P_AUTOREPEAT, 1);
    if (cell(v) != 0) control.quasar_NSCell_setDoubleValue(cell(v), 0, 0.0);
    return v;
}
public extern "C" f64 quasar_NSStepper_doubleValue(u64 v, u64 cmd) { return pget(v); }
public extern "C" void quasar_NSStepper_setDoubleValue(u64 v, u64 cmd, f64 d) { pput(v, d); }
public extern "C" i64 quasar_NSStepper_integerValue(u64 v, u64 cmd) { return i64(pget(v)); }
public extern "C" void quasar_NSStepper_setIntegerValue(u64 v, u64 cmd, i64 d) { pput(v, f64(d)); }
public extern "C" i32 quasar_NSStepper_intValue(u64 v, u64 cmd) { return i32(pget(v)); }
public extern "C" void quasar_NSStepper_setIntValue(u64 v, u64 cmd, i32 d) { pput(v, f64(d)); }
public extern "C" f64 quasar_NSStepper_minValue(u64 v, u64 cmd) { return getf(v, P_MIN); }
public extern "C" void quasar_NSStepper_setMinValue(u64 v, u64 cmd, f64 d) { setf(v, P_MIN, d); pput(v, pget(v)); }
public extern "C" f64 quasar_NSStepper_maxValue(u64 v, u64 cmd) { return getf(v, P_MAX); }
public extern "C" void quasar_NSStepper_setMaxValue(u64 v, u64 cmd, f64 d) { setf(v, P_MAX, d); pput(v, pget(v)); }
public extern "C" f64 quasar_NSStepper_increment(u64 v, u64 cmd) { return getf(v, P_INC); }
public extern "C" void quasar_NSStepper_setIncrement(u64 v, u64 cmd, f64 d) { setf(v, P_INC, d); }
public extern "C" u8 quasar_NSStepper_valueWraps(u64 v, u64 cmd) { return u8(base.load64(v + P_WRAPS)); }
public extern "C" void quasar_NSStepper_setValueWraps(u64 v, u64 cmd, u8 b) { base.store64(v + P_WRAPS, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSStepper_autorepeat(u64 v, u64 cmd) { return u8(base.load64(v + P_AUTOREPEAT)); }
public extern "C" void quasar_NSStepper_setAutorepeat(u64 v, u64 cmd, u8 b) { base.store64(v + P_AUTOREPEAT, b != 0 ? 1 : 0); }
void stepper_step(u64 v, bool up) {
    pput(v, stepper_next(pget(v), getf(v, P_INC), getf(v, P_MIN), getf(v, P_MAX), base.load64(v + P_WRAPS) != 0, up));
    control.fire(v);
}
bool upper_half(u64 v, geometry.Point p) {
    geometry.Rect b = view.bounds(v);
    f64 mid = b.origin.y + b.size.height / 2.0;
    return view.flipped(v) ? p.y < mid : p.y >= mid;
}
public extern "C" void quasar_NSStepper_mouseDown(u64 v, u64 cmd, u64 e) {
    if (!control.enabled(v)) return;
    base.store64(v + P_PRESSED, upper_half(v, control.local_point(v, e)) ? 1 : 2);
    redisplay(v);
}
public extern "C" void quasar_NSStepper_mouseUp(u64 v, u64 cmd, u64 e) {
    u64 p = base.load64(v + P_PRESSED);
    if (p == 0) return;
    base.store64(v + P_PRESSED, 0);
    redisplay(v);
    geometry.Point q = control.local_point(v, e);
    if (control.inside(v, e) && upper_half(v, q) == (p == 1)) stepper_step(v, p == 1);
}
public extern "C" void quasar_NSStepper_mouseDragged(u64 v, u64 cmd, u64 e) {}
public extern "C" void quasar_NSStepper_keyDown(u64 v, u64 cmd, u64 e) {
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u16 k = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    if (control.enabled(v) && (k == K_UP || k == K_DOWN)) {
        stepper_step(v, k == K_UP);
        return;
    }
    view.quasar_NSResponder_forward(v, cmd, e);
}
void chevron(u64 g, f64 cx, f64 cy, bool up, bool flipped) {
    f64 d = (up != flipped) ? 2.0 : -2.0;
    bitmap.quasar_CGContextBeginPath(g);
    bitmap.quasar_CGContextMoveToPoint(g, cx - 3.5, cy - d);
    bitmap.quasar_CGContextAddLineToPoint(g, cx, cy + d);
    bitmap.quasar_CGContextAddLineToPoint(g, cx + 3.5, cy - d);
    bitmap.quasar_CGContextStrokePath(g);
}
public extern "C" void quasar_NSStepper_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    geometry.Rect b = control.inset(view.bounds(v), 1.0, 1.0);
    bool flipped = view.flipped(v);
    control.fill_rounded(g, b, 5.0, control.P_CONTROL);
    u64 p = base.load64(v + P_PRESSED);
    if (p != 0) {
        bool top = p == 1;
        f64 h = b.size.height / 2.0;
        bool upper_is_low_y = flipped;
        f64 y = (top == upper_is_low_y) ? b.origin.y : b.origin.y + h;
        bitmap.quasar_CGContextSaveGState(g);
        control.rounded(g, b, 5.0);
        bitmap.quasar_CGContextClip(g);
        control.fill(g, control.P_PRESSED);
        bitmap.quasar_CGContextFillRect(g, rect(b.origin.x, y, b.size.width, h));
        bitmap.quasar_CGContextRestoreGState(g);
    }
    control.stroke_rounded(g, b, 5.0, control.P_BORDER, 1.0);
    f64 mid = b.origin.y + b.size.height / 2.0;
    control.stroke(g, control.P_BORDER);
    bitmap.quasar_CGContextSetLineWidth(g, 1.0);
    bitmap.quasar_CGContextBeginPath(g);
    bitmap.quasar_CGContextMoveToPoint(g, b.origin.x + 3.0, f64(i64(mid)) + 0.5);
    bitmap.quasar_CGContextAddLineToPoint(g, b.origin.x + b.size.width - 3.0, f64(i64(mid)) + 0.5);
    bitmap.quasar_CGContextStrokePath(g);
    control.stroke(g, control.enabled(v) ? control.P_TEXT : control.P_DISABLED);
    bitmap.quasar_CGContextSetLineWidth(g, 1.5);
    f64 cx = b.origin.x + b.size.width / 2.0;
    f64 q = b.size.height / 4.0;
    chevron(g, cx, flipped ? mid - q : mid + q, true, flipped);
    chevron(g, cx, flipped ? mid + q : mid - q, false, flipped);
    if (control.shows_focus(v)) control.focus_ring(g, control.inset(b, -1.0, -1.0), 6.0);
}

// ---- NSSegmentedControl ---------------------------------------------------------------------------
//
// After NSControl: +0 the number of segments, +8 the segments (a buffer
// of SEG_STRIDE bytes each: label, image (retained), width, 1 when
// disabled, selected, tag), +16 trackingMode, +24 segmentStyle, +32 the
// segment pressed + 1, +40 the segment with the keyboard focus.
constexpr u64 G_COUNT = 256;
constexpr u64 G_SEGS = 264;
constexpr u64 G_TRACKING = 272;
constexpr u64 G_STYLE = 280;
constexpr u64 G_PRESSED = 288;
constexpr u64 G_FOCUS = 296;
constexpr u32 SEGMENTED_SIZE = 304;
constexpr u64 SEG_STRIDE = 48;
constexpr u64 SG_LABEL = 0;
constexpr u64 SG_IMAGE = 8;
constexpr u64 SG_WIDTH = 16;
constexpr u64 SG_DISABLED = 24;
constexpr u64 SG_SELECTED = 32;
constexpr u64 SG_TAG = 40;
public constexpr u64 SELECT_ONE = 0;
public constexpr u64 SELECT_ANY = 1;
public constexpr u64 MOMENTARY = 2;

i64 seg_count(u64 v) { return bitcast::<i64>(base.load64(v + G_COUNT)); }
u64 seg(u64 v, i64 i) { return base.load64(v + G_SEGS) + u64(i) * SEG_STRIDE; }
u64 tracking(u64 v) { return base.load64(v + G_TRACKING); }
void check_segment(u64 v, i64 i, str what) {
    if (i < 0 || i >= seg_count(v)) fbase.raise(fbase.RANGE, what);
}
public extern "C" void quasar_NSSegmentedControl_setSegmentCount(u64 v, u64 cmd, i64 n0) {
    i64 n = n0 < 0 ? 0 : n0;
    i64 old = seg_count(v);
    u64 buf = n == 0 ? 0 : base.mem_alloc(usize(u64(n) * SEG_STRIDE));
    u64 ob = base.load64(v + G_SEGS);
    for (i64 i = 0; i < n; i++) {
        u64 d = buf + u64(i) * SEG_STRIDE;
        for (u64 k = 0; k < SEG_STRIDE; k += 8) base.store64(d + k, 0);
        if (i < old) base.copy(d, ob + u64(i) * SEG_STRIDE, usize(SEG_STRIDE));
    }
    for (i64 i = n; i < old; i++) {
        u64 s = ob + u64(i) * SEG_STRIDE;
        u64 a = base.load64(s + SG_LABEL);
        if (a != 0) fbase.release(a);
        a = base.load64(s + SG_IMAGE);
        if (a != 0) fbase.release(a);
    }
    if (ob != 0) base.mem_free(ob);
    base.store64(v + G_SEGS, buf);
    base.store64(v + G_COUNT, bitcast::<u64>(n));
    if (bitcast::<i64>(base.load64(v + G_FOCUS)) >= n) base.store64(v + G_FOCUS, 0);
    redisplay(v);
}
public extern "C" i64 quasar_NSSegmentedControl_segmentCount(u64 v, u64 cmd) { return seg_count(v); }
public extern "C" void quasar_NSSegmentedControl_dealloc(u64 v, u64 cmd) {
    quasar_NSSegmentedControl_setSegmentCount(v, 0, 0);
    control.quasar_NSControl_dealloc(v, cmd);
}
public extern "C" void quasar_NSSegmentedControl_setLabel(u64 v, u64 cmd, u64 s, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl setLabel:forSegment:]: segment index out of bounds");
    control.swap(seg(v, i), SG_LABEL, s, true);
    redisplay(v);
}
public extern "C" u64 quasar_NSSegmentedControl_label(u64 v, u64 cmd, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl labelForSegment:]: segment index out of bounds");
    return base.load64(seg(v, i) + SG_LABEL);
}
public extern "C" void quasar_NSSegmentedControl_setImage(u64 v, u64 cmd, u64 img, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl setImage:forSegment:]: segment index out of bounds");
    control.swap(seg(v, i), SG_IMAGE, img, false);
    redisplay(v);
}
public extern "C" u64 quasar_NSSegmentedControl_image(u64 v, u64 cmd, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl imageForSegment:]: segment index out of bounds");
    return base.load64(seg(v, i) + SG_IMAGE);
}
public extern "C" void quasar_NSSegmentedControl_setWidth(u64 v, u64 cmd, f64 w, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl setWidth:forSegment:]: segment index out of bounds");
    setf(seg(v, i), SG_WIDTH, w < 0.0 ? 0.0 : w);
    redisplay(v);
}
public extern "C" f64 quasar_NSSegmentedControl_width(u64 v, u64 cmd, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl widthForSegment:]: segment index out of bounds");
    return getf(seg(v, i), SG_WIDTH);
}
public extern "C" void quasar_NSSegmentedControl_setEnabledFor(u64 v, u64 cmd, u8 b, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl setEnabled:forSegment:]: segment index out of bounds");
    base.store64(seg(v, i) + SG_DISABLED, b != 0 ? 0 : 1);
    redisplay(v);
}
public extern "C" u8 quasar_NSSegmentedControl_isEnabledFor(u64 v, u64 cmd, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl isEnabledForSegment:]: segment index out of bounds");
    return base.load64(seg(v, i) + SG_DISABLED) == 0 ? 1 : 0;
}
public extern "C" void quasar_NSSegmentedControl_setTagFor(u64 v, u64 cmd, i64 t, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl setTag:forSegment:]: segment index out of bounds");
    base.store64(seg(v, i) + SG_TAG, bitcast::<u64>(t));
}
public extern "C" i64 quasar_NSSegmentedControl_tagFor(u64 v, u64 cmd, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl tagForSegment:]: segment index out of bounds");
    return bitcast::<i64>(base.load64(seg(v, i) + SG_TAG));
}
// Selecting a segment: with select one, the others are deselected.
void set_selected(u64 v, i64 i, bool on) {
    if (on && tracking(v) != SELECT_ANY) {
        for (i64 k = 0; k < seg_count(v); k++) base.store64(seg(v, k) + SG_SELECTED, 0);
    }
    base.store64(seg(v, i) + SG_SELECTED, on ? 1 : 0);
    redisplay(v);
}
public extern "C" void quasar_NSSegmentedControl_setSelectedFor(u64 v, u64 cmd, u8 b, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl setSelected:forSegment:]: segment index out of bounds");
    set_selected(v, i, b != 0);
}
public extern "C" u8 quasar_NSSegmentedControl_isSelectedFor(u64 v, u64 cmd, i64 i) {
    check_segment(v, i, "-[NSSegmentedControl isSelectedForSegment:]: segment index out of bounds");
    return u8(base.load64(seg(v, i) + SG_SELECTED));
}
// selectedSegment: the selected segment (the last selected with select
// any), or -1.
public extern "C" i64 quasar_NSSegmentedControl_selectedSegment(u64 v, u64 cmd) {
    i64 found = -1;
    for (i64 k = 0; k < seg_count(v); k++) {
        if (base.load64(seg(v, k) + SG_SELECTED) != 0) {
            found = k;
            if (tracking(v) != SELECT_ANY) return k;
        }
    }
    return found;
}
public extern "C" void quasar_NSSegmentedControl_setSelectedSegment(u64 v, u64 cmd, i64 i) {
    if (i == -1) {
        for (i64 k = 0; k < seg_count(v); k++) base.store64(seg(v, k) + SG_SELECTED, 0);
        redisplay(v);
        return;
    }
    check_segment(v, i, "-[NSSegmentedControl setSelectedSegment:]: segment index out of bounds");
    set_selected(v, i, true);
}
public extern "C" u8 quasar_NSSegmentedControl_selectSegmentWithTag(u64 v, u64 cmd, i64 t) {
    for (i64 k = 0; k < seg_count(v); k++) {
        if (bitcast::<i64>(base.load64(seg(v, k) + SG_TAG)) == t) {
            set_selected(v, k, true);
            return 1;
        }
    }
    return 0;
}
public extern "C" u64 quasar_NSSegmentedControl_trackingMode(u64 v, u64 cmd) { return tracking(v); }
public extern "C" void quasar_NSSegmentedControl_setTrackingMode(u64 v, u64 cmd, u64 m) { base.store64(v + G_TRACKING, m); }
public extern "C" u64 quasar_NSSegmentedControl_segmentStyle(u64 v, u64 cmd) { return base.load64(v + G_STYLE); }
public extern "C" void quasar_NSSegmentedControl_setSegmentStyle(u64 v, u64 cmd, u64 s) { base.store64(v + G_STYLE, s); redisplay(v); }
// The natural width of segment i: its set width, else its label and
// image with 10 points each side.
f64 natural_width(u64 v, i64 i) {
    u64 s = seg(v, i);
    f64 w = getf(s, SG_WIDTH);
    if (w > 0.0) return w;
    f64 t = 0.0;
    u64 l = base.load64(s + SG_LABEL);
    if (l != 0) t = control.text_size(l, control.cell_font(cell(v))).width;
    u64 img = base.load64(s + SG_IMAGE);
    if (img != 0) t = t + control.image_size(img).width + (t > 0.0 ? 4.0 : 0.0);
    return f64(i64(t + 0.999)) + 20.0;
}
// The room each segment without a set width gets beyond its natural
// width: what total leaves after the natural widths (sum), shared among
// the free segments.
public f64 segment_extra(f64 sum, i64 free, f64 total) {
    if (total <= sum || free <= 0) return 0.0;
    return (total - sum) / f64(free);
}
// Segment i's left edge (i = the count: the right end).
f64 seg_edge(u64 v, i64 i) {
    geometry.Rect b = view.bounds(v);
    i64 n = seg_count(v);
    f64 sum = 0.0;
    i64 free = 0;
    for (i64 k = 0; k < n; k++) {
        sum += natural_width(v, k);
        if (getf(seg(v, k), SG_WIDTH) <= 0.0) free++;
    }
    f64 extra = segment_extra(sum, free, b.size.width - 2.0);
    f64 x = b.origin.x + 1.0;
    for (i64 k = 0; k < i && k < n; k++) x += natural_width(v, k) + (getf(seg(v, k), SG_WIDTH) <= 0.0 ? extra : 0.0);
    return x;
}
i64 segment_at(u64 v, geometry.Point p) {
    for (i64 k = 0; k < seg_count(v); k++) {
        if (p.x >= seg_edge(v, k) && p.x < seg_edge(v, k + 1)) return k;
    }
    return -1;
}
// The size the segments need (sizeToFit, intrinsicContentSize).
public geometry.Size segmented_size(u64 v) {
    f64 w = 2.0;
    for (i64 k = 0; k < seg_count(v); k++) w += natural_width(v, k);
    return geometry.Size{w, 24.0};
}
public extern "C" void quasar_NSSegmentedControl_sizeToFit(u64 v, u64 cmd) {
    msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), segmented_size(v));
}
// A click (or the space bar) on segment i.
void choose(u64 v, i64 i) {
    if (i < 0 || base.load64(seg(v, i) + SG_DISABLED) != 0) return;
    u64 m = tracking(v);
    if (m == SELECT_ANY) set_selected(v, i, base.load64(seg(v, i) + SG_SELECTED) == 0);
    else set_selected(v, i, true);
    control.fire(v);
    if (m == MOMENTARY) {
        base.store64(seg(v, i) + SG_SELECTED, 0);
        redisplay(v);
    }
}
public extern "C" void quasar_NSSegmentedControl_mouseDown(u64 v, u64 cmd, u64 e) {
    if (!control.enabled(v)) return;
    i64 i = segment_at(v, control.local_point(v, e));
    if (i < 0 || base.load64(seg(v, i) + SG_DISABLED) != 0) return;
    base.store64(v + G_PRESSED, bitcast::<u64>(i + 1));
    redisplay(v);
}
public extern "C" void quasar_NSSegmentedControl_mouseDragged(u64 v, u64 cmd, u64 e) {}
public extern "C" void quasar_NSSegmentedControl_mouseUp(u64 v, u64 cmd, u64 e) {
    i64 p = bitcast::<i64>(base.load64(v + G_PRESSED)) - 1;
    if (p < 0) return;
    base.store64(v + G_PRESSED, 0);
    redisplay(v);
    if (segment_at(v, control.local_point(v, e)) == p) choose(v, p);
}
public extern "C" void quasar_NSSegmentedControl_keyDown(u64 v, u64 cmd, u64 e) {
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u16 k = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    i64 n = seg_count(v);
    i64 f = bitcast::<i64>(base.load64(v + G_FOCUS));
    if (control.enabled(v) && n > 0 && (k == K_LEFT || k == K_RIGHT)) {
        i64 d = k == K_RIGHT ? 1 : -1;
        i64 nf = f + d;
        while (nf >= 0 && nf < n && base.load64(seg(v, nf) + SG_DISABLED) != 0) nf = nf + d;
        if (nf >= 0 && nf < n) {
            base.store64(v + G_FOCUS, bitcast::<u64>(nf));
            redisplay(v);
        }
        return;
    }
    if (control.enabled(v) && n > 0 && k == 32) {
        choose(v, f);
        return;
    }
    view.quasar_NSResponder_forward(v, cmd, e);
}
public extern "C" void quasar_NSSegmentedControl_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    geometry.Rect b = view.bounds(v);
    i64 n = seg_count(v);
    f64 x1 = n > 0 ? seg_edge(v, n) + 1.0 : b.origin.x + b.size.width;
    geometry.Rect outer = rect(b.origin.x + 0.5, b.origin.y + 1.0, x1 - b.origin.x - 1.0, b.size.height - 2.0);
    control.fill_rounded(g, outer, 6.0, control.P_CONTROL);
    bool en = control.enabled(v);
    u64 font = control.cell_font(cell(v));
    i64 pressed = bitcast::<i64>(base.load64(v + G_PRESSED)) - 1;
    bool focus = control.shows_focus(v);
    i64 fseg = bitcast::<i64>(base.load64(v + G_FOCUS));
    for (i64 k = 0; k < n; k++) {
        u64 s = seg(v, k);
        f64 a = seg_edge(v, k);
        f64 z = seg_edge(v, k + 1);
        geometry.Rect r = rect(a, outer.origin.y, z - a, outer.size.height);
        bool on = base.load64(s + SG_SELECTED) != 0;
        bool seg_en = en && base.load64(s + SG_DISABLED) == 0;
        bitmap.quasar_CGContextSaveGState(g);
        control.rounded(g, outer, 6.0);
        bitmap.quasar_CGContextClip(g);
        if (on) {
            control.fill(g, control.P_ACCENT);
            bitmap.quasar_CGContextFillRect(g, r);
        }
        if (k == pressed) {
            bitmap.quasar_CGContextSetAlpha(g, 0.2);
            control.fill(g, control.P_TEXT);
            bitmap.quasar_CGContextFillRect(g, r);
        }
        bitmap.quasar_CGContextRestoreGState(g);
        if (k > 0) {
            control.stroke(g, control.P_BORDER);
            bitmap.quasar_CGContextSetLineWidth(g, 1.0);
            bitmap.quasar_CGContextBeginPath(g);
            bitmap.quasar_CGContextMoveToPoint(g, f64(i64(a)) + 0.5, r.origin.y + 3.0);
            bitmap.quasar_CGContextAddLineToPoint(g, f64(i64(a)) + 0.5, r.origin.y + r.size.height - 3.0);
            bitmap.quasar_CGContextStrokePath(g);
        }
        u64 color = nscolor.system_color(on ? control.P_ON_ACCENT : (seg_en ? control.P_TEXT : control.P_DISABLED));
        u64 img = base.load64(s + SG_IMAGE);
        u64 lab = base.load64(s + SG_LABEL);
        geometry.Rect inner = control.inset(r, 10.0, 0.0);
        if (img != 0) {
            geometry.Size im = control.image_size(img);
            f64 tw = lab != 0 ? control.text_size(lab, font).width + 4.0 : 0.0;
            f64 x = inner.origin.x + (inner.size.width - im.width - tw) / 2.0;
            control.draw_image(img, rect(x, r.origin.y + (r.size.height - im.height) / 2.0, im.width, im.height), seg_en ? 1.0 : 0.5);
            if (lab != 0) control.draw_text(lab, font, color, rect(x + im.width + 4.0, r.origin.y, tw, r.size.height), 0);
        } else if (lab != 0) {
            control.draw_text(lab, font, color, inner, 2);
        }
        if (focus && k == fseg) control.focus_ring(g, control.inset(r, 1.0, 1.0), 5.0);
    }
    control.stroke_rounded(g, outer, 6.0, control.P_BORDER, 1.0);
}
public extern "C" u64 quasar_NSSegmentedControl_withLabels(u64 c, u64 cmd, u64 labels, u64 mode, u64 target, u64 action) {
    u64 v = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 n = msg.send0(labels, msg.get(msg.COUNT));
    quasar_NSSegmentedControl_setSegmentCount(v, 0, i64(n));
    for (u64 i = 0; i < n; i++) quasar_NSSegmentedControl_setLabel(v, 0, msg.send1(labels, sel("objectAtIndex:"), i), i64(i));
    base.store64(v + G_TRACKING, mode);
    u64 x = msg.send1(cell(v), sel("setTarget:"), target);
    x = msg.send1(cell(v), sel("setAction:"), action);
    quasar_NSSegmentedControl_sizeToFit(v, 0);
    return fbase.ar(v);
}
public extern "C" u64 quasar_NSSegmentedControl_withImages(u64 c, u64 cmd, u64 images, u64 mode, u64 target, u64 action) {
    u64 v = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 n = msg.send0(images, msg.get(msg.COUNT));
    quasar_NSSegmentedControl_setSegmentCount(v, 0, i64(n));
    for (u64 i = 0; i < n; i++) quasar_NSSegmentedControl_setImage(v, 0, msg.send1(images, sel("objectAtIndex:"), i), i64(i));
    base.store64(v + G_TRACKING, mode);
    u64 x = msg.send1(cell(v), sel("setTarget:"), target);
    x = msg.send1(cell(v), sel("setAction:"), action);
    quasar_NSSegmentedControl_sizeToFit(v, 0);
    return fbase.ar(v);
}

// Values read while a field is edited are the editor's (validateEditing
// first, as NSControl documents).
public extern "C" u64 quasar_NSTextField_get(u64 v, u64 cmd) {
    quasar_NSTextField_validateEditing(v, 0);
    return control.quasar_NSControl_get(v, cmd);
}
public extern "C" f64 quasar_NSTextField_getDouble(u64 v, u64 cmd) {
    quasar_NSTextField_validateEditing(v, 0);
    return control.quasar_NSControl_getDouble(v, cmd);
}
public extern "C" f32 quasar_NSTextField_floatValue(u64 v, u64 cmd) {
    quasar_NSTextField_validateEditing(v, 0);
    return control.quasar_NSControl_floatValue(v, cmd);
}

// ---- exports and installation -----------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES + NSTRINGS;
str<'static> class_name(u32 i) {
    switch (i) {
        case 0: return "NSTextFieldCell";
        case 1: return "NSTextField";
        case 2: return "NSSecureTextFieldCell";
        case 3: return "NSSecureTextField";
        case 4: return "NSSlider";
        case 5: return "NSStepper";
        default: return "NSSegmentedControl";
    }
}
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSTextFieldCell";
        case 1: return "_OBJC_CLASS_$_NSTextField";
        case 2: return "_OBJC_CLASS_$_NSSecureTextFieldCell";
        case 3: return "_OBJC_CLASS_$_NSSecureTextField";
        case 4: return "_OBJC_CLASS_$_NSSlider";
        case 5: return "_OBJC_CLASS_$_NSStepper";
        case 6: return "_OBJC_CLASS_$_NSSegmentedControl";
        case 7: return "_OBJC_METACLASS_$_NSTextFieldCell";
        case 8: return "_OBJC_METACLASS_$_NSTextField";
        case 9: return "_OBJC_METACLASS_$_NSSecureTextFieldCell";
        case 10: return "_OBJC_METACLASS_$_NSSecureTextField";
        case 11: return "_OBJC_METACLASS_$_NSSlider";
        case 12: return "_OBJC_METACLASS_$_NSStepper";
        case 13: return "_OBJC_METACLASS_$_NSSegmentedControl";
        case 14: return "_NSControlTextDidBeginEditingNotification";
        case 15: return "_NSControlTextDidChangeNotification";
        case 16: return "_NSControlTextDidEndEditingNotification";
        case 17: return "_NSTextMovementUserInfoKey";
        default: return "";
    }
}
public u64 address(u32 i) {
    if (i < NCLASSES) return cls(i);
    if (i < 2 * NCLASSES) {
        u64 c = cls(i - NCLASSES);
        return c == 0 ? 0 : classes.isa(c);
    }
    if (i < COUNT) {
        u32 k = i - 2 * NCLASSES;
        u64 s = str_at(k);
        unsafe {
            CELLS[usize(k)] = s;
            return u64(addr(&CELLS[usize(k)]));
        }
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
void events(u64 c, u64 down, u64 dragged, u64 up, u64 key, u64 draw) {
    fbase.im(c, "mouseDown:", "v24@0:8@16", down);
    fbase.im(c, "mouseDragged:", "v24@0:8@16", dragged);
    fbase.im(c, "mouseUp:", "v24@0:8@16", up);
    fbase.im(c, "keyDown:", "v24@0:8@16", key);
    fbase.im(c, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", draw);
}
public void install() {
    u64 ctl = control.cls(control.C_CONTROL);
    u64 tfcell = fbase.define("NSTextFieldCell", control.cls(control.C_ACTION_CELL), 0, TF_CELL_SIZE);
    u64 tf = fbase.define("NSTextField", ctl, 0, TEXT_FIELD_SIZE);
    u64 scell = fbase.define("NSSecureTextFieldCell", tfcell, 0, TF_CELL_SIZE);
    u64 sf = fbase.define("NSSecureTextField", tf, 0, TEXT_FIELD_SIZE);
    u64 slider = fbase.define("NSSlider", ctl, 0, SLIDER_SIZE);
    u64 stepper = fbase.define("NSStepper", ctl, 0, STEPPER_SIZE);
    u64 segmented = fbase.define("NSSegmentedControl", ctl, 0, SEGMENTED_SIZE);
    unsafe {
        CLS[0] = tfcell;
        CLS[1] = tf;
        CLS[2] = scell;
        CLS[3] = sf;
        CLS[4] = slider;
        CLS[5] = stepper;
        CLS[6] = segmented;
    }
    control.set_default_cell_class(tf, tfcell);
    control.set_default_cell_class(sf, scell);

    // NSTextFieldCell and NSSecureTextFieldCell.
    fbase.im(tfcell, "init", "@16@0:8", base.fn_addr(quasar_NSTextFieldCell_init));
    fbase.im(tfcell, "initTextCell:", "@24@0:8@16", base.fn_addr(quasar_NSTextFieldCell_initTextCell));
    fbase.im(tfcell, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTextFieldCell_dealloc));
    fbase.im(tfcell, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSTextFieldCell_copyWithZone));
    getset(tfcell, "placeholderString", "setPlaceholderString:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextFieldCell_placeholderString), base.fn_addr(quasar_NSTextFieldCell_setPlaceholderString));
    getset(tfcell, "textColor", "setTextColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextFieldCell_textColor), base.fn_addr(quasar_NSTextFieldCell_setTextColor));
    getset(tfcell, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextFieldCell_backgroundColor), base.fn_addr(quasar_NSTextFieldCell_setBackgroundColor));
    getset(tfcell, "drawsBackground", "setDrawsBackground:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTextFieldCell_drawsBackground), base.fn_addr(quasar_NSTextFieldCell_setDrawsBackground));
    getset(tfcell, "bezelStyle", "setBezelStyle:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSTextFieldCell_bezelStyle), base.fn_addr(quasar_NSTextFieldCell_setBezelStyle));
    getset(tfcell, "isBordered", "setBordered:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTextFieldCell_isBordered), base.fn_addr(quasar_NSTextFieldCell_setBordered));
    getset(tfcell, "sendsActionOnEndEditing", "setSendsActionOnEndEditing:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTextFieldCell_sendsActionOnEndEditing), base.fn_addr(quasar_NSTextFieldCell_setSendsActionOnEndEditing));
    fbase.im(tfcell, "cellSize", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSTextFieldCell_cellSize));
    fbase.im(scell, "init", "@16@0:8", base.fn_addr(quasar_NSSecureTextFieldCell_init));
    getset(scell, "echosBullets", "setEchosBullets:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSecureTextFieldCell_echosBullets), base.fn_addr(quasar_NSSecureTextFieldCell_setEchosBullets));

    // NSTextField.
    u64 g = base.fn_addr(control.quasar_NSControl_get);
    u64 s = base.fn_addr(control.quasar_NSControl_set);
    fbase.cm(tf, "labelWithString:", "@24@0:8@16", base.fn_addr(quasar_NSTextField_label));
    fbase.cm(tf, "textFieldWithString:", "@24@0:8@16", base.fn_addr(quasar_NSTextField_field));
    fbase.im(tf, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTextField_initWithFrame));
    fbase.im(tf, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTextField_dealloc));
    getset(tf, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextField_delegate), base.fn_addr(quasar_NSTextField_setDelegate));
    getset(tf, "placeholderString", "setPlaceholderString:", "@16@0:8", "v24@0:8@16", g, s);
    getset(tf, "textColor", "setTextColor:", "@16@0:8", "v24@0:8@16", g, s);
    getset(tf, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", g, s);
    getset(tf, "drawsBackground", "setDrawsBackground:", "c16@0:8", "v20@0:8c16", g, s);
    getset(tf, "bezelStyle", "setBezelStyle:", "Q16@0:8", "v24@0:8Q16", g, s);
    getset(tf, "isBezeled", "setBezeled:", "c16@0:8", "v20@0:8c16", g, s);
    getset(tf, "isBordered", "setBordered:", "c16@0:8", "v20@0:8c16", g, s);
    getset(tf, "isEditable", "setEditable:", "c16@0:8", "v20@0:8c16", g, s);
    getset(tf, "isSelectable", "setSelectable:", "c16@0:8", "v20@0:8c16", g, s);
    u64 tg = base.fn_addr(quasar_NSTextField_get);
    getset(tf, "stringValue", "setStringValue:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextField_stringValue), base.fn_addr(quasar_NSTextField_setStringValue));
    getset(tf, "objectValue", "setObjectValue:", "@16@0:8", "v24@0:8@16", tg, base.fn_addr(quasar_NSTextField_setObjectValue));
    fbase.im(tf, "integerValue", "q16@0:8", tg);
    fbase.im(tf, "intValue", "i16@0:8", tg);
    fbase.im(tf, "doubleValue", "d16@0:8", base.fn_addr(quasar_NSTextField_getDouble));
    fbase.im(tf, "floatValue", "f16@0:8", base.fn_addr(quasar_NSTextField_floatValue));
    fbase.im(tf, "validateEditing", "v16@0:8", base.fn_addr(quasar_NSTextField_validateEditing));
    fbase.im(tf, "acceptsFirstResponder", "c16@0:8", base.fn_addr(quasar_NSTextField_acceptsFirstResponder));
    fbase.im(tf, "becomeFirstResponder", "c16@0:8", base.fn_addr(quasar_NSTextField_becomeFirstResponder));
    fbase.im(tf, "resignFirstResponder", "c16@0:8", base.fn_addr(quasar_NSTextField_resignFirstResponder));
    fbase.im(tf, "selectAll:", "v24@0:8@16", base.fn_addr(quasar_NSTextField_selectAll));
    fbase.im(tf, "copy:", "v24@0:8@16", base.fn_addr(quasar_NSTextField_copy));
    fbase.im(tf, "cut:", "v24@0:8@16", base.fn_addr(quasar_NSTextField_cut));
    fbase.im(tf, "paste:", "v24@0:8@16", base.fn_addr(quasar_NSTextField_paste));
    fbase.im(tf, "delete:", "v24@0:8@16", base.fn_addr(quasar_NSTextField_delete));
    events(tf, base.fn_addr(quasar_NSTextField_mouseDown), base.fn_addr(quasar_NSTextField_mouseDragged), base.fn_addr(quasar_NSTextField_mouseUp),
           base.fn_addr(quasar_NSTextField_keyDown), base.fn_addr(quasar_NSTextField_drawRect));

    // NSSlider.
    fbase.cm(slider, "sliderWithTarget:action:", "@32@0:8@16:24", base.fn_addr(quasar_NSSlider_withTarget));
    fbase.cm(slider, "sliderWithValue:minValue:maxValue:target:action:", "@56@0:8d16d24d32@40:48", base.fn_addr(quasar_NSSlider_withValue));
    fbase.im(slider, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSSlider_initWithFrame));
    getset(slider, "doubleValue", "setDoubleValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSSlider_doubleValue), base.fn_addr(quasar_NSSlider_setDoubleValue));
    getset(slider, "floatValue", "setFloatValue:", "f16@0:8", "v20@0:8f16", base.fn_addr(quasar_NSSlider_floatValue), base.fn_addr(quasar_NSSlider_setFloatValue));
    getset(slider, "integerValue", "setIntegerValue:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSlider_integerValue), base.fn_addr(quasar_NSSlider_setIntegerValue));
    getset(slider, "intValue", "setIntValue:", "i16@0:8", "v20@0:8i16", base.fn_addr(quasar_NSSlider_intValue), base.fn_addr(quasar_NSSlider_setIntValue));
    fbase.im(slider, "setObjectValue:", "v24@0:8@16", base.fn_addr(quasar_NSSlider_setObjectValue));
    fbase.im(slider, "setStringValue:", "v24@0:8@16", base.fn_addr(quasar_NSSlider_setStringValue));
    getset(slider, "minValue", "setMinValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSSlider_minValue), base.fn_addr(quasar_NSSlider_setMinValue));
    getset(slider, "maxValue", "setMaxValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSSlider_maxValue), base.fn_addr(quasar_NSSlider_setMaxValue));
    getset(slider, "altIncrementValue", "setAltIncrementValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSSlider_altIncrementValue), base.fn_addr(quasar_NSSlider_setAltIncrementValue));
    getset(slider, "numberOfTickMarks", "setNumberOfTickMarks:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSlider_numberOfTickMarks), base.fn_addr(quasar_NSSlider_setNumberOfTickMarks));
    getset(slider, "allowsTickMarkValuesOnly", "setAllowsTickMarkValuesOnly:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSlider_allowsTickMarkValuesOnly), base.fn_addr(quasar_NSSlider_setAllowsTickMarkValuesOnly));
    fbase.im(slider, "tickMarkValueAtIndex:", "d24@0:8q16", base.fn_addr(quasar_NSSlider_tickMarkValueAtIndex));
    fbase.im(slider, "closestTickMarkValueToValue:", "d24@0:8d16", base.fn_addr(quasar_NSSlider_closestTickMarkValueToValue));
    getset(slider, "isVertical", "setVertical:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSlider_isVertical), base.fn_addr(quasar_NSSlider_setVertical));
    events(slider, base.fn_addr(quasar_NSSlider_mouseDown), base.fn_addr(quasar_NSSlider_mouseDragged), base.fn_addr(quasar_NSSlider_mouseUp),
           base.fn_addr(quasar_NSSlider_keyDown), base.fn_addr(quasar_NSSlider_drawRect));

    // NSStepper.
    fbase.im(stepper, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSStepper_initWithFrame));
    getset(stepper, "doubleValue", "setDoubleValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStepper_doubleValue), base.fn_addr(quasar_NSStepper_setDoubleValue));
    getset(stepper, "integerValue", "setIntegerValue:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSStepper_integerValue), base.fn_addr(quasar_NSStepper_setIntegerValue));
    getset(stepper, "intValue", "setIntValue:", "i16@0:8", "v20@0:8i16", base.fn_addr(quasar_NSStepper_intValue), base.fn_addr(quasar_NSStepper_setIntValue));
    getset(stepper, "minValue", "setMinValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStepper_minValue), base.fn_addr(quasar_NSStepper_setMinValue));
    getset(stepper, "maxValue", "setMaxValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStepper_maxValue), base.fn_addr(quasar_NSStepper_setMaxValue));
    getset(stepper, "increment", "setIncrement:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStepper_increment), base.fn_addr(quasar_NSStepper_setIncrement));
    getset(stepper, "valueWraps", "setValueWraps:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSStepper_valueWraps), base.fn_addr(quasar_NSStepper_setValueWraps));
    getset(stepper, "autorepeat", "setAutorepeat:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSStepper_autorepeat), base.fn_addr(quasar_NSStepper_setAutorepeat));
    events(stepper, base.fn_addr(quasar_NSStepper_mouseDown), base.fn_addr(quasar_NSStepper_mouseDragged), base.fn_addr(quasar_NSStepper_mouseUp),
           base.fn_addr(quasar_NSStepper_keyDown), base.fn_addr(quasar_NSStepper_drawRect));

    // NSSegmentedControl.
    fbase.cm(segmented, "segmentedControlWithLabels:trackingMode:target:action:", "@48@0:8@16Q24@32:40", base.fn_addr(quasar_NSSegmentedControl_withLabels));
    fbase.cm(segmented, "segmentedControlWithImages:trackingMode:target:action:", "@48@0:8@16Q24@32:40", base.fn_addr(quasar_NSSegmentedControl_withImages));
    fbase.im(segmented, "dealloc", "v16@0:8", base.fn_addr(quasar_NSSegmentedControl_dealloc));
    getset(segmented, "segmentCount", "setSegmentCount:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_segmentCount), base.fn_addr(quasar_NSSegmentedControl_setSegmentCount));
    getset(segmented, "selectedSegment", "setSelectedSegment:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_selectedSegment), base.fn_addr(quasar_NSSegmentedControl_setSelectedSegment));
    fbase.im(segmented, "selectSegmentWithTag:", "c24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_selectSegmentWithTag));
    fbase.im(segmented, "setLabel:forSegment:", "v32@0:8@16q24", base.fn_addr(quasar_NSSegmentedControl_setLabel));
    fbase.im(segmented, "labelForSegment:", "@24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_label));
    fbase.im(segmented, "setImage:forSegment:", "v32@0:8@16q24", base.fn_addr(quasar_NSSegmentedControl_setImage));
    fbase.im(segmented, "imageForSegment:", "@24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_image));
    fbase.im(segmented, "setWidth:forSegment:", "v32@0:8d16q24", base.fn_addr(quasar_NSSegmentedControl_setWidth));
    fbase.im(segmented, "widthForSegment:", "d24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_width));
    fbase.im(segmented, "setEnabled:forSegment:", "v28@0:8c16q20", base.fn_addr(quasar_NSSegmentedControl_setEnabledFor));
    fbase.im(segmented, "isEnabledForSegment:", "c24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_isEnabledFor));
    fbase.im(segmented, "setSelected:forSegment:", "v28@0:8c16q20", base.fn_addr(quasar_NSSegmentedControl_setSelectedFor));
    fbase.im(segmented, "isSelectedForSegment:", "c24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_isSelectedFor));
    fbase.im(segmented, "setTag:forSegment:", "v32@0:8q16q24", base.fn_addr(quasar_NSSegmentedControl_setTagFor));
    fbase.im(segmented, "tagForSegment:", "q24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_tagFor));
    getset(segmented, "trackingMode", "setTrackingMode:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSSegmentedControl_trackingMode), base.fn_addr(quasar_NSSegmentedControl_setTrackingMode));
    getset(segmented, "segmentStyle", "setSegmentStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSegmentedControl_segmentStyle), base.fn_addr(quasar_NSSegmentedControl_setSegmentStyle));
    fbase.im(segmented, "sizeToFit", "v16@0:8", base.fn_addr(quasar_NSSegmentedControl_sizeToFit));
    events(segmented, base.fn_addr(quasar_NSSegmentedControl_mouseDown), base.fn_addr(quasar_NSSegmentedControl_mouseDragged), base.fn_addr(quasar_NSSegmentedControl_mouseUp),
           base.fn_addr(quasar_NSSegmentedControl_keyDown), base.fn_addr(quasar_NSSegmentedControl_drawRect));
}
