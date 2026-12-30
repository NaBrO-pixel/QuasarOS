// emulator.cocoa.tokens: NSTokenFieldCell and NSTokenField (docs/APPKIT.md
// A12d, docs/FRAMEWORKS.md §7e), from AppKit's documentation of the two
// classes and of NSTokenFieldDelegate.
//
// A token field is a text field (cocoa/fields.nc: the field editor, the
// delegate's text notifications, the action on Return) whose value is an
// array of represented objects, drawn as tokens before the text being
// typed. The field's objectValue is that array; setObjectValue: takes an
// array (its elements become the tokens), a string (tokenized as typed
// text is) or nil. stringValue is the tokens' display strings joined by
// ", " (Quasar's choice; Apple's documentation does not give it). The
// cell keeps the tokens; its own objectValue stays the text being typed
// (Quasar's field editor reads it).
//
// Tokenizing: when the typed text holds a character of
// tokenizingCharacterSet (by default the comma), the text before the last
// such character is split at each of them; each piece, without leading
// and trailing white space, and if not empty, is an editing string, made a
// represented object by the delegate's
// tokenField:representedObjectForEditingString: (none: the string
// itself; nil: no token). The delegate's tokenField:shouldAddObjects:
// atIndex: may then change or refuse them (nil: none added). The text
// after the last tokenizing character stays typed. Return, and the end of
// the editing (Tab, a click elsewhere), tokenize what is left. Delete with
// the caret at the start of the typed text removes the last token
// (Quasar's choice: Apple's documentation does not describe it).
//
// Each token shows the delegate's
// tokenField:displayStringForRepresentedObject: (none or nil: the object
// if it is a string, else its description), in the style the delegate's
// tokenField:styleForRepresentedObject: gives, else the cell's tokenStyle
// (NSTokenStyle: default and rounded draw a rounded token, squared a
// square one, plain squared a square one without a border, none the text
// alone; QuasarOS's look, in the palette's colours). Tokens are laid out
// in one line and the typed text starts after them.
//
// completionDelay is kept (completions are not offered: the delegate's
// tokenField:completionsForSubstring:indexOfToken:indexOfSelectedItem:
// is not called). Quasar's defaultCompletionDelay is 0 (the value the
// studied nib archives; Apple's documentation gives none).
//
// Not done (planned): completions, selecting tokens with clicks and keys,
// editing a token (tokenField:editingStringForRepresentedObject:),
// tokens' menus, the pasteboard methods of the delegate, wrapping tokens
// to more lines, the cell's delegate (NSTokenFieldCellDelegate).
@mode(controlled) module emulator.cocoa.tokens;

import emulator.cocoa.control;
import emulator.cocoa.fields;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.view;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

// 0 NSTokenFieldCell, 1 NSTokenField.
static u64[2] CLS = {};
public u64 cell_class() { unsafe { return CLS[0]; } }
public u64 field_class() { unsafe { return CLS[1]; } }
public bool is_token_cell(u64 c) { return c != 0 && cell_class() != 0 && fbase.kind_of(c, cell_class()); }
public bool is_token_field(u64 v) { return v != 0 && field_class() != 0 && fbase.kind_of(v, field_class()); }

// The styles (NSTokenStyle).
public constexpr i64 STYLE_DEFAULT = 0;
public constexpr i64 STYLE_NONE = 1;
public constexpr i64 STYLE_ROUNDED = 2;
public constexpr i64 STYLE_SQUARED = 3;
public constexpr i64 STYLE_PLAIN_SQUARED = 4;

// After NSTextFieldCell: +0 the tokens (an NSMutableArray), +8 tokenStyle,
// +16 completionDelay, +24 tokenizingCharacterSet (retained; 0: the
// default).
constexpr u64 K_TOKENS = u64(fields.TF_CELL_SIZE) + 0;
constexpr u64 K_STYLE = u64(fields.TF_CELL_SIZE) + 8;
constexpr u64 K_DELAY = u64(fields.TF_CELL_SIZE) + 16;
constexpr u64 K_SET = u64(fields.TF_CELL_SIZE) + 24;
constexpr u32 CELL_SIZE = fields.TF_CELL_SIZE + 32;
constexpr f64 PAD = 6.0;
constexpr f64 GAP = 3.0;

u64 cell_of(u64 v) { return control.cell_of(v); }
bool token_cell(u64 v) { return is_token_cell(cell_of(v)); }
u64 tokens(u64 v) { return rd(cell_of(v), K_TOKENS); }
u64 count(u64 a) { return msg.send0(a, msg.get(msg.COUNT)); }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }

// ---- NSTokenFieldCell -----------------------------------------------------------------------------

static u64 DEFAULT_SET = 0;
public extern "C" u64 quasar_NSTokenFieldCell_defaultTokenizingCharacterSet(u64 k, u64 cmd) {
    unsafe {
        if (DEFAULT_SET == 0) {
            u64 comma = string.from_str(",");
            DEFAULT_SET = fbase.retain(msg.send1(fbase.cls(fbase.NSCHARACTERSET), sel("characterSetWithCharactersInString:"), comma));
            object.release(comma);
        }
        return DEFAULT_SET;
    }
}
public extern "C" f64 quasar_NSTokenFieldCell_defaultCompletionDelay(u64 k, u64 cmd) { return 0.0; }
public extern "C" u64 quasar_NSTokenFieldCell_init(u64 c, u64 cmd) {
    u64 x = fields.quasar_NSTextFieldCell_init(c, cmd);
    // As a token field: editable, selectable, bezeled, with a background.
    wr(c, control.L_EDITABLE, 1);
    wr(c, control.L_SELECTABLE, 1);
    wr(c, control.L_BEZELED, 1);
    x = msg.send1(c, sel("setDrawsBackground:"), 1);
    wr(c, K_TOKENS, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    return c;
}
public extern "C" void quasar_NSTokenFieldCell_dealloc(u64 c, u64 cmd) {
    if (rd(c, K_TOKENS) != 0) fbase.release(rd(c, K_TOKENS));
    if (rd(c, K_SET) != 0) fbase.release(rd(c, K_SET));
    fields.quasar_NSTextFieldCell_dealloc(c, cmd);
}
public extern "C" u64 quasar_NSTokenFieldCell_copyWithZone(u64 c, u64 cmd, u64 z) {
    u64 n = fields.quasar_NSTextFieldCell_copyWithZone(c, cmd, z);
    wr(n, K_TOKENS, msg.send0(rd(c, K_TOKENS), sel("mutableCopy")));
    if (rd(n, K_SET) != 0) fbase.retain(rd(n, K_SET));
    return n;
}
public extern "C" i64 quasar_NSTokenFieldCell_tokenStyle(u64 c, u64 cmd) { return bitcast::<i64>(rd(c, K_STYLE)); }
public extern "C" void quasar_NSTokenFieldCell_setTokenStyle(u64 c, u64 cmd, i64 s) {
    if (s < STYLE_DEFAULT || s > STYLE_PLAIN_SQUARED) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTokenFieldCell setTokenStyle:]: not an NSTokenStyle");
    wr(c, K_STYLE, bitcast::<u64>(s));
    control.changed(c);
}
public extern "C" f64 quasar_NSTokenFieldCell_completionDelay(u64 c, u64 cmd) { return control.getf(c, K_DELAY); }
public extern "C" void quasar_NSTokenFieldCell_setCompletionDelay(u64 c, u64 cmd, f64 d) { control.setf(c, K_DELAY, d < 0.0 ? 0.0 : d); }
public extern "C" u64 quasar_NSTokenFieldCell_tokenizingCharacterSet(u64 c, u64 cmd) {
    u64 s = rd(c, K_SET);
    return s != 0 ? s : quasar_NSTokenFieldCell_defaultTokenizingCharacterSet(0, 0);
}
public extern "C" void quasar_NSTokenFieldCell_setTokenizingCharacterSet(u64 c, u64 cmd, u64 s) {
    if (s != 0 && !fbase.kind_of(s, fbase.cls(fbase.NSCHARACTERSET))) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTokenFieldCell setTokenizingCharacterSet:]: not an NSCharacterSet");
    }
    control.swap(c, K_SET, s, true);
}
// The cell's tokens set directly (a nib's NS.representedObjects).
public void set_tokens(u64 c, u64 a) {
    u64 x = msg.send0(rd(c, K_TOKENS), sel("removeAllObjects"));
    if (a != 0) x = msg.send1(rd(c, K_TOKENS), sel("addObjectsFromArray:"), a);
}

// ---- the delegate -----------------------------------------------------------------------------

u64 delegate_of(u64 v) { return msg.send0(v, sel("delegate")); }
// The represented object for an editing string (0: none).
u64 represent(u64 v, u64 s) {
    u64 d = delegate_of(v);
    u64 k = sel("tokenField:representedObjectForEditingString:");
    if (d != 0 && msg.responds(d, k)) return msg.send2(d, k, v, s);
    return s;
}
u64 display_string(u64 v, u64 o) {
    u64 d = delegate_of(v);
    u64 k = sel("tokenField:displayStringForRepresentedObject:");
    if (d != 0 && msg.responds(d, k)) {
        u64 s = msg.send2(d, k, v, o);
        if (control.is_string(s)) return s;
    }
    if (control.is_string(o)) return o;
    return msg.send0(o, sel("description"));
}
i64 style_of(u64 v, u64 o) {
    u64 d = delegate_of(v);
    u64 k = sel("tokenField:styleForRepresentedObject:");
    i64 s = bitcast::<i64>(rd(cell_of(v), K_STYLE));
    if (d != 0 && msg.responds(d, k)) s = bitcast::<i64>(msg.send2(d, k, v, o));
    return s < STYLE_DEFAULT || s > STYLE_PLAIN_SQUARED ? STYLE_DEFAULT : s;
}

// ---- tokenizing -------------------------------------------------------------------------------

bool tokenizing(u64 v, u16 ch) {
    u64 set = quasar_NSTokenFieldCell_tokenizingCharacterSet(cell_of(v), 0);
    return msg.send1_bool(set, sel("characterIsMember:"), u64(ch));
}
bool white(u16 ch) { return ch == 32 || ch == 9 || ch == 10 || ch == 13; }
// The represented objects of s's pieces (+1, an NSMutableArray).
u64 pieces(u64 v, u64 s) {
    u64 out = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    i64 n = s != 0 ? string.length(s) : 0;
    i64 start = 0;
    for (i64 i = 0; i <= n; i++) {
        if (i < n && !tokenizing(v, string.at(s, i))) continue;
        i64 a = start;
        i64 b = i;
        while (a < b && white(string.at(s, a))) a++;
        while (b > a && white(string.at(s, b - 1))) b--;
        start = i + 1;
        if (a == b) continue;
        u64 piece = string.quasar_CFStringCreateWithSubstring(0, s, string.Range{a, b - a});
        u64 o = represent(v, piece);
        if (o != 0) u64 x = msg.send1(out, msg.get(msg.ADD_OBJECT), o);
        object.release(piece);
    }
    return out;
}
// Adds the tokens of s at the end (the delegate may change them).
void add_from(u64 v, u64 s, bool ask) {
    u64 objs = pieces(v, s);
    u64 add = objs;
    u64 d = delegate_of(v);
    u64 k = sel("tokenField:shouldAddObjects:atIndex:");
    if (ask && count(objs) > 0 && d != 0 && msg.responds(d, k)) add = msg.send3(d, k, v, objs, count(tokens(v)));
    if (add != 0 && count(add) > 0) u64 x = msg.send1(tokens(v), sel("addObjectsFromArray:"), add);
    fbase.release(objs);
    update(v);
}
// The room the tokens take before the typed text.
f64 token_width(u64 v, u64 o) {
    geometry.Size z = control.text_size(display_string(v, o), control.cell_font(cell_of(v)));
    return style_of(v, o) == STYLE_NONE ? z.width : z.width + 2.0 * PAD;
}
void update(u64 v) {
    u64 c = cell_of(v);
    f64 w = 0.0;
    for (u64 i = 0; i < count(tokens(v)); i++) w = w + token_width(v, at(tokens(v), i)) + GAP;
    control.setf(c, fields.T_INSET_LEFT, w);
    control.changed(c);
}
// fields.nc's hook: 1 the typed text changed, 3 Delete at the start, 4
// the editing about to end (Return included, before its action).
extern "C" void quasar_tokens_edit_hook(u64 v, u64 what) {
    if (!is_token_field(v) || !token_cell(v) || !fields.is_editing(v)) return;
    u64 t = fields.editor_text(v);
    i64 n = string.length(t);
    if (what == 1) {
        i64 last = -1;
        for (i64 i = 0; i < n; i++) {
            if (tokenizing(v, string.at(t, i))) last = i;
        }
        if (last < 0) return;
        u64 head = string.quasar_CFStringCreateWithSubstring(0, t, string.Range{0, last});
        u64 rest = string.quasar_CFStringCreateWithSubstring(0, t, string.Range{last + 1, n - last - 1});
        fields.set_editor_text(v, rest);
        add_from(v, head, true);
        object.release(head);
        object.release(rest);
        return;
    }
    if (what == 4) {
        if (n == 0) return;
        u64 s = string.quasar_CFStringCreateCopy(0, t);
        u64 e = string.from_str("");
        fields.set_editor_text(v, e);
        object.release(e);
        add_from(v, s, true);
        object.release(s);
        return;
    }
    if (what == 3 && count(tokens(v)) > 0) {
        u64 x = msg.send0(tokens(v), sel("removeLastObject"));
        update(v);
    }
}

// ---- NSTokenField -----------------------------------------------------------------------------------

public extern "C" u64 quasar_NSTokenField_objectValue(u64 v, u64 cmd) {
    if (!token_cell(v)) return fields.quasar_NSTextField_stringValue(v, sel("stringValue"));
    return fbase.ar(msg.send0(tokens(v), sel("copy")));
}
public extern "C" void quasar_NSTokenField_setObjectValue(u64 v, u64 cmd, u64 o) {
    if (!token_cell(v)) {
        fields.quasar_NSTextField_setObjectValue(v, cmd, o);
        return;
    }
    if (fields.is_editing(v)) {
        u64 e = string.from_str("");
        fields.set_editor_text(v, e);
        object.release(e);
    }
    u64 x = msg.send0(tokens(v), sel("removeAllObjects"));
    if (o == 0) {
        update(v);
        return;
    }
    if (control.is_string(o)) {
        add_from(v, o, false);
        return;
    }
    if (fbase.kind_of(o, fbase.cls(fbase.NSARRAY))) x = msg.send1(tokens(v), sel("addObjectsFromArray:"), o);
    else x = msg.send1(tokens(v), msg.get(msg.ADD_OBJECT), o);
    update(v);
}
public extern "C" u64 quasar_NSTokenField_stringValue(u64 v, u64 cmd) {
    if (!token_cell(v)) return fields.quasar_NSTextField_stringValue(v, cmd);
    u64 m = string.empty_mutable();
    u64 sep = string.from_str(", ");
    for (u64 i = 0; i < count(tokens(v)); i++) {
        if (i > 0) string.append(m, sep);
        string.append(m, display_string(v, at(tokens(v), i)));
    }
    object.release(sep);
    return fbase.ar(m);
}
u64 forward(u64 v, str s) { return msg.send0(cell_of(v), sel(s)); }
public extern "C" i64 quasar_NSTokenField_tokenStyle(u64 v, u64 cmd) { return bitcast::<i64>(forward(v, "tokenStyle")); }
public extern "C" void quasar_NSTokenField_setTokenStyle(u64 v, u64 cmd, i64 s) {
    u64 x = msg.send1(cell_of(v), sel("setTokenStyle:"), bitcast::<u64>(s));
    if (token_cell(v)) update(v);
}
public extern "C" f64 quasar_NSTokenField_completionDelay(u64 v, u64 cmd) { return msg.send_ret_double(cell_of(v), sel("completionDelay")); }
public extern "C" void quasar_NSTokenField_setCompletionDelay(u64 v, u64 cmd, f64 d) { msg.send_double(cell_of(v), sel("setCompletionDelay:"), d); }
public extern "C" u64 quasar_NSTokenField_tokenizingCharacterSet(u64 v, u64 cmd) { return forward(v, "tokenizingCharacterSet"); }
public extern "C" void quasar_NSTokenField_setTokenizingCharacterSet(u64 v, u64 cmd, u64 s) {
    u64 x = msg.send1(cell_of(v), sel("setTokenizingCharacterSet:"), s);
}

// Draws the field (without its placeholder while there are tokens), then
// the tokens before the typed text.
public extern "C" void quasar_NSTokenField_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 c = cell_of(v);
    if (!token_cell(v)) {
        fields.quasar_NSTextField_drawRect(v, cmd, dirty);
        return;
    }
    u64 n = count(tokens(v));
    u64 ph = rd(c, control.L_PLACEHOLDER);
    if (n > 0) wr(c, control.L_PLACEHOLDER, 0);
    fields.quasar_NSTextField_drawRect(v, cmd, dirty);
    if (n > 0) wr(c, control.L_PLACEHOLDER, ph);
    u64 g = control.cg();
    if (g == 0 || n == 0) return;
    geometry.Rect r = fields.text_rect(v);
    f64 x = r.origin.x - control.getf(c, fields.T_INSET_LEFT);
    u64 font = control.cell_font(c);
    bool enabled = control.enabled(v);
    for (u64 i = 0; i < n; i++) {
        u64 o = at(tokens(v), i);
        f64 w = token_width(v, o);
        i64 st = style_of(v, o);
        geometry.Rect t = control.rect(x, r.origin.y + 1.0, w, r.size.height - 2.0);
        if (st != STYLE_NONE) {
            f64 radius = st == STYLE_SQUARED ? 2.0 : (st == STYLE_PLAIN_SQUARED ? 0.0 : t.size.height / 2.0);
            control.rounded(g, t, radius);
            control.fill(g, control.P_TRACK);
            bitmap.quasar_CGContextFillPath(g);
            if (st != STYLE_PLAIN_SQUARED) control.stroke_rounded(g, t, radius, control.P_BORDER, 1.0);
        }
        u64 color = nscolor.system_color(enabled ? control.P_TEXT : control.P_DISABLED);
        control.draw_text(display_string(v, o), font, color, st == STYLE_NONE ? t : control.inset(t, PAD, 0.0), 2);
        x = x + w + GAP;
    }
}

// ---- exported symbols -----------------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSTokenFieldCell";
        case 1: return "_OBJC_METACLASS_$_NSTokenFieldCell";
        case 2: return "_OBJC_CLASS_$_NSTokenField";
        default: return "_OBJC_METACLASS_$_NSTokenField";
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
    u64 cell = fbase.define("NSTokenFieldCell", classes.find_class("NSTextFieldCell"), 0, CELL_SIZE);
    u64 field = fbase.define("NSTokenField", classes.find_class("NSTextField"), 0, fields.TEXT_FIELD_SIZE);
    unsafe {
        CLS[0] = cell;
        CLS[1] = field;
    }
    control.set_default_cell_class(field, cell);
    fields.set_edit_hook(base.fn_addr(quasar_tokens_edit_hook));

    fbase.im(cell, "init", "@16@0:8", base.fn_addr(quasar_NSTokenFieldCell_init));
    fbase.im(cell, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTokenFieldCell_dealloc));
    fbase.im(cell, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSTokenFieldCell_copyWithZone));
    getset(cell, "tokenStyle", "setTokenStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSTokenFieldCell_tokenStyle), base.fn_addr(quasar_NSTokenFieldCell_setTokenStyle));
    getset(cell, "completionDelay", "setCompletionDelay:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSTokenFieldCell_completionDelay), base.fn_addr(quasar_NSTokenFieldCell_setCompletionDelay));
    getset(cell, "tokenizingCharacterSet", "setTokenizingCharacterSet:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTokenFieldCell_tokenizingCharacterSet), base.fn_addr(quasar_NSTokenFieldCell_setTokenizingCharacterSet));
    fbase.cm(cell, "defaultTokenizingCharacterSet", "@16@0:8", base.fn_addr(quasar_NSTokenFieldCell_defaultTokenizingCharacterSet));
    fbase.cm(cell, "defaultCompletionDelay", "d16@0:8", base.fn_addr(quasar_NSTokenFieldCell_defaultCompletionDelay));

    fbase.im(field, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTokenField_drawRect));
    getset(field, "objectValue", "setObjectValue:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTokenField_objectValue), base.fn_addr(quasar_NSTokenField_setObjectValue));
    getset(field, "stringValue", "setStringValue:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTokenField_stringValue), base.fn_addr(quasar_NSTokenField_setObjectValue));
    getset(field, "tokenStyle", "setTokenStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSTokenField_tokenStyle), base.fn_addr(quasar_NSTokenField_setTokenStyle));
    getset(field, "completionDelay", "setCompletionDelay:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSTokenField_completionDelay), base.fn_addr(quasar_NSTokenField_setCompletionDelay));
    getset(field, "tokenizingCharacterSet", "setTokenizingCharacterSet:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTokenField_tokenizingCharacterSet), base.fn_addr(quasar_NSTokenField_setTokenizingCharacterSet));
    fbase.cm(field, "defaultTokenizingCharacterSet", "@16@0:8", base.fn_addr(quasar_NSTokenFieldCell_defaultTokenizingCharacterSet));
    fbase.cm(field, "defaultCompletionDelay", "d16@0:8", base.fn_addr(quasar_NSTokenFieldCell_defaultCompletionDelay));
}
