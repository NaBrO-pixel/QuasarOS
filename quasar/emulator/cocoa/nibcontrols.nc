// emulator.cocoa.nibcontrols: cells and controls decoded from nibs
// (docs/APPKIT.md A9c2b, AD-13; the keys, the flag words and the evidence
// for each bit are in docs/NIBS.md §10, learned from the studied nibs and
// their .xib files).
//
// - NSCell and its subclasses (NSActionCell, NSButtonCell,
//   NSTextFieldCell, NSSecureTextFieldCell): -initWithCoder: sets the cell
//   up with Quasar's own init for its class (called directly, so that a
//   program's override is not run), then reads NSCellFlags and
//   NSCellFlags2 (state, editable, selectable, enabled, bezeled, control
//   size, refusesFirstResponder, alignment), the contents, the font, the
//   tag, target and action, and each subclass's keys.
// - Controls: the view keys (cocoa/nibviews.nc), then the cell, continuous
//   and the tag. The control's copies of its cell's settings (NSEnabled,
//   NSControlTextAlignment, NSControlSize and the rest) are read and not
//   applied: the cell's flags agree with the .xib where the copies do not.
// - (A13c) NSSliderCell, NSStepperCell and NSSegmentedCell are objects
//   (cocoa/cells.nc), decoded by NSCell's -initWithCoder: with their own
//   keys and the segments' NSSegmentItem entries (nibcoder.owned_read),
//   so an application's subclass of them can be stood in; their control
//   takes them as NSControl does. NSImageView keeps its state itself (no
//   NSImageCell): it reads its cell's entry.
// - NSBox, NSProgressIndicator.
// - NSNumberFormatter (Foundation, F7b) from NS.attributes; the
//   NSDecimalNumberPlaceholder values (Quasar has no NSDecimalNumber) as
//   NSNumbers of the same value; NSAttributedString and NSLocale entries;
//   NSParagraphStyle.
// - NSImage objects and NSBitmapImageRep with TIFF data: a baseline TIFF
//   reader for the uncompressed 8-bit images the material has, written
//   from the TIFF 6.0 specification; any other TIFF fails by name.
//
// Every flag bit the material does not use fails the decoding with the
// flag word named; the bits it uses whose meaning the .xib does not show,
// or that Quasar has no setting for, are read and not applied (NIBS.md).
@mode(controlled) module emulator.cocoa.nibcontrols;
import emulator.cocoa.cells;
import emulator.cocoa.control;
import emulator.cocoa.fields;
import emulator.cocoa.matrix;
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibviews as nv;
import emulator.cocoa.nsimage;
import emulator.cocoa.search;
import emulator.cocoa.tokens;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.graphics.geometry;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fnumfmt;
import emulator.objc.nsobject;

extern "C" { f64 pow(f64 x, f64 y); }

u64 sel(str s) { return fbase.sel(s); }
// Classes looked up at install (classes.LOCK held): 0 NSTextFieldCell,
// 1 NSSlider, 2 NSStepper, 3 NSSegmentedControl, 4 NSAttributedString,
// 5 NSLocale, 6 NSMutableParagraphStyle, 7 NSPopUpButton.
static u64[8] KNOWN = {};
u64 known(u32 i) { unsafe { return KNOWN[usize(i)]; } }
bool failed(u64 c) { return nibcoder.coder_failed(c); }
bool kind(u64 o, u64 k) { return o != 0 && k != 0 && fbase.kind_of(o, k); }
public void set_bool(u64 o, str s, bool v) { u64 x = msg.send1(o, sel(s), v ? 1 : 0); }
public void set_int(u64 o, str s, i64 v) { u64 x = msg.send1(o, sel(s), bitcast::<u64>(v)); }
public void set_obj(u64 o, str s, u64 v) { u64 x = msg.send1(o, sel(s), v); }
void set_double(u64 o, str s, f64 v) { msg.send_double(o, sel(s), v); }
extern "C" void quasar_nibcontrols_stub_dq(u64 o, u64 s, f64 a, i64 b) {}
void send_double_int(u64 o, str s, f64 a, i64 b) {
    @callconv(c) void fn(u64, u64, f64, i64) f = quasar_nibcontrols_stub_dq;
    u64 sl = sel(s);
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, sl);
        f(o, sl, a, b);
    }
}
extern "C" void quasar_nibcontrols_stub_size(u64 o, u64 s, geometry.Size z) {}

// ---- the flag words -----------------------------------------------------------------------------

// The bits each flag word has in the material (NIBS.md §10).
public constexpr u64 CF1_KNOWN = 0xb4fc0161;
public constexpr u64 CF2_KNOWN = 0xde46bf40;
public constexpr u64 BF1_KNOWN = 0xfefed100;   // bit 17 since R4c (NIBS.md)
public constexpr u64 BF2_KNOWN = 0xef;
constexpr u64 PI_KNOWN = 0x710f;

// Flag word key (32 bits, stored signed), 0 when absent; bits outside
// known fail with bad.
public u64 word(u64 c, str key, u64 known, str bad) {
    if (!nv.has(c, key)) return 0;
    u64 v = bitcast::<u64>(nv.int64(c, key)) & 0xffffffff;
    if ((v & ~known) != 0) {
        nv.fail_entry(c, bad);
        return 0;
    }
    return v;
}
public bool bit(u64 v, u64 b) { return ((v >> b) & 1) != 0; }

// The settings NSCellFlags and NSCellFlags2 carry, applied to o (a cell, or
// a control that keeps its cell's state): state, editable, selectable,
// enabled, bezeled, control size, refusesFirstResponder, alignment. The
// second word, or ~0 on a failure.
u64 cell_flags(u64 o, u64 c, bool is_cell) {
    u64 f1 = word(c, "NSCellFlags", CF1_KNOWN, "NSCellFlags has bits Quasar does not read");
    u64 f2 = word(c, "NSCellFlags2", CF2_KNOWN, "NSCellFlags2 has bits Quasar does not read");
    if (failed(c)) return 0xffffffffffffffff;
    u64 size = (f2 >> 17) & 3;
    if (size == 3) {
        nv.fail_entry(c, "NSCellFlags2 has a control size Quasar does not read");
        return 0xffffffffffffffff;
    }
    // Bits 26-28: the alignment, 0 left, 1 right, 2 centre, 3 justified, 4
    // natural: NSTextAlignment's values in Quasar's SDK (those of macOS on
    // x86_64; NSControlTextAlignment has the values of the machine that
    // built the nib, where right and centre may be swapped).
    u64 a = (f2 >> 26) & 7;
    if (a > 4) {
        nv.fail_entry(c, "NSCellFlags2 has an alignment Quasar does not read");
        return 0xffffffffffffffff;
    }
    if (is_cell) {
        set_int(o, "setState:", bit(f1, 31) ? 1 : 0);
        set_bool(o, "setEditable:", bit(f1, 28));
        set_bool(o, "setSelectable:", bit(f1, 21) || bit(f1, 0));
        set_bool(o, "setBezeled:", bit(f1, 22));
        set_int(o, "setAlignment:", i64(a));
    }
    set_bool(o, "setEnabled:", !bit(f1, 29));
    set_int(o, "setControlSize:", i64(size));
    set_bool(o, "setRefusesFirstResponder:", bit(f2, 25));
    return f2;
}

// ---- cells -----------------------------------------------------------------------------------

// Quasar's cell classes and the functions that set their instances up.
static u64[12] CELL_CLASSES = {};
static u64[12] CELL_INITS = {};
static u32 NCELLS = 0;
void register_cell(u64 k, u64 f) {
    unsafe {
        if (NCELLS >= 12 || k == 0) return;
        CELL_CLASSES[usize(NCELLS)] = k;
        CELL_INITS[usize(NCELLS)] = f;
        NCELLS++;
    }
}
extern "C" u64 quasar_nibcontrols_stub_init(u64 o, u64 s) { return 0; }
u64 cell_set_up(u64 o) {
    u64 x = classes.isa(o);
    for (u32 g = 0; x != 0 && g < 64; g++) {
        unsafe {
            for (u32 i = 0; i < NCELLS; i++) {
                if (CELL_CLASSES[usize(i)] != x) continue;
                @callconv(c) u64 fn(u64, u64) f = quasar_nibcontrols_stub_init;
                *ptr_from_addr::<u64>(addr(&mut f)) = CELL_INITS[usize(i)];
                return f(o, 0);
            }
        }
        x = classes.superclass(x);
    }
    return control.quasar_NSCell_init(o, 0);
}

u64 tf_cell_class() { return known(0); }
public u64 cell_class() { return control.cls(control.C_CELL); }

// A button's NSNormalImage or NSAlternateImage: an image, or an
// NSButtonImageSource entry, which one entry of a nib may serve for all its
// check boxes and radio buttons: its image is the button type's, which
// Quasar draws itself (read and not applied). The entry decodes to its
// image name, NSSwitch or NSRadioButton (+1).
extern "C" u64 quasar_nib_image_source(u64 c) {
    u64 n = nv.obj(c, "NSImageName");
    if (!nv.text_is(n, "NSSwitch") && !nv.text_is(n, "NSRadioButton")) {
        nv.fail_entry(c, "an image name Quasar does not read (NSImageName)");
        return 0;
    }
    object.retain(n);
    return n;
}
// The image (+0), or 0.
u64 button_image(u64 c, str key) {
    u64 i = nv.obj(c, key);
    if (i == 0) return 0;
    if (nv.is_string(i) && nibcoder.owned_is(c, nibcoder.owned_entry(c, key), "NSButtonImageSource")) return 0;
    if (!nsimage.is_image(i)) {
        nv.fail_entry(c, "a button image that is not an image");
        return 0;
    }
    return i;
}

// NSButtonFlags bits 19-22: the image position, by NSCellImagePosition.
i64 image_position(u64 field) {
    switch (field) {
        case 0: return 0;     // NSNoImage
        case 1: return 5;     // NSImageAbove
        case 5: return 3;     // NSImageRight
        case 7: return 2;     // NSImageLeft
        case 8: return 1;     // NSImageOnly
        case 9: return 6;     // NSImageOverlaps
        default: return -1;
    }
}

// The button type, before the flags: -setButtonType: sets the look of
// check boxes and radio buttons (their alignment), which the flags then
// give as the nib has it.
bool button_type(u64 o, u64 c) {
    if (!nv.has(c, "NSAuxButtonType")) return true;
    i64 t = nv.int64(c, "NSAuxButtonType");
    if (t < 0 || t > 7) {
        nv.fail_entry(c, "NSAuxButtonType is not a button type");
        return false;
    }
    set_int(o, "setButtonType:", t);
    return true;
}
void button_cell_keys(u64 o, u64 c) {
    u64 b1 = word(c, "NSButtonFlags", BF1_KNOWN, "NSButtonFlags has bits Quasar does not read");
    u64 b2 = word(c, "NSButtonFlags2", BF2_KNOWN, "NSButtonFlags2 has bits Quasar does not read");
    if (failed(c)) return;
    if (nv.has(c, "NSButtonFlags")) {
        i64 p = image_position((b1 >> 19) & 0xf);
        if (p < 0) {
            nv.fail_entry(c, "NSButtonFlags has an image position Quasar does not read");
            return;
        }
        set_bool(o, "setBordered:", bit(b1, 23));
        set_int(o, "setImagePosition:", p);
    }
    i64 bezel = -1;
    if (nv.has(c, "NSButtonFlags2")) bezel = i64((b2 & 7) | ((b2 & 0x20) >> 2));
    if (nv.has(c, "NSBezelStyle")) {
        i64 s = nv.int64(c, "NSBezelStyle");
        if (bezel >= 0 && s != bezel) {
            nv.fail_entry(c, "NSBezelStyle and NSButtonFlags2 give different bezel styles");
            return;
        }
        bezel = s;
    }
    if (bezel > 0) set_int(o, "setBezelStyle:", bezel);
    u64 alt = nv.obj(c, "NSAlternateContents");
    if (nv.is_string(alt)) set_obj(o, "setAlternateTitle:", alt);
    u64 key = nv.obj(c, "NSKeyEquivalent");
    if (nv.is_string(key)) set_obj(o, "setKeyEquivalent:", key);
    u64 img = button_image(c, "NSNormalImage");
    if (img != 0) set_obj(o, "setImage:", img);
    // Bit 17 of NSButtonFlags comes with a font in the alternate image's
    // place (Platypus's ScriptExec, NIBS.md §10): the font is read and not
    // applied (the cell's font is NSSupport). A font there without bit 17
    // is still not an image.
    u64 alt_img = 0;
    u64 alt_obj = nv.has(c, "NSAlternateImage") && bit(b1, 17) ? nv.obj(c, "NSAlternateImage") : 0;
    if (alt_obj != 0 && kind(alt_obj, textkit.font_class())) {
        // read, not applied
    } else if (bit(b1, 17)) {
        nv.fail_entry(c, "NSButtonFlags bit 17 without a font for NSAlternateImage");
        return;
    } else {
        alt_img = button_image(c, "NSAlternateImage");
    }
    nv.skip(c, "NSPeriodicDelay");
    nv.skip(c, "NSPeriodicInterval");
    nv.skip(c, "NSBezelTintColor");
}

void text_cell_keys(u64 o, u64 c, u64 f2) {
    u64 tc = nv.obj(c, "NSTextColor");
    if (tc != 0) set_obj(o, "setTextColor:", tc);
    u64 bg = nv.obj(c, "NSBackgroundColor");
    if (bg != 0) set_obj(o, "setBackgroundColor:", bg);
    if (nv.has(c, "NSDrawsBackground")) set_bool(o, "setDrawsBackground:", nv.boolean(c, "NSDrawsBackground"));
    u64 ph = nv.obj(c, "NSPlaceholderString");
    if (nv.is_string(ph)) set_obj(o, "setPlaceholderString:", ph);
    if (nv.has(c, "NSTextBezelStyle")) set_int(o, "setBezelStyle:", nv.int64(c, "NSTextBezelStyle"));
    set_bool(o, "setSendsActionOnEndEditing:", bit(f2, 22));
    // (A13b) The cell's formatter.
    u64 fm = nv.obj(c, "NSFormatter");
    if (fm != 0) {
        if (!kind(fm, classes.find_class("NSFormatter"))) {
            nv.fail_entry(c, "NSFormatter that is not a formatter");
            return;
        }
        set_obj(o, "setFormatter:", fm);
    }
    nv.skip(c, "NSControlBorderShape");
    nv.skip(c, "NSAllowedInputLocales");
    nv.skip(c, "NSCharacterPickerEnabled");
}

// (A12c) NSSearchFieldCell: its two button cells (NSButtonCells aimed at
// the search field cell with _searchFieldSearch: and _searchFieldCancel:,
// as all 5 studied search fields have them), NSMaximumRecents. The
// automatic text completion keys are read and not applied;
// NSSearchFieldFlags must be 06 00 00 00, the value all 5 archive with
// the defaults in their .xib (the meaning of its bits is not known).
void search_button(u64 o, u64 c, str key, str action, str setter) {
    u64 b = nv.obj(c, key);
    if (b == 0) return;
    if (!control.is_button_cell(b)) {
        nv.fail_entry(c, "a search field button that is not an NSButtonCell");
        return;
    }
    u64 a = msg.send0(b, sel("action"));
    if (msg.send0(b, sel("target")) != o || a != sel(action)) {
        nv.fail_entry(c, "a search field button with a target or action Quasar does not read");
        return;
    }
    set_obj(o, setter, b);
}
void search_cell_keys(u64 o, u64 c) {
    search_button(o, c, "NSSearchButtonCell", "_searchFieldSearch:", "setSearchButtonCell:");
    if (failed(c)) return;
    search_button(o, c, "NSCancelButtonCell", "_searchFieldCancel:", "setCancelButtonCell:");
    if (failed(c)) return;
    if (nv.has(c, "NSMaximumRecents")) set_int(o, "setMaximumRecents:", nv.int64(c, "NSMaximumRecents"));
    u64 fl = nv.obj(c, "NSSearchFieldFlags");
    if (fl != 0) {
        bool ok = base.type_of(fl) == base.TYPE_DATA && cfdata.length(fl) == 4;
        if (ok) {
            u64 p = cfdata.bytes(fl);
            ok = base.load8(p) == 6 && base.load8(p + 1) == 0 && base.load8(p + 2) == 0 && base.load8(p + 3) == 0;
        }
        if (!ok) {
            nv.fail_entry(c, "NSSearchFieldFlags other than the studied nibs' 06 00 00 00");
            return;
        }
    }
    nv.skip(c, "NSAutomaticTextCompletionStored");
    nv.skip(c, "NSAutomaticTextCompletionDisabled");
}

// (A12d) NSTokenFieldCell: NSTokenStyle (an NSTokenStyle, 0 to 4),
// NSCompletionDelay, NS.representedObjects (the tokens, an array). Text
// completion is not provided, so its keys are skipped.
void token_cell_keys(u64 o, u64 c) {
    if (nv.has(c, "NSTokenStyle")) {
        i64 st = nv.int64(c, "NSTokenStyle");
        if (st < tokens.STYLE_DEFAULT || st > tokens.STYLE_PLAIN_SQUARED) {
            nv.fail_entry(c, "NSTokenStyle that is not an NSTokenStyle (0 to 4)");
            return;
        }
        set_int(o, "setTokenStyle:", st);
    }
    if (nv.has(c, "NSCompletionDelay")) set_double(o, "setCompletionDelay:", nv.real(c, "NSCompletionDelay"));
    u64 objs = nv.obj(c, "NS.representedObjects");
    if (objs != 0) {
        if (base.type_of(objs) != base.TYPE_ARRAY) {
            nv.fail_entry(c, "NS.representedObjects that is not an array");
            return;
        }
        tokens.set_tokens(o, objs);
    }
    nv.skip(c, "NSAutomaticTextCompletionDisabled");
    nv.skip(c, "NSAutomaticTextCompletionStored");
}

public extern "C" u64 quasar_NSCell_initWithCoder(u64 o, u64 cmd, u64 c) {
    u64 x = cell_set_up(o);
    if (x == 0) return 0;
    // (A13c) The slider, stepper and segmented cells: their keys as A9
    // read them for their control, now sent to the cell.
    if (cells.is_slider_cell(o)) {
        quasar_nib_slider_cell(c, o);
        return o;
    }
    if (cells.is_stepper_cell(o)) {
        quasar_nib_stepper_cell(c, o);
        return o;
    }
    if (cells.is_segmented_cell(o)) {
        quasar_nib_segmented_cell(c, o);
        return o;
    }
    if (control.is_button_cell(o) && !button_type(o, c)) return o;
    u64 f2 = cell_flags(o, c, true);
    if (f2 == 0xffffffffffffffff) return o;
    bool is_button = control.is_button_cell(o);
    u64 ct = nv.obj(c, "NSContents");
    if (ct != 0) {
        if (nsimage.is_image(ct)) set_obj(o, "setImage:", ct);
        else if (nv.is_string(ct)) set_obj(o, is_button ? "setTitle:" : "setStringValue:", ct);
        else if (!is_button && control.is_number(ct) && kind(o, tf_cell_class())) {
            // (A13b) A text field cell's value that is a number (VLC's
            // Open and SimplePreferences, each beside its formatter).
            set_obj(o, "setObjectValue:", ct);
        } else {
            nv.fail_entry(c, "NSContents that is neither a string, an image nor a text field cell's number");
            return o;
        }
    }
    u64 font = nv.obj(c, "NSSupport");
    if (font != 0) {
        if (!kind(font, textkit.font_class())) {
            nv.fail_entry(c, "NSSupport that is not a font");
            return o;
        }
        set_obj(o, "setFont:", font);
    }
    // The control view is the control being decoded, which sets itself as
    // the cell's control view when it takes the cell.
    nv.skip(c, "NSControlView");
    if (nv.has(c, "NSTag")) set_int(o, "setTag:", nv.int64(c, "NSTag"));
    u64 action = nv.obj(c, "NSAction");
    if (nv.is_string(action)) {
        buf.Buf b = buf.make();
        string.utf8(action, &mut b);
        u64 s = sel(buf.view(&b));
        buf.release(&mut b);
        set_obj(o, "setAction:", s);
    }
    u64 target = nv.obj(c, "NSTarget");
    if (target != 0) set_obj(o, "setTarget:", target);
    nv.skip(c, "NSCellIdentifier");
    nv.skip(c, "NSAccessibilityOverriddenAttributes");
    if (failed(c)) return o;
    if (is_button) button_cell_keys(o, c);
    else if (kind(o, tf_cell_class())) text_cell_keys(o, c, f2);
    if (!failed(c) && search.is_search_cell(o)) search_cell_keys(o, c);
    if (!failed(c) && tokens.is_token_cell(o)) token_cell_keys(o, c);
    return o;
}

// ---- controls ----------------------------------------------------------------------------------

u64 slider_class() { return known(1); }
u64 stepper_class() { return known(2); }
u64 segmented_class() { return known(3); }
// Whether control v reads its cell's entry itself.
bool owns_cell(u64 v) { return kind(v, control.cls(control.C_IMAGE_VIEW)) || kind(v, known(7)); }

extern "C" void quasar_nib_control_keys(u64 v, u64 c) {
    if (!owns_cell(v)) {
        u64 cell = nv.obj(c, "NSCell");
        if (cell != 0) {
            if (!kind(cell, control.cls(control.C_CELL))) {
                nv.fail_entry(c, "NSCell that is not a cell");
                return;
            }
            set_obj(v, "setCell:", cell);
        }
    }
    if (nv.has(c, "NSControlContinuous")) set_bool(v, "setContinuous:", nv.boolean(c, "NSControlContinuous"));
    if (nv.has(c, "NSTag")) set_int(v, "setTag:", nv.int64(c, "NSTag"));
    // The cell's settings again, and settings Quasar does not have.
    nv.skip(c, "NSEnabled");
    nv.skip(c, "NSControlTextAlignment");
    nv.skip(c, "NSControlSize");
    nv.skip(c, "NSControlLineBreakMode");
    nv.skip(c, "NSControlUsesSingleLineMode");
    nv.skip(c, "NSControlRefusesFirstResponder");
    nv.skip(c, "NSControlSendActionMask");
    nv.skip(c, "NSControlWritingDirection");
    nv.skip(c, "NSAllowsLogicalLayoutDirection");
    nv.skip(c, "NSControlAllowsExpansionToolTips");
}
extern "C" void quasar_nib_button_keys(u64 v, u64 c) {
    nv.skip(c, "IBNSShadowedSymbolConfiguration");
}
extern "C" void quasar_nib_text_field_keys(u64 v, u64 c) {
    nv.skip(c, "NSTextFieldAlignmentRectInsetsVersion");
    nv.skip(c, "NSAllowsWritingTools");
    nv.skip(c, "NSTextFieldAllowsWritingToolsAffordance");
    nv.skip(c, "NS.resolvesNaturalAlignmentWithBaseWritingDirection");
    nv.skip(c, "NSPreferredMaxLayoutWidth");
}
// (A12d) NSTokenField: NSTokenFieldVersion 2 (the studied nib's),
// NSDragTypes; its cell must be an NSTokenFieldCell (Cyberduck's Bookmark.nib swaps a text
// field with a text field cell to NSTokenField, which Apple's
// documentation does not describe).
extern "C" void quasar_nib_token_field_keys(u64 v, u64 c) {
    if (!tokens.is_token_cell(control.cell_of(v))) {
        nv.fail_entry(c, "an NSTokenField whose cell is not an NSTokenFieldCell");
        return;
    }
    if (nv.int64(c, "NSTokenFieldVersion") != 2) {
        nv.fail_entry(c, "NSTokenFieldVersion other than the studied nib's 2");
        return;
    }
    // Registered as archived (Quasar's token field does not take drops).
    u64 types = nv.obj(c, "NSDragTypes");
    if (types != 0) {
        u64 all = msg.send0(types, sel("allObjects"));
        if (all != 0 && array.count(all) > 0) set_obj(v, "registerForDraggedTypes:", all);
    }
}

// (A12d) NSMatrix. NSMatrixFlags: the studied nibs' 7 matrices are radio
// matrices without empty selection, 0x44000000, with 0x00800000 where the
// .xib autosizes the cells; Apple documents no bits, so other values fail.
public constexpr u64 MATRIX_FLAGS = 0x44000000;
public constexpr u64 MATRIX_AUTOSIZE = 0x00800000;
void send_size(u64 o, str s, geometry.Size z) { msg.send_size(o, sel(s), z); }
extern "C" void quasar_nib_matrix_keys(u64 v, u64 c) {
    u64 f = bitcast::<u64>(nv.int64(c, "NSMatrixFlags")) & 0xffffffff;
    if ((f & ~MATRIX_AUTOSIZE) != MATRIX_FLAGS) {
        nv.fail_entry(c, "NSMatrixFlags other than the studied nibs' radio matrices (44000000, 44800000)");
        return;
    }
    set_int(v, "setMode:", i64(matrix.RADIO));
    set_bool(v, "setAllowsEmptySelection:", false);
    set_bool(v, "setAutosizesCells:", (f & MATRIX_AUTOSIZE) != 0);
    if (nv.has(c, "NSCellClass")) {
        u64 n = nv.obj(c, "NSCellClass");
        u64 k = nv.is_string(n) ? nibcoder.class_for_name(n) : 0;
        if (k == 0 || !matrix.is_cell_class(k)) {
            nv.fail_entry(c, "NSCellClass that is not a cell class Quasar has");
            return;
        }
        set_obj(v, "setCellClass:", k);
    }
    u64 p = nv.obj(c, "NSProtoCell");
    if (p != 0) {
        if (!matrix.is_cell_object(p)) {
            nv.fail_entry(c, "NSProtoCell that is not a cell");
            return;
        }
        set_obj(v, "setPrototype:", p);
    }
    i64 nr = nv.int64(c, "NSNumRows");
    i64 nc = nv.int64(c, "NSNumCols");
    u64 a = nv.obj(c, "NSCells");
    u64 n = a != 0 && msg.responds(a, msg.get(msg.COUNT)) ? msg.send0(a, msg.get(msg.COUNT)) : 0;
    if (nr < 0 || nc < 0 || bitcast::<i64>(n) != nr * nc) {
        nv.fail_entry(c, "NSCells that are not NSNumRows × NSNumCols cells");
        return;
    }
    for (u64 i = 0; i < n; i++) {
        if (!matrix.is_cell_object(msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i))) {
            nv.fail_entry(c, "NSCells with an entry that is not a cell");
            return;
        }
    }
    matrix.nib_cells(v, a, nr, nc);
    if (nv.has(c, "NSCellSize")) send_size(v, "setCellSize:", nv.size(c, "NSCellSize"));
    if (nv.has(c, "NSIntercellSpacing")) send_size(v, "setIntercellSpacing:", nv.size(c, "NSIntercellSpacing"));
    u64 bg = nv.obj(c, "NSBackgroundColor");
    if (bg != 0) set_obj(v, "setBackgroundColor:", bg);
    u64 cbg = nv.obj(c, "NSCellBackgroundColor");
    if (cbg != 0) set_obj(v, "setCellBackgroundColor:", cbg);
    matrix.nib_selection(v, nv.has(c, "NSSelectedRow") ? nv.int64(c, "NSSelectedRow") : -1,
                         nv.has(c, "NSSelectedCol") ? nv.int64(c, "NSSelectedCol") : -1);
    nv.skip(c, "NSCellIsDiscardable");
}

// The cell entry a control reads itself, of class cls, by f(coder, control).
public void read_own_cell(u64 v, u64 c, str cls, u64 f) {
    u64 e = nibcoder.owned_entry(c, "NSCell");
    if (e == 0) return;
    bool ok = nibcoder.owned_read(c, e, cls, f, v);
}
// The cell keys every owned cell has: the flags (to the control, or, for
// the slider, stepper and segmented cells, the cell; the state, editable,
// selectable, bezeled and alignment bits are not applied to them, as
// before A13c), the control view, the font.
public void owned_common(u64 v, u64 c) {
    u64 f2 = cell_flags(v, c, false);
    nv.skip(c, "NSControlView");
    u64 font = nv.obj(c, "NSSupport");
    if (font != 0 && kind(font, textkit.font_class())) set_obj(v, "setFont:", font);
    if (nv.has(c, "NSTag")) set_int(v, "setTag:", nv.int64(c, "NSTag"));
}

extern "C" void quasar_nib_slider_cell(u64 c, u64 v) {
    owned_common(v, c);
    if (nv.has(c, "NSMinValue")) set_double(v, "setMinValue:", nv.real(c, "NSMinValue"));
    if (nv.has(c, "NSMaxValue")) set_double(v, "setMaxValue:", nv.real(c, "NSMaxValue"));
    if (nv.has(c, "NSAltIncValue")) set_double(v, "setAltIncrementValue:", nv.real(c, "NSAltIncValue"));
    if (nv.has(c, "NSNumberOfTickMarks")) set_int(v, "setNumberOfTickMarks:", nv.int64(c, "NSNumberOfTickMarks"));
    if (nv.has(c, "NSAllowsTickMarkValuesOnly")) set_bool(v, "setAllowsTickMarkValuesOnly:", nv.boolean(c, "NSAllowsTickMarkValuesOnly"));
    if (nv.has(c, "NSVertical")) set_bool(v, "setVertical:", nv.boolean(c, "NSVertical"));
    if (nv.has(c, "NSValue")) set_double(v, "setDoubleValue:", nv.real(c, "NSValue"));
    nv.skip(c, "NSTickMarkPosition");
}
// (A13c) The slider's cell must be a slider cell (its state is there).
void cell_must_be(u64 v, u64 c, bool ok, str why) {
    if (!failed(c) && !ok) nv.fail_entry(c, why);
}
extern "C" void quasar_nib_slider_keys(u64 v, u64 c) {
    cell_must_be(v, c, cells.is_slider_cell(control.cell_of(v)), "an NSSlider whose cell is not an NSSliderCell");
}

extern "C" void quasar_nib_stepper_cell(u64 c, u64 v) {
    owned_common(v, c);
    if (nv.has(c, "NSMinValue")) set_double(v, "setMinValue:", nv.real(c, "NSMinValue"));
    if (nv.has(c, "NSMaxValue")) set_double(v, "setMaxValue:", nv.real(c, "NSMaxValue"));
    if (nv.has(c, "NSIncrement")) set_double(v, "setIncrement:", nv.real(c, "NSIncrement"));
    if (nv.has(c, "NSValueWraps")) set_bool(v, "setValueWraps:", nv.boolean(c, "NSValueWraps"));
    if (nv.has(c, "NSAutorepeat")) set_bool(v, "setAutorepeat:", nv.boolean(c, "NSAutorepeat"));
    if (nv.has(c, "NSValue")) set_double(v, "setDoubleValue:", nv.real(c, "NSValue"));
}
extern "C" void quasar_nib_stepper_keys(u64 v, u64 c) {
    cell_must_be(v, c, cells.is_stepper_cell(control.cell_of(v)), "an NSStepper whose cell is not an NSStepperCell");
    // The control's copies of the cell's values (0 and stale in every
    // studied nib); the cell's are applied.
    nv.skip(c, "NSStepperAutorepeat");
    nv.skip(c, "NSStepperIncrement");
    nv.skip(c, "NSStepperMaxValue");
    nv.skip(c, "NSStepperMinValue");
    nv.skip(c, "NSStepperWraps");
}

static u64 SEGMENT = 0;
extern "C" void quasar_nib_segment_item(u64 c, u64 v) {
    i64 i = 0;
    unsafe { i = bitcast::<i64>(SEGMENT); }
    u64 label = nv.obj(c, "NSSegmentItemLabel");
    if (nv.is_string(label)) {
        u64 x1 = msg.send2(v, sel("setLabel:forSegment:"), label, bitcast::<u64>(i));
    }
    u64 img = nv.obj(c, "NSSegmentItemImage");
    if (img != 0) {
        if (!nsimage.is_image(img)) {
            nv.fail_entry(c, "NSSegmentItemImage that is not an image");
            return;
        }
        u64 ignored2 = msg.send2(v, sel("setImage:forSegment:"), img, bitcast::<u64>(i));
    }
    if (nv.has(c, "NSSegmentItemWidth")) send_double_int(v, "setWidth:forSegment:", nv.real(c, "NSSegmentItemWidth"), i);
    if (nv.has(c, "NSSegmentItemTag")) {
        u64 x3 = msg.send2(v, sel("setTag:forSegment:"), bitcast::<u64>(nv.int64(c, "NSSegmentItemTag")), bitcast::<u64>(i));
    }
    if (nv.has(c, "NSSegmentItemSelected")) {
        u64 x4 = msg.send2(v, sel("setSelected:forSegment:"), nv.boolean(c, "NSSegmentItemSelected") ? 1 : 0, bitcast::<u64>(i));
    }
    nv.skip(c, "NSSegmentItemImageScaling");
}
extern "C" void quasar_nib_segmented_cell(u64 c, u64 v) {
    owned_common(v, c);
    if (nv.has(c, "NSSegmentStyle")) set_int(v, "setSegmentStyle:", nv.int64(c, "NSSegmentStyle"));
    if (nv.has(c, "NSTrackingMode")) set_int(v, "setTrackingMode:", nv.int64(c, "NSTrackingMode"));
    u64 e = nibcoder.owned_entry(c, "NSSegmentImages");
    if (e != 0) {
        u64 n = nibcoder.owned_count(c, e);
        if (failed(c)) return;
        set_int(v, "setSegmentCount:", i64(n));
        for (u64 i = 0; i < n && !failed(c); i++) {
            unsafe { SEGMENT = i; }
            u64 item = nibcoder.owned_element(c, e, i);
            if (item == 0) return;
            bool ok = nibcoder.owned_read(c, item, "NSSegmentItem", base.fn_addr(quasar_nib_segment_item), v);
        }
    }
    if (nv.has(c, "NSSelectedSegment")) {
        i64 s = nv.int64(c, "NSSelectedSegment");
        if (s >= 0) set_int(v, "setSelectedSegment:", s);
    }
    nv.skip(c, "NSSegmentDistribution");
}
extern "C" void quasar_nib_segmented_keys(u64 v, u64 c) {
    cell_must_be(v, c, cells.is_segmented_cell(control.cell_of(v)), "an NSSegmentedControl whose cell is not an NSSegmentedCell");
}

extern "C" void quasar_nib_image_cell(u64 c, u64 v) {
    owned_common(v, c);
    if (nv.has(c, "NSAlign")) set_int(v, "setImageAlignment:", nv.int64(c, "NSAlign"));
    if (nv.has(c, "NSScale")) set_int(v, "setImageScaling:", nv.int64(c, "NSScale"));
    if (nv.has(c, "NSStyle")) set_int(v, "setImageFrameStyle:", nv.int64(c, "NSStyle"));
    u64 img = nv.obj(c, "NSContents");
    if (img != 0) {
        if (!nsimage.is_image(img)) {
            nv.fail_entry(c, "NSContents that is not an image");
            return;
        }
        set_obj(v, "setImage:", img);
    }
    nv.skip(c, "NSAnimates");
    nv.skip(c, "NSImageAnimation");
}
extern "C" void quasar_nib_image_view_keys(u64 v, u64 c) {
    read_own_cell(v, c, "NSImageCell", base.fn_addr(quasar_nib_image_cell));
    // Interface Builder's symbol configuration (nil where present).
    nv.skip(c, "IBNSShadowedSymbolConfiguration");
    if (nv.has(c, "NSEditable")) set_bool(v, "setEditable:", nv.boolean(c, "NSEditable"));
    u64 types = nv.obj(c, "NSDragTypes");
    if (types != 0) {
        u64 all = msg.send0(types, sel("allObjects"));
        if (all != 0 && array.count(all) > 0) set_obj(v, "registerForDraggedTypes:", all);
    }
    nv.skip(c, "NSImageViewPlaceholderPrecedence");
    nv.skip(c, "NSPlaceholderImage");
}

extern "C" void quasar_nib_box_keys(u64 v, u64 c) {
    if (nv.has(c, "NSBoxType")) set_int(v, "setBoxType:", nv.int64(c, "NSBoxType"));
    if (nv.has(c, "NSTitlePosition")) set_int(v, "setTitlePosition:", nv.int64(c, "NSTitlePosition"));
    u64 tc = nv.obj(c, "NSTitleCell");
    if (tc != 0) {
        if (!kind(tc, control.cls(control.C_CELL))) {
            nv.fail_entry(c, "NSTitleCell that is not a cell");
            return;
        }
        set_obj(v, "setTitle:", msg.send0(tc, sel("stringValue")));
        u64 f = msg.send0(tc, sel("font"));
        if (f != 0) set_obj(v, "setTitleFont:", f);
    }
    u64 cv = nv.obj(c, "NSContentView");
    if (cv != 0) {
        if (!kind(cv, view.view_class())) {
            nv.fail_entry(c, "NSContentView that is not a view");
            return;
        }
        // Already a subview (NSSubviews): -setContentView: adds it again,
        // which moves it, and places it.
        set_obj(v, "setContentView:", cv);
    }
    if (nv.has(c, "NSOffsets")) {
        geometry.Size m = nv.size(c, "NSOffsets");
        @callconv(c) void fn(u64, u64, geometry.Size) f = quasar_nibcontrols_stub_size;
        u64 sl = sel("setContentViewMargins:");
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(v, sl);
            f(v, sl, m);
        }
    }
    if (nv.has(c, "NSTransparent")) set_bool(v, "setTransparent:", nv.boolean(c, "NSTransparent"));
    nv.skip(c, "NSBorderType");
    nv.skip(c, "NSFullyTransparent");
    nv.skip(c, "IBNSBoxIsUsingDocumentContentView");
}

extern "C" void quasar_nib_progress_keys(u64 v, u64 c) {
    if (nv.has(c, "NSpiFlags")) {
        u64 f = word(c, "NSpiFlags", PI_KNOWN, "NSpiFlags has bits Quasar does not read");
        if (failed(c)) return;
        set_bool(v, "setIndeterminate:", bit(f, 1));
        set_int(v, "setStyle:", bit(f, 12) ? 1 : 0);
        set_bool(v, "setDisplayedWhenStopped:", !bit(f, 13));
        set_int(v, "setControlSize:", bit(f, 8) ? 1 : 0);
    }
    if (nv.has(c, "NSMinValue")) set_double(v, "setMinValue:", nv.real(c, "NSMinValue"));
    if (nv.has(c, "NSMaxValue")) set_double(v, "setMaxValue:", nv.real(c, "NSMaxValue"));
    if (nv.has(c, "NSProgressIndicatorDoubleValue")) set_double(v, "setDoubleValue:", nv.real(c, "NSProgressIndicatorDoubleValue"));
}

// ---- Foundation's values in nibs ------------------------------------------------------------

// NSNumberFormatter: the formatter's settings are NS.attributes, by
// property name; the NS.* keys beside it are the formatter's 10.0-style
// state again, read and not applied. (A13a) NS.attributes'
// formatterBehavior says which behaviour the formatter has; Apple's
// documentation names the cases (NSNumberFormatterBehavior10_0, before
// macOS 10.4; Behavior10_4) without their numbers, and the studied .xib
// sources show them: formatterBehavior="10_0" is archived as 1000,
// "custom10_4" and "default10_4" as 1040. Quasar's formatter has the 10.4
// behaviour: 1040 is applied; 1000, another value, or none fails.
public constexpr i64 BEHAVIOR_10_0 = 1000;
public constexpr i64 BEHAVIOR_10_4 = 1040;
str<'static> formatter_applied(u32 i) {
    switch (i) {
        case 0: return "allowsFloats";
        case 1: return "alwaysShowsDecimalSeparator";
        case 2: return "decimalSeparator";
        case 3: return "groupingSeparator";
        case 4: return "groupingSize";
        case 5: return "lenient";
        case 6: return "locale";
        case 7: return "maximum";
        case 8: return "maximumFractionDigits";
        case 9: return "maximumIntegerDigits";
        case 10: return "minimum";
        case 11: return "minimumFractionDigits";
        case 12: return "minimumIntegerDigits";
        case 13: return "negativeFormat";
        case 14: return "negativeInfinitySymbol";
        case 15: return "negativeSuffix";
        case 16: return "nilSymbol";
        case 17: return "numberStyle";
        case 18: return "positiveFormat";
        case 19: return "positiveInfinitySymbol";
        case 20: return "positiveSuffix";
        case 21: return "roundingMode";
        case 22: return "secondaryGroupingSize";
        case 23: return "usesGroupingSeparator";
        default: return "";
    }
}
constexpr u32 FORMATTER_APPLIED = 24;
// Read and not applied: settings Quasar's formatter does not have.
str<'static> formatter_not_applied(u32 i) {
    switch (i) {
        case 0: return "attributedStringForZero";
        case 1: return "formatWidth";
        case 2: return "generatesDecimalNumbers";
        case 3: return "paddingPosition";
        case 4: return "roundingIncrement";
        case 5: return "formatterBehavior";
        default: return "";
    }
}
constexpr u32 FORMATTER_NOT_APPLIED = 6;

extern "C" void quasar_nib_rounding_handler(u64 c, u64 arg) {
    // The formatter's roundingMode attribute applies; the handler's
    // rounding mode and exceptions are read and not applied.
    nv.skip(c, "NS.roundingmode");
    nv.skip(c, "NS.raise.dividebyzero");
    nv.skip(c, "NS.raise.overflow");
    nv.skip(c, "NS.raise.underflow");
}

public extern "C" u64 quasar_NSNumberFormatter_initWithCoder(u64 o, u64 cmd, u64 c) {
    u64 x = fnumfmt.quasar_NSNumberFormatter_init(o, 0);
    u64 attrs = nv.obj(c, "NS.attributes");
    u64 bkey = string.from_str("formatterBehavior");
    u64 bv = attrs != 0 ? msg.send1(attrs, sel("objectForKey:"), bkey) : 0;
    object.release(bkey);
    i64 behavior = bv != 0 ? bitcast::<i64>(msg.send0(bv, sel("integerValue"))) : 0;
    if (bv == 0) {
        nibcoder.coder_fail(c, "class NSNumberFormatter: a formatter without formatterBehavior");
        return o;
    }
    if (behavior == BEHAVIOR_10_0) {
        nibcoder.coder_fail(c, "class NSNumberFormatter: a formatter of the 10.0 behaviour (formatterBehavior 1000)");
        return o;
    }
    if (behavior != BEHAVIOR_10_4) {
        nibcoder.coder_fail(c, "class NSNumberFormatter: a formatterBehavior other than 1000 (10.0) or 1040 (10.4)");
        return o;
    }
    if (attrs != 0) {
        u64 keys = msg.send0(attrs, sel("allKeys"));
        i64 n = keys == 0 ? 0 : array.count(keys);
        for (i64 i = 0; i < n && !failed(c); i++) {
            u64 k = array.value(keys, i);
            u64 v = msg.send1(attrs, sel("objectForKey:"), k);
            bool known = false;
            for (u32 j = 0; j < FORMATTER_APPLIED && !known; j++) {
                if (nv.text_is(k, formatter_applied(j))) {
                    known = true;
                    u64 r = msg.send2(o, sel("setValue:forKey:"), v, k);
                }
            }
            for (u32 j = 0; j < FORMATTER_NOT_APPLIED && !known; j++) known = nv.text_is(k, formatter_not_applied(j));
            if (!known) {
                u64 m = string.empty_mutable();
                string.append_str(m, "class NSNumberFormatter: attribute ");
                if (nv.is_string(k)) string.append(m, k);
                string.append_str(m, " is not read");
                nibcoder.coder_fail_text(c, m);
                object.release(m);
                return o;
            }
        }
    }
    u64 e = nibcoder.owned_entry(c, "NS.rounding");
    if (e != 0) {
        bool ok = nibcoder.owned_read(c, e, "NSDecimalNumberHandler", base.fn_addr(quasar_nib_rounding_handler), 0);
    }
    nv.skip(c, "NS.allowsfloats");
    nv.skip(c, "NS.decimal");
    nv.skip(c, "NS.hasthousands");
    nv.skip(c, "NS.localized");
    nv.skip(c, "NS.max");
    nv.skip(c, "NS.min");
    nv.skip(c, "NS.nan");
    nv.skip(c, "NS.negativeattrs");
    nv.skip(c, "NS.negativeformat");
    nv.skip(c, "NS.nil");
    nv.skip(c, "NS.positiveattrs");
    nv.skip(c, "NS.positiveformat");
    nv.skip(c, "NS.thousand");
    nv.skip(c, "NS.zero");
    return o;
}

// NSDecimalNumberPlaceholder (an NSDecimalNumber): mantissa × 10^exponent,
// the mantissa NS.length 16-bit words, least significant first
// (NS.mantissa.bo 1). An NSNumber of that value (+1).
extern "C" u64 quasar_nib_decimal_number(u64 c) {
    u64 m = nv.obj(c, "NS.mantissa");
    i64 len = nv.int64(c, "NS.length");
    i64 exp = nv.int64(c, "NS.exponent");
    bool neg = nv.boolean(c, "NS.negative");
    nv.skip(c, "NS.compact");
    if (nv.int64(c, "NS.mantissa.bo") != 1 || m == 0 || base.type_of(m) != base.TYPE_DATA || len < 0 || len > 8 ||
        cfdata.length(m) < len * 2) {
        nibcoder.coder_fail(c, "class NSDecimalNumberPlaceholder: a mantissa Quasar does not read");
        return 0;
    }
    u64 p = cfdata.bytes(m);
    f64 v = 0.0;
    for (i64 i = len - 1; i >= 0; i--) {
        u64 w = u64(base.load8(p + u64(i) * 2)) | (u64(base.load8(p + u64(i) * 2 + 1)) << 8);
        v = v * 65536.0 + f64(w);
    }
    unsafe { v = v * pow(10.0, f64(exp)); }
    if (neg) v = -v;
    if (v == f64(i64(v)) && v < 9.0e15 && v > -9.0e15) return number.make_int(i64(v));
    return number.make_double(v);
}

// NSAttributedString: NSString with NSAttributes (+1).
extern "C" u64 quasar_nib_attributed_string(u64 c) {
    u64 s = nv.obj(c, "NSString");
    u64 attrs = nv.obj(c, "NSAttributes");
    if (!nv.is_string(s)) {
        nibcoder.coder_fail(c, "class NSAttributedString: NSString that is not a string");
        return 0;
    }
    u64 k = known(4);
    u64 a = msg.send0(k, sel("alloc"));
    return msg.send2(a, sel("initWithString:attributes:"), s, attrs);
}

// NSLocale: NS.identifier ("" is the system's locale) (+1).
extern "C" u64 quasar_nib_locale(u64 c) {
    u64 id = nv.obj(c, "NS.identifier");
    if (!nv.is_string(id)) {
        nibcoder.coder_fail(c, "class NSLocale: NS.identifier that is not a string");
        return 0;
    }
    u64 k = known(5);
    u64 a = msg.send0(k, sel("alloc"));
    return msg.send1(a, sel("initWithLocaleIdentifier:"), id);
}

// NSParagraphStyle: alignment and line break mode; tabs only when absent.
public extern "C" u64 quasar_NSParagraphStyle_initWithCoder(u64 o, u64 cmd, u64 c) {
    u64 k = classes.isa(o);
    nsobject.dispose(o);
    u64 m = msg.send0(msg.send0(known(6), sel("alloc")), sel("init"));
    if (nv.has(c, "NSAlignment")) set_int(m, "setAlignment:", nv.int64(c, "NSAlignment"));
    if (nv.has(c, "NSLineBreakMode")) set_int(m, "setLineBreakMode:", nv.int64(c, "NSLineBreakMode"));
    nv.skip(c, "NSAllowsTighteningForTruncation");
    if (nv.obj(c, "NSTabStops") != 0) {
        nibcoder.coder_fail(c, "class NSParagraphStyle: tab stops (NSTabStops), which Quasar does not read");
    }
    if (k == known(6)) return m;
    u64 r = msg.send0(m, sel("copy"));
    fbase.release(m);
    return r;
}

// ---- NSImage and TIFF -----------------------------------------------------------------------

// A baseline TIFF (TIFF 6.0, Part 1) reader for what Quasar takes:
// uncompressed, 8 bits a sample, chunky, grey (with or without alpha) or
// RGB(A), in strips. The rep (+1), or 0 with *why set.
struct Tiff {
    u64 p;
    u64 n;
    bool le;
}
u64 t16(Tiff t, u64 o) {
    if (o + 2 > t.n) return 0xffffffffffffffff;
    u64 a = u64(base.load8(t.p + o));
    u64 b = u64(base.load8(t.p + o + 1));
    return t.le ? a | (b << 8) : (a << 8) | b;
}
u64 t32(Tiff t, u64 o) {
    u64 a = t16(t, o);
    u64 b = t16(t, o + 2);
    if (a == 0xffffffffffffffff || b == 0xffffffffffffffff) return 0xffffffffffffffff;
    return t.le ? a | (b << 16) : (a << 16) | b;
}
// Value k of the IFD entry at e (SHORT or LONG), or ~0.
u64 tvalue(Tiff t, u64 e, u64 k) {
    u64 ty = t16(t, e + 2);
    u64 cnt = t32(t, e + 4);
    if (cnt == 0xffffffffffffffff || k >= cnt) return 0xffffffffffffffff;
    u64 sz = ty == 3 ? 2 : (ty == 4 ? 4 : 0);
    if (sz == 0) return 0xffffffffffffffff;
    u64 at = cnt * sz <= 4 ? e + 8 : t32(t, e + 8);
    if (at == 0xffffffffffffffff) return at;
    return sz == 2 ? t16(t, at + k * 2) : t32(t, at + k * 4);
}
u64 tcount(Tiff t, u64 e) { return t32(t, e + 4); }

u64 tiff_rep(u64 d, str& why) {
    Tiff t = Tiff{cfdata.bytes(d), u64(cfdata.length(d)), false};
    if (t.n < 8) {
        *why = "TIFF data cut short";
        return 0;
    }
    u8 b0 = base.load8(t.p);
    u8 b1 = base.load8(t.p + 1);
    if (b0 == 0x49 && b1 == 0x49) t.le = true;
    else if (!(b0 == 0x4d && b1 == 0x4d)) {
        *why = "data that is not TIFF";
        return 0;
    }
    if (t16(t, 2) != 42) {
        *why = "data that is not TIFF";
        return 0;
    }
    u64 ifd = t32(t, 4);
    u64 ne = t16(t, ifd);
    if (ne == 0xffffffffffffffff || ifd + 2 + ne * 12 > t.n) {
        *why = "a TIFF directory past the data";
        return 0;
    }
    u64 w = 0;
    u64 h = 0;
    u64 spp = 1;
    u64 comp = 1;
    u64 photo = 0xffffffffffffffff;
    u64 planar = 1;
    u64 rps = 0xffffffffffffffff;
    u64 e_bps = 0;
    u64 e_off = 0;
    u64 e_cnt = 0;
    u64 extra = 0;
    for (u64 i = 0; i < ne; i++) {
        u64 e = ifd + 2 + i * 12;
        u64 tag = t16(t, e);
        if (tag == 256) w = tvalue(t, e, 0);
        else if (tag == 257) h = tvalue(t, e, 0);
        else if (tag == 258) e_bps = e;
        else if (tag == 259) comp = tvalue(t, e, 0);
        else if (tag == 262) photo = tvalue(t, e, 0);
        else if (tag == 273) e_off = e;
        else if (tag == 277) spp = tvalue(t, e, 0);
        else if (tag == 278) rps = tvalue(t, e, 0);
        else if (tag == 279) e_cnt = e;
        else if (tag == 284) planar = tvalue(t, e, 0);
        else if (tag == 338) extra = tvalue(t, e, 0);
    }
    if (comp != 1 || planar != 1) {
        *why = "compressed or planar TIFF data, which Quasar does not read";
        return 0;
    }
    if (w == 0 || h == 0 || w > 16384 || h > 16384 || spp == 0 || spp > 4 || e_off == 0 ||
        !(photo == 0 || photo == 1 || (photo == 2 && spp >= 3))) {
        *why = "a TIFF image Quasar does not read (size, samples or colour)";
        return 0;
    }
    for (u64 k = 0; k < spp; k++) {
        u64 b = e_bps == 0 ? 1 : tvalue(t, e_bps, e_bps != 0 && tcount(t, e_bps) == 1 ? 0 : k);
        if (b != 8) {
            *why = "TIFF samples that are not 8 bits, which Quasar does not read";
            return 0;
        }
    }
    if (rps == 0xffffffffffffffff || rps == 0 || rps > h) rps = h;
    u64 r = nsimage.make_rep(w, h);
    if (r == 0) {
        *why = "a TIFF image too large";
        return 0;
    }
    fbase.retain(r);
    u64[4] px = {0, 0, 0, 0};
    u64 row_bytes = w * spp;
    for (u64 y = 0; y < h; y++) {
        u64 strip = y / rps;
        u64 so = tvalue(t, e_off, strip);
        u64 start = so + (y % rps) * row_bytes;
        if (so == 0xffffffffffffffff || start + row_bytes > t.n) {
            fbase.release(r);
            *why = "TIFF strips past the data";
            return 0;
        }
        for (u64 x = 0; x < w; x++) {
            u64 q = t.p + start + x * spp;
            u64 a = 255;
            if (photo == 2) {
                px[0] = u64(base.load8(q));
                px[1] = u64(base.load8(q + 1));
                px[2] = u64(base.load8(q + 2));
                if (spp == 4) a = u64(base.load8(q + 3));
            } else {
                u64 g = u64(base.load8(q));
                if (photo == 0) g = 255 - g;
                px[0] = g;
                px[1] = g;
                px[2] = g;
                if (spp >= 2) a = u64(base.load8(q + 1));
            }
            // Associated alpha (ExtraSamples 1): the colour is
            // premultiplied; the rep's pixels are not.
            if (extra == 1 && a > 0 && a < 255) {
                for (usize k = 0; k < 3; k++) px[k] = px[k] * 255 / a;
            }
            px[3] = a;
            unsafe { nsimage.quasar_NSBitmapImageRep_setPixel(r, 0, u64(usize(addr(&mut px[0]))), i64(x), i64(y)); }
        }
    }
    return r;
}

public extern "C" u64 quasar_NSBitmapImageRep_initWithCoder(u64 o, u64 cmd, u64 c) {
    nsobject.dispose(o);
    u64 d = nv.obj(c, "NSTIFFRepresentation");
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) {
        nibcoder.coder_fail(c, "class NSBitmapImageRep: an image rep without NSTIFFRepresentation");
        return 0;
    }
    str why = "";
    u64 r = tiff_rep(d, &mut why);
    if (r == 0) {
        u64 m = string.empty_mutable();
        string.append_str(m, "class NSBitmapImageRep: ");
        string.append_str(m, why);
        nibcoder.coder_fail_text(c, m);
        object.release(m);
    }
    return r;
}

public extern "C" u64 quasar_NSImage_initWithCoder(u64 o, u64 cmd, u64 c) {
    geometry.Size s = nv.size(c, "NSSize");
    u64 x = nsimage.quasar_NSImage_initWithSize(o, 0, s);
    u64 reps = nv.obj(c, "NSReps");
    if (reps != 0) {
        // Each element: [the rep's kind (0), the rep].
        for (i64 i = 0; i < array.count(reps) && !failed(c); i++) {
            u64 pair = array.value(reps, i);
            u64 rep = 0;
            if (pair != 0 && base.type_of(pair) == base.TYPE_ARRAY && array.count(pair) == 2) rep = array.value(pair, 1);
            if (!nsimage.is_rep(rep)) {
                nibcoder.coder_fail(c, "class NSImage: NSReps holds something other than [kind, image rep]");
                return o;
            }
            set_obj(o, "addRepresentation:", rep);
        }
    }
    // The background colour, flags and resizing mode Interface Builder
    // keeps (the material's are the defaults).
    nv.skip(c, "NSColor");
    nv.skip(c, "NSImageFlags");
    nv.skip(c, "NSResizingMode");
    return o;
}

// ---- install ----------------------------------------------------------------------------------

public void install() {
    unsafe {
        KNOWN[0] = classes.find_class("NSTextFieldCell");
        KNOWN[1] = classes.find_class("NSSlider");
        KNOWN[2] = classes.find_class("NSStepper");
        KNOWN[3] = classes.find_class("NSSegmentedControl");
        KNOWN[4] = classes.find_class("NSAttributedString");
        KNOWN[5] = classes.find_class("NSLocale");
        KNOWN[6] = classes.find_class("NSMutableParagraphStyle");
        KNOWN[7] = classes.find_class("NSPopUpButton");
    }
    u64 cell = control.cls(control.C_CELL);
    u64 bcell = control.cls(control.C_BUTTON_CELL);
    u64 tfcell = known(0);
    u64 scell = classes.find_class("NSSecureTextFieldCell");
    register_cell(cell, base.fn_addr(control.quasar_NSCell_init));
    register_cell(bcell, base.fn_addr(control.quasar_NSButtonCell_init));
    register_cell(tfcell, base.fn_addr(fields.quasar_NSTextFieldCell_init));
    register_cell(scell, base.fn_addr(fields.quasar_NSSecureTextFieldCell_init));
    register_cell(search.cell_class(), base.fn_addr(search.quasar_NSSearchFieldCell_init));
    register_cell(tokens.cell_class(), base.fn_addr(tokens.quasar_NSTokenFieldCell_init));
    fbase.im(cell, "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSCell_initWithCoder));

    u64 ctl = control.cls(control.C_CONTROL);
    nv.register_view(ctl, base.fn_addr(control.quasar_NSControl_initWithFrame), base.fn_addr(quasar_nib_control_keys));
    nv.register_view(control.cls(control.C_BUTTON), 0, base.fn_addr(quasar_nib_button_keys));
    nv.register_view(classes.find_class("NSTextField"), base.fn_addr(fields.quasar_NSTextField_initWithFrame), base.fn_addr(quasar_nib_text_field_keys));
    register_cell(cells.slider_cell_class(), base.fn_addr(cells.quasar_NSSliderCell_init));
    register_cell(cells.stepper_cell_class(), base.fn_addr(cells.quasar_NSStepperCell_init));
    register_cell(cells.segmented_cell_class(), base.fn_addr(control.quasar_NSCell_init));
    nv.register_view(slider_class(), 0, base.fn_addr(quasar_nib_slider_keys));
    nv.register_view(stepper_class(), 0, base.fn_addr(quasar_nib_stepper_keys));
    nv.register_view(segmented_class(), 0, base.fn_addr(quasar_nib_segmented_keys));
    nv.register_view(control.cls(control.C_IMAGE_VIEW), 0, base.fn_addr(quasar_nib_image_view_keys));
    nv.register_view(control.cls(control.C_BOX), base.fn_addr(control.quasar_NSBox_initWithFrame), base.fn_addr(quasar_nib_box_keys));
    nv.register_view(tokens.field_class(), 0, base.fn_addr(quasar_nib_token_field_keys));
    nv.register_view(matrix.matrix_class(), base.fn_addr(matrix.quasar_NSMatrix_initWithFrame), base.fn_addr(quasar_nib_matrix_keys));
    nv.register_view(control.cls(control.C_PROGRESS), base.fn_addr(control.quasar_NSProgressIndicator_initWithFrame), base.fn_addr(quasar_nib_progress_keys));

    fbase.im(classes.find_class("NSNumberFormatter"), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSNumberFormatter_initWithCoder));
    fbase.im(classes.find_class("NSParagraphStyle"), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSParagraphStyle_initWithCoder));
    fbase.im(nsimage.image_class(), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSImage_initWithCoder));
    fbase.im(nsimage.rep_class(), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSBitmapImageRep_initWithCoder));
    // The entries their owners read, which the nib's records list too.
    nibcoder.owned_class_name("NSSegmentItem");
    nibcoder.owned_class_name("NSImageCell");
    nibcoder.owned_class_name("NSDecimalNumberHandler");
    nibcoder.hook("NSButtonImageSource", base.fn_addr(quasar_nib_image_source));
    nibcoder.hook("NSDecimalNumberPlaceholder", base.fn_addr(quasar_nib_decimal_number));
    nibcoder.hook("NSAttributedString", base.fn_addr(quasar_nib_attributed_string));
    nibcoder.hook("NSLocale", base.fn_addr(quasar_nib_locale));
}
