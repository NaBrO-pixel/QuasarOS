// emulator.cocoa.bindings: Cocoa bindings (docs/APPKIT.md A11; NIBS.md §16),
// from Apple's "Cocoa Bindings Programming Topics", the
// NSKeyValueBindingCreation protocol reference and the "Cocoa Bindings
// Reference".
//
// -[NSObject bind:toObject:withKeyPath:options:] keeps the receiver's
// BINDING in step with the value at KEYPATH of the observed object: the
// binding observes the key path (key-value observing, objc/fkvo.nc) and
// sets the receiver from it at once and at every change (model to view);
// for the value bindings of controls, what the user enters is set back
// with setValue:forKeyPath: (view to model). A binding replaces an
// earlier one of the same name; unbind: removes it; infoForBinding:
// answers {NSObservedObject, NSObservedKeyPath, NSOptions} (the options as
// given, an empty dictionary for none) or nil. Quasar retains the
// observed object while it is bound (Apple's documentation does not say
// whether macOS does); the bindings of an object go when it is freed.
//
// What a binding sets (B = the receiver's class):
//   value     NSTextField: objectValue (set back when editing ends, or at
//             each change with NSContinuouslyUpdatesValue); NSButton:
//             state (set back when clicked); NSSlider, NSStepper: the
//             double value (set back when they send their action);
//             NSProgressIndicator: the double value; NSImageView: image;
//             NSTextView: string (set back when editing ends, or at each
//             change with NSContinuouslyUpdatesValue).
//   hidden    setHidden: (NSView); hidden2, hidden3 ... are ORed.
//   enabled   setEnabled: (NSControl, NSMenuItem ...); enabled2 ... ANDed.
//   editable  setEditable:; editable2 ... ANDed.
//   title     setTitle: (NSButton, NSWindow, NSBox, NSMenuItem ...).
//   toolTip   setToolTip: (NSView).
//   maxValue, minValue  setMaxValue:, setMinValue: (NSSlider, NSStepper,
//             NSProgressIndicator).
//   (A11c)
//   content   NSObjectController, NSArrayController: the content (set
//             back when objects are added or removed through the
//             controller); NSTableView (not outlines): the rows (see
//             "tables" below).
//   contentArray  NSArrayController's content; contentObject
//             NSObjectController's (not an array controller's): as content.
//   selectionIndexes  NSTableView: the selected rows (set back when the
//             selection changes).
//   value     NSTableColumn: the cells' values (see "tables" below).
//   anything else  NSObject's default: setValue:forKey: with the
//             binding's name (one way), e.g. an array controller's
//             selectionIndexes or sortDescriptors.
// Not provided yet (planned, refused in nibs by name): the bindings of
// pop-up buttons and segmented controls (selectedIndex, selectedObject,
// content ...), of outline views, textColor, font.
//   (A12c)
//   predicate NSSearchField: when the field sends its search, the model is
//             set to the NSPredicateFormat option's predicate (needed;
//             parsed when bound) with $value replaced by the search
//             string, or nil for an empty one; the model's value is not
//             shown. NSDisplayName is kept. predicate2 ... (a search
//             menu's choice of predicates) are not provided.
//
// The options (NSString keys, as Apple names them):
//   NSValueTransformer / NSValueTransformerName: the value from the model
//     goes through transformedValue:; a value set back goes through
//     reverseTransformedValue: when the transformer's class allows it,
//     else it is not set back (logged). The instance wins over the name;
//     a name with no transformer raises NSInvalidArgumentException.
//   NSNullPlaceholder: used for nil (and NSNull) values. A text field
//     shows a placeholder as its placeholder string with an empty value.
//   NSNoSelectionPlaceholder, NSMultipleValuesPlaceholder,
//     NSNotApplicablePlaceholder: used for the markers
//     (NSNoSelectionMarker ...) that controllers answer (A11c).
//   NSConditionallySetsEditable (default YES for the value of text fields
//     and text views), NSConditionallySetsEnabled (default NO): while the
//     value is a marker (multiple values only when
//     NSAllowsEditingMultipleValuesSelection, default YES, is NO) the
//     receiver is made not editable / not enabled; otherwise it gets back
//     the state it had when bound. (The defaults are Quasar's reading of
//     the reference.)
//   NSContinuouslyUpdatesValue: see value above.
//   NSValidatesImmediately: a value set back is first checked with
//     validateValue:forKeyPath:error:; a refused value is not set, the
//     error is logged (macOS presents it) and the view shows the model's
//     value again.
//   NSRaisesForNotApplicableKeys: kept in the options; it concerns the
//     controllers' selection (A11c).
// Other option keys are kept and have no effect (a nib with one is
// refused, nibload.nc).
//
// exposedBindings answers the names above that apply to the receiver and
// those its class and superclasses expose with +exposeBinding:;
// valueClassForBinding: answers NSString, NSNumber or NSImage for those
// (Quasar's answers), nil for others. NSIsControllerMarker() is YES for
// the three markers.
@mode(controlled) module emulator.cocoa.bindings;
import emulator.cocoa.msg;
import emulator.core.log;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.ftransform;
import emulator.objc.nsobject;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

// ---- exported strings -------------------------------------------------------------------------

constexpr u32 NSTR = 30;
constexpr u32 FIRST_OPTION = 8;
constexpr u32 NOPTIONS = 12;
constexpr u32 FIRST_INFO = 20;
str<'static> text_of(u32 i) {
    switch (i) {
        case 0: return "value";
        case 1: return "hidden";
        case 2: return "enabled";
        case 3: return "editable";
        case 4: return "title";
        case 5: return "toolTip";
        case 6: return "maxValue";
        case 7: return "minValue";
        case 8: return "NSAllowsEditingMultipleValuesSelection";
        case 9: return "NSConditionallySetsEditable";
        case 10: return "NSConditionallySetsEnabled";
        case 11: return "NSContinuouslyUpdatesValue";
        case 12: return "NSMultipleValuesPlaceholder";
        case 13: return "NSNoSelectionPlaceholder";
        case 14: return "NSNotApplicablePlaceholder";
        case 15: return "NSNullPlaceholder";
        case 16: return "NSRaisesForNotApplicableKeys";
        case 17: return "NSValidatesImmediately";
        case 18: return "NSValueTransformerName";
        case 19: return "NSValueTransformer";
        case 20: return "NSObservedObject";
        case 21: return "NSObservedKeyPath";
        case 22: return "NSOptions";
        case 23: return "content";
        case 24: return "contentArray";
        case 25: return "contentObject";
        case 26: return "selectionIndexes";
        case 27: return "predicate";
        case 28: return "NSPredicateFormat";
        default: return "NSDisplayName";
    }
}
str<'static> symbol_of(u32 i) {
    switch (i) {
        case 0: return "_NSValueBinding";
        case 1: return "_NSHiddenBinding";
        case 2: return "_NSEnabledBinding";
        case 3: return "_NSEditableBinding";
        case 4: return "_NSTitleBinding";
        case 5: return "_NSToolTipBinding";
        case 6: return "_NSMaxValueBinding";
        case 7: return "_NSMinValueBinding";
        case 8: return "_NSAllowsEditingMultipleValuesSelectionBindingOption";
        case 9: return "_NSConditionallySetsEditableBindingOption";
        case 10: return "_NSConditionallySetsEnabledBindingOption";
        case 11: return "_NSContinuouslyUpdatesValueBindingOption";
        case 12: return "_NSMultipleValuesPlaceholderBindingOption";
        case 13: return "_NSNoSelectionPlaceholderBindingOption";
        case 14: return "_NSNotApplicablePlaceholderBindingOption";
        case 15: return "_NSNullPlaceholderBindingOption";
        case 16: return "_NSRaisesForNotApplicableKeysBindingOption";
        case 17: return "_NSValidatesImmediatelyBindingOption";
        case 18: return "_NSValueTransformerNameBindingOption";
        case 19: return "_NSValueTransformerBindingOption";
        case 20: return "_NSObservedObjectKey";
        case 21: return "_NSObservedKeyPathKey";
        case 22: return "_NSOptionsKey";
        case 23: return "_NSContentBinding";
        case 24: return "_NSContentArrayBinding";
        case 25: return "_NSContentObjectBinding";
        case 26: return "_NSSelectionIndexesBinding";
        case 27: return "_NSPredicateBinding";
        case 28: return "_NSPredicateFormatBindingOption";
        default: return "_NSDisplayNameBindingOption";
    }
}
static u64[30] STRS = {};
static u64[30] CELLS = {};
u64 s_at(u32 i) {
    unsafe {
        if (STRS[0] == 0) {
            for (u32 k = 0; k < NSTR; k++) {
                u64 s = string.from_str(text_of(k));
                base.store32(s + 12, 0xffffffff);
                STRS[usize(k)] = s;
            }
        }
        return STRS[usize(i)];
    }
}
constexpr u32 O_ALLOWS_MULTIPLE = 8;
constexpr u32 O_SETS_EDITABLE = 9;
constexpr u32 O_SETS_ENABLED = 10;
constexpr u32 O_CONTINUOUS = 11;
constexpr u32 O_MULTIPLE = 12;
constexpr u32 O_NO_SELECTION = 13;
constexpr u32 O_NOT_APPLICABLE = 14;
constexpr u32 O_NULL = 15;
constexpr u32 O_VALIDATES = 17;
constexpr u32 O_TRANSFORMER_NAME = 18;
constexpr u32 O_TRANSFORMER = 19;
constexpr u32 O_PREDICATE_FORMAT = 28;
constexpr u32 O_DISPLAY_NAME = 29;

public constexpr u32 OPTION_TRANSFORMER_NAME = O_TRANSFORMER_NAME;
public u64 option_name(u32 which) { return s_at(which); }

// Whether key (a string) is an option Quasar knows.
public bool known_option(u64 key) {
    if (key == 0 || base.type_of(key) != base.TYPE_STRING) return false;
    for (u32 i = FIRST_OPTION; i < FIRST_OPTION + NOPTIONS; i++) {
        if (string.equal(key, s_at(i))) return true;
    }
    return string.equal(key, s_at(O_PREDICATE_FORMAT)) || string.equal(key, s_at(O_DISPLAY_NAME));
}

// ---- markers -----------------------------------------------------------------------------------

// _QuasarBindingMarker: isa, +8 which (0 no selection, 1 multiple values,
// 2 not applicable). Made once, never freed.
static u64 MARKER_CLASS = 0;
static u64[3] MARKERS = {};
public constexpr u64 NO_SELECTION = 0;
public constexpr u64 MULTIPLE_VALUES = 1;
public constexpr u64 NOT_APPLICABLE = 2;
public u64 marker(u64 which) {
    unsafe {
        if (MARKERS[usize(which)] == 0) {
            u64 m = nsobject.create(MARKER_CLASS, 0);
            wr(m, 8, which);
            MARKERS[usize(which)] = m;
        }
        return MARKERS[usize(which)];
    }
}
public bool is_marker(u64 o) {
    unsafe { return o != 0 && MARKER_CLASS != 0 && classes.isa(o) == MARKER_CLASS; }
}
extern "C" u64 quasar_QuasarBindingMarker_description(u64 m, u64 cmd) {
    switch (rd(m, 8)) {
        case 0: return string.from_str("NSNoSelectionMarker");
        case 1: return string.from_str("NSMultipleValuesMarker");
        default: return string.from_str("NSNotApplicableMarker");
    }
}
extern "C" u64 quasar_QuasarBindingMarker_retain(u64 m, u64 cmd) { return m; }
extern "C" void quasar_QuasarBindingMarker_release(u64 m, u64 cmd) {}
extern "C" u8 quasar_NSIsControllerMarker(u64 o) { return is_marker(o) ? 1 : 0; }

// ---- classes by name -------------------------------------------------------------------------

u64 class_named(str n) {
    buf.Buf b = buf.make();
    buf.text(&mut b, n);
    buf.byte(&mut b, 0);
    u64 c = api.quasar_objc_getClass(b.p);
    buf.release(&mut b);
    return c;
}
bool kind(u64 o, str n) {
    u64 c = class_named(n);
    return o != 0 && c != 0 && fbase.kind_of(o, c);
}
bool responds(u64 o, str s) { return msg.responds(o, sel(s)); }

// ---- kinds -----------------------------------------------------------------------------------

constexpr u64 K_GENERIC = 0;
constexpr u64 K_TEXT = 1;
constexpr u64 K_STATE = 2;
constexpr u64 K_DOUBLE = 3;
constexpr u64 K_PROGRESS = 4;
constexpr u64 K_IMAGE = 5;
constexpr u64 K_TEXTVIEW = 6;
constexpr u64 K_HIDDEN = 7;
constexpr u64 K_ENABLED = 8;
constexpr u64 K_EDITABLE = 9;
constexpr u64 K_TITLE = 10;
constexpr u64 K_TOOLTIP = 11;
constexpr u64 K_MAX = 12;
constexpr u64 K_MIN = 13;
constexpr u64 K_CONTENT = 14;     // a controller's content, a table's content
constexpr u64 K_SELECTION = 15;   // a table's selectionIndexes
constexpr u64 K_COLUMN = 16;      // a table column's value
constexpr u64 K_PREDICATE = 17;   // a search field's predicate (A12c)
constexpr u64 K_NONE = 99;

// The length of name without a trailing number of 2 or more (hidden2 ->
// hidden), or the whole length.
i64 base_length(u64 name) {
    i64 n = string.length(name);
    i64 i = n;
    while (i > 0 && string.at(name, i - 1) >= 0x30 && string.at(name, i - 1) <= 0x39) i--;
    if (i == n || i == 0) return n;
    if (string.at(name, i) == 0x30) return n;   // no leading zero
    if (n - i == 1 && string.at(name, i) == 0x31) return n;   // "1" is not a second binding
    return i;
}
bool named(u64 name, u32 which, bool numbered) {
    if (name == 0 || base.type_of(name) != base.TYPE_STRING) return false;
    i64 n = numbered ? base_length(name) : string.length(name);
    str t = text_of(which);
    if (n != i64(t.len)) return false;
    for (i64 i = 0; i < n; i++) {
        if (string.at(name, i) != u16(t[usize(i)])) return false;
    }
    return true;
}

// The kind of binding name on o: one of Quasar's, K_NONE for a name
// Quasar has for some classes but not o's (or a value binding of a class
// it does not cover), else K_GENERIC.
u64 kind_for(u64 o, u64 name) {
    if (named(name, 0, false) && kind(o, "NSTableColumn")) return K_COLUMN;
    if (named(name, 23, false)) {
        if (kind(o, "NSOutlineView")) return K_NONE;
        if (kind(o, "NSTableView") || kind(o, "NSObjectController")) return K_CONTENT;
        if (kind(o, "NSView")) return K_NONE;
        return K_GENERIC;
    }
    if (named(name, 24, false)) {
        if (kind(o, "NSArrayController")) return K_CONTENT;
        if (kind(o, "NSView")) return K_NONE;
        return K_GENERIC;
    }
    if (named(name, 25, false)) {
        if (kind(o, "NSObjectController") && !kind(o, "NSArrayController")) return K_CONTENT;
        if (kind(o, "NSView")) return K_NONE;
        return K_GENERIC;
    }
    if (named(name, 26, false)) {
        if (kind(o, "NSOutlineView")) return K_NONE;
        if (kind(o, "NSTableView")) return K_SELECTION;
        if (kind(o, "NSView")) return K_NONE;
        return K_GENERIC;
    }
    if (named(name, 27, false)) {
        if (kind(o, "NSSearchField")) return K_PREDICATE;
        if (kind(o, "NSView")) return K_NONE;
        return K_GENERIC;
    }
    if (named(name, 0, false)) {
        if (kind(o, "NSPopUpButton") || kind(o, "NSSegmentedControl") || kind(o, "NSSearchField") || kind(o, "NSComboBox")) return K_NONE;
        if (kind(o, "NSTextField")) return K_TEXT;
        if (kind(o, "NSButton")) return K_STATE;
        if (kind(o, "NSSlider") || kind(o, "NSStepper")) return K_DOUBLE;
        if (kind(o, "NSProgressIndicator")) return K_PROGRESS;
        if (kind(o, "NSImageView")) return K_IMAGE;
        if (kind(o, "NSTextView")) return K_TEXTVIEW;
        if (kind(o, "NSView")) return K_NONE;
        return K_GENERIC;
    }
    if (named(name, 1, true)) return responds(o, "setHidden:") ? K_HIDDEN : K_GENERIC;
    if (named(name, 2, true)) return responds(o, "setEnabled:") ? K_ENABLED : K_GENERIC;
    if (named(name, 3, true)) return responds(o, "setEditable:") ? K_EDITABLE : K_GENERIC;
    if (named(name, 4, false)) return responds(o, "setTitle:") ? K_TITLE : K_GENERIC;
    if (named(name, 5, false)) return responds(o, "setToolTip:") ? K_TOOLTIP : K_GENERIC;
    if (named(name, 6, false)) return responds(o, "setMaxValue:") ? K_MAX : K_GENERIC;
    if (named(name, 7, false)) return responds(o, "setMinValue:") ? K_MIN : K_GENERIC;
    return K_GENERIC;
}

// The setter for key (set + Key + :), as a selector, or 0 for an empty key.
u64 setter_for(u64 key) {
    buf.Buf b = buf.make();
    string.utf8(key, &mut b);
    if (b.len == 0) {
        buf.release(&mut b);
        return 0;
    }
    buf.Buf s = buf.make();
    buf.text(&mut s, "set");
    u8 c = base.load8(b.p);
    buf.byte(&mut s, c >= 'a' && c <= 'z' ? c - 32 : c);
    for (usize i = 1; i < b.len; i++) buf.byte(&mut s, base.load8(b.p + u64(i)));
    buf.text(&mut s, ":");
    u64 r = sel(buf.view(&s));
    buf.release(&mut s);
    buf.release(&mut b);
    return r;
}

// Why binding name cannot be made on o (+1 string), or 0: for nibs, which
// refuse what Quasar does not provide. A generic binding needs a setter.
public u64 unsupported(u64 o, u64 name) {
    u64 k = kind_for(o, name);
    if (k != K_GENERIC && k != K_NONE) return 0;
    if (k == K_GENERIC && !kind(o, "NSView") && !kind(o, "NSWindow")) {
        u64 s = setter_for(name);
        if (s != 0 && msg.responds(o, s)) return 0;
    }
    u64 m = string.empty_mutable();
    string.append_str(m, "the binding \"");
    string.append(m, name);
    string.append_str(m, "\" of ");
    u64 p = api.quasar_class_getName(classes.isa(o));
    string.append_str(m, classes.cstr(p));
    string.append_str(m, " is not available");
    return m;
}

// ---- binding records ---------------------------------------------------------------------------
//
// _QuasarBinding (the observer): +8 the bound object (not retained), +16
// the binding name (copy), +24 the observed object (retained), +32 the key
// path (copy), +40 the options (copy, or 0), +48 the kind, +56 the
// transformer (retained, or 0), +64 1 while it sets the model, +72 the
// bound object's editable state when bound (+1: 1 no, 2 yes; 0 unknown),
// +80 its enabled state likewise, +88 the key path observed when it is not
// the whole key path (a column's: up to its first key; copy, or 0).
constexpr u32 R_SIZE = 96;
static u64 RECORD_CLASS = 0;
u64 record_class() { unsafe { return RECORD_CLASS; } }

static u8[1] TABLE_KEY = {};
u64 table_key() { unsafe { return u64(addr(&TABLE_KEY[0])); } }
// o's bindings: name -> record (an NSMutableDictionary), or 0.
u64 table_of(u64 o, bool make) {
    u64 t = arc.quasar_objc_getAssociatedObject(o, table_key());
    if (t != 0 || !make) return t;
    t = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), sel("alloc")), sel("init"));
    arc.quasar_objc_setAssociatedObject(o, table_key(), t, 1);
    fbase.release(t);
    return t;
}
u64 record_of(u64 o, u64 name) {
    u64 t = table_of(o, false);
    return t == 0 || name == 0 ? 0 : msg.send1(t, sel("objectForKey:"), name);
}
// The record of o's value binding, or 0.
u64 value_record(u64 o) { return o == 0 ? 0 : record_of(o, s_at(0)); }

u64 option(u64 r, u32 which) {
    u64 d = rd(r, 40);
    if (d == 0) return 0;
    return msg.send1(d, sel("objectForKey:"), s_at(which));
}
bool has_option(u64 r, u32 which) { return option(r, which) != 0; }
bool option_yes(u64 r, u32 which, bool dflt) {
    u64 v = option(r, which);
    if (v == 0) return dflt;
    return ftransform.truth(v);
}

u64 observed_path(u64 r) { return rd(r, 88) != 0 ? rd(r, 88) : rd(r, 32); }
extern "C" void quasar_QuasarBinding_dealloc(u64 r, u64 cmd) {
    u64 ob = rd(r, 24);
    if (ob != 0) {
        u64 x = msg.send2(ob, sel("removeObserver:forKeyPath:"), r, observed_path(r));
        fbase.release(ob);
    }
    if (rd(r, 88) != 0) fbase.release(rd(r, 88));
    for (u64 off = 16; off <= 56; off = off + 8) {
        if (off == 24 || off == 48) continue;
        if (rd(r, off) != 0) fbase.release(rd(r, off));
    }
    nsobject.dispose(r);
}
extern "C" void quasar_QuasarBinding_observe(u64 r, u64 cmd, u64 path, u64 obj, u64 change, u64 ctx) {
    if (rd(r, 64) != 0) return;
    update(r);
}

// ---- model to view ------------------------------------------------------------------------------

bool is_null(u64 v) { return v == 0 || v == number.null_obj(); }

// The value for the receiver: the model's value through the transformer,
// or a placeholder; *placeholder tells which, *mark the marker (or 0).
u64 shown_value(u64 r, bool& placeholder, u64& mark) {
    *placeholder = false;
    *mark = 0;
    u64 v = msg.send1(rd(r, 24), sel("valueForKeyPath:"), rd(r, 32));
    if (is_marker(v)) {
        *mark = v;
        *placeholder = true;
        u32 which = rd(v, 8) == NO_SELECTION ? O_NO_SELECTION : (rd(v, 8) == MULTIPLE_VALUES ? O_MULTIPLE : O_NOT_APPLICABLE);
        u64 p = option(r, which);
        return is_null(p) ? 0 : p;
    }
    u64 t = rd(r, 56);
    if (t != 0) v = msg.send1(t, sel("transformedValue:"), v);
    if (is_null(v)) {
        u64 p = option(r, O_NULL);
        *placeholder = p != 0;
        return is_null(p) ? 0 : p;
    }
    return v;
}

bool truth(u64 v) { return ftransform.truth(is_null(v) ? 0 : v); }
f64 double_of(u64 v) {
    if (is_null(v) || !responds(v, "doubleValue")) return 0.0;
    return msg.send_ret_double(v, sel("doubleValue"));
}
u64 string_of(u64 v) {
    if (is_null(v)) return 0;
    if (base.type_of(v) == base.TYPE_STRING) return v;
    return msg.send0(v, sel("description"));
}
void set_bool(u64 o, str s, bool b) { u64 x = msg.send1(o, sel(s), b ? 1 : 0); }

// The combined value of o's numbered bindings of kind k (hidden: OR;
// enabled, editable: AND).
bool combined(u64 o, u64 k) {
    u64 t = table_of(o, false);
    if (t == 0) return k != K_HIDDEN;
    u64 all = msg.send0(t, sel("allValues"));
    u64 n = msg.send0(all, sel("count"));
    bool any = false;
    bool every = true;
    for (u64 i = 0; i < n; i++) {
        u64 r = msg.send1(all, sel("objectAtIndex:"), i);
        if (rd(r, 48) != k) continue;
        bool ph = false;
        u64 mk = 0;
        bool b = truth(shown_value(r, &mut ph, &mut mk));
        any = any || b;
        every = every && b;
    }
    return k == K_HIDDEN ? any : every;
}

// The states saved when bound: 1 NO, 2 YES.
u64 saved_state(u64 o, str getter) {
    if (!responds(o, getter)) return 0;
    return msg.send0_bool(o, sel(getter)) ? 2 : 1;
}
// Applies NSConditionallySetsEditable / NSConditionallySetsEnabled for a
// value that is (or is not) a marker.
void conditional(u64 r, u64 o, u64 mark) {
    bool marked = mark != 0;
    if (marked && rd(mark, 8) == MULTIPLE_VALUES && option_yes(r, O_ALLOWS_MULTIPLE, true)) marked = false;
    u64 k = rd(r, 48);
    bool text = k == K_TEXT || k == K_TEXTVIEW;
    if (option_yes(r, O_SETS_EDITABLE, text) && rd(r, 72) != 0) set_bool(o, "setEditable:", !marked && rd(r, 72) == 2);
    if (option_yes(r, O_SETS_ENABLED, false) && rd(r, 80) != 0) set_bool(o, "setEnabled:", !marked && rd(r, 80) == 2);
}

// Sets the bound object from the model.
public void update(u64 r) {
    u64 o = rd(r, 8);
    u64 k = rd(r, 48);
    if (o == 0) return;
    if (k == K_HIDDEN) {
        set_bool(o, "setHidden:", combined(o, k));
        return;
    }
    if (k == K_ENABLED) {
        set_bool(o, "setEnabled:", combined(o, k));
        return;
    }
    if (k == K_EDITABLE) {
        set_bool(o, "setEditable:", combined(o, k));
        return;
    }
    bool ph = false;
    u64 mark = 0;
    u64 v = shown_value(r, &mut ph, &mut mark);
    switch (k) {
        case K_TEXT: {
            if (ph && v != 0 && base.type_of(v) == base.TYPE_STRING) {
                u64 x = msg.send1(o, sel("setPlaceholderString:"), v);
                u64 e = string.from_str("");
                x = msg.send1(o, sel("setObjectValue:"), e);
                object.release(e);
            } else {
                u64 x = msg.send1(o, sel("setObjectValue:"), v);
            }
            conditional(r, o, mark);
            break;
        }
        case K_TEXTVIEW: {
            u64 s = string_of(v);
            u64 e = string.from_str("");
            u64 x = msg.send1(o, sel("setString:"), s != 0 ? s : e);
            object.release(e);
            conditional(r, o, mark);
            break;
        }
        case K_STATE: {
            i64 st = 0;
            if (!is_null(v)) st = responds(v, "integerValue") ? bitcast::<i64>(msg.send0(v, sel("integerValue"))) : (truth(v) ? 1 : 0);
            u64 x = msg.send1(o, sel("setState:"), bitcast::<u64>(st));
            conditional(r, o, mark);
            break;
        }
        case K_DOUBLE, K_PROGRESS: {
            msg.send_double(o, sel("setDoubleValue:"), double_of(v));
            conditional(r, o, mark);
            break;
        }
        case K_IMAGE: {
            u64 img = !is_null(v) && kind(v, "NSImage") ? v : 0;
            u64 x = msg.send1(o, sel("setImage:"), img);
            break;
        }
        case K_TITLE, K_TOOLTIP: {
            u64 s = string_of(v);
            u64 e = string.from_str("");
            u64 x = msg.send1(o, sel(k == K_TITLE ? "setTitle:" : "setToolTip:"), s != 0 ? s : (k == K_TITLE ? e : 0));
            object.release(e);
            break;
        }
        case K_MAX: {
            msg.send_double(o, sel("setMaxValue:"), double_of(v));
            break;
        }
        case K_MIN: {
            msg.send_double(o, sel("setMinValue:"), double_of(v));
            break;
        }
        case K_CONTENT: {
            u64 x = msg.send1(o, sel("_quasarSetBoundContent:"), mark != 0 || is_null(v) ? 0 : v);
            break;
        }
        case K_SELECTION: {
            u64 ix = mark == 0 && !is_null(v) && kind(v, "NSIndexSet") ? v : 0;
            wr(r, 64, 1);
            u64 x = msg.send1(o, sel("_quasarSetBoundSelection:"), ix);
            wr(r, 64, 0);
            break;
        }
        case K_COLUMN: {
            u64 t = msg.send0(o, sel("tableView"));
            if (t != 0) u64 x = msg.send0(t, sel("reloadData"));
            break;
        }
        case K_PREDICATE: {
            // The search field sets the model; the model's value is not
            // shown in it (A12c).
            break;
        }
        default: {
            u64 x = msg.send2(o, sel("setValue:forKey:"), v, rd(r, 16));
        }
    }
}

// ---- view to model ------------------------------------------------------------------------------

void log_text(str what, u64 s) {
    buf.Buf b = buf.make();
    if (s != 0) string.utf8(s, &mut b);
    log.warn("bindings: {}{}", what, buf.view(&b));
    buf.release(&mut b);
}

// Sets the model from the receiver of record r.
void commit(u64 r) {
    u64 o = rd(r, 8);
    u64 k = rd(r, 48);
    u64 v = 0;
    switch (k) {
        case K_TEXT: {
            u64 x = msg.send0(o, sel("validateEditing"));
            v = msg.send0(o, sel("objectValue"));
            break;
        }
        case K_TEXTVIEW: {
            v = msg.send0(msg.send0(o, sel("string")), sel("copy"));
            break;
        }
        case K_STATE: {
            v = msg.send1(fbase.cls(fbase.NSNUMBER), sel("numberWithInteger:"), msg.send0(o, sel("state")));
            break;
        }
        case K_DOUBLE: {
            u64 n = number.make_double(msg.send_ret_double(o, sel("doubleValue")));
            v = fbase.ar(n);
            break;
        }
        case K_SELECTION: {
            v = msg.send0(o, sel("selectedRowIndexes"));
            break;
        }
        case K_CONTENT: {
            v = msg.send0(o, sel("_quasarBoundContent"));
            break;
        }
        default: return;
    }
    if (k == K_TEXTVIEW && v != 0) v = fbase.ar(v);
    u64 t = rd(r, 56);
    if (t != 0) {
        if (!msg.send0_bool(msg.send0(t, sel("class")), sel("allowsReverseTransformation"))) {
            log_text("not set back (the value transformer is not reversible): ", rd(r, 32));
            return;
        }
        v = msg.send1(t, sel("reverseTransformedValue:"), v);
    }
    if (option_yes(r, O_VALIDATES, false)) {
        u64 io = v;
        u64 err = 0;
        bool ok = (msg.send3(rd(r, 24), sel("validateValue:forKeyPath:error:"), u64(usize(addr(&io))), rd(r, 32), u64(usize(addr(&err)))) & 0xff) != 0;
        if (!ok) {
            log_text("a value was refused: ", err != 0 ? msg.send0(err, sel("localizedDescription")) : rd(r, 32));
            update(r);
            return;
        }
        v = io;
    }
    wr(r, 64, 1);
    u64 x = msg.send2(rd(r, 24), sel("setValue:forKeyPath:"), v, rd(r, 32));
    wr(r, 64, 0);
}

// A control is about to send its action (control.fire): its value binding
// (button state, slider and stepper value) sets the model.
public void acted(u64 o) {
    u64 r = value_record(o);
    if (r == 0) return;
    u64 k = rd(r, 48);
    if (k == K_STATE || k == K_DOUBLE) commit(r);
}
// A text field or text view changed (ended: editing ended).
public void edited(u64 o, bool ended) {
    u64 r = value_record(o);
    if (r == 0) return;
    u64 k = rd(r, 48);
    if (k != K_TEXT && k != K_TEXTVIEW) return;
    if (ended || option_yes(r, O_CONTINUOUS, false)) commit(r);
}
// A table's selection changed: its selectionIndexes binding sets the
// model (not while the binding itself sets the selection).
public void table_selected(u64 t) {
    u64 r = record_of(t, s_at(26));
    if (r != 0 && rd(r, 48) == K_SELECTION && rd(r, 64) == 0) commit(r);
}
// A controller's content changed (objects added or removed): its
// content, contentArray or contentObject binding sets the model.
public void content_changed(u64 o) {
    for (u32 i = 23; i <= 25; i++) {
        u64 r = record_of(o, s_at(i));
        if (r != 0 && rd(r, 48) == K_CONTENT && rd(r, 64) == 0) commit(r);
    }
}
// (A12c) A search field searched for s (its action is about to be
// sent): its predicate binding sets the model to the NSPredicateFormat
// option's predicate with $value replaced by s, or to nil for an empty s.
public void searched(u64 o, u64 s) {
    u64 r = record_of(o, s_at(27));
    if (r == 0 || rd(r, 48) != K_PREDICATE) return;
    u64 v = 0;
    if (s != 0 && string.length(s) > 0) {
        u64 p = msg.send1(fbase.cls(fbase.NSPREDICATE), sel("predicateWithFormat:"), option(r, O_PREDICATE_FORMAT));
        u64 vars = msg.send2(fbase.cls(fbase.NSDICTIONARY), sel("dictionaryWithObject:forKey:"), s, fbase.ar(string.from_str("value")));
        v = msg.send1(p, sel("predicateWithSubstitutionVariables:"), vars);
    }
    wr(r, 64, 1);
    u64 x = msg.send2(rd(r, 24), sel("setValue:forKeyPath:"), v, rd(r, 32));
    wr(r, 64, 0);
}
// Whether o has a value binding.
public bool value_bound(u64 o) { return value_record(o) != 0; }

// ---- tables -------------------------------------------------------------------------------------
//
// A table with a content binding has a row per object of the bound array
// (a controller's arrangedObjects); without one, a column whose value is
// bound to <array>.<key> (Interface Builder's binding of cell-based
// columns) gives the rows from <array>. A cell's value is the column's
// <key> of the row's object when the column's value is bound, else the
// row's object (a cell view's objectValue).

// The array at the observed key path of a column record (up to its first
// key), or of the table's content record.
u64 bound_array(u64 r) {
    u64 a = msg.send1(rd(r, 24), sel("valueForKeyPath:"), observed_path(r));
    return a != 0 && !is_marker(a) && responds(a, "objectAtIndex:") ? a : 0;
}
u64 column_record(u64 col) {
    u64 r = col == 0 ? 0 : value_record(col);
    return r != 0 && rd(r, 48) == K_COLUMN ? r : 0;
}
// The record that gives table t its rows, or 0.
u64 rows_record(u64 t) {
    u64 r = record_of(t, s_at(23));
    if (r != 0 && rd(r, 48) == K_CONTENT) return r;
    u64 cols = msg.send0(t, sel("tableColumns"));
    u64 n = cols == 0 ? 0 : msg.send0(cols, sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 c = column_record(msg.send1(cols, sel("objectAtIndex:"), i));
        if (c != 0) return c;
    }
    return 0;
}
// The number of rows bindings give table t, or -1 when none do.
public i64 bound_rows(u64 t) {
    u64 r = rows_record(t);
    if (r == 0) return -1;
    u64 a = bound_array(r);
    return a == 0 ? 0 : bitcast::<i64>(msg.send0(a, sel("count")));
}
// The value (+0) for column col of row row of table t.
public u64 bound_value(u64 t, u64 col, u64 row) {
    u64 cr = column_record(col);
    u64 r = cr != 0 ? cr : rows_record(t);
    if (r == 0) return 0;
    u64 a = bound_array(r);
    if (a == 0 || row >= msg.send0(a, sel("count"))) return 0;
    u64 obj = msg.send1(a, sel("objectAtIndex:"), row);
    if (cr == 0) return obj;
    u64 rest = rd(cr, 32);
    i64 skip = string.length(observed_path(cr)) + 1;
    u64 v = obj;
    if (skip < string.length(rest)) {
        u64 k = msg.send1(rest, sel("substringFromIndex:"), bitcast::<u64>(skip));
        v = msg.send1(obj, sel("valueForKeyPath:"), k);
    }
    u64 tr = rd(cr, 56);
    if (tr != 0) v = msg.send1(tr, sel("transformedValue:"), v);
    if (is_null(v)) {
        u64 p = option(cr, O_NULL);
        return is_null(p) ? 0 : p;
    }
    return v;
}

// ---- NSKeyValueBindingCreation -------------------------------------------------------------

void raise(str what) { fbase.raise(fbase.INVALID_ARGUMENT, what); }

public void unbind(u64 o, u64 name) {
    u64 t = table_of(o, false);
    if (t == 0 || name == 0) return;
    u64 r = msg.send1(t, sel("objectForKey:"), name);
    if (r == 0) return;
    u64 k = rd(r, 48);
    fbase.retain(r);
    u64 x = msg.send1(t, sel("removeObjectForKey:"), name);
    // The combined bindings are worked out again without it.
    if (k == K_HIDDEN || k == K_ENABLED || k == K_EDITABLE) {
        wr(r, 8, 0);
        if (k == K_HIDDEN) set_bool(o, "setHidden:", combined(o, k));
        else set_bool(o, k == K_ENABLED ? "setEnabled:" : "setEditable:", combined(o, k));
    }
    // A table shows its rows again without the binding.
    u64 tv = k == K_COLUMN ? msg.send0(o, sel("tableView")) : (k == K_CONTENT && kind(o, "NSTableView") ? o : 0);
    if (tv != 0) u64 x2 = msg.send0(tv, sel("reloadData"));
    fbase.release(r);
}

// The index of the first "." in s, or -1.
i64 first_dot(u64 s) {
    i64 n = string.length(s);
    for (i64 i = 0; i < n; i++) {
        if (string.at(s, i) == 0x2e) return i;
    }
    return -1;
}
public void bind(u64 o, u64 name, u64 observed, u64 path, u64 options) {
    if (name == 0 || base.type_of(name) != base.TYPE_STRING) raise("-[NSObject bind:toObject:withKeyPath:options:]: the binding name is nil");
    if (observed == 0) raise("-[NSObject bind:toObject:withKeyPath:options:]: the observed object is nil");
    if (path == 0 || base.type_of(path) != base.TYPE_STRING) raise("-[NSObject bind:toObject:withKeyPath:options:]: the key path is nil");
    // The transformer: the instance, else the name.
    u64 tr = 0;
    if (options != 0) {
        tr = msg.send1(options, sel("objectForKey:"), s_at(O_TRANSFORMER));
        if (is_null(tr)) tr = 0;
        if (tr == 0) {
            u64 tn = msg.send1(options, sel("objectForKey:"), s_at(O_TRANSFORMER_NAME));
            if (!is_null(tn)) {
                tr = ftransform.for_name(tn);
                if (tr == 0) raise("-[NSObject bind:toObject:withKeyPath:options:]: there is no value transformer of that name");
            }
        }
    }
    // (A12c) A search field's predicate needs its format, which must parse.
    if (kind_for(o, name) == K_PREDICATE) {
        u64 f = options != 0 ? msg.send1(options, sel("objectForKey:"), s_at(O_PREDICATE_FORMAT)) : 0;
        if (f == 0 || base.type_of(f) != base.TYPE_STRING) raise("-[NSObject bind:toObject:withKeyPath:options:]: the predicate binding needs an NSPredicateFormat string");
        u64 p = msg.send1(fbase.cls(fbase.NSPREDICATE), sel("predicateWithFormat:"), f);
    }
    unbind(o, name);
    u64 r = nsobject.create(record_class(), 0);
    wr(r, 8, o);
    wr(r, 16, msg.send0(name, sel("copy")));
    wr(r, 24, fbase.retain(observed));
    wr(r, 32, msg.send0(path, sel("copy")));
    wr(r, 40, options != 0 ? msg.send0(options, sel("copy")) : 0);
    u64 k = kind_for(o, name);
    wr(r, 48, k == K_NONE ? K_GENERIC : k);
    wr(r, 56, tr != 0 ? fbase.retain(tr) : 0);
    wr(r, 72, saved_state(o, "isEditable"));
    wr(r, 80, saved_state(o, "isEnabled"));
    if (k == K_COLUMN) {
        i64 dot = first_dot(path);
        if (dot > 0) wr(r, 88, fbase.retain(msg.send1(path, sel("substringToIndex:"), bitcast::<u64>(dot))));
    }
    u64 x = msg.send2(table_of(o, true), sel("setObject:forKey:"), r, name);
    fbase.release(r);
    x = msg_add_observer(observed, r, observed_path(r));
    update(r);
}
extern "C" u64 quasar_bindings_stub_4(u64 o, u64 s, u64 a, u64 b, u64 c, u64 d) { return o; }
u64 msg_add_observer(u64 observed, u64 r, u64 path) {
    u64 s = sel("addObserver:forKeyPath:options:context:");
    @callconv(c) u64 fn(u64, u64, u64, u64, u64, u64) f = quasar_bindings_stub_4;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = msg.imp(observed, s);
        return f(observed, s, r, path, 0, r);
    }
}

extern "C" void quasar_NSObject_bind(u64 o, u64 cmd, u64 name, u64 observed, u64 path, u64 options) { bind(o, name, observed, path, options); }
extern "C" void quasar_NSObject_unbind(u64 o, u64 cmd, u64 name) { unbind(o, name); }
extern "C" u64 quasar_NSObject_infoForBinding(u64 o, u64 cmd, u64 name) {
    u64 r = record_of(o, name);
    if (r == 0) return 0;
    u64 d = msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), sel("dictionary"));
    u64 x = msg.send2(d, sel("setObject:forKey:"), rd(r, 24), s_at(FIRST_INFO));
    x = msg.send2(d, sel("setObject:forKey:"), rd(r, 32), s_at(FIRST_INFO + 1));
    u64 opts = rd(r, 40) != 0 ? rd(r, 40) : msg.send0(fbase.cls(fbase.NSDICTIONARY), sel("dictionary"));
    x = msg.send2(d, sel("setObject:forKey:"), opts, s_at(FIRST_INFO + 2));
    return d;
}

// +exposeBinding: names, by class: an NSMutableDictionary from the class
// (an NSNumber of its address) to an NSMutableArray.
static u64 EXPOSED = 0;
u64 exposed_table() {
    unsafe {
        if (EXPOSED == 0) EXPOSED = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), sel("alloc")), sel("init"));
        return EXPOSED;
    }
}
extern "C" void quasar_NSObject_exposeBinding(u64 c, u64 cmd, u64 name) {
    if (name == 0) return;
    u64 key = number.make_int(bitcast::<i64>(c));
    u64 a = msg.send1(exposed_table(), sel("objectForKey:"), key);
    if (a == 0) {
        a = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
        u64 x = msg.send2(exposed_table(), sel("setObject:forKey:"), a, key);
    }
    if (!msg.send1_bool(a, sel("containsObject:"), name)) u64 x = msg.send1(a, sel("addObject:"), name);
    object.release(key);
}
extern "C" u64 quasar_NSObject_exposedBindings(u64 o, u64 cmd) {
    u64 out = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    for (u32 i = 0; i < NSTR; i++) {
        if (i == 8) i = 23;   // the names, not the options and keys
        u64 k = kind_for(o, s_at(i));
        if (k != K_GENERIC && k != K_NONE) u64 x = msg.send1(out, sel("addObject:"), s_at(i));
    }
    u64 c = classes.isa(o);
    for (u32 g = 0; c != 0 && g < 64; g++) {
        u64 key = number.make_int(bitcast::<i64>(c));
        u64 a = msg.send1(exposed_table(), sel("objectForKey:"), key);
        object.release(key);
        u64 n = a == 0 ? 0 : msg.send0(a, sel("count"));
        for (u64 i = 0; i < n; i++) {
            u64 s = msg.send1(a, sel("objectAtIndex:"), i);
            if (!msg.send1_bool(out, sel("containsObject:"), s)) u64 x = msg.send1(out, sel("addObject:"), s);
        }
        c = classes.superclass(c);
    }
    return out;
}
extern "C" u64 quasar_NSObject_valueClassForBinding(u64 o, u64 cmd, u64 name) {
    if (name == 0) return 0;
    switch (kind_for(o, name)) {
        case K_TEXT, K_TEXTVIEW, K_TITLE, K_TOOLTIP: return fbase.cls(fbase.NSSTRING);
        case K_STATE, K_DOUBLE, K_PROGRESS, K_HIDDEN, K_ENABLED, K_EDITABLE, K_MAX, K_MIN: return fbase.cls(fbase.NSNUMBER);
        case K_IMAGE: return class_named("NSImage");
        case K_PREDICATE: return class_named("NSPredicate");
        default: return 0;
    }
}

// ---- exported symbols -----------------------------------------------------------------------------

public constexpr u32 COUNT = NSTR + 4;
public str<'static> name(u32 i) {
    if (i < NSTR) return symbol_of(i);
    switch (i - NSTR) {
        case 0: return "_NSNoSelectionMarker";
        case 1: return "_NSMultipleValuesMarker";
        case 2: return "_NSNotApplicableMarker";
        default: return "_NSIsControllerMarker";
    }
}
public u64 address(u32 i) {
    if (i < NSTR) {
        u64 s = s_at(i);
        unsafe {
            CELLS[usize(i)] = s;
            return u64(addr(&CELLS[usize(i)]));
        }
    }
    if (i < NSTR + 3) {
        u64 m = marker(u64(i - NSTR));
        unsafe {
            MARKER_CELLS[usize(i - NSTR)] = m;
            return u64(addr(&MARKER_CELLS[usize(i - NSTR)]));
        }
    }
    if (i == NSTR + 3) return base.fn_addr(quasar_NSIsControllerMarker);
    return 0;
}
static u64[3] MARKER_CELLS = {};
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
    for (u32 i = 0; i < NSTR + 3; i++) {
        if (base.same(name(i), n)) return true;
    }
    return false;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 rc = fbase.define("_QuasarBinding", root, 0, R_SIZE);
    u64 mc = fbase.define("_QuasarBindingMarker", root, 0, 16);
    unsafe {
        RECORD_CLASS = rc;
        MARKER_CLASS = mc;
    }
    fbase.im(rc, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarBinding_dealloc));
    fbase.im(rc, "observeValueForKeyPath:ofObject:change:context:", "v48@0:8@16@24@32^v40", base.fn_addr(quasar_QuasarBinding_observe));
    fbase.im(mc, "description", "@16@0:8", base.fn_addr(quasar_QuasarBindingMarker_description));
    fbase.im(mc, "retain", "@16@0:8", base.fn_addr(quasar_QuasarBindingMarker_retain));
    fbase.im(mc, "release", "v16@0:8", base.fn_addr(quasar_QuasarBindingMarker_release));
    fbase.im(root, "bind:toObject:withKeyPath:options:", "v48@0:8@16@24@32@40", base.fn_addr(quasar_NSObject_bind));
    fbase.im(root, "unbind:", "v24@0:8@16", base.fn_addr(quasar_NSObject_unbind));
    fbase.im(root, "infoForBinding:", "@24@0:8@16", base.fn_addr(quasar_NSObject_infoForBinding));
    fbase.im(root, "exposedBindings", "@16@0:8", base.fn_addr(quasar_NSObject_exposedBindings));
    fbase.im(root, "valueClassForBinding:", "#24@0:8@16", base.fn_addr(quasar_NSObject_valueClassForBinding));
    fbase.cm(root, "exposeBinding:", "v24@0:8@16", base.fn_addr(quasar_NSObject_exposeBinding));
}
