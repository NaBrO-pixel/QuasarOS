// Unit tests of emulator.libraries.cf.unicode (docs/FOUNDATION.md F1,
// LD-007): properties and case mappings checked against values from the
// Unicode Character Database, and normalization against the Unicode
// conformance test NormalizationTest.txt, whose path is the first argument
// (the Makefile decompresses it from Debian's unicode-data package).
@mode(controlled) module test_unicode;
import std.io;
import std.env;
import std.fs;
import std.heap.{Heap};
import alloc.vec.{Vec};
import alloc.string.{String};
import emulator.libraries.cf.unicode;
import emulator.tests.support.check;

Vec<u32, Heap> vec() { return Vec::<u32, Heap>.with(Heap.new()); }

bool same(const Vec<u32, Heap>& a, slice<const u32> b) {
    if (a->len() != b.len) return false;
    for (usize i = 0; i < b.len; i++) {
        if (*a->at(i) != b[i]) return false;
    }
    return true;
}

bool upper_is(u32 c, slice<const u32> want) {
    Vec<u32, Heap> v = vec();
    unicode.full_upper(c, &mut v);
    return same(&v, want);
}

bool lower_is(slice<const u32> s, slice<const u32> want) {
    Vec<u32, Heap> v = vec();
    unicode.lower_into(s, &mut v);
    return same(&v, want);
}

bool nf_is(slice<const u32> s, bool compat, bool comp, slice<const u32> want) {
    Vec<u32, Heap> v = vec();
    unicode.normalize(s, compat, comp, &mut v);
    return same(&v, want);
}

void properties() {
    check.str_eq(unicode.version(), "15.1.0", "UCD version");
    check.that(unicode.category('A') == unicode.LU, "A is Lu");
    check.that(unicode.category('a') == unicode.LL, "a is Ll");
    check.that(unicode.category('0') == unicode.ND, "0 is Nd");
    check.that(unicode.category(' ') == unicode.ZS, "space is Zs");
    check.that(unicode.category(0x0A) == unicode.CC, "LF is Cc");
    check.that(unicode.category(0x01C5) == unicode.LT, "U+01C5 is Lt");
    check.that(unicode.category(0x0300) == unicode.MN, "U+0300 is Mn");
    check.that(unicode.category(0x20AC) == unicode.SC, "euro sign is Sc");
    check.that(unicode.category(0x2028) == unicode.ZL, "U+2028 is Zl");
    check.that(unicode.category(0x4E00) == unicode.LO, "CJK ideograph (a range in UnicodeData.txt) is Lo");
    check.that(unicode.category(0x9FFF) == unicode.LO, "last CJK ideograph of the range is Lo");
    check.that(unicode.category(0xAC00) == unicode.LO, "Hangul syllable is Lo");
    check.that(unicode.category(0xE000) == unicode.CO, "private use is Co");
    check.that(unicode.category(0xD800) == unicode.CS, "surrogate is Cs");
    check.that(unicode.category(0x0378) == unicode.CN, "U+0378 is unassigned");
    check.that(unicode.category(0x1F600) == unicode.SO, "U+1F600 is So");
    check.that(unicode.category(0x10FFFF) == unicode.CN, "U+10FFFF is unassigned");
    check.that(unicode.category(0x110000) == unicode.CN, "beyond U+10FFFF is unassigned");
    check.that(unicode.category(0xFFFFFFFF) == unicode.CN, "0xFFFFFFFF is unassigned");
    check.that(unicode.combining_class(0x0301) == 230, "U+0301 class 230");
    check.that(unicode.combining_class(0x0316) == 220, "U+0316 class 220");
    check.that(unicode.combining_class(0x05B0) == 10, "U+05B0 class 10");
    check.that(unicode.combining_class('a') == 0, "a class 0");
    check.that(unicode.combining_class(0x110000) == 0, "out of range class 0");
    check.that(unicode.is_cased('a') && unicode.is_cased(0x03A3) && !unicode.is_cased('1'), "Cased");
    check.that(unicode.is_case_ignorable(0x0027) && unicode.is_case_ignorable(0x0301) && !unicode.is_case_ignorable('a'), "Case_Ignorable");
    check.that(unicode.is_letter(0x05D0) && !unicode.is_letter('1'), "is_letter");
    check.that(unicode.is_punctuation('!') && unicode.is_symbol('+') && unicode.is_mark(0x0301), "groups");
    check.that(unicode.has_canonical_decomposition(0x00E9), "e acute decomposes");
    check.that(!unicode.has_canonical_decomposition(0x00BD), "one half has only a compatibility decomposition");
    check.that(unicode.has_canonical_decomposition(0xAC00), "Hangul syllable decomposes");
}

void case_mapping() {
    check.that(unicode.simple_upper('a') == u32('A') && unicode.simple_lower('A') == u32('a'), "ASCII simple case");
    check.that(unicode.simple_upper(0x00E9) == 0x00C9, "e acute upper");
    check.that(unicode.simple_title(0x01C6) == 0x01C5 && unicode.simple_upper(0x01C6) == 0x01C4, "dz digraph title and upper");
    check.that(unicode.simple_title('a') == u32('A'), "title defaults to upper");
    check.that(unicode.simple_upper(0x03C2) == 0x03A3, "final sigma upper");
    check.that(unicode.simple_lower(0x0130) == 0x0069, "I with dot simple lower");
    check.that(unicode.simple_fold('A') == u32('a') && unicode.simple_fold(0x1E9E) == 0x00DF, "simple fold");
    check.that(unicode.simple_upper('1') == u32('1') && unicode.simple_upper(0x110000) == 0x110000, "no mapping");
    u32[2] ss = {u32('S'), u32('S')};
    check.that(upper_is(0x00DF, &ss), "sharp s upper is SS");
    u32[3] ffi = {u32('F'), u32('F'), u32('I')};
    check.that(upper_is(0xFB03, &ffi), "ffi ligature upper is FFI");
    u32[1] e = {0x00C9};
    check.that(upper_is(0x00E9, &e), "full upper falls back to simple");
    Vec<u32, Heap> t = vec();
    unicode.full_title(0x00DF, &mut t);
    u32[2] st = {u32('S'), u32('s')};
    check.that(same(&t, &st), "sharp s title is Ss");
    Vec<u32, Heap> f = vec();
    unicode.full_fold(0x00DF, &mut f);
    u32[2] fs2 = {u32('s'), u32('s')};
    check.that(same(&f, &fs2), "sharp s folds to ss");
    u32[1] dot = {0x0130};
    u32[2] idot = {0x0069, 0x0307};
    check.that(lower_is(&dot, &idot), "I with dot full lower (root locale)");
    // Final_Sigma: "ΟΔΟΣ" -> "οδος" with the final form; a lone sigma and
    // one inside a word keep the medial form; a case-ignorable (period)
    // after the word does not stop the final form.
    u32[4] odos = {0x039F, 0x0394, 0x039F, 0x03A3};
    u32[4] odos_l = {0x03BF, 0x03B4, 0x03BF, 0x03C2};
    check.that(lower_is(&odos, &odos_l), "final sigma at the end of a word");
    u32[1] sig = {0x03A3};
    u32[1] sig_l = {0x03C3};
    check.that(lower_is(&sig, &sig_l), "lone sigma is medial");
    u32[3] asa = {0x0391, 0x03A3, 0x0391};
    u32[3] asa_l = {0x03B1, 0x03C3, 0x03B1};
    check.that(lower_is(&asa, &asa_l), "sigma inside a word is medial");
    u32[4] as_dot = {0x0391, 0x03A3, u32('.'), u32(' ')};
    u32[4] as_dot_l = {0x03B1, 0x03C2, u32('.'), u32(' ')};
    check.that(lower_is(&as_dot, &as_dot_l), "sigma before punctuation is final");
    u32[4] as_q = {0x0391, 0x03A3, 0x0027, 0x0391};
    u32[4] as_q_l = {0x03B1, 0x03C3, 0x0027, 0x03B1};
    check.that(lower_is(&as_q, &as_q_l), "case-ignorable apostrophe is skipped");
}

void normalization() {
    u32[1] ga = {0xAC00};
    u32[2] ga_d = {0x1100, 0x1161};
    check.that(nf_is(&ga, false, false, &ga_d), "Hangul LV decomposes");
    check.that(nf_is(&ga_d, false, true, &ga), "Hangul LV composes");
    u32[1] gak = {0xAC01};
    u32[3] gak_d = {0x1100, 0x1161, 0x11A8};
    check.that(nf_is(&gak, false, false, &gak_d), "Hangul LVT decomposes");
    check.that(nf_is(&gak_d, false, true, &gak), "Hangul LVT composes");
    // Canonical ordering: dot below (220) before acute (230).
    u32[3] q = {u32('q'), 0x0301, 0x0323};
    u32[3] q_d = {u32('q'), 0x0323, 0x0301};
    check.that(nf_is(&q, false, false, &q_d), "marks reordered by class");
    u32[2] half = {0x00BD, u32('x')};
    u32[4] half_k = {u32('1'), 0x2044, u32('2'), u32('x')};
    check.that(nf_is(&half, true, false, &half_k), "NFKD of one half");
    check.that(nf_is(&half, false, true, &half), "NFC keeps one half");
    Vec<u32, Heap> empty = vec();
    Vec<u32, Heap> out = vec();
    unicode.normalize(empty.as_slice(), false, true, &mut out);
    check.that(out.len() == 0, "empty string");
    u32[2] lone = {0x0301, u32('a')};
    check.that(nf_is(&lone, false, true, &lone), "a leading mark does not compose");
}

// Code points of a field of NormalizationTest.txt.
bool parse(str f, Vec<u32, Heap>& out) {
    out->clear();
    usize i = 0;
    while (i < f.len) {
        while (i < f.len && f[i] == ' ') i++;
        u32 v = 0;
        usize n = 0;
        while (i < f.len && f[i] != ' ') {
            u8 c = f[i];
            u32 d = 0;
            if (c >= '0' && c <= '9') { d = u32(c - '0'); } else if (c >= 'A' && c <= 'F') { d = u32(c - 'A') + 10; } else { return false; }
            v = v * 16 + d;
            n++;
            i++;
        }
        if (n > 0) out->push(v);
    }
    return out->len() > 0;
}

str<'a> column<'a>(str<'a> line, usize k) {
    usize start = 0;
    usize n = 0;
    for (usize i = 0; i < line.len; i++) {
        if (line[i] == ';') {
            if (n == k) return line.sub(start, i);
            n++;
            start = i + 1;
        }
    }
    return "";
}

bool eq(const Vec<u32, Heap>& a, const Vec<u32, Heap>& b) {
    return same(a, b->as_slice());
}

// to NF(form) of src equals want.
bool form(u32 form_no, const Vec<u32, Heap>& src, const Vec<u32, Heap>& want) {
    Vec<u32, Heap> v = vec();
    unicode.normalize(src->as_slice(), form_no >= 2, form_no % 2 == 1, &mut v);
    return eq(&v, want);
}

void conformance(str path) {
    String<Heap> text = String::<Heap>.with(Heap.new());
    if (fs.read_to_string(path) is ok(t)) { text = t; } else {
        check.that(false, "NormalizationTest.txt can be read (pass its path)");
        return;
    }
    str s = text.as_str();
    // Forms: 0 NFD, 1 NFC, 2 NFKD, 3 NFKC.
    u32[4] bad = {0, 0, 0, 0};
    usize lines = 0;
    Vec<u8, Heap> listed = Vec::<u8, Heap>.with(Heap.new());
    for (u32 c = 0; c < 0x110000; c++) listed.push(0);
    bool part1 = false;
    Vec<Vec<u32, Heap>, Heap> cols = Vec::<Vec<u32, Heap>, Heap>.with(Heap.new());
    for (usize k = 0; k < 5; k++) cols.push(vec());
    usize i = 0;
    while (i < s.len) {
        usize j = i;
        while (j < s.len && s[j] != '\n') j++;
        str line = s.sub(i, j);
        i = j + 1;
        if (line.len == 0 || line[0] == '#') continue;
        if (line[0] == '@') {
            part1 = line.len >= 6 && line[5] == '1';
            continue;
        }
        bool ok = true;
        for (usize k = 0; k < 5; k++) ok = ok && parse(column(line, k), cols.at_mut(k));
        if (!ok) { check.that(false, "NormalizationTest.txt line parses"); continue; }
        lines++;
        if (part1) *listed.at_mut(usize(*cols.at(0)->at(0))) = 1;
        // c2 == NFC(c1..c3), c4 == NFC(c4, c5); c3 == NFD(c1..c3),
        // c5 == NFD(c4, c5); c4 == NFKC(c1..c5); c5 == NFKD(c1..c5).
        for (usize k = 0; k < 5; k++) {
            const Vec<u32, Heap>& src = cols.at(k);
            if (!form(1, src, k < 3 ? cols.at(1) : cols.at(3))) bad[1]++;
            if (!form(0, src, k < 3 ? cols.at(2) : cols.at(4))) bad[0]++;
            if (!form(3, src, cols.at(3))) bad[3]++;
            if (!form(2, src, cols.at(4))) bad[2]++;
        }
        if (bad[0] + bad[1] + bad[2] + bad[3] > 0 && bad[0] + bad[1] + bad[2] + bad[3] < 4) io.println("      first failure: {}", line);
    }
    check.that(lines > 19000, "NormalizationTest.txt has its lines");
    check.that(bad[0] == 0, "NFD conformance");
    check.that(bad[1] == 0, "NFC conformance");
    check.that(bad[2] == 0, "NFKD conformance");
    check.that(bad[3] == 0, "NFKC conformance");
    if (bad[0] + bad[1] + bad[2] + bad[3] > 0) io.println("      failures: NFD {} NFC {} NFKD {} NFKC {}", bad[0], bad[1], bad[2], bad[3]);
    // Part 1's rule for every code point it does not list: all four
    // forms leave it unchanged (surrogates excluded).
    usize unchanged_bad = 0;
    Vec<u32, Heap> one = vec();
    one.push(0);
    for (u32 c = 0; c < 0x110000; c++) {
        if (*listed.at(usize(c)) != 0 || (c >= 0xD800 && c <= 0xDFFF)) continue;
        *one.at_mut(0) = c;
        for (u32 f = 0; f < 4; f++) {
            if (!form(f, &one, &one)) unchanged_bad++;
        }
    }
    check.that(unchanged_bad == 0, "code points not in part 1 are unchanged by every form");
}

int main(void) {
    properties();
    case_mapping();
    normalization();
    if (env.arg(1) is some(path)) {
        conformance(path);
    } else {
        check.that(false, "NormalizationTest.txt path given");
    }
    return check.finish("test_unicode");
}
