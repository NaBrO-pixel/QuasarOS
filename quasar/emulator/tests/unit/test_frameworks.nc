// Unit tests of the framework subsets (docs/FRAMEWORKS.md): the symbol
// tables (every listed symbol resolves, in its own framework, with no
// duplicates; Foundation re-exports CoreFoundation; unknown names do
// not resolve), the data/function split used by the SDK's link stubs,
// and the CoreFoundation internals: numbers and their lossy conversions,
// string encodings and the encodings refused, comparison, search and
// hashing, retain counts, dictionaries, sets and bags, character sets,
// errors and UUIDs, the calendar arithmetic of dates, and POSIX time
// zone rules, the calendar (fields, composing, adding, differences), and
// locale identifiers (canonical forms, refusals, parts, keys), and URLs
// (RFC 3986's parsing and its §5.4 resolution examples).
@mode(controlled) module test_frameworks;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.libraries.frameworks;
import emulator.libraries.cf.base;
import emulator.libraries.cf.bundle;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.dictionary;
import emulator.libraries.cf.set;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.unicode;
import emulator.libraries.cf.error;
import emulator.libraries.cf.uuid;
import emulator.libraries.cf.civil;
import emulator.libraries.cf.date;
import emulator.libraries.cf.timezone;
import emulator.libraries.cf.calendar;
import emulator.libraries.cf.locale;
import emulator.libraries.cf.url;
import emulator.libraries.cf.plist as cfplist;
import emulator.libraries.cf.prefs;
import emulator.libraries.cf.array;
import emulator.libraries.cf.runloop;
import emulator.graphics.geometry;
import emulator.graphics.path;
import emulator.support.plist;
import emulator.support.json;
import emulator.tests.support.check;
import emulator.cocoa.gtkwin;
import emulator.cocoa.pasteboard;
import emulator.cocoa.event;
import emulator.cocoa.control;
import emulator.cocoa.fields;
import emulator.cocoa.menu;
import emulator.cocoa.scroll;
import emulator.cocoa.lsolve;

void test_tables() {
    frameworks.init();
    check.that(frameworks.symbol_count(frameworks.CORE_FOUNDATION) == 448, "CoreFoundation: 448 symbols");
    check.that(frameworks.symbol_count(frameworks.FOUNDATION) == 299, "Foundation: 299 symbols");
    check.that(frameworks.symbol_count(frameworks.CORE_GRAPHICS) == 242, "CoreGraphics: 242 symbols");
    check.that(frameworks.symbol_count(frameworks.IMAGE_IO) == 21, "ImageIO: 21 symbols");
    check.that(frameworks.symbol_count(frameworks.APPKIT) == 313, "AppKit: 313 symbols");
    check.that(frameworks.symbol_count(frameworks.CORE_SERVICES) == 7, "CoreServices: 7 symbols");
    check.that(frameworks.symbol_count(frameworks.SECURITY) == 3, "Security: 3 symbols");
    check.that(frameworks.symbol_count(frameworks.WEBKIT) == 4, "WebKit: 4 symbols");
    check.that(frameworks.symbol_count(frameworks.CORE_TEXT) == 93, "CoreText: 93 symbols");
    // A11a: NSValueTransformer and its names; the bindings' names, options,
    // markers and NSIsControllerMarker; NSNib's class (A9d).
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSValueTransformer").is_some() &&
                   frameworks.resolve(frameworks.FOUNDATION, "_NSKeyedUnarchiveFromDataTransformerName").is_some() &&
                   frameworks.is_data("_NSNegateBooleanTransformerName"),
               "Foundation: NSValueTransformer and the transformer names (data)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_NSValueBinding").is_some() && frameworks.is_data("_NSOptionsKey") &&
                   frameworks.is_data("_NSNoSelectionMarker") && !frameworks.is_data("_NSIsControllerMarker") &&
                   frameworks.resolve(frameworks.APPKIT, "_NSIsControllerMarker").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_NSValueTransformerBindingOption").is_some(),
               "AppKit: the binding names, options, markers (data) and NSIsControllerMarker (code)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSNib").is_some() && frameworks.is_data("_OBJC_METACLASS_$_NSNib"),
               "AppKit: NSNib's class");
    // A11b: NSController, NSUserDefaultsController; the defaults' notification.
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSUserDefaultsController").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSController").is_some() &&
                   frameworks.is_data("_OBJC_CLASS_$_NSController"),
               "AppKit: NSController and NSUserDefaultsController");
    // A11c: NSObjectController, NSArrayController; the content and
    // selection binding names.
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSArrayController").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSObjectController").is_some() &&
                   frameworks.is_data("_OBJC_CLASS_$_NSObjectController") &&
                   frameworks.resolve(frameworks.APPKIT, "_NSContentArrayBinding").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_NSSelectionIndexesBinding").is_some() &&
                   frameworks.is_data("_NSContentBinding") && frameworks.is_data("_NSContentObjectBinding"),
               "AppKit: NSObjectController, NSArrayController and the content bindings' names");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSSearchField").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSSearchFieldCell").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_NSPredicateBinding").is_some() &&
                   frameworks.is_data("_NSPredicateFormatBindingOption") && frameworks.is_data("_NSDisplayNameBindingOption"),
               "AppKit: NSSearchField, NSSearchFieldCell and the predicate binding's names");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSMatrix").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSMatrix").is_some(),
               "AppKit: NSMatrix");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSTokenField").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSTokenFieldCell").is_some(),
               "AppKit: NSTokenField and NSTokenFieldCell");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSUserDefaultsDidChangeNotification").is_some() &&
                   frameworks.is_data("_NSUserDefaultsDidChangeNotification"),
               "Foundation: NSUserDefaultsDidChangeNotification (data)");
    u32 unresolved = 0;
    u32 misnamed = 0;
    u32 duplicates = 0;
    for (u32 f = 0; f < frameworks.COUNT; f++) {
        for (u32 i = 0; i < frameworks.symbol_count(f); i++) {
            str n = frameworks.symbol(f, i);
            if (n.len < 2 || !base.same(n.sub(0, 1), "_")) misnamed++;
            if (frameworks.resolve(f, n).is_none()) unresolved++;
            for (u32 j = 0; j < i; j++) {
                if (base.same(frameworks.symbol(f, j), n)) duplicates++;
            }
        }
    }
    check.that(unresolved == 0, "tables: every listed symbol resolves in its framework");
    check.that(misnamed == 0, "tables: every symbol has the leading underscore");
    check.that(duplicates == 0, "tables: no symbol is listed twice");

    // Foundation re-exports CoreFoundation; the others do not.
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_CFRelease").is_some(), "Foundation re-exports _CFRelease");
    check.that(frameworks.resolve(frameworks.CORE_GRAPHICS, "_CFRelease").is_none(), "CoreGraphics does not");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_NSLog").is_none(), "CoreFoundation has no _NSLog");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_CFMachPortCreate").is_none(), "unimplemented: _CFMachPortCreate");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "CFRelease").is_none(), "no match without the underscore");
    check.that(frameworks.any("_CGRectUnion").is_some(), "flat lookup finds _CGRectUnion");
    check.that(frameworks.any("_CGRectMake").is_none(), "_CGRectMake is a header inline, not a symbol");
    check.that(frameworks.any("_NSApplicationMain").is_some(), "flat lookup finds _NSApplicationMain (A4)");
    check.that(frameworks.any("_NSRunAlertPanel").is_none(), "flat lookup: _NSRunAlertPanel is not there");
    // AppKit's A4 data: NSApp is a variable, NSApplicationMain a function.
    check.that(frameworks.is_data("_NSApp"), "data: NSApp");
    check.that(frameworks.is_data("_NSWindowDidResizeNotification"), "data: a window notification name");
    check.that(frameworks.is_data("_NSEventTrackingRunLoopMode"), "data: the tracking run loop mode");
    check.that(!frameworks.is_data("_NSApplicationMain"), "NSApplicationMain is code");
    check.that(frameworks.is_data("_NSZeroRect"), "data: NSZeroRect (Foundation)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSView").is_some(), "AppKit exports NSView's class");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSAffineTransform").is_some(), "Foundation exports NSAffineTransform's class");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSMenu").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSPopUpButton").is_some(), "AppKit exports NSMenu and NSPopUpButton (A6)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSScrollView").is_some() && frameworks.is_data("_NSViewBoundsDidChangeNotification"),
               "AppKit exports NSScrollView and the view change notifications (A7)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSTableView").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSOutlineView").is_some() &&
                   frameworks.is_data("_NSOutlineViewItemDidExpandNotification") && frameworks.is_data("_NSTableViewSelectionDidChangeNotification"),
               "AppKit exports NSTableView, NSOutlineView and their notifications (A7)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSLayoutConstraint").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSLayoutDimension").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSStackView").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSSplitView").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSTabViewItem").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSViewController").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSWindowController").is_some() &&
                   frameworks.is_data("_NSSplitViewDidResizeSubviewsNotification"),
               "AppKit exports Auto Layout, the stack, split and tab views and the controllers (A7c)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSSplitViewController").is_none(), "unimplemented: NSSplitViewController");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSTextView").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSText").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSTextStorage").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSTextContainer").is_some() &&
                   frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSLayoutManager").is_some() &&
                   frameworks.is_data("_NSTextDidChangeNotification") && frameworks.is_data("_NSTextViewDidChangeSelectionNotification") &&
                   frameworks.is_data("_NSTextStorageDidProcessEditingNotification"),
               "AppKit exports TextKit 1, NSText and NSTextView and their notifications (A7d)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSTextLayoutManager").is_none(), "unimplemented: TextKit 2's NSTextLayoutManager");
    // A8a: panels, alerts and the sheet notifications.
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSPanel").is_some() && frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSAlert").is_some() &&
               frameworks.is_data("_NSWindowWillBeginSheetNotification") && frameworks.is_data("_NSWindowDidEndSheetNotification") &&
               frameworks.is_data("_OBJC_CLASS_$_NSAlert"),
               "AppKit exports NSPanel, NSAlert and the sheet notifications (A8a)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSWorkspace").is_some() && frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSOpenPanel").is_some() &&
               frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSSavePanel").is_some() && frameworks.is_data("_OBJC_CLASS_$_NSOpenPanel") &&
               frameworks.is_data("_OBJC_METACLASS_$_NSWorkspace") && frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSFilePanel").is_none(),
               "AppKit exports NSWorkspace, NSSavePanel and NSOpenPanel (A8b)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSDocument").is_some() && frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSDocumentController").is_some() &&
               frameworks.is_data("_OBJC_CLASS_$_NSDocumentController") && frameworks.is_data("_OBJC_METACLASS_$_NSDocument"),
               "AppKit exports NSDocument and NSDocumentController (A8c)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSDraggingItem").is_some() && frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSDraggingSession").is_some() &&
               frameworks.is_data("_OBJC_CLASS_$_NSDraggingSession") && frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$__QuasarDraggingInfo").is_none(),
               "AppKit exports NSDraggingItem and NSDraggingSession, not its private dragging info (A8d)");
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$__QuasarAlertView").is_none(), "the alert's private view class is not exported");
    // A5: the pasteboard and the full-screen notifications.
    check.that(frameworks.resolve(frameworks.APPKIT, "_OBJC_CLASS_$_NSPasteboard").is_some() &&
               frameworks.resolve(frameworks.APPKIT, "_OBJC_METACLASS_$_NSPasteboard").is_some(), "AppKit exports NSPasteboard");
    check.that(frameworks.is_data("_NSPasteboardTypeString") && frameworks.is_data("_NSPasteboardNameGeneral") &&
               frameworks.is_data("_NSPasteboardTypeFileURL"), "data: the pasteboard types and names");
    check.that(frameworks.is_data("_NSWindowDidEnterFullScreenNotification") &&
               frameworks.is_data("_NSWindowWillExitFullScreenNotification"), "data: the full-screen notifications");
    check.that(frameworks.resolve(frameworks.APPKIT, "_NSPasteboardTypeColor").is_none(), "unimplemented: NSPasteboardTypeColor");

    // Foundation's classes (milestone O5): the class objects, the bridged
    // ones being CoreFoundation's type slots, and the exception names.
    optional<u64> ns = frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSString");
    check.that(ns.is_some(), "Foundation exports NSString's class");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSInvocation").is_some(), "and NSInvocation's metaclass");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSInvalidArgumentException").is_some(), "and the exception names");
    // Since R2 (REAL_APPLICATIONS.md RD-6) CoreFoundation's install name finds
    // Foundation's classes too: the same class object.
    check.that(resolved(frameworks.CORE_FOUNDATION, "_OBJC_CLASS_$_NSString") == resolved(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSString"), "CoreFoundation finds the same NSString class");
    check.that(frameworks.symbol(frameworks.CORE_FOUNDATION, 0).len > 0 && resolved(frameworks.CORE_FOUNDATION, "_OBJC_CLASS_$_NSNoSuchClass") == 0, "and no class Foundation lacks");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSPort").is_none(), "unimplemented: NSPort");
    check.that(frameworks.is_data("_OBJC_CLASS_$_NSArray"), "data: a class object");
    check.that(frameworks.is_data("_NSRangeException"), "data: an exception name");
    check.that(frameworks.is_data("_OBJC_EHTYPE_$_NSException"), "data: NSException's @catch type (O6)");
    // F3b: the file classes, the attribute keys and NSFileHandle's exception name.
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSFileManager").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSDirectoryEnumerator").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSFileHandle").is_some(), "Foundation exports the file classes");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSFileSize").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_NSFileTypeUnknown").is_some() &&
               frameworks.resolve(frameworks.FOUNDATION, "_NSFileHandleOperationException").is_some(), "and the attribute keys and exception name");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSFileBusy").is_none(), "unimplemented: NSFileBusy");
    check.that(frameworks.is_data("_NSFileSize") && frameworks.is_data("_NSLocaleIdentifier") && frameworks.is_data("_NSCalendarIdentifierGregorian"),
               "data: Foundation's string constants");
    check.that(!frameworks.is_data("_NSHomeDirectory"), "function: NSHomeDirectory");

    // Install names.
    check.that(frameworks.find("/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation").is_some(),
               "Foundation's install name is known");
    check.that(frameworks.find("/System/Library/Frameworks/Foundation.framework/Foundation").is_none(),
               "an unversioned path is not an install name");
    check.that(frameworks.find("/System/Library/Frameworks/Metal.framework/Versions/A/Metal").is_none(), "Metal is not served");
    // Cocoa, the umbrella, and Foundation's classes through CoreFoundation
    // (REAL_APPLICATIONS.md RD-4, RD-6).
    check.that(found_framework("/System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa") == frameworks.COCOA, "Cocoa's install name is served");
    check.that(frameworks.symbol_count(frameworks.COCOA) == 0, "Cocoa defines nothing itself");
    check.that(resolved(frameworks.COCOA, "_OBJC_CLASS_$_NSWindow") == resolved(frameworks.APPKIT, "_OBJC_CLASS_$_NSWindow") && resolved(frameworks.COCOA, "_OBJC_CLASS_$_NSWindow") != 0 &&
               frameworks.resolve(frameworks.COCOA, "_OBJC_CLASS_$_NSWindow").is_some(), "Cocoa re-exports AppKit");
    check.that(resolved(frameworks.COCOA, "_NSLog") == resolved(frameworks.FOUNDATION, "_NSLog") && resolved(frameworks.COCOA, "_NSLog") != 0 &&
               frameworks.resolve(frameworks.COCOA, "_CFRelease").is_some(), "Cocoa re-exports Foundation and so CoreFoundation");
    check.that(frameworks.resolve(frameworks.COCOA, "_NSManagedObjectContextDidSaveNotification").is_none(), "Core Data is not provided through Cocoa");
    check.that(resolved(frameworks.CORE_FOUNDATION, "_OBJC_CLASS_$_NSArray") == resolved(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSArray") && resolved(frameworks.CORE_FOUNDATION, "_OBJC_CLASS_$_NSArray") != 0 &&
               frameworks.resolve(frameworks.CORE_FOUNDATION, "_OBJC_METACLASS_$_NSDictionary").is_some(), "Foundation's classes through CoreFoundation");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_NSLog").is_none(), "but not Foundation's functions");
    check.that(frameworks.resolve(frameworks.CORE_FOUNDATION, "_OBJC_CLASS_$_NSWindow").is_none(), "nor AppKit's classes");

    // Data symbols.
    check.that(frameworks.is_data("___CFConstantStringClassReference"), "data: the string class word");
    check.that(frameworks.is_data("_kCFBooleanTrue"), "data: kCFBooleanTrue");
    check.that(frameworks.is_data("_CGRectZero"), "data: CGRectZero");
    check.that(!frameworks.is_data("_CFRelease"), "function: CFRelease");
    check.that(!frameworks.is_data("_CGRectMake"), "function: CGRectMake");
    u32 data = 0;
    for (u32 i = 0; i < frameworks.symbol_count(frameworks.CORE_FOUNDATION); i++) {
        if (frameworks.is_data(frameworks.symbol(frameworks.CORE_FOUNDATION, i))) data++;
    }
    check.that(data > 0 && data < 70, "data: a handful of CoreFoundation symbols are variables");
    // R3 (REAL_APPLICATIONS.md): the version number and the URL resource
    // keys are data; LSRegisterURL is a function, the type identifiers
    // and Foundation's new classes and keys data.
    check.that(frameworks.is_data("_kCFCoreFoundationVersionNumber") && frameworks.is_data("_NSURLFileSizeKey"), "data: kCFCoreFoundationVersionNumber, NSURL keys");
    check.that(resolved(frameworks.CORE_FOUNDATION, "_kCFCoreFoundationVersionNumber") != 0 &&
                   base.load64(resolved(frameworks.CORE_FOUNDATION, "_kCFCoreFoundationVersionNumber")) == bitcast::<u64>(1212.0),
               "kCFCoreFoundationVersionNumber is 1212.0 (RD-8)");
    check.that(found_framework("/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices") == frameworks.CORE_SERVICES, "CoreServices' install name is served");
    check.that(!frameworks.is_data("_LSRegisterURL") && frameworks.is_data("_kUTTypeItem") && resolved(frameworks.CORE_SERVICES, "_LSCopyApplicationURLsForURL") != 0,
               "CoreServices: functions and the type identifiers");
    check.that(frameworks.resolve(frameworks.CORE_SERVICES, "_LSOpenCFURLRef").is_none(), "CoreServices: an unimplemented function is missing");
    check.that(found_framework("/System/Library/Frameworks/Security.framework/Versions/A/Security") == frameworks.SECURITY, "Security's install name is served");
    check.that(found_framework("/System/Library/Frameworks/WebKit.framework/Versions/A/WebKit") == frameworks.WEBKIT, "WebKit's install name is served");
    check.that(!frameworks.is_data("_AuthorizationCreate") && resolved(frameworks.SECURITY, "_AuthorizationFree") != 0,
               "Security: the Authorization functions");
    check.that(frameworks.resolve(frameworks.SECURITY, "_AuthorizationExecuteWithPrivileges").is_none(), "Security: an undocumented function is missing");
    check.that(frameworks.is_data("_OBJC_CLASS_$_WebView") && frameworks.is_data("_OBJC_METACLASS_$_WebPreferences"), "WebKit: classes are data");
    check.that(frameworks.resolve(frameworks.WEBKIT, "_OBJC_CLASS_$_WKWebView").is_none(), "WebKit: WKWebView is missing");
    check.that(frameworks.is_data("_OBJC_CLASS_$_NSAssertionHandler") && frameworks.is_data("_NSAssertionHandlerKey") &&
                   frameworks.is_data("_NSAppleScriptErrorNumber") && resolved(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSAppleScript") != 0,
               "Foundation: NSAssertionHandler, NSAppleScript and their keys");
    check.that(!frameworks.is_data("_NSUpdateDynamicServices") && resolved(frameworks.APPKIT, "_NSUpdateDynamicServices") != 0, "AppKit: NSUpdateDynamicServices is a function");
}

void test_numbers() {
    u64 n = number.make_int(300);
    check.that(base.type_of(n) == base.TYPE_NUMBER, "number: type");
    check.that(base.retain_count(n) == 1, "number: created with one retain");
    u64[1] out = {};
    u64 p = u64(addr(&out[0]));
    check.that(number.get_value(n, number.SINT32, p), "number: 300 fits SInt32");
    check.that(base.load32(p) == 300, "number: ... as 300");
    check.that(!number.get_value(n, number.SINT8, p), "number: 300 does not fit SInt8 (lossy)");
    check.that(base.load8(p) == 44, "number: ... and is truncated to 44");
    u64 d = number.make_double(2.5);
    check.that(!number.get_value(d, number.SINT64, p), "number: 2.5 to SInt64 is lossy");
    check.that(base.load64(p) == 2, "number: ... giving 2");
    check.that(number.get_value(d, number.FLOAT64, p), "number: 2.5 as double");
    u64 two = number.make_int(2);
    u64 two_f = number.make_double(2.0);
    check.that(number.compare(two, two_f) == 0, "number: 2 == 2.0");
    check.that(number.compare(two, d) < 0, "number: 2 < 2.5");
    check.that(number.compare(d, two) > 0, "number: 2.5 > 2");

    buf.Buf b = buf.make();
    number.double_text(0.1, &mut b);
    check.str_eq(buf.view(&b), "0.1", "number: shortest text of 0.1");
    b.len = 0;
    number.double_text(1.0 / 3.0, &mut b);
    check.str_eq(buf.view(&b), "0.3333333333333333", "number: 1/3 round-trips");
    b.len = 0;
    number.double_text(10.0, &mut b);
    check.str_eq(buf.view(&b), "10", "number: 10 without an exponent");
    b.len = 0;
    number.double_text(640.0, &mut b);
    check.str_eq(buf.view(&b), "640", "number: 640 without an exponent");
    b.len = 0;
    number.double_text(-1.0e15, &mut b);
    check.str_eq(buf.view(&b), "-1000000000000000", "number: -1e15 written out");
    b.len = 0;
    number.double_text(1.0e16, &mut b);
    check.str_eq(buf.view(&b), "1e+16", "number: 1e16 keeps its exponent");
    b.len = 0;
    number.double_text(0.00001, &mut b);
    check.str_eq(buf.view(&b), "1e-05", "number: small numbers keep their exponent");
    buf.release(&mut b);

    check.that(base.type_of(number.true_obj()) == base.TYPE_BOOLEAN, "boolean: type");
    check.that(base.type_of(number.null_obj()) == base.TYPE_NULL, "null: type");
    check.that(!base.is_heap(number.true_obj()), "boolean: static (immortal)");
    base.retain(n);
    check.that(base.retain_count(n) == 2, "retain: count 2");
    check.that(!base.release(n), "release: not freed at 2");
    check.that(base.release(n), "release: freed at 1");
    check.that(base.release(d) && base.release(two) && base.release(two_f), "release: the others are freed");
}

void test_strings() {
    u64 s = string.from_str("héllo");
    check.that(string.length(s) == 5, "string: 5 UTF-16 units");
    check.that(string.at(s, 1) == u16(0xe9), "string: é decoded");
    buf.Buf b = buf.make();
    check.that(string.encode(s, string.ENC_LATIN1, &mut b), "string: é encodes to Latin-1");
    check.that(b.len == 5, "string: ... in 5 bytes");
    b.len = 0;
    check.that(!string.encode(s, string.ENC_ASCII, &mut b), "string: é does not encode to ASCII");
    b.len = 0;
    check.that(string.encode(s, string.ENC_UTF8, &mut b), "string: UTF-8");
    check.that(b.len == 6, "string: ... in 6 bytes");
    buf.release(&mut b);

    // Invalid UTF-8 (a lone continuation byte) is refused.
    u8[2] bad = {0x80, 0x41};
    check.that(string.from_bytes(u64(addr(&bad[0])), 2, string.ENC_UTF8) == 0, "string: invalid UTF-8 refused");
    check.that(!string.supported(0x0c01), "string: an unsupported encoding is refused");
    check.that(string.supported(string.ENC_UTF16LE), "string: UTF-16LE supported");

    u64 a = string.from_str("Apple");
    u64 a2 = string.from_str("apple");
    check.that(string.compare_range(a, 0, 5, a2, 0) < 0, "compare: A < a");
    check.that(string.compare_range(a, 0, 5, a2, string.COMPARE_CASE_INSENSITIVE) == 0, "compare: case-insensitive");
    check.that(!string.equal(a, a2), "equal: case matters");
    check.that(string.hash(a) == string.hash(string.from_str("Apple")), "hash: equal strings hash equally");
    u64 pl = string.from_str("pl");
    string.Range r = string.find(a, pl, 0, 5, 0);
    check.that(r.loc == 2 && r.len == 2, "find: pl at 2");
    string.Range r2 = string.find(a, string.from_str("xyz"), 0, 5, 0);
    check.that(r2.loc == -1 && r2.len == 0, "find: not found is {-1, 0}");
    string.Range r3 = string.find(a, pl, 0, 5, string.COMPARE_ANCHORED);
    check.that(r3.loc == -1, "find: anchored does not match in the middle");

    u64 m = string.empty_mutable();
    check.that(string.is_mutable(m), "mutable: flag");
    check.that(!string.is_mutable(a), "immutable: no flag");
    string.append(m, a);
    string.append(m, pl);
    check.that(string.length(m) == 7, "append: 7 units");
}

// F1d: case mapping, normalization, folding, trimming, character search.
u64 mstr(str t) {
    u64 m = string.empty_mutable();
    string.append_str(m, t);
    return m;
}
void test_text() {
    u64 m = mstr("Stra\u{df}e \u{3a3}\u{391}\u{3a3}");
    string.quasar_CFStringUppercase(m, 0);
    check.that(text_is(m, "STRASSE \u{3a3}\u{391}\u{3a3}"), "uppercase: full mapping (ß to SS)");
    string.quasar_CFStringLowercase(m, 0);
    check.that(text_is(m, "strasse \u{3c3}\u{3b1}\u{3c2}"), "lowercase: final sigma");
    u64 c = mstr("hello  wORLD\t\u{1c6}x");
    string.quasar_CFStringCapitalize(c, 0);
    check.that(text_is(c, "Hello  World\t\u{1c5}x"), "capitalize: words, title case of dz");
    u64 n = mstr("e\u{301}\u{323}");
    string.quasar_CFStringNormalize(n, string.NORM_D);
    check.that(text_is(n, "e\u{323}\u{301}"), "normalize D: canonical order");
    string.quasar_CFStringNormalize(n, string.NORM_C);
    check.that(text_is(n, "\u{1eb9}\u{301}"), "normalize C: composes the first mark");
    u64 k = mstr("\u{fb01}");
    string.quasar_CFStringNormalize(k, string.NORM_KC);
    check.that(text_is(k, "fi"), "normalize KC: ligature");
    u64 f = mstr("\u{c5}ngstr\u{f6}m \u{ff21}");
    string.quasar_CFStringFold(f, string.COMPARE_CASE_INSENSITIVE | string.COMPARE_DIACRITIC_INSENSITIVE | string.COMPARE_WIDTH_INSENSITIVE, 0);
    check.that(text_is(f, "angstrom a"), "fold: case, diacritics and width");
    u64 g = mstr("\u{c5}");
    string.quasar_CFStringFold(g, 0, 0);
    check.that(text_is(g, "\u{c5}"), "fold: no options change nothing");
    u64 t = mstr("abab-x-abab");
    string.quasar_CFStringTrim(t, string.from_str("ab"));
    check.that(text_is(t, "-x-"), "trim: repeated at both ends");
    u64 w = mstr("\u{a0}\n x y \u{2028}");
    string.quasar_CFStringTrimWhitespace(w);
    check.that(text_is(w, "x y"), "trim whitespace: NBSP and line separator too");
    u64 e = mstr("   ");
    string.quasar_CFStringTrimWhitespace(e);
    check.that(string.length(e) == 0, "trim whitespace: all space gives empty");
    check.that(string.fold(u16(0x3a3)) == u16(0x3c3), "fold unit: sigma");
    check.that(string.fold(u16(0xd801)) == u16(0xd801), "fold unit: a surrogate is kept");
    u64 a = string.from_str("Σ");
    u64 b = string.from_str("σ");
    check.that(string.compare_range(a, 0, 1, b, string.COMPARE_CASE_INSENSITIVE) == 0, "compare: case-insensitive beyond ASCII");

    u64 digits = charset.predefined(charset.DECIMAL_DIGIT);
    u64 s = string.from_str("ab12\u{1d7ce}");
    string.Range r = charset.find_in(s, digits, 0, string.length(s), 0);
    check.that(r.loc == 2 && r.len == 1, "find in set: first digit");
    string.Range rb = charset.find_in(s, digits, 0, string.length(s), string.COMPARE_BACKWARDS);
    check.that(rb.loc == 4 && rb.len == 2, "find in set: backwards finds the surrogate pair (U+1D7CE is Nd)");
    string.Range ra = charset.find_in(s, digits, 0, string.length(s), string.COMPARE_ANCHORED);
    check.that(ra.loc == -1, "find in set: anchored fails on a letter");
    string.Range rr = charset.find_in(s, digits, 3, 1, 0);
    check.that(rr.loc == 3 && rr.len == 1, "find in set: within a range");
    string.Range rh = charset.find_in(s, digits, 4, 1, 0);
    check.that(rh.loc == -1, "find in set: half a pair is not the character");
    u64 res = base.mem_alloc(16);
    check.that(charset.quasar_CFStringFindCharacterFromSet(s, digits, string.Range{.loc = 0, .len = 2}, 0, res) == false, "CFStringFindCharacterFromSet: none in range");
    check.that(charset.quasar_CFStringFindCharacterFromSet(s, digits, string.Range{.loc = 0, .len = 6}, 0, res), "CFStringFindCharacterFromSet: found");
    check.that(base.load64(res) == 2 && base.load64(res + 8) == 1, "CFStringFindCharacterFromSet: result range");
    base.mem_free(res);

    u64 pts = string.from_str("x\u{10400}");
    Vec<u32, Heap> v = string.points_vec();
    string.points(pts, 0, string.length(pts), &mut v);
    check.that(v.len() == 2 && *v.at(1) == 0x10400, "points: surrogate pair joined");
    u8[4] lone = {0x3d, 0xd8, 0x41, 0x00};
    u64 ls = string.from_units(u64(addr(&lone[0])), 2);
    Vec<u32, Heap> lv = string.points_vec();
    string.points(ls, 0, 2, &mut lv);
    check.that(lv.len() == 2 && *lv.at(0) == 0xd83d, "points: a lone surrogate is kept");
}

void test_dictionary() {
    u64 d = dictionary.quasar_CFDictionaryCreateMutable(0, 0, 0, 0);
    check.that(base.type_of(d) == base.TYPE_DICTIONARY, "dictionary: type");
    for (u64 i = 1; i <= 200; i++) dictionary.quasar_CFDictionarySetValue(d, i * 16, i);
    check.that(dictionary.count(d) == 200, "dictionary: 200 entries");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 16 * 77) == 77, "dictionary: lookup after growth");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 8) == 0, "dictionary: absent key");
    dictionary.quasar_CFDictionarySetValue(d, 16, 999);
    check.that(dictionary.count(d) == 200, "dictionary: set replaces");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 16) == 999, "dictionary: ... the value");
    dictionary.quasar_CFDictionaryAddValue(d, 32, 5);
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 32) == 2, "dictionary: add keeps an existing value");
    for (u64 i = 1; i <= 200; i += 2) dictionary.quasar_CFDictionaryRemoveValue(d, i * 16);
    check.that(dictionary.count(d) == 100, "dictionary: 100 left after removals");
    check.that(dictionary.find(d, 16 * 3) == -1, "dictionary: removed key gone");
    check.that(dictionary.quasar_CFDictionaryGetValue(d, 16 * 4) == 4, "dictionary: kept key still there");
    check.that(dictionary.key_at(d, 0) == 32, "dictionary: insertion order kept");
    check.that(base.release(d), "dictionary: freed");
}

// CFSet and CFBag with no callbacks: values are compared as pointers.
void test_sets() {
    u64[4] vs = {16, 32, 16, 48};
    u64 p = u64(addr(&vs[0]));
    u64 s = set.quasar_CFSetCreate(0, p, 4, 0);
    check.that(base.type_of(s) == base.TYPE_SET, "set: type");
    check.that(set.quasar_CFSetGetCount(s) == 3, "set: a duplicate counts once");
    check.that(set.quasar_CFSetContainsValue(s, 48) && !set.quasar_CFSetContainsValue(s, 64), "set: membership");
    check.that(set.quasar_CFSetGetCountOfValue(s, 16) == 1 && set.quasar_CFSetGetCountOfValue(s, 8) == 0, "set: count of a value");
    u64[3] out = {};
    set.quasar_CFSetGetValues(s, u64(addr(&out[0])));
    check.that(out[0] == 16 && out[1] == 32 && out[2] == 48, "set: values in insertion order");
    check.that(set.quasar_CFSetCreate(0, 0, 2, 0) == 0, "set: values missing for a count is refused");
    check.that(set.quasar_CFSetCreate(0, p, -1, 0) == 0, "set: a negative count is refused");
    u64 m = set.quasar_CFSetCreateMutableCopy(0, 0, s);
    set.quasar_CFSetReplaceValue(m, 64);
    check.that(set.quasar_CFSetGetCount(m) == 3, "set: replace does not add");
    set.quasar_CFSetSetValue(m, 64);
    check.that(set.quasar_CFSetGetCount(m) == 4, "set: set adds");
    for (u64 i = 1; i <= 300; i++) set.quasar_CFSetAddValue(m, 1000 + i * 8);
    check.that(set.quasar_CFSetGetCount(m) == 304, "set: grows");
    set.quasar_CFSetRemoveValue(m, 32);
    set.quasar_CFSetRemoveValue(m, 33);
    check.that(set.quasar_CFSetGetCount(m) == 303 && !set.quasar_CFSetContainsValue(m, 32), "set: remove (absent ignored)");
    check.that(!object.equal(s, m), "set: unequal sets");
    set.quasar_CFSetRemoveAllValues(m);
    check.that(set.quasar_CFSetGetCount(m) == 0, "set: remove all");
    check.that(base.release(m), "set: mutable copy freed");
    u64 c = set.quasar_CFSetCreateCopy(0, s);
    check.that(object.equal(s, c), "set: copy is equal");
    check.that(base.release(c) && base.release(s), "set: freed");

    u64 b = set.quasar_CFBagCreate(0, p, 4, 0);
    check.that(base.type_of(b) == base.TYPE_BAG, "bag: type");
    check.that(set.quasar_CFBagGetCount(b) == 4, "bag: every occurrence counts");
    check.that(set.quasar_CFBagGetCountOfValue(b, 16) == 2, "bag: two of 16");
    u64 mb = set.quasar_CFBagCreateMutableCopy(0, 0, b);
    set.quasar_CFBagAddValue(mb, 32);
    set.quasar_CFBagRemoveValue(mb, 16);
    check.that(set.quasar_CFBagGetCountOfValue(mb, 16) == 1 && set.quasar_CFBagGetCountOfValue(mb, 32) == 2, "bag: add and remove one occurrence");
    set.quasar_CFBagRemoveValue(mb, 16);
    check.that(!set.quasar_CFBagContainsValue(mb, 16), "bag: the last occurrence removed");
    u64[3] bout = {};
    set.quasar_CFBagGetValues(mb, u64(addr(&bout[0])));
    check.that(bout[0] == 32 && bout[1] == 32 && bout[2] == 48, "bag: values with repeats");
    check.that(base.release(mb) && base.release(b), "bag: freed");
}

// The documented definition of predefined set w, from the categories.
bool documented(u64 w, u32 c) {
    u8 g = unicode.category(c);
    if (w == charset.CONTROL) return g == unicode.CC || g == unicode.CF;
    if (w == charset.WHITESPACE) return g == unicode.ZS || c == 9;
    if (w == charset.WHITESPACE_AND_NEWLINE) return g == unicode.ZS || g == unicode.ZL || g == unicode.ZP || (c >= 9 && c <= 13) || c == 0x85;
    if (w == charset.DECIMAL_DIGIT) return g == unicode.ND;
    if (w == charset.LETTER) return unicode.is_letter(c) || unicode.is_mark(c);
    if (w == charset.LOWERCASE_LETTER) return g == unicode.LL;
    if (w == charset.UPPERCASE_LETTER) return g == unicode.LU || g == unicode.LT;
    if (w == charset.NON_BASE) return unicode.is_mark(c);
    if (w == charset.DECOMPOSABLE) return unicode.has_canonical_decomposition(c);
    if (w == charset.ALPHANUMERIC) return unicode.is_letter(c) || unicode.is_mark(c) || unicode.is_number(c);
    if (w == charset.PUNCTUATION) return unicode.is_punctuation(c);
    if (w == charset.ILLEGAL) return g == unicode.CN;
    if (w == charset.CAPITALIZED_LETTER) return g == unicode.LT;
    if (w == charset.SYMBOL) return g == unicode.SM || g == unicode.SC || g == unicode.SK || g == unicode.SO;
    return (c >= 10 && c <= 13) || c == 0x85 || c == 0x2028 || c == 0x2029;
}

void test_charsets() {
    // Every predefined set against its definition, every code point.
    u64 bad = 0;
    for (u64 w = 1; w <= 15; w++) {
        u64 s = charset.predefined(w);
        for (u32 c = 0; c < 0x110000; c++) {
            if (charset.contains(s, c) != documented(w, c)) bad++;
        }
    }
    check.that(bad == 0, "charset: the 15 predefined sets match their definitions at every code point");
    check.that(charset.predefined(charset.LETTER) == charset.predefined(charset.LETTER), "charset: predefined sets are shared");
    check.that(charset.predefined(0) == 0 && charset.predefined(16) == 0, "charset: 0 and 16 are not predefined sets");
    u64 ws = charset.predefined(charset.WHITESPACE);
    base.retain(ws);
    check.that(!base.release(ws) && !base.release(ws), "charset: predefined sets are immortal");
    // Spot checks named in Apple's documentation and the UCD.
    check.that(charset.contains(charset.predefined(charset.WHITESPACE), 0xa0), "charset: U+00A0 is whitespace (Zs)");
    check.that(!charset.contains(charset.predefined(charset.WHITESPACE), 10), "charset: U+000A is not whitespace");
    check.that(charset.contains(charset.predefined(charset.NEWLINE), 0x2028), "charset: U+2028 is a newline");
    check.that(charset.contains(charset.predefined(charset.NON_BASE), 0x301), "charset: U+0301 is non-base");
    check.that(charset.contains(charset.predefined(charset.LETTER), 0x301), "charset: marks are letters (L*, M*)");
    check.that(charset.contains(charset.predefined(charset.DECOMPOSABLE), 0xe9), "charset: U+00E9 decomposes");
    check.that(charset.contains(charset.predefined(charset.DECOMPOSABLE), 0xac00), "charset: Hangul syllables decompose");
    check.that(charset.contains(charset.predefined(charset.UPPERCASE_LETTER), 0x1c5), "charset: titlecase U+01C5 counts as uppercase");
    check.that(charset.contains(charset.predefined(charset.SYMBOL), 0x1f600), "charset: U+1F600 is a symbol");
    check.that(charset.contains(charset.predefined(charset.ILLEGAL), 0x378), "charset: unassigned U+0378 is illegal");
    check.that(charset.contains(charset.predefined(charset.DECIMAL_DIGIT), 0x664), "charset: Arabic-Indic four is a digit");

    // Range algebra.
    u64 m = charset.make(true);
    charset.add_range(m, 10, 20);
    charset.add_range(m, 30, 40);
    charset.add_range(m, 20, 25);
    check.that(charset.nranges(m) == 2 && charset.end(m, 0) == 25, "charset: touching ranges merge");
    charset.add_range(m, 22, 35);
    check.that(charset.nranges(m) == 1 && charset.lo(m, 0) == 10 && charset.end(m, 0) == 40, "charset: an overlap joins ranges");
    charset.remove_range(m, 15, 18);
    check.that(charset.nranges(m) == 2 && !charset.contains(m, 15) && !charset.contains(m, 17) && charset.contains(m, 18), "charset: removal splits a range");
    charset.add_range(m, 5, 6);
    check.that(charset.lo(m, 0) == 5 && charset.nranges(m) == 3, "charset: a range inserted first");
    charset.add_range(m, 0x10fff0, 0x200000);
    check.that(charset.end(m, charset.nranges(m) - 1) == 0x110000, "charset: ranges end at U+10FFFF");
    u64 inv = charset.copy(m, true);
    charset.invert(inv);
    check.that(charset.contains(inv, 0) && !charset.contains(inv, 5) && charset.contains(inv, 6) && !charset.contains(inv, 0x10ffff), "charset: inversion");
    charset.invert(inv);
    check.that(object.equal(inv, m), "charset: inverting twice gives the set back");
    u64 big = charset.make(true);
    charset.add_range(big, 0, 100);
    u64 small = charset.make(true);
    charset.add_range(small, 12, 14);
    charset.add_range(small, 50, 51);
    check.that(charset.superset(big, small) && !charset.superset(small, big) && !charset.superset(m, small), "charset: superset");
    u64 over = charset.make(true);
    charset.add_range(over, 30, 45);
    check.that(!charset.superset(m, over), "charset: no superset when a range runs past the end of one");
    charset.intersect_with(big, m);
    check.that(charset.nranges(big) == 3 && charset.lo(big, 1) == 10 && charset.end(big, 2) == 40, "charset: intersection");
    charset.union_with(small, m);
    check.that(charset.superset(small, m), "charset: union");
    check.that(charset.has_plane(m, 16) && !charset.has_plane(m, 1) && charset.has_plane(m, 0), "charset: planes with members");

    // The bitmap: 8192 bytes plus 8193 per other plane, and back.
    u64 bm = charset.bitmap(m);
    check.that(cfdata.length(bm) == 8192 + 8193, "charset: bitmap of planes 0 and 16");
    check.that(base.load8(cfdata.bytes(bm) + 8192) == 16, "charset: ... the plane byte");
    check.that((base.load8(cfdata.bytes(bm) + 1) & 0x04) != 0, "charset: ... bit of U+000A");
    u64 back = charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, bm);
    check.that(back != 0 && object.equal(back, m), "charset: the bitmap gives the set back");
    u8[3] three = {1, 2, 3};
    u64 short_data = cfdata.quasar_CFDataCreate(0, u64(addr(&three[0])), 3);
    check.that(charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, short_data) == 0, "charset: a bitmap of 3 bytes is refused");
    u64 plane0 = cfdata.quasar_CFDataCreateMutableCopy(0, 0, bm);
    base.store8(cfdata.bytes(plane0) + 8192, 0);
    check.that(charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, plane0) == 0, "charset: a later block for plane 0 is refused");
    base.store8(cfdata.bytes(plane0) + 8192, 17);
    check.that(charset.quasar_CFCharacterSetCreateWithBitmapRepresentation(0, plane0) == 0, "charset: plane 17 is refused");
    check.that(base.release(plane0) && base.release(over), "charset: freed (0)");

    // Strings: a surrogate pair is one code point; a lone surrogate is itself.
    u16[4] units = {0x61, 0xd83d, 0xde00, 0xd800};
    u64 str = string.quasar_CFStringCreateWithCharacters(0, u64(addr(&units[0])), 4);
    u64 fs = charset.quasar_CFCharacterSetCreateWithCharactersInString(0, str);
    check.that(charset.contains(fs, 0x61) && charset.contains(fs, 0x1f600) && charset.contains(fs, 0xd800) && !charset.contains(fs, 0xd83d), "charset: from a string with a surrogate pair");
    check.that(base.release(fs) && base.release(str) && base.release(short_data) && base.release(back) && base.release(bm), "charset: freed (1)");
    check.that(base.release(big) && base.release(small) && base.release(inv) && base.release(m), "charset: freed (2)");
}

bool text_is(u64 s, str want) {
    u64 w = string.from_str(want);
    bool r = object.equal(s, w);
    object.release(w);
    return r;
}

void test_errors() {
    u64 dom = string.from_str("QuasarTest");
    u64 e = error.quasar_CFErrorCreate(0, dom, 42, 0);
    check.that(base.type_of(e) == error.TYPE && error.quasar_CFErrorGetCode(e) == 42, "error: type and code");
    check.that(object.equal(error.quasar_CFErrorGetDomain(e), dom), "error: domain");
    u64 d = error.quasar_CFErrorCopyDescription(e);
    check.that(text_is(d, "The operation couldn’t be completed. (QuasarTest error 42.)"), "error: description from domain and code");
    object.release(d);
    check.that(error.quasar_CFErrorCopyFailureReason(e) == 0, "error: no failure reason");
    u64 info = error.quasar_CFErrorCopyUserInfo(e);
    check.that(dictionary.count(info) == 0, "error: empty user info");
    object.release(info);
    u64 neg = error.quasar_CFErrorCreate(0, dom, -7, 0);
    u64 nd = error.quasar_CFErrorCopyDescription(neg);
    check.that(text_is(nd, "The operation couldn’t be completed. (QuasarTest error -7.)"), "error: a negative code");
    object.release(nd);

    u64[2] ks = {error.constant(error.LOCALIZED_FAILURE_REASON), error.constant(error.LOCALIZED_RECOVERY_SUGGESTION)};
    u64 why = string.from_str("the disk is full");
    u64 fix = string.from_str("free some space");
    u64[2] vs = {why, fix};
    u64 r = error.quasar_CFErrorCreateWithUserInfoKeysAndValues(0, dom, 3, u64(addr(&ks[0])), u64(addr(&vs[0])), 2);
    u64 rd = error.quasar_CFErrorCopyDescription(r);
    check.that(text_is(rd, "The operation couldn’t be completed. the disk is full"), "error: description from the failure reason");
    object.release(rd);
    u64 fr = error.quasar_CFErrorCopyFailureReason(r);
    u64 rs = error.quasar_CFErrorCopyRecoverySuggestion(r);
    check.that(fr == why && rs == fix, "error: failure reason and recovery suggestion");
    object.release(fr);
    object.release(rs);
    u64[1] lk = {error.constant(error.LOCALIZED_DESCRIPTION)};
    u64 said = string.from_str("Could not save.");
    u64[1] lv = {said};
    u64 l = error.quasar_CFErrorCreateWithUserInfoKeysAndValues(0, dom, 3, u64(addr(&lk[0])), u64(addr(&lv[0])), 1);
    u64 ld = error.quasar_CFErrorCopyDescription(l);
    check.that(text_is(ld, "Could not save."), "error: the localized description wins");
    object.release(ld);
    u64 e2 = error.quasar_CFErrorCreate(0, dom, 42, 0);
    check.that(object.equal(e, e2) && !object.equal(e, neg) && !object.equal(e, r), "error: equality by domain, code and user info");
    u64 e3 = error.quasar_CFErrorCreateWithUserInfoKeysAndValues(0, dom, 42, u64(addr(&lk[0])), u64(addr(&lv[0])), 1);
    check.that(!object.equal(e, e3), "error: same domain and code, other user info: not equal");
    object.release(e3);
    u64 desc = object.describe(r);
    check.that(string.length(desc) > 0 && string.at(desc, 0) == u16('E'), "error: CFCopyDescription");
    object.release(desc);
    check.that(text_is(error.constant(error.DOMAIN_POSIX), "NSPOSIXErrorDomain") && text_is(error.constant(error.LOCALIZED_DESCRIPTION), "NSLocalizedDescription"), "error: the constants' strings");
    check.that(base.load64(error.cell(error.DOMAIN_COCOA)) == error.constant(error.DOMAIN_COCOA), "error: data symbols hold the strings");
    object.release(e2);
    object.release(l);
    object.release(said);
    object.release(r);
    object.release(why);
    object.release(fix);
    object.release(neg);
    object.release(e);
    object.release(dom);
}

void test_uuids() {
    // RFC 9562's example of a version 4 UUID is not fixed; this is a value
    // in its 8-4-4-4-12 form.
    u64 s = string.from_str("f81d4fae-7dec-11d0-a765-00a0c91e6bf6");
    u64 u = uuid.quasar_CFUUIDCreateFromString(0, s);
    check.that(u != 0 && base.type_of(u) == uuid.TYPE, "uuid: parsed");
    u64 t = uuid.quasar_CFUUIDCreateString(0, u);
    check.that(text_is(t, "F81D4FAE-7DEC-11D0-A765-00A0C91E6BF6"), "uuid: written in uppercase");
    uuid.Bytes b = uuid.quasar_CFUUIDGetUUIDBytes(u);
    check.that((b.lo & 0xff) == 0xf8 && (b.hi >> 56) == 0xf6, "uuid: bytes in order");
    u64 again = uuid.quasar_CFUUIDCreateFromUUIDBytes(0, b);
    check.that(object.equal(u, again), "uuid: from its bytes");
    u64 w = uuid.quasar_CFUUIDCreateWithBytes(0, 0xf8, 0x1d, 0x4f, 0xae, 0x7d, 0xec, 0x11, 0xd0, 0xa7, 0x65, 0x00, 0xa0, 0xc9, 0x1e, 0x6b, 0xf6);
    check.that(object.equal(u, w) && object.hash(u) == object.hash(w), "uuid: from 16 arguments, equal and same hash");
    u64 c1 = uuid.quasar_CFUUIDGetConstantUUIDWithBytes(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
    u64 c2 = uuid.quasar_CFUUIDGetConstantUUIDWithBytes(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16);
    u64 c3 = uuid.quasar_CFUUIDGetConstantUUIDWithBytes(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 17);
    check.that(c1 == c2 && c1 != c3, "uuid: constants are shared per value");
    check.that(!base.release(c1), "uuid: constants are immortal");
    u64 r1 = uuid.quasar_CFUUIDCreate(0);
    u64 r2 = uuid.quasar_CFUUIDCreate(0);
    check.that(!object.equal(r1, r2), "uuid: two random UUIDs differ");
    check.that((base.load8(uuid.bytes(r1) + 6) >> 4) == 4 && (base.load8(uuid.bytes(r1) + 8) >> 6) == 2, "uuid: version 4, variant 10");
    // Refused strings.
    u64[5] bad = {string.from_str("f81d4fae7dec11d0a76500a0c91e6bf6"), string.from_str("f81d4fae-7dec-11d0-a765-00a0c91e6bfg"),
                  string.from_str("f81d4fae-7dec-11d0-a765_00a0c91e6bf6"), string.from_str("{f81d4fae-7dec-11d0-a765-00a0c91e6bf6}"),
                  string.from_str("")};
    bool none_parsed = true;
    for (usize i = 0; i < 5; i++) {
        if (uuid.quasar_CFUUIDCreateFromString(0, bad[i]) != 0) none_parsed = false;
        object.release(bad[i]);
    }
    check.that(none_parsed, "uuid: no dashes, a non-hex digit, a misplaced dash, braces and the empty string are refused");
    u64 d = object.describe(u);
    check.that(string.length(d) > 40, "uuid: CFCopyDescription");
    object.release(d);
    object.release(r1);
    object.release(r2);
    object.release(w);
    object.release(again);
    object.release(t);
    object.release(u);
    object.release(s);
}

void put32(u8[128]& f, usize at, u32 v) {
    (*f)[at] = u8(v >> 24);
    (*f)[at + 1] = u8((v >> 16) & 255);
    (*f)[at + 2] = u8((v >> 8) & 255);
    (*f)[at + 3] = u8(v & 255);
}

// Dates and time zones (F2a): the day arithmetic, the Julian calendar
// before 1582-10-15, descriptions, POSIX TZ rules and the rules refused.
void test_dates() {
    check.that(civil.days_from_civil(1970, 1, 1) == 0 && civil.days_from_civil(2001, 1, 1) * civil.DAY == civil.SINCE_1970,
               "civil: 1970 is day 0; 2001-01-01 is the reference date");
    check.that(civil.days_from_civil(2000, 3, 1) - civil.days_from_civil(2000, 2, 28) == 2, "civil: 2000 is a leap year");
    check.that(civil.days_from_civil(1900, 3, 1) - civil.days_from_civil(1900, 2, 28) == 1, "civil: 1900 is not");
    bool round = true;
    for (i64 z = -800000; z <= 800000; z += 997) {
        civil.Ymd c = civil.civil_from_days(z);
        if (civil.days_from_civil(c.year, c.month, c.day) != z) round = false;
        civil.Ymd h = civil.hybrid_from_days(z);
        if (civil.days_from_hybrid(h.year, h.month, h.day) != z) round = false;
    }
    check.that(round, "civil: Gregorian and hybrid dates round-trip");
    check.that(civil.floor_div(-1, 86400) == -1 && civil.floor_mod(-1, 7) == 6, "civil: division rounds down");
    check.that(civil.weekday(0) == 4 && civil.weekday(-1) == 3, "civil: 1970-01-01 was a Thursday");
    check.that(civil.day_of_year(civil.days_from_civil(2024, 12, 31)) == 366, "civil: day 366 of 2024");
    check.that(civil.days_from_civil(1582, 10, 15) == civil.CUTOVER, "hybrid: the cutover is 1582-10-15");
    civil.Ymd before = civil.hybrid_from_days(civil.CUTOVER - 1);
    check.that(before.year == 1582 && before.month == 10 && before.day == 4, "hybrid: the day before is 1582-10-04 (Julian)");
    check.that(civil.days_from_hybrid(1, 1, 1) * civil.DAY - civil.SINCE_1970 == i64(date.DISTANT_PAST), "hybrid: distantPast is 0001-01-01");
    check.that(civil.hybrid_leap(1500) && !civil.is_leap(1500) && !civil.hybrid_leap(1700), "hybrid: 1500 is a Julian leap year, 1700 is not");
    check.that(civil.unix_floor(-f64(civil.SINCE_1970) - 0.5) == -1 && civil.unix_floor(0.5) == civil.SINCE_1970, "civil: times round down");

    u64 d = date.describe_time(-978307201.0);
    u64 want = string.from_str("1969-12-31 23:59:59 +0000");
    check.that(string.equal(d, want), "date: description before 1970");
    object.release(d);
    object.release(want);

    // POSIX rules: US rules for 2024 (2024-03-10 and 2024-11-03 at 2:00 local).
    u64 n = string.from_str("rule");
    u64 z = timezone.from_rule_text(n, "EST5EDT,M3.2.0,M11.1.0");
    check.that(z != 0, "rule: EST5EDT,M3.2.0,M11.1.0");
    check.that(timezone.local_at(z, 1710053999).offset == -18000 && timezone.local_at(z, 1710054000).offset == -14400,
               "rule: daylight time starts at 07:00 UTC on 2024-03-10");
    check.that(timezone.local_at(z, 1730613599).dst && !timezone.local_at(z, 1730613600).dst, "rule: and ends at 06:00 UTC on 2024-11-03");
    optional<i64> next = timezone.next_transition(z, 1710054000);
    check.that(next is some && next.unwrap() == 1730613600, "rule: the next transition");
    object.release(z);
    u64 j = timezone.from_rule_text(n, "<+0330>-3:30<+0430>,J79/24,J263/24");
    check.that(j != 0 && timezone.local_at(j, 1700000000).offset == 12600, "rule: quoted names, minutes, Julian days, hour 24");
    if (j != 0) object.release(j);
    // The southern hemisphere: daylight time spans the new year.
    u64 lh = timezone.from_rule_text(n, "<+1030>-10:30<+11>-11,M10.1.0,M4.1.0");
    check.that(lh != 0 && timezone.local_at(lh, 1704067200).dst && !timezone.local_at(lh, 1719792000).dst,
               "rule: southern daylight time in January, not in July");
    if (lh != 0) object.release(lh);
    // Jn never counts February 29: J60 is March 1 in 2024 too.
    u64 jl = timezone.from_rule_text(n, "XST3XDT,J60/0,J300/0");
    check.that(jl != 0 && !timezone.local_at(jl, 1709261999).dst && timezone.local_at(jl, 1709262000).dst, "rule: J60 in a leap year");
    if (jl != 0) object.release(jl);
    u64 s = timezone.from_rule_text(n, "JST-9");
    check.that(s != 0 && timezone.local_at(s, 0).offset == 32400 && timezone.next_transition(s, 0).is_none(), "rule: no daylight time");
    if (s != 0) object.release(s);
    str[9] bad = {"", "E5", "EST", "EST5EDT,M13.1.0,M11.1.0", "EST5EDT,M3.6.0,M11.1.0", "EST5EDT,M3.2.7,M11.1.0",
                  "EST5EDT,M3.2.0", "EST25", "EST5EDT,J0,J100"};
    bool refused = true;
    for (usize i = 0; i < 9; i++) {
        u64 b = timezone.from_rule_text(n, bad[i]);
        if (b != 0) { refused = false; object.release(b); }
    }
    check.that(refused, "rule: short names, bad months, weeks and days, a missing end, offsets over 24 hours and J0 are refused");

    // A version 1 file made here: its first transition (at 1000) is real,
    // and the one at 2000 changes only the abbreviation.
    u8[128] f = {};
    usize k = 0;
    f[0] = u8('T'); f[1] = u8('Z'); f[2] = u8('i'); f[3] = u8('f');
    u32[6] counts = {0, 0, 0, 3, 3, 12};
    for (usize i = 0; i < 6; i++) put32(&mut f, 20 + i * 4, counts[i]);
    k = 44;
    u32[3] at = {1000, 2000, 3000};
    for (usize i = 0; i < 3; i++) { put32(&mut f, k, at[i]); k += 4; }
    f[k] = 1; f[k + 1] = 2; f[k + 2] = 0;
    k += 3;
    u32[3] offs = {3600, 7200, 7200};
    for (usize i = 0; i < 3; i++) {
        put32(&mut f, k, offs[i]);
        f[k + 4] = 0;
        f[k + 5] = u8(i * 4);
        k += 6;
    }
    str abbrs = "AAA\0BBB\0CCC\0";
    for (usize i = 0; i < 12; i++) { unsafe { f[k + i] = abbrs.as_ptr()[i]; } }
    k += 12;
    u64 fd = cfdata.quasar_CFDataCreate(0, u64(addr(&f[0])), i64(k));
    u64 fz = timezone.from_data(n, fd);
    check.that(fz != 0, "tzif: a hand-made version 1 file");
    if (fz != 0) {
        check.that(timezone.local_at(fz, 0).offset == 3600 && timezone.local_at(fz, 1000).offset == 7200,
                   "tzif: type 0 before the first transition");
        optional<i64> nx = timezone.next_transition(fz, 1500);
        check.that(nx is some && nx.unwrap() == 3000, "tzif: a transition that changes nothing is skipped");
        object.release(fz);
    }
    object.release(fd);
    object.release(n);

    check.that(timezone.safe_name("Europe/Berlin") && timezone.safe_name("Etc/GMT+5"), "zone names: relative paths");
    check.that(!timezone.safe_name("../etc/passwd") && !timezone.safe_name("/etc/localtime") && !timezone.safe_name("a/../b")
                   && !timezone.safe_name("") && !timezone.safe_name("a b"), "zone names: .., absolute paths, empty and spaces are refused");
}

// The calendar (F2b), in UTC and in a POSIX-rule zone.
f64 at_unix(i64 t) { return f64(t - civil.SINCE_1970); }

void test_calendar() {
    u64 n = string.from_str("UTC");
    u64 utc = timezone.from_rule_text(n, "UTC0");
    object.release(n);
    u64 c = calendar.make("gregorian", utc);
    check.that(c != 0 && calendar.first_weekday(c) == 1 && calendar.min_days(c) == 1, "calendar: gregorian, Sunday, 1 day");
    check.that(calendar.make("hebrew", utc) == 0, "calendar: unknown identifiers are refused");
    calendar.Parts p = calendar.decompose(c, at_unix(951782400));
    check.that(p.v[calendar.YEAR] == 2000 && p.v[calendar.MONTH] == 2 && p.v[calendar.DAY] == 29 && p.v[calendar.WEEKDAY] == 3 &&
                   p.v[calendar.DAY_OF_YEAR] == 60, "calendar: 2000-02-29 is a Tuesday, day 60");
    // Lenient composing: 2023-14-00 is 2024-01-31.
    calendar.Parts q = calendar.undefined_parts();
    q.v[calendar.YEAR] = 2023;
    q.v[calendar.MONTH] = 14;
    q.v[calendar.DAY] = 0;
    optional<f64> t = calendar.compose(c, &q);
    check.that(t is some && t.unwrap() == at_unix(1706659200), "calendar: month 14, day 0");
    q.v[calendar.YEAR] = 100000000000;
    check.that(calendar.compose(c, &q).is_none(), "calendar: a huge year is refused");
    // Month ends.
    calendar.Parts d = calendar.zero_parts();
    d.v[calendar.MONTH] = 1;
    check.that(calendar.add(c, at_unix(1706659200), &d) == at_unix(1709164800), "calendar: January 31 + 1 month = February 29");
    d.v[calendar.MONTH] = 0;
    d.v[calendar.YEAR] = 1;
    check.that(calendar.add(c, at_unix(1709164800), &d) == at_unix(1740700800), "calendar: February 29 + 1 year = February 28");
    // Differences.
    calendar.Parts x = calendar.difference(c, at_unix(1706659200), at_unix(1709251200),
                                           calendar.unit_of(calendar.MONTH) | calendar.unit_of(calendar.DAY));
    check.that(x.v[calendar.MONTH] == 1 && x.v[calendar.DAY] == 1, "calendar: January 31 to March 1 is 1 month 1 day");
    calendar.Parts y = calendar.difference(c, at_unix(1709251200), at_unix(1706659200), calendar.unit_of(calendar.DAY));
    check.that(y.v[calendar.DAY] == -30, "calendar: backwards differences are negative");
    // Ranges and ordinality.
    calendar.Span r = calendar.range(c, calendar.unit_of(calendar.DAY), calendar.unit_of(calendar.MONTH), at_unix(-2206310400));
    check.that(r.loc == 1 && r.len == 28, "calendar: February 1900 has 28 days");
    check.that(calendar.range(c, calendar.unit_of(calendar.YEAR), calendar.unit_of(calendar.DAY), 0.0).len == 0, "calendar: unsupported ranges");
    check.that(calendar.ordinality(c, calendar.unit_of(calendar.DAY), calendar.unit_of(calendar.YEAR), at_unix(1735603200)) == 366,
               "calendar: December 31 2024 is day 366");
    // Weeks: ISO 8601 and US.
    u64 iso = calendar.make("iso8601", utc);
    calendar.Parts w = calendar.decompose(iso, at_unix(1609459200));
    check.that(w.v[calendar.WEEK_OF_YEAR] == 53 && w.v[calendar.YEAR_FOR_WEEK] == 2020, "calendar: 2021-01-01 is ISO week 53 of 2020");
    calendar.Parts us = calendar.decompose(c, at_unix(1609459200));
    check.that(us.v[calendar.WEEK_OF_YEAR] == 1 && us.v[calendar.YEAR_FOR_WEEK] == 2021, "calendar: and US week 1 of 2021");
    check.that(calendar.ordinality(iso, calendar.unit_of(calendar.DAY), calendar.unit_of(calendar.WEEK_OF_YEAR), at_unix(1735603200)) == 2,
               "calendar: a Tuesday is day 2 of an ISO week");
    check.that(!calendar.set_first_weekday(c, 0) && !calendar.set_first_weekday(c, 8) && !calendar.set_min_days(c, 0) &&
                   calendar.set_first_weekday(c, 2) && calendar.first_weekday(c) == 2, "calendar: weekdays outside 1-7 are refused");
    // A rule zone: skipped and repeated local times.
    u64 rn = string.from_str("rule");
    u64 ny = timezone.from_rule_text(rn, "EST5EDT,M3.2.0,M11.1.0");
    object.release(rn);
    check.that(calendar.to_utc(ny, 1710037800, none) == 1710055800, "calendar: 02:30 skipped gives 03:30 EDT");
    check.that(calendar.to_utc(ny, 1730597400, none) == 1730611800, "calendar: 01:30 repeated gives the first (EDT)");
    check.that(calendar.to_utc(ny, 1730597400, some(-18000)) == 1730615400, "calendar: or the preferred offset (EST)");
    object.release(ny);
    object.release(iso);
    object.release(c);
    object.release(utc);
}

// Canonical form of t (sep "_" or "-"), or "" when refused.
bool canon_is(str<'static> t, u8 sep, str want) {
    u64 c = locale.canonical_text(t, sep);
    if (c == 0) return want.len == 0;
    bool ok = text_is(c, want);
    object.release(c);
    return ok;
}

void test_locale() {
    check.that(canon_is("EN-us", u8('_'), "en_US") && canon_is("zh-hant-tw", u8('_'), "zh_Hant_TW") &&
                   canon_is("es_419", u8('_'), "es_419") && canon_is("en_US", u8('-'), "en-US"),
               "locale: case and separators are canonical");
    check.that(canon_is("sr-latn-rs@CALENDAR=gregorian", u8('_'), "sr_Latn_RS@calendar=gregorian"), "locale: keyword names are lower case");
    check.that(canon_is("sr_RS@calendar=gregorian", u8('-'), "sr-RS"), "locale: language identifiers drop keywords");
    check.that(canon_is("en__posix", u8('_'), "en__POSIX") && canon_is("root", u8('_'), "root"), "locale: variants with no region");
    str<'static>[10] bad = {"", "e", "english", "1x", "en_", "_US", "en__", "en US", "en@a=b c", "en_US_x!"};
    bool refused = true;
    for (usize i = 0; i < 10; i++) {
        if (locale.canonical_text(bad[i], u8('_')) != 0) refused = false;
    }
    check.that(refused, "locale: malformed identifiers are refused");
    optional<locale.Parts> p = locale.split("zh_Hant_TW_x1@collation=stroke");
    check.that(p is some && base.same(p.unwrap().language, "zh") && base.same(p.unwrap().script, "Hant") && base.same(p.unwrap().region, "TW") &&
                   base.same(p.unwrap().variant, "x1") && base.same(p.unwrap().keywords, "collation=stroke"),
               "locale: the parts of an identifier");
    optional<locale.Parts> n = locale.split("de_276");
    check.that(n is some && base.same(n.unwrap().region, "276") && base.same(n.unwrap().script, ""), "locale: numeric regions");
    u64 us = locale.make_owned(string.from_str("en_US"));
    u64 de = locale.make_owned(string.from_str("de_DE"));
    check.that(!locale.metric(us) && locale.metric(de), "locale: the US does not use the metric system");
    check.that(text_is(locale.value(de, locale.K_COUNTRY), "DE") && text_is(locale.value(de, locale.K_LANGUAGE), "de") &&
                   locale.value(de, locale.K_SCRIPT) == 0 && locale.value(de, locale.K_VARIANT) == 0,
               "locale: language, country, no script or variant");
    u64 other = string.from_str("x");
    check.that(locale.key_index(locale.key(locale.K_COUNTRY)) == locale.K_COUNTRY && locale.key_index(other) == locale.KEYS,
               "locale: key lookup");
    object.release(other);
    object.release(us);
    object.release(de);
}

// The absolute string of ref resolved against base_text.
bool resolves(u64 b, str<'static> ref, str want) {
    u64 u = url.from_text(ref, b);
    if (u == 0) return false;
    buf.Buf o = buf.make();
    url.absolute_into(u, &mut o);
    bool ok = base.same(buf.view(&o), want);
    buf.release(&mut o);
    object.release(u);
    return ok;
}

void test_url() {
    u64 b = url.from_text("http://a/b/c/d;p?q", 0);
    check.that(b != 0, "url: the RFC 3986 base parses");
    // RFC 3986 §5.4.1, normal examples.
    str<'static>[23] nref = {"g:h", "g", "./g", "g/", "/g", "//g", "?y", "g?y", "#s", "g#s", "g?y#s", ";x", "g;x", "g;x?y#s", "", ".",
                             "./", "..", "../", "../g", "../..", "../../", "../../g"};
    str<'static>[23] nwant = {"g:h", "http://a/b/c/g", "http://a/b/c/g", "http://a/b/c/g/", "http://a/g", "http://g", "http://a/b/c/d;p?y",
                              "http://a/b/c/g?y", "http://a/b/c/d;p?q#s", "http://a/b/c/g#s", "http://a/b/c/g?y#s", "http://a/b/c/;x",
                              "http://a/b/c/g;x", "http://a/b/c/g;x?y#s", "http://a/b/c/d;p?q", "http://a/b/c/", "http://a/b/c/",
                              "http://a/b/", "http://a/b/", "http://a/b/g", "http://a/", "http://a/", "http://a/g"};
    u32 bad = 0;
    for (usize i = 0; i < 23; i++) {
        if (!resolves(b, nref[i], nwant[i])) bad++;
    }
    check.that(bad == 0, "url: RFC 3986 §5.4.1 normal examples");
    // §5.2.3: a base with an authority and an empty path merges as "/".
    u64 bare = url.from_text("http://h", 0);
    check.that(resolves(bare, "g", "http://h/g") && resolves(bare, "./x/../y", "http://h/y"), "url: merging with an empty base path");
    object.release(bare);
    // Percent-encoding: a surrogate pair is one scalar; an unpaired one is refused.
    u16[3] pair = {0x61, 0xd83d, 0xde00};
    u64 ps = 0;
    unsafe { ps = string.from_units(u64(addr(&pair[0])), 3); }
    u64 pe = url.encode_allowed(ps, url.url_set(url.SET_PATH));
    buf.Buf pb = buf.make();
    if (pe != 0) string.utf8(pe, &mut pb);
    check.that(pe != 0 && base.same(buf.view(&pb), "a%F0%9F%98%80"), "url: a surrogate pair encodes as one scalar");
    buf.release(&mut pb);
    if (pe != 0) object.release(pe);
    object.release(ps);
    u64 lone = 0;
    unsafe { lone = string.from_units(u64(addr(&pair[0])), 2); }
    check.that(url.encode_allowed(lone, url.url_set(url.SET_PATH)) == 0, "url: an unpaired surrogate is not encoded");
    object.release(lone);
    // CFURL equality: the strings and the bases (none equals only none).
    u64 rel = url.from_text("g", b);
    u64 alone = url.from_text("g", 0);
    u64 rel2 = url.from_text("g", b);
    check.that(!object.equal(rel, alone) && !object.equal(alone, rel) && object.equal(rel, rel2), "url: equality compares the bases");
    object.release(rel);
    object.release(alone);
    object.release(rel2);
    // §5.4.2, abnormal examples.
    str<'static>[19] aref = {"../../../g", "../../../../g", "/./g", "/../g", "g.", ".g", "g..", "..g", "./../g", "./g/.", "g/./h", "g/../h",
                             "g;x=1/./y", "g;x=1/../y", "g?y/./x", "g?y/../x", "g#s/./x", "g#s/../x", "http:g"};
    str<'static>[19] awant = {"http://a/g", "http://a/g", "http://a/g", "http://a/g", "http://a/b/c/g.", "http://a/b/c/.g", "http://a/b/c/g..",
                              "http://a/b/c/..g", "http://a/b/g", "http://a/b/c/g/", "http://a/b/c/g/h", "http://a/b/c/h", "http://a/b/c/g;x=1/y",
                              "http://a/b/c/y", "http://a/b/c/g?y/./x", "http://a/b/c/g?y/../x", "http://a/b/c/g#s/./x", "http://a/b/c/g#s/../x",
                              "http:g"};
    bad = 0;
    for (usize i = 0; i < 19; i++) {
        if (!resolves(b, aref[i], awant[i])) bad++;
    }
    check.that(bad == 0, "url: RFC 3986 §5.4.2 abnormal examples");
    object.release(b);
    // Refused references.
    str<'static>[10] refused = {"http://a b", "%zz", "a%2", "1http:x", ":x", "http://[::1", "http://h:8a/", "a]b", "x#y#z", "a:b/c:d e"};
    bool all = true;
    for (usize i = 0; i < 10; i++) {
        if (url.parse(refused[i]).is_some()) all = false;
    }
    check.that(all, "url: malformed references are refused");
    check.that(url.parse("a:b").is_some() && url.parse("").is_some() && url.parse("x/y:z").is_some(), "url: odd but valid references");
    // Parts.
    u64 u = url.from_text("http://us%20er:pw@[::1]:8080/p/a%20b/?q=1#f", 0);
    check.that(u != 0 && text_is(url.part(u, url.P_HOST, true), "::1") && url.port(u) == 8080 &&
                   text_is(url.part(u, url.P_USER, true), "us er") && text_is(url.part(u, url.P_PASSWORD, true), "pw") &&
                   text_is(url.part(u, url.P_PATH, true), "/p/a b") && text_is(url.part(u, url.P_QUERY, true), "q=1") &&
                   text_is(url.part(u, url.P_FRAGMENT, true), "f") && url.has_directory_path(u),
               "url: the parts of a URL, decoded where NSURL decodes them");
    object.release(u);
    u64 bad_utf8 = url.from_text("http://h/%FF", 0);
    check.that(bad_utf8 != 0 && url.part(bad_utf8, url.P_PATH, true) == 0, "url: a path that is not UTF-8 once decoded has no path string");
    object.release(bad_utf8);
    // File URLs.
    u64 f = url.file_url("/tmp/a b/c#d", 0);
    buf.Buf o = buf.make();
    url.absolute_into(f, &mut o);
    check.that(base.same(buf.view(&o), "file:///tmp/a%20b/c%23d"), "url: file URLs escape what a path may not hold");
    buf.release(&mut o);
    buf.Buf fp = buf.make();
    check.that(url.file_path_into(f, &mut fp) && base.same(buf.view(&fp), "/tmp/a b/c#d"), "url: and give the path back");
    buf.release(&mut fp);
    object.release(f);
    u64 d = url.file_url("/", -1);
    check.that(d != 0 && url.has_directory_path(d), "url: the root is a directory");
    object.release(d);
}


slice<const u8> bytes_of(str<'static> t) { unsafe { return slice_from_raw(t.as_ptr(), t.len); } }
// The value for key in CF dictionary d.
u64 get(u64 d, str<'static> key) {
    u64 k = string.from_str(key);
    u64 v = dictionary.quasar_CFDictionaryGetValue(d, k);
    object.release(k);
    return v;
}
bool utf8_is(u64 s, str want) {
    if (s == 0 || !string.is_string(s)) return false;
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    bool r = base.same(buf.view(&b), want);
    buf.release(&mut b);
    return r;
}
bool refused(str<'static> t) {
    plist.Doc d = plist.read_xml(bytes_of(t));
    return !d.ok && d.error.len > 0;
}

void test_plist() {
    str<'static> doc = "\xef\xbb\xbf<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<!-- a comment -->\n<plist version=\"1.0\">\n<dict>\n  <key>Name</key><string>a &lt;b&gt; &amp; &quot;c&quot; &apos;d&apos; &#65;&#x42;&#233;&#x1F600;</string>\n  <key>Cdata</key><string><![CDATA[x<y>&z]]> tail</string>\n  <key>Int</key><integer> -42 </integer>\n  <key>Hex</key><integer>0x1F</integer>\n  <key>Max</key><integer>9223372036854775807</integer>\n  <key>Min</key><integer>-9223372036854775808</integer>\n  <key>Big</key><integer>18446744073709551615</integer>\n  <key>Real</key><real>-2.5e3</real>\n  <key>Inf</key><real>-inf</real>\n  <key>T</key><true/>\n  <key>F</key><false></false>\n  <key>Epoch</key><date>2001-01-01T00:00:00Z</date>\n  <key>Unix</key><date>1970-01-01T00:00:00Z</date>\n  <key>Leap</key><date>2024-02-29T12:30:45Z</date>\n  <key>Blob</key><data>\n  aGVs\n  bG8=\n  </data>\n  <key>List</key><array><string>one</string><integer>2</integer><array/><dict/></array>\n  <key>Empty</key><string/>\n  <key>Dup</key><string>first</string>\n  <key>Dup</key><string>second</string>\n  <key/><string>empty key</string>\n</dict>\n</plist>\n";
    plist.Doc d = plist.read_xml(bytes_of(doc));
    check.that(d.ok, "plist: a document with every type reads");
    check.that(plist.kind(&d, d.root) == plist.T_DICT && plist.count(&d, d.root) == 20, "plist: the top dictionary has 20 pairs");
    str<'static> why = "";
    usize at = 0;
    u64 v = cfplist.from_xml(bytes_of(doc), &mut why, &mut at);
    check.that(v != 0 && base.type_of(v) == base.TYPE_DICTIONARY && dictionary.count(v) == 19, "plist: as CF, a repeated key keeps one entry");
    check.that(utf8_is(get(v, "Name"), "a <b> & \"c\" 'd' AB\xc3\xa9\xf0\x9f\x98\x80"), "plist: entities and character references");
    check.that(utf8_is(get(v, "Cdata"), "x<y>&z tail"), "plist: CDATA");
    check.that(number.int_value(get(v, "Int")) == -42 && number.int_value(get(v, "Hex")) == 31, "plist: integers with spaces, signs and hex");
    check.that(number.int_value(get(v, "Max")) == 9223372036854775807 && number.int_value(get(v, "Min")) == -9223372036854775807 - 1,
               "plist: the 64-bit limits");
    check.that(number.is_float(get(v, "Big")) && number.float_value(get(v, "Big")) > 1.8e19, "plist: an unsigned value above i64 as a double");
    check.that(number.float_value(get(v, "Real")) == -2500.0 && number.float_value(get(v, "Inf")) < -1.0e308, "plist: reals");
    check.that(get(v, "T") == number.true_obj() && get(v, "F") == number.false_obj(), "plist: booleans");
    check.that(date.time(get(v, "Epoch")) == 0.0 && date.time(get(v, "Unix")) == -978307200.0 &&
               date.time(get(v, "Leap")) == 730902645.0, "plist: dates");
    u64 blob = get(v, "Blob");
    check.that(cfdata.length(blob) == 5 && base.load8(cfdata.bytes(blob)) == u8('h') && base.load8(cfdata.bytes(blob) + 4) == u8('o'),
               "plist: base64 data with line breaks");
    u64 list = get(v, "List");
    check.that(array.count(list) == 4 && utf8_is(array.value(list, 0), "one") && array.count(array.value(list, 2)) == 0 &&
               dictionary.count(array.value(list, 3)) == 0, "plist: arrays and empty containers");
    check.that(utf8_is(get(v, "Empty"), "") && utf8_is(get(v, "Dup"), "second") && utf8_is(get(v, ""), "empty key"),
               "plist: empty strings, the last of a repeated key, an empty key");
    if (v != 0) object.release(v);

    // A plain top-level value.
    plist.Doc one = plist.read_xml(bytes_of("<plist><integer>7</integer></plist>"));
    check.that(one.ok && plist.kind(&one, one.root) == plist.T_INTEGER && plist.integer(&one, one.root) == 7, "plist: a top-level integer");

    // Malformed and hostile documents are refused with a reason.
    str<'static>[34] bad = {
        "", "<dict></dict>", "bplist00", "<plist></plist>", "<plist><dict></plist>", "<plist><string>x</plist>",
        "<plist><string>a</string></plist> trailing", "<plist><dict><string>v</string></dict></plist>",
        "<plist><dict><key>k</key></dict></plist>", "<plist><dict><key>k</key><key>j</key></dict></plist>",
        "<plist><array><key>k</key></array></plist>", "<plist><integer>12x</integer></plist>", "<plist><integer></integer></plist>",
        "<plist><integer>18446744073709551616</integer></plist>", "<plist><integer>-9223372036854775809</integer></plist>",
        "<plist><real>1.2.3</real></plist>", "<plist><real>e5</real></plist>", "<plist><date>2001-02-29T00:00:00Z</date></plist>",
        "<plist><date>2001-01-01 00:00:00</date></plist>", "<plist><data>a$==</data></plist>", "<plist><data>aGVsbG8=x</data></plist>",
        "<plist><string>&bogus;</string></plist>", "<plist><string>&#0;</string></plist>", "<plist><string>&#xD800;</string></plist>",
        "<plist><string>&#x110000;</string></plist>", "<plist><string>a & b</string></plist>", "<plist><unknown/></plist>",
        "<plist><string><![CDATA[x</string></plist>", "<!DOCTYPE x [<!ENTITY e \"y\">]><plist><string>&e;</string></plist>",
        "<plist><!-- open <string/></plist>", "<plist><string>a</strin></plist>", "<plist><true>x</true></plist>",
        "<plist><data>a</data></plist>", "<plist><string>a</strinG></plist>"};
    u32 accepted = 0;
    for (usize i = 0; i < 34; i++) {
        if (!refused(bad[i])) accepted++;
    }
    check.that(accepted == 0, "plist: 34 malformed documents are refused");
    plist.Doc located = plist.read_xml(bytes_of("<plist>\n<dict>\n<key>k</key>\n<integer>z</integer>\n</dict></plist>"));
    check.that(!located.ok && located.error_at == 28 && base.same(located.error, "a malformed <integer>"), "plist: the error names the place");

    // Nesting: 200 levels read, 300 are refused (no unbounded recursion).
    buf.Buf deep = buf.make();
    buf.text(&mut deep, "<plist>");
    for (u32 i = 0; i < 200; i++) buf.text(&mut deep, "<array>");
    for (u32 i = 0; i < 200; i++) buf.text(&mut deep, "</array>");
    buf.text(&mut deep, "</plist>");
    plist.Doc ok200 = plist.read_xml(bytes_of(buf.view(&deep)));
    deep.len = 0;
    buf.text(&mut deep, "<plist>");
    for (u32 i = 0; i < 300; i++) buf.text(&mut deep, "<array>");
    for (u32 i = 0; i < 300; i++) buf.text(&mut deep, "</array>");
    buf.text(&mut deep, "</plist>");
    plist.Doc bad300 = plist.read_xml(bytes_of(buf.view(&deep)));
    check.that(ok200.ok && !bad300.ok && base.same(bad300.error, "nesting deeper than 256"), "plist: nesting is limited to 256");
    buf.release(&mut deep);

    // Strings must be UTF-8 for CF.
    u64 latin = cfplist.from_xml(bytes_of("<plist><string>\xe9</string></plist>"), &mut why, &mut at);
    check.that(latin == 0 && base.same(why, "a string that is not UTF-8"), "plist: a string that is not UTF-8 gives no object");
    check.that(refused("<plist><string>\xed\xa0\x80</string></plist>") && refused("<plist><string>\xc0\x80</string></plist>") &&
               refused("<plist><dict><key>\xf4\x90\x80\x80</key><true/></dict></plist>") && refused("<plist><string>\xe2\x82</string></plist>"),
               "plist: surrogates, overlong forms, values above U+10FFFF and cut sequences are not UTF-8");
}

// ---- F4a: the binary and OpenStep formats, the writers, CFPropertyList ----

bool same_bytes(slice<const u8> a, slice<const u8> b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) {
        if (a[i] != b[i]) return false;
    }
    return true;
}
slice<const u8> buf_bytes(const buf.Buf& b) { unsafe { return slice_from_raw(ptr_from_addr::<u8>(usize(b->p)), b->len); } }
// A binary property list: "bplist00", objects, the 1-byte offsets offs,
// and a trailer (1-byte offsets and references, top object 0).
buf.Buf bp(str<'static> objects, str<'static> offs) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "bplist00");
    buf.text(&mut b, objects);
    usize table = b.len;
    buf.text(&mut b, offs);
    for (u32 k = 0; k < 6; k++) buf.byte(&mut b, 0);
    buf.byte(&mut b, 1);
    buf.byte(&mut b, 1);
    for (u32 k = 0; k < 7; k++) buf.byte(&mut b, 0);
    buf.byte(&mut b, u8(offs.len));
    for (u32 k = 0; k < 8; k++) buf.byte(&mut b, 0);
    for (u32 k = 0; k < 7; k++) buf.byte(&mut b, 0);
    buf.byte(&mut b, u8(table));
    return b;
}
// Sets byte k from the end (1 = the last) of b.
void patch_end(buf.Buf& b, usize k, u8 v) { base.store8(b->p + u64(b->len - k), v); }
bool bin_refused(buf.Buf& b, str want) {
    plist.Doc d = plist.read_binary(buf_bytes(b));
    bool r = !d.ok && (want.len == 0 || base.same(d.error, want));
    buf.release(b);
    return r;
}
// Binary plist src with its offset table rewritten in w-byte entries.
buf.Buf widen(slice<const u8> src, usize w) {
    usize tr = src.len - 32;
    usize osz = usize(src[tr + 6]);
    usize n = usize(src[tr + 15]);
    usize table = usize(src[tr + 31]);
    buf.Buf b = buf.make();
    for (usize i = 0; i < table; i++) buf.byte(&mut b, src[i]);
    for (usize i = 0; i < n; i++) {
        u64 v = 0;
        for (usize k = 0; k < osz; k++) v = (v << 8) | u64(src[table + i * osz + k]);
        for (usize k = w; k > 0; k--) buf.byte(&mut b, u8((v >> (8 * u64(k - 1))) & 0xff));
    }
    for (usize k = 0; k < 32; k++) buf.byte(&mut b, src[tr + k]);
    base.store8(b.p + u64(b.len - 26), u8(w));
    return b;
}

// {"a": 1, "b": "xé", "c": [true, 2.25, <7a7a>], "d": 2001-01-01} from
// Python's plistlib (an independent writer).
str<'static> plistlib_B() { return "bplist00\xd4\x01\x02\x03\x04\x05\x06\x07\x0bQaQbQcQd\x10\x01b\x00x\x00\xe9\xa3\x08\x09\x0a\x09#@\x02\x00\x00\x00\x00\x00\x00Bzz3\x00\x00\x00\x00\x00\x00\x00\x00\x08\x11\x13\x15\x17\x19\x1b $%.1\x00\x00\x00\x00\x00\x00\x01\x01\x00\x00\x00\x00\x00\x00\x00\x0c\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00:"; }
// Every type, shared objects ("hello", -5), a UTF-16 string, a 128-bit
// unsigned integer, plistlib again.
str<'static> plistlib_A() { return "bplist00\xdf\x10\x11\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f\x10\x11\x12\x13\x14\x15\x16\x17\x18\x19\x1a\x1b\x1f !\x22#$%UasciiSbigTdataTdateUemptyQfSi64TlongSnegVnestedTrealVsharedQtSu16Su32Ru8Uutf16Uhello\x14\x00\x00\x00\x00\x00\x00\x00\x00\xff\xff\xff\xff\xff\xff\xff\xffC\x00\x01\xff3A\xc5\xc8X:\x80\x00\x00\xd0\x08\x13\x00\x00\x01\x00\x00\x00\x00\x00_\x10\x14abcdefghijklmnopqrst\x13\xff\xff\xff\xff\xff\xff\xff\xfb\xd1\x1c\x1dQk\xa1\x1e\xa0#?\xf8\x00\x00\x00\x00\x00\x00\xa3\x12\x12\x1a\x09\x11\xff\xff\x12\xff\xff\xff\xff\x10\xffc\x00\xe9\xd8=\xde\x00\x08-37<AGIMRV]bikosv|\x82\x93\x97\xa0\xa1\xa2\xab\xc2\xcb\xce\xd0\xd2\xd3\xdc\xe0\xe1\xe4\xe9\xeb\x00\x00\x00\x00\x00\x00\x01\x01\x00\x00\x00\x00\x00\x00\x00&\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xf2"; }

// A document with every type, for the round trips.
u64 every_type(plist.Doc& d) {
    Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
    items.push(plist.add_string(d, bytes_of("plain")));
    items.push(plist.add_string(d, bytes_of("<a & b> \xc3\xa9\xf0\x9f\x98\x80")));
    items.push(plist.add_string(d, bytes_of("")));
    items.push(plist.add_integer(d, -9223372036854775807 - 1));
    items.push(plist.add_integer(d, 300));
    items.push(plist.add_integer(d, 70000));
    items.push(plist.add_integer(d, 5000000000));
    items.push(plist.add_unsigned(d, 18446744073709551615));
    items.push(plist.add_real(d, 0.1));
    items.push(plist.add_real(d, 3.141592653589793));
    items.push(plist.add_real(d, -1.0e300));
    items.push(plist.add_real(d, 1.0 / 0.0));
    items.push(plist.add_bool(d, true));
    items.push(plist.add_bool(d, false));
    items.push(plist.add_date(d, 730902645.0));
    items.push(plist.add_date(d, -978307200.0));
    items.push(plist.add_uid(d, 7));
    buf.Buf blob = buf.make();
    for (u32 i = 0; i < 100; i++) buf.byte(&mut blob, u8((i * 7) & 0xff));
    items.push(plist.add_data(d, buf_bytes(&blob)));
    buf.release(&mut blob);
    items.push(plist.add_data(d, bytes_of("")));
    items.push(plist.add_array(d, items.as_slice().sub(0, 0)));
    items.push(plist.add_dict(d, items.as_slice().sub(0, 0)));
    u64 pairs_k = plist.add_string(d, bytes_of("list"));
    u64 list = plist.add_array(d, items.as_slice());
    u64 k2 = plist.add_string(d, bytes_of("n"));
    u64 v2 = plist.add_integer(d, -1);
    u64[4] pairs = {pairs_k, list, k2, v2};
    return plist.add_dict(d, &pairs);
}

void test_plist_formats() {
    // plistlib's binary output reads, and Quasar writes the same bytes.
    plist.Doc b = plist.read_binary(bytes_of(plistlib_B()));
    check.that(b.ok && plist.kind(&b, b.root) == plist.T_DICT && plist.count(&b, b.root) == 4, "bplist: plistlib's output reads");
    Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&b, b.root, &mut out);
    check.that(same_bytes(out.as_slice(), bytes_of(plistlib_B())), "bplist: Quasar writes the bytes plistlib wrote");
    // Offsets of 1, 2, 4 and 8 bytes read the same.
    u32 widths_ok = 0;
    for (usize w = 1; w <= 8; w = w * 2) {
        buf.Buf wide = widen(bytes_of(plistlib_B()), w);
        plist.Doc r = plist.read_binary(buf_bytes(&wide));
        Vec<u8, Heap> again = Vec::<u8, Heap>.with(Heap.new());
        if (r.ok) plist.write_binary(&r, r.root, &mut again);
        if (r.ok && same_bytes(again.as_slice(), bytes_of(plistlib_B()))) widths_ok++;
        buf.release(&mut wide);
    }
    check.that(widths_ok == 4, "bplist: offsets of 1, 2, 4 and 8 bytes");

    // Every type through CF, with shared objects read once.
    str<'static> why = "";
    usize at = 0;
    i64 format = 0;
    u64 v = cfplist.from_bytes(bytes_of(plistlib_A()), cfplist.IMMUTABLE, &mut format, &mut why, &mut at);
    check.that(v != 0 && format == cfplist.FORMAT_BINARY && dictionary.count(v) == 17, "bplist: every type reads as CF");
    check.that(utf8_is(get(v, "ascii"), "hello") && utf8_is(get(v, "utf16"), "\xc3\xa9\xf0\x9f\x98\x80") &&
               utf8_is(get(v, "long"), "abcdefghijklmnopqrst"), "bplist: ASCII, UTF-16 and long strings");
    check.that(number.int_value(get(v, "neg")) == -5 && number.int_value(get(v, "u8")) == 255 && number.int_value(get(v, "u16")) == 65535 &&
               number.int_value(get(v, "u32")) == 4294967295 && number.int_value(get(v, "i64")) == 1099511627776,
               "bplist: integers of 1, 2, 4 and 8 bytes");
    check.that(number.is_float(get(v, "big")) && number.float_value(get(v, "big")) > 1.8e19, "bplist: a 128-bit unsigned integer");
    check.that(number.float_value(get(v, "real")) == 1.5 && date.time(get(v, "date")) == 730902645.0, "bplist: reals and dates");
    check.that(get(v, "t") == number.true_obj() && get(v, "f") == number.false_obj(), "bplist: booleans");
    u64 dat = get(v, "data");
    check.that(cfdata.length(dat) == 3 && base.load8(cfdata.bytes(dat) + 2) == 0xff, "bplist: data");
    u64 shared = get(v, "shared");
    check.that(array.count(shared) == 3 && array.value(shared, 0) == array.value(shared, 1) && array.value(shared, 0) == get(v, "ascii"),
               "bplist: an object several containers share is read once");
    u64 nested = get(v, "nested");
    check.that(dictionary.count(get(v, "empty")) == 0 && array.count(array.value(get(nested, "k"), 0)) == 0, "bplist: nested and empty containers");
    // Mutable containers and leaves.
    u64 m = cfplist.from_bytes(bytes_of(plistlib_A()), cfplist.MUTABLE_CONTAINERS, &mut format, &mut why, &mut at);
    check.that(m != 0 && (base.flags(m) & base.MUTABLE) != 0 && (base.flags(get(m, "shared")) & base.MUTABLE) != 0 &&
               !string.is_mutable(get(m, "ascii")), "bplist: mutable containers");
    u64 ml = cfplist.from_bytes(bytes_of(plistlib_A()), cfplist.MUTABLE_CONTAINERS_AND_LEAVES, &mut format, &mut why, &mut at);
    u64 ms = ml == 0 ? 0 : get(ml, "shared");
    check.that(ml != 0 && string.is_mutable(get(ml, "ascii")) && (base.flags(get(ml, "data")) & base.MUTABLE) != 0 &&
               array.value(ms, 0) != array.value(ms, 1), "bplist: mutable leaves, a copy for each place");
    check.that(object.equal(v, m) && object.equal(v, ml), "bplist: the three options give equal objects");

    // CFPropertyList's functions: write and read back in both formats.
    u64 xml = cfplist.quasar_CFPropertyListCreateData(0, v, cfplist.FORMAT_XML, 0, 0);
    u64 bin = cfplist.quasar_CFPropertyListCreateData(0, v, cfplist.FORMAT_BINARY, 0, 0);
    u64 e = 0;
    u64 fmt = 0;
    u64 vx = xml == 0 ? 0 : cfplist.quasar_CFPropertyListCreateWithData(0, xml, 0, u64(addr(&mut fmt)), u64(addr(&mut e)));
    check.that(vx != 0 && fmt == 100 && e == 0 && object.equal(v, vx), "CFPropertyList: an XML round trip gives an equal object");
    fmt = 0;
    u64 vb = bin == 0 ? 0 : cfplist.quasar_CFPropertyListCreateWithData(0, bin, 0, u64(addr(&mut fmt)), u64(addr(&mut e)));
    check.that(vb != 0 && fmt == 200 && object.equal(v, vb), "CFPropertyList: so does a binary one");
    check.that(cfplist.quasar_CFPropertyListIsValid(v, cfplist.FORMAT_XML) && cfplist.quasar_CFPropertyListIsValid(v, cfplist.FORMAT_BINARY) &&
               !cfplist.quasar_CFPropertyListIsValid(v, cfplist.FORMAT_OPENSTEP) && !cfplist.quasar_CFPropertyListIsValid(0, cfplist.FORMAT_XML) &&
               !cfplist.quasar_CFPropertyListIsValid(v, 5), "CFPropertyList: IsValid by format");
    u64 copy = cfplist.quasar_CFPropertyListCreateDeepCopy(0, v, cfplist.MUTABLE_CONTAINERS_AND_LEAVES);
    check.that(copy != 0 && copy != v && object.equal(copy, v) && string.is_mutable(get(copy, "ascii")), "CFPropertyList: a deep copy");
    // Not property lists: a number key, a URL value, a dictionary in itself.
    u64 odd = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    u64 nk = number.make_int(1);
    dictionary.add(odd, nk, nk);
    e = 0;
    u64 none_data = cfplist.quasar_CFPropertyListCreateData(0, odd, cfplist.FORMAT_XML, 0, u64(addr(&mut e)));
    check.that(none_data == 0 && e != 0 && error.code(e) == 3852 && !cfplist.quasar_CFPropertyListIsValid(odd, cfplist.FORMAT_BINARY),
               "CFPropertyList: a number key is refused with error 3852");
    if (e != 0) object.release(e);
    dictionary.remove_all(odd);
    u64 u = url.from_text("http://h/", 0);
    u64 uk = string.from_str("u");
    dictionary.add(odd, uk, u);
    check.that(!cfplist.quasar_CFPropertyListIsValid(odd, cfplist.FORMAT_XML), "CFPropertyList: a URL is not a property list object");
    dictionary.remove_all(odd);
    dictionary.add(odd, uk, odd);
    check.that(!cfplist.quasar_CFPropertyListIsValid(odd, cfplist.FORMAT_XML) && cfplist.quasar_CFPropertyListCreateDeepCopy(0, odd, 0) == 0,
               "CFPropertyList: a dictionary that contains itself is refused");
    dictionary.remove_all(odd);
    object.release(odd);
    object.release(nk);
    object.release(uk);
    object.release(u);
    e = 0;
    check.that(cfplist.quasar_CFPropertyListCreateData(0, v, cfplist.FORMAT_OPENSTEP, 0, u64(addr(&mut e))) == 0 && e != 0 &&
               error.code(e) == 3852, "CFPropertyList: the OpenStep format cannot be written");
    if (e != 0) object.release(e);
    u64 junk = cfdata.quasar_CFDataCreate(0, u64(usize(addr(bytes_of("<plist><dict>").as_ptr()))), 13);
    e = 0;
    check.that(cfplist.quasar_CFPropertyListCreateWithData(0, junk, 0, 0, u64(addr(&mut e))) == 0 && e != 0 && error.code(e) == 3840 &&
               utf8_is(error.domain(e), "NSCocoaErrorDomain"), "CFPropertyList: a malformed document gives error 3840");
    if (e != 0) object.release(e);
    u64 es = 0;
    check.that(cfplist.quasar_CFPropertyListCreateFromXMLData(0, junk, 0, u64(addr(&mut es))) == 0 && es != 0 && string.is_string(es),
               "CFPropertyList: the old function gives an error string");
    if (es != 0) object.release(es);
    object.release(junk);
    if (copy != 0) object.release(copy);
    if (xml != 0) object.release(xml);
    if (bin != 0) object.release(bin);
    if (vx != 0) object.release(vx);
    if (vb != 0) object.release(vb);
    if (m != 0) object.release(m);
    if (ml != 0) object.release(ml);
    if (v != 0) object.release(v);

    // Keys are written in CFStringCompare order.
    u64 order = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    u64 kb = string.from_str("b");
    u64 ka = string.from_str("a");
    u64 kB = string.from_str("B");
    dictionary.add(order, kb, kb);
    dictionary.add(order, ka, ka);
    dictionary.add(order, kB, kB);
    Vec<u8, Heap> ox = Vec::<u8, Heap>.with(Heap.new());
    check.that(cfplist.write(order, cfplist.FORMAT_XML, &mut ox), "plist writer: a small dictionary");
    str<'static> want_xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>\n\t<key>B</key>\n\t<string>B</string>\n\t<key>a</key>\n\t<string>a</string>\n\t<key>b</key>\n\t<string>b</string>\n</dict>\n</plist>\n";
    check.that(same_bytes(ox.as_slice(), bytes_of(want_xml)), "plist writer: Apple's XML layout, keys in order");
    object.release(order);
    object.release(ka);
    object.release(kb);
    object.release(kB);

    // UIDs: {CF$UID = n} in CF and XML, a UID again in binary.
    plist.Doc ud = plist.empty_doc();
    u64 uid = plist.add_uid(&mut ud, 7);
    u64[1] one_uid = {uid};
    u64 ua = plist.add_array(&mut ud, &one_uid);
    Vec<u8, Heap> ub = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&ud, ua, &mut ub);
    u64 cu = cfplist.from_bytes(ub.as_slice(), 0, &mut format, &mut why, &mut at);
    u64 cud = cu == 0 ? 0 : array.value(cu, 0);
    check.that(cud != 0 && base.type_of(cud) == base.TYPE_DICTIONARY && number.int_value(get(cud, "CF$UID")) == 7, "plist: a UID reads as {CF$UID = 7}");
    Vec<u8, Heap> ub2 = Vec::<u8, Heap>.with(Heap.new());
    check.that(cu != 0 && cfplist.write(cu, cfplist.FORMAT_BINARY, &mut ub2) && same_bytes(ub2.as_slice(), ub.as_slice()),
               "plist: and is written back as a UID");
    if (cu != 0) object.release(cu);
    // A UID beyond i64's range is refused, not converted (the archive
    // fuzz found it).
    plist.Doc bd = plist.empty_doc();
    u64 buid = plist.add_uid(&mut bd, 0x8000000000000001);
    u64[1] big_uid = {buid};
    u64 ba = plist.add_array(&mut bd, &big_uid);
    Vec<u8, Heap> bb = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&bd, ba, &mut bb);
    u64 bu = cfplist.from_bytes(bb.as_slice(), 0, &mut format, &mut why, &mut at);
    check.that(bu == 0, "plist: a UID beyond a signed 64-bit integer is refused");
    if (bu != 0) object.release(bu);

    // A repeated key whose first value is used again later: ("x" replaced
    // by "y" under k, then "x" itself) — [{k = x; k = y}, x]. The object
    // made for "x" must stay alive for its second use (a damaged keyed
    // archive found this).
    bool repeated = true;
    for (u32 round = 0; round < 64; round++) {
        buf.Buf rk = bp("\xa2\x01\x03\xd2\x02\x02\x03\x04QkQxQy", "\x08\x0b\x10\x12\x14");
        u64 rv = cfplist.from_bytes(buf_bytes(&rk), cfplist.IMMUTABLE, &mut format, &mut why, &mut at);
        buf.release(&mut rk);
        u64 churn = string.from_str("churn churn churn");
        u64 rd = rv != 0 ? array.value(rv, 0) : 0;
        repeated = repeated && rv != 0 && array.count(rv) == 2 && dictionary.count(rd) == 1 && text_is(get(rd, "k"), "y") &&
                   text_is(array.value(rv, 1), "x");
        object.release(churn);
        if (rv != 0) object.release(rv);
    }
    check.that(repeated, "plist: a repeated key keeps its last value and the first stays usable");

    // Round trips of every type through all the writers and readers.
    plist.Doc all = plist.empty_doc();
    u64 root = every_type(&mut all);
    Vec<u8, Heap> x1 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_xml(&all, root, &mut x1);
    plist.Doc rx = plist.read_xml(x1.as_slice());
    Vec<u8, Heap> x2 = Vec::<u8, Heap>.with(Heap.new());
    if (rx.ok) plist.write_xml(&rx, rx.root, &mut x2);
    check.that(rx.ok && x1.len() > 0 && same_bytes(x1.as_slice(), x2.as_slice()), "plist: XML written, read and written again is the same");
    Vec<u8, Heap> b1 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&all, root, &mut b1);
    plist.Doc rb = plist.read_binary(b1.as_slice());
    Vec<u8, Heap> b2 = Vec::<u8, Heap>.with(Heap.new());
    Vec<u8, Heap> x3 = Vec::<u8, Heap>.with(Heap.new());
    if (rb.ok) {
        plist.write_binary(&rb, rb.root, &mut b2);
        plist.write_xml(&rb, rb.root, &mut x3);
    }
    check.that(rb.ok && same_bytes(b1.as_slice(), b2.as_slice()) && same_bytes(x1.as_slice(), x3.as_slice()),
               "plist: binary round trips, and gives the same XML");
    u32 fmt_seen = 0;
    plist.Doc any1 = plist.read(x1.as_slice(), &mut fmt_seen);
    u32 fmt_seen2 = 0;
    plist.Doc any2 = plist.read(b1.as_slice(), &mut fmt_seen2);
    u32 fmt_seen3 = 0;
    plist.Doc any3 = plist.read(bytes_of("  (a, b)"), &mut fmt_seen3);
    check.that(any1.ok && any2.ok && any3.ok && fmt_seen == plist.FORMAT_XML && fmt_seen2 == plist.FORMAT_BINARY &&
               fmt_seen3 == plist.FORMAT_OPENSTEP, "plist: the format is detected");
    // 300 objects need 2-byte references.
    plist.Doc many = plist.empty_doc();
    Vec<u64, Heap> ints = Vec::<u64, Heap>.with(Heap.new());
    for (i64 i = 0; i < 300; i++) ints.push(plist.add_integer(&mut many, i));
    u64 big = plist.add_array(&mut many, ints.as_slice());
    Vec<u8, Heap> mb = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&many, big, &mut mb);
    plist.Doc rm = plist.read_binary(mb.as_slice());
    check.that(*mb.at(mb.len() - 25) == 2 && rm.ok && plist.count(&rm, rm.root) == 300 &&
               plist.integer(&rm, plist.element(&rm, rm.root, 299)) == 299, "bplist: 2-byte references");

    // Shared objects: 40 levels of [x, x] are 41 objects, read in linear
    // time; copying them for each place is refused.
    plist.Doc dag = plist.empty_doc();
    u64 top = plist.add_string(&mut dag, bytes_of("x"));
    for (u32 i = 0; i < 40; i++) {
        u64[2] two = {top, top};
        top = plist.add_array(&mut dag, &two);
    }
    Vec<u8, Heap> db = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&dag, top, &mut db);
    plist.Doc rd = plist.read_binary(db.as_slice());
    check.that(rd.ok && rd.nodes.len() / 4 == 41, "bplist: a shared object is one node");
    u64 cd = cfplist.from_bytes(db.as_slice(), 0, &mut format, &mut why, &mut at);
    check.that(cd != 0, "bplist: and one CF object");
    Vec<u8, Heap> cdb = Vec::<u8, Heap>.with(Heap.new());
    check.that(cd != 0 && cfplist.write(cd, cfplist.FORMAT_BINARY, &mut cdb) && same_bytes(cdb.as_slice(), db.as_slice()),
               "bplist: written from CF, shared objects stay shared");
    if (cd != 0) object.release(cd);
    u64 cm = cfplist.from_bytes(db.as_slice(), cfplist.MUTABLE_CONTAINERS, &mut format, &mut why, &mut at);
    check.that(cm == 0 && base.same(why, "shared objects that expand to too many objects"), "bplist: unbounded copying is refused");

    // Nesting: 200 levels read, 300 are refused.
    plist.Doc deep = plist.empty_doc();
    u64 dn = plist.add_array(&mut deep, ints.as_slice().sub(0, 0));
    u64 at200 = 0;
    for (u32 i = 1; i < 300; i++) {
        u64[1] inner = {dn};
        dn = plist.add_array(&mut deep, &inner);
        if (i == 199) at200 = dn;
    }
    Vec<u8, Heap> deep200 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&deep, at200, &mut deep200);
    Vec<u8, Heap> deep300 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&deep, dn, &mut deep300);
    plist.Doc r200 = plist.read_binary(deep200.as_slice());
    plist.Doc r300 = plist.read_binary(deep300.as_slice());
    check.that(r200.ok && !r300.ok && base.same(r300.error, "nesting deeper than 256"), "bplist: nesting is limited to 256");

    // Malformed binary documents.
    check.that(!plist.read_binary(bytes_of("xplist00")).ok, "bplist: refused: no bplist00");
    check.that(!plist.read_binary(bytes_of("bplist00\x08")).ok, "bplist: refused: too short");
    buf.Buf t = bp("\x08", "\x08");
    check.that(plist.read_binary(buf_bytes(&t)).ok, "bplist: the assembled document reads");
    buf.release(&mut t);
    u32 caught = 0;
    t = bp("\x08", "\x08"); patch_end(&mut t, 26, 0); if (bin_refused(&mut t, "offset or reference sizes outside 1 to 8")) caught++;
    t = bp("\x08", "\x08"); patch_end(&mut t, 26, 9); if (bin_refused(&mut t, "offset or reference sizes outside 1 to 8")) caught++;
    t = bp("\x08", "\x08"); patch_end(&mut t, 25, 0); if (bin_refused(&mut t, "offset or reference sizes outside 1 to 8")) caught++;
    t = bp("\x08", "\x08"); patch_end(&mut t, 17, 0); if (bin_refused(&mut t, "no objects, or a top object that does not exist")) caught++;
    t = bp("\x08", "\x08"); patch_end(&mut t, 9, 1); if (bin_refused(&mut t, "no objects, or a top object that does not exist")) caught++;
    t = bp("\x08", "\x08"); patch_end(&mut t, 1, 0x40); if (bin_refused(&mut t, "an offset table outside the file")) caught++;
    t = bp("\x08", "\x08"); patch_end(&mut t, 1, 8); if (bin_refused(&mut t, "an offset table outside the file")) caught++;
    t = bp("\x08", "\x08"); patch_end(&mut t, 17, 200); if (bin_refused(&mut t, "an offset table outside the file")) caught++;
    t = bp("\x08", "\x09"); if (bin_refused(&mut t, "an object offset outside the objects")) caught++;
    t = bp("\x08", "\x02"); if (bin_refused(&mut t, "an object offset outside the objects")) caught++;
    t = bp("\xa1\x00", "\x08"); if (bin_refused(&mut t, "an object that contains itself")) caught++;
    t = bp("\xd1\x01\x02\x10\x01\x10\x02", "\x08\x0b\x0d"); if (bin_refused(&mut t, "a dictionary key that is not a string")) caught++;
    t = bp("\x5f\x10\x40", "\x08"); if (bin_refused(&mut t, "an object runs past the objects")) caught++;
    t = bp("\x5f\x50", "\x08"); if (bin_refused(&mut t, "a count that is not an integer")) caught++;
    t = bp("\x5f", "\x08"); if (bin_refused(&mut t, "a count past the objects")) caught++;
    t = bp("\x5f\x13\x00", "\x08"); if (bin_refused(&mut t, "a count past the objects")) caught++;
    t = bp("\x70", "\x08"); if (bin_refused(&mut t, "an unknown object type")) caught++;
    t = bp("\x00", "\x08"); if (bin_refused(&mut t, "null, which property lists do not have")) caught++;
    t = bp("\x15\x00", "\x08"); if (bin_refused(&mut t, "an integer wider than 128 bits")) caught++;
    t = bp("\x13\x00", "\x08"); if (bin_refused(&mut t, "an object runs past the objects")) caught++;
    t = bp("\x14\x00\x00\x00\x00\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00", "\x08"); if (bin_refused(&mut t, "an integer beyond 64 bits")) caught++;
    t = bp("\x21\x00\x00", "\x08"); if (bin_refused(&mut t, "a real that is not 4 or 8 bytes")) caught++;
    t = bp("\x51\xe9", "\x08"); if (bin_refused(&mut t, "an ASCII string with a byte above 0x7F")) caught++;
    t = bp("\x61\xd8\x00", "\x08"); if (bin_refused(&mut t, "a string with an unpaired surrogate")) caught++;
    t = bp("\x62\xdc\x00\x00\x41", "\x08"); if (bin_refused(&mut t, "a string with an unpaired surrogate")) caught++;
    t = bp("\xa1\x05", "\x08"); if (bin_refused(&mut t, "a reference to an object that does not exist")) caught++;
    t = bp("\x88\x00\x00\x00\x00\x00\x00\x00\x00\x01", "\x08"); if (bin_refused(&mut t, "a UID wider than 64 bits")) caught++;
    t = bp("\xa2\x01", "\x08"); if (bin_refused(&mut t, "an object runs past the objects")) caught++;
    t = bp("\x14\xff\xff\xff\xff\xff\xff\xff\xff\x7f\xff\xff\xff\xff\xff\xff\xff", "\x08"); if (bin_refused(&mut t, "an integer beyond 64 bits")) caught++;
    t = bp("\x62\xd8\x3d\xe0\x00", "\x08"); if (bin_refused(&mut t, "a string with an unpaired surrogate")) caught++;
    t = bp("\x5f\x14\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x01", "\x08"); if (bin_refused(&mut t, "a count that is not an integer")) caught++;
    t = bp("\x4f\x13\xff\xff\xff\xff\xff\xff\xff\xff", "\x08"); if (bin_refused(&mut t, "an object runs past the objects")) caught++;
    check.that(caught == 32, "bplist: 32 malformed documents are refused with their reason");
    // A negative 128-bit integer within i64 reads.
    t = bp("\x14\xff\xff\xff\xff\xff\xff\xff\xff\x80\x00\x00\x00\x00\x00\x00\x00", "\x08");
    plist.Doc r128 = plist.read_binary(buf_bytes(&t));
    check.that(r128.ok && plist.integer(&r128, r128.root) == -9223372036854775807 - 1, "bplist: a negative 128-bit integer");
    buf.release(&mut t);
    // A 4-byte real and a 1-byte UID read.
    t = bp("\x22\x3f\xc0\x00\x00", "\x08");
    plist.Doc r4 = plist.read_binary(buf_bytes(&t));
    check.that(r4.ok && plist.real(&r4, r4.root) == 1.5, "bplist: a 4-byte real");
    buf.release(&mut t);

    // The OpenStep format and .strings files.
    str<'static> os = "// comment\n{\n  plain = word_1.2-x;\n  \"quoted key\" = \"a\\n\\t\\\"q\\\" \\U00e9\\101\\\\\";\n  /* block\n comment */ list = (one, \"two\", (), {},);\n  bytes = <0fA1 b2>;\n  'single' = 'x';\n}\n";
    plist.Doc o = plist.read_ascii(bytes_of(os));
    check.that(o.ok && plist.kind(&o, o.root) == plist.T_DICT && plist.count(&o, o.root) == 5, "OpenStep: a dictionary");
    u64 ov = o.ok ? cfplist.object_of(&o, o.root) : 0;
    check.that(ov != 0 && utf8_is(get(ov, "plain"), "word_1.2-x") && utf8_is(get(ov, "quoted key"), "a\n\t\"q\" \xc3\xa9A\\") &&
               utf8_is(get(ov, "single"), "x"), "OpenStep: strings, quoted and not, with escapes");
    u64 ol = ov == 0 ? 0 : get(ov, "list");
    check.that(ol != 0 && array.count(ol) == 4 && utf8_is(array.value(ol, 1), "two"), "OpenStep: arrays with a trailing comma");
    u64 ob = ov == 0 ? 0 : get(ov, "bytes");
    check.that(ob != 0 && cfdata.length(ob) == 3 && base.load8(cfdata.bytes(ob) + 1) == 0xa1, "OpenStep: data");
    if (ov != 0) object.release(ov);
    plist.Doc st = plist.read_ascii(bytes_of("\xef\xbb\xbf/* Strings */\n\"Hello\" = \"Bonjour\";\n\"Same\";\nKey = \"\\UD83D\\UDE00\";\n"));
    u64 sv = st.ok ? cfplist.object_of(&st, st.root) : 0;
    check.that(sv != 0 && dictionary.count(sv) == 3 && utf8_is(get(sv, "Hello"), "Bonjour") && utf8_is(get(sv, "Same"), "Same") &&
               utf8_is(get(sv, "Key"), "\xf0\x9f\x98\x80"), "OpenStep: a .strings file without braces");
    if (sv != 0) object.release(sv);
    plist.Doc empty = plist.read_ascii(bytes_of("  // nothing\n"));
    check.that(empty.ok && plist.kind(&empty, empty.root) == plist.T_DICT && plist.count(&empty, empty.root) == 0, "OpenStep: an empty file is an empty dictionary");
    str<'static>[16] obad = {"{ a = b; ", "{ a = b }", "{ a b; }", "{ a = \"b; }", "(a b)", "(a,", "<0g>", "<0f0>", "<0f", "a b",
                             "{ = b; }", "\"\\U\"", "\"\\UD800\"", "\"\\UDC00\"", "/* open", "\"\\000\""};
    u32 orefused = 0;
    for (usize i = 0; i < 16; i++) {
        plist.Doc r = plist.read_ascii(bytes_of(obad[i]));
        if (!r.ok && r.error.len > 0) orefused++;
    }
    check.that(orefused == 16, "OpenStep: 16 malformed documents are refused");
    check.that(!plist.read_ascii(bytes_of("{ k = \"\xff\"; }")).ok, "OpenStep: a string that is not UTF-8 is refused");
    // Dates a binary list can hold but XML cannot are written as the nearest it can.
    plist.Doc odd_dates = plist.empty_doc();
    u64[3] dates = {plist.add_date(&mut odd_dates, 0.0 / 0.0), plist.add_date(&mut odd_dates, 1.0e300), plist.add_date(&mut odd_dates, -1.0e300)};
    u64 da = plist.add_array(&mut odd_dates, &dates);
    Vec<u8, Heap> dx = Vec::<u8, Heap>.with(Heap.new());
    plist.write_xml(&odd_dates, da, &mut dx);
    plist.Doc dr = plist.read_xml(dx.as_slice());
    check.that(dr.ok && plist.date(&dr, plist.element(&dr, dr.root, 0)) == 0.0 && plist.date(&dr, plist.element(&dr, dr.root, 1)) == 252423993599.0 &&
               plist.date(&dr, plist.element(&dr, dr.root, 2)) == -63145526400.0, "plist: NaN and far dates written as XML");
    str<'static> nest = "((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((";
    plist.Doc on = plist.read_ascii(bytes_of(nest));
    check.that(!on.ok && base.same(on.error, "nesting deeper than 256"), "OpenStep: nesting is limited to 256");
}

// ---- F4b: JSON -----------------------------------------------------------

json.Doc jread(str<'static> t, bool fragments) { return json.read(bytes_of(t), fragments); }
bool jrefused(str<'static> t) {
    json.Doc d = jread(t, true);
    return !d.ok && d.error.len > 0 && d.line >= 1 && d.column >= 1;
}
// The string value of key in object node n.
bool jstr_is(const json.Doc& d, u64 n, str key, str want) {
    for (u64 i = 0; i < json.count(d, n); i++) {
        slice<const u8> k = json.bytes(d, json.key_at(d, n, i));
        if (k.len == key.len && base.same(key, key) && same_bytes(k, bytes_of_str(key))) {
            u64 v = json.value_at(d, n, i);
            return json.kind(d, v) == json.T_STRING && same_bytes(json.bytes(d, v), bytes_of_str(want));
        }
    }
    return false;
}
slice<const u8> bytes_of_str(str t) { unsafe { return slice_from_raw(t.as_ptr(), t.len); } }
// The value node for key in object node n (0 when absent: node 0 is
// never a value of the root in these tests).
u64 jget(const json.Doc& d, u64 n, str key) {
    for (u64 i = 0; i < json.count(d, n); i++) {
        if (same_bytes(json.bytes(d, json.key_at(d, n, i)), bytes_of_str(key))) return json.value_at(d, n, i);
    }
    return 0;
}

void test_json() {
    str<'static> doc = "{\n  \"name\": \"Widget \\\"Pro\\\"\",\n  \"path\": \"a\\/b\\\\c\",\n  \"ctl\": \"\\b\\f\\n\\r\\t\",\n  \"accent\": \"caf\\u00e9 \xc3\xa9\",\n  \"emoji\": \"\\ud83d\\ude00\",\n  \"sizes\": [0, -0, 42, -7, 1.5e3, 2.5, -9223372036854775808, 9223372036854775807, 9223372036854775808, 123456789012345678901234567890],\n  \"flags\": {\"on\": true, \"off\": false, \"none\": null},\n  \"empty\": [{}, [], \"\"],\n  \"dup\": 1, \"dup\": 2\n}\n";
    json.Doc d = jread(doc, false);
    check.that(d.ok && json.kind(&d, d.root) == json.T_OBJECT && json.count(&d, d.root) == 10, "json: an object with every kind of value");
    check.that(jstr_is(&d, d.root, "name", "Widget \"Pro\"") && jstr_is(&d, d.root, "path", "a/b\\c") && jstr_is(&d, d.root, "ctl", "\x08\x0c\n\r\t"),
               "json: the escapes");
    check.that(jstr_is(&d, d.root, "accent", "caf\xc3\xa9 \xc3\xa9") && jstr_is(&d, d.root, "emoji", "\xf0\x9f\x98\x80"), "json: \\u, raw UTF-8 and surrogate pairs");
    u64 sizes = jget(&d, d.root, "sizes");
    check.that(json.count(&d, sizes) == 10 && json.integer(&d, json.element(&d, sizes, 0)) == 0 && json.integer(&d, json.element(&d, sizes, 1)) == 0 &&
               json.integer(&d, json.element(&d, sizes, 3)) == -7, "json: integers");
    check.that(json.kind(&d, json.element(&d, sizes, 4)) == json.T_REAL && json.real(&d, json.element(&d, sizes, 4)) == 1500.0 &&
               json.real(&d, json.element(&d, sizes, 5)) == 2.5, "json: fractions and exponents are reals");
    check.that(json.integer(&d, json.element(&d, sizes, 6)) == -9223372036854775807 - 1 && json.integer(&d, json.element(&d, sizes, 7)) == 9223372036854775807,
               "json: the 64-bit limits are integers");
    check.that(json.kind(&d, json.element(&d, sizes, 8)) == json.T_REAL && json.real(&d, json.element(&d, sizes, 8)) == 9223372036854775808.0 &&
               json.real(&d, json.element(&d, sizes, 9)) > 1.2e29, "json: integers past 64 bits are reals");
    u64 flags = jget(&d, d.root, "flags");
    check.that(json.kind(&d, jget(&d, flags, "on")) == json.T_TRUE && json.kind(&d, jget(&d, flags, "off")) == json.T_FALSE &&
               json.kind(&d, jget(&d, flags, "none")) == json.T_NULL, "json: true, false, null");
    u64 em = jget(&d, d.root, "empty");
    check.that(json.count(&d, em) == 3 && json.count(&d, json.element(&d, em, 0)) == 0 && json.count(&d, json.element(&d, em, 1)) == 0,
               "json: empty containers and strings");

    // Fragments: refused unless allowed.
    check.that(!jread("42", false).ok && jread("42", true).ok && jread(" \"Hello world!\" ", true).ok && jread("true", true).ok &&
               jread("null", true).ok, "json: fragments only when allowed");
    json.Doc frag = jread("  -1.25e-2 ", true);
    check.that(frag.ok && json.real(&frag, frag.root) == -0.0125, "json: a number as the whole text");

    // Encodings: UTF-8 with a BOM, UTF-16 and UTF-32 in both byte orders,
    // with and without a BOM.
    u32 encodings = 0;
    if (jread("\xef\xbb\xbf[\"\xc3\xa9\"]", false).ok) encodings++;
    if (jread("[\x00\"\x00\xe9\x00\"\x00]\x00", false).ok) encodings++;
    if (jread("\x00[\x00\"\x00\xe9\x00\"\x00]", false).ok) encodings++;
    if (jread("\xff\xfe[\x00\"\x00\x3d\xd8\x00\xde\"\x00]\x00", false).ok) encodings++;
    if (jread("\xfe\xff\x00[\x00]", false).ok) encodings++;
    if (jread("[\x00\x00\x00]\x00\x00\x00", false).ok) encodings++;
    if (jread("\x00\x00\x00[\x00\x00\x00]", false).ok) encodings++;
    if (jread("\x00\x00\xfe\xff\x00\x00\x00[\x00\x00\x00]", false).ok) encodings++;
    json.Doc wide = jread("\xff\xfe[\x00\"\x00\x3d\xd8\x00\xde\"\x00]\x00", false);
    check.that(encodings == 8 && wide.ok && same_bytes(json.bytes(&wide, json.element(&wide, wide.root, 0)), bytes_of_str("\xf0\x9f\x98\x80")),
               "json: UTF-8, UTF-16 and UTF-32 in both byte orders");

    // The error's place.
    json.Doc at = jread("{\n  \"a\": 1,\n  \"b\" 2\n}", false);
    check.that(!at.ok && at.line == 3 && at.column == 7 && base.same(at.error, "expected \":\" after an object key"), "json: the error names its line and column");
    json.Doc crlf = jread("[1,\r\n 2,\r\n x]", false);
    check.that(!crlf.ok && crlf.line == 3 && crlf.column == 2, "json: CR LF ends one line");

    // Malformed and hostile texts.
    str<'static>[38] bad = {"", "   ", "[", "]", "[1,]", "[,1]", "{\"a\":1,}", "{a:1}", "[01]", "[1.]", "[.5]", "[1e]", "[+1]", "[-]",
                            "[\"a\nb\"]", "[\"\t\"]", "[\"\\x\"]", "[\"\\u12\"]", "[\"\\ud800\"]", "[\"\\udc00\"]", "[\"\\ud800\\u0041\"]",
                            "[tru]", "[nul]", "[1 2]", "{\"a\" 1}", "[1]x", "[1e400]", "[NaN]", "[Infinity]", "\xff", "{\"a\":1 \"b\":2}",
                            "['a']", "// c\n[]", "[\"\xed\xa0\x80\"]", "\xfe\xff\x00[\x00", "[\x00]", "{\"a\":}", "[\"unterminated"};
    u32 accepted = 0;
    for (usize i = 0; i < 38; i++) {
        if (!jrefused(bad[i])) accepted++;
    }
    check.that(accepted == 0, "json: 38 malformed texts are refused with a reason and a place");

    // Nesting: 512 levels read, 513 are refused.
    buf.Buf deep = buf.make();
    for (u32 i = 0; i < 512; i++) buf.text(&mut deep, "[");
    for (u32 i = 0; i < 512; i++) buf.text(&mut deep, "]");
    json.Doc ok512 = json.read(buf_bytes(&deep), false);
    deep.len = 0;
    for (u32 i = 0; i < 513; i++) buf.text(&mut deep, "[");
    for (u32 i = 0; i < 513; i++) buf.text(&mut deep, "]");
    json.Doc bad513 = json.read(buf_bytes(&deep), false);
    check.that(ok512.ok && !bad513.ok && base.same(bad513.error, "nesting deeper than 512"), "json: nesting is limited to 512");
    buf.release(&mut deep);
}

// RFC 8259 §13's two examples, as the RFC prints them.
void test_json_rfc() {
    str<'static> image = "{\n  \"Image\": {\n    \"Width\":  800,\n    \"Height\": 600,\n    \"Title\":  \"View from 15th Floor\",\n    \"Thumbnail\": {\n      \"Url\":    \"http://www.example.com/image/481989943\",\n      \"Height\": 125,\n      \"Width\":  100\n    },\n    \"Animated\" : false,\n    \"IDs\": [116, 943, 234, 38793]\n  }\n}\n";
    json.Doc d = jread(image, false);
    u64 img = d.ok ? jget(&d, d.root, "Image") : 0;
    check.that(img != 0 && json.kind(&d, img) == json.T_OBJECT && json.count(&d, img) == 6, "json: RFC 8259 example 1 reads");
    if (img != 0) {
        u64 thumb = jget(&d, img, "Thumbnail");
        u64 ids = jget(&d, img, "IDs");
        check.that(json.integer(&d, jget(&d, img, "Width")) == 800 && json.integer(&d, jget(&d, img, "Height")) == 600 &&
                   jstr_is(&d, img, "Title", "View from 15th Floor") && json.kind(&d, jget(&d, img, "Animated")) == json.T_FALSE,
                   "json: RFC 8259 example 1's values");
        check.that(thumb != 0 && jstr_is(&d, thumb, "Url", "http://www.example.com/image/481989943") && json.integer(&d, jget(&d, thumb, "Width")) == 100,
                   "json: RFC 8259 example 1's nested object");
        check.that(ids != 0 && json.count(&d, ids) == 4 && json.integer(&d, json.element(&d, ids, 0)) == 116 && json.integer(&d, json.element(&d, ids, 3)) == 38793,
                   "json: RFC 8259 example 1's array");
    }
    str<'static> places = "[\n  {\n    \"precision\": \"zip\",\n    \"Latitude\":  37.7668,\n    \"Longitude\": -122.3959,\n    \"Address\":   \"\",\n    \"City\":      \"SAN FRANCISCO\",\n    \"State\":     \"CA\",\n    \"Zip\":       \"94107\",\n    \"Country\":   \"US\"\n  },\n  {\n    \"precision\": \"zip\",\n    \"Latitude\":  37.371991,\n    \"Longitude\": -122.026020,\n    \"Address\":   \"\",\n    \"City\":      \"SUNNYVALE\",\n    \"State\":     \"CA\",\n    \"Zip\":       \"94085\",\n    \"Country\":   \"US\"\n  }\n]\n";
    json.Doc p = jread(places, false);
    check.that(p.ok && json.kind(&p, p.root) == json.T_ARRAY && json.count(&p, p.root) == 2, "json: RFC 8259 example 2 reads");
    if (p.ok && json.count(&p, p.root) == 2) {
        u64 a = json.element(&p, p.root, 0);
        u64 b = json.element(&p, p.root, 1);
        check.that(json.count(&p, a) == 8 && json.real(&p, jget(&p, a, "Latitude")) == 37.7668 && json.real(&p, jget(&p, a, "Longitude")) == -122.3959 &&
                   jstr_is(&p, a, "City", "SAN FRANCISCO") && jstr_is(&p, a, "Address", "") && jstr_is(&p, a, "Zip", "94107"),
                   "json: RFC 8259 example 2's first object");
        check.that(json.real(&p, jget(&p, b, "Latitude")) == 37.371991 && json.real(&p, jget(&p, b, "Longitude")) == -122.026020 &&
                   jstr_is(&p, b, "City", "SUNNYVALE"), "json: RFC 8259 example 2's second object");
    }
}

// Surrogates in UTF-16 and UTF-32 text (not in escapes): refused.
void test_json_wide_surrogates() {
    // UTF-32LE ["<U+D800>"]: a surrogate is not a character.
    check.that(jrefused("[\x00\x00\x00\"\x00\x00\x00\x00\xd8\x00\x00\"\x00\x00\x00]\x00\x00\x00"), "json: a surrogate in UTF-32 text is refused");
    // UTF-32BE ["<U+DFFF>"].
    check.that(jrefused("\x00\x00\x00[\x00\x00\x00\"\x00\x00\xdf\xff\x00\x00\x00\"\x00\x00\x00]"), "json: a low surrogate in UTF-32 text is refused");
    // UTF-16LE ["<D800><E000>"]: a high surrogate before a unit that is not a low one.
    check.that(jrefused("[\x00\"\x00\x00\xd8\x00\xe0\"\x00]\x00"), "json: a high surrogate before U+E000 in UTF-16 is refused");
    // U+001F unescaped, and escapes JSON does not have (\v, \x, \0, \').
    check.that(jrefused("[\"\x1f\"]") && jrefused("[\"\\v\"]") && jrefused("[\"\\x41\"]") && jrefused("[\"\\0\"]") && jrefused("[\"\\'\"]"),
               "json: U+001F unescaped and unknown escapes are refused");
    // Whitespace is space, tab, LF and CR only: form feed and vertical tab
    // between tokens are refused.
    check.that(jrefused("[1\x0c,2]") && jrefused("[1\x0b,2]") && jrefused("\x0c[1]"), "json: whitespace other than the four is refused");
    // An object key must start with a quote: {x":1} is not the key "x".
    json.Doc nk = jread("{x\":1}", false);
    check.that(!nk.ok && base.same(nk.error, "an object key that is not a string") && nk.column == 2, "json: a key without its opening quote is refused");
    // Overlong UTF-8 ("/" in three and four bytes) is not UTF-8.
    check.that(jrefused("[\"\xe0\x80\xaf\"]") && jrefused("[\"\xf0\x80\x80\xaf\"]"), "json: overlong UTF-8 is refused");
    // UTF-16LE ["<D800><DC00>"] is U+10000.
    json.Doc ok = jread("[\x00\"\x00\x00\xd8\x00\xdc\"\x00]\x00", false);
    check.that(ok.ok && same_bytes(json.bytes(&ok, json.element(&ok, ok.root, 0)), bytes_of_str("\xf0\x90\x80\x80")), "json: a UTF-16 surrogate pair is one character");
}

// F4c: CFPreferences' conversions and the domains kept in memory.
void test_prefs() {
    u64 t = string.from_str("YES");
    bool valid = false;
    check.that(prefs.truth(t, &mut valid) && valid, "prefs: \"YES\" is true");
    object.release(t);
    t = string.from_str("False");
    check.that(!prefs.truth(t, &mut valid) && valid, "prefs: \"False\" is a valid false");
    object.release(t);
    t = string.from_str("maybe");
    check.that(!prefs.truth(t, &mut valid) && !valid, "prefs: \"maybe\" is not a boolean");
    object.release(t);
    t = string.from_str("-12");
    check.that(prefs.truth(t, &mut valid) && valid, "prefs: \"-12\" is true");
    check.that(prefs.integer(t, &mut valid) == -12 && valid, "prefs: \"-12\" is -12");
    object.release(t);
    t = string.from_str("-9223372036854775808");
    check.that(prefs.integer(t, &mut valid) == bitcast::<i64>(0x8000000000000000) && valid, "prefs: the smallest integer");
    object.release(t);
    t = string.from_str("9223372036854775808");
    i64 ignored_i = prefs.integer(t, &mut valid);
    check.that(!valid, "prefs: an integer past i64 is not valid");
    object.release(t);
    // Below i64's smallest, and past 64 bits (the digits must not wrap).
    for (u32 i = 0; i < 3; i++) {
        t = string.from_str(i == 0 ? "-9223372036854775809" : (i == 1 ? "18446744073709551616" : "-99999999999999999999999"));
        i64 ignored_w = prefs.integer(t, &mut valid);
        check.that(!valid, "prefs: an integer string past 64 bits is not valid");
        object.release(t);
    }
    t = string.from_str("-0");
    check.that(prefs.integer(t, &mut valid) == 0 && valid, "prefs: \"-0\" is 0");
    object.release(t);
    for (u32 i = 0; i < 5; i++) {
        str<'static> s = i == 0 ? "" : (i == 1 ? "-" : (i == 2 ? "1.5" : (i == 3 ? " 1" : "1x")));
        t = string.from_str(s);
        i64 ignored_i = prefs.integer(t, &mut valid);
        check.that(!valid, "prefs: a string that is not a whole integer is not valid");
        object.release(t);
    }
    u64 n = number.make_double(1e300);
    check.that(prefs.integer(n, &mut valid) == 0x7fffffffffffffff && valid, "prefs: a huge double is clamped");
    object.release(n);
    n = number.make_double(-2.75);
    check.that(prefs.integer(n, &mut valid) == -2 && valid, "prefs: a double is truncated");
    check.that(prefs.truth(n, &mut valid) && valid, "prefs: a non-zero double is true");
    object.release(n);
    check.that(prefs.integer(number.true_obj(), &mut valid) == 1 && valid, "prefs: true is 1");
    u64 a = array.make(object.array_callbacks(), false);
    i64 ignored_j = prefs.integer(a, &mut valid);
    check.that(!valid, "prefs: an array is not an integer");
    bool ignored_b = prefs.truth(a, &mut valid);
    check.that(!valid, "prefs: an array is not a boolean");

    // Any user's domains are kept in memory: values are found, but
    // synchronizing changes fails.
    u64 app = string.from_str("org.quasar.unit.prefs");
    u64 key = string.from_str("k");
    u64 val = string.from_str("v");
    prefs.quasar_CFPreferencesSetValue(key, val, app, prefs.constant(prefs.ANY_USER), prefs.constant(prefs.ANY_HOST));
    u64 got = prefs.quasar_CFPreferencesCopyAppValue(key, app);
    check.that(got != 0 && object.equal(got, val), "prefs: an any-user value is found");
    if (got != 0) object.release(got);
    check.that(!prefs.quasar_CFPreferencesSynchronize(app, prefs.constant(prefs.ANY_USER), prefs.constant(prefs.ANY_HOST)),
               "prefs: an any-user domain cannot be written");
    // Another user's domain is its own, in memory.
    u64 other = string.from_str("someone-else");
    prefs.quasar_CFPreferencesSetValue(key, a, app, other, prefs.constant(prefs.ANY_HOST));
    got = prefs.quasar_CFPreferencesCopyValue(key, app, other, prefs.constant(prefs.ANY_HOST));
    check.that(got != 0 && base.type_of(got) == base.TYPE_ARRAY, "prefs: another user's domain keeps its value");
    if (got != 0) object.release(got);
    got = prefs.quasar_CFPreferencesCopyValue(key, app, prefs.constant(prefs.ANY_USER), prefs.constant(prefs.ANY_HOST));
    check.that(got != 0 && object.equal(got, val), "prefs: another user's domain is not any user's");
    if (got != 0) object.release(got);
    // A value that is not a property list is ignored.
    u64 bad = dictionary.quasar_CFDictionaryCreateMutable(0, 0, object.key_callbacks(), object.value_callbacks());
    dictionary.quasar_CFDictionarySetValue(bad, a, val);
    prefs.quasar_CFPreferencesSetValue(key, bad, app, prefs.constant(prefs.ANY_USER), prefs.constant(prefs.ANY_HOST));
    got = prefs.quasar_CFPreferencesCopyValue(key, app, prefs.constant(prefs.ANY_USER), prefs.constant(prefs.ANY_HOST));
    check.that(got != 0 && object.equal(got, val), "prefs: a dictionary with an array key is ignored");
    if (got != 0) object.release(got);
    // Removing.
    prefs.quasar_CFPreferencesSetValue(key, 0, app, prefs.constant(prefs.ANY_USER), prefs.constant(prefs.ANY_HOST));
    check.that(prefs.quasar_CFPreferencesCopyAppValue(key, app) == 0, "prefs: a removed value is gone");
    check.that(prefs.quasar_CFPreferencesSynchronize(app, prefs.constant(prefs.ANY_USER), prefs.constant(prefs.ANY_HOST)) == false,
               "prefs: a removal in an any-user domain cannot be written either");
    check.that(base.same(prefs.constant_name(prefs.CURRENT_APPLICATION), "kCFPreferencesCurrentApplication"), "prefs: the constants' text");
    object.release(bad);
    object.release(other);
    object.release(a);
    object.release(val);
    object.release(key);
    object.release(app);
}

// F4e: choosing a localization. Names separated by "," (an empty text
// gives an empty array).
u64 loc_list(str<'static> t) {
    u64 a = array.make(object.array_callbacks(), true);
    usize i = 0;
    while (i < t.len) {
        usize j = i;
        unsafe { while (j < t.len && t.as_ptr()[j] != u8(',')) j++; }
        u64 s = string.from_str(t.sub(i, j));
        array.append(a, s);
        object.release(s);
        i = j + 1;
    }
    return a;
}
// The localization of locs chosen for prefs, as text ("-" for none).
bool chooses(str<'static> locs, str<'static> wanted, str want) {
    u64 l = loc_list(locs);
    u64 p = loc_list(wanted);
    u64 r = bundle.quasar_CFBundleCopyLocalizationsForPreferences(l, p);
    bool ok = false;
    if (array.count(r) == 0) {
        ok = base.same(want, "-");
    } else {
        ok = array.count(r) == 1 && text_is(array.value(r, 0), want);
    }
    object.release(r);
    object.release(p);
    object.release(l);
    return ok;
}
void test_localizations() {
    check.that(chooses("de,en,fr", "fr,en", "fr"), "localization: the first preferred language the bundle has");
    check.that(chooses("de,en,fr", "ja,en", "en"), "localization: a later preferred language when the first is missing");
    check.that(chooses("de,en,fr", "fr-CA,en", "fr"), "localization: fr-CA falls back to fr");
    check.that(chooses("zh-Hans,zh-Hant", "zh-Hant-TW", "zh-Hant"), "localization: zh-Hant-TW falls back to zh-Hant");
    check.that(chooses("de,en-GB", "en", "en-GB"), "localization: en finds en-GB by its language");
    check.that(chooses("pt-BR,pt-PT,en", "pt_PT", "pt-PT"), "localization: _ and - are the same");
    check.that(chooses("de,en-us", "EN-US", "en-us"), "localization: names compare without case");
    check.that(chooses("English,German", "de-DE", "German"), "localization: old names (German) are their codes");
    check.that(chooses("en-GB,en", "en", "en"), "localization: an exact match beats one by language");
    check.that(chooses("de,fr", "ja", "de"), "localization: no match gives the first (no development region here)");
    check.that(chooses("", "en", "-"), "localization: no localizations give none");
    // The user's languages: never empty.
    u64 langs = bundle.languages();
    check.that(bundle.is_language_list(langs), "localization: the user's languages are a list of strings");
    object.release(langs);
    u64 n = number.make_int(1);
    u64 bad = array.make(object.array_callbacks(), true);
    check.that(!bundle.is_language_list(bad), "localization: an empty list is not a language list");
    array.append(bad, n);
    check.that(!bundle.is_language_list(bad) && !bundle.is_language_list(n) && !bundle.is_language_list(0), "localization: non-strings are not a language list");
    object.release(bad);
    object.release(n);
}

// ---- run loops (F5b), on this thread, in modes of their own ----------------------------------

static u64 RL_FIRED = 0;
static u64[8] RL_ORDER = {};
static i64 RL_RETAINS = 0;
extern "C" void quasar_test_rl_timer(u64 t, u64 info) {
    unsafe {
        if (RL_FIRED < 8) RL_ORDER[usize(RL_FIRED)] = info;
        RL_FIRED++;
    }
}
extern "C" u64 quasar_test_rl_retain(u64 info) {
    unsafe { RL_RETAINS++; }
    return info;
}
extern "C" void quasar_test_rl_release(u64 info) { unsafe { RL_RETAINS--; } }
static u64 RL_PERFORMED = 0;
extern "C" void quasar_test_rl_perform(u64 info) { unsafe { RL_PERFORMED++; } }
static u64 RL_SEEN = 0;
extern "C" void quasar_test_rl_observe(u64 o, u64 activity, u64 info) { unsafe { RL_SEEN = RL_SEEN | activity; } }
u64 rl_fired() { unsafe { return RL_FIRED; } }

extern "C" {
    c_int pipe(c_int* fds);
    c_long write(c_int fd, const u8* buf, c_ulong n);
    c_int close(c_int fd);
    c_int fcntl(c_int fd, c_int cmd);
}
static u64 FD_CALLS = 0;
static u64 FD_TYPES = 0;
extern "C" void quasar_test_fd_callout(u64 f, u64 types, u64 info) {
    unsafe {
        FD_CALLS++;
        FD_TYPES = types;
    }
}
u64 fd_calls() { unsafe { return FD_CALLS; } }
static u64 FD_WAITS = 0;
extern "C" void quasar_test_fd_count_waits(u64 o, u64 activity, u64 info) { unsafe { FD_WAITS++; } }

// CFFileDescriptor and the run loop's wait on descriptors (docs/APPKIT.md A1).
// CGPath's internals (docs/APPKIT.md A2): arc sweeps, rectangles, hit
// tests and bounds.
void test_paths() {
    f64 pi = 3.141592653589793;
    geometry.Affine id = geometry.identity();
    check.that(path.arc_sweep(0.0, pi / 2.0, false) == pi / 2.0, "arc: a quarter turn counterclockwise");
    check.that(path.arc_sweep(0.0, pi / 2.0, true) == -(2.0 * pi - pi / 2.0), "arc: the long way clockwise");
    check.that(path.arc_sweep(pi / 2.0, 0.0, false) == 2.0 * pi - pi / 2.0, "arc: an end before the start counterclockwise");
    check.that(path.arc_sweep(0.0, 9.0 * pi, false) == 2.0 * pi, "arc: at most one turn");
    check.that(path.arc_sweep(0.0, -2.0 * pi, false) == 0.0, "arc: whole turns the wrong way are empty");
    check.that(path.arc_sweep(0.0, 2.0 * pi, true) == 0.0, "arc: whole turns clockwise the wrong way are empty");

    u64 p = path.make();
    path.add_rect(p, id, geometry.Rect{geometry.Point{1.0, 2.0}, geometry.Size{3.0, 4.0}});
    geometry.Rect r = geometry.null_rect();
    check.that(path.as_rect(p, &mut r) && r.origin.x == 1.0 && r.size.height == 4.0, "is rect: an added rectangle");
    check.that(path.contains(p, id, geometry.Point{2.0, 3.0}, false) && !path.contains(p, id, geometry.Point{0.0, 3.0}, false), "contains: inside and outside");
    path.clear(p);
    // A diamond: four lines, closed, but not axis-aligned.
    path.move_to(p, id, 0.0, 1.0);
    path.line_to(p, id, 1.0, 0.0, "");
    path.line_to(p, id, 2.0, 1.0, "");
    path.line_to(p, id, 1.0, 2.0, "");
    path.close(p);
    check.that(!path.as_rect(p, &mut r), "is rect: a diamond is not");
    path.clear(p);
    path.move_to(p, id, 0.0, 0.0);
    path.line_to(p, id, 2.0, 0.0, "");
    path.line_to(p, id, 2.0, 2.0, "");
    path.close(p);
    check.that(!path.as_rect(p, &mut r), "is rect: a triangle is not");
    check.that(path.count(p) == 4, "close: once");
    path.close(p);
    check.that(path.count(p) == 4, "close: a second close adds nothing");
    path.clear(p);
    path.move_to(p, id, 0.0, 0.0);
    path.move_to(p, id, 5.0, 5.0);
    check.that(path.count(p) == 1 && path.point(p, 0, 0).x == 5.0, "move: a move after a move replaces it");
    path.line_to(p, id, 6.0, 5.0, "");
    path.quad_to(p, id, 8.0, 9.0, 10.0, 5.0, "");
    geometry.Rect t = path.tight_bounds(p);
    geometry.Rect w = path.bounds_with_controls(p);
    // The quadratic's peak is half way to its control point: y 7.
    check.that(t.origin.y == 5.0 && t.size.height == 2.0 && w.size.height == 4.0, "bounds: a quadratic's extreme, not its control point");
    u64 q = path.copy(p, geometry.Affine{1.0, 0.0, 0.0, 1.0, 1.0, 0.0});
    check.that(!path.equal(p, q) && path.count(q) == path.count(p), "copy: moved, same elements");
    object.release(q);
    q = path.copy(p, id);
    check.that(path.equal(p, q), "copy: equal");
    object.release(q);
    path.clear(p);
    // An open subpath counts as closed for hit tests.
    path.move_to(p, id, 0.0, 0.0);
    path.line_to(p, id, 4.0, 0.0, "");
    path.line_to(p, id, 4.0, 4.0, "");
    check.that(path.contains(p, id, geometry.Point{3.0, 1.0}, false), "contains: an open subpath is closed");
    check.that(path.contains(p, geometry.Affine{1.0, 0.0, 0.0, 1.0, 10.0, 0.0}, geometry.Point{13.0, 1.0}, true), "contains: through a transform");
    object.release(p);
}

void test_file_descriptors() {
    u64 rl = runloop.quasar_CFRunLoopGetCurrent();
    u64 m = string.from_str("test.fd");
    c_int[2] p = {0, 0};
    unsafe { c_int r = pipe(&mut p[0]); }
    u64 f = runloop.quasar_CFFileDescriptorCreate(0, i32(p[0]), 1, base.fn_addr(quasar_test_fd_callout), 0);
    check.that(runloop.is_file_descriptor(f) && runloop.quasar_CFFileDescriptorGetNativeDescriptor(f) == i32(p[0]), "fd: made, descriptor kept");
    u64 src = runloop.quasar_CFFileDescriptorCreateRunLoopSource(0, f, 0);
    runloop.quasar_CFRunLoopAddSource(rl, src, m);
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.02, 1) == runloop.TIMED_OUT && fd_calls() == 0, "fd: nothing ready, nothing called");
    u8[1] b = {65};
    unsafe { c_long w = write(p[1], &b[0], 1); }
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.02, 1) == runloop.TIMED_OUT && fd_calls() == 0, "fd: ready but not enabled");
    runloop.quasar_CFFileDescriptorEnableCallBacks(f, 1);
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 1.0, 1) == runloop.HANDLED_SOURCE && fd_calls() == 1, "fd: enabled and ready: one callout");
    unsafe { check.that(FD_TYPES == 1, "fd: the read type"); }
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.02, 1) == runloop.TIMED_OUT && fd_calls() == 1, "fd: disabled after its callout");
    runloop.quasar_CFFileDescriptorEnableCallBacks(f, 1);
    runloop.quasar_CFFileDescriptorDisableCallBacks(f, 1);
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.02, 1) == runloop.TIMED_OUT && fd_calls() == 1, "fd: disabled again");
    // A stop wakes a wait at once (the eventfd), long before 5 seconds.
    runloop.quasar_CFRunLoopStop(rl);
    f64 t0 = object.quasar_CFAbsoluteTimeGetCurrent();
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 5.0, 0) == runloop.STOPPED && object.quasar_CFAbsoluteTimeGetCurrent() - t0 < 1.0, "fd: a stopped run loop returns at once");
    // A wake-up is used once: the next wait is a real one, not a spin.
    u64 o = runloop.quasar_CFRunLoopObserverCreate(0, runloop.BEFORE_WAITING, 1, 0, base.fn_addr(quasar_test_fd_count_waits), 0);
    runloop.quasar_CFRunLoopAddObserver(rl, o, m);
    runloop.quasar_CFRunLoopWakeUp(rl);
    t0 = object.quasar_CFAbsoluteTimeGetCurrent();
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.05, 0) == runloop.TIMED_OUT && object.quasar_CFAbsoluteTimeGetCurrent() - t0 >= 0.04, "fd: an earlier wake-up does not end a later wait early");
    unsafe { check.that(FD_WAITS >= 1 && FD_WAITS <= 5, "fd: a wake-up wakes one wait"); }
    runloop.quasar_CFRunLoopRemoveObserver(rl, o, m);
    object.release(o);
    runloop.quasar_CFFileDescriptorInvalidate(f);
    c_int fl = 0;
    unsafe { fl = fcntl(p[0], 1); }
    check.that(runloop.quasar_CFFileDescriptorIsValid(f) == 0 && runloop.quasar_CFRunLoopSourceIsValid(src) == 0 && fl == -1, "fd: invalidated, source too, descriptor closed");
    check.that(runloop.quasar_CFRunLoopContainsSource(rl, src, m) == 0, "fd: its source left the run loop");
    check.that(runloop.quasar_CFFileDescriptorCreateRunLoopSource(0, f, 0) == 0, "fd: no source for an invalid one");
    check.that(runloop.quasar_CFFileDescriptorCreate(0, -3, 0, 0, 0) == 0, "fd: a negative descriptor is refused");
    object.release(src);
    object.release(f);
    unsafe { c_int r = close(p[1]); }
}

void test_runloop() {
    u64 rl = runloop.quasar_CFRunLoopGetCurrent();
    check.that(runloop.is_runloop(rl) && runloop.quasar_CFRunLoopGetCurrent() == rl, "runloop: one per thread");
    u64 m = string.from_str("test.mode");
    u64 m2 = string.from_str("test.mode2");
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 1.0, 0) == runloop.FINISHED, "runloop: an empty mode finishes");
    f64 now = object.quasar_CFAbsoluteTimeGetCurrent();
    u64[5] ctx = {0, 7, base.fn_addr(quasar_test_rl_retain), base.fn_addr(quasar_test_rl_release), 0};
    u64 late = 0;
    u64 early = 0;
    unsafe {
        late = runloop.quasar_CFRunLoopTimerCreate(0, now - 0.01, 0.0, 0, 0, base.fn_addr(quasar_test_rl_timer), u64(addr(&ctx[0])));
        ctx[1] = 3;
        early = runloop.quasar_CFRunLoopTimerCreate(0, now - 0.02, 0.0, 0, 0, base.fn_addr(quasar_test_rl_timer), u64(addr(&ctx[0])));
        check.that(RL_RETAINS == 2, "runloop: the context info is retained");
    }
    runloop.quasar_CFRunLoopAddTimer(rl, late, m);
    runloop.quasar_CFRunLoopAddTimer(rl, early, m);
    runloop.quasar_CFRunLoopAddTimer(rl, early, m);
    check.that(runloop.quasar_CFRunLoopContainsTimer(rl, early, m) != 0 && runloop.quasar_CFRunLoopContainsTimer(rl, early, m2) == 0, "runloop: contains, by mode");
    check.that(runloop.quasar_CFRunLoopGetNextTimerFireDate(rl, m) == now - 0.02, "runloop: next fire date");
    check.that(runloop.quasar_CFRunLoopGetNextTimerFireDate(rl, m2) == 0.0, "runloop: no timers, 0");
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 5.0, 0) == runloop.FINISHED, "runloop: finishes when the timers are done");
    unsafe {
        check.that(RL_FIRED == 2 && RL_ORDER[0] == 3 && RL_ORDER[1] == 7, "runloop: timers due together fire once each, in date order");
        check.that(RL_RETAINS == 0, "runloop: one-shot timers release their info");
    }
    check.that(runloop.quasar_CFRunLoopTimerIsValid(early) == 0, "runloop: one-shot timers end");
    u64[5] got = {};
    unsafe { runloop.quasar_CFRunLoopTimerGetContext(early, u64(addr(&got[0]))); }
    check.that(got[1] == 0, "runloop: an invalidated timer has no info");
    object.release(late);
    object.release(early);

    // A repeating timer behind by several intervals fires once; its next
    // date stays on its schedule (start + a whole number of intervals).
    f64 start = object.quasar_CFAbsoluteTimeGetCurrent() - 0.055;
    u64 rep = runloop.quasar_CFRunLoopTimerCreate(0, start, 0.01, 0, 0, base.fn_addr(quasar_test_rl_timer), 0);
    runloop.quasar_CFRunLoopAddTimer(rl, rep, m);
    u64 before = rl_fired();
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.0, 0) == runloop.TIMED_OUT, "runloop: zero seconds times out");
    check.that(rl_fired() == before + 1, "runloop: a late repeating timer fires once");
    check.that(runloop.quasar_CFRunLoopTimerGetNextFireDate(rep) > object.quasar_CFAbsoluteTimeGetCurrent(), "runloop: its next date is after now");
    f64 steps = (runloop.quasar_CFRunLoopTimerGetNextFireDate(rep) - start) / 0.01;
    f64 off = steps - f64(i64(steps + 0.5));
    check.that(off < 0.001 && off > -0.001, "runloop: ... and keeps the timer's phase");
    check.that(runloop.quasar_CFRunLoopTimerDoesRepeat(rep) != 0 && runloop.quasar_CFRunLoopTimerIsValid(rep) != 0, "runloop: it repeats");
    runloop.quasar_CFRunLoopRemoveTimer(rl, rep, m);
    check.that(runloop.quasar_CFRunLoopContainsTimer(rl, rep, m) == 0 && runloop.quasar_CFRunLoopTimerIsValid(rep) != 0, "runloop: removed, still valid");
    runloop.quasar_CFRunLoopTimerInvalidate(rep);
    object.release(rep);

    // The common modes.
    u64 tc = runloop.quasar_CFRunLoopTimerCreate(0, object.quasar_CFAbsoluteTimeGetCurrent(), 0.0, 0, 0, base.fn_addr(quasar_test_rl_timer), 0);
    runloop.quasar_CFRunLoopAddTimer(rl, tc, runloop.common_modes());
    check.that(runloop.quasar_CFRunLoopContainsTimer(rl, tc, m2) == 0, "runloop: common modes do not cover other modes");
    runloop.quasar_CFRunLoopAddCommonMode(rl, m2);
    check.that(runloop.quasar_CFRunLoopContainsTimer(rl, tc, m2) != 0, "runloop: ... until they are common modes");
    before = rl_fired();
    // This is the main thread's run loop: a common mode is never empty
    // there (the main dispatch queue), so the run times out.
    i32 r = runloop.quasar_CFRunLoopRunInMode(m2, 0.02, 0);
    check.that(rl_fired() == before + 1 && r == runloop.TIMED_OUT, "runloop: a common-modes timer fires in a common mode");
    object.release(tc);

    // Sources and observers.
    u64[10] sctx = {0, 5, 0, 0, 0, 0, 0, 0, 0, base.fn_addr(quasar_test_rl_perform)};
    u64 src = 0;
    unsafe { src = runloop.quasar_CFRunLoopSourceCreate(0, 0, u64(addr(&sctx[0]))); }
    sctx[0] = 1;
    u64 port = 0;
    unsafe { port = runloop.quasar_CFRunLoopSourceCreate(0, 0, u64(addr(&sctx[0]))); }
    check.that(src != 0 && port == 0, "runloop: version-0 sources; version 1 refused");
    runloop.quasar_CFRunLoopAddSource(rl, src, m);
    u64 obs = runloop.quasar_CFRunLoopObserverCreate(0, 0x0fffffff, 0, 0, base.fn_addr(quasar_test_rl_observe), 0);
    runloop.quasar_CFRunLoopAddObserver(rl, obs, m);
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.005, 1) == runloop.TIMED_OUT, "runloop: a source that is not signalled");
    unsafe { check.that(RL_PERFORMED == 0 && RL_SEEN == 1, "runloop: a one-shot observer sees one activity"); }
    check.that(runloop.quasar_CFRunLoopObserverIsValid(obs) == 0, "runloop: ... and ends");
    runloop.quasar_CFRunLoopSourceSignal(src);
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 1.0, 1) == runloop.HANDLED_SOURCE, "runloop: a signalled source is handled");
    unsafe { check.that(RL_PERFORMED == 1, "runloop: performed once"); }
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 0.01, 0) == runloop.TIMED_OUT, "runloop: handled, the source is no longer signalled");
    unsafe { check.that(RL_PERFORMED == 1, "runloop: ... and is not performed again"); }
    runloop.quasar_CFRunLoopStop(rl);
    check.that(runloop.quasar_CFRunLoopRunInMode(m, 1.0, 0) == runloop.STOPPED, "runloop: stopped before running");
    runloop.quasar_CFRunLoopSourceInvalidate(src);
    check.that(runloop.quasar_CFRunLoopContainsSource(rl, src, m) == 0 && runloop.quasar_CFRunLoopRunInMode(m, 1.0, 0) == runloop.FINISHED, "runloop: an invalidated source leaves");
    object.release(src);
    object.release(obs);

    // The names.
    u32 wrong = 0;
    for (u32 i = 0; i < runloop.COUNT; i++) {
        if (frameworks.resolve(frameworks.CORE_FOUNDATION, runloop.name(i)) is some(a)) {
            if (a != runloop.address(i)) wrong++;
        } else {
            wrong++;
        }
    }
    check.that(wrong == 0 && runloop.name(runloop.COUNT).len == 0, "runloop: names resolve");
    if (frameworks.resolve(frameworks.CORE_FOUNDATION, "_kCFRunLoopDefaultMode") is some(a)) {
        check.that(string.equal(base.load64(a), string.from_str("kCFRunLoopDefaultMode")), "runloop: kCFRunLoopDefaultMode");
    }
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSDefaultRunLoopMode").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSTimer").is_some(), "runloop: Foundation's names");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSThreadWillExitNotification").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_NSWillBecomeMultiThreadedNotification").is_some(), "threads: the notification names");
    u32 cls = 0;
    str[7] names = {"_OBJC_CLASS_$_NSNotification", "_OBJC_CLASS_$_NSNotificationCenter", "_OBJC_METACLASS_$_NSThread", "_OBJC_CLASS_$_NSLock", "_OBJC_CLASS_$_NSRecursiveLock", "_OBJC_CLASS_$_NSCondition", "_OBJC_METACLASS_$_NSConditionLock"};
    for (usize i = 0; i < 7; i++) {
        if (frameworks.resolve(frameworks.FOUNDATION, names[i]).is_some()) cls++;
    }
    check.that(cls == 7 && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSOperationQueue").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSBlockOperation").is_some(), "threads: the classes, and the operation classes");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSUndefinedKeyException").is_some(), "kvc: NSUndefinedKeyException");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_NSKeyValueChangeNewKey").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_NSKeyValueChangeNotificationIsPriorKey").is_some(), "kvo: the change keys");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSPredicate").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSExpression").is_some(), "predicate: the classes");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSUndoManager").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_NSUndoManagerDidUndoChangeNotification").is_some(), "undo: the class and a notification name");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSRegularExpression").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSTextCheckingResult").is_some(), "regex: the classes");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSNumberFormatter").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSByteCountFormatter").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSDateFormatter").is_some(), "formatters: the classes");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSAttributedString").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSMutableAttributedString").is_some(), "attributed strings: the classes");
    check.that(frameworks.resolve(frameworks.FOUNDATION, "_OBJC_CLASS_$_NSTask").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_OBJC_METACLASS_$_NSPipe").is_some() && frameworks.resolve(frameworks.FOUNDATION, "_NSTaskDidTerminateNotification").is_some(), "tasks: the classes and the notification name");
    object.release(m);
    object.release(m2);
}

// A5: what the GTK backend makes of keys and modifiers (wtype's keyboard
// has its own key codes, so tests/window cannot check these), and the
// pasteboard's MIME types.
bool rect_is(geometry.Rect r, f64 x, f64 y, f64 w, f64 h) {
    return r.origin.x == x && r.origin.y == y && r.size.width == w && r.size.height == h;
}
void test_controls() {
    check.that(control.progress_fraction(25.0, 0.0, 100.0) == 0.25 && control.progress_fraction(15.0, 10.0, 30.0) == 0.25,
               "progress: (value - min) / (max - min)");
    check.that(control.progress_fraction(-5.0, 0.0, 100.0) == 0.0 && control.progress_fraction(150.0, 0.0, 100.0) == 1.0,
               "progress: within 0..1");
    check.that(control.progress_fraction(5.0, 10.0, 10.0) == 0.0 && control.progress_fraction(5.0, 10.0, 0.0) == 0.0,
               "progress: an empty or inverted range is 0");
    geometry.Rect b = geometry.Rect{geometry.Point{0.0, 0.0}, geometry.Size{100.0, 50.0}};
    geometry.Size big = geometry.Size{200.0, 50.0};
    geometry.Size small = geometry.Size{20.0, 10.0};
    check.that(rect_is(control.image_rect(b, big, 0, 0, false), 0.0, 12.5, 100.0, 25.0),
               "image view: proportionally down shrinks a large image, centred");
    check.that(rect_is(control.image_rect(b, small, 0, 0, false), 40.0, 20.0, 20.0, 10.0),
               "image view: proportionally down leaves a small image");
    check.that(rect_is(control.image_rect(b, small, 3, 0, false), 0.0, 0.0, 100.0, 50.0),
               "image view: proportionally up or down fills the limiting axis");
    check.that(rect_is(control.image_rect(b, small, 1, 0, false), 0.0, 0.0, 100.0, 50.0), "image view: axes independently");
    check.that(rect_is(control.image_rect(b, big, 2, 0, false), -50.0, 0.0, 200.0, 50.0), "image view: no scaling");
    check.that(rect_is(control.image_rect(b, small, 2, 2, false), 0.0, 40.0, 20.0, 10.0) &&
               rect_is(control.image_rect(b, small, 2, 2, true), 0.0, 0.0, 20.0, 10.0),
               "image view: top left, unflipped and flipped");
    check.that(rect_is(control.image_rect(b, small, 2, 7, false), 80.0, 0.0, 20.0, 10.0) &&
               rect_is(control.image_rect(b, small, 2, 8, false), 80.0, 20.0, 20.0, 10.0),
               "image view: bottom right, right");
}

void test_fields() {
    check.that(fields.slider_value(0.5, 0.0, 100.0, 0, false) == 50.0 && fields.slider_value(1.5, 0.0, 100.0, 0, false) == 100.0 &&
               fields.slider_value(-1.0, 10.0, 20.0, 0, false) == 10.0, "slider: a position's value, within min and max");
    check.that(fields.slider_value(0.3, 0.0, 100.0, 5, true) == 25.0 && fields.slider_value(0.3, 0.0, 100.0, 5, false) == 30.0,
               "slider: tick mark values only snap to the nearest");
    check.that(fields.tick_value(2, 0.0, 100.0, 5) == 50.0 && fields.tick_value(0, 3.0, 9.0, 1) == 3.0, "slider: tick mark values");
    check.that(fields.closest_tick(37.0, 0.0, 100.0, 5) == 25.0 && fields.closest_tick(38.0, 0.0, 100.0, 5) == 50.0 &&
               fields.closest_tick(500.0, 0.0, 100.0, 5) == 100.0 && fields.closest_tick(-3.0, 0.0, 100.0, 5) == 0.0,
               "slider: the closest tick mark, ends clamped");
    check.that(fields.slider_step(50.0, 0.0, 100.0, 0, true) == 55.0 && fields.slider_step(2.0, 0.0, 100.0, 0, false) == 0.0,
               "slider keys: a twentieth of the range, clamped");
    check.that(fields.slider_step(25.0, 0.0, 100.0, 5, true) == 50.0 && fields.slider_step(30.0, 0.0, 100.0, 5, false) == 25.0 &&
               fields.slider_step(30.0, 0.0, 100.0, 5, true) == 50.0, "slider keys: to the next tick mark");
    check.that(fields.stepper_next(5.0, 1.0, 0.0, 6.0, false, true) == 6.0 && fields.stepper_next(6.0, 1.0, 0.0, 6.0, false, true) == 6.0,
               "stepper: steps up and stops at the maximum");
    check.that(fields.stepper_next(6.0, 1.0, 0.0, 6.0, true, true) == 0.0 && fields.stepper_next(0.0, 1.0, 0.0, 6.0, true, false) == 6.0,
               "stepper: wraps with valueWraps");
    check.that(fields.stepper_next(0.5, 1.0, 0.0, 6.0, false, false) == 0.0, "stepper: stops at the minimum");
    check.that(fields.segment_extra(100.0, 2, 160.0) == 30.0 && fields.segment_extra(100.0, 0, 160.0) == 0.0 &&
               fields.segment_extra(100.0, 2, 80.0) == 0.0, "segments: the room left, shared among the free segments");
    u64 s = string.from_str("ab \u{1F600}c_d9 e");
    check.that(fields.step_index(s, 3, true) == 5 && fields.step_index(s, 5, false) == 3 && fields.step_index(s, 0, false) == 0 &&
               fields.step_index(s, 11, true) == 11, "field editor: a step keeps surrogate pairs together");
    check.that(fields.word_start(s, 7) == 5 && fields.word_end(s, 7) == 9 && fields.word_start(s, 1) == 0 && fields.word_end(s, 1) == 2,
               "field editor: words for a double click");
    check.that(fields.word_start(s, 3) == 3 && fields.word_end(s, 3) == 3, "field editor: no word at a space");
    object.release(s);
}

// A key equivalent's label (APPKIT.md AD-9) is s.
bool label_is(str key, u64 mask, str want) {
    u64 k = string.from_str(key);
    u64 l = menu.key_label(k, mask);
    u64 w = string.from_str(want);
    bool r = l != 0 && object.equal(l, w);
    if (l != 0) object.release(l);
    object.release(w);
    object.release(k);
    return r;
}
void test_menus() {
    bool sup = gtkwin.super_is_command();
    check.that(label_is("n", event.COMMAND, sup ? "Super+N" : "Ctrl+N"), "key labels: Command is Ctrl (Super in super mode)");
    check.that(label_is("D", event.COMMAND, sup ? "Super+Shift+D" : "Ctrl+Shift+D"), "key labels: a capital implies Shift");
    check.that(label_is("z", event.COMMAND | event.SHIFT | event.OPTION, sup ? "Super+Alt+Shift+Z" : "Ctrl+Alt+Shift+Z"),
               "key labels: modifier order Ctrl, Alt, Shift");
    check.that(label_is("\r", 0, "Return") && label_is("\u{F701}", event.CONTROL, "Ctrl+Down") && label_is("\u{F70F}", 0, "F12") &&
                   label_is("\u{F704}", 0, "F1") && label_is(" ", event.OPTION, "Alt+Space"),
               "key labels: named keys");
    u64 nokey = string.from_str("");
    check.that(menu.key_label(nokey, event.COMMAND) == 0 && menu.key_label(0, 0) == 0, "key labels: none without a key");
    object.release(nokey);
}

void test_scroll() {
    geometry.Rect slot = geometry.Rect{geometry.Point{2.0, 2.0}, geometry.Size{11.0, 100.0}};
    check.that(rect_is(scroll.knob_in(slot, true, 0.0, 0.5), 2.0, 52.0, 11.0, 50.0) &&
                   rect_is(scroll.knob_in(slot, true, 1.0, 0.5), 2.0, 2.0, 11.0, 50.0),
               "scroller: a vertical knob's value 0 is at the top, 1 at the bottom");
    check.that(rect_is(scroll.knob_in(slot, true, 0.0, 0.01), 2.0, 82.0, 11.0, 20.0), "scroller: the knob is at least 20 points long");
    geometry.Rect hslot = geometry.Rect{geometry.Point{2.0, 2.0}, geometry.Size{100.0, 11.0}};
    check.that(rect_is(scroll.knob_in(hslot, false, 0.5, 0.25), 39.5, 2.0, 25.0, 11.0), "scroller: a horizontal knob from the left");
    check.that(rect_is(scroll.knob_in(slot, true, 0.0, 2.0), 2.0, 2.0, 11.0, 100.0), "scroller: the knob fills the slot at most");
    geometry.Size c = scroll.content_for(geometry.Size{200.0, 150.0}, true, true, 1);
    check.that(c.width == 183.0 && c.height == 133.0, "scroll view: the content inside a border and two scrollers");
    geometry.Size d = scroll.content_for(geometry.Size{10.0, 10.0}, true, true, 2);
    check.that(d.width == 0.0 && d.height == 0.0, "scroll view: no negative content size");
}

// One constraint c0 + a*x[v] (+ b*x[w]) REL 0.
u64 con(u64 s, u64 rel, f64 p, f64 c, u64 v, f64 a, u64 w, f64 b) {
    u64 i = lsolve.add(s, rel, p, c);
    lsolve.term(s, i, v, a);
    if (b != 0.0) lsolve.term(s, i, w, b);
    return i;
}
void test_lsolve() {
    u64 s = lsolve.create(2);
    u64 a = con(s, lsolve.EQ, 1000.0, -10.0, 0, 1.0, 0, 0.0);          // x0 = 10
    u64 b = con(s, lsolve.EQ, 1000.0, -20.0, 1, 1.0, 0, -1.0);         // x1 = x0 + 20
    check.that(lsolve.solve(s) == 0 && lsolve.value(s, 0) == 10.0 && lsolve.value(s, 1) == 30.0, "solver: required equalities");
    lsolve.destroy(s);
    s = lsolve.create(1);
    a = con(s, lsolve.EQ, 750.0, -100.0, 0, 1.0, 0, 0.0);              // x = 100 @750
    b = con(s, lsolve.EQ, 250.0, -50.0, 0, 1.0, 0, 0.0);               // x = 50 @250
    check.that(lsolve.solve(s) == 0 && lsolve.value(s, 0) == 100.0, "solver: the higher priority wins");
    u64 c = con(s, lsolve.LE, 1000.0, -80.0, 0, 1.0, 0, 0.0);          // x <= 80
    check.that(lsolve.solve(s) == 0 && lsolve.value(s, 0) == 80.0, "solver: a required inequality bounds an optional equality");
    lsolve.destroy(s);
    s = lsolve.create(1);
    a = con(s, lsolve.EQ, 750.0, 0.0, 0, 1.0, 0, 0.0);                 // x = 0 @750
    for (u64 i = 0; i < 50; i++) b = con(s, lsolve.EQ, 749.0, -10.0, 0, 1.0, 0, 0.0);   // fifty x = 10 @749
    check.that(lsolve.solve(s) == 0 && lsolve.value(s, 0) == 0.0, "solver: priorities are lexicographic (no sum of lower errors outweighs a higher one)");
    lsolve.destroy(s);
    s = lsolve.create(1);
    a = con(s, lsolve.GE, 1000.0, -5.0, 0, 1.0, 0, 0.0);               // x >= 5
    b = con(s, lsolve.EQ, 250.0, 0.0, 0, 1.0, 0, 0.0);                 // x = 0 @250
    check.that(lsolve.solve(s) == 0 && lsolve.value(s, 0) == 5.0, "solver: as close as a lower bound allows");
    lsolve.destroy(s);
    s = lsolve.create(2);
    a = con(s, lsolve.EQ, 1000.0, 30.0, 0, 1.0, 0, 0.0);               // x0 = -30
    b = con(s, lsolve.EQ, 1000.0, 0.0, 1, 2.0, 0, -1.0);               // 2 x1 = x0
    check.that(lsolve.solve(s) == 0 && lsolve.value(s, 0) == -30.0 && lsolve.value(s, 1) == -15.0, "solver: negative values and multipliers");
    lsolve.destroy(s);
    s = lsolve.create(1);
    a = con(s, lsolve.EQ, 1000.0, -10.0, 0, 1.0, 0, 0.0);              // x = 10
    b = con(s, lsolve.EQ, 1000.0, -20.0, 0, 1.0, 0, 0.0);              // x = 20 (unsatisfiable)
    c = con(s, lsolve.GE, 1000.0, -5.0, 0, 1.0, 0, 0.0);               // x >= 5 (still holds)
    check.that(lsolve.solve(s) == 1 && !lsolve.broken(s, a) && lsolve.broken(s, b) && !lsolve.broken(s, c) && lsolve.value(s, 0) == 10.0,
               "solver: an unsatisfiable required constraint is broken (the later one), the rest hold");
    lsolve.destroy(s);
    // Two views side by side in 300 points with 20 between and at the
    // edges (the right one at most): widths equal (required), at least 50
    // (@750), wanting 200 (@250): 120 each.
    s = lsolve.create(4);   // l1 w1 l2 w2
    a = con(s, lsolve.EQ, 1000.0, -20.0, 0, 1.0, 0, 0.0);
    a = con(s, lsolve.EQ, 1000.0, -20.0, 2, 1.0, 0, -1.0);      // l2 = l1 + w1 + 20
    lsolve.term(s, a, 1, -1.0);
    a = con(s, lsolve.LE, 1000.0, -280.0, 2, 1.0, 3, 1.0);      // l2 + w2 <= 280
    a = con(s, lsolve.EQ, 1000.0, 0.0, 1, 1.0, 3, -1.0);        // w1 = w2
    a = con(s, lsolve.GE, 750.0, -50.0, 1, 1.0, 0, 0.0);
    a = con(s, lsolve.EQ, 250.0, -200.0, 1, 1.0, 0, 0.0);
    check.that(lsolve.solve(s) == 0 && lsolve.value(s, 0) == 20.0 && lsolve.value(s, 1) == 120.0 && lsolve.value(s, 2) == 160.0 &&
                   lsolve.value(s, 3) == 120.0, "solver: two equal views growing towards 200 until the right margin stops them");
    lsolve.destroy(s);
}

void test_desktop_input() {
    check.that(gtkwin.mac_code(30) == 0x00 && gtkwin.mac_code(31) == 0x01 && gtkwin.mac_code(44) == 0x06,
               "key codes: A S Z are kVK_ANSI_A S Z (0 1 6)");
    check.that(gtkwin.mac_code(16) == 0x0C && gtkwin.mac_code(21) == 0x10 && gtkwin.mac_code(35) == 0x04,
               "key codes: Q Y H (0x0C 0x10 0x04, by position, not letter order)");
    check.that(gtkwin.mac_code(2) == 0x12 && gtkwin.mac_code(6) == 0x17 && gtkwin.mac_code(7) == 0x16 && gtkwin.mac_code(11) == 0x1D,
               "key codes: digits 1 5 6 0 (0x12 0x17 0x16 0x1D)");
    check.that(gtkwin.mac_code(28) == 0x24 && gtkwin.mac_code(14) == 0x33 && gtkwin.mac_code(111) == 0x75 && gtkwin.mac_code(1) == 0x35,
               "key codes: Return, Backspace (Delete), forward delete, Escape");
    check.that(gtkwin.mac_code(105) == 0x7B && gtkwin.mac_code(106) == 0x7C && gtkwin.mac_code(103) == 0x7E && gtkwin.mac_code(108) == 0x7D,
               "key codes: the arrows");
    check.that(gtkwin.mac_code(59) == 0x7A && gtkwin.mac_code(63) == 0x60 && gtkwin.mac_code(88) == 0x6F, "key codes: F1 F5 F12");
    check.that(gtkwin.mac_code(29) == 0x3B && gtkwin.mac_code(42) == 0x38 && gtkwin.mac_code(125) == 0x37 && gtkwin.mac_code(100) == 0x3D,
               "key codes: Ctrl Shift Super right-Alt");
    check.that(gtkwin.mac_code(86) == 0x0A && gtkwin.mac_code(96) == 0x4C, "key codes: the ISO key, keypad Enter");
    check.that(gtkwin.mac_code(0) == 0xffff && gtkwin.mac_code(240) == 0xffff, "key codes: none for unknown keys");
    check.that(gtkwin.key_char(0xff51) == 0xF702 && gtkwin.key_char(0xff52) == 0xF700 && gtkwin.key_char(0xffbe) == 0xF704 &&
               gtkwin.key_char(0xffc9) == 0xF70F, "key characters: arrows and F1..F12 are AppKit's function characters");
    check.that(gtkwin.key_char(0xff08) == 0x7F && gtkwin.key_char(0xffff) == 0xF728 && gtkwin.key_char(0xfe20) == 0x19,
               "key characters: Backspace is DEL, Delete is forward delete, Shift+Tab is backtab");
    check.that(gtkwin.key_char(0x61) == 0, "key characters: none without GTK for others");
    // GDK's state bits: Shift 1, Lock 2, Control 4, Alt 8, Super 1<<26.
    check.that(gtkwin.flags_of(1) == event.SHIFT && gtkwin.flags_of(8) == event.OPTION, "modifiers: Shift, Alt is Option");
    check.that(gtkwin.flags_of(4) == event.COMMAND && gtkwin.flags_of(67108864) == 0, "modifiers: Ctrl is Command, Super nothing (AD-9 default)");
    check.that(gtkwin.flags_of(2) == 65536, "modifiers: Caps Lock");
    check.that(gtkwin.flags_of(0) == 0, "modifiers: none");
    check.that(pasteboard.mime(0) == "text/plain;charset=utf-8" && pasteboard.mime(1) == "image/png" &&
               pasteboard.mime(3) == "text/uri-list" && pasteboard.mime(6) == "text/html", "pasteboard: MIME types");
    check.that(pasteboard.mime(7) == "", "pasteboard: no MIME type for a pasteboard name");
    check.that(pasteboard.type_index(pasteboard.type_string(0)) == 0 && pasteboard.type_index(pasteboard.type_string(5)) == 5,
               "pasteboard: type strings back to their index");
    check.that(pasteboard.type_index(string.from_str("com.example.private")) == pasteboard.NTYPES, "pasteboard: other types are not known");
    check.that(pasteboard.type_index(0) == pasteboard.NTYPES, "pasteboard: no type");
}

// The address framework id resolves n to, or 0.
u64 resolved(u32 id, str n) {
    if (frameworks.resolve(id, n) is some(a)) return a;
    return 0;
}

// The framework id of install name n, or 99.
u32 found_framework(str n) {
    if (frameworks.find(n) is some(i)) return i;
    return 99;
}

i32 main() {
    test_tables();
    test_numbers();
    test_strings();
    test_text();
    test_dictionary();
    test_sets();
    test_charsets();
    test_errors();
    test_uuids();
    test_dates();
    test_calendar();
    test_locale();
    test_url();
    test_plist();
    test_plist_formats();
    test_json();
    test_localizations();
    test_prefs();
    test_json_rfc();
    test_json_wide_surrogates();
    test_runloop();
    test_file_descriptors();
    test_paths();
    test_desktop_input();
    test_controls();
    test_fields();
    test_menus();
    test_scroll();
    test_lsolve();
    return check.finish("test_frameworks");
}
