// emulator.objc.furl: NSURL (bridged with CFURL), NSURLComponents,
// NSURLQueryItem, NSString's percent encoding and NSCharacterSet's URL
// sets (docs/FOUNDATION.md F3a), after Apple's documentation of these
// classes. libraries/cf/url.nc has the rules for parsing, resolution and
// file URLs.
//
// - NSURL's accessors (scheme, host, port, user, password, path, query,
//   fragment) read the absolute URL; relativeString and relativePath the
//   URL's own text. host, user, password and path are percent-decoded,
//   query and fragment are not. path has no trailing "/" (except "/").
// - URLByAppendingPathComponent: on a file URL asks the file system
//   whether the result is a directory, and if so ends it in "/".
// - NSURLComponents keeps each part percent-encoded; the plain accessors
//   decode, the plain setters encode with the URL character sets. The
//   percentEncoded setters refuse characters a part may not hold
//   (NSInvalidArgumentException). queryItems splits the query at "&" and
//   "="; setting them encodes "&" and "=" in names and "&" in values as
//   well as what the query set does not allow ("+" is left alone).
@mode(controlled) module emulator.objc.furl;
import emulator.libraries.cf.array;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.number;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;
import emulator.libraries.cf.url;
import emulator.libraries.cf.urlkeys;
import emulator.libraries.cf.data as cfdata;
import emulator.objc.classes;
import emulator.objc.fbase;
import emulator.objc.ffile;
import emulator.objc.nsobject;

void fail(str what, str why) {
    buf.Buf b = buf.make();
    buf.text(&mut b, "*** ");
    buf.text(&mut b, what);
    buf.text(&mut b, ": ");
    buf.text(&mut b, why);
    fbase.raise_cf(fbase.INVALID_ARGUMENT, string.from_ascii(b.p, b.len));
}
void need_string(u64 s, str what) {
    if (s == 0) fail(what, "nil string parameter");
    if (!string.is_string(s)) fail(what, "the argument is not a string");
}
void need_url(u64 u, str what) {
    if (u != 0 && !url.is_url(u)) fail(what, "the base is not an NSURL");
}

// ---- NSURL ---------------------------------------------------------------------------------------

u64 with_string(u64 s, u64 b, str what) {
    need_string(s, what);
    need_url(b, what);
    return url.quasar_CFURLCreateWithString(0, s, b);
}
extern "C" u64 quasar_NSURL_URLWithString(u64 c, u64 cmd, u64 s) {
    u64 u = with_string(s, 0, "+[NSURL URLWithString:]");
    return u == 0 ? 0 : fbase.ar(u);
}
extern "C" u64 quasar_NSURL_URLWithStringRelative(u64 c, u64 cmd, u64 s, u64 b) {
    u64 u = with_string(s, b, "+[NSURL URLWithString:relativeToURL:]");
    return u == 0 ? 0 : fbase.ar(u);
}
extern "C" u64 quasar_NSURL_initWithString(u64 o, u64 cmd, u64 s) {
    fbase.drop(o);
    return with_string(s, 0, "-[NSURL initWithString:]");
}
extern "C" u64 quasar_NSURL_initWithStringRelative(u64 o, u64 cmd, u64 s, u64 b) {
    fbase.drop(o);
    return with_string(s, b, "-[NSURL initWithString:relativeToURL:]");
}

// dir: 1, 0, or -1 to ask the file system.
u64 file_with(u64 p, i32 dir, u64 b, str what) {
    need_string(p, what);
    need_url(b, what);
    if (string.length(p) == 0) fail(what, "empty string parameter");
    buf.Buf t = buf.make();
    string.utf8(p, &mut t);
    str<'static> path = buf.view(&t);
    u64 u = 0;
    if (b != 0 && path[0] != u8('/')) {
        buf.Buf e = buf.make();
        url.put_path(&mut e, path);
        bool d = dir == 1 || (dir < 0 && path[path.len - 1] == u8('/'));
        if (d && base.load8(e.p + u64(e.len - 1)) != u8('/')) buf.byte(&mut e, u8('/'));
        u = url.from_text(buf.view(&e), b);
        buf.release(&mut e);
    } else {
        u = url.file_url(path, dir);
    }
    buf.release(&mut t);
    return u;
}
extern "C" u64 quasar_NSURL_fileURLWithPath(u64 c, u64 cmd, u64 p) {
    return fbase.ar(file_with(p, -1, 0, "+[NSURL fileURLWithPath:]"));
}
extern "C" u64 quasar_NSURL_fileURLWithPathDir(u64 c, u64 cmd, u64 p, u8 d) {
    return fbase.ar(file_with(p, d != 0 ? 1 : 0, 0, "+[NSURL fileURLWithPath:isDirectory:]"));
}
extern "C" u64 quasar_NSURL_fileURLWithPathRelative(u64 c, u64 cmd, u64 p, u64 b) {
    return fbase.ar(file_with(p, -1, b, "+[NSURL fileURLWithPath:relativeToURL:]"));
}
extern "C" u64 quasar_NSURL_initFileURLWithPath(u64 o, u64 cmd, u64 p) {
    fbase.drop(o);
    return file_with(p, -1, 0, "-[NSURL initFileURLWithPath:]");
}
extern "C" u64 quasar_NSURL_initFileURLWithPathDir(u64 o, u64 cmd, u64 p, u8 d) {
    fbase.drop(o);
    return file_with(p, d != 0 ? 1 : 0, 0, "-[NSURL initFileURLWithPath:isDirectory:]");
}
// The components joined with "/" (a leading "/" component stays one).
extern "C" u64 quasar_NSURL_fileURLWithPathComponents(u64 c, u64 cmd, u64 parts) {
    if (parts == 0 || !array.is_array(parts)) fail("+[NSURL fileURLWithPathComponents:]", "the argument is not an array");
    if (array.count(parts) == 0) return 0;
    u64 m = string.empty_mutable();
    for (i64 i = 0; i < array.count(parts); i++) {
        u64 s = array.value(parts, i);
        need_string(s, "+[NSURL fileURLWithPathComponents:]");
        i64 n = string.length(m);
        if (i > 0 && (n == 0 || string.at(m, n - 1) != u16('/'))) string.append_str(m, "/");
        string.append(m, s);
    }
    u64 u = file_with(m, -1, 0, "+[NSURL fileURLWithPathComponents:]");
    object.release(m);
    return fbase.ar(u);
}
extern "C" u64 quasar_NSURL_fileURLWithFileSystemRepresentation(u64 c, u64 cmd, u64 p, u8 d, u64 b) {
    if (p == 0) fail("+[NSURL fileURLWithFileSystemRepresentation:isDirectory:relativeToURL:]", "NULL path");
    usize n = 0;
    while (base.load8(p + u64(n)) != 0) n++;
    buf.Buf t = buf.make();
    buf.bytes(&mut t, p, n);
    u64 u = url.file_url(buf.view(&t), d != 0 ? 1 : 0);
    buf.release(&mut t);
    return u == 0 ? 0 : fbase.ar(u);
}

u64 ar_or_nil(u64 s) { return s == 0 ? 0 : fbase.ar(s); }
u64 abs_text(u64 u) {
    buf.Buf b = buf.make();
    url.absolute_into(u, &mut b);
    u64 s = b.len == 0 ? string.from_str("") : string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return s;
}
extern "C" u64 quasar_NSURL_absoluteString(u64 u, u64 cmd) { return fbase.ar(abs_text(u)); }
extern "C" u64 quasar_NSURL_absoluteURL(u64 u, u64 cmd) { return fbase.ar(url.absolute(u)); }
extern "C" u64 quasar_NSURL_relativeString(u64 u, u64 cmd) { return url.text_of(u); }
extern "C" u64 quasar_NSURL_baseURL(u64 u, u64 cmd) { return url.base_of(u); }
extern "C" u64 quasar_NSURL_scheme(u64 u, u64 cmd) { return ar_or_nil(url.scheme(u)); }
extern "C" u64 quasar_NSURL_host(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_HOST, true)); }
extern "C" u64 quasar_NSURL_user(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_USER, true)); }
extern "C" u64 quasar_NSURL_password(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_PASSWORD, true)); }
extern "C" u64 quasar_NSURL_path(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_PATH, true)); }
extern "C" u64 quasar_NSURL_relativePath(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_PATH, false)); }
extern "C" u64 quasar_NSURL_query(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_QUERY, true)); }
extern "C" u64 quasar_NSURL_fragment(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_FRAGMENT, true)); }
extern "C" u64 quasar_NSURL_resourceSpecifier(u64 u, u64 cmd) { return ar_or_nil(url.part(u, url.P_RESOURCE, false)); }
extern "C" u64 quasar_NSURL_port(u64 u, u64 cmd) {
    i64 p = url.port(u);
    return p < 0 ? 0 : fbase.ar(number.make_int(p));
}
extern "C" u8 quasar_NSURL_isFileURL(u64 u, u64 cmd) { return url.is_file(u) ? 1 : 0; }
extern "C" u8 quasar_NSURL_hasDirectoryPath(u64 u, u64 cmd) { return url.has_directory_path(u) ? 1 : 0; }
extern "C" u64 quasar_NSURL_lastPathComponent(u64 u, u64 cmd) { return ar_or_nil(url.last_component(u)); }
extern "C" u64 quasar_NSURL_pathExtension(u64 u, u64 cmd) {
    u64 e = url.extension(u);
    return fbase.ar(e != 0 ? e : string.from_str(""));
}
// "/" first for an absolute path, then each non-empty segment.
extern "C" u64 quasar_NSURL_pathComponents(u64 u, u64 cmd) {
    u64 p = url.part(u, url.P_PATH, true);
    if (p == 0) return 0;
    u64 a = array.make(object.array_callbacks(), false);
    i64 n = string.length(p);
    i64 i = 0;
    if (n > 0 && string.at(p, 0) == u16('/')) {
        u64 s = string.from_str("/");
        array.append(a, s);
        object.release(s);
    }
    while (i < n) {
        while (i < n && string.at(p, i) == u16('/')) i++;
        i64 j = i;
        while (j < n && string.at(p, j) != u16('/')) j++;
        if (j > i) {
            u64 s = string.quasar_CFStringCreateWithSubstring(0, p, string.Range{.loc = i, .len = j - i});
            array.append(a, s);
            object.release(s);
        }
        i = j;
    }
    object.release(p);
    return fbase.ar(a);
}
u64 appended(u64 u, u64 comp, i32 dir, str what) {
    need_string(comp, what);
    u64 r = url.edited(u, url.E_APPEND, comp, dir == 1);
    if (r != 0 && dir < 0 && url.is_file(r) && !url.has_directory_path(r)) {
        buf.Buf p = buf.make();
        bool is_dir = url.file_path_into(r, &mut p) && url.host_is_directory(buf.view(&p));
        buf.release(&mut p);
        if (is_dir) {
            object.release(r);
            r = url.edited(u, url.E_APPEND, comp, true);
        }
    }
    return r;
}
extern "C" u64 quasar_NSURL_appendingComponent(u64 u, u64 cmd, u64 c) {
    return ar_or_nil(appended(u, c, -1, "-[NSURL URLByAppendingPathComponent:]"));
}
extern "C" u64 quasar_NSURL_appendingComponentDir(u64 u, u64 cmd, u64 c, u8 d) {
    return ar_or_nil(appended(u, c, d != 0 ? 1 : 0, "-[NSURL URLByAppendingPathComponent:isDirectory:]"));
}
extern "C" u64 quasar_NSURL_deletingLastComponent(u64 u, u64 cmd) { return ar_or_nil(url.edited(u, url.E_DELETE_LAST, 0, false)); }
extern "C" u64 quasar_NSURL_appendingExtension(u64 u, u64 cmd, u64 e) {
    need_string(e, "-[NSURL URLByAppendingPathExtension:]");
    return ar_or_nil(url.edited(u, url.E_APPEND_EXT, e, false));
}
extern "C" u64 quasar_NSURL_deletingExtension(u64 u, u64 cmd) { return ar_or_nil(url.edited(u, url.E_DELETE_EXT, 0, false)); }
extern "C" u64 quasar_NSURL_standardized(u64 u, u64 cmd) { return ar_or_nil(url.edited(u, url.E_STANDARDIZE, 0, false)); }
// The path as bytes, valid while the autorelease pool lasts; NULL for a
// URL that is not a file URL.
extern "C" u64 quasar_NSURL_fileSystemRepresentation(u64 u, u64 cmd) {
    buf.Buf b = buf.make();
    u64 r = 0;
    if (url.file_path_into(u, &mut b)) {
        buf.byte(&mut b, 0);
        u64 d = cfdata.quasar_CFDataCreate(0, b.p, i64(b.len));
        fbase.ar(d);
        r = cfdata.quasar_CFDataGetBytePtr(d);
    }
    buf.release(&mut b);
    return r;
}
extern "C" u8 quasar_NSURL_getFileSystemRepresentation(u64 u, u64 cmd, u64 out, u64 max) {
    return url.quasar_CFURLGetFileSystemRepresentation(u, true, out, i64(max)) ? 1 : 0;
}
extern "C" u64 quasar_NSURL_copy(u64 u, u64 cmd) { return fbase.retain(u); }
extern "C" u64 quasar_NSURL_copyWithZone(u64 u, u64 cmd, u64 z) { return fbase.retain(u); }

// ---- NSURLQueryItem ------------------------------------------------------------------------------

constexpr u32 QI_SIZE = 24;   // isa, +8 name, +16 value (or 0)
bool is_item(u64 o) { return o != 0 && base.type_of(o) == 0 && fbase.kind_of(o, fbase.cls(fbase.NSURLQUERYITEM)); }
u64 qi_fill(u64 o, u64 name, u64 value, str what) {
    need_string(name, what);
    if (value != 0 && !string.is_string(value)) fail(what, "the value is not a string");
    classes.wr(o + 8, string.quasar_CFStringCreateCopy(0, name));
    classes.wr(o + 16, value == 0 ? 0 : string.quasar_CFStringCreateCopy(0, value));
    return o;
}
u64 qi_new(u64 name, u64 value, str what) { return qi_fill(nsobject.create(fbase.cls(fbase.NSURLQUERYITEM), 0), name, value, what); }
extern "C" u64 quasar_NSURLQueryItem_item(u64 c, u64 cmd, u64 n, u64 v) {
    return fbase.ar(qi_new(n, v, "+[NSURLQueryItem queryItemWithName:value:]"));
}
extern "C" u64 quasar_NSURLQueryItem_init(u64 o, u64 cmd, u64 n, u64 v) {
    return qi_fill(o, n, v, "-[NSURLQueryItem initWithName:value:]");
}
extern "C" void quasar_NSURLQueryItem_dealloc(u64 o, u64 cmd) {
    if (classes.rd(o + 8) != 0) object.release(classes.rd(o + 8));
    if (classes.rd(o + 16) != 0) object.release(classes.rd(o + 16));
    nsobject.dispose(o);
}
extern "C" u64 quasar_NSURLQueryItem_name(u64 o, u64 cmd) { return classes.rd(o + 8); }
extern "C" u64 quasar_NSURLQueryItem_value(u64 o, u64 cmd) { return classes.rd(o + 16); }
bool same_or_nil(u64 a, u64 b) { return (a == 0 && b == 0) || (a != 0 && b != 0 && object.equal(a, b)); }
extern "C" u8 quasar_NSURLQueryItem_isEqual(u64 o, u64 cmd, u64 x) {
    return is_item(x) && same_or_nil(classes.rd(o + 8), classes.rd(x + 8)) && same_or_nil(classes.rd(o + 16), classes.rd(x + 16)) ? 1 : 0;
}
extern "C" u64 quasar_NSURLQueryItem_hash(u64 o, u64 cmd) { return string.hash(classes.rd(o + 8)); }
extern "C" u64 quasar_NSURLQueryItem_copy(u64 o, u64 cmd) { return fbase.retain(o); }
extern "C" u64 quasar_NSURLQueryItem_copyWithZone(u64 o, u64 cmd, u64 z) { return fbase.retain(o); }
// "name=value" ("name" when there is no value).
extern "C" u64 quasar_NSURLQueryItem_description(u64 o, u64 cmd) {
    u64 m = string.empty_mutable();
    string.append(m, classes.rd(o + 8));
    if (classes.rd(o + 16) != 0) {
        string.append_str(m, "=");
        string.append(m, classes.rd(o + 16));
    }
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return fbase.ar(r);
}

// ---- NSURLComponents ---------------------------------------------------------------------------

// isa; +8 scheme, +16 user, +24 password, +32 host, +40 port (an NSNumber),
// +48 path (never 0), +56 query, +64 fragment: CFStrings, percent-encoded.
constexpr u32 UC_SIZE = 72;
constexpr u64 F_SCHEME = 8;
constexpr u64 F_USER = 16;
constexpr u64 F_PASSWORD = 24;
constexpr u64 F_HOST = 32;
constexpr u64 F_PORT = 40;
constexpr u64 F_PATH = 48;
constexpr u64 F_QUERY = 56;
constexpr u64 F_FRAGMENT = 64;

void set_field(u64 o, u64 f, u64 v) {   // v is +1 or 0
    u64 old = classes.rd(o + f);
    classes.wr(o + f, v);
    if (old != 0) object.release(old);
}
u64 uc_empty(u64 o) {
    for (u64 f = 8; f < u64(UC_SIZE); f = f + 8) classes.wr(o + f, 0);
    classes.wr(o + F_PATH, string.from_str(""));
    return o;
}
// Fills o from URI reference text t; false when t is not one.
bool uc_parse(u64 o, str<'static> t) {
    if (url.parse(t) is some(p)) {
        if (p.scheme_a >= 0) set_field(o, F_SCHEME, url.raw(t, p.scheme_a, p.scheme_b));
        if (p.user_a >= 0) set_field(o, F_USER, url.raw(t, p.user_a, p.user_b));
        if (p.pass_a >= 0) set_field(o, F_PASSWORD, url.raw(t, p.pass_a, p.pass_b));
        if (p.host_a >= 0) set_field(o, F_HOST, url.raw(t, p.host_a, p.host_b));
        if (p.port_a >= 0 && p.port_b > p.port_a) {
            i64 v = 0;
            for (i64 k = p.port_a; k < p.port_b && v < 0x7fffffff; k++) v = v * 10 + i64(t[usize(k)] - u8('0'));
            set_field(o, F_PORT, number.make_int(v));
        }
        set_field(o, F_PATH, url.raw(t, p.path_a, p.path_b));
        if (p.query_a >= 0) set_field(o, F_QUERY, url.raw(t, p.query_a, p.query_b));
        if (p.frag_a >= 0) set_field(o, F_FRAGMENT, url.raw(t, p.frag_a, p.frag_b));
        return true;
    }
    return false;
}
u64 uc_from_string(u64 o, u64 s, str what) {
    need_string(s, what);
    uc_empty(o);
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    bool ok = b.len == usize(string.length(s)) && uc_parse(o, buf.view(&b));
    buf.release(&mut b);
    if (!ok) {
        fbase.release(o);
        return 0;
    }
    return o;
}
u64 uc_from_url(u64 o, u64 u, u8 resolve, str what) {
    if (u == 0 || !url.is_url(u)) fail(what, "the argument is not an NSURL");
    uc_empty(o);
    buf.Buf b = buf.make();
    if (resolve != 0) {
        url.absolute_into(u, &mut b);
    } else {
        url.text_into(u, &mut b);
    }
    bool ok = uc_parse(o, buf.view(&b));
    buf.release(&mut b);
    if (!ok) {
        fbase.release(o);
        return 0;
    }
    return o;
}
u64 uc_new() { return nsobject.create(fbase.cls(fbase.NSURLCOMPONENTS), 0); }
extern "C" u64 quasar_NSURLComponents_init(u64 o, u64 cmd) { return uc_empty(o); }
extern "C" u64 quasar_NSURLComponents_initWithString(u64 o, u64 cmd, u64 s) {
    return uc_from_string(o, s, "-[NSURLComponents initWithString:]");
}
extern "C" u64 quasar_NSURLComponents_withString(u64 c, u64 cmd, u64 s) {
    return ar_or_nil(uc_from_string(uc_new(), s, "+[NSURLComponents componentsWithString:]"));
}
extern "C" u64 quasar_NSURLComponents_initWithURL(u64 o, u64 cmd, u64 u, u8 r) {
    return uc_from_url(o, u, r, "-[NSURLComponents initWithURL:resolvingAgainstBaseURL:]");
}
extern "C" u64 quasar_NSURLComponents_withURL(u64 c, u64 cmd, u64 u, u8 r) {
    return ar_or_nil(uc_from_url(uc_new(), u, r, "+[NSURLComponents componentsWithURL:resolvingAgainstBaseURL:]"));
}
extern "C" void quasar_NSURLComponents_dealloc(u64 o, u64 cmd) {
    for (u64 f = 8; f < u64(UC_SIZE); f = f + 8) {
        if (classes.rd(o + f) != 0) object.release(classes.rd(o + f));
    }
    nsobject.dispose(o);
}

// The recomposed string (+1), or 0 when the parts cannot form a URL.
u64 uc_string(u64 o) {
    u64 host = classes.rd(o + F_HOST);
    u64 user = classes.rd(o + F_USER);
    u64 pass = classes.rd(o + F_PASSWORD);
    u64 port = classes.rd(o + F_PORT);
    u64 path = classes.rd(o + F_PATH);
    bool authority = host != 0 || user != 0 || pass != 0 || port != 0;
    i64 pn = string.length(path);
    if (authority && pn > 0 && string.at(path, 0) != u16('/')) return 0;
    if (!authority && pn > 1 && string.at(path, 0) == u16('/') && string.at(path, 1) == u16('/')) return 0;
    u64 m = string.empty_mutable();
    if (classes.rd(o + F_SCHEME) != 0) {
        string.append(m, classes.rd(o + F_SCHEME));
        string.append_str(m, ":");
    } else if (!authority) {
        for (i64 k = 0; k < pn && string.at(path, k) != u16('/'); k++) {
            if (string.at(path, k) == u16(':')) {
                object.release(m);
                return 0;
            }
        }
    }
    if (authority) {
        string.append_str(m, "//");
        if (user != 0 || pass != 0) {
            if (user != 0) string.append(m, user);
            if (pass != 0) {
                string.append_str(m, ":");
                string.append(m, pass);
            }
            string.append_str(m, "@");
        }
        if (host != 0) string.append(m, host);
        if (port != 0) {
            string.append_str(m, ":");
            buf.Buf b = buf.make();
            buf.signed(&mut b, number.int_value(port));
            string.append_str(m, buf.view(&b));
            buf.release(&mut b);
        }
    }
    string.append(m, path);
    if (classes.rd(o + F_QUERY) != 0) {
        string.append_str(m, "?");
        string.append(m, classes.rd(o + F_QUERY));
    }
    if (classes.rd(o + F_FRAGMENT) != 0) {
        string.append_str(m, "#");
        string.append(m, classes.rd(o + F_FRAGMENT));
    }
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return r;
}
extern "C" u64 quasar_NSURLComponents_string(u64 o, u64 cmd) { return ar_or_nil(uc_string(o)); }
u64 uc_url(u64 o, u64 b) {
    u64 s = uc_string(o);
    if (s == 0) return 0;
    u64 u = url.quasar_CFURLCreateWithString(0, s, b);
    object.release(s);
    return u;
}
extern "C" u64 quasar_NSURLComponents_URL(u64 o, u64 cmd) { return ar_or_nil(uc_url(o, 0)); }
extern "C" u64 quasar_NSURLComponents_URLRelative(u64 o, u64 cmd, u64 b) {
    need_url(b, "-[NSURLComponents URLRelativeToURL:]");
    return ar_or_nil(uc_url(o, b));
}

// Which character set encodes each field.
u32 set_of(u64 f) {
    if (f == F_USER) return url.SET_USER;
    if (f == F_PASSWORD) return url.SET_PASSWORD;
    if (f == F_HOST) return url.SET_HOST;
    if (f == F_PATH) return url.SET_PATH;
    if (f == F_QUERY) return url.SET_QUERY;
    return url.SET_FRAGMENT;
}
// The decoded field (autoreleased), or nil.
u64 decoded_field(u64 o, u64 f) {
    u64 v = classes.rd(o + f);
    if (v == 0) return 0;
    buf.Buf b = buf.make();
    string.utf8(v, &mut b);
    str<'static> t = buf.view(&b);
    i64 a = 0;
    i64 e = i64(t.len);
    if (f == F_HOST && e >= 2 && t[0] == u8('[') && t[usize(e - 1)] == u8(']')) {
        a = 1;
        e--;
    }
    u64 r = url.decoded(t, a, e);
    buf.release(&mut b);
    return ar_or_nil(r);
}
void set_decoded(u64 o, u64 f, u64 v, str what) {
    if (v == 0) {
        if (f == F_PATH) {
            set_field(o, f, string.from_str(""));
        } else {
            set_field(o, f, 0);
        }
        return;
    }
    need_string(v, what);
    u64 e = url.encode_allowed(v, url.url_set(set_of(f)));
    if (e == 0) fail(what, "the string is not valid Unicode");
    if (f == F_HOST) {
        // An IPv6 address goes in brackets.
        bool colon = false;
        for (i64 k = 0; k < string.length(v); k++) {
            if (string.at(v, k) == u16(':')) colon = true;
        }
        if (colon && string.at(v, 0) != u16('[')) {
            u64 m = string.empty_mutable();
            string.append_str(m, "[");
            string.append(m, e);
            string.append_str(m, "]");
            object.release(e);
            e = string.quasar_CFStringCreateCopy(0, m);
            object.release(m);
        }
    }
    set_field(o, f, e);
}
// Whether encoded text v holds only what field f allows and valid escapes.
bool valid_encoded(u64 f, u64 v) {
    buf.Buf b = buf.make();
    string.utf8(v, &mut b);
    str<'static> t = buf.view(&b);
    bool ok = t.len == usize(string.length(v));
    for (usize i = 0; ok && i < t.len; i++) {
        u8 c = t[i];
        if (c == u8('%')) {
            ok = i + 2 < t.len && hexval(t[i + 1]) && hexval(t[i + 2]);
        } else if (f == F_PATH && c == u8(';')) {
            ok = true;
        } else {
            ok = url.set_allows(set_of(f), c);
        }
    }
    buf.release(&mut b);
    return ok;
}
bool hexval(u8 c) { return (c >= u8('0') && c <= u8('9')) || (c >= u8('a') && c <= u8('f')) || (c >= u8('A') && c <= u8('F')); }
void set_encoded(u64 o, u64 f, u64 v, str what) {
    if (v == 0) {
        set_field(o, f, f == F_PATH ? string.from_str("") : 0);
        return;
    }
    need_string(v, what);
    if (!valid_encoded(f, v)) fail(what, "invalid characters");
    set_field(o, f, string.quasar_CFStringCreateCopy(0, v));
}

// The selectors of the part accessors, four per part (get, set,
// percentEncoded get, percentEncoded set), filled by install().
static u64[24] PART_SELS = {};
u64 field_of_sel(u64 cmd, bool& encoded) {
    u64[6] fields = {F_USER, F_PASSWORD, F_HOST, F_PATH, F_QUERY, F_FRAGMENT};
    for (usize i = 0; i < 24; i++) {
        bool hit = false;
        unsafe { hit = PART_SELS[i] == cmd; }
        if (hit) {
            *encoded = (i % 4) >= 2;
            return fields[i / 4];
        }
    }
    *encoded = false;
    return F_FRAGMENT;
}

extern "C" u64 quasar_NSURLComponents_get(u64 o, u64 cmd) {
    bool encoded = false;
    u64 f = field_of_sel(cmd, &mut encoded);
    return encoded ? classes.rd(o + f) : decoded_field(o, f);
}
extern "C" void quasar_NSURLComponents_set(u64 o, u64 cmd, u64 v) {
    bool encoded = false;
    u64 f = field_of_sel(cmd, &mut encoded);
    if (encoded) {
        set_encoded(o, f, v, "-[NSURLComponents setPercentEncoded...:]");
    } else {
        set_decoded(o, f, v, "-[NSURLComponents set...:]");
    }
}
extern "C" u64 quasar_NSURLComponents_scheme(u64 o, u64 cmd) { return classes.rd(o + F_SCHEME); }
extern "C" void quasar_NSURLComponents_setScheme(u64 o, u64 cmd, u64 v) {
    if (v == 0) {
        set_field(o, F_SCHEME, 0);
        return;
    }
    need_string(v, "-[NSURLComponents setScheme:]");
    buf.Buf b = buf.make();
    string.utf8(v, &mut b);
    str<'static> t = buf.view(&b);
    bool ok = t.len > 0 && t.len == usize(string.length(v));
    for (usize i = 0; ok && i < t.len; i++) {
        u8 c = t[i];
        bool letter = (c >= u8('a') && c <= u8('z')) || (c >= u8('A') && c <= u8('Z'));
        ok = letter || (i > 0 && ((c >= u8('0') && c <= u8('9')) || c == u8('+') || c == u8('-') || c == u8('.')));
    }
    buf.release(&mut b);
    if (!ok) fail("-[NSURLComponents setScheme:]", "invalid characters in scheme");
    set_field(o, F_SCHEME, string.quasar_CFStringCreateCopy(0, v));
}
extern "C" u64 quasar_NSURLComponents_port(u64 o, u64 cmd) { return classes.rd(o + F_PORT); }
extern "C" void quasar_NSURLComponents_setPort(u64 o, u64 cmd, u64 v) {
    if (v == 0) {
        set_field(o, F_PORT, 0);
        return;
    }
    if (base.type_of(v) != base.TYPE_NUMBER) fail("-[NSURLComponents setPort:]", "the port is not a number");
    if (number.int_value(v) < 0) fail("-[NSURLComponents setPort:]", "negative port number");
    set_field(o, F_PORT, number.make_int(number.int_value(v)));
}

// Query items from the encoded query (nil when there is none).
extern "C" u64 quasar_NSURLComponents_queryItems(u64 o, u64 cmd) {
    u64 q = classes.rd(o + F_QUERY);
    if (q == 0) return 0;
    u64 a = array.make(object.array_callbacks(), false);
    buf.Buf b = buf.make();
    string.utf8(q, &mut b);
    str<'static> t = buf.view(&b);
    i64 n = i64(t.len);
    i64 i = 0;
    while (n > 0 && i <= n) {
        i64 j = i;
        while (j < n && t[usize(j)] != u8('&')) j++;
        i64 eq = j;
        for (i64 k = i; k < j; k++) {
            if (t[usize(k)] == u8('=')) {
                eq = k;
                break;
            }
        }
        u64 name = url.decoded(t, i, eq);
        if (name == 0) name = url.raw(t, i, eq);
        u64 value = 0;
        if (eq < j) {
            value = url.decoded(t, eq + 1, j);
            if (value == 0) value = url.raw(t, eq + 1, j);
        }
        u64 item = qi_new(name, value, "-[NSURLComponents queryItems]");
        array.append(a, item);
        fbase.release(item);
        object.release(name);
        if (value != 0) object.release(value);
        i = j + 1;
    }
    buf.release(&mut b);
    return fbase.ar(a);
}
// s encoded for a query item: the query set without '&' (and '=' in names).
u64 encode_item(u64 s, bool name) {
    u64 set = charset.copy(url.url_set(url.SET_QUERY), true);
    charset.remove_range(set, u32('&'), u32('&') + 1);
    if (name) charset.remove_range(set, u32('='), u32('=') + 1);
    charset.remove_range(set, u32('#'), u32('#') + 1);
    u64 r = url.encode_allowed(s, set);
    object.release(set);
    return r;
}
extern "C" void quasar_NSURLComponents_setQueryItems(u64 o, u64 cmd, u64 items) {
    if (items == 0) {
        set_field(o, F_QUERY, 0);
        return;
    }
    if (!array.is_array(items)) fail("-[NSURLComponents setQueryItems:]", "the argument is not an array");
    u64 m = string.empty_mutable();
    for (i64 i = 0; i < array.count(items); i++) {
        u64 it = array.value(items, i);
        if (!is_item(it)) {
            object.release(m);
            fail("-[NSURLComponents setQueryItems:]", "an element is not an NSURLQueryItem");
        }
        if (i > 0) string.append_str(m, "&");
        u64 n = encode_item(classes.rd(it + 8), true);
        if (n != 0) {
            string.append(m, n);
            object.release(n);
        }
        if (classes.rd(it + 16) != 0) {
            string.append_str(m, "=");
            u64 v = encode_item(classes.rd(it + 16), false);
            if (v != 0) {
                string.append(m, v);
                object.release(v);
            }
        }
    }
    set_field(o, F_QUERY, string.quasar_CFStringCreateCopy(0, m));
    object.release(m);
}
extern "C" u64 quasar_NSURLComponents_copy(u64 o, u64 cmd) {
    u64 r = uc_empty(uc_new());
    for (u64 f = 8; f < u64(UC_SIZE); f = f + 8) {
        u64 v = classes.rd(o + f);
        if (v != 0) object.retain(v);
        set_field(r, f, v);
    }
    return r;
}
extern "C" u64 quasar_NSURLComponents_copyWithZone(u64 o, u64 cmd, u64 z) { return quasar_NSURLComponents_copy(o, cmd); }
extern "C" u64 quasar_NSURLComponents_description(u64 o, u64 cmd) {
    u64 s = uc_string(o);
    return fbase.ar(s != 0 ? s : string.from_str("(invalid)"));
}

// ---- NSString and NSCharacterSet -------------------------------------------------------------------

extern "C" u64 quasar_NSString_addingPercentEncoding(u64 s, u64 cmd, u64 allowed) {
    if (allowed == 0 || base.type_of(allowed) != charset.TYPE) {
        fail("-[NSString stringByAddingPercentEncodingWithAllowedCharacters:]", "the argument is not a character set");
    }
    return ar_or_nil(url.encode_allowed(s, allowed));
}
extern "C" u64 quasar_NSString_removingPercentEncoding(u64 s, u64 cmd) {
    u64 empty = string.from_str("");
    u64 r = url.unescape(s, empty);
    object.release(empty);
    return ar_or_nil(r);
}
extern "C" u64 quasar_NSCharacterSet_URLUser(u64 c, u64 cmd) { return url.url_set(url.SET_USER); }
extern "C" u64 quasar_NSCharacterSet_URLPassword(u64 c, u64 cmd) { return url.url_set(url.SET_PASSWORD); }
extern "C" u64 quasar_NSCharacterSet_URLHost(u64 c, u64 cmd) { return url.url_set(url.SET_HOST); }
extern "C" u64 quasar_NSCharacterSet_URLPath(u64 c, u64 cmd) { return url.url_set(url.SET_PATH); }
extern "C" u64 quasar_NSCharacterSet_URLQuery(u64 c, u64 cmd) { return url.url_set(url.SET_QUERY); }
extern "C" u64 quasar_NSCharacterSet_URLFragment(u64 c, u64 cmd) { return url.url_set(url.SET_FRAGMENT); }

// Called while the runtime's lock is held (install), so it interns the
// selector directly.
void record(usize i, str s) {
    u64 sel = classes.sel_intern_str(s);
    unsafe { PART_SELS[i] = sel; }
}

// ---- installation --------------------------------------------------------------------------------


// ---- resource values (REAL_APPLICATIONS.md R3) ------------------------------------------------
//
// -getResourceValue:forKey:error: for a file URL and the keys of
// libraries/cf/urlkeys.nc. The values describe the item the URL names
// itself (lstat: a symbolic link is not followed, as the separate
// NSURLIsSymbolicLinkKey implies). NSURLFileSizeKey is the length in
// bytes; NSURLFileAllocatedSizeKey and NSURLTotalFileAllocatedSizeKey are
// the blocks allocated times 512 (Linux keeps no separate metadata size,
// so the two are equal). The sizes are nil for items other than regular
// files (Quasar's choice). As Apple documents, YES with a nil value means
// the value is not available: so it is for keys Quasar does not know. An
// item that cannot be examined gives NO and a Cocoa error (260 when it
// does not exist); a URL that is not a file URL gives NO and error 262
// (NSFileReadUnsupportedSchemeError).
extern "C" u8 quasar_NSURL_getResourceValue(u64 u, u64 cmd, u64 out, u64 key, u64 err) {
    if (out != 0) classes.wr(out, 0);
    buf.Buf p = buf.make();
    if (!url.file_path_into(u, &mut p)) {
        buf.release(&mut p);
        ffile.put_error(err, ffile.E_READ_SCHEME, 0, 0);
        return 0;
    }
    buf.byte(&mut p, 0);
    ffile.Stat st = ffile.Stat{.b = {}};
    if (!ffile.host_stat(u64(p.p), false, &mut st)) {
        u64 path = string.from_ascii(p.p, p.len - 1);
        ffile.put_errno(err, path, false);
        object.release(path);
        buf.release(&mut p);
        return 0;
    }
    buf.release(&mut p);
    u32 kind = ffile.st_mode(&st) & 0xf000;
    bool regular = kind == 0x8000;
    u64 v = 0;
    if (urlkeys.which(key) is some(k)) {
        if (k == urlkeys.IS_REGULAR_FILE) v = regular ? number.true_obj() : number.false_obj();
        if (k == urlkeys.IS_DIRECTORY) v = kind == 0x4000 ? number.true_obj() : number.false_obj();
        if (regular && k == urlkeys.FILE_SIZE) v = fbase.ar(number.make_int(base.int64(ffile.st64(&st, 48))));
        if (regular && (k == urlkeys.FILE_ALLOCATED_SIZE || k == urlkeys.TOTAL_FILE_ALLOCATED_SIZE)) {
            v = fbase.ar(number.make_int(base.int64(ffile.st64(&st, 64)) * 512));
        }
    }
    if (out != 0) classes.wr(out, v);
    return 1;
}

public void install() {
    u64 root = nsobject.class_object();
    u64 nu = fbase.define("NSURL", root, 0, 8);
    u64 cu = fbase.define("__NSCFURL", nu, base.class_word(url.TYPE), 8);
    fbase.set_cls(fbase.NSURL, nu);
    fbase.set_cls(fbase.NSCFURL, cu);
    fbase.bridged(cu);
    fbase.cm(nu, "URLWithString:", "@24@0:8@16", base.fn_addr(quasar_NSURL_URLWithString));
    fbase.cm(nu, "URLWithString:relativeToURL:", "@32@0:8@16@24", base.fn_addr(quasar_NSURL_URLWithStringRelative));
    fbase.cm(nu, "fileURLWithPath:", "@24@0:8@16", base.fn_addr(quasar_NSURL_fileURLWithPath));
    fbase.cm(nu, "fileURLWithPath:isDirectory:", "@28@0:8@16c24", base.fn_addr(quasar_NSURL_fileURLWithPathDir));
    fbase.cm(nu, "fileURLWithPath:relativeToURL:", "@32@0:8@16@24", base.fn_addr(quasar_NSURL_fileURLWithPathRelative));
    fbase.cm(nu, "fileURLWithPathComponents:", "@24@0:8@16", base.fn_addr(quasar_NSURL_fileURLWithPathComponents));
    fbase.cm(nu, "fileURLWithFileSystemRepresentation:isDirectory:relativeToURL:", "@36@0:8r*16c24@28",
             base.fn_addr(quasar_NSURL_fileURLWithFileSystemRepresentation));
    fbase.im(nu, "initWithString:", "@24@0:8@16", base.fn_addr(quasar_NSURL_initWithString));
    fbase.im(nu, "initWithString:relativeToURL:", "@32@0:8@16@24", base.fn_addr(quasar_NSURL_initWithStringRelative));
    fbase.im(nu, "initFileURLWithPath:", "@24@0:8@16", base.fn_addr(quasar_NSURL_initFileURLWithPath));
    fbase.im(nu, "initFileURLWithPath:isDirectory:", "@28@0:8@16c24", base.fn_addr(quasar_NSURL_initFileURLWithPathDir));
    fbase.im(nu, "absoluteString", "@16@0:8", base.fn_addr(quasar_NSURL_absoluteString));
    fbase.im(nu, "getResourceValue:forKey:error:", "c40@0:8^@16@24^@32", base.fn_addr(quasar_NSURL_getResourceValue));
    fbase.im(nu, "absoluteURL", "@16@0:8", base.fn_addr(quasar_NSURL_absoluteURL));
    fbase.im(nu, "relativeString", "@16@0:8", base.fn_addr(quasar_NSURL_relativeString));
    fbase.im(nu, "baseURL", "@16@0:8", base.fn_addr(quasar_NSURL_baseURL));
    fbase.im(nu, "scheme", "@16@0:8", base.fn_addr(quasar_NSURL_scheme));
    fbase.im(nu, "host", "@16@0:8", base.fn_addr(quasar_NSURL_host));
    fbase.im(nu, "port", "@16@0:8", base.fn_addr(quasar_NSURL_port));
    fbase.im(nu, "user", "@16@0:8", base.fn_addr(quasar_NSURL_user));
    fbase.im(nu, "password", "@16@0:8", base.fn_addr(quasar_NSURL_password));
    fbase.im(nu, "path", "@16@0:8", base.fn_addr(quasar_NSURL_path));
    fbase.im(nu, "relativePath", "@16@0:8", base.fn_addr(quasar_NSURL_relativePath));
    fbase.im(nu, "query", "@16@0:8", base.fn_addr(quasar_NSURL_query));
    fbase.im(nu, "fragment", "@16@0:8", base.fn_addr(quasar_NSURL_fragment));
    fbase.im(nu, "resourceSpecifier", "@16@0:8", base.fn_addr(quasar_NSURL_resourceSpecifier));
    fbase.im(nu, "isFileURL", "c16@0:8", base.fn_addr(quasar_NSURL_isFileURL));
    fbase.im(nu, "hasDirectoryPath", "c16@0:8", base.fn_addr(quasar_NSURL_hasDirectoryPath));
    fbase.im(nu, "pathComponents", "@16@0:8", base.fn_addr(quasar_NSURL_pathComponents));
    fbase.im(nu, "lastPathComponent", "@16@0:8", base.fn_addr(quasar_NSURL_lastPathComponent));
    fbase.im(nu, "pathExtension", "@16@0:8", base.fn_addr(quasar_NSURL_pathExtension));
    fbase.im(nu, "URLByAppendingPathComponent:", "@24@0:8@16", base.fn_addr(quasar_NSURL_appendingComponent));
    fbase.im(nu, "URLByAppendingPathComponent:isDirectory:", "@28@0:8@16c24", base.fn_addr(quasar_NSURL_appendingComponentDir));
    fbase.im(nu, "URLByDeletingLastPathComponent", "@16@0:8", base.fn_addr(quasar_NSURL_deletingLastComponent));
    fbase.im(nu, "URLByAppendingPathExtension:", "@24@0:8@16", base.fn_addr(quasar_NSURL_appendingExtension));
    fbase.im(nu, "URLByDeletingPathExtension", "@16@0:8", base.fn_addr(quasar_NSURL_deletingExtension));
    fbase.im(nu, "standardizedURL", "@16@0:8", base.fn_addr(quasar_NSURL_standardized));
    fbase.im(nu, "URLByStandardizingPath", "@16@0:8", base.fn_addr(quasar_NSURL_standardized));
    fbase.im(nu, "fileSystemRepresentation", "r*16@0:8", base.fn_addr(quasar_NSURL_fileSystemRepresentation));
    fbase.im(nu, "getFileSystemRepresentation:maxLength:", "c32@0:8*16Q24", base.fn_addr(quasar_NSURL_getFileSystemRepresentation));
    fbase.im(nu, "copy", "@16@0:8", base.fn_addr(quasar_NSURL_copy));
    fbase.im(nu, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSURL_copyWithZone));

    u64 qi = fbase.define("NSURLQueryItem", root, 0, QI_SIZE);
    fbase.set_cls(fbase.NSURLQUERYITEM, qi);
    fbase.cm(qi, "queryItemWithName:value:", "@32@0:8@16@24", base.fn_addr(quasar_NSURLQueryItem_item));
    fbase.im(qi, "initWithName:value:", "@32@0:8@16@24", base.fn_addr(quasar_NSURLQueryItem_init));
    fbase.im(qi, "dealloc", "v16@0:8", base.fn_addr(quasar_NSURLQueryItem_dealloc));
    fbase.im(qi, "name", "@16@0:8", base.fn_addr(quasar_NSURLQueryItem_name));
    fbase.im(qi, "value", "@16@0:8", base.fn_addr(quasar_NSURLQueryItem_value));
    fbase.im(qi, "isEqual:", "c24@0:8@16", base.fn_addr(quasar_NSURLQueryItem_isEqual));
    fbase.im(qi, "hash", "Q16@0:8", base.fn_addr(quasar_NSURLQueryItem_hash));
    fbase.im(qi, "description", "@16@0:8", base.fn_addr(quasar_NSURLQueryItem_description));
    fbase.im(qi, "copy", "@16@0:8", base.fn_addr(quasar_NSURLQueryItem_copy));
    fbase.im(qi, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSURLQueryItem_copyWithZone));

    u64 uc = fbase.define("NSURLComponents", root, 0, UC_SIZE);
    fbase.set_cls(fbase.NSURLCOMPONENTS, uc);
    fbase.cm(uc, "componentsWithString:", "@24@0:8@16", base.fn_addr(quasar_NSURLComponents_withString));
    fbase.cm(uc, "componentsWithURL:resolvingAgainstBaseURL:", "@28@0:8@16c24", base.fn_addr(quasar_NSURLComponents_withURL));
    fbase.im(uc, "init", "@16@0:8", base.fn_addr(quasar_NSURLComponents_init));
    fbase.im(uc, "initWithString:", "@24@0:8@16", base.fn_addr(quasar_NSURLComponents_initWithString));
    fbase.im(uc, "initWithURL:resolvingAgainstBaseURL:", "@28@0:8@16c24", base.fn_addr(quasar_NSURLComponents_initWithURL));
    fbase.im(uc, "dealloc", "v16@0:8", base.fn_addr(quasar_NSURLComponents_dealloc));
    fbase.im(uc, "string", "@16@0:8", base.fn_addr(quasar_NSURLComponents_string));
    fbase.im(uc, "URL", "@16@0:8", base.fn_addr(quasar_NSURLComponents_URL));
    fbase.im(uc, "URLRelativeToURL:", "@24@0:8@16", base.fn_addr(quasar_NSURLComponents_URLRelative));
    fbase.im(uc, "scheme", "@16@0:8", base.fn_addr(quasar_NSURLComponents_scheme));
    fbase.im(uc, "setScheme:", "v24@0:8@16", base.fn_addr(quasar_NSURLComponents_setScheme));
    fbase.im(uc, "port", "@16@0:8", base.fn_addr(quasar_NSURLComponents_port));
    fbase.im(uc, "setPort:", "v24@0:8@16", base.fn_addr(quasar_NSURLComponents_setPort));
    fbase.im(uc, "queryItems", "@16@0:8", base.fn_addr(quasar_NSURLComponents_queryItems));
    fbase.im(uc, "setQueryItems:", "v24@0:8@16", base.fn_addr(quasar_NSURLComponents_setQueryItems));
    fbase.im(uc, "copy", "@16@0:8", base.fn_addr(quasar_NSURLComponents_copy));
    fbase.im(uc, "copyWithZone:", "@24@0:8^v16", base.fn_addr(quasar_NSURLComponents_copyWithZone));
    fbase.im(uc, "description", "@16@0:8", base.fn_addr(quasar_NSURLComponents_description));
    str<'static>[6] parts = {"User", "Password", "Host", "Path", "Query", "Fragment"};
    str<'static>[6] lower = {"user", "password", "host", "path", "query", "fragment"};
    for (usize i = 0; i < 6; i++) {
        buf.Buf b = buf.make();
        buf.text(&mut b, lower[i]);
        fbase.im(uc, buf.view(&b), "@16@0:8", base.fn_addr(quasar_NSURLComponents_get));
        record(i * 4, buf.view(&b));
        b.len = 0;
        buf.text(&mut b, "set");
        buf.text(&mut b, parts[i]);
        buf.text(&mut b, ":");
        fbase.im(uc, buf.view(&b), "v24@0:8@16", base.fn_addr(quasar_NSURLComponents_set));
        record(i * 4 + 1, buf.view(&b));
        b.len = 0;
        buf.text(&mut b, "percentEncoded");
        buf.text(&mut b, parts[i]);
        fbase.im(uc, buf.view(&b), "@16@0:8", base.fn_addr(quasar_NSURLComponents_get));
        record(i * 4 + 2, buf.view(&b));
        b.len = 0;
        buf.text(&mut b, "setPercentEncoded");
        buf.text(&mut b, parts[i]);
        buf.text(&mut b, ":");
        fbase.im(uc, buf.view(&b), "v24@0:8@16", base.fn_addr(quasar_NSURLComponents_set));
        record(i * 4 + 3, buf.view(&b));
        buf.release(&mut b);
    }

    u64 ns = fbase.cls(fbase.NSSTRING);
    fbase.im(ns, "stringByAddingPercentEncodingWithAllowedCharacters:", "@24@0:8@16", base.fn_addr(quasar_NSString_addingPercentEncoding));
    fbase.im(ns, "stringByRemovingPercentEncoding", "@16@0:8", base.fn_addr(quasar_NSString_removingPercentEncoding));
    u64 cs = fbase.cls(fbase.NSCHARACTERSET);
    fbase.cm(cs, "URLUserAllowedCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_URLUser));
    fbase.cm(cs, "URLPasswordAllowedCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_URLPassword));
    fbase.cm(cs, "URLHostAllowedCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_URLHost));
    fbase.cm(cs, "URLPathAllowedCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_URLPath));
    fbase.cm(cs, "URLQueryAllowedCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_URLQuery));
    fbase.cm(cs, "URLFragmentAllowedCharacterSet", "@16@0:8", base.fn_addr(quasar_NSCharacterSet_URLFragment));
}
