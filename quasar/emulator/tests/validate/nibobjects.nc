// Decoded-nib dumper for tests/appkit/nibs (docs/APPKIT.md A9c5,
// docs/NIBS.md §14).
//
//   nibobjects FILE
//   nibobjects --load FILE
//   nibobjects --stand-ins FILE
//
// Decodes FILE with Quasar's AppKit (offscreen) and prints its objects in
// the canonical form that tools/xibobjects.py prints for the nib's .xib
// source, so that the two can be compared line for line:
//
// - one block per top-level object (the objects whose parent is File's
//   Owner, placeholders left out), the blocks sorted;
// - a window: its class, title and content rectangle, then its content
//   view's subviews; a view: its class, frame and, where set, "hidden"
//   and its title (a button's, a box's, a pop-up's selected item's; a
//   text field's string value), then its subviews, two spaces deeper:
//   a scroll view's document view (its clip view and scrollers are its
//   own parts), a tab view's items (each its label, then its view's
//   subviews), a stack view's arranged views, a box's content view's
//   subviews, a table's columns (identifier and title);
// - a menu: its title, then its items (title, key equivalent, separator,
//   submenu);
// - any other object: its class.
//
// Numbers are printed as integers when whole, else with up to four
// decimals. Exit status 0 when FILE decodes, 1 (with the reason on
// standard error) when it is refused, 2 on a usage error.
//
// With --load, FILE is loaded as NSNib loads it (A9d: connections,
// bindings, awakeFromNib, the visible windows), and the number of its
// top-level objects printed ("loaded: N top-level objects"); a nib the
// loader refuses gives status 1 and the reason, as above. File's Owner is
// a stand-in (NibobjectsOwner) that answers nil for every key and ignores
// values set, so that bindings to File's Owner can be made (A11a); its
// outlets and actions are logged as not made.
//
// With --stand-ins (APPKIT.md A12a), FILE is loaded as with --load, but
// an application's own class that the nib names, and that Quasar cannot
// have (it is the application's program code), is given a stand-in: an
// empty subclass, registered with the runtime, of the base class the nib
// itself records for it: the class swapper's original class ("class X
// (a subclass of Y) is not available"), NSObject for a custom object,
// NSView for a custom view, NSWindow for a window template's class. Like
// the owner, a stand-in answers nil for keys it does not have and ignores
// values set for them. The nib is then loaded again, until it loads or is
// refused for something else; each stand-in is printed ("stand-in: X
// (Y)") before the result. Names beginning with NS are AppKit's or
// Foundation's and never stood in: a class of AppKit that Quasar lacks
// stays a refusal. This shows what the studied nibs need of Quasar beyond
// the first application class they name; it does not make them an
// application's interface (their classes have none of the application's
// behaviour).
@mode(controlled) module emulator.tests.validate.nibobjects;
import std.io;
import std.env;
import std.fs;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.cocoa.msg;
import emulator.cocoa.nibcoder;
import emulator.cocoa.nibload;
import emulator.cocoa.view;
import emulator.cocoa.window;
import emulator.graphics.geometry;
import emulator.libraries.frameworks;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.data as cfdata;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.number as cfnumber;
import emulator.libraries.cf.string;
import emulator.objc.api;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.nsobject;

extern "C" c_int setenv(const i8* n, const i8* v, c_int o);
extern "C" {
    c_int write(c_int fd, const u8* buf, usize n);
}

u64 sel(str s) { return fbase.sel(s); }
u64 cls(str s) {
    Vec<u8, Heap> b = Vec::<u8, Heap>.with(Heap.new());
    for (usize i = 0; i < s.len; i++) b.push(s[i]);
    b.push(0);
    unsafe { return api.quasar_objc_getClass(u64(usize(addr(b.as_slice().as_ptr())))); }
}
bool kind(u64 o, str k) {
    u64 c = cls(k);
    return o != 0 && c != 0 && fbase.kind_of(o, c);
}

// ---- output --------------------------------------------------------------------------------------

void text(Vec<u8, Heap>& out, str t) {
    for (usize k = 0; k < t.len; k++) out->push(t[k]);
}
u8 hex(u8 d) { return d < 10 ? u8('0') + d : u8('a') + d - 10; }
// A CF string, quoted, with \ " and newlines escaped.
void quoted(Vec<u8, Heap>& out, u64 s) {
    out->push(u8('"'));
    if (s != 0 && base.type_of(s) == base.TYPE_STRING) {
        buf.Buf b = buf.make();
        string.utf8(s, &mut b);
        for (u64 i = 0; i < u64(b.len); i++) {
            u8 c = base.load8(b.p + i);
            if (c == u8('"') || c == u8('\\')) { out->push(u8('\\')); out->push(c); }
            else if (c == 10) { out->push(u8('\\')); out->push(u8('n')); }
            else if (c < 0x20) {
                text(out, "\\x");
                out->push(hex(c >> 4));
                out->push(hex(c & 15));
            } else out->push(c);
        }
        buf.release(&mut b);
    }
    out->push(u8('"'));
}
void uint(Vec<u8, Heap>& out, u64 v) {
    u8[24] tmp = {};
    usize n = 0;
    u64 x = v;
    while (true) {
        tmp[n] = u8('0') + u8(x % 10);
        n++;
        x = x / 10;
        if (x == 0) break;
    }
    while (n > 0) {
        n--;
        out->push(tmp[n]);
    }
}
void number(Vec<u8, Heap>& out, f64 v) {
    f64 x = v;
    if (x < 0.0) {
        out->push(u8('-'));
        x = 0.0 - x;
    }
    u64 scaled = u64(x * 10000.0 + 0.5);
    uint(out, scaled / 10000);
    u64 frac = scaled % 10000;
    if (frac == 0) return;
    out->push(u8('.'));
    u64 div = 1000;
    while (frac != 0) {
        out->push(u8('0') + u8(frac / div));
        frac = frac % div;
        div = div / 10;
    }
}
void rect(Vec<u8, Heap>& out, geometry.Rect r) {
    text(out, " {");
    number(out, r.origin.x);
    text(out, " ");
    number(out, r.origin.y);
    text(out, " ");
    number(out, r.size.width);
    text(out, " ");
    number(out, r.size.height);
    text(out, "}");
}
void indent(Vec<u8, Heap>& out, u32 d) {
    for (u32 i = 0; i < d; i++) text(out, "  ");
}
void class_name(Vec<u8, Heap>& out, u64 o) {
    u64 n = api.quasar_class_getName(classes.isa(o));
    for (u64 i = 0; n != 0 && base.load8(n + i) != 0; i++) out->push(base.load8(n + i));
}

// ---- objects -------------------------------------------------------------------------------------

u64 send(u64 o, str s) { return msg.send0(o, sel(s)); }
bool yes(u64 o, str s) { return (msg.send0(o, sel(s)) & 0xff) != 0; }
u64 count(u64 a) { return a != 0 ? u64(array.count(a)) : 0; }
u64 item(u64 a, u64 i) { return array.value(a, i64(i)); }

void menu(Vec<u8, Heap>& out, u64 m, u32 d) {
    indent(out, d);
    text(out, "menu ");
    quoted(out, send(m, "title"));
    text(out, "\n");
    u64 items = send(m, "itemArray");
    for (u64 i = 0; i < count(items); i++) {
        u64 it = item(items, i);
        indent(out, d + 1);
        if (yes(it, "isSeparatorItem")) {
            text(out, "separator\n");
            continue;
        }
        text(out, "item ");
        quoted(out, send(it, "title"));
        u64 k = send(it, "keyEquivalent");
        if (k != 0 && string.length(k) > 0) {
            text(out, " key ");
            quoted(out, k);
        }
        text(out, "\n");
        u64 sub = send(it, "submenu");
        if (sub != 0) menu(out, sub, d + 2);
    }
}

// Block b (as a CF string) into the sorted array blocks.
void sorted_insert(u64 blocks, Vec<u8, Heap>& b) {
    slice<const u8> bs = b->as_slice();
    u64 t = string.from_bytes(u64(usize(addr(bs.as_ptr()))), bs.len, string.ENC_UTF8);
    u64 at = count(blocks);
    while (at > 0 && before(t, item(blocks, at - 1))) at--;
    array.insert(blocks, i64(at), t);
    object.release(t);
}
void append_all(Vec<u8, Heap>& out, u64 blocks) {
    for (u64 i = 0; i < count(blocks); i++) {
        buf.Buf w = buf.make();
        string.utf8(item(blocks, i), &mut w);
        for (usize k = 0; k < w.len; k++) out->push(base.load8(w.p + u64(k)));
        buf.release(&mut w);
    }
}

// Views, each with its subviews, sorted (the nib compiler does not keep
// the .xib's order of siblings).
void views(Vec<u8, Heap>& out, u64 list, u32 d) {
    u64 blocks = array.make(object.array_callbacks(), true);
    for (u64 i = 0; i < count(list); i++) {
        Vec<u8, Heap> b = Vec::<u8, Heap>.with(Heap.new());
        a_view(&mut b, item(list, i), d);
        sorted_insert(blocks, &mut b);
    }
    append_all(out, blocks);
    object.release(blocks);
}
void subviews(Vec<u8, Heap>& out, u64 v, u32 d) { views(out, send(v, "subviews"), d); }
void a_view(Vec<u8, Heap>& out, u64 v, u32 d) { view_line(out, v, d, false); }
void view_line(Vec<u8, Heap>& out, u64 v, u32 d, bool document) {
    indent(out, d);
    class_name(out, v);
    // A scroll view's document view: sized by its scroll view and its
    // content (not compared). A view laid out by Auto Layout: its frame is
    // the one Interface Builder computed for macOS's control sizes (not
    // compared).
    if (document) text(out, " {document}");
    else if (yes(v, "translatesAutoresizingMaskIntoConstraints")) rect(out, view.frame(v));
    else text(out, " {layout}");
    if (view.hidden(v)) text(out, " hidden");
    if (kind(v, "NSTextField")) {
        text(out, " ");
        quoted(out, send(v, "stringValue"));
    } else if (kind(v, "NSPopUpButton")) {
        u64 s = send(v, "selectedItem");
        if (s != 0) {
            text(out, " ");
            quoted(out, send(s, "title"));
        }
    } else if (kind(v, "NSButton") || kind(v, "NSBox")) {
        text(out, " ");
        quoted(out, send(v, "title"));
    }
    text(out, "\n");
    if (kind(v, "NSScrollView")) {
        u64 doc = send(v, "documentView");
        if (doc != 0) view_line(out, doc, d + 1, true);
    } else if (kind(v, "NSTabView")) {
        u64 items = send(v, "tabViewItems");
        for (u64 i = 0; i < count(items); i++) {
            u64 it = item(items, i);
            indent(out, d + 1);
            text(out, "tab ");
            quoted(out, send(it, "label"));
            text(out, "\n");
            u64 iv = send(it, "view");
            if (iv != 0) subviews(out, iv, d + 2);
        }
    } else if (kind(v, "NSStackView")) {
        views(out, send(v, "arrangedSubviews"), d + 1);
    } else if (kind(v, "NSBox")) {
        u64 cv = send(v, "contentView");
        if (cv != 0) subviews(out, cv, d + 1);
    } else if (kind(v, "NSTableView")) {
        u64 cols = send(v, "tableColumns");
        for (u64 i = 0; i < count(cols); i++) {
            u64 c = item(cols, i);
            indent(out, d + 1);
            text(out, "column ");
            quoted(out, send(c, "identifier"));
            text(out, " ");
            quoted(out, send(c, "title"));
            text(out, "\n");
        }
    } else if (!kind(v, "NSTextView")) {
        subviews(out, v, d + 1);
    }
}

void top_object(Vec<u8, Heap>& out, u64 o) {
    if (kind(o, "NSWindow")) {
        text(out, "window ");
        class_name(out, o);
        text(out, " ");
        quoted(out, send(o, "title"));
        // The content size: the nib compiler places the window for the
        // building machine's screen (NSScreenRect), not where the .xib has it.
        u64 cv = send(o, "contentView");
        geometry.Size z = cv != 0 ? view.frame(cv).size : window.frame(o).size;
        text(out, " {");
        number(out, z.width);
        text(out, " ");
        number(out, z.height);
        text(out, "}\n");
        if (cv != 0) subviews(out, cv, 1);
    } else if (kind(o, "NSView")) {
        a_view(out, o, 0);
    } else if (kind(o, "NSMenu")) {
        menu(out, o, 0);
    } else {
        text(out, "object ");
        class_name(out, o);
        text(out, "\n");
    }
}

// The blocks are CF strings, sorted by their UTF-8 bytes.
bool before(u64 x, u64 y) {
    buf.Buf a = buf.make();
    buf.Buf b = buf.make();
    string.utf8(x, &mut a);
    string.utf8(y, &mut b);
    bool r = a.len < b.len;
    for (usize i = 0; i < a.len && i < b.len; i++) {
        u8 p = base.load8(a.p + u64(i));
        u8 q = base.load8(b.p + u64(i));
        if (p != q) {
            r = p < q;
            break;
        }
    }
    buf.release(&mut a);
    buf.release(&mut b);
    return r;
}

// Reports why path was refused (status 1).
int refused(str path, u64 why) {
    Vec<u8, Heap> w = Vec::<u8, Heap>.with(Heap.new());
    text(&mut w, "nibobjects: ");
    text(&mut w, path);
    text(&mut w, ": refused: ");
    if (why != 0) quoted(&mut w, why);
    w.push(10);
    unsafe { c_int x = write(2, w.as_slice().as_ptr(), w.len()); }
    return 1;
}
extern "C" u64 nibobjects_owner_value(u64 o, u64 cmd, u64 key) { return 0; }
extern "C" void nibobjects_owner_set(u64 o, u64 cmd, u64 v, u64 key) {}
u64 stand_in_owner() {
    u64 c = api.quasar_objc_allocateClassPair(nsobject.class_object(), classes.copy_cstr("NibobjectsOwner"), 0);
    api.quasar_objc_registerClassPair(c);
    fbase.im(c, "valueForUndefinedKey:", "@24@0:8@16", base.fn_addr(nibobjects_owner_value));
    fbase.im(c, "setValue:forUndefinedKey:", "v32@0:8@16@24", base.fn_addr(nibobjects_owner_set));
    return msg.send0(msg.send0(c, msg.sel("alloc")), msg.sel("init"));
}
// The stand-in for the refusal why, if it names an application's class
// with its base class: registers it (+ prints it to out) and returns
// true.
bool stand_in(u64 why, Vec<u8, Heap>& out) {
    if (why == 0) return false;
    buf.Buf b = buf.make();
    string.utf8(why, &mut b);
    Vec<u8, Heap> m = Vec::<u8, Heap>.with(Heap.new());
    for (usize i = 0; i < b.len; i++) m.push(base.load8(b.p + u64(i)));
    buf.release(&mut b);
    slice<const u8> t = m.as_slice();
    // "class X (" somewhere: X up to the space.
    usize at = find(t, "class ", 0);
    // A window template's refusal starts with the template's own class.
    usize w = find(t, " (NSWindowClass) is not available", 0);
    if (w != NONE) at = find(t, ": class ", 0) + 2;
    if (at == NONE) return false;
    usize x0 = at + 6;
    usize x1 = x0;
    while (x1 < t.len && t[x1] != u8(' ')) x1++;
    if (x1 >= t.len || x1 == x0) return false;
    if (x1 - x0 >= 2 && t[x0] == u8('N') && t[x0 + 1] == u8('S')) return false;
    Vec<u8, Heap> base_name = Vec::<u8, Heap>.with(Heap.new());
    if (w != NONE && w == x1) {
        text(&mut base_name, "NSWindow");
    } else if (starts_at(t, x1, " (a custom object) is not available")) {
        text(&mut base_name, "NSObject");
    } else if (starts_at(t, x1, " (a custom view) is not available")) {
        text(&mut base_name, "NSView");
    } else if (starts_at(t, x1, " (a subclass of ")) {
        usize y0 = x1 + 16;
        usize y1 = y0;
        while (y1 < t.len && t[y1] != u8(')')) y1++;
        if (y1 >= t.len || !starts_at(t, y1, ") is not available")) return false;
        for (usize i = y0; i < y1; i++) base_name.push(t[i]);
    } else {
        return false;
    }
    Vec<u8, Heap> name = Vec::<u8, Heap>.with(Heap.new());
    for (usize i = x0; i < x1; i++) name.push(t[i]);
    base_name.push(0);
    name.push(0);
    u64 sup = 0;
    u64 known = 0;
    unsafe {
        sup = api.quasar_objc_getClass(u64(usize(addr(base_name.as_slice().as_ptr()))));
        known = api.quasar_objc_getClass(u64(usize(addr(name.as_slice().as_ptr()))));
    }
    if (sup == 0 || known != 0) return false;
    u64 c = 0;
    unsafe { c = api.quasar_objc_allocateClassPair(sup, u64(usize(addr(name.as_slice().as_ptr()))), 0); }
    if (c == 0) return false;
    api.quasar_objc_registerClassPair(c);
    fbase.im(c, "valueForUndefinedKey:", "@24@0:8@16", base.fn_addr(nibobjects_owner_value));
    fbase.im(c, "setValue:forUndefinedKey:", "v32@0:8@16@24", base.fn_addr(nibobjects_owner_set));
    text(out, "stand-in: ");
    for (usize i = x0; i < x1; i++) out->push(t[i]);
    text(out, " (");
    slice<const u8> bn = base_name.as_slice();
    for (usize i = 0; i + 1 < bn.len; i++) out->push(bn[i]);
    text(out, ")\n");
    return true;
}
constexpr usize NONE = 0xffffffffffffffff;
bool starts_at(slice<const u8> t, usize i, str p) {
    if (i + p.len > t.len) return false;
    for (usize k = 0; k < p.len; k++) {
        if (t[i + k] != p[k]) return false;
    }
    return true;
}
usize find(slice<const u8> t, str p, usize from) {
    for (usize i = from; i + p.len <= t.len; i++) {
        if (starts_at(t, i, p)) return i;
    }
    return NONE;
}
int load_with_stand_ins(str path) {
    if (fs.read_to_string(path) is ok(t)) {
        u64 d = 0;
        unsafe { d = cfdata.quasar_CFDataCreate(0, u64(usize(addr(t.as_str().as_ptr()))), i64(t.len())); }
        Vec<u8, Heap> w = Vec::<u8, Heap>.with(Heap.new());
        for (u32 tries = 0; tries < 64; tries++) {
            u64 top = 0;
            if (nibload.instantiate(d, stand_in_owner(), u64(usize(addr(&top))))) {
                text(&mut w, "loaded: ");
                number(&mut w, f64(count_ns(top)));
                text(&mut w, " top-level objects\n");
                unsafe { c_int x = write(1, w.as_slice().as_ptr(), w.len()); }
                return 0;
            }
            if (!stand_in(nibload.last_failure(), &mut w)) break;
        }
        unsafe { c_int x = write(1, w.as_slice().as_ptr(), w.len()); }
        return refused(path, nibload.last_failure());
    }
    io.eprintln("nibobjects: cannot read {}", path);
    return 2;
}
int load_file(str path) {
    if (fs.read_to_string(path) is ok(t)) {
        u64 d = 0;
        unsafe { d = cfdata.quasar_CFDataCreate(0, u64(usize(addr(t.as_str().as_ptr()))), i64(t.len())); }
        u64 top = 0;
        if (!nibload.instantiate(d, stand_in_owner(), u64(usize(addr(&top))))) return refused(path, nibload.last_failure());
        Vec<u8, Heap> w = Vec::<u8, Heap>.with(Heap.new());
        text(&mut w, "loaded: ");
        number(&mut w, f64(count_ns(top)));
        text(&mut w, " top-level objects\n");
        unsafe { c_int x = write(1, w.as_slice().as_ptr(), w.len()); }
        return 0;
    }
    io.eprintln("nibobjects: cannot read {}", path);
    return 2;
}
u64 count_ns(u64 a) { return a == 0 ? 0 : msg.send0(a, msg.sel("count")); }

int main(void) {
    bool load = env.args_len() == 3 && env.arg(1).unwrap().len == 6 && env.arg(1).unwrap()[2] == u8('l');
    bool stand_ins = env.args_len() == 3 && env.arg(1).unwrap().len == 11 && env.arg(1).unwrap()[2] == u8('s');
    if (env.args_len() != 2 && !load && !stand_ins) {
        io.eprintln("usage: nibobjects [--load | --stand-ins] FILE");
        return 2;
    }
    unsafe { setenv(c"QUASAR_APPKIT_BACKEND", c"offscreen", 1); }
    frameworks.init();
    str path = env.arg(load || stand_ins ? 2 : 1).unwrap();
    if (load) return load_file(path);
    if (stand_ins) return load_with_stand_ins(path);
    if (fs.read_to_string(path) is ok(t)) {
        u64 why = 0;
        u64 r = 0;
        unsafe { r = nibcoder.decode(u64(usize(addr(t.as_str().as_ptr()))), u64(t.len()), 0, &mut why); }
        if (r == 0) {
            Vec<u8, Heap> w = Vec::<u8, Heap>.with(Heap.new());
            text(&mut w, "nibobjects: ");
            text(&mut w, path);
            text(&mut w, ": refused: ");
            if (why != 0) {
                quoted(&mut w, why);
            }
            w.push(10);
            unsafe { c_int x = write(2, w.as_slice().as_ptr(), w.len()); }
            return 1;
        }
        u64 objs = nibcoder.data_objects(r);
        u64 parents = nibcoder.data_parents(r);
        u64 root = nibcoder.data_root(r);
        u64 blocks = array.make(object.array_callbacks(), true);
        for (u64 i = 0; i < count(objs); i++) {
            u64 o = item(objs, i);
            u64 pa = item(parents, i);
            // File's Owner is the root, NSNull when decoded for no owner.
            bool top = pa == root || pa == cfnumber.null_obj();
            if (o == root || !top || o == 0) continue;
            // The placeholders: File's Owner (NSNull, decoded for no owner)
            // and the Application (the shared application).
            if (o == cfnumber.null_obj() || kind(o, "NSApplication")) continue;
            Vec<u8, Heap> b = Vec::<u8, Heap>.with(Heap.new());
            top_object(&mut b, o);
            sorted_insert(blocks, &mut b);
        }
        Vec<u8, Heap> all = Vec::<u8, Heap>.with(Heap.new());
        append_all(&mut all, blocks);
        slice<const u8> sa = all.as_slice();
        unsafe { c_int x = write(1, sa.as_ptr(), sa.len); }
        return 0;
    }
    io.eprintln("nibobjects: cannot read {}", path);
    return 2;
}
