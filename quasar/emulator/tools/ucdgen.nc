// emulator.tools.ucdgen: generates the module emulator.unicodedata, Quasar's
// Unicode tables (docs/LANGUAGE_DECISIONS.md LD-007, docs/FOUNDATION.md
// FD-6), from the Unicode Character Database as Debian's unicode-data
// package installs it.
//
//   ucdgen UCD_DIR LICENSE_FILE OUT_FILE
//
// Reads UnicodeData.txt, SpecialCasing.txt, CaseFolding.txt,
// DerivedCoreProperties.txt, DerivedNormalizationProps.txt and the version
// from DerivedAge.txt's first line. The output depends only on those files
// and LICENSE_FILE, whose text (the Unicode License v3) is copied into the
// output's header, so the build stays reproducible.
//
// Tables (lookups in emulator.libraries.cf.unicode):
//   - General_Category, Canonical_Combining_Class and two property bits
//     (Cased, Case_Ignorable) per code point, each as a two-stage table:
//     an index of 128-code-point blocks (u16 per block) into deduplicated
//     blocks of u8 values;
//   - simple upper, lower and title case and simple case folding: sorted
//     code points and their mappings, only where they differ;
//   - full (one-to-many) mappings: SpecialCasing.txt's unconditional
//     entries and CaseFolding.txt's F entries, as sorted code points with
//     an offset and a length into a pool;
//   - decompositions (one level, canonical or compatibility) the same way;
//   - canonical compositions: sorted pairs (first << 21 | second) and the
//     composite, without Full_Composition_Exclusion characters.
// Hangul syllables are algorithmic and not in the tables.
@mode(controlled) module emulator.tools.ucdgen;
import std.io;
import std.env;
import std.fs;
import std.heap.{Heap};
import alloc.vec.{Vec};
import alloc.string.{String};

constexpr u32 NCP = 0x110000;
constexpr u32 BLOCK = 128;
constexpr u8 GC_CN = 29;
constexpr u8 CASED = 1;
constexpr u8 CASE_IGNORABLE = 2;

// General_Category values in PropertyValueAliases.txt's order; the index
// of a pair is its number in the tables.
str<'static> gc_pairs() { return "LuLlLtLmLoMnMcMeNdNlNoPcPdPsPePiPfPoSmScSkSoZsZlZpCcCfCsCoCn"; }

static bool FAILED = false;

void fail(str what, str detail) {
    io.eprintln("ucdgen: {}: {}", what, detail);
    unsafe { FAILED = true; }
}

str<'a> trim<'a>(str<'a> s) {
    usize a = 0;
    usize b = s.len;
    while (a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r')) a++;
    while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r')) b--;
    return s.sub(a, b);
}

// The part of a line before its comment.
str<'a> data_part<'a>(str<'a> line) {
    for (usize i = 0; i < line.len; i++) {
        if (line[i] == '#') return line.sub(0, i);
    }
    return line;
}

// Field n (from 0) of a ';'-separated line, trimmed; "" when missing.
str<'a> field<'a>(str<'a> line, usize n) {
    usize start = 0;
    usize k = 0;
    for (usize i = 0; i <= line.len; i++) {
        if (i == line.len || line[i] == ';') {
            if (k == n) return trim(line.sub(start, i));
            k++;
            start = i + 1;
        }
    }
    return "";
}

usize field_count(str line) {
    usize k = 1;
    for (usize i = 0; i < line.len; i++) {
        if (line[i] == ';') k++;
    }
    return k;
}

optional<u32> hex(str s) {
    if (s.len == 0 || s.len > 6) return none;
    u32 v = 0;
    for (usize i = 0; i < s.len; i++) {
        u8 c = s[i];
        u32 d = 0;
        if (c >= '0' && c <= '9') { d = u32(c - '0'); }
        else if (c >= 'A' && c <= 'F') { d = u32(c - 'A') + 10; }
        else if (c >= 'a' && c <= 'f') { d = u32(c - 'a') + 10; }
        else { return none; }
        v = v * 16 + d;
    }
    if (v >= NCP) return none;
    return some(v);
}

optional<u32> decimal(str s) {
    if (s.len == 0 || s.len > 3) return none;
    u32 v = 0;
    for (usize i = 0; i < s.len; i++) {
        if (s[i] < '0' || s[i] > '9') return none;
        v = v * 10 + u32(s[i] - '0');
    }
    return some(v);
}

// Space-separated hexadecimal code points into out; false on a bad one.
bool hex_list(str s, Vec<u32, Heap>& out) {
    out->clear();
    usize i = 0;
    while (i < s.len) {
        while (i < s.len && s[i] == ' ') i++;
        usize j = i;
        while (j < s.len && s[j] != ' ') j++;
        if (j > i) {
            if (hex(s.sub(i, j)) is some(v)) { out->push(v); } else { return false; }
        }
        i = j;
    }
    return true;
}

// "XXXX" or "XXXX..YYYY".
bool range(str s, u32& lo, u32& hi) {
    for (usize i = 0; i + 1 < s.len; i++) {
        if (s[i] == '.' && s[i + 1] == '.') {
            if (hex(s.sub(0, i)) is some(a)) {
                if (hex(s.sub(i + 2, s.len)) is some(b)) {
                    *lo = a;
                    *hi = b;
                    return a <= b;
                }
            }
            return false;
        }
    }
    if (hex(s) is some(v)) {
        *lo = v;
        *hi = v;
        return true;
    }
    return false;
}

optional<u8> gc_code(str s) {
    if (s.len != 2) return none;
    str pairs = gc_pairs();
    for (usize i = 0; i < 30; i++) {
        if (pairs[2 * i] == s[0] && pairs[2 * i + 1] == s[1]) return some(u8(i));
    }
    return none;
}

bool ends_with(str s, str suffix) {
    if (suffix.len > s.len) return false;
    str t = s.sub(s.len - suffix.len, s.len);
    for (usize i = 0; i < t.len; i++) {
        if (t[i] != suffix[i]) return false;
    }
    return true;
}

bool equals(str a, str b) {
    if (a.len != b.len) return false;
    for (usize i = 0; i < a.len; i++) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

// ---- output -----------------------------------------------------------

void push_dec(String<Heap>& s, u64 v) {
    u8[20] d = {};
    usize n = 0;
    while (true) {
        d[n] = u8(u64('0') + v % 10);
        n++;
        v = v / 10;
        if (v == 0) break;
    }
    while (n > 0) {
        n--;
        s->push(d[n]);
    }
}

// Lookup keys must be strictly increasing (binary search).
void sorted(str name, const Vec<u32, Heap>& v) {
    for (usize i = 1; i < v->len(); i++) {
        if (*v->at(i - 1) >= *v->at(i)) { fail(name, "not in increasing order"); return; }
    }
}

void emit(String<Heap>& out, str ty, str name, const Vec<u32, Heap>& v) {
    out->push_str("public static const ");
    out->push_str(ty);
    out->push('[');
    push_dec(out, u64(v->len()));
    out->push_str("] ");
    out->push_str(name);
    out->push_str(" = {");
    for (usize i = 0; i < v->len(); i++) {
        if (i % 24 == 0) out->push_str("\n   ");
        out->push(' ');
        push_dec(out, u64(*v->at(i)));
        if (i + 1 < v->len()) out->push(',');
    }
    out->push_str("\n};\n");
}

void emit_u64(String<Heap>& out, str name, const Vec<u64, Heap>& v) {
    out->push_str("public static const u64[");
    push_dec(out, u64(v->len()));
    out->push_str("] ");
    out->push_str(name);
    out->push_str(" = {");
    for (usize i = 0; i < v->len(); i++) {
        if (i % 12 == 0) out->push_str("\n   ");
        out->push(' ');
        push_dec(out, *v->at(i));
        if (i + 1 < v->len()) out->push(',');
    }
    out->push_str("\n};\n");
}

@overflow(wrap) u64 block_hash(const Vec<u8, Heap>& vals, usize start) {
    u64 h = 0xcbf29ce484222325;
    for (usize i = 0; i < usize(BLOCK); i++) {
        h = (h ^ u64(*vals->at(start + i))) * 0x100000001b3;
    }
    return h;
}

// A two-stage table of vals (NCP entries): NAME_INDEX (u16 per block) and
// NAME_BLOCKS (u8 values of the distinct blocks).
void two_stage(String<Heap>& out, str index_name, str blocks_name, const Vec<u8, Heap>& vals) {
    Vec<u32, Heap> index = Vec::<u32, Heap>.with(Heap.new());
    Vec<u32, Heap> blocks = Vec::<u32, Heap>.with(Heap.new());
    Vec<u64, Heap> hashes = Vec::<u64, Heap>.with(Heap.new());
    Vec<usize, Heap> starts = Vec::<usize, Heap>.with(Heap.new());
    for (usize b = 0; b < usize(NCP / BLOCK); b++) {
        usize start = b * usize(BLOCK);
        u64 h = block_hash(vals, start);
        optional<usize> found = none;
        for (usize k = 0; k < hashes.len(); k++) {
            if (*hashes.at(k) != h) continue;
            usize other = *starts.at(k);
            bool same = true;
            for (usize i = 0; i < usize(BLOCK); i++) {
                if (*vals->at(start + i) != *vals->at(other + i)) { same = false; break; }
            }
            if (same) { found = some(k); break; }
        }
        if (found is some(k)) {
            index.push(u32(k));
        } else {
            index.push(u32(hashes.len()));
            hashes.push(h);
            starts.push(start);
            for (usize i = 0; i < usize(BLOCK); i++) blocks.push(u32(*vals->at(start + i)));
        }
    }
    if (hashes.len() > 0xffff) fail(index_name, "too many distinct blocks for u16");
    emit(out, "u16", index_name, &index);
    emit(out, "u8", blocks_name, &blocks);
}

// ---- reading -----------------------------------------------------------

struct Ucd {
    Vec<u8, Heap> gc;
    Vec<u8, Heap> ccc;
    Vec<u8, Heap> flags;
    Vec<u32, Heap> upper;
    Vec<u32, Heap> lower;
    Vec<u32, Heap> title;
    Vec<u32, Heap> fold;
    Vec<u8, Heap> excluded;
    // decompositions, in code point order
    Vec<u32, Heap> dec_cp;
    Vec<u32, Heap> dec_info;
    Vec<u32, Heap> dec_pool;
}

String<Heap> read(str dir, str name) {
    String<Heap> path = String::<Heap>.from(dir, Heap.new());
    path.push('/');
    path.push_str(name);
    if (fs.read_to_string(path.as_str()) is ok(t)) return t;
    fail(path.as_str(), "cannot be read");
    return String::<Heap>.with(Heap.new());
}

void unicode_data(Ucd& u, str data) {
    Vec<u32, Heap> list = Vec::<u32, Heap>.with(Heap.new());
    u32 first = 0;
    bool in_range = false;
    usize i = 0;
    usize lines = 0;
    while (i < data.len) {
        usize j = i;
        while (j < data.len && data[j] != '\n') j++;
        str line = data.sub(i, j);
        i = j + 1;
        if (line.len == 0) continue;
        lines++;
        if (field_count(line) != 15) { fail("UnicodeData.txt", line); continue; }
        auto cp = hex(field(line, 0));
        auto gc = gc_code(field(line, 2));
        auto ccc = decimal(field(line, 3));
        if (cp.is_none() || gc.is_none() || ccc.is_none() || ccc.unwrap() > 254) { fail("UnicodeData.txt", line); continue; }
        u32 c = cp.unwrap();
        str name = field(line, 1);
        if (ends_with(name, ", First>")) { first = c; in_range = true; continue; }
        u32 lo = c;
        if (ends_with(name, ", Last>")) {
            if (!in_range) { fail("UnicodeData.txt", line); continue; }
            lo = first;
            in_range = false;
        }
        for (u32 k = lo; k <= c; k++) {
            *u->gc.at_mut(usize(k)) = gc.unwrap();
            *u->ccc.at_mut(usize(k)) = u8(ccc.unwrap());
        }
        str d = field(line, 5);
        if (d.len > 0) {
            u32 compat = 0;
            if (d[0] == '<') {
                usize e = 0;
                while (e < d.len && d[e] != '>') e++;
                d = trim(d.sub(e + 1 < d.len ? e + 1 : d.len, d.len));
                compat = 1;
            }
            if (!hex_list(d, &mut list) || list.len() == 0 || list.len() > 31) { fail("UnicodeData.txt decomposition", line); continue; }
            u->dec_cp.push(c);
            u->dec_info.push(u32(u->dec_pool.len()) << 6 | u32(list.len()) << 1 | compat);
            for (usize k = 0; k < list.len(); k++) u->dec_pool.push(*list.at(k));
        }
        u32 up = c;
        u32 lw = c;
        if (field(line, 12).len > 0) {
            if (hex(field(line, 12)) is some(v)) { up = v; } else { fail("UnicodeData.txt uppercase", line); }
        }
        if (field(line, 13).len > 0) {
            if (hex(field(line, 13)) is some(v)) { lw = v; } else { fail("UnicodeData.txt lowercase", line); }
        }
        u32 tt = up;
        if (field(line, 14).len > 0) {
            if (hex(field(line, 14)) is some(v)) { tt = v; } else { fail("UnicodeData.txt titlecase", line); }
        }
        *u->upper.at_mut(usize(c)) = up;
        *u->lower.at_mut(usize(c)) = lw;
        *u->title.at_mut(usize(c)) = tt;
    }
    if (lines < 30000) fail("UnicodeData.txt", "too few lines");
}

// Ranges of a property file whose second field is name, as flag bits.
void property(Vec<u8, Heap>& flags, str data, str name, u8 bit, str file) {
    usize i = 0;
    usize n = 0;
    while (i < data.len) {
        usize j = i;
        while (j < data.len && data[j] != '\n') j++;
        str line = data_part(data.sub(i, j));
        i = j + 1;
        if (trim(line).len == 0) continue;
        if (!equals(field(line, 1), name)) continue;
        u32 lo = 0;
        u32 hi = 0;
        if (!range(field(line, 0), &mut lo, &mut hi)) { fail(file, line); continue; }
        for (u32 k = lo; k <= hi; k++) *flags->at_mut(usize(k)) = *flags->at(usize(k)) | bit;
        n++;
    }
    if (n == 0) fail(file, name);
}

// A full-mapping table: sorted code points, info (offset << 5 | length)
// into a shared pool.
struct Full {
    Vec<u32, Heap> cp;
    Vec<u32, Heap> info;
}

Full full_new() {
    return Full{Vec::<u32, Heap>.with(Heap.new()), Vec::<u32, Heap>.with(Heap.new())};
}

// Entries are kept in code point order (SpecialCasing.txt is not sorted).
void full_add(Full& f, Vec<u32, Heap>& pool, u32 c, const Vec<u32, Heap>& list) {
    usize at = f->cp.len();
    while (at > 0 && *f->cp.at(at - 1) > c) at--;
    if (at > 0 && *f->cp.at(at - 1) == c) { fail("full mappings", "a code point appears twice"); return; }
    f->cp.insert(at, c);
    f->info.insert(at, u32(pool->len()) << 5 | u32(list->len()));
    for (usize k = 0; k < list->len(); k++) pool->push(*list->at(k));
}

// Maps that differ from the single simple mapping (or from the character
// itself) are kept.
void special_casing(Ucd& u, str data, Full& lw, Full& tt, Full& up, Vec<u32, Heap>& pool) {
    Vec<u32, Heap> list = Vec::<u32, Heap>.with(Heap.new());
    usize i = 0;
    usize n = 0;
    while (i < data.len) {
        usize j = i;
        while (j < data.len && data[j] != '\n') j++;
        str line = data_part(data.sub(i, j));
        i = j + 1;
        if (trim(line).len == 0) continue;
        // code; lower; title; upper; (condition;)
        if (field(line, 4).len > 0) continue;
        auto cp = hex(field(line, 0));
        if (cp.is_none()) { fail("SpecialCasing.txt", line); continue; }
        u32 c = cp.unwrap();
        for (usize k = 1; k <= 3; k++) {
            if (!hex_list(field(line, k), &mut list) || list.len() == 0 || list.len() > 3) { fail("SpecialCasing.txt", line); break; }
            u32 simple = k == 1 ? *u->lower.at(usize(c)) : k == 2 ? *u->title.at(usize(c)) : *u->upper.at(usize(c));
            if (list.len() == 1 && *list.at(0) == simple) continue;
            if (k == 1) { full_add(lw, pool, c, &list); }
            else if (k == 2) { full_add(tt, pool, c, &list); }
            else { full_add(up, pool, c, &list); }
        }
        n++;
    }
    if (n < 50) fail("SpecialCasing.txt", "too few entries");
    if (up->cp.len() < 50 || tt->cp.len() < 20 || lw->cp.len() < 1) fail("SpecialCasing.txt", "too few full mappings");
}

void case_folding(Ucd& u, str data, Full& ff, Vec<u32, Heap>& pool) {
    Vec<u32, Heap> list = Vec::<u32, Heap>.with(Heap.new());
    usize i = 0;
    usize n = 0;
    while (i < data.len) {
        usize j = i;
        while (j < data.len && data[j] != '\n') j++;
        str line = data_part(data.sub(i, j));
        i = j + 1;
        if (trim(line).len == 0) continue;
        auto cp = hex(field(line, 0));
        str status = field(line, 1);
        if (cp.is_none() || status.len != 1 || !hex_list(field(line, 2), &mut list) || list.len() == 0 || list.len() > 3) {
            fail("CaseFolding.txt", line);
            continue;
        }
        u32 c = cp.unwrap();
        u8 s = status[0];
        if (s == 'C' || s == 'S') {
            if (list.len() != 1) { fail("CaseFolding.txt", line); continue; }
            *u->fold.at_mut(usize(c)) = *list.at(0);
        } else if (s == 'F') {
            full_add(ff, pool, c, &list);
        } else if (s != 'T') {
            fail("CaseFolding.txt status", line);
        }
        n++;
    }
    if (n < 1000) fail("CaseFolding.txt", "too few entries");
    if (ff->cp.len() < 50) fail("CaseFolding.txt", "too few full (F) foldings");
}

// Sorted code points and mappings where map differs from the identity.
void simple_table(String<Heap>& out, str cp_name, str to_name, const Vec<u32, Heap>& map) {
    Vec<u32, Heap> cps = Vec::<u32, Heap>.with(Heap.new());
    Vec<u32, Heap> to = Vec::<u32, Heap>.with(Heap.new());
    for (usize c = 0; c < usize(NCP); c++) {
        if (*map->at(c) != u32(c)) {
            cps.push(u32(c));
            to.push(*map->at(c));
        }
    }
    emit(out, "u32", cp_name, &cps);
    emit(out, "u32", to_name, &to);
}

str<'a> version_of<'a>(str<'a> derived_age) {
    // "# DerivedAge-15.1.0.txt"
    str prefix = "# DerivedAge-";
    if (derived_age.len < prefix.len || !equals(derived_age.sub(0, prefix.len), prefix)) return "";
    // the version runs to ".txt"
    usize k = prefix.len;
    while (k + 4 <= derived_age.len && derived_age[k] != '\n') {
        if (equals(derived_age.sub(k, k + 4), ".txt")) return derived_age.sub(prefix.len, k);
        k++;
    }
    return "";
}

int run() {
    if (env.args_len() != 4) {
        io.eprintln("usage: ucdgen UCD_DIR LICENSE_FILE OUT_FILE");
        return 2;
    }
    str dir = env.arg(1).unwrap();
    str license_path = env.arg(2).unwrap();
    str out_path = env.arg(3).unwrap();

    Ucd u = Ucd{
        Vec::<u8, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()),
        Vec::<u32, Heap>.with(Heap.new()), Vec::<u32, Heap>.with(Heap.new()), Vec::<u32, Heap>.with(Heap.new()),
        Vec::<u32, Heap>.with(Heap.new()), Vec::<u8, Heap>.with(Heap.new()),
        Vec::<u32, Heap>.with(Heap.new()), Vec::<u32, Heap>.with(Heap.new()), Vec::<u32, Heap>.with(Heap.new())
    };
    for (u32 c = 0; c < NCP; c++) {
        u.gc.push(GC_CN);
        u.ccc.push(0);
        u.flags.push(0);
        u.upper.push(c);
        u.lower.push(c);
        u.title.push(c);
        u.fold.push(c);
        u.excluded.push(0);
    }

    String<Heap> age = read(dir, "DerivedAge.txt");
    str version = version_of(age.as_str());
    if (version.len == 0) fail("DerivedAge.txt", "no version on its first line");

    String<Heap> ud = read(dir, "UnicodeData.txt");
    unicode_data(&mut u, ud.as_str());
    String<Heap> core = read(dir, "DerivedCoreProperties.txt");
    property(&mut u.flags, core.as_str(), "Cased", CASED, "DerivedCoreProperties.txt");
    property(&mut u.flags, core.as_str(), "Case_Ignorable", CASE_IGNORABLE, "DerivedCoreProperties.txt");
    String<Heap> norm = read(dir, "DerivedNormalizationProps.txt");
    property(&mut u.excluded, norm.as_str(), "Full_Composition_Exclusion", 1, "DerivedNormalizationProps.txt");

    Vec<u32, Heap> pool = Vec::<u32, Heap>.with(Heap.new());
    Full sp_lower = full_new();
    Full sp_title = full_new();
    Full sp_upper = full_new();
    Full sp_fold = full_new();
    String<Heap> sc = read(dir, "SpecialCasing.txt");
    special_casing(&mut u, sc.as_str(), &mut sp_lower, &mut sp_title, &mut sp_upper, &mut pool);
    String<Heap> cf = read(dir, "CaseFolding.txt");
    case_folding(&mut u, cf.as_str(), &mut sp_fold, &mut pool);

    // Canonical compositions: two-character canonical decompositions of
    // characters that are not excluded.
    Vec<u64, Heap> comp_key = Vec::<u64, Heap>.with(Heap.new());
    Vec<u32, Heap> comp_to = Vec::<u32, Heap>.with(Heap.new());
    for (usize k = 0; k < u.dec_cp.len(); k++) {
        u32 info = *u.dec_info.at(k);
        u32 c = *u.dec_cp.at(k);
        if ((info & 1) != 0 || ((info >> 1) & 31) != 2 || *u.excluded.at(usize(c)) != 0) continue;
        usize off = usize(info >> 6);
        u64 key = u64(*u.dec_pool.at(off)) << 21 | u64(*u.dec_pool.at(off + 1));
        // insertion in key order
        usize at = comp_key.len();
        while (at > 0 && *comp_key.at(at - 1) > key) at--;
        if (at > 0 && *comp_key.at(at - 1) == key) { fail("compositions", "duplicate pair"); continue; }
        comp_key.insert(at, key);
        comp_to.insert(at, c);
    }
    if (comp_key.len() < 900) fail("compositions", "too few");

    String<Heap> license = String::<Heap>.with(Heap.new());
    if (fs.read_to_string(license_path) is ok(t)) { license = t; } else { fail(license_path, "cannot be read"); }

    sorted("FULL_LOWER_CP", &sp_lower.cp);
    sorted("FULL_TITLE_CP", &sp_title.cp);
    sorted("FULL_UPPER_CP", &sp_upper.cp);
    sorted("FULL_FOLD_CP", &sp_fold.cp);
    sorted("DECOMP_CP", &u.dec_cp);
    bool bad = false;
    unsafe { bad = FAILED; }
    if (bad) return 1;

    String<Heap> out = String::<Heap>.with(Heap.new());
    out.push_str("// Generated by quasar/emulator/tools/ucdgen.nc from the Unicode Character\n// Database ");
    out.push_str(version);
    out.push_str(" (Debian's unicode-data package). Do not edit.\n//\n");
    out.push_str("// Modified: the data files were converted into lookup tables. The\n");
    out.push_str("// Unicode Character Database is used under this notice:\n//\n");
    str lt = license.as_str();
    usize p = 0;
    while (p < lt.len) {
        usize q = p;
        while (q < lt.len && lt[q] != '\n') q++;
        str l = lt.sub(p, q);
        out.push_str(l.len > 0 ? "// " : "//");
        out.push_str(l);
        out.push('\n');
        p = q + 1;
    }
    out.push_str("@mode(controlled) module emulator.unicodedata;\n\n");
    out.push_str("public str<'static> version() { return \"");
    out.push_str(version);
    out.push_str("\"; }\n\n");
    two_stage(&mut out, "GC_INDEX", "GC_BLOCKS", &u.gc);
    two_stage(&mut out, "CCC_INDEX", "CCC_BLOCKS", &u.ccc);
    two_stage(&mut out, "FLAGS_INDEX", "FLAGS_BLOCKS", &u.flags);
    simple_table(&mut out, "UPPER_CP", "UPPER_TO", &u.upper);
    simple_table(&mut out, "LOWER_CP", "LOWER_TO", &u.lower);
    simple_table(&mut out, "TITLE_CP", "TITLE_TO", &u.title);
    simple_table(&mut out, "FOLD_CP", "FOLD_TO", &u.fold);
    emit(&mut out, "u32", "FULL_LOWER_CP", &sp_lower.cp);
    emit(&mut out, "u32", "FULL_LOWER_INFO", &sp_lower.info);
    emit(&mut out, "u32", "FULL_TITLE_CP", &sp_title.cp);
    emit(&mut out, "u32", "FULL_TITLE_INFO", &sp_title.info);
    emit(&mut out, "u32", "FULL_UPPER_CP", &sp_upper.cp);
    emit(&mut out, "u32", "FULL_UPPER_INFO", &sp_upper.info);
    emit(&mut out, "u32", "FULL_FOLD_CP", &sp_fold.cp);
    emit(&mut out, "u32", "FULL_FOLD_INFO", &sp_fold.info);
    emit(&mut out, "u32", "FULL_POOL", &pool);
    emit(&mut out, "u32", "DECOMP_CP", &u.dec_cp);
    emit(&mut out, "u32", "DECOMP_INFO", &u.dec_info);
    emit(&mut out, "u32", "DECOMP_POOL", &u.dec_pool);
    emit_u64(&mut out, "COMPOSE_KEY", &comp_key);
    emit(&mut out, "u32", "COMPOSE_TO", &comp_to);

    if (fs.write_file(out_path, out.as_str()) is err(e)) {
        io.eprintln("ucdgen: {}: cannot be written", out_path);
        return 1;
    }
    return 0;
}

int main(void) {
    return run();
}
