// emulator.cocoa.textview: NSText and NSTextView (TextKit 1), NSResponder's
// interpretKeyEvents:, insertText: and undoManager, and NSWindow's
// undoManager (docs/FRAMEWORKS.md §7h, docs/APPKIT.md A7), from AppKit's
// documentation and Apple's "Text System Defaults and Key Bindings".
//
// A text view shows and edits a text storage through its text container's
// layout manager (cocoa/textstore.nc). initWithFrame: makes the three
// (the container as wide as the frame, its width following the view);
// initWithFrame:textContainer: uses a given container. The view is
// flipped; the container's origin is the text container inset.
//
// Editing: typing and the key bindings (keyDown: sends
// interpretKeyEvents:, which maps each key to a selector of the standard
// bindings, sent with doCommandBySelector:, or inserts its characters with
// insertText:). The bindings: the arrows (with Shift extending, Option by
// words or paragraphs, Command to the line or document ends), Home, End,
// Page Up and Down (scrolling: the enclosing scroll view does it; with
// Option moving the insertion point a page), Delete and forward delete
// (with Option by words, Command to the line start), Return, Enter, Tab
// (Option: the ...IgnoringFieldEditor: forms), Escape (cancelOperation:),
// and Control with A, E, F, B, N, P (moving, Shift extending), D, H
// (deleting), K (to the paragraph end) and T (transpose:). Unbound keys with
// Command or Control, and unbound function keys, send noop: (a beep at the
// end of the chain). Command-A, -C, -X, -V, -Z and Shift-Command-Z are
// handled by the text view itself when no menu item's key equivalent took
// them (Quasar's choice, as the text field's). The delegate's
// textView:doCommandBySelector: may take any command first.
//
// Each change goes through shouldChangeTextInRange:replacementString:
// (NO when not editable; before the first change of an editing session the
// delegate's textShouldBeginEditing:, then NSTextDidBeginEditingNotification
// and textDidBeginEditing:; then the delegate's
// textView:shouldChangeTextInRange:replacementString:), replaces the text
// with the typing attributes, and ends with didChangeText
// (NSTextDidChangeNotification, textDidChange:). Giving up first responder
// ends the session (textShouldEndEditing: may refuse;
// NSTextDidEndEditingNotification, textDidEndEditing:). Selection changes
// post NSTextViewDidChangeSelectionNotification (userInfo
// NSOldSelectedCharacterRange) and send textViewDidChangeSelection:. A
// user's selection change sets the typing attributes to those of the
// character before the insertion point.
//
// Undo (allowsUndo; NO by default, Quasar's choice): each change registers
// its inverse with the view's undoManager (NSResponder's asks the next
// responder; NSWindow's is its delegate's windowWillReturnUndoManager: or
// its own); consecutive typing at the insertion point is one action
// ("Typing"), ended by any other change, a selection change by the user,
// or an undo. Undoing selects the restored text. NSWindow answers undo: and
// redo:.
//
// Mouse: a click places the insertion point, Shift-click extends, a drag
// selects, a double click selects a word and a triple click a paragraph
// (dragging then extends by words or paragraphs).
//
// Size: with verticallyResizable (the default) the view's height follows
// the text (its used height plus the insets, within minSize and maxSize);
// with horizontallyResizable its width too. In a clip view it is at least
// the clip view's height (Quasar's choice: a click below the text reaches
// it). +scrollableTextView gives a scroll view with a vertical scroller and
// a text view whose autoresizing mask makes it follow the clip view's
// width.
//
// Drawing: the background (drawsBackground, textBackgroundColor), the
// background colour attribute, the selection (selectedTextBackgroundColor
// in the key window, the unemphasized colour otherwise), the glyphs, and
// a steady insertion point (insertionPointColor) when editable, first
// responder and in the key window.
//
// Not done (planned or left out): the field editor (text fields edit with
// their own, cocoa/fields.nc), the ruler, the font and colour panels,
// rich-text pasteboard types (copy and paste are plain text), drag and
// drop, spelling and grammar, text completion, marked text and
// NSTextInputClient, link and attachment handling, smart quotes and
// insertion, find, multiple selections, selection affinity and
// granularity methods, right-to-left caret movement (moveLeft: is
// backward), autoscrolling while dragging, a blinking insertion point.
@mode(controlled) module emulator.cocoa.textview;
import emulator.cocoa.bindings;
import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.fields;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.pasteboard;
import emulator.cocoa.scroll;
import emulator.cocoa.textkit;
import emulator.cocoa.textstore;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.cfattr;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

// 0 NSText, 1 NSTextView.
constexpr u32 NCLASSES = 2;
static u64[2] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }

u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
i64 geti(u64 o, u64 off) { return bitcast::<i64>(base.load64(o + off)); }
void seti(u64 o, u64 off, i64 v) { base.store64(o + off, bitcast::<u64>(v)); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
f64 maxf(f64 a, f64 b) { return a > b ? a : b; }
f64 minf(f64 a, f64 b) { return a < b ? a : b; }
i64 maxi(i64 a, i64 b) { return a > b ? a : b; }
i64 mini(i64 a, i64 b) { return a < b ? a : b; }
f64 clampf(f64 x, f64 lo, f64 hi) { return x < lo ? lo : (x > hi ? hi : x); }
bool yes(u64 r) { return (r & 0xff) != 0; }
void redisplay(u64 v) { view.quasar_NSView_setNeedsDisplay(v, 0, 1); }
public bool is_text(u64 o) { return o != 0 && cls(0) != 0 && fbase.kind_of(o, cls(0)); }

// Messages that take an NSRange (two registers).
extern "C" u64 quasar_textview_stub_r(u64 o, u64 s, i64 a, i64 b) { return 0; }
u64 send_range(u64 o, u64 s, i64 loc, i64 len) {
    @callconv(c) u64 fn(u64, u64, i64, i64) f = quasar_textview_stub_r;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(o, s);
        return f(o, s, loc, len);
    }
}
extern "C" u64 quasar_textview_stub_should(u64 d, u64 s, u64 tv, i64 a, i64 b, u64 t) { return 1; }

// ---- the instance --------------------------------------------------------------------------------
//
// After NSView (240 bytes): +0 the text storage, +8 the layout manager,
// +16 the text container (each retained), +24 / +32 the selected range,
// +40 the anchor (the end that stays when the selection is extended),
// +48 flags, +56 the background colour, +64 the insertion point colour
// (retained, or 0: the defaults), +72 the delegate (not retained), +80 the
// text container inset (2 doubles), +96 minSize, +112 maxSize (2 doubles
// each), +128 the typing attributes (retained), +136 the goal x of up and
// down moves (< 0: none), +144 the typing undo record being extended
// (retained, or 0), +152 / +160 the range a double or triple click
// selected (a drag extends from it), +168 that click's granularity (0
// characters, 1 words, 2 paragraphs), +176 1 while sizing.
constexpr u64 T_STORAGE = 240;
constexpr u64 T_LM = 248;
constexpr u64 T_TC = 256;
constexpr u64 T_SEL = 264;
constexpr u64 T_SEL_LEN = 272;
constexpr u64 T_ANCHOR = 280;
constexpr u64 T_FLAGS = 288;
constexpr u64 T_BG = 296;
constexpr u64 T_IP = 304;
constexpr u64 T_DELEGATE = 312;
constexpr u64 T_INSET = 320;
constexpr u64 T_MIN = 336;
constexpr u64 T_MAX = 352;
constexpr u64 T_TYPING = 368;
constexpr u64 T_GOAL = 376;
constexpr u64 T_UNDO_REC = 384;
constexpr u64 T_CLICK = 392;
constexpr u64 T_CLICK_LEN = 400;
constexpr u64 T_GRAN = 408;
constexpr u64 T_SIZING = 416;
constexpr u32 TEXT_SIZE = 424;

constexpr u64 F_EDITABLE = 1;
constexpr u64 F_SELECTABLE = 2;
constexpr u64 F_RICH = 4;
constexpr u64 F_DRAWS_BG = 8;
constexpr u64 F_UNDO = 16;
constexpr u64 F_HRES = 32;
constexpr u64 F_VRES = 64;
constexpr u64 F_BEGAN = 128;
constexpr u64 F_UNDOING = 256;
constexpr f64 BIG = 10000000.0;

bool has(u64 v, u64 f) { return (base.load64(v + T_FLAGS) & f) != 0; }
void put_flag(u64 v, u64 f, bool on) {
    u64 x = base.load64(v + T_FLAGS);
    base.store64(v + T_FLAGS, on ? x | f : x & ~f);
}
u64 tc_of(u64 v) { return base.load64(v + T_TC); }
u64 lm_of(u64 v) {
    u64 c = tc_of(v);
    return c == 0 ? 0 : textstore.quasar_NSTextContainer_layoutManager(c, 0);
}
u64 ts_of(u64 v) {
    u64 lm = lm_of(v);
    return lm == 0 ? 0 : textstore.storage(lm);
}
u64 str_of(u64 v) {
    u64 ts = ts_of(v);
    return ts == 0 ? 0 : cfattr.quasar_CFAttributedStringGetString(ts);
}
i64 len_of(u64 v) {
    u64 s = str_of(v);
    return s == 0 ? 0 : string.length(s);
}
u16 char_at(u64 v, i64 i) { return string.at(str_of(v), i); }
bool newline(u16 c) { return c == 10 || c == 13 || c == 0x2029; }
i64 sel_loc(u64 v) { return geti(v, T_SEL); }
i64 sel_len(u64 v) { return geti(v, T_SEL_LEN); }
f64 inset_w(u64 v) { return getf(v, T_INSET); }
f64 inset_h(u64 v) { return getf(v, T_INSET + 8); }
u64 delegate_of(u64 v) { return base.load64(v + T_DELEGATE); }
bool is_first(u64 v) {
    u64 w = view.window_of(v);
    return w != 0 && base.load64(w + view.W_FIRST) == v;
}

// ---- notifications -------------------------------------------------------------------------------

constexpr u32 N_BEGIN = 0;
constexpr u32 N_END = 1;
constexpr u32 N_CHANGE = 2;
constexpr u32 N_SELECTION = 3;
constexpr u32 NNOTES = 4;
constexpr u32 NSTRINGS = 5;   // and NSOldSelectedCharacterRange
str<'static> string_value_of(u32 i) {
    switch (i) {
        case 0: return "NSTextDidBeginEditingNotification";
        case 1: return "NSTextDidEndEditingNotification";
        case 2: return "NSTextDidChangeNotification";
        case 3: return "NSTextViewDidChangeSelectionNotification";
        default: return "NSOldSelectedCharacterRange";
    }
}
str<'static> delegate_method(u32 i) {
    switch (i) {
        case 0: return "textDidBeginEditing:";
        case 1: return "textDidEndEditing:";
        case 2: return "textDidChange:";
        default: return "textViewDidChangeSelection:";
    }
}
static u64[5] STRINGS = {};
static u64[5] CELLS = {};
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
    if (i == N_END || i == N_CHANGE) bindings.edited(v, i == N_END);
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
u64 range_value(i64 loc, i64 len) { return send_range(fbase.cls(fbase.NSVALUE), sel("valueWithRange:"), loc, len); }

// ---- selection -----------------------------------------------------------------------------------

// Sets the selection (clamped); observers hear of a change.
void set_sel(u64 v, i64 loc, i64 len) {
    i64 n = len_of(v);
    i64 a = loc < 0 ? 0 : (loc > n ? n : loc);
    i64 b = a + (len < 0 ? 0 : len);
    if (b > n) b = n;
    i64 old_loc = sel_loc(v);
    i64 old_len = sel_len(v);
    seti(v, T_SEL, a);
    seti(v, T_SEL_LEN, b - a);
    if (a == old_loc && b - a == old_len) return;
    redisplay(v);
    u64 info = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 x = msg.send2(info, sel("setObject:forKey:"), range_value(old_loc, old_len), str_at(4));
    notify(v, N_SELECTION, info);
    fbase.release(info);
}
void caret_to(u64 v, i64 i) {
    set_sel(v, i, 0);
    seti(v, T_ANCHOR, sel_loc(v));
}
void select_range(u64 v, i64 a, i64 b) {
    set_sel(v, a, b - a);
    seti(v, T_ANCHOR, sel_loc(v));
}
// Selects from the anchor to i.
void extend_to(u64 v, i64 i) {
    i64 a = geti(v, T_ANCHOR);
    if (i < a) set_sel(v, i, a - i);
    else set_sel(v, a, i - a);
}
i64 moving_end(u64 v) {
    i64 a = geti(v, T_ANCHOR);
    return a == sel_loc(v) ? sel_loc(v) + sel_len(v) : sel_loc(v);
}
// The typing attributes follow a selection the user made: those of the
// character before the insertion point (the first selected one).
void take_typing_attributes(u64 v) {
    u64 ts = ts_of(v);
    i64 n = len_of(v);
    if (ts == 0 || n == 0) return;
    i64 i = sel_loc(v);
    if (sel_len(v) == 0 && i > 0) i = i - 1;
    if (i >= n) i = n - 1;
    u64 d = cfattr.quasar_CFAttributedStringGetAttributes(ts, i, 0);
    if (d == 0) return;
    set_typing(v, d);
}
void set_typing(u64 v, u64 d) {
    u64 c = msg.send0(d, sel("mutableCopy"));
    u64 old = base.load64(v + T_TYPING);
    base.store64(v + T_TYPING, c);
    if (old != 0) fbase.release(old);
}
u64 typing_of(u64 v) { return base.load64(v + T_TYPING); }

// ---- the undo records ----------------------------------------------------------------------------
//
// A record is an NSMutableArray: the location and length of the new text
// (NSNumbers) and the attributed text it replaced.
void stop_coalescing(u64 v) {
    u64 r = base.load64(v + T_UNDO_REC);
    base.store64(v + T_UNDO_REC, 0);
    if (r != 0) fbase.release(r);
}
i64 rec_int(u64 r, u64 i) { return bitcast::<i64>(msg.send0(msg.send1(r, msg.get(msg.OBJECT_AT_INDEX), i), sel("integerValue"))); }
void rec_set_int(u64 r, u64 i, i64 x) {
    u64 n = number.make_int(x);
    u64 y = msg.send2(r, sel("replaceObjectAtIndex:withObject:"), i, n);
    fbase.release(n);
}
u64 undo_manager(u64 v) {
    if (!has(v, F_UNDO)) return 0;
    return msg.send0(v, sel("undoManager"));
}
void register_undo(u64 v, i64 loc, i64 len, i64 new_len, bool typing, str action) {
    u64 um = undo_manager(v);
    if (um == 0) return;
    u64 r = base.load64(v + T_UNDO_REC);
    if (typing && r != 0 && len == 0 && !has(v, F_UNDOING) && loc == rec_int(r, 0) + rec_int(r, 1)) {
        rec_set_int(r, 1, rec_int(r, 1) + new_len);
        return;
    }
    stop_coalescing(v);
    u64 old = fbase.ar(cfattr.quasar_CFAttributedStringCreateWithSubstring(0, ts_of(v), string.Range{.loc = loc, .len = len}));
    u64 rec = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 a = number.make_int(loc);
    u64 b = number.make_int(new_len);
    u64 x = msg.send1(rec, msg.get(msg.ADD_OBJECT), a);
    x = msg.send1(rec, msg.get(msg.ADD_OBJECT), b);
    x = msg.send1(rec, msg.get(msg.ADD_OBJECT), old);
    fbase.release(a);
    fbase.release(b);
    x = msg.send3(um, sel("registerUndoWithTarget:selector:object:"), v, sel("_quasarUndoReplace:"), rec);
    if (!has(v, F_UNDOING)) x = msg.send1(um, sel("setActionName:"), fbase.ar(string.from_str(action)));
    if (typing && !has(v, F_UNDOING)) base.store64(v + T_UNDO_REC, rec);
    else fbase.release(rec);
}
// Undoing (or redoing) a change: the old text back, selected.
public extern "C" void quasar_NSTextView_undoReplace(u64 v, u64 cmd, u64 rec) {
    stop_coalescing(v);
    i64 loc = rec_int(rec, 0);
    i64 len = rec_int(rec, 1);
    u64 old = msg.send1(rec, msg.get(msg.OBJECT_AT_INDEX), 2);
    fbase.retain(old);
    i64 n = string.length(cfattr.quasar_CFAttributedStringGetString(old));
    put_flag(v, F_UNDOING, true);
    register_undo(v, loc, len, n, false, "");
    cfattr.quasar_CFAttributedStringReplaceAttributedString(ts_of(v), string.Range{.loc = loc, .len = len}, old);
    put_flag(v, F_UNDOING, false);
    fbase.release(old);
    select_range(v, loc, loc + n);
    notify(v, N_CHANGE, 0);
    scroll_to(v, loc + n);
}

// ---- changing the text ---------------------------------------------------------------------------

public extern "C" u8 quasar_NSTextView_shouldChange(u64 v, u64 cmd, string.Range r, u64 s) {
    if (!has(v, F_EDITABLE)) return 0;
    u64 d = delegate_of(v);
    if (!has(v, F_BEGAN)) {
        if (d != 0 && msg.responds(d, sel("textShouldBeginEditing:")) && !yes(msg.send1(d, sel("textShouldBeginEditing:"), v))) return 0;
        put_flag(v, F_BEGAN, true);
        notify(v, N_BEGIN, 0);
    }
    u64 s3 = sel("textView:shouldChangeTextInRange:replacementString:");
    if (d != 0 && msg.responds(d, s3)) {
        @callconv(c) u64 fn(u64, u64, u64, i64, i64, u64) f = quasar_textview_stub_should;
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(d, s3);
            if (!yes(f(d, s3, v, r.loc, r.len, s))) return 0;
        }
    }
    return 1;
}
public extern "C" void quasar_NSTextView_didChangeText(u64 v, u64 cmd) { notify(v, N_CHANGE, 0); }
u64 attributed(u64 v, u64 s) {
    u64 a = msg.send2(msg.send0(fbase.cls(fbase.NSATTRIBUTEDSTRING), msg.get(msg.ALLOC)), sel("initWithString:attributes:"), s, typing_of(v));
    return fbase.ar(a);
}
// A change by the user: asked, undoable, the insertion point after it.
bool user_replace(u64 v, i64 loc, i64 len, u64 s, str action, bool typing) {
    if (quasar_NSTextView_shouldChange(v, 0, string.Range{.loc = loc, .len = len}, s) == 0) return false;
    i64 n = string.length(s);
    register_undo(v, loc, len, n, typing, action);
    if (!typing) stop_coalescing(v);
    cfattr.quasar_CFAttributedStringReplaceAttributedString(ts_of(v), string.Range{.loc = loc, .len = len}, attributed(v, s));
    caret_to(v, loc + n);
    quasar_NSTextView_didChangeText(v, 0);
    scroll_to(v, loc + n);
    return true;
}
void delete_range(u64 v, i64 a, i64 b) {
    if (b <= a) return;
    bool ok = user_replace(v, a, b - a, fbase.ar(string.from_str("")), "Typing", false);
}
// Deletes the selection, or else from the insertion point to i.
void delete_to(u64 v, i64 i) {
    if (sel_len(v) > 0) {
        delete_range(v, sel_loc(v), sel_loc(v) + sel_len(v));
        return;
    }
    i64 c = sel_loc(v);
    if (i == c) {
        view.beep();
        return;
    }
    delete_range(v, mini(i, c), maxi(i, c));
}
public extern "C" void quasar_NSTextView_insertText(u64 v, u64 cmd, u64 s) {
    if (s == 0) return;
    u64 t = s;
    if (!msg.responds(s, sel("characterAtIndex:"))) t = msg.send0(s, sel("string"));
    if (t == 0) return;
    bool ok = user_replace(v, sel_loc(v), sel_len(v), t, "Typing", true);
}
void insert_str(u64 v, str s) { quasar_NSTextView_insertText(v, 0, fbase.ar(string.from_str(s))); }

// ---- positions -----------------------------------------------------------------------------------

geometry.Point origin_of(u64 v) { return geometry.Point{inset_w(v), inset_h(v)}; }
// The view rectangle of the insertion point before i.
geometry.Rect caret_view_rect(u64 v, i64 i) {
    u64 lm = lm_of(v);
    if (lm == 0) return rect(inset_w(v), inset_h(v), 0.0, 0.0);
    geometry.Rect r = textstore.caret_rect(lm, i);
    return rect(r.origin.x + inset_w(v), r.origin.y + inset_h(v), r.size.width, r.size.height);
}
void scroll_to(u64 v, i64 i) {
    geometry.Rect r = caret_view_rect(v, i);
    r.size.width = 1.0;
    u8 x = scroll.quasar_NSView_scrollRectToVisible(v, 0, r);
}
i64 index_at_view(u64 v, geometry.Point p) {
    u64 lm = lm_of(v);
    if (lm == 0) return 0;
    return textstore.index_at(lm, geometry.Point{p.x - inset_w(v), p.y - inset_h(v)});
}
i64 step(u64 v, i64 i, bool forward) {
    u64 s = str_of(v);
    return s == 0 ? 0 : fields.step_index(s, i, forward);
}
i64 word_back(u64 v, i64 i) {
    i64 k = i;
    while (k > 0 && !fields.word_unit(char_at(v, k - 1))) k--;
    while (k > 0 && fields.word_unit(char_at(v, k - 1))) k--;
    return k;
}
i64 word_fwd(u64 v, i64 i) {
    i64 n = len_of(v);
    i64 k = i;
    while (k < n && !fields.word_unit(char_at(v, k))) k++;
    while (k < n && fields.word_unit(char_at(v, k))) k++;
    return k;
}
i64 para_start(u64 v, i64 i) {
    i64 k = i;
    while (k > 0 && !newline(char_at(v, k - 1))) k--;
    return k;
}
// The paragraph's end before its separator.
i64 para_end(u64 v, i64 i) {
    i64 n = len_of(v);
    i64 k = i;
    while (k < n && !newline(char_at(v, k))) k++;
    return k;
}
i64 line_start(u64 v, i64 i) {
    u64 lm = lm_of(v);
    if (lm == 0) return 0;
    textstore.ensure(lm);
    if (i >= len_of(v) && textstore.has_extra(lm)) return len_of(v);
    if (textstore.line_count(lm) == 0) return 0;
    return textstore.line_range(lm, textstore.line_of(lm, i)).loc;
}
i64 line_end(u64 v, i64 i) {
    u64 lm = lm_of(v);
    if (lm == 0) return 0;
    textstore.ensure(lm);
    i64 n = len_of(v);
    if (i >= n && textstore.has_extra(lm)) return n;
    if (textstore.line_count(lm) == 0) return n;
    u64 k = textstore.line_of(lm, i);
    string.Range r = textstore.line_range(lm, k);
    i64 e = r.loc + r.len;
    if (e > r.loc && newline(char_at(v, e - 1))) return e - 1;
    // A wrapped line ends before the space it broke at.
    if (k + 1 < textstore.line_count(lm) && e > r.loc && char_at(v, e - 1) == 32) return e - 1;
    return e;
}
// Up or down by dy from the insertion point before i, at the goal x.
i64 vertical(u64 v, i64 i, f64 dy) {
    u64 lm = lm_of(v);
    if (lm == 0) return 0;
    geometry.Rect c = textstore.caret_rect(lm, i);
    if (getf(v, T_GOAL) < 0.0) setf(v, T_GOAL, c.origin.x);
    f64 y = dy < 0.0 ? c.origin.y + dy : c.origin.y + c.size.height + dy - 1.0;
    if (dy < 0.0 && y < 0.0) return 0;
    if (dy > 0.0 && y >= textstore.used_size(lm).height) return len_of(v);
    return textstore.index_at(lm, geometry.Point{getf(v, T_GOAL), y});
}
f64 page_height(u64 v) {
    geometry.Rect r = msg.send_ret_rect(v, sel("visibleRect"));
    return maxf(r.size.height - 10.0, 1.0);
}

// ---- moving --------------------------------------------------------------------------------------

constexpr u32 M_BACK = 0;
constexpr u32 M_FWD = 1;
constexpr u32 M_WORD_BACK = 2;
constexpr u32 M_WORD_FWD = 3;
constexpr u32 M_LINE_START = 4;
constexpr u32 M_LINE_END = 5;
constexpr u32 M_PARA_START = 6;
constexpr u32 M_PARA_END = 7;
constexpr u32 M_DOC_START = 8;
constexpr u32 M_DOC_END = 9;
constexpr u32 M_UP = 10;
constexpr u32 M_DOWN = 11;
constexpr u32 M_PAGE_UP = 12;
constexpr u32 M_PAGE_DOWN = 13;
constexpr u32 M_PARA_BACK = 14;
constexpr u32 M_PARA_FWD = 15;
bool backward(u32 k) { return k == M_BACK || k == M_WORD_BACK || k == M_LINE_START || k == M_PARA_START || k == M_DOC_START || k == M_UP || k == M_PAGE_UP || k == M_PARA_BACK; }
i64 target(u64 v, u32 k, i64 i) {
    switch (k) {
        case 0: return step(v, i, false);
        case 1: return step(v, i, true);
        case 2: return word_back(v, i);
        case 3: return word_fwd(v, i);
        case 4: return line_start(v, i);
        case 5: return line_end(v, i);
        case 6: return para_start(v, i);
        case 7: return para_end(v, i);
        case 8: return 0;
        case 9: return len_of(v);
        case 10: return vertical(v, i, -1.0);
        case 11: return vertical(v, i, 1.0);
        case 12: return vertical(v, i, 0.0 - page_height(v));
        case 13: return vertical(v, i, page_height(v));
        case 14: {
            i64 a = para_start(v, i);
            return a == i && i > 0 ? para_start(v, i - 1) : a;
        }
        default: {
            i64 e = para_end(v, i);
            return e == i && i < len_of(v) ? para_end(v, i + 1) : e;
        }
    }
}
void mover(u64 v, u32 k, bool modify) {
    if (!has(v, F_SELECTABLE)) return;
    stop_coalescing(v);
    bool vert = k == M_UP || k == M_DOWN || k == M_PAGE_UP || k == M_PAGE_DOWN;
    if (!vert) setf(v, T_GOAL, -1.0);
    f64 goal = getf(v, T_GOAL);
    i64 from = modify ? moving_end(v) : (backward(k) ? sel_loc(v) : sel_loc(v) + sel_len(v));
    i64 to = 0;
    if (!modify && sel_len(v) > 0 && (k == M_BACK || k == M_FWD)) to = from;
    else to = target(v, k, from);
    if (modify) extend_to(v, to);
    else caret_to(v, to);
    take_typing_attributes(v);
    if (vert && goal < 0.0) goal = getf(v, T_GOAL);
    setf(v, T_GOAL, goal);
    scroll_to(v, to);
}

// The action methods: [name, kind, extends].
constexpr u32 NMOVES = 34;
str<'static> move_name(u32 i) {
    switch (i) {
        case 0: return "moveBackward:";
        case 1: return "moveForward:";
        case 2: return "moveLeft:";
        case 3: return "moveRight:";
        case 4: return "moveWordBackward:";
        case 5: return "moveWordForward:";
        case 6: return "moveWordLeft:";
        case 7: return "moveWordRight:";
        case 8: return "moveToBeginningOfLine:";
        case 9: return "moveToEndOfLine:";
        case 10: return "moveToLeftEndOfLine:";
        case 11: return "moveToRightEndOfLine:";
        case 12: return "moveToBeginningOfParagraph:";
        case 13: return "moveToEndOfParagraph:";
        case 14: return "moveToBeginningOfDocument:";
        case 15: return "moveToEndOfDocument:";
        case 16: return "moveUp:";
        case 17: return "moveDown:";
        case 18: return "pageUp:";
        case 19: return "pageDown:";
        case 20: return "moveBackwardAndModifySelection:";
        case 21: return "moveForwardAndModifySelection:";
        case 22: return "moveLeftAndModifySelection:";
        case 23: return "moveRightAndModifySelection:";
        case 24: return "moveWordBackwardAndModifySelection:";
        case 25: return "moveWordForwardAndModifySelection:";
        case 26: return "moveWordLeftAndModifySelection:";
        case 27: return "moveWordRightAndModifySelection:";
        case 28: return "moveToBeginningOfLineAndModifySelection:";
        case 29: return "moveToEndOfLineAndModifySelection:";
        case 30: return "moveToLeftEndOfLineAndModifySelection:";
        case 31: return "moveToRightEndOfLineAndModifySelection:";
        case 32: return "moveToBeginningOfParagraphAndModifySelection:";
        default: return "moveToEndOfParagraphAndModifySelection:";
    }
}
constexpr u32 NMOVES2 = 8;
str<'static> move_name2(u32 i) {
    switch (i) {
        case 0: return "moveToBeginningOfDocumentAndModifySelection:";
        case 1: return "moveToEndOfDocumentAndModifySelection:";
        case 2: return "moveUpAndModifySelection:";
        case 3: return "moveDownAndModifySelection:";
        case 4: return "pageUpAndModifySelection:";
        case 5: return "pageDownAndModifySelection:";
        case 6: return "moveParagraphBackwardAndModifySelection:";
        default: return "moveParagraphForwardAndModifySelection:";
    }
}
u32 kind_of_move(u32 i) {
    u32[20] k = {M_BACK, M_FWD, M_BACK, M_FWD, M_WORD_BACK, M_WORD_FWD, M_WORD_BACK, M_WORD_FWD, M_LINE_START, M_LINE_END,
                 M_LINE_START, M_LINE_END, M_PARA_START, M_PARA_END, M_DOC_START, M_DOC_END, M_UP, M_DOWN, M_PAGE_UP, M_PAGE_DOWN};
    if (i < 20) return k[usize(i)];
    if (i < 34) return k[usize(i - 20)];
    u32[8] k2 = {M_DOC_START, M_DOC_END, M_UP, M_DOWN, M_PAGE_UP, M_PAGE_DOWN, M_PARA_BACK, M_PARA_FWD};
    return k2[usize(i - 34)];
}
// One implementation for every move: the selector says which.
public extern "C" void quasar_NSTextView_move(u64 v, u64 cmd, u64 sender) {
    for (u32 i = 0; i < NMOVES + NMOVES2; i++) {
        str<'static> n = i < NMOVES ? move_name(i) : move_name2(i - NMOVES);
        if (sel(n) == cmd) {
            mover(v, kind_of_move(i), i >= 20);
            return;
        }
    }
}

// ---- deleting, inserting, transposing, selecting -------------------------------------------------

public extern "C" void quasar_NSTextView_deleteBackward(u64 v, u64 cmd, u64 sender) { delete_to(v, step(v, sel_loc(v), false)); }
public extern "C" void quasar_NSTextView_deleteForward(u64 v, u64 cmd, u64 sender) { delete_to(v, step(v, sel_loc(v), true)); }
public extern "C" void quasar_NSTextView_deleteWordBackward(u64 v, u64 cmd, u64 sender) { delete_to(v, word_back(v, sel_loc(v))); }
public extern "C" void quasar_NSTextView_deleteWordForward(u64 v, u64 cmd, u64 sender) { delete_to(v, word_fwd(v, sel_loc(v))); }
public extern "C" void quasar_NSTextView_deleteToBeginningOfLine(u64 v, u64 cmd, u64 sender) { delete_to(v, line_start(v, sel_loc(v))); }
public extern "C" void quasar_NSTextView_deleteToEndOfLine(u64 v, u64 cmd, u64 sender) { delete_to(v, line_end(v, sel_loc(v))); }
public extern "C" void quasar_NSTextView_deleteToBeginningOfParagraph(u64 v, u64 cmd, u64 sender) { delete_to(v, para_start(v, sel_loc(v))); }
// At a paragraph's end the separator goes (as Control-K does).
public extern "C" void quasar_NSTextView_deleteToEndOfParagraph(u64 v, u64 cmd, u64 sender) {
    i64 i = sel_loc(v);
    i64 e = para_end(v, i);
    if (sel_len(v) == 0 && e == i && i < len_of(v)) e = i + 1;
    delete_to(v, e);
}
public extern "C" void quasar_NSTextView_insertNewline(u64 v, u64 cmd, u64 sender) { insert_str(v, "\n"); }
public extern "C" void quasar_NSTextView_insertTab(u64 v, u64 cmd, u64 sender) { insert_str(v, "\t"); }
// Swaps the characters round the insertion point (the two before it at a
// line's end).
public extern "C" void quasar_NSTextView_transpose(u64 v, u64 cmd, u64 sender) {
    i64 i = sel_loc(v);
    i64 n = len_of(v);
    if (sel_len(v) > 0 || n < 2 || i == 0) {
        view.beep();
        return;
    }
    if (i >= n || newline(char_at(v, i))) i = i - 1;
    if (i < 1) {
        view.beep();
        return;
    }
    u16[2] pair = {char_at(v, i), char_at(v, i - 1)};
    u64 s = fbase.ar(string.quasar_CFStringCreateWithCharacters(0, u64(addr(&pair[0])), 2));
    if (user_replace(v, i - 1, 2, s, "Typing", false)) caret_to(v, i + 1);
}
public extern "C" void quasar_NSText_selectAll(u64 v, u64 cmd, u64 sender) {
    if (!has(v, F_SELECTABLE)) return;
    stop_coalescing(v);
    select_range(v, 0, len_of(v));
}
public extern "C" void quasar_NSTextView_selectParagraph(u64 v, u64 cmd, u64 sender) {
    stop_coalescing(v);
    i64 e = para_end(v, sel_loc(v) + sel_len(v));
    if (e < len_of(v)) e = e + 1;
    select_range(v, para_start(v, sel_loc(v)), e);
}
public extern "C" void quasar_NSTextView_selectWord(u64 v, u64 cmd, u64 sender) {
    stop_coalescing(v);
    u64 s = str_of(v);
    if (s == 0) return;
    select_range(v, fields.word_start(s, sel_loc(v)), fields.word_end(s, sel_loc(v) + sel_len(v)));
}
public extern "C" void quasar_NSTextView_selectLine(u64 v, u64 cmd, u64 sender) {
    stop_coalescing(v);
    i64 a = line_start(v, sel_loc(v));
    i64 b = line_end(v, maxi(sel_loc(v), sel_loc(v) + sel_len(v) - 1));
    if (b < len_of(v) && newline(char_at(v, b))) b = b + 1;
    select_range(v, a, b);
}

// ---- the pasteboard ------------------------------------------------------------------------------

u64 selected_text(u64 v) {
    return fbase.ar(string.quasar_CFStringCreateWithSubstring(0, str_of(v), string.Range{.loc = sel_loc(v), .len = sel_len(v)}));
}
public extern "C" void quasar_NSText_copySelection(u64 v, u64 cmd, u64 sender) {
    if (sel_len(v) == 0) {
        view.beep();
        return;
    }
    u64 pb = pasteboard.quasar_NSPasteboard_general(pasteboard.pasteboard_class(), 0);
    i64 x = pasteboard.quasar_NSPasteboard_clearContents(pb, 0);
    u8 ok = pasteboard.quasar_NSPasteboard_setString(pb, 0, selected_text(v), pasteboard.type_string(0));
}
public extern "C" void quasar_NSText_cut(u64 v, u64 cmd, u64 sender) {
    if (sel_len(v) == 0 || !has(v, F_EDITABLE)) {
        view.beep();
        return;
    }
    quasar_NSText_copySelection(v, 0, sender);
    bool ok = user_replace(v, sel_loc(v), sel_len(v), fbase.ar(string.from_str("")), "Cut", false);
}
public extern "C" void quasar_NSText_paste(u64 v, u64 cmd, u64 sender) {
    u64 pb = pasteboard.quasar_NSPasteboard_general(pasteboard.pasteboard_class(), 0);
    u64 s = pasteboard.quasar_NSPasteboard_stringForType(pb, 0, pasteboard.type_string(0));
    if (s == 0 || !has(v, F_EDITABLE)) {
        view.beep();
        return;
    }
    bool ok = user_replace(v, sel_loc(v), sel_len(v), s, "Paste", false);
}
public extern "C" void quasar_NSText_delete(u64 v, u64 cmd, u64 sender) {
    if (sel_len(v) == 0) {
        view.beep();
        return;
    }
    bool ok = user_replace(v, sel_loc(v), sel_len(v), fbase.ar(string.from_str("")), "Delete", false);
}

// ---- keys ----------------------------------------------------------------------------------------

constexpr u16 K_UP = 0xF700;
constexpr u16 K_DOWN = 0xF701;
constexpr u16 K_LEFT = 0xF702;
constexpr u16 K_RIGHT = 0xF703;
constexpr u16 K_DELETE_FORWARD = 0xF728;
constexpr u16 K_HOME = 0xF729;
constexpr u16 K_END = 0xF72B;
constexpr u16 K_PAGE_UP = 0xF72C;
constexpr u16 K_PAGE_DOWN = 0xF72D;
str<'a> pick<'a>(bool c, str<'a> a, str<'a> b) {
    if (c) return a;
    return b;
}
// The standard binding of a key: a selector name, "" to insert the
// characters.
public str<'static> binding(u64 e) {
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    if (plain == 0 || string.length(plain) == 0) return "noop:";
    u16 k = string.at(plain, 0);
    u64 flags = base.load64(e + event.E_FLAGS);
    bool shift = (flags & event.SHIFT) != 0;
    bool option = (flags & event.OPTION) != 0;
    bool ctrl = (flags & event.CONTROL) != 0;
    bool command = (flags & event.COMMAND) != 0;
    switch (k) {
        case K_LEFT: {
            if (command) return pick(shift, "moveToLeftEndOfLineAndModifySelection:", "moveToLeftEndOfLine:");
            if (option) return pick(shift, "moveWordLeftAndModifySelection:", "moveWordLeft:");
            return pick(shift, "moveLeftAndModifySelection:", "moveLeft:");
        }
        case K_RIGHT: {
            if (command) return pick(shift, "moveToRightEndOfLineAndModifySelection:", "moveToRightEndOfLine:");
            if (option) return pick(shift, "moveWordRightAndModifySelection:", "moveWordRight:");
            return pick(shift, "moveRightAndModifySelection:", "moveRight:");
        }
        case K_UP: {
            if (command) return pick(shift, "moveToBeginningOfDocumentAndModifySelection:", "moveToBeginningOfDocument:");
            if (option) return pick(shift, "moveParagraphBackwardAndModifySelection:", "moveToBeginningOfParagraph:");
            return pick(shift, "moveUpAndModifySelection:", "moveUp:");
        }
        case K_DOWN: {
            if (command) return pick(shift, "moveToEndOfDocumentAndModifySelection:", "moveToEndOfDocument:");
            if (option) return pick(shift, "moveParagraphForwardAndModifySelection:", "moveToEndOfParagraph:");
            return pick(shift, "moveDownAndModifySelection:", "moveDown:");
        }
        case K_HOME: return pick(shift, "moveToBeginningOfDocumentAndModifySelection:", "scrollToBeginningOfDocument:");
        case K_END: return pick(shift, "moveToEndOfDocumentAndModifySelection:", "scrollToEndOfDocument:");
        case K_PAGE_UP: {
            if (option) return "pageUp:";
            return pick(shift, "pageUpAndModifySelection:", "scrollPageUp:");
        }
        case K_PAGE_DOWN: {
            if (option) return "pageDown:";
            return pick(shift, "pageDownAndModifySelection:", "scrollPageDown:");
        }
        case 127: {
            if (command) return "deleteToBeginningOfLine:";
            return pick(option, "deleteWordBackward:", "deleteBackward:");
        }
        case 8: return "deleteBackward:";
        case K_DELETE_FORWARD: return pick(option, "deleteWordForward:", "deleteForward:");
        case 13: return pick(option, "insertNewlineIgnoringFieldEditor:", "insertNewline:");
        case 3: return "insertNewline:";
        case 9: {
            if (option) return "insertTabIgnoringFieldEditor:";
            return pick(shift, "insertBacktab:", "insertTab:");
        }
        case 0x19: return "insertBacktab:";
        case 27: return "cancelOperation:";
        default: {}
    }
    if (ctrl && !command) {
        u16 c = k >= 65 && k <= 90 ? k + 32 : k;
        switch (c) {
            case 97: return pick(shift, "moveToBeginningOfParagraphAndModifySelection:", "moveToBeginningOfParagraph:");
            case 101: return pick(shift, "moveToEndOfParagraphAndModifySelection:", "moveToEndOfParagraph:");
            case 102: return pick(shift, "moveForwardAndModifySelection:", "moveForward:");
            case 98: return pick(shift, "moveBackwardAndModifySelection:", "moveBackward:");
            case 110: return pick(shift, "moveDownAndModifySelection:", "moveDown:");
            case 112: return pick(shift, "moveUpAndModifySelection:", "moveUp:");
            case 100: return "deleteForward:";
            case 104: return "deleteBackward:";
            case 107: return "deleteToEndOfParagraph:";
            case 116: return "transpose:";
            default: return "noop:";
        }
    }
    if (command || ctrl || k >= 0xF700 && k <= 0xF8FF || k < 32) return "noop:";
    return "";
}
// NSResponder: each key's binding is performed, or its characters inserted.
public extern "C" void quasar_NSResponder_interpretKeyEvents(u64 o, u64 cmd, u64 events) {
    u64 n = events == 0 ? 0 : msg.send0(events, msg.get(msg.COUNT));
    for (u64 i = 0; i < n; i++) {
        u64 e = msg.send1(events, msg.get(msg.OBJECT_AT_INDEX), i);
        str<'static> b = binding(e);
        if (!base.same(b, "")) {
            u64 x = msg.send1(o, sel("doCommandBySelector:"), sel(b));
        } else {
            u64 chars = event.quasar_NSEvent_characters(e, 0);
            if (chars != 0 && string.length(chars) > 0) {
                u64 y = msg.send1(o, sel("insertText:"), chars);
            }
        }
    }
}
// NSResponder: insertText: goes to the next responder (a beep at the end).
public extern "C" void quasar_NSResponder_insertText(u64 o, u64 cmd, u64 s) {
    u64 n = msg.send0(o, sel("nextResponder"));
    if (n == 0) view.beep();
    else u64 x = msg.send1(n, cmd, s);
}
public extern "C" u64 quasar_NSResponder_undoManager(u64 o, u64 cmd) {
    u64 n = msg.send0(o, sel("nextResponder"));
    return n == 0 ? 0 : msg.send0(n, cmd);
}
// The text view: its delegate first, then itself, then the responder chain.
public extern "C" void quasar_NSTextView_doCommandBySelector(u64 v, u64 cmd, u64 s) {
    u64 d = delegate_of(v);
    u64 dc = sel("textView:doCommandBySelector:");
    if (d != 0 && msg.responds(d, dc) && yes(msg.send2(d, dc, v, s))) return;
    if (msg.responds(v, s)) {
        u64 x = msg.send1(v, s, v);
        return;
    }
    view.quasar_NSResponder_doCommandBySelector(v, cmd, s);
}
public extern "C" void quasar_NSText_keyDown(u64 v, u64 cmd, u64 e) {
    if (!has(v, F_SELECTABLE)) {
        view.quasar_NSResponder_forward(v, cmd, e);
        return;
    }
    u64 flags = base.load64(e + event.E_FLAGS);
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u16 k = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    if ((flags & event.COMMAND) != 0 && (flags & (event.CONTROL | event.OPTION)) == 0) {
        bool shift = (flags & event.SHIFT) != 0;
        if (k == 97) {
            quasar_NSText_selectAll(v, 0, v);
            return;
        }
        if (k == 99) {
            quasar_NSText_copySelection(v, 0, v);
            return;
        }
        if (k == 120) {
            quasar_NSText_cut(v, 0, v);
            return;
        }
        if (k == 118) {
            quasar_NSText_paste(v, 0, v);
            return;
        }
        if (k == 122 || k == 90) {
            if (view.quasar_NSResponder_tryToPerform(v, 0, sel(shift ? "redo:" : "undo:"), v) == 0) view.beep();
            return;
        }
    }
    u64 events = msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithObject:"), e);
    u64 x = msg.send1(v, sel("interpretKeyEvents:"), events);
}

// ---- the window's undo manager -------------------------------------------------------------------

public extern "C" u64 quasar_NSWindow_undoManager(u64 w, u64 cmd) {
    u64 d = msg.send0(w, sel("delegate"));
    u64 ws = sel("windowWillReturnUndoManager:");
    if (d != 0 && msg.responds(d, ws)) return msg.send1(d, ws, w);
    if (base.load64(w + view.W_UNDO) == 0) {
        u64 um = msg.send0(msg.send0(fbase.cls(fbase.NSUNDOMANAGER), msg.get(msg.ALLOC)), msg.get(msg.INIT));
        base.store64(w + view.W_UNDO, um);
    }
    return base.load64(w + view.W_UNDO);
}
public extern "C" void quasar_NSWindow_undo(u64 w, u64 cmd, u64 sender) {
    u64 um = msg.send0(w, sel("undoManager"));
    if (um == 0 || !msg.send0_bool(um, sel("canUndo"))) {
        view.beep();
        return;
    }
    u64 x = msg.send0(um, sel("undo"));
}
public extern "C" void quasar_NSWindow_redo(u64 w, u64 cmd, u64 sender) {
    u64 um = msg.send0(w, sel("undoManager"));
    if (um == 0 || !msg.send0_bool(um, sel("canRedo"))) {
        view.beep();
        return;
    }
    u64 x = msg.send0(um, sel("redo"));
}

// ---- the mouse -----------------------------------------------------------------------------------

i64 gran_start(u64 v, i64 i, u64 g) {
    if (g == 1) return fields.word_start(str_of(v), i);
    if (g == 2) return para_start(v, i);
    return i;
}
i64 gran_end(u64 v, i64 i, u64 g) {
    if (g == 1) return fields.word_end(str_of(v), i);
    if (g == 2) {
        i64 e = para_end(v, i);
        return e < len_of(v) ? e + 1 : e;
    }
    return i;
}
public extern "C" void quasar_NSText_mouseDown(u64 v, u64 cmd, u64 e) {
    if (!has(v, F_SELECTABLE)) {
        view.quasar_NSResponder_forward(v, cmd, e);
        return;
    }
    u64 w = view.window_of(v);
    if (w == 0) return;
    if (!is_first(v) && window.quasar_NSWindow_makeFirstResponder(w, 0, v) == 0) return;
    stop_coalescing(v);
    setf(v, T_GOAL, -1.0);
    i64 i = index_at_view(v, control.local_point(v, e));
    i64 clicks = event.quasar_NSEvent_clickCount(e, 0);
    u64 flags = base.load64(e + event.E_FLAGS);
    u64 g = clicks >= 3 ? 2 : (clicks == 2 ? 1 : 0);
    base.store64(v + T_GRAN, g);
    if (g == 0 && (flags & event.SHIFT) != 0) {
        extend_to(v, i);
        seti(v, T_CLICK, geti(v, T_ANCHOR));
        seti(v, T_CLICK_LEN, 0);
    } else {
        i64 a = gran_start(v, i, g);
        i64 b = gran_end(v, i, g);
        select_range(v, a, b);
        seti(v, T_CLICK, a);
        seti(v, T_CLICK_LEN, b - a);
    }
    take_typing_attributes(v);
}
public extern "C" void quasar_NSText_mouseDragged(u64 v, u64 cmd, u64 e) {
    if (!has(v, F_SELECTABLE) || !is_first(v)) return;
    i64 i = index_at_view(v, control.local_point(v, e));
    u64 g = base.load64(v + T_GRAN);
    i64 a = geti(v, T_CLICK);
    i64 b = a + geti(v, T_CLICK_LEN);
    if (i < a) {
        set_sel(v, gran_start(v, i, g), b - gran_start(v, i, g));
        seti(v, T_ANCHOR, b);
    } else {
        i64 e2 = maxi(b, gran_end(v, i, g));
        set_sel(v, a, e2 - a);
        seti(v, T_ANCHOR, a);
    }
    scroll_to(v, i);
}
public extern "C" void quasar_NSText_mouseUp(u64 v, u64 cmd, u64 e) {
    take_typing_attributes(v);
}

// ---- the responder -------------------------------------------------------------------------------

public extern "C" u8 quasar_NSText_acceptsFirstResponder(u64 v, u64 cmd) { return has(v, F_SELECTABLE) ? 1 : 0; }
public extern "C" u8 quasar_NSText_becomeFirstResponder(u64 v, u64 cmd) {
    redisplay(v);
    return 1;
}
public extern "C" u8 quasar_NSText_resignFirstResponder(u64 v, u64 cmd) {
    if (has(v, F_BEGAN)) {
        u64 d = delegate_of(v);
        if (d != 0 && msg.responds(d, sel("textShouldEndEditing:")) && !yes(msg.send1(d, sel("textShouldEndEditing:"), v))) return 0;
        put_flag(v, F_BEGAN, false);
        notify(v, N_END, 0);
    }
    stop_coalescing(v);
    redisplay(v);
    return 1;
}
public extern "C" u8 quasar_NSText_isFlipped(u64 v, u64 cmd) { return 1; }

// ---- sizing --------------------------------------------------------------------------------------

u64 clip_of(u64 v) {
    u64 sv = view.superview(v);
    return sv != 0 && scroll.cls(0) != 0 && fbase.kind_of(sv, scroll.cls(0)) ? sv : 0;
}
void container_follows(u64 v) {
    u64 c = tc_of(v);
    if (c == 0) return;
    geometry.Rect f = view.frame(v);
    geometry.Size z = textstore.quasar_NSTextContainer_size(c, 0);
    if (textstore.tracks(c, textstore.TRACKS_WIDTH)) z.width = maxf(0.0, f.size.width - 2.0 * inset_w(v));
    if (textstore.tracks(c, textstore.TRACKS_HEIGHT)) z.height = maxf(0.0, f.size.height - 2.0 * inset_h(v));
    textstore.set_size(c, z);
}
// The view's size after the text (the resizable directions) and its clip view's height.
public void fit(u64 v) {
    if (base.load64(v + T_SIZING) != 0) return;
    base.store64(v + T_SIZING, 1);
    u64 clip = clip_of(v);
    geometry.Rect f = view.frame(v);
    f64 w = f.size.width;
    f64 h = f.size.height;
    container_follows(v);
    u64 lm = lm_of(v);
    if (lm != 0 && (has(v, F_HRES) || has(v, F_VRES))) {
        geometry.Size used = textstore.used_size(lm);
        if (has(v, F_HRES)) w = clampf(used.width + 2.0 * inset_w(v), getf(v, T_MIN), getf(v, T_MAX));
        if (has(v, F_VRES)) {
            h = clampf(used.height + 2.0 * inset_h(v), getf(v, T_MIN + 8), getf(v, T_MAX + 8));
            if (clip != 0) h = maxf(h, view.bounds(clip).size.height);
        }
        f = view.frame(v);
        if (w != f.size.width || h != f.size.height) {
            msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), geometry.Size{w, h});
            container_follows(v);
        }
    }
    base.store64(v + T_SIZING, 0);
    redisplay(v);
}
public extern "C" void quasar_NSText_sizeToFit(u64 v, u64 cmd) { fit(v); }
// The layout manager's text or container changed.
public extern "C" u64 quasar_textview_layout_changed(u64 v) {
    if (is_text(v)) fit(v);
    return 0;
}
public extern "C" u64 quasar_textview_view_changed(u64 v, u64 which) {
    if (which != view.CHANGE_FRAME) return 0;
    if (is_text(v)) {
        if (base.load64(v + T_SIZING) == 0) fit(v);
    } else if (scroll.cls(0) != 0 && fbase.kind_of(v, scroll.cls(0))) {
        u64 d = msg.send0(v, sel("documentView"));
        if (is_text(d)) fit(d);
    }
    return 0;
}
public extern "C" u64 quasar_textview_tree(u64 v, u64 which) {
    if (which == view.TREE_ADDED && is_text(v) && clip_of(v) != 0) fit(v);
    return 0;
}

// ---- drawing -------------------------------------------------------------------------------------

u64 background_of(u64 v) {
    u64 c = base.load64(v + T_BG);
    return c != 0 ? c : nscolor.system_color(7);
}
u64 insertion_color(u64 v) {
    u64 c = base.load64(v + T_IP);
    return c != 0 ? c : nscolor.system_color(4);
}
public extern "C" void quasar_NSText_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    if (has(v, F_DRAWS_BG)) {
        control.fill_color(g, background_of(v));
        bitmap.quasar_CGContextFillRect(g, dirty);
    }
    u64 lm = lm_of(v);
    if (lm == 0) return;
    textstore.ensure(lm);
    geometry.Point o = origin_of(v);
    i64 n = len_of(v);
    bool key = window.key_window() == view.window_of(v) && is_first(v);
    textstore.quasar_NSLayoutManager_drawBackground(lm, 0, string.Range{.loc = 0, .len = n}, o);
    if (sel_len(v) > 0) {
        control.fill(g, key ? 8 : 24);
        i64 a = sel_loc(v);
        i64 b = a + sel_len(v);
        for (u64 k = 0; k < textstore.line_count(lm); k++) {
            string.Range r = textstore.line_range(lm, k);
            if (r.loc + r.len <= a || r.loc >= b) continue;
            geometry.Rect q = textstore.range_rect_on(lm, k, a, b);
            bitmap.quasar_CGContextFillRect(g, rect(o.x + q.origin.x, o.y + q.origin.y, q.size.width, q.size.height));
        }
    }
    textstore.quasar_NSLayoutManager_drawGlyphs(lm, 0, string.Range{.loc = 0, .len = n}, o);
    if (key && sel_len(v) == 0 && has(v, F_EDITABLE)) {
        geometry.Rect c = caret_view_rect(v, sel_loc(v));
        f64 px = f64(i64(c.origin.x)) + 0.5;
        control.stroke_color(g, insertion_color(v));
        bitmap.quasar_CGContextSetLineWidth(g, 1.0);
        bitmap.quasar_CGContextBeginPath(g);
        bitmap.quasar_CGContextMoveToPoint(g, px, c.origin.y);
        bitmap.quasar_CGContextAddLineToPoint(g, px, c.origin.y + c.size.height);
        bitmap.quasar_CGContextStrokePath(g);
    }
}

// ---- making ----------------------------------------------------------------------------------------

u64 new_of(u64 c) { return msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT)); }
void default_typing(u64 v) {
    u64 d = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    u64 x = msg.send2(d, sel("setObject:forKey:"), textkit.quasar_NSFont_userFontOfSize(0, 0, 12.0), fbase.ar(string.from_str("NSFont")));
    x = msg.send2(d, sel("setObject:forKey:"), nscolor.system_color(4), fbase.ar(string.from_str("NSColor")));
    x = msg.send2(d, sel("setObject:forKey:"), textkit.quasar_NSParagraphStyle_defaultParagraphStyle(0, 0), fbase.ar(string.from_str("NSParagraphStyle")));
    u64 old = base.load64(v + T_TYPING);
    base.store64(v + T_TYPING, d);
    if (old != 0) fbase.release(old);
}
void setup(u64 v, geometry.Rect r) {
    base.store64(v + T_FLAGS, F_EDITABLE | F_SELECTABLE | F_RICH | F_DRAWS_BG | F_VRES);
    setf(v, T_MIN, r.size.width);
    setf(v, T_MIN + 8, r.size.height);
    setf(v, T_MAX, BIG);
    setf(v, T_MAX + 8, BIG);
    setf(v, T_GOAL, -1.0);
    default_typing(v);
}
void adopt_container(u64 v, u64 c) {
    if (c != 0) fbase.retain(c);
    u64 old = base.load64(v + T_TC);
    base.store64(v + T_TC, c);
    if (old != 0) {
        if (textstore.text_view_of(old) == v) textstore.quasar_NSTextContainer_setTextView(old, 0, 0);
        fbase.release(old);
    }
    if (c != 0) textstore.quasar_NSTextContainer_setTextView(c, 0, v);
    // The view keeps the container's layout manager and text storage.
    u64 lm = lm_of(v);
    u64 ts = ts_of(v);
    if (lm != 0) fbase.retain(lm);
    if (ts != 0) fbase.retain(ts);
    u64 olm = base.load64(v + T_LM);
    u64 ots = base.load64(v + T_STORAGE);
    base.store64(v + T_LM, lm);
    base.store64(v + T_STORAGE, ts);
    if (olm != 0) fbase.release(olm);
    if (ots != 0) fbase.release(ots);
    set_sel(v, sel_loc(v), sel_len(v));
}
public extern "C" u64 quasar_NSTextView_initWithFrameContainer(u64 v, u64 cmd, geometry.Rect r, u64 c) {
    u64 o = view.quasar_NSView_initWithFrame(v, 0, r);
    if (o == 0) return 0;
    setup(o, r);
    adopt_container(o, c);
    fit(o);
    return o;
}
public extern "C" u64 quasar_NSText_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 ts = new_of(textstore.cls(0));
    u64 lm = new_of(textstore.cls(2));
    u64 c = msg.send0(textstore.cls(1), msg.get(msg.ALLOC));
    c = textstore.quasar_NSTextContainer_initWithSize(c, 0, geometry.Size{r.size.width, BIG});
    textstore.quasar_NSTextContainer_setWidthTracks(c, 0, 1);
    textstore.quasar_NSLayoutManager_addTextContainer(lm, 0, c);
    textstore.quasar_NSTextStorage_addLayoutManager(ts, 0, lm);
    u64 o = quasar_NSTextView_initWithFrameContainer(v, 0, r, c);
    fbase.release(c);
    fbase.release(lm);
    fbase.release(ts);
    return o;
}
public extern "C" u64 quasar_NSText_init(u64 v, u64 cmd) { return quasar_NSText_initWithFrame(v, 0, rect(0.0, 0.0, 0.0, 0.0)); }
public extern "C" void quasar_NSText_dealloc(u64 v, u64 cmd) {
    stop_coalescing(v);
    adopt_container(v, 0);
    u64[3] offs = {T_BG, T_IP, T_TYPING};
    for (usize i = 0; i < 3; i++) {
        u64 x = base.load64(v + offs[i]);
        if (x != 0) fbase.release(x);
    }
    view.quasar_NSView_dealloc(v, cmd);
}
// +scrollableTextView: a scroll view with a vertical scroller and a text
// view that follows its width.
public extern "C" u64 quasar_NSTextView_scrollableTextView(u64 c, u64 cmd) {
    u64 sv = msg.send0(scroll.cls(2), msg.get(msg.ALLOC));
    sv = scroll.quasar_NSScrollView_initWithFrame(sv, 0, rect(0.0, 0.0, 0.0, 0.0));
    scroll.quasar_NSScrollView_setHasVerticalScroller(sv, 0, 1);
    u64 tv = msg.send0(c, msg.get(msg.ALLOC));
    tv = quasar_NSText_initWithFrame(tv, 0, rect(0.0, 0.0, 0.0, 0.0));
    setf(tv, T_MIN, 0.0);
    setf(tv, T_MIN + 8, 0.0);
    view.quasar_NSView_setAutoresizingMask(tv, 0, 2);
    u64 x = msg.send1(sv, sel("setDocumentView:"), tv);
    fbase.release(tv);
    return fbase.ar(sv);
}

// ---- properties ----------------------------------------------------------------------------------

public extern "C" u64 quasar_NSText_string(u64 v, u64 cmd) {
    u64 ts = ts_of(v);
    if (ts == 0) return fbase.ar(string.from_str(""));
    return msg.send0(ts, sel("string"));
}
public extern "C" void quasar_NSText_setString(u64 v, u64 cmd, u64 s) {
    u64 ts = ts_of(v);
    if (ts == 0) return;
    stop_coalescing(v);
    u64 t = s == 0 ? fbase.ar(string.from_str("")) : s;
    cfattr.quasar_CFAttributedStringReplaceAttributedString(ts, string.Range{.loc = 0, .len = len_of(v)}, attributed(v, t));
    caret_to(v, len_of(v));
}
public extern "C" void quasar_NSText_replaceCharacters(u64 v, u64 cmd, string.Range r, u64 s) {
    u64 ts = ts_of(v);
    i64 n = len_of(v);
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > n) fbase.raise(fbase.RANGE, "-[NSText replaceCharactersInRange:withString:]: range beyond the text");
    if (ts == 0) return;
    stop_coalescing(v);
    u64 t = s == 0 ? fbase.ar(string.from_str("")) : s;
    if (n == 0) cfattr.quasar_CFAttributedStringReplaceAttributedString(ts, r, attributed(v, t));
    else cfattr.quasar_CFAttributedStringReplaceString(ts, r, t);
    i64 delta = string.length(t) - r.len;
    i64 a = sel_loc(v);
    i64 b = a + sel_len(v);
    if (a >= r.loc + r.len) a = a + delta;
    else if (a > r.loc) a = r.loc + string.length(t);
    if (b >= r.loc + r.len) b = b + delta;
    else if (b > r.loc) b = r.loc + string.length(t);
    select_range(v, a, maxi(a, b));
}
public extern "C" string.Range quasar_NSText_selectedRange(u64 v, u64 cmd) { return string.Range{.loc = sel_loc(v), .len = sel_len(v)}; }
public extern "C" void quasar_NSText_setSelectedRange(u64 v, u64 cmd, string.Range r) {
    i64 n = len_of(v);
    if (r.loc < 0 || r.len < 0 || r.loc + r.len > n) fbase.raise(fbase.RANGE, "-[NSText setSelectedRange:]: range beyond the text");
    stop_coalescing(v);
    setf(v, T_GOAL, -1.0);
    select_range(v, r.loc, r.loc + r.len);
    take_typing_attributes(v);
}
// The attribute at the selection (or the typing attribute).
u64 attribute_here(u64 v, str key) {
    u64 ts = ts_of(v);
    u64 k = fbase.ar(string.from_str(key));
    if (ts != 0 && len_of(v) > 0) {
        i64 i = mini(sel_loc(v), len_of(v) - 1);
        return cfattr.quasar_CFAttributedStringGetAttribute(ts, i, k, 0);
    }
    return msg.send1(typing_of(v), sel("objectForKey:"), k);
}
void set_typing_attribute(u64 v, str key, u64 value) {
    u64 k = fbase.ar(string.from_str(key));
    if (value == 0) u64 x = msg.send1(typing_of(v), sel("removeObjectForKey:"), k);
    else u64 y = msg.send2(typing_of(v), sel("setObject:forKey:"), value, k);
}
// Sets an attribute over a range (the whole text without rich text).
void apply(u64 v, str key, u64 value, i64 loc, i64 len) {
    u64 ts = ts_of(v);
    i64 n = len_of(v);
    if (loc < 0 || len < 0 || loc + len > n) fbase.raise(fbase.RANGE, "-[NSText setFont:range:]: range beyond the text");
    if (!has(v, F_RICH)) {
        loc = 0;
        len = n;
        set_typing_attribute(v, key, value);
    }
    if (ts == 0 || len == 0) return;
    u64 k = fbase.ar(string.from_str(key));
    if (value == 0) cfattr.quasar_CFAttributedStringRemoveAttribute(ts, string.Range{.loc = loc, .len = len}, k);
    else cfattr.quasar_CFAttributedStringSetAttribute(ts, string.Range{.loc = loc, .len = len}, k, value);
}
public extern "C" u64 quasar_NSText_font(u64 v, u64 cmd) { return attribute_here(v, "NSFont"); }
public extern "C" void quasar_NSText_setFont(u64 v, u64 cmd, u64 f) {
    if (f == 0) return;
    set_typing_attribute(v, "NSFont", f);
    apply(v, "NSFont", f, 0, len_of(v));
}
public extern "C" void quasar_NSText_setFontRange(u64 v, u64 cmd, u64 f, string.Range r) {
    if (f == 0) return;
    apply(v, "NSFont", f, r.loc, r.len);
}
public extern "C" u64 quasar_NSText_textColor(u64 v, u64 cmd) { return attribute_here(v, "NSColor"); }
public extern "C" void quasar_NSText_setTextColor(u64 v, u64 cmd, u64 c) {
    set_typing_attribute(v, "NSColor", c);
    apply(v, "NSColor", c, 0, len_of(v));
}
public extern "C" void quasar_NSText_setTextColorRange(u64 v, u64 cmd, u64 c, string.Range r) { apply(v, "NSColor", c, r.loc, r.len); }
public extern "C" i64 quasar_NSText_alignment(u64 v, u64 cmd) {
    u64 p = attribute_here(v, "NSParagraphStyle");
    return p == 0 ? 4 : bitcast::<i64>(msg.send0(p, sel("alignment")));
}
public extern "C" void quasar_NSText_setAlignment(u64 v, u64 cmd, i64 a) {
    u64 p = attribute_here(v, "NSParagraphStyle");
    if (p == 0) p = textkit.quasar_NSParagraphStyle_defaultParagraphStyle(0, 0);
    u64 m = fbase.ar(msg.send0(p, sel("mutableCopy")));
    textkit.quasar_NSParagraphStyle_setAlignment(m, 0, a);
    set_typing_attribute(v, "NSParagraphStyle", m);
    bool rich = has(v, F_RICH);
    put_flag(v, F_RICH, true);
    apply(v, "NSParagraphStyle", m, 0, len_of(v));
    put_flag(v, F_RICH, rich);
}
u8 flag_of(u64 v, u64 f) { return has(v, f) ? 1 : 0; }
public extern "C" u8 quasar_NSText_isEditable(u64 v, u64 cmd) { return flag_of(v, F_EDITABLE); }
public extern "C" void quasar_NSText_setEditable(u64 v, u64 cmd, u8 b) {
    put_flag(v, F_EDITABLE, b != 0);
    if (b != 0) put_flag(v, F_SELECTABLE, true);
    redisplay(v);
}
public extern "C" u8 quasar_NSText_isSelectable(u64 v, u64 cmd) { return flag_of(v, F_SELECTABLE); }
public extern "C" void quasar_NSText_setSelectable(u64 v, u64 cmd, u8 b) {
    put_flag(v, F_SELECTABLE, b != 0);
    if (b == 0) put_flag(v, F_EDITABLE, false);
    redisplay(v);
}
public extern "C" u8 quasar_NSText_isRichText(u64 v, u64 cmd) { return flag_of(v, F_RICH); }
public extern "C" void quasar_NSText_setRichText(u64 v, u64 cmd, u8 b) { put_flag(v, F_RICH, b != 0); }
public extern "C" u8 quasar_NSText_drawsBackground(u64 v, u64 cmd) { return flag_of(v, F_DRAWS_BG); }
public extern "C" void quasar_NSText_setDrawsBackground(u64 v, u64 cmd, u8 b) {
    put_flag(v, F_DRAWS_BG, b != 0);
    redisplay(v);
}
public extern "C" u64 quasar_NSText_backgroundColor(u64 v, u64 cmd) { return background_of(v); }
void store_obj(u64 v, u64 off, u64 o) {
    if (o != 0) fbase.retain(o);
    u64 old = base.load64(v + off);
    base.store64(v + off, o);
    if (old != 0) fbase.release(old);
    redisplay(v);
}
public extern "C" void quasar_NSText_setBackgroundColor(u64 v, u64 cmd, u64 c) { store_obj(v, T_BG, c); }
public extern "C" u64 quasar_NSTextView_insertionPointColor(u64 v, u64 cmd) { return insertion_color(v); }
public extern "C" void quasar_NSTextView_setInsertionPointColor(u64 v, u64 cmd, u64 c) { store_obj(v, T_IP, c); }
public extern "C" u64 quasar_NSText_delegate(u64 v, u64 cmd) { return delegate_of(v); }
public extern "C" void quasar_NSText_setDelegate(u64 v, u64 cmd, u64 d) { base.store64(v + T_DELEGATE, d); }
public extern "C" u8 quasar_NSText_isHorizontallyResizable(u64 v, u64 cmd) { return flag_of(v, F_HRES); }
public extern "C" void quasar_NSText_setHorizontallyResizable(u64 v, u64 cmd, u8 b) { put_flag(v, F_HRES, b != 0); }
public extern "C" u8 quasar_NSText_isVerticallyResizable(u64 v, u64 cmd) { return flag_of(v, F_VRES); }
public extern "C" void quasar_NSText_setVerticallyResizable(u64 v, u64 cmd, u8 b) { put_flag(v, F_VRES, b != 0); }
public extern "C" geometry.Size quasar_NSText_minSize(u64 v, u64 cmd) { return geometry.Size{getf(v, T_MIN), getf(v, T_MIN + 8)}; }
public extern "C" void quasar_NSText_setMinSize(u64 v, u64 cmd, geometry.Size z) {
    setf(v, T_MIN, z.width);
    setf(v, T_MIN + 8, z.height);
}
public extern "C" geometry.Size quasar_NSText_maxSize(u64 v, u64 cmd) { return geometry.Size{getf(v, T_MAX), getf(v, T_MAX + 8)}; }
public extern "C" void quasar_NSText_setMaxSize(u64 v, u64 cmd, geometry.Size z) {
    setf(v, T_MAX, z.width);
    setf(v, T_MAX + 8, z.height);
}
public extern "C" void quasar_NSText_scrollRangeToVisible(u64 v, u64 cmd, string.Range r) {
    u64 lm = lm_of(v);
    if (lm == 0) return;
    geometry.Rect b = r.len == 0 ? caret_view_rect(v, r.loc) : textstore.quasar_NSLayoutManager_boundingRect(lm, 0, r, tc_of(v));
    if (r.len > 0) {
        b.origin.x = b.origin.x + inset_w(v);
        b.origin.y = b.origin.y + inset_h(v);
    }
    if (b.size.width < 1.0) b.size.width = 1.0;
    u8 x = scroll.quasar_NSView_scrollRectToVisible(v, 0, b);
}
public extern "C" u8 quasar_NSTextView_allowsUndo(u64 v, u64 cmd) { return flag_of(v, F_UNDO); }
public extern "C" void quasar_NSTextView_setAllowsUndo(u64 v, u64 cmd, u8 b) {
    put_flag(v, F_UNDO, b != 0);
    if (b == 0) stop_coalescing(v);
}
public extern "C" u64 quasar_NSTextView_typingAttributes(u64 v, u64 cmd) {
    return fbase.ar(msg.send0(typing_of(v), sel("copy")));
}
public extern "C" void quasar_NSTextView_setTypingAttributes(u64 v, u64 cmd, u64 d) {
    if (d == 0) default_typing(v);
    else set_typing(v, d);
}
public extern "C" u64 quasar_NSTextView_textContainer(u64 v, u64 cmd) { return tc_of(v); }
public extern "C" void quasar_NSTextView_setTextContainer(u64 v, u64 cmd, u64 c) {
    adopt_container(v, c);
    fit(v);
}
public extern "C" u64 quasar_NSTextView_layoutManager(u64 v, u64 cmd) { return lm_of(v); }
public extern "C" u64 quasar_NSTextView_textStorage(u64 v, u64 cmd) { return ts_of(v); }
public extern "C" geometry.Size quasar_NSTextView_inset(u64 v, u64 cmd) { return geometry.Size{inset_w(v), inset_h(v)}; }
public extern "C" void quasar_NSTextView_setInset(u64 v, u64 cmd, geometry.Size z) {
    setf(v, T_INSET, z.width);
    setf(v, T_INSET + 8, z.height);
    fit(v);
}
public extern "C" geometry.Point quasar_NSTextView_containerOrigin(u64 v, u64 cmd) { return origin_of(v); }
public extern "C" u64 quasar_NSTextView_characterIndexForInsertion(u64 v, u64 cmd, geometry.Point p) { return u64(index_at_view(v, p)); }

// ---- exports and installation --------------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES + NNOTES;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSText";
        case 1: return "_OBJC_CLASS_$_NSTextView";
        case 2: return "_OBJC_METACLASS_$_NSText";
        case 3: return "_OBJC_METACLASS_$_NSTextView";
        case 4: return "_NSTextDidBeginEditingNotification";
        case 5: return "_NSTextDidEndEditingNotification";
        case 6: return "_NSTextDidChangeNotification";
        case 7: return "_NSTextViewDidChangeSelectionNotification";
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
public void install() {
    u64 nv = view.view_class();
    u64 t = fbase.define("NSText", nv, 0, TEXT_SIZE);
    u64 tv = fbase.define("NSTextView", t, 0, TEXT_SIZE);
    unsafe {
        CLS[0] = t;
        CLS[1] = tv;
    }
    textstore.set_view_hook(base.fn_addr(quasar_textview_layout_changed));
    view.set_change_hook(base.fn_addr(quasar_textview_view_changed));
    view.set_tree_hook(base.fn_addr(quasar_textview_tree));

    // NSResponder and NSWindow.
    u64 r = view.responder_class();
    fbase.im(r, "interpretKeyEvents:", "v24@0:8@16", base.fn_addr(quasar_NSResponder_interpretKeyEvents));
    fbase.im(r, "insertText:", "v24@0:8@16", base.fn_addr(quasar_NSResponder_insertText));
    fbase.im(r, "undoManager", "@16@0:8", base.fn_addr(quasar_NSResponder_undoManager));
    u64 w = window.window_class();
    fbase.im(w, "undoManager", "@16@0:8", base.fn_addr(quasar_NSWindow_undoManager));
    fbase.im(w, "undo:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_undo));
    fbase.im(w, "redo:", "v24@0:8@16", base.fn_addr(quasar_NSWindow_redo));

    // NSText.
    str<'static> rect_t = "{CGRect={CGPoint=dd}{CGSize=dd}}";
    fbase.im(t, "init", "@16@0:8", base.fn_addr(quasar_NSText_init));
    fbase.im(t, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSText_initWithFrame));
    fbase.im(t, "dealloc", "v16@0:8", base.fn_addr(quasar_NSText_dealloc));
    getset(t, "string", "setString:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSText_string), base.fn_addr(quasar_NSText_setString));
    fbase.im(t, "replaceCharactersInRange:withString:", "v40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSText_replaceCharacters));
    getset(t, "selectedRange", "setSelectedRange:", "{_NSRange=QQ}16@0:8", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSText_selectedRange),
           base.fn_addr(quasar_NSText_setSelectedRange));
    getset(t, "font", "setFont:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSText_font), base.fn_addr(quasar_NSText_setFont));
    fbase.im(t, "setFont:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSText_setFontRange));
    getset(t, "textColor", "setTextColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSText_textColor), base.fn_addr(quasar_NSText_setTextColor));
    fbase.im(t, "setTextColor:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSText_setTextColorRange));
    getset(t, "alignment", "setAlignment:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSText_alignment), base.fn_addr(quasar_NSText_setAlignment));
    getset(t, "isEditable", "setEditable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSText_isEditable), base.fn_addr(quasar_NSText_setEditable));
    getset(t, "isSelectable", "setSelectable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSText_isSelectable), base.fn_addr(quasar_NSText_setSelectable));
    getset(t, "isRichText", "setRichText:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSText_isRichText), base.fn_addr(quasar_NSText_setRichText));
    getset(t, "drawsBackground", "setDrawsBackground:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSText_drawsBackground),
           base.fn_addr(quasar_NSText_setDrawsBackground));
    getset(t, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSText_backgroundColor),
           base.fn_addr(quasar_NSText_setBackgroundColor));
    getset(t, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSText_delegate), base.fn_addr(quasar_NSText_setDelegate));
    getset(t, "isHorizontallyResizable", "setHorizontallyResizable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSText_isHorizontallyResizable),
           base.fn_addr(quasar_NSText_setHorizontallyResizable));
    getset(t, "isVerticallyResizable", "setVerticallyResizable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSText_isVerticallyResizable),
           base.fn_addr(quasar_NSText_setVerticallyResizable));
    getset(t, "minSize", "setMinSize:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSText_minSize), base.fn_addr(quasar_NSText_setMinSize));
    getset(t, "maxSize", "setMaxSize:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSText_maxSize), base.fn_addr(quasar_NSText_setMaxSize));
    fbase.im(t, "sizeToFit", "v16@0:8", base.fn_addr(quasar_NSText_sizeToFit));
    fbase.im(t, "scrollRangeToVisible:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSText_scrollRangeToVisible));
    fbase.im(t, "selectAll:", "v24@0:8@16", base.fn_addr(quasar_NSText_selectAll));
    fbase.im(t, "copy:", "v24@0:8@16", base.fn_addr(quasar_NSText_copySelection));
    fbase.im(t, "cut:", "v24@0:8@16", base.fn_addr(quasar_NSText_cut));
    fbase.im(t, "paste:", "v24@0:8@16", base.fn_addr(quasar_NSText_paste));
    fbase.im(t, "delete:", "v24@0:8@16", base.fn_addr(quasar_NSText_delete));
    fbase.im(t, "keyDown:", "v24@0:8@16", base.fn_addr(quasar_NSText_keyDown));
    fbase.im(t, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSText_mouseDown));
    fbase.im(t, "mouseDragged:", "v24@0:8@16", base.fn_addr(quasar_NSText_mouseDragged));
    fbase.im(t, "mouseUp:", "v24@0:8@16", base.fn_addr(quasar_NSText_mouseUp));
    fbase.im(t, "acceptsFirstResponder", "c16@0:8", base.fn_addr(quasar_NSText_acceptsFirstResponder));
    fbase.im(t, "becomeFirstResponder", "c16@0:8", base.fn_addr(quasar_NSText_becomeFirstResponder));
    fbase.im(t, "resignFirstResponder", "c16@0:8", base.fn_addr(quasar_NSText_resignFirstResponder));
    fbase.im(t, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSText_isFlipped));
    fbase.im(t, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSText_drawRect));
    // NSText's editing (the same implementation as NSTextView's).
    fbase.im(t, "insertText:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_insertText));
    fbase.im(t, "doCommandBySelector:", "v24@0:8:16", base.fn_addr(quasar_NSTextView_doCommandBySelector));
    fbase.im(t, "_quasarUndoReplace:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_undoReplace));
    for (u32 i = 0; i < NMOVES; i++) fbase.im(t, move_name(i), "v24@0:8@16", base.fn_addr(quasar_NSTextView_move));
    for (u32 i = 0; i < NMOVES2; i++) fbase.im(t, move_name2(i), "v24@0:8@16", base.fn_addr(quasar_NSTextView_move));
    fbase.im(t, "deleteBackward:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteBackward));
    fbase.im(t, "deleteForward:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteForward));
    fbase.im(t, "deleteWordBackward:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteWordBackward));
    fbase.im(t, "deleteWordForward:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteWordForward));
    fbase.im(t, "deleteToBeginningOfLine:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteToBeginningOfLine));
    fbase.im(t, "deleteToEndOfLine:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteToEndOfLine));
    fbase.im(t, "deleteToBeginningOfParagraph:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteToBeginningOfParagraph));
    fbase.im(t, "deleteToEndOfParagraph:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_deleteToEndOfParagraph));
    fbase.im(t, "insertNewline:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_insertNewline));
    fbase.im(t, "insertNewlineIgnoringFieldEditor:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_insertNewline));
    fbase.im(t, "insertTab:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_insertTab));
    fbase.im(t, "insertTabIgnoringFieldEditor:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_insertTab));
    fbase.im(t, "transpose:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_transpose));
    fbase.im(t, "selectParagraph:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_selectParagraph));
    fbase.im(t, "selectWord:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_selectWord));
    fbase.im(t, "selectLine:", "v24@0:8@16", base.fn_addr(quasar_NSTextView_selectLine));

    // NSTextView.
    fbase.cm(tv, "scrollableTextView", "@16@0:8", base.fn_addr(quasar_NSTextView_scrollableTextView));
    fbase.im(tv, "initWithFrame:textContainer:", "@56@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48", base.fn_addr(quasar_NSTextView_initWithFrameContainer));
    getset(tv, "textContainer", "setTextContainer:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextView_textContainer),
           base.fn_addr(quasar_NSTextView_setTextContainer));
    fbase.im(tv, "layoutManager", "@16@0:8", base.fn_addr(quasar_NSTextView_layoutManager));
    fbase.im(tv, "textStorage", "@16@0:8", base.fn_addr(quasar_NSTextView_textStorage));
    getset(tv, "textContainerInset", "setTextContainerInset:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSTextView_inset),
           base.fn_addr(quasar_NSTextView_setInset));
    fbase.im(tv, "textContainerOrigin", "{CGPoint=dd}16@0:8", base.fn_addr(quasar_NSTextView_containerOrigin));
    getset(tv, "insertionPointColor", "setInsertionPointColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextView_insertionPointColor),
           base.fn_addr(quasar_NSTextView_setInsertionPointColor));
    getset(tv, "allowsUndo", "setAllowsUndo:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTextView_allowsUndo), base.fn_addr(quasar_NSTextView_setAllowsUndo));
    getset(tv, "typingAttributes", "setTypingAttributes:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextView_typingAttributes),
           base.fn_addr(quasar_NSTextView_setTypingAttributes));
    fbase.im(tv, "shouldChangeTextInRange:replacementString:", "c40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSTextView_shouldChange));
    fbase.im(tv, "didChangeText", "v16@0:8", base.fn_addr(quasar_NSTextView_didChangeText));
    fbase.im(tv, "characterIndexForInsertionAtPoint:", "Q32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSTextView_characterIndexForInsertion));
}
