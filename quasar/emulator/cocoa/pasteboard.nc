// emulator.cocoa.pasteboard: NSPasteboard (docs/FRAMEWORKS.md §7d,
// docs/APPKIT.md A5), from AppKit's documentation.
//
// A pasteboard holds data by type (a UTI string such as
// NSPasteboardTypeString, "public.utf8-plain-text"). clearContents (and
// declareTypes:owner:) empties it and returns the new changeCount;
// setData:forType:, setString:forType: and writeObjects: (strings, and
// URLs as NSPasteboardTypeFileURL or NSPasteboardTypeURL) add to it;
// dataForType:, stringForType:, types, availableTypeFromArray: and
// readObjectsForClasses:options: (NSString, NSURL) read it. writeObjects:
// keeps every object it wrote (the first of each type is what that type
// reads), and readObjectsForClasses:options: answers all of those of the
// classes wanted, in order (until the next clear).
//
// Pasteboards by name live in the process. The general pasteboard is also
// the desktop's clipboard when the window system is connected
// (cocoa/gtkwin.nc): what the program writes is offered to other
// programs in the MIME types below, and when another program owns the
// clipboard, reading asks it (the program waits for the answer, at most
// two seconds). The types and MIME types:
//   public.utf8-plain-text   text/plain;charset=utf-8 (and text/plain)
//   public.png               image/png
//   public.tiff              image/tiff
//   public.file-url, public.url   text/uri-list (one URL)
//   public.rtf               text/rtf
//   public.html              text/html
// Other types stay in the process. changeCount also counts the other
// programs' changes to the clipboard.
//
// Not done: NSPasteboardItem and pasteboardItems, property lists
// (setPropertyList:forType:), promised data (owner callbacks), the
// find and drag pasteboards' sharing (they are per process).
@mode(controlled) module emulator.cocoa.pasteboard;
import emulator.cocoa.gtkwin;
import emulator.cocoa.msg;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.url;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.nsobject;

// The instance: +8 name, +16 data by type (NSMutableDictionary), +24 the
// types in order (NSMutableArray), +32 changeCount, +40 1 for the general
// one, +48 the objects writeObjects: wrote since the last clear (an
// NSMutableArray, or 0).
constexpr u32 SIZE = 56;
constexpr u64 P_OBJECTS = 48;
static u64[2] CLS = {};
public u64 pasteboard_class() { unsafe { return CLS[0]; } }

// ---- names and types --------------------------------------------------------------------------

constexpr u32 NNAMES = 10;
str<'static> value(u32 i) {
    switch (i) {
        case 0: return "public.utf8-plain-text";
        case 1: return "public.png";
        case 2: return "public.tiff";
        case 3: return "public.file-url";
        case 4: return "public.url";
        case 5: return "public.rtf";
        case 6: return "public.html";
        case 7: return "Apple CFPasteboard general";
        case 8: return "Apple CFPasteboard find";
        case 9: return "Apple CFPasteboard drag";
        default: return "";
    }
}
str<'static> symbol(u32 i) {
    switch (i) {
        case 0: return "_NSPasteboardTypeString";
        case 1: return "_NSPasteboardTypePNG";
        case 2: return "_NSPasteboardTypeTIFF";
        case 3: return "_NSPasteboardTypeFileURL";
        case 4: return "_NSPasteboardTypeURL";
        case 5: return "_NSPasteboardTypeRTF";
        case 6: return "_NSPasteboardTypeHTML";
        case 7: return "_NSPasteboardNameGeneral";
        case 8: return "_NSPasteboardNameFind";
        case 9: return "_NSPasteboardNameDrag";
        default: return "";
    }
}
// The MIME type the desktop uses for a type (index into value), or "".
public str<'static> mime(u32 i) {
    switch (i) {
        case 0: return "text/plain;charset=utf-8";
        case 1: return "image/png";
        case 2: return "image/tiff";
        case 3: return "text/uri-list";
        case 4: return "text/uri-list";
        case 5: return "text/rtf";
        case 6: return "text/html";
        default: return "";
    }
}
public constexpr u32 NTYPES = 7;
static u64[10] STRINGS = {};
static u64[10] CELLS = {};
void init_strings() {
    unsafe {
        if (STRINGS[0] != 0) return;
        for (u32 i = 0; i < NNAMES; i++) {
            u64 s = string.from_str(value(i));
            base.store32(s + 12, 0xffffffff);
            STRINGS[usize(i)] = s;
        }
    }
}
public u64 type_string(u32 i) {
    init_strings();
    unsafe { return STRINGS[usize(i)]; }
}
// The index of a known type, or NTYPES.
public u32 type_index(u64 t) {
    init_strings();
    for (u32 i = 0; i < NTYPES; i++) {
        unsafe { if (t != 0 && object.equal(t, STRINGS[usize(i)])) return i; }
    }
    return NTYPES;
}

// ---- the pasteboards ---------------------------------------------------------------------------

static u64[64] BOARDS = {};   // by name (retained)
static u64 NBOARDS = 0;
static u64 UNIQUE = 0;

u64 make(u64 name) {
    u64 p = nsobject.create(pasteboard_class(), 0);
    base.store64(p + 8, msg.send0(name, fbase.sel("copy")));
    base.store64(p + 16, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEDICTIONARY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    base.store64(p + 24, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    if (object.equal(name, type_string(7))) base.store64(p + 40, 1);
    return p;
}
public extern "C" u64 quasar_NSPasteboard_withName(u64 c, u64 cmd, u64 name) {
    if (name == 0) return quasar_NSPasteboard_general(c, cmd);
    unsafe {
        for (u64 i = 0; i < NBOARDS; i++) {
            if (object.equal(base.load64(BOARDS[usize(i)] + 8), name)) return BOARDS[usize(i)];
        }
        if (NBOARDS == 64) fbase.raise(fbase.GENERIC, "+[NSPasteboard pasteboardWithName:]: more than 64 pasteboards");
        u64 p = make(name);
        BOARDS[usize(NBOARDS)] = p;
        NBOARDS++;
        return p;
    }
}
public extern "C" u64 quasar_NSPasteboard_general(u64 c, u64 cmd) { return quasar_NSPasteboard_withName(c, cmd, type_string(7)); }
public extern "C" u64 quasar_NSPasteboard_unique(u64 c, u64 cmd) {
    u8[48] b = {};
    unsafe { UNIQUE++; }
    buf.Buf nb = buf.make();
    buf.text(&mut nb, "Quasar pasteboard ");
    unsafe { buf.unsigned(&mut nb, UNIQUE); }
    u64 n = fbase.ar(string.from_bytes(nb.p, nb.len, string.ENC_UTF8));
    buf.release(&mut nb);
    return quasar_NSPasteboard_withName(c, cmd, n);
}
public extern "C" u64 quasar_NSPasteboard_name(u64 p, u64 cmd) { return base.load64(p + 8); }

bool shared(u64 p) { return base.load64(p + 40) != 0 && gtkwin.connected(); }

public extern "C" i64 quasar_NSPasteboard_changeCount(u64 p, u64 cmd) {
    u64 n = base.load64(p + 32);
    if (shared(p)) n = n + gtkwin.clip_foreign_changes();
    return i64(n);
}
public extern "C" i64 quasar_NSPasteboard_clearContents(u64 p, u64 cmd) {
    u64 x = msg.send0(base.load64(p + 16), fbase.sel("removeAllObjects"));
    x = msg.send0(base.load64(p + 24), fbase.sel("removeAllObjects"));
    if (base.load64(p + P_OBJECTS) != 0) x = msg.send0(base.load64(p + P_OBJECTS), fbase.sel("removeAllObjects"));
    base.store64(p + 32, base.load64(p + 32) + 1);
    if (shared(p)) publish(p);
    return quasar_NSPasteboard_changeCount(p, cmd);
}
public extern "C" i64 quasar_NSPasteboard_declareTypes(u64 p, u64 cmd, u64 types, u64 owner) {
    i64 n = quasar_NSPasteboard_clearContents(p, cmd);
    quasar_NSPasteboard_addTypes(p, cmd, types, owner);
    return n;
}
public extern "C" i64 quasar_NSPasteboard_addTypes(u64 p, u64 cmd, u64 types, u64 owner) {
    if (types == 0) return quasar_NSPasteboard_changeCount(p, cmd);
    u64 order = base.load64(p + 24);
    u64 n = msg.send0(types, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 t = msg.send1(types, msg.get(msg.OBJECT_AT_INDEX), i);
        if (!msg.send1_bool(order, fbase.sel("containsObject:"), t)) {
            u64 x = msg.send1(order, msg.get(msg.ADD_OBJECT), t);
        }
    }
    return quasar_NSPasteboard_changeCount(p, cmd);
}
// Offers the general pasteboard's data to the desktop.
void publish(u64 p) {
    gtkwin.clip_begin();
    u64 order = base.load64(p + 24);
    u64 n = msg.send0(order, fbase.sel("count"));
    bool uri = false;
    for (u64 i = 0; i < n; i++) {
        u64 t = msg.send1(order, msg.get(msg.OBJECT_AT_INDEX), i);
        u32 k = type_index(t);
        if (k == NTYPES) continue;
        if (k == 3 || k == 4) {
            if (uri) continue;
            uri = true;
        }
        u64 d = local_data(p, t);
        if (d == 0) continue;
        u64 bp = cfdata.quasar_CFDataGetBytePtr(d);
        u64 len = u64(cfdata.quasar_CFDataGetLength(d));
        gtkwin.clip_add(mime(k), bp, len);
        if (k == 0) {
            gtkwin.clip_add("text/plain", bp, len);
            gtkwin.clip_add("UTF8_STRING", bp, len);
        }
    }
    gtkwin.clip_end();
}
// The MIME type the other program offers for type k, or "".
str<'static> foreign_mime(u32 k) {
    if (gtkwin.clip_has(mime(k))) return mime(k);
    if (k == 0) {
        if (gtkwin.clip_has("text/plain")) return "text/plain";
        if (gtkwin.clip_has("UTF8_STRING")) return "UTF8_STRING";
    }
    return "";
}
u64 foreign_types() {
    u64 out = fbase.ar(msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    for (u32 k = 0; k < NTYPES; k++) {
        if (foreign_mime(k).len > 0) {
            u64 x = msg.send1(out, msg.get(msg.ADD_OBJECT), type_string(k));
        }
    }
    return out;
}
// Whether the desktop's clipboard belongs to another program (then reads
// go to it).
bool foreign(u64 p) { return shared(p) && !gtkwin.clip_local(); }

public extern "C" u8 quasar_NSPasteboard_setData(u64 p, u64 cmd, u64 d, u64 t) {
    if (t == 0) return 0;
    // The program setting data itself (not writeObjects:, which passes no
    // selector) leaves the objects it wrote behind.
    if (cmd != 0 && base.load64(p + P_OBJECTS) != 0) u64 y = msg.send0(base.load64(p + P_OBJECTS), fbase.sel("removeAllObjects"));
    u64 dict = base.load64(p + 16);
    u64 order = base.load64(p + 24);
    if (d == 0) {
        u64 x = msg.send1(dict, fbase.sel("removeObjectForKey:"), t);
    } else {
        u64 copy = msg.send0(d, fbase.sel("copy"));
        u64 x = msg.send2(dict, fbase.sel("setObject:forKey:"), copy, t);
        fbase.release(copy);
        if (!msg.send1_bool(order, fbase.sel("containsObject:"), t)) x = msg.send1(order, msg.get(msg.ADD_OBJECT), t);
    }
    if (shared(p)) publish(p);
    return 1;
}
u64 utf8_data(u64 s) {
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    u64 d = cfdata.quasar_CFDataCreate(0, b.p, i64(b.len));
    buf.release(&mut b);
    return fbase.ar(d);
}
u64 data_string(u64 d) {
    if (d == 0) return 0;
    u64 p = cfdata.quasar_CFDataGetBytePtr(d);
    i64 n = cfdata.quasar_CFDataGetLength(d);
    u64 s = string.from_bytes(p, usize(n), string.ENC_UTF8);
    return s == 0 ? 0 : fbase.ar(s);
}
public extern "C" u8 quasar_NSPasteboard_setString(u64 p, u64 cmd, u64 s, u64 t) {
    if (s == 0) return quasar_NSPasteboard_setData(p, cmd, 0, t);
    return quasar_NSPasteboard_setData(p, cmd, utf8_data(s), t);
}
// The types on the pasteboard (the other program's, when it owns the
// clipboard).
public extern "C" u64 quasar_NSPasteboard_types(u64 p, u64 cmd) {
    if (foreign(p)) return foreign_types();
    return fbase.ar(msg.send0(base.load64(p + 24), fbase.sel("copy")));
}
public u64 local_data(u64 p, u64 t) { return msg.send1(base.load64(p + 16), fbase.sel("objectForKey:"), t); }
public u64 local_types(u64 p) { return base.load64(p + 24); }
public extern "C" u64 quasar_NSPasteboard_dataForType(u64 p, u64 cmd, u64 t) {
    if (t == 0) return 0;
    if (foreign(p)) {
        u32 k = type_index(t);
        if (k == NTYPES) return 0;
        str m = foreign_mime(k);
        if (m.len == 0) return 0;
        u64 d = gtkwin.clip_read(m);
        if (d != 0 && (k == 3 || k == 4)) d = first_uri(d);
        return d;
    }
    return local_data(p, t);
}
// The first line of a text/uri-list, as data.
u64 first_uri(u64 d) {
    u64 b = cfdata.quasar_CFDataGetBytePtr(d);
    i64 n = cfdata.quasar_CFDataGetLength(d);
    i64 k = 0;
    while (k < n) {
        u8 c = u8(base.load32(b + u64(k)) & 0xff);
        if (c == 13 || c == 10) break;
        k++;
    }
    return fbase.ar(cfdata.quasar_CFDataCreate(0, b, k));
}
public extern "C" u64 quasar_NSPasteboard_stringForType(u64 p, u64 cmd, u64 t) { return data_string(quasar_NSPasteboard_dataForType(p, cmd, t)); }
public extern "C" u64 quasar_NSPasteboard_availableType(u64 p, u64 cmd, u64 wanted) {
    if (wanted == 0) return 0;
    u64 have = quasar_NSPasteboard_types(p, cmd);
    u64 n = msg.send0(wanted, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 t = msg.send1(wanted, msg.get(msg.OBJECT_AT_INDEX), i);
        if (msg.send1_bool(have, fbase.sel("containsObject:"), t)) return t;
    }
    return 0;
}
// writeObjects: strings and URLs (file URLs as public.file-url, others as
// public.url); anything else makes it return NO without writing.
public extern "C" u8 quasar_NSPasteboard_writeObjects(u64 p, u64 cmd, u64 objects) {
    if (objects == 0) return 0;
    u64 n = msg.send0(objects, fbase.sel("count"));
    for (u64 i = 0; i < n; i++) {
        u64 o = msg.send1(objects, msg.get(msg.OBJECT_AT_INDEX), i);
        if (base.type_of(o) != base.TYPE_STRING && !url.is_url(o)) return 0;
    }
    if (base.load64(p + P_OBJECTS) == 0) {
        base.store64(p + P_OBJECTS, msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    }
    u64 kept = base.load64(p + P_OBJECTS);
    for (u64 i = 0; i < n; i++) {
        u64 o = msg.send1(objects, msg.get(msg.OBJECT_AT_INDEX), i);
        u64 t = 0;
        u64 s = o;
        if (base.type_of(o) == base.TYPE_STRING) {
            t = type_string(0);
        } else {
            s = msg.send0(o, fbase.sel("absoluteString"));
            t = type_string(msg.send0_bool(o, fbase.sel("isFileURL")) ? 3 : 4);
        }
        // The first object of a type is the one its type reads.
        if (msg.send1(base.load64(p + 16), fbase.sel("objectForKey:"), t) == 0) u8 x = quasar_NSPasteboard_setString(p, 0, s, t);
        u64 c = msg.send0(o, msg.get(msg.COPY));
        u64 y = msg.send1(kept, msg.get(msg.ADD_OBJECT), c);
        fbase.release(c);
    }
    return 1;
}
bool is_class(u64 c, u32 which) { return c == fbase.cls(which); }
public extern "C" u64 quasar_NSPasteboard_readObjects(u64 p, u64 cmd, u64 wanted_classes, u64 options) {
    u64 out = fbase.ar(msg.send0(msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), msg.get(msg.ALLOC)), msg.get(msg.INIT)));
    if (wanted_classes == 0) return out;
    u64 n = msg.send0(wanted_classes, fbase.sel("count"));
    // What writeObjects: wrote: each object of a class wanted, in order.
    u64 kept = base.load64(p + P_OBJECTS);
    if (kept != 0 && msg.send0(kept, fbase.sel("count")) > 0) {
        for (u64 k = 0; k < msg.send0(kept, fbase.sel("count")); k++) {
            u64 o = msg.send1(kept, msg.get(msg.OBJECT_AT_INDEX), k);
            for (u64 i = 0; i < n; i++) {
                u64 c = msg.send1(wanted_classes, msg.get(msg.OBJECT_AT_INDEX), i);
                bool want = (is_class(c, fbase.NSURL) && url.is_url(o)) ||
                            ((is_class(c, fbase.NSSTRING) || is_class(c, fbase.NSMUTABLESTRING)) && base.type_of(o) == base.TYPE_STRING);
                if (want) {
                    u64 x = msg.send1(out, msg.get(msg.ADD_OBJECT), o);
                    break;
                }
            }
        }
        return out;
    }
    for (u64 i = 0; i < n; i++) {
        u64 c = msg.send1(wanted_classes, msg.get(msg.OBJECT_AT_INDEX), i);
        if (is_class(c, fbase.NSURL)) {
            u64 s = quasar_NSPasteboard_stringForType(p, cmd, type_string(3));
            if (s == 0) s = quasar_NSPasteboard_stringForType(p, cmd, type_string(4));
            if (s != 0) {
                u64 u = url.quasar_CFURLCreateWithString(0, s, 0);
                if (u != 0) {
                    u64 x = msg.send1(out, msg.get(msg.ADD_OBJECT), u);
                    object.release(u);
                    return out;
                }
            }
        } else if (is_class(c, fbase.NSSTRING) || is_class(c, fbase.NSMUTABLESTRING)) {
            u64 s = quasar_NSPasteboard_stringForType(p, cmd, type_string(0));
            if (s != 0) {
                u64 x = msg.send1(out, msg.get(msg.ADD_OBJECT), s);
                return out;
            }
        }
    }
    return out;
}
public extern "C" u8 quasar_NSPasteboard_canRead(u64 p, u64 cmd, u64 wanted_classes, u64 options) {
    u64 r = quasar_NSPasteboard_readObjects(p, cmd, wanted_classes, options);
    return msg.send0(r, fbase.sel("count")) != 0 ? 1 : 0;
}
public extern "C" void quasar_NSPasteboard_dealloc(u64 p, u64 cmd) {
    for (u64 off = 8; off <= 24; off += 8) {
        if (base.load64(p + off) != 0) fbase.release(base.load64(p + off));
    }
    if (base.load64(p + P_OBJECTS) != 0) fbase.release(base.load64(p + P_OBJECTS));
    nsobject.dispose(p);
}

// ---- exports -----------------------------------------------------------------------------------

// The legacy type names programs still import (REAL_APPLICATIONS.md
// RD-10). Apple documents what each carries, not its value:
// NSStringPboardType ("NSString data") is NSPasteboardTypeString's value
// and NSURLPboardType ("NSURL data for one file or resource")
// NSPasteboardTypeURL's, as Apple describes the same data for each pair;
// NSFilenamesPboardType ("an array of NSString objects designating one
// or more filenames", which no current type holds) is its own name.
// Quasar's pasteboard does not yet offer file URLs as
// NSFilenamesPboardType (planned).
constexpr u32 NLEGACY = 3;
static u64[3] LEGACY = {};
static u64 FILENAMES = 0;
str<'static> legacy_symbol(u32 i) {
    switch (i) {
        case 0: return "_NSStringPboardType";
        case 1: return "_NSURLPboardType";
        default: return "_NSFilenamesPboardType";
    }
}
public u64 filenames_type() {
    unsafe {
        if (FILENAMES == 0) {
            u64 s = string.from_str("NSFilenamesPboardType");
            base.store32(s + 12, 0xffffffff);
            FILENAMES = s;
        }
        return FILENAMES;
    }
}
u64 legacy_value(u32 i) {
    if (i == 0) return type_string(0);
    if (i == 1) return type_string(4);
    return filenames_type();
}

public constexpr u32 COUNT = 2 + NNAMES + NLEGACY;
public str<'static> name(u32 i) {
    if (i == 0) return "_OBJC_CLASS_$_NSPasteboard";
    if (i == 1) return "_OBJC_METACLASS_$_NSPasteboard";
    if (i >= 2 + NNAMES) return legacy_symbol(i - 2 - NNAMES);
    return symbol(i - 2);
}
public u64 address(u32 i) {
    unsafe {
        if (i == 0) return CLS[0];
        if (i == 1) return CLS[0] == 0 ? 0 : classes.isa(CLS[0]);
        if (i >= 2 + NNAMES && i < COUNT) {
            LEGACY[usize(i - 2 - NNAMES)] = legacy_value(i - 2 - NNAMES);
            return u64(addr(&LEGACY[usize(i - 2 - NNAMES)]));
        }
        if (i < COUNT) {
            init_strings();
            CELLS[usize(i - 2)] = STRINGS[usize(i - 2)];
            return u64(addr(&CELLS[usize(i - 2)]));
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

public void install() {
    u64 c = fbase.define("NSPasteboard", nsobject.class_object(), 0, SIZE);
    unsafe { CLS[0] = c; }
    fbase.cm(c, "generalPasteboard", "@16@0:8", base.fn_addr(quasar_NSPasteboard_general));
    fbase.cm(c, "pasteboardWithName:", "@24@0:8@16", base.fn_addr(quasar_NSPasteboard_withName));
    fbase.cm(c, "pasteboardWithUniqueName", "@16@0:8", base.fn_addr(quasar_NSPasteboard_unique));
    fbase.im(c, "name", "@16@0:8", base.fn_addr(quasar_NSPasteboard_name));
    fbase.im(c, "changeCount", "q16@0:8", base.fn_addr(quasar_NSPasteboard_changeCount));
    fbase.im(c, "clearContents", "q16@0:8", base.fn_addr(quasar_NSPasteboard_clearContents));
    fbase.im(c, "declareTypes:owner:", "q32@0:8@16@24", base.fn_addr(quasar_NSPasteboard_declareTypes));
    fbase.im(c, "addTypes:owner:", "q32@0:8@16@24", base.fn_addr(quasar_NSPasteboard_addTypes));
    fbase.im(c, "setData:forType:", "c32@0:8@16@24", base.fn_addr(quasar_NSPasteboard_setData));
    fbase.im(c, "setString:forType:", "c32@0:8@16@24", base.fn_addr(quasar_NSPasteboard_setString));
    fbase.im(c, "dataForType:", "@24@0:8@16", base.fn_addr(quasar_NSPasteboard_dataForType));
    fbase.im(c, "stringForType:", "@24@0:8@16", base.fn_addr(quasar_NSPasteboard_stringForType));
    fbase.im(c, "types", "@16@0:8", base.fn_addr(quasar_NSPasteboard_types));
    fbase.im(c, "availableTypeFromArray:", "@24@0:8@16", base.fn_addr(quasar_NSPasteboard_availableType));
    fbase.im(c, "writeObjects:", "c24@0:8@16", base.fn_addr(quasar_NSPasteboard_writeObjects));
    fbase.im(c, "readObjectsForClasses:options:", "@32@0:8@16@24", base.fn_addr(quasar_NSPasteboard_readObjects));
    fbase.im(c, "canReadObjectForClasses:options:", "c32@0:8@16@24", base.fn_addr(quasar_NSPasteboard_canRead));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSPasteboard_dealloc));
}
