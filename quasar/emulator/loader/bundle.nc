// emulator.loader.bundle: finding the executable of a macOS application
// bundle (Foo.app/Contents/Info.plist names it in CFBundleExecutable; the
// file is Foo.app/Contents/MacOS/<name>), following Apple's published
// bundle structure. Info.plist may be in any of the three property list
// formats (emulator.support.plist).
@mode(controlled) module emulator.loader.bundle;
import alloc.string.{String};
import std.heap.{Heap};
import std.fs;
import emulator.core.error;
import emulator.core.text;
import emulator.system.mapfile;
import emulator.support.plist as pl;

// The index of needle in s.
public optional<usize> index_of(str s, str needle) {
    if (needle.len == 0 || needle.len > s.len) return none;
    for (usize i = 0; i + needle.len <= s.len; i++) {
        if (text.equals(s.sub(i, i + needle.len), needle)) return some(i);
    }
    return none;
}

// The value of key in a property list's top-level dictionary (any of the
// three formats, read with emulator.support.plist), when it is a string;
// out receives it. Errors name the problem.
public result<void, error.Error> string_value(str plist, str key, str file, text.Fixed& out) {
    out->clear();
    u32 format = 0;
    pl.Doc d = pl.read(plist, &mut format);
    if (!d.ok) return err(error.invalid("{}: not a property list: {} (at byte {})", file, d.error, d.error_at));
    if (pl.kind(&d, d.root) != pl.T_DICT) return err(error.invalid("{}: the property list is not a dictionary", file));
    u64 v = 0;
    if (pl.lookup(&d, d.root, key) is some(n)) { v = n; } else {
        return err(error.invalid("{}: has no {} key", file, key));
    }
    if (pl.kind(&d, v) != pl.T_STRING) return err(error.invalid("{}: {} is not a string", file, key));
    str value = pl.bytes(&d, v);
    if (!out->push(value)) return err(error.make(error.Kind.Usage, "{}: {} is too long", file, key));
    return ok();
}

// For a bundle directory, out receives the executable's path. False (and
// out empty) when dir has no Contents/Info.plist.
public result<bool, error.Error> executable(str dir, text.Fixed& out) {
    out->clear();
    text.Fixed plist_path = text.Fixed.empty();
    if (!(plist_path.push(dir) && plist_path.push("/Contents/Info.plist"))) {
        return err(error.make(error.Kind.Usage, "bundle path is too long"));
    }
    mapfile.Kind k = try mapfile.kind_of(plist_path.as_str());
    if (k != mapfile.Kind.Regular) return ok(false);
    result<String<Heap>, fs.Error> whole = fs.read_to_string(plist_path.as_str());
    auto r = whole.as_ref();
    if (r is err(e)) return err(error.os(e->code, "cannot read {}", plist_path.as_str()));
    if (r is ok(s)) {
        text.Fixed value = text.Fixed.empty();
        try string_value(s->as_str(), "CFBundleExecutable", plist_path.as_str(), &mut value);
        str name = text.trim(value.as_str());
        if (name.len == 0 || text.find(name, '/').is_some() || text.equals(name, "..") || text.equals(name, ".")) {
            return err(error.invalid("{}: CFBundleExecutable '{}' is not a plain file name", plist_path.as_str(), name));
        }
        if (!(out->push(dir) && out->push("/Contents/MacOS/") && out->push(name))) {
            return err(error.make(error.Kind.Usage, "bundle executable path is too long"));
        }
    }
    return ok(true);
}
