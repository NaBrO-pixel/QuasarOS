// emulator.cocoa.document: NSDocument and NSDocumentController
// (docs/FRAMEWORKS.md §7i, docs/APPKIT.md A8), from AppKit's
// documentation.
//
// The document types come from the main bundle's Info.plist
// (CFBundleDocumentTypes: CFBundleTypeName, CFBundleTypeExtensions,
// CFBundleTypeRole, NSDocumentClass); a subclass of NSDocumentController
// may answer them itself. The first NSDocumentController made is the
// shared one; a document-based application (one whose Info.plist names a
// document class) gets it made at launch, and after
// applicationDidFinishLaunching: an untitled document unless the
// delegate's applicationShouldOpenUntitledFile: says NO (or its
// applicationOpenUntitledFile: opens one itself).
//
// A document reads and writes through readFromURL:ofType:error: and
// writeToURL:ofType:error:, which by default go through
// readFromData:ofType:error: and dataOfType:error: (a subclass overrides
// one pair; the defaults of the data methods raise
// NSInternalInconsistencyException). The change count: NSChangeDone and
// NSChangeRedone add one, NSChangeUndone takes one, NSChangeCleared
// clears it; the document is edited while it is not zero. Its undo
// manager (made on first use unless hasUndoManager is NO) reports the
// groups it closes, undoes and redoes as those changes. The window
// controllers show the edited state (setDocumentEdited:) and the
// display name: the file's name, or "Untitled", "Untitled 2", ... for
// documents without a file (numbered in the order they are first named).
//
// saveDocument: saves to the file, or runs the save panel when there is
// none (saveDocumentAs: always, saveDocumentTo: saves a copy and keeps the
// document's file): as a sheet of the document's window, else modally;
// the name is the display name and the extensions those of the type.
// revertDocumentToSaved: asks with an alert ("Revert", "Cancel") and
// reads the file again. Closing a document's last window (or a window of
// a controller that shouldCloseDocument) while the document is edited
// asks with a sheet: "Save" (saves, through the save panel when there is
// no file, and closes if that succeeded), "Cancel" (stays open), "Don't
// Save" (closes). canCloseDocumentWithDelegate:shouldCloseSelector:
// contextInfo: asks the same and answers through the selector. Errors
// are shown with an alert run modally (NSAlert alertWithError:).
//
// The action methods are found along the responder chain: a window's
// controller's document after the window's delegate, the shared
// document controller after NSApp's delegate (cocoa/application.nc).
//
// Not done: autosaving and versions, file coordination and presenters,
// the recent documents list, printing, NSFileWrapper,
// fileModificationDate, the selector forms of saving and running panels,
// closeAllDocuments and reviewing unsaved documents at termination,
// duplicating, moving, renaming, locking, UTIs (LSItemContentTypes)
// and the document's own readableTypes.
@mode(controlled) module emulator.cocoa.document;
import emulator.cocoa.alert;
import emulator.cocoa.application;
import emulator.cocoa.controller;
import emulator.cocoa.msg;
import emulator.cocoa.window;
import emulator.core.log;
import emulator.graphics.cairo;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.error;
import emulator.libraries.cf.string;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

static u64[2] CLS = {};   // NSDocument, NSDocumentController
u64 sel(str s) { return fbase.sel(s); }
u64 str_of(str s) { return fbase.ar(string.from_str(s)); }

public constexpr u64 CHANGE_DONE = 0;
public constexpr u64 CHANGE_UNDONE = 1;
public constexpr u64 CHANGE_CLEARED = 2;
public constexpr u64 CHANGE_REDONE = 5;
public constexpr u64 CHANGE_DISCARDABLE = 256;
public constexpr u64 SAVE = 0;
public constexpr u64 SAVE_AS = 1;
public constexpr u64 SAVE_TO = 2;

// NSDocument's fields.
constexpr u64 D_URL = 8;           // NSURL (copied)
constexpr u64 D_TYPE = 16;         // NSString (copied)
constexpr u64 D_CHANGES = 24;      // the change count (i64)
constexpr u64 D_UNDO = 32;         // the undo manager (retained)
constexpr u64 D_CONTROLLERS = 40;  // NSMutableArray of window controllers
constexpr u64 D_UNTITLED = 48;     // the untitled number, once named
constexpr u64 D_NO_UNDO = 56;      // 1: hasUndoManager is NO
constexpr u64 D_NAME = 64;         // setDisplayName: (copied)
constexpr u64 D_CLOSING = 72;      // 1 while close runs
constexpr u64 D_ASKING = 80;       // 1 while a close or save question is up
constexpr u32 D_SIZE = 88;

static u64 UNTITLED = 0;   // the last untitled number given

void swap(u64 o, u64 off, u64 v, bool copy) {
    u64 old = base.load64(o + off);
    u64 n = 0;
    if (v != 0) n = copy ? msg.send0(v, msg.get(msg.COPY)) : fbase.retain(v);
    base.store64(o + off, n);
    if (old != 0) fbase.release(old);
}
u64 count(u64 a) { return a != 0 ? msg.send0(a, msg.get(msg.COUNT)) : 0; }
u64 at(u64 a, u64 i) { return msg.send1(a, msg.get(msg.OBJECT_AT_INDEX), i); }
u64 copy_array(u64 a) { return msg.send1(fbase.cls(fbase.NSARRAY), msg.get(msg.ARRAY_WITH_ARRAY), a); }

// An NSCocoaErrorDomain error (autoreleased) with the description.
constexpr i64 E_READ_UNKNOWN = 256;
constexpr i64 E_WRITE_UNKNOWN = 512;
u64 cocoa_error(i64 code, str description) {
    u64 info = msg.send2(fbase.cls(fbase.NSDICTIONARY), sel("dictionaryWithObject:forKey:"), str_of(description), str_of("NSLocalizedDescription"));
    return msg.send3(fbase.cls(fbase.NSERROR), sel("errorWithDomain:code:userInfo:"), error.constant(error.DOMAIN_COCOA), bitcast::<u64>(code), info);
}
void put_error(u64 out, u64 e) {
    if (out != 0) base.store64(out, e);
}
void present(u64 e) {
    if (e == 0) e = cocoa_error(E_WRITE_UNKNOWN, "The operation could not be completed.");
    u64 a = msg.send1(alert.alert_class(), sel("alertWithError:"), e);
    u64 r = msg.send0(a, sel("runModal"));
}

// ---- NSDocument -----------------------------------------------------------------------------

public extern "C" u64 quasar_NSDocument_init(u64 d, u64 cmd) {
    base.store64(d + D_CONTROLLERS, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    return d;
}
public extern "C" u64 quasar_NSDocument_initWithType(u64 d, u64 cmd, u64 type, u64 err) {
    d = msg.send0(d, msg.get(msg.INIT));
    if (d != 0) u64 x = msg.send1(d, sel("setFileType:"), type);
    return d;
}
public extern "C" u64 quasar_NSDocument_initWithContentsOfURL(u64 d, u64 cmd, u64 url, u64 type, u64 err) {
    d = msg.send0(d, msg.get(msg.INIT));
    if (d == 0) return 0;
    u64 e = 0;
    u8 ok = u8(msg.send3(d, sel("readFromURL:ofType:error:"), url, type, u64(addr(&e))) & 0xff);
    if (ok == 0) {
        put_error(err, e != 0 ? e : cocoa_error(E_READ_UNKNOWN, "The document could not be opened."));
        fbase.release(d);
        return 0;
    }
    u64 x = msg.send1(d, sel("setFileURL:"), url);
    x = msg.send1(d, sel("setFileType:"), type);
    return d;
}
public extern "C" void quasar_NSDocument_dealloc(u64 d, u64 cmd) {
    quasar_NSDocument_setUndoManager(d, 0, 0);
    swap(d, D_URL, 0, false);
    swap(d, D_TYPE, 0, false);
    swap(d, D_NAME, 0, false);
    swap(d, D_CONTROLLERS, 0, false);
    nsobject.dispose(d);
}

void sync_controllers(u64 d) {
    u64 cs = base.load64(d + D_CONTROLLERS);
    for (u64 i = 0; i < count(cs); i++) {
        u64 x = msg.send0(at(cs, i), sel("synchronizeWindowTitleWithDocumentName"));
    }
}
public extern "C" u64 quasar_NSDocument_fileURL(u64 d, u64 cmd) { return base.load64(d + D_URL); }
public extern "C" void quasar_NSDocument_setFileURL(u64 d, u64 cmd, u64 u) {
    swap(d, D_URL, u, true);
    sync_controllers(d);
}
public extern "C" u64 quasar_NSDocument_fileType(u64 d, u64 cmd) { return base.load64(d + D_TYPE); }
public extern "C" void quasar_NSDocument_setFileType(u64 d, u64 cmd, u64 t) { swap(d, D_TYPE, t, true); }
public extern "C" u64 quasar_NSDocument_displayName(u64 d, u64 cmd) {
    u64 n = base.load64(d + D_NAME);
    if (n != 0) return n;
    u64 u = base.load64(d + D_URL);
    if (u != 0) return msg.send0(u, sel("lastPathComponent"));
    u64 k = base.load64(d + D_UNTITLED);
    if (k == 0) {
        unsafe {
            UNTITLED = UNTITLED + 1;
            k = UNTITLED;
        }
        base.store64(d + D_UNTITLED, k);
    }
    if (k == 1) return str_of("Untitled");
    return untitled_n(k);
}
u64 untitled_n(u64 k) {
    u64 s = string.from_str("Untitled ");
    u64 m = msg.send0(s, sel("mutableCopy"));
    fbase.release(s);
    u64 num = msg.send0(msg.send1(fbase.cls(fbase.NSNUMBER), sel("numberWithUnsignedLongLong:"), k), sel("stringValue"));
    u64 x = msg.send1(m, sel("appendString:"), num);
    return fbase.ar(m);
}
public extern "C" void quasar_NSDocument_setDisplayName(u64 d, u64 cmd, u64 n) {
    swap(d, D_NAME, n, true);
    sync_controllers(d);
}

// The change count.
public extern "C" u8 quasar_NSDocument_isDocumentEdited(u64 d, u64 cmd) { return base.load64(d + D_CHANGES) != 0 ? 1 : 0; }
public extern "C" void quasar_NSDocument_updateChangeCount(u64 d, u64 cmd, u64 change) {
    i64 n = bitcast::<i64>(base.load64(d + D_CHANGES));
    u64 c = change & ~CHANGE_DISCARDABLE;
    if (c == CHANGE_DONE || c == CHANGE_REDONE) n = n + 1;
    else if (c == CHANGE_UNDONE) n = n - 1;
    else if (c == CHANGE_CLEARED) n = 0;
    else return;
    bool was = base.load64(d + D_CHANGES) != 0;
    base.store64(d + D_CHANGES, bitcast::<u64>(n));
    if (was != (n != 0)) {
        u64 cs = base.load64(d + D_CONTROLLERS);
        for (u64 i = 0; i < count(cs); i++) {
            u64 x = msg.send1(at(cs, i), sel("setDocumentEdited:"), n != 0 ? 1 : 0);
        }
    }
}

// The undo manager.
u64 center() { return msg.send0(fbase.cls(fbase.NSNOTIFICATIONCENTER), sel("defaultCenter")); }
public extern "C" u64 quasar_NSDocument_undoManager(u64 d, u64 cmd) {
    if (base.load64(d + D_UNDO) == 0 && base.load64(d + D_NO_UNDO) == 0) {
        u64 u = msg.send0(msg.send0(fbase.cls(fbase.NSUNDOMANAGER), msg.get(msg.ALLOC)), msg.get(msg.INIT));
        quasar_NSDocument_setUndoManager(d, 0, u);
        fbase.release(u);
    }
    return base.load64(d + D_UNDO);
}
public extern "C" void quasar_NSDocument_setUndoManager(u64 d, u64 cmd, u64 u) {
    u64 old = base.load64(d + D_UNDO);
    if (old == u) return;
    u64 c = center();
    if (old != 0) u64 x = msg.send3(c, sel("removeObserver:name:object:"), d, 0, old);
    swap(d, D_UNDO, u, false);
    if (u != 0) {
        observe(d, u, "_quasarUndoDone:", "NSUndoManagerDidCloseUndoGroupNotification");
        observe(d, u, "_quasarUndoUndone:", "NSUndoManagerDidUndoChangeNotification");
        observe(d, u, "_quasarUndoRedone:", "NSUndoManagerDidRedoChangeNotification");
    }
}
void observe(u64 d, u64 u, str s, str name) {
    u64 c = center();
    u64 a = sel("addObserver:selector:name:object:");
    u64 x = cairo.call(msg.imp(c, a), c, a, d, sel(s), str_of(name), u, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
}
// A group closed at the top level is a change done (nested groups close
// inside it).
public extern "C" void quasar_NSDocument_undoDone(u64 d, u64 cmd, u64 note) {
    u64 u = base.load64(d + D_UNDO);
    if (u != 0 && msg.send0(u, sel("groupingLevel")) != 0) return;
    if (u != 0 && (msg.send0_bool(u, sel("isUndoing")) || msg.send0_bool(u, sel("isRedoing")))) return;
    quasar_NSDocument_updateChangeCount(d, 0, CHANGE_DONE);
}
public extern "C" void quasar_NSDocument_undoUndone(u64 d, u64 cmd, u64 note) { quasar_NSDocument_updateChangeCount(d, 0, CHANGE_UNDONE); }
public extern "C" void quasar_NSDocument_undoRedone(u64 d, u64 cmd, u64 note) { quasar_NSDocument_updateChangeCount(d, 0, CHANGE_REDONE); }
public extern "C" u8 quasar_NSDocument_hasUndoManager(u64 d, u64 cmd) { return base.load64(d + D_NO_UNDO) == 0 ? 1 : 0; }
public extern "C" void quasar_NSDocument_setHasUndoManager(u64 d, u64 cmd, u8 b) {
    base.store64(d + D_NO_UNDO, b != 0 ? 0 : 1);
    if (b == 0) quasar_NSDocument_setUndoManager(d, 0, 0);
}

// Window controllers.
public extern "C" u64 quasar_NSDocument_windowControllers(u64 d, u64 cmd) { return copy_array(base.load64(d + D_CONTROLLERS)); }
public extern "C" void quasar_NSDocument_addWindowController(u64 d, u64 cmd, u64 wc) {
    if (wc == 0) return;
    u64 cs = base.load64(d + D_CONTROLLERS);
    if (msg.send1_bool(cs, sel("containsObject:"), wc)) return;
    u64 other = msg.send0(wc, sel("document"));
    if (other != 0 && other != d) u64 y = msg.send1(other, sel("removeWindowController:"), wc);
    u64 x = msg.send1(cs, msg.get(msg.ADD_OBJECT), wc);
    x = msg.send1(wc, sel("setDocument:"), d);
}
public extern "C" void quasar_NSDocument_removeWindowController(u64 d, u64 cmd, u64 wc) {
    u64 cs = base.load64(d + D_CONTROLLERS);
    if (wc == 0 || !msg.send1_bool(cs, sel("containsObject:"), wc)) return;
    fbase.retain(wc);
    u64 x = msg.send1(cs, msg.get(msg.REMOVE_OBJECT), wc);
    if (msg.send0(wc, sel("document")) == d) x = msg.send1(wc, sel("setDocument:"), 0);
    fbase.release(wc);
}
// With a windowNibName, one window controller for that nib, the document
// as the nib's owner (Apple's documentation of makeWindowControllers).
public extern "C" void quasar_NSDocument_makeWindowControllers(u64 d, u64 cmd) {
    u64 n = msg.send0(d, sel("windowNibName"));
    if (n == 0) return;
    u64 wc = msg.send2(msg.send0(controller.cls(1), sel("alloc")), sel("initWithWindowNibName:owner:"), n, d);
    u64 x = msg.send1(d, sel("addWindowController:"), wc);
    fbase.release(wc);
}
public extern "C" u64 quasar_NSDocument_windowNibName(u64 d, u64 cmd) { return 0; }
public extern "C" void quasar_NSDocument_showWindows(u64 d, u64 cmd) {
    u64 cs = copy_array(base.load64(d + D_CONTROLLERS));
    for (u64 i = 0; i < count(cs); i++) {
        u64 x = msg.send1(at(cs, i), sel("showWindow:"), d);
    }
}
public extern "C" u64 quasar_NSDocument_windowForSheet(u64 d, u64 cmd) {
    u64 cs = base.load64(d + D_CONTROLLERS);
    for (u64 i = 0; i < count(cs); i++) {
        u64 w = msg.send0(at(cs, i), sel("window"));
        if (w != 0 && msg.send0_bool(w, sel("isVisible"))) return w;
    }
    return 0;
}

// Reading and writing.
public extern "C" u8 quasar_NSDocument_readFromData(u64 d, u64 cmd, u64 data, u64 type, u64 err) {
    fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSDocument readFromData:ofType:error:] must be overridden (or readFromURL:ofType:error:)");
    return 0;
}
public extern "C" u64 quasar_NSDocument_dataOfType(u64 d, u64 cmd, u64 type, u64 err) {
    fbase.raise(fbase.INTERNAL_INCONSISTENCY, "-[NSDocument dataOfType:error:] must be overridden (or writeToURL:ofType:error:)");
    return 0;
}
public extern "C" u8 quasar_NSDocument_readFromURL(u64 d, u64 cmd, u64 url, u64 type, u64 err) {
    if (url == 0) {
        put_error(err, cocoa_error(E_READ_UNKNOWN, "There is no file to read."));
        return 0;
    }
    u64 data = msg.send3(fbase.cls(fbase.NSDATA), sel("dataWithContentsOfURL:options:error:"), url, 0, err);
    if (data == 0) return 0;
    return u8(msg.send3(d, sel("readFromData:ofType:error:"), data, type, err) & 0xff);
}
public extern "C" u8 quasar_NSDocument_writeToURL(u64 d, u64 cmd, u64 url, u64 type, u64 err) {
    u64 data = msg.send2(d, sel("dataOfType:error:"), type, err);
    if (data == 0) {
        if (err != 0 && base.load64(err) == 0) put_error(err, cocoa_error(E_WRITE_UNKNOWN, "The document could not be saved."));
        return 0;
    }
    return u8(msg.send3(data, sel("writeToURL:options:error:"), url, 1, err) & 0xff);   // NSDataWritingAtomic
}
public extern "C" u8 quasar_NSDocument_saveToURL(u64 d, u64 cmd, u64 url, u64 type, u64 op, u64 err) {
    if (url == 0) {
        put_error(err, cocoa_error(E_WRITE_UNKNOWN, "There is no file to save to."));
        return 0;
    }
    if ((msg.send3(d, sel("writeToURL:ofType:error:"), url, type, err) & 0xff) == 0) return 0;
    if (op == SAVE || op == SAVE_AS) {
        u64 x = msg.send1(d, sel("setFileType:"), type);
        x = msg.send1(d, sel("setFileURL:"), url);
        quasar_NSDocument_updateChangeCount(d, 0, CHANGE_CLEARED);
    }
    return 1;
}
public extern "C" void quasar_NSDocument_saveToURLHandler(u64 d, u64 cmd, u64 url, u64 type, u64 op, u64 handler) {
    u64 e = 0;
    u8 ok = quasar_NSDocument_saveToURL(d, 0, url, type, op, u64(addr(&e)));
    if (handler != 0) u64 x = base.call2(base.load64(handler + 16), handler, ok != 0 ? 0 : (e != 0 ? e : cocoa_error(E_WRITE_UNKNOWN, "The document could not be saved.")));
}
public extern "C" u8 quasar_NSDocument_revertToContentsOfURL(u64 d, u64 cmd, u64 url, u64 type, u64 err) {
    if ((msg.send3(d, sel("readFromURL:ofType:error:"), url, type, err) & 0xff) == 0) return 0;
    u64 u = base.load64(d + D_UNDO);
    if (u != 0) u64 x = msg.send0(u, sel("removeAllActions"));
    quasar_NSDocument_updateChangeCount(d, 0, CHANGE_CLEARED);
    return 1;
}
public extern "C" u8 quasar_NSDocument_prepareSavePanel(u64 d, u64 cmd, u64 panel) { return 1; }

// ---- asking: the save panel, the save-changes and revert questions ----------------------------
//
// A question's state: the document (retained), the panel or alert
// (retained), the operation, then what to do after: done(ctx, ok) with
// its context.
constexpr u64 Q_DOC = 0;
constexpr u64 Q_UI = 8;
constexpr u64 Q_OP = 16;
constexpr u64 Q_DONE = 24;
constexpr u64 Q_CTX = 32;
u64 question(u64 d, u64 ui, u64 op, u64 done, u64 ctx) {
    u64 q = base.mem_zalloc(40);
    base.store64(q + Q_DOC, fbase.retain(d));
    base.store64(q + Q_UI, ui != 0 ? fbase.retain(ui) : 0);
    base.store64(q + Q_OP, op);
    base.store64(q + Q_DONE, done);
    base.store64(q + Q_CTX, ctx);
    return q;
}
// Calls done and frees the question.
void answer_question(u64 q, bool ok) {
    u64 done = base.load64(q + Q_DONE);
    if (done != 0) u64 x = base.call2(done, base.load64(q + Q_CTX), ok ? 1 : 0);
    fbase.release(base.load64(q + Q_DOC));
    if (base.load64(q + Q_UI) != 0) fbase.release(base.load64(q + Q_UI));
    base.mem_free(q);
}
// Shows the panel or alert ui for q: a sheet of the document's window,
// else modally; then.
void ask(u64 q, u64 then) {
    u64 d = base.load64(q + Q_DOC);
    u64 ui = base.load64(q + Q_UI);
    u64 w = quasar_NSDocument_windowForSheet(d, 0);
    if (w != 0) {
        u64 b = blocks.native_block(then, q);
        u64 x = msg.send2(ui, sel("beginSheetModalForWindow:completionHandler:"), w, b);
        blocks.quasar_Block_release(b);
        return;
    }
    u64 r = msg.send0(ui, sel("runModal"));
    u64 b = blocks.native_block(then, q);
    u64 y = base.call2(then, b, r);
    blocks.quasar_Block_release(b);
}

// Saving: op SAVE with a file saves at once; otherwise the save panel.
void save_flow(u64 d, u64 op, u64 done, u64 ctx) {
    u64 url = base.load64(d + D_URL);
    if (op == SAVE && url != 0) {
        u64 e = 0;
        u8 ok = quasar_NSDocument_saveToURL(d, 0, url, base.load64(d + D_TYPE), SAVE, u64(addr(&e)));
        if (ok == 0) present(e);
        if (done != 0) u64 x = base.call2(done, ctx, u64(ok));
        return;
    }
    u64 p = msg.send0(classes.find_class("NSSavePanel"), sel("savePanel"));
    u64 name = url != 0 ? msg.send0(url, sel("lastPathComponent")) : quasar_NSDocument_displayName(d, 0);
    u64 x = msg.send1(p, sel("setNameFieldStringValue:"), name);
    if (url != 0) x = msg.send1(p, sel("setDirectoryURL:"), msg.send0(url, sel("URLByDeletingLastPathComponent")));
    u64 dc = quasar_NSDocumentController_shared(0, 0);
    u64 t = base.load64(d + D_TYPE);
    if (t != 0) {
        u64 exts = msg.send1(dc, sel("fileExtensionsFromType:"), t);
        if (count(exts) > 0) x = msg.send1(p, sel("setAllowedFileTypes:"), exts);
    }
    if ((msg.send1(d, sel("prepareSavePanel:"), p) & 0xff) == 0) {
        if (done != 0) u64 y = base.call2(done, ctx, 0);
        return;
    }
    ask(question(d, p, op == SAVE ? SAVE_AS : op, done, ctx), base.fn_addr(quasar_document_saved));
}
public extern "C" void quasar_document_saved(u64 b, i64 response) {
    u64 q = blocks.native_context(b);
    u64 d = base.load64(q + Q_DOC);
    bool ok = false;
    if (response == 1) {
        u64 url = msg.send0(base.load64(q + Q_UI), sel("URL"));
        u64 t = base.load64(d + D_TYPE);
        if (t == 0) t = msg.send2(quasar_NSDocumentController_shared(0, 0), sel("typeForContentsOfURL:error:"), url, 0);
        u64 e = 0;
        ok = quasar_NSDocument_saveToURL(d, 0, url, t, base.load64(q + Q_OP), u64(addr(&e))) != 0;
        if (!ok) present(e);
    }
    answer_question(q, ok);
}
public extern "C" void quasar_NSDocument_saveDocument(u64 d, u64 cmd, u64 sender) { save_flow(d, SAVE, 0, 0); }
public extern "C" void quasar_NSDocument_saveDocumentAs(u64 d, u64 cmd, u64 sender) { save_flow(d, SAVE_AS, 0, 0); }
public extern "C" void quasar_NSDocument_saveDocumentTo(u64 d, u64 cmd, u64 sender) { save_flow(d, SAVE_TO, 0, 0); }

u64 make_alert(u64 message, str info) {
    u64 a = fbase.ar(msg.send0(msg.send0(alert.alert_class(), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    u64 x = msg.send1(a, sel("setMessageText:"), message);
    x = msg.send1(a, sel("setInformativeText:"), str_of(info));
    return a;
}
// before, the display name, after.
u64 named(u64 d, str before, str after) {
    u64 m = msg.send0(str_of(before), sel("mutableCopy"));
    u64 x = msg.send1(m, sel("appendString:"), quasar_NSDocument_displayName(d, 0));
    x = msg.send1(m, sel("appendString:"), str_of(after));
    return fbase.ar(m);
}
void add_button(u64 a, str t) { u64 x = msg.send1(a, sel("addButtonWithTitle:"), str_of(t)); }

public extern "C" void quasar_NSDocument_revertDocumentToSaved(u64 d, u64 cmd, u64 sender) {
    if (base.load64(d + D_URL) == 0) {
        unsafe { quasar_NSBeep(); }
        return;
    }
    u64 a = make_alert(named(d, "Do you want to revert to the most recently saved version of the document \u{201c}", "\u{201d}?"), "Your current changes will be lost.");
    add_button(a, "Revert");
    add_button(a, "Cancel");
    ask(question(d, a, 0, 0, 0), base.fn_addr(quasar_document_revert_answer));
}
extern "C" { void quasar_NSBeep(); }
public extern "C" void quasar_document_revert_answer(u64 b, i64 response) {
    u64 q = blocks.native_context(b);
    u64 d = base.load64(q + Q_DOC);
    bool ok = false;
    if (response == alert.FIRST_BUTTON) {
        u64 e = 0;
        ok = (msg.send3(d, sel("revertToContentsOfURL:ofType:error:"), base.load64(d + D_URL), base.load64(d + D_TYPE), u64(addr(&e))) & 0xff) != 0;
        if (!ok) present(e);
    }
    answer_question(q, ok);
}

// Whether the document can close: asks when it is edited; done(ctx, ok).
void close_flow(u64 d, u64 done, u64 ctx) {
    if (base.load64(d + D_CHANGES) == 0) {
        u64 x = base.call2(done, ctx, 1);
        return;
    }
    if (base.load64(d + D_ASKING) != 0) {
        u64 x = base.call2(done, ctx, 0);
        return;
    }
    base.store64(d + D_ASKING, 1);
    u64 a = make_alert(named(d, "Do you want to save the changes made to the document \u{201c}", "\u{201d}?"), "Your changes will be lost if you don't save them.");
    add_button(a, "Save");
    add_button(a, "Cancel");
    add_button(a, "Don't Save");
    ask(question(d, a, 0, done, ctx), base.fn_addr(quasar_document_close_answer));
}
public extern "C" void quasar_document_close_answer(u64 b, i64 response) {
    u64 q = blocks.native_context(b);
    u64 d = base.load64(q + Q_DOC);
    base.store64(d + D_ASKING, 0);
    if (response == alert.FIRST_BUTTON) {
        // Save: the question's done goes on after the save.
        u64 q2 = question(d, 0, 0, base.load64(q + Q_DONE), base.load64(q + Q_CTX));
        base.store64(q + Q_DONE, 0);
        answer_question(q, false);
        save_flow(d, SAVE, base.fn_addr(quasar_document_close_saved), q2);
        return;
    }
    answer_question(q, response == alert.FIRST_BUTTON + 2);
}
public extern "C" void quasar_document_close_saved(u64 q2, u64 ok) { answer_question(q2, ok != 0); }

// canCloseDocumentWithDelegate:shouldCloseSelector:contextInfo:: the
// answer is sent as document:shouldClose:contextInfo:.
constexpr u64 S_DELEGATE = 0;
constexpr u64 S_SELECTOR = 8;
constexpr u64 S_INFO = 16;
constexpr u64 S_DOC = 24;
public extern "C" void quasar_NSDocument_canClose(u64 d, u64 cmd, u64 delegate, u64 s, u64 info) {
    u64 c = base.mem_zalloc(32);
    base.store64(c + S_DELEGATE, delegate != 0 ? fbase.retain(delegate) : 0);
    base.store64(c + S_SELECTOR, s);
    base.store64(c + S_INFO, info);
    base.store64(c + S_DOC, fbase.retain(d));
    close_flow(d, base.fn_addr(quasar_document_can_close_done), c);
}
public extern "C" void quasar_document_can_close_done(u64 c, u64 ok) {
    u64 delegate = base.load64(c + S_DELEGATE);
    u64 s = base.load64(c + S_SELECTOR);
    if (delegate != 0 && s != 0) u64 x = msg.send3(delegate, s, base.load64(c + S_DOC), ok != 0 ? 1 : 0, base.load64(c + S_INFO));
    if (delegate != 0) fbase.release(delegate);
    fbase.release(base.load64(c + S_DOC));
    base.mem_free(c);
}

public extern "C" void quasar_NSDocument_close(u64 d, u64 cmd) {
    if (base.load64(d + D_CLOSING) != 0) return;
    base.store64(d + D_CLOSING, 1);
    fbase.retain(d);
    u64 cs = copy_array(base.load64(d + D_CONTROLLERS));
    for (u64 i = 0; i < count(cs); i++) {
        u64 wc = at(cs, i);
        u64 x = msg.send0(wc, sel("close"));
        quasar_NSDocument_removeWindowController(d, 0, wc);
    }
    u64 dc = 0;
    unsafe { dc = SHARED; }
    if (dc != 0) u64 y = msg.send1(dc, sel("removeDocument:"), d);
    base.store64(d + D_CLOSING, 0);
    fbase.release(d);
}

// The window hooks (cocoa/window.nc).
u64 document_of(u64 w) {
    u64 wc = msg.send0(w, sel("windowController"));
    if (wc == 0 || !msg.responds(wc, sel("document"))) return 0;
    u64 d = msg.send0(wc, sel("document"));
    unsafe {
        if (d == 0 || CLS[0] == 0 || !fbase.kind_of(d, CLS[0])) return 0;
    }
    return d;
}
// Whether closing w closes its document: the document's last window, or
// a controller that shouldCloseDocument.
bool closes_document(u64 w, u64 d) {
    u64 wc = msg.send0(w, sel("windowController"));
    if (msg.send0_bool(wc, sel("shouldCloseDocument"))) return true;
    u64 cs = base.load64(d + D_CONTROLLERS);
    for (u64 i = 0; i < count(cs); i++) {
        u64 other = msg.send0(at(cs, i), sel("window"));
        if (other != 0 && other != w && msg.send0_bool(other, sel("isVisible"))) return false;
    }
    return true;
}
public extern "C" u64 quasar_document_window_closing(u64 w) {
    u64 d = document_of(w);
    if (d == 0 || base.load64(d + D_CLOSING) != 0 || !closes_document(w, d)) return 0;
    fbase.retain(w);
    close_flow(d, base.fn_addr(quasar_document_window_may_close), w);
    return 1;
}
public extern "C" void quasar_document_window_may_close(u64 w, u64 ok) {
    u64 d = document_of(w);
    if (ok != 0) {
        if (d != 0) quasar_NSDocument_close(d, 0);
        else window.quasar_NSWindow_close(w, 0);
    }
    fbase.release(w);
}
public extern "C" u64 quasar_document_window_closed(u64 w) {
    u64 d = document_of(w);
    if (d == 0 || base.load64(d + D_CLOSING) != 0) return 0;
    bool all = closes_document(w, d);
    u64 wc = msg.send0(w, sel("windowController"));
    fbase.retain(d);
    quasar_NSDocument_removeWindowController(d, 0, wc);
    if (all) quasar_NSDocument_close(d, 0);
    fbase.release(d);
    return 0;
}

// ---- NSDocumentController -------------------------------------------------------------------

constexpr u64 C_DOCS = 8;    // NSMutableArray
constexpr u32 C_SIZE = 16;
static u64 SHARED = 0;       // retained for good

public extern "C" u64 quasar_NSDocumentController_init(u64 c, u64 cmd) {
    base.store64(c + C_DOCS, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    unsafe {
        if (SHARED == 0) {
            SHARED = fbase.retain(c);
            application.set_documents(c);
        }
    }
    return c;
}
public extern "C" void quasar_NSDocumentController_dealloc(u64 c, u64 cmd) {
    swap(c, C_DOCS, 0, false);
    nsobject.dispose(c);
}
public extern "C" u64 quasar_NSDocumentController_shared(u64 cls, u64 cmd) {
    unsafe {
        if (SHARED != 0) return SHARED;
        u64 k = cls != 0 ? cls : CLS[1];
        u64 c = msg.send0(msg.send0(k, msg.get(msg.ALLOC)), msg.get(msg.INIT));
        if (c != 0) fbase.release(c);   // SHARED keeps the first one
        return SHARED;
    }
}
public extern "C" u64 quasar_NSDocumentController_documents(u64 c, u64 cmd) { return copy_array(base.load64(c + C_DOCS)); }
public extern "C" void quasar_NSDocumentController_addDocument(u64 c, u64 cmd, u64 d) {
    u64 ds = base.load64(c + C_DOCS);
    if (d != 0 && !msg.send1_bool(ds, sel("containsObject:"), d)) u64 x = msg.send1(ds, msg.get(msg.ADD_OBJECT), d);
}
public extern "C" void quasar_NSDocumentController_removeDocument(u64 c, u64 cmd, u64 d) {
    if (d != 0) u64 x = msg.send1(base.load64(c + C_DOCS), msg.get(msg.REMOVE_OBJECT), d);
}
public extern "C" u64 quasar_NSDocumentController_documentForWindow(u64 c, u64 cmd, u64 w) { return w != 0 ? document_of(w) : 0; }
public extern "C" u64 quasar_NSDocumentController_currentDocument(u64 c, u64 cmd) {
    u64 w = window.main_window();
    return w != 0 ? document_of(w) : 0;
}
public extern "C" u64 quasar_NSDocumentController_documentForURL(u64 c, u64 cmd, u64 url) {
    if (url == 0) return 0;
    u64 want = msg.send0(msg.send0(url, sel("URLByStandardizingPath")), sel("path"));
    u64 ds = base.load64(c + C_DOCS);
    for (u64 i = 0; i < count(ds); i++) {
        u64 u = msg.send0(at(ds, i), sel("fileURL"));
        if (u != 0 && msg.send1_bool(msg.send0(msg.send0(u, sel("URLByStandardizingPath")), sel("path")), sel("isEqualToString:"), want)) return at(ds, i);
    }
    return 0;
}
public extern "C" u8 quasar_NSDocumentController_hasEditedDocuments(u64 c, u64 cmd) {
    u64 ds = base.load64(c + C_DOCS);
    for (u64 i = 0; i < count(ds); i++) {
        if (msg.send0_bool(at(ds, i), sel("isDocumentEdited"))) return 1;
    }
    return 0;
}

// The types: the main bundle's CFBundleDocumentTypes.
u64 types() {
    u64 b = msg.send0(fbase.cls(fbase.NSBUNDLE), sel("mainBundle"));
    u64 t = msg.send1(b, sel("objectForInfoDictionaryKey:"), str_of("CFBundleDocumentTypes"));
    if (t == 0 || !msg.send1_bool(t, sel("isKindOfClass:"), fbase.cls(fbase.NSARRAY))) return 0;
    return t;
}
u64 field(u64 entry, str key) {
    if (!msg.send1_bool(entry, sel("isKindOfClass:"), fbase.cls(fbase.NSDICTIONARY))) return 0;
    return msg.send1(entry, sel("objectForKey:"), str_of(key));
}
u64 entry_for(u64 type) {
    u64 t = types();
    for (u64 i = 0; i < count(t); i++) {
        u64 n = field(at(t, i), "CFBundleTypeName");
        if (n != 0 && type != 0 && msg.send1_bool(n, sel("isEqualToString:"), type)) return at(t, i);
    }
    return 0;
}
public extern "C" u64 quasar_NSDocumentController_documentClassNames(u64 c, u64 cmd) {
    u64 r = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    u64 t = types();
    for (u64 i = 0; i < count(t); i++) {
        u64 n = field(at(t, i), "NSDocumentClass");
        if (n != 0 && !msg.send1_bool(r, sel("containsObject:"), n)) u64 x = msg.send1(r, msg.get(msg.ADD_OBJECT), n);
    }
    return r;
}
public extern "C" u64 quasar_NSDocumentController_defaultType(u64 c, u64 cmd) {
    u64 t = types();
    for (u64 i = 0; i < count(t); i++) {
        u64 role = field(at(t, i), "CFBundleTypeRole");
        u64 n = field(at(t, i), "CFBundleTypeName");
        if (n != 0 && (role == 0 || msg.send1_bool(role, sel("isEqualToString:"), str_of("Editor")))) return n;
    }
    return 0;
}
u64 class_named(u64 name) {
    if (name == 0) return 0;
    buf.Buf b = buf.make();
    string.utf8(name, &mut b);
    u64 k = classes.find_class(buf.view(&b));
    buf.release(&mut b);
    return k;
}
public extern "C" u64 quasar_NSDocumentController_documentClassForType(u64 c, u64 cmd, u64 type) {
    u64 e = entry_for(type);
    return e != 0 ? class_named(field(e, "NSDocumentClass")) : 0;
}
public extern "C" u64 quasar_NSDocumentController_displayNameForType(u64 c, u64 cmd, u64 type) { return type; }
public extern "C" u64 quasar_NSDocumentController_fileExtensionsFromType(u64 c, u64 cmd, u64 type) {
    u64 e = entry_for(type);
    u64 x = e != 0 ? field(e, "CFBundleTypeExtensions") : 0;
    return x != 0 ? x : msg.send0(fbase.cls(fbase.NSARRAY), sel("array"));
}
public extern "C" u64 quasar_NSDocumentController_typeForContentsOfURL(u64 c, u64 cmd, u64 url, u64 err) {
    u64 ext = url != 0 ? msg.send0(msg.send0(url, sel("pathExtension")), sel("lowercaseString")) : 0;
    u64 t = types();
    for (u64 i = 0; i < count(t) && ext != 0; i++) {
        u64 exts = field(at(t, i), "CFBundleTypeExtensions");
        for (u64 k = 0; k < count(exts); k++) {
            if (msg.send1_bool(msg.send0(at(exts, k), sel("lowercaseString")), sel("isEqualToString:"), ext)) return field(at(t, i), "CFBundleTypeName");
        }
    }
    put_error(err, cocoa_error(E_READ_UNKNOWN, "The document could not be opened: the application cannot open files of this kind."));
    return 0;
}
u64 no_class(u64 err) {
    put_error(err, cocoa_error(E_READ_UNKNOWN, "There is no document class for the type."));
    return 0;
}
public extern "C" u64 quasar_NSDocumentController_makeUntitled(u64 c, u64 cmd, u64 type, u64 err) {
    u64 k = msg.send1(c, sel("documentClassForType:"), type);
    if (k == 0) return no_class(err);
    return fbase.ar(msg.send2(msg.send0(k, msg.get(msg.ALLOC)), sel("initWithType:error:"), type, err));
}
public extern "C" u64 quasar_NSDocumentController_makeWithContents(u64 c, u64 cmd, u64 url, u64 type, u64 err) {
    u64 k = msg.send1(c, sel("documentClassForType:"), type);
    if (k == 0) return no_class(err);
    return fbase.ar(msg.send3(msg.send0(k, msg.get(msg.ALLOC)), sel("initWithContentsOfURL:ofType:error:"), url, type, err));
}
void display(u64 d) {
    u64 x = msg.send0(d, sel("makeWindowControllers"));
    x = msg.send0(d, sel("showWindows"));
}
public extern "C" u64 quasar_NSDocumentController_openUntitled(u64 c, u64 cmd, u8 show, u64 err) {
    u64 type = msg.send0(c, sel("defaultType"));
    if (type == 0) {
        put_error(err, cocoa_error(E_READ_UNKNOWN, "The application has no document type to make."));
        return 0;
    }
    u64 d = msg.send2(c, sel("makeUntitledDocumentOfType:error:"), type, err);
    if (d == 0) return 0;
    u64 x = msg.send1(c, sel("addDocument:"), d);
    if (show != 0) display(d);
    return d;
}
// Opens url: the document and whether it was open already, or 0 and the
// error at err.
u64 open_url(u64 c, u64 url, bool show, bool& already, u64 err) {
    u64 d = msg.send1(c, sel("documentForURL:"), url);
    if (d != 0) {
        *already = true;
        if (show) u64 x = msg.send0(d, sel("showWindows"));
        return d;
    }
    *already = false;
    u64 type = msg.send2(c, sel("typeForContentsOfURL:error:"), url, err);
    if (type == 0) return 0;
    d = msg.send3(c, sel("makeDocumentWithContentsOfURL:ofType:error:"), url, type, err);
    if (d == 0) return 0;
    u64 x = msg.send1(c, sel("addDocument:"), d);
    if (show) display(d);
    return d;
}
public extern "C" void quasar_NSDocumentController_openWithContents(u64 c, u64 cmd, u64 url, u8 show, u64 handler) {
    u64 e = 0;
    bool already = false;
    u64 d = open_url(c, url, show != 0, &mut already, u64(addr(&e)));
    if (d == 0 && e == 0) e = cocoa_error(E_READ_UNKNOWN, "The document could not be opened.");
    if (handler != 0) {
        u64 x = cairo.call(base.load64(handler + 16), handler, d, already ? 1 : 0, d == 0 ? e : 0, 0, 0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
    }
}
public extern "C" void quasar_NSDocumentController_newDocument(u64 c, u64 cmd, u64 sender) {
    u64 e = 0;
    if (quasar_NSDocumentController_openUntitledByMessage(c, u64(addr(&e))) == 0) present(e);
}
u64 quasar_NSDocumentController_openUntitledByMessage(u64 c, u64 err) {
    return msg.send2(c, sel("openUntitledDocumentAndDisplay:error:"), 1, err);
}
public extern "C" u64 quasar_NSDocumentController_URLsFromOpenPanel(u64 c, u64 cmd) {
    u64 p = msg.send0(classes.find_class("NSOpenPanel"), sel("openPanel"));
    u64 x = msg.send1(p, sel("setAllowsMultipleSelection:"), 1);
    if (msg.send0(p, sel("runModal")) != 1) return 0;
    return msg.send0(p, sel("URLs"));
}
public extern "C" void quasar_NSDocumentController_openDocument(u64 c, u64 cmd, u64 sender) {
    u64 urls = msg.send0(c, sel("URLsFromRunningOpenPanel"));
    for (u64 i = 0; i < count(urls); i++) {
        u64 e = 0;
        bool already = false;
        if (open_url(c, at(urls, i), true, &mut already, u64(addr(&e))) == 0) present(e);
    }
}

// After applicationDidFinishLaunching: (cocoa/application.nc).
public extern "C" u64 quasar_document_launched(u64 a) {
    u64 dc = 0;
    unsafe { dc = SHARED; }
    if (dc == 0) {
        u64 names = quasar_NSDocumentController_documentClassNames(0, 0);
        if (count(names) == 0) return 0;
        dc = quasar_NSDocumentController_shared(0, 0);
    }
    if (count(base.load64(dc + C_DOCS)) > 0 || msg.send0(dc, sel("defaultType")) == 0) return 0;
    u64 del = msg.send0(a, sel("delegate"));
    if (del != 0 && msg.responds(del, sel("applicationShouldOpenUntitledFile:")) && !msg.send1_bool(del, sel("applicationShouldOpenUntitledFile:"), a)) return 0;
    if (del != 0 && msg.responds(del, sel("applicationOpenUntitledFile:"))) {
        u64 x = msg.send1(del, sel("applicationOpenUntitledFile:"), a);
        return 0;
    }
    u64 y = msg.send1(dc, sel("newDocument:"), a);
    return 0;
}

// ---- exported symbols -----------------------------------------------------------------------

public constexpr u32 COUNT = 4;
public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_OBJC_CLASS_$_NSDocument";
        case 1: return "_OBJC_METACLASS_$_NSDocument";
        case 2: return "_OBJC_CLASS_$_NSDocumentController";
        case 3: return "_OBJC_METACLASS_$_NSDocumentController";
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
    u64 d = fbase.define("NSDocument", nsobject.class_object(), 0, D_SIZE);
    u64 c = fbase.define("NSDocumentController", nsobject.class_object(), 0, C_SIZE);
    unsafe {
        CLS[0] = d;
        CLS[1] = c;
    }
    fbase.im(d, "init", "@16@0:8", base.fn_addr(quasar_NSDocument_init));
    fbase.im(d, "initWithType:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSDocument_initWithType));
    fbase.im(d, "initWithContentsOfURL:ofType:error:", "@40@0:8@16@24^@32", base.fn_addr(quasar_NSDocument_initWithContentsOfURL));
    fbase.im(d, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDocument_dealloc));
    getset(d, "fileURL", "setFileURL:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSDocument_fileURL), base.fn_addr(quasar_NSDocument_setFileURL));
    getset(d, "fileType", "setFileType:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSDocument_fileType), base.fn_addr(quasar_NSDocument_setFileType));
    getset(d, "displayName", "setDisplayName:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSDocument_displayName), base.fn_addr(quasar_NSDocument_setDisplayName));
    fbase.im(d, "isDocumentEdited", "c16@0:8", base.fn_addr(quasar_NSDocument_isDocumentEdited));
    fbase.im(d, "updateChangeCount:", "v24@0:8Q16", base.fn_addr(quasar_NSDocument_updateChangeCount));
    getset(d, "undoManager", "setUndoManager:", "@16@0:8", "v24@0:8@16", base.fn_addr(quasar_NSDocument_undoManager), base.fn_addr(quasar_NSDocument_setUndoManager));
    getset(d, "hasUndoManager", "setHasUndoManager:", "c16@0:8", "v20@0:8c16", base.fn_addr(quasar_NSDocument_hasUndoManager), base.fn_addr(quasar_NSDocument_setHasUndoManager));
    fbase.im(d, "_quasarUndoDone:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_undoDone));
    fbase.im(d, "_quasarUndoUndone:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_undoUndone));
    fbase.im(d, "_quasarUndoRedone:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_undoRedone));
    fbase.im(d, "windowControllers", "@16@0:8", base.fn_addr(quasar_NSDocument_windowControllers));
    fbase.im(d, "addWindowController:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_addWindowController));
    fbase.im(d, "removeWindowController:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_removeWindowController));
    fbase.im(d, "makeWindowControllers", "v16@0:8", base.fn_addr(quasar_NSDocument_makeWindowControllers));
    fbase.im(d, "windowNibName", "@16@0:8", base.fn_addr(quasar_NSDocument_windowNibName));
    fbase.im(d, "showWindows", "v16@0:8", base.fn_addr(quasar_NSDocument_showWindows));
    fbase.im(d, "windowForSheet", "@16@0:8", base.fn_addr(quasar_NSDocument_windowForSheet));
    fbase.im(d, "readFromData:ofType:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSDocument_readFromData));
    fbase.im(d, "dataOfType:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSDocument_dataOfType));
    fbase.im(d, "readFromURL:ofType:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSDocument_readFromURL));
    fbase.im(d, "writeToURL:ofType:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSDocument_writeToURL));
    fbase.im(d, "saveToURL:ofType:forSaveOperation:error:", "c48@0:8@16@24Q32^@40", base.fn_addr(quasar_NSDocument_saveToURL));
    fbase.im(d, "saveToURL:ofType:forSaveOperation:completionHandler:", "v48@0:8@16@24Q32@?40", base.fn_addr(quasar_NSDocument_saveToURLHandler));
    fbase.im(d, "revertToContentsOfURL:ofType:error:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSDocument_revertToContentsOfURL));
    fbase.im(d, "prepareSavePanel:", "c24@0:8@16", base.fn_addr(quasar_NSDocument_prepareSavePanel));
    fbase.im(d, "saveDocument:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_saveDocument));
    fbase.im(d, "saveDocumentAs:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_saveDocumentAs));
    fbase.im(d, "saveDocumentTo:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_saveDocumentTo));
    fbase.im(d, "revertDocumentToSaved:", "v24@0:8@16", base.fn_addr(quasar_NSDocument_revertDocumentToSaved));
    fbase.im(d, "canCloseDocumentWithDelegate:shouldCloseSelector:contextInfo:", "v40@0:8@16:24^v32", base.fn_addr(quasar_NSDocument_canClose));
    fbase.im(d, "close", "v16@0:8", base.fn_addr(quasar_NSDocument_close));

    fbase.im(c, "init", "@16@0:8", base.fn_addr(quasar_NSDocumentController_init));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSDocumentController_dealloc));
    fbase.cm(c, "sharedDocumentController", "@16@0:8", base.fn_addr(quasar_NSDocumentController_shared));
    fbase.im(c, "documents", "@16@0:8", base.fn_addr(quasar_NSDocumentController_documents));
    fbase.im(c, "addDocument:", "v24@0:8@16", base.fn_addr(quasar_NSDocumentController_addDocument));
    fbase.im(c, "removeDocument:", "v24@0:8@16", base.fn_addr(quasar_NSDocumentController_removeDocument));
    fbase.im(c, "documentForWindow:", "@24@0:8@16", base.fn_addr(quasar_NSDocumentController_documentForWindow));
    fbase.im(c, "currentDocument", "@16@0:8", base.fn_addr(quasar_NSDocumentController_currentDocument));
    fbase.im(c, "documentForURL:", "@24@0:8@16", base.fn_addr(quasar_NSDocumentController_documentForURL));
    fbase.im(c, "hasEditedDocuments", "c16@0:8", base.fn_addr(quasar_NSDocumentController_hasEditedDocuments));
    fbase.im(c, "documentClassNames", "@16@0:8", base.fn_addr(quasar_NSDocumentController_documentClassNames));
    fbase.im(c, "defaultType", "@16@0:8", base.fn_addr(quasar_NSDocumentController_defaultType));
    fbase.im(c, "documentClassForType:", "#24@0:8@16", base.fn_addr(quasar_NSDocumentController_documentClassForType));
    fbase.im(c, "displayNameForType:", "@24@0:8@16", base.fn_addr(quasar_NSDocumentController_displayNameForType));
    fbase.im(c, "fileExtensionsFromType:", "@24@0:8@16", base.fn_addr(quasar_NSDocumentController_fileExtensionsFromType));
    fbase.im(c, "typeForContentsOfURL:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSDocumentController_typeForContentsOfURL));
    fbase.im(c, "makeUntitledDocumentOfType:error:", "@32@0:8@16^@24", base.fn_addr(quasar_NSDocumentController_makeUntitled));
    fbase.im(c, "makeDocumentWithContentsOfURL:ofType:error:", "@40@0:8@16@24^@32", base.fn_addr(quasar_NSDocumentController_makeWithContents));
    fbase.im(c, "openUntitledDocumentAndDisplay:error:", "@28@0:8c16^@20", base.fn_addr(quasar_NSDocumentController_openUntitled));
    fbase.im(c, "openDocumentWithContentsOfURL:display:completionHandler:", "v36@0:8@16c24@?28", base.fn_addr(quasar_NSDocumentController_openWithContents));
    fbase.im(c, "newDocument:", "v24@0:8@16", base.fn_addr(quasar_NSDocumentController_newDocument));
    fbase.im(c, "openDocument:", "v24@0:8@16", base.fn_addr(quasar_NSDocumentController_openDocument));
    fbase.im(c, "URLsFromRunningOpenPanel", "@16@0:8", base.fn_addr(quasar_NSDocumentController_URLsFromOpenPanel));
    window.set_document_hooks(base.fn_addr(quasar_document_window_closing), base.fn_addr(quasar_document_window_closed));
    application.set_launched_hook(base.fn_addr(quasar_document_launched));
}
