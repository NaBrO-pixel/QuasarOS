// emulator.libraries.cf.url: CFURL (docs/FOUNDATION.md F3a), written from
// Apple's documentation of CFURL and NSURL and from RFC 3986 (URI generic
// syntax), whose algorithms (§5.2 resolution, §5.2.4 removing dot
// segments, §5.3 recomposition) are followed as written.
//
// - A URL is its string (as given, ASCII) and an optional base URL. A
//   string that is not an RFC 3986 URI reference (a character outside the
//   URI set, "%" without two hexadecimal digits, a bad scheme, a first
//   segment with ":" and no scheme, "[" or "]" outside the host) gives
//   NULL / nil. (macOS 14 percent-encodes such strings for programs built
//   with its SDK; Quasar refuses them for every SDK.)
// - The absolute URL is the string resolved against the base's absolute
//   URL by RFC 3986 §5.2.2.
// - File URLs: "file://" + the absolute path, percent-encoded outside
//   unreserved, sub-delims, ":", "@" and "/"; a directory's path ends in
//   "/". A relative file system path makes a URL relative to the current
//   directory's file URL, as CFURLCreateWithFileSystemPath documents.
//   Paths are bytes; nothing converts them to Unicode's decomposed form
//   as macOS does.
@mode(controlled) module emulator.libraries.cf.url;
import core.ffi;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.charset;
import emulator.libraries.cf.object;
import emulator.libraries.cf.string;

extern "C" {
    c_char* getcwd(c_char* buf, usize size);
    c_int stat(const c_char* path, u8* st);
}

public constexpr u64 TYPE = 31;
constexpr usize SIZE = 32;   // +16 string, +24 base URL (or 0)

public bool is_url(u64 u) { return u != 0 && base.type_of(u) == TYPE; }
public u64 text_of(u64 u) { return base.load64(u + 16); }
public u64 base_of(u64 u) { return base.load64(u + 24); }

public void check(u64 u, str what) {
    if (!is_url(u)) base.fatal_in(what, "the argument is not a CFURL");
}

// ---- characters ----------------------------------------------------------------------------

bool alpha(u8 c) { return (c >= u8('a') && c <= u8('z')) || (c >= u8('A') && c <= u8('Z')); }
bool digit(u8 c) { return c >= u8('0') && c <= u8('9'); }
i32 hexval(u8 c) {
    if (digit(c)) return i32(c - u8('0'));
    if (c >= u8('a') && c <= u8('f')) return i32(c - u8('a')) + 10;
    if (c >= u8('A') && c <= u8('F')) return i32(c - u8('A')) + 10;
    return -1;
}
public bool unreserved(u8 c) { return alpha(c) || digit(c) || c == u8('-') || c == u8('.') || c == u8('_') || c == u8('~'); }
public bool sub_delim(u8 c) {
    return c == u8('!') || c == u8('$') || c == u8('&') || c == u8('\'') || c == u8('(') || c == u8(')') || c == u8('*') ||
           c == u8('+') || c == u8(',') || c == u8(';') || c == u8('=');
}
// Characters that may appear in a URI reference outside the host.
bool uri_char(u8 c) {
    return unreserved(c) || sub_delim(c) || c == u8(':') || c == u8('@') || c == u8('/') || c == u8('?') || c == u8('#') ||
           c == u8('%');
}
static const u8[16] HEX = {'0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F'};
public void put_escape(buf.Buf& b, u8 c) {
    buf.byte(b, u8('%'));
    unsafe {
        buf.byte(b, HEX[usize(c >> 4)]);
        buf.byte(b, HEX[usize(c & 15)]);
    }
}

// ---- parsing (RFC 3986 §3, Appendix B) --------------------------------------------------------

// Byte ranges [a, b) of a URI reference's parts; a is -1 when the part is
// absent (an empty part that is present has a == b).
public struct Parts {
    public i64 scheme_a;
    public i64 scheme_b;
    public i64 auth_a;
    public i64 auth_b;
    public i64 user_a;
    public i64 user_b;
    public i64 pass_a;
    public i64 pass_b;
    public i64 host_a;
    public i64 host_b;
    public i64 port_a;
    public i64 port_b;
    public i64 path_a;
    public i64 path_b;
    public i64 query_a;
    public i64 query_b;
    public i64 frag_a;
    public i64 frag_b;
}

public Parts no_parts() {
    return Parts{.scheme_a = -1, .scheme_b = -1, .auth_a = -1, .auth_b = -1, .user_a = -1, .user_b = -1, .pass_a = -1, .pass_b = -1,
                 .host_a = -1, .host_b = -1, .port_a = -1, .port_b = -1, .path_a = 0, .path_b = 0, .query_a = -1, .query_b = -1,
                 .frag_a = -1, .frag_b = -1};
}

u8 at(str<'static> t, i64 i) { return t[usize(i)]; }

// Whether the bytes [a, b) of t are a valid scheme.
bool valid_scheme(str<'static> t, i64 a, i64 b) {
    if (b <= a || !alpha(at(t, a))) return false;
    for (i64 i = a + 1; i < b; i++) {
        u8 c = at(t, i);
        if (!alpha(c) && !digit(c) && c != u8('+') && c != u8('-') && c != u8('.')) return false;
    }
    return true;
}

// Splits URI reference t, or none when it is not one.
public optional<Parts> parse(str<'static> t) {
    i64 n = i64(t.len);
    // Characters and escapes.
    bool in_fragment = false;
    for (i64 i = 0; i < n; i++) {
        u8 c = at(t, i);
        if (c == u8('[') || c == u8(']')) continue;   // checked with the host
        if (!uri_char(c)) return none;
        if (c == u8('%')) {
            if (i + 2 >= n || hexval(at(t, i + 1)) < 0 || hexval(at(t, i + 2)) < 0) return none;
        }
        if (c == u8('#')) {
            if (in_fragment) return none;
            in_fragment = true;
        }
    }
    Parts p = no_parts();
    i64 i = 0;
    // Scheme: the text before the first ':' that comes before any '/', '?' or '#'.
    for (i64 k = 0; k < n; k++) {
        u8 c = at(t, k);
        if (c == u8('/') || c == u8('?') || c == u8('#')) break;
        if (c == u8(':')) {
            if (!valid_scheme(t, 0, k)) return none;
            p.scheme_a = 0;
            p.scheme_b = k;
            i = k + 1;
            break;
        }
    }
    // Authority.
    if (i + 1 < n && at(t, i) == u8('/') && at(t, i + 1) == u8('/')) {
        i64 a = i + 2;
        i64 e = a;
        while (e < n && at(t, e) != u8('/') && at(t, e) != u8('?') && at(t, e) != u8('#')) e++;
        p.auth_a = a;
        p.auth_b = e;
        i64 h = a;
        for (i64 k = e - 1; k >= a; k--) {
            if (at(t, k) == u8('@')) {
                p.user_a = a;
                p.user_b = k;
                for (i64 q = a; q < k; q++) {
                    if (at(t, q) == u8(':')) {
                        p.user_b = q;
                        p.pass_a = q + 1;
                        p.pass_b = k;
                        break;
                    }
                }
                h = k + 1;
                break;
            }
        }
        for (i64 k = a; k < h; k++) {
            if (at(t, k) == u8('[') || at(t, k) == u8(']')) return none;
        }
        i64 he = e;
        if (h < e && at(t, h) == u8('[')) {
            i64 close = h;
            while (close < e && at(t, close) != u8(']')) close++;
            if (close == e) return none;
            for (i64 k = h + 1; k < close; k++) {
                u8 c = at(t, k);
                if (c == u8('[')) return none;
                if (hexval(c) < 0 && c != u8(':') && c != u8('.') && !unreserved(c) && !sub_delim(c)) return none;
            }
            he = close + 1;
            if (he < e && at(t, he) != u8(':')) return none;
        } else {
            for (i64 k = h; k < e; k++) {
                if (at(t, k) == u8('[') || at(t, k) == u8(']')) return none;
            }
            for (i64 k = e - 1; k >= h; k--) {
                if (at(t, k) == u8(':')) {
                    he = k;
                    break;
                }
            }
        }
        p.host_a = h;
        p.host_b = he;
        if (he < e) {
            p.port_a = he + 1;
            p.port_b = e;
            for (i64 k = he + 1; k < e; k++) {
                if (!digit(at(t, k))) return none;
            }
        }
        i = e;
    } else {
        for (i64 k = i; k < n; k++) {
            if (at(t, k) == u8('[') || at(t, k) == u8(']')) return none;
        }
    }
    // Path, query, fragment.
    i64 e = i;
    while (e < n && at(t, e) != u8('?') && at(t, e) != u8('#')) e++;
    p.path_a = i;
    p.path_b = e;
    // (A relative path's first segment cannot contain ':': the scheme
    // search above takes any such ':' as the end of a scheme.)
    if (e < n && at(t, e) == u8('?')) {
        i64 q = e + 1;
        i64 qe = q;
        while (qe < n && at(t, qe) != u8('#')) qe++;
        p.query_a = q;
        p.query_b = qe;
        e = qe;
    }
    if (e < n && at(t, e) == u8('#')) {
        p.frag_a = e + 1;
        p.frag_b = n;
    }
    return some(p);
}

// ---- resolution (RFC 3986 §5.2) ---------------------------------------------------------------

// Appends path [a, b) of t to out with dot segments removed (§5.2.4).
public void remove_dots(str<'static> t, i64 a, i64 b, buf.Buf& out) {
    usize start = out->len;
    i64 i = a;
    while (i < b) {
        i64 rest = b - i;
        // A: "../" or "./" prefixes.
        if (rest >= 3 && at(t, i) == u8('.') && at(t, i + 1) == u8('.') && at(t, i + 2) == u8('/')) {
            i = i + 3;
        } else if (rest >= 2 && at(t, i) == u8('.') && at(t, i + 1) == u8('/')) {
            i = i + 2;
        } else if (rest >= 3 && at(t, i) == u8('/') && at(t, i + 1) == u8('.') && at(t, i + 2) == u8('/')) {
            // B: "/./" becomes "/".
            i = i + 2;
        } else if (rest == 2 && at(t, i) == u8('/') && at(t, i + 1) == u8('.')) {
            // B: a final "/." becomes "/".
            buf.byte(out, u8('/'));
            i = b;
        } else if (rest >= 4 && at(t, i) == u8('/') && at(t, i + 1) == u8('.') && at(t, i + 2) == u8('.') && at(t, i + 3) == u8('/')) {
            // C: "/../" removes the last output segment.
            pop_segment(out, start);
            i = i + 3;
        } else if (rest == 3 && at(t, i) == u8('/') && at(t, i + 1) == u8('.') && at(t, i + 2) == u8('.')) {
            pop_segment(out, start);
            buf.byte(out, u8('/'));
            i = b;
        } else if ((rest == 1 && at(t, i) == u8('.')) || (rest == 2 && at(t, i) == u8('.') && at(t, i + 1) == u8('.'))) {
            // D: a lone "." or "..".
            i = b;
        } else {
            // E: move the first segment (with its leading '/').
            if (at(t, i) == u8('/')) {
                buf.byte(out, u8('/'));
                i++;
            }
            while (i < b && at(t, i) != u8('/')) {
                buf.byte(out, at(t, i));
                i++;
            }
        }
    }
}
void pop_segment(buf.Buf& out, usize start) {
    usize k = out->len;
    while (k > start) {
        k--;
        if (base.load8(out->p + u64(k)) == u8('/')) break;
    }
    out->len = k;
}

void put_range(buf.Buf& b, str<'static> t, i64 a, i64 e) {
    for (i64 i = a; i < e; i++) buf.byte(b, at(t, i));
}

// The reference r (text rt, parts rp) resolved against base bt/bp, which
// is absolute, written to out (§5.2.2 and §5.3).
public void resolve(str<'static> rt, const Parts& rp, str<'static> bt, const Parts& bp, buf.Buf& out) {
    buf.Buf path = buf.make();
    // Which text each part comes from: 0 the reference, 1 the base.
    u32 auth_from = 0;
    u32 query_from = 0;
    bool use_scheme_of_ref = rp->scheme_a >= 0;
    if (use_scheme_of_ref) {
        remove_dots(rt, rp->path_a, rp->path_b, &mut path);
    } else {
        if (rp->auth_a >= 0) {
            remove_dots(rt, rp->path_a, rp->path_b, &mut path);
        } else {
            auth_from = 1;
            if (rp->path_b == rp->path_a) {
                put_range(&mut path, bt, bp->path_a, bp->path_b);
                if (rp->query_a < 0) query_from = 1;
            } else if (at(rt, rp->path_a) == u8('/')) {
                remove_dots(rt, rp->path_a, rp->path_b, &mut path);
            } else {
                // Merge (§5.2.3), then remove dot segments.
                buf.Buf merged = buf.make();
                if (bp->auth_a >= 0 && bp->path_b == bp->path_a) {
                    buf.byte(&mut merged, u8('/'));
                } else {
                    i64 last = -1;
                    for (i64 k = bp->path_a; k < bp->path_b; k++) {
                        if (at(bt, k) == u8('/')) last = k;
                    }
                    if (last >= 0) put_range(&mut merged, bt, bp->path_a, last + 1);
                }
                put_range(&mut merged, rt, rp->path_a, rp->path_b);
                str<'static> mt = buf.view(&merged);
                remove_dots(mt, 0, i64(mt.len), &mut path);
                buf.release(&mut merged);
            }
        }
    }
    // Recompose.
    if (use_scheme_of_ref) {
        put_range(out, rt, rp->scheme_a, rp->scheme_b);
        buf.byte(out, u8(':'));
    } else if (bp->scheme_a >= 0) {
        put_range(out, bt, bp->scheme_a, bp->scheme_b);
        buf.byte(out, u8(':'));
    }
    if (auth_from == 0 && rp->auth_a >= 0) {
        buf.text(out, "//");
        put_range(out, rt, rp->auth_a, rp->auth_b);
    } else if (auth_from == 1 && bp->auth_a >= 0) {
        buf.text(out, "//");
        put_range(out, bt, bp->auth_a, bp->auth_b);
    }
    buf.bytes(out, path.p, path.len);
    buf.release(&mut path);
    if (query_from == 0 && rp->query_a >= 0) {
        buf.byte(out, u8('?'));
        put_range(out, rt, rp->query_a, rp->query_b);
    } else if (query_from == 1 && bp->query_a >= 0) {
        buf.byte(out, u8('?'));
        put_range(out, bt, bp->query_a, bp->query_b);
    }
    if (rp->frag_a >= 0) {
        buf.byte(out, u8('#'));
        put_range(out, rt, rp->frag_a, rp->frag_b);
    }
}

// ---- percent encoding ---------------------------------------------------------------------------

// Decodes bytes [a, b) of t; a "%XX" whose byte is in keep (ASCII bytes
// listed in keep, may be empty) stays escaped. False when the result is
// not UTF-8 (out then holds nothing useful).
public void decode_into(str<'static> t, i64 a, i64 b, str keep, buf.Buf& out) {
    i64 i = a;
    while (i < b) {
        u8 c = at(t, i);
        if (c == u8('%') && i + 2 < b && hexval(at(t, i + 1)) >= 0 && hexval(at(t, i + 2)) >= 0) {
            u8 v = u8(hexval(at(t, i + 1)) * 16 + hexval(at(t, i + 2)));
            bool kept = false;
            for (usize k = 0; k < keep.len; k++) {
                if (keep[k] == v) kept = true;
            }
            if (kept) {
                put_range(out, t, i, i + 3);
            } else {
                buf.byte(out, v);
            }
            i = i + 3;
        } else {
            buf.byte(out, c);
            i++;
        }
    }
}

// A CFString (+1) of bytes [a, b) of t percent-decoded, or 0 when the
// bytes are not UTF-8 once decoded.
public u64 decoded(str<'static> t, i64 a, i64 b) {
    buf.Buf d = buf.make();
    decode_into(t, a, b, "", &mut d);
    u64 s = d.len == 0 ? string.from_str("") : string.from_bytes(d.p, d.len, string.ENC_UTF8);
    buf.release(&mut d);
    return s;
}

// A CFString (+1) of bytes [a, b) of t as they are (ASCII).
public u64 raw(str<'static> t, i64 a, i64 b) {
    if (b <= a) return string.from_str("");
    unsafe { return string.from_ascii(u64(usize(addr(t.as_ptr()))) + u64(a), usize(b - a)); }
}

// Removes the escapes of CFString s except those of characters in keep
// (a CFString; 0 means keep all). +1, or 0 for a malformed escape or a
// result that is not UTF-8.
public u64 unescape(u64 s, u64 keep) {
    if (keep == 0) return string.quasar_CFStringCreateCopy(0, s);
    buf.Buf src = buf.make();
    string.utf8(s, &mut src);
    buf.Buf out = buf.make();
    str<'static> t = buf.view(&src);
    bool ok = true;
    i64 n = i64(t.len);
    i64 i = 0;
    while (i < n) {
        u8 c = at(t, i);
        if (c != u8('%')) {
            buf.byte(&mut out, c);
            i++;
            continue;
        }
        if (i + 2 >= n || hexval(at(t, i + 1)) < 0 || hexval(at(t, i + 2)) < 0) {
            ok = false;
            break;
        }
        u8 v = u8(hexval(at(t, i + 1)) * 16 + hexval(at(t, i + 2)));
        if (v < 0x80 && keeps(keep, u16(v))) {
            put_range(&mut out, t, i, i + 3);
        } else {
            buf.byte(&mut out, v);
        }
        i = i + 3;
    }
    u64 r = 0;
    if (ok) r = out.len == 0 ? string.from_str("") : string.from_bytes(out.p, out.len, string.ENC_UTF8);
    buf.release(&mut out);
    buf.release(&mut src);
    return r;
}
bool keeps(u64 keep, u16 c) {
    for (i64 k = 0; k < string.length(keep); k++) {
        if (string.at(keep, k) == c) return true;
    }
    return false;
}

// Percent-encodes CFString s: a code point in character set allowed is
// kept, others become their UTF-8 bytes as "%XX". +1, or 0 when s has an
// unpaired surrogate.
public u64 encode_allowed(u64 s, u64 allowed) {
    buf.Buf out = buf.make();
    buf.Buf one = buf.make();
    bool ok = true;
    i64 n = string.length(s);
    i64 i = 0;
    while (i < n) {
        u32 c = u32(string.at(s, i));
        i++;
        if (c >= 0xd800 && c < 0xdc00 && i < n && string.at(s, i) >= u16(0xdc00) && string.at(s, i) < u16(0xe000)) {
            c = 0x10000 + ((c - 0xd800) << 10) + (u32(string.at(s, i)) - 0xdc00);
            i++;
        } else if (c >= 0xd800 && c < 0xe000) {
            ok = false;
            break;
        }
        one.len = 0;
        buf.scalar(&mut one, c);
        if (charset.contains(allowed, c)) {
            buf.bytes(&mut out, one.p, one.len);
        } else {
            for (usize k = 0; k < one.len; k++) put_escape(&mut out, base.load8(one.p + u64(k)));
        }
    }
    u64 r = 0;
    if (ok) r = out.len == 0 ? string.from_str("") : string.from_bytes(out.p, out.len, string.ENC_UTF8);
    buf.release(&mut one);
    buf.release(&mut out);
    return r;
}

// The URL character sets of NSCharacterSet (+URLPathAllowedCharacterSet
// and the others): which ASCII characters each leaves unescaped.
public constexpr u32 SET_USER = 0;
public constexpr u32 SET_PASSWORD = 1;
public constexpr u32 SET_HOST = 2;
public constexpr u32 SET_PATH = 3;
public constexpr u32 SET_QUERY = 4;
public constexpr u32 SET_FRAGMENT = 5;
public bool set_allows(u32 which, u8 c) {
    if (unreserved(c) || sub_delim(c)) return true;
    if (which == SET_PATH) return c == u8(':') || c == u8('@') || c == u8('/');
    if (which == SET_QUERY || which == SET_FRAGMENT) return c == u8(':') || c == u8('@') || c == u8('/') || c == u8('?');
    if (which == SET_HOST) return c == u8(':') || c == u8('[') || c == u8(']');
    return false;
}
static u64[6] SETS = {};
// The immortal character set for which.
public u64 url_set(u32 which) {
    unsafe {
        if (SETS[usize(which)] == 0) {
            u64 s = charset.make(false);
            for (u32 c = 0x21; c < 0x7f; c++) {
                bool allowed = set_allows(which, u8(c));
                // Apple's path set leaves ';' escaped.
                if (which == SET_PATH && c == u32(';')) allowed = false;
                if (allowed) charset.add_range(s, c, c + 1);
            }
            base.store32(s + 12, 0xffffffff);
            SETS[usize(which)] = s;
        }
        return SETS[usize(which)];
    }
}

// Appends path bytes p (a file system path) percent-encoded for a file URL.
public void put_path(buf.Buf& b, str<'static> p) {
    for (usize i = 0; i < p.len; i++) {
        u8 c = p[i];
        if (c < 0x80 && (unreserved(c) || sub_delim(c) || c == u8(':') || c == u8('@') || c == u8('/'))) {
            buf.byte(b, c);
        } else {
            put_escape(b, c);
        }
    }
}

// ---- the object ---------------------------------------------------------------------------------

// A URL (+1) for string s (consumed, +1) and base u (retained), with no checks.
public u64 make_owned(u64 s, u64 base_url) {
    u64 u = base.create(TYPE, SIZE, 0);
    if (u == 0) base.fatal("CFURL: out of memory");
    base.store64(u + 16, s);
    if (base_url != 0) object.retain(base_url);
    base.store64(u + 24, base_url);
    return u;
}

// A URL (+1) from text bytes t, or 0 when t is not a URI reference.
public u64 from_text(str<'static> t, u64 base_url) {
    if (parse(t).is_none()) return 0;
    u64 s = t.len == 0 ? string.from_str("") : string.from_ascii(u64(usize(addr(t.as_ptr()))), t.len);
    return make_owned(s, base_url);
}

// The URL's own string as bytes, in b.
public void text_into(u64 u, buf.Buf& b) { string.utf8(text_of(u), b); }

// The absolute string of u (resolved against its base) in b.
public void absolute_into(u64 u, buf.Buf& b) {
    u64 bu = base_of(u);
    if (bu == 0) {
        text_into(u, b);
        return;
    }
    buf.Buf rt = buf.make();
    text_into(u, &mut rt);
    buf.Buf bt = buf.make();
    absolute_into(bu, &mut bt);
    str<'static> r = buf.view(&rt);
    str<'static> bs = buf.view(&bt);
    if (parse(r) is some(rp)) {
        if (parse(bs) is some(bp)) {
            resolve(r, &rp, bs, &bp, b);
        } else {
            buf.bytes(b, rt.p, rt.len);
        }
    }
    buf.release(&mut bt);
    buf.release(&mut rt);
}

// A held text and its parts.
public struct View {
    public buf.Buf b;
    public Parts p;
}
public View view_of(u64 u, bool absolute) {
    View v = View{.b = buf.make(), .p = no_parts()};
    if (absolute) {
        absolute_into(u, &mut v.b);
    } else {
        text_into(u, &mut v.b);
    }
    if (parse(buf.view(&v.b)) is some(p)) v.p = p;
    return v;
}
public void drop_view(View& v) { buf.release(&mut v->b); }
public str<'static> text(const View& v) { return buf.view(&v->b); }

// The absolute URL (+1): u itself when it has no base.
public u64 absolute(u64 u) {
    if (base_of(u) == 0) {
        object.retain(u);
        return u;
    }
    buf.Buf b = buf.make();
    absolute_into(u, &mut b);
    u64 s = b.len == 0 ? string.from_str("") : string.from_ascii(b.p, b.len);
    buf.release(&mut b);
    return make_owned(s, 0);
}

// The scheme (+1, as written) of the absolute URL, or 0.
public u64 scheme(u64 u) {
    View v = view_of(u, true);
    u64 r = v.p.scheme_a >= 0 ? raw(text(&v), v.p.scheme_a, v.p.scheme_b) : 0;
    drop_view(&mut v);
    return r;
}

public bool is_file(u64 u) {
    u64 s = scheme(u);
    if (s == 0) return false;
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    str<'static> t = buf.view(&b);
    bool f = t.len == 4 && (t[0] | 0x20) == u8('f') && (t[1] | 0x20) == u8('i') && (t[2] | 0x20) == u8('l') && (t[3] | 0x20) == u8('e');
    buf.release(&mut b);
    object.release(s);
    return f;
}

// Which part an accessor wants.
public constexpr u32 P_HOST = 0;
public constexpr u32 P_USER = 1;
public constexpr u32 P_PASSWORD = 2;
public constexpr u32 P_PATH = 3;           // decoded, trailing '/' removed
public constexpr u32 P_RAW_PATH = 4;       // as written
public constexpr u32 P_QUERY = 5;          // as written
public constexpr u32 P_FRAGMENT = 6;       // as written
public constexpr u32 P_NET_LOCATION = 7;   // as written
public constexpr u32 P_RESOURCE = 8;       // after "scheme:"

// A part (+1) of u (resolved first when absolute), or 0 when absent or
// not UTF-8 once decoded.
public u64 part(u64 u, u32 which, bool absolute) {
    View v = view_of(u, absolute);
    str<'static> t = text(&v);
    Parts p = v.p;
    u64 r = 0;
    if (which == P_HOST) {
        if (p.host_a >= 0) {
            i64 a = p.host_a;
            i64 b = p.host_b;
            if (b > a && t[usize(a)] == u8('[')) {
                a++;
                b--;
            }
            r = decoded(t, a, b);
        }
    } else if (which == P_USER) {
        if (p.user_a >= 0) r = decoded(t, p.user_a, p.user_b);
    } else if (which == P_PASSWORD) {
        if (p.pass_a >= 0) r = decoded(t, p.pass_a, p.pass_b);
    } else if (which == P_PATH) {
        i64 b = p.path_b;
        if (b - p.path_a > 1 && t[usize(b - 1)] == u8('/')) b--;
        r = decoded(t, p.path_a, b);
    } else if (which == P_RAW_PATH) {
        r = raw(t, p.path_a, p.path_b);
    } else if (which == P_QUERY) {
        if (p.query_a >= 0) r = raw(t, p.query_a, p.query_b);
    } else if (which == P_FRAGMENT) {
        if (p.frag_a >= 0) r = raw(t, p.frag_a, p.frag_b);
    } else if (which == P_NET_LOCATION) {
        if (p.auth_a >= 0) r = raw(t, p.auth_a, p.auth_b);
    } else if (which == P_RESOURCE) {
        r = raw(t, p.scheme_a >= 0 ? p.scheme_b + 1 : 0, i64(t.len));
    }
    drop_view(&mut v);
    return r;
}

// The port of the absolute URL, or -1.
public i64 port(u64 u) {
    View v = view_of(u, true);
    i64 r = -1;
    if (v.p.port_a >= 0 && v.p.port_b > v.p.port_a) {
        r = 0;
        str<'static> t = text(&v);
        for (i64 k = v.p.port_a; k < v.p.port_b && r < 0x7fffffff; k++) r = r * 10 + i64(t[usize(k)] - u8('0'));
        if (r > 0x7fffffff) r = 0x7fffffff;
    }
    drop_view(&mut v);
    return r;
}

public bool has_directory_path(u64 u) {
    View v = view_of(u, false);
    bool d = v.p.path_b > v.p.path_a && text(&v)[usize(v.p.path_b - 1)] == u8('/');
    drop_view(&mut v);
    return d;
}

// ---- path edits ------------------------------------------------------------------------------------

// A copy (+1) of u (same base) whose own path is replaced by the result of
// edit, keeping scheme, authority, query and fragment.
public constexpr u32 E_APPEND = 0;          // arg: a CFString component; dir: add '/'
public constexpr u32 E_DELETE_LAST = 1;
public constexpr u32 E_APPEND_EXT = 2;      // arg: the extension
public constexpr u32 E_DELETE_EXT = 3;
public constexpr u32 E_STANDARDIZE = 4;

public u64 edited(u64 u, u32 edit, u64 arg, bool dir) {
    View v = view_of(u, false);
    str<'static> t = text(&v);
    Parts p = v.p;
    buf.Buf path = buf.make();
    put_range(&mut path, t, p.path_a, p.path_b);
    bool ok = edit_path(&mut path, edit, arg, dir, p.auth_a >= 0 || p.scheme_a >= 0);
    u64 r = 0;
    if (ok) {
        buf.Buf out = buf.make();
        put_range(&mut out, t, 0, p.path_a);
        if (edit == E_STANDARDIZE) {
            str<'static> pt = buf.view(&path);
            remove_dots(pt, 0, i64(pt.len), &mut out);
        } else {
            buf.bytes(&mut out, path.p, path.len);
        }
        put_range(&mut out, t, p.path_b, i64(t.len));
        r = from_text(buf.view(&out), base_of(u));
        buf.release(&mut out);
    }
    buf.release(&mut path);
    drop_view(&mut v);
    return r;
}

bool edit_path(buf.Buf& path, u32 edit, u64 arg, bool dir, bool hier) {
    str<'static> pt = buf.view(path);
    usize n = pt.len;
    bool slash = n > 0 && pt[n - 1] == u8('/');
    if (edit == E_APPEND) {
        u64 enc = encode_allowed(arg, url_set(SET_PATH));
        if (enc == 0) return false;
        if (n == 0 && hier) buf.byte(path, u8('/'));
        if (n > 0 && !slash) buf.byte(path, u8('/'));
        buf.Buf e = buf.make();
        string.utf8(enc, &mut e);
        object.release(enc);
        // A component's own leading '/' is not doubled.
        usize skip = path->len > 0 && e.len > 0 && base.load8(e.p) == u8('/') && base.load8(path->p + u64(path->len - 1)) == u8('/') ? 1 : 0;
        buf.bytes(path, e.p + u64(skip), e.len - skip);
        buf.release(&mut e);
        if (dir && (path->len == 0 || base.load8(path->p + u64(path->len - 1)) != u8('/'))) buf.byte(path, u8('/'));
        return true;
    }
    if (edit == E_DELETE_LAST) {
        if (n == 1 && slash) {
            buf.text(path, "../");
            return true;
        }
        usize end = slash ? n - 1 : n;
        usize k = end;
        while (k > 0 && pt[k - 1] != u8('/')) k--;
        str<'static> last = pt.sub(k, end);
        bool dots = last.len == 2 && last[0] == u8('.') && last[1] == u8('.');
        if (end == 0 || dots) {
            path->len = n;
            if (n > 0 && !slash) buf.byte(path, u8('/'));
            buf.text(path, "../");
            return true;
        }
        path->len = k;
        if (k == 0) buf.text(path, "./");
        return true;
    }
    if (edit == E_APPEND_EXT || edit == E_DELETE_EXT) {
        usize end = slash ? n - 1 : n;
        usize k = end;
        while (k > 0 && pt[k - 1] != u8('/')) k--;
        if (end == k) return edit == E_DELETE_EXT;
        buf.Buf tail = buf.make();
        put_range(&mut tail, pt, i64(end), i64(n));
        if (edit == E_APPEND_EXT) {
            u64 enc = encode_allowed(arg, url_set(SET_PATH));
            if (enc == 0) {
                buf.release(&mut tail);
                return false;
            }
            path->len = end;
            buf.byte(path, u8('.'));
            string.utf8(enc, path);
            object.release(enc);
        } else {
            usize dot = end;
            for (usize q = end; q > k + 1; q--) {
                if (pt[q - 1] == u8('.')) {
                    dot = q - 1;
                    break;
                }
            }
            path->len = dot;
        }
        buf.bytes(path, tail.p, tail.len);
        buf.release(&mut tail);
        return true;
    }
    return true;   // E_STANDARDIZE: done by the caller
}

// ---- file URLs ---------------------------------------------------------------------------------

// Whether path (bytes) names a directory on the host.
public bool host_is_directory(str<'static> p) {
    buf.Buf z = buf.make();
    buf.text(&mut z, p);
    buf.byte(&mut z, 0);
    u8[144] st = {};
    c_int r = 0;
    unsafe { r = stat(ptr_from_addr::<c_char>(usize(z.p)), &mut st[0]); }
    buf.release(&mut z);
    if (r != 0) return false;
    u32 mode = u32(st[24]) | (u32(st[25]) << 8);
    return (mode & 0xf000) == 0x4000;
}

// The current directory's file URL (+1), "file:///.../".
public u64 cwd_url() {
    u8[4096] d = {};
    c_char* r = null;
    unsafe { r = getcwd(ptr_cast::<c_char*>(&mut d[0]), 4096); }
    buf.Buf b = buf.make();
    buf.text(&mut b, "file://");
    if (r != null) {
        unsafe { put_path(&mut b, ffi.to_str(r)); }
    }
    if (b.len == 7 || base.load8(b.p + u64(b.len - 1)) != u8('/')) buf.byte(&mut b, u8('/'));
    u64 u = from_text(buf.view(&b), 0);
    buf.release(&mut b);
    return u;
}

// A file URL (+1) for path bytes p: absolute, or relative to the current
// directory. dir: 1 directory, 0 not, -1 ask the file system.
public u64 file_url(str<'static> p, i32 dir) {
    bool is_dir = dir == 1;
    if (dir < 0) {
        is_dir = p.len > 0 && p[p.len - 1] == u8('/');
        if (!is_dir) is_dir = host_is_directory(p);
    }
    buf.Buf b = buf.make();
    bool absolute = p.len > 0 && p[0] == u8('/');
    if (absolute) buf.text(&mut b, "file://");
    put_path(&mut b, p);
    if (is_dir && (b.len == 0 || base.load8(b.p + u64(b.len - 1)) != u8('/'))) buf.byte(&mut b, u8('/'));
    // "file://" alone (an empty path) is not a file URL; "./" is the current directory.
    if (b.len == 0) buf.text(&mut b, "./");
    u64 u = 0;
    if (absolute) {
        u = from_text(buf.view(&b), 0);
    } else {
        u64 c = cwd_url();
        // A relative path whose first segment has ':' needs "./" before it.
        str<'static> t = buf.view(&b);
        bool colon = false;
        for (usize i = 0; i < t.len && t[i] != u8('/'); i++) {
            if (t[i] == u8(':')) colon = true;
        }
        if (colon) {
            buf.Buf q = buf.make();
            buf.text(&mut q, "./");
            buf.bytes(&mut q, b.p, b.len);
            u = from_text(buf.view(&q), c);
            buf.release(&mut q);
        } else {
            u = from_text(t, c);
        }
        object.release(c);
    }
    buf.release(&mut b);
    return u;
}

// The file system path of u (resolved, decoded, without a trailing '/'
// except for "/") in out; false when u is not a file URL or its path does
// not decode. Bytes are kept as they decode (not necessarily UTF-8).
public bool file_path_into(u64 u, buf.Buf& out) {
    if (!is_file(u)) return false;
    View v = view_of(u, true);
    str<'static> t = text(&v);
    i64 b = v.p.path_b;
    if (b - v.p.path_a > 1 && t[usize(b - 1)] == u8('/')) b--;
    decode_into(t, v.p.path_a, b, "", out);
    drop_view(&mut v);
    for (usize i = 0; i < out->len; i++) {
        if (base.load8(out->p + u64(i)) == 0) return false;
    }
    return true;
}

// ---- the C interface --------------------------------------------------------------------------------

public extern "C" u64 quasar_CFURLGetTypeID() { return TYPE; }

public extern "C" u64 quasar_CFURLCreateWithString(u64 alloc, u64 s, u64 base_url) {
    string.check(s, "CFURLCreateWithString");
    if (base_url != 0) check(base_url, "CFURLCreateWithString");
    buf.Buf b = buf.make();
    string.utf8(s, &mut b);
    u64 u = 0;
    if (b.len == usize(string.length(s))) u = from_text(buf.view(&b), base_url);   // ASCII only
    buf.release(&mut b);
    return u;
}
public extern "C" u64 quasar_CFURLCopyAbsoluteURL(u64 u) {
    check(u, "CFURLCopyAbsoluteURL");
    return absolute(u);
}
public extern "C" u64 quasar_CFURLGetString(u64 u) {
    check(u, "CFURLGetString");
    return text_of(u);
}
public extern "C" u64 quasar_CFURLGetBaseURL(u64 u) {
    check(u, "CFURLGetBaseURL");
    return base_of(u);
}
public extern "C" bool quasar_CFURLCanBeDecomposed(u64 u) {
    check(u, "CFURLCanBeDecomposed");
    View v = view_of(u, true);
    // "mailto:x" style URLs (a scheme and a path not starting with '/') are opaque.
    bool d = v.p.scheme_a < 0 || v.p.auth_a >= 0 || (v.p.path_b > v.p.path_a && text(&v)[usize(v.p.path_a)] == u8('/'));
    drop_view(&mut v);
    return d;
}
public extern "C" u64 quasar_CFURLCopyScheme(u64 u) {
    check(u, "CFURLCopyScheme");
    return scheme(u);
}
public extern "C" u64 quasar_CFURLCopyNetLocation(u64 u) {
    check(u, "CFURLCopyNetLocation");
    return part(u, P_NET_LOCATION, true);
}
public extern "C" u64 quasar_CFURLCopyPath(u64 u) {
    check(u, "CFURLCopyPath");
    return part(u, P_RAW_PATH, false);
}
public extern "C" u64 quasar_CFURLCopyStrictPath(u64 u, u64 is_absolute) {
    check(u, "CFURLCopyStrictPath");
    View v = view_of(u, false);
    str<'static> t = text(&v);
    bool abs = v.p.path_b > v.p.path_a && t[usize(v.p.path_a)] == u8('/');
    if (is_absolute != 0) base.store8(is_absolute, abs ? 1 : 0);
    u64 r = raw(t, abs ? v.p.path_a + 1 : v.p.path_a, v.p.path_b);
    drop_view(&mut v);
    return r;
}
public extern "C" u64 quasar_CFURLCopyFileSystemPath(u64 u, i64 style) {
    check(u, "CFURLCopyFileSystemPath");
    if (style != 0) return 0;   // only kCFURLPOSIXPathStyle
    View v = view_of(u, true);
    str<'static> t = text(&v);
    i64 b = v.p.path_b;
    if (b - v.p.path_a > 1 && t[usize(b - 1)] == u8('/')) b--;
    u64 r = decoded(t, v.p.path_a, b);
    drop_view(&mut v);
    return r;
}
public extern "C" bool quasar_CFURLHasDirectoryPath(u64 u) {
    check(u, "CFURLHasDirectoryPath");
    return has_directory_path(u);
}
// Everything after the path: "?query" and "#fragment" (CF's definition).
public extern "C" u64 quasar_CFURLCopyResourceSpecifier(u64 u) {
    check(u, "CFURLCopyResourceSpecifier");
    View v = view_of(u, false);
    str<'static> t = text(&v);
    u64 r = v.p.path_b < i64(t.len) ? raw(t, v.p.path_b, i64(t.len)) : 0;
    drop_view(&mut v);
    return r;
}
public extern "C" u64 quasar_CFURLCopyHostName(u64 u) {
    check(u, "CFURLCopyHostName");
    return part(u, P_HOST, true);
}
public extern "C" i32 quasar_CFURLGetPortNumber(u64 u) {
    check(u, "CFURLGetPortNumber");
    return i32(port(u));
}
public extern "C" u64 quasar_CFURLCopyUserName(u64 u) {
    check(u, "CFURLCopyUserName");
    return part(u, P_USER, true);
}
public extern "C" u64 quasar_CFURLCopyPassword(u64 u) {
    check(u, "CFURLCopyPassword");
    return part(u, P_PASSWORD, true);
}
u64 unescaped_part(u64 u, u32 which, u64 keep) {
    u64 r = part(u, which, false);
    if (r == 0 || keep == 0) return r;
    u64 d = unescape(r, keep);
    object.release(r);
    return d;
}
public extern "C" u64 quasar_CFURLCopyQueryString(u64 u, u64 leave_escaped) {
    check(u, "CFURLCopyQueryString");
    return unescaped_part(u, P_QUERY, leave_escaped);
}
public extern "C" u64 quasar_CFURLCopyFragment(u64 u, u64 leave_escaped) {
    check(u, "CFURLCopyFragment");
    return unescaped_part(u, P_FRAGMENT, leave_escaped);
}
// The last path component, decoded ("/" for the root, "" for no path).
public u64 last_component(u64 u) {
    u64 p = part(u, P_PATH, true);
    if (p == 0) return 0;
    i64 n = string.length(p);
    if (n <= 1) return p;
    i64 k = n;
    while (k > 0 && string.at(p, k - 1) != u16('/')) k--;
    u64 r = string.quasar_CFStringCreateWithSubstring(0, p, string.Range{.loc = k, .len = n - k});
    object.release(p);
    return r;
}
public extern "C" u64 quasar_CFURLCopyLastPathComponent(u64 u) {
    check(u, "CFURLCopyLastPathComponent");
    return last_component(u);
}
// The extension of the last component (after its last '.', which is not
// its first character), or 0.
public u64 extension(u64 u) {
    u64 l = last_component(u);
    if (l == 0) return 0;
    i64 n = string.length(l);
    i64 k = n;
    while (k > 1 && string.at(l, k - 1) != u16('.')) k--;
    u64 r = 0;
    if (k > 1 && string.at(l, k - 1) == u16('.')) r = string.quasar_CFStringCreateWithSubstring(0, l, string.Range{.loc = k, .len = n - k});
    object.release(l);
    return r;
}
public extern "C" u64 quasar_CFURLCopyPathExtension(u64 u) {
    check(u, "CFURLCopyPathExtension");
    return extension(u);
}
public extern "C" u64 quasar_CFURLCreateCopyAppendingPathComponent(u64 alloc, u64 u, u64 comp, bool dir) {
    check(u, "CFURLCreateCopyAppendingPathComponent");
    string.check(comp, "CFURLCreateCopyAppendingPathComponent");
    return edited(u, E_APPEND, comp, dir);
}
public extern "C" u64 quasar_CFURLCreateCopyDeletingLastPathComponent(u64 alloc, u64 u) {
    check(u, "CFURLCreateCopyDeletingLastPathComponent");
    return edited(u, E_DELETE_LAST, 0, false);
}
public extern "C" u64 quasar_CFURLCreateCopyAppendingPathExtension(u64 alloc, u64 u, u64 ext) {
    check(u, "CFURLCreateCopyAppendingPathExtension");
    string.check(ext, "CFURLCreateCopyAppendingPathExtension");
    return edited(u, E_APPEND_EXT, ext, false);
}
public extern "C" u64 quasar_CFURLCreateCopyDeletingPathExtension(u64 alloc, u64 u) {
    check(u, "CFURLCreateCopyDeletingPathExtension");
    return edited(u, E_DELETE_EXT, 0, false);
}
u64 from_path_string(u64 path, i64 style, bool dir, u64 base_url) {
    if (style != 0) return 0;
    buf.Buf b = buf.make();
    string.utf8(path, &mut b);
    str<'static> p = buf.view(&b);
    u64 u = 0;
    if (base_url != 0 && (p.len == 0 || p[0] != u8('/'))) {
        buf.Buf e = buf.make();
        put_path(&mut e, p);
        if (dir && (e.len == 0 || base.load8(e.p + u64(e.len - 1)) != u8('/'))) buf.byte(&mut e, u8('/'));
        u = from_text(buf.view(&e), base_url);
        buf.release(&mut e);
    } else {
        u = file_url(p, dir ? 1 : 0);
    }
    buf.release(&mut b);
    return u;
}
public extern "C" u64 quasar_CFURLCreateWithFileSystemPath(u64 alloc, u64 path, i64 style, bool dir) {
    string.check(path, "CFURLCreateWithFileSystemPath");
    return from_path_string(path, style, dir, 0);
}
public extern "C" u64 quasar_CFURLCreateWithFileSystemPathRelativeToBase(u64 alloc, u64 path, i64 style, bool dir, u64 base_url) {
    string.check(path, "CFURLCreateWithFileSystemPathRelativeToBase");
    if (base_url != 0) check(base_url, "CFURLCreateWithFileSystemPathRelativeToBase");
    return from_path_string(path, style, dir, base_url);
}
public extern "C" bool quasar_CFURLGetFileSystemRepresentation(u64 u, bool resolve_base, u64 out, i64 max) {
    check(u, "CFURLGetFileSystemRepresentation");
    buf.Buf b = buf.make();
    bool ok = file_path_into(u, &mut b) && i64(b.len) < max && out != 0;
    if (ok) {
        base.copy(out, b.p, b.len);
        base.store8(out + u64(b.len), 0);
    }
    buf.release(&mut b);
    return ok;
}
public extern "C" u64 quasar_CFURLCreateFromFileSystemRepresentation(u64 alloc, u64 p, i64 n, bool dir) {
    if (p == 0 || n < 0) base.fatal_in("CFURLCreateFromFileSystemRepresentation", "no buffer");
    buf.Buf b = buf.make();
    buf.bytes(&mut b, p, usize(n));
    u64 u = file_url(buf.view(&b), dir ? 1 : 0);
    buf.release(&mut b);
    return u;
}
public extern "C" u64 quasar_CFURLCreateStringByReplacingPercentEscapes(u64 alloc, u64 s, u64 leave_escaped) {
    string.check(s, "CFURLCreateStringByReplacingPercentEscapes");
    return unescape(s, leave_escaped);
}
// Escapes characters that are not legal in a URL, and those in
// to_escape, except those in leave (UTF-8 bytes; other encodings are
// refused with NULL).
public extern "C" u64 quasar_CFURLCreateStringByAddingPercentEscapes(u64 alloc, u64 s, u64 leave, u64 to_escape, u32 enc) {
    string.check(s, "CFURLCreateStringByAddingPercentEscapes");
    if (enc != string.ENC_UTF8) return 0;
    u64 allowed = charset.make(true);
    for (u32 c = 0x21; c < 0x7f; c++) {
        if (uri_char(u8(c)) || c == u32('[') || c == u32(']')) charset.add_range(allowed, c, c + 1);
    }
    if (to_escape != 0) {
        for (i64 k = 0; k < string.length(to_escape); k++) {
            u32 c = u32(string.at(to_escape, k));
            charset.remove_range(allowed, c, c + 1);
        }
    }
    if (leave != 0) {
        for (i64 k = 0; k < string.length(leave); k++) {
            u32 c = u32(string.at(leave, k));
            charset.add_range(allowed, c, c + 1);
        }
    }
    u64 r = encode_allowed(s, allowed);
    object.release(allowed);
    return r;
}

// ---- the type --------------------------------------------------------------------------------------

public extern "C" void quasar_cf_url_finalize(u64 u) {
    object.release(text_of(u));
    if (base_of(u) != 0) object.release(base_of(u));
}
// Equal when the strings and the bases are equal (CFURL's rule).
public extern "C" bool quasar_cf_url_equal_op(u64 a, u64 b) {
    if (!object.equal(text_of(a), text_of(b))) return false;
    u64 ba = base_of(a);
    u64 bb = base_of(b);
    if (ba == 0 || bb == 0) return ba == bb;
    return quasar_cf_url_equal_op(ba, bb);
}
public extern "C" u64 quasar_cf_url_hash_op(u64 u) { return string.hash(text_of(u)); }
// "string" or "string -- base".
public extern "C" u64 quasar_cf_url_describe_op(u64 u) {
    if (base_of(u) == 0) return string.quasar_CFStringCreateCopy(0, text_of(u));
    u64 m = string.empty_mutable();
    string.append(m, text_of(u));
    string.append_str(m, " -- ");
    u64 bd = quasar_cf_url_describe_op(base_of(u));
    string.append(m, bd);
    object.release(bd);
    u64 r = string.quasar_CFStringCreateCopy(0, m);
    object.release(m);
    return r;
}

public void init() {
    base.register(TYPE, "CFURL", base.fn_addr(quasar_cf_url_finalize), base.fn_addr(quasar_cf_url_equal_op), base.fn_addr(quasar_cf_url_hash_op),
                  base.fn_addr(quasar_cf_url_describe_op));
}

// ---- exports -----------------------------------------------------------------------------------

public constexpr u32 COUNT = 31;

public str<'static> name(u32 i) {
    switch (i) {
        case 0: return "_CFURLGetTypeID";
        case 1: return "_CFURLCreateWithString";
        case 2: return "_CFURLCopyAbsoluteURL";
        case 3: return "_CFURLGetString";
        case 4: return "_CFURLGetBaseURL";
        case 5: return "_CFURLCanBeDecomposed";
        case 6: return "_CFURLCopyScheme";
        case 7: return "_CFURLCopyNetLocation";
        case 8: return "_CFURLCopyPath";
        case 9: return "_CFURLCopyStrictPath";
        case 10: return "_CFURLCopyFileSystemPath";
        case 11: return "_CFURLHasDirectoryPath";
        case 12: return "_CFURLCopyResourceSpecifier";
        case 13: return "_CFURLCopyHostName";
        case 14: return "_CFURLGetPortNumber";
        case 15: return "_CFURLCopyUserName";
        case 16: return "_CFURLCopyPassword";
        case 17: return "_CFURLCopyQueryString";
        case 18: return "_CFURLCopyFragment";
        case 19: return "_CFURLCopyLastPathComponent";
        case 20: return "_CFURLCopyPathExtension";
        case 21: return "_CFURLCreateCopyAppendingPathComponent";
        case 22: return "_CFURLCreateCopyDeletingLastPathComponent";
        case 23: return "_CFURLCreateCopyAppendingPathExtension";
        case 24: return "_CFURLCreateCopyDeletingPathExtension";
        case 25: return "_CFURLCreateWithFileSystemPath";
        case 26: return "_CFURLCreateWithFileSystemPathRelativeToBase";
        case 27: return "_CFURLGetFileSystemRepresentation";
        case 28: return "_CFURLCreateFromFileSystemRepresentation";
        case 29: return "_CFURLCreateStringByReplacingPercentEscapes";
        default: return "_CFURLCreateStringByAddingPercentEscapes";
    }
}

public u64 address(u32 i) {
    switch (i) {
        case 0: return base.fn_addr(quasar_CFURLGetTypeID);
        case 1: return base.fn_addr(quasar_CFURLCreateWithString);
        case 2: return base.fn_addr(quasar_CFURLCopyAbsoluteURL);
        case 3: return base.fn_addr(quasar_CFURLGetString);
        case 4: return base.fn_addr(quasar_CFURLGetBaseURL);
        case 5: return base.fn_addr(quasar_CFURLCanBeDecomposed);
        case 6: return base.fn_addr(quasar_CFURLCopyScheme);
        case 7: return base.fn_addr(quasar_CFURLCopyNetLocation);
        case 8: return base.fn_addr(quasar_CFURLCopyPath);
        case 9: return base.fn_addr(quasar_CFURLCopyStrictPath);
        case 10: return base.fn_addr(quasar_CFURLCopyFileSystemPath);
        case 11: return base.fn_addr(quasar_CFURLHasDirectoryPath);
        case 12: return base.fn_addr(quasar_CFURLCopyResourceSpecifier);
        case 13: return base.fn_addr(quasar_CFURLCopyHostName);
        case 14: return base.fn_addr(quasar_CFURLGetPortNumber);
        case 15: return base.fn_addr(quasar_CFURLCopyUserName);
        case 16: return base.fn_addr(quasar_CFURLCopyPassword);
        case 17: return base.fn_addr(quasar_CFURLCopyQueryString);
        case 18: return base.fn_addr(quasar_CFURLCopyFragment);
        case 19: return base.fn_addr(quasar_CFURLCopyLastPathComponent);
        case 20: return base.fn_addr(quasar_CFURLCopyPathExtension);
        case 21: return base.fn_addr(quasar_CFURLCreateCopyAppendingPathComponent);
        case 22: return base.fn_addr(quasar_CFURLCreateCopyDeletingLastPathComponent);
        case 23: return base.fn_addr(quasar_CFURLCreateCopyAppendingPathExtension);
        case 24: return base.fn_addr(quasar_CFURLCreateCopyDeletingPathExtension);
        case 25: return base.fn_addr(quasar_CFURLCreateWithFileSystemPath);
        case 26: return base.fn_addr(quasar_CFURLCreateWithFileSystemPathRelativeToBase);
        case 27: return base.fn_addr(quasar_CFURLGetFileSystemRepresentation);
        case 28: return base.fn_addr(quasar_CFURLCreateFromFileSystemRepresentation);
        case 29: return base.fn_addr(quasar_CFURLCreateStringByReplacingPercentEscapes);
        default: return base.fn_addr(quasar_CFURLCreateStringByAddingPercentEscapes);
    }
}

public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (base.same(name(i), n)) return some(address(i));
    }
    return none;
}
