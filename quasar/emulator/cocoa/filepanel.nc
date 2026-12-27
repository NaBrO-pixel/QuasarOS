// emulator.cocoa.filepanel: NSSavePanel and NSOpenPanel
// (docs/FRAMEWORKS.md §7i, docs/APPKIT.md A8), from AppKit's
// documentation.
//
// The panels are answered by the window system's file dialog (GTK's
// GtkFileDialog, cocoa/gtkwin.nc: modal and transient for the window a
// sheet is begun on), or, with the offscreen backend, by the AD-10
// script: "choose PATH..." or "cancel" while a panel waits. Without
// either (offscreen with no script, or a GTK older than 4.10) a panel is
// cancelled at once, with a warning. One panel waits at a time: showing
// another raises NSInternalInconsistencyException (Quasar's choice).
//
// runModal waits for the answer, taking events meanwhile in
// NSModalPanelRunLoopMode (mouse downs, key downs and scrolls for the
// application's windows are dropped), and returns NSModalResponseOK or
// NSModalResponseCancel. beginSheetModalForWindow:completionHandler: and
// beginWithCompletionHandler: return at once; the handler is called on
// the main queue with the response. The panel is not drawn by Quasar, so
// it is not attached to the window as a sheet (attachedSheet stays nil).
//
// A script's answer is checked as the dialog would: an open panel's paths
// must exist; a directory needs canChooseDirectories, a file
// canChooseFiles, more than one path allowsMultipleSelection. A save
// panel takes one path whose directory exists; without an extension in
// allowedFileTypes the first of them is appended. Relative paths are
// taken in directoryURL. A refused answer stops the script (status 2).
//
// After OK: URL (and an open panel's URLs), directoryURL the chosen
// path's directory, a save panel's nameFieldStringValue the file name.
//
// Defaults (Quasar's choices where AppKit's documentation is silent):
// directoryURL the home directory; nameFieldStringValue empty; prompt
// "Save" or "Open"; message empty; canCreateDirectories YES for a save
// panel, NO for an open panel; canChooseFiles YES, canChooseDirectories
// NO, allowsMultipleSelection NO.
//
// Not done: allowedContentTypes (no UTType), the delegate
// (NSOpenSavePanelDelegate), accessory views, tag names, showsHiddenFiles
// and canCreateDirectories reaching GTK's dialog (they are kept), both
// files and directories in one GTK dialog (with canChooseFiles a GTK open
// dialog chooses files only).
@mode(controlled) module emulator.cocoa.filepanel;
import emulator.cocoa.application;
import emulator.cocoa.event;
import emulator.cocoa.gtkwin;
import emulator.cocoa.modal;
import emulator.cocoa.msg;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.core.log;
import emulator.graphics.geometry;
import emulator.libraries.cf.base;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.gcd;
import emulator.objc.nsobject;

static u64[2] CLS = {};   // NSSavePanel, NSOpenPanel
u64 sel(str s) { return fbase.sel(s); }

// After NSPanel's fields.
constexpr u64 F_DIR = modal.PANEL_SIZE;          // NSURL (retained)
constexpr u64 F_NAME = modal.PANEL_SIZE + 8;     // NSString (copied)
constexpr u64 F_URLS = modal.PANEL_SIZE + 16;    // NSArray of NSURL (retained)
constexpr u64 F_PROMPT = modal.PANEL_SIZE + 24;
constexpr u64 F_MESSAGE = modal.PANEL_SIZE + 32;
constexpr u64 F_TYPES = modal.PANEL_SIZE + 40;   // NSArray of extensions (copied), or 0
constexpr u64 F_FLAGS = modal.PANEL_SIZE + 48;
constexpr u64 F_HANDLER = modal.PANEL_SIZE + 56; // the completion handler (copied)
constexpr u64 F_STATE = modal.PANEL_SIZE + 64;   // 0 idle, 1 waiting, 2 answered
constexpr u64 F_RESPONSE = modal.PANEL_SIZE + 72;
constexpr u64 F_PARENT = modal.PANEL_SIZE + 80;  // the window of a sheet (not retained)
constexpr u32 FP_SIZE = modal.PANEL_SIZE + 88;

constexpr u64 CREATE_DIRS = 1;
constexpr u64 HIDDEN = 2;
constexpr u64 FILES = 4;
constexpr u64 DIRS = 8;
constexpr u64 MULTI = 16;
constexpr u64 OPEN = 32;

constexpr u64 RESPONSE_OK = 1;
constexpr u64 RESPONSE_CANCEL = 0;

static u64 WAITING = 0;   // the panel waiting for its answer (retained)

bool has(u64 p, u64 f) { return (base.load64(p + F_FLAGS) & f) != 0; }
void set_flag(u64 p, u64 f, u8 on) {
    u64 v = base.load64(p + F_FLAGS);
    base.store64(p + F_FLAGS, on != 0 ? v | f : v & ~f);
}
void swap(u64 o, u64 off, u64 v, bool copy) {
    u64 old = base.load64(o + off);
    u64 n = 0;
    if (v != 0) n = copy ? msg.send0(v, msg.get(msg.COPY)) : fbase.retain(v);
    base.store64(o + off, n);
    if (old != 0) fbase.release(old);
}
u64 str_of(str s) { return fbase.ar(string.from_str(s)); }
u64 file_url(u64 path) { return msg.send1(fbase.cls(fbase.NSURL), sel("fileURLWithPath:"), path); }
u64 path_of(u64 url) { return url != 0 ? msg.send0(url, sel("path")) : 0; }

u64 make(u64 c, bool open) {
    u64 p = nsobject.create(c, 0);
    p = window.quasar_NSWindow_initWithContentRect(p, 0, geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{480.0, 320.0}},
                                                   window.TITLED | window.CLOSABLE | window.RESIZABLE, 2, 0);
    base.store64(p + F_FLAGS, open ? OPEN | FILES : CREATE_DIRS | FILES);
    u64 home = msg.send0(fbase.cls(fbase.NSFILEMANAGER), sel("defaultManager"));
    swap(p, F_DIR, msg.send0(home, sel("homeDirectoryForCurrentUser")), false);
    swap(p, F_NAME, str_of(""), true);
    swap(p, F_PROMPT, str_of(open ? "Open" : "Save"), true);
    swap(p, F_MESSAGE, str_of(""), true);
    swap(p, F_URLS, msg.send0(fbase.cls(fbase.NSARRAY), sel("array")), false);
    return fbase.ar(p);
}
public extern "C" u64 quasar_NSSavePanel_savePanel(u64 c, u64 cmd) { return make(c, false); }
public extern "C" u64 quasar_NSOpenPanel_openPanel(u64 c, u64 cmd) { return make(c, true); }
public extern "C" void quasar_NSSavePanel_dealloc(u64 p, u64 cmd) {
    u64[6] offs = {F_DIR, F_NAME, F_URLS, F_PROMPT, F_MESSAGE, F_TYPES};
    for (usize i = 0; i < 6; i++) swap(p, offs[i], 0, false);
    if (base.load64(p + F_HANDLER) != 0) blocks.quasar_Block_release(base.load64(p + F_HANDLER));
    window.quasar_NSWindow_dealloc(p, cmd);
}

// Properties.
public extern "C" u64 quasar_NSSavePanel_directoryURL(u64 p, u64 cmd) { return base.load64(p + F_DIR); }
public extern "C" void quasar_NSSavePanel_setDirectoryURL(u64 p, u64 cmd, u64 u) { if (u != 0) swap(p, F_DIR, u, false); }
public extern "C" u64 quasar_NSSavePanel_name(u64 p, u64 cmd) { return base.load64(p + F_NAME); }
public extern "C" void quasar_NSSavePanel_setName(u64 p, u64 cmd, u64 s) { swap(p, F_NAME, s != 0 ? s : str_of(""), true); }
public extern "C" u64 quasar_NSSavePanel_prompt(u64 p, u64 cmd) { return base.load64(p + F_PROMPT); }
public extern "C" void quasar_NSSavePanel_setPrompt(u64 p, u64 cmd, u64 s) { swap(p, F_PROMPT, s != 0 ? s : str_of(""), true); }
public extern "C" u64 quasar_NSSavePanel_message(u64 p, u64 cmd) { return base.load64(p + F_MESSAGE); }
public extern "C" void quasar_NSSavePanel_setMessage(u64 p, u64 cmd, u64 s) { swap(p, F_MESSAGE, s != 0 ? s : str_of(""), true); }
public extern "C" u64 quasar_NSSavePanel_types(u64 p, u64 cmd) { return base.load64(p + F_TYPES); }
public extern "C" void quasar_NSSavePanel_setTypes(u64 p, u64 cmd, u64 a) {
    swap(p, F_TYPES, a != 0 && msg.send0(a, msg.get(msg.COUNT)) > 0 ? a : 0, true);
}
public extern "C" u8 quasar_NSSavePanel_canCreate(u64 p, u64 cmd) { return has(p, CREATE_DIRS) ? 1 : 0; }
public extern "C" void quasar_NSSavePanel_setCanCreate(u64 p, u64 cmd, u8 b) { set_flag(p, CREATE_DIRS, b); }
public extern "C" u8 quasar_NSSavePanel_showsHidden(u64 p, u64 cmd) { return has(p, HIDDEN) ? 1 : 0; }
public extern "C" void quasar_NSSavePanel_setShowsHidden(u64 p, u64 cmd, u8 b) { set_flag(p, HIDDEN, b); }
public extern "C" u8 quasar_NSOpenPanel_canFiles(u64 p, u64 cmd) { return has(p, FILES) ? 1 : 0; }
public extern "C" void quasar_NSOpenPanel_setCanFiles(u64 p, u64 cmd, u8 b) { set_flag(p, FILES, b); }
public extern "C" u8 quasar_NSOpenPanel_canDirs(u64 p, u64 cmd) { return has(p, DIRS) ? 1 : 0; }
public extern "C" void quasar_NSOpenPanel_setCanDirs(u64 p, u64 cmd, u8 b) { set_flag(p, DIRS, b); }
public extern "C" u8 quasar_NSOpenPanel_multi(u64 p, u64 cmd) { return has(p, MULTI) ? 1 : 0; }
public extern "C" void quasar_NSOpenPanel_setMulti(u64 p, u64 cmd, u8 b) { set_flag(p, MULTI, b); }
public extern "C" u64 quasar_NSOpenPanel_URLs(u64 p, u64 cmd) { return base.load64(p + F_URLS); }
public extern "C" u64 quasar_NSSavePanel_URL(u64 p, u64 cmd) {
    u64 a = base.load64(p + F_URLS);
    return a != 0 && msg.send0(a, msg.get(msg.COUNT)) > 0 ? msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), 0) : 0;
}

// ---- the answer -----------------------------------------------------------------------------

// Records the answer for the waiting panel (paths: NSStrings; nil or
// none: cancelled). From the script, and from GTK's dispatch.
void answer(u64 paths) {
    u64 p = 0;
    unsafe { p = WAITING; }
    if (p == 0 || base.load64(p + F_STATE) != 1) return;
    u64 n = paths != 0 ? msg.send0(paths, msg.get(msg.COUNT)) : 0;
    if (n > 0) {
        u64 urls = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
        for (u64 i = 0; i < n; i++) {
            u64 x = msg.send1(urls, msg.get(msg.ADD_OBJECT), file_url(msg.send1(paths, msg.get(msg.OBJECT_AT_INDEX), i)));
        }
        swap(p, F_URLS, urls, false);
        u64 first = msg.send1(urls, msg.get(msg.OBJECT_AT_INDEX), 0);
        swap(p, F_DIR, msg.send0(first, sel("URLByDeletingLastPathComponent")), false);
        if (!has(p, OPEN)) swap(p, F_NAME, msg.send0(first, sel("lastPathComponent")), true);
        base.store64(p + F_RESPONSE, RESPONSE_OK);
    } else {
        base.store64(p + F_RESPONSE, RESPONSE_CANCEL);
    }
    base.store64(p + F_STATE, 2);
    if (base.load64(p + F_HANDLER) != 0) {
        gcd.quasar_dispatch_async_f(gcd.main_queue(), p, base.fn_addr(quasar_filepanel_finish));
    } else {
        modal.wake();
    }
}
// On the main queue: the handler of a panel begun with one.
public extern "C" void quasar_filepanel_finish(u64 p) {
    u64 h = base.load64(p + F_HANDLER);
    base.store64(p + F_HANDLER, 0);
    base.store64(p + F_STATE, 0);
    unsafe {
        if (WAITING == p) {
            WAITING = 0;
            fbase.release(p);   // the waiting reference
        }
    }
    if (h != 0) {
        u64 x = base.call2(base.load64(h + 16), h, base.load64(p + F_RESPONSE));
        blocks.quasar_Block_release(h);
    }
    fbase.release(p);
}
// GTK's answer (cocoa/gtkwin.nc).
public extern "C" void quasar_filepanel_gtk_done(u64 paths) { answer(paths); }

// The script's answer: 0, or why it is refused.
u64 refuse(str why) { return fbase.ar(string.from_str(why)); }
bool is_dir(u64 path, bool& exists) {
    u8 d = 0;
    u64 fm = msg.send0(fbase.cls(fbase.NSFILEMANAGER), sel("defaultManager"));
    *exists = (msg.send2(fm, sel("fileExistsAtPath:isDirectory:"), path, u64(addr(&d))) & 0xff) != 0;
    return d != 0;
}
public extern "C" u64 quasar_filepanel_script(u64 choose, u64 paths) {
    u64 p = 0;
    unsafe { p = WAITING; }
    if (p == 0 || base.load64(p + F_STATE) != 1) return refuse("no file panel is waiting");
    if (choose == 0) {
        answer(0);
        return 0;
    }
    u64 n = msg.send0(paths, msg.get(msg.COUNT));
    u64 base_dir = path_of(base.load64(p + F_DIR));
    u64 full = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    for (u64 i = 0; i < n; i++) {
        u64 s = msg.send1(paths, msg.get(msg.OBJECT_AT_INDEX), i);
        if (!msg.send0_bool(s, sel("isAbsolutePath"))) s = msg.send1(base_dir, sel("stringByAppendingPathComponent:"), s);
        u64 x = msg.send1(full, msg.get(msg.ADD_OBJECT), msg.send0(s, sel("stringByStandardizingPath")));
    }
    if (has(p, OPEN)) {
        if (n > 1 && !has(p, MULTI)) return refuse("choose: more than one path, and the panel does not allow multiple selection");
        for (u64 i = 0; i < n; i++) {
            u64 s = msg.send1(full, msg.get(msg.OBJECT_AT_INDEX), i);
            bool exists = false;
            bool dir = is_dir(s, &mut exists);
            if (!exists) return refuse("choose: a path does not exist");
            if (dir && !has(p, DIRS)) return refuse("choose: a directory, and the panel cannot choose directories");
            if (!dir && !has(p, FILES)) return refuse("choose: a file, and the panel cannot choose files");
        }
    } else {
        if (n != 1) return refuse("choose: a save panel takes one path");
        u64 s = msg.send1(full, msg.get(msg.OBJECT_AT_INDEX), 0);
        bool exists = false;
        bool dir = is_dir(msg.send0(s, sel("stringByDeletingLastPathComponent")), &mut exists);
        if (!exists || !dir) return refuse("choose: the directory to save in does not exist");
        bool exists2 = false;
        if (is_dir(s, &mut exists2)) return refuse("choose: a directory, not a file name to save as");
        u64 types = base.load64(p + F_TYPES);
        if (types != 0) {
            u64 ext = msg.send0(s, sel("pathExtension"));
            if (!msg.send1_bool(types, sel("containsObject:"), ext)) {
                s = msg.send1(s, sel("stringByAppendingPathExtension:"), msg.send1(types, msg.get(msg.OBJECT_AT_INDEX), 0));
                u64 x = msg.send2(full, sel("replaceObjectAtIndex:withObject:"), 0, s);
            }
        }
    }
    answer(full);
    return 0;
}

// ---- showing --------------------------------------------------------------------------------

// Starts waiting: the window system's dialog, or the script. False when
// nothing can answer (the panel is then cancelled).
bool start(u64 p, u64 parent) {
    unsafe {
        if (WAITING != 0) {
            fbase.raise(fbase.INTERNAL_INCONSISTENCY, "NSSavePanel: another file panel is waiting for its answer");
            return false;
        }
        WAITING = fbase.retain(p);
    }
    base.store64(p + F_STATE, 1);
    base.store64(p + F_PARENT, parent);
    if (gtkwin.connected()) {
        u64 kind = 4;
        if (has(p, OPEN)) {
            bool dirs_only = has(p, DIRS) && !has(p, FILES);
            kind = dirs_only ? 2 : 0;
            if (has(p, MULTI)) kind = kind + 1;
        }
        u64 title = msg.send0(p, sel("title"));
        if (gtkwin.file_dialog(kind, title, base.load64(p + F_PROMPT), path_of(base.load64(p + F_DIR)), base.load64(p + F_NAME),
                               has(p, OPEN) ? 0 : base.load64(p + F_TYPES), parent, base.fn_addr(quasar_filepanel_gtk_done))) return true;
    } else if (application.script_active()) {
        return true;
    } else {
        log.warn("NSSavePanel: there is no file dialog (the offscreen backend) and no script to answer; the panel is cancelled");
    }
    base.store64(p + F_STATE, 1);
    answer(0);
    return false;
}
bool is_input(u64 t) {
    return t == event.LEFT_DOWN || t == event.RIGHT_DOWN || t == event.OTHER_DOWN || t == event.KEY_DOWN || t == event.SCROLL;
}
public extern "C" i64 quasar_NSSavePanel_runModal(u64 p, u64 cmd) {
    fbase.retain(p);
    bool waiting = start(p, 0);
    u64 a = application.shared();
    u64 any = 0xffffffffffffffff;
    u64 future = fbase.retain(msg.send0(fbase.cls(fbase.NSDATE), sel("distantFuture")));
    u64 s_next = sel("nextEventMatchingMask:untilDate:inMode:dequeue:");
    while (waiting && base.load64(p + F_STATE) == 1) {
        u64 pool = arc.quasar_objc_autoreleasePoolPush();
        u64 e = application.quasar_NSApplication_nextEvent(a, s_next, any, future, application.modal_mode(), 1);
        if (e != 0 && !is_input(event.type_of(e))) {
            u64 x = msg.send1(a, sel("sendEvent:"), e);
        }
        application.update_windows();
        arc.quasar_objc_autoreleasePoolPop(pool);
    }
    fbase.release(future);
    base.store64(p + F_STATE, 0);
    unsafe {
        if (WAITING == p) {
            WAITING = 0;
            fbase.release(p);
        }
    }
    i64 r = bitcast::<i64>(base.load64(p + F_RESPONSE));
    fbase.release(p);
    return r;
}
void begin(u64 p, u64 parent, u64 handler) {
    if (handler == 0) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSSavePanel beginWithCompletionHandler:]: nil handler");
        return;
    }
    if (base.load64(p + F_HANDLER) != 0) blocks.quasar_Block_release(base.load64(p + F_HANDLER));
    base.store64(p + F_HANDLER, blocks.quasar_Block_copy(handler));
    fbase.retain(p);   // until the handler is called
    bool waiting = start(p, parent);
}
public extern "C" void quasar_NSSavePanel_beginSheet(u64 p, u64 cmd, u64 w, u64 handler) {
    if (w == 0 || !window.is_window(w)) {
        fbase.raise(fbase.INVALID_ARGUMENT, "-[NSSavePanel beginSheetModalForWindow:completionHandler:]: the window is nil or not a window");
        return;
    }
    begin(p, w, handler);
}
public extern "C" void quasar_NSSavePanel_begin(u64 p, u64 cmd, u64 handler) { begin(p, 0, handler); }

// ---- exported symbols -----------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSSavePanel";
        case 1: return "_OBJC_METACLASS_$_NSSavePanel";
        case 2: return "_OBJC_CLASS_$_NSOpenPanel";
        case 3: return "_OBJC_METACLASS_$_NSOpenPanel";
        default: return "";
    }
}
public u64 address(u32 i) {
    unsafe {
        if (i >= COUNT) return 0;
        u64 c = CLS[usize(i / 2)];
        if (c == 0) return 0;
        return i % 2 == 0 ? c : classes.isa(c);
    }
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
    u64 sp = fbase.define("NSSavePanel", modal.panel_class(), 0, FP_SIZE);
    u64 op = fbase.define("NSOpenPanel", sp, 0, FP_SIZE);
    unsafe {
        CLS[0] = sp;
        CLS[1] = op;
    }
    fbase.cm(sp, "savePanel", "@16@0:8", base.fn_addr(quasar_NSSavePanel_savePanel));
    fbase.cm(op, "openPanel", "@16@0:8", base.fn_addr(quasar_NSOpenPanel_openPanel));
    fbase.im(sp, "dealloc", "v16@0:8", base.fn_addr(quasar_NSSavePanel_dealloc));
    getset(sp, "directoryURL", "setDirectoryURL:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSavePanel_directoryURL), base.fn_addr(quasar_NSSavePanel_setDirectoryURL));
    getset(sp, "nameFieldStringValue", "setNameFieldStringValue:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSavePanel_name), base.fn_addr(quasar_NSSavePanel_setName));
    getset(sp, "prompt", "setPrompt:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSavePanel_prompt), base.fn_addr(quasar_NSSavePanel_setPrompt));
    getset(sp, "message", "setMessage:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSavePanel_message), base.fn_addr(quasar_NSSavePanel_setMessage));
    getset(sp, "allowedFileTypes", "setAllowedFileTypes:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSSavePanel_types), base.fn_addr(quasar_NSSavePanel_setTypes));
    getset(sp, "canCreateDirectories", "setCanCreateDirectories:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSavePanel_canCreate), base.fn_addr(quasar_NSSavePanel_setCanCreate));
    getset(sp, "showsHiddenFiles", "setShowsHiddenFiles:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSSavePanel_showsHidden), base.fn_addr(quasar_NSSavePanel_setShowsHidden));
    fbase.im(sp, "URL", "@16@0:8", base.fn_addr(quasar_NSSavePanel_URL));
    fbase.im(sp, "runModal", "q16@0:8", base.fn_addr(quasar_NSSavePanel_runModal));
    fbase.im(sp, "beginSheetModalForWindow:completionHandler:", "v32@0:8@16@?24", base.fn_addr(quasar_NSSavePanel_beginSheet));
    fbase.im(sp, "beginWithCompletionHandler:", "v24@0:8@?16", base.fn_addr(quasar_NSSavePanel_begin));
    getset(op, "canChooseFiles", "setCanChooseFiles:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSOpenPanel_canFiles), base.fn_addr(quasar_NSOpenPanel_setCanFiles));
    getset(op, "canChooseDirectories", "setCanChooseDirectories:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSOpenPanel_canDirs), base.fn_addr(quasar_NSOpenPanel_setCanDirs));
    getset(op, "allowsMultipleSelection", "setAllowsMultipleSelection:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSOpenPanel_multi), base.fn_addr(quasar_NSOpenPanel_setMulti));
    fbase.im(op, "URLs", "@16@0:8", base.fn_addr(quasar_NSOpenPanel_URLs));
    application.set_panel_hook(base.fn_addr(quasar_filepanel_script));
}
