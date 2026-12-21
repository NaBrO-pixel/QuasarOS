// Property-list checker for the validation suite (docs/VALIDATION.md §5,
// docs/FOUNDATION.md F4a).
//
//   plistcheck --fixtures DIR   writes the property-list fixtures to DIR
//   plistcheck FILE...          reads each file
//
// Reading must end in a refusal with a reason or in a document; a
// document must survive being written as XML and binary and read back
// (the same XML each time), and as CF objects (with each mutability
// option) must be writable again. Exit status 0, or 1 when one of these
// does not hold. A crash or a NovaC panic is the suite's failure.
@mode(controlled) module emulator.tests.validate.plistcheck;
import std.io;
import std.env;
import std.fs;
import std.heap.{Heap};
import alloc.vec.{Vec};
import alloc.string.{String};
import emulator.core.text;
import emulator.libraries.frameworks;
import emulator.libraries.cf.object;
import emulator.libraries.cf.plist as cfplist;
import emulator.support.plist;

slice<const u8> bytes_of(str t) { unsafe { return slice_from_raw(t.as_ptr(), t.len); } }
bool same(slice<const u8> a, slice<const u8> b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

// The number of nodes d's root has when shared ones are counted in each
// place (what XML writes), up to LIMIT.
constexpr u64 LIMIT = 200000;
u64 expanded(const plist.Doc& d) {
    usize n = d->nodes.len() / 4;
    Vec<u64, Heap> size = Vec::<u64, Heap>.with(Heap.new());
    for (usize i = 0; i < n; i++) {
        u64 k = plist.kind(d, u64(i));
        u64 total = 1;
        u64 c = k == plist.T_ARRAY || k == plist.T_DICT ? plist.count(d, u64(i)) : 0;
        for (u64 j = 0; j < c && total < LIMIT; j++) {
            u64 a = k == plist.T_ARRAY ? plist.element(d, u64(i), j) : plist.key_at(d, u64(i), j);
            u64 sa = a < u64(i) ? *size.at(usize(a)) : LIMIT;
            u64 sb = 0;
            if (k == plist.T_DICT) {
                u64 b = plist.value_at(d, u64(i), j);
                sb = b < u64(i) ? *size.at(usize(b)) : LIMIT;
            }
            total = total + sa + sb;
        }
        size.push(total < LIMIT ? total : LIMIT);
    }
    return n == 0 ? 0 : *size.at(usize(d->root));
}

// The first broken property of file t, or "".
str<'static> check_bytes(slice<const u8> t) {
    u32 format = 0;
    plist.Doc d = plist.read(t, &mut format);
    if (!d.ok) return d.error.len > 0 ? "" : "a refusal without a reason";
    if (expanded(&d) >= LIMIT) {
        // Too many shared objects to write as XML: the binary checks only.
        Vec<u8, Heap> w1 = Vec::<u8, Heap>.with(Heap.new());
        plist.write_binary(&d, d.root, &mut w1);
        plist.Doc r1 = plist.read_binary(w1.as_slice());
        if (!r1.ok) return "the binary written does not read";
        Vec<u8, Heap> w2 = Vec::<u8, Heap>.with(Heap.new());
        plist.write_binary(&r1, r1.root, &mut w2);
        if (!same(w1.as_slice(), w2.as_slice())) return "the binary written changes when read and written again";
        return check_cf(t);
    }
    Vec<u8, Heap> x1 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_xml(&d, d.root, &mut x1);
    Vec<u8, Heap> b1 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&d, d.root, &mut b1);
    plist.Doc rx = plist.read_xml(x1.as_slice());
    if (!rx.ok) return "the XML written does not read";
    Vec<u8, Heap> x2 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_xml(&rx, rx.root, &mut x2);
    if (!same(x1.as_slice(), x2.as_slice())) return "the XML written changes when read and written again";
    plist.Doc rb = plist.read_binary(b1.as_slice());
    if (!rb.ok) return "the binary written does not read";
    Vec<u8, Heap> x3 = Vec::<u8, Heap>.with(Heap.new());
    plist.write_xml(&rb, rb.root, &mut x3);
    if (!same(x1.as_slice(), x3.as_slice())) return "the binary written reads as another document";
    return check_cf(t);
}
// t as CF objects with each mutability option, written again.
str<'static> check_cf(slice<const u8> t) {
    for (u64 options = 0; options < 3; options++) {
        i64 f = 0;
        str<'static> why = "";
        usize at = 0;
        u64 o = cfplist.from_bytes(t, options, &mut f, &mut why, &mut at);
        if (o == 0) {
            if (why.len == 0) return "no CF object and no reason";
            continue;
        }
        Vec<u8, Heap> again = Vec::<u8, Heap>.with(Heap.new());
        bool written = cfplist.write(o, cfplist.FORMAT_BINARY, &mut again);
        object.release(o);
        if (!written) return "a CF object read from a property list cannot be written";
    }
    return "";
}

void put(str dir, str name, slice<const u8> b) {
    String<Heap> p = String::<Heap>.from(dir, Heap.new());
    p.push_str("/");
    p.push_str(name);
    if (fs.write_file(p.as_str(), b) is err(e)) io.eprintln("plistcheck: cannot write {}", p.as_str());
}

// Fixtures: every type in XML and binary (the binary one with 24 levels
// of shared arrays, 2^24 places in XML, so only the binary checks run on
// it), the OpenStep format and a .strings file.
void fixtures(str dir) {
    plist.Doc d = plist.empty_doc();
    Vec<u64, Heap> items = Vec::<u64, Heap>.with(Heap.new());
    items.push(plist.add_string(&mut d, bytes_of("plain <&> text")));
    items.push(plist.add_string(&mut d, bytes_of("\xc3\xa9\xf0\x9f\x98\x80 wide")));
    items.push(plist.add_integer(&mut d, -9223372036854775807 - 1));
    items.push(plist.add_integer(&mut d, 70000));
    items.push(plist.add_unsigned(&mut d, 18446744073709551615));
    items.push(plist.add_real(&mut d, 3.141592653589793));
    items.push(plist.add_bool(&mut d, true));
    items.push(plist.add_date(&mut d, 730902645.0));
    items.push(plist.add_uid(&mut d, 300));
    items.push(plist.add_data(&mut d, bytes_of("binary\x00\x01\x02\xff data that is long enough for two base64 lines of output")));
    u64 shared = plist.add_string(&mut d, bytes_of("shared"));
    items.push(shared);
    items.push(shared);
    u64 inner = plist.add_array(&mut d, items.as_slice().sub(0, 0));
    for (u32 i = 0; i < 24; i++) {
        u64[2] two = {inner, inner};
        inner = plist.add_array(&mut d, &two);
    }
    u64 k1 = plist.add_string(&mut d, bytes_of("list"));
    u64 v1 = plist.add_array(&mut d, items.as_slice());
    u64 k2 = plist.add_string(&mut d, bytes_of("empty"));
    u64 v2 = plist.add_dict(&mut d, items.as_slice().sub(0, 0));
    u64 k3 = plist.add_string(&mut d, bytes_of("shared"));
    u64[4] pairs = {k1, v1, k2, v2};
    u64 root = plist.add_dict(&mut d, &pairs);
    Vec<u8, Heap> x = Vec::<u8, Heap>.with(Heap.new());
    plist.write_xml(&d, root, &mut x);
    put(dir, "every.xml", x.as_slice());
    Vec<u8, Heap> b = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&d, root, &mut b);
    put(dir, "every.bplist", b.as_slice());
    u64[6] more = {k1, v1, k2, v2, k3, inner};
    u64 deep = plist.add_dict(&mut d, &more);
    Vec<u8, Heap> s = Vec::<u8, Heap>.with(Heap.new());
    plist.write_binary(&d, deep, &mut s);
    put(dir, "shared.bplist", s.as_slice());
    put(dir, "openstep.plist", bytes_of("// comment\n{ name = \"a \\\"b\\\" \\U00e9\"; list = (1, two, <0fa1>, {}, ()); 'k' = v; }\n"));
    put(dir, "text.strings", bytes_of("/* c */\n\"Hello\" = \"Bonjour\";\n\"Same\";\n"));
}

i32 run() {
    frameworks.init();
    if (env.args_len() == 3 && text.equals(env.arg(1).unwrap(), "--fixtures")) {
        fixtures(env.arg(2).unwrap());
        return 0;
    }
    if (env.args_len() < 2) {
        io.eprintln("usage: plistcheck --fixtures DIR | plistcheck FILE...");
        return 2;
    }
    i32 st = 0;
    for (usize i = 1; i < env.args_len(); i++) {
        str path = env.arg(i).unwrap();
        String<Heap> s = String::<Heap>.with(Heap.new());
        if (fs.read_to_string(path) is ok(t)) {
            s = t;
        } else {
            io.eprintln("plistcheck: cannot read {}", path);
            st = 1;
            continue;
        }
        str<'static> broken = check_bytes(bytes_of(s.as_str()));
        if (broken.len > 0) {
            io.eprintln("plistcheck: {}: {}", path, broken);
            st = 1;
        }
    }
    return st;
}

int main(void) {
    return run();
}
