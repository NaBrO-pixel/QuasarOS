// emulator.cocoa.table: NSTableView (view-based), NSTableColumn,
// NSTableHeaderView, NSTableRowView, NSTableCellView and NSOutlineView
// (docs/FRAMEWORKS.md §7f, docs/APPKIT.md A7), from AppKit's
// documentation.
//
// A table shows numberOfRowsInTableView: rows (asked again by reloadData
// and noteNumberOfRowsChanged) in its columns. It is flipped; row r spans
// rectOfRow: (rowHeight plus the intercell spacing's height, or the
// delegate's tableView:heightOfRow:), column c rectOfColumn: (its width
// plus the spacing's width). Only the rows in the visible rectangle have
// views: each visible row is an NSTableRowView (the delegate's
// tableView:rowViewForRow: or a new one) holding a view per column, the
// delegate's tableView:viewForTableColumn:row: (which can reuse views
// through makeViewWithIdentifier:owner:: views of rows that scrolled out
// are kept for reuse by identifier) or, without that method, an
// NSTableCellView with a label for the data source's
// tableView:objectValueForTableColumn:row:. A cell view's objectValue is
// set from that method when the data source has it. The rows are laid out
// again when the table scrolls, is resized or reloaded
// (tableView:didAddRowView:forRow: and tableView:didRemoveRowView:forRow:
// are sent). The table fills its clip view.
//
// Selection: selectedRowIndexes, selectedRow, numberOfSelectedRows,
// isRowSelected:, selectRowIndexes:byExtendingSelection:, deselectRow:,
// deselectAll:, selectAll:, allowsMultipleSelection (NO by default) and
// allowsEmptySelection (YES). A click selects the row (Shift extends
// from the anchor, Command toggles; with multiple selection a drag
// extends), asking the delegate's selectionShouldChangeInTableView: and
// tableView:shouldSelectRow:; a click below the last row deselects. The
// arrow keys move the selection (Shift extends), Home and End go to the
// ends, Command-A selects all. Each change sends the delegate
// tableViewSelectionDidChange: and posts
// NSTableViewSelectionDidChangeNotification (programmatic changes too).
// clickedRow and clickedColumn are the click's; the action is sent on a
// click and doubleAction on a double click. The selected rows' row views
// are selected, drawn in the accent colour while the table is first
// responder of the key window, else in the unemphasized colour.
//
// The header view (NSTableHeaderView, 28 points, shown above the clip
// view of an enclosing scroll view) draws the columns' titles and the
// sort indicator; a click on a column with a sortDescriptorPrototype makes
// it the first sort descriptor (a second click reverses it) and sends the
// data source tableView:sortDescriptorsDidChange: with the old ones;
// tableView:didClickTableColumn: is sent to the delegate.
//
// NSOutlineView: rows are the expanded tree of the data source's
// outlineView:numberOfChildrenOfItem:, outlineView:child:ofItem:,
// outlineView:isItemExpandable: (nil is the root); views from
// outlineView:viewForTableColumn:item: and values from
// outlineView:objectValueForTableColumn:byItem:. The outline column's
// views are indented by indentationPerLevel (16) per level after a
// disclosure triangle. expandItem:, expandItem:expandChildren:,
// collapseItem:, collapseItem:collapseChildren:, isItemExpanded:,
// isExpandable:, itemAtRow:, rowForItem:, levelForRow:, levelForItem:,
// parentForItem:, reloadItem:; a click on the triangle, and the right
// and left arrow keys, expand and collapse (left on a collapsed row moves
// to its parent). outlineView:shouldExpandItem: and
// outlineView:shouldCollapseItem: are asked; the ItemWill/DidExpand and
// ItemWill/DidCollapse notifications are posted (userInfo NSObject:
// the item) and their delegate methods sent; selection changes post
// NSOutlineViewSelectionDidChangeNotification and send
// outlineViewSelectionDidChange:. Items are compared by identity.
//
// Not done (planned or left out): cell-based tables (NSCell drawing),
// column resizing and reordering by dragging, column autoresizing styles,
// editing in place, type-select, drag and drop (A8), floating group rows,
// row actions, animations (insertRowsAtIndexes:withAnimation: reloads),
// source list styling, the corner view. Cell views from nibs
// (registerNib:forIdentifier:): A9d.
@mode(controlled) module emulator.cocoa.table;
import emulator.cocoa.application;
import emulator.cocoa.bindings;
import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.fields;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.scroll;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.core.log;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

// 0 NSTableColumn, 1 NSTableCellView, 2 NSTableRowView,
// 3 NSTableHeaderView, 4 NSTableView, 5 NSOutlineView.
constexpr u32 NCLASSES = 6;
static u64[6] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }

u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
i64 geti(u64 o, u64 off) { return bitcast::<i64>(base.load64(o + off)); }
void seti(u64 o, u64 off, i64 v) { base.store64(o + off, bitcast::<u64>(v)); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
f64 maxf(f64 a, f64 b) { return a > b ? a : b; }
f64 minf(f64 a, f64 b) { return a < b ? a : b; }
bool is_a(u64 o, u32 k) { return o != 0 && cls(k) != 0 && fbase.kind_of(o, cls(k)); }
void swap_retained(u64 o, u64 off, u64 v) {
    u64 old = base.load64(o + off);
    if (old == v) return;
    if (v != 0) fbase.retain(v);
    base.store64(o + off, v);
    if (old != 0) fbase.release(old);
}
u64 new_of(u32 k) { return msg.send0(msg.send0(fbase.cls(k), msg.get(msg.ALLOC)), msg.get(msg.INIT)); }
u64 count_of(u64 a) { return a == 0 ? 0 : msg.send0(a, msg.get(msg.COUNT)); }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }
constexpr u64 NOT_FOUND = 0x7fffffffffffffff;

// ---- strings -----------------------------------------------------------------------------------

constexpr u32 NSTRINGS = 7;
str<'static> string_value_of(u32 i) {
    switch (i) {
        case 0: return "NSTableViewSelectionDidChangeNotification";
        case 1: return "NSOutlineViewSelectionDidChangeNotification";
        case 2: return "NSOutlineViewItemWillExpandNotification";
        case 3: return "NSOutlineViewItemDidExpandNotification";
        case 4: return "NSOutlineViewItemWillCollapseNotification";
        case 5: return "NSOutlineViewItemDidCollapseNotification";
        default: return "NSObject";
    }
}
static u64[7] STRINGS = {};
static u64[7] CELLS = {};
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

// ---- NSTableColumn ------------------------------------------------------------------------------
//
// +8 identifier, +16 title (each retained), +24 width, +32 minWidth,
// +40 maxWidth, +48 1 when hidden, +56 the table (not retained), +64 the
// sort descriptor prototype (retained), +72 1 when not editable, +80 the
// resizing mask, +88 the header tool tip (retained).
constexpr u64 K_ID = 8;
constexpr u64 K_TITLE = 16;
constexpr u64 K_WIDTH = 24;
constexpr u64 K_MIN = 32;
constexpr u64 K_MAX = 40;
constexpr u64 K_HIDDEN = 48;
constexpr u64 K_TABLE = 56;
constexpr u64 K_SORT = 64;
constexpr u64 K_NOT_EDITABLE = 72;
constexpr u64 K_RESIZING = 80;
constexpr u64 K_TIP = 88;
constexpr u32 COLUMN_SIZE = 96;

u64 empty() { return string.from_str(""); }
public extern "C" u64 quasar_NSTableColumn_initWithIdentifier(u64 c, u64 cmd, u64 ident) {
    u64 i = ident != 0 ? string.quasar_CFStringCreateCopy(0, ident) : empty();
    base.store64(c + K_ID, i);
    base.store64(c + K_TITLE, empty());
    setf(c, K_WIDTH, 100.0);
    setf(c, K_MIN, 10.0);
    setf(c, K_MAX, 1000000.0);
    base.store64(c + K_RESIZING, 3);
    return c;
}
public extern "C" u64 quasar_NSTableColumn_init(u64 c, u64 cmd) { return quasar_NSTableColumn_initWithIdentifier(c, cmd, 0); }
public extern "C" void quasar_NSTableColumn_dealloc(u64 c, u64 cmd) {
    swap_retained(c, K_ID, 0);
    swap_retained(c, K_TITLE, 0);
    swap_retained(c, K_SORT, 0);
    swap_retained(c, K_TIP, 0);
    nsobject.dispose(c);
}
void column_changed(u64 c) {
    u64 t = base.load64(c + K_TABLE);
    if (t != 0) retile(t);
}
public extern "C" u64 quasar_NSTableColumn_identifier(u64 c, u64 cmd) { return base.load64(c + K_ID); }
public extern "C" void quasar_NSTableColumn_setIdentifier(u64 c, u64 cmd, u64 s) {
    u64 n = s != 0 ? string.quasar_CFStringCreateCopy(0, s) : empty();
    swap_retained(c, K_ID, n);
    object.release(n);
}
public extern "C" u64 quasar_NSTableColumn_title(u64 c, u64 cmd) { return base.load64(c + K_TITLE); }
public extern "C" void quasar_NSTableColumn_setTitle(u64 c, u64 cmd, u64 s) {
    u64 n = s != 0 ? string.quasar_CFStringCreateCopy(0, s) : empty();
    swap_retained(c, K_TITLE, n);
    object.release(n);
    header_changed(base.load64(c + K_TABLE));
}
public extern "C" f64 quasar_NSTableColumn_width(u64 c, u64 cmd) { return getf(c, K_WIDTH); }
public extern "C" void quasar_NSTableColumn_setWidth(u64 c, u64 cmd, f64 w) {
    f64 v = maxf(getf(c, K_MIN), minf(getf(c, K_MAX), w));
    if (v == getf(c, K_WIDTH)) return;
    setf(c, K_WIDTH, v);
    column_changed(c);
}
public extern "C" f64 quasar_NSTableColumn_minWidth(u64 c, u64 cmd) { return getf(c, K_MIN); }
public extern "C" void quasar_NSTableColumn_setMinWidth(u64 c, u64 cmd, f64 w) {
    setf(c, K_MIN, w);
    if (getf(c, K_WIDTH) < w) quasar_NSTableColumn_setWidth(c, 0, w);
}
public extern "C" f64 quasar_NSTableColumn_maxWidth(u64 c, u64 cmd) { return getf(c, K_MAX); }
public extern "C" void quasar_NSTableColumn_setMaxWidth(u64 c, u64 cmd, f64 w) {
    setf(c, K_MAX, w);
    if (getf(c, K_WIDTH) > w) quasar_NSTableColumn_setWidth(c, 0, w);
}
public extern "C" u8 quasar_NSTableColumn_isHidden(u64 c, u64 cmd) { return base.load64(c + K_HIDDEN) != 0 ? 1 : 0; }
public extern "C" void quasar_NSTableColumn_setHidden(u64 c, u64 cmd, u8 b) {
    base.store64(c + K_HIDDEN, b != 0 ? 1 : 0);
    column_changed(c);
}
public extern "C" u64 quasar_NSTableColumn_tableView(u64 c, u64 cmd) { return base.load64(c + K_TABLE); }
public extern "C" void quasar_NSTableColumn_setTableView(u64 c, u64 cmd, u64 t) { base.store64(c + K_TABLE, t); }
public extern "C" u64 quasar_NSTableColumn_sortPrototype(u64 c, u64 cmd) { return base.load64(c + K_SORT); }
public extern "C" void quasar_NSTableColumn_setSortPrototype(u64 c, u64 cmd, u64 d) { swap_retained(c, K_SORT, d); }
public extern "C" u8 quasar_NSTableColumn_isEditable(u64 c, u64 cmd) { return base.load64(c + K_NOT_EDITABLE) == 0 ? 1 : 0; }
public extern "C" void quasar_NSTableColumn_setEditable(u64 c, u64 cmd, u8 b) { base.store64(c + K_NOT_EDITABLE, b != 0 ? 0 : 1); }
public extern "C" u64 quasar_NSTableColumn_resizingMask(u64 c, u64 cmd) { return base.load64(c + K_RESIZING); }
public extern "C" void quasar_NSTableColumn_setResizingMask(u64 c, u64 cmd, u64 m) { base.store64(c + K_RESIZING, m); }
public extern "C" u64 quasar_NSTableColumn_headerToolTip(u64 c, u64 cmd) { return base.load64(c + K_TIP); }
public extern "C" void quasar_NSTableColumn_setHeaderToolTip(u64 c, u64 cmd, u64 s) { swap_retained(c, K_TIP, s); }
bool col_hidden(u64 c) { return base.load64(c + K_HIDDEN) != 0; }

// ---- NSTableCellView ---------------------------------------------------------------------------
//
// After NSView: +0 objectValue, +8 textField, +16 imageView (each
// retained), +24 the background style.
constexpr u64 C_OBJ = 240;
constexpr u64 C_TEXT = 248;
constexpr u64 C_IMAGE = 256;
constexpr u64 C_STYLE = 264;
constexpr u32 CELL_VIEW_SIZE = 272;
public extern "C" void quasar_NSTableCellView_dealloc(u64 v, u64 cmd) {
    swap_retained(v, C_OBJ, 0);
    swap_retained(v, C_TEXT, 0);
    swap_retained(v, C_IMAGE, 0);
    view.quasar_NSView_dealloc(v, cmd);
}
public extern "C" u64 quasar_NSTableCellView_objectValue(u64 v, u64 cmd) { return base.load64(v + C_OBJ); }
public extern "C" void quasar_NSTableCellView_setObjectValue(u64 v, u64 cmd, u64 o) { swap_retained(v, C_OBJ, o); }
public extern "C" u64 quasar_NSTableCellView_textField(u64 v, u64 cmd) { return base.load64(v + C_TEXT); }
public extern "C" void quasar_NSTableCellView_setTextField(u64 v, u64 cmd, u64 o) { swap_retained(v, C_TEXT, o); }
public extern "C" u64 quasar_NSTableCellView_imageView(u64 v, u64 cmd) { return base.load64(v + C_IMAGE); }
public extern "C" void quasar_NSTableCellView_setImageView(u64 v, u64 cmd, u64 o) { swap_retained(v, C_IMAGE, o); }
public extern "C" i64 quasar_NSTableCellView_backgroundStyle(u64 v, u64 cmd) { return geti(v, C_STYLE); }
public extern "C" void quasar_NSTableCellView_setBackgroundStyle(u64 v, u64 cmd, i64 s) { seti(v, C_STYLE, s); }

// ---- NSTableRowView ----------------------------------------------------------------------------
//
// After NSView: +0 1 when selected, +8 1 when emphasized, +16 the row,
// +24 the background colour (retained), +32 the selection highlight style
// (0 regular, -1 none), +40 the outline level + 1 (0: not an outline
// row), +48 1 when expandable, +56 1 when expanded.
constexpr u64 R_SELECTED = 240;
constexpr u64 R_EMPHASIZED = 248;
constexpr u64 R_ROW = 256;
constexpr u64 R_BG = 264;
constexpr u64 R_STYLE = 272;
constexpr u64 R_LEVEL = 280;
constexpr u64 R_EXPANDABLE = 288;
constexpr u64 R_EXPANDED = 296;
constexpr u32 ROW_VIEW_SIZE = 304;
public extern "C" void quasar_NSTableRowView_dealloc(u64 v, u64 cmd) {
    swap_retained(v, R_BG, 0);
    view.quasar_NSView_dealloc(v, cmd);
}
public extern "C" u8 quasar_NSTableRowView_isSelected(u64 v, u64 cmd) { return base.load64(v + R_SELECTED) != 0 ? 1 : 0; }
public extern "C" void quasar_NSTableRowView_setSelected(u64 v, u64 cmd, u8 b) {
    if ((base.load64(v + R_SELECTED) != 0) == (b != 0)) return;
    base.store64(v + R_SELECTED, b != 0 ? 1 : 0);
    view.quasar_NSView_setNeedsDisplay(v, 0, 1);
}
public extern "C" u8 quasar_NSTableRowView_isEmphasized(u64 v, u64 cmd) { return base.load64(v + R_EMPHASIZED) != 0 ? 1 : 0; }
public extern "C" void quasar_NSTableRowView_setEmphasized(u64 v, u64 cmd, u8 b) {
    if ((base.load64(v + R_EMPHASIZED) != 0) == (b != 0)) return;
    base.store64(v + R_EMPHASIZED, b != 0 ? 1 : 0);
    view.quasar_NSView_setNeedsDisplay(v, 0, 1);
}
public extern "C" u64 quasar_NSTableRowView_backgroundColor(u64 v, u64 cmd) { return base.load64(v + R_BG); }
public extern "C" void quasar_NSTableRowView_setBackgroundColor(u64 v, u64 cmd, u64 c) {
    swap_retained(v, R_BG, c);
    view.quasar_NSView_setNeedsDisplay(v, 0, 1);
}
public extern "C" i64 quasar_NSTableRowView_selectionHighlightStyle(u64 v, u64 cmd) { return geti(v, R_STYLE); }
public extern "C" void quasar_NSTableRowView_setSelectionHighlightStyle(u64 v, u64 cmd, i64 s) { seti(v, R_STYLE, s); }
public extern "C" u8 quasar_NSTableRowView_isFlipped(u64 v, u64 cmd) { return 1; }
public extern "C" void quasar_NSTableRowView_drawBackgroundInRect(u64 v, u64 cmd, geometry.Rect r) {
    u64 c = base.load64(v + R_BG);
    u64 g = control.cg();
    if (c == 0 || g == 0) return;
    control.fill_color(g, c);
    bitmap.quasar_CGContextFillRect(g, r);
}
public extern "C" void quasar_NSTableRowView_drawSelectionInRect(u64 v, u64 cmd, geometry.Rect r) {
    u64 g = control.cg();
    if (g == 0) return;
    control.fill_rounded(g, control.inset(view.bounds(v), 4.0, 0.0), 4.0, base.load64(v + R_EMPHASIZED) != 0 ? control.P_ACCENT : control.P_BORDER);
}
// The disclosure triangle of an outline row (in the outline column).
public extern "C" void quasar_NSTableRowView_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    msg.send_rect(v, sel("drawBackgroundInRect:"), dirty);
    if (base.load64(v + R_SELECTED) != 0 && geti(v, R_STYLE) != -1) msg.send_rect(v, sel("drawSelectionInRect:"), dirty);
    if (base.load64(v + R_LEVEL) == 0 || base.load64(v + R_EXPANDABLE) == 0) return;
    u64 t = view.superview(v);
    if (!is_a(t, 5)) return;
    geometry.Rect tri = triangle_rect(t, i64(base.load64(v + R_LEVEL)) - 1, view.bounds(v));
    u64 g = control.cg();
    if (g == 0) return;
    f64 cx = tri.origin.x + tri.size.width / 2.0;
    f64 cy = tri.origin.y + tri.size.height / 2.0;
    control.stroke(g, base.load64(v + R_SELECTED) != 0 && base.load64(v + R_EMPHASIZED) != 0 ? control.P_ON_ACCENT : control.P_SECONDARY);
    bitmap.quasar_CGContextSetLineWidth(g, 1.5);
    bitmap.quasar_CGContextBeginPath(g);
    if (base.load64(v + R_EXPANDED) != 0) {
        bitmap.quasar_CGContextMoveToPoint(g, cx - 4.0, cy - 2.0);
        bitmap.quasar_CGContextAddLineToPoint(g, cx, cy + 2.0);
        bitmap.quasar_CGContextAddLineToPoint(g, cx + 4.0, cy - 2.0);
    } else {
        bitmap.quasar_CGContextMoveToPoint(g, cx - 2.0, cy - 4.0);
        bitmap.quasar_CGContextAddLineToPoint(g, cx + 2.0, cy);
        bitmap.quasar_CGContextAddLineToPoint(g, cx - 2.0, cy + 4.0);
    }
    bitmap.quasar_CGContextStrokePath(g);
}

// ---- NSTableView: state ------------------------------------------------------------------------
//
// After NSControl: +0 the columns (an NSMutableArray), +8 the data source
// and +16 the delegate (not retained), +24 the number of rows, +32 the row
// height, +40 and +48 the intercell spacing, +56 the selected rows (an
// NSMutableIndexSet), +64 flags, +72 the grid style mask, +80 the header
// view (retained, or 0), +88 the visible row views (an NSMutableArray),
// +96 the reusable views (an NSMutableDictionary of identifier to
// NSMutableArray), +104 the row offsets for variable heights (an
// NSMutableData of n + 1 doubles, or 0), +112 the clicked row, +120 the
// clicked column, +128 the double action, +136 the sort descriptors (an
// NSArray), +144 the anchor row, +152 the selection highlight style,
// +160 the background colour (retained, or 0), +168 1 while laying out,
// +176 the style (NSTableViewStyle, A12b).
constexpr u64 T_COLUMNS = 256;
constexpr u64 T_SOURCE = 264;
constexpr u64 T_DELEGATE = 272;
constexpr u64 T_ROWS = 280;
constexpr u64 T_ROW_H = 288;
constexpr u64 T_SPACE_W = 296;
constexpr u64 T_SPACE_H = 304;
constexpr u64 T_SELECTED = 312;
constexpr u64 T_FLAGS = 320;
constexpr u64 T_GRID = 328;
constexpr u64 T_HEADER = 336;
constexpr u64 T_ROW_VIEWS = 344;
constexpr u64 T_REUSE = 352;
constexpr u64 T_OFFSETS = 360;
constexpr u64 T_CLICKED_ROW = 368;
constexpr u64 T_CLICKED_COL = 376;
constexpr u64 T_DOUBLE = 384;
constexpr u64 T_SORT = 392;
constexpr u64 T_ANCHOR = 400;
constexpr u64 T_HIGHLIGHT = 408;
constexpr u64 T_BG = 416;
constexpr u64 T_LAYING_OUT = 424;
constexpr u64 T_STYLE = 432;
constexpr u32 TABLE_SIZE = 440;
// Flags.
constexpr u64 MULTIPLE = 1;
constexpr u64 NO_EMPTY = 2;
constexpr u64 ALTERNATING = 4;
constexpr u64 COLUMN_SELECTION = 8;
constexpr u64 FOCUSED = 16;
// Grid style.
constexpr u64 GRID_VERTICAL = 1;
constexpr u64 GRID_HORIZONTAL = 2;
public constexpr f64 HEADER_HEIGHT = 28.0;

bool flag(u64 t, u64 f) { return (base.load64(t + T_FLAGS) & f) != 0; }
void set_flag(u64 t, u64 f, bool on) {
    u64 x = base.load64(t + T_FLAGS);
    base.store64(t + T_FLAGS, on ? (x | f) : (x & ~f));
}
u64 columns(u64 t) { return base.load64(t + T_COLUMNS); }
u64 ncols(u64 t) { return count_of(columns(t)); }
u64 col_at(u64 t, u64 i) { return at(columns(t), i); }
u64 nrows(u64 t) { return base.load64(t + T_ROWS); }
u64 source(u64 t) { return base.load64(t + T_SOURCE); }
u64 delegate(u64 t) { return base.load64(t + T_DELEGATE); }
u64 selected(u64 t) { return base.load64(t + T_SELECTED); }
bool is_outline(u64 t) { return is_a(t, 5); }
bool row_selected(u64 t, u64 r) { return msg.send1_bool(selected(t), sel("containsIndex:"), r); }

public extern "C" u64 quasar_NSTableView_initWithFrame(u64 t, u64 cmd, geometry.Rect r) {
    u64 x = control.quasar_NSControl_initWithFrame(t, cmd, r);
    base.store64(t + T_COLUMNS, new_of(fbase.NSMUTABLEARRAY));
    base.store64(t + T_SELECTED, new_of(fbase.NSMUTABLEINDEXSET));
    base.store64(t + T_ROW_VIEWS, new_of(fbase.NSMUTABLEARRAY));
    base.store64(t + T_REUSE, new_of(fbase.NSMUTABLEDICTIONARY));
    setf(t, T_ROW_H, 24.0);
    setf(t, T_SPACE_W, 3.0);
    setf(t, T_SPACE_H, 2.0);
    seti(t, T_CLICKED_ROW, -1);
    seti(t, T_CLICKED_COL, -1);
    seti(t, T_ANCHOR, -1);
    base.store64(t + T_SORT, msg.send0(msg.send0(fbase.cls(fbase.NSARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    u64 h = msg.send0(cls(3), msg.get(msg.ALLOC));
    h = view.quasar_NSView_initWithFrame(h, 0, rect(0.0, 0.0, r.size.width, HEADER_HEIGHT));
    base.store64(h + H_TABLE, t);
    base.store64(t + T_HEADER, h);
    return t;
}
public extern "C" void quasar_NSTableView_dealloc(u64 t, u64 cmd) {
    u64 cols = columns(t);
    for (u64 i = 0; i < count_of(cols); i++) base.store64(at(cols, i) + K_TABLE, 0);
    u64 h = base.load64(t + T_HEADER);
    if (h != 0) base.store64(h + H_TABLE, 0);
    swap_retained(t, T_COLUMNS, 0);
    swap_retained(t, T_SELECTED, 0);
    swap_retained(t, T_ROW_VIEWS, 0);
    swap_retained(t, T_REUSE, 0);
    swap_retained(t, T_OFFSETS, 0);
    swap_retained(t, T_SORT, 0);
    swap_retained(t, T_HEADER, 0);
    swap_retained(t, T_BG, 0);
    control.quasar_NSControl_dealloc(t, cmd);
}
public extern "C" u8 quasar_NSTableView_isFlipped(u64 t, u64 cmd) { return 1; }
public extern "C" u8 quasar_NSTableView_acceptsFirstResponder(u64 t, u64 cmd) { return 1; }

// ---- geometry -----------------------------------------------------------------------------------

f64 row_unit(u64 t) { return getf(t, T_ROW_H) + getf(t, T_SPACE_H); }
// The row offsets (variable heights), or 0.
u64 offsets(u64 t) {
    u64 d = base.load64(t + T_OFFSETS);
    return d == 0 ? 0 : msg.send0(d, sel("mutableBytes"));
}
f64 row_top(u64 t, u64 r) {
    u64 o = offsets(t);
    if (o != 0) return bitcast::<f64>(base.load64(o + 8 * r));
    return f64(r) * row_unit(t);
}
f64 rows_height(u64 t) { return row_top(t, nrows(t)); }
public extern "C" void quasar_NSTableView_rectOfRow(u64 out, u64 t, u64 cmd, i64 r) {
    geometry.Rect x = rect(0.0, 0.0, 0.0, 0.0);
    if (r >= 0 && u64(r) < nrows(t)) {
        f64 top = row_top(t, u64(r));
        x = rect(0.0, top, view.bounds(t).size.width, row_top(t, u64(r) + 1) - top);
    }
    unsafe { base.copy(out, u64(addr(&x)), 32); }
}
geometry.Rect row_rect(u64 t, u64 r) {
    f64 top = row_top(t, r);
    return rect(0.0, top, view.bounds(t).size.width, row_top(t, r + 1) - top);
}
// Column i's left edge and width (spacing included); hidden columns are
// zero wide.
f64 col_left(u64 t, u64 i) {
    f64 x = 0.0;
    for (u64 k = 0; k < i; k++) {
        u64 c = col_at(t, k);
        if (!col_hidden(c)) x += getf(c, K_WIDTH) + getf(t, T_SPACE_W);
    }
    return x;
}
f64 col_unit(u64 t, u64 i) {
    u64 c = col_at(t, i);
    return col_hidden(c) ? 0.0 : getf(c, K_WIDTH) + getf(t, T_SPACE_W);
}
f64 cols_width(u64 t) { return col_left(t, ncols(t)); }
public extern "C" void quasar_NSTableView_rectOfColumn(u64 out, u64 t, u64 cmd, i64 c) {
    geometry.Rect x = rect(0.0, 0.0, 0.0, 0.0);
    if (c >= 0 && u64(c) < ncols(t)) x = rect(col_left(t, u64(c)), 0.0, col_unit(t, u64(c)), view.bounds(t).size.height);
    unsafe { base.copy(out, u64(addr(&x)), 32); }
}
// The row at y (binary search with variable heights), or -1.
public i64 row_at_y(u64 t, f64 y) {
    u64 n = nrows(t);
    if (y < 0.0 || n == 0 || y >= rows_height(t)) return -1;
    if (offsets(t) == 0) {
        i64 r = i64(y / row_unit(t));
        return r >= i64(n) ? i64(n) - 1 : r;
    }
    u64 lo = 0;
    u64 hi = n;
    while (hi - lo > 1) {
        u64 mid = (lo + hi) / 2;
        if (row_top(t, mid) <= y) lo = mid;
        else hi = mid;
    }
    return i64(lo);
}
public extern "C" i64 quasar_NSTableView_rowAtPoint(u64 t, u64 cmd, geometry.Point p) {
    if (p.x < 0.0 || p.x >= view.bounds(t).size.width) return -1;
    return row_at_y(t, p.y);
}
i64 col_at_x(u64 t, f64 x) {
    if (x < 0.0) return -1;
    f64 left = 0.0;
    for (u64 i = 0; i < ncols(t); i++) {
        f64 w = col_unit(t, i);
        if (x >= left && x < left + w) return i64(i);
        left += w;
    }
    return -1;
}
public extern "C" i64 quasar_NSTableView_columnAtPoint(u64 t, u64 cmd, geometry.Point p) { return col_at_x(t, p.x); }
// rowsInRect:'s range for the rows meeting r (an NSRange: returned in two
// registers).
public struct Range {
    u64 loc;
    u64 len;
}
public extern "C" Range quasar_NSTableView_rowsInRect(u64 t, u64 cmd, geometry.Rect r) {
    Range out = Range{0, 0};
    i64 a = row_at_y(t, maxf(0.0, r.origin.y));
    if (a >= 0 && r.size.height > 0.0) {
        f64 bottom = r.origin.y + r.size.height;
        i64 b = row_at_y(t, minf(bottom, rows_height(t)) - 0.000001);
        if (b < a) b = a;
        out = Range{u64(a), u64(b - a + 1)};
    }
    return out;
}
public extern "C" void quasar_NSTableView_frameOfCell(u64 out, u64 t, u64 cmd, i64 c, i64 r) {
    geometry.Rect x = rect(0.0, 0.0, 0.0, 0.0);
    if (c >= 0 && u64(c) < ncols(t) && r >= 0 && u64(r) < nrows(t)) x = cell_rect(t, u64(c), u64(r));
    unsafe { base.copy(out, u64(addr(&x)), 32); }
}
// A cell's frame in the table: the column less half the spacing on each
// side, the row less half the spacing above and below; the outline column
// is indented.
geometry.Rect cell_rect(u64 t, u64 c, u64 r) {
    geometry.Rect rr = row_rect(t, r);
    f64 sw = getf(t, T_SPACE_W);
    f64 sh = getf(t, T_SPACE_H);
    f64 x = col_left(t, c) + sw / 2.0;
    f64 w = getf(col_at(t, c), K_WIDTH);
    if (is_outline(t) && col_at(t, c) == outline_column(t)) {
        f64 indent = f64(level_of_row(t, r)) * getf(t, O_INDENT) + TRIANGLE;
        x += indent;
        w = maxf(0.0, w - indent);
    }
    return rect(x, rr.origin.y + sh / 2.0, w, rr.size.height - sh);
}

// ---- tiling and the visible rows ---------------------------------------------------------------

// The size: the columns and rows, at least the clip view's.
public void retile(u64 t) {
    u64 c = view.superview(t);
    f64 w = cols_width(t);
    f64 h = rows_height(t);
    if (scroll.cls(0) != 0 && c != 0 && fbase.kind_of(c, scroll.cls(0))) {
        geometry.Size cs = view.bounds(c).size;
        w = maxf(w, cs.width);
        h = maxf(h, cs.height);
    }
    geometry.Rect f = view.frame(t);
    if (f.size.width != w || f.size.height != h) msg.send_size(t, msg.get(msg.SET_FRAME_SIZE), geometry.Size{w, h});
    u64 hv = base.load64(t + T_HEADER);
    if (hv != 0) {
        geometry.Rect hf = view.frame(hv);
        if (hf.size.width != w) msg.send_size(hv, msg.get(msg.SET_FRAME_SIZE), geometry.Size{w, hf.size.height});
        view.quasar_NSView_setNeedsDisplay(hv, 0, 1);
    }
    layout_rows(t, true);
}
public extern "C" void quasar_NSTableView_tile(u64 t, u64 cmd) { retile(t); }
public extern "C" void quasar_NSTableView_visibleChanged(u64 t, u64 cmd) { retile(t); }
public extern "C" void quasar_NSTableView_viewDidMoveToSuperview(u64 t, u64 cmd) {
    u64 c = view.superview(t);
    u64 s = c != 0 ? view.superview(c) : 0;
    if (s != 0 && scroll.cls(2) != 0 && fbase.kind_of(s, scroll.cls(2))) scroll.tile(s);
    retile(t);
}
public extern "C" void quasar_NSTableView_viewDidMoveToWindow(u64 t, u64 cmd) { layout_rows(t, false); }
// The row view for row r, if it has one.
u64 row_view_of(u64 t, u64 r) {
    u64 rv = base.load64(t + T_ROW_VIEWS);
    for (u64 i = 0; i < count_of(rv); i++) {
        u64 v = at(rv, i);
        if (base.load64(v + R_ROW) == r) return v;
    }
    return 0;
}
// Keeps a cell view for reuse (by its identifier).
void enqueue(u64 t, u64 v) {
    u64 ident = msg.send0(v, sel("identifier"));
    if (ident == 0) return;
    u64 d = base.load64(t + T_REUSE);
    u64 q = msg.send1(d, sel("objectForKey:"), ident);
    if (q == 0) {
        q = new_of(fbase.NSMUTABLEARRAY);
        u64 x = msg.send2(d, sel("setObject:forKey:"), q, ident);
        fbase.release(q);
    }
    if (count_of(q) < 64) {
        u64 y = msg.send1(q, msg.get(msg.ADD_OBJECT), v);
    }
}
// The nibs registered for cell views (registerNib:forIdentifier:, and a
// nib's archived table: NIBS.md §15): an NSMutableDictionary associated
// with the table, identifier to NSNib.
static u8 NIBS_KEY = 0;
u64 nibs_key() { unsafe { return u64(usize(addr(&NIBS_KEY))); } }
u64 nibs_of(u64 t) { return arc.quasar_objc_getAssociatedObject(t, nibs_key()); }
public extern "C" void quasar_NSTableView_registerNib(u64 t, u64 cmd, u64 nib, u64 ident) {
    if (ident == 0) return;
    u64 d = nibs_of(t);
    if (nib == 0) {
        if (d != 0) u64 x = msg.send1(d, sel("removeObjectForKey:"), ident);
        return;
    }
    if (d == 0) {
        d = new_of(fbase.NSMUTABLEDICTIONARY);
        arc.quasar_objc_setAssociatedObject(t, nibs_key(), d, 1);
        fbase.release(d);
    }
    u64 y = msg.send2(d, sel("setObject:forKey:"), nib, ident);
}
public extern "C" u64 quasar_NSTableView_registeredNibsByIdentifier(u64 t, u64 cmd) {
    u64 d = nibs_of(t);
    if (d == 0) return fbase.ar(new_of(fbase.NSMUTABLEDICTIONARY));
    return fbase.ar(msg.send0(d, sel("copy")));
}
// A cell view from the nib registered for ident: its first top-level
// view, given the identifier; 0 (logged) if the nib does not load or has
// no view.
u64 view_from_nib(u64 t, u64 ident, u64 owner) {
    u64 d = nibs_of(t);
    u64 nib = d != 0 ? msg.send1(d, sel("objectForKey:"), ident) : 0;
    if (nib == 0) return 0;
    u64 top = 0;
    if ((msg.send2(nib, sel("instantiateWithOwner:topLevelObjects:"), owner, u64(usize(addr(&top)))) & 0xff) == 0) {
        log.error("-[NSTableView makeViewWithIdentifier:owner:]: the cell view nib did not load");
        return 0;
    }
    for (u64 i = 0; i < count_of(top); i++) {
        u64 v = at(top, i);
        if (view.is_view(v)) {
            u64 x = msg.send1(v, sel("setIdentifier:"), ident);
            return v;
        }
    }
    log.error("-[NSTableView makeViewWithIdentifier:owner:]: the cell view nib has no top-level view");
    return 0;
}
public extern "C" u64 quasar_NSTableView_makeViewWithIdentifier(u64 t, u64 cmd, u64 ident, u64 owner) {
    if (ident == 0) return 0;
    u64 q = msg.send1(base.load64(t + T_REUSE), sel("objectForKey:"), ident);
    if (count_of(q) == 0) return view_from_nib(t, ident, owner);
    u64 v = fbase.retain(msg.send0(q, sel("lastObject")));
    u64 x = msg.send0(q, sel("removeLastObject"));
    return fbase.ar(v);
}
// Removes row view v (its cell views kept for reuse).
void drop_row(u64 t, u64 v) {
    u64 r = base.load64(v + R_ROW);
    fbase.retain(v);
    u64 rv = base.load64(t + T_ROW_VIEWS);
    u64 x = msg.send1(rv, sel("removeObjectIdenticalTo:"), v);
    view.quasar_NSView_removeFromSuperview(v, 0);
    u64 n = view.subview_count(v);
    u64 subs = n > 0 ? msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), msg.send0(v, sel("subviews"))) : 0;
    for (u64 i = 0; i < n; i++) {
        u64 s = at(subs, i);
        enqueue(t, s);
        view.quasar_NSView_removeFromSuperview(s, 0);
    }
    u64 d = delegate(t);
    if (d != 0 && msg.responds(d, sel("tableView:didRemoveRowView:forRow:"))) {
        u64 y = msg.send3(d, sel("tableView:didRemoveRowView:forRow:"), t, v, r);
    }
    fbase.release(v);
}
void drop_all_rows(u64 t) {
    u64 rv = base.load64(t + T_ROW_VIEWS);
    while (count_of(rv) > 0) drop_row(t, at(rv, count_of(rv) - 1));
}
bool emphasized(u64 t) {
    u64 w = view.window_of(t);
    return w != 0 && flag(t, FOCUSED) && base.load64(w + view.W_KEY) != 0;
}
// The view for column c of row r.
u64 make_cell(u64 t, u64 c, u64 r) {
    u64 col = col_at(t, c);
    u64 d = delegate(t);
    u64 s = source(t);
    u64 v = 0;
    if (is_outline(t)) {
        u64 item = item_at_row(t, r);
        if (d != 0 && msg.responds(d, sel("outlineView:viewForTableColumn:item:"))) v = msg.send3(d, sel("outlineView:viewForTableColumn:item:"), t, col, item);
        u64 val = 0;
        bool has = s != 0 && msg.responds(s, sel("outlineView:objectValueForTableColumn:byItem:"));
        if (has) val = msg.send3(s, sel("outlineView:objectValueForTableColumn:byItem:"), t, col, item);
        if (v == 0 && has) v = default_cell(t, col, val);
        else if (v != 0 && has && msg.responds(v, sel("setObjectValue:"))) {
            u64 x = msg.send1(v, sel("setObjectValue:"), val);
        }
        return v;
    }
    if (d != 0 && msg.responds(d, sel("tableView:viewForTableColumn:row:"))) v = msg.send3(d, sel("tableView:viewForTableColumn:row:"), t, col, r);
    bool has = s != 0 && msg.responds(s, sel("tableView:objectValueForTableColumn:row:"));
    u64 val = has ? msg.send3(s, sel("tableView:objectValueForTableColumn:row:"), t, col, r) : 0;
    if (bindings.bound_rows(t) >= 0) {
        // Bindings (A11c) give the values.
        has = true;
        val = bindings.bound_value(t, col, r);
    }
    if (v == 0 && has) return default_cell(t, col, val);
    if (v != 0 && has && msg.responds(v, sel("setObjectValue:"))) {
        u64 x = msg.send1(v, sel("setObjectValue:"), val);
    }
    return v;
}
// Without the delegate's view: a cell view with a label showing the value.
u64 default_cell(u64 t, u64 col, u64 val) {
    u64 ident = base.load64(col + K_ID);
    u64 v = quasar_NSTableView_makeViewWithIdentifier(t, 0, ident, 0);
    if (v == 0) {
        v = msg.send0(cls(1), msg.get(msg.ALLOC));
        v = view.quasar_NSView_initWithFrame(v, 0, rect(0.0, 0.0, 100.0, 17.0));
        u64 x = msg.send1(v, sel("setIdentifier:"), ident);
        u64 tf = msg.send1(fields.cls(1), sel("labelWithString:"), empty());
        msg.send_rect(tf, sel("setFrame:"), rect(2.0, 0.0, 96.0, 17.0));
        u64 y = msg.send1(tf, sel("setAutoresizingMask:"), view.WIDTH | view.MIN_Y | view.MAX_Y);
        u64 z = msg.send1(v, sel("addSubview:"), tf);
        quasar_NSTableCellView_setTextField(v, 0, tf);
        fbase.ar(v);
    }
    quasar_NSTableCellView_setObjectValue(v, 0, val);
    u64 tf = base.load64(v + C_TEXT);
    if (tf != 0 && !bindings.value_bound(tf)) {
        u64 str = val == 0 ? empty() : msg.send0(val, sel("description"));
        u64 x = msg.send1(tf, sel("setStringValue:"), str);
    }
    return v;
}
// Makes the row view for r and its cell views.
void add_row(u64 t, u64 r) {
    u64 d = delegate(t);
    u64 v = 0;
    if (d != 0 && !is_outline(t) && msg.responds(d, sel("tableView:rowViewForRow:"))) v = msg.send2(d, sel("tableView:rowViewForRow:"), t, r);
    if (d != 0 && is_outline(t) && msg.responds(d, sel("outlineView:rowViewForItem:"))) v = msg.send2(d, sel("outlineView:rowViewForItem:"), t, item_at_row(t, r));
    if (v == 0) {
        v = msg.send0(cls(2), msg.get(msg.ALLOC));
        v = view.quasar_NSView_initWithFrame(v, 0, row_rect(t, r));
        fbase.ar(v);
    }
    msg.send_rect(v, sel("setFrame:"), row_rect(t, r));
    base.store64(v + R_ROW, r);
    seti(v, R_STYLE, geti(t, T_HIGHLIGHT));
    base.store64(v + R_SELECTED, row_selected(t, r) ? 1 : 0);
    base.store64(v + R_EMPHASIZED, emphasized(t) ? 1 : 0);
    if (flag(t, ALTERNATING)) quasar_NSTableRowView_setBackgroundColor(v, 0, alternating(r));
    if (is_outline(t)) {
        base.store64(v + R_LEVEL, level_of_row(t, r) + 1);
        u64 item = item_at_row(t, r);
        base.store64(v + R_EXPANDABLE, expandable(t, item) ? 1 : 0);
        base.store64(v + R_EXPANDED, is_expanded(t, item) ? 1 : 0);
    }
    u64 x = msg.send1(base.load64(t + T_ROW_VIEWS), msg.get(msg.ADD_OBJECT), v);
    u64 y = msg.send1(t, sel("addSubview:"), v);
    geometry.Rect rr = row_rect(t, r);
    for (u64 c = 0; c < ncols(t); c++) {
        if (col_hidden(col_at(t, c))) continue;
        u64 cv = make_cell(t, c, r);
        if (cv == 0) continue;
        geometry.Rect f = cell_rect(t, c, r);
        msg.send_rect(cv, sel("setFrame:"), rect(f.origin.x, f.origin.y - rr.origin.y, f.size.width, f.size.height));
        if (msg.responds(cv, sel("setBackgroundStyle:"))) {
            u64 z = msg.send1(cv, sel("setBackgroundStyle:"), row_selected(t, r) && emphasized(t) ? 1 : 0);
        }
        u64 z = msg.send1(v, sel("addSubview:"), cv);
    }
    if (d != 0 && msg.responds(d, sel("tableView:didAddRowView:forRow:"))) {
        u64 z = msg.send3(d, sel("tableView:didAddRowView:forRow:"), t, v, r);
    }
}
// The alternating backgrounds: controlBackgroundColor and, a shade darker,
// windowBackgroundColor (kept apart from the unemphasized selection).
u64 alternating(u64 r) { return nscolor.system_color(r % 2 == 0 ? 11 : 9); }
// Keeps row views for exactly the visible rows (all of them again when
// redo is set).
public void layout_rows(u64 t, bool redo) {
    if (base.load64(t + T_LAYING_OUT) != 0) return;
    base.store64(t + T_LAYING_OUT, 1);
    if (redo) drop_all_rows(t);
    // Out of a view hierarchy nothing is visible (a table's visible rect
    // would be its whole bounds): no rows until it is placed.
    geometry.Rect vis = view.superview(t) != 0 ? view.visible(t) : rect(0.0, 0.0, 0.0, 0.0);
    u64 a = 1;
    u64 b = 0;
    if (vis.size.height > 0.0 && vis.size.width > 0.0 && nrows(t) > 0) {
        i64 ra = row_at_y(t, maxf(0.0, vis.origin.y));
        i64 rb = row_at_y(t, minf(vis.origin.y + vis.size.height, rows_height(t)) - 0.000001);
        if (ra >= 0 && rb >= ra) {
            a = u64(ra);
            b = u64(rb);
        }
    }
    u64 rv = base.load64(t + T_ROW_VIEWS);
    u64 i = count_of(rv);
    while (i > 0) {
        i--;
        u64 v = at(rv, i);
        u64 r = base.load64(v + R_ROW);
        if (r < a || r > b || r >= nrows(t)) drop_row(t, v);
    }
    if (a <= b) {
        for (u64 r = a; r <= b; r++) {
            if (row_view_of(t, r) == 0) add_row(t, r);
        }
    }
    base.store64(t + T_LAYING_OUT, 0);
}
public extern "C" u64 quasar_NSTableView_rowViewAtRow(u64 t, u64 cmd, i64 r, u8 make) {
    if (r < 0 || u64(r) >= nrows(t)) return 0;
    u64 v = row_view_of(t, u64(r));
    if (v == 0 && make != 0) {
        add_row(t, u64(r));
        v = row_view_of(t, u64(r));
    }
    return v;
}
public extern "C" u64 quasar_NSTableView_viewAtColumn(u64 t, u64 cmd, i64 c, i64 r, u8 make) {
    u64 v = quasar_NSTableView_rowViewAtRow(t, 0, r, make);
    if (v == 0 || c < 0 || u64(c) >= ncols(t)) return 0;
    // The cell views are the row view's subviews in column order (hidden
    // columns have none).
    u64 k = 0;
    for (u64 i = 0; i < u64(c); i++) {
        if (!col_hidden(col_at(t, i))) k++;
    }
    if (col_hidden(col_at(t, u64(c))) || k >= view.subview_count(v)) return 0;
    return view.subview(v, k);
}
public extern "C" i64 quasar_NSTableView_rowForView(u64 t, u64 cmd, u64 v) {
    u64 x = v;
    u32 guard = 0;
    while (x != 0 && guard < 1000) {
        if (view.superview(x) == t && is_a(x, 2)) return i64(base.load64(x + R_ROW));
        x = view.superview(x);
        guard++;
    }
    return -1;
}
public extern "C" i64 quasar_NSTableView_columnForView(u64 t, u64 cmd, u64 v) {
    i64 r = quasar_NSTableView_rowForView(t, 0, v);
    if (r < 0) return -1;
    u64 x = v;
    while (x != 0 && !is_a(view.superview(x), 2)) x = view.superview(x);
    if (x == 0) return -1;
    geometry.Rect f = view.frame(x);
    return col_at_x(t, f.origin.x + f.size.width / 2.0);
}
public extern "C" void quasar_NSTableView_enumerateRowViews(u64 t, u64 cmd, u64 block) {
    u64 rv = msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), base.load64(t + T_ROW_VIEWS));
    for (u64 i = 0; i < count_of(rv); i++) {
        u64 v = at(rv, i);
        u64 f = base.load64(block + 16);
        u64 x = base.call3(f, block, v, base.load64(v + R_ROW));
    }
}

// ---- data --------------------------------------------------------------------------------------

// Asks the data source (or the outline's tree) for the rows again.
void count_rows(u64 t) {
    u64 n = 0;
    if (is_outline(t)) {
        rebuild_items(t);
        n = count_of(base.load64(t + O_ITEMS));
    } else {
        u64 s = source(t);
        i64 b = bindings.bound_rows(t);
        if (b >= 0) n = bitcast::<u64>(b);
        else if (s != 0 && msg.responds(s, sel("numberOfRowsInTableView:"))) n = msg.send1(s, sel("numberOfRowsInTableView:"), t);
        if (bitcast::<i64>(n) < 0) n = 0;
    }
    base.store64(t + T_ROWS, n);
    // Variable heights.
    u64 d = delegate(t);
    bool var = d != 0 && (is_outline(t) ? msg.responds(d, sel("outlineView:heightOfRowByItem:")) : msg.responds(d, sel("tableView:heightOfRow:")));
    if (!var) {
        swap_retained(t, T_OFFSETS, 0);
    } else {
        u64 data = msg.send1(fbase.cls(fbase.NSMUTABLEDATA), sel("dataWithLength:"), 8 * (n + 1));
        swap_retained(t, T_OFFSETS, data);
        u64 o = msg.send0(data, sel("mutableBytes"));
        f64 y = 0.0;
        for (u64 r = 0; r < n; r++) {
            base.store64(o + 8 * r, bitcast::<u64>(y));
            f64 h = is_outline(t) ? msg.send2_ret_double(d, sel("outlineView:heightOfRowByItem:"), t, item_at_row(t, r))
                                  : msg.send2_ret_double(d, sel("tableView:heightOfRow:"), t, r);
            if (h <= 0.0) h = getf(t, T_ROW_H);
            y += h + getf(t, T_SPACE_H);
        }
        base.store64(o + 8 * n, bitcast::<u64>(y));
    }
    // Selected rows past the end go.
    u64 sel_set = selected(t);
    if (n == 0) {
        u64 x = msg.send0(sel_set, sel("removeAllIndexes"));
    } else {
        u64 x = msg.send2(sel_set, sel("removeIndexesInRange:"), n, NOT_FOUND - n);
    }
}
public extern "C" void quasar_NSTableView_reloadData(u64 t, u64 cmd) {
    count_rows(t);
    drop_all_rows(t);
    retile(t);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
}
public extern "C" void quasar_NSTableView_noteNumberOfRowsChanged(u64 t, u64 cmd) {
    count_rows(t);
    retile(t);
}
// Bindings (A11c): the content binding's array changed; the
// selectionIndexes binding's index set (0: none).
public extern "C" void quasar_NSTableView_setBoundContent(u64 t, u64 cmd, u64 a) { quasar_NSTableView_reloadData(t, 0); }
public extern "C" void quasar_NSTableView_setBoundSelection(u64 t, u64 cmd, u64 ix) {
    u64 e = ix != 0 ? ix : msg.send0(fbase.cls(fbase.NSINDEXSET), sel("indexSet"));
    set_selection(t, e);
}
public extern "C" void quasar_NSTableView_reloadRowsColumns(u64 t, u64 cmd, u64 rows, u64 cols) { quasar_NSTableView_reloadData(t, 0); }
public extern "C" void quasar_NSTableView_noteHeightOfRowsChanged(u64 t, u64 cmd, u64 rows) {
    count_rows(t);
    retile(t);
}
public extern "C" i64 quasar_NSTableView_numberOfRows(u64 t, u64 cmd) { return i64(nrows(t)); }
public extern "C" i64 quasar_NSTableView_numberOfColumns(u64 t, u64 cmd) { return i64(ncols(t)); }
public extern "C" u64 quasar_NSTableView_tableColumns(u64 t, u64 cmd) { return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), columns(t)); }
public extern "C" void quasar_NSTableView_addTableColumn(u64 t, u64 cmd, u64 c) {
    if (c == 0) return;
    u64 old = base.load64(c + K_TABLE);
    if (old != 0 && old != t) quasar_NSTableView_removeTableColumn(old, 0, c);
    base.store64(c + K_TABLE, t);
    u64 x = msg.send1(columns(t), msg.get(msg.ADD_OBJECT), c);
    if (is_outline(t) && base.load64(t + O_COLUMN) == 0) base.store64(t + O_COLUMN, c);
    drop_all_rows(t);
    retile(t);
}
public extern "C" void quasar_NSTableView_removeTableColumn(u64 t, u64 cmd, u64 c) {
    u64 x = msg.send1(columns(t), sel("removeObjectIdenticalTo:"), c);
    if (c != 0 && base.load64(c + K_TABLE) == t) base.store64(c + K_TABLE, 0);
    if (is_outline(t) && base.load64(t + O_COLUMN) == c) base.store64(t + O_COLUMN, ncols(t) > 0 ? col_at(t, 0) : 0);
    drop_all_rows(t);
    retile(t);
}
public extern "C" void quasar_NSTableView_moveColumn(u64 t, u64 cmd, i64 from, i64 to) {
    u64 n = ncols(t);
    if (from < 0 || to < 0 || u64(from) >= n || u64(to) >= n) fbase.raise(fbase.RANGE, "-[NSTableView moveColumn:toColumn:]: index out of bounds");
    u64 c = fbase.retain(col_at(t, u64(from)));
    u64 x = msg.send1(columns(t), sel("removeObjectAtIndex:"), u64(from));
    u64 y = msg.send2(columns(t), msg.get(msg.INSERT_OBJECT_AT_INDEX), c, u64(to));
    fbase.release(c);
    drop_all_rows(t);
    retile(t);
}
public extern "C" i64 quasar_NSTableView_columnWithIdentifier(u64 t, u64 cmd, u64 ident) {
    for (u64 i = 0; i < ncols(t); i++) {
        if (ident != 0 && object.equal(base.load64(col_at(t, i) + K_ID), ident)) return i64(i);
    }
    return -1;
}
public extern "C" u64 quasar_NSTableView_tableColumnWithIdentifier(u64 t, u64 cmd, u64 ident) {
    i64 i = quasar_NSTableView_columnWithIdentifier(t, 0, ident);
    return i < 0 ? 0 : col_at(t, u64(i));
}
public extern "C" u64 quasar_NSTableView_dataSource(u64 t, u64 cmd) { return source(t); }
public extern "C" void quasar_NSTableView_setDataSource(u64 t, u64 cmd, u64 s) {
    base.store64(t + T_SOURCE, s);
    quasar_NSTableView_reloadData(t, 0);
}
public extern "C" u64 quasar_NSTableView_delegate(u64 t, u64 cmd) { return delegate(t); }
public extern "C" void quasar_NSTableView_setDelegate(u64 t, u64 cmd, u64 d) {
    base.store64(t + T_DELEGATE, d);
    if (source(t) != 0) quasar_NSTableView_reloadData(t, 0);
}
public extern "C" f64 quasar_NSTableView_rowHeight(u64 t, u64 cmd) { return getf(t, T_ROW_H); }
public extern "C" void quasar_NSTableView_setRowHeight(u64 t, u64 cmd, f64 h) {
    setf(t, T_ROW_H, maxf(1.0, h));
    count_rows(t);
    retile(t);
}
public extern "C" geometry.Size quasar_NSTableView_intercellSpacing(u64 t, u64 cmd) { return geometry.Size{getf(t, T_SPACE_W), getf(t, T_SPACE_H)}; }
public extern "C" void quasar_NSTableView_setIntercellSpacing(u64 t, u64 cmd, geometry.Size s) {
    setf(t, T_SPACE_W, maxf(0.0, s.width));
    setf(t, T_SPACE_H, maxf(0.0, s.height));
    count_rows(t);
    retile(t);
}
public extern "C" u64 quasar_NSTableView_gridStyleMask(u64 t, u64 cmd) { return base.load64(t + T_GRID); }
public extern "C" void quasar_NSTableView_setGridStyleMask(u64 t, u64 cmd, u64 m) {
    base.store64(t + T_GRID, m);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
}
public extern "C" u8 quasar_NSTableView_usesAlternating(u64 t, u64 cmd) { return flag(t, ALTERNATING) ? 1 : 0; }
public extern "C" void quasar_NSTableView_setUsesAlternating(u64 t, u64 cmd, u8 b) {
    set_flag(t, ALTERNATING, b != 0);
    layout_rows(t, true);
}
public extern "C" u8 quasar_NSTableView_allowsMultipleSelection(u64 t, u64 cmd) { return flag(t, MULTIPLE) ? 1 : 0; }
public extern "C" void quasar_NSTableView_setAllowsMultipleSelection(u64 t, u64 cmd, u8 b) { set_flag(t, MULTIPLE, b != 0); }
public extern "C" u8 quasar_NSTableView_allowsEmptySelection(u64 t, u64 cmd) { return flag(t, NO_EMPTY) ? 0 : 1; }
public extern "C" void quasar_NSTableView_setAllowsEmptySelection(u64 t, u64 cmd, u8 b) { set_flag(t, NO_EMPTY, b == 0); }
public extern "C" u8 quasar_NSTableView_allowsColumnSelection(u64 t, u64 cmd) { return flag(t, COLUMN_SELECTION) ? 1 : 0; }
public extern "C" void quasar_NSTableView_setAllowsColumnSelection(u64 t, u64 cmd, u8 b) { set_flag(t, COLUMN_SELECTION, b != 0); }
public extern "C" i64 quasar_NSTableView_highlightStyle(u64 t, u64 cmd) { return geti(t, T_HIGHLIGHT); }
public extern "C" void quasar_NSTableView_setHighlightStyle(u64 t, u64 cmd, i64 s) {
    seti(t, T_HIGHLIGHT, s);
    layout_rows(t, true);
}
// The style (A12b): NSTableViewStyleAutomatic 0 (the default),
// FullWidth 1, Inset 2, SourceList 3, Plain 4. Kept and returned; Quasar
// draws rows the same in every style (full width, as A7a drew them).
// effectiveStyle resolves automatic to full width, the way Quasar draws
// (Apple's documentation does not give macOS's rule).
public extern "C" i64 quasar_NSTableView_style(u64 t, u64 cmd) { return geti(t, T_STYLE); }
public extern "C" void quasar_NSTableView_setStyle(u64 t, u64 cmd, i64 s) {
    if (s < 0 || s > 4) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSTableView setStyle:]: not an NSTableViewStyle (0 to 4)");
    seti(t, T_STYLE, s);
}
public extern "C" i64 quasar_NSTableView_effectiveStyle(u64 t, u64 cmd) {
    i64 s = geti(t, T_STYLE);
    return s != 0 ? s : 1;
}
public extern "C" u64 quasar_NSTableView_backgroundColor(u64 t, u64 cmd) {
    u64 c = base.load64(t + T_BG);
    return c != 0 ? c : nscolor.system_color(11);
}
public extern "C" void quasar_NSTableView_setBackgroundColor(u64 t, u64 cmd, u64 c) {
    swap_retained(t, T_BG, c);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
}
public extern "C" u64 quasar_NSTableView_headerView(u64 t, u64 cmd) { return base.load64(t + T_HEADER); }
public extern "C" void quasar_NSTableView_setHeaderView(u64 t, u64 cmd, u64 h) {
    u64 old = base.load64(t + T_HEADER);
    if (old != 0 && old != h) base.store64(old + H_TABLE, 0);
    swap_retained(t, T_HEADER, h);
    if (h != 0) base.store64(h + H_TABLE, t);
    u64 c = view.superview(t);
    u64 s = c != 0 ? view.superview(c) : 0;
    if (s != 0 && scroll.cls(2) != 0 && fbase.kind_of(s, scroll.cls(2))) scroll.tile(s);
}
public extern "C" i64 quasar_NSTableView_clickedRow(u64 t, u64 cmd) { return geti(t, T_CLICKED_ROW); }
public extern "C" i64 quasar_NSTableView_clickedColumn(u64 t, u64 cmd) { return geti(t, T_CLICKED_COL); }
public extern "C" u64 quasar_NSTableView_doubleAction(u64 t, u64 cmd) { return base.load64(t + T_DOUBLE); }
public extern "C" void quasar_NSTableView_setDoubleAction(u64 t, u64 cmd, u64 a) { base.store64(t + T_DOUBLE, a); }
public extern "C" u64 quasar_NSTableView_sortDescriptors(u64 t, u64 cmd) { return base.load64(t + T_SORT); }
public extern "C" void quasar_NSTableView_setSortDescriptors(u64 t, u64 cmd, u64 a) {
    u64 old = fbase.retain(base.load64(t + T_SORT));
    u64 n = a != 0 ? msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), a) : msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
    swap_retained(t, T_SORT, n);
    u64 s = source(t);
    if (!object.equal(old, n) && s != 0 && msg.responds(s, sel("tableView:sortDescriptorsDidChange:"))) {
        u64 x = msg.send2(s, sel("tableView:sortDescriptorsDidChange:"), t, old);
    }
    fbase.release(old);
    header_changed(t);
}
public extern "C" void quasar_NSTableView_scrollRowToVisible(u64 t, u64 cmd, i64 r) {
    if (r < 0 || u64(r) >= nrows(t)) return;
    u8 x = scroll.quasar_NSView_scrollRectToVisible(t, 0, row_rect(t, u64(r)));
}
public extern "C" void quasar_NSTableView_scrollColumnToVisible(u64 t, u64 cmd, i64 c) {
    if (c < 0 || u64(c) >= ncols(t)) return;
    u8 x = scroll.quasar_NSView_scrollRectToVisible(t, 0, rect(col_left(t, u64(c)), view.visible(t).origin.y, col_unit(t, u64(c)), 1.0));
}

// ---- selection ----------------------------------------------------------------------------------

void notify_selection(u64 t) {
    u64 d = delegate(t);
    bool outline = is_outline(t);
    u64 name = str_at(outline ? 1 : 0);
    u64 note = fnotify.make_note(name, t, 0);
    str<'static> m = outline ? "outlineViewSelectionDidChange:" : "tableViewSelectionDidChange:";
    if (d != 0 && msg.responds(d, sel(m))) {
        u64 x = msg.send1(d, sel(m), note);
    }
    fnotify.post_name(name, t, 0);
    object.release(note);
    if (!outline) bindings.table_selected(t);
}
// The selection becomes s (an index set, copied); notifies on a change.
void set_selection(u64 t, u64 s) {
    u64 cur = selected(t);
    if (msg.send1_bool(cur, sel("isEqualToIndexSet:"), s)) return;
    u64 n = msg.send1(msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), msg.get(msg.ALLOC)), sel("initWithIndexSet:"), s);
    swap_retained(t, T_SELECTED, n);
    fbase.release(n);
    refresh_selection(t);
    notify_selection(t);
}
void refresh_selection(u64 t) {
    u64 rv = base.load64(t + T_ROW_VIEWS);
    bool em = emphasized(t);
    for (u64 i = 0; i < count_of(rv); i++) {
        u64 v = at(rv, i);
        u64 r = base.load64(v + R_ROW);
        bool on = row_selected(t, r);
        quasar_NSTableRowView_setSelected(v, 0, on ? 1 : 0);
        quasar_NSTableRowView_setEmphasized(v, 0, em ? 1 : 0);
        for (u64 k = 0; k < view.subview_count(v); k++) {
            u64 cv = view.subview(v, k);
            if (msg.responds(cv, sel("setBackgroundStyle:"))) {
                u64 x = msg.send1(cv, sel("setBackgroundStyle:"), on && em ? 1 : 0);
            }
        }
    }
}
u64 index_set_of(u64 r) { return msg.send1(fbase.cls(fbase.NSINDEXSET), sel("indexSetWithIndex:"), r); }
u64 empty_set() { return msg.send0(fbase.cls(fbase.NSINDEXSET), sel("indexSet")); }
public extern "C" void quasar_NSTableView_selectRowIndexes(u64 t, u64 cmd, u64 s, u8 extend) {
    u64 m = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    if (extend != 0) {
        u64 x = msg.send1(m, sel("addIndexes:"), selected(t));
    }
    if (s != 0) {
        u64 y = msg.send1(m, sel("addIndexes:"), s);
    }
    u64 n = nrows(t);
    if (n == 0) {
        u64 x = msg.send0(m, sel("removeAllIndexes"));
    } else {
        u64 x = msg.send2(m, sel("removeIndexesInRange:"), n, NOT_FOUND - n);
    }
    if (!flag(t, MULTIPLE) && count_of_set(m) > 1) {
        u64 last = msg.send0(m, sel("lastIndex"));
        u64 x = msg.send0(m, sel("removeAllIndexes"));
        u64 y = msg.send1(m, sel("addIndex:"), last);
    }
    if (count_of_set(m) > 0) seti(t, T_ANCHOR, bitcast::<i64>(msg.send0(m, sel("lastIndex"))));
    set_selection(t, m);
    fbase.release(m);
}
u64 count_of_set(u64 s) { return msg.send0(s, sel("count")); }
public extern "C" u64 quasar_NSTableView_selectedRowIndexes(u64 t, u64 cmd) {
    return fbase.ar(msg.send1(msg.send0(fbase.cls(fbase.NSINDEXSET), msg.get(msg.ALLOC)), sel("initWithIndexSet:"), selected(t)));
}
public extern "C" i64 quasar_NSTableView_selectedRow(u64 t, u64 cmd) {
    if (count_of_set(selected(t)) == 0) return -1;
    return bitcast::<i64>(msg.send0(selected(t), sel("lastIndex")));
}
public extern "C" i64 quasar_NSTableView_numberOfSelectedRows(u64 t, u64 cmd) { return i64(count_of_set(selected(t))); }
public extern "C" u8 quasar_NSTableView_isRowSelected(u64 t, u64 cmd, i64 r) { return r >= 0 && row_selected(t, u64(r)) ? 1 : 0; }
public extern "C" void quasar_NSTableView_deselectRow(u64 t, u64 cmd, i64 r) {
    if (r < 0 || !row_selected(t, u64(r))) return;
    u64 m = msg.send1(msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), msg.get(msg.ALLOC)), sel("initWithIndexSet:"), selected(t));
    u64 x = msg.send1(m, sel("removeIndex:"), u64(r));
    set_selection(t, m);
    fbase.release(m);
}
public extern "C" void quasar_NSTableView_deselectAll(u64 t, u64 cmd, u64 sender) { set_selection(t, empty_set()); }
public extern "C" void quasar_NSTableView_selectAll(u64 t, u64 cmd, u64 sender) {
    if (!flag(t, MULTIPLE) || nrows(t) == 0) return;
    set_selection(t, msg.send2(fbase.cls(fbase.NSINDEXSET), sel("indexSetWithIndexesInRange:"), 0, nrows(t)));
}
// Whether the delegate lets row r be selected (by the user).
bool may_select(u64 t, u64 r) {
    u64 d = delegate(t);
    if (d == 0) return true;
    if (is_outline(t)) {
        if (msg.responds(d, sel("outlineView:shouldSelectItem:"))) return (msg.send2(d, sel("outlineView:shouldSelectItem:"), t, item_at_row(t, r)) & 0xff) != 0;
        return true;
    }
    if (msg.responds(d, sel("tableView:shouldSelectRow:"))) return (msg.send2(d, sel("tableView:shouldSelectRow:"), t, r) & 0xff) != 0;
    return true;
}
bool may_change(u64 t) {
    u64 d = delegate(t);
    str<'static> m = is_outline(t) ? "selectionShouldChangeInOutlineView:" : "selectionShouldChangeInTableView:";
    if (d != 0 && msg.responds(d, sel(m))) return (msg.send1(d, sel(m), t) & 0xff) != 0;
    return true;
}
// The user's selection of row r: alone, extending from the anchor (shift)
// or toggled (command).
void user_select(u64 t, i64 r, bool shift, bool command) {
    if (!may_change(t)) return;
    u64 cur = selected(t);
    if (r < 0) {
        if (!flag(t, NO_EMPTY) && !shift && !command) set_selection(t, empty_set());
        return;
    }
    u64 row = u64(r);
    u64 m = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    // Command toggles: with single selection it can still deselect the
    // selected row.
    if (command && (flag(t, MULTIPLE) || row_selected(t, row))) {
        u64 x = msg.send1(m, sel("addIndexes:"), cur);
        if (row_selected(t, row)) {
            if (count_of_set(cur) > 1 || !flag(t, NO_EMPTY)) {
                u64 y = msg.send1(m, sel("removeIndex:"), row);
            }
        } else if (may_select(t, row)) {
            u64 y = msg.send1(m, sel("addIndex:"), row);
            seti(t, T_ANCHOR, r);
        }
    } else if (shift && flag(t, MULTIPLE) && geti(t, T_ANCHOR) >= 0) {
        i64 a = geti(t, T_ANCHOR);
        i64 lo = a < r ? a : r;
        i64 hi = a < r ? r : a;
        for (i64 k = lo; k <= hi; k++) {
            if (u64(k) < nrows(t) && may_select(t, u64(k))) {
                u64 y = msg.send1(m, sel("addIndex:"), u64(k));
            }
        }
    } else {
        if (!may_select(t, row)) {
            fbase.release(m);
            return;
        }
        u64 y = msg.send1(m, sel("addIndex:"), row);
        seti(t, T_ANCHOR, r);
    }
    set_selection(t, m);
    fbase.release(m);
}

// ---- input --------------------------------------------------------------------------------------

geometry.Point local(u64 v, u64 e) { return view.quasar_NSView_convertPointFromView(v, 0, event.location(e), 0); }
public extern "C" void quasar_NSTableView_mouseDown(u64 t, u64 cmd, u64 e) {
    geometry.Point p = local(t, e);
    i64 r = row_at_y(t, p.y);
    i64 c = col_at_x(t, p.x);
    seti(t, T_CLICKED_ROW, r);
    seti(t, T_CLICKED_COL, c);
    u64 w = view.window_of(t);
    if (w != 0) {
        u8 x = window.quasar_NSWindow_makeFirstResponder(w, 0, t);
    }
    // An outline row's disclosure triangle.
    if (is_outline(t) && r >= 0) {
        u64 item = item_at_row(t, u64(r));
        geometry.Rect tri = triangle_rect(t, i64(level_of_row(t, u64(r))), row_rect(t, u64(r)));
        if (expandable(t, item) && p.x >= tri.origin.x && p.x < tri.origin.x + tri.size.width) {
            bool all = (base.load64(e + event.E_FLAGS) & event.OPTION) != 0;
            if (is_expanded(t, item)) collapse(t, item, all);
            else expand(t, item, all);
            return;
        }
    }
    u64 flags = base.load64(e + event.E_FLAGS);
    user_select(t, r, (flags & event.SHIFT) != 0, (flags & event.COMMAND) != 0);
    refresh_selection(t);
    // A drag extends the selection (multiple selection).
    u64 a = application.app();
    if (a != 0 && r >= 0 && flag(t, MULTIPLE) && (flags & event.COMMAND) == 0) {
        u64 future = msg.send0(fbase.cls(fbase.NSDATE), sel("distantFuture"));
        u64 mask = (1 << event.LEFT_DRAGGED) | (1 << event.LEFT_UP);
        i64 last = r;
        while (true) {
            u64 n = application.quasar_NSApplication_nextEvent(a, 0, mask, future, application.tracking_mode(), 1);
            if (n == 0 || event.type_of(n) == event.LEFT_UP) break;
            i64 now = row_at_y(t, local(t, n).y);
            if (now >= 0 && now != last) {
                i64 anchor = geti(t, T_ANCHOR);
                user_select(t, now, true, false);
                seti(t, T_ANCHOR, anchor);
                last = now;
                view.display_if_needed(w);
            }
        }
    }
    // The action, or the double action on a double click.
    u64 target = msg.send0(t, sel("target"));
    u64 act = event.quasar_NSEvent_clickCount(e, 0) >= 2 && base.load64(t + T_DOUBLE) != 0 ? base.load64(t + T_DOUBLE) : msg.send0(t, sel("action"));
    if (act != 0 && a != 0) {
        u8 x = application.quasar_NSApplication_sendAction(a, 0, act, target, t);
    }
}
// The arrow keys move the selection; Home and End go to the ends.
public extern "C" void quasar_NSTableView_keyDown(u64 t, u64 cmd, u64 e) {
    u64 plain = event.quasar_NSEvent_charactersIgnoringModifiers(e, 0);
    u16 ch = plain != 0 && string.length(plain) > 0 ? string.at(plain, 0) : 0;
    u64 flags = base.load64(e + event.E_FLAGS);
    bool shift = (flags & event.SHIFT) != 0;
    i64 n = i64(nrows(t));
    i64 cur = quasar_NSTableView_selectedRow(t, 0);
    i64 lead = cur;
    if (shift && count_of_set(selected(t)) > 0) {
        i64 first = bitcast::<i64>(msg.send0(selected(t), sel("firstIndex")));
        lead = geti(t, T_ANCHOR) == first ? cur : first;
    }
    if ((ch == 97 || ch == 65) && (flags & event.COMMAND) != 0) {
        quasar_NSTableView_selectAll(t, 0, 0);
        return;
    }
    // Home and End scroll without selecting (scrollToBeginningOfDocument:,
    // scrollToEndOfDocument:).
    if (ch == 0xF729 || ch == 0xF72B) {
        if (n > 0) quasar_NSTableView_scrollRowToVisible(t, 0, ch == 0xF729 ? 0 : n - 1);
        return;
    }
    i64 to = -2;
    i64 step = 0;
    if (ch == 0xF701) {
        to = lead < 0 ? 0 : lead + 1;
        step = 1;
    } else if (ch == 0xF700) {
        to = lead < 0 ? n - 1 : lead - 1;
        step = -1;
    } else if (is_outline(t) && (ch == 0xF703 || ch == 0xF702) && cur >= 0) {
        u64 item = item_at_row(t, u64(cur));
        if (ch == 0xF703) {
            if (expandable(t, item) && !is_expanded(t, item)) expand(t, item, (flags & event.OPTION) != 0);
        } else if (expandable(t, item) && is_expanded(t, item)) {
            collapse(t, item, (flags & event.OPTION) != 0);
        } else {
            i64 pr = quasar_NSOutlineView_rowForItem(t, 0, parent_of(t, item));
            if (pr >= 0) user_select(t, pr, false, false);
            quasar_NSTableView_scrollRowToVisible(t, 0, pr);
        }
        return;
    }
    if (to == -2) {
        view.quasar_NSResponder_forward(t, cmd, e);
        return;
    }
    if (n == 0) return;
    // Rows the delegate refuses are passed over.
    while (to >= 0 && to < n && !may_select(t, u64(to))) to += step;
    if (to < 0 || to >= n) return;
    if (shift && flag(t, MULTIPLE)) {
        i64 anchor = geti(t, T_ANCHOR);
        user_select(t, to, true, false);
        seti(t, T_ANCHOR, anchor);
    } else {
        user_select(t, to, false, false);
    }
    quasar_NSTableView_scrollRowToVisible(t, 0, to);
}
public extern "C" u8 quasar_NSTableView_becomeFirstResponder(u64 t, u64 cmd) {
    set_flag(t, FOCUSED, true);
    refresh_selection(t);
    return 1;
}
public extern "C" u8 quasar_NSTableView_resignFirstResponder(u64 t, u64 cmd) {
    set_flag(t, FOCUSED, false);
    refresh_selection(t);
    return 1;
}

// ---- drawing ------------------------------------------------------------------------------------

public extern "C" void quasar_NSTableView_drawRect(u64 t, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    control.fill_color(g, quasar_NSTableView_backgroundColor(t, 0));
    bitmap.quasar_CGContextFillRect(g, dirty);
    u64 grid = base.load64(t + T_GRID);
    if (grid == 0) return;
    control.stroke(g, control.P_BORDER);
    bitmap.quasar_CGContextSetLineWidth(g, 1.0);
    bitmap.quasar_CGContextBeginPath(g);
    if ((grid & GRID_VERTICAL) != 0) {
        f64 x = 0.0;
        for (u64 i = 0; i < ncols(t); i++) {
            x += col_unit(t, i);
            if (x >= dirty.origin.x && x <= dirty.origin.x + dirty.size.width + 1.0) {
                bitmap.quasar_CGContextMoveToPoint(g, x - 0.5, dirty.origin.y);
                bitmap.quasar_CGContextAddLineToPoint(g, x - 0.5, minf(dirty.origin.y + dirty.size.height, rows_height(t)));
            }
        }
    }
    if ((grid & GRID_HORIZONTAL) != 0 && nrows(t) > 0) {
        i64 a = row_at_y(t, maxf(0.0, dirty.origin.y));
        i64 b = row_at_y(t, minf(dirty.origin.y + dirty.size.height, rows_height(t)) - 0.000001);
        if (a >= 0 && b >= a) {
            for (i64 r = a; r <= b; r++) {
                f64 y = row_top(t, u64(r) + 1) - 0.5;
                bitmap.quasar_CGContextMoveToPoint(g, dirty.origin.x, y);
                bitmap.quasar_CGContextAddLineToPoint(g, dirty.origin.x + dirty.size.width, y);
            }
        }
    }
    bitmap.quasar_CGContextStrokePath(g);
}

// ---- NSTableHeaderView --------------------------------------------------------------------------
//
// After NSView: +0 the table (not retained).
constexpr u64 H_TABLE = 240;
constexpr u32 HEADER_SIZE = 248;
void header_changed(u64 t) {
    if (t == 0) return;
    u64 h = base.load64(t + T_HEADER);
    if (h != 0) view.quasar_NSView_setNeedsDisplay(h, 0, 1);
}
public extern "C" u64 quasar_NSTableHeaderView_tableView(u64 h, u64 cmd) { return base.load64(h + H_TABLE); }
public extern "C" void quasar_NSTableHeaderView_setTableView(u64 h, u64 cmd, u64 t) { base.store64(h + H_TABLE, t); }
public extern "C" u8 quasar_NSTableHeaderView_isFlipped(u64 h, u64 cmd) { return 1; }
public extern "C" i64 quasar_NSTableHeaderView_columnAtPoint(u64 h, u64 cmd, geometry.Point p) {
    u64 t = base.load64(h + H_TABLE);
    return t == 0 ? -1 : col_at_x(t, p.x);
}
public extern "C" void quasar_NSTableHeaderView_headerRectOfColumn(u64 out, u64 h, u64 cmd, i64 c) {
    u64 t = base.load64(h + H_TABLE);
    geometry.Rect x = rect(0.0, 0.0, 0.0, 0.0);
    if (t != 0 && c >= 0 && u64(c) < ncols(t)) x = rect(col_left(t, u64(c)), 0.0, col_unit(t, u64(c)), view.bounds(h).size.height);
    unsafe { base.copy(out, u64(addr(&x)), 32); }
}
// The sort descriptor a column shows (its key first in the table's), and
// whether it ascends.
i64 sort_state(u64 t, u64 col) {
    u64 proto = base.load64(col + K_SORT);
    u64 sd = base.load64(t + T_SORT);
    if (proto == 0 || count_of(sd) == 0) return 0;
    u64 first = at(sd, 0);
    if (!object.equal(msg.send0(first, sel("key")), msg.send0(proto, sel("key")))) return 0;
    return msg.send0_bool(first, sel("ascending")) ? 1 : -1;
}
public extern "C" void quasar_NSTableHeaderView_drawRect(u64 h, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    u64 t = base.load64(h + H_TABLE);
    if (g == 0) return;
    geometry.Rect b = view.bounds(h);
    control.fill(g, control.P_CONTROL);
    bitmap.quasar_CGContextFillRect(g, b);
    control.stroke(g, control.P_BORDER);
    bitmap.quasar_CGContextSetLineWidth(g, 1.0);
    bitmap.quasar_CGContextBeginPath(g);
    bitmap.quasar_CGContextMoveToPoint(g, b.origin.x, b.size.height - 0.5);
    bitmap.quasar_CGContextAddLineToPoint(g, b.origin.x + b.size.width, b.size.height - 0.5);
    bitmap.quasar_CGContextStrokePath(g);
    if (t == 0) return;
    u64 font = textkit.quasar_NSFont_systemFontOfSize(0, 0, 12.0);
    f64 x = 0.0;
    for (u64 i = 0; i < ncols(t); i++) {
        u64 col = col_at(t, i);
        f64 w = col_unit(t, i);
        if (w <= 0.0) continue;
        // The separator, the title, the sort indicator.
        control.stroke(g, control.P_BORDER);
        bitmap.quasar_CGContextBeginPath(g);
        bitmap.quasar_CGContextMoveToPoint(g, x + w - 0.5, 5.0);
        bitmap.quasar_CGContextAddLineToPoint(g, x + w - 0.5, b.size.height - 5.0);
        bitmap.quasar_CGContextStrokePath(g);
        i64 st = sort_state(t, col);
        f64 room = st != 0 ? 16.0 : 0.0;
        control.draw_text(base.load64(col + K_TITLE), font, nscolor.system_color(control.P_SECONDARY), rect(x + 6.0, 0.0, maxf(0.0, w - 12.0 - room), b.size.height), 0);
        if (st != 0) {
            f64 cx = x + w - 12.0;
            f64 cy = b.size.height / 2.0;
            control.stroke(g, control.P_SECONDARY);
            bitmap.quasar_CGContextSetLineWidth(g, 1.5);
            bitmap.quasar_CGContextBeginPath(g);
            f64 d = st > 0 ? -1.0 : 1.0;
            bitmap.quasar_CGContextMoveToPoint(g, cx - 4.0, cy - 2.0 * d);
            bitmap.quasar_CGContextAddLineToPoint(g, cx, cy + 2.0 * d);
            bitmap.quasar_CGContextAddLineToPoint(g, cx + 4.0, cy - 2.0 * d);
            bitmap.quasar_CGContextStrokePath(g);
            bitmap.quasar_CGContextSetLineWidth(g, 1.0);
        }
        x += w;
    }
}
// A click on a column: the delegate hears of it; a sortable column becomes
// the first sort descriptor (reversed when it already was).
public extern "C" void quasar_NSTableHeaderView_mouseDown(u64 h, u64 cmd, u64 e) {
    u64 t = base.load64(h + H_TABLE);
    if (t == 0) return;
    geometry.Point p = local(h, e);
    i64 c = col_at_x(t, p.x);
    if (c < 0) return;
    u64 col = col_at(t, u64(c));
    u64 d = delegate(t);
    str<'static> m1 = is_outline(t) ? "outlineView:mouseDownInHeaderOfTableColumn:" : "tableView:mouseDownInHeaderOfTableColumn:";
    if (d != 0 && msg.responds(d, sel(m1))) {
        u64 x = msg.send2(d, sel(m1), t, col);
    }
    u64 proto = base.load64(col + K_SORT);
    if (proto != 0) {
        u64 old = base.load64(t + T_SORT);
        u64 key = msg.send0(proto, sel("key"));
        u64 first = proto;
        if (sort_state(t, col) != 0) first = msg.send0(at(old, 0), sel("reversedSortDescriptor"));
        u64 n = new_of(fbase.NSMUTABLEARRAY);
        u64 x = msg.send1(n, msg.get(msg.ADD_OBJECT), first);
        for (u64 i = 0; i < count_of(old); i++) {
            u64 sd = at(old, i);
            if (!object.equal(msg.send0(sd, sel("key")), key)) {
                u64 y = msg.send1(n, msg.get(msg.ADD_OBJECT), sd);
            }
        }
        quasar_NSTableView_setSortDescriptors(t, 0, n);
        fbase.release(n);
    }
    str<'static> m2 = is_outline(t) ? "outlineView:didClickTableColumn:" : "tableView:didClickTableColumn:";
    if (d != 0 && msg.responds(d, sel(m2))) {
        u64 x = msg.send2(d, sel(m2), t, col);
    }
}

// ---- NSOutlineView ------------------------------------------------------------------------------
//
// After NSTableView: +0 the rows' items (an NSMutableArray; NSNull for
// nil), +8 their levels (an NSMutableArray of NSNumber), +16 the expanded
// items (an NSMutableArray, compared by identity), +24 the outline column
// (not retained), +32 the indentation per level.
constexpr u64 O_ITEMS = 432;
constexpr u64 O_LEVELS = 440;
constexpr u64 O_EXPANDED = 448;
constexpr u64 O_COLUMN = 456;
constexpr u64 O_INDENT = 464;
constexpr u32 OUTLINE_SIZE = 472;
constexpr f64 TRIANGLE = 16.0;

public extern "C" u64 quasar_NSOutlineView_initWithFrame(u64 t, u64 cmd, geometry.Rect r) {
    u64 x = quasar_NSTableView_initWithFrame(t, cmd, r);
    base.store64(t + O_ITEMS, new_of(fbase.NSMUTABLEARRAY));
    base.store64(t + O_LEVELS, new_of(fbase.NSMUTABLEARRAY));
    base.store64(t + O_EXPANDED, new_of(fbase.NSMUTABLEARRAY));
    setf(t, O_INDENT, 16.0);
    return t;
}
public extern "C" void quasar_NSOutlineView_dealloc(u64 t, u64 cmd) {
    swap_retained(t, O_ITEMS, 0);
    swap_retained(t, O_LEVELS, 0);
    swap_retained(t, O_EXPANDED, 0);
    quasar_NSTableView_dealloc(t, cmd);
}
u64 null_obj() { return msg.send0(fbase.cls(fbase.NSNULL), sel("null")); }
u64 boxed(u64 item) { return item == 0 ? null_obj() : item; }
u64 unboxed(u64 o) { return o == null_obj() ? 0 : o; }
u64 outline_column(u64 t) { return is_outline(t) ? base.load64(t + O_COLUMN) : 0; }
public u64 item_at_row(u64 t, u64 r) {
    u64 a = base.load64(t + O_ITEMS);
    return r < count_of(a) ? unboxed(at(a, r)) : 0;
}
u64 level_of_row(u64 t, u64 r) {
    u64 a = base.load64(t + O_LEVELS);
    return r < count_of(a) ? u64(number.int_value(at(a, r))) : 0;
}
geometry.Rect triangle_rect(u64 t, i64 level, geometry.Rect row) {
    u64 oc = base.load64(t + O_COLUMN);
    f64 x = 0.0;
    for (u64 i = 0; i < ncols(t); i++) {
        if (col_at(t, i) == oc) {
            x = col_left(t, i);
            break;
        }
    }
    x += getf(t, T_SPACE_W) / 2.0 + f64(level) * getf(t, O_INDENT);
    return rect(x, row.origin.y, TRIANGLE, row.size.height);
}
bool is_expanded(u64 t, u64 item) {
    u64 e = base.load64(t + O_EXPANDED);
    return msg.send1(e, sel("indexOfObjectIdenticalTo:"), boxed(item)) != NOT_FOUND;
}
bool expandable(u64 t, u64 item) {
    u64 s = source(t);
    if (s == 0 || !msg.responds(s, sel("outlineView:isItemExpandable:"))) return false;
    return (msg.send2(s, sel("outlineView:isItemExpandable:"), t, item) & 0xff) != 0;
}
u64 nchildren(u64 t, u64 item) {
    u64 s = source(t);
    if (s == 0 || !msg.responds(s, sel("outlineView:numberOfChildrenOfItem:"))) return 0;
    i64 n = bitcast::<i64>(msg.send2(s, sel("outlineView:numberOfChildrenOfItem:"), t, item));
    return n < 0 ? 0 : u64(n);
}
u64 child(u64 t, u64 i, u64 item) { return msg.send3(source(t), sel("outlineView:child:ofItem:"), t, i, item); }
// Adds item's visible descendants at level.
void flatten(u64 t, u64 item, u64 level, u32 depth) {
    if (depth > 100) return;
    u64 items = base.load64(t + O_ITEMS);
    u64 levels = base.load64(t + O_LEVELS);
    u64 n = nchildren(t, item);
    for (u64 i = 0; i < n; i++) {
        u64 c = child(t, i, item);
        u64 x = msg.send1(items, msg.get(msg.ADD_OBJECT), boxed(c));
        u64 num = number.make_int(i64(level));
        u64 y = msg.send1(levels, msg.get(msg.ADD_OBJECT), num);
        object.release(num);
        if (is_expanded(t, c) && expandable(t, c)) flatten(t, c, level + 1, depth + 1);
    }
}
void rebuild_items(u64 t) {
    u64 items = base.load64(t + O_ITEMS);
    u64 levels = base.load64(t + O_LEVELS);
    u64 x = msg.send0(items, sel("removeAllObjects"));
    u64 y = msg.send0(levels, sel("removeAllObjects"));
    if (source(t) != 0) flatten(t, 0, 0, 0);
}
public extern "C" u64 quasar_NSOutlineView_itemAtRow(u64 t, u64 cmd, i64 r) { return r < 0 ? 0 : item_at_row(t, u64(r)); }
public extern "C" i64 quasar_NSOutlineView_rowForItem(u64 t, u64 cmd, u64 item) {
    if (item == 0) return -1;
    u64 i = msg.send1(base.load64(t + O_ITEMS), sel("indexOfObjectIdenticalTo:"), item);
    return i == NOT_FOUND ? -1 : i64(i);
}
public extern "C" i64 quasar_NSOutlineView_levelForRow(u64 t, u64 cmd, i64 r) {
    if (r < 0 || u64(r) >= nrows(t)) return -1;
    return i64(level_of_row(t, u64(r)));
}
public extern "C" i64 quasar_NSOutlineView_levelForItem(u64 t, u64 cmd, u64 item) {
    i64 r = quasar_NSOutlineView_rowForItem(t, 0, item);
    return r < 0 ? -1 : i64(level_of_row(t, u64(r)));
}
// The parent: the nearest row above at a lower level (nil at level 0).
u64 parent_of(u64 t, u64 item) {
    i64 r = quasar_NSOutlineView_rowForItem(t, 0, item);
    if (r < 0) return 0;
    u64 l = level_of_row(t, u64(r));
    i64 k = r - 1;
    while (k >= 0) {
        if (level_of_row(t, u64(k)) < l) return item_at_row(t, u64(k));
        k--;
    }
    return 0;
}
public extern "C" u64 quasar_NSOutlineView_parentForItem(u64 t, u64 cmd, u64 item) { return parent_of(t, item); }
public extern "C" u8 quasar_NSOutlineView_isItemExpanded(u64 t, u64 cmd, u64 item) { return item == 0 || is_expanded(t, item) ? 1 : 0; }
public extern "C" u8 quasar_NSOutlineView_isExpandable(u64 t, u64 cmd, u64 item) { return expandable(t, item) ? 1 : 0; }
public extern "C" u64 quasar_NSOutlineView_outlineTableColumn(u64 t, u64 cmd) { return base.load64(t + O_COLUMN); }
public extern "C" void quasar_NSOutlineView_setOutlineTableColumn(u64 t, u64 cmd, u64 c) {
    base.store64(t + O_COLUMN, c);
    layout_rows(t, true);
}
public extern "C" f64 quasar_NSOutlineView_indentationPerLevel(u64 t, u64 cmd) { return getf(t, O_INDENT); }
public extern "C" void quasar_NSOutlineView_setIndentationPerLevel(u64 t, u64 cmd, f64 d) {
    setf(t, O_INDENT, maxf(0.0, d));
    layout_rows(t, true);
}
// Sends a will/did notification and the delegate's method.
void outline_note(u64 t, u32 which, u64 item) {
    u64 info = msg.send2(fbase.cls(fbase.NSDICTIONARY), sel("dictionaryWithObject:forKey:"), boxed(item), str_at(6));
    u64 note = fnotify.make_note(str_at(which), t, info);
    str<'static> m = "outlineViewItemWillExpand:";
    if (which == 3) m = "outlineViewItemDidExpand:";
    else if (which == 4) m = "outlineViewItemWillCollapse:";
    else if (which == 5) m = "outlineViewItemDidCollapse:";
    u64 d = delegate(t);
    if (d != 0 && msg.responds(d, sel(m))) {
        u64 x = msg.send1(d, sel(m), note);
    }
    fnotify.post_name(str_at(which), t, info);
    object.release(note);
}
// The selection kept on the same items across a change of the rows.
u64 selected_items(u64 t) {
    u64 a = new_of(fbase.NSMUTABLEARRAY);
    u64 s = selected(t);
    u64 i = msg.send0(s, sel("firstIndex"));
    while (i != NOT_FOUND) {
        u64 x = msg.send1(a, msg.get(msg.ADD_OBJECT), boxed(item_at_row(t, i)));
        i = msg.send1(s, sel("indexGreaterThanIndex:"), i);
    }
    return a;
}
void reselect(u64 t, u64 items) {
    u64 m = msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), msg.get(msg.ALLOC)), msg.get(msg.INIT));
    for (u64 k = 0; k < count_of(items); k++) {
        i64 r = quasar_NSOutlineView_rowForItem(t, 0, unboxed(at(items, k)));
        if (r >= 0) {
            u64 x = msg.send1(m, sel("addIndex:"), u64(r));
        }
    }
    u64 cur = selected(t);
    bool same_rows = msg.send1_bool(cur, sel("isEqualToIndexSet:"), m);
    if (!same_rows) {
        // The rows moved but the items are the same: no notification
        // unless an item went away.
        bool lost = count_of_set(m) != count_of(items);
        if (lost) {
            set_selection(t, m);
        } else {
            u64 n = msg.send1(msg.send0(fbase.cls(fbase.NSMUTABLEINDEXSET), msg.get(msg.ALLOC)), sel("initWithIndexSet:"), m);
            swap_retained(t, T_SELECTED, n);
            fbase.release(n);
        }
    }
    fbase.release(m);
}
void rows_changed(u64 t, u64 kept) {
    count_rows(t);
    reselect(t, kept);
    drop_all_rows(t);
    retile(t);
    view.quasar_NSView_setNeedsDisplay(t, 0, 1);
}
// The items expanded or collapsed by one call: their did-notifications
// are posted once the rows are rebuilt (so an observer sees the new rows).
static u64 PENDING = 0;
void pend(u64 t, u64 item) {
    unsafe {
        if (PENDING == 0) PENDING = new_of(fbase.NSMUTABLEARRAY);
        u64 x = msg.send1(PENDING, msg.get(msg.ADD_OBJECT), boxed(item));
    }
}
// Posts the pending did-notifications (which is 3 or 5), from the
// count `from` on (calls nest when an observer expands another item).
void post_pending(u64 t, u64 from, u32 which) {
    u64 p = 0;
    unsafe { p = PENDING; }
    if (p == 0) return;
    u64 batch = msg.send1(fbase.cls(fbase.NSMUTABLEARRAY), sel("arrayWithArray:"), p);
    while (count_of(p) > from) {
        u64 x = msg.send0(p, sel("removeLastObject"));
    }
    for (u64 i = from; i < count_of(batch); i++) outline_note(t, which, unboxed(at(batch, i)));
}
u64 pending_count() {
    u64 n = 0;
    unsafe { n = PENDING == 0 ? 0 : count_of(PENDING); }
    return n;
}
void expand_one(u64 t, u64 item, bool all, u32 depth) {
    if (depth > 100 || !expandable(t, item)) return;
    if (!is_expanded(t, item)) {
        u64 d = delegate(t);
        if (d != 0 && msg.responds(d, sel("outlineView:shouldExpandItem:")) && (msg.send2(d, sel("outlineView:shouldExpandItem:"), t, item) & 0xff) == 0) return;
        outline_note(t, 2, item);
        u64 x = msg.send1(base.load64(t + O_EXPANDED), msg.get(msg.ADD_OBJECT), boxed(item));
        pend(t, item);
    }
    if (all) {
        u64 n = nchildren(t, item);
        for (u64 i = 0; i < n; i++) expand_one(t, child(t, i, item), true, depth + 1);
    }
}
void expand(u64 t, u64 item, bool all) {
    u64 from = pending_count();
    u64 kept = selected_items(t);
    if (item == 0) {
        u64 n = nchildren(t, 0);
        for (u64 i = 0; i < n; i++) expand_one(t, child(t, i, 0), all, 0);
    } else {
        expand_one(t, item, all, 0);
    }
    rows_changed(t, kept);
    fbase.release(kept);
    post_pending(t, from, 3);
}
void collapse_one(u64 t, u64 item, bool all, u32 depth) {
    if (depth > 100) return;
    if (all) {
        u64 n = expandable(t, item) ? nchildren(t, item) : 0;
        for (u64 i = 0; i < n; i++) collapse_one(t, child(t, i, item), true, depth + 1);
    }
    if (!is_expanded(t, item)) return;
    u64 d = delegate(t);
    if (d != 0 && msg.responds(d, sel("outlineView:shouldCollapseItem:")) && (msg.send2(d, sel("outlineView:shouldCollapseItem:"), t, item) & 0xff) == 0) return;
    outline_note(t, 4, item);
    u64 x = msg.send1(base.load64(t + O_EXPANDED), sel("removeObjectIdenticalTo:"), boxed(item));
    pend(t, item);
}
void collapse(u64 t, u64 item, bool all) {
    u64 from = pending_count();
    u64 kept = selected_items(t);
    if (item == 0) {
        u64 n = nchildren(t, 0);
        for (u64 i = 0; i < n; i++) collapse_one(t, child(t, i, 0), all, 0);
    } else {
        collapse_one(t, item, all, 0);
    }
    rows_changed(t, kept);
    fbase.release(kept);
    post_pending(t, from, 5);
}
public extern "C" void quasar_NSOutlineView_expandItem(u64 t, u64 cmd, u64 item) { expand(t, item, false); }
public extern "C" void quasar_NSOutlineView_expandItemChildren(u64 t, u64 cmd, u64 item, u8 all) { expand(t, item, all != 0); }
public extern "C" void quasar_NSOutlineView_collapseItem(u64 t, u64 cmd, u64 item) { collapse(t, item, false); }
public extern "C" void quasar_NSOutlineView_collapseItemChildren(u64 t, u64 cmd, u64 item, u8 all) { collapse(t, item, all != 0); }
public extern "C" void quasar_NSOutlineView_reloadData(u64 t, u64 cmd) {
    u64 kept = selected_items(t);
    rows_changed(t, kept);
    fbase.release(kept);
}
public extern "C" void quasar_NSOutlineView_reloadItem(u64 t, u64 cmd, u64 item) { quasar_NSOutlineView_reloadData(t, 0); }
public extern "C" void quasar_NSOutlineView_reloadItemChildren(u64 t, u64 cmd, u64 item, u8 children) { quasar_NSOutlineView_reloadData(t, 0); }

// ---- exports and installation -----------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES + NSTRINGS - 1;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSTableColumn";
        case 1: return "_OBJC_CLASS_$_NSTableCellView";
        case 2: return "_OBJC_CLASS_$_NSTableRowView";
        case 3: return "_OBJC_CLASS_$_NSTableHeaderView";
        case 4: return "_OBJC_CLASS_$_NSTableView";
        case 5: return "_OBJC_CLASS_$_NSOutlineView";
        case 6: return "_OBJC_METACLASS_$_NSTableColumn";
        case 7: return "_OBJC_METACLASS_$_NSTableCellView";
        case 8: return "_OBJC_METACLASS_$_NSTableRowView";
        case 9: return "_OBJC_METACLASS_$_NSTableHeaderView";
        case 10: return "_OBJC_METACLASS_$_NSTableView";
        case 11: return "_OBJC_METACLASS_$_NSOutlineView";
        case 12: return "_NSTableViewSelectionDidChangeNotification";
        case 13: return "_NSOutlineViewSelectionDidChangeNotification";
        case 14: return "_NSOutlineViewItemWillExpandNotification";
        case 15: return "_NSOutlineViewItemDidExpandNotification";
        case 16: return "_NSOutlineViewItemWillCollapseNotification";
        case 17: return "_NSOutlineViewItemDidCollapseNotification";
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
    u64 nv = view.view_class();
    u64 tc = fbase.define("NSTableColumn", root, 0, COLUMN_SIZE);
    u64 cv = fbase.define("NSTableCellView", nv, 0, CELL_VIEW_SIZE);
    u64 rv = fbase.define("NSTableRowView", nv, 0, ROW_VIEW_SIZE);
    u64 hv = fbase.define("NSTableHeaderView", nv, 0, HEADER_SIZE);
    u64 tv = fbase.define("NSTableView", control.cls(control.C_CONTROL), 0, TABLE_SIZE);
    u64 ov = fbase.define("NSOutlineView", tv, 0, OUTLINE_SIZE);
    unsafe {
        CLS[0] = tc;
        CLS[1] = cv;
        CLS[2] = rv;
        CLS[3] = hv;
        CLS[4] = tv;
        CLS[5] = ov;
    }

    // NSTableColumn.
    fbase.im(tc, "init", "@16@0:8", base.fn_addr(quasar_NSTableColumn_init));
    fbase.im(tc, "initWithIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSTableColumn_initWithIdentifier));
    fbase.im(tc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTableColumn_dealloc));
    getset(tc, "identifier", "setIdentifier:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableColumn_identifier), base.fn_addr(quasar_NSTableColumn_setIdentifier));
    getset(tc, "title", "setTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableColumn_title), base.fn_addr(quasar_NSTableColumn_setTitle));
    getset(tc, "width", "setWidth:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSTableColumn_width), base.fn_addr(quasar_NSTableColumn_setWidth));
    getset(tc, "minWidth", "setMinWidth:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSTableColumn_minWidth), base.fn_addr(quasar_NSTableColumn_setMinWidth));
    getset(tc, "maxWidth", "setMaxWidth:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSTableColumn_maxWidth), base.fn_addr(quasar_NSTableColumn_setMaxWidth));
    getset(tc, "isHidden", "setHidden:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableColumn_isHidden), base.fn_addr(quasar_NSTableColumn_setHidden));
    getset(tc, "tableView", "setTableView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableColumn_tableView), base.fn_addr(quasar_NSTableColumn_setTableView));
    getset(tc, "sortDescriptorPrototype", "setSortDescriptorPrototype:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableColumn_sortPrototype), base.fn_addr(quasar_NSTableColumn_setSortPrototype));
    getset(tc, "isEditable", "setEditable:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableColumn_isEditable), base.fn_addr(quasar_NSTableColumn_setEditable));
    getset(tc, "resizingMask", "setResizingMask:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSTableColumn_resizingMask), base.fn_addr(quasar_NSTableColumn_setResizingMask));
    getset(tc, "headerToolTip", "setHeaderToolTip:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableColumn_headerToolTip), base.fn_addr(quasar_NSTableColumn_setHeaderToolTip));

    // NSTableCellView.
    fbase.im(cv, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTableCellView_dealloc));
    getset(cv, "objectValue", "setObjectValue:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableCellView_objectValue), base.fn_addr(quasar_NSTableCellView_setObjectValue));
    getset(cv, "textField", "setTextField:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableCellView_textField), base.fn_addr(quasar_NSTableCellView_setTextField));
    getset(cv, "imageView", "setImageView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableCellView_imageView), base.fn_addr(quasar_NSTableCellView_setImageView));
    getset(cv, "backgroundStyle", "setBackgroundStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSTableCellView_backgroundStyle), base.fn_addr(quasar_NSTableCellView_setBackgroundStyle));

    // NSTableRowView.
    fbase.im(rv, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTableRowView_dealloc));
    getset(rv, "isSelected", "setSelected:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableRowView_isSelected), base.fn_addr(quasar_NSTableRowView_setSelected));
    getset(rv, "isEmphasized", "setEmphasized:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableRowView_isEmphasized), base.fn_addr(quasar_NSTableRowView_setEmphasized));
    getset(rv, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableRowView_backgroundColor), base.fn_addr(quasar_NSTableRowView_setBackgroundColor));
    getset(rv, "selectionHighlightStyle", "setSelectionHighlightStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSTableRowView_selectionHighlightStyle), base.fn_addr(quasar_NSTableRowView_setSelectionHighlightStyle));
    fbase.im(rv, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSTableRowView_isFlipped));
    fbase.im(rv, "drawBackgroundInRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTableRowView_drawBackgroundInRect));
    fbase.im(rv, "drawSelectionInRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTableRowView_drawSelectionInRect));
    fbase.im(rv, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTableRowView_drawRect));

    // NSTableHeaderView.
    getset(hv, "tableView", "setTableView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableHeaderView_tableView), base.fn_addr(quasar_NSTableHeaderView_setTableView));
    fbase.im(hv, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSTableHeaderView_isFlipped));
    fbase.im(hv, "columnAtPoint:", "q32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSTableHeaderView_columnAtPoint));
    fbase.im(hv, "headerRectOfColumn:", "{CGRect={CGPoint=dd}{CGSize=dd}}24@0:8q16", base.fn_addr(quasar_NSTableHeaderView_headerRectOfColumn));
    fbase.im(hv, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTableHeaderView_drawRect));
    fbase.im(hv, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSTableHeaderView_mouseDown));

    // NSTableView.
    fbase.im(tv, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTableView_initWithFrame));
    fbase.im(tv, "dealloc", "v16@0:8", base.fn_addr(quasar_NSTableView_dealloc));
    fbase.im(tv, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSTableView_isFlipped));
    fbase.im(tv, "acceptsFirstResponder", "c16@0:8", base.fn_addr(quasar_NSTableView_acceptsFirstResponder));
    fbase.im(tv, "becomeFirstResponder", "c16@0:8", base.fn_addr(quasar_NSTableView_becomeFirstResponder));
    fbase.im(tv, "resignFirstResponder", "c16@0:8", base.fn_addr(quasar_NSTableView_resignFirstResponder));
    fbase.im(tv, "_quasarVisibleRectChanged", "v16@0:8", base.fn_addr(quasar_NSTableView_visibleChanged));
    fbase.im(tv, "viewDidMoveToSuperview", "v16@0:8", base.fn_addr(quasar_NSTableView_viewDidMoveToSuperview));
    fbase.im(tv, "viewDidMoveToWindow", "v16@0:8", base.fn_addr(quasar_NSTableView_viewDidMoveToWindow));
    fbase.im(tv, "tile", "v16@0:8", base.fn_addr(quasar_NSTableView_tile));
    getset(tv, "dataSource", "setDataSource:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableView_dataSource), base.fn_addr(quasar_NSTableView_setDataSource));
    getset(tv, "delegate", "setDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableView_delegate), base.fn_addr(quasar_NSTableView_setDelegate));
    fbase.im(tv, "reloadData", "v16@0:8", base.fn_addr(quasar_NSTableView_reloadData));
    fbase.im(tv, "noteNumberOfRowsChanged", "v16@0:8", base.fn_addr(quasar_NSTableView_noteNumberOfRowsChanged));
    fbase.im(tv, "reloadDataForRowIndexes:columnIndexes:", "v32@0:8@16@24", base.fn_addr(quasar_NSTableView_reloadRowsColumns));
    fbase.im(tv, "noteHeightOfRowsWithIndexesChanged:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_noteHeightOfRowsChanged));
    fbase.im(tv, "numberOfRows", "q16@0:8", base.fn_addr(quasar_NSTableView_numberOfRows));
    fbase.im(tv, "numberOfColumns", "q16@0:8", base.fn_addr(quasar_NSTableView_numberOfColumns));
    fbase.im(tv, "tableColumns", "@16@0:8", base.fn_addr(quasar_NSTableView_tableColumns));
    fbase.im(tv, "addTableColumn:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_addTableColumn));
    fbase.im(tv, "removeTableColumn:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_removeTableColumn));
    fbase.im(tv, "moveColumn:toColumn:", "v32@0:8q16q24", base.fn_addr(quasar_NSTableView_moveColumn));
    fbase.im(tv, "columnWithIdentifier:", "q24@0:8@16", base.fn_addr(quasar_NSTableView_columnWithIdentifier));
    fbase.im(tv, "tableColumnWithIdentifier:", "@24@0:8@16", base.fn_addr(quasar_NSTableView_tableColumnWithIdentifier));
    getset(tv, "rowHeight", "setRowHeight:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSTableView_rowHeight), base.fn_addr(quasar_NSTableView_setRowHeight));
    getset(tv, "intercellSpacing", "setIntercellSpacing:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSTableView_intercellSpacing), base.fn_addr(quasar_NSTableView_setIntercellSpacing));
    getset(tv, "gridStyleMask", "setGridStyleMask:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSTableView_gridStyleMask), base.fn_addr(quasar_NSTableView_setGridStyleMask));
    getset(tv, "usesAlternatingRowBackgroundColors", "setUsesAlternatingRowBackgroundColors:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableView_usesAlternating), base.fn_addr(quasar_NSTableView_setUsesAlternating));
    getset(tv, "allowsMultipleSelection", "setAllowsMultipleSelection:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableView_allowsMultipleSelection), base.fn_addr(quasar_NSTableView_setAllowsMultipleSelection));
    getset(tv, "allowsEmptySelection", "setAllowsEmptySelection:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableView_allowsEmptySelection), base.fn_addr(quasar_NSTableView_setAllowsEmptySelection));
    getset(tv, "allowsColumnSelection", "setAllowsColumnSelection:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSTableView_allowsColumnSelection), base.fn_addr(quasar_NSTableView_setAllowsColumnSelection));
    getset(tv, "style", "setStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSTableView_style), base.fn_addr(quasar_NSTableView_setStyle));
    fbase.im(tv, "effectiveStyle", "q16@0:8", base.fn_addr(quasar_NSTableView_effectiveStyle));
    getset(tv, "selectionHighlightStyle", "setSelectionHighlightStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSTableView_highlightStyle), base.fn_addr(quasar_NSTableView_setHighlightStyle));
    getset(tv, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableView_backgroundColor), base.fn_addr(quasar_NSTableView_setBackgroundColor));
    getset(tv, "headerView", "setHeaderView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableView_headerView), base.fn_addr(quasar_NSTableView_setHeaderView));
    getset(tv, "doubleAction", "setDoubleAction:", ":16@0:8", "v24@0:8:16", base.fn_addr(quasar_NSTableView_doubleAction), base.fn_addr(quasar_NSTableView_setDoubleAction));
    getset(tv, "sortDescriptors", "setSortDescriptors:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSTableView_sortDescriptors), base.fn_addr(quasar_NSTableView_setSortDescriptors));
    fbase.im(tv, "clickedRow", "q16@0:8", base.fn_addr(quasar_NSTableView_clickedRow));
    fbase.im(tv, "clickedColumn", "q16@0:8", base.fn_addr(quasar_NSTableView_clickedColumn));
    fbase.im(tv, "rectOfRow:", "{CGRect={CGPoint=dd}{CGSize=dd}}24@0:8q16", base.fn_addr(quasar_NSTableView_rectOfRow));
    fbase.im(tv, "rectOfColumn:", "{CGRect={CGPoint=dd}{CGSize=dd}}24@0:8q16", base.fn_addr(quasar_NSTableView_rectOfColumn));
    fbase.im(tv, "frameOfCellAtColumn:row:", "{CGRect={CGPoint=dd}{CGSize=dd}}32@0:8q16q24", base.fn_addr(quasar_NSTableView_frameOfCell));
    fbase.im(tv, "rowAtPoint:", "q32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSTableView_rowAtPoint));
    fbase.im(tv, "columnAtPoint:", "q32@0:8{CGPoint=dd}16", base.fn_addr(quasar_NSTableView_columnAtPoint));
    fbase.im(tv, "rowsInRect:", "{_NSRange=QQ}48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTableView_rowsInRect));
    fbase.im(tv, "makeViewWithIdentifier:owner:", "@32@0:8@16@24", base.fn_addr(quasar_NSTableView_makeViewWithIdentifier));
    fbase.im(tv, "_quasarSetBoundContent:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_setBoundContent));
    fbase.im(tv, "_quasarSetBoundSelection:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_setBoundSelection));
    fbase.im(tv, "registerNib:forIdentifier:", "v32@0:8@16@24", base.fn_addr(quasar_NSTableView_registerNib));
    fbase.im(tv, "registeredNibsByIdentifier", "@16@0:8", base.fn_addr(quasar_NSTableView_registeredNibsByIdentifier));
    fbase.im(tv, "rowViewAtRow:makeIfNecessary:", "@28@0:8q16c24", base.fn_addr(quasar_NSTableView_rowViewAtRow));
    fbase.im(tv, "viewAtColumn:row:makeIfNecessary:", "@36@0:8q16q24c32", base.fn_addr(quasar_NSTableView_viewAtColumn));
    fbase.im(tv, "rowForView:", "q24@0:8@16", base.fn_addr(quasar_NSTableView_rowForView));
    fbase.im(tv, "columnForView:", "q24@0:8@16", base.fn_addr(quasar_NSTableView_columnForView));
    fbase.im(tv, "enumerateAvailableRowViewsUsingBlock:", "v24@0:8@?16", base.fn_addr(quasar_NSTableView_enumerateRowViews));
    fbase.im(tv, "selectRowIndexes:byExtendingSelection:", "v28@0:8@16c24", base.fn_addr(quasar_NSTableView_selectRowIndexes));
    fbase.im(tv, "selectedRowIndexes", "@16@0:8", base.fn_addr(quasar_NSTableView_selectedRowIndexes));
    fbase.im(tv, "selectedRow", "q16@0:8", base.fn_addr(quasar_NSTableView_selectedRow));
    fbase.im(tv, "numberOfSelectedRows", "q16@0:8", base.fn_addr(quasar_NSTableView_numberOfSelectedRows));
    fbase.im(tv, "isRowSelected:", "c24@0:8q16", base.fn_addr(quasar_NSTableView_isRowSelected));
    fbase.im(tv, "deselectRow:", "v24@0:8q16", base.fn_addr(quasar_NSTableView_deselectRow));
    fbase.im(tv, "deselectAll:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_deselectAll));
    fbase.im(tv, "selectAll:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_selectAll));
    fbase.im(tv, "scrollRowToVisible:", "v24@0:8q16", base.fn_addr(quasar_NSTableView_scrollRowToVisible));
    fbase.im(tv, "scrollColumnToVisible:", "v24@0:8q16", base.fn_addr(quasar_NSTableView_scrollColumnToVisible));
    fbase.im(tv, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_mouseDown));
    fbase.im(tv, "mouseDragged:", "v24@0:8@16", base.fn_addr(view.quasar_NSResponder_forward));
    fbase.im(tv, "mouseUp:", "v24@0:8@16", base.fn_addr(view.quasar_NSResponder_forward));
    fbase.im(tv, "keyDown:", "v24@0:8@16", base.fn_addr(quasar_NSTableView_keyDown));
    fbase.im(tv, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSTableView_drawRect));

    // NSOutlineView.
    fbase.im(ov, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSOutlineView_initWithFrame));
    fbase.im(ov, "dealloc", "v16@0:8", base.fn_addr(quasar_NSOutlineView_dealloc));
    fbase.im(ov, "reloadData", "v16@0:8", base.fn_addr(quasar_NSOutlineView_reloadData));
    fbase.im(ov, "reloadItem:", "v24@0:8@16", base.fn_addr(quasar_NSOutlineView_reloadItem));
    fbase.im(ov, "reloadItem:reloadChildren:", "v28@0:8@16c24", base.fn_addr(quasar_NSOutlineView_reloadItemChildren));
    fbase.im(ov, "itemAtRow:", "@24@0:8q16", base.fn_addr(quasar_NSOutlineView_itemAtRow));
    fbase.im(ov, "rowForItem:", "q24@0:8@16", base.fn_addr(quasar_NSOutlineView_rowForItem));
    fbase.im(ov, "levelForRow:", "q24@0:8q16", base.fn_addr(quasar_NSOutlineView_levelForRow));
    fbase.im(ov, "levelForItem:", "q24@0:8@16", base.fn_addr(quasar_NSOutlineView_levelForItem));
    fbase.im(ov, "parentForItem:", "@24@0:8@16", base.fn_addr(quasar_NSOutlineView_parentForItem));
    fbase.im(ov, "isItemExpanded:", "c24@0:8@16", base.fn_addr(quasar_NSOutlineView_isItemExpanded));
    fbase.im(ov, "isExpandable:", "c24@0:8@16", base.fn_addr(quasar_NSOutlineView_isExpandable));
    fbase.im(ov, "expandItem:", "v24@0:8@16", base.fn_addr(quasar_NSOutlineView_expandItem));
    fbase.im(ov, "expandItem:expandChildren:", "v28@0:8@16c24", base.fn_addr(quasar_NSOutlineView_expandItemChildren));
    fbase.im(ov, "collapseItem:", "v24@0:8@16", base.fn_addr(quasar_NSOutlineView_collapseItem));
    fbase.im(ov, "collapseItem:collapseChildren:", "v28@0:8@16c24", base.fn_addr(quasar_NSOutlineView_collapseItemChildren));
    getset(ov, "outlineTableColumn", "setOutlineTableColumn:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSOutlineView_outlineTableColumn), base.fn_addr(quasar_NSOutlineView_setOutlineTableColumn));
    getset(ov, "indentationPerLevel", "setIndentationPerLevel:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSOutlineView_indentationPerLevel), base.fn_addr(quasar_NSOutlineView_setIndentationPerLevel));
}
