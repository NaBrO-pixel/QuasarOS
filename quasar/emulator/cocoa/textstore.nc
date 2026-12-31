// emulator.cocoa.textstore: TextKit 1's model - NSTextStorage,
// NSTextContainer and NSLayoutManager (docs/FRAMEWORKS.md §7h,
// docs/APPKIT.md A7), from AppKit's documentation.
//
// NSTextStorage is an NSMutableAttributedString (objc/fattr.nc) that
// records its changes: each mutating method reports what it changed
// (edited:range:changeInLength: with NSTextStorageEditedCharacters and/or
// NSTextStorageEditedAttributes); outside beginEditing/endEditing (which
// nest) the changes are processed at once, otherwise at the outermost
// endEditing. Processing sends the delegate
// textStorage:willProcessEditing:range:changeInLength: and posts
// NSTextStorageWillProcessEditingNotification, then
// textStorage:didProcessEditing:range:changeInLength: and
// NSTextStorageDidProcessEditingNotification, then tells its layout
// managers; editedMask, editedRange (in the new string) and
// changeInLength describe the accumulated changes meanwhile.
//
// NSTextContainer: a size (lines wrap at its width less twice the line
// fragment padding, 5 points; -init gives 10,000,000 by 10,000,000),
// whether its width and height follow its text view, its layout manager
// and text view.
//
// NSLayoutManager lays its text storage out in its first text container
// (Quasar uses one container per layout manager: later ones get no text)
// with the CoreText frame setter (graphics/frame.nc: Pango lines, the
// paragraph styles), on demand, after a change invalidated it. Quasar
// has one glyph per UTF-16 code unit, so glyph and character indices are
// the same (numberOfGlyphs is the length). Each line is a line fragment:
// the container's width by the line's height, at the line's top;
// the used rectangle is as wide as the line's text plus the padding. A
// text that is empty or ends with a paragraph separator has an extra line
// fragment after the last line, as high as the default line height of
// the font at its end (the user font, 12 points, for an empty text).
// Positions are in the container's coordinates (y down). Drawing draws
// the lines that meet a glyph range at a point in the current (flipped)
// context, and the background colour attribute's rectangles.
//
// Not done: several containers in a chain, non-rectangular containers
// (exclusion paths), non-contiguous layout (kept, unused), temporary
// attributes, glyph generation and substitution (shaping is Pango's),
// hyphenation, invisible characters, NSTextAttachment.
@mode(controlled) module emulator.cocoa.textstore;
import emulator.cocoa.msg;
import emulator.cocoa.textkit;
import emulator.cocoa.nscolor;
import emulator.graphics.bitmap;
import emulator.graphics.frame;
import emulator.graphics.geometry;
import emulator.graphics.line;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.cfattr;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fattr;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

// 0 NSTextStorage, 1 NSTextContainer, 2 NSLayoutManager.
constexpr u32 NCLASSES = 3;
static u64[3] CLS = {};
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
bool is_a(u64 o, u32 k) { return o != 0 && cls(k) != 0 && fbase.kind_of(o, cls(k)); }
u64 new_of(u32 c) { return msg.send0(msg.send0(fbase.cls(c), msg.get(msg.ALLOC)), msg.get(msg.INIT)); }
u64 count_of(u64 a) { return a == 0 ? 0 : msg.send0(a, msg.get(msg.COUNT)); }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }
constexpr u64 NOT_FOUND = 0x7fffffffffffffff;
void store_range(u64 p, i64 loc, i64 len) {
    if (p == 0) return;
    seti(p, 0, loc);
    seti(p, 8, len);
}
geometry.Rect union_rect(geometry.Rect a, geometry.Rect b) {
    if (a.size.width <= 0.0 && a.size.height <= 0.0) return b;
    f64 x0 = minf(a.origin.x, b.origin.x);
    f64 y0 = minf(a.origin.y, b.origin.y);
    f64 x1 = maxf(a.origin.x + a.size.width, b.origin.x + b.size.width);
    f64 y1 = maxf(a.origin.y + a.size.height, b.origin.y + b.size.height);
    return rect(x0, y0, x1 - x0, y1 - y0);
}

// ---- the notifications ---------------------------------------------------------------------------

constexpr u32 NSTRINGS = 2;
str<'static> string_value_of(u32 i) {
    if (i == 0) return "NSTextStorageWillProcessEditingNotification";
    return "NSTextStorageDidProcessEditingNotification";
}
static u64[2] STRINGS = {};
static u64[2] CELLS = {};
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
static u64 BG_KEY = 0;
u64 background_key() {
    unsafe {
        if (BG_KEY == 0) {
            BG_KEY = string.from_str("NSBackgroundColor");
            base.store32(BG_KEY + 12, 0xffffffff);
        }
        return BG_KEY;
    }
}

// ---- NSTextStorage -------------------------------------------------------------------------------
//
// After NSMutableAttributedString: +0 the layout managers (an
// NSMutableArray, made on first use; each retained), +8 the
// beginEditing depth, +16 the edited mask, +24 / +32 the edited range,
// +40 the change in length, +48 the delegate (not retained), +56 1 while
// processing.
constexpr u64 TS_MANAGERS = fattr.SIZE;
constexpr u64 TS_NEST = fattr.SIZE + 8;
constexpr u64 TS_MASK = fattr.SIZE + 16;
constexpr u64 TS_LOC = fattr.SIZE + 24;
constexpr u64 TS_LEN = fattr.SIZE + 32;
constexpr u64 TS_DELTA = fattr.SIZE + 40;
constexpr u64 TS_DELEGATE = fattr.SIZE + 48;
constexpr u64 TS_PROCESSING = fattr.SIZE + 56;
constexpr u64 STORAGE_SIZE = fattr.SIZE + 64;

public constexpr u64 EDITED_ATTRIBUTES = 1;
public constexpr u64 EDITED_CHARACTERS = 2;

i64 slen(u64 o) { return bitcast::<i64>(msg.send0(o, sel("length"))); }
u64 managers(u64 o) {
    if (base.load64(o + TS_MANAGERS) == 0) base.store64(o + TS_MANAGERS, new_of(fbase.NSMUTABLEARRAY));
    return base.load64(o + TS_MANAGERS);
}
public extern "C" void quasar_NSTextStorage_dealloc(u64 o, u64 cmd) {
    u64 m = base.load64(o + TS_MANAGERS);
    if (m != 0) {
        for (u64 i = 0; i < count_of(m); i++) base.store64(at(m, i) + LM_STORAGE, 0);
        fbase.release(m);
    }
    fattr.quasar_NSAttributedString_dealloc(o, cmd);
}
// Records a change: the range was [loc, loc + len) and has delta more
// characters now.
public void edited(u64 o, u64 mask, i64 loc, i64 len, i64 delta) {
    i64 nend = loc + len + delta;
    if (base.load64(o + TS_MASK) == 0) {
        seti(o, TS_LOC, loc);
        seti(o, TS_LEN, len + delta);
        seti(o, TS_DELTA, delta);
    } else {
        // The pending range, moved by this change, joined with it.
        i64 a = geti(o, TS_LOC);
        i64 e = a + geti(o, TS_LEN);
        if (a >= loc + len) a = a + delta;
        else if (a > loc) a = loc;
        if (e >= loc + len) e = e + delta;
        else if (e > loc) e = nend;
        i64 s0 = mini(a, loc);
        i64 e0 = maxi(e, nend);
        seti(o, TS_LOC, s0);
        seti(o, TS_LEN, e0 - s0);
        seti(o, TS_DELTA, geti(o, TS_DELTA) + delta);
    }
    base.store64(o + TS_MASK, base.load64(o + TS_MASK) | mask);
    if (base.load64(o + TS_NEST) == 0) process(o);
}
public extern "C" void quasar_NSTextStorage_edited(u64 o, u64 cmd, u64 mask, string.Range r, i64 delta) {
    edited(o, mask, r.loc, r.len, delta);
}
extern "C" void quasar_textstore_stub_7(u64 o, u64 s, u64 a, u64 m, i64 loc, i64 len, i64 d) {}
void tell_delegate(u64 o, str m) {
    u64 d = base.load64(o + TS_DELEGATE);
    if (d == 0 || !msg.responds(d, sel(m))) return;
    @callconv(c) void fn(u64, u64, u64, u64, i64, i64, i64) f = quasar_textstore_stub_7;
    unsafe {
        *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(d, sel(m));
        f(d, sel(m), o, base.load64(o + TS_MASK), geti(o, TS_LOC), geti(o, TS_LEN), geti(o, TS_DELTA));
    }
}
void process(u64 o) {
    if (base.load64(o + TS_PROCESSING) != 0 || base.load64(o + TS_MASK) == 0) return;
    base.store64(o + TS_PROCESSING, 1);
    tell_delegate(o, "textStorage:willProcessEditing:range:changeInLength:");
    fnotify.post_name(str_at(0), o, 0);
    tell_delegate(o, "textStorage:didProcessEditing:range:changeInLength:");
    fnotify.post_name(str_at(1), o, 0);
    u64 m = base.load64(o + TS_MANAGERS);
    for (u64 i = 0; i < count_of(m); i++) storage_changed(at(m, i), geti(o, TS_LOC), geti(o, TS_LEN), geti(o, TS_DELTA));
    base.store64(o + TS_MASK, 0);
    seti(o, TS_LOC, 0);
    seti(o, TS_LEN, 0);
    seti(o, TS_DELTA, 0);
    base.store64(o + TS_PROCESSING, 0);
}
public extern "C" void quasar_NSTextStorage_processEditing(u64 o, u64 cmd) { process(o); }
public extern "C" void quasar_NSTextStorage_beginEditing(u64 o, u64 cmd) { base.store64(o + TS_NEST, base.load64(o + TS_NEST) + 1); }
public extern "C" void quasar_NSTextStorage_endEditing(u64 o, u64 cmd) {
    u64 n = base.load64(o + TS_NEST);
    if (n == 0) fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSTextStorage endEditing]: not balanced by beginEditing");
    base.store64(o + TS_NEST, n - 1);
    if (n == 1) process(o);
}
public extern "C" u64 quasar_NSTextStorage_editedMask(u64 o, u64 cmd) { return base.load64(o + TS_MASK); }
public extern "C" string.Range quasar_NSTextStorage_editedRange(u64 o, u64 cmd) {
    if (base.load64(o + TS_MASK) == 0) return string.Range{.loc = bitcast::<i64>(NOT_FOUND), .len = 0};
    return string.Range{.loc = geti(o, TS_LOC), .len = geti(o, TS_LEN)};
}
public extern "C" i64 quasar_NSTextStorage_changeInLength(u64 o, u64 cmd) { return geti(o, TS_DELTA); }
public extern "C" u64 quasar_NSTextStorage_delegate(u64 o, u64 cmd) { return base.load64(o + TS_DELEGATE); }
public extern "C" void quasar_NSTextStorage_setDelegate(u64 o, u64 cmd, u64 d) { base.store64(o + TS_DELEGATE, d); }
public extern "C" u64 quasar_NSTextStorage_layoutManagers(u64 o, u64 cmd) {
    return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), managers(o));
}
public extern "C" void quasar_NSTextStorage_addLayoutManager(u64 o, u64 cmd, u64 lm) {
    if (lm == 0 || !is_a(lm, 2)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTextStorage addLayoutManager:]: not a layout manager");
    u64 m = managers(o);
    for (u64 i = 0; i < count_of(m); i++) {
        if (at(m, i) == lm) return;
    }
    u64 old = base.load64(lm + LM_STORAGE);
    if (old != 0 && old != o) quasar_NSTextStorage_removeLayoutManager(old, 0, lm);
    u64 x = msg.send1(m, msg.get(msg.ADD_OBJECT), lm);
    base.store64(lm + LM_STORAGE, o);
    invalidate(lm);
}
public extern "C" void quasar_NSTextStorage_removeLayoutManager(u64 o, u64 cmd, u64 lm) {
    u64 m = base.load64(o + TS_MANAGERS);
    for (u64 i = 0; i < count_of(m); i++) {
        if (at(m, i) == lm) {
            base.store64(lm + LM_STORAGE, 0);
            invalidate(lm);
            u64 x = msg.send1(m, sel("removeObjectAtIndex:"), i);
            return;
        }
    }
}
// The mutating methods: Foundation's, then the change recorded.
public extern "C" void quasar_NSTextStorage_replaceCharacters(u64 o, u64 cmd, string.Range r, u64 s) {
    i64 before = slen(o);
    fattr.quasar_NSMutableAttributedString_replaceCharacters(o, cmd, r, s);
    edited(o, EDITED_CHARACTERS | EDITED_ATTRIBUTES, r.loc, r.len, slen(o) - before);
}
public extern "C" void quasar_NSTextStorage_replaceWithAttributed(u64 o, u64 cmd, string.Range r, u64 src) {
    i64 before = slen(o);
    fattr.quasar_NSMutableAttributedString_replaceWithAttributed(o, cmd, r, src);
    edited(o, EDITED_CHARACTERS | EDITED_ATTRIBUTES, r.loc, r.len, slen(o) - before);
}
public extern "C" void quasar_NSTextStorage_insert(u64 o, u64 cmd, u64 src, u64 i) {
    i64 before = slen(o);
    fattr.quasar_NSMutableAttributedString_insert(o, cmd, src, i);
    edited(o, EDITED_CHARACTERS | EDITED_ATTRIBUTES, bitcast::<i64>(i), 0, slen(o) - before);
}
public extern "C" void quasar_NSTextStorage_append(u64 o, u64 cmd, u64 src) {
    i64 before = slen(o);
    fattr.quasar_NSMutableAttributedString_append(o, cmd, src);
    edited(o, EDITED_CHARACTERS | EDITED_ATTRIBUTES, before, 0, slen(o) - before);
}
public extern "C" void quasar_NSTextStorage_delete(u64 o, u64 cmd, string.Range r) {
    i64 before = slen(o);
    fattr.quasar_NSMutableAttributedString_delete(o, cmd, r);
    edited(o, EDITED_CHARACTERS, r.loc, r.len, slen(o) - before);
}
public extern "C" void quasar_NSTextStorage_setAttributedString(u64 o, u64 cmd, u64 src) {
    i64 before = slen(o);
    fattr.quasar_NSMutableAttributedString_setAttributedString(o, cmd, src);
    edited(o, EDITED_CHARACTERS | EDITED_ATTRIBUTES, 0, before, slen(o) - before);
}
public extern "C" void quasar_NSTextStorage_setAttributes(u64 o, u64 cmd, u64 attrs, string.Range r) {
    fattr.quasar_NSMutableAttributedString_setAttributes(o, cmd, attrs, r);
    edited(o, EDITED_ATTRIBUTES, r.loc, r.len, 0);
}
public extern "C" void quasar_NSTextStorage_addAttribute(u64 o, u64 cmd, u64 key, u64 value, string.Range r) {
    fattr.quasar_NSMutableAttributedString_addAttribute(o, cmd, key, value, r);
    edited(o, EDITED_ATTRIBUTES, r.loc, r.len, 0);
}
public extern "C" void quasar_NSTextStorage_addAttributes(u64 o, u64 cmd, u64 attrs, string.Range r) {
    fattr.quasar_NSMutableAttributedString_addAttributes(o, cmd, attrs, r);
    edited(o, EDITED_ATTRIBUTES, r.loc, r.len, 0);
}
public extern "C" void quasar_NSTextStorage_removeAttribute(u64 o, u64 cmd, u64 key, string.Range r) {
    fattr.quasar_NSMutableAttributedString_removeAttribute(o, cmd, key, r);
    edited(o, EDITED_ATTRIBUTES, r.loc, r.len, 0);
}
// font and foregroundColor (Apple: "The font for the text storage", "The
// color for the text"). Quasar's choice where the documentation is
// silent: the getter is the attribute of the first character (nil when
// empty); the setter sets the attribute over the whole text, and nil
// removes it. Text added afterwards takes its own attributes.
u64 whole_attribute(u64 o, u32 k) {
    if (slen(o) == 0) return 0;
    return msg.send3(o, sel("attribute:atIndex:effectiveRange:"), line.key(k), 0, 0);
}
void set_whole_attribute(u64 o, u64 cmd, u32 k, u64 v) {
    string.Range r = string.Range {};
    r.len = slen(o);
    if (r.len == 0) return;
    if (v == 0) quasar_NSTextStorage_removeAttribute(o, cmd, line.key(k), r);
    else quasar_NSTextStorage_addAttribute(o, cmd, line.key(k), v, r);
}
public extern "C" u64 quasar_NSTextStorage_font(u64 o, u64 cmd) { return whole_attribute(o, line.K_FONT); }
public extern "C" void quasar_NSTextStorage_setFont(u64 o, u64 cmd, u64 f) { set_whole_attribute(o, cmd, line.K_FONT, f); }
public extern "C" u64 quasar_NSTextStorage_foregroundColor(u64 o, u64 cmd) { return whole_attribute(o, line.K_NSCOLOR); }
public extern "C" void quasar_NSTextStorage_setForegroundColor(u64 o, u64 cmd, u64 c) { set_whole_attribute(o, cmd, line.K_NSCOLOR, c); }

// ---- NSTextContainer -----------------------------------------------------------------------------
//
// +8 / +16 the size, +24 the line fragment padding, +32 flags (1 the width
// follows the text view, 2 the height), +40 the layout manager, +48 the
// text view (neither retained).
constexpr u64 TC_W = 8;
constexpr u64 TC_H = 16;
constexpr u64 TC_PAD = 24;
constexpr u64 TC_FLAGS = 32;
constexpr u64 TC_LM = 40;
constexpr u64 TC_VIEW = 48;
constexpr u32 CONTAINER_SIZE = 56;
public constexpr u64 TRACKS_WIDTH = 1;
public constexpr u64 TRACKS_HEIGHT = 2;
constexpr f64 BIG = 10000000.0;

public extern "C" u64 quasar_NSTextContainer_initWithSize(u64 c, u64 cmd, geometry.Size z) {
    setf(c, TC_W, z.width);
    setf(c, TC_H, z.height);
    setf(c, TC_PAD, 5.0);
    return c;
}
public extern "C" u64 quasar_NSTextContainer_init(u64 c, u64 cmd) { return quasar_NSTextContainer_initWithSize(c, cmd, geometry.Size{BIG, BIG}); }
void container_changed(u64 c) {
    u64 lm = base.load64(c + TC_LM);
    if (lm != 0) invalidate(lm);
}
public extern "C" geometry.Size quasar_NSTextContainer_size(u64 c, u64 cmd) { return geometry.Size{getf(c, TC_W), getf(c, TC_H)}; }
public extern "C" void quasar_NSTextContainer_setSize(u64 c, u64 cmd, geometry.Size z) {
    if (z.width == getf(c, TC_W) && z.height == getf(c, TC_H)) return;
    setf(c, TC_W, z.width);
    setf(c, TC_H, z.height);
    container_changed(c);
}
public void set_size(u64 c, geometry.Size z) { quasar_NSTextContainer_setSize(c, 0, z); }
public extern "C" f64 quasar_NSTextContainer_padding(u64 c, u64 cmd) { return getf(c, TC_PAD); }
public extern "C" void quasar_NSTextContainer_setPadding(u64 c, u64 cmd, f64 p) {
    setf(c, TC_PAD, p);
    container_changed(c);
}
public extern "C" u8 quasar_NSTextContainer_widthTracks(u64 c, u64 cmd) { return (base.load64(c + TC_FLAGS) & TRACKS_WIDTH) != 0 ? 1 : 0; }
public extern "C" void quasar_NSTextContainer_setWidthTracks(u64 c, u64 cmd, u8 b) {
    u64 f = base.load64(c + TC_FLAGS);
    base.store64(c + TC_FLAGS, b != 0 ? f | TRACKS_WIDTH : f & ~TRACKS_WIDTH);
}
public extern "C" u8 quasar_NSTextContainer_heightTracks(u64 c, u64 cmd) { return (base.load64(c + TC_FLAGS) & TRACKS_HEIGHT) != 0 ? 1 : 0; }
public extern "C" void quasar_NSTextContainer_setHeightTracks(u64 c, u64 cmd, u8 b) {
    u64 f = base.load64(c + TC_FLAGS);
    base.store64(c + TC_FLAGS, b != 0 ? f | TRACKS_HEIGHT : f & ~TRACKS_HEIGHT);
}
public bool tracks(u64 c, u64 which) { return (base.load64(c + TC_FLAGS) & which) != 0; }
public extern "C" u64 quasar_NSTextContainer_layoutManager(u64 c, u64 cmd) { return base.load64(c + TC_LM); }
public extern "C" u64 quasar_NSTextContainer_textView(u64 c, u64 cmd) { return base.load64(c + TC_VIEW); }
public extern "C" void quasar_NSTextContainer_setTextView(u64 c, u64 cmd, u64 v) { base.store64(c + TC_VIEW, v); }
public u64 text_view_of(u64 c) { return c == 0 ? 0 : base.load64(c + TC_VIEW); }
public f64 padding(u64 c) { return getf(c, TC_PAD); }

// ---- NSLayoutManager ------------------------------------------------------------------------------
//
// +8 the text storage (not retained: it retains its managers), +16 the
// containers (an NSMutableArray), +24 the lines (a CFArray of CTLines, or
// 0), +32 the origins and +40 the tops (frame.Set's), +48 the number of
// lines, +56 1 when the layout is valid, +64 the delegate (not retained),
// +72 / +80 the used size, +88 the extra line fragment (x, y, w, h; height
// 0: none), +120 allowsNonContiguousLayout.
constexpr u64 LM_STORAGE = 8;
constexpr u64 LM_CONTAINERS = 16;
constexpr u64 LM_LINES = 24;
constexpr u64 LM_ORIGINS = 32;
constexpr u64 LM_TOPS = 40;
constexpr u64 LM_COUNT = 48;
constexpr u64 LM_VALID = 56;
constexpr u64 LM_DELEGATE = 64;
constexpr u64 LM_USED = 72;
constexpr u64 LM_EXTRA = 88;
constexpr u64 LM_NONCONTIG = 120;
constexpr u32 MANAGER_SIZE = 128;

// The text view module is told when a layout manager's text changed
// (cocoa/textview.nc: the view resizes and redraws).
static u64 VIEW_HOOK = 0;
public void set_view_hook(u64 f) { unsafe { VIEW_HOOK = f; } }

public extern "C" u64 quasar_NSLayoutManager_init(u64 lm, u64 cmd) {
    base.store64(lm + LM_CONTAINERS, new_of(fbase.NSMUTABLEARRAY));
    return lm;
}
void drop_lines(u64 lm) {
    if (base.load64(lm + LM_LINES) != 0) object.release(base.load64(lm + LM_LINES));
    if (base.load64(lm + LM_ORIGINS) != 0) base.mem_free(base.load64(lm + LM_ORIGINS));
    if (base.load64(lm + LM_TOPS) != 0) base.mem_free(base.load64(lm + LM_TOPS));
    base.store64(lm + LM_LINES, 0);
    base.store64(lm + LM_ORIGINS, 0);
    base.store64(lm + LM_TOPS, 0);
    base.store64(lm + LM_COUNT, 0);
}
public extern "C" void quasar_NSLayoutManager_dealloc(u64 lm, u64 cmd) {
    drop_lines(lm);
    u64 cs = base.load64(lm + LM_CONTAINERS);
    for (u64 i = 0; i < count_of(cs); i++) base.store64(at(cs, i) + TC_LM, 0);
    if (cs != 0) fbase.release(cs);
    nsobject.dispose(lm);
}
public u64 storage(u64 lm) { return base.load64(lm + LM_STORAGE); }
public u64 first_container(u64 lm) {
    u64 cs = base.load64(lm + LM_CONTAINERS);
    return count_of(cs) > 0 ? at(cs, 0) : 0;
}
void invalidate(u64 lm) {
    base.store64(lm + LM_VALID, 0);
    u64 f = 0;
    unsafe { f = VIEW_HOOK; }
    u64 c = first_container(lm);
    u64 v = text_view_of(c);
    if (f != 0 && v != 0) {
        u64 x = base.call1(f, v);
    }
}
void storage_changed(u64 lm, i64 loc, i64 len, i64 delta) { invalidate(lm); }
public extern "C" void quasar_NSLayoutManager_processEditing(u64 lm, u64 cmd, u64 ts, u64 mask, string.Range r, i64 delta, string.Range inval) {
    invalidate(lm);
}
public extern "C" u64 quasar_NSLayoutManager_textStorage(u64 lm, u64 cmd) { return storage(lm); }
public extern "C" void quasar_NSLayoutManager_setTextStorage(u64 lm, u64 cmd, u64 ts) {
    base.store64(lm + LM_STORAGE, ts);
    invalidate(lm);
}
public extern "C" void quasar_NSLayoutManager_replaceTextStorage(u64 lm, u64 cmd, u64 ts) {
    u64 old = storage(lm);
    if (old == ts) return;
    if (old == 0) {
        if (ts != 0) quasar_NSTextStorage_addLayoutManager(ts, 0, lm);
        return;
    }
    // All the old storage's managers move.
    u64 all = quasar_NSTextStorage_layoutManagers(old, 0);
    fbase.retain(all);
    for (u64 i = 0; i < count_of(all); i++) {
        u64 m = at(all, i);
        quasar_NSTextStorage_removeLayoutManager(old, 0, m);
        if (ts != 0) quasar_NSTextStorage_addLayoutManager(ts, 0, m);
    }
    fbase.release(all);
}
public extern "C" u64 quasar_NSLayoutManager_textContainers(u64 lm, u64 cmd) {
    return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), base.load64(lm + LM_CONTAINERS));
}
public extern "C" void quasar_NSLayoutManager_insertTextContainer(u64 lm, u64 cmd, u64 c, u64 i) {
    if (c == 0 || !is_a(c, 1)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSLayoutManager insertTextContainer:atIndex:]: not a text container");
    u64 cs = base.load64(lm + LM_CONTAINERS);
    if (i > count_of(cs)) fbase.raise(fbase.RANGE, "-[NSLayoutManager insertTextContainer:atIndex:]: index beyond the containers");
    u64 x = msg.send2(cs, msg.get(msg.INSERT_OBJECT_AT_INDEX), c, i);
    base.store64(c + TC_LM, lm);
    invalidate(lm);
}
public extern "C" void quasar_NSLayoutManager_addTextContainer(u64 lm, u64 cmd, u64 c) {
    quasar_NSLayoutManager_insertTextContainer(lm, 0, c, count_of(base.load64(lm + LM_CONTAINERS)));
}
public extern "C" void quasar_NSLayoutManager_removeTextContainer(u64 lm, u64 cmd, u64 i) {
    u64 cs = base.load64(lm + LM_CONTAINERS);
    if (i >= count_of(cs)) fbase.raise(fbase.RANGE, "-[NSLayoutManager removeTextContainerAtIndex:]: index beyond the containers");
    base.store64(at(cs, i) + TC_LM, 0);
    u64 x = msg.send1(cs, sel("removeObjectAtIndex:"), i);
    invalidate(lm);
}
public extern "C" u64 quasar_NSLayoutManager_delegate(u64 lm, u64 cmd) { return base.load64(lm + LM_DELEGATE); }
public extern "C" void quasar_NSLayoutManager_setDelegate(u64 lm, u64 cmd, u64 d) { base.store64(lm + LM_DELEGATE, d); }
public extern "C" u8 quasar_NSLayoutManager_allowsNonContiguous(u64 lm, u64 cmd) { return base.load64(lm + LM_NONCONTIG) != 0 ? 1 : 0; }
public extern "C" void quasar_NSLayoutManager_setAllowsNonContiguous(u64 lm, u64 cmd, u8 b) { base.store64(lm + LM_NONCONTIG, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSLayoutManager_hasNonContiguous(u64 lm, u64 cmd) { return 0; }
public extern "C" u64 quasar_NSLayoutManager_firstTextView(u64 lm, u64 cmd) { return text_view_of(first_container(lm)); }

// The default line height for a font: ascent + descent + leading.
public f64 line_height(u64 f) {
    if (f == 0) return 0.0;
    return textkit.quasar_NSFont_ascender(f, 0) - textkit.quasar_NSFont_descender(f, 0) + textkit.quasar_NSFont_leading(f, 0);
}
public extern "C" f64 quasar_NSLayoutManager_defaultLineHeight(u64 lm, u64 cmd, u64 f) { return line_height(f); }
// The font at the end of the text (for the extra line fragment).
u64 end_font(u64 ts) {
    i64 n = ts != 0 ? slen(ts) : 0;
    if (n > 0) {
        u64 f = cfattr.quasar_CFAttributedStringGetAttribute(ts, n - 1, line.key(line.K_FONT), 0);
        if (f != 0) return f;
    }
    return textkit.quasar_NSFont_userFontOfSize(0, 0, 12.0);
}
bool ends_paragraph(u64 ts) {
    i64 n = slen(ts);
    if (n == 0) return true;
    u16 c = string.at(msg.send0(ts, sel("string")), n - 1);
    return c == 10 || c == 13 || c == 0x2029;
}
public void ensure(u64 lm) {
    if (base.load64(lm + LM_VALID) != 0) return;
    base.store64(lm + LM_VALID, 1);
    drop_lines(lm);
    setf(lm, LM_USED, 0.0);
    setf(lm, LM_USED + 8, 0.0);
    for (u64 k = 0; k < 4; k++) setf(lm, LM_EXTRA + k * 8, 0.0);
    u64 ts = storage(lm);
    u64 c = first_container(lm);
    if (ts == 0 || c == 0) return;
    f64 pad = getf(c, TC_PAD);
    f64 width = maxf(1.0, getf(c, TC_W) - 2.0 * pad);
    f64 bottom = 0.0;
    if (slen(ts) > 0 && line.text_ready("NSLayoutManager")) {
        frame.Set s = frame.set_lines(ts, 0, 0, width, -1.0);
        base.store64(lm + LM_LINES, s.lines);
        base.store64(lm + LM_ORIGINS, s.origins);
        base.store64(lm + LM_TOPS, s.tops);
        seti(lm, LM_COUNT, s.count);
        if (s.count > 0) bottom = top_of(lm, u64(s.count) - 1) + height_of(lm, u64(s.count) - 1);
        setf(lm, LM_USED, s.width + 2.0 * pad);
    }
    if (ends_paragraph(ts)) {
        f64 h = line_height(end_font(ts));
        setf(lm, LM_EXTRA, 0.0);
        setf(lm, LM_EXTRA + 8, bottom);
        setf(lm, LM_EXTRA + 16, getf(c, TC_W));
        setf(lm, LM_EXTRA + 24, h);
        bottom = bottom + h;
        setf(lm, LM_USED, maxf(getf(lm, LM_USED), 2.0 * pad));
    }
    setf(lm, LM_USED + 8, bottom);
    u64 d = base.load64(lm + LM_DELEGATE);
    if (d != 0 && msg.responds(d, sel("layoutManager:didCompleteLayoutForTextContainer:atEnd:"))) {
        u64 x = msg.send3(d, sel("layoutManager:didCompleteLayoutForTextContainer:atEnd:"), lm, c, 1);
    }
}
public u64 line_count(u64 lm) { return base.load64(lm + LM_COUNT); }
u64 line_at(u64 lm, u64 k) { return array.value(base.load64(lm + LM_LINES), i64(k)); }
f64 top_of(u64 lm, u64 k) { return getf(base.load64(lm + LM_TOPS), k * 16); }
f64 height_of(u64 lm, u64 k) { return getf(base.load64(lm + LM_TOPS), k * 16 + 8); }
f64 origin_x(u64 lm, u64 k) { return getf(base.load64(lm + LM_ORIGINS), k * 16); }
f64 baseline_of(u64 lm, u64 k) { return getf(base.load64(lm + LM_ORIGINS), k * 16 + 8); }
public string.Range line_range(u64 lm, u64 k) { return line.range(line_at(lm, k)); }
public bool has_extra(u64 lm) { return getf(lm, LM_EXTRA + 24) > 0.0; }
public geometry.Rect extra_rect(u64 lm) {
    return rect(getf(lm, LM_EXTRA), getf(lm, LM_EXTRA + 8), getf(lm, LM_EXTRA + 16), getf(lm, LM_EXTRA + 24));
}
f64 pad_of(u64 lm) {
    u64 c = first_container(lm);
    return c != 0 ? getf(c, TC_PAD) : 0.0;
}
f64 container_width(u64 lm) {
    u64 c = first_container(lm);
    return c != 0 ? getf(c, TC_W) : 0.0;
}
// The line holding character i (the last line for the end), or the
// line count when there is none.
public u64 line_of(u64 lm, i64 i) {
    ensure(lm);
    u64 n = line_count(lm);
    for (u64 k = 0; k < n; k++) {
        string.Range r = line_range(lm, k);
        if (i < r.loc + r.len) return k;
    }
    return n == 0 ? 0 : n - 1;
}
// The x of the insertion point before character i on line k
// (container coordinates).
public f64 x_of(u64 lm, u64 k, i64 i) {
    u64 l = line_at(lm, k);
    return pad_of(lm) + origin_x(lm, k) + line.quasar_CTLineGetOffsetForStringIndex(l, i, 0);
}
// The insertion point's rectangle before character i (x, top, 0, height),
// in container coordinates.
public geometry.Rect caret_rect(u64 lm, i64 i) {
    ensure(lm);
    u64 ts = storage(lm);
    i64 n = ts != 0 ? slen(ts) : 0;
    if (i >= n && has_extra(lm)) {
        geometry.Rect e = extra_rect(lm);
        return rect(pad_of(lm), e.origin.y, 0.0, e.size.height);
    }
    if (line_count(lm) == 0) return rect(pad_of(lm), 0.0, 0.0, line_height(end_font(ts)));
    u64 k = line_of(lm, i);
    return rect(x_of(lm, k, i), top_of(lm, k), 0.0, height_of(lm, k));
}
// The line at y (container coordinates): the first above the text, the
// last below it; the line count for the extra fragment.
public u64 line_at_y(u64 lm, f64 y) {
    ensure(lm);
    u64 n = line_count(lm);
    if (has_extra(lm) && y >= getf(lm, LM_EXTRA + 8)) return n;
    for (u64 k = 0; k < n; k++) {
        if (y < top_of(lm, k) + height_of(lm, k)) return k;
    }
    return n == 0 ? 0 : n - 1;
}
// The insertion point nearest p (container coordinates).
public i64 index_at(u64 lm, geometry.Point p) {
    ensure(lm);
    u64 ts = storage(lm);
    i64 n = ts != 0 ? slen(ts) : 0;
    u64 k = line_at_y(lm, p.y);
    if (k >= line_count(lm)) return n;
    u64 l = line_at(lm, k);
    string.Range r = line_range(lm, k);
    i64 i = line.quasar_CTLineGetStringIndexForPosition(l, geometry.Point{p.x - pad_of(lm) - origin_x(lm, k), 0.0});
    // Not after the line's own paragraph separator.
    i64 e = r.loc + r.len;
    if (i >= e && e > r.loc && e <= n) {
        u16 c = string.at(msg.send0(ts, sel("string")), e - 1);
        if (c == 10 || c == 13 || c == 0x2029) i = e - 1;
    }
    return i;
}

// The NSLayoutManager methods over these.
public extern "C" u64 quasar_NSLayoutManager_numberOfGlyphs(u64 lm, u64 cmd) {
    u64 ts = storage(lm);
    return ts == 0 ? 0 : u64(slen(ts));
}
public extern "C" void quasar_NSLayoutManager_ensureLayoutForContainer(u64 lm, u64 cmd, u64 c) { ensure(lm); }
public extern "C" void quasar_NSLayoutManager_ensureLayoutForRange(u64 lm, u64 cmd, string.Range r) { ensure(lm); }
public extern "C" string.Range quasar_NSLayoutManager_glyphRangeForContainer(u64 lm, u64 cmd, u64 c) {
    ensure(lm);
    if (c == 0 || c != first_container(lm)) return string.Range{.loc = 0, .len = 0};
    return string.Range{.loc = 0, .len = bitcast::<i64>(quasar_NSLayoutManager_numberOfGlyphs(lm, 0))};
}
public extern "C" geometry.Rect quasar_NSLayoutManager_usedRect(u64 lm, u64 cmd, u64 c) {
    ensure(lm);
    if (c != first_container(lm)) return rect(0.0, 0.0, 0.0, 0.0);
    return rect(0.0, 0.0, getf(lm, LM_USED), getf(lm, LM_USED + 8));
}
public geometry.Size used_size(u64 lm) {
    ensure(lm);
    return geometry.Size{getf(lm, LM_USED), getf(lm, LM_USED + 8)};
}
public extern "C" geometry.Rect quasar_NSLayoutManager_extraLineFragmentRect(u64 lm, u64 cmd) {
    ensure(lm);
    return extra_rect(lm);
}
public extern "C" geometry.Rect quasar_NSLayoutManager_extraLineFragmentUsedRect(u64 lm, u64 cmd) {
    ensure(lm);
    if (!has_extra(lm)) return rect(0.0, 0.0, 0.0, 0.0);
    return rect(0.0, getf(lm, LM_EXTRA + 8), pad_of(lm) + 1.0, getf(lm, LM_EXTRA + 24));
}
public extern "C" u64 quasar_NSLayoutManager_extraLineFragmentContainer(u64 lm, u64 cmd) {
    ensure(lm);
    return has_extra(lm) ? first_container(lm) : 0;
}
void check_glyph(u64 lm, u64 g, str what) {
    if (g >= quasar_NSLayoutManager_numberOfGlyphs(lm, 0)) fbase.raise(fbase.RANGE, what);
}
public extern "C" geometry.Rect quasar_NSLayoutManager_lineFragmentRect(u64 lm, u64 cmd, u64 g, u64 out) {
    check_glyph(lm, g, "-[NSLayoutManager lineFragmentRectForGlyphAtIndex:effectiveRange:]: glyph index beyond the text");
    u64 k = line_of(lm, bitcast::<i64>(g));
    string.Range r = line_range(lm, k);
    store_range(out, r.loc, r.len);
    return rect(0.0, top_of(lm, k), container_width(lm), height_of(lm, k));
}
f64 line_width(u64 lm, u64 k) {
    f64[3] b = {0.0, 0.0, 0.0};
    line.bounds(line_at(lm, k), &mut b);
    return b[2];
}
public extern "C" geometry.Rect quasar_NSLayoutManager_lineFragmentUsedRect(u64 lm, u64 cmd, u64 g, u64 out) {
    check_glyph(lm, g, "-[NSLayoutManager lineFragmentUsedRectForGlyphAtIndex:effectiveRange:]: glyph index beyond the text");
    u64 k = line_of(lm, bitcast::<i64>(g));
    string.Range r = line_range(lm, k);
    store_range(out, r.loc, r.len);
    return rect(0.0, top_of(lm, k), 2.0 * pad_of(lm) + origin_x(lm, k) + line_width(lm, k), height_of(lm, k));
}
public extern "C" u64 quasar_NSLayoutManager_containerForGlyph(u64 lm, u64 cmd, u64 g, u64 out) {
    check_glyph(lm, g, "-[NSLayoutManager textContainerForGlyphAtIndex:effectiveRange:]: glyph index beyond the text");
    store_range(out, 0, bitcast::<i64>(quasar_NSLayoutManager_numberOfGlyphs(lm, 0)));
    return first_container(lm);
}
// The glyph's location: x from the line fragment's left, y its baseline
// from the fragment's top.
public extern "C" geometry.Point quasar_NSLayoutManager_locationForGlyph(u64 lm, u64 cmd, u64 g) {
    check_glyph(lm, g, "-[NSLayoutManager locationForGlyphAtIndex:]: glyph index beyond the text");
    u64 k = line_of(lm, bitcast::<i64>(g));
    return geometry.Point{x_of(lm, k, bitcast::<i64>(g)), baseline_of(lm, k) - top_of(lm, k)};
}
// The rectangles a range covers, one per line (container coordinates);
// the callback gets each (the selection is drawn from them).
public geometry.Rect range_rect_on(u64 lm, u64 k, i64 a, i64 b) {
    string.Range r = line_range(lm, k);
    i64 s = maxi(a, r.loc);
    i64 e = mini(b, r.loc + r.len);
    f64 x0 = x_of(lm, k, s);
    f64 x1 = e >= r.loc + r.len ? pad_of(lm) + origin_x(lm, k) + line_width(lm, k) : x_of(lm, k, e);
    if (x1 < x0) {
        f64 t = x0;
        x0 = x1;
        x1 = t;
    }
    return rect(x0, top_of(lm, k), x1 - x0, height_of(lm, k));
}
public extern "C" geometry.Rect quasar_NSLayoutManager_boundingRect(u64 lm, u64 cmd, string.Range r, u64 c) {
    ensure(lm);
    geometry.Rect out = rect(0.0, 0.0, 0.0, 0.0);
    if (c != first_container(lm)) return out;
    u64 n = line_count(lm);
    for (u64 k = 0; k < n; k++) {
        string.Range lr = line_range(lm, k);
        if (lr.loc + lr.len <= r.loc && !(r.len == 0 && lr.loc + lr.len == r.loc && k + 1 == n)) continue;
        if (lr.loc >= r.loc + r.len && !(r.len == 0 && lr.loc == r.loc)) break;
        out = union_rect(out, range_rect_on(lm, k, r.loc, r.loc + r.len));
    }
    return out;
}
public extern "C" u64 quasar_NSLayoutManager_glyphIndexForPointFraction(u64 lm, u64 cmd, geometry.Point p, u64 c, u64 frac) {
    ensure(lm);
    u64 n = quasar_NSLayoutManager_numberOfGlyphs(lm, 0);
    if (frac != 0) setf(frac, 0, 0.0);
    if (n == 0 || line_count(lm) == 0) return 0;
    i64 i = index_at(lm, p);
    u64 k = line_at_y(lm, p.y);
    if (k >= line_count(lm)) k = line_count(lm) - 1;
    string.Range r = line_range(lm, k);
    i64 g = i;
    if (g > r.loc && p.x < x_of(lm, k, g)) g = g - 1;
    if (g >= r.loc + r.len) g = r.loc + r.len - 1;
    if (g < r.loc) g = r.loc;
    if (g >= bitcast::<i64>(n)) g = bitcast::<i64>(n) - 1;
    if (frac != 0) {
        f64 x0 = x_of(lm, k, g);
        f64 x1 = x_of(lm, k, g + 1);
        f64 f = x1 > x0 ? (p.x - x0) / (x1 - x0) : 0.0;
        setf(frac, 0, f < 0.0 ? 0.0 : (f > 1.0 ? 1.0 : f));
    }
    return u64(g);
}
public extern "C" u64 quasar_NSLayoutManager_glyphIndexForPoint(u64 lm, u64 cmd, geometry.Point p, u64 c) {
    return quasar_NSLayoutManager_glyphIndexForPointFraction(lm, 0, p, c, 0);
}
public extern "C" u64 quasar_NSLayoutManager_characterIndexForPoint(u64 lm, u64 cmd, geometry.Point p, u64 c, u64 frac) {
    return quasar_NSLayoutManager_glyphIndexForPointFraction(lm, 0, p, c, frac);
}
public extern "C" u64 quasar_NSLayoutManager_identityIndex(u64 lm, u64 cmd, u64 i) { return i; }
public extern "C" string.Range quasar_NSLayoutManager_identityRange(u64 lm, u64 cmd, string.Range r, u64 actual) {
    store_range(actual, r.loc, r.len);
    return r;
}
public extern "C" void quasar_NSLayoutManager_invalidateLayout(u64 lm, u64 cmd, string.Range r, u64 actual) {
    u64 ts = storage(lm);
    store_range(actual, 0, ts == 0 ? 0 : slen(ts));
    invalidate(lm);
}
public extern "C" void quasar_NSLayoutManager_invalidateDisplay(u64 lm, u64 cmd, string.Range r) {
    u64 v = text_view_of(first_container(lm));
    if (v != 0) u64 x = msg.send1(v, sel("setNeedsDisplay:"), 1);
}
// Drawing at p (the container's origin in the current context).
public extern "C" void quasar_NSLayoutManager_drawBackground(u64 lm, u64 cmd, string.Range r, geometry.Point p) {
    ensure(lm);
    u64 cg = textkit.current_cg();
    u64 ts = storage(lm);
    if (cg == 0 || ts == 0) return;
    bool flipped = textkit.current_flipped();
    i64 end = r.loc + r.len;
    i64 i = r.loc;
    u64 key = background_key();
    while (i < end) {
        i64[2] eff = {0, 0};
        u64 c = cfattr.quasar_CFAttributedStringGetAttribute(ts, i, key, u64(addr(&mut eff)));
        i64 e = mini(end, eff[0] + eff[1]);
        if (e <= i) e = i + 1;
        if (c != 0) {
            bitmap.quasar_CGContextSetFillColorWithColor(cg, nscolor.cg_color(c));
            for (u64 k = 0; k < line_count(lm); k++) {
                string.Range lr = line_range(lm, k);
                if (lr.loc + lr.len <= i || lr.loc >= e) continue;
                geometry.Rect q = range_rect_on(lm, k, i, e);
                f64 y = flipped ? p.y + q.origin.y : p.y - q.origin.y - q.size.height;
                bitmap.quasar_CGContextFillRect(cg, rect(p.x + q.origin.x, y, q.size.width, q.size.height));
            }
        }
        i = e;
    }
}
public extern "C" void quasar_NSLayoutManager_drawGlyphs(u64 lm, u64 cmd, string.Range r, geometry.Point p) {
    ensure(lm);
    u64 cg = textkit.current_cg();
    if (cg == 0 || line_count(lm) == 0) return;
    bool flipped = textkit.current_flipped();
    geometry.Affine keep_m = bitmap.quasar_CGContextGetTextMatrix(cg);
    geometry.Point keep_p = bitmap.quasar_CGContextGetTextPosition(cg);
    bitmap.quasar_CGContextSetTextMatrix(cg, geometry.Affine{1.0, 0.0, 0.0, flipped ? -1.0 : 1.0, 0.0, 0.0});
    f64 pad = pad_of(lm);
    for (u64 k = 0; k < line_count(lm); k++) {
        string.Range lr = line_range(lm, k);
        if (lr.loc + lr.len <= r.loc && r.len > 0) continue;
        if (lr.loc >= r.loc + r.len && r.len > 0) break;
        f64 down = baseline_of(lm, k);
        bitmap.quasar_CGContextSetTextPosition(cg, p.x + pad + origin_x(lm, k), flipped ? p.y + down : p.y - down);
        line.draw_line(line_at(lm, k), cg);
    }
    bitmap.quasar_CGContextSetTextMatrix(cg, keep_m);
    bitmap.quasar_CGContextSetTextPosition(cg, keep_p.x, keep_p.y);
}

// ---- exports and installation --------------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES + NSTRINGS;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSTextStorage";
        case 1: return "_OBJC_CLASS_$_NSTextContainer";
        case 2: return "_OBJC_CLASS_$_NSLayoutManager";
        case 3: return "_OBJC_METACLASS_$_NSTextStorage";
        case 4: return "_OBJC_METACLASS_$_NSTextContainer";
        case 5: return "_OBJC_METACLASS_$_NSLayoutManager";
        case 6: return "_NSTextStorageWillProcessEditingNotification";
        case 7: return "_NSTextStorageDidProcessEditingNotification";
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
    u64 root = nsobject.class_object();
    u64 mas = fbase.cls(fbase.NSMUTABLEATTRIBUTEDSTRING);
    u64 ts = fbase.define("NSTextStorage", mas, 0, u32(STORAGE_SIZE));
    u64 tc = fbase.define("NSTextContainer", root, 0, CONTAINER_SIZE);
    u64 lm = fbase.define("NSLayoutManager", root, 0, MANAGER_SIZE);
    unsafe {
        CLS[0] = ts;
        CLS[1] = tc;
        CLS[2] = lm;
    }
    str<'static> range_arg = "{_NSRange=QQ}";
    fbase.im(ts, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTextStorage_dealloc));
    fbase.im(ts, "replaceCharactersInRange:withString:", "v40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSTextStorage_replaceCharacters));
    fbase.im(ts, "replaceCharactersInRange:withAttributedString:", "v40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSTextStorage_replaceWithAttributed));
    fbase.im(ts, "insertAttributedString:atIndex:", "v32@0:8@16Q24", base.fn_addr(quasar_NSTextStorage_insert));
    fbase.im(ts, "appendAttributedString:", "v24@0:8@16", base.fn_addr(quasar_NSTextStorage_append));
    fbase.im(ts, "deleteCharactersInRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSTextStorage_delete));
    fbase.im(ts, "setAttributedString:", "v24@0:8@16", base.fn_addr(quasar_NSTextStorage_setAttributedString));
    fbase.im(ts, "setAttributes:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSTextStorage_setAttributes));
    fbase.im(ts, "addAttribute:value:range:", "v48@0:8@16@24{_NSRange=QQ}32", base.fn_addr(quasar_NSTextStorage_addAttribute));
    fbase.im(ts, "addAttributes:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSTextStorage_addAttributes));
    fbase.im(ts, "removeAttribute:range:", "v40@0:8@16{_NSRange=QQ}24", base.fn_addr(quasar_NSTextStorage_removeAttribute));
    fbase.im(ts, "beginEditing", "v16@0:8", base.fn_addr(quasar_NSTextStorage_beginEditing));
    fbase.im(ts, "endEditing", "v16@0:8", base.fn_addr(quasar_NSTextStorage_endEditing));
    fbase.im(ts, "edited:range:changeInLength:", "v48@0:8Q16{_NSRange=QQ}24q40", base.fn_addr(quasar_NSTextStorage_edited));
    fbase.im(ts, "processEditing", "v16@0:8", base.fn_addr(quasar_NSTextStorage_processEditing));
    fbase.im(ts, "editedMask", "Q16@0:8", base.fn_addr(quasar_NSTextStorage_editedMask));
    fbase.im(ts, "editedRange", "{_NSRange=QQ}16@0:8", base.fn_addr(quasar_NSTextStorage_editedRange));
    fbase.im(ts, "changeInLength", "q16@0:8", base.fn_addr(quasar_NSTextStorage_changeInLength));
    getset(ts, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextStorage_delegate), base.fn_addr(quasar_NSTextStorage_setDelegate));
    getset(ts, "font", "setFont:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextStorage_font), base.fn_addr(quasar_NSTextStorage_setFont));
    getset(ts, "foregroundColor", "setForegroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextStorage_foregroundColor),
           base.fn_addr(quasar_NSTextStorage_setForegroundColor));
    fbase.im(ts, "layoutManagers", "@16@0:8", base.fn_addr(quasar_NSTextStorage_layoutManagers));
    fbase.im(ts, "addLayoutManager:", "v24@0:8@16", base.fn_addr(quasar_NSTextStorage_addLayoutManager));
    fbase.im(ts, "removeLayoutManager:", "v24@0:8@16", base.fn_addr(quasar_NSTextStorage_removeLayoutManager));

    fbase.im(tc, "init", "@16@0:8", base.fn_addr(quasar_NSTextContainer_init));
    fbase.im(tc, "initWithSize:", "@32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSTextContainer_initWithSize));
    fbase.im(tc, "initWithContainerSize:", "@32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSTextContainer_initWithSize));
    getset(tc, "size", "setSize:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSTextContainer_size), base.fn_addr(quasar_NSTextContainer_setSize));
    getset(tc, "containerSize", "setContainerSize:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSTextContainer_size),
           base.fn_addr(quasar_NSTextContainer_setSize));
    getset(tc, "lineFragmentPadding", "setLineFragmentPadding:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSTextContainer_padding),
           base.fn_addr(quasar_NSTextContainer_setPadding));
    getset(tc, "widthTracksTextView", "setWidthTracksTextView:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTextContainer_widthTracks),
           base.fn_addr(quasar_NSTextContainer_setWidthTracks));
    getset(tc, "heightTracksTextView", "setHeightTracksTextView:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTextContainer_heightTracks),
           base.fn_addr(quasar_NSTextContainer_setHeightTracks));
    fbase.im(tc, "layoutManager", "@16@0:8", base.fn_addr(quasar_NSTextContainer_layoutManager));
    getset(tc, "textView", "setTextView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTextContainer_textView), base.fn_addr(quasar_NSTextContainer_setTextView));

    fbase.im(lm, "init", "@16@0:8", base.fn_addr(quasar_NSLayoutManager_init));
    fbase.im(lm, "dealloc", "v16@0:8", base.fn_addr(quasar_NSLayoutManager_dealloc));
    getset(lm, "textStorage", "setTextStorage:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSLayoutManager_textStorage), base.fn_addr(quasar_NSLayoutManager_setTextStorage));
    fbase.im(lm, "replaceTextStorage:", "v24@0:8@16", base.fn_addr(quasar_NSLayoutManager_replaceTextStorage));
    fbase.im(lm, "textContainers", "@16@0:8", base.fn_addr(quasar_NSLayoutManager_textContainers));
    fbase.im(lm, "addTextContainer:", "v24@0:8@16", base.fn_addr(quasar_NSLayoutManager_addTextContainer));
    fbase.im(lm, "insertTextContainer:atIndex:", "v32@0:8@16Q24", base.fn_addr(quasar_NSLayoutManager_insertTextContainer));
    fbase.im(lm, "removeTextContainerAtIndex:", "v24@0:8Q16", base.fn_addr(quasar_NSLayoutManager_removeTextContainer));
    getset(lm, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSLayoutManager_delegate), base.fn_addr(quasar_NSLayoutManager_setDelegate));
    getset(lm, "allowsNonContiguousLayout", "setAllowsNonContiguousLayout:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSLayoutManager_allowsNonContiguous),
           base.fn_addr(quasar_NSLayoutManager_setAllowsNonContiguous));
    fbase.im(lm, "hasNonContiguousLayout", "c16@0:8", base.fn_addr(quasar_NSLayoutManager_hasNonContiguous));
    fbase.im(lm, "firstTextView", "@16@0:8", base.fn_addr(quasar_NSLayoutManager_firstTextView));
    fbase.im(lm, "defaultLineHeightForFont:", "d24@0:8@16", base.fn_addr(quasar_NSLayoutManager_defaultLineHeight));
    fbase.im(lm, "processEditingForTextStorage:edited:range:changeInLength:invalidatedRange:", "v72@0:8@16Q24{_NSRange=QQ}32q48{_NSRange=QQ}56",
             base.fn_addr(quasar_NSLayoutManager_processEditing));
    fbase.im(lm, "numberOfGlyphs", "Q16@0:8", base.fn_addr(quasar_NSLayoutManager_numberOfGlyphs));
    fbase.im(lm, "ensureLayoutForTextContainer:", "v24@0:8@16", base.fn_addr(quasar_NSLayoutManager_ensureLayoutForContainer));
    fbase.im(lm, "ensureLayoutForCharacterRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSLayoutManager_ensureLayoutForRange));
    fbase.im(lm, "ensureLayoutForGlyphRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSLayoutManager_ensureLayoutForRange));
    fbase.im(lm, "glyphRangeForTextContainer:", "{_NSRange=QQ}24@0:8@16", base.fn_addr(quasar_NSLayoutManager_glyphRangeForContainer));
    fbase.im(lm, "usedRectForTextContainer:", "{CGRect={CGPoint=dd}{CGSize=dd}}24@0:8@16", base.fn_addr(quasar_NSLayoutManager_usedRect));
    fbase.im(lm, "extraLineFragmentRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSLayoutManager_extraLineFragmentRect));
    fbase.im(lm, "extraLineFragmentUsedRect", "{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8", base.fn_addr(quasar_NSLayoutManager_extraLineFragmentUsedRect));
    fbase.im(lm, "extraLineFragmentTextContainer", "@16@0:8", base.fn_addr(quasar_NSLayoutManager_extraLineFragmentContainer));
    fbase.im(lm, "lineFragmentRectForGlyphAtIndex:effectiveRange:", "{CGRect={CGPoint=dd}{CGSize=dd}}32@0:8Q16^{_NSRange=QQ}24",
             base.fn_addr(quasar_NSLayoutManager_lineFragmentRect));
    fbase.im(lm, "lineFragmentUsedRectForGlyphAtIndex:effectiveRange:", "{CGRect={CGPoint=dd}{CGSize=dd}}32@0:8Q16^{_NSRange=QQ}24",
             base.fn_addr(quasar_NSLayoutManager_lineFragmentUsedRect));
    fbase.im(lm, "textContainerForGlyphAtIndex:effectiveRange:", "@32@0:8Q16^{_NSRange=QQ}24", base.fn_addr(quasar_NSLayoutManager_containerForGlyph));
    fbase.im(lm, "locationForGlyphAtIndex:", "{CGPoint=dd}24@0:8Q16", base.fn_addr(quasar_NSLayoutManager_locationForGlyph));
    fbase.im(lm, "boundingRectForGlyphRange:inTextContainer:", "{CGRect={CGPoint=dd}{CGSize=dd}}40@0:8{_NSRange=QQ}16@32", base.fn_addr(quasar_NSLayoutManager_boundingRect));
    fbase.im(lm, "glyphIndexForPoint:inTextContainer:", "Q40@0:8{CGPoint=dd}16@32", base.fn_addr(quasar_NSLayoutManager_glyphIndexForPoint));
    fbase.im(lm, "glyphIndexForPoint:inTextContainer:fractionOfDistanceThroughGlyph:", "Q48@0:8{CGPoint=dd}16@32^d40",
             base.fn_addr(quasar_NSLayoutManager_glyphIndexForPointFraction));
    fbase.im(lm, "characterIndexForPoint:inTextContainer:fractionOfDistanceBetweenInsertionPoints:", "Q48@0:8{CGPoint=dd}16@32^d40",
             base.fn_addr(quasar_NSLayoutManager_characterIndexForPoint));
    fbase.im(lm, "characterIndexForGlyphAtIndex:", "Q24@0:8Q16", base.fn_addr(quasar_NSLayoutManager_identityIndex));
    fbase.im(lm, "glyphIndexForCharacterAtIndex:", "Q24@0:8Q16", base.fn_addr(quasar_NSLayoutManager_identityIndex));
    fbase.im(lm, "glyphRangeForCharacterRange:actualCharacterRange:", "{_NSRange=QQ}40@0:8{_NSRange=QQ}16^{_NSRange=QQ}32", base.fn_addr(quasar_NSLayoutManager_identityRange));
    fbase.im(lm, "characterRangeForGlyphRange:actualGlyphRange:", "{_NSRange=QQ}40@0:8{_NSRange=QQ}16^{_NSRange=QQ}32", base.fn_addr(quasar_NSLayoutManager_identityRange));
    fbase.im(lm, "invalidateLayoutForCharacterRange:actualCharacterRange:", "v40@0:8{_NSRange=QQ}16^{_NSRange=QQ}32", base.fn_addr(quasar_NSLayoutManager_invalidateLayout));
    fbase.im(lm, "invalidateDisplayForCharacterRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSLayoutManager_invalidateDisplay));
    fbase.im(lm, "invalidateDisplayForGlyphRange:", "v32@0:8{_NSRange=QQ}16", base.fn_addr(quasar_NSLayoutManager_invalidateDisplay));
    fbase.im(lm, "drawBackgroundForGlyphRange:atPoint:", "v48@0:8{_NSRange=QQ}16{CGPoint=dd}32", base.fn_addr(quasar_NSLayoutManager_drawBackground));
    fbase.im(lm, "drawGlyphsForGlyphRange:atPoint:", "v48@0:8{_NSRange=QQ}16{CGPoint=dd}32", base.fn_addr(quasar_NSLayoutManager_drawGlyphs));
}
