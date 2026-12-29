@mode(controlled) module emulator.cocoa.nibstack;
// emulator.cocoa.nibstack: Auto Layout constraints, split views and stack
// views from nibs (APPKIT.md A9c4b, NIBS.md §13).
//
// - NSLayoutConstraint -initWithCoder:, the constraint Quasar's Auto
//   Layout (A7c) makes from the same items, attributes, relation,
//   multiplier, constant and priority; a view installs its NSViewConstraints
//   after its own keys (cocoa/nibviews.nc).
// - NSSplitView keys.
// - NSStackView keys, its NSStackViewContainer an entry the stack view
//   reads: the arranged views.
//
// What the studied nibs do not use fails, naming the key or value.

import emulator.cocoa.container;
import emulator.cocoa.layout;
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibcontrols as nc;
import emulator.cocoa.nibviews as nv;
import emulator.cocoa.view;
import emulator.graphics.geometry;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.objc.classes;
import emulator.objc.fbase;

u64 sel(str s) { return fbase.sel(s); }
bool failed(u64 c) { return nibcoder.coder_failed(c); }
bool kind(u64 o, u64 k) { return o != 0 && k != 0 && fbase.kind_of(o, k); }

// Classes looked up at install: 0 NSSplitView, 1 NSStackView.
static u64[2] KNOWN = {};
u64 known(u32 i) { unsafe { return KNOWN[usize(i)]; } }

// ---- constraints ---------------------------------------------------------------------------------

// The standard space ("NSSpace", NSSymbolicConstant) is not stored in the
// nib and Apple does not document its value; the studied .xib files give
// the space Interface Builder showed: 20 between a view and its
// superview's edge, 8 between siblings, in 189 of 201 (NIBS.md §13).
constexpr f64 SPACE_EDGE = 20.0;
constexpr f64 SPACE_SIBLINGS = 8.0;

// key and keyV2 (the attributes and the constant are archived twice) must
// agree.
bool twice(u64 c, str key, str key2, bool real) {
    if (nv.has(c, key) != nv.has(c, key2)) return false;
    if (real) return nv.real(c, key) == nv.real(c, key2);
    return nv.int64(c, key) == nv.int64(c, key2);
}

public extern "C" u64 quasar_NSLayoutConstraint_initWithCoder(u64 o, u64 cmd, u64 c) {
    u64 a = nv.obj(c, "NSFirstItem");
    u64 b = nv.obj(c, "NSSecondItem");
    if (failed(c)) { fbase.release(o); return 0; }
    if (!twice(c, "NSFirstAttribute", "NSFirstAttributeV2", false) || !twice(c, "NSSecondAttribute", "NSSecondAttributeV2", false) ||
        !twice(c, "NSConstant", "NSConstantV2", true)) {
        nv.fail_entry(c, "the constraint's archived attributes or constants disagree");
        fbase.release(o);
        return 0;
    }
    i64 aa = nv.int64(c, "NSFirstAttribute");
    i64 ba = nv.int64(c, "NSSecondAttribute");
    i64 rel = nv.int64(c, "NSRelation");
    f64 mult = nv.has(c, "NSMultiplier") ? nv.real(c, "NSMultiplier") : 1.0;
    f64 prio = nv.has(c, "NSPriority") ? nv.real(c, "NSPriority") : 1000.0;
    bool bad = false;
    str why = "";
    if (a == 0 || !kind(a, view.view_class()) || (b != 0 && !kind(b, view.view_class()))) { bad = true; why = "a constraint item that is not a view"; }
    else if (!layout.known(aa) || (b != 0 && !layout.known(ba)) || (b == 0 && ba != 0)) {
        { bad = true; why = "a constraint attribute Quasar does not provide (it provides left, right, top, bottom, leading, trailing, width, height, centerX, centerY, lastBaseline, firstBaseline)"; }
    } else if (b == 0 && !layout.is_size(aa)) { bad = true; why = "a location constrained to a constant"; }
    else if (b != 0 && !((layout.is_x(aa) && layout.is_x(ba)) || (layout.is_y(aa) && layout.is_y(ba)) || (layout.is_size(aa) && layout.is_size(ba)))) {
        { bad = true; why = "a constraint pairing attributes of different axes"; }
    } else if (rel < layout.LESS || rel > layout.GREATER) { bad = true; why = "NSRelation is not a relation"; }
    else if (prio < 1.0 || prio > 1000.0) { bad = true; why = "NSPriority is not a priority"; }
    else if (b != 0 && mult == 0.0 && !layout.is_size(aa)) { bad = true; why = "a multiplier of 0 with a location attribute"; }
    if (bad) {
        nv.fail_entry(c, why);
        fbase.release(o);
        return 0;
    }
    f64 k = nv.real(c, "NSConstant");
    u64 sym = nv.obj(c, "NSSymbolicConstant");
    if (sym != 0) {
        if (!nv.is_string(sym) || !nv.text_is(sym, "NSSpace") || nv.has(c, "NSConstant") || b == 0) {
            nv.fail_entry(c, "NSSymbolicConstant is not the standard space between two items");
            fbase.release(o);
            return 0;
        }
        // (A12b) Quasar's standard spaces are between edges; between
        // baselines it would depend on the fonts (none of the studied
        // nibs' 46 baseline constraints has one).
        if (aa == layout.FIRST_BASELINE || aa == layout.LAST_BASELINE || ba == layout.FIRST_BASELINE || ba == layout.LAST_BASELINE) {
            nv.fail_entry(c, "NSSymbolicConstant on a baseline (Quasar's standard spaces are between edges)");
            fbase.release(o);
            return 0;
        }
        bool edge = view.superview(a) == b || view.superview(b) == a;
        k = edge ? SPACE_EDGE : SPACE_SIBLINGS;
    }
    u64 r = layout.make(a, aa, rel, b, ba, mult, k, prio);
    u64 ident = nv.obj(c, "NSLayoutIdentifier");
    if (ident != 0) {
        if (!nv.is_string(ident)) {
            nv.fail_entry(c, "NSLayoutIdentifier is not a string");
            fbase.release(o);
            return 0;
        }
        layout.quasar_NSLayoutConstraint_setIdentifier(r, 0, ident);
    }
    // Every archived constraint is archived (the property's default).
    nv.skip(c, "NSShouldBeArchived");
    fbase.retain(r);
    fbase.release(o);
    return r;
}

// ---- split views ---------------------------------------------------------------------------------

extern "C" void quasar_nib_split_view_keys(u64 v, u64 c) {
    // Absent: the thick divider (the default, as the .xib leaves it out).
    i64 st = nv.has(c, "NSDividerStyle") ? nv.int64(c, "NSDividerStyle") : 1;
    if (st < 1 || st > 3) {
        nv.fail_entry(c, "NSDividerStyle is not a divider style");
        return;
    }
    // Without adjusting the subviews: they keep their archived frames.
    container.nib_set(v, nv.boolean(c, "NSIsVertical"), st);
    // arrangesAllSubviews NO with every subview arranged (the one such
    // split view) lays out as YES, which Quasar does; any other set fails.
    u64 arr = nv.obj(c, "NSArrangedSubviews");
    bool all = !nv.boolean(c, "NSDoesNotArrangeAllSubviews");
    if (failed(c)) return;
    if (!all || arr != 0) {
        u64 subs = msg.send0(v, sel("subviews"));
        bool same = arr != 0 && base.type_of(arr) == base.TYPE_ARRAY && array.count(arr) == array.count(subs);
        for (i64 i = 0; same && i < array.count(arr); i++) same = array.value(arr, i) == array.value(subs, i);
        if (!same || all) {
            nv.fail_entry(c, "a split view that does not arrange all its subviews");
            return;
        }
    }
    // Holding priorities (subview index to priority, where not 250) and
    // the autosave name: Quasar has neither (A7c); read, not applied.
    u64 hp = nv.obj(c, "NSHoldingPriorities");
    if (hp != 0 && base.type_of(hp) != base.TYPE_DICTIONARY) {
        nv.fail_entry(c, "NSHoldingPriorities is not a dictionary");
        return;
    }
    nv.skip(c, "NSAutosaveName");
}

// ---- stack views ---------------------------------------------------------------------------------

extern "C" void quasar_nib_stack_container(u64 c, u64 s) {
    u64 views = nv.obj(c, "NSStackViewContainerNonDroppedViews");
    if (failed(c)) return;
    if (views == 0 || base.type_of(views) != base.TYPE_ARRAY) {
        nv.fail_entry(c, "NSStackViewContainerNonDroppedViews is not an array");
        return;
    }
    for (i64 i = 0; i < array.count(views); i++) {
        u64 v = array.value(views, i);
        if (!kind(v, view.view_class())) {
            nv.fail_entry(c, "a stack view's arranged object that is not a view");
            return;
        }
        container.quasar_NSStackView_addArrangedSubview(s, 0, v);
    }
    u64 back = nv.obj(c, "NSStackViewContainerStackView");
    if (back != s && !failed(c)) {
        nv.fail_entry(c, "a stack view container of another stack view");
        return;
    }
    // Custom spacing and visibility priorities: nil in all 27.
    if (nv.obj(c, "NSStackViewContainerViewToCustomAfterSpaceMap") != 0 || nv.obj(c, "NSStackViewContainerVisibilityPriorities") != 0) {
        if (!failed(c)) nv.fail_entry(c, "custom spacing or visibility priorities in a stack view, which Quasar does not read");
        return;
    }
    // The container's own view keys: the container is the stack view's
    // gravity area, which Quasar does not make (its views are the stack
    // view's subviews, NSStackViewHasFlatViewHierarchy).
    nv.skip(c, "NSFrameSize");
    nv.skip(c, "NSFrame");
    nv.skip(c, "NSvFlags");
    nv.skip(c, "NSNextResponder");
    nv.skip(c, "NSDoNotTranslateAutoresizingMask");
    nv.skip(c, "NSViewWantsBestResolutionOpenGLSurface");
    nv.skip(c, "NSNibTouchBar");
    nv.skip(c, "IBNSClipsToBounds");
    nv.skip(c, "IBNSLayoutMarginsGuide");
    nv.skip(c, "IBNSSafeAreaLayoutGuide");
}

extern "C" void quasar_nib_stack_view_keys(u64 s, u64 c) {
    i64 o = nv.int64(c, "NSStackViewOrientation");
    if (o != 0 && o != 1) {
        nv.fail_entry(c, "NSStackViewOrientation is not an orientation");
        return;
    }
    container.quasar_NSStackView_setOrientation(s, 0, o);
    // The alignment is an NSLayoutAttribute; Quasar's stack view aligns by
    // the ones its layout provides (firstBaseline, 12, in 15 of the 27:
    // since A12b, in a row) and stores the others aligning nothing.
    if (nv.has(c, "NSStackViewAlignment")) container.quasar_NSStackView_setAlignment(s, 0, nv.int64(c, "NSStackViewAlignment"));
    i64 d = nv.int64(c, "NSStackViewdistribution");
    if (d < container.GRAVITY || d > container.EQUAL_CENTERING) {
        nv.fail_entry(c, "NSStackViewdistribution is not a distribution");
        return;
    }
    container.quasar_NSStackView_setDistribution(s, 0, d);
    if (nv.has(c, "NSStackViewSpacing")) container.quasar_NSStackView_setSpacing(s, 0, nv.real(c, "NSStackViewSpacing"));
    container.quasar_NSStackView_setEdgeInsets(s, 0, geometry.Rect{
        geometry.Point{nv.real(c, "NSStackViewEdgeInsets.top"), nv.real(c, "NSStackViewEdgeInsets.left")},
        geometry.Size{nv.real(c, "NSStackViewEdgeInsets.bottom"), nv.real(c, "NSStackViewEdgeInsets.right")}});
    container.quasar_NSStackView_setDetachesHiddenViews(s, 0, nv.boolean(c, "NSStackViewDetachesHiddenViews") ? 1 : 0);
    if (nv.has(c, "NSStackViewHorizontalHugging")) container.quasar_NSStackView_setHuggingPriority(s, 0, f32(nv.real(c, "NSStackViewHorizontalHugging")), 0);
    if (nv.has(c, "NSStackViewVerticalHugging")) container.quasar_NSStackView_setHuggingPriority(s, 0, f32(nv.real(c, "NSStackViewVerticalHugging")), 1);
    // Quasar's stack views do not clip (A7c): the clipping resistance must
    // be required, the default (all 27).
    for (u32 i = 0; i < 2; i++) {
        str key = i == 0 ? "NSStackViewHorizontalClippingResistance" : "NSStackViewVerticalClippingResistance";
        if (nv.has(c, key) && nv.real(c, key) != 1000.0) {
            nv.fail_entry(c, "a stack view clipping resistance that is not required");
            return;
        }
    }
    if (!nv.boolean(c, "NSStackViewHasFlatViewHierarchy")) {
        nv.fail_entry(c, "a stack view whose views are not its subviews");
        return;
    }
    // Not shown by the .xib files' stack views; read, not applied.
    nv.skip(c, "NSStackViewSecondaryAlignment");
    if (nv.has(c, "NSStackViewMiddleContainer") || nv.has(c, "NSStackViewEndContainer")) {
        nv.fail_entry(c, "a stack view with views in the centre or trailing gravity areas, which Quasar does not provide");
        return;
    }
    u64 e = nibcoder.owned_entry(c, "NSStackViewBeginningContainer");
    if (e != 0) bool ok = nibcoder.owned_read(c, e, "NSStackViewContainer", base.fn_addr(quasar_nib_stack_container), s);
}

public void install() {
    unsafe {
        KNOWN[0] = classes.find_class("NSSplitView");
        KNOWN[1] = classes.find_class("NSStackView");
    }
    nv.register_view(known(0), base.fn_addr(container.quasar_NSSplitView_initWithFrame), base.fn_addr(quasar_nib_split_view_keys));
    nv.register_view(known(1), base.fn_addr(container.quasar_NSStackView_initWithFrame), base.fn_addr(quasar_nib_stack_view_keys));
    nv.own_subviews(known(1));
    fbase.im(layout.cls(0), "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSLayoutConstraint_initWithCoder));
    nibcoder.owned_class_name("NSStackViewContainer");
}
