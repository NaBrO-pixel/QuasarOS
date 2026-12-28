// Nib checker for the validation suite and tests/appkit/nibs (docs/APPKIT.md
// A9b, docs/NIBS.md, docs/VALIDATION.md §5).
//
//   nibcheck --fixtures DIR    writes a keyed-archive and a NIBArchive nib to DIR
//   nibcheck --dump FILE       prints FILE's graph (objects numbered from the root)
//   nibcheck --summary FILE    prints its container, classes, connections and windows
//   nibcheck FILE...           reads each file
//
// Reading must end in a refusal with a reason or in a graph whose
// references and lists are all inside it; a graph must survive being
// written as a NIBArchive file and read back (the same graph, and the
// same file when written again). Exit status 0, or 1 when one of these
// does not hold (or, with --dump and --summary, when the file is
// refused). A crash or a NovaC panic is the suite's failure.
@mode(controlled) module emulator.tests.validate.nibcheck;
import std.io;
import std.env;
import std.fs;
import std.heap.{Heap};
import alloc.vec.{Vec};
import alloc.string.{String};
import emulator.core.text;
import emulator.support.nib;
import emulator.support.plist;

slice<const u8> bytes_of(str t) { unsafe { return slice_from_raw(t.as_ptr(), t.len); } }
extern "C" {
    c_int write(c_int fd, const u8* buf, usize n);
}
void out_bytes(slice<const u8> b) {
    usize at = 0;
    while (at < b.len) {
        c_int w = 0;
        unsafe { w = write(1, b.as_ptr() + at, b.len - at); }
        if (w <= 0) return;
        at = at + usize(w);
    }
}
bool same(slice<const u8> a, slice<const u8> b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) {
        if (a[i] != b[i]) return false;
    }
    return true;
}
void text_to(Vec<u8, Heap>& out, str t) {
    for (usize k = 0; k < t.len; k++) out->push(t[k]);
}
void bytes_to(Vec<u8, Heap>& out, slice<const u8> t) {
    for (usize k = 0; k < t.len; k++) out->push(t[k]);
}
void num_to(Vec<u8, Heap>& out, u64 v) {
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
void int_to(Vec<u8, Heap>& out, u64 bits) {
    if (bits >= 0x8000000000000000) {
        out->push(u8('-'));
        num_to(out, ~bits + 1);
    } else {
        num_to(out, bits);
    }
}
u8 hex(u64 v) { return v < 10 ? u8('0') + u8(v) : u8('a') + u8(v - 10); }
void quoted(Vec<u8, Heap>& out, slice<const u8> s) {
    out->push(u8('"'));
    for (usize i = 0; i < s.len; i++) {
        u8 c = s[i];
        if (c == u8('"') || c == u8('\\')) {
            out->push(u8('\\'));
            out->push(c);
        } else if (c == u8('\n')) {
            text_to(out, "\\n");
        } else if (c < 0x20 || c == 0x7f) {
            text_to(out, "\\x");
            out->push(hex(u64(c >> 4)));
            out->push(hex(u64(c & 15)));
        } else {
            out->push(c);
        }
    }
    out->push(u8('"'));
}

// ---- the graph's consistency --------------------------------------------------------------------

// The first broken property of graph g, or "".
str<'static> consistent(const nib.Graph& g) {
    u64 n = nib.object_count(g);
    if (n == 0 || g->root >= n) return "no root object";
    usize nf = g->fields.len() / 4;
    u64 ni = nib.item_count(g);
    u64 nn = u64(g->names.len() / 2);
    u64 pool = u64(g->pool.len());
    for (u64 o = 0; o < n; o++) {
        if (*g->objs.at(usize(3 * o)) >= nn) return "a class name outside the names";
        u64 first = *g->objs.at(usize(3 * o + 1));
        u64 c = nib.field_count(g, o);
        if (first > u64(nf) || c > u64(nf) - first) return "fields outside the field table";
    }
    for (usize f = 0; f < nf; f++) {
        if (nib.field_word(g, u64(f), 0) >= nn) return "a key outside the names";
        u64 k = nib.field_word(g, u64(f), 1);
        u64 a = nib.field_word(g, u64(f), 2);
        u64 b = nib.field_word(g, u64(f), 3);
        str<'static> why = value_ok(k, a, b, n, ni, pool, false);
        if (why.len > 0) return why;
        if (k == nib.V_LIST) {
            for (u64 i = a; i < a + b; i++) {
                why = value_ok(nib.item_word(g, i, 0), nib.item_word(g, i, 1), nib.item_word(g, i, 2), n, ni, pool, true);
                if (why.len > 0) return why;
            }
        }
    }
    for (usize i = 0; i < usize(nn); i++) {
        if (*g->names.at(2 * i) + *g->names.at(2 * i + 1) > pool) return "a name outside the pool";
    }
    return "";
}
str<'static> value_ok(u64 k, u64 a, u64 b, u64 n, u64 ni, u64 pool, bool in_list) {
    if (k < nib.V_NIL || k > nib.V_LIST) return "a value of no kind";
    if (k == nib.V_REF && a >= n) return "a reference outside the objects";
    if ((k == nib.V_DATA || k == nib.V_STRING) && (a > pool || b > pool - a)) return "bytes outside the pool";
    if (k == nib.V_LIST && (in_list || a > ni || b > ni - a)) return "a list outside the items, or in a list";
    if (k == nib.V_BOOL && a > 1) return "a boolean other than 0 and 1";
    return "";
}

// ---- the dump: objects numbered in the order they are reached from the root -----------------------

struct Order {
    Vec<u64, Heap> num;    // object -> number + 1
    Vec<u64, Heap> queue;  // numbered objects, in order
}
void reach(Order& r, u64 o) {
    if (*r->num.at(usize(o)) != 0) return;
    r->queue.push(o);
    *r->num.at_mut(usize(o)) = u64(r->queue.len());
}
void reach_value(Order& r, const nib.Graph& g, u64 k, u64 a, u64 b) {
    if (k == nib.V_REF) reach(r, a);
    if (k == nib.V_LIST) {
        for (u64 i = a; i < a + b; i++) {
            if (nib.item_word(g, i, 0) == nib.V_REF) reach(r, nib.item_word(g, i, 1));
        }
    }
}
Order order(const nib.Graph& g) {
    Order r = Order{Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new())};
    for (u64 o = 0; o < nib.object_count(g); o++) r.num.push(0);
    reach(&mut r, g->root);
    usize at = 0;
    while (at < r.queue.len()) {
        u64 o = *r.queue.at(at);
        at++;
        for (u64 i = 0; i < nib.field_count(g, o); i++) {
            u64 f = nib.field_of(g, o, i);
            reach_value(&mut r, g, nib.field_word(g, f, 1), nib.field_word(g, f, 2), nib.field_word(g, f, 3));
        }
    }
    return r;
}
void value_to(Vec<u8, Heap>& out, const nib.Graph& g, const Order& r, u64 k, u64 a, u64 b) {
    if (k == nib.V_NIL) { text_to(out, "nil"); }
    else if (k == nib.V_BOOL) { text_to(out, a != 0 ? "true" : "false"); }
    else if (k == nib.V_INT) { int_to(out, a); }
    else if (k == nib.V_REAL) { plist.real_text(out, bitcast::<f64>(a)); if (b == 1) text_to(out, "f"); }
    else if (k == nib.V_DATA) {
        out->push(u8('<'));
        slice<const u8> d = nib.pool_bytes(g, a, b);
        for (usize i = 0; i < d.len; i++) {
            out->push(hex(u64(d[i] >> 4)));
            out->push(hex(u64(d[i] & 15)));
        }
        out->push(u8('>'));
    } else if (k == nib.V_STRING) { quoted(out, nib.pool_bytes(g, a, b)); }
    else if (k == nib.V_REF) { out->push(u8('#')); num_to(out, *r->num.at(usize(a)) - 1); }
    else if (k == nib.V_LIST) {
        out->push(u8('['));
        for (u64 i = a; i < a + b; i++) {
            if (i > a) text_to(out, ", ");
            value_to(out, g, r, nib.item_word(g, i, 0), nib.item_word(g, i, 1), nib.item_word(g, i, 2));
        }
        out->push(u8(']'));
    }
}
// The graph as text: each reached object, its fields sorted by key (a
// keyed archive's order of keys is not NIBArchive's), then the number of
// objects not reached.
void dump(Vec<u8, Heap>& out, const nib.Graph& g) {
    Order r = order(g);
    for (usize q = 0; q < r.queue.len(); q++) {
        u64 o = *r.queue.at(q);
        out->push(u8('#'));
        num_to(out, u64(q));
        out->push(u8(' '));
        bytes_to(out, nib.class_name(g, o));
        out->push(u8('\n'));
        // Fields by key, then by place (several fields can share a key).
        Vec<u64, Heap> flds = Vec::<u64, Heap>.with(Heap.new());
        for (u64 i = 0; i < nib.field_count(g, o); i++) flds.push(nib.field_of(g, o, i));
        for (usize i = 1; i < flds.len(); i++) {
            usize j = i;
            while (j > 0 && before(g, *flds.at(j), *flds.at(j - 1))) {
                u64 t = *flds.at(j);
                u64 prev = *flds.at(j - 1);
                *flds.at_mut(j) = prev;
                *flds.at_mut(j - 1) = t;
                j--;
            }
        }
        for (usize i = 0; i < flds.len(); i++) {
            u64 f = *flds.at(i);
            text_to(out, "  ");
            bytes_to(out, nib.field_key(g, f));
            text_to(out, " = ");
            value_to(out, g, &r, nib.field_word(g, f, 1), nib.field_word(g, f, 2), nib.field_word(g, f, 3));
            out->push(u8('\n'));
        }
    }
    text_to(out, "not reached: ");
    num_to(out, nib.object_count(g) - u64(r.queue.len()));
    out->push(u8('\n'));
}
bool before(const nib.Graph& g, u64 f1, u64 f2) {
    slice<const u8> a = nib.field_key(g, f1);
    slice<const u8> b = nib.field_key(g, f2);
    usize n = a.len < b.len ? a.len : b.len;
    for (usize i = 0; i < n; i++) {
        if (a[i] != b[i]) return a[i] < b[i];
    }
    return a.len < b.len;
}

// ---- checks -------------------------------------------------------------------------------------

str<'static> check_bytes(slice<const u8> t) {
    nib.Graph g = nib.read(t);
    if (!g.ok) return g.error.len > 0 ? "" : "a refusal without a reason";
    str<'static> why = consistent(&g);
    if (why.len > 0) return why;
    if (!nib.writable(&g)) return "";
    Vec<u8, Heap> w1 = Vec::<u8, Heap>.with(Heap.new());
    if (!nib.write_nibarchive(&g, &mut w1)) return "a writable graph not written";
    nib.Graph g2 = nib.read(w1.as_slice());
    if (!g2.ok) return "the NIBArchive written does not read";
    Vec<u8, Heap> d1 = Vec::<u8, Heap>.with(Heap.new());
    dump(&mut d1, &g);
    Vec<u8, Heap> d2 = Vec::<u8, Heap>.with(Heap.new());
    dump(&mut d2, &g2);
    if (!same(d1.as_slice(), d2.as_slice())) return "the NIBArchive written reads as another graph";
    Vec<u8, Heap> w2 = Vec::<u8, Heap>.with(Heap.new());
    if (!nib.write_nibarchive(&g2, &mut w2) || !same(w1.as_slice(), w2.as_slice())) return "the NIBArchive written changes when read and written again";
    return "";
}

// ---- the summary --------------------------------------------------------------------------------

struct Count {
    Vec<u64, Heap> names;   // a class name (an object of that class) per entry
    Vec<u64, Heap> counts;
}
void summary(Vec<u8, Heap>& out, const nib.Graph& g) {
    text_to(out, "container: ");
    text_to(out, g->container == nib.CONTAINER_KEYED ? "keyed archive" : "NIBArchive");
    out->push(u8('\n'));
    Order r = order(g);
    text_to(out, "objects: ");
    num_to(out, nib.object_count(g));
    text_to(out, ", reached from the root: ");
    num_to(out, u64(r.queue.len()));
    out->push(u8('\n'));
    // Classes of the reached objects, sorted by name.
    Count c = Count{Vec::<u64, Heap>.with(Heap.new()), Vec::<u64, Heap>.with(Heap.new())};
    for (usize q = 0; q < r.queue.len(); q++) {
        u64 o = *r.queue.at(q);
        bool found = false;
        for (usize i = 0; i < c.names.len() && !found; i++) {
            if (same(nib.class_name(g, *c.names.at(i)), nib.class_name(g, o))) {
                u64 cc = *c.counts.at(i) + 1;
                *c.counts.at_mut(i) = cc;
                found = true;
            }
        }
        if (!found) {
            c.names.push(o);
            c.counts.push(1);
        }
    }
    for (usize i = 1; i < c.names.len(); i++) {
        usize j = i;
        while (j > 0 && name_before(g, *c.names.at(j), *c.names.at(j - 1))) {
            u64 t = *c.names.at(j);
            u64 pn = *c.names.at(j - 1);
            *c.names.at_mut(j) = pn;
            *c.names.at_mut(j - 1) = t;
            u64 u = *c.counts.at(j);
            u64 pc = *c.counts.at(j - 1);
            *c.counts.at_mut(j) = pc;
            *c.counts.at_mut(j - 1) = u;
            j--;
        }
    }
    text_to(out, "classes:\n");
    for (usize i = 0; i < c.names.len(); i++) {
        text_to(out, "  ");
        num_to(out, *c.counts.at(i));
        out->push(u8(' '));
        bytes_to(out, nib.class_name(g, *c.names.at(i)));
        out->push(u8('\n'));
    }
    // Windows: their titles, in the order reached.
    text_to(out, "windows:");
    for (usize q = 0; q < r.queue.len(); q++) {
        u64 o = *r.queue.at(q);
        if (!nib.is_class(g, o, "NSWindowTemplate")) continue;
        out->push(u8(' '));
        optional<u64> t = nib.find(g, o, "NSWindowTitle");
        if (t.is_none()) {
            text_to(out, "(no title)");
            continue;
        }
        u64 f = t.unwrap();
        u64 k = nib.field_word(g, f, 1);
        if (k == nib.V_REF && nib.is_class(g, nib.field_word(g, f, 2), "NSMutableString")) {
            optional<u64> s = nib.find(g, nib.field_word(g, f, 2), "NS.string");
            if (s.is_some()) f = s.unwrap();
            k = nib.field_word(g, f, 1);
        }
        if (k == nib.V_STRING) { quoted(out, nib.pool_bytes(g, nib.field_word(g, f, 2), nib.field_word(g, f, 3))); } else { text_to(out, "(not a string)"); }
    }
    out->push(u8('\n'));
}
bool name_before(const nib.Graph& g, u64 o1, u64 o2) {
    slice<const u8> a = nib.class_name(g, o1);
    slice<const u8> b = nib.class_name(g, o2);
    usize n = a.len < b.len ? a.len : b.len;
    for (usize i = 0; i < n; i++) {
        if (a[i] != b[i]) return a[i] < b[i];
    }
    return a.len < b.len;
}

// ---- fixtures -----------------------------------------------------------------------------------

void put(str dir, str name, slice<const u8> b) {
    String<Heap> p = String::<Heap>.from(dir, Heap.new());
    p.push_str("/");
    p.push_str(name);
    if (fs.write_file(p.as_str(), b) is err(e)) io.eprintln("nibcheck: cannot write {}", p.as_str());
}
u64 s_node(plist.Doc& d, str s) { return plist.add_string(d, bytes_of(s)); }
u64 klass(plist.Doc& d, str name) {
    u64[2] cl = {s_node(d, name), s_node(d, "NSObject")};
    u64[4] p = {s_node(d, "$classname"), s_node(d, name), s_node(d, "$classes"), plist.add_array(d, &cl)};
    return plist.add_dict(d, &p);
}
// A window with a button and an outlet, as a keyed archive; the same
// graph written as a NIBArchive file.
void fixtures(str dir) {
    plist.Doc d = plist.empty_doc();
    Vec<u64, Heap> o = Vec::<u64, Heap>.with(Heap.new());
    o.push(s_node(&mut d, "$null"));
    // 1 NSIBObjectData, 2 File's Owner, 3 its class name, 4 connections,
    // 5 an outlet, 6 the window, 7 "Hello", 8 the button, 9 its label,
    // 10 the outlet's name, 11.. classes.
    u64[6] od = {s_node(&mut d, "$class"), plist.add_uid(&mut d, 11), s_node(&mut d, "NSRoot"), plist.add_uid(&mut d, 2), s_node(&mut d, "NSConnections"),
                 plist.add_uid(&mut d, 4)};
    o.push(plist.add_dict(&mut d, &od));
    u64[4] cu = {s_node(&mut d, "$class"), plist.add_uid(&mut d, 12), s_node(&mut d, "NSClassName"), plist.add_uid(&mut d, 3)};
    o.push(plist.add_dict(&mut d, &cu));
    o.push(s_node(&mut d, "NSApplication"));
    u64[1] els = {plist.add_uid(&mut d, 5)};
    u64[4] ar = {s_node(&mut d, "$class"), plist.add_uid(&mut d, 13), s_node(&mut d, "NS.objects"), plist.add_array(&mut d, &els)};
    o.push(plist.add_dict(&mut d, &ar));
    u64[8] oc = {s_node(&mut d, "$class"), plist.add_uid(&mut d, 14), s_node(&mut d, "NSSource"), plist.add_uid(&mut d, 2), s_node(&mut d, "NSDestination"),
                 plist.add_uid(&mut d, 6), s_node(&mut d, "NSLabel"), plist.add_uid(&mut d, 10)};
    o.push(plist.add_dict(&mut d, &oc));
    u64[10] wt = {s_node(&mut d, "$class"), plist.add_uid(&mut d, 15), s_node(&mut d, "NSWindowTitle"), plist.add_uid(&mut d, 7),
                  s_node(&mut d, "NSWindowStyleMask"), plist.add_integer(&mut d, 15), s_node(&mut d, "NSWindowView"), plist.add_uid(&mut d, 8),
                  s_node(&mut d, "NSMinSize"), plist.add_real(&mut d, 120.5)};
    o.push(plist.add_dict(&mut d, &wt));
    o.push(s_node(&mut d, "Hello"));
    u64[8] bt = {s_node(&mut d, "$class"), plist.add_uid(&mut d, 16), s_node(&mut d, "NSContents"), plist.add_uid(&mut d, 9), s_node(&mut d, "NSEnabled"),
                 plist.add_bool(&mut d, true), s_node(&mut d, "NSTag"), plist.add_integer(&mut d, -7)};
    o.push(plist.add_dict(&mut d, &bt));
    o.push(s_node(&mut d, "Press \"me\""));
    o.push(s_node(&mut d, "window"));
    o.push(klass(&mut d, "NSIBObjectData"));
    o.push(klass(&mut d, "NSCustomObject"));
    o.push(klass(&mut d, "NSMutableArray"));
    o.push(klass(&mut d, "NSNibOutletConnector"));
    o.push(klass(&mut d, "NSWindowTemplate"));
    o.push(klass(&mut d, "NSButton"));
    u64[4] top = {s_node(&mut d, "IB.objectdata"), plist.add_uid(&mut d, 1), s_node(&mut d, "IB.systemFontUpdateVersion"), plist.add_integer(&mut d, 1)};
    u64 objects = plist.add_array(&mut d, o.as_slice());
    u64[8] root = {s_node(&mut d, "$archiver"), s_node(&mut d, "NSKeyedArchiver"), s_node(&mut d, "$version"), plist.add_integer(&mut d, 100000),
                   s_node(&mut d, "$top"), plist.add_dict(&mut d, &top), s_node(&mut d, "$objects"), objects};
    u64 r = plist.add_dict(&mut d, &root);
    Vec<u8, Heap> keyed = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&d, r, &mut keyed);
    put(dir, "window.keyed.nib", keyed.as_slice());
    nib.Graph g = nib.read(keyed.as_slice());
    Vec<u8, Heap> w = Vec::<u8, Heap>.with(Heap.new());
    if (!g.ok || !nib.write_nibarchive(&g, &mut w)) {
        io.eprintln("nibcheck: the fixture does not read: {}", g.error);
        return;
    }
    put(dir, "window.nibarchive.nib", w.as_slice());
}

// ---- main ---------------------------------------------------------------------------------------

bool read_file(str path, String<Heap>& s) {
    if (fs.read_to_string(path) is ok(t)) {
        *s = t;
        return true;
    }
    io.eprintln("nibcheck: cannot read {}", path);
    return false;
}

i32 run() {
    if (env.args_len() == 3 && text.equals(env.arg(1).unwrap(), "--fixtures")) {
        fixtures(env.arg(2).unwrap());
        return 0;
    }
    if (env.args_len() == 3 && (text.equals(env.arg(1).unwrap(), "--dump") || text.equals(env.arg(1).unwrap(), "--summary"))) {
        String<Heap> s = String::<Heap>.with(Heap.new());
        str path = env.arg(2).unwrap();
        if (!read_file(path, &mut s)) return 1;
        nib.Graph g = nib.read(bytes_of(s.as_str()));
        if (!g.ok) {
            io.eprintln("nibcheck: {}: refused at {}: {}", path, g.error_at, g.error);
            return 1;
        }
        Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
        if (text.equals(env.arg(1).unwrap(), "--dump")) { dump(&mut out, &g); } else { summary(&mut out, &g); }
        out_bytes(out.as_slice());
        return 0;
    }
    if (env.args_len() < 2) {
        io.eprintln("usage: nibcheck --fixtures DIR | --dump FILE | --summary FILE | nibcheck FILE...");
        return 2;
    }
    i32 st = 0;
    for (usize i = 1; i < env.args_len(); i++) {
        str path = env.arg(i).unwrap();
        String<Heap> s = String::<Heap>.with(Heap.new());
        if (!read_file(path, &mut s)) {
            st = 1;
            continue;
        }
        str<'static> broken = check_bytes(bytes_of(s.as_str()));
        if (broken.len > 0) {
            io.eprintln("nibcheck: {}: {}", path, broken);
            st = 1;
        }
    }
    return st;
}

int main(void) {
    return run();
}
