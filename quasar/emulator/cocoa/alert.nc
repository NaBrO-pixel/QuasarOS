// emulator.cocoa.alert: NSAlert (docs/FRAMEWORKS.md §7i, docs/APPKIT.md
// A8), from AppKit's documentation.
//
// An alert is a panel (NSPanel, titled, untitled text) laid out when it is
// shown (or by layout): the icon (48 points, at the top left: the
// alert's icon, else the application's icon; none when neither is set),
// the message text in the bold system font of 13 points, the informative
// text in the system font of 11 points (both wrapped to the width), the
// accessory view, the suppression check box, and the buttons in a row
// at the bottom right, the first rightmost. The content is 420 points
// wide (Quasar's choice), or wider for a wide accessory view or many
// buttons.
//
// addButtonWithTitle: adds a push button tagged NSAlertFirstButtonReturn
// (1000) plus its index; the first has Return as its key equivalent, a
// button titled "Cancel" has Escape and one titled "Don't Save" has
// Command-D, as AppKit documents. A button ends the alert with its tag.
// An alert shown with no buttons gets an "OK" button first.
//
// runModal lays the alert out, centres its window, runs it modally
// (NSApplication's runModalForWindow:), orders it out and returns the
// button's tag. beginSheetModalForWindow:completionHandler: shows it as
// the window's sheet; the handler gets the tag. The alert is kept
// (retained) until one of its buttons ends the sheet. The suppression button is
// a check box titled "Do not show this message again" (AppKit's
// default), made on first use and shown when showsSuppressionButton.
// alertWithError: takes the error's localizedDescription as the message
// and its localizedRecoverySuggestion as the informative text (Quasar's
// NSError has no localizedRecoveryOptions yet: the alert gets OK).
//
// Quasar's choices: a new alert's message and informative texts are
// empty; alertStyle (warning, informational, critical) is kept and does
// not change the drawing (macOS badges the icon of a critical alert;
// Quasar draws no caution symbol: AppKit's images are not used).
//
// Not done: help (showsHelp, helpAnchor), the delegate, the error's
// recovery options and attempter, NSAlert's
// deprecated class methods and beginSheetModalForWindow:modalDelegate:...
@mode(controlled) module emulator.cocoa.alert;
import emulator.cocoa.application;
import emulator.cocoa.control;
import emulator.cocoa.modal;
import emulator.cocoa.msg;
import emulator.cocoa.nscolor;
import emulator.cocoa.textkit;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.string;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

static u64[2] CLS = {};   // NSAlert, the alert's content view
static u64 BUTTON = 0;    // NSButton
public u64 alert_class() { unsafe { return CLS[0]; } }

u64 sel(str s) { return fbase.sel(s); }
geometry.Rect rect(f64 x, f64 y, f64 w, f64 h) { return geometry.Rect{geometry.Point{x, y}, geometry.Size{w, h}}; }
f64 maxf(f64 a, f64 b) { return a > b ? a : b; }
f64 ceilf(f64 v) {
    f64 t = f64(i64(v));
    return t < v ? t + 1.0 : t;
}

// The layout after NSObject's isa: +8 message text, +16 informative text
// (copied), +24 style, +32 icon, +40 buttons (NSMutableArray), +48
// showsSuppressionButton, +56 the suppression button, +64 the accessory
// view, +72 the window (each retained).
constexpr u64 L_MESSAGE = 8;
constexpr u64 L_INFO = 16;
constexpr u64 L_STYLE = 24;
constexpr u64 L_ICON = 32;
constexpr u64 L_BUTTONS = 40;
constexpr u64 L_SHOWS_SUPPRESSION = 48;
constexpr u64 L_SUPPRESSION = 56;
constexpr u64 L_ACCESSORY = 64;
constexpr u64 L_WINDOW = 72;
constexpr u64 L_KEPT = 80;      // 1: retained while shown as a sheet
constexpr u32 ALERT_SIZE = 88;

// The content view: after NSView's fields, the alert (not retained).
constexpr u64 V_ALERT = view.VIEW_SIZE;
constexpr u32 AVIEW_SIZE = view.VIEW_SIZE + 8;

public constexpr i64 FIRST_BUTTON = 1000;
constexpr f64 WIDTH = 420.0;
constexpr f64 PAD = 20.0;
constexpr f64 ICON = 48.0;

void swap(u64 o, u64 off, u64 v, bool copy) {
    u64 old = base.load64(o + off);
    u64 n = 0;
    if (v != 0) n = copy ? msg.send0(v, msg.get(msg.COPY)) : fbase.retain(v);
    base.store64(o + off, n);
    if (old != 0) fbase.release(old);
}
u64 empty() { return fbase.ar(string.from_str("")); }

public extern "C" u64 quasar_NSAlert_init(u64 a, u64 cmd) {
    swap(a, L_MESSAGE, empty(), true);
    swap(a, L_INFO, empty(), true);
    base.store64(a + L_STYLE, 0);   // NSAlertStyleWarning
    base.store64(a + L_BUTTONS, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    return a;
}
public extern "C" void quasar_NSAlert_dealloc(u64 a, u64 cmd) {
    u64 w = base.load64(a + L_WINDOW);
    if (w != 0) {
        u64 cv = base.load64(w + view.W_CONTENT);
        if (cv != 0) base.store64(cv + V_ALERT, 0);
    }
    u64[7] offs = {L_MESSAGE, L_INFO, L_ICON, L_BUTTONS, L_SUPPRESSION, L_ACCESSORY, L_WINDOW};
    for (usize i = 0; i < 7; i++) {
        u64 v = base.load64(a + offs[i]);
        if (v != 0) fbase.release(v);
    }
    nsobject.dispose(a);
}
public extern "C" u64 quasar_NSAlert_messageText(u64 a, u64 cmd) { return base.load64(a + L_MESSAGE); }
public extern "C" void quasar_NSAlert_setMessageText(u64 a, u64 cmd, u64 s) { swap(a, L_MESSAGE, s == 0 ? empty() : s, true); }
public extern "C" u64 quasar_NSAlert_informativeText(u64 a, u64 cmd) { return base.load64(a + L_INFO); }
public extern "C" void quasar_NSAlert_setInformativeText(u64 a, u64 cmd, u64 s) { swap(a, L_INFO, s == 0 ? empty() : s, true); }
public extern "C" u64 quasar_NSAlert_alertStyle(u64 a, u64 cmd) { return base.load64(a + L_STYLE); }
public extern "C" void quasar_NSAlert_setAlertStyle(u64 a, u64 cmd, u64 st) { base.store64(a + L_STYLE, st); }
// The alert's icon, else the application's.
public extern "C" u64 quasar_NSAlert_icon(u64 a, u64 cmd) {
    u64 i = base.load64(a + L_ICON);
    if (i != 0) return i;
    return application.quasar_NSApplication_icon(application.shared(), 0);
}
public extern "C" void quasar_NSAlert_setIcon(u64 a, u64 cmd, u64 i) { swap(a, L_ICON, i, false); }
public extern "C" u64 quasar_NSAlert_buttons(u64 a, u64 cmd) { return msg.send1(fbase.cls(fbase.NSARRAY), msg.get(msg.ARRAY_WITH_ARRAY), base.load64(a + L_BUTTONS)); }
public extern "C" u64 quasar_NSAlert_accessoryView(u64 a, u64 cmd) { return base.load64(a + L_ACCESSORY); }
public extern "C" void quasar_NSAlert_setAccessoryView(u64 a, u64 cmd, u64 v) { swap(a, L_ACCESSORY, v, false); }
public extern "C" u8 quasar_NSAlert_showsSuppressionButton(u64 a, u64 cmd) { return u8(base.load64(a + L_SHOWS_SUPPRESSION)); }
public extern "C" void quasar_NSAlert_setShowsSuppressionButton(u64 a, u64 cmd, u8 b) { base.store64(a + L_SHOWS_SUPPRESSION, b != 0 ? 1 : 0); }
public extern "C" u64 quasar_NSAlert_suppressionButton(u64 a, u64 cmd) {
    u64 b = base.load64(a + L_SUPPRESSION);
    if (b == 0) {
        u64 t = fbase.ar(string.from_str("Do not show this message again"));
        unsafe { b = control.quasar_NSButton_checkbox(BUTTON, 0, t, 0, 0); }
        base.store64(a + L_SUPPRESSION, fbase.retain(b));
    }
    return b;
}

bool title_is(u64 t, str s) {
    u64 o = string.from_str(s);
    bool eq = msg.send1_bool(t, sel("isEqualToString:"), o);
    fbase.release(o);
    return eq;
}
public extern "C" u64 quasar_NSAlert_addButton(u64 a, u64 cmd, u64 title) {
    u64 list = base.load64(a + L_BUTTONS);
    u64 n = msg.send0(list, msg.get(msg.COUNT));
    u64 t = title != 0 ? title : empty();
    u64 b = 0;
    unsafe { b = control.quasar_NSButton_withTitle(BUTTON, 0, t, a, sel("_quasarAlertButton:")); }
    u64 x = msg.send1(b, sel("setTag:"), bitcast::<u64>(FIRST_BUTTON + i64(n)));
    if (n == 0) {
        x = msg.send1(b, sel("setKeyEquivalent:"), fbase.ar(string.from_str("\u{d}")));
    } else if (title_is(t, "Cancel")) {
        x = msg.send1(b, sel("setKeyEquivalent:"), fbase.ar(string.from_str("\u{1b}")));
    } else if (title_is(t, "Don't Save") || title_is(t, "Don\u{2019}t Save")) {
        x = msg.send1(b, sel("setKeyEquivalent:"), fbase.ar(string.from_str("d")));
        x = msg.send1(b, sel("setKeyEquivalentModifierMask:"), 1048576);
    }
    x = msg.send1(list, msg.get(msg.ADD_OBJECT), b);
    return b;
}

// ---- the window and its layout ---------------------------------------------------------------

u64 message_font() { return textkit.quasar_NSFont_boldSystemFontOfSize(0, 0, 13.0); }
u64 info_font() { return textkit.quasar_NSFont_systemFontOfSize(0, 0, 11.0); }
f64 text_x(u64 a) { return quasar_NSAlert_icon(a, 0) != 0 ? PAD + ICON + PAD : PAD; }
// The height s takes wrapped to width w (0 for an empty string).
f64 text_height(u64 s, u64 font, f64 w) {
    if (s == 0 || string.quasar_CFStringGetLength(s) == 0) return 0.0;
    geometry.Rect r = rect(0.0, 0.0, 0.0, 0.0);
    textkit.quasar_NSString_boundingRect(u64(addr(&r)), s, 0, geometry.Size{w, 1.0e7}, 1, control.attributes(font, nscolor.system_color(0)));
    return ceilf(r.size.height);
}

public extern "C" u64 quasar_NSAlert_window(u64 a, u64 cmd) {
    u64 w = base.load64(a + L_WINDOW);
    if (w != 0) return w;
    u64 p = nsobject.create(modal.panel_class(), 0);
    w = window.quasar_NSWindow_initWithContentRect(p, 0, rect(0.0, 0.0, WIDTH, 120.0), window.TITLED, 2, 0);
    u64 cv = 0;
    unsafe { cv = nsobject.create(CLS[1], 0); }
    u64 x = view.quasar_NSView_initWithFrame(cv, 0, rect(0.0, 0.0, WIDTH, 120.0));
    base.store64(cv + V_ALERT, a);
    x = msg.send1(w, sel("setContentView:"), cv);
    fbase.release(cv);
    base.store64(a + L_WINDOW, w);
    return w;
}

public extern "C" void quasar_NSAlert_layout(u64 a, u64 cmd) {
    u64 w = quasar_NSAlert_window(a, 0);
    u64 cv = base.load64(w + view.W_CONTENT);
    u64 list = base.load64(a + L_BUTTONS);
    if (msg.send0(list, msg.get(msg.COUNT)) == 0) {
        u64 b = quasar_NSAlert_addButton(a, 0, fbase.ar(string.from_str("OK")));
    }
    // Take out what an earlier layout put in.
    u64 subs = fbase.retain(msg.send0(cv, sel("subviews")));
    u64 ns = msg.send0(subs, msg.get(msg.COUNT));
    for (u64 i = 0; i < ns; i++) {
        u64 x = msg.send0(msg.send1(subs, msg.get(msg.OBJECT_AT_INDEX), i), sel("removeFromSuperview"));
    }
    fbase.release(subs);
    // The buttons' widths decide the minimum width.
    u64 nb = msg.send0(list, msg.get(msg.COUNT));
    f64 row = 0.0;
    f64 bh = 0.0;
    for (u64 i = 0; i < nb; i++) {
        u64 b = msg.send1(list, msg.get(msg.OBJECT_AT_INDEX), i);
        u64 x = msg.send0(b, sel("sizeToFit"));
        geometry.Rect f = view.frame(b);
        row = row + maxf(f.size.width, 80.0) + (i > 0 ? 12.0 : 0.0);
        bh = maxf(bh, f.size.height);
    }
    u64 acc = base.load64(a + L_ACCESSORY);
    f64 tx = text_x(a);
    f64 width = maxf(WIDTH, row + 2.0 * PAD);
    if (acc != 0) width = maxf(width, tx + view.frame(acc).size.width + PAD);
    f64 tw = width - tx - PAD;
    f64 mh = text_height(base.load64(a + L_MESSAGE), message_font(), tw);
    f64 ih = text_height(base.load64(a + L_INFO), info_font(), tw);
    // From the top: the texts (beside the icon), then the accessory view,
    // the suppression button and the buttons.
    f64 top = PAD + mh + (ih > 0.0 ? (mh > 0.0 ? 8.0 : 0.0) + ih : 0.0);
    if (quasar_NSAlert_icon(a, 0) != 0) top = maxf(top, PAD + ICON);
    f64 acc_h = acc != 0 ? view.frame(acc).size.height : 0.0;
    u64 sup = base.load64(a + L_SHOWS_SUPPRESSION) != 0 ? quasar_NSAlert_suppressionButton(a, 0) : 0;
    f64 sup_h = 0.0;
    if (sup != 0) {
        u64 x = msg.send0(sup, sel("sizeToFit"));
        sup_h = view.frame(sup).size.height;
    }
    f64 height = top + (acc != 0 ? 12.0 + acc_h : 0.0) + (sup != 0 ? 12.0 + sup_h : 0.0) + PAD + bh + PAD;
    msg.send_size(w, sel("setContentSize:"), geometry.Size{width, height});
    u64 x = 0;
    msg.send_rect(cv, msg.get(msg.SET_FRAME), rect(0.0, 0.0, width, height));
    f64 y = height - top;
    if (acc != 0) {
        y = y - 12.0 - acc_h;
        msg.send_point(acc, msg.get(msg.SET_FRAME_ORIGIN), geometry.Point{tx, y});
        x = msg.send1(cv, sel("addSubview:"), acc);
    }
    if (sup != 0) {
        y = y - 12.0 - sup_h;
        geometry.Rect sf = view.frame(sup);
        msg.send_rect(sup, msg.get(msg.SET_FRAME), rect(tx, y, sf.size.width, sf.size.height));
        x = msg.send1(cv, sel("addSubview:"), sup);
    }
    f64 right = width - PAD;
    for (u64 i = 0; i < nb; i++) {
        u64 b = msg.send1(list, msg.get(msg.OBJECT_AT_INDEX), i);
        geometry.Rect f = view.frame(b);
        f64 bw = maxf(f.size.width, 80.0);
        msg.send_rect(b, msg.get(msg.SET_FRAME), rect(right - bw, PAD, bw, f.size.height));
        x = msg.send1(cv, sel("addSubview:"), b);
        right = right - bw - 12.0;
    }
    u64 y2 = msg.send1(w, sel("makeFirstResponder:"), 0);
    view.quasar_NSView_setNeedsDisplay(cv, 0, 1);
}

// The content view draws the icon and the texts.
public extern "C" void quasar_AlertView_drawRect(u64 v, u64 cmd, geometry.Rect dirty) {
    u64 a = base.load64(v + V_ALERT);
    if (a == 0) return;
    geometry.Rect b = view.bounds(v);
    u64 icon = quasar_NSAlert_icon(a, 0);
    if (icon != 0) control.draw_image(icon, rect(PAD, b.size.height - PAD - ICON, ICON, ICON), 1.0);
    f64 tx = text_x(a);
    f64 tw = b.size.width - tx - PAD;
    u64 m = base.load64(a + L_MESSAGE);
    u64 info = base.load64(a + L_INFO);
    f64 mh = text_height(m, message_font(), tw);
    f64 ih = text_height(info, info_font(), tw);
    f64 top = b.size.height - PAD;
    if (mh > 0.0) {
        textkit.quasar_NSString_drawInRect(m, 0, rect(tx, top - mh, tw, mh), control.attributes(message_font(), nscolor.system_color(0)));
        top = top - mh - 8.0;
    }
    if (ih > 0.0) {
        textkit.quasar_NSString_drawInRect(info, 0, rect(tx, top - ih, tw, ih), control.attributes(info_font(), nscolor.system_color(0)));
    }
}

// A button ends the alert with its tag.
public extern "C" void quasar_NSAlert_buttonPressed(u64 a, u64 cmd, u64 sender) {
    i64 tag = bitcast::<i64>(msg.send0(sender, msg.get(msg.TAG)));
    u64 w = base.load64(a + L_WINDOW);
    u64 parent = w != 0 ? base.load64(w + view.W_SHEET_PARENT) : 0;
    if (parent != 0) {
        modal.quasar_NSWindow_endSheetReturnCode(parent, 0, w, tag);
        if (base.load64(a + L_KEPT) != 0) {
            base.store64(a + L_KEPT, 0);
            fbase.release(a);
        }
        return;
    }
    modal.quasar_NSApplication_stopModalWithCode(application.shared(), 0, tag);
}

public extern "C" i64 quasar_NSAlert_runModal(u64 a, u64 cmd) {
    fbase.retain(a);
    quasar_NSAlert_layout(a, 0);
    u64 w = base.load64(a + L_WINDOW);
    u64 x = msg.send0(w, sel("center"));
    i64 r = bitcast::<i64>(msg.send1(application.shared(), sel("runModalForWindow:"), w));
    x = msg.send1(w, sel("orderOut:"), 0);
    fbase.release(a);
    return r;
}
public extern "C" void quasar_NSAlert_beginSheet(u64 a, u64 cmd, u64 parent, u64 handler) {
    if (parent == 0 || !window.is_window(parent)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSAlert beginSheetModalForWindow:completionHandler:]: the window is nil or not a window");
        return;
    }
    quasar_NSAlert_layout(a, 0);
    // Kept until a button ends the sheet (the program need not keep it).
    if (base.load64(a + L_KEPT) == 0) {
        base.store64(a + L_KEPT, 1);
        fbase.retain(a);
    }
    modal.quasar_NSWindow_beginSheet(parent, 0, base.load64(a + L_WINDOW), handler);
}

public extern "C" u64 quasar_NSAlert_alertWithError(u64 c, u64 cmd, u64 err) {
    u64 a = msg.send0(msg.send0(c, msg.get(msg.ALLOC)), msg.get(msg.INIT));
    if (err != 0) {
        quasar_NSAlert_setMessageText(a, 0, msg.send0(err, sel("localizedDescription")));
        quasar_NSAlert_setInformativeText(a, 0, msg.send0(err, sel("localizedRecoverySuggestion")));
    }
    return fbase.ar(a);
}

// ---- exported symbols -----------------------------------------------------------------------

public constexpr u32 COUNT = 2;
public str<'static> name(u32 i) {
    if (i == 0) return "_OBJC_CLASS_$_NSAlert";
    if (i == 1) return "_OBJC_METACLASS_$_NSAlert";
    return "";
}
public u64 address(u32 i) {
    unsafe {
        if (i == 0) return CLS[0];
        if (i == 1) return CLS[0] == 0 ? 0 : classes.isa(CLS[0]);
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

// ---- installing -----------------------------------------------------------------------------

void getset(u64 c, str get, str set, str gt, str st, u64 g, u64 s) {
    fbase.im(c, get, gt, g);
    fbase.im(c, set, st, s);
}
public void install() {
    u64 al = fbase.define("NSAlert", nsobject.class_object(), 0, ALERT_SIZE);
    u64 av = fbase.define("_QuasarAlertView", view.view_class(), 0, AVIEW_SIZE);
    unsafe {
        CLS[0] = al;
        CLS[1] = av;
        BUTTON = classes.find_class("NSButton");
    }
    fbase.im(av, "drawRect:", "v48@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16", base.fn_addr(quasar_AlertView_drawRect));
    fbase.im(al, "init", "@16@0:8", base.fn_addr(quasar_NSAlert_init));
    fbase.im(al, "dealloc", "v16@0:8", base.fn_addr(quasar_NSAlert_dealloc));
    fbase.cm(al, "alertWithError:", "@24@0:8@16", base.fn_addr(quasar_NSAlert_alertWithError));
    getset(al, "messageText", "setMessageText:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSAlert_messageText), base.fn_addr(quasar_NSAlert_setMessageText));
    getset(al, "informativeText", "setInformativeText:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSAlert_informativeText), base.fn_addr(quasar_NSAlert_setInformativeText));
    getset(al, "alertStyle", "setAlertStyle:", "Q16@0:8", "v24@0:8Q16", base.fn_addr(quasar_NSAlert_alertStyle), base.fn_addr(quasar_NSAlert_setAlertStyle));
    getset(al, "icon", "setIcon:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSAlert_icon), base.fn_addr(quasar_NSAlert_setIcon));
    getset(al, "accessoryView", "setAccessoryView:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSAlert_accessoryView), base.fn_addr(quasar_NSAlert_setAccessoryView));
    getset(al, "showsSuppressionButton", "setShowsSuppressionButton:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSAlert_showsSuppressionButton),
           base.fn_addr(quasar_NSAlert_setShowsSuppressionButton));
    fbase.im(al, "suppressionButton", "@16@0:8", base.fn_addr(quasar_NSAlert_suppressionButton));
    fbase.im(al, "buttons", "@16@0:8", base.fn_addr(quasar_NSAlert_buttons));
    fbase.im(al, "addButtonWithTitle:", "@24@0:8@16", base.fn_addr(quasar_NSAlert_addButton));
    fbase.im(al, "window", "@16@0:8", base.fn_addr(quasar_NSAlert_window));
    fbase.im(al, "layout", "v16@0:8", base.fn_addr(quasar_NSAlert_layout));
    fbase.im(al, "runModal", "q16@0:8", base.fn_addr(quasar_NSAlert_runModal));
    fbase.im(al, "beginSheetModalForWindow:completionHandler:", "v32@0:8@16@?24", base.fn_addr(quasar_NSAlert_beginSheet));
    fbase.im(al, "_quasarAlertButton:", "v24@0:8@16", base.fn_addr(quasar_NSAlert_buttonPressed));
}
