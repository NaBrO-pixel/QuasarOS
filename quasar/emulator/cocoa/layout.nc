// emulator.cocoa.layout: Auto Layout - NSLayoutConstraint, the layout
// anchors (NSLayoutAnchor, NSLayoutXAxisAnchor, NSLayoutYAxisAnchor,
// NSLayoutDimension), NSView's and NSWindow's constraint-based layout and
// the intrinsic content sizes of the controls (docs/FRAMEWORKS.md §7g,
// docs/APPKIT.md A7), from AppKit's documentation. The solver is
// cocoa/lsolve.nc.
//
// A constraint says first.attribute RELATION multiplier * second.attribute
// + constant, with a priority (1..1000; 1000 required). Attributes are in
// the layout's coordinates: x grows to the right and y DOWN (top is less
// than bottom), whatever the views' flippedness, as in AppKit: leading and
// trailing are left and right (left-to-right only). The margin
// attributes are not provided (a constraint with one raises).
//
// Baselines (A12b): lastBaseline (11, also NSLayoutAttributeBaseline) and
// firstBaseline (12) are y attributes. A view's are at
// firstBaselineOffsetFromTop below its top and lastBaselineOffsetFromBottom
// above its bottom. A view with no text has its first baseline at its top
// and its last at its bottom (both offsets 0, NSView's documented
// default). Quasar's text fields, buttons (every type) and pop-up buttons
// draw one line of their cell's font centred in a rectangle centred in
// their bounds (control.nc's draw_text): their baselines are where that
// line's are, half their height down less half the line's height, plus
// the line's ascent ("Xg" in the cell's font: a title whose characters
// come from a fallback font of other metrics is drawn a little off it),
// so in the solver a baseline is top + 0.5 * height + a constant, and it
// follows the height the solution gives. A class that overrides
// firstBaselineOffsetFromTop or lastBaselineOffsetFromBottom is asked
// when the layout starts (its offset then fixed for that layout).
// viewForFirstBaselineLayout and viewForLastBaselineLayout are not
// provided (a view's baselines are its own).
//
// Activating a constraint installs it on the nearest common ancestor of
// its items (the item itself for one item); without one it raises
// NSGenericException. A view's constraints are those installed on it.
// Removing a view from its superview deactivates the constraints that
// join a view in its subtree to one outside.
//
// The layout of a root - a window's content view, or the topmost
// ancestor of a view outside a window - solves together every active
// constraint installed in its subtree: each view an item of one gets four
// variables (left, top, width, height in the root's layout coordinates).
// The root's frame is fixed (a window's content view is sized by the
// window: constraints do not resize windows). A participating view whose
// translatesAutoresizingMaskIntoConstraints is YES (the default for views
// made in code) keeps its frame: required constraints fix it relative to
// its superview (all of its frame, whatever its autoresizing mask). A
// view with NO gets its frame from the solution; its intrinsic content
// size, if it has one along an axis, adds size <= intrinsic at its content
// hugging priority (250 by default) and size >= intrinsic at its
// compression resistance priority (750). Unsatisfiable required
// constraints are broken (cocoa/lsolve.nc says which) and logged as
// AppKit logs them; the others are then satisfied as well as they can be.
// Frames are rounded to whole points by their edges (the backing grid at
// scale 1; text intrinsic sizes are rounded up) and set (setFrame:),
// superviews first, then every view of the
// subtree is sent layout (NSView's does nothing).
//
// When: a change that can move something (activating, deactivating,
// constant and priority changes, invalidateIntrinsicContentSize, a cell's
// change, the root or a fixed participant resized or moved, views added
// and removed, setNeedsLayout:YES) marks the root's layout dirty and its
// window as needing display; the window lays out before it displays.
// layoutSubtreeIfNeeded and the window's layoutIfNeeded lay out at once.
// updateConstraints is sent first to views marked with
// setNeedsUpdateConstraints:YES (subviews first). fittingSize solves a
// view's subtree with its own size free, as small as the constraints
// allow (the size at priority 50, NSLayoutPriorityFittingSizeCompression).
//
// Not done: the visual format language, alignment rects,
// right-to-left, layout guides, constraint animation, window sizes from
// constraints, ambiguity checking (an ambiguous layout gets some answer).
@mode(controlled) module emulator.cocoa.layout;
import emulator.cocoa.control;
import emulator.cocoa.fields;
import emulator.cocoa.lsolve;
import emulator.cocoa.menu;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.foundation;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

public constexpr i64 LEFT = 1;
public constexpr i64 RIGHT = 2;
public constexpr i64 TOP = 3;
public constexpr i64 BOTTOM = 4;
public constexpr i64 LEADING = 5;
public constexpr i64 TRAILING = 6;
public constexpr i64 WIDTH = 7;
public constexpr i64 HEIGHT = 8;
public constexpr i64 CENTER_X = 9;
public constexpr i64 CENTER_Y = 10;
public constexpr i64 LAST_BASELINE = 11;
public constexpr i64 FIRST_BASELINE = 12;
public constexpr i64 LESS = -1;
public constexpr i64 EQUAL = 0;
public constexpr i64 GREATER = 1;
public constexpr f64 NO_METRIC = -1.0;

// ---- classes and small helpers -------------------------------------------------------------------

constexpr u32 NCLASSES = 6;
static u64[6] CLS = {};
// 0 NSLayoutConstraint, 1 NSLayoutAnchor, 2 NSLayoutXAxisAnchor,
// 3 NSLayoutYAxisAnchor, 4 NSLayoutDimension, 5 _QuasarLayoutRecord.
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }
u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
i64 geti(u64 o, u64 off) { return bitcast::<i64>(base.load64(o + off)); }
u64 new_of(u32 c) { return msg.send0(msg.send0(fbase.cls(c), msg.get(msg.ALLOC)), msg.get(msg.INIT)); }
u64 count_of(u64 a) { return a == 0 ? 0 : msg.send0(a, msg.get(msg.COUNT)); }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }

// ---- NSLayoutConstraint ---------------------------------------------------------------------------
//
// +8 the first item (not retained), +16 its attribute, +24 the relation,
// +32 the second item (not retained; 0 for none), +40 its attribute, +48
// the multiplier, +56 the constant, +64 the priority (f64), +72 1 when
// active, +80 the identifier (retained), +88 the view holding it, +96
// extra terms (Quasar's own constraints, e.g. a stack view's equal
// spacing: item, attribute, coefficient; mem) and +104 their count.
constexpr u64 K_FIRST = 8;
constexpr u64 K_FATTR = 16;
constexpr u64 K_REL = 24;
constexpr u64 K_SECOND = 32;
constexpr u64 K_SATTR = 40;
constexpr u64 K_MULT = 48;
constexpr u64 K_CONST = 56;
constexpr u64 K_PRIO = 64;
constexpr u64 K_ACTIVE = 72;
constexpr u64 K_ID = 80;
constexpr u64 K_HOLDER = 88;
constexpr u64 K_EXTRA = 96;
constexpr u64 K_NEXTRA = 104;
constexpr u32 CONSTRAINT_SIZE = 112;

public bool is_x(i64 a) { return a == LEFT || a == RIGHT || a == LEADING || a == TRAILING || a == CENTER_X; }
public bool is_y(i64 a) { return a == TOP || a == BOTTOM || a == CENTER_Y || a == LAST_BASELINE || a == FIRST_BASELINE; }
public bool is_size(i64 a) { return a == WIDTH || a == HEIGHT; }
public bool known(i64 a) { return is_x(a) || is_y(a) || is_size(a); }

public extern "C" u64 quasar_NSLayoutConstraint_make(u64 c, u64 cmd, u64 a, i64 aa, i64 rel, u64 b, i64 ba, f64 mult, f64 k) {
    if (a == 0) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSLayoutConstraint constraintWithItem:attribute:relatedBy:toItem:attribute:multiplier:constant:]: the first item is nil");
    if (!known(aa) || (b != 0 && !known(ba)) || (b == 0 && ba != 0)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "+[NSLayoutConstraint constraintWithItem:...]: an attribute is not one Quasar provides (left, right, top, bottom, leading, trailing, width, height, centerX, centerY, lastBaseline, firstBaseline), or the second item and attribute do not match");
    }
    if (b == 0 && !is_size(aa)) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSLayoutConstraint constraintWithItem:...]: a location attribute cannot be constrained to a constant");
    if (b != 0 && !((is_x(aa) && is_x(ba)) || (is_y(aa) && is_y(ba)) || (is_size(aa) && is_size(ba)))) {
        fbase.raise(fbase.INVALID_ARGUMENT, "+[NSLayoutConstraint constraintWithItem:...]: invalid pairing of layout attributes (x with x, y with y, size with size)");
    }
    if (rel < LESS || rel > GREATER) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSLayoutConstraint constraintWithItem:...]: an unknown relation");
    if (b != 0 && mult == 0.0 && !is_size(aa)) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSLayoutConstraint constraintWithItem:...]: a multiplier of 0 with a location attribute");
    u64 o = nsobject.create(cls(0), 0);
    base.store64(o + K_FIRST, a);
    base.store64(o + K_FATTR, bitcast::<u64>(aa));
    base.store64(o + K_REL, bitcast::<u64>(rel));
    base.store64(o + K_SECOND, b);
    base.store64(o + K_SATTR, bitcast::<u64>(b == 0 ? 0 : ba));
    setf(o, K_MULT, mult);   // kept as given; unused without a second item
    setf(o, K_CONST, k);
    setf(o, K_PRIO, 1000.0);
    return fbase.ar(o);
}
public extern "C" void quasar_NSLayoutConstraint_dealloc(u64 o, u64 cmd) {
    if (base.load64(o + K_ID) != 0) fbase.release(base.load64(o + K_ID));
    if (base.load64(o + K_EXTRA) != 0) base.mem_free(base.load64(o + K_EXTRA));
    nsobject.dispose(o);
}
public extern "C" u64 quasar_NSLayoutConstraint_firstItem(u64 o, u64 cmd) { return base.load64(o + K_FIRST); }
public extern "C" u64 quasar_NSLayoutConstraint_secondItem(u64 o, u64 cmd) { return base.load64(o + K_SECOND); }
public extern "C" i64 quasar_NSLayoutConstraint_firstAttribute(u64 o, u64 cmd) { return geti(o, K_FATTR); }
public extern "C" i64 quasar_NSLayoutConstraint_secondAttribute(u64 o, u64 cmd) { return geti(o, K_SATTR); }
public extern "C" i64 quasar_NSLayoutConstraint_relation(u64 o, u64 cmd) { return geti(o, K_REL); }
public extern "C" f64 quasar_NSLayoutConstraint_multiplier(u64 o, u64 cmd) { return getf(o, K_MULT); }
public extern "C" f64 quasar_NSLayoutConstraint_constant(u64 o, u64 cmd) { return getf(o, K_CONST); }
public extern "C" void quasar_NSLayoutConstraint_setConstant(u64 o, u64 cmd, f64 k) {
    if (getf(o, K_CONST) == k) return;
    setf(o, K_CONST, k);
    if (base.load64(o + K_ACTIVE) != 0) mark(base.load64(o + K_HOLDER));
}
public extern "C" f32 quasar_NSLayoutConstraint_priority(u64 o, u64 cmd) { return f32(getf(o, K_PRIO)); }
public extern "C" void quasar_NSLayoutConstraint_setPriority(u64 o, u64 cmd, f32 p) {
    f64 n = f64(p);
    if (n > 1000.0) n = 1000.0;
    if (n < 1.0) n = 1.0;
    f64 old = getf(o, K_PRIO);
    if (base.load64(o + K_ACTIVE) != 0 && (old >= 1000.0) != (n >= 1000.0)) {
        fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSLayoutConstraint setPriority:]: the priority of an active constraint cannot change between required and not required");
    }
    setf(o, K_PRIO, n);
    if (base.load64(o + K_ACTIVE) != 0) mark(base.load64(o + K_HOLDER));
}
public extern "C" u64 quasar_NSLayoutConstraint_identifier(u64 o, u64 cmd) { return base.load64(o + K_ID); }
public extern "C" void quasar_NSLayoutConstraint_setIdentifier(u64 o, u64 cmd, u64 s) {
    u64 n = s != 0 ? msg.send0(s, sel("copy")) : 0;
    if (base.load64(o + K_ID) != 0) fbase.release(base.load64(o + K_ID));
    base.store64(o + K_ID, n);
}
public extern "C" u8 quasar_NSLayoutConstraint_isActive(u64 o, u64 cmd) { return base.load64(o + K_ACTIVE) != 0 ? 1 : 0; }

// Quasar's own constraints: an extra term coef * item.attribute on the
// left of the relation (at most 8).
public void add_term(u64 o, u64 item, i64 a, f64 coef) {
    u64 n = base.load64(o + K_NEXTRA);
    if (n >= 8) return;
    if (base.load64(o + K_EXTRA) == 0) base.store64(o + K_EXTRA, base.mem_zalloc(usize(8 * 24)));
    u64 e = base.load64(o + K_EXTRA) + n * 24;
    base.store64(e, item);
    base.store64(e + 8, bitcast::<u64>(a));
    setf(e, 16, coef);
    base.store64(o + K_NEXTRA, n + 1);
}
u64 extra_item(u64 o, u64 k) { return base.load64(base.load64(o + K_EXTRA) + k * 24); }
// A constraint first REL mult * second + k at priority p (autoreleased,
// inactive; no checks: Quasar's own).
public u64 make(u64 a, i64 aa, i64 rel, u64 b, i64 ba, f64 mult, f64 k, f64 p) {
    u64 o = nsobject.create(cls(0), 0);
    base.store64(o + K_FIRST, a);
    base.store64(o + K_FATTR, bitcast::<u64>(aa));
    base.store64(o + K_REL, bitcast::<u64>(rel));
    base.store64(o + K_SECOND, b);
    base.store64(o + K_SATTR, bitcast::<u64>(b == 0 ? 0 : ba));
    setf(o, K_MULT, mult);
    setf(o, K_CONST, k);
    setf(o, K_PRIO, p);
    return fbase.ar(o);
}
// Installs o on holder (its items must be in holder's subtree), or takes
// it out.
public void install_constraint(u64 holder, u64 o) { install_on(holder, o); }
public void remove_constraint(u64 o) { uninstall(o); }
// The nearest common ancestor of a and b (a view is its own ancestor).
u64 common(u64 a, u64 b) {
    if (b == 0) return a;
    u64 x = a;
    while (x != 0) {
        if (x == b || view.quasar_NSView_isDescendantOf(b, 0, x) != 0) return x;
        x = view.superview(x);
    }
    return 0;
}
void install_on(u64 holder, u64 o) {
    u64 r = record(holder, true);
    u64 list = base.load64(r + R_CONSTRAINTS);
    u64 x = msg.send1(list, msg.get(msg.ADD_OBJECT), o);
    base.store64(o + K_HOLDER, holder);
    base.store64(o + K_ACTIVE, 1);
    mark(holder);
}
void uninstall(u64 o) {
    u64 holder = base.load64(o + K_HOLDER);
    if (base.load64(o + K_ACTIVE) == 0 || holder == 0) return;
    fbase.retain(o);
    base.store64(o + K_ACTIVE, 0);
    base.store64(o + K_HOLDER, 0);
    u64 r = record(holder, false);
    if (r != 0) {
        u64 x = msg.send1(base.load64(r + R_CONSTRAINTS), sel("removeObjectIdenticalTo:"), o);
    }
    mark(holder);
    fbase.release(o);
}
public extern "C" void quasar_NSLayoutConstraint_setActive(u64 o, u64 cmd, u8 b) {
    if ((b != 0) == (base.load64(o + K_ACTIVE) != 0)) return;
    if (b == 0) {
        uninstall(o);
        return;
    }
    u64 a = base.load64(o + K_FIRST);
    u64 s = base.load64(o + K_SECOND);
    if (!view.is_view(a) || (s != 0 && !view.is_view(s))) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSLayoutConstraint setActive:]: the items must be views (layout guides are not provided)");
    }
    u64 holder = common(a, s);
    if (holder == 0) {
        fbase.raise(fbase.GENERIC, "-[NSLayoutConstraint setActive:]: unable to activate the constraint because its items have no common ancestor (are they in the same view hierarchy?)");
    }
    install_on(holder, o);
}
public extern "C" void quasar_NSLayoutConstraint_activate(u64 c, u64 cmd, u64 list) {
    for (u64 i = 0; i < count_of(list); i++) quasar_NSLayoutConstraint_setActive(at(list, i), 0, 1);
}
public extern "C" void quasar_NSLayoutConstraint_deactivate(u64 c, u64 cmd, u64 list) {
    for (u64 i = 0; i < count_of(list); i++) quasar_NSLayoutConstraint_setActive(at(list, i), 0, 0);
}
str<'static> attr_name(i64 a) {
    switch (a) {
        case 1: return "left";
        case 2: return "right";
        case 3: return "top";
        case 4: return "bottom";
        case 5: return "leading";
        case 6: return "trailing";
        case 7: return "width";
        case 8: return "height";
        case 9: return "centerX";
        case 10: return "centerY";
        case 11: return "lastBaseline";
        case 12: return "firstBaseline";
        default: return "notAnAttribute";
    }
}
void append_item(u64 m, u64 item) {
    u64 cn = msg.send0(msg.send0(item, sel("class")), sel("description"));
    string.append(m, cn);
    string.append_str(m, ":0x");
    string.append(m, hex_string(item));
}
u64 hex_string(u64 n) {
    u64 m = string.empty_mutable();
    u64 v = n;
    u8[16] d = {};
    i64 k = 0;
    if (v == 0) {
        d[0] = '0';
        k = 1;
    }
    while (v != 0 && k < 16) {
        u64 x = v % 16;
        d[usize(k)] = u8(x < 10 ? 48 + x : 87 + x);
        v = v / 16;
        k++;
    }
    while (k > 0) {
        k--;
        u16 c = u16(d[usize(k)]);
        string.quasar_CFStringAppendCharacters(m, u64(addr(&c)), 1);
    }
    return fbase.ar(m);
}
// x with up to three decimals, trailing zeros dropped.
void append_num(u64 m, f64 x) {
    f64 a = x < 0.0 ? 0.0 - x : x;
    if (x < 0.0) string.append_str(m, "-");
    i64 milli = i64(a * 1000.0 + 0.5);
    append_int(m, milli / 1000);
    i64 frac = milli % 1000;
    if (frac == 0) return;
    string.append_str(m, ".");
    i64 d = 100;
    while (frac > 0 && d > 0) {
        append_int(m, frac / d);
        frac = frac % d;
        d = d / 10;
    }
}
void append_int(u64 m, i64 n) {
    if (n >= 10) append_int(m, n / 10);
    u16 c = u16(48 + n % 10);
    string.quasar_CFStringAppendCharacters(m, u64(addr(&c)), 1);
}
// "<NSLayoutConstraint:0x… NSView:0x….width == 2*NSView:0x….width + 10 @750>"
public u64 describe(u64 o) {
    u64 m = string.empty_mutable();
    string.append_str(m, "<NSLayoutConstraint:0x");
    string.append(m, hex_string(o));
    if (base.load64(o + K_ID) != 0) {
        string.append_str(m, " '");
        string.append(m, base.load64(o + K_ID));
        string.append_str(m, "'");
    }
    string.append_str(m, " ");
    append_item(m, base.load64(o + K_FIRST));
    string.append_str(m, ".");
    string.append_str(m, attr_name(geti(o, K_FATTR)));
    i64 rel = geti(o, K_REL);
    string.append_str(m, rel == LESS ? " <= " : (rel == GREATER ? " >= " : " == "));
    u64 b = base.load64(o + K_SECOND);
    f64 k = getf(o, K_CONST);
    if (b != 0) {
        f64 mult = getf(o, K_MULT);
        if (mult != 1.0) {
            append_num(m, mult);
            string.append_str(m, "*");
        }
        append_item(m, b);
        string.append_str(m, ".");
        string.append_str(m, attr_name(geti(o, K_SATTR)));
        if (k != 0.0) {
            string.append_str(m, k < 0.0 ? " - " : " + ");
            append_num(m, k < 0.0 ? 0.0 - k : k);
        }
    } else {
        append_num(m, k);
    }
    f64 p = getf(o, K_PRIO);
    if (p < 1000.0) {
        string.append_str(m, " @");
        append_num(m, p);
    }
    string.append_str(m, ">");
    return fbase.ar(m);
}
public extern "C" u64 quasar_NSLayoutConstraint_description(u64 o, u64 cmd) { return describe(o); }

// ---- the anchors -----------------------------------------------------------------------------------
//
// +8 the view (not retained), +16 the attribute.
constexpr u32 ANCHOR_SIZE = 24;
u64 anchor(u64 v, i64 a) {
    u32 k = is_x(a) ? 2 : (is_y(a) ? 3 : 4);
    u64 o = nsobject.create(cls(k), 0);
    base.store64(o + 8, v);
    base.store64(o + 16, bitcast::<u64>(a));
    return fbase.ar(o);
}
public extern "C" u64 quasar_NSView_leadingAnchor(u64 v, u64 cmd) { return anchor(v, LEADING); }
public extern "C" u64 quasar_NSView_trailingAnchor(u64 v, u64 cmd) { return anchor(v, TRAILING); }
public extern "C" u64 quasar_NSView_leftAnchor(u64 v, u64 cmd) { return anchor(v, LEFT); }
public extern "C" u64 quasar_NSView_rightAnchor(u64 v, u64 cmd) { return anchor(v, RIGHT); }
public extern "C" u64 quasar_NSView_topAnchor(u64 v, u64 cmd) { return anchor(v, TOP); }
public extern "C" u64 quasar_NSView_bottomAnchor(u64 v, u64 cmd) { return anchor(v, BOTTOM); }
public extern "C" u64 quasar_NSView_widthAnchor(u64 v, u64 cmd) { return anchor(v, WIDTH); }
public extern "C" u64 quasar_NSView_heightAnchor(u64 v, u64 cmd) { return anchor(v, HEIGHT); }
public extern "C" u64 quasar_NSView_centerXAnchor(u64 v, u64 cmd) { return anchor(v, CENTER_X); }
public extern "C" u64 quasar_NSView_centerYAnchor(u64 v, u64 cmd) { return anchor(v, CENTER_Y); }
public extern "C" u64 quasar_NSView_firstBaselineAnchor(u64 v, u64 cmd) { return anchor(v, FIRST_BASELINE); }
public extern "C" u64 quasar_NSView_lastBaselineAnchor(u64 v, u64 cmd) { return anchor(v, LAST_BASELINE); }

// ---- baselines (A12b) ------------------------------------------------------------------------------

// Whether v draws a line of its cell's font centred in its bounds.
bool textual(u64 v) {
    if (!control.is_control(v)) return false;
    u64 c = control.cell_of(v);
    return c != 0 && (control.is_button_cell(c) || fields.is_text_field(v));
}
// Quasar's own form of v's first (or last) baseline, from its top:
// form[0] * height + form[1].
void own_form(u64 v, bool first, f64[2]& form) {
    (*form)[0] = 0.0;
    (*form)[1] = 0.0;
    if (!first) (*form)[0] = 1.0;
    if (!textual(v)) return;
    u64 attrs = control.attributes(control.cell_font(control.cell_of(v)), nscolor.system_color(control.P_TEXT));
    u64 a = msg.send2(msg.send0(fbase.cls(fbase.NSATTRIBUTEDSTRING), msg.get(msg.ALLOC)), sel("initWithString:attributes:"), fbase.ar(string.from_str("Xg")), attrs);
    f64[3] m = {0.0, 0.0, 0.0};
    bool ok = textkit.line_block(a, &mut m);
    fbase.release(a);
    if (!ok) return;
    (*form)[0] = 0.5;
    (*form)[1] = (first ? m[0] : m[1]) - m[2] / 2.0;
}
// v's form, from the methods when its class overrides them.
void baseline_form(u64 v, bool first, f64[2]& form) {
    str<'static> name = first ? "firstBaselineOffsetFromTop" : "lastBaselineOffsetFromBottom";
    u64 own = first ? base.fn_addr(quasar_NSView_firstBaselineOffsetFromTop) : base.fn_addr(quasar_NSView_lastBaselineOffsetFromBottom);
    if (msg.imp(v, sel(name)) == own) {
        own_form(v, first, form);
        return;
    }
    f64 off = msg.send_ret_double(v, sel(name));
    (*form)[0] = first ? 0.0 : 1.0;
    (*form)[1] = first ? off : 0.0 - off;
}
public extern "C" f64 quasar_NSView_firstBaselineOffsetFromTop(u64 v, u64 cmd) {
    f64[2] form = {0.0, 0.0};
    own_form(v, true, &mut form);
    return form[0] * view.frame(v).size.height + form[1];
}
public extern "C" f64 quasar_NSView_lastBaselineOffsetFromBottom(u64 v, u64 cmd) {
    f64[2] form = {0.0, 0.0};
    own_form(v, false, &mut form);
    f64 h = view.frame(v).size.height;
    return h - (form[0] * h + form[1]);
}
public extern "C" f64 quasar_NSView_baselineOffsetFromBottom(u64 v, u64 cmd) { return msg.send_ret_double(v, sel("lastBaselineOffsetFromBottom")); }

u64 kind_of_anchor(u64 o) {
    for (u32 k = 2; k <= 4; k++) {
        if (o != 0 && fbase.kind_of(o, cls(k))) return u64(k);
    }
    return 0;
}
u64 from_anchors(u64 a, u64 b, i64 rel, f64 mult, f64 k) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSLayoutAnchor constraint...ToAnchor:]: the anchor is nil");
    if (kind_of_anchor(a) != kind_of_anchor(b)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSLayoutAnchor constraint...ToAnchor:]: the anchors are of different kinds (x, y, dimension)");
    }
    return quasar_NSLayoutConstraint_make(cls(0), 0, base.load64(a + 8), geti(a, 16), rel, base.load64(b + 8), geti(b, 16), mult, k);
}
public extern "C" u64 quasar_NSLayoutAnchor_eq(u64 a, u64 cmd, u64 b) { return from_anchors(a, b, EQUAL, 1.0, 0.0); }
public extern "C" u64 quasar_NSLayoutAnchor_ge(u64 a, u64 cmd, u64 b) { return from_anchors(a, b, GREATER, 1.0, 0.0); }
public extern "C" u64 quasar_NSLayoutAnchor_le(u64 a, u64 cmd, u64 b) { return from_anchors(a, b, LESS, 1.0, 0.0); }
public extern "C" u64 quasar_NSLayoutAnchor_eqk(u64 a, u64 cmd, u64 b, f64 k) { return from_anchors(a, b, EQUAL, 1.0, k); }
public extern "C" u64 quasar_NSLayoutAnchor_gek(u64 a, u64 cmd, u64 b, f64 k) { return from_anchors(a, b, GREATER, 1.0, k); }
public extern "C" u64 quasar_NSLayoutAnchor_lek(u64 a, u64 cmd, u64 b, f64 k) { return from_anchors(a, b, LESS, 1.0, k); }
public extern "C" u64 quasar_NSLayoutDimension_eqm(u64 a, u64 cmd, u64 b, f64 m) { return from_anchors(a, b, EQUAL, m, 0.0); }
public extern "C" u64 quasar_NSLayoutDimension_gem(u64 a, u64 cmd, u64 b, f64 m) { return from_anchors(a, b, GREATER, m, 0.0); }
public extern "C" u64 quasar_NSLayoutDimension_lem(u64 a, u64 cmd, u64 b, f64 m) { return from_anchors(a, b, LESS, m, 0.0); }
public extern "C" u64 quasar_NSLayoutDimension_eqmk(u64 a, u64 cmd, u64 b, f64 m, f64 k) { return from_anchors(a, b, EQUAL, m, k); }
public extern "C" u64 quasar_NSLayoutDimension_gemk(u64 a, u64 cmd, u64 b, f64 m, f64 k) { return from_anchors(a, b, GREATER, m, k); }
public extern "C" u64 quasar_NSLayoutDimension_lemk(u64 a, u64 cmd, u64 b, f64 m, f64 k) { return from_anchors(a, b, LESS, m, k); }
u64 to_constant(u64 a, i64 rel, f64 k) {
    return quasar_NSLayoutConstraint_make(cls(0), 0, base.load64(a + 8), geti(a, 16), rel, 0, 0, 0.0, k);
}
public extern "C" u64 quasar_NSLayoutDimension_eqc(u64 a, u64 cmd, f64 k) { return to_constant(a, EQUAL, k); }
public extern "C" u64 quasar_NSLayoutDimension_gec(u64 a, u64 cmd, f64 k) { return to_constant(a, GREATER, k); }
public extern "C" u64 quasar_NSLayoutDimension_lec(u64 a, u64 cmd, f64 k) { return to_constant(a, LESS, k); }

// ---- a view's layout record -----------------------------------------------------------------------
//
// An associated object (_QuasarLayoutRecord): +8 the constraints installed
// on the view (an NSMutableArray), +16 flags, +24 / +32 the content
// hugging priorities (horizontal, vertical), +40 / +48 the compression
// resistance priorities, +56 the view's variable index + 1 during a
// layout, +64 the view (not retained).
constexpr u64 R_CONSTRAINTS = 8;
constexpr u64 R_FLAGS = 16;
constexpr u64 R_HUG = 24;
constexpr u64 R_RESIST = 40;
constexpr u64 R_INDEX = 56;
constexpr u64 R_VIEW = 64;
constexpr u32 RECORD_SIZE = 72;
constexpr u64 F_NO_TRANSLATE = 1;
constexpr u64 F_DIRTY = 2;          // the root's layout is to be done
constexpr u64 F_UPDATE = 4;         // needsUpdateConstraints
constexpr u64 F_FIXED = 8;          // took part with a fixed frame last time

static u8 RECORD_KEY = 0;
u64 key() { unsafe { return u64(addr(&RECORD_KEY)); } }
u64 record(u64 v, bool make) {
    if (v == 0) return 0;
    u64 r = arc.quasar_objc_getAssociatedObject(v, key());
    if (r != 0 || !make) return r;
    r = nsobject.create(cls(5), 0);
    base.store64(r + R_CONSTRAINTS, new_of(fbase.NSMUTABLEARRAY));
    setf(r, R_HUG, 250.0);
    setf(r, R_HUG + 8, 250.0);
    setf(r, R_RESIST, 750.0);
    setf(r, R_RESIST + 8, 750.0);
    base.store64(r + R_VIEW, v);
    arc.quasar_objc_setAssociatedObject(v, key(), r, 1);
    fbase.release(r);
    return r;
}
public extern "C" void quasar_QuasarLayoutRecord_dealloc(u64 r, u64 cmd) {
    u64 list = base.load64(r + R_CONSTRAINTS);
    if (list != 0) {
        for (u64 i = 0; i < count_of(list); i++) {
            u64 c = at(list, i);
            base.store64(c + K_ACTIVE, 0);
            base.store64(c + K_HOLDER, 0);
        }
        fbase.release(list);
    }
    nsobject.dispose(r);
}
bool flag(u64 v, u64 f) {
    u64 r = record(v, false);
    return r != 0 && (base.load64(r + R_FLAGS) & f) != 0;
}
void set_flag(u64 v, u64 f, bool on) {
    u64 r = record(v, on);
    if (r == 0) return;
    u64 x = base.load64(r + R_FLAGS);
    base.store64(r + R_FLAGS, on ? x | f : x & ~f);
}
public bool translates(u64 v) { return !flag(v, F_NO_TRANSLATE); }

// The layout root of v: its window's content view, or its topmost ancestor.
u64 root_of(u64 v) {
    u64 w = view.window_of(v);
    if (w != 0 && base.load64(w + view.W_CONTENT) != 0) {
        u64 cv = base.load64(w + view.W_CONTENT);
        if (v == cv || view.quasar_NSView_isDescendantOf(v, 0, cv) != 0) return cv;
    }
    u64 x = v;
    while (x != 0 && view.superview(x) != 0) x = view.superview(x);
    return x;
}
// Marks v's root as needing layout (and its window as needing display).
public void mark(u64 v) {
    if (v == 0) return;
    u64 root = root_of(v);
    if (root == 0) return;
    set_flag(root, F_DIRTY, true);
    u64 w = view.window_of(root);
    if (w != 0) view.quasar_NSView_setNeedsDisplay(root, 0, 1);
}

// NSView's methods.
public extern "C" u8 quasar_NSView_translates(u64 v, u64 cmd) { return translates(v) ? 1 : 0; }
public extern "C" void quasar_NSView_setTranslates(u64 v, u64 cmd, u8 b) {
    if ((b != 0) == translates(v)) return;
    set_flag(v, F_NO_TRANSLATE, b == 0);
    mark(v);
}
public extern "C" u64 quasar_NSView_constraints(u64 v, u64 cmd) {
    u64 r = record(v, false);
    if (r == 0) return msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
    return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), base.load64(r + R_CONSTRAINTS));
}
// addConstraint: installs on the receiver (its items must be in its
// subtree), as activating it on that view would.
public extern "C" void quasar_NSView_addConstraint(u64 v, u64 cmd, u64 c) {
    if (c == 0) return;
    if (base.load64(c + K_ACTIVE) != 0) {
        if (base.load64(c + K_HOLDER) == v) return;
        uninstall(c);
    }
    u64 a = base.load64(c + K_FIRST);
    u64 b = base.load64(c + K_SECOND);
    bool inside = view.quasar_NSView_isDescendantOf(a, 0, v) != 0 && (b == 0 || view.quasar_NSView_isDescendantOf(b, 0, v) != 0);
    if (!inside) fbase.raise(fbase.GENERIC, "-[NSView addConstraint:]: the constraint's items are not in the receiver's subtree");
    install_on(v, c);
}
public extern "C" void quasar_NSView_addConstraints(u64 v, u64 cmd, u64 list) {
    for (u64 i = 0; i < count_of(list); i++) quasar_NSView_addConstraint(v, 0, at(list, i));
}
public extern "C" void quasar_NSView_removeConstraint(u64 v, u64 cmd, u64 c) {
    if (c != 0 && base.load64(c + K_HOLDER) == v) uninstall(c);
}
public extern "C" void quasar_NSView_removeConstraints(u64 v, u64 cmd, u64 list) {
    u64 copy = msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), list);
    for (u64 i = 0; i < count_of(copy); i++) quasar_NSView_removeConstraint(v, 0, at(copy, i));
}
public extern "C" geometry.Size quasar_NSView_intrinsicContentSize(u64 v, u64 cmd) { return geometry.Size{NO_METRIC, NO_METRIC}; }
public extern "C" void quasar_NSView_invalidateIntrinsicContentSize(u64 v, u64 cmd) {
    if (!translates(v) || flag(v, F_FIXED)) mark(v);
}
public extern "C" f32 quasar_NSView_huggingPriority(u64 v, u64 cmd, i64 o) {
    u64 r = record(v, false);
    return r == 0 ? f32(250.0) : f32(getf(r, R_HUG + (o != 0 ? 8 : 0)));
}
public extern "C" void quasar_NSView_setHuggingPriority(u64 v, u64 cmd, f32 p, i64 o) {
    setf(record(v, true), R_HUG + (o != 0 ? 8 : 0), f64(p));
    mark(v);
}
public extern "C" f32 quasar_NSView_resistancePriority(u64 v, u64 cmd, i64 o) {
    u64 r = record(v, false);
    return r == 0 ? f32(750.0) : f32(getf(r, R_RESIST + (o != 0 ? 8 : 0)));
}
public extern "C" void quasar_NSView_setResistancePriority(u64 v, u64 cmd, f32 p, i64 o) {
    setf(record(v, true), R_RESIST + (o != 0 ? 8 : 0), f64(p));
    mark(v);
}
public extern "C" u8 quasar_NSView_needsLayout(u64 v, u64 cmd) { return flag(root_of(v), F_DIRTY) ? 1 : 0; }
public extern "C" void quasar_NSView_setNeedsLayout(u64 v, u64 cmd, u8 b) {
    if (b != 0) mark(v);
}
public extern "C" void quasar_NSView_layout(u64 v, u64 cmd) {}
public extern "C" u8 quasar_NSView_needsUpdateConstraints(u64 v, u64 cmd) { return flag(v, F_UPDATE) ? 1 : 0; }
public extern "C" void quasar_NSView_setNeedsUpdateConstraints(u64 v, u64 cmd, u8 b) {
    set_flag(v, F_UPDATE, b != 0);
    if (b != 0) mark(v);
}
public extern "C" void quasar_NSView_updateConstraints(u64 v, u64 cmd) { set_flag(v, F_UPDATE, false); }
// Called for each view before its updateConstraints (cocoa/container.nc:
// stack views rebuild their constraints when their arranged views'
// visibility changed).
static u64 PREPARE = 0;
public void set_prepare_hook(u64 f) { unsafe { PREPARE = f; } }
void update_tree(u64 v, u32 depth) {
    if (depth > 200) return;
    for (u64 i = 0; i < view.subview_count(v); i++) update_tree(view.subview(v, i), depth + 1);
    u64 pf = 0;
    unsafe { pf = PREPARE; }
    if (pf != 0) {
        u64 y = base.call1(pf, v);
    }
    if (flag(v, F_UPDATE)) {
        set_flag(v, F_UPDATE, false);
        u64 x = msg.send0(v, sel("updateConstraints"));
    }
}
public extern "C" void quasar_NSView_updateConstraintsForSubtree(u64 v, u64 cmd) { update_tree(v, 0); }
public extern "C" void quasar_NSView_layoutSubtreeIfNeeded(u64 v, u64 cmd) {
    u64 root = root_of(v);
    if (root != 0 && flag(root, F_DIRTY)) run(root, false);
}
public extern "C" geometry.Size quasar_NSView_fittingSize(u64 v, u64 cmd) {
    update_tree(v, 0);
    return run(v, true);
}
public extern "C" u8 quasar_NSView_requiresConstraintBasedLayout(u64 c, u64 cmd) { return 0; }

// NSWindow's.
public extern "C" void quasar_NSWindow_layoutIfNeeded(u64 w, u64 cmd) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv != 0 && flag(cv, F_DIRTY)) run(cv, false);
}
public extern "C" void quasar_NSWindow_updateConstraintsIfNeeded(u64 w, u64 cmd) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv != 0) update_tree(cv, 0);
}

// ---- intrinsic content sizes ------------------------------------------------------------------------
//
// Controls with a cell: the cell's size (a button's title and image, a
// label's text); an editable text field has no intrinsic width; an image
// view the image's size; a slider its thickness across (22) and no
// length; a stepper 19 x 28; segments and pop-up buttons what sizeToFit
// gives; a progress indicator 32 x 32 spinning, a bar no width and 20 high.
public extern "C" geometry.Size quasar_NSControl_intrinsicContentSize(u64 v, u64 cmd) {
    u64 c = control.cell_of(v);
    if (c == 0) return geometry.Size{NO_METRIC, NO_METRIC};
    geometry.Size z = msg.send_ret_size(c, sel("cellSize"));
    return geometry.Size{ceil_pt(z.width), ceil_pt(z.height)};
}
public extern "C" geometry.Size quasar_NSTextField_intrinsicContentSize(u64 v, u64 cmd) {
    geometry.Size z = quasar_NSControl_intrinsicContentSize(v, cmd);
    if (msg.send0_bool(v, sel("isEditable"))) z.width = NO_METRIC;
    return z;
}
public extern "C" geometry.Size quasar_NSImageView_intrinsicContentSize(u64 v, u64 cmd) {
    u64 img = msg.send0(v, sel("image"));
    if (img == 0) return geometry.Size{NO_METRIC, NO_METRIC};
    return msg.send_ret_size(img, sel("size"));
}
public extern "C" geometry.Size quasar_NSSlider_intrinsicContentSize(u64 v, u64 cmd) {
    return msg.send0_bool(v, sel("isVertical")) ? geometry.Size{22.0, NO_METRIC} : geometry.Size{NO_METRIC, 22.0};
}
public extern "C" geometry.Size quasar_NSStepper_intrinsicContentSize(u64 v, u64 cmd) { return geometry.Size{19.0, 28.0}; }
public extern "C" geometry.Size quasar_NSSegmentedControl_intrinsicContentSize(u64 v, u64 cmd) { return fields.segmented_size(v); }
public extern "C" geometry.Size quasar_NSPopUpButton_intrinsicContentSize(u64 v, u64 cmd) { return menu.popup_size(v); }
public extern "C" geometry.Size quasar_NSProgressIndicator_intrinsicContentSize(u64 v, u64 cmd) {
    return msg.send0(v, sel("style")) == 1 ? geometry.Size{32.0, 32.0} : geometry.Size{NO_METRIC, 20.0};
}

// ---- the engine -------------------------------------------------------------------------------------

// The participants of one layout: views (an NSMutableArray, retained while
// laying out), their variables 4 * index (left, top, width, height).
static u64 PARTS = 0;
static bool APPLYING = false;
static u64 ROWS = 0;     // the constraint behind each solver row (0: internal), mem
static u64 NROWS_CAP = 0;

u64 index_of(u64 v) {
    u64 r = record(v, false);
    return r == 0 ? 0 : base.load64(r + R_INDEX);
}
u64 join(u64 v) {
    u64 i = index_of(v);
    if (i != 0) return i - 1;
    u64 r = record(v, true);
    u64 parts = 0;
    unsafe { parts = PARTS; }
    u64 n = count_of(parts);
    u64 x = msg.send1(parts, msg.get(msg.ADD_OBJECT), v);
    base.store64(r + R_INDEX, n + 1);
    return n;
}
// Adds the constraints installed in v's subtree (depth first) whose items
// are in the root's subtree.
void collect(u64 root, u64 v, u64 into, u32 depth) {
    if (depth > 200) return;
    u64 r = record(v, false);
    if (r != 0) {
        u64 list = base.load64(r + R_CONSTRAINTS);
        for (u64 i = 0; i < count_of(list); i++) {
            u64 c = at(list, i);
            u64 a = base.load64(c + K_FIRST);
            u64 b = base.load64(c + K_SECOND);
            if (view.quasar_NSView_isDescendantOf(a, 0, root) == 0) continue;
            if (b != 0 && view.quasar_NSView_isDescendantOf(b, 0, root) == 0) continue;
            bool inside = true;
            for (u64 k = 0; k < base.load64(c + K_NEXTRA); k++) {
                if (view.quasar_NSView_isDescendantOf(extra_item(c, k), 0, root) == 0) inside = false;
            }
            if (!inside) continue;
            u64 x = msg.send1(into, msg.get(msg.ADD_OBJECT), c);
        }
    }
    for (u64 i = 0; i < view.subview_count(v); i++) collect(root, view.subview(v, i), into, depth + 1);
}
void note_row(u64 row, u64 c) {
    unsafe {
        if (row >= NROWS_CAP) {
            u64 nc = NROWS_CAP == 0 ? 64 : NROWS_CAP * 2;
            while (nc <= row) nc *= 2;
            ROWS = ROWS == 0 ? base.mem_zalloc(usize(nc * 8)) : base.mem_grow(ROWS, usize(nc * 8));
            for (u64 i = NROWS_CAP; i < nc; i++) base.store64(ROWS + i * 8, 0);
            NROWS_CAP = nc;
        }
        base.store64(ROWS + row * 8, c);
    }
}
// Adds the terms of item.attribute (times f) to row i.
void terms(u64 s, u64 i, u64 item, i64 a, f64 f) {
    u64 b = join(item) * 4;
    if (a == LEFT || a == LEADING) lsolve.term(s, i, b, f);
    else if (a == RIGHT || a == TRAILING) {
        lsolve.term(s, i, b, f);
        lsolve.term(s, i, b + 2, f);
    } else if (a == TOP) lsolve.term(s, i, b + 1, f);
    else if (a == BOTTOM) {
        lsolve.term(s, i, b + 1, f);
        lsolve.term(s, i, b + 3, f);
    } else if (a == WIDTH) lsolve.term(s, i, b + 2, f);
    else if (a == HEIGHT) lsolve.term(s, i, b + 3, f);
    else if (a == CENTER_X) {
        lsolve.term(s, i, b, f);
        lsolve.term(s, i, b + 2, f * 0.5);
    } else if (a == CENTER_Y) {
        lsolve.term(s, i, b + 1, f);
        lsolve.term(s, i, b + 3, f * 0.5);
    } else if (a == FIRST_BASELINE || a == LAST_BASELINE) {
        f64[2] form = {0.0, 0.0};
        baseline_form(item, a == FIRST_BASELINE, &mut form);
        lsolve.term(s, i, b + 1, f);
        if (form[0] != 0.0) lsolve.term(s, i, b + 3, f * form[0]);
        lsolve.add_constant(s, i, f * form[1]);
    }
}
// x[var] = value, required.
void fix(u64 s, u64 var, f64 value) {
    u64 i = lsolve.add(s, lsolve.EQ, 1000.0, 0.0 - value);
    lsolve.term(s, i, var, 1.0);
    note_row(i, 0);
}
// v's rectangle in the root's layout coordinates (left, top, width, height).
geometry.Rect in_root(u64 root, u64 v) {
    geometry.Rect f = view.frame(v);
    u64 sv = view.superview(v);
    geometry.Rect r = v == root ? rect(0.0, 0.0, f.size.width, f.size.height) : view.map_rect(f, view.between(sv, root));
    if (v == root) return r;
    geometry.Rect rb = view.bounds(root);
    f64 top = view.flipped(root) ? r.origin.y - rb.origin.y : rb.origin.y + rb.size.height - (r.origin.y + r.size.height);
    return rect(r.origin.x - rb.origin.x, top, r.size.width, r.size.height);
}
// Lays out root's subtree (fitting: with root's size free, as small as
// it can be; returns the size).
geometry.Size run(u64 root, bool fitting) {
    geometry.Size out = view.frame(root).size;
    if (root == 0) return out;
    if (!fitting) {
        update_tree(root, 0);
        set_flag(root, F_DIRTY, false);
    }
    u64 cons = new_of(fbase.NSMUTABLEARRAY);
    collect(root, root, cons, 0);
    u64 saved = 0;
    unsafe {
        saved = PARTS;
        PARTS = new_of(fbase.NSMUTABLEARRAY);
    }
    u64 r0 = join(root);
    for (u64 i = 0; i < count_of(cons); i++) {
        u64 c = at(cons, i);
        u64 a = join(base.load64(c + K_FIRST));
        if (base.load64(c + K_SECOND) != 0) a = join(base.load64(c + K_SECOND));
        for (u64 e = 0; e < base.load64(c + K_NEXTRA); e++) a = join(extra_item(c, e));
    }
    u64 parts = 0;
    unsafe { parts = PARTS; }
    u64 np = count_of(parts);
    u64 s = lsolve.create(np * 4);
    // The root.
    geometry.Rect rf = view.frame(root);
    fix(s, 0, 0.0);
    fix(s, 1, 0.0);
    if (fitting) {
        for (u64 d = 2; d <= 3; d++) {
            u64 i = lsolve.add(s, lsolve.GE, 1000.0, 0.0);
            lsolve.term(s, i, d, 1.0);
            note_row(i, 0);
            i = lsolve.add(s, lsolve.EQ, 50.0, 0.0);
            lsolve.term(s, i, d, 1.0);
            note_row(i, 0);
        }
    } else {
        fix(s, 2, rf.size.width);
        fix(s, 3, rf.size.height);
    }
    // The others.
    for (u64 p = 1; p < np; p++) {
        u64 v = at(parts, p);
        u64 b = p * 4;
        if (translates(v)) {
            set_flag(v, F_FIXED, true);
            u64 sv = view.superview(v);
            u64 si = sv != 0 ? index_of(sv) : 0;
            geometry.Rect f = view.frame(v);
            if (si != 0 && !(fitting && sv == root)) {
                // Relative to the superview, which moves.
                u64 sb = (si - 1) * 4;
                geometry.Rect bb = view.bounds(sv);
                u64 i = lsolve.add(s, lsolve.EQ, 1000.0, 0.0 - (f.origin.x - bb.origin.x));
                lsolve.term(s, i, b, 1.0);
                lsolve.term(s, i, sb, -1.0);
                note_row(i, 0);
                if (view.flipped(sv)) {
                    i = lsolve.add(s, lsolve.EQ, 1000.0, 0.0 - (f.origin.y - bb.origin.y));
                    lsolve.term(s, i, b + 1, 1.0);
                    lsolve.term(s, i, sb + 1, -1.0);
                } else {
                    // top = stop + sheight - (y - by) - h
                    i = lsolve.add(s, lsolve.EQ, 1000.0, (f.origin.y - bb.origin.y) + f.size.height);
                    lsolve.term(s, i, b + 1, 1.0);
                    lsolve.term(s, i, sb + 1, -1.0);
                    lsolve.term(s, i, sb + 3, -1.0);
                }
                note_row(i, 0);
            } else {
                geometry.Rect r = in_root(root, v);
                fix(s, b, r.origin.x);
                fix(s, b + 1, r.origin.y);
            }
            fix(s, b + 2, f.size.width);
            fix(s, b + 3, f.size.height);
            continue;
        }
        set_flag(v, F_FIXED, false);
        geometry.Size z = msg.send_ret_size(v, sel("intrinsicContentSize"));
        u64 rec = record(v, true);
        for (u64 d = 0; d < 2; d++) {
            f64 iz = d == 0 ? z.width : z.height;
            if (iz < 0.0) continue;
            u64 i = lsolve.add(s, lsolve.LE, getf(rec, R_HUG + d * 8), 0.0 - iz);
            lsolve.term(s, i, b + 2 + d, 1.0);
            note_row(i, 0);
            i = lsolve.add(s, lsolve.GE, getf(rec, R_RESIST + d * 8), 0.0 - iz);
            lsolve.term(s, i, b + 2 + d, 1.0);
            note_row(i, 0);
        }
    }
    // The constraints: first - m * second - k REL 0.
    for (u64 k = 0; k < count_of(cons); k++) {
        u64 c = at(cons, k);
        i64 rel = geti(c, K_REL);
        u64 i = lsolve.add(s, rel == LESS ? lsolve.LE : (rel == GREATER ? lsolve.GE : lsolve.EQ), getf(c, K_PRIO), 0.0 - getf(c, K_CONST));
        terms(s, i, base.load64(c + K_FIRST), geti(c, K_FATTR), 1.0);
        if (base.load64(c + K_SECOND) != 0) terms(s, i, base.load64(c + K_SECOND), geti(c, K_SATTR), 0.0 - getf(c, K_MULT));
        for (u64 e = 0; e < base.load64(c + K_NEXTRA); e++) {
            u64 en = base.load64(c + K_EXTRA) + e * 24;
            terms(s, i, base.load64(en), geti(en, 8), getf(en, 16));
        }
        note_row(i, c);
    }
    u64 broken = lsolve.solve(s);
    if (broken > 0) {
        for (u64 i = 0; i < lsolve.count(s); i++) {
            if (!lsolve.broken(s, i)) continue;
            u64 c = 0;
            unsafe { c = base.load64(ROWS + i * 8); }
            u64 m = string.empty_mutable();
            string.append_str(m, "Unable to simultaneously satisfy constraints. Will attempt to recover by breaking constraint ");
            if (c != 0) string.append(m, describe(c));
            else string.append_str(m, "<a fixed frame (translatesAutoresizingMaskIntoConstraints) or the root's size>");
            foundation.log_string(m);
            object.release(m);
        }
    }
    if (fitting) {
        out = geometry.Size{lsolve.value(s, 2), lsolve.value(s, 3)};
    } else {
        apply(root, s, parts);
    }
    lsolve.destroy(s);
    for (u64 p = 0; p < np; p++) base.store64(record(at(parts, p), true) + R_INDEX, 0);
    unsafe {
        fbase.release(PARTS);
        PARTS = saved;
    }
    fbase.release(cons);
    return out;
}
f64 round_pt(f64 x) { return f64(i64(x < 0.0 ? x - 0.5 : x + 0.5)); }
f64 ceil_pt(f64 x) {
    f64 f = f64(i64(x));
    return f < x ? f + 1.0 : f;
}
u32 depth_of(u64 v) {
    u32 d = 0;
    u64 x = view.superview(v);
    while (x != 0 && d < 1000) {
        d++;
        x = view.superview(x);
    }
    return d;
}
// Sets the frames of the views that do not translate, superviews first;
// then sends layout through the subtree.
void apply(u64 root, u64 s, u64 parts) {
    u64 np = count_of(parts);
    geometry.Rect rb = view.bounds(root);
    bool rflip = view.flipped(root);
    unsafe { APPLYING = true; }
    u32 maxd = 0;
    for (u64 p = 1; p < np; p++) {
        u32 d = depth_of(at(parts, p));
        if (d > maxd) maxd = d;
    }
    for (u32 d = 0; d <= maxd; d++) {
        for (u64 p = 1; p < np; p++) {
            u64 v = at(parts, p);
            if (translates(v) || depth_of(v) != d) continue;
            u64 b = p * 4;
            f64 l = lsolve.value(s, b);
            f64 t = lsolve.value(s, b + 1);
            f64 w = lsolve.value(s, b + 2);
            f64 h = lsolve.value(s, b + 3);
            // Whole points (the backing grid at scale 1), by the edges.
            f64 r0 = round_pt(l);
            f64 t0 = round_pt(t);
            w = round_pt(l + w) - r0;
            h = round_pt(t + h) - t0;
            l = r0;
            t = t0;
            if (w < 0.0) w = 0.0;
            if (h < 0.0) h = 0.0;
            // The root's coordinates, then the superview's.
            geometry.Rect r = rect(rb.origin.x + l, rflip ? rb.origin.y + t : rb.origin.y + rb.size.height - t - h, w, h);
            u64 sv = view.superview(v);
            if (sv == 0) continue;
            geometry.Rect f = view.map_rect(r, view.between(root, sv));
            geometry.Rect old = view.frame(v);
            if (old.origin.x != f.origin.x || old.origin.y != f.origin.y || old.size.width != f.size.width || old.size.height != f.size.height) {
                msg.send_rect(v, sel("setFrame:"), f);
            }
        }
    }
    unsafe { APPLYING = false; }
    send_layout(root, 0);
}
void send_layout(u64 v, u32 depth) {
    if (depth > 200) return;
    u64 x = msg.send0(v, sel("layout"));
    for (u64 i = 0; i < view.subview_count(v); i++) send_layout(view.subview(v, i), depth + 1);
}

// ---- hooks ---------------------------------------------------------------------------------------------

// Before a window displays.
public extern "C" u64 quasar_layout_before_display(u64 w) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv != 0 && flag(cv, F_DIRTY)) run(cv, false);
    return 0;
}
// A frame changed: a root, or a view that took part with a fixed frame,
// moving or resizing means a new layout (not the engine's own changes).
public extern "C" u64 quasar_layout_changed(u64 v, u64 which) {
    bool applying = false;
    unsafe { applying = APPLYING; }
    if (applying || which != view.CHANGE_FRAME) return 0;
    u64 r = record(v, false);
    if (r == 0) {
        // A root without a record has nothing to lay out.
        return 0;
    }
    if (flag(v, F_FIXED) || root_of(v) == v) mark(v);
    return 0;
}
// A view added (its new root lays out) or about to be removed (the
// constraints joining its subtree to the outside are deactivated).
public extern "C" u64 quasar_layout_tree(u64 v, u64 which) {
    if (which == view.TREE_ADDED) {
        if (has_constraints(v, 0)) mark(v);
        return 0;
    }
    if (which != view.TREE_REMOVING) return 0;
    u64 x = view.superview(v);
    bool any = false;
    while (x != 0) {
        u64 r = record(x, false);
        if (r != 0) {
            u64 list = msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), base.load64(r + R_CONSTRAINTS));
            for (u64 i = 0; i < count_of(list); i++) {
                u64 c = at(list, i);
                u64 a = base.load64(c + K_FIRST);
                u64 b = base.load64(c + K_SECOND);
                bool ina = view.quasar_NSView_isDescendantOf(a, 0, v) != 0;
                bool inb = b != 0 && view.quasar_NSView_isDescendantOf(b, 0, v) != 0;
                if (ina || inb) {
                    uninstall(c);
                    any = true;
                }
            }
        }
        x = view.superview(x);
    }
    if (any) mark(view.superview(v));
    return 0;
}
bool has_constraints(u64 v, u32 depth) {
    if (depth > 200) return false;
    u64 r = record(v, false);
    if (r != 0 && count_of(base.load64(r + R_CONSTRAINTS)) > 0) return true;
    for (u64 i = 0; i < view.subview_count(v); i++) {
        if (has_constraints(view.subview(v, i), depth + 1)) return true;
    }
    return false;
}

// ---- exports and installation ------------------------------------------------------------------------

public constexpr u32 NEXPORTED = 5;
public constexpr u32 COUNT = 2 * NEXPORTED;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSLayoutConstraint";
        case 1: return "_OBJC_CLASS_$_NSLayoutAnchor";
        case 2: return "_OBJC_CLASS_$_NSLayoutXAxisAnchor";
        case 3: return "_OBJC_CLASS_$_NSLayoutYAxisAnchor";
        case 4: return "_OBJC_CLASS_$_NSLayoutDimension";
        case 5: return "_OBJC_METACLASS_$_NSLayoutConstraint";
        case 6: return "_OBJC_METACLASS_$_NSLayoutAnchor";
        case 7: return "_OBJC_METACLASS_$_NSLayoutXAxisAnchor";
        case 8: return "_OBJC_METACLASS_$_NSLayoutYAxisAnchor";
        case 9: return "_OBJC_METACLASS_$_NSLayoutDimension";
        default: return "";
    }
}
public u64 address(u32 i) {
    if (i < NEXPORTED) return cls(i);
    if (i < COUNT) {
        u64 c = cls(i - NEXPORTED);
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
void getset(u64 c, str get, str set, str gt, str st, u64 g, u64 s) {
    fbase.im(c, get, gt, g);
    fbase.im(c, set, st, s);
}
str<'static> size_ret() { return "{CGSize=dd}16@0:8"; }
public void install() {
    u64 root = nsobject.class_object();
    u64 lc = fbase.define("NSLayoutConstraint", root, 0, CONSTRAINT_SIZE);
    u64 la = fbase.define("NSLayoutAnchor", root, 0, ANCHOR_SIZE);
    u64 lx = fbase.define("NSLayoutXAxisAnchor", la, 0, ANCHOR_SIZE);
    u64 ly = fbase.define("NSLayoutYAxisAnchor", la, 0, ANCHOR_SIZE);
    u64 ld = fbase.define("NSLayoutDimension", la, 0, ANCHOR_SIZE);
    u64 rec = fbase.define("_QuasarLayoutRecord", root, 0, RECORD_SIZE);
    unsafe {
        CLS[0] = lc;
        CLS[1] = la;
        CLS[2] = lx;
        CLS[3] = ly;
        CLS[4] = ld;
        CLS[5] = rec;
    }
    fbase.cm(lc, "constraintWithItem:attribute:relatedBy:toItem:attribute:multiplier:constant:", "@64@0:8@16q24q32@40q48d56d64",
             base.fn_addr(quasar_NSLayoutConstraint_make));
    fbase.cm(lc, "activateConstraints:", "v24@0:8@16", base.fn_addr(quasar_NSLayoutConstraint_activate));
    fbase.cm(lc, "deactivateConstraints:", "v24@0:8@16", base.fn_addr(quasar_NSLayoutConstraint_deactivate));
    fbase.im(lc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSLayoutConstraint_dealloc));
    fbase.im(lc, "firstItem", "@16@0:8", base.fn_addr(quasar_NSLayoutConstraint_firstItem));
    fbase.im(lc, "secondItem", "@16@0:8", base.fn_addr(quasar_NSLayoutConstraint_secondItem));
    fbase.im(lc, "firstAttribute", "q16@0:8", base.fn_addr(quasar_NSLayoutConstraint_firstAttribute));
    fbase.im(lc, "secondAttribute", "q16@0:8", base.fn_addr(quasar_NSLayoutConstraint_secondAttribute));
    fbase.im(lc, "relation", "q16@0:8", base.fn_addr(quasar_NSLayoutConstraint_relation));
    fbase.im(lc, "multiplier", "d16@0:8", base.fn_addr(quasar_NSLayoutConstraint_multiplier));
    getset(lc, "constant", "setConstant:", "d16@0:8", "v24@0:8d16", base.fn_addr(quasar_NSLayoutConstraint_constant), base.fn_addr(quasar_NSLayoutConstraint_setConstant));
    getset(lc, "priority", "setPriority:", "f16@0:8", "v20@0:8f16", base.fn_addr(quasar_NSLayoutConstraint_priority), base.fn_addr(quasar_NSLayoutConstraint_setPriority));
    getset(lc, "identifier", "setIdentifier:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSLayoutConstraint_identifier), base.fn_addr(quasar_NSLayoutConstraint_setIdentifier));
    getset(lc, "isActive", "setActive:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSLayoutConstraint_isActive), base.fn_addr(quasar_NSLayoutConstraint_setActive));
    fbase.im(lc, "active", "c16@0:8", base.fn_addr(quasar_NSLayoutConstraint_isActive));
    fbase.im(lc, "description", "@16@0:8", base.fn_addr(quasar_NSLayoutConstraint_description));

    fbase.im(la, "constraintEqualToAnchor:", "@24@0:8@16", base.fn_addr(quasar_NSLayoutAnchor_eq));
    fbase.im(la, "constraintGreaterThanOrEqualToAnchor:", "@24@0:8@16", base.fn_addr(quasar_NSLayoutAnchor_ge));
    fbase.im(la, "constraintLessThanOrEqualToAnchor:", "@24@0:8@16", base.fn_addr(quasar_NSLayoutAnchor_le));
    fbase.im(la, "constraintEqualToAnchor:constant:", "@32@0:8@16d24", base.fn_addr(quasar_NSLayoutAnchor_eqk));
    fbase.im(la, "constraintGreaterThanOrEqualToAnchor:constant:", "@32@0:8@16d24", base.fn_addr(quasar_NSLayoutAnchor_gek));
    fbase.im(la, "constraintLessThanOrEqualToAnchor:constant:", "@32@0:8@16d24", base.fn_addr(quasar_NSLayoutAnchor_lek));
    fbase.im(ld, "constraintEqualToConstant:", "@24@0:8d16", base.fn_addr(quasar_NSLayoutDimension_eqc));
    fbase.im(ld, "constraintGreaterThanOrEqualToConstant:", "@24@0:8d16", base.fn_addr(quasar_NSLayoutDimension_gec));
    fbase.im(ld, "constraintLessThanOrEqualToConstant:", "@24@0:8d16", base.fn_addr(quasar_NSLayoutDimension_lec));
    fbase.im(ld, "constraintEqualToAnchor:multiplier:", "@32@0:8@16d24", base.fn_addr(quasar_NSLayoutDimension_eqm));
    fbase.im(ld, "constraintGreaterThanOrEqualToAnchor:multiplier:", "@32@0:8@16d24", base.fn_addr(quasar_NSLayoutDimension_gem));
    fbase.im(ld, "constraintLessThanOrEqualToAnchor:multiplier:", "@32@0:8@16d24", base.fn_addr(quasar_NSLayoutDimension_lem));
    fbase.im(ld, "constraintEqualToAnchor:multiplier:constant:", "@40@0:8@16d24d32", base.fn_addr(quasar_NSLayoutDimension_eqmk));
    fbase.im(ld, "constraintGreaterThanOrEqualToAnchor:multiplier:constant:", "@40@0:8@16d24d32", base.fn_addr(quasar_NSLayoutDimension_gemk));
    fbase.im(ld, "constraintLessThanOrEqualToAnchor:multiplier:constant:", "@40@0:8@16d24d32", base.fn_addr(quasar_NSLayoutDimension_lemk));

    fbase.im(rec, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarLayoutRecord_dealloc));

    u64 nv = view.view_class();
    fbase.im(nv, "leadingAnchor", "@16@0:8", base.fn_addr(quasar_NSView_leadingAnchor));
    fbase.im(nv, "trailingAnchor", "@16@0:8", base.fn_addr(quasar_NSView_trailingAnchor));
    fbase.im(nv, "leftAnchor", "@16@0:8", base.fn_addr(quasar_NSView_leftAnchor));
    fbase.im(nv, "rightAnchor", "@16@0:8", base.fn_addr(quasar_NSView_rightAnchor));
    fbase.im(nv, "topAnchor", "@16@0:8", base.fn_addr(quasar_NSView_topAnchor));
    fbase.im(nv, "bottomAnchor", "@16@0:8", base.fn_addr(quasar_NSView_bottomAnchor));
    fbase.im(nv, "widthAnchor", "@16@0:8", base.fn_addr(quasar_NSView_widthAnchor));
    fbase.im(nv, "heightAnchor", "@16@0:8", base.fn_addr(quasar_NSView_heightAnchor));
    fbase.im(nv, "centerXAnchor", "@16@0:8", base.fn_addr(quasar_NSView_centerXAnchor));
    fbase.im(nv, "centerYAnchor", "@16@0:8", base.fn_addr(quasar_NSView_centerYAnchor));
    fbase.im(nv, "firstBaselineAnchor", "@16@0:8", base.fn_addr(quasar_NSView_firstBaselineAnchor));
    fbase.im(nv, "lastBaselineAnchor", "@16@0:8", base.fn_addr(quasar_NSView_lastBaselineAnchor));
    fbase.im(nv, "firstBaselineOffsetFromTop", "d16@0:8", base.fn_addr(quasar_NSView_firstBaselineOffsetFromTop));
    fbase.im(nv, "lastBaselineOffsetFromBottom", "d16@0:8", base.fn_addr(quasar_NSView_lastBaselineOffsetFromBottom));
    fbase.im(nv, "baselineOffsetFromBottom", "d16@0:8", base.fn_addr(quasar_NSView_baselineOffsetFromBottom));
    getset(nv, "translatesAutoresizingMaskIntoConstraints", "setTranslatesAutoresizingMaskIntoConstraints:", "c16@0:8", "v20@0:8c16",
           base.fn_addr(quasar_NSView_translates), base.fn_addr(quasar_NSView_setTranslates));
    fbase.im(nv, "constraints", "@16@0:8", base.fn_addr(quasar_NSView_constraints));
    fbase.im(nv, "addConstraint:", "v24@0:8@16", base.fn_addr(quasar_NSView_addConstraint));
    fbase.im(nv, "addConstraints:", "v24@0:8@16", base.fn_addr(quasar_NSView_addConstraints));
    fbase.im(nv, "removeConstraint:", "v24@0:8@16", base.fn_addr(quasar_NSView_removeConstraint));
    fbase.im(nv, "removeConstraints:", "v24@0:8@16", base.fn_addr(quasar_NSView_removeConstraints));
    fbase.im(nv, "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSView_intrinsicContentSize));
    fbase.im(nv, "invalidateIntrinsicContentSize", "v16@0:8", base.fn_addr(quasar_NSView_invalidateIntrinsicContentSize));
    fbase.im(nv, "contentHuggingPriorityForOrientation:", "f24@0:8q16", base.fn_addr(quasar_NSView_huggingPriority));
    fbase.im(nv, "setContentHuggingPriority:forOrientation:", "v28@0:8f16q20", base.fn_addr(quasar_NSView_setHuggingPriority));
    fbase.im(nv, "contentCompressionResistancePriorityForOrientation:", "f24@0:8q16", base.fn_addr(quasar_NSView_resistancePriority));
    fbase.im(nv, "setContentCompressionResistancePriority:forOrientation:", "v28@0:8f16q20", base.fn_addr(quasar_NSView_setResistancePriority));
    getset(nv, "needsLayout", "setNeedsLayout:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSView_needsLayout), base.fn_addr(quasar_NSView_setNeedsLayout));
    fbase.im(nv, "layout", "v16@0:8", base.fn_addr(quasar_NSView_layout));
    fbase.im(nv, "layoutSubtreeIfNeeded", "v16@0:8", base.fn_addr(quasar_NSView_layoutSubtreeIfNeeded));
    getset(nv, "needsUpdateConstraints", "setNeedsUpdateConstraints:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSView_needsUpdateConstraints),
           base.fn_addr(quasar_NSView_setNeedsUpdateConstraints));
    fbase.im(nv, "updateConstraints", "v16@0:8", base.fn_addr(quasar_NSView_updateConstraints));
    fbase.im(nv, "updateConstraintsForSubtreeIfNeeded", "v16@0:8", base.fn_addr(quasar_NSView_updateConstraintsForSubtree));
    fbase.im(nv, "fittingSize", size_ret(), base.fn_addr(quasar_NSView_fittingSize));
    fbase.cm(nv, "requiresConstraintBasedLayout", "c16@0:8", base.fn_addr(quasar_NSView_requiresConstraintBasedLayout));

    fbase.im(control.cls(control.C_CONTROL), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSControl_intrinsicContentSize));
    fbase.im(control.cls(control.C_IMAGE_VIEW), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSImageView_intrinsicContentSize));
    fbase.im(control.cls(control.C_PROGRESS), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSProgressIndicator_intrinsicContentSize));
    fbase.im(fields.cls(1), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSTextField_intrinsicContentSize));
    fbase.im(fields.cls(4), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSSlider_intrinsicContentSize));
    fbase.im(fields.cls(5), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSStepper_intrinsicContentSize));
    fbase.im(fields.cls(6), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSSegmentedControl_intrinsicContentSize));
    fbase.im(menu.cls(2), "intrinsicContentSize", size_ret(), base.fn_addr(quasar_NSPopUpButton_intrinsicContentSize));

    view.set_layout_hook(base.fn_addr(quasar_layout_before_display));
    view.set_change_hook(base.fn_addr(quasar_layout_changed));
    view.set_tree_hook(base.fn_addr(quasar_layout_tree));
    u64 nw = window.window_class();
    fbase.im(nw, "layoutIfNeeded", "v16@0:8", base.fn_addr(quasar_NSWindow_layoutIfNeeded));
    fbase.im(nw, "updateConstraintsIfNeeded", "v16@0:8", base.fn_addr(quasar_NSWindow_updateConstraintsIfNeeded));
}
