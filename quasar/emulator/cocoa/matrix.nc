// emulator.cocoa.matrix: NSMatrix (docs/APPKIT.md A12d, docs/FRAMEWORKS.md
// §7e), from AppKit's documentation of the class.
//
// A matrix is a control holding a grid of cells (rows × columns, stored
// row by row) of one size, cellSize, with intercellSpacing between them;
// the matrix is flipped (row 0 at the top). New cells are copies of the
// prototype or, without one, new instances of cellClass (NSActionCell by
// default); each cell's control view is the matrix. A matrix made by
// initWithFrame: has no cells and Quasar's cell size of 100 × 17 (Apple's
// documentation gives none; the other initializers take the prototype's
// or a new cell's cellSize), spacing 1 × 1. With autosizesCells
// the cells share the matrix's bounds less the spacing; sizeToCells sizes
// the matrix to its cells.
//
// The selected cell (selectedCell, selectedRow, selectedColumn) is the
// one most recently selected. By mode (NSMatrixMode):
// - NSRadioModeMatrix (0): at most one cell is on; selecting a cell turns
//   it on and the others off. A click selects the cell released over.
//   allowsEmptySelection (Quasar's default YES, as Interface Builder's;
//   Apple's documentation gives none) decides whether the selection may
//   be cleared; Quasar does not select a cell by itself.
// - NSHighlightModeMatrix (1): a click highlights the cell while the mouse
//   is down over it and, released over it, changes its state as a button
//   of its type would (non-buttons: on and off) and selects it.
// - NSListModeMatrix (2): selected cells are highlighted and on; a click
//   selects the cell (Shift adds the cells from the anchor, Command
//   toggles one) and a drag extends the selection from the anchor, as a
//   rectangle with selectionByRect (the default) or in reading order.
// - NSTrackModeMatrix (3): as highlight mode without the highlight
//   (Quasar's cells do not track the mouse themselves).
// After a click the matrix sends its action (sendAction): the selected
// cell's action to its target if the cell has one, else the matrix's;
// a double click sends doubleAction instead, or the action without one.
// Disabled cells take no clicks. selectedCells: the highlighted cells in
// list mode, else the selected cell.
//
// Keys, when the matrix is first responder: the arrows move the key cell
// (keyCell) and, in radio and list modes, select it and send the action;
// the space bar clicks the key cell. The key cell has the focus ring.
//
// Drawing: the background (drawsBackground, backgroundColor), each
// cell's background (drawsCellBackground, cellBackgroundColor), then the
// cells: button cells as NSButton draws them (cocoa/control.nc), other
// cells their title, highlighted cells on the selection colour.
//
// The control's value methods (objectValue, stringValue, intValue,
// integerValue, floatValue, doubleValue and their setters) are the
// selected cell's.
//
// Not done (planned): tabKeyTraversesCells (kept, not applied), editing
// text cells in place, NSMatrixDelegate, the scroll and autoscroll
// methods, tool tips by cell, setSelectionFrom:to:anchor:highlight:.
@mode(controlled) module emulator.cocoa.matrix;

import emulator.cocoa.control;
import emulator.cocoa.event;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.view;
import emulator.graphics.bitmap;
import emulator.graphics.geometry;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.objc.classes;
import emulator.objc.fbase;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
i64 rdi(u64 o, u64 off) { return bitcast::<i64>(base.load64(o + off)); }
void wri(u64 o, u64 off, i64 v) { base.store64(o + off, bitcast::<u64>(v)); }

static u64[1] CLS = {};
public u64 matrix_class() { unsafe { return CLS[0]; } }
public bool is_matrix(u64 v) { return v != 0 && matrix_class() != 0 && fbase.kind_of(v, matrix_class()); }

// The modes (NSMatrixMode).
public constexpr u64 RADIO = 0;
public constexpr u64 HIGHLIGHT = 1;
public constexpr u64 LIST = 2;
public constexpr u64 TRACK = 3;

// After NSControl: +0 the cells (a CFMutableArray, row by row), +8 rows,
// +16 columns, +24 mode, +32 prototype (retained), +40 cellClass, +48 and
// +56 cellSize, +64 and +72 intercellSpacing, +80 the selected row, +88
// the selected column, +96 allowsEmptySelection, +104 autosizesCells,
// +112 drawsBackground, +120 backgroundColor, +128 cellBackgroundColor,
// +136 drawsCellBackground, +144 the cell being clicked (an index or -1),
// +152 the key cell's index (or -1), +160 doubleAction,
// +168 tabKeyTraversesCells, +176 selectionByRect, +184 the list mode's
// anchor (an index or -1).
constexpr u64 M_CELLS = 256;
constexpr u64 M_ROWS = 264;
constexpr u64 M_COLS = 272;
constexpr u64 M_MODE = 280;
constexpr u64 M_PROTO = 288;
constexpr u64 M_CELL_CLASS = 296;
constexpr u64 M_W = 304;
constexpr u64 M_H = 312;
constexpr u64 M_SX = 320;
constexpr u64 M_SY = 328;
constexpr u64 M_SEL_ROW = 336;
constexpr u64 M_SEL_COL = 344;
constexpr u64 M_EMPTY = 352;
constexpr u64 M_AUTOSIZE = 360;
constexpr u64 M_DRAWS_BG = 368;
constexpr u64 M_BG = 376;
constexpr u64 M_CELL_BG = 384;
constexpr u64 M_DRAWS_CELL_BG = 392;
constexpr u64 M_CLICKED = 400;
constexpr u64 M_KEY = 408;
constexpr u64 M_DOUBLE = 416;
constexpr u64 M_TAB = 424;
constexpr u64 M_BY_RECT = 432;
constexpr u64 M_ANCHOR = 440;
constexpr u32 MATRIX_SIZE = 448;

i64 rows(u64 v) { return rdi(v, M_ROWS); }
i64 cols(u64 v) { return rdi(v, M_COLS); }
u64 cells(u64 v) { return rd(v, M_CELLS); }
public u64 cell_at(u64 v, i64 r, i64 c) {
    if (r < 0 || c < 0 || r >= rows(v) || c >= cols(v)) return 0;
    return array.value(cells(v), r * cols(v) + c);
}
u64 cell_index(u64 v, i64 i) { return i >= 0 && i < rows(v) * cols(v) ? array.value(cells(v), i) : 0; }
i64 index_of(u64 v, u64 c) {
    i64 n = rows(v) * cols(v);
    for (i64 i = 0; i < n; i++) {
        if (array.value(cells(v), i) == c) return i;
    }
    return -1;
}
void redisplay(u64 v) { control.redisplay(v); }
bool is_cell(u64 o) { return o != 0 && fbase.kind_of(o, control.cls(control.C_CELL)); }
void range_error(str what) { fbase.raise(fbase.RANGE, what); }

// ---- cells ------------------------------------------------------------------------------------

// A new cell (+1): a copy of the prototype, or an instance of cellClass.
u64 make_cell(u64 v) {
    u64 p = rd(v, M_PROTO);
    if (p != 0) return msg.send1(p, sel("copyWithZone:"), 0);
    u64 k = rd(v, M_CELL_CLASS);
    if (k == 0) k = control.cls(control.C_ACTION_CELL);
    return msg.send0(msg.send0(k, msg.get(msg.ALLOC)), msg.get(msg.INIT));
}
public extern "C" u64 quasar_NSMatrix_makeCellAtRowColumn(u64 v, u64 cmd, i64 r, i64 c) {
    return fbase.ar(make_cell(v));
}
// The cell joins the matrix (its control view).
void adopt(u64 v, u64 c) { wr(c, control.L_VIEW, v); }
void release_cell(u64 v, u64 c) {
    if (c != 0 && rd(c, control.L_VIEW) == v) wr(c, control.L_VIEW, 0);
}
// A cell made by makeCellAtRow:column: (a subclass's override too).
u64 new_cell(u64 v, i64 r, i64 c) {
    u64 x = msg.send2(v, sel("makeCellAtRow:column:"), bitcast::<u64>(r), bitcast::<u64>(c));
    if (x == 0) x = fbase.ar(make_cell(v));
    adopt(v, x);
    return x;
}
// Rebuilds the cell array as nr × nc: each cell is the old one at its
// place (rows from dr_at on shifted by dr, one inserted when dr is 1, one
// removed when -1; columns likewise) or a new one.
void reshape(u64 v, i64 nr, i64 nc, i64 dr_at, i64 dr, i64 dc_at, i64 dc) {
    u64 old = cells(v);
    i64 or_ = rows(v);
    i64 oc = cols(v);
    u64 n = array.make(object.array_callbacks(), true);
    for (i64 r = 0; r < nr; r++) {
        for (i64 c = 0; c < nc; c++) {
            // The old position: rows at or after dr_at shifted by dr (an
            // inserted row has none), likewise columns.
            i64 sr = r;
            i64 sc = c;
            if (dr > 0 && r >= dr_at) sr = r == dr_at ? -1 : r - dr;
            if (dr < 0 && r >= dr_at) sr = r - dr;
            if (dc > 0 && c >= dc_at) sc = c == dc_at ? -1 : c - dc;
            if (dc < 0 && c >= dc_at) sc = c - dc;
            u64 x = 0;
            if (sr >= 0 && sc >= 0 && sr < or_ && sc < oc) x = array.value(old, sr * oc + sc);
            if (x == 0) x = new_cell(v, r, c);
            array.append(n, x);
        }
    }
    // Cells no longer in the matrix leave it.
    for (i64 i = 0; i < or_ * oc; i++) {
        u64 x = array.value(old, i);
        bool kept = false;
        for (i64 j = 0; j < nr * nc && !kept; j++) kept = array.value(n, j) == x;
        if (!kept) release_cell(v, x);
    }
    wr(v, M_CELLS, n);
    wri(v, M_ROWS, nr);
    wri(v, M_COLS, nc);
    object.release(old);
    // The selection and key cell follow their cells.
    i64 sr = rdi(v, M_SEL_ROW);
    i64 sc = rdi(v, M_SEL_COL);
    if (dr < 0 && sr == dr_at) sr = -1;
    else if (dr != 0 && sr >= dr_at) sr = sr + dr;
    if (dc < 0 && sc == dc_at) sc = -1;
    else if (dc != 0 && sc >= dc_at) sc = sc + dc;
    if (sr >= nr || sc >= nc || sr < 0 || sc < 0) {
        sr = -1;
        sc = -1;
    }
    wri(v, M_SEL_ROW, sr);
    wri(v, M_SEL_COL, sc);
    wri(v, M_KEY, -1);
    wri(v, M_ANCHOR, -1);
    redisplay(v);
}

// ---- init and dealloc -----------------------------------------------------------------------

void set_up(u64 v) {
    wr(v, M_CELLS, array.make(object.array_callbacks(), true));
    wr(v, M_CELL_CLASS, control.cls(control.C_ACTION_CELL));
    control.setf(v, M_W, 100.0);
    control.setf(v, M_H, 17.0);
    control.setf(v, M_SX, 1.0);
    control.setf(v, M_SY, 1.0);
    wri(v, M_SEL_ROW, -1);
    wri(v, M_SEL_COL, -1);
    wr(v, M_EMPTY, 1);
    wr(v, M_BY_RECT, 1);
    wr(v, M_TAB, 1);
    wri(v, M_CLICKED, -1);
    wri(v, M_KEY, -1);
    wri(v, M_ANCHOR, -1);
}
public extern "C" u64 quasar_NSMatrix_initWithFrame(u64 v, u64 cmd, geometry.Rect r) {
    u64 x = control.quasar_NSControl_initWithFrame(v, cmd, r);
    set_up(v);
    return v;
}
u64 init_grid(u64 v, geometry.Rect r, u64 mode, u64 proto, u64 k, i64 nr, i64 nc) {
    u64 x = control.quasar_NSControl_initWithFrame(v, 0, r);
    set_up(v);
    if (nr < 0 || nc < 0) range_error("-[NSMatrix initWithFrame:mode:...]: a negative number of rows or columns");
    wr(v, M_MODE, mode);
    if (proto != 0) wr(v, M_PROTO, fbase.retain(proto));
    if (k != 0) wr(v, M_CELL_CLASS, k);
    // The cells' size: the prototype's (or a new cell's) cellSize.
    u64 sample = make_cell(v);
    geometry.Size z = msg.send_ret_size(sample, sel("cellSize"));
    fbase.release(sample);
    if (z.width > 0.0 && z.height > 0.0) {
        control.setf(v, M_W, z.width);
        control.setf(v, M_H, z.height);
    }
    reshape(v, nr, nc, 0, 0, 0, 0);
    return v;
}
public extern "C" u64 quasar_NSMatrix_initWithFrameModeCellClass(u64 v, u64 cmd, geometry.Rect r, u64 mode, u64 k, i64 nr, i64 nc) {
    return init_grid(v, r, mode, 0, k, nr, nc);
}
public extern "C" u64 quasar_NSMatrix_initWithFrameModePrototype(u64 v, u64 cmd, geometry.Rect r, u64 mode, u64 p, i64 nr, i64 nc) {
    return init_grid(v, r, mode, p, 0, nr, nc);
}
public extern "C" void quasar_NSMatrix_dealloc(u64 v, u64 cmd) {
    u64 a = cells(v);
    if (a != 0) {
        for (i64 i = 0; i < array.count(a); i++) release_cell(v, array.value(a, i));
        object.release(a);
    }
    if (rd(v, M_PROTO) != 0) fbase.release(rd(v, M_PROTO));
    if (rd(v, M_BG) != 0) fbase.release(rd(v, M_BG));
    if (rd(v, M_CELL_BG) != 0) fbase.release(rd(v, M_CELL_BG));
    control.quasar_NSControl_dealloc(v, cmd);
}
public extern "C" u8 quasar_NSMatrix_isFlipped(u64 v, u64 cmd) { return 1; }

// ---- the grid -----------------------------------------------------------------------------------

public extern "C" i64 quasar_NSMatrix_numberOfRows(u64 v, u64 cmd) { return rows(v); }
public extern "C" i64 quasar_NSMatrix_numberOfColumns(u64 v, u64 cmd) { return cols(v); }
public extern "C" void quasar_NSMatrix_getNumberOfRowsColumns(u64 v, u64 cmd, u64 r, u64 c) {
    if (r != 0) wri(r, 0, rows(v));
    if (c != 0) wri(c, 0, cols(v));
}
public extern "C" u64 quasar_NSMatrix_cells(u64 v, u64 cmd) { return fbase.ar(array.quasar_CFArrayCreateCopy(0, cells(v))); }
public extern "C" u64 quasar_NSMatrix_cellAtRowColumn(u64 v, u64 cmd, i64 r, i64 c) { return cell_at(v, r, c); }
public extern "C" u64 quasar_NSMatrix_cellWithTag(u64 v, u64 cmd, i64 t) {
    for (i64 i = 0; i < rows(v) * cols(v); i++) {
        u64 c = cell_index(v, i);
        if (bitcast::<i64>(msg.send0(c, sel("tag"))) == t) return c;
    }
    return 0;
}
public extern "C" u8 quasar_NSMatrix_getRowColumnOfCell(u64 v, u64 cmd, u64 r, u64 c, u64 cell) {
    i64 i = cell != 0 ? index_of(v, cell) : -1;
    if (i < 0) return 0;
    if (r != 0) wri(r, 0, i / cols(v));
    if (c != 0) wri(c, 0, i % cols(v));
    return 1;
}
public extern "C" void quasar_NSMatrix_addRow(u64 v, u64 cmd) {
    reshape(v, rows(v) + 1, cols(v) == 0 ? 1 : cols(v), 0, 0, 0, 0);
}
public extern "C" void quasar_NSMatrix_addColumn(u64 v, u64 cmd) {
    reshape(v, rows(v) == 0 ? 1 : rows(v), cols(v) + 1, 0, 0, 0, 0);
}
public extern "C" void quasar_NSMatrix_insertRow(u64 v, u64 cmd, i64 r) {
    if (r < 0 || r > rows(v)) range_error("-[NSMatrix insertRow:]: the row is out of range");
    reshape(v, rows(v) + 1, cols(v) == 0 ? 1 : cols(v), r, 1, 0, 0);
}
public extern "C" void quasar_NSMatrix_insertColumn(u64 v, u64 cmd, i64 c) {
    if (c < 0 || c > cols(v)) range_error("-[NSMatrix insertColumn:]: the column is out of range");
    reshape(v, rows(v) == 0 ? 1 : rows(v), cols(v) + 1, 0, 0, c, 1);
}
public extern "C" void quasar_NSMatrix_removeRow(u64 v, u64 cmd, i64 r) {
    if (r < 0 || r >= rows(v)) range_error("-[NSMatrix removeRow:]: the row is out of range");
    reshape(v, rows(v) - 1, cols(v), r, -1, 0, 0);
}
public extern "C" void quasar_NSMatrix_removeColumn(u64 v, u64 cmd, i64 c) {
    if (c < 0 || c >= cols(v)) range_error("-[NSMatrix removeColumn:]: the column is out of range");
    reshape(v, rows(v), cols(v) - 1, 0, 0, c, -1);
}
public extern "C" void quasar_NSMatrix_renewRowsColumns(u64 v, u64 cmd, i64 nr, i64 nc) {
    if (nr < 0 || nc < 0) range_error("-[NSMatrix renewRows:columns:]: a negative number of rows or columns");
    reshape(v, nr, nc, 0, 0, 0, 0);
}
// addRowWithCells: and addColumnWithCells: (and the insert forms): the
// array must hold one cell for each column (row) of a matrix that has
// any.
void insert_cells(u64 v, u64 a, bool row, i64 at, str what) {
    i64 n = a != 0 ? bitcast::<i64>(msg.send0(a, msg.get(msg.COUNT))) : 0;
    i64 need = row ? cols(v) : rows(v);
    if (need != 0 && n != need) fbase.raise(fbase.INVALID_ARGUMENT, what);
    if (n == 0) fbase.raise(fbase.INVALID_ARGUMENT, what);
    for (i64 i = 0; i < n; i++) {
        if (!is_cell(msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), bitcast::<u64>(i)))) fbase.raise(fbase.INVALID_ARGUMENT, what);
    }
    if (row) reshape(v, rows(v) + 1, n, at, 1, 0, 0);
    else reshape(v, n, cols(v) + 1, 0, 0, at, 1);
    for (i64 i = 0; i < n; i++) {
        u64 c = msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), bitcast::<u64>(i));
        i64 idx = row ? at * cols(v) + i : i * cols(v) + at;
        release_cell(v, array.value(cells(v), idx));
        array.quasar_CFArraySetValueAtIndex(cells(v), idx, c);
        adopt(v, c);
    }
}
public extern "C" void quasar_NSMatrix_addRowWithCells(u64 v, u64 cmd, u64 a) {
    insert_cells(v, a, true, rows(v), "-[NSMatrix addRowWithCells:]: the cells must be one for each column");
}
public extern "C" void quasar_NSMatrix_addColumnWithCells(u64 v, u64 cmd, u64 a) {
    insert_cells(v, a, false, cols(v), "-[NSMatrix addColumnWithCells:]: the cells must be one for each row");
}
public extern "C" void quasar_NSMatrix_insertRowWithCells(u64 v, u64 cmd, i64 r, u64 a) {
    if (r < 0 || r > rows(v)) range_error("-[NSMatrix insertRow:withCells:]: the row is out of range");
    insert_cells(v, a, true, r, "-[NSMatrix insertRow:withCells:]: the cells must be one for each column");
}
public extern "C" void quasar_NSMatrix_insertColumnWithCells(u64 v, u64 cmd, i64 c, u64 a) {
    if (c < 0 || c > cols(v)) range_error("-[NSMatrix insertColumn:withCells:]: the column is out of range");
    insert_cells(v, a, false, c, "-[NSMatrix insertColumn:withCells:]: the cells must be one for each row");
}
public extern "C" void quasar_NSMatrix_putCellAtRowColumn(u64 v, u64 cmd, u64 cell, i64 r, i64 c) {
    if (cell_at(v, r, c) == 0) range_error("-[NSMatrix putCell:atRow:column:]: the row or column is out of range");
    if (!is_cell(cell)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSMatrix putCell:atRow:column:]: not a cell");
    release_cell(v, cell_at(v, r, c));
    array.quasar_CFArraySetValueAtIndex(cells(v), r * cols(v) + c, cell);
    adopt(v, cell);
    redisplay(v);
}

// ---- settings -------------------------------------------------------------------------------------

public extern "C" u64 quasar_NSMatrix_mode(u64 v, u64 cmd) { return rd(v, M_MODE); }
public extern "C" void quasar_NSMatrix_setMode(u64 v, u64 cmd, u64 m) {
    if (m > TRACK) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSMatrix setMode:]: not an NSMatrixMode");
    wr(v, M_MODE, m);
}
public bool is_cell_class(u64 k) {
    u64 want = control.cls(control.C_CELL);
    u32 guard = 0;
    while (k != 0 && guard < 64) {
        if (k == want) return true;
        k = classes.superclass(k);
        guard++;
    }
    return false;
}
public extern "C" u64 quasar_NSMatrix_cellClass(u64 v, u64 cmd) { return rd(v, M_CELL_CLASS); }
public extern "C" void quasar_NSMatrix_setCellClass(u64 v, u64 cmd, u64 k) {
    if (k != 0 && !is_cell_class(k)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSMatrix setCellClass:]: not a subclass of NSCell");
    }
    wr(v, M_CELL_CLASS, k != 0 ? k : control.cls(control.C_ACTION_CELL));
}
public extern "C" u64 quasar_NSMatrix_prototype(u64 v, u64 cmd) { return rd(v, M_PROTO); }
public extern "C" void quasar_NSMatrix_setPrototype(u64 v, u64 cmd, u64 p) {
    if (p != 0 && !is_cell(p)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSMatrix setPrototype:]: not a cell");
    control.swap(v, M_PROTO, p, false);
}
geometry.Size stored_size(u64 v) { return geometry.Size{control.getf(v, M_W), control.getf(v, M_H)}; }
// The cells' size: with autosizesCells, the bounds shared out.
geometry.Size cell_size(u64 v) {
    if (rd(v, M_AUTOSIZE) == 0 || rows(v) == 0 || cols(v) == 0) return stored_size(v);
    geometry.Rect b = view.bounds(v);
    f64 w = (b.size.width - f64(cols(v) - 1) * control.getf(v, M_SX)) / f64(cols(v));
    f64 h = (b.size.height - f64(rows(v) - 1) * control.getf(v, M_SY)) / f64(rows(v));
    return geometry.Size{w < 0.0 ? 0.0 : w, h < 0.0 ? 0.0 : h};
}
public extern "C" geometry.Size quasar_NSMatrix_cellSize(u64 v, u64 cmd) { return cell_size(v); }
public extern "C" void quasar_NSMatrix_setCellSize(u64 v, u64 cmd, geometry.Size z) {
    control.setf(v, M_W, z.width);
    control.setf(v, M_H, z.height);
    redisplay(v);
}
public extern "C" geometry.Size quasar_NSMatrix_intercellSpacing(u64 v, u64 cmd) { return geometry.Size{control.getf(v, M_SX), control.getf(v, M_SY)}; }
public extern "C" void quasar_NSMatrix_setIntercellSpacing(u64 v, u64 cmd, geometry.Size z) {
    control.setf(v, M_SX, z.width);
    control.setf(v, M_SY, z.height);
    redisplay(v);
}
public extern "C" u8 quasar_NSMatrix_autosizesCells(u64 v, u64 cmd) { return u8(rd(v, M_AUTOSIZE)); }
public extern "C" void quasar_NSMatrix_setAutosizesCells(u64 v, u64 cmd, u8 b) {
    // Turned off, the cells keep the size they had.
    if (b == 0 && rd(v, M_AUTOSIZE) != 0) {
        geometry.Size z = cell_size(v);
        control.setf(v, M_W, z.width);
        control.setf(v, M_H, z.height);
    }
    wr(v, M_AUTOSIZE, b != 0 ? 1 : 0);
    redisplay(v);
}
public extern "C" void quasar_NSMatrix_sizeToCells(u64 v, u64 cmd) {
    geometry.Size z = stored_size(v);
    f64 w = cols(v) > 0 ? f64(cols(v)) * z.width + f64(cols(v) - 1) * control.getf(v, M_SX) : 0.0;
    f64 h = rows(v) > 0 ? f64(rows(v)) * z.height + f64(rows(v) - 1) * control.getf(v, M_SY) : 0.0;
    msg.send_size(v, msg.get(msg.SET_FRAME_SIZE), geometry.Size{w, h});
}
public extern "C" geometry.Rect quasar_NSMatrix_cellFrameAtRowColumn(u64 v, u64 cmd, i64 r, i64 c) {
    geometry.Size z = cell_size(v);
    return control.rect(f64(c) * (z.width + control.getf(v, M_SX)), f64(r) * (z.height + control.getf(v, M_SY)), z.width, z.height);
}
geometry.Rect frame_of(u64 v, i64 i) { return quasar_NSMatrix_cellFrameAtRowColumn(v, 0, i / cols(v), i % cols(v)); }
// The cell's index at point p (the matrix's coordinates), or -1 (the
// spacing between cells, or outside).
i64 index_at(u64 v, geometry.Point p) {
    if (rows(v) == 0 || cols(v) == 0) return -1;
    geometry.Size z = cell_size(v);
    f64 sw = z.width + control.getf(v, M_SX);
    f64 sh = z.height + control.getf(v, M_SY);
    if (p.x < 0.0 || p.y < 0.0 || sw <= 0.0 || sh <= 0.0) return -1;
    i64 c = i64(p.x / sw);
    i64 r = i64(p.y / sh);
    if (c >= cols(v) || r >= rows(v)) return -1;
    if (p.x - f64(c) * sw >= z.width || p.y - f64(r) * sh >= z.height) return -1;
    return r * cols(v) + c;
}
public extern "C" u8 quasar_NSMatrix_getRowColumnForPoint(u64 v, u64 cmd, u64 r, u64 c, geometry.Point p) {
    i64 i = index_at(v, p);
    if (i < 0) return 0;
    if (r != 0) wri(r, 0, i / cols(v));
    if (c != 0) wri(c, 0, i % cols(v));
    return 1;
}
public extern "C" u8 quasar_NSMatrix_allowsEmptySelection(u64 v, u64 cmd) { return u8(rd(v, M_EMPTY)); }
public extern "C" void quasar_NSMatrix_setAllowsEmptySelection(u64 v, u64 cmd, u8 b) { wr(v, M_EMPTY, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSMatrix_isSelectionByRect(u64 v, u64 cmd) { return u8(rd(v, M_BY_RECT)); }
public extern "C" void quasar_NSMatrix_setSelectionByRect(u64 v, u64 cmd, u8 b) { wr(v, M_BY_RECT, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSMatrix_tabKeyTraversesCells(u64 v, u64 cmd) { return u8(rd(v, M_TAB)); }
public extern "C" void quasar_NSMatrix_setTabKeyTraversesCells(u64 v, u64 cmd, u8 b) { wr(v, M_TAB, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSMatrix_drawsBackground(u64 v, u64 cmd) { return u8(rd(v, M_DRAWS_BG)); }
public extern "C" void quasar_NSMatrix_setDrawsBackground(u64 v, u64 cmd, u8 b) { wr(v, M_DRAWS_BG, b != 0 ? 1 : 0); redisplay(v); }
public extern "C" u8 quasar_NSMatrix_drawsCellBackground(u64 v, u64 cmd) { return u8(rd(v, M_DRAWS_CELL_BG)); }
public extern "C" void quasar_NSMatrix_setDrawsCellBackground(u64 v, u64 cmd, u8 b) { wr(v, M_DRAWS_CELL_BG, b != 0 ? 1 : 0); redisplay(v); }
public extern "C" u64 quasar_NSMatrix_backgroundColor(u64 v, u64 cmd) { return rd(v, M_BG); }
public extern "C" void quasar_NSMatrix_setBackgroundColor(u64 v, u64 cmd, u64 c) { control.swap(v, M_BG, c, false); redisplay(v); }
public extern "C" u64 quasar_NSMatrix_cellBackgroundColor(u64 v, u64 cmd) { return rd(v, M_CELL_BG); }
public extern "C" void quasar_NSMatrix_setCellBackgroundColor(u64 v, u64 cmd, u64 c) { control.swap(v, M_CELL_BG, c, false); redisplay(v); }
public extern "C" u64 quasar_NSMatrix_doubleAction(u64 v, u64 cmd) { return rd(v, M_DOUBLE); }
public extern "C" void quasar_NSMatrix_setDoubleAction(u64 v, u64 cmd, u64 a) { wr(v, M_DOUBLE, a); }

// ---- selection ------------------------------------------------------------------------------------

bool on(u64 c) { return bitcast::<i64>(msg.send0(c, sel("state"))) != control.OFF; }
void set_state(u64 c, i64 s) { u64 x = msg.send1(c, sel("setState:"), bitcast::<u64>(s)); }
void set_highlight(u64 c, bool b) { u64 x = msg.send1(c, sel("setHighlighted:"), b ? 1 : 0); }
bool highlighted(u64 c) { return msg.send0_bool(c, sel("isHighlighted")); }
bool enabled_cell(u64 c) { return c != 0 && msg.send0_bool(c, sel("isEnabled")); }
i64 selected_index(u64 v) {
    i64 r = rdi(v, M_SEL_ROW);
    i64 c = rdi(v, M_SEL_COL);
    if (r < 0 || c < 0 || r >= rows(v) || c >= cols(v)) return -1;
    return r * cols(v) + c;
}
void set_selected(u64 v, i64 i) {
    wri(v, M_SEL_ROW, i < 0 ? -1 : i / cols(v));
    wri(v, M_SEL_COL, i < 0 ? -1 : i % cols(v));
}
// Selection by mode (no action sent). i < 0 clears it.
void select_index(u64 v, i64 i) {
    u64 mode = rd(v, M_MODE);
    if (i < 0) {
        if (mode == RADIO && rd(v, M_EMPTY) == 0) return;
        clear(v);
        return;
    }
    u64 c = cell_index(v, i);
    if (mode == RADIO) {
        for (i64 j = 0; j < rows(v) * cols(v); j++) {
            u64 o = cell_index(v, j);
            if (j != i && on(o)) set_state(o, control.OFF);
        }
        set_state(c, control.ON);
    } else if (mode == LIST) {
        set_state(c, control.ON);
        set_highlight(c, true);
    } else {
        set_state(c, control.ON);
    }
    set_selected(v, i);
    wri(v, M_KEY, i);
    redisplay(v);
}
// Every cell off and not highlighted; no selected cell.
void clear(u64 v) {
    for (i64 j = 0; j < rows(v) * cols(v); j++) {
        u64 o = cell_index(v, j);
        if (on(o)) set_state(o, control.OFF);
        if (highlighted(o)) set_highlight(o, false);
    }
    set_selected(v, -1);
    redisplay(v);
}
public extern "C" u64 quasar_NSMatrix_selectedCell(u64 v, u64 cmd) { return cell_index(v, selected_index(v)); }
public extern "C" i64 quasar_NSMatrix_selectedRow(u64 v, u64 cmd) { return selected_index(v) < 0 ? -1 : rdi(v, M_SEL_ROW); }
public extern "C" i64 quasar_NSMatrix_selectedColumn(u64 v, u64 cmd) { return selected_index(v) < 0 ? -1 : rdi(v, M_SEL_COL); }
public extern "C" u64 quasar_NSMatrix_selectedCells(u64 v, u64 cmd) {
    u64 a = array.make(object.array_callbacks(), true);
    if (rd(v, M_MODE) == LIST) {
        for (i64 j = 0; j < rows(v) * cols(v); j++) {
            if (highlighted(cell_index(v, j))) array.append(a, cell_index(v, j));
        }
    } else if (selected_index(v) >= 0) {
        array.append(a, cell_index(v, selected_index(v)));
    }
    return fbase.ar(a);
}
public extern "C" void quasar_NSMatrix_selectCellAtRowColumn(u64 v, u64 cmd, i64 r, i64 c) {
    if (r < 0 || c < 0) {
        select_index(v, -1);
        return;
    }
    if (cell_at(v, r, c) == 0) range_error("-[NSMatrix selectCellAtRow:column:]: the row or column is out of range");
    select_index(v, r * cols(v) + c);
}
public extern "C" u8 quasar_NSMatrix_selectCellWithTag(u64 v, u64 cmd, i64 t) {
    u64 c = quasar_NSMatrix_cellWithTag(v, 0, t);
    if (c == 0) return 0;
    select_index(v, index_of(v, c));
    return 1;
}
public extern "C" void quasar_NSMatrix_selectAll(u64 v, u64 cmd, u64 sender) {
    if (rd(v, M_MODE) == RADIO) return;
    i64 last = -1;
    for (i64 j = 0; j < rows(v) * cols(v); j++) {
        u64 c = cell_index(v, j);
        if (!enabled_cell(c)) continue;
        set_state(c, control.ON);
        if (rd(v, M_MODE) == LIST) set_highlight(c, true);
        last = j;
    }
    if (last >= 0) set_selected(v, last);
    redisplay(v);
}
public extern "C" void quasar_NSMatrix_deselectAllCells(u64 v, u64 cmd) {
    if (rd(v, M_MODE) == RADIO && rd(v, M_EMPTY) == 0) return;
    clear(v);
}
public extern "C" void quasar_NSMatrix_deselectSelectedCell(u64 v, u64 cmd) {
    i64 i = selected_index(v);
    if (i < 0) return;
    u64 c = cell_index(v, i);
    set_state(c, control.OFF);
    set_highlight(c, false);
    set_selected(v, -1);
    redisplay(v);
}
public extern "C" void quasar_NSMatrix_setStateAtRowColumn(u64 v, u64 cmd, i64 s, i64 r, i64 c) {
    u64 x = cell_at(v, r, c);
    if (x == 0) return;
    // In radio mode a cell turned on is selected.
    if (rd(v, M_MODE) == RADIO && s != control.OFF) {
        select_index(v, r * cols(v) + c);
        return;
    }
    set_state(x, s);
    redisplay(v);
}
public extern "C" void quasar_NSMatrix_highlightCellAtRowColumn(u64 v, u64 cmd, u8 b, i64 r, i64 c) {
    u64 x = cell_at(v, r, c);
    if (x != 0) set_highlight(x, b != 0);
}
public extern "C" u64 quasar_NSMatrix_keyCell(u64 v, u64 cmd) { return cell_index(v, rdi(v, M_KEY)); }
public extern "C" void quasar_NSMatrix_setKeyCell(u64 v, u64 cmd, u64 c) {
    wri(v, M_KEY, c != 0 ? index_of(v, c) : -1);
    redisplay(v);
}

// ---- actions --------------------------------------------------------------------------------------

// The selected cell's action to its target, or the matrix's.
public extern "C" u8 quasar_NSMatrix_sendAction(u64 v, u64 cmd) {
    u64 c = cell_index(v, selected_index(v));
    if (c != 0 && !enabled_cell(c)) return 0;
    u64 a = c != 0 && control.is_action_cell(c) ? msg.send0(c, sel("action")) : 0;
    if (a != 0) return control.send_action(v, a, msg.send0(c, sel("target"))) ? 1 : 0;
    u64 mc = control.cell_of(v);
    if (mc == 0) return 0;
    return control.send_action(v, msg.send0(mc, sel("action")), msg.send0(mc, sel("target"))) ? 1 : 0;
}
public extern "C" void quasar_NSMatrix_sendDoubleAction(u64 v, u64 cmd) {
    u64 d = rd(v, M_DOUBLE);
    u64 mc = control.cell_of(v);
    if (d != 0) {
        bool b = control.send_action(v, d, mc != 0 ? msg.send0(mc, sel("target")) : 0);
        return;
    }
    u8 x = quasar_NSMatrix_sendAction(v, 0);
}
// A cell clicked (the mouse released over it, or the space bar): its
// state by the mode, the selection, the action.
void click_cell(u64 v, i64 i, u64 flags, i64 clicks) {
    u64 c = cell_index(v, i);
    if (!enabled_cell(c)) return;
    u64 mode = rd(v, M_MODE);
    if (mode == RADIO) {
        select_index(v, i);
    } else if (mode == LIST) {
        // Done as the mouse went down and moved.
    } else {
        if (control.is_button_cell(c)) {
            u64 t = control.button_type(c);
            if (t == control.RADIO) set_state(c, control.ON);
            else if (t == control.PUSH_ON_PUSH_OFF || t == control.TOGGLE || t == control.ON_OFF || t == control.SWITCH) u64 x = msg.send0(c, sel("setNextState"));
        } else {
            set_state(c, on(c) ? control.OFF : control.ON);
        }
        set_selected(v, i);
        wri(v, M_KEY, i);
        redisplay(v);
    }
    if (clicks >= 2) quasar_NSMatrix_sendDoubleAction(v, 0);
    else u8 x = quasar_NSMatrix_sendAction(v, 0);
}
// List mode: the cells from the anchor to i selected (by rectangle or in
// reading order); others off unless add.
void list_extend(u64 v, i64 anchor, i64 i, bool add) {
    i64 n = rows(v) * cols(v);
    i64 ar = anchor / cols(v);
    i64 ac = anchor % cols(v);
    i64 br = i / cols(v);
    i64 bc = i % cols(v);
    for (i64 j = 0; j < n; j++) {
        u64 c = cell_index(v, j);
        i64 r = j / cols(v);
        i64 k = j % cols(v);
        bool inside = false;
        if (rd(v, M_BY_RECT) != 0) {
            inside = r >= (ar < br ? ar : br) && r <= (ar < br ? br : ar) && k >= (ac < bc ? ac : bc) && k <= (ac < bc ? bc : ac);
        } else {
            inside = j >= (anchor < i ? anchor : i) && j <= (anchor < i ? i : anchor);
        }
        inside = inside && enabled_cell(c);
        if (inside) {
            set_state(c, control.ON);
            set_highlight(c, true);
        } else if (!add) {
            set_state(c, control.OFF);
            set_highlight(c, false);
        }
    }
    set_selected(v, i);
    wri(v, M_KEY, i);
    redisplay(v);
}
constexpr u64 SHIFT = 0x20000;
constexpr u64 COMMAND = 0x100000;
geometry.Point point_of(u64 v, u64 e) { return control.local_point(v, e); }
public extern "C" void quasar_NSMatrix_mouseDown(u64 v, u64 cmd, u64 e) {
    if (!control.enabled(v)) return;
    i64 i = index_at(v, point_of(v, e));
    u64 c = cell_index(v, i);
    if (c == 0 || !enabled_cell(c)) return;
    wri(v, M_CLICKED, i);
    u64 mode = rd(v, M_MODE);
    if (mode == LIST) {
        u64 f = event.quasar_NSEvent_modifierFlags(e, 0);
        i64 anchor = rdi(v, M_ANCHOR);
        if ((f & SHIFT) != 0 && anchor >= 0) {
            list_extend(v, anchor, i, false);
        } else if ((f & COMMAND) != 0) {
            bool now = !highlighted(c);
            set_highlight(c, now);
            set_state(c, now ? control.ON : control.OFF);
            if (now) set_selected(v, i);
            else if (selected_index(v) == i) set_selected(v, -1);
            wri(v, M_ANCHOR, i);
            wri(v, M_KEY, i);
            wri(v, M_CLICKED, -2);
            redisplay(v);
        } else {
            wri(v, M_ANCHOR, i);
            list_extend(v, i, i, false);
        }
        return;
    }
    if (mode != TRACK) set_highlight(c, true);
}
public extern "C" void quasar_NSMatrix_mouseDragged(u64 v, u64 cmd, u64 e) {
    i64 t = rdi(v, M_CLICKED);
    if (t < 0) return;
    i64 i = index_at(v, point_of(v, e));
    u64 mode = rd(v, M_MODE);
    if (mode == LIST) {
        if (i >= 0 && i != selected_index(v) && rdi(v, M_ANCHOR) >= 0) list_extend(v, rdi(v, M_ANCHOR), i, false);
        return;
    }
    // Radio mode follows the pointer to another enabled cell.
    if (mode == RADIO && i >= 0 && i != t && enabled_cell(cell_index(v, i))) {
        set_highlight(cell_index(v, t), false);
        wri(v, M_CLICKED, i);
        t = i;
    }
    if (mode != TRACK) {
        bool over = i == t;
        if (highlighted(cell_index(v, t)) != over) set_highlight(cell_index(v, t), over);
    }
}
public extern "C" void quasar_NSMatrix_mouseUp(u64 v, u64 cmd, u64 e) {
    i64 t = rdi(v, M_CLICKED);
    wri(v, M_CLICKED, -1);
    if (t == -2) {
        u8 x = quasar_NSMatrix_sendAction(v, 0);
        return;
    }
    if (t < 0) return;
    i64 clicks = event.quasar_NSEvent_clickCount(e, 0);
    if (rd(v, M_MODE) == LIST) {
        if (clicks >= 2) quasar_NSMatrix_sendDoubleAction(v, 0);
        else u8 x = quasar_NSMatrix_sendAction(v, 0);
        return;
    }
    set_highlight(cell_index(v, t), false);
    if (index_at(v, point_of(v, e)) == t) click_cell(v, t, event.quasar_NSEvent_modifierFlags(e, 0), clicks);
}
// Arrows and the space bar.
public extern "C" void quasar_NSMatrix_keyDown(u64 v, u64 cmd, u64 e) {
    u16 k = event.quasar_NSEvent_keyCode(e, 0);
    i64 n = rows(v) * cols(v);
    i64 key = rdi(v, M_KEY);
    if (key < 0 || key >= n) key = selected_index(v) >= 0 ? selected_index(v) : 0;
    i64 r = n > 0 ? key / cols(v) : 0;
    i64 c = n > 0 ? key % cols(v) : 0;
    bool arrow = true;
    switch (k) {
        case 123: c = c - 1; break;
        case 124: c = c + 1; break;
        case 125: r = r + 1; break;
        case 126: r = r - 1; break;
        default: arrow = false; break;
    }
    if (n == 0 || !control.enabled(v)) {
        view.quasar_NSResponder_forward(v, sel("keyDown:"), e);
        return;
    }
    if (arrow) {
        if (r < 0 || c < 0 || r >= rows(v) || c >= cols(v) || !enabled_cell(cell_at(v, r, c))) return;
        i64 i = r * cols(v) + c;
        wri(v, M_KEY, i);
        u64 mode = rd(v, M_MODE);
        if (mode == RADIO || mode == LIST) {
            if (mode == LIST) {
                wri(v, M_ANCHOR, i);
                list_extend(v, i, i, false);
            } else {
                select_index(v, i);
            }
            u8 x = quasar_NSMatrix_sendAction(v, 0);
        }
        redisplay(v);
        return;
    }
    if (k == 49) {
        click_cell(v, key, 0, 1);
        return;
    }
    view.quasar_NSResponder_forward(v, sel("keyDown:"), e);
}

// ---- the control's value: the selected cell's --------------------------------------------------

u64 sel_cell(u64 v) { return cell_index(v, selected_index(v)); }
public extern "C" u64 quasar_NSMatrix_objectValue(u64 v, u64 cmd) { return sel_cell(v) != 0 ? msg.send0(sel_cell(v), cmd) : 0; }
public extern "C" u64 quasar_NSMatrix_stringValue(u64 v, u64 cmd) { return sel_cell(v) != 0 ? msg.send0(sel_cell(v), cmd) : control.empty_string(); }
public extern "C" i32 quasar_NSMatrix_intValue(u64 v, u64 cmd) { return sel_cell(v) != 0 ? i32(bitcast::<i64>(msg.send0(sel_cell(v), sel("integerValue")))) : 0; }
public extern "C" i64 quasar_NSMatrix_integerValue(u64 v, u64 cmd) { return sel_cell(v) != 0 ? bitcast::<i64>(msg.send0(sel_cell(v), cmd)) : 0; }
public extern "C" f64 quasar_NSMatrix_doubleValue(u64 v, u64 cmd) { return sel_cell(v) != 0 ? msg.send_ret_double(sel_cell(v), cmd) : 0.0; }
public extern "C" f32 quasar_NSMatrix_floatValue(u64 v, u64 cmd) { return sel_cell(v) != 0 ? f32(msg.send_ret_double(sel_cell(v), sel("doubleValue"))) : 0.0; }
public extern "C" void quasar_NSMatrix_setObject(u64 v, u64 cmd, u64 o) {
    if (sel_cell(v) != 0) u64 x = msg.send1(sel_cell(v), cmd, o);
}
public extern "C" void quasar_NSMatrix_setInteger(u64 v, u64 cmd, i64 i) {
    if (sel_cell(v) != 0) u64 x = msg.send1(sel_cell(v), sel("setIntegerValue:"), bitcast::<u64>(i));
}
public extern "C" void quasar_NSMatrix_setDouble(u64 v, u64 cmd, f64 d) {
    if (sel_cell(v) != 0) msg.send_double(sel_cell(v), sel("setDoubleValue:"), d);
}

// ---- drawing ------------------------------------------------------------------------------------

public extern "C" void quasar_NSMatrix_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 g = control.cg();
    if (g == 0) return;
    if (rd(v, M_DRAWS_BG) != 0 && rd(v, M_BG) != 0) {
        control.fill_color(g, rd(v, M_BG));
        bitmap.quasar_CGContextFillRect(g, view.bounds(v));
    }
    bool focus = control.shows_focus(v);
    i64 key = rdi(v, M_KEY);
    if (key < 0) key = selected_index(v) >= 0 ? selected_index(v) : 0;
    for (i64 i = 0; i < rows(v) * cols(v); i++) {
        u64 c = cell_index(v, i);
        geometry.Rect f = frame_of(v, i);
        if (rd(v, M_DRAWS_CELL_BG) != 0 && rd(v, M_CELL_BG) != 0) {
            control.fill_color(g, rd(v, M_CELL_BG));
            bitmap.quasar_CGContextFillRect(g, f);
        }
        if (control.is_button_cell(c)) {
            control.draw_button_focus(v, c, f, focus && i == key);
            continue;
        }
        bool hl = highlighted(c);
        if (hl) {
            control.fill(g, control.P_ACCENT);
            bitmap.quasar_CGContextFillRect(g, f);
        }
        u64 t = msg.send0(c, sel("title"));
        u64 color = nscolor.system_color(!enabled_cell(c) ? control.P_DISABLED : (hl ? control.P_ON_ACCENT : control.P_TEXT));
        control.draw_text(t, control.cell_font(c), color, control.inset(f, 2.0, 0.0), bitcast::<i64>(rd(c, control.L_ALIGN)));
        if (focus && i == key) control.focus_ring(g, control.inset(f, 1.0, 1.0), 3.0);
    }
}

// ---- from nibs (cocoa/nibcontrols.nc) --------------------------------------------------------------

// The archived cells (checked by the caller: nr × nc cells).
public void nib_cells(u64 v, u64 a, i64 nr, i64 nc) {
    u64 old = cells(v);
    for (i64 i = 0; i < array.count(old); i++) release_cell(v, array.value(old, i));
    object.release(old);
    u64 n = array.make(object.array_callbacks(), true);
    for (i64 i = 0; i < nr * nc; i++) {
        u64 c = msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), bitcast::<u64>(i));
        array.append(n, c);
        adopt(v, c);
    }
    wr(v, M_CELLS, n);
    wri(v, M_ROWS, nr);
    wri(v, M_COLS, nc);
}
// The archived selection; without one (-1), in radio mode, the first cell
// that is on (Quasar's choice: the studied nibs archive -1 with a cell on).
public void nib_selection(u64 v, i64 r, i64 c) {
    if (r >= 0 && c >= 0 && cell_at(v, r, c) != 0) {
        set_selected(v, r * cols(v) + c);
        return;
    }
    if (rd(v, M_MODE) != RADIO) return;
    for (i64 i = 0; i < rows(v) * cols(v); i++) {
        if (on(cell_index(v, i))) {
            set_selected(v, i);
            return;
        }
    }
}
public bool is_cell_object(u64 o) { return is_cell(o); }

// ---- exported symbols -----------------------------------------------------------------------------

public constexpr u32 COUNT = 2;
public str<'static> name(u32 i) {
    if (i == 0) return "_OBJC_CLASS_$_NSMatrix";
    return "_OBJC_METACLASS_$_NSMatrix";
}
public u64 address(u32 i) {
    if (i >= COUNT || matrix_class() == 0) return 0;
    return i == 0 ? matrix_class() : classes.isa(matrix_class());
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
    u64 m = fbase.define("NSMatrix", control.cls(control.C_CONTROL), 0, MATRIX_SIZE);
    unsafe { CLS[0] = m; }
    str frame_t = "{CGRect={CGPoint=dd}{CGSize=dd}}";
    fbase.im(m, "initWithFrame:", "@48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSMatrix_initWithFrame));
    fbase.im(m, "initWithFrame:mode:cellClass:numberOfRows:numberOfColumns:", "@80@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48#56q64q72", base.fn_addr(quasar_NSMatrix_initWithFrameModeCellClass));
    fbase.im(m, "initWithFrame:mode:prototype:numberOfRows:numberOfColumns:", "@80@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16Q48@56q64q72", base.fn_addr(quasar_NSMatrix_initWithFrameModePrototype));
    fbase.im(m, "dealloc", "v16@0:8", base.fn_addr(quasar_NSMatrix_dealloc));
    fbase.im(m, "isFlipped", "c16@0:8", base.fn_addr(quasar_NSMatrix_isFlipped));
    fbase.im(m, "makeCellAtRow:column:", "@32@0:8q16q24", base.fn_addr(quasar_NSMatrix_makeCellAtRowColumn));
    fbase.im(m, "numberOfRows", "q16@0:8", base.fn_addr(quasar_NSMatrix_numberOfRows));
    fbase.im(m, "numberOfColumns", "q16@0:8", base.fn_addr(quasar_NSMatrix_numberOfColumns));
    fbase.im(m, "getNumberOfRows:columns:", "v32@0:8^q16^q24", base.fn_addr(quasar_NSMatrix_getNumberOfRowsColumns));
    fbase.im(m, "cells", "@16@0:8", base.fn_addr(quasar_NSMatrix_cells));
    fbase.im(m, "cellAtRow:column:", "@32@0:8q16q24", base.fn_addr(quasar_NSMatrix_cellAtRowColumn));
    fbase.im(m, "cellWithTag:", "@24@0:8q16", base.fn_addr(quasar_NSMatrix_cellWithTag));
    fbase.im(m, "getRow:column:ofCell:", "c40@0:8^q16^q24@32", base.fn_addr(quasar_NSMatrix_getRowColumnOfCell));
    fbase.im(m, "getRow:column:forPoint:", "c48@0:8^q16^q24{CGPoint=dd}32", base.fn_addr(quasar_NSMatrix_getRowColumnForPoint));
    fbase.im(m, "cellFrameAtRow:column:", "{CGRect={CGPoint=dd}{CGSize=dd}}32@0:8q16q24", base.fn_addr(quasar_NSMatrix_cellFrameAtRowColumn));
    fbase.im(m, "addRow", "v16@0:8", base.fn_addr(quasar_NSMatrix_addRow));
    fbase.im(m, "addColumn", "v16@0:8", base.fn_addr(quasar_NSMatrix_addColumn));
    fbase.im(m, "insertRow:", "v24@0:8q16", base.fn_addr(quasar_NSMatrix_insertRow));
    fbase.im(m, "insertColumn:", "v24@0:8q16", base.fn_addr(quasar_NSMatrix_insertColumn));
    fbase.im(m, "removeRow:", "v24@0:8q16", base.fn_addr(quasar_NSMatrix_removeRow));
    fbase.im(m, "removeColumn:", "v24@0:8q16", base.fn_addr(quasar_NSMatrix_removeColumn));
    fbase.im(m, "renewRows:columns:", "v32@0:8q16q24", base.fn_addr(quasar_NSMatrix_renewRowsColumns));
    fbase.im(m, "addRowWithCells:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_addRowWithCells));
    fbase.im(m, "addColumnWithCells:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_addColumnWithCells));
    fbase.im(m, "insertRow:withCells:", "v32@0:8q16@24", base.fn_addr(quasar_NSMatrix_insertRowWithCells));
    fbase.im(m, "insertColumn:withCells:", "v32@0:8q16@24", base.fn_addr(quasar_NSMatrix_insertColumnWithCells));
    fbase.im(m, "putCell:atRow:column:", "v40@0:8@16q24q32", base.fn_addr(quasar_NSMatrix_putCellAtRowColumn));
    getset(m, "mode", "setMode:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSMatrix_mode), base.fn_addr(quasar_NSMatrix_setMode));
    getset(m, "cellClass", "setCellClass:", "#16@0:8", "v24@0:8#16", base.fn_addr(quasar_NSMatrix_cellClass), base.fn_addr(quasar_NSMatrix_setCellClass));
    getset(m, "prototype", "setPrototype:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_prototype), base.fn_addr(quasar_NSMatrix_setPrototype));
    getset(m, "cellSize", "setCellSize:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSMatrix_cellSize), base.fn_addr(quasar_NSMatrix_setCellSize));
    getset(m, "intercellSpacing", "setIntercellSpacing:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16", base.fn_addr(quasar_NSMatrix_intercellSpacing), base.fn_addr(quasar_NSMatrix_setIntercellSpacing));
    getset(m, "autosizesCells", "setAutosizesCells:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMatrix_autosizesCells), base.fn_addr(quasar_NSMatrix_setAutosizesCells));
    fbase.im(m, "sizeToCells", "v16@0:8", base.fn_addr(quasar_NSMatrix_sizeToCells));
    getset(m, "allowsEmptySelection", "setAllowsEmptySelection:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMatrix_allowsEmptySelection), base.fn_addr(quasar_NSMatrix_setAllowsEmptySelection));
    getset(m, "isSelectionByRect", "setSelectionByRect:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMatrix_isSelectionByRect), base.fn_addr(quasar_NSMatrix_setSelectionByRect));
    getset(m, "tabKeyTraversesCells", "setTabKeyTraversesCells:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMatrix_tabKeyTraversesCells), base.fn_addr(quasar_NSMatrix_setTabKeyTraversesCells));
    getset(m, "drawsBackground", "setDrawsBackground:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMatrix_drawsBackground), base.fn_addr(quasar_NSMatrix_setDrawsBackground));
    getset(m, "drawsCellBackground", "setDrawsCellBackground:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSMatrix_drawsCellBackground), base.fn_addr(quasar_NSMatrix_setDrawsCellBackground));
    getset(m, "backgroundColor", "setBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_backgroundColor), base.fn_addr(quasar_NSMatrix_setBackgroundColor));
    getset(m, "cellBackgroundColor", "setCellBackgroundColor:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_cellBackgroundColor), base.fn_addr(quasar_NSMatrix_setCellBackgroundColor));
    getset(m, "doubleAction", "setDoubleAction:", ":16@0:8", "v24@0:8:16", base.fn_addr(quasar_NSMatrix_doubleAction), base.fn_addr(quasar_NSMatrix_setDoubleAction));
    getset(m, "keyCell", "setKeyCell:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_keyCell), base.fn_addr(quasar_NSMatrix_setKeyCell));
    fbase.im(m, "selectedCell", "@16@0:8", base.fn_addr(quasar_NSMatrix_selectedCell));
    fbase.im(m, "selectedCells", "@16@0:8", base.fn_addr(quasar_NSMatrix_selectedCells));
    fbase.im(m, "selectedRow", "q16@0:8", base.fn_addr(quasar_NSMatrix_selectedRow));
    fbase.im(m, "selectedColumn", "q16@0:8", base.fn_addr(quasar_NSMatrix_selectedColumn));
    fbase.im(m, "selectCellAtRow:column:", "v32@0:8q16q24", base.fn_addr(quasar_NSMatrix_selectCellAtRowColumn));
    fbase.im(m, "selectCellWithTag:", "c24@0:8q16", base.fn_addr(quasar_NSMatrix_selectCellWithTag));
    fbase.im(m, "selectAll:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_selectAll));
    fbase.im(m, "deselectAllCells", "v16@0:8", base.fn_addr(quasar_NSMatrix_deselectAllCells));
    fbase.im(m, "deselectSelectedCell", "v16@0:8", base.fn_addr(quasar_NSMatrix_deselectSelectedCell));
    fbase.im(m, "setState:atRow:column:", "v40@0:8q16q24q32", base.fn_addr(quasar_NSMatrix_setStateAtRowColumn));
    fbase.im(m, "highlightCell:atRow:column:", "v36@0:8c16q20q28", base.fn_addr(quasar_NSMatrix_highlightCellAtRowColumn));
    fbase.im(m, "sendAction", "c16@0:8", base.fn_addr(quasar_NSMatrix_sendAction));
    fbase.im(m, "sendDoubleAction", "v16@0:8", base.fn_addr(quasar_NSMatrix_sendDoubleAction));
    fbase.im(m, "mouseDown:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_mouseDown));
    fbase.im(m, "mouseDragged:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_mouseDragged));
    fbase.im(m, "mouseUp:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_mouseUp));
    fbase.im(m, "keyDown:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_keyDown));
    fbase.im(m, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_NSMatrix_drawRect));
    fbase.im(m, "objectValue", "@16@0:8", base.fn_addr(quasar_NSMatrix_objectValue));
    fbase.im(m, "stringValue", "@16@0:8", base.fn_addr(quasar_NSMatrix_stringValue));
    fbase.im(m, "intValue", "i16@0:8", base.fn_addr(quasar_NSMatrix_intValue));
    fbase.im(m, "integerValue", "q16@0:8", base.fn_addr(quasar_NSMatrix_integerValue));
    fbase.im(m, "doubleValue", "d16@0:8", base.fn_addr(quasar_NSMatrix_doubleValue));
    fbase.im(m, "floatValue", "f16@0:8", base.fn_addr(quasar_NSMatrix_floatValue));
    fbase.im(m, "setObjectValue:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_setObject));
    fbase.im(m, "setStringValue:", "v24@0:8@16", base.fn_addr(quasar_NSMatrix_setObject));
    fbase.im(m, "setIntegerValue:", "v24@0:8q16", base.fn_addr(quasar_NSMatrix_setInteger));
    fbase.im(m, "setDoubleValue:", "v24@0:8d16", base.fn_addr(quasar_NSMatrix_setDouble));
}
