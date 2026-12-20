// emulator.libraries.cf.unicode: Unicode character properties, case
// mapping and normalization (docs/FOUNDATION.md FD-6, LD-007), over the
// tables tools/ucdgen.nc generates from the Unicode Character Database
// (module emulator.unicodedata, in the build directory).
//
// - General_Category, Canonical_Combining_Class, Cased, Case_Ignorable.
// - Simple case mappings (one code point to one) and full ones
//   (SpecialCasing.txt's unconditional entries, CaseFolding.txt's F
//   entries). Language-specific mappings (Turkish, Lithuanian) are not
//   applied: Quasar behaves as the root locale. Final_Sigma, which is
//   language-independent, is applied by lower_into.
// - Normalization forms D, C, KD and KC (Unicode Standard Annex #15):
//   recursive decomposition, canonical ordering, canonical composition;
//   Hangul syllables algorithmically.
@mode(controlled) module emulator.libraries.cf.unicode;
import std.heap.{Heap};
import alloc.vec.{Vec};
import emulator.unicodedata;

// General_Category values, in the generator's order.
public constexpr u8 LU = 0;
public constexpr u8 LL = 1;
public constexpr u8 LT = 2;
public constexpr u8 LM = 3;
public constexpr u8 LO = 4;
public constexpr u8 MN = 5;
public constexpr u8 MC = 6;
public constexpr u8 ME = 7;
public constexpr u8 ND = 8;
public constexpr u8 NL = 9;
public constexpr u8 NO = 10;
public constexpr u8 PC = 11;
public constexpr u8 PD = 12;
public constexpr u8 PS = 13;
public constexpr u8 PE = 14;
public constexpr u8 PI = 15;
public constexpr u8 PF = 16;
public constexpr u8 PO = 17;
public constexpr u8 SM = 18;
public constexpr u8 SC = 19;
public constexpr u8 SK = 20;
public constexpr u8 SO = 21;
public constexpr u8 ZS = 22;
public constexpr u8 ZL = 23;
public constexpr u8 ZP = 24;
public constexpr u8 CC = 25;
public constexpr u8 CF = 26;
public constexpr u8 CS = 27;
public constexpr u8 CO = 28;
public constexpr u8 CN = 29;

public constexpr u32 MAX = 0x10FFFF;

public str<'static> version() { return unicodedata.version(); }

public u8 category(u32 c) {
    if (c > MAX) return CN;
    usize b = usize(unicodedata.GC_INDEX[usize(c >> 7)]);
    return unicodedata.GC_BLOCKS[b * 128 + usize(c & 127)];
}

public u8 combining_class(u32 c) {
    if (c > MAX) return 0;
    usize b = usize(unicodedata.CCC_INDEX[usize(c >> 7)]);
    return unicodedata.CCC_BLOCKS[b * 128 + usize(c & 127)];
}

u8 flags(u32 c) {
    if (c > MAX) return 0;
    usize b = usize(unicodedata.FLAGS_INDEX[usize(c >> 7)]);
    return unicodedata.FLAGS_BLOCKS[b * 128 + usize(c & 127)];
}

public bool is_cased(u32 c) { return (flags(c) & 1) != 0; }
public bool is_case_ignorable(u32 c) { return (flags(c) & 2) != 0; }

// Category groups (the first letter of the category's name).
public bool is_letter(u32 c) { return category(c) <= LO; }
public bool is_mark(u32 c) { u8 g = category(c); return g >= MN && g <= ME; }
public bool is_number(u32 c) { u8 g = category(c); return g >= ND && g <= NO; }
public bool is_punctuation(u32 c) { u8 g = category(c); return g >= PC && g <= PO; }
public bool is_symbol(u32 c) { u8 g = category(c); return g >= SM && g <= SO; }
public bool is_separator(u32 c) { u8 g = category(c); return g >= ZS && g <= ZP; }

// The index of c in a sorted table.
optional<usize> find(slice<const u32> keys, u32 c) {
    usize lo = 0;
    usize hi = keys.len;
    while (lo < hi) {
        usize mid = lo + (hi - lo) / 2;
        u32 k = keys[mid];
        if (k == c) return some(mid);
        if (k < c) { lo = mid + 1; } else { hi = mid; }
    }
    return none;
}

u32 simple(slice<const u32> cps, slice<const u32> to, u32 c) {
    if (find(cps, c) is some(i)) return to[i];
    return c;
}

public u32 simple_upper(u32 c) { return simple(&unicodedata.UPPER_CP, &unicodedata.UPPER_TO, c); }
public u32 simple_lower(u32 c) { return simple(&unicodedata.LOWER_CP, &unicodedata.LOWER_TO, c); }
public u32 simple_title(u32 c) { return simple(&unicodedata.TITLE_CP, &unicodedata.TITLE_TO, c); }
public u32 simple_fold(u32 c) { return simple(&unicodedata.FOLD_CP, &unicodedata.FOLD_TO, c); }

// Appends the full mapping of c (from the table, else the simple one).
void full(slice<const u32> cps, slice<const u32> info, u32 fallback, u32 c, Vec<u32, Heap>& out) {
    if (find(cps, c) is some(i)) {
        u32 v = info[i];
        usize off = usize(v >> 5);
        usize n = usize(v & 31);
        for (usize k = 0; k < n; k++) out->push(unicodedata.FULL_POOL[off + k]);
        return;
    }
    out->push(fallback);
}

public void full_upper(u32 c, Vec<u32, Heap>& out) {
    full(&unicodedata.FULL_UPPER_CP, &unicodedata.FULL_UPPER_INFO, simple_upper(c), c, out);
}
public void full_title(u32 c, Vec<u32, Heap>& out) {
    full(&unicodedata.FULL_TITLE_CP, &unicodedata.FULL_TITLE_INFO, simple_title(c), c, out);
}
public void full_lower(u32 c, Vec<u32, Heap>& out) {
    full(&unicodedata.FULL_LOWER_CP, &unicodedata.FULL_LOWER_INFO, simple_lower(c), c, out);
}
public void full_fold(u32 c, Vec<u32, Heap>& out) {
    full(&unicodedata.FULL_FOLD_CP, &unicodedata.FULL_FOLD_INFO, simple_fold(c), c, out);
}

// Final_Sigma (Unicode Standard §3.13): U+03A3 preceded by a cased letter
// and not followed by one, case-ignorable characters skipped either way.
public bool final_sigma(slice<const u32> s, usize i) {
    bool before = false;
    usize j = i;
    while (j > 0) {
        j--;
        u32 c = s[j];
        if (is_case_ignorable(c)) continue;
        before = is_cased(c);
        break;
    }
    if (!before) return false;
    for (usize k = i + 1; k < s.len; k++) {
        u32 c = s[k];
        if (is_case_ignorable(c)) continue;
        return !is_cased(c);
    }
    return true;
}

// Full lowercase mapping of a whole string (Final_Sigma applied).
public void lower_into(slice<const u32> s, Vec<u32, Heap>& out) {
    for (usize i = 0; i < s.len; i++) {
        u32 c = s[i];
        if (c == 0x03A3) {
            out->push(final_sigma(s, i) ? 0x03C2 : 0x03C3);
        } else {
            full_lower(c, out);
        }
    }
}

public void upper_into(slice<const u32> s, Vec<u32, Heap>& out) {
    for (usize i = 0; i < s.len; i++) full_upper(s[i], out);
}

public void fold_into(slice<const u32> s, Vec<u32, Heap>& out) {
    for (usize i = 0; i < s.len; i++) full_fold(s[i], out);
}

// ---- normalization -----------------------------------------------------

constexpr u32 S_BASE = 0xAC00;
constexpr u32 L_BASE = 0x1100;
constexpr u32 V_BASE = 0x1161;
constexpr u32 T_BASE = 0x11A7;
constexpr u32 L_COUNT = 19;
constexpr u32 V_COUNT = 21;
constexpr u32 T_COUNT = 28;
constexpr u32 N_COUNT = 588;
constexpr u32 S_COUNT = 11172;

// True when c has a canonical decomposition (Hangul syllables included).
public bool has_canonical_decomposition(u32 c) {
    if (c >= S_BASE && c < S_BASE + S_COUNT) return true;
    if (find(&unicodedata.DECOMP_CP, c) is some(i)) return (unicodedata.DECOMP_INFO[i] & 1) == 0;
    return false;
}

// Appends the full decomposition of c: canonical, or with compat also
// the compatibility mappings, applied until nothing changes.
public void decompose_into(u32 c, bool compat, Vec<u32, Heap>& out) {
    if (c >= S_BASE && c < S_BASE + S_COUNT) {
        u32 s = c - S_BASE;
        out->push(L_BASE + s / N_COUNT);
        out->push(V_BASE + (s % N_COUNT) / T_COUNT);
        if (s % T_COUNT != 0) out->push(T_BASE + s % T_COUNT);
        return;
    }
    if (find(&unicodedata.DECOMP_CP, c) is some(i)) {
        u32 v = unicodedata.DECOMP_INFO[i];
        if ((v & 1) == 0 || compat) {
            usize off = usize(v >> 6);
            usize n = usize((v >> 1) & 31);
            for (usize k = 0; k < n; k++) decompose_into(unicodedata.DECOMP_POOL[off + k], compat, out);
            return;
        }
    }
    out->push(c);
}

// The canonical composite of a and b, when there is one.
public optional<u32> compose(u32 a, u32 b) {
    if (a >= L_BASE && a < L_BASE + L_COUNT && b >= V_BASE && b < V_BASE + V_COUNT) {
        return some(S_BASE + ((a - L_BASE) * V_COUNT + (b - V_BASE)) * T_COUNT);
    }
    if (a >= S_BASE && a < S_BASE + S_COUNT && (a - S_BASE) % T_COUNT == 0 && b > T_BASE && b < T_BASE + T_COUNT) {
        return some(a + (b - T_BASE));
    }
    u64 key = u64(a) << 21 | u64(b);
    slice<const u64> keys = &unicodedata.COMPOSE_KEY;
    usize lo = 0;
    usize hi = keys.len;
    while (lo < hi) {
        usize mid = lo + (hi - lo) / 2;
        u64 k = keys[mid];
        if (k == key) return some(unicodedata.COMPOSE_TO[mid]);
        if (k < key) { lo = mid + 1; } else { hi = mid; }
    }
    return none;
}

// Normalizes s into out: NFD (compat false, comp false), NFC (false,
// true), NFKD (true, false) or NFKC (true, true).
public void normalize(slice<const u32> s, bool compat, bool comp, Vec<u32, Heap>& out) {
    usize base = out->len();
    for (usize i = 0; i < s.len; i++) decompose_into(s[i], compat, out);
    // Canonical ordering: a stable sort of each run of non-starters.
    usize n = out->len();
    for (usize i = base + 1; i < n; i++) {
        usize j = i;
        while (j > base) {
            u8 cj = combining_class(*out->at(j));
            u8 cp = combining_class(*out->at(j - 1));
            if (cj == 0 || cp <= cj) break;
            u32 t = *out->at(j);
            *out->at_mut(j) = *out->at(j - 1);
            *out->at_mut(j - 1) = t;
            j--;
        }
    }
    if (!comp || n == base) return;
    // Canonical composition (UAX #15): a character combines with the last
    // starter when nothing between them blocks it.
    usize starter = base;
    u32 starter_ch = *out->at(base);
    u32 last_class = combining_class(starter_ch) == 0 ? 0 : 256;
    usize w = base + 1;
    for (usize r = base + 1; r < n; r++) {
        u32 ch = *out->at(r);
        u32 cls = u32(combining_class(ch));
        bool combined = false;
        if (last_class < cls || (last_class == 0 && w == starter + 1)) {
            if (compose(starter_ch, ch) is some(x)) {
                *out->at_mut(starter) = x;
                starter_ch = x;
                combined = true;
            }
        }
        if (!combined) {
            if (cls == 0) {
                starter = w;
                starter_ch = ch;
            }
            last_class = cls;
            *out->at_mut(w) = ch;
            w++;
        }
    }
    while (out->len() > w) {
        u32 dropped = out->pop().unwrap();
    }
}
