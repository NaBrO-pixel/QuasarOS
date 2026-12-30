// emulator.cocoa.cells: NSSliderCell, NSStepperCell and NSSegmentedCell
// (docs/APPKIT.md A13c, AD-16; docs/FRAMEWORKS.md §7e), from AppKit's
// documentation of the three classes.
//
// Each is an NSActionCell subclass that holds its control's state: the
// slider's minimum, maximum, tick marks, alternate increment and
// orientation; the stepper's minimum, maximum, increment, wrapping and
// autorepeat; the segmented control's segments (label, image, width,
// enabled, selected, tag), tracking mode and style. NSSlider, NSStepper
// and NSSegmentedControl (cocoa/fields.nc) are cell classes' controls in
// the AppKit sense: their accessors are their cell's, sent by message, and
// their tracking and drawing ask the cell by message too, so a program's
// subclass of a cell, set with setCell: or +cellClass, or decoded from a
// nib, has its overrides of these methods reached.
//
// The value of a slider or stepper cell is a number within its minimum
// and maximum (set values are clamped, and setting the minimum or maximum
// clamps the value again), as the controls' documentation describes.
// Drawing stays the control's (drawWithFrame:inView: and the other cell
// drawing methods are not provided, A6's "not done"), so a subclass that
// overrides drawing is not reached.
@mode(controlled) module emulator.cocoa.cells;
import emulator.cocoa.control;
import emulator.cocoa.msg;
import emulator.cocoa.view;
import emulator.graphics.geometry;
import emulator.libraries.cf.number;
import emulator.libraries.cf.base;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return control.getf(o, off); }
void setf(u64 o, u64 off, f64 v) { control.setf(o, off, v); }
f64 clampf(f64 x, f64 lo, f64 hi) {
    if (x < lo) return lo;
    if (x > hi) return hi;
    return x;
}

// 0 NSSliderCell, 1 NSStepperCell, 2 NSSegmentedCell.
static u64[3] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }
public u64 slider_cell_class() { return cls(0); }
public u64 stepper_cell_class() { return cls(1); }
public u64 segmented_cell_class() { return cls(2); }
bool kind(u64 o, u64 k) { return o != 0 && k != 0 && fbase.kind_of(o, k); }
public bool is_slider_cell(u64 o) { return kind(o, cls(0)); }
public bool is_stepper_cell(u64 o) { return kind(o, cls(1)); }
public bool is_segmented_cell(u64 o) { return kind(o, cls(2)); }

// Stores d as the cell's value (a number), by NSCell's own
// setObjectValue: (NSCell's other value setters come to setObjectValue:
// by message, so overriding it clamps them all).
void store_double(u64 c, f64 d) {
    u64 n = number.make_double(d);
    control.quasar_NSCell_setObjectValue(c, 0, n);
    fbase.release(n);
}
// A value given as an object: its doubleValue, or 0.
f64 object_double(u64 o) {
    if (o != 0 && msg.responds(o, sel("doubleValue"))) return msg.send_ret_double(o, sel("doubleValue"));
    return 0.0;
}

// ---- NSSliderCell ---------------------------------------------------------------------------------
//
// After NSCell: +0 minValue, +8 maxValue, +16 vertical (0 by the control
// view's frame, 1 horizontal, 2 vertical), +24 numberOfTickMarks,
// +32 allowsTickMarkValuesOnly, +40 altIncrementValue.
constexpr u64 SC_MIN = u64(control.CELL_SIZE) + 0;
constexpr u64 SC_MAX = u64(control.CELL_SIZE) + 8;
constexpr u64 SC_VERTICAL = u64(control.CELL_SIZE) + 16;
constexpr u64 SC_TICKS = u64(control.CELL_SIZE) + 24;
constexpr u64 SC_ONLY_TICKS = u64(control.CELL_SIZE) + 32;
constexpr u64 SC_ALT = u64(control.CELL_SIZE) + 40;
public constexpr u32 SLIDER_CELL_SIZE = control.CELL_SIZE + 48;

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
i64 sticks(u64 c) { return bitcast::<i64>(base.load64(c + SC_TICKS)); }
bool sonly(u64 c) { return base.load64(c + SC_ONLY_TICKS) != 0; }
// The value stored: within min and max.
void slider_store(u64 c, f64 d) { store_double(c, clampf(d, getf(c, SC_MIN), getf(c, SC_MAX))); }
// With tick mark values only, the value moves to the closest tick mark
// when the tick marks change (as A6 had it; values set are not moved).
void slider_snap(u64 c) {
    if (sonly(c) && sticks(c) > 0) slider_store(c, closest_tick(control.double_value(c), getf(c, SC_MIN), getf(c, SC_MAX), sticks(c)));
}
public extern "C" u64 quasar_NSSliderCell_init(u64 c, u64 cmd) {
    u64 x = control.quasar_NSCell_init(c, cmd);
    setf(c, SC_MAX, 1.0);
    base.store64(c + control.L_CONTINUOUS, 1);
    store_double(c, 0.0);
    return c;
}
public extern "C" u64 quasar_NSSliderCell_copyWithZone(u64 c, u64 cmd, u64 z) {
    u64 n = control.quasar_NSCell_copyWithZone(c, cmd, z);
    base.copy(n + u64(control.CELL_SIZE), c + u64(control.CELL_SIZE), usize(SLIDER_CELL_SIZE - control.CELL_SIZE));
    return n;
}
public extern "C" void quasar_NSSliderCell_setObjectValue(u64 c, u64 cmd, u64 o) { slider_store(c, object_double(o)); }
public extern "C" f64 quasar_NSSliderCell_minValue(u64 c, u64 cmd) { return getf(c, SC_MIN); }
public extern "C" void quasar_NSSliderCell_setMinValue(u64 c, u64 cmd, f64 d) {
    setf(c, SC_MIN, d);
    slider_store(c, control.double_value(c));
}
public extern "C" f64 quasar_NSSliderCell_maxValue(u64 c, u64 cmd) { return getf(c, SC_MAX); }
public extern "C" void quasar_NSSliderCell_setMaxValue(u64 c, u64 cmd, f64 d) {
    setf(c, SC_MAX, d);
    slider_store(c, control.double_value(c));
}
public extern "C" f64 quasar_NSSliderCell_altIncrementValue(u64 c, u64 cmd) { return getf(c, SC_ALT); }
public extern "C" void quasar_NSSliderCell_setAltIncrementValue(u64 c, u64 cmd, f64 d) { setf(c, SC_ALT, d); }
public extern "C" i64 quasar_NSSliderCell_numberOfTickMarks(u64 c, u64 cmd) { return sticks(c); }
public extern "C" void quasar_NSSliderCell_setNumberOfTickMarks(u64 c, u64 cmd, i64 n) {
    base.store64(c + SC_TICKS, bitcast::<u64>(n < 0 ? 0 : n));
    slider_snap(c);
    control.changed(c);
}
public extern "C" u8 quasar_NSSliderCell_allowsTickMarkValuesOnly(u64 c, u64 cmd) { return sonly(c) ? 1 : 0; }
public extern "C" void quasar_NSSliderCell_setAllowsTickMarkValuesOnly(u64 c, u64 cmd, u8 b) {
    base.store64(c + SC_ONLY_TICKS, b != 0 ? 1 : 0);
    slider_snap(c);
}
public extern "C" f64 quasar_NSSliderCell_tickMarkValueAtIndex(u64 c, u64 cmd, i64 i) {
    if (i < 0 || i >= sticks(c)) fbase.raise(fbase.RANGE, "-[NSSliderCell tickMarkValueAtIndex:]: index out of bounds");
    return tick_value(i, getf(c, SC_MIN), getf(c, SC_MAX), sticks(c));
}
public extern "C" f64 quasar_NSSliderCell_closestTickMarkValueToValue(u64 c, u64 cmd, f64 d) {
    return sticks(c) == 0 ? d : closest_tick(d, getf(c, SC_MIN), getf(c, SC_MAX), sticks(c));
}
// Vertical as set, else as the control view's bounds are (taller than
// wide), else horizontal.
public extern "C" u8 quasar_NSSliderCell_isVertical(u64 c, u64 cmd) {
    u64 o = base.load64(c + SC_VERTICAL);
    if (o != 0) return o == 2 ? 1 : 0;
    u64 v = base.load64(c + control.L_VIEW);
    if (v == 0) return 0;
    geometry.Rect b = view.bounds(v);
    return b.size.height > b.size.width ? 1 : 0;
}
public extern "C" void quasar_NSSliderCell_setVertical(u64 c, u64 cmd, u8 b) {
    base.store64(c + SC_VERTICAL, b != 0 ? 2 : 1);
    control.changed(c);
}

// ---- NSStepperCell --------------------------------------------------------------------------------
//
// After NSCell: +0 minValue, +8 maxValue, +16 increment, +24 valueWraps,
// +32 autorepeat.
constexpr u64 PC_MIN = u64(control.CELL_SIZE) + 0;
constexpr u64 PC_MAX = u64(control.CELL_SIZE) + 8;
constexpr u64 PC_INC = u64(control.CELL_SIZE) + 16;
constexpr u64 PC_WRAPS = u64(control.CELL_SIZE) + 24;
constexpr u64 PC_AUTOREPEAT = u64(control.CELL_SIZE) + 32;
public constexpr u32 STEPPER_CELL_SIZE = control.CELL_SIZE + 40;

void stepper_store(u64 c, f64 d) { store_double(c, clampf(d, getf(c, PC_MIN), getf(c, PC_MAX))); }
public extern "C" u64 quasar_NSStepperCell_init(u64 c, u64 cmd) {
    u64 x = control.quasar_NSCell_init(c, cmd);
    setf(c, PC_MAX, 100.0);
    setf(c, PC_INC, 1.0);
    base.store64(c + PC_AUTOREPEAT, 1);
    store_double(c, 0.0);
    return c;
}
public extern "C" u64 quasar_NSStepperCell_copyWithZone(u64 c, u64 cmd, u64 z) {
    u64 n = control.quasar_NSCell_copyWithZone(c, cmd, z);
    base.copy(n + u64(control.CELL_SIZE), c + u64(control.CELL_SIZE), usize(STEPPER_CELL_SIZE - control.CELL_SIZE));
    return n;
}
public extern "C" void quasar_NSStepperCell_setObjectValue(u64 c, u64 cmd, u64 o) { stepper_store(c, object_double(o)); }
public extern "C" f64 quasar_NSStepperCell_minValue(u64 c, u64 cmd) { return getf(c, PC_MIN); }
public extern "C" void quasar_NSStepperCell_setMinValue(u64 c, u64 cmd, f64 d) {
    setf(c, PC_MIN, d);
    stepper_store(c, control.double_value(c));
}
public extern "C" f64 quasar_NSStepperCell_maxValue(u64 c, u64 cmd) { return getf(c, PC_MAX); }
public extern "C" void quasar_NSStepperCell_setMaxValue(u64 c, u64 cmd, f64 d) {
    setf(c, PC_MAX, d);
    stepper_store(c, control.double_value(c));
}
public extern "C" f64 quasar_NSStepperCell_increment(u64 c, u64 cmd) { return getf(c, PC_INC); }
public extern "C" void quasar_NSStepperCell_setIncrement(u64 c, u64 cmd, f64 d) { setf(c, PC_INC, d); }
public extern "C" u8 quasar_NSStepperCell_valueWraps(u64 c, u64 cmd) { return base.load64(c + PC_WRAPS) != 0 ? 1 : 0; }
public extern "C" void quasar_NSStepperCell_setValueWraps(u64 c, u64 cmd, u8 b) { base.store64(c + PC_WRAPS, b != 0 ? 1 : 0); }
public extern "C" u8 quasar_NSStepperCell_autorepeat(u64 c, u64 cmd) { return base.load64(c + PC_AUTOREPEAT) != 0 ? 1 : 0; }
public extern "C" void quasar_NSStepperCell_setAutorepeat(u64 c, u64 cmd, u8 b) { base.store64(c + PC_AUTOREPEAT, b != 0 ? 1 : 0); }

// ---- NSSegmentedCell ------------------------------------------------------------------------------
//
// After NSCell: +0 the number of segments, +8 the segments (a buffer of
// SEG_STRIDE bytes each: label, image (both retained), width, 1 when
// disabled, selected, tag), +16 trackingMode, +24 segmentStyle.
constexpr u64 GC_COUNT = u64(control.CELL_SIZE) + 0;
constexpr u64 GC_SEGS = u64(control.CELL_SIZE) + 8;
constexpr u64 GC_TRACKING = u64(control.CELL_SIZE) + 16;
constexpr u64 GC_STYLE = u64(control.CELL_SIZE) + 24;
public constexpr u32 SEGMENTED_CELL_SIZE = control.CELL_SIZE + 32;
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

i64 seg_count(u64 c) { return bitcast::<i64>(base.load64(c + GC_COUNT)); }
u64 seg(u64 c, i64 i) { return base.load64(c + GC_SEGS) + u64(i) * SEG_STRIDE; }
u64 tracking(u64 c) { return base.load64(c + GC_TRACKING); }
void check_segment(u64 c, i64 i, str what) {
    if (i < 0 || i >= seg_count(c)) fbase.raise(fbase.RANGE, what);
}
public extern "C" void quasar_NSSegmentedCell_setSegmentCount(u64 c, u64 cmd, i64 n0) {
    i64 n = n0 < 0 ? 0 : n0;
    i64 old = seg_count(c);
    u64 buf = n == 0 ? 0 : base.mem_alloc(usize(u64(n) * SEG_STRIDE));
    u64 ob = base.load64(c + GC_SEGS);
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
    base.store64(c + GC_SEGS, buf);
    base.store64(c + GC_COUNT, bitcast::<u64>(n));
    control.changed(c);
}
public extern "C" i64 quasar_NSSegmentedCell_segmentCount(u64 c, u64 cmd) { return seg_count(c); }
public extern "C" void quasar_NSSegmentedCell_dealloc(u64 c, u64 cmd) {
    quasar_NSSegmentedCell_setSegmentCount(c, 0, 0);
    control.quasar_NSCell_dealloc(c, cmd);
}
// A copy has its own segments (labels and images retained again).
public extern "C" u64 quasar_NSSegmentedCell_copyWithZone(u64 c, u64 cmd, u64 z) {
    u64 n = control.quasar_NSCell_copyWithZone(c, cmd, z);
    base.copy(n + u64(control.CELL_SIZE), c + u64(control.CELL_SIZE), usize(SEGMENTED_CELL_SIZE - control.CELL_SIZE));
    i64 k = seg_count(c);
    u64 buf = k == 0 ? 0 : base.mem_alloc(usize(u64(k) * SEG_STRIDE));
    if (k > 0) base.copy(buf, base.load64(c + GC_SEGS), usize(u64(k) * SEG_STRIDE));
    for (i64 i = 0; i < k; i++) {
        u64 s = buf + u64(i) * SEG_STRIDE;
        u64 a = base.load64(s + SG_LABEL);
        if (a != 0) fbase.retain(a);
        a = base.load64(s + SG_IMAGE);
        if (a != 0) fbase.retain(a);
    }
    base.store64(n + GC_SEGS, buf);
    return n;
}
public extern "C" void quasar_NSSegmentedCell_setLabel(u64 c, u64 cmd, u64 s, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell setLabel:forSegment:]: segment index out of bounds");
    control.swap(seg(c, i), SG_LABEL, s, true);
    control.changed(c);
}
public extern "C" u64 quasar_NSSegmentedCell_label(u64 c, u64 cmd, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell labelForSegment:]: segment index out of bounds");
    return base.load64(seg(c, i) + SG_LABEL);
}
public extern "C" void quasar_NSSegmentedCell_setImage(u64 c, u64 cmd, u64 img, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell setImage:forSegment:]: segment index out of bounds");
    control.swap(seg(c, i), SG_IMAGE, img, false);
    control.changed(c);
}
public extern "C" u64 quasar_NSSegmentedCell_image(u64 c, u64 cmd, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell imageForSegment:]: segment index out of bounds");
    return base.load64(seg(c, i) + SG_IMAGE);
}
public extern "C" void quasar_NSSegmentedCell_setWidth(u64 c, u64 cmd, f64 w, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell setWidth:forSegment:]: segment index out of bounds");
    setf(seg(c, i), SG_WIDTH, w < 0.0 ? 0.0 : w);
    control.changed(c);
}
public extern "C" f64 quasar_NSSegmentedCell_width(u64 c, u64 cmd, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell widthForSegment:]: segment index out of bounds");
    return getf(seg(c, i), SG_WIDTH);
}
public extern "C" void quasar_NSSegmentedCell_setEnabledFor(u64 c, u64 cmd, u8 b, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell setEnabled:forSegment:]: segment index out of bounds");
    base.store64(seg(c, i) + SG_DISABLED, b != 0 ? 0 : 1);
    control.changed(c);
}
public extern "C" u8 quasar_NSSegmentedCell_isEnabledFor(u64 c, u64 cmd, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell isEnabledForSegment:]: segment index out of bounds");
    return base.load64(seg(c, i) + SG_DISABLED) == 0 ? 1 : 0;
}
public extern "C" void quasar_NSSegmentedCell_setTagFor(u64 c, u64 cmd, i64 t, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell setTag:forSegment:]: segment index out of bounds");
    base.store64(seg(c, i) + SG_TAG, bitcast::<u64>(t));
}
public extern "C" i64 quasar_NSSegmentedCell_tagFor(u64 c, u64 cmd, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell tagForSegment:]: segment index out of bounds");
    return bitcast::<i64>(base.load64(seg(c, i) + SG_TAG));
}
// Selecting a segment: unless the tracking mode is select any, the others
// are deselected.
void set_selected(u64 c, i64 i, bool on) {
    if (on && tracking(c) != SELECT_ANY) {
        for (i64 k = 0; k < seg_count(c); k++) base.store64(seg(c, k) + SG_SELECTED, 0);
    }
    base.store64(seg(c, i) + SG_SELECTED, on ? 1 : 0);
    control.changed(c);
}
public extern "C" void quasar_NSSegmentedCell_setSelectedFor(u64 c, u64 cmd, u8 b, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell setSelected:forSegment:]: segment index out of bounds");
    set_selected(c, i, b != 0);
}
public extern "C" u8 quasar_NSSegmentedCell_isSelectedFor(u64 c, u64 cmd, i64 i) {
    check_segment(c, i, "-[NSSegmentedCell isSelectedForSegment:]: segment index out of bounds");
    return base.load64(seg(c, i) + SG_SELECTED) != 0 ? 1 : 0;
}
// selectedSegment: the selected segment (the last selected with select
// any), or -1.
public extern "C" i64 quasar_NSSegmentedCell_selectedSegment(u64 c, u64 cmd) {
    i64 found = -1;
    for (i64 k = 0; k < seg_count(c); k++) {
        if (base.load64(seg(c, k) + SG_SELECTED) != 0) {
            found = k;
            if (tracking(c) != SELECT_ANY) return k;
        }
    }
    return found;
}
public extern "C" void quasar_NSSegmentedCell_setSelectedSegment(u64 c, u64 cmd, i64 i) {
    if (i == -1) {
        for (i64 k = 0; k < seg_count(c); k++) base.store64(seg(c, k) + SG_SELECTED, 0);
        control.changed(c);
        return;
    }
    check_segment(c, i, "-[NSSegmentedCell setSelectedSegment:]: segment index out of bounds");
    set_selected(c, i, true);
}
public extern "C" u8 quasar_NSSegmentedCell_selectSegmentWithTag(u64 c, u64 cmd, i64 t) {
    for (i64 k = 0; k < seg_count(c); k++) {
        if (bitcast::<i64>(base.load64(seg(c, k) + SG_TAG)) == t) {
            set_selected(c, k, true);
            return 1;
        }
    }
    return 0;
}
public extern "C" u64 quasar_NSSegmentedCell_trackingMode(u64 c, u64 cmd) { return tracking(c); }
public extern "C" void quasar_NSSegmentedCell_setTrackingMode(u64 c, u64 cmd, u64 m) { base.store64(c + GC_TRACKING, m); }
public extern "C" u64 quasar_NSSegmentedCell_segmentStyle(u64 c, u64 cmd) { return base.load64(c + GC_STYLE); }
public extern "C" void quasar_NSSegmentedCell_setSegmentStyle(u64 c, u64 cmd, u64 s) {
    base.store64(c + GC_STYLE, s);
    control.changed(c);
}

// ---- exported symbols -----------------------------------------------------------------------------

public constexpr u32 COUNT = 6;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSSliderCell";
        case 1: return "_OBJC_CLASS_$_NSStepperCell";
        case 2: return "_OBJC_CLASS_$_NSSegmentedCell";
        case 3: return "_OBJC_METACLASS_$_NSSliderCell";
        case 4: return "_OBJC_METACLASS_$_NSStepperCell";
        default: return "_OBJC_METACLASS_$_NSSegmentedCell";
    }
}
public u64 address(u32 i) {
    if (i >= COUNT) return 0;
    u64 c = cls(i % 3);
    if (c == 0) return 0;
    return i < 3 ? c : classes.isa(c);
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
    u64 acell = control.cls(control.C_ACTION_CELL);
    u64 sc = fbase.define("NSSliderCell", acell, 0, SLIDER_CELL_SIZE);
    u64 pc = fbase.define("NSStepperCell", acell, 0, STEPPER_CELL_SIZE);
    u64 gc = fbase.define("NSSegmentedCell", acell, 0, SEGMENTED_CELL_SIZE);
    unsafe {
        CLS[0] = sc;
        CLS[1] = pc;
        CLS[2] = gc;
    }

    fbase.im(sc, "init", "@16@0:8", base.fn_addr(quasar_NSSliderCell_init));
    fbase.im(sc, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSSliderCell_copyWithZone));
    // The value setters come to setObjectValue:, which clamps (a string
    // or other object: its doubleValue).
    fbase.im(sc, "setObjectValue:", "v24@0:8@16", base.fn_addr(quasar_NSSliderCell_setObjectValue));
    getset(sc, "minValue", "setMinValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSSliderCell_minValue), base.fn_addr(quasar_NSSliderCell_setMinValue));
    getset(sc, "maxValue", "setMaxValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSSliderCell_maxValue), base.fn_addr(quasar_NSSliderCell_setMaxValue));
    getset(sc, "altIncrementValue", "setAltIncrementValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSSliderCell_altIncrementValue), base.fn_addr(quasar_NSSliderCell_setAltIncrementValue));
    getset(sc, "numberOfTickMarks", "setNumberOfTickMarks:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSliderCell_numberOfTickMarks), base.fn_addr(quasar_NSSliderCell_setNumberOfTickMarks));
    getset(sc, "allowsTickMarkValuesOnly", "setAllowsTickMarkValuesOnly:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSliderCell_allowsTickMarkValuesOnly), base.fn_addr(quasar_NSSliderCell_setAllowsTickMarkValuesOnly));
    fbase.im(sc, "tickMarkValueAtIndex:", "d24@0:8q16", base.fn_addr(quasar_NSSliderCell_tickMarkValueAtIndex));
    fbase.im(sc, "closestTickMarkValueToValue:", "d24@0:8d16", base.fn_addr(quasar_NSSliderCell_closestTickMarkValueToValue));
    getset(sc, "isVertical", "setVertical:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSliderCell_isVertical), base.fn_addr(quasar_NSSliderCell_setVertical));

    fbase.im(pc, "init", "@16@0:8", base.fn_addr(quasar_NSStepperCell_init));
    fbase.im(pc, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSStepperCell_copyWithZone));
    fbase.im(pc, "setObjectValue:", "v24@0:8@16", base.fn_addr(quasar_NSStepperCell_setObjectValue));
    getset(pc, "minValue", "setMinValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStepperCell_minValue), base.fn_addr(quasar_NSStepperCell_setMinValue));
    getset(pc, "maxValue", "setMaxValue:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStepperCell_maxValue), base.fn_addr(quasar_NSStepperCell_setMaxValue));
    getset(pc, "increment", "setIncrement:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSStepperCell_increment), base.fn_addr(quasar_NSStepperCell_setIncrement));
    getset(pc, "valueWraps", "setValueWraps:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSStepperCell_valueWraps), base.fn_addr(quasar_NSStepperCell_setValueWraps));
    getset(pc, "autorepeat", "setAutorepeat:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSStepperCell_autorepeat), base.fn_addr(quasar_NSStepperCell_setAutorepeat));

    fbase.im(gc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSSegmentedCell_dealloc));
    fbase.im(gc, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSSegmentedCell_copyWithZone));
    getset(gc, "segmentCount", "setSegmentCount:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_segmentCount), base.fn_addr(quasar_NSSegmentedCell_setSegmentCount));
    getset(gc, "selectedSegment", "setSelectedSegment:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_selectedSegment), base.fn_addr(quasar_NSSegmentedCell_setSelectedSegment));
    fbase.im(gc, "selectSegmentWithTag:", "c24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_selectSegmentWithTag));
    fbase.im(gc, "setLabel:forSegment:", "v32@0:8@16q24", base.fn_addr(quasar_NSSegmentedCell_setLabel));
    fbase.im(gc, "labelForSegment:", "@24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_label));
    fbase.im(gc, "setImage:forSegment:", "v32@0:8@16q24", base.fn_addr(quasar_NSSegmentedCell_setImage));
    fbase.im(gc, "imageForSegment:", "@24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_image));
    fbase.im(gc, "setWidth:forSegment:", "v32@0:8d16q24", base.fn_addr(quasar_NSSegmentedCell_setWidth));
    fbase.im(gc, "widthForSegment:", "d24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_width));
    fbase.im(gc, "setEnabled:forSegment:", "v28@0:8c16q20", base.fn_addr(quasar_NSSegmentedCell_setEnabledFor));
    fbase.im(gc, "isEnabledForSegment:", "c24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_isEnabledFor));
    fbase.im(gc, "setSelected:forSegment:", "v28@0:8c16q20", base.fn_addr(quasar_NSSegmentedCell_setSelectedFor));
    fbase.im(gc, "isSelectedForSegment:", "c24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_isSelectedFor));
    fbase.im(gc, "setTag:forSegment:", "v32@0:8q16q24", base.fn_addr(quasar_NSSegmentedCell_setTagFor));
    fbase.im(gc, "tagForSegment:", "q24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_tagFor));
    getset(gc, "trackingMode", "setTrackingMode:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSSegmentedCell_trackingMode), base.fn_addr(quasar_NSSegmentedCell_setTrackingMode));
    getset(gc, "segmentStyle", "setSegmentStyle:", "q16@0:8", "v24@0:8q16", base.fn_addr(quasar_NSSegmentedCell_segmentStyle), base.fn_addr(quasar_NSSegmentedCell_setSegmentStyle));
}
