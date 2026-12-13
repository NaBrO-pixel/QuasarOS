// emulator.loader.bundle: finding the executable of a macOS application
// bundle (Foo.app/Contents/Info.plist names it in CFBundleExecutable; the
// file is Foo.app/Contents/MacOS/<name>), following Apple's published
// bundle structure. Only XML property lists are read so far; a binary
// property list ("bplist00") is reported as unsupported.
@mode(controlled) module emulator.loader.bundle;
import alloc.string.{String};
import std.heap.{Heap};
import std.fs;
import emulator.core.error;
import emulator.core.text;
import emulator.system.mapfile;

str skip_space(str s) {
    usize i = 0;
    while (i < s.len && text.is_space(s[i])) i++;
    return s.sub(i, s.len);
}

// The index of needle in s.
public optional<usize> index_of(str s, str needle) {
    if (needle.len == 0 || needle.len > s.len) return none;
    for (usize i = 0; i + needle.len <= s.len; i++) {
        if (text.equals(s.sub(i, i + needle.len), needle)) return some(i);
    }
    return none;
}

// The value of key in an XML property list's top-level dictionary, when it
// is a plain <string> (no entities, no CDATA). Errors name the problem.
public result<str<'a>, error.Error> xml_string_value<'a>(str<'a> plist, str key, str file) {
    if (text.starts_with(plist, "bplist")) {
        return err(error.make(error.Kind.Unsupported, "{}: binary property lists are not supported yet (planned for Phase 4)", file));
    }
    if (index_of(plist, "<plist").is_none()) {
        return err(error.invalid("{}: not an XML property list", file));
    }
    text.Fixed want = text.Fixed.empty();
    if (!(want.push("<key>") && want.push(key) && want.push("</key>"))) {
        return err(error.make(error.Kind.Internal, "key too long"));
    }
    usize at = 0;
    if (index_of(plist, want.as_str()) is some(i)) { at = i + want.as_str().len; } else {
        return err(error.invalid("{}: has no {} key", file, key));
    }
    str rest = skip_space(plist.sub(at, plist.len));
    if (!text.starts_with(rest, "<string>")) {
        return err(error.invalid("{}: {} is not a <string>", file, key));
    }
    rest = rest.sub(8, rest.len);
    usize end = 0;
    if (index_of(rest, "</string>") is some(e)) { end = e; } else {
        return err(error.invalid("{}: unterminated <string> for {}", file, key));
    }
    str v = rest.sub(0, end);
    if (text.find(v, '&').is_some() || text.find(v, '<').is_some()) {
        return err(error.make(error.Kind.Unsupported, "{}: {} uses XML entities or markup, which are not supported yet", file, key));
    }
    return ok(v);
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
        str name = try xml_string_value(s->as_str(), "CFBundleExecutable", plist_path.as_str());
        name = text.trim(name);
        if (name.len == 0 || text.find(name, '/').is_some() || text.equals(name, "..") || text.equals(name, ".")) {
            return err(error.invalid("{}: CFBundleExecutable '{}' is not a plain file name", plist_path.as_str(), name));
        }
        if (!(out->push(dir) && out->push("/Contents/MacOS/") && out->push(name))) {
            return err(error.make(error.Kind.Usage, "bundle executable path is too long"));
        }
    }
    return ok(true);
}
