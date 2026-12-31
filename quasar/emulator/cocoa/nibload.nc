// emulator.cocoa.nibload: loading nib files (docs/APPKIT.md A9d; docs/NIBS.md
// §15).
//
// NSNib (initWithNibNamed:bundle:, initWithNibData:bundle:,
// instantiateWithOwner:topLevelObjects:, and initWithCoder: for the cell
// view nibs a table archives) and -[NSBundle loadNibNamed:owner:
// topLevelObjects:] load a nib as Apple's Resource Programming Guide ("The
// Nib Object Life Cycle") describes it for macOS:
//
// 1. The nib's objects are decoded (nibcoder.nc; File's Owner is the owner
//    given, the Application placeholder the shared application).
// 2. The connections are made, in the nib's order. An outlet is set with
//    the source's set<Outlet>: method when it has one, else directly in
//    its instance variable <outlet> or _<outlet> (an object variable),
//    as setValue:forKey: sets one (fkvc.nc): the new object retained, the
//    old one released. (A11c: A9d stored it without a retain, which an ARC
//    class's strong variable over-released when its object was
//    deallocated. A variable declared __weak is set the same way; the
//    runtime does not read ivar layouts, as KVC does not.) An outlet with
//    neither is logged and not made. An action sets the source's target (nil for First Responder)
//    and action. A user-defined runtime attribute is set with
//    setValue:forKeyPath:. The plain connectors the material has (an
//    ordering note of Interface Builder's for stack views) do nothing.
// 3. awakeFromNib is sent once to each object of the nib, in the nib's
//    order of its objects, and to File's Owner (NSObject's documentation:
//    File's Owner gets it for each nib it loads), last when the nib does
//    not list it.
// 4. The windows the nib marks visible at launch (NSVisibleWindows) are
//    ordered front with makeKeyAndOrderFront:.
//
// When the owner is the shared application, the menu the nib names
// _NSMainMenu becomes the main menu (step 2). A binding
// (NSNibBindingConnector: source, binding name, destination, key path,
// options) is made in step 2 in the nib's order with
// bind:toObject:withKeyPath:options: (bindings.nc), after the binding its
// NSPreviousConnector names. Before anything is connected, a nib is
// refused when a binding is one Quasar does not provide (by its name and
// its source's class), has an option Quasar does not know or a value
// transformer name with no transformer, or has no source or destination
// (a binding to File's Owner loaded for no owner); and when it has help
// connectors (NSIBHelpConnector), which Quasar does not have (NIBS.md
// §15, §16).
//
// The top-level objects (whose parent is File's Owner) are given in the
// topLevelObjects array (autoreleased) when the caller asks for it, as
// Apple documents for the method; when it does not, Quasar keeps them
// (retains them for the process), since an outlet made through an
// instance variable does not retain.
//
// Finding a nib: NAME (with or without .nib) in the bundle's resources
// and its localizations' .lproj directories (CFBundle's search, F3c). A
// nib that is a directory holds keyedobjects.nib, or keyedobjects-N.nib
// files for macOS versions (N = 101300 for 10.13): Quasar takes
// keyedobjects.nib, else the highest N not above the macOS version Quasar
// reports (11.6: 110600).
//
// A failure (a nib not found, not read, refused) is logged with its reason
// and answered as Apple's methods answer it: nil from the init methods, NO
// from the loading methods. last_failure() keeps the reason for the
// callers that report it (NSApplicationMain, the controllers, tests).
@mode(controlled) module emulator.cocoa.nibload;
import emulator.cocoa.bindings;
import emulator.cocoa.menu;
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibviews as nv;
import emulator.core.log;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.ftransform;
import emulator.objc.nsobject;
import emulator.runtime.sysinfo;

u64 sel(str s) { return fbase.sel(s); }
u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }

// NSNib: isa; +8 the nib's bytes (CFData, retained); +16 the bundle
// (retained; nil: the main bundle).
constexpr u32 N_SIZE = 24;
static u64 NIB_CLASS = 0;
public u64 nib_class() { unsafe { return NIB_CLASS; } }

// The exported class symbols.
public constexpr u32 COUNT = 2;
public str<'static> name(u32 i) { return i == 0 ? "_OBJC_CLASS_$_NSNib" : "_OBJC_METACLASS_$_NSNib"; }
public u64 address(u32 i) {
    u64 c = nib_class();
    if (c == 0 || i >= COUNT) return 0;
    return i == 0 ? c : classes.isa(c);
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
public bool is_data(str n) { return base.same(n, name(0)) || base.same(n, name(1)); }

// ---- failures ---------------------------------------------------------------------------------

static u64 LAST_FAILURE = 0;      // CF string (+1), the latest failure's reason
public u64 last_failure() { unsafe { return LAST_FAILURE; } }
void failed_with(u64 why) {
    // why: +1 CF string, taken.
    unsafe {
        if (LAST_FAILURE != 0) object.release(LAST_FAILURE);
        LAST_FAILURE = why;
    }
    buf.Buf b = buf.make();
    string.utf8(why, &mut b);
    log.error("nib: {}", buf.view(&b));
    buf.release(&mut b);
}
void failed_str(str why) { failed_with(string.from_str(why)); }
// The text a + s + b + t + c, for messages (s, t: CF strings or 0).
u64 text5(str a, u64 s, str b, u64 t, str c) {
    u64 m = string.empty_mutable();
    string.append_str(m, a);
    if (s != 0) string.append(m, s);
    string.append_str(m, b);
    if (t != 0) string.append(m, t);
    string.append_str(m, c);
    return m;
}
void warn(u64 m) {
    buf.Buf b = buf.make();
    string.utf8(m, &mut b);
    log.warn("nib: {}", buf.view(&b));
    buf.release(&mut b);
    object.release(m);
}

// ---- objects ----------------------------------------------------------------------------------

u64 class_named(str n) {
    u64 s = string.from_str(n);
    u64 c = nibcoder.class_for_name(s);
    object.release(s);
    return c;
}
bool is_null(u64 o) { return o == number.null_obj(); }
bool kind(u64 o, str n) {
    if (o == 0 || is_null(o)) return false;
    u64 c = class_named(n);
    return c != 0 && fbase.kind_of(o, c);
}
// The name of o's class, as a CF string (+1).
u64 class_name_of(u64 o) {
    if (o == 0) return string.from_str("nil");
    if (is_null(o)) return string.from_str("NSNull (no owner)");
    u64 p = api.quasar_class_getName(classes.isa(o));
    buf.Buf b = buf.make();
    for (u64 i = 0; p != 0 && i < 4096; i++) {
        u8 ch = base.load8(p + i);
        if (ch == 0) break;
        buf.byte(&mut b, ch);
    }
    u64 s = string.from_str(buf.view(&b));
    buf.release(&mut b);
    return s;
}
u64 count(u64 a) { return a == 0 ? 0 : u64(array.count(a)); }
u64 item(u64 a, u64 i) { return array.value(a, i64(i)); }
u64 ns_count(u64 a) { return a == 0 ? 0 : msg.send0(a, sel("count")); }

// ---- connections ------------------------------------------------------------------------------

// The setter of key: "set" + Key + ":".
u64 setter_of(u64 key) {
    buf.Buf b = buf.make();
    string.utf8(key, &mut b);
    buf.Buf s = buf.make();
    buf.text(&mut s, "set");
    for (usize i = 0; i < b.len; i++) {
        u8 ch = base.load8(b.p + u64(i));
        if (i == 0 && ch >= u8('a') && ch <= u8('z')) ch = ch - 32;
        buf.byte(&mut s, ch);
    }
    buf.byte(&mut s, u8(':'));
    u64 r = fbase.sel(buf.view(&s));
    buf.release(&mut b);
    buf.release(&mut s);
    return r;
}
// The object instance variable of o named prefix + key, or 0.
u64 object_ivar(u64 o, str prefix, u64 key) {
    buf.Buf b = buf.make();
    buf.text(&mut b, prefix);
    string.utf8(key, &mut b);
    buf.byte(&mut b, 0);
    u64 v = api.quasar_class_getInstanceVariable(classes.isa(o), b.p);
    buf.release(&mut b);
    if (v == 0) return 0;
    u64 t = api.quasar_ivar_getTypeEncoding(v);
    if (t == 0 || base.load8(t) != u8('@')) return 0;
    return v;
}
void outlet(u64 src, u64 dst, u64 label) {
    if (src == 0 || is_null(src) || label == 0 || base.type_of(label) != base.TYPE_STRING) {
        warn(text5("the outlet ", label != 0 && base.type_of(label) == base.TYPE_STRING ? label : 0,
                   " has no source: not connected", 0, ""));
        return;
    }
    u64 d = is_null(dst) ? 0 : dst;
    u64 s = setter_of(label);
    if (msg.responds(src, s)) {
        u64 x = msg.send1(src, s, d);
        return;
    }
    u64 v = object_ivar(src, "", label);
    if (v == 0) v = object_ivar(src, "_", label);
    if (v != 0) {
        u64 at = src + u64(api.quasar_ivar_getOffset(v));
        u64 old = base.load64(at);
        base.store64(at, fbase.retain(d));
        if (old != 0) fbase.release(old);
        return;
    }
    u64 cn = class_name_of(src);
    warn(text5("could not connect the outlet ", label, " of ", cn, ": no setter or instance variable"));
    object.release(cn);
}
void action(u64 src, u64 dst, u64 label) {
    if (src == 0 || is_null(src) || label == 0 || base.type_of(label) != base.TYPE_STRING) {
        warn(string.from_str("an action without a source or selector: not connected"));
        return;
    }
    if (!msg.responds(src, sel("setTarget:")) || !msg.responds(src, sel("setAction:"))) {
        u64 cn = class_name_of(src);
        warn(text5("could not connect the action ", label, ": ", cn, " has no target and action"));
        object.release(cn);
        return;
    }
    buf.Buf b = buf.make();
    string.utf8(label, &mut b);
    u64 a = fbase.sel(buf.view(&b));
    buf.release(&mut b);
    u64 x = msg.send1(src, sel("setTarget:"), is_null(dst) ? 0 : dst);
    x = msg.send1(src, sel("setAction:"), a);
}
void attributes(u64 o, u64 paths, u64 values) {
    if (o == 0 || is_null(o) || paths == 0 || values == 0 || base.type_of(paths) != base.TYPE_ARRAY ||
        base.type_of(values) != base.TYPE_ARRAY || count(paths) != count(values)) {
        warn(string.from_str("user-defined runtime attributes that do not pair up: not set"));
        return;
    }
    for (u64 i = 0; i < count(paths); i++) {
        u64 v = item(values, i);
        u64 x = msg.send2(o, sel("setValue:forKeyPath:"), is_null(v) ? 0 : v, item(paths, i));
    }
}

// Why binding connector c cannot be made (+1), or 0.
u64 binding_refused(u64 c) {
    u64 src = nibcoder.connection_source(c);
    u64 dst = nibcoder.connection_destination(c);
    u64 b = nibcoder.connection_binding(c);
    u64 p = nibcoder.connection_key_path(c);
    u64 opts = nibcoder.connection_options(c);
    if (b == 0 || base.type_of(b) != base.TYPE_STRING || p == 0 || base.type_of(p) != base.TYPE_STRING) {
        return string.from_str("a binding without a name or key path (NSNibBindingConnector)");
    }
    if (src == 0 || is_null(src) || dst == 0 || is_null(dst)) {
        return text5("the binding \"", b, "\" to \"", p, "\" has no source or destination (a binding to File's Owner needs an owner)");
    }
    u64 why = bindings.unsupported(src, b);
    if (why != 0) return why;
    if (opts == 0 || is_null(opts)) return 0;
    if (!msg.responds(opts, sel("allKeys"))) return text5("the options of the binding \"", b, "\" are not a dictionary", 0, "");
    u64 keys = msg.send0(opts, sel("allKeys"));
    for (u64 i = 0; i < ns_count(keys); i++) {
        u64 key = msg.send1(keys, sel("objectAtIndex:"), i);
        if (!bindings.known_option(key)) {
            return text5("the binding option ", base.type_of(key) == base.TYPE_STRING ? key : 0, " (of the binding \"", b, "\") is not available");
        }
    }
    u64 tn = msg.send1(opts, sel("objectForKey:"), bindings.option_name(bindings.OPTION_TRANSFORMER_NAME));
    if (tn != 0 && !is_null(tn) && ftransform.for_name(tn) == 0) {
        return text5("the value transformer ", base.type_of(tn) == base.TYPE_STRING ? tn : 0, " (of the binding \"", b, "\") is not available");
    }
    return 0;
}
// Makes binding connector c (after its previous connector), once.
void bind(u64 c, u64 made, u32 depth) {
    if (msg.send1_bool(made, sel("containsObject:"), c)) return;
    u64 prev = nibcoder.connection_previous(c);
    if (prev != 0 && !is_null(prev) && depth < 64 && nibcoder.connection_kind(prev) == nibcoder.BINDING) bind(prev, made, depth + 1);
    u64 x = msg.send1(made, sel("addObject:"), c);
    u64 opts = nibcoder.connection_options(c);
    bindings.bind(nibcoder.connection_source(c), nibcoder.connection_binding(c), nibcoder.connection_destination(c),
                  nibcoder.connection_key_path(c), opts == 0 || is_null(opts) ? 0 : opts);
}

// The first connection Quasar cannot make, as a reason (+1), or 0.
u64 refused(u64 cs) {
    for (u64 i = 0; i < count(cs); i++) {
        u64 c = item(cs, i);
        u64 k = nibcoder.connection_kind(c);
        if (k == nibcoder.BINDING) {
            u64 why = binding_refused(c);
            if (why != 0) return why;
        }
        if (k == nibcoder.HELP && !is_tool_tip(c)) return string.from_str("a help connector (NSIBHelpConnector): help anchors are not available");
    }
    return 0;
}

// A help connector whose file is NSToolTipHelpKey is how Interface
// Builder archives a view's tool tip (the marker is its text; Platypus's
// ScriptExec, REAL_APPLICATIONS.md R4c): it becomes setToolTip:. Other
// help connectors name help-book anchors, which Quasar does not have.
bool is_tool_tip(u64 c) {
    u64 f = nibcoder.connection_help_file(c);
    if (f == 0 || base.type_of(f) != base.TYPE_STRING) return false;
    u64 want = string.from_str("NSToolTipHelpKey");
    bool r = string.equal(f, want);
    object.release(want);
    u64 m = nibcoder.connection_help_marker(c);
    return r && m != 0 && base.type_of(m) == base.TYPE_STRING;
}
void tool_tip(u64 dest, u64 text) {
    if (dest != 0 && msg.responds(dest, sel("setToolTip:"))) {
        u64 x = msg.send1(dest, sel("setToolTip:"), text);
        return;
    }
    log.warn("nib: a tool tip for an object without setToolTip: was not set");
}

// ---- instantiating ----------------------------------------------------------------------------

// Instantiates the nib in data (CFData) for owner (may be 0). Returns
// whether it loaded; the top-level objects at *top (autoreleased NSArray)
// when top is not 0.
public bool instantiate(u64 data, u64 owner, u64 top) {
    if (top != 0) wr(top, 0, 0);
    if (data == 0 || base.type_of(data) != base.TYPE_DATA) {
        failed_str("no nib data");
        return false;
    }
    u64 why = 0;
    u64 r = nibcoder.decode(cfdata.bytes(data), u64(cfdata.length(data)), owner, &mut why);
    if (r == 0) {
        failed_with(why != 0 ? why : string.from_str("the nib cannot be decoded"));
        return false;
    }
    u64 cs = nibcoder.data_connections(r);
    u64 no = refused(cs);
    if (no != 0) {
        failed_with(no);
        fbase.release(r);
        return false;
    }
    u64 objs = nibcoder.data_objects(r);
    u64 parents = nibcoder.data_parents(r);
    u64 root = nibcoder.data_root(r);
    // 2. Connections.
    u64 made = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    for (u64 i = 0; i < count(cs); i++) {
        u64 c = item(cs, i);
        u64 k = nibcoder.connection_kind(c);
        if (k == nibcoder.BINDING) bind(c, made, 0);
        if (k == nibcoder.OUTLET) outlet(nibcoder.connection_source(c), nibcoder.connection_destination(c), nibcoder.connection_label(c));
        if (k == nibcoder.ACTION) action(nibcoder.connection_source(c), nibcoder.connection_destination(c), nibcoder.connection_label(c));
        if (k == nibcoder.HELP) tool_tip(nibcoder.connection_destination(c), nibcoder.connection_help_marker(c));
        if (k == nibcoder.RUNTIME_ATTRIBUTES) {
            attributes(nibcoder.connection_destination(c), nibcoder.connection_label(c), nibcoder.connection_binding(c));
        }
    }
    // The main menu, for the application.
    if (kind(owner, "NSApplication")) {
        for (u64 i = 0; i < count(objs); i++) {
            u64 o = item(objs, i);
            if (!kind(o, "NSMenu")) continue;
            u64 n = menu.nib_name(o);
            if (n == 0) continue;
            u64 want = string.from_str("_NSMainMenu");
            bool main = string.equal(n, want);
            object.release(want);
            if (main) u64 x = msg.send1(owner, sel("setMainMenu:"), o);
        }
    }
    // 3. awakeFromNib, once to each object.
    u64 seen = array.make(object.array_callbacks(), true);
    for (u64 i = 0; i < count(objs); i++) {
        u64 o = item(objs, i);
        if (o == 0 || is_null(o)) continue;
        if (kind(o, "NSApplication") && o != owner) continue;
        bool again = false;
        for (u64 j = 0; j < count(seen); j++) again = again || item(seen, j) == o;
        if (again) continue;
        array.append(seen, o);
        if (msg.responds(o, sel("awakeFromNib"))) u64 x = msg.send0(o, sel("awakeFromNib"));
    }
    // File's Owner, when the nib does not list it among its objects.
    bool listed = false;
    for (u64 j = 0; j < count(seen); j++) listed = listed || item(seen, j) == root;
    if (!listed && root != 0 && !is_null(root) && msg.responds(root, sel("awakeFromNib"))) u64 x = msg.send0(root, sel("awakeFromNib"));
    object.release(seen);
    // The top-level objects.
    u64 tops = msg.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("array"));
    for (u64 i = 0; i < count(objs); i++) {
        u64 o = item(objs, i);
        u64 p = item(parents, i);
        if (o == 0 || o == root || is_null(o) || (p != root && !is_null(p))) continue;
        if (kind(o, "NSApplication")) continue;
        u64 x = msg.send1(tops, sel("addObject:"), o);
        if (top == 0) fbase.retain(o);
    }
    // 4. The windows visible at launch.
    u64 vis = nibcoder.data_visible_windows(r);
    if (vis != 0) {
        u64 all = msg.send0(vis, sel("allObjects"));
        for (u64 i = 0; i < ns_count(all); i++) {
            u64 w = msg.send1(all, sel("objectAtIndex:"), i);
            if (kind(w, "NSWindow")) u64 x = msg.send1(w, sel("makeKeyAndOrderFront:"), 0);
        }
    }
    if (top != 0) wr(top, 0, tops);
    fbase.release(r);
    return true;
}

// ---- finding a nib ----------------------------------------------------------------------------

// The macOS version Quasar reports as a keyedobjects number (11.6: 110600).
u64 version_number() {
    str v = sysinfo.PRODUCT_VERSION();
    u64[3] part = {0, 0, 0};
    usize k = 0;
    for (usize i = 0; i < v.len && k < 3; i++) {
        if (v[i] == u8('.')) {
            k++;
        } else if (v[i] >= u8('0') && v[i] <= u8('9')) {
            part[k] = part[k] * 10 + u64(v[i] - u8('0'));
        }
    }
    return part[0] * 10000 + part[1] * 100 + part[2];
}
// The number N of "keyedobjects-N.nib", or -1.
i64 keyed_number(u64 name) {
    buf.Buf b = buf.make();
    string.utf8(name, &mut b);
    str<'static> pre = "keyedobjects-";
    i64 n = -1;
    if (b.len > pre.len + 4) {
        bool ok = true;
        for (usize i = 0; i < pre.len; i++) ok = ok && base.load8(b.p + u64(i)) == pre[i];
        str<'static> suf = ".nib";
        for (usize i = 0; i < 4; i++) ok = ok && base.load8(b.p + u64(b.len - 4 + i)) == suf[i];
        i64 v = 0;
        for (usize i = pre.len; ok && i < b.len - 4; i++) {
            u8 ch = base.load8(b.p + u64(i));
            ok = ch >= u8('0') && ch <= u8('9') && v < 100000000;
            v = v * 10 + i64(ch - u8('0'));
        }
        if (ok) n = v;
    }
    buf.release(&mut b);
    return n;
}
// The file of the nib at path (a CF string): path itself, or the chosen
// keyedobjects file of a nib directory; 0 (with the failure) if none.
u64 nib_file(u64 path) {
    u64 fm = msg.send0(fbase.cls(fbase.NSFILEMANAGER), sel("defaultManager"));
    u64 dir = 0;
    bool exists = (msg.send2(fm, sel("fileExistsAtPath:isDirectory:"), path, u64(usize(addr(&dir)))) & 0xff) != 0;
    if (!exists) {
        failed_with(text5("the nib ", path, " does not exist", 0, ""));
        return 0;
    }
    if ((dir & 0xff) == 0) return path;
    u64 plain = msg.send1(path, sel("stringByAppendingPathComponent:"), fbase.ar(string.from_str("keyedobjects.nib")));
    u64 pd = 0;
    if ((msg.send2(fm, sel("fileExistsAtPath:isDirectory:"), plain, u64(usize(addr(&pd)))) & 0xff) != 0 && (pd & 0xff) == 0) return plain;
    u64 names = msg.send2(fm, sel("contentsOfDirectoryAtPath:error:"), path, 0);
    u64 limit = version_number();
    i64 best = -1;
    u64 best_name = 0;
    for (u64 i = 0; i < ns_count(names); i++) {
        u64 n = msg.send1(names, sel("objectAtIndex:"), i);
        i64 v = keyed_number(n);
        if (v >= 0 && u64(v) <= limit && v > best) {
            best = v;
            best_name = n;
        }
    }
    if (best_name == 0) {
        failed_with(text5("the nib directory ", path, " has no keyedobjects file for this macOS version", 0, ""));
        return 0;
    }
    return msg.send1(path, sel("stringByAppendingPathComponent:"), best_name);
}
// The bytes of the nib NAME in bundle (0: the main bundle), as an
// autoreleased NSData, or 0 (with the failure).
public u64 named_data(u64 name, u64 bundle) {
    if (name == 0 || base.type_of(name) != base.TYPE_STRING) {
        failed_str("a nib name that is not a string");
        return 0;
    }
    u64 b = bundle != 0 ? bundle : msg.send0(fbase.cls(fbase.NSBUNDLE), sel("mainBundle"));
    u64 n = name;
    if (msg.send1_bool(name, sel("hasSuffix:"), fbase.ar(string.from_str(".nib")))) n = msg.send0(name, sel("stringByDeletingPathExtension"));
    u64 path = msg.send2(b, sel("pathForResource:ofType:"), n, fbase.ar(string.from_str("nib")));
    if (path == 0) {
        failed_with(text5("the nib ", name, " is not in the bundle's resources", 0, ""));
        return 0;
    }
    u64 f = nib_file(path);
    if (f == 0) return 0;
    u64 d = msg.send1(fbase.cls(fbase.NSDATA), sel("dataWithContentsOfFile:"), f);
    if (d == 0) failed_with(text5("the nib ", f, " cannot be read", 0, ""));
    return d;
}

// ---- NSNib -----------------------------------------------------------------------------------

void set_data(u64 n, u64 d, u64 bundle) {
    if (d != 0) fbase.retain(d);
    if (rd(n, 8) != 0) fbase.release(rd(n, 8));
    wr(n, 8, d);
    if (bundle != 0) fbase.retain(bundle);
    if (rd(n, 16) != 0) fbase.release(rd(n, 16));
    wr(n, 16, bundle);
}
public extern "C" u64 quasar_NSNib_initWithNibNamed(u64 n, u64 cmd, u64 name, u64 bundle) {
    u64 d = named_data(name, bundle);
    if (d == 0) {
        fbase.release(n);
        return 0;
    }
    set_data(n, d, bundle);
    return n;
}
public extern "C" u64 quasar_NSNib_initWithNibData(u64 n, u64 cmd, u64 data, u64 bundle) {
    if (data == 0) {
        failed_str("-[NSNib initWithNibData:bundle:]: no data");
        fbase.release(n);
        return 0;
    }
    u64 d = msg.send0(data, sel("copy"));
    set_data(n, d, bundle);
    fbase.release(d);
    return n;
}
public extern "C" u8 quasar_NSNib_instantiateWithOwner(u64 n, u64 cmd, u64 owner, u64 top) {
    return instantiate(rd(n, 8), owner, top) ? 1 : 0;
}
public extern "C" void quasar_NSNib_dealloc(u64 n, u64 cmd) {
    set_data(n, 0, 0);
    nsobject.dispose(n);
}
// The archived form (a table's cell view nibs, NIBS.md §15): the nib's
// bytes in NSNibFileData; keyed (NSNibFileIsKeyed YES), with no images or
// sounds; NSNibFileUseParentBundle (the bundle of the nib it is in) is
// read and Quasar uses the main bundle.
bool empty_or_none(u64 a) { return a == 0 || (base.type_of(a) == base.TYPE_ARRAY && array.count(a) == 0); }
public extern "C" u64 quasar_NSNib_initWithCoder(u64 n, u64 cmd, u64 c) {
    u64 d = nv.obj(c, "NSNibFileData");
    if (d == 0 || base.type_of(d) != base.TYPE_DATA) {
        nv.fail_entry(c, "NSNibFileData is not data");
        return n;
    }
    if (!nv.boolean(c, "NSNibFileIsKeyed")) {
        nv.fail_entry(c, "a nib that is not a keyed archive (NSNibFileIsKeyed)");
        return n;
    }
    if (nv.obj(c, "NSNibFileImages") != 0 || nv.obj(c, "NSNibFileSounds") != 0 || !empty_or_none(nv.obj(c, "NSNibFileImageBlobs")) ||
        !empty_or_none(nv.obj(c, "NSNibFileSoundBlobs"))) {
        nv.fail_entry(c, "a nib with images or sounds of its own (NSNibFileImages, NSNibFileSounds, their blobs)");
        return n;
    }
    nv.skip(c, "NSNibFileUseParentBundle");
    set_data(n, d, 0);
    return n;
}

// ---- NSBundle, NSObject ----------------------------------------------------------------------

public extern "C" u8 quasar_NSBundle_loadNibNamed(u64 b, u64 cmd, u64 name, u64 owner, u64 top) {
    if (top != 0) wr(top, 0, 0);
    u64 d = named_data(name, b);
    if (d == 0) return 0;
    return instantiate(d, owner, top) ? 1 : 0;
}
// NSObject (NSNibAwaking): nothing.
public extern "C" void quasar_NSObject_awakeFromNib(u64 o, u64 cmd) {}

public void install() {
    u64 c = fbase.define("NSNib", nsobject.class_object(), 0, N_SIZE);
    unsafe { NIB_CLASS = c; }
    fbase.im(c, "initWithNibNamed:bundle:", "@32@0:8@16@24", base.fn_addr(quasar_NSNib_initWithNibNamed));
    fbase.im(c, "initWithNibData:bundle:", "@32@0:8@16@24", base.fn_addr(quasar_NSNib_initWithNibData));
    fbase.im(c, "instantiateWithOwner:topLevelObjects:", "c32@0:8@16^@24", base.fn_addr(quasar_NSNib_instantiateWithOwner));
    fbase.im(c, "initWithCoder:", "@24@0:8@16", base.fn_addr(quasar_NSNib_initWithCoder));
    fbase.im(c, "dealloc", "v16@0:8", base.fn_addr(quasar_NSNib_dealloc));
    fbase.im(fbase.cls(fbase.NSBUNDLE), "loadNibNamed:owner:topLevelObjects:", "c40@0:8@16@24^@32", base.fn_addr(quasar_NSBundle_loadNibNamed));
    fbase.im(nsobject.class_object(), "awakeFromNib", "v16@0:8", base.fn_addr(quasar_NSObject_awakeFromNib));
}
