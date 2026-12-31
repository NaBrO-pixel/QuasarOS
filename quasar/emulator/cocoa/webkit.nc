// emulator.cocoa.webkit: WebView and WebPreferences as nibs need them
// (docs/REAL_APPLICATIONS.md RD-5, R4b).
//
// Quasar does not implement WebKit. RD-5: WebView is an NSView subclass
// that decodes from a nib and keeps what the nib sets, and every message
// that would load or show web content stops the program with the
// message's name (status 5), so a program that only loads a nib with a
// web view runs and one that uses the web view fails by name. Messages
// Quasar does not define fail as unrecognized selectors, which also name
// them. The classes are served for binaries and not declared in the SDK.
//
// WebView (keys as ScriptExec's MainMenu.nib encodes them, besides
// NSView's): Preferences (a WebPreferences), GroupName, FrameName,
// UseBackForwardList, AllowsUndo, and NSDragTypes (registered, as for
// other views). Kept: the preferences, the group and
// frame names, whether a back-forward list is kept, whether undo is
// allowed, and the six delegates (UI, download, frame load, policy,
// resource load, and the host window's) that nib outlets and programs set.
// -initWithFrame:frameName:groupName: is NSView's -initWithFrame: plus the
// names.
//
// WebPreferences: Identifier and Values (a dictionary) from a nib; kept,
// never applied (Quasar renders no web content).
@mode(controlled) module emulator.cocoa.webkit;
import std.io;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.object;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;
import emulator.graphics.geometry;
import emulator.cocoa.nibcoder;
import emulator.cocoa.view;
import emulator.cocoa.nibviews as nv;

extern "C" { void exit(i32 status); }

// WebView's fields, after NSView's.
constexpr u64 W_PREFS = 240;
constexpr u64 W_GROUP = 248;
constexpr u64 W_FRAME_NAME = 256;
constexpr u64 W_BACK_FORWARD = 264;
constexpr u64 W_UNDO = 272;
constexpr u64 W_UI = 280;            // the delegates are not retained (Cocoa's
constexpr u64 W_DOWNLOAD = 288;      // delegate convention)
constexpr u64 W_FRAME_LOAD = 296;
constexpr u64 W_POLICY = 304;
constexpr u64 W_RESOURCE = 312;
constexpr u64 W_HOST = 320;
constexpr u32 WEBVIEW_SIZE = 328;

// WebPreferences' fields, after NSObject's isa.
constexpr u64 P_IDENTIFIER = 8;
constexpr u64 P_VALUES = 16;
constexpr u32 PREFS_SIZE = 24;

static u64[2] CLS = {};
constexpr u32 NCLASSES = 2;

public u64 web_view_class() { unsafe { return CLS[0]; } }
public u64 preferences_class() { unsafe { return CLS[1]; } }

void swap(u64 o, u64 off, u64 v) {
    u64 old = base.load64(o + off);
    if (v != 0) fbase.retain(v);
    base.store64(o + off, v);
    if (old != 0) fbase.release(old);
}

// A message that would load or show web content: RD-5's refusal.
void refuse(str sel) {
    io.eprintln("quasar: -[WebView {}] was sent; Quasar does not provide WebKit, so a web view cannot load or show content (docs/REAL_APPLICATIONS.md RD-5)", sel);
    unsafe { exit(5); }
}
public extern "C" u64 quasar_WebView_mainFrame(u64 w, u64 cmd) { refuse("mainFrame"); return 0; }
public extern "C" u64 quasar_WebView_mainFrameURL(u64 w, u64 cmd) { refuse("mainFrameURL"); return 0; }
public extern "C" void quasar_WebView_setMainFrameURL(u64 w, u64 cmd, u64 u) { refuse("setMainFrameURL:"); }
public extern "C" void quasar_WebView_makeTextLarger(u64 w, u64 cmd, u64 s) { refuse("makeTextLarger:"); }
public extern "C" void quasar_WebView_makeTextSmaller(u64 w, u64 cmd, u64 s) { refuse("makeTextSmaller:"); }
public extern "C" u64 quasar_WebView_stringByEvaluatingJavaScriptFromString(u64 w, u64 cmd, u64 s) { refuse("stringByEvaluatingJavaScriptFromString:"); return 0; }

// ---- WebView ---------------------------------------------------------------------------------

public extern "C" u64 quasar_WebView_initWithFrameNames(u64 w, u64 cmd, geometry.Rect r, u64 frame, u64 group) {
    u64 v = view.quasar_NSView_initWithFrame(w, fbase.sel("initWithFrame:"), r);
    if (v == 0) return 0;
    swap(v, W_FRAME_NAME, frame);
    swap(v, W_GROUP, group);
    base.store64(v + W_BACK_FORWARD, 1);
    return v;
}
public extern "C" void quasar_WebView_dealloc(u64 w, u64 cmd) {
    u64[3] offs = {W_PREFS, W_GROUP, W_FRAME_NAME};
    for (usize i = 0; i < 3; i++) {
        u64 o = base.load64(w + offs[i]);
        if (o != 0) fbase.release(o);
    }
    view.quasar_NSView_dealloc(w, cmd);
}
public extern "C" u64 quasar_WebView_preferences(u64 w, u64 cmd) { return base.load64(w + W_PREFS); }
public extern "C" void quasar_WebView_setPreferences(u64 w, u64 cmd, u64 p) {
    if (p != 0 && !fbase.kind_of(p, preferences_class())) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[WebView setPreferences:]: not a WebPreferences");
    }
    swap(w, W_PREFS, p);
}
public extern "C" u64 quasar_WebView_groupName(u64 w, u64 cmd) { return base.load64(w + W_GROUP); }
public extern "C" void quasar_WebView_setGroupName(u64 w, u64 cmd, u64 g) { swap(w, W_GROUP, g); }
public extern "C" u64 quasar_WebView_maintainsBackForwardList(u64 w, u64 cmd) { return base.load64(w + W_BACK_FORWARD) != 0 ? 1 : 0; }
public extern "C" void quasar_WebView_setMaintainsBackForwardList(u64 w, u64 cmd, u64 f) { base.store64(w + W_BACK_FORWARD, (f & 0xff) != 0 ? 1 : 0); }
public extern "C" u64 quasar_WebView_allowsUndo(u64 w, u64 cmd) { return base.load64(w + W_UNDO) != 0 ? 1 : 0; }
public extern "C" void quasar_WebView_setAllowsUndo(u64 w, u64 cmd, u64 f) { base.store64(w + W_UNDO, (f & 0xff) != 0 ? 1 : 0); }

public extern "C" u64 quasar_WebView_UIDelegate(u64 w, u64 cmd) { return base.load64(w + W_UI); }
public extern "C" void quasar_WebView_setUIDelegate(u64 w, u64 cmd, u64 d) { base.store64(w + W_UI, d); }
public extern "C" u64 quasar_WebView_downloadDelegate(u64 w, u64 cmd) { return base.load64(w + W_DOWNLOAD); }
public extern "C" void quasar_WebView_setDownloadDelegate(u64 w, u64 cmd, u64 d) { base.store64(w + W_DOWNLOAD, d); }
public extern "C" u64 quasar_WebView_frameLoadDelegate(u64 w, u64 cmd) { return base.load64(w + W_FRAME_LOAD); }
public extern "C" void quasar_WebView_setFrameLoadDelegate(u64 w, u64 cmd, u64 d) { base.store64(w + W_FRAME_LOAD, d); }
public extern "C" u64 quasar_WebView_policyDelegate(u64 w, u64 cmd) { return base.load64(w + W_POLICY); }
public extern "C" void quasar_WebView_setPolicyDelegate(u64 w, u64 cmd, u64 d) { base.store64(w + W_POLICY, d); }
public extern "C" u64 quasar_WebView_resourceLoadDelegate(u64 w, u64 cmd) { return base.load64(w + W_RESOURCE); }
public extern "C" void quasar_WebView_setResourceLoadDelegate(u64 w, u64 cmd, u64 d) { base.store64(w + W_RESOURCE, d); }
public extern "C" u64 quasar_WebView_hostWindow(u64 w, u64 cmd) { return base.load64(w + W_HOST); }
public extern "C" void quasar_WebView_setHostWindow(u64 w, u64 cmd, u64 d) { base.store64(w + W_HOST, d); }

// The nib keys of a WebView, after NSView's (nibviews.register_view).
public extern "C" void quasar_nib_web_view_keys(u64 w, u64 c) {
    u64 p = nv.obj(c, "Preferences");
    if (p != 0 && !fbase.kind_of(p, preferences_class())) {
        nibcoder_fail(c, "class WebView: Preferences is not a WebPreferences");
        return;
    }
    swap(w, W_PREFS, p);
    u64 g = nv.obj(c, "GroupName");
    if (g != 0 && !nv.is_string(g)) {
        nibcoder_fail(c, "class WebView: GroupName is not a string");
        return;
    }
    swap(w, W_GROUP, g);
    u64 f = nv.obj(c, "FrameName");
    if (f != 0 && !nv.is_string(f)) {
        nibcoder_fail(c, "class WebView: FrameName is not a string");
        return;
    }
    swap(w, W_FRAME_NAME, f);
    base.store64(w + W_BACK_FORWARD, nv.has(c, "UseBackForwardList") && !nv.boolean(c, "UseBackForwardList") ? 0 : 1);
    base.store64(w + W_UNDO, nv.boolean(c, "AllowsUndo") ? 1 : 0);
    // The pasteboard types the view takes in drags, registered as for any
    // view (cocoa/drag.nc).
    u64 types = nv.obj(c, "NSDragTypes");
    if (types != 0) {
        u64 all = dispatch.send0(types, fbase.sel("allObjects"));
        if (all != 0 && array.count(all) > 0) { u64 r = dispatch.send1(w, fbase.sel("registerForDraggedTypes:"), all); }
    }
}
void nibcoder_fail(u64 c, str why) { nibcoder.coder_fail(c, why); }

// ---- WebPreferences ----------------------------------------------------------------------

public extern "C" u64 quasar_WebPreferences_initWithCoder(u64 p, u64 cmd, u64 c) {
    u64 id = nv.obj(c, "Identifier");
    if (id != 0 && !nv.is_string(id)) {
        nibcoder.coder_fail(c, "class WebPreferences: Identifier is not a string");
        return 0;
    }
    u64 vals = nv.obj(c, "Values");
    if (vals != 0 && base.type_of(vals) != base.TYPE_DICTIONARY) {
        nibcoder.coder_fail(c, "class WebPreferences: Values is not a dictionary");
        return 0;
    }
    swap(p, P_IDENTIFIER, id);
    swap(p, P_VALUES, vals);
    return p;
}
public extern "C" u64 quasar_WebPreferences_identifier(u64 p, u64 cmd) { return base.load64(p + P_IDENTIFIER); }
public extern "C" void quasar_WebPreferences_dealloc(u64 p, u64 cmd) {
    u64[2] offs = {P_IDENTIFIER, P_VALUES};
    for (usize i = 0; i < 2; i++) {
        u64 o = base.load64(p + offs[i]);
        if (o != 0) fbase.release(o);
    }
    nsobject.dispose(p);
}

// ---- exports and installation ---------------------------------------------------------------

public str<'static> install_name() { return "/System/Library/Frameworks/WebKit.framework/Versions/A/WebKit"; }

public constexpr u32 COUNT = 2 * NCLASSES;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_WebView";
        case 1: return "_OBJC_CLASS_$_WebPreferences";
        case 2: return "_OBJC_METACLASS_$_WebView";
        case 3: return "_OBJC_METACLASS_$_WebPreferences";
        default: return "";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i < NCLASSES) return CLS[usize(i)];
        if (i < COUNT) {
            u64 c = CLS[usize(i - NCLASSES)];
            return c == 0 ? 0 : classes.isa(c);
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
    u64 wv = fbase.define("WebView", view.view_class(), 0, WEBVIEW_SIZE);
    u64 wp = fbase.define("WebPreferences", nsobject.class_object(), 0, PREFS_SIZE);
    unsafe {
        CLS[0] = wv;
        CLS[1] = wp;
    }
    fbase.im(wv, "initWithFrame:frameName:groupName:", "@64@0:8{CGRect={CGPoint=dd}{CGSize=dd}}16@48@56", base.fn_addr(quasar_WebView_initWithFrameNames));
    fbase.im(wv, "dealloc", "v16@0:8", base.fn_addr(quasar_WebView_dealloc));
    getset(wv, "preferences", "setPreferences:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_preferences), base.fn_addr(quasar_WebView_setPreferences));
    getset(wv, "groupName", "setGroupName:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_groupName), base.fn_addr(quasar_WebView_setGroupName));
    getset(wv, "maintainsBackForwardList", "setMaintainsBackForwardList:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_WebView_maintainsBackForwardList), base.fn_addr(quasar_WebView_setMaintainsBackForwardList));
    getset(wv, "allowsUndo", "setAllowsUndo:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_WebView_allowsUndo), base.fn_addr(quasar_WebView_setAllowsUndo));
    getset(wv, "UIDelegate", "setUIDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_UIDelegate), base.fn_addr(quasar_WebView_setUIDelegate));
    getset(wv, "downloadDelegate", "setDownloadDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_downloadDelegate), base.fn_addr(quasar_WebView_setDownloadDelegate));
    getset(wv, "frameLoadDelegate", "setFrameLoadDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_frameLoadDelegate), base.fn_addr(quasar_WebView_setFrameLoadDelegate));
    getset(wv, "policyDelegate", "setPolicyDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_policyDelegate), base.fn_addr(quasar_WebView_setPolicyDelegate));
    getset(wv, "resourceLoadDelegate", "setResourceLoadDelegate:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_resourceLoadDelegate), base.fn_addr(quasar_WebView_setResourceLoadDelegate));
    getset(wv, "hostWindow", "setHostWindow:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_WebView_hostWindow), base.fn_addr(quasar_WebView_setHostWindow));
    fbase.im(wv, "mainFrame", "@16@0:8", base.fn_addr(quasar_WebView_mainFrame));
    fbase.im(wv, "mainFrameURL", "@16@0:8", base.fn_addr(quasar_WebView_mainFrameURL));
    fbase.im(wv, "setMainFrameURL:", "v24@0:8@16", base.fn_addr(quasar_WebView_setMainFrameURL));
    fbase.im(wv, "makeTextLarger:", "v24@0:8@16", base.fn_addr(quasar_WebView_makeTextLarger));
    fbase.im(wv, "makeTextSmaller:", "v24@0:8@16", base.fn_addr(quasar_WebView_makeTextSmaller));
    fbase.im(wv, "stringByEvaluatingJavaScriptFromString:", "@24@0:8@16", base.fn_addr(quasar_WebView_stringByEvaluatingJavaScriptFromString));
    nv.register_view(wv, 0, base.fn_addr(quasar_nib_web_view_keys));

    fbase.im(wp, "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_WebPreferences_initWithCoder));
    fbase.im(wp, "identifier", "@16@0:8", base.fn_addr(quasar_WebPreferences_identifier));
    fbase.im(wp, "dealloc", "v16@0:8", base.fn_addr(quasar_WebPreferences_dealloc));
}
