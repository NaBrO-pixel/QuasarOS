@mode(controlled) module emulator.cocoa.nibtables;
// emulator.cocoa.nibtables: scroll views, tables, outlines and text views
// from nibs (APPKIT.md A9c4a, NIBS.md §12).
//
// - NSScrollView: its clip view, scrollers and flags from their own keys
//   (its NSSubviews lists them again); the header clip view and corner
//   view are Quasar's own (A7a); the pan gesture recognizer Interface
//   Builder gives every scroll view is read and not applied.
// - NSClipView, NSScroller keys.
// - NSTableView and NSOutlineView keys, NSTableColumn -initWithCoder: (its
//   NSTableHeaderCell read by the column, its data cell read and not
//   applied: Quasar's tables are view-based, A7a), NSTableHeaderView.
// - NSTextView keys, with its NSTextViewSharedData, NSTextContainer,
//   NSLayoutManager and NSTextStorage read by the text view (which keeps
//   its own text system, A7d): the text, its attributes, the settings.
// - NSCursor -initWithCoder: for the one type the studied nibs decode.
//
// The flag words were learned from the studied nibs (NIBS.md §12); what
// they do not use fails, naming the key or value.

import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibcontrols as nc;
import emulator.cocoa.nibviews as nv;
import emulator.cocoa.scroll;
import emulator.cocoa.table;
import emulator.cocoa.textview;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;

u64 sel(str s) { return fbase.sel(s); }
bool failed(u64 c) { return nibcoder.coder_failed(c); }
bool kind(u64 o, u64 k) { return o != 0 && k != 0 && fbase.kind_of(o, k); }
void set_double(u64 o, str s, f64 v) { msg.send_double(o, sel(s), v); }

// Classes looked up at install (classes.LOCK held): 0 NSScrollView,
// 1 NSClipView, 2 NSScroller, 3 NSTableView, 4 NSOutlineView,
// 5 NSTableColumn, 6 NSTableHeaderView, 7 NSTextView.
static u64[8] KNOWN = {};
u64 known(u32 i) { unsafe { return KNOWN[usize(i)]; } }

// A key whose value must be nil (or, for a table's data source and
// delegate, the string "$null": VLC's keyed archives point there at a
// second "$null" string instead of the format's nil, entry 0).
void must_be_nil(u64 c, str key, bool null_string) {
    u64 v = nv.obj(c, key);
    if (v == 0 || failed(c)) return;
    if (null_string && nv.is_string(v) && nv.text_is(v, "$null")) return;
    u64 m = string.empty_mutable();
    string.append_str(m, key);
    string.append_str(m, " holds an object, which Quasar does not read");
    buf.Buf b = buf.make();
    string.utf8(m, &mut b);
    nv.fail_entry(c, buf.view(&b));
    buf.release(&mut b);
    object.release(m);
}

// ---- scroll views ------------------------------------------------------------------------------

// NSsFlags of a scroll view (NIBS.md §12): 0-1 the border type, 4 a
// vertical scroller, 5 a horizontal one, 9 autohides them, 16
// usesPredominantAxisScrolling (not applied), 11 and 17 in every one.
constexpr u64 SV_KNOWN = 0x30a33;
// NScvFlags: 1 copiesOnScroll NO, 2 drawsBackground.
constexpr u64 CV_KNOWN = 0x6;
// A scroller's NSsFlags: 0 horizontal (Quasar's scrollers take their
// direction from the scroll view), 8 small.
constexpr u64 SC_KNOWN = 0x101;

extern "C" void quasar_nib_pan_recognizer(u64 c, u64 arg) {
    u64 a = nv.obj(c, "NSGestureRecognizer.action");
    if (!nv.is_string(a) || !nv.text_is(a, "_panWithGestureRecognizer:")) {
        nv.fail_entry(c, "a gesture recognizer with an action Quasar does not read");
        return;
    }
    nv.skip(c, "NSGestureRecognizer.target");
    nv.skip(c, "NSGestureRecognizer.delegate");
    nv.skip(c, "NSGestureRecognizer.allowedTouchTypes");
    nv.skip(c, "NSPanGestureRecognizer.buttonMask");
    nv.skip(c, "NSPanGestureRecognizer.numberOfTouchesRequired");
}

// Four big-endian floats: the horizontal and vertical page scroll, then
// line scroll (the .xib's pageScroll and lineScroll); the studied nibs
// give the same value for both directions, which Quasar keeps once.
f32 be_float(u64 p) {
    u32 x = (u32(base.load8(p)) << 24) | (u32(base.load8(p + 1)) << 16) | (u32(base.load8(p + 2)) << 8) | u32(base.load8(p + 3));
    return bitcast::<f32>(x);
}
void scroll_amounts(u64 v, u64 c) {
    u64 d = nv.obj(c, "NSScrollAmts");
    if (d == 0) return;
    if (base.type_of(d) != base.TYPE_DATA || cfdata.length(d) != 16) {
        nv.fail_entry(c, "NSScrollAmts is not four floats");
        return;
    }
    u64 p = cfdata.bytes(d);
    f32 ph = be_float(p);
    f32 pv = be_float(p + 4);
    f32 lh = be_float(p + 8);
    f32 lv = be_float(p + 12);
    if (ph != pv || lh != lv) {
        nv.fail_entry(c, "NSScrollAmts gives different amounts for the two directions");
        return;
    }
    set_double(v, "setPageScroll:", f64(ph));
    set_double(v, "setLineScroll:", f64(lh));
}

extern "C" void quasar_nib_scroll_view_keys(u64 v, u64 c) {
    u64 f = nc.word(c, "NSsFlags", SV_KNOWN, "NSsFlags has bits Quasar does not read");
    if (failed(c)) return;
    u64 cv = nv.obj(c, "NSContentView");
    u64 hs = nv.obj(c, "NSHScroller");
    u64 vs = nv.obj(c, "NSVScroller");
    if (failed(c)) return;
    if (cv != 0 && !kind(cv, known(1))) {
        nv.fail_entry(c, "NSContentView is not a clip view");
        return;
    }
    if ((hs != 0 && !kind(hs, known(2))) || (vs != 0 && !kind(vs, known(2)))) {
        nv.fail_entry(c, "a scroller that is not an NSScroller");
        return;
    }
    if (cv != 0) nc.set_obj(v, "setContentView:", cv);
    if (hs != 0) nc.set_obj(v, "setHorizontalScroller:", hs);
    if (vs != 0) nc.set_obj(v, "setVerticalScroller:", vs);
    nc.set_int(v, "setBorderType:", i64(f & 3));
    nc.set_bool(v, "setHasVerticalScroller:", nc.bit(f, 4));
    nc.set_bool(v, "setHasHorizontalScroller:", nc.bit(f, 5));
    nc.set_bool(v, "setAutohidesScrollers:", nc.bit(f, 9));
    scroll_amounts(v, c);
    // Quasar's scroll views do not magnify: the magnification must be 1
    // (all 27); the limits are read and not applied.
    if (nv.has(c, "NSMagnification") && nv.real(c, "NSMagnification") != 1.0) {
        nv.fail_entry(c, "NSMagnification is not 1 (Quasar's scroll views do not magnify)");
        return;
    }
    nv.skip(c, "NSMaxMagnification");
    nv.skip(c, "NSMinMagnification");
    u64 ge = nibcoder.owned_entry(c, "NSGestureRecognizers");
    if (ge != 0) {
        u64 n = nibcoder.owned_count(c, ge);
        for (u64 i = 0; i < n && !failed(c); i++) {
            bool ok = nibcoder.owned_read(c, nibcoder.owned_element(c, ge, i), "NSPanGestureRecognizer",
                                          base.fn_addr(quasar_nib_pan_recognizer), 0);
        }
    }
    // Quasar's own (A7a): the clip view of a table's header view and the
    // corner beside it.
    nv.skip(c, "NSHeaderClipView");
    nv.skip(c, "NSCornerView");
}

extern "C" void quasar_nib_clip_view_keys(u64 v, u64 c) {
    u64 f = nc.word(c, "NScvFlags", CV_KNOWN, "NScvFlags has bits Quasar does not read");
    if (failed(c)) return;
    nc.set_bool(v, "setDrawsBackground:", nc.bit(f, 2));
    nc.set_bool(v, "setCopiesOnScroll:", !nc.bit(f, 1));
    u64 bg = nv.obj(c, "NSBGColor");
    if (bg != 0) nc.set_obj(v, "setBackgroundColor:", bg);
    u64 d = nv.obj(c, "NSDocView");
    if (failed(c)) return;
    if (d != 0) {
        if (!kind(d, view.view_class())) {
            nv.fail_entry(c, "NSDocView is not a view");
            return;
        }
        nc.set_obj(v, "setDocumentView:", d);
    }
    // The scroll position (Quasar shows a new document from its origin),
    // the document cursor (a text view's, which Quasar's text view shows
    // itself), automatic insets (Quasar has none).
    nv.skip(c, "NSBounds");
    nv.skip(c, "NSCursor");
    nv.skip(c, "NSAutomaticallyAdjustsContentInsets");
}

extern "C" void quasar_nib_scroller_keys(u64 v, u64 c) {
    u64 f = nc.word(c, "NSsFlags", SC_KNOWN, "NSsFlags has bits Quasar does not read");
    if (failed(c)) return;
    nc.set_int(v, "setControlSize:", nc.bit(f, 8) ? 1 : 0);
    if (nv.has(c, "NSCurValue")) set_double(v, "setDoubleValue:", nv.real(c, "NSCurValue"));
    // The scroll view sets its scrollers' target and action itself.
    nv.skip(c, "NSAction");
    nv.skip(c, "NSTarget");
    nv.skip(c, "NSControlAction");
    nv.skip(c, "NSControlTarget");
}

// ---- tables ------------------------------------------------------------------------------------

// NSTvFlags of a table (NIBS.md §12): 23 alternating rows, 26 column
// selection, 27 multiple selection, 28 empty selection (applied); 24
// autosaves columns, 29 a horizontal grid (NSGridStyleMask is applied),
// 30 column resizing, 31 column reordering (Quasar has no setting); 15,
// 21, 22, 25 not shown by the .xib.
constexpr u64 TV_KNOWN = 0xffe08000;

extern "C" void quasar_nib_table_keys(u64 v, u64 c) {
    u64 f = nc.word(c, "NSTvFlags", TV_KNOWN, "NSTvFlags has bits Quasar does not read");
    if (failed(c)) return;
    nc.set_bool(v, "setUsesAlternatingRowBackgroundColors:", nc.bit(f, 23));
    nc.set_bool(v, "setAllowsColumnSelection:", nc.bit(f, 26));
    nc.set_bool(v, "setAllowsMultipleSelection:", nc.bit(f, 27));
    nc.set_bool(v, "setAllowsEmptySelection:", nc.bit(f, 28));
    u64 cols = nv.obj(c, "NSTableColumns");
    if (failed(c)) return;
    if (cols != 0) {
        if (base.type_of(cols) != base.TYPE_ARRAY) {
            nv.fail_entry(c, "NSTableColumns is not an array");
            return;
        }
        for (i64 i = 0; i < array.count(cols); i++) {
            u64 col = array.value(cols, i);
            if (!kind(col, known(5))) {
                nv.fail_entry(c, "NSTableColumns holds an object that is not a table column");
                return;
            }
            nc.set_obj(v, "addTableColumn:", col);
        }
    }
    u64 hv = nv.obj(c, "NSHeaderView");
    if (failed(c)) return;
    if (hv != 0 && !kind(hv, known(6))) {
        nv.fail_entry(c, "NSHeaderView is not a table header view");
        return;
    }
    // A table archived without a header view has none.
    nc.set_obj(v, "setHeaderView:", hv);
    if (nv.has(c, "NSRowHeight")) set_double(v, "setRowHeight:", nv.real(c, "NSRowHeight"));
    if (nv.has(c, "NSIntercellSpacingWidth") || nv.has(c, "NSIntercellSpacingHeight")) {
        msg.send_size(v, sel("setIntercellSpacing:"),
                      geometry.Size{nv.real(c, "NSIntercellSpacingWidth"), nv.real(c, "NSIntercellSpacingHeight")});
    }
    u64 bg = nv.obj(c, "NSBackgroundColor");
    if (bg != 0) nc.set_obj(v, "setBackgroundColor:", bg);
    if (nv.has(c, "NSGridStyleMask")) nc.set_int(v, "setGridStyleMask:", nv.int64(c, "NSGridStyleMask"));
    if (nv.has(c, "NSTableViewSelectionHighlightStyle")) {
        nc.set_int(v, "setSelectionHighlightStyle:", nv.int64(c, "NSTableViewSelectionHighlightStyle"));
    }
    // (A12b) NSTableViewStyle: an NSTableViewStyle, 0 to 4.
    if (nv.has(c, "NSTableViewStyle")) {
        i64 st = nv.int64(c, "NSTableViewStyle");
        if (st < 0 || st > 4) {
            nv.fail_entry(c, "NSTableViewStyle is not an NSTableViewStyle (0 to 4)");
            return;
        }
        nc.set_int(v, "setStyle:", st);
    }
    if (nv.has(c, "NSOutlineViewIndentationPerLevelKey")) {
        set_double(v, "setIndentationPerLevel:", nv.real(c, "NSOutlineViewIndentationPerLevelKey"));
    }
    // Connected by the nib's connections (A9d), not here.
    must_be_nil(c, "NSDataSource", true);
    must_be_nil(c, "NSDelegate", true);
    // The cell views' nibs of a view-based table: identifier to NSNib,
    // registered as registerNib:forIdentifier: does (A9d).
    u64 reuse = nv.obj(c, "NSTableViewArchivedReusableViewsKey");
    if (failed(c)) return;
    if (reuse != 0) {
        u64 keys = msg.send0(reuse, sel("allKeys"));
        if (base.type_of(reuse) != base.TYPE_DICTIONARY || keys == 0) {
            nv.fail_entry(c, "NSTableViewArchivedReusableViewsKey is not a dictionary");
            return;
        }
        u64 nk = msg.send0(keys, sel("count"));
        for (u64 i = 0; i < nk; i++) {
            u64 k = msg.send1(keys, sel("objectAtIndex:"), i);
            u64 nib = msg.send1(reuse, sel("objectForKey:"), k);
            if (!nv.is_string(k) || nib == 0 || !msg.responds(nib, sel("instantiateWithOwner:topLevelObjects:"))) {
                nv.fail_entry(c, "NSTableViewArchivedReusableViewsKey does not map identifiers to nibs");
                return;
            }
            u64 x = msg.send2(v, sel("registerNib:forIdentifier:"), nib, k);
        }
    }
    // Read and not applied (NIBS.md §12).
    nv.skip(c, "NSGridColor");
    nv.skip(c, "NSColumnAutoresizingStyle");
    nv.skip(c, "NSAutosaveName");
    nv.skip(c, "NSAllowsTypeSelect");
    nv.skip(c, "NSCornerView");
    nv.skip(c, "NSDraggingSourceMaskForLocal");
    nv.skip(c, "NSDraggingSourceMaskForNonLocal");
    nv.skip(c, "NSTableViewDraggingDestinationStyle");
    nv.skip(c, "NSTableViewGroupRowStyle");
    nv.skip(c, "NSTableViewRowSizeStyle");
    nv.skip(c, "NSOutineViewStronglyReferencesItems");
    nv.skip(c, "NSOutlineViewAutoresizesOutlineColumnKey");
}

extern "C" void quasar_nib_header_view_keys(u64 v, u64 c) {
    // The table, which sets itself as the header view's table.
    nv.skip(c, "NSTableView");
}

// A column's NSTableHeaderCell: its title (to the column); the cell's
// font, colours and flags are read and not applied (Quasar's header view
// draws the titles itself).
extern "C" void quasar_nib_header_cell(u64 c, u64 col) {
    u64 f1 = nc.word(c, "NSCellFlags", nc.CF1_KNOWN, "NSCellFlags has bits Quasar does not read");
    u64 f2 = nc.word(c, "NSCellFlags2", nc.CF2_KNOWN, "NSCellFlags2 has bits Quasar does not read");
    u64 t = nv.obj(c, "NSContents");
    if (nv.is_string(t)) nc.set_obj(col, "setTitle:", t);
    u64 font = nv.obj(c, "NSSupport");
    u64 fg = nv.obj(c, "NSTextColor");
    u64 bg = nv.obj(c, "NSBackgroundColor");
    nv.skip(c, "NSControlBorderShape");
}
// A cell-based column's NSImageCell: read and not applied.
extern "C" void quasar_nib_column_image_cell(u64 c, u64 col) {
    u64 f1 = nc.word(c, "NSCellFlags", nc.CF1_KNOWN, "NSCellFlags has bits Quasar does not read");
    u64 f2 = nc.word(c, "NSCellFlags2", nc.CF2_KNOWN, "NSCellFlags2 has bits Quasar does not read");
    nv.skip(c, "NSAlign");
    nv.skip(c, "NSScale");
    nv.skip(c, "NSStyle");
    nv.skip(c, "NSAnimates");
}

public extern "C" u64 quasar_NSTableColumn_initWithCoder(u64 t, u64 cmd, u64 c) {
    u64 ident = nv.obj(c, "NSIdentifier");
    u64 x = table.quasar_NSTableColumn_initWithIdentifier(t, 0, ident);
    if (nv.has(c, "NSMinWidth")) set_double(t, "setMinWidth:", nv.real(c, "NSMinWidth"));
    if (nv.has(c, "NSMaxWidth")) set_double(t, "setMaxWidth:", nv.real(c, "NSMaxWidth"));
    if (nv.has(c, "NSWidth")) set_double(t, "setWidth:", nv.real(c, "NSWidth"));
    if (nv.has(c, "NSResizingMask")) nc.set_int(t, "setResizingMask:", nv.int64(c, "NSResizingMask"));
    nc.set_bool(t, "setEditable:", nv.boolean(c, "NSIsEditable"));
    u64 he = nibcoder.owned_entry(c, "NSHeaderCell");
    if (he != 0) {
        bool ok = nibcoder.owned_read(c, he, "NSTableHeaderCell", base.fn_addr(quasar_nib_header_cell), t);
    }
    // The data cell of a cell-based table: Quasar's tables are view-based
    // (A7a), so it is read and not applied.
    u64 de = nibcoder.owned_entry(c, "NSDataCell");
    if (de != 0 && nibcoder.owned_is(c, de, "NSImageCell")) {
        bool ok = nibcoder.owned_read(c, de, "NSImageCell", base.fn_addr(quasar_nib_column_image_cell), t);
    } else if (de != 0) {
        u64 cell = nv.obj(c, "NSDataCell");
        if (cell != 0 && !failed(c) && !kind(cell, nc.cell_class())) {
            nv.fail_entry(c, "NSDataCell is not a cell");
            return t;
        }
    }
    // The table, which adds the column; the deprecated resizable flag
    // (NSResizingMask gives it).
    nv.skip(c, "NSTableView");
    nv.skip(c, "NSIsResizeable");
    return t;
}

// ---- text views --------------------------------------------------------------------------------

// NSTVFlags (1, 2, 7 in every text view; 6 where the .xib says
// editable="NO", which NSFlags gives): read and not applied.
constexpr u64 TVF_KNOWN = 0xc6;
// NSTextViewSharedData NSFlags: 0 selectable, 1 editable, 8 draws its
// background (applied); 5-6 usesFontPanel and usesRuler (Quasar has no
// font panel or ruler), the rest not shown by the five paired text views;
// 14 and 18 (R4c) only in Platypus's ScriptExec, whose text views alone
// say linkDetection and allowsDocumentBackgroundColorChange (NIBS.md).
constexpr u64 SD_KNOWN = 0x7066be7;
// NSTCFlags: 0 widthTracksTextView (Quasar's text view's container does).
constexpr u64 TC_KNOWN = 0x1;
// NSLMFlags: 7 allowsNonContiguousLayout (not applied); 1, 2, 5, 6 in
// every layout manager.
constexpr u64 LM_KNOWN = 0xe6;

extern "C" void quasar_nib_text_shared(u64 c, u64 v) {
    u64 f = nc.word(c, "NSFlags", SD_KNOWN, "NSFlags has bits Quasar does not read");
    if (failed(c)) return;
    nc.set_bool(v, "setSelectable:", nc.bit(f, 0));
    nc.set_bool(v, "setEditable:", nc.bit(f, 1));
    nc.set_bool(v, "setDrawsBackground:", nc.bit(f, 8));
    u64 bg = nv.obj(c, "NSBackgroundColor");
    if (bg != 0) nc.set_obj(v, "setBackgroundColor:", bg);
    u64 ip = nv.obj(c, "NSInsertionColor");
    if (ip != 0) nc.set_obj(v, "setInsertionPointColor:", ip);
    // Decoded (their cursors and colours are checked) and not applied:
    // Quasar's text view has no link or selection attributes of its own.
    u64 la = nv.obj(c, "NSLinkAttributes");
    u64 sa = nv.obj(c, "NSSelectedAttributes");
    must_be_nil(c, "NSDefaultParagraphStyle", false);
    must_be_nil(c, "NSMarkedAttributes", false);
    must_be_nil(c, "NSTextFinder", false);
    must_be_nil(c, "NSTextHighlightAttributes", false);
    nv.skip(c, "NSMoreFlags");
    nv.skip(c, "NSAutomaticTextCompletionDisabled");
    nv.skip(c, "NSPreferredTextFinderStyle");
    nv.skip(c, "NSTextCheckingTypes");
    nv.skip(c, "NSWritingToolsFlags");
}
extern "C" void quasar_nibtables_stub_range(u64 o, u64 s, u64 a, u64 loc, u64 len) {}
extern "C" void quasar_nib_text_storage(u64 c, u64 v) {
    u64 s = nv.obj(c, "NSString");
    u64 attrs = nv.obj(c, "NSAttributes");
    must_be_nil(c, "NSDelegate", false);
    if (failed(c)) return;
    if (s != 0) {
        if (!nv.is_string(s)) {
            nv.fail_entry(c, "NSString is not a string");
            return;
        }
        nc.set_obj(v, "setString:", s);
    }
    if (attrs != 0) {
        if (base.type_of(attrs) != base.TYPE_DICTIONARY) {
            nv.fail_entry(c, "NSAttributes is not a dictionary");
            return;
        }
        u64 ts = msg.send0(v, sel("textStorage"));
        u64 n = s != 0 ? u64(string.length(s)) : 0;
        @callconv(c) void fn(u64, u64, u64, u64, u64) f = quasar_nibtables_stub_range;
        u64 sl = sel("setAttributes:range:");
        unsafe {
            *ptr_from_addr::<u64>(addr(&mut f)) = dispatch.imp_for(ts, sl);
            f(ts, sl, attrs, 0, n);
        }
    }
}
extern "C" void quasar_nib_layout_manager(u64 c, u64 v) {
    u64 f = nc.word(c, "NSLMFlags", LM_KNOWN, "NSLMFlags has bits Quasar does not read");
    must_be_nil(c, "NSDelegate", false);
    // The containers: the text view's, which reads them.
    nv.skip(c, "NSTextContainers");
    u64 te = nibcoder.owned_entry(c, "NSTextStorage");
    if (te != 0) bool ok = nibcoder.owned_read(c, te, "NSTextStorage", base.fn_addr(quasar_nib_text_storage), v);
}
extern "C" void quasar_nib_text_container(u64 c, u64 v) {
    u64 f = nc.word(c, "NSTCFlags", TC_KNOWN, "NSTCFlags has bits Quasar does not read");
    if (failed(c)) return;
    if (!nc.bit(f, 0)) {
        nv.fail_entry(c, "a text container that does not track its text view's width");
        return;
    }
    // The width follows the text view; the text view itself.
    nv.skip(c, "NSWidth");
    nv.skip(c, "NSMinWidth");
    nv.skip(c, "NSTextView");
    must_be_nil(c, "NSTextLayoutManager", false);
    u64 le = nibcoder.owned_entry(c, "NSLayoutManager");
    if (le != 0) bool ok = nibcoder.owned_read(c, le, "NSLayoutManager", base.fn_addr(quasar_nib_layout_manager), v);
}

extern "C" void quasar_nib_text_view_keys(u64 v, u64 c) {
    u64 f = nc.word(c, "NSTVFlags", TVF_KNOWN, "NSTVFlags has bits Quasar does not read");
    if (failed(c)) return;
    u64 se = nibcoder.owned_entry(c, "NSSharedData");
    if (se != 0) bool ok = nibcoder.owned_read(c, se, "NSTextViewSharedData", base.fn_addr(quasar_nib_text_shared), v);
    if (failed(c)) return;
    u64 ce = nibcoder.owned_entry(c, "NSTextContainer");
    if (ce != 0) bool ok2 = nibcoder.owned_read(c, ce, "NSTextContainer", base.fn_addr(quasar_nib_text_container), v);
    if (failed(c)) return;
    u64 col = nv.obj(c, "NSTextViewTextColor");
    if (col != 0) nc.set_obj(v, "setTextColor:", col);
    if (nv.has(c, "NSMaxSize")) msg.send_size(v, sel("setMaxSize:"), nv.size(c, "NSMaxSize"));
    // The archive's own spelling.
    if (nv.has(c, "NSMinize")) msg.send_size(v, sel("setMinSize:"), nv.size(c, "NSMinize"));
    must_be_nil(c, "NSDelegate", false);
}

// ---- cursors -------------------------------------------------------------------------------------

// NSCursorType 13 is in every studied link-attributes dictionary, whose
// documented default cursor is the pointing hand; other types are not
// guessed. The hot spot is the system cursor's own.
public extern "C" u64 quasar_NSCursor_initWithCoder(u64 o, u64 cmd, u64 c) {
    i64 t = nv.int64(c, "NSCursorType");
    nv.skip(c, "NSHotSpot");
    if (t != 13) {
        nv.fail_entry(c, "NSCursorType gives a cursor Quasar does not read");
        fbase.release(o);
        return 0;
    }
    u64 r = window.system_cursor(2);
    fbase.retain(r);
    fbase.release(o);
    return r;
}

public void install() {
    unsafe {
        KNOWN[0] = classes.find_class("NSScrollView");
        KNOWN[1] = classes.find_class("NSClipView");
        KNOWN[2] = classes.find_class("NSScroller");
        KNOWN[3] = classes.find_class("NSTableView");
        KNOWN[4] = classes.find_class("NSOutlineView");
        KNOWN[5] = classes.find_class("NSTableColumn");
        KNOWN[6] = classes.find_class("NSTableHeaderView");
        KNOWN[7] = classes.find_class("NSTextView");
    }
    nv.register_view(known(0), base.fn_addr(scroll.quasar_NSScrollView_initWithFrame), base.fn_addr(quasar_nib_scroll_view_keys));
    nv.register_view(known(1), base.fn_addr(scroll.quasar_NSClipView_initWithFrame), base.fn_addr(quasar_nib_clip_view_keys));
    nv.register_view(known(2), base.fn_addr(scroll.quasar_NSScroller_initWithFrame), base.fn_addr(quasar_nib_scroller_keys));
    nv.register_view(known(3), base.fn_addr(table.quasar_NSTableView_initWithFrame), base.fn_addr(quasar_nib_table_keys));
    nv.register_view(known(4), base.fn_addr(table.quasar_NSOutlineView_initWithFrame), 0);
    nv.register_view(known(6), 0, base.fn_addr(quasar_nib_header_view_keys));
    nv.register_view(known(7), base.fn_addr(textview.quasar_NSText_initWithFrame), base.fn_addr(quasar_nib_text_view_keys));
    nv.own_subviews(known(0));
    fbase.im(known(5), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSTableColumn_initWithCoder));
    fbase.im(window.cursor_class(), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSCursor_initWithCoder));
    nibcoder.owned_class_name("NSTableHeaderCell");
    nibcoder.owned_class_name("NSTextViewSharedData");
    nibcoder.owned_class_name("NSTextContainer");
    nibcoder.owned_class_name("NSLayoutManager");
    nibcoder.owned_class_name("NSTextStorage");
    nibcoder.owned_class_name("NSPanGestureRecognizer");
    nibcoder.owned_class_name("_NSCornerView");
}
