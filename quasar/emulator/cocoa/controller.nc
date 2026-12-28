// emulator.cocoa.controller: NSViewController and NSWindowController, and
// NSWindow's contentViewController and windowController
// (docs/FRAMEWORKS.md §7g, docs/APPKIT.md A7), from AppKit's
// documentation.
//
// Nibs (A9d, nibload.nc): a view controller with a nib name loads it in
// loadView (its nibBundle, the main bundle when nil), File's Owner the
// controller, whose view outlet sets the view; a window controller with a
// window nib name loads it in loadWindow (the main bundle), File's Owner
// its owner. A nib that does not load raises
// NSInternalInconsistencyException with the loader's reason. Without a
// nib, a view controller's view comes from loadView (a subclass overrides
// it, or the view is set), and a window controller is given its window
// (initWithWindow: or setWindow:).
//
// NSViewController: view loads the view on first use (loadView, then
// viewDidLoad); NSViewController's own loadView loads the nib, and raises
// when there is none. A view controller is its view's next responder, and its own next
// responder is what the view's was (its superview, or the window for a
// content view). The view appears when it is in a visible window's view
// hierarchy: viewWillAppear and viewDidAppear are sent when it joins one,
// or when its window is ordered in (then one right after the other);
// viewWillDisappear and viewDidDisappear when it leaves one (before and
// after its removal), or when its window is ordered out. Child view
// controllers are kept in order (adding one takes it from its former
// parent); their views are not added by the parent. title,
// representedObject and preferredContentSize are kept; the content view
// controller's title is its window's title.
//
// NSWindowController: the window's next responder and its windowController
// (not retained by the window); showWindow: makes the window key and
// orders it in; close closes it; windowDidLoad and windowWillLoad are sent
// only around a nib load (so never, without nibs). document (an
// NSDocument, A8c: cocoa/document.nc) is not retained; setting it, or the
// window, titles the window windowTitleForDocumentDisplayName: of the
// document's displayName (when the document answers displayName and
// isDocumentEdited) (synchronizeWindowTitleWithDocumentName) and
// gives it the document's edited state; shouldCloseDocument (NO) makes
// closing the window close the document.
//
// NSWindow: setting contentViewController makes the controller's view the
// content view and sizes the window's content to the view's frame;
// windowWithContentViewController: makes a titled, closable,
// miniaturizable, resizable window for it, titled with the controller's
// title.
//
// Not done: nibs and storyboards (AD-11), segues, presentations (sheets,
// popovers, modal windows, transitions), viewWillLayout/viewDidLayout,
// NSSplitViewController, NSTabViewController, window cascading.
// windowFrameAutosaveName is given to the window (A8: cocoa/window.nc).
@mode(controlled) module emulator.cocoa.controller;
import emulator.cocoa.msg;
import emulator.cocoa.nibload;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

// 0 NSViewController, 1 NSWindowController.
constexpr u32 NCLASSES = 2;
static u64[2] CLS = {};
public u64 cls(u32 i) { unsafe { return CLS[usize(i)]; } }

u64 sel(str s) { return fbase.sel(s); }
f64 getf(u64 o, u64 off) { return bitcast::<f64>(base.load64(o + off)); }
void setf(u64 o, u64 off, f64 v) { base.store64(o + off, bitcast::<u64>(v)); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
bool is_a(u64 o, u32 k) { return o != 0 && cls(k) != 0 && fbase.kind_of(o, cls(k)); }
u64 new_of(u32 c) { return msg.send0(msg.send0(fbase.cls(c), msg.get(msg.ALLOC)), msg.get(msg.INIT)); }
u64 count_of(u64 a) { return a == 0 ? 0 : msg.send0(a, msg.get(msg.COUNT)); }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }
constexpr u64 NOT_FOUND = 0x7fffffffffffffff;
u64 index_in(u64 a, u64 o) {
    for (u64 i = 0; i < count_of(a); i++) {
        if (at(a, i) == o) return i;
    }
    return NOT_FOUND;
}
void swap_retained(u64 o, u64 off, u64 v) {
    u64 old = base.load64(o + off);
    if (old == v) return;
    if (v != 0) fbase.retain(v);
    base.store64(o + off, v);
    if (old != 0) fbase.release(old);
}
void swap_copy(u64 o, u64 off, u64 s) {
    u64 n = s != 0 ? string.quasar_CFStringCreateCopy(0, s) : 0;
    swap_retained(o, off, n);
    if (n != 0) object.release(n);
}

// A view's controller (an association that does not retain it).
static u8 VIEW_KEY = 0;
u64 view_key() { unsafe { return u64(addr(&VIEW_KEY)); } }
public u64 controller_of(u64 v) { return v == 0 ? 0 : arc.quasar_objc_getAssociatedObject(v, view_key()); }
// A window's window controller (not retained) and content view controller
// (retained).
static u8 WC_KEY = 0;
static u8 CVC_KEY = 0;
u64 wc_key() { unsafe { return u64(addr(&WC_KEY)); } }
u64 cvc_key() { unsafe { return u64(addr(&CVC_KEY)); } }

// ---- NSViewController ----------------------------------------------------------------------------
//
// After NSResponder (+8 the next responder): +16 the view, +24 the title,
// +32 the represented object, +40 the nib name, +48 the nib bundle, +56
// the children (an NSMutableArray; each retained), +64 the parent (not
// retained), +72 the preferred content size, +88 1 while its view
// appears, +96 1 while the view is loading.
constexpr u64 VC_VIEW = 16;
constexpr u64 VC_TITLE = 24;
constexpr u64 VC_REP = 32;
constexpr u64 VC_NIB = 40;
constexpr u64 VC_BUNDLE = 48;
constexpr u64 VC_CHILDREN = 56;
constexpr u64 VC_PARENT = 64;
constexpr u64 VC_PREFERRED = 72;
constexpr u64 VC_APPEARS = 88;
constexpr u64 VC_LOADING = 96;
constexpr u32 VC_SIZE = 104;

public extern "C" u64 quasar_NSViewController_initWithNibName(u64 c, u64 cmd, u64 nib, u64 bundle) {
    swap_copy(c, VC_NIB, nib);
    swap_retained(c, VC_BUNDLE, bundle);
    base.store64(c + VC_CHILDREN, new_of(fbase.NSMUTABLEARRAY));
    return c;
}
public extern "C" u64 quasar_NSViewController_init(u64 c, u64 cmd) { return quasar_NSViewController_initWithNibName(c, cmd, 0, 0); }
public extern "C" void quasar_NSViewController_dealloc(u64 c, u64 cmd) {
    u64 v = base.load64(c + VC_VIEW);
    if (v != 0) {
        arc.quasar_objc_setAssociatedObject(v, view_key(), 0, 0);
        if (base.load64(v + view.R_NEXT) == c) base.store64(v + view.R_NEXT, base.load64(c + view.R_NEXT));
    }
    u64 kids = base.load64(c + VC_CHILDREN);
    for (u64 i = 0; i < count_of(kids); i++) base.store64(at(kids, i) + VC_PARENT, 0);
    if (kids != 0) fbase.release(kids);
    swap_retained(c, VC_VIEW, 0);
    swap_retained(c, VC_TITLE, 0);
    swap_retained(c, VC_REP, 0);
    swap_retained(c, VC_NIB, 0);
    swap_retained(c, VC_BUNDLE, 0);
    nsobject.dispose(c);
}
// Raises name's exception with what + the loader's reason.
void raise_nib(str what) {
    buf.Buf b = buf.make();
    buf.text(&mut b, what);
    u64 why = nibload.last_failure();
    if (why != 0) string.utf8(why, &mut b);
    fbase.raise(fbase.INTERNAL_INCONSISTENCY, buf.view(&b));
}
// Loads the nib nibName from nibBundle (the main bundle when nil) with the
// controller as File's Owner; its view outlet sets the view.
public extern "C" void quasar_NSViewController_loadView(u64 c, u64 cmd) {
    u64 n = base.load64(c + VC_NIB);
    if (n == 0) fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSViewController loadView]: there is no nib to load: override loadView or set the view");
    u64 d = nibload.named_data(n, base.load64(c + VC_BUNDLE));
    if (d == 0 || !nibload.instantiate(d, c, 0)) raise_nib("-[NSViewController loadView]: could not load the nib: ");
}
public extern "C" u64 quasar_NSViewController_view(u64 c, u64 cmd) {
    if (base.load64(c + VC_VIEW) == 0 && base.load64(c + VC_LOADING) == 0) {
        base.store64(c + VC_LOADING, 1);
        u64 x = msg.send0(c, sel("loadView"));
        base.store64(c + VC_LOADING, 0);
        if (base.load64(c + VC_VIEW) == 0) {
            fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSViewController view]: loadView did not set the view");
        }
        x = msg.send0(c, sel("viewDidLoad"));
    }
    return base.load64(c + VC_VIEW);
}
public extern "C" void quasar_NSViewController_setView(u64 c, u64 cmd, u64 v) {
    u64 old = base.load64(c + VC_VIEW);
    if (old == v) return;
    if (old != 0) {
        arc.quasar_objc_setAssociatedObject(old, view_key(), 0, 0);
        if (base.load64(old + view.R_NEXT) == c) base.store64(old + view.R_NEXT, base.load64(c + view.R_NEXT));
    }
    swap_retained(c, VC_VIEW, v);
    base.store64(c + view.R_NEXT, 0);
    if (v == 0) return;
    // Into the responder chain, between the view and what followed it.
    u64 prev = controller_of(v);
    if (prev != 0 && prev != c) quasar_NSViewController_setView(prev, 0, 0);
    arc.quasar_objc_setAssociatedObject(v, view_key(), c, 0);
    base.store64(c + view.R_NEXT, base.load64(v + view.R_NEXT));
    base.store64(v + view.R_NEXT, c);
}
public extern "C" u8 quasar_NSViewController_isViewLoaded(u64 c, u64 cmd) { return base.load64(c + VC_VIEW) != 0 ? 1 : 0; }
public extern "C" u64 quasar_NSViewController_title(u64 c, u64 cmd) { return base.load64(c + VC_TITLE); }
public extern "C" void quasar_NSViewController_setTitle(u64 c, u64 cmd, u64 t) {
    swap_copy(c, VC_TITLE, t);
    // The content view controller's title is its window's.
    u64 v = base.load64(c + VC_VIEW);
    u64 w = v != 0 ? view.window_of(v) : 0;
    if (w != 0 && arc.quasar_objc_getAssociatedObject(w, cvc_key()) == c && t != 0) msg.send1(w, sel("setTitle:"), t);
}
public extern "C" u64 quasar_NSViewController_representedObject(u64 c, u64 cmd) { return base.load64(c + VC_REP); }
public extern "C" void quasar_NSViewController_setRepresentedObject(u64 c, u64 cmd, u64 o) { swap_retained(c, VC_REP, o); }
public extern "C" u64 quasar_NSViewController_nibName(u64 c, u64 cmd) { return base.load64(c + VC_NIB); }
public extern "C" u64 quasar_NSViewController_nibBundle(u64 c, u64 cmd) { return base.load64(c + VC_BUNDLE); }
public extern "C" geometry.Size quasar_NSViewController_preferredContentSize(u64 c, u64 cmd) {
    return geometry.Size{getf(c, VC_PREFERRED), getf(c, VC_PREFERRED + 8)};
}
public extern "C" void quasar_NSViewController_setPreferredContentSize(u64 c, u64 cmd, geometry.Size z) {
    setf(c, VC_PREFERRED, z.width);
    setf(c, VC_PREFERRED + 8, z.height);
}
// Children.
public extern "C" u64 quasar_NSViewController_childViewControllers(u64 c, u64 cmd) {
    return msg.send1(fbase.cls(fbase.NSARRAY), sel("arrayWithArray:"), base.load64(c + VC_CHILDREN));
}
public extern "C" u64 quasar_NSViewController_parentViewController(u64 c, u64 cmd) { return base.load64(c + VC_PARENT); }
public extern "C" void quasar_NSViewController_removeFromParentViewController(u64 c, u64 cmd) {
    u64 p = base.load64(c + VC_PARENT);
    if (p == 0) return;
    u64 kids = base.load64(p + VC_CHILDREN);
    u64 k = index_in(kids, c);
    base.store64(c + VC_PARENT, 0);
    if (k != NOT_FOUND) u64 x = msg.send1(kids, sel("removeObjectAtIndex:"), k);
}
public extern "C" void quasar_NSViewController_insertChild(u64 c, u64 cmd, u64 child, i64 i) {
    if (child == 0 || !is_a(child, 0)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSViewController insertChildViewController:atIndex:]: the child is not a view controller");
    if (child == c) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSViewController insertChildViewController:atIndex:]: a view controller cannot be its own child");
    u64 kids = base.load64(c + VC_CHILDREN);
    u64 n = count_of(kids);
    if (base.load64(child + VC_PARENT) == c) n = n - 1;
    if (i < 0 || u64(i) > n) fbase.raise(fbase.RANGE, "-[NSViewController insertChildViewController:atIndex:]: index beyond the children");
    fbase.retain(child);
    quasar_NSViewController_removeFromParentViewController(child, 0);
    u64 x = msg.send2(kids, msg.get(msg.INSERT_OBJECT_AT_INDEX), child, u64(i));
    base.store64(child + VC_PARENT, c);
    fbase.release(child);
}
public extern "C" void quasar_NSViewController_addChild(u64 c, u64 cmd, u64 child) {
    u64 n = count_of(base.load64(c + VC_CHILDREN));
    if (child != 0 && base.load64(child + VC_PARENT) == c) n = n - 1;
    msg.send2(c, sel("insertChildViewController:atIndex:"), child, n);
}
public extern "C" void quasar_NSViewController_removeChildAtIndex(u64 c, u64 cmd, i64 i) {
    u64 kids = base.load64(c + VC_CHILDREN);
    if (i < 0 || u64(i) >= count_of(kids)) fbase.raise(fbase.RANGE, "-[NSViewController removeChildViewControllerAtIndex:]: index beyond the children");
    quasar_NSViewController_removeFromParentViewController(at(kids, u64(i)), 0);
}

// Appearance.
void appear(u64 c) {
    if (base.load64(c + VC_APPEARS) != 0) return;
    base.store64(c + VC_APPEARS, 1);
    u64 x = msg.send0(c, sel("viewWillAppear"));
    x = msg.send0(c, sel("viewDidAppear"));
}
// Sends the appearance messages to the controllers of v's subtree (when
// on, and they do not appear yet; or not on, before or after).
void walk(u64 v, u32 step, u32 depth) {
    if (depth > 200) return;
    u64 c = controller_of(v);
    if (c != 0) {
        if (step == 0) appear(c);
        else if (step == 1 && base.load64(c + VC_APPEARS) != 0) u64 x = msg.send0(c, sel("viewWillDisappear"));
        else if (step == 2 && base.load64(c + VC_APPEARS) != 0) {
            base.store64(c + VC_APPEARS, 0);
            u64 y = msg.send0(c, sel("viewDidDisappear"));
        }
    }
    for (u64 i = 0; i < view.subview_count(v); i++) walk(view.subview(v, i), step, depth + 1);
}
bool visible(u64 w) { return w != 0 && base.load64(w + view.W_VISIBLE) != 0; }
// The view module's tree hook.
public extern "C" u64 quasar_controller_tree(u64 v, u64 which) {
    u64 c = controller_of(v);
    if (which == view.TREE_ADDED) {
        if (c != 0) {
            base.store64(c + view.R_NEXT, view.superview(v));
            base.store64(v + view.R_NEXT, c);
        }
        if (visible(view.window_of(v))) walk(v, 0, 0);
    } else if (which == view.TREE_REMOVING) {
        if (visible(view.window_of(v))) walk(v, 1, 0);
    } else if (which == view.TREE_REMOVED) {
        if (c != 0) {
            base.store64(c + view.R_NEXT, 0);
            base.store64(v + view.R_NEXT, c);
        }
        walk(v, 2, 0);
    }
    return 0;
}
// The window module's hooks.
public extern "C" u64 quasar_controller_visibility(u64 w, u64 on) {
    u64 cv = base.load64(w + view.W_CONTENT);
    if (cv == 0) return 0;
    if (on != 0) walk(cv, 0, 0);
    else {
        walk(cv, 1, 0);
        walk(cv, 2, 0);
    }
    return 0;
}
public extern "C" u64 quasar_controller_content(u64 w, u64 old, u64 cv) {
    if (old != 0) {
        u64 oc = controller_of(old);
        if (oc != 0) {
            base.store64(oc + view.R_NEXT, 0);
            base.store64(old + view.R_NEXT, oc);
        }
        if (visible(w)) {
            walk(old, 1, 0);
            walk(old, 2, 0);
        }
    }
    if (cv != 0) {
        u64 c = controller_of(cv);
        if (c != 0) {
            base.store64(c + view.R_NEXT, w);
            base.store64(cv + view.R_NEXT, c);
        }
        if (visible(w)) walk(cv, 0, 0);
    }
    return 0;
}

// ---- NSWindowController --------------------------------------------------------------------------
//
// After NSResponder: +16 the window (retained), +24 the nib name, +32 the
// owner (not retained), +40 the document (not retained), +48 1 after a
// load was tried.
constexpr u64 WC_WINDOW = 16;
constexpr u64 WC_NIB = 24;
constexpr u64 WC_OWNER = 32;
constexpr u64 WC_DOCUMENT = 40;
constexpr u64 WC_TRIED = 48;
constexpr u64 WC_AUTOSAVE = 56;   // windowFrameAutosaveName (copied)
constexpr u64 WC_CLOSES_DOCUMENT = 64;
constexpr u32 WC_SIZE = 72;

public extern "C" u64 quasar_NSWindowController_initWithWindow(u64 c, u64 cmd, u64 w) {
    quasar_NSWindowController_setWindow(c, 0, w);
    base.store64(c + WC_OWNER, c);
    return c;
}
public extern "C" u64 quasar_NSWindowController_init(u64 c, u64 cmd) { return quasar_NSWindowController_initWithWindow(c, cmd, 0); }
public extern "C" u64 quasar_NSWindowController_initWithWindowNibName(u64 c, u64 cmd, u64 nib) {
    swap_copy(c, WC_NIB, nib);
    base.store64(c + WC_OWNER, c);
    return c;
}
public extern "C" u64 quasar_NSWindowController_initWithWindowNibNameOwner(u64 c, u64 cmd, u64 nib, u64 owner) {
    swap_copy(c, WC_NIB, nib);
    base.store64(c + WC_OWNER, owner);
    return c;
}
public extern "C" void quasar_NSWindowController_dealloc(u64 c, u64 cmd) {
    quasar_NSWindowController_setWindow(c, 0, 0);
    swap_retained(c, WC_NIB, 0);
    swap_retained(c, WC_AUTOSAVE, 0);
    nsobject.dispose(c);
}
public extern "C" void quasar_NSWindowController_setWindow(u64 c, u64 cmd, u64 w) {
    u64 old = base.load64(c + WC_WINDOW);
    if (old == w) return;
    if (old != 0 && arc.quasar_objc_getAssociatedObject(old, wc_key()) == c) {
        arc.quasar_objc_setAssociatedObject(old, wc_key(), 0, 0);
        if (base.load64(old + view.R_NEXT) == c) base.store64(old + view.R_NEXT, 0);
    }
    swap_retained(c, WC_WINDOW, w);
    if (w != 0) {
        arc.quasar_objc_setAssociatedObject(w, wc_key(), c, 0);
        base.store64(w + view.R_NEXT, c);
        if (base.load64(c + WC_DOCUMENT) != 0) u64 y = msg.send0(c, sel("synchronizeWindowTitleWithDocumentName"));
        u64 n = base.load64(c + WC_AUTOSAVE);
        if (n != 0) {
            u64 x = msg.send1(w, sel("setFrameAutosaveName:"), n);
        }
    }
}
// The window's frame autosave name: given to the window now, or when it
// is set.
public extern "C" u64 quasar_NSWindowController_autosaveName(u64 c, u64 cmd) {
    u64 n = base.load64(c + WC_AUTOSAVE);
    return n != 0 ? n : fbase.ar(string.from_str(""));
}
public extern "C" void quasar_NSWindowController_setAutosaveName(u64 c, u64 cmd, u64 n) {
    swap_copy(c, WC_AUTOSAVE, n);
    u64 w = base.load64(c + WC_WINDOW);
    if (w != 0) {
        u64 x = msg.send1(w, sel("setFrameAutosaveName:"), n != 0 ? n : fbase.ar(string.from_str("")));
    }
}
// Loads the window nib from the main bundle with the owner (the
// controller unless initWithWindowNibName:owner: named another) as File's
// Owner; its window outlet sets the window.
public extern "C" void quasar_NSWindowController_loadWindow(u64 c, u64 cmd) {
    u64 n = base.load64(c + WC_NIB);
    if (n == 0 || base.load64(c + WC_WINDOW) != 0) return;
    u64 d = nibload.named_data(n, 0);
    if (d == 0 || !nibload.instantiate(d, base.load64(c + WC_OWNER), 0)) raise_nib("-[NSWindowController loadWindow]: could not load the window nib: ");
}
public extern "C" u64 quasar_NSWindowController_window(u64 c, u64 cmd) {
    if (base.load64(c + WC_WINDOW) == 0 && base.load64(c + WC_NIB) != 0 && base.load64(c + WC_TRIED) == 0) {
        base.store64(c + WC_TRIED, 1);
        u64 x = msg.send0(c, sel("windowWillLoad"));
        x = msg.send0(c, sel("loadWindow"));
        x = msg.send0(c, sel("windowDidLoad"));
    }
    return base.load64(c + WC_WINDOW);
}
public extern "C" u8 quasar_NSWindowController_isWindowLoaded(u64 c, u64 cmd) { return base.load64(c + WC_WINDOW) != 0 ? 1 : 0; }
public extern "C" void quasar_NSWindowController_showWindow(u64 c, u64 cmd, u64 sender) {
    u64 w = msg.send0(c, sel("window"));
    if (w != 0) u64 x = msg.send1(w, sel("makeKeyAndOrderFront:"), sender);
}
public extern "C" void quasar_NSWindowController_close(u64 c, u64 cmd) {
    u64 w = base.load64(c + WC_WINDOW);
    if (w != 0) u64 x = msg.send0(w, sel("close"));
}
public extern "C" u64 quasar_NSWindowController_windowNibName(u64 c, u64 cmd) { return base.load64(c + WC_NIB); }
public extern "C" u64 quasar_NSWindowController_owner(u64 c, u64 cmd) { return base.load64(c + WC_OWNER); }
public extern "C" u64 quasar_NSWindowController_document(u64 c, u64 cmd) { return base.load64(c + WC_DOCUMENT); }
public extern "C" void quasar_NSWindowController_setDocument(u64 c, u64 cmd, u64 d) {
    base.store64(c + WC_DOCUMENT, d);
    if (d != 0) u64 x = msg.send0(c, sel("synchronizeWindowTitleWithDocumentName"));
}
public extern "C" void quasar_NSWindowController_synchronizeTitle(u64 c, u64 cmd) {
    u64 d = base.load64(c + WC_DOCUMENT);
    u64 w = base.load64(c + WC_WINDOW);
    if (d == 0 || w == 0 || !msg.responds(d, sel("displayName")) || !msg.responds(d, sel("isDocumentEdited"))) return;
    u64 t = msg.send1(c, sel("windowTitleForDocumentDisplayName:"), msg.send0(d, sel("displayName")));
    if (t != 0) u64 x = msg.send1(w, sel("setTitle:"), t);
    u64 y = msg.send1(w, sel("setDocumentEdited:"), msg.send0_bool(d, sel("isDocumentEdited")) ? 1 : 0);
}
public extern "C" void quasar_NSWindowController_setDocumentEdited(u64 c, u64 cmd, u8 b) {
    u64 w = base.load64(c + WC_WINDOW);
    if (w != 0) u64 x = msg.send1(w, sel("setDocumentEdited:"), u64(b));
}
public extern "C" u8 quasar_NSWindowController_shouldCloseDocument(u64 c, u64 cmd) { return u8(base.load64(c + WC_CLOSES_DOCUMENT)); }
public extern "C" void quasar_NSWindowController_setShouldCloseDocument(u64 c, u64 cmd, u8 b) { base.store64(c + WC_CLOSES_DOCUMENT, b != 0 ? 1 : 0); }
public extern "C" u64 quasar_NSWindowController_titleForDocument(u64 c, u64 cmd, u64 name) { return name; }
public extern "C" u64 quasar_NSWindowController_contentViewController(u64 c, u64 cmd) {
    u64 w = msg.send0(c, sel("window"));
    return w != 0 ? quasar_NSWindow_contentViewController(w, 0) : 0;
}
public extern "C" void quasar_NSWindowController_setContentViewController(u64 c, u64 cmd, u64 vc) {
    u64 w = msg.send0(c, sel("window"));
    if (w != 0) quasar_NSWindow_setContentViewController(w, 0, vc);
}

// ---- NSWindow --------------------------------------------------------------------------------------

public extern "C" u64 quasar_NSWindow_windowController(u64 w, u64 cmd) { return arc.quasar_objc_getAssociatedObject(w, wc_key()); }
public extern "C" void quasar_NSWindow_setWindowController(u64 w, u64 cmd, u64 c) {
    u64 old = arc.quasar_objc_getAssociatedObject(w, wc_key());
    if (old == c) return;
    arc.quasar_objc_setAssociatedObject(w, wc_key(), c, 0);
    if (c != 0 && is_a(c, 1)) base.store64(w + view.R_NEXT, c);
    else if (old != 0 && base.load64(w + view.R_NEXT) == old) base.store64(w + view.R_NEXT, 0);
}
public extern "C" u64 quasar_NSWindow_contentViewController(u64 w, u64 cmd) { return arc.quasar_objc_getAssociatedObject(w, cvc_key()); }
public extern "C" void quasar_NSWindow_setContentViewController(u64 w, u64 cmd, u64 vc) {
    u64 old = arc.quasar_objc_getAssociatedObject(w, cvc_key());
    if (old == vc) return;
    if (vc != 0 && !is_a(vc, 0)) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSWindow setContentViewController:]: not a view controller");
    if (vc == 0) {
        arc.quasar_objc_setAssociatedObject(w, cvc_key(), 0, 1);
        return;
    }
    u64 v = msg.send0(vc, sel("view"));
    fbase.retain(vc);
    arc.quasar_objc_setAssociatedObject(w, cvc_key(), vc, 1);
    geometry.Rect f = view.frame(v);
    msg.send_size(w, sel("setContentSize:"), f.size);
    msg.send1(w, sel("setContentView:"), v);
    u64 t = base.load64(vc + VC_TITLE);
    if (t != 0) msg.send1(w, sel("setTitle:"), t);
    fbase.release(vc);
}
public extern "C" u64 quasar_NSWindow_withContentViewController(u64 cl, u64 cmd, u64 vc) {
    if (vc == 0 || !is_a(vc, 0)) fbase.raise(fbase.INVALID_ARGUMENT, "+[NSWindow windowWithContentViewController:]: not a view controller");
    u64 v = msg.send0(vc, sel("view"));
    geometry.Rect f = view.frame(v);
    u64 w = msg.send0(cl, msg.get(msg.ALLOC));
    w = window.quasar_NSWindow_initWithContentRect(w, 0, rect(0.0, 0.0, f.size.width, f.size.height), 15, 2, 0);
    quasar_NSWindow_setContentViewController(w, 0, vc);
    return fbase.ar(w);
}

// ---- exports and installation --------------------------------------------------------------------

public constexpr u32 COUNT = 2 * NCLASSES;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSViewController";
        case 1: return "_OBJC_CLASS_$_NSWindowController";
        case 2: return "_OBJC_METACLASS_$_NSViewController";
        case 3: return "_OBJC_METACLASS_$_NSWindowController";
        default: return "";
    }
}
public u64 address(u32 i) {
    if (i < NCLASSES) return cls(i);
    if (i < COUNT) {
        u64 c = cls(i - NCLASSES);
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
public void install() {
    u64 r = view.responder_class();
    u64 vc = fbase.define("NSViewController", r, 0, VC_SIZE);
    u64 wc = fbase.define("NSWindowController", r, 0, WC_SIZE);
    unsafe {
        CLS[0] = vc;
        CLS[1] = wc;
    }
    fbase.im(vc, "initWithNibName:bundle:", "@32@0:8@16@24", base.fn_addr(quasar_NSViewController_initWithNibName));
    fbase.im(vc, "init", "@16@0:8", base.fn_addr(quasar_NSViewController_init));
    fbase.im(vc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSViewController_dealloc));
    fbase.im(vc, "loadView", "v16@0:8", base.fn_addr(quasar_NSViewController_loadView));
    getset(vc, "view", "setView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSViewController_view), base.fn_addr(quasar_NSViewController_setView));
    fbase.im(vc, "isViewLoaded", "c16@0:8", base.fn_addr(quasar_NSViewController_isViewLoaded));
    fbase.im(vc, "viewLoaded", "c16@0:8", base.fn_addr(quasar_NSViewController_isViewLoaded));
    fbase.im(vc, "viewDidLoad", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    fbase.im(vc, "viewWillAppear", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    fbase.im(vc, "viewDidAppear", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    fbase.im(vc, "viewWillDisappear", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    fbase.im(vc, "viewDidDisappear", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    getset(vc, "title", "setTitle:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSViewController_title), base.fn_addr(quasar_NSViewController_setTitle));
    getset(vc, "representedObject", "setRepresentedObject:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSViewController_representedObject),
           base.fn_addr(quasar_NSViewController_setRepresentedObject));
    fbase.im(vc, "nibName", "@16@0:8", base.fn_addr(quasar_NSViewController_nibName));
    fbase.im(vc, "nibBundle", "@16@0:8", base.fn_addr(quasar_NSViewController_nibBundle));
    getset(vc, "preferredContentSize", "setPreferredContentSize:", "{CGSize=dd}16@0:8", "v32@0:8{CGSize=dd}16",
           base.fn_addr(quasar_NSViewController_preferredContentSize), base.fn_addr(quasar_NSViewController_setPreferredContentSize));
    fbase.im(vc, "childViewControllers", "@16@0:8", base.fn_addr(quasar_NSViewController_childViewControllers));
    fbase.im(vc, "parentViewController", "@16@0:8", base.fn_addr(quasar_NSViewController_parentViewController));
    fbase.im(vc, "addChildViewController:", "v24@0:8@16", base.fn_addr(quasar_NSViewController_addChild));
    fbase.im(vc, "insertChildViewController:atIndex:", "v32@0:8@16q24", base.fn_addr(quasar_NSViewController_insertChild));
    fbase.im(vc, "removeChildViewControllerAtIndex:", "v24@0:8q16", base.fn_addr(quasar_NSViewController_removeChildAtIndex));
    fbase.im(vc, "removeFromParentViewController", "v16@0:8", base.fn_addr(quasar_NSViewController_removeFromParentViewController));

    fbase.im(wc, "initWithWindow:", "@24@0:8@16", base.fn_addr(quasar_NSWindowController_initWithWindow));
    fbase.im(wc, "init", "@16@0:8", base.fn_addr(quasar_NSWindowController_init));
    fbase.im(wc, "initWithWindowNibName:", "@24@0:8@16", base.fn_addr(quasar_NSWindowController_initWithWindowNibName));
    fbase.im(wc, "initWithWindowNibName:owner:", "@32@0:8@16@24", base.fn_addr(quasar_NSWindowController_initWithWindowNibNameOwner));
    fbase.im(wc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSWindowController_dealloc));
    getset(wc, "window", "setWindow:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSWindowController_window), base.fn_addr(quasar_NSWindowController_setWindow));
    fbase.im(wc, "loadWindow", "v16@0:8", base.fn_addr(quasar_NSWindowController_loadWindow));
    fbase.im(wc, "windowWillLoad", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    fbase.im(wc, "windowDidLoad", "v16@0:8", base.fn_addr(view.quasar_NSView_nothing0));
    fbase.im(wc, "isWindowLoaded", "c16@0:8", base.fn_addr(quasar_NSWindowController_isWindowLoaded));
    fbase.im(wc, "showWindow:", "v24@0:8@16", base.fn_addr(quasar_NSWindowController_showWindow));
    fbase.im(wc, "close", "v16@0:8", base.fn_addr(quasar_NSWindowController_close));
    fbase.im(wc, "windowNibName", "@16@0:8", base.fn_addr(quasar_NSWindowController_windowNibName));
    fbase.im(wc, "owner", "@16@0:8", base.fn_addr(quasar_NSWindowController_owner));
    getset(wc, "windowFrameAutosaveName", "setWindowFrameAutosaveName:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSWindowController_autosaveName),
           base.fn_addr(quasar_NSWindowController_setAutosaveName));
    getset(wc, "document", "setDocument:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSWindowController_document), base.fn_addr(quasar_NSWindowController_setDocument));
    fbase.im(wc, "windowTitleForDocumentDisplayName:", "@24@0:8@16", base.fn_addr(quasar_NSWindowController_titleForDocument));
    fbase.im(wc, "synchronizeWindowTitleWithDocumentName", "v16@0:8", base.fn_addr(quasar_NSWindowController_synchronizeTitle));
    fbase.im(wc, "setDocumentEdited:", "v20@0:8c16", base.fn_addr(quasar_NSWindowController_setDocumentEdited));
    getset(wc, "shouldCloseDocument", "setShouldCloseDocument:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSWindowController_shouldCloseDocument),
           base.fn_addr(quasar_NSWindowController_setShouldCloseDocument));
    getset(wc, "contentViewController", "setContentViewController:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSWindowController_contentViewController),
           base.fn_addr(quasar_NSWindowController_setContentViewController));

    u64 nw = window.window_class();
    getset(nw, "windowController", "setWindowController:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSWindow_windowController), base.fn_addr(quasar_NSWindow_setWindowController));
    getset(nw, "contentViewController", "setContentViewController:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSWindow_contentViewController),
           base.fn_addr(quasar_NSWindow_setContentViewController));
    fbase.cm(nw, "windowWithContentViewController:", "@24@0:8@16", base.fn_addr(quasar_NSWindow_withContentViewController));

    view.set_tree_hook(base.fn_addr(quasar_controller_tree));
    window.set_visibility_hook(base.fn_addr(quasar_controller_visibility));
    window.set_content_hook(base.fn_addr(quasar_controller_content));
}
