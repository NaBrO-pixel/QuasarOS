// emulator.cocoa.control: NSCell, NSActionCell, NSButtonCell, NSControl,
// NSButton, NSBox, NSImageView and NSProgressIndicator (docs/FRAMEWORKS.md
// §7e, docs/APPKIT.md A6), from AppKit's documentation.
//
// A control keeps its value, state and settings in its cell (cell,
// setCell:; +cellClass makes the one initWithFrame: creates): NSControl's
// accessors (objectValue, stringValue, intValue, integerValue,
// doubleValue, floatValue, enabled, font, alignment, continuous) are the
// cell's. An NSActionCell also keeps the target, action and tag; a plain
// NSCell has no target or action and a tag of -1. Changing a cell redraws
// its control view.
//
// Target and action: sendAction:to: goes through NSApp's
// sendAction:to:from: (a nil target: the first responder chain), or,
// without an NSApplication, straight to the target. A control sends its
// action when it is clicked (the mouse released inside it) and, for
// buttons, when performClick: is sent (the space bar on a button that is
// first responder, or its key equivalent).
//
// Buttons (NSButton, NSButtonCell): the button types change the state on
// a click as AppKit documents: momentary types keep it; push on/push off,
// toggle and on/off toggle it; switches (check boxes) go to the next state
// (on, off, and with allowsMixedState mixed); radio buttons turn on, and
// turn off the radio buttons with the same superview and action (as on
// macOS 10.8 and later). keyEquivalent with keyEquivalentModifierMask is
// matched by performKeyEquivalent: (Return for a default button; Escape
// for a cancel button), the window offering keys nothing else took.
//
// The look is QuasarOS's (DESKTOP.md DD-6), not Aqua: rounded bezels in
// the palette's control and border colours, the accent colour for default
// buttons, selected check boxes and radio buttons and progress, and a
// focus ring in keyboardFocusIndicatorColor round the first responder of
// the key window. Colours follow the view's effective appearance (light
// and dark). Bezels are drawn inside the frame, leaving room for the
// focus ring.
//
// Focus: buttons and other controls that are not edited join the key view
// loop (Tab) but a click does not make them first responder, as on macOS
// without full keyboard access; refusesFirstResponder keeps them out of
// the loop.
//
// NSBox: a title above a rounded border (primary), a line (separator), or
// custom colours, width and radius; its content view fills the border
// less contentViewMargins. NSImageView draws its image scaled by
// imageScaling and aligned by imageAlignment. NSProgressIndicator: a bar
// (determinate: minValue to maxValue; indeterminate: a stripe) or a
// spinning style (a ring of ticks); startAnimation: and stopAnimation: set
// isAnimating and, with displayedWhenStopped NO, whether it is shown. The
// drawing does not move: no animation frames are drawn (Quasar's choice).
//
// Not done (planned or left out): NSCell's drawing methods
// (drawWithFrame:inView: and the rest: controls draw themselves), cell
// editing (A6b's field editor is the control's; NSMatrix, A12d, draws its
// cells with draw_button_focus), attributed
// titles, sound, the small and mini control sizes (controlSize is kept;
// regular is drawn), the bezel styles' own shapes (all draw the rounded
// bezel; NSBezelStyleInline and the borderless styles draw none).
@mode(controlled) module emulator.cocoa.control;
import emulator.cocoa.application;
import emulator.cocoa.bindings;
import emulator.cocoa.event;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.nsimage;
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
import emulator.objc.fgeometry;
import emulator.objc.nsobject;

extern "C" { f64 sin(f64 x); f64 cos(f64 x); }

// 0 NSCell, 1 NSActionCell, 2 NSButtonCell, 3 NSControl, 4 NSButton,
// 5 NSBox, 6 NSImageView, 7 NSProgressIndicator.
constexpr u32 NCLASSES = 8;
static u64[8] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }
public constexpr u32 C_CELL = 0;
public constexpr u32 C_ACTION_CELL = 1;
public constexpr u32 C_BUTTON_CELL = 2;
public constexpr u32 C_CONTROL = 3;
public constexpr u32 C_BUTTON = 4;
public constexpr u32 C_BOX = 5;
public constexpr u32 C_IMAGE_VIEW = 6;
public constexpr u32 C_PROGRESS = 7;

public f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
public void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
public u64 sel(str s) { return fbase.sel(s); }
public geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
public geometry.Rect inset(geometry.Rect r, f64 dx, f64 dy) {
    return rect(r.origin.x + dx, r.origin.y + dy, r.size.width - 2.0 * dx, r.size.height - 2.0 * dy);
}
// Sets a retained (or copied) object at o+off; the old one is released.
public void swap(u64 o, u64 off, u64 v, bool copy) {
    u64 old = base.load64(o + off);
    if (old == v && !copy) return;
    u64 n = 0;
    if (v != 0) n = copy && msg.responds(v, sel("copyWithZone:")) ? msg.send1(v, sel("copyWithZone:"), 0) : fbase.retain(v);
    base.store64(o + off, n);
    if (old != 0) fbase.release(old);
}
public bool is_string(u64 o) { return o != 0 && base.type_of(o) == base.TYPE_STRING; }
public bool is_number(u64 o) { return o != 0 && base.type_of(o) == base.TYPE_NUMBER; }
public u64 empty_string() { return fbase.ar(string.from_str("")); }

// ---- NSCell -----------------------------------------------------------------------------------
//
// +8 objectValue (copied), +16 state, +24 1 when disabled, +32 font,
// +40 alignment, +48 tag, +56 target (not retained), +64 action,
// +72 image, +80 the button type, +88 the control view (not retained),
// +96 highlighted, +104 continuous, +112 editable, +120 selectable,
// +128 1 when not bordered, +136 bezeled, +144 alternate title,
// +152 allowsMixedState, +160 key equivalent, +168 its modifier mask,
// +176 bezel style, +184 image position, +192 represented object,
// +200 the cell type, +208 1 when the title was set, +216 placeholder
// string, +224 title, +232 control size, +240 1 when it refuses first
// responder.
public constexpr u64 L_VALUE = 8;
public constexpr u64 L_STATE = 16;
public constexpr u64 L_DISABLED = 24;
public constexpr u64 L_FONT = 32;
public constexpr u64 L_ALIGN = 40;
public constexpr u64 L_TAG = 48;
public constexpr u64 L_TARGET = 56;
public constexpr u64 L_ACTION = 64;
public constexpr u64 L_IMAGE = 72;
public constexpr u64 L_BUTTON_TYPE = 80;
public constexpr u64 L_VIEW = 88;
public constexpr u64 L_HIGHLIGHTED = 96;
public constexpr u64 L_CONTINUOUS = 104;
public constexpr u64 L_EDITABLE = 112;
public constexpr u64 L_SELECTABLE = 120;
public constexpr u64 L_NOT_BORDERED = 128;
public constexpr u64 L_BEZELED = 136;
public constexpr u64 L_ALT_TITLE = 144;
public constexpr u64 L_MIXED = 152;
public constexpr u64 L_KEY = 160;
public constexpr u64 L_KEY_MASK = 168;
public constexpr u64 L_BEZEL_STYLE = 176;
public constexpr u64 L_IMAGE_POSITION = 184;
public constexpr u64 L_REPRESENTED = 192;
public constexpr u64 L_TYPE = 200;
public constexpr u64 L_TITLE_SET = 208;
public constexpr u64 L_PLACEHOLDER = 216;
public constexpr u64 L_TITLE = 224;
public constexpr u64 L_SIZE = 232;
public constexpr u64 L_REFUSES = 240;
public constexpr u64 L_FORMATTER = 248;   // (A13b) retained
public constexpr u32 CELL_SIZE = 256;

// The state values.
public constexpr i64 MIXED = -1;
public constexpr i64 OFF = 0;
public constexpr i64 ON = 1;

// Something about the cell changed: its control redraws.
// A cell's value or look changed: its control redraws, and its intrinsic
// size may differ (cocoa/layout.nc).
public void changed(u64 c) {
    u64 v = base.load64(c + L_VIEW);
    if (v != 0) {
        view.quasar_NSView_setNeedsDisplay(v, 0, 1);
        u64 x = msg.send0(v, sel("invalidateIntrinsicContentSize"));
    }
}
public bool is_button_cell(u64 c) { return c != 0 && cls(C_BUTTON_CELL) != 0 && fbase.kind_of(c, cls(C_BUTTON_CELL)); }
public bool is_action_cell(u64 c) { return c != 0 && cls(C_ACTION_CELL) != 0 && fbase.kind_of(c, cls(C_ACTION_CELL)); }

public extern "C" u64 quasar_NSCell_init(u64 c, u64 cmd) {
    base.store64(c + L_TAG, bitcast::<u64>(i64(-1)));
    base.store64(c + L_ALIGN, 4);   // NSTextAlignmentNatural
    base.store64(c + L_TYPE, 1);    // NSTextCellType
    base.store64(c + L_SELECTABLE, 0);
    return c;
}
public extern "C" u64 quasar_NSCell_initTextCell(u64 c, u64 cmd, u64 s) {
    u64 x = msg.send0(c, msg.get(msg.INIT));
    if (x == 0) return 0;
    if (is_button_cell(x)) quasar_NSCell_setTitle(x, 0, s);
    else swap(x, L_VALUE, s, true);
    return x;
}
public extern "C" u64 quasar_NSCell_initImageCell(u64 c, u64 cmd, u64 img) {
    u64 x = msg.send0(c, msg.get(msg.INIT));
    if (x == 0) return 0;
    swap(x, L_IMAGE, img, false);
    base.store64(x + L_TYPE, 2);    // NSImageCellType
    return x;
}
public extern "C" void quasar_NSCell_dealloc(u64 c, u64 cmd) {
    u64[9] offs = {L_VALUE, L_FONT, L_IMAGE, L_ALT_TITLE, L_KEY, L_REPRESENTED, L_PLACEHOLDER, L_TITLE, L_FORMATTER};
    for (usize i = 0; i < 9; i++) {
        u64 o = base.load64(c + offs[i]);
        if (o != 0) fbase.release(o);
    }
    nsobject.dispose(c);
}
public extern "C" u64 quasar_NSCell_copyWithZone(u64 c, u64 cmd, u64 z) {
    u64 n = nsobject.create(classes.isa(c), 0);
    base.copy(n + 8, c + 8, usize(CELL_SIZE - 8));
    u64[9] offs = {L_VALUE, L_FONT, L_IMAGE, L_ALT_TITLE, L_KEY, L_REPRESENTED, L_PLACEHOLDER, L_TITLE, L_FORMATTER};
    for (usize i = 0; i < 9; i++) {
        u64 o = base.load64(n + offs[i]);
        if (o != 0) fbase.retain(o);
    }
    base.store64(n + L_VIEW, 0);
    return n;
}

// Values. A button cell's value is its state.
public u64 object_value(u64 c) {
    if (is_button_cell(c)) return fbase.ar(number.make_int(bitcast::<i64>(base.load64(c + L_STATE))));
    return base.load64(c + L_VALUE);
}
public extern "C" u64 quasar_NSCell_objectValue(u64 c, u64 cmd) { return object_value(c); }
public extern "C" void quasar_NSCell_setObjectValue(u64 c, u64 cmd, u64 v) {
    if (is_button_cell(c)) {
        quasar_NSCell_setState(c, 0, v == 0 ? 0 : bitcast::<i64>(msg.send0(v, sel("integerValue"))));
        return;
    }
    swap(c, L_VALUE, v, true);
    changed(c);
}
// (A13b) The cell's formatter (NSCell's formatter, AppKit's documentation:
// it formats the textual representation of the object value, validates
// input and converts it to an object value). The value is shown through
// stringForObjectValue: (editingStringForObjectValue: in the field editor,
// where the formatter has it); when the formatter answers nil or no
// string, a string value is shown as it is and any other value as the
// empty string (Quasar's choice). A string set
// as the value (setStringValue:, and the current string value when a
// formatter is set) is converted through
// getObjectValue:forString:errorDescription:, and kept as the string when
// the formatter cannot convert it (Quasar's reading of "if it cannot do
// so, the formatter converts the current value to a string object").
public u64 formatter_of(u64 c) { return c != 0 ? base.load64(c + L_FORMATTER) : 0; }
// Converts s with formatter f: some(the object) or none, the error in *err.
public optional<u64> format_object(u64 f, u64 s, u64* err) {
    u64 k = sel("getObjectValue:forString:errorDescription:");
    if (f == 0 || !msg.responds(f, k)) return none;
    u64 obj = 0;
    u64 e = 0;
    u8 ok = 0;
    unsafe { ok = u8(msg.send3(f, k, u64(addr(&mut obj)), s, u64(addr(&mut e))) & 0xff); }
    unsafe { *err = e; }
    if (ok == 0 || obj == 0) return none;
    return some(obj);
}
public u64 formatted(u64 f, u64 v, bool editing) {
    u64 ks = sel("editingStringForObjectValue:");
    u64 s = editing && msg.responds(f, ks) ? msg.send1(f, ks, v) : msg.send1(f, sel("stringForObjectValue:"), v);
    if (s != 0 && is_string(s)) return s;
    return is_string(v) ? v : empty_string();
}
u64 shown(u64 c, bool editing) {
    u64 v = msg.send0(c, sel("objectValue"));
    if (v == 0) return empty_string();
    u64 f = formatter_of(c);
    if (f != 0) return formatted(f, v, editing);
    if (is_string(v)) return v;
    return msg.send0(v, sel("description"));
}
public u64 string_value(u64 c) { return shown(c, false); }
// The string the field editor starts with.
public u64 editing_string(u64 c) { return shown(c, true); }
public extern "C" u64 quasar_NSCell_stringValue(u64 c, u64 cmd) { return string_value(c); }
public extern "C" void quasar_NSCell_setStringValue(u64 c, u64 cmd, u64 s) {
    u64 str = s == 0 ? empty_string() : s;
    u64 err = 0;
    if (format_object(formatter_of(c), str, &mut err) is some(o)) {
        u64 x = msg.send1(c, sel("setObjectValue:"), o);
        return;
    }
    u64 x = msg.send1(c, sel("setObjectValue:"), str);
}
public extern "C" u64 quasar_NSCell_formatter(u64 c, u64 cmd) { return base.load64(c + L_FORMATTER); }
public extern "C" void quasar_NSCell_setFormatter(u64 c, u64 cmd, u64 f) {
    if (f != 0 && !fbase.kind_of(f, classes.find_class("NSFormatter"))) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSCell setFormatter:]: not an NSFormatter");
    }
    swap(c, L_FORMATTER, f, false);
    u64 v = base.load64(c + L_VALUE);
    u64 err = 0;
    if (f != 0 && v != 0 && is_string(v)) {
        if (format_object(f, v, &mut err) is some(o)) swap(c, L_VALUE, o, true);
    }
    changed(c);
}
public f64 double_value(u64 c) {
    u64 v = msg.send0(c, sel("objectValue"));
    if (v == 0) return 0.0;
    if (is_number(v)) return number.as_double(v);
    if (msg.responds(v, sel("doubleValue"))) return msg.send_ret_double(v, sel("doubleValue"));
    return 0.0;
}
public extern "C" f64 quasar_NSCell_doubleValue(u64 c, u64 cmd) { return double_value(c); }
public extern "C" f32 quasar_NSCell_floatValue(u64 c, u64 cmd) { return f32(double_value(c)); }
public extern "C" i64 quasar_NSCell_integerValue(u64 c, u64 cmd) {
    u64 v = msg.send0(c, sel("objectValue"));
    if (v == 0) return 0;
    if (is_number(v)) return number.is_float(v) ? i64(number.float_value(v)) : number.int_value(v);
    if (msg.responds(v, sel("integerValue"))) return bitcast::<i64>(msg.send0(v, sel("integerValue")));
    return 0;
}
public extern "C" i32 quasar_NSCell_intValue(u64 c, u64 cmd) { return i32(quasar_NSCell_integerValue(c, cmd)); }
void set_number(u64 c, u64 n) {
    u64 x = msg.send1(c, sel("setObjectValue:"), n);
    fbase.release(n);
}
public extern "C" void quasar_NSCell_setDoubleValue(u64 c, u64 cmd, f64 d) { set_number(c, number.make_double(d)); }
public extern "C" void quasar_NSCell_setFloatValue(u64 c, u64 cmd, f32 d) { set_number(c, number.make_double(f64(d))); }
public extern "C" void quasar_NSCell_setIntegerValue(u64 c, u64 cmd, i64 i) { set_number(c, number.make_int(i)); }
public extern "C" void quasar_NSCell_setIntValue(u64 c, u64 cmd, i32 i) { set_number(c, number.make_int(i64(i))); }

// State.
public extern "C" i64 quasar_NSCell_state(u64 c, u64 cmd) { return bitcast::<i64>(base.load64(c + L_STATE)); }
public extern "C" void quasar_NSCell_setState(u64 c, u64 cmd, i64 s) {
    // Values other than on, off and mixed are on; mixed is off unless
    // the cell allows it.
    i64 v = s == 0 ? OFF : (s < 0 ? MIXED : ON);
    if (v == MIXED && base.load64(c + L_MIXED) == 0) v = ON;
    base.store64(c + L_STATE, bitcast::<u64>(v));
    changed(c);
}
// The state a click gives (AppKit's nextState): on → off, off → on, or
// with allowsMixedState on → off → mixed → on.
public extern "C" i64 quasar_NSCell_nextState(u64 c, u64 cmd) {
    i64 s = bitcast::<i64>(base.load64(c + L_STATE));
    if (base.load64(c + L_MIXED) != 0) {
        if (s == ON) return OFF;
        if (s == OFF) return MIXED;
        return ON;
    }
    return s == OFF ? ON : OFF;
}
public extern "C" void quasar_NSCell_setNextState(u64 c, u64 cmd) { quasar_NSCell_setState(c, cmd, quasar_NSCell_nextState(c, cmd)); }
public extern "C" u8 quasar_NSCell_allowsMixedState(u64 c, u64 cmd) { return u8(base.load64(c + L_MIXED)); }
public extern "C" void quasar_NSCell_setAllowsMixedState(u64 c, u64 cmd, u8 b) {
    base.store64(c + L_MIXED, b != 0 ? 1 : 0);
    if (b == 0 && bitcast::<i64>(base.load64(c + L_STATE)) == MIXED) base.store64(c + L_STATE, bitcast::<u64>(ON));
}

// Settings.
public extern "C" u8 quasar_NSCell_isEnabled(u64 c, u64 cmd) { return base.load64(c + L_DISABLED) == 0 ? 1 : 0; }
public extern "C" void quasar_NSCell_setEnabled(u64 c, u64 cmd, u8 b) {
    base.store64(c + L_DISABLED, b != 0 ? 0 : 1);
    changed(c);
}
public u64 cell_font(u64 c) {
    u64 f = base.load64(c + L_FONT);
    if (f != 0) return f;
    return textkit.quasar_NSFont_systemFontOfSize(0, 0, 13.0);
}
public extern "C" u64 quasar_NSCell_font(u64 c, u64 cmd) { return cell_font(c); }
public extern "C" void quasar_NSCell_setFont(u64 c, u64 cmd, u64 f) { swap(c, L_FONT, f, false); changed(c); }
public extern "C" i64 quasar_NSCell_alignment(u64 c, u64 cmd) { return bitcast::<i64>(base.load64(c + L_ALIGN)); }
public extern "C" void quasar_NSCell_setAlignment(u64 c, u64 cmd, i64 a) { base.store64(c + L_ALIGN, bitcast::<u64>(a)); changed(c); }
public extern "C" i64 quasar_NSCell_tag(u64 c, u64 cmd) { return -1; }
public extern "C" void quasar_NSCell_setTag(u64 c, u64 cmd, i64 t) {}
public extern "C" u64 quasar_NSCell_target(u64 c, u64 cmd) { return 0; }
public extern "C" void quasar_NSCell_setTarget(u64 c, u64 cmd, u64 t) {}
public extern "C" u64 quasar_NSCell_action(u64 c, u64 cmd) { return 0; }
public extern "C" void quasar_NSCell_setAction(u64 c, u64 cmd, u64 a) {}
public extern "C" i64 quasar_NSActionCell_tag(u64 c, u64 cmd) { return bitcast::<i64>(base.load64(c + L_TAG)); }
public extern "C" void quasar_NSActionCell_setTag(u64 c, u64 cmd, i64 t) { base.store64(c + L_TAG, bitcast::<u64>(t)); }
public extern "C" u64 quasar_NSActionCell_target(u64 c, u64 cmd) { return base.load64(c + L_TARGET); }
public extern "C" void quasar_NSActionCell_setTarget(u64 c, u64 cmd, u64 t) { base.store64(c + L_TARGET, t); }
public extern "C" u64 quasar_NSActionCell_action(u64 c, u64 cmd) { return base.load64(c + L_ACTION); }
public extern "C" void quasar_NSActionCell_setAction(u64 c, u64 cmd, u64 a) { base.store64(c + L_ACTION, a); }
public extern "C" u64 quasar_NSCell_image(u64 c, u64 cmd) { return base.load64(c + L_IMAGE); }
public extern "C" void quasar_NSCell_setImage(u64 c, u64 cmd, u64 i) { swap(c, L_IMAGE, i, false); changed(c); }
public extern "C" u64 quasar_NSCell_controlView(u64 c, u64 cmd) { return base.load64(c + L_VIEW); }
public extern "C" void quasar_NSCell_setControlView(u64 c, u64 cmd, u64 v) { base.store64(c + L_VIEW, v); }
public extern "C" u8 quasar_NSCell_isHighlighted(u64 c, u64 cmd) { return u8(base.load64(c + L_HIGHLIGHTED)); }
public extern "C" void quasar_NSCell_setHighlighted(u64 c, u64 cmd, u8 b) { base.store64(c + L_HIGHLIGHTED, b != 0 ? 1 : 0); changed(c); }
public extern "C" u8 quasar_NSCell_isContinuous(u64 c, u64 cmd) { return u8(base.load64(c + L_CONTINUOUS)); }
public extern "C" void quasar_NSCell_setContinuous(u64 c, u64 cmd, u8 b) { base.store64(c + L_CONTINUOUS, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSCell_isEditable(u64 c, u64 cmd) { return u8(base.load64(c + L_EDITABLE)); }
public extern "C" void quasar_NSCell_setEditable(u64 c, u64 cmd, u8 b) {
    base.store64(c + L_EDITABLE, b != 0 ? 1 : 0);
    if (b != 0) base.store64(c + L_SELECTABLE, 1);
}
public extern "C" u8 quasar_NSCell_isSelectable(u64 c, u64 cmd) { return u8(base.load64(c + L_SELECTABLE)); }
public extern "C" void quasar_NSCell_setSelectable(u64 c, u64 cmd, u8 b) {
    base.store64(c + L_SELECTABLE, b != 0 ? 1 : 0);
    if (b == 0) base.store64(c + L_EDITABLE, 0);
}
public extern "C" u8 quasar_NSCell_isBordered(u64 c, u64 cmd) { return base.load64(c + L_NOT_BORDERED) == 0 ? 1 : 0; }
public extern "C" void quasar_NSCell_setBordered(u64 c, u64 cmd, u8 b) { base.store64(c + L_NOT_BORDERED, b != 0 ? 0 : 1); changed(c); }
public extern "C" u8 quasar_NSCell_isBezeled(u64 c, u64 cmd) { return u8(base.load64(c + L_BEZELED)); }
public extern "C" void quasar_NSCell_setBezeled(u64 c, u64 cmd, u8 b) { base.store64(c + L_BEZELED, b != 0 ? 1 : 0); changed(c); }
public extern "C" u64 quasar_NSCell_representedObject(u64 c, u64 cmd) { return base.load64(c + L_REPRESENTED); }
public extern "C" void quasar_NSCell_setRepresentedObject(u64 c, u64 cmd, u64 o) { swap(c, L_REPRESENTED, o, false); }
public extern "C" u64 quasar_NSCell_type(u64 c, u64 cmd) { return base.load64(c + L_TYPE); }
public extern "C" void quasar_NSCell_setType(u64 c, u64 cmd, u64 t) { base.store64(c + L_TYPE, t <= 2 ? t : 0); }
public extern "C" u64 quasar_NSCell_controlSize(u64 c, u64 cmd) { return base.load64(c + L_SIZE); }
public extern "C" void quasar_NSCell_setControlSize(u64 c, u64 cmd, u64 s) { base.store64(c + L_SIZE, s); }
public extern "C" u8 quasar_NSCell_refusesFirstResponder(u64 c, u64 cmd) { return u8(base.load64(c + L_REFUSES)); }
public extern "C" void quasar_NSCell_setRefusesFirstResponder(u64 c, u64 cmd, u8 b) { base.store64(c + L_REFUSES, b != 0 ? 1 : 0); }
// The title: a button cell's own; other cells' string value.
public extern "C" u64 quasar_NSCell_title(u64 c, u64 cmd) {
    if (is_button_cell(c)) {
        u64 t = base.load64(c + L_TITLE);
        return t != 0 ? t : empty_string();
    }
    return string_value(c);
}
public extern "C" void quasar_NSCell_setTitle(u64 c, u64 cmd, u64 t) {
    if (is_button_cell(c)) {
        swap(c, L_TITLE, t, true);
        changed(c);
        return;
    }
    quasar_NSCell_setStringValue(c, cmd, t);
}
public extern "C" geometry.Size quasar_NSCell_cellSize(u64 c, u64 cmd) { return cell_size(c); }

// ---- drawing helpers --------------------------------------------------------------------------

// The palette (cocoa/nscolor.nc's system colours, resolved for the
// current appearance).
public constexpr u32 P_TEXT = 13;          // controlTextColor
public constexpr u32 P_DISABLED = 14;      // disabledControlTextColor
public constexpr u32 P_SECONDARY = 1;      // secondaryLabelColor
public constexpr u32 P_SURFACE = 7;        // textBackgroundColor
public constexpr u32 P_CONTROL = 12;       // controlColor
public constexpr u32 P_BORDER = 18;        // separatorColor
public constexpr u32 P_ACCENT = 20;        // controlAccentColor
public constexpr u32 P_ON_ACCENT = 17;     // alternateSelectedControlTextColor
public constexpr u32 P_PRESSED = 15;       // selectedControlColor
public constexpr u32 P_FOCUS = 21;         // keyboardFocusIndicatorColor
public constexpr u32 P_BACKGROUND = 9;     // windowBackgroundColor
public constexpr u32 P_TRACK = 24;         // unemphasizedSelectedContentBackgroundColor

public u64 cg() { return textkit.current_cg(); }
public void fill_color(u64 g, u64 nscol) { bitmap.quasar_CGContextSetFillColorWithColor(g, nscolor.cg_color(nscol)); }
public void stroke_color(u64 g, u64 nscol) { bitmap.quasar_CGContextSetStrokeColorWithColor(g, nscolor.cg_color(nscol)); }
public void fill(u64 g, u32 p) { fill_color(g, nscolor.system_color(p)); }
public void stroke(u64 g, u32 p) { stroke_color(g, nscolor.system_color(p)); }
// A rounded rectangle path in the current path.
public void rounded(u64 g, geometry.Rect r, f64 radius) {
    f64 rad = radius;
    if (rad * 2.0 > r.size.width) rad = r.size.width / 2.0;
    if (rad * 2.0 > r.size.height) rad = r.size.height / 2.0;
    f64 x0 = r.origin.x;
    f64 y0 = r.origin.y;
    f64 x1 = x0 + r.size.width;
    f64 y1 = y0 + r.size.height;
    bitmap.quasar_CGContextBeginPath(g);
    if (rad <= 0.0) {
        bitmap.quasar_CGContextAddRect(g, r);
        return;
    }
    bitmap.quasar_CGContextMoveToPoint(g, x0 + rad, y0);
    bitmap.quasar_CGContextAddArcToPoint(g, x1, y0, x1, y1, rad);
    bitmap.quasar_CGContextAddArcToPoint(g, x1, y1, x0, y1, rad);
    bitmap.quasar_CGContextAddArcToPoint(g, x0, y1, x0, y0, rad);
    bitmap.quasar_CGContextAddArcToPoint(g, x0, y0, x1, y0, rad);
    bitmap.quasar_CGContextClosePath(g);
}
public void fill_rounded(u64 g, geometry.Rect r, f64 radius, u32 p) {
    fill(g, p);
    rounded(g, r, radius);
    bitmap.quasar_CGContextFillPath(g);
}
public void stroke_rounded(u64 g, geometry.Rect r, f64 radius, u32 p, f64 width) {
    stroke(g, p);
    bitmap.quasar_CGContextSetLineWidth(g, width);
    rounded(g, inset(r, width / 2.0, width / 2.0), radius);
    bitmap.quasar_CGContextStrokePath(g);
}
// The focus ring: drawn when v is the first responder of the key window
// and its focusRingType is not none.
public bool shows_focus(u64 v) {
    u64 w = view.window_of(v);
    if (w == 0 || window.key_window() != w) return false;
    if (base.load64(w + view.W_FIRST) != v) return false;
    return base.load64(v + view.V_FOCUS_RING) != 1;
}
public void focus_ring(u64 g, geometry.Rect r, f64 radius) { stroke_rounded(g, r, radius, P_FOCUS, 2.0); }

// Text: an attributes dictionary with the font and colour (autoreleased).
public u64 attributes(u64 font, u64 color) {
    u64 d = fbase.ar(msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    u64 x = msg.send2(d, sel("setObject:forKey:"), font, line.key(line.K_FONT));
    x = msg.send2(d, sel("setObject:forKey:"), color, line.key(line.K_NSCOLOR));
    return d;
}
public geometry.Size text_size(u64 s, u64 font) {
    if (s == 0 || string.quasar_CFStringGetLength(s) == 0) return geometry.Size{0.0, 0.0};
    return textkit.quasar_NSString_sizeWithAttributes(s, 0, attributes(font, nscolor.system_color(P_TEXT)));
}
// Draws s in r: vertically centred, aligned left (0, or natural 4),
// right (1) or centred (2); clipped to r.
public void draw_text(u64 s, u64 font, u64 color, geometry.Rect r, i64 align) {
    if (s == 0 || string.quasar_CFStringGetLength(s) == 0) return;
    u64 attrs = attributes(font, color);
    geometry.Size z = textkit.quasar_NSString_sizeWithAttributes(s, 0, attrs);
    f64 x = r.origin.x;
    if (align == 2) x = r.origin.x + (r.size.width - z.width) / 2.0;
    else if (align == 1) x = r.origin.x + r.size.width - z.width;
    f64 y = r.origin.y + (r.size.height - z.height) / 2.0;
    u64 g = cg();
    bitmap.quasar_CGContextSaveGState(g);
    bitmap.quasar_CGContextClipToRect(g, r);
    textkit.quasar_NSString_drawAtPoint(s, 0, geometry.Point{x, y}, attrs);
    bitmap.quasar_CGContextRestoreGState(g);
}
public geometry.Size image_size(u64 img) {
    if (img == 0) return geometry.Size{0.0, 0.0};
    return nsimage.quasar_NSImage_size(img, 0);
}
public void draw_image(u64 img, geometry.Rect r, f64 fraction) {
    if (img == 0) return;
    nsimage.quasar_NSImage_drawInRectFull(img, 0, r, rect(0.0, 0.0, 0.0, 0.0), 2, fraction, 1, 0);
}

// ---- NSButtonCell -------------------------------------------------------------------------------

// The button types (NSButtonType).
public constexpr u64 MOMENTARY_LIGHT = 0;
public constexpr u64 PUSH_ON_PUSH_OFF = 1;
public constexpr u64 TOGGLE = 2;
public constexpr u64 SWITCH = 3;
public constexpr u64 RADIO = 4;
public constexpr u64 MOMENTARY_CHANGE = 5;
public constexpr u64 ON_OFF = 6;
public constexpr u64 MOMENTARY_PUSH_IN = 7;
public constexpr u64 ACCELERATOR = 8;
public constexpr u64 MULTI_LEVEL_ACCELERATOR = 9;

public extern "C" u64 quasar_NSButtonCell_init(u64 c, u64 cmd) {
    u64 x = quasar_NSCell_init(c, cmd);
    base.store64(c + L_TAG, 0);
    base.store64(c + L_ALIGN, 2);           // centred
    base.store64(c + L_BEZEL_STYLE, 1);     // NSBezelStyleRounded (push)
    base.store64(c + L_BUTTON_TYPE, MOMENTARY_PUSH_IN);
    swap(c, L_TITLE, fbase.ar(string.from_str("Button")), true);
    return c;
}
public u64 button_type(u64 c) { return base.load64(c + L_BUTTON_TYPE); }
public extern "C" void quasar_NSButtonCell_setButtonType(u64 c, u64 cmd, u64 t) {
    base.store64(c + L_BUTTON_TYPE, t);
    // Check boxes and radio buttons are drawn without a bezel and their
    // title on the left of the box's right.
    if (t == SWITCH || t == RADIO) base.store64(c + L_ALIGN, 4);
    changed(c);
}
public extern "C" u64 quasar_NSButtonCell_alternateTitle(u64 c, u64 cmd) {
    u64 t = base.load64(c + L_ALT_TITLE);
    return t != 0 ? t : empty_string();
}
public extern "C" void quasar_NSButtonCell_setAlternateTitle(u64 c, u64 cmd, u64 t) { swap(c, L_ALT_TITLE, t, true); changed(c); }
public extern "C" u64 quasar_NSButtonCell_keyEquivalent(u64 c, u64 cmd) {
    u64 k = base.load64(c + L_KEY);
    return k != 0 ? k : empty_string();
}
public extern "C" void quasar_NSButtonCell_setKeyEquivalent(u64 c, u64 cmd, u64 k) { swap(c, L_KEY, k, true); changed(c); }
public extern "C" u64 quasar_NSButtonCell_keyEquivalentModifierMask(u64 c, u64 cmd) { return base.load64(c + L_KEY_MASK); }
public extern "C" void quasar_NSButtonCell_setKeyEquivalentModifierMask(u64 c, u64 cmd, u64 m) { base.store64(c + L_KEY_MASK, m); }
public extern "C" u64 quasar_NSButtonCell_bezelStyle(u64 c, u64 cmd) { return base.load64(c + L_BEZEL_STYLE); }
public extern "C" void quasar_NSButtonCell_setBezelStyle(u64 c, u64 cmd, u64 s) { base.store64(c + L_BEZEL_STYLE, s); changed(c); }
public extern "C" u64 quasar_NSButtonCell_imagePosition(u64 c, u64 cmd) { return base.load64(c + L_IMAGE_POSITION); }
public extern "C" void quasar_NSButtonCell_setImagePosition(u64 c, u64 cmd, u64 p) { base.store64(c + L_IMAGE_POSITION, p); changed(c); }

// Whether the key equivalent is the given key: Return (\r) for a
// default button.
public bool is_default(u64 c) {
    u64 k = base.load64(c + L_KEY);
    return k != 0 && string.quasar_CFStringGetLength(k) == 1 && string.quasar_CFStringGetCharacterAtIndex(k, 0) == 13;
}
bool draws_bezel(u64 c) {
    u64 t = button_type(c);
    if (t == SWITCH || t == RADIO) return false;
    if (base.load64(c + L_NOT_BORDERED) != 0) return false;
    u64 st = base.load64(c + L_BEZEL_STYLE);
    return st != 15;   // NSBezelStyleInline
}
// The size a button cell needs (sizeToFit).
public geometry.Size cell_size(u64 c) {
    u64 f = cell_font(c);
    u64 title = msg.send0(c, sel("title"));
    geometry.Size t = text_size(title, f);
    geometry.Size im = image_size(base.load64(c + L_IMAGE));
    if (!is_button_cell(c)) return geometry.Size{t.width + 4.0, t.height > 0.0 ? t.height + 4.0 : 0.0};
    u64 type = button_type(c);
    if (type == SWITCH || type == RADIO) {
        f64 h = t.height > 18.0 ? t.height : 18.0;
        return geometry.Size{20.0 + t.width + 2.0, h};
    }
    f64 w = t.width;
    if (im.width > 0.0) w = t.width > 0.0 ? w + im.width + 4.0 : im.width;
    f64 h = t.height > im.height ? t.height : im.height;
    if (!draws_bezel(c)) return geometry.Size{w + 4.0, h + 4.0};
    return geometry.Size{w + 32.0, h + 10.0 > 28.0 ? h + 10.0 : 28.0};
}

// Draws a button (cell c of control v) in bounds b.
public void draw_button(u64 v, u64 c, geometry.Rect b) { draw_button_focus(v, c, b, shows_focus(v)); }
// The same with the focus ring drawn or not (an NSMatrix rings its key
// cell only).
public void draw_button_focus(u64 v, u64 c, geometry.Rect b, bool focus) {
    u64 g = cg();
    if (g == 0) return;
    bool enabled = base.load64(c + L_DISABLED) == 0;
    bool pressed = base.load64(c + L_HIGHLIGHTED) != 0;
    i64 state = bitcast::<i64>(base.load64(c + L_STATE));
    u64 type = button_type(c);
    u64 f = cell_font(c);
    u64 text = nscolor.system_color(enabled ? P_TEXT : P_DISABLED);
    u64 title = msg.send0(c, sel("title"));
    // An alternate title while on, for the types that show one.
    if (state == ON && (type == PUSH_ON_PUSH_OFF || type == TOGGLE || type == MOMENTARY_CHANGE)) {
        u64 alt = base.load64(c + L_ALT_TITLE);
        if (alt != 0 && string.quasar_CFStringGetLength(alt) > 0) title = alt;
    }
    if (type == SWITCH || type == RADIO) {
        f64 box = 14.0;
        geometry.Rect r = rect(b.origin.x + 3.0, b.origin.y + (b.size.height - box) / 2.0, box, box);
        bool radio = type == RADIO;
        f64 rad = radio ? box / 2.0 : 3.0;
        bool lit = state != OFF;
        if (lit) fill_rounded(g, r, rad, enabled ? P_ACCENT : P_BORDER);
        else {
            fill_rounded(g, r, rad, P_SURFACE);
            stroke_rounded(g, r, rad, P_BORDER, 1.0);
        }
        if (pressed) {
            bitmap.quasar_CGContextSaveGState(g);
            bitmap.quasar_CGContextSetAlpha(g, 0.35);
            fill_rounded(g, r, rad, P_TEXT);
            bitmap.quasar_CGContextRestoreGState(g);
        }
        if (lit) {
            stroke(g, P_ON_ACCENT);
            fill(g, P_ON_ACCENT);
            bitmap.quasar_CGContextSetLineWidth(g, 2.0);
            bitmap.quasar_CGContextBeginPath(g);
            if (radio) {
                bitmap.quasar_CGContextFillEllipseInRect(g, inset(r, 4.5, 4.5));
            } else if (state == MIXED) {
                bitmap.quasar_CGContextMoveToPoint(g, r.origin.x + 3.5, r.origin.y + box / 2.0);
                bitmap.quasar_CGContextAddLineToPoint(g, r.origin.x + box - 3.5, r.origin.y + box / 2.0);
                bitmap.quasar_CGContextStrokePath(g);
            } else {
                // A check mark (the same way up in flipped and unflipped views).
                bool fl = textkit.current_flipped();
                f64 y0 = r.origin.y;
                f64 lo = fl ? y0 + box - 4.0 : y0 + 4.0;
                f64 mid = fl ? y0 + box / 2.0 : y0 + box / 2.0;
                f64 hi = fl ? y0 + 3.5 : y0 + box - 3.5;
                bitmap.quasar_CGContextMoveToPoint(g, r.origin.x + 3.0, mid);
                bitmap.quasar_CGContextAddLineToPoint(g, r.origin.x + 6.0, lo);
                bitmap.quasar_CGContextAddLineToPoint(g, r.origin.x + box - 3.0, hi);
                bitmap.quasar_CGContextStrokePath(g);
            }
        }
        if (focus) focus_ring(g, inset(r, -2.0, -2.0), rad + 2.0);
        draw_text(title, f, text, rect(b.origin.x + 22.0, b.origin.y, b.size.width - 22.0, b.size.height), 0);
        return;
    }
    geometry.Rect bezel = inset(b, 2.0, 2.0);
    bool def = is_default(c) && enabled;
    bool on = state == ON && (type == PUSH_ON_PUSH_OFF || type == TOGGLE || type == ON_OFF);
    if (draws_bezel(c)) {
        u32 face = P_CONTROL;
        if (def || on) face = P_ACCENT;
        fill_rounded(g, bezel, 6.0, face);
        if (!def && !on) stroke_rounded(g, bezel, 6.0, P_BORDER, 1.0);
        if (pressed) {
            bitmap.quasar_CGContextSaveGState(g);
            bitmap.quasar_CGContextSetAlpha(g, 0.2);
            fill_rounded(g, bezel, 6.0, P_TEXT);
            bitmap.quasar_CGContextRestoreGState(g);
        }
        if (def || on) text = nscolor.system_color(P_ON_ACCENT);
    } else if (pressed) {
        bitmap.quasar_CGContextSaveGState(g);
        bitmap.quasar_CGContextSetAlpha(g, 0.2);
        fill_rounded(g, bezel, 4.0, P_TEXT);
        bitmap.quasar_CGContextRestoreGState(g);
    }
    if (focus) focus_ring(g, inset(b, 1.0, 1.0), 7.0);
    // The image and the title: image only (imagePosition NSImageOnly, or
    // no title), the image left of the title (the others are drawn so too).
    u64 img = base.load64(c + L_IMAGE);
    geometry.Size im = image_size(img);
    u64 pos = base.load64(c + L_IMAGE_POSITION);
    bool has_title = title != 0 && string.quasar_CFStringGetLength(title) > 0 && pos != 1;
    geometry.Rect content = inset(bezel, 6.0, 2.0);
    if (img != 0 && im.width > 0.0 && pos != 0) {
        geometry.Size t = has_title ? text_size(title, f) : geometry.Size{0.0, 0.0};
        f64 total = im.width + (has_title ? 4.0 + t.width : 0.0);
        f64 x = content.origin.x + (content.size.width - total) / 2.0;
        geometry.Rect ir = rect(x, content.origin.y + (content.size.height - im.height) / 2.0, im.width, im.height);
        draw_image(img, ir, enabled ? 1.0 : 0.5);
        if (has_title) draw_text(title, f, text, rect(x + im.width + 4.0, content.origin.y, t.width + 1.0, content.size.height), 0);
        return;
    }
    if (has_title) draw_text(title, f, text, content, bitcast::<i64>(base.load64(c + L_ALIGN)) == 4 ? 2 : bitcast::<i64>(base.load64(c + L_ALIGN)));
}

// ---- NSControl --------------------------------------------------------------------------------
//
// After NSView: +0 the cell (retained), +8 1 while the mouse is tracked.
public constexpr u64 X_CELL = 240;
public constexpr u64 X_TRACKING = 248;
public constexpr u32 CONTROL_SIZE = 256;

public bool is_control(u64 v) { return v != 0 && cls(C_CONTROL) != 0 && fbase.kind_of(v, cls(C_CONTROL)); }
public u64 cell_of(u64 v) { return base.load64(v + X_CELL); }
public void redisplay(u64 v) { view.quasar_NSView_setNeedsDisplay(v, 0, 1); }

// +setCellClass: per class (the classes and their cell classes).
static u64[32] CELL_CLASS_KEYS = {};
static u64[32] CELL_CLASS_VALUES = {};
// +cellClass: what +setCellClass: set for the class or its nearest
// superclass (NSControl: NSActionCell; NSButton: NSButtonCell; the others
// register theirs with set_default_cell_class).
public extern "C" u64 quasar_NSControl_cellClass(u64 c, u64 cmd) {
    u64 k = c;
    u32 guard = 0;
    while (k != 0 && guard < 64) {
        unsafe {
            for (usize i = 0; i < 32; i++) {
                if (CELL_CLASS_KEYS[i] == k) return CELL_CLASS_VALUES[i];
            }
        }
        k = classes.superclass(k);
        guard++;
    }
    return cls(C_ACTION_CELL);
}
public extern "C" void quasar_NSControl_setCellClass(u64 c, u64 cmd, u64 k) {
    unsafe {
        for (usize i = 0; i < 32; i++) {
            if (CELL_CLASS_KEYS[i] == c || CELL_CLASS_KEYS[i] == 0) {
                CELL_CLASS_KEYS[i] = c;
                CELL_CLASS_VALUES[i] = k;
                return;
            }
        }
    }
}
public void set_default_cell_class(u64 c, u64 k) { quasar_NSControl_setCellClass(c, 0, k); }
public extern "C" u64 quasar_NSControl_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(v, cmd, r);
    u64 k = msg.send0(classes.isa(v), sel("cellClass"));
    if (k != 0) {
        u64 c = msg.send0(msg.send0(k, msg.get(msg.ALLOC)), msg.get(msg.INIT));
        quasar_NSControl_setCell(v, 0, c);
        fbase.release(c);
    }
    return v;
}
public extern "C" void quasar_NSControl_dealloc(u64 v, u64 cmd) {
    u64 c = cell_of(v);
    if (c != 0) {
        base.store64(c + L_VIEW, 0);
        fbase.release(c);
    }
    view.quasar_NSView_dealloc(v, cmd);
}
public extern "C" u64 quasar_NSControl_cell(u64 v, u64 cmd) { return cell_of(v); }
public extern "C" void quasar_NSControl_setCell(u64 v, u64 cmd, u64 c) {
    u64 old = cell_of(v);
    if (old == c) return;
    if (c != 0) {
        fbase.retain(c);
        base.store64(c + L_VIEW, v);
    }
    base.store64(v + X_CELL, c);
    if (old != 0) {
        if (base.load64(old + L_VIEW) == v) base.store64(old + L_VIEW, 0);
        fbase.release(old);
    }
    redisplay(v);
}
// The cell's accessors, sent on to the cell (the control redraws after
// a setter).
public extern "C" u64 quasar_NSControl_get(u64 v, u64 cmd) {
    u64 c = cell_of(v);
    if (c == 0) return 0;
    return msg.send0(c, cmd);
}
public extern "C" void quasar_NSControl_set(u64 v, u64 cmd, u64 a) {
    u64 c = cell_of(v);
    if (c == 0) return;
    u64 x = msg.send1(c, cmd, a);
    redisplay(v);
}
public extern "C" f64 quasar_NSControl_getDouble(u64 v, u64 cmd) { return msg.send_ret_double(cell_of(v), cmd); }
public extern "C" void quasar_NSControl_setDouble(u64 v, u64 cmd, f64 d) {
    msg.send_double(cell_of(v), cmd, d);
    redisplay(v);
}
public extern "C" f32 quasar_NSControl_floatValue(u64 v, u64 cmd) { return f32(msg.send_ret_double(cell_of(v), sel("doubleValue"))); }
public extern "C" void quasar_NSControl_setFloatValue(u64 v, u64 cmd, f32 d) {
    msg.send_double(cell_of(v), sel("setDoubleValue:"), f64(d));
    redisplay(v);
}
public extern "C" i64 quasar_NSControl_tag(u64 v, u64 cmd) {
    u64 c = cell_of(v);
    return c == 0 ? -1 : bitcast::<i64>(msg.send0(c, cmd));
}
public extern "C" u8 quasar_NSControl_isEnabled(u64 v, u64 cmd) {
    u64 c = cell_of(v);
    return c == 0 ? 1 : quasar_NSCell_isEnabled(c, cmd);
}
public bool enabled(u64 v) { return quasar_NSControl_isEnabled(v, 0) != 0; }
public extern "C" u8 quasar_NSControl_acceptsFirstResponder(u64 v, u64 cmd) {
    u64 c = cell_of(v);
    if (c == 0) return 0;
    return enabled(v) && base.load64(c + L_REFUSES) == 0 ? 1 : 0;
}
// sendAction:to: through NSApp (or, without one, to the target).
public bool send_action(u64 v, u64 action, u64 target) {
    if (action == 0) return false;
    u64 app = application.app();
    if (app != 0) return application.quasar_NSApplication_sendAction(app, 0, action, target, v) != 0;
    if (target == 0 || !msg.responds(target, action)) return false;
    u64 x = msg.send1(target, action, v);
    return true;
}
public extern "C" u8 quasar_NSControl_sendActionTo(u64 v, u64 cmd, u64 action, u64 target) {
    return send_action(v, action, target) ? 1 : 0;
}
// Sends the control's own action to its target.
public void fire(u64 v) {
    u64 c = cell_of(v);
    if (c == 0) return;
    bindings.acted(v);
    bool b = send_action(v, msg.send0(c, sel("action")), msg.send0(c, sel("target")));
}
public extern "C" void quasar_NSControl_sizeToFit(u64 v, u64 cmd) {
    u64 c = cell_of(v);
    if (c == 0) return;
    geometry.Size z = msg.send_ret_size(c, sel("cellSize"));
    msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), z);
}

// Clicks: the cell is highlighted while the mouse is down inside; the
// click (perform_click) happens when it is released inside.
public geometry.Point local_point(u64 v, u64 e) { return view.quasar_NSView_convertPointFromView(v, 0, event.location(e), 0); }
public bool inside(u64 v, u64 e) {
    geometry.Point p = local_point(v, e);
    geometry.Rect b = view.bounds(v);
    return p.x >= b.origin.x && p.x < b.origin.x + b.size.width && p.y >= b.origin.y && p.y < b.origin.y + b.size.height;
}
public extern "C" void quasar_NSControl_mouseDown(u64 v, u64 cmd, u64 e) {
    u64 c = cell_of(v);
    if (c == 0 || !enabled(v)) return;
    base.store64(v + X_TRACKING, 1);
    quasar_NSCell_setHighlighted(c, 0, 1);
}
public extern "C" void quasar_NSControl_mouseDragged(u64 v, u64 cmd, u64 e) {
    u64 c = cell_of(v);
    if (c == 0 || base.load64(v + X_TRACKING) == 0) return;
    u8 now_in = inside(v, e) ? 1 : 0;
    if (u8(base.load64(c + L_HIGHLIGHTED)) != now_in) quasar_NSCell_setHighlighted(c, 0, now_in);
}
public extern "C" void quasar_NSControl_mouseUp(u64 v, u64 cmd, u64 e) {
    u64 c = cell_of(v);
    if (c == 0 || base.load64(v + X_TRACKING) == 0) return;
    base.store64(v + X_TRACKING, 0);
    quasar_NSCell_setHighlighted(c, 0, 0);
    if (inside(v, e)) perform_click(v);
}
// A click: a button's state changes by its type; then the action.
public void perform_click(u64 v) {
    u64 c = cell_of(v);
    if (c == 0 || !enabled(v)) return;
    if (is_button_cell(c)) {
        u64 t = button_type(c);
        if (t == PUSH_ON_PUSH_OFF || t == TOGGLE || t == ON_OFF || t == SWITCH) {
            quasar_NSCell_setNextState(c, 0);
        } else if (t == RADIO) {
            quasar_NSCell_setState(c, 0, ON);
            radio_siblings_off(v, c);
        }
    }
    fire(v);
}
// The other radio buttons with the same superview and action turn off.
void radio_siblings_off(u64 v, u64 c) {
    u64 sv = view.superview(v);
    if (sv == 0) return;
    u64 action = base.load64(c + L_ACTION);
    u64 n = view.subview_count(sv);
    for (u64 i = 0; i < n; i++) {
        u64 o = view.subview(sv, i);
        if (o == v || !is_control(o)) continue;
        u64 oc = cell_of(o);
        if (!is_button_cell(oc) || button_type(oc) != RADIO || base.load64(oc + L_ACTION) != action) continue;
        if (bitcast::<i64>(base.load64(oc + L_STATE)) != OFF) quasar_NSCell_setState(oc, 0, OFF);
    }
}
public extern "C" void quasar_NSControl_performClick(u64 v, u64 cmd, u64 sender) { perform_click(v); }

// ---- NSButton ---------------------------------------------------------------------------------

public extern "C" void quasar_NSButton_drawRect(u64 v, u64 cmd, geometry.Rect r) {
    u64 c = cell_of(v);
    if (c != 0 && is_button_cell(c)) draw_button(v, c, view.bounds(v));
}
// The space bar clicks a button that is first responder; other keys go
// on along the responder chain.
public extern "C" void quasar_NSButton_keyDown(u64 v, u64 cmd, u64 e) {
    u64 s = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    if (s != 0 && string.quasar_CFStringGetLength(s) == 1 && string.quasar_CFStringGetCharacterAtIndex(s, 0) == 32) {
        perform_click(v);
        return;
    }
    view.quasar_NSResponder_forward(v, cmd, e);
}
// The key equivalent: the key (case is compared as typed) with exactly
// the modifier mask's Shift, Control, Option and Command.
public extern "C" u8 quasar_NSButton_performKeyEquivalent(u64 v, u64 cmd, u64 e) {
    u64 c = cell_of(v);
    if (c != 0 && is_button_cell(c) && enabled(v) && !view.hidden(v)) {
        if (key_matches(base.load64(c + L_KEY), base.load64(c + L_KEY_MASK), e)) {
            perform_click(v);
            return 1;
        }
    }
    return event.quasar_NSView_performKeyEquivalent(v, cmd, e);
}
// Whether key event e is the key equivalent k with modifier mask: the
// characters ignoring modifiers are k, and the event's Shift, Control,
// Option and Command are exactly the mask's (a capital letter as k
// implies Shift; a letter typed with Shift may come as a capital).
public bool key_matches(u64 k, u64 mask, u64 e) {
    if (k == 0 || string.quasar_CFStringGetLength(k) == 0) return false;
    u64 s = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    if (s == 0) return false;
    u64 mods = event.COMMAND | event.SHIFT | event.CONTROL | event.OPTION;
    u64 flags = base.load64(e + event.E_FLAGS) & mods;
    u64 want = mask & mods;
    u16 k0 = string.quasar_CFStringGetCharacterAtIndex(k, 0);
    bool one = string.quasar_CFStringGetLength(k) == 1;
    if (one && k0 >= 65 && k0 <= 90) want = want | event.SHIFT;
    if (flags != want) return false;
    if (object.equal(s, k)) return true;
    if (one && string.quasar_CFStringGetLength(s) == 1) {
        u16 a = string.quasar_CFStringGetCharacterAtIndex(s, 0);
        // The same letter in the other case (Shift decided above).
        if (a >= 65 && a <= 90 && a + 32 == k0) return true;
        if (a >= 97 && a <= 122 && a - 32 == k0) return true;
    }
    return false;
}
// +buttonWithTitle:target:action: and the others (macOS 10.12): sized to fit.
u64 make_button(u64 c, u64 title, u64 img, u64 target, u64 action, u64 type) {
    u64 b = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 cell = cell_of(b);
    if (cell != 0) {
        if (type != 99) quasar_NSButtonCell_setButtonType(cell, 0, type);
        quasar_NSCell_setTitle(cell, 0, title == 0 ? empty_string() : title);
        if (img != 0) quasar_NSCell_setImage(cell, 0, img);
        if (title == 0 && img != 0) base.store64(cell + L_IMAGE_POSITION, 1);   // NSImageOnly
        else if (img != 0) base.store64(cell + L_IMAGE_POSITION, 2);            // NSImageLeft
        u64 x = msg.send1(cell, sel("setTarget:"), target);
        x = msg.send1(cell, sel("setAction:"), action);
    }
    quasar_NSControl_sizeToFit(b, 0);
    return fbase.ar(b);
}
public extern "C" u64 quasar_NSButton_withTitle(u64 c, u64 cmd, u64 t, u64 target, u64 action) { return make_button(c, t, 0, target, action, 99); }
public extern "C" u64 quasar_NSButton_checkbox(u64 c, u64 cmd, u64 t, u64 target, u64 action) { return make_button(c, t, 0, target, action, SWITCH); }
public extern "C" u64 quasar_NSButton_radio(u64 c, u64 cmd, u64 t, u64 target, u64 action) { return make_button(c, t, 0, target, action, RADIO); }
public extern "C" u64 quasar_NSButton_withImage(u64 c, u64 cmd, u64 img, u64 target, u64 action) { return make_button(c, 0, img, target, action, 99); }
public extern "C" u64 quasar_NSButton_withTitleImage(u64 c, u64 cmd, u64 t, u64 img, u64 target, u64 action) { return make_button(c, t, img, target, action, 99); }

// ---- NSBox ------------------------------------------------------------------------------------
//
// After NSView: +0 title (copied), +8 title position, +16 box type,
// +24 border colour, +32 fill colour (retained), +40 border width,
// +48 corner radius, +56 transparent, +64 the content view (a subview),
// +72 and +80 the content view margins, +88 the title font (retained).
constexpr u64 B_TITLE = 240;
constexpr u64 B_POSITION = 248;
constexpr u64 B_TYPE = 256;
constexpr u64 B_BORDER_COLOR = 264;
constexpr u64 B_FILL_COLOR = 272;
constexpr u64 B_BORDER_WIDTH = 280;
constexpr u64 B_RADIUS = 288;
constexpr u64 B_TRANSPARENT = 296;
constexpr u64 B_CONTENT = 304;
constexpr u64 B_MARGIN = 312;
constexpr u64 B_FONT = 328;
constexpr u32 BOX_SIZE = 336;
public constexpr u64 BOX_PRIMARY = 0;
public constexpr u64 BOX_SEPARATOR = 2;
public constexpr u64 BOX_CUSTOM = 4;

u64 box_font(u64 b) {
    u64 f = base.load64(b + B_FONT);
    return f != 0 ? f : textkit.quasar_NSFont_systemFontOfSize(0, 0, 11.0);
}
f64 title_band(u64 b) {
    u64 t = base.load64(b + B_TITLE);
    if (t == 0 || string.quasar_CFStringGetLength(t) == 0) return 0.0;
    u64 pos = base.load64(b + B_POSITION);
    if (pos == 0 || base.load64(b + B_TYPE) == BOX_SEPARATOR) return 0.0;   // NSNoTitle
    geometry.Size z = text_size(t, box_font(b));
    return z.height + 4.0;
}
public extern "C" geometry.Rect quasar_NSBox_borderRect(u64 b, u64 cmd) {
    geometry.Rect r = view.bounds(b);
    r.size.height = r.size.height - title_band(b);
    if (view.flipped(b)) r.origin.y = r.origin.y + title_band(b);
    return r;
}
public extern "C" geometry.Rect quasar_NSBox_titleRect(u64 b, u64 cmd) {
    geometry.Rect r = view.bounds(b);
    f64 h = title_band(b);
    if (h == 0.0) return rect(0.0, 0.0, 0.0, 0.0);
    geometry.Size z = text_size(base.load64(b + B_TITLE), box_font(b));
    f64 y = view.flipped(b) ? r.origin.y : r.origin.y + r.size.height - h;
    return rect(r.origin.x + 4.0, y, z.width, h);
}
geometry.Rect content_rect(u64 b) {
    geometry.Rect r = quasar_NSBox_borderRect(b, 0);
    f64 bw = base.load64(b + B_TYPE) == BOX_CUSTOM ? getf(b, B_BORDER_WIDTH) : 1.0;
    return inset(r, getf(b, B_MARGIN) + bw, getf(b, B_MARGIN + 8) + bw);
}
void box_layout(u64 b) {
    u64 cv = base.load64(b + B_CONTENT);
    if (cv != 0) msg.send_rect(cv, msg.get(msg.SET_FRAME), content_rect(b));
    redisplay(b);
}
public extern "C" u64 quasar_NSBox_initWithFrame(u64 b, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(b, cmd, r);
    swap(b, B_TITLE, fbase.ar(string.from_str("Title")), true);
    base.store64(b + B_POSITION, 2);   // NSAtTop
    setf(b, B_BORDER_WIDTH, 1.0);
    setf(b, B_RADIUS, 5.0);
    setf(b, B_MARGIN, 5.0);
    setf(b, B_MARGIN + 8, 5.0);
    u64 cv = nsobject.create(view.view_class(), 0);
    x = view.quasar_NSView_initWithFrame(cv, 0, content_rect(b));
    view.quasar_NSView_setAutoresizingMask(cv, 0, 18);
    x = msg.send1(b, sel("addSubview:"), cv);
    base.store64(b + B_CONTENT, cv);
    fbase.release(cv);
    return b;
}
public extern "C" void quasar_NSBox_dealloc(u64 b, u64 cmd) {
    u64[4] offs = {B_TITLE, B_BORDER_COLOR, B_FILL_COLOR, B_FONT};
    for (usize i = 0; i < 4; i++) {
        u64 o = base.load64(b + offs[i]);
        if (o != 0) fbase.release(o);
    }
    view.quasar_NSView_dealloc(b, cmd);
}
public extern "C" u64 quasar_NSBox_title(u64 b, u64 cmd) {
    u64 t = base.load64(b + B_TITLE);
    return t != 0 ? t : empty_string();
}
public extern "C" void quasar_NSBox_setTitle(u64 b, u64 cmd, u64 t) { swap(b, B_TITLE, t, true); box_layout(b); }
public extern "C" u64 quasar_NSBox_titlePosition(u64 b, u64 cmd) { return base.load64(b + B_POSITION); }
public extern "C" void quasar_NSBox_setTitlePosition(u64 b, u64 cmd, u64 p) { base.store64(b + B_POSITION, p); box_layout(b); }
public extern "C" u64 quasar_NSBox_titleFont(u64 b, u64 cmd) { return box_font(b); }
public extern "C" void quasar_NSBox_setTitleFont(u64 b, u64 cmd, u64 f) { swap(b, B_FONT, f, false); box_layout(b); }
public extern "C" u64 quasar_NSBox_boxType(u64 b, u64 cmd) { return base.load64(b + B_TYPE); }
public extern "C" void quasar_NSBox_setBoxType(u64 b, u64 cmd, u64 t) { base.store64(b + B_TYPE, t); box_layout(b); }
public extern "C" u64 quasar_NSBox_borderColor(u64 b, u64 cmd) {
    u64 c = base.load64(b + B_BORDER_COLOR);
    return c != 0 ? c : nscolor.system_color(P_BORDER);
}
public extern "C" void quasar_NSBox_setBorderColor(u64 b, u64 cmd, u64 c) { swap(b, B_BORDER_COLOR, c, false); redisplay(b); }
public extern "C" u64 quasar_NSBox_fillColor(u64 b, u64 cmd) {
    u64 c = base.load64(b + B_FILL_COLOR);
    return c != 0 ? c : nscolor.quasar_NSColor_clear(0, 0);
}
public extern "C" void quasar_NSBox_setFillColor(u64 b, u64 cmd, u64 c) { swap(b, B_FILL_COLOR, c, false); redisplay(b); }
public extern "C" f64 quasar_NSBox_borderWidth(u64 b, u64 cmd) { return getf(b, B_BORDER_WIDTH); }
public extern "C" void quasar_NSBox_setBorderWidth(u64 b, u64 cmd, f64 w) { setf(b, B_BORDER_WIDTH, w); box_layout(b); }
public extern "C" f64 quasar_NSBox_cornerRadius(u64 b, u64 cmd) { return getf(b, B_RADIUS); }
public extern "C" void quasar_NSBox_setCornerRadius(u64 b, u64 cmd, f64 r) { setf(b, B_RADIUS, r); redisplay(b); }
public extern "C" u8 quasar_NSBox_isTransparent(u64 b, u64 cmd) { return u8(base.load64(b + B_TRANSPARENT)); }
public extern "C" void quasar_NSBox_setTransparent(u64 b, u64 cmd, u8 t) { base.store64(b + B_TRANSPARENT, t != 0 ? 1 : 0); redisplay(b); }
public extern "C" u64 quasar_NSBox_contentView(u64 b, u64 cmd) { return base.load64(b + B_CONTENT); }
public extern "C" void quasar_NSBox_setContentView(u64 b, u64 cmd, u64 v) {
    u64 old = base.load64(b + B_CONTENT);
    if (old == v) return;
    if (old != 0) {
        u64 x = msg.send0(old, sel("removeFromSuperview"));
    }
    base.store64(b + B_CONTENT, v);
    if (v != 0) {
        u64 x = msg.send1(b, sel("addSubview:"), v);
        box_layout(b);
    }
}
public extern "C" geometry.Size quasar_NSBox_contentViewMargins(u64 b, u64 cmd) { return geometry.Size{getf(b, B_MARGIN), getf(b, B_MARGIN + 8)}; }
public extern "C" void quasar_NSBox_setContentViewMargins(u64 b, u64 cmd, geometry.Size m) {
    setf(b, B_MARGIN, m.width);
    setf(b, B_MARGIN + 8, m.height);
    box_layout(b);
}
public extern "C" void quasar_NSBox_drawRect(u64 b, u64 cmd, geometry.Rect dirty) {
    u64 g = cg();
    if (g == 0 || base.load64(b + B_TRANSPARENT) != 0) return;
    u64 type = base.load64(b + B_TYPE);
    geometry.Rect r = quasar_NSBox_borderRect(b, 0);
    if (type == BOX_SEPARATOR) {
        stroke(g, P_BORDER);
        bitmap.quasar_CGContextSetLineWidth(g, 1.0);
        bitmap.quasar_CGContextBeginPath(g);
        if (r.size.width >= r.size.height) {
            f64 y = r.origin.y + f64(i64(r.size.height / 2.0)) + 0.5;
            bitmap.quasar_CGContextMoveToPoint(g, r.origin.x, y);
            bitmap.quasar_CGContextAddLineToPoint(g, r.origin.x + r.size.width, y);
        } else {
            f64 x = r.origin.x + f64(i64(r.size.width / 2.0)) + 0.5;
            bitmap.quasar_CGContextMoveToPoint(g, x, r.origin.y);
            bitmap.quasar_CGContextAddLineToPoint(g, x, r.origin.y + r.size.height);
        }
        bitmap.quasar_CGContextStrokePath(g);
        return;
    }
    if (type == BOX_CUSTOM) {
        f64 rad = getf(b, B_RADIUS);
        u64 fc = base.load64(b + B_FILL_COLOR);
        if (fc != 0) {
            fill_color(g, fc);
            rounded(g, r, rad);
            bitmap.quasar_CGContextFillPath(g);
        }
        f64 bw = getf(b, B_BORDER_WIDTH);
        if (bw > 0.0) {
            stroke_color(g, quasar_NSBox_borderColor(b, 0));
            bitmap.quasar_CGContextSetLineWidth(g, bw);
            rounded(g, inset(r, bw / 2.0, bw / 2.0), rad);
            bitmap.quasar_CGContextStrokePath(g);
        }
    } else {
        fill_rounded(g, r, 6.0, P_SURFACE);
        stroke_rounded(g, r, 6.0, P_BORDER, 1.0);
    }
    f64 h = title_band(b);
    if (h > 0.0) draw_text(base.load64(b + B_TITLE), box_font(b), nscolor.system_color(P_SECONDARY), quasar_NSBox_titleRect(b, 0), 0);
}

// ---- NSImageView ----------------------------------------------------------------------------------
//
// After NSControl: +0 imageScaling, +8 imageAlignment, +16 imageFrameStyle,
// +24 editable. The image is the cell's.
constexpr u64 I_SCALING = 256;
constexpr u64 I_ALIGN = 264;
constexpr u64 I_FRAME = 272;
constexpr u64 I_EDITABLE = 280;
constexpr u32 IMAGE_VIEW_SIZE = 288;

public extern "C" u64 quasar_NSImageView_image(u64 v, u64 cmd) {
    u64 c = cell_of(v);
    return c == 0 ? 0 : base.load64(c + L_IMAGE);
}
public extern "C" void quasar_NSImageView_setImage(u64 v, u64 cmd, u64 i) {
    u64 c = cell_of(v);
    if (c != 0) quasar_NSCell_setImage(c, 0, i);
    redisplay(v);
}
public extern "C" u64 quasar_NSImageView_withImage(u64 c, u64 cmd, u64 img) {
    geometry.Size z = image_size(img);
    u64 v = nsobject.create(c, 0);
    v = msg.send0(v, msg.get(msg.INIT));
    msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), z);
    quasar_NSImageView_setImage(v, 0, img);
    return fbase.ar(v);
}
public extern "C" u64 quasar_NSImageView_imageScaling(u64 v, u64 cmd) { return base.load64(v + I_SCALING); }
public extern "C" void quasar_NSImageView_setImageScaling(u64 v, u64 cmd, u64 s) { base.store64(v + I_SCALING, s); redisplay(v); }
public extern "C" u64 quasar_NSImageView_imageAlignment(u64 v, u64 cmd) { return base.load64(v + I_ALIGN); }
public extern "C" void quasar_NSImageView_setImageAlignment(u64 v, u64 cmd, u64 a) { base.store64(v + I_ALIGN, a); redisplay(v); }
public extern "C" u64 quasar_NSImageView_imageFrameStyle(u64 v, u64 cmd) { return base.load64(v + I_FRAME); }
public extern "C" void quasar_NSImageView_setImageFrameStyle(u64 v, u64 cmd, u64 s) { base.store64(v + I_FRAME, s); redisplay(v); }
public extern "C" u8 quasar_NSImageView_isEditable(u64 v, u64 cmd) { return u8(base.load64(v + I_EDITABLE)); }
public extern "C" void quasar_NSImageView_setEditable(u64 v, u64 cmd, u8 e) { base.store64(v + I_EDITABLE, e != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSImageView_acceptsFirstResponder(u64 v, u64 cmd) { return base.load64(v + I_EDITABLE) != 0 && enabled(v) ? 1 : 0; }
// Where the image goes in b: its size by imageScaling (0 proportionally
// down, 1 axes independently, 2 none, 3 proportionally up or down), its
// place by imageAlignment (0 centre, 1 top, 2 top left, 3 top right,
// 4 left, 5 bottom, 6 bottom left, 7 bottom right, 8 right).
public geometry.Rect image_rect(geometry.Rect b, geometry.Size s, u64 scaling, u64 align, bool flipped) {
    f64 w = s.width;
    f64 h = s.height;
    if (scaling == 1) {
        w = b.size.width;
        h = b.size.height;
    } else if (scaling == 0 || scaling == 3) {
        if (w > 0.0 && h > 0.0) {
            f64 k = b.size.width / w;
            if (b.size.height / h < k) k = b.size.height / h;
            if (scaling == 0 && k > 1.0) k = 1.0;
            w = w * k;
            h = h * k;
        }
    }
    f64 x = b.origin.x + (b.size.width - w) / 2.0;
    f64 y = b.origin.y + (b.size.height - h) / 2.0;
    if (align == 2 || align == 4 || align == 6) x = b.origin.x;
    if (align == 3 || align == 7 || align == 8) x = b.origin.x + b.size.width - w;
    bool top = align == 1 || align == 2 || align == 3;
    bool bottom = align == 5 || align == 6 || align == 7;
    f64 hi = b.origin.y + b.size.height - h;
    f64 lo = b.origin.y;
    if (top) y = flipped ? lo : hi;
    if (bottom) y = flipped ? hi : lo;
    return rect(x, y, w, h);
}
public extern "C" void quasar_NSImageView_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = cg();
    if (g == 0) return;
    geometry.Rect b = view.bounds(v);
    if (base.load64(v + I_FRAME) != 0) {
        stroke_rounded(g, b, 4.0, P_BORDER, 1.0);
        b = inset(b, 3.0, 3.0);
    }
    u64 img = quasar_NSImageView_image(v, 0);
    if (img == 0) return;
    geometry.Rect r = image_rect(b, image_size(img), base.load64(v + I_SCALING), base.load64(v + I_ALIGN), view.flipped(v));
    bitmap.quasar_CGContextSaveGState(g);
    bitmap.quasar_CGContextClipToRect(g, b);
    draw_image(img, r, enabled(v) ? 1.0 : 0.5);
    bitmap.quasar_CGContextRestoreGState(g);
}

// ---- NSProgressIndicator ----------------------------------------------------------------------
//
// After NSView: +0 doubleValue, +8 minValue, +16 maxValue, +24 1 when
// determinate, +32 style, +40 animating, +48 1 when hidden while
// stopped, +56 control size, +64 usesThreadedAnimation (R4c: a hint in
// Apple's documentation; Quasar keeps it and animates on the main thread
// either way).
constexpr u64 G_VALUE = 240;
constexpr u64 G_MIN = 248;
constexpr u64 G_MAX = 256;
constexpr u64 G_DETERMINATE = 264;
constexpr u64 G_STYLE = 272;
constexpr u64 G_ANIMATING = 280;
constexpr u64 G_HIDE_STOPPED = 288;
constexpr u64 G_SIZE = 296;
constexpr u64 G_THREADED = 304;
constexpr u32 PROGRESS_SIZE = 312;

public extern "C" u64 quasar_NSProgressIndicator_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 x = view.quasar_NSView_initWithFrame(v, cmd, r);
    setf(v, G_MAX, 100.0);
    return v;
}
public extern "C" f64 quasar_NSProgressIndicator_doubleValue(u64 v, u64 cmd) { return getf(v, G_VALUE); }
public extern "C" void quasar_NSProgressIndicator_setDoubleValue(u64 v, u64 cmd, f64 d) { setf(v, G_VALUE, d); redisplay(v); }
public extern "C" void quasar_NSProgressIndicator_incrementBy(u64 v, u64 cmd, f64 d) { setf(v, G_VALUE, getf(v, G_VALUE) + d); redisplay(v); }
public extern "C" f64 quasar_NSProgressIndicator_minValue(u64 v, u64 cmd) { return getf(v, G_MIN); }
public extern "C" void quasar_NSProgressIndicator_setMinValue(u64 v, u64 cmd, f64 d) { setf(v, G_MIN, d); redisplay(v); }
public extern "C" f64 quasar_NSProgressIndicator_maxValue(u64 v, u64 cmd) { return getf(v, G_MAX); }
public extern "C" void quasar_NSProgressIndicator_setMaxValue(u64 v, u64 cmd, f64 d) { setf(v, G_MAX, d); redisplay(v); }
public extern "C" u8 quasar_NSProgressIndicator_isIndeterminate(u64 v, u64 cmd) { return base.load64(v + G_DETERMINATE) == 0 ? 1 : 0; }
public extern "C" void quasar_NSProgressIndicator_setIndeterminate(u64 v, u64 cmd, u8 b) { base.store64(v + G_DETERMINATE, b != 0 ? 0 : 1); redisplay(v); }
public extern "C" u8 quasar_NSProgressIndicator_usesThreadedAnimation(u64 v, u64 cmd) { return base.load64(v + G_THREADED) != 0 ? 1 : 0; }
public extern "C" void quasar_NSProgressIndicator_setUsesThreadedAnimation(u64 v, u64 cmd, u8 b) { base.store64(v + G_THREADED, b != 0 ? 1 : 0); }
public extern "C" u64 quasar_NSProgressIndicator_style(u64 v, u64 cmd) { return base.load64(v + G_STYLE); }
public extern "C" void quasar_NSProgressIndicator_setStyle(u64 v, u64 cmd, u64 s) { base.store64(v + G_STYLE, s); redisplay(v); }
public extern "C" void quasar_NSProgressIndicator_startAnimation(u64 v, u64 cmd, u64 sender) { base.store64(v + G_ANIMATING, 1); redisplay(v); }
public extern "C" void quasar_NSProgressIndicator_stopAnimation(u64 v, u64 cmd, u64 sender) { base.store64(v + G_ANIMATING, 0); redisplay(v); }
public extern "C" u8 quasar_NSProgressIndicator_isDisplayedWhenStopped(u64 v, u64 cmd) { return base.load64(v + G_HIDE_STOPPED) == 0 ? 1 : 0; }
public extern "C" void quasar_NSProgressIndicator_setDisplayedWhenStopped(u64 v, u64 cmd, u8 b) { base.store64(v + G_HIDE_STOPPED, b != 0 ? 0 : 1); redisplay(v); }
public extern "C" u64 quasar_NSProgressIndicator_controlSize(u64 v, u64 cmd) { return base.load64(v + G_SIZE); }
public extern "C" void quasar_NSProgressIndicator_setControlSize(u64 v, u64 cmd, u64 s) { base.store64(v + G_SIZE, s); }
// The fraction of the bar filled: (value - min) / (max - min), within 0..1.
public f64 progress_fraction(f64 value, f64 lo, f64 hi) {
    if (hi <= lo) return 0.0;
    f64 f = (value - lo) / (hi - lo);
    if (f < 0.0) return 0.0;
    if (f > 1.0) return 1.0;
    return f;
}
public extern "C" void quasar_NSProgressIndicator_sizeToFit(u64 v, u64 cmd) {
    geometry.Rect f = view.frame(v);
    geometry.Size z = base.load64(v + G_STYLE) == 1 ? geometry.Size{32.0, 32.0} : geometry.Size{f.size.width, 20.0};
    msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), z);
}
public extern "C" void quasar_NSProgressIndicator_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = cg();
    if (g == 0) return;
    bool animating = base.load64(v + G_ANIMATING) != 0;
    bool determinate = base.load64(v + G_DETERMINATE) != 0;
    if (!animating && base.load64(v + G_HIDE_STOPPED) != 0) return;
    geometry.Rect b = view.bounds(v);
    if (base.load64(v + G_STYLE) == 1) {
        // Spinning: eight ticks round the centre, fading; dim when stopped.
        f64 cx = b.origin.x + b.size.width / 2.0;
        f64 cy = b.origin.y + b.size.height / 2.0;
        f64 rr = (b.size.width < b.size.height ? b.size.width : b.size.height) / 2.0 - 1.0;
        stroke(g, P_TEXT);
        bitmap.quasar_CGContextSetLineWidth(g, rr / 4.0 > 1.0 ? rr / 4.0 : 1.0);
        bitmap.quasar_CGContextSetLineCap(g, 1);
        for (i64 i = 0; i < 8; i++) {
            f64 a = f64(i) * 0.7853981633974483;
            f64 ca = 0.0;
            f64 sa = 0.0;
            unsafe {
                ca = cos(a);
                sa = sin(a);
            }
            bitmap.quasar_CGContextSaveGState(g);
            bitmap.quasar_CGContextSetAlpha(g, animating ? 0.25 + 0.75 * f64(8 - i) / 8.0 : 0.3);
            bitmap.quasar_CGContextBeginPath(g);
            bitmap.quasar_CGContextMoveToPoint(g, cx + ca * rr * 0.5, cy + sa * rr * 0.5);
            bitmap.quasar_CGContextAddLineToPoint(g, cx + ca * rr, cy + sa * rr);
            bitmap.quasar_CGContextStrokePath(g);
            bitmap.quasar_CGContextRestoreGState(g);
        }
        return;
    }
    // The bar: a track 6 points high, centred, filled from the left.
    geometry.Rect track = rect(b.origin.x + 1.0, b.origin.y + (b.size.height - 6.0) / 2.0, b.size.width - 2.0, 6.0);
    fill_rounded(g, track, 3.0, P_TRACK);
    if (determinate) {
        f64 f = progress_fraction(getf(v, G_VALUE), getf(v, G_MIN), getf(v, G_MAX));
        if (f > 0.0) fill_rounded(g, rect(track.origin.x, track.origin.y, track.size.width * f, 6.0), 3.0, P_ACCENT);
    } else if (animating) {
        fill_rounded(g, rect(track.origin.x + track.size.width * 0.3, track.origin.y, track.size.width * 0.3, 6.0), 3.0, P_ACCENT);
    }
}

// ---- exports and installation -----------------------------------------------------------------

str<'static> class_name(u32 i) {
    switch (i) {
        case 0: return "NSCell";
        case 1: return "NSActionCell";
        case 2: return "NSButtonCell";
        case 3: return "NSControl";
        case 4: return "NSButton";
        case 5: return "NSBox";
        case 6: return "NSImageView";
        default: return "NSProgressIndicator";
    }
}
public constexpr u32 COUNT = 2 * NCLASSES;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSCell";
        case 1: return "_OBJC_CLASS_$_NSActionCell";
        case 2: return "_OBJC_CLASS_$_NSButtonCell";
        case 3: return "_OBJC_CLASS_$_NSControl";
        case 4: return "_OBJC_CLASS_$_NSButton";
        case 5: return "_OBJC_CLASS_$_NSBox";
        case 6: return "_OBJC_CLASS_$_NSImageView";
        case 7: return "_OBJC_CLASS_$_NSProgressIndicator";
        case 8: return "_OBJC_METACLASS_$_NSCell";
        case 9: return "_OBJC_METACLASS_$_NSActionCell";
        case 10: return "_OBJC_METACLASS_$_NSButtonCell";
        case 11: return "_OBJC_METACLASS_$_NSControl";
        case 12: return "_OBJC_METACLASS_$_NSButton";
        case 13: return "_OBJC_METACLASS_$_NSBox";
        case 14: return "_OBJC_METACLASS_$_NSImageView";
        case 15: return "_OBJC_METACLASS_$_NSProgressIndicator";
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

// Whether a click makes v first responder (cocoa/view.nc): controls only
// when they are edited (text fields, A6b).
public extern "C" u64 quasar_control_click_focus(u64 v) {
    if (!is_control(v)) return 1;
    u64 c = cell_of(v);
    if (c != 0 && (base.load64(c + L_EDITABLE) != 0 || base.load64(c + L_SELECTABLE) != 0)) return 1;
    return 0;
}

void getset(u64 c, str get, str set, str gt, str st, u64 g, u64 s) {
    fbase.im(c, get, gt, g);
    fbase.im(c, set, st, s);
}
public void install() {
    u64 root = nsobject.class_object();
    u64 cell = fbase.define("NSCell", root, 0, CELL_SIZE);
    u64 acell = fbase.define("NSActionCell", cell, 0, CELL_SIZE);
    u64 bcell = fbase.define("NSButtonCell", acell, 0, CELL_SIZE);
    u64 ctl = fbase.define("NSControl", view.view_class(), 0, CONTROL_SIZE);
    u64 btn = fbase.define("NSButton", ctl, 0, CONTROL_SIZE);
    u64 box = fbase.define("NSBox", view.view_class(), 0, BOX_SIZE);
    u64 iv = fbase.define("NSImageView", ctl, 0, IMAGE_VIEW_SIZE);
    u64 pi = fbase.define("NSProgressIndicator", view.view_class(), 0, PROGRESS_SIZE);
    unsafe {
        CLS[0] = cell;
        CLS[1] = acell;
        CLS[2] = bcell;
        CLS[3] = ctl;
        CLS[4] = btn;
        CLS[5] = box;
        CLS[6] = iv;
        CLS[7] = pi;
    }
    view.set_click_focus(base.fn_addr(quasar_control_click_focus));
    set_default_cell_class(btn, bcell);

    // NSCell.
    fbase.im(cell, "init", "@16@0:8", base.fn_addr(quasar_NSCell_init));
    fbase.im(cell, "initTextCell:", "@24@0:8@16", base.fn_addr(quasar_NSCell_initTextCell));
    fbase.im(cell, "initImageCell:", "@24@0:8@16", base.fn_addr(quasar_NSCell_initImageCell));
    fbase.im(cell, "dealloc", "v16@0:8", base.fn_addr(quasar_NSCell_dealloc));
    fbase.im(cell, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSCell_copyWithZone));
    getset(cell, "objectValue", "setObjectValue:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_objectValue), base.fn_addr(quasar_NSCell_setObjectValue));
    getset(cell, "stringValue", "setStringValue:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_stringValue), base.fn_addr(quasar_NSCell_setStringValue));
    getset(cell, "formatter", "setFormatter:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_formatter), base.fn_addr(quasar_NSCell_setFormatter));
    getset(cell, "doubleValue", "setDoubleValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSCell_doubleValue), base.fn_addr(quasar_NSCell_setDoubleValue));
    getset(cell, "floatValue", "setFloatValue:", "f16@0:8", "v20@0:8f16", base.fn_addr(quasar_NSCell_floatValue), base.fn_addr(quasar_NSCell_setFloatValue));
    getset(cell, "integerValue", "setIntegerValue:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSCell_integerValue), base.fn_addr(quasar_NSCell_setIntegerValue));
    getset(cell, "intValue", "setIntValue:", "i16@0:8", "v20@0:8i16", base.fn_addr(quasar_NSCell_intValue), base.fn_addr(quasar_NSCell_setIntValue));
    getset(cell, "state", "setState:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSCell_state), base.fn_addr(quasar_NSCell_setState));
    fbase.im(cell, "nextState", "q16@0:8", base.fn_addr(quasar_NSCell_nextState));
    fbase.im(cell, "setNextState", "v16@0:8", base.fn_addr(quasar_NSCell_setNextState));
    getset(cell, "allowsMixedState", "setAllowsMixedState:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_allowsMixedState), base.fn_addr(quasar_NSCell_setAllowsMixedState));
    getset(cell, "isEnabled", "setEnabled:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_isEnabled), base.fn_addr(quasar_NSCell_setEnabled));
    getset(cell, "font", "setFont:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_font), base.fn_addr(quasar_NSCell_setFont));
    getset(cell, "alignment", "setAlignment:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSCell_alignment), base.fn_addr(quasar_NSCell_setAlignment));
    getset(cell, "tag", "setTag:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSCell_tag), base.fn_addr(quasar_NSCell_setTag));
    getset(cell, "target", "setTarget:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_target), base.fn_addr(quasar_NSCell_setTarget));
    getset(cell, "action", "setAction:", ":16@0:8", "v24@0:8:16", base.fn_addr(quasar_NSCell_action), base.fn_addr(quasar_NSCell_setAction));
    getset(cell, "image", "setImage:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_image), base.fn_addr(quasar_NSCell_setImage));
    getset(cell, "title", "setTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_title), base.fn_addr(quasar_NSCell_setTitle));
    getset(cell, "controlView", "setControlView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_controlView), base.fn_addr(quasar_NSCell_setControlView));
    getset(cell, "isHighlighted", "setHighlighted:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_isHighlighted), base.fn_addr(quasar_NSCell_setHighlighted));
    getset(cell, "isContinuous", "setContinuous:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_isContinuous), base.fn_addr(quasar_NSCell_setContinuous));
    getset(cell, "isEditable", "setEditable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_isEditable), base.fn_addr(quasar_NSCell_setEditable));
    getset(cell, "isSelectable", "setSelectable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_isSelectable), base.fn_addr(quasar_NSCell_setSelectable));
    getset(cell, "isBordered", "setBordered:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_isBordered), base.fn_addr(quasar_NSCell_setBordered));
    getset(cell, "isBezeled", "setBezeled:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_isBezeled), base.fn_addr(quasar_NSCell_setBezeled));
    getset(cell, "representedObject", "setRepresentedObject:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSCell_representedObject), base.fn_addr(quasar_NSCell_setRepresentedObject));
    getset(cell, "type", "setType:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSCell_type), base.fn_addr(quasar_NSCell_setType));
    getset(cell, "controlSize", "setControlSize:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSCell_controlSize), base.fn_addr(quasar_NSCell_setControlSize));
    getset(cell, "refusesFirstResponder", "setRefusesFirstResponder:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSCell_refusesFirstResponder), base.fn_addr(quasar_NSCell_setRefusesFirstResponder));
    fbase.im(cell, "cellSize", "{CGSize=dd}16@0:8", base.fn_addr(quasar_NSCell_cellSize));
    getset(acell, "tag", "setTag:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSActionCell_tag), base.fn_addr(quasar_NSActionCell_setTag));
    getset(acell, "target", "setTarget:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSActionCell_target), base.fn_addr(quasar_NSActionCell_setTarget));
    getset(acell, "action", "setAction:", ":16@0:8", "v24@0:8:16", base.fn_addr(quasar_NSActionCell_action), base.fn_addr(quasar_NSActionCell_setAction));
    fbase.im(bcell, "init", "@16@0:8", base.fn_addr(quasar_NSButtonCell_init));
    fbase.im(bcell, "setButtonType:", "v24@0:8Q16", base.fn_addr(quasar_NSButtonCell_setButtonType));
    getset(bcell, "alternateTitle", "setAlternateTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSButtonCell_alternateTitle), base.fn_addr(quasar_NSButtonCell_setAlternateTitle));
    getset(bcell, "keyEquivalent", "setKeyEquivalent:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSButtonCell_keyEquivalent), base.fn_addr(quasar_NSButtonCell_setKeyEquivalent));
    getset(bcell, "keyEquivalentModifierMask", "setKeyEquivalentModifierMask:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSButtonCell_keyEquivalentModifierMask), base.fn_addr(quasar_NSButtonCell_setKeyEquivalentModifierMask));
    getset(bcell, "bezelStyle", "setBezelStyle:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSButtonCell_bezelStyle), base.fn_addr(quasar_NSButtonCell_setBezelStyle));
    getset(bcell, "imagePosition", "setImagePosition:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSButtonCell_imagePosition), base.fn_addr(quasar_NSButtonCell_setImagePosition));

    // NSControl: the cell's accessors.
    fbase.cm(ctl, "cellClass", "#16@0:8", base.fn_addr(quasar_NSControl_cellClass));
    fbase.cm(ctl, "setCellClass:", "v24@0:8#16", base.fn_addr(quasar_NSControl_setCellClass));
    fbase.im(ctl, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSControl_initWithFrame));
    fbase.im(ctl, "dealloc", "v16@0:8", base.fn_addr(quasar_NSControl_dealloc));
    getset(ctl, "cell", "setCell:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSControl_cell), base.fn_addr(quasar_NSControl_setCell));
    u64 g = base.fn_addr(quasar_NSControl_get);
    u64 s = base.fn_addr(quasar_NSControl_set);
    getset(ctl, "objectValue", "setObjectValue:", "@16@0:8", "v24@0:8@16", g, s);
    getset(ctl, "stringValue", "setStringValue:", "@16@0:8", "v24@0:8@16", g, s);
    getset(ctl, "formatter", "setFormatter:", "@16@0:8", "v24@0:8@16", g, s);
    getset(ctl, "integerValue", "setIntegerValue:", "q16@0:8", "v24@0:8q16", g, s);
    getset(ctl, "intValue", "setIntValue:", "i16@0:8", "v20@0:8i16", g, s);
    getset(ctl, "doubleValue", "setDoubleValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSControl_getDouble), base.fn_addr(quasar_NSControl_setDouble));
    getset(ctl, "floatValue", "setFloatValue:", "f16@0:8", "v20@0:8f16", base.fn_addr(quasar_NSControl_floatValue), base.fn_addr(quasar_NSControl_setFloatValue));
    getset(ctl, "isEnabled", "setEnabled:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSControl_isEnabled), s);
    getset(ctl, "font", "setFont:", "@16@0:8", "v24@0:8@16", g, s);
    getset(ctl, "alignment", "setAlignment:", "q16@0:8", "v24@0:8q16", g, s);
    getset(ctl, "tag", "setTag:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSControl_tag), s);
    getset(ctl, "target", "setTarget:", "@16@0:8", "v24@0:8@16", g, s);
    getset(ctl, "action", "setAction:", ":16@0:8", "v24@0:8:16", g, s);
    getset(ctl, "isContinuous", "setContinuous:", "c16@0:8", "v20@0:8c16", g, s);
    getset(ctl, "isHighlighted", "setHighlighted:", "c16@0:8", "v20@0:8c16", g, s);
    getset(ctl, "controlSize", "setControlSize:", "Q16@0:8", "v24@0:8Q16", g, s);
    getset(ctl, "refusesFirstResponder", "setRefusesFirstResponder:", "c16@0:8", "v20@0:8c16", g, s);
    fbase.im(ctl, "acceptsFirstResponder", "c16@0:8", base.fn_addr(quasar_NSControl_acceptsFirstResponder));
    fbase.im(ctl, "sendAction:to:", "c32@0:8:16@24", base.fn_addr(quasar_NSControl_sendActionTo));
    fbase.im(ctl, "sizeToFit", "v16@0:8", base.fn_addr(quasar_NSControl_sizeToFit));
    fbase.im(ctl, "performClick:", "v24@0:8@16", base.fn_addr(quasar_NSControl_performClick));
    fbase.im(ctl, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSControl_mouseDown));
    fbase.im(ctl, "mouseDragged:", "v24@0:8@16", base.fn_addr(quasar_NSControl_mouseDragged));
    fbase.im(ctl, "mouseUp:", "v24@0:8@16", base.fn_addr(quasar_NSControl_mouseUp));

    // NSButton: the button cell's accessors too.
    fbase.cm(btn, "buttonWithTitle:target:action:", "@40@0:8@16@24:32", base.fn_addr(quasar_NSButton_withTitle));
    fbase.cm(btn, "checkboxWithTitle:target:action:", "@40@0:8@16@24:32", base.fn_addr(quasar_NSButton_checkbox));
    fbase.cm(btn, "radioButtonWithTitle:target:action:", "@40@0:8@16@24:32", base.fn_addr(quasar_NSButton_radio));
    fbase.cm(btn, "buttonWithImage:target:action:", "@40@0:8@16@24:32", base.fn_addr(quasar_NSButton_withImage));
    fbase.cm(btn, "buttonWithTitle:image:target:action:", "@48@0:8@16@24@32:40", base.fn_addr(quasar_NSButton_withTitleImage));
    getset(btn, "title", "setTitle:", "@16@0:8", "v24@0:8@16", g, s);
    getset(btn, "alternateTitle", "setAlternateTitle:", "@16@0:8", "v24@0:8@16", g, s);
    getset(btn, "state", "setState:", "q16@0:8", "v24@0:8q16", g, s);
    getset(btn, "allowsMixedState", "setAllowsMixedState:", "c16@0:8", "v20@0:8c16", g, s);
    getset(btn, "image", "setImage:", "@16@0:8", "v24@0:8@16", g, s);
    getset(btn, "imagePosition", "setImagePosition:", "Q16@0:8", "v24@0:8Q16", g, s);
    getset(btn, "keyEquivalent", "setKeyEquivalent:", "@16@0:8", "v24@0:8@16", g, s);
    getset(btn, "keyEquivalentModifierMask", "setKeyEquivalentModifierMask:", "Q16@0:8", "v24@0:8Q16", g, s);
    getset(btn, "bezelStyle", "setBezelStyle:", "Q16@0:8", "v24@0:8Q16", g, s);
    getset(btn, "isBordered", "setBordered:", "c16@0:8", "v20@0:8c16", g, s);
    fbase.im(btn, "setButtonType:", "v24@0:8Q16", s);
    fbase.im(btn, "setNextState", "v16@0:8", s);
    fbase.im(btn, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSButton_drawRect));
    fbase.im(btn, "keyDown:", "v24@0:8@16", base.fn_addr(quasar_NSButton_keyDown));
    fbase.im(btn, "performKeyEquivalent:", "c24@0:8@16", base.fn_addr(quasar_NSButton_performKeyEquivalent));

    // NSBox.
    fbase.im(box, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBox_initWithFrame));
    fbase.im(box, "dealloc", "v16@0:8", base.fn_addr(quasar_NSBox_dealloc));
    getset(box, "title", "setTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSBox_title), base.fn_addr(quasar_NSBox_setTitle));
    getset(box, "titlePosition", "setTitlePosition:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSBox_titlePosition), base.fn_addr(quasar_NSBox_setTitlePosition));
    getset(box, "titleFont", "setTitleFont:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSBox_titleFont), base.fn_addr(quasar_NSBox_setTitleFont));
    getset(box, "boxType", "setBoxType:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSBox_boxType), base.fn_addr(quasar_NSBox_setBoxType));
    getset(box, "borderColor", "setBorderColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSBox_borderColor), base.fn_addr(quasar_NSBox_setBorderColor));
    getset(box, "fillColor", "setFillColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSBox_fillColor), base.fn_addr(quasar_NSBox_setFillColor));
    getset(box, "borderWidth", "setBorderWidth:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSBox_borderWidth), base.fn_addr(quasar_NSBox_setBorderWidth));
    getset(box, "cornerRadius", "setCornerRadius:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSBox_cornerRadius), base.fn_addr(quasar_NSBox_setCornerRadius));
    getset(box, "isTransparent", "setTransparent:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSBox_isTransparent), base.fn_addr(quasar_NSBox_setTransparent));
    getset(box, "contentView", "setContentView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSBox_contentView), base.fn_addr(quasar_NSBox_setContentView));
    getset(box, "contentViewMargins", "setContentViewMargins:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSBox_contentViewMargins), base.fn_addr(quasar_NSBox_setContentViewMargins));
    fbase.im(box, "borderRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSBox_borderRect));
    fbase.im(box, "titleRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSBox_titleRect));
    fbase.im(box, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSBox_drawRect));

    // NSImageView.
    fbase.cm(iv, "imageViewWithImage:", "@24@0:8@16", base.fn_addr(quasar_NSImageView_withImage));
    getset(iv, "image", "setImage:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSImageView_image), base.fn_addr(quasar_NSImageView_setImage));
    getset(iv, "imageScaling", "setImageScaling:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSImageView_imageScaling), base.fn_addr(quasar_NSImageView_setImageScaling));
    getset(iv, "imageAlignment", "setImageAlignment:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSImageView_imageAlignment), base.fn_addr(quasar_NSImageView_setImageAlignment));
    getset(iv, "imageFrameStyle", "setImageFrameStyle:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSImageView_imageFrameStyle), base.fn_addr(quasar_NSImageView_setImageFrameStyle));
    getset(iv, "isEditable", "setEditable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSImageView_isEditable), base.fn_addr(quasar_NSImageView_setEditable));
    fbase.im(iv, "acceptsFirstResponder", "c16@0:8", base.fn_addr(quasar_NSImageView_acceptsFirstResponder));
    fbase.im(iv, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSImageView_drawRect));

    // NSProgressIndicator.
    fbase.im(pi, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSProgressIndicator_initWithFrame));
    getset(pi, "doubleValue", "setDoubleValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSProgressIndicator_doubleValue), base.fn_addr(quasar_NSProgressIndicator_setDoubleValue));
    getset(pi, "minValue", "setMinValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSProgressIndicator_minValue), base.fn_addr(quasar_NSProgressIndicator_setMinValue));
    getset(pi, "maxValue", "setMaxValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSProgressIndicator_maxValue), base.fn_addr(quasar_NSProgressIndicator_setMaxValue));
    fbase.im(pi, "incrementBy:", "v24@0:8d16", base.fn_addr(quasar_NSProgressIndicator_incrementBy));
    getset(pi, "isIndeterminate", "setIndeterminate:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSProgressIndicator_isIndeterminate), base.fn_addr(quasar_NSProgressIndicator_setIndeterminate));
    getset(pi, "usesThreadedAnimation", "setUsesThreadedAnimation:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSProgressIndicator_usesThreadedAnimation), base.fn_addr(quasar_NSProgressIndicator_setUsesThreadedAnimation));
    getset(pi, "style", "setStyle:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSProgressIndicator_style), base.fn_addr(quasar_NSProgressIndicator_setStyle));
    fbase.im(pi, "startAnimation:", "v24@0:8@16", base.fn_addr(quasar_NSProgressIndicator_startAnimation));
    fbase.im(pi, "stopAnimation:", "v24@0:8@16", base.fn_addr(quasar_NSProgressIndicator_stopAnimation));
    getset(pi, "isDisplayedWhenStopped", "setDisplayedWhenStopped:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSProgressIndicator_isDisplayedWhenStopped), base.fn_addr(quasar_NSProgressIndicator_setDisplayedWhenStopped));
    getset(pi, "controlSize", "setControlSize:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSProgressIndicator_controlSize), base.fn_addr(quasar_NSProgressIndicator_setControlSize));
    fbase.im(pi, "sizeToFit", "v16@0:8", base.fn_addr(quasar_NSProgressIndicator_sizeToFit));
    fbase.im(pi, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSProgressIndicator_drawRect));
}
