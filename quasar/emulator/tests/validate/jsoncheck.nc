// JSON checker for the validation suite (docs/VALIDATION.md §5,
// docs/FOUNDATION.md F4b).
//
//   jsoncheck --fixtures DIR   writes the JSON fixtures to DIR
//   jsoncheck FILE...          reads each file
//
// Reading (fragments allowed) must end in a refusal with a reason and a
// place, or in a value; a value, as CF objects (with each reading
// option), must write as JSON (compact and pretty, sorted keys) that
// reads back as an equal object. Exit status 0, or 1 when one of these
// does not hold. A crash or a NovaC panic is the suite's failure.
@mode(controlled) module emulator.tests.validate.jsoncheck;
import std.io;
import std.env;
import std.fs;
import std.heap.{Heap};
import alloc.vec.{Vec};
import alloc.string.{String};
import emulator.core.text;
import emulator.libraries.frameworks;
import emulator.libraries.cf.object;
import emulator.objc.fjson;
import emulator.support.json;

slice<const u8> bytes_of(str t) { unsafe { return slice_from_raw(t.as_ptr(), t.len); } }

str<'static> check_bytes(slice<const u8> t) {
    json.Doc d = json.read(t, true);
    if (!d.ok) return d.error.len > 0 && d.line >= 1 && d.column >= 1 ? "" : "a refusal without a reason or a place";
    for (u64 options = 0; options < 4; options++) {
        u64 o = fjson.object_of(&d, d.root, options);
        if (o == 0) return "a value read that has no CF object";
        for (u64 w = 0; w < 2; w++) {
            Vec<u8, Heap> out = Vec::<u8, Heap>.with(Heap.new());
            if (!fjson.to_json(o, fjson.WRITE_FRAGMENTS | fjson.WRITE_SORTED | (w == 1 ? fjson.WRITE_PRETTY : 0), &mut out)) {
                object.release(o);
                return "a value read cannot be written";
            }
            json.Doc again = json.read(out.as_slice(), true);
            if (!again.ok) {
                object.release(o);
                return "the JSON written does not read";
            }
            u64 o2 = fjson.object_of(&again, again.root, 0);
            bool same = o2 != 0 && object.equal(o, o2);
            if (o2 != 0) object.release(o2);
            if (!same) {
                object.release(o);
                return "the JSON written reads as another value";
            }
        }
        object.release(o);
    }
    return "";
}

void put(str dir, str name, str body) {
    String<Heap> p = String::<Heap>.from(dir, Heap.new());
    p.push_str("/");
    p.push_str(name);
    if (fs.write_file(p.as_str(), bytes_of(body)) is err(e)) io.eprintln("jsoncheck: cannot write {}", p.as_str());
}

void fixtures(str dir) {
    put(dir, "object.json", "{\n  \"name\": \"Widget \\\"Pro\\\" \\u00e9 \\ud83d\\ude00\",\n  \"path\": \"a\\/b\\\\c\\n\",\n  \"n\": [0, -7, 1.5e3, 2.5, -9223372036854775808, 9223372036854775807, 123456789012345678901234567890],\n  \"flags\": {\"on\": true, \"off\": false, \"none\": null},\n  \"empty\": [{}, [], \"\"]\n}\n");
    put(dir, "array.json", "[[[[[[1,2,[3,[4,{\"k\":[5,{\"j\":\"v\"}]}]]]]]]], \"caf\xc3\xa9\", 1e-300, -0.0]");
    put(dir, "utf16.json", "\xff\xfe[\x00\"\x00\x3d\xd8\x00\xde\"\x00,\x001\x00]\x00");
    put(dir, "fragment.json", "  \"just text\"  ");
}

i32 run() {
    frameworks.init();
    if (env.args_len() == 3 && text.equals(env.arg(1).unwrap(), "--fixtures")) {
        fixtures(env.arg(2).unwrap());
        return 0;
    }
    if (env.args_len() < 2) {
        io.eprintln("usage: jsoncheck --fixtures DIR | jsoncheck FILE...");
        return 2;
    }
    i32 st = 0;
    for (usize i = 1; i < env.args_len(); i++) {
        str path = env.arg(i).unwrap();
        String<Heap> s = String::<Heap>.with(Heap.new());
        if (fs.read_to_string(path) is ok(t)) {
            s = t;
        } else {
            io.eprintln("jsoncheck: cannot read {}", path);
            st = 1;
            continue;
        }
        str<'static> broken = check_bytes(bytes_of(s.as_str()));
        if (broken.len > 0) {
            io.eprintln("jsoncheck: {}: {}", path, broken);
            st = 1;
        }
    }
    return st;
}

int main(void) {
    return run();
}
